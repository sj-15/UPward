import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/ledger_time_zone.dart';
import 'package:upward_mobile/ledger/local_ledger_database.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';

class LocalLedgerException implements Exception {
  const LocalLedgerException(this.code);

  final String code;

  @override
  String toString() => 'LocalLedgerException: $code';
}

class LocalLedgerRepository {
  LocalLedgerRepository({
    required this.accountId,
    LedgerDatabaseOpener? databaseOpener,
  }) : _databaseOpener = databaseOpener ?? EncryptedLocalLedgerDatabase.open;

  static const _stateTable = 'local_ledger_state';
  static const _recordsKeyPrefix = 'upward.localLedger.';
  static final Set<String> _cleanedLegacyAccounts = <String>{};

  final String accountId;
  final LedgerDatabaseOpener _databaseOpener;
  Future<Database>? _databaseFuture;

  String get _storageKey => '$_recordsKeyPrefix$accountId.records.v1';
  String get _cursorKey => '$_recordsKeyPrefix$accountId.cursor.v1';
  String get _remoteSnapshotsKey =>
      '$_recordsKeyPrefix$accountId.remoteSnapshots.v1';
  String get _conflictsKey => '$_recordsKeyPrefix$accountId.conflicts.v1';
  String get _outboxKey => '$_recordsKeyPrefix$accountId.outbox.v1';
  String get _habitsKey => '$_recordsKeyPrefix$accountId.habits.v1';
  String get _onboardingStateKey =>
      '$_recordsKeyPrefix$accountId.onboarding.v1';

  Future<void> cacheOnboardingState(OnboardingState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_onboardingStateKey, jsonEncode(state.toJson()));
  }

  Future<OnboardingState?> loadCachedOnboardingState() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_onboardingStateKey);
    if (stored == null || stored.isEmpty) return null;
    final decoded = jsonDecode(stored);
    if (decoded is! Map<String, dynamic>) {
      throw const LocalLedgerException('invalid_cached_onboarding');
    }
    try {
      return OnboardingState.fromJson(decoded);
    } on FormatException {
      throw const LocalLedgerException('invalid_cached_onboarding');
    }
  }

  Future<void> cacheHabits(List<FirstHabit> habits) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _habitsKey,
      jsonEncode(habits.map((habit) => habit.toJson()).toList()),
    );
  }

  Future<List<FirstHabit>> loadCachedHabits() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_habitsKey);
    if (stored == null || stored.isEmpty) return [];
    final decoded = jsonDecode(stored);
    if (decoded is! List) {
      throw const LocalLedgerException('invalid_cached_habits');
    }
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(FirstHabit.fromJson)
        .toList(growable: false);
  }

  Future<void> initialize() async {
    await _read((_) {});
  }

  Future<LocalActivityRecord> create({
    required FirstHabit habit,
    required double quantity,
    required DateTime activityDate,
    required DateTime occurredAt,
    required String sourceTimeZone,
  }) async {
    if (quantity.isNaN || quantity.isInfinite || quantity < 0) {
      throw const LocalLedgerException('invalid_quantity');
    }
    if (habit.measurementType == HabitMeasurementType.booleanValue &&
        quantity != 1) {
      throw const LocalLedgerException('invalid_quantity');
    }
    if (habit.measurementType == HabitMeasurementType.count &&
        quantity.truncateToDouble() != quantity) {
      throw const LocalLedgerException('invalid_quantity');
    }
    if (habit.unit.trim().isEmpty) {
      throw const LocalLedgerException('invalid_unit');
    }
    late final DateTime localToday;
    late final String occurrenceDate;
    try {
      localToday = LedgerTimeZone.today(sourceTimeZone);
      occurrenceDate = LedgerTimeZone.dateForInstant(
        occurredAt,
        sourceTimeZone,
      );
    } on LedgerTimeZoneException {
      throw const LocalLedgerException('invalid_time_zone');
    }
    final selectedDate = DateTime(
      activityDate.year,
      activityDate.month,
      activityDate.day,
    );
    if (selectedDate.isAfter(localToday)) {
      throw const LocalLedgerException('future_activity_date');
    }
    if (occurrenceDate != _dateOnly(selectedDate)) {
      throw const LocalLedgerException('activity_date_mismatch');
    }

    final now = DateTime.now().toUtc();
    final record = LocalActivityRecord(
      id: _uuidV4(),
      accountId: accountId,
      habitId: habit.id,
      localActivityDate: occurrenceDate,
      occurrenceInstant: occurredAt.toUtc().toIso8601String(),
      recordedInstant: now.toIso8601String(),
      sourceTimeZone: sourceTimeZone,
      quantity: quantity,
      unit: habit.unit.trim(),
      source: LocalActivitySource.manual,
      verificationStatus: LocalVerificationStatus.userReported,
      status: LocalActivityStatus.active,
      modificationHistory: [
        LocalModificationEntry(
          changeType: 'CREATED',
          previousValue: null,
          resultingValue: quantity,
          changeInstant: now.toIso8601String(),
          actor: accountId,
          resultingStatus: LocalActivityStatus.active.name.toUpperCase(),
        ),
      ],
    );

    await _mutate((state) {
      state.records.add(record.toJson());
      _queueOperation(
        state,
        operationId: record.id,
        record: record,
        operationType: 'CREATE',
      );
    });
    return record;
  }

  Future<List<LocalActivityRecord>> load() async => _read((state) {
    return state.records
        .map(LocalActivityRecord.fromJson)
        .toList(growable: true);
  });

  Future<int> readCursor() async => _read((state) => state.cursor);

  Future<Set<String>> loadPendingRecordIds() async => _read((state) {
    return state.outbox
        .where((operation) => operation['acknowledged'] != true)
        .map((operation) => operation['recordId'])
        .whereType<String>()
        .toSet();
  });

  Future<List<Map<String, Object?>>> loadPendingOperations() async =>
      _read((state) {
        return state.outbox
            .where((operation) => operation['acknowledged'] != true)
            .map((operation) => Map<String, Object?>.from(operation))
            .toList(growable: false);
      });

  Future<void> acknowledgeOperation(
    String operationId, {
    String? resolvedConflictId,
  }) async {
    await _mutate((state) {
      state.outbox.removeWhere(
        (operation) => operation['operationId'] == operationId,
      );
      if (resolvedConflictId != null) {
        state.conflicts.removeWhere(
          (conflict) => conflict['id'] == resolvedConflictId,
        );
      }
    });
  }

  Future<List<LocalLedgerConflict>> loadConflicts() async => _read((state) {
    return state.conflicts
        .map(LocalLedgerConflict.fromJson)
        .toList(growable: false);
  });

  Future<bool> hasConflictForRecord(String recordId) async => _read(
    (state) =>
        state.conflicts.any((conflict) => conflict['recordId'] == recordId),
  );

  Future<void> captureConflict({
    required String conflictId,
    required String recordId,
    required Map<String, dynamic> localRecord,
    required Map<String, dynamic> remoteRecord,
    required int? expectedVersion,
    bool preserveResolution = false,
  }) async {
    final remoteVersion = remoteRecord['version'];
    if (remoteRecord['id'] != recordId ||
        localRecord['id'] != recordId ||
        remoteRecord['accountId'] != accountId ||
        localRecord['accountId'] != accountId ||
        remoteVersion is! num ||
        remoteVersion < 0) {
      throw const LocalLedgerException('invalid_remote_conflict');
    }
    LocalActivityRecord.fromJson(remoteRecord);
    LocalActivityRecord.fromJson(localRecord);

    await _mutate((state) {
      final existingById = state.conflicts.where(
        (item) => item['id'] == conflictId,
      );
      final existingByRecord = state.conflicts.where(
        (item) => item['recordId'] == recordId,
      );
      if (preserveResolution &&
          existingById.isNotEmpty &&
          existingById.first['resolving'] == true) {
        return;
      }
      final existing = existingById.isNotEmpty
          ? existingById.first
          : existingByRecord.isNotEmpty
          ? existingByRecord.first
          : null;
      final localSnapshot = existing == null
          ? localRecord
          : Map<String, dynamic>.from(existing['localRecord'] as Map);
      final updatedConflict = LocalLedgerConflict(
        id: conflictId,
        recordId: recordId,
        expectedVersion: expectedVersion,
        remoteVersion: remoteVersion.toInt(),
        localRecord: localSnapshot,
        remoteRecord: remoteRecord,
        resolving: false,
      );
      state.conflicts.removeWhere(
        (item) => item['id'] == conflictId || item['recordId'] == recordId,
      );
      state.conflicts.add(updatedConflict.toJson());
      state.outbox.removeWhere(
        (operation) => operation['recordId'] == recordId,
      );
    });
  }

  Future<void> mergeRemoteConflicts(List<Map<String, dynamic>> remote) async {
    for (final conflict in remote) {
      final conflictId = conflict['conflictId'];
      final recordId = conflict['recordId'];
      final localRecord = conflict['localRecord'];
      final remoteRecord = conflict['remoteRecord'];
      if (conflictId is! String ||
          recordId is! String ||
          localRecord is! Map<String, dynamic> ||
          remoteRecord is! Map<String, dynamic>) {
        throw const LocalLedgerException('invalid_remote_conflict');
      }
      await captureConflict(
        conflictId: conflictId,
        recordId: recordId,
        localRecord: localRecord,
        remoteRecord: remoteRecord,
        expectedVersion: (conflict['expectedVersion'] as num?)?.toInt(),
        preserveResolution: true,
      );
    }
  }

  Future<void> queueConflictResolution({
    required String conflictId,
    required bool keepLocal,
  }) async {
    await _mutate((state) {
      final matches = state.conflicts.where((item) => item['id'] == conflictId);
      if (matches.isEmpty) {
        throw const LocalLedgerException('conflict_not_found');
      }
      final conflict = LocalLedgerConflict.fromJson(matches.first);
      if (conflict.resolving) return;

      final remoteVersion = conflict.remoteVersion;
      final chosenSnapshot = Map<String, dynamic>.from(
        keepLocal ? conflict.localRecord : conflict.remoteRecord,
      );
      final remoteRecord = conflict.remoteRecord;
      final willChangeServer =
          chosenSnapshot['quantity'] != remoteRecord['quantity'] ||
          chosenSnapshot['status'] != remoteRecord['status'];
      chosenSnapshot['version'] = keepLocal && willChangeServer
          ? remoteVersion + 1
          : remoteVersion;
      final chosenRecord = LocalActivityRecord.fromJson(chosenSnapshot);

      final recordIndex = state.records.indexWhere(
        (record) => record['id'] == conflict.recordId,
      );
      if (recordIndex < 0) {
        state.records.add(chosenRecord.toJson());
      } else {
        state.records[recordIndex] = chosenRecord.toJson();
      }
      state.outbox.removeWhere(
        (operation) => operation['recordId'] == conflict.recordId,
      );
      _queueOperation(
        state,
        operationId: _uuidV4(),
        record: chosenRecord,
        operationType: 'RESOLVE',
        expectedVersion: remoteVersion,
        conflictId: conflict.id,
      );
      state.conflicts.removeWhere((item) => item['id'] == conflictId);
      state.conflicts.add(
        conflict
            .copyWith(localRecord: chosenRecord.toJson(), resolving: true)
            .toJson(),
      );
    });
  }

  Future<void> completeConflictResolution(String conflictId) async {
    await _mutate((state) {
      state.conflicts.removeWhere((item) => item['id'] == conflictId);
    });
  }

  Future<void> applyRemoteChange({
    required int cursor,
    required Map<String, dynamic> recordJson,
  }) async {
    final record = LocalActivityRecord.fromJson(recordJson);
    if (record.accountId != accountId || cursor <= 0) {
      throw const LocalLedgerException('invalid_remote_change');
    }

    await _mutate((state) {
      if (cursor <= state.cursor) return;
      final pendingRecordIds = state.outbox
          .where((operation) => operation['acknowledged'] != true)
          .map((operation) => operation['recordId'])
          .whereType<String>()
          .toSet();
      if (pendingRecordIds.contains(record.id)) {
        if (!state.remoteSnapshots.any((entry) => entry['cursor'] == cursor)) {
          state.remoteSnapshots.add({
            'cursor': cursor,
            'record': record.toJson(),
          });
        }
      } else {
        final index = state.records.indexWhere(
          (entry) => entry['id'] == record.id,
        );
        if (index < 0) {
          state.records.add(record.toJson());
        } else {
          state.records[index] = record.toJson();
        }
      }
      state.cursor = cursor;
    });
  }

  Future<List<LocalActivityRecord>> loadForHabitAndDate(
    String habitId,
    DateTime date,
  ) async {
    final dateKey = _dateOnly(DateTime(date.year, date.month, date.day));
    return (await load())
        .where(
          (record) =>
              record.habitId == habitId &&
              record.localActivityDate == dateKey &&
              record.status == LocalActivityStatus.active,
        )
        .toList(growable: false);
  }

  Future<List<LocalActivityRecord>> loadHistoryForHabit(String habitId) async {
    final records = (await load())
        .where((record) => record.habitId == habitId)
        .toList();
    records.sort((left, right) {
      final dateOrder = right.localActivityDate.compareTo(
        left.localActivityDate,
      );
      if (dateOrder != 0) return dateOrder;
      return right.occurrenceInstant.compareTo(left.occurrenceInstant);
    });
    return records;
  }

  Future<LocalActivityRecord> editQuantity({
    required String recordId,
    required FirstHabit habit,
    required double quantity,
  }) async {
    if (quantity.isNaN ||
        quantity.isInfinite ||
        quantity < 0 ||
        (habit.measurementType == HabitMeasurementType.booleanValue &&
            quantity != 1) ||
        (habit.measurementType == HabitMeasurementType.count &&
            quantity.truncateToDouble() != quantity)) {
      throw const LocalLedgerException('invalid_quantity');
    }
    if (habit.unit.trim().isEmpty) {
      throw const LocalLedgerException('invalid_unit');
    }

    return _mutate((state) {
      final index = state.records.indexWhere(
        (record) => record['id'] == recordId,
      );
      if (index < 0) throw const LocalLedgerException('record_not_found');
      final record = LocalActivityRecord.fromJson(state.records[index]);
      if (record.habitId != habit.id) {
        throw const LocalLedgerException('record_not_found');
      }
      if (state.conflicts.any((conflict) => conflict['recordId'] == recordId)) {
        throw const LocalLedgerException('record_conflicted');
      }
      if (record.status != LocalActivityStatus.active) {
        throw const LocalLedgerException('record_not_active');
      }
      if (quantity == record.quantity) return record;

      final now = DateTime.now().toUtc();
      final updated = LocalActivityRecord(
        id: record.id,
        accountId: record.accountId,
        habitId: record.habitId,
        localActivityDate: record.localActivityDate,
        occurrenceInstant: record.occurrenceInstant,
        recordedInstant: record.recordedInstant,
        sourceTimeZone: record.sourceTimeZone,
        quantity: quantity,
        unit: record.unit,
        source: record.source,
        verificationStatus: record.verificationStatus,
        status: record.status,
        version: record.version + 1,
        modificationHistory: [
          ...record.modificationHistory,
          LocalModificationEntry(
            changeType: 'EDITED',
            previousValue: record.quantity,
            resultingValue: quantity,
            changeInstant: now.toIso8601String(),
            actor: accountId,
            previousStatus: record.status.name.toUpperCase(),
            resultingStatus: record.status.name.toUpperCase(),
          ),
        ],
      );
      state.records[index] = updated.toJson();
      _queueOperation(
        state,
        operationId: _uuidV4(),
        record: updated,
        operationType: 'EDIT',
        expectedVersion: record.version,
      );
      return updated;
    });
  }

  Future<LocalActivityRecord> voidRecord(String recordId) async {
    return _mutate((state) {
      final index = state.records.indexWhere(
        (record) => record['id'] == recordId,
      );
      if (index < 0) throw const LocalLedgerException('record_not_found');
      final record = LocalActivityRecord.fromJson(state.records[index]);
      if (state.conflicts.any((conflict) => conflict['recordId'] == recordId)) {
        throw const LocalLedgerException('record_conflicted');
      }
      if (record.status == LocalActivityStatus.voided) return record;

      final now = DateTime.now().toUtc();
      final updated = LocalActivityRecord(
        id: record.id,
        accountId: record.accountId,
        habitId: record.habitId,
        localActivityDate: record.localActivityDate,
        occurrenceInstant: record.occurrenceInstant,
        recordedInstant: record.recordedInstant,
        sourceTimeZone: record.sourceTimeZone,
        quantity: record.quantity,
        unit: record.unit,
        source: record.source,
        verificationStatus: record.verificationStatus,
        status: LocalActivityStatus.voided,
        version: record.version + 1,
        modificationHistory: [
          ...record.modificationHistory,
          LocalModificationEntry(
            changeType: 'VOIDED',
            previousValue: record.quantity,
            resultingValue: record.quantity,
            changeInstant: now.toIso8601String(),
            actor: accountId,
            previousStatus: record.status.name.toUpperCase(),
            resultingStatus: LocalActivityStatus.voided.name.toUpperCase(),
          ),
        ],
      );
      state.records[index] = updated.toJson();
      _queueOperation(
        state,
        operationId: _uuidV4(),
        record: updated,
        operationType: 'VOID',
        expectedVersion: record.version,
      );
      return updated;
    });
  }

  Future<T> _read<T>(T Function(_LocalLedgerState state) read) async =>
      _runTransaction(read);

  Future<T> _mutate<T>(T Function(_LocalLedgerState state) mutate) async =>
      _runTransaction(mutate);

  Future<T> _runTransaction<T>(
    T Function(_LocalLedgerState state) action,
  ) async {
    final database = await (_databaseFuture ??= _openDatabase());
    var migratedLegacyData = false;
    final value = await database.transaction((transaction) async {
      final loaded = await _loadOrMigrateState(transaction);
      migratedLegacyData = loaded.migrated;
      final updatedValue = action(loaded.state);
      await transaction.update(
        _stateTable,
        {'state_json': jsonEncode(loaded.state.toJson())},
        where: 'account_id = ?',
        whereArgs: [accountId],
      );
      return updatedValue;
    });
    if (migratedLegacyData || !_cleanedLegacyAccounts.contains(accountId)) {
      await _removeLegacyLedgerPreferences();
      _cleanedLegacyAccounts.add(accountId);
    }
    return value;
  }

  Future<Database> _openDatabase() async {
    final database = await _databaseOpener();
    await database.execute(
      'CREATE TABLE IF NOT EXISTS $_stateTable ('
      'account_id TEXT PRIMARY KEY NOT NULL, '
      'state_json TEXT NOT NULL)',
    );
    return database;
  }

  Future<({_LocalLedgerState state, bool migrated})> _loadOrMigrateState(
    Transaction transaction,
  ) async {
    final rows = await transaction.query(
      _stateTable,
      columns: ['state_json'],
      where: 'account_id = ?',
      whereArgs: [accountId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final decoded = jsonDecode(rows.single['state_json']! as String);
      if (decoded is! Map<String, dynamic>) {
        throw const LocalLedgerException('invalid_local_data');
      }
      return (state: _LocalLedgerState.fromJson(decoded), migrated: false);
    }

    final prefs = await SharedPreferences.getInstance();
    final state = _LocalLedgerState(
      records: _readLegacyList(
        prefs.getString(_storageKey),
        'invalid_local_data',
      ),
      outbox: _readLegacyList(prefs.getString(_outboxKey), 'invalid_outbox'),
      remoteSnapshots: _readLegacyList(
        prefs.getString(_remoteSnapshotsKey),
        'invalid_remote_snapshots',
      ),
      conflicts: _readLegacyList(
        prefs.getString(_conflictsKey),
        'invalid_conflicts',
      ),
      cursor: _readLegacyCursor(prefs.getString(_cursorKey)),
    );
    await transaction.insert(_stateTable, {
      'account_id': accountId,
      'state_json': jsonEncode(state.toJson()),
    });
    final migrated = [
      _storageKey,
      _outboxKey,
      _remoteSnapshotsKey,
      _conflictsKey,
      _cursorKey,
    ].any((key) => prefs.containsKey(key));
    return (state: state, migrated: migrated);
  }

  List<Map<String, dynamic>> _readLegacyList(String? stored, String errorCode) {
    if (stored == null || stored.isEmpty) return [];
    final decoded = jsonDecode(stored);
    if (decoded is! List) throw LocalLedgerException(errorCode);
    return decoded
        .whereType<Map>()
        .map(
          (entry) => entry.map((key, value) => MapEntry(key.toString(), value)),
        )
        .toList(growable: true);
  }

  int _readLegacyCursor(String? stored) {
    if (stored == null) return 0;
    final parsed = int.tryParse(stored);
    if (parsed == null || parsed < 0) {
      throw const LocalLedgerException('invalid_sync_cursor');
    }
    return parsed;
  }

  Future<void> _removeLegacyLedgerPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
    await prefs.remove(_outboxKey);
    await prefs.remove(_remoteSnapshotsKey);
    await prefs.remove(_conflictsKey);
    await prefs.remove(_cursorKey);
  }

  void _queueOperation(
    _LocalLedgerState state, {
    required String operationId,
    required LocalActivityRecord record,
    required String operationType,
    int? expectedVersion,
    String? conflictId,
  }) {
    if (state.outbox.any(
      (operation) => operation['operationId'] == operationId,
    )) {
      return;
    }
    state.outbox.add({
      'operationId': operationId,
      'recordId': record.id,
      'operationType': operationType,
      'payload': record.toJson(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'expectedVersion': expectedVersion,
      'conflictId': conflictId,
      'acknowledged': false,
    });
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}

class _LocalLedgerState {
  _LocalLedgerState({
    required this.records,
    required this.outbox,
    required this.remoteSnapshots,
    required this.conflicts,
    required this.cursor,
  });

  final List<Map<String, dynamic>> records;
  final List<Map<String, dynamic>> outbox;
  final List<Map<String, dynamic>> remoteSnapshots;
  final List<Map<String, dynamic>> conflicts;
  int cursor;

  factory _LocalLedgerState.fromJson(Map<String, dynamic> json) =>
      _LocalLedgerState(
        records: _maps(json['records']),
        outbox: _maps(json['outbox']),
        remoteSnapshots: _maps(json['remoteSnapshots']),
        conflicts: _maps(json['conflicts']),
        cursor: (json['cursor'] as num?)?.toInt() ?? 0,
      );

  Map<String, Object?> toJson() => {
    'records': records,
    'outbox': outbox,
    'remoteSnapshots': remoteSnapshots,
    'conflicts': conflicts,
    'cursor': cursor,
  };

  static List<Map<String, dynamic>> _maps(dynamic value) {
    if (value is! List) return [];
    return value
        .whereType<Map>()
        .map(
          (entry) => entry.map(
            (key, itemValue) => MapEntry(key.toString(), itemValue),
          ),
        )
        .toList(growable: true);
  }
}

class LocalLedgerConflict {
  const LocalLedgerConflict({
    required this.id,
    required this.recordId,
    required this.expectedVersion,
    required this.remoteVersion,
    required this.localRecord,
    required this.remoteRecord,
    required this.resolving,
  });

  final String id;
  final String recordId;
  final int? expectedVersion;
  final int remoteVersion;
  final Map<String, dynamic> localRecord;
  final Map<String, dynamic> remoteRecord;
  final bool resolving;

  LocalLedgerConflict copyWith({
    Map<String, dynamic>? localRecord,
    bool? resolving,
  }) => LocalLedgerConflict(
    id: id,
    recordId: recordId,
    expectedVersion: expectedVersion,
    remoteVersion: remoteVersion,
    localRecord: localRecord ?? this.localRecord,
    remoteRecord: remoteRecord,
    resolving: resolving ?? this.resolving,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'recordId': recordId,
    'expectedVersion': expectedVersion,
    'remoteVersion': remoteVersion,
    'localRecord': localRecord,
    'remoteRecord': remoteRecord,
    'resolving': resolving,
  };

  factory LocalLedgerConflict.fromJson(Map<String, dynamic> json) =>
      LocalLedgerConflict(
        id: json['id'] as String,
        recordId: json['recordId'] as String,
        expectedVersion: (json['expectedVersion'] as num?)?.toInt(),
        remoteVersion: (json['remoteVersion'] as num).toInt(),
        localRecord: Map<String, dynamic>.from(json['localRecord'] as Map),
        remoteRecord: Map<String, dynamic>.from(json['remoteRecord'] as Map),
        resolving: json['resolving'] as bool? ?? false,
      );
}

import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/ledger_time_zone.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';

class LocalLedgerException implements Exception {
  const LocalLedgerException(this.code);

  final String code;

  @override
  String toString() => 'LocalLedgerException: $code';
}

class LocalLedgerRepository {
  LocalLedgerRepository({required this.accountId});

  final String accountId;

  String get _storageKey => 'upward.localLedger.$accountId.records.v1';
  String get _cursorKey => 'upward.localLedger.$accountId.cursor.v1';
  String get _remoteSnapshotsKey =>
      'upward.localLedger.$accountId.remoteSnapshots.v1';
  String get _conflictsKey => 'upward.localLedger.$accountId.conflicts.v1';
  String get _habitsKey => 'upward.localLedger.$accountId.habits.v1';
  String get _onboardingStateKey =>
      'upward.localLedger.$accountId.onboarding.v1';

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
    if (quantity == 0 &&
        habit.measurementType == HabitMeasurementType.booleanValue) {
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

    final prefs = await SharedPreferences.getInstance();
    final records = await load();
    records.add(record);
    await prefs.setString(
      _storageKey,
      jsonEncode(records.map((entry) => entry.toJson()).toList()),
    );
    return record;
  }

  Future<List<LocalActivityRecord>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_storageKey);
    if (stored == null || stored.isEmpty) return [];
    final decoded = jsonDecode(stored);
    if (decoded is! List) {
      throw const LocalLedgerException('invalid_local_data');
    }
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(LocalActivityRecord.fromJson)
        .toList(growable: true);
  }

  Future<int> readCursor() async {
    final prefs = await SharedPreferences.getInstance();
    final cursor = prefs.getString(_cursorKey);
    if (cursor == null) return 0;
    final parsed = int.tryParse(cursor);
    if (parsed == null || parsed < 0) {
      throw const LocalLedgerException('invalid_sync_cursor');
    }
    return parsed;
  }

  Future<Set<String>> loadPendingRecordIds() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('upward.localLedger.$accountId.outbox.v1');
    if (stored == null || stored.isEmpty) return {};
    final decoded = jsonDecode(stored);
    if (decoded is! List) {
      throw const LocalLedgerException('invalid_outbox');
    }
    return decoded
        .whereType<Map>()
        .where((operation) => operation['acknowledged'] != true)
        .map((operation) => operation['recordId'])
        .whereType<String>()
        .toSet();
  }

  Future<List<LocalLedgerConflict>> loadConflicts() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_conflictsKey);
    if (stored == null || stored.isEmpty) return [];
    final decoded = jsonDecode(stored);
    if (decoded is! List) {
      throw const LocalLedgerException('invalid_conflicts');
    }
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(LocalLedgerConflict.fromJson)
        .toList(growable: false);
  }

  Future<bool> hasConflictForRecord(String recordId) async =>
      (await loadConflicts()).any((conflict) => conflict.recordId == recordId);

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
    final prefs = await SharedPreferences.getInstance();
    final conflicts = await loadConflicts();
    final existingById = conflicts.where((item) => item.id == conflictId);
    final existingByRecord = conflicts.where(
      (item) => item.recordId == recordId,
    );
    if (preserveResolution &&
        existingById.isNotEmpty &&
        existingById.first.resolving) {
      return;
    }
    final existing = existingById.isNotEmpty
        ? existingById.first
        : existingByRecord.isNotEmpty
        ? existingByRecord.first
        : null;
    final localSnapshot = existing == null ? localRecord : existing.localRecord;
    final updatedConflict = LocalLedgerConflict(
      id: conflictId,
      recordId: recordId,
      expectedVersion: expectedVersion,
      remoteVersion: remoteVersion.toInt(),
      localRecord: localSnapshot,
      remoteRecord: remoteRecord,
      resolving: false,
    );
    final updatedConflicts = [
      for (final conflict in conflicts)
        if (conflict.id != conflictId && conflict.recordId != recordId)
          conflict,
      updatedConflict,
    ];
    await prefs.setString(
      _conflictsKey,
      jsonEncode(updatedConflicts.map((item) => item.toJson()).toList()),
    );

    final outboxKey = 'upward.localLedger.$accountId.outbox.v1';
    final storedOutbox = prefs.getString(outboxKey);
    if (storedOutbox != null && storedOutbox.isNotEmpty) {
      final operations = (jsonDecode(storedOutbox) as List)
          .whereType<Map>()
          .map(
            (entry) =>
                entry.map((key, value) => MapEntry(key.toString(), value)),
          )
          .where((operation) => operation['recordId'] != recordId)
          .toList(growable: false);
      await prefs.setString(outboxKey, jsonEncode(operations));
    }
  }

  Future<void> mergeRemoteConflicts(List<Map<String, dynamic>> remote) async {
    final existingConflicts = await loadConflicts();
    for (final conflict in remote) {
      final conflictId = conflict['conflictId'] as String;
      if (existingConflicts.any(
        (item) => item.id == conflictId && item.resolving,
      )) {
        continue;
      }
      final localRecord = conflict['localRecord'];
      final remoteRecord = conflict['remoteRecord'];
      if (localRecord is! Map<String, dynamic> ||
          remoteRecord is! Map<String, dynamic>) {
        throw const LocalLedgerException('invalid_remote_conflict');
      }
      await captureConflict(
        conflictId: conflictId,
        recordId: conflict['recordId'] as String,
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
    final prefs = await SharedPreferences.getInstance();
    final conflicts = await loadConflicts();
    final matches = conflicts.where((item) => item.id == conflictId);
    if (matches.isEmpty) {
      throw const LocalLedgerException('conflict_not_found');
    }
    final conflict = matches.first;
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

    final records = await load();
    final recordIndex = records.indexWhere(
      (record) => record.id == conflict.recordId,
    );
    if (recordIndex < 0) {
      records.add(chosenRecord);
    } else {
      records[recordIndex] = chosenRecord;
    }
    await prefs.setString(
      _storageKey,
      jsonEncode(records.map((record) => record.toJson()).toList()),
    );

    final outboxKey = 'upward.localLedger.$accountId.outbox.v1';
    final storedOutbox = prefs.getString(outboxKey);
    final operations = storedOutbox == null || storedOutbox.isEmpty
        ? <Map<String, Object?>>[]
        : (jsonDecode(storedOutbox) as List)
              .whereType<Map>()
              .map(
                (entry) =>
                    entry.map((key, value) => MapEntry(key.toString(), value)),
              )
              .where((operation) => operation['recordId'] != conflict.recordId)
              .map((operation) => Map<String, Object?>.from(operation))
              .toList();
    final operationId = _uuidV4();
    operations.add({
      'operationId': operationId,
      'recordId': conflict.recordId,
      'operationType': 'RESOLVE',
      'payload': chosenRecord.toJson(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'expectedVersion': remoteVersion,
      'conflictId': conflict.id,
      'acknowledged': false,
    });
    await prefs.setString(outboxKey, jsonEncode(operations));

    final updatedConflicts = conflicts
        .map(
          (item) => item.id == conflictId
              ? item.copyWith(
                  localRecord: chosenRecord.toJson(),
                  resolving: true,
                )
              : item,
        )
        .toList(growable: false);
    await prefs.setString(
      _conflictsKey,
      jsonEncode(updatedConflicts.map((item) => item.toJson()).toList()),
    );
  }

  Future<void> completeConflictResolution(String conflictId) async {
    final prefs = await SharedPreferences.getInstance();
    final conflicts = await loadConflicts();
    await prefs.setString(
      _conflictsKey,
      jsonEncode(
        conflicts
            .where((item) => item.id != conflictId)
            .map((item) => item.toJson())
            .toList(),
      ),
    );
  }

  Future<void> applyRemoteChange({
    required int cursor,
    required Map<String, dynamic> recordJson,
  }) async {
    final record = LocalActivityRecord.fromJson(recordJson);
    if (record.accountId != accountId || cursor <= 0) {
      throw const LocalLedgerException('invalid_remote_change');
    }

    final prefs = await SharedPreferences.getInstance();
    final currentCursor = await readCursor();
    if (cursor <= currentCursor) return;

    final pendingRecordIds = await loadPendingRecordIds();
    final records = await load();
    if (pendingRecordIds.contains(record.id)) {
      final storedSnapshots = prefs.getString(_remoteSnapshotsKey);
      final snapshots = storedSnapshots == null || storedSnapshots.isEmpty
          ? <Map<String, Object?>>[]
          : (jsonDecode(storedSnapshots) as List)
                .whereType<Map>()
                .map(
                  (entry) => entry.map(
                    (key, value) => MapEntry(key.toString(), value),
                  ),
                )
                .toList();
      if (!snapshots.any((entry) => entry['cursor'] == cursor)) {
        snapshots.add({'cursor': cursor, 'record': record.toJson()});
        await prefs.setString(_remoteSnapshotsKey, jsonEncode(snapshots));
      }
    } else {
      final index = records.indexWhere((entry) => entry.id == record.id);
      if (index < 0) {
        records.add(record);
      } else {
        records[index] = record;
      }
      await prefs.setString(
        _storageKey,
        jsonEncode(records.map((entry) => entry.toJson()).toList()),
      );
    }

    await prefs.setString(_cursorKey, cursor.toString());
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
            quantity != 1)) {
      throw const LocalLedgerException('invalid_quantity');
    }
    if (habit.unit.trim().isEmpty) {
      throw const LocalLedgerException('invalid_unit');
    }

    final prefs = await SharedPreferences.getInstance();
    final records = await load();
    final index = records.indexWhere((record) => record.id == recordId);
    if (index < 0 || records[index].habitId != habit.id) {
      throw const LocalLedgerException('record_not_found');
    }
    final record = records[index];
    if (await hasConflictForRecord(recordId)) {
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
    records[index] = updated;
    await prefs.setString(
      _storageKey,
      jsonEncode(records.map((entry) => entry.toJson()).toList()),
    );
    return updated;
  }

  Future<LocalActivityRecord> voidRecord(String recordId) async {
    final prefs = await SharedPreferences.getInstance();
    final records = await load();
    final index = records.indexWhere((record) => record.id == recordId);
    if (index < 0) {
      throw const LocalLedgerException('record_not_found');
    }
    final record = records[index];
    if (await hasConflictForRecord(recordId)) {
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
    records[index] = updated;
    await prefs.setString(
      _storageKey,
      jsonEncode(records.map((entry) => entry.toJson()).toList()),
    );
    return updated;
  }

  Future<void> queueCreate(LocalActivityRecord record) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'upward.localLedger.$accountId.outbox.v1';
    final stored = prefs.getString(key);
    final operations = stored == null || stored.isEmpty
        ? <Map<String, Object?>>[]
        : (jsonDecode(stored) as List)
              .whereType<Map>()
              .map(
                (entry) =>
                    entry.map((key, value) => MapEntry(key.toString(), value)),
              )
              .toList();
    final operationId = record.id;
    if (!operations.any(
      (operation) => operation['operationId'] == operationId,
    )) {
      operations.add({
        'operationId': operationId,
        'recordId': record.id,
        'operationType': 'CREATE',
        'payload': record.toJson(),
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'expectedVersion': null,
        'conflictId': null,
        'acknowledged': false,
      });
      await prefs.setString(key, jsonEncode(operations));
    }
  }

  Future<void> queueEdit(LocalActivityRecord record) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'upward.localLedger.$accountId.outbox.v1';
    final stored = prefs.getString(key);
    final operations = stored == null || stored.isEmpty
        ? <Map<String, Object?>>[]
        : (jsonDecode(stored) as List)
              .whereType<Map>()
              .map(
                (entry) =>
                    entry.map((key, value) => MapEntry(key.toString(), value)),
              )
              .toList();
    final operationId = _uuidV4();
    operations.add({
      'operationId': operationId,
      'recordId': record.id,
      'operationType': 'EDIT',
      'payload': record.toJson(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'expectedVersion': record.version - 1,
      'conflictId': null,
      'acknowledged': false,
    });
    await prefs.setString(key, jsonEncode(operations));
  }

  Future<void> queueVoid(LocalActivityRecord record) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'upward.localLedger.$accountId.outbox.v1';
    final stored = prefs.getString(key);
    final operations = stored == null || stored.isEmpty
        ? <Map<String, Object?>>[]
        : (jsonDecode(stored) as List)
              .whereType<Map>()
              .map(
                (entry) =>
                    entry.map((key, value) => MapEntry(key.toString(), value)),
              )
              .toList();
    final existingVoid = operations.any(
      (operation) =>
          operation['recordId'] == record.id &&
          operation['operationType'] == 'VOID',
    );
    if (existingVoid) return;
    final operationId = _uuidV4();
    if (!operations.any(
      (operation) => operation['operationId'] == operationId,
    )) {
      operations.add({
        'operationId': operationId,
        'recordId': record.id,
        'operationType': 'VOID',
        'payload': record.toJson(),
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'expectedVersion': record.version - 1,
        'conflictId': null,
        'acknowledged': false,
      });
      await prefs.setString(key, jsonEncode(operations));
    }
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

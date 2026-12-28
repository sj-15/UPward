import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';
import 'package:upward_mobile/ledger/ledger_time_zone.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';

const _timeZoneId = 'Asia/Kolkata';

({DateTime date, DateTime instant}) _currentOccurrence() {
  final now = DateTime.now();
  final date = LedgerTimeZone.today(_timeZoneId, instant: now);
  return (
    date: date,
    instant: LedgerTimeZone.occurrenceForDate(
      date: date,
      now: now,
      timeZoneId: _timeZoneId,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'persists Boolean, Count and Quantity records across repository instances',
    () async {
      const booleanHabit = FirstHabit(
        id: 'boolean-habit',
        domainKey: 'health',
        name: 'Workout',
        behaviourType: HabitBehaviourType.positive,
        measurementType: HabitMeasurementType.booleanValue,
        unit: 'session',
        target: 1,
        targetOperator: HabitTargetOperator.atLeast,
        scheduleKind: HabitScheduleKind.daily,
        frequencyCount: 1,
      );
      const countHabit = FirstHabit(
        id: 'count-habit',
        domainKey: 'career',
        name: 'Solve problems',
        behaviourType: HabitBehaviourType.positive,
        measurementType: HabitMeasurementType.count,
        unit: 'problems',
        target: 3,
        targetOperator: HabitTargetOperator.atLeast,
        scheduleKind: HabitScheduleKind.daily,
        frequencyCount: 1,
      );
      const quantityHabit = FirstHabit(
        id: 'quantity-habit',
        domainKey: 'knowledge',
        name: 'Read',
        behaviourType: HabitBehaviourType.positive,
        measurementType: HabitMeasurementType.quantity,
        unit: 'pages',
        target: 10,
        targetOperator: HabitTargetOperator.atLeast,
        scheduleKind: HabitScheduleKind.daily,
        frequencyCount: 1,
      );

      final ledger = LocalLedgerRepository(accountId: 'account-a');
      final occurrence = _currentOccurrence();
      await ledger.create(
        habit: booleanHabit,
        quantity: 1,
        activityDate: occurrence.date,
        occurredAt: occurrence.instant,
        sourceTimeZone: _timeZoneId,
      );
      await ledger.create(
        habit: countHabit,
        quantity: 1,
        activityDate: occurrence.date,
        occurredAt: occurrence.instant,
        sourceTimeZone: _timeZoneId,
      );
      await ledger.create(
        habit: quantityHabit,
        quantity: 10,
        activityDate: occurrence.date,
        occurredAt: occurrence.instant,
        sourceTimeZone: _timeZoneId,
      );

      final restored = await LocalLedgerRepository(accountId: 'account-a')
          .load();
      expect(restored, hasLength(3));
      expect(
        restored.map((record) => record.quantity),
        containsAll([1, 1, 10]),
      );
      expect(
        restored.map((record) => record.verificationStatus),
        everyElement(LocalVerificationStatus.userReported),
      );
      expect(
        restored.every((record) => record.source.name == 'manual'),
        isTrue,
      );
      expect(
        restored.every((record) => record.accountId == 'account-a'),
        isTrue,
      );
      expect(
        restored.every((record) => record.modificationHistory.length == 1),
        isTrue,
      );
    },
  );

  test('loads only the account-scoped local ledger', () async {
    const habit = FirstHabit(
      id: 'count-habit',
      domainKey: 'career',
      name: 'Solve problems',
      behaviourType: HabitBehaviourType.positive,
      measurementType: HabitMeasurementType.count,
      unit: 'problems',
      target: 3,
      targetOperator: HabitTargetOperator.atLeast,
      scheduleKind: HabitScheduleKind.daily,
      frequencyCount: 1,
    );
    final occurrence = _currentOccurrence();

    await LocalLedgerRepository(accountId: 'account-a').create(
      habit: habit,
      quantity: 1,
      activityDate: occurrence.date,
      occurredAt: occurrence.instant,
      sourceTimeZone: _timeZoneId,
    );

    expect(await LocalLedgerRepository(accountId: 'account-b').load(), isEmpty);
  });

  test('rejects a future local activity date', () async {
    const habit = FirstHabit(
      id: 'count-habit',
      domainKey: 'career',
      name: 'Solve problems',
      behaviourType: HabitBehaviourType.positive,
      measurementType: HabitMeasurementType.count,
      unit: 'problems',
      target: 3,
      targetOperator: HabitTargetOperator.atLeast,
      scheduleKind: HabitScheduleKind.daily,
      frequencyCount: 1,
    );
    final now = DateTime.now();
    final tomorrow = LedgerTimeZone.today(
      _timeZoneId,
      instant: now,
    ).add(const Duration(days: 1));
    final futureOccurrence = LedgerTimeZone.occurrenceForDate(
      date: tomorrow,
      now: now,
      timeZoneId: _timeZoneId,
    );

    await expectLater(
      LocalLedgerRepository(accountId: 'account-a').create(
        habit: habit,
        quantity: 1,
        activityDate: tomorrow,
        occurredAt: futureOccurrence,
        sourceTimeZone: _timeZoneId,
      ),
      throwsA(
        isA<LocalLedgerException>().having(
          (error) => error.code,
          'code',
          'future_activity_date',
        ),
      ),
    );
  });

  test('uses the profile time zone for the fixed activity date', () async {
    const habit = FirstHabit(
      id: 'count-habit',
      domainKey: 'career',
      name: 'Solve problems',
      behaviourType: HabitBehaviourType.positive,
      measurementType: HabitMeasurementType.count,
      unit: 'problems',
      target: 3,
      targetOperator: HabitTargetOperator.atLeast,
      scheduleKind: HabitScheduleKind.daily,
      frequencyCount: 1,
    );
    final occurrence = DateTime.utc(2026, 1, 1, 1);
    final record = await LocalLedgerRepository(accountId: 'account-a').create(
      habit: habit,
      quantity: 1,
      activityDate: DateTime(2025, 12, 31),
      occurredAt: occurrence,
      sourceTimeZone: 'America/Los_Angeles',
    );

    expect(record.localActivityDate, '2025-12-31');
  });

  test(
    'retains older backdated records and marks them non-qualifying',
    () async {
      const habit = FirstHabit(
        id: 'count-habit',
        domainKey: 'career',
        name: 'Solve problems',
        behaviourType: HabitBehaviourType.positive,
        measurementType: HabitMeasurementType.count,
        unit: 'problems',
        target: 3,
        targetOperator: HabitTargetOperator.atLeast,
        scheduleKind: HabitScheduleKind.daily,
        frequencyCount: 1,
      );
      const timeZoneId = 'Asia/Kolkata';
      final now = DateTime.now();
      final today = LedgerTimeZone.today(timeZoneId, instant: now);
      final oldDate = today.subtract(const Duration(days: 8));
      final oldOccurrence = LedgerTimeZone.occurrenceForDate(
        date: oldDate,
        now: now,
        timeZoneId: timeZoneId,
      );
      final ledger = LocalLedgerRepository(accountId: 'account-a');
      final oldRecord = await ledger.create(
        habit: habit,
        quantity: 1,
        activityDate: oldDate,
        occurredAt: oldOccurrence,
        sourceTimeZone: timeZoneId,
      );
      final recentDate = today.subtract(const Duration(days: 7));
      final recentOccurrence = LedgerTimeZone.occurrenceForDate(
        date: recentDate,
        now: now,
        timeZoneId: timeZoneId,
      );
      final recentRecord = await ledger.create(
        habit: habit,
        quantity: 1,
        activityDate: recentDate,
        occurredAt: recentOccurrence,
        sourceTimeZone: timeZoneId,
      );

      expect(oldRecord.isQualifying, isFalse);
      expect(recentRecord.isQualifying, isTrue);
      expect(
        (await ledger.loadHistoryForHabit(habit.id)).map((record) => record.id),
        containsAll([oldRecord.id, recentRecord.id]),
      );
    },
  );

  test('filters active records for one habit and local date', () async {
    const habit = FirstHabit(
      id: 'quantity-habit',
      domainKey: 'knowledge',
      name: 'Read',
      behaviourType: HabitBehaviourType.positive,
      measurementType: HabitMeasurementType.quantity,
      unit: 'pages',
      target: 10,
      targetOperator: HabitTargetOperator.atLeast,
      scheduleKind: HabitScheduleKind.daily,
      frequencyCount: 1,
    );
    final occurrence = _currentOccurrence();
    final ledger = LocalLedgerRepository(accountId: 'account-a');

    await ledger.create(
      habit: habit,
      quantity: 10,
      activityDate: occurrence.date,
      occurredAt: occurrence.instant,
      sourceTimeZone: _timeZoneId,
    );

    expect(
      await ledger.loadForHabitAndDate(habit.id, occurrence.date),
      hasLength(1),
    );
    expect(
      await ledger.loadForHabitAndDate(
        habit.id,
        occurrence.date.subtract(const Duration(days: 1)),
      ),
      isEmpty,
    );
  });

  test(
    'quantity edits append history and remain queued through void',
    () async {
      const habit = FirstHabit(
        id: 'count-habit',
        domainKey: 'career',
        name: 'Solve problems',
        behaviourType: HabitBehaviourType.positive,
        measurementType: HabitMeasurementType.count,
        unit: 'problems',
        target: 3,
        targetOperator: HabitTargetOperator.atLeast,
        scheduleKind: HabitScheduleKind.daily,
        frequencyCount: 1,
      );
      final ledger = LocalLedgerRepository(accountId: 'account-a');
      final occurrence = _currentOccurrence();
      final record = await ledger.create(
        habit: habit,
        quantity: 2,
        activityDate: occurrence.date,
        occurredAt: occurrence.instant,
        sourceTimeZone: _timeZoneId,
      );

      final edited = await ledger.editQuantity(
        recordId: record.id,
        habit: habit,
        quantity: 5,
      );
      await ledger.queueEdit(edited);

      expect(edited.quantity, 5);
      expect(edited.recordedInstant, record.recordedInstant);
      expect(edited.modificationHistory, hasLength(2));
      expect(edited.modificationHistory.last.changeType, 'EDITED');
      expect(edited.modificationHistory.last.previousValue, 2);
      expect(edited.modificationHistory.last.resultingValue, 5);
      expect(edited.modificationHistory.last.actor, 'account-a');
      expect(edited.version, 2);
      final history = await ledger.loadHistoryForHabit(habit.id);
      expect(history, hasLength(1));
      expect(history.single.quantity, 5);

      final preferences = await SharedPreferences.getInstance();
      final operations = jsonDecode(
        preferences.getString('upward.localLedger.account-a.outbox.v1')!,
      ) as List;
      expect(operations.map((entry) => entry['operationType']), ['EDIT']);

      final voided = await ledger.voidRecord(record.id);
      await ledger.queueVoid(voided);
      expect(
        (await ledger.loadHistoryForHabit(habit.id)).single.status,
        LocalActivityStatus.voided,
      );
      expect(
        (await ledger.load()).single.modificationHistory.last.changeType,
        'VOIDED',
      );
      expect((await ledger.load()).single.version, 3);
    },
  );

  test('void is append-only and keeps the prior value and actor', () async {
    const habit = FirstHabit(
      id: 'count-habit',
      domainKey: 'career',
      name: 'Solve problems',
      behaviourType: HabitBehaviourType.positive,
      measurementType: HabitMeasurementType.count,
      unit: 'problems',
      target: 3,
      targetOperator: HabitTargetOperator.atLeast,
      scheduleKind: HabitScheduleKind.daily,
      frequencyCount: 1,
    );
    final ledger = LocalLedgerRepository(accountId: 'account-a');
    final occurrence = _currentOccurrence();
    final record = await ledger.create(
      habit: habit,
      quantity: 1,
      activityDate: occurrence.date,
      occurredAt: occurrence.instant,
      sourceTimeZone: _timeZoneId,
    );

    final voided = await ledger.voidRecord(record.id);

    expect(voided.status, LocalActivityStatus.voided);
    expect(voided.quantity, 1);
    expect(voided.modificationHistory, hasLength(2));
    expect(voided.modificationHistory.last.changeType, 'VOIDED');
    expect(voided.modificationHistory.last.previousValue, 1);
    expect(voided.modificationHistory.last.actor, 'account-a');
    expect(voided.modificationHistory.last.previousStatus, 'ACTIVE');
    expect(voided.modificationHistory.last.resultingStatus, 'VOIDED');
    expect(
      await ledger.loadForHabitAndDate(habit.id, occurrence.date),
      isEmpty,
    );
  });

  test(
    'conflict keeps both versions and queues an explicit resolution',
    () async {
      const habit = FirstHabit(
        id: 'count-habit',
        domainKey: 'career',
        name: 'Solve problems',
        behaviourType: HabitBehaviourType.positive,
        measurementType: HabitMeasurementType.count,
        unit: 'problems',
        target: 3,
        targetOperator: HabitTargetOperator.atLeast,
        scheduleKind: HabitScheduleKind.daily,
        frequencyCount: 1,
      );
      final ledger = LocalLedgerRepository(accountId: 'account-a');
      final occurrence = _currentOccurrence();
      final created = await ledger.create(
        habit: habit,
        quantity: 2,
        activityDate: occurrence.date,
        occurredAt: occurrence.instant,
        sourceTimeZone: _timeZoneId,
      );
      final local = await ledger.editQuantity(
        recordId: created.id,
        habit: habit,
        quantity: 5,
      );
      await ledger.queueEdit(local);
      final remote = {
        ...created.toJson(),
        'quantity': 7,
        'version': 4,
        'modificationHistory': [
          ...created.toJson()['modificationHistory'] as List,
        ],
      };

      await ledger.captureConflict(
        conflictId: 'conflict-1',
        recordId: created.id,
        localRecord: local.toJson(),
        remoteRecord: remote,
        expectedVersion: 1,
      );

      final conflict = (await ledger.loadConflicts()).single;
      expect(conflict.localRecord['quantity'], 5);
      expect(conflict.remoteRecord['quantity'], 7);
      expect(await ledger.loadPendingRecordIds(), isEmpty);
      await expectLater(
        ledger.editQuantity(recordId: created.id, habit: habit, quantity: 6),
        throwsA(
          isA<LocalLedgerException>().having(
            (error) => error.code,
            'code',
            'record_conflicted',
          ),
        ),
      );

      await ledger.queueConflictResolution(
        conflictId: conflict.id,
        keepLocal: true,
      );

      final prefs = await SharedPreferences.getInstance();
      final operations = jsonDecode(
        prefs.getString('upward.localLedger.account-a.outbox.v1')!,
      ) as List;
      expect(operations.single['operationType'], 'RESOLVE');
      expect(operations.single['expectedVersion'], 4);
      expect(operations.single['conflictId'], conflict.id);
      expect((await ledger.load()).single.quantity, 5);
      expect((await ledger.load()).single.version, 5);
      expect((await ledger.loadConflicts()).single.resolving, isTrue);

      await ledger.completeConflictResolution(conflict.id);
      expect(await ledger.loadConflicts(), isEmpty);
    },
  );
}

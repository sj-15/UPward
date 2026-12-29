import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';
import 'package:upward_mobile/ledger/ledger_time_zone.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';

import '../support/test_ledger_database.dart';

import 'package:upward_mobile/today/ledger_conflict_screen.dart';

const _habit = FirstHabit(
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

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestLedgerDatabase.reset();
  });

  testWidgets('shows both versions and queues an explicit server resolution', (
    tester,
  ) async {
    final ledger = testLedger('account-a');
    final now = DateTime.now();
    const timeZoneId = 'Asia/Kolkata';
    final today = LedgerTimeZone.today(timeZoneId, instant: now);
    final occurrence = LedgerTimeZone.occurrenceForDate(
      date: today,
      now: now,
      timeZoneId: timeZoneId,
    );
    final localRecord = LocalActivityRecord(
      id: 'record-1',
      accountId: 'account-a',
      habitId: _habit.id,
      localActivityDate: today.toIso8601String().split('T').first,
      occurrenceInstant: occurrence.toUtc().toIso8601String(),
      recordedInstant: now.toUtc().toIso8601String(),
      sourceTimeZone: timeZoneId,
      quantity: 5,
      unit: _habit.unit,
      source: LocalActivitySource.manual,
      verificationStatus: LocalVerificationStatus.userReported,
      status: LocalActivityStatus.active,
      modificationHistory: const [],
      version: 2,
    );
    final remoteRecord = {...localRecord.toJson(), 'quantity': 7, 'version': 4};
    final conflict = LocalLedgerConflict(
      id: 'conflict-1',
      recordId: localRecord.id,
      expectedVersion: 1,
      remoteVersion: 4,
      localRecord: Map<String, dynamic>.from(localRecord.toJson()),
      remoteRecord: Map<String, dynamic>.from(remoteRecord),
      resolving: false,
    );
    await tester.runAsync(
      () => TestLedgerDatabase.seedState('account-a', {
        'records': [localRecord.toJson()],
        'outbox': <Map<String, Object?>>[],
        'remoteSnapshots': <Map<String, Object?>>[],
        'conflicts': [conflict.toJson()],
        'cursor': 0,
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LedgerConflictScreen(
          ledgerRepository: ledger,
          onResolutionQueued: () async {},
          onRetrySync: () async {},
        ),
      ),
    );
    await settleInitialDatabase(
      tester,
      find.textContaining('This device: 5 problems'),
    );

    expect(find.text('This device: 5 problems · Active'), findsOneWidget);
    expect(find.text('Server: 7 problems · Active'), findsOneWidget);
    await tester.tap(find.text('Use server version'));
    await settleInitialDatabase(
      tester,
      find.text('Resolution is waiting to sync.'),
    );

    expect(find.text('Resolution is waiting to sync.'), findsOneWidget);
    final operations = await ledger.loadPendingOperations();
    expect(operations.single['operationType'], 'RESOLVE');
    expect(operations.single['expectedVersion'], 4);
    expect((await ledger.load()).single.quantity, 7);
  });
}

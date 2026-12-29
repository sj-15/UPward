import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/ledger_time_zone.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';

import '../support/test_ledger_database.dart';

import 'package:upward_mobile/today/habit_detail_screen.dart';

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

  testWidgets('record history displays provenance and supports edit and void', (
    tester,
  ) async {
    final ledger = testLedger('account-a');
    final now = DateTime.now();
    const timeZoneId = 'Asia/Kolkata';
    final activityDate = LedgerTimeZone.today(
      timeZoneId,
      instant: now,
    ).subtract(const Duration(days: 8));
    final record = LocalActivityRecord(
      id: 'record-1',
      accountId: 'account-a',
      habitId: _habit.id,
      localActivityDate: activityDate.toIso8601String().split('T').first,
      occurrenceInstant: LedgerTimeZone.occurrenceForDate(
        date: activityDate,
        now: now,
        timeZoneId: timeZoneId,
      ).toUtc().toIso8601String(),
      recordedInstant: now.toUtc().toIso8601String(),
      sourceTimeZone: timeZoneId,
      quantity: 2,
      unit: _habit.unit,
      source: LocalActivitySource.manual,
      verificationStatus: LocalVerificationStatus.userReported,
      status: LocalActivityStatus.active,
      version: 1,
      modificationHistory: [
        LocalModificationEntry(
          changeType: 'CREATED',
          previousValue: null,
          resultingValue: 2,
          changeInstant: now.toUtc().toIso8601String(),
          actor: 'account-a',
          resultingStatus: 'ACTIVE',
        ),
      ],
    );
    await tester.runAsync(
      () => TestLedgerDatabase.seedState('account-a', {
        'records': [record.toJson()],
        'outbox': [
          {
            'operationId': 'create-operation',
            'recordId': record.id,
            'operationType': 'CREATE',
            'payload': record.toJson(),
            'createdAt': now.toUtc().toIso8601String(),
            'expectedVersion': null,
            'conflictId': null,
            'acknowledged': false,
          },
        ],
        'remoteSnapshots': <Map<String, Object?>>[],
        'conflicts': <Map<String, Object?>>[],
        'cursor': 0,
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: HabitDetailScreen(
          habit: _habit,
          ledgerRepository: ledger,
          onRecordsChanged: () async {},
        ),
      ),
    );
    await settleInitialDatabase(tester, find.text('1 records'));
    await tester.tap(find.text('Record history'));

    final recordKey = ValueKey('record-${record.id}');
    await settleInitialDatabase(tester, find.byKey(recordKey));
    await tester.tap(find.byKey(recordKey));
    await tester.pumpAndSettle();
    expect(find.text('Manual · User-reported'), findsOneWidget);
    expect(find.text('Active · Non-qualifying'), findsOneWidget);
    expect(find.textContaining('Non-qualifying'), findsNWidgets(2));
    expect(find.text('Created · 2 problems'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('edit-record-${record.id}')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('record-quantity-input')),
      '5',
    );
    await tester.tap(find.byKey(const ValueKey('save-record-edit')));
    await settleInitialDatabase(tester, find.textContaining('Edited'));

    expect((await ledger.load()).single.quantity, 5);
    expect(
      (await ledger.load()).single.modificationHistory.last.changeType,
      'EDITED',
    );
    expect(find.text('Edited · 2 problems → 5 problems'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('void-record-${record.id}')));
    await settleInitialDatabase(tester, find.textContaining('Voided'));

    final stored = (await ledger.load()).single;
    expect(stored.status, LocalActivityStatus.voided);
    expect(stored.modificationHistory.last.changeType, 'VOIDED');
    expect(stored.modificationHistory.last.previousStatus, 'ACTIVE');
    expect(stored.modificationHistory.last.resultingStatus, 'VOIDED');
    expect(find.text('Voided · Non-qualifying'), findsOneWidget);
    expect(find.text('Voided · Active → Voided'), findsOneWidget);

    final operations = await ledger.loadPendingOperations();
    expect(operations.map((entry) => entry['operationType']), [
      'CREATE',
      'EDIT',
      'VOID',
    ]);
  });
}

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';
import 'package:upward_mobile/ledger/ledger_time_zone.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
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
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('record history displays provenance and supports edit and void', (
    tester,
  ) async {
    final ledger = LocalLedgerRepository(accountId: 'account-a');
    final now = DateTime.now();
    const timeZoneId = 'Asia/Kolkata';
    final activityDate = LedgerTimeZone.today(
      timeZoneId,
      instant: now,
    ).subtract(const Duration(days: 8));
    final record = await ledger.create(
      habit: _habit,
      quantity: 2,
      activityDate: activityDate,
      occurredAt: LedgerTimeZone.occurrenceForDate(
        date: activityDate,
        now: now,
        timeZoneId: timeZoneId,
      ),
      sourceTimeZone: timeZoneId,
    );
    await ledger.queueCreate(record);

    await tester.pumpWidget(
      MaterialApp(
        home: HabitDetailScreen(
          habit: _habit,
          ledgerRepository: ledger,
          onRecordsChanged: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record history'));
    await tester.pumpAndSettle();

    final recordKey = ValueKey('record-${record.id}');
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
    await tester.pumpAndSettle();

    expect((await ledger.load()).single.quantity, 5);
    expect(
      (await ledger.load()).single.modificationHistory.last.changeType,
      'EDITED',
    );
    expect(find.text('Edited · 2 problems → 5 problems'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('void-record-${record.id}')));
    await tester.pumpAndSettle();

    final stored = (await ledger.load()).single;
    expect(stored.status, LocalActivityStatus.voided);
    expect(stored.modificationHistory.last.changeType, 'VOIDED');
    expect(stored.modificationHistory.last.previousStatus, 'ACTIVE');
    expect(stored.modificationHistory.last.resultingStatus, 'VOIDED');
    expect(find.text('Voided · Non-qualifying'), findsOneWidget);
    expect(find.text('Voided · Active → Voided'), findsOneWidget);

    final preferences = await SharedPreferences.getInstance();
    final operations = jsonDecode(
      preferences.getString('upward.localLedger.account-a.outbox.v1')!,
    ) as List;
    expect(operations.map((entry) => entry['operationType']), [
      'CREATE',
      'EDIT',
      'VOID',
    ]);
  });
}

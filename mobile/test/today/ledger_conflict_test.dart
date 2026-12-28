import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';
import 'package:upward_mobile/ledger/ledger_time_zone.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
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
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows both versions and queues an explicit server resolution', (
    tester,
  ) async {
    final ledger = LocalLedgerRepository(accountId: 'account-a');
    final now = DateTime.now();
    const timeZoneId = 'Asia/Kolkata';
    final today = LedgerTimeZone.today(timeZoneId, instant: now);
    final occurrence = LedgerTimeZone.occurrenceForDate(
      date: today,
      now: now,
      timeZoneId: timeZoneId,
    );
    final created = await ledger.create(
      habit: _habit,
      quantity: 2,
      activityDate: today,
      occurredAt: occurrence,
      sourceTimeZone: timeZoneId,
    );
    final local = await ledger.editQuantity(
      recordId: created.id,
      habit: _habit,
      quantity: 5,
    );
    await ledger.captureConflict(
      conflictId: 'conflict-1',
      recordId: created.id,
      localRecord: local.toJson(),
      remoteRecord: {...created.toJson(), 'quantity': 7, 'version': 4},
      expectedVersion: 1,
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
    await tester.pumpAndSettle();

    expect(find.text('This device: 5 problems · Active'), findsOneWidget);
    expect(find.text('Server: 7 problems · Active'), findsOneWidget);
    await tester.tap(find.text('Use server version'));
    await tester.pumpAndSettle();

    expect(find.text('Resolution is waiting to sync.'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final operations = jsonDecode(
      prefs.getString('upward.localLedger.account-a.outbox.v1')!,
    ) as List;
    expect(operations.single['operationType'], 'RESOLVE');
    expect(operations.single['expectedVersion'], 4);
    expect((await ledger.load()).single.quantity, 7);
  });
}

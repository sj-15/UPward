import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/ledger_push_repository.dart';
import 'package:upward_mobile/onboarding/onboarding_repository.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
import 'package:upward_mobile/today/today_screen.dart';

import '../support/test_ledger_database.dart';

const _booleanHabit = {
  'id': 'boolean-habit',
  'domainKey': 'health',
  'name': 'Workout',
  'behaviourType': 'POSITIVE',
  'measurementType': 'BOOLEAN',
  'unit': 'session',
  'target': 1,
  'targetOperator': 'AT_LEAST',
  'scheduleKind': 'DAILY',
  'frequencyCount': 1,
};

const _countHabit = {
  'id': 'count-habit',
  'domainKey': 'career',
  'name': 'Solve problems',
  'behaviourType': 'POSITIVE',
  'measurementType': 'COUNT',
  'unit': 'problems',
  'target': 3,
  'targetOperator': 'AT_LEAST',
  'scheduleKind': 'DAILY',
  'frequencyCount': 1,
};

const _quantityHabit = {
  'id': 'quantity-habit',
  'domainKey': 'knowledge',
  'name': 'Read',
  'behaviourType': 'POSITIVE',
  'measurementType': 'QUANTITY',
  'unit': 'pages',
  'target': 10,
  'targetOperator': 'AT_LEAST',
  'scheduleKind': 'DAILY',
  'frequencyCount': 1,
};

OnboardingState _state() => const OnboardingState(
  currentStep: OnboardingStep.complete,
  selectedDomains: [
    OnboardingDomainSelection(domainKey: 'health'),
    OnboardingDomainSelection(domainKey: 'career'),
    OnboardingDomainSelection(domainKey: 'knowledge'),
  ],
  timeZoneId: 'Asia/Kolkata',
  weekStartDay: WeekStartDay.monday,
);

OnboardingRepository _repository(List<Map<String, Object?>> habits) =>
    OnboardingRepository(
      baseUri: Uri.parse('https://localhost'),
      readSessionToken: () async => 'test-token',
      httpClient: MockClient(
        (_) async => http.Response(jsonEncode(habits), 200),
      ),
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestLedgerDatabase.reset();
  });

  testWidgets('Boolean control saves once and Undo voids locally', (
    tester,
  ) async {
    final ledger = testLedger('test-account');
    await tester.pumpWidget(
      MaterialApp(
        home: TodayScreen(
          initialState: _state(),
          repository: _repository([_booleanHabit]),
          accountId: 'test-account',
          ledgerRepository: ledger,
          onSignOut: () async {},
        ),
      ),
    );
    await settleInitialDatabase(tester, find.byTooltip('Log Workout'));

    final syncedIcon = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.sync),
    );
    final syncedColor = (syncedIcon.icon as Icon).color;

    await tester.tap(find.byTooltip('Log Workout'));
    await settleInitialDatabase(tester, find.text('Saved on this device'));

    expect(await ledger.load(), hasLength(1));
    expect(find.text('Saved on this device'), findsOneWidget);
    expect(find.textContaining('Today: Logged'), findsOneWidget);
    expect(find.byTooltip('Sync pending. Tap to retry'), findsOneWidget);
    final pendingIcon = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.sync),
    );
    expect((pendingIcon.icon as Icon).color, isNot(syncedColor));

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    final records = await ledger.load();
    expect(records.single.status, LocalActivityStatus.voided);
  });

  testWidgets('cached habits allow logging after an offline restart', (
    tester,
  ) async {
    final ledger = testLedger('test-account');
    await ledger.cacheHabits([FirstHabit.fromJson(_booleanHabit)]);
    final repository = OnboardingRepository(
      baseUri: Uri.parse('https://localhost'),
      readSessionToken: () async => 'test-token',
      httpClient: MockClient(
        (_) async => throw const SocketException('offline'),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TodayScreen(
          initialState: _state(),
          repository: repository,
          accountId: 'test-account',
          ledgerRepository: ledger,
          onSignOut: () async {},
        ),
      ),
    );
    await settleInitialDatabase(tester, find.byTooltip('Log Workout'));

    expect(find.byTooltip('Log Workout'), findsOneWidget);
    await tester.tap(find.byTooltip('Log Workout'));
    await tester.pumpAndSettle();

    expect((await ledger.load()).single.habitId, 'boolean-habit');
    expect(find.text('Saved on this device'), findsOneWidget);
  });

  testWidgets(
    'Saved banner times out even with accessible navigation enabled',
    (tester) async {
      final ledger = testLedger('test-account');
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(accessibleNavigation: true),
            child: TodayScreen(
              initialState: _state(),
              repository: _repository([_booleanHabit]),
              accountId: 'test-account',
              ledgerRepository: ledger,
              onSignOut: () async {},
            ),
          ),
        ),
      );
      await settleInitialDatabase(tester, find.byTooltip('Log Workout'));
      await tester.tap(find.byTooltip('Log Workout'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));

      expect(find.text('Saved on this device'), findsNothing);
      expect(await ledger.load(), hasLength(1));
    },
  );

  testWidgets('Count control adds one and persists the increment', (
    tester,
  ) async {
    final ledger = testLedger('test-account');
    await tester.pumpWidget(
      MaterialApp(
        home: TodayScreen(
          initialState: _state(),
          repository: _repository([_countHabit]),
          accountId: 'test-account',
          ledgerRepository: ledger,
          onSignOut: () async {},
        ),
      ),
    );
    await settleInitialDatabase(tester, find.byTooltip('Add 1 problems'));

    await tester.tap(find.byTooltip('Add 1 problems'));
    await settleInitialDatabase(tester, find.text('Saved on this device'));

    final records = await ledger.load();
    expect(records, hasLength(1));
    expect(records.single.quantity, 1);
  });

  testWidgets('Quantity preset saves with the sheet in two interactions', (
    tester,
  ) async {
    final ledger = testLedger('test-account');
    await tester.pumpWidget(
      MaterialApp(
        home: TodayScreen(
          initialState: _state(),
          repository: _repository([_quantityHabit]),
          accountId: 'test-account',
          ledgerRepository: ledger,
          onSignOut: () async {},
        ),
      ),
    );
    await settleInitialDatabase(tester, find.widgetWithText(TextButton, 'Log'));

    await tester.tap(find.widgetWithText(TextButton, 'Log'));
    await settleInitialDatabase(tester, find.text('10 pages'));
    await tester.tap(find.text('10 pages'));
    await tester.pumpAndSettle();

    final records = await ledger.load();
    expect(records, hasLength(1));
    expect(records.single.quantity, 10);
  });

  testWidgets('certificate failure keeps the log local and pending', (
    tester,
  ) async {
    final ledger = testLedger('test-account');
    final push = LedgerPushRepository(
      baseUri: Uri.parse('https://localhost'),
      accountId: 'test-account',
      readSessionToken: () async => 'test-token',
      httpClient: MockClient((_) async => throw HandshakeException('bad cert')),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TodayScreen(
          initialState: _state(),
          repository: _repository([_booleanHabit]),
          accountId: 'test-account',
          ledgerRepository: ledger,
          pushRepository: push,
          onSignOut: () async {},
        ),
      ),
    );
    await settleInitialDatabase(tester, find.byTooltip('Log Workout'));

    await tester.tap(find.byTooltip('Log Workout'));
    await tester.pumpAndSettle();

    expect(await ledger.load(), hasLength(1));
    expect(await ledger.loadPendingRecordIds(), hasLength(1));
    expect(find.text('Saved on this device'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.byTooltip('Sync pending. Tap to retry'), findsOneWidget);
    expect(
      find.text('Saved on this device. Sync will retry when connected.'),
      findsNothing,
    );

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect((await ledger.load()).single.status, LocalActivityStatus.voided);
    expect(find.text('Log undone'), findsOneWidget);
    expect(find.byTooltip('Sync pending. Tap to retry'), findsOneWidget);
  });

  testWidgets('server errors mark the AppBar sync icon without hiding Undo', (
    tester,
  ) async {
    final ledger = testLedger('test-account');
    final push = LedgerPushRepository(
      baseUri: Uri.parse('https://localhost'),
      accountId: 'test-account',
      readSessionToken: () async => 'test-token',
      httpClient: MockClient(
        (_) async => http.Response('temporarily unavailable', 503),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TodayScreen(
          initialState: _state(),
          repository: _repository([_booleanHabit]),
          accountId: 'test-account',
          ledgerRepository: ledger,
          pushRepository: push,
          onSignOut: () async {},
        ),
      ),
    );
    await settleInitialDatabase(tester, find.byTooltip('Log Workout'));

    await tester.tap(find.byTooltip('Log Workout'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Sync pending. Tap to retry'), findsOneWidget);
    expect(find.text('Saved on this device'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect((await ledger.load()).single.status, LocalActivityStatus.voided);
    expect(find.text('Log undone'), findsOneWidget);
  });
}

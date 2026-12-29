import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_ledger_database.dart';

import 'package:upward_mobile/onboarding/domain_selection_screen.dart';
import 'package:upward_mobile/onboarding/first_habit_screen.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
import 'package:upward_mobile/onboarding/onboarding_repository.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';
import 'package:upward_mobile/today/today_screen.dart';

const _habit = {
  'id': 'ba7446ba-fd68-45b1-b2ed-6ce49c824311',
  'domainKey': 'career',
  'name': 'Solve a problem',
  'behaviourType': 'POSITIVE',
  'measurementType': 'COUNT',
  'unit': 'problems',
  'target': 1,
  'targetOperator': 'AT_LEAST',
  'scheduleKind': 'DAILY',
  'frequencyCount': 1,
  'sourceTemplateKey': 'career.solve_problem',
  'sourceTemplateVersion': 1,
};

OnboardingRepository _repository(
  Future<http.Response> Function(http.Request request) handler,
) => OnboardingRepository(
  baseUri: Uri.parse('https://localhost:18443'),
  readSessionToken: () async => 'test-token',
  httpClient: MockClient(handler),
);

void main() {
  testWidgets(
    'cached onboarding and habits allow logging after offline restart',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await TestLedgerDatabase.reset();
      final ledger = testLedger('test-account');
      await ledger.cacheOnboardingState(
        const OnboardingState(
          currentStep: OnboardingStep.complete,
          selectedDomains: [OnboardingDomainSelection(domainKey: 'career')],
          timeZoneId: 'Asia/Kolkata',
        ),
      );
      await ledger.cacheHabits([FirstHabit.fromJson(_habit)]);
      final repository = _repository((_) async {
        throw http.ClientException('offline');
      });
      addTearDown(repository.close);

      await tester.pumpWidget(
        MaterialApp(
          home: DomainSelectionScreen(
            repository: repository,
            accountId: 'test-account',
            ledgerRepository: ledger,
            onSignOut: () async {},
          ),
        ),
      );
      await settleInitialDatabase(tester, find.byTooltip('Add 1 problems'));

      expect(find.text('Today\'s habits'), findsOneWidget);
      expect(find.byTooltip('Add 1 problems'), findsOneWidget);
      await tester.tap(find.byTooltip('Add 1 problems'));
      await tester.pumpAndSettle();

      final records = await ledger.load();
      expect(records, hasLength(1));
      expect(records.single.habitId, _habit['id']);
    },
  );

  testWidgets('template description is copied, editable, and saved', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, dynamic>? postedPayload;
    final repository = _repository((request) async {
      if (request.method == 'GET' && request.url.path.endsWith('suggestions')) {
        return http.Response(
          jsonEncode([
            {
              'templateKey': 'career.solve_problem',
              'templateVersion': 1,
              'domainKey': 'career',
              'name': 'Solve a problem',
              'description': 'Practice a problem-solving skill.',
              'behaviourType': 'POSITIVE',
              'measurementType': 'COUNT',
              'unit': 'problems',
              'target': 1,
              'targetOperator': 'AT_LEAST',
              'scheduleKind': 'DAILY',
              'frequencyCount': 1,
            },
          ]),
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('first-habits')) {
        return http.Response('[]', 200);
      }
      if (request.method == 'POST' &&
          request.url.path.endsWith('first-habits')) {
        postedPayload = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({..._habit, 'description': postedPayload!['description']}),
          200,
        );
      }
      return http.Response('not found', 404);
    });
    addTearDown(repository.close);

    await tester.pumpWidget(
      MaterialApp(
        home: FirstHabitScreen(
          initialState: _firstHabitState(),
          repository: repository,
          onSignOut: () async {},
          onComplete: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use and edit'));
    await tester.pumpAndSettle();

    final descriptionField = tester.widget<TextField>(
      find.byKey(const ValueKey('first-habit-description')),
    );
    expect(
      descriptionField.controller!.text,
      'Practice a problem-solving skill.',
    );
    await tester.enterText(
      find.byKey(const ValueKey('first-habit-description')),
      'Practice one interview question.',
    );
    final addButton = find.widgetWithText(FilledButton, 'Add habit');
    await tester.ensureVisible(addButton);
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    expect(postedPayload?['templateKey'], 'career.solve_problem');
    expect(postedPayload?['description'], 'Practice one interview question.');
    expect(find.text('Practice one interview question.'), findsOneWidget);
  });

  testWidgets('skip persists an explicit choice when there are no habits', (
    tester,
  ) async {
    Map<String, dynamic>? savedPayload;
    final repository = _repository((request) async {
      if (request.method == 'GET' && request.url.path.endsWith('suggestions')) {
        return http.Response('[]', 200);
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('first-habits')) {
        return http.Response('[]', 200);
      }
      if (request.method == 'PUT' && request.url.path == '/api/onboarding') {
        savedPayload = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode(savedPayload), 200);
      }
      return http.Response('not found', 404);
    });
    addTearDown(repository.close);
    OnboardingState? completedState;

    await tester.pumpWidget(
      MaterialApp(
        home: FirstHabitScreen(
          initialState: _firstHabitState(),
          repository: repository,
          onSignOut: () async {},
          onComplete: (state) => completedState = state,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
          .onPressed,
      isNull,
    );

    await tester.ensureVisible(find.text('Skip for now'));
    await tester.tap(find.text('Skip for now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(savedPayload?['currentStep'], 'COMPLETE');
    expect(savedPayload?['skipForNow'], isTrue);
    expect(completedState?.currentStep, OnboardingStep.complete);
    expect(completedState?.skipForNow, isTrue);
  });

  testWidgets('user can create a custom domain and continue', (tester) async {
    const deviceChannel = MethodChannel('com.upward/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceChannel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(deviceChannel, null));
    Map<String, dynamic>? savedPayload;
    final repository = _repository((request) async {
      if (request.method == 'GET' && request.url.path == '/api/onboarding') {
        return http.Response(
          jsonEncode({
            'currentStep': 'DOMAINS',
            'selectedDomains': <Object?>[],
            'timeZoneId': null,
            'weekStartDay': 'MONDAY',
            'primaryObjective': null,
            'skipForNow': false,
          }),
          200,
        );
      }
      if (request.method == 'PUT' && request.url.path == '/api/onboarding') {
        savedPayload = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode(savedPayload), 200);
      }
      return http.Response('not found', 404);
    });
    addTearDown(repository.close);

    await tester.pumpWidget(
      MaterialApp(
        home: DomainSelectionScreen(
          repository: repository,
          accountId: 'test-account',
          onSignOut: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create your own'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Creative work');
    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(savedPayload?['currentStep'], 'BASICS');
    final domains = savedPayload?['selectedDomains'] as List<dynamic>;
    expect(domains, hasLength(1));
    expect(
      (domains.single as Map<String, dynamic>)['domainKey'],
      startsWith('custom:'),
    );
    expect(
      (domains.single as Map<String, dynamic>)['customName'],
      'Creative work',
    );
    expect(find.text('A few basics'), findsOneWidget);
  });

  testWidgets('completed accounts resume directly on Today with their habit', (
    tester,
  ) async {
    final repository = _repository((request) async {
      if (request.method == 'GET' && request.url.path == '/api/onboarding') {
        return http.Response(
          jsonEncode({
            'currentStep': 'COMPLETE',
            'selectedDomains': [
              {'domainKey': 'career', 'customName': null},
            ],
            'timeZoneId': 'Asia/Kolkata',
            'weekStartDay': 'MONDAY',
            'primaryObjective': 'Prepare for interviews',
            'skipForNow': false,
          }),
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('first-habits')) {
        return http.Response(jsonEncode([_habit]), 200);
      }
      return http.Response('not found', 404);
    });
    addTearDown(repository.close);

    await tester.pumpWidget(
      MaterialApp(
        home: DomainSelectionScreen(
          repository: repository,
          accountId: 'test-account',
          onSignOut: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('What should I do today?'), findsOneWidget);
    expect(find.text('Prepare for interviews'), findsOneWidget);
    expect(find.text('Solve a problem'), findsOneWidget);
  });

  testWidgets('accounts at profile basics resume with saved choices', (
    tester,
  ) async {
    const deviceChannel = MethodChannel('com.upward/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceChannel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(deviceChannel, null));
    final repository = _repository((request) async {
      if (request.method == 'GET' && request.url.path == '/api/onboarding') {
        return http.Response(
          jsonEncode({..._firstHabitJson(), 'currentStep': 'BASICS'}),
          200,
        );
      }
      return http.Response('not found', 404);
    });
    addTearDown(repository.close);

    await tester.pumpWidget(
      MaterialApp(
        home: DomainSelectionScreen(
          repository: repository,
          accountId: 'test-account',
          onSignOut: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A few basics'), findsOneWidget);
    expect(find.text('Prepare for interviews'), findsOneWidget);
    expect(find.text('Asia/Kolkata'), findsAtLeastNWidgets(1));
  });

  testWidgets('saved habit enables Done and routes to Today', (tester) async {
    Map<String, dynamic>? savedPayload;
    final repository = _repository((request) async {
      if (request.method == 'GET' && request.url.path == '/api/onboarding') {
        return http.Response(jsonEncode(_firstHabitJson()), 200);
      }
      if (request.method == 'GET' && request.url.path.endsWith('suggestions')) {
        return http.Response('[]', 200);
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('first-habits')) {
        return http.Response(jsonEncode([_habit]), 200);
      }
      if (request.method == 'PUT' && request.url.path == '/api/onboarding') {
        savedPayload = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode(savedPayload), 200);
      }
      return http.Response('not found', 404);
    });
    addTearDown(repository.close);

    await tester.pumpWidget(
      MaterialApp(
        home: DomainSelectionScreen(
          repository: repository,
          accountId: 'test-account',
          onSignOut: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Done'));
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 100));

    expect(savedPayload?['currentStep'], 'COMPLETE');
    expect(savedPayload?['skipForNow'], isFalse);
    expect(find.text('What should I do today?'), findsOneWidget);
    expect(find.text('Solve a problem'), findsOneWidget);
  });

  testWidgets('custom-domain-only habit completes and appears on Today', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const customDomainKey = 'custom:123e4567-e89b-12d3-a456-426614174000';
    Map<String, dynamic>? postedHabit;
    Map<String, dynamic>? savedOnboarding;
    Map<String, dynamic>? savedHabit;
    OnboardingState? completedState;
    final repository = _repository((request) async {
      if (request.method == 'GET' && request.url.path == '/api/onboarding') {
        return http.Response(
          jsonEncode(
            _firstHabitJson(
              domains: const [
                {'domainKey': customDomainKey, 'customName': 'Creative work'},
              ],
            ),
          ),
          200,
        );
      }
      if (request.method == 'GET' && request.url.path.endsWith('suggestions')) {
        return http.Response('[]', 200);
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('first-habits')) {
        return http.Response(
          jsonEncode(savedHabit == null ? [] : [savedHabit]),
          200,
        );
      }
      if (request.method == 'POST' &&
          request.url.path.endsWith('first-habits')) {
        postedHabit = jsonDecode(request.body) as Map<String, dynamic>;
        savedHabit = {
          ..._habit,
          'id': 'cba23f69-8c03-455b-a9d1-54b346784fe3',
          'domainKey': postedHabit!['domainKey'],
          'name': postedHabit!['name'],
          'description': postedHabit!['description'],
          'sourceTemplateKey': null,
          'sourceTemplateVersion': null,
        };
        return http.Response(jsonEncode(savedHabit), 200);
      }
      if (request.method == 'PUT' && request.url.path == '/api/onboarding') {
        savedOnboarding = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            ...savedOnboarding!,
            'selectedDomains': [
              {'domainKey': customDomainKey, 'customName': 'Creative work'},
            ],
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });
    addTearDown(repository.close);
    await tester.pumpWidget(
      MaterialApp(
        home: FirstHabitScreen(
          initialState: _firstHabitState(
            domains: const [
              OnboardingDomainSelection(
                domainKey: customDomainKey,
                customName: 'Creative work',
              ),
            ],
          ),
          repository: repository,
          onSignOut: () async {},
          onComplete: (state) => completedState = state,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('No suggestions for your selected domains yet.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Make my own'));
    await tester.pumpAndSettle();
    expect(find.text('Habit name'), findsOneWidget);
    expect(find.text('Creative work'), findsAtLeastNWidgets(1));

    await tester.enterText(
      find.byType(TextField).first,
      'Practice a presentation',
    );
    await tester.ensureVisible(find.text('Add habit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add habit'));
    await tester.pumpAndSettle();
    expect(postedHabit?['domainKey'], customDomainKey);
    expect(postedHabit?['templateKey'], isNull);
    expect(find.text('Practice a presentation'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pump(const Duration(seconds: 1));
    expect(savedOnboarding?['currentStep'], 'COMPLETE');
    expect(savedOnboarding?['skipForNow'], isFalse);
    expect(completedState, isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        home: TodayScreen(
          initialState: completedState!,
          repository: repository,
          accountId: 'test-account',
          onSignOut: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Practice a presentation'), findsOneWidget);
    expect(find.textContaining('Creative work'), findsOneWidget);
  });
}

OnboardingState _firstHabitState({
  List<OnboardingDomainSelection> domains = const [
    OnboardingDomainSelection(domainKey: 'career'),
  ],
}) => OnboardingState(
  currentStep: OnboardingStep.firstHabit,
  selectedDomains: domains,
  timeZoneId: 'Asia/Kolkata',
  weekStartDay: WeekStartDay.monday,
  primaryObjective: 'Prepare for interviews',
);

Map<String, Object?> _firstHabitJson({
  List<Map<String, Object?>> domains = const [
    {'domainKey': 'career', 'customName': null},
  ],
}) => {
  'currentStep': 'FIRST_HABIT',
  'selectedDomains': domains,
  'timeZoneId': 'Asia/Kolkata',
  'weekStartDay': 'MONDAY',
  'primaryObjective': 'Prepare for interviews',
  'skipForNow': false,
};

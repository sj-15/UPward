import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:upward_mobile/auth/auth_service.dart';
import 'package:upward_mobile/main.dart';

void main() {
  testWidgets('new users are prompted for age before Google sign-in', (
    tester,
  ) async {
    final service = AuthService(
      baseUri: Uri.parse('https://localhost:8443'),
      googleAuthenticator: _FakeGoogleAuthenticator(),
      credentialStore: _EmptyCredentialStore(),
      httpClient: MockClient(
        (_) async => throw StateError('unexpected request'),
      ),
    );
    addTearDown(service.close);

    await tester.pumpWidget(UpwardApp(authService: service));
    await tester.pumpAndSettle();

    expect(
      find.text('You must be at least 18 years old to continue.'),
      findsOneWidget,
    );
    expect(find.text('Choose date of birth'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('session restore failures do not log credentials or headers', (
    tester,
  ) async {
    const token = 'private-test-session-token';
    final service = AuthService(
      baseUri: Uri.parse('https://localhost:8443'),
      googleAuthenticator: _FakeGoogleAuthenticator(),
      credentialStore: _StoredCredentialStore(token),
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $token');
        throw http.ClientException('authorization: Bearer $token');
      }),
    );
    addTearDown(service.close);

    final originalDebugPrint = debugPrint;
    final debugMessages = <String>[];
    debugPrint = (message, {wrapWidth}) {
      if (message != null) debugMessages.add(message);
    };
    try {
      await tester.pumpWidget(UpwardApp(authService: service));
      await tester.pumpAndSettle();

      expect(debugMessages, isEmpty);
      expect(
        find.text('Could not verify your session. Check your connection.'),
        findsOneWidget,
      );
    } finally {
      debugPrint = originalDebugPrint;
    }
  });

  testWidgets('sign-in request exception details are not logged', (
    tester,
  ) async {
    const secret = 'private-test-session-secret';
    var requestCount = 0;
    final service = AuthService(
      baseUri: Uri.parse('https://localhost:8443'),
      googleAuthenticator: _FakeGoogleAuthenticator('google-id-token'),
      credentialStore: _EmptyCredentialStore(),
      now: () => DateTime.now().toUtc().add(const Duration(days: 2)),
      httpClient: MockClient((_) async {
        requestCount++;
        throw http.ClientException('Authorization: Bearer $secret');
      }),
    );
    addTearDown(service.close);

    final originalDebugPrint = debugPrint;
    final debugMessages = <String>[];
    debugPrint = (message, {wrapWidth}) {
      if (message != null) debugMessages.add(message);
    };
    try {
      await tester.pumpWidget(UpwardApp(authService: service));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose date of birth'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.text('I agree to the Terms of Use (development draft)'),
      );
      await tester.tap(
        find.text('I agree to the Terms of Use (development draft)'),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue,
      );
      await tester.ensureVisible(find.text('Continue with Google'));
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Continue with Google'),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(requestCount, 1);
      expect(debugMessages, ['Sign-in API request failed.']);
      expect(debugMessages.join('\n'), isNot(contains('authorization')));
      expect(debugMessages.join('\n'), isNot(contains(secret)));
    } finally {
      debugPrint = originalDebugPrint;
    }
  });

  testWidgets('terms acceptance is separate from the privacy notice', (
    tester,
  ) async {
    final service = AuthService(
      baseUri: Uri.parse('https://localhost:8443'),
      googleAuthenticator: _FakeGoogleAuthenticator(),
      credentialStore: _EmptyCredentialStore(),
      httpClient: MockClient((_) async => throw StateError('unexpected')),
    );
    addTearDown(service.close);

    await tester.pumpWidget(UpwardApp(authService: service));
    await tester.pumpAndSettle();
    expect(
      find.text('I agree to the Terms of Use (development draft)'),
      findsOneWidget,
    );

    await tester.tap(find.text('Privacy Notice'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Google verifies your sign-in'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Read Terms of Use'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('These draft terms apply to this development build.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('separate from the Privacy Notice'),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
  });
}

class _FakeGoogleAuthenticator implements GoogleAuthenticator {
  _FakeGoogleAuthenticator([this.token]);

  final String? token;

  @override
  Future<String?> signIn() async => token;

  @override
  Future<void> signOut() async {}
}

class _EmptyCredentialStore implements SessionCredentialStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<String?> readAccountId() async => null;

  @override
  Future<void> write(String token) async {}

  @override
  Future<void> writeAccountId(String accountId) async {}

  @override
  Future<void> delete() async {}
}

class _StoredCredentialStore implements SessionCredentialStore {
  _StoredCredentialStore(this.token);

  final String token;

  @override
  Future<String?> read() async => token;

  @override
  Future<String?> readAccountId() async => null;

  @override
  Future<void> write(String value) async {}

  @override
  Future<void> writeAccountId(String accountId) async {}

  @override
  Future<void> delete() async {}
}

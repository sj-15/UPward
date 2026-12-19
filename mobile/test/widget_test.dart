import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
      httpClient:
          MockClient((_) async => throw StateError('unexpected request')),
    );
    addTearDown(service.close);

    await tester.pumpWidget(UpwardApp(authService: service));
    await tester.pumpAndSettle();

    expect(find.text('You must be at least 18 years old to continue.'),
        findsOneWidget);
    expect(find.text('Choose date of birth'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('sign-in screen exposes a privacy notice', (tester) async {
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
    await tester.tap(find.text('Privacy Notice'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('not a complete privacy notice'),
      findsOneWidget,
    );

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not a complete privacy notice'), findsNothing);
  });

  testWidgets('debug action copies the saved session token', (tester) async {
    const token = 'test-session-token';
    final service = AuthService(
      baseUri: Uri.parse('https://localhost:8443'),
      googleAuthenticator: _FakeGoogleAuthenticator(),
      credentialStore: _StoredCredentialStore(token),
      httpClient: MockClient(
        (_) async => http.Response('{"id":"account-uuid"}', 200),
      ),
    );
    addTearDown(service.close);

    final clipboardCalls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardCalls.add(call);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(UpwardApp(authService: service));
    await tester.pumpAndSettle();
    expect(find.text('Copy session token (debug only)'), findsOneWidget);

    await tester.tap(find.text('Copy session token (debug only)'));
    await tester.pumpAndSettle();

    expect(clipboardCalls, hasLength(1));
    expect(clipboardCalls.single.arguments, {'text': token});
    expect(find.text(token), findsNothing);
    expect(
      find.text('Session token copied. Treat it like a password.'),
      findsOneWidget,
    );
  });

  testWidgets('debug action prints the saved session token on request',
      (tester) async {
    const token = 'test-session-token';
    final service = AuthService(
      baseUri: Uri.parse('https://localhost:8443'),
      googleAuthenticator: _FakeGoogleAuthenticator(),
      credentialStore: _StoredCredentialStore(token),
      httpClient: MockClient(
        (_) async => http.Response('{"id":"account-uuid"}', 200),
      ),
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

      await tester.tap(find.text('Print session token (debug only)'));
      await tester.pumpAndSettle();

      expect(debugMessages, ['UPWARD_SESSION_TOKEN=$token']);
      expect(find.text(token), findsNothing);
      expect(
        find.textContaining('printed to the debug console'),
        findsOneWidget,
      );
    } finally {
      debugPrint = originalDebugPrint;
    }
  });
}

class _FakeGoogleAuthenticator implements GoogleAuthenticator {
  @override
  Future<String?> signIn() async => null;

  @override
  Future<void> signOut() async {}
}

class _EmptyCredentialStore implements SessionCredentialStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String token) async {}

  @override
  Future<void> delete() async {}
}

class _StoredCredentialStore implements SessionCredentialStore {
  _StoredCredentialStore(this.token);

  final String token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async {}

  @override
  Future<void> delete() async {}
}

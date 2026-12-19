import 'package:flutter_test/flutter_test.dart';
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

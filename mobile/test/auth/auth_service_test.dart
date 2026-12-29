import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:upward_mobile/auth/auth_service.dart';

void main() {
  final today = DateTime.utc(2026, 6, 15);

  test(
    'underage date is rejected before Google, network, or storage access',
    () async {
      final google = _FakeGoogleAuthenticator();
      final store = _MemoryCredentialStore();
      var requestCount = 0;
      final service = _service(
        google: google,
        store: store,
        now: () => today,
        client: MockClient((_) async {
          requestCount++;
          return http.Response('', 500);
        }),
      );

      await expectLater(
        service.signInWithGoogle(birthDate: DateTime(2008, 6, 16)),
        throwsA(isA<AgeRestrictionException>()),
      );

      expect(google.signInCalls, 0);
      expect(requestCount, 0);
      expect(store.token, isNull);
      service.close();
    },
  );

  test(
    'leap-day birthday reaches the server on the February 28 boundary',
    () async {
      final google = _FakeGoogleAuthenticator()..idToken = 'google-id-token';
      final service = _service(
        google: google,
        store: _MemoryCredentialStore(),
        now: () => DateTime.utc(2026, 2, 28, 12),
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'token': 'server-session-token',
              'expiresAt': '2026-03-30T00:00:00Z',
              'user': {'id': 'account-uuid'},
            }),
            200,
          ),
        ),
      );

      final user = await service.signInWithGoogle(
        birthDate: DateTime(2008, 2, 29),
      );

      expect(user?.id, 'account-uuid');
      expect(google.signInCalls, 1);
      service.close();
    },
  );

  test('day after leap-day age boundary remains underage', () async {
    final google = _FakeGoogleAuthenticator();
    final service = _service(
      google: google,
      store: _MemoryCredentialStore(),
      now: () => DateTime.utc(2026, 2, 28, 12),
      client: MockClient((_) async => http.Response('', 500)),
    );

    await expectLater(
      service.signInWithGoogle(birthDate: DateTime(2008, 3, 1)),
      throwsA(isA<AgeRestrictionException>()),
    );

    expect(google.signInCalls, 0);
    service.close();
  });

  test(
    'eligible sign-in stores session and restart restores it from the server',
    () async {
      final google = _FakeGoogleAuthenticator()..idToken = 'google-id-token';
      final store = _MemoryCredentialStore();
      String? sentBirthDate;
      final signInService = _service(
        google: google,
        store: store,
        now: () => today,
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          sentBirthDate = body['birthDate'] as String;
          return http.Response(
            jsonEncode({
              'token': 'server-session-token',
              'expiresAt': '2026-07-15T00:00:00Z',
              'user': {'id': 'account-uuid'},
            }),
            200,
          );
        }),
      );

      final signedIn = await signInService.signInWithGoogle(
        birthDate: DateTime(2008, 6, 15),
      );

      expect(signedIn?.id, 'account-uuid');
      expect(sentBirthDate, '2008-06-15');
      expect(store.token, 'server-session-token');
      expect(store.accountId, 'account-uuid');
      signInService.close();

      final restartedService = _service(
        google: google,
        store: store,
        now: () => today,
        client: MockClient((request) async {
          expect(request.url.path, '/api/auth/me');
          expect(
            request.headers['authorization'],
            'Bearer server-session-token',
          );
          return http.Response(jsonEncode({'id': 'account-uuid'}), 200);
        }),
      );

      expect((await restartedService.restoreSession())?.id, 'account-uuid');
      restartedService.close();
    },
  );

  test('session restoration uses the cached identity while offline', () async {
    final store = _MemoryCredentialStore()
      ..token = 'server-session-token'
      ..accountId = 'account-uuid';
    final service = _service(
      google: _FakeGoogleAuthenticator(),
      store: store,
      now: () => today,
      client: MockClient((_) async => throw http.ClientException('offline')),
    );

    expect((await service.restoreSession())?.id, 'account-uuid');
    service.close();
  });

  test(
    'sign-out revokes remotely before clearing the stored credential',
    () async {
      final google = _FakeGoogleAuthenticator();
      final store = _MemoryCredentialStore()..token = 'session-token';
      final service = _service(
        google: google,
        store: store,
        now: () => today,
        client: MockClient((request) async {
          expect(request.url.path, '/api/auth/signout');
          expect(request.headers['authorization'], 'Bearer session-token');
          expect(store.token, 'session-token');
          return http.Response('', 204);
        }),
      );

      await service.signOut();

      expect(store.token, isNull);
      expect(google.signOutCalls, 1);
      service.close();
    },
  );
}

AuthService _service({
  required _FakeGoogleAuthenticator google,
  required _MemoryCredentialStore store,
  required DateTime Function() now,
  required MockClient client,
}) => AuthService(
  baseUri: Uri.parse('https://localhost:8443'),
  googleAuthenticator: google,
  credentialStore: store,
  httpClient: client,
  now: now,
);

class _FakeGoogleAuthenticator implements GoogleAuthenticator {
  String? idToken;
  int signInCalls = 0;
  int signOutCalls = 0;

  @override
  Future<String?> signIn() async {
    signInCalls++;
    return idToken;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

class _MemoryCredentialStore implements SessionCredentialStore {
  String? token;
  String? accountId;

  @override
  Future<String?> read() async => token;

  @override
  Future<String?> readAccountId() async => accountId;

  @override
  Future<void> write(String value) async {
    token = value;
  }

  @override
  Future<void> writeAccountId(String value) async {
    accountId = value;
  }

  @override
  Future<void> delete() async {
    token = null;
    accountId = null;
  }
}

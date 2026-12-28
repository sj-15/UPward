import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upward_mobile/ledger/ledger_push_repository.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'upward.localLedger.account-a.outbox.v1': jsonEncode([
        {
          'operationId': '11111111-1111-4111-8111-111111111111',
          'recordId': '22222222-2222-4222-8222-222222222222',
          'operationType': 'CREATE',
          'payload': <String, Object?>{},
          'createdAt': '2026-12-20T10:00:00Z',
          'acknowledged': false,
        },
      ]),
    });
  });

  test('acknowledged operation is removed from the outbox', () async {
    final push = LedgerPushRepository(
      baseUri: Uri.parse('https://localhost'),
      accountId: 'account-a',
      readSessionToken: () async => 'test-token',
      httpClient: MockClient(
        (request) async =>
            http.Response(jsonEncode({'outcome': 'ACKNOWLEDGED'}), 200),
      ),
    );

    expect(await push.pushPending(), 1);
    final prefs = await SharedPreferences.getInstance();
    expect(
      jsonDecode(prefs.getString('upward.localLedger.account-a.outbox.v1')!),
      isEmpty,
    );
  });

  test('server failure is reported and leaves the operation pending', () async {
    final push = LedgerPushRepository(
      baseUri: Uri.parse('https://localhost'),
      accountId: 'account-a',
      readSessionToken: () async => 'test-token',
      httpClient: MockClient((_) async => http.Response('unavailable', 503)),
    );

    await expectLater(
      push.pushPending(),
      throwsA(
        isA<LedgerPushException>().having(
          (error) => error.code,
          'code',
          'network_unavailable',
        ),
      ),
    );
    final prefs = await SharedPreferences.getInstance();
    final remaining = jsonDecode(
      prefs.getString('upward.localLedger.account-a.outbox.v1')!,
    );
    expect(remaining, isA<List>());
    expect((remaining as List).single['acknowledged'], isFalse);
  });

  test(
    'certificate failure is reported and leaves the operation pending',
    () async {
      final push = LedgerPushRepository(
        baseUri: Uri.parse('https://localhost'),
        accountId: 'account-a',
        readSessionToken: () async => 'test-token',
        httpClient: MockClient(
          (_) async => throw HandshakeException('bad cert'),
        ),
      );

      await expectLater(
        push.pushPending(),
        throwsA(
          isA<LedgerPushException>().having(
            (error) => error.code,
            'code',
            'certificate_verification_failed',
          ),
        ),
      );
      final prefs = await SharedPreferences.getInstance();
      final remaining = jsonDecode(
        prefs.getString('upward.localLedger.account-a.outbox.v1')!,
      ) as List;
      expect(remaining, hasLength(1));
      expect(remaining.single['acknowledged'], isFalse);
    },
  );

  test('pull stores server changes before advancing the cursor', () async {
    SharedPreferences.setMockInitialValues({});
    final ledger = LocalLedgerRepository(accountId: 'account-a');
    final sync = LedgerPushRepository(
      baseUri: Uri.parse('https://localhost'),
      accountId: 'account-a',
      readSessionToken: () async => 'test-token',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/conflicts')) {
          return http.Response('[]', 200);
        }
        expect(request.method, 'GET');
        expect(request.url.queryParameters['cursor'], '0');
        return http.Response(
          jsonEncode({
            'cursor': 0,
            'nextCursor': 1,
            'hasMore': false,
            'changes': [
              {'cursor': 1, 'record': _remoteRecord()},
            ],
          }),
          200,
        );
      }),
    );

    final result = await sync.synchronize(ledger);

    expect(result.pulledChanges, 1);
    expect(result.cursor, 1);
    expect(await ledger.readCursor(), 1);
    expect((await ledger.load()).single.id, _remoteRecord()['id']);
  });

  test(
    'interrupted pull resumes from the last applied cursor without duplicates',
    () async {
      SharedPreferences.setMockInitialValues({});
      final ledger = LocalLedgerRepository(accountId: 'account-a');
      var failedSecondPage = false;
      final interruptedSync = LedgerPushRepository(
        baseUri: Uri.parse('https://localhost'),
        accountId: 'account-a',
        readSessionToken: () async => 'test-token',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/conflicts')) {
            return http.Response('[]', 200);
          }
          if (request.url.queryParameters['cursor'] == '0') {
            return http.Response(
              jsonEncode({
                'cursor': 0,
                'nextCursor': 4,
                'hasMore': true,
                'changes': [
                  {'cursor': 4, 'record': _remoteRecord()},
                ],
              }),
              200,
            );
          }
          failedSecondPage = true;
          return http.Response('temporarily unavailable', 503);
        }),
      );

      await expectLater(
        interruptedSync.synchronize(ledger),
        throwsA(isA<LedgerPushException>()),
      );
      expect(failedSecondPage, isTrue);
      expect(await ledger.readCursor(), 4);
      expect(await ledger.load(), hasLength(1));

      final resumedSync = LedgerPushRepository(
        baseUri: Uri.parse('https://localhost'),
        accountId: 'account-a',
        readSessionToken: () async => 'test-token',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/conflicts')) {
            return http.Response('[]', 200);
          }
          expect(request.url.queryParameters['cursor'], '4');
          return http.Response(
            jsonEncode({
              'cursor': 4,
              'nextCursor': 5,
              'hasMore': false,
              'changes': [
                {
                  'cursor': 5,
                  'record': {
                    ..._remoteRecord(),
                    'id': '22222222-2222-4222-8222-222222222222',
                    'habitId': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
                  },
                },
              ],
            }),
            200,
          );
        }),
      );

      final result = await resumedSync.synchronize(ledger);
      expect(result.cursor, 5);
      expect(await ledger.readCursor(), 5);
      expect(await ledger.load(), hasLength(2));
    },
  );

  test(
    'stale push persists both versions and removes blocked outbox work',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final localRecord = {..._remoteRecord(), 'quantity': 5, 'version': 2};
      await prefs.setString(
        'upward.localLedger.account-a.records.v1',
        jsonEncode([localRecord]),
      );
      await prefs.setString(
        'upward.localLedger.account-a.outbox.v1',
        jsonEncode([
          {
            'operationId': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
            'recordId': localRecord['id'],
            'operationType': 'EDIT',
            'payload': localRecord,
            'expectedVersion': 1,
            'conflictId': null,
            'createdAt': '2026-12-20T10:00:00Z',
            'acknowledged': false,
          },
        ]),
      );
      final ledger = LocalLedgerRepository(accountId: 'account-a');
      final sync = LedgerPushRepository(
        baseUri: Uri.parse('https://localhost'),
        accountId: 'account-a',
        readSessionToken: () async => 'test-token',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/conflicts')) {
            return http.Response('[]', 200);
          }
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode({
                'outcome': 'CONFLICT',
                'conflictId': 'conflict-1',
                'recordId': localRecord['id'],
                'remoteRecord': {
                  ..._remoteRecord(),
                  'quantity': 3,
                  'version': 2,
                },
              }),
              409,
            );
          }
          return http.Response(
            jsonEncode({
              'cursor': 0,
              'nextCursor': 0,
              'hasMore': false,
              'changes': [],
            }),
            200,
          );
        }),
      );

      final result = await sync.synchronize(ledger);

      expect(result.unresolvedConflicts, 1);
      final conflict = (await ledger.loadConflicts()).single;
      expect(conflict.localRecord['quantity'], 5);
      expect(conflict.remoteRecord['quantity'], 3);
      expect(await ledger.loadPendingRecordIds(), isEmpty);
      expect(
        jsonDecode(prefs.getString('upward.localLedger.account-a.outbox.v1')!),
        isEmpty,
      );
    },
  );

  test(
    'sync reloads unresolved server conflicts after local state is restored',
    () async {
      SharedPreferences.setMockInitialValues({});
      final remoteLocal = {..._remoteRecord(), 'quantity': 5, 'version': 2};
      final remoteServer = {..._remoteRecord(), 'quantity': 3, 'version': 2};
      final ledger = LocalLedgerRepository(accountId: 'account-a');
      final sync = LedgerPushRepository(
        baseUri: Uri.parse('https://localhost'),
        accountId: 'account-a',
        readSessionToken: () async => 'test-token',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/conflicts')) {
            return http.Response(
              jsonEncode([
                {
                  'conflictId': 'conflict-restored',
                  'recordId': remoteLocal['id'],
                  'expectedVersion': 1,
                  'localRecord': remoteLocal,
                  'remoteRecord': remoteServer,
                },
              ]),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'cursor': 0,
              'nextCursor': 0,
              'hasMore': false,
              'changes': [],
            }),
            200,
          );
        }),
      );

      final result = await sync.synchronize(ledger);

      expect(result.unresolvedConflicts, 1);
      final conflict = (await ledger.loadConflicts()).single;
      expect(conflict.localRecord['quantity'], 5);
      expect(conflict.remoteRecord['quantity'], 3);
    },
  );
}

Map<String, Object?> _remoteRecord() => {
  'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  'accountId': 'account-a',
  'habitId': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
  'localActivityDate': '2026-12-20',
  'occurrenceInstant': '2026-12-20T10:00:00Z',
  'recordedInstant': '2026-12-20T10:01:00Z',
  'sourceTimeZone': 'Asia/Kolkata',
  'quantity': 1,
  'unit': 'problems',
  'source': 'MANUAL',
  'verificationStatus': 'USER_REPORTED',
  'status': 'ACTIVE',
  'modificationHistory': <Object?>[],
};

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';

typedef SessionTokenReader = Future<String?> Function();

class LedgerPushException implements Exception {
  const LedgerPushException(this.code);
  final String code;

  @override
  String toString() => 'LedgerPushException: $code';
}

class LedgerPushRepository {
  LedgerPushRepository({
    required this.baseUri,
    required this.accountId,
    required this.readSessionToken,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  final Uri baseUri;
  final String accountId;
  final SessionTokenReader readSessionToken;
  final http.Client _httpClient;

  String get _outboxKey => 'upward.localLedger.$accountId.outbox.v1';

  Future<LedgerSyncResult> synchronize(LocalLedgerRepository ledger) async {
    await _pullConflicts(ledger);
    final pushed = await pushPending(ledger: ledger);
    var cursor = await ledger.readCursor();
    var pulled = 0;
    var hasMore = true;

    while (hasMore) {
      final response = await _getChanges(cursor);
      final changes = response['changes'];
      final nextCursor = response['nextCursor'];
      final responseHasMore = response['hasMore'];
      if (response['cursor'] != cursor ||
          changes is! List ||
          nextCursor is! int ||
          responseHasMore is! bool ||
          nextCursor < cursor) {
        throw const LedgerPushException('invalid_pull_response');
      }

      var lastAppliedCursor = cursor;
      for (final item in changes) {
        if (item is! Map<String, dynamic>) {
          throw const LedgerPushException('invalid_pull_response');
        }
        final changeCursor = item['cursor'];
        final record = item['record'];
        if (changeCursor is! int ||
            changeCursor <= lastAppliedCursor ||
            record is! Map<String, dynamic>) {
          throw const LedgerPushException('invalid_pull_response');
        }
        await ledger.applyRemoteChange(
          cursor: changeCursor,
          recordJson: record,
        );
        lastAppliedCursor = changeCursor;
        pulled++;
      }

      if (changes.isNotEmpty && nextCursor != lastAppliedCursor) {
        throw const LedgerPushException('invalid_pull_response');
      }
      if (changes.isEmpty && responseHasMore) {
        throw const LedgerPushException('invalid_pull_response');
      }
      cursor = lastAppliedCursor;
      hasMore = responseHasMore;
    }

    return LedgerSyncResult(
      pushedOperations: pushed,
      pulledChanges: pulled,
      cursor: cursor,
      unresolvedConflicts: (await ledger.loadConflicts()).length,
    );
  }

  Future<void> _pullConflicts(LocalLedgerRepository ledger) async {
    final token = await readSessionToken();
    if (token == null || token.isEmpty) {
      throw const LedgerPushException('not_signed_in');
    }
    final response = await _get(
      baseUri.resolve('/api/ledger/conflicts'),
      token,
    );
    if (response.statusCode != 200) {
      if (response.statusCode >= 500) {
        throw const LedgerPushException('network_unavailable');
      }
      throw LedgerPushException('conflict_pull_failed_${response.statusCode}');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const LedgerPushException('invalid_conflict_response');
    }
    if (decoded is! List ||
        decoded.any((item) => item is! Map<String, dynamic>)) {
      throw const LedgerPushException('invalid_conflict_response');
    }
    await ledger.mergeRemoteConflicts(
      decoded.whereType<Map<String, dynamic>>().toList(growable: false),
    );
  }

  Future<Map<String, dynamic>> _getChanges(int cursor) async {
    final token = await readSessionToken();
    if (token == null || token.isEmpty) {
      throw const LedgerPushException('not_signed_in');
    }
    final uri = baseUri
        .resolve('/api/ledger/changes')
        .replace(queryParameters: {'cursor': '$cursor', 'limit': '100'});
    final response = await _get(uri, token);
    if (response.statusCode != 200) {
      if (response.statusCode >= 500) {
        throw const LedgerPushException('network_unavailable');
      }
      throw LedgerPushException('pull_failed_${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const LedgerPushException('invalid_pull_response');
    }
    return decoded;
  }

  Future<http.Response> _get(Uri uri, String token) async {
    try {
      return await _httpClient.get(
        uri,
        headers: {'authorization': 'Bearer $token'},
      );
    } on HandshakeException {
      throw const LedgerPushException('certificate_verification_failed');
    } on SocketException {
      throw const LedgerPushException('network_unavailable');
    } on http.ClientException {
      throw const LedgerPushException('network_unavailable');
    }
  }

  Future<int> pushPending({LocalLedgerRepository? ledger}) async {
    final token = await readSessionToken();
    if (token == null || token.isEmpty) {
      throw const LedgerPushException('not_signed_in');
    }

    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_outboxKey);
    if (stored == null || stored.isEmpty) return 0;
    final decoded = jsonDecode(stored);
    if (decoded is! List) {
      throw const LedgerPushException('invalid_outbox');
    }

    final operations = decoded
        .whereType<Map<String, dynamic>>()
        .where((operation) => operation['acknowledged'] != true)
        .toList(growable: true);
    var acknowledgedCount = 0;
    final conflictedRecordIds = <String>{};
    for (final operation in operations) {
      final recordId = operation['recordId'];
      if (recordId is String && conflictedRecordIds.contains(recordId)) {
        continue;
      }
      final operationId = operation['operationId'];
      if (operationId is! String || recordId is! String) {
        throw const LedgerPushException('invalid_outbox');
      }
      final http.Response response;
      try {
        response = await _httpClient.post(
          baseUri.resolve('/api/ledger/operations/$operationId'),
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json',
          },
          body: jsonEncode(operation),
        );
      } on HandshakeException {
        throw const LedgerPushException('certificate_verification_failed');
      } on SocketException {
        throw const LedgerPushException('network_unavailable');
      } on http.ClientException {
        throw const LedgerPushException('network_unavailable');
      }
      if (response.statusCode == 200 || response.statusCode == 202) {
        operation['acknowledged'] = true;
        acknowledgedCount++;
        if (operation['operationType'] == 'RESOLVE' &&
            operation['conflictId'] is String &&
            ledger != null) {
          await ledger.completeConflictResolution(
            operation['conflictId'] as String,
          );
        }
      } else if (response.statusCode == 409 && ledger != null) {
        final dynamic decodedConflict;
        try {
          decodedConflict = jsonDecode(response.body);
        } on FormatException {
          throw const LedgerPushException('invalid_conflict_response');
        }
        if (decodedConflict is! Map<String, dynamic> ||
            decodedConflict['outcome'] != 'CONFLICT' ||
            decodedConflict['conflictId'] is! String ||
            decodedConflict['remoteRecord'] is! Map<String, dynamic>) {
          throw const LedgerPushException('invalid_conflict_response');
        }
        final localRecords = await ledger.load();
        final localMatches = localRecords.where((item) => item.id == recordId);
        final operationPayload = operation['payload'];
        final localRecord = localMatches.isNotEmpty
            ? localMatches.first.toJson()
            : operationPayload;
        if (localRecord is! Map<String, dynamic>) {
          throw const LedgerPushException('invalid_outbox');
        }
        await ledger.captureConflict(
          conflictId: decodedConflict['conflictId'] as String,
          recordId: recordId,
          localRecord: localRecord,
          remoteRecord: decodedConflict['remoteRecord'] as Map<String, dynamic>,
          expectedVersion: (operation['expectedVersion'] as num?)?.toInt(),
        );
        conflictedRecordIds.add(recordId);
      } else if (response.statusCode >= 500) {
        throw const LedgerPushException('network_unavailable');
      } else {
        throw LedgerPushException('push_failed_${response.statusCode}');
      }
    }

    final remaining = decoded
        .whereType<Map<String, dynamic>>()
        .where(
          (operation) =>
              operation['acknowledged'] != true &&
              !conflictedRecordIds.contains(operation['recordId']),
        )
        .toList(growable: false);
    await prefs.setString(_outboxKey, jsonEncode(remaining));
    return acknowledgedCount;
  }

  void close() => _httpClient.close();
}

class LedgerSyncResult {
  const LedgerSyncResult({
    required this.pushedOperations,
    required this.pulledChanges,
    required this.cursor,
    this.unresolvedConflicts = 0,
  });

  final int pushedOperations;
  final int pulledChanges;
  final int cursor;
  final int unresolvedConflicts;
}

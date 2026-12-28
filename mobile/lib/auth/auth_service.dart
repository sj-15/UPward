import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

abstract interface class GoogleAuthenticator {
  Future<String?> signIn();

  Future<void> signOut();
}

abstract interface class SessionCredentialStore {
  Future<String?> read();

  Future<void> write(String token);

  Future<String?> readAccountId();

  Future<void> writeAccountId(String accountId);

  Future<void> delete();
}

class GoogleSignInAuthenticator implements GoogleAuthenticator {
  GoogleSignInAuthenticator({required String serverClientId})
    : _serverClientId = serverClientId,
      _googleSignIn = GoogleSignIn(
        serverClientId: serverClientId,
        scopes: const ['email'],
      );

  final String _serverClientId;
  final GoogleSignIn _googleSignIn;

  @override
  Future<String?> signIn() async {
    if (_serverClientId.isEmpty) {
      throw const AuthException('google_client_id_not_configured');
    }
    final account = await _googleSignIn.signIn();
    if (account == null) {
      return null;
    }
    final idToken = (await account.authentication).idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const AuthException('google_id_token_missing');
    }
    return idToken;
  }

  @override
  Future<void> signOut() => _googleSignIn.signOut();
}

class SecureSessionCredentialStore implements SessionCredentialStore {
  SecureSessionCredentialStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _tokenKey = 'upward_session_token';
  static const _accountIdKey = 'upward_session_account_id';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _tokenKey);

  @override
  Future<void> write(String token) =>
      _storage.write(key: _tokenKey, value: token);

  @override
  Future<String?> readAccountId() => _storage.read(key: _accountIdKey);

  @override
  Future<void> writeAccountId(String accountId) =>
      _storage.write(key: _accountIdKey, value: accountId);

  @override
  Future<void> delete() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _accountIdKey);
  }
}

class AuthUser {
  const AuthUser({required this.id});

  final String id;

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw const AuthException('invalid_server_response');
    }
    return AuthUser(id: id);
  }
}

class AuthException implements Exception {
  const AuthException(this.code);

  final String code;

  @override
  String toString() => 'AuthException: $code';
}

class AgeRestrictionException extends AuthException {
  const AgeRestrictionException() : super('age_restriction');
}

class AuthService {
  factory AuthService({
    required Uri baseUri,
    required GoogleAuthenticator googleAuthenticator,
    required SessionCredentialStore credentialStore,
    http.Client? httpClient,
    DateTime Function()? now,
  }) => AuthService._(
    baseUri: baseUri,
    googleAuthenticator: googleAuthenticator,
    credentialStore: credentialStore,
    httpClient: httpClient,
    now: now,
  );

  AuthService._({
    required this._baseUri,
    required this._googleAuthenticator,
    required this._credentialStore,
    http.Client? httpClient,
    DateTime Function()? now,
  }) : _httpClient = httpClient ?? http.Client(),
       _now = now ?? DateTime.now;

  final Uri _baseUri;
  final GoogleAuthenticator _googleAuthenticator;
  final SessionCredentialStore _credentialStore;
  final http.Client _httpClient;
  final DateTime Function() _now;

  Future<AuthUser?> signInWithGoogle({required DateTime birthDate}) async {
    if (!_isAdult(birthDate, _now().toUtc())) {
      throw const AgeRestrictionException();
    }

    final googleIdToken = await _googleAuthenticator.signIn();
    if (googleIdToken == null) {
      return null;
    }
    final response = await _httpClient.post(
      _endpoint('/api/auth/google'),
      headers: const {'content-type': 'application/json'},
      body: jsonEncode({
        'idToken': googleIdToken,
        'birthDate': _dateOnly(birthDate),
      }),
    );
    if (response.statusCode == 403 &&
        _responseError(response) == 'age_restriction') {
      throw const AgeRestrictionException();
    }
    if (response.statusCode != 200) {
      throw AuthException('sign_in_failed_${response.statusCode}');
    }

    final body = jsonDecode(response.body);
    if (body is! Map<String, dynamic> ||
        body['token'] is! String ||
        (body['token'] as String).isEmpty ||
        body['user'] is! Map<String, dynamic>) {
      throw const AuthException('invalid_server_response');
    }
    final user = AuthUser.fromJson(body['user'] as Map<String, dynamic>);
    await _credentialStore.write(body['token'] as String);
    await _credentialStore.writeAccountId(user.id);
    return user;
  }

  Future<AuthUser?> restoreSession() async {
    final token = await _credentialStore.read();
    if (token == null || token.isEmpty) {
      return null;
    }
    final cachedAccountId = await _credentialStore.readAccountId();
    late final http.Response response;
    try {
      response = await _httpClient.get(
        _endpoint('/api/auth/me'),
        headers: {'authorization': 'Bearer $token'},
      );
    } on http.ClientException {
      if (cachedAccountId != null && cachedAccountId.isNotEmpty) {
        return AuthUser(id: cachedAccountId);
      }
      rethrow;
    }
    if (response.statusCode == 401) {
      await _credentialStore.delete();
      return null;
    }
    if (response.statusCode != 200) {
      throw AuthException('session_restore_failed_${response.statusCode}');
    }

    final body = jsonDecode(response.body);
    if (body is! Map<String, dynamic>) {
      throw const AuthException('invalid_server_response');
    }
    final user = AuthUser.fromJson(body);
    await _credentialStore.writeAccountId(user.id);
    return user;
  }

  Future<String?> readSessionToken() => _credentialStore.read();

  Future<void> signOut() async {
    final token = await _credentialStore.read();
    if (token != null && token.isNotEmpty) {
      final response = await _httpClient.post(
        _endpoint('/api/auth/signout'),
        headers: {'authorization': 'Bearer $token'},
      );
      if (response.statusCode != 204 && response.statusCode != 401) {
        throw AuthException('sign_out_failed_${response.statusCode}');
      }
    }
    await _credentialStore.delete();
    await _googleAuthenticator.signOut();
  }

  Uri _endpoint(String path) => _baseUri.resolve(path);

  static bool _isAdult(DateTime birthDate, DateTime today) {
    final birthdayMonthEnd = DateTime(
      birthDate.year + 18,
      birthDate.month + 1,
      0,
    );
    final eighteenthBirthday = DateTime.utc(
      birthDate.year + 18,
      birthDate.month,
      birthDate.day < birthdayMonthEnd.day
          ? birthDate.day
          : birthdayMonthEnd.day,
    );
    final todayDate = DateTime.utc(today.year, today.month, today.day);
    return !eighteenthBirthday.isAfter(todayDate);
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String? _responseError(http.Response response) {
    try {
      final body = jsonDecode(response.body);
      return body is Map<String, dynamic> ? body['error'] as String? : null;
    } on FormatException {
      return null;
    }
  }

  void close() {
    _httpClient.close();
  }
}

import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_sqlcipher/sqflite.dart';

typedef LedgerDatabaseOpener = Future<Database> Function();

class EncryptedLocalLedgerDatabase {
  EncryptedLocalLedgerDatabase._();

  static const _keyName = 'upward.localLedger.databaseKey.v1';
  static const _databaseName = 'upward_local_ledger_v1.db';
  static const _secureStorage = FlutterSecureStorage();

  static Future<Database>? _database;

  static Future<Database> open() {
    return _database ??= _openDatabase();
  }

  static Future<Database> _openDatabase() async {
    try {
      final key = await _loadOrCreateKey();
      final databasePath = path.join(await getDatabasesPath(), _databaseName);
      final database = await openDatabase(
        databasePath,
        password: key,
        version: 1,
      );
      await database.execute('PRAGMA cipher_memory_security = ON');
      return database;
    } catch (_) {
      _database = null;
      rethrow;
    }
  }

  static Future<String> _loadOrCreateKey() async {
    final existingKey = await _secureStorage.read(key: _keyName);
    if (existingKey != null && existingKey.isNotEmpty) return existingKey;

    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final key = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    await _secureStorage.write(key: _keyName, value: key);
    return key;
  }
}

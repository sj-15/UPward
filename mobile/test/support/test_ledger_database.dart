import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';

class TestLedgerDatabase {
  static int _generation = 0;
  static Future<Database>? _database;

  static String get _databasePath => path.join(
    Directory.systemTemp.path,
    'upward_ledger_test_${pid}_${Isolate.current.hashCode}_$_generation.sqlite',
  );

  static Future<Database> open() {
    sqfliteFfiInit();
    return _database ??= databaseFactoryFfiNoIsolate.openDatabase(
      _databasePath,
    );
  }

  static Future<void> reset() async {
    _database = null;
    _generation++;
  }

  static Future<void> seedState(
    String accountId,
    Map<String, Object?> state,
  ) async {
    final database = await open();
    await database.execute(
      'CREATE TABLE IF NOT EXISTS local_ledger_state ('
      'account_id TEXT PRIMARY KEY NOT NULL, state_json TEXT NOT NULL)',
    );
    await database.insert('local_ledger_state', {
      'account_id': accountId,
      'state_json': jsonEncode(state),
    });
  }
}

LocalLedgerRepository testLedger(String accountId) => LocalLedgerRepository(
  accountId: accountId,
  databaseOpener: TestLedgerDatabase.open,
);

Future<void> settleInitialDatabase(WidgetTester tester, Finder ready) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 250)),
  );
  for (var attempt = 0; attempt < 40; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (ready.evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 500));
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  fail('Timed out waiting for $ready');
}

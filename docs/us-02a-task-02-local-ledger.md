# US-02a Task 2: local ledger write path

## Delivered

Added the Flutter local ledger foundation for US-02a:

- account-scoped JSON persistence with `SharedPreferences`;
- stable UUIDv4 IDs for local records;
- Boolean, Count and Quantity record creation;
- fixed local date, occurrence/recorded instants and source time zone fields;
- `MANUAL / USER_REPORTED` provenance;
- initial append-only modification history;
- active-record filtering for Today;
- Today summaries showing logged quantity or Boolean status and “Saved on this device”.

No server operations or sync queue were added. Quick Log controls and Undo remain Task 3 and later tasks.

## Paths

- `mobile/lib/ledger/local_activity_record.dart`
- `mobile/lib/ledger/local_ledger_repository.dart`
- `mobile/lib/today/today_screen.dart`
- `mobile/lib/onboarding/domain_selection_screen.dart`
- `mobile/lib/main.dart`
- `mobile/test/ledger/local_ledger_repository_test.dart`
- `mobile/pubspec.yaml`

## Persistence

Records are stored under:

```text
upward.localLedger.<accountId>.records.v1
```

The account ID in the key prevents one signed-in account's local records from appearing for another account.
The storage payload is a JSON list and survives app restart.

## Validation

Task 2 validates:

- finite, non-negative quantities;
- non-empty units;
- local activity dates not in the future;
- manual/user-reported provenance;
- account and habit record ownership.

Future-date rejection uses a local ledger exception that Task 3 can map to factual user-facing copy.

## Verification

From `mobile/`:

```powershell
flutter pub get
flutter test test/ledger/local_ledger_repository_test.dart
flutter test
flutter analyze
```

The focused tests cover persistence across repository instances, Boolean/Count/Quantity records, account
isolation, future-date rejection and Today filtering.

The complete mobile suite passed 24 tests, and `flutter analyze` reported no issues.

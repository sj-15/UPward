# US-02a Task 7: Concurrent modification handling

## Delivered

- Activity records have a per-record version. Every accepted create, edit, void, or restore advances it;
  migration V9 backfills versions from existing modification history.
- Edit and void operations send the version they were based on. The server locks the record and compares
  versions transactionally. A stale operation is not applied or acknowledged; it creates a durable conflict
  containing the competing local snapshot, while the current server record remains unchanged.
- Conflicts are account-scoped and retrievable from `GET /api/ledger/conflicts`. A stale push responds with
  HTTP 409 and the conflict ID plus current server record.
- The mobile client persists both versions, removes blocked operations for that record from automatic retry,
  and surfaces a conflict card on Today. Users explicitly choose “Keep this device” or “Use server version.”
- Resolution is itself a version-checked, idempotent `RESOLVE` operation. A further concurrent change refreshes
  the conflict instead of overwriting it. Resolving to an active version after a server void is audited as
  `RESTORED`; the original competing snapshot and chosen resolution remain on the server.
- Conflicts and pending resolution operations remain local and retryable when offline. Resolution is removed
  from the device only after server acknowledgement.

## API

```text
POST /api/ledger/operations/{operationId}
```

Edit/void requests include `expectedVersion`. A stale operation returns HTTP 409 with
`{ outcome: "CONFLICT", conflictId, remoteRecord }`. `GET /api/ledger/conflicts` returns unresolved
conflicts for the authenticated account. A user choice is sent as operation type `RESOLVE`, with the conflict
ID and the current remote version as `expectedVersion`.

## Verification

```powershell
cd mobile
flutter test test/ledger/local_ledger_repository_test.dart test/ledger/ledger_push_repository_test.dart test/today/ledger_conflict_test.dart
flutter analyze

cd ..
$env:UPWARD_TEST_DB_URL = 'jdbc:postgresql://localhost:15432/upward'
$env:UPWARD_TEST_DB_USERNAME = '<compose-postgres-user>'
$env:UPWARD_TEST_DB_PASSWORD = '<compose-postgres-password>'
mvn -f backend/pom.xml -pl server -am '-Dtest=LedgerPersistencePostgresIntegrationTest,LedgerControllerTest,LedgerServiceTest' '-Dsurefire.failIfNoSpecifiedTests=false' test
```

Focused mobile tests cover storing both snapshots, blocking stale outbox work, and queuing an explicit choice.
PostgreSQL tests cover stale-write rejection, durable conflict retrieval, resolving to the local version, and
auditing a restore after void. Migration V9 adds version/conflict storage; V10 adds the retained resolution
snapshot.

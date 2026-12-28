# US-02a Task 4: outbox and idempotent push

## Delivered

Added the local operation outbox and server acknowledgement path:

- Every local CREATE, EDIT or VOID operation has a stable UUID operation ID.
- The mobile outbox stores operations account-locally in `SharedPreferences`.
- Quick Log queues CREATE operations immediately after local persistence.
- Undo queues a stable, deduplicated VOID operation.
- Push retries pending operations with the bearer session.
- Acknowledged operations are removed; server failures leave pending operations queued.
- The server applies operations transactionally and stores an operation acknowledgement.
- Repeated operation IDs are acknowledged without reapplying the record or history.
- Operations are account-isolated and validate record, habit and manual provenance ownership.
- Push reuses the app's configured HTTPS client, including the development CA trust anchor. Certificate
  verification remains enabled; failed sync leaves the operation queued and does not undo local logging.

Task 4 does not implement pull/cursor synchronization or conflict resolution.

## Paths

- `mobile/lib/ledger/ledger_push_repository.dart`
- `mobile/lib/ledger/local_ledger_repository.dart`
- `mobile/lib/today/today_screen.dart`
- `mobile/test/ledger/ledger_push_repository_test.dart`
- `backend/server/src/main/resources/db/migration/V7__create_activity_ledger_and_operations.sql`
- `backend/server/src/main/java/com/upward/server/ledger/`
- `backend/server/src/test/java/com/upward/server/ledger/LedgerServiceTest.java`

## API

```text
POST /api/ledger/operations/{operationId}
Authorization: Bearer <session-token>
Content-Type: application/json
```

Success returns:

```json
{"operationId":"...","recordId":"...","outcome":"ACKNOWLEDGED"}
```

Repeated delivery returns `ALREADY_ACKNOWLEDGED`. A repeated operation ID with a changed payload
returns HTTP 409.

## Verification

```powershell
mvn -f backend/pom.xml test
cd mobile
flutter test test/ledger/ledger_push_repository_test.dart
flutter test test/today/quick_log_test.dart
flutter test
flutter analyze
```

Backend verification passed 30 tests with 6 environment-gated PostgreSQL tests skipped.
The complete Flutter suite passed 30 tests, focused outbox tests passed, and `flutter analyze` reported no issues.

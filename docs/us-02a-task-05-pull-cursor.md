# US-02a Task 5: pull and resumable cursor

## Delivered

- Added authenticated `GET /api/ledger/changes?cursor=<n>&limit=<n>` with account-scoped ordered change pages.
- Added a transactionally incremented per-account cursor. Each ledger modification advances it in the same
  transaction as the record/history update, preventing cursor order from racing concurrent commits.
- Added an additive migration that assigns cursors to existing modifications.
- The mobile client pushes pending outbox work, then pulls pages, applies each record snapshot locally, and
  persists the cursor only after its corresponding record data or protected remote snapshot is persisted.
- Replayed pages are safe: already-applied cursors are ignored, and upserts use stable record IDs.
- If an incoming server version is for a record with pending local operations, the device keeps its local
  record and stores the server snapshot separately for later explicit conflict handling.
- Sync runs at Today startup, after a local log/Undo, and when connectivity returns.
- The AppBar sync icon is grey when clear and highlighted when pending; tapping it retries sync.
- A failed sync does not replace the log's Undo feedback; sync status is shown by the AppBar icon.
- Ledger endpoint path and query parameter names are explicit, so request binding does not depend on compiler metadata.
- There is no fixed-duration retry timer. Retry is attempted on app startup, connectivity change, log/Undo,
  or manually from the AppBar sync icon.

Conflict resolution remains Task 7; this task preserves the remote snapshot without choosing a winner.

## API

```text
GET /api/ledger/changes?cursor=0&limit=100
Authorization: Bearer <session-token>
```

The response contains the request cursor, last returned cursor, `hasMore`, and ordered `{cursor, record}`
changes. Clients continue with `nextCursor` while `hasMore` is true. Cursor and page-size bounds are validated.

## Verification

```powershell
mvn -f backend/pom.xml -pl server -am test
cd mobile
flutter test test/ledger/ledger_push_repository_test.dart
flutter test
flutter analyze
```

Mobile tests cover initial pull, cursor persistence, interrupted-page recovery without duplicate records,
certificate failures retaining pending local operations, and pending-outbox behavior. The complete mobile
suite passed (36 tests), and `flutter analyze` reported no issues.

The backend suite passed (35 tests, 0 failures); 7 PostgreSQL integration tests were skipped because
`UPWARD_TEST_DB_URL` was not configured. The ledger PostgreSQL integration test was also run separately
against the local Compose database and passed, covering record insertion and account-scoped cursor reads.

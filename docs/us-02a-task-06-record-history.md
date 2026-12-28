# US-02a Task 6: Record detail, history, edit, and void

## Delivered

- Tapping a habit on Today opens its detail screen and links to the full record history.
- History shows each manual/user-reported record's quantity, activity date, occurrence time, recorded time,
  active/voided status, and change actor/time.
- Quantity records can be edited locally. The previous and resulting quantities are retained as an `EDITED`
  history entry and an idempotent `EDIT` operation is queued for synchronization.
- Undo/void changes the record status to `VOIDED`; it does not delete the record. The history preserves the
  quantity and the `ACTIVE → VOIDED` status transition, actor, and change time. Voided records remain visible
  and cannot be edited again.
- Server pull history now includes previous and resulting status, alongside the existing quantity history.
  Server edits are rejected for already-voided records.
- Opening or changing history refreshes Today and requests synchronization. Task 7 conflict resolution is not
  included.

## Scope and assumptions

- Editing is quantity-only for Count/Quantity records; Boolean records can be voided but not quantity-edited.
- Editing the activity date, subject, or note is not implemented. The ledger contract has no subject/note
  fields, and changing the occurrence date requires audited date/time-zone semantics. These are not inferred
  from the optional UI proposal.
- Source and verification remain `MANUAL` / `USER_REPORTED`; edit/void does not relabel a record.

## Verification

```powershell
cd mobile
flutter test
flutter analyze

cd ..
$env:UPWARD_TEST_DB_URL = 'jdbc:postgresql://localhost:15432/upward'
$env:UPWARD_TEST_DB_USERNAME = '<compose-postgres-user>'
$env:UPWARD_TEST_DB_PASSWORD = '<compose-postgres-password>'
mvn -f backend/pom.xml -pl server -am '-Dtest=LedgerPersistencePostgresIntegrationTest' '-Dsurefire.failIfNoSpecifiedTests=false' test
```

The focused local-ledger and history widget tests passed, including outbox ordering and undo history. The
complete Flutter suite passed (38 tests), and `flutter analyze` reported no issues. PostgreSQL integration
tests passed (2 tests), covering persisted create/edit/void history and rejection of an edit after voiding.

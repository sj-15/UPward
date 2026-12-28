# US-02a Task 8: verification follow-up

This follow-up closes the identified offline restart, effective-time-zone, and
backdating gaps.

## Changes

- Today reads account-scoped cached habits before attempting a network refresh.
  When offline, cached habits and local ledger data remain usable, and a
  refresh failure is shown without blocking local logging.
- App restart can restore the last account identity from secure local storage
  and the completed onboarding state from the account-scoped cache, so the
  normal startup route can reach the cached Today screen while offline.
- Activity dates are derived and validated from the occurrence instant in the
  saved IANA time zone. Backdated occurrences retain the selected local date.
- The quantity date picker permits older dates. Record history labels entries
  outside the seven-calendar-day qualifying window as non-qualifying; records
  remain in the ledger.
- The server rejects a create whose local activity date disagrees with the
  occurrence instant in its declared time zone.

## Verification

Automated verification passed:

- `flutter test` from `mobile/`: 47 tests passed, including offline session
  restoration and cached-habit logging after app restart.
- `flutter analyze` from `mobile/`: no issues.
- `mvn -f backend/pom.xml test`: 40 tests, 0 failures; 9 environment-gated
  PostgreSQL tests skipped.
- `LedgerPersistencePostgresIntegrationTest` against the local Compose
  database: 3 tests passed, including migrations, append-only history,
  idempotency, cursor resume and conflict resolution.

Airplane-mode/reconnect testing on Android and staging deployment remain
environmental verification steps and are not represented as completed here.

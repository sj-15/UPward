# US-02a Task 1: ledger contract and OD-05

## Delivered

Accepted OD-05 and fixed the US-02a ledger contract before implementation. The accepted boundary is:

- an activity date exactly seven calendar days before effective local today is qualifying;
- an activity date eight or more calendar days before effective local today is stored but non-qualifying;
- a future activity date is rejected;
- older entries do not affect streak or Growth Point calculation.

The implementation adds a small shared backdating policy and a focused unit test. It does not add ledger
tables, local storage, synchronization, UI controls, history persistence, or streak/GP behavior.

## Contract summary

- Stable client-generated UUID for each record and operation.
- Account, habit, local date, occurrence/recorded instants, source time zone, quantity/unit, source,
  verification status, external reference, and append-only history.
- Manual provenance is `MANUAL` / `USER_REPORTED`; it is never changed to Verified.
- Void is reversible and append-only; it does not physically erase the prior value or actor/time metadata.
- Push is idempotent; pull is resumable; conflicts preserve competing versions.
- Invalid/future values are rejected; implausible quantities receive warnings.
- Sync status is non-blocking and unsynced changes remain visibly local.

## Paths

- `backend/shared-engine/src/main/java/com/upward/sharedengine/LedgerBackdatingPolicy.java`
- `backend/shared-engine/src/test/java/com/upward/sharedengine/LedgerBackdatingPolicyTest.java`
- `backend/shared-engine/pom.xml`
- `docs/decisions/ADR-0002-us-02a-ledger-contract.md`

## Assumptions and trade-offs

- The effective local today is supplied by the caller in the user's effective time zone. This task does not
  introduce timezone storage or a new profile API.
- “Within seven days” is inclusive of the seventh day and excludes the eighth day.
- Qualifying/non-qualifying status is derived from local date and occurrence context; streak and GP engines
  remain out of scope.
- The proposed policy is now a project decision for US-02a rather than an unresolved blocker.

## Verification

From the repository root:

```powershell
mvn -f backend/pom.xml -pl shared-engine -am test
```

The focused test verifies today, exactly seven days back, eight days back, and future-date rejection.

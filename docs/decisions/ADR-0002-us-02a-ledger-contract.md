# ADR-0002: US-02a ledger and backdating contract

**Status:** Accepted for the US-02a implementation baseline
**Scope:** US-02a Task 1; ledger contract and OD-05 only

## Context

US-02a is the P0 ledger and sync foundation. It depends on US-01b and on resolution of OD-05. The proposed
seven-day backdating boundary is not usable without a stable record contract and explicit compatibility rules.

## Decisions

1. OD-05 is accepted: a manual activity dated on or within seven calendar days of the effective local today
   is qualifying. An entry older by eight or more days is retained in history and is non-qualifying; it does
   not affect streak or Growth Point calculation.
2. Future activity dates are invalid and must be rejected. Local date means the date in the user's effective
   time zone at the occurrence instant, not a later profile time-zone setting.
3. Every activity record has a stable, client-generated UUID, owner account ID, habit ID, local activity date,
   occurrence instant, recorded instant, source time zone, quantity, unit, source, verification status,
   external reference (nullable), and append-only modification history.
4. Manual records use `source = MANUAL` and `verificationStatus = USER_REPORTED`. Manual values must never be
   relabelled Verified. Official/provider data and future external integrations remain outside this story.
5. Record history is append-only. Edits and Undo create history entries; Undo voids the logical record rather
   than deleting it. A history entry retains previous value/status, resulting value/status, change instant,
   and actor.
6. Operations use stable client-generated operation IDs and record IDs. Re-delivery of the same operation is
   an acknowledgement-safe no-op; the server must not create a second record.
7. Conflict handling is optimistic and non-destructive. A stale or concurrent change retains both versions
   and creates an unresolved conflict; automatic last-write-wins resolution is prohibited.
8. Quantities must be valid for their measurement/unit. Future dates and invalid values are rejected with
   neutral, factual copy. Implausible values, including durations above 24 hours per day, produce a warning
   rather than silently changing the submitted value.
9. Sync state is local metadata, not a replacement for the ledger. Unacknowledged changes remain pending,
   acknowledged records remain durable, and partial push/pull failures do not block manual logging.

## Contract status

These decisions are sufficient for Task 1. Database tables, mobile storage, outbox operations, endpoints,
server idempotency, cursors, UI controls, edit/void history, conflict resolution, and streak/GP integration
remain tasks 2-8.

# ADR-0003: US-02b period evaluation decisions

**Status:** Accepted for the US-02b implementation baseline
**Date:** 2026-12-30
**Scope:** OD-04 and OD-17; period evaluation and later streak calculation

## Context

US-02b depends on explicit decisions for miss behavior and monthly schedules. The backlog listed defaults but said they were proposals, so implementation waited for confirmation.

## Decisions

1. **OD-04 miss behavior:** A Missed period ends the current streak. There is no grace or freeze allowance in the MVP.
2. **OD-17 monthly schedules:** Monthly periodic schedules are included in the MVP. The schedule-period child issue must produce the monthly period boundaries and keys consumed by the shared evaluator.
3. A Missed period does not change the longest streak. Open, Unconfirmed, and Awaiting Data remain provisional and do not fabricate completion.
4. Growth Points remain independent from period-state and streak evaluation.

## Implementation boundary

The shared evaluator consumes a normalized period snapshot: stable period key, effective rule version, period bounds, evaluation instant, target, qualifying total, data availability, and excused flag. It classifies one period. Schedule generation, streak folding, recalculation orchestration, and UI explanations remain separate US-02b child issues.

# US-02b child issue #11: Schedule periods and calendar boundaries

## Delivered

Added `ScheduleRule`, `PeriodBoundary`, and `SchedulePeriodizer` to both the
Java shared-engine module and the Flutter mobile app.  Given a schedule rule,
an IANA time zone, and a UTC evaluation instant, the periodizer derives the
one `PeriodBoundary` (period key, start ms, end ms, schedule) that the
`PeriodEvaluationEngine` from issue #10 consumes.

## New files

| Path | Purpose |
|------|---------|
| `backend/shared-engine/…/ScheduleRule.java` | Immutable rule (kind + parameters) |
| `backend/shared-engine/…/PeriodBoundary.java` | Period key + UTC epoch-ms bounds |
| `backend/shared-engine/…/SchedulePeriodizer.java` | Java periodizer — all 6 schedule kinds |
| `backend/shared-engine/…/SchedulePeriodVectorRunner.java` | CLI runner for parity script |
| `backend/shared-engine/…/SchedulePeriodBoundaryTest.java` | 26 JUnit 5 unit tests |
| `mobile/lib/shared_engine/schedule_rule.dart` | Dart rule model |
| `mobile/lib/shared_engine/period_boundary.dart` | Dart boundary value object |
| `mobile/lib/shared_engine/schedule_periodizer.dart` | Dart periodizer (mirrors Java) |
| `mobile/bin/run_schedule_period_vectors.dart` | Dart CLI runner for parity script |
| `mobile/test/shared_engine/schedule_period_boundary_test.dart` | Dart unit + golden vector tests |
| `shared_engine/vectors/schedule_period_vectors.json` | 11 shared golden vectors |
| `scripts/verify-schedule-period-parity.ps1` | Parity assertion script |

## Schedule kinds supported

| Kind | Period unit | Period key format | Rest day returns null? |
|------|-------------|-------------------|----------------------|
| `DAILY` | 1 calendar day | `2026-12-31` | No |
| `TIMES_PER_WEEK` | ISO week (configurable week-start) | `2026-W52-mon` | No |
| `SELECTED_WEEKDAYS` | 1 calendar day | `2026-12-30` | **Yes** |
| `WEEKLY_TOTAL` | ISO week (configurable week-start) | `2026-W52-mon` | No |
| `MONTHLY_PERIODIC` | Calendar month | `2026-12` | No |
| `CUSTOM_INTERVAL` | N-day window from anchor | `2026-12-29+2026-12-29/2` | No |

## Decisions and assumptions

- **IANA time zone is authoritative.** All "midnight" values are computed as
  the first instant of the local calendar day in the user's zone, not UTC
  midnight. This matches `LedgerTimeZone` behaviour from US-02a.
- **Week-start is configurable** (Monday default, Sunday for US locales).
  The period key embeds a short tag (`-mon`, `-sun`, …) so keys from
  different configurations never collide.
- **`SELECTED_WEEKDAYS` returns `null` on rest days.** The caller (streak
  fold in issue #12) uses `null` to skip the period rather than fabricating a
  Missed state.
- **`MONTHLY_PERIODIC` passes `TIMES_PER_WEEK(1)` as the wire schedule kind**
  because `PeriodEvaluationEngine.ScheduleKind` only knows `DAILY` and
  `TIMES_PER_WEEK` today.  Issue #12 will add `MONTHLY_PERIODIC`; the `2026-12`
  key format already distinguishes monthly from weekly keys.
- **`CUSTOM_INTERVAL` with a date before the anchor** clamps to the first
  period (anchor date onward).  This handles the edge case of a backdated
  qualifying record arriving before the habit's effective start.
- `PeriodBoundary.endExclusiveEpochMillis` is **strictly exclusive** (equals
  the first millisecond of the next period).  This is consistent with the
  `periodEndExclusiveEpochMillis` contract in `PeriodEvaluationEngine.Input`.

## Verification

```powershell
# 1 — Run all Java shared-engine tests (includes 26 new SchedulePeriodBoundaryTest cases)
mvn -f backend/pom.xml -pl shared-engine -am test

# 2 — Run Dart unit tests (requires Flutter/Dart SDK)
Set-Location mobile
flutter test test/shared_engine/schedule_period_boundary_test.dart
flutter analyze

# 3 — Run cross-language parity check (requires java + dart on PATH)
powershell -ExecutionPolicy Bypass -File .\scripts\verify-schedule-period-parity.ps1
```

Executed in this checkout:

- `mvn -f backend/pom.xml -pl shared-engine -am test` passed: **51 tests,
  0 failures** (26 new + 25 pre-existing).
- Flutter test and `flutter analyze` require a writable Flutter SDK — run
  in a normal Flutter development environment.
- The parity script requires both `java` and `dart` on `PATH` and a compiled
  `target/classes`; run after `mvn compile` or `mvn test`.

## What this child issue does NOT include

- Streak fold (current and longest streak counters) — issue #12.
- Period-state UI and S-07 explanations — issue #13.
- Recalculation orchestration over a full ledger window — issue #12.
- Growth Points — out of US-02b scope.

# US-02b child issue #10: shared period evaluation core

## Delivered

Added a pure shared evaluator for one normalized period snapshot. The server and Android call the same Java implementation; the Dart fallback follows the same rules for non-Android clients and command-line parity checks. The older minimum-only engine remains available for its US-01a spike vectors.

## Contract

- Input includes the stable period key, effective rule version, inclusive start, exclusive end, evaluation instant, excused status, target, qualifying total, and data availability.
- Target values use decimal strings at the mobile boundary and `BigDecimal` in Java, avoiding floating-point comparisons.
- Shared Java input/result types are immutable classes so the same core remains compatible with Android runtimes.
- Minimum targets become Met immediately when the qualifying total reaches the target.
- Maximum and range targets are judged at period close only. Range bounds are inclusive.
- A closed period with incomplete source data is Awaiting Data. A closed period explicitly marked Unconfirmed remains Unconfirmed. Neither implies completion.
- Excused periods take precedence after the evaluator confirms the period has started.
- Target values and qualifying totals cannot be negative; range lower bound cannot exceed upper bound.
- Abstinence is represented as a maximum target of zero. The periodizer supplies Unconfirmed when no complete confirmation exists.
- The evaluator does not derive dates, schedule keys, timezone boundaries, streak totals, Growth Points, or UI copy.

## Decisions and assumptions

- OD-04 and OD-17 are accepted in [ADR-0003](decisions/ADR-0003-us-02b-period-evaluation.md): a Missed period ends the current streak without grace/freeze, and monthly periodic schedules are in MVP.
- The evaluator receives normalized boundaries so the next child issue can own IANA timezone, week-start, monthly, and custom interval calculations.
- `dataAvailability` is caller-supplied. The ledger/source layer decides whether a period is complete, unconfirmed, or awaiting data.
- This child does not include the streak fold, persistent counters, ledger recalculation orchestration, Today/S-07 UI, or Growth Points.

## Verification

From the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\verify-period-evaluation-parity.ps1
mvn -f backend/pom.xml -pl shared-engine -am test
Set-Location mobile
flutter test test/shared_engine/period_evaluation_engine_test.dart
flutter analyze
```

Executed in this checkout:

- `mvn -f backend/pom.xml test` passed: 47 tests, 0 failures; 15 PostgreSQL integration tests were environment-gated and skipped.
- `scripts/verify-period-evaluation-parity.ps1` passed all 12 shared vectors in Java and the Dart fallback.
- The shared core compiles with `javac --release 17`.

Flutter test could not start because Flutter could not create `C:\src\flutter\bin\cache\lockfile`; the SDK is outside the writable workspace. Dart analysis was blocked when the analyzer server could not start. The Android Gradle test was not run. Run the Flutter commands in the preceding code block in a normal Flutter development environment. Android device verification remains needed when the complete US-02b story is integrated.

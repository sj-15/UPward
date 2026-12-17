# US-01a Task 1: Shared Engine Spike

## Scope

Task 1 establishes a shared period-state engine contract for the server and Android/Dart code. It covers the
minimum-target state rule only: Open before close, Met immediately at or above target, Missed at close below
target, and Excused when the period is exempt. It does not implement authentication, database deployment,
onboarding, streak persistence, or rewards.

## Structure

- `shared_engine/vectors/minimum_period_vectors.json` - shared sample vectors and expected states.
- `backend/shared-engine/src/main/java/com/upward/sharedengine/` - server engine and command-line runner.
- `mobile/android/app/build.gradle.kts` compiles the shared Java engine into the Android app.
- `mobile/android/app/src/main/kotlin/com/upward/upward_mobile/MainActivity.kt` exposes it to Flutter.
- `mobile/lib/shared_engine/minimum_period_engine.dart` calls the JVM engine on Android and retains
  the Dart implementation for other platforms; the conditional platform adapter keeps the CLI runner
  independent of Flutter.
- `mobile/bin/run_engine_vectors.dart` - Dart command-line vector runner.
- `scripts/verify-engine-parity.ps1` - compiles and runs both implementations against every vector.

## State Contract

The engine accepts `excused`, `periodClosed`, `qualifyingTotal`, and `target`.

1. Excused takes precedence.
2. A qualifying total at or above a non-negative target returns Met.
3. A below-target open period returns Open.
4. A below-target closed period returns Missed.
5. Negative totals or targets are rejected.

## Assumptions and Edge Cases

- This spike proves parity and rule determinism, not the full universal engine.
- No floating-point arithmetic is used.
- Target zero is valid and means a zero-quantity period is Met once evaluated.
- Excused periods neither rise nor break a streak.
- This is a deliberately small walking-skeleton foundation for later streak and period implementations.

## Verification

Prerequisites: Java 17+ and Dart in `PATH`.

From the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\verify-engine-parity.ps1
```

The command compiles the Java implementation, runs every shared JSON vector in Java and Dart, and fails on
an implementation mismatch or a value not equal to the shared expected state.
The Android debug build also compiles the same Java source used by the backend, and the Flutter tests
verify that Android delegates through the platform channel.

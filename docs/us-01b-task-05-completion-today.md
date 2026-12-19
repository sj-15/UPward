# US-01b Task 5: completion and Today (S-05)

## Delivered

Added the final onboarding outcomes. `Done` is available only after a first habit has been saved. `Skip for now` explicitly completes onboarding without requiring a habit. Both outcomes persist `currentStep: COMPLETE`; the skip path also persists `skipForNow: true`. Returning users with a completed state land on Today.

Today is a read-only first-run screen. It shows the user's primary objective and saved first habits, including their domain, target and schedule. A user who skipped sees a calm empty state. Habit logging and the full Today dashboard remain outside this onboarding task.

## Persistence and validation

- Flyway migration `V5__persist_onboarding_skip_choice.sql` adds the account-scoped skip choice with a backward-compatible `false` default.
- `PUT /api/onboarding` accepts `currentStep: COMPLETE` only when profile basics are present and either the account has a saved first habit or `skipForNow` is explicitly true.
- `skipForNow` is valid only with `COMPLETE`. The backend treats rows in `user_habits` as active because lifecycle controls are not part of US-01b.
- The existing V3 step constraint already permits `COMPLETE`; no table rewrite is needed.

## Paths

- `backend/server/src/main/resources/db/migration/V5__persist_onboarding_skip_choice.sql` - persisted skip choice.
- `backend/server/src/main/java/com/upward/server/onboarding/OnboardingState.java` - `COMPLETE` step and skip field.
- `backend/server/src/main/java/com/upward/server/onboarding/OnboardingService.java` - completion guards.
- `backend/server/src/main/java/com/upward/server/onboarding/OnboardingRepository.java` - save/load completion state.
- `backend/server/src/main/java/com/upward/server/onboarding/FirstHabitRepository.java` - account-scoped habit existence check.
- `mobile/lib/onboarding/onboarding_state.dart` - Flutter complete state and skip serialization.
- `mobile/lib/onboarding/first_habit_screen.dart` - guarded Done and explicit Skip for now actions.
- `mobile/lib/onboarding/domain_selection_screen.dart` - routes completed accounts to Today.
- `mobile/lib/today/today_screen.dart` - read-only first-run Today view and skipped empty state.
- `backend/server/src/test/java/com/upward/server/onboarding/OnboardingServiceTest.java` - completion and skip validation.
- `backend/server/src/test/java/com/upward/server/onboarding/OnboardingPersistencePostgresIntegrationTest.java` - skip-state persistence and account isolation on PostgreSQL.
- `backend/server/src/test/java/com/upward/server/onboarding/FirstHabitServiceTest.java` - custom-only suggestions, selected-domain validation, and copied template values.
- `mobile/test/onboarding/onboarding_state_test.dart` - completed-state serialization and resume compatibility.
- `mobile/test/onboarding/first_habit_flow_test.dart` - custom-domain creation, resume, skip, completion, and Today routing.

## Manual verification

1. With no saved habits, confirm Done is disabled. Choose Skip for now; confirm the app routes to Today and `GET /api/onboarding` returns `COMPLETE` and `skipForNow: true`.
2. With a saved first habit, confirm Done completes onboarding and routes to Today; confirm the habit appears with its domain, target and schedule.
3. Call `PUT /api/onboarding` with `COMPLETE` and `skipForNow: false` for an account without habits; confirm HTTP 400. Confirm `skipForNow: true` on a non-complete step also returns HTTP 400.
4. Restart the app with a completed account and confirm it opens Today. Confirm a skipped account shows the empty state.

Flutter tests and analysis pass. Maven tests pass against a dedicated disposable PostgreSQL database, including all five Flyway migrations and the onboarding account-isolation cases. Android native tests pass, and the debug APK builds and installs on the connected device. A signed-in end-to-end device walkthrough still requires an interactive Google sign-in.

# US-01b Task 4: first habit (S-04 / S-11)

## Delivered

Added the first-habit step after profile basics. Suggestions are filtered to the user's selected built-in domains. A user can open a suggestion, edit its name, domain, behaviour, measurement, unit, target, rule, and schedule, then save it. A custom-only domain still has the Make my own path even when no suggestions are available. More than one habit can be added.

Saved habits contain a copy of the submitted values, including an optional editable description prefilled from a
suggestion. The template key and version are retained as provenance only when the saved domain matches the source
template; changing to another selected domain turns the configuration into an independent custom habit without
template provenance. Habits are scoped to the authenticated account and cascade-delete with that account.

The onboarding route now opens S-04 when the saved step is `FIRST_HABIT`. This task does not add completion, skip, or Today navigation; those belong to Task 5.

## API and storage

- `GET /api/onboarding/first-habit-suggestions` returns suggestions matching selected domains.
- `GET /api/onboarding/first-habits` returns the signed-in user's saved habits.
- `POST /api/onboarding/first-habits` validates and saves a habit while the onboarding step is `FIRST_HABIT`.
- Flyway migration `V4__create_first_habits.sql` creates `user_habits` with enum, target, schedule, and template provenance constraints.
- Flyway migration V6 adds optional habit description storage for adoption and custom creation.
- The initial versioned catalog contains career problem practice, health gym sessions, and knowledge reading suggestions. Other built-in and custom domains remain usable through custom habit creation.

## Files

- `backend/server/src/main/resources/db/migration/V4__create_first_habits.sql` - account-scoped habit table and constraints.
- `backend/server/src/main/java/com/upward/server/onboarding/FirstHabitModels.java` - request/response and catalog types.
- `backend/server/src/main/java/com/upward/server/onboarding/FirstHabitCatalog.java` - versioned initial suggestions.
- `backend/server/src/main/java/com/upward/server/onboarding/FirstHabitRepository.java` - account-scoped insert and list queries.
- `backend/server/src/main/java/com/upward/server/onboarding/FirstHabitService.java` - domain, field, step, and schedule validation.
- `backend/server/src/main/java/com/upward/server/onboarding/FirstHabitController.java` - authenticated suggestion and habit endpoints.
- `backend/server/src/main/java/com/upward/server/onboarding/OnboardingRepository.java` - selected-domain lookup for suggestions and validation.
- `mobile/lib/onboarding/first_habit_models.dart` - typed models and JSON mapping.
- `mobile/lib/onboarding/onboarding_repository.dart` - authenticated API calls.
- `mobile/lib/onboarding/first_habit_screen.dart` - suggestions, editable form, custom entry, and saved habit list.
- `mobile/lib/onboarding/domain_selection_screen.dart` - routes `FIRST_HABIT` to S-04.

## Assumptions and edge cases

- Initial suggestions are a small static catalog with explicit version numbers; a catalog management interface is outside this task.
- Users may change the suggested habit's domain to any domain already selected. The source template key records which suggestion seeded the copy.
- Daily schedules store a frequency count of one; weekly schedules accept one through seven sessions.
- Habit name is limited to 120 characters and unit to 40. Targets must be finite and non-negative. The API rejects unselected domains and requests made before the first-habit step.
- Custom domains have no seeded suggestions today, but can be selected in the custom habit editor.

## Manual verification

1. Complete domain selection and profile basics. Confirm the saved `FIRST_HABIT` state opens the first-habit screen.
2. Select a built-in domain with a suggestion. Open it, edit multiple fields including its domain and schedule, add it, and confirm the submitted values appear in the saved list.
3. Add a second habit and confirm both remain visible. Reload the screen and confirm both are returned by `GET /api/onboarding/first-habits`.
4. Select only a custom domain. Confirm the no-suggestions message appears and Make my own still creates a habit.
5. Call the endpoints without authentication, with an unselected domain, and with invalid schedule/target values; confirm authentication or validation errors and no invalid row is stored.

Static analysis and compilation are the local checks for this task. Automated tests were not added or run.

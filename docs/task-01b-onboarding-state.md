# US-01b Task 1: onboarding state and persistence

## Scope delivered

Task 1 establishes the resumable onboarding state contract. The backend stores one state per authenticated account in
PostgreSQL, and the Flutter data layer can load and replace that state through the authenticated API.

The state contains:

- Current step: `DOMAINS`, `BASICS`, or `FIRST_HABIT`.
- Selected predefined domain keys and custom domain IDs/names.
- Confirmed IANA time zone, when supplied.
- Week start (`MONDAY` by default, or `SUNDAY`).
- Primary objective (up to 500 characters).

New accounts with no saved onboarding row receive an empty `DOMAINS` state. The API permits no selected domains while
on that step, but rejects advancing without one. Moving to `FIRST_HABIT` requires a valid time zone and non-empty
objective. Each save replaces the state atomically, so retrying the same save is safe. Account deletion cascades through
the onboarding tables.

## Paths added or updated

- `backend/server/src/main/resources/db/migration/V3__create_onboarding_state.sql`
- `backend/server/src/main/java/com/upward/server/onboarding/OnboardingState.java`
- `backend/server/src/main/java/com/upward/server/onboarding/OnboardingController.java`
- `backend/server/src/main/java/com/upward/server/onboarding/OnboardingService.java`
- `backend/server/src/main/java/com/upward/server/onboarding/OnboardingRepository.java`
- `backend/server/src/main/java/com/upward/server/auth/AuthenticatedUser.java`
- `backend/server/src/main/java/com/upward/server/auth/AuthService.java` (public authenticated identity lookup for the onboarding module)
- `backend/server/src/main/java/com/upward/server/auth/AuthModels.java` (moves the identity record to its own public type)
- `mobile/lib/onboarding/onboarding_state.dart`
- `mobile/lib/onboarding/onboarding_repository.dart`
- `mobile/lib/auth/auth_service.dart` (read the existing secure session token for authorized module calls)

## API contract

All routes require `Authorization: Bearer <UPWARD session token>`.

### `GET /api/onboarding`

Returns the caller's saved state, or the empty state described above. The caller's account ID comes from the validated
session; it is never accepted from the request.

### `PUT /api/onboarding`

Replaces the caller's onboarding state and returns the persisted representation. Example:

```json
{
  "currentStep": "BASICS",
  "selectedDomains": [
    { "domainKey": "career", "customName": null },
    { "domainKey": "custom:123e4567-e89b-12d3-a456-426614174000", "customName": "Creative work" }
  ],
  "timeZoneId": "Asia/Kolkata",
  "weekStartDay": "MONDAY",
  "primaryObjective": "Prepare for interviews"
}
```

Supported predefined keys are `career`, `academics`, `health`, `knowledge`, `finance`, `digital_wellness`,
`behaviour`, and `lifestyle`. Custom keys have the form `custom:<UUID>`. Invalid keys, duplicate selections,
duplicate custom names, invalid time zones, blank objectives, and invalid step progression return HTTP 400 with
`invalid_onboarding_state`. Unauthenticated or expired sessions return HTTP 401.

## Postman

Import [`postman/UPward-Onboarding.postman_collection.json`](../postman/UPward-Onboarding.postman_collection.json) into
Postman. Set the collection's `sessionToken` variable to a valid UPWARD session token, then run either request. The
default `baseUrl` is `https://localhost:18443`, the local HTTPS endpoint from the Compose setup; update it when using a
different server. For local HTTPS, trust the development certificate or configure Postman's SSL certificate
verification for your local setup.

## Assumptions and limits

- State is account-scoped and server-persisted so a signed-in user can resume across app restarts and devices.
- Saving currently requires connectivity. There is no local onboarding cache or offline merge policy in this task.
- The state row is included in account erasure through cascading foreign keys. Export must include all onboarding
  state and domain selections, including custom-domain keys/names; it must also include first habits, optional
  descriptions, and template provenance/version. The export endpoint is tracked separately and is not implemented
  here. See [`us-01b-approval-fixes.md`](us-01b-approval-fixes.md) for the full FR-PRV-01 inventory.
- A custom domain receives a stable UUID from the client. Domain screens and custom-domain UI are Task 2.
- Time zone confirmation, step controls, first-habit data, skip choice, and final completion routing are outside Task 1.
- Objective and custom-domain names are user content. The API does not log request bodies or these values.

## Verification

1. Start the existing PostgreSQL-backed service with a valid account/session. Flyway should apply migration V3 on
   startup.
2. Call `GET /api/onboarding` with the session token; confirm the empty `DOMAINS`, empty-domain, Monday-default state.
3. `PUT` a `BASICS` state with one predefined or custom domain, timezone, week start, and objective; confirm the
   response matches the persisted values.
4. Restart the service and call `GET` again; confirm the state resumes.
5. Try to advance to `BASICS` with no domains, or to `FIRST_HABIT` with missing basics; confirm HTTP 400.
6. Repeat the save with another account and confirm each account receives only its own state. Use an expired token and
   confirm HTTP 401.
7. Run the Android/backend build checks used by the repository before continuing to Task 2.

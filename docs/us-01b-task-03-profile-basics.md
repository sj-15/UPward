# US-01b Task 3: profile basics (S-03)

## Delivered

Added the profile-basics step after domain selection. It captures a confirmed device-prefilled IANA time zone from a
searchable picklist, week start (Monday default, Sunday optional), and one required primary objective. The detected
time zone is selected by default; users can search for and choose another IANA zone. Continue saves these fields through the
existing account-scoped onboarding API and advances the saved step to `FIRST_HABIT`. When a user returns with the
saved step at `BASICS`, the form resumes with any previously saved values.

Android obtains the current system time-zone ID and available IDs through a `com.upward/device` method channel using
`TimeZone.getDefault().id` and `TimeZone.getAvailableIDs()`. If the platform list is unavailable, a short common-zone
list remains selectable. The server validates the chosen time-zone ID; invalid IDs remain on the form with a clear
message. The objective is trimmed and limited to 500 characters. User-entered values are not logged.

## Files

- `mobile/lib/onboarding/profile_basics_screen.dart` — S-03 fields, validation, persistence, resume, and loading/errors.
- `mobile/lib/onboarding/device_time_zone.dart` — typed method-channel call for the device's IANA time-zone ID.
- `mobile/lib/onboarding/domain_selection_screen.dart` — routes saved `BASICS` state to S-03 and displays the saved basics afterward.
- `mobile/android/app/src/main/kotlin/com/upward/upward_mobile/MainActivity.kt` — implements the Android time-zone method-channel call.
- `docs/us-01b-task-03-profile-basics.md` — this implementation and verification note.

## Verification

1. Start on the domain screen, select at least one domain, and continue. Confirm S-03 appears with the device time zone prefilled.
2. Confirm the device time zone is preselected and another time zone can be searched and selected. Confirm Monday is
   selected by default; choose Sunday and enter a primary objective.
3. Continue and call `GET /api/onboarding`; confirm `currentStep: FIRST_HABIT` and the chosen time zone, week start, and objective.
4. Restart while the server state is `BASICS`; confirm saved values are restored and an unset time zone is detected again.
5. Enter an invalid time-zone ID and confirm the server rejects it while the form displays a correction message.

Formatting, static analysis, and Android debug build are the local checks for this task. Automated tests were not added or run.

FR-ONB-03 locale decision: date display and currency are initialized from the Android device locale and remain
editable in S-23 profile settings; they are outside the S-03 onboarding form. Date-of-birth API values remain ISO
`YYYY-MM-DD`. Currency values use an ISO 4217 code, with no implicit conversion. See
[`us-01b-approval-fixes.md`](us-01b-approval-fixes.md).

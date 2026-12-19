# US-01b Task 2: domain selection (S-02)

## Delivered

Added the first onboarding screen and connected it to the authenticated session. It loads the saved onboarding state,
shows the eight predefined domains with no default selection for a new account, supports multi-select and custom
domain creation, and saves the selected domains before setting the persisted step to `BASICS`.

The screen follows the S-02 content order from the UI/UX notes: Career, Health, and Knowledge first, followed by the
remaining predefined domains. Behaviour is described neutrally as “Habits you want to change.” Each tile is
checkbox-accessible and has a touch target sized by Flutter's standard list-tile layout. The screen follows system
light/dark theme selection.

Custom domains are selected when created, have trimmed names limited to 40 characters, and receive a random UUIDv4
key. A custom-only selection can continue without a template. Existing selections are restored from the API. If the
saved step is already beyond `DOMAINS`, the screen displays the saved domain summary instead of reopening selection.
The next step is intentionally left for Task 3.

## Files

- `mobile/lib/onboarding/domain_selection_screen.dart` — S-02 UI, selection, custom-domain form, API save, and loading/error states.
- `mobile/lib/main.dart` — connects the onboarding screen after sign-in/session restore and shares the configured API client.
- `docs/us-01b-task-02-domain-selection.md` — this implementation and verification note.

## Verification

1. Sign in on a fresh account and confirm all eight predefined domains are initially unchecked.
2. Confirm Continue is disabled with no selection; select multiple domains and confirm it enables.
3. Create a custom domain, select only it, and continue. Confirm the API returns the custom UUID/name and `currentStep: BASICS`.
4. Select a predefined domain and custom domain together; restart the app and confirm the API-loaded state is shown.
5. Try a blank or duplicate custom name; confirm it is not added. Confirm a long custom name is limited to 40 characters.
6. Disconnect the API and confirm the screen shows a neutral retry message without logging domain names.
7. Confirm sign-out remains available and the screen follows both light and dark system themes.

Formatting was applied with `dart format`. No automated tests were added or run for this task.

## UI corrections

The first Android run exposed a split Material implementation: the app root used the `material_ui` package while this
screen used Flutter's `material.dart`. This left `AppBar` and dialog widgets without their expected localization
ancestor. The app now uses Flutter's Material library consistently, the unused `material_ui` dependency was removed,
and `uses-material-design` is enabled so standard Material icons are bundled. The progress label now explicitly says
“Step 1 of 3”; the selected-domain count is shown separately so choosing domains does not appear to advance the step.

After these corrections, `flutter analyze lib/main.dart lib/onboarding` reported no issues and
`flutter build apk --debug` completed successfully.

The custom-domain Create action also exposed an inherited-widget deactivation assertion on Android. Custom-domain
entry now expands inline instead of opening and closing a dialog route. The screen validates the name in place and
uses stable keys for domain rows and the create form so adding a row preserves the identity of neighboring widgets.

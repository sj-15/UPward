# US-01b approval fixes and decisions

## Privacy and terms

The sign-in UI shows a development-build privacy notice separately from a Terms of Use draft. The notice describes
the birth-date eligibility check (not retained), Google account identifier, secure device session credential and
server-side credential hash, onboarding fields, HTTPS transport, and current lack of in-app export/deletion controls.
Terms acceptance is a separate checkbox and is required before Google sign-in. Neither control requests
sensitive-monitoring consent.

Before production use, replace the development notice and terms with approved legal copy and add the product's
controller/contact, actual hosting region, retention schedule, and production export/deletion routes. The current
text deliberately does not claim these unknown details.

## FR-ONB-03 locale defaults

- Week start defaults to Monday, as required by FR-ONB-03.
- Date display defaults to the Android device locale's localized short-date format and remains editable in S-23.
  Date-of-birth transport is a separate canonical ISO `YYYY-MM-DD` value; it is not affected by display format.
- Currency defaults to the ISO 4217 currency associated with the device locale's region and remains editable in
  S-23. If the locale has no resolvable region currency, require an explicit selection before creating a currency
  habit. Store the currency code with currency values; never convert amounts implicitly.
- Date-format and currency controls are not part of US-01b's S-03 screen. They belong to S-23 profile settings.

## First-habit description

Description is an optional part of adopting or creating a first habit. A template description pre-fills the editable
field; the adopted habit stores its own copy (maximum 1,000 characters). A custom habit may omit it. Later template
changes do not alter that copy. Flyway V6 adds nullable storage for existing habits without changing earlier
migrations.

When the user changes the selected domain away from a template's domain, the habit is submitted as an independent
custom configuration without template provenance. The API rejects a request that pairs a template key with a
different domain.

## Step and export invariants

The API permits saving the current step or advancing exactly one step from persisted state:
`DOMAINS -> BASICS -> FIRST_HABIT -> COMPLETE`. It rejects skipped and regressed steps. A skip selection is only
valid with `COMPLETE`.

The planned FR-PRV-01 export must include the onboarding step, time zone, week-start day, primary objective,
skip choice, all selected built-in domains, custom-domain keys and names, and first habits including their optional
descriptions, domain keys, behavior/measurement/target/schedule values, and template provenance/version. Custom
domains and first habits are account-owned and cascade-delete with their account. The export endpoint is not yet
implemented; this inventory documents its required contents.

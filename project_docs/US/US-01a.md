## Sprint 1 · MVP · P0

**Story ID:** US-01a
**Backlog reference:** B01a
**Estimate:** XL
**Classification:** Core
**Dependency:** EN-01
**Outcome:** Unblocks everything
**Requirements covered:** ONB-001 (Google), FR-ONB-05, NFR-004, NFR-012, NFR-013

### User story

As a user, I want to sign in on my phone to a deployed service, so that my data has a safe home.

### Acceptance criteria

- [ ] **Eligible user sign-in:** Given an eligible new user, when I pass the age check and sign in with Google, then an account exists and I stay signed in after restart.
- [ ] **Under-18 rejection:** Given an under-18 date, when I continue, then no account or date is stored.
- [ ] **Sign-out invalidates token:** Given I sign out, when the old token is replayed, then it is refused.
- [ ] **Shared engine parity:** Given the shared engine module, when the Android build runs its sample vector, then it matches the server result.
- [ ] **Backup restore:** Given last night’s backup, when I run the restore script, then the database returns.
- [ ] **Production deployment and Android demonstration:** Before this story is marked Done, deploy the backend and PostgreSQL to an approved production environment with encrypted data and backups, then demonstrate Google sign-in from the Android app against that environment. This remains a story completion gate and does not block merging the development implementation. Local Compose, CI, and a mock sign-in do not satisfy this criterion.

### Implementation task order

1. [ ] **Engine spike:** establish the shared engine module and a sample test vector that can be run by Android and the server.
2. [ ] **Server and database deploy:** provision and deploy the service and database required for sign-in and account persistence.
3. [ ] **Sign-in:** implement Google sign-in, account creation, age-check handling, session persistence across app restart, and token invalidation on sign-out.
4. [ ] **CI and backup:** add the build/test pipeline and a repeatable database backup/restore script; verify restore using the previous night's backup.

### Definition of done

- [ ] All acceptance criteria pass and are demonstrated with repeatable tests.
- [ ] Android and server sample-vector results match.
- [ ] Sign-out token-replay rejection is verified, not just client-side logout.
- [ ] The under-18 path creates no account and does not persist the supplied date.
- [ ] CI runs the relevant automated checks successfully.
- [ ] Backup and restore procedure is documented and a restore has been verified, including a real restore from the production encrypted backup before the story is marked Done.
- [ ] Deployment, configuration, and operational steps needed to reproduce the walking skeleton are documented.
- [ ] Production deployment, at-rest encryption evidence, production backup restore, and Android sign-in demonstration are recorded before the story is marked Done. These launch-stage gates are independent of approval and merge of the development implementation PR.

### Notes

This issue represents the first foundation story in the UPWARD backlog. Keep the implementation limited to the walking skeleton and sign-in outcome; onboarding and first-habit creation are tracked separately in **US-01b**.

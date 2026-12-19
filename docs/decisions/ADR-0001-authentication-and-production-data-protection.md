# ADR-0001: Authentication, sessions, and production data protection

**Status:** Accepted for the US-01a implementation baseline  
**Scope:** US-01a sign-in and the production-readiness gate

## Context

US-01a needs Google authentication, durable accounts, revocable sessions, age eligibility checks, and a
recoverable database. Its local Compose stack is loopback-only and is not a production deployment.

## Decisions

1. The backend verifies Google ID tokens against the configured server OAuth audience. It rejects invalid
   birth dates and under-18 dates before Google verification or database access, and does not persist birth
   dates.
2. The backend issues random opaque bearer sessions, stores only a SHA-256 token hash in PostgreSQL, and
   checks expiry and revocation on every protected request. Flyway owns schema creation and evolution.
3. Google sign-in is limited to five requests per client IP per 60 seconds by default. This process-local
   protection is bounded and is not a substitute for shared edge/API-gateway limits in a multi-instance
   production deployment.
4. Production PostgreSQL data volumes, snapshots, and backups must use the selected provider's managed
   encryption-at-rest and key-management facilities. Backups must be encrypted independently of transfer
   TLS, with restricted key access, documented retention/rotation, and a verified restore procedure.
5. A production backend and an Android sign-in demonstration against it remain mandatory US-01a exit gates.
   The approved target is AWS App Runner and private Multi-AZ RDS PostgreSQL, for an AWS account already
   enabled for App Runner. The Terraform baseline enables customer-managed KMS encryption and rotation for
   RDS storage; RDS automated backups and snapshots inherit the database key. The current repository has no
   applied production resources or verification evidence; local Compose, Terraform validation, and CI do not
   meet those gates.

## Consequences

- Session credentials are not stored in plaintext in PostgreSQL; age data is not retained.
- Rate limit defaults are adjustable through environment configuration, but production must also apply
  shared ingress limits.
- The production configuration is single-instance because rate limiting is process-local; do not raise its
  App Runner maximum size until shared rate limiting exists.
- No production deployment or at-rest-encryption evidence can be claimed from this ADR alone. The release
  gate stays open until AWS access is configured, resources are applied, encrypted restore and Android
  sign-in are demonstrated, and final review is recorded.

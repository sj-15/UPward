# UPward
Personal Growth, Habit Intelligence &amp; Behavior Management Platform

See [Task 4 CI and database backup/restore verification](docs/task-04-ci-backup-restore.md) for automated
checks and repeatable PostgreSQL backup and restore instructions.

The authoritative [US-01a story](./project_docs/US/US-01a.md) and its
[authentication and production data-protection decision](docs/decisions/ADR-0001-authentication-and-production-data-protection.md)
are versioned here. Production deployment, encrypted PostgreSQL/backups, and Android sign-in against that
environment remain explicit completion gates. The approved AWS App Runner/RDS Terraform baseline and
deployment prerequisites are documented in [infra/aws](infra/aws/README.md); it has not been applied.

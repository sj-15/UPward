# Task 4: CI and Database Backup/Restore Verification

## CI checks

`.github/workflows/ci.yml` runs on pushes, pull requests, manual dispatch, and nightly at 02:17 UTC.
It checks:

- The shared Java/Dart engine against every vector in `shared_engine/vectors/minimum_period_vectors.json`.
- The Android Gradle unit test runs those same vectors against the native engine class packaged into the
  Android application; this does not substitute a mocked Flutter method channel.
- Backend server tests with `mvn -B -f backend/pom.xml -pl server -am test`.
- Flutter static analysis, unit/widget tests, and an Android debug APK build.
- PostgreSQL integration tests against the job's PostgreSQL 16 service using Flyway migrations and real
  account/session queries, including persistence, expiry, and revocation. These tests are enabled only when
  `UPWARD_TEST_DB_URL` points to a PostgreSQL test database; set the matching username/password variables
  for local runs, and use only a disposable database.
- A PostgreSQL backup/restore rehearsal that starts the backend to apply Flyway migrations, inserts
  actual account and session rows, restores a custom-format backup into a fresh target database, and
  verifies the account, session hash, and migration history.

The scheduled job is an isolated recovery rehearsal with disposable CI data. It does not connect to
production, retain database backups, or replace a managed off-site backup policy.

## Database client and environment

Install PostgreSQL client utilities (`pg_dump`, `pg_restore`, `createdb`, `dropdb`, and `psql`) and make
them available on `PATH`. The scripts use PostgreSQL's standard libpq environment variables:

| Variable | Purpose |
| --- | --- |
| `PGHOST` | PostgreSQL server host (defaults to libpq's local socket/host). |
| `PGPORT` | PostgreSQL port (defaults to 5432). |
| `PGUSER` | PostgreSQL role; required by the restore script as the target database owner. |
| `PGPASSWORD` | Optional password; use `.pgpass` or another libpq-supported method instead where appropriate. |
| `PGDATABASE` | Database to back up and, for restore, the administrative database used to create the target. |
| `BACKUP_FILE` | Optional exact output path for the backup script. |
| `BACKUP_DIR` | Optional output directory when `BACKUP_FILE` is unset; defaults to `backups/` in the repository. |
| `RESTORE_TARGET_DB` | Required restore destination. It is dropped and recreated, so it must not be `PGDATABASE`. |

Use a role with permission to read the source database and to create/drop the restore target. Store
credentials outside the repository; never commit `.env` or database passwords.

## Create and verify a backup (PowerShell)

Set `PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD` (or configure `.pgpass`), and `PGDATABASE` for the
source database. Then run:

```powershell
$env:PGHOST = 'localhost'
$env:PGPORT = '15432'
$env:PGUSER = 'upward'
$env:PGDATABASE = 'upward'
$env:PGPASSWORD = [System.IO.File]::ReadAllText('.local-secrets\postgres_password')
.\scripts\backup-database.ps1
```

By default this writes a timestamped custom-format dump to `backups/`. Set `BACKUP_FILE` to choose an
exact path, or `BACKUP_DIR` to change the output directory. The script fails if `pg_dump` fails or
does not produce a non-empty file. For the Compose database, the host port defaults to `15432` and
can be changed with `POSTGRES_HOST_PORT`.

## Restore a prior-night backup into a clean target

Choose a separate target database and point the script at the desired backup file:

```powershell
$env:RESTORE_TARGET_DB = 'upward_restore_test'
.\scripts\restore-database.ps1 -BackupFile .\backups\upward-20250101-021700.backup
```

The script drops and recreates only `RESTORE_TARGET_DB`, restores in a transaction, and confirms that
the known `public.accounts` table can be queried. Review the printed row count and verify any expected
record for the application dataset, for example:

```powershell
psql --dbname $env:RESTORE_TARGET_DB --set ON_ERROR_STOP=1 `
  --command "SELECT id, google_subject FROM public.accounts ORDER BY created_at;"
```

Never point `RESTORE_TARGET_DB` at a database containing data you need to keep. For a rehearsal without
an existing nightly dump, use a test snapshot and verify a known record as the CI job does.

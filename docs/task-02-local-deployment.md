# US-01a Task 2: Local Backend and Database

## Scope and limits

This task provides a local-only, reproducible backend and PostgreSQL stack. The Spring Boot service exposes
Actuator health/readiness endpoints and reports unhealthy when PostgreSQL is unavailable. Flyway creates the
initial account and session tables. The backend depends on the pure-JVM shared engine module.

Authentication/token issuance and authorization remain Task 3. The health endpoint is intentionally public.
This local setup terminates HTTPS at Caddy using its private local CA and binds the test endpoint to loopback.
It does not provision public DNS or a cloud runtime. Do not expose it to a network or use it for production data.

## Configuration and data

- Copy `.env.example` to `.env` and create `.local-secrets/postgres_password` containing a random local-only
  password. Compose mounts the file as a Docker secret for PostgreSQL and the backend.
- `.env` and `.local-secrets/` are ignored by Git; do not commit secrets.
- PostgreSQL is published only on the host loopback interface at `127.0.0.1:15432` by default
  (`POSTGRES_HOST_PORT` overrides the port). It is not exposed to other machines or interfaces.
- The named `upward-postgres-data` volume preserves data across container recreation.
- Flyway migration `V1` creates `accounts` and `user_sessions`; sessions store a token hash, expiry and
  revocation timestamp, not a plaintext bearer token.
- The local named volume and local backup files are not encrypted by this Compose configuration. Keep
  local test data non-sensitive and use host-disk encryption where required.

## Start and verify (PowerShell)

From the repository root:

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
New-Item -ItemType Directory -Force .local-secrets | Out-Null
if (-not (Test-Path .local-secrets\postgres_password)) {
  $settings = Get-Content .env -Raw | ConvertFrom-StringData
  $password = $settings['POSTGRES_PASSWORD']
  if (-not $password) {
    $bytes = New-Object byte[] 32
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes)
    $password = [Convert]::ToBase64String($bytes)
    $rng.Dispose()
    $bytes = $null
  }
  [System.IO.File]::WriteAllText((Join-Path $PWD '.local-secrets\postgres_password'), $password)
  $settings.Clear()
  $settings = $null
  $password = $null
}
docker compose up --build -d
docker compose ps
docker compose cp proxy:/data/caddy/pki/authorities/local/root.crt .\local-dev-ca.crt
curl.exe --cacert .\local-dev-ca.crt --ssl-no-revoke https://localhost:18443/actuator/health/readiness
```

Readiness should return `{"status":"UP"}` only when the database health check succeeds. To inspect startup
and migration logs:

```powershell
docker compose logs --no-color db server
```

To stop containers while retaining local database data:

```powershell
docker compose down
```

`docker compose down --volumes` permanently deletes the local database volume.

## Verification boundaries

The service image's health check and the Compose health check use the same database-aware readiness endpoint.
The app is reachable only through Caddy, which publishes HTTPS on `127.0.0.1:18443` by default (override
with `TLS_HOST_PORT` if needed); the backend has no published host port and PostgreSQL is bound to loopback
only for local database tooling. The exported
`local-dev-ca.crt` is a local trust anchor for test clients and is ignored by Git. For Android access over USB
(emulator or physical device), install/trust this local CA on the device and run
`adb reverse tcp:8443 tcp:18443`, then request
`https://localhost:8443/actuator/health/readiness`. Google token verification, authenticated account/session
request flows are implemented separately in Task 3. Public TLS and reachability from outside the local machine
are not claimed as completed by this task. The Android debug build trusts user-installed CAs for local testing;
release builds retain Android's system trust anchors only. `--ssl-no-revoke` is only for local testing because
the private development CA has no revocation endpoint; certificate-chain and hostname validation remain enabled.

## Production data-protection gate

The approved AWS target for this repository is App Runner with a private Multi-AZ RDS PostgreSQL instance.
The Terraform baseline in `infra/aws/` enables a customer-managed KMS key with rotation for the RDS storage;
RDS automated backups and snapshots inherit that key and are retained for 14 days by default. It requires
PostgreSQL TLS, keeps RDS private, and limits database ingress to the App Runner VPC connector. A NAT gateway
provides outbound HTTPS for Google token verification.

This is configuration in version control, not evidence that AWS resources have been provisioned. The Terraform
state backend must be a versioned, private, SSE-KMS-encrypted S3 bucket before applying because state contains
the generated database password. Record the AWS region, App Runner URL, KMS key ARN, backup retention, and
restore evidence after deployment; do not record key material or credentials. Verify restoration from an
encrypted RDS backup and verify actual Android Google sign-in against the deployed HTTPS endpoint.

Local Compose volumes and backup files remain unencrypted by this cloud configuration. Do not use them for
production data. Production deployment remains blocked until the AWS configuration is applied, the encrypted
backup restore and Android sign-in are demonstrated, and the final review is complete.

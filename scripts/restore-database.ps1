param(
    [Parameter(Mandatory = $true)]
    [string]$BackupFile
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($env:PGDATABASE)) {
    throw 'Set PGDATABASE to an administrative database used to create the restore target.'
}
if ([string]::IsNullOrWhiteSpace($env:PGUSER)) {
    throw 'Set PGUSER to the PostgreSQL role that will own the restore target.'
}
if ([string]::IsNullOrWhiteSpace($env:RESTORE_TARGET_DB)) {
    throw 'Set RESTORE_TARGET_DB to the database that should be replaced by the restore.'
}
if ($env:RESTORE_TARGET_DB -notmatch '^[A-Za-z_][A-Za-z0-9_]{0,62}$') {
    throw 'RESTORE_TARGET_DB must be a PostgreSQL identifier containing only letters, digits, or underscores.'
}
if ($env:RESTORE_TARGET_DB -match '^(?i:postgres|template0|template1)$') {
    throw 'RESTORE_TARGET_DB must not be a PostgreSQL system database.'
}
if ([string]::Equals($env:RESTORE_TARGET_DB, $env:PGDATABASE, [System.StringComparison]::Ordinal)) {
    throw 'RESTORE_TARGET_DB must differ from PGDATABASE; refusing to replace the administrative/source database.'
}

$backupPath = (Resolve-Path -LiteralPath $BackupFile -ErrorAction Stop).Path
if (!(Test-Path -LiteralPath $backupPath -PathType Leaf)) {
    throw "Backup file '$backupPath' does not exist."
}

$dropdb = (Get-Command 'dropdb' -ErrorAction Stop).Source
$createdb = (Get-Command 'createdb' -ErrorAction Stop).Source
$pgRestore = (Get-Command 'pg_restore' -ErrorAction Stop).Source
$psql = (Get-Command 'psql' -ErrorAction Stop).Source

& $dropdb --if-exists --force --maintenance-db $env:PGDATABASE $env:RESTORE_TARGET_DB
if ($LASTEXITCODE -ne 0) {
    throw "dropdb failed with exit code $LASTEXITCODE."
}

& $createdb --maintenance-db $env:PGDATABASE --owner $env:PGUSER $env:RESTORE_TARGET_DB
if ($LASTEXITCODE -ne 0) {
    throw "createdb failed with exit code $LASTEXITCODE."
}

& $pgRestore --exit-on-error --single-transaction --no-owner --no-acl --dbname $env:RESTORE_TARGET_DB $backupPath
if ($LASTEXITCODE -ne 0) {
    throw "pg_restore failed with exit code $LASTEXITCODE."
}

$hasAccounts = & $psql --dbname $env:RESTORE_TARGET_DB --tuples-only --no-align --set ON_ERROR_STOP=1 `
    --command "SELECT to_regclass('public.accounts') IS NOT NULL;"
if ($LASTEXITCODE -ne 0) {
    throw "Could not query restored database '$env:RESTORE_TARGET_DB'."
}
if (($hasAccounts | Out-String).Trim() -ne 't') {
    throw "Restore verification failed: public.accounts is missing from '$env:RESTORE_TARGET_DB'."
}

$accountCount = & $psql --dbname $env:RESTORE_TARGET_DB --tuples-only --no-align --set ON_ERROR_STOP=1 `
    --command 'SELECT count(*) FROM public.accounts;'
if ($LASTEXITCODE -ne 0) {
    throw "Could not count restored accounts in '$env:RESTORE_TARGET_DB'."
}

Write-Output "Restored '$backupPath' into '$env:RESTORE_TARGET_DB'; public.accounts contains $($accountCount.Trim()) row(s)."

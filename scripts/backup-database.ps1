$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($env:PGDATABASE)) {
    throw 'Set PGDATABASE to the database to back up.'
}

$pgDump = Get-Command 'pg_dump' -ErrorAction Stop
$root = Split-Path -Parent $PSScriptRoot

if ([string]::IsNullOrWhiteSpace($env:BACKUP_FILE)) {
    $backupDirectory = if ([string]::IsNullOrWhiteSpace($env:BACKUP_DIR)) {
        Join-Path $root 'backups'
    } else {
        $env:BACKUP_DIR
    }

    New-Item -ItemType Directory -Force -Path $backupDirectory | Out-Null
    $env:BACKUP_FILE = Join-Path $backupDirectory "upward-$((Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')).backup"
}

$backupFile = [System.IO.Path]::GetFullPath($env:BACKUP_FILE)
$backupDirectory = Split-Path -Parent $backupFile
New-Item -ItemType Directory -Force -Path $backupDirectory | Out-Null

& $pgDump.Source --format=custom --no-owner --no-acl --file $backupFile --dbname $env:PGDATABASE
if ($LASTEXITCODE -ne 0) {
    throw "pg_dump failed with exit code $LASTEXITCODE."
}
if (!(Test-Path -LiteralPath $backupFile -PathType Leaf) -or (Get-Item -LiteralPath $backupFile).Length -eq 0) {
    throw "pg_dump did not create a non-empty backup at '$backupFile'."
}

Write-Output "Database '$env:PGDATABASE' backed up to '$backupFile'."

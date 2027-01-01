##############################################################################
# verify-schedule-period-parity.ps1
#
# Runs every vector in shared_engine/vectors/schedule_period_vectors.json
# against both the Java SchedulePeriodizer and the Dart SchedulePeriodizer and
# asserts they produce identical results.
#
# Prerequisites:
#   - java (17+) on PATH
#   - dart (from Flutter SDK) on PATH
#   - Maven project already compiled or run:
#       mvn -f backend/pom.xml -pl shared-engine -am compile
#
# Usage (from repo root):
#   powershell -ExecutionPolicy Bypass -File .\scripts\verify-schedule-period-parity.ps1
##############################################################################

$ErrorActionPreference = 'Stop'

$root        = Split-Path -Parent $PSScriptRoot
$vectorsPath = Join-Path $root 'shared_engine\vectors\schedule_period_vectors.json'
$javaClasses = Join-Path $root 'backend\shared-engine\target\classes'
$javaRunner  = Join-Path $root 'backend\shared-engine\src\main\java\com\upward\sharedengine\SchedulePeriodVectorRunner.java'
$javaOutput  = Join-Path $root '.engine-build\schedule-period'
$dartRunner  = Join-Path $root 'mobile\bin\run_schedule_period_vectors.dart'

# Locate dart executable
$dartCommand = Get-Command dart -ErrorAction SilentlyContinue
if ($null -eq $dartCommand) {
    throw "dart not found on PATH. Run from a Flutter-aware shell or add Flutter/bin to PATH."
}
if ($dartCommand.Source.EndsWith('.bat', [System.StringComparison]::OrdinalIgnoreCase)) {
    $dartBin    = Split-Path -Parent $dartCommand.Source
    $flutterRoot = Split-Path -Parent $dartBin
    $dartExe    = Join-Path $flutterRoot 'bin\cache\dart-sdk\bin\dart.exe'
} else {
    $dartExe = $dartCommand.Source
}

# Compile the Java runner (includes already-compiled shared-engine classes)
Write-Host "Compiling Java runner..."
$javaSourceFiles = @(
    (Join-Path $root 'backend\shared-engine\src\main\java\com\upward\sharedengine\ScheduleRule.java'),
    (Join-Path $root 'backend\shared-engine\src\main\java\com\upward\sharedengine\PeriodBoundary.java'),
    (Join-Path $root 'backend\shared-engine\src\main\java\com\upward\sharedengine\SchedulePeriodizer.java'),
    (Join-Path $root 'backend\shared-engine\src\main\java\com\upward\sharedengine\PeriodEvaluationEngine.java'),
    $javaRunner
)
New-Item -ItemType Directory -Force -Path $javaOutput | Out-Null
& javac --release 17 -d $javaOutput @javaSourceFiles
if ($LASTEXITCODE -ne 0) { throw "javac failed" }

# Load vectors
$vectors = Get-Content -Raw $vectorsPath | ConvertFrom-Json
$passed  = 0
$failed  = 0

Push-Location (Join-Path $root 'mobile')
try {
    foreach ($v in $vectors) {
        # Build argument list for the runners
        $activeDaysStr = if ($null -eq $v.activeDays) { '-' } else {
            ($v.activeDays -join ',')
        }
        $intervalDays  = if ($null -eq $v.intervalDays)  { '1'  } else { $v.intervalDays.ToString() }
        $anchorEpochDay= if ($null -eq $v.anchorEpochDay) { '0' } else { $v.anchorEpochDay.ToString() }

        $effectiveStart = if ($null -eq $v.effectiveStartEpochDay) { '-' } else { $v.effectiveStartEpochDay.ToString() }
        $skipDay        = if ($null -eq $v.skipEpochDay)           { '-' } else { $v.skipEpochDay.ToString() }
        $pauseStartDay  = if ($null -eq $v.pauseStartEpochDay)     { '-' } else { $v.pauseStartEpochDay.ToString() }

        $args = @(
            $v.scheduleKind,
            $v.timeZone,
            $v.weekStart,
            $v.frequencyCount.ToString(),
            $activeDaysStr,
            $intervalDays,
            $anchorEpochDay,
            $effectiveStart,
            $skipDay,
            $pauseStartDay,
            $v.evaluationInstantMs.ToString()
        )

        # Build expected result string
        $partialPrefix = if ($v.expectedIsPartial) { 'PARTIAL:' } else { '' }
        if ($v.expectedIsRestDay) {
            # Use expectedOutcomeKind when present (SKIPPED/PAUSED/REST_DAY), else REST_DAY
            $expected = if ($null -ne $v.expectedOutcomeKind) { $v.expectedOutcomeKind } else { 'REST_DAY' }
        } else {
            $expected = "$partialPrefix$($v.expectedPeriodKey)|$($v.expectedStartMs)|$($v.expectedEndExclusiveMs)|$($v.expectedScheduleKind)|$($v.expectedFrequencyCount)"
        }

        # Java
        $java = & java -cp $javaOutput com.upward.sharedengine.SchedulePeriodVectorRunner @args
        # Dart
        $dart = & $dartExe --packages=.dart_tool/package_config.json $dartRunner @args

        $ok = $true
        if ($java -ne $expected) {
            Write-Host "FAIL (Java) $($v.id): got '$java'; expected '$expected'" -ForegroundColor Red
            $ok = $false
        }
        if ($dart -ne $expected) {
            Write-Host "FAIL (Dart) $($v.id): got '$dart'; expected '$expected'" -ForegroundColor Red
            $ok = $false
        }
        if ($ok) {
            Write-Host "PASS $($v.id): $expected" -ForegroundColor Green
            $passed++
        } else {
            $failed++
        }
    }
}
finally {
    Pop-Location
}

Write-Host ""
Write-Host "Results: $passed passed, $failed failed"
if ($failed -gt 0) { exit 1 }

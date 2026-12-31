$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$vectorsPath = Join-Path $root 'shared_engine\vectors\period_evaluation_vectors.json'
$javaSource = Join-Path $root 'backend\shared-engine\src\main\java\com\upward\sharedengine\PeriodEvaluationEngine.java'
$javaRunner = Join-Path $root 'backend\shared-engine\src\main\java\com\upward\sharedengine\PeriodEvaluationVectorRunner.java'
$javaOutput = Join-Path $root '.engine-build\period-evaluation'
$dartRunner = Join-Path $root 'mobile\bin\run_period_evaluation_vectors.dart'
$dartCommand = Get-Command dart
if ($dartCommand.Source.EndsWith('.bat', [System.StringComparison]::OrdinalIgnoreCase)) {
    $dartBin = Split-Path -Parent $dartCommand.Source
    $flutterRoot = Split-Path -Parent $dartBin
    $dartExe = Join-Path $flutterRoot 'bin\cache\dart-sdk\bin\dart.exe'
} else {
    $dartExe = $dartCommand.Source
}

New-Item -ItemType Directory -Force -Path $javaOutput | Out-Null
javac -d $javaOutput $javaSource $javaRunner

Push-Location (Join-Path $root 'mobile')
try {
    $vectors = Get-Content -Raw $vectorsPath | ConvertFrom-Json
    foreach ($vector in $vectors) {
        $lowerBound = if ($null -eq $vector.lowerBound) { '-' } else { $vector.lowerBound }
        $upperBound = if ($null -eq $vector.upperBound) { '-' } else { $vector.upperBound }
        $arguments = @(
            $vector.periodKey,
            $vector.ruleVersion,
            $vector.periodStartMs,
            $vector.periodEndExclusiveMs,
            $vector.evaluationInstantMs,
            $vector.excused.ToString().ToLowerInvariant(),
            $vector.targetKind,
            $lowerBound,
            $upperBound,
            $vector.qualifyingTotal,
            $vector.dataAvailability,
            $vector.scheduleKind,
            $vector.frequencyCount
        )
        $expected = "$($vector.expectedState)|$($vector.expectedReason)"
        $server = & java -cp $javaOutput com.upward.sharedengine.PeriodEvaluationVectorRunner @arguments
        $android = & $dartExe --packages=.dart_tool/package_config.json $dartRunner @arguments

        if ($server -ne $expected) {
            throw "Java vector '$($vector.id)' returned '$server'; expected '$expected'"
        }
        if ($android -ne $expected) {
            throw "Dart vector '$($vector.id)' returned '$android'; expected '$expected'"
        }
        Write-Host "PASS $($vector.id): $expected"
    }
}
finally {
    Pop-Location
}

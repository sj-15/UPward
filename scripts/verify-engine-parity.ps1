$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$vectorsPath = Join-Path $root 'shared_engine\vectors\minimum_period_vectors.json'
$javaSource = Join-Path $root 'backend\shared-engine\src\main\java\com\upward\sharedengine\MinimumPeriodEngine.java'
$javaRunner = Join-Path $root 'backend\shared-engine\src\main\java\com\upward\sharedengine\EngineVectorRunner.java'
$javaOutput = Join-Path $root '.engine-build'
$dartRunner = Join-Path $root 'mobile\bin\run_engine_vectors.dart'

New-Item -ItemType Directory -Force -Path $javaOutput | Out-Null
javac -d $javaOutput $javaSource $javaRunner

Push-Location (Join-Path $root 'mobile')
try {
    $vectors = Get-Content -Raw $vectorsPath | ConvertFrom-Json
    foreach ($vector in $vectors) {
        $server = java "-cp" $javaOutput "com.upward.sharedengine.EngineVectorRunner" `
            $vector.excused $vector.periodClosed $vector.qualifyingTotal $vector.target
        $android = dart run $dartRunner $vector.excused $vector.periodClosed `
            $vector.qualifyingTotal $vector.target

        if ($server -ne $vector.expected) {
            throw "Server vector '$($vector.id)' returned '$server'; expected '$($vector.expected)'"
        }
        if ($android -ne $vector.expected) {
            throw "Android/Dart vector '$($vector.id)' returned '$android'; expected '$($vector.expected)'"
        }
        Write-Host "PASS $($vector.id): $server"
    }
}
finally {
    Pop-Location
}

<#
.SYNOPSIS
    D6-5.3 full DUnitX closure against one prebuilt EXE, one fixture per process.

.DESCRIPTION
    The full suite in one process reaches its Final Summary but exits with an access
    violation afterwards, so a single run cannot answer "did the suite finish".
    `-Module <alias>` cannot be used either: DUnitX collapses on a comma-separated
    multi-fixture `--run:` filter (reproduced with a 232-character filter).

    This driver reuses the already-built DeepBaseTests.exe and runs ONE fixture per
    process, then unions the counts. No recompilation happens per fixture, so the
    whole suite completes in minutes instead of hours.

    A segment that never reached its Final Summary is NOT-COMPLETED, never counted
    as a pass.
#>
[CmdletBinding()]
param(
    [string]$OutDir = (Join-Path (Split-Path -Parent $PSScriptRoot) 'ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-build\dunitx-fixture'),
    [string]$ExePath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'TestResults\build\DeepBaseTests.exe')
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

if (-not (Test-Path $ExePath)) {
    throw "test executable not found: $ExePath"
}

# Resolve every registered fixture from the test sources, the same way run_tests.ps1 does.
# DUnitX matches --run against the FULLY QUALIFIED fixture name (UnitName.TFixtureClass),
# so the bare class name alone matches nothing and reports "Tests Found: 0".
$src = Get-ChildItem -Path (Join-Path $RepoRoot 'Tests') -Filter '*.pas' -File -Recurse |
    ForEach-Object {
        $unitName = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
        $body = [System.IO.File]::ReadAllText($_.FullName, [System.Text.Encoding]::UTF8)
        foreach ($m in [regex]::Matches($body, 'TDUnitX\.RegisterTestFixture\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)')) {
            "$unitName.$($m.Groups[1].Value)"
        }
    }
$Fixtures = $src | Select-Object -Unique
Write-Host ("fixtures resolved: {0}" -f $Fixtures.Count)

$emptyStdin = [System.IO.Path]::GetTempFileName()
$results = New-Object System.Collections.Generic.List[object]
$idx = 0
try {
    foreach ($fx in $Fixtures) {
        $idx++
        $fxDir = Join-Path $OutDir ("fx-{0:D4}-{1}" -f $idx, $fx)
        New-Item -ItemType Directory -Force -Path $fxDir | Out-Null
        $log = Join-Path $fxDir "run.log"

        # One fixture per process. Redirecting stdin to an empty file keeps a
        # non-interactive child from blocking on an open pipe (the same hazard
        # run_tests.ps1 guards against).
        $p = Start-Process -FilePath $ExePath -ArgumentList @(
            "--exitbehavior:Continue", "--run:$fx"
        ) -RedirectStandardInput $emptyStdin -RedirectStandardOutput $log `
            -PassThru -NoNewWindow -Wait -WorkingDirectory (Split-Path -Parent $ExePath)
        $text = ''
        if (Test-Path $log) { $text = [System.IO.File]::ReadAllText($log, [System.Text.Encoding]::UTF8) }

        $reachedSummary = $text -match 'Final Summary|Tests\s+Found'
        $tests = $null; $passed = $null; $failed = $null; $errored = $null
        $mFound = [regex]::Match($text, 'Tests\s+Found\s*:\s*(\d+)')
        $mPass = [regex]::Match($text, 'Tests\s+Passed\s*:\s*(\d+)')
        $mFail = [regex]::Match($text, 'Tests\s+Failed\s*:\s*(\d+)')
        $mErr = [regex]::Match($text, 'Tests\s+Errored\s*:\s*(\d+)')
        if ($mFound.Success) {
            $tests = [int]$mFound.Groups[1].Value
            if ($mPass.Success) { $passed = [int]$mPass.Groups[1].Value }
            if ($mFail.Success) { $failed = [int]$mFail.Groups[1].Value }
            if ($mErr.Success) { $errored = [int]$mErr.Groups[1].Value }
        }
        $redCount = 0
        if ($null -ne $failed) { $redCount += $failed }
        if ($null -ne $errored) { $redCount += $errored }
        $crashed = ($text -match '-1073741819|0xC0000005') -or ($p.ExitCode -eq -1073741819)
        $status = if ($crashed) { 'CRASHED' } elseif (-not $reachedSummary -or $null -eq $tests) { 'NOT-COMPLETED' } elseif ($redCount -gt 0) { 'RED' } else { 'COMPLETED' }

        $results.Add([pscustomobject]@{
            fixture = $fx; exit_code = $p.ExitCode; status = $status
            reached_summary = [bool]$reachedSummary
            tests = $tests; passed = $passed; failed = $failed; errored = $errored
            red_count = $redCount; log = $log
        })
        $t = if ($null -ne $tests) { "$tests" } else { "?" }
        $r = if ($null -ne $redCount) { "$redCount" } else { "?" }
        Write-Host ("[{0}] {1,-52} exit={2} tests={3} red={4}" -f $status, $fx, $p.ExitCode, $t, $r)
    }
} finally {
    if (Test-Path $emptyStdin) { Remove-Item $emptyStdin -Force -ErrorAction SilentlyContinue }
}

$ok = @($results | Where-Object { $_.status -eq 'COMPLETED' })
$redSegs = @($results | Where-Object { $_.status -eq 'RED' })
$crashed = @($results | Where-Object { $_.status -eq 'CRASHED' })
$notDone = @($results | Where-Object { $_.status -eq 'NOT-COMPLETED' })
$summary = [pscustomobject]@{
    generated_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
    exe = $ExePath
    exe_sha256 = (Get-FileHash -Path $ExePath -Algorithm SHA256).Hash.ToUpperInvariant()
    fixtures = $results.Count
    completed_clean = $ok.Count
    red_fixtures = $redSegs.Count
    crashed_fixtures = $crashed.Count
    not_completed = $notDone.Count
    total_tests = ($results | Measure-Object -Property tests -Sum).Sum
    total_red = ($results | Measure-Object -Property red_count -Sum).Sum
    results = $results
}
$summary | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $OutDir 'segments-summary.json') -Encoding UTF8
Write-Host ("TOTAL={0} CLEAN={1} RED={2} CRASHED={3} NOT_COMPLETED={4} TESTS={5} REDCOUNT={6}" -f `
    $results.Count, $ok.Count, $redSegs.Count, $crashed.Count, $notDone.Count, $summary.total_tests, $summary.total_red)
if ($crashed.Count -gt 0 -or $notDone.Count -gt 0 -or $redSegs.Count -gt 0) { exit 1 }
exit 0

<#
.SYNOPSIS
    D6-5.3 segmented full DUnitX run.

.DESCRIPTION
    The full suite in one process exits with an access violation after the last
    test point, which makes "did the suite finish" unanswerable from a single run.
    This driver runs every module alias in its own process with the 300 s suite
    timeout removed, so each segment either finishes naturally or fails with its
    own exit code, and the union of segments is the whole suite.

    Per segment it records: the alias, the exit code, whether the run reached its
    Final Summary, and the parsed test counts. A segment that never reached its
    summary is reported as NOT-COMPLETED rather than being counted as a pass.

    Output: one log per segment plus segments-summary.json.
#>
[CmdletBinding()]
param(
    [string]$OutDir = (Join-Path (Split-Path -Parent $PSScriptRoot) 'ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-build\dunitx')
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$aliases = @(
    'LLM','ORM','DB','CONFIG','FORMSTATE','I18N','HOTKEYS','THEME','SECURITY',
    'LOGGING','MANAGER','SERVICES','NET','RESILIENCE','HB','PERF'
)

$results = New-Object System.Collections.Generic.List[object]
$idx = 0
foreach ($alias in $aliases) {
    $idx++
    $segDir = Join-Path $OutDir ("seg-{0:D2}-{1}" -f $idx, $alias)
    New-Item -ItemType Directory -Force -Path $segDir | Out-Null
    $log = Join-Path $segDir "run.log"

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'D:\Programs\PowerShell\7\pwsh.exe'
    # D6-5.3: no 300 s suite timeout for the whole run. -AllowFilteredCI is required
    # because the CI gate refuses filtered runs by default; this driver is an explicit
    # targeted CI job, which is exactly what that switch exists for.
    $psi.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$RepoRoot\Scripts\run_tests.ps1`" -Type Unit -CI -AllowFilteredCI -Platform Win64 -Module $alias"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.WorkingDirectory = $RepoRoot
    # D6-5.3: no 300 s suite timeout for the whole run.
    $psi.EnvironmentVariables["DEEPBASE_TEST_RUN_TIMEOUT_MS"] = "0"
    $proc = [System.Diagnostics.Process]::Start($psi)
    $so = $proc.StandardOutput.ReadToEnd()
    $se = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    $text = $so + $se
    [System.IO.File]::WriteAllText($log, $text, [System.Text.Encoding]::UTF8)

    $reachedSummary = $text -match 'Final Summary'
    # DUnitX CI prints "Tests: N, Passed: N, Failed: N, Ignored: N" style summaries;
    # accept either shape rather than guessing one format.
    $tests = $null; $passed = $null; $failed = $null; $ignored = $null
    $m = [regex]::Match($text, 'Tests:\s*(\d+)\s*,\s*Passed:\s*(\d+)\s*,\s*Failed:\s*(\d+)\s*,\s*Ignored:\s*(\d+)')
    if ($m.Success) {
        $tests = [int]$m.Groups[1].Value; $passed = [int]$m.Groups[2].Value
        $failed = [int]$m.Groups[3].Value; $ignored = [int]$m.Groups[4].Value
    }
    $completed = $reachedSummary -and ($proc.ExitCode -eq 0 -or $failed -gt 0)
    $status = if ($completed) { 'COMPLETED' } else { 'NOT-COMPLETED' }

    $results.Add([pscustomobject]@{
        alias = $alias
        exit_code = $proc.ExitCode
        status = $status
        reached_final_summary = [bool]$reachedSummary
        tests = $tests; passed = $passed; failed = $failed; ignored = $ignored
        log = $log
    })
    $t = if ($null -ne $tests) { "$tests" } else { "?" }
    $f = if ($null -ne $failed) { "$failed" } else { "?" }
    Write-Host ("[{0}] {1,-11} exit={2} tests={3} failed={4} summary={5}" -f $status, $alias, $proc.ExitCode, $t, $f, $reachedSummary)
}

$ok = @($results | Where-Object { $_.status -eq 'COMPLETED' -and $_.failed -eq 0 })
$notCompleted = @($results | Where-Object { $_.status -ne 'COMPLETED' })
$redSegments = @($results | Where-Object { $_.status -eq 'COMPLETED' -and $_.failed -gt 0 })
$summary = [pscustomobject]@{
    generated_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
    suite_timeout_ms = 0
    segments = $results.Count
    completed = $ok.Count
    not_completed = $notCompleted.Count
    segments_with_failures = $redSegments.Count
    total_tests = ($results | Measure-Object -Property tests -Sum).Sum
    total_failed = ($results | Measure-Object -Property failed -Sum).Sum
    results = $results
}
$summary | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $OutDir 'segments-summary.json') -Encoding UTF8
Write-Host ("TOTAL={0} COMPLETED={1} NOT_COMPLETED={2} RED={3}" -f $results.Count, $ok.Count, $notCompleted.Count, $redSegments.Count)
if ($notCompleted.Count -gt 0 -or $redSegments.Count -gt 0) { exit 1 }
exit 0

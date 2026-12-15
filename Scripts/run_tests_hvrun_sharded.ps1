#requires -Version 7.0
<#
.SYNOPSIS
    WO-20261215-049: Sharded HyperVTester (hvrun) DUnitX full-suite runner & merger.

.DESCRIPTION
    Reuses a precompiled Tests\DeepBaseTests.exe (never recompiles mid-run and
    never invokes -LocalUnsafe), extracts compiled fixtures from Tests\DeepBaseTests.dpr,
    runs one fixture per hvrun.cmd invocation across up to 4 pool VMs in parallel,
    collects each fixture's UnitTestResults.xml, writes per-fixture result.json,
    and aggregates segments-summary.json, <Mode>-merged.json, and a summary line
    in TestResults\_runs\manifest.jsonl.
#>
[CmdletBinding()]
param(
    [ValidateSet('CI', 'NONCI')]
    [string]$Mode = 'CI',

    [int]$MaxParallel = 4,

    [int]$WaitSec = 300,

    [ValidateSet('dpr', 'testsdir')]
    [string]$FixtureSource = 'dpr',

    [string[]]$FilterFixtures = @(),

    [switch]$Resume,

    [switch]$NoManifest,

    [string]$RunId = '',

    [string]$OutBaseDir = '',

    [string]$ExePath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$EmissionModule = Join-Path $PSScriptRoot 'DeepBase.TestRun.Emission.psm1'
if (-not (Test-Path -LiteralPath $EmissionModule)) {
    throw "Missing emission module: $EmissionModule"
}
Import-Module $EmissionModule -Force

if (-not $ExePath) {
    $ExePath = Join-Path $RepoRoot 'Tests\DeepBaseTests.exe'
}
if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf)) {
    throw "Prebuilt test executable not found: $ExePath"
}

$HvRunner = 'D:\_Progs\02Business\docs\bin\hvrun.ps1'
if (-not (Test-Path -LiteralPath $HvRunner -PathType Leaf)) {
    throw "hvrun.ps1 not found at $HvRunner"
}

$MaxParallel = [Math]::Max(1, [Math]::Min(4, $MaxParallel))
$Profile = if ($Mode -eq 'CI') { 'deepbase.unit.ci.v1' } else { 'deepbase.gui.gate.v1' }
if (-not $RunId) {
    $RunId = "20261215-049-sharded-$Mode"
}
if (-not $OutBaseDir) {
    $OutBaseDir = Join-Path $RepoRoot "TestResults\sharded-049\$Mode"
}
New-Item -ItemType Directory -Force -Path $OutBaseDir | Out-Null

function Get-CompiledDprFixtures {
    param([Parameter(Mandatory)][string]$Root)
    $dprPath = Join-Path $Root 'Tests\DeepBaseTests.dpr'
    if (-not (Test-Path -LiteralPath $dprPath)) {
        throw "DeepBaseTests.dpr not found: $dprPath"
    }
    $dprRaw = [System.IO.File]::ReadAllText($dprPath, [System.Text.Encoding]::UTF8)
    $units = [regex]::Matches($dprRaw, "(?m)^\s*([A-Za-z0-9_\.]+)\s+in\s+'([^']+)'")
    $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $ordered = [System.Collections.Generic.List[string]]::new()
    $testsDir = Join-Path $Root 'Tests'
    foreach ($u in $units) {
        $unitName = $u.Groups[1].Value
        $relPath = $u.Groups[2].Value
        $unitFile = [System.IO.Path]::GetFullPath((Join-Path $testsDir $relPath))
        if (-not (Test-Path -LiteralPath $unitFile -PathType Leaf)) { continue }
        $body = [System.IO.File]::ReadAllText($unitFile, [System.Text.Encoding]::UTF8)
        foreach ($m in [regex]::Matches($body, 'TDUnitX\.RegisterTestFixture\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)')) {
            $fq = "$unitName.$($m.Groups[1].Value)"
            if ($set.Add($fq)) { $ordered.Add($fq) }
        }
        foreach ($m in [regex]::Matches($body, '\[TestFixture(?:\([^\)]*\))?\]\s*(?://[^\r\n]*\r?\n\s*)*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*class')) {
            $fq = "$unitName.$($m.Groups[1].Value)"
            if ($set.Add($fq)) { $ordered.Add($fq) }
        }
    }
    return $ordered.ToArray()
}

function Get-TestsDirFixtures {
    param([Parameter(Mandatory)][string]$Root)
    $testsDir = Join-Path $Root 'Tests'
    $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $ordered = [System.Collections.Generic.List[string]]::new()
    Get-ChildItem -Path $testsDir -Filter '*.pas' -File -Recurse | Sort-Object FullName | ForEach-Object {
        $unitName = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
        $body = [System.IO.File]::ReadAllText($_.FullName, [System.Text.Encoding]::UTF8)
        foreach ($m in [regex]::Matches($body, 'TDUnitX\.RegisterTestFixture\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)')) {
            $fq = "$unitName.$($m.Groups[1].Value)"
            if ($set.Add($fq)) { $ordered.Add($fq) }
        }
    }
    return $ordered.ToArray()
}

$exeItem = Get-Item -LiteralPath $ExePath
$exeSha256 = (Get-FileHash -LiteralPath $ExePath -Algorithm SHA256).Hash.ToUpperInvariant()
$exeLastWrite = $exeItem.LastWriteTime.ToString('yyyy-MM-ddTHH:mm:sszzz')
$gitBranch = ((git -C $RepoRoot rev-parse --abbrev-ref HEAD 2>$null) | Out-String).Trim()
$gitHead = ((git -C $RepoRoot rev-parse HEAD 2>$null) | Out-String).Trim()

$allFixtures = if ($FixtureSource -eq 'dpr') {
    Get-CompiledDprFixtures -Root $RepoRoot
} else {
    Get-TestsDirFixtures -Root $RepoRoot
}

if ($FilterFixtures.Count -gt 0) {
    $filterSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($item in $FilterFixtures) {
        if ($item) {
            foreach ($part in ($item -split ',')) {
                $trimmed = $part.Trim()
                if ($trimmed) { [void]$filterSet.Add($trimmed) }
            }
        }
    }
    $allFixtures = @($allFixtures | Where-Object { $filterSet.Contains($_) })
}

if ($allFixtures.Count -eq 0) {
    throw "No fixtures resolved (FixtureSource=$FixtureSource)."
}

$witnessDir = Join-Path $RepoRoot 'TestResults\witness'
$lockInfo = Initialize-TestRunLock -WitnessDir $witnessDir -RunId $RunId -Branch $gitBranch -Head $gitHead
if (-not $lockInfo.Acquired) {
    $holder = $lockInfo.Holder
    throw ("CONCURRENT-RUN-REFUSED: another test runner holds {0} (pid={1}, run_id={2})" -f $lockInfo.LockPath, $holder.pid, $holder.run_id)
}

$startUtc = [datetime]::UtcNow
$startSw = [System.Diagnostics.Stopwatch]::StartNew()
$resultsBySeq = [System.Collections.Concurrent.ConcurrentDictionary[int, object]]::new()

Write-Host ("=== WO-049 Sharded hvrun Start: RunId={0} Mode={1} Profile={2} Fixtures={3} MaxParallel={4} WaitSec={5} ===" -f `
    $RunId, $Mode, $Profile, $allFixtures.Count, $MaxParallel, $WaitSec) -ForegroundColor Cyan
Write-Host ("EXE: {0} | Size={1} | Time={2} | SHA256={3}" -f $ExePath, $exeItem.Length, $exeLastWrite, $exeSha256)

$workerScript = {
    param(
        [int]$Seq,
        [string]$Fixture,
        [string]$OutBaseDir,
        [string]$Profile,
        [int]$WaitSec,
        [string]$HvRunner,
        [string]$EmissionModule,
        [int]$ParentPid,
        [bool]$UseResume
    )
    $ErrorActionPreference = 'Stop'
    Import-Module $EmissionModule -Force

    $safeName = $Fixture -replace '[^A-Za-z0-9_.\-]', '_'
    $fxDir = Join-Path $OutBaseDir ("{0:D4}-{1}" -f $Seq, $safeName)
    New-Item -ItemType Directory -Force -Path $fxDir | Out-Null
    $logPath = Join-Path $fxDir 'run.log'
    $xmlPath = Join-Path $fxDir 'UnitTestResults.xml'
    $resPath = Join-Path $fxDir 'result.json'
    $hvJsonPath = Join-Path $fxDir 'hvrun.json'
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)

    if ($UseResume -and (Test-Path -LiteralPath $resPath) -and (Test-Path -LiteralPath $xmlPath)) {
        try {
            $prev = [System.IO.File]::ReadAllText($resPath, $utf8NoBom) | ConvertFrom-Json
            if ($prev.status -in @('COMPLETED', 'RED') -and -not (Test-TestRunXmlTruncated -Path $xmlPath -MinimumCaseCount 0)) {
                return $prev
            }
        } catch {}
    }

    if (Test-Path -LiteralPath $xmlPath) { Remove-Item -LiteralPath $xmlPath -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $hvJsonPath) { Remove-Item -LiteralPath $hvJsonPath -Force -ErrorAction SilentlyContinue }

    $owner = "db-049-$ParentPid"
    $artifactSpec = "C:\AsToldLab\DeepBase\Tests\UnitTestResults.xml|$xmlPath"
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $outLines = & $HvRunner -Profile $Profile -Owner $owner -Run $Fixture -WaitSec $WaitSec -LogFile $hvJsonPath -ArtifactOut $artifactSpec *>&1
    $cmdExit = $LASTEXITCODE
    $sw.Stop()

    $logText = ($outLines | ForEach-Object { [string]$_ }) -join "`r`n"
    [System.IO.File]::WriteAllText($logPath, $logText, $utf8NoBom)

    $hvObj = $null
    if (Test-Path -LiteralPath $hvJsonPath) {
        try {
            $hvObj = [System.IO.File]::ReadAllText($hvJsonPath, $utf8NoBom) | ConvertFrom-Json
        } catch {}
    }

    $vm = if ($hvObj -and $hvObj.PSObject.Properties['vm'] -and $hvObj.vm) { [string]$hvObj.vm } else { '' }
    $leaseId = if ($hvObj -and $hvObj.PSObject.Properties['leaseId'] -and $hvObj.leaseId) { [string]$hvObj.leaseId } else { '' }
    $durationS = if ($hvObj -and $hvObj.PSObject.Properties['durationSec'] -and $null -ne $hvObj.durationSec) {
        [math]::Round([double]$hvObj.durationSec, 2)
    } else {
        [math]::Round($sw.Elapsed.TotalSeconds, 2)
    }
    $exitCode = if ($hvObj -and $hvObj.PSObject.Properties['exitCode'] -and $null -ne $hvObj.exitCode) {
        [int]$hvObj.exitCode
    } else {
        [int]$cmdExit
    }
    $timedOut = ($hvObj -and $hvObj.PSObject.Properties['timedOut'] -and $hvObj.timedOut -eq $true) -or ($exitCode -eq 30) -or ($durationS -ge $WaitSec)
    $snapRestored = if ($hvObj -and $hvObj.PSObject.Properties['snapshotRestored']) { $hvObj.snapshotRestored } else { $null }
    $exeMatched = if ($hvObj -and $hvObj.PSObject.Properties['exeMatchesHost']) { $hvObj.exeMatchesHost } else { $null }

    $xmlSha = ''
    $xmlValid = $false
    $xmlTotal = $null
    $xmlFailures = $null
    $xmlErrors = $null
    $xmlIgnored = $null
    $failedCases = @()
    if (Test-Path -LiteralPath $xmlPath -PathType Leaf) {
        $xmlSha = (Get-FileHash -LiteralPath $xmlPath -Algorithm SHA256).Hash.ToUpperInvariant()
        $xmlValid = -not (Test-TestRunXmlTruncated -Path $xmlPath -MinimumCaseCount 0)
        if ($xmlValid) {
            try {
                [xml]$xdoc = Read-TestRunFileText -Path $xmlPath
                $root = $xdoc.'test-results'
                $xmlTotal = [int]$root.GetAttribute('total')
                $xmlFailures = [int]$root.GetAttribute('failures')
                $xmlErrors = [int]$root.GetAttribute('errors')
                $xmlIgnored = [int]$root.GetAttribute('ignored')
                $failedCases = @(Get-TestRunFailedCaseNames -Path $xmlPath)
            } catch {
                $xmlValid = $false
            }
        }
    }

    $reachedSummary = $logText -match 'Final Summary|Tests\s+Found'
    $testsFound = $null; $passed = $null; $failed = $null; $errored = $null; $ignored = $null; $leaked = $null
    $mFound = [regex]::Match($logText, 'Tests\s+Found\s*:\s*(\d+)')
    $mIgn   = [regex]::Match($logText, 'Tests\s+Ignored\s*:\s*(\d+)')
    $mPass  = [regex]::Match($logText, 'Tests\s+Passed\s*:\s*(\d+)')
    $mLeak  = [regex]::Match($logText, 'Tests\s+Leaked\s*:\s*(\d+)')
    $mFail  = [regex]::Match($logText, 'Tests\s+Failed\s*:\s*(\d+)')
    $mErr   = [regex]::Match($logText, 'Tests\s+Errored\s*:\s*(\d+)')

    if ($mFound.Success) { $testsFound = [int]$mFound.Groups[1].Value }
    if ($mIgn.Success)   { $ignored    = [int]$mIgn.Groups[1].Value }
    if ($mPass.Success)  { $passed     = [int]$mPass.Groups[1].Value }
    if ($mLeak.Success)  { $leaked     = [int]$mLeak.Groups[1].Value }
    if ($mFail.Success)  { $failed     = [int]$mFail.Groups[1].Value }
    if ($mErr.Success)   { $errored    = [int]$mErr.Groups[1].Value }

    if ($xmlValid) {
        if ($null -eq $ignored) { $ignored = $xmlIgnored }
        if ($null -eq $failed)  { $failed  = $xmlFailures }
        if ($null -eq $errored) { $errored = $xmlErrors }
        if ($null -eq $passed)  { $passed  = [Math]::Max(0, $xmlTotal - $xmlIgnored - $xmlFailures - $xmlErrors) }
        if ($null -eq $testsFound) { $testsFound = $xmlTotal }
    }

    $testsCount = if ($xmlValid) { $xmlTotal } else { $testsFound }

    $crashed = ($exitCode -eq -1073741819) -or ($logText -match '-1073741819|0xC0000005')
    $redSum = 0
    if ($null -ne $failed) { $redSum += $failed }
    if ($null -ne $errored) { $redSum += $errored }

    $status = if ($crashed) {
        'CRASHED'
    } elseif ($timedOut -or (-not $reachedSummary) -or (-not $xmlValid) -or ($null -eq $testsCount) -or ($snapRestored -ne $true) -or ($exeMatched -ne $true)) {
        'NOT-COMPLETED'
    } elseif (($redSum -gt 0) -or ($exitCode -ne 0)) {
        'RED'
    } else {
        'COMPLETED'
    }

    $rec = [ordered]@{
        fixture          = $Fixture
        seq              = $Seq
        profile          = $Profile
        vm               = $vm
        leaseId          = $leaseId
        duration_s       = $durationS
        exit_code        = $exitCode
        tests            = $testsCount
        passed           = $passed
        failed           = $failed
        errored          = $errored
        ignored          = $ignored
        leaked           = $leaked
        xml_sha256       = $xmlSha
        snapshotRestored = $snapRestored
        exeMatchesHost   = $exeMatched
        status           = $status
        failed_cases     = $failedCases
        log              = $logPath
        xml              = $xmlPath
    }
    [System.IO.File]::WriteAllText($resPath, ($rec | ConvertTo-Json -Depth 6), $utf8NoBom)
    if (Test-Path -LiteralPath $hvJsonPath) { Remove-Item -LiteralPath $hvJsonPath -Force -ErrorAction SilentlyContinue }
    return [pscustomobject]$rec
}

try {
    $pool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, $MaxParallel)
    $pool.Open()
    $handles = [System.Collections.Generic.List[object]]::new()

    try {
        for ($i = 0; $i -lt $allFixtures.Count; $i++) {
            $seq = $i + 1
            $fx = $allFixtures[$i]
            $ps = [System.Management.Automation.PowerShell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript($workerScript).
                AddArgument($seq).
                AddArgument($fx).
                AddArgument($OutBaseDir).
                AddArgument($Profile).
                AddArgument($WaitSec).
                AddArgument($HvRunner).
                AddArgument($EmissionModule).
                AddArgument($PID).
                AddArgument([bool]$Resume)
            $async = $ps.BeginInvoke()
            $handles.Add([pscustomobject]@{ Seq = $seq; Fixture = $fx; Ps = $ps; Async = $async })
        }

        $completedCount = 0
        foreach ($h in $handles) {
            try {
                $out = $h.Ps.EndInvoke($h.Async)
                $rec = if ($out -and $out.Count -gt 0) { $out[$out.Count - 1] } else { $null }
                if ($null -eq $rec) {
                    $rec = [pscustomobject]@{
                        fixture = $h.Fixture; seq = $h.Seq; profile = $Profile; vm = ''; leaseId = ''
                        duration_s = 0.0; exit_code = 99; tests = $null; passed = $null; failed = $null
                        errored = $null; ignored = $null; leaked = $null; xml_sha256 = ''; status = 'NOT-COMPLETED'
                        failed_cases = @(); log = ''; xml = ''
                    }
                }
            } catch {
                $rec = [pscustomobject]@{
                    fixture = $h.Fixture; seq = $h.Seq; profile = $Profile; vm = ''; leaseId = ''
                    duration_s = 0.0; exit_code = 99; tests = $null; passed = $null; failed = $null
                    errored = $null; ignored = $null; leaked = $null; xml_sha256 = ''; status = 'NOT-COMPLETED'
                    failed_cases = @(); error = $_.Exception.Message; log = ''; xml = ''
                }
            } finally {
                $h.Ps.Dispose()
            }
            $resultsBySeq[$h.Seq] = $rec
            $completedCount++
            $tStr = if ($null -ne $rec.tests) { "$($rec.tests)" } else { '?' }
            $fStr = if ($null -ne $rec.failed) { "$($rec.failed)" } else { '?' }
            Write-Host ("[{0}/{1}] [{2}] {3} vm={4} dur={5}s tests={6} failed={7}" -f `
                $completedCount, $allFixtures.Count, $rec.status, $rec.fixture, $rec.vm, $rec.duration_s, $tStr, $fStr)
        }
    } finally {
        $pool.Close()
        $pool.Dispose()
    }

    $startSw.Stop()
    $endUtc = [datetime]::UtcNow
    $orderedResults = @($resultsBySeq.Keys | Sort-Object | ForEach-Object { $resultsBySeq[$_] })

    $sumTests   = 0
    $sumPassed  = 0
    $sumFailed  = 0
    $sumErrored = 0
    $sumIgnored = 0
    $sumLeaked  = 0
    $durSum     = 0.0
    $vmDist     = @{}
    $notCompleted = [System.Collections.Generic.List[object]]::new()
    $crashedList  = [System.Collections.Generic.List[object]]::new()
    $redList      = [System.Collections.Generic.List[object]]::new()
    $xmlManifest  = [System.Collections.Generic.List[object]]::new()

    foreach ($r in $orderedResults) {
        if ($null -ne $r.tests)   { $sumTests   += [int]$r.tests }
        if ($null -ne $r.passed)  { $sumPassed  += [int]$r.passed }
        if ($null -ne $r.failed)  { $sumFailed  += [int]$r.failed }
        if ($null -ne $r.errored) { $sumErrored += [int]$r.errored }
        if ($null -ne $r.ignored) { $sumIgnored += [int]$r.ignored }
        if ($null -ne $r.leaked)  { $sumLeaked  += [int]$r.leaked }
        $durSum += [double]$r.duration_s
        $vmKey = if ($r.vm) { [string]$r.vm } else { 'UNKNOWN' }
        if (-not $vmDist.ContainsKey($vmKey)) { $vmDist[$vmKey] = 0 }
        $vmDist[$vmKey]++

        if ($r.status -eq 'NOT-COMPLETED') { $notCompleted.Add($r) }
        elseif ($r.status -eq 'CRASHED') { $crashedList.Add($r) }
        elseif ($r.status -eq 'RED') { $redList.Add($r) }

        $xmlManifest.Add([ordered]@{
            seq        = $r.seq
            fixture    = $r.fixture
            vm         = $r.vm
            leaseId    = $r.leaseId
            duration_s = $r.duration_s
            status     = $r.status
            tests      = $r.tests
            passed     = $r.passed
            failed     = $r.failed
            errored    = $r.errored
            ignored    = $r.ignored
            leaked     = $r.leaked
            xml_sha256 = $r.xml_sha256
        })
    }

    $avgDur = if ($orderedResults.Count -gt 0) { [math]::Round($durSum / $orderedResults.Count, 2) } else { 0.0 }
    $wallS = [math]::Round($startSw.Elapsed.TotalSeconds, 2)
    $verdict = if ($notCompleted.Count -gt 0 -or $crashedList.Count -gt 0) {
        'PARTIAL-NOT-COMPLETED'
    } elseif ($sumFailed -gt 0 -or $sumErrored -gt 0 -or $redList.Count -gt 0) {
        'PRODUCT-FAILURE'
    } else {
        'product-pass'
    }

    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    $summaryPath = Join-Path $OutBaseDir 'segments-summary.json'
    $mergedPath  = Join-Path $OutBaseDir "$Mode-merged.json"

    $summaryObj = [ordered]@{
        run_id              = $RunId
        mode                = $Mode
        profile             = $Profile
        branch              = $gitBranch
        head                = $gitHead
        exe                 = 'Tests/DeepBaseTests.exe'
        exe_bytes           = $exeItem.Length
        exe_last_write      = $exeLastWrite
        exe_sha256          = $exeSha256
        fixture_source      = $FixtureSource
        max_parallel        = $MaxParallel
        wait_sec            = $WaitSec
        start_utc           = $startUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
        end_utc             = $endUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
        wall_s              = $wallS
        avg_fixture_dur_s   = $avgDur
        vm_distribution     = $vmDist
        fixtures            = $orderedResults.Count
        completed_clean     = @($orderedResults | Where-Object { $_.status -eq 'COMPLETED' }).Count
        red_fixtures        = $redList.Count
        crashed_fixtures    = $crashedList.Count
        not_completed       = $notCompleted.Count
        tests               = $sumTests
        passed              = $sumPassed
        failed              = $sumFailed
        errored             = $sumErrored
        ignored             = $sumIgnored
        leaked              = $sumLeaked
        verdict             = $verdict
        not_completed_items = @($notCompleted | ForEach-Object { $_.fixture })
        crashed_items       = @($crashedList | ForEach-Object { $_.fixture })
        red_items           = @($redList | ForEach-Object { [ordered]@{ fixture = $_.fixture; failed = $_.failed; errored = $_.errored; failed_cases = $_.failed_cases; xml_sha256 = $_.xml_sha256 } })
    }
    [System.IO.File]::WriteAllText($summaryPath, ($summaryObj | ConvertTo-Json -Depth 8), $utf8NoBom)

    $mergedObj = [ordered]@{
        run_id          = $RunId
        mode            = $Mode
        profile         = $Profile
        branch          = $gitBranch
        head            = $gitHead
        exe_sha256      = $exeSha256
        exe_last_write  = $exeLastWrite
        wall_s          = $wallS
        avg_fixture_dur_s = $avgDur
        vm_distribution = $vmDist
        fixtures        = $orderedResults.Count
        tests           = $sumTests
        passed          = $sumPassed
        failed          = $sumFailed
        errored         = $sumErrored
        ignored         = $sumIgnored
        leaked          = $sumLeaked
        not_completed   = $notCompleted.Count
        crashed         = $crashedList.Count
        red             = $redList.Count
        verdict         = $verdict
        items           = $xmlManifest
    }
    [System.IO.File]::WriteAllText($mergedPath, ($mergedObj | ConvertTo-Json -Depth 6), $utf8NoBom)

    if (-not $NoManifest) {
        $manifestPath = Join-Path $RepoRoot 'TestResults\_runs\manifest.jsonl'
        $relMerged = "TestResults/sharded-049/$Mode/$Mode-merged.json"
        $entry = @{
            run_id      = $RunId
            start_utc   = $startUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
            end_utc     = $endUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
            script      = 'Scripts/run_tests_hvrun_sharded.ps1'
            mode        = 'Unit'
            ci          = ($Mode -eq 'CI')
            platform    = 'Win64'
            branch      = $gitBranch
            head        = $gitHead
            dcu_clean   = $false
            tests       = $sumTests
            passed      = $sumPassed
            failed      = $sumFailed
            errors      = $sumErrored
            failures    = $sumFailed
            ignored     = $sumIgnored
            skipped     = 0
            runner_exit = if ($verdict -eq 'product-pass') { 0 } else { 1 }
            xml         = $relMerged
            verdict     = $verdict
            log_stub    = "Unit-sharded-$Mode"
            leaked      = $sumLeaked
            elapsed_s   = [int][math]::Round($wallS)
        }
        $line = ConvertTo-TestRunManifestLine -Entry $entry
        Add-TestRunManifestLine -Path $manifestPath -Line $line
        Write-Host ("MANIFEST appended: {0} -> {1}" -f $RunId, $manifestPath) -ForegroundColor Green
    }

    Write-Host ("=== SUMMARY ({0}): fixtures={1} tests={2} passed={3} failed={4} errored={5} ignored={6} leaked={7} not_completed={8} crashed={9} verdict={10} wall={11}s avg={12}s ===" -f `
        $Mode, $orderedResults.Count, $sumTests, $sumPassed, $sumFailed, $sumErrored, $sumIgnored, $sumLeaked, $notCompleted.Count, $crashedList.Count, $verdict, $wallS, $avgDur)
    if ($verdict -ne 'product-pass') {
        exit 1
    }
    exit 0
} finally {
    Remove-TestRunLock -LockPath $lockInfo.LockPath -RunId $RunId
}

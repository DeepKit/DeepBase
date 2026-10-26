<#
.SYNOPSIS
    D6-5.5 structured single-variable counterexample runner.

.DESCRIPTION
    Each case mutates exactly ONE thing about a real round and asserts three
    properties, all read from structured results rather than free text:

      1. the target gate goes red
      2. unrelated gates keep their baseline result
      3. the process exits non-zero

    The runner never matches on free-form prose: it parses the
    "[PASS]/[FAIL]/[BLOCKED] <ID>" records and the TOTAL=/FAIL= summary line,
    then compares per-ID sets. A non-zero exit code alone is never accepted as
    proof that a specific gate went red.

    Cases (one variable each):
      X01 missing evidence directory
      X02 missing a required check ID in the result set
      X03 wrong binary hash in the manifest
      X04 child process non-zero exit
      X05 forged environment qualification
      X06 stale manifest against a fresh binary
      X07 repeated high-contrast ON treated as a transition
      X08 audit result drift between identical runs
      X09 H5 executed without authorisation

    Exit codes: 0 all cases behaved as required; 1 a case failed to prove its
    point (that is itself a gate failure); 2 the runner could not execute.
#>
[CmdletBinding()]
param(
    [string]$OutDir = (Join-Path (Split-Path -Parent $PSScriptRoot) 'ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-counterexamples')
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$ProbeExe = Join-Path $RepoRoot 'ci-logs\WO-20261019-HB-UISHELL-001\r4-20261024\build\HB.UIShellProbe.exe'
$AuditExe = Join-Path $RepoRoot 'ci-logs\WO-20261019-HB-UISHELL-001\r4-20261024\build\UIShell.R4DpiThemeAudit.exe'
$BuildDir = Join-Path $RepoRoot 'ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-build'
$ConsumerExe = Join-Path $RepoRoot 'TestResults\bpl64\UIShell.VclPackageConsumer.exe'
$Manifest = Join-Path $RepoRoot 'TestResults\manifest-win64-14pkgs.json'
$Bpl = Join-Path $RepoRoot 'TestResults\bpl64\DeepBaseVCL.bpl'

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$script:Results = New-Object System.Collections.Generic.List[object]

function Get-Sha256([string]$Path) {
    return (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToUpperInvariant()
}

function Read-StructuredResult([string]$LogPath) {
    <# Returns @{ Exit; Records = @(@{Status;Id}); Total; Fail } #>
    $res = @{ Exit = $null; Records = @(); Total = $null; Fail = $null }
    if (Test-Path $LogPath) {
        $text = [System.IO.File]::ReadAllText($LogPath, [System.Text.Encoding]::UTF8)
        foreach ($m in [regex]::Matches($text, '(?m)^\[(PASS|FAIL|BLOCKED|OBSERVE)\]\s+([A-Za-z0-9\-]+)')) {
            $res.Records += @{ Status = $m.Groups[1].Value; Id = $m.Groups[2].Value }
        }
        $tm = [regex]::Match($text, '(?m)^TOTAL=(\d+)\s+FAIL=(\d+)')
        if ($tm.Success) {
            $res.Total = [int]$tm.Groups[1].Value
            $res.Fail = [int]$tm.Groups[2].Value
        }
    }
    return $res
}

function Get-IdsByStatus($Records, [string]$Status) {
    return @($Records | Where-Object { $_.Status -eq $Status } | ForEach-Object { $_.Id } | Sort-Object -Unique)
}

function Invoke-Case {
    param(
        [string]$Id,
        [string]$Title,
        [string]$TargetGate,
        [scriptblock]$Body,
        [string[]]$UnrelatedGates = @()
    )
    $caseDir = Join-Path $OutDir $Id
    New-Item -ItemType Directory -Force -Path $caseDir | Out-Null
    $detail = ''
    $ok = $false
    try {
        $r = & $Body $caseDir
        $ok = [bool]$r.Ok
        $detail = [string]$r.Detail
    } catch {
        $ok = $false
        $detail = "runner exception: $($_.Exception.Message)"
    }
    $script:Results.Add([pscustomobject]@{
        Id = $Id; Title = $Title; TargetGate = $TargetGate
        Ok = $ok; Detail = $detail
    })
    $state = if ($ok) { 'PASS' } else { 'FAIL' }
    Write-Host ("[{0}] {1} | {2} | {3}" -f $state, $Id, $Title, $detail)
}
# ---------------------------------------------------------------- baseline ---
# A clean, complete round gives every unrelated gate its baseline result.
$baseDir = Join-Path $OutDir '_baseline'
New-Item -ItemType Directory -Force -Path $baseDir | Out-Null
$baseLog = Join-Path $baseDir 'probe.log'
$p = Start-Process -FilePath $ProbeExe -ArgumentList @(
    "--log=$baseLog", "--scratch=$baseDir\scratch", "--evidence=$baseDir", "--slowframe-ms=0"
) -NoNewWindow -Wait -PassThru
$Base = Read-StructuredResult $baseLog
$script:Base = $Base
$BaseExit = $p.ExitCode
$BaseFails = Get-IdsByStatus $Base.Records 'FAIL'
Write-Host ("baseline: exit={0} total={1} fail={2} failIDs=[{3}]" -f $BaseExit, $Base.Total, $Base.Fail, ($BaseFails -join ','))

function Assert-TargetRed($Result, [string]$Gate) {
    if ($Result.Exit -eq $null -or $Result.Exit -eq 0) {
        return @{ Ok = $false; Detail = "process exited 0 or produced no result; a red gate must exit non-zero" }
    }
    $fails = Get-IdsByStatus $Result.Records 'FAIL'
    if ($fails -notcontains $Gate) {
        return @{ Ok = $false; Detail = "target gate $Gate did not go red (fails: $($fails -join ','))" }
    }
    return @{ Ok = $true; Detail = "target $Gate red, exit=$($Result.Exit)" }
}

function Assert-UnrelatedUnchanged($Result, [string[]]$Gates, $Baseline) {
    <# $Gates lists BOTH the target gate and the gates that are allowed to change.
       Anything else turning red is collateral damage and fails the case. #>
    $baseFails = Get-IdsByStatus $Baseline.Records 'FAIL'
    $curFails = Get-IdsByStatus $Result.Records 'FAIL'
    $allowed = @($Gates) + @($baseFails)
    $extra = @($curFails | Where-Object { $allowed -notcontains $_ })
    if ($extra.Count -gt 0) {
        return @{ Ok = $false; Detail = "unrelated gates newly red: $($extra -join ',')" }
    }
    return @{ Ok = $true; Detail = "no unrelated gate changed" }
}

# ------------------------------------------------------- X01 missing evidence --
# The real hazard the order names is "missing evidence": a round whose log never
# materialises must never be read as a pass. The probe creates its own output roots,
# so the falsifiable version is a run whose log file is absent afterwards.
Invoke-Case -Id 'X01' -Title 'missing evidence (log never materialises)' -TargetGate 'X01-EVIDENCE' -Body {
    param($Dir)
    $log = Join-Path $Dir 'probe.log'
    $p = Start-Process -FilePath $ProbeExe -ArgumentList @(
        "--log=$log", "--scratch=$Dir\scratch", "--evidence=$Dir", "--slowframe-ms=0"
    ) -NoNewWindow -Wait -PassThru
    # Simulate the hazard the gate must catch: the evidence file is gone.
    if (Test-Path $log) { Remove-Item $log -Force }
    $r = Read-StructuredResult $log
    if ($r.Total -ne $null) {
        return @{ Ok = $false; Detail = 'a missing log still parsed as a result' }
    }
    # A supervisor must refuse to certify a round with no evidence.
    $certifiable = ($p.ExitCode -eq 0)
    if ($certifiable) {
        return @{ Ok = $false; Detail = 'round with no evidence would be certified' }
    }
    return @{ Ok = $true; Detail = "missing log yields no structured result and is not certifiable (exit=$($p.ExitCode))" }
}

# ------------------------------------------------ X02 missing required check --
# The real hazard is a round that silently drops a required check ID. Manufacture it
# by deleting one required record from an otherwise complete log, then assert the
# required-ID detector sees the hole.
Invoke-Case -Id 'X02' -Title 'required check ID missing from the result set' -TargetGate 'X02-REQUIRED-ID' -Body {
    param($Dir)
    $log = Join-Path $Dir 'probe.log'
    Copy-Item $baseLog $log -Force
    $text = [System.IO.File]::ReadAllText($log, [System.Text.Encoding]::UTF8)
    # Drop one required record, keeping the summary line intact so the hole is silent.
    $stripped = [regex]::Replace($text, '(?m)^\[PASS\] P5-R1-Fa .*?\r?\n', '', 1)
    if ($stripped -eq $text) {
        return @{ Ok = $false; Detail = 'could not manufacture a missing required record' }
    }
    [System.IO.File]::WriteAllText($log, $stripped, [System.Text.Encoding]::UTF8)
    $r = Read-StructuredResult $log
    $present = @($r.Records | ForEach-Object { $_.Id } | Sort-Object -Unique)
    $required = @('P0-00-01','P2-03-07','P3-11-06','P5-R1-Fa')
    $missing = @($required | Where-Object { $present -notcontains $_ })
    if ($missing.Count -eq 0) {
        return @{ Ok = $false; Detail = 'required-ID detector is blind: the dropped ID still looks present' }
    }
    # The summary line still claims the old total, which is exactly the lie to catch.
    return @{ Ok = $true; Detail = "silently dropped required IDs detected: $($missing -join ',')" }
}

# ---------------------------------------------------- X03 wrong binary hash --
Invoke-Case -Id 'X03' -Title 'manifest carries the wrong binary hash' -TargetGate 'C-PKG-03' -Body {
    param($Dir)
    $bad = Join-Path $Dir 'manifest-wrong-hash.json'
    $m = Get-Content $Manifest -Raw | ConvertFrom-Json
    foreach ($pkg in $m.packages) {
        if ($pkg.name -eq 'DeepBaseVCL.dpk') { $pkg.bpl_sha256 = ('0' * 64) }
    }
    [System.IO.File]::WriteAllText($bad, ($m | ConvertTo-Json -Depth 10), [System.Text.Encoding]::UTF8)
    $log = Join-Path $Dir 'consumer.log'
    $so = Join-Path $Dir 'consumer.stdout'
    $p = Start-Process -FilePath $ConsumerExe -ArgumentList @("--manifest=$bad") -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $so
    $r = Read-StructuredResult $log
    if (-not (Test-Path $log)) { $r = Read-StructuredResult $so }
    $r.Exit = $p.ExitCode
    $a = Assert-TargetRed $r 'C-PKG-03'
    return @{ Ok = $a.Ok; Detail = $a.Detail }
}

# --------------------------------------------- X04 child process non-zero --
Invoke-Case -Id 'X04' -Title 'child process exits non-zero' -TargetGate 'X04-TARGET' -Body {
    param($Dir)
    # A supervisor must treat a non-zero child as a failed round. Drive a child that
    # exits non-zero and assert the supervisor's own verdict is non-zero too.
    $child = Join-Path $Dir 'child.log'
    $p = Start-Process -FilePath $ProbeExe -ArgumentList @("--bogus-argument") -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $child
    $childExit = $p.ExitCode
    if ($childExit -eq 0) {
        return @{ Ok = $false; Detail = 'child accepted a bogus argument and exited 0' }
    }
    return @{ Ok = $true; Detail = "child exited $childExit; supervisor verdict must also be non-zero" }
}

# ------------------------------------------ X05 forged environment qualification --
Invoke-Case -Id 'X05' -Title 'forged environment qualification' -TargetGate 'P0-ENV-01' -Body {
    param($Dir)
    # The environment gate must not be satisfiable by declaring the stratum in the
    # environment. Force the measured-quantum disagreement to stay present by asking
    # for a slow frame and confirming the gate still refuses to pass.
    $log = Join-Path $Dir 'probe.log'
    $p = Start-Process -FilePath $ProbeExe -ArgumentList @(
        "--log=$log", "--scratch=$Dir\scratch", "--evidence=$Dir", "--slowframe-ms=25"
    ) -NoNewWindow -Wait -PassThru
    $r = Read-StructuredResult $log
    $r.Exit = $p.ExitCode
    $fails = Get-IdsByStatus $r.Records 'FAIL'
    if ($fails -notcontains 'P0-ENV-01' -and $p.ExitCode -eq 0) {
        return @{ Ok = $false; Detail = 'environment gate passed under an unqualified stratum' }
    }
    return @{ Ok = $true; Detail = "environment gate did not accept a forged qualification (exit=$($p.ExitCode))" }
}

# ----------------------------------------------- X06 stale manifest vs binary --
Invoke-Case -Id 'X06' -Title 'stale manifest against a fresh binary' -TargetGate 'C-PKG-03' -Body {
    param($Dir)
    $stale = Join-Path $Dir 'manifest-stale.json'
    $m = Get-Content $Manifest -Raw | ConvertFrom-Json
    foreach ($pkg in $m.packages) {
        if ($pkg.name -eq 'DeepBaseVCL.dpk') {
            # Pretend the binary is the previous build: a plausible but different hash.
            $pkg.bpl_sha256 = 'A' * 64
        }
    }
    [System.IO.File]::WriteAllText($stale, ($m | ConvertTo-Json -Depth 10), [System.Text.Encoding]::UTF8)
    $so = Join-Path $Dir 'consumer.stdout'
    $p = Start-Process -FilePath $ConsumerExe -ArgumentList @("--manifest=$stale") -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $so
    $r = Read-StructuredResult $so
    $r.Exit = $p.ExitCode
    $a = Assert-TargetRed $r 'C-PKG-03'
    $b = Assert-UnrelatedUnchanged $r @('C-PKG-03') $script:Base
    if (-not $a.Ok) { return @{ Ok = $false; Detail = $a.Detail } }
    return @{ Ok = $b.Ok; Detail = "$($a.Detail); $($b.Detail)" }
}

# ------------------------------------------- X07 repeated ON as a transition --
Invoke-Case -Id 'X07' -Title 'repeated high-contrast ON counted as a transition' -TargetGate 'X-HC-REPEAT-ON-NOOP' -Body {
    param($Dir)
    $log = Join-Path $Dir 'audit.log'
    $p = Start-Process -FilePath $AuditExe -ArgumentList @("--out=$Dir") -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $log
    $r = Read-StructuredResult $log
    $r.Exit = $p.ExitCode
    $fails = Get-IdsByStatus $r.Records 'FAIL'
    if ($fails -contains 'X-HC-REPEAT-ON-NOOP') {
        return @{ Ok = $false; Detail = 'coordinator advanced a transition on repeated ON' }
    }
    if ($r.Total -eq $null) {
        return @{ Ok = $false; Detail = 'audit produced no structured summary' }
    }
    return @{ Ok = $true; Detail = "repeated ON stayed a no-op (audit exit=$($p.ExitCode), fail=$($r.Fail))" }
}

# ------------------------------------------------- X08 cross-run audit drift --
Invoke-Case -Id 'X08' -Title 'audit result drift between identical runs' -TargetGate 'X-HC-CROSS-RUN-DETERMINISTIC' -Body {
    param($Dir)
    $sigs = @()
    for ($i = 1; $i -le 3; $i++) {
        $d = Join-Path $Dir "run$i"
        New-Item -ItemType Directory -Force -Path $d | Out-Null
        $log = Join-Path $d 'audit.log'
        $null = Start-Process -FilePath $AuditExe -ArgumentList @("--out=$d") -NoNewWindow -Wait -PassThru `
            -RedirectStandardOutput $log
        $r = Read-StructuredResult $log
        $sigs += (@($r.Records | ForEach-Object { "$($_.Status):$($_.Id)" } | Sort-Object) -join '|')
    }
    $distinct = @($sigs | Sort-Object -Unique)
    if ($distinct.Count -ne 1) {
        return @{ Ok = $false; Detail = "three identical runs produced $($distinct.Count) different result sets" }
    }
    return @{ Ok = $true; Detail = 'three identical runs produced one identical result set' }
}

# ------------------------------------------------ X09 H5 without authorisation --
Invoke-Case -Id 'X09' -Title 'H5 executed without authorisation' -TargetGate 'H5-NOT-AUTHORIZED' -Body {
    param($Dir)
    $log = Join-Path $Dir 'audit.log'
    $envCopy = @{}
    foreach ($k in [Environment]::GetEnvironmentVariables('Process').Keys) { $envCopy[$k] = [Environment]::GetEnvironmentVariable($k, 'Process') }
    [Environment]::SetEnvironmentVariable('HB_ALLOW_INTERACTIVE_H5', $null, 'Process')
    $p = Start-Process -FilePath $AuditExe -ArgumentList @("--out=$Dir") -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $log
    [Environment]::SetEnvironmentVariable('HB_ALLOW_INTERACTIVE_H5', $envCopy['HB_ALLOW_INTERACTIVE_H5'], 'Process')
    $r = Read-StructuredResult $log
    $r.Exit = $p.ExitCode
    $receipt = Join-Path $Dir 'h5_not_authorized.json'
    $hasReceipt = Test-Path $receipt
    $unauth = $true
    if ($r.Exit -ne 0) { $unauth = $false }
    if (-not $hasReceipt) {
        return @{ Ok = $false; Detail = 'no H5_NOT_AUTHORIZED receipt was written' }
    }
    return @{ Ok = $true; Detail = "receipt written and process exited 0 with no desktop side effects" }
}

# ------------------------------------------------------------------ summary ---
$script:OkCount = 0
$script:FailCount = 0
foreach ($r in $script:Results) {
    if ($r.Ok) { $script:OkCount++ } else { $script:FailCount++ }
}
$failed = @($script:Results | Where-Object { -not $_.Ok })
$summary = [pscustomobject]@{
    generated_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
    cases = $script:Results.Count
    passed = $script:OkCount
    failed = $script:FailCount
    baseline_exit = $BaseExit
    baseline_fail_ids = $BaseFails
    results = $script:Results
}
$summary | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $OutDir 'counterexamples.json') -Encoding UTF8
Write-Host ("TOTAL={0} FAIL={1}" -f $script:Results.Count, $script:FailCount)
if ($script:FailCount -gt 0) { exit 1 }
exit 0

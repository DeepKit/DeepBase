#requires -Version 5.1
<#
.SYNOPSIS
    DeepBase L1-WP8 HyperVTester gate dispatcher (never runs admin SCM installs on host).
    Usage:
      .\run_fs_index_hyperv_gate.ps1 -RegisterGate
      .\run_fs_index_hyperv_gate.ps1 -Owner deepbase-l1-wp8
#>
[CmdletBinding()]
param(
    [string]$Owner = 'deepbase-l1-wp8',
    [switch]$RegisterGate
)
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ProfileId = 'deepbase.fsindex.gate.v1'
$GuestDir = 'C:\AsToldLab\FsIndexGate'
$RegisterScript = 'D:\_Progs\00Common\HyperVTester\core\scripts\register-profile.ps1'
$HvRun = 'D:\_Progs\02Business\docs\bin\hvrun.cmd'

$SvcExe = Join-Path $RepoRoot 'BuildOutput\index-service\DeepIndexSvc.exe'
$TestExe = Join-Path $RepoRoot 'BuildOutput\l1-wp8\bin\DeepBaseFsIndexTests.exe'
$BenchExe = Join-Path $RepoRoot 'BuildOutput\l1-wp8\bin\DeepBaseFsIndexBench.exe'
$GateExe = Join-Path $RepoRoot 'BuildOutput\l1-wp8\bin\DeepBaseFsIndexVmGate.exe'
$ContractSrc = Join-Path $RepoRoot 'Core\DeepBase.FS.IndexContract.pas'

if ($RegisterGate) {
    foreach ($f in @($SvcExe, $TestExe, $GateExe, $ContractSrc)) {
        if (-not (Test-Path -LiteralPath $f)) {
            throw "Required gate artifact missing: $f"
        }
    }
    $arts = @(
        "$SvcExe|$GuestDir\DeepIndexSvc.exe",
        "$TestExe|$GuestDir\DeepBaseFsIndexTests.exe",
        "$GateExe|$GuestDir\DeepBaseFsIndexVmGate.exe",
        "$ContractSrc|$GuestDir\Core\DeepBase.FS.IndexContract.pas"
    )
    if (Test-Path -LiteralPath $BenchExe) {
        $arts += "$BenchExe|$GuestDir\DeepBaseFsIndexBench.exe"
    }
    & $RegisterScript `
        -ProfileId $ProfileId `
        -DisplayName 'DeepBase L1-WP8 FS Index Service & SCM/ACL Gate' `
        -Owner 'deepbase-fsindex' `
        -Artifact $arts `
        -WorkDir $GuestDir `
        -Command 'DeepBaseFsIndexVmGate.exe' `
        -ArgsList @() `
        -TimeoutSec 300 `
        -SuccessExitCode 0 `
        -StdoutContains @('L1-WP8 HyperV Gate: PASS') `
        -StdoutNotContains @('L1-WP8 HyperV Gate: FAIL') `
        -CollectArtifact @("$GuestDir\fsindex-gate-out.txt", "$GuestDir\vm-tests.xml") `
        -OnFailureCollect @("$GuestDir\fsindex-gate-out.txt", "$GuestDir\vm-tests.xml") `
        -Notes 'WO-DEEPBASE-L1-WP8 V3.1 isolated SCM install/upgrade/uninstall, live LocalSystem two-phase handshake, protected ACLs, and real NTFS hardlink/OpenFileById/junction gate.'
    exit $LASTEXITCODE
}

if (-not (Test-Path -LiteralPath $HvRun)) {
    throw "hvrun not found: $HvRun"
}
& $HvRun -Profile $ProfileId -Owner $Owner
exit $LASTEXITCODE

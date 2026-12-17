#requires -Version 5.1
<#
.SYNOPSIS
    WO-20261216-DA-003 任务3：DA 底座 HyperV 真窗门禁入口（唯一默认入口）。
.DESCRIPTION
    默认走 HyperVTester 四机并行测试池（VM）。禁止在宿主机桌面直接运行 GUI。
    仅人类调试显式传 -LocalUnsafe 才允许本机运行。

    -RegisterGate  : 用 register-profile.ps1 登记门禁 profile（Gate 0 前置动作）。
    -DiagExe       : 只用于 VM 路由排障（深排障），把诊断 exe 注册到 diag profile 后走池运行。
                     诊断结果不是门禁、不是验收证据。
#>
[CmdletBinding()]
param(
    [string]$StubExe = '',
    [string]$Owner = 'da003-jia',
    [switch]$LocalUnsafe,
    [switch]$RegisterGate,
    [string]$DiagExe = ''
)
$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$b = Join-Path $repo '.tmp\da003'
$gateExe = Join-Path $b 'Da003.HyperVGateTests.exe'
$stubDefault = Join-Path $b 'stub\DeepUiTargetStub.exe'
$sqlite64 = @(
    'D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\sqlite3.dll',
    'D:\_Progs\02Business\DeepBase\Tests\sqlite3.dll'
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $sqlite64) { throw 'Win64 sqlite3.dll not found' }
$gateProfile = 'deepbase.desktopactor.gui.gate.v1'
$diagProfile = 'deepbase.desktopactor.diag.v1'
$register = 'D:\_Progs\00Common\HyperVTester\core\scripts\register-profile.ps1'
$hvrun = 'D:\_Progs\02Business\docs\bin\hvrun.cmd'
$guestDir = 'C:\AsToldLab\Da003'

function Register-PoolProfile {
    param(
        [string]$ProfileId, [string]$DisplayName, [string]$Cmd,
        [string[]]$CmdArgs, [string[]]$Artifacts, [int]$Timeout,
        [string[]]$StdoutContains, [string[]]$StdoutNotContains, [string]$Notes
    )
    # register-profile.ps1 要求 artifact 形式 '<hostSrc>|<guestPath>'.
    $arts = @($Artifacts | ForEach-Object { "$_|$guestDir\$(Split-Path -Leaf $_)" })
    & $register -ProfileId $ProfileId -DisplayName $DisplayName -Owner 'deepbase-desktopactor' `
        -Artifact $arts -WorkDir $guestDir -Command $Cmd -ArgsList $CmdArgs `
        -TimeoutSec $Timeout -SuccessExitCode 0 `
        -StdoutContains $StdoutContains -StdoutNotContains $StdoutNotContains `
        -CollectArtifact @(
            "$guestDir\hgate-out.txt"
        ) `
        -OnFailureCollect @(
            "$guestDir\*.log",
            "$guestDir\hgate-*.txt",
            "$guestDir\stub-state-*.json"
        ) `
        -Notes $Notes
}

if ($RegisterGate) {
    Register-PoolProfile -ProfileId $gateProfile `
        -DisplayName 'DeepBase DesktopActor HyperV Gate (DA-003)' `
        -Cmd 'Da003.HyperVGateTests.exe' `
        -CmdArgs @('--stub', "$guestDir\DeepUiTargetStub.exe") `
        -Artifacts @($gateExe, $stubDefault, $sqlite64) `
        -Timeout 420 `
        -StdoutContains @('DA003 HyperV gate: PASS') `
        -StdoutNotContains @('DA003 HyperV gate: FAIL', '^FATAL ', 'SETUP FAIL:') `
        -Notes 'WO-20261216-DA-003 任务3 H01-H07 真窗门禁；guest 内启动 DeepUiTargetStub 真窗。'
    exit $LASTEXITCODE
}

if ($DiagExe) {
    if (-not (Test-Path -LiteralPath $DiagExe)) { throw "diag exe missing: $DiagExe" }
    Register-PoolProfile -ProfileId $diagProfile `
        -DisplayName 'DeepBase DA-003 diag' `
        -Cmd (Split-Path -Leaf $DiagExe) -CmdArgs @() `
        -Artifacts @($DiagExe, $stubDefault) `
        -Timeout 300 `
        -StdoutContains @('P20END', 'P18END', 'P17END') `
        -StdoutNotContains @() `
        -OnFailureCollect @("$guestDir\intopool-*.log", "$guestDir\diag-probe*.txt") `
        -Notes '诊断路由（非门禁、非验收证据）：VM 窗口 station 可见性排障。'
    & $hvrun -Profile $diagProfile -Owner $Owner -WaitSec 600
    exit $LASTEXITCODE
}

if (-not $StubExe) { $StubExe = $stubDefault }
if (-not (Test-Path -LiteralPath $gateExe)) { throw "gate exe missing: $gateExe" }
if (-not (Test-Path -LiteralPath $StubExe)) { throw "stub exe missing: $StubExe" }

if ($LocalUnsafe) {
    Write-Warning 'LOCAL UNSAFE RUN: 宿主机桌面直接运行 GUI 门禁（仅人类调试）'
    & $gateExe --stub $StubExe
    exit $LASTEXITCODE
}

if (-not (Test-Path -LiteralPath $hvrun)) { throw "hvrun not found: $hvrun" }
& $hvrun -Profile $gateProfile -Owner $Owner
exit $LASTEXITCODE

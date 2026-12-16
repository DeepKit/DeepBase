#requires -Version 5.1
<#
.SYNOPSIS
    WO-20261216-DA-003 任务3：DA 底座 HyperV 真窗门禁入口（唯一默认入口）。
.DESCRIPTION
    默认走 HyperVTester 四机并行测试池（VM），禁止在宿主机桌面直接运行 GUI。
    仅人类调试显式传 -LocalUnsafe 才允许本机运行。
#>
[CmdletBinding()]
param(
    [string]$StubExe = '',
    [string]$Owner = 'da003-jia',
    [switch]$LocalUnsafe,
    [switch]$SkipControlPlane
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$b = Join-Path $repo '.tmp\da003'
$stubDefault = Join-Path $b 'stub\DeepUiTargetStub.exe'
$exe = Join-Path $b 'Da003.HyperVGateTests.exe'
if (-not $StubExe) { $StubExe = $stubDefault }
if (-not (Test-Path -LiteralPath $exe)) { throw "gate exe missing: $exe" }
if (-not (Test-Path -LiteralPath $StubExe)) { throw "stub exe missing: $StubExe" }
if ($LocalUnsafe) {
    Write-Warning 'LOCAL UNSAFE RUN: 宿主机桌面直接运行 GUI 门禁（仅人类调试）'
    & $exe --stub $StubExe
    exit $LASTEXITCODE
}
if ($SkipControlPlane) {
    # 仅用于池外诊断路由：仍由 hvrun 调度，不绕过池
}
$hvrun = 'D:\_Progs\02Business\docs\bin\hvrun.cmd'
if (-not (Test-Path -LiteralPath $hvrun)) { throw "hvrun not found: $hvrun" }
& $hvrun -Profile 'deepbase.desktopactor.gui.gate.v1' -Owner $Owner
exit $LASTEXITCODE

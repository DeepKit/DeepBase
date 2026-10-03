# WO-20261003-MC-甲-HBGATE6 :: 四门执行器
# 每道门单独跑、单独记 EXIT；用法: pwsh -File run-gates.ps1 <输出子目录名>
param([string]$Tag = 'final')
$ErrorActionPreference = 'Continue'
$Tree = 'D:\_ProgData\DeepBase-1003\wt-hbgate6'
$OutDir = Join-Path $Tree "CodeReview\20261003-AUDIT-甲-HBGATE6-证据\gates-$Tag"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Set-Location -LiteralPath $Tree

$gates = @(
  @{ name = 'eol';              cmd = '09_工程脚本/eol-gate/check_eol.js';                        args = @('--root', '.') },
  @{ name = 'encoding';         cmd = '09_工程脚本/encoding-gate/check_pas_encoding.js';            args = @('--root', '.') },
  @{ name = 'mojibake';         cmd = '09_工程脚本/mojibake-gate/check_mojibake.js';                args = @('--root', '.') },
  @{ name = 'evidence-encoding'; cmd = '09_工程脚本/evidence-encoding-gate/check_evidence_encoding.js'; args = @() }
)

$summary = @()
foreach ($g in $gates) {
  $log = Join-Path $OutDir ("{0}.log" -f $g.name)
  $nodeArgs = @($g.cmd) + $g.args
  & node @nodeArgs *>&1 | Tee-Object -FilePath $log | Out-Null
  $rc = $LASTEXITCODE
  $summary += [pscustomobject]@{ gate = $g.name; exit = $rc; log = (Split-Path -Leaf $log) }
  Write-Host ("gate={0} EXIT={1}" -f $g.name, $rc)
}
$summary | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutDir 'summary.json') -Encoding utf8NoBOM
Write-Host 'GATES-DONE'

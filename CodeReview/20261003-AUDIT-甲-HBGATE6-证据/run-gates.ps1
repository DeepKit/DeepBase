# WO-20261003-MC-甲-HBGATE6 :: 四门执行器
# 只记录「门名 + EXIT」。门禁自身的 stdout 是终端 GBK 字节流，落盘成 .log 会被
# evidence-encoding 门判成双重编码证据（这正是它该做的事），故不落盘。
param([string]$Tag = 'final')
$ErrorActionPreference = 'Continue'
$Tree = 'D:\_ProgData\DeepBase-1003\wt-hbgate6'
$OutDir = Join-Path $Tree "CodeReview\20261003-AUDIT-甲-HBGATE6-证据\gates-$Tag"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Set-Location -LiteralPath $Tree

$gates = @(
  @{ name = 'eol';               cmd = '09_工程脚本/eol-gate/check_eol.js';                          args = @('--root', '.') },
  @{ name = 'encoding';          cmd = '09_工程脚本/encoding-gate/check_pas_encoding.js';              args = @('--root', '.') },
  @{ name = 'mojibake';          cmd = '09_工程脚本/mojibake-gate/check_mojibake.js';                  args = @('--root', '.') },
  @{ name = 'evidence-encoding'; cmd = '09_工程脚本/evidence-encoding-gate/check_evidence_encoding.js'; args = @() }
)

$summary = @()
foreach ($g in $gates) {
  & node @($g.cmd) @($g.args) *>&1 | Out-Null
  $summary += [pscustomobject]@{ gate = $g.name; exit = $LASTEXITCODE }
  Write-Host ("gate={0} EXIT={1}" -f $g.name, $LASTEXITCODE)
}
$summary | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutDir 'summary.json') -Encoding utf8NoBOM
$summary | ForEach-Object { "gate={0} EXIT={1}" -f $_.gate, $_.exit } |
  Set-Content -LiteralPath (Join-Path $OutDir 'exit-codes.txt') -Encoding utf8NoBOM
Write-Host 'GATES-DONE'

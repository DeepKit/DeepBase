# WO-20261003-MC-甲-HBGATE6 :: 判据1 —— 同一基线连续 5 次跑形态取证
# CWD 固定为隔离工作树根（run_tests.ps1:689 不传 -WorkingDirectory，exe 继承调用方 CWD）
$ErrorActionPreference = 'Continue'
$Tree    = 'D:\_ProgData\DeepBase-1003\wt-hbgate6'
$Evid    = Join-Path $Tree 'CodeReview\20261003-AUDIT-甲-HBGATE6-证据'
$LogDir  = Join-Path $Evid 'run5'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

Set-Location -LiteralPath $Tree
Write-Host ("CWD pinned = " + (Get-Location).Path)

$skip = $args -contains '-SkipCompile'
for ($i = 1; $i -le 5; $i++) {
  $tag  = 'run{0}' -f $i
  $log  = Join-Path $LogDir ("$tag-raw.txt")
  $cwdf = Join-Path $LogDir ("$tag-cwd.txt")
  Set-Content -LiteralPath $cwdf -Encoding utf8BOM -Value @(
    "cwd=" + (Get-Location).Path,
    "tag=$tag",
    "utc=" + (Get-Date).ToUniversalTime().ToString('o'),
    "head=$(git -C $Tree rev-parse HEAD)",
    "branch=$(git -C $Tree rev-parse --abbrev-ref HEAD)",
    "runner=Scripts\run_tests.ps1 -Type Unit -Run Test.DeepBase.HB.Benchmark -SkipCompile=$skip"
  )

  Write-Host "===== $tag start $(Get-Date -Format o) skipCompile=$skip ====="
  Set-Location -LiteralPath $Tree
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $splat = @{
    Type = 'Unit'
    Run  = 'Test.DeepBase.HB.Benchmark'
  }
  if ($skip) { $splat['SkipCompile'] = $true }
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Tree 'Scripts\run_tests.ps1') @splat 2>&1 |
    Tee-Object -FilePath $log
  $rc = $LASTEXITCODE
  $sw.Stop()
  Add-Content -LiteralPath $log -Encoding utf8BOM -Value "runner_exit=$rc elapsed_sec=$([math]::Round($sw.Elapsed.TotalSeconds,1))"
  Write-Host "===== $tag end exit=$rc elapsed=$([math]::Round($sw.Elapsed.TotalSeconds,1))s ====="
}
Write-Host 'ALLDONE'

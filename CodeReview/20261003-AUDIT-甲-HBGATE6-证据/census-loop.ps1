# WO-20261003-MC-甲-HBGATE6 :: 窗口普查取证循环
# 只跑 Gate6 单条（--run 的 FullName 形式，见 DUnitX.Test.pas:234 + DUnitX.Filters.pas:299）
# 首轮编译，其后 -SkipCompile。每轮单独落盘，CWD 固定。
$ErrorActionPreference = 'Continue'
$Tree   = 'D:\_ProgData\DeepBase-1003\wt-hbgate6'
$LogDir = Join-Path $Tree 'CodeReview\20261003-AUDIT-甲-HBGATE6-证据\census'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
Set-Location -LiteralPath $Tree
$Target = 'Test.DeepBase.HB.Benchmark.TTestHbBenchmark.Gate6_TenThousandInstances_ZeroGdiAndHeapLeak'
$N = if ($args.Count -ge 1) { [int]$args[0] } else { 8 }
$Skip = $args -contains '-Skip'

for ($i = 1; $i -le $N; $i++) {
  $tag = 'c{0:d2}' -f $i
  $log = Join-Path $LogDir ("$tag-raw.txt")
  Set-Location -LiteralPath $Tree
  Write-Host "===== $tag start $(Get-Date -Format o) ====="
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  # -SkipCompile is a [switch]: it must be passed as a bare token, not splatted
  # as $true (native marshalling stringifies it and binding fails).
  if ($Skip) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Tree 'Scripts\run_tests.ps1') -Type Unit -Run $Target -SkipCompile 2>&1 |
      Tee-Object -FilePath $log | Out-Null
  } else {
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Tree 'Scripts\run_tests.ps1') -Type Unit -Run $Target 2>&1 |
      Tee-Object -FilePath $log | Out-Null
  }
  $rc = $LASTEXITCODE
  $sw.Stop()
  Add-Content -LiteralPath $log -Encoding utf8NoBOM -Value "runner_exit=$rc elapsed_sec=$([math]::Round($sw.Elapsed.TotalSeconds,1))"
  Write-Host "===== $tag end exit=$rc elapsed=$([math]::Round($sw.Elapsed.TotalSeconds,1))s ====="
}
Write-Host 'CENSUS-DONE'

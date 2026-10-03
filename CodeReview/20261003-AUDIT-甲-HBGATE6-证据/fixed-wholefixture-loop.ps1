# WO-20261003-MC-甲-HBGATE6 :: 修复后整 fixture 验证（run5 红的那一作用域）
param([int]$N = 4)
$ErrorActionPreference = 'Continue'
$Tree   = 'D:\_ProgData\DeepBase-1003\wt-hbgate6'
$LogDir = Join-Path $Tree 'CodeReview\20261003-AUDIT-甲-HBGATE6-证据\fixed-wholefixture'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
Set-Location -LiteralPath $Tree
for ($i = 1; $i -le $N; $i++) {
  $tag = 'w{0:d2}' -f $i
  $log = Join-Path $LogDir "$tag-raw.txt"
  Set-Location -LiteralPath $Tree
  Write-Host "===== $tag start $(Get-Date -Format o) ====="
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Tree 'Scripts\run_tests.ps1') `
      -Type Unit -Run 'Test.DeepBase.HB.Benchmark' -SkipCompile 2>&1 |
    Tee-Object -FilePath $log | Out-Null
  $rc = $LASTEXITCODE
  $sw.Stop()
  Add-Content -LiteralPath $log -Encoding utf8NoBOM -Value "runner_exit=$rc elapsed_sec=$([math]::Round($sw.Elapsed.TotalSeconds,1))"
  Write-Host "===== $tag end exit=$rc elapsed=$([math]::Round($sw.Elapsed.TotalSeconds,1))s ====="
}
Write-Host 'FIXED-WHOLE-DONE'

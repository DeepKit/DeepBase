# WO-20261003-MC-甲-HBGATE6 :: 证据目录整理
# 修复前的 12 次隔离跑取自提交 91222ab（工作树里的 census/cNN-raw.txt 已被
# 修复后的循环覆盖）。把它们落到 census-prefix-fix/，让 census/ 只装修复后的 6 次。
$ErrorActionPreference = 'Stop'
# git prints paths as raw UTF-8; without this PowerShell decodes them with the OEM
# codepage and mangles the CJK evidence-directory name into an invalid path.
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$Tree = 'D:\_ProgData\DeepBase-1003\wt-hbgate6'
Set-Location -LiteralPath $Tree

$prefix = (git ls-tree -r --name-only 91222ab |
  Where-Object { $_ -like '*census/c01-raw.txt' } |
  Select-Object -First 1) -replace 'census/c01-raw\.txt$', ''
if (-not $prefix) { throw 'cannot detect evidence prefix from git tree' }

$dst = Join-Path $Tree ($prefix + 'census-prefix-fix')
if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
New-Item -ItemType Directory -Force -Path $dst | Out-Null

$n = 0
git ls-tree -r --name-only 91222ab |
  Where-Object { $_ -like ($prefix + 'census/c*') } |
  ForEach-Object {
    $name = ($_ -split '/')[-1]
    $content = git show ("91222ab:" + $_)
    Set-Content -LiteralPath (Join-Path $dst $name) -Value $content -Encoding utf8NoBOM
    $n++
  }
Write-Host "restored pre-fix runs: $n -> $dst"

# census/ 只保留修复后的 6 次；c07..c12 是修复前的陈旧文件，移除以免混淆
foreach ($i in 7..12) {
  $f = Join-Path $Tree ($prefix + ('census/c{0:d2}-raw.txt' -f $i))
  if (Test-Path -LiteralPath $f) {
    git rm -q --cached -- ($prefix + ('census/c{0:d2}-raw.txt' -f $i)) 2>$null
    Remove-Item -LiteralPath $f -Force
  }
}
Write-Host 'census/ now holds post-fix runs only'
Get-ChildItem (Join-Path $Tree ($prefix + 'census-prefix-fix')) | Select-Object Name, Length

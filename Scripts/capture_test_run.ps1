param(
  # 仓库根；默认取本脚本上两级（与 run_tests.ps1 同法）
  [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path,
  # DUnitX runlist 文件（每行 <单元名>.<fixture 类名>）；留空则跑全量 Unit
  [string]$RunList = '',
  [ValidateSet('Unit', 'Acceptance')]
  [string]$Type = 'Unit',
  # 原始字节与派生证据的落盘目录；留空则用 TestResults/capture
  [string]$OutDir = '',
  # 传给 run_tests.ps1 的 TestResults 输出目录
  [string]$OutputDir = 'TestResults'
)

$ErrorActionPreference = 'Stop'

# 以证据级保真度捕获一次 DUnitX 跑录。
#
# 为什么不能用 `& pwsh -File run_tests.ps1 *>&1 | Tee-Object -FilePath $log`：
# Delphi exe 按 **ACP**（本机 936/GBK）写 stdout，而 PowerShell 文本管道按
# **[Console]::OutputEncoding**（本机 65001/UTF-8）解码。GBK 字节不是合法 UTF-8，
# 于是解码不成立、产出 U+FFFD —— 中文在**落盘之前**就已被有损销毁，不可逆。
# 若归档时再叠加一次「按 GBK 解码」，U+FFFD 会变成 锟斤拷；而 evidence-encoding-gate
# 的 E3 按设计排除该族、mojibake-gate 只扫 .pas —— 四道门照样全绿，
# 门本来能看见的损伤被伪装掉了（WO-20261004-MC-甲-CLASSG 三轮实测）。
#
# 本脚本的约定：
#   1. stdout 在**进程级**重定向到文件，字节不经过 PowerShell 文本管道；
#   2. 全文只解码 **1 次**，码页取自 OS 的 ACP（不是硬编码 936，也不是
#      [Text.Encoding]::Default —— .NET Core 下 Default 是 UTF-8，取不到 ACP）；
#   3. **自检后落盘**：所选码页必须「重新编码后逐字节还原原始字节」且「零 U+FFFD」，
#      否则判失败，绝不把可疑内容当证据写出；
#   4. 同时写出 capture-provenance.json（原始字节 SHA256 + 所用码页 + 计数 + 往返结论），
#      使证据可回溯到确切的原始字节。
#
# 守卫能抓什么、不能抓什么（实测结论，别夸大）：
#   能抓 —— 码页判断错（真 GBK 字节按 UTF-8 解：往返=False）、
#           写入被截断、ACP 与预期不符。
#   抓不到 —— 「上游已用文本管道解码过」的输入。实测：ACP936 对任意字节几乎都是
#           双射且极少产 U+FFFD，故一个已被上游毁掉的文件（UTF-8 + 45 个 U+FFFD）
#           会被 ACP936 干净地往返还原并放行。本脚本不消费他人产出的日志，
#           而是自己先落原始字节（约定 1），上游解码环节根本不存在，故此缺口不影响
#           本脚本的用途；但**若要拿它去校验别人已生成的日志，不可依赖本守卫**。

if ([string]::IsNullOrWhiteSpace($OutDir)) {
  $OutDir = Join-Path $RepoRoot (Join-Path $OutputDir 'capture')
}
if (-not (Test-Path -LiteralPath $OutDir)) {
  New-Item -ItemType Directory -Path $OutDir -Force | Out-Null | Out-Null
}

$runner = Join-Path $RepoRoot 'Scripts\run_tests.ps1'
if (-not (Test-Path -LiteralPath $runner)) {
  throw "找不到 runner：$runner"
}

$cli = @(
  '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $runner,
  '-Type', $Type,
  '-OutputDir', $OutputDir
)
if (-not [string]::IsNullOrWhiteSpace($RunList)) {
  if (-not (Test-Path -LiteralPath $RunList)) {
    throw "找不到 runlist：$RunList"
  }
  $cli += @('-RunList', $RunList)
}

$rawPath = Join-Path $OutDir 'raw-redirect.bin'
$errPath = Join-Path $OutDir 'stderr.txt'

$proc = Start-Process -FilePath 'pwsh' -ArgumentList $cli `
  -WorkingDirectory (Join-Path $RepoRoot 'Tests') `
  -NoNewWindow -Wait -PassThru `
  -RedirectStandardOutput $rawPath -RedirectStandardError $errPath
$exitCode = $proc.ExitCode

$raw = [System.IO.File]::ReadAllBytes($rawPath)
$rawSha = (Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLower()

# ACP 必须从 CultureInfo 取：.NET Core 下 [Text.Encoding]::Default 是 UTF-8，取不到 ACP。
$acp = [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage

function Measure-Text {
  param([string]$Text, [System.Text.Encoding]$Enc, [byte[]]$Raw)
  $m = [pscustomobject]@{
    Cjk   = ([regex]::Matches($Text, '[\u4e00-\u9fff]')).Count
    Fffd  = ([regex]::Matches($Text, [string][char]0xFFFD)).Count
    Mojib = ([regex]::Matches($Text, '锟斤拷')).Count
  }
  # 往返校验：把刚解出的文本按**同一码页**再编回字节，必须与原始字节逐字节相等。
  # 这是「本次解码无损」的充要判据 —— 码页选错时必然不成立（GBK 字节按 UTF-8 解
  # 会产出 U+FFFD，再编回去自然还原不出原字节）。
  # 单看 U+FFFD 计数不足以判别：已损坏的输入（上游写入前段就被毁）里 U+FFFD 能
  # 在 UTF-8 内自洽地往返，故必须与下面的 Fffd 条件并用。
  $back = $Enc.GetBytes($Text)
  $rt = ($back.Length -eq $Raw.Length)
  if ($rt) {
    for ($i = 0; $i -lt $Raw.Length; $i++) {
      if ($Raw[$i] -ne $back[$i]) { $rt = $false; break }
    }
  }
  $m | Add-Member -NotePropertyName RoundTrip -NotePropertyValue $rt
  $m
}

$candidates = [System.Collections.Generic.List[object]]::new()

# 首选 ACP —— Delphi exe 重定向到管道/文件时用的就是 ANSI 码页
try {
  $enc = [System.Text.Encoding]::GetEncoding($acp)
  $t = $enc.GetString($raw)
  $m = Measure-Text -Text $t -Enc $enc -Raw $raw
  $candidates.Add([pscustomobject]@{ Name = "ACP$acp"; Text = $t; Cjk = $m.Cjk; Fffd = $m.Fffd; Mojib = $m.Mojib; RoundTrip = $m.RoundTrip })
} catch {
  Write-Host "ACP$acp 解码失败：$($_.Exception.Message)" -ForegroundColor Yellow
}

# 备选 UTF-8 严格解码（若子进程确实发的是 UTF-8）
try {
  $encU = New-Object System.Text.UTF8Encoding($false, $true)
  $t = $encU.GetString($raw)
  $m = Measure-Text -Text $t -Enc $encU -Raw $raw
  $candidates.Add([pscustomobject]@{ Name = 'UTF-8'; Text = $t; Cjk = $m.Cjk; Fffd = $m.Fffd; Mojib = $m.Mojib; RoundTrip = $m.RoundTrip })
} catch {
  Write-Host "UTF-8 严格解码失败（字节本就不是 UTF-8）：$($_.Exception.Message)" -ForegroundColor DarkGray
}

if ($candidates.Count -eq 0) {
  throw '没有任何码页能解码 stdout；拒绝落盘。'
}

# 放行条件（两条须同时成立，缺一不可）：
#   roundTrip = 真  → 本次解码无损，码页选对了
#   Fffd     = 0    → 内容里没有替换字符，即上游没有在写入前段就把中文毁掉
# 都不成立就判失败，绝不把损坏内容当证据落盘。
$clean = @($candidates | Where-Object { $_.RoundTrip -and ($_.Fffd -eq 0) } | Sort-Object -Property Cjk -Descending)
if ($clean.Count -eq 0) {
  $detail = ($candidates | ForEach-Object { "$($_.Name): 往返=$($_.RoundTrip) U+FFFD=$($_.Fffd) CJK=$($_.Cjk)" }) -join '; '
  throw "无任何候选码页同时满足「往返无损」与「零 U+FFFD」（$detail）。`n" +
        "  · 往返=False ⇒ 码页判断与字节实际写法不符，或写入被截断；`n" +
        "  · 往返=True 但 U+FFFD>0 ⇒ 子进程在写 stdout 时就已产出替换字符，" +
        "此时本脚本无法修复，只能拒绝落盘并请上游改用不经过文本管道的捕获方式。"
}
$pick = $clean[0]

$logPath = Join-Path $OutDir 'run-utf8.log'
[System.IO.File]::WriteAllText($logPath, $pick.Text, (New-Object System.Text.UTF8Encoding($false)))

$provPath = Join-Path $OutDir 'capture-provenance.json'
$prov = [ordered]@{
  rawFile          = 'raw-redirect.bin'
  rawBytes         = $raw.Length
  rawSha256        = $rawSha
  codepageUsed     = $pick.Name
  acpOfMachine     = $acp
  candidates       = @($candidates | ForEach-Object { [ordered]@{ name = $_.Name; cjk = $_.Cjk; fffd = $_.Fffd; mojibake = $_.Mojib; roundTrip = $_.RoundTrip } })
  decodedLog       = 'run-utf8.log'
  decodedLogSha256 = (Get-FileHash -LiteralPath $logPath -Algorithm SHA256).Hash.ToLower()
  runList          = $RunList
  testType         = $Type
  runnerExitCode   = $exitCode
  dunitxXml        = (Join-Path $RepoRoot (Join-Path $OutputDir 'UnitTestResults.xml'))
}
[System.IO.File]::WriteAllText($provPath, ($prov | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))

Write-Host "EXIT=$exitCode  rawBytes=$($raw.Length)  rawSha256=$rawSha"
foreach ($c in $candidates) {
  Write-Host ("  候选 {0,-8} 往返={1,-6} CJK={2,-5} U+FFFD={3,-5} 锟斤拷={4}" -f $c.Name, $c.RoundTrip, $c.Cjk, $c.Fffd, $c.Mojib)
}
Write-Host "采用码页 : $($pick.Name)（往返无损 且 零 U+FFFD）"
Write-Host "证据日志 : $logPath"
Write-Host "溯源清单 : $provPath"
Write-Host "断言XML  : $($prov.dunitxXml)（机器可读断言消息，与本转录互为交叉验证）"

exit $exitCode

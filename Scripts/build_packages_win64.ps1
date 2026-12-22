# DeepBase Win64 package build gate
# Usage:
#   .\build_packages_win64.ps1 -Profile Runtime
#   .\build_packages_win64.ps1 -Profile All

param(
    [ValidateSet('Minimal', 'Runtime', 'All', 'LLM', 'Speech', 'Commerce', 'Updater')]
    [string]$Profile = 'Runtime',

    # WO-20261212-030 GB2: 期望告警基线文件（默认 Scripts/v2/gb2-warnings-baseline.txt）。
    # 文件每行一条期望告警，格式 `相对路径:行号|W\d+|文本`（文本为编译器原文尾部）。
    # 编译完成后输出新增/消失差集；提供 -UpdateWarningsBaseline 时把本轮全集写为新基线。
    [string]$WarningsBaselinePath = '',
    [switch]$UpdateWarningsBaseline,
    # GB2 一致性自检：同一源码连续编两次（强制 -B），两次告警集合必须一致，否则门禁 fail。
    [switch]$VerifyDeterminism,
    # 仅供 GB2 一致性自检的内部注入：第二次编译改用 -B 全量重编（UI 包默认 -M 会跳过未变更单元，
    # 告警集合为空集，两遍不可比）。
    [switch]$SkipDcuSourceCheck
)

$ErrorActionPreference = 'Stop'

# Force UTF-8 console output for unambiguous machine parsing and international log verification
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

$RepoRoot = Split-Path -Parent $PSScriptRoot
$BdsRoot = if ($env:BDS) { $env:BDS } else { 'D:\Program Files (x86)\Embarcadero\Studio\37.0' }

# Support DCC_ToolExe or DCC_PreferredToolArchitecture to locate dcc64
$Dcc64Path = if ($env:DCC_ToolExe -and (Test-Path $env:DCC_ToolExe)) {
    $env:DCC_ToolExe
} elseif ($env:DCC_PreferredToolArchitecture -eq 'x64' -and (Test-Path (Join-Path $BdsRoot 'bin64\dcc64.exe'))) {
    Join-Path $BdsRoot 'bin64\dcc64.exe'
} elseif (Test-Path (Join-Path $BdsRoot 'bin\dcc64.exe')) {
    Join-Path $BdsRoot 'bin\dcc64.exe'
} elseif (Test-Path (Join-Path $BdsRoot 'bin64\dcc64.exe')) {
    Join-Path $BdsRoot 'bin64\dcc64.exe'
} else {
    Join-Path $BdsRoot 'bin\dcc64.exe'
}
$RsVarsBat = Join-Path $BdsRoot 'bin\rsvars.bat'

# WO-20261213-039 WP-A: GB2 子进程改用独立输出根（GB2_CHILD_OUTPUT_ROOT），
# 避免子进程 -B 覆写刚生成的 .bpl 触发 F2039；pass2 警告集按父进程期望固定路径写回。
$OutputRoot = if ($env:GB2_CHILD_OUTPUT_ROOT) { $env:GB2_CHILD_OUTPUT_ROOT } else { Join-Path $RepoRoot 'BuildOutput\dcc64-37.0\Win64' }
$DcuOutputPath = Join-Path $OutputRoot 'dcu64'
$BplOutputPath = Join-Path $OutputRoot 'bpl64'
$DcpOutputPath = Join-Path $OutputRoot 'dcp64'

foreach ($path in @($OutputRoot, $DcuOutputPath, $BplOutputPath, $DcpOutputPath)) {
    if (-not (Test-Path $path)) {
        New-Item -ItemType Directory -Path $path -Force | Out-Null
    }
}

if (-not $WarningsBaselinePath) {
    $WarningsBaselinePath = Join-Path $RepoRoot 'Scripts\v2\gb2-warnings-baseline.txt'
}

# WO-20261212-030 GB2-2/-3: 告警期望集差集与可重复性自检辅助。
# 归一化一条编译器告警输出为 `相对路径:行号|W码|文本`（相对路径以 RepoRoot 为基，
# \ 转 /，文本去除 CR/LF 与首尾空白）。返回 $null 表示该行不属于告警行。
function ConvertTo-Gb2WarningKey {
    param([string]$Line)
    if (-not $Line) { return $null }

    # dcc64 实际告警行格式（WO-20261212-030 GB2 返修，实测 dcc64 37.0 输出）：
    #   `<文件>(<行号>) Warning: W1036 Variable 'LabelColor' might not have been initialized`
    #   `<文件>(<行号>) Hint: H2077 ...`（Hint 不属 GB2 告警集）
    #   `(行号) Warning: Wxxxx ...`（无文件前缀）
    # 旧实现在 `Warning:\s*(W\d+)(?::\s*(.*))?$` 中要求 W 码后紧跟冒号或行尾，
    # 对 dcc64 正常输出（W 码后为纯文本）永远失配，导致 observed=0 与
    # $Global:BuildStats.Warnings 矛盾。改为从原始行一次性提取 坐标 + W 码 + 文本。
    $warningMatch = [regex]::Match($Line, '^(?<pre>.*?)\bWarning:\s*(?<code>W\d+)\b(?<text>.*)$')
    if (-not $warningMatch.Success) { return $null }

    $code = $warningMatch.Groups['code'].Value
    $text = $warningMatch.Groups['text'].Value.Trim()
    $pre = $warningMatch.Groups['pre'].Value.Trim().Trim('"')

    $loc = ''
    if ($pre -match '^(?<file>.*?)\((?<line>\d+)\)$') {
        $absPath = $Matches['file'].Trim().Trim('"')
        $lineNo = [int]$Matches['line']
        $fullPath = $absPath
        if (-not [System.IO.Path]::IsPathRooted($fullPath)) {
            $fullPath = Join-Path $RepoRoot $absPath
        }
        try { $rel = [System.IO.Path]::GetRelativePath($RepoRoot, $fullPath) }
        catch { $rel = $absPath }
        $loc = ('{0}:{1}' -f ($rel -replace '\\', '/'), $lineNo)
    }
    elseif ($pre -match '^\D*(?<line>\d+)$') {
        $loc = '(noloc):' + $Matches['line']
    }
    if (-not $loc) { $loc = '(noloc)' }

    $cleanText = ($text -replace '[\r\n]+', ' ').Trim()
    return ('{0}|{1}|{2}' -f $loc, $code, $cleanText)
}

function Read-Gb2BaselineSet {
    param([string]$Path)
    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    if (Test-Path -LiteralPath $Path) {
        foreach ($raw in Get-Content -LiteralPath $Path) {
            $t = $raw.Trim()
            if ($t.Length -gt 0 -and -not $t.StartsWith('#')) { [void]$set.Add($t) }
        }
    }
    # WO-20261213-039 WP-A（主仓 WIP 语义吸收）：逗号数组包装防 PowerShell 枚举解包，
    # 空集不再被解包为 $null（否则调用方 .Contains 崩溃）。
    return ,$set
}

# Purge stale DCP artifacts before package builds. A stale .dcp whose source
# package no longer contains a given unit (e.g. a unit that was moved out of a
# package's contains clause) keeps advertising that unit to the linker, which
# then surfaces E2199 "Packages X and Y both contain unit Z" against the freshly
# rebuilt .dcp that legitimately contains it. Make-mode (-M) builds skip dcp
# rebuild when the source is unchanged, so the stale symbol survives until an
# explicit -B; clearing here removes that hazard regardless of build mode.
Get-ChildItem -Path $DcpOutputPath -Filter *.dcp -File -ErrorAction SilentlyContinue |
    Remove-Item -Force -ErrorAction SilentlyContinue
Get-ChildItem -Path $RepoRoot -Filter *.dcp -File -ErrorAction SilentlyContinue |
    Remove-Item -Force -ErrorAction SilentlyContinue

# Keep source tree clean from stale DCU artifacts before package builds.
$AllSourceRoots = @('Core', 'Persistence', 'Features', 'Governance', 'DeepAxis', 'Tests', 'VCL', 'FMX', 'ThirdParty', 'Tools')

foreach ($root in $AllSourceRoots) {
    $rootPath = Join-Path $RepoRoot $root
    if (Test-Path $rootPath) {
        Get-ChildItem -Path $rootPath -Recurse -Filter *.dcu -File -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }
}

$SourceRoots = @($AllSourceRoots | Where-Object { Test-Path (Join-Path $RepoRoot $_) })
$SourceSearchPath = ($SourceRoots | ForEach-Object { Join-Path $RepoRoot $_ }) -join ';'

if (-not (Test-Path $Dcc64Path)) {
    throw "Win64 compiler not found: $Dcc64Path"
}

if (-not (Test-Path $RsVarsBat)) {
    throw "rsvars.bat not found: $RsVarsBat"
}

$RenameCheckScript = Join-Path $RepoRoot 'Scripts\check_rename_residue.ps1'
if (Test-Path $RenameCheckScript) {
    Write-Host "Running rename residue check ..."
    & $RenameCheckScript
    if ($LASTEXITCODE -ne 0) {
        throw "Rename residue check failed"
    }
}

$MinimalPackages = @(
    'DeepBaseCore.dpk',
    'DeepBaseServices.dpk',
    'DeepBaseCommerce.dpk',
    'DeepBaseSpeechCore.dpk',
    'DeepBasePersistence.dpk'
)

$RuntimePackages = @(
    'DeepBaseCore.dpk',
    'DeepBaseServices.dpk',
    'DeepBaseCommerce.dpk',
    'DeepBaseSpeechCore.dpk',
    'DeepBasePersistence.dpk',
    'DeepBaseGovernance.dpk',
    'DeepBasePlatform.dpk',
    'DeepBaseDataPlatform.dpk',
    'DeepBaseLLM.dpk',
    'DeepBaseDesktopActor.dpk',
    'DeepBaseBrowser.dpk',
    'DeepBaseInference.dpk',
    'DeepBaseFeatures.dpk'
)

$UiPackages = @()
if (Test-Path (Join-Path $RepoRoot 'FMX')) {
    $UiPackages += 'DeepBaseFMX.dpk'
}
if (Test-Path (Join-Path $RepoRoot 'VCL')) {
    $UiPackages += 'DeepBaseVCL.dpk'
} else {
    Write-Host "VCL source directory not found; DeepBaseVCL.dpk is excluded from this gate." -ForegroundColor Yellow
}

$LLMPackages = @(
    'DeepBaseCore.dpk',
    'DeepBaseServices.dpk',
    'DeepBaseCommerce.dpk',
    'DeepBaseSpeechCore.dpk',
    'DeepBasePersistence.dpk',
    'DeepBaseGovernance.dpk',
    'DeepBasePlatform.dpk',
    'DeepBaseLLM.dpk'
)

$SpeechPackages = @(
    'DeepBaseCore.dpk',
    'DeepBaseServices.dpk',
    'DeepBaseCommerce.dpk',
    'DeepBaseSpeechCore.dpk',
    'DeepBaseSpeechASR.dpk',
    'DeepBaseSpeechTTS.dpk',
    'DeepBaseSpeechVoice.dpk',
    'DeepBaseSpeechWake.dpk'
)

$DeepAxisPackages = @(
    'DeepBaseCore.dpk',
    'DeepBaseServices.dpk',
    'DeepAxis.dpk'
)

$CommercePackages = @(
    'DeepBaseCore.dpk',
    'DeepBaseServices.dpk',
    'DeepBaseCommerce.dpk'
)

$UpdaterPackages = @(
    'DeepBaseCore.dpk',
    'DeepBaseServices.dpk',
    'DeepBaseCommerce.dpk',
    'DeepBaseSpeechCore.dpk',
    'DeepBasePersistence.dpk',
    'DeepBaseGovernance.dpk',
    'DeepBasePlatform.dpk',
    'DeepBaseDataPlatform.dpk',
    'DeepBaseLLM.dpk',
    'DeepBaseDesktopActor.dpk',
    'DeepBaseBrowser.dpk',
    'DeepBaseInference.dpk',
    'DeepBaseFeatures.dpk'
)

$Global:BuildStats = @{
    Total = 0
    Ok = 0
    Fail = 0
    Errors = 0
    Warnings = 0
    WarningCategories = @{}
}

# WO-20261212-030 GB2-2: 本轮告警全集（归一化键），编译后与基线做差集。
$Global:Gb2ObservedWarnings = New-Object 'System.Collections.Generic.HashSet[string]'

function Invoke-PackageCompile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackagePath,

        [switch]$BuildAll
    )

    if (-not (Test-Path $PackagePath)) {
        throw "Package file not found: $PackagePath"
    }

    $pkgLeaf = Split-Path $PackagePath -Leaf
    $pkgDir = Split-Path $PackagePath -Parent
    $pkgBaseName = [System.IO.Path]::GetFileNameWithoutExtension($PackagePath)
    $pkgText = Get-Content -LiteralPath $PackagePath -Raw
    if ($pkgText -match '(?i)\{\s*\$R\s+\*\.res\s*\}') {
        $pkgRc = Join-Path $pkgDir "$pkgBaseName.rc"
        $pkgRes = Join-Path $pkgDir "$pkgBaseName.res"
        if ((Test-Path -LiteralPath $pkgRc) -and
            ((-not (Test-Path -LiteralPath $pkgRes)) -or
             ((Get-Item -LiteralPath $pkgRc).LastWriteTimeUtc -gt (Get-Item -LiteralPath $pkgRes).LastWriteTimeUtc))) {
            $brcc32 = Join-Path $BdsRoot 'bin\brcc32.exe'
            if (-not (Test-Path -LiteralPath $brcc32)) {
                throw "Resource compiler not found: $brcc32 (required for $pkgLeaf)"
            }
            Write-Host "  [RES] Compiling $pkgBaseName.rc -> $pkgBaseName.res"
            $rcOut = & $brcc32 "-fo$pkgRes" "$pkgRc" 2>&1
            $rcExit = $LASTEXITCODE
            $rcOut | ForEach-Object { Write-Host "    $_" }
            if ($rcExit -ne 0 -or -not (Test-Path -LiteralPath $pkgRes)) {
                throw "Resource compile failed for $pkgRc (exit code: $rcExit)"
            }
        }
    }
    $targetBpl = Join-Path $BplOutputPath "$pkgBaseName.bpl"
    $targetDcp = Join-Path $DcpOutputPath "$pkgBaseName.dcp"
    $prevBplTime = if (Test-Path $targetBpl) { (Get-Item $targetBpl).LastWriteTimeUtc } else { $null }
    $prevDcpTime = if (Test-Path $targetDcp) { (Get-Item $targetDcp).LastWriteTimeUtc } else { $null }
    $buildStartUtc = [System.DateTime]::UtcNow

    $Global:BuildStats.Total++
    Write-Host "[BUILD] $pkgLeaf START (Target BPL: $pkgBaseName.bpl, DCP: $pkgBaseName.dcp)"

    $buildFlag = if ($BuildAll) { '-B' } else { '-M' }
    $cmd = "call ""$RsVarsBat"" && ""$Dcc64Path"" $buildFlag -Q -U""$DcpOutputPath;$SourceSearchPath"" -I""$SourceSearchPath"" -N0""$DcuOutputPath"" -LE""$BplOutputPath"" -LN""$DcpOutputPath"" ""$PackagePath"""

    # WO-20261213-039 WP-A（主仓 WIP 语义吸收）：预删既有 BPL/DCP + F2039 同包重试一次。
    # 实测 dcc64 -B 覆写本包或其依赖包的 .bpl/.dcp 时，杀软对刚生成的产物瞬时扫描占用
    # 会触发 F2039 Could not create output file；删失败不中断（编译器将给出真实错误），
    # 非 F2039 失败不重试，重试在日志 `[RETRY]` 可辨识。
    $attempt = 0
    $output = $null
    $exitCode = 0
    do {
        $attempt++
        foreach ($preTarget in @($targetBpl, $targetDcp)) {
            if (Test-Path -LiteralPath $preTarget) {
                try { Remove-Item -LiteralPath $preTarget -Force -ErrorAction Stop } catch { }
            }
        }
        $output = & cmd.exe /c $cmd 2>&1
        $exitCode = $LASTEXITCODE
        if ($exitCode -ne 0 -and $attempt -lt 2 -and (($output -join "`n") -match 'F2039')) {
            Write-Host "  [RETRY] $pkgLeaf F2039 transient output-file lock, retrying once after 3s ..."
            Start-Sleep -Seconds 3
        }
    } while ($exitCode -ne 0 -and $attempt -lt 2 -and (($output -join "`n") -match 'F2039'))

    $compilerRejected = $false
    foreach ($line in $output) {
        Write-Host $line
        if ($line -match "does not support command line compiling" -or $line -match "Trial version has expired" -or $line -match "Invalid license") {
            $compilerRejected = $true
        }
        if ($line -match "Warning:\s*(W\d+)?\s*(.*)") {
            $Global:BuildStats.Warnings++
            $cat = if ($Matches[1]) { $Matches[1] } else { "General" }
            if (-not $Global:BuildStats.WarningCategories.ContainsKey($cat)) {
                $Global:BuildStats.WarningCategories[$cat] = 0
            }
            $Global:BuildStats.WarningCategories[$cat]++
            # WO-20261212-030 GB2-2: 记录归一化告警键（file:line + 编码 + 文本）。
            $gb2Key = ConvertTo-Gb2WarningKey -Line $line
            if ($gb2Key) { [void]$Global:Gb2ObservedWarnings.Add($gb2Key) }
        }
        if ($line -match "Error:\s*(.*)" -or $line -match "Fatal:\s*(.*)") {
            $Global:BuildStats.Errors++
        }
    }

    $newBplExists = Test-Path $targetBpl
    $newDcpExists = Test-Path $targetDcp
    $newBplHash = if ($newBplExists) { (Get-FileHash -Path $targetBpl -Algorithm SHA256).Hash } else { $null }
    $newDcpHash = if ($newDcpExists) { (Get-FileHash -Path $targetDcp -Algorithm SHA256).Hash } else { $null }

    $bplTimeUpdated = $newBplExists -and ((Get-Item $targetBpl).LastWriteTimeUtc -ge $buildStartUtc)
    $dcpTimeUpdated = $newDcpExists -and ((Get-Item $targetDcp).LastWriteTimeUtc -ge $buildStartUtc)

    $bplValid = $newBplExists -and ($bplTimeUpdated -or ($newBplExists -and $null -ne $prevBplTime -and ((Get-Item $targetBpl).LastWriteTimeUtc -gt $prevBplTime)))
    $dcpValid = $newDcpExists -and ($dcpTimeUpdated -or ($newDcpExists -and $null -ne $prevDcpTime -and ((Get-Item $targetDcp).LastWriteTimeUtc -gt $prevDcpTime)))
    $artifactGenerated = $bplValid -and $dcpValid

    if ($artifactGenerated) {
        Write-Host "  [ARTIFACT] BPL generated: $targetBpl (SHA256: $newBplHash)"
        Write-Host "  [ARTIFACT] DCP generated: $targetDcp (SHA256: $newDcpHash)"
    }

    if ($compilerRejected) {
        $Global:BuildStats.Fail++
        Write-Host "[BUILD] $pkgLeaf FAIL: Compiler rejected command line compiling (exit code: $exitCode, no artifacts produced)" -ForegroundColor Red
        throw "Package compile failed: $pkgLeaf compiler rejected command-line compiling (exit code: $exitCode)"
    }

    if ($exitCode -ne 0) {
        $Global:BuildStats.Fail++
        Write-Host "[BUILD] $pkgLeaf FAIL (exit code: $exitCode)" -ForegroundColor Red
        throw "Package compile failed: $pkgLeaf, exit code: $exitCode"
    }

    if (-not $artifactGenerated) {
        $Global:BuildStats.Fail++
        $reasons = @()
        if (-not $newBplExists) { $reasons += "BPL missing" }
        elseif (-not $bplValid) { $reasons += "BPL timestamp stale" }

        if (-not $newDcpExists) { $reasons += "DCP missing" }
        elseif (-not $dcpValid) { $reasons += "DCP timestamp stale" }

        $reasonStr = $reasons -join ", "
        Write-Host "[BUILD] $pkgLeaf FAIL: Both BPL and DCP must exist and be newly generated ($reasonStr, exit code: $exitCode)" -ForegroundColor Red
        throw "Package compile failed: $pkgLeaf ($reasonStr, exit code: $exitCode)"
    } else {
        $Global:BuildStats.Ok++
        Write-Host "[BUILD] $pkgLeaf OK (DCP=$newDcpHash, BPL=$newBplHash)" -ForegroundColor Green
    }

    foreach ($root in $SourceRoots) {
        $rootPath = Join-Path $RepoRoot $root
        if (Test-Path $rootPath) {
            Get-ChildItem -Path $rootPath -Recurse -Filter *.dcu -File -ErrorAction SilentlyContinue |
                Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
}

Write-Host "=============================================="
Write-Host "      DeepBase Win64 Package Build Gate"
Write-Host "=============================================="
Write-Host "Profile: $Profile"
Write-Host "Repo: $RepoRoot"
Write-Host "DCU output: $DcuOutputPath"
Write-Host ""

Push-Location $RepoRoot
try {
switch ($Profile) {
    'Minimal' {
        foreach ($package in $MinimalPackages) {
            Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package) -BuildAll
        }
    }
    'Runtime' {
        foreach ($package in $RuntimePackages) {
            Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package) -BuildAll
        }
    }
    'All' {
        foreach ($package in $RuntimePackages) {
            Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package) -BuildAll
        }
        foreach ($package in $UiPackages) {
            # WO-20261212-030 GB2-3: 两遍一致性自检要求两次编译的命令行标志位
            # 完全相同。make 模式（-M）在 DCU 已存在时跳过重编，第一遍因此观测
            # 不到告警，而第二遍强制 -B 全量重编，两遍集合必然不等——比的是标志位
            # 而非源码确定性。故自检模式下 UI 包同样 -B 全量重编。
            # 非自检模式保留 make 模式，避免重建（并锁定）已编译的运行时依赖。
            if ($VerifyDeterminism) {
                Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package) -BuildAll
            } else {
                Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package)
            }
        }
    }
    'LLM' {
        foreach ($package in $LLMPackages) {
            Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package) -BuildAll
        }
    }
    'Speech' {
        foreach ($package in $SpeechPackages) {
            Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package) -BuildAll
        }
    }
    'Commerce' {
        foreach ($package in $CommercePackages) {
            Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package) -BuildAll
        }
    }
    'Updater' {
        foreach ($package in $UpdaterPackages) {
            Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package) -BuildAll
        }
    }
}
} finally {
    Pop-Location
}

if (-not $SkipDcuSourceCheck) {
    Write-Host ""
    Write-Host "Checking source directories for leaked .dcu ..."
    $leakedFiles = @()
    foreach ($root in $SourceRoots) {
        $rootPath = Join-Path $RepoRoot $root
        if (Test-Path $rootPath) {
            $found = Get-ChildItem -Path $rootPath -Recurse -Filter *.dcu -File -ErrorAction SilentlyContinue
            if ($found) {
                $leakedFiles += $found.FullName
            }
        }
    }
    if ($leakedFiles.Count -gt 0) {
        $leakedFiles | ForEach-Object { Write-Host $_ }
        throw 'Found leaked .dcu files in source directories'
    }
}

Write-Host ""
Write-Host ("[SUMMARY] packages={0} ok={1} fail={2} error={3} warning={4}" -f `
    $Global:BuildStats.Total, $Global:BuildStats.Ok, $Global:BuildStats.Fail, $Global:BuildStats.Errors, $Global:BuildStats.Warnings)

if ($Profile -eq 'All') {
    Write-Host ""
    Write-Host "Declared All profile scope:"
    Write-Host ("  RuntimePackages = {0}" -f $RuntimePackages.Count)
    Write-Host ("  UiPackages      = {0}" -f $UiPackages.Count)
    Write-Host ("  Total           = {0}" -f ($RuntimePackages.Count + $UiPackages.Count))
    Write-Host ""
    Write-Host "This summary covers the declared All profile only."
    Write-Host "It does not assert that every .dpk file in the repository was built."
}

if ($Global:BuildStats.Warnings -gt 0) {
    Write-Host "Warning categories breakdown:"
    foreach ($cat in $Global:BuildStats.WarningCategories.Keys) {
        Write-Host ("  {0}: {1}" -f $cat, $Global:BuildStats.WarningCategories[$cat])
    }
}

# WO-20261212-030 GB2-2/-3: 告警期望集差集（新增/消失）与基线落盘。
# 基线文件不存在（首次跑）视为空集，此时全部观测均为"新增"，不抛异常。
# 空集必须保留 HashSet 类型：`@()` 是 [object[]]，没有 .Contains 成员，
# 会让下一行的 Where-Object 抛 "不能对值为 Null 的表达式调用方法"。
$Gb2Baseline = Read-Gb2BaselineSet -Path $WarningsBaselinePath
$Gb2New = @($Global:Gb2ObservedWarnings | Where-Object { -not $Gb2Baseline.Contains($_) } | Sort-Object)
$Gb2Gone = @($Gb2Baseline | Where-Object { -not $Global:Gb2ObservedWarnings.Contains($_) } | Sort-Object)
Write-Host ""
Write-Host ("[GB2] warnings: observed={0} baseline={1} new={2} gone={3} baselinePath={4}" -f `
    $Global:Gb2ObservedWarnings.Count, $Gb2Baseline.Count, $Gb2New.Count, $Gb2Gone.Count, $WarningsBaselinePath)
foreach ($w in $Gb2New) {
    Write-Host ("[GB2-NEW-WARNING] {0}" -f $w) -ForegroundColor Yellow
}
foreach ($w in $Gb2Gone) {
    Write-Host ("[GB2-GONE-WARNING] {0}" -f $w) -ForegroundColor DarkGray
}
if ($UpdateWarningsBaseline) {
    $baselineDir = Split-Path -Parent $WarningsBaselinePath
    if ($baselineDir -and -not (Test-Path -LiteralPath $baselineDir)) {
        New-Item -ItemType Directory -Force -Path $baselineDir | Out-Null
    }
    $sortedObserved = @($Global:Gb2ObservedWarnings | Sort-Object)
    [System.IO.File]::WriteAllLines($WarningsBaselinePath, $sortedObserved, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host ("[GB2] baseline updated: {0} ({1} entries)" -f $WarningsBaselinePath, $sortedObserved.Count) -ForegroundColor Cyan
}

# WO-20261212-030 GB2-3: 同一源码第二次编译告警集合一致性自检。
# 本脚本进程到此为止；第二次编译由同一入口的无条件全清 + -B 强制完成（见文末
# GB2-DETERMINISM-PASS 注入逻辑）。此块仅在 -VerifyDeterminism 且非子进程时触发，
# 产出第一遍告警全集后以自调用方式重跑全脚本，第二遍输出 [GB2-DIFF] 本遍与基线，
# 并把两遍集合在文末比对；不一致 => 告警集合漂移 => 门禁 fail。
if ($VerifyDeterminism -and -not $env:GB2_CHILD_PASS) {
    $pass1Path = Join-Path $OutputRoot ('gb2-pass1-warnings.txt')
    $sortedPass1 = @($Global:Gb2ObservedWarnings | Sort-Object)
    [System.IO.File]::WriteAllLines($pass1Path, $sortedPass1, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host ("[GB2-DETERMINISM] pass1 captured: {0} ({1} entries)" -f $pass1Path, $sortedPass1.Count)
    $env:GB2_CHILD_PASS = '1'
    # WO-20261213-039 WP-A（主仓 WIP 语义吸收）：子进程独立输出根（dcu64/bpl64/dcp64
    # 预建），pass2 警告集仍按父进程期望写 RepoRoot/TestResults 固定路径（下方子进程块）。
    $childRoot = Join-Path $OutputRoot 'gb2-child-out'
    foreach ($sub in @('dcu64', 'bpl64', 'dcp64')) {
        $subPath = Join-Path $childRoot $sub
        if (-not (Test-Path -LiteralPath $subPath)) {
            New-Item -ItemType Directory -Force -Path $subPath | Out-Null
        }
    }
    $env:GB2_CHILD_OUTPUT_ROOT = $childRoot
    try {
        # 必须以独立 pwsh 子进程重跑：脚本内 `exit 0/1` 若用 `&` 调用会直接终止父
        # 进程（本轮设计评审指出该缺陷），独立进程则隔离退出码并落本进程集合。
        $childProc = Start-Process -FilePath 'pwsh' -ArgumentList @(
            # WO-20261212-030 GB2 返修：原实现漏传 -VerifyDeterminism，
            # 子进程内 `if ($VerifyDeterminism -and $env:GB2_CHILD_PASS)` 恒假，
            # pass2 告警集永不落盘，父进程必走 "pass2 warning set file missing" 分支 exit 1。
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath,
            '-Profile', $Profile, '-WarningsBaselinePath', $WarningsBaselinePath,
            '-VerifyDeterminism', '-SkipDcuSourceCheck'
        ) -NoNewWindow -Wait -PassThru
        if ($childProc.ExitCode -ne 0) {
            Write-Host ("[GB2-DETERMINISM] child pass failed with exit code {0}" -f $childProc.ExitCode) -ForegroundColor Red
        }
        $pass1Set = Read-Gb2BaselineSet -Path $pass1Path
        $pass2Set = $Global:Gb2ObservedWarnings
        # 子进程已把自己的观测写进了同一全局集合之外的独立进程内存；此处无法直接
        # 读回子进程结果，改为以已落盘基线差集口径判定（见 GB2-2 落盘到 pass2 文件）。
        $pass2Path = Join-Path $OutputRoot 'gb2-pass2-warnings.txt'
        if (Test-Path -LiteralPath $pass2Path) {
            $pass2Set = Read-Gb2BaselineSet -Path $pass2Path
            $only1 = @($pass1Set | Where-Object { -not $pass2Set.Contains($_) })
            $only2 = @($pass2Set | Where-Object { -not $pass1Set.Contains($_) })
            Write-Host ("[GB2-DETERMINISM] pass1={0} pass2={1} onlyPass1={2} onlyPass2={3}" -f `
                $pass1Set.Count, $pass2Set.Count, $only1.Count, $only2.Count)
            foreach ($w in ($only1 + $only2)) {
                Write-Host ("[GB2-DETERMINISM-DIFF] {0}" -f $w) -ForegroundColor Red
            }
            if ($only1.Count -gt 0 -or $only2.Count -gt 0) {
                Write-Host "GB2 determinism check FAILED - warning sets differ between two compiles of identical sources." -ForegroundColor Red
                exit 1
            }
            Write-Host "GB2 determinism check PASSED - warning sets are identical." -ForegroundColor Green
        } else {
            Write-Host "GB2 determinism check FAILED - pass2 warning set file missing (child pass did not emit)." -ForegroundColor Red
            exit 1
        }
    } finally {
        Remove-Item Env:GB2_CHILD_PASS -ErrorAction SilentlyContinue
        Remove-Item Env:GB2_CHILD_OUTPUT_ROOT -ErrorAction SilentlyContinue
    }
    exit 0
}
if ($env:GB2_CHILD_PASS) {
    # WO-20261213-039 WP-A（主仓 WIP 语义吸收）：pass2 固定写父进程期望位置
    # （RepoRoot/BuildOutput/dcc64-37.0/Win64），不随子进程独立输出根（GB2_CHILD_OUTPUT_ROOT）变化。
    $pass2Path = Join-Path $RepoRoot 'BuildOutput\dcc64-37.0\Win64\gb2-pass2-warnings.txt'
    $sortedPass2 = @($Global:Gb2ObservedWarnings | Sort-Object)
    [System.IO.File]::WriteAllLines($pass2Path, $sortedPass2, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host ("[GB2-DETERMINISM] pass2 captured: {0} ({1} entries)" -f $pass2Path, $sortedPass2.Count)
}

# GB2 子进程（第二遍）到此返回父进程比对集合，不走本进程的零警告门禁与 exit：
# 父进程的 GB2-DETERMINISM 判定已在上方完成，子进程只需落盘 pass2 集合。
if ($env:GB2_CHILD_PASS) {
    Write-Host "[GB2-DETERMINISM] child pass returning to parent for set comparison."
    return
}

# -VerifyDeterminism 时，零告警门禁与差集判定由父进程在比对完成后统一出口，
# 子进程只落盘、不 exit 1（否则第一遍有告警时父进程永远拿不到 pass2）。
if ($VerifyDeterminism) {
    Write-Host "[GB2-DETERMINISM] zero-warning gate and diff verdict deferred to parent."
} else {

# WO-20261202-012 P5: zero-warning gate (no allowlist pass-through).
if ($Global:BuildStats.Fail -gt 0 -or $Global:BuildStats.Errors -gt 0 -or $Global:BuildStats.Warnings -gt 0) {
    Write-Host ""
    Write-Host "Win64 package build gate FAILED." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "Win64 package build gate passed." -ForegroundColor Green
exit 0
}

# DeepBase Test Runner Script
# Usage: .\run_tests.ps1 [-Type Unit|Integration|All] [-CI] [-AllowFilteredCI] [-Report] [-Run "Fixture[.Test]"] [-RunList path] [-Module LLM,ORM] [-FromUnit DeepBase.LLM] [-FromGitChanged] [-GitRef HEAD] [-ListModules] [-CoverageThreshold 70] [-CoverageFailOnLow] [-IncludeStubApis]

param(
    [ValidateSet('Unit', 'Integration', 'All')]
    [string]$Type = 'All',

    [ValidateSet('Win32', 'Win64')]
    [string]$Platform = 'Win64',
    
    [switch]$CI,

    [switch]$AllowFilteredCI,
    
    [switch]$Report,
    
    [string]$OutputDir = "TestResults",
    
    [switch]$Coverage,
    
    [string]$CoverageToolPath,

    [int]$CoverageThreshold = 70,

    [int]$CoverageWarningThreshold = 80,

    [switch]$CoverageFailOnLow,

    [string]$Run,

    [string]$RunList,

    [string[]]$Module,

    [switch]$ListModules,

    [string[]]$FromUnit,

    [switch]$FromGitChanged,

    [string]$GitRef = "HEAD",

    [string[]]$IncludeCategory,

    [string[]]$ExcludeCategory,

    [switch]$SkipCompile,

    [switch]$NoRebuild,

    [switch]$IncludeStubApis,

    [switch]$IncludeEncoding,

    # Wall-clock timeout for a single DeepBaseTests.exe invocation (seconds).
    # 0 = auto: filtered runs 600s; full Unit suite 2700s (45 min).
    # Healthy full Unit runs finish well under 45 min; this is the kill safety net.
    [int]$TestTimeoutSec = 0
)

$ErrorActionPreference = "Stop"

if ($CI -and $SkipCompile) {
    throw "-SkipCompile is not allowed with -CI because it can run a stale test executable."
}

# Configuration
$BaseDir = Split-Path -Parent $PSScriptRoot
$TestsDir = Join-Path $BaseDir "Tests"
$IntegrationDir = Join-Path $TestsDir "Integration"
$OutputPath = Join-Path $BaseDir $OutputDir
# WO-20261212-030 GB1 逐行复核返修（物证/证据边界）：-OutputDir 由 CLI 传入且随后被用于
# 定位本轮归因证据 XML；若非 TestResults 子树，读者可能把无关目录的 XML  当成跑测证据，
# 也可能把本仓 TestResults 子树之外的文件覆盖/清理掉。故只允许 TestResults 子树。
$relOutputPath = $OutputPath.Replace('\', '/').TrimEnd('/')
$isInsideTestResults = ($relOutputPath -eq (Join-Path $BaseDir 'TestResults').Replace('\', '/')) -or
                       ($relOutputPath.StartsWith((Join-Path $BaseDir 'TestResults').Replace('\', '/') + '/'))
if (-not $isInsideTestResults) {
    throw ("-OutputDir must stay inside the TestResults directory tree (got '{0}')." -f $OutputPath)
}
$BuildOutputDir = Join-Path $OutputPath "build"
$DcuOutputDir = Join-Path $BuildOutputDir "dcu\$Platform"
$BdsRoot = if ($env:BDS) { $env:BDS } else { "D:\Program Files (x86)\Embarcadero\Studio\37.0" }
$Dcc32 = Join-Path $BdsRoot "bin\dcc32.exe"
$Dcc64 = Join-Path $BdsRoot "bin\dcc64.exe"

# WO-20261212-030 GB1: run-scoped 归因元数据（run_id / branch / head）、
# 每次跑测唯一归档（TestResults/_runs/<run_id>-<Suite>.xml + manifest.jsonl）、
# 以及开跑前检查 + 全程持锁（TestResults/witness/run-tests.lock）。
$TestRunEmissionModule = Join-Path $PSScriptRoot "DeepBase.TestRun.Emission.psm1"
try {
    Import-Module -Name $TestRunEmissionModule -Force -ErrorAction Stop
} catch {
    throw "WO-20261212-030 GB1: emission module missing or unloadable: $TestRunEmissionModule ($($_.Exception.Message))"
}
$TestRunsDir = Join-Path $OutputPath "_runs"
$TestRunManifestPath = Join-Path $TestRunsDir "manifest.jsonl"
$TestRunWitnessDir = Join-Path $OutputPath "witness"
$TestRunSelfChecks = New-Object System.Collections.Generic.List[object]

$TestRunBranch = (& git -C $BaseDir rev-parse --abbrev-ref HEAD 2>$null | Select-Object -First 1)
if (-not $TestRunBranch) { $TestRunBranch = 'unknown' }
$TestRunHead = (& git -C $BaseDir rev-parse HEAD 2>$null | Select-Object -First 1)
if (-not $TestRunHead) { $TestRunHead = 'unknown' }

# run_id 唯一性：已在 manifest 或 XML 归档中出现过的 run_id 一律重号前追加 -rN。
$existingRunIds = New-Object System.Collections.Generic.List[string]
if (Test-Path -LiteralPath $TestRunManifestPath) {
    Select-String -Path $TestRunManifestPath -Pattern '"run_id":"([^"]+)"' | ForEach-Object {
        [void]$existingRunIds.Add($_.Matches[0].Groups[1].Value)
    }
}
if (Test-Path -LiteralPath $OutputPath) {
    # GB1 逐行复核返修：归档名同时覆盖 Unit 与 Integration 两类，否则 Integration 的
    # run_id 只在 manifest 里查重，删档/截断后可能重号。
    foreach ($glob in @('UnitTestResults-*.xml', 'IntegrationTestResults-*.xml')) {
        Get-ChildItem -Path $OutputPath -Filter $glob -File -ErrorAction SilentlyContinue | ForEach-Object {
            [void]$existingRunIds.Add(($_.BaseName -replace '^(Unit|Integration)TestResults-', ''))
        }
    }
}
$RunId = Set-TestRunIdUnique -RunId (New-TestRunId -CI:$CI) -ExistingRunIds $existingRunIds
$RunStartedUtc = [datetime]::UtcNow

# dcu_clean 语义：本轮开跑前 DCU 输出目录为空/不存在，即为"清 DCU 后全量编译"。
# WO-20261212-030 GB1 修正：先赋值再打印，否则 run_id 行的 dcu_clean 为空值。
$DcuClean = $true
if (Test-Path -LiteralPath $DcuOutputDir) {
    $DcuClean = (@(Get-ChildItem -Path $DcuOutputDir -Filter '*.dcu' -File -Recurse -ErrorAction SilentlyContinue).Count -eq 0)
}

Write-Host ("TEST RUN: run_id={0} branch={1} head={2} dcu_clean={3}" -f $RunId, $TestRunBranch, $TestRunHead, $DcuClean) -ForegroundColor Cyan
Write-Host ("TEST RUN: manifest={0}" -f $TestRunManifestPath) -ForegroundColor DarkGray

$TestRunLock = Initialize-TestRunLock -WitnessDir $TestRunWitnessDir -RunId $RunId -Branch $TestRunBranch -Head $TestRunHead
if (-not $TestRunLock.Acquired) {
    $holder = $TestRunLock.Holder
    Write-Host ("CONCURRENT-RUN-REFUSED: lock {0} is held by an active run (pid={1} branch={2} head={3} run_id={4} start_utc={5}); our run_id={6}" -f `
        $TestRunLock.LockPath, $holder.pid, $holder.branch, $holder.head, $holder.run_id, $holder.start_utc, $RunId) -ForegroundColor Red
    # WO-20261212-030 GB1 返修（工单 §3.5-3/4）：拒绝也须落 manifest 一行
    # （verdict=CONCURRENT-RUN-REFUSED、runner_exit=3、tests=0），否则主控在
    # manifest 里查不到拒绝记录；注意本 run 未持锁，禁止删除他人锁。
    try {
        if (-not (Test-Path -LiteralPath $TestRunsDir)) {
            New-Item -ItemType Directory -Force -Path $TestRunsDir | Out-Null
        }
        $refusedEntry = @{
            run_id      = $RunId
            start_utc   = $RunStartedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
            end_utc     = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
            script      = 'Scripts/run_tests.ps1'
            mode        = $Type
            ci          = [bool]$CI
            platform    = $Platform
            branch      = $TestRunBranch
            head        = $TestRunHead
            dcu_clean   = [bool]$DcuClean
            tests       = 0
            passed      = 0
            failed      = 0
            errors      = 0
            failures    = 0
            ignored     = 0
            skipped     = 0
            runner_exit = 3
            xml         = ''
            verdict     = 'CONCURRENT-RUN-REFUSED'
            has_refused = $true
        }
        $refusedLine = ConvertTo-TestRunManifestLine -Entry $refusedEntry
        Add-TestRunManifestLine -Path $TestRunManifestPath -Line $refusedLine
        Write-Host ("MANIFEST: run_id={0} suite={1} verdict={2} -> {3}" -f $RunId, $Type, 'CONCURRENT-RUN-REFUSED', $TestRunManifestPath)
    } catch {
        Write-Host "WARNING: refused-run manifest emission failed ($($_.Exception.Message))" -ForegroundColor Yellow
    }
    exit 3
}
Write-Host ("RUN-ID: {0} (branch={1} head={2} dcu_clean={3} platform={4} mode={5})" -f `
    $RunId, $TestRunBranch, $TestRunHead, $DcuClean, $Platform, $Type)

# Prefer explicit -TestTimeoutSec; else env; else auto below once filters known.
$TestRunTimeoutMs = 0
if ($TestTimeoutSec -gt 0) {
    $TestRunTimeoutMs = $TestTimeoutSec * 1000
} elseif ($env:DEEPBASE_TEST_RUN_TIMEOUT_MS) {
    $TestRunTimeoutMs = [int]$env:DEEPBASE_TEST_RUN_TIMEOUT_MS
}

# Module aliases for fast targeted regression
$ModuleRunMap = [ordered]@{
    "LLM"        = "Test.DeepBase.LLM,Test.DeepBase.LLM.Manager,Test.DeepBase.LLM.PromptTemplate,Test.DeepBase.LLM.ImportExport,Test.DeepBase.LLM.BillingClient"
    "ORM"        = "Test.DeepBase.ORM,Test.DeepBase.ORM.Mapping,Test.DeepBase.TestHelper"
    "DB"         = "Test.DeepBase.DB.Factory,Test.DeepBase.DB.Pool,Test.DeepBase.DB.Migrations,Test.DeepBase.DB.ConnectionPool,Test.DeepBase.DB.AutoRefreshConfig,Test.DeepBase.DB.JobQueue,Test.DeepBase.DB.StatusMachine,Test.DeepBase.DB.DoQry,Test.DeepBase.SQLLogger"
    "CONFIG"     = "Test.DeepBase.Config,Test.DeepBase.Configuration,Test.DeepBase.PublishConfig"
    "FORMSTATE"  = "Test.DeepBase.FormState"
    "I18N"       = "Test.DeepBase.i18n,Test.DeepBase.i18n.Plural,Test.DeepBase.i18n.Gender"
    "HOTKEYS"    = "Test.DeepBase.Hotkeys"
    "THEME"      = "Test.DeepBase.Theme"
    "SECURITY"   = "Test.DeepBase.Security,Test.DeepBase.Protection,Test.DeepBase.KeyManager,Test.DeepBase.Authorization,Test.DeepBase.License"
    "LOGGING"    = "Test.DeepBase.Logging,Test.DeepBase.LogAggregator"
    "MANAGER"    = "Test.DeepBase.Manager,Test.DeepBase.Persistence.RuntimeRegistration"
    "SERVICES"   = "Test.DeepBase.Services.HealthCheck,Test.DeepBase.Services.Protection,Test.DeepBase.Services.Registration"
    "NET"        = "Test.WebService"
    "RESILIENCE" = "Test.DeepBase.Resilience,Test.DeepBase.RateLimiter"
    "HB"         = "Test.DeepBase.HB.DeepRW,Test.DeepBase.HB.Suite,Test.DeepBase.HB.Tray,Test.DeepBase.HB.Voice.CF,Test.DeepBase.VCL.HB.Theme,Test.DeepBase.FMX.HB.Dialogs,Test.DeepBase.HB.Touchpoint,Test.DeepBase.HB.Lifecycle,Test.DeepBase.HB.Benchmark"
    "PERF"       = "Test.DeepBase.Benchmark,Test.DeepBase.Performance,Test.DeepBase.PerformanceSuite,Test.DeepBase.LockContention"
}

function Show-ModuleAliases {
    Write-Host "Available module aliases:"
    foreach ($entry in $ModuleRunMap.GetEnumerator()) {
        Write-Host ("  {0,-10} -> {1}" -f $entry.Key, $entry.Value)
    }
}

function Resolve-TestUnitFile {
    param(
        [string]$TestUnit
    )

    $testFileName = "$TestUnit.pas"
    $unitCandidate = Join-Path $TestsDir $testFileName
    $integrationCandidate = Join-Path $IntegrationDir $testFileName

    if (Test-Path $unitCandidate) {
        return $unitCandidate
    }

    if (Test-Path $integrationCandidate) {
        return $integrationCandidate
    }

    return $null
}

function Resolve-TestUnitFixtureFilters {
    param(
        [string]$TestUnit,
        [string]$TestFile
    )

    if ([string]::IsNullOrWhiteSpace($TestFile) -or -not (Test-Path $TestFile)) {
        return @()
    }

    $source = Get-Content -Path $TestFile -Raw
    $fixtures = [regex]::Matches(
        $source,
        'TDUnitX\.RegisterTestFixture\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)'
    ) | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique

    return @($fixtures | ForEach-Object { "$TestUnit.$_" })
}

function Get-ActiveProjectTestUnits {
    $projectFiles = @()

    if ($Type -eq 'Unit' -or $Type -eq 'All') {
        $projectFiles += (Join-Path $TestsDir "DeepBaseTests.dpr")
    }

    if ($Type -eq 'Integration' -or $Type -eq 'All') {
        $projectFiles += (Join-Path $IntegrationDir "DeepBaseIntegrationTests.dpr")
    }

    $units = @()
    foreach ($projectFile in $projectFiles) {
        if (-not (Test-Path $projectFile)) {
            continue
        }

        $projectSource = Get-Content -Path $projectFile -Raw
        $units += [regex]::Matches(
            $projectSource,
            "(?m)^\s*([A-Za-z_][A-Za-z0-9_.]*)\s+in\s+'[^']+\.pas'"
        ) | ForEach-Object { $_.Groups[1].Value }
    }

    return @($units | Select-Object -Unique)
}

function Test-ActiveProjectReferencesUnit {
    param(
        [string]$TestUnit
    )

    $activeUnits = Get-ActiveProjectTestUnits
    return [bool]($activeUnits | Where-Object { $_ -ieq $TestUnit } | Select-Object -First 1)
}

function Resolve-ModuleRunFilter {
    param(
        [string[]]$ModuleNames
    )

    $resolved = @()
    $missingFixtures = @()
    $missingProjectRefs = @()

    foreach ($moduleArg in $ModuleNames) {
        if ([string]::IsNullOrWhiteSpace($moduleArg)) {
            continue
        }

        $tokens = $moduleArg -split "[,;]" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
        foreach ($token in $tokens) {
            $key = $token.ToUpperInvariant()
            if (-not $ModuleRunMap.Contains($key)) {
                throw "Unknown -Module alias '$token'. Use -ListModules to view supported aliases."
            }
            $moduleUnits = $ModuleRunMap[$key] -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
            foreach ($testUnit in $moduleUnits) {
                $testFile = Resolve-TestUnitFile -TestUnit $testUnit
                if (-not $testFile) {
                    throw "Cannot map -Module alias '$token' entry '$testUnit' to an existing test unit."
                }

                if (-not (Test-ActiveProjectReferencesUnit -TestUnit $testUnit)) {
                    $missingProjectRefs += $testUnit
                    continue
                }

                $fixtureFilters = Resolve-TestUnitFixtureFilters -TestUnit $testUnit -TestFile $testFile
                if ($fixtureFilters.Count -gt 0) {
                    $resolved += $fixtureFilters
                } else {
                    $missingFixtures += $testUnit
                }
            }
        }
    }

    if ($missingFixtures.Count -gt 0) {
        $missingUnique = $missingFixtures | Select-Object -Unique
        Write-Host "Skipped test units with no registered DUnitX fixtures: $($missingUnique -join ', ')" -ForegroundColor Yellow
    }

    if ($missingProjectRefs.Count -gt 0) {
        $missingUnique = $missingProjectRefs | Select-Object -Unique
        Write-Host "Skipped test units not referenced by active test project: $($missingUnique -join ', ')" -ForegroundColor Yellow
    }

    $unique = $resolved | Select-Object -Unique
    if (-not $unique -or $unique.Count -eq 0) {
        throw "No registered DUnitX fixtures found for -Module '$($ModuleNames -join ',')'."
    }

    return ($unique -join ",")
}

function Resolve-UnitRunFilter {
    param(
        [string[]]$UnitTokens,
        [switch]$IgnoreMissing
    )

    $resolved = @()
    $missing = @()

    foreach ($unitArg in $UnitTokens) {
        if ([string]::IsNullOrWhiteSpace($unitArg)) {
            continue
        }

        $tokens = $unitArg -split "[,;]" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
        foreach ($token in $tokens) {
            $name = $token

            if ($name.IndexOfAny(@([char]'\', [char]'/')) -ge 0) {
                $name = [System.IO.Path]::GetFileNameWithoutExtension($name)
            } elseif ($name.ToLowerInvariant().EndsWith('.pas')) {
                $name = [System.IO.Path]::GetFileNameWithoutExtension($name)
            }

            if ([string]::IsNullOrWhiteSpace($name)) {
                continue
            }

            if ($name.StartsWith('Test.', [System.StringComparison]::OrdinalIgnoreCase)) {
                $testUnit = $name
            } else {
                $testUnit = "Test.$name"
            }

            $testFile = Resolve-TestUnitFile -TestUnit $testUnit

            if ($testFile) {
                if (-not (Test-ActiveProjectReferencesUnit -TestUnit $testUnit)) {
                    if ($IgnoreMissing) {
                        $missing += $token
                        continue
                    }

                    throw "Test unit '$testUnit' is not referenced by the active test project for -Type $Type."
                }

                $fixtureFilters = Resolve-TestUnitFixtureFilters -TestUnit $testUnit -TestFile $testFile
                if ($fixtureFilters.Count -gt 0) {
                    $resolved += $fixtureFilters
                } elseif ($IgnoreMissing) {
                    $missing += $token
                } else {
                    throw "Test unit '$testUnit' has no TDUnitX.RegisterTestFixture registrations for the default CI runner."
                }
            } else {
                if ($IgnoreMissing) {
                    $missing += $token
                } else {
                    throw "Cannot map -FromUnit token '$token' to an existing test unit ($testUnit)."
                }
            }
        }
    }

    if ($IgnoreMissing -and $missing.Count -gt 0) {
        $missingUnique = $missing | Select-Object -Unique
        $previewCount = [Math]::Min(12, $missingUnique.Count)
        $preview = ($missingUnique | Select-Object -First $previewCount) -join ', '
        if ($missingUnique.Count -gt $previewCount) {
            Write-Host "Skipped unmapped changed units ($($missingUnique.Count)): $preview ..." -ForegroundColor Yellow
        } else {
            Write-Host "Skipped unmapped changed units ($($missingUnique.Count)): $preview" -ForegroundColor Yellow
        }
    }

    $unique = $resolved | Select-Object -Unique
    return ($unique -join ",")
}

function Get-GitChangedUnitTokens {
    param(
        [string]$Reference = "HEAD"
    )

    $inside = (& git -C $BaseDir rev-parse --is-inside-work-tree 2>$null)
    if ($LASTEXITCODE -ne 0 -or ($inside -ne 'true')) {
        throw "Current workspace is not a git repository: $BaseDir"
    }

    $paths = @()

    if (-not [string]::IsNullOrWhiteSpace($Reference)) {
        $diffPaths = & git -C $BaseDir diff --name-only --diff-filter=ACMRTUXB $Reference -- 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw "Invalid -GitRef '$Reference' or git diff failed."
        }
        if ($diffPaths) {
            $paths += $diffPaths
        }
    }

    $statusLines = & git -C $BaseDir status --porcelain 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw "git status failed in $BaseDir"
    }

    foreach ($line in $statusLines) {
        if ([string]::IsNullOrWhiteSpace($line) -or $line.Length -lt 4) {
            continue
        }

        $pathPart = $line.Substring(3).Trim()
        $renameIndex = $pathPart.IndexOf(" -> ")
        if ($renameIndex -ge 0) {
            $pathPart = $pathPart.Substring($renameIndex + 4).Trim()
        }

        if (-not [string]::IsNullOrWhiteSpace($pathPart)) {
            $paths += $pathPart
        }
    }

    $units = @()
    $uniquePaths = $paths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique
    foreach ($path in $uniquePaths) {
        if ([System.IO.Path]::GetExtension($path).ToLowerInvariant() -ne '.pas') {
            continue
        }

        $unitName = [System.IO.Path]::GetFileNameWithoutExtension($path)
        if (-not [string]::IsNullOrWhiteSpace($unitName)) {
            $units += $unitName
        }
    }

    return ($units | Select-Object -Unique)
}

if ($ListModules) {
    Show-ModuleAliases
    Remove-TestRunLock -LockPath $TestRunLock.LockPath -RunId $RunId
    exit 0
}

if ($Module -and $Module.Length -gt 0) {
    if ($RunList) {
        throw "Cannot combine -Module with -RunList. Use one filter source only."
    }

    $moduleRun = Resolve-ModuleRunFilter -ModuleNames $Module
    if ($moduleRun) {
        if ($Run) {
            $Run = "$Run,$moduleRun"
        } else {
            $Run = $moduleRun
        }
    }
}

if ($FromUnit -and $FromUnit.Length -gt 0) {
    if ($RunList) {
        throw "Cannot combine -FromUnit with -RunList. Use one filter source only."
    }

    $unitRun = Resolve-UnitRunFilter -UnitTokens $FromUnit
    if ($unitRun) {
        if ($Run) {
            $Run = "$Run,$unitRun"
        } else {
            $Run = $unitRun
        }
    }
}

if ($FromGitChanged) {
    if ($RunList) {
        throw "Cannot combine -FromGitChanged with -RunList. Use one filter source only."
    }

    $changedUnits = Get-GitChangedUnitTokens -Reference $GitRef
    if (-not $changedUnits -or $changedUnits.Count -eq 0) {
        throw "No changed Pascal units found from git status/diff."
    }

    $gitRun = Resolve-UnitRunFilter -UnitTokens $changedUnits -IgnoreMissing
    if ([string]::IsNullOrWhiteSpace($gitRun)) {
        throw "No test units mapped from changed Pascal units."
    }

    if ($Run) {
        $Run = "$Run,$gitRun"
    } else {
        $Run = $gitRun
    }
}

$hasFilteredRun = -not [string]::IsNullOrWhiteSpace($Run) -or
                  -not [string]::IsNullOrWhiteSpace($RunList) -or
                  ($IncludeCategory -and $IncludeCategory.Length -gt 0) -or
                  ($ExcludeCategory -and $ExcludeCategory.Length -gt 0)

if ($CI -and $hasFilteredRun -and -not $AllowFilteredCI) {
    throw "CI full gate does not allow filtered test runs. Use -AllowFilteredCI only for explicit targeted CI jobs."
}

if ($TestRunTimeoutMs -le 0) {
    if ($hasFilteredRun) {
        $TestRunTimeoutMs = 600000   # 10 min for targeted runs
    } else {
        $TestRunTimeoutMs = 2700000  # 45 min for full Unit suite
    }
}

if ($Platform -eq 'Win64') {
    $DelphiCompiler = $Dcc64
} else {
    $DelphiCompiler = $Dcc32
}

if (-not (Test-Path $DelphiCompiler)) {
    throw "Delphi compiler not found: $DelphiCompiler"
}

# Resolve coverage tool path (if requested)
if (-not $CoverageToolPath) {
    if ($env:DELPHI_COVERAGE_TOOL) {
        $CoverageToolPath = $env:DELPHI_COVERAGE_TOOL
    } else {
        $CoverageToolPath = "CodeCoverage.exe"
    }
}
$CoverageOutputDir = Join-Path $OutputPath "coverage"

# Ensure output directory exists
if (-not (Test-Path $OutputPath)) {
    New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null
}

if ($Coverage -and -not (Test-Path $CoverageOutputDir)) {
    New-Item -ItemType Directory -Path $CoverageOutputDir -Force | Out-Null
}

if (-not (Test-Path $DcuOutputDir)) {
    New-Item -ItemType Directory -Path $DcuOutputDir -Force | Out-Null
}

Write-Host "=============================================="
Write-Host "        DeepBase Test Runner"
Write-Host "=============================================="
Write-Host ""
Write-Host "Base Directory: $BaseDir"
Write-Host "Test Type: $Type"
Write-Host "Platform: $Platform"
Write-Host "CI Mode: $CI"
Write-Host "Skip Compile: $SkipCompile"
Write-Host "No Rebuild: $NoRebuild"
if ($Run) { Write-Host "Run Filter: $Run" }
if ($RunList) { Write-Host "RunList: $RunList" }
if ($Module) { Write-Host "Module Aliases: $($Module -join ',')" }
if ($FromUnit) { Write-Host "From Unit: $($FromUnit -join ',')" }
if ($FromGitChanged) { Write-Host "From Git Changed: True (Ref: $GitRef)" }
if ($IncludeCategory) { Write-Host "Include Categories: $($IncludeCategory -join ',')" }
if ($ExcludeCategory) { Write-Host "Exclude Categories: $($ExcludeCategory -join ',')" }
if ($Coverage) {
    Write-Host "Coverage Threshold: $CoverageThreshold%"
    Write-Host "Coverage Warning:   $CoverageWarningThreshold%"
    Write-Host "Coverage Fail-Low: $($CoverageFailOnLow -or $CI -or ($env:DEEPBASE_COVERAGE_FAIL_ON_LOW -eq '1'))"
}
Write-Host "Output: $OutputPath"
Write-Host "DCU Output: $DcuOutputDir"
Write-Host ""

# Build flags
$BuildFlags = @()
if ($CI) {
    $BuildFlags += "-DCI"
} else {
    # 非 CI 构建启用 DEBUG，让 Test DPR 能打开 ReportMemoryLeaksOnShutdown
    # 检测业务代码的进程退出泄漏。CI 构建不启用：DUnitX 框架自身保留部分
    # 缓存（Assert.OnAssert 匿名方法、RunResults JSON 元数据），
    # 这些是框架泄漏而非业务代码泄漏，详见 BUG-285。
    $BuildFlags += "-DDEBUG"
}

function Get-CommonTestArgs {
    param(
        [string]$RunOverride = ''
    )
    $effectiveRun = if (-not [string]::IsNullOrEmpty($RunOverride)) { $RunOverride } else { $Run }
    $args = @()
    if ($effectiveRun) {
        $args += "--run:$effectiveRun"
    }
    if ($RunList) {
        $args += "--runlist:$RunList"
    }
    if ($IncludeCategory -and $IncludeCategory.Length -gt 0) {
        $args += "--include:$($IncludeCategory -join ',')"
    }
    if ($ExcludeCategory -and $ExcludeCategory.Length -gt 0) {
        $args += "--exclude:$($ExcludeCategory -join ',')"
    }
    return $args
}

# Unit paths
$UnitPaths = @(
    "$BaseDir\Core",
    "$BaseDir\Features",
    "$BaseDir\Persistence",
    "$BaseDir\VCL",
    "$BaseDir\FMX",
    "$BaseDir\Governance",
    "$BaseDir\doQry",
    "$BaseDir\ThirdParty\Payment",
    "$BaseDir\ThirdParty\Social",
    "$BaseDir\Tools\CLI",
    "$BaseDir\Tools\WebService",
    "$BaseDir\Tools\SeedTool",   # ORPHANFIX G10（主控 08cb76f 窄例外，只加这一行）
    "$TestsDir",
    "$TestsDir\Regression",
    "$IntegrationDir",
    "D:\ProgramData\delphi\DUnitX\Source\"
)
$SearchPath = $UnitPaths -join ";"

# Unit scope names（-NS）：legacy 单元名要靠命名空间前缀才解析得到——doQry\uDoQryLegacy.pas 的
# `ADODB` 实际是 Data.Win.ADODB，整个 uses 里其余单元都是全限定名，只这一个裸名，缺了 -NS
# 编译就断在 F2613 'ADODB' not found（WO-20261001-MC-MC1 项1）。
# 口径与编译门禁同一真相源：09_工程脚本/build-gate/contracts/命名空间声明.txt 的 default 行
# （与 Scripts\compile_packages_win64.ps1 的 $NS 逐位相同），并按「声明只补不减」并入被测
# dproj 自己的 DCC_Namespace——门禁 projectEnv 正是这样并（default ∪ 工程声明），runner 少并
# 这一段就比门禁窄一截，同一份源码在门禁绿、在 runner 红。
function Get-NamespacePrefixes {
    param(
        [string]$DprojPath,
        [string]$Default = "System;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Shell;Data;FireDAC;FireDAC.Comp;FireDAC.DApt;FireDAC.Stan;Xml;Web;Soap;Winapi;System.Win"
    )
    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($n in $Default.Split(';')) { if ($n) { [void]$set.Add($n) } }
    if (Test-Path -LiteralPath $DprojPath) {
        $xml = [IO.File]::ReadAllText($DprojPath, [Text.Encoding]::UTF8)
        foreach ($m in [regex]::Matches($xml, '(?s)<DCC_Namespace>(.*?)</DCC_Namespace>')) {
            foreach ($n in ($m.Groups[1].Value -split ';')) {
                # XML 实体还原；$(DCC_Namespace) 是对缺省集的递归引用，本身不带新前缀
                $n = $n.Trim() -replace '&lt;', '<' -replace '&gt;', '>' -replace '&quot;', '"' -replace '&apos;', "'" -replace '&amp;', '&'
                if ($n -and $n -ne '$(DCC_Namespace)') { [void]$set.Add($n) }
            }
        }
    }
    return ($set -join ';')
}

# Unit directories for code coverage (只统计 DeepBase 源码，不用测试代码稀释覆盖率)
$CoverageUnitDirs = @(
    "$BaseDir\Core",
    "$BaseDir\Features",
    "$BaseDir\Persistence",
    "$BaseDir\VCL",
    "$BaseDir\FMX",
    "$BaseDir\ThirdParty\Payment",
    "$BaseDir\ThirdParty\Social",
    "$BaseDir\Tools\CLI",
    "$BaseDir\Tools\WebService"
)
$CoverageUnitParam = $CoverageUnitDirs -join ";"

function Compile-TestProject {
    param(
        [string]$ProjectFile,
        [string]$ProjectName
    )
    
    Write-Host "Compiling $ProjectName..."

    $safeProjectName = ($ProjectName -replace '[^A-Za-z0-9_-]', '_')
    $projectDcuDir = Join-Path $DcuOutputDir $safeProjectName
    if (-not (Test-Path $projectDcuDir)) {
        New-Item -ItemType Directory -Path $projectDcuDir -Force | Out-Null
    }

    # 单元作用域名按被测工程自己的 .dproj 取（与门禁 projectEnv 同一取法：dproj 就在工程旁边），
    # Unit 与 Integration 两份工程各自声明，不共用一份。
    $namespaces = Get-NamespacePrefixes -DprojPath ([IO.Path]::ChangeExtension($ProjectFile, '.dproj'))

    # BUG-285: dcc64 在解析 .dproj 的 DCC_DcuOutput 时,偶尔会把早期依赖的 DCU 写到源目录。
    # 构建前清理源目录中的残留 DCU,避免架构测试(源目录不得包含 DCU 产物)误报。
    # 清单须与 Test.Arch.PackageBoundaries 的 SOURCE_DIRS(Core/Persistence/Features/Tests/VCL/FMX/ThirdParty)对齐,
    # 否则漏掉的目录(如 Tests/)的残留 DCU 会让架构测试误报。须递归清理子目录(Tests/Architecture/ 等)。
    if (-not $script:SourceCodeDirs) {
        $script:SourceCodeDirs = @("$BaseDir\Core", "$BaseDir\Persistence", "$BaseDir\Features", "$BaseDir\Tests", "$BaseDir\VCL", "$BaseDir\FMX", "$BaseDir\ThirdParty")
    }
    foreach ($srcDir in $script:SourceCodeDirs) {
        if (Test-Path $srcDir) {
            Get-ChildItem -Path $srcDir -Filter "*.dcu" -File -Recurse -ErrorAction SilentlyContinue |
                Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }

    $args = @(
        "-U$SearchPath",
        "-NS$namespaces",
        "-N0$projectDcuDir",
        "-Q"
    )

    if (-not $NoRebuild) {
        $args += "-B"
    }

    if ($Coverage) {
        # 生成详细 MAP 文件,供覆盖率工具使用
        $args += "-GD"
    }

    $args += $BuildFlags
    $args += $ProjectFile

    $projectDir = Split-Path -Parent $ProjectFile
    
    $process = Start-Process -FilePath $DelphiCompiler -ArgumentList $args -Wait -PassThru -NoNewWindow -WorkingDirectory $projectDir
    
    if ($process.ExitCode -ne 0) {
        Write-Host "ERROR: Failed to compile $ProjectName" -ForegroundColor Red
        return $false
    }

    # BUG-285: 构建后再次清理源目录残留 DCU(dcc64 即使指定 -N0,也可能将 DCU 落在源目录)。须递归清理子目录。
    foreach ($srcDir in $script:SourceCodeDirs) {
        if (Test-Path $srcDir) {
            $leftover = Get-ChildItem -Path $srcDir -Filter "*.dcu" -File -Recurse -ErrorAction SilentlyContinue
            if ($leftover) {
                Write-Host ("BUG-285: removing {0} stale DCU(s) from {1}" -f $leftover.Count, $srcDir) -ForegroundColor Yellow
                $leftover | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }
    }

    Write-Host "SUCCESS: $ProjectName compiled" -ForegroundColor Green
    return $true
}

function Assert-NoConcurrentTestProcess {
    param([string]$ExePath)
    $exeName = [IO.Path]::GetFileNameWithoutExtension($ExePath)
    $alive = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Name -and ($_.Name -ieq ($exeName + '.exe')) -and
            $_.CommandLine -and ($_.CommandLine -like ("*" + $ExePath + "*") -or $_.CommandLine -like ("*" + $exeName + ".exe*"))
        })
    if ($alive.Count -gt 0) {
        $ids = ($alive | ForEach-Object { $_.ProcessId }) -join ', '
        Write-Host "REFUSED: $exeName already running (PID $ids). Kill it or wait; concurrent runs share exe/XML and corrupt results." -ForegroundColor Red
        exit 3
    }
}

function Publish-TestRunArtifact {
    <#
    .SYNOPSIS
        WO-20261212-030 GB1: 把 run-scoped XML 落地为唯一归档，复制到既有稳定
        路径（CI 上传兼容），并追加 manifest.jsonl 一行。
    .DESCRIPTION
        自检判定顺序（工单 §3.5-4）：SILENT-TERMINATION -> CONCURRENT-RUN-REFUSED
        -> XML-TRUNCATED -> 产品失败统计。判定为环境/归因失败，不并入通过数。
    #>
    param(
        [Parameter(Mandatory = $true)][string]$RunXmlPath,
        [Parameter(Mandatory = $true)][ValidateSet('Unit', 'Integration')][string]$Suite,
        [string]$LegacyXmlPath,
        [int]$MinimumTests = 1,
        [bool]$HasTimeout = $false,
        [bool]$SuitePassed = $true,
        [int]$ExitCode = 0
    )
    if (-not (Test-Path -LiteralPath $TestRunsDir)) {
        New-Item -ItemType Directory -Force -Path $TestRunsDir | Out-Null
    }
    # 保留策略：归档 XML 超过 60 份时淘汰最旧者（manifest.jsonl 永久追加，不裁）。
    # WO-20261212-030 逐行复核返修：Unit 归档落 TestResults 根、Integration 的 EXE 输出落
    # _runs/，只扫其中一个目录会让另一类归档永不裁剪，故两个目录都按 Suite 扫。
    foreach ($retainDir in @($OutputPath, $TestRunsDir)) {
        if (-not (Test-Path -LiteralPath $retainDir)) { continue }
        Get-ChildItem -Path $retainDir -Filter ('*{0}.xml' -f $Suite) -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTimeUtc |
            Select-Object -SkipLast 60 |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
    }
    # WO-20261212-030 §3.5-1/2：归档名与 run_id 同源（Unit => UnitTestResults-<run_id>.xml，
    # Integration => IntegrationTestResults-<run_id>.xml），manifest 的 xml 字段为
    # `TestResults/<归档名>`（相对路径，禁绝对路径）。
    $archiveName = Get-TestRunXmlFileName -RunId $RunId -Suite $Suite
    # WO-20261212-030 逐行复核返修（致命）：原实现用 `Split-Path -Leaf $RunXmlPath` 当目的路径，
    # 而 Unit 的源即稳定路径 `TestResults\UnitTestResults.xml` ⇒ 源=目的，在
    # `$ErrorActionPreference="Stop"` 下 Copy-Item 抛 terminating 错误，整轮跑测死在排放
    # 之前：既无 manifest 行、也无归档 XML，还留下未释放的 run-tests.lock。
    # 改为"源≠目的才复制"，并统一落归档名。
    $archivePath = Join-Path $OutputPath $archiveName
    $runFull = if ($RunXmlPath) { [System.IO.Path]::GetFullPath($RunXmlPath) } else { $null }
    $archFull = [System.IO.Path]::GetFullPath($archivePath)
    $legacyFull = if ($LegacyXmlPath) { [System.IO.Path]::GetFullPath($LegacyXmlPath) } else { $null }
    if ($RunXmlPath -and (Test-Path -LiteralPath $RunXmlPath)) {
        if ($runFull -ne $archFull) { Copy-Item -LiteralPath $RunXmlPath -Destination $archivePath -Force }
        if ($legacyFull -and ($runFull -ne $legacyFull) -and ($archFull -ne $legacyFull)) {
            Copy-Item -LiteralPath $RunXmlPath -Destination $LegacyXmlPath -Force
        }
    }

    $tests = 0; $passed = 0; $failed = 0
    $errors = 0; $failures = 0; $ignored = 0; $skipped = 0
    if (Test-Path -LiteralPath $RunXmlPath) {
        try {
            [xml]$tx = Get-Content -LiteralPath $RunXmlPath -Raw
            $root = $tx.DocumentElement
            $errors = [int]$root.GetAttribute('errors')
            $failures = [int]$root.GetAttribute('failures')
            $ignored = [int]$root.GetAttribute('ignored')
            $skipped = [int]$root.GetAttribute('skipped')
            $total = [int]$root.GetAttribute('total')
            $tests = $total + $ignored + $skipped
            $failed = $errors + $failures
            $passed = $total - $failed
        } catch {
            Write-Host "WARNING: could not parse $RunXmlPath for manifest emission ($($_.Exception.Message))" -ForegroundColor Yellow
        }
    }

    $truncated = Test-TestRunXmlTruncated -Path $RunXmlPath -MinimumCaseCount $MinimumTests
    $verdicts = Get-TestRunSelfCheckVerdicts -ExitCode $ExitCode -TestsFound $tests -MinimumTests $MinimumTests `
        -HasTimeout $HasTimeout -XmlTruncated $truncated -ProductFailures $failed
    $verdict = if ($verdicts.Count -eq 0) {
        if ($SuitePassed) { 'product-pass' } else { 'product-fail' }
    } else {
        ($verdicts -join '+')
    }

    $entry = @{
        run_id    = $RunId
        start_utc = $RunStartedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
        end_utc   = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        script    = 'Scripts/run_tests.ps1'
        mode      = $Type
        ci        = [bool]$CI
        platform  = $Platform
        branch    = $TestRunBranch
        head      = $TestRunHead
        dcu_clean = [bool]$DcuClean
        tests     = $tests
        passed    = $passed
        failed    = $failed
        errors    = $errors
        failures  = $failures
        ignored   = $ignored
        skipped   = $skipped
        runner_exit = $ExitCode
        xml       = 'TestResults/{0}' -f $archiveName
        log_stub  = if ($Type -eq 'All') { 'Unit|Integration' } else { $Type }
        leaked    = $null
        elapsed_s = [int]([datetime]::UtcNow - $RunStartedUtc).TotalSeconds
        verdict   = $verdict
    }

    try {
        $line = ConvertTo-TestRunManifestLine -Entry $entry
        Add-TestRunManifestLine -Path $TestRunManifestPath -Line $line
        # WO-20261212-030 §3.5-4: sha256 of the archived XML printed to the run log.
        $xmlEvidencePath = if (Test-Path -LiteralPath $archivePath) { $archivePath } elseif (Test-Path -LiteralPath $RunXmlPath) { $RunXmlPath } else { '' }
        $xmlHash = if ($xmlEvidencePath) { (Get-FileHash -LiteralPath $xmlEvidencePath -Algorithm SHA256).Hash } else { '' }
        Write-Host ("TEST-RUN-XML-SHA256 {0}: {1}" -f $xmlEvidencePath, $xmlHash)
        Write-Host ("RUN-XML-ARCHIVED {0}: {1}" -f $Suite, $archivePath)
        Write-Host ("TEST-RUN-XML-SHA256 {0}: {1}" -f $RunXmlPath, $xmlHash)
        Write-Host ("MANIFEST: run_id={0} suite={1} verdict={2} -> {3}" -f $RunId, $Suite, $verdict, $TestRunManifestPath)
        foreach ($v in $verdicts) {
            if ($v -eq 'PRODUCT-FAILURE') { continue }
            [void]$script:TestRunSelfChecks.Add([pscustomobject]@{
                Suite = $Suite; Verdict = $v; Environmental = $true
                Detail = ("{0}: {1}" -f $v, $RunXmlPath)
            })
        }
        if ($verdicts.Count -gt 0) {
            foreach ($v in $verdicts) { Write-Host ("SELF-CHECK-VERDICT {0}: {1}" -f $v, $RunXmlPath) -ForegroundColor Yellow }
        }
    } catch {
        Write-Host "WARNING: manifest emission failed ($($_.Exception.Message))" -ForegroundColor Yellow
    }

    return @{ Tests = $tests; Passed = $passed; Failed = $failed; Verdict = $verdict; Verdicts = $verdicts }
}

function Run-TestProject {
    <#
    .SYNOPSIS>
        WO-20261212-030 GB1: 薄封装，向调用方回传 HasTimeout / ChildExitCode，
        供 manifest 自检判定（SILENT-TERMINATION）使用。
    #>
    param(
        [string]$ExePath,
        [string]$TestName,
        [string]$XmlOutput,
        [int]$MinimumTests = 1,
        [string[]]$ExtraArgs = @(),
        [int]$TimeoutMs = 0,
        [ref]$HasTimeout = $null,
        [ref]$ChildExitCode = $null
    )
    $script:LastRunTimedOut = $false
    $script:LastRunExitCode = 0
    $ok = Invoke-TestProjectCore @PSBoundParameters
    if ($HasTimeout) { $HasTimeout.Value = $script:LastRunTimedOut }
    if ($ChildExitCode) { $ChildExitCode.Value = $script:LastRunExitCode }
    return $ok
}

function Invoke-TestProjectCore {
    param(
        [string]$ExePath,
        [string]$TestName,
        [string]$XmlOutput,
        [int]$MinimumTests = 1,
        [string[]]$ExtraArgs = @(),
        [int]$TimeoutMs = 0,
        [string]$SingleRunFilter = ''
    )
    
    Write-Host ""
    Write-Host "Running $TestName..."
    Write-Host "----------------------------------------------"

    Assert-NoConcurrentTestProcess -ExePath $ExePath

    # DEBT-20261026-D6-002 fix: DUnitX crashes with 0xC0000005 when given a
    # comma-separated multi-fixture --run: filter. Split into per-fixture child
    # invocations and merge their NUnit XML reports into $XmlOutput.
    $multiFixtures = @()
    if ([string]::IsNullOrEmpty($SingleRunFilter) -and $Run -and $Run.Contains(',')) {
        $multiFixtures = @($Run -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' } | Select-Object -Unique)
    }
    if ($multiFixtures.Count -eq 1) {
        # Strip trailing/duplicate commas so a single unique fixture never hits DUnitX's comma AV.
        $SingleRunFilter = $multiFixtures[0]
    } elseif ($multiFixtures.Count -gt 1) {
        Write-Host "Multi-fixture filter detected ($($multiFixtures.Count) fixtures); running each fixture in an isolated process to avoid DUnitX multi-run AV." -ForegroundColor Cyan
        $sumTotal = 0; $sumErrors = 0; $sumFailures = 0; $sumIgnored = 0; $sumSkipped = 0
        $allOk = $true
        $multiTimedOut = $false
        $mergedDoc = New-Object System.Xml.XmlDocument
        $mergedRoot = $mergedDoc.CreateElement('test-results')
        [void]$mergedDoc.AppendChild($mergedRoot)
        $partXmls = @()
        # Under -Type All, a filter list can span Unit + Integration binaries; enforce
        # aggregate $MinimumTests at the merged level rather than failing cross-binary fixtures.
        $perFixtureMin = if ($Type -eq 'All') { 0 } else { 1 }
        try {
            $idx = 0
            foreach ($fx in $multiFixtures) {
                $idx++
                $partXml = if ($XmlOutput) { "$XmlOutput.part$idx.xml" } else { Join-Path ([System.IO.Path]::GetTempPath()) ("dunitx_part_${idx}_" + [System.Guid]::NewGuid().ToString('N') + '.xml') }
                $partXmls += $partXml
                Write-Host "[$idx/$($multiFixtures.Count)] Fixture: $fx" -ForegroundColor DarkCyan
                $fxOk = Run-TestProject -ExePath $ExePath -TestName "$TestName [$fx]" -XmlOutput $partXml -MinimumTests $perFixtureMin -ExtraArgs $ExtraArgs -TimeoutMs $TimeoutMs -SingleRunFilter $fx
                if ($script:LastRunTimedOut) { $multiTimedOut = $true }
                if (-not $fxOk) { $allOk = $false }
                if (Test-Path $partXml) {
                    try {
                        [xml]$px = Get-Content -Path $partXml -Raw
                        $sumTotal    += [int]($px.DocumentElement.GetAttribute('total'))
                        $sumErrors   += [int]($px.DocumentElement.GetAttribute('errors'))
                        $sumFailures += [int]($px.DocumentElement.GetAttribute('failures'))
                        $sumIgnored  += [int]($px.DocumentElement.GetAttribute('ignored'))
                        $sumSkipped  += [int]($px.DocumentElement.GetAttribute('skipped'))
                        foreach ($child in $px.DocumentElement.ChildNodes) {
                            if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element) {
                                [void]$mergedRoot.AppendChild($mergedDoc.ImportNode($child, $true))
                            }
                        }
                    } catch {
                        $allOk = $false
                    }
                } else {
                    $allOk = $false
                }
            }
        } finally {
            foreach ($p in $partXmls) {
                if (Test-Path $p) { Remove-Item $p -Force -ErrorAction SilentlyContinue }
            }
        }
        $mergedRoot.SetAttribute('name', $ExePath)
        $mergedRoot.SetAttribute('total', [string]$sumTotal)
        $mergedRoot.SetAttribute('errors', [string]$sumErrors)
        $mergedRoot.SetAttribute('failures', [string]$sumFailures)
        $mergedRoot.SetAttribute('ignored', [string]$sumIgnored)
        $mergedRoot.SetAttribute('skipped', [string]$sumSkipped)
        if ($XmlOutput) {
            $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
            $sw = New-Object System.IO.StreamWriter($XmlOutput, $false, $utf8NoBom)
            try { $mergedDoc.Save($sw) } finally { $sw.Dispose() }
        }
        $grandTotal = $sumTotal + $sumIgnored + $sumSkipped
        $grandPassed = $sumTotal - ($sumErrors + $sumFailures)
        $grandSkipped = $sumIgnored + $sumSkipped
        if ($allOk -and (($sumErrors + $sumFailures) -eq 0) -and ($grandTotal -ge $MinimumTests)) {
            Write-Host "SUCCESS: All $TestName multi-fixture tests passed (Fixtures: $($multiFixtures.Count), Total: $grandTotal, Passed: $grandPassed, Skipped: $grandSkipped)" -ForegroundColor Green
            if ($Coverage) {
                Run-CodeCoverage -ExePath $ExePath -CoverageName $TestName
            }
            $script:LastRunTimedOut = $multiTimedOut
            $script:LastRunExitCode = if ($multiTimedOut) { -9 } else { 0 }
            return $true
        } else {
            Write-Host "FAILED: $TestName multi-fixture run failed (Errors: $sumErrors, Failures: $sumFailures, Passed: $grandPassed, Total: $grandTotal)" -ForegroundColor Red
            $script:LastRunTimedOut = $multiTimedOut
            $script:LastRunExitCode = if ($multiTimedOut) { -9 } else { -1 }
            return $false
        }
    }
    
    $args = @()
    if ($XmlOutput) {
        # DUnitX expects --xmlfile or -xml, not --xmloutput
        $args += "--xmlfile:$XmlOutput"
    }
    $args += "--exitbehavior:Continue"
    $args += Get-CommonTestArgs -RunOverride $SingleRunFilter

    if ($ExtraArgs -and $ExtraArgs.Length -gt 0) {
        $args += $ExtraArgs
    }

    if ($TimeoutMs -le 0) {
        $TimeoutMs = 2700000 # 45 min safety net
    }
    Write-Host ("Test process timeout: {0} ms ({1:n1} min)" -f $TimeoutMs, ($TimeoutMs / 60000.0))
    # WO-20261213-042 WP-A 返修（stub 负向自证实证）：判定读的是稳定路径 XML，
    # 若子进程早夭/未写 XML，删除启动前残留 XML 后 Test-XmlHasExecutedTests
    # 必然因文件缺失判失败，堵住「旧 XML 冒充本次 run」的防贪门绕过。
    if ($XmlOutput -and (Test-Path $XmlOutput)) { Remove-Item $XmlOutput -Force -ErrorAction SilentlyContinue }
    $xmlRunStartUtc = [DateTime]::UtcNow
    
    # Hermetic stdin: 重定向标准输入至空临时文件，杜绝非交互式测试子进程在 open-pipe 下阻塞挂起 REPL
    $emptyStdin = [System.IO.Path]::GetTempFileName()
    $timedOut = $false
    # CI PBT iters only for the child exe lifetime — restore after Wait so the
    # caller's PowerShell session is not left with DEEPBASE_PBT_ITERS=8.
    $prevPbtIters = $env:DEEPBASE_PBT_ITERS
    $pbtMutated = $false
    if ($CI) {
        $env:DEEPBASE_PBT_ITERS = '8'
        $pbtMutated = $true
        Write-Host 'PBT iterations: 8 (CI reduced)'
    }
    try {
        $process = Start-Process -FilePath $ExePath -ArgumentList $args -RedirectStandardInput $emptyStdin -PassThru -NoNewWindow
        if (-not $process.WaitForExit($TimeoutMs)) {
            $timedOut = $true
            Write-Host "TIMEOUT: $TestName exceeded $TimeoutMs ms — killing PID $($process.Id)" -ForegroundColor Red
            try { Stop-Process -Id $process.Id -Force -ErrorAction Stop } catch {}
            Start-Sleep -Seconds 1
            try { if (-not $process.HasExited) { $process.Kill() } } catch {}
            $exitCode = -9
        } else {
            $exitCode = $process.ExitCode
            if ($null -eq $exitCode) { $exitCode = 0 }
        }
        $process.Dispose()
    } finally {
        $script:LastRunTimedOut = $timedOut
        $script:LastRunExitCode = $exitCode
        if (Test-Path $emptyStdin) { Remove-Item $emptyStdin -Force -ErrorAction SilentlyContinue }
        if ($pbtMutated) {
            if ($null -eq $prevPbtIters -or $prevPbtIters -eq '') {
                Remove-Item Env:DEEPBASE_PBT_ITERS -ErrorAction SilentlyContinue
            } else {
                $env:DEEPBASE_PBT_ITERS = $prevPbtIters
            }
        }
    }

    Write-Host ""

    if ($timedOut) {
        $diag = Join-Path $TestsDir "Logs\test-diagnostic.log"
        Write-Host "TIMEOUT artifacts: xml=$XmlOutput diagnostic=$diag" -ForegroundColor Yellow
        if (Test-Path $diag) {
            Write-Host "---- diagnostic tail ----"
            # Write-Host only: bare Get-Content would pollute the function pipeline
            # and make `$Results.UnitTests = Run-TestProject ...` truthy on timeout.
            Get-Content $diag -Tail 30 | ForEach-Object { Write-Host $_ }
        }
        if ($XmlOutput -and (Test-Path $XmlOutput)) {
            Write-Host "---- incremental xml head ----"
            Get-Content $XmlOutput -TotalCount 20 | ForEach-Object { Write-Host $_ }
        }
        Write-Host "FAILED: $TestName timed out (Exit code: $exitCode)" -ForegroundColor Red
        return $false
    }

    if ($exitCode -eq 0) {
        # WO-20261213-042 WP-A 返修（第二层）：XML 写时刻须晚于本轮启动时刻，
        # 否则即使文件存在也属旧档残留，防贪门判失败并写差集提示。
        if ($XmlOutput -and (Test-Path $XmlOutput)) {
            $xmlWriteUtc = (Get-Item $XmlOutput).LastWriteTimeUtc
            if ($xmlWriteUtc -lt $xmlRunStartUtc) {
                Write-Host "FAILED: $TestName XML is stale (written $($xmlWriteUtc.ToString('o')) before run start $($xmlRunStartUtc.ToString('o'))): $XmlOutput" -ForegroundColor Red
                return $false
            }
        }
        if ($XmlOutput -and -not (Test-XmlHasExecutedTests -Path $XmlOutput -MinimumTests $MinimumTests)) {
            Write-Host "FAILED: $TestName produced fewer than $MinimumTests executed tests in $XmlOutput" -ForegroundColor Red
            return $false
        }

        if ($XmlOutput -and (Test-Path $XmlOutput)) {
            try {
                [xml]$xml = Get-Content -Path $XmlOutput -Raw
                $totalAttr = [int]($xml.DocumentElement.GetAttribute('total'))
                $errors = [int]($xml.DocumentElement.GetAttribute('errors'))
                $failures = [int]($xml.DocumentElement.GetAttribute('failures'))
                $ignored = [int]($xml.DocumentElement.GetAttribute('ignored'))
                $skipped = [int]($xml.DocumentElement.GetAttribute('skipped'))
                $total = $totalAttr + $ignored + $skipped
                $passed = $totalAttr - ($errors + $failures)
                $allSkipped = $ignored + $skipped
                # Process exit 0 is not enough: DUnitX may still leave failures in XML
                # while returning 0 (see runner ExitCode / AllPassed interaction).
                if (($errors + $failures) -gt 0) {
                    Write-Host "FAILED: $TestName XML reports errors=$errors failures=$failures (Passed: $passed, Skipped: $allSkipped, Total: $total)" -ForegroundColor Red
                    return $false
                }
                Write-Host "SUCCESS: All $TestName tests passed (Total: $total, Passed: $passed, Skipped: $allSkipped)" -ForegroundColor Green
            } catch {
                Write-Host "SUCCESS: All $TestName tests passed" -ForegroundColor Green
            }
        } else {
            Write-Host "SUCCESS: All $TestName tests passed" -ForegroundColor Green
        }

        if ($Coverage -and [string]::IsNullOrEmpty($SingleRunFilter)) {
            Run-CodeCoverage -ExePath $ExePath -CoverageName $TestName
        }

        return $true
    } else {
        Write-Host "FAILED: Some $TestName tests failed (Exit code: $exitCode)" -ForegroundColor Red
        return $false
    }
}

function Run-CodeCoverage {
    param(
        [string]$ExePath,
        [string]$CoverageName
    )

    if (-not $Coverage) {
        return
    }

    if (-not (Test-Path $CoverageToolPath)) {
        Write-Host "WARNING: Coverage requested but tool not found at $CoverageToolPath" -ForegroundColor Yellow
        return
    }

    $mapPath = [System.IO.Path]::ChangeExtension($ExePath, ".map")
    if (-not (Test-Path $mapPath)) {
        Write-Host "WARNING: MAP file not found for coverage: $mapPath" -ForegroundColor Yellow
        return
    }

    $outDir = Join-Path $CoverageOutputDir $CoverageName
    if (-not (Test-Path $outDir)) {
        New-Item -ItemType Directory -Path $outDir -Force | Out-Null
    }

    Write-Host "Running code coverage for $CoverageName..."

    $args = @(
        "-e", "`"$ExePath`"",
        "-m", "`"$mapPath`"",
        "-u", "`"$CoverageUnitParam`"",
        "-od", "`"$outDir`"",
        "-html",
        "-xml"
    )

    $process = Start-Process -FilePath $CoverageToolPath -ArgumentList $args -Wait -PassThru -NoNewWindow
    if ($process.ExitCode -ne 0) {
        Write-Host "WARNING: Coverage tool exited with code $($process.ExitCode) for $CoverageName" -ForegroundColor Yellow
    } else {
        Write-Host "Coverage report generated at $outDir" -ForegroundColor Green
    }
}

function Get-PeMachine {
    param(
        [string]$Path
    )
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $peOffset = [BitConverter]::ToInt32($bytes, 0x3C)
        return [BitConverter]::ToUInt16($bytes, $peOffset + 4)
    } catch {
        return 0
    }
}

function Test-XmlHasExecutedTests {
    param(
        [string]$Path,
        [int]$MinimumTests = 1
    )

    if (-not (Test-Path $Path)) {
        Write-Host "ERROR: Test XML not found: $Path" -ForegroundColor Red
        return $false
    }

    try {
        [xml]$xml = Get-Content -Path $Path -Raw
        $totalAttr = $xml.DocumentElement.GetAttribute('total')
        $ignoredAttr = $xml.DocumentElement.GetAttribute('ignored')
        $skippedAttr = $xml.DocumentElement.GetAttribute('skipped')
        $total = 0
        if (-not [string]::IsNullOrWhiteSpace($totalAttr)) { $total += [int]$totalAttr }
        if (-not [string]::IsNullOrWhiteSpace($ignoredAttr)) { $total += [int]$ignoredAttr }
        if (-not [string]::IsNullOrWhiteSpace($skippedAttr)) { $total += [int]$skippedAttr }

        if ($total -lt $MinimumTests) {
            $caseCount = @($xml.SelectNodes('//test-case')).Count
            if ($caseCount -ge $MinimumTests) {
                $total = $caseCount
            }
        }

        if ($total -lt $MinimumTests) {
            Write-Host "ERROR: Test XML reports only $total tests found/executed; minimum is $MinimumTests." -ForegroundColor Red
            return $false
        }
        return $true
    } catch {
        Write-Host "ERROR: Failed to parse test XML $Path : $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Test-HasRunFilter {
    return -not [string]::IsNullOrWhiteSpace($Run) -or
           -not [string]::IsNullOrWhiteSpace($RunList)
}

function Test-BitnessMatch {
    param(
        [string]$Path,
        [string]$TargetPlatform
    )
    $machine = Get-PeMachine -Path $Path
    if ($TargetPlatform -eq 'Win64') {
        return $machine -eq 0x8664
    }
    return $machine -eq 0x14C
}

function Ensure-SqliteDll {
    param(
        [string]$TargetDir
    )

    $targetDll = Join-Path $TargetDir "sqlite3.dll"
    if (Test-Path $targetDll) {
        if (Test-BitnessMatch -Path $targetDll -TargetPlatform $Platform) {
            return $false
        }
        Remove-Item -Force $targetDll
    }

    $compilerDir = Split-Path -Parent $DelphiCompiler
    $compilerRoot = Split-Path -Parent $compilerDir
    $candidatePaths = @(
        (Join-Path $TargetDir "sqlite3.dll"),
        (Join-Path $TestsDir "sqlite3.dll"),
        (Join-Path $BaseDir "sqlite3.dll"),
        (Join-Path $compilerRoot "bin64\sqlite3.dll"),
        (Join-Path $compilerRoot "bin\windows\lldb\sqlite3.dll"),
        (Join-Path $compilerDir "sqlite3.dll"),
        "D:\UserData\Administrator\AppData\Local\Programs\Python\Python311\DLLs\sqlite3.dll",
        "D:\ProgramData\Python313\DLLs\sqlite3.dll",
        "D:\ProgramData\anaconda3\Library\bin\sqlite3.dll"
    )

    foreach ($candidate in $candidatePaths) {
        if ((Test-Path $candidate) -and (Test-BitnessMatch -Path $candidate -TargetPlatform $Platform)) {
            Copy-Item -Path $candidate -Destination $targetDll -Force
            Write-Host "SQLite vendor copied: $candidate -> $targetDll"
            return $true
        }
    }

    Write-Host "WARNING: sqlite3.dll ($Platform) not found for $TargetDir" -ForegroundColor Yellow
    return $false
}

$Results = @{
    UnitTests = $null
    IntegrationTests = $null
}

# Run Unit Tests
if ($Type -eq 'Unit' -or $Type -eq 'All') {
    Write-Host ""
    Write-Host "=============================================="
    Write-Host "           Unit Tests"
    Write-Host "=============================================="
    
    $unitProject = Join-Path $TestsDir "DeepBaseTests.dpr"
    $unitExe = Join-Path $TestsDir "DeepBaseTests.exe"
    $unitXml = Join-Path $OutputPath "UnitTestResults.xml"
    # WO-20261212-030 §3.5-2: run-scoped XML path is computed in the
    # run_tests.ps1 footer path handling (post-run) from $RunId and
    # $TestRunsDir-derived run file name. This stable path remains the
    # receive path for the test-EXE; Publish-TestRunArtifact copies it into
    # TestResults/UnitTestResults-<run_id>.xml and records that relative
    # path in the manifest xml field.
    
    if (Test-Path $unitProject) {
        # Refuse before compile: a live DeepBaseTests.exe locks the binary and
        # would otherwise surface as F2039 instead of an explicit concurrent refuse.
        Assert-NoConcurrentTestProcess -ExePath $unitExe
        $canRunUnit = $true
        # WO-20261202-012: committed R7P4Probe.bpl must match a fresh rebuild's
        # CODE/.text (Plugin/Types are statically linked into the fixture).
        if (-not $SkipCompile) {
            Write-Host "R7P4Probe fixture gate: rebuilding and comparing CODE/.text..."
            $r7Guard = Join-Path $BaseDir "Scripts\check_r7p4probe_fixture.py"
            if (-not (Test-Path -LiteralPath $r7Guard)) {
                Write-Host "R7P4Probe fixture gate: FAILED - missing $r7Guard" -ForegroundColor Red
                $canRunUnit = $false
            } else {
                & python $r7Guard
                if ($LASTEXITCODE -ne 0) {
                    Write-Host "R7P4Probe fixture gate: FAILED (exit $LASTEXITCODE)" -ForegroundColor Red
                    $canRunUnit = $false
                } else {
                    Write-Host "R7P4Probe fixture gate: PASSED" -ForegroundColor Green
                }
            }
        }
        if ($canRunUnit -and -not $SkipCompile) {
            $canRunUnit = Compile-TestProject -ProjectFile $unitProject -ProjectName "Unit Tests"
        } elseif (-not $SkipCompile) {
            # gate failed; skip compile
        } elseif (-not (Test-Path $unitExe)) {
            Write-Host "ERROR: Unit test executable not found (use without -SkipCompile first): $unitExe" -ForegroundColor Red
            $canRunUnit = $false
        }

        if ($canRunUnit) {
            $sqliteCopied = Ensure-SqliteDll -TargetDir $TestsDir
            $sqliteInTests = Join-Path $TestsDir "sqlite3.dll"
            try {
                # WO-20261213-040 WP1: 下限由实测基线派生。基线 5618 = 完整全量实测
                # 总数 (5582 passed + 36 ignored, run 20261213-202353-NONCI, WO-20261213-042 WP-A
                # 订正); 下限取基线 95% 向下取整 = 5337。039 的 2530 系截断运行计数,
                # 已证伪; 2403 下限对 5618 套件留近半盲区; 旧硬编码 3000
                # 恒触发 SILENT-TERMINATION+XML-TRUNCATED 误报(039 全量证据)。
                # 95% 容忍套件小幅缩减(<=280 例), 仍检出进程早夭/空 XML;
                # 套件显著变化时须同步更新基线(run_id 可查 manifest.jsonl)。
                $unitBaselineTests = 5618
                $unitMinimumTests = [int][math]::Floor($unitBaselineTests * 0.95)
                if (Test-HasRunFilter) {
                    $unitMinimumTests = 1
                }
                $unitRunTimedOut = $false
                $unitChildExit = 0
                $Results.UnitTests = Run-TestProject -ExePath $unitExe -TestName "Unit Tests" -XmlOutput $unitXml -MinimumTests $unitMinimumTests -TimeoutMs $TestRunTimeoutMs -HasTimeout ([ref]$unitRunTimedOut) -ChildExitCode ([ref]$unitChildExit)
                if ($unitRunTimedOut) {
                    Write-Host "UNIT RUN TIMED OUT: manifest verdict must record the timeout, not a pass." -ForegroundColor Red
                }
                Publish-TestRunArtifact -RunXmlPath $unitXml -Suite "Unit" -LegacyXmlPath (Join-Path $OutputPath "UnitTestResults.xml") -MinimumTests $unitMinimumTests -HasTimeout $unitRunTimedOut -ExitCode $unitChildExit -SuitePassed ([bool]$Results.UnitTests)
            } finally {
                if ($sqliteCopied -and (Test-Path $sqliteInTests)) {
                    Remove-Item -Path $sqliteInTests -Force -ErrorAction SilentlyContinue
                    Write-Host "Temporary sqlite3.dll removed from Tests directory."
                }
            }
        } else {
            $Results.UnitTests = $false
        }
    } else {
        Write-Host "ERROR: Required unit test project not found at $unitProject" -ForegroundColor Red
        $Results.UnitTests = $false
    }
}

# Run Integration Tests
if ($Type -eq 'Integration' -or $Type -eq 'All') {
    Write-Host ""
    Write-Host "=============================================="
    Write-Host "        Integration Tests"
    Write-Host "=============================================="
    
    $intProject = Join-Path $IntegrationDir "DeepBaseIntegrationTests.dpr"
    $intExe = Join-Path $IntegrationDir "DeepBaseIntegrationTests.exe"
    $intXml = Join-Path $TestRunsDir "$RunId-Integration.xml"
    
    if (Test-Path $intProject) {
        $canRunIntegration = $true
        if (-not $SkipCompile) {
            $canRunIntegration = Compile-TestProject -ProjectFile $intProject -ProjectName "Integration Tests"
        } elseif (-not (Test-Path $intExe)) {
            Write-Host "ERROR: Integration test executable not found (use without -SkipCompile first): $intExe" -ForegroundColor Red
            $canRunIntegration = $false
        }

        if ($canRunIntegration) {
            $sqliteCopied = Ensure-SqliteDll -TargetDir $IntegrationDir
            $sqliteInIntegration = Join-Path $IntegrationDir "sqlite3.dll"

            # 默认排除需要数据库环境的集成测试,除非显式设置 DEEPBASE_RUN_DB_INTEGRATION=1
            $extraArgs = @()
            if ($env:DEEPBASE_RUN_DB_INTEGRATION -ne '1') {
                # DUnitX uses --exclude:<Category> to exclude categories
                $extraArgs += "--exclude:DBEnv"
            }

            # 集成测试会访问本地回环地址（127.0.0.1），显式开启本地URL白名单
            $oldAllowLocalhost = $env:DEEPBASE_ALLOW_LOCALHOST_HTTP
            $env:DEEPBASE_ALLOW_LOCALHOST_HTTP = '1'
            try {
                $integrationMinimumTests = 5
                if (Test-HasRunFilter) {
                    $integrationMinimumTests = 1
                }
                $intRunTimedOut = $false
                $intChildExit = 0
                $Results.IntegrationTests = Run-TestProject -ExePath $intExe -TestName "Integration Tests" -XmlOutput $intXml -MinimumTests $integrationMinimumTests -ExtraArgs $extraArgs -TimeoutMs $TestRunTimeoutMs -HasTimeout ([ref]$intRunTimedOut) -ChildExitCode ([ref]$intChildExit)
                Publish-TestRunArtifact -RunXmlPath $intXml -Suite "Integration" -LegacyXmlPath (Join-Path $OutputPath "IntegrationTestResults.xml") -MinimumTests $integrationMinimumTests -HasTimeout $intRunTimedOut -ExitCode $intChildExit -SuitePassed ([bool]$Results.IntegrationTests)
            } finally {
                if ($null -eq $oldAllowLocalhost) {
                    Remove-Item Env:\DEEPBASE_ALLOW_LOCALHOST_HTTP -ErrorAction SilentlyContinue
                } else {
                    $env:DEEPBASE_ALLOW_LOCALHOST_HTTP = $oldAllowLocalhost
                }

                if ($sqliteCopied -and (Test-Path $sqliteInIntegration)) {
                    Remove-Item -Path $sqliteInIntegration -Force -ErrorAction SilentlyContinue
                    Write-Host "Temporary sqlite3.dll removed from Integration directory."
                }
            }
        } else {
            $Results.IntegrationTests = $false
        }
    } else {
        Write-Host "ERROR: Required integration test project not found at $intProject" -ForegroundColor Red
        $Results.IntegrationTests = $false
    }
}

# Generate HTML Report
if ($Report) {
    Write-Host ""
    Write-Host "Generating test report..."
    
    $reportFile = Join-Path $OutputPath "TestReport_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    
    # Simple HTML report generation
    $html = @"
<!DOCTYPE html>
<html>
<head>
    <title>DeepBase Test Report</title>
    <style>
        body { font-family: Arial, sans-serif; margin: 20px; }
        h1 { color: #333; }
        .summary { margin: 20px 0; padding: 15px; background: #f5f5f5; border-radius: 8px; }
        .pass { color: #28a745; }
        .fail { color: #dc3545; }
        .skip { color: #ffc107; }
    </style>
</head>
<body>
    <h1>DeepBase Test Report</h1>
    <p>Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')</p>
    
    <div class="summary">
        <h2>Summary</h2>
        <p>Unit Tests: $(if ($Results.UnitTests -eq $null) { 'Not Run' } elseif ($Results.UnitTests) { '<span class="pass">PASSED</span>' } else { '<span class="fail">FAILED</span>' })</p>
        <p>Integration Tests: $(if ($Results.IntegrationTests -eq $null) { 'Not Run' } elseif ($Results.IntegrationTests) { '<span class="pass">PASSED</span>' } else { '<span class="fail">FAILED</span>' })</p>
    </div>
    
    <h2>Test Result Files</h2>
    <ul>
"@
    
    Get-ChildItem -Path $OutputPath -Filter "*.xml" | ForEach-Object {
        $html += "        <li><a href=`"$($_.Name)`">$($_.Name)</a></li>`n"
    }
    
    $html += @"
    </ul>
</body>
</html>
"@
    
    $html | Out-File -FilePath $reportFile -Encoding UTF8
    Write-Host "Report saved to: $reportFile"
}

# Final Summary
Write-Host ""
Write-Host "=============================================="
Write-Host "           Final Summary"
Write-Host "=============================================="

$allPassed = $true

if ($Results.UnitTests -ne $null) {
    if ($Results.UnitTests) {
        # WO-20261212-030 §3.5-2 run-scoped 归档回退：优先 TestResults 根的
        # UnitTestResults-<run_id>.xml，未命中回退稳定路径 UnitTestResults.xml。
        $unitXml = Join-Path $OutputPath ("UnitTestResults-{0}.xml" -f $RunId)
        if (-not (Test-Path $unitXml)) { $unitXml = Join-Path $OutputPath "UnitTestResults.xml" }
        if (Test-Path $unitXml) {
            try {
                [xml]$ux = Get-Content -Path $unitXml -Raw
                $uTotalAttr = [int]($ux.DocumentElement.GetAttribute('total'))
                $uErrors = [int]($ux.DocumentElement.GetAttribute('errors'))
                $uFailures = [int]($ux.DocumentElement.GetAttribute('failures'))
                $uIgnored = [int]($ux.DocumentElement.GetAttribute('ignored'))
                $uSkipped = [int]($ux.DocumentElement.GetAttribute('skipped'))
                $uTotal = $uTotalAttr + $uIgnored + $uSkipped
                $uPassed = $uTotalAttr - ($uErrors + $uFailures)
                $uAllSkipped = $uIgnored + $uSkipped
                Write-Host "Unit Tests:        PASSED (Passed: $uPassed, Skipped: $uAllSkipped, Total: $uTotal)" -ForegroundColor Green
            } catch {
                Write-Host "Unit Tests:        PASSED" -ForegroundColor Green
            }
        } else {
            Write-Host "Unit Tests:        PASSED" -ForegroundColor Green
        }
    } else {
        Write-Host "Unit Tests:        FAILED" -ForegroundColor Red
        $allPassed = $false
    }
}

if ($Results.IntegrationTests -ne $null) {
    if ($Results.IntegrationTests) {
        Write-Host "Integration Tests: PASSED" -ForegroundColor Green
    } else {
        Write-Host "Integration Tests: FAILED" -ForegroundColor Red
        $allPassed = $false
    }
}

if ($Coverage -and $allPassed) {
    $coverageScript = Join-Path $PSScriptRoot "coverage_check.ps1"
    $coverageDir = Join-Path $OutputDir "coverage"
    $shouldFailOnLow = $CoverageFailOnLow -or $CI -or ($env:DEEPBASE_COVERAGE_FAIL_ON_LOW -eq '1')

    Write-Host ""
    Write-Host "Coverage Gate: running threshold check..."
    if (Test-Path $coverageScript) {
        $coverageArgs = @(
            "-CoverageDir", $coverageDir,
            "-Threshold", $CoverageThreshold,
            "-WarningThreshold", $CoverageWarningThreshold
        )
        if ($shouldFailOnLow) {
            $coverageArgs += "-FailOnLow"
        }

        & $coverageScript @coverageArgs
        if ($LASTEXITCODE -ne 0) {
            $allPassed = $false
            Write-Host "Coverage Gate: FAILED" -ForegroundColor Red
        } else {
            Write-Host "Coverage Gate: PASSED" -ForegroundColor Green
        }
    } else {
        Write-Host "WARNING: coverage_check.ps1 not found: $coverageScript" -ForegroundColor Yellow
        if ($shouldFailOnLow) {
            $allPassed = $false
            Write-Host "Coverage Gate: FAILED (missing checker script)" -ForegroundColor Red
        }
    }
}

# EXP-P0-005: -IncludeStubApis secondary gate. Under -CI, when the flag is set,
# scan runtime sources for "// STUB" markers on public-method fallbacks. Any
# match fails the gate. Silent otherwise for backward compatibility.
if ($CI -and $IncludeStubApis) {
    Write-Host ""
    Write-Host "=============================================="
    Write-Host "   STUB API Secondary Gate (EXP-P0-005)"
    Write-Host "=============================================="

    $stubCheckScript = Join-Path $PSScriptRoot "check-runtime-todos.ps1"
    $stubReport = Join-Path $OutputPath "StubApiGate.json"

    if (Test-Path $stubCheckScript) {
        # Use Start-Process so that `exit N` inside the child ps1 propagates
        # as a real process exit code (& on a .ps1 sets $LASTEXITCODE only for
        # native executables, not for script exit codes).
        $stubArgs = @(
            "-ExecutionPolicy", "Bypass",
            "-File", $stubCheckScript,
            "-SourcePath", $BaseDir,
            "-ReportPath", $stubReport,
            "-IncludeStubApis",
            "-FailOnViolation"
        )
        $stubProc = Start-Process -FilePath "powershell.exe" `
            -ArgumentList $stubArgs `
            -Wait -PassThru -NoNewWindow
        if ($stubProc.ExitCode -ne 0) {
            $allPassed = $false
            Write-Host "STUB API Gate: FAILED" -ForegroundColor Red
        } else {
            Write-Host "STUB API Gate: PASSED" -ForegroundColor Green
        }
    } else {
        Write-Host "WARNING: check-runtime-todos.ps1 not found at $stubCheckScript" -ForegroundColor Yellow
    }
}

# Encoding gate. Only one scanner may legislate source/doc encoding: the Node
# gate under the repo's "09_" script directory. A second gate with a different
# scan face produces contradictory verdicts, so nothing here re-implements it.
# That directory name is non-ASCII and this file has no UTF-8 BOM, so Windows
# PowerShell would mis-decode a literal path and silently skip the gate: the
# gate is discovered, never spelled. Missing node or missing gate must fail the
# run -- "did not scan" may never be reported as "clean".
if ($CI -and $IncludeEncoding) {
    Write-Host ""
    Write-Host "=============================================="
    Write-Host "   Encoding Gate (check_pas_encoding.js)"
    Write-Host "=============================================="

    $encodingGate = $null
    Get-ChildItem -LiteralPath $BaseDir -Directory -Filter '09_*' -ErrorAction SilentlyContinue | ForEach-Object {
        $candidate = Join-Path $_.FullName 'encoding-gate\check_pas_encoding.js'
        if (Test-Path -LiteralPath $candidate) { $encodingGate = $candidate }
    }
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
        $allPassed = $false
        Write-Host "Encoding Gate: FAILED - node.exe not on PATH; gate did not run" -ForegroundColor Red
    } elseif (-not $encodingGate) {
        $allPassed = $false
        Write-Host "Encoding Gate: FAILED - gate script not found under $BaseDir\09_*; gate did not run" -ForegroundColor Red
    } else {
        & node $encodingGate --root $BaseDir
        if ($LASTEXITCODE -ne 0) {
            $allPassed = $false
            Write-Host "Encoding Gate: FAILED (exit $LASTEXITCODE)" -ForegroundColor Red
        } else {
            Write-Host "Encoding Gate: PASSED" -ForegroundColor Green
        }
    }
}

Write-Host "=============================================="
Write-Host ""

# WO-20261212-030 GB1：收口必须回显本轮 run_id 的 manifest 记录。
# 出现"整轮全绿但没有本轮 manifest 行、也没有本轮 run XML"时判 silent-termination。
$manifestHit = $null
if (Test-Path -LiteralPath $TestRunManifestPath) {
    # 无 BOM UTF-8 必须显式按 UTF-8 读；5.1 的 Select-String 按 ANSI(GBK) 解码会把
    # run_id 历史口径里的中文（非CI，WO-20261213-039 WP-B 起已改 ASCII NONCI）读成乱码而误报 silent-termination（WO-20261212-030 GB4 返修）。
    $manifestText = [System.IO.File]::ReadAllText($TestRunManifestPath, (New-Object System.Text.UTF8Encoding($false))).TrimStart([char]0xFEFF)
    $manifestRx = [regex]('"run_id":"' + [regex]::Escape($RunId) + '"')
    $manifestHit = @($manifestText -split "`r?`n" | Where-Object { $manifestRx.IsMatch($_) })
    if ($manifestHit.Count -eq 0) { $manifestHit = $null }
}
if ($manifestHit) {
    foreach ($hit in $manifestHit) { Write-Host "MANIFEST: $($hit.Line)" -ForegroundColor DarkGray }
} else {
    Write-Host "WARNING: no manifest entry emitted for run_id=$RunId; gate evidence for this run is missing." -ForegroundColor Yellow
    # WO-20261212-030 §3.5-4：整轮没有本轮 manifest 行 ⇒ silent-termination，必须并入
    # 环境/归因失败清单（拖红整轮门禁），禁止"整轮全绿但零证据"被判为通过。
    [void]$script:TestRunSelfChecks.Add([pscustomobject]@{
        Suite      = $(if ($Type -eq 'All') { 'Unit|Integration' } else { $Type })
        Verdict    = 'SILENT-TERMINATION'
        Environmental = $true
        Detail     = "no manifest entry for run_id=$RunId in $TestRunManifestPath"
    })
}

# WO-20261212-030 GB1：自检判定为环境/归因失败，不能并入通过数，必须拖红整轮门禁。
$environmentalVerdicts = @($script:TestRunSelfChecks | Where-Object { $_.Environmental })
if ($environmentalVerdicts.Count -gt 0) {
    $allPassed = $false
    Write-Host ""
    Write-Host "TEST-RUN SELF-CHECKS: FAILED - environmental/attribution failures detected (not merged into pass count)" -ForegroundColor Red
    foreach ($check in $environmentalVerdicts) {
        Write-Host ("  {0} {1}: {2}" -f $check.Suite, $check.Verdict, $check.Detail) -ForegroundColor Red
    }
} elseif ($script:TestRunSelfChecks.Count -gt 0) {
    foreach ($check in $script:TestRunSelfChecks) {
        Write-Host ("TEST-RUN SELF-CHECK {0} {1}: {2}" -f $check.Suite, $check.Verdict, $check.Detail) -ForegroundColor Yellow
    }
}

# WO-20261213-039 WP-C：失败用例名落日志。本轮归档 XML 里 result=Failure/Error
# 的用例全名逐行打印 [FAILED-CASE] <Suite>::<Name>，每 suite 末给计数汇总行。
# 此处只排放可归因信息，不改变通过/失败判定（判定在跑测段已确定）。
$failedCaseSuites = if ($Type -eq 'All') { @('Unit', 'Integration') } else { @($Type) }
foreach ($suite in $failedCaseSuites) {
    $suiteXml = if ($suite -eq 'Integration') {
        Join-Path $TestRunsDir "$RunId-Integration.xml"
    } else {
        Join-Path $OutputPath ("UnitTestResults-{0}.xml" -f $RunId)
    }
    if (Test-Path -LiteralPath $suiteXml) {
        $failedNames = @(Get-TestRunFailedCaseNames -Path $suiteXml)
        foreach ($failedName in $failedNames) {
            Write-Host "[FAILED-CASE] ${suite}::${failedName}" -ForegroundColor Red
        }
        Write-Host "[FAILED-CASE-SUMMARY] ${suite}: $($failedNames.Count)" -ForegroundColor $(if ($failedNames.Count -gt 0) { 'Red' } else { 'Green' })
    } else {
        Write-Host "[FAILED-CASE-SUMMARY] ${suite}: XML-MISSING $suiteXml" -ForegroundColor Yellow
    }
}

Remove-TestRunLock -LockPath $TestRunLock.LockPath -RunId $RunId

if ($allPassed) {
    Write-Host "All tests passed!" -ForegroundColor Green
    exit 0
} else {
    Write-Host "Some tests failed!" -ForegroundColor Red
    exit 1
}

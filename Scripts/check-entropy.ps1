<#
.SYNOPSIS
    DeepBase 低熵检查主入口脚本
.DESCRIPTION
    ENTROPY-015: 低熵 CI 检查脚本
    执行所有低熵检查并生成报告
.EXAMPLE
    .\check-entropy.ps1
    .\check-entropy.ps1 -Verbose
    .\check-entropy.ps1 -SkipTests
#>

param(
    [switch]$Verbose,
    [switch]$SkipTests,
    [string]$OutputDir = ".\TestResults",
    [string]$ReportPath
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectRoot = Split-Path -Parent $ScriptDir

$SourceRoots = @(
    'Core',
    'Features',
    'Persistence',
    'VCL',
    'FMX',
    'Governance'
)

function Get-DeepBasePasFiles {
    foreach ($Root in $SourceRoots) {
        $FullRoot = Join-Path $ProjectRoot $Root
        if (-not (Test-Path -LiteralPath $FullRoot)) {
            continue
        }

        Get-ChildItem -LiteralPath $FullRoot -Filter '*.pas' -File -Recurse
    }
}

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  DeepBase Low-Entropy Check Suite" -ForegroundColor Cyan
Write-Host "  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan

# 创建输出目录
if (-not (Test-Path $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir | Out-Null
}

$Results = @{
    NamingConsistency = $null
    ErrorCodes = $null
    LayerViolations = $null
    DuplicateCode = $null
    TotalIssues = 0
    Passed = $true
}

# ============================================================================
# 1. 命名一致性检查
# ============================================================================
Write-Host "`n[1/4] Checking naming consistency..." -ForegroundColor Yellow

$GlossaryViolations = @()
$ProhibitedTerms = @{
    "Workflow" = "FlowDefinition/FlowInstance"
    "Process" = "FlowInstance"
    "Job" = "FlowInstance"
    "Task" = "FlowInstance (in workflow context)"
}

$WorkflowContextPattern = '(?i)(DeepFlow|workflow|FlowDefinition|FlowInstance)'

foreach ($File in Get-DeepBasePasFiles) {
    $Content = Get-Content -LiteralPath $File.FullName -Raw
    foreach ($Term in $ProhibitedTerms.Keys) {
        # 只检查 DeepFlow/workflow 语境中的用户可见字符串（单引号内）。
        $Pattern = "(?i)'[^'\r\n]*\b$Term\b[^'\r\n]*'"
        $StringMatches = [regex]::Matches($Content, $Pattern)
        foreach ($StringMatch in $StringMatches) {
            $StringValue = $StringMatch.Value
            if (($StringValue -notmatch '(?i)Flow(Definition|Instance)') -and
                ($StringValue -match $WorkflowContextPattern)) {
                $GlossaryViolations += [PSCustomObject]@{
                    File = $File.Name
                    Term = $Term
                    Suggestion = $ProhibitedTerms[$Term]
                    Context = $StringValue.Substring(0, [Math]::Min(50, $StringValue.Length))
                }
            }
        }
    }
}

$Results.NamingConsistency = @{
    Violations = $GlossaryViolations.Count
    Details = $GlossaryViolations
}

if ($GlossaryViolations.Count -gt 0) {
    Write-Host "  Found $($GlossaryViolations.Count) naming violations" -ForegroundColor Red
    if ($Verbose) {
        $GlossaryViolations | Format-Table -AutoSize
    }
} else {
    Write-Host "  Naming consistency: PASSED" -ForegroundColor Green
}

# ============================================================================
# 2. 错误码格式检查
# ============================================================================
Write-Host "`n[2/4] Checking error code format..." -ForegroundColor Yellow

$ErrorCodeViolations = @()
$ValidPattern = "^(DeepBase|Skill|External)/[A-Za-z]+/[A-Za-z]+$"

foreach ($File in Get-DeepBasePasFiles) {
    $Content = Get-Content -LiteralPath $File.FullName -Raw
    # 查找 TStepResult.Fail 调用
    $Pattern = "TStepResult\.Fail\s*\(\s*'([^']+)'"
    $StringMatches = [regex]::Matches($Content, $Pattern)
    foreach ($StringMatch in $StringMatches) {
        $ErrorCode = $StringMatch.Groups[1].Value
        # 检查是否为常量引用
        if ($ErrorCode -notmatch "^ERR_" -and $ErrorCode -notmatch $ValidPattern) {
            $ErrorCodeViolations += [PSCustomObject]@{
                File = $File.Name
                ErrorCode = $ErrorCode
                Issue = "Invalid format (should be {Source}/{Category}/{Specific})"
            }
        }
    }
}

$Results.ErrorCodes = @{
    Violations = $ErrorCodeViolations.Count
    Details = $ErrorCodeViolations
}

if ($ErrorCodeViolations.Count -gt 0) {
    Write-Host "  Found $($ErrorCodeViolations.Count) error code violations" -ForegroundColor Red
    if ($Verbose) {
        $ErrorCodeViolations | Format-Table -AutoSize
    }
} else {
    Write-Host "  Error code format: PASSED" -ForegroundColor Green
}

# ============================================================================
# 3. 分层违规检查
# ============================================================================
Write-Host "`n[3/4] Checking layer violations..." -ForegroundColor Yellow

$LayerScript = Join-Path $ScriptDir "check-layer-violations.ps1"
$LayerErrors = 0
$LayerDetails = @()
$LayerExitCode = 0
$LASTEXITCODE = 0

if (-not [string]::IsNullOrWhiteSpace($ReportPath)) {
    $LayerReportPath = $ReportPath
} else {
    $LayerReportPath = Join-Path $OutputDir "architecture-layer-report.json"
}

$LayerReportDir = Split-Path -Parent $LayerReportPath
if (-not [string]::IsNullOrWhiteSpace($LayerReportDir) -and -not (Test-Path -LiteralPath $LayerReportDir)) {
    New-Item -ItemType Directory -Path $LayerReportDir -Force | Out-Null
}

if (Test-Path -LiteralPath $LayerScript) {
    try {
        $LayerOutput = & $LayerScript -SourcePath $ProjectRoot -ReportPath $LayerReportPath -FailOnViolation 2>&1
        $LayerExitCode = $LASTEXITCODE

        if (Test-Path -LiteralPath $LayerReportPath) {
            $LayerJson = Get-Content -LiteralPath $LayerReportPath -Raw | ConvertFrom-Json
            $LayerErrors = [int]$LayerJson.ErrorCount
            if ($null -ne $LayerJson.Violations) {
                $LayerDetails = @($LayerJson.Violations | Where-Object { $_.Severity -eq 'Error' })
            }
        } else {
            $LayerErrors = 1
            $LayerDetails = @([PSCustomObject]@{
                Rule = 'LayerReportMissing'
                Message = "Layer script did not write report: $LayerReportPath"
            })
        }

        if ($Verbose -and $LayerOutput) {
            $LayerOutput | ForEach-Object { Write-Host $_ }
        }
    } catch {
        $LayerErrors = 1
        $LayerDetails = @([PSCustomObject]@{
            Rule = 'LayerCheckFailed'
            Message = "Layer check threw an exception: $_"
        })
        Write-Host "  Layer check: FAILED (script error: $_)" -ForegroundColor Red
    }
} else {
    $LayerErrors = 1
    $LayerDetails = @([PSCustomObject]@{
        Rule = 'LayerScriptMissing'
        Message = "Layer script not found: $LayerScript"
    })
    Write-Host "  Layer check: FAILED (script not found)" -ForegroundColor Red
}

$Results.LayerViolations = @{
    Violations = $LayerErrors
    Details = $LayerDetails
}

if (($LayerErrors -gt 0) -or ($LayerExitCode -ne 0)) {
    Write-Host "  Layer check: FAILED ($LayerErrors errors)" -ForegroundColor Red
} else {
    Write-Host "  Layer check: PASSED" -ForegroundColor Green
}

# ============================================================================
# 4. 重复代码检测（简化版）
# ============================================================================
Write-Host "`n[4/4] Checking for duplicate code patterns..." -ForegroundColor Yellow

$DuplicatePatterns = @()

# 检查重复的类型定义
$DuplicateTypeGroups = @{}
$DuplicatePatternRegex = '(?m)^\s*(T[A-Z][a-zA-Z0-9]+)\s*=\s*(class|record|interface)'

foreach ($File in Get-DeepBasePasFiles) {
    # Helper/test types are intentionally duplicated in this repository and are not architecture noise.
    if ($File.Name -match '(?i)(^Test\.|\.Test\.|TestHelper|Helper|FmxProbe|Dummy|Mock|Fixture)') {
        continue
    }

    $Content = Get-Content -LiteralPath $File.FullName -Raw
    $TypeMatches = [regex]::Matches($Content, $DuplicatePatternRegex)
    foreach ($TypeMatch in $TypeMatches) {
        $TypeName = $TypeMatch.Groups[1].Value
        if ($TypeName -match '(?i)(Test|Helper|Mock|Dummy|Fixture)') {
            continue
        }

        if (-not $DuplicateTypeGroups.ContainsKey($TypeName)) {
            $DuplicateTypeGroups[$TypeName] = @()
        }

        if ($DuplicateTypeGroups[$TypeName] -notcontains $File.FullName) {
            $DuplicateTypeGroups[$TypeName] = @($DuplicateTypeGroups[$TypeName] + $File.FullName)
        }
    }
}

foreach ($TypeName in $DuplicateTypeGroups.Keys) {
    $DuplicateFiles = @($DuplicateTypeGroups[$TypeName])
    if ($DuplicateFiles.Count -gt 1) {
        $DuplicatePatterns += [PSCustomObject]@{
            Type = $TypeName
            Files = @($DuplicateFiles | ForEach-Object { [System.IO.Path]::GetFileName($_) })
        }
    }
}

$Results.DuplicateCode = @{
    Violations = $DuplicatePatterns.Count
    Details = $DuplicatePatterns
}

if ($DuplicatePatterns.Count -gt 0) {
    Write-Host "  Found $($DuplicatePatterns.Count) potential duplicate types" -ForegroundColor Yellow
    if ($Verbose) {
        $DuplicatePatterns | Format-Table -AutoSize
    }
} else {
    Write-Host "  Duplicate check: PASSED" -ForegroundColor Green
}

# ============================================================================
# 汇总报告
# ============================================================================
$Results.TotalIssues = $Results.NamingConsistency.Violations + 
                       $Results.ErrorCodes.Violations + 
                       $Results.LayerViolations.Violations +
                       $Results.DuplicateCode.Violations

$Results.Passed = $Results.TotalIssues -eq 0

Write-Host "`n============================================" -ForegroundColor Cyan
Write-Host "  Summary" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Naming violations:    $($Results.NamingConsistency.Violations)"
Write-Host "  Error code issues:    $($Results.ErrorCodes.Violations)"
Write-Host "  Layer violations:     $($Results.LayerViolations.Violations)"
Write-Host "  Duplicate patterns:   $($Results.DuplicateCode.Violations)"
Write-Host "  ----------------------------------------"
Write-Host "  Total issues:         $($Results.TotalIssues)"

if ($Results.Passed) {
    Write-Host "`n  STATUS: PASSED" -ForegroundColor Green
    exit 0
} else {
    Write-Host "`n  STATUS: FAILED" -ForegroundColor Red
    exit 1
}

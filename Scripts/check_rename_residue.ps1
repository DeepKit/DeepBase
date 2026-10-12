param()

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot

$Targets = @()
$Targets += Get-ChildItem -Path $RepoRoot -Filter 'DeepBase*.dpk' -File -ErrorAction SilentlyContinue
$Targets += Get-ChildItem -Path $RepoRoot -Filter 'dclDeepBase*.dpk' -File -ErrorAction SilentlyContinue

$ScriptsPath = Join-Path $RepoRoot 'Scripts'
if (Test-Path $ScriptsPath) {
    $Targets += Get-ChildItem -Path $ScriptsPath -Filter '*.ps1' -File -ErrorAction SilentlyContinue
}

$TestsPath = Join-Path $RepoRoot 'Tests'
if (Test-Path $TestsPath) {
    $Targets += Get-ChildItem -Path $TestsPath -Recurse -Filter '*.dpr' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'DeepBase*' }
}

$ToolsPath = Join-Path $RepoRoot 'Tools'
if (Test-Path $ToolsPath) {
    $Targets += Get-ChildItem -Path $ToolsPath -Recurse -Filter '*.dpr' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'DeepBase*' }
}

# Guard .pas files across source and test trees against word corruption regressions
$PasRoots = @('Core', 'Features', 'Persistence', 'FMX', 'VCL', 'Tests', 'Tools')
foreach ($root in $PasRoots) {
    $dir = Join-Path $RepoRoot $root
    if (Test-Path $dir) {
        $Targets += Get-ChildItem -Path $dir -Recurse -Filter '*.pas' -File -ErrorAction SilentlyContinue
    }
}

$Targets = $Targets | Sort-Object -Property FullName -Unique
$Targets = $Targets | Where-Object { $_.FullName -ne $PSCommandPath }

Write-Host "Checking legacy rename residue and word corruption in $($Targets.Count) files ..."

$ViolationPattern = '(?i)\b(UniBase|UniFlow|hiDeepStory)\b'
$Violations = New-Object System.Collections.Generic.List[string]

foreach ($file in $Targets) {
    $matches = Select-String -Path $file.FullName -Pattern $ViolationPattern -AllMatches -ErrorAction SilentlyContinue
    foreach ($m in $matches) {
        $relative = $file.FullName.Substring($RepoRoot.Length + 1)
        $Violations.Add("${relative}:$($m.LineNumber): $($m.Line.Trim())")
    }
}

if ($Violations.Count -gt 0) {
    Write-Host ""
    Write-Host "Legacy rename residue / word corruption detected:" -ForegroundColor Red
    foreach ($line in $Violations) {
        Write-Host "  $line" -ForegroundColor Red
    }
    exit 1
}

Write-Host "No legacy rename residue or word corruption found in guarded files." -ForegroundColor Green
exit 0

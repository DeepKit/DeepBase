# DeepBase Win64 package build gate
# Usage:
#   .\build_packages_win64.ps1 -Profile Runtime
#   .\build_packages_win64.ps1 -Profile All

param(
    [ValidateSet('Minimal', 'Runtime', 'All', 'LLM', 'Speech', 'Commerce', 'Updater')]
    [string]$Profile = 'Runtime',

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

$OutputRoot = Join-Path $RepoRoot 'TestResults'
$DcuOutputPath = Join-Path $OutputRoot 'dcu64'
$BplOutputPath = Join-Path $OutputRoot 'bpl64'
$DcpOutputPath = Join-Path $OutputRoot 'dcp64'

foreach ($path in @($OutputRoot, $DcuOutputPath, $BplOutputPath, $DcpOutputPath)) {
    if (-not (Test-Path $path)) {
        New-Item -ItemType Directory -Path $path -Force | Out-Null
    }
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
$AllSourceRoots = @('Core', 'Persistence', 'Features', 'Tests', 'VCL', 'FMX', 'ThirdParty', 'Tools')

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
    'DeepBasePlatform.dpk',
    'DeepBaseDataPlatform.dpk',
    'DeepBaseLLM.dpk',
    'DeepBaseIntentClarification.dpk',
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
    'DeepBasePlatform.dpk',
    'DeepBaseDataPlatform.dpk',
    'DeepBaseLLM.dpk',
    'DeepBaseIntentClarification.dpk',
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
    $pkgBaseName = [System.IO.Path]::GetFileNameWithoutExtension($PackagePath)
    $targetBpl = Join-Path $BplOutputPath "$pkgBaseName.bpl"
    $targetDcp = Join-Path $DcpOutputPath "$pkgBaseName.dcp"
    $prevBplTime = if (Test-Path $targetBpl) { (Get-Item $targetBpl).LastWriteTimeUtc } else { $null }
    $prevDcpTime = if (Test-Path $targetDcp) { (Get-Item $targetDcp).LastWriteTimeUtc } else { $null }
    $buildStartUtc = [System.DateTime]::UtcNow

    $Global:BuildStats.Total++
    Write-Host "[BUILD] $pkgLeaf START (Target BPL: $pkgBaseName.bpl, DCP: $pkgBaseName.dcp)"

    $buildFlag = if ($BuildAll) { '-B' } else { '-M' }
    $cmd = "call ""$RsVarsBat"" && ""$Dcc64Path"" $buildFlag -Q -U""$SourceSearchPath"" -I""$SourceSearchPath"" -N0""$DcuOutputPath"" -LE""$BplOutputPath"" -LN""$DcpOutputPath"" ""$PackagePath"""
    
    $output = & cmd.exe /c $cmd 2>&1
    $exitCode = $LASTEXITCODE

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
            # Compile UI packages in make mode to avoid rebuilding (and locking)
            # already built runtime dependencies within the same gate run.
            Invoke-PackageCompile -PackagePath (Join-Path $RepoRoot $package)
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

# WO-20261202-012 P5: zero-warning gate (no allowlist pass-through).
if ($Global:BuildStats.Fail -gt 0 -or $Global:BuildStats.Errors -gt 0 -or $Global:BuildStats.Warnings -gt 0) {
    Write-Host ""
    Write-Host "Win64 package build gate FAILED." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "Win64 package build gate passed." -ForegroundColor Green
exit 0

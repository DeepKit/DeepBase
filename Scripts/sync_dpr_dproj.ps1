# Synchronize DCCReference entries in .dproj with uses clause in .dpr
# Usage:
#   .\Scripts\sync_dpr_dproj.ps1 [-DprPath Tests\DeepBaseTests.dpr] [-DprojPath Tests\DeepBaseTests.dproj] [-Apply] [-CheckOnly]

param(
    [string]$DprPath = 'Tests\DeepBaseTests.dpr',
    [string]$DprojPath = 'Tests\DeepBaseTests.dproj',
    [switch]$Apply,
    [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not [System.IO.Path]::IsPathRooted($DprPath)) {
    $DprPath = Join-Path $RepoRoot $DprPath
}
if (-not [System.IO.Path]::IsPathRooted($DprojPath)) {
    $DprojPath = Join-Path $RepoRoot $DprojPath
}

if (-not (Test-Path $DprPath)) {
    throw "DPR file not found: $DprPath"
}
if (-not (Test-Path $DprojPath)) {
    throw "DPROJ file not found: $DprojPath"
}

Write-Host "Scanning DPR: $DprPath"
$dprContent = Get-Content $DprPath -Raw

# Parse all: UnitName in 'RelativePath'
$dprUnits = [System.Collections.Generic.List[PSCustomObject]]::new()
$regex = [System.Text.RegularExpressions.Regex]::new("^\s*([A-Za-z0-9_\.]+)\s+in\s+'([^']+)'", [System.Text.RegularExpressions.RegexOptions]::Multiline)
$matches = $regex.Matches($dprContent)

foreach ($m in $matches) {
    $unitName = $m.Groups[1].Value
    $unitRelPath = $m.Groups[2].Value
    $dprUnits.Add([PSCustomObject]@{
        UnitName = $unitName
        IncludePath = $unitRelPath
    })
}

Write-Host "Found $($dprUnits.Count) units registered in DPR uses clause."

Write-Host "Scanning DPROJ: $DprojPath"
[xml]$dprojXml = Get-Content $DprojPath -Raw

$dprojNamespace = "http://schemas.microsoft.com/developer/msbuild/2003"
$nsMgr = [System.Xml.XmlNamespaceManager]::new($dprojXml.NameTable)
$nsMgr.AddNamespace("ms", $dprojNamespace)

$dccRefs = $dprojXml.SelectNodes("//ms:DCCReference", $nsMgr)
$dprojIncludes = @{}
foreach ($node in $dccRefs) {
    $inc = $node.GetAttribute("Include")
    if ($inc) {
        $dprojIncludes[$inc] = $true
    }
}

Write-Host "Found $($dprojIncludes.Count) DCCReference items in DPROJ."

$missingFromDproj = [System.Collections.Generic.List[PSCustomObject]]::new()
foreach ($u in $dprUnits) {
    if (-not $dprojIncludes.ContainsKey($u.IncludePath)) {
        $missingFromDproj.Add($u)
    }
}

Write-Host "Units in DPR but missing in DPROJ: $($missingFromDproj.Count)"

if ($CheckOnly) {
    if ($missingFromDproj.Count -gt 0) {
        Write-Host "DPR and DPROJ are out of sync: $($missingFromDproj.Count) units missing in DPROJ." -ForegroundColor Yellow
        exit 1
    } else {
        Write-Host "DPR and DPROJ are in sync." -ForegroundColor Green
        exit 0
    }
}

if ($Apply) {
    if ($missingFromDproj.Count -eq 0) {
        Write-Host "Nothing to sync. DPROJ is already up to date." -ForegroundColor Green
        exit 0
    }

    # Find the ItemGroup containing DCCReference
    $itemGroup = $dprojXml.SelectSingleNode("//ms:ItemGroup[ms:DCCReference]", $nsMgr)
    if ($null -eq $itemGroup) {
        $itemGroup = $dprojXml.CreateElement("ItemGroup", $dprojNamespace)
        $dprojXml.DocumentElement.AppendChild($itemGroup) | Out-Null
    }

    foreach ($m in $missingFromDproj) {
        $elem = $dprojXml.CreateElement("DCCReference", $dprojNamespace)
        $elem.SetAttribute("Include", $m.IncludePath)
        $itemGroup.AppendChild($elem) | Out-Null
    }

    $dprojXml.Save($DprojPath)
    Write-Host "Successfully synchronized $($missingFromDproj.Count) units to $DprojPath." -ForegroundColor Green
} else {
    Write-Host "Dry run completed. Run with -Apply to synchronize missing units to DPROJ." -ForegroundColor Cyan
}

exit 0

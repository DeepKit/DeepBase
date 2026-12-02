# WO-20261202-012: time WinVerifyTrust with the same flags as
# TDeepBasePluginManager.VerifyPluginSignature (WTD_REVOKE_NONE +
# WTD_CACHE_ONLY_URL_RETRIEVAL). Three inputs x cold/hot x 10.
param(
    [string]$UnsignedBpl = "",
    [string]$SignedExe = "",
    [string]$MissingPath = "",
    [string]$OutFile = ""
)

$ErrorActionPreference = "Stop"
$Repo = Split-Path -Parent $PSScriptRoot
if (-not $UnsignedBpl) {
    $UnsignedBpl = Join-Path $Repo "Tests\Regression\R7P4Probe.bpl"
}
if (-not $SignedExe) {
    $SignedExe = Join-Path $env:WINDIR "System32\kernel32.dll"
}
if (-not $MissingPath) {
    $MissingPath = Join-Path $Repo ".tmp\r7p4\no_such_plugin.bpl"
}
if (-not $OutFile) {
    $OutFile = Join-Path $Repo "CodeReview\20261202-WO-20261202-012-HB-证据\_signature_timing.csv"
}

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class WinTrustProbe {
    public const uint WTD_UI_NONE = 2;
    public const uint WTD_REVOKE_NONE = 0;
    public const uint WTD_CHOICE_FILE = 1;
    public const uint WTD_STATEACTION_VERIFY = 1;
    public const uint WTD_STATEACTION_CLOSE = 2;
    public const uint WTD_CACHE_ONLY_URL_RETRIEVAL = 0x40;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct WINTRUST_FILE_INFO {
        public uint cbStruct;
        public IntPtr pcwszFilePath;
        public IntPtr hFile;
        public IntPtr pgKnownSubject;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct WINTRUST_DATA {
        public uint cbStruct;
        public IntPtr pPolicyCallbackData;
        public IntPtr pSIPClientData;
        public uint dwUIChoice;
        public uint fdwRevocationChecks;
        public uint dwUnionChoice;
        public IntPtr pFile;
        public uint dwStateAction;
        public IntPtr hWVTStateData;
        public IntPtr pwszURLReference;
        public uint dwProvFlags;
        public uint dwUIContext;
        public IntPtr pSignatureSettings;
    }

    [DllImport("wintrust.dll", ExactSpelling = true)]
    public static extern int WinVerifyTrust(IntPtr hwnd, ref Guid pgActionID, IntPtr pWVTData);

    public static int Verify(string path, out long elapsedMs) {
        var sw = System.Diagnostics.Stopwatch.StartNew();
        var action = new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE");
        var pathPtr = Marshal.StringToHGlobalUni(path);
        try {
            var fileInfo = new WINTRUST_FILE_INFO();
            fileInfo.cbStruct = (uint)Marshal.SizeOf(typeof(WINTRUST_FILE_INFO));
            fileInfo.pcwszFilePath = pathPtr;
            var fileInfoPtr = Marshal.AllocHGlobal(Marshal.SizeOf(fileInfo));
            try {
                Marshal.StructureToPtr(fileInfo, fileInfoPtr, false);
                var trust = new WINTRUST_DATA();
                trust.cbStruct = (uint)Marshal.SizeOf(typeof(WINTRUST_DATA));
                trust.dwUIChoice = WTD_UI_NONE;
                trust.fdwRevocationChecks = WTD_REVOKE_NONE;
                trust.dwUnionChoice = WTD_CHOICE_FILE;
                trust.pFile = fileInfoPtr;
                trust.dwStateAction = WTD_STATEACTION_VERIFY;
                trust.dwProvFlags = WTD_CACHE_ONLY_URL_RETRIEVAL;
                var trustPtr = Marshal.AllocHGlobal(Marshal.SizeOf(trust));
                try {
                    Marshal.StructureToPtr(trust, trustPtr, false);
                    int status = WinVerifyTrust(new IntPtr(-1), ref action, trustPtr);
                    // close state
                    trust = (WINTRUST_DATA)Marshal.PtrToStructure(trustPtr, typeof(WINTRUST_DATA));
                    trust.dwStateAction = WTD_STATEACTION_CLOSE;
                    Marshal.StructureToPtr(trust, trustPtr, false);
                    WinVerifyTrust(new IntPtr(-1), ref action, trustPtr);
                    sw.Stop();
                    elapsedMs = sw.ElapsedMilliseconds;
                    return status;
                } finally {
                    Marshal.FreeHGlobal(trustPtr);
                }
            } finally {
                Marshal.FreeHGlobal(fileInfoPtr);
            }
        } finally {
            Marshal.FreeHGlobal(pathPtr);
        }
    }
}
"@

function Invoke-Batch {
    param([string]$Label, [string]$Path, [string]$Mode, [int]$Count)
    $rows = @()
    for ($i = 1; $i -le $Count; $i++) {
        $ms = 0L
        $status = [WinTrustProbe]::Verify($Path, [ref]$ms)
        $statusHex = '0x{0:X8}' -f [BitConverter]::ToUInt32([BitConverter]::GetBytes([int32]$status), 0)
        $rows += [pscustomobject]@{
            label = $Label
            path = $Path
            mode = $Mode
            iter = $i
            ms = $ms
            status_hex = $statusHex
        }
        Write-Host ("{0} {1} #{2}: {3} ms status={4}" -f $Label, $Mode, $i, $ms, $statusHex)
    }
    return $rows
}

New-Item -ItemType Directory -Force -Path (Split-Path $OutFile) | Out-Null
$all = @()

# Cold: fresh process already; first batch per input is cold-ish. Restart
# WinTrust state by verifying missing path first as separator between labels.
$all += Invoke-Batch -Label "unsigned_fixture" -Path $UnsignedBpl -Mode "cold" -Count 10
$all += Invoke-Batch -Label "unsigned_fixture" -Path $UnsignedBpl -Mode "hot" -Count 10

$all += Invoke-Batch -Label "signed_system" -Path $SignedExe -Mode "cold" -Count 10
$all += Invoke-Batch -Label "signed_system" -Path $SignedExe -Mode "hot" -Count 10

$all += Invoke-Batch -Label "missing_path" -Path $MissingPath -Mode "cold" -Count 10
$all += Invoke-Batch -Label "missing_path" -Path $MissingPath -Mode "hot" -Count 10

$all | Export-Csv -Path $OutFile -NoTypeInformation -Encoding UTF8

$max = ($all | Measure-Object -Property ms -Maximum).Maximum
$summary = Join-Path (Split-Path $OutFile) "_signature_timing_summary.txt"
$lines = @()
$lines += "flags=WTD_REVOKE_NONE|WTD_CACHE_ONLY_URL_RETRIEVAL (match PluginManager.VerifyPluginSignature)"
$lines += "unsigned=$UnsignedBpl"
$lines += "signed=$SignedExe"
$lines += "missing=$MissingPath"
$lines += "max_ms=$max"
$lines += "csv=$OutFile"
foreach ($g in ($all | Group-Object label, mode)) {
    $vals = $g.Group | ForEach-Object { $_.ms }
    $lines += ("{0}/{1}: n={2} min={3} max={4} avg={5:N1}" -f $g.Group[0].label, $g.Group[0].mode, $vals.Count, ($vals | Measure-Object -Minimum).Minimum, ($vals | Measure-Object -Maximum).Maximum, ($vals | Measure-Object -Average).Average)
}
if ($max -ge 1000) {
    $lines += "CONCLUSION=STOP_SECOND_SCALE"
} else {
    $lines += "CONCLUSION=NO_HANG_SUBSECOND"
}
$lines | Set-Content -Path $summary -Encoding UTF8
Write-Host "---"
$lines | ForEach-Object { Write-Host $_ }
if ($max -ge 1000) { exit 2 } else { exit 0 }

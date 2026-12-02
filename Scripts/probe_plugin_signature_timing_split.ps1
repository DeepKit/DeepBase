# Split VERIFY vs CLOSE elapsed for the slow signed cold path.
param([string]$Path = "$env:WINDIR\System32\kernel32.dll")
$ErrorActionPreference = "Stop"

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Diagnostics;

public static class WinTrustSplit {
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

    public static string Run(string path) {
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
                    var sw = Stopwatch.StartNew();
                    int status = WinVerifyTrust(new IntPtr(-1), ref action, trustPtr);
                    sw.Stop();
                    long verifyMs = sw.ElapsedMilliseconds;
                    trust = (WINTRUST_DATA)Marshal.PtrToStructure(trustPtr, typeof(WINTRUST_DATA));
                    trust.dwStateAction = WTD_STATEACTION_CLOSE;
                    Marshal.StructureToPtr(trust, trustPtr, false);
                    sw.Restart();
                    WinVerifyTrust(new IntPtr(-1), ref action, trustPtr);
                    sw.Stop();
                    long closeMs = sw.ElapsedMilliseconds;
                    return string.Format("path={0} verify_ms={1} close_ms={2} status=0x{3:X8}",
                        path, verifyMs, closeMs, unchecked((uint)status));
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

# Fresh process = cold for this binary.
$line1 = [WinTrustSplit]::Run($Path)
$line2 = [WinTrustSplit]::Run($Path)
$line3 = [WinTrustSplit]::Run($Path)
$out = @(
  "split_probe_cold_then_hot",
  $line1,
  $line2,
  $line3
)
$outPath = Join-Path (Split-Path -Parent $PSScriptRoot) "CodeReview\20261202-WO-20261202-012-HB-证据\_signature_timing_split.txt"
New-Item -ItemType Directory -Force -Path (Split-Path $outPath) | Out-Null
$out | Set-Content -Path $outPath -Encoding UTF8
$out | ForEach-Object { Write-Host $_ }

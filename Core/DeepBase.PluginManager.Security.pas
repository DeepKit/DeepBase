{ ============================================================================
  DeepBase.PluginManager.Security - Path Containment, File Pinning & Trust

  Description: Fail-closed WinVerifyTrust Authenticode check, symlink/ADS/
               traversal containment under PluginsDir, read-pin handle locking
               to prevent TOCTOU swaps, and authoritative IDeepBaseDllTrustVerifier
               delegation.
  ============================================================================ }

unit DeepBase.PluginManager.Security;

interface

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.SysUtils,
  System.IOUtils,
  DeepBase.Plugin;

{$IFDEF MSWINDOWS}
function ResolveFinalWinPath(const APath: string; out AFinalPath: string): Boolean;
function OpenDllReadPinHandle(const ADllPath: string; out APinHandle: THandle): Boolean;
{$ENDIF}

function IsValidPluginPathWithinDir(const APath, APluginsDir, AExpectedExt: string): Boolean;
function VerifyPluginSignatureAgainstWintrust(const APath: string; out ATrustStatus: Longint): Boolean;
function VerifyPluginDllTrust(const APath: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier; out AReason: string): Boolean;

implementation

uses
  DeepBase.Logging;

{$IFDEF MSWINDOWS}
const
  WINTRUST_ACTION_GENERIC_VERIFY_V2: TGUID = '{00AAC56B-CD44-11d0-8CC2-00C04FC295EE}';

type
  WINTRUST_FILE_INFO = record
    cbStruct: DWORD;
    pcwszFilePath: PWideChar;
    hFile: THandle;
    pgKnownSubject: Pointer;
  end;
  PWINTRUST_FILE_INFO = ^WINTRUST_FILE_INFO;

  WINTRUST_DATA = record
    cbStruct: DWORD;
    pPolicyCallbackData: Pointer;
    pSIPClientData: Pointer;
    dwUIChoice: DWORD;
    fdwRevocationChecks: DWORD;
    dwUnionChoice: DWORD;
    // R7-P4: the SDK declares the five union members overlapped in ONE
    // pointer slot. The previous declaration listed them as five sequential
    // fields, shifting dwStateAction et al. by 32 bytes (wintrust AV).
    // dwUnionChoice is always WTD_CHOICE_FILE here, so only pFile exists.
    pFile: PWINTRUST_FILE_INFO;
    dwStateAction: DWORD;
    hWVTStateData: THandle;
    pwszURLReference: PWideChar;
    dwProvFlags: DWORD;
    dwUIContext: DWORD;
    pSignatureSettings: Pointer;
  end;
  PWINTRUST_DATA = ^WINTRUST_DATA;

const
  WTD_UI_NONE = 2;
  WTD_REVOKE_NONE = 0;
  WTD_CHOICE_FILE = 1;
  WTD_STATEACTION_VERIFY = 1;
  WTD_STATEACTION_CLOSE = 2;
  // BIZ-R3-018: force WinVerifyTrust to only use cached URLs (no live CRL/OCSP
  // network fetch) so slow networks never stall UI/main thread across plugins.
  WTD_CACHE_ONLY_URL_RETRIEVAL = $40;

function WinVerifyTrust(hwnd: THandle; pgActionID: PGUID; pWVTData: Pointer): Longint;
  stdcall; external 'wintrust.dll' name 'WinVerifyTrust';

function GetFinalPathNameByHandleW(hFile: THandle; lpszFilePath: PWideChar;
  cchFilePath: DWORD; dwFlags: DWORD): DWORD; stdcall;
  external kernel32 name 'GetFinalPathNameByHandleW';

function ResolveFinalWinPath(const APath: string; out AFinalPath: string): Boolean;
var
  LH: THandle;
  LNeed: DWORD;
  LBuf: string;
begin
  Result := False;
  AFinalPath := '';
  LH := CreateFileW(PChar(APath), 0,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil,
    OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
  if LH = INVALID_HANDLE_VALUE then
    Exit;
  try
    LNeed := GetFinalPathNameByHandleW(LH, nil, 0, 0);
    if LNeed = 0 then
      Exit;
    SetLength(LBuf, LNeed);
    LNeed := GetFinalPathNameByHandleW(LH, PChar(LBuf), LNeed, 0);
    if LNeed = 0 then
      Exit;
    SetLength(LBuf, LNeed);
    if LBuf.StartsWith('\\?\UNC\', True) then
      LBuf := '\\' + LBuf.Substring(8)
    else if LBuf.StartsWith('\\?\', True) then
      LBuf := LBuf.Substring(4);
    AFinalPath := ExcludeTrailingPathDelimiter(LBuf);
    Result := AFinalPath <> '';
  finally
    CloseHandle(LH);
  end;
end;

function OpenDllReadPinHandle(const ADllPath: string; out APinHandle: THandle): Boolean;
begin
  // Hold a read-only handle with FILE_SHARE_READ only (no write/delete share)
  // across trust verification and LoadLibraryEx to close the TOCTOU swap window.
  APinHandle := CreateFileW(PChar(ADllPath), GENERIC_READ, FILE_SHARE_READ, nil,
    OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  Result := APinHandle <> INVALID_HANDLE_VALUE;
end;
{$ENDIF}

function IsValidPluginPathWithinDir(const APath, APluginsDir, AExpectedExt: string): Boolean;
var
  CanonicalPath, PluginsCanonical, TailPath: string;
  {$IFDEF MSWINDOWS}
  FinalFile, FinalPluginsDir: string;
  {$ENDIF}
begin
  try
    if Trim(APath) = '' then
      Exit(False);

    CanonicalPath := TPath.GetFullPath(APath);
    PluginsCanonical := ExcludeTrailingPathDelimiter(TPath.GetFullPath(APluginsDir));

    // Reject NTFS Alternate Data Streams (any ':' after drive prefix "C:").
    if (Length(CanonicalPath) >= 2) and (CanonicalPath[2] = ':') then
      TailPath := CanonicalPath.Substring(2)
    else
      TailPath := CanonicalPath;
    if TailPath.Contains(':') then
      Exit(False);

    // Must be strictly inside PluginsCanonical (case-insensitive on Windows).
    Result := CanonicalPath.StartsWith(PluginsCanonical + TPath.DirectorySeparatorChar, True);

    // Extension check on canonicalized path.
    if Result then
      Result := SameText(TPath.GetExtension(CanonicalPath), AExpectedExt);

    {$IFDEF MSWINDOWS}
    // Resolve symlinks / junctions when target exists so reparse points cannot escape APluginsDir.
    if Result and FileExists(CanonicalPath) then
    begin
      if (not ResolveFinalWinPath(PluginsCanonical, FinalPluginsDir)) or
         (not ResolveFinalWinPath(CanonicalPath, FinalFile)) then
        Exit(False);
      Result := FinalFile.StartsWith(FinalPluginsDir + TPath.DirectorySeparatorChar, True) and
                SameText(TPath.GetExtension(FinalFile), AExpectedExt);
    end;
    {$ENDIF}
  except
    on E: Exception do
      Result := False;
  end;
end;

function VerifyPluginSignatureAgainstWintrust(const APath: string; out ATrustStatus: Longint): Boolean;
{$IFDEF MSWINDOWS}
var
  FileInfo: WINTRUST_FILE_INFO;
  TrustData: WINTRUST_DATA;
  ActionId: TGUID;
  // R7-P4: the path buffer must outlive both WinVerifyTrust calls.
  LPathW: WideString;
begin
  ATrustStatus := 0;
  if not FileExists(APath) then
  begin
    ATrustStatus := Longint($80070002); // ERROR_FILE_NOT_FOUND
    Exit(False);
  end;

  LPathW := WideString(APath);
  FillChar(FileInfo, SizeOf(FileInfo), 0);
  FileInfo.cbStruct := SizeOf(FileInfo);
  FileInfo.pcwszFilePath := PWideChar(LPathW);

  FillChar(TrustData, SizeOf(TrustData), 0);
  TrustData.cbStruct := SizeOf(TrustData);
  TrustData.dwUIChoice := WTD_UI_NONE;
  TrustData.fdwRevocationChecks := WTD_REVOKE_NONE;
  TrustData.dwUnionChoice := WTD_CHOICE_FILE;
  TrustData.pFile := @FileInfo;
  TrustData.dwStateAction := WTD_STATEACTION_VERIFY;
  TrustData.dwProvFlags := WTD_CACHE_ONLY_URL_RETRIEVAL;

  ActionId := WINTRUST_ACTION_GENERIC_VERIFY_V2;
  ATrustStatus := WinVerifyTrust(INVALID_HANDLE_VALUE, @ActionId, @TrustData);

  TrustData.dwStateAction := WTD_STATEACTION_CLOSE;
  WinVerifyTrust(INVALID_HANDLE_VALUE, @ActionId, @TrustData);

  Result := (ATrustStatus = 0);
  if not Result then
  begin
    if DeepBase.Logging.Logger <> nil then
      DeepBase.Logging.Logger.Warn(Format('Plugin signature verification failed (0x%.8x): %s',
        [Cardinal(ATrustStatus), APath]), 'Plugin');
  end;
end;
{$ELSE}
begin
  ATrustStatus := Longint($80092026);
  if DeepBase.Logging.Logger <> nil then
    DeepBase.Logging.Logger.Warn('Plugin signature verification not available on this platform (fail-closed): ' + APath, 'Plugin');
  Result := False;
end;
{$ENDIF}

function VerifyPluginDllTrust(const APath: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier; out AReason: string): Boolean;
var
  LManifestReason: string;
  LTrustStatus: Longint;
begin
  Result := False;
  AReason := '';
  LManifestReason := '';

  // When host injects a pinned DllTrustVerifier (e.g. RSA-2048 signed manifest
  // + SHA-256 + anti-rollback + expiry), it is authoritative: do NOT fall back
  // to unpinned WinVerifyTrust on rejection.
  if ADllTrustVerifier <> nil then
  begin
    if ADllTrustVerifier.VerifyDllTrust(APath, LManifestReason) then
      Exit(True);
    AReason := Format('DLL trust verification failed (%s): %s', [LManifestReason, APath]);
    Exit(False);
  end;

  LTrustStatus := 0;
  if VerifyPluginSignatureAgainstWintrust(APath, LTrustStatus) then
    Exit(True);

  AReason := Format('DLL trust verification failed (no manifest verifier; WinVerifyTrust: 0x%.8x): %s',
    [Cardinal(LTrustStatus), APath]);
end;

end.

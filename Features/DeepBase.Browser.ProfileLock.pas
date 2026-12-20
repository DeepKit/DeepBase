unit DeepBase.Browser.ProfileLock;

{ ============================================================================
  DeepBase.Browser.ProfileLock - Windows WebView2 Profile Lock Probe & Wait

  Description: Generalized pure-RTL (zero VCL/Forms) WebView2 user-data-folder
               exclusive lock probe, fail-closed unknown state handling,
               monotonic-clock wait loop, STA-safe Win32 message pumping, and
               canonical directory re-entry guard.
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes;

type
  /// <summary>Tri-state result of probing a WebView2 profile directory.</summary>
  TWebViewProfileLockState = (
    wplReleased,  // Lock files absent or exclusively openable
    wplHeld,      // Exclusive open failed with sharing / lock violation
    wplUnknown    // Other error (access denied / delete-pending): fail closed
  );

  TWebViewProfilePumpProc = reference to procedure;

function WebViewProfileLockCandidates(const AProfileDir: string): TArray<string>;
function ProbeWebViewProfileLock(const AProfileDir: string): TWebViewProfileLockState;
function IsWebViewProfileReleased(const AProfileDir: string): Boolean;
function WaitWebViewProfileReleased(const AProfileDir: string;
  ATimeoutMs: Integer; APollIntervalMs: Integer = 50;
  APumpProc: TWebViewProfilePumpProc = nil): Boolean;
function IsWebViewProfileWaitActive(const AProfileDir: string): Boolean;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.Diagnostics,
  System.Generics.Collections,
  System.SyncObjs,
  System.IOUtils,
  DeepBase.Logging;

var
  GWaitGuard: TCriticalSection;
  GWaitingDirs: TDictionary<string, Boolean>;

function WaitKeyOf(const AProfileDir: string): string;
begin
  Result := LowerCase(ExcludeTrailingPathDelimiter(Trim(AProfileDir)));
end;

function EnterWait(const AKey: string): Boolean;
begin
  GWaitGuard.Enter;
  try
    Result := not GWaitingDirs.ContainsKey(AKey);
    if Result then
      GWaitingDirs.AddOrSetValue(AKey, True);
  finally
    GWaitGuard.Leave;
  end;
end;

procedure LeaveWait(const AKey: string);
begin
  GWaitGuard.Enter;
  try
    GWaitingDirs.Remove(AKey);
  finally
    GWaitGuard.Leave;
  end;
end;

function IsWebViewProfileWaitActive(const AProfileDir: string): Boolean;
var
  LKey: string;
begin
  LKey := WaitKeyOf(AProfileDir);
  if LKey = '' then
    Exit(False);
  GWaitGuard.Enter;
  try
    Result := GWaitingDirs.ContainsKey(LKey);
  finally
    GWaitGuard.Leave;
  end;
end;

function WebViewProfileLockCandidates(const AProfileDir: string): TArray<string>;
var
  LBase: string;
  LWebView: string;
begin
  Result := nil;
  LBase := Trim(AProfileDir);
  if LBase = '' then
    Exit;
  if SameText(ExtractFileName(ExcludeTrailingPathDelimiter(LBase)), 'EBWebView') then
    LWebView := ExcludeTrailingPathDelimiter(LBase)
  else
    LWebView := TPath.Combine(LBase, 'EBWebView');
  Result := TArray<string>.Create(
    TPath.Combine(LWebView, 'Default\LOCK'),
    TPath.Combine(LWebView, 'lockfile'),
    TPath.Combine(LWebView, 'SingletonLock'),
    TPath.Combine(LWebView, 'SingletonCookie'));
end;

{$IFDEF MSWINDOWS}
function ProbeFileLock(const APath: string; out AHeld: Boolean): Boolean;
var
  LAttr: DWORD;
  LErr: DWORD;
  LHandle: THandle;
begin
  Result := False;
  AHeld := False;
  // Use GetFileAttributesW directly: TFile.Exists folds ERROR_ACCESS_DENIED into False.
  LAttr := GetFileAttributesW(PWideChar(APath));
  if LAttr = INVALID_FILE_ATTRIBUTES then
  begin
    LErr := GetLastError;
    Result := (LErr = ERROR_FILE_NOT_FOUND) or (LErr = ERROR_PATH_NOT_FOUND);
    Exit;
  end;
  if (LAttr and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
    Exit(False);
  LHandle := CreateFileW(PWideChar(APath), GENERIC_READ, 0, nil, OPEN_EXISTING,
    FILE_ATTRIBUTE_NORMAL, 0);
  if LHandle <> INVALID_HANDLE_VALUE then
  begin
    CloseHandle(LHandle);
    Exit(True);
  end;
  LErr := GetLastError;
  if (LErr = ERROR_SHARING_VIOLATION) or (LErr = ERROR_LOCK_VIOLATION) then
  begin
    AHeld := True;
    Exit(True);
  end;
  Logger.WarnFmt('webview_profile_lock_probe_inconclusive err=%d file=%s',
    [Integer(LErr), APath], 'Browser.ProfileLock');
end;
{$ENDIF}

function ProbeWebViewProfileLock(const AProfileDir: string): TWebViewProfileLockState;
{$IFDEF MSWINDOWS}
var
  LPath: string;
  LConclusive: Boolean;
  LHeld: Boolean;
{$ENDIF}
begin
  Result := wplReleased;
  {$IFDEF MSWINDOWS}
  for LPath in WebViewProfileLockCandidates(AProfileDir) do
  begin
    LConclusive := ProbeFileLock(LPath, LHeld);
    if not LConclusive then
      Exit(wplUnknown);
    if LHeld then
      Exit(wplHeld);
  end;
  {$ENDIF}
end;

function IsWebViewProfileReleased(const AProfileDir: string): Boolean;
begin
  Result := ProbeWebViewProfileLock(AProfileDir) = wplReleased;
end;

procedure DefaultPumpMessages;
{$IFDEF MSWINDOWS}
var
  LMsg: TMsg;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  if TThread.CurrentThread.ThreadID = MainThreadID then
  begin
    // Pump queued STA messages without pulling Vcl.Forms into the headless package.
    while PeekMessageW(LMsg, 0, 0, 0, PM_REMOVE) do
    begin
      TranslateMessage(LMsg);
      DispatchMessageW(LMsg);
    end;
  end;
  {$ENDIF}
  CheckSynchronize(0);
end;

function WaitWebViewProfileReleased(const AProfileDir: string;
  ATimeoutMs: Integer; APollIntervalMs: Integer;
  APumpProc: TWebViewProfilePumpProc): Boolean;
var
  LKey: string;
  LWatch: TStopwatch;
  LWaited: Int64;
  LPollMs: Integer;
  LState: TWebViewProfileLockState;
begin
  LKey := WaitKeyOf(AProfileDir);
  if LKey = '' then
    Exit(True);
  // Same-directory re-entry guard prevents nested message pumping deadlocks.
  if not EnterWait(LKey) then
  begin
    Logger.WarnFmt('webview_profile_wait_reentrant dir=%s',
      [AProfileDir], 'Browser.ProfileLock');
    Exit(False);
  end;
  try
    if APollIntervalMs < 1 then
      LPollMs := 1
    else
      LPollMs := APollIntervalMs;
    LWatch := TStopwatch.StartNew;
    while True do
    begin
      LState := ProbeWebViewProfileLock(AProfileDir);
      Result := LState = wplReleased;
      LWaited := LWatch.ElapsedMilliseconds;
      if Result or (LWaited >= ATimeoutMs) then
        Break;
      Sleep(LPollMs);
      if Assigned(APumpProc) then
        APumpProc()
      else
        DefaultPumpMessages;
    end;
    if not Result then
      Logger.WarnFmt('webview_profile_still_locked waited=%dms state=%d dir=%s',
        [Integer(LWaited), Ord(LState), AProfileDir], 'Browser.ProfileLock')
    else if LWaited > 0 then
      Logger.DebugFmt('webview_profile_released waited=%dms dir=%s',
        [Integer(LWaited), AProfileDir], 'Browser.ProfileLock');
  finally
    LeaveWait(LKey);
  end;
end;

initialization
  GWaitGuard := TCriticalSection.Create;
  GWaitingDirs := TDictionary<string, Boolean>.Create;

finalization
  FreeAndNil(GWaitingDirs);
  FreeAndNil(GWaitGuard);

end.

unit DeepBase.Platform.Win32.Focus;

{ ============================================================================
  DeepBase.Platform.Win32.Focus - Win32 Focus, Hung-Window & UIPI Probe Guard

  Description: Pure Win32 RTL (zero Vcl.Forms) foreground verification, hung
               window detection, token integrity level (UIPI) fail-closed
               probing, and AttachThreadInput-safe foreground activation with
               strict finally detach.
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Diagnostics,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.Logging;

type
  TWin32IntegrityLevel = (
    wilUnknown,
    wilUntrusted,
    wilLow,
    wilMedium,
    wilMediumPlus,
    wilHigh,
    wilSystem
  );

  TWin32FocusState = record
    TargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    ForegroundHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    TargetPid: Cardinal;
    ForegroundPid: Cardinal;
    IsValidWindow: Boolean;
    IsVisible: Boolean;
    IsIconic: Boolean;
    IsHung: Boolean;
    IsForegroundOrChild: Boolean;
    TargetIntegrity: TWin32IntegrityLevel;
    CallerIntegrity: TWin32IntegrityLevel;
    UipiBlocked: Boolean;
    DpiScalePct: Integer;
  end;

  IWin32FocusBackend = interface
    ['{9A1D4B72-3C5E-48F1-A2B6-7D4E9C10B201}']
    function ProbeWindow(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): TWin32FocusState;
    function RequestForeground(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
      out AError: string): Boolean;
  end;

  TWin32SystemFocusBackend = class(TInterfacedObject, IWin32FocusBackend)
  private
    {$IFDEF MSWINDOWS}
    function ReadIntegrityLevel(AProcessHandle: THandle;
      out AAccessDenied: Boolean): TWin32IntegrityLevel;
    function ReadProcessIntegrityByPid(APid: Cardinal;
      out AAccessDenied: Boolean): TWin32IntegrityLevel;
    {$ENDIF}
  public
    function ProbeWindow(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): TWin32FocusState;
    function RequestForeground(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
      out AError: string): Boolean;
  end;

  TWin32FocusGuard = class
  private
    FBackend: IWin32FocusBackend;
  public
    constructor Create(const ABackend: IWin32FocusBackend = nil);
    function ProbeWindow(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): TWin32FocusState;
    function IsUipiBlocked(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
    function TryEnsureForeground(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
      ATimeoutMs: Integer; out AState: TWin32FocusState; out AError: string): Boolean;
    class function IsHigherIntegrity(ACandidate, ABaseline: TWin32IntegrityLevel): Boolean; static;
    class function IsForeignTargetBlocked(ACallerPid, ATargetPid: Cardinal;
      ACallerIntegrity, ATargetIntegrity: TWin32IntegrityLevel;
      AAccessDenied: Boolean): Boolean; static;
    class function IntegrityLevelFromRid(ARid: Cardinal): TWin32IntegrityLevel; static;
  end;

implementation

{$IFDEF MSWINDOWS}
const
  PROCESS_QUERY_LIMITED_INFORMATION_LOCAL = $1000;
  SECURITY_MANDATORY_UNTRUSTED_RID = $0000;
  SECURITY_MANDATORY_LOW_RID = $1000;
  SECURITY_MANDATORY_MEDIUM_RID = $2000;
  SECURITY_MANDATORY_MEDIUM_PLUS_RID = $2100;
  SECURITY_MANDATORY_HIGH_RID = $3000;
  SECURITY_MANDATORY_SYSTEM_RID = $4000;

type
  TTokenMandatoryLabelRec = record
    SidAndAttrs: TSidAndAttributes;
  end;
  PTokenMandatoryLabelRec = ^TTokenMandatoryLabelRec;

function IsHungAppWindow(hWnd: HWND): BOOL; stdcall;
  external user32 name 'IsHungAppWindow';

var
  GCallerIntegrity: TWin32IntegrityLevel = wilUnknown;
{$ENDIF}

{ TWin32SystemFocusBackend }

{$IFDEF MSWINDOWS}
function TWin32SystemFocusBackend.ReadIntegrityLevel(
  AProcessHandle: THandle; out AAccessDenied: Boolean): TWin32IntegrityLevel;
var
  LToken: THandle;
  LNeed: DWORD;
  LBuf: TBytes;
  LLabel: PTokenMandatoryLabelRec;
  LCountPtr: PUCHAR;
  LRidPtr: PDWORD;
begin
  AAccessDenied := False;
  Result := wilUnknown;
  if AProcessHandle = 0 then
    Exit;
  LToken := 0;
  if not OpenProcessToken(AProcessHandle, TOKEN_QUERY, LToken) then
  begin
    if GetLastError = ERROR_ACCESS_DENIED then
      AAccessDenied := True;
    Exit;
  end;
  try
    LNeed := 0;
    GetTokenInformation(LToken, TokenIntegrityLevel, nil, 0, LNeed);
    if LNeed = 0 then
    begin
      if GetLastError = ERROR_ACCESS_DENIED then
        AAccessDenied := True;
      Exit;
    end;
    SetLength(LBuf, LNeed);
    if not GetTokenInformation(LToken, TokenIntegrityLevel, @LBuf[0], LNeed, LNeed) then
    begin
      if GetLastError = ERROR_ACCESS_DENIED then
        AAccessDenied := True;
      Exit;
    end;
    LLabel := PTokenMandatoryLabelRec(@LBuf[0]);
    if (LLabel = nil) or (LLabel^.SidAndAttrs.Sid = nil) then
      Exit;
    LCountPtr := GetSidSubAuthorityCount(LLabel^.SidAndAttrs.Sid);
    if (LCountPtr = nil) or (LCountPtr^ = 0) then
      Exit;
    LRidPtr := GetSidSubAuthority(LLabel^.SidAndAttrs.Sid, DWORD(LCountPtr^ - 1));
    if LRidPtr = nil then
      Exit;
    Result := TWin32FocusGuard.IntegrityLevelFromRid(LRidPtr^);
  finally
    CloseHandle(LToken);
  end;
end;

function TWin32SystemFocusBackend.ReadProcessIntegrityByPid(APid: Cardinal;
  out AAccessDenied: Boolean): TWin32IntegrityLevel;
var
  LProc: THandle;
begin
  AAccessDenied := False;
  Result := wilUnknown;
  if APid = 0 then
    Exit;
  LProc := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION_LOCAL, False, APid);
  if LProc = 0 then
  begin
    if GetLastError = ERROR_ACCESS_DENIED then
      AAccessDenied := True;
    Exit;
  end;
  try
    Result := ReadIntegrityLevel(LProc, AAccessDenied);
  finally
    CloseHandle(LProc);
  end;
end;
{$ENDIF}

function TWin32SystemFocusBackend.ProbeWindow(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): TWin32FocusState;
{$IFDEF MSWINDOWS}
var
  LCallerDenied: Boolean;
  LTargetDenied: Boolean;
  LDpi: Cardinal;
{$ENDIF}
begin
  Result := Default(TWin32FocusState);
  Result.TargetHwnd := ATargetHwnd;
  Result.DpiScalePct := 100;
  {$IFDEF MSWINDOWS}
  if (ATargetHwnd = 0) or (not IsWindow(ATargetHwnd)) then
    Exit;
  Result.IsValidWindow := True;
  Result.IsVisible := IsWindowVisible(ATargetHwnd);
  Result.IsIconic := IsIconic(ATargetHwnd);
  Result.IsHung := IsHungAppWindow(ATargetHwnd);
  Result.ForegroundHwnd := GetForegroundWindow;
  if Result.ForegroundHwnd <> 0 then
    // GetForegroundWindow returns the top-level window; check whether Target is it or its descendant.
    Result.IsForegroundOrChild :=
      (Result.ForegroundHwnd = ATargetHwnd) or
      IsChild(Result.ForegroundHwnd, ATargetHwnd);
  GetWindowThreadProcessId(ATargetHwnd, @Result.TargetPid);
  if Result.ForegroundHwnd <> 0 then
    GetWindowThreadProcessId(Result.ForegroundHwnd, @Result.ForegroundPid);
  if GCallerIntegrity = wilUnknown then
    GCallerIntegrity := ReadIntegrityLevel(GetCurrentProcess, LCallerDenied);
  Result.CallerIntegrity := GCallerIntegrity;
  LTargetDenied := False;
  Result.TargetIntegrity := ReadProcessIntegrityByPid(Result.TargetPid, LTargetDenied);
  Result.UipiBlocked := TWin32FocusGuard.IsForeignTargetBlocked(
    GetCurrentProcessId, Result.TargetPid,
    Result.CallerIntegrity, Result.TargetIntegrity, LTargetDenied);
  LDpi := GetDpiForWindow(ATargetHwnd);
  if LDpi > 0 then
    Result.DpiScalePct := Integer((LDpi * 100) div 96);
  {$ENDIF}
end;

function TWin32SystemFocusBackend.RequestForeground(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
  out AError: string): Boolean;
{$IFDEF MSWINDOWS}
var
  LTargetTid: DWORD;
  LCallerTid: DWORD;
  LForeTid: DWORD;
  LForeHwnd: HWND;
  LAttachedCaller: Boolean;
  LAttachedFore: Boolean;
{$ENDIF}
begin
  Result := False;
  AError := '';
  {$IFDEF MSWINDOWS}
  if (ATargetHwnd = 0) or (not IsWindow(ATargetHwnd)) then
  begin
    AError := 'INVALID_WINDOW_HANDLE';
    Exit;
  end;
  if IsHungAppWindow(ATargetHwnd) then
  begin
    AError := 'TARGET_WINDOW_HUNG';
    Exit;
  end;
  if IsIconic(ATargetHwnd) then
    ShowWindow(ATargetHwnd, SW_RESTORE);
  LCallerTid := GetCurrentThreadId;
  LTargetTid := GetWindowThreadProcessId(ATargetHwnd, nil);
  LForeHwnd := GetForegroundWindow;
  if (LForeHwnd <> 0) and (not IsHungAppWindow(LForeHwnd)) then
    LForeTid := GetWindowThreadProcessId(LForeHwnd, nil)
  else
    LForeTid := 0;
  LAttachedCaller := False;
  LAttachedFore := False;
  try
    if (LTargetTid <> 0) and (LTargetTid <> LCallerTid) then
      LAttachedCaller := AttachThreadInput(LCallerTid, LTargetTid, True);
    if (LForeTid <> 0) and (LForeTid <> LCallerTid) and (LForeTid <> LTargetTid) then
      LAttachedFore := AttachThreadInput(LCallerTid, LForeTid, True);
    BringWindowToTop(ATargetHwnd);
    SetForegroundWindow(ATargetHwnd);
    Result := (GetForegroundWindow = ATargetHwnd) or
              IsChild(GetForegroundWindow, ATargetHwnd);
    if not Result then
      AError := 'FOREGROUND_ACTIVATION_REJECTED';
  finally
    if LAttachedFore then
      AttachThreadInput(LCallerTid, LForeTid, False);
    if LAttachedCaller then
      AttachThreadInput(LCallerTid, LTargetTid, False);
  end;
  {$ELSE}
  AError := 'WIN32_ONLY';
  {$ENDIF}
end;

{ TWin32FocusGuard }

constructor TWin32FocusGuard.Create(const ABackend: IWin32FocusBackend);
begin
  inherited Create;
  if ABackend <> nil then
    FBackend := ABackend
  else
    FBackend := TWin32SystemFocusBackend.Create;
end;

class function TWin32FocusGuard.IntegrityLevelFromRid(
  ARid: Cardinal): TWin32IntegrityLevel;
begin
  {$IFDEF MSWINDOWS}
  if ARid >= SECURITY_MANDATORY_SYSTEM_RID then
    Result := wilSystem
  else if ARid >= SECURITY_MANDATORY_HIGH_RID then
    Result := wilHigh
  else if ARid >= SECURITY_MANDATORY_MEDIUM_PLUS_RID then
    Result := wilMediumPlus
  else if ARid >= SECURITY_MANDATORY_MEDIUM_RID then
    Result := wilMedium
  else if ARid >= SECURITY_MANDATORY_LOW_RID then
    Result := wilLow
  else
    Result := wilUntrusted;
  {$ELSE}
  Result := wilUnknown;
  {$ENDIF}
end;

class function TWin32FocusGuard.IsHigherIntegrity(ACandidate,
  ABaseline: TWin32IntegrityLevel): Boolean;
begin
  if (ACandidate = wilUnknown) or (ABaseline = wilUnknown) then
    Exit(False);
  Result := Ord(ACandidate) > Ord(ABaseline);
end;

class function TWin32FocusGuard.IsForeignTargetBlocked(ACallerPid,
  ATargetPid: Cardinal; ACallerIntegrity, ATargetIntegrity: TWin32IntegrityLevel;
  AAccessDenied: Boolean): Boolean;
begin
  if AAccessDenied then
    Exit(True);
  // Fail closed when a foreign PID's integrity token cannot be inspected (e.g., SYSTEM/PPL).
  if (ATargetPid <> 0) and (ATargetPid <> ACallerPid) and
     (ATargetIntegrity = wilUnknown) then
    Exit(True);
  if (ATargetIntegrity <> wilUnknown) and (ACallerIntegrity <> wilUnknown) then
    Exit(IsHigherIntegrity(ATargetIntegrity, ACallerIntegrity));
  Result := False;
end;

function TWin32FocusGuard.ProbeWindow(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): TWin32FocusState;
begin
  Result := FBackend.ProbeWindow(ATargetHwnd);
end;

function TWin32FocusGuard.IsUipiBlocked(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
begin
  Result := ProbeWindow(ATargetHwnd).UipiBlocked;
end;

function TWin32FocusGuard.TryEnsureForeground(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
  ATimeoutMs: Integer; out AState: TWin32FocusState; out AError: string): Boolean;
var
  LWatch: TStopwatch;
  LLimitMs: Int64;
begin
  Result := False;
  AError := '';
  AState := ProbeWindow(ATargetHwnd);
  if not AState.IsValidWindow then
  begin
    AError := 'INVALID_WINDOW_HANDLE';
    Exit;
  end;
  if AState.UipiBlocked then
  begin
    AError := 'UIPI_BLOCKED';
    Exit;
  end;
  if AState.IsHung then
  begin
    AError := 'TARGET_WINDOW_HUNG';
    Exit;
  end;
  if AState.IsVisible and (not AState.IsIconic) and AState.IsForegroundOrChild then
    Exit(True);

  LLimitMs := ATimeoutMs;
  if LLimitMs < 0 then
    LLimitMs := 0;
  LWatch := TStopwatch.StartNew;
  while True do
  begin
    if FBackend.RequestForeground(ATargetHwnd, AError) then
    begin
      AState := ProbeWindow(ATargetHwnd);
      if AState.UipiBlocked then
      begin
        AError := 'UIPI_BLOCKED';
        Exit(False);
      end;
      if AState.IsHung then
      begin
        AError := 'TARGET_WINDOW_HUNG';
        Exit(False);
      end;
      if AState.IsForegroundOrChild then
      begin
        AError := '';
        Exit(True);
      end;
    end;
    if LWatch.ElapsedMilliseconds >= LLimitMs then
      Break;
    Sleep(20);
  end;
  if AError = '' then
    AError := 'FOREGROUND_TIMEOUT';
  Logger.DebugFmt('win32_focus_failed hwnd=%d err=%s',
    [Int64(ATargetHwnd), AError], 'Platform.Win32.Focus');
end;

end.

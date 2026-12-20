unit DeepBase.Platform.Win32.Ime;

{ ============================================================================
  DeepBase.Platform.Win32.Ime - Win32 IME Composition Probe & Suspend/Restore

  Description: Pure Win32 RTL (zero Vcl.Forms) IME state snapshot, active
               composition detection (ImmGetContext/ImmGetCompositionStringW
               for same-thread windows), timeout-bounded WM_IME_CONTROL
               suspend/restore via SendMessageTimeoutW(SMTO_ABORTIFHUNG).
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.Messages,
  Winapi.Imm,
  {$ENDIF}
  DeepBase.Logging;

type
  TWin32ImeSnapshot = record
    TargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    ImeWnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    WasOpen: Boolean;
    ConversionMode: Cardinal;
    HasActiveComposition: Boolean;
    Captured: Boolean;
  end;

  IWin32ImeBackend = interface
    ['{7B3E2A19-4C8D-4E55-9A12-6F0C8D4B3E02}']
    function ProbeSnapshot(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
      ATimeoutMs: Cardinal): TWin32ImeSnapshot;
    function SetOpenStatus(const ASnapshot: TWin32ImeSnapshot; AOpen: Boolean;
      ATimeoutMs: Cardinal): Boolean;
    function SetConversionMode(const ASnapshot: TWin32ImeSnapshot; AMode: Cardinal;
      ATimeoutMs: Cardinal): Boolean;
  end;

  TWin32SystemImeBackend = class(TInterfacedObject, IWin32ImeBackend)
  public
    function ProbeSnapshot(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
      ATimeoutMs: Cardinal): TWin32ImeSnapshot;
    function SetOpenStatus(const ASnapshot: TWin32ImeSnapshot; AOpen: Boolean;
      ATimeoutMs: Cardinal): Boolean;
    function SetConversionMode(const ASnapshot: TWin32ImeSnapshot; AMode: Cardinal;
      ATimeoutMs: Cardinal): Boolean;
  end;

  IWin32ImeGuard = interface
    ['{5C2F8D41-7E3A-4B90-8C15-2D9E4A6F1B03}']
    function ProbeSnapshot(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): TWin32ImeSnapshot;
    function IsComposing(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
    function TrySuspendForDirectInput(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
      AAbortIfComposing: Boolean; out ASnapshot: TWin32ImeSnapshot;
      out AError: string): Boolean;
    procedure Restore(const ASnapshot: TWin32ImeSnapshot);
  end;

  TWin32ImeGuard = class(TInterfacedObject, IWin32ImeGuard)
  private
    FBackend: IWin32ImeBackend;
    FTimeoutMs: Cardinal;
  public
    constructor Create(const ABackend: IWin32ImeBackend = nil;
      ATimeoutMs: Cardinal = 150);
    function ProbeSnapshot(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): TWin32ImeSnapshot;
    function IsComposing(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
    function TrySuspendForDirectInput(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
      AAbortIfComposing: Boolean; out ASnapshot: TWin32ImeSnapshot;
      out AError: string): Boolean;
    procedure Restore(const ASnapshot: TWin32ImeSnapshot);
  end;

implementation

{$IFDEF MSWINDOWS}
const
  IMC_GETCONVERSIONMODE = $0001;
  IMC_SETCONVERSIONMODE = $0002;
  IMC_GETOPENSTATUS     = $0005;
  IMC_SETOPENSTATUS     = $0006;
{$ENDIF}

{ TWin32SystemImeBackend }

function TWin32SystemImeBackend.ProbeSnapshot(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
  ATimeoutMs: Cardinal): TWin32ImeSnapshot;
{$IFDEF MSWINDOWS}
var
  LRes: DWORD_PTR;
  LHImc: HIMC;
  LCompBytes: Longint;
  LTargetTid: DWORD;
{$ENDIF}
begin
  Result := Default(TWin32ImeSnapshot);
  Result.TargetHwnd := ATargetHwnd;
  {$IFDEF MSWINDOWS}
  if (ATargetHwnd = 0) or (not IsWindow(ATargetHwnd)) then
    Exit;
  Result.ImeWnd := ImmGetDefaultIMEWnd(ATargetHwnd);
  if Result.ImeWnd <> 0 then
  begin
    LRes := 0;
    if SendMessageTimeoutW(Result.ImeWnd, WM_IME_CONTROL, IMC_GETOPENSTATUS, 0,
      SMTO_ABORTIFHUNG, ATimeoutMs, @LRes) <> 0 then
    begin
      Result.WasOpen := LRes <> 0;
      Result.Captured := True;
    end;
    LRes := 0;
    if SendMessageTimeoutW(Result.ImeWnd, WM_IME_CONTROL, IMC_GETCONVERSIONMODE, 0,
      SMTO_ABORTIFHUNG, ATimeoutMs, @LRes) <> 0 then
    begin
      Result.ConversionMode := Cardinal(LRes);
      Result.Captured := True;
    end;
  end;

  // Thread boundary: WM_IME_CONTROL (IMC_GETOPENSTATUS/IMC_SETOPENSTATUS) works
  // cross-process, whereas ImmGetContext/ImmGetCompositionStringW only inspects
  // active composition text for same-thread windows without attaching thread input.
  LTargetTid := GetWindowThreadProcessId(ATargetHwnd, nil);
  if LTargetTid = GetCurrentThreadId then
  begin
    LHImc := ImmGetContext(ATargetHwnd);
    if LHImc <> 0 then
    try
      LCompBytes := ImmGetCompositionStringW(LHImc, GCS_COMPSTR, nil, 0);
      Result.HasActiveComposition := LCompBytes > 0;
    finally
      ImmReleaseContext(ATargetHwnd, LHImc);
    end;
  end;
  {$ENDIF}
end;

function TWin32SystemImeBackend.SetOpenStatus(const ASnapshot: TWin32ImeSnapshot;
  AOpen: Boolean; ATimeoutMs: Cardinal): Boolean;
{$IFDEF MSWINDOWS}
var
  LRes: DWORD_PTR;
  LParamVal: LPARAM;
{$ENDIF}
begin
  Result := False;
  {$IFDEF MSWINDOWS}
  if ASnapshot.ImeWnd = 0 then
    Exit;
  if AOpen then
    LParamVal := 1
  else
    LParamVal := 0;
  LRes := 0;
  Result := SendMessageTimeoutW(ASnapshot.ImeWnd, WM_IME_CONTROL,
    IMC_SETOPENSTATUS, LParamVal, SMTO_ABORTIFHUNG, ATimeoutMs, @LRes) <> 0;
  {$ENDIF}
end;

function TWin32SystemImeBackend.SetConversionMode(
  const ASnapshot: TWin32ImeSnapshot; AMode: Cardinal;
  ATimeoutMs: Cardinal): Boolean;
{$IFDEF MSWINDOWS}
var
  LRes: DWORD_PTR;
{$ENDIF}
begin
  Result := False;
  {$IFDEF MSWINDOWS}
  if ASnapshot.ImeWnd = 0 then
    Exit;
  LRes := 0;
  Result := SendMessageTimeoutW(ASnapshot.ImeWnd, WM_IME_CONTROL,
    IMC_SETCONVERSIONMODE, LPARAM(AMode), SMTO_ABORTIFHUNG, ATimeoutMs, @LRes) <> 0;
  {$ENDIF}
end;

{ TWin32ImeGuard }

constructor TWin32ImeGuard.Create(const ABackend: IWin32ImeBackend;
  ATimeoutMs: Cardinal);
begin
  inherited Create;
  if ABackend <> nil then
    FBackend := ABackend
  else
    FBackend := TWin32SystemImeBackend.Create;
  if ATimeoutMs < 10 then
    FTimeoutMs := 10
  else
    FTimeoutMs := ATimeoutMs;
end;

function TWin32ImeGuard.ProbeSnapshot(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): TWin32ImeSnapshot;
begin
  Result := FBackend.ProbeSnapshot(ATargetHwnd, FTimeoutMs);
end;

function TWin32ImeGuard.IsComposing(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
begin
  Result := ProbeSnapshot(ATargetHwnd).HasActiveComposition;
end;

function TWin32ImeGuard.TrySuspendForDirectInput(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
  AAbortIfComposing: Boolean; out ASnapshot: TWin32ImeSnapshot;
  out AError: string): Boolean;
begin
  AError := '';
  ASnapshot := ProbeSnapshot(ATargetHwnd);
  if AAbortIfComposing and ASnapshot.HasActiveComposition then
  begin
    AError := 'IME_ACTIVE_COMPOSITION';
    Exit(False);
  end;
  if ASnapshot.Captured and ASnapshot.WasOpen then
  begin
    if not FBackend.SetOpenStatus(ASnapshot, False, FTimeoutMs) then
      Logger.WarnFmt('win32_ime_suspend_failed hwnd=%d',
        [Int64(ATargetHwnd)], 'Platform.Win32.Ime');
  end;
  Result := True;
end;

procedure TWin32ImeGuard.Restore(const ASnapshot: TWin32ImeSnapshot);
begin
  if not ASnapshot.Captured then
    Exit;
  if ASnapshot.WasOpen then
    FBackend.SetOpenStatus(ASnapshot, True, FTimeoutMs);
  if ASnapshot.ConversionMode <> 0 then
    FBackend.SetConversionMode(ASnapshot, ASnapshot.ConversionMode, FTimeoutMs);
end;

end.

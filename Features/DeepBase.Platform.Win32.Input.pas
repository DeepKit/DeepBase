unit DeepBase.Platform.Win32.Input;

{ ============================================================================
  DeepBase.Platform.Win32.Input - Generalized Win32 Multi-Monitor Input Driver

  Description: Pure Win32 RTL (zero Vcl.Forms) input driver providing:
               - Negative-origin multi-monitor virtual-desktop normalization
               - Fine-grained hover-settle abort slicing (0 click on abort)
               - UTF-16 Unicode & surrogate-pair KEYEVENTF_UNICODE synthesis
               - Deduplicated shortcut synthesis with strict reverse release
               - UIPI + IME suspend/restore + RAII ClipboardGuard paste path
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Types,
  System.Generics.Collections,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.ClipboardGuard,
  DeepBase.Platform.Win32.Focus,
  DeepBase.Platform.Win32.Ime;

type
  TWin32InputOutcome = (
    wioOk,
    wioAborted,
    wioOutOfBounds,
    wioUipiBlocked,
    wioImeComposing,
    wioClipboardFailed,
    wioDispatchFailed,
    wioUserInterrupted,
    wioDispatchUncertain
  );

  TWin32DispatchPhase = (
    wdpNotDispatched,
    wdpDispatchUncertain,
    wdpDispatched
  );

  TWin32PreClickGuard = record
    FrameRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    GeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    ClientScreenRectPx: TRect;
    LocatedRectPx: TRect;
    ClickPointPx: TPoint;
    Enforced: Boolean;
    RequireLiveForeground: Boolean;
  end;

  TWin32CursorProbeFunc = reference to function(out ACursorPt: TPoint;
    out APointRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
  TWin32CursorWindowProbeFunc = reference to function(out ACursorPt: TPoint;
    out APointHitHwnd, APointRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
  TWin32KeyFocusProbeFunc = reference to function(
    ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    out AFocusHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;

  {$IFDEF MSWINDOWS}
  IWin32InputSink = interface
    ['{4E8A1C35-9B2D-4F77-A610-3C5E8B9D2A04}']
    function GetVirtualDesktopBounds: TRect;
    function DispatchInputs(const AInputs: TArray<TInput>;
      out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
  end;

  TWin32SendInputSink = class(TInterfacedObject, IWin32InputSink)
  public
    function GetVirtualDesktopBounds: TRect;
    function DispatchInputs(const AInputs: TArray<TInput>;
      out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
  end;
  {$ENDIF}

  TWin32InputDriver = class
  private
    {$IFDEF MSWINDOWS}
    FSink: IWin32InputSink;
    {$ENDIF}
    FFocusGuard: TWin32FocusGuard;
    FOwnsFocusGuard: Boolean;
    FImeGuard: IWin32ImeGuard;
    FClipboardFactory: TFunc<IClipboardGuard>;
    FLastError: string;
    FLastDispatchPhase: TWin32DispatchPhase;
    FCursorProbe: TWin32CursorProbeFunc;
    FCursorWindowProbe: TWin32CursorWindowProbeFunc;
    FKeyFocusProbe: TWin32KeyFocusProbeFunc;
    FTargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    FGeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    function ProbeCursorAndRoot(out ACursorPt: TPoint;
      out APointRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
    function ProbeCursorAndWindows(out ACursorPt: TPoint;
      out APointHitHwnd, APointRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
    function CheckUipi(out AErr: string): Boolean;
    function CheckTargetReadyForKeyInput(ATargetHwnd, AGeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
      AEnforceGeometryFocus: Boolean; out AErr: string): TWin32InputOutcome;
    function WaitHoverSlices(AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>): Boolean;
    {$IFDEF MSWINDOWS}
    function SendOneMouseFlag(AFlag: Cardinal; out AErr: string): TWin32InputOutcome;
    function SendAbsoluteMove(const AScreenPt: TPoint; out AErr: string): TWin32InputOutcome;
    function SendShortcutNoIme(const AVkModifiers: TArray<Word>; AKey: Word;
      out AErr: string): TWin32InputOutcome;
    {$ENDIF}
  public
    constructor Create(
      {$IFDEF MSWINDOWS}const ASink: IWin32InputSink = nil;{$ENDIF}
      AFocusGuard: TWin32FocusGuard = nil;
      const AImeGuard: IWin32ImeGuard = nil;
      const AClipboardFactory: TFunc<IClipboardGuard> = nil);
    destructor Destroy; override;

    procedure BindTargetWindow(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
    procedure BindGeometryWindow(AGeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
    procedure SetCursorProbe(const AProbe: TWin32CursorProbeFunc);
    procedure SetCursorWindowProbe(const AProbe: TWin32CursorWindowProbeFunc);
    procedure SetKeyFocusProbe(const AProbe: TWin32KeyFocusProbeFunc);
    function HoverMove(const AScreenPt: TPoint): TWin32InputOutcome;
    function MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>): TWin32InputOutcome;
    function MoveAndLeftClickEx(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>; const APreClickGuard: TWin32PreClickGuard;
      out APhase: TWin32DispatchPhase): TWin32InputOutcome;
    function SendUnicodeText(const AText: string): TWin32InputOutcome;
    function SendShortcut(const AVkModifiers: TArray<Word>;
      AKey: Word): TWin32InputOutcome;
    function PasteWithGuard(const AText: string; const AGuard: IClipboardGuard;
      ARestoreDelayMs: Cardinal = 200): TWin32InputOutcome;

    property LastError: string read FLastError;
    property LastDispatchPhase: TWin32DispatchPhase read FLastDispatchPhase;
    property TargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF} read FTargetHwnd;
    property GeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF} read FGeometryHwnd;
  end;

function NormalizeVirtualDesktopPoint(const AScreenPt: TPoint;
  const AVirtualBounds: TRect; out ANormX, ANormY: Integer): Boolean;
function ValidateCursorBeforeLeftDown(const AActualCursorPt: TPoint;
  APointWindowRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
  const AGuard: TWin32PreClickGuard; out AReason: string): Boolean; overload;
function ValidateCursorBeforeLeftDown(const AActualCursorPt: TPoint;
  APointHitHwnd, APointWindowRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
  const AGuard: TWin32PreClickGuard; out AReason: string): Boolean; overload;
{$IFDEF MSWINDOWS}
function BuildUnicodeKeyInputs(const AText: string;
  out AInputs: TArray<TInput>; out AError: string): Boolean;
function BuildShortcutInputs(const AVkModifiers: TArray<Word>; AKey: Word;
  out AInputs: TArray<TInput>; out AError: string): Boolean;
{$ENDIF}

implementation

const
  HOVER_SLICE_MS = 25;
  MOUSEEVENTF_VIRTUALDESK_LOCAL = $4000;
  MAX_UNICODE_INPUT_CHARS = 32768;

function NormalizeVirtualDesktopPoint(const AScreenPt: TPoint;
  const AVirtualBounds: TRect; out ANormX, ANormY: Integer): Boolean;
var
  LWidth: Int64;
  LHeight: Int64;
  LRelX: Int64;
  LRelY: Int64;
begin
  ANormX := 0;
  ANormY := 0;
  LWidth := Int64(AVirtualBounds.Right) - Int64(AVirtualBounds.Left);
  LHeight := Int64(AVirtualBounds.Bottom) - Int64(AVirtualBounds.Top);
  if (LWidth <= 1) or (LHeight <= 1) then
    Exit(False);
  if (AScreenPt.X < AVirtualBounds.Left) or (AScreenPt.X >= AVirtualBounds.Right) or
     (AScreenPt.Y < AVirtualBounds.Top) or (AScreenPt.Y >= AVirtualBounds.Bottom) then
    Exit(False);
  // Shift negative-origin multi-monitor coordinates into [0, 65535].
  LRelX := Int64(AScreenPt.X) - Int64(AVirtualBounds.Left);
  LRelY := Int64(AScreenPt.Y) - Int64(AVirtualBounds.Top);
  ANormX := Integer((LRelX * 65535) div (LWidth - 1));
  ANormY := Integer((LRelY * 65535) div (LHeight - 1));
  Result := True;
end;

function ValidateCursorBeforeLeftDown(const AActualCursorPt: TPoint;
  APointWindowRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
  const AGuard: TWin32PreClickGuard; out AReason: string): Boolean;
begin
  Result := ValidateCursorBeforeLeftDown(AActualCursorPt, APointWindowRootHwnd,
    APointWindowRootHwnd, AGuard, AReason);
end;

function ValidateCursorBeforeLeftDown(const AActualCursorPt: TPoint;
  APointHitHwnd, APointWindowRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
  const AGuard: TWin32PreClickGuard; out AReason: string): Boolean;
var
  LInner: TRect;
begin
  Result := False;
  AReason := '';
  if not PtInRect(AGuard.ClientScreenRectPx, AActualCursorPt) then
  begin
    AReason := 'CURSOR_OUTSIDE_CLIENT_RECT';
    Exit;
  end;
  if (AGuard.LocatedRectPx.Width > 6) and (AGuard.LocatedRectPx.Height > 6) then
  begin
    LInner := AGuard.LocatedRectPx;
    InflateRect(LInner, -2, -2);
    if not PtInRect(LInner, AActualCursorPt) then
    begin
      AReason := 'CURSOR_OUTSIDE_LOCATED_INNER_RECT';
      Exit;
    end;
  end
  else if (AActualCursorPt.X <> AGuard.ClickPointPx.X) or
          (AActualCursorPt.Y <> AGuard.ClickPointPx.Y) then
  begin
    AReason := 'CURSOR_EXACT_POINT_MISMATCH';
    Exit;
  end;
  if (AGuard.FrameRootHwnd <> 0) and (APointWindowRootHwnd <> AGuard.FrameRootHwnd) then
  begin
    AReason := 'CURSOR_WINDOW_ROOT_MISMATCH';
    Exit;
  end;
  if (AGuard.GeometryHwnd <> 0) and (AGuard.GeometryHwnd <> AGuard.FrameRootHwnd) then
  begin
    if (APointHitHwnd = 0) or
       ((APointHitHwnd <> AGuard.GeometryHwnd)
        {$IFDEF MSWINDOWS}and not (IsWindow(AGuard.GeometryHwnd) and IsChild(AGuard.GeometryHwnd, APointHitHwnd)){$ENDIF}) then
    begin
      AReason := 'CURSOR_WINDOW_GEOMETRY_MISMATCH';
      Exit;
    end;
  end;
  Result := True;
end;

{$IFDEF MSWINDOWS}
function BuildUnicodeKeyInputs(const AText: string;
  out AInputs: TArray<TInput>; out AError: string): Boolean;
var
  I: Integer;
  LCode: Word;
  LPos: Integer;
begin
  AInputs := nil;
  AError := '';
  if AText = '' then
    Exit(True);
  if Length(AText) > MAX_UNICODE_INPUT_CHARS then
  begin
    AError := 'TEXT_LENGTH_LIMIT_EXCEEDED';
    Exit(False);
  end;
  I := 1;
  while I <= Length(AText) do
  begin
    LCode := Word(AText[I]);
    if LCode = 0 then
    begin
      AError := 'NUL_CHAR_REJECTED';
      Exit(False);
    end;
    if (LCode >= $D800) and (LCode <= $DBFF) then
    begin
      if (I = Length(AText)) or
         (Word(AText[I + 1]) < $DC00) or (Word(AText[I + 1]) > $DFFF) then
      begin
        AError := 'LONE_SURROGATE_REJECTED';
        Exit(False);
      end;
      Inc(I, 2);
      Continue;
    end;
    if (LCode >= $DC00) and (LCode <= $DFFF) then
    begin
      AError := 'LONE_SURROGATE_REJECTED';
      Exit(False);
    end;
    Inc(I);
  end;
  SetLength(AInputs, Length(AText) * 2);
  LPos := 0;
  for I := 1 to Length(AText) do
  begin
    LCode := Word(AText[I]);
    AInputs[LPos] := Default(TInput);
    AInputs[LPos].Itype := INPUT_KEYBOARD;
    AInputs[LPos].ki.wScan := LCode;
    AInputs[LPos].ki.dwFlags := KEYEVENTF_UNICODE;
    Inc(LPos);
    AInputs[LPos] := Default(TInput);
    AInputs[LPos].Itype := INPUT_KEYBOARD;
    AInputs[LPos].ki.wScan := LCode;
    AInputs[LPos].ki.dwFlags := KEYEVENTF_UNICODE or KEYEVENTF_KEYUP;
    Inc(LPos);
  end;
  Result := True;
end;

function BuildShortcutInputs(const AVkModifiers: TArray<Word>; AKey: Word;
  out AInputs: TArray<TInput>; out AError: string): Boolean;
var
  LMods: TList<Word>;
  LMod: Word;
  I: Integer;
  LPos: Integer;
begin
  AInputs := nil;
  AError := '';
  if AKey = 0 then
  begin
    AError := 'EMPTY_VIRTUAL_KEY';
    Exit(False);
  end;
  LMods := TList<Word>.Create;
  try
    for LMod in AVkModifiers do
      if (LMod <> 0) and (not LMods.Contains(LMod)) then
        LMods.Add(LMod);
    SetLength(AInputs, (LMods.Count * 2) + 2);
    LPos := 0;
    for I := 0 to LMods.Count - 1 do
    begin
      AInputs[LPos] := Default(TInput);
      AInputs[LPos].Itype := INPUT_KEYBOARD;
      AInputs[LPos].ki.wVk := LMods[I];
      Inc(LPos);
    end;
    AInputs[LPos] := Default(TInput);
    AInputs[LPos].Itype := INPUT_KEYBOARD;
    AInputs[LPos].ki.wVk := AKey;
    Inc(LPos);
    AInputs[LPos] := Default(TInput);
    AInputs[LPos].Itype := INPUT_KEYBOARD;
    AInputs[LPos].ki.wVk := AKey;
    AInputs[LPos].ki.dwFlags := KEYEVENTF_KEYUP;
    Inc(LPos);
    // Release modifiers in strict reverse order to prevent stuck keys.
    for I := LMods.Count - 1 downto 0 do
    begin
      AInputs[LPos] := Default(TInput);
      AInputs[LPos].Itype := INPUT_KEYBOARD;
      AInputs[LPos].ki.wVk := LMods[I];
      AInputs[LPos].ki.dwFlags := KEYEVENTF_KEYUP;
      Inc(LPos);
    end;
  finally
    LMods.Free;
  end;
  Result := True;
end;

{ TWin32SendInputSink }

function TWin32SendInputSink.GetVirtualDesktopBounds: TRect;
var
  LLeft: Integer;
  LTop: Integer;
  LWidth: Integer;
  LHeight: Integer;
begin
  LLeft := GetSystemMetrics(SM_XVIRTUALSCREEN);
  LTop := GetSystemMetrics(SM_YVIRTUALSCREEN);
  LWidth := GetSystemMetrics(SM_CXVIRTUALSCREEN);
  LHeight := GetSystemMetrics(SM_CYVIRTUALSCREEN);
  Result := Rect(LLeft, LTop, LLeft + LWidth, LTop + LHeight);
end;

function TWin32SendInputSink.DispatchInputs(const AInputs: TArray<TInput>;
  out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
begin
  ASentCount := 0;
  ALastError := 0;
  if Length(AInputs) = 0 then
    Exit(True);
  ASentCount := SendInput(Cardinal(Length(AInputs)), AInputs[0], SizeOf(TInput));
  Result := ASentCount = Cardinal(Length(AInputs));
  if not Result then
    ALastError := GetLastError;
end;
{$ENDIF}

{ TWin32InputDriver }

constructor TWin32InputDriver.Create(
  {$IFDEF MSWINDOWS}const ASink: IWin32InputSink;{$ENDIF}
  AFocusGuard: TWin32FocusGuard;
  const AImeGuard: IWin32ImeGuard;
  const AClipboardFactory: TFunc<IClipboardGuard>);
begin
  inherited Create;
  {$IFDEF MSWINDOWS}
  if ASink <> nil then
    FSink := ASink
  else
    FSink := TWin32SendInputSink.Create;
  {$ENDIF}
  if AFocusGuard <> nil then
  begin
    FFocusGuard := AFocusGuard;
    FOwnsFocusGuard := False;
  end
  else
  begin
    FFocusGuard := TWin32FocusGuard.Create;
    FOwnsFocusGuard := True;
  end;
  if AImeGuard <> nil then
    FImeGuard := AImeGuard
  else
    FImeGuard := TWin32ImeGuard.Create;
  FClipboardFactory := AClipboardFactory;
  FLastDispatchPhase := wdpNotDispatched;
end;

destructor TWin32InputDriver.Destroy;
begin
  FCursorProbe := nil;
  FKeyFocusProbe := nil;
  if FOwnsFocusGuard then
    FreeAndNil(FFocusGuard);
  FImeGuard := nil;
  {$IFDEF MSWINDOWS}
  FSink := nil;
  {$ENDIF}
  inherited Destroy;
end;

procedure TWin32InputDriver.BindTargetWindow(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
begin
  FGeometryHwnd := 0;
  FTargetHwnd := ATargetHwnd;
end;

procedure TWin32InputDriver.BindGeometryWindow(
  AGeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
begin
  FGeometryHwnd := AGeometryHwnd;
end;

procedure TWin32InputDriver.SetCursorProbe(const AProbe: TWin32CursorProbeFunc);
begin
  FCursorProbe := AProbe;
end;

procedure TWin32InputDriver.SetCursorWindowProbe(const AProbe: TWin32CursorWindowProbeFunc);
begin
  FCursorWindowProbe := AProbe;
end;

procedure TWin32InputDriver.SetKeyFocusProbe(const AProbe: TWin32KeyFocusProbeFunc);
begin
  FKeyFocusProbe := AProbe;
end;

function TWin32InputDriver.ProbeCursorAndWindows(out ACursorPt: TPoint;
  out APointHitHwnd, APointRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
{$IFDEF MSWINDOWS}
var
  LPrevCtx: DPI_AWARENESS_CONTEXT;
  LHitWnd: HWND;
{$ENDIF}
begin
  ACursorPt := Point(0, 0);
  APointHitHwnd := 0;
  APointRootHwnd := 0;
  if Assigned(FCursorWindowProbe) then
    Exit(FCursorWindowProbe(ACursorPt, APointHitHwnd, APointRootHwnd));
  if Assigned(FCursorProbe) then
  begin
    Result := FCursorProbe(ACursorPt, APointRootHwnd);
    if Result then
      APointHitHwnd := APointRootHwnd;
    Exit;
  end;
  {$IFDEF MSWINDOWS}
  LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  if NativeUInt(LPrevCtx) = 0 then
    Exit(False);
  try
    if not GetCursorPos(ACursorPt) then
      Exit(False);
    LHitWnd := WindowFromPoint(ACursorPt);
    APointHitHwnd := LHitWnd;
    if LHitWnd <> 0 then
      APointRootHwnd := GetAncestor(LHitWnd, GA_ROOT);
    Result := True;
  finally
    SetThreadDpiAwarenessContext(LPrevCtx);
  end;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

function TWin32InputDriver.ProbeCursorAndRoot(out ACursorPt: TPoint;
  out APointRootHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF}): Boolean;
var
  LHitHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
begin
  Result := ProbeCursorAndWindows(ACursorPt, LHitHwnd, APointRootHwnd);
end;

function TWin32InputDriver.CheckUipi(out AErr: string): Boolean;
begin
  AErr := '';
  if (FTargetHwnd <> 0) and FFocusGuard.IsUipiBlocked(FTargetHwnd) then
  begin
    AErr := 'UIPI_BLOCKED';
    Exit(False);
  end;
  Result := True;
end;

function TWin32InputDriver.CheckTargetReadyForKeyInput(
  ATargetHwnd, AGeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
  AEnforceGeometryFocus: Boolean; out AErr: string): TWin32InputOutcome;
var
  LState: TWin32FocusState;
  {$IFDEF MSWINDOWS}
  LGuiInfo: TGUIThreadInfo;
  LTid: DWORD;
  LFocusHwnd, LTargetRoot, LFocusRoot: HWND;
  {$ENDIF}
begin
  AErr := '';
  if ATargetHwnd = 0 then
  begin
    AErr := 'TARGET_WINDOW_UNBOUND';
    Exit(wioAborted);
  end;
  LState := FFocusGuard.ProbeWindow(ATargetHwnd);
  if (FTargetHwnd <> ATargetHwnd) or (FGeometryHwnd <> AGeometryHwnd) then
  begin
    AErr := 'TARGET_CHANGED_DURING_PREP';
    Exit(wioAborted);
  end;
  if LState.UipiBlocked then
  begin
    AErr := 'UIPI_BLOCKED';
    Exit(wioUipiBlocked);
  end;
  if not LState.IsValidWindow then
  begin
    AErr := 'INVALID_WINDOW_HANDLE';
    Exit(wioAborted);
  end;
  if LState.IsHung then
  begin
    AErr := 'TARGET_WINDOW_HUNG';
    Exit(wioAborted);
  end;
  if not LState.IsForegroundOrChild then
  begin
    AErr := 'TARGET_NOT_FOREGROUND';
    Exit(wioAborted);
  end;
  {$IFDEF MSWINDOWS}
  if Assigned(FKeyFocusProbe) then
  begin
    LFocusHwnd := 0;
    if (not FKeyFocusProbe(ATargetHwnd, LFocusHwnd)) or (LFocusHwnd = 0) then
    begin
      if (FTargetHwnd <> ATargetHwnd) or (FGeometryHwnd <> AGeometryHwnd) then
        AErr := 'TARGET_CHANGED_DURING_PREP'
      else
        AErr := 'FOCUS_CONTROL_UNAVAILABLE';
      Exit(wioAborted);
    end;
    if (FTargetHwnd <> ATargetHwnd) or (FGeometryHwnd <> AGeometryHwnd) then
    begin
      AErr := 'TARGET_CHANGED_DURING_PREP';
      Exit(wioAborted);
    end;
    if LFocusHwnd <> ATargetHwnd then
    begin
      if not IsWindow(ATargetHwnd) then
      begin
        AErr := 'FOCUS_CONTROL_NOT_IN_TARGET';
        Exit(wioAborted);
      end;
      LTargetRoot := GetAncestor(ATargetHwnd, GA_ROOT);
      LFocusRoot := GetAncestor(LFocusHwnd, GA_ROOT);
      if (not IsChild(ATargetHwnd, LFocusHwnd)) and
         ((LTargetRoot = 0) or (LFocusRoot <> LTargetRoot)) then
      begin
        AErr := 'FOCUS_CONTROL_NOT_IN_TARGET';
        Exit(wioAborted);
      end;
    end;
    if AEnforceGeometryFocus and (AGeometryHwnd <> 0) and (AGeometryHwnd <> ATargetHwnd) and
       (LFocusHwnd <> AGeometryHwnd) and
       (not (IsWindow(AGeometryHwnd) and IsChild(AGeometryHwnd, LFocusHwnd))) then
    begin
      AErr := 'FOCUS_CONTROL_OUTSIDE_GEOMETRY';
      Exit(wioAborted);
    end;
  end
  else
  begin
    if not IsWindow(ATargetHwnd) then
    begin
      AErr := 'INVALID_WINDOW_HANDLE';
      Exit(wioAborted);
    end;
    LTid := GetWindowThreadProcessId(ATargetHwnd, nil);
    if LTid = 0 then
    begin
      AErr := 'TARGET_THREAD_UNAVAILABLE';
      Exit(wioAborted);
    end;
    LGuiInfo := Default(TGUIThreadInfo);
    LGuiInfo.cbSize := SizeOf(LGuiInfo);
    if (not GetGUIThreadInfo(LTid, LGuiInfo)) or (LGuiInfo.hwndFocus = 0) then
    begin
      AErr := 'FOCUS_CONTROL_UNAVAILABLE';
      Exit(wioAborted);
    end;
    LTargetRoot := GetAncestor(ATargetHwnd, GA_ROOT);
    LFocusRoot := GetAncestor(LGuiInfo.hwndFocus, GA_ROOT);
    if (LGuiInfo.hwndFocus <> ATargetHwnd) and
       (not IsChild(ATargetHwnd, LGuiInfo.hwndFocus)) and
       ((LTargetRoot = 0) or (LFocusRoot <> LTargetRoot)) then
    begin
      AErr := 'FOCUS_CONTROL_NOT_IN_TARGET';
      Exit(wioAborted);
    end;
    if AEnforceGeometryFocus and (AGeometryHwnd <> 0) and (AGeometryHwnd <> ATargetHwnd) then
    begin
      if not IsWindow(AGeometryHwnd) then
      begin
        AErr := 'INVALID_GEOMETRY_HANDLE';
        Exit(wioAborted);
      end;
      if not IsChild(ATargetHwnd, AGeometryHwnd) then
      begin
        AErr := 'GEOMETRY_NOT_CHILD_OF_TARGET';
        Exit(wioAborted);
      end;
      if (LGuiInfo.hwndFocus <> AGeometryHwnd) and
         (not IsChild(AGeometryHwnd, LGuiInfo.hwndFocus)) then
      begin
        AErr := 'FOCUS_CONTROL_OUTSIDE_GEOMETRY';
        Exit(wioAborted);
      end;
    end;
  end;
  {$ENDIF}
  if (FTargetHwnd <> ATargetHwnd) or (FGeometryHwnd <> AGeometryHwnd) then
  begin
    AErr := 'TARGET_CHANGED_DURING_PREP';
    Exit(wioAborted);
  end;
  Result := wioOk;
end;

function TWin32InputDriver.WaitHoverSlices(AHoverSettleMs: Cardinal;
  const AAbortCheck: TFunc<Boolean>): Boolean;
var
  LRemaining: Cardinal;
  LStep: Cardinal;
begin
  if Assigned(AAbortCheck) and AAbortCheck() then
    Exit(False);
  LRemaining := AHoverSettleMs;
  while LRemaining > 0 do
  begin
    if LRemaining > HOVER_SLICE_MS then
      LStep := HOVER_SLICE_MS
    else
      LStep := LRemaining;
    Sleep(LStep);
    Dec(LRemaining, LStep);
    if Assigned(AAbortCheck) and AAbortCheck() then
      Exit(False);
  end;
  Result := True;
end;

{$IFDEF MSWINDOWS}
function TWin32InputDriver.SendOneMouseFlag(AFlag: Cardinal;
  out AErr: string): TWin32InputOutcome;
var
  LInputs: TArray<TInput>;
  LSent: Cardinal;
  LLastErr: Cardinal;
begin
  AErr := '';
  SetLength(LInputs, 1);
  LInputs[0] := Default(TInput);
  LInputs[0].Itype := INPUT_MOUSE;
  LInputs[0].mi.dwFlags := AFlag;
  if not FSink.DispatchInputs(LInputs, LSent, LLastErr) then
  begin
    AErr := Format('SENDINPUT_MOUSE_FAILED sent=%d err=%d', [LSent, LLastErr]);
    if LLastErr = ERROR_ACCESS_DENIED then
      Exit(wioUipiBlocked);
    Exit(wioDispatchFailed);
  end;
  Result := wioOk;
end;

function TWin32InputDriver.SendAbsoluteMove(const AScreenPt: TPoint;
  out AErr: string): TWin32InputOutcome;
var
  LBounds: TRect;
  LNormX: Integer;
  LNormY: Integer;
  LInputs: TArray<TInput>;
  LSent: Cardinal;
  LLastErr: Cardinal;
begin
  AErr := '';
  LBounds := FSink.GetVirtualDesktopBounds;
  if not NormalizeVirtualDesktopPoint(AScreenPt, LBounds, LNormX, LNormY) then
  begin
    AErr := Format('POINT_OUT_OF_VIRTUAL_BOUNDS (%d,%d)', [AScreenPt.X, AScreenPt.Y]);
    Exit(wioOutOfBounds);
  end;
  SetLength(LInputs, 1);
  LInputs[0] := Default(TInput);
  LInputs[0].Itype := INPUT_MOUSE;
  LInputs[0].mi.dwFlags := MOUSEEVENTF_ABSOLUTE or MOUSEEVENTF_MOVE or
    MOUSEEVENTF_VIRTUALDESK_LOCAL;
  LInputs[0].mi.dx := LNormX;
  LInputs[0].mi.dy := LNormY;
  if not FSink.DispatchInputs(LInputs, LSent, LLastErr) then
  begin
    AErr := Format('SENDINPUT_MOVE_FAILED sent=%d err=%d', [LSent, LLastErr]);
    if LLastErr = ERROR_ACCESS_DENIED then
      Exit(wioUipiBlocked);
    Exit(wioDispatchFailed);
  end;
  Result := wioOk;
end;

function TWin32InputDriver.SendShortcutNoIme(const AVkModifiers: TArray<Word>;
  AKey: Word; out AErr: string): TWin32InputOutcome;
var
  LInputs: TArray<TInput>;
  LSent: Cardinal;
  LLastErr: Cardinal;
begin
  AErr := '';
  if not BuildShortcutInputs(AVkModifiers, AKey, LInputs, AErr) then
    Exit(wioDispatchFailed);
  if not FSink.DispatchInputs(LInputs, LSent, LLastErr) then
  begin
    AErr := Format('SENDINPUT_SHORTCUT_FAILED sent=%d err=%d', [LSent, LLastErr]);
    if LLastErr = ERROR_ACCESS_DENIED then
      Exit(wioUipiBlocked);
    Exit(wioDispatchFailed);
  end;
  Result := wioOk;
end;
{$ENDIF}

function TWin32InputDriver.HoverMove(const AScreenPt: TPoint): TWin32InputOutcome;
var
  LTarget, LGeo: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
begin
  FLastError := '';
  LTarget := FTargetHwnd;
  LGeo := FGeometryHwnd;
  Result := CheckTargetReadyForKeyInput(LTarget, LGeo, False, FLastError);
  if Result <> wioOk then
    Exit;
  if (FTargetHwnd <> LTarget) or (FGeometryHwnd <> LGeo) then
  begin
    FLastError := 'TARGET_CHANGED_DURING_PREP';
    Exit(wioAborted);
  end;
  {$IFDEF MSWINDOWS}
  Result := SendAbsoluteMove(AScreenPt, FLastError);
  {$ELSE}
  FLastError := 'WIN32_ONLY';
  Result := wioDispatchFailed;
  {$ENDIF}
end;

function TWin32InputDriver.MoveAndLeftClickEx(const AScreenPt: TPoint;
  AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>;
  const APreClickGuard: TWin32PreClickGuard;
  out APhase: TWin32DispatchPhase): TWin32InputOutcome;
{$IFDEF MSWINDOWS}
var
  LCurPt: TPoint;
  LPointHit, LPointRoot: HWND;
  LReason: string;
{$ENDIF}
begin
  FLastError := '';
  APhase := wdpNotDispatched;
  FLastDispatchPhase := wdpNotDispatched;
  if not CheckUipi(FLastError) then
    Exit(wioUipiBlocked);
  if Assigned(AAbortCheck) and AAbortCheck() then
  begin
    FLastError := 'ABORTED_BEFORE_MOVE';
    Exit(wioAborted);
  end;
  {$IFDEF MSWINDOWS}
  Result := SendAbsoluteMove(AScreenPt, FLastError);
  if Result <> wioOk then
    Exit;
  if not WaitHoverSlices(AHoverSettleMs, AAbortCheck) then
  begin
    if APreClickGuard.Enforced then
    begin
      FLastError := 'USER_INTERRUPTED: ABORTED_DURING_HOVER';
      Exit(wioUserInterrupted);
    end;
    FLastError := 'ABORTED_DURING_HOVER';
    Exit(wioAborted);
  end;
  if not CheckUipi(FLastError) then
    Exit(wioUipiBlocked);
  if Assigned(AAbortCheck) and AAbortCheck() then
  begin
    if APreClickGuard.Enforced then
    begin
      FLastError := 'USER_INTERRUPTED: ABORTED_BEFORE_LEFTDOWN';
      Exit(wioUserInterrupted);
    end;
    FLastError := 'ABORTED_BEFORE_LEFTDOWN';
    Exit(wioAborted);
  end;
  // Probe actual cursor and root window last, with zero external callbacks before LEFTDOWN.
  if APreClickGuard.Enforced then
  begin
    if not ProbeCursorAndWindows(LCurPt, LPointHit, LPointRoot) then
    begin
      FLastError := 'CURSOR_PROBE_FAILED';
      Exit(wioUserInterrupted);
    end;
    if not ValidateCursorBeforeLeftDown(LCurPt, LPointHit, LPointRoot, APreClickGuard, LReason) then
    begin
      FLastError := 'USER_INTERRUPTED: ' + LReason;
      Exit(wioUserInterrupted);
    end;
  end;
  if APreClickGuard.RequireLiveForeground and
     ((APreClickGuard.FrameRootHwnd = 0) or (not IsWindow(APreClickGuard.FrameRootHwnd)) or
      (not IsWindowVisible(APreClickGuard.FrameRootHwnd)) or IsIconic(APreClickGuard.FrameRootHwnd) or
      (GetForegroundWindow <> APreClickGuard.FrameRootHwnd)) then
  begin
    FLastError := 'USER_INTERRUPTED: FOREGROUND_LOST_BEFORE_LEFTDOWN';
    Exit(wioUserInterrupted);
  end;
  Result := SendOneMouseFlag(MOUSEEVENTF_LEFTDOWN, FLastError);
  if Result <> wioOk then
    Exit;
  Result := SendOneMouseFlag(MOUSEEVENTF_LEFTUP, FLastError);
  if Result <> wioOk then
  begin
    APhase := wdpDispatchUncertain;
    FLastDispatchPhase := wdpDispatchUncertain;
    var LRetryErr: string := '';
    if SendOneMouseFlag(MOUSEEVENTF_LEFTUP, LRetryErr) = wioOk then
      FLastError := FLastError + ' [compensating_leftup=ok]'
    else
      FLastError := FLastError + ' [compensating_leftup=failed: ' + LRetryErr + ']';
    Exit(wioDispatchUncertain);
  end;
  APhase := wdpDispatched;
  FLastDispatchPhase := wdpDispatched;
  Result := wioOk;
  {$ELSE}
  FLastError := 'WIN32_ONLY';
  Result := wioDispatchFailed;
  {$ENDIF}
end;

function TWin32InputDriver.MoveAndLeftClick(const AScreenPt: TPoint;
  AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>): TWin32InputOutcome;
var
  LGuard: TWin32PreClickGuard;
  LPhase: TWin32DispatchPhase;
begin
  LGuard := Default(TWin32PreClickGuard);
  LGuard.Enforced := False;
  Result := MoveAndLeftClickEx(AScreenPt, AHoverSettleMs, AAbortCheck, LGuard, LPhase);
  if Result = wioDispatchUncertain then
    Result := wioDispatchFailed;
end;

function TWin32InputDriver.SendUnicodeText(const AText: string): TWin32InputOutcome;
{$IFDEF MSWINDOWS}
var
  LInputs: TArray<TInput>;
  LSnap: TWin32ImeSnapshot;
  LSent: Cardinal;
  LLastErr: Cardinal;
  LTarget, LGeo: HWND;
{$ELSE}
var
  LTarget, LGeo: NativeUInt;
{$ENDIF}
begin
  FLastError := '';
  LTarget := FTargetHwnd;
  LGeo := FGeometryHwnd;
  Result := CheckTargetReadyForKeyInput(LTarget, LGeo, True, FLastError);
  if Result <> wioOk then
    Exit;
  if AText = '' then
    Exit(wioOk);
  {$IFDEF MSWINDOWS}
  if not BuildUnicodeKeyInputs(AText, LInputs, FLastError) then
    Exit(wioDispatchFailed);
  LSnap := Default(TWin32ImeSnapshot);
  if (LTarget <> 0) and
     (not FImeGuard.TrySuspendForDirectInput(LTarget, True, LSnap, FLastError)) then
    Exit(wioImeComposing);
  try
    if (FTargetHwnd <> LTarget) or (FGeometryHwnd <> LGeo) then
    begin
      FLastError := 'TARGET_CHANGED_DURING_PREP';
      Exit(wioAborted);
    end;
    Result := CheckTargetReadyForKeyInput(LTarget, LGeo, True, FLastError);
    if Result <> wioOk then
      Exit;
    if (FTargetHwnd <> LTarget) or (FGeometryHwnd <> LGeo) then
    begin
      FLastError := 'TARGET_CHANGED_DURING_PREP';
      Exit(wioAborted);
    end;
    if not FSink.DispatchInputs(LInputs, LSent, LLastErr) then
    begin
      FLastError := Format('SENDINPUT_UNICODE_FAILED sent=%d err=%d', [LSent, LLastErr]);
      if LLastErr = ERROR_ACCESS_DENIED then
        Exit(wioUipiBlocked);
      Exit(wioDispatchFailed);
    end;
    Result := wioOk;
  finally
    if LSnap.Captured then
      FImeGuard.Restore(LSnap);
  end;
  {$ELSE}
  FLastError := 'WIN32_ONLY';
  Result := wioDispatchFailed;
  {$ENDIF}
end;

function TWin32InputDriver.SendShortcut(const AVkModifiers: TArray<Word>;
  AKey: Word): TWin32InputOutcome;
{$IFDEF MSWINDOWS}
var
  LSnap: TWin32ImeSnapshot;
  LTarget, LGeo: HWND;
{$ELSE}
var
  LTarget, LGeo: NativeUInt;
{$ENDIF}
begin
  FLastError := '';
  LTarget := FTargetHwnd;
  LGeo := FGeometryHwnd;
  Result := CheckTargetReadyForKeyInput(LTarget, LGeo, True, FLastError);
  if Result <> wioOk then
    Exit;
  {$IFDEF MSWINDOWS}
  LSnap := Default(TWin32ImeSnapshot);
  if LTarget <> 0 then
    FImeGuard.TrySuspendForDirectInput(LTarget, False, LSnap, FLastError);
  try
    if (FTargetHwnd <> LTarget) or (FGeometryHwnd <> LGeo) then
    begin
      FLastError := 'TARGET_CHANGED_DURING_PREP';
      Exit(wioAborted);
    end;
    Result := CheckTargetReadyForKeyInput(LTarget, LGeo, True, FLastError);
    if Result <> wioOk then
      Exit;
    if (FTargetHwnd <> LTarget) or (FGeometryHwnd <> LGeo) then
    begin
      FLastError := 'TARGET_CHANGED_DURING_PREP';
      Exit(wioAborted);
    end;
    Result := SendShortcutNoIme(AVkModifiers, AKey, FLastError);
  finally
    if LSnap.Captured then
      FImeGuard.Restore(LSnap);
  end;
  {$ELSE}
  FLastError := 'WIN32_ONLY';
  Result := wioDispatchFailed;
  {$ENDIF}
end;

function TWin32InputDriver.PasteWithGuard(const AText: string;
  const AGuard: IClipboardGuard; ARestoreDelayMs: Cardinal): TWin32InputOutcome;
var
  LGuard: IClipboardGuard;
  LSnap: TWin32ImeSnapshot;
  LDelayMs: Cardinal;
  LClipboardWritten: Boolean;
  LTarget, LGeo: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
begin
  FLastError := '';
  if (AGuard <> nil) and (not AGuard.IsSaved) then
  begin
    FLastError := 'CLIPBOARD_BACKUP_UNAVAILABLE';
    Exit(wioClipboardFailed);
  end;
  // Reject unready target before constructing default TClipboardGuard so its destructor never calls EmptyClipboard.
  LTarget := FTargetHwnd;
  LGeo := FGeometryHwnd;
  Result := CheckTargetReadyForKeyInput(LTarget, LGeo, True, FLastError);
  if Result <> wioOk then
    Exit;
  LGuard := AGuard;
  if LGuard = nil then
  begin
    if Assigned(FClipboardFactory) then
      LGuard := FClipboardFactory()
    else
      LGuard := TClipboardGuard.Create;
  end;
  if (LGuard = nil) or (not LGuard.IsSaved) then
  begin
    FLastError := 'CLIPBOARD_BACKUP_UNAVAILABLE';
    Exit(wioClipboardFailed);
  end;

  LSnap := Default(TWin32ImeSnapshot);
  if LTarget <> 0 then
    FImeGuard.TrySuspendForDirectInput(LTarget, False, LSnap, FLastError);
  LClipboardWritten := False;
  try
    if (FTargetHwnd <> LTarget) or (FGeometryHwnd <> LGeo) then
    begin
      FLastError := 'TARGET_CHANGED_DURING_PREP';
      Exit(wioAborted);
    end;
    Result := CheckTargetReadyForKeyInput(LTarget, LGeo, True, FLastError);
    if Result <> wioOk then
      Exit;
    LClipboardWritten := True;
    try
      LGuard.SetContent(AText);
    except
      on E: Exception do
      begin
        FLastError := 'CLIPBOARD_SET_FAILED: ' + E.Message;
        Exit(wioClipboardFailed);
      end;
    end;
    if (FTargetHwnd <> LTarget) or (FGeometryHwnd <> LGeo) then
    begin
      FLastError := 'TARGET_CHANGED_DURING_PREP';
      Exit(wioAborted);
    end;
    Result := CheckTargetReadyForKeyInput(LTarget, LGeo, True, FLastError);
    if Result <> wioOk then
      Exit;
    if (FTargetHwnd <> LTarget) or (FGeometryHwnd <> LGeo) then
    begin
      FLastError := 'TARGET_CHANGED_DURING_PREP';
      Exit(wioAborted);
    end;
    {$IFDEF MSWINDOWS}
    Result := SendShortcutNoIme(TArray<Word>.Create(VK_CONTROL), Ord('V'), FLastError);
    {$ELSE}
    FLastError := 'WIN32_ONLY';
    Result := wioDispatchFailed;
    {$ENDIF}
    if Result = wioOk then
    begin
      LDelayMs := ARestoreDelayMs;
      if LDelayMs > 2000 then
        LDelayMs := 2000;
      if LDelayMs > 0 then
        Sleep(LDelayMs);
    end;
  finally
    if LClipboardWritten then
    try
      LGuard.Restore;
    except
      on E: Exception do
      begin
        FLastError := 'CLIPBOARD_RESTORE_FAILED: ' + E.Message;
        if Result = wioOk then
          Result := wioClipboardFailed;
      end;
    end;
    if LSnap.Captured then
      FImeGuard.Restore(LSnap);
  end;
end;

end.

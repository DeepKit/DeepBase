unit Test.DeepBase.Desktop.W4BKernel;

{ ============================================================================
  Test.DeepBase.Desktop.W4BKernel - Contract Tests for DeepBase W4B Kernel

  Covers:
    1. Focus & UIPI guard: RID mapping, integrity compare, hung/UIPI fail-closed,
       retry loop, timeout, and UIPI zero-activation short-circuit
    2. IME guard: probe snapshot, active composition abort, suspend/restore
    3. Win32 Input driver: negative-origin multi-monitor normalization,
       UTF-16 & surrogate pairs, NUL rejection, deduplicated reverse-release
       shortcuts, hover-abort slicing (0 click), UIPI/IME/ClipboardGuard paste
    4. ClipboardGuard hardening: CreateDeferred avoids host clipboard access,
       GetOriginalContent UTF-16LE decode
    5. TWin32DesktopInputDevice verdict mapping & target HWND binding
    6. TGuiActionEngine W4B extensions: UIPI/hung gate, BuildPreviewFrame (0 click),
       ExecuteDestructive (esHuman/emaChoose + callback + env drift + commit),
       ReconcileUncertainCommit (esHuman/emaChoose + note + store transition)
    7. W4B static package boundary scan (zero Vcl.Forms / FMX / LLM / Browser)
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.IOUtils,
  System.RegularExpressions,
  System.Generics.Collections,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.EHAI.Types,
  DeepBase.ICS.Contracts,
  DeepBase.ClipboardGuard,
  DeepBase.Platform.Win32.Focus,
  DeepBase.Platform.Win32.Ime,
  DeepBase.Platform.Win32.Input,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Engine,
  DeepBase.Desktop.Actor.Locators,
  DeepBase.Desktop.Actor.InputWin32,
  Da001.TestKit;

type
  [TestFixture]
  TTestDesktopW4BKernel = class
  public
    [Test]
    procedure Test_Focus_IntegrityLevelMapping_AndComparison;
    [Test]
    procedure Test_Focus_UipiAndHung_FailClosed_ZeroActivation;
    [Test]
    procedure Test_Focus_RetryLoop_SucceedsAndTimesOut;
    [Test]
    procedure Test_Ime_SuspendAndRestore_AndAbortOnComposition;
    [Test]
    procedure Test_Input_NormalizeVirtualDesktop_NegativeOriginAndBounds;
    [Test]
    procedure Test_Input_BuildUnicodeKeyInputs_CjkSurrogatesAndNulReject;
    [Test]
    procedure Test_Input_BuildShortcutInputs_DedupeAndReverseRelease;
    [Test]
    procedure Test_Input_MoveAndLeftClick_AbortBeforeAndDuringHover_ZeroClick;
    [Test]
    procedure Test_Input_SendUnicodeText_ImeComposingAborts_OpenRestored;
    [Test]
    procedure Test_Input_PasteWithGuard_SavesSetsPastesAndRestores;
    [Test]
    procedure Test_Input_PasteWithGuard_UnsavedGuard_FailsClosed;
    [Test]
    procedure Test_ClipboardGuard_DeferredAndUtf16Decode;
    [Test]
    procedure Test_ClipboardGuard_RestoreWriteFailuresAndFallback;
    [Test]
    procedure Test_ClipboardGuard_IncompleteSaveRefusesOverwriteAndRestoreMissingFails;
    [Test]
    procedure Test_InputWin32Adapter_VerdictMappingAndBindTarget;
    [Test]
    procedure Test_Engine_FocusGuard_BlocksUipiAndHung;
    [Test]
    procedure Test_Engine_BuildPreviewFrame_ZeroClick_EsHumanGate;
    [Test]
    procedure Test_Engine_ExecuteDestructive_EnforcesProvenanceAndCallback;
    [Test]
    procedure Test_Engine_ReconcileUncertainCommit_EnforcesEsHuman;
    [Test]
    procedure Test_Win32SystemBackends_VmSmoke_OwnIntegrityBoundsAndFactory;
    [Test]
    procedure Test_W4BBoundary_NoFormsFmxLlmOrBrowserInW4BUnits;
  end;

implementation

type
  TFakeFocusBackend = class(TInterfacedObject, IWin32FocusBackend)
  public
    State: TWin32FocusState;
    RequestCalls: Integer;
    SucceedOnCall: Integer;
    function ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
    function RequestForeground(ATargetHwnd: HWND; out AError: string): Boolean;
  end;

  TFakeImeBackend = class(TInterfacedObject, IWin32ImeBackend)
  public
    Snap: TWin32ImeSnapshot;
    OpenCalls: TList<Boolean>;
    ModeCalls: TList<Cardinal>;
    constructor Create;
    destructor Destroy; override;
    function ProbeSnapshot(ATargetHwnd: HWND; ATimeoutMs: Cardinal): TWin32ImeSnapshot;
    function SetOpenStatus(const ASnapshot: TWin32ImeSnapshot; AOpen: Boolean;
      ATimeoutMs: Cardinal): Boolean;
    function SetConversionMode(const ASnapshot: TWin32ImeSnapshot; AMode: Cardinal;
      ATimeoutMs: Cardinal): Boolean;
  end;

  TFakeInputSink = class(TInterfacedObject, IWin32InputSink)
  public
    Bounds: TRect;
    Dispatched: TList<TInput>;
    FailDispatch: Boolean;
    FailLastError: Cardinal;
    FailOnDispatchCall: Integer;
    DispatchCallCount: Integer;
    constructor Create;
    destructor Destroy; override;
    function GetVirtualDesktopBounds: TRect;
    function DispatchInputs(const AInputs: TArray<TInput>;
      out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
    function MouseDownCount: Integer;
    function MouseUpCount: Integer;
    function TotalDispatchCount: Integer;
  end;

  TFakeClipboardGuard = class(TInterfacedObject, IClipboardGuard)
  public
    SavedFlag: Boolean;
    SetValue: string;
    SetCalls: Integer;
    RestoreCalls: Integer;
    RaiseOnSet: Boolean;
    RaiseOnRestore: Boolean;
    constructor Create(ASaved: Boolean);
    procedure Save;
    procedure SetContent(const Text: string);
    procedure SetContentBytes(const Fmt: Integer; const Data: TBytes);
    procedure DoPaste;
    procedure Restore;
    function GetOriginalContent: string;
    function IsSaved: Boolean;
  end;

{ TFakeFocusBackend }

function TFakeFocusBackend.ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
begin
  Result := State;
  Result.TargetHwnd := ATargetHwnd;
end;

function TFakeFocusBackend.RequestForeground(ATargetHwnd: HWND;
  out AError: string): Boolean;
begin
  Inc(RequestCalls);
  if (SucceedOnCall > 0) and (RequestCalls >= SucceedOnCall) then
  begin
    State.IsForegroundOrChild := True;
    State.ForegroundHwnd := ATargetHwnd;
    AError := '';
    Exit(True);
  end;
  AError := 'FOREGROUND_ACTIVATION_REJECTED';
  Result := False;
end;

{ TFakeImeBackend }

constructor TFakeImeBackend.Create;
begin
  inherited Create;
  OpenCalls := TList<Boolean>.Create;
  ModeCalls := TList<Cardinal>.Create;
end;

destructor TFakeImeBackend.Destroy;
begin
  FreeAndNil(ModeCalls);
  FreeAndNil(OpenCalls);
  inherited Destroy;
end;

function TFakeImeBackend.ProbeSnapshot(ATargetHwnd: HWND;
  ATimeoutMs: Cardinal): TWin32ImeSnapshot;
begin
  Result := Snap;
  Result.TargetHwnd := ATargetHwnd;
end;

function TFakeImeBackend.SetOpenStatus(const ASnapshot: TWin32ImeSnapshot;
  AOpen: Boolean; ATimeoutMs: Cardinal): Boolean;
begin
  OpenCalls.Add(AOpen);
  Result := True;
end;

function TFakeImeBackend.SetConversionMode(const ASnapshot: TWin32ImeSnapshot;
  AMode: Cardinal; ATimeoutMs: Cardinal): Boolean;
begin
  ModeCalls.Add(AMode);
  Result := True;
end;

{ TFakeInputSink }

constructor TFakeInputSink.Create;
begin
  inherited Create;
  Bounds := Rect(-1920, 0, 1920, 1080);
  Dispatched := TList<TInput>.Create;
  FailLastError := ERROR_INVALID_PARAMETER;
end;

destructor TFakeInputSink.Destroy;
begin
  FreeAndNil(Dispatched);
  inherited Destroy;
end;

function TFakeInputSink.GetVirtualDesktopBounds: TRect;
begin
  Result := Bounds;
end;

function TFakeInputSink.DispatchInputs(const AInputs: TArray<TInput>;
  out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
var
  LItem: TInput;
begin
  Inc(DispatchCallCount);
  if FailDispatch or ((FailOnDispatchCall > 0) and (DispatchCallCount = FailOnDispatchCall)) then
  begin
    ASentCount := 0;
    ALastError := FailLastError;
    Exit(False);
  end;
  for LItem in AInputs do
    Dispatched.Add(LItem);
  ASentCount := Cardinal(Length(AInputs));
  ALastError := 0;
  Result := True;
end;

function TFakeInputSink.MouseDownCount: Integer;
var
  LItem: TInput;
begin
  Result := 0;
  for LItem in Dispatched do
    if (LItem.Itype = INPUT_MOUSE) and ((LItem.mi.dwFlags and MOUSEEVENTF_LEFTDOWN) <> 0) then
      Inc(Result);
end;

function TFakeInputSink.MouseUpCount: Integer;
var
  LItem: TInput;
begin
  Result := 0;
  for LItem in Dispatched do
    if (LItem.Itype = INPUT_MOUSE) and ((LItem.mi.dwFlags and MOUSEEVENTF_LEFTUP) <> 0) then
      Inc(Result);
end;

function TFakeInputSink.TotalDispatchCount: Integer;
begin
  Result := Dispatched.Count;
end;

{ TFakeClipboardGuard }

constructor TFakeClipboardGuard.Create(ASaved: Boolean);
begin
  inherited Create;
  SavedFlag := ASaved;
end;

procedure TFakeClipboardGuard.Save;
begin
  SavedFlag := True;
end;

procedure TFakeClipboardGuard.SetContent(const Text: string);
begin
  if RaiseOnSet then
    raise Exception.Create('clipboard_busy');
  Inc(SetCalls);
  SetValue := Text;
end;

procedure TFakeClipboardGuard.SetContentBytes(const Fmt: Integer;
  const Data: TBytes);
begin
end;

procedure TFakeClipboardGuard.DoPaste;
begin
end;

procedure TFakeClipboardGuard.Restore;
begin
  Inc(RestoreCalls);
  if RaiseOnRestore then
    raise Exception.Create('clipboard_restore_busy');
end;

function TFakeClipboardGuard.GetOriginalContent: string;
begin
  Result := 'orig';
end;

function TFakeClipboardGuard.IsSaved: Boolean;
begin
  Result := SavedFlag;
end;

{ Helpers }

function FindRepoRoot: string;
var
  LDir: string;
begin
  LDir := ExtractFilePath(ParamStr(0));
  while LDir <> '' do
  begin
    if TFile.Exists(TPath.Combine(LDir, 'DeepBasePlatform.dpk')) and
       TFile.Exists(TPath.Combine(LDir, 'DeepBaseDesktopActor.dpk')) then
      Exit(LDir);
    if TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(LDir)) = '' then
      Break;
    LDir := IncludeTrailingPathDelimiter(
      TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(LDir)));
  end;
  Assert.Fail('Could not locate DeepBase repo root from ' + ParamStr(0));
  Result := '';
end;

function StripCommentsAndStrings(const AText: string): string;
var
  LNoComments: string;
begin
  LNoComments := TRegEx.Replace(AText, '\(\*.*?\*\)', '', [roSingleLine]);
  LNoComments := TRegEx.Replace(LNoComments, '\{.*?\}', '', [roSingleLine]);
  LNoComments := TRegEx.Replace(LNoComments, '//.*', '');
  Result := TRegEx.Replace(LNoComments, '''(?:''''|[^''])*''', '''''', [roSingleLine]);
end;

function MakeRequest(const AActionId, AProfileKey, AControlKey: string): TGuiActionRequest;
begin
  Result := Default(TGuiActionRequest);
  Result.ActionId := AActionId;
  Result.ProfileKey := AProfileKey;
  Result.ControlKey := AControlKey;
end;

function InstallSingleControlPack(AStore: TGuiProfileStore;
  const AProfileKey, AControlKey, ARisk: string): TGuiGateVerdict;
var
  LCtrl: string;
  LProf: string;
  LPack: TBytes;
  LMsg: string;
begin
  LCtrl := MakeControlJson(AControlKey, ARisk, 'uia');
  // Match TFakeLocator default rect (100,110,140,150) so calibration-mode BuildPreviewFrame passes P1-7 empty-ROI gate.
  LCtrl := Copy(LCtrl, 1, Length(LCtrl) - 1) +
    ',"expected_rect_rel":{"x":100,"y":110,"w":40,"h":40},"layout_tolerance_px":4}';
  LCtrl := '[' + LCtrl + ']';
  LProf := MakeProfileJson(AProfileKey, 1, LCtrl);
  LPack := BuildPack(LProf, 1);
  Result := AStore.InstallPack(LPack, LMsg);
  Assert.AreEqual(Ord(gvOk), Ord(Result), LMsg);
end;

{ TTestDesktopW4BKernel }

procedure TTestDesktopW4BKernel.Test_Focus_IntegrityLevelMapping_AndComparison;
begin
  Assert.AreEqual(Ord(wilUntrusted), Ord(TWin32FocusGuard.IntegrityLevelFromRid($0000)));
  Assert.AreEqual(Ord(wilLow), Ord(TWin32FocusGuard.IntegrityLevelFromRid($1000)));
  Assert.AreEqual(Ord(wilMedium), Ord(TWin32FocusGuard.IntegrityLevelFromRid($2000)));
  Assert.AreEqual(Ord(wilMediumPlus), Ord(TWin32FocusGuard.IntegrityLevelFromRid($2100)));
  Assert.AreEqual(Ord(wilHigh), Ord(TWin32FocusGuard.IntegrityLevelFromRid($3000)));
  Assert.AreEqual(Ord(wilSystem), Ord(TWin32FocusGuard.IntegrityLevelFromRid($4000)));
  Assert.IsTrue(TWin32FocusGuard.IsHigherIntegrity(wilHigh, wilMedium));
  Assert.IsFalse(TWin32FocusGuard.IsHigherIntegrity(wilMedium, wilHigh));
  Assert.IsFalse(TWin32FocusGuard.IsHigherIntegrity(wilUnknown, wilLow));
  Assert.IsTrue(TWin32FocusGuard.IsForeignTargetBlocked(100, 200, wilMedium, wilUnknown, False));
  Assert.IsFalse(TWin32FocusGuard.IsForeignTargetBlocked(100, 100, wilMedium, wilUnknown, False));
  Assert.IsTrue(TWin32FocusGuard.IsForeignTargetBlocked(100, 100, wilMedium, wilMedium, True));
  Assert.IsTrue(TWin32FocusGuard.IsForeignTargetBlocked(100, 200, wilMedium, wilHigh, False));
  Assert.IsFalse(TWin32FocusGuard.IsForeignTargetBlocked(100, 200, wilMedium, wilMedium, False));
end;

procedure TTestDesktopW4BKernel.Test_Focus_UipiAndHung_FailClosed_ZeroActivation;
var
  LBack: TFakeFocusBackend;
  LGuard: TWin32FocusGuard;
  LState: TWin32FocusState;
  LErr: string;
begin
  LBack := TFakeFocusBackend.Create;
  LGuard := TWin32FocusGuard.Create(LBack);
  try
    LBack.State := Default(TWin32FocusState);
    LBack.State.IsValidWindow := True;
    LBack.State.IsVisible := True;
    LBack.State.UipiBlocked := True;
    Assert.IsFalse(LGuard.TryEnsureForeground(HWND(123), 100, LState, LErr));
    Assert.AreEqual('UIPI_BLOCKED', LErr);
    Assert.AreEqual(0, LBack.RequestCalls);

    LBack.State.UipiBlocked := False;
    LBack.State.IsHung := True;
    Assert.IsFalse(LGuard.TryEnsureForeground(HWND(123), 100, LState, LErr));
    Assert.AreEqual('TARGET_WINDOW_HUNG', LErr);
    Assert.AreEqual(0, LBack.RequestCalls);
  finally
    LGuard.Free;
  end;
end;

procedure TTestDesktopW4BKernel.Test_Focus_RetryLoop_SucceedsAndTimesOut;
var
  LBack: TFakeFocusBackend;
  LGuard: TWin32FocusGuard;
  LState: TWin32FocusState;
  LErr: string;
begin
  LBack := TFakeFocusBackend.Create;
  LGuard := TWin32FocusGuard.Create(LBack);
  try
    LBack.State := Default(TWin32FocusState);
    LBack.State.IsValidWindow := True;
    LBack.State.IsVisible := True;
    LBack.SucceedOnCall := 2;
    Assert.IsTrue(LGuard.TryEnsureForeground(HWND(456), 200, LState, LErr), LErr);
    Assert.AreEqual(2, LBack.RequestCalls);

    LBack.RequestCalls := 0;
    LBack.SucceedOnCall := 0;
    LBack.State.IsForegroundOrChild := False;
    Assert.IsFalse(LGuard.TryEnsureForeground(HWND(456), 45, LState, LErr));
    Assert.IsTrue(LBack.RequestCalls >= 1);
    Assert.AreEqual('FOREGROUND_ACTIVATION_REJECTED', LErr);
  finally
    LGuard.Free;
  end;
end;

procedure TTestDesktopW4BKernel.Test_Ime_SuspendAndRestore_AndAbortOnComposition;
var
  LBack: TFakeImeBackend;
  LGuard: IWin32ImeGuard;
  LSnap: TWin32ImeSnapshot;
  LErr: string;
begin
  LBack := TFakeImeBackend.Create;
  LGuard := TWin32ImeGuard.Create(LBack, 50);

  LBack.Snap := Default(TWin32ImeSnapshot);
  LBack.Snap.Captured := True;
  LBack.Snap.ImeWnd := HWND(77);
  LBack.Snap.WasOpen := True;
  LBack.Snap.ConversionMode := 1025;
  LBack.Snap.HasActiveComposition := True;
  Assert.IsTrue(LGuard.IsComposing(HWND(88)));
  Assert.IsFalse(LGuard.TrySuspendForDirectInput(HWND(88), True, LSnap, LErr));
  Assert.AreEqual('IME_ACTIVE_COMPOSITION', LErr);
  Assert.AreEqual(0, Integer(LBack.OpenCalls.Count));

  LBack.Snap.HasActiveComposition := False;
  Assert.IsTrue(LGuard.TrySuspendForDirectInput(HWND(88), True, LSnap, LErr), LErr);
  Assert.AreEqual(1, Integer(LBack.OpenCalls.Count));
  Assert.IsFalse(LBack.OpenCalls[0]);
  LGuard.Restore(LSnap);
  Assert.AreEqual(2, Integer(LBack.OpenCalls.Count));
  Assert.IsTrue(LBack.OpenCalls[1]);
  Assert.AreEqual(1, Integer(LBack.ModeCalls.Count));
  Assert.AreEqual(Cardinal(1025), LBack.ModeCalls[0]);
end;

procedure TTestDesktopW4BKernel.Test_Input_NormalizeVirtualDesktop_NegativeOriginAndBounds;
var
  LBounds: TRect;
  LX, LY: Integer;
begin
  LBounds := Rect(-1920, -1080, 1920, 1080);
  Assert.IsTrue(NormalizeVirtualDesktopPoint(Point(-1920, -1080), LBounds, LX, LY));
  Assert.AreEqual(0, LX);
  Assert.AreEqual(0, LY);

  Assert.IsTrue(NormalizeVirtualDesktopPoint(Point(1919, 1079), LBounds, LX, LY));
  Assert.AreEqual(65535, LX);
  Assert.AreEqual(65535, LY);

  Assert.IsFalse(NormalizeVirtualDesktopPoint(Point(-1921, 0), LBounds, LX, LY));
  Assert.IsFalse(NormalizeVirtualDesktopPoint(Point(1920, 0), LBounds, LX, LY));
  Assert.IsFalse(NormalizeVirtualDesktopPoint(Point(0, 0), Rect(0, 0, 1, 1), LX, LY));
end;

procedure TTestDesktopW4BKernel.Test_Input_BuildUnicodeKeyInputs_CjkSurrogatesAndNulReject;
var
  LInputs: TArray<TInput>;
  LErr: string;
  LSurrogate: string;
begin
  Assert.IsTrue(BuildUnicodeKeyInputs('', LInputs, LErr), LErr);
  Assert.AreEqual(0, Integer(Length(LInputs)));

  // Unicode escape keeps this unit strictly pure ASCII.
  LSurrogate := 'A' + #$4E2D + #$D83D + #$DE00;
  Assert.IsTrue(BuildUnicodeKeyInputs(LSurrogate, LInputs, LErr), LErr);
  Assert.AreEqual(8, Integer(Length(LInputs)));
  Assert.AreEqual(Word($4E2D), LInputs[2].ki.wScan);
  Assert.AreEqual(DWORD(KEYEVENTF_UNICODE or KEYEVENTF_KEYUP), LInputs[3].ki.dwFlags);
  Assert.AreEqual(Word($D83D), LInputs[4].ki.wScan);
  Assert.AreEqual(Word($DE00), LInputs[6].ki.wScan);

  Assert.IsFalse(BuildUnicodeKeyInputs('bad' + #0 + 'str', LInputs, LErr));
  Assert.AreEqual('NUL_CHAR_REJECTED', LErr);

  Assert.IsFalse(BuildUnicodeKeyInputs(#$D83D, LInputs, LErr));
  Assert.AreEqual('LONE_SURROGATE_REJECTED', LErr);
  Assert.IsFalse(BuildUnicodeKeyInputs(#$D83D + 'A', LInputs, LErr));
  Assert.AreEqual('LONE_SURROGATE_REJECTED', LErr);
  Assert.IsFalse(BuildUnicodeKeyInputs(#$DE00, LInputs, LErr));
  Assert.AreEqual('LONE_SURROGATE_REJECTED', LErr);
end;

procedure TTestDesktopW4BKernel.Test_Input_BuildShortcutInputs_DedupeAndReverseRelease;
var
  LInputs: TArray<TInput>;
  LErr: string;
begin
  Assert.IsFalse(BuildShortcutInputs(TArray<Word>.Create(VK_CONTROL), 0, LInputs, LErr));
  Assert.AreEqual('EMPTY_VIRTUAL_KEY', LErr);

  Assert.IsTrue(BuildShortcutInputs(
    TArray<Word>.Create(VK_CONTROL, VK_SHIFT, VK_CONTROL), Ord('S'), LInputs, LErr), LErr);
  // Deduplicated: Ctrl down, Shift down, S down, S up, Shift up, Ctrl up
  Assert.AreEqual(6, Integer(Length(LInputs)));
  Assert.AreEqual(Word(VK_CONTROL), LInputs[0].ki.wVk);
  Assert.AreEqual(Word(VK_SHIFT), LInputs[1].ki.wVk);
  Assert.AreEqual(Word(Ord('S')), LInputs[2].ki.wVk);
  Assert.AreEqual(Word(Ord('S')), LInputs[3].ki.wVk);
  Assert.AreEqual(DWORD(KEYEVENTF_KEYUP), LInputs[3].ki.dwFlags);
  Assert.AreEqual(Word(VK_SHIFT), LInputs[4].ki.wVk);
  Assert.AreEqual(DWORD(KEYEVENTF_KEYUP), LInputs[4].ki.dwFlags);
  Assert.AreEqual(Word(VK_CONTROL), LInputs[5].ki.wVk);
  Assert.AreEqual(DWORD(KEYEVENTF_KEYUP), LInputs[5].ki.dwFlags);
end;

procedure TTestDesktopW4BKernel.Test_Input_MoveAndLeftClick_AbortBeforeAndDuringHover_ZeroClick;
var
  LSink: TFakeInputSink;
  LFocusBack: TFakeFocusBackend;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LCalls: Integer;
begin
  LSink := TFakeInputSink.Create;
  LFocusBack := TFakeFocusBackend.Create;
  LFocus := TWin32FocusGuard.Create(LFocusBack);
  LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
  try
    // Abort before move -> 0 dispatches
    Assert.AreEqual(Ord(wioAborted), Ord(LDriver.MoveAndLeftClick(
      Point(-100, 200), 60,
      function: Boolean begin Result := True; end)));
    Assert.AreEqual(0, LSink.TotalDispatchCount);

    // Abort during hover slice -> move only, 0 clicks
    LCalls := 0;
    Assert.AreEqual(Ord(wioAborted), Ord(LDriver.MoveAndLeftClick(
      Point(-100, 200), 80,
      function: Boolean
      begin
        Inc(LCalls);
        Result := LCalls >= 2;
      end)));
    Assert.AreEqual(1, LSink.TotalDispatchCount);
    Assert.AreEqual(0, LSink.MouseDownCount);

    // UIPI blocked -> 0 dispatches
    LDriver.BindTargetWindow(HWND(999));
    LFocusBack.State.UipiBlocked := True;
    Assert.AreEqual(Ord(wioUipiBlocked), Ord(LDriver.MoveAndLeftClick(
      Point(-100, 200), 0, nil)));
    Assert.AreEqual(1, LSink.TotalDispatchCount);

    // Normal click -> move + down + up
    LFocusBack.State.UipiBlocked := False;
    Assert.AreEqual(Ord(wioOk), Ord(LDriver.MoveAndLeftClick(
      Point(-100, 200), 0, nil)));
    Assert.AreEqual(1, LSink.MouseDownCount);
    Assert.AreEqual(1, LSink.MouseUpCount);

    // LEFTUP failure triggers one best-effort compensating LEFTUP release.
    LSink.Dispatched.Clear;
    LSink.DispatchCallCount := 0;
    LSink.FailOnDispatchCall := 3;
    Assert.AreEqual(Ord(wioDispatchFailed), Ord(LDriver.MoveAndLeftClick(
      Point(-100, 200), 0, nil)));
    Assert.AreEqual(1, LSink.MouseDownCount);
    Assert.AreEqual(1, LSink.MouseUpCount);
    Assert.IsTrue(Pos('compensating_leftup=ok', LDriver.LastError) > 0, LDriver.LastError);
    LSink.FailOnDispatchCall := 0;
  finally
    LDriver.Free;
    LFocus.Free;
  end;
end;

procedure TTestDesktopW4BKernel.Test_Input_SendUnicodeText_ImeComposingAborts_OpenRestored;
var
  LSink: TFakeInputSink;
  LFocusBack: TFakeFocusBackend;
  LFocus: TWin32FocusGuard;
  LImeBack: TFakeImeBackend;
  LIme: IWin32ImeGuard;
  LDriver: TWin32InputDriver;
begin
  LSink := TFakeInputSink.Create;
  LFocusBack := TFakeFocusBackend.Create;
  LFocus := TWin32FocusGuard.Create(LFocusBack);
  LImeBack := TFakeImeBackend.Create;
  LIme := TWin32ImeGuard.Create(LImeBack, 50);
  LDriver := TWin32InputDriver.Create(LSink, LFocus, LIme, nil);
  try
    LDriver.BindTargetWindow(HWND(111));
    LDriver.SetKeyFocusProbe(
      function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
      begin
        AFocusHwnd := ATargetHwnd;
        Result := True;
      end);
    LFocusBack.State.IsValidWindow := True;
    LFocusBack.State.IsForegroundOrChild := False;
    Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('no-fg')));
    Assert.AreEqual(0, LSink.TotalDispatchCount);

    LFocusBack.State.IsForegroundOrChild := True;
    LFocusBack.State.IsHung := True;
    Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('hung')));
    Assert.AreEqual(0, LSink.TotalDispatchCount);

    LFocusBack.State.IsHung := False;
    LImeBack.Snap.Captured := True;
    LImeBack.Snap.ImeWnd := HWND(222);
    LImeBack.Snap.WasOpen := True;
    LImeBack.Snap.HasActiveComposition := True;
    Assert.AreEqual(Ord(wioImeComposing), Ord(LDriver.SendUnicodeText('hi')));
    Assert.AreEqual(0, LSink.TotalDispatchCount);

    LImeBack.Snap.HasActiveComposition := False;
    Assert.AreEqual(Ord(wioOk), Ord(LDriver.SendUnicodeText('ok')));
    Assert.AreEqual(4, LSink.TotalDispatchCount);
    Assert.AreEqual(2, Integer(LImeBack.OpenCalls.Count));
    Assert.IsFalse(LImeBack.OpenCalls[0]);
    Assert.IsTrue(LImeBack.OpenCalls[1]);
  finally
    LDriver.Free;
    LFocus.Free;
  end;
end;

procedure TTestDesktopW4BKernel.Test_Input_PasteWithGuard_SavesSetsPastesAndRestores;
var
  LSink: TFakeInputSink;
  LFocusBack: TFakeFocusBackend;
  LFocus: TWin32FocusGuard;
  LImeBack: TFakeImeBackend;
  LIme: IWin32ImeGuard;
  LClip: TFakeClipboardGuard;
  LClipIntf: IClipboardGuard;
  LDriver: TWin32InputDriver;
begin
  LSink := TFakeInputSink.Create;
  LFocusBack := TFakeFocusBackend.Create;
  LFocusBack.State.IsValidWindow := True;
  LFocusBack.State.IsForegroundOrChild := True;
  LFocus := TWin32FocusGuard.Create(LFocusBack);
  LImeBack := TFakeImeBackend.Create;
  LIme := TWin32ImeGuard.Create(LImeBack, 50);
  LClip := TFakeClipboardGuard.Create(True);
  LClipIntf := LClip;
  LDriver := TWin32InputDriver.Create(LSink, LFocus, LIme,
    function: IClipboardGuard begin Result := LClipIntf; end);
  try
    LDriver.BindTargetWindow(HWND(111));
    LDriver.SetKeyFocusProbe(
      function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
      begin
        AFocusHwnd := ATargetHwnd;
        Result := True;
      end);
    LImeBack.Snap.Captured := True;
    LImeBack.Snap.ImeWnd := HWND(222);
    LImeBack.Snap.WasOpen := True;

    Assert.AreEqual(Ord(wioOk), Ord(LDriver.PasteWithGuard('secret-text', nil, 0)));
    Assert.AreEqual('secret-text', LClip.SetValue);
    Assert.AreEqual(1, LClip.SetCalls);
    Assert.AreEqual(1, LClip.RestoreCalls);
    // Ctrl down, V down, V up, Ctrl up
    Assert.AreEqual(4, LSink.TotalDispatchCount);
    // Single IME suspend + single restore (no double-suspend inside SendShortcut).
    Assert.AreEqual(2, Integer(LImeBack.OpenCalls.Count));
    Assert.IsFalse(LImeBack.OpenCalls[0]);
    Assert.IsTrue(LImeBack.OpenCalls[1]);

    // Clipboard restore failure must downgrade wioOk -> wioClipboardFailed.
    LClip.RaiseOnRestore := True;
    Assert.AreEqual(Ord(wioClipboardFailed), Ord(LDriver.PasteWithGuard('secret-2', nil, 0)));
    Assert.IsTrue(Pos('CLIPBOARD_RESTORE_FAILED', LDriver.LastError) > 0, LDriver.LastError);
    Assert.AreEqual(2, LClip.RestoreCalls);
    LClip.RaiseOnRestore := False;

    LSink.FailDispatch := True;
    LSink.FailLastError := ERROR_INVALID_PARAMETER;
    Assert.AreEqual(Ord(wioDispatchFailed), Ord(LDriver.PasteWithGuard('retry-text', nil, 0)));
    Assert.AreEqual(3, LClip.RestoreCalls);

    LSink.FailLastError := ERROR_ACCESS_DENIED;
    Assert.AreEqual(Ord(wioUipiBlocked), Ord(LDriver.PasteWithGuard('uipi-text', nil, 0)));
    Assert.AreEqual(4, LClip.RestoreCalls);
  finally
    LDriver.Free;
    LFocus.Free;
  end;
end;

procedure TTestDesktopW4BKernel.Test_Input_PasteWithGuard_UnsavedGuard_FailsClosed;
var
  LSink: TFakeInputSink;
  LClip: TFakeClipboardGuard;
  LClipIntf: IClipboardGuard;
  LDriver: TWin32InputDriver;
begin
  LSink := TFakeInputSink.Create;
  LClip := TFakeClipboardGuard.Create(False);
  LClipIntf := LClip;
  LDriver := TWin32InputDriver.Create(LSink, nil, nil, nil);
  try
    Assert.AreEqual(Ord(wioClipboardFailed), Ord(LDriver.PasteWithGuard('blocked', LClipIntf, 0)));
    Assert.AreEqual(0, LClip.SetCalls);
    Assert.AreEqual(0, LSink.TotalDispatchCount);
  finally
    LDriver.Free;
  end;
end;

procedure TTestDesktopW4BKernel.Test_ClipboardGuard_DeferredAndUtf16Decode;
var
  LGuard: TClipboardGuard;
  LEmpty: TBytes;
  LAsciiNul: TBytes;
  LCjk: TBytes;
  LUnterminated: TBytes;
begin
  LGuard := TClipboardGuard.CreateDeferred;
  try
    Assert.IsFalse(LGuard.IsSaved);
    Assert.AreEqual('', LGuard.GetOriginalContent);
  finally
    LGuard.Free;
  end;

  LEmpty := nil;
  Assert.AreEqual('', DecodeClipboardUnicodeText(LEmpty));
  Assert.AreEqual('', DecodeClipboardUnicodeText(TBytes.Create($41)));

  LAsciiNul := TBytes.Create(
    Ord('H'), 0, Ord('e'), 0, Ord('l'), 0, Ord('l'), 0, Ord('o'), 0,
    0, 0, Ord('X'), 0, Ord('Y'), 0, Ord('Z'), 0);
  Assert.AreEqual('Hello', DecodeClipboardUnicodeText(LAsciiNul));

  LCjk := TBytes.Create($2D, $4E, $87, $65, $00, $00);
  Assert.AreEqual(WideString(#$4E2D#$6587), WideString(DecodeClipboardUnicodeText(LCjk)));

  LUnterminated := TBytes.Create($41, $00, $42, $00);
  Assert.AreEqual('AB', DecodeClipboardUnicodeText(LUnterminated));
end;

type
  TW4BInjectedClipboardGuard = class(TClipboardGuard)
  protected
    function TryOpenClipboard: Boolean; override;
    procedure DoCloseClipboard; override;
    function DoEnumClipboardFormats(AFormat: Cardinal; out ALastErr: DWORD): Cardinal; override;
    function DoGetClipboardData(AFormat: Cardinal): THandle; override;
    function DoGlobalSize(AMem: HGLOBAL): SIZE_T; override;
    function DoEmptyClipboard: Boolean; override;
    function DoAllocGlobal(ASize: SIZE_T): HGLOBAL; override;
    function DoLockGlobal(AMem: HGLOBAL): Pointer; override;
    procedure DoUnlockGlobal(AMem: HGLOBAL); override;
    procedure DoFreeGlobal(AMem: HGLOBAL); override;
    function DoSetClipboardData(AFormat: Cardinal; AMem: HGLOBAL): THandle; override;
    function PreCheckMemory: Boolean; override;
    function SaveBackupToTemp: Boolean; override;
    function SaveBackupToPath(const APath: string): Boolean; override;
    function RestoreRetryDelayMs: Cardinal; override;
  public
    FailEmpty: Boolean;
    FailEmptyRemaining: Integer;
    FailAlloc: Boolean;
    FailLock: Boolean;
    FailSetData: Boolean;
    FailSetDataAfterCall: Integer;
    SaveFormats: TArray<Cardinal>;
    SaveEnumIdx: Integer;
    SaveFailEnumErr: Boolean;
    SaveFailGetData: Boolean;
    SaveFailLock: Boolean;
    SaveFailSizeZero: Boolean;
    SaveDummyPtr: Pointer;
    SaveDummySize: SIZE_T;
    AllocCount: Integer;
    FreeCount: Integer;
    EmptyCalls: Integer;
    SetDataCalls: Integer;
    BackupCalls: Integer;
    EmptyCallsPtr: PInteger;
    BackupCallsPtr: PInteger;
    constructor CreateInjected;
    destructor Destroy; override;
    procedure SeedOriginalText(const AText: string);
    procedure SeedMissingFormatEntry(AFormat: Cardinal);
    function IsRestoredFlag: Boolean;
    function IsModifiedFlag: Boolean;
  end;

function TW4BInjectedClipboardGuard.TryOpenClipboard: Boolean;
begin
  Result := True;
end;

procedure TW4BInjectedClipboardGuard.DoCloseClipboard;
begin
end;

function TW4BInjectedClipboardGuard.DoEnumClipboardFormats(AFormat: Cardinal; out ALastErr: DWORD): Cardinal;
begin
  ALastErr := 0;
  if SaveFailEnumErr then
  begin
    ALastErr := ERROR_GEN_FAILURE;
    Result := 0;
  end
  else if SaveEnumIdx < Length(SaveFormats) then
  begin
    Result := SaveFormats[SaveEnumIdx];
    Inc(SaveEnumIdx);
  end
  else
    Result := 0;
end;

function TW4BInjectedClipboardGuard.DoGetClipboardData(AFormat: Cardinal): THandle;
begin
  if SaveFailGetData or (SaveDummyPtr = nil) then
    Result := 0
  else
    Result := THandle(SaveDummyPtr);
end;

function TW4BInjectedClipboardGuard.DoGlobalSize(AMem: HGLOBAL): SIZE_T;
begin
  if SaveFailSizeZero then
    Result := 0
  else
    Result := SaveDummySize;
end;

function TW4BInjectedClipboardGuard.DoEmptyClipboard: Boolean;
begin
  Inc(EmptyCalls);
  if EmptyCallsPtr <> nil then
    Inc(EmptyCallsPtr^);
  if FailEmptyRemaining > 0 then
  begin
    Dec(FailEmptyRemaining);
    Result := False;
  end
  else
    Result := not FailEmpty;
end;

function TW4BInjectedClipboardGuard.DoAllocGlobal(ASize: SIZE_T): HGLOBAL;
var
  LPtr: Pointer;
begin
  if FailAlloc then
  begin
    Result := 0;
  end
  else
  begin
    GetMem(LPtr, ASize);
    Inc(AllocCount);
    Result := HGLOBAL(LPtr);
  end;
end;

function TW4BInjectedClipboardGuard.DoLockGlobal(AMem: HGLOBAL): Pointer;
begin
  if FailLock or SaveFailLock then
    Result := nil
  else
    Result := Pointer(AMem);
end;

procedure TW4BInjectedClipboardGuard.DoUnlockGlobal(AMem: HGLOBAL);
begin
end;

procedure TW4BInjectedClipboardGuard.DoFreeGlobal(AMem: HGLOBAL);
begin
  if AMem <> 0 then
  begin
    FreeMem(Pointer(AMem));
    Inc(FreeCount);
  end;
end;

function TW4BInjectedClipboardGuard.DoSetClipboardData(AFormat: Cardinal; AMem: HGLOBAL): THandle;
begin
  Inc(SetDataCalls);
  if FailSetData or ((FailSetDataAfterCall > 0) and (SetDataCalls > FailSetDataAfterCall)) then
    Result := 0
  else
  begin
    FreeMem(Pointer(AMem));
    Inc(FreeCount);
    Result := THandle(1);
  end;
end;

function TW4BInjectedClipboardGuard.PreCheckMemory: Boolean;
begin
  Result := True;
end;

function TW4BInjectedClipboardGuard.SaveBackupToTemp: Boolean;
begin
  Inc(BackupCalls);
  if BackupCallsPtr <> nil then
    Inc(BackupCallsPtr^);
  Result := True;
end;

function TW4BInjectedClipboardGuard.SaveBackupToPath(const APath: string): Boolean;
begin
  Inc(BackupCalls);
  if BackupCallsPtr <> nil then
    Inc(BackupCallsPtr^);
  Result := True;
end;

function TW4BInjectedClipboardGuard.RestoreRetryDelayMs: Cardinal;
begin
  Result := 0;
end;

constructor TW4BInjectedClipboardGuard.CreateInjected;
begin
  inherited CreateInternal(False);
end;

destructor TW4BInjectedClipboardGuard.Destroy;
begin
  if SaveDummyPtr <> nil then
    FreeMem(SaveDummyPtr);
  SaveDummyPtr := nil;
  inherited Destroy;
end;

procedure TW4BInjectedClipboardGuard.SeedMissingFormatEntry(AFormat: Cardinal);
begin
  FOriginalData.Clear;
  SetLength(FOriginalFormats, 1);
  FOriginalFormats[0] := AFormat;
  FSaved := True;
  FModified := True;
  FRestored := False;
end;

procedure TW4BInjectedClipboardGuard.SeedOriginalText(const AText: string);
var
  LBytes: TBytes;
begin
  SetLength(LBytes, (Length(AText) + 1) * SizeOf(Char));
  Move(PChar(AText)^, LBytes[0], Length(LBytes));
  SetLength(FOriginalFormats, 1);
  FOriginalFormats[0] := CF_UNICODETEXT;
  FOriginalData.AddOrSetValue(CF_UNICODETEXT, LBytes);
  FSaved := True;
  FModified := True;
  FRestored := False;
end;

function TW4BInjectedClipboardGuard.IsRestoredFlag: Boolean;
begin
  Result := FRestored;
end;

function TW4BInjectedClipboardGuard.IsModifiedFlag: Boolean;
begin
  Result := FModified;
end;

procedure TTestDesktopW4BKernel.Test_ClipboardGuard_RestoreWriteFailuresAndFallback;
var
  LGuard: TW4BInjectedClipboardGuard;
  LRaised: Boolean;
  LEmptyAfterRestore: Integer;
  LBackups: Integer;
  LSink: TFakeInputSink;
  LFocusBack: TFakeFocusBackend;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
begin
  // (a) EmptyClipboard failure keeps FRestored=False, raises on Restore, retries 5x in Destroy and backs up
  LGuard := TW4BInjectedClipboardGuard.CreateInjected;
  LGuard.SeedOriginalText('orig-empty');
  LGuard.FailEmpty := True;
  LRaised := False;
  try
    LGuard.Restore;
  except
    on E: Exception do
      LRaised := True;
  end;
  Assert.IsTrue(LRaised);
  Assert.IsFalse(LGuard.IsRestoredFlag);
  Assert.IsTrue(LGuard.IsModifiedFlag);
  LEmptyAfterRestore := 0;
  LBackups := 0;
  LGuard.EmptyCallsPtr := @LEmptyAfterRestore;
  LGuard.BackupCallsPtr := @LBackups;
  LGuard.Free;
  Assert.AreEqual(5, LEmptyAfterRestore);
  Assert.AreEqual(1, LBackups);

  // (b) GlobalAlloc failure raises and does not mark restored
  LGuard := TW4BInjectedClipboardGuard.CreateInjected;
  try
    LGuard.SeedOriginalText('orig-alloc');
    LGuard.FailAlloc := True;
    LRaised := False;
    try
      LGuard.Restore;
    except
      on E: Exception do
        LRaised := True;
    end;
    Assert.IsTrue(LRaised);
    Assert.IsFalse(LGuard.IsRestoredFlag);
    Assert.IsTrue(LGuard.IsModifiedFlag);
    Assert.AreEqual(LGuard.AllocCount, LGuard.FreeCount);
  finally
    LGuard.Free;
  end;

  // (c) GlobalLock failure raises, frees handle, and leaves FRestored=False
  LGuard := TW4BInjectedClipboardGuard.CreateInjected;
  try
    LGuard.SeedOriginalText('orig-lock');
    LGuard.FailLock := True;
    LRaised := False;
    try
      LGuard.Restore;
    except
      on E: Exception do
        LRaised := True;
    end;
    Assert.IsTrue(LRaised);
    Assert.IsFalse(LGuard.IsRestoredFlag);
    Assert.IsTrue(LGuard.IsModifiedFlag);
    Assert.AreEqual(1, LGuard.AllocCount);
    Assert.AreEqual(1, LGuard.FreeCount);
  finally
    LGuard.Free;
  end;

  // (d) SetClipboardData failure raises, frees handle, and clears once transient failure recovers
  LGuard := TW4BInjectedClipboardGuard.CreateInjected;
  try
    LGuard.SeedOriginalText('orig-setdata');
    LGuard.FailSetData := True;
    LRaised := False;
    try
      LGuard.Restore;
    except
      on E: Exception do
        LRaised := True;
    end;
    Assert.IsTrue(LRaised);
    Assert.IsFalse(LGuard.IsRestoredFlag);
    Assert.IsTrue(LGuard.IsModifiedFlag);
    Assert.AreEqual(1, LGuard.AllocCount);
    Assert.AreEqual(1, LGuard.FreeCount);
    LGuard.FailSetData := False;
    LGuard.Restore;
    Assert.IsTrue(LGuard.IsRestoredFlag);
    Assert.IsFalse(LGuard.IsModifiedFlag);
    Assert.AreEqual(2, LGuard.AllocCount);
    Assert.AreEqual(2, LGuard.FreeCount);
  finally
    LGuard.Free;
  end;

  // (e) PasteWithGuard reports wioClipboardFailed when restore SetClipboardData fails
  LSink := TFakeInputSink.Create;
  LFocusBack := TFakeFocusBackend.Create;
  LFocusBack.State.TargetHwnd := HWND(777);
  LFocusBack.State.IsValidWindow := True;
  LFocusBack.State.IsForegroundOrChild := True;
  LFocus := TWin32FocusGuard.Create(LFocusBack);
  LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
  try
    LDriver.BindTargetWindow(HWND(777));
    LDriver.SetKeyFocusProbe(
      function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
      begin
        AFocusHwnd := ATargetHwnd;
        Result := True;
      end);
    LGuard := TW4BInjectedClipboardGuard.CreateInjected;
    LGuard.SeedOriginalText('orig-paste');
    LGuard.FailSetDataAfterCall := 1;
    var LGuardIntf: IClipboardGuard := LGuard;
    Assert.AreEqual(Ord(wioClipboardFailed), Ord(LDriver.PasteWithGuard('new-paste', LGuardIntf, 0)));
    Assert.IsFalse(LGuard.IsRestoredFlag);
    LGuard.FailSetDataAfterCall := 0;
  finally
    LDriver.Free;
    LFocus.Free;
  end;

  // (f) Successful explicit Restore disarms destructor retry
  LGuard := TW4BInjectedClipboardGuard.CreateInjected;
  LGuard.SeedOriginalText('orig-ok');
  LGuard.Restore;
  Assert.IsTrue(LGuard.IsRestoredFlag);
  Assert.IsFalse(LGuard.IsModifiedFlag);
  LEmptyAfterRestore := 0;
  LBackups := 0;
  LGuard.EmptyCallsPtr := @LEmptyAfterRestore;
  LGuard.BackupCallsPtr := @LBackups;
  LGuard.Free;
  Assert.AreEqual(0, LEmptyAfterRestore);
  Assert.AreEqual(0, LBackups);
end;

procedure TTestDesktopW4BKernel.Test_ClipboardGuard_IncompleteSaveRefusesOverwriteAndRestoreMissingFails;
var
  LGuard: TW4BInjectedClipboardGuard;
  LGuardIntf: IClipboardGuard;
  LSink: TFakeInputSink;
  LFocusBack: TFakeFocusBackend;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LRaised: Boolean;
begin
  LSink := TFakeInputSink.Create;
  LFocusBack := TFakeFocusBackend.Create;
  LFocusBack.State.TargetHwnd := HWND(888);
  LFocusBack.State.IsValidWindow := True;
  LFocusBack.State.IsForegroundOrChild := True;
  LFocus := TWin32FocusGuard.Create(LFocusBack);
  LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
  try
    LDriver.BindTargetWindow(HWND(888));
    LDriver.SetKeyFocusProbe(function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
      begin AFocusHwnd := ATargetHwnd; Result := True; end);

    // (a) GetClipboardData fails -> IsSaved=False, SetContent & PasteWithGuard refuse with 0 EmptyClipboard
    LGuard := TW4BInjectedClipboardGuard.CreateInjected;
    LGuardIntf := LGuard;
    LGuard.SaveFormats := TArray<Cardinal>.Create(CF_UNICODETEXT);
    LGuard.SaveFailGetData := True;
    LGuard.Save;
    Assert.IsFalse(LGuard.IsSaved);
    LRaised := False;
    try LGuard.SetContent('blocked'); except on E: Exception do LRaised := True; end;
    Assert.IsTrue(LRaised);
    Assert.AreEqual(Ord(wioClipboardFailed), Ord(LDriver.PasteWithGuard('blocked', LGuardIntf, 0)));
    Assert.AreEqual(0, LGuard.EmptyCalls);

    // (b) GlobalLock nil (non-HGLOBAL/GDI format) -> IsSaved=False, 0 EmptyClipboard
    LGuard := TW4BInjectedClipboardGuard.CreateInjected;
    LGuardIntf := LGuard;
    LGuard.SaveFormats := TArray<Cardinal>.Create(CF_UNICODETEXT);
    GetMem(LGuard.SaveDummyPtr, 8); LGuard.SaveDummySize := 8;
    LGuard.SaveFailLock := True;
    LGuard.Save;
    Assert.IsFalse(LGuard.IsSaved);
    Assert.AreEqual(Ord(wioClipboardFailed), Ord(LDriver.PasteWithGuard('blocked', LGuardIntf, 0)));
    Assert.AreEqual(0, LGuard.EmptyCalls);

    // (c) GlobalSize=0 -> IsSaved=False, 0 EmptyClipboard
    LGuard := TW4BInjectedClipboardGuard.CreateInjected;
    LGuardIntf := LGuard;
    LGuard.SaveFormats := TArray<Cardinal>.Create(CF_UNICODETEXT);
    GetMem(LGuard.SaveDummyPtr, 8); LGuard.SaveDummySize := 8;
    LGuard.SaveFailSizeZero := True;
    LGuard.Save;
    Assert.IsFalse(LGuard.IsSaved);
    Assert.AreEqual(Ord(wioClipboardFailed), Ord(LDriver.PasteWithGuard('blocked', LGuardIntf, 0)));
    Assert.AreEqual(0, LGuard.EmptyCalls);

    // (d) EnumClipboardFormats error -> IsSaved=False
    LGuard := TW4BInjectedClipboardGuard.CreateInjected;
    LGuardIntf := LGuard;
    LGuard.SaveFailEnumErr := True;
    LGuard.Save;
    Assert.IsFalse(LGuard.IsSaved);

    // (e) Genuinely empty clipboard (Fmt=0, LastError=0) -> IsSaved=True
    LGuard := TW4BInjectedClipboardGuard.CreateInjected;
    LGuardIntf := LGuard;
    LGuard.Save;
    Assert.IsTrue(LGuard.IsSaved);

    // (f) Restore with registered format missing captured bytes fails closed
    LGuard := TW4BInjectedClipboardGuard.CreateInjected;
    LGuardIntf := LGuard;
    LGuard.SeedMissingFormatEntry(CF_UNICODETEXT);
    LRaised := False;
    try LGuard.Restore; except on E: Exception do LRaised := True; end;
    Assert.IsTrue(LRaised);
    Assert.IsFalse(LGuard.IsRestoredFlag);
    LGuardIntf := nil;

    // R8-07: First EmptyClipboard failure in SetContent / SetContentBytes leaves IsModifiedFlag=False
    // and triggers zero follow-up EmptyClipboard or SetClipboardData calls during Restore or Destroy.
    LGuard := TW4BInjectedClipboardGuard.CreateInjected;
    LGuardIntf := LGuard;
    LGuard.SaveFormats := TArray<Cardinal>.Create(CF_UNICODETEXT);
    GetMem(LGuard.SaveDummyPtr, 8); LGuard.SaveDummySize := 8;
    LGuard.Save;
    Assert.IsTrue(LGuard.IsSaved);
    LGuard.FailEmptyRemaining := 1;
    Assert.AreEqual(Ord(wioClipboardFailed), Ord(LDriver.PasteWithGuard('no-mod', LGuardIntf, 0)));
    Assert.IsFalse(LGuard.IsModifiedFlag);
    Assert.AreEqual(1, LGuard.EmptyCalls);
    Assert.AreEqual(0, LGuard.SetDataCalls);
    LGuard.Restore;
    Assert.AreEqual(1, LGuard.EmptyCalls);
    Assert.AreEqual(0, LGuard.SetDataCalls);
    var LEmptyAfterFree: Integer := 0;
    LGuard.EmptyCallsPtr := @LEmptyAfterFree;
    LGuardIntf := nil;
    Assert.AreEqual(0, LEmptyAfterFree);

    LGuard := TW4BInjectedClipboardGuard.CreateInjected;
    LGuardIntf := LGuard;
    LGuard.SaveFormats := TArray<Cardinal>.Create(CF_UNICODETEXT);
    GetMem(LGuard.SaveDummyPtr, 8); LGuard.SaveDummySize := 8;
    LGuard.Save;
    Assert.IsTrue(LGuard.IsSaved);
    LGuard.FailEmptyRemaining := 1;
    LRaised := False;
    try LGuard.SetContentBytes(CF_UNICODETEXT, TBytes.Create(1, 2, 3, 4)); except on E: Exception do LRaised := True; end;
    Assert.IsTrue(LRaised);
    Assert.IsFalse(LGuard.IsModifiedFlag);
    Assert.AreEqual(1, LGuard.EmptyCalls);
    Assert.AreEqual(0, LGuard.SetDataCalls);
    LGuard.Restore;
    Assert.AreEqual(1, LGuard.EmptyCalls);
    Assert.AreEqual(0, LGuard.SetDataCalls);
    LEmptyAfterFree := 0;
    LGuard.EmptyCallsPtr := @LEmptyAfterFree;
    LGuardIntf := nil;
    Assert.AreEqual(0, LEmptyAfterFree);
  finally
    LDriver.Free;
    LFocus.Free;
  end;
end;

procedure TTestDesktopW4BKernel.Test_InputWin32Adapter_VerdictMappingAndBindTarget;
var
  LSink: TFakeInputSink;
  LFocusBack: TFakeFocusBackend;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LAdapter: TWin32DesktopInputDevice;
begin
  Assert.AreEqual(Ord(gvOk), Ord(MapWin32InputOutcomeToVerdict(wioOk)));
  Assert.AreEqual(Ord(gvUipiBlocked), Ord(MapWin32InputOutcomeToVerdict(wioUipiBlocked)));
  Assert.AreEqual(Ord(gvWindowOccluded), Ord(MapWin32InputOutcomeToVerdict(wioAborted)));
  Assert.AreEqual(Ord(gvGeometryOutOfBounds), Ord(MapWin32InputOutcomeToVerdict(wioOutOfBounds)));
  Assert.AreEqual(Ord(gvInputDispatchFailed), Ord(MapWin32InputOutcomeToVerdict(wioImeComposing)));
  Assert.AreEqual(Ord(gvInputDispatchFailed), Ord(MapWin32InputOutcomeToVerdict(wioClipboardFailed)));
  Assert.AreEqual(Ord(gvInputDispatchFailed), Ord(MapWin32InputOutcomeToVerdict(wioDispatchFailed)));

  LSink := TFakeInputSink.Create;
  LFocusBack := TFakeFocusBackend.Create;
  LFocus := TWin32FocusGuard.Create(LFocusBack);
  LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
  LAdapter := TWin32DesktopInputDevice.Create(LDriver, False);
  try
    LAdapter.BindTargetWindow(HWND(555));
    Assert.AreEqual(UInt64(555), UInt64(LDriver.TargetHwnd));
    LFocusBack.State.UipiBlocked := True;
    Assert.AreEqual(Ord(gvUipiBlocked), Ord(LAdapter.HoverMove(Point(10, 10))));
    Assert.AreEqual(Ord(wioUipiBlocked), Ord(LAdapter.LastOutcome));
    Assert.AreEqual(0, LSink.TotalDispatchCount);
  finally
    LAdapter.Free;
    LDriver.Free;
    LFocus.Free;
  end;
end;

procedure TTestDesktopW4BKernel.Test_Engine_FocusGuard_BlocksUipiAndHung;
var
  LDir: string;
  LStore: TGuiProfileStore;
  LDev: TFakeDevice;
  LEnv: TTestEnv;
  LLoc: TFakeLocator;
  LFocusBack: TFakeFocusBackend;
  LEngine: TGuiActionEngine;
  LRes: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  try
    InstallSingleControlPack(LStore, 'prof.w4b.uipi', 'btn-read', 'read');
    LDev := TFakeDevice.Create;
    LEnv := TTestEnv.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LFocusBack := TFakeFocusBackend.Create;
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetEnvProvider(LEnv.Provider);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle;
          const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
          const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'post verify ok';
          Result := gvOk;
        end);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEngine.SetFocusGuard(TWin32FocusGuard.Create(LFocusBack), True);
      LEnv.Fingerprint.WindowHandle := HWND(321);

      LFocusBack.State.UipiBlocked := True;
      LRes := LEngine.ReadOnlyClick(MakeRequest('a-uipi', 'prof.w4b.uipi', 'btn-read'));
      Assert.AreEqual(Ord(gvUipiBlocked), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      LFocusBack.State.UipiBlocked := False;
      LFocusBack.State.IsHung := True;
      LRes := LEngine.ReadOnlyClick(MakeRequest('a-hung', 'prof.w4b.uipi', 'btn-read'));
      Assert.AreEqual(Ord(gvWindowOccluded), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);
    finally
      LEngine.Free;
      LEnv.Free;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopW4BKernel.Test_Engine_BuildPreviewFrame_ZeroClick_EsHumanGate;
var
  LDir: string;
  LStore: TGuiProfileStore;
  LDev: TFakeDevice;
  LEnv: TTestEnv;
  LLoc: TFakeLocator;
  LEngine: TGuiActionEngine;
  LFrame: TIcsPreviewEnvFrame;
  LRes: TGuiActionResult;
  LReject: string;
  LAction: TEhaiInteractionAction;
begin
  LStore := NewTestStore(LDir);
  try
    InstallSingleControlPack(LStore, 'prof.w4b.prev', 'btn-go', 'write');
    LDev := TFakeDevice.Create;
    LEnv := TTestEnv.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetEnvProvider(LEnv.Provider);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle;
          const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
          const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'post verify ok';
          Result := gvOk;
        end);
      LEngine.RegisterLocator(glkUia, LLoc);
      Assert.IsTrue(LEngine.BuildPreviewFrame(
        MakeRequest('act-prev-1', 'prof.w4b.prev', 'btn-go'), LFrame, LRes), LRes.Message);
      Assert.AreEqual(0, LDev.ClickCount);

      LAction := TEhaiInteractionAction.CreateCandidate(
        1, 'operator', eipJudge, LFrame.ContextBinding, 0, esAI);
      Assert.IsFalse(LFrame.TryCommitByHuman(LAction, LReject));

      LAction := TEhaiInteractionAction.CreateCandidate(
        1, 'operator', eipJudge, LFrame.ContextBinding, 0, esHuman);
      Assert.IsTrue(LFrame.TryCommitByHuman(LAction, LReject), LReject);
    finally
      LEngine.Free;
      LEnv.Free;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopW4BKernel.Test_Engine_ExecuteDestructive_EnforcesProvenanceAndCallback;
var
  LDir: string;
  LStore: TGuiProfileStore;
  LDev: TFakeDevice;
  LEnv: TTestEnv;
  LLoc: TFakeLocator;
  LEngine: TGuiActionEngine;
  LRes: TGuiActionResult;
  LHuman: TEhaiInteractionAction;
  LHumanDrift: TEhaiInteractionAction;
  LNoTs: TEhaiInteractionAction;
  LInform: TEhaiInteractionAction;
  LWrongAct: TEhaiInteractionAction;
  LAi: TEhaiInteractionAction;
  LFrameOk: TIcsPreviewEnvFrame;
  LFrameDrift: TIcsPreviewEnvFrame;
  LUtc: TEhaiUtc;
  LConfirmCount: Integer;
begin
  LStore := NewTestStore(LDir);
  try
    InstallSingleControlPack(LStore, 'prof.w4b.dest', 'btn-wipe', 'destructive');
    LDev := TFakeDevice.Create;
    LEnv := TTestEnv.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    LConfirmCount := 0;
    LUtc := TEhaiUtc.CaptureSystemUtcNow;
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetEnvProvider(LEnv.Provider);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle;
          const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
          const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'post verify ok';
          Result := gvOk;
        end);
      LEngine.RegisterLocator(glkUia, LLoc);
      Assert.IsTrue(LEngine.BuildPreviewFrame(
        MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), LFrameOk, LRes), LRes.Message);
      Assert.IsTrue(LEngine.BuildPreviewFrame(
        MakeRequest('d-drift', 'prof.w4b.dest', 'btn-wipe'), LFrameDrift, LRes), LRes.Message);
      LAi := TEhaiInteractionAction.CreateCandidate(
        1, 'ai', eipAuthorize, LFrameOk.ContextBinding, 0, esAI).WithTimestampUtc(LUtc);
      LInform := TEhaiInteractionAction.CreateCandidate(
        1, 'operator', eipInform, LFrameOk.ContextBinding, 0, esHuman).WithTimestampUtc(LUtc);
      LNoTs := TEhaiInteractionAction.CreateCandidate(
        1, 'operator', eipAuthorize, LFrameOk.ContextBinding, 0, esHuman);
      LWrongAct := TEhaiInteractionAction.CreateCandidate(
        1, 'operator', eipAuthorize,
        TEhaiContextBinding.CreateVersioned('desktop', 'd-other', 'prof.w4b.dest',
          'btn-wipe', LEnv.Fingerprint.ProcessExeName, 'desktop.w4b',
          LFrameOk.ContextBinding.InputRevision, LFrameOk.ContextBinding.SessionGen),
        0, esHuman).WithTimestampUtc(LUtc);
      LHuman := TEhaiInteractionAction.CreateCandidate(
        1, 'operator', eipAuthorize, LFrameOk.ContextBinding, 0, esHuman).WithTimestampUtc(LUtc);
      LHumanDrift := TEhaiInteractionAction.CreateCandidate(
        1, 'operator', eipAuthorize, LFrameDrift.ContextBinding, 0, esHuman).WithTimestampUtc(LUtc);

      // Generic ExecuteAction still refuses destructive controls.
      LRes := LEngine.ExecuteAction(MakeRequest('d-gen', 'prof.w4b.dest', 'btn-wipe'));
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      // Zero-initialized Default(...) action MUST fail closed (ordinal-0 bypass regression).
      LRes := LEngine.ExecuteDestructive(
        MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), Default(TEhaiInteractionAction));
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      // esAI, non-committing eipInform, missing timestamp, and wrong action context all rejected.
      LRes := LEngine.ExecuteDestructive(MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), LAi);
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      LRes := LEngine.ExecuteDestructive(MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), LInform);
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      LRes := LEngine.ExecuteDestructive(MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), LNoTs);
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      LRes := LEngine.ExecuteDestructive(MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), LWrongAct);
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      // Stale EnvHash inside human action context fails EhaiCheckContextDrift.
      LEnv.Fingerprint.Title := 'window-changed-before-call';
      LRes := LEngine.ExecuteDestructive(MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), LHuman);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(0, LDev.ClickCount);
      LEnv.Free;
      LEnv := TTestEnv.Create;
      LEngine.SetEnvProvider(LEnv.Provider);

      // Missing callback rejected.
      LRes := LEngine.ExecuteDestructive(MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), LHuman);
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      // Context drift during confirmation callback fails closed with 0 clicks.
      LEngine.SetDestructiveConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LEnv.Fingerprint.Title := 'window-changed-mid-confirm';
          Result := True;
        end);
      LRes := LEngine.ExecuteDestructive(MakeRequest('d-drift', 'prof.w4b.dest', 'btn-wipe'), LHumanDrift);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(0, LDev.ClickCount);

      // Restore initial env and commit cleanly.
      LEnv.Free;
      LEnv := TTestEnv.Create;
      LEngine.SetEnvProvider(LEnv.Provider);
      LEngine.SetDestructiveConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          Inc(LConfirmCount);
          Result := True;
        end);
      LRes := LEngine.ExecuteDestructive(MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), LHuman);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(1, LConfirmCount);
      Assert.AreEqual(1, LDev.ClickCount);
      Assert.AreEqual('confirmed', LStore.GetCommitState('d-ok'));

      // Duplicate replay of committed action ID is blocked with 0 extra clicks.
      LRes := LEngine.ExecuteDestructive(MakeRequest('d-ok', 'prof.w4b.dest', 'btn-wipe'), LHuman);
      Assert.AreEqual(Ord(gvCommitDuplicateBlocked), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(1, LDev.ClickCount);
    finally
      LEngine.Free;
      LEnv.Free;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopW4BKernel.Test_Engine_ReconcileUncertainCommit_EnforcesEsHuman;
var
  LDir: string;
  LStore: TGuiProfileStore;
  LDev: TFakeDevice;
  LEngine: TGuiActionEngine;
  LCtx: TEhaiContextBinding;
  LWrongCtx: TEhaiContextBinding;
  LUtc: TEhaiUtc;
  LHuman: TEhaiInteractionAction;
  LWrongAct: TEhaiInteractionAction;
  LAi: TEhaiInteractionAction;
  LRegen: TEhaiInteractionAction;
  LErr: string;
begin
  LStore := NewTestStore(LDir);
  try
    InstallSingleControlPack(LStore, 'prof.w4b.rec', 'btn-pay', 'commit');
    Assert.IsTrue(LStore.TryBeginCommit('act-u1', 'prof.w4b.rec', 'btn-pay', 1, 'env-h', Now));
    Assert.IsTrue(LStore.MarkCommitUncertain('act-u1', Now));

    LDev := TFakeDevice.Create;
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    LUtc := TEhaiUtc.CaptureSystemUtcNow;
    try
      LCtx := TEhaiContextBinding.CreateVersioned('desktop', 'act-u1', 'prof.w4b.rec',
        'btn-pay', 'da001-host.exe', 'desktop.w4b', 'env-h', 1);
      LWrongCtx := TEhaiContextBinding.CreateVersioned('desktop', 'act-other', 'prof.w4b.rec',
        'btn-pay', 'da001-host.exe', 'desktop.w4b', 'env-h', 1);
      LAi := TEhaiInteractionAction.CreateCandidate(1, 'ai', eipJudge, LCtx, 0, esAI).WithTimestampUtc(LUtc);
      LRegen := TEhaiInteractionAction.CreateRegenerate(eipJudge, LCtx, 0, esHuman).WithTimestampUtc(LUtc);
      LWrongAct := TEhaiInteractionAction.CreateCandidate(1, 'operator', eipJudge, LWrongCtx, 0, esHuman).WithTimestampUtc(LUtc);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'operator', eipJudge, LCtx, 0, esHuman).WithTimestampUtc(LUtc);

      Assert.IsFalse(LEngine.ReconcileUncertainCommit('act-u1', Default(TEhaiInteractionAction), True, 'checked', LErr));
      Assert.AreEqual('COMMITTING_PROFILE_REQUIRED', LErr);

      Assert.IsFalse(LEngine.ReconcileUncertainCommit('act-u1', LAi, True, 'checked', LErr));
      Assert.AreEqual('ES_HUMAN_PROVENANCE_REQUIRED', LErr);

      Assert.IsFalse(LEngine.ReconcileUncertainCommit('act-u1', LRegen, True, 'checked', LErr));
      Assert.AreEqual('EXPLICIT_HUMAN_CHOOSE_REQUIRED', LErr);

      Assert.IsFalse(LEngine.ReconcileUncertainCommit('act-u1', LWrongAct, True, 'checked', LErr));
      Assert.AreEqual('ACTION_CONTEXT_MISMATCH', LErr);

      Assert.IsFalse(LEngine.ReconcileUncertainCommit('act-u1', LHuman, True, '', LErr));
      Assert.AreEqual('EVIDENCE_NOTE_REQUIRED', LErr);

      Assert.IsTrue(LEngine.ReconcileUncertainCommit('act-u1', LHuman, False,
        'Verified remote state committed', LErr), LErr);
      Assert.AreEqual('confirmed', LStore.GetCommitState('act-u1'));
    finally
      LEngine.Free;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopW4BKernel.Test_Win32SystemBackends_VmSmoke_OwnIntegrityBoundsAndFactory;
var
  LFocusBack: IWin32FocusBackend;
  LFocusState: TWin32FocusState;
  LSink: IWin32InputSink;
  LBounds: TRect;
  LNormX, LNormY: Integer;
  LImeBack: IWin32ImeBackend;
  LImeSnap: TWin32ImeSnapshot;
  LDir: string;
  LStore: TGuiProfileStore;
  LEngine: TGuiActionEngine;
begin
  LFocusBack := TWin32SystemFocusBackend.Create;
  LFocusState := LFocusBack.ProbeWindow(GetDesktopWindow);
  Assert.IsTrue(LFocusState.IsValidWindow);
  Assert.IsTrue(LFocusState.CallerIntegrity <> wilUnknown);

  LSink := TWin32SendInputSink.Create;
  LBounds := LSink.GetVirtualDesktopBounds;
  Assert.IsTrue((LBounds.Right - LBounds.Left) > 0);
  Assert.IsTrue((LBounds.Bottom - LBounds.Top) > 0);
  Assert.IsTrue(NormalizeVirtualDesktopPoint(
    Point((LBounds.Left + LBounds.Right) div 2, (LBounds.Top + LBounds.Bottom) div 2),
    LBounds, LNormX, LNormY));
  Assert.IsTrue((LNormX >= 0) and (LNormX <= 65535));
  Assert.IsTrue((LNormY >= 0) and (LNormY <= 65535));

  LImeBack := TWin32SystemImeBackend.Create;
  LImeSnap := LImeBack.ProbeSnapshot(0, 50);
  Assert.IsFalse(LImeSnap.Captured);

  LStore := NewTestStore(LDir);
  try
    LEngine := TGuiActionEngine.CreateWithWin32Platform(LStore);
    LEngine.Free;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopW4BKernel.Test_W4BBoundary_NoFormsFmxLlmOrBrowserInW4BUnits;
const
  CUnits: array[0..3] of string = (
    'Features\DeepBase.Platform.Win32.Focus.pas',
    'Features\DeepBase.Platform.Win32.Ime.pas',
    'Features\DeepBase.Platform.Win32.Input.pas',
    'Features\DeepBase.Desktop.Actor.InputWin32.pas'
  );
  CForbidden: array[0..6] of string = (
    '\bVcl\.Forms\b',
    '\bFMX\.',
    '\bDeepBase\.LLM',
    '\bDeepBase\.Browser',
    '\bDOMIN\b',
    '\bDeepCompare\b',
    '\bDeepShine\b'
  );
var
  LRoot: string;
  LRel: string;
  LCode: string;
  LPat: string;
begin
  LRoot := FindRepoRoot;
  for LRel in CUnits do
  begin
    LCode := StripCommentsAndStrings(
      TFile.ReadAllText(TPath.Combine(LRoot, LRel), TEncoding.UTF8));
    for LPat in CForbidden do
      Assert.IsFalse(TRegEx.IsMatch(LCode, LPat, [roIgnoreCase]),
        Format('W4B boundary violation in %s: matched %s', [LRel, LPat]));
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopW4BKernel);

end.

unit Test.DeepBase.Desktop.Wp7d;

{ ============================================================================
  Test.DeepBase.Desktop.Wp7d - L1-WP7D Headless Contract Tests & Bench

  Covers:
    1. DefaultEnvCapture empty-class reject, ValidateCursorBeforeLeftDown,
       MoveAndLeftClickEx hover user-interrupt & LEFTDOWN-ok/LEFTUP-fail,
       Bridge.Cdp pre-send vs post-send dispatch state truth
    2. Engine calibration prior & per-control size/DPI relaxation:
       grlWrite non-WebDom relaxed, grlCommit/grlDestructive/glkWebDom strict,
       gvCalibrationRejected non-circuiting tombstone, ValidateGrant v2
    3. Post-confirm double-DB re-check (LeaseRev bump -> context changed),
       1px jitter pass / 3px fail, ProbeAndHoverStep zero consumer.db write,
       ExecuteDestructive wired through pre-click guard & 4-state commit lock
    4. Latency benchmark reporting P50/P95/P99 (ms)
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.IOUtils,
  System.JSON,
  System.Zip,
  System.DateUtils,
  System.Diagnostics,
  System.Generics.Collections,
  System.Rtti,
  Winapi.Windows,
  FireDAC.Comp.Client,
  FireDAC.Stan.Def,
  FireDAC.Stan.Param,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  DeepBase.EHAI.Types,
  DeepBase.ICS.Contracts,
  DeepBase.Crypto.RSA,
  DeepBase.Crypto.JCS,
  DeepBase.Manifest.Verifier,
  DeepBase.Browser.Types,
  DeepBase.ClipboardGuard,
  DeepBase.Platform.Win32.Ime,
  DeepBase.Platform.Win32.Focus,
  DeepBase.Platform.Win32.Input,
  DeepBase.Platform.Win32.WindowFinder,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Calibration,
  DeepBase.Desktop.Actor.Locators,
  DeepBase.Desktop.Actor.InputWin32,
  DeepBase.Desktop.Actor.Engine,
  DeepBase.Desktop.Actor.Bridge.Cdp,
  Da001.TestKit;

type
  [TestFixture]
  TTestDesktopWp7d = class
  public
    [Test]
    procedure Test_Wp7d_EnvCaptureCursorGuardAndCdpDispatchTruth;
    [Test]
    procedure Test_Wp7d_EngineCalibrationScopeAndGrantV2;
    [Test]
    procedure Test_Wp7d_PostConfirmDoubleDbProbeAndDestructive;
    [Test]
    procedure Test_Wp7d_LatencyBenchmark_P50P95P99;
    [Test]
    procedure Test_Wp7d_R4_KeyPrepFocusV2ConfirmAndDispatchExceptions;
    [Test]
    procedure Test_Wp7d_R6_GrantRebindCursorOrderAndVerifyReentry;
  end;

implementation

type
  TWp7dFakeInputSink = class(TInterfacedObject, IWin32InputSink)
  public
    Bounds: TRect;
    DispatchCalls: Integer;
    MouseDownCalls: Integer;
    MouseUpCalls: Integer;
    FailOnMouseUp: Boolean;
    function GetVirtualDesktopBounds: TRect;
    function DispatchInputs(const AInputs: TArray<TInput>;
      out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
  end;

  TWp7dFakeFocusBackend = class(TInterfacedObject, IWin32FocusBackend)
  public
    DropForeground: Boolean;
    function ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
    function RequestForeground(ATargetHwnd: HWND; out AError: string): Boolean;
  end;

  TWp7dCallbackImeGuard = class(TInterfacedObject, IWin32ImeGuard)
  public
    OnSuspend: TProc;
    RestoreCalls: Integer;
    function ProbeSnapshot(ATargetHwnd: HWND): TWin32ImeSnapshot;
    function IsComposing(ATargetHwnd: HWND): Boolean;
    function TrySuspendForDirectInput(ATargetHwnd: HWND; AAbortIfComposing: Boolean;
      out ASnapshot: TWin32ImeSnapshot; out AError: string): Boolean;
    procedure Restore(const ASnapshot: TWin32ImeSnapshot);
  end;

  TWp7dCallbackClipboardGuard = class(TInterfacedObject, IClipboardGuard)
  public
    OnSetContent: TProc;
    SetCalls: Integer;
    RestoreCalls: Integer;
    procedure Save;
    procedure SetContent(const Text: string);
    procedure SetContentBytes(const Fmt: Integer; const Data: TBytes);
    procedure DoPaste;
    procedure Restore;
    function GetOriginalContent: string;
    function IsSaved: Boolean;
  end;

  TWp7dFakeBoundLease = class(TInterfacedObject, IBoundWindowLease)
  private
    FGuid: string;
    FEpoch: Int64;
    FTargetHwnd: HWND;
  public
    Valid: Boolean;
    RaiseNextVerify: Boolean;
    OnVerify: TProc;
    constructor Create(AGuid: string; AEpoch: Int64; ATargetHwnd: HWND = HWND(1001));
    function GetIdentity: TWindowTripleIdentity;
    function GetBindingInstanceGuid: string;
    function GetProcessLocalEpoch: Int64;
    function GetProcessHandle: THandle;
    function Verify(out AVerdict: TWindowBindVerdict; out AErr: string): Boolean;
  end;

  TWp7dThrowingDevice = class(TInterfacedObject, IDesktopInputDevice, IDesktopInputTargetBindable)
  public
    RaiseOnClick: Boolean;
    RaiseOnText: Boolean;
    ClickCalls: Integer;
    TextCalls: Integer;
    BindCalls: Integer;
    LastTargetHwnd: HWND;
    OnBeforeAbortCheck: TProc;
    OnAfterClick: TProc;
    OnBindTarget: TProc<Integer, HWND>;
    procedure BindTargetWindow(ATargetHwnd: HWND);
    function MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
    function HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
    function SendUnicodeText(const AText: string): TGuiGateVerdict;
    function PasteWithGuard(const AText: string; const AGuard: IClipboardGuard;
      ARestoreDelayMs: Cardinal = 200): TGuiGateVerdict;
    function SendShortcut(const AVkModifiers: TArray<Word>; AKey: Word): TGuiGateVerdict;
  end;

  TWp7dThrowingWebDomExecutor = class(TInterfacedObject, IWebDomExecutor)
  public
    RaiseOnDispatch: Boolean;
    DispatchCalls: Integer;
    function ExecuteScript(const AScript: string;
      const AArgs: TArray<TValue>): TValue;
    function ExecuteDispatch(const APayloadJson: string): Boolean;
  end;

  TWp7dFakeBrowserSession = class(TInterfacedObject, IBrowserAutomationSession)
  public
    ReturnTransportFail: Boolean;
    RaiseOnCall: Boolean;
    ResponseJson: string;
    function IsReady: Boolean;
    function GetCurrentUrl: string;
    function GetLastError: string;
    function Navigate(const AUrl: string; ATimeoutMs: Integer;
      out AError: string): Boolean;
    function ExecuteScript(const AScript: string;
      out AError: string): Boolean;
    function EvaluateScript(const AScript: string; ATimeoutMs: Integer;
      out AJsonResult, AError: string): Boolean;
    function CallDevToolsProtocol(const AMethod, AParams: string;
      ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
    function CaptureScreenshot(out AImage: TBytes;
      out AError: string): Boolean;
  end;

function TWp7dFakeInputSink.GetVirtualDesktopBounds: TRect;
begin
  Result := Bounds;
end;

function TWp7dFakeInputSink.DispatchInputs(const AInputs: TArray<TInput>;
  out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
var
  I: Integer;
begin
  Inc(DispatchCalls);
  ASentCount := 0;
  ALastError := 0;
  Result := True;
  for I := 0 to High(AInputs) do
  begin
    if (AInputs[I].Itype = INPUT_MOUSE) and
       ((AInputs[I].mi.dwFlags and MOUSEEVENTF_LEFTDOWN) <> 0) then
      Inc(MouseDownCalls);
    if (AInputs[I].Itype = INPUT_MOUSE) and
       ((AInputs[I].mi.dwFlags and MOUSEEVENTF_LEFTUP) <> 0) then
    begin
      Inc(MouseUpCalls);
      if FailOnMouseUp then
      begin
        ALastError := 5;
        Result := False;
        Break;
      end;
    end;
  end;
  if Result then
    ASentCount := Cardinal(Length(AInputs));
end;

function TWp7dFakeFocusBackend.ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
begin
  Result := Default(TWin32FocusState);
  Result.TargetHwnd := ATargetHwnd;
  Result.IsValidWindow := True;
  Result.IsForegroundOrChild := not DropForeground;
end;

function TWp7dCallbackImeGuard.ProbeSnapshot(ATargetHwnd: HWND): TWin32ImeSnapshot;
begin
  Result := Default(TWin32ImeSnapshot);
  Result.TargetHwnd := ATargetHwnd;
end;

function TWp7dCallbackImeGuard.IsComposing(ATargetHwnd: HWND): Boolean;
begin
  Result := False;
end;

function TWp7dCallbackImeGuard.TrySuspendForDirectInput(ATargetHwnd: HWND;
  AAbortIfComposing: Boolean; out ASnapshot: TWin32ImeSnapshot;
  out AError: string): Boolean;
begin
  AError := '';
  ASnapshot := Default(TWin32ImeSnapshot);
  ASnapshot.TargetHwnd := ATargetHwnd;
  ASnapshot.Captured := True;
  if Assigned(OnSuspend) then
    OnSuspend();
  Result := True;
end;

procedure TWp7dCallbackImeGuard.Restore(const ASnapshot: TWin32ImeSnapshot);
begin
  Inc(RestoreCalls);
end;

procedure TWp7dCallbackClipboardGuard.Save;
begin
end;

procedure TWp7dCallbackClipboardGuard.SetContent(const Text: string);
begin
  Inc(SetCalls);
  if Assigned(OnSetContent) then
    OnSetContent();
end;

procedure TWp7dCallbackClipboardGuard.SetContentBytes(const Fmt: Integer;
  const Data: TBytes);
begin
end;

procedure TWp7dCallbackClipboardGuard.DoPaste;
begin
end;

procedure TWp7dCallbackClipboardGuard.Restore;
begin
  Inc(RestoreCalls);
end;

function TWp7dCallbackClipboardGuard.GetOriginalContent: string;
begin
  Result := 'orig';
end;

function TWp7dCallbackClipboardGuard.IsSaved: Boolean;
begin
  Result := True;
end;

constructor TWp7dFakeBoundLease.Create(AGuid: string; AEpoch: Int64; ATargetHwnd: HWND);
begin
  inherited Create;
  FGuid := AGuid;
  FEpoch := AEpoch;
  FTargetHwnd := ATargetHwnd;
  Valid := True;
end;

function TWp7dFakeBoundLease.GetIdentity: TWindowTripleIdentity;
begin
  Result := Default(TWindowTripleIdentity);
  Result.FrameRoot.Hwnd := FTargetHwnd;
  Result.Geometry.Hwnd := FTargetHwnd;
  Result.FrameRoot.RealClass := 'Wp7dHostWnd';
  Result.ProcessExeName := 'wp7d-host.exe';
end;

function TWp7dFakeBoundLease.GetBindingInstanceGuid: string;
begin
  Result := FGuid;
end;

function TWp7dFakeBoundLease.GetProcessLocalEpoch: Int64;
begin
  Result := FEpoch;
end;

function TWp7dFakeBoundLease.GetProcessHandle: THandle;
begin
  Result := 0;
end;

function TWp7dFakeBoundLease.Verify(out AVerdict: TWindowBindVerdict; out AErr: string): Boolean;
begin
  if RaiseNextVerify then
  begin
    RaiseNextVerify := False;
    raise Exception.Create('r5-03-verify-boom');
  end;
  if Assigned(OnVerify) then
    OnVerify();
  if Valid then
  begin
    AVerdict := wbvOk;
    AErr := '';
    Result := True;
  end
  else
  begin
    AVerdict := wbvNeedsRebind;
    AErr := 'LEASE_INVALID';
    Result := False;
  end;
end;

procedure TWp7dThrowingDevice.BindTargetWindow(ATargetHwnd: HWND);
begin
  Inc(BindCalls);
  LastTargetHwnd := ATargetHwnd;
  if Assigned(OnBindTarget) then
    OnBindTarget(BindCalls, ATargetHwnd);
end;

function TWp7dThrowingDevice.MoveAndLeftClick(const AScreenPt: TPoint;
  AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
begin
  if Assigned(OnBeforeAbortCheck) then
    OnBeforeAbortCheck();
  if Assigned(AAbortCheck) and AAbortCheck() then
    Result := gvWindowOccluded
  else if RaiseOnClick then
    raise Exception.Create('r4-03-click-boom')
  else
  begin
    Inc(ClickCalls);
    if Assigned(OnAfterClick) then
      OnAfterClick();
    Result := gvOk;
  end;
end;

function TWp7dThrowingDevice.HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
begin
  Result := gvOk;
end;

function TWp7dThrowingDevice.SendUnicodeText(const AText: string): TGuiGateVerdict;
begin
  Inc(TextCalls);
  if RaiseOnText then
    raise Exception.Create('r4-03-text-boom');
  Result := gvOk;
end;

function TWp7dThrowingDevice.PasteWithGuard(const AText: string;
  const AGuard: IClipboardGuard; ARestoreDelayMs: Cardinal): TGuiGateVerdict;
begin
  Inc(TextCalls);
  if RaiseOnText then
    raise Exception.Create('r4-03-paste-boom');
  Result := gvOk;
end;

function TWp7dThrowingDevice.SendShortcut(const AVkModifiers: TArray<Word>;
  AKey: Word): TGuiGateVerdict;
begin
  Result := gvOk;
end;

function TWp7dThrowingWebDomExecutor.ExecuteScript(const AScript: string;
  const AArgs: TArray<TValue>): TValue;
begin
  Result := TValue.Empty;
end;

function TWp7dThrowingWebDomExecutor.ExecuteDispatch(
  const APayloadJson: string): Boolean;
begin
  Inc(DispatchCalls);
  if RaiseOnDispatch then
    raise Exception.Create('r4-03-cdp-boom');
  Result := True;
end;

function TWp7dFakeFocusBackend.RequestForeground(ATargetHwnd: HWND;
  out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function TWp7dFakeBrowserSession.IsReady: Boolean;
begin
  Result := True;
end;

function TWp7dFakeBrowserSession.GetCurrentUrl: string;
begin
  Result := 'https://local.test';
end;

function TWp7dFakeBrowserSession.GetLastError: string;
begin
  Result := '';
end;

function TWp7dFakeBrowserSession.Navigate(const AUrl: string; ATimeoutMs: Integer;
  out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function TWp7dFakeBrowserSession.ExecuteScript(const AScript: string;
  out AError: string): Boolean;
begin
  AError := '';
  Result := False;
end;

function TWp7dFakeBrowserSession.EvaluateScript(const AScript: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
begin
  AJsonResult := '';
  AError := '';
  Result := False;
end;

function TWp7dFakeBrowserSession.CallDevToolsProtocol(const AMethod,
  AParams: string; ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
begin
  if RaiseOnCall then
    raise Exception.Create('cdp socket dropped');
  if ReturnTransportFail then
  begin
    AJsonResult := '';
    AError := 'timeout';
    Result := False;
  end
  else
  begin
    AJsonResult := ResponseJson;
    AError := '';
    Result := True;
  end;
end;

function TWp7dFakeBrowserSession.CaptureScreenshot(out AImage: TBytes;
  out AError: string): Boolean;
begin
  AImage := nil;
  AError := '';
  Result := False;
end;

function MakeWp7dControl(const AKey, ARisk, ALocatorKind: string;
  AX, AY, AW, AH: Integer; const ACommitMode: string = 'scoped_token'): string;
var
  LObj, LRect: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('control_key', AKey);
    LObj.AddPair('risk_level', ARisk);
    LObj.AddPair('locator_kind', ALocatorKind);
    LObj.AddPair('commit_guard_mode', ACommitMode);
    LObj.AddPair('layout_tolerance_px', TJSONNumber.Create(4));
    LObj.AddPair('hover_settle_ms', TJSONNumber.Create(0));
    LRect := TJSONObject.Create;
    LRect.AddPair('x', TJSONNumber.Create(AX));
    LRect.AddPair('y', TJSONNumber.Create(AY));
    LRect.AddPair('w', TJSONNumber.Create(AW));
    LRect.AddPair('h', TJSONNumber.Create(AH));
    LObj.AddPair('expected_rect_rel', LRect);
    if ALocatorKind = 'web_dom' then
      LObj.AddPair('web_selector', '#btn-submit');
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function MakeWp7dProfileJson(const AProfileKey: string; AGeneration: Int64;
  const AControlsArrayJson: string; AAbiMinor: Integer = 1;
  const AOrigin: string = 'client_physical_px'): string;
var
  LObj, LAbi: TJSONObject;
  LArr: TJSONValue;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('profile_key', AProfileKey);
    LObj.AddPair('app_id', 'wp7d-app');
    LObj.AddPair('version', '1.0');
    LObj.AddPair('generation', TJSONNumber.Create(AGeneration));
    LObj.AddPair('locator_strategy', 'uia');
    LObj.AddPair('process_exe_name', 'wp7d-host.exe');
    LObj.AddPair('window_class', 'Wp7dHostWnd');
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(100));
    LObj.AddPair('expected_w', TJSONNumber.Create(800));
    LObj.AddPair('expected_h', TJSONNumber.Create(600));
    LObj.AddPair('os_major', TJSONNumber.Create(10));
    LObj.AddPair('trust_tier', 'prod');
    LObj.AddPair('promotion_stage', 'prod');
    LObj.AddPair('calibrator_id', 'wp7d-cal');
    LObj.AddPair('approver_id', 'wp7d-app');
    if AOrigin <> '' then
      LObj.AddPair('geometry_origin', AOrigin);
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(AAbiMinor));
    LObj.AddPair('abi', LAbi);
    LArr := TJSONObject.ParseJSONValue(AControlsArrayJson);
    LObj.AddPair('controls', LArr);
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function BuildWp7dPack(const AProfileJson: string; AGeneration: Int64;
  AAbiMinor: Integer = 1): TBytes;
var
  LManifest, LSigning, LFile, LAbi: TJSONObject;
  LFiles: TJSONArray;
  LSigner: TRSASigner;
  LSignature, LCanon: string;
  LZip: TZipFile;
  LMs, LTmp: TMemoryStream;
  LProfileBytes, LManifestBytes: TBytes;
  LPair: TJSONPair;
begin
  LProfileBytes := FakeText(AProfileJson);
  LManifest := TJSONObject.Create;
  try
    LManifest.AddPair('signing_key_id', Da001TestKeyId);
    LManifest.AddPair('algorithm', CManifestAlgorithmRsaSha256);
    LManifest.AddPair('generation', TJSONNumber.Create(AGeneration));
    LManifest.AddPair('issued_at',
      DateToISO8601(IncSecond(TTimeZone.Local.ToUniversalTime(Now), -5), True));
    LManifest.AddPair('expires_at',
      DateToISO8601(IncDay(TTimeZone.Local.ToUniversalTime(Now), 365), True));
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(AAbiMinor));
    LManifest.AddPair('abi', LAbi);
    LFiles := TJSONArray.Create;
    LFile := TJSONObject.Create;
    LFile.AddPair('path', 'profile.json');
    LFile.AddPair('sha256', Sha256HexOf(LProfileBytes));
    LFiles.AddElement(LFile);
    LManifest.AddPair('files', LFiles);
    LSigning := TJSONObject.Create;
    try
      for LPair in LManifest do
        if not SameText(LPair.JsonString.Value, 'signature') then
          LSigning.AddPair(LPair.Clone as TJSONPair);
      LCanon := TJsonCanonicalizer.Canonicalize(LSigning);
    finally
      LSigning.Free;
    end;
    LSigner := TRSASigner.Create;
    try
      if not LSigner.LoadPrivateKeyPEM(TEST_PRIVATE_PEM) then
        raise Exception.Create('wp7d signer load failed');
      LSignature := LSigner.Sign(LCanon);
    finally
      LSigner.Free;
    end;
    LManifest.AddPair('signature', LSignature);
    LManifestBytes := FakeText(LManifest.ToJSON);
  finally
    LManifest.Free;
  end;
  LMs := TMemoryStream.Create;
  try
    LZip := TZipFile.Create;
    try
      LZip.Open(LMs, zmWrite);
      LTmp := TMemoryStream.Create;
      try
        LTmp.WriteBuffer(LProfileBytes, Length(LProfileBytes));
        LTmp.Position := 0;
        LZip.Add(LTmp, 'profile.json');
      finally
        LTmp.Free;
      end;
      LTmp := TMemoryStream.Create;
      try
        LTmp.WriteBuffer(LManifestBytes, Length(LManifestBytes));
        LTmp.Position := 0;
        LZip.Add(LTmp, 'manifest.json');
      finally
        LTmp.Free;
      end;
      LZip.Close;
    finally
      LZip.Free;
    end;
    LMs.Position := 0;
    SetLength(Result, LMs.Size);
    LMs.ReadBuffer(Result, LMs.Size);
  finally
    LMs.Free;
  end;
end;

function MakeEnvAt(AW, AH, ADpi: Integer; const AScope: string = 'mon-edid-1'): TGuiEnvFingerprint;
begin
  Result := Default(TGuiEnvFingerprint);
  Result.WindowHandle := HWND(1001);
  Result.FrameRootHwnd := HWND(1001);
  Result.ForegroundHwnd := HWND(1001);
  Result.WindowRect := Rect(0, 0, AW, AH);
  Result.OuterWindowRectPx := Rect(0, 0, AW, AH);
  Result.ClientScreenRectPx := Rect(0, 0, AW, AH);
  Result.VisibleFrameRectPx := Rect(0, 0, AW, AH);
  Result.ScreenOrigin := Point(0, 0);
  Result.ProcessExeName := 'wp7d-host.exe';
  Result.WindowClass := 'Wp7dHostWnd';
  Result.Title := 'Wp7d';
  Result.DpiScalePct := ADpi;
  Result.ScreenScopeKey := AScope;
  Result.MonitorDpiPct := ADpi;
end;

function MakeActionReq(const AId, AProf, ACtrl: string): TGuiActionRequest;
begin
  Result := Default(TGuiActionRequest);
  Result.ActionId := AId;
  Result.ProfileKey := AProf;
  Result.ControlKey := ACtrl;
end;

procedure TTestDesktopWp7d.Test_Wp7d_EnvCaptureCursorGuardAndCdpDispatchTruth;
var
  LBundle: TGuiProfileBundle;
  LEnv: TGuiEnvFingerprint;
  LMsg, LReason: string;
  LGuard: TWin32PreClickGuard;
  LSink: TWp7dFakeInputSink;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LDev: TWin32DesktopInputDevice;
  LState: TGuiDispatchState;
  LVerdict: TGuiGateVerdict;
  LSess: TWp7dFakeBrowserSession;
  LCdp: TCdpWebDomExecutor;
  LPayload: string;
begin
  // 1) DefaultEnvCapture must reject empty class and exe (no GetForegroundWindow fallback)
  LBundle := Default(TGuiProfileBundle);
  LVerdict := TGuiActionEngine.DefaultEnvCapture(LBundle, LEnv, LMsg);
  Assert.AreEqual(Ord(gvWindowNotFound), Ord(LVerdict));

  // 2) ValidateCursorBeforeLeftDown checks wide rect, <=6px exact pixel, and FrameRoot
  LGuard := Default(TWin32PreClickGuard);
  LGuard.FrameRootHwnd := HWND(200);
  LGuard.ClientScreenRectPx := Rect(10, 10, 210, 210);
  LGuard.LocatedRectPx := Rect(50, 50, 100, 80);
  LGuard.ClickPointPx := Point(75, 65);
  LGuard.Enforced := True;
  Assert.IsTrue(ValidateCursorBeforeLeftDown(Point(75, 65), HWND(200), LGuard, LReason));
  Assert.IsFalse(ValidateCursorBeforeLeftDown(Point(51, 51), HWND(200), LGuard, LReason));
  Assert.IsFalse(ValidateCursorBeforeLeftDown(Point(75, 65), HWND(999), LGuard, LReason));
  Assert.IsFalse(ValidateCursorBeforeLeftDown(Point(5, 5), HWND(200), LGuard, LReason));
  LGuard.LocatedRectPx := Rect(50, 50, 56, 56);
  LGuard.ClickPointPx := Point(53, 53);
  Assert.IsTrue(ValidateCursorBeforeLeftDown(Point(53, 53), HWND(200), LGuard, LReason));
  Assert.IsFalse(ValidateCursorBeforeLeftDown(Point(54, 53), HWND(200), LGuard, LReason));

  // 3) MoveAndLeftClickEx: user moved cursor away -> gvUserInterrupted + gdsNotDispatched + 0 LEFTDOWN
  LSink := TWp7dFakeInputSink.Create;
  LSink.Bounds := Rect(-1920, 0, 1920, 1080);
  LFocus := TWin32FocusGuard.Create(TWp7dFakeFocusBackend.Create);
  LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
  LDev := TWin32DesktopInputDevice.Create(LDriver, False);
  try
    LDriver.SetCursorProbe(
      function(out ACursorPt: TPoint; out APointRootHwnd: HWND): Boolean
      begin
        ACursorPt := Point(300, 300);
        APointRootHwnd := HWND(200);
        Result := True;
      end);
    LVerdict := LDev.MoveAndLeftClickEx(Point(75, 65), 0, nil, HWND(200),
      Rect(10, 10, 210, 210), Rect(50, 50, 100, 80), LState);
    Assert.AreEqual(Ord(gvUserInterrupted), Ord(LVerdict));
    Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState));
    Assert.AreEqual(0, LSink.MouseDownCalls);

    // 4) LEFTDOWN ok + LEFTUP fail -> gvCommitUncertain + gdsDispatchUncertain
    LDriver.SetCursorProbe(
      function(out ACursorPt: TPoint; out APointRootHwnd: HWND): Boolean
      begin
        ACursorPt := Point(75, 65);
        APointRootHwnd := HWND(200);
        Result := True;
      end);
    LSink.FailOnMouseUp := True;
    LVerdict := LDev.MoveAndLeftClickEx(Point(75, 65), 0, nil, HWND(200),
      Rect(10, 10, 210, 210), Rect(50, 50, 100, 80), LState);
    Assert.AreEqual(Ord(gvCommitUncertain), Ord(LVerdict));
    Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LState));
    Assert.AreEqual(1, LSink.MouseDownCalls);
  finally
    LDev.Free;
    LDriver.Free;
    LFocus.Free;
  end;

  // 5) Bridge.Cdp dispatch state truth: pre-send miss vs post-send error vs success
  LSess := TWp7dFakeBrowserSession.Create;
  LCdp := TCdpWebDomExecutor.CreateFromSession(LSess, 1000);
  try
    LPayload := '{"selector":"#ok","framePath":[],"shadowHosts":[]}';
    Assert.IsFalse(LCdp.ExecuteDispatchEx('{invalid', LState));
    Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState));

    LSess.ResponseJson := '{"result":{"type":"string","value":"not_found"}}';
    Assert.IsFalse(LCdp.ExecuteDispatchEx(LPayload, LState));
    Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState));

    LSess.ReturnTransportFail := True;
    Assert.IsFalse(LCdp.ExecuteDispatchEx(LPayload, LState));
    Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LState));

    LSess.ReturnTransportFail := False;
    LSess.RaiseOnCall := True;
    Assert.IsFalse(LCdp.ExecuteDispatchEx(LPayload, LState));
    Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LState));

    LSess.RaiseOnCall := False;
    LSess.ResponseJson := '{"result":{"type":"string","value":"clicked"}}';
    Assert.IsTrue(LCdp.ExecuteDispatchEx(LPayload, LState));
    Assert.AreEqual(Ord(gdsDispatched), Ord(LState));
  finally
    LCdp.Free;
  end;
end;

procedure TTestDesktopWp7d.Test_Wp7d_EngineCalibrationScopeAndGrantV2;
var
  LDir, LCalDb, LMsg, LGuid, LErr: string;
  LStore: TGuiProfileStore;
  LCal: TGuiCalibrationStore;
  LDev: TFakeDevice;
  LLoc: TFakeLocator;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LLease: TGuiCalibrationLease;
  LRes: TGuiActionResult;
  LReq: TGuiActionRequest;
  LCtrls: string;
  LNow: TDateTime;
  LTombMax: Int64;
  LFrame: TIcsPreviewEnvFrame;
  LScopeHashV2: string;
begin
  LStore := NewTestStore(LDir);
  LCalDb := TPath.Combine(LDir, 'gui_calibration.db');
  LCal := TGuiCalibrationStore.Create(LCalDb, LStore.ConsumerDbPath);
  LCal.EnsureSchema;
  LCal.GetDbInstanceGuid(LGuid);
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  try
    LCtrls := '[' +
      MakeWp7dControl('c-write', 'write', 'uia', 100, 100, 80, 30) + ',' +
      MakeWp7dControl('c-commit', 'commit', 'uia', 100, 150, 80, 30, 'scoped_token') + ',' +
      MakeWp7dControl('c-commit-clean', 'commit', 'uia', 100, 250, 80, 30, 'scoped_token') + ',' +
      MakeWp7dControl('c-web', 'write', 'web_dom', 100, 200, 80, 30) +
      ']';
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(
      BuildWp7dPack(MakeWp7dProfileJson('prof.wp7d', 1, LCtrls), 1), LMsg)), LMsg);

    LDev := TFakeDevice.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetCalibrationStore(LCal, 'cons-a');
      LEngine.SetLogonLuidProvider(function: string begin Result := '000000000000abcd'; end);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEngine.RegisterLocator(glkWebDom, TFakeLocator.Create(glkWebDom));
      LEnvNow := MakeEnvAt(900, 650, 125);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow;
          AMsg := '';
          Result := gvOk;
        end);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle;
          const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
          const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'post verify ok';
          Result := gvOk;
        end);

      // Save lease for c-write: offset +20,+10 with size/DPI relaxation
      LLease := Default(TGuiCalibrationLease);
      LLease.DbInstanceGuid := LGuid;
      LLease.LeaseId := 'lease-w';
      LLease.ConsumerId := 'cons-a';
      LLease.ProfileKey := 'prof.wp7d';
      LLease.ProfileGeneration := 1;
      LLease.ControlKey := 'c-write';
      LLease.ScreenScopeKey := 'mon-edid-1';
      LLease.ScopeKey := MakeCalibrationScopeKey('cons-a', 'prof.wp7d', 1, 'c-write', 'mon-edid-1');
      LLease.AnchorCorner := acTopLeft;
      LLease.BaseClientW := 800;
      LLease.BaseClientH := 600;
      LLease.OffsetDx := 20;
      LLease.OffsetDy := 10;
      LLease.AllowSizeOrDpiRelax := True;
      LLease.LeaseMode := clmShift12h;
      LLease.LogonLuidHex := '000000000000abcd';
      LLease.ExpiresAtUtc := IncHour(LNow, 6);
      LLease.State := 'active';
      Assert.IsTrue(LCal.TrySaveLease(LLease, 0, LNow, LErr), LErr);

      LLoc.Point := Point(160, 125);
      LLoc.Rect := Rect(120, 110, 200, 140);
      LRes := LEngine.WriteText(MakeActionReq('w-ok', 'prof.wp7d', 'c-write'));
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(1, LDev.ClickCount);

      // High-risk grlCommit and glkWebDom MUST stay strict on size/DPI even if lease exists
      LLease.LeaseId := 'lease-c';
      LLease.ControlKey := 'c-commit';
      LLease.ScopeKey := MakeCalibrationScopeKey('cons-a', 'prof.wp7d', 1, 'c-commit', 'mon-edid-1');
      Assert.IsTrue(LCal.TrySaveLease(LLease, 0, LNow, LErr), LErr);
      LRes := LEngine.CommitClick(MakeActionReq('c-strict', 'prof.wp7d', 'c-commit'));
      Assert.AreEqual(Ord(gvWindowSizeOrDpiMismatch), Ord(LRes.Verdict));

      LLease.LeaseId := 'lease-web';
      LLease.ControlKey := 'c-web';
      LLease.ScopeKey := MakeCalibrationScopeKey('cons-a', 'prof.wp7d', 1, 'c-web', 'mon-edid-1');
      Assert.IsTrue(LCal.TrySaveLease(LLease, 0, LNow, LErr), LErr);
      LRes := LEngine.WriteText(MakeActionReq('web-strict', 'prof.wp7d', 'c-web'));
      Assert.AreEqual(Ord(gvWindowSizeOrDpiMismatch), Ord(LRes.Verdict));

      // Out-of-bounds offset on c-write -> gvCalibrationRejected, tombstone written, circuit stays closed
      LLease.LeaseId := 'lease-w';
      LLease.ControlKey := 'c-write';
      LLease.ScopeKey := MakeCalibrationScopeKey('cons-a', 'prof.wp7d', 1, 'c-write', 'mon-edid-1');
      LLease.OffsetDx := 150;
      LLease.OffsetDy := 10;
      LLease.AnchorCorner := acTopRight; // 100 + 150 = 250 > max shift 160
      Assert.IsTrue(LCal.TrySaveLease(LLease, 1, LNow, LErr), LErr);
      LRes := LEngine.WriteText(MakeActionReq('w-rej', 'prof.wp7d', 'c-write'));
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LRes.Verdict));
      Assert.IsFalse(LStore.IsCircuitOpen('prof.wp7d', 1, 'c-write', LNow));
      Assert.IsTrue(LCal.QueryTombstoneMaxRev(LGuid, 'lease-w', LTombMax, LErr), LErr);
      Assert.AreEqual(Int64(2), LTombMax);

      // ValidateGrant rejects v1 downgrade on ABI 1.1 commit control, accepts GrantSchemaVer=2 + ScopeHashV2
      LEnvNow := MakeEnvAt(800, 600, 100);
      LLoc.Point := Point(140, 165);
      LLoc.Rect := Rect(100, 150, 180, 180);
      // Planted lease on c-commit also fails closed with gvCalibrationRejected at matching size
      LRes := LEngine.CommitClick(MakeActionReq('c-planted', 'prof.wp7d', 'c-commit'));
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LRes.Verdict));

      LLoc.Point := Point(140, 265);
      LLoc.Rect := Rect(100, 250, 180, 280);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeActionReq('g-v1', 'prof.wp7d', 'c-commit-clean'), LFrame, LRes), LRes.Message);
      LScopeHashV2 := Copy(LFrame.ContextBinding.InputRevision, Length('gui_scope_v2:') + 1, 200);

      LReq := MakeActionReq('g-v1', 'prof.wp7d', 'c-commit-clean');
      LReq.HasGrant := True;
      LReq.Grant.ActionId := 'g-v1';
      LReq.Grant.ProfileKey := 'prof.wp7d';
      LReq.Grant.Generation := 1;
      LReq.Grant.ControlKey := 'c-commit-clean';
      LReq.Grant.Nonce := 'n1';
      LReq.Grant.ExpiresAtUtc := IncHour(LNow, 1);
      LReq.Grant.GrantSchemaVer := 1;
      LReq.Grant.ScopeHash := TGuiActionEngine.ComputeScopeHash('prof.wp7d', 'c-commit-clean', 1, LRes.EnvHash);
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvCommitGrantInvalid), Ord(LRes.Verdict));

      LReq.Grant.GrantSchemaVer := 2;
      LReq.Grant.ScopeHash := LScopeHashV2;
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
    finally
      LEngine.Free;
    end;
  finally
    LCal.Free;
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7d.Test_Wp7d_PostConfirmDoubleDbProbeAndDestructive;
var
  LDir, LProbeDir, LCalDb, LMsg, LGuid, LErr: string;
  LStore, LProbeStore: TGuiProfileStore;
  LCal: TGuiCalibrationStore;
  LDev: TFakeDevice;
  LLoc: TFakeLocator;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LLease: TGuiCalibrationLease;
  LFrame: TIcsPreviewEnvFrame;
  LRes: TGuiActionResult;
  LTrackWarn: Boolean;
  LHuman: TEhaiInteractionAction;
  LNow: TDateTime;
  LSink: TWp7dFakeInputSink;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LRealDev: TWin32DesktopInputDevice;
  LCtrls: string;
  LRevOk: Boolean;
  LSnap: TEffectiveActionSnapshot;
begin
  // 1) ProbeAndHoverStep on missing consumer.db creates zero files and dispatches hover only
  LProbeDir := TPath.Combine(TPath.GetTempPath(), 'wp7d-probe-' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(LProbeDir);
  LProbeStore := TGuiProfileStore.Create(
    TPath.Combine(LProbeDir, 'shared.db'),
    TPath.Combine(LProbeDir, 'consumer.db'));
  LProbeStore.AddTrustedKey(Da001TestKeyId, TEST_PUBLIC_PEM);
  try
    LProbeStore.EnsureSchemas;
    LCtrls := '[' + MakeWp7dControl('c-r', 'read', 'uia', 100, 100, 80, 30) + ']';
    Assert.AreEqual(Ord(gvOk), Ord(LProbeStore.InstallPack(
      BuildWp7dPack(MakeWp7dProfileJson('prof.probe', 1, LCtrls), 1), LMsg)), LMsg);
    if TFile.Exists(LProbeStore.ConsumerDbPath) then
      TFile.Delete(LProbeStore.ConsumerDbPath);
    Assert.IsFalse(TFile.Exists(LProbeStore.ConsumerDbPath));
    LDev := TFakeDevice.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LLoc.Point := Point(140, 115);
    LLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LProbeStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEnvNow := MakeEnvAt(800, 600, 100);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      Assert.IsTrue(LEngine.ProbeAndHoverStep(
        MakeActionReq('prb-1', 'prof.probe', 'c-r'), LFrame, LRes, LTrackWarn), LRes.Message);
      Assert.IsFalse(TFile.Exists(LProbeStore.ConsumerDbPath));
      Assert.AreEqual(1, LDev.HoverCount);
      Assert.AreEqual(0, LDev.ClickCount);
    finally
      LEngine.Free;
    end;
  finally
    LProbeStore.Free;
    if TDirectory.Exists(LProbeDir) then
      TDirectory.Delete(LProbeDir, True);
  end;

  // 2) VerifyConfirmedPointTolerance: 1px jitter pass, 3px jitter fail
  LSnap := Default(TEffectiveActionSnapshot);
  LSnap.ConfirmedLocatedRectPx := Rect(100, 100, 180, 140);
  LSnap.ConfirmedClickPointPx := Point(140, 120);
  Assert.IsTrue(VerifyConfirmedPointTolerance(LSnap, Point(141, 120), 4));
  Assert.IsFalse(VerifyConfirmedPointTolerance(LSnap, Point(143, 120), 4));

  // 3) Double-DB re-check: LeaseRev incremented mid-confirm -> gvContextChangedAfterConfirm
  LStore := NewTestStore(LDir);
  LCalDb := TPath.Combine(LDir, 'gui_calibration.db');
  LCal := TGuiCalibrationStore.Create(LCalDb, LStore.ConsumerDbPath);
  LCal.EnsureSchema;
  LCal.GetDbInstanceGuid(LGuid);
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  try
    LCtrls := '[' +
      MakeWp7dControl('c-hc', 'commit', 'uia', 100, 100, 80, 30, 'human_confirm') + ',' +
      MakeWp7dControl('c-del', 'destructive', 'uia', 100, 150, 80, 30, 'human_confirm') +
      ']';
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(
      BuildWp7dPack(MakeWp7dProfileJson('prof.dc', 1, LCtrls), 1), LMsg)), LMsg);
    LLease := Default(TGuiCalibrationLease);
    LLease.DbInstanceGuid := LGuid;
    LLease.LeaseId := 'lease-dc';
    LLease.ConsumerId := 'cons-dc';
    LLease.ProfileKey := 'prof.dc';
    LLease.ProfileGeneration := 1;
    LLease.ControlKey := 'c-hc';
    LLease.ScreenScopeKey := 'mon-edid-1';
    LLease.ScopeKey := MakeCalibrationScopeKey('cons-dc', 'prof.dc', 1, 'c-hc', 'mon-edid-1');
    LLease.AnchorCorner := acTopLeft;
    LLease.BaseClientW := 800;
    LLease.BaseClientH := 600;
    LLease.LeaseMode := clmShift12h;
    LLease.LogonLuidHex := '000000000000abcd';
    LLease.ExpiresAtUtc := IncHour(LNow, 6);
    LLease.State := 'active';
    Assert.IsTrue(LCal.TrySaveLease(LLease, 0, LNow, LErr), LErr);

    // 3a) Direct double-DB VerifySnapshotUnchanged: LeaseRev bump invalidates frozen snapshot
    LSnap := Default(TEffectiveActionSnapshot);
    LSnap.HasCalibrationLease := True;
    LSnap.DbInstanceGuid := LLease.DbInstanceGuid;
    LSnap.LeaseId := LLease.LeaseId;
    LSnap.LeaseRev := LLease.LeaseRev;
    LSnap.LeaseRowSha256 := LLease.RowSha256;
    LSnap.TombstoneMaxRev := -1;
    Assert.IsTrue(LCal.VerifySnapshotUnchanged(LSnap, '000000000000abcd', LNow, LErr), LErr);
    Assert.IsTrue(LCal.TrySaveLease(LLease, 1, LNow, LErr), LErr);
    Assert.IsFalse(LCal.VerifySnapshotUnchanged(LSnap, '000000000000abcd', LNow, LErr));

    // 3b) Engine post-confirm relocate: 3px drift -> gvContextChangedAfterConfirm (0 clicks);
    //     1px jitter -> gvOk (1 click)
    LDev := TFakeDevice.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LLoc.Point := Point(140, 115);
    LLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetCalibrationStore(LCal, 'cons-dc');
      LEngine.SetLogonLuidProvider(function: string begin Result := '000000000000abcd'; end);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEnvNow := MakeEnvAt(800, 600, 100);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle;
          const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
          const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'post verify ok';
          Result := gvOk;
        end);
      // Clean commit control without planted lease
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LEngine.CommitClick(MakeActionReq('hc-planted', 'prof.dc', 'c-hc')).Verdict));
      LCal.WriteRevocationTombstone(LLease.DbInstanceGuid, LLease.LeaseId, LLease.ScopeKey, 2, 'clear-planted', LNow);
      LRevOk := False;
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LLoc.Point := Point(143, 115);
          LRevOk := True;
          Result := True;
        end);
      LRes := LEngine.CommitClick(MakeActionReq('hc-1', 'prof.dc', 'c-hc'));
      Assert.IsTrue(LRevOk, 'confirm callback ran');
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      LLoc.Point := Point(140, 115);
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LLoc.Point := Point(141, 115);
          Result := True;
        end);
      LRes := LEngine.CommitClick(MakeActionReq('hc-2', 'prof.dc', 'c-hc'));
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(1, LDev.ClickCount);
    finally
      LEngine.Free;
    end;

    // 4) ExecuteDestructive wired through IDesktopInputDeviceEx:
    //    user-interrupt -> aborted lock; LEFTUP fail -> uncertain lock
    LSink := TWp7dFakeInputSink.Create;
    LSink.Bounds := Rect(0, 0, 1920, 1080);
    LFocus := TWin32FocusGuard.Create(TWp7dFakeFocusBackend.Create);
    LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
    LRealDev := TWin32DesktopInputDevice.Create(LDriver, False);
    LLoc := TFakeLocator.Create(glkUia);
    LEngine := TGuiActionEngine.Create(LStore, LRealDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkUia, LLoc);
      LLoc.Point := Point(140, 165);
      LLoc.Rect := Rect(100, 150, 180, 180);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle;
          const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
          const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'post verify ok';
          Result := gvOk;
        end);
      LEngine.SetDestructiveConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          Result := True;
        end);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeActionReq('del-ui', 'prof.dc', 'c-del'), LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LDriver.SetCursorProbe(
        function(out ACursorPt: TPoint; out APointRootHwnd: HWND): Boolean
        begin
          ACursorPt := Point(500, 500);
          APointRootHwnd := HWND(1001);
          Result := True;
        end);
      LRes := LEngine.ExecuteDestructive(MakeActionReq('del-ui', 'prof.dc', 'c-del'), LHuman);
      Assert.AreEqual(Ord(gvUserInterrupted), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsNotDispatched), Ord(LRes.DispatchState));
      Assert.AreEqual('aborted', LStore.GetCommitState('del-ui'));

      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeActionReq('del-unc', 'prof.dc', 'c-del'), LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LDriver.SetCursorProbe(
        function(out ACursorPt: TPoint; out APointRootHwnd: HWND): Boolean
        begin
          ACursorPt := Point(140, 165);
          APointRootHwnd := HWND(1001);
          Result := True;
        end);
      LSink.FailOnMouseUp := True;
      LRes := LEngine.ExecuteDestructive(MakeActionReq('del-unc', 'prof.dc', 'c-del'), LHuman);
      Assert.AreEqual(Ord(gvCommitUncertain), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LRes.DispatchState));
      Assert.AreEqual('uncertain', LStore.GetCommitState('del-unc'));
    finally
      LEngine.Free;
      LDriver.Free;
      LFocus.Free;
    end;
  finally
    LCal.Free;
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

function PercentileMs(const ASamples: TArray<Double>; APct: Double): Double;
var
  LCopy: TArray<Double>;
  LIdx: Integer;
begin
  if Length(ASamples) = 0 then
    Result := 0.0
  else
  begin
    LCopy := Copy(ASamples);
    TArray.Sort<Double>(LCopy);
    LIdx := Round((Length(LCopy) - 1) * APct);
    if LIdx < 0 then LIdx := 0;
    if LIdx > High(LCopy) then LIdx := High(LCopy);
    Result := LCopy[LIdx];
  end;
end;

function GetShellWindow: HWND; stdcall; external user32 name 'GetShellWindow';

procedure WriteWp7dRawStdOut(const AText: string);
var LH: THandle; LBytes: TBytes; LWritten: DWORD;
begin
  LH := GetStdHandle(STD_OUTPUT_HANDLE);
  if (LH <> 0) and (LH <> INVALID_HANDLE_VALUE) then
  begin
    LBytes := TEncoding.UTF8.GetBytes(sLineBreak + AText + sLineBreak);
    if Length(LBytes) > 0 then Winapi.Windows.WriteFile(LH, LBytes[0], DWORD(Length(LBytes)), LWritten, nil);
  end;
end;

procedure TTestDesktopWp7d.Test_Wp7d_LatencyBenchmark_P50P95P99;
const CN = 20;
var
  LDir, LCalDb, LSharedDb, LMsg, LGuid, LErr, LScopeKey: string;
  LStore, LColdStore: TGuiProfileStore;
  LCal, LColdCal: TGuiCalibrationStore;
  LLease: TGuiCalibrationLease;
  LBundle: TGuiProfileBundle;
  LSamplesCold, LSamplesHotStore, LSamplesHotConn, LSamplesVerify, LSamplesFind, LSamplesOcc, LSamplesCal, LSamplesLoc: TArray<Double>;
  LHotShared, LHotCal: TFDConnection; LHotSharedLink, LHotCalLink: TFDPhysSQLiteDriverLink; LHotQ1, LHotQ2: TFDQuery;
  LSW: TStopwatch; I, LOccValid: Integer;
  LSpec: TWindowSearchSpec; LCands: TArray<TWindowTripleIdentity>;
  LScan: TWindowOcclusionScanResult; LTombMax: Int64; LNow: TDateTime;
  LDev: TFakeDevice; LLoc: TFakeLocator; LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint; LFrame: TIcsPreviewEnvFrame; LRes: TGuiActionResult; LWnd: HWND;
  procedure ReportSeg(const AName: string; const ASamp: TArray<Double>);
  var LP50, LP95, LP99: Double;
  begin
    LP50 := PercentileMs(ASamp, 0.50); LP95 := PercentileMs(ASamp, 0.95); LP99 := PercentileMs(ASamp, 0.99);
    WriteWp7dRawStdOut(Format('[WP7D-BENCH] %s ms N=%d P50=%.2f P95=%.2f P99=%.2f', [AName, Length(ASamp), LP50, LP95, LP99]));
    Assert.IsTrue((Length(ASamp) = 0) or ((LP50 >= 0) and (LP50 <= LP95) and (LP95 <= LP99)), AName + ' percentiles monotonic');
  end;
begin
  LStore := NewTestStore(LDir);
  LSharedDb := TPath.Combine(LDir, 'shared.db');
  LCalDb := TPath.Combine(LDir, 'gui_calibration.db');
  LCal := TGuiCalibrationStore.Create(LCalDb, LStore.ConsumerDbPath);
  LCal.EnsureSchema; LCal.GetDbInstanceGuid(LGuid);
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  try
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(
      BuildWp7dPack(MakeWp7dProfileJson('prof.bench', 1, '[' + MakeWp7dControl('c1', 'read', 'uia', 100, 100, 80, 30) + ']'), 1), LMsg)), LMsg);
    LScopeKey := MakeCalibrationScopeKey('bench', 'prof.bench', 1, 'c1', 'mon-edid-1');
    LLease := Default(TGuiCalibrationLease);
    LLease.DbInstanceGuid := LGuid; LLease.LeaseId := 'lease-b'; LLease.ConsumerId := 'bench';
    LLease.ProfileKey := 'prof.bench'; LLease.ProfileGeneration := 1; LLease.ControlKey := 'c1';
    LLease.ScreenScopeKey := 'mon-edid-1'; LLease.ScopeKey := LScopeKey; LLease.AnchorCorner := acTopLeft;
    LLease.BaseClientW := 800; LLease.BaseClientH := 600; LLease.LeaseMode := clmShift12h;
    LLease.LogonLuidHex := '000000000000abcd'; LLease.ExpiresAtUtc := IncHour(LNow, 6); LLease.State := 'active';
    Assert.IsTrue(LCal.TrySaveLease(LLease, 0, LNow, LErr), LErr);
    Assert.AreEqual(Int64(1), LLease.LeaseRev);

    SetLength(LSamplesCold, CN); SetLength(LSamplesHotStore, CN); SetLength(LSamplesHotConn, CN); SetLength(LSamplesVerify, CN);
    SetLength(LSamplesFind, CN); SetLength(LSamplesCal, CN); SetLength(LSamplesLoc, CN);
    LHotShared := TFDConnection.Create(nil); LHotSharedLink := TFDPhysSQLiteDriverLink.Create(LHotShared); LHotSharedLink.DriverID := 'SQLite';
    LHotShared.DriverName := 'SQLite'; LHotShared.Params.Database := LSharedDb;
    LHotShared.Params.Add('OpenMode=ReadOnly'); LHotShared.Params.Add('LockingMode=Normal'); LHotShared.Connected := True;
    LHotShared.ExecSQL('PRAGMA query_only=ON');
    LHotCal := TFDConnection.Create(nil); LHotCalLink := TFDPhysSQLiteDriverLink.Create(LHotCal); LHotCalLink.DriverID := 'SQLite';
    LHotCal.DriverName := 'SQLite'; LHotCal.Params.Database := LCalDb;
    LHotCal.Params.Add('OpenMode=ReadOnly'); LHotCal.Params.Add('LockingMode=Normal'); LHotCal.Connected := True;
    LHotCal.ExecSQL('PRAGMA query_only=ON');
    LHotQ1 := TFDQuery.Create(nil); LHotQ1.Connection := LHotShared;
    LHotQ2 := TFDQuery.Create(nil); LHotQ2.Connection := LHotCal;
    LSpec := Default(TWindowSearchSpec); LSpec.WindowClass := 'Wp7dNonExistentBenchWnd'; LSpec.ClassMatchMode := wcmmExact;
    LWnd := GetConsoleWindow; if LWnd = 0 then LWnd := GetShellWindow; LOccValid := 0;
    try
    for I := 0 to CN - 1 do
    begin
      LSW := TStopwatch.StartNew;
      LColdStore := TGuiProfileStore.Create(LSharedDb, LStore.ConsumerDbPath);
      LColdCal := TGuiCalibrationStore.Create(LCalDb, LStore.ConsumerDbPath);
      try
        LColdStore.AddTrustedKey(Da001TestKeyId, TEST_PUBLIC_PEM);
        Assert.AreEqual(Ord(gvOk), Ord(LColdStore.VerifyProfileReadOnly('prof.bench', LNow, LBundle, LMsg)), LMsg);
        FreeAndNil(LBundle.Templates);
        Assert.AreEqual(Ord(clsActive), Ord(LColdCal.TryLoadActiveLease(LScopeKey, '000000000000abcd', LNow, LLease, LTombMax, LErr)), LErr);
        Assert.AreEqual(Int64(1), LLease.LeaseRev);
      finally LColdCal.Free; LColdStore.Free; end;
      LSW.Stop; LSamplesCold[I] := LSW.Elapsed.TotalMilliseconds;

      LSW := TStopwatch.StartNew;
      Assert.AreEqual(Ord(gvOk), Ord(LStore.VerifyProfileReadOnly('prof.bench', LNow, LBundle, LMsg)), LMsg);
      FreeAndNil(LBundle.Templates);
      Assert.AreEqual(Ord(clsActive), Ord(LCal.TryLoadActiveLease(LScopeKey, '000000000000abcd', LNow, LLease, LTombMax, LErr)), LErr);
      LSW.Stop; LSamplesHotStore[I] := LSW.Elapsed.TotalMilliseconds;

      LSW := TStopwatch.StartNew;
      LHotQ1.SQL.Text := 'SELECT profile_key, generation, length(profile_bytes) FROM gui_profiles_cache WHERE profile_key=''prof.bench'' ORDER BY generation DESC LIMIT 1';
      LHotQ1.Open; Assert.IsFalse(LHotQ1.Eof); Assert.AreEqual('prof.bench', LHotQ1.Fields[0].AsString);
      Assert.AreEqual(Int64(1), LHotQ1.Fields[1].AsLargeInt); Assert.IsTrue(LHotQ1.Fields[2].AsInteger > 0); LHotQ1.Close;
      LHotQ2.SQL.Text := 'SELECT lease_rev, row_sha256 FROM gui_calibration_leases WHERE scope_key=:sk';
      LHotQ2.ParamByName('sk').AsString := LScopeKey; LHotQ2.Open; Assert.IsFalse(LHotQ2.Eof);
      Assert.AreEqual(Int64(1), LHotQ2.Fields[0].AsLargeInt); Assert.IsTrue(LHotQ2.Fields[1].AsString <> ''); LHotQ2.Close;
      LSW.Stop; LSamplesHotConn[I] := LSW.Elapsed.TotalMilliseconds;

      LSW := TStopwatch.StartNew;
      Assert.AreEqual(Ord(gvOk), Ord(LStore.VerifyProfileReadOnly('prof.bench', LNow, LBundle, LMsg)), LMsg);
      LSW.Stop; FreeAndNil(LBundle.Templates); LSamplesVerify[I] := LSW.Elapsed.TotalMilliseconds;

      LSW := TStopwatch.StartNew;
      Assert.AreEqual(Ord(wbvNotFound), Ord(FindWindowCandidates(LSpec, LCands)));
      LSW.Stop; Assert.AreEqual(0, Integer(Length(LCands))); LSamplesFind[I] := LSW.Elapsed.TotalMilliseconds;

      if LWnd <> 0 then
      begin
        LSW := TStopwatch.StartNew;
        var LOccOk := ScanOcclusionAboveTarget(LWnd, nil, LScan);
        LSW.Stop;
        Assert.IsTrue(LScan.Outcome <> osoEnumError, 'occlusion scan enum error');
        if LOccOk and (LScan.Outcome in [osoClearAboveTarget, osoOccluded]) then
        begin SetLength(LSamplesOcc, LOccValid + 1); LSamplesOcc[LOccValid] := LSW.Elapsed.TotalMilliseconds; Inc(LOccValid); end;
      end;

      LSW := TStopwatch.StartNew;
      Assert.AreEqual(Ord(clsActive), Ord(LCal.TryLoadActiveLease(LScopeKey, '000000000000abcd', LNow, LLease, LTombMax, LErr)), LErr);
      LSW.Stop; Assert.AreEqual(Int64(1), LLease.LeaseRev); LSamplesCal[I] := LSW.Elapsed.TotalMilliseconds;
    end;
    finally LHotQ2.Free; LHotQ1.Free; LHotCal.Free; LHotShared.Free; end;

    LDev := TFakeDevice.Create; LLoc := TFakeLocator.Create(glkUia);
    LLoc.Point := Point(140, 115); LLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False); LEngine.SetCalibrationStore(LCal, 'bench');
      LEngine.SetLogonLuidProvider(function: string begin Result := '000000000000abcd'; end);
      LEngine.RegisterLocator(glkUia, LLoc); LEnvNow := MakeEnvAt(800, 600, 100);
      LEngine.SetEnvProvider(function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin AEnv := LEnvNow; AMsg := ''; Result := gvOk; end);
      for I := 0 to CN - 1 do
      begin
        LSW := TStopwatch.StartNew;
        Assert.IsTrue(LEngine.BuildPreviewFrame(MakeActionReq('b-' + IntToStr(I), 'prof.bench', 'c1'), LFrame, LRes), LRes.Message);
        LSW.Stop; Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message); LSamplesLoc[I] := LSW.Elapsed.TotalMilliseconds;
      end;
    finally LEngine.Free; end;

    ReportSeg('cold_start', LSamplesCold); ReportSeg('hot_store', LSamplesHotStore); ReportSeg('hot_conn', LSamplesHotConn);
    ReportSeg('verify_ro', LSamplesVerify); ReportSeg('find_win', LSamplesFind); ReportSeg('occlusion_valid', LSamplesOcc);
    WriteWp7dRawStdOut(Format('[WP7D-BENCH] occlusion_valid_n=%d', [LOccValid]));
    ReportSeg('cal_load', LSamplesCal); ReportSeg('locate_step', LSamplesLoc);
  finally
    LCal.Free; LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7d.Test_Wp7d_R4_KeyPrepFocusV2ConfirmAndDispatchExceptions;
var
  LSink: TWp7dFakeInputSink;
  LFocusBack: TWp7dFakeFocusBackend;
  LFocus: TWin32FocusGuard;
  LIme: TWp7dCallbackImeGuard;
  LClip: TWp7dCallbackClipboardGuard;
  LDriver: TWin32InputDriver;
  LDir, LMsg, LCtrls, LCdpCtrl: string;
  LStore: TGuiProfileStore;
  LLoc, LCdpLoc: TFakeLocator;
  LDev: TFakeDevice;
  LThrowDev: TWp7dThrowingDevice;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LRes: TGuiActionResult;
  LFrame: TIcsPreviewEnvFrame;
  LHuman: TEhaiInteractionAction;
  LLease1, LLease2: IBoundWindowLease;
  LHashBefore: string;
  LReqTxt: TGuiActionRequest;
begin
  // R4-01 + R5-05: Hold explicit interface strong references across the whole test block
  var LSinkIntf: IWin32InputSink := TWp7dFakeInputSink.Create;
  LSink := LSinkIntf as TWp7dFakeInputSink;
  LSink.Bounds := Rect(0, 0, 1920, 1080);
  var LFocusBackIntf: IWin32FocusBackend := TWp7dFakeFocusBackend.Create;
  LFocusBack := LFocusBackIntf as TWp7dFakeFocusBackend;
  LFocus := TWin32FocusGuard.Create(LFocusBackIntf);
  var LImeIntf: IWin32ImeGuard := TWp7dCallbackImeGuard.Create;
  LIme := LImeIntf as TWp7dCallbackImeGuard;
  var LClipIntf: IClipboardGuard := TWp7dCallbackClipboardGuard.Create;
  LClip := LClipIntf as TWp7dCallbackClipboardGuard;
  LDriver := TWin32InputDriver.Create(LSinkIntf, LFocus, LImeIntf,
    function: IClipboardGuard
    begin
      LFocusBack.DropForeground := True;
      Result := LClipIntf;
    end);
  try
    LDriver.BindTargetWindow(HWND(111));
    LDriver.SetKeyFocusProbe(
      function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
      begin
        AFocusHwnd := ATargetHwnd;
        Result := True;
      end);

    LFocusBack.DropForeground := False;
    LIme.RestoreCalls := 0;
    LIme.OnSuspend := procedure begin LFocusBack.DropForeground := True; end;
    Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('abc')));
    Assert.AreEqual(0, LSink.DispatchCalls, 'Unicode dispatch must stop when foreground drops during IME suspend');
    Assert.AreEqual(1, LIme.RestoreCalls);

    LFocusBack.DropForeground := False;
    LIme.RestoreCalls := 0;
    LIme.OnSuspend := procedure begin LDriver.BindTargetWindow(HWND(222)); end;
    Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('def')));
    Assert.AreEqual(0, LSink.DispatchCalls, 'Unicode dispatch must stop when target rebinds during IME suspend');
    Assert.AreEqual(1, LIme.RestoreCalls);

    LDriver.BindTargetWindow(HWND(111));
    LFocusBack.DropForeground := False;
    LIme.RestoreCalls := 0;
    LIme.OnSuspend := procedure begin LFocusBack.DropForeground := True; end;
    Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendShortcut(TArray<Word>.Create(VK_CONTROL), Ord('A'))));
    Assert.AreEqual(0, LSink.DispatchCalls, 'Shortcut dispatch must stop when foreground drops during IME suspend');
    Assert.AreEqual(1, LIme.RestoreCalls);

    LIme.OnSuspend := nil;
    LFocusBack.DropForeground := False;
    LClip.SetCalls := 0;
    LClip.RestoreCalls := 0;
    LClip.OnSetContent := nil;
    Assert.AreEqual(Ord(wioAborted), Ord(LDriver.PasteWithGuard('ghi', nil, 0)));
    Assert.AreEqual(0, LClip.SetCalls, 'Paste must not write clipboard when focus drops in factory');
    Assert.AreEqual(0, LClip.RestoreCalls, 'Paste must not restore clipboard when SetContent never ran');
    Assert.AreEqual(0, LSink.DispatchCalls);

    LFocusBack.DropForeground := False;
    LClip.SetCalls := 0;
    LClip.RestoreCalls := 0;
    LClip.OnSetContent := procedure begin LFocusBack.DropForeground := True; end;
    Assert.AreEqual(Ord(wioAborted), Ord(LDriver.PasteWithGuard('jkl', LClipIntf, 0)));
    Assert.AreEqual(1, LClip.SetCalls);
    Assert.AreEqual(1, LClip.RestoreCalls, 'Paste must restore clipboard when focus drops in SetContent');
    Assert.AreEqual(0, LSink.DispatchCalls);
  finally
    LDriver.Free;
    LFocus.Free;
  end;

  // R4-02 & R4-03: V2 post-confirm context/lease checks and dispatch exception lock cleanup
  LStore := NewTestStore(LDir);
  try
    LCdpCtrl := MakeWp7dControl('c-cdp', 'commit', 'web_dom', 100, 100, 80, 30, 'human_confirm');
    LCdpCtrl := Copy(LCdpCtrl, 1, Length(LCdpCtrl) - 1) + ',"action_mode":"cdp_dom_dispatch"}';
    LCtrls := '[' +
      MakeWp7dControl('c-hc', 'commit', 'uia', 100, 100, 80, 30, 'human_confirm') + ',' +
      MakeWp7dControl('c-del', 'destructive', 'uia', 100, 150, 80, 30, 'human_confirm') + ',' +
      LCdpCtrl + ']';
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(
      BuildWp7dPack(MakeWp7dProfileJson('prof.r4', 1, LCtrls), 1), LMsg)), LMsg);

    // R4-02a/b/c: ScreenScopeKey, FrameRootHwnd, MonitorDpiPct, and lease swap
    LDev := TFakeDevice.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LLoc.Point := Point(140, 115);
    LLoc.Rect := Rect(100, 100, 180, 130);
    LLease1 := TWp7dFakeBoundLease.Create('guid-1', 1);
    LLease2 := TWp7dFakeBoundLease.Create('guid-2', 2);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetBoundWindowLease(LLease1);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
          const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'ok'; Result := gvOk;
        end);

      // (a) ScreenScopeKey mutated (legacy ComputeHash unchanged)
      LEnvNow := MakeEnvAt(800, 600, 100, 'mon-edid-1');
      LHashBefore := LEnvNow.ComputeHash;
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LEnvNow.ScreenScopeKey := 'mon-edid-2';
          Result := True;
        end);
      LRes := LEngine.CommitClick(MakeActionReq('r4-02-scope', 'prof.r4', 'c-hc'));
      Assert.AreEqual(LHashBefore, LEnvNow.ComputeHash, 'ScreenScopeKey is outside legacy hash');
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);
      Assert.AreEqual('', LStore.GetCommitState('r4-02-scope'));

      // (b) FrameRootHwnd mutated
      LEnvNow := MakeEnvAt(800, 600, 100, 'mon-edid-1');
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LEnvNow.FrameRootHwnd := HWND(2002);
          LEnvNow.ForegroundHwnd := HWND(2002);
          Result := True;
        end);
      LRes := LEngine.CommitClick(MakeActionReq('r4-02-root', 'prof.r4', 'c-hc'));
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);
      Assert.AreEqual('', LStore.GetCommitState('r4-02-root'));

      // (b2) MonitorDpiPct mutated
      LEnvNow := MakeEnvAt(800, 600, 100, 'mon-edid-1');
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LEnvNow.MonitorDpiPct := 125;
          Result := True;
        end);
      LRes := LEngine.CommitClick(MakeActionReq('r4-02-dpi', 'prof.r4', 'c-hc'));
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);
      Assert.AreEqual('', LStore.GetCommitState('r4-02-dpi'));

      // (c1) Bound lease swapped during CommitClick confirm
      LEnvNow := MakeEnvAt(800, 600, 100, 'mon-edid-1');
      LEngine.SetBoundWindowLease(LLease1);
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LEngine.SetBoundWindowLease(LLease2);
          Result := True;
        end);
      LRes := LEngine.CommitClick(MakeActionReq('r4-02-lease-c', 'prof.r4', 'c-hc'));
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);
      Assert.AreEqual('', LStore.GetCommitState('r4-02-lease-c'));

      // (c2) Bound lease swapped during ExecuteDestructive confirm
      LEngine.SetBoundWindowLease(LLease1);
      LLoc.Point := Point(140, 165);
      LLoc.Rect := Rect(100, 150, 180, 180);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeActionReq('r4-02-lease-d', 'prof.r4', 'c-del'), LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LEngine.SetDestructiveConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LEngine.SetBoundWindowLease(LLease2);
          Result := True;
        end);
      LRes := LEngine.ExecuteDestructive(MakeActionReq('r4-02-lease-d', 'prof.r4', 'c-del'), LHuman);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);
      Assert.AreEqual('', LStore.GetCommitState('r4-02-lease-d'));
    finally
      LEngine.Free;
    end;

    // R4-03 + R4-02d + R5-02/03: Throwing click/text/CDP/destructive, re-entrant rebind, and verify exception
    LThrowDev := TWp7dThrowingDevice.Create;
    var LCdpExec := TWp7dThrowingWebDomExecutor.Create;
    LCdpExec.RaiseOnDispatch := True;
    var LThrowLeaseObj := TWp7dFakeBoundLease.Create('guid-r5', 10);
    var LThrowLease: IBoundWindowLease := LThrowLeaseObj;
    LLoc := TFakeLocator.Create(glkUia);
    LCdpLoc := TFakeLocator.Create(glkWebDom);
    LCdpLoc.Point := Point(140, 115);
    LCdpLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LStore, LThrowDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetBoundWindowLease(LLease1);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEngine.RegisterLocator(glkWebDom, LCdpLoc);
      LEngine.SetWebDomExecutor(LCdpExec);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
          const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'ok'; Result := gvOk;
        end);
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          Result := True;
        end);
      LEngine.SetDestructiveConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          Result := True;
        end);
      LEnvNow := MakeEnvAt(800, 600, 100, 'mon-edid-1');
      LLoc.Point := Point(140, 115);
      LLoc.Rect := Rect(100, 100, 180, 130);

      // (a) Click raises -> uncertain
      LThrowDev.RaiseOnClick := True;
      LThrowDev.RaiseOnText := False;
      LRes := LEngine.CommitClick(MakeActionReq('r4-03-click', 'prof.r4', 'c-hc'));
      Assert.AreEqual(Ord(gvCommitUncertain), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LRes.DispatchState));
      Assert.AreEqual('uncertain', LStore.GetCommitState('r4-03-click'));

      // (b) Legacy CDP ExecuteDispatch raises -> uncertain
      LThrowDev.RaiseOnClick := False;
      LRes := LEngine.CommitClick(MakeActionReq('r4-03-cdp', 'prof.r4', 'c-cdp'));
      Assert.AreEqual(Ord(gvCommitUncertain), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LRes.DispatchState));
      Assert.AreEqual('uncertain', LStore.GetCommitState('r4-03-cdp'));

      // (c) Click succeeds then SendUnicodeText raises -> uncertain + ClickDispatched=True
      LThrowDev.RaiseOnClick := False;
      LThrowDev.RaiseOnText := True;
      LReqTxt := MakeActionReq('r4-03-txt', 'prof.r4', 'c-hc');
      LReqTxt.Text := 'boom';
      LRes := LEngine.CommitClick(LReqTxt);
      Assert.AreEqual(Ord(gvCommitUncertain), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LRes.DispatchState));
      Assert.IsTrue(LRes.ClickDispatched);
      Assert.AreEqual('uncertain', LStore.GetCommitState('r4-03-txt'));

      // (d) Destructive click raises -> uncertain
      LThrowDev.RaiseOnClick := True;
      LThrowDev.RaiseOnText := False;
      LLoc.Point := Point(140, 165);
      LLoc.Rect := Rect(100, 150, 180, 180);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeActionReq('r4-03-del', 'prof.r4', 'c-del'), LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LRes := LEngine.ExecuteDestructive(MakeActionReq('r4-03-del', 'prof.r4', 'c-del'), LHuman);
      Assert.AreEqual(Ord(gvCommitUncertain), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LRes.DispatchState));
      Assert.AreEqual('uncertain', LStore.GetCommitState('r4-03-del'));

      // (R4-02d) Lease replaced during hover abort check aborts click with 0 clicks
      LThrowDev.RaiseOnClick := False;
      LThrowDev.ClickCalls := 0;
      LLoc.Point := Point(140, 115);
      LLoc.Rect := Rect(100, 100, 180, 130);
      LThrowDev.OnBeforeAbortCheck :=
        procedure
        begin
          LEngine.SetBoundWindowLease(LLease2);
        end;
      LRes := LEngine.CommitClick(MakeActionReq('r4-02-hover', 'prof.r4', 'c-hc'));
      LThrowDev.OnBeforeAbortCheck := nil;
      Assert.AreEqual(Ord(gvWindowOccluded), Ord(LRes.Verdict));
      Assert.AreEqual(0, LThrowDev.ClickCalls);
      Assert.AreEqual('aborted', LStore.GetCommitState('r4-02-hover'));

      // (R5-02a) Re-entrant lease swap inside BindTargetWindow before CDP dispatch -> 0 CDP calls, aborted
      LEngine.SetBoundWindowLease(LLease1);
      LCdpExec.RaiseOnDispatch := False;
      LCdpExec.DispatchCalls := 0;
      LThrowDev.BindCalls := 0;
      LThrowDev.OnBindTarget := procedure(ACall: Integer; AHwnd: HWND) begin LEngine.SetBoundWindowLease(LLease2); end;
      LRes := LEngine.CommitClick(MakeActionReq('r5-02-cdp-bind', 'prof.r4', 'c-cdp'));
      LThrowDev.OnBindTarget := nil;
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LCdpExec.DispatchCalls, 'CDP must not dispatch after re-entrant bind swap');
      Assert.AreEqual('aborted', LStore.GetCommitState('r5-02-cdp-bind'));

      // (R5-02b) Re-entrant lease swap inside FOcclusionProvider returning nil (inside LAbortCheck) -> 0 clicks, aborted
      LEngine.SetBoundWindowLease(LLease1);
      LThrowDev.ClickCalls := 0;
      var LOccCalls: Integer := 0;
      LEngine.SetOcclusionProvider(
        function(const ABundle: TGuiProfileBundle; const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
        begin
          Inc(LOccCalls);
          if LOccCalls = 2 then
            LEngine.SetBoundWindowLease(LLease2);
          Result := nil;
        end);
      LRes := LEngine.CommitClick(MakeActionReq('r5-02-occ-swap', 'prof.r4', 'c-hc'));
      LEngine.SetOcclusionProvider(nil);
      Assert.AreEqual(Ord(gvWindowOccluded), Ord(LRes.Verdict));
      Assert.AreEqual(0, LThrowDev.ClickCalls, 'click must abort when FOcclusionProvider swaps lease');
      Assert.AreEqual('aborted', LStore.GetCommitState('r5-02-occ-swap'));

      // (R5-02c) Re-entrant lease swap inside post-click text BindTargetWindow -> 0 text calls, ClickDispatched=True, uncertain
      LEngine.SetBoundWindowLease(LLease1);
      LThrowDev.RaiseOnClick := False;
      LThrowDev.RaiseOnText := False;
      LThrowDev.BindCalls := 0;
      LThrowDev.TextCalls := 0;
      LThrowDev.OnBindTarget :=
        procedure(ACall: Integer; AHwnd: HWND)
        begin
          if ACall = 2 then
            LEngine.SetBoundWindowLease(LLease2);
        end;
      LReqTxt := MakeActionReq('r5-02-txt-bind', 'prof.r4', 'c-hc');
      LReqTxt.Text := 'no-send';
      LRes := LEngine.CommitClick(LReqTxt);
      LThrowDev.OnBindTarget := nil;
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LThrowDev.TextCalls, 'text must not send after re-entrant bind swap');
      Assert.IsTrue(LRes.ClickDispatched);
      Assert.AreEqual('uncertain', LStore.GetCommitState('r5-02-txt-bind'));

      // (R5-03) Exception inside post-click lease Verify -> ClickDispatched=True, gvCommitUncertain, uncertain lock (not in_flight)
      LThrowLeaseObj.RaiseNextVerify := False;
      LEngine.SetBoundWindowLease(LThrowLease);
      LThrowDev.TextCalls := 0;
      LThrowDev.OnAfterClick := procedure begin LThrowLeaseObj.RaiseNextVerify := True; end;
      LReqTxt := MakeActionReq('r5-03-verify', 'prof.r4', 'c-hc');
      LReqTxt.Text := 'no-send';
      LRes := LEngine.CommitClick(LReqTxt);
      LThrowDev.OnAfterClick := nil;
      LThrowLeaseObj.RaiseNextVerify := False;
      Assert.AreEqual(Ord(gvCommitUncertain), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LRes.DispatchState));
      Assert.IsTrue(LRes.ClickDispatched);
      Assert.AreEqual(0, LThrowDev.TextCalls);
      Assert.AreEqual('uncertain', LStore.GetCommitState('r5-03-verify'));
    finally
      LEngine.Free;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7d.Test_Wp7d_R6_GrantRebindCursorOrderAndVerifyReentry;
var
  LDir, LMsg, LCtrls, LScopeSlot: string;
  LStore: TGuiProfileStore;
  LDev: TFakeDevice;
  LLoc: TFakeLocator;
  LThrowDev: TWp7dThrowingDevice;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LFrame: TIcsPreviewEnvFrame;
  LRes: TGuiActionResult;
  LReq, LReqTxt: TGuiActionRequest;
  LHuman: TEhaiInteractionAction;
  LNow: TDateTime;
  LLease1, LLease2, LVerifyLease: IBoundWindowLease;
  LVerifyLeaseObj: TWp7dFakeBoundLease;
  LSink: TWp7dFakeInputSink;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LRealDev: TWin32DesktopInputDevice;
  LState: TGuiDispatchState;
  LVerdict: TGuiGateVerdict;
  LCurPt: TPoint;
  LVerifyCalls, LOccCalls: Integer;
  LSwapNextVerify: Boolean;
begin
  LStore := NewTestStore(LDir);
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  try
    LCtrls := '[' +
      MakeWp7dControl('c-token', 'commit', 'uia', 100, 100, 80, 30, 'scoped_token') + ',' +
      MakeWp7dControl('c-hc', 'commit', 'uia', 100, 100, 80, 30, 'human_confirm') + ',' +
      MakeWp7dControl('c-del', 'destructive', 'uia', 100, 150, 80, 30, 'human_confirm') + ']';
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildWp7dPack(MakeWp7dProfileJson('prof.r6', 1, LCtrls), 1), LMsg)), LMsg);
    LLease1 := TWp7dFakeBoundLease.Create('guid-r6-1', 1, HWND(200));
    LLease2 := TWp7dFakeBoundLease.Create('guid-r6-2', 2, HWND(200));
    LEnvNow := MakeEnvAt(800, 600, 100, 'mon-edid-1');
    LEnvNow.WindowHandle := HWND(200); LEnvNow.FrameRootHwnd := HWND(200); LEnvNow.ForegroundHwnd := HWND(200);

    // R6-01: Rebind (including ABA) invalidates prior CommitGrant and destructive preview binding
    LDev := TFakeDevice.Create; LLoc := TFakeLocator.Create(glkUia);
    LLoc.Point := Point(140, 115); LLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False); LEngine.SetBoundWindowLease(LLease1); LEngine.RegisterLocator(glkUia, LLoc);
      LEngine.SetEnvProvider(function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin AEnv := LEnvNow; AMsg := ''; Result := gvOk; end);
      LEngine.SetPostVerifyHook(function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
        const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin AMessage := 'ok'; Result := gvOk; end);
      LEngine.SetDestructiveConfirmCallback(function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin Result := True; end);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeActionReq('r6-01-g', 'prof.r6', 'c-token'), LFrame, LRes), LRes.Message);
      LScopeSlot := Copy(LFrame.ContextBinding.InputRevision, Length('gui_scope_v2:') + 1, 200);
      LReq := MakeActionReq('r6-01-g', 'prof.r6', 'c-token');
      LReq.HasGrant := True; LReq.Grant.ActionId := 'r6-01-g'; LReq.Grant.ProfileKey := 'prof.r6';
      LReq.Grant.Generation := 1; LReq.Grant.ControlKey := 'c-token'; LReq.Grant.Nonce := 'n-r6-1';
      LReq.Grant.ExpiresAtUtc := IncHour(LNow, 1); LReq.Grant.GrantSchemaVer := 2; LReq.Grant.ScopeHash := LScopeSlot;
      LEngine.SetBoundWindowLease(LLease2);
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvCommitGrantInvalid), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount); Assert.AreEqual('', LStore.GetCommitState('r6-01-g'));

      LEngine.SetBoundWindowLease(LLease1);
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvCommitGrantInvalid), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount); Assert.AreEqual('', LStore.GetCommitState('r6-01-g'));

      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeActionReq('r6-01-g', 'prof.r6', 'c-token'), LFrame, LRes), LRes.Message);
      LReq.Grant.ScopeHash := Copy(LFrame.ContextBinding.InputRevision, Length('gui_scope_v2:') + 1, 200);
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message); Assert.AreEqual(1, LDev.ClickCount);

      LLoc.Point := Point(140, 165); LLoc.Rect := Rect(100, 150, 180, 180);
      LEngine.SetBoundWindowLease(LLease1);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeActionReq('r6-01-del', 'prof.r6', 'c-del'), LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman).WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LEngine.SetBoundWindowLease(LLease2);
      LRes := LEngine.ExecuteDestructive(MakeActionReq('r6-01-del', 'prof.r6', 'c-del'), LHuman);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict)); Assert.AreEqual(1, LDev.ClickCount);
    finally LEngine.Free; end;

    // R6-02 / R7-08 / R7-09: Cursor probe runs ONLY after final AAbortCheck; move cursor only on final callback
    LSink := TWp7dFakeInputSink.Create; LSink.Bounds := Rect(0, 0, 1920, 1080);
    LFocus := TWin32FocusGuard.Create(TWp7dFakeFocusBackend.Create);
    LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
    LRealDev := TWin32DesktopInputDevice.Create(LDriver, False);
    try
      var LAbortCalls: Integer := 0;
      var LTrace: string := '';
      LCurPt := Point(75, 65);
      LDriver.SetCursorProbe(function(out ACursorPt: TPoint; out APointRootHwnd: HWND): Boolean
        begin LTrace := LTrace + 'P;'; ACursorPt := LCurPt; APointRootHwnd := HWND(200); Result := True; end);
      LVerdict := LRealDev.MoveAndLeftClickEx(Point(75, 65), 0,
        function: Boolean
        begin Inc(LAbortCalls); LTrace := LTrace + 'A' + IntToStr(LAbortCalls) + ';'; if LAbortCalls = 3 then LCurPt := Point(300, 300); Result := False; end,
        HWND(200), Rect(10, 10, 210, 210), Rect(50, 50, 100, 80), LState);
      Assert.AreEqual('A1;A2;A3;P;', LTrace);
      Assert.AreEqual(Ord(gvUserInterrupted), Ord(LVerdict));
      Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState)); Assert.AreEqual(0, LSink.MouseDownCalls);

      // R7-09: before-move abort -> gvWindowOccluded; hover & final pre-LEFTDOWN abort -> gvUserInterrupted
      LCurPt := Point(75, 65); LAbortCalls := 0;
      LVerdict := LRealDev.MoveAndLeftClickEx(Point(75, 65), 0,
        function: Boolean begin Inc(LAbortCalls); Result := LAbortCalls = 1; end,
        HWND(200), Rect(10, 10, 210, 210), Rect(50, 50, 100, 80), LState);
      Assert.AreEqual(Ord(gvWindowOccluded), Ord(LVerdict)); Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState)); Assert.AreEqual(0, LSink.MouseDownCalls);
      LAbortCalls := 0;
      LVerdict := LRealDev.MoveAndLeftClickEx(Point(75, 65), 0,
        function: Boolean begin Inc(LAbortCalls); Result := LAbortCalls = 2; end,
        HWND(200), Rect(10, 10, 210, 210), Rect(50, 50, 100, 80), LState);
      Assert.AreEqual(Ord(gvUserInterrupted), Ord(LVerdict)); Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState)); Assert.AreEqual(0, LSink.MouseDownCalls);
      LAbortCalls := 0;
      LVerdict := LRealDev.MoveAndLeftClickEx(Point(75, 65), 0,
        function: Boolean begin Inc(LAbortCalls); Result := LAbortCalls = 3; end,
        HWND(200), Rect(10, 10, 210, 210), Rect(50, 50, 100, 80), LState);
      Assert.AreEqual(Ord(gvUserInterrupted), Ord(LVerdict)); Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState)); Assert.AreEqual(0, LSink.MouseDownCalls);

      LLoc := TFakeLocator.Create(glkUia); LLoc.Point := Point(140, 115); LLoc.Rect := Rect(100, 100, 180, 130);
      LCurPt := Point(140, 115); LOccCalls := 0; LTrace := '';
      LEngine := TGuiActionEngine.Create(LStore, LRealDev);
      try
        LEngine.SetLiveWindowGateEnabled(False); LEngine.SetBoundWindowLease(LLease1); LEngine.RegisterLocator(glkUia, LLoc);
        LEngine.SetEnvProvider(function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
          begin AEnv := LEnvNow; AMsg := ''; Result := gvOk; end);
        LEngine.SetConfirmCallback(function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
          begin Result := True; end);
        LEngine.SetPostVerifyHook(function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
          const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
          begin AMessage := 'ok'; Result := gvOk; end);
        LEngine.SetOcclusionProvider(function(const ABundle: TGuiProfileBundle; const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
          begin Inc(LOccCalls); LTrace := LTrace + 'O' + IntToStr(LOccCalls) + ';'; if LOccCalls = 4 then LCurPt := Point(300, 300); Result := nil; end);
        LRes := LEngine.CommitClick(MakeActionReq('r6-02-occ', 'prof.r6', 'c-hc'));
        LEngine.SetOcclusionProvider(nil);
        Assert.AreEqual('O1;O2;O3;O4;P;', LTrace);
        Assert.AreEqual(Ord(gvUserInterrupted), Ord(LRes.Verdict));
        Assert.AreEqual(Ord(gdsNotDispatched), Ord(LRes.DispatchState));
        Assert.AreEqual(0, LSink.MouseDownCalls); Assert.AreEqual('aborted', LStore.GetCommitState('r6-02-occ'));
      finally LEngine.Free; end;
    finally LRealDev := nil; LDriver.Free; LFocus.Free; end;

    // R6-03: Re-entrant lease swap inside Verify returning True (without raising) is rejected
    LThrowDev := TWp7dThrowingDevice.Create;
    LVerifyLeaseObj := TWp7dFakeBoundLease.Create('guid-r6-v', 3, HWND(200)); LVerifyLease := LVerifyLeaseObj;
    LLoc := TFakeLocator.Create(glkUia); LLoc.Point := Point(140, 115); LLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LStore, LThrowDev);
    try
      LEngine.SetLiveWindowGateEnabled(False); LEngine.RegisterLocator(glkUia, LLoc);
      LEngine.SetEnvProvider(function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin AEnv := LEnvNow; AMsg := ''; Result := gvOk; end);
      LEngine.SetConfirmCallback(function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin Result := True; end);
      LEngine.SetPostVerifyHook(function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
        const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin AMessage := 'ok'; Result := gvOk; end);

      LVerifyCalls := 0; LEngine.SetBoundWindowLease(LVerifyLease); LThrowDev.ClickCalls := 0;
      LVerifyLeaseObj.OnVerify := procedure begin Inc(LVerifyCalls); if LVerifyCalls = 2 then LEngine.SetBoundWindowLease(LLease2); end;
      LRes := LEngine.CommitClick(MakeActionReq('r6-03-click', 'prof.r6', 'c-hc'));
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LThrowDev.ClickCalls); Assert.AreEqual('aborted', LStore.GetCommitState('r6-03-click'));

      LSwapNextVerify := False;
      LVerifyLeaseObj.OnVerify := procedure begin if LSwapNextVerify then begin LSwapNextVerify := False; LEngine.SetBoundWindowLease(LLease2); end; end;
      LEngine.SetBoundWindowLease(LVerifyLease); LThrowDev.TextCalls := 0;
      LThrowDev.OnAfterClick := procedure begin LSwapNextVerify := True; end;
      LReqTxt := MakeActionReq('r6-03-txt', 'prof.r6', 'c-hc'); LReqTxt.Text := 'no-send-r6';
      LRes := LEngine.CommitClick(LReqTxt); LThrowDev.OnAfterClick := nil;
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.IsTrue(LRes.ClickDispatched); Assert.AreEqual(0, LThrowDev.TextCalls);
      Assert.AreEqual('uncertain', LStore.GetCommitState('r6-03-txt'));

      LVerifyCalls := 0; LEngine.SetBoundWindowLease(LVerifyLease); LThrowDev.ClickCalls := 0;
      LVerifyLeaseObj.OnVerify := procedure begin Inc(LVerifyCalls); if LVerifyCalls = 2 then begin LEngine.SetBoundWindowLease(LLease2); LEngine.SetBoundWindowLease(LVerifyLease); end; end;
      LRes := LEngine.CommitClick(MakeActionReq('r6-03-aba', 'prof.r6', 'c-hc'));
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LThrowDev.ClickCalls); Assert.AreEqual('aborted', LStore.GetCommitState('r6-03-aba'));
      LVerifyLeaseObj.OnVerify := nil;
    finally LEngine.Free; end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopWp7d);

end.

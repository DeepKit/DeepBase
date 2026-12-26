unit Test.DeepBase.Desktop.Wp7c;

{ ============================================================================
  Test.DeepBase.Desktop.Wp7c - L1-WP7C Headless Contract Tests

  Covers:
    1. ApplyCalibrationPrior: Delta=0 right-anchor OffX=600 reject,
       grlCommit/Destructive/glkWebDom/legacy reject, deep copy non-mutation,
       window_fixed vs follow_control guards (zero 24px heuristic)
    2. gui_calibration.db DELETE mode (zero -wal/-shm), CAS rev conflict,
       tombstone revocation, missing table fail-closed, delete+recreate new GUID
    3. Locators uniqueness: ColorMulti ROI + ambiguous + exact bbox,
       OcrLabel empty-ROI reject + ambiguous, UIA EvaluateUiaCandidateRects
    4. Calibration.pas static boundary (<= 600 lines, zero Vcl/FMX/Browser/LLM)
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.IOUtils,
  System.DateUtils,
  System.JSON,
  System.Zip,
  System.RegularExpressions,
  System.Variants,
  Winapi.Windows,
  UIAutomationClient_TLB,
  Vcl.Graphics,
  FireDAC.Comp.Client,
  FireDAC.Phys.SQLite,
  DeepBase.EHAI.Types,
  DeepBase.ICS.Contracts,
  DeepBase.Crypto.RSA,
  DeepBase.Crypto.JCS,
  DeepBase.Manifest.Verifier,
  DeepBase.ClipboardGuard,
  DeepBase.Desktop.Perception.ColorMatch,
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
  Da001.TestKit;

type
  [TestFixture]
  TTestDesktopWp7c = class
  public
    [Test]
    procedure Test_Wp7c_ApplyCalibrationPrior_BoundsHighRiskDeepCopyGuardAnchor;
    [Test]
    procedure Test_Wp7c_CalibrationDb_DeleteModeCasTombstoneAndRecreateGuid;
    [Test]
    procedure Test_Wp7c_Locators_UniquenessAndZeroFullImageFallback;
    [Test]
    procedure Test_Wp7c_OcrExpectedText_BindsActualMatchedLabel;
    [Test]
    procedure Test_Wp7c_ColorMulti_FullEngineLayoutAndPreClickGuard;
    [Test]
    procedure Test_Wp7c_BoundLease_EnvTargetMatchAndUnfrozenReentry;
    [Test]
    procedure Test_Wp7c_R9_LeaseIdentityUniqUiaCondAndKeyFocus;
    [Test]
    procedure Test_Wp7c_Boundary_LineLimitAndZeroVclForms;
    [Test]
    procedure Test_Wp7c_TitleChurnOptIn_PreservesLegacyAndBlocksRealDrift;
  end;

implementation

type
  TFakeOcrItemsProvider = class(TInterfacedObject, IGuiOcrProvider)
  public
    Items: TArray<TGuiOcrItem>;
    function RecognizeItems(const ABuf: TPixelBuffer;
      out AItems: TArray<TGuiOcrItem>): Boolean;
  end;

function TFakeOcrItemsProvider.RecognizeItems(const ABuf: TPixelBuffer;
  out AItems: TArray<TGuiOcrItem>): Boolean;
begin
  AItems := Copy(Items);
  Result := True;
end;

type
  TWp7cFakeInputSink = class(TInterfacedObject, IWin32InputSink)
  public
    Bounds: TRect;
    MouseDownCalls: Integer;
    function GetVirtualDesktopBounds: TRect;
    function DispatchInputs(const AInputs: TArray<TInput>;
      out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
  end;

  TWp7cFakeFocusBackend = class(TInterfacedObject, IWin32FocusBackend)
  public
    function ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
    function RequestForeground(ATargetHwnd: HWND; out AError: string): Boolean;
  end;

  TWp7cFakeBoundLease = class(TInterfacedObject, IBoundWindowLease)
  private
    FGuid: string;
    FEpoch: Int64;
    FTargetHwnd, FGeometryHwnd: HWND;
  public
    OnVerify: TProc;
    constructor Create(const AGuid: string; AEpoch: Int64; ATargetHwnd: HWND; AGeometryHwnd: HWND = 0);
    function GetIdentity: TWindowTripleIdentity;
    function GetBindingInstanceGuid: string;
    function GetProcessLocalEpoch: Int64;
    function GetProcessHandle: THandle;
    function Verify(out AVerdict: TWindowBindVerdict; out AErr: string): Boolean;
  end;

  TWp7cSpyDevice = class(TInterfacedObject, IDesktopInputDevice, IDesktopInputTargetBindable)
  public
    BindCount: Integer;
    ClickCount: Integer;
    HoverCount: Integer;
    LastBindHwnd: HWND;
    OnBind: TProc;
    procedure BindTargetWindow(ATargetHwnd: HWND);
    function MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
    function HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
    function SendUnicodeText(const AText: string): TGuiGateVerdict;
    function PasteWithGuard(const AText: string; const AGuard: IClipboardGuard;
      ARestoreDelayMs: Cardinal = 200): TGuiGateVerdict;
    function SendShortcut(const AVkModifiers: TArray<Word>; AKey: Word): TGuiGateVerdict;
  end;

  TWp7cFakeClipGuard = class(TInterfacedObject, IClipboardGuard)
  public
    SetCalls: Integer;
    procedure Save;
    procedure SetContent(const Text: string);
    procedure SetContentBytes(const Fmt: Integer; const Data: TBytes);
    procedure DoPaste;
    procedure Restore;
    function GetOriginalContent: string;
    function IsSaved: Boolean;
  end;
  TWp7cNoOpImeGuard = class(TInterfacedObject, IWin32ImeGuard)
  public
    function ProbeSnapshot(ATargetHwnd: HWND): TWin32ImeSnapshot;
    function IsComposing(ATargetHwnd: HWND): Boolean;
    function TrySuspendForDirectInput(ATargetHwnd: HWND; AAbortIfComposing: Boolean;
      out ASnapshot: TWin32ImeSnapshot; out AError: string): Boolean;
    procedure Restore(const ASnapshot: TWin32ImeSnapshot);
  end;
  TWp7cFakeUiaCond = class(TInterfacedObject, IUIAutomationCondition) end;
  TWp7cFixedLocator = class(TInterfacedObject, ILocatorStrategy)
  public
    Pt: TPoint;
    Bounds: TRect;
    function GetKind: TGuiLocatorKind;
    function Locate(const AProfile: TGuiProfileBundle; const AControl: TGuiControlSpec;
      const AEnv: TGuiEnvFingerprint; out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
  end;

constructor TWp7cFakeBoundLease.Create(const AGuid: string; AEpoch: Int64; ATargetHwnd: HWND; AGeometryHwnd: HWND);
begin
  inherited Create;
  FGuid := AGuid; FEpoch := AEpoch; FTargetHwnd := ATargetHwnd;
  if AGeometryHwnd <> 0 then FGeometryHwnd := AGeometryHwnd else FGeometryHwnd := ATargetHwnd;
end;

function TWp7cFakeBoundLease.GetIdentity: TWindowTripleIdentity;
begin
  Result := Default(TWindowTripleIdentity);
  Result.FrameRoot.Hwnd := FTargetHwnd;
  Result.Geometry.Hwnd := FGeometryHwnd;
  Result.FrameRoot.RealClass := 'Wp7cHostWnd';
  Result.ProcessExeName := 'wp7c-host.exe';
end;

function TWp7cFakeBoundLease.GetBindingInstanceGuid: string;
begin
  Result := FGuid;
end;

function TWp7cFakeBoundLease.GetProcessLocalEpoch: Int64;
begin
  Result := FEpoch;
end;

function TWp7cFakeBoundLease.GetProcessHandle: THandle;
begin
  Result := 0;
end;

function TWp7cFakeBoundLease.Verify(out AVerdict: TWindowBindVerdict; out AErr: string): Boolean;
begin
  if Assigned(OnVerify) then OnVerify();
  AVerdict := wbvOk; AErr := ''; Result := True;
end;

procedure TWp7cSpyDevice.BindTargetWindow(ATargetHwnd: HWND);
begin
  Inc(BindCount); LastBindHwnd := ATargetHwnd;
  if Assigned(OnBind) then OnBind();
end;

function TWp7cSpyDevice.MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
  const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
begin
  Inc(ClickCount); Result := gvOk;
end;

function TWp7cSpyDevice.HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
begin
  Inc(HoverCount); Result := gvOk;
end;

function TWp7cSpyDevice.SendUnicodeText(const AText: string): TGuiGateVerdict;
begin
  Result := gvOk;
end;

function TWp7cSpyDevice.PasteWithGuard(const AText: string; const AGuard: IClipboardGuard;
  ARestoreDelayMs: Cardinal): TGuiGateVerdict;
begin
  Result := gvOk;
end;

function TWp7cSpyDevice.SendShortcut(const AVkModifiers: TArray<Word>; AKey: Word): TGuiGateVerdict;
begin
  Result := gvOk;
end;

function TWp7cFakeInputSink.GetVirtualDesktopBounds: TRect;
begin
  Result := Bounds;
end;

function TWp7cFakeInputSink.DispatchInputs(const AInputs: TArray<TInput>;
  out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
var
  I: Integer;
begin
  ALastError := 0;
  for I := 0 to High(AInputs) do
    if (AInputs[I].Itype = INPUT_MOUSE) and
       ((AInputs[I].mi.dwFlags and MOUSEEVENTF_LEFTDOWN) <> 0) then
      Inc(MouseDownCalls);
  ASentCount := Cardinal(Length(AInputs));
  Result := True;
end;

function TWp7cFakeFocusBackend.ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
begin
  Result := Default(TWin32FocusState);
  Result.TargetHwnd := ATargetHwnd;
  Result.IsValidWindow := True;
  Result.IsForegroundOrChild := True;
end;

function TWp7cFakeFocusBackend.RequestForeground(ATargetHwnd: HWND; out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function BuildWp7cOcrPack: TBytes;
var
  LProf, LAbi, LManifest, LSigning, LFile: TJSONObject;
  LFiles: TJSONArray;
  LPair: TJSONPair;
  LSigner: TRSASigner;
  LSig, LCanon: string;
  LProfBytes, LManBytes: TBytes;
  LMs, LTmp: TMemoryStream;
  LZip: TZipFile;
begin
  LProf := TJSONObject.Create;
  try
    LProf.AddPair('profile_key', 'prof.wp7c.ocr');
    LProf.AddPair('generation', TJSONNumber.Create(1));
    LProf.AddPair('app_ver_band', '1.x');
    LProf.AddPair('locator_strategy', 'visual_map');
    LProf.AddPair('process_exe_name', 'wp7c-host.exe');
    LProf.AddPair('window_class', 'Wp7cHostWnd');
    LProf.AddPair('dpi_scale_pct', TJSONNumber.Create(100));
    LProf.AddPair('expected_w', TJSONNumber.Create(60));
    LProf.AddPair('expected_h', TJSONNumber.Create(60));
    LProf.AddPair('os_major', TJSONNumber.Create(10));
    LProf.AddPair('trust_tier', 'prod');
    LProf.AddPair('promotion_stage', 'prod');
    LProf.AddPair('calibrator_id', 'wp7c-cal');
    LProf.AddPair('approver_id', 'wp7c-app');
    LProf.AddPair('geometry_origin', 'client_physical_px');
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(1));
    LProf.AddPair('abi', LAbi);
    LProf.AddPair('controls', TJSONObject.ParseJSONValue(
      '[{"control_key":"c-read","risk_level":"read","locator_kind":"visual_map",' +
      '"visual_match":"ocr_label","expected_labels":["Confirm","Cancel"],' +
      '"expected_rect_rel":{"x":0,"y":0,"w":40,"h":40},"layout_tolerance_px":20},' +
      '{"control_key":"c-hc","risk_level":"commit","commit_guard_mode":"human_confirm",' +
      '"locator_kind":"visual_map","visual_match":"ocr_label","expected_labels":["Confirm","Cancel"],' +
      '"expected_rect_rel":{"x":0,"y":0,"w":40,"h":40},"layout_tolerance_px":20},' +
      '{"control_key":"c-tok","risk_level":"commit","commit_guard_mode":"scoped_token",' +
      '"locator_kind":"visual_map","visual_match":"ocr_label","expected_labels":["Confirm","Cancel"],' +
      '"expected_rect_rel":{"x":0,"y":0,"w":40,"h":40},"layout_tolerance_px":20},' +
      '{"control_key":"c-del","risk_level":"destructive","commit_guard_mode":"human_confirm",' +
      '"locator_kind":"visual_map","visual_match":"ocr_label","expected_labels":["Confirm","Cancel"],' +
      '"expected_rect_rel":{"x":0,"y":0,"w":40,"h":40},"layout_tolerance_px":20},' +
      '{"control_key":"c-color","risk_level":"read","locator_kind":"visual_map",' +
      '"visual_match":"color_multi","color_points":"0,0,#FF0000,10 | 10,6,#00FF00,10",' +
      '"expected_rect_rel":{"x":5,"y":5,"w":11,"h":7},"layout_tolerance_px":0},' +
      '{"control_key":"c-color-wide","risk_level":"read","locator_kind":"visual_map",' +
      '"visual_match":"color_multi","color_points":"0,0,#FF0000,10 | 10,6,#00FF00,10",' +
      '"expected_rect_rel":{"x":0,"y":0,"w":20,"h":20},"layout_tolerance_px":0},' +
      '{"control_key":"c-color-wide-t2","risk_level":"read","locator_kind":"visual_map",' +
      '"visual_match":"color_multi","color_points":"0,0,#FF0000,10 | 10,6,#00FF00,10",' +
      '"expected_rect_rel":{"x":0,"y":0,"w":20,"h":20},"layout_tolerance_px":2}]'));
    LProfBytes := FakeText(LProf.ToJSON);
  finally
    LProf.Free;
  end;
  LManifest := TJSONObject.Create;
  try
    LManifest.AddPair('signing_key_id', Da001TestKeyId);
    LManifest.AddPair('algorithm', CManifestAlgorithmRsaSha256);
    LManifest.AddPair('generation', TJSONNumber.Create(1));
    LManifest.AddPair('issued_at', DateToISO8601(IncSecond(TTimeZone.Local.ToUniversalTime(Now), -5), True));
    LManifest.AddPair('expires_at', DateToISO8601(IncDay(TTimeZone.Local.ToUniversalTime(Now), 365), True));
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(1));
    LManifest.AddPair('abi', LAbi);
    LFiles := TJSONArray.Create;
    LFile := TJSONObject.Create;
    LFile.AddPair('path', 'profile.json');
    LFile.AddPair('sha256', Sha256HexOf(LProfBytes));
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
        raise Exception.Create('wp7c signer load failed');
      LSig := LSigner.Sign(LCanon);
    finally
      LSigner.Free;
    end;
    LManifest.AddPair('signature', LSig);
    LManBytes := FakeText(LManifest.ToJSON);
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
        LTmp.WriteBuffer(LProfBytes, Length(LProfBytes));
        LTmp.Position := 0;
        LZip.Add(LTmp, 'profile.json');
      finally
        LTmp.Free;
      end;
      LTmp := TMemoryStream.Create;
      try
        LTmp.WriteBuffer(LManBytes, Length(LManBytes));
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

function MakeRectRel(AX, AY, AW, AH: Integer): TGuiRectRel;
begin
  Result.X := AX; Result.Y := AY; Result.W := AW; Result.H := AH;
end;

function MakeSolidBuf(AW, AH: Integer; AColor: TColor32): TPixelBuffer;
var
  LY, LX: Integer;
  LRow: PCardinal;
begin
  Result.Bitmap := TBitmap.Create;
  Result.Bitmap.PixelFormat := pf32bit;
  Result.Bitmap.SetSize(AW, AH);
  Result.OriginX := 0;
  Result.OriginY := 0;
  for LY := 0 to AH - 1 do
  begin
    LRow := PCardinal(Result.Bitmap.ScanLine[LY]);
    for LX := 0 to AW - 1 do
    begin
      LRow^ := AColor;
      Inc(LRow);
    end;
  end;
end;

procedure SetBufPixel(const ABuf: TPixelBuffer; AX, AY: Integer; AColor: TColor32);
var
  LRow: PCardinal;
begin
  LRow := PCardinal(ABuf.Bitmap.ScanLine[AY]);
  Inc(LRow, AX);
  LRow^ := AColor;
end;

function FindRepoRootLocal: string;
var
  LDir: string;
begin
  LDir := ExtractFileDir(ParamStr(0));
  while (LDir <> '') and (not TFile.Exists(TPath.Combine(LDir, 'DeepBaseDesktopActor.dpk'))) do
    LDir := ExtractFileDir(ExcludeTrailingPathDelimiter(LDir));
  Result := LDir;
end;

function StripPasComments(const ASrc: string): string;
begin
  Result := TRegEx.Replace(ASrc, '//[^\r\n]*|\{[^}]*\}|\(\*[\s\S]*?\*\)', ' ');
end;

procedure TTestDesktopWp7c.Test_Wp7c_ApplyCalibrationPrior_BoundsHighRiskDeepCopyGuardAnchor;
var
  LProfile: TGuiProfileBundle;
  LCtrl, LEff: TGuiControlSpec;
  LLease: TGuiCalibrationLease;
  LOffX, LOffY: Integer;
  LReason: string;
  LSnap: TEffectiveActionSnapshot;
begin
  LProfile := Default(TGuiProfileBundle);
  LProfile.AbiMajor := 1;
  LProfile.AbiMinor := 1;
  LProfile.GeometryOrigin := ggoClientPhysicalPx;
  LProfile.MaxCalibrationShiftPx := 0;
  LCtrl := Default(TGuiControlSpec);
  LCtrl.ControlKey := 'ok_btn';
  LCtrl.RiskLevel := grlWrite;
  LCtrl.LocatorKind := glkVisualMap;
  LCtrl.ExpectedRectRel := MakeRectRel(700, 100, 60, 30);
  LCtrl.LayoutTolerancePx := 4;
  SetLength(LCtrl.GuardRois, 2);
  LCtrl.GuardRois[0].Name := 'fixed_hdr';
  LCtrl.GuardRois[0].AnchorMode := 'window_fixed';
  LCtrl.GuardRois[0].RectRel := MakeRectRel(10, 10, 50, 20);
  SetLength(LCtrl.GuardRois[1].ExcludeRects, 1);
  LCtrl.GuardRois[1].Name := 'follow_badge';
  LCtrl.GuardRois[1].AnchorMode := 'follow_control';
  LCtrl.GuardRois[1].RectRel := MakeRectRel(680, 90, 80, 40);
  LCtrl.GuardRois[1].ExcludeRects[0] := MakeRectRel(690, 95, 10, 10);

  // Delta=0, right anchor width 800 -> 1400 gives OffX=600 -> rejected
  LLease := Default(TGuiCalibrationLease);
  LLease.AnchorCorner := acTopRight;
  LLease.BaseClientW := 800; LLease.BaseClientH := 600;
  LLease.OffsetDx := 0; LLease.OffsetDy := 0;
  LLease.State := 'active'; LLease.AllowSizeOrDpiRelax := True;
  Assert.AreEqual(gvCalibrationRejected,
    ApplyCalibrationPrior(LProfile, LCtrl, LLease, 1400, 600, LEff, LOffX, LOffY, LReason));
  Assert.AreEqual(600, LOffX);

  // Valid shift (OffX=10, OffY=8): deep copy & window_fixed untouched & follow_control shifted
  LLease.OffsetDx := 10; LLease.OffsetDy := 8;
  Assert.AreEqual(gvOk,
    ApplyCalibrationPrior(LProfile, LCtrl, LLease, 800, 600, LEff, LOffX, LOffY, LReason), LReason);
  Assert.AreEqual(710, LEff.ExpectedRectRel.X);
  Assert.AreEqual(10, LEff.GuardRois[0].RectRel.X, 'window_fixed guard must not move');
  Assert.AreEqual(690, LEff.GuardRois[1].RectRel.X, 'follow_control guard must shift');
  Assert.AreEqual(700, LEff.GuardRois[1].ExcludeRects[0].X, 'follow_control exclude must shift');
  Assert.AreEqual(700, LCtrl.ExpectedRectRel.X, 'source control must not be mutated');
  Assert.AreEqual(680, LCtrl.GuardRois[1].RectRel.X, 'source guard must not be mutated');
  Assert.AreEqual(690, LCtrl.GuardRois[1].ExcludeRects[0].X, 'source exclude must not be mutated');

  // R5-06 / R4-07: Isolate single window_fixed guard with top-left anchor (OffX=0, OffY=0) on shrunk 400x300 client
  var LFixedCtrl: TGuiControlSpec := Default(TGuiControlSpec);
  LFixedCtrl.ControlKey := 'wf_only';
  LFixedCtrl.RiskLevel := grlWrite;
  LFixedCtrl.LocatorKind := glkVisualMap;
  LFixedCtrl.ExpectedRectRel := MakeRectRel(10, 10, 40, 20);
  SetLength(LFixedCtrl.GuardRois, 1);
  LFixedCtrl.GuardRois[0].Name := 'fixed_only';
  LFixedCtrl.GuardRois[0].AnchorMode := 'window_fixed';
  LFixedCtrl.GuardRois[0].RectRel := MakeRectRel(10, 10, 50, 20);
  SetLength(LFixedCtrl.GuardRois[0].ExcludeRects, 1);
  LFixedCtrl.GuardRois[0].ExcludeRects[0] := MakeRectRel(15, 12, 10, 8);
  var LFixedLease: TGuiCalibrationLease := Default(TGuiCalibrationLease);
  LFixedLease.AnchorCorner := acTopLeft;
  LFixedLease.BaseClientW := 800; LFixedLease.BaseClientH := 600;
  LFixedLease.OffsetDx := 0; LFixedLease.OffsetDy := 0;
  LFixedLease.State := 'active'; LFixedLease.AllowSizeOrDpiRelax := True;
  Assert.AreEqual(gvOk,
    ApplyCalibrationPrior(LProfile, LFixedCtrl, LFixedLease, 400, 300, LEff, LOffX, LOffY, LReason), LReason);
  LFixedCtrl.GuardRois[0].RectRel := MakeRectRel(420, 10, 50, 20);
  Assert.AreEqual(gvCalibrationRejected,
    ApplyCalibrationPrior(LProfile, LFixedCtrl, LFixedLease, 400, 300, LEff, LOffX, LOffY, LReason));
  Assert.AreEqual('guard roi out of bounds', LReason);
  LFixedCtrl.GuardRois[0].RectRel := MakeRectRel(10, 10, 50, 20);
  LFixedCtrl.GuardRois[0].ExcludeRects[0] := MakeRectRel(410, 10, 20, 20);
  Assert.AreEqual(gvCalibrationRejected,
    ApplyCalibrationPrior(LProfile, LFixedCtrl, LFixedLease, 400, 300, LEff, LOffX, LOffY, LReason));
  Assert.AreEqual('guard exclude out of bounds', LReason);

  // High-risk & web_dom & legacy rejected + zero size/DPI exemption
  Assert.IsTrue(IsSizeOrDpiLeaseExemptionAllowed(LProfile, LCtrl, LLease, True));
  LCtrl.RiskLevel := grlCommit;
  Assert.IsFalse(IsSizeOrDpiLeaseExemptionAllowed(LProfile, LCtrl, LLease, True));
  Assert.AreEqual(gvCalibrationRejected,
    ApplyCalibrationPrior(LProfile, LCtrl, LLease, 800, 600, LEff, LOffX, LOffY, LReason));
  LCtrl.RiskLevel := grlDestructive;
  Assert.IsFalse(IsSizeOrDpiLeaseExemptionAllowed(LProfile, LCtrl, LLease, True));
  LCtrl.RiskLevel := grlWrite; LCtrl.LocatorKind := glkWebDom;
  Assert.IsFalse(IsSizeOrDpiLeaseExemptionAllowed(LProfile, LCtrl, LLease, True));
  LCtrl.LocatorKind := glkVisualMap; LProfile.GeometryOrigin := ggoUnknownLegacy;
  Assert.IsFalse(IsSizeOrDpiLeaseExemptionAllowed(LProfile, LCtrl, LLease, True));

  // ScopeHashV2 + 1px jitter pass + >2px reject
  LSnap := Default(TEffectiveActionSnapshot);
  LSnap.ConsumerId := 'c1'; LSnap.ActionId := 'a1'; LSnap.ControlKey := 'ok_btn';
  LSnap.GeometryOrigin := ggoClientPhysicalPx;
  LSnap.ConfirmedLocatedRectPx := Rect(100, 100, 160, 130);
  LSnap.ConfirmedClickPointPx := Point(130, 115);
  LSnap.ScopeHashV2 := ComputeScopeHashV2(LSnap);
  Assert.IsTrue(FormatEhaiScopeSlotV2(LSnap.ScopeHashV2).StartsWith('gui_scope_v2:'));
  Assert.IsTrue(VerifyConfirmedPointTolerance(LSnap, Point(131, 115), 4));
  Assert.IsFalse(VerifyConfirmedPointTolerance(LSnap, Point(133, 115), 4));
  Assert.IsFalse(VerifyConfirmedPointTolerance(LSnap, Point(99, 115), 4));
end;

procedure TTestDesktopWp7c.Test_Wp7c_CalibrationDb_DeleteModeCasTombstoneAndRecreateGuid;
var
  LDir, LCalDb, LConsDb, LSharedDb, LGuid1, LGuid2, LErr, LScope, LLuid: string;
  LStore: TGuiProfileStore;
  LCal: TGuiCalibrationStore;
  LLease, LLease2, LLeaseWrongId, LLeaseNewScope, LLoaded: TGuiCalibrationLease;
  LTomb: Int64;
  LNow: TDateTime;
  LConn: TFDConnection;
  LLink: TFDPhysSQLiteDriverLink;
  LQ: TFDQuery;
  LSnap: TEffectiveActionSnapshot;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LDir := TPath.Combine(TPath.GetTempPath, 'wp7c-' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(LDir);
  LCalDb := TPath.Combine(LDir, 'gui_calibration.db');
  LConsDb := TPath.Combine(LDir, 'consumer.db');
  LSharedDb := TPath.Combine(LDir, 'shared.db');
  try
    LStore := TGuiProfileStore.Create(LSharedDb, LConsDb);
    try
      LStore.EnsureSchemas;
      Assert.AreEqual(LConsDb, LStore.ConsumerDbPath);
    finally
      LStore.Free;
    end;
    LCal := TGuiCalibrationStore.Create(LCalDb, LConsDb);
    try
      // Missing calibration db returns clsNotFound creating 0 files
      LScope := MakeCalibrationScopeKey('cons1', 'prof1', 1, 'ok_btn', 'EDID:TEST');
      Assert.AreEqual(clsNotFound, LCal.TryLoadActiveLease(LScope, '0001', LNow, LLoaded, LTomb, LErr));
      Assert.IsFalse(TFile.Exists(LCalDb));

      LCal.EnsureSchema;
      Assert.IsTrue(LCal.GetDbInstanceGuid(LGuid1) and (LGuid1 <> ''));
      Assert.IsFalse(TFile.Exists(LCalDb + '-wal'), 'DELETE mode must not create -wal');
      Assert.IsFalse(TFile.Exists(LCalDb + '-shm'), 'DELETE mode must not create -shm');

      LLuid := GetNormalizedLogonLuidHex;
      Assert.IsTrue(Length(LLuid) = 16);
      LLease := Default(TGuiCalibrationLease);
      LLease.ScopeKey := LScope; LLease.ConsumerId := 'cons1'; LLease.ProfileKey := 'prof1';
      LLease.ProfileGeneration := 1; LLease.ControlKey := 'ok_btn'; LLease.ScreenScopeKey := 'EDID:TEST';
      LLease.BaseClientW := 800; LLease.BaseClientH := 600; LLease.OffsetDx := 4; LLease.OffsetDy := 2;
      LLease.LeaseMode := clmLogonSession; LLease.LogonLuidHex := LLuid;
      LLease.ExpiresAtUtc := IncHour(LNow, 12); LLease.State := 'active';
      Assert.IsTrue(LCal.TrySaveLease(LLease, 0, LNow, LErr), LErr);
      Assert.AreEqual(Int64(1), LLease.LeaseRev);
      // Stale CAS expected_rev rejected
      Assert.IsFalse(LCal.TrySaveLease(LLease, 0, LNow, LErr));
      Assert.AreEqual('CAS_REV_CONFLICT', LErr);
      // Active load succeeds
      Assert.AreEqual(clsActive, LCal.TryLoadActiveLease(LScope, LLuid, LNow, LLoaded, LTomb, LErr), LErr);
      Assert.AreEqual(Int64(-1), LTomb);
      LSnap := Default(TEffectiveActionSnapshot);
      LSnap.HasCalibrationLease := True; LSnap.ConsumerId := 'cons1'; LSnap.SlotKey := 'prof1';
      LSnap.ProfileGen := 1; LSnap.ControlKey := 'ok_btn'; LSnap.ScreenScopeKey := 'EDID:TEST';
      LSnap.DbInstanceGuid := LLoaded.DbInstanceGuid; LSnap.LeaseId := LLoaded.LeaseId;
      LSnap.LeaseRev := LLoaded.LeaseRev; LSnap.LeaseRowSha256 := LLoaded.RowSha256;
      LSnap.TombstoneMaxRev := LTomb;
      Assert.IsTrue(LCal.VerifySnapshotUnchanged(LSnap, LLuid, LNow, LErr), LErr);

      // Revocation tombstone blocks rev <= 1; rev=2 re-activates
      LCal.WriteRevocationTombstone(LLoaded.DbInstanceGuid, LLoaded.LeaseId, LScope, 1, 'test-revoke', LNow);
      Assert.AreEqual(clsRevokedOrExpired, LCal.TryLoadActiveLease(LScope, LLuid, LNow, LLoaded, LTomb, LErr));
      Assert.IsFalse(LCal.VerifySnapshotUnchanged(LSnap, LLuid, LNow, LErr));
      Assert.IsTrue(LCal.TrySaveLease(LLease, 1, LNow, LErr), LErr);
      Assert.AreEqual(Int64(2), LLease.LeaseRev);
      Assert.AreEqual(clsActive, LCal.TryLoadActiveLease(LScope, LLuid, LNow, LLoaded, LTomb, LErr), LErr);

      // Missing tombstones table fails closed
      LConn := TFDConnection.Create(nil);
      try
        LLink := TFDPhysSQLiteDriverLink.Create(LConn); LLink.DriverID := 'SQLite';
        LConn.DriverName := 'SQLite'; LConn.Params.Database := LConsDb;
        LConn.Params.Add('OpenMode=ReadWrite'); LConn.Params.Add('JournalMode=WAL');
        LConn.Params.Add('LockingMode=Normal'); LConn.Connected := True;
        LQ := TFDQuery.Create(nil);
        try LQ.Connection := LConn; LQ.SQL.Text := 'DROP TABLE gui_calibration_revocations'; LQ.ExecSQL;
        finally LQ.Free; end;
      finally LConn.Free; end;
      Assert.AreEqual(clsRevokedOrExpired, LCal.TryLoadActiveLease(LScope, LLuid, LNow, LLoaded, LTomb, LErr));
      Assert.AreEqual('REVOCATIONS_TABLE_MISSING', LErr);

      // Delete + recreate produces new db_instance_guid; restore revocations table for active checks
      TFile.Delete(LCalDb);
      LCal.EnsureSchema;
      Assert.IsTrue(LCal.GetDbInstanceGuid(LGuid2) and (LGuid2 <> LGuid1));
      LStore := TGuiProfileStore.Create(LSharedDb, LConsDb);
      try
        LStore.EnsureSchemas;
      finally
        LStore.Free;
      end;

      // R6-07: stale db_instance_guid and mismatched lease_id rejected inside write tx
      LLease2 := Default(TGuiCalibrationLease);
      LLease2.ScopeKey := LScope; LLease2.ConsumerId := 'cons1'; LLease2.ProfileKey := 'prof1';
      LLease2.ProfileGeneration := 1; LLease2.ControlKey := 'ok_btn'; LLease2.ScreenScopeKey := 'EDID:TEST';
      LLease2.BaseClientW := 800; LLease2.BaseClientH := 600; LLease2.OffsetDx := 6; LLease2.OffsetDy := 3;
      LLease2.LeaseMode := clmLogonSession; LLease2.LogonLuidHex := LLuid;
      LLease2.ExpiresAtUtc := IncHour(LNow, 12); LLease2.State := 'active';
      Assert.IsTrue(LCal.TrySaveLease(LLease2, 0, LNow, LErr), LErr);
      Assert.AreEqual(Int64(1), LLease2.LeaseRev);
      Assert.AreEqual(LGuid2, LLease2.DbInstanceGuid);
      LLease.LeaseRev := 1;
      Assert.IsFalse(LCal.TrySaveLease(LLease, 1, LNow, LErr));
      Assert.AreEqual('CAS_DB_INSTANCE_MISMATCH', LErr);
      LLeaseWrongId := LLease2;
      LLeaseWrongId.LeaseId := 'wrong-lease-id';
      Assert.IsFalse(LCal.TrySaveLease(LLeaseWrongId, 1, LNow, LErr));
      Assert.AreEqual('CAS_LEASE_ID_MISMATCH', LErr);
      LLeaseNewScope := LLease;
      LLeaseNewScope.ControlKey := 'other_btn';
      LLeaseNewScope.ScopeKey := MakeCalibrationScopeKey('cons1', 'prof1', 1, 'other_btn', 'EDID:TEST');
      Assert.IsFalse(LCal.TrySaveLease(LLeaseNewScope, 0, LNow, LErr));
      Assert.AreEqual('CAS_DB_INSTANCE_MISMATCH', LErr);
      Assert.AreEqual(clsActive, LCal.TryLoadActiveLease(LScope, LLuid, LNow, LLoaded, LTomb, LErr), LErr);
      Assert.AreEqual(LLease2.LeaseId, LLoaded.LeaseId);
      Assert.AreEqual(Int64(1), LLoaded.LeaseRev);
      Assert.AreEqual(6, LLoaded.OffsetDx);

      // R8-04: Reject mismatched ScopeKey vs row 5-tuple on save and load (even with recomputed RowSha256)
      var LBadScope := LLease2;
      LBadScope.ControlKey := 'tampered_btn';
      Assert.IsFalse(LCal.TrySaveLease(LBadScope, 1, LNow, LErr));
      Assert.AreEqual('SCOPE_KEY_MISMATCH', LErr);
      LBadScope := LLease2;
      LBadScope.ScreenScopeKey := 'EDID:OTHER';
      Assert.IsFalse(LCal.TrySaveLease(LBadScope, 1, LNow, LErr));
      Assert.AreEqual('SCOPE_KEY_MISMATCH', LErr);
      Assert.AreEqual(clsActive, LCal.TryLoadActiveLease(LScope, LLuid, LNow, LLoaded, LTomb, LErr), LErr);
      Assert.AreEqual('ok_btn', LLoaded.ControlKey);

      LConn := TFDConnection.Create(nil);
      try
        LLink := TFDPhysSQLiteDriverLink.Create(LConn); LLink.DriverID := 'SQLite';
        LConn.DriverName := 'SQLite'; LConn.Params.Database := LCalDb;
        LConn.Params.Add('OpenMode=ReadWrite'); LConn.Params.Add('JournalMode=DELETE');
        LConn.Connected := True;
        LQ := TFDQuery.Create(nil);
        try
          LQ.Connection := LConn;
          var LTampRow := LLoaded;
          LTampRow.ScreenScopeKey := 'EDID:OTHER';
          LTampRow.RowSha256 := ComputeLeaseRowSha256(LTampRow);
          LQ.SQL.Text := 'UPDATE gui_calibration_leases SET screen_scope_key=:s, row_sha256=:h WHERE scope_key=:sk';
          LQ.ParamByName('s').AsString := 'EDID:OTHER';
          LQ.ParamByName('h').AsString := LTampRow.RowSha256;
          LQ.ParamByName('sk').AsString := LScope;
          LQ.ExecSQL;
        finally LQ.Free; end;
      finally LConn.Free; end;
      Assert.AreEqual(Ord(clsErrorFailClosed), Ord(LCal.TryLoadActiveLease(LScope, LLuid, LNow, LLoaded, LTomb, LErr)));
      Assert.AreEqual('LEASE_INTEGRITY_MISMATCH', LErr);

      LConn := TFDConnection.Create(nil);
      try
        LLink := TFDPhysSQLiteDriverLink.Create(LConn); LLink.DriverID := 'SQLite';
        LConn.DriverName := 'SQLite'; LConn.Params.Database := LCalDb;
        LConn.Params.Add('OpenMode=ReadWrite'); LConn.Params.Add('JournalMode=DELETE');
        LConn.Connected := True;
        LQ := TFDQuery.Create(nil);
        try
          LQ.Connection := LConn;
          var LOrigScope2 := MakeCalibrationScopeKey('cons1', 'prof1', 1, 'ok_btn', 'EDID:TEST');
          LQ.SQL.Text := 'UPDATE gui_calibration_leases SET scope_key=:nsk, screen_scope_key=''EDID:TEST'', row_sha256=:h WHERE scope_key=:sk';
          LQ.ParamByName('nsk').AsString := LOrigScope2 + '|TAMPER';
          LQ.ParamByName('h').AsString := LLease2.RowSha256;
          LQ.ParamByName('sk').AsString := LScope;
          LQ.ExecSQL;
        finally LQ.Free; end;
      finally LConn.Free; end;
      Assert.AreEqual(Ord(clsErrorFailClosed), Ord(LCal.TryLoadActiveLease(LScope + '|TAMPER', LLuid, LNow, LLoaded, LTomb, LErr)));
      Assert.AreEqual('LEASE_INTEGRITY_MISMATCH', LErr);
      LConn := TFDConnection.Create(nil);
      try
        LLink := TFDPhysSQLiteDriverLink.Create(LConn); LLink.DriverID := 'SQLite';
        LConn.DriverName := 'SQLite'; LConn.Params.Database := LCalDb;
        LConn.Params.Add('OpenMode=ReadWrite'); LConn.Params.Add('JournalMode=DELETE');
        LConn.Connected := True;
        LConn.ExecSQL('UPDATE gui_calibration_leases SET scope_key=''' + LScope + '''');
      finally LConn.Free; end;

      // R7-07: blank DbInstanceGuid or LeaseId on update (AExpectedRev > 0) must be rejected
      var LBlankGuid := LLease2;
      LBlankGuid.DbInstanceGuid := '';
      Assert.IsFalse(LCal.TrySaveLease(LBlankGuid, 1, LNow, LErr));
      Assert.AreEqual('CAS_DB_INSTANCE_MISMATCH', LErr);
      var LBlankLid := LLease2;
      LBlankLid.LeaseId := '';
      Assert.IsFalse(LCal.TrySaveLease(LBlankLid, 1, LNow, LErr));
      Assert.AreEqual('CAS_LEASE_ID_MISMATCH', LErr);
      Assert.AreEqual(clsActive, LCal.TryLoadActiveLease(LScope, LLuid, LNow, LLoaded, LTomb, LErr), LErr);
      Assert.AreEqual(Int64(1), LLoaded.LeaseRev);
      Assert.AreEqual(LLease2.LeaseId, LLoaded.LeaseId);
    finally
      LCal.Free;
    end;
  finally
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7c.Test_Wp7c_Locators_UniquenessAndZeroFullImageFallback;
var
  LProfile: TGuiProfileBundle;
  LCtrl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LFakeOcr: TFakeOcrItemsProvider;
  LLoc: TVisualMapLocator;
  LLocIntf: ILocatorStrategy;
  LPt, LCurPt: TPoint;
  LRect: TRect;
  LMsg, LReason: string;
  LCands: TArray<TRect>;
  LGuard: TWin32PreClickGuard;
  LSink: TWp7cFakeInputSink;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LDev: TWin32DesktopInputDevice;
  LState: TGuiDispatchState;
begin
  LProfile := Default(TGuiProfileBundle);
  LProfile.AbiMajor := 1;
  LProfile.AbiMinor := 1;
  LProfile.GeometryOrigin := ggoClientPhysicalPx;
  LEnv := Default(TGuiEnvFingerprint);
  LEnv.WindowRect := Rect(0, 0, 100, 100);
  LEnv.ClientScreenRectPx := Rect(0, 0, 100, 100);

  // 1. ColorMulti exact anchor point + 1x1 rect compatible with ValidateCursorBeforeLeftDown + ambiguous (>1 hit)
  LLoc := TVisualMapLocator.Create(nil, nil);
  LLocIntf := LLoc;
  try
    LLoc.SetSnapshotProvider(function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
      begin Result := MakeSolidBuf(40, 40, $00000000);
        SetBufPixel(Result, 5, 5, $00FF0000); SetBufPixel(Result, 15, 11, $0000FF00);
        SetBufPixel(Result, 25, 25, $00FF0000); SetBufPixel(Result, 35, 31, $0000FF00); end);
    LCtrl := Default(TGuiControlSpec);
    LCtrl.LocatorKind := glkVisualMap; LCtrl.VisualMatch := gvmColorMulti;
    LCtrl.ColorPointSpecText := '0,0,#FF0000,10 | 10,6,#00FF00,10';
    LCtrl.ExpectedRectRel := MakeRectRel(0, 0, 40, 40); LCtrl.LayoutTolerancePx := 0;
    Assert.AreEqual(gvAnchorAmbiguous, LLocIntf.Locate(LProfile, LCtrl, LEnv, LPt, LRect, LMsg));
    LCtrl.ExpectedRectRel := MakeRectRel(0, 0, 20, 20);
    Assert.AreEqual(gvOk, LLocIntf.Locate(LProfile, LCtrl, LEnv, LPt, LRect, LMsg), LMsg);
    Assert.AreEqual(5, LPt.X); Assert.AreEqual(5, LPt.Y);
    Assert.AreEqual(1, LRect.Width); Assert.AreEqual(1, LRect.Height);

    LGuard := Default(TWin32PreClickGuard);
    LGuard.FrameRootHwnd := HWND(200);
    LGuard.ClientScreenRectPx := LEnv.ClientScreenRectPx;
    LGuard.LocatedRectPx := LRect;
    LGuard.ClickPointPx := LPt;
    LGuard.Enforced := True;
    Assert.IsTrue(ValidateCursorBeforeLeftDown(Point(5, 5), HWND(200), LGuard, LReason), LReason);
    Assert.IsFalse(ValidateCursorBeforeLeftDown(Point(6, 5), HWND(200), LGuard, LReason));
    Assert.AreEqual('CURSOR_EXACT_POINT_MISMATCH', LReason);
    Assert.IsFalse(ValidateCursorBeforeLeftDown(Point(10, 8), HWND(200), LGuard, LReason));
    Assert.AreEqual('CURSOR_EXACT_POINT_MISMATCH', LReason);

    LSink := TWp7cFakeInputSink.Create;
    LSink.Bounds := Rect(-200, -200, 200, 200);
    LFocus := TWin32FocusGuard.Create(TWp7cFakeFocusBackend.Create);
    LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
    LDev := TWin32DesktopInputDevice.Create(LDriver, False);
    try
      LCurPt := LPt;
      LDriver.SetCursorProbe(
        function(out ACursorPt: TPoint; out APointRootHwnd: HWND): Boolean
        begin
          ACursorPt := LCurPt;
          APointRootHwnd := HWND(200);
          Result := True;
        end);
      Assert.AreEqual(Ord(gvOk), Ord(LDev.MoveAndLeftClickEx(LPt, 0, nil, HWND(200),
        LEnv.ClientScreenRectPx, LRect, LState)));
      Assert.AreEqual(Ord(gdsDispatched), Ord(LState));
      Assert.AreEqual(1, LSink.MouseDownCalls);
      LCurPt := Point(6, 5);
      Assert.AreEqual(Ord(gvUserInterrupted), Ord(LDev.MoveAndLeftClickEx(LPt, 0, nil, HWND(200),
        LEnv.ClientScreenRectPx, LRect, LState)));
      Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState));
      Assert.AreEqual(1, LSink.MouseDownCalls);
    finally
      LDev.Free;
      LDriver.Free;
      LFocus.Free;
    end;
  finally
    LLocIntf := nil;
    LLoc := nil;
  end;

  // 2. OcrLabel empty ROI rejected + duplicate label ambiguous
  LFakeOcr := TFakeOcrItemsProvider.Create;
  SetLength(LFakeOcr.Items, 2);
  LFakeOcr.Items[0].Text := 'Send'; LFakeOcr.Items[0].Bounds := Rect(1, 1, 20, 12);
  LFakeOcr.Items[1].Text := 'SEND'; LFakeOcr.Items[1].Bounds := Rect(1, 15, 20, 26);
  LLoc := TVisualMapLocator.Create(nil, LFakeOcr);
  LLocIntf := LLoc;
  try
    LLoc.SetSnapshotProvider(function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
      begin Result := MakeSolidBuf(40, 40, $00FFFFFF); end);
    LCtrl := Default(TGuiControlSpec);
    LCtrl.LocatorKind := glkVisualMap; LCtrl.VisualMatch := gvmOcrLabel;
    LCtrl.ExpectedLabels := ['Send'];
    LCtrl.ExpectedRectRel := MakeRectRel(0, 0, 0, 0);
    Assert.AreEqual(gvAnchorMismatch, LLocIntf.Locate(LProfile, LCtrl, LEnv, LPt, LRect, LMsg));
    LCtrl.ExpectedRectRel := MakeRectRel(0, 0, 30, 30);
    Assert.AreEqual(gvAnchorAmbiguous, LLocIntf.Locate(LProfile, LCtrl, LEnv, LPt, LRect, LMsg));
  finally
    LLocIntf := nil;
    LLoc := nil;
  end;

  // 3. UIA uniqueness helper + R8-08 fail-closed on incomplete enumeration
  LCands := [Rect(10, 10, 30, 30), Rect(50, 50, 70, 70)];
  Assert.AreEqual(gvAnchorAmbiguous, EvaluateUiaCandidateRects(LCands, Rect(0, 0, 100, 100), True, LRect));
  Assert.AreEqual(gvOk, EvaluateUiaCandidateRects(LCands, Rect(0, 0, 40, 40), True, LRect));
  Assert.AreEqual(10, LRect.Left);
  Assert.AreEqual(gvAnchorMismatch, EvaluateUiaCandidateRects(LCands, Rect(80, 80, 100, 100), True, LRect));
  var LUiaRects: TArray<TRect>;
  Assert.IsFalse(CollectUiaCandidateRects(S_OK, 2, 0,
    function(AIdx: Integer): TUiaElementSample
    begin
      Result := Default(TUiaElementSample);
      if AIdx = 0 then begin Result.ElementHr := E_FAIL; Result.HasElement := False; end
      else begin Result.ElementHr := S_OK; Result.HasElement := True; Result.RectHr := S_OK; Result.Bounds := Rect(10, 10, 30, 30); end;
    end, LUiaRects, LMsg));
  Assert.AreEqual('uia element enumeration incomplete', LMsg);
  Assert.IsFalse(CollectUiaCandidateRects(S_OK, 2, 0,
    function(AIdx: Integer): TUiaElementSample
    begin
      Result := Default(TUiaElementSample);
      Result.ElementHr := S_OK; Result.HasElement := True;
      if AIdx = 0 then Result.RectHr := E_FAIL
      else begin Result.RectHr := S_OK; Result.Bounds := Rect(10, 10, 30, 30); end;
    end, LUiaRects, LMsg));
  Assert.AreEqual('uia bounding rectangle query failed', LMsg);
  Assert.IsFalse(CollectUiaCandidateRects(S_OK, 1, 50000,
    function(AIdx: Integer): TUiaElementSample
    begin
      Result := Default(TUiaElementSample);
      Result.ElementHr := S_OK; Result.HasElement := True; Result.TypeHr := E_FAIL;
    end, LUiaRects, LMsg));
  Assert.AreEqual('uia control type query failed', LMsg);
  Assert.IsFalse(CollectUiaCandidateRects(E_FAIL, 1, 0,
    function(AIdx: Integer): TUiaElementSample begin Result := Default(TUiaElementSample); end, LUiaRects, LMsg));
  Assert.IsTrue(CollectUiaCandidateRects(S_OK, 1, 0,
    function(AIdx: Integer): TUiaElementSample
    begin
      Result := Default(TUiaElementSample);
      Result.ElementHr := S_OK; Result.HasElement := True; Result.RectHr := S_OK; Result.Bounds := Rect(10, 10, 30, 30);
    end, LUiaRects, LMsg), LMsg);
  Assert.AreEqual(gvOk, EvaluateUiaCandidateRects(LUiaRects, Rect(0, 0, 40, 40), True, LRect));
end;

procedure TTestDesktopWp7c.Test_Wp7c_OcrExpectedText_BindsActualMatchedLabel;
var
  LDir, LMsg: string;
  LStore: TGuiProfileStore;
  LDev: TFakeDevice;
  LOcr: TFakeOcrItemsProvider;
  LOcrIntf: IGuiOcrProvider;
  LVisLoc: TVisualMapLocator;
  LVisLocIntf: ILocatorStrategy;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LReq: TGuiActionRequest;
  LRes: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildWp7cOcrPack, LMsg)), LMsg);
    LDev := TFakeDevice.Create;
    LOcr := TFakeOcrItemsProvider.Create;
    LOcrIntf := LOcr;
    LVisLoc := TVisualMapLocator.Create(nil, LOcrIntf);
    LVisLocIntf := LVisLoc;
    LVisLoc.SetSnapshotProvider(function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
      begin Result := MakeSolidBuf(60, 60, $00FFFFFF); end);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkVisualMap, LVisLocIntf);
      LEnvNow := Default(TGuiEnvFingerprint);
      LEnvNow.WindowHandle := HWND(300);
      LEnvNow.FrameRootHwnd := HWND(300);
      LEnvNow.ForegroundHwnd := HWND(300);
      LEnvNow.WindowRect := Rect(0, 0, 60, 60);
      LEnvNow.OuterWindowRectPx := Rect(0, 0, 60, 60);
      LEnvNow.ClientScreenRectPx := Rect(0, 0, 60, 60);
      LEnvNow.VisibleFrameRectPx := Rect(0, 0, 60, 60);
      LEnvNow.ProcessExeName := 'wp7c-host.exe';
      LEnvNow.WindowClass := 'Wp7cHostWnd';
      LEnvNow.DpiScalePct := 100;
      LEnvNow.MonitorDpiPct := 100;
      LEnvNow.ScreenScopeKey := 'mon-ocr';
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

      // (a) ExpectedLabels=['Confirm','Cancel'], request='Confirm', OCR sees ONLY 'Cancel' -> reject, 0 clicks
      SetLength(LOcr.Items, 1);
      LOcr.Items[0].Text := 'Cancel';
      LOcr.Items[0].Bounds := Rect(2, 2, 28, 18);
      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r6-05-miss';
      LReq.ProfileKey := 'prof.wp7c.ocr';
      LReq.ControlKey := 'c-read';
      LReq.OcrExpectedText := 'Confirm';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvAnchorMismatch), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      // (b) Both labels visible, request='Confirm' -> clicks 'Confirm' center (15, 28)
      SetLength(LOcr.Items, 2);
      LOcr.Items[0].Text := 'Cancel';
      LOcr.Items[0].Bounds := Rect(2, 2, 28, 18);
      LOcr.Items[1].Text := 'Confirm';
      LOcr.Items[1].Bounds := Rect(2, 20, 28, 36);
      LReq.ActionId := 'r6-05-hit';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(1, LDev.ClickCount);
      Assert.AreEqual(15, LDev.LastPoint.X);
      Assert.AreEqual(28, LDev.LastPoint.Y);

      // (c) Commit human_confirm: OCR swaps 'Confirm' -> 'Cancel' at identical rect during confirm -> reject, 0 new clicks
      SetLength(LOcr.Items, 1);
      LOcr.Items[0].Text := 'Confirm';
      LOcr.Items[0].Bounds := Rect(2, 20, 28, 36);
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LOcr.Items[0].Text := 'Cancel';
          Result := True;
        end);
      LReq.ActionId := 'r6-05-hc';
      LReq.ControlKey := 'c-hc';
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(1, LDev.ClickCount);

      // R7-01: OCR request text and matched label are bound into ScopeHashV2 / EHAI preview binding
      var LFrame: TIcsPreviewEnvFrame;
      var LNow: TDateTime := TTimeZone.Local.ToUniversalTime(Now);
      SetLength(LOcr.Items, 2);
      LOcr.Items[0].Text := 'Confirm'; LOcr.Items[0].Bounds := Rect(2, 20, 28, 36);
      LOcr.Items[1].Text := 'Cancel'; LOcr.Items[1].Bounds := Rect(2, 20, 28, 36);
      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r7-01-tok'; LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-tok';
      LReq.OcrExpectedText := 'Confirm';
      Assert.IsTrue(LEngine.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);
      LReq.HasGrant := True; LReq.Grant.ActionId := 'r7-01-tok'; LReq.Grant.ProfileKey := 'prof.wp7c.ocr';
      LReq.Grant.Generation := 1; LReq.Grant.ControlKey := 'c-tok'; LReq.Grant.Nonce := 'n-r7-1';
      LReq.Grant.ExpiresAtUtc := IncHour(LNow, 1); LReq.Grant.GrantSchemaVer := 2;
      LReq.Grant.ScopeHash := Copy(LFrame.ContextBinding.InputRevision, Length('gui_scope_v2:') + 1, 200);
      LReq.OcrExpectedText := 'Cancel';
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvCommitGrantInvalid), Ord(LRes.Verdict));
      Assert.AreEqual(1, LDev.ClickCount);

      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r7-01-del'; LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-del';
      LReq.OcrExpectedText := 'Confirm';
      Assert.IsTrue(LEngine.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);
      var LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LEngine.SetDestructiveConfirmCallback(function(const AR: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin Result := True; end);
      LReq.OcrExpectedText := 'Cancel';
      LRes := LEngine.ExecuteDestructive(LReq, LHuman);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(1, LDev.ClickCount);

      SetLength(LOcr.Items, 1);
      LOcr.Items[0].Text := 'Confirm'; LOcr.Items[0].Bounds := Rect(2, 20, 28, 36);
      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r7-01-hit'; LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-tok';
      Assert.IsTrue(LEngine.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);
      LReq.HasGrant := True; LReq.Grant.ActionId := 'r7-01-hit'; LReq.Grant.ProfileKey := 'prof.wp7c.ocr';
      LReq.Grant.Generation := 1; LReq.Grant.ControlKey := 'c-tok'; LReq.Grant.Nonce := 'n-r7-2';
      LReq.Grant.ExpiresAtUtc := IncHour(LNow, 1); LReq.Grant.GrantSchemaVer := 2;
      LReq.Grant.ScopeHash := Copy(LFrame.ContextBinding.InputRevision, Length('gui_scope_v2:') + 1, 200);
      LOcr.Items[0].Text := 'Cancel';
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvCommitGrantInvalid), Ord(LRes.Verdict));
      Assert.AreEqual(1, LDev.ClickCount);

      // R7-02: Locator without IOcrMatchLabelReporter fails closed; GuardedVisualMapLocator forwards proof
      var LGuarded: ILocatorStrategy := TGuardedVisualMapLocator.Create(LVisLocIntf, nil);
      LEngine.RegisterLocator(glkVisualMap, LGuarded);
      LOcr.Items[0].Text := 'Confirm';
      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r7-02-g-ok'; LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-read';
      LReq.OcrExpectedText := 'Confirm';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(2, LDev.ClickCount);
      LOcr.Items[0].Text := 'Cancel';
      LReq.ActionId := 'r7-02-g-miss';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvAnchorMismatch), Ord(LRes.Verdict));
      Assert.AreEqual(2, LDev.ClickCount);

      LStore.ResetCircuit('prof.wp7c.ocr', 1, 'c-read');
      var LNoProof: ILocatorStrategy := TFakeLocator.Create(glkVisualMap);
      (LNoProof as TFakeLocator).Point := Point(15, 28);
      (LNoProof as TFakeLocator).Rect := Rect(2, 20, 28, 36);
      LEngine.RegisterLocator(glkVisualMap, LNoProof);
      LReq.ActionId := 'r7-02-bare';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvAnchorMismatch), Ord(LRes.Verdict));
      Assert.AreEqual(2, LDev.ClickCount);
      LStore.ResetCircuit('prof.wp7c.ocr', 1, 'c-read');
      var LGuardedNoProof: ILocatorStrategy := TGuardedVisualMapLocator.Create(LNoProof, nil);
      LEngine.RegisterLocator(glkVisualMap, LGuardedNoProof);
      LReq.ActionId := 'r7-02-guarded-bare';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvAnchorMismatch), Ord(LRes.Verdict));
      Assert.AreEqual(2, LDev.ClickCount);

      // R8-01: Empty OcrExpectedText freezes matched OCR label across confirm callback (c-hc & c-del)
      // and rejects bare locator lacking IOcrMatchLabelReporter proof.
      LStore.ResetCircuit('prof.wp7c.ocr', 1, 'c-read');
      LEngine.RegisterLocator(glkVisualMap, LNoProof);
      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r8-01-empty-bare'; LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-read';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvAnchorMismatch), Ord(LRes.Verdict));
      Assert.AreEqual(2, LDev.ClickCount);

      LEngine.RegisterLocator(glkVisualMap, LVisLocIntf);
      SetLength(LOcr.Items, 1);
      LOcr.Items[0].Text := 'Confirm'; LOcr.Items[0].Bounds := Rect(2, 20, 28, 36);
      LEngine.SetConfirmCallback(function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin LOcr.Items[0].Text := 'Cancel'; Result := True; end);
      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r8-01-hc-swap'; LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-hc';
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(2, LDev.ClickCount);

      LOcr.Items[0].Text := 'Confirm';
      LEngine.SetConfirmCallback(function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin Result := True; end);
      LReq.ActionId := 'r8-01-hc-ok';
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(3, LDev.ClickCount);

      LOcr.Items[0].Text := 'Confirm';
      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r8-01-del-swap'; LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-del';
      Assert.IsTrue(LEngine.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LEngine.SetDestructiveConfirmCallback(function(const AR: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin LOcr.Items[0].Text := 'Cancel'; Result := True; end);
      LRes := LEngine.ExecuteDestructive(LReq, LHuman);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(3, LDev.ClickCount);

      // R8-03: V2 cross-call Grant & EHAI drift when FBoundLease=nil and legacy ComputeHash stays unchanged.
      var LBaseEnv := LEnvNow;
      LBaseEnv.ForegroundHwnd := 0;
      var LV1Hash := LBaseEnv.ComputeHash;
      var LMIdx: Integer;
      for LMIdx := 0 to 6 do
      begin
        LEnvNow := LBaseEnv;
        LOcr.Items[0].Text := 'Confirm';
        LReq := Default(TGuiActionRequest);
        LReq.ActionId := 'r8-03-tok-' + IntToStr(LMIdx); LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-tok';
        LReq.OcrExpectedText := 'Confirm';
        Assert.IsTrue(LEngine.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);
        LReq.HasGrant := True; LReq.Grant.ActionId := LReq.ActionId; LReq.Grant.ProfileKey := 'prof.wp7c.ocr';
        LReq.Grant.Generation := 1; LReq.Grant.ControlKey := 'c-tok'; LReq.Grant.Nonce := 'n-r8-' + IntToStr(LMIdx);
        LReq.Grant.ExpiresAtUtc := IncHour(LNow, 1); LReq.Grant.GrantSchemaVer := 2;
        LReq.Grant.ScopeHash := Copy(LFrame.ContextBinding.InputRevision, Length('gui_scope_v2:') + 1, 200);
        case LMIdx of
          1: LEnvNow.FrameRootHwnd := HWND(301);
          2: LEnvNow.GeometryHwnd := HWND(302);
          3: LEnvNow.MonitorDpiPct := 150;
          4: LEnvNow.OuterWindowRectPx := Rect(1, 0, 61, 60);
          5: LEnvNow.ClientScreenRectPx := Rect(1, 0, 61, 60);
          6: LEnvNow.VisibleFrameRectPx := Rect(1, 0, 61, 60);
        end;
        Assert.AreEqual(LV1Hash, LEnvNow.ComputeHash, 'legacy V1 hash must remain unchanged for case ' + IntToStr(LMIdx));
        LRes := LEngine.CommitClick(LReq);
        if LMIdx = 0 then
        begin Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message); Assert.AreEqual(4, LDev.ClickCount); end
        else
        begin Assert.AreEqual(Ord(gvCommitGrantInvalid), Ord(LRes.Verdict), 'grant case ' + IntToStr(LMIdx)); Assert.AreEqual(4, LDev.ClickCount); end;
      end;
      LEnvNow := LBaseEnv;
      for LMIdx := 0 to 6 do
      begin
        LEnvNow := LBaseEnv;
        LOcr.Items[0].Text := 'Confirm';
        LReq := Default(TGuiActionRequest);
        LReq.ActionId := 'r8-03-del-' + IntToStr(LMIdx); LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-del';
        LReq.OcrExpectedText := 'Confirm';
        Assert.IsTrue(LEngine.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);
        LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
          .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
        LEngine.SetDestructiveConfirmCallback(function(const AR: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
          begin Result := True; end);
        case LMIdx of
          1: LEnvNow.FrameRootHwnd := HWND(301);
          2: LEnvNow.GeometryHwnd := HWND(302);
          3: LEnvNow.MonitorDpiPct := 150;
          4: LEnvNow.OuterWindowRectPx := Rect(1, 0, 61, 60);
          5: LEnvNow.ClientScreenRectPx := Rect(1, 0, 61, 60);
          6: LEnvNow.VisibleFrameRectPx := Rect(1, 0, 61, 60);
        end;
        LRes := LEngine.ExecuteDestructive(LReq, LHuman);
        if LMIdx = 0 then
        begin Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message); Assert.AreEqual(5, LDev.ClickCount); end
        else
        begin Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict), 'ehai case ' + IntToStr(LMIdx)); Assert.AreEqual(5, LDev.ClickCount); end;
      end;
    finally
      LEngine.Free;
      LVisLocIntf := nil;
      LVisLoc := nil;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7c.Test_Wp7c_ColorMulti_FullEngineLayoutAndPreClickGuard;
var
  LDir, LMsg: string;
  LStore: TGuiProfileStore;
  LSink: TWp7cFakeInputSink;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LDev: TWin32DesktopInputDevice;
  LVisLoc: TVisualMapLocator;
  LVisLocIntf: ILocatorStrategy;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LReq: TGuiActionRequest;
  LRes: TGuiActionResult;
  LCurPt: TPoint;
  LColX, LColY: Integer;
begin
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildWp7cOcrPack, LMsg)), LMsg);
    LSink := TWp7cFakeInputSink.Create;
    LSink.Bounds := Rect(-200, -200, 200, 200);
    LFocus := TWin32FocusGuard.Create(TWp7cFakeFocusBackend.Create);
    LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
    LDev := TWin32DesktopInputDevice.Create(LDriver, False);
    LVisLoc := TVisualMapLocator.Create(nil, nil);
    LVisLocIntf := LVisLoc;
    LColX := 5; LColY := 5;
    LVisLoc.SetSnapshotProvider(function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
      begin Result := MakeSolidBuf(60, 60, $00000000);
        SetBufPixel(Result, LColX, LColY, $00FF0000);
        SetBufPixel(Result, LColX + 10, LColY + 6, $0000FF00); end);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkVisualMap, LVisLocIntf);
      LEnvNow := Default(TGuiEnvFingerprint);
      LEnvNow.WindowHandle := HWND(400); LEnvNow.FrameRootHwnd := HWND(400); LEnvNow.ForegroundHwnd := HWND(400);
      LEnvNow.WindowRect := Rect(0, 0, 60, 60); LEnvNow.OuterWindowRectPx := Rect(0, 0, 60, 60);
      LEnvNow.ClientScreenRectPx := Rect(0, 0, 60, 60); LEnvNow.VisibleFrameRectPx := Rect(0, 0, 60, 60);
      LEnvNow.ProcessExeName := 'wp7c-host.exe'; LEnvNow.WindowClass := 'Wp7cHostWnd';
      LEnvNow.DpiScalePct := 100; LEnvNow.MonitorDpiPct := 100; LEnvNow.ScreenScopeKey := 'mon-col';
      LEngine.SetEnvProvider(function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin AEnv := LEnvNow; AMsg := ''; Result := gvOk; end);
      LDriver.SetCursorProbe(function(out ACursorPt: TPoint; out APointRootHwnd: HWND): Boolean
        begin ACursorPt := LCurPt; APointRootHwnd := HWND(400); Result := True; end);

      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r7-06-ok'; LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-color';
      LCurPt := Point(5, 5);
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(Ord(gdsDispatched), Ord(LRes.DispatchState));
      Assert.AreEqual(1, LSink.MouseDownCalls);

      LCurPt := Point(10, 8); LReq.ActionId := 'r7-06-center';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvUserInterrupted), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsNotDispatched), Ord(LRes.DispatchState));
      Assert.AreEqual(1, LSink.MouseDownCalls);

      LCurPt := Point(6, 5); LReq.ActionId := 'r7-06-off';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvUserInterrupted), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsNotDispatched), Ord(LRes.DispatchState));
      Assert.AreEqual(1, LSink.MouseDownCalls);

      LColX := 7; LColY := 5; LCurPt := Point(7, 5); LReq.ActionId := 'r7-06-drift';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvLayoutDrifted), Ord(LRes.Verdict));
      Assert.AreEqual(1, LSink.MouseDownCalls);

      // R8-06: Wide ROI (0,0,20,20) fails at tol=0 (dy=-2), passes at tol=2;
      // negative odd-width origin (-100,-100) computes exact zero drift via FloorDiv2.
      LColX := 5; LColY := 5; LCurPt := Point(5, 5);
      LReq.ActionId := 'r8-06-wide-t0'; LReq.ControlKey := 'c-color-wide';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvLayoutDrifted), Ord(LRes.Verdict));
      Assert.IsTrue(LRes.Message.Contains('dy=-2'), LRes.Message);
      Assert.AreEqual(1, LSink.MouseDownCalls);

      LReq.ActionId := 'r8-06-wide-t2'; LReq.ControlKey := 'c-color-wide-t2';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(2, LSink.MouseDownCalls);

      LVisLoc.SetSnapshotProvider(function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
        begin
          Result := MakeSolidBuf(60, 60, $00000000);
          Result.OriginX := -100; Result.OriginY := -100;
          SetBufPixel(Result, 5, 5, $00FF0000);
          SetBufPixel(Result, 15, 11, $0000FF00);
        end);
      LEnvNow.WindowRect := Rect(-100, -100, -40, -40);
      LEnvNow.OuterWindowRectPx := Rect(-100, -100, -40, -40);
      LEnvNow.ClientScreenRectPx := Rect(-100, -100, -40, -40);
      LEnvNow.VisibleFrameRectPx := Rect(-100, -100, -40, -40);
      LCurPt := Point(-95, -95);
      LReq.ActionId := 'r8-06-neg-odd'; LReq.ControlKey := 'c-color';
      LRes := LEngine.ReadOnlyClick(LReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(3, LSink.MouseDownCalls);
    finally
      LEngine.Free;
      LVisLocIntf := nil; LVisLoc := nil;
      LDriver.Free; LFocus.Free;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7c.Test_Wp7c_BoundLease_EnvTargetMatchAndUnfrozenReentry;
var
  LDir, LMsg: string;
  LStore: TGuiProfileStore;
  LSpy: TWp7cSpyDevice;
  LSpyIntf: IDesktopInputDevice;
  LOcr: TFakeOcrItemsProvider;
  LOcrIntf: IGuiOcrProvider;
  LVisLoc: TVisualMapLocator;
  LVisLocIntf: ILocatorStrategy;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LLeaseObj: TWp7cFakeBoundLease;
  LLease: IBoundWindowLease;
  LFrame: TIcsPreviewEnvFrame;
  LReq: TGuiActionRequest;
  LRes: TGuiActionResult;
  LTrackWarn: Boolean;
begin
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildWp7cOcrPack, LMsg)), LMsg);
    LSpy := TWp7cSpyDevice.Create; LSpyIntf := LSpy;
    LOcr := TFakeOcrItemsProvider.Create; LOcrIntf := LOcr;
    SetLength(LOcr.Items, 1);
    LOcr.Items[0].Text := 'Confirm'; LOcr.Items[0].Bounds := Rect(2, 20, 28, 36);
    LVisLoc := TVisualMapLocator.Create(nil, LOcrIntf); LVisLocIntf := LVisLoc;
    LVisLoc.SetSnapshotProvider(function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
      begin Result := MakeSolidBuf(60, 60, $00FFFFFF); end);
    LLeaseObj := TWp7cFakeBoundLease.Create('guid-r7-04', 1, HWND(200)); LLease := LLeaseObj;
    LEngine := TGuiActionEngine.Create(LStore, LSpyIntf);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkVisualMap, LVisLocIntf);
      LEngine.SetPostVerifyHook(function(const AB: TGuiProfileBundle; const AC: TGuiControlSpec;
        const AE: TGuiEnvFingerprint; const APt: TPoint; out AM: string): TGuiGateVerdict
        begin AM := 'ok'; Result := gvOk; end);
      LEngine.SetConfirmCallback(function(const AR: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin Result := True; end);
      LEngine.SetDestructiveConfirmCallback(function(const AR: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin Result := True; end);
      LEnvNow := Default(TGuiEnvFingerprint);
      LEnvNow.WindowHandle := HWND(999); LEnvNow.FrameRootHwnd := HWND(999); LEnvNow.ForegroundHwnd := HWND(999);
      LEnvNow.WindowRect := Rect(0, 0, 60, 60); LEnvNow.OuterWindowRectPx := Rect(0, 0, 60, 60);
      LEnvNow.ClientScreenRectPx := Rect(0, 0, 60, 60); LEnvNow.VisibleFrameRectPx := Rect(0, 0, 60, 60);
      LEnvNow.ProcessExeName := 'wp7c-host.exe'; LEnvNow.WindowClass := 'Wp7cHostWnd';
      LEnvNow.DpiScalePct := 100; LEnvNow.MonitorDpiPct := 100; LEnvNow.ScreenScopeKey := 'mon-ocr';
      LEngine.SetEnvProvider(function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin AEnv := LEnvNow; AMsg := ''; Result := gvOk; end);

      // R7-04: EnvProvider returning HWND(999) while lease binds HWND(200) must fail closed on both paths
      LEngine.SetBoundWindowLease(LLease);
      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'r7-04-c'; LReq.ProfileKey := 'prof.wp7c.ocr'; LReq.ControlKey := 'c-hc';
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvWindowNotFound), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSpy.ClickCount); Assert.AreEqual(0, LSpy.BindCount);
      LReq.ActionId := 'r7-04-d'; LReq.ControlKey := 'c-del';
      var LBind := TEhaiContextBinding.CreateVersioned('desktop', 'r7-04-d', 'prof.wp7c.ocr', 'c-del', 'wp7c-host.exe', 'desktop.w4b', 'gui_scope_v2:x', 1);
      var LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LBind, 0, esHuman).WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LRes := LEngine.ExecuteDestructive(LReq, LHuman);
      Assert.AreEqual(Ord(gvWindowNotFound), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSpy.ClickCount); Assert.AreEqual(0, LSpy.BindCount);

      // R7-05a: CaptureEnvFromBoundLease unbinds inside Verify returning True -> no AV, gvContextChangedAfterConfirm
      LEngine.SetEnvProvider(nil);
      LLeaseObj.OnVerify := procedure begin LEngine.SetBoundWindowLease(nil); end;
      LReq.ActionId := 'r7-05-env'; LReq.ControlKey := 'c-hc';
      LRes := LEngine.CommitClick(LReq);
      LLeaseObj.OnVerify := nil;
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSpy.ClickCount);

      // R7-05b: ProbeAndHoverStep starting with nil lease catches nil->non-nil bind during BindTargetWindow
      LEngine.SetBoundWindowLease(nil);
      LEngine.SetEnvProvider(function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin AEnv := LEnvNow; AMsg := ''; Result := gvOk; end);
      LSpy.OnBind := procedure begin LEngine.SetBoundWindowLease(LLease); end;
      LReq.ActionId := 'r7-05-hover'; LReq.ControlKey := 'c-read';
      Assert.IsFalse(LEngine.ProbeAndHoverStep(LReq, LFrame, LRes, LTrackWarn));
      LSpy.OnBind := nil;
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSpy.HoverCount);

      // R8-02 (CLI): Child panel GeometryHwnd mismatch rejected across CommitClick, ExecuteDestructive, Hover, and pre-click guard.
      var LChildLease: IBoundWindowLease := TWp7cFakeBoundLease.Create('guid-r8-02', 5, HWND(200), HWND(201));
      LEngine.SetBoundWindowLease(LChildLease);
      LEnvNow.WindowHandle := HWND(200); LEnvNow.FrameRootHwnd := HWND(200); LEnvNow.ForegroundHwnd := HWND(200);
      LEnvNow.GeometryHwnd := HWND(202);
      LEngine.SetEnvProvider(function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin AEnv := LEnvNow; AMsg := ''; Result := gvOk; end);
      LReq.ActionId := 'r8-02-c'; LReq.ControlKey := 'c-hc';
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvWindowNotFound), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSpy.ClickCount);
      LReq.ActionId := 'r8-02-d'; LReq.ControlKey := 'c-del';
      LBind := TEhaiContextBinding.CreateVersioned('desktop', 'r8-02-d', 'prof.wp7c.ocr', 'c-del', 'wp7c-host.exe', 'desktop.w4b', 'gui_scope_v2:x', 1);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LBind, 0, esHuman).WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LRes := LEngine.ExecuteDestructive(LReq, LHuman);
      Assert.AreEqual(Ord(gvWindowNotFound), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSpy.ClickCount);
      LReq.ActionId := 'r8-02-h'; LReq.ControlKey := 'c-read';
      Assert.IsFalse(LEngine.ProbeAndHoverStep(LReq, LFrame, LRes, LTrackWarn));
      Assert.AreEqual(Ord(gvWindowNotFound), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSpy.HoverCount);

      LEnvNow.GeometryHwnd := HWND(0);
      LReq.ActionId := 'r8-02-c0'; LReq.ControlKey := 'c-hc';
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvWindowNotFound), Ord(LRes.Verdict));

      var LSink2 := TWp7cFakeInputSink.Create; LSink2.Bounds := Rect(0, 0, 200, 200);
      var LFocus2 := TWin32FocusGuard.Create(TWp7cFakeFocusBackend.Create);
      var LIme2: IWin32ImeGuard := TWp7cNoOpImeGuard.Create;
      var LDriver2 := TWin32InputDriver.Create(LSink2, LFocus2, LIme2, nil);
      var LDev2 := TWin32DesktopInputDevice.Create(LDriver2, False);
      var LHitHwnd: HWND := HWND(202);
      try
        LDev2.BindTargetWindow(HWND(200));
        LDev2.BindGeometryWindow(HWND(201));
        LDriver2.SetCursorWindowProbe(function(out ACursorPt: TPoint; out AHit, ARoot: HWND): Boolean
          begin ACursorPt := Point(20, 20); AHit := LHitHwnd; ARoot := HWND(200); Result := True; end);
        var LState2: TGuiDispatchState;
        Assert.AreEqual(Ord(gvUserInterrupted), Ord(LDev2.MoveAndLeftClickEx(Point(20, 20), 0, nil,
          HWND(200), Rect(0, 0, 60, 60), Rect(10, 10, 30, 30), LState2)));
        Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState2));
        Assert.AreEqual(0, LSink2.MouseDownCalls);
        LHitHwnd := HWND(201);
        Assert.AreEqual(Ord(gvOk), Ord(LDev2.MoveAndLeftClickEx(Point(20, 20), 0, nil,
          HWND(200), Rect(0, 0, 60, 60), Rect(10, 10, 30, 30), LState2)));
        Assert.AreEqual(1, LSink2.MouseDownCalls);

        // R9-02 & R10-01 & R10-11 (pure headless CLI): zero TForm, zero real Win32 IME
        var LClipSpy := TWp7cFakeClipGuard.Create;
        var LProbeCalls := 0;
        LDriver2.SetKeyFocusProbe(function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
          begin AFocusHwnd := HWND(200); Result := True; end);
        Assert.AreEqual(Ord(gvWindowOccluded), Ord(LDev2.SendUnicodeText('abc')));
        Assert.AreEqual('FOCUS_CONTROL_OUTSIDE_GEOMETRY', LDriver2.LastError);
        Assert.AreEqual(Ord(gvWindowOccluded), Ord(LDev2.PasteWithGuard('abc', LClipSpy, 0)));
        Assert.AreEqual('FOCUS_CONTROL_OUTSIDE_GEOMETRY', LDriver2.LastError);
        Assert.AreEqual(0, LClipSpy.SetCalls);

        // R10-01: re-entrant binding mutation during final focus probe rejects Unicode, Shortcut, and Paste
        LDriver2.SetKeyFocusProbe(function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
          begin
            Inc(LProbeCalls);
            if LProbeCalls = 2 then LDriver2.BindGeometryWindow(HWND(202));
            AFocusHwnd := HWND(200); Result := True;
          end);
        LDev2.BindTargetWindow(HWND(200)); LProbeCalls := 0;
        Assert.AreEqual(Ord(gvWindowOccluded), Ord(LDev2.SendUnicodeText('abc')));
        Assert.AreEqual('TARGET_CHANGED_DURING_PREP', LDriver2.LastError);
        LDev2.BindTargetWindow(HWND(200)); LProbeCalls := 0;
        Assert.AreEqual(Ord(gvWindowOccluded), Ord(LDev2.SendShortcut([VK_CONTROL], Ord('C'))));
        Assert.AreEqual('TARGET_CHANGED_DURING_PREP', LDriver2.LastError);
        LDev2.BindTargetWindow(HWND(200)); LProbeCalls := 0;
        Assert.AreEqual(Ord(gvWindowOccluded), Ord(LDev2.PasteWithGuard('abc', LClipSpy, 0)));
        Assert.AreEqual('TARGET_CHANGED_DURING_PREP', LDriver2.LastError);
        Assert.AreEqual(0, LClipSpy.SetCalls);

        // Pure headless positive path (with TWp7cNoOpImeGuard)
        LDriver2.SetKeyFocusProbe(function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
          begin AFocusHwnd := HWND(200); Result := True; end);
        LDev2.BindTargetWindow(HWND(200));
        Assert.AreEqual(Ord(gvOk), Ord(LDev2.SendUnicodeText('abc')));
      finally
        LDev2.Free; LDriver2.Free; LFocus2.Free;
      end;

      // R9-07 (CLI): ProbeAndHoverStep rejects out-of-bounds located point (0 hover moves)
      var LOobLoc := TWp7cFixedLocator.Create;
      LOobLoc.Pt := Point(120, 120); LOobLoc.Bounds := Rect(0, 0, 20, 20);
      LEngine.RegisterLocator(glkVisualMap, LOobLoc);
      LEnvNow.GeometryHwnd := HWND(201);
      LEnvNow.ClientScreenRectPx := Rect(0, 0, 60, 60);
      LEngine.SetEnvProvider(function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin AEnv := LEnvNow; AMsg := ''; Result := gvOk; end);
      LSpy.HoverCount := 0;
      LReq.ActionId := 'r9-07-oob'; LReq.ControlKey := 'c-color-wide';
      Assert.IsFalse(LEngine.ProbeAndHoverStep(LReq, LFrame, LRes, LTrackWarn));
      Assert.AreEqual(Ord(gvGeometryOutOfBounds), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSpy.HoverCount);
    finally
      LEngine.Free;
      LVisLocIntf := nil; LVisLoc := nil;
      LSpyIntf := nil;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;
end;

procedure TWp7cFakeClipGuard.Save; begin end;
procedure TWp7cFakeClipGuard.SetContent(const Text: string); begin Inc(SetCalls); end;
procedure TWp7cFakeClipGuard.SetContentBytes(const Fmt: Integer; const Data: TBytes); begin Inc(SetCalls); end;
procedure TWp7cFakeClipGuard.DoPaste; begin end;
procedure TWp7cFakeClipGuard.Restore; begin end;
function TWp7cFakeClipGuard.GetOriginalContent: string; begin Result := ''; end;
function TWp7cFakeClipGuard.IsSaved: Boolean; begin Result := True; end;
function TWp7cNoOpImeGuard.ProbeSnapshot(ATargetHwnd: HWND): TWin32ImeSnapshot; begin Result := Default(TWin32ImeSnapshot); end;
function TWp7cNoOpImeGuard.IsComposing(ATargetHwnd: HWND): Boolean; begin Result := False; end;
function TWp7cNoOpImeGuard.TrySuspendForDirectInput(ATargetHwnd: HWND; AAbortIfComposing: Boolean; out ASnapshot: TWin32ImeSnapshot; out AError: string): Boolean; begin ASnapshot := Default(TWin32ImeSnapshot); AError := ''; Result := True; end;
procedure TWp7cNoOpImeGuard.Restore(const ASnapshot: TWin32ImeSnapshot); begin end;
function TWp7cFixedLocator.GetKind: TGuiLocatorKind; begin Result := glkVisualMap; end;
function TWp7cFixedLocator.Locate(const AProfile: TGuiProfileBundle; const AControl: TGuiControlSpec;
  const AEnv: TGuiEnvFingerprint; out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
begin APoint := Pt; ARect := Bounds; AMessage := ''; Result := gvOk; end;

procedure TTestDesktopWp7c.Test_Wp7c_R9_LeaseIdentityUniqUiaCondAndKeyFocus;
var
  LDir, LCalDb, LConsDb, LSharedDb, LGuid, LLuid, LErr, LScopeA, LScopeB, LMsg: string;
  LStore: TGuiProfileStore;
  LCal: TGuiCalibrationStore;
  LLease, LLoaded: TGuiCalibrationLease;
  LNow: TDateTime;
  LTomb: Int64;
  LConn: TFDConnection; LLink: TFDPhysSQLiteDriverLink;
  LCtrl: TGuiControlSpec;
  LComb: IUIAutomationCondition;
  LPropSeq, LAndSeq: Integer;
begin
  LDir := TPath.Combine(TPath.GetTempPath, 'wp7c-r9-' + LowerCase(StringReplace(TGUID.NewGuid.ToString, '-', '', [rfReplaceAll])));
  TDirectory.CreateDirectory(LDir);
  try
    LCalDb := TPath.Combine(LDir, 'cal.db'); LConsDb := TPath.Combine(LDir, 'cons.db'); LSharedDb := TPath.Combine(LDir, 'shared.db');
    LStore := TGuiProfileStore.Create(LSharedDb, LConsDb);
    try LStore.EnsureSchemas; finally LStore.Free; end;
    LCal := TGuiCalibrationStore.Create(LCalDb, LConsDb);
    try
      LCal.EnsureSchema; Assert.IsTrue(LCal.GetDbInstanceGuid(LGuid));
      LLuid := GetNormalizedLogonLuidHex; LNow := TTimeZone.Local.ToUniversalTime(Now);
      LScopeA := MakeCalibrationScopeKey('c1', 'p1', 1, 'k1', 'EDID:A');
      LScopeB := MakeCalibrationScopeKey('c1', 'p1', 1, 'k2', 'EDID:A');
      LLease := Default(TGuiCalibrationLease);
      LLease.DbInstanceGuid := LGuid; LLease.LeaseId := 'lid-r9-1'; LLease.ConsumerId := 'c1'; LLease.ProfileKey := 'p1';
      LLease.ProfileGeneration := 0; LLease.ControlKey := 'k1'; LLease.ScreenScopeKey := 'EDID:A';
      LLease.ScopeKey := MakeCalibrationScopeKey('c1', 'p1', 0, 'k1', 'EDID:A');
      LLease.BaseClientW := 800; LLease.BaseClientH := 600; LLease.LeaseMode := clmLogonSession;
      LLease.LogonLuidHex := LLuid; LLease.ExpiresAtUtc := IncHour(LNow, 6); LLease.State := 'active';
      // R9-05: TrySaveLease rejects ProfileGeneration <= 0
      Assert.IsFalse(LCal.TrySaveLease(LLease, 0, LNow, LErr)); Assert.AreEqual('SCOPE_KEY_MISMATCH', LErr);
      LLease.ProfileGeneration := -1; LLease.ScopeKey := MakeCalibrationScopeKey('c1', 'p1', -1, 'k1', 'EDID:A');
      Assert.IsFalse(LCal.TrySaveLease(LLease, 0, LNow, LErr)); Assert.AreEqual('SCOPE_KEY_MISMATCH', LErr);
      // R10-06: Whitespace-only LeaseId rejected; blank LeaseId auto-generates GUID loadable immediately
      LLease.ProfileGeneration := 1; LLease.ScopeKey := LScopeA;
      var LWsLease := LLease; LWsLease.LeaseId := '   ';
      Assert.IsFalse(LCal.TrySaveLease(LWsLease, 0, LNow, LErr)); Assert.AreEqual('LEASE_ID_INVALID', LErr);
      var LAutoLease := LLease; LAutoLease.LeaseId := ''; LAutoLease.ControlKey := 'k-auto';
      LAutoLease.ScopeKey := MakeCalibrationScopeKey('c1', 'p1', 1, 'k-auto', 'EDID:A');
      Assert.IsTrue(LCal.TrySaveLease(LAutoLease, 0, LNow, LErr), LErr);
      Assert.IsTrue(Trim(LAutoLease.LeaseId) <> '');
      Assert.AreEqual(Ord(clsActive), Ord(LCal.TryLoadActiveLease(LAutoLease.ScopeKey, LLuid, LNow, LLoaded, LTomb, LErr)), LErr);
      Assert.AreEqual(LAutoLease.LeaseId, LLoaded.LeaseId);
      // Save valid row A, then verify R9-06 cross-scope lease_id conflict rejected
      Assert.IsTrue(LCal.TrySaveLease(LLease, 0, LNow, LErr), LErr);
      var LConflict := LLease; LConflict.DbInstanceGuid := LGuid; LConflict.ControlKey := 'k2'; LConflict.ScopeKey := LScopeB;
      Assert.IsFalse(LCal.TrySaveLease(LConflict, 0, LNow, LErr)); Assert.AreEqual('CAS_LEASE_ID_CONFLICT', LErr);
      // R9-05: Corrupt row in SQLite with matching SHA for profile_generation=0 -> fail closed
      var LBadRow := LLease; LBadRow.ProfileGeneration := 0; LBadRow.ScopeKey := MakeCalibrationScopeKey('c1', 'p1', 0, 'k1', 'EDID:A');
      LBadRow.RowSha256 := ComputeLeaseRowSha256(LBadRow);
      LConn := TFDConnection.Create(nil);
      try
        LLink := TFDPhysSQLiteDriverLink.Create(LConn); LLink.DriverID := 'SQLite';
        LConn.DriverName := 'SQLite'; LConn.Params.Database := LCalDb;
        LConn.Params.Add('OpenMode=ReadWrite'); LConn.Params.Add('JournalMode=DELETE'); LConn.Connected := True;
        LConn.ExecSQL(Format('UPDATE gui_calibration_leases SET scope_key=''%s'', profile_generation=0, row_sha256=''%s'' WHERE scope_key=''%s''', [LBadRow.ScopeKey, LBadRow.RowSha256, LScopeA]));
      finally LConn.Free; end;
      Assert.AreEqual(Ord(clsErrorFailClosed), Ord(LCal.TryLoadActiveLease(LBadRow.ScopeKey, LLuid, LNow, LLoaded, LTomb, LErr)));
      Assert.AreEqual('LEASE_INTEGRITY_MISMATCH', LErr);
    finally LCal.Free; end;

    // R10-05: Legacy DB without UNIQUE index containing two fully-valid duplicate lease_id rows fails closed on BOTH loaders
    var LLegacyDb := TPath.Combine(LDir, 'legacy.db');
    var LLeg1 := Default(TGuiCalibrationLease);
    LLeg1.DbInstanceGuid := 'g-leg'; LLeg1.LeaseId := 'dup-lid'; LLeg1.LeaseRev := 1;
    LLeg1.ConsumerId := 'c1'; LLeg1.ProfileKey := 'p1'; LLeg1.ProfileGeneration := 1; LLeg1.ControlKey := 'k1'; LLeg1.ScreenScopeKey := 'S';
    LLeg1.ScopeKey := MakeCalibrationScopeKey('c1', 'p1', 1, 'k1', 'S');
    LLeg1.BaseClientW := 800; LLeg1.BaseClientH := 600; LLeg1.LeaseMode := clmLogonSession;
    LLeg1.LogonLuidHex := LLuid; LLeg1.ExpiresAtUtc := IncHour(LNow, 6); LLeg1.State := 'active';
    LLeg1.RowSha256 := ComputeLeaseRowSha256(LLeg1);
    var LLeg2 := LLeg1; LLeg2.ControlKey := 'k2'; LLeg2.ScopeKey := MakeCalibrationScopeKey('c1', 'p1', 1, 'k2', 'S');
    LLeg2.RowSha256 := ComputeLeaseRowSha256(LLeg2);
    LConn := TFDConnection.Create(nil);
    try
      LLink := TFDPhysSQLiteDriverLink.Create(LConn); LLink.DriverID := 'SQLite';
      LConn.DriverName := 'SQLite'; LConn.Params.Database := LLegacyDb;
      LConn.Params.Add('OpenMode=CreateUTF8'); LConn.Params.Add('JournalMode=DELETE'); LConn.Connected := True;
      LConn.ExecSQL('CREATE TABLE gui_calibration_meta (singleton_id INTEGER PRIMARY KEY, db_instance_guid TEXT NOT NULL, created_at_utc TEXT NOT NULL);' +
        'INSERT INTO gui_calibration_meta VALUES(1,''g-leg'',''2026-12-22T00:00:00Z'');' +
        'CREATE TABLE gui_calibration_leases (scope_key TEXT PRIMARY KEY, db_instance_guid TEXT NOT NULL, lease_id TEXT NOT NULL, lease_rev INTEGER NOT NULL,' +
        'consumer_id TEXT NOT NULL, profile_key TEXT NOT NULL, profile_generation INTEGER NOT NULL, control_key TEXT NOT NULL, screen_scope_key TEXT NOT NULL, anchor_corner INTEGER NOT NULL,' +
        'base_client_w INTEGER NOT NULL, base_client_h INTEGER NOT NULL, offset_dx INTEGER NOT NULL, offset_dy INTEGER NOT NULL, layout_tolerance_override_px INTEGER NOT NULL DEFAULT 0,' +
        'allow_size_or_dpi_relax INTEGER NOT NULL DEFAULT 0, lease_mode INTEGER NOT NULL, logon_luid_hex TEXT NOT NULL, expires_at_utc TEXT NOT NULL,' +
        'state TEXT NOT NULL, row_sha256 TEXT NOT NULL, updated_at_utc TEXT NOT NULL);' +
        Format('INSERT INTO gui_calibration_leases VALUES(''%s'',''g-leg'',''dup-lid'',1,''c1'',''p1'',1,''k1'',''S'',0,800,600,0,0,0,0,0,''%s'','''',''active'',''%s'',''2026-12-22T00:00:00Z'');', [LLeg1.ScopeKey, LLuid, LLeg1.RowSha256]) +
        Format('INSERT INTO gui_calibration_leases VALUES(''%s'',''g-leg'',''dup-lid'',1,''c1'',''p1'',1,''k2'',''S'',0,800,600,0,0,0,0,0,''%s'','''',''active'',''%s'',''2026-12-22T00:00:00Z'');', [LLeg2.ScopeKey, LLuid, LLeg2.RowSha256]));
    finally LConn.Free; end;
    LCal := TGuiCalibrationStore.Create(LLegacyDb, LConsDb);
    try
      Assert.AreEqual(Ord(clsErrorFailClosed), Ord(LCal.TryLoadActiveLeaseById('dup-lid', LLuid, LNow, LLoaded, LTomb, LErr)));
      Assert.AreEqual('LEASE_ID_DUPLICATE', LErr);
      Assert.AreEqual(Ord(clsErrorFailClosed), Ord(LCal.TryLoadActiveLease(LLeg1.ScopeKey, LLuid, LNow, LLoaded, LTomb, LErr)));
      Assert.AreEqual('LEASE_ID_DUPLICATE', LErr);
    finally LCal.Free; end;

    // R10-08: Exact Windows SDK UIA ControlTypeId mapping & reject unknown/zero UiaControlType
    Assert.AreEqual(50018, UiaControlTypeFromName('Tab'));
    Assert.AreEqual(50019, UiaControlTypeFromName('TabItem'));
    Assert.AreEqual(50003, UiaControlTypeFromName('ComboBox'));
    Assert.AreEqual(50028, UiaControlTypeFromName('DataGrid'));
    Assert.AreEqual(50037, UiaControlTypeFromName('TitleBar'));
    Assert.AreEqual(0, UiaControlTypeFromName('0'));
    Assert.AreEqual(0, UiaControlTypeFromName('BogusType'));
    LCtrl := Default(TGuiControlSpec); LCtrl.UiaAutomationId := 'btn1'; LCtrl.UiaControlType := 'BogusType';
    Assert.IsFalse(BuildUiaCombinedCondition(LCtrl, UiaControlTypeFromName(LCtrl.UiaControlType),
      function(APropId: Integer; AVal: Variant): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      function(ALeft, ARight: IUIAutomationCondition): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      LComb, LMsg));
    Assert.IsNull(LComb); Assert.IsTrue(LMsg.Contains('invalid or unknown control type'));
    LCtrl.UiaControlType := '0';
    Assert.IsFalse(BuildUiaCombinedCondition(LCtrl, UiaControlTypeFromName(LCtrl.UiaControlType),
      function(APropId: Integer; AVal: Variant): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      function(ALeft, ARight: IUIAutomationCondition): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      LComb, LMsg));
    Assert.IsNull(LComb);
    LCtrl.UiaControlType := '';

    // R9-08: BuildUiaCombinedCondition fails closed on property/AND HRESULT failure or nil output
    LCtrl := Default(TGuiControlSpec); LCtrl.UiaAutomationId := 'btn1'; LCtrl.UiaName := 'OK';
    LPropSeq := 0; LAndSeq := 0;
    Assert.IsFalse(BuildUiaCombinedCondition(LCtrl, 0,
      function(APropId: Integer; AVal: Variant): TUiaCondStepResult
      begin Inc(LPropSeq); if LPropSeq = 2 then begin Result.Hr := E_FAIL; Result.Cond := TWp7cFakeUiaCond.Create; end else begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end; end,
      function(ALeft, ARight: IUIAutomationCondition): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      LComb, LMsg));
    Assert.IsNull(LComb); Assert.IsTrue(LMsg.Contains('property condition failed'));
    LPropSeq := 0;
    Assert.IsFalse(BuildUiaCombinedCondition(LCtrl, 0,
      function(APropId: Integer; AVal: Variant): TUiaCondStepResult
      begin Inc(LPropSeq); Result.Hr := S_OK; if LPropSeq = 2 then Result.Cond := nil else Result.Cond := TWp7cFakeUiaCond.Create; end,
      function(ALeft, ARight: IUIAutomationCondition): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      LComb, LMsg));
    Assert.IsNull(LComb);
    Assert.IsFalse(BuildUiaCombinedCondition(LCtrl, 0,
      function(APropId: Integer; AVal: Variant): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      function(ALeft, ARight: IUIAutomationCondition): TUiaCondStepResult begin Inc(LAndSeq); Result.Hr := E_OUTOFMEMORY; Result.Cond := TWp7cFakeUiaCond.Create; end,
      LComb, LMsg));
    Assert.IsNull(LComb); Assert.IsTrue(LMsg.Contains('and condition failed'));
    Assert.IsFalse(BuildUiaCombinedCondition(LCtrl, 0,
      function(APropId: Integer; AVal: Variant): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      function(ALeft, ARight: IUIAutomationCondition): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := nil; end,
      LComb, LMsg));
    Assert.IsNull(LComb);
    Assert.IsTrue(BuildUiaCombinedCondition(LCtrl, 0,
      function(APropId: Integer; AVal: Variant): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      function(ALeft, ARight: IUIAutomationCondition): TUiaCondStepResult begin Result.Hr := S_OK; Result.Cond := TWp7cFakeUiaCond.Create; end,
      LComb, LMsg), LMsg);
    Assert.IsNotNull(LComb);
  finally
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7c.Test_Wp7c_Boundary_LineLimitAndZeroVclForms;
const
  CForbidden: array[0..3] of string = (
    '\bVcl\.', '\bFMX\.', '\bDeepBase\.Browser', '\bDeepBase\.LLM');
var
  LPath, LCode, LPat: string;
  LLines: TArray<string>;
begin
  LPath := TPath.Combine(FindRepoRootLocal, 'Features\DeepBase.Desktop.Actor.Calibration.pas');
  Assert.IsTrue(TFile.Exists(LPath));
  LLines := TFile.ReadAllLines(LPath, TEncoding.UTF8);
  Assert.IsTrue(Length(LLines) <= 600, Format('Calibration.pas line count %d > 600', [Length(LLines)]));
  LCode := StripPasComments(TFile.ReadAllText(LPath, TEncoding.UTF8));
  for LPat in CForbidden do
    Assert.IsFalse(TRegEx.IsMatch(LCode, LPat, [roIgnoreCase]), 'Calibration boundary violation: ' + LPat);
end;

procedure TTestDesktopWp7c.Test_Wp7c_TitleChurnOptIn_PreservesLegacyAndBlocksRealDrift;
var
  LEnvA, LEnvTitle, LEnvRect: TGuiEnvFingerprint;
  LDir, LMsg: string;
  LStore: TGuiProfileStore;
  LDev: TFakeDevice;
  LOcr: TFakeOcrItemsProvider;
  LOcrIntf: IGuiOcrProvider;
  LVisLoc: TVisualMapLocator;
  LVisLocIntf: ILocatorStrategy;
  LEngine: TGuiActionEngine;
  LConfirmed, LShiftRect: Boolean;
  LReq: TGuiActionRequest;
  LRes: TGuiActionResult;
begin
  LEnvA := Default(TGuiEnvFingerprint);
  LEnvA.WindowHandle := HWND(300);
  LEnvA.FrameRootHwnd := HWND(300);
  LEnvA.ForegroundHwnd := HWND(300);
  LEnvA.WindowRect := Rect(0, 0, 60, 60);
  LEnvA.OuterWindowRectPx := Rect(0, 0, 60, 60);
  LEnvA.ClientScreenRectPx := Rect(0, 0, 60, 60);
  LEnvA.VisibleFrameRectPx := Rect(0, 0, 60, 60);
  LEnvA.ProcessExeName := 'wp7c-host.exe';
  LEnvA.WindowClass := 'Wp7cHostWnd';
  LEnvA.Title := 'WeChat (2)';
  LEnvA.DpiScalePct := 100;
  LEnvA.MonitorDpiPct := 100;
  LEnvA.ScreenScopeKey := 'mon-title';
  LEnvA.ScreenOrigin := Point(0, 0);

  LEnvTitle := LEnvA;
  LEnvTitle.Title := 'WeChat (3)';
  Assert.AreNotEqual(LEnvA.ComputeHash, LEnvTitle.ComputeHash,
    'legacy ComputeHash must remain sensitive to Title');
  Assert.AreEqual(LEnvA.ComputeStableIdentityHash, LEnvTitle.ComputeStableIdentityHash,
    'ComputeStableIdentityHash must disregard volatile unread-badge title churn');

  LEnvRect := LEnvA;
  LEnvRect.WindowRect := Rect(10, 0, 70, 60);
  Assert.AreNotEqual(LEnvA.ComputeStableIdentityHash, LEnvRect.ComputeStableIdentityHash,
    'ComputeStableIdentityHash must detect real geometry drift');

  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildWp7cOcrPack, LMsg)), LMsg);
    LDev := TFakeDevice.Create;
    LOcr := TFakeOcrItemsProvider.Create;
    LOcrIntf := LOcr;
    SetLength(LOcr.Items, 1);
    LOcr.Items[0].Text := 'Confirm';
    LOcr.Items[0].Bounds := Rect(2, 20, 28, 36);
    LVisLoc := TVisualMapLocator.Create(nil, LOcrIntf);
    LVisLocIntf := LVisLoc;
    LVisLoc.SetSnapshotProvider(function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
      begin Result := MakeSolidBuf(60, 60, $00FFFFFF); end);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkVisualMap, LVisLocIntf);
      LEngine.SetConfirmCallback(
        function(const ARequest: TGuiActionRequest; const APoint: TPoint;
          const ARect: TRect): Boolean
        begin LConfirmed := True; Result := True; end);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
          const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin AMessage := 'ok'; Result := gvOk; end);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint;
          out AMessage: string): TGuiGateVerdict
        begin
          AEnv := LEnvA;
          if LConfirmed and LShiftRect then
            AEnv.WindowRect := Rect(24, 0, 84, 60)
          else if LConfirmed then
            AEnv.Title := 'WeChat (3)';
          AMessage := '';
          Result := gvOk;
        end);

      LReq := Default(TGuiActionRequest);
      LReq.ProfileKey := 'prof.wp7c.ocr';
      LReq.ControlKey := 'c-hc';
      LReq.OcrExpectedText := 'Confirm';

      LConfirmed := False; LShiftRect := False;
      LReq.ActionId := 'tc-legacy';
      LEngine.IgnoreVolatileTitleChurn := False;
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      LConfirmed := False; LShiftRect := True;
      LReq.ActionId := 'tc-rect';
      LEngine.IgnoreVolatileTitleChurn := True;
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      LConfirmed := False; LShiftRect := False;
      LReq.ActionId := 'tc-allow';
      LRes := LEngine.CommitClick(LReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(1, LDev.ClickCount);
    finally
      LEngine.Free;
      LVisLocIntf := nil;
      LOcrIntf := nil;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopWp7c);

end.

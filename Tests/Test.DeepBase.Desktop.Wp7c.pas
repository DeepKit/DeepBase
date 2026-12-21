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
  Winapi.Windows,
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
    procedure Test_Wp7c_Boundary_LineLimitAndZeroVclForms;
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
    FTargetHwnd: HWND;
  public
    OnVerify: TProc;
    constructor Create(const AGuid: string; AEpoch: Int64; ATargetHwnd: HWND);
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

constructor TWp7cFakeBoundLease.Create(const AGuid: string; AEpoch: Int64; ATargetHwnd: HWND);
begin
  inherited Create;
  FGuid := AGuid; FEpoch := AEpoch; FTargetHwnd := ATargetHwnd;
end;

function TWp7cFakeBoundLease.GetIdentity: TWindowTripleIdentity;
begin
  Result := Default(TWindowTripleIdentity);
  Result.FrameRoot.Hwnd := FTargetHwnd;
  Result.Geometry.Hwnd := FTargetHwnd;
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
      '"expected_rect_rel":{"x":5,"y":5,"w":11,"h":7},"layout_tolerance_px":0}]'));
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
      LLeaseNewScope.ScopeKey := MakeCalibrationScopeKey('cons1', 'prof1', 1, 'other_btn', 'EDID:TEST');
      Assert.IsFalse(LCal.TrySaveLease(LLeaseNewScope, 0, LNow, LErr));
      Assert.AreEqual('CAS_DB_INSTANCE_MISMATCH', LErr);
      Assert.AreEqual(clsActive, LCal.TryLoadActiveLease(LScope, LLuid, LNow, LLoaded, LTomb, LErr), LErr);
      Assert.AreEqual(LLease2.LeaseId, LLoaded.LeaseId);
      Assert.AreEqual(Int64(1), LLoaded.LeaseRev);
      Assert.AreEqual(6, LLoaded.OffsetDx);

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
    LSink.Bounds := Rect(0, 0, 200, 200);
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

  // 3. UIA uniqueness helper
  LCands := [Rect(10, 10, 30, 30), Rect(50, 50, 70, 70)];
  Assert.AreEqual(gvAnchorAmbiguous, EvaluateUiaCandidateRects(LCands, Rect(0, 0, 100, 100), True, LRect));
  Assert.AreEqual(gvOk, EvaluateUiaCandidateRects(LCands, Rect(0, 0, 40, 40), True, LRect));
  Assert.AreEqual(10, LRect.Left);
  Assert.AreEqual(gvAnchorMismatch, EvaluateUiaCandidateRects(LCands, Rect(80, 80, 100, 100), True, LRect));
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
    LSink.Bounds := Rect(0, 0, 200, 200);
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

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopWp7c);

end.

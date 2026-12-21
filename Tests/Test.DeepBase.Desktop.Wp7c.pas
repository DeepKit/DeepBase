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
  System.Types,
  System.IOUtils,
  System.DateUtils,
  System.RegularExpressions,
  Vcl.Graphics,
  FireDAC.Comp.Client,
  FireDAC.Phys.SQLite,
  DeepBase.Desktop.Perception.ColorMatch,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Calibration,
  DeepBase.Desktop.Actor.Locators;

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
  LLease, LLoaded: TGuiCalibrationLease;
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

      // Delete + recreate produces new db_instance_guid
      TFile.Delete(LCalDb);
      LCal.EnsureSchema;
      Assert.IsTrue(LCal.GetDbInstanceGuid(LGuid2) and (LGuid2 <> LGuid1));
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
  LBuf: TPixelBuffer;
  LFakeOcr: TFakeOcrItemsProvider;
  LLoc: TVisualMapLocator;
  LPt: TPoint;
  LRect: TRect;
  LMsg: string;
  LCands: TArray<TRect>;
begin
  LProfile := Default(TGuiProfileBundle);
  LProfile.AbiMajor := 1;
  LProfile.AbiMinor := 1;
  LProfile.GeometryOrigin := ggoClientPhysicalPx;
  LEnv := Default(TGuiEnvFingerprint);
  LEnv.WindowRect := Rect(0, 0, 100, 100);
  LEnv.ClientScreenRectPx := Rect(0, 0, 100, 100);

  // 1. ColorMulti exact bbox + ambiguous (>1 hit)
  LBuf := MakeSolidBuf(40, 40, $00000000);
  try
    SetBufPixel(LBuf, 5, 5, $00FF0000); SetBufPixel(LBuf, 15, 11, $0000FF00);
    SetBufPixel(LBuf, 25, 25, $00FF0000); SetBufPixel(LBuf, 35, 31, $0000FF00);
    LLoc := TVisualMapLocator.Create(nil, nil);
    LLoc.SetSnapshotProvider(function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
      begin Result := MakeSolidBuf(40, 40, $00000000);
        SetBufPixel(Result, 5, 5, $00FF0000); SetBufPixel(Result, 15, 11, $0000FF00);
        SetBufPixel(Result, 25, 25, $00FF0000); SetBufPixel(Result, 35, 31, $0000FF00); end);
    LCtrl := Default(TGuiControlSpec);
    LCtrl.LocatorKind := glkVisualMap; LCtrl.VisualMatch := gvmColorMulti;
    LCtrl.ColorPointSpecText := '0,0,#FF0000,10 | 10,6,#00FF00,10';
    LCtrl.ExpectedRectRel := MakeRectRel(0, 0, 40, 40); LCtrl.LayoutTolerancePx := 0;
    Assert.AreEqual(gvAnchorAmbiguous, LLoc.Locate(LProfile, LCtrl, LEnv, LPt, LRect, LMsg));
    LCtrl.ExpectedRectRel := MakeRectRel(0, 0, 20, 20);
    Assert.AreEqual(gvOk, LLoc.Locate(LProfile, LCtrl, LEnv, LPt, LRect, LMsg), LMsg);
    Assert.AreEqual(11, LRect.Width); Assert.AreEqual(7, LRect.Height);
  finally
    LBuf.Release;
  end;

  // 2. OcrLabel empty ROI rejected + duplicate label ambiguous
  LFakeOcr := TFakeOcrItemsProvider.Create;
  SetLength(LFakeOcr.Items, 2);
  LFakeOcr.Items[0].Text := 'Send'; LFakeOcr.Items[0].Bounds := Rect(1, 1, 20, 12);
  LFakeOcr.Items[1].Text := 'SEND'; LFakeOcr.Items[1].Bounds := Rect(1, 15, 20, 26);
  LLoc := TVisualMapLocator.Create(nil, LFakeOcr);
  LLoc.SetSnapshotProvider(function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
    begin Result := MakeSolidBuf(40, 40, $00FFFFFF); end);
  LCtrl := Default(TGuiControlSpec);
  LCtrl.LocatorKind := glkVisualMap; LCtrl.VisualMatch := gvmOcrLabel;
  LCtrl.ExpectedLabels := ['Send'];
  LCtrl.ExpectedRectRel := MakeRectRel(0, 0, 0, 0);
  Assert.AreEqual(gvAnchorMismatch, LLoc.Locate(LProfile, LCtrl, LEnv, LPt, LRect, LMsg));
  LCtrl.ExpectedRectRel := MakeRectRel(0, 0, 30, 30);
  Assert.AreEqual(gvAnchorAmbiguous, LLoc.Locate(LProfile, LCtrl, LEnv, LPt, LRect, LMsg));

  // 3. UIA uniqueness helper
  LCands := [Rect(10, 10, 30, 30), Rect(50, 50, 70, 70)];
  Assert.AreEqual(gvAnchorAmbiguous, EvaluateUiaCandidateRects(LCands, Rect(0, 0, 100, 100), True, LRect));
  Assert.AreEqual(gvOk, EvaluateUiaCandidateRects(LCands, Rect(0, 0, 40, 40), True, LRect));
  Assert.AreEqual(10, LRect.Left);
  Assert.AreEqual(gvAnchorMismatch, EvaluateUiaCandidateRects(LCands, Rect(80, 80, 100, 100), True, LRect));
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

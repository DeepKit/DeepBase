unit Test.DeepBase.Desktop.Wp7a;

{ ============================================================================
  Test.DeepBase.Desktop.Wp7a - L1-WP7A Headless Contract Tests

  Covers:
    1. ABI 1.1 geometry_origin parsing, rejection, manifest nested abi.minor,
       verdict enum append compatibility, and ComputeHash stability
    2. VerifyProfileReadOnly zero-create / zero-write on missing DB, WAL-mode
       consumer.db, and legacy DELETE-mode consumer.db + watermark/revocation
    3. Win32 focus caller integrity cache and hung-window fail-closed guard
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
  System.DateUtils,
  System.Zip,
  Winapi.Windows,
  FireDAC.Comp.Client,
  FireDAC.Phys.SQLite,
  DeepBase.Crypto.RSA,
  DeepBase.Crypto.JCS,
  DeepBase.Manifest.Verifier,
  DeepBase.Platform.Win32.Focus,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.ProfileStore,
  Da001.TestKit;

type
  [TestFixture]
  TTestDesktopWp7a = class
  public
    [Test]
    procedure Test_Wp7a_Abi11GeometryOrigin_AndVerdictCompat;
    [Test]
    procedure Test_Wp7a_VerifyProfileReadOnly_ZeroCreateAndZeroWrite;
    [Test]
    procedure Test_Wp7a_Focus_CallerIntegrityCachedAndHungGuard;
  end;

implementation

type
  TWp7aFakeFocusBackend = class(TInterfacedObject, IWin32FocusBackend)
  public
    State: TWin32FocusState;
    RequestCalls: Integer;
    function ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
    function RequestForeground(ATargetHwnd: HWND; out AError: string): Boolean;
  end;

function TWp7aFakeFocusBackend.ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
begin
  Result := State;
  Result.TargetHwnd := ATargetHwnd;
end;

function TWp7aFakeFocusBackend.RequestForeground(ATargetHwnd: HWND;
  out AError: string): Boolean;
begin
  Inc(RequestCalls);
  AError := 'FOREGROUND_ACTIVATION_REJECTED';
  Result := False;
end;

function MakeWp7aProfileJson(const AProfileKey: string; AGeneration: Int64;
  AAbiMajor, AAbiMinor: Integer; const AGeometryOrigin: string;
  AIncludeOrigin: Boolean): string;
var
  LObj, LAbi, LCtrl: TJSONObject;
  LControls: TJSONArray;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('profile_key', AProfileKey);
    LObj.AddPair('app_id', 'wp7a-app');
    LObj.AddPair('version', '1.0');
    LObj.AddPair('generation', TJSONNumber.Create(AGeneration));
    LObj.AddPair('locator_strategy', 'visual_map');
    LObj.AddPair('process_exe_name', 'wp7a-host.exe');
    LObj.AddPair('window_class', 'Wp7aHostWnd');
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(100));
    LObj.AddPair('expected_w', TJSONNumber.Create(800));
    LObj.AddPair('expected_h', TJSONNumber.Create(600));
    LObj.AddPair('os_major', TJSONNumber.Create(10));
    LObj.AddPair('trust_tier', 'prod');
    LObj.AddPair('promotion_stage', 'prod');
    LObj.AddPair('calibrator_id', 'wp7a-calibrator');
    LObj.AddPair('approver_id', 'wp7a-approver');
    if AIncludeOrigin then
      LObj.AddPair('geometry_origin', AGeometryOrigin);
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(AAbiMajor));
    LAbi.AddPair('minor', TJSONNumber.Create(AAbiMinor));
    LObj.AddPair('abi', LAbi);
    LControls := TJSONArray.Create;
    LCtrl := TJSONObject.Create;
    LCtrl.AddPair('control_key', 'b1');
    LCtrl.AddPair('risk_level', 'read');
    LCtrl.AddPair('locator_kind', 'visual_map');
    LControls.AddElement(LCtrl);
    LObj.AddPair('controls', LControls);
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function BuildWp7aPack(const AProfileJson: string; AGeneration: Int64;
  AManAbiMajor: Integer = -1; AManAbiMinor: Integer = -1): TBytes;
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
      DateToISO8601(IncSecond(TTimeZone.Local.ToUniversalTime(Now), -30), True));
    LManifest.AddPair('expires_at',
      DateToISO8601(IncDay(TTimeZone.Local.ToUniversalTime(Now), 365), True));
    if (AManAbiMajor >= 0) and (AManAbiMinor >= 0) then
    begin
      LAbi := TJSONObject.Create;
      LAbi.AddPair('major', TJSONNumber.Create(AManAbiMajor));
      LAbi.AddPair('minor', TJSONNumber.Create(AManAbiMinor));
      LManifest.AddPair('abi', LAbi);
    end;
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
        raise Exception.Create('wp7a key load failed: ' + LSigner.LastError);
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
    if Length(Result) > 0 then
      LMs.ReadBuffer(Result[0], Length(Result));
  finally
    LMs.Free;
  end;
end;

procedure TTestDesktopWp7a.Test_Wp7a_Abi11GeometryOrigin_AndVerdictCompat;
var
  LDir, LMsg, LHashBefore, LHashAfter: string;
  LStore: TGuiProfileStore;
  LBundle: TGuiProfileBundle;
  LV, LVOut: TGuiGateVerdict;
  LEnv: TGuiEnvFingerprint;
  LNow: TDateTime;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  Assert.AreEqual(Ord(gvHumanHandoffRequired) + 1, Ord(gvCalibrationRejected));
  Assert.AreEqual(Ord(gvCalibrationRejected) + 1, Ord(gvUserInterrupted));
  Assert.AreEqual('gvCalibrationRejected', GuiGateVerdictToStr(gvCalibrationRejected));
  Assert.AreEqual('gvUserInterrupted', GuiGateVerdictToStr(gvUserInterrupted));
  Assert.AreEqual('', GuiGeometryOriginToStr(ggoUnknownLegacy));
  Assert.AreEqual('client_physical_px', GuiGeometryOriginToStr(ggoClientPhysicalPx));
  Assert.AreEqual('window_outer_px', GuiGeometryOriginToStr(ggoLegacyWindowOuter));

  FillChar(LEnv, SizeOf(LEnv), 0);
  LEnv.WindowHandle := 42;
  LEnv.WindowRect := Rect(0, 0, 800, 600);
  LEnv.ProcessExeName := 'wp7a-host.exe';
  LEnv.WindowClass := 'Wp7aHostWnd';
  LEnv.DpiScalePct := 100;
  LHashBefore := LEnv.ComputeHash;
  LEnv.OuterWindowRectPx := Rect(10, 20, 810, 620);
  LEnv.ClientScreenRectPx := Rect(18, 50, 802, 612);
  LEnv.VisibleFrameRectPx := Rect(12, 22, 808, 618);
  LEnv.FrameRootHwnd := 99;
  LEnv.ScreenScopeKey := 'EDID:TEST';
  LEnv.MonitorDpiPct := 150;
  LHashAfter := LEnv.ComputeHash;
  Assert.AreEqual(LHashBefore, LHashAfter, 'ComputeHash must exclude extended WP7 env fields');

  // ABI 1.0 without geometry_origin loads as ggoUnknownLegacy
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.p1', 1, 1, 0, '', False), 1), LMsg), LMsg);
    LV := LStore.LoadVerifiedProfile('wp7a.p1', LNow, LBundle, LVOut, LMsg);
    try
      Assert.AreEqual(gvOk, LV, LMsg);
      Assert.AreEqual(0, LBundle.AbiMinor);
      Assert.AreEqual(Ord(ggoUnknownLegacy), Ord(LBundle.GeometryOrigin));
    finally
      FreeAndNil(LBundle.Templates);
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;

  // ABI 1.1 with client_physical_px loads
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.p2', 1, 1, 1, 'client_physical_px', True), 1), LMsg), LMsg);
    LV := LStore.LoadVerifiedProfile('wp7a.p2', LNow, LBundle, LVOut, LMsg);
    try
      Assert.AreEqual(gvOk, LV, LMsg);
      Assert.AreEqual(1, LBundle.AbiMinor);
      Assert.AreEqual(Ord(ggoClientPhysicalPx), Ord(LBundle.GeometryOrigin));
    finally
      FreeAndNil(LBundle.Templates);
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;

  // ABI 1.1 with window_outer_px loads
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.p3', 1, 1, 1, 'window_outer_px', True), 1), LMsg), LMsg);
    LV := LStore.LoadVerifiedProfile('wp7a.p3', LNow, LBundle, LVOut, LMsg);
    try
      Assert.AreEqual(gvOk, LV, LMsg);
      Assert.AreEqual(Ord(ggoLegacyWindowOuter), Ord(LBundle.GeometryOrigin));
    finally
      FreeAndNil(LBundle.Templates);
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;

  // ABI 1.1 missing geometry_origin rejected
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.p4', 1, 1, 1, '', False), 1), LMsg), LMsg);
    LV := LStore.LoadVerifiedProfile('wp7a.p4', LNow, LBundle, LVOut, LMsg);
    Assert.AreEqual(gvAbiIncompatible, LV, LMsg);
    Assert.IsNull(LBundle.Templates, 'rejected bundle must not leak Templates');
  finally
    FreeAndNil(LBundle.Templates);
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;

  // ABI 1.1 invalid geometry_origin rejected
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.p5', 1, 1, 1, 'bogus', True), 1), LMsg), LMsg);
    LV := LStore.LoadVerifiedProfile('wp7a.p5', LNow, LBundle, LVOut, LMsg);
    Assert.AreEqual(gvAbiIncompatible, LV, LMsg);
    Assert.IsNull(LBundle.Templates);
  finally
    FreeAndNil(LBundle.Templates);
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;

  // ABI 1.2 rejected
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.p6', 1, 1, 2, 'client_physical_px', True), 1), LMsg), LMsg);
    LV := LStore.LoadVerifiedProfile('wp7a.p6', LNow, LBundle, LVOut, LMsg);
    Assert.AreEqual(gvAbiIncompatible, LV, LMsg);
  finally
    FreeAndNil(LBundle.Templates);
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;

  // Signed manifest nested abi.minor mismatch rejected
  LStore := NewTestStore(LDir);
  try
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.p7', 1, 1, 1, 'client_physical_px', True), 1, 1, 0), LMsg), LMsg);
    LV := LStore.LoadVerifiedProfile('wp7a.p7', LNow, LBundle, LVOut, LMsg);
    Assert.AreEqual(gvAbiIncompatible, LV, LMsg);
  finally
    FreeAndNil(LBundle.Templates);
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7a.Test_Wp7a_VerifyProfileReadOnly_ZeroCreateAndZeroWrite;
var
  LDir, LEmptyDir, LMissingDir, LConsumerDb, LMsg, LHashBefore, LHashAfter: string;
  LBytesBefore, LBytesAfter: TBytes;
  LStore, LRoStore, LMissingStore, LLegacyStore: TGuiProfileStore;
  LBundle: TGuiProfileBundle;
  LV, LVOut: TGuiGateVerdict;
  LNow: TDateTime;
  LConvConn: TFDConnection;
  LConvLink: TFDPhysSQLiteDriverLink;
  LConvQuery: TFDQuery;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LStore := NewTestStore(LDir);
  LEmptyDir := TPath.Combine(LDir, 'empty_consumer');
  LMissingDir := TPath.Combine(LDir, 'missing_all');
  TDirectory.CreateDirectory(LEmptyDir);
  TDirectory.CreateDirectory(LMissingDir);
  try
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.ro', 1, 1, 1, 'client_physical_px', True), 1), LMsg), LMsg);

    // 1. Missing consumer.db: VerifyProfileReadOnly / GetCommitState / IsCircuitOpen create 0 files
    LRoStore := TGuiProfileStore.Create(
      TPath.Combine(LDir, 'shared.db'),
      TPath.Combine(LEmptyDir, 'consumer.db'));
    try
      LRoStore.AddTrustedKey(Da001TestKeyId, TEST_PUBLIC_PEM);
      LV := LRoStore.VerifyProfileReadOnly('wp7a.ro', LNow, LBundle, LMsg);
      try
        Assert.AreEqual(gvOk, LV, LMsg);
        Assert.AreEqual(Ord(ggoClientPhysicalPx), Ord(LBundle.GeometryOrigin));
      finally
        FreeAndNil(LBundle.Templates);
      end;
      Assert.AreEqual('', LRoStore.GetCommitState('no-such-action'));
      Assert.IsFalse(LRoStore.IsCircuitOpen('wp7a.ro', 1, 'b1', LNow));
      Assert.AreEqual(Integer(0), Integer(Length(TDirectory.GetFiles(LEmptyDir))), 'zero files may be created');
    finally
      LRoStore.Free;
    end;

    // 2. Missing shared.db: returns gvNoMatchingProfile and creates 0 files
    LMissingStore := TGuiProfileStore.Create(
      TPath.Combine(LMissingDir, 'shared.db'),
      TPath.Combine(LMissingDir, 'consumer.db'));
    try
      LMissingStore.AddTrustedKey(Da001TestKeyId, TEST_PUBLIC_PEM);
      LV := LMissingStore.VerifyProfileReadOnly('wp7a.ro', LNow, LBundle, LMsg);
      Assert.AreEqual(gvNoMatchingProfile, LV, LMsg);
      Assert.AreEqual(Integer(0), Integer(Length(TDirectory.GetFiles(LMissingDir))));
    finally
      FreeAndNil(LBundle.Templates);
      LMissingStore.Free;
    end;

    // 3. Existing WAL consumer.db: zero byte changes & watermark not advanced
    LV := LStore.LoadVerifiedProfile('wp7a.ro', LNow, LBundle, LVOut, LMsg);
    try
      Assert.AreEqual(gvOk, LV, LMsg);
      Assert.AreEqual(Int64(1), LBundle.Generation);
    finally
      FreeAndNil(LBundle.Templates);
    end;
    LConsumerDb := TPath.Combine(LDir, 'consumer.db');
    LBytesBefore := TFile.ReadAllBytes(LConsumerDb);
    LHashBefore := Sha256HexOf(LBytesBefore);

    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.ro', 2, 1, 1, 'client_physical_px', True), 2), LMsg), LMsg);
    LV := LStore.VerifyProfileReadOnly('wp7a.ro', LNow, LBundle, LMsg);
    try
      Assert.AreEqual(gvOk, LV, LMsg);
      Assert.AreEqual(Int64(2), LBundle.Generation);
    finally
      FreeAndNil(LBundle.Templates);
    end;
    LBytesAfter := TFile.ReadAllBytes(LConsumerDb);
    LHashAfter := Sha256HexOf(LBytesAfter);
    Assert.AreEqual(Length(LBytesBefore), Length(LBytesAfter), 'consumer.db size must not change');
    Assert.AreEqual(LHashBefore, LHashAfter, 'consumer.db sha256 must not change');

    // Deleting gen 2 leaves gen 1 still loadable because read-only verify did not raise watermark
    LStore.DeleteProfileGeneration('wp7a.ro', 2);
    LV := LStore.VerifyProfileReadOnly('wp7a.ro', LNow, LBundle, LMsg);
    try
      Assert.AreEqual(gvOk, LV, LMsg);
      Assert.AreEqual(Int64(1), LBundle.Generation);
    finally
      FreeAndNil(LBundle.Templates);
    end;

    // LoadVerifiedProfile advances watermark to 2; then deleting gen 2 triggers rollback rejection
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.ro', 2, 1, 1, 'client_physical_px', True), 2), LMsg), LMsg);
    LV := LStore.LoadVerifiedProfile('wp7a.ro', LNow, LBundle, LVOut, LMsg);
    try
      Assert.AreEqual(gvOk, LV, LMsg);
    finally
      FreeAndNil(LBundle.Templates);
    end;
    LStore.DeleteProfileGeneration('wp7a.ro', 2);
    LV := LStore.VerifyProfileReadOnly('wp7a.ro', LNow, LBundle, LMsg);
    Assert.AreEqual(gvGenerationRollback, LV, LMsg);
    FreeAndNil(LBundle.Templates);

    // 4. Revocation enforcement in read-only verify
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.ro', 3, 1, 1, 'client_physical_px', True), 3), LMsg), LMsg);
    LStore.RevokeProfile('wp7a.ro', 3, 'wp7a-test', LNow);
    LV := LStore.VerifyProfileReadOnly('wp7a.ro', LNow, LBundle, LMsg);
    Assert.AreEqual(gvProfileRevoked, LV, LMsg);
    FreeAndNil(LBundle.Templates);

    // 5. Legacy DELETE-mode consumer.db (header byte 18 = 1): read-only verify succeeds with zero byte change
    Assert.AreEqual(gvOk, LStore.InstallPack(BuildWp7aPack(
      MakeWp7aProfileJson('wp7a.del', 1, 1, 1, 'client_physical_px', True), 1), LMsg), LMsg);
    LConvConn := TFDConnection.Create(nil);
    try
      LConvLink := TFDPhysSQLiteDriverLink.Create(LConvConn);
      LConvLink.DriverID := 'SQLite';
      LConvConn.DriverName := 'SQLite';
      LConvConn.Params.Database := LConsumerDb;
      LConvConn.Params.Add('OpenMode=ReadWrite');
      LConvConn.Params.Add('LockingMode=Normal');
      LConvConn.Params.Add('JournalMode=Delete');
      LConvConn.Connected := True;
      LConvQuery := TFDQuery.Create(nil);
      try
        LConvQuery.Connection := LConvConn;
        LConvQuery.SQL.Text := 'PRAGMA journal_mode=DELETE';
        LConvQuery.Open;
      finally
        LConvQuery.Free;
      end;
    finally
      LConvConn.Free;
    end;
    LBytesBefore := TFile.ReadAllBytes(LConsumerDb);
    Assert.IsTrue((Length(LBytesBefore) >= 20) and (LBytesBefore[18] = 1),
      'consumer.db must be in legacy DELETE mode (header byte 18 = 1)');
    LHashBefore := Sha256HexOf(LBytesBefore);
    LLegacyStore := TGuiProfileStore.Create(
      TPath.Combine(LDir, 'shared.db'),
      LConsumerDb);
    try
      LLegacyStore.AddTrustedKey(Da001TestKeyId, TEST_PUBLIC_PEM);
      LV := LLegacyStore.VerifyProfileReadOnly('wp7a.del', LNow, LBundle, LMsg);
      try
        Assert.AreEqual(gvOk, LV, LMsg);
        Assert.AreEqual(Ord(ggoClientPhysicalPx), Ord(LBundle.GeometryOrigin));
      finally
        FreeAndNil(LBundle.Templates);
      end;
    finally
      LLegacyStore.Free;
    end;
    LBytesAfter := TFile.ReadAllBytes(LConsumerDb);
    LHashAfter := Sha256HexOf(LBytesAfter);
    Assert.AreEqual(Length(LBytesBefore), Length(LBytesAfter), 'legacy DELETE consumer.db size must not change');
    Assert.AreEqual(LHashBefore, LHashAfter, 'legacy DELETE consumer.db sha256 must not change');
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7a.Test_Wp7a_Focus_CallerIntegrityCachedAndHungGuard;
var
  LBack: IWin32FocusBackend;
  LState1, LState2: TWin32FocusState;
  LFake: TWp7aFakeFocusBackend;
  LGuard: TWin32FocusGuard;
  LErr: string;
begin
  LBack := TWin32SystemFocusBackend.Create;
  LState1 := LBack.ProbeWindow(GetDesktopWindow);
  LState2 := LBack.ProbeWindow(GetDesktopWindow);
  Assert.IsTrue(LState1.IsValidWindow);
  Assert.IsTrue(LState1.CallerIntegrity <> wilUnknown);
  Assert.AreEqual(Ord(LState1.CallerIntegrity), Ord(LState2.CallerIntegrity));
  Assert.IsFalse(LBack.RequestForeground(0, LErr));
  Assert.AreEqual('INVALID_WINDOW_HANDLE', LErr);

  LFake := TWp7aFakeFocusBackend.Create;
  LFake.State.IsValidWindow := True;
  LFake.State.IsHung := True;
  LGuard := TWin32FocusGuard.Create(LFake);
  try
    Assert.IsFalse(LGuard.TryEnsureForeground(1234, 50, LState1, LErr));
    Assert.AreEqual('TARGET_WINDOW_HUNG', LErr);
    Assert.AreEqual(0, LFake.RequestCalls);
  finally
    LGuard.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopWp7a);

end.

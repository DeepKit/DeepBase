unit Da001.TestKit;

{ WO-20261215-DA-001 测试工具包：测试签名打包、假设备、假定位器、假环境。
  TEST-ONLY：内嵌密钥仅供确定性门禁测试，绝不可用于生产签名。 }

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.DateUtils, System.Types,
  Winapi.Windows,
  DeepBase.Desktop.Actor.Types, DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.ClipboardGuard;

{$I Da001.TestKeys.inc}

const
  Da001TestKeyId = 'da001-test-key';

type
  TFakeDevice = class(TInterfacedObject, IDesktopInputDevice)
  public
    ClickCount: Integer;
    HoverCount: Integer;
    TypedTexts: TArray<string>;
    PasteCount: Integer;
    ShortcutCount: Integer;
    LastPoint: TPoint;
    ClickVerdict: TGuiGateVerdict;
    HonorAbort: Boolean; { True 时 honours AAbortCheck：回调 True 返回 gvWindowOccluded 且不计点击（A1 D4/A03 探针） }  { 非 gvOk 时模拟落手失败 (uncertain 路径测试) }
    function MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
    function HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
    function SendUnicodeText(const AText: string): TGuiGateVerdict;
    function PasteWithGuard(const AText: string; const AGuard: IClipboardGuard;
      ARestoreDelayMs: Cardinal = 200): TGuiGateVerdict;
    function SendShortcut(const AVkModifiers: TArray<Word>; AKey: Word): TGuiGateVerdict;
  end;

  TFakeLocator = class(TInterfacedObject, ILocatorStrategy)
  public
    Kind: TGuiLocatorKind;
    Verdict: TGuiGateVerdict;
    Point: TPoint;
    Rect: TRect;
    Msg: string;
    CallCount: Integer;
    constructor Create(AKind: TGuiLocatorKind);
    function GetKind: TGuiLocatorKind;
    function Locate(const AProfile: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
  end;

  { 可变环境指纹：测试改字段模拟漂移；Provider 每次调用现取现报。 }
  TTestEnv = class
  public
    Fingerprint: TGuiEnvFingerprint;
    constructor Create;
    function Provider(const ABundle: TGuiProfileBundle;
      out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
  end;

function MakeControlJson(const AKey, ARisk, ALocatorKind: string): string;
function MakeProfileJson(const AProfileKey: string; AGeneration: Int64;
  const AControlsJson: string; const ATrustTier: string = 'prod';
  const APromotionStage: string = ''; const ACalibratorId: string = '';
  const AApproverId: string = ''): string;
function BuildPack(const AProfileJson: string; AGeneration: Int64;
  const AKeyId: string = Da001TestKeyId; AExpiresInDays: Integer = 365;
  ACorruptSignature: Boolean = False;
  const AExtraTemplatesJson: string = '';
  const ATemplateBytes: TBytes = nil): TBytes;
function NewTestStore(out ASharedDir: string): TGuiProfileStore;
function InstallAndLoad(AStore: TGuiProfileStore; const APack: TBytes;
  const AProfileKey: string; out ABundle: TGuiProfileBundle;
  out AMessage: string): TGuiGateVerdict;
function Sha256HexOf(const AData: TBytes): string;
function FakeText(const AText: string): TBytes;

implementation

uses
  System.IOUtils, System.Zip, DeepBase.Crypto.Hash, DeepBase.Crypto.RSA,
  DeepBase.Crypto.JCS, DeepBase.Manifest.Verifier;

{ TFakeDevice }

function TFakeDevice.MoveAndLeftClick(const AScreenPt: TPoint;
  AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
begin
  if HonorAbort and Assigned(AAbortCheck) and AAbortCheck() then
    Exit(gvWindowOccluded);
  Inc(ClickCount);
  LastPoint := AScreenPt;
  if ClickVerdict <> gvOk then
    Result := ClickVerdict
  else
    Result := gvOk;
end;

function TFakeDevice.HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
begin
  Inc(HoverCount);
  Result := gvOk;
end;

function TFakeDevice.SendUnicodeText(const AText: string): TGuiGateVerdict;
begin
  SetLength(TypedTexts, Length(TypedTexts) + 1);
  TypedTexts[High(TypedTexts)] := AText;
  Result := gvOk;
end;

function TFakeDevice.PasteWithGuard(const AText: string;
  const AGuard: IClipboardGuard; ARestoreDelayMs: Cardinal): TGuiGateVerdict;
begin
  Inc(PasteCount);
  SetLength(TypedTexts, Length(TypedTexts) + 1);
  TypedTexts[High(TypedTexts)] := AText;
  Result := gvOk;
end;

function TFakeDevice.SendShortcut(const AVkModifiers: TArray<Word>;
  AKey: Word): TGuiGateVerdict;
begin
  Inc(ShortcutCount);
  Result := gvOk;
end;

{ TFakeLocator }

constructor TFakeLocator.Create(AKind: TGuiLocatorKind);
begin
  inherited Create;
  Kind := AKind;
  Verdict := gvOk;
  Point := TPoint.Create(110, 120);
  Rect := TRect.Create(100, 110, 140, 150);
  Msg := '';
end;

function TFakeLocator.GetKind: TGuiLocatorKind;
begin
  Result := Kind;
end;

function TFakeLocator.Locate(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
begin
  Inc(CallCount);
  APoint := Point;
  ARect := Rect;
  AMessage := Msg;
  Result := Verdict;
end;

{ TTestEnv }

constructor TTestEnv.Create;
begin
  inherited Create;
  FillChar(Fingerprint, SizeOf(Fingerprint), 0);
  Fingerprint.WindowHandle := NativeUInt($1234);
  Fingerprint.WindowRect := TRect.Create(0, 0, 800, 600);
  Fingerprint.ProcessExeName := 'da001-host.exe';
  Fingerprint.WindowClass := 'Da001HostWnd';
  Fingerprint.DpiScalePct := 100;
end;

function TTestEnv.Provider(const ABundle: TGuiProfileBundle;
  out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
begin
  AEnv := Fingerprint;
  AMessage := '';
  Result := gvOk;
end;

function Sha256HexOf(const AData: TBytes): string;
begin
  Result := THashUtils.HashToHex(AData);
end;

function FakeText(const AText: string): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes(AText);
end;

function MakeControlJson(const AKey, ARisk, ALocatorKind: string): string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('control_key', AKey);
    LObj.AddPair('risk_level', ARisk);
    LObj.AddPair('locator_kind', ALocatorKind);
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function MakeProfileJson(const AProfileKey: string; AGeneration: Int64;
  const AControlsJson: string; const ATrustTier: string;
  const APromotionStage: string; const ACalibratorId: string;
  const AApproverId: string): string;
var
  LObj, LAbi: TJSONObject;
  LControls: TJSONArray;
  LVal: TJSONValue;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('profile_key', AProfileKey);
    LObj.AddPair('app_id', 'da001-app');
    LObj.AddPair('version', '1.0');
    LObj.AddPair('generation', TJSONNumber.Create(AGeneration));
    LObj.AddPair('locator_strategy', 'visual_map');
    LObj.AddPair('process_exe_name', 'da001-host.exe');
    LObj.AddPair('window_class', 'Da001HostWnd');
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(100));
    LObj.AddPair('expected_w', TJSONNumber.Create(800));
    LObj.AddPair('expected_h', TJSONNumber.Create(600));
    LObj.AddPair('os_major', TJSONNumber.Create(10));
    if ATrustTier <> '' then
      LObj.AddPair('trust_tier', ATrustTier);
    if APromotionStage <> '' then
      LObj.AddPair('promotion_stage', APromotionStage)
    else if (ATrustTier = 'local_dev') or (ATrustTier = 'user_self') then
      { local_dev / user_self 画像默认阶段（与 shared 库 CHECK 组合一致）。 }
      LObj.AddPair('promotion_stage', 'local_approved')
    else if ATrustTier = 'prod' then
      LObj.AddPair('promotion_stage', 'prod');
    if ACalibratorId <> '' then
      LObj.AddPair('calibrator_id', ACalibratorId)
    else if ATrustTier = 'prod' then
      { D11：prod 双查要求 calibrator_id 非空且 ≠ approver_id，夹具给默认标定人。 }
      LObj.AddPair('calibrator_id', 'test-calibrator');
    if AApproverId <> '' then
      LObj.AddPair('approver_id', AApproverId)
    else
      { D11 前置：prod 画像必须带 approver_id；夹具默认给一个真实审批人
        （显式传 ' ' 可触发空审批拒绝用例，Trim 后为空）。 }
      LObj.AddPair('approver_id', 'test-approver');
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(0));
    LObj.AddPair('abi', LAbi);
    LVal := TJSONObject.ParseJSONValue(AControlsJson);
    if LVal is TJSONArray then
      LObj.AddPair('controls', TJSONArray(LVal))
    else
    begin
      LControls := TJSONArray.Create;
      LControls.AddElement(LVal);
      LObj.AddPair('controls', LControls);
    end;
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function BuildPack(const AProfileJson: string; AGeneration: Int64;
  const AKeyId: string; AExpiresInDays: Integer; ACorruptSignature: Boolean;
  const AExtraTemplatesJson: string; const ATemplateBytes: TBytes): TBytes;
var
  LManifest, LSigning, LFile: TJSONObject;
  LFiles: TJSONArray;
  LSigner: TRSASigner;
  LSignature: string;
  LCanon: string;
  LZip: TZipFile;
  LMs: TMemoryStream;
  LProfileBytes, LManifestBytes, LBytes: TBytes;
  LPair: TJSONPair;
  LTmp: TMemoryStream;
begin
  LProfileBytes := FakeText(AProfileJson);
  LManifest := TJSONObject.Create;
  try
    LManifest.AddPair('signing_key_id', AKeyId);
    LManifest.AddPair('algorithm', CManifestAlgorithmRsaSha256);
    LManifest.AddPair('generation', TJSONNumber.Create(AGeneration));
    LManifest.AddPair('issued_at',
      DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True));
    LManifest.AddPair('expires_at',
      DateToISO8601(IncDay(TTimeZone.Local.ToUniversalTime(Now),
      AExpiresInDays), True));
    LFiles := TJSONArray.Create;
    LFile := TJSONObject.Create;
    LFile.AddPair('path', 'profile.json');
    LFile.AddPair('sha256', Sha256HexOf(LProfileBytes));
    LFiles.AddElement(LFile);
    LManifest.AddPair('files', LFiles);
    { 签名数据 = 去掉 signature 后的 JCS 规范化（与 ManifestVerifier 同口径） }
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
        raise Exception.Create('测试私钥加载失败: ' + LSigner.LastError);
      LSignature := LSigner.Sign(LCanon);
    finally
      LSigner.Free;
    end;
    if LSignature = '' then
      raise Exception.Create('测试签名失败');
    if ACorruptSignature then
      LSignature := 'AAAA' + Copy(LSignature, 5, Length(LSignature));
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
      LBytes := LProfileBytes;
      LMs.Position := 0; { dummy to keep compiler quiet on unused paths }
      LMs.Position := LMs.Size;
      LTmp := TMemoryStream.Create;
      try
        LTmp.Write(LProfileBytes, Length(LProfileBytes));
        LTmp.Position := 0;
        LZip.Add(LTmp, 'profile.json');
      finally
        LTmp.Free;
      end;
      LTmp := TMemoryStream.Create;
      try
        LTmp.Write(LManifestBytes, Length(LManifestBytes));
        LTmp.Position := 0;
        LZip.Add(LTmp, 'manifest.json');
      finally
        LTmp.Free;
      end;
      if Length(ATemplateBytes) > 0 then
      begin
        { AExtraTemplatesJson 是模板条目名（manifest files 追加由调用方无法注入，
          此处仅向包内放文件；验签只验 files 清单内哈希，额外条目经 InstallPack 落盘。 }
        LTmp := TMemoryStream.Create;
        try
          LTmp.Write(ATemplateBytes, Length(ATemplateBytes));
          LTmp.Position := 0;
          LZip.Add(LTmp, AExtraTemplatesJson);
        finally
          LTmp.Free;
        end;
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

function NewTestStore(out ASharedDir: string): TGuiProfileStore;
begin
  ASharedDir := TPath.Combine(TPath.GetTempPath,
    'da001-' + FormatDateTime('yyyymmddhhnnss', Now) + '-' +
    IntToStr(Random(1000000)));
  TDirectory.CreateDirectory(ASharedDir);
  Result := TGuiProfileStore.Create(
    TPath.Combine(ASharedDir, 'shared.db'),
    TPath.Combine(ASharedDir, 'consumer.db'));
  Result.AddTrustedKey(Da001TestKeyId, TEST_PUBLIC_PEM);
  Result.EnsureSchemas;
  { V3.1 老板裁决 #4 默认开启官方 30 天撤销快照强制门禁，测试夹具默认植入当前有效快照。 }
  Result.RecordRevocationSnapshotSync(1, FakeText('test-rev-snap'),
    IncSecond(TTimeZone.Local.ToUniversalTime(Now), -60));
end;

function InstallAndLoad(AStore: TGuiProfileStore; const APack: TBytes;
  const AProfileKey: string; out ABundle: TGuiProfileBundle;
  out AMessage: string): TGuiGateVerdict;
begin
  Result := AStore.InstallPack(APack, AMessage);
  if Result <> gvOk then Exit;
  Result := AStore.LoadVerifiedProfile(AProfileKey, TTimeZone.Local.ToUniversalTime(Now), ABundle,
    Result, AMessage);
end;

end.

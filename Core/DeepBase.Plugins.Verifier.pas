{ ============================================================================
  DeepBase.Plugins.Verifier - DLL 加载前完整性校验（SHA-256 白名单 / 签名清单）

  法源：docs/77.extend.PluginHotReload §7（签名校验用例）
        docs/77a.adr.Plugin-ABI-and-Lifetime §4（校验逻辑归口 Verifier）

  安全纪律：
  - 严格模式（默认）：DLL 未注册可信 SHA-256 或哈希不匹配 -> 拒载；
  - TSignedManifestDllTrustVerifier：复用 TManifestVerifier（RSA-SHA256 + JCS
    + generation 防回滚 + 有效期 + 信任根公钥注入）+ SHA-256 校验，实现
    IDeepBaseDllTrustVerifier，供单 EXE 宿主免商业证书验证外部业务 DLL；
  - 哈希用真实 SHA-256（RTL System.Hash.THashSHA2），拒绝一切弱哈希。
  ============================================================================ }

unit DeepBase.Plugins.Verifier;

interface

uses
  System.SysUtils, System.SyncObjs, System.Generics.Collections,
  DeepBase.Plugin, DeepBase.Gate.Verdict, DeepBase.Manifest.Verifier;

type
  { DLL 签名验证失败异常（宿主必须让它穿透，不得吞掉后继续加载） }
  EPluginVerificationError = class(Exception)
  end;

  TPluginVerifyAlertEvent = procedure(const ADllPath: string;
    const AReason: string) of object;

  IPluginVerifier = interface
    ['{C4D91B0A-6E2F-4A57-9C38-20B7F5A1D6E3}']
    { 校验通过返回 True；严格模式下未注册/不匹配抛 EPluginVerificationError }
    function VerifyPlugin(const ADllPath: string): Boolean;
    procedure RegisterTrustedHash(const ADllName, AHashHex: string);
    procedure UnregisterHash(const ADllName: string);
    function GetTrustedHash(const ADllName: string): string;
    { 从 plugin_manifest.json（77 §S0 包格式）批量导入 DLL 哈希白名单 }
    procedure LoadWhitelistFromManifest(const AManifestJsonPath: string);
    procedure ClearAllTrustedHashes;
  end;

  TPluginVerifier = class(TInterfacedObject, IPluginVerifier)
  private
    FLock: TCriticalSection;
    { key = DLL 文件名（不含路径，不区分大小写），value = 小写 hex SHA-256 }
    FTrustedHashes: TDictionary<string, string>;
    FStrictMode: Boolean;
    FOnAlert: TPluginVerifyAlertEvent;
    function NormalizeName(const ADllPath: string): string;
    procedure Alert(const ADllPath, AReason: string);
  public
    constructor Create;
    destructor Destroy; override;

    function VerifyPlugin(const ADllPath: string): Boolean;
    procedure RegisterTrustedHash(const ADllName, AHashHex: string);
    procedure UnregisterHash(const ADllName: string);
    function GetTrustedHash(const ADllName: string): string;
    procedure LoadWhitelistFromManifest(const AManifestJsonPath: string);
    procedure ClearAllTrustedHashes;

    { 严格模式：未注册即拒载（默认 True）。宽松模式仅用于过渡期宿主。 }
    property StrictMode: Boolean read FStrictMode write FStrictMode;
    property OnAlert: TPluginVerifyAlertEvent
      read FOnAlert write FOnAlert;
  end;

  { ==========================================================================
    TSignedManifestDllTrustVerifier - 单 EXE 外部业务 DLL 签名清单验证器
    校验流程（Fail-Closed）：
      1. 检查 DLL 与签名清单文件存在，且已注入至少一个信任根 RSA 公钥；
      2. 经 TManifestVerifier 验证清单 RSA-SHA256 签名（JCS 规范化）、
         generation 防回滚与有效期窗口；
      3. 在已验签清单的 plugins 节点（支持对象映射或数组）中查找目标 DLL；
      4. 比对目标 DLL 磁盘文件的真实 SHA-256，不匹配一律拒载。
    ========================================================================== }
  TVerifyFailureCategory = (
    vfcNone,
    vfcSignatureOrTamper,
    vfcExpired,
    vfcClockSkew,
    vfcUntrustedKey,
    vfcIncompatibleHost,
    vfcSchemaOrFileSet
  );

  TSignedManifestDllTrustVerifier = class(TInterfacedObject,
    IDeepBaseDllTrustVerifier, IDeepBaseArtifactBytesVerifier)
  private
    FLock: TCriticalSection;
    FManifestVerifier: TManifestVerifier;
    FManifestPath: string;
    FMinGeneration: Int64;
    FAllowExpired: Boolean;
    FExpectedKeyUsage: string;
    FExpectedArtifactType: string;
    FExpectedAppId: string;
    FRequireAppIdMatch: Boolean;
    FExpectedChannel: string;
    FHostVersion: string;
    FNowProvider: TFunc<TDateTime>;
    FLastFailureCategory: TVerifyFailureCategory;
    function ClassifyManifestError(const AError: string): TVerifyFailureCategory;
    function ResolveManifestPath(const AArtifactPath: string): string;
    function CheckManifestClaims(const AMeta: TManifestMetadata; out AReason: string): Boolean;
    function ParseManifestArtifactMap(const AManifestJson: string;
      out AArtifacts: TDictionary<string, string>; out AReason: string): Boolean;
    function VerifyManifestAndFindHash(const AArtifactPath: string;
      out AExpectedSha256, AReason: string): Boolean;
    function FindExpectedSha256(const AManifestJson, AArtifactFileName: string;
      out AExpectedSha256, AReason: string): Boolean;
  public
    constructor Create(const AManifestPath: string = ''; AMinGeneration: Int64 = 0);
    destructor Destroy; override;

    procedure AddTrustedKey(const AKeyId, APem: string);
    procedure ClearTrustedKeys;

    function VerifyDllTrust(const ADllPath: string; out AReason: string): Boolean;
    function VerifyArtifactBytes(const APath: string; AMaxBytes: Integer;
      out AVerifiedBytes: TBytes; out AReason: string): Boolean;
    function VerifyDirectoryExactFileSet(const ADirPath: string;
      out AManifestMeta: TManifestMetadata; out AReason: string): Boolean;

    property ManifestPath: string read FManifestPath write FManifestPath;
    property MinGeneration: Int64 read FMinGeneration write FMinGeneration;
    property AllowExpired: Boolean read FAllowExpired write FAllowExpired;
    property ExpectedKeyUsage: string read FExpectedKeyUsage write FExpectedKeyUsage;
    property ExpectedArtifactType: string read FExpectedArtifactType write FExpectedArtifactType;
    property ExpectedAppId: string read FExpectedAppId write FExpectedAppId;
    property RequireAppIdMatch: Boolean read FRequireAppIdMatch write FRequireAppIdMatch;
    property ExpectedChannel: string read FExpectedChannel write FExpectedChannel;
    property HostVersion: string read FHostVersion write FHostVersion;
    property NowProvider: TFunc<TDateTime> read FNowProvider write FNowProvider;
    property LastFailureCategory: TVerifyFailureCategory read FLastFailureCategory;
  end;

{ 全局单例访问（宿主启动期初始化白名单，Manager 加载期调用校验） }
function PluginVerifier: IPluginVerifier;
procedure SetPluginVerifier(const AVerifier: IPluginVerifier);

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.Classes, System.IOUtils, System.JSON, System.Hash,
  DeepBase.Plugin.UI.Types, DeepBase.Plugin.OfficialKeys;

var
  GVerifierLock: TCriticalSection;
  GVerifier: IPluginVerifier;

function PluginVerifier: IPluginVerifier;
begin
  GVerifierLock.Enter;
  try
    if GVerifier = nil then
      GVerifier := TPluginVerifier.Create;
    Result := GVerifier;
  finally
    GVerifierLock.Leave;
  end;
end;

procedure SetPluginVerifier(const AVerifier: IPluginVerifier);
begin
  GVerifierLock.Enter;
  try
    GVerifier := AVerifier;
  finally
    GVerifierLock.Leave;
  end;
end;

{ TPluginVerifier }

constructor TPluginVerifier.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FTrustedHashes := TDictionary<string, string>.Create;
  FStrictMode := True;
end;

destructor TPluginVerifier.Destroy;
begin
  FTrustedHashes.Free;
  FLock.Free;
  inherited;
end;

function TPluginVerifier.NormalizeName(const ADllPath: string): string;
begin
  Result := LowerCase(ExtractFileName(ADllPath));
end;

procedure TPluginVerifier.Alert(const ADllPath, AReason: string);
begin
  if Assigned(FOnAlert) then
    FOnAlert(ADllPath, AReason);
end;

function TPluginVerifier.VerifyPlugin(const ADllPath: string): Boolean;
var
  LName, LExpectedHash, LActualHash: string;
begin
  if not FileExists(ADllPath) then
    raise EPluginVerificationError.Create('DLL 文件不存在：' + ADllPath);

  LName := NormalizeName(ADllPath);
  FLock.Enter;
  try
    LExpectedHash := '';
    FTrustedHashes.TryGetValue(LName, LExpectedHash);
  finally
    FLock.Leave;
  end;

  if LExpectedHash = '' then
  begin
    if FStrictMode then
    begin
      Alert(ADllPath, '未注册可信 SHA-256，严格模式拒载');
      raise EPluginVerificationError.Create(
        'DLL 未注册可信哈希（严格模式拒载）：' + LName);
    end;
    Alert(ADllPath, '未注册可信 SHA-256，宽松模式放行（过渡期）');
    Exit(True);
  end;

  LActualHash := LowerCase(THashSHA2.GetHashStringFromFile(ADllPath));
  if SameText(LExpectedHash, LActualHash) then
    Exit(True);

  Alert(ADllPath, Format('SHA-256 不匹配（期望 %s，实际 %s），疑似篡改',
    [LExpectedHash, LActualHash]));
  raise EPluginVerificationError.Create(
    Format('DLL 签名校验失败（SHA-256 不匹配）：%s', [ADllPath]));
end;

procedure TPluginVerifier.RegisterTrustedHash(const ADllName,
  AHashHex: string);
begin
  FLock.Enter;
  try
    FTrustedHashes.AddOrSetValue(LowerCase(ADllName), LowerCase(AHashHex));
  finally
    FLock.Leave;
  end;
end;

procedure TPluginVerifier.UnregisterHash(const ADllName: string);
begin
  FLock.Enter;
  try
    FTrustedHashes.Remove(LowerCase(ADllName));
  finally
    FLock.Leave;
  end;
end;

function TPluginVerifier.GetTrustedHash(const ADllName: string): string;
begin
  FLock.Enter;
  try
    if not FTrustedHashes.TryGetValue(LowerCase(ADllName), Result) then
      Result := '';
  finally
    FLock.Leave;
  end;
end;

procedure TPluginVerifier.LoadWhitelistFromManifest(
  const AManifestJsonPath: string);
var
  LRoot: TJSONValue;
  LPlugins: TJSONArray;
  LItem: TJSONObject;
  LName, LHash: string;
  I: Integer;
begin
  if not FileExists(AManifestJsonPath) then
    raise EPluginVerificationError.Create(
      'plugin_manifest.json 不存在：' + AManifestJsonPath);

  LRoot := TJSONObject.ParseJSONValue(
    TFile.ReadAllText(AManifestJsonPath, TEncoding.UTF8));
  if LRoot = nil then
    raise EPluginVerificationError.Create(
      'plugin_manifest.json 解析失败：' + AManifestJsonPath);
  try
    { 格式见 77 §S0：plugins 数组，每项含 name/dll/sha256 字段 }
    if not (LRoot is TJSONObject) then
      Exit;
    if not TJSONObject(LRoot).TryGetValue<TJSONArray>('plugins', LPlugins) then
      Exit;
    for I := 0 to LPlugins.Count - 1 do
    begin
      if not (LPlugins.Items[I] is TJSONObject) then
        Continue;
      LItem := TJSONObject(LPlugins.Items[I]);
      if LItem.TryGetValue<string>('dll', LName) and
         LItem.TryGetValue<string>('sha256', LHash) then
        RegisterTrustedHash(ExtractFileName(LName), LHash);
    end;
  finally
    LRoot.Free;
  end;
end;

procedure TPluginVerifier.ClearAllTrustedHashes;
begin
  FLock.Enter;
  try
    FTrustedHashes.Clear;
  finally
    FLock.Leave;
  end;
end;

{ TSignedManifestDllTrustVerifier }

constructor TSignedManifestDllTrustVerifier.Create(const AManifestPath: string;
  AMinGeneration: Int64);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FManifestVerifier := TManifestVerifier.Create;
  FManifestPath := AManifestPath;
  FMinGeneration := AMinGeneration;
  FAllowExpired := True;
  FExpectedKeyUsage := '';
  FExpectedArtifactType := '';
  FExpectedAppId := '';
  FRequireAppIdMatch := False;
  FExpectedChannel := '';
  FHostVersion := '';
  FNowProvider := nil;
  FLastFailureCategory := vfcNone;
end;

function TSignedManifestDllTrustVerifier.ClassifyManifestError(
  const AError: string): TVerifyFailureCategory;
var
  LLow: string;
begin
  LLow := LowerCase(AError);
  if Pos('expired', LLow) > 0 then
    Result := vfcExpired
  else if Pos('not yet valid', LLow) > 0 then
    Result := vfcClockSkew
  else if (Pos('not in trusted keyset', LLow) > 0) or
          (Pos('missing signing_key_id', LLow) > 0) or
          (Pos('no trusted', LLow) > 0) then
    Result := vfcUntrustedKey
  else if (Pos('host version', LLow) > 0) or
          (Pos('min_host_version', LLow) > 0) or
          (Pos('max_host_version', LLow) > 0) then
    Result := vfcIncompatibleHost
  else if (Pos('signature', LLow) > 0) or
          (Pos('sha-256', LLow) > 0) or
          (Pos('algorithm', LLow) > 0) or
          (Pos('generation', LLow) > 0) then
    Result := vfcSignatureOrTamper
  else
    Result := vfcSchemaOrFileSet;
end;

destructor TSignedManifestDllTrustVerifier.Destroy;
begin
  FManifestVerifier.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TSignedManifestDllTrustVerifier.AddTrustedKey(const AKeyId, APem: string);
begin
  FLock.Enter;
  try
    FManifestVerifier.AddTrustedKey(AKeyId, APem);
  finally
    FLock.Leave;
  end;
end;

procedure TSignedManifestDllTrustVerifier.ClearTrustedKeys;
begin
  FLock.Enter;
  try
    FManifestVerifier.ClearTrustedKeys;
  finally
    FLock.Leave;
  end;
end;

function IsSafeManifestEntryFileName(const AName: string): Boolean;
begin
  Result := False;
  if (Trim(AName) = '') or (AName <> Trim(AName)) then
    Exit;
  if (Pos('..', AName) > 0) or (Pos('/', AName) > 0) or (Pos('\', AName) > 0) or
     (Pos(':', AName) > 0) then
    Exit;
  Result := SameText(ExtractFileName(AName), AName);
end;

function TSignedManifestDllTrustVerifier.ResolveManifestPath(
  const AArtifactPath: string): string;
begin
  if FManifestPath <> '' then
    Result := FManifestPath
  else
    Result := TPath.Combine(ExtractFilePath(AArtifactPath), 'plugins.manifest.json');
end;

function TSignedManifestDllTrustVerifier.CheckManifestClaims(
  const AMeta: TManifestMetadata; out AReason: string): Boolean;
begin
  Result := False;
  AReason := '';
  if (FExpectedArtifactType <> '') and (not SameText(AMeta.ArtifactType, FExpectedArtifactType)) then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    AReason := Format('Unexpected artifact_type "%s" (expected "%s")',
      [AMeta.ArtifactType, FExpectedArtifactType]);
    Exit;
  end;
  if (FExpectedKeyUsage <> '') and (not SameText(AMeta.KeyUsage, FExpectedKeyUsage)) then
  begin
    FLastFailureCategory := vfcUntrustedKey;
    AReason := Format('Unexpected key_usage "%s" (expected "%s")',
      [AMeta.KeyUsage, FExpectedKeyUsage]);
    Exit;
  end;
  if FExpectedAppId <> '' then
  begin
    if FRequireAppIdMatch then
    begin
      if not SameText(AMeta.AppId, FExpectedAppId) then
      begin
        FLastFailureCategory := vfcSchemaOrFileSet;
        AReason := Format('Manifest app_id "%s" does not match host "%s"',
          [AMeta.AppId, FExpectedAppId]);
        Exit;
      end;
    end
    else if (AMeta.AppId <> '') and (AMeta.AppId <> '*') and
            (not SameText(AMeta.AppId, FExpectedAppId)) then
    begin
      FLastFailureCategory := vfcSchemaOrFileSet;
      AReason := Format('Manifest app_id "%s" does not match host "%s"',
        [AMeta.AppId, FExpectedAppId]);
      Exit;
    end;
  end;
  if (FExpectedChannel <> '') and (not SameText(AMeta.Channel, FExpectedChannel)) then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    AReason := Format('Manifest channel "%s" does not match expected "%s"',
      [AMeta.Channel, FExpectedChannel]);
    Exit;
  end;
  if not IsHostVersionRangeValid(AMeta.MinHostVersion, AMeta.MaxHostVersion) then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    AReason := Format('Invalid host version range min_host_version="%s" max_host_version="%s"',
      [AMeta.MinHostVersion, AMeta.MaxHostVersion]);
    Exit;
  end;
  if (FHostVersion <> '') and
     (not IsHostVersionCompatible(FHostVersion, AMeta.MinHostVersion, AMeta.MaxHostVersion)) then
  begin
    FLastFailureCategory := vfcIncompatibleHost;
    AReason := Format('Host version %s is incompatible with [%s, %s]',
      [FHostVersion, AMeta.MinHostVersion, AMeta.MaxHostVersion]);
    Exit;
  end;
  Result := True;
end;

function TSignedManifestDllTrustVerifier.ParseManifestArtifactMap(
  const AManifestJson: string; out AArtifacts: TDictionary<string, string>;
  out AReason: string): Boolean;
var
  LRoot, LPluginsVal: TJSONValue;
  LObj, LItemObj: TJSONObject;
  LArr: TJSONArray;
  LPair: TJSONPair;
  I: Integer;
  LDllName, LFileName, LEntryName, LNormName, LHash: string;
  LHasDll, LHasFile: Boolean;
begin
  Result := False;
  AReason := '';
  AArtifacts := TDictionary<string, string>.Create;
  LRoot := TJSONObject.ParseJSONValue(AManifestJson);
  if LRoot = nil then
  begin
    AArtifacts.Free;
    AArtifacts := nil;
    AReason := 'Failed to parse plugin manifest JSON';
    Exit;
  end;
  try
    if not (LRoot is TJSONObject) then
    begin
      AReason := 'Plugin manifest root must be a JSON object';
      Exit;
    end;
    LPluginsVal := TJSONObject(LRoot).GetValue('plugins');
    if LPluginsVal = nil then
    begin
      AReason := 'Plugin manifest missing plugins node';
      Exit;
    end;

    if LPluginsVal is TJSONObject then
    begin
      LObj := TJSONObject(LPluginsVal);
      for I := 0 to LObj.Count - 1 do
      begin
        LPair := LObj.Pairs[I];
        if not (LPair.JsonValue is TJSONObject) then
        begin
          AReason := 'Manifest plugin entry must be a JSON object';
          Exit;
        end;
        LItemObj := TJSONObject(LPair.JsonValue);
        LDllName := '';
        LFileName := '';
        LHasDll := LItemObj.TryGetValue<string>('dll', LDllName);
        LHasFile := LItemObj.TryGetValue<string>('file', LFileName);
        if LHasDll and LHasFile then
        begin
          AReason := 'Manifest plugin entry must not specify both dll and file';
          Exit;
        end;
        if LHasDll then
          LEntryName := LDllName
        else if LHasFile then
          LEntryName := LFileName
        else
          LEntryName := LPair.JsonString.Value;

        if not IsSafeManifestEntryFileName(LEntryName) then
        begin
          AReason := 'Unsafe plugin filename in signed manifest: ' + LEntryName;
          Exit;
        end;
        LNormName := LowerCase(LEntryName);
        if AArtifacts.ContainsKey(LNormName) then
        begin
          AReason := 'Duplicate normalized plugin filename in manifest: ' + LEntryName;
          Exit;
        end;
        if (not LItemObj.TryGetValue<string>('sha256', LHash)) or
           (Length(Trim(LHash)) <> 64) then
        begin
          AReason := 'Invalid SHA-256 length in signed manifest for: ' + LEntryName;
          Exit;
        end;
        AArtifacts.Add(LNormName, LowerCase(Trim(LHash)));
      end;
      Result := True;
    end
    else if LPluginsVal is TJSONArray then
    begin
      LArr := TJSONArray(LPluginsVal);
      for I := 0 to LArr.Count - 1 do
      begin
        if not (LArr.Items[I] is TJSONObject) then
        begin
          AReason := 'Manifest plugin entry must be a JSON object';
          Exit;
        end;
        LItemObj := TJSONObject(LArr.Items[I]);
        LDllName := '';
        LFileName := '';
        LHasDll := LItemObj.TryGetValue<string>('dll', LDllName);
        LHasFile := LItemObj.TryGetValue<string>('file', LFileName);
        if LHasDll and LHasFile then
        begin
          AReason := 'Manifest plugin entry must not specify both dll and file';
          Exit;
        end;
        if LHasDll then
          LEntryName := LDllName
        else if LHasFile then
          LEntryName := LFileName
        else
        begin
          AReason := 'Manifest plugin entry missing dll/file field';
          Exit;
        end;

        if not IsSafeManifestEntryFileName(LEntryName) then
        begin
          AReason := 'Unsafe plugin filename in signed manifest: ' + LEntryName;
          Exit;
        end;
        LNormName := LowerCase(LEntryName);
        if AArtifacts.ContainsKey(LNormName) then
        begin
          AReason := 'Duplicate normalized plugin filename in manifest: ' + LEntryName;
          Exit;
        end;
        if (not LItemObj.TryGetValue<string>('sha256', LHash)) or
           (Length(Trim(LHash)) <> 64) then
        begin
          AReason := 'Invalid SHA-256 length in signed manifest for: ' + LEntryName;
          Exit;
        end;
        AArtifacts.Add(LNormName, LowerCase(Trim(LHash)));
      end;
      Result := True;
    end
    else
      AReason := 'Plugin manifest plugins node must be an object or array';
  finally
    LRoot.Free;
    if not Result then
    begin
      AArtifacts.Free;
      AArtifacts := nil;
    end;
  end;
end;

function TSignedManifestDllTrustVerifier.FindExpectedSha256(
  const AManifestJson, AArtifactFileName: string;
  out AExpectedSha256, AReason: string): Boolean;
var
  LMap: TDictionary<string, string>;
begin
  Result := False;
  AExpectedSha256 := '';
  AReason := '';
  if not ParseManifestArtifactMap(AManifestJson, LMap, AReason) then
    Exit;
  try
    if LMap.TryGetValue(LowerCase(AArtifactFileName), AExpectedSha256) then
      Result := AExpectedSha256 <> '';
  finally
    LMap.Free;
  end;
end;

function TSignedManifestDllTrustVerifier.VerifyManifestAndFindHash(
  const AArtifactPath: string; out AExpectedSha256, AReason: string): Boolean;
var
  LManifestFile, LManifestJson, LFileName, LStrictErr: string;
  LVerdict: TGateVerdict;
  LMeta: TManifestMetadata;
begin
  Result := False;
  AExpectedSha256 := '';
  AReason := '';

  if not FManifestVerifier.HasTrustedKeys then
  begin
    FLastFailureCategory := vfcUntrustedKey;
    AReason := 'No trusted RSA signing keys configured for plugin manifest';
    Exit;
  end;

  LManifestFile := ResolveManifestPath(AArtifactPath);
  if not FileExists(LManifestFile) then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    AReason := 'Signed plugin manifest not found: ' + LManifestFile;
    Exit;
  end;

  try
    if TFile.GetSize(LManifestFile) > DBP_MAX_MANIFEST_BYTES then
    begin
      FLastFailureCategory := vfcSchemaOrFileSet;
      AReason := Format('Plugin manifest exceeds max size (%d bytes): %s',
        [DBP_MAX_MANIFEST_BYTES, LManifestFile]);
      Exit;
    end;
    LManifestJson := TFile.ReadAllText(LManifestFile, TEncoding.UTF8);
  except
    on E: Exception do
    begin
      FLastFailureCategory := vfcSchemaOrFileSet;
      AReason := 'Failed to read plugin manifest: ' + E.Message;
      Exit;
    end;
  end;

  if not ValidateJsonStrict(LManifestJson, DBP_MAX_MANIFEST_BYTES, DBP_MAX_JSON_DEPTH, LStrictErr) then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    AReason := 'Signed manifest rejected (strict JSON gate): ' + LStrictErr;
    Exit;
  end;

  try
    if Assigned(FNowProvider) then
      LVerdict := FManifestVerifier.VerifyManifest(LManifestJson, FMinGeneration, FNowProvider(), FAllowExpired, LMeta)
    else
      LVerdict := FManifestVerifier.VerifyManifest(LManifestJson, FMinGeneration, TManifestVerifier.CurrentUtcTime, FAllowExpired, LMeta);
  except
    on E: Exception do
    begin
      FLastFailureCategory := ClassifyManifestError(E.Message);
      AReason := 'Manifest verification error: ' + E.Message;
      Exit;
    end;
  end;

  if not LVerdict.IsApproved then
  begin
    FLastFailureCategory := ClassifyManifestError(FManifestVerifier.LastError);
    AReason := 'Signed manifest rejected: ' + FManifestVerifier.LastError;
    Exit;
  end;

  if not CheckManifestClaims(LMeta, AReason) then
    Exit;

  LFileName := ExtractFileName(AArtifactPath);
  if not FindExpectedSha256(LManifestJson, LFileName, AExpectedSha256, AReason) then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    if AReason = '' then
      AReason := 'Artifact is not listed in signed manifest: ' + LFileName;
    Exit;
  end;

  if Length(AExpectedSha256) <> 64 then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    AReason := 'Invalid SHA-256 length in signed manifest for: ' + LFileName;
    Exit;
  end;

  Result := True;
end;

function TSignedManifestDllTrustVerifier.VerifyDllTrust(const ADllPath: string;
  out AReason: string): Boolean;
var
  LDllFileName, LExpectedHash, LActualHash: string;
begin
  Result := False;
  AReason := '';
  FLastFailureCategory := vfcNone;

  if not FileExists(ADllPath) then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    AReason := 'DLL file does not exist: ' + ADllPath;
    Exit;
  end;

  FLock.Enter;
  try
    if not VerifyManifestAndFindHash(ADllPath, LExpectedHash, AReason) then
      Exit;

    LDllFileName := ExtractFileName(ADllPath);
    try
      LActualHash := LowerCase(THashSHA2.GetHashStringFromFile(ADllPath));
    except
      on E: Exception do
      begin
        FLastFailureCategory := vfcSchemaOrFileSet;
        AReason := Format('Failed to hash DLL %s: %s', [LDllFileName, E.Message]);
        Exit;
      end;
    end;
    if not SameText(LExpectedHash, LActualHash) then
    begin
      FLastFailureCategory := vfcSignatureOrTamper;
      AReason := Format('DLL SHA-256 mismatch for %s (expected %s, actual %s)',
        [LDllFileName, LExpectedHash, LActualHash]);
      Exit;
    end;

    Result := True;
  finally
    FLock.Leave;
  end;
end;

function TSignedManifestDllTrustVerifier.VerifyArtifactBytes(const APath: string;
  AMaxBytes: Integer; out AVerifiedBytes: TBytes; out AReason: string): Boolean;
var
  LExpectedHash, LActualHash, LFileName: string;
  LHasher: THashSHA2;
  {$IFDEF MSWINDOWS}
  LH: THandle;
  LSizeRec: LARGE_INTEGER;
  LTotalRead, LChunkRead: DWORD;
  LAttempt: Integer;
  {$ELSE}
  LFs: TFileStream;
  {$ENDIF}
begin
  Result := False;
  AVerifiedBytes := nil;
  AReason := '';
  FLastFailureCategory := vfcNone;

  if not FileExists(APath) then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    AReason := 'Artifact file does not exist: ' + APath;
    Exit;
  end;

  FLock.Enter;
  try
    if not VerifyManifestAndFindHash(APath, LExpectedHash, AReason) then
      Exit;

    LFileName := ExtractFileName(APath);
    {$IFDEF MSWINDOWS}
    for LAttempt := 1 to 3 do
    begin
      LH := CreateFileW(PChar(APath), GENERIC_READ, FILE_SHARE_READ, nil,
        OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
      if LH <> INVALID_HANDLE_VALUE then
        Break;
      if GetLastError <> ERROR_SHARING_VIOLATION then
        Break;
      Sleep(25 * LAttempt);
    end;
    if LH = INVALID_HANDLE_VALUE then
    begin
      AReason := Format('Failed to read-pin artifact %s (Win32 error %d)', [LFileName, GetLastError]);
      Exit;
    end;
    try
      if not GetFileSizeEx(LH, LSizeRec.QuadPart) then
      begin
        AReason := 'Failed to query artifact size: ' + LFileName;
        Exit;
      end;
      if (LSizeRec.QuadPart < 0) or ((AMaxBytes > 0) and (LSizeRec.QuadPart > AMaxBytes)) then
      begin
        AReason := Format('Artifact %s size (%d bytes) exceeds limit (%d bytes)',
          [LFileName, LSizeRec.QuadPart, AMaxBytes]);
        Exit;
      end;
      SetLength(AVerifiedBytes, Integer(LSizeRec.QuadPart));
      LTotalRead := 0;
      while LTotalRead < DWORD(Length(AVerifiedBytes)) do
      begin
        LChunkRead := 0;
        if (not ReadFile(LH, AVerifiedBytes[LTotalRead],
            DWORD(Length(AVerifiedBytes)) - LTotalRead, LChunkRead, nil)) or (LChunkRead = 0) then
        begin
          AVerifiedBytes := nil;
          AReason := 'Failed to read pinned artifact bytes: ' + LFileName;
          Exit;
        end;
        Inc(LTotalRead, LChunkRead);
      end;
    finally
      CloseHandle(LH);
    end;
    {$ELSE}
    LFs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
    try
      if (AMaxBytes > 0) and (LFs.Size > AMaxBytes) then
      begin
        AReason := Format('Artifact %s size (%d bytes) exceeds limit (%d bytes)',
          [LFileName, LFs.Size, AMaxBytes]);
        Exit;
      end;
      SetLength(AVerifiedBytes, LFs.Size);
      if LFs.Size > 0 then
        LFs.ReadBuffer(AVerifiedBytes[0], LFs.Size);
    finally
      LFs.Free;
    end;
    {$ENDIF}

    LHasher := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
    if Length(AVerifiedBytes) > 0 then
      LHasher.Update(AVerifiedBytes, Length(AVerifiedBytes));
    LActualHash := LowerCase(LHasher.HashAsString);
    if not SameText(LExpectedHash, LActualHash) then
    begin
      AVerifiedBytes := nil;
      FLastFailureCategory := vfcSignatureOrTamper;
      AReason := Format('Artifact SHA-256 mismatch for %s (expected %s, actual %s)',
        [LFileName, LExpectedHash, LActualHash]);
      Exit;
    end;

    Result := True;
  finally
    FLock.Leave;
  end;
end;

function TSignedManifestDllTrustVerifier.VerifyDirectoryExactFileSet(
  const ADirPath: string; out AManifestMeta: TManifestMetadata;
  out AReason: string): Boolean;
var
  LManifestFile, LManifestJson, LStrictErr, LItemPath, LItemName, LNormName, LExpectedHash, LActualHash: string;
  LVerdict: TGateVerdict;
  LArtifacts: TDictionary<string, string>;
  LDiskSeen: TDictionary<string, Boolean>;
  LDirs, LFiles: TArray<string>;
  LNow: TDateTime;
begin
  Result := False;
  AManifestMeta := Default(TManifestMetadata);
  AReason := '';
  FLastFailureCategory := vfcNone;

  if not TDirectory.Exists(ADirPath) then
  begin
    FLastFailureCategory := vfcSchemaOrFileSet;
    AReason := 'Generation directory does not exist: ' + ADirPath;
    Exit;
  end;

  FLock.Enter;
  try
    if not FManifestVerifier.HasTrustedKeys then
    begin
      FLastFailureCategory := vfcUntrustedKey;
      AReason := 'No trusted RSA signing keys configured for plugin manifest';
      Exit;
    end;

    LManifestFile := TPath.Combine(ADirPath, 'plugins.manifest.json');
    if not FileExists(LManifestFile) then
    begin
      FLastFailureCategory := vfcSchemaOrFileSet;
      AReason := 'Signed plugin manifest not found in directory: ' + LManifestFile;
      Exit;
    end;

    try
      if TFile.GetSize(LManifestFile) > DBP_MAX_MANIFEST_BYTES then
      begin
        FLastFailureCategory := vfcSchemaOrFileSet;
        AReason := Format('Plugin manifest exceeds max size (%d bytes)', [DBP_MAX_MANIFEST_BYTES]);
        Exit;
      end;
      LManifestJson := TFile.ReadAllText(LManifestFile, TEncoding.UTF8);
    except
      on E: Exception do
      begin
        FLastFailureCategory := vfcSchemaOrFileSet;
        AReason := 'Failed to read plugin manifest: ' + E.Message;
        Exit;
      end;
    end;

    if not ValidateJsonStrict(LManifestJson, DBP_MAX_MANIFEST_BYTES, DBP_MAX_JSON_DEPTH, LStrictErr) then
    begin
      FLastFailureCategory := vfcSchemaOrFileSet;
      AReason := 'Signed manifest rejected (strict JSON gate): ' + LStrictErr;
      Exit;
    end;

    if Assigned(FNowProvider) then
      LNow := FNowProvider()
    else
      LNow := TManifestVerifier.CurrentUtcTime;

    try
      LVerdict := FManifestVerifier.VerifyManifest(LManifestJson, FMinGeneration, LNow, FAllowExpired, AManifestMeta);
    except
      on E: Exception do
      begin
        FLastFailureCategory := ClassifyManifestError(E.Message);
        AReason := 'Manifest verification error: ' + E.Message;
        Exit;
      end;
    end;

    if not LVerdict.IsApproved then
    begin
      FLastFailureCategory := ClassifyManifestError(FManifestVerifier.LastError);
      AReason := 'Signed manifest rejected: ' + FManifestVerifier.LastError;
      Exit;
    end;

    if not CheckManifestClaims(AManifestMeta, AReason) then
      Exit;

    if not ParseManifestArtifactMap(LManifestJson, LArtifacts, AReason) then
    begin
      FLastFailureCategory := vfcSchemaOrFileSet;
      Exit;
    end;

    LDiskSeen := TDictionary<string, Boolean>.Create;
    try
      if IsPackOnlyChannel(AManifestMeta.Channel) then
      begin
        for LNormName in LArtifacts.Keys do
          if LNormName.EndsWith('.dll') then
          begin
            FLastFailureCategory := vfcSchemaOrFileSet;
            AReason := 'Native DLL forbidden on pack-only channel: ' + LNormName;
            Exit;
          end;
      end;

      LDirs := TDirectory.GetDirectories(ADirPath);
      if Length(LDirs) > 0 then
      begin
        FLastFailureCategory := vfcSchemaOrFileSet;
        AReason := 'Unexpected subdirectory inside immutable plugin generation dir: ' + ExtractFileName(LDirs[0]);
        Exit;
      end;

      LFiles := TDirectory.GetFiles(ADirPath);
      for LItemPath in LFiles do
      begin
        LItemName := ExtractFileName(LItemPath);
        if SameText(LItemName, 'plugins.manifest.json') then
          Continue;
        LNormName := LowerCase(LItemName);
        if not LArtifacts.TryGetValue(LNormName, LExpectedHash) then
        begin
          FLastFailureCategory := vfcSchemaOrFileSet;
          AReason := 'Undeclared extra file in plugin generation directory: ' + LItemName;
          Exit;
        end;
        if LDiskSeen.ContainsKey(LNormName) then
        begin
          FLastFailureCategory := vfcSchemaOrFileSet;
          AReason := 'Duplicate normalized file on disk: ' + LItemName;
          Exit;
        end;
        LDiskSeen.Add(LNormName, True);

        try
          LActualHash := LowerCase(THashSHA2.GetHashStringFromFile(LItemPath));
        except
          on E: Exception do
          begin
            FLastFailureCategory := vfcSchemaOrFileSet;
            AReason := Format('Failed to hash artifact %s: %s', [LItemName, E.Message]);
            Exit;
          end;
        end;
        if not SameText(LExpectedHash, LActualHash) then
        begin
          FLastFailureCategory := vfcSignatureOrTamper;
          AReason := Format('Artifact SHA-256 mismatch for %s (expected %s, actual %s)',
            [LItemName, LExpectedHash, LActualHash]);
          Exit;
        end;
      end;

      if LDiskSeen.Count <> LArtifacts.Count then
      begin
        FLastFailureCategory := vfcSchemaOrFileSet;
        AReason := Format('Missing declared artifact(s) in generation directory (found %d, expected %d)',
          [LDiskSeen.Count, LArtifacts.Count]);
        Exit;
      end;

      Result := True;
    finally
      LDiskSeen.Free;
      LArtifacts.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

initialization
  GVerifierLock := TCriticalSection.Create;

finalization
  GVerifier := nil;
  GVerifierLock.Free;

end.

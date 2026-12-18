{ ============================================================================
  DeepBase.LLM.Config - LLM Configuration & Host-Bound Credential Store
  ============================================================================ }

unit DeepBase.LLM.Config;

interface

uses
  System.SysUtils,
  System.JSON,
  System.Generics.Collections,
  DeepBase.LLM.Types,
  DeepBase.LLM.Codecs;

type
  TLLMConfigStore = class
  private
    FProviders: TList<TProviderConfig>;
    FTierModels: TDictionary<string, TArray<string>>;
    FKeys: TDictionary<string, string>;
    FKeyOrigins: TDictionary<string, string>;

    function DecryptKey(const AEncrypted: string): string;
    function EncryptKey(const APlain: string): string;
  public
    constructor Create;
    destructor Destroy; override;

    class function BuiltInTiers: TArray<TModelTier>; static;
    class function NormalizeTier(const ATier: string): string; static;
    class function ProviderCanRunWithoutKey(const AProvider: TProviderConfig): Boolean; static;

    // Provider management (with W3-05 endpoint origin binding)
    procedure AddProvider(const AConfig: TProviderConfig; const AApiKey: string);
    procedure RenameProvider(const AOldName: string; const AConfig: TProviderConfig; const AApiKey: string);
    procedure RemoveProvider(const AName: string);
    procedure SetProviderKey(const AName, AApiKey: string);
    function GetProvider(const AName: string; out AConfig: TProviderConfig): Boolean;
    function GetApiKey(const AProviderName: string): string;
    function GetAllProviders: TArray<TProviderConfig>;

    // Tier model management
    procedure SetTierModels(const ATier: string; const AModels: TArray<string>);
    function GetTierModels(const ATier: string): TArray<string>;
    procedure LoadTierModelsJson(const ATiersJson: string);

    // Persistence via DeepBase.Config
    procedure Save;
    procedure Load;
    function IsConfigured: Boolean;
    function IsFullyConfigured: Boolean;
  end;

implementation

uses
  System.StrUtils,
  DeepBase.Config
  {$IFDEF MSWINDOWS}
  , DeepBase.Security.DPAPI
  {$ENDIF};

{ TLLMConfigStore }

constructor TLLMConfigStore.Create;
begin
  inherited Create;
  FProviders := TList<TProviderConfig>.Create;
  FTierModels := TDictionary<string, TArray<string>>.Create;
  FKeys := TDictionary<string, string>.Create;
  FKeyOrigins := TDictionary<string, string>.Create;
end;

destructor TLLMConfigStore.Destroy;
begin
  FreeAndNil(FProviders);
  FreeAndNil(FTierModels);
  FreeAndNil(FKeys);
  FreeAndNil(FKeyOrigins);
  inherited;
end;

function TLLMConfigStore.DecryptKey(const AEncrypted: string): string;
begin
  if AEncrypted = '' then
    Exit('');
  try
    {$IFDEF MSWINDOWS}
    Result := TDPAPIHelper.UnprotectString(AEncrypted);
    {$ELSE}
    Result := '';
    {$ENDIF}
  except
    Result := '';
  end;
end;

function TLLMConfigStore.EncryptKey(const APlain: string): string;
begin
  if APlain = '' then
    Exit('');
  {$IFDEF MSWINDOWS}
  Result := TDPAPIHelper.ProtectString(APlain);
  {$ELSE}
  Result := '';
  {$ENDIF}
end;

class function TLLMConfigStore.BuiltInTiers: TArray<TModelTier>;
begin
  Result := [TierSmart, TierBalanced, TierFast, TierImageGen, TierImageFallback];
end;

class function TLLMConfigStore.NormalizeTier(const ATier: string): string;
begin
  Result := LowerCase(Trim(ATier));
  if Result = string(TierVision) then
    Result := string(TierImageGen);
end;

class function TLLMConfigStore.ProviderCanRunWithoutKey(
  const AProvider: TProviderConfig): Boolean;
var
  LName, LFormat, LEndpoint: string;
begin
  LName := LowerCase(Trim(AProvider.Name));
  LFormat := LowerCase(Trim(AProvider.ApiFormat));
  LEndpoint := LowerCase(Trim(AProvider.Endpoint));

  Result := (LName = 'ollama') or (LFormat = 'ollama') or
    (Pos('localhost', LEndpoint) > 0) or
    (Pos('127.0.0.1', LEndpoint) > 0) or
    (Pos('[::1]', LEndpoint) > 0);
end;

procedure TLLMConfigStore.AddProvider(const AConfig: TProviderConfig;
  const AApiKey: string);
var
  LExisting, LBoundOrigin, LNewOrigin: string;
  I: Integer;
begin
  LNewOrigin := CanonicalizeHttpOrigin(AConfig.Endpoint);
  for I := 0 to FProviders.Count - 1 do
    if FProviders[I].Name = AConfig.Name then
    begin
      FProviders[I] := AConfig;
      if AApiKey <> '' then
      begin
        FKeys.AddOrSetValue(AConfig.Name, EncryptKey(AApiKey));
        FKeyOrigins.AddOrSetValue(AConfig.Name, LNewOrigin);
      end
      else if FKeyOrigins.TryGetValue(AConfig.Name, LBoundOrigin) and
              (LBoundOrigin <> '') and (LNewOrigin <> '') and
              not SameText(LBoundOrigin, LNewOrigin) then
      begin
        // W3-05: Endpoint host/origin change unbinds old credential.
        FKeys.Remove(AConfig.Name);
        FKeyOrigins.Remove(AConfig.Name);
      end
      else if not FKeys.TryGetValue(AConfig.Name, LExisting) then
        FKeys.AddOrSetValue(AConfig.Name, EncryptKey(''));
      Exit;
    end;

  FProviders.Add(AConfig);
  FKeys.AddOrSetValue(AConfig.Name, EncryptKey(AApiKey));
  if (AApiKey <> '') and (LNewOrigin <> '') then
    FKeyOrigins.AddOrSetValue(AConfig.Name, LNewOrigin);
end;

procedure TLLMConfigStore.RenameProvider(const AOldName: string;
  const AConfig: TProviderConfig; const AApiKey: string);
var
  LOldEncKey, LOldOrigin, LNewOrigin: string;
  LHasOldKey, LHasOldOrigin: Boolean;
begin
  if AOldName = AConfig.Name then
  begin
    AddProvider(AConfig, AApiKey);
    Exit;
  end;
  LHasOldKey := FKeys.TryGetValue(AOldName, LOldEncKey);
  LHasOldOrigin := FKeyOrigins.TryGetValue(AOldName, LOldOrigin);
  RemoveProvider(AOldName);
  AddProvider(AConfig, AApiKey);

  LNewOrigin := CanonicalizeHttpOrigin(AConfig.Endpoint);
  if (AApiKey = '') and LHasOldKey and (Trim(DecryptKey(LOldEncKey)) <> '') then
  begin
    if (not LHasOldOrigin) or (LOldOrigin = '') or
       SameText(LOldOrigin, LNewOrigin) then
    begin
      FKeys.AddOrSetValue(AConfig.Name, LOldEncKey);
      if LNewOrigin <> '' then
        FKeyOrigins.AddOrSetValue(AConfig.Name, LNewOrigin);
    end;
  end;
end;

procedure TLLMConfigStore.RemoveProvider(const AName: string);
var
  I: Integer;
begin
  for I := FProviders.Count - 1 downto 0 do
    if FProviders[I].Name = AName then
      FProviders.Delete(I);
  FKeys.Remove(AName);
  FKeyOrigins.Remove(AName);
end;

procedure TLLMConfigStore.SetProviderKey(const AName, AApiKey: string);
var
  LCfg: TProviderConfig;
  LOrigin: string;
begin
  FKeys.AddOrSetValue(AName, EncryptKey(AApiKey));
  if GetProvider(AName, LCfg) then
  begin
    LOrigin := CanonicalizeHttpOrigin(LCfg.Endpoint);
    if (AApiKey <> '') and (LOrigin <> '') then
      FKeyOrigins.AddOrSetValue(AName, LOrigin)
    else if AApiKey = '' then
      FKeyOrigins.Remove(AName);
  end;
end;

function TLLMConfigStore.GetProvider(const AName: string;
  out AConfig: TProviderConfig): Boolean;
var
  P: TProviderConfig;
begin
  for P in FProviders do
    if P.Name = AName then
    begin
      AConfig := P;
      AConfig.HasApiKey := Trim(GetApiKey(P.Name)) <> '';
      Exit(True);
    end;
  Result := False;
end;

function TLLMConfigStore.GetApiKey(const AProviderName: string): string;
var
  P: TProviderConfig;
  LBoundOrigin, LCurrentOrigin: string;
begin
  if not FKeys.TryGetValue(AProviderName, Result) then
    Exit('');
  if FKeyOrigins.TryGetValue(AProviderName, LBoundOrigin) and
     (LBoundOrigin <> '') then
  begin
    for P in FProviders do
      if P.Name = AProviderName then
      begin
        LCurrentOrigin := CanonicalizeHttpOrigin(P.Endpoint);
        if (LCurrentOrigin <> '') and not SameText(LBoundOrigin, LCurrentOrigin) then
          Exit('');
        Break;
      end;
  end;
  Result := DecryptKey(Result);
end;

function TLLMConfigStore.GetAllProviders: TArray<TProviderConfig>;
var
  I: Integer;
begin
  Result := FProviders.ToArray;
  for I := 0 to High(Result) do
    Result[I].HasApiKey := Trim(GetApiKey(Result[I].Name)) <> '';
end;

procedure TLLMConfigStore.SetTierModels(const ATier: string;
  const AModels: TArray<string>);
begin
  FTierModels.AddOrSetValue(NormalizeTier(ATier), AModels);
end;

function TLLMConfigStore.GetTierModels(const ATier: string): TArray<string>;
begin
  if not FTierModels.TryGetValue(NormalizeTier(ATier), Result) then
    SetLength(Result, 0);
end;

procedure TLLMConfigStore.LoadTierModelsJson(const ATiersJson: string);
var
  JSON: TJSONObject;
  ModelsArr: TJSONArray;
  Models: TArray<string>;
  TierKey, RawTierKey: string;
  Pair: TJSONPair;
  I: Integer;
begin
  if ATiersJson = '' then
    Exit;

  JSON := TJSONObject.ParseJSONValue(ATiersJson) as TJSONObject;
  if JSON = nil then
    Exit;
  try
    for Pair in JSON do
    begin
      ModelsArr := Pair.JsonValue as TJSONArray;
      if ModelsArr = nil then
        Continue;

      SetLength(Models, ModelsArr.Count);
      for I := 0 to ModelsArr.Count - 1 do
        Models[I] := ModelsArr.Items[I].Value;

      RawTierKey := Pair.JsonString.Value;
      TierKey := NormalizeTier(RawTierKey);
      if SameText(RawTierKey, string(TierVision)) and
         FTierModels.ContainsKey(TierKey) then
        Continue;
      FTierModels.AddOrSetValue(TierKey, Models);
    end;
  finally
    JSON.Free;
  end;
end;

function TLLMConfigStore.IsConfigured: Boolean;
var
  HasCallableProvider: Boolean;
  P: TProviderConfig;
  Tier: string;
begin
  Result := False;
  if FProviders.Count = 0 then
    Exit;

  HasCallableProvider := False;
  for P in FProviders do
    if (Trim(P.Endpoint) <> '') and
       ((GetApiKey(P.Name) <> '') or ProviderCanRunWithoutKey(P)) then
    begin
      HasCallableProvider := True;
      Break;
    end;
  if not HasCallableProvider then
    Exit;

  for Tier in ['smart', 'balanced', 'fast'] do
    if Length(GetTierModels(Tier)) = 0 then
      Exit;

  Result := True;
end;

function TLLMConfigStore.IsFullyConfigured: Boolean;
var
  Tier: TModelTier;
begin
  Result := IsConfigured;
  if not Result then
    Exit;

  for Tier in BuiltInTiers do
    if Length(GetTierModels(string(Tier))) = 0 then
      Exit(False);
end;

procedure TLLMConfigStore.Save;
var
  JSON, ProvObj: TJSONObject;
  ProvArr, ModelsArr: TJSONArray;
  P: TProviderConfig;
  Pair: TPair<string, TArray<string>>;
  KeyPair: TPair<string, string>;
  M: string;
begin
  JSON := TJSONObject.Create;
  try
    ProvArr := TJSONArray.Create;
    for P in FProviders do
    begin
      ProvObj := TJSONObject.Create;
      ProvObj.AddPair('name', P.Name);
      ProvObj.AddPair('endpoint', P.Endpoint);
      ProvObj.AddPair('format', P.ApiFormat);
      ProvObj.AddPair('priority', TJSONNumber.Create(P.Priority));
      ProvArr.AddElement(ProvObj);
    end;
    JSON.AddPair('providers', ProvArr);
    SetConfig('LLM.Providers', JSON.ToJSON);
  finally
    JSON.Free;
  end;

  JSON := TJSONObject.Create;
  try
    for Pair in FTierModels do
    begin
      ModelsArr := TJSONArray.Create;
      for M in Pair.Value do
        ModelsArr.Add(M);
      JSON.AddPair(Pair.Key, ModelsArr);
    end;
    SetConfig('LLM.Tiers', JSON.ToJSON);
  finally
    JSON.Free;
  end;

  JSON := TJSONObject.Create;
  try
    for KeyPair in FKeys do
      JSON.AddPair(KeyPair.Key, KeyPair.Value);
    SetConfig('LLM.Keys', JSON.ToJSON);
  finally
    JSON.Free;
  end;

  JSON := TJSONObject.Create;
  try
    for KeyPair in FKeyOrigins do
      JSON.AddPair(KeyPair.Key, KeyPair.Value);
    SetConfig('LLM.KeyOrigins', JSON.ToJSON);
  finally
    JSON.Free;
  end;
end;

procedure TLLMConfigStore.Load;
var
  JSON, ProvObj, KeysObj, OriginsObj: TJSONObject;
  ProvArr: TJSONArray;
  ProviderStr, TiersStr, KeysStr, OriginsStr: string;
  P: TProviderConfig;
  Pair: TJSONPair;
  I: Integer;
begin
  FProviders.Clear;
  FTierModels.Clear;
  FKeys.Clear;
  FKeyOrigins.Clear;

  ProviderStr := GetConfig('LLM.Providers', '');
  if ProviderStr <> '' then
  begin
    JSON := TJSONObject.ParseJSONValue(ProviderStr) as TJSONObject;
    if JSON <> nil then
    try
      if JSON.TryGetValue<TJSONArray>('providers', ProvArr) then
        for I := 0 to ProvArr.Count - 1 do
        begin
          ProvObj := ProvArr.Items[I] as TJSONObject;
          P.Name := ProvObj.GetValue('name', '');
          P.Endpoint := ProvObj.GetValue('endpoint', '');
          P.ApiFormat := ProvObj.GetValue('format', 'openai');
          P.Priority := ProvObj.GetValue<Integer>('priority', 0);
          if P.Name <> '' then
            FProviders.Add(P);
        end;
    finally
      JSON.Free;
    end;
  end;

  TiersStr := GetConfig('LLM.Tiers', '');
  if TiersStr <> '' then
    LoadTierModelsJson(TiersStr);

  KeysStr := GetConfig('LLM.Keys', '');
  if KeysStr <> '' then
  begin
    KeysObj := TJSONObject.ParseJSONValue(KeysStr) as TJSONObject;
    if KeysObj <> nil then
    try
      for Pair in KeysObj do
        FKeys.AddOrSetValue(Pair.JsonString.Value, Pair.JsonValue.Value);
    finally
      KeysObj.Free;
    end;
  end;

  OriginsStr := GetConfig('LLM.KeyOrigins', '');
  if OriginsStr <> '' then
  begin
    OriginsObj := TJSONObject.ParseJSONValue(OriginsStr) as TJSONObject;
    if OriginsObj <> nil then
    try
      for Pair in OriginsObj do
        FKeyOrigins.AddOrSetValue(Pair.JsonString.Value, Pair.JsonValue.Value);
    finally
      OriginsObj.Free;
    end;
  end
  else
  begin
    // Legacy migration: bind pre-existing keys to current stored endpoint origin.
    for P in FProviders do
      if FKeys.ContainsKey(P.Name) and (CanonicalizeHttpOrigin(P.Endpoint) <> '') then
        FKeyOrigins.AddOrSetValue(P.Name, CanonicalizeHttpOrigin(P.Endpoint));
  end;
end;

end.

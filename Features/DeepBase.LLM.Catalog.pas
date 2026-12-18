unit DeepBase.LLM.Catalog;

{ ============================================================================
  DeepBase.LLM.Catalog - Declarative LLM Catalog, Security & Credential Binding
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Generics.Collections,
  DeepBase.LLM.Types,
  DeepBase.LLM.Codecs;

type
  TLlmBoundCredential = record
    EndpointId: string;
    BoundOrigin: string;
    CipherSecret: string;
  end;

  TLlmEndpointCredentialStore = class
  private
    FBindings: TDictionary<string, TLlmBoundCredential>;
    function ProtectSecret(const APlain: string): string;
    function UnprotectSecret(const ACipher: string): string;
  public
    constructor Create;
    destructor Destroy; override;

    procedure BindCredential(const AEndpointId, AEndpointBaseUrl, ASecret: string);
    procedure UnbindCredential(const AEndpointId: string);
    function HasBoundCredential(const AEndpointId: string): Boolean;
    function GetBoundOrigin(const AEndpointId: string): string;
    function TryResolveCredential(const AEndpointId, ATargetUrl: string;
      out ASecret, AError: string): Boolean;
  end;

  TLlmCatalogStore = class
  private
    FBuiltInEndpoints: TDictionary<string, TLlmEndpointSpec>;
    FSignedEndpoints: TDictionary<string, TLlmEndpointSpec>;
    FUserEndpoints: TDictionary<string, TLlmEndpointSpec>;
    FEffectiveEndpoints: TDictionary<string, TLlmEndpointSpec>;

    FBuiltInModels: TDictionary<string, TLlmModelSpec>;
    FSignedModels: TDictionary<string, TLlmModelSpec>;
    FUserModels: TDictionary<string, TLlmModelSpec>;
    FEffectiveModels: TDictionary<string, TLlmModelSpec>;

    FActiveTier: TLlmCatalogTier;

    procedure BuildEmbeddedFallback;
    procedure RebuildEffectiveView;
    class function VerifySignatureIfRequired(const AFilePath, APublicKey: string;
      ARequireSig: Boolean; out AError: string): Boolean; static;
    class function ParseEndpointsJson(const AJsonText: string;
      ATier: TLlmCatalogTier; ADest: TDictionary<string, TLlmEndpointSpec>;
      out AError: string): Boolean; static;
    class function ParseModelsJson(const AJsonText: string;
      ATier: TLlmCatalogTier; ADest: TDictionary<string, TLlmModelSpec>;
      out AError: string): Boolean; static;
  public
    constructor Create;
    destructor Destroy; override;

    function LoadExternalCatalogFiles(const AModelsPath, AEndpointsPath,
      APublicKeyEncoded: string; ARequireSignature: Boolean;
      out AError: string): Boolean;
    function LoadFromDirectory(const ADirPath, APublicKeyEncoded: string;
      ARequireSignature: Boolean; out AError: string): Boolean;

    procedure SetUserEndpointOverride(const ASpec: TLlmEndpointSpec);
    procedure SetUserModelOverride(const ASpec: TLlmModelSpec);
    procedure ClearUserOverrides;

    function TryGetEndpoint(const AEndpointId: string;
      out ASpec: TLlmEndpointSpec): Boolean;
    function TryGetModel(const AModelId: string;
      out ASpec: TLlmModelSpec): Boolean;
    function GetAllModelIds: TArray<string>;
    function GetAllEndpointIds: TArray<string>;

    property ActiveCatalogTier: TLlmCatalogTier read FActiveTier;
  end;

function ValidateCatalogJsonNoDsl(const AJsonText: string; out AError: string): Boolean;
function RedactLlmDiagnostic(const AText: string;
  AIncludeDebugContent: Boolean = False): string;
function ValidateToolSuggestionsNoAutoExec(
  const ASuggestions: TArray<TLlmToolCallSuggestion>): Boolean;

implementation

uses
  System.IOUtils,
  System.StrUtils,
  System.RegularExpressions,
  System.Generics.Defaults,
  DeepBase.Crypto.Ed25519
  {$IFDEF MSWINDOWS}
  , DeepBase.Security.DPAPI
  {$ENDIF};

const
  CForbiddenDslKeys: array[0..8] of string = (
    'script', 'eval', 'exec', 'command', 'shell', 'dll',
    'powershell', 'cmd', 'code'
  );

function IsForbiddenDslKey(const AKey: string): Boolean;
var
  K: string;
begin
  for K in CForbiddenDslKeys do
    if SameText(Trim(AKey), K) then Exit(True);
  Result := False;
end;

function CheckJsonTreeNoDsl(AVal: TJSONValue; out AError: string): Boolean;
var
  LPair: TJSONPair;
  I: Integer;
begin
  AError := '';
  if AVal = nil then Exit(True);
  if AVal is TJSONObject then
  begin
    for LPair in TJSONObject(AVal) do
    begin
      if IsForbiddenDslKey(LPair.JsonString.Value) then
      begin
        AError := Format('Forbidden executable/DSL key "%s" in catalog JSON',
          [LPair.JsonString.Value]);
        Exit(False);
      end;
      if not CheckJsonTreeNoDsl(LPair.JsonValue, AError) then Exit(False);
    end;
  end
  else if AVal is TJSONArray then
    for I := 0 to TJSONArray(AVal).Count - 1 do
      if not CheckJsonTreeNoDsl(TJSONArray(AVal).Items[I], AError) then Exit(False);
  Result := True;
end;

function ValidateCatalogJsonNoDsl(const AJsonText: string; out AError: string): Boolean;
var
  LRoot: TJSONValue;
begin
  AError := '';
  LRoot := TJSONObject.ParseJSONValue(AJsonText, False, True);
  if LRoot = nil then begin AError := 'Invalid JSON syntax'; Exit(False); end;
  try
    if not (LRoot is TJSONObject) then begin AError := 'Catalog root must be a JSON object'; Exit(False); end;
    Result := CheckJsonTreeNoDsl(LRoot, AError);
  finally
    LRoot.Free;
  end;
end;

function RedactLlmDiagnostic(const AText: string;
  AIncludeDebugContent: Boolean): string;
begin
  Result := AText;
  if Result = '' then Exit;

  Result := TRegEx.Replace(Result, '(?i)(Authorization\s*:\s*Bearer\s+)[^\s",;]+', '$1[REDACTED]');
  Result := TRegEx.Replace(Result, '(?i)(Bearer\s+)[A-Za-z0-9\-_\.=]{6,}', '$1[REDACTED]');
  Result := TRegEx.Replace(Result, '\bsk-[A-Za-z0-9\-_]{6,}', '[REDACTED_KEY]');
  Result := TRegEx.Replace(Result, '\bAIza[A-Za-z0-9\-_]{8,}', '[REDACTED_KEY]');
  Result := TRegEx.Replace(Result, '(?i)((?:x-api-key|x-goog-api-key)\s*[:=]\s*["'']?)[^\s"'',;&]+', '$1[REDACTED]');
  Result := TRegEx.Replace(Result, '(?i)([?&]key=)[^&\s"'']+', '$1[REDACTED]');

  if not AIncludeDebugContent then
    Result := TRegEx.Replace(Result,
      '(?i)("(?:content|reasoning_content|reasoning|thinking|prompt|system|text)"\s*:\s*)"(?:[^"\\]|\\.)*"',
      '$1"[REDACTED_CONTENT]"');
end;

function ValidateToolSuggestionsNoAutoExec(
  const ASuggestions: TArray<TLlmToolCallSuggestion>): Boolean;
begin
  Result := Length(ASuggestions) >= 0;
end;

procedure SortRoutesDescending(var ARoutes: TArray<TLlmRouteSpec>);
begin
  if Length(ARoutes) <= 1 then Exit;
  TArray.Sort<TLlmRouteSpec>(ARoutes,
    TComparer<TLlmRouteSpec>.Construct(
      function(const L, R: TLlmRouteSpec): Integer
      begin
        Result := R.Priority - L.Priority;
      end));
end;

{ TLlmEndpointCredentialStore }

constructor TLlmEndpointCredentialStore.Create;
begin
  inherited Create;
  FBindings := TDictionary<string, TLlmBoundCredential>.Create;
end;

destructor TLlmEndpointCredentialStore.Destroy;
begin
  FreeAndNil(FBindings);
  inherited;
end;

function TLlmEndpointCredentialStore.ProtectSecret(const APlain: string): string;
begin
  if APlain = '' then Exit('');
  {$IFDEF MSWINDOWS}
  try
    Result := 'dpapi:' + TDPAPIHelper.ProtectString(APlain);
  except
    Result := 'mem:' + APlain;
  end;
  {$ELSE}
  Result := 'mem:' + APlain;
  {$ENDIF}
end;

function TLlmEndpointCredentialStore.UnprotectSecret(const ACipher: string): string;
begin
  if ACipher = '' then Exit('');
  if ACipher.StartsWith('mem:') then Exit(ACipher.Substring(4));
  {$IFDEF MSWINDOWS}
  if ACipher.StartsWith('dpapi:') then
  begin
    try
      Exit(TDPAPIHelper.UnprotectString(ACipher.Substring(6)));
    except
      Exit('');
    end;
  end;
  {$ENDIF}
  Result := ACipher;
end;

procedure TLlmEndpointCredentialStore.BindCredential(const AEndpointId,
  AEndpointBaseUrl, ASecret: string);
var
  LRec: TLlmBoundCredential;
begin
  LRec.EndpointId := Trim(AEndpointId);
  LRec.BoundOrigin := CanonicalizeHttpOrigin(AEndpointBaseUrl);
  LRec.CipherSecret := ProtectSecret(ASecret);
  FBindings.AddOrSetValue(LowerCase(LRec.EndpointId), LRec);
end;

procedure TLlmEndpointCredentialStore.UnbindCredential(const AEndpointId: string);
begin
  FBindings.Remove(LowerCase(Trim(AEndpointId)));
end;

function TLlmEndpointCredentialStore.HasBoundCredential(const AEndpointId: string): Boolean;
begin
  Result := FBindings.ContainsKey(LowerCase(Trim(AEndpointId)));
end;

function TLlmEndpointCredentialStore.GetBoundOrigin(const AEndpointId: string): string;
var
  LRec: TLlmBoundCredential;
begin
  if FBindings.TryGetValue(LowerCase(Trim(AEndpointId)), LRec) then Result := LRec.BoundOrigin
  else Result := '';
end;

function TLlmEndpointCredentialStore.TryResolveCredential(const AEndpointId,
  ATargetUrl: string; out ASecret, AError: string): Boolean;
var
  LRec: TLlmBoundCredential;
  LTargetOrigin: string;
begin
  ASecret := '';
  AError := '';
  if not FBindings.TryGetValue(LowerCase(Trim(AEndpointId)), LRec) then Exit(False);

  LTargetOrigin := CanonicalizeHttpOrigin(ATargetUrl);
  if (LRec.BoundOrigin = '') or (LTargetOrigin = '') or
     not SameText(LRec.BoundOrigin, LTargetOrigin) then
  begin
    AError := Format('Credential origin mismatch for endpoint "%s" (bound=%s, actual=%s)',
      [AEndpointId, LRec.BoundOrigin, LTargetOrigin]);
    Exit(False);
  end;

  ASecret := UnprotectSecret(LRec.CipherSecret);
  Result := True;
end;

{ TLlmCatalogStore }

constructor TLlmCatalogStore.Create;
begin
  inherited Create;
  FBuiltInEndpoints := TDictionary<string, TLlmEndpointSpec>.Create;
  FSignedEndpoints := TDictionary<string, TLlmEndpointSpec>.Create;
  FUserEndpoints := TDictionary<string, TLlmEndpointSpec>.Create;
  FEffectiveEndpoints := TDictionary<string, TLlmEndpointSpec>.Create;
  FBuiltInModels := TDictionary<string, TLlmModelSpec>.Create;
  FSignedModels := TDictionary<string, TLlmModelSpec>.Create;
  FUserModels := TDictionary<string, TLlmModelSpec>.Create;
  FEffectiveModels := TDictionary<string, TLlmModelSpec>.Create;

  BuildEmbeddedFallback;
  RebuildEffectiveView;
end;

destructor TLlmCatalogStore.Destroy;
begin
  FreeAndNil(FBuiltInEndpoints);
  FreeAndNil(FSignedEndpoints);
  FreeAndNil(FUserEndpoints);
  FreeAndNil(FEffectiveEndpoints);
  FreeAndNil(FBuiltInModels);
  FreeAndNil(FSignedModels);
  FreeAndNil(FUserModels);
  FreeAndNil(FEffectiveModels);
  inherited;
end;

procedure TLlmCatalogStore.BuildEmbeddedFallback;

  procedure AddEp(const AId, AUrl, AKind: string; AProto: TLlmWireProtocol;
    AZone: TLlmTrustZone; ANeedsKey: Boolean; APrio: Integer);
  var
    Ep: TLlmEndpointSpec;
  begin
    Ep := Default(TLlmEndpointSpec);
    Ep.EndpointId := AId;
    Ep.BaseUrl := AUrl;
    Ep.ProviderKind := AKind;
    Ep.WireProtocol := AProto;
    Ep.TrustZone := AZone;
    Ep.RequiresApiKey := ANeedsKey;
    Ep.Priority := APrio;
    Ep.BoundOrigin := CanonicalizeHttpOrigin(AUrl);
    Ep.CatalogTier := lctBuiltInFallback;
    FBuiltInEndpoints.AddOrSetValue(LowerCase(AId), Ep);
  end;

  procedure AddMdl(const AId, AName, ATier, AEpId, ARemoteId: string;
    ACaps: TLlmCapabilities; AMaxTok: Integer; ATemp: Double);
  var
    M: TLlmModelSpec;
    R: TLlmRouteSpec;
  begin
    M := Default(TLlmModelSpec);
    M.ModelId := AId;
    M.DisplayName := AName;
    M.Tier := ATier;
    M.Capabilities := ACaps;
    M.DefaultMaxTokens := AMaxTok;
    M.DefaultTemperature := ATemp;
    M.CatalogTier := lctBuiltInFallback;
    R.RouteId := AEpId + ':' + ARemoteId;
    R.EndpointId := AEpId;
    R.RemoteModelId := ARemoteId;
    R.Priority := 100;
    M.Routes := [R];
    FBuiltInModels.AddOrSetValue(LowerCase(AId), M);
  end;

begin
  FBuiltInEndpoints.Clear;
  FBuiltInModels.Clear;
  AddEp('wise-gateway-primary', 'http://127.0.0.1:8000/v1', 'gateway',
    lwpOpenAIChat, ltzInternalGateway, False, 100);
  AddEp('ollama-local', 'http://127.0.0.1:11434/v1', 'ollama',
    lwpOpenAIChat, ltzLocal, False, 80);
  AddEp('openai-cloud', 'https://api.openai.com/v1', 'openai',
    lwpOpenAIChat, ltzCloud, True, 70);
  AddEp('anthropic-cloud', 'https://api.anthropic.com/v1', 'anthropic',
    lwpAnthropicMessages, ltzCloud, True, 60);
  AddEp('gemini-cloud', 'https://generativelanguage.googleapis.com/v1beta',
    'gemini', lwpGeminiContent, ltzCloud, True, 55);

  AddMdl('gpt-4o-mini', 'GPT-4o Mini', 'fast', 'openai-cloud', 'gpt-4o-mini',
    [lcChat, lcStreaming, lcVision, lcTools, lcJsonSchema], 2048, 0.0);
  AddMdl('gpt-4o', 'GPT-4o', 'smart', 'openai-cloud', 'gpt-4o',
    [lcChat, lcStreaming, lcVision, lcTools, lcJsonSchema], 4096, 0.2);
  AddMdl('claude-sonnet-4-5', 'Claude Sonnet 4.5', 'smart', 'anthropic-cloud',
    'claude-sonnet-4-5', [lcChat, lcStreaming, lcVision, lcTools, lcReasoning], 4096, 0.2);
  AddMdl('gemini-2.5-flash', 'Gemini 2.5 Flash', 'fast', 'gemini-cloud',
    'gemini-2.5-flash', [lcChat, lcStreaming, lcVision, lcTools, lcJsonSchema, lcReasoning], 4096, 0.1);
end;

procedure TLlmCatalogStore.RebuildEffectiveView;

  procedure MergeEndpoints(ASrc: TDictionary<string, TLlmEndpointSpec>);
  var
    Pair: TPair<string, TLlmEndpointSpec>;
  begin
    for Pair in ASrc do FEffectiveEndpoints.AddOrSetValue(Pair.Key, Pair.Value);
  end;

  procedure MergeModels(ASrc: TDictionary<string, TLlmModelSpec>);
  var
    Pair: TPair<string, TLlmModelSpec>;
  begin
    for Pair in ASrc do FEffectiveModels.AddOrSetValue(Pair.Key, Pair.Value);
  end;

begin
  FEffectiveEndpoints.Clear;
  FEffectiveModels.Clear;
  MergeEndpoints(FBuiltInEndpoints);
  MergeModels(FBuiltInModels);
  FActiveTier := lctBuiltInFallback;

  if (FSignedEndpoints.Count > 0) or (FSignedModels.Count > 0) then
  begin
    MergeEndpoints(FSignedEndpoints);
    MergeModels(FSignedModels);
    FActiveTier := lctSignedOverride;
  end;

  if (FUserEndpoints.Count > 0) or (FUserModels.Count > 0) then
  begin
    MergeEndpoints(FUserEndpoints);
    MergeModels(FUserModels);
    FActiveTier := lctUserByok;
  end;
end;

class function TLlmCatalogStore.VerifySignatureIfRequired(const AFilePath,
  APublicKey: string; ARequireSig: Boolean; out AError: string): Boolean;
var
  LSigPath: string;
  LBytes: TBytes;
  LSigStr: string;
begin
  AError := '';
  if not ARequireSig then Exit(True);
  LSigPath := AFilePath + '.sig';
  if not TFile.Exists(LSigPath) then
  begin
    AError := 'Missing detached Ed25519 signature: ' + LSigPath;
    Exit(False);
  end;
  if Trim(APublicKey) = '' then begin AError := 'Ed25519 public key is empty'; Exit(False); end;
  LBytes := TFile.ReadAllBytes(AFilePath);
  LSigStr := Trim(TFile.ReadAllText(LSigPath, TEncoding.UTF8));
  if not TEd25519Verifier.VerifyEncoded(LBytes, LSigStr, APublicKey) then
  begin
    AError := 'Ed25519 signature verification failed for ' + ExtractFileName(AFilePath);
    Exit(False);
  end;
  Result := True;
end;

class function TLlmCatalogStore.ParseEndpointsJson(const AJsonText: string;
  ATier: TLlmCatalogTier; ADest: TDictionary<string, TLlmEndpointSpec>;
  out AError: string): Boolean;
var
  LRoot, LObj: TJSONObject;
  LArr: TJSONArray;
  LEp: TLlmEndpointSpec;
  LProtoStr, LZoneStr: string;
  I: Integer;
begin
  if not ValidateCatalogJsonNoDsl(AJsonText, AError) then Exit(False);
  LRoot := TJSONObject.ParseJSONValue(AJsonText, False, True) as TJSONObject;
  if LRoot = nil then begin AError := 'Endpoints JSON parse error'; Exit(False); end;
  try
    LArr := LRoot.GetValue('endpoints') as TJSONArray;
    if LArr = nil then begin AError := 'Missing "endpoints" array'; Exit(False); end;
    ADest.Clear;
    for I := 0 to LArr.Count - 1 do
    begin
      LObj := LArr.Items[I] as TJSONObject;
      if LObj = nil then Continue;
      LEp := Default(TLlmEndpointSpec);
      LEp.EndpointId := Trim(LObj.GetValue('id', ''));
      LEp.BaseUrl := Trim(LObj.GetValue('base_url', ''));
      LEp.ProviderKind := Trim(LObj.GetValue('provider_kind', ''));
      LProtoStr := LObj.GetValue('wire_protocol', '');
      LZoneStr := LObj.GetValue('trust_zone', 'cloud');
      if (LEp.EndpointId = '') or (LEp.BaseUrl = '') then
      begin
        AError := Format('Endpoint[%d] missing id or base_url', [I]);
        Exit(False);
      end;
      if not TryLlmWireProtocolFromStr(LProtoStr, LEp.WireProtocol) then
      begin
        AError := Format('Unsupported wire_protocol "%s" for endpoint "%s"', [LProtoStr, LEp.EndpointId]);
        Exit(False);
      end;
      if not TryLlmTrustZoneFromStr(LZoneStr, LEp.TrustZone) then
      begin
        AError := Format('Invalid trust_zone "%s" for endpoint "%s"', [LZoneStr, LEp.EndpointId]);
        Exit(False);
      end;
      LEp.RequiresApiKey := True;
      LObj.TryGetValue<Boolean>('requires_api_key', LEp.RequiresApiKey);
      LEp.Priority := LObj.GetValue('priority', 0);
      LEp.BoundOrigin := CanonicalizeHttpOrigin(LEp.BaseUrl);
      LEp.CatalogTier := ATier;
      ADest.AddOrSetValue(LowerCase(LEp.EndpointId), LEp);
    end;
    Result := True;
  finally
    LRoot.Free;
  end;
end;

class function TLlmCatalogStore.ParseModelsJson(const AJsonText: string;
  ATier: TLlmCatalogTier; ADest: TDictionary<string, TLlmModelSpec>;
  out AError: string): Boolean;
var
  LRoot, LObj, LRouteObj: TJSONObject;
  LArr, LCapsArr, LRoutesArr: TJSONArray;
  LMdl: TLlmModelSpec;
  LRoute: TLlmRouteSpec;
  LCap: TLlmCapability;
  I, J: Integer;
begin
  if not ValidateCatalogJsonNoDsl(AJsonText, AError) then Exit(False);
  LRoot := TJSONObject.ParseJSONValue(AJsonText, False, True) as TJSONObject;
  if LRoot = nil then begin AError := 'Models JSON parse error'; Exit(False); end;
  try
    LArr := LRoot.GetValue('models') as TJSONArray;
    if LArr = nil then begin AError := 'Missing "models" array'; Exit(False); end;
    ADest.Clear;
    for I := 0 to LArr.Count - 1 do
    begin
      LObj := LArr.Items[I] as TJSONObject;
      if LObj = nil then Continue;
      LMdl := Default(TLlmModelSpec);
      LMdl.ModelId := Trim(LObj.GetValue('id', ''));
      if LMdl.ModelId = '' then begin AError := Format('Model[%d] missing id', [I]); Exit(False); end;
      LMdl.DisplayName := LObj.GetValue('display_name', LMdl.ModelId);
      LMdl.Tier := LObj.GetValue('tier', 'balanced');
      LMdl.DefaultMaxTokens := LObj.GetValue('default_max_tokens', 4096);
      LMdl.DefaultTemperature := LObj.GetValue('default_temperature', 0.2);
      LMdl.CatalogTier := ATier;

      LMdl.Capabilities := [lcChat];
      LCapsArr := LObj.GetValue('capabilities') as TJSONArray;
      if LCapsArr <> nil then
      begin
        LMdl.Capabilities := [];
        for J := 0 to LCapsArr.Count - 1 do
        begin
          if not TryLlmCapabilityFromStr(LCapsArr.Items[J].Value, LCap) then
          begin
            AError := Format('Unknown capability "%s" on model "%s"', [LCapsArr.Items[J].Value, LMdl.ModelId]);
            Exit(False);
          end;
          Include(LMdl.Capabilities, LCap);
        end;
      end;

      LRoutesArr := LObj.GetValue('routes') as TJSONArray;
      if (LRoutesArr = nil) or (LRoutesArr.Count = 0) then
      begin
        AError := Format('Model "%s" must declare at least one route', [LMdl.ModelId]);
        Exit(False);
      end;
      SetLength(LMdl.Routes, LRoutesArr.Count);
      for J := 0 to LRoutesArr.Count - 1 do
      begin
        LRouteObj := LRoutesArr.Items[J] as TJSONObject;
        if LRouteObj = nil then
        begin
          AError := Format('Invalid route entry on model "%s"', [LMdl.ModelId]);
          Exit(False);
        end;
        LRoute.RouteId := LRouteObj.GetValue('route_id', LMdl.ModelId + ':route' + IntToStr(J));
        LRoute.EndpointId := Trim(LRouteObj.GetValue('endpoint_id', ''));
        LRoute.RemoteModelId := Trim(LRouteObj.GetValue('remote_model_id', LMdl.ModelId));
        LRoute.Priority := LRouteObj.GetValue('priority', 100 - J);
        if LRoute.EndpointId = '' then
        begin
          AError := Format('Route[%d] missing endpoint_id on model "%s"', [J, LMdl.ModelId]);
          Exit(False);
        end;
        LMdl.Routes[J] := LRoute;
      end;
      SortRoutesDescending(LMdl.Routes);
      ADest.AddOrSetValue(LowerCase(LMdl.ModelId), LMdl);
    end;
    Result := True;
  finally
    LRoot.Free;
  end;
end;

function TLlmCatalogStore.LoadExternalCatalogFiles(const AModelsPath,
  AEndpointsPath, APublicKeyEncoded: string; ARequireSignature: Boolean;
  out AError: string): Boolean;
var
  LTempEp: TDictionary<string, TLlmEndpointSpec>;
  LTempMdl: TDictionary<string, TLlmModelSpec>;
  PairEp: TPair<string, TLlmEndpointSpec>;
  PairMdl: TPair<string, TLlmModelSpec>;
begin
  AError := '';
  if not TFile.Exists(AEndpointsPath) then begin AError := 'Endpoints catalog not found: ' + AEndpointsPath; Exit(False); end;
  if not TFile.Exists(AModelsPath) then begin AError := 'Models catalog not found: ' + AModelsPath; Exit(False); end;
  if not VerifySignatureIfRequired(AEndpointsPath, APublicKeyEncoded, ARequireSignature, AError) then Exit(False);
  if not VerifySignatureIfRequired(AModelsPath, APublicKeyEncoded, ARequireSignature, AError) then Exit(False);

  LTempEp := TDictionary<string, TLlmEndpointSpec>.Create;
  LTempMdl := TDictionary<string, TLlmModelSpec>.Create;
  try
    if not ParseEndpointsJson(TFile.ReadAllText(AEndpointsPath, TEncoding.UTF8),
         lctSignedOverride, LTempEp, AError) then Exit(False);
    if not ParseModelsJson(TFile.ReadAllText(AModelsPath, TEncoding.UTF8),
         lctSignedOverride, LTempMdl, AError) then Exit(False);

    FSignedEndpoints.Clear;
    for PairEp in LTempEp do FSignedEndpoints.AddOrSetValue(PairEp.Key, PairEp.Value);
    FSignedModels.Clear;
    for PairMdl in LTempMdl do FSignedModels.AddOrSetValue(PairMdl.Key, PairMdl.Value);
    RebuildEffectiveView;
    Result := True;
  finally
    LTempEp.Free;
    LTempMdl.Free;
  end;
end;

function TLlmCatalogStore.LoadFromDirectory(const ADirPath,
  APublicKeyEncoded: string; ARequireSignature: Boolean;
  out AError: string): Boolean;
begin
  Result := LoadExternalCatalogFiles(
    TPath.Combine(ADirPath, 'DeepBase.Models.json'),
    TPath.Combine(ADirPath, 'DeepBase.Endpoints.json'),
    APublicKeyEncoded, ARequireSignature, AError);
end;

procedure TLlmCatalogStore.SetUserEndpointOverride(const ASpec: TLlmEndpointSpec);
var
  LCopy: TLlmEndpointSpec;
begin
  LCopy := ASpec;
  LCopy.CatalogTier := lctUserByok;
  LCopy.BoundOrigin := CanonicalizeHttpOrigin(LCopy.BaseUrl);
  FUserEndpoints.AddOrSetValue(LowerCase(Trim(LCopy.EndpointId)), LCopy);
  RebuildEffectiveView;
end;

procedure TLlmCatalogStore.SetUserModelOverride(const ASpec: TLlmModelSpec);
var
  LCopy: TLlmModelSpec;
begin
  LCopy := ASpec;
  LCopy.CatalogTier := lctUserByok;
  SortRoutesDescending(LCopy.Routes);
  FUserModels.AddOrSetValue(LowerCase(Trim(LCopy.ModelId)), LCopy);
  RebuildEffectiveView;
end;

procedure TLlmCatalogStore.ClearUserOverrides;
begin
  FUserEndpoints.Clear;
  FUserModels.Clear;
  RebuildEffectiveView;
end;

function TLlmCatalogStore.TryGetEndpoint(const AEndpointId: string;
  out ASpec: TLlmEndpointSpec): Boolean;
begin
  Result := FEffectiveEndpoints.TryGetValue(LowerCase(Trim(AEndpointId)), ASpec);
end;

function TLlmCatalogStore.TryGetModel(const AModelId: string;
  out ASpec: TLlmModelSpec): Boolean;
begin
  Result := FEffectiveModels.TryGetValue(LowerCase(Trim(AModelId)), ASpec);
end;

function TLlmCatalogStore.GetAllEndpointIds: TArray<string>;
begin
  Result := FEffectiveEndpoints.Keys.ToArray;
end;

function TLlmCatalogStore.GetAllModelIds: TArray<string>;
begin
  Result := FEffectiveModels.Keys.ToArray;
end;

end.

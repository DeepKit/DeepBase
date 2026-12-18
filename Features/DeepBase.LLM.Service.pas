unit DeepBase.LLM.Service;

{ ============================================================================
  DeepBase.LLM.Service - ILLMClient + ILLMAdmin + W3 Canonical Entrypoints
  ============================================================================ }

interface

uses
  DeepBase.Net.Transport,
  DeepBase.LLM.Client,
  DeepBase.LLM.Types,
  DeepBase.LLM.Catalog;

function LLM: ILLMClient;
function LLMAdmin: ILLMAdmin;

function InvokeLlmCanonical(const AReq: TLlmCanonicalRequest;
  ACatalog: TLlmCatalogStore = nil;
  ACreds: TLlmEndpointCredentialStore = nil;
  const ATransport: IDeepBaseHttpTransport = nil): TLlmCanonicalResponse;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.Threading,
  System.Generics.Collections,
  System.DateUtils,
  DeepBase.LLM.HTTP,
  DeepBase.LLM.Config,
  DeepBase.LLM.Proxy,
  DeepBase.LLM.Router;

type
  TLLMService = class(TInterfacedObject, ILLMClient, ILLMAdmin)
  private
    FHttpClient: TLLMHttpClient;
    FConfig: TLLMConfigStore;
    FCallCount: Integer;
    FLastDurationMs: Integer;
    FLoaded: Boolean;

    procedure EnsureLoaded;
    procedure GetTierDefaults(const ATier: TModelTier;
      out AMaxTokens: Integer; out ATemperature: Double);
    function FindProviderForModel(const AModelId: string;
      out AEndpoint, AApiKey, AApiFormat: string): Boolean;
    function TryCall(const AModelId: string; const AMessages: TArray<TChatMessage>;
      AMaxTokens: Integer; ATemperature: Double): TChatResult;
    function CallWithFallback(const ATier: TModelTier;
      const AMessages: TArray<TChatMessage>; AMaxTokens: Integer;
      ATemperature: Double): TChatResult;

    // ILLMClient
    function Chat(const ATier: TModelTier; const AUserPrompt: string): TChatResult; overload;
    function Chat(const ATier: TModelTier; const ASystemPrompt, AUserPrompt: string): TChatResult; overload;
    function ChatWithHistory(const ATier: TModelTier; const AMessages: TArray<TChatMessage>;
      AMaxTokens: Integer = 0; ATemperature: Double = -1): TChatResult;
    function ChatWithHistoryByProvider(const AProviderName, AModelId: string;
      const AMessages: TArray<TChatMessage>;
      AMaxTokens: Integer = 0; ATemperature: Double = -1): TChatResult;
    procedure ChatStream(const ATier: TModelTier; const AMessages: TArray<TChatMessage>;
      AOnChunk: TProc<string>; AOnError: TProc<string>; AMaxTokens: Integer = 0);
    function ChatVision(const ATier: TModelTier;
      const AImageBase64, AImageMimeType, AUserPrompt: string;
      const ASystemPrompt: string = ''): TChatResult;
    function GenerateImage(const APrompt: string;
      const ASize: string = '1024x1024'): TImageGenerationResult;
    procedure GenerateImageStream(const APrompt: string;
      const AOnProgress: TImageProgressCallback;
      const AOnResult: TProc<TImageGenerationResult>;
      const AOnError: TProc<string>;
      const ASize: string = '1024x1024');
    procedure ChatVisionStream(const ATier: TModelTier;
      const AImageBase64, AImageMimeType, AUserPrompt, ASystemPrompt: string;
      AOnChunk: TProc<string>; AOnError: TProc<string>; AMaxTokens: Integer = 0);
    function GetModelForTier(const ATier: TModelTier): string;
    function CallCount: Integer;
    function LastDurationMs: Integer;

    // ILLMAdmin
    procedure AddProvider(const AName, AEndpoint, AApiKey, AApiFormat: string;
      APriority: Integer = 0);
    procedure RenameProvider(const AOldName, ANewName, AEndpoint, AApiKey,
      AApiFormat: string; APriority: Integer = 0);
    procedure RemoveProvider(const AName: string);
    procedure SetProviderKey(const AName, AApiKey: string);
    procedure SetTierModels(const ATier: TModelTier; const AModels: TArray<string>);
    function GetTierModels(const ATier: TModelTier): TArray<string>;
    function GetProviders: TArray<TProviderConfig>;
    function GetAvailableModels(const AProviderName: string): TArray<string>;
    function TestConnection(const AProviderName, AModelId: string;
      out ADurationMs: Integer; out AErrorMsg: string): Boolean;
    function IsConfigured: Boolean;
    procedure Save;
    procedure Load;
  public
    constructor Create;
    destructor Destroy; override;
  end;

var
  GLLMService: TLLMService = nil;
  GLLMServiceHolder: ILLMAdmin = nil;
  GProxyClient: ILLMClient = nil;
  GProxyChecked: Boolean = False;
  GProxyAvailable: Boolean = False;
  GProxyCheckTime: TDateTime = 0;
  GLLMLock: TObject = nil;

const
  CProxyCacheSec = 60;
  CProxyDefaultHost = '127.0.0.1';
  CProxyDefaultPort = 8089;
  CProxyProbeTimeoutMs = 200;

function InvokeLlmCanonical(const AReq: TLlmCanonicalRequest;
  ACatalog: TLlmCatalogStore; ACreds: TLlmEndpointCredentialStore;
  const ATransport: IDeepBaseHttpTransport): TLlmCanonicalResponse;
var
  LExec: TLlmRouterExecutor;
begin
  LExec := TLlmRouterExecutor.Create(ACatalog, ACreds, ATransport);
  try
    Result := LExec.Execute(AReq);
  finally
    LExec.Free;
  end;
end;

function GetProxyHost: string;
begin
  Result := Trim(GetEnvironmentVariable('DEEP_LLM_PROXY_HOST'));
  if Result = '' then
    Result := CProxyDefaultHost;
end;

function GetProxyPort: Word;
var
  S: string;
begin
  S := Trim(GetEnvironmentVariable('DEEP_LLM_PROXY_PORT'));
  Result := StrToIntDef(S, CProxyDefaultPort);
end;

function IsForceDirectMode: Boolean;
begin
  Result := SameText(Trim(GetEnvironmentVariable('DEEP_LLM_MODE')), 'direct');
end;

function TryGetProxyClient: ILLMClient;
var
  Config: TProxyConfig;
begin
  Result := nil;
  if IsForceDirectMode then
    Exit;

  TMonitor.Enter(GLLMLock);
  try
    if GProxyChecked and (SecondsBetween(Now, GProxyCheckTime) < CProxyCacheSec) then
    begin
      if GProxyAvailable then
        Result := GProxyClient;
      Exit;
    end;

    Config.Init;
    Config.Host := GetProxyHost;
    Config.Port := GetProxyPort;
    Config.ClientToken := Trim(GetEnvironmentVariable('DEEP_LLM_CLIENT_TOKEN'));

    GProxyAvailable := TProxyLLMClient.Probe(Config.Host, Config.Port, CProxyProbeTimeoutMs);
    GProxyChecked := True;
    GProxyCheckTime := Now;

    if GProxyAvailable then
    begin
      if GProxyClient = nil then
        GProxyClient := TProxyLLMClient.Create(Config);
      Result := GProxyClient;
    end;
  finally
    TMonitor.Exit(GLLMLock);
  end;
end;

function EnsureLLMServiceInstance: TLLMService;
begin
  if GLLMService = nil then
  begin
    TMonitor.Enter(GLLMLock);
    try
      if GLLMService = nil then
      begin
        GLLMService := TLLMService.Create;
        GLLMServiceHolder := GLLMService;
      end;
    finally
      TMonitor.Exit(GLLMLock);
    end;
  end;
  Result := GLLMService;
end;

function LLM: ILLMClient;
begin
  Result := TryGetProxyClient;
  if Result <> nil then
    Exit;
  Result := EnsureLLMServiceInstance;
end;

function LLMAdmin: ILLMAdmin;
begin
  Result := EnsureLLMServiceInstance;
end;

{ TLLMService }

constructor TLLMService.Create;
begin
  inherited Create;
  FHttpClient := TLLMHttpClient.Create;
  FConfig := TLLMConfigStore.Create;
  FCallCount := 0;
  FLoaded := False;
end;

destructor TLLMService.Destroy;
begin
  FreeAndNil(FHttpClient);
  FreeAndNil(FConfig);
  inherited;
end;

procedure TLLMService.EnsureLoaded;
begin
  if not FLoaded then
  begin
    FConfig.Load;
    FLoaded := True;
  end;
end;

procedure TLLMService.GetTierDefaults(const ATier: TModelTier;
  out AMaxTokens: Integer; out ATemperature: Double);
begin
  if ATier = TierFast then
  begin
    AMaxTokens := 2048;
    ATemperature := 0.0;
  end
  else if ATier = TierBalanced then
  begin
    AMaxTokens := 4096;
    ATemperature := 0.1;
  end
  else if ATier = TierVision then
  begin
    AMaxTokens := 4096;
    ATemperature := 0.2;
  end
  else if ATier = TierVisionFallback then
  begin
    AMaxTokens := 2048;
    ATemperature := 0.1;
  end
  else
  begin
    AMaxTokens := 4000;
    ATemperature := 0.2;
  end;
end;

function TLLMService.FindProviderForModel(const AModelId: string;
  out AEndpoint, AApiKey, AApiFormat: string): Boolean;
var
  P, BestProvider: TProviderConfig;
  Key, BestKey, LModel: string;
  BestPriority: Integer;
  Found: Boolean;

  function ModelMatchesProvider(const Model: string;
    const Provider: TProviderConfig): Boolean;
  var
    LName, LFormat: string;
  begin
    LName := LowerCase(Trim(Provider.Name));
    LFormat := LowerCase(Trim(Provider.ApiFormat));

    if (LName = 'anthropic') or (LFormat = 'anthropic') then
      Result := Model.StartsWith('claude')
    else if (LName = 'gemini') or (LFormat = 'gemini') then
      Result := Model.StartsWith('gemini')
    else if (LName = 'ollama') or (LFormat = 'ollama') then
      Result := Model.StartsWith('llama') or Model.StartsWith('mistral') or
                Model.StartsWith('codellama') or Model.StartsWith('phi') or
                Model.StartsWith('gemma') or Model.StartsWith('qwen') or
                (Pos('localhost', LowerCase(Provider.Endpoint)) > 0) or
                (Pos('127.0.0.1', LowerCase(Provider.Endpoint)) > 0)
    else
      Result := Model.StartsWith('gpt') or Model.StartsWith('o1') or
                Model.StartsWith('o3') or Model.StartsWith('chatgpt') or
                (not Model.StartsWith('claude') and not Model.StartsWith('gemini'));
  end;

begin
  AEndpoint := '';
  AApiKey := '';
  AApiFormat := '';
  LModel := LowerCase(Trim(AModelId));
  Found := False;
  BestPriority := -1;

  for P in FConfig.GetAllProviders do
  begin
    Key := FConfig.GetApiKey(P.Name);
    if Trim(P.Endpoint) = '' then
      Continue;
    if (Key = '') and not TLLMConfigStore.ProviderCanRunWithoutKey(P) then
      Continue;
    if (LModel <> '') and not ModelMatchesProvider(LModel, P) then
      Continue;

    if P.Priority > BestPriority then
    begin
      BestProvider := P;
      BestKey := Key;
      BestPriority := P.Priority;
      Found := True;
    end;
  end;

  if Found then
  begin
    AEndpoint := BestProvider.Endpoint;
    AApiKey := BestKey;
    AApiFormat := BestProvider.ApiFormat;
    Exit(True);
  end;

  for P in FConfig.GetAllProviders do
  begin
    Key := FConfig.GetApiKey(P.Name);
    if (Trim(P.Endpoint) <> '') and
       ((Key <> '') or TLLMConfigStore.ProviderCanRunWithoutKey(P)) then
    begin
      AEndpoint := P.Endpoint;
      AApiKey := Key;
      AApiFormat := P.ApiFormat;
      Exit(True);
    end;
  end;

  Result := False;
end;

function TLLMService.TryCall(const AModelId: string;
  const AMessages: TArray<TChatMessage>; AMaxTokens: Integer;
  ATemperature: Double): TChatResult;
var
  EP, Key, Fmt: string;
begin
  if not FindProviderForModel(AModelId, EP, Key, Fmt) then
  begin
    Result := Default(TChatResult);
    Result.ErrorCode := 'NO_PROVIDER';
    Result.ErrorMessage := 'No provider configured for model: ' + AModelId;
    Exit;
  end;

  FHttpClient.Send(EP, Key, Fmt, AModelId, AMessages, AMaxTokens, ATemperature, Result);
  if Result.ModelUsed = '' then
    Result.ModelUsed := AModelId;
  Inc(FCallCount);
  FLastDurationMs := Result.DurationMs;
end;

function TLLMService.CallWithFallback(const ATier: TModelTier;
  const AMessages: TArray<TChatMessage>; AMaxTokens: Integer;
  ATemperature: Double): TChatResult;
var
  Models: TArray<string>;
  TierStr: string;
  I: Integer;
begin
  TierStr := string(ATier);
  Models := FConfig.GetTierModels(TierStr);
  if Length(Models) = 0 then
  begin
    Result := Default(TChatResult);
    Result.ErrorCode := 'NO_MODEL';
    Result.ErrorMessage := Format('No models configured for tier "%s"', [TierStr]);
    Exit;
  end;

  for I := 0 to High(Models) do
  begin
    Result := TryCall(Models[I], AMessages, AMaxTokens, ATemperature);
    if Result.Success then
      Exit;
  end;
end;

function TLLMService.Chat(const ATier: TModelTier;
  const AUserPrompt: string): TChatResult;
begin
  Result := Chat(ATier, '', AUserPrompt);
end;

function TLLMService.Chat(const ATier: TModelTier;
  const ASystemPrompt, AUserPrompt: string): TChatResult;
var
  Messages: TArray<TChatMessage>;
  MaxTok: Integer;
  Temp: Double;
begin
  EnsureLoaded;
  if ASystemPrompt <> '' then
    Messages := [TChatMessage.System(ASystemPrompt), TChatMessage.User(AUserPrompt)]
  else
    Messages := [TChatMessage.User(AUserPrompt)];

  GetTierDefaults(ATier, MaxTok, Temp);
  Result := CallWithFallback(ATier, Messages, MaxTok, Temp);
end;

function TLLMService.ChatWithHistory(const ATier: TModelTier;
  const AMessages: TArray<TChatMessage>; AMaxTokens: Integer;
  ATemperature: Double): TChatResult;
var
  DefMax: Integer;
  DefTemp: Double;
begin
  EnsureLoaded;
  GetTierDefaults(ATier, DefMax, DefTemp);
  if AMaxTokens <= 0 then
    AMaxTokens := DefMax;
  if ATemperature < 0 then
    ATemperature := DefTemp;
  Result := CallWithFallback(ATier, AMessages, AMaxTokens, ATemperature);
end;

function TLLMService.ChatWithHistoryByProvider(const AProviderName,
  AModelId: string; const AMessages: TArray<TChatMessage>; AMaxTokens: Integer;
  ATemperature: Double): TChatResult;
var
  P: TProviderConfig;
  Model: string;
  Models: TArray<string>;
begin
  EnsureLoaded;
  if not FConfig.GetProvider(AProviderName, P) then
  begin
    Result := Default(TChatResult);
    Result.ErrorCode := 'NO_PROVIDER';
    Result.ErrorMessage := 'Provider not registered: ' + AProviderName;
    Exit;
  end;

  Model := AModelId;
  if Model = '' then
  begin
    Models := GetAvailableModels(AProviderName);
    if Length(Models) > 0 then
      Model := Models[0]
    else
    begin
      Result := Default(TChatResult);
      Result.ErrorCode := 'NO_MODEL';
      Result.ErrorMessage := 'No models configured for provider: ' + AProviderName;
      Exit;
    end;
  end;

  if AMaxTokens <= 0 then
    AMaxTokens := 4000;
  if ATemperature < 0 then
    ATemperature := 0.2;

  FHttpClient.Send(P.Endpoint, FConfig.GetApiKey(P.Name), P.ApiFormat,
    Model, AMessages, AMaxTokens, ATemperature, Result);
  if Result.ModelUsed = '' then
    Result.ModelUsed := Model;
  Inc(FCallCount);
  FLastDurationMs := Result.DurationMs;
end;

procedure TLLMService.ChatStream(const ATier: TModelTier;
  const AMessages: TArray<TChatMessage>; AOnChunk: TProc<string>;
  AOnError: TProc<string>; AMaxTokens: Integer);
var
  Models: TArray<string>;
  TierStr, EP, Key, Fmt: string;
  R: TChatResult;
  DefMax, I: Integer;
  DefTemp: Double;
  StreamSuccess: Boolean;
begin
  EnsureLoaded;
  TierStr := string(ATier);
  Models := FConfig.GetTierModels(TierStr);
  if Length(Models) = 0 then
  begin
    if Assigned(AOnError) then
      AOnError(Format('No models configured for tier "%s"', [TierStr]));
    Exit;
  end;

  GetTierDefaults(ATier, DefMax, DefTemp);
  if AMaxTokens <= 0 then
    AMaxTokens := DefMax;

  for I := 0 to High(Models) do
  begin
    if not FindProviderForModel(Models[I], EP, Key, Fmt) then
      Continue;

    StreamSuccess := FHttpClient.SendStream(EP, Key, Fmt, Models[I],
      AMessages, AMaxTokens, DefTemp, AOnChunk, AOnError, R);
    Inc(FCallCount);
    FLastDurationMs := R.DurationMs;
    if StreamSuccess then
      Exit;
  end;

  if Assigned(AOnError) then
    AOnError('All models failed for streaming');
end;

function TLLMService.ChatVision(const ATier: TModelTier;
  const AImageBase64, AImageMimeType, AUserPrompt,
  ASystemPrompt: string): TChatResult;
var
  Models: TArray<string>;
  TierStr, EP, Key, Fmt: string;
  MaxTok, I: Integer;
  Temp: Double;
begin
  EnsureLoaded;
  TierStr := string(ATier);
  Models := FConfig.GetTierModels(TierStr);
  if Length(Models) = 0 then
  begin
    Result := Default(TChatResult);
    Result.ErrorCode := 'NO_VISION_MODEL';
    Result.ErrorMessage := Format('No models configured for vision tier "%s"', [TierStr]);
    Exit;
  end;

  GetTierDefaults(ATier, MaxTok, Temp);
  for I := 0 to High(Models) do
  begin
    if not FindProviderForModel(Models[I], EP, Key, Fmt) then
      Continue;

    FHttpClient.SendVision(EP, Key, Fmt, Models[I], AImageBase64, AImageMimeType,
      ASystemPrompt, AUserPrompt, MaxTok, Temp, Result);
    if Result.ModelUsed = '' then
      Result.ModelUsed := Models[I];
    Inc(FCallCount);
    FLastDurationMs := Result.DurationMs;
    if Result.Success then
      Exit;
  end;

  if not Result.Success then
  begin
    Result.ErrorCode := 'ALL_VISION_FAILED';
    if Result.ErrorMessage = '' then
      Result.ErrorMessage := Format('All vision models failed for tier "%s"', [TierStr]);
  end;
end;

function TLLMService.GenerateImage(const APrompt,
  ASize: string): TImageGenerationResult;
var
  Models: TArray<string>;
  EP, Key, Fmt: string;
  I: Integer;
begin
  EnsureLoaded;
  Models := FConfig.GetTierModels(string(TierImageGen));
  if Length(Models) = 0 then
  begin
    Result := Default(TImageGenerationResult);
    Result.ErrorCode := 'NO_IMAGE_MODEL';
    Result.ErrorMessage := 'No models configured for tier "image_gen"';
    Exit;
  end;

  for I := 0 to High(Models) do
  begin
    if not FindProviderForModel(Models[I], EP, Key, Fmt) then
      Continue;

    FHttpClient.GenerateImage(EP, Key, Fmt, Models[I], APrompt, ASize, Result);
    Result.ProviderUsed := EP;
    if Result.ModelUsed = '' then
      Result.ModelUsed := Models[I];
    Inc(FCallCount);
    FLastDurationMs := Result.DurationMs;
    if Result.Success then
      Exit;
  end;

  if not Result.Success then
  begin
    if Result.ErrorCode = '' then
      Result.ErrorCode := 'ALL_IMAGE_MODELS_FAILED';
    if Result.ErrorMessage = '' then
      Result.ErrorMessage := 'All image generation models failed';
  end;
end;

procedure TLLMService.GenerateImageStream(const APrompt: string;
  const AOnProgress: TImageProgressCallback;
  const AOnResult: TProc<TImageGenerationResult>;
  const AOnError: TProc<string>; const ASize: string);
begin
  TTask.Run(
    procedure
    var
      LResult: TImageGenerationResult;
    begin
      try
        if Assigned(AOnProgress) then
          AOnProgress(0.0, 'Starting image generation...', False);

        LResult := GenerateImage(APrompt, ASize);

        if Assigned(AOnProgress) then
          AOnProgress(1.0, 'Complete', True);

        if LResult.Success then
        begin
          if Assigned(AOnResult) then
            TThread.ForceQueue(nil,
              procedure
              begin
                AOnResult(LResult);
              end);
        end
        else if Assigned(AOnError) then
          TThread.ForceQueue(nil,
            procedure
            begin
              AOnError(LResult.ErrorMessage);
            end);
      except
        on E: Exception do
          if Assigned(AOnError) then
            TThread.ForceQueue(nil,
              procedure
              begin
                AOnError(E.Message);
              end);
      end;
    end);
end;

procedure TLLMService.ChatVisionStream(const ATier: TModelTier;
  const AImageBase64, AImageMimeType, AUserPrompt, ASystemPrompt: string;
  AOnChunk: TProc<string>; AOnError: TProc<string>; AMaxTokens: Integer);
var
  Models: TArray<string>;
  TierStr, EP, Key, Fmt: string;
  R: TChatResult;
  DefMax, I: Integer;
  Temp: Double;
  Messages: TArray<TChatMessage>;
begin
  EnsureLoaded;
  TierStr := string(ATier);
  Models := FConfig.GetTierModels(TierStr);
  if Length(Models) = 0 then
  begin
    if Assigned(AOnError) then
      AOnError(Format('No models configured for vision tier "%s"', [TierStr]));
    Exit;
  end;

  GetTierDefaults(ATier, DefMax, Temp);
  if AMaxTokens <= 0 then
    AMaxTokens := DefMax;

  for I := 0 to High(Models) do
  begin
    if not FindProviderForModel(Models[I], EP, Key, Fmt) then
      Continue;

    if ASystemPrompt <> '' then
      Messages := [TChatMessage.System(ASystemPrompt),
        TChatMessage.User(Format('data:%s;base64,%s|%s', [AImageMimeType, AImageBase64, AUserPrompt]))]
    else
      Messages := [TChatMessage.User(Format('data:%s;base64,%s|%s',
        [AImageMimeType, AImageBase64, AUserPrompt]))];

    if FHttpClient.SendStream(EP, Key, Fmt, Models[I], Messages, AMaxTokens, Temp,
         AOnChunk, AOnError, R) then
    begin
      Inc(FCallCount);
      FLastDurationMs := R.DurationMs;
      Exit;
    end;
  end;

  if Assigned(AOnError) then
    AOnError(Format('All vision models failed for streaming tier "%s"', [TierStr]));
end;

function TLLMService.GetModelForTier(const ATier: TModelTier): string;
var
  Models: TArray<string>;
begin
  EnsureLoaded;
  Models := FConfig.GetTierModels(string(ATier));
  if Length(Models) > 0 then
    Result := Models[0]
  else
    Result := '';
end;

function TLLMService.CallCount: Integer;
begin
  Result := FCallCount;
end;

function TLLMService.LastDurationMs: Integer;
begin
  Result := FLastDurationMs;
end;

procedure TLLMService.AddProvider(const AName, AEndpoint, AApiKey,
  AApiFormat: string; APriority: Integer);
var
  P: TProviderConfig;
begin
  P.Name := AName;
  P.Endpoint := AEndpoint;
  P.ApiFormat := AApiFormat;
  P.Priority := APriority;
  FConfig.AddProvider(P, AApiKey);
end;

procedure TLLMService.RenameProvider(const AOldName, ANewName, AEndpoint,
  AApiKey, AApiFormat: string; APriority: Integer);
var
  P: TProviderConfig;
begin
  P.Name := ANewName;
  P.Endpoint := AEndpoint;
  P.ApiFormat := AApiFormat;
  P.Priority := APriority;
  FConfig.RenameProvider(AOldName, P, AApiKey);
end;

procedure TLLMService.RemoveProvider(const AName: string);
begin
  FConfig.RemoveProvider(AName);
end;

procedure TLLMService.SetProviderKey(const AName, AApiKey: string);
begin
  FConfig.SetProviderKey(AName, AApiKey);
end;

procedure TLLMService.SetTierModels(const ATier: TModelTier;
  const AModels: TArray<string>);
begin
  FConfig.SetTierModels(string(ATier), AModels);
end;

function TLLMService.GetTierModels(const ATier: TModelTier): TArray<string>;
begin
  Result := FConfig.GetTierModels(string(ATier));
end;

function TLLMService.GetProviders: TArray<TProviderConfig>;
begin
  Result := FConfig.GetAllProviders;
end;

function TLLMService.GetAvailableModels(const AProviderName: string): TArray<string>;
var
  P: TProviderConfig;
begin
  if FConfig.GetProvider(AProviderName, P) then
    Result := FHttpClient.FetchModels(P.Endpoint, FConfig.GetApiKey(P.Name), P.ApiFormat)
  else
    SetLength(Result, 0);
end;

function TLLMService.TestConnection(const AProviderName, AModelId: string;
  out ADurationMs: Integer; out AErrorMsg: string): Boolean;
var
  P: TProviderConfig;
  Messages: TArray<TChatMessage>;
  R: TChatResult;
  Model: string;
  Models: TArray<string>;
begin
  if not FConfig.GetProvider(AProviderName, P) then
  begin
    AErrorMsg := 'Provider not found: ' + AProviderName;
    ADurationMs := 0;
    Exit(False);
  end;

  Messages := [TChatMessage.User('ping')];
  Model := AModelId;
  if Model = '' then
  begin
    Models := GetAvailableModels(AProviderName);
    if Length(Models) > 0 then
      Model := Models[0]
    else
    begin
      AErrorMsg := 'No models available';
      ADurationMs := 0;
      Exit(False);
    end;
  end;

  Result := FHttpClient.Send(P.Endpoint, FConfig.GetApiKey(P.Name), P.ApiFormat,
    Model, Messages, 10, 0.0, R);
  ADurationMs := R.DurationMs;
  if not Result then
    AErrorMsg := R.ErrorMessage;
end;

function TLLMService.IsConfigured: Boolean;
begin
  EnsureLoaded;
  Result := FConfig.IsConfigured;
end;

procedure TLLMService.Save;
begin
  FConfig.Save;
end;

procedure TLLMService.Load;
begin
  FConfig.Load;
  FLoaded := True;
end;

initialization
  GLLMLock := TObject.Create;

finalization
  GLLMServiceHolder := nil;
  GLLMService := nil;
  GProxyClient := nil;
  FreeAndNil(GLLMLock);

end.

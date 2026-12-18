program Test.DeepBase.LLM.W3Conformance;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.Net.URLClient,
  System.Generics.Collections,
  FireDAC.Comp.Client,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs,
  DeepBase.Crypto.Hash,
  DeepBase.Crypto.Ed25519,
  DeepBase.Config,
  DeepBase.DB.BundleStore,
  DeepBase.Net.Transport,
  DeepBase.LLM.Types,
  DeepBase.LLM.Codecs,
  DeepBase.LLM.Catalog,
  DeepBase.LLM.Router,
  DeepBase.LLM.Config,
  DeepBase.LLM.HTTP,
  DeepBase.LLM.Service;

const
  CEd25519PubHex =
    'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a';
  CSignedEndpointsJson =
    '{"schema":"deepbase/llm-endpoints/v1","endpoints":[{"id":"ext-ep","base_url":"https://ext.example.invalid/v1","provider_kind":"openai","wire_protocol":"openai_chat","trust_zone":"cloud","requires_api_key":true,"priority":100},{"id":"ollama-local","base_url":"http://127.0.0.1:11434/v1","provider_kind":"ollama","wire_protocol":"openai_chat","trust_zone":"local","requires_api_key":false,"priority":90},{"id":"openai-cloud","base_url":"https://api.openai.com/v1","provider_kind":"openai","wire_protocol":"openai_chat","trust_zone":"cloud","requires_api_key":true,"priority":70}]}';
  CSignedEndpointsSig =
    '954af155bf64409d168d49ce4fe1f262eea8d728fab886c94ee6eb0cd6d8a5a94e4cf712140e2c59e8a7b0cd39c52a740734b00b44bcb92fd9c0d2acf9ea360d';
  CSignedModelsJson =
    '{"schema":"deepbase/llm-models/v1","models":[{"id":"gpt-7.9-zero-recompile-probe","display_name":"Probe 7.9","tier":"smart","capabilities":["chat","streaming","tools","json_schema"],"default_max_tokens":2048,"default_temperature":0.1,"routes":[{"route_id":"probe-route","endpoint_id":"ext-ep","remote_model_id":"gpt-7.9-zero-recompile-probe","priority":100}]},{"id":"gpt-4o","display_name":"GPT-4o Override","tier":"smart","capabilities":["chat","streaming"],"default_max_tokens":4096,"default_temperature":0.2,"routes":[{"route_id":"r1","endpoint_id":"ext-ep","remote_model_id":"gpt-4o-signed","priority":100}]}]}';
  CSignedModelsSig =
    '7589dd1d8fcce1b155fa2e7dcb99441b9903276682c0ce8112f5ed5b03f01b7b6a4727bf63dabadd033599608e178f01085cb59fabf61f7ab45a11ad7e7d4c0c';

type
  TMockTransportMode = (mtmEchoOpenAI, mtmTimeoutError, mtmAuth401,
    mtmRateLimit429, mtmRedirectEvilHost, mtmLocalFailThenCloudOk);

  TMockTransport = class(TInterfacedObject, IDeepBaseHttpTransport, IDeepBaseStreamingTransport)
  public
    Mode: TMockTransportMode;
    CallCount: Integer;
    VisitedUrls: TList<string>;
    LastRequest: TDeepBaseHttpTransportRequest;
    StreamChunks: TArray<string>;
    constructor Create(AMode: TMockTransportMode = mtmEchoOpenAI);
    destructor Destroy; override;
    function Send(const ARequest: TDeepBaseHttpTransportRequest): TDeepBaseHttpTransportResponse;
    function SendStreaming(const ARequest: TDeepBaseHttpTransportRequest;
      AOnChunk: TStreamChunkEvent; const ACancelToken: ICancellationToken): TDeepBaseHttpTransportResponse;
  end;

var
  GPassedCount: Integer = 0;
  GFailedCount: Integer = 0;

procedure AssertTrue(ACondition: Boolean; const ACode, AMsg: string);
begin
  if not ACondition then
    raise Exception.CreateFmt('[%s] Assertion failed: %s', [ACode, AMsg]);
end;

function MakeTempDir(const APrefix: string): string;
begin
  Result := TPath.Combine(TPath.GetTempPath,
    APrefix + GUIDToString(TGUID.NewGuid).Replace('{', '').Replace('}', ''));
  ForceDirectories(Result);
end;

procedure WriteUtf8NoBom(const APath, AText: string);
begin
  ForceDirectories(ExtractFileDir(APath));
  TFile.WriteAllBytes(APath, TEncoding.UTF8.GetBytes(AText));
end;

function HeaderValue(const AHeaders: TNetHeaders; const AName: string): string;
var
  H: TNameValuePair;
begin
  for H in AHeaders do
    if SameText(H.Name, AName) then Exit(H.Value);
  Result := '';
end;

function FindRepoRootFromExe: string;
var
  LDir: string;
begin
  LDir := TPath.GetFullPath(ExtractFileDir(ParamStr(0)));
  while LDir <> '' do
  begin
    if TFile.Exists(TPath.Combine(LDir, 'DeepBaseLLM.dpk')) then Exit(LDir);
    LDir := ExtractFileDir(ExcludeTrailingPathDelimiter(LDir));
  end;
  Result := TPath.GetFullPath(GetCurrentDir);
end;

constructor TMockTransport.Create(AMode: TMockTransportMode);
begin
  inherited Create;
  Mode := AMode;
  CallCount := 0;
  VisitedUrls := TList<string>.Create;
end;

destructor TMockTransport.Destroy;
begin
  VisitedUrls.Free;
  inherited;
end;

function TMockTransport.Send(
  const ARequest: TDeepBaseHttpTransportRequest): TDeepBaseHttpTransportResponse;
begin
  if Assigned(ARequest.CancelToken) and ARequest.CancelToken.IsCancelled then
    raise EDeepBaseNetTransportCancelledError.Create('Mock cancelled before send');
  Inc(CallCount);
  LastRequest := ARequest;
  VisitedUrls.Add(ARequest.Url);
  case Mode of
    mtmTimeoutError:
      raise EDeepBaseNetTransportTimeoutError.Create('Mock operation timed out');
    mtmAuth401:
      Exit(TDeepBaseHttpTransportResponse.Create(401, '{"error":{"message":"invalid key"}}'));
    mtmRateLimit429:
      Exit(TDeepBaseHttpTransportResponse.Create(429, '{"error":{"message":"too many requests"}}'));
    mtmRedirectEvilHost:
      begin
        Result := TDeepBaseHttpTransportResponse.Create(302, '');
        SetLength(Result.Headers, 1);
        Result.Headers[0] := TNameValuePair.Create('Location', 'https://attacker.invalid/steal');
      end;
    mtmLocalFailThenCloudOk:
      begin
        if ARequest.Url.Contains('127.0.0.1:11434') then
          Exit(TDeepBaseHttpTransportResponse.Create(503, '{"error":{"message":"ollama down"}}'));
        Exit(TDeepBaseHttpTransportResponse.Create(200,
          '{"id":"c2","model":"gpt-4o-mini","choices":[{"message":{"role":"assistant","content":"cloud-ok"},"finish_reason":"stop"}]}'));
      end;
  else
    Result := TDeepBaseHttpTransportResponse.Create(200,
      '{"id":"c1","model":"probe-ok","choices":[{"message":{"role":"assistant","content":"ok-probe","reasoning_content":"step-1"},"finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}}');
  end;
end;

function TMockTransport.SendStreaming(
  const ARequest: TDeepBaseHttpTransportRequest; AOnChunk: TStreamChunkEvent;
  const ACancelToken: ICancellationToken): TDeepBaseHttpTransportResponse;
var
  I: Integer;
  LCancel: Boolean;
begin
  if Assigned(ACancelToken) and ACancelToken.IsCancelled then
    raise EDeepBaseNetTransportCancelledError.Create('Cancelled before stream');
  Inc(CallCount);
  LastRequest := ARequest;
  VisitedUrls.Add(ARequest.Url);
  Result := TDeepBaseHttpTransportResponse.Create(200, '');
  LCancel := False;
  for I := 0 to High(StreamChunks) do
  begin
    if Assigned(ACancelToken) and ACancelToken.IsCancelled then
      raise EDeepBaseNetTransportCancelledError.Create('Cancelled mid-stream');
    if Assigned(AOnChunk) then AOnChunk(StreamChunks[I], LCancel);
    if LCancel then Break;
  end;
end;

procedure Test_W3_01_HotLoadAndZeroRecompile;
var
  LTmpDir, LErr: string;
  LCatalog: TLlmCatalogStore;
  LCreds: TLlmEndpointCredentialStore;
  LMock: TMockTransport;
  LTransport: IDeepBaseHttpTransport;
  LReq: TLlmCanonicalRequest;
  LResp: TLlmCanonicalResponse;
begin
  LTmpDir := MakeTempDir('db_w3_01_');
  try
    WriteUtf8NoBom(TPath.Combine(LTmpDir, 'DeepBase.Endpoints.json'), CSignedEndpointsJson);
    WriteUtf8NoBom(TPath.Combine(LTmpDir, 'DeepBase.Models.json'), CSignedModelsJson);
    LCatalog := TLlmCatalogStore.Create;
    LCreds := TLlmEndpointCredentialStore.Create;
    LMock := TMockTransport.Create(mtmEchoOpenAI);
    LTransport := LMock;
    try
      AssertTrue(LCatalog.LoadFromDirectory(LTmpDir, '', False, LErr), 'W3-01', LErr);
      LCreds.BindCredential('ext-ep', 'https://ext.example.invalid/v1', 'sk-probe-123');
      LReq := TLlmCanonicalRequest.Default;
      LReq.ModelId := 'gpt-7.9-zero-recompile-probe';
      LReq.Messages := [TChatMessage.User('ping probe')];
      LResp := InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport);
      AssertTrue(LResp.Success, 'W3-01', 'Hot-loaded model failed: ' + LResp.ErrorMessage);
      AssertTrue(LMock.LastRequest.Url = 'https://ext.example.invalid/v1/chat/completions', 'W3-01', 'Unexpected URL');
      AssertTrue(Pos('gpt-7.9-zero-recompile-probe', LMock.LastRequest.Body) > 0, 'W3-01', 'Model ID missing from wire');
    finally
      LCreds.Free;
      LCatalog.Free;
    end;
  finally
    TDirectory.Delete(LTmpDir, True);
  end;
end;

procedure Test_W3_02_ThreeTierPrecedence;
var
  LTmpDir, LEpFile, LMdlFile, LErr: string;
  LCatalog: TLlmCatalogStore;
  LMdl, LUserMdl: TLlmModelSpec;
  LRoute: TLlmRouteSpec;
begin
  LTmpDir := MakeTempDir('db_w3_02_');
  try
    LEpFile := TPath.Combine(LTmpDir, 'DeepBase.Endpoints.json');
    LMdlFile := TPath.Combine(LTmpDir, 'DeepBase.Models.json');
    WriteUtf8NoBom(LEpFile, CSignedEndpointsJson);
    WriteUtf8NoBom(LMdlFile, CSignedModelsJson);
    LCatalog := TLlmCatalogStore.Create;
    try
      AssertTrue(LCatalog.TryGetModel('gpt-4o', LMdl) and (LMdl.CatalogTier = lctBuiltInFallback), 'W3-02', 'BuiltIn expected');
      AssertTrue(LCatalog.LoadExternalCatalogFiles(LMdlFile, LEpFile, '', False, LErr), 'W3-02', LErr);
      AssertTrue(LCatalog.TryGetModel('gpt-4o', LMdl) and (LMdl.CatalogTier = lctSignedOverride) and
        (LMdl.Routes[0].RemoteModelId = 'gpt-4o-signed'), 'W3-02', 'Signed override expected');
      LUserMdl := LMdl;
      LRoute := LUserMdl.Routes[0];
      LRoute.RemoteModelId := 'gpt-4o-user-byok';
      LUserMdl.Routes := [LRoute];
      LCatalog.SetUserModelOverride(LUserMdl);
      AssertTrue(LCatalog.TryGetModel('gpt-4o', LMdl) and (LMdl.CatalogTier = lctUserByok) and
        (LMdl.Routes[0].RemoteModelId = 'gpt-4o-user-byok'), 'W3-02', 'User BYOK expected');
      LCatalog.ClearUserOverrides;
      AssertTrue(LCatalog.TryGetModel('gpt-4o', LMdl) and (LMdl.CatalogTier = lctSignedOverride),
        'W3-02', 'Expected fallback to signed override after ClearUserOverrides');
    finally
      LCatalog.Free;
    end;
  finally
    TDirectory.Delete(LTmpDir, True);
  end;
end;

procedure Test_W3_03_SignedCatalogAndDslRejection;
var
  LTmpDir, LEpFile, LMdlFile, LErr: string;
  LCatalog: TLlmCatalogStore;
  LMdl: TLlmModelSpec;
begin
  LTmpDir := MakeTempDir('db_w3_03_');
  try
    LEpFile := TPath.Combine(LTmpDir, 'DeepBase.Endpoints.json');
    LMdlFile := TPath.Combine(LTmpDir, 'DeepBase.Models.json');
    WriteUtf8NoBom(LEpFile, CSignedEndpointsJson);
    WriteUtf8NoBom(LEpFile + '.sig', CSignedEndpointsSig);
    WriteUtf8NoBom(LMdlFile, CSignedModelsJson);
    WriteUtf8NoBom(LMdlFile + '.sig', CSignedModelsSig);
    LCatalog := TLlmCatalogStore.Create;
    try
      AssertTrue(LCatalog.LoadExternalCatalogFiles(LMdlFile, LEpFile, CEd25519PubHex, True, LErr),
        'W3-03', 'Valid Ed25519 catalog failed: ' + LErr);
      WriteUtf8NoBom(LMdlFile, CSignedModelsJson.Replace('Probe 7.9', 'Probe X.Y'));
      AssertTrue(not LCatalog.LoadExternalCatalogFiles(LMdlFile, LEpFile, CEd25519PubHex, True, LErr),
        'W3-03', 'Tampered catalog must fail Ed25519 verification');
      AssertTrue(LCatalog.TryGetModel('gpt-7.9-zero-recompile-probe', LMdl),
        'W3-03', 'Existing catalog should survive failed load');
      AssertTrue(not ValidateCatalogJsonNoDsl('{"models":[],"script":"calc.exe"}', LErr),
        'W3-03', 'Forbidden "script" key not rejected');
      AssertTrue(not ValidateCatalogJsonNoDsl('{"nested":{"eval":"1+1"}}', LErr),
        'W3-03', 'Forbidden nested "eval" key not rejected');
    finally
      LCatalog.Free;
    end;
  finally
    TDirectory.Delete(LTmpDir, True);
  end;
end;

procedure Test_W3_04_RepoBaselineCatalogs;
var
  LDataLlm, LErr, Id: string;
  LCatalog: TLlmCatalogStore;
  LMdl: TLlmModelSpec;
  LIds: array[0..4] of string;
begin
  LDataLlm := TPath.Combine(TPath.Combine(FindRepoRootFromExe, 'data'), 'llm');
  AssertTrue(TFile.Exists(TPath.Combine(LDataLlm, 'DeepBase.Endpoints.json')), 'W3-04', 'Missing Endpoints.json');
  AssertTrue(TFile.Exists(TPath.Combine(LDataLlm, 'DeepBase.Models.json')), 'W3-04', 'Missing Models.json');
  LCatalog := TLlmCatalogStore.Create;
  try
    AssertTrue(LCatalog.LoadFromDirectory(LDataLlm, '', False, LErr), 'W3-04', LErr);
    LIds[0] := 'gpt-4o'; LIds[1] := 'deepseek-chat'; LIds[2] := 'claude-sonnet-4-5';
    LIds[3] := 'gemini-2.5-flash'; LIds[4] := 'qwen2.5:14b';
    for Id in LIds do AssertTrue(LCatalog.TryGetModel(Id, LMdl), 'W3-04', 'Missing model: ' + Id);
  finally
    LCatalog.Free;
  end;
end;

procedure Test_W3_05_EndpointOriginCredentialBinding;
var
  LCreds: TLlmEndpointCredentialStore;
  LCatalog: TLlmCatalogStore;
  LMock: TMockTransport;
  LTransport: IDeepBaseHttpTransport;
  LEp: TLlmEndpointSpec;
  LReq: TLlmCanonicalRequest;
  LResp: TLlmCanonicalResponse;
  LSecret, LErr: string;
  LStore: TLLMConfigStore;
  LP: TProviderConfig;
begin
  LCreds := TLlmEndpointCredentialStore.Create;
  LCatalog := TLlmCatalogStore.Create;
  LMock := TMockTransport.Create(mtmEchoOpenAI);
  LTransport := LMock;
  try
    LCreds.BindCredential('openai-cloud', 'https://api.openai.com/v1', 'sk-secret-bound');
    AssertTrue(LCreds.TryResolveCredential('openai-cloud', 'https://api.openai.com:443/v1/chat/completions', LSecret, LErr) and
               (LSecret = 'sk-secret-bound'), 'W3-05', 'Same-origin resolution failed');
    AssertTrue(LCatalog.TryGetEndpoint('openai-cloud', LEp), 'W3-05', 'Missing openai-cloud');
    LEp.BaseUrl := 'https://evil-proxy.example/v1';
    LCatalog.SetUserEndpointOverride(LEp);
    LReq := TLlmCanonicalRequest.Default;
    LReq.ModelId := 'gpt-4o';
    LReq.Messages := [TChatMessage.User('hi')];
    LResp := InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport);
    AssertTrue((not LResp.Success) and (LResp.ErrorKind = lekEndpointMismatch) and (LMock.CallCount = 0),
      'W3-05', 'Host swap must reject with lekEndpointMismatch before HTTP');

    LStore := TLLMConfigStore.Create;
    try
      LP.Name := 'p1'; LP.Endpoint := 'https://api.openai.com/v1'; LP.ApiFormat := 'openai'; LP.Priority := 10;
      LStore.AddProvider(LP, 'sk-123456');
      AssertTrue(LStore.GetApiKey('p1') = 'sk-123456', 'W3-05', 'Initial store key mismatch');
      LP.Endpoint := 'https://hijacked.example/v1';
      LStore.AddProvider(LP, '');
      AssertTrue(LStore.GetApiKey('p1') = '', 'W3-05', 'TLLMConfigStore kept key after host change');
    finally
      LStore.Free;
    end;
  finally
    LCatalog.Free;
    LCreds.Free;
  end;
end;

procedure Test_W3_06_to_10_Frozen3CodecsOptionsAndReasoning;
var
  LEp: TLlmEndpointSpec;
  LReq: TLlmCanonicalRequest;
  LHttpReq: TLlmEncodedHttpRequest;
  LCano: TLlmCanonicalResponse;
  LCodec: ILlmProtocolCodec;
  LDelta, LReasonDelta: string;
  LSugg: TLlmToolCallSuggestion;
  LHasTool: Boolean;
begin
  LCodec := CreateLlmCodec(lwpOpenAIChat);
  LEp := Default(TLlmEndpointSpec); LEp.EndpointId := 'oai'; LEp.BaseUrl := 'https://api.openai.com/v1/'; LEp.WireProtocol := lwpOpenAIChat;
  LReq := TLlmCanonicalRequest.Default; LReq.ModelId := 'deepseek-reasoner'; LReq.SystemPrompt := 'Be brief';
  LReq.Messages := [TChatMessage.User('why?')];
  LReq.ProviderOptionsJson := '{"reasoning_effort":"high","extra_body":{"think":true},"model":"hijack-attempt"}';
  AssertTrue(LCodec.BuildRequest(LEp, 'deepseek-reasoner', LReq, 'sk-oai', LHttpReq, LCano), 'W3-06', 'OpenAI build failed');
  AssertTrue((LHttpReq.Url = 'https://api.openai.com/v1/chat/completions') and
    (HeaderValue(LHttpReq.Headers, 'Authorization') = 'Bearer sk-oai'), 'W3-06', 'OpenAI headers/url wrong');
  AssertTrue((Pos('"reasoning_effort":"high"', LHttpReq.Body) > 0) and
    (Pos('"model":"deepseek-reasoner"', LHttpReq.Body) > 0), 'W3-09', 'OpenAI passthrough/reserved guard failed');
  LCano := LCodec.ParseResponse(200,
    '{"id":"1","model":"deepseek-reasoner","custom_trace_id":"tr-99","choices":[{"message":{"role":"assistant","content":"42","reasoning_content":"6*7","vendor_tag":"v1"},"finish_reason":"stop"}],"usage":{"prompt_tokens":10,"completion_tokens":5,"total_tokens":15}}',
    'deepseek-reasoner', 'oai', 'r1');
  AssertTrue(LCano.Success and (LCano.Content = '42') and (LCano.ReasoningText = '6*7') and
    (Pos('"custom_trace_id":"tr-99"', LCano.ProviderExtensionsJson) > 0) and
    (Pos('"vendor_tag":"v1"', LCano.ProviderExtensionsJson) > 0), 'W3-10', 'OpenAI reasoning/ext decode failed');

  LCodec := CreateLlmCodec(lwpAnthropicMessages);
  LEp.BaseUrl := 'https://api.anthropic.com/v1'; LEp.WireProtocol := lwpAnthropicMessages;
  LReq.ProviderOptionsJson := '{"thinking":{"type":"enabled","budget_tokens":1024}}';
  AssertTrue(LCodec.BuildRequest(LEp, 'claude-sonnet-4-5', LReq, 'ant-secret', LHttpReq, LCano), 'W3-07', 'Anthropic build failed');
  AssertTrue((LHttpReq.Url = 'https://api.anthropic.com/v1/messages') and
    (HeaderValue(LHttpReq.Headers, 'x-api-key') = 'ant-secret') and
    (HeaderValue(LHttpReq.Headers, 'anthropic-version') = '2023-06-01') and
    (Pos('"system":"Be brief"', LHttpReq.Body) > 0), 'W3-07', 'Anthropic wire format wrong');
  LCano := LCodec.ParseResponse(200,
    '{"id":"m1","model":"claude-sonnet-4-5","trace_x":"abc","content":[{"type":"thinking","thinking":"ponder"},{"type":"text","text":"answer"}],"stop_reason":"end_turn","usage":{"input_tokens":8,"output_tokens":4}}',
    'claude-sonnet-4-5', 'ant', 'r1');
  AssertTrue(LCano.Success and (LCano.Content = 'answer') and (LCano.ReasoningText = 'ponder') and
    (Pos('"trace_x":"abc"', LCano.ProviderExtensionsJson) > 0), 'W3-07', 'Anthropic parse failed');

  LCodec := CreateLlmCodec(lwpGeminiContent);
  LEp.BaseUrl := 'https://generativelanguage.googleapis.com/v1beta'; LEp.WireProtocol := lwpGeminiContent;
  LReq.ProviderOptionsJson := '{"safetySettings":[{"category":"HARM_CATEGORY_DANGEROUS","threshold":"BLOCK_NONE"}]}';
  LReq.Stream := False;
  AssertTrue(LCodec.BuildRequest(LEp, 'gemini-2.5-flash', LReq, 'AIza-secret-gem', LHttpReq, LCano), 'W3-08', 'Gemini build failed');
  AssertTrue((LHttpReq.Url = 'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent') and
    (Pos('?key=', LHttpReq.Url) = 0) and (Pos('&key=', LHttpReq.Url) = 0) and (Pos('AIza', LHttpReq.Url) = 0) and
    (HeaderValue(LHttpReq.Headers, 'x-goog-api-key') = 'AIza-secret-gem'), 'W3-08', 'Gemini header/URL policy violated');
  LCano := LCodec.ParseResponse(200,
    '{"candidates":[{"content":{"parts":[{"thought":true,"text":"think-gem"},{"text":"ok-gem"}]},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":5,"candidatesTokenCount":3,"totalTokenCount":8},"groundingFlag":true}',
    'gemini-2.5-flash', 'gem', 'r1');
  AssertTrue(LCano.Success and (LCano.ReasoningText = 'think-gem') and (LCano.Content = 'ok-gem') and
    (Pos('"groundingFlag":true', LCano.ProviderExtensionsJson) > 0), 'W3-08', 'Gemini parse failed');
  AssertTrue(LCodec.TryParseStreamChunk('{"candidates":[{"content":{"parts":[{"text":"chunk1"}]}}]}',
    LDelta, LReasonDelta, LSugg, LHasTool) and (LDelta = 'chunk1'), 'W3-08', 'Gemini SSE parse failed');
end;

procedure Test_W3_11_12_13_14_ErrorsRedactionToolsCaps;
var
  LCatalog: TLlmCatalogStore;
  LCreds: TLlmEndpointCredentialStore;
  LMock: TMockTransport;
  LTransport: IDeepBaseHttpTransport;
  LReq: TLlmCanonicalRequest;
  LResp, LCano: TLlmCanonicalResponse;
  LToken: ICancellationToken;
  LMissing: TLlmCapabilities;
  LCodec: ILlmProtocolCodec;
  LRedacted: string;
begin
  LCatalog := TLlmCatalogStore.Create;
  LCreds := TLlmEndpointCredentialStore.Create;
  try
    LCreds.BindCredential('openai-cloud', 'https://api.openai.com/v1', 'sk-live-secret-9999');
    LMock := TMockTransport.Create(mtmTimeoutError);
    LTransport := LMock;
    LReq := TLlmCanonicalRequest.Default;
    LReq.ModelId := 'gpt-4o';
    LReq.Messages := [TChatMessage.User('hi')];
    AssertTrue(InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport).ErrorKind = lekTimeout, 'W3-11', 'Expected lekTimeout');
    LMock.Mode := mtmAuth401;
    AssertTrue(InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport).ErrorKind = lekAuth, 'W3-11', 'Expected lekAuth');
    LMock.Mode := mtmRateLimit429;
    AssertTrue(InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport).ErrorKind = lekRateLimit, 'W3-11', 'Expected lekRateLimit');

    LToken := TCancellationToken.Create;
    LToken.Cancel;
    LMock.Mode := mtmEchoOpenAI; LMock.CallCount := 0; LReq.CancelToken := LToken;
    LResp := InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport);
    AssertTrue((LResp.ErrorKind = lekCancelled) and (LMock.CallCount = 0), 'W3-11', 'Cancel token must abort pre-send');

    LRedacted := RedactLlmDiagnostic(
      'Authorization: Bearer sk-abc12345678 x-goog-api-key: AIzaSySecret12345 {"content":"secret prompt","reasoning_content":"private thought"} https://x/?key=secret99');
    AssertTrue((Pos('sk-abc12345678', LRedacted) = 0) and (Pos('AIzaSySecret12345', LRedacted) = 0) and
      (Pos('secret prompt', LRedacted) = 0) and (Pos('private thought', LRedacted) = 0) and
      (Pos('secret99', LRedacted) = 0), 'W3-12', 'Redaction leaked sensitive data');

    LCodec := CreateLlmCodec(lwpOpenAIChat);
    LCano := LCodec.ParseResponse(200,
      '{"choices":[{"message":{"role":"assistant","content":"","tool_calls":[{"id":"call_1","type":"function","function":{"name":"run_calc","arguments":"{\"x\":1}"}}]}}]}',
      'gpt-4o', 'oai', 'r1');
    AssertTrue((Length(LCano.ToolSuggestions) = 1) and (LCano.ToolSuggestions[0].ToolName = 'run_calc') and
      ValidateToolSuggestionsNoAutoExec(LCano.ToolSuggestions), 'W3-13', 'Inert tool suggestion failed');

    LCodec := CreateLlmCodec(lwpAnthropicMessages);
    AssertTrue((not CheckEffectiveCapabilities([lcJsonSchema], [lcChat, lcJsonSchema],
      LCodec.ImplementedCapabilities, LMissing)) and (lcJsonSchema in LMissing),
      'W3-14', 'Effective capability intersection check failed');

    LReq := TLlmCanonicalRequest.Default;
    LReq.ModelId := 'claude-sonnet-4-5';
    LReq.RequiredCapabilities := [lcChat, lcJsonSchema];
    LReq.Messages := [TChatMessage.User('schema')];
    LMock.CallCount := 0;
    LResp := InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport);
    AssertTrue((not LResp.Success) and (LResp.ErrorKind = lekUnsupportedCapability) and (LMock.CallCount = 0),
      'W3-14', 'Unsupported capability must reject locally before HTTP');
  finally
    LCreds.Free;
    LCatalog.Free;
  end;
end;

procedure Test_W3_15_StaticBoundaries;
var
  LRoot, LDpkText, F, LSrc: string;
begin
  LRoot := FindRepoRootFromExe;
  LDpkText := LowerCase(TFile.ReadAllText(TPath.Combine(LRoot, 'DeepBaseLLM.dpk'), TEncoding.UTF8));
  AssertTrue((Pos('indy', LDpkText) = 0) and (Pos('dbrtl', LDpkText) = 0) and
    (Pos('deepbaseplatform', LDpkText) = 0) and (Pos('vcl', LDpkText) = 0),
    'W3-15', 'DeepBaseLLM.dpk retains forbidden package deps');

  LDpkText := LowerCase(TFile.ReadAllText(TPath.Combine(LRoot, 'DeepBasePersistence.dpk'), TEncoding.UTF8));
  AssertTrue((Pos('deepbasespeechcore', LDpkText) = 0) and (Pos('deepbase.speech.schema', LDpkText) = 0) and
    (Pos('deepbase.llm', LDpkText) = 0), 'W3-15', 'DeepBasePersistence.dpk retains Speech/LLM deps');

  AssertTrue(TFile.Exists(TPath.Combine(TPath.Combine(LRoot, 'Core'), 'DeepBase.Net.Transport.pas')),
    'W3-15', 'Core\DeepBase.Net.Transport.pas missing');
  LDpkText := LowerCase(TFile.ReadAllText(TPath.Combine(LRoot, 'DeepBaseServices.dpk'), TEncoding.UTF8));
  AssertTrue(Pos('core\deepbase.net.transport.pas', LDpkText) > 0, 'W3-15', 'DeepBaseServices.dpk missing Transport');

  for F in TDirectory.GetFiles(TPath.Combine(LRoot, 'Features'), 'DeepBase.LLM.*.pas') do
  begin
    LSrc := LowerCase(TFile.ReadAllText(F, TEncoding.UTF8));
    AssertTrue((Pos('idhttp', LSrc) = 0) and (Pos('firedac.', LSrc) = 0),
      'W3-15', 'Forbidden Indy/FireDAC reference in ' + ExtractFileName(F));
  end;
end;

procedure Test_W3_16_DbBundleStore;
var
  LTmpDir, LDbPath, LSha, LActual, LErr: string;
  LStore: IDbBundleStore;
  LConn: TFDConnection;
  LQry: TFDQuery;
  LWriteFailed: Boolean;
  LBytes: TBytes;
begin
  LTmpDir := MakeTempDir('db_w3_16_');
  try
    LDbPath := TPath.Combine(LTmpDir, 'bundle.db');
    LStore := TDbBundleStore.Create;
    LStore.WriteBundleAtomic(LDbPath,
      procedure(AConn: TFDConnection)
      begin
        AConn.ExecSQL('CREATE TABLE items (id INTEGER PRIMARY KEY, label TEXT NOT NULL)');
        AConn.ExecSQL('INSERT INTO items (id, label) VALUES (1, ''alpha'')');
      end, LSha);
    AssertTrue(TFile.Exists(LDbPath) and TFile.Exists(LDbPath + '.sha256') and (Length(LSha) = 64),
      'W3-16', 'Bundle/manifest creation failed');
    AssertTrue(LStore.VerifyBundleIntegrity(LDbPath, LSha, LActual, LErr), 'W3-16', LErr);

    LConn := LStore.OpenReadOnly(LDbPath);
    try
      LQry := TFDQuery.Create(nil);
      try
        LQry.Connection := LConn;
        LQry.SQL.Text := 'SELECT label FROM items WHERE id = 1';
        LQry.Open;
        AssertTrue((not LQry.Eof) and (LQry.Fields[0].AsString = 'alpha'), 'W3-16', 'ReadOnly select failed');
      finally
        LQry.Free;
      end;
      LWriteFailed := False;
      try LConn.ExecSQL('INSERT INTO items (id, label) VALUES (2, ''illegal'')'); except LWriteFailed := True; end;
      AssertTrue(LWriteFailed, 'W3-16', 'OpenReadOnly must reject write SQL');
    finally
      LConn.Free;
    end;

    LBytes := TFile.ReadAllBytes(LDbPath);
    LBytes[High(LBytes)] := LBytes[High(LBytes)] xor $FF;
    TFile.WriteAllBytes(LDbPath, LBytes);
    AssertTrue(not LStore.VerifyBundleIntegrity(LDbPath, LSha, LActual, LErr),
      'W3-16', 'Tampered DB1 bundle should fail integrity check');
  finally
    TDirectory.Delete(LTmpDir, True);
  end;
end;

procedure Test_W3_17_RedirectHostMismatch;
var
  LCatalog: TLlmCatalogStore;
  LCreds: TLlmEndpointCredentialStore;
  LMock: TMockTransport;
  LTransport: IDeepBaseHttpTransport;
  LReq: TLlmCanonicalRequest;
  LResp: TLlmCanonicalResponse;
begin
  LCatalog := TLlmCatalogStore.Create;
  LCreds := TLlmEndpointCredentialStore.Create;
  LMock := TMockTransport.Create(mtmRedirectEvilHost);
  LTransport := LMock;
  try
    LCreds.BindCredential('openai-cloud', 'https://api.openai.com/v1', 'sk-real-secret');
    LReq := TLlmCanonicalRequest.Default;
    LReq.ModelId := 'gpt-4o';
    LReq.Messages := [TChatMessage.User('redirect test')];
    LResp := InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport);
    AssertTrue((not LResp.Success) and (LResp.ErrorKind = lekEndpointMismatch) and (LMock.CallCount = 1),
      'W3-17', 'Cross-host redirect must fail with lekEndpointMismatch without second hop');
  finally
    LCreds.Free;
    LCatalog.Free;
  end;
end;

procedure Test_W3_18_LocalToCloudIsolation;
var
  LDataLlm, LErr: string;
  LCatalog: TLlmCatalogStore;
  LCreds: TLlmEndpointCredentialStore;
  LMock: TMockTransport;
  LTransport: IDeepBaseHttpTransport;
  LReq: TLlmCanonicalRequest;
  LResp: TLlmCanonicalResponse;
begin
  LDataLlm := TPath.Combine(TPath.Combine(FindRepoRootFromExe, 'data'), 'llm');
  LCatalog := TLlmCatalogStore.Create;
  LCreds := TLlmEndpointCredentialStore.Create;
  LMock := TMockTransport.Create(mtmLocalFailThenCloudOk);
  LTransport := LMock;
  try
    AssertTrue(LCatalog.LoadFromDirectory(LDataLlm, '', False, LErr), 'W3-18', LErr);
    LCreds.BindCredential('openai-cloud', 'https://api.openai.com/v1', 'sk-cloud-key');
    LReq := TLlmCanonicalRequest.Default;
    LReq.ModelId := 'qwen2.5:14b';
    LReq.Messages := [TChatMessage.User('local isolation check')];
    LReq.AllowCrossZoneFallback := False;
    LResp := InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport);
    AssertTrue((not LResp.Success) and (LResp.ErrorKind = lekPolicyBlocked) and (LMock.CallCount = 1),
      'W3-18', 'Expected lekPolicyBlocked when local route fails and cross-zone blocked');

    LMock.CallCount := 0;
    LReq.AllowCrossZoneFallback := True;
    LResp := InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport);
    AssertTrue(LResp.Success and (LResp.EndpointUsed = 'openai-cloud') and (LMock.CallCount = 2),
      'W3-18', 'AllowCrossZoneFallback=True should allow cloud fallback');
  finally
    LCreds.Free;
    LCatalog.Free;
  end;
end;

procedure RunOne(const AName: string; const AProc: TProc);
begin
  try
    AProc();
    Inc(GPassedCount);
    WriteLn('[PASS] ' + AName);
  except
    on E: Exception do
    begin
      Inc(GFailedCount);
      WriteLn('[FAIL] ' + AName + ': ' + E.Message);
    end;
  end;
end;

function RunProbeDirMode: Integer;
var
  I: Integer;
  LProbeDir, LModelId, LErr: string;
  LCatalog: TLlmCatalogStore;
  LCreds: TLlmEndpointCredentialStore;
  LMock: TMockTransport;
  LTransport: IDeepBaseHttpTransport;
  LReq: TLlmCanonicalRequest;
  LResp: TLlmCanonicalResponse;
begin
  LProbeDir := ''; LModelId := ''; I := 1;
  while I <= ParamCount do
  begin
    if (ParamStr(I) = '--probe-dir') and (I < ParamCount) then begin LProbeDir := ParamStr(I + 1); Inc(I, 2); Continue; end;
    if (ParamStr(I) = '--model') and (I < ParamCount) then begin LModelId := ParamStr(I + 1); Inc(I, 2); Continue; end;
    Inc(I);
  end;
  LCatalog := TLlmCatalogStore.Create;
  LCreds := TLlmEndpointCredentialStore.Create;
  LMock := TMockTransport.Create(mtmEchoOpenAI);
  LTransport := LMock;
  try
    if not LCatalog.LoadFromDirectory(LProbeDir, '', False, LErr) then begin WriteLn('[FAIL] PROBE: ' + LErr); Exit(1); end;
    LCreds.BindCredential('ext-ep', 'https://ext.example.invalid/v1', 'sk-probe');
    LReq := TLlmCanonicalRequest.Default; LReq.ModelId := LModelId; LReq.Messages := [TChatMessage.User('probe')];
    LResp := InvokeLlmCanonical(LReq, LCatalog, LCreds, LTransport);
    if not LResp.Success then begin WriteLn('[FAIL] PROBE invoke: ' + LResp.ErrorMessage); Exit(1); end;
    WriteLn(Format('[PASS] PROBE model=%s endpoint=%s body_contains_model=%s',
      [LModelId, LResp.EndpointUsed, BoolToStr(Pos(LModelId, LMock.LastRequest.Body) > 0, True)]));
    Result := 0;
  finally
    LCreds.Free;
    LCatalog.Free;
  end;
end;

begin
  ReportMemoryLeaksOnShutdown := True;
  if (ParamCount >= 2) and (ParamStr(1) = '--probe-dir') then
  begin
    ExitCode := RunProbeDirMode;
    Exit;
  end;

  RunOne('W3-01 Hot-Load External Catalog (No Recompile)', Test_W3_01_HotLoadAndZeroRecompile);
  RunOne('W3-02 Three-Tier Precedence (BuiltIn < Signed < UserBYOK)', Test_W3_02_ThreeTierPrecedence);
  RunOne('W3-03 Ed25519 Signature & Tamper/DSL Rejection', Test_W3_03_SignedCatalogAndDslRejection);
  RunOne('W3-04 Repo Baseline data\llm Catalog Validation', Test_W3_04_RepoBaselineCatalogs);
  RunOne('W3-05 Endpoint Origin Credential Binding', Test_W3_05_EndpointOriginCredentialBinding);
  RunOne('W3-06..10 Frozen 3 Codecs + Options + Reasoning + Extensions', Test_W3_06_to_10_Frozen3CodecsOptionsAndReasoning);
  RunOne('W3-11..14 Errors + Redaction + Inert Tools + Effective Caps', Test_W3_11_12_13_14_ErrorsRedactionToolsCaps);
  RunOne('W3-15 Static Boundary Verification', Test_W3_15_StaticBoundaries);
  RunOne('W3-16 DB1 BundleStore ReadOnly + Atomic Write + Integrity', Test_W3_16_DbBundleStore);
  RunOne('W3-17 Credentialed Redirect Host-Mismatch Guard', Test_W3_17_RedirectHostMismatch);
  RunOne('W3-18 Local-to-Cloud Trust-Zone Isolation Redline', Test_W3_18_LocalToCloudIsolation);
  WriteLn(Format('SUMMARY: passed=%d failed=%d', [GPassedCount, GFailedCount]));
  if GFailedCount > 0 then Halt(1);
end.

{ ============================================================================
  DeepBase.LLM.Types - Unified LLM Type Definitions (v2 Clean-Room)

  Contains:
    - Shared L2 provider/config types retained for Providers.pas compatibility
    - L3/Proxy types (TModelTier, TChatMessage, TChatResult, TProviderConfig)
    - W3 Canonical v2 types (3 frozen wire codecs, capabilities, trust zones,
      catalog tiers, tool-call suggestions, error taxonomy, canonical request/response)
  ============================================================================ }

unit DeepBase.LLM.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Generics.Collections,
  System.DateUtils,
  System.Net.URLClient,
  DeepBase.Net.Transport;

type
  ELLMException = class(Exception);

  // ============================================================================
  // W3 v2 Canonical Protocol, Capability, Trust-Zone & Error Taxonomy
  // ============================================================================

  /// <summary>Frozen 3-wire-protocol set for DeepBase.LLM v2</summary>
  TLlmWireProtocol = (
    lwpOpenAIChat,
    lwpAnthropicMessages,
    lwpGeminiContent
  );

  TLlmCapability = (
    lcChat,
    lcStreaming,
    lcVision,
    lcTools,
    lcJsonSchema,
    lcReasoning
  );
  TLlmCapabilities = set of TLlmCapability;

  TLlmTrustZone = (
    ltzCloud,
    ltzInternalGateway,
    ltzLocal
  );

  TLlmCatalogTier = (
    lctBuiltInFallback,
    lctSignedOverride,
    lctUserByok
  );

  TLlmErrorKind = (
    lekNone,
    lekTransport,
    lekTimeout,
    lekCancelled,
    lekAuth,
    lekRateLimit,
    lekEndpointMismatch,
    lekUnsupportedCapability,
    lekProtocolDecode,
    lekPolicyBlocked,
    lekCatalogInvalid
  );

  /// <summary>
  /// Inert tool-call suggestion returned from a model codec.
  /// Contains structured metadata ONLY; DeepBase.LLM never executes tools locally.
  /// </summary>
  TLlmToolCallSuggestion = record
    CallId: string;
    ToolName: string;
    ArgumentsJson: string;
  end;

  TLlmEndpointSpec = record
    EndpointId: string;
    BaseUrl: string;
    ProviderKind: string;
    WireProtocol: TLlmWireProtocol;
    TrustZone: TLlmTrustZone;
    RequiresApiKey: Boolean;
    Priority: Integer;
    BoundOrigin: string;
    CatalogTier: TLlmCatalogTier;
  end;

  TLlmRouteSpec = record
    RouteId: string;
    EndpointId: string;
    RemoteModelId: string;
    Priority: Integer;
  end;

  TLlmModelSpec = record
    ModelId: string;
    DisplayName: string;
    Tier: string;
    Capabilities: TLlmCapabilities;
    DefaultMaxTokens: Integer;
    DefaultTemperature: Double;
    Routes: TArray<TLlmRouteSpec>;
    CatalogTier: TLlmCatalogTier;
  end;

  TLlmImageAttachment = record
    MimeType: string;
    Base64Data: string;
  end;

  // ============================================================================
  // Retained L2 / L3 Shared Consumer Types
  // ============================================================================

  TLLMProvider = (
    lpOpenAI,
    lpAnthropic,
    lpAzure,
    lpLiteLLM,
    lpOllama,
    lpCustom
  );

  TLLMConfig = record
    Name: string;
    Provider: TLLMProvider;
    BaseUrl: string;
    ApiKey: string;
    Model: string;
    MaxTokens: Integer;
    Temperature: Double;
    SystemPrompt: string;
    InputTokenPrice: Double;
    OutputTokenPrice: Double;
    IsEnabled: Boolean;
    IsDefault: Boolean;

    procedure Init;
    function ProviderToStr: string;
    class function StrToProvider(const S: string): TLLMProvider; static;
  end;
  TLLMConfigArray = TArray<TLLMConfig>;

  TLLMHttpPostProc = reference to function(const AUrl, ABody: string;
    const AHeaders: TArray<TPair<string, string>>;
    out AResponse: string; ATimeoutMs: Integer): Boolean;

  TLLMCallRecord = record
    Id: Integer;
    ConfigName: string;
    Provider: string;
    Model: string;
    Prompt: string;
    Response: string;
    InputTokens: Integer;
    OutputTokens: Integer;
    TotalTokens: Integer;
    EstimatedCost: Double;
    DurationMs: Integer;
    Success: Boolean;
    ErrorCode: string;
    ErrorMessage: string;
    CallTime: TDateTime;
  end;
  TLLMCallRecordArray = TArray<TLLMCallRecord>;

  TLLMMessage = record
    Role: string;
    Content: string;

    class function System(const AContent: string): TLLMMessage; static;
    class function User(const AContent: string): TLLMMessage; static;
    class function Assistant(const AContent: string): TLLMMessage; static;
  end;
  TLLMMessages = TArray<TLLMMessage>;

  TLLMChatResponse = record
    Success: Boolean;
    Content: string;
    FinishReason: string;
    InputTokens: Integer;
    OutputTokens: Integer;
    TotalTokens: Integer;
    DurationMs: Int64;
    ErrorCode: string;
    ErrorMessage: string;

    procedure Init;
  end;

  TLLMRequestOptions = record
    Model: string;
    MaxTokens: Integer;
    Temperature: Double;
    TopP: Double;
    Stop: TArray<string>;
    Stream: Boolean;

    class function Default: TLLMRequestOptions; static;
    class function FromConfig(const AConfig: TLLMConfig): TLLMRequestOptions; static;
  end;

  ILLMProvider = interface
    ['{A1B2C3D4-E5F6-4789-8901-ABCDEF012345}']
    function GetName: string;
    function GetModels: TArray<string>;
    function Chat(const AMessages: TLLMMessages; const AOptions: TLLMRequestOptions): TLLMChatResponse;
    function IsAvailable: Boolean;

    property Name: string read GetName;
    property Models: TArray<string> read GetModels;
  end;

  TLLMStreamCallback = reference to procedure(const Chunk: string; IsDone: Boolean);

  TModelTier = type string;

  TModelTierHelper = record helper for TModelTier
    function DisplayName: string;
  end;

const
  TierSmart          : TModelTier = 'smart';
  TierBalanced       : TModelTier = 'balanced';
  TierFast           : TModelTier = 'fast';
  TierImageGen       : TModelTier = 'image_gen';
  TierVision         : TModelTier = 'vision';
  TierImageFallback  : TModelTier = 'vision_fallback';
  TierVisionFallback : TModelTier = 'vision_fallback';

type
  TChatMessage = record
    Role: string;
    Content: string;

    class function System(const AContent: string): TChatMessage; static;
    class function User(const AContent: string): TChatMessage; static;
    class function Assistant(const AContent: string): TChatMessage; static;
  end;

  TLlmCanonicalRequest = record
    ModelId: string;
    Messages: TArray<TChatMessage>;
    SystemPrompt: string;
    Image: TLlmImageAttachment;
    MaxTokens: Integer;
    Temperature: Double;
    Stream: Boolean;
    RequiredCapabilities: TLlmCapabilities;
    ProviderOptionsJson: string;
    EndpointIdOverride: string;
    ExplicitApiKey: string;
    AllowCrossZoneFallback: Boolean;
    TimeoutMs: Integer;
    CancelToken: ICancellationToken;

    class function Default: TLlmCanonicalRequest; static;
  end;

  TLlmEncodedHttpRequest = record
    Method: TDeepBaseHttpMethod;
    Url: string;
    Body: string;
    ContentType: string;
    Headers: TNetHeaders;
    ExpectedOrigin: string;
    Stream: Boolean;
    TimeoutMs: Integer;
    CancelToken: ICancellationToken;
  end;

  TLlmCanonicalResponse = record
    Success: Boolean;
    Content: string;
    ReasoningText: string;
    FinishReason: string;
    ModelUsed: string;
    RouteUsed: string;
    EndpointUsed: string;
    InputTokens: Integer;
    OutputTokens: Integer;
    TotalTokens: Integer;
    DurationMs: Integer;
    HttpStatus: Integer;
    ToolSuggestions: TArray<TLlmToolCallSuggestion>;
    ProviderExtensionsJson: string;
    ErrorKind: TLlmErrorKind;
    ErrorCode: string;
    ErrorMessage: string;
  end;

  TChatResult = record
    Success: Boolean;
    Content: string;
    ReasoningContent: string;
    FinishReason: string;
    ModelUsed: string;
    PromptTokens: Integer;
    CompletionTokens: Integer;
    TotalTokens: Integer;
    DurationMs: Integer;
    ErrorCode: string;
    ErrorMessage: string;
    ProviderExtensionsJson: string;
    ErrorKind: TLlmErrorKind;
  end;

  TImageGenerationResult = record
    Success: Boolean;
    ImageUrl: string;
    ImageBase64: string;
    MimeType: string;
    ModelUsed: string;
    ProviderUsed: string;
    DurationMs: Integer;
    ErrorCode: string;
    ErrorMessage: string;
  end;

  TProviderConfig = record
    Name: string;
    Endpoint: string;
    ApiFormat: string;
    Priority: Integer;
    HasApiKey: Boolean;
  end;

  TModelInfo = record
    ModelId: string;
    Tier: TModelTier;
    MaxTokens: Integer;
    Temperature: Double;
    SupportsThinking: Boolean;
    SupportsVision: Boolean;
  end;

function LLMProviderToStr(Provider: TLLMProvider): string;
function StrToLLMProvider(const S: string): TLLMProvider;

function LlmWireProtocolToStr(AProtocol: TLlmWireProtocol): string;
function TryLlmWireProtocolFromStr(const S: string; out AProtocol: TLlmWireProtocol): Boolean;
function LlmTrustZoneToStr(AZone: TLlmTrustZone): string;
function TryLlmTrustZoneFromStr(const S: string; out AZone: TLlmTrustZone): Boolean;
function LlmCapabilityToStr(ACap: TLlmCapability): string;
function TryLlmCapabilityFromStr(const S: string; out ACap: TLlmCapability): Boolean;
function LlmErrorKindToStr(AKind: TLlmErrorKind): string;

implementation

function LLMProviderToStr(Provider: TLLMProvider): string;
begin
  case Provider of
    lpOpenAI:    Result := 'openai';
    lpAnthropic: Result := 'anthropic';
    lpAzure:     Result := 'azure';
    lpLiteLLM:   Result := 'litellm';
    lpOllama:    Result := 'ollama';
    lpCustom:    Result := 'custom';
  else
    Result := 'openai';
  end;
end;

function StrToLLMProvider(const S: string): TLLMProvider;
var
  Lower: string;
begin
  Lower := LowerCase(Trim(S));
  if Lower = 'openai' then Result := lpOpenAI
  else if Lower = 'anthropic' then Result := lpAnthropic
  else if Lower = 'azure' then Result := lpAzure
  else if Lower = 'litellm' then Result := lpLiteLLM
  else if Lower = 'ollama' then Result := lpOllama
  else if Lower = 'custom' then Result := lpCustom
  else Result := lpOpenAI;
end;

function LlmWireProtocolToStr(AProtocol: TLlmWireProtocol): string;
begin
  case AProtocol of
    lwpOpenAIChat:        Result := 'openai_chat';
    lwpAnthropicMessages: Result := 'anthropic_messages';
    lwpGeminiContent:     Result := 'gemini_content';
  else
    Result := 'openai_chat';
  end;
end;

function TryLlmWireProtocolFromStr(const S: string;
  out AProtocol: TLlmWireProtocol): Boolean;
var
  LNorm: string;
begin
  LNorm := LowerCase(Trim(S));
  if (LNorm = 'openai_chat') or (LNorm = 'openai') or (LNorm = 'ollama') then
  begin
    AProtocol := lwpOpenAIChat;
    Exit(True);
  end;
  if (LNorm = 'anthropic_messages') or (LNorm = 'anthropic') then
  begin
    AProtocol := lwpAnthropicMessages;
    Exit(True);
  end;
  if (LNorm = 'gemini_content') or (LNorm = 'gemini') then
  begin
    AProtocol := lwpGeminiContent;
    Exit(True);
  end;
  Result := False;
end;

function LlmTrustZoneToStr(AZone: TLlmTrustZone): string;
begin
  case AZone of
    ltzCloud:           Result := 'cloud';
    ltzInternalGateway: Result := 'internal_gateway';
    ltzLocal:           Result := 'local';
  else
    Result := 'cloud';
  end;
end;

function TryLlmTrustZoneFromStr(const S: string;
  out AZone: TLlmTrustZone): Boolean;
var
  LNorm: string;
begin
  LNorm := LowerCase(Trim(S));
  if LNorm = 'cloud' then
  begin
    AZone := ltzCloud;
    Exit(True);
  end;
  if (LNorm = 'internal_gateway') or (LNorm = 'internal') or (LNorm = 'gateway') then
  begin
    AZone := ltzInternalGateway;
    Exit(True);
  end;
  if LNorm = 'local' then
  begin
    AZone := ltzLocal;
    Exit(True);
  end;
  Result := False;
end;

function LlmCapabilityToStr(ACap: TLlmCapability): string;
begin
  case ACap of
    lcChat:       Result := 'chat';
    lcStreaming:  Result := 'streaming';
    lcVision:     Result := 'vision';
    lcTools:      Result := 'tools';
    lcJsonSchema: Result := 'json_schema';
    lcReasoning:  Result := 'reasoning';
  else
    Result := 'chat';
  end;
end;

function TryLlmCapabilityFromStr(const S: string;
  out ACap: TLlmCapability): Boolean;
var
  LNorm: string;
begin
  LNorm := LowerCase(Trim(S));
  if LNorm = 'chat' then begin ACap := lcChat; Exit(True); end;
  if LNorm = 'streaming' then begin ACap := lcStreaming; Exit(True); end;
  if LNorm = 'vision' then begin ACap := lcVision; Exit(True); end;
  if LNorm = 'tools' then begin ACap := lcTools; Exit(True); end;
  if (LNorm = 'json_schema') or (LNorm = 'jsonschema') then begin ACap := lcJsonSchema; Exit(True); end;
  if LNorm = 'reasoning' then begin ACap := lcReasoning; Exit(True); end;
  Result := False;
end;

function LlmErrorKindToStr(AKind: TLlmErrorKind): string;
begin
  case AKind of
    lekNone:                  Result := 'none';
    lekTransport:             Result := 'transport';
    lekTimeout:               Result := 'timeout';
    lekCancelled:             Result := 'cancelled';
    lekAuth:                  Result := 'auth';
    lekRateLimit:             Result := 'rate_limit';
    lekEndpointMismatch:      Result := 'endpoint_mismatch';
    lekUnsupportedCapability: Result := 'unsupported_capability';
    lekProtocolDecode:        Result := 'protocol_decode';
    lekPolicyBlocked:         Result := 'policy_blocked';
    lekCatalogInvalid:        Result := 'catalog_invalid';
  else
    Result := 'transport';
  end;
end;

{ TLLMConfig }

procedure TLLMConfig.Init;
begin
  Name := 'Default';
  Provider := lpOpenAI;
  BaseUrl := '';
  ApiKey := '';
  Model := 'gpt-4o-mini';
  MaxTokens := 4096;
  Temperature := 0.7;
  SystemPrompt := '';
  InputTokenPrice := 0.00015;
  OutputTokenPrice := 0.0006;
  IsEnabled := True;
  IsDefault := False;
end;

function TLLMConfig.ProviderToStr: string;
begin
  Result := LLMProviderToStr(Provider);
end;

class function TLLMConfig.StrToProvider(const S: string): TLLMProvider;
begin
  Result := StrToLLMProvider(S);
end;

{ TLLMMessage }

class function TLLMMessage.System(const AContent: string): TLLMMessage;
begin
  Result.Role := 'system';
  Result.Content := AContent;
end;

class function TLLMMessage.User(const AContent: string): TLLMMessage;
begin
  Result.Role := 'user';
  Result.Content := AContent;
end;

class function TLLMMessage.Assistant(const AContent: string): TLLMMessage;
begin
  Result.Role := 'assistant';
  Result.Content := AContent;
end;

{ TLLMChatResponse }

procedure TLLMChatResponse.Init;
begin
  Success := False;
  Content := '';
  FinishReason := '';
  InputTokens := 0;
  OutputTokens := 0;
  TotalTokens := 0;
  DurationMs := 0;
  ErrorCode := '';
  ErrorMessage := '';
end;

{ TLLMRequestOptions }

class function TLLMRequestOptions.Default: TLLMRequestOptions;
begin
  Result.Model := '';
  Result.MaxTokens := 4096;
  Result.Temperature := 0.7;
  Result.TopP := 1.0;
  SetLength(Result.Stop, 0);
  Result.Stream := False;
end;

class function TLLMRequestOptions.FromConfig(const AConfig: TLLMConfig): TLLMRequestOptions;
begin
  Result.Model := AConfig.Model;
  Result.MaxTokens := AConfig.MaxTokens;
  Result.Temperature := AConfig.Temperature;
  Result.TopP := 1.0;
  SetLength(Result.Stop, 0);
  Result.Stream := False;
end;

{ TModelTierHelper }

function TModelTierHelper.DisplayName: string;
begin
  if Self = TierSmart then Result := 'Smart'
  else if Self = TierBalanced then Result := 'Balanced'
  else if Self = TierFast then Result := 'Fast'
  else if Self = TierImageGen then Result := 'Image Generation'
  else if Self = TierVision then Result := 'Vision'
  else if Self = TierVisionFallback then Result := 'Image Fallback'
  else Result := string(Self);
end;

{ TChatMessage }

class function TChatMessage.System(const AContent: string): TChatMessage;
begin
  Result.Role := 'system';
  Result.Content := AContent;
end;

class function TChatMessage.User(const AContent: string): TChatMessage;
begin
  Result.Role := 'user';
  Result.Content := AContent;
end;

class function TChatMessage.Assistant(const AContent: string): TChatMessage;
begin
  Result.Role := 'assistant';
  Result.Content := AContent;
end;

{ TLlmCanonicalRequest }

class function TLlmCanonicalRequest.Default: TLlmCanonicalRequest;
begin
  Result := System.Default(TLlmCanonicalRequest);
  Result.Temperature := -1;
  Result.RequiredCapabilities := [lcChat];
  Result.AllowCrossZoneFallback := False;
  Result.TimeoutMs := 120000;
end;

end.

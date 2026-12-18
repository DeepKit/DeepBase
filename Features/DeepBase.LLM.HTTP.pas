unit DeepBase.LLM.HTTP;

{ ============================================================================
  DeepBase.LLM.HTTP - Thin Wire Transport Adapter over Frozen 3 Codecs
  ----------------------------------------------------------------------------
  Delegates request/response encoding & SSE delta decoding to DeepBase.LLM.Codecs
  and enforces redirect origin validation on credentialed HTTP hops.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.DateUtils,
  System.Net.URLClient,
  System.JSON,
  DeepBase.LLM.Types,
  DeepBase.LLM.Codecs,
  DeepBase.Net.Transport;

type
  TLLMHttpClient = class
  private
    FTransport: IDeepBaseHttpTransport;
    FTimeoutMs: Integer;

    function ResolveProtocol(const AApiFormat: string): TLlmWireProtocol;
    function BuildAdHocEndpoint(const AEndpoint, AApiFormat: string): TLlmEndpointSpec;
    function ExtractStreamDelta(const AApiFormat, AData: string): string;
    function MapErrorToCode(AHttpStatus: Integer; const AResponseBody: string): string;
    function BuildHeaders(const AApiKey, AApiFormat: string;
      AStreaming: Boolean = False): TNetHeaders;
    function SendWithOriginGuard(const ARequest: TDeepBaseHttpTransportRequest;
      const AExpectedOrigin: string; out AOriginMismatch: Boolean): TDeepBaseHttpTransportResponse;
    function SendCanonicalInternal(const AEndpoint, AApiKey, AApiFormat,
      AModelId: string; const AMessages: TArray<TChatMessage>;
      const AImageBase64, AImageMimeType, ASystemPrompt: string;
      AMaxTokens: Integer; ATemperature: Double;
      out AResult: TChatResult): Boolean;
  public
    constructor Create(ATimeoutSec: Integer = 120);
    destructor Destroy; override;

    procedure SetHttpTransport(const ATransport: IDeepBaseHttpTransport);

    function Send(const AEndpoint, AApiKey, AApiFormat, AModelId: string;
      const AMessages: TArray<TChatMessage>; AMaxTokens: Integer;
      ATemperature: Double; out AResult: TChatResult): Boolean;

    function SendVision(const AEndpoint, AApiKey, AApiFormat, AModelId: string;
      const AImageBase64: string; const AImageMimeType: string;
      const ASystemPrompt, AUserPrompt: string;
      AMaxTokens: Integer; ATemperature: Double; out AResult: TChatResult): Boolean;

    function GenerateImage(const AEndpoint, AApiKey, AApiFormat, AModelId,
      APrompt, ASize: string; out AResult: TImageGenerationResult): Boolean;

    function SendStream(const AEndpoint, AApiKey, AApiFormat, AModelId: string;
      const AMessages: TArray<TChatMessage>; AMaxTokens: Integer;
      ATemperature: Double; AOnChunk: TProc<string>; AOnError: TProc<string>;
      out AResult: TChatResult): Boolean;

    function FetchModels(const AEndpoint, AApiKey, AApiFormat: string): TArray<string>; overload;
    function FetchModels(const AEndpoint, AApiKey, AApiFormat: string;
      out AErrorMsg: string): TArray<string>; overload;

    property HttpTransport: IDeepBaseHttpTransport read FTransport write SetHttpTransport;
  end;

implementation

uses
  System.StrUtils;

function GetHeaderIgnoreCase(const AHeaders: TNetHeaders;
  const AName: string): string;
var
  H: TNameValuePair;
begin
  for H in AHeaders do
    if SameText(H.Name, AName) then
      Exit(H.Value);
  Result := '';
end;

function CanonicalToChatResult(const ACano: TLlmCanonicalResponse): TChatResult;
begin
  Result := Default(TChatResult);
  Result.Success := ACano.Success;
  Result.Content := ACano.Content;
  Result.ReasoningContent := ACano.ReasoningText;
  Result.FinishReason := ACano.FinishReason;
  Result.ModelUsed := ACano.ModelUsed;
  Result.PromptTokens := ACano.InputTokens;
  Result.CompletionTokens := ACano.OutputTokens;
  Result.TotalTokens := ACano.TotalTokens;
  Result.DurationMs := ACano.DurationMs;
  Result.ErrorCode := ACano.ErrorCode;
  Result.ErrorMessage := ACano.ErrorMessage;
  Result.ProviderExtensionsJson := ACano.ProviderExtensionsJson;
  Result.ErrorKind := ACano.ErrorKind;
  if (Result.Content = '') and (Result.ReasoningContent <> '') then
    Result.Content := Result.ReasoningContent;
end;

{ TLLMHttpClient }

constructor TLLMHttpClient.Create(ATimeoutSec: Integer);
begin
  inherited Create;
  FTimeoutMs := ATimeoutSec * 1000;
  FTransport := TDeepBaseSystemNetTransport.Create;
end;

destructor TLLMHttpClient.Destroy;
begin
  FTransport := nil;
  inherited;
end;

procedure TLLMHttpClient.SetHttpTransport(const ATransport: IDeepBaseHttpTransport);
begin
  if ATransport = nil then
    FTransport := TDeepBaseSystemNetTransport.Create
  else
    FTransport := ATransport;
end;

function TLLMHttpClient.ResolveProtocol(const AApiFormat: string): TLlmWireProtocol;
begin
  if not TryLlmWireProtocolFromStr(AApiFormat, Result) then
    Result := lwpOpenAIChat;
end;

function TLLMHttpClient.BuildAdHocEndpoint(const AEndpoint,
  AApiFormat: string): TLlmEndpointSpec;
begin
  Result := Default(TLlmEndpointSpec);
  Result.EndpointId := 'ad-hoc';
  Result.BaseUrl := Trim(AEndpoint);
  Result.ProviderKind := LowerCase(Trim(AApiFormat));
  Result.WireProtocol := ResolveProtocol(AApiFormat);
  Result.TrustZone := ltzCloud;
  Result.RequiresApiKey := False;
  Result.BoundOrigin := CanonicalizeHttpOrigin(Result.BaseUrl);
end;

function TLLMHttpClient.ExtractStreamDelta(const AApiFormat,
  AData: string): string;
var
  LCodec: ILlmProtocolCodec;
  LText, LReason: string;
  LSugg: TLlmToolCallSuggestion;
  LHasTool: Boolean;
begin
  LCodec := CreateLlmCodec(ResolveProtocol(AApiFormat));
  LCodec.TryParseStreamChunk(AData, LText, LReason, LSugg, LHasTool);
  if LText <> '' then
    Result := LText
  else
    Result := LReason;
end;

function TLLMHttpClient.MapErrorToCode(AHttpStatus: Integer;
  const AResponseBody: string): string;
begin
  case AHttpStatus of
    401, 403: Result := 'auth_error';
    429: Result := 'rate_limited';
    500..599: Result := 'server_error';
  else
    Result := 'http_' + IntToStr(AHttpStatus);
  end;
end;

function TLLMHttpClient.BuildHeaders(const AApiKey, AApiFormat: string;
  AStreaming: Boolean): TNetHeaders;

  procedure AddHeader(const AName, AValue: string);
  begin
    if AValue = '' then
      Exit;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := TNameValuePair.Create(AName, AValue);
  end;

begin
  SetLength(Result, 0);
  if SameText(AApiFormat, 'anthropic') then
  begin
    AddHeader('x-api-key', AApiKey);
    AddHeader('anthropic-version', '2023-06-01');
  end
  else if SameText(AApiFormat, 'gemini') then
    AddHeader('x-goog-api-key', AApiKey)
  else if Trim(AApiKey) <> '' then
    AddHeader('Authorization', 'Bearer ' + AApiKey);

  AddHeader('Content-Type', 'application/json');
  if AStreaming then
    AddHeader('Accept', 'text/event-stream');
end;

function TLLMHttpClient.SendWithOriginGuard(
  const ARequest: TDeepBaseHttpTransportRequest; const AExpectedOrigin: string;
  out AOriginMismatch: Boolean): TDeepBaseHttpTransportResponse;
var
  LReq: TDeepBaseHttpTransportRequest;
  LLoc, LRedirOrigin: string;
  LHops: Integer;
begin
  AOriginMismatch := False;
  if FTransport = nil then
    FTransport := TDeepBaseSystemNetTransport.Create;

  LReq := ARequest;
  LHops := 0;
  repeat
    LReq.FollowRedirects := False;
    LReq.MaxRedirects := 0;
    LReq.ValidateTlsCertificates := True;
    Result := FTransport.Send(LReq);
    if not IsHttpRedirectStatus(Result.StatusCode) then
      Exit;

    LLoc := GetHeaderIgnoreCase(Result.Headers, 'Location');
    LRedirOrigin := ResolveRedirectTargetOrigin(LReq.Url, LLoc);
    if (LRedirOrigin = '') or ((AExpectedOrigin <> '') and
       not SameText(LRedirOrigin, AExpectedOrigin)) then
    begin
      AOriginMismatch := True;
      Exit;
    end;
    Inc(LHops);
    if LHops > 5 then
      Exit;
    LReq.Url := LLoc;
  until False;
end;

function TLLMHttpClient.SendCanonicalInternal(const AEndpoint, AApiKey,
  AApiFormat, AModelId: string; const AMessages: TArray<TChatMessage>;
  const AImageBase64, AImageMimeType, ASystemPrompt: string;
  AMaxTokens: Integer; ATemperature: Double;
  out AResult: TChatResult): Boolean;
var
  LCodec: ILlmProtocolCodec;
  LEndpoint: TLlmEndpointSpec;
  LReq: TLlmCanonicalRequest;
  LHttpReq: TLlmEncodedHttpRequest;
  LTransportReq: TDeepBaseHttpTransportRequest;
  LCanoResp: TLlmCanonicalResponse;
  LResp: TDeepBaseHttpTransportResponse;
  LOriginMismatch: Boolean;
begin
  Result := False;
  AResult := Default(TChatResult);
  AResult.ModelUsed := AModelId;

  LCodec := CreateLlmCodec(ResolveProtocol(AApiFormat));
  LEndpoint := BuildAdHocEndpoint(AEndpoint, AApiFormat);

  LReq := TLlmCanonicalRequest.Default;
  LReq.ModelId := AModelId;
  LReq.Messages := AMessages;
  LReq.SystemPrompt := ASystemPrompt;
  LReq.Image.Base64Data := AImageBase64;
  LReq.Image.MimeType := AImageMimeType;
  LReq.MaxTokens := AMaxTokens;
  LReq.Temperature := ATemperature;
  LReq.Stream := False;
  LReq.TimeoutMs := FTimeoutMs;

  if not LCodec.BuildRequest(LEndpoint, AModelId, LReq, AApiKey, LHttpReq, LCanoResp) then
  begin
    AResult := CanonicalToChatResult(LCanoResp);
    Exit(False);
  end;

  try
    LTransportReq := TDeepBaseHttpTransportRequest.Create(LHttpReq.Method, LHttpReq.Url);
    LTransportReq.Body := LHttpReq.Body;
    LTransportReq.ContentType := LHttpReq.ContentType;
    LTransportReq.Headers := LHttpReq.Headers;
    LTransportReq.TimeoutMs := FTimeoutMs;

    LResp := SendWithOriginGuard(LTransportReq, LHttpReq.ExpectedOrigin, LOriginMismatch);
    if LOriginMismatch then
    begin
      AResult.ErrorKind := lekEndpointMismatch;
      AResult.ErrorCode := 'endpoint_mismatch';
      AResult.ErrorMessage := 'Refused credentialed redirect to unverified host';
      Exit(False);
    end;

    if (LResp.StatusCode >= 200) and (LResp.StatusCode < 300) then
    begin
      LCanoResp := LCodec.ParseResponse(LResp.StatusCode, LResp.Body,
        AModelId, LEndpoint.EndpointId, '');
      AResult := CanonicalToChatResult(LCanoResp);
      Result := AResult.Success;
    end
    else
    begin
      AResult.ErrorKind := MapHttpStatusToLlmErrorKind(LResp.StatusCode, LResp.Body);
      AResult.ErrorMessage := Format('HTTP %d: %s',
        [LResp.StatusCode, Copy(LResp.Body, 1, 200)]);
      AResult.ErrorCode := MapErrorToCode(LResp.StatusCode, LResp.Body);
    end;
  except
    on E: EDeepBaseNetTransportTimeoutError do
    begin
      AResult.ErrorKind := lekTimeout;
      AResult.ErrorCode := 'timeout';
      AResult.ErrorMessage := E.Message;
    end;
    on E: Exception do
    begin
      AResult.ErrorKind := lekTransport;
      AResult.ErrorCode := IfThen(AImageBase64 <> '', 'vision_network_error', 'network_error');
      AResult.ErrorMessage := IfThen(AImageBase64 <> '', 'Vision: ' + E.Message, E.Message);
    end;
  end;
end;

function TLLMHttpClient.Send(const AEndpoint, AApiKey, AApiFormat,
  AModelId: string; const AMessages: TArray<TChatMessage>;
  AMaxTokens: Integer; ATemperature: Double; out AResult: TChatResult): Boolean;
begin
  Result := SendCanonicalInternal(AEndpoint, AApiKey, AApiFormat, AModelId,
    AMessages, '', '', '', AMaxTokens, ATemperature, AResult);
end;

function TLLMHttpClient.SendVision(const AEndpoint, AApiKey, AApiFormat,
  AModelId: string; const AImageBase64, AImageMimeType, ASystemPrompt,
  AUserPrompt: string; AMaxTokens: Integer; ATemperature: Double;
  out AResult: TChatResult): Boolean;
var
  LMsgs: TArray<TChatMessage>;
  LMime: string;
begin
  LMime := Trim(AImageMimeType);
  if LMime = '' then
    LMime := 'image/png';
  SetLength(LMsgs, 1);
  LMsgs[0] := TChatMessage.User(AUserPrompt);
  Result := SendCanonicalInternal(AEndpoint, AApiKey, AApiFormat, AModelId,
    LMsgs, AImageBase64, LMime, ASystemPrompt, AMaxTokens, ATemperature, AResult);
  if not Result and (AResult.ErrorCode.StartsWith('http_')) then
    AResult.ErrorMessage := 'Vision ' + AResult.ErrorMessage;
end;

function TLLMHttpClient.GenerateImage(const AEndpoint, AApiKey, AApiFormat,
  AModelId, APrompt, ASize: string; out AResult: TImageGenerationResult): Boolean;
var
  Json, Item: TJSONObject;
  Data: TJSONArray;
  Url, ExpectedOrigin: string;
  Req: TDeepBaseHttpTransportRequest;
  Response: TDeepBaseHttpTransportResponse;
  StartedAt: TDateTime;
  LOriginMismatch: Boolean;
begin
  Result := False;
  AResult := Default(TImageGenerationResult);
  AResult.ModelUsed := AModelId;
  AResult.MimeType := 'image/png';
  StartedAt := Now;

  if SameText(AApiFormat, 'anthropic') then
  begin
    AResult.ErrorCode := 'unsupported_provider';
    AResult.ErrorMessage := 'Anthropic image generation is not supported by this adapter';
    Exit;
  end;

  Url := Trim(AEndpoint);
  if not Url.EndsWith('/') then
    Url := Url + '/';
  Url := Url + 'images/generations';
  ExpectedOrigin := CanonicalizeHttpOrigin(Url);

  Json := TJSONObject.Create;
  try
    Json.AddPair('model', AModelId);
    Json.AddPair('prompt', APrompt);
    Json.AddPair('size', ASize);
    Json.AddPair('response_format', 'b64_json');
    try
      Req := TDeepBaseHttpTransportRequest.Create(dbhmPost, Url);
      Req.Body := Json.ToJSON;
      Req.ContentType := 'application/json';
      Req.Headers := BuildHeaders(AApiKey, AApiFormat);
      Req.TimeoutMs := FTimeoutMs;
      Response := SendWithOriginGuard(Req, ExpectedOrigin, LOriginMismatch);
      AResult.DurationMs := MilliSecondsBetween(Now, StartedAt);
      if LOriginMismatch then
      begin
        AResult.ErrorCode := 'endpoint_mismatch';
        AResult.ErrorMessage := 'Refused image generation redirect to unverified host';
        Exit;
      end;
      if Response.StatusCode <> 200 then
      begin
        AResult.ErrorCode := MapErrorToCode(Response.StatusCode, Response.Body);
        AResult.ErrorMessage := Format('Image HTTP %d: %s',
          [Response.StatusCode, Copy(Response.Body, 1, 200)]);
        Exit;
      end;

      Item := TJSONObject.ParseJSONValue(Response.Body) as TJSONObject;
      try
        if (Item <> nil) and Item.TryGetValue<TJSONArray>('data', Data) and
           (Data.Count > 0) and (Data.Items[0] is TJSONObject) then
        begin
          AResult.ImageBase64 := (Data.Items[0] as TJSONObject).GetValue<string>('b64_json', '');
          AResult.ImageUrl := (Data.Items[0] as TJSONObject).GetValue<string>('url', '');
          AResult.Success := (AResult.ImageBase64 <> '') or (AResult.ImageUrl <> '');
          Result := AResult.Success;
          if not Result then
          begin
            AResult.ErrorCode := 'empty_image';
            AResult.ErrorMessage := 'Image generation response did not include b64_json or url';
          end;
        end
        else
        begin
          AResult.ErrorCode := 'bad_response';
          AResult.ErrorMessage := 'Invalid image generation response';
        end;
      finally
        Item.Free;
      end;
    except
      on E: Exception do
      begin
        AResult.DurationMs := MilliSecondsBetween(Now, StartedAt);
        AResult.ErrorCode := 'image_network_error';
        AResult.ErrorMessage := E.Message;
      end;
    end;
  finally
    Json.Free;
  end;
end;

function TLLMHttpClient.SendStream(const AEndpoint, AApiKey, AApiFormat,
  AModelId: string; const AMessages: TArray<TChatMessage>;
  AMaxTokens: Integer; ATemperature: Double; AOnChunk: TProc<string>;
  AOnError: TProc<string>; out AResult: TChatResult): Boolean;
var
  LCodec: ILlmProtocolCodec;
  LEndpoint: TLlmEndpointSpec;
  LCanoReq: TLlmCanonicalRequest;
  LHttpReq: TLlmEncodedHttpRequest;
  LCanoErr: TLlmCanonicalResponse;
  Req: TDeepBaseHttpTransportRequest;
  Response: TDeepBaseHttpTransportResponse;
  StreamingTransport: IDeepBaseStreamingTransport;
  LResult: TChatResult;
  LOriginMismatch: Boolean;
begin
  Result := False;
  LResult := Default(TChatResult);
  LResult.ModelUsed := AModelId;

  LCodec := CreateLlmCodec(ResolveProtocol(AApiFormat));
  LEndpoint := BuildAdHocEndpoint(AEndpoint, AApiFormat);
  LCanoReq := TLlmCanonicalRequest.Default;
  LCanoReq.ModelId := AModelId;
  LCanoReq.Messages := AMessages;
  LCanoReq.MaxTokens := AMaxTokens;
  LCanoReq.Temperature := ATemperature;
  LCanoReq.Stream := True;
  LCanoReq.TimeoutMs := FTimeoutMs;

  if not LCodec.BuildRequest(LEndpoint, AModelId, LCanoReq, AApiKey, LHttpReq, LCanoErr) then
  begin
    AResult := CanonicalToChatResult(LCanoErr);
    if Assigned(AOnError) then
      AOnError(AResult.ErrorMessage);
    Exit;
  end;

  try
    Req := TDeepBaseHttpTransportRequest.Create(LHttpReq.Method, LHttpReq.Url);
    Req.Body := LHttpReq.Body;
    Req.ContentType := LHttpReq.ContentType;
    Req.Headers := LHttpReq.Headers;
    Req.TimeoutMs := FTimeoutMs;
    Req.FollowRedirects := False;
    Req.MaxRedirects := 0;

    if Supports(FTransport, IDeepBaseStreamingTransport, StreamingTransport) then
    begin
      Response := StreamingTransport.SendStreaming(Req,
        procedure(const AChunk: string; var ACancel: Boolean)
        var
          Token: string;
        begin
          Token := ExtractStreamDelta(AApiFormat, AChunk);
          if Token <> '' then
          begin
            LResult.Content := LResult.Content + Token;
            if Assigned(AOnChunk) then
              AOnChunk(Token);
          end;
        end, nil);
    end
    else
    begin
      Response := SendWithOriginGuard(Req, LHttpReq.ExpectedOrigin, LOriginMismatch);
      if LOriginMismatch then
      begin
        LResult.ErrorKind := lekEndpointMismatch;
        LResult.ErrorCode := 'endpoint_mismatch';
        LResult.ErrorMessage := 'Refused credentialed streaming redirect to unverified host';
        if Assigned(AOnError) then
          AOnError(LResult.ErrorMessage);
        AResult := LResult;
        Exit;
      end;

      if Response.StatusCode = 200 then
      begin
        var BodyStream := TStringStream.Create(Response.Body, TEncoding.UTF8);
        var Reader := TStreamReader.Create(BodyStream, TEncoding.UTF8, True);
        try
          while not Reader.EndOfStream do
          begin
            var LLine := TrimRight(Reader.ReadLine);
            if not LLine.StartsWith('data: ') then
              Continue;
            var Data := LLine.Substring(6);
            if Data = '[DONE]' then
              Break;
            var Token := ExtractStreamDelta(AApiFormat, Data);
            if Token <> '' then
            begin
              LResult.Content := LResult.Content + Token;
              if Assigned(AOnChunk) then
                AOnChunk(Token);
            end;
          end;
        finally
          Reader.Free;
          BodyStream.Free;
        end;
      end;
    end;

    if IsHttpRedirectStatus(Response.StatusCode) then
    begin
      var LLoc := GetHeaderIgnoreCase(Response.Headers, 'Location');
      var LRedir := ResolveRedirectTargetOrigin(Req.Url, LLoc);
      if (LRedir = '') or not SameText(LRedir, LHttpReq.ExpectedOrigin) then
      begin
        LResult.ErrorKind := lekEndpointMismatch;
        LResult.ErrorCode := 'endpoint_mismatch';
        LResult.ErrorMessage := 'Refused credentialed streaming redirect to unverified host';
        if Assigned(AOnError) then
          AOnError(LResult.ErrorMessage);
        AResult := LResult;
        Exit;
      end;
    end;

    if Response.StatusCode <> 200 then
    begin
      LResult.ErrorKind := MapHttpStatusToLlmErrorKind(Response.StatusCode, Response.Body);
      LResult.ErrorMessage := Format('HTTP %d: %s',
        [Response.StatusCode, Copy(Response.Body, 1, 200)]);
      LResult.ErrorCode := MapErrorToCode(Response.StatusCode, Response.Body);
      if Assigned(AOnError) then
        AOnError(LResult.ErrorMessage);
      AResult := LResult;
      Exit;
    end;

    if LResult.Content = '' then
    begin
      LResult.ErrorCode := 'empty_stream';
      LResult.ErrorMessage := 'stream returned no content';
      if Assigned(AOnError) then
        AOnError(LResult.ErrorMessage);
      AResult := LResult;
      Exit;
    end;

    LResult.Success := True;
    Result := True;
  except
    on E: Exception do
    begin
      LResult.ErrorKind := lekTransport;
      LResult.ErrorMessage := E.Message;
      LResult.ErrorCode := 'stream_error';
      if Assigned(AOnError) then
        AOnError(E.Message);
    end;
  end;
  AResult := LResult;
end;

function TLLMHttpClient.FetchModels(const AEndpoint, AApiKey,
  AApiFormat: string): TArray<string>;
var
  LErr: string;
begin
  Result := FetchModels(AEndpoint, AApiKey, AApiFormat, LErr);
end;

function TLLMHttpClient.FetchModels(const AEndpoint, AApiKey,
  AApiFormat: string; out AErrorMsg: string): TArray<string>;

  function TryParseModelIds(const ABody: string; out AIds: TArray<string>): Boolean;
  var
    Obj, Item: TJSONObject;
    Arr: TJSONArray;
    I: Integer;
    LId: string;
  begin
    SetLength(AIds, 0);
    Obj := TJSONObject.ParseJSONValue(ABody) as TJSONObject;
    if Obj = nil then
      Exit(False);
    try
      Arr := Obj.GetValue('data') as TJSONArray;
      if Arr = nil then
        Arr := Obj.GetValue('models') as TJSONArray;
      if Arr = nil then
        Exit(False);
      for I := 0 to Arr.Count - 1 do
      begin
        Item := Arr.Items[I] as TJSONObject;
        if Item = nil then
          Continue;
        LId := Item.GetValue<string>('id', '');
        if LId = '' then
          LId := Item.GetValue<string>('name', '');
        if LId <> '' then
        begin
          SetLength(AIds, Length(AIds) + 1);
          AIds[High(AIds)] := LId;
        end;
      end;
      Result := True;
    finally
      Obj.Free;
    end;
  end;

  function GetModelsOnce(const AUrl: string; out AIds: TArray<string>;
    out AStatusErr: string): Boolean;
  var
    Request: TDeepBaseHttpTransportRequest;
    Response: TDeepBaseHttpTransportResponse;
    LOriginMismatch: Boolean;
  begin
    Result := False;
    AStatusErr := '';
    Request := TDeepBaseHttpTransportRequest.Create(dbhmGet, AUrl);
    Request.Headers := BuildHeaders(AApiKey, AApiFormat);
    Request.TimeoutMs := FTimeoutMs;
    try
      Response := SendWithOriginGuard(Request, CanonicalizeHttpOrigin(AUrl), LOriginMismatch);
      if LOriginMismatch then
      begin
        AStatusErr := 'Refused credentialed redirect to unverified host';
        Exit(False);
      end;
    except
      on E: Exception do
      begin
        AStatusErr := E.Message;
        Exit;
      end;
    end;
    if Response.StatusCode = 200 then
    begin
      if not TryParseModelIds(Response.Body, AIds) then
      begin
        AStatusErr := 'unrecognized models response format';
        Exit(False);
      end;
      Result := True;
    end
    else
      AStatusErr := Format('HTTP %d: %s',
        [Response.StatusCode, Copy(Response.Body, 1, 200)]);
  end;

var
  LUrl, LStatusErr: string;
begin
  SetLength(Result, 0);
  AErrorMsg := '';
  try
    if Trim(AEndpoint) = '' then
    begin
      AErrorMsg := 'endpoint is empty';
      Exit;
    end;

    LUrl := Trim(AEndpoint);
    while LUrl.EndsWith('/') do
      Delete(LUrl, Length(LUrl), 1);
    if not GetModelsOnce(LUrl + '/models', Result, LStatusErr) then
    begin
      SetLength(Result, 0);
      if SameText(AApiFormat, 'ollama') and
         GetModelsOnce(LUrl + '/api/tags', Result, LStatusErr) then
      begin
        if Length(Result) = 0 then
          AErrorMsg := LStatusErr;
        Exit;
      end;
      AErrorMsg := LStatusErr;
    end
    else if Length(Result) = 0 then
      AErrorMsg := 'models list is empty';
  except
    on E: Exception do
    begin
      SetLength(Result, 0);
      AErrorMsg := E.Message;
    end;
  end;
end;

end.

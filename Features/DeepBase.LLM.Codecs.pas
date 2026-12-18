unit DeepBase.LLM.Codecs;

{ ============================================================================
  DeepBase.LLM.Codecs - Frozen 3 Wire Protocol Codecs Entry & OpenAI Codec
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Net.URLClient,
  DeepBase.Net.Transport,
  DeepBase.LLM.Types;

type
  ILlmProtocolCodec = interface
    ['{7291493A-0548-4991-BD9E-D2D912CDF03C}']
    function GetProtocol: TLlmWireProtocol;
    function GetImplementedCapabilities: TLlmCapabilities;
    function BuildRequest(const AEndpoint: TLlmEndpointSpec;
      const ARemoteModelId: string; const AReq: TLlmCanonicalRequest;
      const AApiKey: string; out AHttpReq: TLlmEncodedHttpRequest;
      out AErr: TLlmCanonicalResponse): Boolean;
    function ParseResponse(const AStatusCode: Integer;
      const ABody, AModelUsed, AEndpointUsed, ARouteUsed: string): TLlmCanonicalResponse;
    function TryParseStreamChunk(const AData: string; out ATextDelta,
      AReasoningDelta: string; out AToolSuggestion: TLlmToolCallSuggestion;
      out AHasToolSuggestion: Boolean): Boolean;

    property Protocol: TLlmWireProtocol read GetProtocol;
    property ImplementedCapabilities: TLlmCapabilities read GetImplementedCapabilities;
  end;

function CreateLlmCodec(AProtocol: TLlmWireProtocol): ILlmProtocolCodec;
function CheckEffectiveCapabilities(ARequired, ADeclared,
  ACodecImplemented: TLlmCapabilities; out AMissing: TLlmCapabilities): Boolean;
function CanonicalizeHttpOrigin(const AUrl: string): string;
function ResolveRedirectTargetOrigin(const ABaseUrl, ALocation: string): string;
function MapHttpStatusToLlmErrorKind(AStatusCode: Integer;
  const ABody: string): TLlmErrorKind;
function IsHttpRedirectStatus(AStatusCode: Integer): Boolean;

// Shared wire codec helpers (reused by DeepBase.LLM.Codecs.Vendors)
function TrimTrailingSlash(const S: string): string;
function MergeProviderOptionsJson(ATarget: TJSONObject;
  const AProviderOptionsJson: string; const AReservedKeys: array of string;
  out AError: string): Boolean;
function CollectUnknownPairsJson(ASource: TJSONObject;
  const AKnownKeys: array of string): string; overload;
function CollectUnknownPairsJson(ASource: TJSONObject;
  const AKnownKeys: array of string; ASecondarySource: TJSONObject;
  const ASecondaryKnown: array of string): string; overload;
procedure AddNetHeader(var AHeaders: TNetHeaders; const AName, AValue: string);
procedure InitHttpEnvelope(const AUrl: string; const AReq: TLlmCanonicalRequest;
  out AHttpReq: TLlmEncodedHttpRequest);
function MakeErrorResponse(AStatusCode: Integer; AKind: TLlmErrorKind;
  const ACode, AMsg, AModelUsed, AEndpointUsed, ARouteUsed: string): TLlmCanonicalResponse;
function ParseJsonObjectStrict(const ABody: string; out AObj: TJSONObject): Boolean;
function TryBeginParseJsonResponse(AStatusCode: Integer; const ABody,
  AProtoName, AModelUsed, AEndpointUsed, ARouteUsed: string;
  out ARoot: TJSONObject; out AErrResp: TLlmCanonicalResponse): Boolean;
function ExtractJsonStringOrSerialized(AVal: TJSONValue): string;
procedure AppendNonEmptyText(var ATarget: string; const APiece: string);
procedure AddToolSuggestion(var ALst: TArray<TLlmToolCallSuggestion>;
  const AId, AName, AArgs: string);

implementation

uses
  System.StrUtils,
  DeepBase.LLM.Codecs.Vendors;

function TrimTrailingSlash(const S: string): string;
begin
  Result := Trim(S);
  while Result.EndsWith('/') do
    Delete(Result, Length(Result), 1);
end;

function CanonicalizeHttpOrigin(const AUrl: string): string;
var
  LUri: TURI;
  LScheme, LHost: string;
  LPort: Integer;
begin
  Result := '';
  if Trim(AUrl) = '' then Exit;
  try
    LUri := TURI.Create(Trim(AUrl));
    LScheme := LowerCase(Trim(LUri.Scheme));
    LHost := LowerCase(Trim(LUri.Host));
    if (LScheme = '') or (LHost = '') then Exit;
    LPort := LUri.Port;
    if LPort <= 0 then
    begin
      if LScheme = 'https' then LPort := 443
      else if LScheme = 'http' then LPort := 80
      else LPort := 0;
    end;
    Result := Format('%s://%s:%d', [LScheme, LHost, LPort]);
  except
    Result := '';
  end;
end;

function ResolveRedirectTargetOrigin(const ABaseUrl, ALocation: string): string;
var
  LLoc: string;
begin
  LLoc := Trim(ALocation);
  if LLoc = '' then Exit('');
  if LLoc.StartsWith('/') then Exit(CanonicalizeHttpOrigin(ABaseUrl));
  Result := CanonicalizeHttpOrigin(LLoc);
end;

function MapHttpStatusToLlmErrorKind(AStatusCode: Integer;
  const ABody: string): TLlmErrorKind;
begin
  if (AStatusCode = 401) or (AStatusCode = 403) then Exit(lekAuth);
  if AStatusCode = 429 then Exit(lekRateLimit);
  if AStatusCode = 0 then Exit(lekTransport);
  if (AStatusCode >= 200) and (AStatusCode < 300) then Exit(lekNone);
  Result := lekTransport;
end;

function IsHttpRedirectStatus(AStatusCode: Integer): Boolean;
begin
  Result := (AStatusCode = 301) or (AStatusCode = 302) or
            (AStatusCode = 303) or (AStatusCode = 307) or (AStatusCode = 308);
end;

function CheckEffectiveCapabilities(ARequired, ADeclared,
  ACodecImplemented: TLlmCapabilities; out AMissing: TLlmCapabilities): Boolean;
begin
  AMissing := ARequired - (ADeclared * ACodecImplemented);
  Result := (AMissing = []);
end;

function KeyInList(const AKey: string; const AList: array of string): Boolean;
var
  Item: string;
begin
  for Item in AList do
    if SameText(AKey, Item) then Exit(True);
  Result := False;
end;

function MergeProviderOptionsJson(ATarget: TJSONObject;
  const AProviderOptionsJson: string; const AReservedKeys: array of string;
  out AError: string): Boolean;
var
  LOptVal: TJSONValue;
  LPair: TJSONPair;
  LKey: string;
begin
  AError := '';
  if Trim(AProviderOptionsJson) = '' then Exit(True);
  LOptVal := TJSONObject.ParseJSONValue(AProviderOptionsJson, False, True);
  if LOptVal = nil then begin AError := 'ProviderOptionsJson is not valid JSON'; Exit(False); end;
  try
    if not (LOptVal is TJSONObject) then
    begin
      AError := 'ProviderOptionsJson must be a JSON object';
      Exit(False);
    end;
    for LPair in TJSONObject(LOptVal) do
    begin
      LKey := LPair.JsonString.Value;
      if KeyInList(LKey, AReservedKeys) then Continue;
      ATarget.RemovePair(LKey).Free;
      ATarget.AddPair(LKey, LPair.JsonValue.Clone as TJSONValue);
    end;
    Result := True;
  finally
    LOptVal.Free;
  end;
end;

function CollectUnknownPairsJson(ASource: TJSONObject;
  const AKnownKeys: array of string): string;
begin
  Result := CollectUnknownPairsJson(ASource, AKnownKeys, nil, []);
end;

function CollectUnknownPairsJson(ASource: TJSONObject;
  const AKnownKeys: array of string; ASecondarySource: TJSONObject;
  const ASecondaryKnown: array of string): string;
var
  LExt: TJSONObject;
  LPair: TJSONPair;
  LKey: string;
begin
  Result := '';
  LExt := TJSONObject.Create;
  try
    if ASource <> nil then
      for LPair in ASource do
        if not KeyInList(LPair.JsonString.Value, AKnownKeys) then
          LExt.AddPair(LPair.JsonString.Value, LPair.JsonValue.Clone as TJSONValue);
    if ASecondarySource <> nil then
      for LPair in ASecondarySource do
      begin
        LKey := LPair.JsonString.Value;
        if (not KeyInList(LKey, ASecondaryKnown)) and (LExt.GetValue(LKey) = nil) then
          LExt.AddPair(LKey, LPair.JsonValue.Clone as TJSONValue);
      end;
    if LExt.Count > 0 then Result := LExt.ToJSON;
  finally
    LExt.Free;
  end;
end;

procedure AddNetHeader(var AHeaders: TNetHeaders; const AName, AValue: string);
begin
  if Trim(AValue) = '' then Exit;
  SetLength(AHeaders, Length(AHeaders) + 1);
  AHeaders[High(AHeaders)] := TNameValuePair.Create(AName, AValue);
end;

procedure InitHttpEnvelope(const AUrl: string; const AReq: TLlmCanonicalRequest;
  out AHttpReq: TLlmEncodedHttpRequest);
begin
  AHttpReq := Default(TLlmEncodedHttpRequest);
  AHttpReq.Method := dbhmPost;
  AHttpReq.Url := AUrl;
  AHttpReq.ContentType := 'application/json';
  AHttpReq.ExpectedOrigin := CanonicalizeHttpOrigin(AUrl);
  AHttpReq.Stream := AReq.Stream;
  AHttpReq.TimeoutMs := AReq.TimeoutMs;
  AHttpReq.CancelToken := AReq.CancelToken;
  AddNetHeader(AHttpReq.Headers, 'Content-Type', 'application/json');
  if AReq.Stream then AddNetHeader(AHttpReq.Headers, 'Accept', 'text/event-stream');
end;

function MakeErrorResponse(AStatusCode: Integer; AKind: TLlmErrorKind;
  const ACode, AMsg, AModelUsed, AEndpointUsed, ARouteUsed: string): TLlmCanonicalResponse;
begin
  Result := Default(TLlmCanonicalResponse);
  Result.HttpStatus := AStatusCode;
  Result.ErrorKind := AKind;
  Result.ErrorCode := ACode;
  Result.ErrorMessage := AMsg;
  Result.ModelUsed := AModelUsed;
  Result.EndpointUsed := AEndpointUsed;
  Result.RouteUsed := ARouteUsed;
end;

function ParseJsonObjectStrict(const ABody: string; out AObj: TJSONObject): Boolean;
var
  LVal: TJSONValue;
begin
  AObj := nil;
  if Trim(ABody) = '' then Exit(False);
  LVal := TJSONObject.ParseJSONValue(ABody, False, True);
  if not (LVal is TJSONObject) then begin LVal.Free; Exit(False); end;
  AObj := TJSONObject(LVal);
  Result := True;
end;

function TryBeginParseJsonResponse(AStatusCode: Integer; const ABody,
  AProtoName, AModelUsed, AEndpointUsed, ARouteUsed: string;
  out ARoot: TJSONObject; out AErrResp: TLlmCanonicalResponse): Boolean;
var
  LErrorObj: TJSONObject;
begin
  ARoot := nil;
  if (AStatusCode < 200) or (AStatusCode >= 300) then
  begin
    AErrResp := MakeErrorResponse(AStatusCode,
      MapHttpStatusToLlmErrorKind(AStatusCode, ABody),
      'http_' + IntToStr(AStatusCode),
      Format('HTTP %d: %s', [AStatusCode, Copy(ABody, 1, 200)]),
      AModelUsed, AEndpointUsed, ARouteUsed);
    Exit(False);
  end;
  if not ParseJsonObjectStrict(ABody, ARoot) then
  begin
    AErrResp := MakeErrorResponse(AStatusCode, lekProtocolDecode, 'invalid_json',
      AProtoName + ' response is not valid JSON object',
      AModelUsed, AEndpointUsed, ARouteUsed);
    Exit(False);
  end;
  LErrorObj := ARoot.GetValue('error') as TJSONObject;
  if LErrorObj <> nil then
  begin
    AErrResp := MakeErrorResponse(AStatusCode, lekTransport,
      LErrorObj.GetValue('code', LErrorObj.GetValue('type', 'api_error')),
      LErrorObj.GetValue('message', 'Unknown API error'),
      AModelUsed, AEndpointUsed, ARouteUsed);
    FreeAndNil(ARoot);
    Exit(False);
  end;
  Result := True;
end;

function ExtractJsonStringOrSerialized(AVal: TJSONValue): string;
begin
  if AVal = nil then Exit('');
  if AVal is TJSONString then Result := TJSONString(AVal).Value
  else Result := AVal.ToJSON;
end;

procedure AppendNonEmptyText(var ATarget: string; const APiece: string);
begin
  if APiece = '' then Exit;
  if ATarget <> '' then ATarget := ATarget + sLineBreak + APiece
  else ATarget := APiece;
end;

procedure AddToolSuggestion(var ALst: TArray<TLlmToolCallSuggestion>;
  const AId, AName, AArgs: string);
var
  Item: TLlmToolCallSuggestion;
begin
  Item.CallId := AId;
  Item.ToolName := AName;
  Item.ArgumentsJson := AArgs;
  SetLength(ALst, Length(ALst) + 1);
  ALst[High(ALst)] := Item;
end;

type
  TOpenAIChatCodec = class(TInterfacedObject, ILlmProtocolCodec)
  public
    function GetProtocol: TLlmWireProtocol;
    function GetImplementedCapabilities: TLlmCapabilities;
    function BuildRequest(const AEndpoint: TLlmEndpointSpec;
      const ARemoteModelId: string; const AReq: TLlmCanonicalRequest;
      const AApiKey: string; out AHttpReq: TLlmEncodedHttpRequest;
      out AErr: TLlmCanonicalResponse): Boolean;
    function ParseResponse(const AStatusCode: Integer;
      const ABody, AModelUsed, AEndpointUsed, ARouteUsed: string): TLlmCanonicalResponse;
    function TryParseStreamChunk(const AData: string; out ATextDelta,
      AReasoningDelta: string; out AToolSuggestion: TLlmToolCallSuggestion;
      out AHasToolSuggestion: Boolean): Boolean;
  end;

function TOpenAIChatCodec.GetProtocol: TLlmWireProtocol;
begin
  Result := lwpOpenAIChat;
end;

function TOpenAIChatCodec.GetImplementedCapabilities: TLlmCapabilities;
begin
  Result := [lcChat, lcStreaming, lcVision, lcTools, lcJsonSchema, lcReasoning];
end;

function TOpenAIChatCodec.BuildRequest(const AEndpoint: TLlmEndpointSpec;
  const ARemoteModelId: string; const AReq: TLlmCanonicalRequest;
  const AApiKey: string; out AHttpReq: TLlmEncodedHttpRequest;
  out AErr: TLlmCanonicalResponse): Boolean;
var
  LRoot, LMsgObj, LTextPart, LImgPart, LImgUrl: TJSONObject;
  LArr, LContentArr: TJSONArray;
  LMsg: TChatMessage;
  LMergeErr: string;
begin
  AErr := Default(TLlmCanonicalResponse);
  InitHttpEnvelope(TrimTrailingSlash(AEndpoint.BaseUrl) + '/chat/completions', AReq, AHttpReq);
  if Trim(AApiKey) <> '' then
    AddNetHeader(AHttpReq.Headers, 'Authorization', 'Bearer ' + Trim(AApiKey));

  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('model', ARemoteModelId);
    if AReq.MaxTokens > 0 then LRoot.AddPair('max_tokens', TJSONNumber.Create(AReq.MaxTokens));
    if AReq.Temperature >= 0 then LRoot.AddPair('temperature', TJSONNumber.Create(AReq.Temperature));
    if AReq.Stream then LRoot.AddPair('stream', TJSONBool.Create(True));

    LArr := TJSONArray.Create;
    if Trim(AReq.SystemPrompt) <> '' then
    begin
      LMsgObj := TJSONObject.Create;
      LMsgObj.AddPair('role', 'system');
      LMsgObj.AddPair('content', AReq.SystemPrompt);
      LArr.AddElement(LMsgObj);
    end;
    for LMsg in AReq.Messages do
    begin
      LMsgObj := TJSONObject.Create;
      LMsgObj.AddPair('role', LMsg.Role);
      LMsgObj.AddPair('content', LMsg.Content);
      LArr.AddElement(LMsgObj);
    end;
    if AReq.Image.Base64Data <> '' then
    begin
      LMsgObj := TJSONObject.Create;
      LMsgObj.AddPair('role', 'user');
      LContentArr := TJSONArray.Create;
      LTextPart := TJSONObject.Create;
      LTextPart.AddPair('type', 'text');
      LTextPart.AddPair('text', 'Analyze this image.');
      LContentArr.AddElement(LTextPart);
      LImgPart := TJSONObject.Create;
      LImgPart.AddPair('type', 'image_url');
      LImgUrl := TJSONObject.Create;
      LImgUrl.AddPair('url', Format('data:%s;base64,%s',
        [IfThen(AReq.Image.MimeType <> '', AReq.Image.MimeType, 'image/png'), AReq.Image.Base64Data]));
      LImgPart.AddPair('image_url', LImgUrl);
      LContentArr.AddElement(LImgPart);
      LMsgObj.AddPair('content', LContentArr);
      LArr.AddElement(LMsgObj);
    end;
    LRoot.AddPair('messages', LArr);

    if not MergeProviderOptionsJson(LRoot, AReq.ProviderOptionsJson,
      ['model', 'messages', 'stream'], LMergeErr) then
    begin
      AErr := MakeErrorResponse(0, lekProtocolDecode, 'invalid_provider_options',
        LMergeErr, ARemoteModelId, AEndpoint.EndpointId, '');
      Exit(False);
    end;
    AHttpReq.Body := LRoot.ToJSON;
    Result := True;
  finally
    LRoot.Free;
  end;
end;

function TOpenAIChatCodec.ParseResponse(const AStatusCode: Integer;
  const ABody, AModelUsed, AEndpointUsed, ARouteUsed: string): TLlmCanonicalResponse;
var
  LRoot, LChoice, LMsg, LUsage, LToolObj, LFuncObj: TJSONObject;
  LChoices, LToolCalls: TJSONArray;
  LContentVal: TJSONValue;
  I: Integer;
begin
  if not TryBeginParseJsonResponse(AStatusCode, ABody, 'OpenAI', AModelUsed,
       AEndpointUsed, ARouteUsed, LRoot, Result) then Exit;
  try
    Result := Default(TLlmCanonicalResponse);
    Result.HttpStatus := AStatusCode;
    Result.ModelUsed := LRoot.GetValue('model', AModelUsed);
    if Result.ModelUsed = '' then Result.ModelUsed := AModelUsed;
    Result.EndpointUsed := AEndpointUsed;
    Result.RouteUsed := ARouteUsed;

    LChoices := LRoot.GetValue('choices') as TJSONArray;
    if (LChoices = nil) or (LChoices.Count = 0) or not (LChoices.Items[0] is TJSONObject) then
      Exit(MakeErrorResponse(AStatusCode, lekProtocolDecode, 'missing_choices',
        'OpenAI response missing choices[0]', AModelUsed, AEndpointUsed, ARouteUsed));

    LChoice := TJSONObject(LChoices.Items[0]);
    Result.FinishReason := LChoice.GetValue('finish_reason', '');
    LMsg := LChoice.GetValue('message') as TJSONObject;
    if LMsg = nil then
      Exit(MakeErrorResponse(AStatusCode, lekProtocolDecode, 'missing_message',
        'OpenAI response missing choices[0].message', AModelUsed, AEndpointUsed, ARouteUsed));

    LContentVal := LMsg.GetValue('content');
    if (LContentVal <> nil) and not (LContentVal is TJSONNull) then
      Result.Content := ExtractJsonStringOrSerialized(LContentVal);
    Result.ReasoningText := LMsg.GetValue('reasoning_content',
      LMsg.GetValue('reasoning', LMsg.GetValue('thinking', '')));

    LToolCalls := LMsg.GetValue('tool_calls') as TJSONArray;
    if LToolCalls <> nil then
      for I := 0 to LToolCalls.Count - 1 do
      begin
        LToolObj := LToolCalls.Items[I] as TJSONObject;
        if LToolObj = nil then Continue;
        LFuncObj := LToolObj.GetValue('function') as TJSONObject;
        if LFuncObj <> nil then
          AddToolSuggestion(Result.ToolSuggestions, LToolObj.GetValue('id', ''),
            LFuncObj.GetValue('name', ''),
            ExtractJsonStringOrSerialized(LFuncObj.GetValue('arguments')));
      end;

    LUsage := LRoot.GetValue('usage') as TJSONObject;
    if LUsage <> nil then
    begin
      Result.InputTokens := LUsage.GetValue('prompt_tokens', 0);
      Result.OutputTokens := LUsage.GetValue('completion_tokens', 0);
      Result.TotalTokens := LUsage.GetValue('total_tokens',
        Result.InputTokens + Result.OutputTokens);
    end;

    Result.ProviderExtensionsJson := CollectUnknownPairsJson(LRoot,
      ['id', 'object', 'created', 'model', 'choices', 'usage', 'error'],
      LMsg, ['role', 'content', 'reasoning_content', 'reasoning', 'thinking', 'tool_calls']);
    Result.Success := True;
    Result.ErrorKind := lekNone;
  finally
    LRoot.Free;
  end;
end;

function TOpenAIChatCodec.TryParseStreamChunk(const AData: string;
  out ATextDelta, AReasoningDelta: string;
  out AToolSuggestion: TLlmToolCallSuggestion;
  out AHasToolSuggestion: Boolean): Boolean;
var
  LEvent, LDelta, LToolObj, LFuncObj: TJSONObject;
  LChoices, LToolCalls: TJSONArray;
begin
  ATextDelta := '';
  AReasoningDelta := '';
  AToolSuggestion := Default(TLlmToolCallSuggestion);
  AHasToolSuggestion := False;
  Result := False;
  if not ParseJsonObjectStrict(AData, LEvent) then Exit;
  try
    LChoices := LEvent.GetValue('choices') as TJSONArray;
    if (LChoices = nil) or (LChoices.Count = 0) or not (LChoices.Items[0] is TJSONObject) then Exit;
    LDelta := TJSONObject(LChoices.Items[0]).GetValue('delta') as TJSONObject;
    if LDelta = nil then Exit;
    ATextDelta := LDelta.GetValue('content', '');
    AReasoningDelta := LDelta.GetValue('reasoning_content', LDelta.GetValue('reasoning', ''));
    LToolCalls := LDelta.GetValue('tool_calls') as TJSONArray;
    if (LToolCalls <> nil) and (LToolCalls.Count > 0) and (LToolCalls.Items[0] is TJSONObject) then
    begin
      LToolObj := TJSONObject(LToolCalls.Items[0]);
      AToolSuggestion.CallId := LToolObj.GetValue('id', '');
      LFuncObj := LToolObj.GetValue('function') as TJSONObject;
      if LFuncObj <> nil then
      begin
        AToolSuggestion.ToolName := LFuncObj.GetValue('name', '');
        AToolSuggestion.ArgumentsJson := ExtractJsonStringOrSerialized(LFuncObj.GetValue('arguments'));
      end;
      AHasToolSuggestion := (AToolSuggestion.ToolName <> '') or (AToolSuggestion.ArgumentsJson <> '');
    end;
    Result := (ATextDelta <> '') or (AReasoningDelta <> '') or AHasToolSuggestion;
  finally
    LEvent.Free;
  end;
end;

function CreateLlmCodec(AProtocol: TLlmWireProtocol): ILlmProtocolCodec;
begin
  case AProtocol of
    lwpOpenAIChat:        Result := TOpenAIChatCodec.Create;
    lwpAnthropicMessages: Result := CreateAnthropicMessagesCodec;
    lwpGeminiContent:     Result := CreateGeminiContentCodec;
  else
    Result := TOpenAIChatCodec.Create;
  end;
end;

end.

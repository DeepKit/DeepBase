unit DeepBase.LLM.Codecs.Vendors;

{ ============================================================================
  DeepBase.LLM.Codecs.Vendors - Anthropic & Gemini Wire Codecs
  ============================================================================ }

interface

uses
  DeepBase.LLM.Codecs;

function CreateAnthropicMessagesCodec: ILlmProtocolCodec;
function CreateGeminiContentCodec: ILlmProtocolCodec;

implementation

uses
  System.SysUtils,
  System.StrUtils,
  System.JSON,
  DeepBase.LLM.Types;

const
  CAnthropicApiVersion = '2023-06-01';

type
  TAnthropicMessagesCodec = class(TInterfacedObject, ILlmProtocolCodec)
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

  TGeminiContentCodec = class(TInterfacedObject, ILlmProtocolCodec)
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

{ TAnthropicMessagesCodec }

function TAnthropicMessagesCodec.GetProtocol: TLlmWireProtocol;
begin
  Result := lwpAnthropicMessages;
end;

function TAnthropicMessagesCodec.GetImplementedCapabilities: TLlmCapabilities;
begin
  Result := [lcChat, lcStreaming, lcVision, lcTools, lcReasoning];
end;

function TAnthropicMessagesCodec.BuildRequest(const AEndpoint: TLlmEndpointSpec;
  const ARemoteModelId: string; const AReq: TLlmCanonicalRequest;
  const AApiKey: string; out AHttpReq: TLlmEncodedHttpRequest;
  out AErr: TLlmCanonicalResponse): Boolean;
var
  LRoot, LMsgObj, LTextPart, LImgPart, LImgSrc: TJSONObject;
  LArr, LContentArr: TJSONArray;
  LMsg: TChatMessage;
  LSystemText, LMergeErr: string;
  LMaxTokens: Integer;
begin
  AErr := Default(TLlmCanonicalResponse);
  InitHttpEnvelope(TrimTrailingSlash(AEndpoint.BaseUrl) + '/messages', AReq, AHttpReq);
  AddNetHeader(AHttpReq.Headers, 'x-api-key', Trim(AApiKey));
  AddNetHeader(AHttpReq.Headers, 'anthropic-version', CAnthropicApiVersion);

  LSystemText := AReq.SystemPrompt;
  for LMsg in AReq.Messages do
    if SameText(LMsg.Role, 'system') then AppendNonEmptyText(LSystemText, LMsg.Content);

  LMaxTokens := AReq.MaxTokens;
  if LMaxTokens <= 0 then LMaxTokens := 4096;

  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('model', ARemoteModelId);
    LRoot.AddPair('max_tokens', TJSONNumber.Create(LMaxTokens));
    if AReq.Temperature >= 0 then LRoot.AddPair('temperature', TJSONNumber.Create(AReq.Temperature));
    if AReq.Stream then LRoot.AddPair('stream', TJSONBool.Create(True));
    if Trim(LSystemText) <> '' then LRoot.AddPair('system', LSystemText);

    LArr := TJSONArray.Create;
    for LMsg in AReq.Messages do
    begin
      if SameText(LMsg.Role, 'system') then Continue;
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
      LImgPart.AddPair('type', 'image');
      LImgSrc := TJSONObject.Create;
      LImgSrc.AddPair('type', 'base64');
      LImgSrc.AddPair('media_type', IfThen(AReq.Image.MimeType <> '', AReq.Image.MimeType, 'image/png'));
      LImgSrc.AddPair('data', AReq.Image.Base64Data);
      LImgPart.AddPair('source', LImgSrc);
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

function TAnthropicMessagesCodec.ParseResponse(const AStatusCode: Integer;
  const ABody, AModelUsed, AEndpointUsed, ARouteUsed: string): TLlmCanonicalResponse;
var
  LRoot, LBlock, LUsage: TJSONObject;
  LContentArr: TJSONArray;
  LBlockType: string;
  I: Integer;
begin
  if not TryBeginParseJsonResponse(AStatusCode, ABody, 'Anthropic', AModelUsed,
       AEndpointUsed, ARouteUsed, LRoot, Result) then Exit;
  try
    Result := Default(TLlmCanonicalResponse);
    Result.HttpStatus := AStatusCode;
    Result.ModelUsed := LRoot.GetValue('model', AModelUsed);
    if Result.ModelUsed = '' then Result.ModelUsed := AModelUsed;
    Result.EndpointUsed := AEndpointUsed;
    Result.RouteUsed := ARouteUsed;
    Result.FinishReason := LRoot.GetValue('stop_reason', '');

    LContentArr := LRoot.GetValue('content') as TJSONArray;
    if LContentArr = nil then
      Exit(MakeErrorResponse(AStatusCode, lekProtocolDecode, 'missing_content',
        'Anthropic response missing content array', AModelUsed, AEndpointUsed, ARouteUsed));

    for I := 0 to LContentArr.Count - 1 do
    begin
      LBlock := LContentArr.Items[I] as TJSONObject;
      if LBlock = nil then Continue;
      LBlockType := LowerCase(LBlock.GetValue('type', 'text'));
      if LBlockType = 'text' then
        Result.Content := Result.Content + LBlock.GetValue('text', '')
      else if LBlockType = 'thinking' then
        AppendNonEmptyText(Result.ReasoningText, LBlock.GetValue('thinking', ''))
      else if LBlockType = 'tool_use' then
        AddToolSuggestion(Result.ToolSuggestions, LBlock.GetValue('id', ''),
          LBlock.GetValue('name', ''), ExtractJsonStringOrSerialized(LBlock.GetValue('input')));
    end;

    LUsage := LRoot.GetValue('usage') as TJSONObject;
    if LUsage <> nil then
    begin
      Result.InputTokens := LUsage.GetValue('input_tokens', 0);
      Result.OutputTokens := LUsage.GetValue('output_tokens', 0);
      Result.TotalTokens := Result.InputTokens + Result.OutputTokens;
    end;

    Result.ProviderExtensionsJson := CollectUnknownPairsJson(LRoot,
      ['id', 'type', 'role', 'model', 'content', 'stop_reason', 'stop_sequence', 'usage', 'error']);
    Result.Success := True;
    Result.ErrorKind := lekNone;
  finally
    LRoot.Free;
  end;
end;

function TAnthropicMessagesCodec.TryParseStreamChunk(const AData: string;
  out ATextDelta, AReasoningDelta: string;
  out AToolSuggestion: TLlmToolCallSuggestion;
  out AHasToolSuggestion: Boolean): Boolean;
var
  LEvent, LDelta: TJSONObject;
  LDeltaType: string;
begin
  ATextDelta := '';
  AReasoningDelta := '';
  AToolSuggestion := Default(TLlmToolCallSuggestion);
  AHasToolSuggestion := False;
  Result := False;
  if not ParseJsonObjectStrict(AData, LEvent) then Exit;
  try
    if LEvent.GetValue('type', '') <> 'content_block_delta' then Exit;
    LDelta := LEvent.GetValue('delta') as TJSONObject;
    if LDelta = nil then Exit;
    LDeltaType := LDelta.GetValue('type', '');
    if LDeltaType = 'text_delta' then ATextDelta := LDelta.GetValue('text', '')
    else if LDeltaType = 'thinking_delta' then AReasoningDelta := LDelta.GetValue('thinking', '')
    else if LDeltaType = 'input_json_delta' then
    begin
      AToolSuggestion.ArgumentsJson := LDelta.GetValue('partial_json', '');
      AHasToolSuggestion := AToolSuggestion.ArgumentsJson <> '';
    end;
    Result := (ATextDelta <> '') or (AReasoningDelta <> '') or AHasToolSuggestion;
  finally
    LEvent.Free;
  end;
end;

{ TGeminiContentCodec }

function TGeminiContentCodec.GetProtocol: TLlmWireProtocol;
begin
  Result := lwpGeminiContent;
end;

function TGeminiContentCodec.GetImplementedCapabilities: TLlmCapabilities;
begin
  Result := [lcChat, lcStreaming, lcVision, lcTools, lcJsonSchema, lcReasoning];
end;

function TGeminiContentCodec.BuildRequest(const AEndpoint: TLlmEndpointSpec;
  const ARemoteModelId: string; const AReq: TLlmCanonicalRequest;
  const AApiKey: string; out AHttpReq: TLlmEncodedHttpRequest;
  out AErr: TLlmCanonicalResponse): Boolean;
var
  LRoot, LSysObj, LSysPart, LContentObj, LPartObj, LInlineObj, LGenCfg: TJSONObject;
  LSysParts, LContents, LParts: TJSONArray;
  LMsg: TChatMessage;
  LSystemText, LRole, LAction, LMergeErr: string;
begin
  AErr := Default(TLlmCanonicalResponse);
  LAction := IfThen(AReq.Stream, ':streamGenerateContent?alt=sse', ':generateContent');
  // W3-08: API key MUST travel via x-goog-api-key header, NEVER query parameter.
  InitHttpEnvelope(TrimTrailingSlash(AEndpoint.BaseUrl) + '/models/' + ARemoteModelId + LAction, AReq, AHttpReq);
  AddNetHeader(AHttpReq.Headers, 'x-goog-api-key', Trim(AApiKey));

  LSystemText := AReq.SystemPrompt;
  for LMsg in AReq.Messages do
    if SameText(LMsg.Role, 'system') then AppendNonEmptyText(LSystemText, LMsg.Content);

  LRoot := TJSONObject.Create;
  try
    if Trim(LSystemText) <> '' then
    begin
      LSysObj := TJSONObject.Create;
      LSysParts := TJSONArray.Create;
      LSysPart := TJSONObject.Create;
      LSysPart.AddPair('text', LSystemText);
      LSysParts.AddElement(LSysPart);
      LSysObj.AddPair('parts', LSysParts);
      LRoot.AddPair('systemInstruction', LSysObj);
    end;

    LContents := TJSONArray.Create;
    for LMsg in AReq.Messages do
    begin
      if SameText(LMsg.Role, 'system') then Continue;
      LRole := IfThen(SameText(LMsg.Role, 'assistant'), 'model', 'user');
      LContentObj := TJSONObject.Create;
      LContentObj.AddPair('role', LRole);
      LParts := TJSONArray.Create;
      LPartObj := TJSONObject.Create;
      LPartObj.AddPair('text', LMsg.Content);
      LParts.AddElement(LPartObj);
      LContentObj.AddPair('parts', LParts);
      LContents.AddElement(LContentObj);
    end;
    if AReq.Image.Base64Data <> '' then
    begin
      LContentObj := TJSONObject.Create;
      LContentObj.AddPair('role', 'user');
      LParts := TJSONArray.Create;
      LPartObj := TJSONObject.Create;
      LInlineObj := TJSONObject.Create;
      LInlineObj.AddPair('mimeType', IfThen(AReq.Image.MimeType <> '', AReq.Image.MimeType, 'image/png'));
      LInlineObj.AddPair('data', AReq.Image.Base64Data);
      LPartObj.AddPair('inlineData', LInlineObj);
      LParts.AddElement(LPartObj);
      LContentObj.AddPair('parts', LParts);
      LContents.AddElement(LContentObj);
    end;
    LRoot.AddPair('contents', LContents);

    if (AReq.MaxTokens > 0) or (AReq.Temperature >= 0) then
    begin
      LGenCfg := TJSONObject.Create;
      if AReq.MaxTokens > 0 then LGenCfg.AddPair('maxOutputTokens', TJSONNumber.Create(AReq.MaxTokens));
      if AReq.Temperature >= 0 then LGenCfg.AddPair('temperature', TJSONNumber.Create(AReq.Temperature));
      LRoot.AddPair('generationConfig', LGenCfg);
    end;

    if not MergeProviderOptionsJson(LRoot, AReq.ProviderOptionsJson,
      ['contents', 'systemInstruction'], LMergeErr) then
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

function TGeminiContentCodec.ParseResponse(const AStatusCode: Integer;
  const ABody, AModelUsed, AEndpointUsed, ARouteUsed: string): TLlmCanonicalResponse;
var
  LRoot, LCand, LContentObj, LPart, LFuncObj, LUsage: TJSONObject;
  LCands, LParts: TJSONArray;
  LIsThought: Boolean;
  I: Integer;
begin
  if not TryBeginParseJsonResponse(AStatusCode, ABody, 'Gemini', AModelUsed,
       AEndpointUsed, ARouteUsed, LRoot, Result) then Exit;
  try
    Result := Default(TLlmCanonicalResponse);
    Result.HttpStatus := AStatusCode;
    Result.ModelUsed := LRoot.GetValue('modelVersion', AModelUsed);
    if Result.ModelUsed = '' then Result.ModelUsed := AModelUsed;
    Result.EndpointUsed := AEndpointUsed;
    Result.RouteUsed := ARouteUsed;

    LCands := LRoot.GetValue('candidates') as TJSONArray;
    if (LCands = nil) or (LCands.Count = 0) or not (LCands.Items[0] is TJSONObject) then
      Exit(MakeErrorResponse(AStatusCode, lekProtocolDecode, 'missing_candidates',
        'Gemini response missing candidates[0]', AModelUsed, AEndpointUsed, ARouteUsed));

    LCand := TJSONObject(LCands.Items[0]);
    Result.FinishReason := LCand.GetValue('finishReason', '');
    LContentObj := LCand.GetValue('content') as TJSONObject;
    if LContentObj <> nil then
    begin
      LParts := LContentObj.GetValue('parts') as TJSONArray;
      if LParts <> nil then
        for I := 0 to LParts.Count - 1 do
        begin
          LPart := LParts.Items[I] as TJSONObject;
          if LPart = nil then Continue;
          LIsThought := False;
          LPart.TryGetValue<Boolean>('thought', LIsThought);
          if LIsThought then AppendNonEmptyText(Result.ReasoningText, LPart.GetValue('text', ''))
          else if LPart.GetValue('text') <> nil then Result.Content := Result.Content + LPart.GetValue('text', '');
          LFuncObj := LPart.GetValue('functionCall') as TJSONObject;
          if LFuncObj <> nil then
            AddToolSuggestion(Result.ToolSuggestions, '', LFuncObj.GetValue('name', ''),
              ExtractJsonStringOrSerialized(LFuncObj.GetValue('args')));
        end;
    end;

    LUsage := LRoot.GetValue('usageMetadata') as TJSONObject;
    if LUsage <> nil then
    begin
      Result.InputTokens := LUsage.GetValue('promptTokenCount', 0);
      Result.OutputTokens := LUsage.GetValue('candidatesTokenCount', 0);
      Result.TotalTokens := LUsage.GetValue('totalTokenCount',
        Result.InputTokens + Result.OutputTokens);
    end;

    Result.ProviderExtensionsJson := CollectUnknownPairsJson(LRoot,
      ['candidates', 'usageMetadata', 'modelVersion', 'error'],
      LCand, ['content', 'finishReason', 'index']);
    Result.Success := True;
    Result.ErrorKind := lekNone;
  finally
    LRoot.Free;
  end;
end;

function TGeminiContentCodec.TryParseStreamChunk(const AData: string;
  out ATextDelta, AReasoningDelta: string;
  out AToolSuggestion: TLlmToolCallSuggestion;
  out AHasToolSuggestion: Boolean): Boolean;
var
  LEvent, LCand, LContentObj, LPart, LFuncObj: TJSONObject;
  LCands, LParts: TJSONArray;
  LIsThought: Boolean;
  I: Integer;
begin
  ATextDelta := '';
  AReasoningDelta := '';
  AToolSuggestion := Default(TLlmToolCallSuggestion);
  AHasToolSuggestion := False;
  Result := False;
  if not ParseJsonObjectStrict(AData, LEvent) then Exit;
  try
    LCands := LEvent.GetValue('candidates') as TJSONArray;
    if (LCands = nil) or (LCands.Count = 0) or not (LCands.Items[0] is TJSONObject) then Exit;
    LCand := TJSONObject(LCands.Items[0]);
    LContentObj := LCand.GetValue('content') as TJSONObject;
    if LContentObj = nil then Exit;
    LParts := LContentObj.GetValue('parts') as TJSONArray;
    if LParts = nil then Exit;
    for I := 0 to LParts.Count - 1 do
    begin
      LPart := LParts.Items[I] as TJSONObject;
      if LPart = nil then Continue;
      LIsThought := False;
      LPart.TryGetValue<Boolean>('thought', LIsThought);
      if LIsThought then AReasoningDelta := AReasoningDelta + LPart.GetValue('text', '')
      else if LPart.GetValue('text') <> nil then ATextDelta := ATextDelta + LPart.GetValue('text', '');
      LFuncObj := LPart.GetValue('functionCall') as TJSONObject;
      if LFuncObj <> nil then
      begin
        AToolSuggestion.ToolName := LFuncObj.GetValue('name', '');
        AToolSuggestion.ArgumentsJson := ExtractJsonStringOrSerialized(LFuncObj.GetValue('args'));
        AHasToolSuggestion := AToolSuggestion.ToolName <> '';
      end;
    end;
    Result := (ATextDelta <> '') or (AReasoningDelta <> '') or AHasToolSuggestion;
  finally
    LEvent.Free;
  end;
end;

function CreateAnthropicMessagesCodec: ILlmProtocolCodec;
begin
  Result := TAnthropicMessagesCodec.Create;
end;

function CreateGeminiContentCodec: ILlmProtocolCodec;
begin
  Result := TGeminiContentCodec.Create;
end;

end.

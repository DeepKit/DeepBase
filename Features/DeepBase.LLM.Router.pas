unit DeepBase.LLM.Router;

{ ============================================================================
  DeepBase.LLM.Router - Policy-Enforcing Multi-Route LLM Executor
  ----------------------------------------------------------------------------
  Coordinates:
    - Declarative catalog route selection & local-to-cloud trust-zone redline (W3-18)
    - Effective capability verification Actual = Declared * CodecImplemented (W3-14)
    - Endpoint-host credential resolution & cross-origin redirect guard (W3-05, W3-17)
    - Frozen 3 wire codecs + HTTP/SSE transport & cancellation/timeout mapping (W3-11)
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.Net.URLClient,
  DeepBase.Net.Transport,
  DeepBase.LLM.Types,
  DeepBase.LLM.Codecs,
  DeepBase.LLM.Catalog;

type
  TLlmRouterExecutor = class
  private
    FCatalog: TLlmCatalogStore;
    FCreds: TLlmEndpointCredentialStore;
    FTransport: IDeepBaseHttpTransport;
    FOwnsCatalog: Boolean;
    FOwnsCreds: Boolean;

    function ExecuteSingleHop(const AHttpReq: TLlmEncodedHttpRequest;
      const ACodec: ILlmProtocolCodec; const AModelUsed, AEndpointId,
      ARouteId: string; const AOnChunk: TProc<string>;
      const AOnReasoning: TProc<string>): TLlmCanonicalResponse;
  public
    constructor Create(ACatalog: TLlmCatalogStore = nil;
      ACreds: TLlmEndpointCredentialStore = nil;
      const ATransport: IDeepBaseHttpTransport = nil);
    destructor Destroy; override;

    procedure SetTransport(const ATransport: IDeepBaseHttpTransport);
    function Execute(const AReq: TLlmCanonicalRequest;
      const AOnChunk: TProc<string> = nil;
      const AOnReasoningChunk: TProc<string> = nil): TLlmCanonicalResponse;

    property Catalog: TLlmCatalogStore read FCatalog;
    property Credentials: TLlmEndpointCredentialStore read FCreds;
    property Transport: IDeepBaseHttpTransport read FTransport write SetTransport;
  end;

implementation

function ExtractHeaderValue(const AHeaders: TNetHeaders;
  const AName: string): string;
var
  H: TNameValuePair;
begin
  for H in AHeaders do
    if SameText(H.Name, AName) then
      Exit(H.Value);
  Result := '';
end;

function MakeRouterMismatchResponse(AStatusCode: Integer;
  const ACode, AMsg: string): TLlmCanonicalResponse;
begin
  Result := Default(TLlmCanonicalResponse);
  Result.HttpStatus := AStatusCode;
  Result.ErrorKind := lekEndpointMismatch;
  Result.ErrorCode := ACode;
  Result.ErrorMessage := AMsg;
end;

{ TLlmRouterExecutor }

constructor TLlmRouterExecutor.Create(ACatalog: TLlmCatalogStore;
  ACreds: TLlmEndpointCredentialStore;
  const ATransport: IDeepBaseHttpTransport);
begin
  inherited Create;
  if ACatalog <> nil then
  begin
    FCatalog := ACatalog;
    FOwnsCatalog := False;
  end
  else
  begin
    FCatalog := TLlmCatalogStore.Create;
    FOwnsCatalog := True;
  end;

  if ACreds <> nil then
  begin
    FCreds := ACreds;
    FOwnsCreds := False;
  end
  else
  begin
    FCreds := TLlmEndpointCredentialStore.Create;
    FOwnsCreds := True;
  end;

  SetTransport(ATransport);
end;

destructor TLlmRouterExecutor.Destroy;
begin
  FTransport := nil;
  if FOwnsCatalog then
    FreeAndNil(FCatalog);
  if FOwnsCreds then
    FreeAndNil(FCreds);
  inherited;
end;

procedure TLlmRouterExecutor.SetTransport(const ATransport: IDeepBaseHttpTransport);
begin
  if ATransport = nil then
    FTransport := TDeepBaseSystemNetTransport.Create
  else
    FTransport := ATransport;
end;

function TLlmRouterExecutor.ExecuteSingleHop(
  const AHttpReq: TLlmEncodedHttpRequest; const ACodec: ILlmProtocolCodec;
  const AModelUsed, AEndpointId, ARouteId: string;
  const AOnChunk: TProc<string>;
  const AOnReasoning: TProc<string>): TLlmCanonicalResponse;
var
  LReq: TDeepBaseHttpTransportRequest;
  LResp: TDeepBaseHttpTransportResponse;
  LStreamTransport: IDeepBaseStreamingTransport;
  LLoc, LRedirOrigin, LNextUrl, LAccText, LAccReason: string;
  LHops: Integer;
  LTools: TList<TLlmToolCallSuggestion>;
begin
  LNextUrl := AHttpReq.Url;
  LHops := 0;
  repeat
    LReq := TDeepBaseHttpTransportRequest.Create(AHttpReq.Method, LNextUrl);
    LReq.Body := AHttpReq.Body;
    LReq.ContentType := AHttpReq.ContentType;
    LReq.Headers := AHttpReq.Headers;
    LReq.TimeoutMs := AHttpReq.TimeoutMs;
    LReq.CancelToken := AHttpReq.CancelToken;
    LReq.ValidateTlsCertificates := True;
    // W3-17: Never let transport silently forward credentials across origins on redirect.
    LReq.FollowRedirects := False;
    LReq.MaxRedirects := 0;

    if Assigned(LReq.CancelToken) and LReq.CancelToken.IsCancelled then
    begin
      Result := Default(TLlmCanonicalResponse);
      Result.ErrorKind := lekCancelled;
      Result.ErrorCode := 'cancelled';
      Result.ErrorMessage := 'Request cancelled prior to dispatch';
      Exit;
    end;

    try
      if AHttpReq.Stream and
         Supports(FTransport, IDeepBaseStreamingTransport, LStreamTransport) then
      begin
        LAccText := '';
        LAccReason := '';
        LTools := TList<TLlmToolCallSuggestion>.Create;
        try
          LResp := LStreamTransport.SendStreaming(LReq,
            procedure(const AChunk: string; var ACancel: Boolean)
            var
              LDelta, LReasonDelta: string;
              LSugg: TLlmToolCallSuggestion;
              LHasTool: Boolean;
            begin
              if ACodec.TryParseStreamChunk(AChunk, LDelta, LReasonDelta, LSugg, LHasTool) then
              begin
                if LDelta <> '' then
                begin
                  LAccText := LAccText + LDelta;
                  if Assigned(AOnChunk) then AOnChunk(LDelta);
                end;
                if LReasonDelta <> '' then
                begin
                  LAccReason := LAccReason + LReasonDelta;
                  if Assigned(AOnReasoning) then AOnReasoning(LReasonDelta);
                end;
                if LHasTool then LTools.Add(LSugg);
              end;
            end, AHttpReq.CancelToken);

          if IsHttpRedirectStatus(LResp.StatusCode) then
          begin
            LLoc := ExtractHeaderValue(LResp.Headers, 'Location');
            LRedirOrigin := ResolveRedirectTargetOrigin(LNextUrl, LLoc);
            if (LRedirOrigin = '') or not SameText(LRedirOrigin, AHttpReq.ExpectedOrigin) then
              Exit(MakeRouterMismatchResponse(LResp.StatusCode, 'redirect_host_mismatch',
                Format('Refused credentialed redirect to unverified host (expected=%s, location=%s)',
                  [AHttpReq.ExpectedOrigin, LLoc])));
            Inc(LHops);
            if LHops > 5 then
              Exit(MakeRouterMismatchResponse(LResp.StatusCode, 'too_many_redirects',
                'Exceeded max same-origin redirects'));
            LNextUrl := LLoc;
            Continue;
          end;

          if (LResp.StatusCode >= 200) and (LResp.StatusCode < 300) then
          begin
            Result := Default(TLlmCanonicalResponse);
            Result.Success := True;
            Result.HttpStatus := LResp.StatusCode;
            Result.Content := LAccText;
            Result.ReasoningText := LAccReason;
            Result.ModelUsed := AModelUsed;
            Result.EndpointUsed := AEndpointId;
            Result.RouteUsed := ARouteId;
            Result.ToolSuggestions := LTools.ToArray;
            Exit;
          end;
          Exit(ACodec.ParseResponse(LResp.StatusCode, LResp.Body,
            AModelUsed, AEndpointId, ARouteId));
        finally
          LTools.Free;
        end;
      end;

      LResp := FTransport.Send(LReq);
      if IsHttpRedirectStatus(LResp.StatusCode) then
      begin
        LLoc := ExtractHeaderValue(LResp.Headers, 'Location');
        LRedirOrigin := ResolveRedirectTargetOrigin(LNextUrl, LLoc);
        if (LRedirOrigin = '') or not SameText(LRedirOrigin, AHttpReq.ExpectedOrigin) then
          Exit(MakeRouterMismatchResponse(LResp.StatusCode, 'redirect_host_mismatch',
            Format('Refused credentialed redirect to unverified host (expected=%s, location=%s)',
              [AHttpReq.ExpectedOrigin, LLoc])));
        Inc(LHops);
        if LHops > 5 then
          Exit(MakeRouterMismatchResponse(LResp.StatusCode, 'too_many_redirects',
            'Exceeded max same-origin redirects'));
        LNextUrl := LLoc;
        Continue;
      end;

      Exit(ACodec.ParseResponse(LResp.StatusCode, LResp.Body,
        AModelUsed, AEndpointId, ARouteId));
    except
      on E: EDeepBaseNetTransportCancelledError do
      begin
        Result := Default(TLlmCanonicalResponse);
        Result.ErrorKind := lekCancelled;
        Result.ErrorCode := 'cancelled';
        Result.ErrorMessage := E.Message;
        Exit;
      end;
      on E: EDeepBaseNetTransportTimeoutError do
      begin
        Result := Default(TLlmCanonicalResponse);
        Result.ErrorKind := lekTimeout;
        Result.ErrorCode := 'timeout';
        Result.ErrorMessage := E.Message;
        Exit;
      end;
      on E: Exception do
      begin
        Result := Default(TLlmCanonicalResponse);
        Result.ErrorKind := lekTransport;
        Result.ErrorCode := 'transport_error';
        Result.ErrorMessage := E.Message;
        Exit;
      end;
    end;
  until False;
end;

function TLlmRouterExecutor.Execute(const AReq: TLlmCanonicalRequest;
  const AOnChunk: TProc<string>;
  const AOnReasoningChunk: TProc<string>): TLlmCanonicalResponse;
var
  LModel: TLlmModelSpec;
  LEp: TLlmEndpointSpec;
  LCodec: ILlmProtocolCodec;
  LMissingCaps: TLlmCapabilities;
  LHttpReq: TLlmEncodedHttpRequest;
  LSecret, LBindErr: string;
  LHasPrimaryZone, LPrimaryIsLocal, LBlockedCrossZone: Boolean;
  LRoute, LFirstRoute: TLlmRouteSpec;
  I: Integer;
begin
  Result := Default(TLlmCanonicalResponse);

  if not FCatalog.TryGetModel(AReq.ModelId, LModel) then
  begin
    if Trim(AReq.EndpointIdOverride) = '' then
    begin
      Result.ErrorKind := lekCatalogInvalid;
      Result.ErrorCode := 'model_not_found';
      Result.ErrorMessage := 'Model not declared in catalog: ' + AReq.ModelId;
      Exit;
    end;
    LModel := Default(TLlmModelSpec);
    LModel.ModelId := AReq.ModelId;
    LModel.Capabilities := [lcChat, lcStreaming, lcVision, lcTools, lcJsonSchema, lcReasoning];
    LFirstRoute.RouteId := AReq.EndpointIdOverride + ':' + AReq.ModelId;
    LFirstRoute.EndpointId := AReq.EndpointIdOverride;
    LFirstRoute.RemoteModelId := AReq.ModelId;
    LFirstRoute.Priority := 100;
    LModel.Routes := [LFirstRoute];
  end;

  LHasPrimaryZone := False;
  LPrimaryIsLocal := False;
  LBlockedCrossZone := False;

  for I := 0 to High(LModel.Routes) do
  begin
    LRoute := LModel.Routes[I];
    if (Trim(AReq.EndpointIdOverride) <> '') and
       not SameText(LRoute.EndpointId, AReq.EndpointIdOverride) then
      Continue;

    if not FCatalog.TryGetEndpoint(LRoute.EndpointId, LEp) then
    begin
      Result.ErrorKind := lekCatalogInvalid;
      Result.ErrorCode := 'endpoint_not_found';
      Result.ErrorMessage := 'Endpoint not declared in catalog: ' + LRoute.EndpointId;
      Continue;
    end;

    if not LHasPrimaryZone then
    begin
      LHasPrimaryZone := True;
      LPrimaryIsLocal := (LEp.TrustZone = ltzLocal);
    end
    else if LPrimaryIsLocal and (LEp.TrustZone <> ltzLocal) and
            (not AReq.AllowCrossZoneFallback) then
    begin
      LBlockedCrossZone := True;
      Continue;
    end;

    LCodec := CreateLlmCodec(LEp.WireProtocol);
    if not CheckEffectiveCapabilities(AReq.RequiredCapabilities,
         LModel.Capabilities, LCodec.ImplementedCapabilities, LMissingCaps) then
    begin
      Result := Default(TLlmCanonicalResponse);
      Result.ModelUsed := LModel.ModelId;
      Result.EndpointUsed := LEp.EndpointId;
      Result.ErrorKind := lekUnsupportedCapability;
      Result.ErrorCode := 'unsupported_capability';
      Result.ErrorMessage := 'Model/codec lacks required capabilities for ' + LModel.ModelId;
      Exit;
    end;

    LSecret := Trim(AReq.ExplicitApiKey);
    if FCreds.HasBoundCredential(LEp.EndpointId) then
    begin
      if not FCreds.TryResolveCredential(LEp.EndpointId, LEp.BaseUrl, LSecret, LBindErr) then
      begin
        Result := MakeRouterMismatchResponse(0, 'endpoint_origin_mismatch', LBindErr);
        Result.ModelUsed := LModel.ModelId;
        Result.EndpointUsed := LEp.EndpointId;
        Exit;
      end;
    end;

    if LEp.RequiresApiKey and (LSecret = '') then
    begin
      Result := Default(TLlmCanonicalResponse);
      Result.ModelUsed := LModel.ModelId;
      Result.EndpointUsed := LEp.EndpointId;
      Result.ErrorKind := lekAuth;
      Result.ErrorCode := 'missing_api_key';
      Result.ErrorMessage := 'API key required for endpoint ' + LEp.EndpointId;
      Continue;
    end;

    if not LCodec.BuildRequest(LEp, LRoute.RemoteModelId, AReq, LSecret, LHttpReq, Result) then
      Exit;

    Result := ExecuteSingleHop(LHttpReq, LCodec, LRoute.RemoteModelId,
      LEp.EndpointId, LRoute.RouteId, AOnChunk, AOnReasoningChunk);
    if Result.Success then Exit;
    if Result.ErrorKind in [lekCancelled, lekEndpointMismatch] then Exit;
  end;

  if LBlockedCrossZone and (not Result.Success) then
  begin
    Result.ErrorKind := lekPolicyBlocked;
    Result.ErrorCode := 'cross_zone_fallback_blocked';
    Result.ErrorMessage := 'Local route failed and cross-zone cloud fallback is disabled';
  end;
end;

end.

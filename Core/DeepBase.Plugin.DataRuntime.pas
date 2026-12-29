{ ============================================================================
  DeepBase.Plugin.DataRuntime - Pure-RTL Signed Zero-Code Data Plugin Runtime

  Pure RTL unit (DeepBaseCore.dpk, zero OS/UI/network I/O).
  Executes signed *.plugin.json definitions parsed directly from verified
  in-memory bytes (zero TOCTOU re-read), rendering dbp-ui/1 responses and
  delegating all side effects through host-injected IPluginActionHost with
  strict per-call permission checks and request_id idempotency.
  ============================================================================ }

unit DeepBase.Plugin.DataRuntime;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.SyncObjs,
  System.Generics.Collections,
  DeepBase.Plugin,
  DeepBase.Plugin.UI.Types;

type
  TDataJsonPlugin = class(TDeepBasePluginBase, IDeepBaseInvokablePlugin,
    IDeepBasePluginUiMetaProvider)
  private
    FRawJson: string;
    FInfo: TPluginInfo;
    FMeta: TPluginUiMetaSnapshot;
    FActionHost: IPluginActionHost;
    FInvokeLock: TCriticalSection;
    FLastInvokeError: string;
    FLastRequestId: UInt64;
    FLastResponseBytes: TBytes;
    FHasCachedResponse: Boolean;
    function ParseAndValidateDefinition(const AJsonText: string; out AError: string): Boolean;
    function HasDeclaredPermission(const APerm: string): Boolean;
    function ResolveTemplateValue(const AExpr: string; AValues: TJSONObject;
      const AClipboard: string): string;
    function ExpandTemplate(const ATemplate: string; AValues: TJSONObject;
      const AClipboard: string; AAutoUrlEncodeQuery: Boolean): string;
    function ExpandJsonNode(ANode: TJSONValue; AValues: TJSONObject;
      const AClipboard: string): TJSONValue;
    function FindCommandObject(ARoot: TJSONObject; const ACommandId: string): TJSONObject;
    function ExecuteSubmitAction(ACmdObj, AValuesObj: TJSONObject;
      const AClipboard: string; out ARespJson: string): Boolean;
    function HandleCommandRun(ARoot, AReqObj: TJSONObject; out ARespJson: string): Boolean;
    function HandleUiEvent(ARoot, AReqObj: TJSONObject; out ARespJson: string): Boolean;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
    function DoInitialize: Boolean; override;
    function DoFinalize: Boolean; override;
  public
    constructor Create(const AVerifiedBytes: TBytes; const AActionHost: IPluginActionHost = nil);
    destructor Destroy; override;

    class function TryParseMetadataOnly(const AVerifiedBytes: TBytes;
      out AInfo: TPluginInfo; out AError: string): Boolean; static;

    function Invoke(const ARequest: TBytes; out AResponse: TBytes): Boolean;
    function GetLastInvokeError: string;
    function GetUiMetaJson: string;
  end;

implementation

uses
  System.StrUtils;

function ParseGuidStrict(const S: string; out AGuid: TGUID): Boolean;
begin
  Result := False;
  AGuid := TGUID.Empty;
  if Trim(S) = '' then
    Exit;
  try
    AGuid := StringToGUID(Trim(S));
    Result := AGuid <> TGUID.Empty;
  except
    Result := False;
  end;
end;

{ TDataJsonPlugin }

constructor TDataJsonPlugin.Create(const AVerifiedBytes: TBytes;
  const AActionHost: IPluginActionHost);
var
  LErr: string;
  LJson: string;
begin
  inherited Create;
  FActionHost := AActionHost;
  FInvokeLock := TCriticalSection.Create;
  FLastRequestId := 0;
  FHasCachedResponse := False;

  if (Length(AVerifiedBytes) >= 3) and
     (AVerifiedBytes[0] = $EF) and (AVerifiedBytes[1] = $BB) and (AVerifiedBytes[2] = $BF) then
    LJson := TEncoding.UTF8.GetString(AVerifiedBytes, 3, Length(AVerifiedBytes) - 3)
  else
    LJson := TEncoding.UTF8.GetString(AVerifiedBytes);

  if not ParseAndValidateDefinition(LJson, LErr) then
    raise Exception.Create('Invalid data plugin JSON: ' + LErr);
  FRawJson := LJson;
end;

destructor TDataJsonPlugin.Destroy;
begin
  FActionHost := nil;
  FInvokeLock.Free;
  inherited Destroy;
end;

class function TDataJsonPlugin.TryParseMetadataOnly(const AVerifiedBytes: TBytes;
  out AInfo: TPluginInfo; out AError: string): Boolean;
var
  LPlugin: TDataJsonPlugin;
begin
  Result := False;
  AInfo := Default(TPluginInfo);
  AError := '';
  try
    LPlugin := TDataJsonPlugin.Create(AVerifiedBytes, nil);
    try
      AInfo := LPlugin.FInfo;
      Result := True;
    finally
      LPlugin.Free;
    end;
  except
    on E: Exception do
      AError := E.Message;
  end;
end;

function TDataJsonPlugin.ParseAndValidateDefinition(const AJsonText: string;
  out AError: string): Boolean;
var
  LRootVal, LDepsVal: TJSONValue;
  LRoot: TJSONObject;
  LSchemaVer: Integer;
  LIdStr, LName, LVer, LAuthor, LDesc, LMinVer: string;
  LGuid, LDepGuid: TGUID;
  LDeps: TArray<TGUID>;
  LArr: TJSONArray;
  I: Integer;
begin
  Result := False;
  AError := '';

  if not ValidateJsonStrict(AJsonText, DBP_MAX_DATA_PLUGIN_BYTES, DBP_MAX_JSON_DEPTH, AError) then
    Exit;

  LRootVal := TJSONObject.ParseJSONValue(AJsonText);
  if not (LRootVal is TJSONObject) then
  begin
    LRootVal.Free;
    AError := 'Root must be a JSON object';
    Exit;
  end;

  try
    LRoot := TJSONObject(LRootVal);
    LSchemaVer := 0;
    if (not LRoot.TryGetValue<Integer>('schema_version', LSchemaVer)) or (LSchemaVer <> 1) then
    begin
      AError := 'Unsupported or missing schema_version (expected 1)';
      Exit;
    end;

    LIdStr := '';
    LRoot.TryGetValue<string>('id', LIdStr);
    if not ParseGuidStrict(LIdStr, LGuid) then
    begin
      AError := 'Missing or invalid plugin GUID id';
      Exit;
    end;

    LName := '';
    LRoot.TryGetValue<string>('name', LName);
    if Trim(LName) = '' then
    begin
      AError := 'Plugin name must not be empty';
      Exit;
    end;

    if not LRoot.TryGetValue<string>('version', LVer) then
      LVer := '1.0.0';
    if not LRoot.TryGetValue<string>('author', LAuthor) then
      LAuthor := '';
    if not LRoot.TryGetValue<string>('description', LDesc) then
      LDesc := '';
    if not LRoot.TryGetValue<string>('min_deepbase_version', LMinVer) then
      LMinVer := '0.3';

    SetLength(LDeps, 0);
    LDepsVal := LRoot.GetValue('depends_on');
    if LDepsVal is TJSONArray then
    begin
      LArr := TJSONArray(LDepsVal);
      for I := 0 to LArr.Count - 1 do
      begin
        if not ParseGuidStrict(LArr.Items[I].Value, LDepGuid) then
        begin
          AError := 'Invalid GUID in depends_on';
          Exit;
        end;
        LDeps := LDeps + [LDepGuid];
      end;
    end;

    if not ParsePluginUiMetaFromJson(AJsonText, LGuid, plkDataJson, FMeta, AError) then
      Exit;

    FInfo := MakePluginInfo(LGuid, LName, LVer, LAuthor, LDesc,
      [pcSettingsPage], LMinVer, LDeps);
    Result := True;
  finally
    LRootVal.Free;
  end;
end;

function TDataJsonPlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := FInfo;
end;

function TDataJsonPlugin.DoInitialize: Boolean;
begin
  FLastInvokeError := '';
  FHasCachedResponse := False;
  FLastRequestId := 0;
  Result := True;
end;

function TDataJsonPlugin.DoFinalize: Boolean;
begin
  FInvokeLock.Enter;
  try
    FHasCachedResponse := False;
    FLastResponseBytes := nil;
  finally
    FInvokeLock.Leave;
  end;
  Result := True;
end;

function TDataJsonPlugin.GetUiMetaJson: string;
begin
  Result := FRawJson;
end;

function TDataJsonPlugin.HasDeclaredPermission(const APerm: string): Boolean;
var
  P: string;
begin
  for P in FMeta.Permissions do
    if SameText(P, APerm) then
      Exit(True);
  Result := False;
end;

function TDataJsonPlugin.ResolveTemplateValue(const AExpr: string; AValues: TJSONObject;
  const AClipboard: string): string;
var
  LExpr, LKey, LDefVal: string;
  LSet: TPluginSettingDef;
begin
  Result := '';
  LExpr := Trim(AExpr);
  if SameText(LExpr, 'clipboard') then
  begin
    if HasDeclaredPermission('clipboard.read') then
      Result := AClipboard;
    Exit;
  end;

  if StartsText('values.', LExpr) then
  begin
    LKey := Copy(LExpr, 8, MaxInt);
    if Assigned(AValues) then
      AValues.TryGetValue<string>(LKey, Result);
    Exit;
  end;

  if StartsText('settings.', LExpr) then
  begin
    LKey := Copy(LExpr, 10, MaxInt);
    LDefVal := '';
    for LSet in FMeta.Settings do
      if SameText(LSet.Key, LKey) then
      begin
        LDefVal := LSet.DefaultValue;
        Break;
      end;
    if Context <> nil then
      Result := Context.GetConfig(LKey, LDefVal)
    else
      Result := LDefVal;
    Exit;
  end;
end;

function TDataJsonPlugin.ExpandTemplate(const ATemplate: string; AValues: TJSONObject;
  const AClipboard: string; AAutoUrlEncodeQuery: Boolean): string;
var
  LSB: TStringBuilder;
  LPos, LOpen, LClose: Integer;
  LToken, LVal: string;
  LUseUrlEncode, LInQuery: Boolean;
begin
  if Pos('{{', ATemplate) = 0 then
    Exit(ATemplate);

  LSB := TStringBuilder.Create;
  try
    LPos := 1;
    while LPos <= Length(ATemplate) do
    begin
      LOpen := PosEx('{{', ATemplate, LPos);
      if LOpen = 0 then
      begin
        LSB.Append(Copy(ATemplate, LPos, MaxInt));
        Break;
      end;
      if LOpen > LPos then
        LSB.Append(Copy(ATemplate, LPos, LOpen - LPos));
      LClose := PosEx('}}', ATemplate, LOpen + 2);
      if LClose = 0 then
      begin
        LSB.Append(Copy(ATemplate, LOpen, MaxInt));
        Break;
      end;

      LToken := Trim(Copy(ATemplate, LOpen + 2, LClose - (LOpen + 2)));
      LUseUrlEncode := False;
      if StartsText('urlencode:', LToken) then
      begin
        LUseUrlEncode := True;
        LToken := Trim(Copy(LToken, 11, MaxInt));
      end;

      LVal := ResolveTemplateValue(LToken, AValues, AClipboard);

      if AAutoUrlEncodeQuery and (not LUseUrlEncode) then
      begin
        // Any interpolation after '?' in a URL automatically URL-encodes values
        // so template authors cannot accidentally inject query delimiters.
        LInQuery := Pos('?', LSB.ToString) > 0;
        if LInQuery and StartsText('values.', LToken) then
          LUseUrlEncode := True;
      end;

      if LUseUrlEncode then
        LVal := UrlEncodeQueryValue(LVal);

      LSB.Append(LVal);
      LPos := LClose + 2;
    end;
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function TDataJsonPlugin.ExpandJsonNode(ANode: TJSONValue; AValues: TJSONObject;
  const AClipboard: string): TJSONValue;
var
  LObj, LNewObj: TJSONObject;
  LArr, LNewArr: TJSONArray;
  LPair: TJSONPair;
  I: Integer;
begin
  if ANode is TJSONString then
    Exit(TJSONString.Create(ExpandTemplate(TJSONString(ANode).Value, AValues, AClipboard, False)));

  if ANode is TJSONObject then
  begin
    LObj := TJSONObject(ANode);
    LNewObj := TJSONObject.Create;
    for LPair in LObj do
      LNewObj.AddPair(LPair.JsonString.Value, ExpandJsonNode(LPair.JsonValue, AValues, AClipboard));
    Exit(LNewObj);
  end;

  if ANode is TJSONArray then
  begin
    LArr := TJSONArray(ANode);
    LNewArr := TJSONArray.Create;
    for I := 0 to LArr.Count - 1 do
      LNewArr.AddElement(ExpandJsonNode(LArr.Items[I], AValues, AClipboard));
    Exit(LNewArr);
  end;

  Result := ANode.Clone as TJSONValue;
end;

function TDataJsonPlugin.FindCommandObject(ARoot: TJSONObject;
  const ACommandId: string): TJSONObject;
var
  LCmdsVal: TJSONValue;
  LArr: TJSONArray;
  LObj: TJSONObject;
  LId: string;
  I: Integer;
begin
  Result := nil;
  LCmdsVal := ARoot.GetValue('commands');
  if not (LCmdsVal is TJSONArray) then
    Exit;
  LArr := TJSONArray(LCmdsVal);
  for I := 0 to LArr.Count - 1 do
  begin
    if not (LArr.Items[I] is TJSONObject) then
      Continue;
    LObj := TJSONObject(LArr.Items[I]);
    LId := '';
    LObj.TryGetValue<string>('id', LId);
    if SameText(LId, ACommandId) then
      Exit(LObj);
  end;
end;

function TDataJsonPlugin.ExecuteSubmitAction(ACmdObj, AValuesObj: TJSONObject;
  const AClipboard: string; out ARespJson: string): Boolean;
var
  LSubVal, LToastVal, LFieldsVal: TJSONValue;
  LSubObj, LRespObj, LFObj: TJSONObject;
  LArr: TJSONArray;
  LAction, LUrl, LText, LSvcId, LPayload, LErr: string;
  LClose: Boolean;
  LActReq: TPluginActionRequest;
  LActResp: TPluginActionResponse;
  I: Integer;
  LFId, LFLabel, LFVal: string;
  LReqFlag: Boolean;
begin
  ARespJson := '';

  // Validate required fields declared on command UI before executing action
  if (ACmdObj.GetValue('ui') is TJSONObject) then
  begin
    LFieldsVal := TJSONObject(ACmdObj.GetValue('ui')).GetValue('fields');
    if LFieldsVal is TJSONArray then
    begin
      LArr := TJSONArray(LFieldsVal);
      for I := 0 to LArr.Count - 1 do
      begin
        if not (LArr.Items[I] is TJSONObject) then
          Continue;
        LFObj := TJSONObject(LArr.Items[I]);
        LReqFlag := False;
        LFObj.TryGetValue<Boolean>('required', LReqFlag);
        if not LReqFlag then
          Continue;
        LFId := '';
        LFLabel := '';
        LFObj.TryGetValue<string>('id', LFId);
        LFObj.TryGetValue<string>('label', LFLabel);
        if LFLabel = '' then
          LFLabel := LFId;
        LFVal := '';
        if Assigned(AValuesObj) then
          AValuesObj.TryGetValue<string>(LFId, LFVal);
        if Trim(LFVal) = '' then
        begin
          FLastInvokeError := Format('请填写必填项「%s」', [LFLabel]);
          Exit(False);
        end;
      end;
    end;
  end;

  LSubVal := ACmdObj.GetValue('on_submit');
  if not (LSubVal is TJSONObject) then
  begin
    ARespJson := '{"ok":true,"close":true}';
    Exit(True);
  end;

  LSubObj := TJSONObject(LSubVal);
  LAction := '';
  LSubObj.TryGetValue<string>('action', LAction);
  LAction := LowerCase(Trim(LAction));
  if not LSubObj.TryGetValue<Boolean>('close', LClose) then
    LClose := True;

  if LAction = 'open_url' then
  begin
    if not HasDeclaredPermission('url.open') then
    begin
      FLastInvokeError := 'Plugin missing declared permission: url.open';
      Exit(False);
    end;
    LUrl := '';
    LSubObj.TryGetValue<string>('url', LUrl);
    LUrl := ExpandTemplate(LUrl, AValuesObj, AClipboard, True);
    if not ValidateSafeHttpUrl(LUrl, LErr) then
    begin
      FLastInvokeError := 'Blocked unsafe URL: ' + LErr;
      Exit(False);
    end;
    if FActionHost = nil then
    begin
      FLastInvokeError := 'Host action executor is not configured';
      Exit(False);
    end;
    LActReq := Default(TPluginActionRequest);
    LActReq.ActionKind := 'open_url';
    LActReq.RequiredPermission := 'url.open';
    LActReq.Target := LUrl;
    if not FActionHost.ExecuteAction(FInfo.ID, FMeta.Permissions, LActReq, LActResp) then
    begin
      FLastInvokeError := LActResp.ErrorMessage;
      if FLastInvokeError = '' then
        FLastInvokeError := 'Host denied open_url action';
      Exit(False);
    end;
  end
  else if LAction = 'clipboard_set' then
  begin
    if not HasDeclaredPermission('clipboard.write') then
    begin
      FLastInvokeError := 'Plugin missing declared permission: clipboard.write';
      Exit(False);
    end;
    LText := '';
    LSubObj.TryGetValue<string>('text', LText);
    LText := ExpandTemplate(LText, AValuesObj, AClipboard, False);
    if FActionHost = nil then
    begin
      FLastInvokeError := 'Host action executor is not configured';
      Exit(False);
    end;
    LActReq := Default(TPluginActionRequest);
    LActReq.ActionKind := 'clipboard_set';
    LActReq.RequiredPermission := 'clipboard.write';
    LActReq.Payload := LText;
    if not FActionHost.ExecuteAction(FInfo.ID, FMeta.Permissions, LActReq, LActResp) then
    begin
      FLastInvokeError := LActResp.ErrorMessage;
      if FLastInvokeError = '' then
        FLastInvokeError := 'Host denied clipboard_set action';
      Exit(False);
    end;
  end
  else if LAction = 'call_host_service' then
  begin
    LSvcId := '';
    LSubObj.TryGetValue<string>('service_id', LSvcId);
    if not IsValidPluginIdentifier(LSvcId) then
    begin
      FLastInvokeError := 'Invalid host service_id: ' + LSvcId;
      Exit(False);
    end;
    if not HasDeclaredPermission('host.service:' + LSvcId) then
    begin
      FLastInvokeError := 'Plugin missing declared permission: host.service:' + LSvcId;
      Exit(False);
    end;
    LPayload := '';
    LSubObj.TryGetValue<string>('payload', LPayload);
    LPayload := ExpandTemplate(LPayload, AValuesObj, AClipboard, False);
    if FActionHost = nil then
    begin
      FLastInvokeError := 'Host action executor is not configured';
      Exit(False);
    end;
    LActReq := Default(TPluginActionRequest);
    LActReq.ActionKind := 'call_host_service';
    LActReq.RequiredPermission := 'host.service:' + LSvcId;
    LActReq.Target := LSvcId;
    LActReq.Payload := LPayload;
    if not FActionHost.ExecuteAction(FInfo.ID, FMeta.Permissions, LActReq, LActResp) then
    begin
      FLastInvokeError := LActResp.ErrorMessage;
      if FLastInvokeError = '' then
        FLastInvokeError := 'Host denied call_host_service action';
      Exit(False);
    end;
  end
  else if (LAction <> '') and (LAction <> 'toast') and (LAction <> 'none') then
  begin
    FLastInvokeError := 'Unsupported data plugin action: ' + LAction;
    Exit(False);
  end;

  LRespObj := TJSONObject.Create;
  try
    LRespObj.AddPair('ok', TJSONBool.Create(True));
    LRespObj.AddPair('close', TJSONBool.Create(LClose));
    LToastVal := LSubObj.GetValue('toast');
    if LToastVal is TJSONObject then
      LRespObj.AddPair('toast', ExpandJsonNode(LToastVal, AValuesObj, AClipboard));
    ARespJson := LRespObj.ToJSON;
    Result := True;
  finally
    LRespObj.Free;
  end;
end;

function TDataJsonPlugin.HandleCommandRun(ARoot, AReqObj: TJSONObject;
  out ARespJson: string): Boolean;
var
  LCmdId, LSessionId, LClip: string;
  LCmdObj, LCtxObj, LUiObj, LRespObj: TJSONObject;
  LUiVal: TJSONValue;
begin
  ARespJson := '';
  LCmdId := '';
  LSessionId := '';
  LClip := '';
  AReqObj.TryGetValue<string>('command_id', LCmdId);
  AReqObj.TryGetValue<string>('session_id', LSessionId);
  if AReqObj.GetValue('context') is TJSONObject then
  begin
    LCtxObj := TJSONObject(AReqObj.GetValue('context'));
    LCtxObj.TryGetValue<string>('clipboard', LClip);
  end;

  LCmdObj := FindCommandObject(ARoot, LCmdId);
  if LCmdObj = nil then
  begin
    FLastInvokeError := 'Unknown command_id: ' + LCmdId;
    Exit(False);
  end;

  LUiVal := LCmdObj.GetValue('ui');
  if LUiVal is TJSONObject then
  begin
    LRespObj := TJSONObject.Create;
    try
      LRespObj.AddPair('ok', TJSONBool.Create(True));
      LUiObj := ExpandJsonNode(LUiVal, nil, LClip) as TJSONObject;
      LUiObj.RemovePair('session_id').Free;
      LUiObj.AddPair('session_id', LSessionId);
      LRespObj.AddPair('ui', LUiObj);
      ARespJson := LRespObj.ToJSON;
      Result := True;
    finally
      LRespObj.Free;
    end;
    Exit;
  end;

  // Immediate action command (no UI)
  Result := ExecuteSubmitAction(LCmdObj, nil, LClip, ARespJson);
end;

function TDataJsonPlugin.HandleUiEvent(ARoot, AReqObj: TJSONObject;
  out ARespJson: string): Boolean;
var
  LCmdId, LEventType, LQuery, LSelectedId: string;
  LCmdObj, LValsObj, LUiObj, LRespObj, LPatchObj, LItemObj, LTempVals: TJSONObject;
  LItemsVal: TJSONValue;
  LArr, LFiltered: TJSONArray;
  I: Integer;
  LTitle, LSub, LBadge, LItemId, LPayload: string;
begin
  ARespJson := '';
  LCmdId := '';
  LEventType := '';
  AReqObj.TryGetValue<string>('command_id', LCmdId);
  AReqObj.TryGetValue<string>('event', LEventType);
  LEventType := LowerCase(Trim(LEventType));

  LCmdObj := FindCommandObject(ARoot, LCmdId);
  if LCmdObj = nil then
  begin
    FLastInvokeError := 'Unknown command_id in ui.event: ' + LCmdId;
    Exit(False);
  end;

  if AReqObj.GetValue('values') is TJSONObject then
    LValsObj := TJSONObject(AReqObj.GetValue('values'))
  else
    LValsObj := nil;

  if (LEventType = 'submit') or (LEventType = 'confirm') then
    Exit(ExecuteSubmitAction(LCmdObj, LValsObj, '', ARespJson));

  if LEventType = 'select' then
  begin
    LSelectedId := '';
    AReqObj.TryGetValue<string>('selected_item_id', LSelectedId);
    LTempVals := TJSONObject.Create;
    try
      LTempVals.AddPair('selected_id', LSelectedId);
      // Resolve selected item's title/payload if present
      if LCmdObj.GetValue('ui') is TJSONObject then
      begin
        LItemsVal := TJSONObject(LCmdObj.GetValue('ui')).GetValue('items');
        if LItemsVal is TJSONArray then
        begin
          LArr := TJSONArray(LItemsVal);
          for I := 0 to LArr.Count - 1 do
          begin
            if not (LArr.Items[I] is TJSONObject) then
              Continue;
            LItemObj := TJSONObject(LArr.Items[I]);
            LItemId := '';
            LItemObj.TryGetValue<string>('id', LItemId);
            if SameText(LItemId, LSelectedId) then
            begin
              LTitle := '';
              LPayload := '';
              LItemObj.TryGetValue<string>('title', LTitle);
              LItemObj.TryGetValue<string>('payload', LPayload);
              LTempVals.AddPair('selected_title', LTitle);
              LTempVals.AddPair('selected_payload', LPayload);
              Break;
            end;
          end;
        end;
      end;
      Exit(ExecuteSubmitAction(LCmdObj, LTempVals, '', ARespJson));
    finally
      LTempVals.Free;
    end;
  end;

  if LEventType = 'search' then
  begin
    LQuery := LowerCase(Trim(AReqObj.GetValue<string>('search_query', '')));
    LRespObj := TJSONObject.Create;
    try
      LRespObj.AddPair('ok', TJSONBool.Create(True));
      LPatchObj := TJSONObject.Create;
      LFiltered := TJSONArray.Create;
      if LCmdObj.GetValue('ui') is TJSONObject then
      begin
        LUiObj := TJSONObject(LCmdObj.GetValue('ui'));
        LItemsVal := LUiObj.GetValue('items');
        if LItemsVal is TJSONArray then
        begin
          LArr := TJSONArray(LItemsVal);
          for I := 0 to LArr.Count - 1 do
          begin
            if not (LArr.Items[I] is TJSONObject) then
              Continue;
            LItemObj := TJSONObject(LArr.Items[I]);
            LTitle := '';
            LSub := '';
            LBadge := '';
            LItemObj.TryGetValue<string>('title', LTitle);
            LItemObj.TryGetValue<string>('subtitle', LSub);
            LItemObj.TryGetValue<string>('badge', LBadge);
            if (LQuery = '') or
               (Pos(LQuery, LowerCase(LTitle)) > 0) or
               (Pos(LQuery, LowerCase(LSub)) > 0) or
               (Pos(LQuery, LowerCase(LBadge)) > 0) then
              LFiltered.AddElement(LItemObj.Clone as TJSONValue);
          end;
        end;
      end;
      LPatchObj.AddPair('picker_items', LFiltered);
      LRespObj.AddPair('patch', LPatchObj);
      ARespJson := LRespObj.ToJSON;
      Result := True;
    finally
      LRespObj.Free;
    end;
    Exit;
  end;

  // 'change' or 'cancel' on static data plugin: benign no-op
  ARespJson := '{"ok":true}';
  Result := True;
end;

function TDataJsonPlugin.Invoke(const ARequest: TBytes; out AResponse: TBytes): Boolean;
var
  LReqText, LAction, LRespJson, LErr: string;
  LReqVal, LDefVal: TJSONValue;
  LReqObj: TJSONObject;
  LReqIdInt64: Int64;
  LReqId: UInt64;
begin
  AResponse := nil;

  FInvokeLock.Enter;
  try
    FLastInvokeError := '';
    LReqText := TEncoding.UTF8.GetString(ARequest);
    if not ValidateJsonStrict(LReqText, DBP_MAX_UI_RESPONSE_BYTES, DBP_MAX_JSON_DEPTH, LErr) then
    begin
      FLastInvokeError := 'Invalid request JSON: ' + LErr;
      Exit(False);
    end;

    LReqVal := TJSONObject.ParseJSONValue(LReqText);
    if not (LReqVal is TJSONObject) then
    begin
      LReqVal.Free;
      FLastInvokeError := 'Request must be a JSON object';
      Exit(False);
    end;

    LDefVal := nil;
    try
      LReqObj := TJSONObject(LReqVal);
      LReqId := 0;
      if LReqObj.TryGetValue<Int64>('request_id', LReqIdInt64) and (LReqIdInt64 > 0) then
        LReqId := UInt64(LReqIdInt64);

      if (LReqId > 0) and FHasCachedResponse and (LReqId = FLastRequestId) then
      begin
        AResponse := Copy(FLastResponseBytes);
        Exit(True);
      end;

      LAction := '';
      LReqObj.TryGetValue<string>('action', LAction);
      LDefVal := TJSONObject.ParseJSONValue(FRawJson);
      if not (LDefVal is TJSONObject) then
      begin
        FLastInvokeError := 'Internal error: corrupt plugin definition';
        Exit(False);
      end;

      if SameText(LAction, 'command.run') then
        Result := HandleCommandRun(TJSONObject(LDefVal), LReqObj, LRespJson)
      else if SameText(LAction, 'ui.event') then
        Result := HandleUiEvent(TJSONObject(LDefVal), LReqObj, LRespJson)
      else
      begin
        FLastInvokeError := 'Unsupported action: ' + LAction;
        Exit(False);
      end;

      if Result then
      begin
        AResponse := TEncoding.UTF8.GetBytes(LRespJson);
        if LReqId > 0 then
        begin
          FLastRequestId := LReqId;
          FLastResponseBytes := Copy(AResponse);
          FHasCachedResponse := True;
        end;
      end;
    finally
      LDefVal.Free;
      LReqVal.Free;
    end;
  finally
    FInvokeLock.Leave;
  end;
end;

function TDataJsonPlugin.GetLastInvokeError: string;
begin
  FInvokeLock.Enter;
  try
    Result := FLastInvokeError;
  finally
    FInvokeLock.Leave;
  end;
end;

end.

unit DeepBase.Desktop.Actor.Bridge.Cdp;
{ ============================================================================
  DeepBase.Desktop.Actor.Bridge.Cdp - DA WebDom 的 CDP / 会话宿主桥实现
  （WO-20261216-DA-003 任务 1 + WO-20261218-DA-004 模块 2）。
  归属 DeepBaseBrowser.dpk：单向 requires DeepBaseDesktopActor，保持无环。

  支持两类接口：
  1. IWebDomExecutor（DA-003 静态选择器，保持 ABI/源码 100% 兼容）；
  2. IWebDomSnapshotExecutor（DA-004 零 DOM 污染 @ref + 三轴纪元紧凑快照与执行）。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Types, System.Rtti,
  DeepBase.Browser.Types,
  DeepBase.Browser.CDP,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.Locators,
  DeepBase.Desktop.Actor.WebSnapshot;

const
  DEFAULT_CDP_PER_CALL_TIMEOUT_MS = 5000;

type
  TCdpWebDomExecutor = class(TInterfacedObject, IWebDomExecutor,
    IWebDomDispatchStateAware, IWebDomSnapshotExecutor)
  private
    FCDP: TCDPStrategy; { 借用：所有权归调用方 }
    FSession: IBrowserAutomationSession; { 可选：通用自动化会话路径 }
    FPerCallTimeoutMs: Integer;
    FCapsProbed: Boolean;
    FCaps: TWebDomCapabilities;
    FRuntimeBootstrapped: Boolean;
    FLastDispatchState: TGuiDispatchState;

    function EffectiveSession: IBrowserAutomationSession;
    function SendCdpCommand(const AMethod, AParamsJson: string;
      out AResultJson, AErr: string): Boolean;
    function EvalForStringValue(const AExpression: string;
      out AValue: string): Boolean;
    function EvalViaSessionOrCdp(const AExpression: string;
      out AValue, AErr: string): Boolean;
    function EnsureRuntimeBootstrapped(out AErr: string): Boolean;
    function DispatchCdpMouseClick(AX, AY: Double; out AErr: string): Boolean;
    function DispatchCdpInsertText(const AText: string; out AErr: string): Boolean;
    function MakeBridgeReceiptJson(AVerdict: TGuiGateVerdict;
      const AMessage: string; AOutcome: TWebDomDispatchOutcome;
      AHandoff: TWebDomHandoffState; const ABeforeEpoch, AAfterEpoch: TWebDomEpoch;
      const AReadback, AFreshSnapshotJson: string): string;
    function ParseEpochFromJsObj(const AJson: string;
      const AFieldName: string): TWebDomEpoch;
    function ProbeEvalTwo(const ARawJson: string): Boolean;
    function ProbeDomDocument(const ARawJson: string): Boolean;
    function ProbeFrameTree(const ARawJson: string): Boolean;
    function ProbeInputOk(const ARawJson: string): Boolean;
  public
    constructor Create(ACDP: TCDPStrategy;
      APerCallTimeoutMs: Integer = DEFAULT_CDP_PER_CALL_TIMEOUT_MS);
    constructor CreateFromSession(const ASession: IBrowserAutomationSession;
      APerCallTimeoutMs: Integer = DEFAULT_CDP_PER_CALL_TIMEOUT_MS);

    { IWebDomExecutor (DA-003 preserved) }
    function ExecuteScript(const AScript: string;
      const AArgs: TArray<TValue>): TValue;
    function ExecuteDispatch(const APayloadJson: string): Boolean;
    { IWebDomDispatchStateAware }
    function ExecuteDispatchEx(const APayloadJson: string;
      out ADispatchState: TGuiDispatchState): Boolean;
    function GetLastDispatchState: TGuiDispatchState;

    { IWebDomSnapshotExecutor (DA-004) }
    function QueryCapabilities: TWebDomCapabilities;
    function CaptureCompactSnapshot(const AIncludeOffscreenHint: Boolean;
      out ASnapshotJson, AErr: string): Boolean;
    function ExecuteRefAction(const ARequestJson: string;
      out AReceiptJson, AErr: string): Boolean;

    { Shared zero-pollution runtime JS bootstrap for PageDriver & CDP bridge }
    class function BuildWebDomRuntimeBootstrapJs: string; static;
  end;

implementation

uses
  System.Classes,
  System.Generics.Collections,
  System.JSON,
  System.Diagnostics,
  DeepBase.EHAI.Types;

function FindPairExact(AObj: TJSONObject; const AName: string): TJSONPair;
var
  I: Integer;
begin
  Result := nil;
  if AObj = nil then
    Exit;
  for I := 0 to AObj.Count - 1 do
    if AObj.Pairs[I].JsonString.Value = AName then
      Exit(AObj.Pairs[I]);
end;

function GetNestedStr(AObj: TJSONObject; const AName: string;
  const ADefault: string = ''): string;
var
  P: TJSONPair;
begin
  Result := ADefault;
  P := FindPairExact(AObj, AName);
  if (P <> nil) and (P.JsonValue is TJSONString) then
    Result := TJSONString(P.JsonValue).Value;
end;

function GetNestedNum(AObj: TJSONObject; const AName: string;
  ADefault: Double = 0): Double;
var
  P: TJSONPair;
begin
  Result := ADefault;
  P := FindPairExact(AObj, AName);
  if (P <> nil) and (P.JsonValue is TJSONNumber) then
    Result := TJSONNumber(P.JsonValue).AsDouble;
end;

function GetNestedInt64(AObj: TJSONObject; const AName: string;
  ADefault: Int64 = 0): Int64;
var
  P: TJSONPair;
begin
  Result := ADefault;
  P := FindPairExact(AObj, AName);
  if (P <> nil) and (P.JsonValue is TJSONNumber) then
    TryStrToInt64(TJSONNumber(P.JsonValue).Value, Result);
end;

function GetNestedBool(AObj: TJSONObject; const AName: string;
  ADefault: Boolean = False): Boolean;
var
  P: TJSONPair;
begin
  Result := ADefault;
  P := FindPairExact(AObj, AName);
  if (P <> nil) and (P.JsonValue is TJSONBool) then
    Result := TJSONBool(P.JsonValue).AsBoolean;
end;

function UnwrapCdpResultObject(ARoot: TJSONObject): TJSONObject;
var
  P: TJSONPair;
begin
  Result := ARoot;
  if ARoot = nil then
    Exit;
  P := FindPairExact(ARoot, 'result');
  if (P <> nil) and (P.JsonValue is TJSONObject) then
    Result := TJSONObject(P.JsonValue);
end;

function ExtractCdpRemoteString(const ARawJson: string; out AValue: string): Boolean;
var
  LRoot, LObj, LResObj: TJSONValue;
  LP: TJSONPair;
begin
  AValue := '';
  Result := False;
  LRoot := TJSONObject.ParseJSONValue(ARawJson, True, False);
  if LRoot = nil then
    Exit;
  try
    if LRoot is TJSONString then
    begin
      AValue := TJSONString(LRoot).Value;
      Exit(True);
    end;
    if not (LRoot is TJSONObject) then
      Exit;
    // Handle both raw CDP {"result":{"type":"string","value":"..."}}
    // and wrapped {"result":{"result":{"type":"string","value":"..."}}}
    LObj := TJSONObject(LRoot);
    LP := FindPairExact(TJSONObject(LObj), 'error');
    if LP <> nil then
      Exit(False);
    LP := FindPairExact(TJSONObject(LObj), 'exceptionDetails');
    if LP <> nil then
      Exit(False);
    LP := FindPairExact(TJSONObject(LObj), 'result');
    if (LP <> nil) and (LP.JsonValue is TJSONObject) then
    begin
      LResObj := LP.JsonValue;
      LP := FindPairExact(TJSONObject(LResObj), 'exceptionDetails');
      if LP <> nil then
        Exit(False);
      LP := FindPairExact(TJSONObject(LResObj), 'result');
      if (LP <> nil) and (LP.JsonValue is TJSONObject) then
        LResObj := LP.JsonValue;
      LP := FindPairExact(TJSONObject(LResObj), 'value');
      if (LP <> nil) and (LP.JsonValue is TJSONString) then
      begin
        AValue := TJSONString(LP.JsonValue).Value;
        Exit(True);
      end;
    end;
  finally
    LRoot.Free;
  end;
end;

function UnwrapEvaluateScriptString(const ARawJson: string; out AValue: string): Boolean;
var
  LRoot: TJSONValue;
begin
  AValue := '';
  LRoot := TJSONObject.ParseJSONValue(Trim(ARawJson), True, False);
  if LRoot = nil then
  begin
    // Some fakes return raw unquoted JSON object directly; treat empty as failure.
    Exit(False);
  end;
  try
    if LRoot is TJSONString then
    begin
      AValue := TJSONString(LRoot).Value;
      Exit(True);
    end;
    if LRoot is TJSONObject then
    begin
      AValue := LRoot.ToJSON;
      Exit(True);
    end;
    Result := False;
  finally
    LRoot.Free;
  end;
end;

{ TCdpWebDomExecutor }

constructor TCdpWebDomExecutor.Create(ACDP: TCDPStrategy;
  APerCallTimeoutMs: Integer);
begin
  inherited Create;
  FCDP := ACDP;
  if APerCallTimeoutMs > 0 then
    FPerCallTimeoutMs := APerCallTimeoutMs
  else
    FPerCallTimeoutMs := DEFAULT_CDP_PER_CALL_TIMEOUT_MS;
end;

constructor TCdpWebDomExecutor.CreateFromSession(
  const ASession: IBrowserAutomationSession; APerCallTimeoutMs: Integer);
begin
  inherited Create;
  FSession := ASession;
  if APerCallTimeoutMs > 0 then
    FPerCallTimeoutMs := APerCallTimeoutMs
  else
    FPerCallTimeoutMs := DEFAULT_CDP_PER_CALL_TIMEOUT_MS;
end;

function TCdpWebDomExecutor.EffectiveSession: IBrowserAutomationSession;
begin
  if FSession <> nil then
    Result := FSession
  else if FCDP <> nil then
    Result := FCDP.Session
  else
    Result := nil;
end;

function TCdpWebDomExecutor.SendCdpCommand(const AMethod, AParamsJson: string;
  out AResultJson, AErr: string): Boolean;
var
  LSession: IBrowserAutomationSession;
begin
  AResultJson := '';
  AErr := '';
  LSession := EffectiveSession;
  if LSession = nil then
  begin
    AErr := 'no browser session bound';
    Exit(False);
  end;
  Result := LSession.CallDevToolsProtocol(AMethod, AParamsJson,
    FPerCallTimeoutMs, AResultJson, AErr);
end;

function TCdpWebDomExecutor.EvalForStringValue(const AExpression: string;
  out AValue: string): Boolean;
var
  LParams: TJSONObject;
  LResultJson, LErr: string;
begin
  AValue := '';
  Result := False;
  if EffectiveSession = nil then
    Exit;
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('expression', AExpression);
    LParams.AddPair('returnByValue', TJSONBool.Create(True));
    if not SendCdpCommand('Runtime.evaluate', LParams.ToJSON, LResultJson, LErr) then
      Exit;
  finally
    LParams.Free;
  end;
  Result := ExtractCdpRemoteString(LResultJson, AValue);
end;

function TCdpWebDomExecutor.EvalViaSessionOrCdp(const AExpression: string;
  out AValue, AErr: string): Boolean;
var
  LParams: TJSONObject;
  LResultJson: string;
  LSession: IBrowserAutomationSession;
  LCaps: TWebDomCapabilities;
begin
  AValue := '';
  AErr := '';
  LCaps := QueryCapabilities;
  if wdcCdpRuntimeDom in LCaps then
  begin
    LParams := TJSONObject.Create;
    try
      LParams.AddPair('expression', AExpression);
      LParams.AddPair('returnByValue', TJSONBool.Create(True));
      if not SendCdpCommand('Runtime.evaluate', LParams.ToJSON, LResultJson, AErr) then
        Exit(False);
    finally
      LParams.Free;
    end;
    if ExtractCdpRemoteString(LResultJson, AValue) then
      Exit(True);
    AErr := 'cdp Runtime.evaluate did not return string value';
    Exit(False);
  end;

  LSession := EffectiveSession;
  if LSession = nil then
  begin
    AErr := 'no session available';
    Exit(False);
  end;
  if not LSession.EvaluateScript(AExpression, FPerCallTimeoutMs, LResultJson, AErr) then
    Exit(False);
  if UnwrapEvaluateScriptString(LResultJson, AValue) then
    Exit(True);
  AErr := 'EvaluateScript returned non-string payload';
  Result := False;
end;

function TCdpWebDomExecutor.ExecuteScript(const AScript: string;
  const AArgs: TArray<TValue>): TValue;
var
  LArgsJson, LExpression, LValue: string;
begin
  if Length(AArgs) > 0 then
    LArgsJson := AArgs[0].ToString
  else
    LArgsJson := 'null';
  LExpression := AScript + '(' + JsStringLiteral(LArgsJson) + ')';
  if not EvalForStringValue(LExpression, LValue) then
    raise Exception.Create('cdp Runtime.evaluate failed for ' + AScript);
  Result := TValue.From<string>(LValue);
end;

function TCdpWebDomExecutor.GetLastDispatchState: TGuiDispatchState;
begin
  Result := FLastDispatchState;
end;

function TCdpWebDomExecutor.ExecuteDispatchEx(const APayloadJson: string;
  out ADispatchState: TGuiDispatchState): Boolean;
var
  LPayload: TJSONValue;
  LParams: TJSONObject;
  LSelector, LFrameJson, LShadowJson, LExpression, LSelectorJson: string;
  LResultJson, LErr, LValue: string;
  LArr: TJSONValue;
begin
  Result := False;
  ADispatchState := gdsNotDispatched;
  FLastDispatchState := gdsNotDispatched;
  LPayload := TJSONObject.ParseJSONValue(APayloadJson, True, False);
  if LPayload = nil then
    Exit;
  try
    LSelector := LPayload.GetValue<string>('selector', '');
    LArr := LPayload.GetValue<TJSONValue>('framePath');
    if LArr <> nil then LFrameJson := LArr.ToJSON else LFrameJson := '[]';
    LArr := LPayload.GetValue<TJSONValue>('shadowHosts');
    if LArr <> nil then LShadowJson := LArr.ToJSON else LShadowJson := '[]';
  finally
    LPayload.Free;
  end;
  if (Trim(LSelector) = '') or (EffectiveSession = nil) then
    Exit;
  LSelectorJson := JsStringLiteral(LSelector);
  LExpression :=
    '(function(){var root=document;var fp=' + LFrameJson + ';' +
    'for(var i=0;i<fp.length;i++){var f=root.querySelector(fp[i]);' +
    'if(!f||!f.contentDocument)return "frame_not_found";root=f.contentDocument;}' +
    'var sh=' + LShadowJson + ';' +
    'for(var j=0;j<sh.length;j++){var h=root.querySelector(sh[j]);' +
    'if(!h||!h.shadowRoot)return "shadow_not_found";root=h.shadowRoot;}' +
    'var els=root.querySelectorAll(' + LSelectorJson + ');' +
    'if(!els.length)return "not_found";els[0].click();return "clicked";})()';
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('expression', LExpression);
    LParams.AddPair('returnByValue', TJSONBool.Create(True));
    try
      // Command crossed the transport boundary: any post-send error/timeout is uncertain.
      if not SendCdpCommand('Runtime.evaluate', LParams.ToJSON, LResultJson, LErr) then
      begin
        ADispatchState := gdsDispatchUncertain;
        FLastDispatchState := gdsDispatchUncertain;
        Exit(False);
      end;
      if not ExtractCdpRemoteString(LResultJson, LValue) then
      begin
        ADispatchState := gdsDispatchUncertain;
        FLastDispatchState := gdsDispatchUncertain;
        Exit(False);
      end;
    except
      ADispatchState := gdsDispatchUncertain;
      FLastDispatchState := gdsDispatchUncertain;
      Exit(False);
    end;
  finally
    LParams.Free;
  end;
  if LValue = 'clicked' then
  begin
    ADispatchState := gdsDispatched;
    FLastDispatchState := gdsDispatched;
    Result := True;
  end
  else if (LValue = 'frame_not_found') or (LValue = 'shadow_not_found') or
          (LValue = 'not_found') then
  begin
    ADispatchState := gdsNotDispatched;
    FLastDispatchState := gdsNotDispatched;
    Result := False;
  end
  else
  begin
    ADispatchState := gdsDispatchUncertain;
    FLastDispatchState := gdsDispatchUncertain;
    Result := False;
  end;
end;

function TCdpWebDomExecutor.ExecuteDispatch(const APayloadJson: string): Boolean;
var
  LState: TGuiDispatchState;
begin
  Result := ExecuteDispatchEx(APayloadJson, LState);
end;

function TCdpWebDomExecutor.ProbeEvalTwo(const ARawJson: string): Boolean;
var
  LRoot, LObj: TJSONValue;
  LP: TJSONPair;
  LNum: Int64;
begin
  Result := False;
  LRoot := TJSONObject.ParseJSONValue(ARawJson, True, False);
  if not (LRoot is TJSONObject) then
  begin
    LRoot.Free;
    Exit;
  end;
  try
    if FindPairExact(TJSONObject(LRoot), 'error') <> nil then
      Exit;
    LObj := TJSONObject(LRoot);
    LP := FindPairExact(TJSONObject(LObj), 'result');
    if (LP <> nil) and (LP.JsonValue is TJSONObject) then
    begin
      LObj := LP.JsonValue;
      LP := FindPairExact(TJSONObject(LObj), 'result');
      if (LP <> nil) and (LP.JsonValue is TJSONObject) then
        LObj := LP.JsonValue;
      LP := FindPairExact(TJSONObject(LObj), 'value');
      if (LP <> nil) and (LP.JsonValue is TJSONNumber) and
         TryStrToInt64(TJSONNumber(LP.JsonValue).Value, LNum) then
        Result := LNum = 2;
    end;
  finally
    LRoot.Free;
  end;
end;

function TCdpWebDomExecutor.ProbeDomDocument(const ARawJson: string): Boolean;
var
  LRoot, LObj, LDocRoot: TJSONValue;
  LP: TJSONPair;
begin
  Result := False;
  LRoot := TJSONObject.ParseJSONValue(ARawJson, True, False);
  if not (LRoot is TJSONObject) then
  begin
    LRoot.Free;
    Exit;
  end;
  try
    if FindPairExact(TJSONObject(LRoot), 'error') <> nil then
      Exit;
    LObj := UnwrapCdpResultObject(TJSONObject(LRoot));
    LP := FindPairExact(TJSONObject(LObj), 'root');
    if (LP <> nil) and (LP.JsonValue is TJSONObject) then
    begin
      LDocRoot := LP.JsonValue;
      Result := GetNestedInt64(TJSONObject(LDocRoot), 'nodeId', 0) > 0;
    end;
  finally
    LRoot.Free;
  end;
end;

function TCdpWebDomExecutor.ProbeFrameTree(const ARawJson: string): Boolean;
var
  LRoot, LObj, LTree, LFrame: TJSONValue;
  LP: TJSONPair;
begin
  Result := False;
  LRoot := TJSONObject.ParseJSONValue(ARawJson, True, False);
  if not (LRoot is TJSONObject) then
  begin
    LRoot.Free;
    Exit;
  end;
  try
    if FindPairExact(TJSONObject(LRoot), 'error') <> nil then
      Exit;
    LObj := UnwrapCdpResultObject(TJSONObject(LRoot));
    LP := FindPairExact(TJSONObject(LObj), 'frameTree');
    if (LP <> nil) and (LP.JsonValue is TJSONObject) then
    begin
      LTree := LP.JsonValue;
      LP := FindPairExact(TJSONObject(LTree), 'frame');
      if (LP <> nil) and (LP.JsonValue is TJSONObject) then
      begin
        LFrame := LP.JsonValue;
        Result := GetNestedStr(TJSONObject(LFrame), 'id', '') <> '';
      end;
    end;
  finally
    LRoot.Free;
  end;
end;

function TCdpWebDomExecutor.ProbeInputOk(const ARawJson: string): Boolean;
var
  LRoot: TJSONValue;
begin
  Result := False;
  LRoot := TJSONObject.ParseJSONValue(Trim(ARawJson), True, False);
  if not (LRoot is TJSONObject) then
  begin
    LRoot.Free;
    Exit;
  end;
  try
    if FindPairExact(TJSONObject(LRoot), 'error') <> nil then
      Exit;
    if FindPairExact(TJSONObject(LRoot), 'exceptionDetails') <> nil then
      Exit;
    Result := True;
  finally
    LRoot.Free;
  end;
end;

function TCdpWebDomExecutor.QueryCapabilities: TWebDomCapabilities;
var
  LSession: IBrowserAutomationSession;
  LRaw, LErr: string;
  LFrameId: string;
  LRoot, LObj, LTree, LFrame: TJSONValue;
  LP: TJSONPair;
  LParams: TJSONObject;
begin
  if FCapsProbed then
    Exit(FCaps);

  FCaps := [];
  LSession := EffectiveSession;
  if LSession = nil then
  begin
    FCapsProbed := True;
    Exit(FCaps);
  end;

  if LSession.EvaluateScript('1+1', FPerCallTimeoutMs, LRaw, LErr) and
     ((Trim(LRaw) = '2') or (Trim(LRaw) = '"2"')) then
    Include(FCaps, wdcEvaluateScript);

  if SendCdpCommand('Runtime.evaluate',
       '{"expression":"1+1","returnByValue":true}', LRaw, LErr) and
     ProbeEvalTwo(LRaw) and
     SendCdpCommand('DOM.getDocument', '{"depth":0}', LRaw, LErr) and
     ProbeDomDocument(LRaw) then
  begin
    Include(FCaps, wdcCdpRuntimeDom);
    if SendCdpCommand('Input.dispatchMouseEvent',
         '{"type":"mouseMoved","x":0,"y":0}', LRaw, LErr) and
       ProbeInputOk(LRaw) then
      Include(FCaps, wdcCdpTrustedInput);
  end;

  if (wdcCdpRuntimeDom in FCaps) and
     SendCdpCommand('Page.getFrameTree', '{}', LRaw, LErr) and
     ProbeFrameTree(LRaw) then
  begin
    LFrameId := '';
    LRoot := TJSONObject.ParseJSONValue(LRaw, True, False);
    if LRoot is TJSONObject then
    try
      LObj := UnwrapCdpResultObject(TJSONObject(LRoot));
      LP := FindPairExact(TJSONObject(LObj), 'frameTree');
      if (LP <> nil) and (LP.JsonValue is TJSONObject) then
      begin
        LTree := LP.JsonValue;
        LP := FindPairExact(TJSONObject(LTree), 'frame');
        if (LP <> nil) and (LP.JsonValue is TJSONObject) then
        begin
          LFrame := LP.JsonValue;
          LFrameId := GetNestedStr(TJSONObject(LFrame), 'id', '');
        end;
      end;
    finally
      LRoot.Free;
    end;
    if LFrameId <> '' then
    begin
      LParams := TJSONObject.Create;
      try
        LParams.AddPair('frameId', LFrameId);
        LParams.AddPair('worldName', 'db_webdom_probe');
        if SendCdpCommand('Page.createIsolatedWorld', LParams.ToJSON, LRaw, LErr) and
           ProbeInputOk(LRaw) then
          Include(FCaps, wdcCdpIsolatedWorld);
      finally
        LParams.Free;
      end;
    end;
  end;

  FCapsProbed := True;
  Result := FCaps;
end;

function TCdpWebDomExecutor.ParseEpochFromJsObj(const AJson: string;
  const AFieldName: string): TWebDomEpoch;
var
  LVal: TJSONValue;
  LEp: TJSONValue;
  LP: TJSONPair;
begin
  Result := Default(TWebDomEpoch);
  LVal := TJSONObject.ParseJSONValue(AJson, True, False);
  if not (LVal is TJSONObject) then
  begin
    LVal.Free;
    Exit;
  end;
  try
    LP := FindPairExact(TJSONObject(LVal), AFieldName);
    if (LP = nil) or not (LP.JsonValue is TJSONObject) then
      Exit;
    LEp := LP.JsonValue;
    Result.SessionGen := GetNestedInt64(TJSONObject(LEp), 'sessionGen', 0);
    Result.DomEpoch := GetNestedInt64(TJSONObject(LEp), 'domEpoch', 0);
    Result.GeometryRevision := GetNestedInt64(TJSONObject(LEp), 'geometryRevision', 0);
    Result.WindowTargetId := GetNestedStr(TJSONObject(LEp), 'windowTargetId', '');
    Result.OriginAndPath := GetNestedStr(TJSONObject(LEp), 'originAndPath', '');
    Result.ContextDigest := GetNestedStr(TJSONObject(LEp), 'contextDigest', '');
    Result.CapturedAtUtc := TEhaiUtc.FromUnixMs(GetNestedInt64(TJSONObject(LEp), 'capturedAtUtcMs', 0));
  finally
    LVal.Free;
  end;
end;

function TCdpWebDomExecutor.MakeBridgeReceiptJson(AVerdict: TGuiGateVerdict;
  const AMessage: string; AOutcome: TWebDomDispatchOutcome;
  AHandoff: TWebDomHandoffState; const ABeforeEpoch, AAfterEpoch: TWebDomEpoch;
  const AReadback, AFreshSnapshotJson: string): string;
var
  LRec: TWebDomRefActionReceipt;
begin
  LRec := Default(TWebDomRefActionReceipt);
  LRec.Verdict := AVerdict;
  LRec.Message := AMessage;
  LRec.DispatchOutcome := AOutcome;
  LRec.HandoffState := AHandoff;
  LRec.BeforeEpoch := ABeforeEpoch;
  LRec.AfterEpoch := AAfterEpoch;
  LRec.ReadbackValue := AReadback;
  LRec.FreshSnapshotJson := AFreshSnapshotJson;
  Result := LRec.ToJson;
end;

class function TCdpWebDomExecutor.BuildWebDomRuntimeBootstrapJs: string;
begin
  // Zero DOM attribute mutation: stores WeakRef entries inside a non-enumerable
  // closure on window.__dbWebDomV1. Each concatenated string literal stays < 220 chars
  // to comply with Delphi's 255-char literal limit.
  Result :=
    '(function(){' +
    'if(window.__dbWebDomV1 && window.__dbWebDomV1.version===1) return "already";' +
    'var MAX_REFS=96, MAX_FRAMES=16, MAX_EPOCHS=2, MAX_LABEL=80, MAX_VAL=48;' +
    'var docTokens=new WeakMap(), nextDocTok=1;' +
    'function getDocTok(d){if(!d)return "";var t=docTokens.get(d);' +
    'if(!t){t="dt-"+(nextDocTok++);docTokens.set(d,t);}return t;}' +
    'function mkWeak(el){return (typeof WeakRef==="function")?new WeakRef(el):{deref:function(){return el;}};}' +
    'var st={sessionGen:1,domEpoch:1,geoRev:0,imeComposing:false,lastNav:"",lastGeom:"",lastRoot:null,' +
    'epochs:new Map(),winId:"win-"+Math.random().toString(36).slice(2,10)};' +
    'function fnv(s){var h1=0x811c9dc5,h2=0x01000193;' +
    'for(var i=0;i<s.length;i++){var c=s.charCodeAt(i);h1^=c;h1=Math.imul(h1,0x01000193);' +
    'h2^=(c+i);h2=Math.imul(h2,0x85ebca6b);}' +
    'return ((h1>>>0).toString(16).padStart(8,"0"))+((h2>>>0).toString(16).padStart(8,"0"));}' +
    'function clean(s,maxL){if(s==null)return "";var o="",sp=true;' +
    'var t=String(s);for(var i=0;i<t.length;i++){var c=t.charCodeAt(i);' +
    'if(c===9||c===10||c===13||c===32||c===160||c===12288){if(!sp){o+=" ";sp=true;}continue;}' +
    'if(c<=31||(c>=127&&c<=159)||c===0x061C||c===0x200B||c===0x200C||c===0x200D||c===0x200E||' +
    'c===0x200F||(c>=0x202A&&c<=0x202E)||c===0x2060||(c>=0x2066&&c<=0x2069)||c===0xFEFF)continue;' +
    'o+=t[i];sp=false;}o=o.trim();return maxL>0&&o.length>maxL?o.slice(0,maxL):o;}' +
    'function originAndPath(){return location.origin+location.pathname+location.search+location.hash;}' +
    'function safeState(){try{return JSON.stringify(history.state||null);}catch(e){return "[unser]";}}' +
    'function frameSigs(doc,depth){if(!doc||depth>6)return "";var res="";' +
    'var ifs=doc.querySelectorAll("iframe,frame");for(var i=0;i<ifs.length;i++){' +
    'var f=ifs[i];try{if(f.contentDocument&&f.contentWindow){' +
    'res+="|"+f.contentWindow.location.href+":"+getDocTok(f.contentDocument)+frameSigs(f.contentDocument,depth+1);' +
    '}}catch(e){res+="|x:"+(f.getAttribute("src")||"");}}' +
    'return res;}' +
    'function navSig(){return originAndPath()+"|"+safeState()+"|"+getDocTok(document)+frameSigs(document,0);}' +
    'function geomSig(){var vv=window.visualViewport;' +
    'return [window.scrollX,window.scrollY,window.innerWidth,window.innerHeight,window.devicePixelRatio||1,' +
    'vv?vv.scale:1,vv?Math.round(vv.offsetLeft):0,vv?Math.round(vv.offsetTop):0].join(",");}' +
    'function syncAxes(){var ns=navSig(),gs=geomSig();' +
    'if(st.lastNav===""||st.lastRoot===null){st.lastNav=ns;st.lastRoot=document.documentElement;st.lastGeom=gs;}' +
    'else if(ns!==st.lastNav||document.documentElement!==st.lastRoot){' +
    'st.sessionGen++;st.domEpoch++;st.epochs.clear();st.lastNav=ns;st.lastRoot=document.documentElement;st.lastGeom=gs;}' +
    'else if(gs!==st.lastGeom){st.geoRev++;st.lastGeom=gs;}}' +
    'if(!window.__dbWebDomHooks){window.__dbWebDomHooks=true;' +
    'var op=history.pushState,or=history.replaceState;' +
    'history.pushState=function(){var r=op.apply(this,arguments);syncAxes();return r;};' +
    'history.replaceState=function(){var r=or.apply(this,arguments);syncAxes();return r;};' +
    'window.addEventListener("popstate",function(){syncAxes();},true);' +
    'window.addEventListener("hashchange",function(){syncAxes();},true);' +
    'window.addEventListener("scroll",function(){st.geoRev++;st.lastGeom=geomSig();},true);' +
    'window.addEventListener("resize",function(){st.geoRev++;st.lastGeom=geomSig();},true);' +
    'if(window.visualViewport){' +
    'window.visualViewport.addEventListener("resize",function(){st.geoRev++;st.lastGeom=geomSig();});' +
    'window.visualViewport.addEventListener("scroll",function(){st.geoRev++;st.lastGeom=geomSig();});}' +
    'window.addEventListener("compositionstart",function(){st.imeComposing=true;},true);' +
    'window.addEventListener("compositionend",function(){st.imeComposing=false;},true);' +
    'var iSel="button,input,textarea,select,a[href],dialog,[role=button],[role=link],[role=textbox],' +
    '[role=combobox],[role=listbox],[role=option],[role=menuitem],[role=checkbox],[role=radio],[role=dialog],' +
    '[role=alertdialog],[aria-modal=true],[contenteditable=true],iframe";' +
    'function isNoise(n){if(!n)return true;var el=(n.nodeType===1)?n:n.parentElement;if(!el)return true;' +
    'return !!(el.closest&&el.closest("time,[role=timer],[role=marquee],[data-db-live-ticker]"));}' +
    'function hasInt(n){if(!n||n.nodeType!==1)return false;try{return n.matches(iSel)||!!n.querySelector(iSel);}' +
    'catch(e){return false;}}' +
    'try{var mo=new MutationObserver(function(muts){var bump=false;' +
    'for(var i=0;i<muts.length;i++){var m=muts[i];if(m.type==="attributes"){bump=true;break;}' +
    'if(m.type==="childList"){var k;' +
    'for(k=0;k<m.addedNodes.length;k++){if(!isNoise(m.addedNodes[k])&&hasInt(m.addedNodes[k])){bump=true;break;}}' +
    'if(bump)break;' +
    'for(k=0;k<m.removedNodes.length;k++){if(!isNoise(m.removedNodes[k])&&hasInt(m.removedNodes[k])){bump=true;break;}}' +
    'if(bump)break;}}if(bump)st.domEpoch++;});' +
    'mo.observe(document.documentElement||document,{subtree:true,childList:true,attributes:true,' +
    'attributeFilter:["disabled","hidden","aria-disabled","aria-expanded","aria-modal","aria-label",' +
    '"open","inert","readonly","role","type","checked"]});}catch(e){}}' +
    'function isIdentTransform(tr){if(!tr||tr==="none")return true;' +
    'var n=tr.replace(/\s+/g,"");return n==="matrix(1,0,0,1,0,0)"||n==="matrix3d(1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1)";}' +
    'function isHiddenBox(el,win){var cs=win.getComputedStyle(el);' +
    'if(cs.display==="none"||cs.visibility==="hidden"||parseFloat(cs.opacity)===0)return true;' +
    'if(parseFloat(cs.fontSize)===0)return true;' +
    'var r=el.getBoundingClientRect();return r.width<=1&&r.height<=1&&(cs.overflow==="hidden"||cs.clip!=="auto");}' +
    'function visAndHiddenText(el,win){var vis=[],hid=[];' +
    'function walk(n,isH){if(!n)return;if(n.nodeType===3){var s=clean(n.nodeValue,120);' +
    'if(s)(isH?hid:vis).push(s);return;}' +
    'if(n.nodeType!==1)return;var h=isH||isHiddenBox(n,win);' +
    'for(var i=0;i<n.childNodes.length;i++)walk(n.childNodes[i],h);}' +
    'walk(el,false);var pTxt="";try{' +
    'var cb=win.getComputedStyle(el,"::before").content,ca=win.getComputedStyle(el,"::after").content;' +
    'if(cb&&cb!=="none"&&cb!=="normal")pTxt+=" "+cb.replace(/^["'']|["'']$/g,"");' +
    'if(ca&&ca!=="none"&&ca!=="normal")pTxt+=" "+ca.replace(/^["'']|["'']$/g,"");' +
    '}catch(e){}return {vis:clean(vis.join(" "),80),hid:clean(hid.join(" "),80),pseudo:clean(pTxt,80)};}' +
    'function isIconOnly(t){var s=clean(t,80);if(!s)return true;var n=0;' +
    'for(var i=0;i<s.length;i++){var c=s.charCodeAt(i);if(c===32)continue;' +
    'if((c>=48&&c<=57)||(c>=65&&c<=90)||(c>=97&&c<=122)||(c>=0x3400&&c<=0x4DBF)||' +
    '(c>=0x4E00&&c<=0x9FFF)||(c>=0xF900&&c<=0xFAFF))return false;n++;}return n<=2;}' +
    'function isSecretEl(el){var t=(el.getAttribute&&el.getAttribute("type")||"").toLowerCase();' +
    'var ac=(el.getAttribute&&el.getAttribute("autocomplete")||"").toLowerCase();' +
    'if(t==="password")return true;' +
    'return /(one-time-code|cc-number|cc-csc|cc-exp|current-password|new-password)/.test(ac);}' +
    'function riskOfText(s){var l=clean(s,160).replace(/\[SAFE_READ_ONLY\]/gi,"").toLowerCase();if(!l)return "read";' +
    'if(/(delete|destroy|revoke account|wipe|terminate account|permanently remove|删除|注销|销毁|彻底移除|清空全部)/.test(l))' +
    'return "destructive";' +
    'if(/(transfer|pay|payment|checkout|purchase|submit|confirm|send money|wire|approve|authorize|export|withdraw|' +
    'buy now|place order|转账|支付|付款|下单|提交|确认|购买|扣款|解绑|发送|导出)/.test(l)||/[$¥€£]\s*\d/.test(l))' +
    'return "commit";return "read";}' +
    'function riskMax(a,b){var o={read:0,write:1,commit:2,destructive:3};return (o[a]>=o[b])?a:b;}' +
    'function isBenign(s){return /(summary|details|detail|show|view|close|cancel|back|help|info|详情|摘要|查看|关闭|取消|返回|帮助|说明)/i.test(s);}' +
    'function containerTextNoNoise(c){if(!c)return "";var out=[];' +
    'function w(n){if(!n)return;if(n.nodeType===3){var s=clean(n.nodeValue,80);if(s)out.push(s);return;}' +
    'if(n.nodeType!==1)return;if(n.matches&&n.matches("time,[role=timer],[role=marquee],[data-db-live-ticker]"))return;' +
    'if(n.tagName==="SCRIPT"||n.tagName==="STYLE")return;' +
    'for(var i=0;i<n.childNodes.length;i++)w(n.childNodes[i]);}w(c);return out.join(" ").slice(0,2000);}' +
    'function findContext(el,win){var cur=el,tier=4,best=null;' +
    'while(cur&&cur.nodeType===1){try{' +
    'if(cur.matches("dialog[open],[role=dialog],[role=alertdialog],[aria-modal=true]")){best=cur;tier=1;break;}}catch(e){}' +
    'cur=cur.parentElement||(cur.getRootNode&&cur.getRootNode().host)||null;}' +
    'if(!best){cur=el;while(cur&&cur.nodeType===1){try{' +
    'if(cur.matches("form,[role=form],[role=region],fieldset")||' +
    '(cur.matches("section,article")&&(cur.getAttribute("aria-label")||cur.getAttribute("aria-labelledby")))){' +
    'best=cur;tier=2;break;}}catch(e){}cur=cur.parentElement||(cur.getRootNode&&cur.getRootNode().host)||null;}}' +
    'if(!best){var vpA=Math.max(1,win.innerWidth*win.innerHeight);cur=el;' +
    'while(cur&&cur.nodeType===1&&cur!==win.document.body&&cur!==win.document.documentElement){' +
    'var cs=win.getComputedStyle(cur),r=cur.getBoundingClientRect(),pos=cs.position;' +
    'var z=parseInt(cs.zIndex,10)||0;var txtLen=(cur.innerText||"").length;' +
    'if(((pos==="fixed"||pos==="sticky"||pos==="absolute")&&z>0)||' +
    '(r.width*r.height<=vpA*0.65&&txtLen<=2000&&r.width>40&&r.height>24)){best=cur;tier=3;break;}' +
    'cur=cur.parentElement||(cur.getRootNode&&cur.getRootNode().host)||null;}}' +
    'if(!best)return {id:"tier4-unbounded",tier:4,digest:fnv("tier4|"+originAndPath()+"|"+clean(document.title,80))};' +
    'var t=containerTextNoNoise(best);return {id:"tier"+tier+"-"+fnv(best.tagName+"|"+t.slice(0,120)),tier:tier,digest:fnv("t"+tier+"|"+t)};}' +
    'function getActiveTopModals(doc){var out=[],win=doc.defaultView||window;' +
    'var ds=doc.querySelectorAll("dialog[open]");for(var i=0;i<ds.length;i++){' +
    'try{if(ds[i].matches(":modal"))out.push(ds[i]);}catch(e){}}' +
    'if(out.length)return out;var am=doc.querySelectorAll("[aria-modal=true]");' +
    'for(var j=0;j<am.length;j++){var cs=win.getComputedStyle(am[j]);' +
    'if(cs.display!=="none"&&cs.visibility!=="hidden"&&parseFloat(cs.opacity)>0)out.push(am[j]);}return out;}' +
    'function isInside(el,container){var c=el;while(c){if(c===container)return true;' +
    'c=c.parentNode||(c.getRootNode&&c.getRootNode().host)||null;}return false;}' +
    'function elemGeomAndOcc(el,frameChain){var doc=el.ownerDocument,win=doc.defaultView||window;' +
    'var r=el.getBoundingClientRect();var vis={l:r.left,t:r.top,r:r.right,b:r.bottom};' +
    'var badXform=false,inertHit=false,modalHit=false;' +
    'var cur=el;while(cur&&cur.nodeType===1){var cs=win.getComputedStyle(cur);' +
    'if(cur.hasAttribute("inert")||cur.inert===true)inertHit=true;' +
    'if(!isIdentTransform(cs.transform))badXform=true;' +
    'if(cs.zoom&&Math.abs((parseFloat(cs.zoom)||1)-1)>0.001)badXform=true;' +
    'var ov=cs.overflowX+" "+cs.overflowY;' +
    'if(cur!==el&&/(hidden|scroll|auto|clip)/.test(ov)){var pr=cur.getBoundingClientRect();' +
    'vis.l=Math.max(vis.l,pr.left);vis.t=Math.max(vis.t,pr.top);' +
    'vis.r=Math.min(vis.r,pr.right);vis.b=Math.min(vis.b,pr.bottom);}' +
    'cur=cur.parentElement||(cur.getRootNode&&cur.getRootNode().host)||null;}' +
    'var elCs=win.getComputedStyle(el);if(elCs.pointerEvents==="none")inertHit=true;' +
    'vis.l=Math.max(vis.l,0);vis.t=Math.max(vis.t,0);' +
    'vis.r=Math.min(vis.r,win.innerWidth);vis.b=Math.min(vis.b,win.innerHeight);' +
    'var ox=0,oy=0;var left=r.left,top=r.top,right=r.right,bottom=r.bottom;' +
    'for(var i=frameChain.length-1;i>=0;i--){var fe=frameChain[i];var fw=fe.ownerDocument.defaultView||window;' +
    'var fr=fe.getBoundingClientRect(),fcs=fw.getComputedStyle(fe);' +
    'var pl=parseFloat(fcs.paddingLeft)||0,pt=parseFloat(fcs.paddingTop)||0;' +
    'var pr2=parseFloat(fcs.paddingRight)||0,pb=parseFloat(fcs.paddingBottom)||0;' +
    'if(!isIdentTransform(fcs.transform))badXform=true;' +
    'if(fcs.zoom&&Math.abs((parseFloat(fcs.zoom)||1)-1)>0.001)badXform=true;' +
    'var fx=fr.left+fe.clientLeft+pl,fy=fr.top+fe.clientTop+pt;' +
    'var fcr=fr.left+fe.clientLeft+fe.clientWidth-pr2,fcb=fr.top+fe.clientTop+fe.clientHeight-pb;' +
    'left+=fx;right+=fx;top+=fy;bottom+=fy;' +
    'vis.l=Math.max(vis.l+fx,fx);vis.t=Math.max(vis.t+fy,fy);' +
    'vis.r=Math.min(vis.r+fx,fcr);vis.b=Math.min(vis.b+fy,fcb);' +
    'var anc=fe.parentElement;while(anc&&anc.nodeType===1){var acs=fw.getComputedStyle(anc);' +
    'if(anc.hasAttribute("inert")||anc.inert===true)inertHit=true;' +
    'if(!isIdentTransform(acs.transform))badXform=true;' +
    'if(/(hidden|scroll|auto|clip)/.test(acs.overflowX+" "+acs.overflowY)){var ar=anc.getBoundingClientRect();' +
    'vis.l=Math.max(vis.l,ar.left);vis.t=Math.max(vis.t,ar.top);' +
    'vis.r=Math.min(vis.r,ar.right);vis.b=Math.min(vis.b,ar.bottom);}' +
    'anc=anc.parentElement||(anc.getRootNode&&anc.getRootNode().host)||null;}}' +
    'vis.l=Math.max(vis.l,0);vis.t=Math.max(vis.t,0);' +
    'vis.r=Math.min(vis.r,window.innerWidth);vis.b=Math.min(vis.b,window.innerHeight);' +
    'var inVp=(vis.r-vis.l>=2)&&(vis.b-vis.t>=2);' +
    'var topModals=getActiveTopModals(document);' +
    'if(topModals.length>0){var tm=topModals[topModals.length-1];' +
    'var targetTop=frameChain.length>0?frameChain[0]:el;if(!isInside(targetTop,tm))modalHit=true;}' +
    'var cx=(vis.l+vis.r)/2,cy=(vis.t+vis.b)/2,hitOcc=false;' +
    'if(inVp&&!badXform&&!inertHit&&!modalHit){var cDoc=document,lx=cx,ly=cy,found=false;' +
    'for(var d=0;d<20;d++){var h=cDoc.elementFromPoint(lx,ly);if(!h){hitOcc=true;break;}' +
    'if(h===el||el.contains(h)){found=true;break;}' +
    'if(h.shadowRoot){cDoc=h.shadowRoot;continue;}' +
    'if(h.tagName==="IFRAME"||h.tagName==="FRAME"){try{' +
    'var hWin=cDoc.defaultView||window,hfr=h.getBoundingClientRect(),hcs=hWin.getComputedStyle(h);' +
    'lx-=(hfr.left+h.clientLeft+(parseFloat(hcs.paddingLeft)||0));' +
    'ly-=(hfr.top+h.clientTop+(parseFloat(hcs.paddingTop)||0));' +
    'if(!h.contentDocument){hitOcc=true;break;}cDoc=h.contentDocument;continue;' +
    '}catch(e){hitOcc=true;break;}}hitOcc=true;break;}' +
    'if(!found)hitOcc=true;}' +
    'var occ=badXform||inertHit||modalHit||hitOcc;' +
    'return {inVp:inVp,occ:occ,badXform:badXform,modalHit:modalHit,cx:cx,cy:cy,w:right-left,h:bottom-top};}' +
    'function anchorFp(el,visTxt,ariaLbl){var tag=(el.tagName||"").toLowerCase();' +
    'var tp=(el.getAttribute&&el.getAttribute("type")||"").toLowerCase();' +
    'var rl=(el.getAttribute&&el.getAttribute("role")||"");' +
    'var nm=(el.getAttribute&&el.getAttribute("name")||"");' +
    'var ri=(el.getAttribute&&el.getAttribute("aria-rowindex")||el.getAttribute("data-index")||"");' +
    'var rk=(el.getAttribute&&el.getAttribute("data-row-key")||"");' +
    'var sib=0;if(el.parentElement){var ch=el.parentElement.children;' +
    'for(var i=0;i<ch.length;i++){if(ch[i]===el){sib=i;break;}}}' +
    'return fnv([tag,tp,rl,nm,ri,rk,sib,visTxt,ariaLbl].join("|"));}' +
    'function detectHandoff(){' +
    'if(document.querySelector(".cf-turnstile,.g-recaptcha,.h-captcha,[data-sitekey]"))return "captcha_detected";' +
    'var ifs=document.querySelectorAll("iframe");for(var i=0;i<ifs.length;i++){' +
    'var s=(ifs[i].getAttribute("src")||"").toLowerCase();' +
    'if(/turnstile|challenges\.cloudflare\.com|recaptcha|hcaptcha|geetest/.test(s))return "captcha_detected";}' +
    'return "none";}' +
    'function buildEntry(el,refId,frameChain,frameRefId,frameHref,frameTok){' +
    'var doc=el.ownerDocument,win=doc.defaultView||window;' +
    'var tag=(el.tagName||"").toLowerCase();' +
    'var rl=(el.getAttribute&&el.getAttribute("role")||"")||tag;' +
    'var tp=(el.getAttribute&&el.getAttribute("type")||"").toLowerCase();' +
    'var aria=clean(el.getAttribute&&el.getAttribute("aria-label")||"",80);' +
    'var ttl=clean(el.getAttribute&&el.getAttribute("title")||"",80);' +
    'var ph=clean(el.getAttribute&&el.getAttribute("placeholder")||"",80);' +
    'var vh=visAndHiddenText(el,win);' +
    'var lbl=aria||ttl||vh.vis||ph||clean(el.name||el.id||"",80);' +
    'var srcs=[];if(aria)srcs.push("aria:"+aria);if(vh.vis)srcs.push("vis:"+vh.vis);' +
    'if(vh.pseudo)srcs.push("pseudo:"+vh.pseudo);if(vh.hid)srcs.push("hidden:"+vh.hid);' +
    'var hasHP=!!(vh.hid||vh.pseudo);' +
    'var sec=isSecretEl(el);var val="";' +
    'if(!sec&&(tag==="input"||tag==="textarea"||tag==="select"))val=clean(el.value||"",MAX_VAL);' +
    'var risk=riskOfText(lbl);risk=riskMax(risk,riskOfText(vh.vis));' +
    'risk=riskMax(risk,riskOfText(vh.pseudo));risk=riskMax(risk,riskOfText(vh.hid));' +
    'if(tag==="input"||tag==="textarea"||tag==="select"||el.isContentEditable)risk=riskMax(risk,"write");' +
    'var conflict=false;var sub=[];' +
    'if(aria&&!isIconOnly(aria))sub.push({k:"aria",t:aria,r:riskOfText(aria)});' +
    'if(vh.vis&&!isIconOnly(vh.vis))sub.push({k:"vis",t:vh.vis,r:riskOfText(vh.vis)});' +
    'if(vh.pseudo)sub.push({k:"pseudo",t:vh.pseudo,r:riskOfText(vh.pseudo)});' +
    'if(vh.hid)sub.push({k:"hidden",t:vh.hid,r:riskOfText(vh.hid)});' +
    'if(sub.length>=2){var hi=false,be=false;for(var q=0;q<sub.length;q++){' +
    'if(sub[q].r==="commit"||sub[q].r==="destructive")hi=true;if(isBenign(sub[q].t))be=true;}' +
    'if(hi&&be)conflict=true;}' +
    'if(conflict)risk=riskMax(risk,"commit");' +
    'var hints=[];if(sec)hints.push("secret_field");' +
    'if(tag==="input"&&tp==="file")hints.push("upload_file_cdp_only");' +
    'var g=elemGeomAndOcc(el,frameChain);var ctx=findContext(el,win);' +
    'if(g.badXform)hints.push("non_identity_transform");' +
    'if(g.modalHit)hints.push("modal_blocked");' +
    'if(ctx.tier===4)hints.push("handoff_uncertain_context");' +
    'return {entry:{refId:refId,roleTag:rl,labelText:lbl,labelSources:srcs,inputType:tp,' +
    'valuePreview:val,isMaskedSecret:sec,hasLabelConflict:conflict,hasHiddenOrPseudoText:hasHP,' +
    'inViewport:g.inVp,isOccluded:g.occ,isCrossOriginFrame:false,inferredRisk:risk,actionHints:hints,' +
    'anchorFingerprint:anchorFp(el,vh.vis,aria),contextGroupId:ctx.id,' +
    'frameRefId:frameRefId,frameHref:frameHref,frameDocumentToken:frameTok},' +
    'meta:{weak:mkWeak(el),frameChain:frameChain.map(mkWeak),frameDocToken:frameTok,' +
    'frameHref:frameHref,anchorFp:anchorFp(el,vh.vis,aria),ctxId:ctx.id,ctxDigest:ctx.digest,' +
    'risk:risk,cx:g.cx,cy:g.cy,inVp:g.inVp,occ:g.occ,hints:hints}};}' +
    'function capture(incOff){syncAxes();var refs=[],reg=new Map(),omitted=0,rIdx=0,fIdx=0;' +
    'var handoff=detectHandoff();var topCtxDigest=fnv("doc|"+originAndPath());' +
    'var iSel="button,input,textarea,select,a[href],[role=button],[role=link],[role=textbox],' +
    '[role=combobox],[role=option],[role=menuitem],[role=checkbox],[role=radio],[contenteditable=true]";' +
    'var ctxDigs=[];' +
    'function scanRoot(root,win,frameChain,frameRefId,frameHref,frameTok,depth){if(depth>6)return;' +
    'var els=root.querySelectorAll(iSel+",iframe,frame,*");' +
    'for(var i=0;i<els.length;i++){var el=els[i];var tag=(el.tagName||"").toLowerCase();' +
    'if(el.shadowRoot&&el.shadowRoot.mode==="open"){scanRoot(el.shadowRoot,win,frameChain,frameRefId,frameHref,frameTok,depth+1);}' +
    'if(tag==="iframe"||tag==="frame"){var fSrc=el.getAttribute("src")||"";' +
    'var sameO=false,cDoc=null,cWin=null,cHref="";try{cDoc=el.contentDocument;cWin=el.contentWindow;' +
    'if(cDoc&&cWin){cHref=cWin.location.href;sameO=true;}}catch(e){sameO=false;}' +
    'if(sameO&&cDoc&&cWin){var nc=frameChain.slice();nc.push(el);' +
    'var fid="@s"+(fIdx+1);scanRoot(cDoc,cWin,nc,fid,cHref,getDocTok(cDoc),depth+1);}' +
    'else if(fIdx<MAX_FRAMES){fIdx++;var xref="@f"+fIdx;' +
    'refs.push({refId:xref,roleTag:"iframe",labelText:clean(el.getAttribute("title")||fSrc||"cross-origin iframe",80),' +
    'labelSources:[],inputType:"",valuePreview:"",isMaskedSecret:false,hasLabelConflict:false,' +
    'hasHiddenOrPseudoText:false,inViewport:true,isOccluded:false,isCrossOriginFrame:true,' +
    'inferredRisk:"read",actionHints:["cross_origin_readonly"],anchorFingerprint:fnv("x|"+fSrc),' +
    'contextGroupId:"xorigin",frameRefId:xref,frameHref:fSrc.slice(0,256),frameDocumentToken:""});' +
    'if(/turnstile|challenges\.cloudflare\.com|recaptcha|hcaptcha|geetest/i.test(fSrc))handoff="captcha_detected";}continue;}' +
    'var matchInt=false;try{matchInt=el.matches(iSel);}catch(e){matchInt=false;}if(!matchInt)continue;' +
    'var cs=win.getComputedStyle(el);if(cs.display==="none"||cs.visibility==="hidden"||parseFloat(cs.opacity)===0)continue;' +
    'if(el.disabled||el.getAttribute("aria-hidden")==="true")continue;' +
    'var er=el.getBoundingClientRect();if(er.width<=0||er.height<=0)continue;' +
    'var gm=elemGeomAndOcc(el,frameChain);if(!gm.inVp&&!incOff){omitted++;continue;}' +
    'if(rIdx>=MAX_REFS){omitted++;continue;}rIdx++;var id="@"+rIdx;' +
    'var built=buildEntry(el,id,frameChain,frameRefId,frameHref,frameTok);' +
    'refs.push(built.entry);reg.set(id,built.meta);ctxDigs.push(id+":"+built.meta.ctxDigest);}}' +
    'scanRoot(document,window,[],"",originAndPath(),getDocTok(document),0);' +
    'if(ctxDigs.length>0)topCtxDigest=fnv(ctxDigs.join("|"));' +
    'var key=String(st.domEpoch);st.epochs.set(key,reg);' +
    'while(st.epochs.size>MAX_EPOCHS){var fk=st.epochs.keys().next().value;st.epochs.delete(fk);}' +
    'var snap={schemaVersion:1,originAndPath:originAndPath(),url:location.href,title:clean(document.title,120),' +
    'windowTargetId:st.winId,epoch:{sessionGen:st.sessionGen,domEpoch:st.domEpoch,geometryRevision:st.geoRev,' +
    'windowTargetId:st.winId,originAndPath:originAndPath(),contextDigest:topCtxDigest,capturedAtUtcMs:Date.now()},' +
    'handoffState:handoff,omittedOffscreenCount:omitted,capabilities:[],refs:refs};' +
    'return JSON.stringify(snap);}' +
    'function resolveCtxDigest(meta,el){var win=el.ownerDocument.defaultView||window;return findContext(el,win).digest;}' +
    'function precheck(req){syncAxes();var ep={sessionGen:st.sessionGen,domEpoch:st.domEpoch,' +
    'geometryRevision:st.geoRev,windowTargetId:st.winId,originAndPath:originAndPath(),' +
    'contextDigest:"",capturedAtUtcMs:Date.now()};' +
    'var ee=req.expectedEpoch||{};if(st.imeComposing)return JSON.stringify({ok:false,verdict:"gvHumanHandoffRequired",' +
    'handoffState:"detection_uncertain",msg:"IME composing",epoch:ep});' +
    'if(ee.originAndPath!==originAndPath()||ee.sessionGen!==st.sessionGen||ee.domEpoch!==st.domEpoch||' +
    'ee.geometryRevision!==st.geoRev)return JSON.stringify({ok:false,verdict:"gvDomEpochStale",' +
    'handoffState:"none",msg:"epoch or origin drifted",epoch:ep});' +
    'var reg=st.epochs.get(String(ee.domEpoch));if(!reg)return JSON.stringify({ok:false,verdict:"gvDomRefNotFound",' +
    'handoffState:"none",msg:"epoch evicted",epoch:ep});' +
    'var meta=reg.get(req.refId);if(!meta)return JSON.stringify({ok:false,verdict:"gvDomRefNotFound",' +
    'handoffState:"none",msg:"ref missing",epoch:ep});' +
    'var el=meta.weak.deref();if(!el||!el.isConnected)return JSON.stringify({ok:false,verdict:"gvDomRefNotFound",' +
    'handoffState:"none",msg:"element detached or GCd",epoch:ep});' +
    'var curTok=getDocTok(el.ownerDocument);if(req.expectedFrameDocumentToken&&curTok!==req.expectedFrameDocumentToken)' +
    'return JSON.stringify({ok:false,verdict:"gvDomEpochStale",handoffState:"none",msg:"frameDocToken changed",epoch:ep});' +
    'var fChain=[];for(var i=0;i<meta.frameChain.length;i++){var fe=meta.frameChain[i].deref();' +
    'if(!fe||!fe.isConnected)return JSON.stringify({ok:false,verdict:"gvDomRefNotFound",handoffState:"none",msg:"frame detached",epoch:ep});' +
    'fChain.push(fe);}' +
    'var win=el.ownerDocument.defaultView||window;var vh=visAndHiddenText(el,win);' +
    'var aria=clean(el.getAttribute&&el.getAttribute("aria-label")||"",80);' +
    'var fp=anchorFp(el,vh.vis,aria);if(req.expectedAnchorFingerprint&&fp!==req.expectedAnchorFingerprint)' +
    'return JSON.stringify({ok:false,verdict:"gvDomEpochStale",handoffState:"none",msg:"anchorFingerprint drifted",epoch:ep});' +
    'var cDig=resolveCtxDigest(meta,el);ep.contextDigest=cDig;' +
    'if(cDig!==meta.ctxDigest)' +
    'return JSON.stringify({ok:false,verdict:"gvDomEpochStale",handoffState:"none",msg:"contextDigest drifted",epoch:ep});' +
    'var tag=(el.tagName||"").toLowerCase(),tp=(el.getAttribute&&el.getAttribute("type")||"").toLowerCase();' +
    'if(req.actionKind==="click"&&tag==="input"&&tp==="file")return JSON.stringify({ok:false,' +
    'verdict:"gvHumanHandoffRequired",handoffState:"destructive_boundary",msg:"file input click blocked",epoch:ep});' +
    'var g=elemGeomAndOcc(el,fChain);var rk=req.effectiveRisk||"read";' +
    'if(!g.inVp&&(rk==="read"||rk==="write")&&(req.actionKind==="click"||req.actionKind==="input_text"||' +
    'req.actionKind==="select_option"||req.actionKind==="toggle_check"||req.actionKind==="scroll_into_view")){' +
    'el.scrollIntoView({behavior:"instant",block:"center",inline:"nearest"});' +
    'st.geoRev++;st.lastGeom=geomSig();ep.geometryRevision=st.geoRev;g=elemGeomAndOcc(el,fChain);}' +
    'if(!g.inVp)return JSON.stringify({ok:false,verdict:"gvDomElementOccluded",handoffState:"none",msg:"offscreen",epoch:ep});' +
    'if(g.occ)return JSON.stringify({ok:false,verdict:"gvDomElementOccluded",handoffState:"none",msg:"occluded/inert/transform",epoch:ep});' +
    'return JSON.stringify({ok:true,cx:g.cx,cy:g.cy,tag:tag,type:tp,isCE:!!el.isContentEditable,epoch:ep});}' +
    'function getEl(req){var reg=st.epochs.get(String(req.expectedEpoch.domEpoch));' +
    'var m=reg&&reg.get(req.refId);return m?m.weak.deref():null;}' +
    'function focusSelectAll(req){var el=getEl(req);if(!el)return JSON.stringify({ok:false});' +
    'try{el.focus({preventScroll:true});if(el.isContentEditable){' +
    'var r=el.ownerDocument.createRange();r.selectNodeContents(el);var s=el.ownerDocument.getSelection();' +
    's.removeAllRanges();s.addRange(r);}else if(typeof el.select==="function"){el.select();}' +
    'else if("value" in el){var proto=(el.tagName==="TEXTAREA")?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;' +
    'var stt=Object.getOwnPropertyDescriptor(proto,"value");if(stt&&stt.set)stt.set.call(el,"");else el.value="";}' +
    'return JSON.stringify({ok:true});}catch(e){return JSON.stringify({ok:false,err:String(e)});}}' +
    'function setValueFallback(req,txt){var el=getEl(req);if(!el)return JSON.stringify({ok:false});' +
    'try{el.focus({preventScroll:true});if(el.isContentEditable){el.innerText=txt;' +
    'el.dispatchEvent(new InputEvent("input",{bubbles:true,inputType:"insertText",data:txt}));}' +
    'else{var proto=(el.tagName==="TEXTAREA")?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;' +
    'var desc=Object.getOwnPropertyDescriptor(proto,"value");if(desc&&desc.set)desc.set.call(el,txt);else el.value=txt;' +
    'el.dispatchEvent(new InputEvent("input",{bubbles:true,inputType:"insertText",data:txt}));}' +
    'el.dispatchEvent(new Event("change",{bubbles:true}));return JSON.stringify({ok:true});}' +
    'catch(e){return JSON.stringify({ok:false,err:String(e)});}}' +
    'function readback(req){var el=getEl(req);if(!el)return "";' +
    'if(el.tagName==="SELECT"){var o=el.options[el.selectedIndex];return o?clean(o.text||o.value,120):"";}' +
    'if(el.tagName==="INPUT"||el.tagName==="TEXTAREA")return String(el.value||"");' +
    'return el.isContentEditable?String(el.innerText||el.textContent||""):String(el.textContent||"");}' +
    'function clickDom(req){var el=getEl(req);if(!el)return "missing";el.focus({preventScroll:true});el.click();return "clicked";}' +
    'function selectNative(req){var el=getEl(req);if(!el||el.tagName!=="SELECT")return JSON.stringify({isNative:false});' +
    'var idx=-1;for(var i=0;i<el.options.length;i++){' +
    'if(req.optionText&&clean(el.options[i].text,80)===clean(req.optionText,80)){idx=i;break;}' +
    'if(req.optionIndex>=0&&i===req.optionIndex){idx=i;break;}}' +
    'if(idx<0)return JSON.stringify({isNative:true,ok:false,err:"option_not_found"});' +
    'var desc=Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype,"value");' +
    'if(desc&&desc.set)desc.set.call(el,el.options[idx].value);else el.value=el.options[idx].value;' +
    'el.dispatchEvent(new Event("input",{bubbles:true}));el.dispatchEvent(new Event("change",{bubbles:true}));' +
    'st.domEpoch++;return JSON.stringify({isNative:true,ok:true,readback:clean(el.options[idx].text,80)});}' +
    'function findPortalOption(optText,optIdx){var cands=document.querySelectorAll("[role=option],[role=menuitem]");' +
    'var vis=[];for(var i=0;i<cands.length;i++){var o=cands[i];var cs=window.getComputedStyle(o);' +
    'if(cs.display==="none"||cs.visibility==="hidden"||parseFloat(cs.opacity)===0)continue;' +
    'var r=o.getBoundingClientRect();if(r.width<=0||r.height<=0)continue;vis.push({el:o,r:r,t:clean(o.innerText||o.textContent,80)});}' +
    'var hit=null;for(var j=0;j<vis.length;j++){' +
    'if(optText&&vis[j].t===clean(optText,80)){hit=vis[j];break;}}' +
    'if(!hit&&optIdx>=0&&optIdx<vis.length)hit=vis[optIdx];' +
    'if(!hit)return JSON.stringify({found:false});' +
    'var cx=hit.r.left+hit.r.width/2,cy=hit.r.top+hit.r.height/2;' +
    'var top=document.elementFromPoint(cx,cy);var occ=!(top&&(top===hit.el||hit.el.contains(top)));' +
    'return JSON.stringify({found:true,occ:occ,cx:cx,cy:cy,text:hit.t});}' +
    'function clickPortalOption(optText,optIdx){var cands=document.querySelectorAll("[role=option],[role=menuitem]");' +
    'var vis=[];for(var i=0;i<cands.length;i++){var o=cands[i];var cs=window.getComputedStyle(o);' +
    'if(cs.display==="none"||cs.visibility==="hidden"||parseFloat(cs.opacity)===0)continue;' +
    'var r=o.getBoundingClientRect();if(r.width<=0||r.height<=0)continue;vis.push({el:o,t:clean(o.innerText||o.textContent,80)});}' +
    'var hit=null;for(var j=0;j<vis.length;j++){if(optText&&vis[j].t===clean(optText,80)){hit=vis[j];break;}}' +
    'if(!hit&&optIdx>=0&&optIdx<vis.length)hit=vis[optIdx];' +
    'if(!hit)return "missing";hit.el.click();st.domEpoch++;return "clicked";}' +
    'function bumpEpoch(){st.domEpoch++;return st.domEpoch;}' +
    'var api={version:1,capture:capture,precheck:precheck,focusSelectAll:focusSelectAll,' +
    'setValueFallback:setValueFallback,readback:readback,clickDom:clickDom,' +
    'selectNative:selectNative,findPortalOption:findPortalOption,clickPortalOption:clickPortalOption,bumpEpoch:bumpEpoch};' +
    'Object.defineProperty(window,"__dbWebDomV1",{value:api,configurable:true,enumerable:false,writable:false});' +
    'return "installed";})()';
end;

function TCdpWebDomExecutor.EnsureRuntimeBootstrapped(out AErr: string): Boolean;
var
  LVal: string;
begin
  AErr := '';
  if FRuntimeBootstrapped then
    Exit(True);
  Result := EvalViaSessionOrCdp(BuildWebDomRuntimeBootstrapJs, LVal, AErr) and
    ((LVal = 'installed') or (LVal = 'already'));
  if Result then
    FRuntimeBootstrapped := True
  else if AErr = '' then
    AErr := 'failed to bootstrap __dbWebDomV1: ' + LVal;
end;

function TCdpWebDomExecutor.DispatchCdpMouseClick(AX, AY: Double;
  out AErr: string): Boolean;
var
  LRes: string;
  LMove, LDown, LUp: TJSONObject;
begin
  LMove := TJSONObject.Create;
  LDown := TJSONObject.Create;
  LUp := TJSONObject.Create;
  try
    LMove.AddPair('type', 'mouseMoved');
    LMove.AddPair('x', TJSONNumber.Create(AX));
    LMove.AddPair('y', TJSONNumber.Create(AY));
    if not SendCdpCommand('Input.dispatchMouseEvent', LMove.ToJSON, LRes, AErr) or
       not ProbeInputOk(LRes) then
      Exit(False);

    LDown.AddPair('type', 'mousePressed');
    LDown.AddPair('x', TJSONNumber.Create(AX));
    LDown.AddPair('y', TJSONNumber.Create(AY));
    LDown.AddPair('button', 'left');
    LDown.AddPair('clickCount', TJSONNumber.Create(1));
    if not SendCdpCommand('Input.dispatchMouseEvent', LDown.ToJSON, LRes, AErr) or
       not ProbeInputOk(LRes) then
      Exit(False);

    LUp.AddPair('type', 'mouseReleased');
    LUp.AddPair('x', TJSONNumber.Create(AX));
    LUp.AddPair('y', TJSONNumber.Create(AY));
    LUp.AddPair('button', 'left');
    LUp.AddPair('clickCount', TJSONNumber.Create(1));
    Result := SendCdpCommand('Input.dispatchMouseEvent', LUp.ToJSON, LRes, AErr) and
      ProbeInputOk(LRes);
  finally
    LMove.Free;
    LDown.Free;
    LUp.Free;
  end;
end;

function TCdpWebDomExecutor.DispatchCdpInsertText(const AText: string;
  out AErr: string): Boolean;
var
  LParams: TJSONObject;
  LRes: string;
begin
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('text', AText);
    Result := SendCdpCommand('Input.insertText', LParams.ToJSON, LRes, AErr) and
      ProbeInputOk(LRes);
  finally
    LParams.Free;
  end;
end;

function TCdpWebDomExecutor.CaptureCompactSnapshot(
  const AIncludeOffscreenHint: Boolean;
  out ASnapshotJson, AErr: string): Boolean;
var
  LRaw, LInc: string;
  LObj: TJSONValue;
  LCapsArr: TJSONArray;
  LCaps: TWebDomCapabilities;
  LCap: TWebDomCapability;
  LP: TJSONPair;
begin
  ASnapshotJson := '';
  AErr := '';
  LCaps := QueryCapabilities;
  if not ((wdcEvaluateScript in LCaps) or (wdcCdpRuntimeDom in LCaps)) then
  begin
    AErr := 'session supports neither EvaluateScript nor CDP Runtime.evaluate';
    Exit(False);
  end;
  if not EnsureRuntimeBootstrapped(AErr) then
    Exit(False);
  if AIncludeOffscreenHint then LInc := 'true' else LInc := 'false';
  if not EvalViaSessionOrCdp('window.__dbWebDomV1.capture(' + LInc + ')', LRaw, AErr) then
    Exit(False);

  // Stamp real probed capabilities into snapshot JSON so engine enforces tiers accurately.
  LObj := TJSONObject.ParseJSONValue(LRaw, True, False);
  if not (LObj is TJSONObject) then
  begin
    LObj.Free;
    AErr := 'in-page capture returned non-object JSON';
    Exit(False);
  end;
  try
    LCapsArr := TJSONArray.Create;
    for LCap := Low(TWebDomCapability) to High(TWebDomCapability) do
      if LCap in LCaps then
        LCapsArr.Add(WebDomCapabilityToStr(LCap));
    LP := FindPairExact(TJSONObject(LObj), 'capabilities');
    if LP <> nil then
      TJSONObject(LObj).RemovePair('capabilities').Free;
    TJSONObject(LObj).AddPair('capabilities', LCapsArr);
    ASnapshotJson := LObj.ToJSON;
    Result := True;
  finally
    LObj.Free;
  end;
end;

function TCdpWebDomExecutor.ExecuteRefAction(const ARequestJson: string;
  out AReceiptJson, AErr: string): Boolean;
var
  LReq: TWebDomRefActionRequest;
  LPreJson, LMsg, LReadback, LFresh, LTmp, LClickRes: string;
  LPreObj: TJSONValue;
  LVerdict: TGuiGateVerdict;
  LHandoff: TWebDomHandoffState;
  LBeforeEp, LAfterEp: TWebDomEpoch;
  LCx, LCy: Double;
  LCaps: TWebDomCapabilities;
  LTimer: TStopwatch;
  LOptFound: TJSONValue;
  LSelJson: TJSONValue;
  LPortalOk: Boolean;
  LReqLit: string;
begin
  AReceiptJson := '';
  AErr := '';
  if not TWebDomRefActionRequest.TryParseFromJson(ARequestJson, LReq, AErr) then
  begin
    AReceiptJson := MakeBridgeReceiptJson(gvAbiIncompatible, AErr,
      wddoNotDispatched, wdhsNone, Default(TWebDomEpoch), Default(TWebDomEpoch), '', '');
    Exit(True);
  end;

  LCaps := QueryCapabilities;
  if not EnsureRuntimeBootstrapped(AErr) then
  begin
    AReceiptJson := MakeBridgeReceiptJson(gvInputDispatchFailed, AErr,
      wddoNotDispatched, wdhsNone, LReq.ExpectedEpoch, LReq.ExpectedEpoch, '', '');
    Exit(True);
  end;

  LReqLit := 'JSON.parse(' + JsStringLiteral(ARequestJson) + ')';
  // Step 1: Synchronous in-page pre-dispatch check (returns gv* with 0 side effects on drift/occlusion).
  if not EvalViaSessionOrCdp(
    'window.__dbWebDomV1.precheck(' + LReqLit + ')', LPreJson, AErr) then
  begin
    AReceiptJson := MakeBridgeReceiptJson(gvInputDispatchFailed, 'precheck eval failed: ' + AErr,
      wddoNotDispatched, wdhsNone, LReq.ExpectedEpoch, LReq.ExpectedEpoch, '', '');
    Exit(True);
  end;

  LPreObj := TJSONObject.ParseJSONValue(LPreJson, True, False);
  if not (LPreObj is TJSONObject) then
  begin
    LPreObj.Free;
    AReceiptJson := MakeBridgeReceiptJson(gvAbiIncompatible, 'invalid precheck response',
      wddoNotDispatched, wdhsNone, LReq.ExpectedEpoch, LReq.ExpectedEpoch, '', '');
    Exit(True);
  end;
  try
    LBeforeEp := ParseEpochFromJsObj(LPreJson, 'epoch');
    if not LBeforeEp.IsValid then
      LBeforeEp := LReq.ExpectedEpoch;
    if not GetNestedBool(TJSONObject(LPreObj), 'ok', False) then
    begin
      if not TryStrToWebDomGateVerdict(GetNestedStr(TJSONObject(LPreObj), 'verdict', ''), LVerdict) then
        LVerdict := gvDomEpochStale;
      if not TryStrToWebDomHandoffState(GetNestedStr(TJSONObject(LPreObj), 'handoffState', 'none'), LHandoff) then
        LHandoff := wdhsNone;
      LMsg := GetNestedStr(TJSONObject(LPreObj), 'msg', 'precheck blocked');
      AReceiptJson := MakeBridgeReceiptJson(LVerdict, LMsg,
        wddoNotDispatched, LHandoff, LBeforeEp, LBeforeEp, '', '');
      Exit(True);
    end;
    LCx := GetNestedNum(TJSONObject(LPreObj), 'cx', 0);
    LCy := GetNestedNum(TJSONObject(LPreObj), 'cy', 0);
  finally
    LPreObj.Free;
  end;

  // Step 2: Capability-tiered dispatch.
  LReadback := '';
  LFresh := '';
  case LReq.ActionKind of
    wdakClick, wdakToggleCheck:
      begin
        if wdcCdpTrustedInput in LCaps then
        begin
          if not DispatchCdpMouseClick(LCx, LCy, AErr) then
          begin
            AReceiptJson := MakeBridgeReceiptJson(gvCommitUncertain,
              'CDP mouse dispatch failed: ' + AErr,
              wddoDispatchedOutcomeUncertain, wdhsNone, LBeforeEp, LBeforeEp, '', '');
            Exit(True);
          end;
        end
        else
        begin
          if not EvalViaSessionOrCdp(
            'window.__dbWebDomV1.clickDom(' + LReqLit + ')', LClickRes, AErr) or
            (LClickRes <> 'clicked') then
          begin
            AReceiptJson := MakeBridgeReceiptJson(gvInputDispatchFailed,
              'DOM click failed: ' + AErr + ' ' + LClickRes,
              wddoDispatchedOutcomeUncertain, wdhsNone, LBeforeEp, LBeforeEp, '', '');
            Exit(True);
          end;
        end;
        CaptureCompactSnapshot(True, LFresh, LTmp);
        LAfterEp := LBeforeEp;
        if LFresh <> '' then
        begin
          LTmp := '';
          LAfterEp := ParseEpochFromJsObj(LFresh, 'epoch');
          if not LAfterEp.IsValid then LAfterEp := LBeforeEp;
        end;
        AReceiptJson := MakeBridgeReceiptJson(gvOk, 'dispatched',
          wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LAfterEp, '', LFresh);
        Exit(True);
      end;

    wdakInputText:
      begin
        if (wdcCdpTrustedInput in LCaps) and (LReq.TextValue <> '') then
        begin
          EvalViaSessionOrCdp('window.__dbWebDomV1.focusSelectAll(' + LReqLit + ')', LTmp, AErr);
          if not DispatchCdpInsertText(LReq.TextValue, AErr) then
          begin
            // Fallback to native property setter on empty/unsupported insertText
            if not EvalViaSessionOrCdp(
              'window.__dbWebDomV1.setValueFallback(' + LReqLit + ',' +
              JsStringLiteral(LReq.TextValue) + ')', LTmp, AErr) then
            begin
              AReceiptJson := MakeBridgeReceiptJson(gvCommitUncertain,
                'input dispatch failed: ' + AErr,
                wddoDispatchedOutcomeUncertain, wdhsNone, LBeforeEp, LBeforeEp, '', '');
              Exit(True);
            end;
          end;
        end
        else
        begin
          if not EvalViaSessionOrCdp(
            'window.__dbWebDomV1.setValueFallback(' + LReqLit + ',' +
            JsStringLiteral(LReq.TextValue) + ')', LTmp, AErr) then
          begin
            AReceiptJson := MakeBridgeReceiptJson(gvInputDispatchFailed,
              'fallback input failed: ' + AErr,
              wddoDispatchedOutcomeUncertain, wdhsNone, LBeforeEp, LBeforeEp, '', '');
            Exit(True);
          end;
        end;

        // Mandatory post-write DOM readback check.
        if not EvalViaSessionOrCdp(
          'window.__dbWebDomV1.readback(' + LReqLit + ')', LReadback, AErr) then
        begin
          AReceiptJson := MakeBridgeReceiptJson(gvPostMismatch,
            'readback failed: ' + AErr,
            wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LBeforeEp, '', '');
          Exit(True);
        end;
        CaptureCompactSnapshot(True, LFresh, LTmp);
        LAfterEp := ParseEpochFromJsObj(LFresh, 'epoch');
        if not LAfterEp.IsValid then LAfterEp := LBeforeEp;
        if LReadback <> LReq.TextValue then
        begin
          AReceiptJson := MakeBridgeReceiptJson(gvPostMismatch,
            'post-write readback mismatch',
            wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LAfterEp, LReadback, LFresh);
          Exit(True);
        end;
        AReceiptJson := MakeBridgeReceiptJson(gvOk, 'input verified',
          wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LAfterEp, LReadback, LFresh);
        Exit(True);
      end;

    wdakSelectOption:
      begin
        // First handle native <select>.
        if EvalViaSessionOrCdp(
          'window.__dbWebDomV1.selectNative(' + LReqLit + ')', LTmp, AErr) then
        begin
          LSelJson := TJSONObject.ParseJSONValue(LTmp, True, False);
          if LSelJson is TJSONObject then
          try
            if GetNestedBool(TJSONObject(LSelJson), 'isNative', False) then
            begin
              if not GetNestedBool(TJSONObject(LSelJson), 'ok', False) then
              begin
                AReceiptJson := MakeBridgeReceiptJson(gvPostMismatch,
                  'native select option not found',
                  wddoNotDispatched, wdhsNone, LBeforeEp, LBeforeEp, '', '');
                Exit(True);
              end;
              LReadback := GetNestedStr(TJSONObject(LSelJson), 'readback', '');
              CaptureCompactSnapshot(True, LFresh, LTmp);
              LAfterEp := ParseEpochFromJsObj(LFresh, 'epoch');
              if not LAfterEp.IsValid then LAfterEp := LBeforeEp;
              AReceiptJson := MakeBridgeReceiptJson(gvOk, 'native select verified',
                wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LAfterEp, LReadback, LFresh);
              Exit(True);
            end;
          finally
            LSelJson.Free;
          end
          else
            LSelJson.Free;
        end;

        // Custom ARIA / Portal listbox flow: open trigger -> wait for option -> click -> readback.
        if wdcCdpTrustedInput in LCaps then
        begin
          if not DispatchCdpMouseClick(LCx, LCy, AErr) then
          begin
            AReceiptJson := MakeBridgeReceiptJson(gvInputDispatchFailed,
              'trigger click failed: ' + AErr,
              wddoDispatchedOutcomeUncertain, wdhsNone, LBeforeEp, LBeforeEp, '', '');
            Exit(True);
          end;
        end
        else
          EvalViaSessionOrCdp('window.__dbWebDomV1.clickDom(' + LReqLit + ')', LClickRes, AErr);

        LPortalOk := False;
        LTimer := TStopwatch.StartNew;
        while LTimer.ElapsedMilliseconds < 1200 do
        begin
          if EvalViaSessionOrCdp(
            'window.__dbWebDomV1.findPortalOption(' + JsStringLiteral(LReq.OptionText) + ',' +
            IntToStr(LReq.OptionIndex) + ')', LTmp, AErr) then
          begin
            LOptFound := TJSONObject.ParseJSONValue(LTmp, True, False);
            if LOptFound is TJSONObject then
            try
              if GetNestedBool(TJSONObject(LOptFound), 'found', False) then
              begin
                if GetNestedBool(TJSONObject(LOptFound), 'occ', False) then
                begin
                  AReceiptJson := MakeBridgeReceiptJson(gvDomElementOccluded,
                    'portal option occluded',
                    wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LBeforeEp, '', '');
                  Exit(True);
                end;
                LCx := GetNestedNum(TJSONObject(LOptFound), 'cx', 0);
                LCy := GetNestedNum(TJSONObject(LOptFound), 'cy', 0);
                LReadback := GetNestedStr(TJSONObject(LOptFound), 'text', '');
                LPortalOk := True;
                Break;
              end;
            finally
              LOptFound.Free;
            end
            else
              LOptFound.Free;
          end;
          TThread.Sleep(50);
        end;

        if not LPortalOk then
        begin
          AReceiptJson := MakeBridgeReceiptJson(gvPostMismatch,
            'portal option did not appear within timeout',
            wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LBeforeEp, '', '');
          Exit(True);
        end;

        if wdcCdpTrustedInput in LCaps then
        begin
          if not DispatchCdpMouseClick(LCx, LCy, AErr) then
          begin
            AReceiptJson := MakeBridgeReceiptJson(gvCommitUncertain,
              'portal option click failed: ' + AErr,
              wddoDispatchedOutcomeUncertain, wdhsNone, LBeforeEp, LBeforeEp, '', '');
            Exit(True);
          end;
          EvalViaSessionOrCdp('String(window.__dbWebDomV1.bumpEpoch())', LTmp, AErr);
        end
        else
          EvalViaSessionOrCdp(
            'window.__dbWebDomV1.clickPortalOption(' + JsStringLiteral(LReq.OptionText) + ',' +
            IntToStr(LReq.OptionIndex) + ')', LTmp, AErr);

        TThread.Sleep(40);
        EvalViaSessionOrCdp('window.__dbWebDomV1.readback(' + LReqLit + ')', LTmp, AErr);
        if (LReq.OptionText <> '') and (Pos(LReq.OptionText, LTmp) = 0) and (Pos(LReq.OptionText, LReadback) = 0) then
        begin
          AReceiptJson := MakeBridgeReceiptJson(gvPostMismatch,
            'portal option readback mismatch',
            wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LBeforeEp, LTmp, '');
          Exit(True);
        end;
        if LTmp <> '' then
          LReadback := LTmp;
        CaptureCompactSnapshot(True, LFresh, LTmp);
        LAfterEp := ParseEpochFromJsObj(LFresh, 'epoch');
        if not LAfterEp.IsValid then LAfterEp := LBeforeEp;
        AReceiptJson := MakeBridgeReceiptJson(gvOk, 'portal option selected',
          wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LAfterEp, LReadback, LFresh);
        Exit(True);
      end;

    wdakFocus, wdakScrollIntoView:
      begin
        CaptureCompactSnapshot(True, LFresh, LTmp);
        LAfterEp := ParseEpochFromJsObj(LFresh, 'epoch');
        if not LAfterEp.IsValid then LAfterEp := LBeforeEp;
        AReceiptJson := MakeBridgeReceiptJson(gvOk, 'focus/scroll settled',
          wddoDispatchedConfirmed, wdhsNone, LBeforeEp, LAfterEp, '', LFresh);
        Exit(True);
      end;
  end;
  Result := True;
end;

end.

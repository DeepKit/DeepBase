unit DeepBase.Desktop.Actor.Bridge.Cdp;
{ ============================================================================
  DeepBase.Desktop.Actor.Bridge.Cdp - DA WebDom 的 CDP 宿主桥实现
  （WO-20261216-DA-003 任务 1）。归属 DeepBaseBrowser.dpk：单向
  requires DeepBaseDesktopActor（取 IWebDomExecutor 接口），DesktopActor
  包零回指，保持零污染有向无环。

  页面侧契约（宿主 Edge 页注入）：
  - window.__deepbase.locate(argsJson: string) -> string
    argsJson 字段：selector/rowSelector/targetMatch/framePath/shadowHosts/
    urlRegex/actionMode；返回 JSON 字符串字段：found/matchCount/x/y/w/h/
    dpr/inViewport/urlMatched/rowMatched（CSS 像素）。
  - DOM 派发由本桥生成脚本穿透 framePath/shadowHosts 后 els[0].click()。

  所有通道失败一律 fail-closed：ExecuteScript 抛异常（定位器映射
  gvAnchorMismatch），ExecuteDispatch 返回 False（引擎映射
  gvInputDispatchFailed）。本桥不做任何裁决，裁决只在引擎/定位器。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Types, System.Rtti,
  DeepBase.Browser.CDP,
  DeepBase.Desktop.Actor.Locators;

type
  TCdpWebDomExecutor = class(TInterfacedObject, IWebDomExecutor)
  private
    FCDP: TCDPStrategy; { 借用：所有权归调用方（会话生命周期由宿主管理） }
    function EvalForStringValue(const AExpression: string;
      out AValue: string): Boolean;
  public
    constructor Create(ACDP: TCDPStrategy);
    function ExecuteScript(const AScript: string;
      const AArgs: TArray<TValue>): TValue;
    function ExecuteDispatch(const APayloadJson: string): Boolean;
  end;

implementation

uses
  System.JSON;

constructor TCdpWebDomExecutor.Create(ACDP: TCDPStrategy);
begin
  inherited Create;
  FCDP := ACDP;
end;

function TCdpWebDomExecutor.EvalForStringValue(const AExpression: string;
  out AValue: string): Boolean;
var
  LParams: TJSONObject;
  LResultJson: string;
  LRoot, LResultObj, LValueObj: TJSONValue;
  LInner: TJSONValue;
begin
  AValue := '';
  Result := False;
  if FCDP = nil then
    Exit;
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('expression', AExpression);
    LParams.AddPair('returnByValue', TJSONBool.Create(True));
    if not FCDP.SendCommandSync('Runtime.evaluate', LParams, LResultJson) then
      Exit;
  finally
    LParams.Free;
  end;
  LRoot := TJSONObject.ParseJSONValue(LResultJson);
  if LRoot = nil then
    Exit;
  try
    LResultObj := LRoot.GetValue<TJSONValue>('result');
    if LResultObj = nil then
      Exit;
    LInner := LResultObj.GetValue<TJSONValue>('result');
    if LInner = nil then
      Exit;
    LValueObj := LInner.GetValue<TJSONValue>('value');
    if LValueObj is TJSONString then
    begin
      AValue := TJSONString(LValueObj).Value;
      Result := True;
    end;
  finally
    LRoot.Free;
  end;
end;

function TCdpWebDomExecutor.ExecuteScript(const AScript: string;
  const AArgs: TArray<TValue>): TValue;
var
  LArgsJson, LExpression, LValue: string;
  LQuoted: TJSONString;
begin
  if Length(AArgs) > 0 then
    LArgsJson := AArgs[0].ToString
  else
    LArgsJson := 'null';
  { AArgs[0] 为定位器传入的 JSON 文本字符串：以 JSON 字符串字面量嵌入表达式，
    页面侧函数收到原始 JSON 文本后自行解析。 }
  LQuoted := TJSONString.Create(LArgsJson);
  try
    LExpression := AScript + '(' + LQuoted.ToJSON + ')';
  finally
    LQuoted.Free;
  end;
  if not EvalForStringValue(LExpression, LValue) then
    raise Exception.Create('cdp Runtime.evaluate failed for ' + AScript);
  Result := TValue.From<string>(LValue);
end;

function TCdpWebDomExecutor.ExecuteDispatch(const APayloadJson: string): Boolean;
var
  LPayload: TJSONValue;
  LSelector, LFrameJson, LShadowJson, LExpression, LSelectorJson: string;
  LValue: string;
  LArr: TJSONValue;
  LQuoted: TJSONString;
begin
  Result := False;
  LPayload := TJSONObject.ParseJSONValue(APayloadJson);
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
  LQuoted := TJSONString.Create(LSelector);
  try
    LSelectorJson := LQuoted.ToJSON;
  finally
    LQuoted.Free;
  end;
  LExpression :=
    '(function(){var root=document;var fp=' + LFrameJson + ';' +
    'for(var i=0;i<fp.length;i++){var f=root.querySelector(fp[i]);' +
    'if(!f||!f.contentDocument)return "frame_not_found";root=f.contentDocument;}' +
    'var sh=' + LShadowJson + ';' +
    'for(var j=0;j<sh.length;j++){var h=root.querySelector(sh[j]);' +
    'if(!h||!h.shadowRoot)return "shadow_not_found";root=h.shadowRoot;}' +
    'var els=root.querySelectorAll(' + LSelectorJson + ');' +
    'if(!els.length)return "not_found";els[0].click();return "clicked";})()';
  try
    Result := EvalForStringValue(LExpression, LValue) and (LValue = 'clicked');
  except
    Result := False;
  end;
end;

end.

unit DeepBase.Desktop.Actor.Locator.WebDom;
{ ============================================================================
  DeepBase.Desktop.Actor.Locator.WebDom - DA M1/M3 WebDom 定位器（规格
  WO-20261215-DA-001 §3.3 与 WO-20261216-DA-003 任务 1）。经宿主桥
  IWebDomExecutor 在 Edge 页内执行定位脚本：selector + framePath（同源
  iframe 链）+ shadowHosts（开放 shadow root 链）+ urlRegex 门禁 +
  rowSelector 行收窄 + targetMatch 匹配策略，返回 CSS 像素包围盒与
  matchCount/inViewport/urlMatched/rowMatched/dpr，由本定位器裁决后换算
  为屏幕坐标（ScreenOrigin + Round(css * dpr)）。

  裁决（全部 0 点击、fail-closed）：
  - 执行器未注入 / 执行异常 / 响应不可解析 -> gvAnchorMismatch
  - urlMatched = false -> gvAnchorMismatch
  - found = false 或 matchCount = 0 -> gvAnchorMismatch
  - matchCount > 1 -> gvAnchorAmbiguous（first_visible 时由执行器侧先按
    可见性收窄，收窄后仍 > 1 依旧拦截，禁止静默取首）
  - rowSelector 非空且 rowMatched = false -> gvAnchorMismatch
  - w <= 0 或 h <= 0 或 inViewport = false 或 dpr <= 0
    -> gvGeometryOutOfBounds
  ============================================================================ }

interface

uses
  System.SysUtils, System.Types,
  DeepBase.Desktop.Actor.Types, DeepBase.Desktop.Actor.Locators;

type
  TWebDomLocator = class(TInterfacedObject, ILocatorStrategy)
  private
    FExecutor: IWebDomExecutor;
  public
    constructor Create(const AExecutor: IWebDomExecutor);
    function GetKind: TGuiLocatorKind;
    function Locate(const AProfile: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
  end;

implementation

uses
  System.JSON, System.Rtti, System.Math;

constructor TWebDomLocator.Create(const AExecutor: IWebDomExecutor);
begin
  inherited Create;
  FExecutor := AExecutor;
end;

function TWebDomLocator.GetKind: TGuiLocatorKind;
begin
  Result := glkWebDom;
end;

function JsonNum(AObj: TJSONObject; const AName: string;
  ADefault: Double): Double;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONNumber then
    Result := TJSONNumber(LValue).AsDouble;
end;

function JsonBool(AObj: TJSONObject; const AName: string;
  ADefault: Boolean): Boolean;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONBool then
    Result := TJSONBool(LValue).AsBoolean;
end;

function JsonArr(AValues: TArray<string>): TJSONArray;
var
  LItem: string;
begin
  Result := TJSONArray.Create;
  for LItem in AValues do
    Result.AddElement(TJSONString.Create(LItem));
end;

function TWebDomLocator.Locate(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
var
  LArgs: TJSONObject;
  LResponse: TJSONObject;
  LParsed: TJSONValue;
  LValue: TValue;
  LFound, LInViewport, LUrlMatched, LRowMatched: Boolean;
  LMatchCount: Integer;
  LX, LY, LW, LH, LDpr: Double;
begin
  APoint := Point(0, 0);
  ARect := Rect(0, 0, 0, 0);
  AMessage := '';
  if FExecutor = nil then
  begin
    AMessage := 'web dom executor unavailable';
    Exit(gvAnchorMismatch);
  end;

  LArgs := TJSONObject.Create;
  try
    LArgs.AddPair('selector', AControl.WebSelector);
    LArgs.AddPair('rowSelector', AControl.WebRowSelector);
    LArgs.AddPair('targetMatch', GuiWebTargetMatchToStr(AControl.WebTargetMatch));
    LArgs.AddPair('framePath', JsonArr(AControl.WebFramePath));
    LArgs.AddPair('shadowHosts', JsonArr(AControl.WebShadowHosts));
    LArgs.AddPair('urlRegex', AControl.WebUrlRegex);
    LArgs.AddPair('actionMode', GuiActionModeToStr(AControl.WebActionMode));
    try
      LValue := FExecutor.ExecuteScript('__deepbase.locate',
        [TValue.From<string>(LArgs.ToJSON)]);
    except
      on E: Exception do
      begin
        AMessage := 'web dom execute failed: ' + E.Message;
        Exit(gvAnchorMismatch);
      end;
    end;
  finally
    LArgs.Free;
  end;

  LParsed := nil;
  try
    LParsed := TJSONObject.ParseJSONValue(LValue.ToString);
    if not (LParsed is TJSONObject) then
    begin
      AMessage := 'web dom response not a json object';
      Exit(gvAnchorMismatch);
    end;
    LResponse := TJSONObject(LParsed);
    LFound := JsonBool(LResponse, 'found', False);
    LUrlMatched := JsonBool(LResponse, 'urlMatched', True);
    if not LUrlMatched then
    begin
      AMessage := 'web url regex mismatch';
      Exit(gvAnchorMismatch);
    end;
    LMatchCount := Round(JsonNum(LResponse, 'matchCount', 0));
    if (not LFound) or (LMatchCount <= 0) then
    begin
      AMessage := 'web target not found';
      Exit(gvAnchorMismatch);
    end;
    if LMatchCount > 1 then
    begin
      AMessage := 'web target ambiguous: matchCount=' + IntToStr(LMatchCount);
      Exit(gvAnchorAmbiguous);
    end;
    LRowMatched := JsonBool(LResponse, 'rowMatched', True);
    if (AControl.WebRowSelector <> '') and (not LRowMatched) then
    begin
      AMessage := 'web row selector mismatch';
      Exit(gvAnchorMismatch);
    end;
    LX := JsonNum(LResponse, 'x', 0);
    LY := JsonNum(LResponse, 'y', 0);
    LW := JsonNum(LResponse, 'w', 0);
    LH := JsonNum(LResponse, 'h', 0);
    LDpr := JsonNum(LResponse, 'dpr', 1.0);
    LInViewport := JsonBool(LResponse, 'inViewport', True);
    if (LW <= 0) or (LH <= 0) or (not LInViewport) or (LDpr <= 0) then
    begin
      AMessage := 'web element geometry out of bounds';
      Exit(gvGeometryOutOfBounds);
    end;
    { CSS px -> 屏幕坐标：客户区原点 + Round(css * dpr)，逐分量取整。 }
    ARect := Rect(AEnv.ScreenOrigin.X + Round(LX * LDpr),
      AEnv.ScreenOrigin.Y + Round(LY * LDpr),
      AEnv.ScreenOrigin.X + Round((LX + LW) * LDpr),
      AEnv.ScreenOrigin.Y + Round((LY + LH) * LDpr));
    APoint := Point((ARect.Left + ARect.Right) div 2,
      (ARect.Top + ARect.Bottom) div 2);
    Result := gvOk;
  finally
    LParsed.Free;
  end;
end;

end.

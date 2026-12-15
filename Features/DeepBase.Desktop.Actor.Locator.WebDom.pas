unit DeepBase.Desktop.Actor.Locator.WebDom;
{ ============================================================================
  DeepBase.Desktop.Actor.Locator.WebDom - DA M1 WebDom 定位器（规格 WO-DA-001
  M1 交付清单独立单元）。经宿主桥 IWebDomExecutor 在 Edge 页内执行定位脚本：
  selector + framePath（同源 iframe 链）+ shadowHosts（开放 shadow root 链）+
  urlRegex 门禁，返回元素包围盒并换算为屏幕坐标。无执行器时显式
  gvAnchorMismatch + 原因（含糊失败禁止）。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Types, System.JSON, System.Rtti,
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

constructor TWebDomLocator.Create(const AExecutor: IWebDomExecutor);
begin
  inherited Create;
  FExecutor := AExecutor;
end;

function TWebDomLocator.GetKind: TGuiLocatorKind;
begin
  Result := glkWebDom;
end;

function TWebDomLocator.Locate(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
var
  LRequest: TJSONObject;
  LArray: TJSONArray;
  LValue: TValue;
  LResponse: TJSONObject;
  LParsed: TJSONValue;
  LX, LY, LW, LH: Integer;
  LName: string;
begin
  Result := gvAnchorMismatch;
  AMessage := '';
  APoint := Point(0, 0);
  ARect := Rect(0, 0, 0, 0);
  if FExecutor = nil then
  begin
    AMessage := 'no web dom executor bound (host bridge required)';
    Exit;
  end;
  LRequest := TJSONObject.Create;
  try
    LRequest.AddPair('selector', AControl.WebSelector);
    LArray := TJSONArray.Create;
    for LName in AControl.WebFramePath do
      LArray.Add(LName);
    LRequest.AddPair('framePath', LArray);
    LArray := TJSONArray.Create;
    for LName in AControl.WebShadowHosts do
      LArray.Add(LName);
    LRequest.AddPair('shadowHosts', LArray);
    LRequest.AddPair('urlRegex', AControl.WebUrlRegex);
    try
      LValue := FExecutor.ExecuteScript('__deepbase.locate',
        TArray<TValue>.Create(LRequest.ToJSON));
    except
      on E: Exception do
      begin
        AMessage := 'web dom execute failed: ' + E.Message;
        Exit;
      end;
    end;
  finally
    LRequest.Free;
  end;
  LParsed := TJSONObject.ParseJSONValue(LValue.ToString);
  if not (LParsed is TJSONObject) then
  begin
    AMessage := 'web dom response invalid';
    Exit;
  end;
  LResponse := TJSONObject(LParsed);
  try
    if not LResponse.GetValue<boolean>('found', False) then
    begin
      AMessage := 'web dom element not found';
      Exit;
    end;
    LX := LResponse.GetValue<integer>('x', 0);
    LY := LResponse.GetValue<integer>('y', 0);
    LW := LResponse.GetValue<integer>('w', 0);
    LH := LResponse.GetValue<integer>('h', 0);
    ARect := Rect(AEnv.WindowRect.Left + LX, AEnv.WindowRect.Top + LY,
      AEnv.WindowRect.Left + LX + LW, AEnv.WindowRect.Top + LY + LH);
    APoint := Point((ARect.Left + ARect.Right) div 2,
      (ARect.Top + ARect.Bottom) div 2);
    Result := gvOk;
  finally
    LParsed.Free;
  end;
end;

end.

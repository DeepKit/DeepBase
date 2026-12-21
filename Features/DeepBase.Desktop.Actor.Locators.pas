unit DeepBase.Desktop.Actor.Locators;
{ ============================================================================
  DeepBase.Desktop.Actor.Locators - DA M1 三策略定位器（规格 §3.1/§3.5）：
  TVisualMapLocator（ocr_label / edge_zncc / color_multi 三视觉判据）、
  TUIALocator（原生 UIAutomationClient_TLB）、TWebDomLocator（独立单元 Locator.WebDom，经
  IWebDomExecutor 注入，宿主 Edge 桥实现）、TGuarded* 守卫包装层。
  定位失败一律返回精确裁决码，绝不返回"大概坐标"。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  System.JSON, System.TypInfo, System.Variants, System.RTTI,
  Winapi.Windows, Winapi.ActiveX, Vcl.Graphics, Vcl.Imaging.pngimage,
  {$IFDEF MSWINDOWS}
  UIAutomationClient_TLB,
  {$ENDIF}
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Screen.Click.RegionLocator,
  DeepBase.Desktop.Perception.ColorMatch;

const
  // UIA Property IDs（UIAutomationClient_TLB 未导出，值同 DeepBase.UIA.Engine）
  UIA_ControlTypePropertyId  = 30003;
  UIA_NamePropertyId         = 30005;
  UIA_AutomationIdPropertyId = 30011;
  UIA_ClassNamePropertyId    = 30012;
  CLSID_CUIAutomation: TGUID = '{FF48DBA4-60EF-4201-AA87-54103EEF594E}';

type
  IGuiTemplateProvider = interface
    ['{D1B4A8C2-5E12-4F90-9A3B-8C71E02F4103}']
    function LoadTemplate(const AName: string; out ATemplate: TPixelBuffer): Boolean;
  end;

  TBundleTemplateProvider = class(TInterfacedObject, IGuiTemplateProvider)
  private
    FBundle: PGuiProfileBundle;
  public
    constructor Create(ABundle: PGuiProfileBundle);
    function LoadTemplate(const AName: string; out ATemplate: TPixelBuffer): Boolean;
  end;

  TGuiOcrItem = record
    Text: string;
    Bounds: TRect; // 快照本地坐标
  end;

  IGuiOcrProvider = interface
    ['{D1B4A8C2-5E12-4F90-9A3B-8C71E02F4104}']
    function RecognizeItems(const ABuf: TPixelBuffer;
      out AItems: TArray<TGuiOcrItem>): Boolean;
  end;

  TWinRtOcrAdapter = class(TInterfacedObject, IGuiOcrProvider)
  private
    FProvider: IInterface;
  public
    function RecognizeItems(const ABuf: TPixelBuffer;
      out AItems: TArray<TGuiOcrItem>): Boolean;
  end;

  IWebDomExecutor = interface
    ['{D1B4A8C2-5E12-4F90-9A3B-8C71E02F4105}']
    function ExecuteScript(const AScript: string;
      const AArgs: TArray<TValue>): TValue;
    { WO-20261216-DA-003 §二：cdp_dom_dispatch 派发（仅经引擎全部门禁+锁后调用）。
      APayloadJson 含 selector/framePath/shadowHosts/actionMode/x/y。
      返回 False = 派发失败（引擎映射 gvInputDispatchFailed 并记 uncertain）。 }
    function ExecuteDispatch(const APayloadJson: string): Boolean;
  end;

  { 可选扩展接口：区分发送前失败（gdsNotDispatched）与发送后超时/断连（gdsDispatchUncertain）。 }
  IWebDomDispatchStateAware = interface
    ['{D1B4A8C2-5E12-4F90-9A3B-8C71E02F4107}']
    function ExecuteDispatchEx(const APayloadJson: string;
      out ADispatchState: TGuiDispatchState): Boolean;
    function GetLastDispatchState: TGuiDispatchState;
  end;

  { 可选扩展接口：上报最近一次 LocateByOcrLabel 唯一命中的原始标签文本。 }
  IOcrMatchLabelReporter = interface
    ['{6F3A9B21-8C44-4E19-9D2B-3A71E5C08F42}']
    function GetLastMatchedOcrLabel: string;
  end;

  { 可选扩展接口：上报稀疏多色采样的包围盒，与 1x1 证据化点击内区分离。 }
  ISampleBoundsReporter = interface
    ['{8A1D4E30-9C22-4B75-B610-4E29C7D1A538}']
    function TryGetSampleBounds(out ASampleRect: TRect): Boolean;
  end;

  { 屏幕快照提供者：返回值转移所有权（定位器用后 Release）。
    未注入时 TVisualMapLocator 走真实截屏；门禁测试注入合成快照替代截屏数据源。 }
  TGuiSnapshotProvider = reference to function(
    const AEnv: TGuiEnvFingerprint): TPixelBuffer;

  TVisualMapLocator = class(TInterfacedObject, ILocatorStrategy, IOcrMatchLabelReporter, ISampleBoundsReporter)
  private
    FTemplates: IGuiTemplateProvider;
    FOcr: IGuiOcrProvider;
    FSnapshotProvider: TGuiSnapshotProvider;
    FLastMatchedOcrLabel: string;
    FHasSampleBounds: Boolean;
    FSampleBounds: TRect;
    function LocateByEdgeZncc(const AProfile: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      const ASnapshot: TPixelBuffer; out APoint: TPoint;
      out ARect: TRect; out AMessage: string): TGuiGateVerdict;
    function LocateByColorMulti(const AProfile: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      const ASnapshot: TPixelBuffer; out APoint: TPoint;
      out ARect: TRect; out AMessage: string): TGuiGateVerdict;
    function LocateByOcrLabel(const AProfile: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      const ASnapshot: TPixelBuffer; out APoint: TPoint;
      out ARect: TRect; out AMessage: string): TGuiGateVerdict;
  public
    constructor Create(const ATemplates: IGuiTemplateProvider;
      const AOcr: IGuiOcrProvider);
    function GetKind: TGuiLocatorKind;
    function GetLastMatchedOcrLabel: string;
    function TryGetSampleBounds(out ASampleRect: TRect): Boolean;
    function Locate(const AProfile: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
    procedure SetSnapshotProvider(const AProvider: TGuiSnapshotProvider);
  end;

  TUIALocator = class(TInterfacedObject, ILocatorStrategy)
  public
    function GetKind: TGuiLocatorKind;
    function Locate(const AProfile: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
  end;

  { 守卫包装层：内层定位成功后执行守卫 hook（Engine 注入闭包做守卫区复验）。 }
  TGuardedLocatorBase = class abstract(TInterfacedObject, ILocatorStrategy,
    IOcrMatchLabelReporter, ISampleBoundsReporter)
  private
    FInner: ILocatorStrategy;
    FGuardHook: TFunc<TGuiGateVerdict>;
    FLastMatchedOcrLabel: string;
    FHasSampleBounds: Boolean;
    FSampleBounds: TRect;
  protected
    procedure InitGuard(const AInner: ILocatorStrategy; const AHook: TFunc<TGuiGateVerdict>);
  public
    function GetKind: TGuiLocatorKind; virtual;
    function GetLastMatchedOcrLabel: string;
    function TryGetSampleBounds(out ASampleRect: TRect): Boolean;
    function Locate(const AProfile: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
  end;

  TGuardedVisualMapLocator = class(TGuardedLocatorBase)
  public
    constructor Create(const AInner: ILocatorStrategy; const AHook: TFunc<TGuiGateVerdict>);
    function GetKind: TGuiLocatorKind; override;
  end;

  TGuardedUIALocator = class(TGuardedLocatorBase)
  public
    constructor Create(const AInner: ILocatorStrategy; const AHook: TFunc<TGuiGateVerdict>);
    function GetKind: TGuiLocatorKind; override;
  end;

  TGuardedWebDomLocator = class(TGuardedLocatorBase)
  public
    constructor Create(const AInner: ILocatorStrategy; const AHook: TFunc<TGuiGateVerdict>);
    function GetKind: TGuiLocatorKind; override;
  end;

type
  TUiaElementSample = record
    ElementHr, TypeHr, RectHr: HRESULT;
    ControlType: Integer;
    Bounds: TRect;
    HasElement: Boolean;
  end;
  {$IFDEF MSWINDOWS}
  TUiaCondStepResult = record
    Hr: HRESULT;
    Cond: IUIAutomationCondition;
  end;
  {$ENDIF}

function UiaControlTypeFromName(const AName: string): Integer;
function NormalizeOcrText(const AText: string): string;
function CropPixelBuffer(const ASrc: TPixelBuffer; const ARect: TRect): TPixelBuffer;
function CollectUiaCandidateRects(ACountHr: HRESULT; ACount, ATypeId: Integer;
  const AProbe: TFunc<Integer, TUiaElementSample>;
  out ARects: TArray<TRect>; out AMessage: string): Boolean;
{$IFDEF MSWINDOWS}
function BuildUiaCombinedCondition(const AControl: TGuiControlSpec; ATypeId: Integer;
  const ACreateProp: TFunc<Integer, Variant, TUiaCondStepResult>;
  const ACreateAnd: TFunc<IUIAutomationCondition, IUIAutomationCondition, TUiaCondStepResult>;
  out ACombined: IUIAutomationCondition; out AMessage: string): Boolean;
{$ENDIF}
function EvaluateUiaCandidateRects(const ACandidates: TArray<TRect>;
  const AExpectedScreenRect: TRect; AHasExpectedRect: Boolean;
  out ASelectedRect: TRect): TGuiGateVerdict;

implementation

uses
  System.Math, System.Types, System.Generics.Defaults,
  DeepBase.Desktop.Perception.OcrWinRt;

{ 工具 }

function EnvCoordOrigin(const AProfile: TGuiProfileBundle;
  const AEnv: TGuiEnvFingerprint): TPoint;
begin
  if (AProfile.GeometryOrigin = ggoClientPhysicalPx) and (AEnv.ClientScreenRectPx.Width > 0) then
    Result := AEnv.ClientScreenRectPx.TopLeft
  else
    Result := AEnv.WindowRect.TopLeft;
end;

function CollectUiaCandidateRects(ACountHr: HRESULT; ACount, ATypeId: Integer;
  const AProbe: TFunc<Integer, TUiaElementSample>;
  out ARects: TArray<TRect>; out AMessage: string): Boolean;
var
  I: Integer;
  LSample: TUiaElementSample;
begin
  ARects := nil;
  AMessage := '';
  if (ACountHr <> S_OK) or (ACount < 0) or (not Assigned(AProbe)) then
  begin
    AMessage := 'uia element enumeration incomplete';
    Exit(False);
  end;
  for I := 0 to ACount - 1 do
  begin
    LSample := AProbe(I);
    if (LSample.ElementHr <> S_OK) or (not LSample.HasElement) then
    begin
      ARects := nil;
      AMessage := 'uia element enumeration incomplete';
      Exit(False);
    end;
    if ATypeId <> 0 then
    begin
      if LSample.TypeHr <> S_OK then
      begin
        ARects := nil;
        AMessage := 'uia control type query failed';
        Exit(False);
      end;
      if LSample.ControlType <> ATypeId then
        Continue;
    end;
    if LSample.RectHr <> S_OK then
    begin
      ARects := nil;
      AMessage := 'uia bounding rectangle query failed';
      Exit(False);
    end;
    SetLength(ARects, Length(ARects) + 1);
    ARects[High(ARects)] := LSample.Bounds;
  end;
  Result := True;
end;

function EvaluateUiaCandidateRects(const ACandidates: TArray<TRect>;
  const AExpectedScreenRect: TRect; AHasExpectedRect: Boolean;
  out ASelectedRect: TRect): TGuiGateVerdict;
var
  I, LHits: Integer;
  LCenter: TPoint;
begin
  ASelectedRect := Rect(0, 0, 0, 0);
  LHits := 0;
  for I := 0 to High(ACandidates) do
  begin
    if AHasExpectedRect then
    begin
      LCenter := Point((ACandidates[I].Left + ACandidates[I].Right) div 2,
        (ACandidates[I].Top + ACandidates[I].Bottom) div 2);
      if not PtInRect(AExpectedScreenRect, LCenter) then
        Continue;
    end;
    Inc(LHits);
    if LHits = 1 then
      ASelectedRect := ACandidates[I]
    else
      Exit(gvAnchorAmbiguous);
  end;
  if LHits = 0 then
    Result := gvAnchorMismatch
  else
    Result := gvOk;
end;

function NormalizeOcrText(const AText: string): string;
var
  I: Integer;
  LCh: Char;
begin
  Result := '';
  for I := 1 to Length(AText) do
  begin
    LCh := AText[I];
    if (LCh = ' ') or (LCh = #9) or (LCh = #13) or (LCh = #10) then
      Continue;
    Result := Result + UpperCase(LCh);
  end;
end;

function CropPixelBuffer(const ASrc: TPixelBuffer; const ARect: TRect): TPixelBuffer;
var
  LX, LY: Integer;
  LRow: PByte;
begin
  Result.Bitmap := nil;
  Result.OriginX := ASrc.OriginX + ARect.Left;
  Result.OriginY := ASrc.OriginY + ARect.Top;
  if not ASrc.IsValid then Exit;
  Result.Bitmap := TBitmap.Create;
  Result.Bitmap.PixelFormat := pf32bit;
  Result.Bitmap.Width := Max(1, ARect.Width);
  Result.Bitmap.Height := Max(1, ARect.Height);
  for LY := 0 to Result.Bitmap.Height - 1 do
  begin
    LRow := Result.Bitmap.ScanLine[LY];
    for LX := 0 to Result.Bitmap.Width - 1 do
      PCardinal(NativeUInt(LRow) + NativeUInt(LX * 4))^ :=
        ASrc.PixelAt(ARect.Left + LX, ARect.Top + LY);
  end;
end;

function UiaControlTypeFromName(const AName: string): Integer;
var LNum: Integer;
begin
  Result := 0;
  if Trim(AName) = '' then Exit;
  if TryStrToInt(Trim(AName), LNum) then
  begin
    if (LNum >= 50000) and (LNum <= 50040) then Result := LNum;
    Exit;
  end;
  // Exact Windows SDK 10.0.26100.0 UIAutomationClient.h UIA_ControlTypeIds (50000..50040)
  if AName = 'Button' then Result := 50000
  else if AName = 'Calendar' then Result := 50001
  else if AName = 'CheckBox' then Result := 50002
  else if AName = 'ComboBox' then Result := 50003
  else if AName = 'Edit' then Result := 50004
  else if AName = 'Hyperlink' then Result := 50005
  else if AName = 'Image' then Result := 50006
  else if AName = 'ListItem' then Result := 50007
  else if AName = 'List' then Result := 50008
  else if AName = 'Menu' then Result := 50009
  else if AName = 'MenuBar' then Result := 50010
  else if AName = 'MenuItem' then Result := 50011
  else if AName = 'ProgressBar' then Result := 50012
  else if AName = 'RadioButton' then Result := 50013
  else if AName = 'ScrollBar' then Result := 50014
  else if AName = 'Slider' then Result := 50015
  else if AName = 'Spinner' then Result := 50016
  else if AName = 'StatusBar' then Result := 50017
  else if AName = 'Tab' then Result := 50018
  else if AName = 'TabItem' then Result := 50019
  else if AName = 'Text' then Result := 50020
  else if AName = 'ToolBar' then Result := 50021
  else if AName = 'ToolTip' then Result := 50022
  else if AName = 'Tree' then Result := 50023
  else if AName = 'TreeItem' then Result := 50024
  else if AName = 'Custom' then Result := 50025
  else if AName = 'Group' then Result := 50026
  else if AName = 'Thumb' then Result := 50027
  else if AName = 'DataGrid' then Result := 50028
  else if AName = 'DataItem' then Result := 50029
  else if AName = 'Document' then Result := 50030
  else if AName = 'SplitButton' then Result := 50031
  else if AName = 'Window' then Result := 50032
  else if AName = 'Pane' then Result := 50033
  else if AName = 'Header' then Result := 50034
  else if AName = 'HeaderItem' then Result := 50035
  else if AName = 'Table' then Result := 50036
  else if AName = 'TitleBar' then Result := 50037
  else if AName = 'Separator' then Result := 50038
  else if AName = 'SemanticZoom' then Result := 50039
  else if AName = 'AppBar' then Result := 50040;
end;

{ TBundleTemplateProvider }

constructor TBundleTemplateProvider.Create(ABundle: PGuiProfileBundle);
begin
  inherited Create;
  FBundle := ABundle;
end;

function TBundleTemplateProvider.LoadTemplate(const AName: string;
  out ATemplate: TPixelBuffer): Boolean;
var
  LBytes: TBytes;
  LStream: TMemoryStream;
  LPng: TPNGImage;
begin
  Result := False;
  ATemplate.Bitmap := nil;
  ATemplate.OriginX := 0;
  ATemplate.OriginY := 0;
  if (FBundle = nil) or (FBundle^.Templates = nil) then Exit;
  if not FBundle^.Templates.TryGetValue(AName, LBytes) then Exit;
  if Length(LBytes) = 0 then Exit;
  LStream := TMemoryStream.Create;
  try
    LStream.WriteBuffer(LBytes, Length(LBytes));
    LStream.Position := 0;
    LPng := TPNGImage.Create;
    try
      try
        LPng.LoadFromStream(LStream);
      except
        Exit;
      end;
      ATemplate.Bitmap := TBitmap.Create;
      ATemplate.Bitmap.PixelFormat := pf32bit;
      ATemplate.Bitmap.Width := LPng.Width;
      ATemplate.Bitmap.Height := LPng.Height;
      ATemplate.Bitmap.Canvas.Draw(0, 0, LPng);
      Result := (LPng.Width > 0) and (LPng.Height > 0);
    finally
      LPng.Free;
    end;
  finally
    LStream.Free;
  end;
end;

{ TWinRtOcrAdapter }

function TWinRtOcrAdapter.RecognizeItems(const ABuf: TPixelBuffer;
  out AItems: TArray<TGuiOcrItem>): Boolean;
var
  LOcr: IDesktopOcrProvider;
  LResult: TDesktopOcrResult;
  I: Integer;
begin
  Result := False;
  AItems := nil;
  if FProvider = nil then
    FProvider := TWinRtDesktopOcrProvider.Create('', 10000);
  if not Supports(FProvider, IDesktopOcrProvider, LOcr) then Exit;
  LResult := LOcr.RecognizePixelBuffer(ABuf);
  if LResult.Outcome <> TDesktopOcrOutcome.ocrOk then Exit;
  SetLength(AItems, Length(LResult.Lines));
  for I := 0 to Length(LResult.Lines) - 1 do
  begin
    AItems[I].Text := LResult.Lines[I].Text;
    AItems[I].Bounds := LResult.Lines[I].Bounds;
  end;
  Result := True;
end;

{ TVisualMapLocator }

constructor TVisualMapLocator.Create(const ATemplates: IGuiTemplateProvider;
  const AOcr: IGuiOcrProvider);
begin
  inherited Create;
  FTemplates := ATemplates;
  FOcr := AOcr;
end;

procedure TVisualMapLocator.SetSnapshotProvider(
  const AProvider: TGuiSnapshotProvider);
begin
  FSnapshotProvider := AProvider;
end;

function TVisualMapLocator.GetKind: TGuiLocatorKind;
begin
  Result := glkVisualMap;
end;

function TVisualMapLocator.LocateByEdgeZncc(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  const ASnapshot: TPixelBuffer; out APoint: TPoint; out ARect: TRect;
  out AMessage: string): TGuiGateVerdict;
var
  LTemplate: TPixelBuffer;
  LROI: TRect;
  LResult: TEdgeZnccResult;
  LExpected: TRect;
  LOrig: TPoint;
begin
  Result := gvAnchorMismatch;
  AMessage := '';
  if ((AProfile.AbiMajor > 1) or ((AProfile.AbiMajor = 1) and (AProfile.AbiMinor >= 1))) and
     (not AControl.ExpectedRectRel.IsSet) then
  begin
    AMessage := 'empty expected_rect_rel forbidden for abi >= 1.1';
    Exit(gvCalibrationRejected);
  end;
  if FTemplates = nil then
  begin
    AMessage := 'no template provider';
    Exit;
  end;
  if not FTemplates.LoadTemplate(AControl.TemplateName, LTemplate) then
  begin
    AMessage := 'template load failed: ' + AControl.TemplateName;
    Exit;
  end;
  try
    LExpected := AControl.ExpectedRectRel.ToRect;
    LOrig := EnvCoordOrigin(AProfile, AEnv);
    { D7：ROI 按 LayoutTolerancePx 外扩容忍微移；坐标系为屏幕坐标
      （FindEdgeZncc 内部按快照 OriginX/Y 换算），外扩后由匹配器钳制。 }
    { D7：期望矩未标定（IsSet=False）时 ROI 留空 = 全快照搜索。 }
    LROI := Rect(0, 0, 0, 0);
    if AControl.ExpectedRectRel.IsSet then
      LROI := Rect(LOrig.X + LExpected.Left - AControl.LayoutTolerancePx,
        LOrig.Y + LExpected.Top - AControl.LayoutTolerancePx,
        LOrig.X + LExpected.Right + AControl.LayoutTolerancePx,
        LOrig.Y + LExpected.Bottom + AControl.LayoutTolerancePx);
    if (not TTemplateMatcher.FindEdgeZncc(ASnapshot, LTemplate, LROI, LResult)) then
    begin
      AMessage := 'edge zncc search unavailable';
      Exit;
    end;
    case LResult.Outcome of
      ezOk:
        begin
          ARect := Rect(LResult.X, LResult.Y,
            LResult.X + LTemplate.Width, LResult.Y + LTemplate.Height);
          APoint := Point((ARect.Left + ARect.Right) div 2,
            (ARect.Top + ARect.Bottom) div 2);
          Result := gvOk;
        end;
      ezAmbiguous:
        begin
          AMessage := 'edge zncc ambiguous (top-2 margin too small)';
          Result := gvAnchorAmbiguous;
        end;
      ezFlat:
        begin
          AMessage := 'edge zncc flat template/region';
          Result := gvAnchorMismatch;
        end;
    else
      AMessage := Format('edge zncc below threshold score=%.3f second=%.3f',
        [LResult.Score, LResult.SecondScore]);
      Result := gvAnchorMismatch;
    end;
  finally
    LTemplate.Release;
  end;
end;

function TVisualMapLocator.LocateByColorMulti(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  const ASnapshot: TPixelBuffer; out APoint: TPoint; out ARect: TRect;
  out AMessage: string): TGuiGateVerdict;
var
  LSpecs: TColorPointSpecArray;
  LOrig: TPoint;
  LExpected, LScanRect: TRect;
  LW, LH, LX, LY, I, LPx, LPy, LMatches: Integer;
  LAllOk: Boolean;
  LMinX, LMinY, LMaxX, LMaxY: Integer;
begin
  Result := gvAnchorMismatch;
  AMessage := '';
  if ((AProfile.AbiMajor > 1) or ((AProfile.AbiMajor = 1) and (AProfile.AbiMinor >= 1))) and
     (not AControl.ExpectedRectRel.IsSet) then
  begin
    AMessage := 'empty expected_rect_rel forbidden for abi >= 1.1';
    Exit(gvCalibrationRejected);
  end;
  if not TColorMatcher.ParseMultiSpec(AControl.ColorPointSpecText, LSpecs) then
  begin
    AMessage := 'color spec parse failed';
    Exit;
  end;
  LW := ASnapshot.Width;
  LH := ASnapshot.Height;
  // Contract: ExpectedRectRel for color_multi specifies the expected sampling-bbox geometry
  // checked against FSampleBounds within +-LayoutTolerancePx; ARect remains 1x1 anchor evidence.
  if AControl.ExpectedRectRel.IsSet then
  begin
    LOrig := EnvCoordOrigin(AProfile, AEnv);
    LExpected := AControl.ExpectedRectRel.ToRect;
    LScanRect := Rect(
      Max(0, LOrig.X + LExpected.Left - AControl.LayoutTolerancePx - ASnapshot.OriginX),
      Max(0, LOrig.Y + LExpected.Top - AControl.LayoutTolerancePx - ASnapshot.OriginY),
      Min(LW, LOrig.X + LExpected.Right + AControl.LayoutTolerancePx - ASnapshot.OriginX),
      Min(LH, LOrig.Y + LExpected.Bottom + AControl.LayoutTolerancePx - ASnapshot.OriginY));
    if LScanRect.IsEmpty then
    begin
      AMessage := 'color roi empty';
      Exit;
    end;
  end
  else
    LScanRect := Rect(0, 0, LW, LH);
  LMatches := 0;
  for LY := LScanRect.Top to LScanRect.Bottom - 1 do
    for LX := LScanRect.Left to LScanRect.Right - 1 do
    begin
      LAllOk := True;
      LMinX := MaxInt; LMinY := MaxInt; LMaxX := -MaxInt; LMaxY := -MaxInt;
      for I := 0 to High(LSpecs) do
      begin
        LPx := LX + LSpecs[I].DX;
        LPy := LY + LSpecs[I].DY;
        if (LPx < 0) or (LPy < 0) or (LPx >= LW) or (LPy >= LH)
          or (not TColorMatcher.CheckColorAt(ASnapshot, LPx, LPy, LSpecs[I].Color, LSpecs[I].Tol)) then
        begin
          LAllOk := False;
          Break;
        end;
        if LPx < LMinX then LMinX := LPx;
        if LPy < LMinY then LMinY := LPy;
        if LPx > LMaxX then LMaxX := LPx;
        if LPy > LMaxY then LMaxY := LPy;
      end;
      if LAllOk then
      begin
        Inc(LMatches);
        if LMatches > 1 then
        begin
          FHasSampleBounds := False;
          FSampleBounds := Rect(0, 0, 0, 0);
          AMessage := 'multi-color anchor ambiguous (>1 hit)';
          Exit(gvAnchorAmbiguous);
        end;
        // Separate sampling bbox (for Engine layout drift) from 1x1 evidenced clickable anchor rect.
        APoint := Point(ASnapshot.OriginX + LX, ASnapshot.OriginY + LY);
        ARect := Rect(APoint.X, APoint.Y, APoint.X + 1, APoint.Y + 1);
        FSampleBounds := Rect(ASnapshot.OriginX + LMinX, ASnapshot.OriginY + LMinY,
          ASnapshot.OriginX + LMaxX + 1, ASnapshot.OriginY + LMaxY + 1);
        FHasSampleBounds := True;
      end;
    end;
  if LMatches = 0 then
  begin
    AMessage := 'multi-color anchor not found';
    Exit;
  end;
  Result := gvOk;
end;

function TVisualMapLocator.LocateByOcrLabel(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  const ASnapshot: TPixelBuffer; out APoint: TPoint; out ARect: TRect;
  out AMessage: string): TGuiGateVerdict;
var
  LExpected: TRect;
  LCropRect: TRect;
  LMarginX, LMarginY, LMatches: Integer;
  LOrig: TPoint;
  LCrop: TPixelBuffer;
  LItems: TArray<TGuiOcrItem>;
  LItem: TGuiOcrItem;
  LLabel: string;
  LItemHit: Boolean;
begin
  Result := gvAnchorMismatch;
  AMessage := '';
  if FOcr = nil then
  begin
    AMessage := 'no ocr provider';
    Exit;
  end;
  if Length(AControl.ExpectedLabels) = 0 then
  begin
    AMessage := 'no expected ocr labels';
    Exit;
  end;
  if not AControl.ExpectedRectRel.IsSet then
  begin
    AMessage := 'ocr expected_rect_rel missing';
    Exit;
  end;
  LOrig := EnvCoordOrigin(AProfile, AEnv);
  LExpected := AControl.ExpectedRectRel.ToRect;
  LMarginX := System.Math.Max(8, LExpected.Width div 2);
  LMarginY := System.Math.Max(8, LExpected.Height div 2);
  LCropRect := Rect(
    System.Math.Max(0, LExpected.Left - LMarginX + LOrig.X - ASnapshot.OriginX),
    System.Math.Max(0, LExpected.Top - LMarginY + LOrig.Y - ASnapshot.OriginY),
    System.Math.Min(ASnapshot.Width, LExpected.Right + LMarginX + LOrig.X - ASnapshot.OriginX),
    System.Math.Min(ASnapshot.Height, LExpected.Bottom + LMarginY + LOrig.Y - ASnapshot.OriginY));
  if LCropRect.IsEmpty then
  begin
    AMessage := 'ocr crop rect empty';
    Exit;
  end;
  LCrop := CropPixelBuffer(ASnapshot, LCropRect);
  try
    if not FOcr.RecognizeItems(LCrop, LItems) then
    begin
      AMessage := 'ocr recognition unavailable';
      Exit;
    end;
    LMatches := 0;
    for LItem in LItems do
    begin
      LItemHit := False;
      for LLabel in AControl.ExpectedLabels do
        if NormalizeOcrText(LItem.Text) = NormalizeOcrText(LLabel) then
        begin
          LItemHit := True;
          Break;
        end;
      if LItemHit then
      begin
        Inc(LMatches);
        if LMatches > 1 then
        begin
          FLastMatchedOcrLabel := '';
          AMessage := 'expected ocr label ambiguous (>1 hit)';
          Exit(gvAnchorAmbiguous);
        end;
        FLastMatchedOcrLabel := LItem.Text;
        ARect := Rect(LCropRect.Left + LItem.Bounds.Left + ASnapshot.OriginX,
          LCropRect.Top + LItem.Bounds.Top + ASnapshot.OriginY,
          LCropRect.Left + LItem.Bounds.Right + ASnapshot.OriginX,
          LCropRect.Top + LItem.Bounds.Bottom + ASnapshot.OriginY);
        APoint := Point((ARect.Left + ARect.Right) div 2,
          (ARect.Top + ARect.Bottom) div 2);
      end;
    end;
    if LMatches = 1 then
      Exit(gvOk);
    AMessage := 'expected ocr label not found';
  finally
    LCrop.Release;
  end;
end;

function TVisualMapLocator.Locate(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
var
  LSnapshot: TPixelBuffer;
begin
  APoint := Point(0, 0);
  ARect := Rect(0, 0, 0, 0);
  AMessage := '';
  FLastMatchedOcrLabel := '';
  FHasSampleBounds := False;
  FSampleBounds := Rect(0, 0, 0, 0);
  if Assigned(FSnapshotProvider) then
    LSnapshot := FSnapshotProvider(AEnv)  { 提供者转移所有权，用后 Release }
  else
    LSnapshot := TColorMatcher.CaptureRegion(AEnv.WindowRect);
  if not LSnapshot.IsValid then
  begin
    AMessage := 'screen capture failed';
    Exit(gvAnchorMismatch);
  end;
  try
    case AControl.VisualMatch of
      gvmOcrLabel:
        Result := LocateByOcrLabel(AProfile, AControl, AEnv, LSnapshot,
          APoint, ARect, AMessage);
      gvmColorMulti:
        Result := LocateByColorMulti(AProfile, AControl, AEnv, LSnapshot,
          APoint, ARect, AMessage);
    else
      Result := LocateByEdgeZncc(AProfile, AControl, AEnv, LSnapshot,
        APoint, ARect, AMessage);
    end;
  finally
    LSnapshot.Release;
  end;
end;

function TVisualMapLocator.GetLastMatchedOcrLabel: string;
begin
  Result := FLastMatchedOcrLabel;
end;

function TVisualMapLocator.TryGetSampleBounds(out ASampleRect: TRect): Boolean;
begin
  Result := FHasSampleBounds;
  if Result then
    ASampleRect := FSampleBounds
  else
    ASampleRect := Rect(0, 0, 0, 0);
end;

{ TUIALocator }

function TUIALocator.GetKind: TGuiLocatorKind;
begin
  Result := glkUia;
end;

{$IFDEF MSWINDOWS}
function BuildUiaCombinedCondition(const AControl: TGuiControlSpec; ATypeId: Integer;
  const ACreateProp: TFunc<Integer, Variant, TUiaCondStepResult>;
  const ACreateAnd: TFunc<IUIAutomationCondition, IUIAutomationCondition, TUiaCondStepResult>;
  out ACombined: IUIAutomationCondition; out AMessage: string): Boolean;
var
  LParts: TArray<IUIAutomationCondition>;
  LStep: TUiaCondStepResult;
  I: Integer;
  function AddProp(APropId: Integer; const AVal: Variant): Boolean;
  begin
    LStep := ACreateProp(APropId, AVal);
    if (LStep.Hr <> S_OK) or (LStep.Cond = nil) then
    begin
      ACombined := nil;
      AMessage := Format('uia create property condition failed prop=%d hr=0x%x',
        [APropId, Cardinal(LStep.Hr)]);
      Exit(False);
    end;
    LParts := LParts + [LStep.Cond];
    Result := True;
  end;
begin
  Result := False;
  ACombined := nil;
  AMessage := '';
  LParts := nil;
  if (Trim(AControl.UiaControlType) <> '') and (ATypeId <= 0) then
  begin
    AMessage := 'uia invalid or unknown control type: ' + AControl.UiaControlType;
    Exit;
  end;
  if (AControl.UiaAutomationId <> '') and (not AddProp(UIA_AutomationIdPropertyId, Variant(AControl.UiaAutomationId))) then Exit;
  if (AControl.UiaName <> '') and (not AddProp(UIA_NamePropertyId, Variant(AControl.UiaName))) then Exit;
  if (AControl.UiaClassName <> '') and (not AddProp(UIA_ClassNamePropertyId, Variant(AControl.UiaClassName))) then Exit;
  if (ATypeId <> 0) and (not AddProp(UIA_ControlTypePropertyId, Variant(ATypeId))) then Exit;
  if Length(LParts) = 0 then begin AMessage := 'uia locator has no criteria'; Exit; end;
  ACombined := LParts[0];
  for I := 1 to High(LParts) do
  begin
    LStep := ACreateAnd(ACombined, LParts[I]);
    if (LStep.Hr <> S_OK) or (LStep.Cond = nil) then
    begin
      ACombined := nil;
      AMessage := Format('uia create and condition failed idx=%d hr=0x%x',
        [I, Cardinal(LStep.Hr)]);
      Exit;
    end;
    ACombined := LStep.Cond;
  end;
  Result := True;
end;
{$ENDIF}

function TUIALocator.Locate(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
{$IFDEF MSWINDOWS}
var
  LAutomation: IUIAutomation;
  LRoot: IUIAutomationElement;
  LCombined: IUIAutomationCondition;
  LFoundArr: IUIAutomationElementArray;
  LFound: IUIAutomationElement;
  LCount: SYSINT;
  LRects: TArray<TRect>;
  LTypeId: Integer;
  LRect: tagRECT;
  LControlType: Integer;
  LOrig: TPoint;
  LExpectedScreen: TRect;
begin
  Result := gvAnchorMismatch;
  AMessage := '';
  APoint := Point(0, 0);
  ARect := Rect(0, 0, 0, 0);
  try
    if CoCreateInstance(CLSID_CUIAutomation, nil, CLSCTX_INPROC_SERVER,
      IUIAutomation, LAutomation) <> S_OK then
    begin
      AMessage := 'UIA automation create failed';
      Exit;
    end;
    { D5：搜索域限定目标窗子树，禁止全桌面搜树误点他窗同名元素。
      无窗句柄时失败关闭（gvAnchorMismatch），不回退全桌面。 }
    if AEnv.WindowHandle = 0 then
    begin
      AMessage := 'uia target window handle missing';
      Exit;
    end;
    if (LAutomation.ElementFromHandle(Pointer(AEnv.WindowHandle), LRoot) <> S_OK) or
       (LRoot = nil) then
    begin
      AMessage := 'UIA target window element unavailable';
      Exit;
    end;
    LTypeId := UiaControlTypeFromName(AControl.UiaControlType);
    if not BuildUiaCombinedCondition(AControl, LTypeId,
      function(APropId: Integer; AVal: Variant): TUiaCondStepResult
      begin
        Result := Default(TUiaCondStepResult);
        Result.Hr := LAutomation.CreatePropertyCondition(APropId, AVal, Result.Cond);
      end,
      function(ALeft, ARight: IUIAutomationCondition): TUiaCondStepResult
      begin
        Result := Default(TUiaCondStepResult);
        Result.Hr := LAutomation.CreateAndCondition(ALeft, ARight, Result.Cond);
      end,
      LCombined, AMessage) then
      Exit(gvAnchorMismatch);
    LFoundArr := nil;
    if (LRoot.FindAll(TreeScope_Subtree, LCombined, LFoundArr) <> S_OK) or
       (LFoundArr = nil) then
    begin
      AMessage := 'uia element not found';
      Exit;
    end;
    LCount := 0;
    if not CollectUiaCandidateRects(LFoundArr.Get_Length(LCount), LCount, LTypeId,
      function(AIdx: Integer): TUiaElementSample
      begin
        Result := Default(TUiaElementSample);
        LFound := nil;
        Result.ElementHr := LFoundArr.GetElement(AIdx, LFound);
        Result.HasElement := LFound <> nil;
        if (Result.ElementHr <> S_OK) or (not Result.HasElement) then
          Exit;
        if LTypeId <> 0 then
        begin
          Result.TypeHr := LFound.get_CurrentControlType(LControlType);
          Result.ControlType := LControlType;
          if (Result.TypeHr <> S_OK) or (LControlType <> LTypeId) then
            Exit;
        end;
        Result.RectHr := LFound.get_CurrentBoundingRectangle(LRect);
        if Result.RectHr = S_OK then
          Result.Bounds := Rect(LRect.left, LRect.top, LRect.right, LRect.bottom);
      end, LRects, AMessage) then
      Exit(gvAnchorMismatch);
    LOrig := EnvCoordOrigin(AProfile, AEnv);
    LExpectedScreen := Rect(
      LOrig.X + AControl.ExpectedRectRel.X - AControl.LayoutTolerancePx,
      LOrig.Y + AControl.ExpectedRectRel.Y - AControl.LayoutTolerancePx,
      LOrig.X + AControl.ExpectedRectRel.X + AControl.ExpectedRectRel.W + AControl.LayoutTolerancePx,
      LOrig.Y + AControl.ExpectedRectRel.Y + AControl.ExpectedRectRel.H + AControl.LayoutTolerancePx);
    Result := EvaluateUiaCandidateRects(LRects, LExpectedScreen,
      AControl.ExpectedRectRel.IsSet, ARect);
    if Result = gvAnchorAmbiguous then
      AMessage := 'uia locator ambiguous (>1 hit)'
    else if Result <> gvOk then
      AMessage := 'uia element not found'
    else
      APoint := Point((ARect.Left + ARect.Right) div 2,
        (ARect.Top + ARect.Bottom) div 2);
  except
    on E: Exception do
    begin
      AMessage := 'uia locate exception: ' + E.Message;
      Result := gvAnchorMismatch;
    end;
  end;
end;
{$ELSE}
begin
  APoint := Point(0, 0);
  ARect := Rect(0, 0, 0, 0);
  AMessage := 'uia unsupported on this platform';
  Result := gvAnchorMismatch;
end;
{$ENDIF}

{ TGuardedLocatorBase }

procedure TGuardedLocatorBase.InitGuard(const AInner: ILocatorStrategy;
  const AHook: TFunc<TGuiGateVerdict>);
begin
  FInner := AInner;
  FGuardHook := AHook;
end;

function TGuardedLocatorBase.GetKind: TGuiLocatorKind;
begin
  if FInner <> nil then
    Result := FInner.GetKind
  else
    Result := glkVisualMap;
end;

function TGuardedLocatorBase.GetLastMatchedOcrLabel: string;
begin
  Result := FLastMatchedOcrLabel;
end;

function TGuardedLocatorBase.TryGetSampleBounds(out ASampleRect: TRect): Boolean;
begin
  Result := FHasSampleBounds;
  if Result then
    ASampleRect := FSampleBounds
  else
    ASampleRect := Rect(0, 0, 0, 0);
end;

function TGuardedLocatorBase.Locate(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
var
  LGuardVerdict: TGuiGateVerdict;
  LOcrRep: IOcrMatchLabelReporter;
  LSampleRep: ISampleBoundsReporter;
begin
  FLastMatchedOcrLabel := '';
  FHasSampleBounds := False;
  FSampleBounds := Rect(0, 0, 0, 0);
  if FInner = nil then
  begin
    AMessage := 'guarded locator inner missing';
    Exit(gvAnchorMismatch);
  end;
  Result := FInner.Locate(AProfile, AControl, AEnv, APoint, ARect, AMessage);
  if Result <> gvOk then Exit;
  if Assigned(FGuardHook) then
  begin
    LGuardVerdict := FGuardHook();
    if LGuardVerdict <> gvOk then
    begin
      AMessage := 'guard roi verification failed: ' + GuiGateVerdictToStr(LGuardVerdict);
      Exit(LGuardVerdict);
    end;
  end;
  if Supports(FInner, IOcrMatchLabelReporter, LOcrRep) then
    FLastMatchedOcrLabel := LOcrRep.GetLastMatchedOcrLabel;
  if Supports(FInner, ISampleBoundsReporter, LSampleRep) then
    FHasSampleBounds := LSampleRep.TryGetSampleBounds(FSampleBounds);
end;

constructor TGuardedVisualMapLocator.Create(const AInner: ILocatorStrategy;
  const AHook: TFunc<TGuiGateVerdict>);
begin
  inherited Create;
  InitGuard(AInner, AHook);
end;

function TGuardedVisualMapLocator.GetKind: TGuiLocatorKind;
begin
  Result := glkVisualMap;
end;

constructor TGuardedUIALocator.Create(const AInner: ILocatorStrategy;
  const AHook: TFunc<TGuiGateVerdict>);
begin
  inherited Create;
  InitGuard(AInner, AHook);
end;

function TGuardedUIALocator.GetKind: TGuiLocatorKind;
begin
  Result := glkUia;
end;

constructor TGuardedWebDomLocator.Create(const AInner: ILocatorStrategy;
  const AHook: TFunc<TGuiGateVerdict>);
begin
  inherited Create;
  InitGuard(AInner, AHook);
end;

function TGuardedWebDomLocator.GetKind: TGuiLocatorKind;
begin
  Result := glkWebDom;
end;

end.

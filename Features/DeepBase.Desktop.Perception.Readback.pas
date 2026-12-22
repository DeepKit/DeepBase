unit DeepBase.Desktop.Perception.Readback;

{ ============================================================================
  DeepBase.Desktop.Perception.Readback - 无 LLM 三态回读服务（UIA -> WinRT OCR）
  约束：仅返回 rboOk / rboEmpty / rboUnavailable 三态；严禁回退 LLM；
  零 DeepBase.Desktop.Actor.* / Browser / LLM / Vcl.Forms / FireDAC 依赖。
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Variants,
  Winapi.Windows,
  Winapi.ActiveX,
  {$IFDEF MSWINDOWS}
  UIAutomationClient_TLB,
  {$ENDIF}
  DeepBase.Desktop.Perception.ColorMatch,
  DeepBase.Desktop.Perception.OcrWinRt;

const
  C_READBACK_UIA_VALUE_PATTERN_ID = 10002;
  C_READBACK_UIA_TEXT_PATTERN_ID  = 10014;
  C_READBACK_UIA_NAME_PROP_ID     = 30005;
  C_READBACK_UIA_AUTOID_PROP_ID   = 30011;
  C_READBACK_UIA_CLASS_PROP_ID    = 30012;
  CLSID_CUIAutomation_RB: TGUID   = '{FF48DBA4-60EF-4201-AA87-54103EEF594E}';

type
  TReadbackOutcome = (rboOk, rboEmpty, rboUnavailable);
  TReadbackSource = (rbsNone, rbsUiaValue, rbsUiaText, rbsUiaName, rbsWinRtOcr);

  TReadbackRequest = record
    TargetHwnd: HWND;
    RegionScreenPx: TRect;
    AutomationId: string;
    ControlClassName: string;
    PreferUia: Boolean;
    AllowOcrFallback: Boolean;
    AutoUpscaleSmallRoi: Boolean;
    InvertRetryOnEmpty: Boolean;
    class function CreateDefault(ATargetHwnd: HWND;
      const ARegionScreenPx: TRect): TReadbackRequest; static;
  end;

  TReadbackResult = record
    Outcome: TReadbackOutcome;
    Source: TReadbackSource;
    Text: string;
    NormalizedText: string;
    ErrorMessage: string;
    UiaAttempted: Boolean;
    OcrAttempted: Boolean;
    function IsVerifiedNonEmpty: Boolean;
  end;

  IUiaReadbackBackend = interface
    ['{9B3A1D42-7E5C-4F18-A21B-6C0D8E4F7A11}']
    function TryRead(const AReq: TReadbackRequest;
      out AOutcome: TReadbackOutcome; out ASource: TReadbackSource;
      out AText, AError: string): Boolean;
  end;

  TReadbackSnapshotFunc = reference to function(const AScreenRect: TRect): TPixelBuffer;

  TWin32UiaReadbackBackend = class(TInterfacedObject, IUiaReadbackBackend)
  public
    function TryRead(const AReq: TReadbackRequest;
      out AOutcome: TReadbackOutcome; out ASource: TReadbackSource;
      out AText, AError: string): Boolean;
  end;

  TDesktopReadbackService = class
  private
    FUiaBackend: IUiaReadbackBackend;
    FOcrProvider: IDesktopOcrProvider;
    FSnapshotFunc: TReadbackSnapshotFunc;
    FUseDefaultWinRtOcr: Boolean;
    FOcrInitialized: Boolean;
    function ResolveOcrProvider: IDesktopOcrProvider;
    function CaptureRegion(const ARect: TRect): TPixelBuffer;
  public
    constructor Create(const AUiaBackend: IUiaReadbackBackend = nil;
      const AOcrProvider: IDesktopOcrProvider = nil;
      const ASnapshotFunc: TReadbackSnapshotFunc = nil;
      AUseDefaultWinRtOcr: Boolean = True);
    destructor Destroy; override;
    function ReadText(const AReq: TReadbackRequest): TReadbackResult;
  end;

function ReadbackOutcomeToStr(AOutcome: TReadbackOutcome): string;
function ReadbackSourceToStr(ASource: TReadbackSource): string;

implementation

function ReadbackOutcomeToStr(AOutcome: TReadbackOutcome): string;
begin
  case AOutcome of
    rboOk: Result := 'rboOk';
    rboEmpty: Result := 'rboEmpty';
    rboUnavailable: Result := 'rboUnavailable';
  else
    Result := 'rboUnavailable';
  end;
end;

function ReadbackSourceToStr(ASource: TReadbackSource): string;
begin
  case ASource of
    rbsNone: Result := 'rbsNone';
    rbsUiaValue: Result := 'rbsUiaValue';
    rbsUiaText: Result := 'rbsUiaText';
    rbsUiaName: Result := 'rbsUiaName';
    rbsWinRtOcr: Result := 'rbsWinRtOcr';
  else
    Result := 'rbsNone';
  end;
end;

{ TReadbackRequest }

class function TReadbackRequest.CreateDefault(ATargetHwnd: HWND;
  const ARegionScreenPx: TRect): TReadbackRequest;
begin
  Result := Default(TReadbackRequest);
  Result.TargetHwnd := ATargetHwnd;
  Result.RegionScreenPx := ARegionScreenPx;
  Result.PreferUia := True;
  Result.AllowOcrFallback := True;
  Result.AutoUpscaleSmallRoi := True;
  Result.InvertRetryOnEmpty := True;
end;

{ TReadbackResult }

function TReadbackResult.IsVerifiedNonEmpty: Boolean;
begin
  Result := (Outcome = rboOk) and (Trim(Text) <> '');
end;

{ TWin32UiaReadbackBackend }

function TWin32UiaReadbackBackend.TryRead(const AReq: TReadbackRequest;
  out AOutcome: TReadbackOutcome; out ASource: TReadbackSource;
  out AText, AError: string): Boolean;
{$IFDEF MSWINDOWS}
var
  LAutomation: IUIAutomation;
  LRoot, LTarget: IUIAutomationElement;
  LParts: TArray<IUIAutomationCondition>;
  LCond, LNextCond: IUIAutomationCondition;
  LPatternUnk: IUnknown;
  LValuePat: IUIAutomationValuePattern;
  LTextPat: IUIAutomationTextPattern;
  LRange: IUIAutomationTextRange;
  LBstr: WideString;
  LNameVar: OleVariant;
  LHasAuthoritativeEmpty: Boolean;
  I: Integer;
begin
  AOutcome := rboUnavailable;
  ASource := rbsNone;
  AText := '';
  AError := '';
  Result := False;
  if AReq.TargetHwnd = 0 then
  begin
    AError := 'uia target hwnd missing';
    Exit;
  end;
  if not IsWindow(AReq.TargetHwnd) then
  begin
    AError := 'uia target hwnd invalid';
    Exit;
  end;
  if (Trim(AReq.AutomationId) = '') and (Trim(AReq.ControlClassName) = '') then
  begin
    AError := 'uia criteria empty';
    Exit;
  end;
  try
    if CoCreateInstance(CLSID_CUIAutomation_RB, nil, CLSCTX_INPROC_SERVER,
      IUIAutomation, LAutomation) <> S_OK then
    begin
      AError := 'uia co-create failed';
      Exit;
    end;
    if (LAutomation.ElementFromHandle(Pointer(AReq.TargetHwnd), LRoot) <> S_OK) or
       (LRoot = nil) then
    begin
      AError := 'uia root element unavailable';
      Exit;
    end;
    LParts := nil;
    if Trim(AReq.AutomationId) <> '' then
    begin
      LCond := nil;
      if (LAutomation.CreatePropertyCondition(C_READBACK_UIA_AUTOID_PROP_ID,
            Variant(AReq.AutomationId), LCond) <> S_OK) or (LCond = nil) then
      begin
        AError := 'uia automation_id condition failed';
        Exit;
      end;
      LParts := LParts + [LCond];
    end;
    if Trim(AReq.ControlClassName) <> '' then
    begin
      LCond := nil;
      if (LAutomation.CreatePropertyCondition(C_READBACK_UIA_CLASS_PROP_ID,
            Variant(AReq.ControlClassName), LCond) <> S_OK) or (LCond = nil) then
      begin
        AError := 'uia class condition failed';
        Exit;
      end;
      LParts := LParts + [LCond];
    end;
    LCond := LParts[0];
    for I := 1 to High(LParts) do
    begin
      LNextCond := nil;
      if (LAutomation.CreateAndCondition(LCond, LParts[I], LNextCond) <> S_OK) or
         (LNextCond = nil) then
      begin
        AError := 'uia and condition failed';
        Exit;
      end;
      LCond := LNextCond;
    end;
    // 严格限定在目标窗口子树内查找，禁止桌面级扫描
    LTarget := nil;
    if (LRoot.FindFirst(TreeScope_Subtree, LCond, LTarget) <> S_OK) or
       (LTarget = nil) then
    begin
      AError := 'uia element not found in target subtree';
      Exit;
    end;

    LHasAuthoritativeEmpty := False;
    LPatternUnk := nil;
    if (LTarget.GetCurrentPattern(C_READBACK_UIA_VALUE_PATTERN_ID, LPatternUnk) = S_OK) and
       (LPatternUnk <> nil) and Supports(LPatternUnk, IUIAutomationValuePattern, LValuePat) then
    begin
      LBstr := '';
      if LValuePat.Get_CurrentValue(LBstr) = S_OK then
      begin
        AText := string(LBstr);
        ASource := rbsUiaValue;
        if Trim(AText) <> '' then
        begin
          AOutcome := rboOk;
          Exit(True);
        end;
        LHasAuthoritativeEmpty := True;
      end;
    end;

    LPatternUnk := nil;
    if (LTarget.GetCurrentPattern(C_READBACK_UIA_TEXT_PATTERN_ID, LPatternUnk) = S_OK) and
       (LPatternUnk <> nil) and Supports(LPatternUnk, IUIAutomationTextPattern, LTextPat) then
    begin
      LRange := nil;
      if (LTextPat.Get_DocumentRange(LRange) = S_OK) and (LRange <> nil) then
      begin
        LBstr := '';
        if LRange.GetText(-1, LBstr) = S_OK then
        begin
          AText := string(LBstr);
          ASource := rbsUiaText;
          if Trim(AText) <> '' then
          begin
            AOutcome := rboOk;
            Exit(True);
          end;
          LHasAuthoritativeEmpty := True;
        end;
      end;
    end;

    if LTarget.GetCurrentPropertyValue(C_READBACK_UIA_NAME_PROP_ID, LNameVar) = S_OK then
    begin
      if VarIsStr(LNameVar) then
      begin
        AText := string(LNameVar);
        if Trim(AText) <> '' then
        begin
          ASource := rbsUiaName;
          AOutcome := rboOk;
          Exit(True);
        end;
        LHasAuthoritativeEmpty := True;
        if ASource = rbsNone then
          ASource := rbsUiaName;
      end;
    end;

    if LHasAuthoritativeEmpty then
    begin
      AOutcome := rboEmpty;
      Exit(True);
    end;
    AError := 'uia patterns unavailable';
  except
    on E: Exception do
    begin
      AOutcome := rboUnavailable;
      ASource := rbsNone;
      AText := '';
      AError := 'uia readback exception: ' + E.Message;
      Result := False;
    end;
  end;
end;
{$ELSE}
begin
  AOutcome := rboUnavailable;
  ASource := rbsNone;
  AText := '';
  AError := 'uia unavailable on this platform';
  Result := False;
end;
{$ENDIF}

{ TDesktopReadbackService }

constructor TDesktopReadbackService.Create(
  const AUiaBackend: IUiaReadbackBackend;
  const AOcrProvider: IDesktopOcrProvider;
  const ASnapshotFunc: TReadbackSnapshotFunc;
  AUseDefaultWinRtOcr: Boolean);
begin
  inherited Create;
  if AUiaBackend <> nil then
    FUiaBackend := AUiaBackend
  else
    FUiaBackend := TWin32UiaReadbackBackend.Create;
  FOcrProvider := AOcrProvider;
  FSnapshotFunc := ASnapshotFunc;
  FUseDefaultWinRtOcr := AUseDefaultWinRtOcr;
  FOcrInitialized := AOcrProvider <> nil;
end;

destructor TDesktopReadbackService.Destroy;
begin
  FSnapshotFunc := nil;
  FOcrProvider := nil;
  FUiaBackend := nil;
  inherited Destroy;
end;

function TDesktopReadbackService.ResolveOcrProvider: IDesktopOcrProvider;
begin
  if (FOcrProvider = nil) and FUseDefaultWinRtOcr and (not FOcrInitialized) then
  begin
    FOcrInitialized := True;
    FOcrProvider := TWinRtDesktopOcrProvider.Create;
  end;
  Result := FOcrProvider;
end;

function TDesktopReadbackService.CaptureRegion(const ARect: TRect): TPixelBuffer;
begin
  if Assigned(FSnapshotFunc) then
    Result := FSnapshotFunc(ARect)
  else
    Result := TColorMatcher.CaptureRegion(ARect);
end;

function TDesktopReadbackService.ReadText(const AReq: TReadbackRequest): TReadbackResult;
var
  LUiaOutcome: TReadbackOutcome;
  LUiaSource: TReadbackSource;
  LUiaText, LUiaErr: string;
  LOcr: IDesktopOcrProvider;
  LBuf: TPixelBuffer;
  LOcrRes: TDesktopOcrResult;
begin
  Result := Default(TReadbackResult);
  Result.Outcome := rboUnavailable;
  Result.Source := rbsNone;

  // 第一通道：UIA（异常一律降级记录，绝不向外抛异常）
  if AReq.PreferUia and (FUiaBackend <> nil) then
  begin
    Result.UiaAttempted := True;
    LUiaOutcome := rboUnavailable;
    LUiaSource := rbsNone;
    LUiaText := '';
    LUiaErr := '';
    try
      if FUiaBackend.TryRead(AReq, LUiaOutcome, LUiaSource, LUiaText, LUiaErr) then
      begin
        if LUiaOutcome = rboOk then
        begin
          if Trim(LUiaText) <> '' then
          begin
            Result.Outcome := rboOk;
            Result.Source := LUiaSource;
            Result.Text := LUiaText;
            Result.NormalizedText := TDesktopOcrPreprocess.NormalizeCjkSpaces(LUiaText);
          end
          else
          begin
            Result.Outcome := rboEmpty;
            Result.Source := LUiaSource;
          end;
          Exit;
        end
        else if LUiaOutcome = rboEmpty then
        begin
          Result.Outcome := rboEmpty;
          Result.Source := LUiaSource;
          Exit;
        end;
      end;
    except
      on E: Exception do
        LUiaErr := E.Message;
    end;
    if LUiaErr <> '' then
      Result.ErrorMessage := LUiaErr;
  end;

  // 第二通道：本地 WinRT OCR（严禁回退 LLM；所有采集/识别异常一律收口 rboUnavailable）
  if not AReq.AllowOcrFallback then
    Exit;
  if AReq.RegionScreenPx.IsEmpty then
  begin
    if Result.ErrorMessage = '' then
      Result.ErrorMessage := 'readback ocr region empty';
    Exit;
  end;
  try
    LOcr := ResolveOcrProvider;
    if (LOcr = nil) or (not LOcr.IsAvailable) then
    begin
      if Result.ErrorMessage = '' then
        Result.ErrorMessage := 'readback winrt ocr unavailable';
      Exit;
    end;
    Result.OcrAttempted := True;
    LBuf := CaptureRegion(AReq.RegionScreenPx);
    if not LBuf.IsValid then
    begin
      Result.ErrorMessage := 'readback screenshot capture failed';
      Exit;
    end;
    try
      LOcrRes := LOcr.RecognizePixelBuffer(LBuf,
        AReq.AutoUpscaleSmallRoi, AReq.InvertRetryOnEmpty);
    finally
      LBuf.Release;
    end;
  except
    on E: Exception do
    begin
      Result.Outcome := rboUnavailable;
      Result.Source := rbsNone;
      Result.ErrorMessage := E.Message;
      Exit;
    end;
  end;
  case LOcrRes.Outcome of
    ocrOk:
      begin
        if Trim(LOcrRes.Text) <> '' then
        begin
          Result.Outcome := rboOk;
          Result.Source := rbsWinRtOcr;
          Result.Text := LOcrRes.Text;
          if LOcrRes.NormalizedText <> '' then
            Result.NormalizedText := LOcrRes.NormalizedText
          else
            Result.NormalizedText := TDesktopOcrPreprocess.NormalizeCjkSpaces(LOcrRes.Text);
        end
        else
        begin
          Result.Outcome := rboEmpty;
          Result.Source := rbsWinRtOcr;
        end;
      end;
    ocrEmptyText:
      begin
        Result.Outcome := rboEmpty;
        Result.Source := rbsWinRtOcr;
      end;
  else
    Result.Outcome := rboUnavailable;
    Result.Source := rbsNone;
    if LOcrRes.ErrorMessage <> '' then
      Result.ErrorMessage := LOcrRes.ErrorMessage
    else
      Result.ErrorMessage := 'readback winrt ocr failed';
  end;
end;

end.

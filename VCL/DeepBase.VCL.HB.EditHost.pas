{ ============================================================================
  DeepBase.VCL.HB.EditHost - Single Reusable Native EDIT Host w/ IME Guard (v3.1)

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.HB.Inputs.pas:THbEdit（每个输入框
     独立常驻子 HWND 且不具备分层透明交接与 IME 组合态冻结）。
  2. 不复用理由：新外壳每窗只复用 1 个原生 EDIT HWND，在 WS_EX_NOREDIRECTIONBITMAP
     主窗上挂 WS_EX_LAYERED 并按「新层先到、旧层后撤」做零闪空聚焦交接，且严格
     拦截 IME 拼字期禁止移动/隐藏/销毁。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.EditHost.pas（已登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.EditHost;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.Imm,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Vcl.Controls,
  Vcl.StdCtrls,
  Vcl.Graphics,
  DeepBase.HB.VisualDerive,
  DeepBase.VCL.HB.Gpu.Api;

type
  THbEditCommitEvent = procedure(Sender: TObject; const AText: string) of object;
  THbEditStandInProc = reference to procedure(const AText: string; AVisible: Boolean);

  { 单个可复用原生 EDIT 宿主：
    - 聚焦顺序：隐藏态对齐像素/字体(ANTIALIASED_QUALITY)/边距/底色 ->
      alpha=0 显示 -> UpdateWindow 同步首绘 -> alpha=255 -> SetFocus
    - 失焦顺序：取文本并通知底层替身同步重绘提交 -> alpha=0 -> SW_HIDE
    - IME 保护：拼字组合未结束时严禁 Move / Hide / Destroy / 切换宿主槽 }
  THbSingleEditHost = class(TComponent)
  private
    FParent: TWinControl;
    FEditWnd: HWND;
    FEditFont: HFONT;
    FBgBrush: HBRUSH;
    FBgColor: TColor;
    FFgColor: TColor;
    FLayered: Boolean;
    FActiveSlotId: string;
    FTargetRect: TRect;
    FPaddingX: Integer;
    FPaddingY: Integer;
    FDpi: Integer;
    FComposing: Boolean;
    FVisible: Boolean;
    FOldWndProc: Pointer;
    FOnCommit: THbEditCommitEvent;
    FOnTextChanged: THbEditCommitEvent;
    FOnBeforeHideStandIn: THbEditStandInProc;
    FOnWaitCommit: TProc;
    FOnRequestRepaint: TNotifyEvent;
    procedure EnsureHwnd;
    procedure ReleaseGdi;
    procedure UpdateFontAndBrush(const AVisual: THbDerivedVisual);
    procedure SetEditAlpha(AAlpha: Byte);
    function IsImeComposingNow: Boolean;
    class function SubclassWndProc(AWnd: HWND; AMsg: UINT; AWParam: WPARAM;
      ALParam: LPARAM): LRESULT; stdcall; static;
  public
    constructor Create(AOwner: TComponent; AParent: TWinControl; AUseLayered: Boolean); reintroduce;
    destructor Destroy; override;

    procedure ApplyVisual(const AVisual: THbDerivedVisual; ADpi: Integer);
    function HandleCtlColorEdit(ADC: HDC; AChildWnd: HWND): HBRUSH;
    function BeginEdit(const ASlotId: string; const AInitialText: string;
      const ARectPx: TRect; const AVisual: THbDerivedVisual; ADpi: Integer;
      ASelStart: Integer = -1; ASelEnd: Integer = -1): Boolean;
    function EndEdit(ACommit: Boolean): Boolean;
    procedure UpdateBoundsIfSafe(const ARectPx: TRect; ADpi: Integer);
    function CurrentText: string;

    property EditHandle: HWND read FEditWnd;
    property ActiveSlotId: string read FActiveSlotId;
    property IsEditing: Boolean read FVisible;
    property IsImeComposing: Boolean read FComposing;
    property OnCommit: THbEditCommitEvent read FOnCommit write FOnCommit;
    property OnTextChanged: THbEditCommitEvent read FOnTextChanged write FOnTextChanged;
    property OnBeforeHideStandIn: THbEditStandInProc read FOnBeforeHideStandIn write FOnBeforeHideStandIn;
    property OnWaitCommit: TProc read FOnWaitCommit write FOnWaitCommit;
    property OnRequestRepaint: TNotifyEvent read FOnRequestRepaint write FOnRequestRepaint;
  end;

implementation

const
  HB_WS_EX_LAYERED = $00080000;
  HB_PROP_HOST = 'DeepBase_HbSingleEditHost';

function ToColorRef(C: TAlphaColor): TColor;
begin
  Result := RGB(TAlphaColorRec(C).R, TAlphaColorRec(C).G, TAlphaColorRec(C).B);
end;

{ THbSingleEditHost }

constructor THbSingleEditHost.Create(AOwner: TComponent; AParent: TWinControl;
  AUseLayered: Boolean);
begin
  inherited Create(AOwner);
  FParent := AParent;
  FLayered := AUseLayered and HbProcessSupportsChildLayeredWindows;
  FDpi := 96;
  FPaddingX := 10;
  FPaddingY := 8;
  FBgColor := RGB(255, 255, 255);
  FFgColor := RGB(29, 29, 31);
end;

destructor THbSingleEditHost.Destroy;
begin
  if (FEditWnd <> 0) and IsWindow(FEditWnd) then
  begin
    if Assigned(FOldWndProc) then
    begin
      SetWindowLongPtrW(FEditWnd, GWLP_WNDPROC, LONG_PTR(FOldWndProc));
      FOldWndProc := nil;
    end;
    RemovePropW(FEditWnd, HB_PROP_HOST);
    DestroyWindow(FEditWnd);
    FEditWnd := 0;
  end;
  ReleaseGdi;
  inherited Destroy;
end;

procedure THbSingleEditHost.ReleaseGdi;
begin
  if FEditFont <> 0 then
  begin
    DeleteObject(FEditFont);
    FEditFont := 0;
  end;
  if FBgBrush <> 0 then
  begin
    DeleteObject(FBgBrush);
    FBgBrush := 0;
  end;
end;

procedure THbSingleEditHost.SetEditAlpha(AAlpha: Byte);
begin
  if (FEditWnd <> 0) and FLayered then
    SetLayeredWindowAttributes(FEditWnd, 0, AAlpha, LWA_ALPHA);
end;

function THbSingleEditHost.IsImeComposingNow: Boolean;
var
  IMC: HIMC;
  Len: LONG;
begin
  if FComposing then
    Exit(True);
  Result := False;
  if FEditWnd = 0 then
    Exit;
  IMC := ImmGetContext(FEditWnd);
  if IMC <> 0 then
  begin
    try
      Len := ImmGetCompositionStringW(IMC, GCS_COMPSTR, nil, 0);
      Result := Len > 0;
    finally
      ImmReleaseContext(FEditWnd, IMC);
    end;
  end;
end;

class function THbSingleEditHost.SubclassWndProc(AWnd: HWND; AMsg: UINT;
  AWParam: WPARAM; ALParam: LPARAM): LRESULT;
var
  Host: THbSingleEditHost;
  PrevProc: Pointer;
  KeyCode: Word;
begin
  Host := THbSingleEditHost(GetPropW(AWnd, HB_PROP_HOST));
  if Host = nil then
    Exit(DefWindowProcW(AWnd, AMsg, AWParam, ALParam));
  PrevProc := Host.FOldWndProc;

  case AMsg of
    WM_IME_STARTCOMPOSITION:
      Host.FComposing := True;
    WM_IME_ENDCOMPOSITION:
      Host.FComposing := False;
    WM_KEYDOWN:
      begin
        KeyCode := Word(AWParam);
        if (not Host.FComposing) and (KeyCode = VK_RETURN) then
        begin
          Host.EndEdit(True);
          Exit(0);
        end
        else if (not Host.FComposing) and (KeyCode = VK_ESCAPE) then
        begin
          Host.EndEdit(False);
          Exit(0);
        end;
      end;
    WM_CHAR:
      if (AWParam = VK_RETURN) or (AWParam = VK_ESCAPE) then
        Exit(0);
    WM_NCDESTROY:
      begin
        RemovePropW(AWnd, HB_PROP_HOST);
        Host.FEditWnd := 0;
        Host.FOldWndProc := nil;
        Exit(CallWindowProcW(PrevProc, AWnd, AMsg, AWParam, ALParam));
      end;
    WM_KILLFOCUS:
      begin
        Result := CallWindowProcW(PrevProc, AWnd, AMsg, AWParam, ALParam);
        if Host.FVisible and (not Host.IsImeComposingNow) then
          Host.EndEdit(True);
        Exit;
      end;
  end;

  Result := CallWindowProcW(PrevProc, AWnd, AMsg, AWParam, ALParam);
  if (AMsg = WM_COMMAND) or (AMsg = WM_CHAR) or (AMsg = WM_IME_CHAR) or
     (AMsg = WM_PASTE) or (AMsg = WM_CLEAR) or (AMsg = WM_CUT) then
  begin
    if Assigned(Host.FOnTextChanged) then
      Host.FOnTextChanged(Host, Host.CurrentText);
  end;
end;

procedure THbSingleEditHost.EnsureHwnd;
var
  ExStyle: DWORD;
begin
  if (FEditWnd <> 0) or (FParent = nil) or (not FParent.HandleAllocated) then
    Exit;
  ExStyle := 0;
  if FLayered then
    ExStyle := HB_WS_EX_LAYERED;

  FEditWnd := CreateWindowExW(
    ExStyle,
    'EDIT',
    '',
    WS_CHILD or ES_AUTOHSCROLL or ES_LEFT,
    0, 0, 120, 32,
    FParent.Handle,
    0,
    HInstance,
    nil
  );
  if FEditWnd = 0 then
    Exit;

  SetEditAlpha(0);
  SetPropW(FEditWnd, HB_PROP_HOST, THandle(Self));
  FOldWndProc := Pointer(SetWindowLongPtrW(FEditWnd, GWLP_WNDPROC, LONG_PTR(@SubclassWndProc)));
end;

procedure THbSingleEditHost.UpdateFontAndBrush(const AVisual: THbDerivedVisual);
var
  LF: TLogFontW;
  FontPx, PadXPx, PadYPx: Integer;
begin
  ReleaseGdi;
  FBgColor := ToColorRef(AVisual.S1);
  FFgColor := ToColorRef(AVisual.Ink);
  FBgBrush := CreateSolidBrush(FBgColor);

  FontPx := -MulDiv(Round(AVisual.BodyFontDip), FDpi, 96);
  FillChar(LF, SizeOf(LF), 0);
  LF.lfHeight := FontPx;
  LF.lfWeight := FW_NORMAL;
  LF.lfCharSet := DEFAULT_CHARSET;
  // 与 Skia 灰阶抗锯齿保持一致，禁止 ClearType 引发切换重影与彩边
  LF.lfQuality := ANTIALIASED_QUALITY;
  // 输入框与替身图统一使用 Microsoft YaHei UI，杜绝 GDI 内存西文字体中文回退方块
  StrPLCopy(LF.lfFaceName, 'Microsoft YaHei UI', LF_FACESIZE - 1);
  FEditFont := CreateFontIndirectW(LF);

  if FEditWnd <> 0 then
  begin
    SendMessageW(FEditWnd, WM_SETFONT, WPARAM(FEditFont), 0);
    PadXPx := MulDiv(FPaddingX, FDpi, 96);
    PadYPx := MulDiv(FPaddingY, FDpi, 96);
    SendMessageW(FEditWnd, EM_SETMARGINS, EC_LEFTMARGIN or EC_RIGHTMARGIN,
      MAKELPARAM(PadXPx, PadXPx));
    if PadYPx > 0 then
      InvalidateRect(FEditWnd, nil, True);
  end;
end;

procedure THbSingleEditHost.ApplyVisual(const AVisual: THbDerivedVisual; ADpi: Integer);
begin
  if ADpi > 0 then
    FDpi := ADpi;
  UpdateFontAndBrush(AVisual);
  if (FEditWnd <> 0) and FVisible then
    InvalidateRect(FEditWnd, nil, True);
end;

function THbSingleEditHost.HandleCtlColorEdit(ADC: HDC; AChildWnd: HWND): HBRUSH;
begin
  if (FEditWnd <> 0) and (AChildWnd = FEditWnd) then
  begin
    SetBkColor(ADC, FBgColor);
    SetTextColor(ADC, FFgColor);
    Result := FBgBrush;
  end
  else
    Result := 0;
end;

function THbSingleEditHost.CurrentText: string;
var
  Len: Integer;
begin
  Result := '';
  if FEditWnd = 0 then
    Exit;
  Len := GetWindowTextLengthW(FEditWnd);
  if Len > 0 then
  begin
    SetLength(Result, Len);
    GetWindowTextW(FEditWnd, PWideChar(Result), Len + 1);
  end;
end;

function THbSingleEditHost.BeginEdit(const ASlotId, AInitialText: string;
  const ARectPx: TRect; const AVisual: THbDerivedVisual; ADpi: Integer;
  ASelStart, ASelEnd: Integer): Boolean;
var
  InsetX, InsetY, EditH, TopY: Integer;
begin
  if IsImeComposingNow then
    Exit(False);
  EnsureHwnd;
  if FEditWnd = 0 then
    Exit(False);

  FDpi := Max(96, ADpi);
  FActiveSlotId := ASlotId;
  FTargetRect := ARectPx;
  UpdateFontAndBrush(AVisual);

  // 水平内缩避开超椭圆圆角，垂直居中单行编辑框
  InsetX := Max(MulDiv(10, FDpi, 96), Round(AVisual.RadiusControlDip * 0.3 * FDpi / 96.0));
  EditH := MulDiv(Round(AVisual.BodyFontDip) + 8, FDpi, 96);
  InsetY := Max(0, (ARectPx.Height - EditH) div 2);
  TopY := ARectPx.Top + InsetY;

  SetEditAlpha(0);
  SetWindowTextW(FEditWnd, PWideChar(AInitialText));
  SetWindowPos(FEditWnd, HWND_TOP,
    ARectPx.Left + InsetX, TopY,
    Max(24, ARectPx.Width - InsetX * 2), EditH,
    SWP_NOACTIVATE or SWP_NOREDRAW);
  if (ASelStart >= 0) and (ASelEnd >= ASelStart) then
    SendMessageW(FEditWnd, EM_SETSEL, WPARAM(ASelStart), LPARAM(ASelEnd))
  else
    SendMessageW(FEditWnd, EM_SETSEL, 0, -1);

  // 严格交接序：alpha=0 显示 -> 同步首绘完成 -> alpha=255 -> 获取焦点
  SetWindowPos(FEditWnd, 0, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE or SWP_SHOWWINDOW);
  UpdateWindow(FEditWnd);
  SetEditAlpha(255);
  FVisible := True;
  Winapi.Windows.SetFocus(FEditWnd);
  Result := True;
end;

function THbSingleEditHost.EndEdit(ACommit: Boolean): Boolean;
var
  Txt: string;
begin
  if not FVisible then
    Exit(False);
  if IsImeComposingNow then
    Exit(False);

  Txt := CurrentText;
  // 严格交接序：先通知底层替身同步重烘并上屏，等待 Commit 后再隐藏原生 EDIT
  if Assigned(FOnBeforeHideStandIn) then
    FOnBeforeHideStandIn(Txt, True);
  if Assigned(FOnRequestRepaint) then
    FOnRequestRepaint(Self);
  if Assigned(FOnWaitCommit) then
    FOnWaitCommit();

  // 先标记不可见再隐藏，防止 ShowWindow 触发同步 WM_KILLFOCUS 造成重入
  FVisible := False;
  SetEditAlpha(0);
  ShowWindow(FEditWnd, SW_HIDE);
  if ACommit and Assigned(FOnCommit) then
    FOnCommit(Self, Txt);
  FActiveSlotId := '';
  Result := True;
end;

procedure THbSingleEditHost.UpdateBoundsIfSafe(const ARectPx: TRect; ADpi: Integer);
var
  IMC: HIMC;
  CF: TCompositionForm;
begin
  if (FEditWnd = 0) or (not FVisible) then
    Exit;
  if IsImeComposingNow then
  begin
    // 拼字期禁止移动窗口，只更新输入法候选窗坐标避免漂移
    IMC := ImmGetContext(FEditWnd);
    if IMC <> 0 then
    begin
      try
        FillChar(CF, SizeOf(CF), 0);
        CF.dwStyle := CFS_POINT;
        CF.ptCurrentPos := Point(FPaddingX, FPaddingY);
        ImmSetCompositionWindow(IMC, @CF);
      finally
        ImmReleaseContext(FEditWnd, IMC);
      end;
    end;
    Exit;
  end;
  FDpi := Max(96, ADpi);
  FTargetRect := ARectPx;
  SetWindowPos(FEditWnd, HWND_TOP, ARectPx.Left, ARectPx.Top,
    Max(24, ARectPx.Width), Max(20, ARectPx.Height),
    SWP_NOACTIVATE or SWP_NOZORDER);
end;

end.

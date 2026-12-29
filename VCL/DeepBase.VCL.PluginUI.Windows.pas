{ ============================================================================
  DeepBase.VCL.PluginUI.Windows - Modeless HB Renderers for dbp-ui/1 Protocol

  Extracted from DeepBase.VCL.PluginUI so session/lifecycle orchestration and
  VCL window rendering stay well under the 2000-line unit cap with zero
  circular dependency. Windows communicate back only through IPluginUiWindowHost.
  ============================================================================ }

unit DeepBase.VCL.PluginUI.Windows;

interface

uses
  Winapi.Windows,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  DeepBase.Plugin.UI.Types,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Inputs,
  DeepBase.VCL.HB.Splash;

type
  TPluginUiSessionState = (usOpening, usOpen, usClosing, usClosed);

  IPluginUiSession = interface
    ['{9B62D8E3-4A15-4C79-8E34-1D5F7A29C6E8}']
    function GetPluginID: TGUID;
    function GetPluginName: string;
    function GetLoadEpoch: UInt64;
    function GetSessionId: string;
    function GetCommandId: string;
    function IsCancelled: Boolean;
    procedure Cancel;
    property PluginID: TGUID read GetPluginID;
    property PluginName: string read GetPluginName;
    property LoadEpoch: UInt64 read GetLoadEpoch;
    property SessionId: string read GetSessionId;
    property CommandId: string read GetCommandId;
  end;

  IPluginUiWindowHost = interface
    ['{4C71A9D2-5B38-4E64-9D07-8A2E6F41B3C5}']
    procedure QueueWindowEvent(const ASession: IPluginUiSession; const AEvent: TPluginUiEvent);
    procedure CloseWindowSession(const ASession: IPluginUiSession; ARestoreFocus: Boolean);
    procedure NotifyWindowClosed(const ASession: IPluginUiSession);
    procedure SetFieldDirty(const ASession: IPluginUiSession; const AFieldId: string; ADirty: Boolean);
    function IsFieldDirty(const ASession: IPluginUiSession; const AFieldId: string): Boolean;
    function GetDirtyFieldArray(const ASession: IPluginUiSession): TArray<string>;
  end;

  THbPluginStatusBanner = class(THbCustomControl)
  private
    FTone: TPluginUiTone;
    FText: string;
    procedure SetTone(Value: TPluginUiTone);
    procedure SetText(const Value: string);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    property Tone: TPluginUiTone read FTone write SetTone;
    property Text: string read FText write SetText;
  end;

  TFieldBinding = record
    Spec: TPluginFormField;
    LabelCtrl: TLabel;
    EditCtrl: THbEdit;
    MemoCtrl: TMemo;
    ComboCtrl: THbComboBox;
    CheckCtrl: THbCheckBox;
    ToggleCtrl: THbToggleSwitch;
    BannerCtrl: THbPluginStatusBanner;
    ReadonlyCtrl: TLabel;
  end;

  TPluginFormWindow = class(TForm, IHbSurfaceProvider)
  private
    FWindowHost: IPluginUiWindowHost;
    FSession: IPluginUiSession;
    FSpec: TPluginFormSpec;
    FBindings: TArray<TFieldBinding>;
    FSubmitBtn: THbButton;
    FCancelBtn: THbButton;
    FErrorBanner: THbPluginStatusBanner;
    FDebounceTimer: TTimer;
    FPendingChangedField: string;
    FUpdatingFromPatch: Boolean;
    FSubmittedOrClosing: Boolean;
    procedure BuildUi;
    procedure OnFieldChanged(Sender: TObject);
    procedure OnFieldKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure OnDebounceTimer(Sender: TObject);
    procedure OnSubmitClick(Sender: TObject);
    procedure OnCancelClick(Sender: TObject);
    function CollectValues: TArray<TPluginNameValue>;
    procedure ShowInlineError(const AMessage: string);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure DoClose(var Action: TCloseAction); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor CreatePluginForm(const AWindowHost: IPluginUiWindowHost;
      const ASession: IPluginUiSession; const ASpec: TPluginFormSpec);
    destructor Destroy; override;
    function GetSurfaceColor: TAlphaColor;
    procedure ApplyPatch(const APatch: TPluginUiPatch);
    procedure ApplyError(const AMessage: string);
  end;

  TPluginPickerWindow = class(TForm, IHbSurfaceProvider)
  private
    FWindowHost: IPluginUiWindowHost;
    FSession: IPluginUiSession;
    FSpec: TPluginPickerSpec;
    FAllItems: TArray<TPluginPickerItem>;
    FVisibleItems: TArray<TPluginPickerItem>;
    FSearchEdit: THbEdit;
    FListBox: TListBox;
    FDebounceTimer: TTimer;
    FClosedNotified: Boolean;
    procedure BuildUi;
    procedure RebuildVisibleList(const AQuery: string);
    procedure OnSearchChange(Sender: TObject);
    procedure OnSearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure OnDebounceTimer(Sender: TObject);
    procedure OnListDblClick(Sender: TObject);
    procedure OnListDrawItem(Control: TWinControl; Index: Integer; Rect: TRect;
      State: TOwnerDrawState);
    procedure SelectCurrentItem;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure DoClose(var Action: TCloseAction); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor CreatePluginPicker(const AWindowHost: IPluginUiWindowHost;
      const ASession: IPluginUiSession; const ASpec: TPluginPickerSpec);
    destructor Destroy; override;
    function GetSurfaceColor: TAlphaColor;
    procedure ReplaceItems(const AItems: TArray<TPluginPickerItem>);
  end;

  TPluginDialogWindow = class(TForm, IHbSurfaceProvider)
  private
    FWindowHost: IPluginUiWindowHost;
    FSession: IPluginUiSession;
    FSpec: TPluginDialogSpec;
    FClosedNotified: Boolean;
    procedure BuildUi;
    procedure OnConfirmClick(Sender: TObject);
    procedure OnCancelClick(Sender: TObject);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure DoClose(var Action: TCloseAction); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor CreatePluginDialog(const AWindowHost: IPluginUiWindowHost;
      const ASession: IPluginUiSession; const ASpec: TPluginDialogSpec);
    function GetSurfaceColor: TAlphaColor;
  end;

function ToneToSplashSeverity(ATone: TPluginUiTone): THbSplashSeverity;
function ScaleDip(ADip: Integer; APPI: Integer): Integer;

implementation

function ToneToSplashSeverity(ATone: TPluginUiTone): THbSplashSeverity;
begin
  case ATone of
    putSuccess: Result := ssSuccess;
    putWarning: Result := ssWarn;
    putDanger:  Result := ssDanger;
  else
    Result := ssInfo;
  end;
end;

function ScaleDip(ADip: Integer; APPI: Integer): Integer;
begin
  if APPI <= 0 then
    APPI := 96;
  Result := MulDiv(ADip, APPI, 96);
end;

{ THbPluginStatusBanner }

constructor THbPluginStatusBanner.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTone := putNeutral;
  FText := '';
  Height := 34;
end;

procedure THbPluginStatusBanner.SetTone(Value: TPluginUiTone);
begin
  if FTone <> Value then
  begin
    FTone := Value;
    Invalidate;
  end;
end;

procedure THbPluginStatusBanner.SetText(const Value: string);
begin
  if FText <> Value then
  begin
    FText := Value;
    Invalidate;
  end;
end;

procedure THbPluginStatusBanner.Paint;
var
  LTokens: THbTokens;
  LScope: THbPaintScope;
  LRect, LTextRect: TGPRectF;
  LAccent, LBg, LBorder, LInk: TAlphaColor;
  LBrush: TGPSolidBrush;
  LFont: TGPFont;
  LFontFam: TGPFontFamily;
  LPath: TGPGraphicsPath;
  LPen: TGPPen;
begin
  LTokens := THbTheme.Tokens;
  case FTone of
    putSuccess: LAccent := LTokens.Success;
    putWarning: LAccent := LTokens.Warning;
    putDanger:  LAccent := LTokens.Danger;
    putInfo:    LAccent := LTokens.Primary;
  else
    LAccent := LTokens.InkMuted;
  end;

  LBg := BlendAlphaColor(LAccent, LTokens.Surface, 0.14);
  LBorder := BlendAlphaColor(LAccent, LTokens.Border, 0.45);
  LInk := HbEnsureContrastColor(LAccent, LBg, LTokens.Ink, 4.5);

  LScope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    EraseBackground(LScope.Graphics);
    LRect := MakeRect(0.5, 0.5, Width - 1.0, Height - 1.0);
    LPath := HbCreateRoundRectPath(LRect, 8.0);
    try
      LBrush := THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LBg));
      LScope.Graphics.FillPath(LBrush, LPath);
      LPen := THbGdiPlusScratchpad.Pen(HbColorToARGB(LBorder), 1.0);
      LScope.Graphics.DrawPath(LPen, LPath);
    finally
      LPath.Free;
    end;

    if FText <> '' then
    begin
      LFontFam := GetCachedFontFamily(LTokens.FontFamily);
      LFont := TGPFont.Create(LFontFam, 9.5, FontStyleRegular, UnitPoint);
      try
        LTextRect := MakeRect(12.0, 2.0, Max(10.0, Width - 24.0), Max(10.0, Height - 4.0));
        LBrush := THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LInk));
        LScope.Graphics.DrawString(FText, -1, LFont, LTextRect,
          THbGdiPlusScratchpad.StringFormatNear, LBrush);
      finally
        LFont.Free;
      end;
    end;
  finally
    LScope.EndPaint;
  end;
end;

{ TPluginFormWindow }

constructor TPluginFormWindow.CreatePluginForm(const AWindowHost: IPluginUiWindowHost;
  const ASession: IPluginUiSession; const ASpec: TPluginFormSpec);
begin
  inherited CreateNew(nil);
  FWindowHost := AWindowHost;
  FSession := ASession;
  FSpec := ASpec;
  FUpdatingFromPatch := False;
  FSubmittedOrClosing := False;

  FDebounceTimer := TTimer.Create(Self);
  FDebounceTimer.Enabled := False;
  FDebounceTimer.Interval := ClampDebounceMs(FSpec.DebounceMs);
  FDebounceTimer.OnTimer := OnDebounceTimer;

  BuildUi;
end;

destructor TPluginFormWindow.Destroy;
begin
  if Assigned(FDebounceTimer) then
    FDebounceTimer.Enabled := False;
  FWindowHost := nil;
  inherited Destroy;
end;

procedure TPluginFormWindow.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  if FSpec.TopMost then
    Params.ExStyle := Params.ExStyle or WS_EX_TOPMOST;
end;

procedure TPluginFormWindow.BuildUi;
var
  LTokens: THbTokens;
  LPPI, LPad, LY, LWidth, LFieldH, I: Integer;
  LHeader, LSubLbl: TLabel;
  LField: TPluginFormField;
  LBind: TFieldBinding;
  LOpt: string;
  LFocusCtrl: TWinControl;
begin
  LTokens := THbTheme.Tokens;
  LPPI := HbGetDpiForWindow(Handle);
  if LPPI < 96 then
    LPPI := CurrentPPI;
  if LPPI < 96 then
    LPPI := 96;

  BorderStyle := bsDialog;
  Position := poScreenCenter;
  KeyPreview := True;
  StyleElements := [];
  Color := AlphaColorToColor(LTokens.Surface);
  Font.Name := LTokens.FontFamily;
  Font.Size := 10;
  Font.Color := AlphaColorToColor(LTokens.Ink);

  if FSpec.Title <> '' then
    Caption := Format('[插件] %s — %s', [FSession.PluginName, FSpec.Title])
  else
    Caption := Format('[插件] %s', [FSession.PluginName]);

  LWidth := ScaleDip(460, LPPI);
  LPad := ScaleDip(18, LPPI);
  ClientWidth := LWidth;
  LY := LPad;

  LHeader := TLabel.Create(Self);
  LHeader.Parent := Self;
  LHeader.StyleElements := [];
  LHeader.Transparent := True;
  LHeader.Left := LPad;
  LHeader.Top := LY;
  LHeader.Font.Name := LTokens.FontFamily;
  LHeader.Font.Size := 11;
  LHeader.Font.Style := [fsBold];
  LHeader.Font.Color := AlphaColorToColor(LTokens.Ink);
  if FSpec.Title <> '' then
    LHeader.Caption := FSpec.Title
  else
    LHeader.Caption := FSession.PluginName;
  Inc(LY, ScaleDip(24, LPPI));

  if FSpec.Subtitle <> '' then
  begin
    LSubLbl := TLabel.Create(Self);
    LSubLbl.Parent := Self;
    LSubLbl.StyleElements := [];
    LSubLbl.Transparent := True;
    LSubLbl.Left := LPad;
    LSubLbl.Top := LY;
    LSubLbl.Font.Name := LTokens.FontFamily;
    LSubLbl.Font.Size := 9;
    LSubLbl.Font.Color := AlphaColorToColor(LTokens.InkMuted);
    LSubLbl.Caption := FSpec.Subtitle;
    Inc(LY, ScaleDip(20, LPPI));
  end;

  Inc(LY, ScaleDip(6, LPPI));
  LFocusCtrl := nil;
  SetLength(FBindings, Length(FSpec.Fields));

  for I := 0 to High(FSpec.Fields) do
  begin
    LField := FSpec.Fields[I];
    LBind := Default(TFieldBinding);
    LBind.Spec := LField;

    if (LField.LabelText <> '') and not (LField.Kind in [pffCheckbox, pffStatusBanner]) then
    begin
      LBind.LabelCtrl := TLabel.Create(Self);
      LBind.LabelCtrl.Parent := Self;
      LBind.LabelCtrl.StyleElements := [];
      LBind.LabelCtrl.Transparent := True;
      LBind.LabelCtrl.Left := LPad;
      LBind.LabelCtrl.Top := LY;
      LBind.LabelCtrl.Font.Name := LTokens.FontFamily;
      LBind.LabelCtrl.Font.Size := 9;
      LBind.LabelCtrl.Font.Color := AlphaColorToColor(LTokens.InkMuted);
      LBind.LabelCtrl.Caption := LField.LabelText;
      LBind.LabelCtrl.Visible := LField.Visible;
      Inc(LY, ScaleDip(20, LPPI));
    end;

    case LField.Kind of
      pffText:
        begin
          LFieldH := ScaleDip(34, LPPI);
          LBind.EditCtrl := THbEdit.Create(Self);
          LBind.EditCtrl.Parent := Self;
          LBind.EditCtrl.SetBounds(LPad, LY, LWidth - LPad * 2, LFieldH);
          LBind.EditCtrl.Text := LField.Value;
          LBind.EditCtrl.PlaceholderText := LField.Placeholder;
          LBind.EditCtrl.Enabled := LField.Enabled;
          LBind.EditCtrl.Visible := LField.Visible;
          LBind.EditCtrl.Tag := I;
          if LField.MaxLength > 0 then
            LBind.EditCtrl.InnerEdit.MaxLength := LField.MaxLength;
          LBind.EditCtrl.OnChange := OnFieldChanged;
          LBind.EditCtrl.OnKeyDown := OnFieldKeyDown;
          if LField.Autofocus and (LFocusCtrl = nil) then
            LFocusCtrl := LBind.EditCtrl.InnerEdit;
          Inc(LY, LFieldH + ScaleDip(10, LPPI));
        end;
      pffMultiline:
        begin
          LFieldH := ScaleDip(82, LPPI);
          LBind.MemoCtrl := TMemo.Create(Self);
          LBind.MemoCtrl.Parent := Self;
          LBind.MemoCtrl.SetBounds(LPad, LY, LWidth - LPad * 2, LFieldH);
          LBind.MemoCtrl.Text := LField.Value;
          LBind.MemoCtrl.Enabled := LField.Enabled;
          LBind.MemoCtrl.Visible := LField.Visible;
          LBind.MemoCtrl.Color := AlphaColorToColor(LTokens.SurfaceAlt);
          LBind.MemoCtrl.Font.Name := LTokens.FontFamily;
          LBind.MemoCtrl.Font.Color := AlphaColorToColor(LTokens.Ink);
          LBind.MemoCtrl.Tag := I;
          LBind.MemoCtrl.OnChange := OnFieldChanged;
          if LField.Autofocus and (LFocusCtrl = nil) then
            LFocusCtrl := LBind.MemoCtrl;
          Inc(LY, LFieldH + ScaleDip(10, LPPI));
        end;
      pffSelect:
        begin
          LFieldH := ScaleDip(34, LPPI);
          LBind.ComboCtrl := THbComboBox.Create(Self);
          LBind.ComboCtrl.Parent := Self;
          LBind.ComboCtrl.SetBounds(LPad, LY, LWidth - LPad * 2, LFieldH);
          LBind.ComboCtrl.PlaceholderText := LField.Placeholder;
          for LOpt in LField.Options do
            LBind.ComboCtrl.AddItem(LOpt);
          if LField.Value <> '' then
            LBind.ComboCtrl.Text := LField.Value;
          LBind.ComboCtrl.Enabled := LField.Enabled;
          LBind.ComboCtrl.Visible := LField.Visible;
          LBind.ComboCtrl.Tag := I;
          LBind.ComboCtrl.OnChange := OnFieldChanged;
          Inc(LY, LFieldH + ScaleDip(10, LPPI));
        end;
      pffCheckbox:
        begin
          LFieldH := ScaleDip(26, LPPI);
          LBind.CheckCtrl := THbCheckBox.Create(Self);
          LBind.CheckCtrl.Parent := Self;
          LBind.CheckCtrl.SetBounds(LPad, LY, LWidth - LPad * 2, LFieldH);
          LBind.CheckCtrl.Caption := LField.LabelText;
          LBind.CheckCtrl.Checked := SameText(LField.Value, 'true') or (LField.Value = '1');
          LBind.CheckCtrl.Enabled := LField.Enabled;
          LBind.CheckCtrl.Visible := LField.Visible;
          LBind.CheckCtrl.Tag := I;
          LBind.CheckCtrl.OnChange := OnFieldChanged;
          Inc(LY, LFieldH + ScaleDip(10, LPPI));
        end;
      pffToggle:
        begin
          LFieldH := ScaleDip(28, LPPI);
          LBind.ToggleCtrl := THbToggleSwitch.Create(Self);
          LBind.ToggleCtrl.Parent := Self;
          LBind.ToggleCtrl.SetBounds(LPad, LY, ScaleDip(88, LPPI), LFieldH);
          LBind.ToggleCtrl.Checked := SameText(LField.Value, 'true') or (LField.Value = '1');
          LBind.ToggleCtrl.Enabled := LField.Enabled;
          LBind.ToggleCtrl.Visible := LField.Visible;
          LBind.ToggleCtrl.Tag := I;
          LBind.ToggleCtrl.OnChange := OnFieldChanged;
          Inc(LY, LFieldH + ScaleDip(10, LPPI));
        end;
      pffStatusBanner:
        begin
          LFieldH := ScaleDip(36, LPPI);
          LBind.BannerCtrl := THbPluginStatusBanner.Create(Self);
          LBind.BannerCtrl.Parent := Self;
          LBind.BannerCtrl.SetBounds(LPad, LY, LWidth - LPad * 2, LFieldH);
          LBind.BannerCtrl.Tone := LField.Tone;
          LBind.BannerCtrl.Text := LField.Value;
          LBind.BannerCtrl.Visible := LField.Visible;
          Inc(LY, LFieldH + ScaleDip(10, LPPI));
        end;
      pffReadonlyText:
        begin
          LBind.ReadonlyCtrl := TLabel.Create(Self);
          LBind.ReadonlyCtrl.Parent := Self;
          LBind.ReadonlyCtrl.Left := LPad;
          LBind.ReadonlyCtrl.Top := LY;
          LBind.ReadonlyCtrl.WordWrap := True;
          LBind.ReadonlyCtrl.Width := LWidth - LPad * 2;
          LBind.ReadonlyCtrl.Font.Name := LTokens.FontFamily;
          LBind.ReadonlyCtrl.Font.Color := AlphaColorToColor(LTokens.InkMuted);
          LBind.ReadonlyCtrl.Caption := LField.Value;
          LBind.ReadonlyCtrl.Visible := LField.Visible;
          Inc(LY, ScaleDip(24, LPPI));
        end;
    end;

    FBindings[I] := LBind;
  end;

  FErrorBanner := THbPluginStatusBanner.Create(Self);
  FErrorBanner.Parent := Self;
  FErrorBanner.SetBounds(LPad, LY, LWidth - LPad * 2, ScaleDip(32, LPPI));
  FErrorBanner.Tone := putDanger;
  FErrorBanner.Visible := False;

  Inc(LY, ScaleDip(8, LPPI));

  FSubmitBtn := THbButton.Create(Self);
  FSubmitBtn.Parent := Self;
  FSubmitBtn.Kind := bkPrimary;
  FSubmitBtn.Caption := FSpec.SubmitText;
  FSubmitBtn.Enabled := FSpec.SubmitEnabled;
  FSubmitBtn.SetBounds(LWidth - LPad - ScaleDip(116, LPPI), LY, ScaleDip(116, LPPI), ScaleDip(34, LPPI));
  FSubmitBtn.OnClick := OnSubmitClick;

  FCancelBtn := THbButton.Create(Self);
  FCancelBtn.Parent := Self;
  FCancelBtn.Kind := bkGhost;
  FCancelBtn.Caption := FSpec.CancelText;
  FCancelBtn.SetBounds(FSubmitBtn.Left - ScaleDip(96, LPPI), LY, ScaleDip(88, LPPI), ScaleDip(34, LPPI));
  FCancelBtn.OnClick := OnCancelClick;

  ClientHeight := LY + ScaleDip(34, LPPI) + LPad;
  HbApplyWindowChrome(Handle, LTokens);

  if LFocusCtrl <> nil then
    ActiveControl := LFocusCtrl;
end;

function TPluginFormWindow.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

function TPluginFormWindow.CollectValues: TArray<TPluginNameValue>;
var
  I, N: Integer;
  LV: string;
begin
  SetLength(Result, 0);
  N := 0;
  for I := 0 to High(FBindings) do
  begin
    if FBindings[I].Spec.Kind in [pffStatusBanner, pffReadonlyText] then
      Continue;
    LV := '';
    case FBindings[I].Spec.Kind of
      pffText:      if FBindings[I].EditCtrl <> nil then LV := FBindings[I].EditCtrl.Text;
      pffMultiline: if FBindings[I].MemoCtrl <> nil then LV := FBindings[I].MemoCtrl.Text;
      pffSelect:    if FBindings[I].ComboCtrl <> nil then LV := FBindings[I].ComboCtrl.Text;
      pffCheckbox:  if FBindings[I].CheckCtrl <> nil then LV := LowerCase(BoolToStr(FBindings[I].CheckCtrl.Checked, True));
      pffToggle:    if FBindings[I].ToggleCtrl <> nil then LV := LowerCase(BoolToStr(FBindings[I].ToggleCtrl.Checked, True));
    end;
    SetLength(Result, N + 1);
    Result[N].Name := FBindings[I].Spec.Id;
    Result[N].Value := LV;
    Inc(N);
  end;
end;

procedure TPluginFormWindow.OnFieldChanged(Sender: TObject);
var
  LIdx: Integer;
  LVal: string;
begin
  if FUpdatingFromPatch or FSubmittedOrClosing or FSession.IsCancelled then
    Exit;
  if not (Sender is TComponent) then
    Exit;
  LIdx := TComponent(Sender).Tag;
  if (LIdx < 0) or (LIdx > High(FBindings)) then
    Exit;

  LVal := '';
  if FBindings[LIdx].EditCtrl <> nil then
    LVal := FBindings[LIdx].EditCtrl.Text;

  if FWindowHost <> nil then
    FWindowHost.SetFieldDirty(FSession, FBindings[LIdx].Spec.Id, Trim(LVal) <> '');

  if FErrorBanner.Visible then
    FErrorBanner.Visible := False;

  if FBindings[LIdx].Spec.OnChange then
  begin
    FPendingChangedField := FBindings[LIdx].Spec.Id;
    FDebounceTimer.Enabled := False;
    FDebounceTimer.Enabled := True;
  end;
end;

procedure TPluginFormWindow.OnFieldKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (Shift = []) then
  begin
    Key := 0;
    OnSubmitClick(Sender);
  end
  else if Key = VK_ESCAPE then
  begin
    Key := 0;
    OnCancelClick(Sender);
  end;
end;

procedure TPluginFormWindow.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if (Key = VK_ESCAPE) and (Shift = []) then
  begin
    Key := 0;
    OnCancelClick(Self);
  end
  else if (Key = VK_RETURN) and (Shift = []) and not (ActiveControl is TMemo) then
  begin
    Key := 0;
    OnSubmitClick(Self);
  end;
end;

procedure TPluginFormWindow.OnDebounceTimer(Sender: TObject);
var
  LEvt: TPluginUiEvent;
begin
  FDebounceTimer.Enabled := False;
  if FSubmittedOrClosing or FSession.IsCancelled or (FWindowHost = nil) then
    Exit;

  LEvt := Default(TPluginUiEvent);
  LEvt.SessionId := FSession.SessionId;
  LEvt.CommandId := FSession.CommandId;
  LEvt.EventType := 'change';
  LEvt.ChangedField := FPendingChangedField;
  LEvt.Values := CollectValues;
  LEvt.DirtyFields := FWindowHost.GetDirtyFieldArray(FSession);
  FWindowHost.QueueWindowEvent(FSession, LEvt);
end;

procedure TPluginFormWindow.OnSubmitClick(Sender: TObject);
var
  LEvt: TPluginUiEvent;
begin
  if FSubmittedOrClosing or FSession.IsCancelled or (FWindowHost = nil) then
    Exit;
  if not FSubmitBtn.Enabled then
    Exit;

  FDebounceTimer.Enabled := False;
  FSubmitBtn.Enabled := False;

  LEvt := Default(TPluginUiEvent);
  LEvt.SessionId := FSession.SessionId;
  LEvt.CommandId := FSession.CommandId;
  LEvt.EventType := 'submit';
  LEvt.Values := CollectValues;
  LEvt.DirtyFields := FWindowHost.GetDirtyFieldArray(FSession);
  FWindowHost.QueueWindowEvent(FSession, LEvt);
end;

procedure TPluginFormWindow.OnCancelClick(Sender: TObject);
begin
  if FSubmittedOrClosing then
    Exit;
  FSubmittedOrClosing := True;
  FDebounceTimer.Enabled := False;
  FSession.Cancel;
  if FWindowHost <> nil then
    FWindowHost.CloseWindowSession(FSession, True);
end;

procedure TPluginFormWindow.DoClose(var Action: TCloseAction);
begin
  Action := caFree;
  FDebounceTimer.Enabled := False;
  if not FSubmittedOrClosing then
  begin
    FSubmittedOrClosing := True;
    FSession.Cancel;
    if FWindowHost <> nil then
      FWindowHost.NotifyWindowClosed(FSession);
  end;
  inherited DoClose(Action);
end;

procedure TPluginFormWindow.ShowInlineError(const AMessage: string);
begin
  FErrorBanner.Text := AMessage;
  FErrorBanner.Tone := putDanger;
  FErrorBanner.Visible := AMessage <> '';
end;

procedure TPluginFormWindow.ApplyError(const AMessage: string);
begin
  FSubmitBtn.Enabled := True;
  ShowInlineError(AMessage);
end;

procedure TPluginFormWindow.ApplyPatch(const APatch: TPluginUiPatch);
var
  LFP: TPluginFieldPatch;
  I: Integer;
  LAllowWrite: Boolean;
  LOpt: string;
begin
  if FSubmittedOrClosing then
    Exit;
  FUpdatingFromPatch := True;
  try
    if APatch.HasSubmitEnabled then
      FSubmitBtn.Enabled := APatch.SubmitEnabled
    else
      FSubmitBtn.Enabled := True;
    if APatch.HasSubmitText then
      FSubmitBtn.Caption := APatch.SubmitText;

    for LFP in APatch.Fields do
    begin
      for I := 0 to High(FBindings) do
      begin
        if not SameText(FBindings[I].Spec.Id, LFP.Id) then
          Continue;

        LAllowWrite := (FWindowHost = nil) or
          (not FWindowHost.IsFieldDirty(FSession, LFP.Id)) or
          FBindings[I].Spec.AllowAutoOverride;

        case FBindings[I].Spec.Kind of
          pffText:
            begin
              if LFP.HasValue and LAllowWrite and (FBindings[I].EditCtrl <> nil) then
                FBindings[I].EditCtrl.Text := LFP.Value;
              if LFP.HasEnabled and (FBindings[I].EditCtrl <> nil) then
                FBindings[I].EditCtrl.Enabled := LFP.Enabled;
              if LFP.HasVisible and (FBindings[I].EditCtrl <> nil) then
                FBindings[I].EditCtrl.Visible := LFP.Visible;
            end;
          pffMultiline:
            begin
              if LFP.HasValue and LAllowWrite and (FBindings[I].MemoCtrl <> nil) then
                FBindings[I].MemoCtrl.Text := LFP.Value;
              if LFP.HasEnabled and (FBindings[I].MemoCtrl <> nil) then
                FBindings[I].MemoCtrl.Enabled := LFP.Enabled;
            end;
          pffSelect:
            begin
              if LFP.HasOptions and (FBindings[I].ComboCtrl <> nil) then
              begin
                FBindings[I].ComboCtrl.Clear;
                for LOpt in LFP.Options do
                  FBindings[I].ComboCtrl.AddItem(LOpt);
              end;
              if LFP.HasValue and LAllowWrite and (FBindings[I].ComboCtrl <> nil) then
                FBindings[I].ComboCtrl.Text := LFP.Value;
            end;
          pffCheckbox:
            if LFP.HasValue and LAllowWrite and (FBindings[I].CheckCtrl <> nil) then
              FBindings[I].CheckCtrl.Checked := SameText(LFP.Value, 'true') or (LFP.Value = '1');
          pffToggle:
            if LFP.HasValue and LAllowWrite and (FBindings[I].ToggleCtrl <> nil) then
              FBindings[I].ToggleCtrl.Checked := SameText(LFP.Value, 'true') or (LFP.Value = '1');
          pffStatusBanner:
            if FBindings[I].BannerCtrl <> nil then
            begin
              if LFP.HasTone then
                FBindings[I].BannerCtrl.Tone := LFP.Tone;
              if LFP.HasText then
                FBindings[I].BannerCtrl.Text := LFP.Text
              else if LFP.HasValue then
                FBindings[I].BannerCtrl.Text := LFP.Value;
              if LFP.HasVisible then
                FBindings[I].BannerCtrl.Visible := LFP.Visible;
            end;
          pffReadonlyText:
            if FBindings[I].ReadonlyCtrl <> nil then
            begin
              if LFP.HasText then
                FBindings[I].ReadonlyCtrl.Caption := LFP.Text
              else if LFP.HasValue then
                FBindings[I].ReadonlyCtrl.Caption := LFP.Value;
            end;
        end;
        Break;
      end;
    end;
  finally
    FUpdatingFromPatch := False;
  end;
end;

{ TPluginPickerWindow }

constructor TPluginPickerWindow.CreatePluginPicker(const AWindowHost: IPluginUiWindowHost;
  const ASession: IPluginUiSession; const ASpec: TPluginPickerSpec);
begin
  inherited CreateNew(nil);
  FWindowHost := AWindowHost;
  FSession := ASession;
  FSpec := ASpec;
  FAllItems := Copy(ASpec.Items);
  FClosedNotified := False;

  FDebounceTimer := TTimer.Create(Self);
  FDebounceTimer.Enabled := False;
  FDebounceTimer.Interval := ClampDebounceMs(FSpec.DebounceMs);
  FDebounceTimer.OnTimer := OnDebounceTimer;

  BuildUi;
  RebuildVisibleList('');
end;

destructor TPluginPickerWindow.Destroy;
begin
  if Assigned(FDebounceTimer) then
    FDebounceTimer.Enabled := False;
  FWindowHost := nil;
  inherited Destroy;
end;

procedure TPluginPickerWindow.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  if FSpec.TopMost then
    Params.ExStyle := Params.ExStyle or WS_EX_TOPMOST;
end;

procedure TPluginPickerWindow.BuildUi;
var
  LTokens: THbTokens;
  LPPI, LPad, LWidth: Integer;
begin
  LTokens := THbTheme.Tokens;
  LPPI := HbGetDpiForWindow(Handle);
  if LPPI < 96 then
    LPPI := 96;

  BorderStyle := bsDialog;
  Position := poScreenCenter;
  KeyPreview := True;
  StyleElements := [];
  Color := AlphaColorToColor(LTokens.Surface);
  Font.Name := LTokens.FontFamily;
  Font.Size := 10;
  Font.Color := AlphaColorToColor(LTokens.Ink);
  Caption := Format('[插件] %s — %s', [FSession.PluginName, FSpec.Title]);

  LWidth := ScaleDip(520, LPPI);
  LPad := ScaleDip(14, LPPI);
  ClientWidth := LWidth;
  ClientHeight := ScaleDip(380, LPPI);

  FSearchEdit := THbEdit.Create(Self);
  FSearchEdit.Parent := Self;
  FSearchEdit.SetBounds(LPad, LPad, LWidth - LPad * 2, ScaleDip(36, LPPI));
  FSearchEdit.PlaceholderText := FSpec.Placeholder;
  FSearchEdit.OnChange := OnSearchChange;
  FSearchEdit.OnKeyDown := OnSearchKeyDown;

  FListBox := TListBox.Create(Self);
  FListBox.Parent := Self;
  FListBox.SetBounds(LPad, FSearchEdit.Top + FSearchEdit.Height + ScaleDip(10, LPPI),
    LWidth - LPad * 2, ClientHeight - (FSearchEdit.Top + FSearchEdit.Height + LPad * 2));
  FListBox.Style := lbOwnerDrawFixed;
  FListBox.ItemHeight := ScaleDip(44, LPPI);
  FListBox.BorderStyle := bsNone;
  FListBox.Color := AlphaColorToColor(LTokens.SurfaceAlt);
  FListBox.OnDrawItem := OnListDrawItem;
  FListBox.OnDblClick := OnListDblClick;

  HbApplyWindowChrome(Handle, LTokens);
  ActiveControl := FSearchEdit.InnerEdit;
end;

function TPluginPickerWindow.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

procedure TPluginPickerWindow.RebuildVisibleList(const AQuery: string);
var
  LQ: string;
  LItem: TPluginPickerItem;
  N: Integer;
begin
  LQ := LowerCase(Trim(AQuery));
  SetLength(FVisibleItems, 0);
  N := 0;
  FListBox.Items.BeginUpdate;
  try
    FListBox.Items.Clear;
    for LItem in FAllItems do
    begin
      if (LQ = '') or
         (Pos(LQ, LowerCase(LItem.Title)) > 0) or
         (Pos(LQ, LowerCase(LItem.Subtitle)) > 0) or
         (Pos(LQ, LowerCase(LItem.Badge)) > 0) then
      begin
        SetLength(FVisibleItems, N + 1);
        FVisibleItems[N] := LItem;
        FListBox.Items.Add(LItem.Title);
        Inc(N);
      end;
    end;
    if FListBox.Items.Count > 0 then
      FListBox.ItemIndex := 0;
  finally
    FListBox.Items.EndUpdate;
  end;
end;

procedure TPluginPickerWindow.ReplaceItems(const AItems: TArray<TPluginPickerItem>);
begin
  FAllItems := Copy(AItems);
  RebuildVisibleList('');
end;

procedure TPluginPickerWindow.OnSearchChange(Sender: TObject);
begin
  if FSpec.LiveSearch then
  begin
    FDebounceTimer.Enabled := False;
    FDebounceTimer.Enabled := True;
  end
  else
    RebuildVisibleList(FSearchEdit.Text);
end;

procedure TPluginPickerWindow.OnDebounceTimer(Sender: TObject);
var
  LEvt: TPluginUiEvent;
begin
  FDebounceTimer.Enabled := False;
  if FSession.IsCancelled or (FWindowHost = nil) then
    Exit;
  LEvt := Default(TPluginUiEvent);
  LEvt.SessionId := FSession.SessionId;
  LEvt.CommandId := FSession.CommandId;
  LEvt.EventType := 'search';
  LEvt.SearchQuery := FSearchEdit.Text;
  FWindowHost.QueueWindowEvent(FSession, LEvt);
end;

procedure TPluginPickerWindow.OnSearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_DOWN then
  begin
    Key := 0;
    if (FListBox.Items.Count > 0) and (FListBox.ItemIndex < FListBox.Items.Count - 1) then
      FListBox.ItemIndex := FListBox.ItemIndex + 1;
  end
  else if Key = VK_UP then
  begin
    Key := 0;
    if FListBox.ItemIndex > 0 then
      FListBox.ItemIndex := FListBox.ItemIndex - 1;
  end
  else if Key = VK_RETURN then
  begin
    Key := 0;
    SelectCurrentItem;
  end
  else if Key = VK_ESCAPE then
  begin
    Key := 0;
    FClosedNotified := True;
    FSession.Cancel;
    if FWindowHost <> nil then
      FWindowHost.CloseWindowSession(FSession, True);
  end;
end;

procedure TPluginPickerWindow.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    FClosedNotified := True;
    FSession.Cancel;
    if FWindowHost <> nil then
      FWindowHost.CloseWindowSession(FSession, True);
  end
  else if Key = VK_RETURN then
  begin
    Key := 0;
    SelectCurrentItem;
  end;
end;

procedure TPluginPickerWindow.OnListDblClick(Sender: TObject);
begin
  SelectCurrentItem;
end;

procedure TPluginPickerWindow.SelectCurrentItem;
var
  LEvt: TPluginUiEvent;
  LIdx: Integer;
begin
  LIdx := FListBox.ItemIndex;
  if (LIdx < 0) or (LIdx > High(FVisibleItems)) or FSession.IsCancelled or (FWindowHost = nil) then
    Exit;
  LEvt := Default(TPluginUiEvent);
  LEvt.SessionId := FSession.SessionId;
  LEvt.CommandId := FSession.CommandId;
  LEvt.EventType := 'select';
  LEvt.SelectedItemId := FVisibleItems[LIdx].Id;
  FWindowHost.QueueWindowEvent(FSession, LEvt);
end;

procedure TPluginPickerWindow.OnListDrawItem(Control: TWinControl; Index: Integer;
  Rect: TRect; State: TOwnerDrawState);
var
  LTokens: THbTokens;
  LItem: TPluginPickerItem;
  LBg, LTextCol, LSubCol: TColor;
begin
  if (Index < 0) or (Index > High(FVisibleItems)) then
    Exit;
  LTokens := THbTheme.Tokens;
  LItem := FVisibleItems[Index];
  if odSelected in State then
    LBg := AlphaColorToColor(BlendAlphaColor(LTokens.Primary, LTokens.SurfaceAlt, 0.22))
  else
    LBg := AlphaColorToColor(LTokens.SurfaceAlt);
  LTextCol := AlphaColorToColor(LTokens.Ink);
  LSubCol := AlphaColorToColor(LTokens.InkMuted);

  FListBox.Canvas.Brush.Color := LBg;
  FListBox.Canvas.FillRect(Rect);
  FListBox.Canvas.Font.Name := LTokens.FontFamily;
  FListBox.Canvas.Font.Size := 10;
  FListBox.Canvas.Font.Style := [fsBold];
  FListBox.Canvas.Font.Color := LTextCol;
  FListBox.Canvas.TextOut(Rect.Left + 10, Rect.Top + 4, LItem.Title);

  if LItem.Subtitle <> '' then
  begin
    FListBox.Canvas.Font.Size := 8;
    FListBox.Canvas.Font.Style := [];
    FListBox.Canvas.Font.Color := LSubCol;
    FListBox.Canvas.TextOut(Rect.Left + 10, Rect.Top + 23, LItem.Subtitle);
  end;
end;

procedure TPluginPickerWindow.DoClose(var Action: TCloseAction);
begin
  Action := caFree;
  FDebounceTimer.Enabled := False;
  if not FClosedNotified then
  begin
    FClosedNotified := True;
    FSession.Cancel;
    if FWindowHost <> nil then
      FWindowHost.NotifyWindowClosed(FSession);
  end;
  inherited DoClose(Action);
end;

{ TPluginDialogWindow }

constructor TPluginDialogWindow.CreatePluginDialog(const AWindowHost: IPluginUiWindowHost;
  const ASession: IPluginUiSession; const ASpec: TPluginDialogSpec);
begin
  inherited CreateNew(nil);
  FWindowHost := AWindowHost;
  FSession := ASession;
  FSpec := ASpec;
  FClosedNotified := False;
  BuildUi;
end;

procedure TPluginDialogWindow.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.ExStyle := Params.ExStyle or WS_EX_TOPMOST;
end;

procedure TPluginDialogWindow.BuildUi;
var
  LTokens: THbTokens;
  LPPI, LPad, LY, LWidth: Integer;
  LMsgLbl: TLabel;
  LNotice: THbPluginStatusBanner;
  LBtnOk, LBtnCancel: THbButton;
begin
  LTokens := THbTheme.Tokens;
  LPPI := HbGetDpiForWindow(Handle);
  if LPPI < 96 then
    LPPI := 96;

  BorderStyle := bsDialog;
  Position := poScreenCenter;
  KeyPreview := True;
  StyleElements := [];
  Color := AlphaColorToColor(LTokens.Surface);
  Font.Name := LTokens.FontFamily;
  Font.Size := 10;
  Font.Color := AlphaColorToColor(LTokens.Ink);
  Caption := Format('[插件] %s — %s', [FSession.PluginName, FSpec.Title]);

  LWidth := ScaleDip(440, LPPI);
  LPad := ScaleDip(18, LPPI);
  ClientWidth := LWidth;
  LY := LPad;

  LMsgLbl := TLabel.Create(Self);
  LMsgLbl.Parent := Self;
  LMsgLbl.StyleElements := [];
  LMsgLbl.Transparent := True;
  LMsgLbl.Left := LPad;
  LMsgLbl.Top := LY;
  LMsgLbl.WordWrap := True;
  LMsgLbl.Width := LWidth - LPad * 2;
  LMsgLbl.Caption := FSpec.Message;
  Inc(LY, Max(ScaleDip(44, LPPI), LMsgLbl.Height + ScaleDip(14, LPPI)));

  if FSpec.BoundaryNotice <> '' then
  begin
    LNotice := THbPluginStatusBanner.Create(Self);
    LNotice.Parent := Self;
    LNotice.SetBounds(LPad, LY, LWidth - LPad * 2, ScaleDip(36, LPPI));
    LNotice.Tone := FSpec.Tone;
    LNotice.Text := FSpec.BoundaryNotice;
    Inc(LY, ScaleDip(48, LPPI));
  end;

  LBtnOk := THbButton.Create(Self);
  LBtnOk.Parent := Self;
  LBtnOk.Kind := bkPrimary;
  LBtnOk.Caption := FSpec.ConfirmText;
  LBtnOk.SetBounds(LWidth - LPad - ScaleDip(104, LPPI), LY, ScaleDip(104, LPPI), ScaleDip(34, LPPI));
  LBtnOk.OnClick := OnConfirmClick;

  if FSpec.IsConfirm then
  begin
    LBtnCancel := THbButton.Create(Self);
    LBtnCancel.Parent := Self;
    LBtnCancel.Kind := bkGhost;
    LBtnCancel.Caption := FSpec.CancelText;
    LBtnCancel.SetBounds(LBtnOk.Left - ScaleDip(96, LPPI), LY, ScaleDip(88, LPPI), ScaleDip(34, LPPI));
    LBtnCancel.OnClick := OnCancelClick;
  end;

  ClientHeight := LY + ScaleDip(34, LPPI) + LPad;
  HbApplyWindowChrome(Handle, LTokens);
end;

function TPluginDialogWindow.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

procedure TPluginDialogWindow.OnConfirmClick(Sender: TObject);
var
  LEvt: TPluginUiEvent;
begin
  if FSpec.IsConfirm and (not FSession.IsCancelled) and (FWindowHost <> nil) then
  begin
    LEvt := Default(TPluginUiEvent);
    LEvt.SessionId := FSession.SessionId;
    LEvt.CommandId := FSession.CommandId;
    LEvt.EventType := 'confirm';
    FWindowHost.QueueWindowEvent(FSession, LEvt);
  end
  else
  begin
    FClosedNotified := True;
    FSession.Cancel;
    if FWindowHost <> nil then
      FWindowHost.CloseWindowSession(FSession, True);
  end;
end;

procedure TPluginDialogWindow.OnCancelClick(Sender: TObject);
begin
  FClosedNotified := True;
  FSession.Cancel;
  if FWindowHost <> nil then
    FWindowHost.CloseWindowSession(FSession, True);
end;

procedure TPluginDialogWindow.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    OnCancelClick(Self);
  end
  else if Key = VK_RETURN then
  begin
    Key := 0;
    OnConfirmClick(Self);
  end;
end;

procedure TPluginDialogWindow.DoClose(var Action: TCloseAction);
begin
  Action := caFree;
  if not FClosedNotified then
  begin
    FClosedNotified := True;
    FSession.Cancel;
    if FWindowHost <> nil then
      FWindowHost.NotifyWindowClosed(FSession);
  end;
  inherited DoClose(Action);
end;

end.

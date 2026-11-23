{ ============================================================================
  DeepBase.VCL.HB.Gate - Compiler-Style Gate Check Panel for VCL
  
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: High-performance compiler-style gate check panel for VCL:
               - Summary pill filter bar (Error / Warning / Pass / Notice)
               - Severity badges with color + icon + label triple redundancy
               - Monospace RuleID column alignment
               - Smooth row accordion expansion for Reason / FixHint / Context
               - Bottom host-injected action slot for waivers & remediation
               - Virtualized list rendering for large-scale rule audits
  ============================================================================ }

unit DeepBase.VCL.HB.Gate;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.Gate.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls;

type
  /// <summary>
  /// THbGatePanel: Compiler-Style Quality & Protocol Gate Verification Panel.
  /// </summary>
  THbGatePanel = class(THbCustomControl)
  private
    FRules: TList<THbGateRowItem>;
    FFilterSeverity: Integer; // -1: All, 0: Pass, 1: Notice, 2: Warning, 3: Error
    FSelectedIndex: Integer;
    FRowHeightCollapsed: Integer;
    FRowHeightExpanded: Integer;
    FRowCollapsedDip: Single;
    FRowExpandedDip: Single;
    FOnJump: THbGateJumpEvent;
    FOnAction: THbGateActionEvent;

    // Subcomponents
    FPnlSummaryBar: TPanel;
    FBtnFilterAll: THbButton;
    FBtnFilterError: THbButton;
    FBtnFilterWarn: THbButton;
    FBtnFilterPass: THbButton;
    FPnlActionSlot: TPanel;
    FBtnWaiverAction: THbButton;
    FBtnRecheck: THbButton;

    procedure UpdateSummaryButtons;
    procedure OnFilterAllClick(Sender: TObject);
    procedure OnFilterErrorClick(Sender: TObject);
    procedure OnFilterWarnClick(Sender: TObject);
    procedure OnFilterPassClick(Sender: TObject);
    procedure OnWaiverClick(Sender: TObject);
    procedure OnRecheckClick(Sender: TObject);
    procedure SyncThemeColors;
    function IsRowVisible(const ARule: THbGateRowItem): Boolean;
    function GetSeverityBadgeText(ASeverity: THbGateSeverity): string;
    function GetSeverityColor(ASeverity: THbGateSeverity): TAlphaColor;
  protected
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddRule(const ARuleID, ATitle: string; ASeverity: THbGateSeverity;
      const AReason: string; const AFixHint: string = ''; const AJumpRef: string = '');
    procedure ClearRules;
    function ComputeStats: THbGateSummaryStats;
    procedure ToggleRowExpand(AIndex: Integer);

    property Rules: TList<THbGateRowItem> read FRules;
    property FilterSeverity: Integer read FFilterSeverity write FFilterSeverity;
    property SelectedIndex: Integer read FSelectedIndex write FSelectedIndex;
  published
    property Align;
    property Anchors;
    property OnJump: THbGateJumpEvent read FOnJump write FOnJump;
    property OnAction: THbGateActionEvent read FOnAction write FOnAction;
  end;

implementation

{$WARN IMPLICIT_STRING_CAST OFF}

{ THbGatePanel }

constructor THbGatePanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 750;
  Height := 500;
  FRowCollapsedDip := 42.0;
  FRowExpandedDip := 130.0;
  FFilterSeverity := -1; // All
  FSelectedIndex := -1;
  FRules := TList<THbGateRowItem>.Create;

  DoubleBuffered := True;

  // 1. Top Summary Filter Bar
  FPnlSummaryBar := TPanel.Create(Self);
  FPnlSummaryBar.Align := alTop;
  FPnlSummaryBar.Height := 44;
  FPnlSummaryBar.BevelOuter := bvNone;
  FPnlSummaryBar.Parent := Self;
  FPnlSummaryBar.ParentBackground := False;
  FPnlSummaryBar.Color := AlphaColorToColor(THbTheme.Tokens.Surface);

  FBtnFilterAll := THbButton.Create(FPnlSummaryBar);
  FBtnFilterAll.Align := alLeft;
  FBtnFilterAll.AlignWithMargins := True;
  FBtnFilterAll.Width := 92;
  FBtnFilterAll.Caption := '全部 (0)';
  FBtnFilterAll.Kind := bkPrimary;
  FBtnFilterAll.OnClick := OnFilterAllClick;
  FBtnFilterAll.Parent := FPnlSummaryBar;

  FBtnFilterError := THbButton.Create(FPnlSummaryBar);
  FBtnFilterError.Align := alLeft;
  FBtnFilterError.AlignWithMargins := True;
  FBtnFilterError.Left := 1000;
  FBtnFilterError.Width := 108;
  FBtnFilterError.Caption := '✕ 阻断 (0)';
  FBtnFilterError.Kind := bkSoft;
  FBtnFilterError.OnClick := OnFilterErrorClick;
  FBtnFilterError.Parent := FPnlSummaryBar;

  FBtnFilterWarn := THbButton.Create(FPnlSummaryBar);
  FBtnFilterWarn.Align := alLeft;
  FBtnFilterWarn.AlignWithMargins := True;
  FBtnFilterWarn.Left := 2000;
  FBtnFilterWarn.Width := 108;
  FBtnFilterWarn.Caption := '⚠ 警告 (0)';
  FBtnFilterWarn.Kind := bkSoft;
  FBtnFilterWarn.OnClick := OnFilterWarnClick;
  FBtnFilterWarn.Parent := FPnlSummaryBar;

  FBtnFilterPass := THbButton.Create(FPnlSummaryBar);
  FBtnFilterPass.Align := alLeft;
  FBtnFilterPass.AlignWithMargins := True;
  FBtnFilterPass.Left := 3000;
  FBtnFilterPass.Width := 108;
  FBtnFilterPass.Caption := '✓ 通过 (0)';
  FBtnFilterPass.Kind := bkSoft;
  FBtnFilterPass.OnClick := OnFilterPassClick;
  FBtnFilterPass.Parent := FPnlSummaryBar;

  // 2. Bottom Action Slot (BMP-safe symbols only, zero Emoji tofu)
  FPnlActionSlot := TPanel.Create(Self);
  FPnlActionSlot.Align := alBottom;
  FPnlActionSlot.Height := 46;
  FPnlActionSlot.BevelOuter := bvNone;
  FPnlActionSlot.Parent := Self;
  FPnlActionSlot.ParentBackground := False;
  FPnlActionSlot.Color := AlphaColorToColor(THbTheme.Tokens.Surface);

  FBtnWaiverAction := THbButton.Create(FPnlActionSlot);
  FBtnWaiverAction.Align := alRight;
  FBtnWaiverAction.AlignWithMargins := True;
  FBtnWaiverAction.Width := 148;
  FBtnWaiverAction.Caption := '申请书面豁免...';
  FBtnWaiverAction.Kind := bkSoft;
  FBtnWaiverAction.OnClick := OnWaiverClick;
  FBtnWaiverAction.Parent := FPnlActionSlot;

  FBtnRecheck := THbButton.Create(FPnlActionSlot);
  FBtnRecheck.Align := alRight;
  FBtnRecheck.AlignWithMargins := True;
  FBtnRecheck.Width := 118;
  FBtnRecheck.Caption := '↻ 重新体检';
  FBtnRecheck.Kind := bkPrimary;
  FBtnRecheck.OnClick := OnRecheckClick;
  FBtnRecheck.Parent := FPnlActionSlot;

  UpdateDpiMetrics(GetControlPPI);
  SyncThemeColors;
end;

procedure THbGatePanel.UpdateDpiMetrics(ANewPPI: Integer);
var
  LScale: Double;
  MGap, MVert: Integer;
begin
  LScale := Max(96, ANewPPI) / 96.0;
  MGap := Round(6 * LScale);
  MVert := Round(6 * LScale);
  FRowHeightCollapsed := Max(30, Round(FRowCollapsedDip * LScale));
  FRowHeightExpanded := Max(90, Round(FRowExpandedDip * LScale));
  if Assigned(FPnlSummaryBar) then
    FPnlSummaryBar.Height := Max(36, Round(46.0 * LScale));
  if Assigned(FPnlActionSlot) then
    FPnlActionSlot.Height := Max(36, Round(46.0 * LScale));
  if Assigned(FBtnFilterAll) then
  begin
    FBtnFilterAll.Width := Round(96 * LScale);
    FBtnFilterAll.Margins.SetBounds(MGap, MVert, MGap, MVert);
  end;
  if Assigned(FBtnFilterError) then
  begin
    FBtnFilterError.Width := Round(110 * LScale);
    FBtnFilterError.Margins.SetBounds(0, MVert, MGap, MVert);
  end;
  if Assigned(FBtnFilterWarn) then
  begin
    FBtnFilterWarn.Width := Round(110 * LScale);
    FBtnFilterWarn.Margins.SetBounds(0, MVert, MGap, MVert);
  end;
  if Assigned(FBtnFilterPass) then
  begin
    FBtnFilterPass.Width := Round(110 * LScale);
    FBtnFilterPass.Margins.SetBounds(0, MVert, MGap, MVert);
  end;
  if Assigned(FBtnWaiverAction) then
  begin
    FBtnWaiverAction.Width := Round(152 * LScale);
    FBtnWaiverAction.Margins.SetBounds(MGap, MVert, MGap, MVert);
  end;
  if Assigned(FBtnRecheck) then
  begin
    FBtnRecheck.Width := Round(124 * LScale);
    FBtnRecheck.Margins.SetBounds(MGap, MVert, 0, MVert);
  end;
  inherited UpdateDpiMetrics(ANewPPI);
end;

procedure THbGatePanel.SyncThemeColors;
var
  Tokens: THbTokens;
  NewColor: TColor;
begin
  Tokens := THbTheme.Tokens;

  if Assigned(FPnlSummaryBar) then
  begin
    FPnlSummaryBar.ParentBackground := False;
    NewColor := AlphaColorToColor(Tokens.Surface);
    if FPnlSummaryBar.Color <> NewColor then
      FPnlSummaryBar.Color := NewColor;
  end;

  if Assigned(FPnlActionSlot) then
  begin
    FPnlActionSlot.ParentBackground := False;
    NewColor := AlphaColorToColor(Tokens.Surface);
    if FPnlActionSlot.Color <> NewColor then
      FPnlActionSlot.Color := NewColor;
  end;
end;

destructor THbGatePanel.Destroy;
begin
  FRules.Free;
  inherited;
end;

procedure THbGatePanel.Resize;
begin
  inherited;
end;

function THbGatePanel.ComputeStats: THbGateSummaryStats;
var
  I: Integer;
  R: THbGateRowItem;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.TotalCount := FRules.Count;
  for I := 0 to FRules.Count - 1 do
  begin
    R := FRules[I];
    case R.Severity of
      sePass:    Inc(Result.PassCount);
      seNotice:  Inc(Result.NoticeCount);
      seWarning: Inc(Result.WarningCount);
      seError:   Inc(Result.ErrorCount);
    end;
  end;
end;

procedure THbGatePanel.UpdateSummaryButtons;
var
  Stats: THbGateSummaryStats;
begin
  Stats := ComputeStats;
  if Assigned(FBtnFilterAll) then
    FBtnFilterAll.Caption := Format('全部 (%d)', [Stats.TotalCount]);
  if Assigned(FBtnFilterError) then
    FBtnFilterError.Caption := Format('✕ 阻断 (%d)', [Stats.ErrorCount]);
  if Assigned(FBtnFilterWarn) then
    FBtnFilterWarn.Caption := Format('⚠ 警告 (%d)', [Stats.WarningCount]);
  if Assigned(FBtnFilterPass) then
    FBtnFilterPass.Caption := Format('✓ 通过 (%d)', [Stats.PassCount]);
end;

procedure THbGatePanel.OnFilterAllClick(Sender: TObject);
begin
  FFilterSeverity := -1;
  FBtnFilterAll.Kind := bkPrimary;
  FBtnFilterError.Kind := bkSoft;
  FBtnFilterWarn.Kind := bkSoft;
  FBtnFilterPass.Kind := bkSoft;
  Invalidate;
end;

procedure THbGatePanel.OnFilterErrorClick(Sender: TObject);
begin
  FFilterSeverity := Ord(seError);
  FBtnFilterAll.Kind := bkSoft;
  FBtnFilterError.Kind := bkPrimary;
  FBtnFilterWarn.Kind := bkSoft;
  FBtnFilterPass.Kind := bkSoft;
  Invalidate;
end;

procedure THbGatePanel.OnFilterWarnClick(Sender: TObject);
begin
  FFilterSeverity := Ord(seWarning);
  FBtnFilterAll.Kind := bkSoft;
  FBtnFilterError.Kind := bkSoft;
  FBtnFilterWarn.Kind := bkPrimary;
  FBtnFilterPass.Kind := bkSoft;
  Invalidate;
end;

procedure THbGatePanel.OnFilterPassClick(Sender: TObject);
begin
  FFilterSeverity := Ord(sePass);
  FBtnFilterAll.Kind := bkSoft;
  FBtnFilterError.Kind := bkSoft;
  FBtnFilterWarn.Kind := bkSoft;
  FBtnFilterPass.Kind := bkPrimary;
  Invalidate;
end;

procedure THbGatePanel.OnWaiverClick(Sender: TObject);
var
  RuleId: string;
begin
  if (FSelectedIndex >= 0) and (FSelectedIndex < FRules.Count) then
    RuleId := FRules[FSelectedIndex].RuleID
  else
    RuleId := '';

  if Assigned(FOnAction) then
    FOnAction(Self, RuleId, 'waiver');
end;

procedure THbGatePanel.OnRecheckClick(Sender: TObject);
begin
  if Assigned(FOnAction) then
    FOnAction(Self, '', 'recheck');
end;

function THbGatePanel.IsRowVisible(const ARule: THbGateRowItem): Boolean;
begin
  if FFilterSeverity < 0 then
    Result := True
  else
    Result := (Ord(ARule.Severity) = FFilterSeverity);
end;

function THbGatePanel.GetSeverityBadgeText(ASeverity: THbGateSeverity): string;
begin
  case ASeverity of
    sePass:    Result := '✓ PASS 通过';
    seNotice:  Result := 'ℹ NOTE 提示';
    seWarning: Result := '⚠ WARN 警告';
    seError:   Result := '✕ FAIL 阻断';
  end;
end;

function THbGatePanel.GetSeverityColor(ASeverity: THbGateSeverity): TAlphaColor;
var
  Tokens: THbTokens;
begin
  Tokens := THbTheme.Tokens;
  case ASeverity of
    sePass:    Result := Tokens.Success;
    seNotice:  Result := Tokens.Info;
    seWarning: Result := Tokens.Warning;
    seError:   Result := Tokens.Danger;
  else
    Result := Tokens.Info;
  end;
end;

procedure THbGatePanel.AddRule(const ARuleID, ATitle: string; ASeverity: THbGateSeverity;
  const AReason: string; const AFixHint: string; const AJumpRef: string);
var
  Item: THbGateRowItem;
begin
  Item.RuleID := ARuleID;
  Item.Severity := ASeverity;
  Item.Title := ATitle;
  Item.TargetText := '';
  Item.ReasonText := AReason;
  Item.FixHint := AFixHint;
  Item.JumpRef := AJumpRef;
  Item.ContextSnippet := '';
  Item.IsExpanded := False;
  Item.WaiverStatus := '';
  FRules.Add(Item);
  UpdateSummaryButtons;
  Invalidate;
end;

procedure THbGatePanel.ClearRules;
begin
  FRules.Clear;
  FSelectedIndex := -1;
  UpdateSummaryButtons;
  Invalidate;
end;

procedure THbGatePanel.ToggleRowExpand(AIndex: Integer);
var
  Item: THbGateRowItem;
begin
  if (AIndex >= 0) and (AIndex < FRules.Count) then
  begin
    Item := FRules[AIndex];
    Item.IsExpanded := not Item.IsExpanded;
    FRules[AIndex] := Item;
    FSelectedIndex := AIndex;
    Invalidate;
  end;
end;

procedure THbGatePanel.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  TopOffset, CurY, I, RowH: Integer;
  R: THbGateRowItem;
begin
  inherited;
  TopOffset := FPnlSummaryBar.Height;
  if Y < TopOffset then
    Exit;

  var RowGap := ScalePixels(6);
  CurY := TopOffset + ScalePixels(6);
  for I := 0 to FRules.Count - 1 do
  begin
    R := FRules[I];
    if not IsRowVisible(R) then
      Continue;

    if R.IsExpanded then
      RowH := FRowHeightExpanded
    else
      RowH := FRowHeightCollapsed;

    if (Y >= CurY) and (Y < CurY + RowH) then
    begin
      ToggleRowExpand(I);
      if (R.JumpRef <> '') and (X > Width - ScalePixels(128)) and Assigned(FOnJump) then
        FOnJump(Self, R.JumpRef);
      Break;
    end;
    Inc(CurY, RowH + RowGap);
  end;
end;

procedure THbGatePanel.Paint;
var
  Tokens: THbTokens;
  CanvasObj: TCanvas;
  Graphics: TGPGraphics;
  IsDark: Boolean;
  TopOffset, CurY, I, RowH: Integer;
  R: THbGateRowItem;
  RowRect: TRect;
  SevColor: TColor;
begin
  inherited;
  SyncThemeColors;
  Tokens := THbTheme.Tokens;
  CanvasObj := Canvas;
  TopOffset := FPnlSummaryBar.Height;

  // Background
  CanvasObj.Brush.Style := bsSolid;
  CanvasObj.Brush.Color := AlphaColorToColor(Tokens.Surface);
  CanvasObj.Pen.Color := AlphaColorToColor(Tokens.Border);
  CanvasObj.Pen.Width := 1;
  CanvasObj.Rectangle(0, TopOffset, Width, Height - FPnlActionSlot.Height);

  // Pass 1: GDI+ rule row cards. No VCL text while TGPGraphics is alive.
  Graphics := TGPGraphics.Create(CanvasObj.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    var PadX := ScalePixels(10);
    var RowGap := ScalePixels(6);
    IsDark := RelativeLuminance(Tokens.Surface) < 0.25;
    CurY := TopOffset + ScalePixels(6);
    for I := 0 to FRules.Count - 1 do
    begin
      R := FRules[I];
      if not IsRowVisible(R) then
        Continue;

      if R.IsExpanded then
        RowH := FRowHeightExpanded
      else
        RowH := FRowHeightCollapsed;

      if CurY + RowH > Height - FPnlActionSlot.Height then
        Break;

      RowRect := Rect(PadX, CurY, Width - PadX, CurY + RowH);
      if I = FSelectedIndex then
        DrawWebRoundedSurface(
          Graphics,
          MakeRect(Single(RowRect.Left), Single(RowRect.Top), Single(RowRect.Width), Single(RowRect.Height)),
          ScaleDIP(6.0),
          Tokens.Soft,
          Tokens.FocusRing,
          0,
          IsDark)
      else
        DrawWebRoundedSurface(
          Graphics,
          MakeRect(Single(RowRect.Left), Single(RowRect.Top), Single(RowRect.Width), Single(RowRect.Height)),
          ScaleDIP(6.0),
          Tokens.SurfaceAlt,
          Tokens.Border,
          0,
          IsDark);

      Inc(CurY, RowH + RowGap);
    end;
  finally
    Graphics.Free;
  end;

  // Pass 2: VCL text and lines (all positions DPI-scaled and dynamically measured to prevent column collisions)
  CanvasObj.Brush.Style := bsClear;
  SetBkMode(CanvasObj.Handle, TRANSPARENT);
  var PPI := Max(96, GetControlPPI);

  if FRules.Count = 0 then
  begin
    CanvasObj.Font.Name := Tokens.FontFamily;
    CanvasObj.Font.Height := -MulDiv(10, PPI, 72);
    CanvasObj.Font.Color := AlphaColorToColor(Tokens.InkMuted);
    CanvasObj.TextOut(ScalePixels(24), TopOffset + ScalePixels(28), '暂无门禁检查项 (点击「重新体检」执行全量规则扫描)...');
    Exit;
  end;

  var PadX := ScalePixels(10);
  var RowGap := ScalePixels(6);
  var HeaderH := FRowHeightCollapsed;
  CurY := TopOffset + ScalePixels(6);
  for I := 0 to FRules.Count - 1 do
  begin
    R := FRules[I];
    if not IsRowVisible(R) then
      Continue;

    if R.IsExpanded then
      RowH := FRowHeightExpanded
    else
      RowH := FRowHeightCollapsed;

    if CurY + RowH > Height - FPnlActionSlot.Height then
      Break;

    RowRect := Rect(PadX, CurY, Width - PadX, CurY + RowH);
    var TextPadL := ScalePixels(14);
    var ColGap := ScalePixels(14);
    var RightLimit := RowRect.Right - ScalePixels(34);
    if R.JumpRef <> '' then
      RightLimit := RowRect.Right - ScalePixels(126);

    // 1. RuleID (Monospace, fixed minimum + dynamic measure)
    CanvasObj.Font.Name := 'Consolas';
    CanvasObj.Font.Height := -MulDiv(9, PPI, 72);
    CanvasObj.Font.Style := [fsBold];
    CanvasObj.Font.Color := AlphaColorToColor(Tokens.Primary);
    var RuleW := Max(ScalePixels(92), CanvasObj.TextWidth(R.RuleID) + ColGap);
    var RuleR := Rect(RowRect.Left + TextPadL, RowRect.Top, RowRect.Left + TextPadL + RuleW, RowRect.Top + HeaderH);
    DrawTextW(CanvasObj.Handle, PWideChar(R.RuleID), Length(R.RuleID), RuleR, DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);

    // 2. Severity Badge (positioned cleanly after RuleID)
    var SevText := GetSeverityBadgeText(R.Severity);
    SevColor := AlphaColorToColor(GetSeverityColor(R.Severity));
    CanvasObj.Font.Name := Tokens.FontFamily;
    CanvasObj.Font.Height := -MulDiv(9, PPI, 72);
    CanvasObj.Font.Style := [fsBold];
    CanvasObj.Font.Color := SevColor;
    var SevX := RuleR.Right;
    var SevW := Max(ScalePixels(96), CanvasObj.TextWidth(SevText) + ColGap);
    var SevR := Rect(SevX, RowRect.Top, SevX + SevW, RowRect.Top + HeaderH);
    DrawTextW(CanvasObj.Handle, PWideChar(SevText), Length(SevText), SevR, DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);

    // 3. Title (positioned cleanly after Severity Badge, ellipsis-clipped before right action)
    CanvasObj.Font.Height := -MulDiv(9, PPI, 72);
    CanvasObj.Font.Style := [];
    CanvasObj.Font.Color := AlphaColorToColor(Tokens.Ink);
    var TitleR := Rect(SevR.Right, RowRect.Top, Max(SevR.Right + ScalePixels(40), RightLimit), RowRect.Top + HeaderH);
    DrawTextW(CanvasObj.Handle, PWideChar(R.Title), Length(R.Title), TitleR,
      DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);

    // 4. Accordion Toggle icon on right
    CanvasObj.Font.Color := AlphaColorToColor(Tokens.InkMuted);
    var ChevR := Rect(RowRect.Right - ScalePixels(30), RowRect.Top, RowRect.Right - ScalePixels(10), RowRect.Top + HeaderH);
    var ChevStr := '▼';
    if R.IsExpanded then
      ChevStr := '▲';
    DrawTextW(CanvasObj.Handle, PWideChar(ChevStr), Length(ChevStr), ChevR, DT_CENTER or DT_VCENTER or DT_SINGLELINE);

    // 5. Jump link if present
    if R.JumpRef <> '' then
    begin
      CanvasObj.Font.Color := AlphaColorToColor(Tokens.Primary);
      var JumpR := Rect(RowRect.Right - ScalePixels(122), RowRect.Top, RowRect.Right - ScalePixels(34), RowRect.Top + HeaderH);
      var JumpStr := '定位溯源 ↗';
      DrawTextW(CanvasObj.Handle, PWideChar(JumpStr), Length(JumpStr), JumpR, DT_RIGHT or DT_VCENTER or DT_SINGLELINE);
    end;

    // 6. Expanded Accordion Drawer Details
    if R.IsExpanded then
    begin
      var DivY := RowRect.Top + HeaderH;
      CanvasObj.Pen.Color := AlphaColorToColor(Tokens.Border);
      CanvasObj.Pen.Width := 1;
      CanvasObj.MoveTo(RowRect.Left + TextPadL, DivY);
      CanvasObj.LineTo(RowRect.Right - TextPadL, DivY);

      var LineH := ScalePixels(24);
      var DetailY := DivY + ScalePixels(8);
      CanvasObj.Font.Height := -MulDiv(9, PPI, 72);
      CanvasObj.Font.Color := AlphaColorToColor(Tokens.Ink);
      var ReasonR := Rect(RowRect.Left + ScalePixels(20), DetailY, RowRect.Right - TextPadL, DetailY + LineH);
      var ReasonStr := '【为什么触发】 ' + R.ReasonText;
      DrawTextW(CanvasObj.Handle, PWideChar(ReasonStr), Length(ReasonStr), ReasonR, DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
      Inc(DetailY, LineH + ScalePixels(2));

      if R.FixHint <> '' then
      begin
        CanvasObj.Font.Color := AlphaColorToColor(Tokens.Warning);
        var FixR := Rect(RowRect.Left + ScalePixels(20), DetailY, RowRect.Right - TextPadL, DetailY + LineH);
        var FixStr := '【修复建议】 ' + R.FixHint;
        DrawTextW(CanvasObj.Handle, PWideChar(FixStr), Length(FixStr), FixR, DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
        Inc(DetailY, LineH + ScalePixels(2));
      end;

      if R.TargetText <> '' then
      begin
        CanvasObj.Font.Color := AlphaColorToColor(Tokens.InkMuted);
        var CtxR := Rect(RowRect.Left + ScalePixels(20), DetailY, RowRect.Right - TextPadL, DetailY + LineH);
        var CtxStr := '【触发上下文】 ' + R.TargetText;
        DrawTextW(CanvasObj.Handle, PWideChar(CtxStr), Length(CtxStr), CtxR, DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
      end;
    end;

    Inc(CurY, RowH + RowGap);
  end;
end;

end.

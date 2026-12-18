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
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Gate.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  /// <summary>
  /// THbGatePanel: Compiler-Style Quality & Protocol Gate Verification Panel.
  /// </summary>
  THbGatePanel = class(THbCustomControl)
  private
    FRules: TList<THbFinding>;
    FFilterSeverity: Integer; // -1: All, 0: Pass, 1: Notice, 2: Warning, 3: Error
    FSelectedFindingId: string;
    FDataState: THbDataState;
    FExplicitDataState: Boolean;
    FUnverifiedBlindSpotCount: Integer;
    FSprintDeferPolishMode: Boolean;
    FRowHeightCollapsed: Integer;
    FRowHeightExpanded: Integer;
    FHeadlineHeight: Integer;
    FRowCollapsedDip: Single;
    FRowExpandedDip: Single;
    FHeadlineHeightDip: Single;
    FOnJump: THbGateJumpEvent;
    FOnAction: THbGateActionEvent;
    FOnRecheck: TNotifyEvent;
    FOnUndoAutoFix: THbGateUndoAutoFixEvent;
    FOnClusterStretch: THbGateClusterStretchEvent;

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
    function CreateBarButton(AParent: TPanel; AAlign: TAlign; ALeft, AWidth: Integer;
      const ACaption: string; AKind: THbBtnKind; AClick: TNotifyEvent): THbButton;
    procedure ApplySeverityFilter(ASeverity: Integer; AActiveBtn: THbButton);
    procedure OnFilterAllClick(Sender: TObject);
    procedure OnFilterErrorClick(Sender: TObject);
    procedure OnFilterWarnClick(Sender: TObject);
    procedure OnFilterPassClick(Sender: TObject);
    procedure OnWaiverClick(Sender: TObject);
    procedure OnRecheckClick(Sender: TObject);
    procedure SyncThemeColors;
    function GetSelectedIndex: Integer;
    procedure SetSelectedIndex(Value: Integer);
    procedure SetSelectedFindingId(const Value: string);
    procedure SetFilterSeverity(Value: Integer);
    procedure SetDataState(const Value: THbDataState);
    procedure SetUnverifiedBlindSpotCount(Value: Integer);
    procedure SetSprintDeferPolishMode(Value: Boolean);
    function IndexOfFindingId(const AFindingId: string): Integer;
    function IsRowVisible(const ARule: THbFinding): Boolean;
    function GetSeverityBadgeText(ASeverity: THbGateSeverity): string;
    function GetSeverityColor(ASeverity: THbGateSeverity): TAlphaColor;
    procedure ComputeRowActionRects(const ARowRect: TRect; const ARule: THbFinding;
      out AJumpR, AUndoR, AClusterR: TRect);
  protected
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddRule(const ARuleID, ATitle: string; ASeverity: THbGateSeverity;
      const AReason: string; const AFixHint: string = ''; const AJumpRef: string = '';
      AWaiverPolicy: THbWaiverPolicy = hwpForbidden; const AFindingId: string = '');
    procedure AddFinding(const AFinding: THbFinding);
    procedure ClearRules;
    function ComputeStats: THbGateSummaryStats;
    procedure ToggleRowExpand(AIndex: Integer);
    function TryGetSelectedFinding(out AFinding: THbFinding): Boolean;
    function SimulateUndoAutoFix(const AFindingId: string): Boolean;
    function SimulateClusterStretch(const AFindingId: string;
      ATargetScope: THbGateScopeLevel = gslClusterStretch): Boolean;

    property Rules: TList<THbFinding> read FRules;
    property FilterSeverity: Integer read FFilterSeverity write SetFilterSeverity;
    property SelectedIndex: Integer read GetSelectedIndex write SetSelectedIndex;
    property SelectedFindingId: string read FSelectedFindingId write SetSelectedFindingId;
    property DataState: THbDataState read FDataState write SetDataState;
    property UnverifiedBlindSpotCount: Integer read FUnverifiedBlindSpotCount write SetUnverifiedBlindSpotCount;
    property SprintDeferPolishMode: Boolean read FSprintDeferPolishMode write SetSprintDeferPolishMode;
  published
    property Align;
    property Anchors;
    property OnJump: THbGateJumpEvent read FOnJump write FOnJump;
    property OnAction: THbGateActionEvent read FOnAction write FOnAction;
    property OnRecheck: TNotifyEvent read FOnRecheck write FOnRecheck;
    property OnUndoAutoFix: THbGateUndoAutoFixEvent read FOnUndoAutoFix write FOnUndoAutoFix;
    property OnClusterStretch: THbGateClusterStretchEvent read FOnClusterStretch write FOnClusterStretch;
  end;

implementation

{$WARN IMPLICIT_STRING_CAST OFF}

{ THbGatePanel }

function THbGatePanel.CreateBarButton(AParent: TPanel; AAlign: TAlign;
  ALeft, AWidth: Integer; const ACaption: string; AKind: THbBtnKind;
  AClick: TNotifyEvent): THbButton;
begin
  Result := THbButton.Create(AParent);
  Result.Align := AAlign;
  Result.AlignWithMargins := True;
  if ALeft >= 0 then Result.Left := ALeft;
  Result.Width := AWidth;
  Result.Caption := ACaption;
  Result.Kind := AKind;
  Result.OnClick := AClick;
  Result.Parent := AParent;
end;

constructor THbGatePanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 750; Height := 500;
  FRowCollapsedDip := 42.0; FRowExpandedDip := 130.0; FHeadlineHeightDip := 26.0;
  FFilterSeverity := -1; FSelectedFindingId := '';
  FDataState := THbDataState.CreateUnloaded('gate');
  FExplicitDataState := False; FUnverifiedBlindSpotCount := 0; FSprintDeferPolishMode := False;
  FRules := TList<THbFinding>.Create;
  DoubleBuffered := True;

  FPnlSummaryBar := TPanel.Create(Self);
  FPnlSummaryBar.Align := alTop; FPnlSummaryBar.Height := 44;
  FPnlSummaryBar.BevelOuter := bvNone; FPnlSummaryBar.Parent := Self;
  FBtnFilterAll := CreateBarButton(FPnlSummaryBar, alLeft, -1, 92, '全部 (0)', bkPrimary, OnFilterAllClick);
  FBtnFilterError := CreateBarButton(FPnlSummaryBar, alLeft, 1000, 108, '✕ 阻断 (0)', bkSoft, OnFilterErrorClick);
  FBtnFilterWarn := CreateBarButton(FPnlSummaryBar, alLeft, 2000, 108, '⚠ 警告 (0)', bkSoft, OnFilterWarnClick);
  FBtnFilterPass := CreateBarButton(FPnlSummaryBar, alLeft, 3000, 108, '✓ 通过 (0)', bkSoft, OnFilterPassClick);

  // Bottom Action Slot (BMP-safe symbols only, zero Emoji tofu)
  FPnlActionSlot := TPanel.Create(Self);
  FPnlActionSlot.Align := alBottom; FPnlActionSlot.Height := 46;
  FPnlActionSlot.BevelOuter := bvNone; FPnlActionSlot.Parent := Self;
  FBtnWaiverAction := CreateBarButton(FPnlActionSlot, alRight, -1, 148, '申请书面豁免...', bkSoft, OnWaiverClick);
  FBtnRecheck := CreateBarButton(FPnlActionSlot, alRight, -1, 118, '↻ 重新体检', bkPrimary, OnRecheckClick);

  UpdateDpiMetrics(GetControlPPI);
  SyncThemeColors;
end;

procedure THbGatePanel.UpdateDpiMetrics(ANewPPI: Integer);
var
  LScale: Double;
  MGap, MVert: Integer;
  procedure ScaleBtn(ABtn: THbButton; AW, AML, AMR: Integer);
  begin
    if not Assigned(ABtn) then Exit;
    ABtn.Width := Round(AW * LScale);
    ABtn.Margins.SetBounds(AML, MVert, AMR, MVert);
  end;
begin
  LScale := Max(96, ANewPPI) / 96.0;
  MGap := Round(6 * LScale); MVert := Round(6 * LScale);
  FRowHeightCollapsed := Max(30, Round(FRowCollapsedDip * LScale));
  FRowHeightExpanded := Max(90, Round(FRowExpandedDip * LScale));
  FHeadlineHeight := Max(22, Round(FHeadlineHeightDip * LScale));
  if Assigned(FPnlSummaryBar) then FPnlSummaryBar.Height := Max(36, Round(46.0 * LScale));
  if Assigned(FPnlActionSlot) then FPnlActionSlot.Height := Max(36, Round(46.0 * LScale));
  ScaleBtn(FBtnFilterAll, 96, MGap, MGap);
  ScaleBtn(FBtnFilterError, 110, 0, MGap);
  ScaleBtn(FBtnFilterWarn, 110, 0, MGap);
  ScaleBtn(FBtnFilterPass, 110, 0, MGap);
  ScaleBtn(FBtnWaiverAction, 152, MGap, MGap);
  ScaleBtn(FBtnRecheck, 124, MGap, 0);
  inherited UpdateDpiMetrics(ANewPPI);
end;

procedure THbGatePanel.SyncThemeColors;
var
  SurfColor: TColor;
  P: TPanel;
begin
  SurfColor := AlphaColorToColor(THbTheme.Tokens.Surface);
  for P in [FPnlSummaryBar, FPnlActionSlot] do
    if Assigned(P) then
    begin
      P.ParentBackground := False;
      if P.Color <> SurfColor then P.Color := SurfColor;
    end;
end;

destructor THbGatePanel.Destroy;
begin
  FRules.Free;
  inherited;
end;

procedure THbGatePanel.Resize; begin inherited; end;

function THbGatePanel.ComputeStats: THbGateSummaryStats;
var
  I: Integer;
  R: THbFinding;
begin
  Result := Default(THbGateSummaryStats);
  Result.DataState := FDataState;
  Result.TotalCount := FRules.Count;
  Result.UnverifiedBlindSpotCount := Max(0, FUnverifiedBlindSpotCount);
  for I := 0 to FRules.Count - 1 do
  begin
    R := FRules[I];
    case R.Severity of
      sePass:    Inc(Result.PassCount);
      seNotice:  Inc(Result.NoticeCount);
      seWarning: Inc(Result.WarningCount);
      seError:   Inc(Result.ErrorCount);
    end;
    if R.IsAutoFixedReversible then
      Inc(Result.AutoFixedReversibleCount);
    if FSprintDeferPolishMode and R.IsPolishCandidate and
       (not R.IsBlocking) and (R.TrafficLight <> htlRedHardGate) then
      Inc(Result.DeferredDebtCount);
  end;
end;

procedure THbGatePanel.UpdateSummaryButtons;
var
  Stats: THbGateSummaryStats;
  SelectedF: THbFinding;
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
  if Assigned(FBtnWaiverAction) then
    FBtnWaiverAction.Enabled := TryGetSelectedFinding(SelectedF) and SelectedF.CanWaive;
end;

function THbGatePanel.IndexOfFindingId(const AFindingId: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  if Trim(AFindingId) = '' then
    Exit;
  for I := 0 to FRules.Count - 1 do
    if SameText(FRules[I].FindingId, AFindingId) then
      Exit(I);
end;

function THbGatePanel.GetSelectedIndex: Integer;
begin
  Result := IndexOfFindingId(FSelectedFindingId);
end;

procedure THbGatePanel.SetSelectedIndex(Value: Integer);
begin
  if (Value >= 0) and (Value < FRules.Count) then
    FSelectedFindingId := FRules[Value].FindingId
  else
    FSelectedFindingId := '';
  UpdateSummaryButtons;
  Invalidate;
end;

procedure THbGatePanel.SetSelectedFindingId(const Value: string);
begin
  FSelectedFindingId := Trim(Value);
  UpdateSummaryButtons;
  Invalidate;
end;

procedure THbGatePanel.SetFilterSeverity(Value: Integer);
begin
  if FFilterSeverity <> Value then
  begin
    FFilterSeverity := Value;
    Invalidate;
  end;
end;

procedure THbGatePanel.SetDataState(const Value: THbDataState);
begin
  FDataState := Value;
  FExplicitDataState := True;
  UpdateSummaryButtons;
  Invalidate;
end;

procedure THbGatePanel.SetUnverifiedBlindSpotCount(Value: Integer);
begin
  FUnverifiedBlindSpotCount := Max(0, Value);
  UpdateSummaryButtons;
  Invalidate;
end;

procedure THbGatePanel.SetSprintDeferPolishMode(Value: Boolean);
begin
  if FSprintDeferPolishMode <> Value then
  begin
    FSprintDeferPolishMode := Value;
    UpdateSummaryButtons;
    Invalidate;
  end;
end;

function THbGatePanel.TryGetSelectedFinding(out AFinding: THbFinding): Boolean;
var
  Idx: Integer;
begin
  Idx := IndexOfFindingId(FSelectedFindingId);
  if Idx >= 0 then
  begin
    AFinding := FRules[Idx];
    Result := True;
  end
  else
  begin
    AFinding := Default(THbFinding);
    Result := False;
  end;
end;

procedure THbGatePanel.ApplySeverityFilter(ASeverity: Integer; AActiveBtn: THbButton);
var
  Btn: THbButton;
begin
  FFilterSeverity := ASeverity;
  for Btn in [FBtnFilterAll, FBtnFilterError, FBtnFilterWarn, FBtnFilterPass] do
    if Assigned(Btn) then
    begin
      if Btn = AActiveBtn then Btn.Kind := bkPrimary else Btn.Kind := bkSoft;
    end;
  Invalidate;
end;

procedure THbGatePanel.OnFilterAllClick(Sender: TObject);   begin ApplySeverityFilter(-1, FBtnFilterAll); end;
procedure THbGatePanel.OnFilterErrorClick(Sender: TObject); begin ApplySeverityFilter(Ord(seError), FBtnFilterError); end;
procedure THbGatePanel.OnFilterWarnClick(Sender: TObject);  begin ApplySeverityFilter(Ord(seWarning), FBtnFilterWarn); end;
procedure THbGatePanel.OnFilterPassClick(Sender: TObject);  begin ApplySeverityFilter(Ord(sePass), FBtnFilterPass); end;

procedure THbGatePanel.OnWaiverClick(Sender: TObject);
var
  SelectedF: THbFinding;
begin
  if not TryGetSelectedFinding(SelectedF) then
    Exit;
  // Fail-Closed: hwpForbidden or seError cannot be waived via UI action
  if not SelectedF.CanWaive then
    Exit;

  if Assigned(FOnAction) then
    FOnAction(Self, SelectedF.FindingId, SelectedF.RuleID, 'waiver');
end;

procedure THbGatePanel.OnRecheckClick(Sender: TObject);
begin
  if Assigned(FOnRecheck) then
    FOnRecheck(Self);
  if Assigned(FOnAction) then
    FOnAction(Self, '', '', 'recheck');
end;

function THbGatePanel.IsRowVisible(const ARule: THbFinding): Boolean;
begin
  // RT-Z04a: SprintDeferPolishMode collapses polish items ONLY when non-blocking and non-red
  if FSprintDeferPolishMode and ARule.IsPolishCandidate and
     (not ARule.IsBlocking) and (ARule.TrafficLight <> htlRedHardGate) then
    Exit(False);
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
  const AReason: string; const AFixHint: string; const AJumpRef: string;
  AWaiverPolicy: THbWaiverPolicy; const AFindingId: string);
var
  LId: string;
  Item: THbFinding;
begin
  LId := Trim(AFindingId);
  if LId = '' then
    LId := Format('%s#%d', [Trim(ARuleID), FRules.Count + 1]);
  Item := THbFinding.Create(LId, ARuleID, ASeverity, ATitle, AReason, AFixHint,
    AJumpRef, AWaiverPolicy);
  AddFinding(Item);
end;

procedure THbGatePanel.AddFinding(const AFinding: THbFinding);
begin
  if Trim(AFinding.FindingId) = '' then
    raise EArgumentException.Create('THbGatePanel.AddFinding requires a non-empty FindingId.');
  FRules.Add(AFinding);
  if not FExplicitDataState then
    FDataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(FRules.Count), 'gate');
  UpdateSummaryButtons;
  Invalidate;
end;

procedure THbGatePanel.ClearRules;
begin
  FRules.Clear;
  FSelectedFindingId := '';
  if not FExplicitDataState then
    FDataState := THbDataState.CreateUnloaded('gate');
  UpdateSummaryButtons;
  Invalidate;
end;

procedure THbGatePanel.ToggleRowExpand(AIndex: Integer);
var
  Item: THbFinding;
begin
  if (AIndex >= 0) and (AIndex < FRules.Count) then
  begin
    Item := FRules[AIndex];
    Item.IsExpanded := not Item.IsExpanded;
    FRules[AIndex] := Item;
    FSelectedFindingId := Item.FindingId;
    UpdateSummaryButtons;
    Invalidate;
  end;
end;

function THbGatePanel.SimulateUndoAutoFix(const AFindingId: string): Boolean;
var
  Idx: Integer;
  Item: THbFinding;
begin
  Idx := IndexOfFindingId(AFindingId);
  if Idx < 0 then
    Exit(False);
  Item := FRules[Idx];
  if (not Item.IsAutoFixedReversible) or (Trim(Item.UndoToken) = '') then
    Exit(False);
  if Assigned(FOnUndoAutoFix) then
    FOnUndoAutoFix(Self, Item.UndoToken, Item.FindingId);
  Result := True;
end;

function THbGatePanel.SimulateClusterStretch(const AFindingId: string;
  ATargetScope: THbGateScopeLevel): Boolean;
var
  Idx: Integer;
  Item: THbFinding;
begin
  Idx := IndexOfFindingId(AFindingId);
  if Idx < 0 then
    Exit(False);
  Item := FRules[Idx];
  if Trim(Item.ClusterKey) = '' then
    Exit(False);
  Item.ScopeLevel := ATargetScope;
  FRules[Idx] := Item;
  if Assigned(FOnClusterStretch) then
    FOnClusterStretch(Self, Item.ClusterKey, ATargetScope, True);
  Invalidate;
  Result := True;
end;

procedure THbGatePanel.ComputeRowActionRects(const ARowRect: TRect;
  const ARule: THbFinding; out AJumpR, AUndoR, AClusterR: TRect);
var
  CurRight, PillTop, PillBot, PillW: Integer;
begin
  AJumpR := Rect(0, 0, 0, 0);
  AUndoR := Rect(0, 0, 0, 0);
  AClusterR := Rect(0, 0, 0, 0);
  CurRight := ARowRect.Right - ScalePixels(34);
  PillTop := ARowRect.Top + ScalePixels(8);
  PillBot := ARowRect.Top + FRowHeightCollapsed - ScalePixels(8);
  if ARule.JumpRef <> '' then
  begin
    PillW := ScalePixels(88);
    AJumpR := Rect(CurRight - PillW, PillTop, CurRight, PillBot);
    CurRight := AJumpR.Left - ScalePixels(6);
  end;
  if ARule.IsAutoFixedReversible and (Trim(ARule.UndoToken) <> '') then
  begin
    PillW := ScalePixels(96);
    AUndoR := Rect(CurRight - PillW, PillTop, CurRight, PillBot);
    CurRight := AUndoR.Left - ScalePixels(6);
  end;
  if Trim(ARule.ClusterKey) <> '' then
  begin
    PillW := ScalePixels(96);
    AClusterR := Rect(CurRight - PillW, PillTop, CurRight, PillBot);
  end;
end;

procedure THbGatePanel.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  TopOffset, CurY, I, RowH, PadX, RowGap: Integer;
  R: THbFinding;
  RowRect, JumpR, UndoR, ClusterR: TRect;
  Pt: TPoint;
begin
  inherited;
  TopOffset := FPnlSummaryBar.Height + FHeadlineHeight;
  if Y < TopOffset then
    Exit;

  Pt := Point(X, Y);
  PadX := ScalePixels(10);
  RowGap := ScalePixels(6);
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

    RowRect := Rect(PadX, CurY, Width - PadX, CurY + RowH);
    if (Y >= CurY) and (Y < CurY + RowH) then
    begin
      ComputeRowActionRects(RowRect, R, JumpR, UndoR, ClusterR);
      if (UndoR.Width > 0) and PtInRect(UndoR, Pt) and Assigned(FOnUndoAutoFix) then
      begin
        FSelectedFindingId := R.FindingId;
        UpdateSummaryButtons;
        FOnUndoAutoFix(Self, R.UndoToken, R.FindingId);
        Exit;
      end;
      if (ClusterR.Width > 0) and PtInRect(ClusterR, Pt) and Assigned(FOnClusterStretch) then
      begin
        FSelectedFindingId := R.FindingId;
        UpdateSummaryButtons;
        FOnClusterStretch(Self, R.ClusterKey, gslClusterStretch, True);
        Exit;
      end;
      if (JumpR.Width > 0) and PtInRect(JumpR, Pt) and Assigned(FOnJump) then
      begin
        FSelectedFindingId := R.FindingId;
        UpdateSummaryButtons;
        FOnJump(Self, R.JumpRef);
        Exit;
      end;
      ToggleRowExpand(I);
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
  SummaryTop, TopOffset, CurY, I, RowH, RightLimit, PPI: Integer;
  R: THbFinding;
  Stats: THbGateSummaryStats;
  RowRect, HeadRect, JumpR, UndoR, ClusterR: TRect;
  HeadColor: TColor;
  BgCol, BorderCol: TAlphaColor;
  HeadlineStr: string;
  procedure DrawTextLine(const ATxt: string; ARect: TRect; AColor: TAlphaColor; AFlags: UINT);
  begin
    CanvasObj.Font.Color := AlphaColorToColor(AColor);
    DrawTextW(CanvasObj.Handle, PWideChar(ATxt), Length(ATxt), ARect, AFlags);
  end;
begin
  inherited;
  SyncThemeColors;
  Tokens := THbTheme.Tokens;
  CanvasObj := Canvas;
  SummaryTop := FPnlSummaryBar.Height;
  TopOffset := SummaryTop + FHeadlineHeight;
  Stats := ComputeStats;

  CanvasObj.Brush.Style := bsSolid;
  CanvasObj.Brush.Color := AlphaColorToColor(Tokens.Surface);
  CanvasObj.Pen.Color := AlphaColorToColor(Tokens.Border);
  CanvasObj.Pen.Width := 1;
  CanvasObj.Rectangle(0, SummaryTop, Width, Height - FPnlActionSlot.Height);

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
      if not IsRowVisible(R) then Continue;
      if R.IsExpanded then RowH := FRowHeightExpanded else RowH := FRowHeightCollapsed;
      if CurY + RowH > Height - FPnlActionSlot.Height then Break;
      RowRect := Rect(PadX, CurY, Width - PadX, CurY + RowH);
      if SameText(R.FindingId, FSelectedFindingId) and (FSelectedFindingId <> '') then
      begin BgCol := Tokens.Soft; BorderCol := Tokens.FocusRing; end
      else
      begin BgCol := Tokens.SurfaceAlt; BorderCol := Tokens.Border; end;
      DrawWebRoundedSurface(Graphics,
        MakeRect(Single(RowRect.Left), Single(RowRect.Top), Single(RowRect.Width), Single(RowRect.Height)),
        ScaleDIP(6.0), BgCol, BorderCol, 0, IsDark);
      Inc(CurY, RowH + RowGap);
    end;
  finally Graphics.Free; end;

  // Pass 2: Honest summary headline + VCL text and lines
  CanvasObj.Brush.Style := bsClear;
  SetBkMode(CanvasObj.Handle, TRANSPARENT);
  PPI := Max(96, GetControlPPI);

  HeadlineStr := Stats.BuildHonestHeadline;
  if Stats.HasBlockingErrors then HeadColor := AlphaColorToColor(Tokens.Danger)
  else if (Stats.WarningCount > 0) or (Stats.DeferredDebtCount > 0) then HeadColor := AlphaColorToColor(Tokens.Warning)
  else if Stats.IsAllPassed then HeadColor := AlphaColorToColor(Tokens.Success)
  else HeadColor := AlphaColorToColor(Tokens.InkMuted);
  CanvasObj.Font.Name := Tokens.FontFamily;
  CanvasObj.Font.Height := -MulDiv(9, PPI, 72);
  CanvasObj.Font.Style := [fsBold];
  CanvasObj.Font.Color := HeadColor;
  HeadRect := Rect(ScalePixels(14), SummaryTop, Width - ScalePixels(14), TopOffset);
  DrawTextW(CanvasObj.Handle, PWideChar(HeadlineStr), Length(HeadlineStr), HeadRect,
    DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);

  if FRules.Count = 0 then
  begin
    CanvasObj.Font.Height := -MulDiv(10, PPI, 72);
    CanvasObj.Font.Style := [];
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
    if not IsRowVisible(R) then Continue;
    if R.IsExpanded then RowH := FRowHeightExpanded else RowH := FRowHeightCollapsed;
    if CurY + RowH > Height - FPnlActionSlot.Height then Break;

    RowRect := Rect(PadX, CurY, Width - PadX, CurY + RowH);
    var TextPadL := ScalePixels(14);
    var ColGap := ScalePixels(14);
    ComputeRowActionRects(RowRect, R, JumpR, UndoR, ClusterR);
    RightLimit := RowRect.Right - ScalePixels(34);
    if ClusterR.Width > 0 then RightLimit := Min(RightLimit, ClusterR.Left - ScalePixels(8));
    if UndoR.Width > 0 then RightLimit := Min(RightLimit, UndoR.Left - ScalePixels(8));
    if JumpR.Width > 0 then RightLimit := Min(RightLimit, JumpR.Left - ScalePixels(8));

    CanvasObj.Font.Name := 'Consolas';
    CanvasObj.Font.Height := -MulDiv(9, PPI, 72);
    CanvasObj.Font.Style := [fsBold];
    var RuleW := Max(ScalePixels(92), CanvasObj.TextWidth(R.RuleID) + ColGap);
    var RuleR := Rect(RowRect.Left + TextPadL, RowRect.Top, RowRect.Left + TextPadL + RuleW, RowRect.Top + HeaderH);
    DrawTextLine(R.RuleID, RuleR, Tokens.Primary, DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);

    var SevText := GetSeverityBadgeText(R.Severity);
    CanvasObj.Font.Name := Tokens.FontFamily;
    var SevW := Max(ScalePixels(96), CanvasObj.TextWidth(SevText) + ColGap);
    var SevR := Rect(RuleR.Right, RowRect.Top, RuleR.Right + SevW, RowRect.Top + HeaderH);
    DrawTextLine(SevText, SevR, GetSeverityColor(R.Severity), DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);

    CanvasObj.Font.Style := [];
    var TitleR := Rect(SevR.Right, RowRect.Top, Max(SevR.Right + ScalePixels(40), RightLimit), RowRect.Top + HeaderH);
    DrawTextLine(R.Title, TitleR, Tokens.Ink, DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);

    var ChevR := Rect(RowRect.Right - ScalePixels(30), RowRect.Top, RowRect.Right - ScalePixels(10), RowRect.Top + HeaderH);
    if R.IsExpanded then
      DrawTextLine('▲', ChevR, Tokens.InkMuted, DT_CENTER or DT_VCENTER or DT_SINGLELINE)
    else
      DrawTextLine('▼', ChevR, Tokens.InkMuted, DT_CENTER or DT_VCENTER or DT_SINGLELINE);

    if ClusterR.Width > 0 then DrawTextLine('L1⇄L2 扩展', ClusterR, Tokens.Warning, DT_CENTER or DT_VCENTER or DT_SINGLELINE);
    if UndoR.Width > 0 then DrawTextLine('撤销自动修复', UndoR, Tokens.Success, DT_CENTER or DT_VCENTER or DT_SINGLELINE);
    if JumpR.Width > 0 then DrawTextLine('定位溯源 ↗', JumpR, Tokens.Primary, DT_RIGHT or DT_VCENTER or DT_SINGLELINE);

    if R.IsExpanded then
    begin
      var DivY := RowRect.Top + HeaderH;
      CanvasObj.Pen.Color := AlphaColorToColor(Tokens.Border);
      CanvasObj.MoveTo(RowRect.Left + TextPadL, DivY);
      CanvasObj.LineTo(RowRect.Right - TextPadL, DivY);
      var LineH := ScalePixels(24);
      var DetailY := DivY + ScalePixels(8);
      var DetailFlags := DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX;
      DrawTextLine('【为什么触发】 ' + R.ReasonText,
        Rect(RowRect.Left + ScalePixels(20), DetailY, RowRect.Right - TextPadL, DetailY + LineH), Tokens.Ink, DetailFlags);
      Inc(DetailY, LineH + ScalePixels(2));
      if R.FixHint <> '' then
      begin
        DrawTextLine('【修复建议】 ' + R.FixHint,
          Rect(RowRect.Left + ScalePixels(20), DetailY, RowRect.Right - TextPadL, DetailY + LineH), Tokens.Warning, DetailFlags);
        Inc(DetailY, LineH + ScalePixels(2));
      end;
      var LocStr := Trim(R.LocationLabel);
      if LocStr = '' then LocStr := Trim(R.TargetText);
      if LocStr <> '' then
        DrawTextLine('【定位锚点】 ' + LocStr,
          Rect(RowRect.Left + ScalePixels(20), DetailY, RowRect.Right - TextPadL, DetailY + LineH), Tokens.InkMuted, DetailFlags);
    end;
    Inc(CurY, RowH + RowGap);
  end;
end;

end.

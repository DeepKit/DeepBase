{ ============================================================================
  DeepBase.FMX.HB.Gate - Compiler-Style Gate Check Panel for FMX
  
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform FMX)
  Description: Cross-platform FMX twin implementation of THbGatePanel:
               - THbFmxControl vector rendering pipeline
               - Severity summary stats computation & filter
               - Accordion row toggle and jump navigation
  ============================================================================ }

unit DeepBase.FMX.HB.Gate;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  FMX.Types,
  FMX.Controls,
  FMX.Graphics,
  FMX.Layouts,
  FMX.Objects,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Gate.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.Controls;

type
  /// <summary>
  /// THbGatePanel (FMX): Compiler-style gate check panel for FMX.
  /// </summary>
  THbGatePanel = class(THbFmxControl)
  private
    FRules: TList<THbFinding>;
    FFilterSeverity: Integer;
    FSelectedFindingId: string;
    FDataState: THbDataState;
    FExplicitDataState: Boolean;
    FUnverifiedBlindSpotCount: Integer;
    FSprintDeferPolishMode: Boolean;
    FOnJump: THbGateJumpEvent;
    FOnAction: THbGateActionEvent;
    FOnRecheck: TNotifyEvent;
    FOnUndoAutoFix: THbGateUndoAutoFixEvent;
    FOnClusterStretch: THbGateClusterStretchEvent;
    procedure SetFilterSeverity(Value: Integer);
    function GetSelectedIndex: Integer;
    procedure SetSelectedIndex(Value: Integer);
    procedure SetDataState(const Value: THbDataState);
    procedure SetUnverifiedBlindSpotCount(Value: Integer);
    procedure SetSprintDeferPolishMode(Value: Boolean);
    function IsRowVisible(const ARule: THbFinding): Boolean;
  protected
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF; const Tokens: THbTokens); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Single); override;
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

    property Rules: TList<THbFinding> read FRules;
    property FilterSeverity: Integer read FFilterSeverity write SetFilterSeverity;
    property SelectedIndex: Integer read GetSelectedIndex write SetSelectedIndex;
    property SelectedFindingId: string read FSelectedFindingId write FSelectedFindingId;
    property DataState: THbDataState read FDataState write SetDataState;
    property UnverifiedBlindSpotCount: Integer read FUnverifiedBlindSpotCount write SetUnverifiedBlindSpotCount;
    property SprintDeferPolishMode: Boolean read FSprintDeferPolishMode write SetSprintDeferPolishMode;
  published
    property Align;
    property OnJump: THbGateJumpEvent read FOnJump write FOnJump;
    property OnAction: THbGateActionEvent read FOnAction write FOnAction;
    property OnRecheck: TNotifyEvent read FOnRecheck write FOnRecheck;
    property OnUndoAutoFix: THbGateUndoAutoFixEvent read FOnUndoAutoFix write FOnUndoAutoFix;
    property OnClusterStretch: THbGateClusterStretchEvent read FOnClusterStretch write FOnClusterStretch;
  end;

implementation

{ THbGatePanel }

constructor THbGatePanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 750;
  Height := 500;
  FRules := TList<THbFinding>.Create;
  FFilterSeverity := -1;
  FSelectedFindingId := '';
  FDataState := THbDataState.CreateUnloaded('gate');
  FExplicitDataState := False;
  FUnverifiedBlindSpotCount := 0;
  FSprintDeferPolishMode := False;
end;

destructor THbGatePanel.Destroy;
begin
  FRules.Free;
  inherited;
end;

procedure THbGatePanel.SetFilterSeverity(Value: Integer);
begin
  if FFilterSeverity <> Value then
  begin
    FFilterSeverity := Value;
    Repaint;
  end;
end;

function THbGatePanel.GetSelectedIndex: Integer;
var
  I: Integer;
begin
  Result := -1;
  if Trim(FSelectedFindingId) = '' then
    Exit;
  for I := 0 to FRules.Count - 1 do
    if SameText(FRules[I].FindingId, FSelectedFindingId) then
      Exit(I);
end;

procedure THbGatePanel.SetSelectedIndex(Value: Integer);
begin
  if (Value >= 0) and (Value < FRules.Count) then
    FSelectedFindingId := FRules[Value].FindingId
  else
    FSelectedFindingId := '';
  Repaint;
end;

procedure THbGatePanel.SetDataState(const Value: THbDataState);
begin
  FDataState := Value;
  FExplicitDataState := True;
  Repaint;
end;

procedure THbGatePanel.SetUnverifiedBlindSpotCount(Value: Integer);
begin
  FUnverifiedBlindSpotCount := Max(0, Value);
  Repaint;
end;

procedure THbGatePanel.SetSprintDeferPolishMode(Value: Boolean);
begin
  if FSprintDeferPolishMode <> Value then
  begin
    FSprintDeferPolishMode := Value;
    Repaint;
  end;
end;

function THbGatePanel.IsRowVisible(const ARule: THbFinding): Boolean;
begin
  if FSprintDeferPolishMode and ARule.IsPolishCandidate and
     (not ARule.IsBlocking) and (ARule.TrafficLight <> htlRedHardGate) then
    Exit(False);
  if FFilterSeverity < 0 then
    Result := True
  else
    Result := (Ord(ARule.Severity) = FFilterSeverity);
end;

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
  Repaint;
end;

procedure THbGatePanel.ClearRules;
begin
  FRules.Clear;
  FSelectedFindingId := '';
  if not FExplicitDataState then
    FDataState := THbDataState.CreateUnloaded('gate');
  Repaint;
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
    Repaint;
  end;
end;

procedure THbGatePanel.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  CurY: Single;
  I: Integer;
  RowH: Single;
  R: THbFinding;
begin
  inherited;
  if Button <> TMouseButton.mbLeft then
    Exit;

  CurY := 44.0;
  for I := 0 to FRules.Count - 1 do
  begin
    R := FRules[I];
    if not IsRowVisible(R) then
      Continue;

    if R.IsExpanded then
      RowH := 120.0
    else
      RowH := 40.0;

    if (Y >= CurY) and (Y < CurY + RowH) then
    begin
      ToggleRowExpand(I);
      if (R.JumpRef <> '') and (X > Width - 120.0) and Assigned(FOnJump) then
        FOnJump(Self, R.JumpRef);
      Break;
    end;
    CurY := CurY + RowH + 4.0;
  end;
end;

procedure THbGatePanel.DrawHbControl(const Canvas: TCanvas; const ARect: TRectF; const Tokens: THbTokens);
var
  R: THbFinding;
  Stats: THbGateSummaryStats;
  RectFBox: TRectF;
  I: Integer;
  CurY, RowH: Single;
  SevColor: TAlphaColor;
begin
  Stats := ComputeStats;
  Canvas.Fill.Color := Tokens.Surface;
  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.FillRect(ARect, 0, 0, [], 1.0);

  // Top Summary Bar with honest headline
  RectFBox := RectF(ARect.Left, ARect.Top, ARect.Right, ARect.Top + 40.0);
  Canvas.Fill.Color := Tokens.SurfaceAlt;
  Canvas.FillRect(RectFBox, 0, 0, [], 1.0);

  Canvas.Fill.Color := Tokens.Ink;
  Canvas.Font.Size := 13;
  Canvas.Font.Family := Tokens.FontFamily;
  Canvas.FillText(RectF(ARect.Left + 16, ARect.Top + 10, ARect.Right - 16, ARect.Top + 34),
    Stats.BuildHonestHeadline, False, 1.0, [], TTextAlign.Leading);

  CurY := ARect.Top + 44.0;
  for I := 0 to FRules.Count - 1 do
  begin
    R := FRules[I];
    if not IsRowVisible(R) then
      Continue;

    if R.IsExpanded then
      RowH := 120.0
    else
      RowH := 40.0;

    if CurY + RowH > ARect.Bottom then
      Break;

    RectFBox := RectF(ARect.Left + 8.0, CurY, ARect.Right - 8.0, CurY + RowH);
    Canvas.Fill.Color := Tokens.SurfaceAlt;
    Canvas.FillRect(RectFBox, 4.0, 4.0, AllCorners, 1.0);

    case R.Severity of
      sePass:    SevColor := Tokens.Success;
      seNotice:  SevColor := Tokens.Info;
      seWarning: SevColor := Tokens.Warning;
      seError:   SevColor := Tokens.Danger;
    else
      SevColor := Tokens.Info;
    end;

    // Severity badge
    Canvas.Fill.Color := SevColor;
    Canvas.FillRect(RectF(RectFBox.Left + 8, RectFBox.Top + 8, RectFBox.Left + 70, RectFBox.Top + 32), 4.0, 4.0, AllCorners, 1.0);
    Canvas.Fill.Color := Tokens.OnPrimary;
    Canvas.Font.Size := 11;
    Canvas.FillText(RectF(RectFBox.Left + 8, RectFBox.Top + 10, RectFBox.Left + 70, RectFBox.Top + 30), R.RuleID, False, 1.0, [], TTextAlign.Center);

    // Title
    Canvas.Fill.Color := Tokens.Ink;
    Canvas.Font.Size := 12;
    Canvas.FillText(RectF(RectFBox.Left + 80, RectFBox.Top + 10, RectFBox.Right - 80, RectFBox.Top + 30), R.Title, False, 1.0, [], TTextAlign.Leading);

    // Expand details
    if R.IsExpanded then
    begin
      Canvas.Fill.Color := Tokens.InkMuted;
      Canvas.Font.Size := 11;
      Canvas.FillText(RectF(RectFBox.Left + 80, RectFBox.Top + 40, RectFBox.Right - 20, RectFBox.Top + 110),
        '原因: ' + R.ReasonText + #13#10 + '建议: ' + R.FixHint, False, 1.0, [], TTextAlign.Leading);
    end;

    CurY := CurY + RowH + 4.0;
  end;
end;

end.

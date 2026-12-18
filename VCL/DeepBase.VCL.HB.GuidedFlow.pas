{ ============================================================================
  DeepBase.VCL.HB.GuidedFlow - Data-Driven Waterfall x 0..9 Guided Flow Control

  Description: Domain-agnostic template combining THbFacetWaterfall (top
               progression trace) and THbChoiceDeck (bottom 0..9 choices:
               1..7 contextual options, 8 regenerate, 9 free input, 0 back).
               Driven purely by declarative JSON scripts and TFeatureMasteryStore:
               - L0 (fmlNew) opens interactive Waterfall + 0..9 guide; completes -> L1
               - L1..L3 opens target surface directly via OnOpenTargetSurface
               - ReplayGuide forces guide replay from any host panel
               - gfmPersistentDialog persists/resumes turns in DB1 and supports ResetSession
  ============================================================================ }

unit DeepBase.VCL.HB.GuidedFlow;

{$WARN IMPLICIT_STRING_CAST OFF}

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
  System.JSON,
  System.DateUtils,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Forms,
  DeepBase.Interfaces,
  DeepBase.EHAI.Types,
  DeepBase.HB.Core,
  DeepBase.HB.Choice.Types,
  DeepBase.HB.Waterfall.Types,
  DeepBase.FeatureMastery.Types,
  DeepBase.FeatureMastery,
  DeepBase.HB.GuidedFlow.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Waterfall,
  DeepBase.VCL.HB.Choice,
  DeepBase.VCL.HB.RenderInfra;

type
  /// <summary>
  /// Data-driven composite HB component combining THbFacetWaterfall + THbChoiceDeck.
  /// </summary>
  THbGuidedFeatureFlow = class(THbCustomControl)
  private
    FWaterfall: THbFacetWaterfall;
    FChoiceDeck: THbChoiceDeck;
    FFlows: TDictionary<string, THbGuidedFlowSpec>;
    FMasteryStore: TFeatureMasteryStore;
    FOwnsMasteryStore: Boolean;
    FSessionStore: IHbGuidedSessionStore;
    FConfig: IDeepBaseConfig;

    FActiveFeatureId: string;
    FActiveSessionKey: string;
    FCurrentNodeId: string;
    FHasActiveFlow: Boolean;
    FCandidateOffset: Integer;
    FRegenerateCount: Integer;
    FSteps: TList<THbGuidedHistoryStep>;
    FBackStack: TList<string>;
    FEncryptSession: Boolean;

    // 96-DPI base DIP metrics
    FChoiceDeckHeightDip: Single;
    FSplitGapDip: Single;
    FPaddingDip: Single;

    // Events
    FOnFlowAction: THbGuidedFlowActionEvent;
    FOnFlowCompleted: THbGuidedFlowCompletedEvent;
    FOnOpenTargetSurface: THbGuidedOpenTargetSurfaceEvent;
    FOnFreeInputSubmit: THbGuidedFreeInputEvent;
    FOnRegenerateRequested: THbGuidedRegenerateEvent;
    FOnNodeChanged: TNotifyEvent;

    procedure EnsureStores;
    function NowUtcIso: string;
    function EffectiveSessionKey(const ASpec: THbGuidedFlowSpec): string;
    procedure SetChoiceDeckHeightDip(Value: Single);
    procedure SetEncryptSession(Value: Boolean);

    procedure LayoutEmbeddedControls;
    procedure RebuildWaterfallFromSteps;
    procedure RenderCurrentNode;
    procedure PersistCurrentSession;
    procedure StartFlowAtEntry(const ASpec: THbGuidedFlowSpec);
    procedure CompleteCurrentFlow(const AFinalActionId, AFinalPayloadJson: string);

    procedure OnDeckAction(Sender: TObject; const AAction: THbChoiceAction);
    procedure HandleCandidateSelection(AKey: Integer; const AText: string);
    procedure HandleRegenerateAction;
    procedure HandleFreeInputSubmitted(const AInputText: string);
    procedure HandleBackAction;
    function BuildResultJson(const AFinalActionId, AFinalPayloadJson: string): string;
  protected
    procedure SetParent(AParent: TWinControl); override;
    procedure Resize; override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure BindStores(AMasteryStore: TFeatureMasteryStore;
      const AConfig: IDeepBaseConfig = nil; AOwnsMasteryStore: Boolean = False);
    procedure BindSessionStore(const ASessionStore: IHbGuidedSessionStore);

    procedure RegisterFlowJson(const AFeatureID, AJson: string);
    function HasFlow(const AFeatureID: string): Boolean;
    function TryGetFlow(const AFeatureID: string; out ASpec: THbGuidedFlowSpec): Boolean;

    procedure OpenFeature(const AFeatureID: string);
    procedure OpenPersistentDialog(const AFeatureID, ASessionKey: string);
    procedure ReplayGuide(const AFeatureID: string);
    procedure ResetSession(const ASessionKey: string);

    function HandleGuideKey(var Key: Word; Shift: TShiftState): Boolean;
    function GetStepCount: Integer;
    function GetStepsSnapshot: TArray<THbGuidedHistoryStep>;

    property Waterfall: THbFacetWaterfall read FWaterfall;
    property ChoiceDeck: THbChoiceDeck read FChoiceDeck;
    property MasteryStore: TFeatureMasteryStore read FMasteryStore;
    property ActiveFeatureId: string read FActiveFeatureId;
    property ActiveSessionKey: string read FActiveSessionKey write FActiveSessionKey;
    property CurrentNodeId: string read FCurrentNodeId;
    property HasActiveFlow: Boolean read FHasActiveFlow;
    property CandidateOffset: Integer read FCandidateOffset;
    property RegenerateCount: Integer read FRegenerateCount;
    property EncryptSession: Boolean read FEncryptSession write SetEncryptSession default False;
    property ChoiceDeckHeightDip: Single read FChoiceDeckHeightDip write SetChoiceDeckHeightDip;
  published
    property Align;
    property Anchors;
    property Visible;
    property Enabled;

    property OnFlowAction: THbGuidedFlowActionEvent read FOnFlowAction write FOnFlowAction;
    property OnFlowCompleted: THbGuidedFlowCompletedEvent read FOnFlowCompleted write FOnFlowCompleted;
    property OnOpenTargetSurface: THbGuidedOpenTargetSurfaceEvent read FOnOpenTargetSurface write FOnOpenTargetSurface;
    property OnFreeInputSubmit: THbGuidedFreeInputEvent read FOnFreeInputSubmit write FOnFreeInputSubmit;
    property OnRegenerateRequested: THbGuidedRegenerateEvent read FOnRegenerateRequested write FOnRegenerateRequested;
    property OnNodeChanged: TNotifyEvent read FOnNodeChanged write FOnNodeChanged;
  end;

implementation

{ THbGuidedFeatureFlow }

constructor THbGuidedFeatureFlow.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 680;
  Height := 560;
  FChoiceDeckHeightDip := 244.0;
  FSplitGapDip := 8.0;
  FPaddingDip := 8.0;
  FEncryptSession := False;
  FHasActiveFlow := False;
  FCandidateOffset := 0;
  FRegenerateCount := 0;

  FFlows := TDictionary<string, THbGuidedFlowSpec>.Create;
  FSteps := TList<THbGuidedHistoryStep>.Create;
  FBackStack := TList<string>.Create;

  // Top zone: embedded THbFacetWaterfall (parented when host Parent is attached)
  FWaterfall := THbFacetWaterfall.Create(Self);
  FWaterfall.Mode := wmTimeline;
  FWaterfall.SurfaceId := 'HbGuidedFlowWaterfall';

  // Bottom zone: embedded THbChoiceDeck (fixed 0..9 semantics)
  FChoiceDeck := THbChoiceDeck.Create(Self);
  FChoiceDeck.LayoutMode := clmDeck;
  FChoiceDeck.FreeInputMode := fimBuiltIn;
  FChoiceDeck.OnAction := OnDeckAction;

  EnsureStores;
end;

destructor THbGuidedFeatureFlow.Destroy;
begin
  FBackStack.Free; FSteps.Free; FFlows.Free; FSessionStore := nil;
  if FOwnsMasteryStore then FreeAndNil(FMasteryStore) else FMasteryStore := nil;
  inherited Destroy;
end;

procedure THbGuidedFeatureFlow.EnsureStores;
begin
  if FMasteryStore = nil then
  begin
    FMasteryStore := TFeatureMasteryStore.Create(FConfig);
    FOwnsMasteryStore := True;
  end;
  if FSessionStore = nil then
    FSessionStore := THbGuidedSessionStore.Create(FConfig, FEncryptSession);
end;

procedure THbGuidedFeatureFlow.BindStores(AMasteryStore: TFeatureMasteryStore;
  const AConfig: IDeepBaseConfig; AOwnsMasteryStore: Boolean);
begin
  if FOwnsMasteryStore and Assigned(FMasteryStore) and (FMasteryStore <> AMasteryStore) then
    FreeAndNil(FMasteryStore);
  FConfig := AConfig;
  if Assigned(AMasteryStore) then
  begin
    FMasteryStore := AMasteryStore;
    FOwnsMasteryStore := AOwnsMasteryStore;
  end
  else
  begin
    FMasteryStore := TFeatureMasteryStore.Create(FConfig);
    FOwnsMasteryStore := True;
  end;
  FSessionStore := THbGuidedSessionStore.Create(FConfig, FEncryptSession);
end;

procedure THbGuidedFeatureFlow.BindSessionStore(const ASessionStore: IHbGuidedSessionStore);
begin
  FSessionStore := ASessionStore;
  if Assigned(FSessionStore) then FSessionStore.SetEncryptPayload(FEncryptSession);
end;

function THbGuidedFeatureFlow.NowUtcIso: string;
begin
  Result := DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True);
end;

function THbGuidedFeatureFlow.EffectiveSessionKey(const ASpec: THbGuidedFlowSpec): string;
begin
  if Trim(FActiveSessionKey) <> '' then Result := Trim(FActiveSessionKey)
  else Result := 'dialog.' + ASpec.FeatureId;
end;

procedure THbGuidedFeatureFlow.SetChoiceDeckHeightDip(Value: Single);
var
  Clamped: Single;
begin
  Clamped := Max(140.0, Value);
  if Abs(FChoiceDeckHeightDip - Clamped) > 0.1 then
  begin
    FChoiceDeckHeightDip := Clamped;
    LayoutEmbeddedControls;
  end;
end;

procedure THbGuidedFeatureFlow.SetEncryptSession(Value: Boolean);
begin
  FEncryptSession := Value;
  if Assigned(FSessionStore) then
    FSessionStore.SetEncryptPayload(Value);
end;

procedure THbGuidedFeatureFlow.SetParent(AParent: TWinControl);
begin
  inherited SetParent(AParent);
  if (AParent <> nil) and (not (csDestroying in ComponentState)) then
  begin
    if Assigned(FWaterfall) then
    begin
      if FWaterfall.Parent <> Self then
        FWaterfall.Parent := Self;
      FWaterfall.ShowLeftRail := False;
      FWaterfall.ShowInspector := False;
      FWaterfall.ShowToolbar := False;
    end;
    if Assigned(FChoiceDeck) and (FChoiceDeck.Parent <> Self) then
      FChoiceDeck.Parent := Self;
    LayoutEmbeddedControls;
  end;
end;

procedure THbGuidedFeatureFlow.LayoutEmbeddedControls;
var
  PadPx, GapPx, DeckH, WfH: Integer;
begin
  if (FWaterfall = nil) or (FChoiceDeck = nil) or
     (Parent = nil) or (csDestroying in ComponentState) then
    Exit;

  PadPx := Max(4, ScalePixels(FPaddingDip));
  GapPx := Max(4, ScalePixels(FSplitGapDip));
  DeckH := Min(Max(120, ScalePixels(FChoiceDeckHeightDip)), Max(120, ClientHeight - PadPx * 2 - 120));
  WfH := Max(80, ClientHeight - PadPx * 2 - GapPx - DeckH);

  FWaterfall.SetBounds(PadPx, PadPx, Max(80, ClientWidth - PadPx * 2), WfH);
  FChoiceDeck.SetBounds(PadPx, PadPx + WfH + GapPx,
    Max(80, ClientWidth - PadPx * 2), DeckH);
end;

procedure THbGuidedFeatureFlow.Resize;
begin
  inherited;
  LayoutEmbeddedControls;
end;

procedure THbGuidedFeatureFlow.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  LayoutEmbeddedControls;
end;

procedure THbGuidedFeatureFlow.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbGuidedFeatureFlow.Paint;
var
  Tokens: THbTokens;
  Scope: THbPaintScope;
  BgR: TGPRectF;
begin
  Tokens := GetTokens;
  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    BgR := MakeRect(0.0, 0.0, Max(1.0, Single(ClientWidth)), Max(1.0, Single(ClientHeight)));
    Scope.Graphics.FillRectangle(
      THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(GetContainerBgColor)), BgR);
  finally
    Scope.EndPaint;
  end;
end;

procedure THbGuidedFeatureFlow.RegisterFlowJson(const AFeatureID, AJson: string);
var
  CleanId, Err: string;
  Spec: THbGuidedFlowSpec;
begin
  CleanId := Trim(AFeatureID);
  if CleanId = '' then
    raise EHbGuidedFlowException.Create('FeatureID cannot be empty');

  if not THbGuidedFlowSpec.ParseJson(AJson, Spec, Err) then
    raise EHbGuidedFlowException.CreateFmt('Invalid GuidedFlow JSON for "%s": %s', [CleanId, Err]);

  if not SameText(Spec.FeatureId, CleanId) then
    raise EHbGuidedFlowException.CreateFmt(
      'Flow JSON feature_id "%s" does not match registered "%s"', [Spec.FeatureId, CleanId]);

  FFlows.AddOrSetValue(LowerCase(CleanId), Spec);
end;

function THbGuidedFeatureFlow.HasFlow(const AFeatureID: string): Boolean;
begin
  Result := FFlows.ContainsKey(LowerCase(Trim(AFeatureID)));
end;

function THbGuidedFeatureFlow.TryGetFlow(const AFeatureID: string;
  out ASpec: THbGuidedFlowSpec): Boolean;
begin
  Result := FFlows.TryGetValue(LowerCase(Trim(AFeatureID)), ASpec);
end;

procedure THbGuidedFeatureFlow.RebuildWaterfallFromSteps;
var
  I: Integer;
  Step: THbGuidedHistoryStep;
  SummaryText: string;
  StateKind: THbWaterfallItemState;
  Tone: THbBadgeTone;
begin
  if FWaterfall = nil then
    Exit;

  FWaterfall.BeginUpdate;
  try
    FWaterfall.Clear;
    for I := 0 to FSteps.Count - 1 do
    begin
      Step := FSteps[I];
      SummaryText := Step.Summary;
      if Step.SelectedText <> '' then
      begin
        if SummaryText <> '' then
          SummaryText := SummaryText + ' -> ' + Step.SelectedText
        else
          SummaryText := Step.SelectedText;
      end;
      if Step.IsCompleted then
      begin
        StateKind := wisCompleted;
        Tone := btSuccess;
      end
      else
      begin
        StateKind := wisActive;
        Tone := btBrand;
      end;
      FWaterfall.AddCard(Step.CardId, Step.NodeId, Step.NodeId, Step.Title,
        SummaryText, Step.Detail, '', StateKind, Tone);
    end;
  finally
    FWaterfall.EndUpdate;
  end;

  if FSteps.Count > 0 then
  begin
    FWaterfall.SelectCard(FSteps[FSteps.Count - 1].CardId);
    FWaterfall.ScrollToCard(FSteps[FSteps.Count - 1].CardId);
  end;
end;

procedure THbGuidedFeatureFlow.RenderCurrentNode;
var
  Spec: THbGuidedFlowSpec;
  Node: THbGuidedNodeSpec;
  I: Integer;
  C: THbGuidedChoiceSpec;
  HasBack: Boolean;
begin
  if not TryGetFlow(FActiveFeatureId, Spec) then
    Exit;
  if not Spec.FindNode(FCurrentNodeId, Node) then
    Exit;

  FChoiceDeck.Clear;
  FChoiceDeck.ContextTitle := Node.CardTitle;
  FChoiceDeck.StepInfo := Format('%d', [FSteps.Count]);

  for I := 0 to High(Node.Choices) do
  begin
    C := Node.Choices[I];
    FChoiceDeck.AddOption(C.Key, C.ChoiceLabel, C.Description, C.Recommended,
      NativeInt(C.Key));
  end;

  HasBack := Node.AllowBack and (FBackStack.Count > 0);
  FChoiceDeck.AddStandardControls(Node.AllowRegenerate, Node.AllowFreeInput, HasBack);
  FChoiceDeck.Invalidate;
end;

procedure THbGuidedFeatureFlow.StartFlowAtEntry(const ASpec: THbGuidedFlowSpec);
var
  EntryNode: THbGuidedNodeSpec;
  Step: THbGuidedHistoryStep;
begin
  FActiveFeatureId := ASpec.FeatureId;
  FCurrentNodeId := ASpec.EntryNodeId;
  FHasActiveFlow := True;
  FCandidateOffset := 0;
  FRegenerateCount := 0;
  FSteps.Clear;
  FBackStack.Clear;

  if ASpec.FindNode(ASpec.EntryNodeId, EntryNode) then
  begin
    Step := Default(THbGuidedHistoryStep);
    Step.CardId := Format('step_%d_%s', [1, EntryNode.NodeId]);
    Step.NodeId := EntryNode.NodeId;
    Step.Title := EntryNode.CardTitle;
    Step.Summary := EntryNode.CardSummary;
    Step.Detail := EntryNode.CardDetail;
    Step.TimestampUtc := NowUtcIso;
    Step.IsCompleted := False;
    FSteps.Add(Step);
  end;

  RebuildWaterfallFromSteps;
  RenderCurrentNode;
  if Assigned(FOnNodeChanged) then
    FOnNodeChanged(Self);
end;

procedure THbGuidedFeatureFlow.PersistCurrentSession;
var
  Spec: THbGuidedFlowSpec;
  State: THbGuidedSessionState;
begin
  EnsureStores;
  if (not FHasActiveFlow) or (not TryGetFlow(FActiveFeatureId, Spec)) then
    Exit;
  if Spec.Mode <> gfmPersistentDialog then
    Exit;

  State := Default(THbGuidedSessionState);
  State.SessionKey := EffectiveSessionKey(Spec);
  State.FeatureId := Spec.FeatureId;
  State.FlowId := Spec.FlowId;
  State.CurrentNodeId := FCurrentNodeId;
  State.CandidateOffset := FCandidateOffset;
  State.RegenerateCount := FRegenerateCount;
  State.Completed := False;
  State.Steps := FSteps.ToArray;
  State.BackStack := FBackStack.ToArray;
  FSessionStore.SaveSession(State);
end;

procedure THbGuidedFeatureFlow.OpenFeature(const AFeatureID: string);
var
  Spec: THbGuidedFlowSpec;
  Level: TFeatureMasteryLevel;
begin
  EnsureStores;
  if not TryGetFlow(AFeatureID, Spec) then
    raise EHbGuidedFlowException.CreateFmt('Flow not registered for feature "%s"', [AFeatureID]);

  if Spec.Mode = gfmPersistentDialog then
  begin
    OpenPersistentDialog(Spec.FeatureId, EffectiveSessionKey(Spec));
    Exit;
  end;

  Level := FMasteryStore.GetLevel(Spec.FeatureId);
  if Level = fmlNew then
    StartFlowAtEntry(Spec)
  else
  begin
    FHasActiveFlow := False;
    if Assigned(FOnOpenTargetSurface) then
      FOnOpenTargetSurface(Self, Spec.FeatureId, Level <> fmlNew);
  end;
end;

procedure THbGuidedFeatureFlow.OpenPersistentDialog(const AFeatureID, ASessionKey: string);
var
  Spec: THbGuidedFlowSpec;
  LNode: THbGuidedNodeSpec;
  Saved: THbGuidedSessionState;
  I: Integer;
begin
  EnsureStores;
  if not TryGetFlow(AFeatureID, Spec) then
    raise EHbGuidedFlowException.CreateFmt('Flow not registered for feature "%s"', [AFeatureID]);

  if Trim(ASessionKey) <> '' then
    FActiveSessionKey := Trim(ASessionKey);

  if FSessionStore.LoadSession(EffectiveSessionKey(Spec), Saved) and
     SameText(Saved.FeatureId, Spec.FeatureId) and
     Spec.FindNode(Saved.CurrentNodeId, LNode) then
  begin
    FActiveFeatureId := Spec.FeatureId;
    FCurrentNodeId := Saved.CurrentNodeId;
    FCandidateOffset := Saved.CandidateOffset;
    FRegenerateCount := Saved.RegenerateCount;
    FHasActiveFlow := True;

    FSteps.Clear;
    for I := 0 to High(Saved.Steps) do
      FSteps.Add(Saved.Steps[I]);
    FBackStack.Clear;
    for I := 0 to High(Saved.BackStack) do
      FBackStack.Add(Saved.BackStack[I]);

    RebuildWaterfallFromSteps;
    RenderCurrentNode;
    if Assigned(FOnNodeChanged) then
      FOnNodeChanged(Self);
  end
  else
  begin
    StartFlowAtEntry(Spec);
    PersistCurrentSession;
  end;
end;

procedure THbGuidedFeatureFlow.ReplayGuide(const AFeatureID: string);
var
  Spec: THbGuidedFlowSpec;
begin
  EnsureStores;
  if not TryGetFlow(AFeatureID, Spec) then
    raise EHbGuidedFlowException.CreateFmt('Flow not registered for feature "%s"', [AFeatureID]);

  StartFlowAtEntry(Spec);
  if Spec.Mode = gfmPersistentDialog then
    PersistCurrentSession;
end;

procedure THbGuidedFeatureFlow.ResetSession(const ASessionKey: string);
var
  CleanKey: string;
  Spec: THbGuidedFlowSpec;
begin
  EnsureStores;
  CleanKey := Trim(ASessionKey);
  if CleanKey = '' then
    Exit;

  FSessionStore.ResetSession(CleanKey);
  if FHasActiveFlow and
     (SameText(FActiveSessionKey, CleanKey) or
      ((Trim(FActiveSessionKey) = '') and SameText('dialog.' + FActiveFeatureId, CleanKey))) then
  begin
    if TryGetFlow(FActiveFeatureId, Spec) then
    begin
      StartFlowAtEntry(Spec);
      if Spec.Mode = gfmPersistentDialog then
        PersistCurrentSession;
    end;
  end;
end;

function THbGuidedFeatureFlow.BuildResultJson(const AFinalActionId,
  AFinalPayloadJson: string): string;
var
  Obj, StepObj: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
begin
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('feature_id', FActiveFeatureId);
    Obj.AddPair('final_node_id', FCurrentNodeId);
    Obj.AddPair('final_action_id', AFinalActionId);
    if AFinalPayloadJson <> '' then
      Obj.AddPair('final_payload', AFinalPayloadJson);
    Arr := TJSONArray.Create;
    for I := 0 to FSteps.Count - 1 do
    begin
      StepObj := TJSONObject.Create;
      StepObj.AddPair('node_id', FSteps[I].NodeId);
      StepObj.AddPair('selected_key', TJSONNumber.Create(FSteps[I].SelectedKey));
      StepObj.AddPair('selected_text', FSteps[I].SelectedText);
      StepObj.AddPair('action_id', FSteps[I].ActionId);
      Arr.AddElement(StepObj);
    end;
    Obj.AddPair('steps', Arr);
    Result := Obj.ToJSON;
  finally
    Obj.Free;
  end;
end;

procedure THbGuidedFeatureFlow.CompleteCurrentFlow(const AFinalActionId,
  AFinalPayloadJson: string);
var
  Spec: THbGuidedFlowSpec;
  ResultJson: string;
begin
  EnsureStores;
  if not TryGetFlow(FActiveFeatureId, Spec) then
    Exit;

  ResultJson := BuildResultJson(AFinalActionId, AFinalPayloadJson);
  if Spec.Mode = gfmFeatureGuide then
  begin
    FMasteryStore.MarkGuideCompleted(Spec.FeatureId);
    FHasActiveFlow := False;
  end
  else
    PersistCurrentSession;

  if Assigned(FOnFlowCompleted) then
    FOnFlowCompleted(Self, Spec.FeatureId, ResultJson);
end;

procedure THbGuidedFeatureFlow.HandleCandidateSelection(AKey: Integer;
  const AText: string);
var
  Spec: THbGuidedFlowSpec;
  CurNode, NextNode: THbGuidedNodeSpec;
  Choice: THbGuidedChoiceSpec;
  CurStep, NextStep: THbGuidedHistoryStep;
begin
  if (not FHasActiveFlow) or (not TryGetFlow(FActiveFeatureId, Spec)) then
    Exit;
  if not Spec.FindNode(FCurrentNodeId, CurNode) then
    Exit;
  if not CurNode.FindChoiceByKey(AKey, Choice) then
    Exit;

  if FSteps.Count > 0 then
  begin
    CurStep := FSteps[FSteps.Count - 1];
    CurStep.SelectedKey := Choice.Key;
    CurStep.SelectedText := Choice.ChoiceLabel;
    CurStep.ActionId := Choice.EmitActionId;
    CurStep.PayloadJson := Choice.EmitPayloadJson;
    CurStep.TimestampUtc := NowUtcIso;
    CurStep.IsCompleted := True;
    FSteps[FSteps.Count - 1] := CurStep;
  end;

  if (Choice.EmitActionId <> '') and Assigned(FOnFlowAction) then
    FOnFlowAction(Self, Spec.FeatureId, Choice.EmitActionId, Choice.EmitPayloadJson);

  if (Choice.NextNodeId <> '') and Spec.FindNode(Choice.NextNodeId, NextNode) then
  begin
    FBackStack.Add(FCurrentNodeId);
    FCurrentNodeId := NextNode.NodeId;
    FCandidateOffset := 0;

    NextStep := Default(THbGuidedHistoryStep);
    NextStep.CardId := Format('step_%d_%s', [FSteps.Count + 1, NextNode.NodeId]);
    NextStep.NodeId := NextNode.NodeId;
    NextStep.Title := NextNode.CardTitle;
    NextStep.Summary := NextNode.CardSummary;
    NextStep.Detail := NextNode.CardDetail;
    NextStep.TimestampUtc := NowUtcIso;
    NextStep.IsCompleted := NextNode.IsTerminal;
    FSteps.Add(NextStep);

    RebuildWaterfallFromSteps;
    RenderCurrentNode;
    if Spec.Mode = gfmPersistentDialog then
      PersistCurrentSession;
    if Assigned(FOnNodeChanged) then
      FOnNodeChanged(Self);

    if NextNode.IsTerminal and (Length(NextNode.Choices) = 0) then
      CompleteCurrentFlow(Choice.EmitActionId, Choice.EmitPayloadJson);
  end
  else
  begin
    RebuildWaterfallFromSteps;
    CompleteCurrentFlow(Choice.EmitActionId, Choice.EmitPayloadJson);
  end;
end;

procedure THbGuidedFeatureFlow.HandleRegenerateAction;
var
  Handled: Boolean;
begin
  if not FHasActiveFlow then
    Exit;
  Inc(FRegenerateCount);
  Inc(FCandidateOffset);
  Handled := False;
  if Assigned(FOnRegenerateRequested) then
    FOnRegenerateRequested(Self, FActiveFeatureId, FCurrentNodeId, Handled);
  if not Handled then
    RenderCurrentNode;
  PersistCurrentSession;
end;

procedure THbGuidedFeatureFlow.HandleFreeInputSubmitted(const AInputText: string);
var
  Spec: THbGuidedFlowSpec;
  Handled: Boolean;
  CurStep: THbGuidedHistoryStep;
  PayloadObj: TJSONObject;
  PayloadJson: string;
begin
  if (not FHasActiveFlow) or (Trim(AInputText) = '') then
    Exit;
  if not TryGetFlow(FActiveFeatureId, Spec) then
    Exit;

  PayloadObj := TJSONObject.Create;
  try
    PayloadObj.AddPair('node_id', FCurrentNodeId);
    PayloadObj.AddPair('text', AInputText);
    PayloadJson := PayloadObj.ToJSON;
  finally
    PayloadObj.Free;
  end;

  if FSteps.Count > 0 then
  begin
    CurStep := FSteps[FSteps.Count - 1];
    CurStep.SelectedKey := 9;
    CurStep.SelectedText := AInputText;
    CurStep.ActionId := 'free_input';
    CurStep.PayloadJson := PayloadJson;
    CurStep.TimestampUtc := NowUtcIso;
    CurStep.IsCompleted := True;
    FSteps[FSteps.Count - 1] := CurStep;
    RebuildWaterfallFromSteps;
  end;

  Handled := False;
  if Assigned(FOnFreeInputSubmit) then
    FOnFreeInputSubmit(Self, FActiveFeatureId, FCurrentNodeId, AInputText, Handled);

  if (not Handled) and Assigned(FOnFlowAction) then
    FOnFlowAction(Self, FActiveFeatureId, 'free_input', PayloadJson);

  if Spec.Mode = gfmPersistentDialog then
    PersistCurrentSession;
end;

procedure THbGuidedFeatureFlow.HandleBackAction;
var
  PrevNodeId: string;
  CurStep: THbGuidedHistoryStep;
begin
  if (not FHasActiveFlow) or (FBackStack.Count = 0) then
    Exit;

  PrevNodeId := FBackStack[FBackStack.Count - 1];
  FBackStack.Delete(FBackStack.Count - 1);

  if FSteps.Count > 1 then
    FSteps.Delete(FSteps.Count - 1);
  if FSteps.Count > 0 then
  begin
    CurStep := FSteps[FSteps.Count - 1];
    CurStep.SelectedKey := 0;
    CurStep.SelectedText := '';
    CurStep.ActionId := '';
    CurStep.PayloadJson := '';
    CurStep.IsCompleted := False;
    FSteps[FSteps.Count - 1] := CurStep;
  end;

  FCurrentNodeId := PrevNodeId;
  FCandidateOffset := 0;
  RebuildWaterfallFromSteps;
  RenderCurrentNode;
  PersistCurrentSession;
  if Assigned(FOnNodeChanged) then
    FOnNodeChanged(Self);
end;

procedure THbGuidedFeatureFlow.OnDeckAction(Sender: TObject;
  const AAction: THbChoiceAction);
begin
  case AAction.Kind of
    cakCandidate:
      HandleCandidateSelection(AAction.Key, AAction.Text);
    cakRegenerate:
      HandleRegenerateAction;
    cakFreeInput:
      if (AAction.Profile = eipProvide) and (Trim(AAction.Text) <> '') then
        HandleFreeInputSubmitted(AAction.Text);
    cakBack:
      HandleBackAction;
  end;
end;

function THbGuidedFeatureFlow.HandleGuideKey(var Key: Word;
  Shift: TShiftState): Boolean;
begin
  if FChoiceDeck <> nil then
    Result := FChoiceDeck.HandleExternalKey(Key, Shift)
  else
    Result := False;
end;

function THbGuidedFeatureFlow.GetStepCount: Integer;
begin
  Result := FSteps.Count;
end;

function THbGuidedFeatureFlow.GetStepsSnapshot: TArray<THbGuidedHistoryStep>;
begin
  Result := FSteps.ToArray;
end;

end.

{ 1. 复用检查：现有最近邻是 DeepBase/VCL/DeepBase.VCL.HB.GuidedFlow.pas:THbGuidedFeatureFlow 与 DeepBase/Core/DeepBase.HB.GuidedFlow.Types.pas:THbGuidedFlowSpec（实际读取）。
  2. 不复用理由：VCL 版本组合 VCL THbFacetWaterfall + THbChoiceDeck，无法跨平台用于 FMX；核心类型只含 JSON Schema 与会话接口，不包含 FMX 复合控件编排。
  3. 落位：DeepBase/FMX/ 既有 Layout 条目（同级 DeepBase.FMX.HB.Waterfall.pas / Choice.pas）。 }

unit DeepBase.FMX.HB.GuidedFlow;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.JSON,
  System.DateUtils,
  System.Generics.Collections,
  FMX.Types,
  FMX.Controls,
  FMX.Graphics,
  DeepBase.Interfaces,
  DeepBase.EHAI.Types,
  DeepBase.HB.Core,
  DeepBase.HB.Choice.Types,
  DeepBase.HB.Waterfall.Types,
  DeepBase.FeatureMastery.Types,
  DeepBase.FeatureMastery,
  DeepBase.HB.GuidedFlow.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.Controls,
  DeepBase.FMX.HB.Controls.Primitives,
  DeepBase.FMX.HB.Waterfall,
  DeepBase.FMX.HB.Choice;

type
  /// <summary>
  /// Data-driven FMX composite component combining THbFmxFacetWaterfall and
  /// THbFmxChoiceDeck driven by THbGuidedFlowSpec JSON + TFeatureMasteryStore:
  /// - fmlNew (L0) launches interactive guide and promotes to fmlBeginner (L1)
  /// - fmlBeginner..fmlExpert (L1..L3) opens target surface via OnOpenTargetSurface
  /// - Supports ReplayGuide, ResetSession, and persistent dialog sessions.
  /// </summary>
  THbFmxGuidedFeatureFlow = class(THbFmxControl)
  private
    FWaterfall: THbFmxFacetWaterfall;
    FChoiceDeck: THbFmxChoiceDeck;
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

    FChoiceDeckHeightDip: Single;
    FSplitGapDip: Single;
    FPaddingDip: Single;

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
    procedure Resize; override;
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF;
      const Tokens: THbTokens); override;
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

    function HandleGuideKey(var Key: Word; var KeyChar: WideChar;
      Shift: TShiftState): Boolean;
    function GetStepCount: Integer;
    function GetStepsSnapshot: TArray<THbGuidedHistoryStep>;

    property Waterfall: THbFmxFacetWaterfall read FWaterfall;
    property ChoiceDeck: THbFmxChoiceDeck read FChoiceDeck;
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
    property Enabled;
    property TabOrder;
    property TabStop;
    property Visible;

    property OnFlowAction: THbGuidedFlowActionEvent
      read FOnFlowAction write FOnFlowAction;
    property OnFlowCompleted: THbGuidedFlowCompletedEvent
      read FOnFlowCompleted write FOnFlowCompleted;
    property OnOpenTargetSurface: THbGuidedOpenTargetSurfaceEvent
      read FOnOpenTargetSurface write FOnOpenTargetSurface;
    property OnFreeInputSubmit: THbGuidedFreeInputEvent
      read FOnFreeInputSubmit write FOnFreeInputSubmit;
    property OnRegenerateRequested: THbGuidedRegenerateEvent
      read FOnRegenerateRequested write FOnRegenerateRequested;
    property OnNodeChanged: TNotifyEvent read FOnNodeChanged write FOnNodeChanged;
  end;

  THbGuidedFeatureFlow = THbFmxGuidedFeatureFlow;

implementation

{ THbFmxGuidedFeatureFlow }

constructor THbFmxGuidedFeatureFlow.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FFlows := TDictionary<string, THbGuidedFlowSpec>.Create;
  FSteps := TList<THbGuidedHistoryStep>.Create;
  FBackStack := TList<string>.Create;
  FChoiceDeckHeightDip := 220.0;
  FSplitGapDip := 8.0;
  FPaddingDip := 8.0;
  FEncryptSession := False;
  FOwnsMasteryStore := False;
  FHasActiveFlow := False;
  CanFocus := True;
  TabStop := True;
  Cursor := crHandPoint;

  FWaterfall := THbFmxFacetWaterfall.Create(Self);
  FWaterfall.Parent := Self;
  FWaterfall.Stored := False;

  FChoiceDeck := THbFmxChoiceDeck.Create(Self);
  FChoiceDeck.Parent := Self;
  FChoiceDeck.Stored := False;
  FChoiceDeck.OnAction := OnDeckAction;

  Width := 680;
  Height := 480;
  LayoutEmbeddedControls;
end;

destructor THbFmxGuidedFeatureFlow.Destroy;
begin
  if FOwnsMasteryStore then
    FreeAndNil(FMasteryStore);
  FSessionStore := nil;
  FreeAndNil(FBackStack);
  FreeAndNil(FSteps);
  FreeAndNil(FFlows);
  inherited Destroy;
end;

procedure THbFmxGuidedFeatureFlow.EnsureStores;
begin
  if FMasteryStore = nil then
  begin
    FMasteryStore := TFeatureMasteryStore.Create(FConfig);
    FOwnsMasteryStore := True;
  end;
  if FSessionStore = nil then
    FSessionStore := THbGuidedSessionStore.Create(FConfig, FEncryptSession);
end;

procedure THbFmxGuidedFeatureFlow.BindStores(AMasteryStore: TFeatureMasteryStore;
  const AConfig: IDeepBaseConfig; AOwnsMasteryStore: Boolean);
begin
  if FOwnsMasteryStore and (FMasteryStore <> AMasteryStore) then
    FreeAndNil(FMasteryStore);
  FMasteryStore := AMasteryStore;
  FOwnsMasteryStore := AOwnsMasteryStore;
  FConfig := AConfig;
  FSessionStore := THbGuidedSessionStore.Create(FConfig, FEncryptSession);
end;

procedure THbFmxGuidedFeatureFlow.BindSessionStore(
  const ASessionStore: IHbGuidedSessionStore);
begin
  FSessionStore := ASessionStore;
  if FSessionStore <> nil then
    FSessionStore.SetEncryptPayload(FEncryptSession);
end;

procedure THbFmxGuidedFeatureFlow.SetChoiceDeckHeightDip(Value: Single);
begin
  if Value < 120.0 then
    Value := 120.0;
  if Abs(FChoiceDeckHeightDip - Value) > 0.1 then
  begin
    FChoiceDeckHeightDip := Value;
    LayoutEmbeddedControls;
  end;
end;

procedure THbFmxGuidedFeatureFlow.SetEncryptSession(Value: Boolean);
begin
  FEncryptSession := Value;
  if FSessionStore <> nil then
    FSessionStore.SetEncryptPayload(Value);
end;

procedure THbFmxGuidedFeatureFlow.Resize;
begin
  inherited Resize;
  LayoutEmbeddedControls;
end;

procedure THbFmxGuidedFeatureFlow.LayoutEmbeddedControls;
var
  LDeckH, LTopH, LContentW: Single;
begin
  if (FWaterfall = nil) or (FChoiceDeck = nil) then
    Exit;
  LContentW := Max(120.0, Width - FPaddingDip * 2.0);
  LDeckH := Min(FChoiceDeckHeightDip, Max(120.0, Height * 0.55));
  LTopH := Max(80.0, Height - FPaddingDip * 2.0 - FSplitGapDip - LDeckH);
  FWaterfall.SetBounds(FPaddingDip, FPaddingDip, LContentW, LTopH);
  FChoiceDeck.SetBounds(FPaddingDip, FPaddingDip + LTopH + FSplitGapDip,
    LContentW, LDeckH);
end;

function THbFmxGuidedFeatureFlow.NowUtcIso: string;
begin
  Result := DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True);
end;

function THbFmxGuidedFeatureFlow.EffectiveSessionKey(
  const ASpec: THbGuidedFlowSpec): string;
begin
  if Trim(FActiveSessionKey) <> '' then
    Result := Trim(FActiveSessionKey)
  else
    Result := ASpec.FeatureId + '.' + ASpec.FlowId;
end;

procedure THbFmxGuidedFeatureFlow.RegisterFlowJson(const AFeatureID,
  AJson: string);
var
  LSpec: THbGuidedFlowSpec;
  LErr, LKey: string;
begin
  if not THbGuidedFlowSpec.ParseJson(AJson, LSpec, LErr) then
    raise EHbGuidedFlowException.Create('Invalid GuidedFlow JSON: ' + LErr);
  LKey := LowerCase(Trim(AFeatureID));
  if LKey = '' then
    LKey := LowerCase(Trim(LSpec.FeatureId));
  FFlows.AddOrSetValue(LKey, LSpec);
end;

function THbFmxGuidedFeatureFlow.HasFlow(const AFeatureID: string): Boolean;
begin
  Result := FFlows.ContainsKey(LowerCase(Trim(AFeatureID)));
end;

function THbFmxGuidedFeatureFlow.TryGetFlow(const AFeatureID: string;
  out ASpec: THbGuidedFlowSpec): Boolean;
begin
  Result := FFlows.TryGetValue(LowerCase(Trim(AFeatureID)), ASpec);
end;

procedure THbFmxGuidedFeatureFlow.RebuildWaterfallFromSteps;
var
  I: Integer;
  LStep: THbGuidedHistoryStep;
begin
  FWaterfall.Items.Clear;
  FWaterfall.Facets.Clear;
  FWaterfall.AddFacet('flow', '流程轨迹', FSteps.Count);
  for I := 0 to FSteps.Count - 1 do
  begin
    LStep := FSteps[I];
    FWaterfall.AddCard(LStep.CardId, 'flow', '流程轨迹', LStep.Title,
      LStep.Summary);
  end;
  FWaterfall.Repaint;
end;

procedure THbFmxGuidedFeatureFlow.RenderCurrentNode;
var
  LSpec: THbGuidedFlowSpec;
  LNode: THbGuidedNodeSpec;
  I, LCount: Integer;
  LChoice: THbGuidedChoiceSpec;
begin
  if (not FHasActiveFlow) or (not TryGetFlow(FActiveFeatureId, LSpec)) then
    Exit;
  if not LSpec.FindNode(FCurrentNodeId, LNode) then
    Exit;

  FChoiceDeck.Clear;
  FChoiceDeck.ContextTitle := LNode.CardTitle;
  FChoiceDeck.StepInfo := Format('%d 步', [FSteps.Count + 1]);
  LCount := Length(LNode.Choices);
  if LCount > 0 then
  begin
    for I := 0 to LCount - 1 do
    begin
      LChoice := LNode.Choices[(I + FCandidateOffset) mod LCount];
      FChoiceDeck.AddOption(I + 1, LChoice.ChoiceLabel, LChoice.Description,
        LChoice.Recommended, LChoice.Key);
    end;
  end;
  FChoiceDeck.AddStandardControls(LNode.AllowRegenerate, LNode.AllowFreeInput,
    LNode.AllowBack and (FBackStack.Count > 0));
  FChoiceDeck.ResetToReady;

  RebuildWaterfallFromSteps;
  if Assigned(FOnNodeChanged) then
    FOnNodeChanged(Self);
  Repaint;
end;

procedure THbFmxGuidedFeatureFlow.PersistCurrentSession;
var
  LSpec: THbGuidedFlowSpec;
  LState: THbGuidedSessionState;
begin
  EnsureStores;
  if (not TryGetFlow(FActiveFeatureId, LSpec)) then
    Exit;
  if (LSpec.Mode <> gfmPersistentDialog) and (Trim(FActiveSessionKey) = '') then
    Exit;
  LState := Default(THbGuidedSessionState);
  LState.SessionKey := EffectiveSessionKey(LSpec);
  LState.FeatureId := LSpec.FeatureId;
  LState.FlowId := LSpec.FlowId;
  LState.CurrentNodeId := FCurrentNodeId;
  LState.CandidateOffset := FCandidateOffset;
  LState.RegenerateCount := FRegenerateCount;
  LState.Completed := not FHasActiveFlow;
  LState.Steps := FSteps.ToArray;
  LState.BackStack := FBackStack.ToArray;
  FSessionStore.SaveSession(LState);
end;

procedure THbFmxGuidedFeatureFlow.StartFlowAtEntry(
  const ASpec: THbGuidedFlowSpec);
begin
  FActiveFeatureId := ASpec.FeatureId;
  FCurrentNodeId := ASpec.EntryNodeId;
  FHasActiveFlow := True;
  FCandidateOffset := 0;
  FRegenerateCount := 0;
  FSteps.Clear;
  FBackStack.Clear;
  RenderCurrentNode;
end;

procedure THbFmxGuidedFeatureFlow.OpenFeature(const AFeatureID: string);
var
  LSpec: THbGuidedFlowSpec;
  LLevel: TFeatureMasteryLevel;
begin
  EnsureStores;
  if not TryGetFlow(AFeatureID, LSpec) then
    raise EHbGuidedFlowException.CreateFmt('Flow not registered for "%s".', [AFeatureID]);

  LLevel := FMasteryStore.GetLevel(LSpec.FeatureId);
  if LLevel = fmlNew then
    StartFlowAtEntry(LSpec)
  else
  begin
    FActiveFeatureId := LSpec.FeatureId;
    FHasActiveFlow := False;
    if Assigned(FOnOpenTargetSurface) then
      FOnOpenTargetSurface(Self, LSpec.FeatureId, True);
  end;
end;

procedure THbFmxGuidedFeatureFlow.OpenPersistentDialog(const AFeatureID,
  ASessionKey: string);
var
  LSpec: THbGuidedFlowSpec;
  LState: THbGuidedSessionState;
begin
  EnsureStores;
  if not TryGetFlow(AFeatureID, LSpec) then
    raise EHbGuidedFlowException.CreateFmt('Flow not registered for "%s".', [AFeatureID]);
  FActiveSessionKey := Trim(ASessionKey);
  if FSessionStore.LoadSession(FActiveSessionKey, LState) and
     (not LState.Completed) and (LState.CurrentNodeId <> '') then
  begin
    FActiveFeatureId := LSpec.FeatureId;
    FCurrentNodeId := LState.CurrentNodeId;
    FCandidateOffset := LState.CandidateOffset;
    FRegenerateCount := LState.RegenerateCount;
    FSteps.Clear;
    FSteps.AddRange(LState.Steps);
    FBackStack.Clear;
    FBackStack.AddRange(LState.BackStack);
    FHasActiveFlow := True;
    RenderCurrentNode;
  end
  else
    StartFlowAtEntry(LSpec);
end;

procedure THbFmxGuidedFeatureFlow.ReplayGuide(const AFeatureID: string);
var
  LSpec: THbGuidedFlowSpec;
begin
  EnsureStores;
  if not TryGetFlow(AFeatureID, LSpec) then
    raise EHbGuidedFlowException.CreateFmt('Flow not registered for "%s".', [AFeatureID]);
  StartFlowAtEntry(LSpec);
end;

procedure THbFmxGuidedFeatureFlow.ResetSession(const ASessionKey: string);
begin
  EnsureStores;
  FSessionStore.ResetSession(ASessionKey);
  if SameText(Trim(FActiveSessionKey), Trim(ASessionKey)) then
  begin
    FSteps.Clear;
    FBackStack.Clear;
    FCandidateOffset := 0;
    FRegenerateCount := 0;
    FHasActiveFlow := False;
    FCurrentNodeId := '';
    FWaterfall.Items.Clear;
    FChoiceDeck.Clear;
    Repaint;
  end;
end;

function THbFmxGuidedFeatureFlow.BuildResultJson(const AFinalActionId,
  AFinalPayloadJson: string): string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('feature_id', FActiveFeatureId);
    LObj.AddPair('action_id', AFinalActionId);
    LObj.AddPair('payload', AFinalPayloadJson);
    LObj.AddPair('steps', TJSONNumber.Create(FSteps.Count));
    LObj.AddPair('regenerates', TJSONNumber.Create(FRegenerateCount));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

procedure THbFmxGuidedFeatureFlow.CompleteCurrentFlow(const AFinalActionId,
  AFinalPayloadJson: string);
var
  LResultJson: string;
begin
  EnsureStores;
  FHasActiveFlow := False;
  FMasteryStore.MarkGuideCompleted(FActiveFeatureId);
  PersistCurrentSession;
  LResultJson := BuildResultJson(AFinalActionId, AFinalPayloadJson);
  RebuildWaterfallFromSteps;
  if Assigned(FOnFlowCompleted) then
    FOnFlowCompleted(Self, FActiveFeatureId, LResultJson);
  if Assigned(FOnOpenTargetSurface) then
    FOnOpenTargetSurface(Self, FActiveFeatureId, True);
  Repaint;
end;

procedure THbFmxGuidedFeatureFlow.OnDeckAction(Sender: TObject;
  const AAction: THbChoiceAction);
begin
  if not FHasActiveFlow then
    Exit;
  case AAction.Kind of
    cakCandidate:  HandleCandidateSelection(AAction.Key, AAction.Text);
    cakRegenerate: HandleRegenerateAction;
    cakFreeInput:  HandleFreeInputSubmitted(AAction.Text);
    cakBack:       HandleBackAction;
  end;
end;

procedure THbFmxGuidedFeatureFlow.HandleCandidateSelection(AKey: Integer;
  const AText: string);
var
  LSpec: THbGuidedFlowSpec;
  LNode: THbGuidedNodeSpec;
  LChoice: THbGuidedChoiceSpec;
  LStep: THbGuidedHistoryStep;
  LOrigIdx: Integer;
begin
  if not TryGetFlow(FActiveFeatureId, LSpec) then
    Exit;
  if not LSpec.FindNode(FCurrentNodeId, LNode) then
    Exit;
  if Length(LNode.Choices) = 0 then
    Exit;
  LOrigIdx := (Max(0, AKey - 1) + FCandidateOffset) mod Length(LNode.Choices);
  LChoice := LNode.Choices[LOrigIdx];

  LStep := Default(THbGuidedHistoryStep);
  LStep.CardId := Format('step_%d', [FSteps.Count + 1]);
  LStep.NodeId := LNode.NodeId;
  LStep.Title := LNode.CardTitle;
  LStep.Summary := LChoice.ChoiceLabel;
  LStep.Detail := LChoice.Description;
  LStep.SelectedKey := LChoice.Key;
  LStep.SelectedText := AText;
  LStep.ActionId := LChoice.EmitActionId;
  LStep.PayloadJson := LChoice.EmitPayloadJson;
  LStep.TimestampUtc := NowUtcIso;
  LStep.IsCompleted := (LChoice.NextNodeId = '') or LNode.IsTerminal;
  FSteps.Add(LStep);

  if (LChoice.EmitActionId <> '') and Assigned(FOnFlowAction) then
    FOnFlowAction(Self, FActiveFeatureId, LChoice.EmitActionId,
      LChoice.EmitPayloadJson);

  if (LChoice.NextNodeId <> '') and (not LNode.IsTerminal) then
  begin
    FBackStack.Add(FCurrentNodeId);
    FCurrentNodeId := LChoice.NextNodeId;
    FCandidateOffset := 0;
    PersistCurrentSession;
    RenderCurrentNode;
  end
  else
    CompleteCurrentFlow(LChoice.EmitActionId, LChoice.EmitPayloadJson);
end;

procedure THbFmxGuidedFeatureFlow.HandleRegenerateAction;
var
  LHandled: Boolean;
begin
  Inc(FRegenerateCount);
  LHandled := False;
  if Assigned(FOnRegenerateRequested) then
    FOnRegenerateRequested(Self, FActiveFeatureId, FCurrentNodeId, LHandled);
  if not LHandled then
    Inc(FCandidateOffset);
  PersistCurrentSession;
  RenderCurrentNode;
end;

procedure THbFmxGuidedFeatureFlow.HandleFreeInputSubmitted(
  const AInputText: string);
var
  LHandled: Boolean;
  LStep: THbGuidedHistoryStep;
begin
  LHandled := False;
  if Assigned(FOnFreeInputSubmit) then
    FOnFreeInputSubmit(Self, FActiveFeatureId, FCurrentNodeId, AInputText,
      LHandled);
  if LHandled then
    Exit;
  LStep := Default(THbGuidedHistoryStep);
  LStep.CardId := Format('step_%d', [FSteps.Count + 1]);
  LStep.NodeId := FCurrentNodeId;
  LStep.Title := '自定义输入';
  LStep.Summary := AInputText;
  LStep.SelectedKey := 9;
  LStep.SelectedText := AInputText;
  LStep.TimestampUtc := NowUtcIso;
  LStep.IsCompleted := False;
  FSteps.Add(LStep);
  PersistCurrentSession;
  RebuildWaterfallFromSteps;
end;

procedure THbFmxGuidedFeatureFlow.HandleBackAction;
begin
  if FBackStack.Count = 0 then
    Exit;
  FCurrentNodeId := FBackStack[FBackStack.Count - 1];
  FBackStack.Delete(FBackStack.Count - 1);
  FCandidateOffset := 0;
  PersistCurrentSession;
  RenderCurrentNode;
end;

function THbFmxGuidedFeatureFlow.HandleGuideKey(var Key: Word;
  var KeyChar: WideChar; Shift: TShiftState): Boolean;
begin
  Result := False;
  if (not FHasActiveFlow) or (FChoiceDeck = nil) then
    Exit;
  if CharInSet(KeyChar, ['0'..'9']) and (Shift = []) then
  begin
    FChoiceDeck.SelectKey(Ord(KeyChar) - Ord('0'), cisKeyboard);
    Key := 0;
    Result := True;
  end;
end;

function THbFmxGuidedFeatureFlow.GetStepCount: Integer;
begin
  Result := FSteps.Count;
end;

function THbFmxGuidedFeatureFlow.GetStepsSnapshot: TArray<THbGuidedHistoryStep>;
begin
  Result := FSteps.ToArray;
end;

procedure THbFmxGuidedFeatureFlow.DrawHbControl(const Canvas: TCanvas;
  const ARect: TRectF; const Tokens: THbTokens);
begin
  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := Tokens.Surface;
  Canvas.FillRect(ARect, Tokens.RadiusM, Tokens.RadiusM, AllCorners, 1.0);
  Canvas.Stroke.Kind := TBrushKind.Solid;
  if GetEffectiveState = stFocused then
  begin
    Canvas.Stroke.Color := Tokens.FocusRing;
    Canvas.Stroke.Thickness := 2.0;
  end
  else
  begin
    Canvas.Stroke.Color := Tokens.Border;
    Canvas.Stroke.Thickness := 1.0;
  end;
  Canvas.DrawRect(ARect, Tokens.RadiusM, Tokens.RadiusM, AllCorners, 1.0);
end;

end.

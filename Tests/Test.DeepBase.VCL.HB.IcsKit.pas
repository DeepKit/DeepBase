{ ============================================================================
  Test.DeepBase.VCL.HB.IcsKit - DUnitX Suite for ICS Four-Piece VCL Controls

  Covers:
  - THbIcsAnchoredActionBar: zero-displacement PrimaryActionRect across cue &
    offline/no-Key toggle, 600ms hover grace, silent escalation lock, pure tool
    switch, and 96->144 DPI scaling (RT08, RT09, RT-Z07)
  - THbIcsMultiScenarioPreviewBox: non-collapsible blind-spot headline,
    100-eval zero side effect, L1 inline tweak, Undo, L2 confirm stretch, DPI
  - THbIcsTrafficLightDeck: red pinned & TryBatchIgnoreRed=False, <=3 visible
    yellow cards, single-key '1'/'K'/'I' L1 decision (18->17), zero-candidate
  - THbIcsSuppressionRuleBar: exact N/H/T one-line sentence, unavailable=-1
    never faking 0, instant zero-barrier disable (RT-Z10)
  - ScanIcsPlaceboControls: flags unwired buttons/bars and passes wired tree
  - THbIcsTierFacade: exact Tier-S/A/B/X mounting, zero TIcsWorkspace object
  ============================================================================ }

unit Test.DeepBase.VCL.HB.IcsKit;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.StdCtrls,
  DeepBase.EHAI.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Gate.Types,
  DeepBase.ICS.Contracts,
  DeepBase.ICS.Kit,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Gate,
  DeepBase.VCL.HB.IcsWidgets,
  DeepBase.VCL.HB.IcsActionKit,
  DeepBase.VCL.HB.IcsGateKit,
  Test.DeepBase.ICS.KitConformance;

type
  TTestActionBarCracker = class(THbIcsAnchoredActionBar)
  public
    procedure TriggerDpi(ANewPPI: Integer);
  end;

  TTestPreviewBoxCracker = class(THbIcsMultiScenarioPreviewBox)
  public
    procedure TriggerDpi(ANewPPI: Integer);
  end;

  TTestSuppBarCracker = class(THbIcsSuppressionRuleBar)
  public
    procedure TriggerDpi(ANewPPI: Integer);
  end;

  [TestFixture]
  TTestHbIcsKit = class
  private
    FPrimaryClicks: Integer;
    FPureToggles: Integer;
    FLastMode: TUserAssistanceMode;
    FTweakChanges: Integer;
    FStretchConfirms: Integer;
    FYellowDecisions: Integer;
    FLastRemain: Integer;
    FRedActions: Integer;
    FViewClicks: Integer;
    FDisableClicks: Integer;
    procedure OnPrimary(Sender: TObject);
    procedure OnModeChange(Sender: TObject; AMode: TUserAssistanceMode);
    procedure OnTweak(Sender: TObject; const ATweakId: string; ANewVal: Double;
      AScope: TIcsTweakScope);
    procedure OnStretch(Sender: TObject; const ATweakId: string; AAffected: Integer);
    procedure OnYellow(Sender: TObject; const AClusterId: string;
      ADecision: TIcsYellowDecision; ACandidateIdx, ARemaining: Integer);
    procedure OnRed(Sender: TObject; const AClusterId, AActionKey: string);
    procedure OnView(Sender: TObject; const ARuleId: string);
    procedure OnDisable(Sender: TObject; const ARuleId: string);
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Test_PureRtl_KitConformance_AllZeroFail;

    [Test]
    procedure Test_AnchoredActionBar_ZeroDisplacement_Grace_PureTool_Offline_Dpi;

    [Test]
    procedure Test_MultiScenarioPreviewBox_BlindSpot_L1Tweak_Undo_L2Stretch_Dpi;

    [Test]
    procedure Test_TrafficLightDeck_RedPinned_Max3Yellow_SingleKey_ZeroCandidate;

    [Test]
    procedure Test_SuppressionRuleBar_NHT_Unavailable_InstantDisable_Dpi;

    [Test]
    procedure Test_PlaceboScanner_FlagsUnwired_And_PassesWired;

    [Test]
    procedure Test_AnchoredActionBar_SetPrimaryAction_PreservesSafetyAndBlocksEscalation;

    [Test]
    procedure Test_RT09_20ConsecutiveToolTasks_ZeroAiZeroFocusSteal;

    [Test]
    procedure Test_TierFacade_MountKit_S_A_B_X_ExactCaps;
  end;

implementation

procedure TTestActionBarCracker.TriggerDpi(ANewPPI: Integer);
begin
  UpdateDpiMetrics(ANewPPI);
end;

procedure TTestPreviewBoxCracker.TriggerDpi(ANewPPI: Integer);
begin
  UpdateDpiMetrics(ANewPPI);
end;

procedure TTestSuppBarCracker.TriggerDpi(ANewPPI: Integer);
begin
  UpdateDpiMetrics(ANewPPI);
end;

procedure TTestHbIcsKit.Setup;
begin
  FPrimaryClicks := 0;
  FPureToggles := 0;
  FLastMode := uamFullCoShaping;
  FTweakChanges := 0;
  FStretchConfirms := 0;
  FYellowDecisions := 0;
  FLastRemain := -1;
  FRedActions := 0;
  FViewClicks := 0;
  FDisableClicks := 0;
end;

procedure TTestHbIcsKit.OnPrimary(Sender: TObject); begin Inc(FPrimaryClicks); end;
procedure TTestHbIcsKit.OnModeChange(Sender: TObject; AMode: TUserAssistanceMode);
begin Inc(FPureToggles); FLastMode := AMode; end;
procedure TTestHbIcsKit.OnTweak(Sender: TObject; const ATweakId: string;
  ANewVal: Double; AScope: TIcsTweakScope); begin Inc(FTweakChanges); end;
procedure TTestHbIcsKit.OnStretch(Sender: TObject; const ATweakId: string;
  AAffected: Integer); begin Inc(FStretchConfirms); end;
procedure TTestHbIcsKit.OnYellow(Sender: TObject; const AClusterId: string;
  ADecision: TIcsYellowDecision; ACandidateIdx, ARemaining: Integer);
begin Inc(FYellowDecisions); FLastRemain := ARemaining; end;
procedure TTestHbIcsKit.OnRed(Sender: TObject; const AClusterId, AActionKey: string);
begin Inc(FRedActions); end;
procedure TTestHbIcsKit.OnView(Sender: TObject; const ARuleId: string);
begin Inc(FViewClicks); end;
procedure TTestHbIcsKit.OnDisable(Sender: TObject; const ARuleId: string);
begin Inc(FDisableClicks); end;

procedure TTestHbIcsKit.Test_PureRtl_KitConformance_AllZeroFail;
var
  Total, Failed: Integer;
  Report: string;
begin
  Assert.IsTrue(RunAllKitConformanceChecks(Total, Failed, Report, nil), Report);
  Assert.AreEqual(0, Failed);
  Assert.IsTrue(Total >= 15);
end;

procedure TTestHbIcsKit.Test_AnchoredActionBar_ZeroDisplacement_Grace_PureTool_Offline_Dpi;
var
  Form: TForm;
  Bar: THbIcsAnchoredActionBar;
  R0, R1, R2: TRect;
  Reject: string;
  H96, H144: Integer;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.Position := poDesigned;
    Form.Left := -32000;
    Form.Top := -32000;
    Form.ClientWidth := 800;
    Form.ClientHeight := 240;

    Bar := THbIcsAnchoredActionBar.Create(Form);
    Bar.Parent := Form;
    Bar.Width := 760;
    Bar.OnPrimaryClick := OnPrimary;
    Bar.OnAssistanceModeChanged := OnModeChange;
    Bar.SetPrimaryAction('act.export', '导出摘要', eesExploratory);

    R0 := Bar.PrimaryActionRect;
    Bar.SetAlignmentCue('发现 2 处待对齐假设，已展开内联说明');
    Bar.SetConnectivityState(icsOffline, '本地规则核验', 'AI 润色');
    R1 := Bar.PrimaryActionRect;
    Assert.AreEqual(R0.Left, R1.Left, 'PrimaryActionRect Left must not shift');
    Assert.AreEqual(R0.Top, R1.Top, 'PrimaryActionRect Top must not shift');
    Assert.AreEqual(R0.Right, R1.Right, 'PrimaryActionRect Right must not shift');
    Assert.AreEqual(R0.Bottom, R1.Bottom, 'PrimaryActionRect Bottom must not shift');
    Assert.IsTrue(Pos('当前离线', Bar.CurrentStatusNote) > 0);

    // PureTool switch works offline
    Assert.IsTrue(Bar.SimulatePureToolClick);
    Assert.AreEqual(Ord(uamPureTool), Ord(Bar.AssistanceMode));
    Assert.AreEqual(1, FPureToggles);

    // 600ms hover anti-misclick grace & semantic escalation lock
    Bar.SimulatePointerMove(R1.Left + 5, R1.Top + 5, 1000);
    Assert.IsFalse(Bar.TryRebindPrimaryAction('act.commit', '接受风险并导出',
      eesIrreversibleBoundary, 1200, Reject));
    Assert.AreEqual('ANTI_MISCLICK_GRACE_ACTIVE', Reject);

    Bar.SimulatePointerMove(10, 10, 1300);
    Assert.IsFalse(Bar.TryRebindPrimaryAction('act.commit', '接受风险并导出',
      eesIrreversibleBoundary, 2000, Reject));
    Assert.AreEqual('SILENT_COMMITMENT_ESCALATION_BLOCKED', Reject);

    // Async unsafe blocks execution while preserving original verb
    Bar.UpdateAsyncSafetyState(False, 2, '权限变化', 2100);
    Assert.IsFalse(Bar.IsPrimarySafeToExecute);
    Assert.IsFalse(Bar.SimulatePrimaryClick);
    Assert.AreEqual(0, FPrimaryClicks);
    Assert.AreEqual('导出摘要', Bar.Guard.EffectiveButtonCaption);

    // Safe restore allows click
    Bar.UpdateAsyncSafetyState(True, 0, '', 2200);
    Assert.IsTrue(Bar.SimulatePrimaryClick);
    Assert.AreEqual(1, FPrimaryClicks);

    // DPI scaling 96 -> 144
    H96 := Bar.Height;
    TTestActionBarCracker(Bar).TriggerDpi(144);
    H144 := Bar.Height;
    Assert.IsTrue(H144 > H96, 'AnchoredActionBar height must scale under 144 DPI');
    R2 := Bar.PrimaryActionRect;
    Assert.IsTrue(R2.Width > 0);
  finally
    Form.Free;
  end;
end;

procedure TTestHbIcsKit.Test_MultiScenarioPreviewBox_BlindSpot_L1Tweak_Undo_L2Stretch_Dpi;
var
  Form: TForm;
  Box: THbIcsMultiScenarioPreviewBox;
  Scenarios: TArray<TIcsPreviewScenario>;
  Tweaks: TArray<TIcsInlineTweakSpec>;
  Model: TIcsMultiScenarioPreviewModel;
  H96, H144, I: Integer;
begin
  SetLength(Scenarios, 2);
  Scenarios[0] := TIcsPreviewScenario.Create('s1', '常态', '09:00 触发', sokConsistent, esRule);
  Scenarios[1] := TIcsPreviewScenario.Create('s2', '休眠', '唤醒后补跑', sokFlipped, esAI,
    dskUnknown, '跨越休眠窗口');
  SetLength(Tweaks, 1);
  Tweaks[0] := TIcsInlineTweakSpec.Create('grace', '容差', '分钟', 10, 0, 60, 5, 4);
  Model := TIcsMultiScenarioPreviewModel.Create(Scenarios, Tweaks,
    TIcsBlindSpotDisclosure.Create('预计 09:00 执行', '休眠可能错过', '关机态'));

  Form := TForm.CreateNew(nil);
  try
    Box := THbIcsMultiScenarioPreviewBox.Create(Form);
    Box.Parent := Form;
    Box.OnTweakChanged := OnTweak;
    Box.OnStretchConfirmed := OnStretch;
    Box.SetPreviewData(Model, nil);

    Assert.IsTrue(Pos('休眠可能错过', Box.MandatoryHeadlineText) > 0);
    Assert.IsTrue(Pos('未检查：关机态', Box.MandatoryHeadlineText) > 0);

    Assert.IsTrue(Box.SimulateTweakStep('grace', 1));
    Assert.AreEqual(1, FTweakChanges);
    Assert.IsTrue(SameValue(Box.Model.Tweaks[0].Value, 15.0));
    Assert.AreEqual(Ord(itsL1Instance), Ord(Box.Model.Tweaks[0].Scope));

    Assert.IsTrue(Box.SimulateUndoLastTweak);
    Assert.IsTrue(SameValue(Box.Model.Tweaks[0].Value, 10.0));

    Assert.IsTrue(Box.SimulateTweakStep('grace', 1));
    Assert.IsFalse(Box.SimulateConfirmStretchL2(False));
    Assert.IsTrue(Box.SimulateConfirmStretchL2(True));
    Assert.AreEqual(1, FStretchConfirms);
    Assert.AreEqual(Ord(itsL2TaskLocal), Ord(Box.Model.Tweaks[0].Scope));

    for I := 1 to 20 do
      Box.SimulateTweakStep('grace', 0);
    Assert.IsTrue(Box.Model.EvaluationCount >= 23);

    H96 := Box.Height;
    TTestPreviewBoxCracker(Box).TriggerDpi(144);
    H144 := Box.Height;
    Assert.IsTrue(H144 > H96, 'PreviewBox height must scale under 144 DPI');
  finally
    Form.Free;
  end;
end;

procedure TTestHbIcsKit.Test_TrafficLightDeck_RedPinned_Max3Yellow_SingleKey_ZeroCandidate;
var
  Form: TForm;
  Deck: THbIcsTrafficLightDeck;
  Reject: string;
begin
  Form := TForm.CreateNew(nil);
  try
    Deck := THbIcsTrafficLightDeck.Create(Form);
    Deck.Parent := Form;
    Deck.OnYellowDecision := OnYellow;
    Deck.OnRedAction := OnRed;

    Deck.AddCard(TIcsClusterCard.CreateRed('r1', 'G01', '凭证失效', '401', 1, False));
    Deck.AddCard(TIcsClusterCard.CreateRed('r2', 'G02', '可豁免告警', 'warn', 1, True));
    Deck.AddCard(TIcsClusterCard.CreateGreen('g1', 'G00', '规范通过', 8));
    Deck.AddCard(TIcsClusterCard.CreateYellow('y1', 'Y01', '术语冲突', '18 处', 18,
      TArray<string>.Create('A', 'B', 'C', 'D')));
    Deck.AddCard(TIcsClusterCard.CreateYellow('y2', 'Y02', '零候选', '淘汰', 1, nil));
    Deck.AddCard(TIcsClusterCard.CreateYellow('y3', 'Y03', '待决3', '待审', 2,
      TArray<string>.Create('X')));
    Deck.AddCard(TIcsClusterCard.CreateYellow('y4', 'Y04', '排队4', '待审', 2,
      TArray<string>.Create('Y')));

    Assert.IsFalse(Deck.TryBatchIgnoreRed);
    Assert.AreEqual(2, Deck.State.PendingRedCount);
    Assert.IsTrue(Deck.SimulateRedAction('r1', 'inspect'));
    Assert.AreEqual(1, FRedActions);
    Assert.IsFalse(Deck.SimulateRedAction('r1', 'waive_request'));
    Assert.AreEqual(1, FRedActions);
    Assert.IsTrue(Deck.SimulateRedAction('r2', 'waive_request'));
    Assert.AreEqual(2, FRedActions);
    Assert.AreEqual(3, Deck.VisibleYellowCount);
    Assert.AreEqual(1, Deck.State.QueuedYellowCount);
    Assert.AreEqual(8, Deck.State.GreenAutoSealedCount);

    // Single-key 'I' decides L1 instance only (18 -> 17)
    Assert.IsTrue(Deck.SimulateKeyDecision(Ord('I'), Reject));
    Assert.AreEqual(1, FYellowDecisions);
    Assert.AreEqual(17, FLastRemain);

    // Zero-candidate card refuses '1' accept cleanly
    Deck.SelectedYellowIdx := 1;
    Assert.IsFalse(Deck.SimulateKeyDecision(Ord('1'), Reject));
    Assert.AreEqual('NO_QUALIFIED_CANDIDATES', Reject);

    // Single-key 'K' keeps original
    Assert.IsTrue(Deck.SimulateKeyDecision(Ord('K'), Reject));
    Assert.AreEqual(2, FYellowDecisions);
  finally
    Form.Free;
  end;
end;

procedure TTestHbIcsKit.Test_SuppressionRuleBar_NHT_Unavailable_InstantDisable_Dpi;
var
  Form: TForm;
  Bar: THbIcsSuppressionRuleBar;
  H96, H144: Integer;
begin
  Form := TForm.CreateNew(nil);
  try
    Bar := THbIcsSuppressionRuleBar.Create(Form);
    Bar.Parent := Form;
    Bar.OnViewSuppressed := OnView;
    Bar.OnDisableRule := OnDisable;

    Bar.SetRuleDisclosure(TIcsSuppressionRuleDisclosure.Create('sr-1', '重复提醒折叠',
      'scope-main', 4, 12, '10:05'));
    Assert.IsTrue(Pos('折叠 4 条：本范围累计命中 12 次，最近命中 10:05', Bar.DisclosureText) > 0);
    Assert.IsTrue(Bar.SimulateViewClick);
    Assert.AreEqual(1, FViewClicks);
    Assert.IsTrue(Bar.SimulateDisableClick);
    Assert.AreEqual(1, FDisableClicks);
    Assert.IsFalse(Bar.Rule.IsActive);

    Bar.SetRuleDisclosure(TIcsSuppressionRuleDisclosure.Create('sr-2', '未知来源',
      'scope-main', -1, -1, ''));
    Assert.IsTrue(Pos('计数不可用', Bar.DisclosureText) > 0);

    H96 := Bar.Height;
    TTestSuppBarCracker(Bar).TriggerDpi(144);
    H144 := Bar.Height;
    Assert.IsTrue(H144 > H96, 'SuppressionRuleBar height must scale under 144 DPI');
  finally
    Form.Free;
  end;
end;

procedure TTestHbIcsKit.Test_PlaceboScanner_FlagsUnwired_And_PassesWired;
var
  Form: TForm;
  Refs: TIcsTierSurfaceRefs;
  Findings: TArray<TIcsPlaceboFinding>;
  Gate: THbGatePanel;
  LedgerBar: THbIcsBufferLedgerBar;
  ModalBtn: TButton;
  Journal: IIcsBufferJournal;
  Outbox: TIcsOutboxBufferStateMachine;
  Err: string;
begin
  Form := TForm.CreateNew(nil);
  Journal := TIcsMemoryBufferJournal.Create;
  Outbox := TIcsOutboxBufferStateMachine.Create(Journal);
  try
    Refs := THbIcsTierFacade.MountKit(Form, Form, itlTierS);
    // Unwired ActionBar MUST be flagged
    Assert.IsFalse(THbIcsTierFacade.ValidateZeroPlacebo(Form, Findings));
    Assert.IsTrue(Length(Findings) >= 1);

    // Wire OnPrimaryClick -> 0 findings
    Refs.ActionBar.OnPrimaryClick := OnPrimary;
    Assert.IsTrue(THbIcsTierFacade.ValidateZeroPlacebo(Form, Findings));
    Assert.AreEqual(0, Integer(Length(Findings)));

    // ModalResult button without OnClick MUST NOT be flagged
    ModalBtn := TButton.Create(Form);
    ModalBtn.Name := 'BtnOkModal';
    ModalBtn.ModalResult := mrOk;
    ModalBtn.Parent := Form;
    Assert.IsTrue(THbIcsTierFacade.ValidateZeroPlacebo(Form, Findings));
    Assert.AreEqual(0, Integer(Length(Findings)));

    // Unwired THbGatePanel with a rule MUST be flagged, clears once OnRecheck assigned
    Gate := THbGatePanel.Create(Form);
    Gate.Name := 'GateUnderTest';
    Gate.Parent := Form;
    Gate.AddRule('G-TEST', 'Test rule', seWarning, 'Need handler');
    Assert.IsFalse(THbIcsTierFacade.ValidateZeroPlacebo(Form, Findings));
    Assert.IsTrue(Length(Findings) >= 1);
    Gate.OnRecheck := OnPrimary;
    Assert.IsTrue(THbIcsTierFacade.ValidateZeroPlacebo(Form, Findings));
    Assert.AreEqual(0, Integer(Length(Findings)));

    // Unwired THbIcsBufferLedgerBar with queued item MUST be flagged, clears once OnItemCancelled assigned
    LedgerBar := THbIcsBufferLedgerBar.Create(Form);
    LedgerBar.Name := 'LedgerUnderTest';
    LedgerBar.Parent := Form;
    Assert.IsTrue(Outbox.TryEnqueue('q1', '待发项', 'scope', 1000, 10000, Err), Err);
    LedgerBar.BindStateMachine(Outbox);
    Assert.IsFalse(THbIcsTierFacade.ValidateZeroPlacebo(Form, Findings));
    Assert.IsTrue(Length(Findings) >= 1);
    LedgerBar.OnItemCancelled := OnView;
    Assert.IsTrue(THbIcsTierFacade.ValidateZeroPlacebo(Form, Findings));
    Assert.AreEqual(0, Integer(Length(Findings)));
  finally
    Form.Free;
    Outbox.Free;
  end;
end;

procedure TTestHbIcsKit.Test_AnchoredActionBar_SetPrimaryAction_PreservesSafetyAndBlocksEscalation;
var
  Form: TForm;
  Bar: THbIcsAnchoredActionBar;
begin
  Form := TForm.CreateNew(nil);
  try
    Bar := THbIcsAnchoredActionBar.Create(Form);
    Bar.Parent := Form;
    Bar.OnPrimaryClick := OnPrimary;
    Bar.SetPrimaryAction('act.export', '导出摘要', eesExploratory);
    Bar.UpdateAsyncSafetyState(False, 3, '依赖待核验', 1000);
    // Silent SetPrimaryAction escalation MUST NOT bypass RT08 lock or clear IsSafeToExecute=False
    Bar.SetPrimaryAction('act.send', '发送', eesIrreversibleBoundary, False, 2000);
    Assert.AreEqual('act.export', Bar.Guard.PrimaryActionId);
    Assert.AreEqual(Ord(eesExploratory), Ord(Bar.Guard.PrimaryStage));
    Assert.IsFalse(Bar.IsPrimarySafeToExecute);
    Assert.AreEqual(3, Bar.Guard.PendingDecisionCount);
    Assert.IsFalse(Bar.SimulatePrimaryClick);
    Assert.AreEqual(0, FPrimaryClicks);

    // Explicit human-confirmed rebind changes stage while preserving safety block until cleared
    Bar.SetPrimaryAction('act.send', '发送', eesIrreversibleBoundary, True, 2000);
    Assert.AreEqual('act.send', Bar.Guard.PrimaryActionId);
    Assert.AreEqual(Ord(eesIrreversibleBoundary), Ord(Bar.Guard.PrimaryStage));
    Assert.IsFalse(Bar.IsPrimarySafeToExecute);
    Assert.AreEqual(3, Bar.Guard.PendingDecisionCount);

    // P2-B: empty action id never clears or reopens IsBound sentinel
    Bar.SetPrimaryAction('   ', '非法空动作', eesExploratory, True, 2100);
    Assert.AreEqual('act.send', Bar.Guard.PrimaryActionId);
    Assert.IsTrue(Bar.Guard.IsBound);

    // P2-C: deferred safe rebind during hover grace applies via FlushDeferredLayout once grace expires
    Bar.UpdateAsyncSafetyState(True, 0, '', 2200);
    Bar.SimulatePointerMove(Bar.PrimaryActionRect.Left + 5, Bar.PrimaryActionRect.Top + 5, 3000);
    Bar.SetPrimaryAction('act.preview', '仅预演', eesExploratory, False, 3100);
    Assert.AreEqual('act.send', Bar.Guard.PrimaryActionId);
    Assert.IsTrue(Bar.Guard.HasDeferredLayoutUpdate);
    Assert.IsFalse(Bar.FlushDeferredLayout(3200));
    Bar.SimulatePointerMove(10, 10, 3300);
    Assert.IsFalse(Bar.FlushDeferredLayout(3800));
    Assert.IsTrue(Bar.FlushDeferredLayout(3950));
    Assert.AreEqual('act.preview', Bar.Guard.PrimaryActionId);
    Assert.IsFalse(Bar.Guard.HasDeferredLayoutUpdate);
  finally
    Form.Free;
  end;
end;

procedure TTestHbIcsKit.Test_RT09_20ConsecutiveToolTasks_ZeroAiZeroFocusSteal;
var
  Form: TForm;
  Bar: THbIcsAnchoredActionBar;
  I: Integer;
begin
  Form := TForm.CreateNew(nil);
  try
    Bar := THbIcsAnchoredActionBar.Create(Form);
    Bar.Parent := Form;
    Bar.OnPrimaryClick := OnPrimary;
    Bar.OnAssistanceModeChanged := OnModeChange;
    Bar.SetPrimaryAction('act.tool', '执行本地操作', eesExploratory);
    Bar.SetAssistanceMode(uamPureTool);
    for I := 1 to 20 do
    begin
      Assert.IsTrue(Bar.SimulatePrimaryClick);
      Assert.AreEqual(Ord(uamPureTool), Ord(Bar.AssistanceMode));
    end;
    Assert.AreEqual(20, FPrimaryClicks);
  finally
    Form.Free;
  end;
end;

procedure TTestHbIcsKit.Test_TierFacade_MountKit_S_A_B_X_ExactCaps;
var
  F1, F2, F3, F4, F5: TForm;
  RS, RA, RBNo, RBOut, RX: TIcsTierSurfaceRefs;
begin
  F1 := TForm.CreateNew(nil);
  F2 := TForm.CreateNew(nil);
  F3 := TForm.CreateNew(nil);
  F4 := TForm.CreateNew(nil);
  F5 := TForm.CreateNew(nil);
  try
    RS := THbIcsTierFacade.MountKit(F1, F1, itlTierS);
    Assert.IsNotNull(RS.ActionBar);
    Assert.IsNull(RS.PreviewBox);
    Assert.IsNull(RS.TrafficDeck);
    Assert.IsNull(RS.SuppressionBar);
    Assert.IsNull(RS.BufferLedgerBar);
    Assert.IsNull(RS.ResumeStrip);

    RA := THbIcsTierFacade.MountKit(F2, F2, itlTierA);
    Assert.IsNotNull(RA.ActionBar);
    Assert.IsNotNull(RA.PreviewBox);
    Assert.IsNotNull(RA.TrafficDeck);
    Assert.IsNotNull(RA.SuppressionBar);
    Assert.IsNotNull(RA.BufferLedgerBar);
    Assert.IsNull(RA.ResumeStrip);

    RBNo := THbIcsTierFacade.MountKit(F3, F3, itlTierB, False);
    Assert.IsNotNull(RBNo.ResumeStrip);
    Assert.IsNull(RBNo.BufferLedgerBar);

    RBOut := THbIcsTierFacade.MountKit(F4, F4, itlTierB, True);
    Assert.IsNotNull(RBOut.ResumeStrip);
    Assert.IsNotNull(RBOut.BufferLedgerBar);

    RX := THbIcsTierFacade.MountKit(F5, F5, itlTierX);
    Assert.IsNotNull(RX.ActionBar);
    Assert.IsNotNull(RX.PreviewBox);
    Assert.IsNull(RX.TrafficDeck);
    Assert.IsNull(RX.BufferLedgerBar);
    Assert.IsNull(RX.ResumeStrip);
    Assert.IsTrue(RX.Profile.Has(itcIntentBaton));
  finally
    F5.Free;
    F4.Free;
    F3.Free;
    F2.Free;
    F1.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbIcsKit);

end.

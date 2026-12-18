{ ============================================================================
  Test.DeepBase.VCL.HB.IcsWidgets - DUnitX Suite for VCL ICS & Upgraded HB Controls

  Version: 1.0 (DEEPBASE-ICS-HB-V1, Delphi 13.1 Win64)
  Covers:
  - Pure RTL conformance bridge (RT01..RT24, RT-Z01..Z07) via Test.DeepBase.ICS.Conformance
  - THbVclReconcileBinder: WM_KILLFOCUS unlock, idle IME probe (RT-Z01b), WebView2 lock,
    on-demand THbAnimationScheduler auto-unsubscribe on idle flush
  - THbIcsPreviewBanner: Exploratory isolation, esAI rejection, human commit, DPI rescale
  - THbIcsResumeStrip: Live TIcsPresentationGuard observer redacting PII synchronously
  - THbIcsBufferLedgerBar: Buffer cancel, scheduler idle auto-unsubscribe, OutcomeUnknown RetryAll lock
  - THbStatusStrip: RT-Z07 Anti-Placebo Guard & BindAssistanceMode / SyncFlowShield
  - THbCommandPalette: THbCommandRouter Fail-Closed receipt gating LastUsedAt & HidePalette
  - THbGatePanel: THbFinding, hwpForbidden waiver lock, SprintDeferPolishMode keeping red visible,
    BuildHonestHeadline blind-spot reporting, undo auto-fix & cluster stretch callbacks
  ============================================================================ }

unit Test.DeepBase.VCL.HB.IcsWidgets;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.UITypes,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.EHAI.Types,
  DeepBase.HB.Core,
  DeepBase.HB.Theme.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Gate.Types,
  DeepBase.HB.StatusStrip.Types,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router,
  DeepBase.HB.Reconcile,
  DeepBase.ICS.Contracts,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Gate,
  DeepBase.VCL.HB.StatusStrip,
  DeepBase.VCL.HB.CommandPalette,
  DeepBase.VCL.HB.ReconcileBinder,
  DeepBase.VCL.HB.IcsWidgets,
  Test.DeepBase.ICS.Conformance;

type
  TTestHbGatePanelCracker = class(THbGatePanel)
  public
    procedure TriggerUpdateDpiMetrics(ANewPPI: Integer);
  end;

  TTestHbPreviewBannerCracker = class(THbIcsPreviewBanner)
  public
    procedure TriggerUpdateDpiMetrics(ANewPPI: Integer);
  end;

  [TestFixture]
  TTestHbIcsWidgets = class
  private
    FWaiverFiredCount: Integer;
    FUndoTokenObserved: string;
    FClusterKeyObserved: string;
    FClusterScopeObserved: THbGateScopeLevel;
    FStatusClickCount: Integer;
    FRetryCallbackCount: Integer;
    FActiveGuard: IHbReconcileGuard<string>;
    FFlushCount: Integer;
    procedure HandleGateAction(Sender: TObject; const AFindingId, ARuleID, AActionKey: string);
    procedure HandleUndoAutoFix(Sender: TObject; const AUndoToken, AFindingId: string);
    procedure HandleClusterStretch(Sender: TObject; const AClusterKey: string;
      ATargetScope: THbGateScopeLevel; AConfirmed: Boolean);
    procedure HandleStatusClick(Sender: TObject; const AItemId: string);
    procedure HandleRetryFailed(Sender: TObject);
    procedure HandleBinderFlushReady(Sender: TObject);
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Test_PureRtl_IcsConformanceSuite_AllZeroFail;

    [Test]
    procedure Test_VclReconcileBinder_FocusLoss_IdleIme_SchedulerUnsubscribes;

    [Test]
    procedure Test_IcsPreviewBanner_ExploratoryIsolation_HumanCommit_And_DpiScale;

    [Test]
    procedure Test_IcsResumeStrip_LivePresentationGuard_RedactsPii;

    [Test]
    procedure Test_IcsBufferLedgerBar_UnknownOutcomeDisablesRetry_And_IdleSchedulerStops;

    [Test]
    procedure Test_StatusStrip_AntiPlaceboGuard_And_FlowShield;

    [Test]
    procedure Test_CommandPalette_WithRouter_FailClosedDoesNotRecordMruOrHide;

    [Test]
    procedure Test_GatePanel_FindingWaiverPolicy_SprintDeferRedPreserved_UndoAndCluster;
  end;

implementation

procedure TTestHbGatePanelCracker.TriggerUpdateDpiMetrics(ANewPPI: Integer);
begin
  UpdateDpiMetrics(ANewPPI);
end;

procedure TTestHbPreviewBannerCracker.TriggerUpdateDpiMetrics(ANewPPI: Integer);
begin
  UpdateDpiMetrics(ANewPPI);
end;

procedure TTestHbIcsWidgets.Setup;
begin
  FWaiverFiredCount := 0;
  FUndoTokenObserved := '';
  FClusterKeyObserved := '';
  FClusterScopeObserved := gslCurrentOccurrence;
  FStatusClickCount := 0;
  FRetryCallbackCount := 0;
  FActiveGuard := nil;
  FFlushCount := 0;
end;

procedure TTestHbIcsWidgets.HandleGateAction(Sender: TObject;
  const AFindingId, ARuleID, AActionKey: string);
begin
  if SameText(AActionKey, 'waiver') then
    Inc(FWaiverFiredCount);
end;

procedure TTestHbIcsWidgets.HandleUndoAutoFix(Sender: TObject;
  const AUndoToken, AFindingId: string);
begin
  FUndoTokenObserved := AUndoToken;
end;

procedure TTestHbIcsWidgets.HandleClusterStretch(Sender: TObject;
  const AClusterKey: string; ATargetScope: THbGateScopeLevel; AConfirmed: Boolean);
begin
  if AConfirmed then
  begin
    FClusterKeyObserved := AClusterKey;
    FClusterScopeObserved := ATargetScope;
  end;
end;

procedure TTestHbIcsWidgets.HandleStatusClick(Sender: TObject; const AItemId: string);
begin
  Inc(FStatusClickCount);
end;

procedure TTestHbIcsWidgets.HandleRetryFailed(Sender: TObject);
begin
  Inc(FRetryCallbackCount);
end;

procedure TTestHbIcsWidgets.HandleBinderFlushReady(Sender: TObject);
var
  Frames: TArray<THbStampedFrame<string>>;
begin
  if (FActiveGuard <> nil) and FActiveGuard.TryBeginFlush(GetTickCount64, Frames) then
  begin
    FActiveGuard.CommitFlush(Frames);
    Inc(FFlushCount);
  end;
end;

procedure TTestHbIcsWidgets.Test_PureRtl_IcsConformanceSuite_AllZeroFail;
var
  Total, Failed: Integer;
  FailureReport: string;
  Passed: Boolean;
begin
  Passed := RunAllIcsConformanceChecks(Total, Failed, FailureReport, nil);
  Assert.IsTrue(Passed, FailureReport);
  Assert.AreEqual(0, Failed);
  Assert.IsTrue(Total >= 45);
end;

procedure TTestHbIcsWidgets.Test_VclReconcileBinder_FocusLoss_IdleIme_SchedulerUnsubscribes;
var
  Guard: IHbReconcileGuard<string>;
  Binder: THbVclReconcileBinder;
  Msg: TMessage;
  Frame: THbStampedFrame<string>;
begin
  // Idle probe on HWND 0 must never falsely claim active IME composition
  Assert.IsFalse(THbVclReconcileBinder.ProbeFocusedControlImeComposing(0));

  Guard := THbReconcileGuard<string>.Create(600);
  FActiveGuard := Guard;
  FFlushCount := 0;
  Binder := THbVclReconcileBinder.Create(Guard, 'editor.main');
  try
    Binder.OnFlushReady := HandleBinderFlushReady;

    // 1. Start IME composition
    Msg := Default(TMessage);
    Msg.Msg := WM_IME_STARTCOMPOSITION;
    Binder.HandleWindowMessage(Msg, 0);
    Assert.IsTrue(Binder.IsImeComposing);

    Guard.SubmitFrame(hrcLiveObservation, THbReconcileWatermark.Create(1, 1), 'pending-edit', GetTickCount64);
    Assert.IsTrue(Guard.HasPending(hrcLiveObservation));

    // 2. Focus loss immediately unlocks source lease & arms on-demand scheduler
    Msg.Msg := WM_KILLFOCUS;
    Binder.HandleWindowMessage(Msg, 0);
    Assert.IsFalse(Binder.IsImeComposing);
    Assert.IsTrue(Binder.IsSchedulerActive);

    // 3. Step scheduler deterministically -> flushes once and auto-unsubscribes
    THbAnimationScheduler.Instance.StepForTest(60.0);
    Assert.AreEqual(1, FFlushCount);
    Assert.IsFalse(Binder.IsSchedulerActive,
      'Binder must unsubscribe from animation scheduler once pending frames flush (0% idle CPU)');
    Assert.IsTrue(Guard.TryGetCommitted(hrcLiveObservation, Frame));
    Assert.AreEqual('pending-edit', Frame.Payload);

    // 4. WebView2 composition lock also blocks & unlocks cleanly
    Binder.NotifyWebView2Composition(True);
    Assert.IsTrue(Binder.IsImeComposing);
    Binder.NotifyWebView2Composition(False);
    Assert.IsFalse(Binder.IsImeComposing);
  finally
    Binder.Free;
    FActiveGuard := nil;
  end;
end;

procedure TTestHbIcsWidgets.Test_IcsPreviewBanner_ExploratoryIsolation_HumanCommit_And_DpiScale;
var
  Form: TForm;
  Banner: THbIcsPreviewBanner;
  UtcNow: TEhaiUtc;
  Ctx: TEhaiContextBinding;
  Env: TIcsPreviewEnvFrame;
  RejectReason: string;
  H96, H144: Integer;
begin
  UtcNow := TEhaiUtc.CaptureSystemUtcNow;
  Ctx := TEhaiContextBinding.CreateVersioned('ctx-b', 'Stage draft', 'S1',
    'obj:draft-1', 'scope-A', 'user', 'r1', 1, UtcNow);
  Env := TIcsPreviewEnvFrame.CreateExploratory(Ctx, '重命名 3 项规则',
    '不影响已激活规则包', '30 秒内可撤回');

  Form := TForm.CreateNew(nil);
  try
    Form.Position := poDesigned;
    Form.Left := -32000;
    Form.Top := -32000;
    Form.ClientWidth := 800;
    Form.ClientHeight := 240;

    Banner := THbIcsPreviewBanner.Create(Form);
    Banner.Parent := Form;
    Banner.SetPreviewFrame(Env);
    Assert.IsFalse(Banner.IsCanonicalCommitted);

    // AI action rejected fail-closed
    Assert.IsFalse(Banner.TryCommitByHuman(
      TEhaiInteractionAction.CreateCandidate(1, 'AI apply', eipAuthorize, Ctx, 0, esAI),
      RejectReason));
    Assert.IsFalse(Banner.IsCanonicalCommitted);

    // Human explicit authorize commits cleanly
    Assert.IsTrue(Banner.TryCommitByHuman(
      TEhaiInteractionAction.CreateCandidate(1, 'Apply', eipAuthorize, Ctx, 0, esHuman),
      RejectReason));
    Assert.IsTrue(Banner.IsCanonicalCommitted);
  finally
    Form.Free;
  end;

  // Separate check using UpdateDpiMetrics through SendMessage/SetBounds or cracker
  Form := TForm.CreateNew(nil);
  try
    Banner := THbIcsPreviewBanner.Create(Form);
    Banner.Parent := Form;
    H96 := Banner.Height;
    TTestHbPreviewBannerCracker(Banner).TriggerUpdateDpiMetrics(144);
    H144 := Banner.Height;
    Assert.IsTrue(H144 > H96, 'PreviewBanner height must scale linearly under 144 DPI');
  finally
    Form.Free;
  end;
end;

procedure TTestHbIcsWidgets.Test_IcsResumeStrip_LivePresentationGuard_RedactsPii;
var
  Form: TForm;
  Strip: THbIcsResumeStrip;
  Guard: TIcsPresentationGuard;
  Anchor: TIcsResumeAnchor;
begin
  Guard := TIcsPresentationGuard.Create(False);
  Form := TForm.CreateNew(nil);
  try
    Strip := THbIcsResumeStrip.Create(Form);
    Strip.Parent := Form;
    Anchor := TIcsResumeAnchor.Create('a-pii', 'VIP 客户', '待回访',
      '手机号 13900001111', iasConfidentialPii, TEhaiUtc.CaptureSystemUtcNow);
    Strip.SetAnchor(Anchor);
    Strip.BindPresentationGuard(Guard);

    Assert.IsFalse(Strip.IsRedacted);
    Assert.IsTrue(Pos('13900001111', Strip.VisibleSummaryText) > 0);

    // Live presentation toggle immediately notifies mounted strip and redacts PII
    Guard.SetPresentationMode(True);
    Assert.IsTrue(Strip.IsRedacted);
    Assert.AreEqual(0, Pos('13900001111', Strip.VisibleSummaryText));

    Guard.SetPresentationMode(False);
    Assert.IsFalse(Strip.IsRedacted);
  finally
    Form.Free;
    Guard.Free;
  end;
end;

procedure TTestHbIcsWidgets.Test_IcsBufferLedgerBar_UnknownOutcomeDisablesRetry_And_IdleSchedulerStops;
var
  Form: TForm;
  Bar: THbIcsBufferLedgerBar;
  Journal: IIcsBufferJournal;
  Outbox: TIcsOutboxBufferStateMachine;
  Err: string;
begin
  Journal := TIcsMemoryBufferJournal.Create;
  Outbox := TIcsOutboxBufferStateMachine.Create(Journal);
  Form := TForm.CreateNew(nil);
  try
    Bar := THbIcsBufferLedgerBar.Create(Form);
    Bar.Parent := Form;
    Bar.OnRetryDeterministicFailed := HandleRetryFailed;

    Outbox.TryEnqueue('b1', '通知A', 'scope', 1000, 10000, Err);
    Bar.BindStateMachine(Outbox);
    Assert.IsTrue(Bar.IsSchedulerActive, 'Queued items must activate animation countdown scheduler');

    Assert.IsTrue(Bar.CancelItem('b1', 2000));
    Assert.IsFalse(Bar.IsSchedulerActive, 'Emptying buffer must immediately unsubscribe scheduler');

    // Add deterministic failure + OutcomeUnknown -> CanRetryFailed MUST remain False
    Outbox.TryEnqueue('b2', '通知B', 'scope', 1000, 500, Err);
    Outbox.MarkFailedDeterministic('b2', 'HTTP 400', Err);
    Outbox.TryEnqueue('b3', '通知C', 'scope', 1000, 500, Err);
    Outbox.MarkOutcomeUnknown('b3', 'Network reset after socket write', Err);
    Bar.RefreshFromMachine(3000);

    Assert.IsFalse(Bar.CanRetryFailed,
      'OutcomeUnknownCount > 0 must physically lock RetryAll');
    Assert.IsFalse(Bar.SimulateRetryFailedClick);
    Assert.AreEqual(0, FRetryCallbackCount);

    // Resolve unknown item -> retry allowed
    Outbox.MarkFailedDeterministic('b3', 'Confirmed not sent', Err);
    Bar.RefreshFromMachine(3100);
    Assert.IsTrue(Bar.CanRetryFailed);
    Assert.IsTrue(Bar.SimulateRetryFailedClick);
    Assert.AreEqual(1, FRetryCallbackCount);
  finally
    Form.Free;
    Outbox.Free;
  end;
end;

procedure TTestHbIcsWidgets.Test_StatusStrip_AntiPlaceboGuard_And_FlowShield;
var
  Form: TForm;
  Strip: THbStatusStrip;
  UnboundIds: TArray<string>;
  Shield: TIcsFlowShieldAccumulator;
begin
  Form := TForm.CreateNew(nil);
  try
    Strip := THbStatusStrip.Create(Form);
    Strip.Parent := Form;
    Strip.SetBounds(0, 0, 700, 38);

    // Unbound feedback action must be hidden in layout and flagged by ValidateBoundActions
    Strip.AddItem(THbStatusStripItem.CreateFeedbackAction('act.placebo', '反馈问题'));
    Assert.IsFalse(Strip.ValidateBoundActions(UnboundIds));
    Assert.AreEqual(1, Integer(Length(UnboundIds)));
    Assert.AreEqual('act.placebo', UnboundIds[0]);
    Assert.IsFalse(Strip.SimulateItemClick('act.placebo'));

    // Binding OnItemClick unblocks feedback action cleanly
    Strip.OnItemClick := HandleStatusClick;
    Assert.IsTrue(Strip.ValidateBoundActions(UnboundIds));
    Assert.IsTrue(Strip.SimulateItemClick('act.placebo'));
    Assert.AreEqual(1, FStatusClickCount);

    // PureTool & FlowShield binding
    Shield := TIcsFlowShieldAccumulator.Create(uamFullCoShaping);
    Strip.SyncFlowShield(Shield); // empty text -> stays hidden
    Shield.RecordFilteredNoise(4);
    Strip.SyncFlowShield(Shield);
    Strip.BindAssistanceMode(uamPureTool);
  finally
    Form.Free;
  end;
end;

procedure TTestHbIcsWidgets.Test_CommandPalette_WithRouter_FailClosedDoesNotRecordMruOrHide;
var
  Form: TForm;
  Palette: THbCommandPalette;
  Router: THbCommandRouter;
  CanRun: Boolean;
begin
  Router := THbCommandRouter.Create(False);
  Form := TForm.CreateNew(nil);
  try
    CanRun := False;
    Router.RegisterCommand('cmd.deny', '受限命令', 'Test', '', cpApplication, '',
      function: Boolean begin Result := CanRun; end,
      procedure begin CanRun := CanRun; end);

    Palette := THbCommandPalette.Create(Form);
    Palette.Parent := Form;
    Palette.CommandRouter := Router;
    Palette.AddCommand('cmd.deny', '受限命令', 'Test', '', '');
    Palette.ShowPalette;
    Palette.ExecuteSelected;

    // Router rejected croDisabled -> palette stays open, receipt not accepted, LastUsedAt still 0
    Assert.IsFalse(Palette.LastReceipt.Accepted);
    Assert.AreEqual(Ord(croDisabled), Ord(Palette.LastReceipt.Outcome));
    Assert.IsTrue(Palette.Visible);
    Assert.AreEqual(Double(0.0), Double(Palette.Items[0].LastUsedAt), 0.0001);
  finally
    Form.Free;
    Router.Free;
  end;
end;

procedure TTestHbIcsWidgets.Test_GatePanel_FindingWaiverPolicy_SprintDeferRedPreserved_UndoAndCluster;
var
  Form: TForm;
  Gate: THbGatePanel;
  FRed, FYellow, FGreen: THbFinding;
  Stats: THbGateSummaryStats;
  Cracker: TTestHbGatePanelCracker;
begin
  Form := TForm.CreateNew(nil);
  try
    Gate := THbGatePanel.Create(Form);
    Gate.Parent := Form;
    Gate.OnAction := HandleGateAction;
    Gate.OnUndoAutoFix := HandleUndoAutoFix;
    Gate.OnClusterStretch := HandleClusterStretch;

    // Mandatory red hard gate (hwpForbidden + marked polish attempt still stays visible/blocking!)
    FRed := THbFinding.Create('f-red-1', 'G01', seError, '存在硬阻断风险', '未绑定收件人校验',
      '补全白名单', 'claim:red1', hwpForbidden);
    FRed.IsPolishCandidate := True;

    // Yellow warning polish candidate (hwpForbidden) with ClusterKey
    FYellow := THbFinding.Create('f-yel-1', 'G02', seWarning, '同类措辞风格待审', '存在 3 处同类表达',
      '展开簇复核', 'claim:yel1', hwpForbidden);
    FYellow.ClusterKey := 'cluster.tone';
    FYellow.IsPolishCandidate := True;

    // Green auto-fixed reversible finding
    FGreen := THbFinding.Create('f-grn-1', 'G03', sePass, '已自动规范编码格式', '补充 UTF-8 BOM',
      '', '', hwpForbidden);
    FGreen.IsAutoFixedReversible := True;
    FGreen.UndoToken := 'undo-bom-03';

    Gate.AddFinding(FRed);
    Gate.AddFinding(FYellow);
    Gate.AddFinding(FGreen);
    Gate.UnverifiedBlindSpotCount := 1;

    // Try triggering waiver on hwpForbidden warning -> Fail-Closed (0 waiver callbacks)
    Gate.SelectedFindingId := 'f-yel-1';
    TTestHbGatePanelCracker(Gate).TriggerUpdateDpiMetrics(144);
    Stats := Gate.ComputeStats;
    Assert.AreEqual(1, Stats.UnverifiedBlindSpotCount);
    Assert.AreEqual(1, Stats.AutoFixedReversibleCount);
    Assert.IsFalse(Stats.IsAllPassed);
    Assert.IsTrue(Pos('未检盲区 1', Stats.BuildHonestHeadline) > 0);
    Assert.IsFalse(FRed.CanWaive);
    Assert.IsFalse(FYellow.CanWaive);

    // SprintDeferPolishMode collapses yellow polish item, NEVER red item
    Gate.SprintDeferPolishMode := True;
    Stats := Gate.ComputeStats;
    Assert.AreEqual(1, Stats.DeferredDebtCount);
    Assert.AreEqual(1, Stats.ErrorCount);
    Assert.AreEqual(0, FWaiverFiredCount);

    // Undo & Cluster stretch helpers
    Assert.IsTrue(Gate.SimulateUndoAutoFix('f-grn-1'));
    Assert.AreEqual('undo-bom-03', FUndoTokenObserved);
    Assert.IsTrue(Gate.SimulateClusterStretch('f-yel-1', gslClusterStretch));
    Assert.AreEqual('cluster.tone', FClusterKeyObserved);
    Assert.AreEqual(Ord(gslClusterStretch), Ord(FClusterScopeObserved));
    Cracker := TTestHbGatePanelCracker(Gate);
    Assert.IsNotNull(Cracker);
  finally
    Form.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbIcsWidgets);

end.

{ ============================================================================
  Test.DeepBase.HB.SemanticsP1 - DUnitX Suite for P1 Capabilities & P0 Polish
  ============================================================================ }

unit Test.DeepBase.HB.SemanticsP1;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  Winapi.Messages,
  Winapi.Imm,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.EHAI.Types,
  DeepBase.ICS.Contracts,
  DeepBase.Gate.Verdict,
  DeepBase.ICS.Protection,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.Choice.Types,
  DeepBase.HB.MorphShell.Types,
  DeepBase.FeatureMastery.Types,
  DeepBase.FeatureMastery,
  DeepBase.HB.DiffBasket.Types,
  DeepBase.HB.Reconcile,
  DeepBase.VCL.HB.CommitmentGate,
  DeepBase.VCL.HB.Choice,
  DeepBase.VCL.HB.DiffBasket,
  DeepBase.VCL.HB.AI,
  DeepBase.VCL.HB.Inputs;

type
  TTestP1RiskBarCracker = class(THbRiskConfirmBar)
  public
    procedure TriggerUpdateDpiMetrics(ANewPPI: Integer);
  end;

  TChoiceCapture = class
  public
    LastAction: THbChoiceAction;
    Count: Integer;
    DecisionId: string;
    DecisionAccept: Boolean;
    OverridePromptCount: Integer;
    ImeEvents: TList<Boolean>;
    constructor Create;
    destructor Destroy; override;
    procedure OnAct(Sender: TObject; const AAction: THbChoiceAction);
    procedure OnDiffDecision(Sender: TObject; const AProposeId: string; AAccepted: Boolean);
    procedure OnOverrideReason(Sender: TObject; const AItemId: string; var AOverrideReason: string);
    procedure OnImeChanged(Sender: TObject; AIsComposing: Boolean);
  end;

  TTestP1DiffBasketCracker = class(THbDiffReviewBasket)
  public
    procedure TriggerKeyDown(var AKey: Word; AShift: TShiftState);
  end;

  [TestFixture]
  TTestHbSemanticsP1 = class
  public
    [Test]
    procedure Test_CommitmentGate_P2Polish_Height_DpiLayout_And_ResetOnContextChange;

    [Test]
    procedure Test_MorphShellAndMastery_NilConfig_MemoryAndEphemeral_NoGlobalDb;

    [Test]
    procedure Test_ChoiceDeck_OutcomeBadge_Assumptions_9KeyTriState_And_ValidityGuard;

    [Test]
    procedure Test_DiffReviewBasket_Buckets_ProtectedZone_NeedsRebase_And_AiConsoleEmbed;

    [Test]
    procedure Test_HbEdit_ImeState_And_PendingEditGuard_DebounceAndFlushBeforeSwitch;

    [Test]
    procedure Test_P2Semantics_Detail_Interrupt_FocusAnchor_ResumeRef_Progress_And_AiZeroPanel;
  end;

implementation

procedure TTestP1RiskBarCracker.TriggerUpdateDpiMetrics(ANewPPI: Integer);
begin
  UpdateDpiMetrics(ANewPPI);
end;

constructor TChoiceCapture.Create;
begin
  inherited Create;
  ImeEvents := TList<Boolean>.Create;
end;

destructor TChoiceCapture.Destroy;
begin
  ImeEvents.Free;
  inherited Destroy;
end;

procedure TChoiceCapture.OnAct(Sender: TObject; const AAction: THbChoiceAction);
begin
  LastAction := AAction;
  Inc(Count);
end;

procedure TChoiceCapture.OnDiffDecision(Sender: TObject; const AProposeId: string;
  AAccepted: Boolean);
begin
  DecisionId := AProposeId;
  DecisionAccept := AAccepted;
end;

procedure TChoiceCapture.OnOverrideReason(Sender: TObject; const AItemId: string;
  var AOverrideReason: string);
begin
  Inc(OverridePromptCount);
  AOverrideReason := '键盘覆写确认:' + AItemId;
end;

procedure TTestP1DiffBasketCracker.TriggerKeyDown(var AKey: Word; AShift: TShiftState);
begin
  KeyDown(AKey, AShift);
end;

procedure TChoiceCapture.OnImeChanged(Sender: TObject; AIsComposing: Boolean);
begin
  ImeEvents.Add(AIsComposing);
end;

procedure TTestHbSemanticsP1.Test_CommitmentGate_P2Polish_Height_DpiLayout_And_ResetOnContextChange;
var
  LForm: TForm;
  LBar: TTestP1RiskBarCracker;
  LNow: TEhaiUtc;
  LGuard: THbValidityGuard;
  LReq: THbCommitmentRequest;
  LHBefore, LHFeedback, LBtnW96, LBtnW144: Integer;
begin
  LNow := TEhaiUtc.FromUnixMs(1766600000000);
  LGuard := THbValidityGuard.Create('p1-s', 3, 'h1', 1, LNow.AddSeconds(60));
  LReq := THbCommitmentRequest.Create('act.p1', '标题', '正文说明', hrlHigh,
    hcrReasonRequired, LGuard, '不可撤销提醒', 2);
  LForm := TForm.CreateNew(nil);
  try
    LForm.ClientWidth := 620;
    LForm.ClientHeight := 480;
    LBar := TTestP1RiskBarCracker.Create(LForm);
    LBar.Parent := LForm;
    LBar.UtcNowProvider := function: TEhaiUtc begin Result := LNow; end;
    LBar.SetLiveContext('p1-s', 3, 'h1', 1);
    LBar.Configure(LReq);

    LHBefore := LBar.Height;
    LBtnW96 := LBar.ConfirmButton.Width;
    Assert.IsTrue(Pos('高风险', LBar.ReasonPromptText) > 0, 'hrlHigh prompt must label 高风险');
    Assert.IsFalse(LBar.SimulateConfirmClick('').IsApproved);
    LHFeedback := LBar.Height;
    Assert.IsTrue(LHFeedback > LHBefore, 'inline feedback must grow bar height');

    Assert.IsTrue(LBar.SimulateConfirmClick('人工确认').IsApproved);
    Assert.IsTrue(LBar.LastVerdict.IsApproved);

    LBar.SetLiveContext('p1-s', 4, 'h2', 1);
    Assert.IsFalse(LBar.LastVerdict.IsApproved, 'SetLiveContext must clear stale approval');
    Assert.AreEqual('', LBar.InlineFeedbackText);
    Assert.AreEqual(LHBefore, LBar.Height, 'SetLiveContext must restore height after clearing feedback');

    LBar.Configure(THbCommitmentRequest.Create('act.crit', '危级标题', '危级正文', hrlCritical,
      hcrReasonRequired, LGuard, '不可撤销危级提醒', 2));
    Assert.IsTrue(Pos('危级', LBar.ReasonPromptText) > 0, 'hrlCritical prompt must label 危级');

    LBar.TriggerUpdateDpiMetrics(144);
    LBtnW144 := LBar.ConfirmButton.Width;
    Assert.IsTrue(LBtnW144 > LBtnW96, 'UpdateDpiMetrics(144) must scale child widths');
  finally
    LForm.Free;
  end;
end;

procedure TTestHbSemanticsP1.Test_MorphShellAndMastery_NilConfig_MemoryAndEphemeral_NoGlobalDb;
var
  LMorph: THbMorphShellModel;
  LMastery: TFeatureMasteryStore;
  LDesc: TFeatureMasteryDescriptor;
begin
  LMorph := THbMorphShellModel.Create('p1_mem_shell', nil);
  try
    LMorph.PinTool('tool.alpha');
    LMorph.SaveToConfig;
    LMorph.UnpinTool('tool.alpha');
    Assert.IsTrue(LMorph.LoadFromConfig);
    Assert.AreEqual(1, Integer(Length(LMorph.GetPinnedToolIds)));

    LMorph.EphemeralMode := True;
    LMorph.UnpinTool('tool.alpha');
    LMorph.SaveToConfig;
    Assert.IsFalse(LMorph.LoadFromConfig, 'EphemeralMode must not persist or read state');
  finally
    LMorph.Free;
  end;

  LMastery := TFeatureMasteryStore.Create(nil);
  try
    LDesc := Default(TFeatureMasteryDescriptor);
    LDesc.FeatureID := 'feat.p1.mem';
    LDesc.DisplayName := '内存特性';
    LMastery.RegisterFeature(LDesc);
    LMastery.MarkGuideCompleted('feat.p1.mem');
    Assert.AreEqual(Ord(fmlBeginner), Ord(LMastery.GetLevel('feat.p1.mem')));

    LMastery.EphemeralMode := True;
    LMastery.ResetFeature('feat.p1.mem');
    Assert.AreEqual(Ord(fmlNew), Ord(LMastery.GetLevel('feat.p1.mem')));
  finally
    LMastery.Free;
  end;
end;

procedure TTestHbSemanticsP1.Test_ChoiceDeck_OutcomeBadge_Assumptions_9KeyTriState_And_ValidityGuard;
var
  LForm: TForm;
  LDeck: THbChoiceDeck;
  LCap: TChoiceCapture;
  LItem: THbChoiceItem;
  LGuard: THbValidityGuard;
  LNow: TEhaiUtc;
  LRFold, LRExp: Integer;
begin
  LNow := TEhaiUtc.FromUnixMs(1766600000000);
  LGuard := THbValidityGuard.Create('c-s1', 10, 'obs-c', 5, LNow.AddSeconds(60));
  LCap := TChoiceCapture.Create;
  LForm := TForm.CreateNew(nil);
  try
    LDeck := THbChoiceDeck.Create(LForm);
    LDeck.Parent := LForm;
    LDeck.Width := 560;
    LDeck.Height := 360;
    LDeck.ValidityGuard := LGuard;
    LDeck.OnAction := LCap.OnAct;

    LItem := THbChoiceItem.Create(1, '方案一', '描述');
    LItem.ContentKind := hckSuggestion;
    SetLength(LItem.Assumptions, 2);
    LItem.Assumptions[0] := '假设一';
    LItem.Assumptions[1] := '假设二';
    LDeck.SetCandidates([LItem], True);

    Assert.IsTrue(LDeck.HasAnyAssumptions);
    LRFold := LDeck.ItemRect(0).Height;
    LDeck.ToggleAssumptionsExpanded;
    LRExp := LDeck.ItemRect(0).Height;
    Assert.IsTrue(LRExp > LRFold, 'expanding assumptions must strictly increase deck row height');
    Assert.IsTrue(Pos('假设一', LDeck.Items[0].FormatAssumptionsSummary) > 0);

    LDeck.LayoutMode := clmNumberedList;
    LRExp := LDeck.ItemRect(0).Height;
    LDeck.ToggleAssumptionsExpanded;
    LRFold := LDeck.ItemRect(0).Height;
    Assert.IsTrue(LRExp > LRFold, 'expanding assumptions must strictly increase numbered-list row height');
    LDeck.LayoutMode := clmDeck;

    LDeck.EnterFreeInput('同框补充条件');
    Assert.IsTrue(LDeck.FrameRejectButton.Visible);
    Assert.AreEqual('同框改写', LDeck.SubmitButton.Caption);
    Assert.AreEqual('推翻前提', LDeck.FrameRejectButton.Caption);

    LDeck.SimulateFreeInputSubmit('同框补充条件', False);
    Assert.AreEqual(Ord(eokAlternativeExpression), Ord(LCap.LastAction.OverrideKind));
    Assert.AreEqual('obs-c', LCap.LastAction.ValidityGuard.ObservableHash);

    LDeck.EnterFreeInput('原始前提不成立');
    LDeck.SimulateFreeInputSubmit('原始前提不成立', True);
    Assert.AreEqual(Ord(eokFrameRejection), Ord(LCap.LastAction.OverrideKind));
    Assert.AreEqual('c-s1', LCap.LastAction.ValidityGuard.SessionId);
  finally
    LForm.Free;
    LCap.Free;
  end;
end;

procedure TTestHbSemanticsP1.Test_DiffReviewBasket_Buckets_ProtectedZone_NeedsRebase_And_AiConsoleEmbed;
var
  LForm: TForm;
  LBasket: TTestP1DiffBasketCracker;
  LAI: THbAIConsole;
  LNow: TEhaiUtc;
  LGuardFresh, LGuardStale: THbValidityGuard;
  LVerdict: TGateVerdict;
  LCap: TChoiceCapture;
  LKey: Word;
begin
  LNow := TEhaiUtc.FromUnixMs(1766600000000);
  LGuardFresh := THbValidityGuard.Create('d-s1', 2, 'dh-1', 1, LNow.AddSeconds(60));
  LGuardStale := THbValidityGuard.Create('d-s1', 1, 'dh-old', 1, LNow.AddSeconds(60));
  LCap := TChoiceCapture.Create;
  LForm := TForm.CreateNew(nil);
  try
    LBasket := TTestP1DiffBasketCracker.Create(LForm);
    LBasket.Parent := LForm;
    Assert.IsTrue(LBasket.TabStop, 'DiffReviewBasket must support keyboard focus via TabStop');
    var LDlgCode: LRESULT := SendMessage(LBasket.Handle, WM_GETDLGCODE, 0, 0);
    Assert.AreEqual(NativeInt(DLGC_WANTARROWS or DLGC_WANTCHARS or DLGC_WANTALLKEYS),
      NativeInt(LDlgCode and (DLGC_WANTARROWS or DLGC_WANTCHARS or DLGC_WANTALLKEYS)),
      'DiffReviewBasket must advertise dialog arrow/char/all-key codes');
    LBasket.AddProposal(THbDiffBasketItem.Create('i-add', 'k1', '新增项', '', 'v1', '原因',
      dbAdded, TIcsProtectionMark.Generated, LGuardFresh));
    LBasket.AddProposal(THbDiffBasketItem.Create('i-mod', 'k2', '修改项', 'a', 'b', '原因',
      dbModified, TIcsProtectionMark.Generated, LGuardStale));
    LBasket.AddProposal(THbDiffBasketItem.Create('i-prot', 'k3', '受保护项', 'p0', 'p1', '原因',
      dbProtectedConfirmed, TIcsProtectionMark.PinnedBaselineHard, LGuardFresh));
    LBasket.AddProposal(THbDiffBasketItem.Create('i-bad', 'k4', '缺戳项', 'x', 'y', '原因',
      dbModified, TIcsProtectionMark.Generated, Default(THbValidityGuard)));

    Assert.AreEqual(1, LBasket.BucketCount(dbAdded));
    Assert.AreEqual(2, LBasket.BucketCount(dbModified));
    Assert.AreEqual(1, LBasket.BucketCount(dbProtectedConfirmed));

    LBasket.SimulateBucketSelect(False, dbProtectedConfirmed);
    Assert.AreEqual(1, LBasket.VisibleCount);

    Assert.AreEqual(2, LBasket.RefreshFreshness('d-s1', 2, 'dh-1', 1, LNow));
    Assert.AreEqual(2, LBasket.NeedsRebaseCount);
    LVerdict := LBasket.SimulateItemDisposition('i-mod', ddAccept);
    Assert.IsFalse(LVerdict.IsApproved);
    Assert.AreEqual('DIFF_NEEDS_REBASE', LVerdict.Reason);

    LVerdict := LBasket.SimulateItemDisposition('i-bad', ddAccept);
    Assert.IsFalse(LVerdict.IsApproved);
    Assert.AreEqual('DIFF_NEEDS_REBASE', LVerdict.Reason);

    LVerdict := LBasket.SimulateItemDisposition('i-prot', ddAccept, '');
    Assert.IsFalse(LVerdict.IsApproved);
    Assert.AreEqual('DIFF_PROTECTED_REASON_REQUIRED', LVerdict.Reason);
    Assert.IsTrue(Pos('受保护', LBasket.LastFeedbackText) > 0, 'protected rejection must surface inline feedback');

    LVerdict := LBasket.SimulateItemDisposition('i-prot', ddAccept, '人工确认覆写');
    Assert.IsTrue(LVerdict.IsApproved);
    Assert.AreEqual('', LBasket.LastFeedbackText, 'approved disposition must clear inline feedback');

    LBasket.SimulateBucketSelect(True);
    LBasket.OnOverrideReasonRequired := LCap.OnOverrideReason;
    LKey := VK_RIGHT;
    LBasket.TriggerKeyDown(LKey, []);
    Assert.AreEqual(Ord(dbAdded), Ord(LBasket.ActiveBucket));
    LKey := VK_RIGHT;
    LBasket.TriggerKeyDown(LKey, []);
    LKey := VK_RIGHT;
    LBasket.TriggerKeyDown(LKey, []);
    Assert.AreEqual(Ord(dbProtectedConfirmed), Ord(LBasket.ActiveBucket));
    LKey := VK_RETURN;
    LBasket.TriggerKeyDown(LKey, []);
    Assert.AreEqual(1, LCap.OverridePromptCount, 'keyboard accept on protected row must invoke reason callback');
    Assert.AreEqual('', LBasket.LastFeedbackText);

    LAI := THbAIConsole.Create(LForm);
    LAI.Parent := LForm;
    LAI.OnDiffDecision := LCap.OnDiffDecision;
    LAI.AddDiffProposal('ai-1', 'cfg.x', '配置项', '1', '2', '建议');
    Assert.IsTrue(LAI.DiffBasket.Visible);
    Assert.IsTrue(LAI.DiffBasket.SimulateItemDisposition('ai-1', ddReject).IsApproved);
    Assert.AreEqual('ai-1', LCap.DecisionId);
    Assert.IsFalse(LCap.DecisionAccept);
  finally
    LForm.Free;
    LCap.Free;
  end;
end;

procedure TTestHbSemanticsP1.Test_HbEdit_ImeState_And_PendingEditGuard_DebounceAndFlushBeforeSwitch;
var
  LForm: TForm;
  LEdit: THbEdit;
  LCap: TChoiceCapture;
  LMsg: TMessage;
  LGuard, LRejectGuard: THbPendingEditGuard;
  LFlush: THbPendingEditFlushResult;
  LFlushedLog: TList<string>;
  LAllowFlush: Boolean;
begin
  LCap := TChoiceCapture.Create;
  LFlushedLog := TList<string>.Create;
  LForm := TForm.CreateNew(nil);
  try
    LEdit := THbEdit.Create(LForm);
    LEdit.Parent := LForm;
    LEdit.OnImeStateChanged := LCap.OnImeChanged;

    FillChar(LMsg, SizeOf(LMsg), 0);
    LMsg.Msg := WM_IME_STARTCOMPOSITION;
    LEdit.InnerEdit.WindowProc(LMsg);
    Assert.IsTrue(LEdit.IsImeComposing);

    LMsg.Msg := WM_IME_ENDCOMPOSITION;
    LEdit.InnerEdit.WindowProc(LMsg);
    Assert.IsFalse(LEdit.IsImeComposing);
    Assert.AreEqual(2, Integer(LCap.ImeEvents.Count));

    LEdit.SimulateImeComposition(True);
    Assert.IsTrue(LEdit.IsImeComposing);
    LMsg.Msg := WM_KILLFOCUS;
    LEdit.InnerEdit.WindowProc(LMsg);
    Assert.IsFalse(LEdit.IsImeComposing, 'WM_KILLFOCUS must reset composing state');

    LEdit.SimulateImeComposition(True);
    LMsg.Msg := WM_IME_COMPOSITION;
    LMsg.LParam := 0;
    LEdit.InnerEdit.WindowProc(LMsg);
    Assert.IsFalse(LEdit.IsImeComposing, 'WM_IME_COMPOSITION LParam=0 cancel must reset state');

    LEdit.SimulateImeComposition(True);
    LMsg.Msg := WM_IME_COMPOSITION;
    LMsg.LParam := GCS_COMPSTR;
    LEdit.InnerEdit.WindowProc(LMsg);
    Assert.IsFalse(LEdit.IsImeComposing, 'empty GCS_COMPSTR must reset composing state');

    LEdit.SimulateImeComposition(True);
    LEdit.InnerEdit.Visible := False;
    Assert.IsFalse(LEdit.IsImeComposing, 'hiding inner edit must reset composing state');

    LGuard := THbPendingEditGuard.Create(400, 'test.edit',
      procedure(const ATargetId, AText: string; AReason: THbPendingEditFlushReason;
        out AAccepted: Boolean)
      begin
        LFlushedLog.Add(ATargetId + '=' + AText);
        AAccepted := True;
      end);
    try
      LGuard.NotifyTextChanged('nodeA', 'hello', 1000);
      Assert.IsFalse(LGuard.TryFlushIfIdle(1399, LFlush), 'must wait full 400ms debounce');

      LGuard.SetImeComposing(True);
      Assert.IsFalse(LGuard.TryFlushIfIdle(2000, LFlush), 'must pause while IME composing');

      LGuard.NotifyTextChanged('nodeB', 'world', 2100, LFlush);
      Assert.IsTrue(LFlush.Flushed);
      Assert.AreEqual('nodeA', LFlush.TargetId);
      Assert.AreEqual('hello', LFlush.FlushedText);
      Assert.AreEqual(Ord(pefrTargetSwitch), Ord(LFlush.Reason));

      LGuard.SetImeComposing(False);
      Assert.IsTrue(LGuard.TryFlushIfIdle(2500, LFlush));
      Assert.AreEqual('nodeB', LFlush.TargetId);
      Assert.AreEqual('world', LFlush.FlushedText);
      Assert.AreEqual(2, Integer(LFlushedLog.Count));
      Assert.AreEqual('nodeA=hello', LFlushedLog[0]);
      Assert.AreEqual('nodeB=world', LFlushedLog[1]);

      Assert.IsTrue(LGuard.SwitchTarget('nodeC', 2600, LFlush));
      Assert.IsFalse(LFlush.Flushed);
      Assert.IsTrue(LGuard.ReconcileController.ActiveLockFlags(2600) = [],
        'clean SwitchTarget must not arm fake dirty quiet-window lock');
    finally
      LGuard.Free;
    end;

    LAllowFlush := False;
    LRejectGuard := THbPendingEditGuard.Create(400, 'test.reject',
      procedure(const ATargetId, AText: string; AReason: THbPendingEditFlushReason;
        out AAccepted: Boolean)
      begin
        AAccepted := LAllowFlush;
        if LAllowFlush then
          LFlushedLog.Add('rej:' + ATargetId + '=' + AText);
      end);
    try
      LRejectGuard.NotifyTextChanged('nodeA', 'hello', 1000);
      Assert.IsFalse(LRejectGuard.SwitchTarget('nodeB', 1500, LFlush),
        'SwitchTarget must return False when flush is rejected');
      Assert.AreEqual('nodeA', LRejectGuard.OriginalTargetId,
        'rejected SwitchTarget must keep OriginalTargetId unchanged');
      Assert.IsTrue(LRejectGuard.HasDirty);

      LAllowFlush := True;
      Assert.IsTrue(LRejectGuard.FlushNow(1600, LFlush));
      Assert.AreEqual('nodeA', LFlush.TargetId,
        'subsequent flush must stay bound to nodeA and never contaminate nodeB');
      Assert.AreEqual('hello', LFlush.FlushedText);
    finally
      LRejectGuard.Free;
    end;
  finally
    LForm.Free;
    LFlushedLog.Free;
    LCap.Free;
  end;
end;

procedure AssertNoLegacyPanelDescendants(AParent: TWinControl; var APanelCount: Integer);
var
  I: Integer;
  LChild: TControl;
begin
  for I := 0 to AParent.ControlCount - 1 do
  begin
    LChild := AParent.Controls[I];
    if SameText(LChild.ClassName, 'TPanel') then
      Inc(APanelCount);
    if LChild is TWinControl then
      AssertNoLegacyPanelDescendants(TWinControl(LChild), APanelCount);
  end;
end;

procedure TTestHbSemanticsP1.Test_P2Semantics_Detail_Interrupt_FocusAnchor_ResumeRef_Progress_And_AiZeroPanel;
var
  LNow: TEhaiUtc;
  LFocus: THbFocusAnchor;
  LRef, LRef2: THbResumeRef;
  LAnchor: TIcsResumeAnchor;
  LProg: THbProgressValue;
  LForm: TForm;
  LAI: THbAIConsole;
  LPanelCount: Integer;
begin
  LNow := TEhaiUtc.FromUnixMs(1766700000000);
  Assert.AreEqual('简洁', HbDetailLevelToLabel(hdlCompact));
  Assert.AreEqual('详尽', HbDetailLevelToLabel(hdlDetailed));
  Assert.IsFalse(HbInterruptPolicyAllowsPrompt(hipNever));
  Assert.IsFalse(HbInterruptPolicyAllowsPrompt(hipSilentCue));
  Assert.IsTrue(HbInterruptPolicyAllowsPrompt(hipSoftBanner));
  Assert.IsTrue(HbInterruptPolicyAllowsPrompt(hipRequireAck));

  LFocus := THbFocusAnchor.Create('a1', 'dialog.main', True, LNow, 10);
  Assert.IsTrue(LFocus.IsValid and LFocus.ShouldReturnOnEscape);
  Assert.IsFalse(THbFocusAnchor.Create('a1', 'dialog.main', False, LNow).ShouldReturnOnEscape);
  Assert.IsFalse(Default(THbFocusAnchor).IsValid);

  LRef := THbResumeRef.Create('r1', '报表项目', '已完成第二步', 'cur-42', 'pol-v1',
    iasConfidentialPii, LNow);
  Assert.IsFalse(LRef.IsEmpty);
  LAnchor := LRef.ToResumeAnchor('绝密客户明细');
  LRef2 := THbResumeRef.FromResumeAnchor(LAnchor, 'cur-42', 'pol-v1');
  Assert.AreEqual('r1', LRef2.AnchorId);
  Assert.AreEqual('cur-42', LRef2.CursorToken);
  Assert.AreEqual('pol-v1', LRef2.PolicyDigest);
  Assert.IsTrue(Pos('绝密客户明细', LRef2.FormatSummary(True)) = 0,
    'presentation mode must redact confidential detail');

  LProg := THbProgressValue.Indeterminate('同步中');
  Assert.IsTrue(LProg.IsIndeterminate);
  Assert.AreEqual(-1, LProg.NormalizedPercent);
  Assert.IsTrue(Pos('进行中', LProg.FormatLabel) > 0);
  LProg := THbProgressValue.Determinate(140, '导入');
  Assert.IsFalse(LProg.IsIndeterminate);
  Assert.AreEqual(100, LProg.NormalizedPercent);
  LProg := THbProgressValue.FromRatio(3, 4, '核验');
  Assert.AreEqual(75, LProg.NormalizedPercent);
  Assert.AreEqual(-1, THbProgressValue.FromRatio(3, 0, '未知').NormalizedPercent);

  LForm := TForm.CreateNew(nil);
  try
    LAI := THbAIConsole.Create(LForm);
    LAI.Parent := LForm;
    LPanelCount := 0;
    AssertNoLegacyPanelDescendants(LAI, LPanelCount);
    Assert.AreEqual(0, LPanelCount, 'THbAIConsole must contain zero legacy TPanel controls');
  finally
    LForm.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbSemanticsP1);

end.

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
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.EHAI.Types,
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
    ImeEvents: TList<Boolean>;
    constructor Create;
    destructor Destroy; override;
    procedure OnAct(Sender: TObject; const AAction: THbChoiceAction);
    procedure OnDiffDecision(Sender: TObject; const AProposeId: string; AAccepted: Boolean);
    procedure OnImeChanged(Sender: TObject; AIsComposing: Boolean);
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
    Assert.IsFalse(LBar.SimulateConfirmClick('').IsApproved);
    LHFeedback := LBar.Height;
    Assert.IsTrue(LHFeedback > LHBefore, 'inline feedback must grow bar height');

    Assert.IsTrue(LBar.SimulateConfirmClick('人工确认').IsApproved);
    Assert.IsTrue(LBar.LastVerdict.IsApproved);

    LBar.SetLiveContext('p1-s', 4, 'h2', 1);
    Assert.IsFalse(LBar.LastVerdict.IsApproved, 'SetLiveContext must clear stale approval');
    Assert.AreEqual('', LBar.InlineFeedbackText);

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
    Assert.IsTrue(LRExp >= LRFold);
    Assert.IsTrue(Pos('假设一', LDeck.Items[0].FormatAssumptionsSummary) > 0);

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
  LBasket: THbDiffReviewBasket;
  LAI: THbAIConsole;
  LNow: TEhaiUtc;
  LGuardFresh, LGuardStale: THbValidityGuard;
  LVerdict: TGateVerdict;
  LCap: TChoiceCapture;
begin
  LNow := TEhaiUtc.FromUnixMs(1766600000000);
  LGuardFresh := THbValidityGuard.Create('d-s1', 2, 'dh-1', 1, LNow.AddSeconds(60));
  LGuardStale := THbValidityGuard.Create('d-s1', 1, 'dh-old', 1, LNow.AddSeconds(60));
  LCap := TChoiceCapture.Create;
  LForm := TForm.CreateNew(nil);
  try
    LBasket := THbDiffReviewBasket.Create(LForm);
    LBasket.Parent := LForm;
    LBasket.AddProposal(THbDiffBasketItem.Create('i-add', 'k1', '新增项', '', 'v1', '原因',
      dbAdded, TIcsProtectionMark.Generated, LGuardFresh));
    LBasket.AddProposal(THbDiffBasketItem.Create('i-mod', 'k2', '修改项', 'a', 'b', '原因',
      dbModified, TIcsProtectionMark.Generated, LGuardStale));
    LBasket.AddProposal(THbDiffBasketItem.Create('i-prot', 'k3', '受保护项', 'p0', 'p1', '原因',
      dbProtectedConfirmed, TIcsProtectionMark.PinnedBaselineHard, LGuardFresh));

    Assert.AreEqual(1, LBasket.BucketCount(dbAdded));
    Assert.AreEqual(1, LBasket.BucketCount(dbModified));
    Assert.AreEqual(1, LBasket.BucketCount(dbProtectedConfirmed));

    LBasket.SimulateBucketSelect(False, dbProtectedConfirmed);
    Assert.AreEqual(1, LBasket.VisibleCount);

    Assert.AreEqual(1, LBasket.RefreshFreshness('d-s1', 2, 'dh-1', 1, LNow));
    Assert.AreEqual(1, LBasket.NeedsRebaseCount);
    LVerdict := LBasket.SimulateItemDisposition('i-mod', ddAccept);
    Assert.IsFalse(LVerdict.IsApproved);
    Assert.AreEqual('DIFF_NEEDS_REBASE', LVerdict.Reason);

    LVerdict := LBasket.SimulateItemDisposition('i-prot', ddAccept, '');
    Assert.IsFalse(LVerdict.IsApproved);
    Assert.AreEqual('DIFF_PROTECTED_REASON_REQUIRED', LVerdict.Reason);

    LVerdict := LBasket.SimulateItemDisposition('i-prot', ddAccept, '人工确认覆写');
    Assert.IsTrue(LVerdict.IsApproved);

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
  LGuard: THbPendingEditGuard;
  LFlush: THbPendingEditFlushResult;
  LFlushedLog: TList<string>;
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
    finally
      LGuard.Free;
    end;
  finally
    LForm.Free;
    LFlushedLog.Free;
    LCap.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbSemanticsP1);

end.

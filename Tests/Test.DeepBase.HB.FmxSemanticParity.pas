{ 1. 复用检查：现有最近邻是 DeepBase/Tests/Test.DeepBase.HB.SemanticsP0.pas:TTestHbSemanticsP0 与 Test.DeepBase.HB.DualParity.pas（实际读取）。
  2. 不复用理由：现有测试覆盖 VCL 与纯 RTL 契约，未对新增/升级的 10 个 FMX.HB 语义与交互组件进行 DUnitX 对齐验收；新增独立测试夹具避免耦合 VCL 单元或修改既有测试文件。
  3. 落位：DeepBase/Tests/ 既有 Layout 条目（同级 Test.DeepBase.FMX.HB.Lifecycle.pas / Dialogs.pas）。 }

unit Test.DeepBase.HB.FmxSemanticParity;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.UITypes,
  FMX.Controls,
  FMX.StdCtrls,
  FMX.Edit,
  FMX.Forms,
  DeepBase.EHAI.Types,
  DeepBase.Gate.Verdict,
  DeepBase.ICS.Protection,
  DeepBase.FeatureMastery.Types,
  DeepBase.FeatureMastery,
  DeepBase.HB.Core,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.DiffBasket.Types,
  DeepBase.HB.Reconcile,
  DeepBase.HB.SectionHost.Types,
  DeepBase.HB.GuidedFlow.Types,
  DeepBase.HB.StatusStrip.Types,
  DeepBase.HB.Breadcrumb.Types,
  DeepBase.HB.Choice.Types,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.Selection.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Waterfall.Types,
  DeepBase.HB.Command.Router,
  DeepBase.FMX.HB.DiffBasket,
  DeepBase.FMX.HB.CommitmentGate,
  DeepBase.FMX.HB.ReconcileBinder,
  DeepBase.FMX.HB.SectionHost,
  DeepBase.FMX.HB.GuidedFlow,
  DeepBase.FMX.HB.StatusStrip,
  DeepBase.FMX.HB.Breadcrumb,
  DeepBase.FMX.HB.Choice,
  DeepBase.FMX.HB.VirtualList,
  DeepBase.FMX.HB.Waterfall;

type
  [TestFixture]
  TTestHbFmxSemanticParity = class
  private
    FLastPreviewIndex: Integer;
    FLastPreviewFlag: Boolean;
    FLastOverrideKind: TEhaiOverrideKind;
    FLastActionKind: THbChoiceActionKind;
    FLastActionKey: Integer;
    FLastOverflowIds: TArray<string>;
    FLastCollapsedIndices: TArray<Integer>;
    FLastBreadcrumbSegId: string;
    FLastSurfaceOpened: Boolean;
    FLastSurfaceCompleted: Boolean;
    FLastRouterCalls: Integer;
    FLastDiffVerdict: TGateVerdict;
    FLastH5SessionId: string;
    FLastH5ActionCount: Integer;

    procedure HandleVariantPreview(Sender: TObject; AIndex: Integer;
      const AItem: THbChoiceItem; APreview: Boolean);
    procedure HandleChoiceAction(Sender: TObject; const AAction: THbChoiceAction);
    procedure HandleStatusOverflow(Sender: TObject; const AOverflowIds: TArray<string>);
    procedure HandleBreadcrumbOverflow(Sender: TObject;
      const ACollapsedIndices: TArray<Integer>;
      const ACollapsedSegments: TArray<THbBreadcrumbSegment>);
    procedure HandleBreadcrumbClick(Sender: TObject; AIndex: Integer;
      const ASegment: THbBreadcrumbSegment);
    procedure HandleOpenTargetSurface(Sender: TObject; const AFeatureID: string;
      AGuideCompleted: Boolean);
    procedure HandleDiffDisposition(Sender: TObject; const AItemId: string;
      ADisposition: THbDiffDisposition; const AVerdict: TGateVerdict);
    procedure HandleOverrideReason(Sender: TObject; const AItemId: string;
      var AOverrideReason: string);
    procedure HandleH5ChoiceAction(Sender: TObject; const AAction: THbChoiceAction);
  public
    [Test]
    procedure Test_DiffBasket_Buckets_NeedsRebase_And_ProtectedVerdict;
    [Test]
    procedure Test_CommitmentGate_HighRisk_Reason_BareHotkey_And_StaleHash;
    [Test]
    procedure Test_CommitmentGate_Dialog_FocusSafety_And_Runner;
    [Test]
    procedure Test_ReconcileBinder_Leases_WebView_And_FocusLoss;
    [Test]
    procedure Test_SectionHost_NonOwnership_Collapse_And_SingleFocusMode;
    [Test]
    procedure Test_GuidedFlow_L0_To_L1_Replay_And_ResetSession;
    [Test]
    procedure Test_StatusStrip_Slots_OverflowFolding_And_CommandRouter;
    [Test]
    procedure Test_Breadcrumb_MiddleEllipsis_KeyboardNav_And_Overflow;
    [Test]
    procedure Test_Choice_TriState_VariantPreview_And_TextEntryRule;
    [Test]
    procedure Test_VirtualList_SelectionManager_AtomicReplace_DataState_And_Density;
    [Test]
    procedure Test_Waterfall_Facets_Modes_And_DataState;
    [Test]
    procedure Test_H5_Fixes_CommitmentModal_ChoiceFreeInput_And_StatusStripDestroy;
  end;

implementation

procedure TTestHbFmxSemanticParity.HandleVariantPreview(Sender: TObject;
  AIndex: Integer; const AItem: THbChoiceItem; APreview: Boolean);
begin
  FLastPreviewIndex := AIndex;
  FLastPreviewFlag := APreview;
end;

procedure TTestHbFmxSemanticParity.HandleChoiceAction(Sender: TObject;
  const AAction: THbChoiceAction);
begin
  FLastActionKind := AAction.Kind;
  FLastActionKey := AAction.Key;
  FLastOverrideKind := AAction.OverrideKind;
end;

procedure TTestHbFmxSemanticParity.HandleStatusOverflow(Sender: TObject;
  const AOverflowIds: TArray<string>);
begin
  FLastOverflowIds := Copy(AOverflowIds);
end;

procedure TTestHbFmxSemanticParity.HandleBreadcrumbOverflow(Sender: TObject;
  const ACollapsedIndices: TArray<Integer>;
  const ACollapsedSegments: TArray<THbBreadcrumbSegment>);
begin
  FLastCollapsedIndices := Copy(ACollapsedIndices);
end;

procedure TTestHbFmxSemanticParity.HandleBreadcrumbClick(Sender: TObject;
  AIndex: Integer; const ASegment: THbBreadcrumbSegment);
begin
  FLastBreadcrumbSegId := ASegment.Id;
end;

procedure TTestHbFmxSemanticParity.HandleOpenTargetSurface(Sender: TObject;
  const AFeatureID: string; AGuideCompleted: Boolean);
begin
  FLastSurfaceOpened := True;
  FLastSurfaceCompleted := AGuideCompleted;
end;

procedure TTestHbFmxSemanticParity.HandleDiffDisposition(Sender: TObject;
  const AItemId: string; ADisposition: THbDiffDisposition;
  const AVerdict: TGateVerdict);
begin
  FLastDiffVerdict := AVerdict;
end;

procedure TTestHbFmxSemanticParity.HandleOverrideReason(Sender: TObject;
  const AItemId: string; var AOverrideReason: string);
begin
  AOverrideReason := 'human-approved-override';
end;

procedure TTestHbFmxSemanticParity.Test_DiffBasket_Buckets_NeedsRebase_And_ProtectedVerdict;
var
  LBasket: THbFmxDiffReviewBasket;
  LNow, LExp: TEhaiUtc;
  LGuard: THbValidityGuard;
  LV: TGateVerdict;
  LAlias: THbDiffReviewBasket;
begin
  LNow := TEhaiUtc.CaptureSystemUtcNow;
  LExp := LNow.AddSeconds(300);
  LGuard := THbValidityGuard.Create('sess-1', 10, 'hash-a', 1, LExp);
  LBasket := THbFmxDiffReviewBasket.Create(nil);
  try
    LAlias := LBasket;
    Assert.IsNotNull(LAlias);
    LBasket.OnDispositionChanged := HandleDiffDisposition;
    LBasket.AddProposal(THbDiffBasketItem.Create('a1', 'k1', 'Add 1', '', 'v1', 'r1',
      dbAdded, TIcsProtectionMark.Generated, LGuard));
    LBasket.AddProposal(THbDiffBasketItem.Create('m1', 'k2', 'Mod 1', 'old', 'new', 'r2',
      dbModified, TIcsProtectionMark.Generated, LGuard));
    LBasket.AddProposal(THbDiffBasketItem.Create('p1', 'k3', 'Pro 1', 'pin', 'chg', 'r3',
      dbProtectedConfirmed, TIcsProtectionMark.PinnedBaselineHard('base'), LGuard));

    Assert.AreEqual(1, LBasket.BucketCount(dbAdded));
    Assert.AreEqual(1, LBasket.BucketCount(dbModified));
    Assert.AreEqual(1, LBasket.BucketCount(dbProtectedConfirmed));
    Assert.AreEqual(3, LBasket.VisibleCount);

    LBasket.SimulateBucketSelect(False, dbModified);
    Assert.AreEqual(1, LBasket.VisibleCount);
    LBasket.SimulateBucketSelect(True);

    // Protected item without override reason must fail closed
    LV := LBasket.SimulateItemDisposition('p1', ddAccept, '');
    Assert.IsFalse(LV.IsApproved);
    Assert.AreEqual('DIFF_PROTECTED_REASON_REQUIRED', LV.Reason);
    Assert.IsFalse(FLastDiffVerdict.IsApproved);

    // Providing override reason callback allows acceptance
    LBasket.OnOverrideReasonRequired := HandleOverrideReason;
    LV := LBasket.SimulateItemDisposition('p1', ddAccept, '');
    Assert.IsTrue(LV.IsApproved);

    // Stale hash triggers NeedsRebase and blocks accept
    Assert.AreEqual(3, LBasket.RefreshFreshness('sess-1', 10, 'hash-CHANGED', 1, LNow));
    Assert.AreEqual(3, LBasket.NeedsRebaseCount);
    LV := LBasket.SimulateItemDisposition('a1', ddAccept, '');
    Assert.IsFalse(LV.IsApproved);
    Assert.AreEqual('DIFF_NEEDS_REBASE', LV.Reason);
  finally
    LBasket.Free;
  end;
end;

procedure TTestHbFmxSemanticParity.Test_CommitmentGate_HighRisk_Reason_BareHotkey_And_StaleHash;
var
  LBar: THbFmxRiskConfirmBar;
  LNow, LExp: TEhaiUtc;
  LGuard: THbValidityGuard;
  LReq: THbCommitmentRequest;
  LV: TGateVerdict;
begin
  LNow := TEhaiUtc.CaptureSystemUtcNow;
  LExp := LNow.AddSeconds(120);
  LGuard := THbValidityGuard.Create('s1', 5, 'obs-v1', 2, LExp);
  LReq := THbCommitmentRequest.Create('act.del', 'High Risk', 'Summary',
    hrlHigh, hcrReasonRequired, LGuard, 'Boundary notice');
  LBar := THbFmxRiskConfirmBar.Create(nil);
  try
    LBar.UtcNowProvider := function: TEhaiUtc begin Result := LNow; end;
    LBar.SetLiveContext('s1', 5, 'obs-v1', 2);
    LBar.Configure(LReq);

    Assert.IsTrue(LBar.IsReasonInputVisible);
    Assert.IsTrue(LBar.IsBareHotkeyBlocked);

    // Bare Enter/Space blocked
    LV := LBar.SimulateBareHotkeyConfirm(vkReturn);
    Assert.IsFalse(LV.IsApproved);
    Assert.AreEqual('COMMITMENT_BARE_HOTKEY_FORBIDDEN', LV.Reason);

    // Empty reason rejected
    LV := LBar.SimulateConfirmClick('');
    Assert.IsFalse(LV.IsApproved);
    Assert.AreEqual('COMMITMENT_REASON_REQUIRED', LV.Reason);

    // Valid reason + matching hash approved
    LV := LBar.SimulateConfirmClick('Reviewed and approved');
    Assert.IsTrue(LV.IsApproved);

    // Stale ObservableHash rejected fail-closed
    LBar.SetLiveContext('s1', 5, 'obs-v2-stale', 2);
    LV := LBar.SimulateConfirmClick('Still trying');
    Assert.IsFalse(LV.IsApproved);
    Assert.AreEqual('VALIDITY_OBSERVABLE_HASH_MISMATCH', LV.Reason);

    // Expired guard rejected fail-closed
    LBar.SetLiveContext('s1', 5, 'obs-v1', 2);
    LBar.UtcNowProvider := function: TEhaiUtc begin Result := LNow.AddSeconds(600); end;
    LV := LBar.SimulateConfirmClick('Late submit');
    Assert.IsFalse(LV.IsApproved);
    Assert.AreEqual('VALIDITY_EXPIRED', LV.Reason);
  finally
    LBar.Free;
  end;
end;

procedure TTestHbFmxSemanticParity.Test_CommitmentGate_Dialog_FocusSafety_And_Runner;
var
  LNow: TEhaiUtc;
  LGuard: THbValidityGuard;
  LReq: THbCommitmentRequest;
  LReason: string;
  LV: TGateVerdict;
  LFocusedOnConfirm: Boolean;
begin
  LNow := TEhaiUtc.CaptureSystemUtcNow;
  LGuard := THbValidityGuard.Create('sd', 1, 'h1', 1, LNow.AddSeconds(120));
  LReq := THbCommitmentRequest.Create('act.crit', 'Critical', 'Danger',
    hrlCritical, hcrStrongReasonRequired, LGuard);
  LFocusedOnConfirm := True;
  LV := ExecuteHbFmxCommitmentDialog(LReq,
    procedure(out ASid: string; out ARev: Int64; out AHash: string; out AGen: Int64)
    begin
      ASid := 'sd'; ARev := 1; AHash := 'h1'; AGen := 1;
    end,
    LReason,
    function: TEhaiUtc begin Result := LNow; end,
    function(AForm: TForm; ABar: THbFmxRiskConfirmBar): TModalResult
    begin
      LFocusedOnConfirm := (AForm.ActiveControl = ABar.ConfirmButton);
      ABar.SimulateConfirmClick('strong justification');
      Result := mrOk;
    end);
  Assert.IsFalse(LFocusedOnConfirm, 'High/Critical dialog must never focus Confirm by default');
  Assert.IsTrue(LV.IsApproved);
  Assert.AreEqual('strong justification', LReason);
end;

procedure TTestHbFmxSemanticParity.Test_ReconcileBinder_Leases_WebView_And_FocusLoss;
var
  LGuard: IHbReconcileGuard<string>;
  LBinder: THbFmxReconcileBinder;
  LNow: UInt64;
begin
  LNow := TThread.GetTickCount64;
  LGuard := THbReconcileGuard<string>.Create(0);
  LBinder := THbFmxReconcileBinder.Create(LGuard, 'test.fmx');
  try
    Assert.IsFalse(LBinder.IsImeComposing);
    LBinder.NotifyImeComposition(True);
    Assert.IsTrue(LBinder.IsImeComposing);
    Assert.IsTrue(hlfImeComposing in LGuard.ActiveLockFlags(LNow));

    LBinder.NotifyPointerSelecting(True);
    Assert.IsTrue(LBinder.IsPointerSelecting);
    Assert.IsTrue(hlfPointerSelecting in LGuard.ActiveLockFlags(LNow));

    LBinder.NotifyScrollDragging(True);
    Assert.IsTrue(LBinder.IsScrollDragging);
    Assert.IsTrue(hlfScrollDragging in LGuard.ActiveLockFlags(LNow));

    LBinder.ReleaseAllForFocusLoss;
    Assert.IsFalse(LBinder.IsImeComposing);
    Assert.IsFalse(LBinder.IsPointerSelecting);
    Assert.IsFalse(LBinder.IsScrollDragging);
    Assert.AreEqual<THbLockFlags>([], LGuard.ActiveLockFlags(LNow));

    LBinder.NotifyWebViewComposition(True);
    Assert.IsTrue(LBinder.IsWebViewComposing);
    LBinder.NotifyWebViewComposition(False);
    Assert.IsFalse(LBinder.IsWebViewComposing);
  finally
    LBinder.Free;
    LGuard.Dispose;
  end;
end;

procedure TTestHbFmxSemanticParity.Test_SectionHost_NonOwnership_Collapse_And_SingleFocusMode;
var
  LHost: THbFmxSectionHost;
  LCallerLbl: TLabel;
  LHostLbl: TLabel;
  LDestroyed: Boolean;
begin
  LCallerLbl := TLabel.Create(nil);
  LCallerLbl.Text := 'preserved-text';
  LHostLbl := TLabel.Create(nil);
  LHost := THbFmxSectionHost.Create(nil);
  try
    LHost.BeginUpdate;
    LHost.AddSection('s1', 'Section 1', 28, 100);
    LHost.AddSection('s2', 'Section 2', 28, 100);
    LHost.AttachContent('s1', LCallerLbl, soCallerOwned);
    LHost.AttachContent('s2', LHostLbl, soHostOwned);
    LHost.EndUpdate;

    Assert.IsFalse(LHost.IsSectionCollapsed('s1'));
    LHost.SetSectionCollapsed('s1', True);
    Assert.IsTrue(LHost.IsSectionCollapsed('s1'));
    Assert.IsFalse(LCallerLbl.Visible);
    Assert.AreEqual('preserved-text', LCallerLbl.Text);

    LHost.SingleFocusMode := True;
    LHost.SetSectionCollapsed('s1', False);
    Assert.IsFalse(LHost.IsSectionCollapsed('s1'));
    Assert.IsTrue(LHost.IsSectionCollapsed('s2'));

    LHost.FocusedIndex := 0;
    Assert.IsTrue(LHost.HandleNavigationKey(vkDown));
    Assert.AreEqual(1, LHost.FocusedIndex);
    Assert.IsTrue(LHost.HandleNavigationKey(vkSpace));
    Assert.IsFalse(LHost.IsSectionCollapsed('s2'));
    Assert.IsTrue(LHost.IsSectionCollapsed('s1'));
  finally
    LHost.Free;
    LDestroyed := True;
  end;
  // Caller-owned control MUST survive host destruction
  Assert.IsTrue(LDestroyed);
  Assert.AreEqual('preserved-text', LCallerLbl.Text);
  LCallerLbl.Free;
end;

procedure TTestHbFmxSemanticParity.Test_GuidedFlow_L0_To_L1_Replay_And_ResetSession;
var
  LFlow: THbFmxGuidedFeatureFlow;
  LStore: TFeatureMasteryStore;
  LJson: string;
begin
  LStore := TFeatureMasteryStore.Create(nil);
  LFlow := THbFmxGuidedFeatureFlow.Create(nil);
  try
    FLastSurfaceOpened := False;
    FLastSurfaceCompleted := False;
    LFlow.BindStores(LStore, nil, False);
    LFlow.OnOpenTargetSurface := HandleOpenTargetSurface;
    LJson := '{"flow_id":"f1","feature_id":"feat.alpha","mode":"persistent_dialog","entry_node_id":"n1","nodes":[' +
      '{"node_id":"n1","card_title":"Step 1","choices":[' +
      '{"key":1,"label":"Go Next","next_node_id":"n2"}]},' +
      '{"node_id":"n2","card_title":"Step 2","is_terminal":true,"choices":[' +
      '{"key":1,"label":"Finish","emit_action_id":"done"}]}]}';
    LFlow.RegisterFlowJson('feat.alpha', LJson);

    // L0 opens interactive flow
    LFlow.ActiveSessionKey := 'sess.alpha';
    LFlow.OpenFeature('feat.alpha');
    Assert.IsTrue(LFlow.HasActiveFlow);
    Assert.AreEqual(fmlNew, LStore.GetLevel('feat.alpha'));

    LFlow.ChoiceDeck.SelectKey(1, cisKeyboard);
    Assert.AreEqual('n2', LFlow.CurrentNodeId);
    Assert.AreEqual(1, LFlow.GetStepCount);

    LFlow.ChoiceDeck.SelectKey(1, cisKeyboard);
    Assert.IsFalse(LFlow.HasActiveFlow);
    Assert.AreEqual(fmlBeginner, LStore.GetLevel('feat.alpha'));
    Assert.IsTrue(FLastSurfaceOpened);
    Assert.IsTrue(FLastSurfaceCompleted);

    // L1 opens target surface directly
    FLastSurfaceOpened := False;
    LFlow.OpenFeature('feat.alpha');
    Assert.IsFalse(LFlow.HasActiveFlow);
    Assert.IsTrue(FLastSurfaceOpened);

    // ReplayGuide forces interactive flow again
    LFlow.ReplayGuide('feat.alpha');
    Assert.IsTrue(LFlow.HasActiveFlow);
    Assert.AreEqual('n1', LFlow.CurrentNodeId);

    // ResetSession clears state
    LFlow.ResetSession('sess.alpha');
    Assert.IsFalse(LFlow.HasActiveFlow);
    Assert.AreEqual(0, LFlow.GetStepCount);
  finally
    LFlow.Free;
    LStore.Free;
  end;
end;

procedure TTestHbFmxSemanticParity.Test_StatusStrip_Slots_OverflowFolding_And_CommandRouter;
var
  LStrip: THbFmxStatusStrip;
  LRouter: THbCommandRouter;
  LRes: THbStatusStripLayoutResult;
begin
  FLastRouterCalls := 0;
  LRouter := THbCommandRouter.Create(False);
  LRouter.RegisterCommand('cmd.save', 'Save', 'File', 'Ctrl+S', cpApplication, '',
    function: Boolean begin Result := True; end,
    procedure begin Inc(FLastRouterCalls); end);
  LStrip := THbFmxStatusStrip.Create(nil);
  try
    Assert.AreEqual(38.0, LStrip.HeightDip, 0.1);
    LStrip.StripRole := srBottomStatusBar;
    Assert.AreEqual(26.0, LStrip.HeightDip, 0.1);
    LStrip.StripRole := srTopControlBar;
    LStrip.CommandRouter := LRouter;
    LStrip.OnOverflowClick := HandleStatusOverflow;

    LStrip.AddItem(THbStatusStripItem.Create('low', 'Low Priority Item', ssLeft, sikText, 10, btNeutral, 160));
    LStrip.AddItem(THbStatusStripItem.Create('mid', 'Center Info Pill', ssCenter, sikPillBadge, 40, btBrand, 160));
    LStrip.AddItem(THbStatusStripItem.Create('cmd.save', 'Save', ssRight, sikActionButton, 95, btSuccess, 100));

    LStrip.Width := 220;
    LRes := LStrip.GetLayoutResult;
    Assert.IsTrue(LRes.HasOverflowButton);
    Assert.IsTrue(Length(LRes.OverflowIds) >= 1);
    Assert.AreEqual('low', LRes.OverflowIds[0]);

    Assert.IsTrue(LStrip.SimulateItemClick('cmd.save'));
    Assert.AreEqual(1, FLastRouterCalls);
  finally
    LStrip.Free;
    LRouter.Free;
  end;
end;

procedure TTestHbFmxSemanticParity.Test_Breadcrumb_MiddleEllipsis_KeyboardNav_And_Overflow;
var
  LBar: THbFmxBreadcrumbBar;
  LRes: THbBreadcrumbLayoutResult;
begin
  FLastBreadcrumbSegId := '';
  SetLength(FLastCollapsedIndices, 0);
  LBar := THbFmxBreadcrumbBar.Create(nil);
  try
    LBar.OnSegmentClick := HandleBreadcrumbClick;
    LBar.OnOverflowSelect := HandleBreadcrumbOverflow;
    LBar.SetSegments([
      THbBreadcrumbSegment.Create('s0', 'Workspace'),
      THbBreadcrumbSegment.Create('s1', 'Repositories'),
      THbBreadcrumbSegment.Create('s2', 'DeepBase'),
      THbBreadcrumbSegment.Create('s3', 'FireMonkey'),
      THbBreadcrumbSegment.Create('s4', 'Breadcrumb')
    ]);
    LBar.Width := 220;
    LRes := LBar.GetLayoutResult;
    Assert.IsTrue(LRes.HasOverflow);
    Assert.AreEqual(4, Integer(Length(LRes.Entries)));
    Assert.IsTrue(LRes.Entries[1].IsEllipsis);
    Assert.AreEqual(2, Integer(Length(LRes.CollapsedIndices)));

    // Keyboard nav Right -> Ellipsis -> Enter triggers overflow callback
    Assert.IsTrue(LBar.HandleNavigationKey(vkRight));
    Assert.IsTrue(LBar.HandleNavigationKey(vkRight));
    Assert.IsTrue(LBar.HandleNavigationKey(vkReturn));
    Assert.AreEqual(2, Integer(Length(FLastCollapsedIndices)));

    Assert.IsTrue(LBar.SimulateEntryClick(0));
    Assert.AreEqual('s0', FLastBreadcrumbSegId);
  finally
    LBar.Free;
  end;
end;

procedure TTestHbFmxSemanticParity.Test_Choice_TriState_VariantPreview_And_TextEntryRule;
var
  LDeck: THbFmxChoiceDeck;
  LKey: Word;
  LHandled: Boolean;
begin
  FLastPreviewIndex := -1;
  FLastPreviewFlag := False;
  FLastOverrideKind := eokNone;
  FLastActionKey := -1;
  LDeck := THbFmxChoiceDeck.Create(nil);
  try
    LDeck.OnVariantPreview := HandleVariantPreview;
    LDeck.OnAction := HandleChoiceAction;
    LDeck.LayoutMode := clmVariantStrip;
    LDeck.AddOption(1, 'Alpha', 'First');
    LDeck.AddOption(2, 'Beta', 'Second');
    LDeck.AddStandardControls(True, True, True);

    LDeck.BeginChoosing;
    Assert.AreEqual(csChoosing, LDeck.State);
    LDeck.ResetToReady;

    // Alt+2 previews without committing selection
    Assert.IsTrue(LDeck.BindCiaoAltShortcut(2));
    LKey := Ord('2');
    LHandled := LDeck.HandleExternalKey(LKey, [ssAlt]);
    Assert.IsTrue(LHandled);
    Assert.AreEqual(1, FLastPreviewIndex);
    Assert.IsTrue(FLastPreviewFlag);
    Assert.AreEqual(-1, FLastActionKey);

    // Tri-state 9 override kinds
    LDeck.SubmitFreeInputWithKind('reject frame', eokFrameRejection);
    Assert.AreEqual(cakFreeInput, FLastActionKind);
    Assert.AreEqual(eokFrameRejection, FLastOverrideKind);

    LDeck.SubmitFreeInputWithKind('alt expr', eokAlternativeExpression);
    Assert.AreEqual(eokAlternativeExpression, FLastOverrideKind);

    LDeck.SubmitFreeInputWithKind('bad candidate', eokCandidateReject);
    Assert.AreEqual(eokCandidateReject, FLastOverrideKind);

    // Text-entry-owns-keyboard rule: csFreeInput swallows external keys
    LDeck.EnterFreeInput;
    LKey := Ord('1');
    LHandled := LDeck.HandleExternalKey(LKey, []);
    Assert.IsFalse(LHandled);
  finally
    LDeck.Free;
  end;
end;

procedure TTestHbFmxSemanticParity.Test_VirtualList_SelectionManager_AtomicReplace_DataState_And_Density;
var
  LList: THbVirtualList;
  LBatch: TArray<THbVirtualListItem>;
  LRaised: Boolean;
begin
  LList := THbVirtualList.Create(nil);
  try
    Assert.AreEqual(dskUnloaded, LList.DataState.Kind);
    Assert.AreEqual(72.0, LList.RowHeightDip, 0.1);
    LList.Density := ldCompact;
    Assert.AreEqual(28.0, LList.RowHeightDip, 0.1);
    LList.Density := ldStandard;
    Assert.AreEqual(36.0, LList.RowHeightDip, 0.1);

    LList.AddItem('id-1', 'g1', 'Group', 'Alpha', 'sum1', '');
    LList.AddItem('id-2', 'g1', 'Group', 'Beta', 'sum2', '');
    LList.AddItem('id-3', 'g1', 'Group', 'Gamma', 'sum3', '');
    Assert.AreEqual(dskHasData, LList.DataState.Kind);

    // Focus/checked separation
    LList.FocusedIndex := 0;
    LList.SelectItem(1, False);
    Assert.AreEqual(0, LList.FocusedIndex);
    Assert.AreEqual(1, Integer(Length(LList.SelectedIds)));
    Assert.AreEqual('id-2', LList.SelectedIds[0]);

    // Keyboard nav
    Assert.IsTrue(LList.HandleNavigationKey(vkDown));
    Assert.AreEqual(1, LList.FocusedIndex);
    Assert.IsTrue(LList.HandleNavigationKey(vkEnd));
    Assert.AreEqual(2, LList.FocusedIndex);
    Assert.IsTrue(LList.HandleNavigationKey(vkHome));
    Assert.AreEqual(0, LList.FocusedIndex);

    // Atomic Replace failure rolls back without corrupting live list
    SetLength(LBatch, 2);
    LBatch[0] := Default(THbVirtualListItem); LBatch[0].Id := 'dup'; LBatch[0].Title := 'A';
    LBatch[1] := Default(THbVirtualListItem); LBatch[1].Id := 'dup'; LBatch[1].Title := 'B';
    LRaised := False;
    try
      LList.ReplaceItems(LBatch);
    except
      on EHbVirtualListReplaceException do
        LRaised := True;
    end;
    Assert.IsTrue(LRaised);
    Assert.AreNotEqual(string(''), LList.LastReplaceFault);
    Assert.AreEqual(3, Integer(LList.Items.Count));
  finally
    LList.Free;
  end;
end;

procedure TTestHbFmxSemanticParity.Test_Waterfall_Facets_Modes_And_DataState;
var
  LWF: THbFmxFacetWaterfall;
begin
  LWF := THbFmxFacetWaterfall.Create(nil);
  try
    Assert.AreEqual(dskUnloaded, LWF.DataState.Kind);
    LWF.AddFacet('f1', 'Code', 2);
    LWF.AddFacet('f2', 'Docs', 1);
    LWF.AddCard('c1', 'f1', 'Code', 'Unit A', 'Summary A');
    LWF.AddCard('c2', 'f1', 'Code', 'Unit B', 'Summary B');
    LWF.AddCard('c3', 'f2', 'Docs', 'Spec C', 'Summary C');
    Assert.AreEqual(dskHasData, LWF.DataState.Kind);
    Assert.AreEqual(3, LWF.GetVisibleCardCount);

    LWF.ExcludeFacet('f2', True);
    Assert.AreEqual(2, LWF.GetVisibleCardCount);
    LWF.FocusFacet('f2');
    Assert.AreEqual(0, LWF.GetVisibleCardCount);
    LWF.ResetFilter;
    Assert.AreEqual(3, LWF.GetVisibleCardCount);

    LWF.Mode := wmTimeline;
    Assert.AreEqual(wvlTimeline, LWF.VisualLayout);
    LWF.VisualLayout := wvlMasonry;
    Assert.AreEqual(wmSectioned, LWF.Mode);

    // Keyboard facet nav
    Assert.IsTrue(LWF.HandleNavigationKey(vkRight));
    Assert.IsTrue(LWF.HandleNavigationKey(vkSpace));
    Assert.AreEqual('f1', LWF.FocusedCategoryId);
    Assert.IsTrue(LWF.HandleNavigationKey(vkEscape));
    Assert.AreEqual('', LWF.FocusedCategoryId);
  finally
    LWF.Free;
  end;
end;

procedure TTestHbFmxSemanticParity.HandleH5ChoiceAction(Sender: TObject;
  const AAction: THbChoiceAction);
begin
  Inc(FLastH5ActionCount);
  FLastH5SessionId := AAction.ValidityGuard.SessionId;
end;

procedure TTestHbFmxSemanticParity.Test_H5_Fixes_CommitmentModal_ChoiceFreeInput_And_StatusStripDestroy;
var
  LNow, LExp: TEhaiUtc;
  LGuard: THbValidityGuard;
  LReq: THbCommitmentRequest;
  LReason: string;
  LVerdict: TGateVerdict;
  LObservedOkMR, LObservedCancelMR: TModalResult;
  LDeck: THbFmxChoiceDeck;
  LStrip: THbFmxStatusStrip;
  LCustom: TControl;
  LStripItem: THbStatusStripItem;
begin
  LNow := TEhaiUtc.CaptureSystemUtcNow;
  LExp := LNow.AddSeconds(120);
  LGuard := THbValidityGuard.Create('h5-sess', 7, 'h5-hash', 1, LExp);
  LReq := THbCommitmentRequest.Create('act.h5', 'H5 Modal', 'Summary',
    hrlHigh, hcrReasonRequired, LGuard, 'Notice');

  LObservedOkMR := mrNone;
  LVerdict := ExecuteHbFmxCommitmentDialog(
    LReq,
    procedure(out ASessionId: string; out ARevision: Int64;
      out AObservableHash: string; out AMinRequestGen: Int64)
    begin
      ASessionId := 'h5-sess';
      ARevision := 7;
      AObservableHash := 'h5-hash';
      AMinRequestGen := 1;
    end,
    LReason,
    function: TEhaiUtc begin Result := LNow; end,
    function(AForm: TForm; ABar: THbFmxRiskConfirmBar): TModalResult
    begin
      ABar.SimulateConfirmClick('verified reason');
      LObservedOkMR := AForm.ModalResult;
      Result := AForm.ModalResult;
    end);
  Assert.AreEqual(mrOk, LObservedOkMR);
  Assert.IsTrue(LVerdict.IsApproved);
  Assert.AreEqual('verified reason', LReason);

  LObservedCancelMR := mrNone;
  LVerdict := ExecuteHbFmxCommitmentDialog(
    LReq, nil, LReason,
    function: TEhaiUtc begin Result := LNow; end,
    function(AForm: TForm; ABar: THbFmxRiskConfirmBar): TModalResult
    begin
      ABar.SimulateCancelClick;
      LObservedCancelMR := AForm.ModalResult;
      Result := AForm.ModalResult;
    end);
  Assert.AreEqual(mrCancel, LObservedCancelMR);
  Assert.IsFalse(LVerdict.IsApproved);

  LDeck := THbFmxChoiceDeck.Create(nil);
  try
    FLastH5ActionCount := 0;
    FLastH5SessionId := '';
    LDeck.FreeInputMode := fimBuiltIn;
    LDeck.SetValidityGuard(LGuard);
    LDeck.OnAction := HandleH5ChoiceAction;
    LDeck.EnterFreeInput;
    Assert.AreEqual(csFreeInput, LDeck.State);
    LDeck.SubmitFreeInput('custom');
    Assert.AreEqual(csReady, LDeck.State);
    Assert.AreEqual('h5-sess', FLastH5SessionId);
    FLastH5SessionId := '';
    LDeck.TriggerMultiAction([1, 2], 0, cisMouse);
    Assert.AreEqual('h5-sess', FLastH5SessionId);
    Assert.IsTrue(FLastH5ActionCount >= 2);
  finally
    LDeck.Free;
  end;

  LCustom := TControl.Create(nil);
  try
    LStrip := THbFmxStatusStrip.Create(nil);
    try
      LStripItem := Default(THbStatusStripItem);
      LStripItem.Id := 'cust1';
      LStripItem.Kind := sikCustomControl;
      LStripItem.Visible := True;
      LStrip.AddItem(LStripItem, LCustom);
      Assert.IsTrue(LCustom.Parent = LStrip);
    finally
      LStrip.Free;
    end;
    Assert.IsTrue(LCustom.Parent = nil);
  finally
    LCustom.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbFmxSemanticParity);

end.

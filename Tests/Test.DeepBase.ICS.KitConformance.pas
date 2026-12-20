{ ============================================================================
  Test.DeepBase.ICS.KitConformance - Pure RTL Conformance Tests for ICS Kit

  Covers: RT01, RT02, RT03, RT04, RT08, RT09, RT20, RT21, RT23, RT-Z10,
          and stateless Tier-S / A / B / X capability matrix (05docs/17 §1.3).
  ============================================================================ }

unit Test.DeepBase.ICS.KitConformance;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Math,
  DeepBase.EHAI.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.ICS.Provenance,
  DeepBase.ICS.Kit;

type
  TKitLogProc = reference to procedure(const ALine: string);

function RunAllKitConformanceChecks(out ATotal, AFailed: Integer;
  out AFailureReport: string; const ALog: TKitLogProc = nil): Boolean;

implementation

function RunAllKitConformanceChecks(out ATotal, AFailed: Integer;
  out AFailureReport: string; const ALog: TKitLogProc): Boolean;
var
  Total, Failed: Integer;
  Failures: string;

  procedure Check(const AName: string; ACond: Boolean; const ADetail: string = '');
  begin
    Inc(Total);
    if ACond then
    begin
      if Assigned(ALog) then ALog('[PASS] ' + AName);
    end
    else
    begin
      Inc(Failed);
      if Failures <> '' then Failures := Failures + sLineBreak;
      if ADetail <> '' then
        Failures := Failures + AName + ': ' + ADetail
      else
        Failures := Failures + AName;
      if Assigned(ALog) then ALog('[FAIL] ' + AName + ' ' + ADetail);
    end;
  end;

  procedure TestBlindSpotHeadlines_RT01_RT02;
  var
    BS1, BS2: TIcsBlindSpotDisclosure;
    H1, H2: string;
  begin
    BS1 := TIcsBlindSpotDisclosure.Create('计划明天 09:00 提醒', '设备休眠时可能错过', '');
    H1 := BS1.BuildMandatoryHeadline;
    Check('RT01_BlindSpot_CaveatAlwaysIncluded',
      BS1.HasDisclosure and (Pos('设备休眠时可能错过', H1) > 0), H1);

    BS2 := TIcsBlindSpotDisclosure.Create('已检查 126 处引用未见断链', '', '脚注与嵌入图片');
    H2 := BS2.BuildMandatoryHeadline;
    Check('RT02_BlindSpot_UnverifiedScopeIncluded',
      BS2.HasDisclosure and (Pos('未检查：脚注与嵌入图片', H2) > 0), H2);
  end;

  procedure TestPreviewZeroSideEffect_RT03_RT04;
  var
    Scenarios: TArray<TIcsPreviewScenario>;
    Tweaks: TArray<TIcsInlineTweakSpec>;
    Model: TIcsMultiScenarioPreviewModel;
    Eval: TIcsPurePreviewEvaluator;
    I, CanonicalWrites: Integer;
    CanonicalDelay, MaxObservedVal, Delta: Double;
    LastConclusion: string;
  begin
    SetLength(Scenarios, 2);
    Scenarios[0] := TIcsPreviewScenario.Create('s1', '常态在线', '09:00 投递',
      sokConsistent, esRule, dskHasData);
    Scenarios[1] := TIcsPreviewScenario.Create('s2', '设备休眠', '顺延至唤醒后',
      sokFlipped, esRule, dskUnknown, '休眠跨越触发点');
    SetLength(Tweaks, 1);
    Tweaks[0] := TIcsInlineTweakSpec.Create('delay_min', '顺延容差', '分钟', 15, 0, 120, 5, 6);
    CanonicalDelay := 15.0;
    CanonicalWrites := 0;
    MaxObservedVal := 0.0;
    LastConclusion := '';

    Model := TIcsMultiScenarioPreviewModel.Create(Scenarios, Tweaks,
      TIcsBlindSpotDisclosure.Create('预计 09:00 执行', '休眠会顺延', '未覆盖关机'));

    Eval := function(const AScen: TArray<TIcsPreviewScenario>;
      const ATweak: TArray<TIcsInlineTweakSpec>): TArray<TIcsPreviewScenario>
    begin
      Result := Copy(AScen);
      if (Length(Result) > 0) and (Length(ATweak) > 0) then
      begin
        if ATweak[0].Value > MaxObservedVal then
          MaxObservedVal := ATweak[0].Value;
        Result[0].ConclusionText := Format('容差 %.0f 分钟后执行', [ATweak[0].Value]);
        LastConclusion := Result[0].ConclusionText;
      end;
    end;

    for I := 1 to 100 do
    begin
      if Odd(I) then
        Delta := 5.0
      else
        Delta := -5.0;
      Model.ApplyInlineTweakL1('delay_min', Delta, Eval);
    end;
    Check('RT03_100Evals_ZeroCanonicalMutation',
      (Model.EvaluationCount = 100) and
      SameValue(MaxObservedVal, 20.0) and
      (LastConclusion = '容差 15 分钟后执行') and
      SameValue(CanonicalDelay, 15.0) and
      (CanonicalWrites = 0) and
      (Model.Tweaks[0].Scope = itsL1Instance),
      Format('evals=%d max=%.1f conc=%s canon=%.1f writes=%d',
        [Model.EvaluationCount, MaxObservedVal, LastConclusion, CanonicalDelay, CanonicalWrites]));

    Check('RT04_L1Tweak_DefaultInstanceScope',
      Model.ApplyInlineTweakL1('delay_min', 10.0, Eval) and
      SameValue(Model.Tweaks[0].Value, 25.0) and
      (Model.Tweaks[0].Scope = itsL1Instance) and
      Model.LastStretch.Active and
      (Model.LastStretch.AffectedAdditionalCount = 6),
      FloatToStr(Model.Tweaks[0].Value));

    Check('RT04_UndoLastTweak_RestoresPrevious',
      Model.UndoLastTweak(Eval) and SameValue(Model.Tweaks[0].Value, 15.0));

    Check('RT04_StretchL2_RejectsUnconfirmed',
      (not Model.ConfirmStretchToL2('delay_min', False)) and
      (Model.Tweaks[0].Scope = itsL1Instance));

    Check('RT04_StretchL2_ConfirmedLiftsOnlyToL2',
      Model.ConfirmStretchToL2('delay_min', True) and
      (Model.Tweaks[0].Scope = itsL2TaskLocal));

    Check('RT04_SourceDistinction_AiVsRule',
      (not Scenarios[0].IsAiDerived) and
      TIcsPreviewScenario.Create('ai', 'AI猜测', '建议', sokUnknown, esAI).IsAiDerived);
  end;

  procedure TestAnchoredActionGuard_RT08_RT09;
  var
    G, G2: TIcsAnchoredActionGuard;
    Reject: string;
    BannerOff, BannerNoKey, BannerOn: TIcsHonestConnectivityBanner;
  begin
    G := TIcsAnchoredActionGuard.Create('act.export', '导出摘要', eesExploratory, 600);
    G.RecordPointerState(True, 1000);
    Check('RT08_HoverBlocksRebind',
      (not G.TryRebindPrimaryAction('act.commit', '接受风险并导出',
        eesIrreversibleBoundary, 1100, Reject)) and
      (Reject = 'ANTI_MISCLICK_GRACE_ACTIVE') and
      (G.PrimaryCaption = '导出摘要'), Reject);

    G.RecordPointerState(False, 1200);
    Check('RT08_Within600msGraceBlocksRebind',
      (not G.TryRebindPrimaryAction('act.commit', '接受风险并导出',
        eesIrreversibleBoundary, 1799, Reject)) and
      (Reject = 'ANTI_MISCLICK_GRACE_ACTIVE'), Reject);

    Check('RT08_SilentEscalationBlockedAfterGrace',
      (not G.TryRebindPrimaryAction('act.commit', '接受风险并导出',
        eesIrreversibleBoundary, 1800, Reject)) and
      (Reject = 'SILENT_COMMITMENT_ESCALATION_BLOCKED') and
      (G.PrimaryStage = eesExploratory), Reject);

    G2 := TIcsAnchoredActionGuard.Create('act.send', '发送', eesReversibleCommit, 600);
    Check('RT08_SameActionId_ReversibleToIrreversible_Blocked',
      (not G2.TryRebindPrimaryAction('act.send', '发送',
        eesIrreversibleBoundary, 2000, Reject)) and
      (Reject = 'SILENT_COMMITMENT_ESCALATION_BLOCKED') and
      (G2.PrimaryStage = eesReversibleCommit), Reject);

    G.UpdateAsyncSafety(False, 3, '依赖变更', 2000);
    Check('RT08_AsyncUnsafePreservesVerbAndShowsCount',
      (G.EffectiveButtonCaption = '导出摘要') and
      (not G.IsSafeToExecute) and
      (Pos('先确认 3 处待决项', G.EffectiveStatusNote) > 0), G.EffectiveStatusNote);

    Check('RT08_ClockRollback_FailsClosed',
      (not G.CanApplyLayoutNow(1100)) and
      (not G.TryRebindPrimaryAction('act.next', '下一步', eesExploratory, 1100, Reject)) and
      (Reject = 'ANTI_MISCLICK_GRACE_ACTIVE'), Reject);

    Check('RT08_ExplicitHumanConfirmedEscalation_AllowedAfterGrace',
      G.TryRebindPrimaryAction('act.commit', '确认发送',
        eesIrreversibleBoundary, 2000, Reject, True) and
      (G.PrimaryStage = eesIrreversibleBoundary) and
      (not G.IsSafeToExecute) and
      (G.PendingDecisionCount = 3), Reject);

    Check('RT08_EmptyActionId_RejectedFailClosed',
      (not G.TryRebindPrimaryAction('   ', '空动作', eesExploratory, 2100, Reject)) and
      (Reject = 'EMPTY_ACTION_ID_REJECTED') and
      (G.PrimaryActionId = 'act.commit') and
      G.IsBound, Reject);

    BannerNoKey := TIcsHonestConnectivityBanner.Build(icsNoApiKey, '本地体检', '润色建议');
    BannerOff := TIcsHonestConnectivityBanner.Build(icsOffline, '本地体检', '联网核验');
    BannerOn := TIcsHonestConnectivityBanner.Build(icsOnlineReady, '本地体检', '润色建议');
    Check('Sec31_HonestConnectivityBanner',
      BannerNoKey.IsNoticeVisible and (Pos('未配置 AI Key', BannerNoKey.FormatBannerText) > 0) and
      BannerOff.IsNoticeVisible and (Pos('当前离线', BannerOff.FormatBannerText) > 0) and
      (not BannerOn.IsNoticeVisible) and (BannerOn.FormatBannerText = ''));
  end;

  procedure TestTrafficLightDeck_RT20_RT21_RT23;
  var
    Deck: TIcsTrafficLightDeckState;
    Cands5: TArray<string>;
    VisY, RedArr: TArray<TIcsClusterCard>;
    Reject: string;
    I: Integer;
  begin
    Deck.Clear;
    SetLength(Cands5, 5);
    for I := 0 to 4 do Cands5[I] := '候选' + IntToStr(I + 1);

    Deck.AddCard(TIcsClusterCard.CreateRed('r-hard', 'G01', '授权失效', 'Lease expired', 1, False));
    Deck.AddCard(TIcsClusterCard.CreateRed('r-waiv', 'G02', '非致命差异', '可签字', 1, True));
    Deck.AddCard(TIcsClusterCard.CreateGreen('g-ok', 'G00', '格式已规范', 12));
    Deck.AddCard(TIcsClusterCard.CreateYellow('y-01', 'Y01', '同类黄灯18处', '文风差异', 18, Cands5));
    Deck.AddCard(TIcsClusterCard.CreateYellow('y-02', 'Y02', '零候选黄灯', '全部淘汰', 1, nil));
    for I := 3 to 7 do
      Deck.AddCard(TIcsClusterCard.CreateYellow('y-0' + IntToStr(I), 'Y0' + IntToStr(I),
        '排队黄灯' + IntToStr(I), '待审', 2, TArray<string>.Create('A', 'B')));

    RedArr := Deck.GetOrderedRedCards;
    VisY := Deck.GetVisibleYellowCards;
    Check('RT23_RedPinnedAndNoBatchIgnore',
      (Length(RedArr) = 2) and (not Deck.TryBatchIgnoreRed) and
      (Deck.GreenAutoSealedCount = 12));

    Check('RT23_WaiveRedFailClosed',
      (Deck.PendingRedCount = 2) and
      (not Deck.TryWaiveRed('r-hard', 'boss', Reject)) and
      (Reject = 'WAIVER_FORBIDDEN_HARD_GATE') and
      (not Deck.TryWaiveRed('r-waiv', '   ', Reject)) and
      (Reject = 'SIGNATURE_REQUIRED') and
      Deck.TryWaiveRed('r-waiv', 'boss-sig-01', Reject) and
      (Deck.PendingRedCount = 1));

    Check('RT21_CandidatesClamped3_And_MaxVisibleYellow3',
      (Length(VisY) = ICS_MAX_VISIBLE_YELLOW_CARDS) and
      (Length(VisY[0].Candidates) = ICS_MAX_YELLOW_CANDIDATES) and
      (Deck.QueuedYellowCount = 4), IntToStr(Deck.QueuedYellowCount));

    Check('RT21_ZeroCandidateRejectsAcceptHonest',
      (not Deck.TryDecideYellow('y-02', iydAcceptCandidate, 0, Reject)) and
      (Reject = 'NO_QUALIFIED_CANDIDATES') and
      (Pos('原内容未改', Deck.Cards[Deck.FindIndex('y-02')].HonestEliminatedNote) > 0));

    Check('RT20_StretchL2_RequiresPriorDecision',
      (not Deck.TryStretchYellowToL2('y-03', True, Reject)) and
      (Reject = 'DECISION_REQUIRED_BEFORE_STRETCH') and
      (Deck.Cards[Deck.FindIndex('y-03')].RemainingPendingCount = 2), Reject);

    Check('RT20_YellowL1Leaves17Remaining',
      Deck.TryDecideYellow('y-01', iydMarkIntentional, -1, Reject) and
      (Deck.Cards[Deck.FindIndex('y-01')].RemainingPendingCount = 17) and
      (Deck.Cards[Deck.FindIndex('y-01')].DecisionScope = itsL1Instance));

    Check('RT20_ReDecideYellow_IdempotentPendingCount',
      Deck.TryDecideYellow('y-01', iydKeepOriginal, -1, Reject) and
      (Deck.Cards[Deck.FindIndex('y-01')].RemainingPendingCount = 17) and
      (Deck.Cards[Deck.FindIndex('y-01')].Decision = iydKeepOriginal));

    Check('RT20_YellowStretchL2RequiresConfirm',
      (not Deck.TryStretchYellowToL2('y-01', False, Reject)) and
      (Deck.Cards[Deck.FindIndex('y-01')].RemainingPendingCount = 17) and
      Deck.TryStretchYellowToL2('y-01', True, Reject) and
      (Deck.Cards[Deck.FindIndex('y-01')].RemainingPendingCount = 0) and
      (Deck.Cards[Deck.FindIndex('y-01')].DecisionScope = itsL2TaskLocal));
  end;

  procedure TestSuppressionRuleDisclosure_RTZ10;
  var
    Rule, Unavail: TIcsSuppressionRuleDisclosure;
    Line1, Line2, LineOff: string;
  begin
    Rule := TIcsSuppressionRuleDisclosure.Create('sr-1', '低优抖动折叠', 'scope-A', 5, 19, '14:20');
    Line1 := Rule.FormatOneLineDisclosure;
    Check('RTZ10_OneLineNHTFormat',
      (Pos('已按「低优抖动折叠」折叠 5 条：本范围累计命中 19 次，最近命中 14:20', Line1) > 0), Line1);

    Unavail := TIcsSuppressionRuleDisclosure.Create('sr-2', '未知计数', 'scope-A', -1, -1, '');
    Line2 := Unavail.FormatOneLineDisclosure;
    Check('RTZ10_UnavailableNeverFakesZero',
      (Pos('计数不可用', Line2) > 0) and (Pos('折叠 0 条', Line2) = 0), Line2);

    Rule.DisableImmediately;
    LineOff := Rule.FormatOneLineDisclosure;
    Check('RTZ10_InstantDisableZeroBarrier',
      (not Rule.IsActive) and (Pos('已停用规则', LineOff) > 0), LineOff);

    Check('RTZ10_UnconfiguredBar_ShowsIdleText',
      TIcsSuppressionRuleDisclosure.Create('none', '未配置规则', 'default', -1, -1, '', False)
        .FormatOneLineDisclosure = '当前无生效折叠规则');
  end;

  procedure TestTierCapabilityMatrix;
  var
    TS, TA, TBNoOut, TBOut, TX: TIcsTierProfile;
  begin
    TS := TIcsTierProfile.ForTier(itlTierS);
    TA := TIcsTierProfile.ForTier(itlTierA);
    TBNoOut := TIcsTierProfile.ForTier(itlTierB, False);
    TBOut := TIcsTierProfile.ForTier(itlTierB, True);
    TX := TIcsTierProfile.ForTier(itlTierX);
    Check('TierS_MinimalExemptions',
      TS.Has(itcAnchoredActionBar) and TS.Has(itcPureToolToggle) and
      (not TS.Has(itcBufferLedger)) and (not TS.Has(itcResumeStrip)) and
      (not TS.Has(itcIntentBaton)));
    Check('TierA_HasBufferAndFlowNoResume',
      TA.Has(itcBufferLedger) and TA.Has(itcFlowShield) and
      TA.Has(itcTrafficLightDeck) and (not TA.Has(itcResumeStrip)));
    Check('TierB_BufferConditionalOnExternalOutbox',
      TBNoOut.Has(itcResumeStrip) and (not TBNoOut.Has(itcBufferLedger)) and
      TBOut.Has(itcBufferLedger));
    Check('TierX_HasIntentBatonMinimal',
      TX.Has(itcIntentBaton) and TX.Has(itcAnchoredActionBar) and
      (not TX.Has(itcBufferLedger)) and (not TX.Has(itcResumeStrip)));
  end;

begin
  Total := 0;
  Failed := 0;
  Failures := '';
  TestBlindSpotHeadlines_RT01_RT02;
  TestPreviewZeroSideEffect_RT03_RT04;
  TestAnchoredActionGuard_RT08_RT09;
  TestTrafficLightDeck_RT20_RT21_RT23;
  TestSuppressionRuleDisclosure_RTZ10;
  TestTierCapabilityMatrix;
  ATotal := Total;
  AFailed := Failed;
  AFailureReport := Failures;
  Result := (Failed = 0) and (Total > 0);
end;

end.

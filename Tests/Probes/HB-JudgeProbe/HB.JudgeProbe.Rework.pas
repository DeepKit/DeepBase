{ ============================================================================
  HB.JudgeProbe.Rework - R2/R3/R4 rework counter-examples

  R4-H structural split: the probe program passed the 2000-line review
  threshold. The rework counter-example procedures for work-order §9 (R2),
  §10 (R3) and §11 (R4) live here so the probe keeps the V-1..V-7 baseline,
  the R1 regression set and the main runner.

  Fixtures come from HB.JudgeProbe.Fixtures. Assertions use the probe's own
  TChecker, declared in HB.JudgeProbe.Types.
  ============================================================================ }

unit HB.JudgeProbe.Rework;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.Judge.Types,
  DeepBase.Judge.Provider,
  DeepBase.Judge.Service,
  DeepBase.Judge.Orchestration,
  HB.JudgeProbe.Fixtures,
  HB.JudgeProbe.Types;

procedure TestR2(AChecker: TChecker);
procedure TestR3(AChecker: TChecker);
procedure TestR4(AChecker: TChecker);

implementation

procedure TestR2(AChecker: TChecker);
var
  LSvc: TDbJudgeService;
  LP1, LP2: TProbeR2Provider;
  LHold1, LHold2: IDbJudgeProvider;
  LReq, LReq2: TDbJudgeRequest;
  LCtx: TEhaiContextBinding;
  LObs: TDbJudgeObservation;
  LAudit: TArray<TDbJudgeObservation>;
  LReport: TDbJudgeContradictionReport;
  LPaths: TDbJudgeHumanPathReport;
  LPlan: TDbJudgePlan;
  LGate: IDbJudgeDomainGate;
  LAuth: TEhaiAuthorityBasis;
  LDecision: TDbJudgeAuthorizationResult;
  LOpts: TArray<TDbJudgeOptionItem>;
  LStarted, LFinished: TEvent;
  LSawRead: Boolean;
  LReaderEntered: Boolean;
  LOwner: TProbeResourceOwner;
  LRetained, I, LRefCount: Integer;
  LFound: Boolean;
  LWhy: string;
  LCmpApprove: TDbJudgePayloadComparer;
begin
  AChecker.Section('R2 counter-examples (work order §9 / E01..E13)');

  // E01 / R2-C: a JSON layout or key-order change is not an opposite answer.
  LCtx := Ctx('c-r2', 't-r2', 'obj-r2', 'scope-r2', 'alice');
  LReq := Req('r-e01', 'q-e01', 'obj-r2', 'v1', LCtx);
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReq, 'choice', '{"answer":"approve","probability":0.9}'),
    R2Obs('b', LReq, 'choice', '{ "probability": 0.9, "answer": "approve" }')]);
  AChecker.Check('E01', 'JSON layout/order change does not prove opposite conclusions',
    LReport.ContentContradictionCount = 0,
    'ContentContradictionCount=' + IntToStr(LReport.ContentContradictionCount));

  // E02 / R2-C: a changed probability on the same answer is not a fight.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReq, 'choice', '{"answer":"approve","probability":0.9}'),
    R2Obs('b', LReq, 'choice', '{"answer":"approve","probability":0.8}')]);
  AChecker.Check('E02', 'same selected answer with different probability is not an opposite answer',
    LReport.ContentContradictionCount = 0,
    'ContentContradictionCount=' + IntToStr(LReport.ContentContradictionCount));

  // R5-D: an explicit comparer. A case that CLAIMS a comparable conclusion
  // contradiction must supply the product's comparison contract; without one
  // the detector stays at pcUnknown. The comparer is declared once and reused
  // by every such case, so the contract under test is a single one.
  LCmpApprove := function(const ATag, APayloadA, APayloadB: string): TDbJudgePayloadComparison
    begin
      if (APayloadA.Contains('"approve"') and APayloadB.Contains('"reject"')) or
         (APayloadA.Contains('"reject"') and APayloadB.Contains('"approve"')) then
        Exit(pcOppositeConclusion);
      Result := pcSameConclusion;
    end;

  // E02b / R2-C: a genuinely opposite answer IS still surfaced, so E01/E02
  // are not passing because the detector went silent.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReq, 'choice', '{"answer":"approve"}'),
    R2Obs('b', LReq, 'choice', '{"answer":"reject"}')], LCmpApprove);
  AChecker.Check('E02b', 'genuinely opposite answers are still surfaced',
    LReport.ContentContradictionCount = 1,
    'ContentContradictionCount=' + IntToStr(LReport.ContentContradictionCount));

  // E03 / R2-C: a group carrying BOTH flags gives each escalation its own ids.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReq, 'choice', '{"answer":"approve"}'),
    R2Obs('b', LReq, 'choice', '{"answer":"reject"}'),
    R2Obs('c', LReq, 'score', '{"score":1}')], LCmpApprove);
  LPaths := TDbJudgeHumanPaths.FromContradictions(LReport);
  LRefCount := 0;
  if LPaths.Count > 1 then
    LRefCount := Length(LPaths.Paths[1].EvidenceRefs);
  AChecker.Check('E03', 'tag-divergence path retains evidence when same group also has content conflict',
    (LReport.ContentContradictionCount = 1) and
    (LReport.PrimitiveTagDivergenceCount = 1) and (LRefCount = 3),
    'paths=' + IntToStr(LPaths.Count) + ' divergenceRefs=' + IntToStr(LRefCount));

  // E04 / R2-C: 'Q' and 'q' are two accepted questions, not one lost group.
  LReq := Req('case-1', 'Q', 'obj-r2', 'v1', LCtx);
  LReq2 := Req('case-2', 'q', 'obj-r2', 'v1', LCtx);
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a1', LReq, 'choice', '{"answer":"approve"}'),
    R2Obs('b1', LReq, 'choice', '{"answer":"reject"}'),
    R2Obs('a2', LReq2, 'choice', '{"answer":"approve"}'),
    R2Obs('b2', LReq2, 'choice', '{"answer":"reject"}')], LCmpApprove);
  LRetained := 0;
  for I := 0 to High(LReport.Groups) do
    Inc(LRetained, Length(LReport.Groups[I].ObservationIds));
  AChecker.Check('E04', 'accepted question IDs do not silently lose evidence under either case policy',
    LRetained = 4,
    'groups=' + IntToStr(LReport.GroupCount) + ' evidenceRefs=' + IntToStr(LRetained));

  // E05 / R2-C: a delimiter inside a context field cannot fuse two contexts.
  LReq := Req('delimiter-1', 'q-e05', 'obj-r2', 'v1', LCtx);
  LReq.Context.ScopeBoundary := 'account|scope';
  LReq.Context.AuthorityHolder := 'human';
  LReq2 := Req('delimiter-2', 'q-e05', 'obj-r2', 'v1', LCtx);
  LReq2.Context.ScopeBoundary := 'account';
  LReq2.Context.AuthorityHolder := 'scope|human';
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReq, 'choice', '{"answer":"approve"}'),
    R2Obs('b', LReq2, 'choice', '{"answer":"reject"}')]);
  AChecker.Check('E05', 'different context tuples are not compared due to an ambiguous concatenated key',
    LReport.GroupCount = 0,
    'groups=' + IntToStr(LReport.GroupCount));

  // E06 / R2-B: a provider mutating its copy cannot rewrite registered input.
  LSvc := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LP1.MutateInput := True;
    LSvc.RegisterProvider(LP1);
    LReq := Req('r-e06', 'q-e06', 'obj-r2', 'v1', LCtx);
    LOpts := TArray<TDbJudgeOptionItem>.Create(
      TDbJudgeOptionItem.Create('a', 'Original'));
    LReq.Options := LOpts;
    LSvc.Submit(LReq);
    // The caller's own array is the registered input: it must be untouched.
    AChecker.Check('E06', 'provider request copy cannot rewrite registered input and audit history',
      LReq.Options[0].OptionLabel = 'Original',
      'stored=' + LReq.Options[0].OptionLabel);
    LAudit := LSvc.ObservationsSnapshot;
    AChecker.Check('E06', 'audit history keeps the original option label',
      (Length(LAudit) = 1) and (LAudit[0].Request.Options[0].OptionLabel = 'Original'),
      'stored=' + LAudit[0].Request.Options[0].OptionLabel);
  finally
    LHold1 := nil;
    LSvc.Free;
  end;

  // E07 / R2-D: after a mid-flight provider swap, cancel reaches the owner of
  // the submission that is actually in flight.
  LSvc := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LP2 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LHold2 := LP2;
    LSvc.RegisterProvider(LP1);
    LP1.OnSubmitHook := procedure(AInFlight: TDbJudgeRequest)
      begin
        LSvc.RegisterProvider(LP2);
        LSvc.Cancel(AInFlight.RequestId);
      end;
    LSvc.Submit(Req('r-e07', 'q-e07', 'obj-r2', 'v1', LCtx));
    AChecker.Check('E07', 'cancel reaches owner of actual in-flight submission after provider replacement',
      (LP1.CancelCount = 1) and (LP2.CancelCount = 0),
      'inFlightOwner=' + IntToStr(LP1.CancelCount) +
      ' currentProvider=' + IntToStr(LP2.CancelCount));
  finally
    LP1.OnSubmitHook := nil;
    LHold1 := nil;
    LHold2 := nil;
    LSvc.Free;
  end;

  // E08 / R2-A: a cancelled cached observation cannot pass the exported gate.
  LSvc := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LSvc.RegisterProvider(LP1);
    LObs := LSvc.Submit(Req('r-e08', 'q-e08', 'obj-r2', 'v1', LCtx));
    LSvc.Cancel('r-e08');
    LFound := LSvc.LatestFresh('r-e08', LObs, LWhy);
    LGate := TProbeReferenceDomainGate.Create;
    LAuth := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-r2', 'existing-policy');
    LDecision := LGate.AuthorizeAdoption(LObs, LSvc, LAuth, 'scope-r2');
    AChecker.Check('E08', 'cached cancelled observation cannot be authorized as adoptable by exported reference gate',
      (not LFound) and (not LDecision.Passes) and
      LDecision.Reason.Contains('observation-not-adoptable'),
      'LatestFresh=' + BoolToStr(LFound, True) + ' gate=' + LDecision.OutcomeText);
  finally
    LHold1 := nil;
    LSvc.Free;
  end;

  // E08b / R4-G positive control: with a live producing service, a current
  // observation and valid standing coverage, the reference gate DOES authorize.
  // This proves E08 is not green merely because the gate rejects everything.
  // R4-G: the concrete policy lives in this fixture, not in Core.
  LSvc := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LSvc.RegisterProvider(LP1);
    LObs := LSvc.Submit(Req('r-e08b', 'q-e08b', 'obj-r2', 'v1', LCtx));
    LGate := TProbeReferenceDomainGate.Create;
    LAuth := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-r2', 'existing-policy');
    LDecision := LGate.AuthorizeAdoption(LObs, LSvc, LAuth, 'scope-r2');
    AChecker.Check('E08b', 'valid current observation with valid coverage is authorized',
      LDecision.Passes and
      (LDecision.Reason = 'authority-valid-no-re-sign-required'),
      'gate=' + LDecision.OutcomeText + ' reason=' + LDecision.Reason);
  finally
    LHold1 := nil;
    LSvc.Free;
  end;

  // E11 / R2-E: 'A' and 'a' are two independent nodes, not a fabricated cycle.
  LPlan := TDbJudgePlanner.BuildPlan([
    TDbJudgePlanNode.Create('A', 'upper', nil, nil),
    TDbJudgePlanNode.Create('a', 'lower', nil, nil)], nil);
  AChecker.Check('E11', 'independent accepted nodes differing by case are not fabricated as a cycle',
    LPlan.IsOrderable and (Length(LPlan.Steps) = 2),
    'steps=' + IntToStr(Length(LPlan.Steps)) +
    ' cycleNodes=' + IntToStr(Length(LPlan.CycleNodes)));

  // E13 / R2-D: cancel-only ids cannot outgrow the declared bounded registry.
  LSvc := TDbJudgeService.Create(2);
  try
    for I := 1 to 64 do
      LSvc.Cancel('never-submitted-' + IntToStr(I));
    LRetained := 0;
    for I := 1 to 64 do
      if LSvc.WasCancelled('never-submitted-' + IntToStr(I)) then
        Inc(LRetained);
    AChecker.Check('E13', 'cancel-only IDs cannot grow lifecycle registry beyond its declared bounded lifetime',
      LRetained <= 2,
      'maxObservations=2 audit=0 inFlight=0 retainedCancelIds=' + IntToStr(LRetained));
  finally
    LSvc.Free;
  end;

  // E12 / R4-D: the cross-thread read must happen INSIDE the provider's
  // final release, not somewhere around it. The previous version let the reader
  // finish before RegisterProvider even ran, so it could not detect the release
  // being moved back inside the service lock. The reader is started from the
  // destructor callback itself, its entry is confirmed, and completion is
  // awaited with a bounded wait before the callback returns.
  // R8-B: an explicit owner holds the service, both events and the reader, so
  // every path -- normal completion, timeout with a late reader, and an
  // exception thrown before the reader exists -- has a real return route
  // instead of abandoning objects to process exit.
  LSvc := TDbJudgeService.Create;
  LStarted := TEvent.Create(nil, True, False, '');
  LFinished := TEvent.Create(nil, True, False, '');
  LOwner := TProbeResourceOwner.Create(LSvc, LStarted, LFinished);
  LSawRead := False;
  LReaderEntered := False;
  try
    LP1 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LSvc.RegisterProvider(LP1);
    LP1.ReleaseBody := procedure
      begin
        // Ownership is explicit: the owner registers the reader rather than a
        // local variable merely being captured by the closure.
        LOwner.AttachReader(TThread.CreateAnonymousThread(
          procedure
          begin
            LStarted.SetEvent;
            LSvc.FreshCount('release');
            LFinished.SetEvent;
          end));
        LOwner.Reader.FreeOnTerminate := False;
        LOwner.Reader.Start;
        // Confirm the reader really entered, then BOUND its wait: a blocked
        // reader is the failure this case exists to catch, and it must surface
        // as a failed assertion rather than a hang.
        LReaderEntered := LStarted.WaitFor(2000) = wrSignaled;
        LSawRead := LFinished.WaitFor(2000) = wrSignaled;
        // Deliberately NO join inside the callback: that boundary is what the
        // case measures, and an unbounded join there would turn a lock
        // regression into a hang instead of a clean assertion failure.
      end;
    // Drop the last local reference: the service still owns one, so the final
    // release happens when RegisterProvider(nil) overwrites it, outside the lock.
    LHold1 := nil;
    LSvc.RegisterProvider(nil);
    AChecker.Check('E12', 'provider final release during replacement runs without service lock',
      LReaderEntered and LSawRead,
      'readerEntered=' + BoolToStr(LReaderEntered, True) +
      ' ReadDuringDestructor=' + BoolToStr(LSawRead, True));
  finally
    // R9-A: do NOT touch LP1 here. RegisterProvider(nil) above let the service
    // drop its reference, so the provider's final release already ran and the
    // object is destroyed; LP1 is a dangling raw pointer by the time this
    // finally block executes. Clearing its callback (the previous
    // 'LP1.ReleaseBody := nil') was a use-after-free that raised the
    // EAccessViolation observed at the end of the full entry. The callback held
    // no external reference that needs clearing, and the whole fixture set is
    // torn down immediately below, so there is nothing to do here.
    //
    // Ownership shape the case depends on: the provider is owned by the service
    // registry (interface reference), NOT by this test. Holding an extra strong
    // local reference just to make that line safe would defeat the very
    // final-release boundary E12 measures.
    // R8-B: three explicit return routes through the single owner.
    //   1. reader finished             -> ReleaseNow frees reader, both events
    //                                     and the service immediately;
    //   2. timeout, reader still alive -> the owner hands the remainder to a
    //                                     reaper that frees everything when the
    //                                     late reader eventually finishes, so
    //                                     nothing is left to process exit and
    //                                     nothing is freed under a live thread;
    //   3. exception before any reader -> ReleaseNow frees the service and the
    //                                     events that were already allocated.
    // A timeout stays a VISIBLE failure, never a silent skip.
    if not Assigned(LOwner.Reader) then
    begin
      LOwner.ReleaseNow;
      LOwner.Free;
    end
    else if LFinished.WaitFor(5000) = wrSignaled then
    begin
      LOwner.ReleaseNow;
      LOwner.Free;
    end
    else
    begin
      AChecker.Check('E12', 'reader did not finish within the bounded wait',
        False, 'timed out after 5000 ms; owner defers and reclaims on late completion');
      // Ownership of the owner itself transfers to the reaper here: it releases
      // the reader, events, service AND the owner when the late reader finishes.
      // The test must not free LOwner after a successful hand-over.
      LOwner.DeferToTimeoutHandover;
    end;
  end;
end;

procedure TestR3(AChecker: TChecker);
var
  LSvc1, LSvc2: TDbJudgeService;
  LP1, LP2, LP3: TProbeR2Provider;
  LHold1, LHold2, LHold3: IDbJudgeProvider;
  LReq, LReq2: TDbJudgeRequest;
  LCtx: TEhaiContextBinding;
  LObs: TDbJudgeObservation;
  LReport: TDbJudgeContradictionReport;
  LGate: IDbJudgeDomainGate;
  LAuth: TEhaiAuthorityBasis;
  LDecision: TDbJudgeAuthorizationResult;
  LEntered1, LEntered2, LRelease1, LRelease2: TEvent;
  LT1, LT2: TThread;
  LStarted1, LStarted2: Boolean;
  LCancelEntered, LCancelDone: TEvent;
  LSawCancelRead: Boolean;
  LCancelReaderEntered: Boolean;
  LOwner: TProbeResourceOwner;
  LCmpApprove: TDbJudgePayloadComparer;
begin
  // R5-D: explicit comparison contract for every case that claims a
  // comparable conclusion contradiction.
  LCmpApprove := function(const ATag, APayloadA, APayloadB: string): TDbJudgePayloadComparison
    begin
      if (APayloadA.Contains('"approve"') and APayloadB.Contains('"reject"')) or
         (APayloadA.Contains('"reject"') and APayloadB.Contains('"approve"')) then
        Exit(pcOppositeConclusion);
      Result := pcSameConclusion;
    end;
  AChecker.Section('R3 counter-examples (work order §10 / J01..J06 + cancel lock)');
  LCtx := Ctx('c-r3', 't-r3', 'obj-r3', 'scope-r3', 'alice');
  LReq := Req('r-j01', 'q-j01', 'obj-r3', 'v1', LCtx);

  // J01 / R3-B: an unknown JSON schema that only differs in whitespace or
  // field order is NOT an opposite conclusion. Core has no comparer here, so
  // it must stay 'unknown' rather than guess from the raw bytes.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReq, 'choice', '{"selected":"A","p":0.8}'),
    R2Obs('b', LReq, 'choice', '{ "p":0.8, "selected":"A" }')]);
  AChecker.Check('J01', 'unknown schema byte change must not assert opposite',
    LReport.ContentContradictionCount = 0,
    'contradictions=' + IntToStr(LReport.ContentContradictionCount));

  // J02 / R3-B: a nested metadata field must not be read as the conclusion.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReq, 'choice', '{"meta":{"answer":"reject"},"answer":"approve"}'),
    R2Obs('b', LReq, 'choice', '{"answer":"approve"}')]);
  AChecker.Check('J02', 'metadata answer must not override the actual answer',
    LReport.ContentContradictionCount = 0,
    'contradictions=' + IntToStr(LReport.ContentContradictionCount));

  // J03 / R6-B: the SAME question, version, criteria, input and context, with
  // ONLY the candidate identity swapped. Both sides use the SAME comparable
  // payload semantics ('approve' vs 'reject'), so the comparer is able to
  // reach pcOppositeConclusion and the option fingerprint is the ONLY thing
  // that can keep the two apart. With A/B payloads the comparer fell through
  // to its same-conclusion default, so the case stayed green even with the
  // fingerprint removed - it proved nothing.
  LReq := Req('r-j03', 'q-j03', 'obj-r3', 'v1', LCtx);
  LReq.Options := TArray<TDbJudgeOptionItem>.Create(
    TDbJudgeOptionItem.Create('A', 'approve'),
    TDbJudgeOptionItem.Create('B', 'reject'));
  LReq2 := Req('r-j03-b', 'q-j03', 'obj-r3', 'v1', LCtx);
  LReq2.Options := TArray<TDbJudgeOptionItem>.Create(
    TDbJudgeOptionItem.Create('A', 'reject'),
    TDbJudgeOptionItem.Create('B', 'approve'));
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReq, 'choice', '{"answer":"approve"}'),
    R2Obs('b', LReq2, 'choice', '{"answer":"reject"}')], LCmpApprove);
  AChecker.Check('J03', 'different candidate meanings must not share comparison identity',
    (LReport.ContentContradictionCount = 0) and (LReport.GroupCount = 0),
    'contradictions=' + IntToStr(LReport.ContentContradictionCount) +
    ' groups=' + IntToStr(LReport.GroupCount));

  // J03b / R6-B: the SAME option set and the SAME comparable payloads, so the
  // contradiction IS surfaced. This is the positive control that makes J03
  // meaningful: the only difference between the two cases is the candidate
  // fingerprint, so removing the fingerprint must turn J03 red while J03b
  // stays green.
  LReq2 := Req('r-j03-c', 'q-j03', 'obj-r3', 'v1', LCtx);
  LReq2.Options := Copy(LReq.Options, 0, Length(LReq.Options));
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReq, 'choice', '{"answer":"approve"}'),
    R2Obs('b', LReq2, 'choice', '{"answer":"reject"}')], LCmpApprove);
  AChecker.Check('J03b', 'identical candidate sets remain comparable (positive control)',
    (LReport.ContentContradictionCount = 1) and (LReport.GroupCount = 1),
    'contradictions=' + IntToStr(LReport.ContentContradictionCount) +
    ' groups=' + IntToStr(LReport.GroupCount));

  // J04 / R3-A: a cancelled observation must not borrow ANOTHER service's
  // registry to become adoptable, even under the same request id.
  LSvc1 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LSvc1.RegisterProvider(LP1);
    LObs := LSvc1.Submit(Req('shared-id', 'q-j04', 'obj-r3', 'v1', LCtx));
    LSvc1.Cancel('shared-id');
    LSvc2 := TDbJudgeService.Create;
    try
      LP2 := TProbeR2Provider.Create;
      LHold2 := LP2;
      LSvc2.RegisterProvider(LP2);
      LSvc2.Submit(Req('shared-id', 'q-j04', 'obj-r3', 'v1', LCtx));
      LGate := TProbeReferenceDomainGate.Create;
      LAuth := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-r3', 'existing');
      LDecision := LGate.AuthorizeAdoption(LObs, LSvc2, LAuth, 'scope-r3');
      AChecker.Check('J04', 'cancelled owner must not borrow another service registry',
        not LDecision.Passes,
        'outcome=' + LDecision.OutcomeText + ' reason=' + LDecision.Reason);
    finally
      LHold2 := nil;
      LSvc2.Free;
    end;
  finally
    LHold1 := nil;
    LSvc1.Free;
  end;

  // J05 / R3-A: with the producing registry destroyed and no service passed,
  // the gate must escalate to a human instead of silently authorizing.
  LSvc1 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LSvc1.RegisterProvider(LP1);
    LObs := LSvc1.Submit(Req('r-j05', 'q-j05', 'obj-r3', 'v1', LCtx));
  finally
    LHold1 := nil;
    LSvc1.Free;
  end;
  LGate := TProbeReferenceDomainGate.Create;
  LAuth := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-r3', 'existing');
  LDecision := LGate.AuthorizeAdoption(LObs, nil, LAuth, 'scope-r3');
  AChecker.Check('J05', 'destroyed registry must not bypass the applicability check',
    (not LDecision.Passes) and LDecision.RequiresHumanConfirmation,
    'outcome=' + LDecision.OutcomeText + ' reason=' + LDecision.Reason);

  // J05b / R4-G positive control: with a live producing service, a current
  // observation and valid standing coverage, the reference gate DOES authorize,
  // so J04/J05 are not green merely because everything is refused.
  LSvc1 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LSvc1.RegisterProvider(LP1);
    LObs := LSvc1.Submit(Req('r-j05b', 'q-j05b', 'obj-r3', 'v1', LCtx));
    LDecision := LGate.AuthorizeAdoption(LObs, LSvc1, LAuth, 'scope-r3');
    AChecker.Check('J05b', 'valid current observation with valid coverage is authorized',
      LDecision.Passes and
      (LDecision.Reason = 'authority-valid-no-re-sign-required'),
      'outcome=' + LDecision.OutcomeText + ' reason=' + LDecision.Reason);
  finally
    LHold1 := nil;
    LSvc1.Free;
  end;

  // J06 / R3-C: two real threads submit the same request id in parallel; after
  // the second completes and a THIRD provider is registered, Cancel must still
  // reach the first (still-running) owner and must not touch the unused one.
  LSvc1 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LP2 := TProbeR2Provider.Create;
    LP3 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LHold2 := LP2;
    LHold3 := LP3;
    LEntered1 := TEvent.Create(nil, True, False, '');
    LEntered2 := TEvent.Create(nil, True, False, '');
    LRelease1 := TEvent.Create(nil, True, False, '');
    LRelease2 := TEvent.Create(nil, True, False, '');
    LT1 := nil;
    LT2 := nil;
    try
      LSvc1.RegisterProvider(LP1);
      LP1.OnSubmitHook := procedure(AInFlight: TDbJudgeRequest)
        begin
          LEntered1.SetEvent;
          LRelease1.WaitFor(5000);
        end;
      LP2.OnSubmitHook := procedure(AInFlight: TDbJudgeRequest)
        begin
          LEntered2.SetEvent;
          LRelease2.WaitFor(5000);
        end;
      LT1 := TThread.CreateAnonymousThread(
        procedure begin LSvc1.Submit(Req('overlap', 'q-j06', 'obj-r3', 'v1', LCtx)); end);
      LT1.FreeOnTerminate := False;
      LT1.Start;
      LStarted1 := LEntered1.WaitFor(2000) = wrSignaled;

      LSvc1.RegisterProvider(LP2);
      LT2 := TThread.CreateAnonymousThread(
        procedure begin LSvc1.Submit(Req('overlap', 'q-j06', 'obj-r3', 'v1', LCtx)); end);
      LT2.FreeOnTerminate := False;
      LT2.Start;
      LStarted2 := LEntered2.WaitFor(2000) = wrSignaled;

      // Let the second generation finish, then swap in an unused provider.
      LRelease2.SetEvent;
      LT2.WaitFor;
      LSvc1.RegisterProvider(LP3);
      LSvc1.Cancel('overlap');

      AChecker.Check('J06', 'cancel reaches the live in-flight generation owner, not the unused provider',
        LStarted1 and LStarted2 and (LP1.CancelCount > 0) and (LP3.CancelCount = 0),
        'bothEntered=' + BoolToStr(LStarted1 and LStarted2, True) +
        ' liveP1=' + IntToStr(LP1.CancelCount) +
        ' unusedP3=' + IntToStr(LP3.CancelCount));
    finally
      LRelease1.SetEvent;
      LRelease2.SetEvent;
      if Assigned(LT1) then begin LT1.WaitFor; LT1.Free; end;
      if Assigned(LT2) then begin LT2.WaitFor; LT2.Free; end;
      LP1.OnSubmitHook := nil;
      LP2.OnSubmitHook := nil;
      LEntered1.Free; LEntered2.Free; LRelease1.Free; LRelease2.Free;
    end;
  finally
    LHold1 := nil;
    LHold2 := nil;
    LHold3 := nil;
    LSvc1.Free;
  end;

  // R3-E / R4-D: the CANCEL boundary (distinct from RegisterProvider's E12).
  // R4-D: the cross-thread read now happens INSIDE the provider's Cancel, i.e.
  // inside the very external call whose lock discipline is under test. The old
  // version started a reader and then called Cancel, so the read could complete
  // before the external call even began and a lock-inside regression stayed
  // green. The reader is launched from CancelBody, its entry is confirmed, and
  // its completion is awaited with a bounded wait before Cancel returns.
  // R8-B: same explicit owner as E12, so normal, timeout-with-late-reader and
  // exception-before-reader paths all return their resources.
  LSvc1 := TDbJudgeService.Create;
  LCancelEntered := TEvent.Create(nil, True, False, '');
  LCancelDone := TEvent.Create(nil, True, False, '');
  LOwner := TProbeResourceOwner.Create(LSvc1, LCancelEntered, LCancelDone);
  LSawCancelRead := False;
  LCancelReaderEntered := False;
  try
    LP1 := TProbeR2Provider.Create;
    LHold1 := LP1;
    LSvc1.RegisterProvider(LP1);
    LP1.CancelBody := procedure
      begin
        LOwner.AttachReader(TThread.CreateAnonymousThread(
          procedure
          begin
            LCancelEntered.SetEvent;
            LSvc1.FreshCount('cancel-boundary');
            LCancelDone.SetEvent;
          end));
        LOwner.Reader.FreeOnTerminate := False;
        LOwner.Reader.Start;
        LCancelReaderEntered := LCancelEntered.WaitFor(2000) = wrSignaled;
        LSawCancelRead := LCancelDone.WaitFor(2000) = wrSignaled;
        // Deliberately NO join inside the callback (the boundary under test).
      end;
    LSvc1.Cancel('cancel-boundary-request');
    AChecker.Check('R3E', 'cancel calls the provider outside the service lock (real threads)',
      LCancelReaderEntered and LSawCancelRead,
      'readerEntered=' + BoolToStr(LCancelReaderEntered, True) +
      ' ReadDuringCancel=' + BoolToStr(LSawCancelRead, True));
  finally
    LP1.CancelBody := nil;
    LHold1 := nil;
    // R8-B: the same three return routes as E12, through the single owner.
    if not Assigned(LOwner.Reader) then
    begin
      LOwner.ReleaseNow;
      LOwner.Free;
    end
    else if LCancelDone.WaitFor(5000) = wrSignaled then
    begin
      LOwner.ReleaseNow;
      LOwner.Free;
    end
    else
    begin
      AChecker.Check('R3E', 'reader did not finish within the bounded wait',
        False, 'timed out after 5000 ms; owner defers and reclaims on late completion');
      // Ownership of the owner itself transfers to the reaper.
      LOwner.DeferToTimeoutHandover;
    end;
  end;
end;

procedure TestR4(AChecker: TChecker);
var
  LS1, LS2: TDbJudgeService;
  LP1, LP2: TProbeR2Provider;
  LH1, LH2: IDbJudgeProvider;
  LCtx: TEhaiContextBinding;
  LObsOld, LObsNew, LObsRetry, LObsUpper, LObsLower: TDbJudgeObservation;
  LReport: TDbJudgeContradictionReport;
  LPaths: TDbJudgeHumanPathReport;
  LGate: TProbeReferenceDomainGate;
  LAuth: TEhaiAuthorityBasis;
  LDecision: TDbJudgeAuthorizationResult;
  LReqA, LReqB: TDbJudgeRequest;
  LWhy: string;
  LActual: Boolean;
  LRefCount, I: Integer;
  LCmpApprove, LCmpReject: TDbJudgePayloadComparer;
begin
  AChecker.Section('R4 counter-examples (work order §11 / S01..S03 + comparer positives)');
  LCtx := Ctx('c-r4', 't-r4', 'obj-r4', 'scope-r4', 'alice');

  // S01 / R4-B: a cancelled observation handed to ANOTHER service that happens
  // to hold the same request id must not borrow that service's registry.
  LS1 := TDbJudgeService.Create;
  LS2 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LH1 := LP1;
    LS1.RegisterProvider(LP1);
    LP2 := TProbeR2Provider.Create;
    LH2 := LP2;
    LS2.RegisterProvider(LP2);
    LObsOld := LS1.Submit(Req('same-id', 'q-s01', 'obj-r4', 'v1', LCtx));
    LS1.Cancel('same-id');
    LObsNew := LS2.Submit(Req('same-id', 'q-s01', 'obj-r4', 'v1', LCtx));

    // Positive control: the producing service still considers its own fresh
    // observation current, so the case is not green because everything fails.
    LActual := LS2.IsCurrentAdoptable(LObsNew, LWhy);
    AChecker.Check('S00', 'legitimate producing service keeps its observation current',
      LActual, 'reason=' + LWhy);

    LActual := LS2.IsCurrentAdoptable(LObsOld, LWhy);
    AChecker.Check('S01', 'cancelled observation must not borrow an unrelated service registry',
      not LActual,
      'reason=' + LWhy);
  finally
    LH1 := nil;
    LH2 := nil;
    LS1.Free;
    LS2.Free;
  end;

  // S02 / R4-B: eviction plus a same-id retry must not reactivate the cached
  // generation. Capacity 1 evicts the first observation; the retry reuses the
  // request id AND restarts the generation counter at 1, so (id, generation)
  // alone cannot tell the two apart.
  LS1 := TDbJudgeService.Create(1);
  try
    LP1 := TProbeR2Provider.Create;
    LH1 := LP1;
    LS1.RegisterProvider(LP1);
    LObsOld := LS1.Submit(Req('reused', 'q-s02', 'obj-r4', 'v1', LCtx));
    LS1.Submit(Req('filler', 'q-s02b', 'obj-r4', 'v1', LCtx));
    LObsRetry := LS1.Submit(Req('reused', 'q-s02', 'obj-r4', 'v1', LCtx));
    LActual := LS1.IsCurrentAdoptable(LObsOld, LWhy);
    AChecker.Check('S02', 'eviction plus same-id retry must not reactivate the cached generation',
      not LActual,
      'oldGen=' + IntToStr(LObsOld.Generation) +
      ' newGen=' + IntToStr(LObsRetry.Generation) + ' reason=' + LWhy);
    // Positive control: the retry itself is current.
    LActual := LS1.IsCurrentAdoptable(LObsRetry, LWhy);
    AChecker.Check('S02b', 'the retry submission is itself current',
      LActual, 'reason=' + LWhy);
  finally
    LH1 := nil;
    LS1.Free;
  end;

  // T02a / R5-C: two requests differing ONLY by case are two distinct
  // identities, and each keeps its own current answer.
  LS1 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LH1 := LP1;
    LS1.RegisterProvider(LP1);
    LObsUpper := LS1.Submit(Req('CASE', 'q-t02a', 'obj-r4', 'v1', LCtx));
    LObsLower := LS1.Submit(Req('case', 'q-t02a', 'obj-r4', 'v1', LCtx));
    LActual := LS1.IsCurrentAdoptable(LObsUpper, LWhy);
    AChecker.Check('T02a-upper', 'case-differing request id keeps its own current answer',
      LActual, 'reason=' + LWhy);
    LActual := LS1.IsCurrentAdoptable(LObsLower, LWhy);
    AChecker.Check('T02a-lower', 'the other case variant also stays current',
      LActual, 'reason=' + LWhy);
  finally
    LH1 := nil;
    LS1.Free;
  end;

  // T02b / R5-C: cancelling one variant must not refuse the other. This is the
  // exact regression the case-insensitive cancel mark produced.
  LS1 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LH1 := LP1;
    LS1.RegisterProvider(LP1);
    LObsUpper := LS1.Submit(Req('CASE', 'q-t02b', 'obj-r4', 'v1', LCtx));
    LS1.Submit(Req('case', 'q-t02b', 'obj-r4', 'v1', LCtx));
    LS1.Cancel('CASE');
    LActual := LS1.IsCurrentAdoptable(LObsUpper, LWhy);
    AChecker.Check('T02b-cancelled', 'the cancelled variant is refused',
      not LActual, 'reason=' + LWhy);
    LActual := LS1.WasCancelled('case');
    AChecker.Check('T02b-other', 'cancelling one case variant does not mark the other',
      not LActual, 'otherVariantWasCancelled=True');
    LActual := LS1.LatestFresh('case', LObsLower, LWhy);
    AChecker.Check('T02b-current', 'the untouched case variant stays current and adoptable',
      LActual, 'reason=' + LWhy);
  finally
    LH1 := nil;
    LS1.Free;
  end;

  // T02c / R5-C: a cancelled request is refused through the exported query,
  // and the mark does not leak into unrelated ids.
  LS1 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LH1 := LP1;
    LS1.RegisterProvider(LP1);
    LObsUpper := LS1.Submit(Req('cancel-me', 'q-t02c', 'obj-r4', 'v1', LCtx));
    LS1.Submit(Req('untouched', 'q-t02c', 'obj-r4', 'v1', LCtx));
    LS1.Cancel('cancel-me');
    AChecker.Check('T02c-cancelled', 'cancelled request is refused by the exported query',
      LS1.WasCancelled('cancel-me') and
      (not LS1.IsCurrentAdoptable(LObsUpper, LWhy)),
      'reason=' + LWhy);
    AChecker.Check('T02c-untouched', 'unrelated request is not marked cancelled',
      (not LS1.WasCancelled('untouched')) and
      (not LS1.WasCancelled('Cancel-Me')),
      'unrelatedWasCancelled=True');
  finally
    LH1 := nil;
    LS1.Free;
  end;

  // S03 / R4-C: a request id that legitimately contains '#' must still route
  // cancel to the provider that owns the in-flight submission.
  LS1 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LP2 := TProbeR2Provider.Create;
    LH1 := LP1;
    LH2 := LP2;
    LS1.RegisterProvider(LP1);
    LP1.OnSubmitHook := procedure(AInFlight: TDbJudgeRequest)
      begin
        LS1.RegisterProvider(LP2);
        LS1.Cancel(AInFlight.RequestId);
      end;
    LS1.Submit(Req('request#part', 'q-s03', 'obj-r4', 'v1', LCtx));
    AChecker.Check('S03', 'accepted # request id must preserve the actual in-flight owner',
      (LP1.CancelCount = 1) and (LP2.CancelCount = 0),
      'owner=' + IntToStr(LP1.CancelCount) +
      ' unrelated=' + IntToStr(LP2.CancelCount));
  finally
    LP1.OnSubmitHook := nil;
    LH1 := nil;
    LH2 := nil;
    LS1.Free;
  end;

  // R4-E: a comparer is what turns a payload difference into a contradiction.
  // Without one the result stays 'unknown'; WITH one, opposite conclusions are
  // surfaced. This is the positive control that proves the unknown path is not
  // hiding a dead detector.
  LCmpApprove := function(const ATag, APayloadA, APayloadB: string): TDbJudgePayloadComparison
    begin
      if APayloadA.Contains('"approve"') and APayloadB.Contains('"reject"') then
        Exit(pcOppositeConclusion);
      if APayloadA.Contains('"reject"') and APayloadB.Contains('"approve"') then
        Exit(pcOppositeConclusion);
      Result := pcSameConclusion;
    end;
  LCmpReject := function(const ATag, APayloadA, APayloadB: string): TDbJudgePayloadComparison
    begin
      Result := pcNotComparable;
    end;

  LReqA := Req('r-r4e', 'q-r4e', 'obj-r4', 'v1', LCtx);
  // With a comparer: opposite conclusions are surfaced.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReqA, 'choice', '{"answer":"approve"}'),
    R2Obs('b', LReqA, 'choice', '{"answer":"reject"}')], LCmpApprove);
  AChecker.Check('R4E-a', 'declared comparer surfaces genuinely opposite conclusions',
    LReport.ContentContradictionCount = 1,
    'contradictions=' + IntToStr(LReport.ContentContradictionCount));

  // With a comparer that reports not-comparable: nothing is asserted.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReqA, 'choice', '{"answer":"approve"}'),
    R2Obs('b', LReqA, 'choice', '{"answer":"reject"}')], LCmpReject);
  AChecker.Check('R4E-b', 'comparer may decline to compare; nothing is then asserted',
    (LReport.ContentContradictionCount = 0) and
    (LReport.NotComparableCount = 1) and (LReport.UnknownComparisonCount = 0),
    'contradictions=' + IntToStr(LReport.ContentContradictionCount) +
    ' notComparable=' + IntToStr(LReport.NotComparableCount) +
    ' unknown=' + IntToStr(LReport.UnknownComparisonCount));

  // Without a comparer: unknown, and the count is reported rather than hidden.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReqA, 'choice', '{"answer":"approve"}'),
    R2Obs('b', LReqA, 'choice', '{"answer":"reject"}')]);
  AChecker.Check('R4E-c', 'no comparer means unknown, never an asserted contradiction',
    (LReport.ContentContradictionCount = 0) and
    (LReport.UnknownComparisonCount = 1) and (LReport.NotComparableCount = 0),
    'contradictions=' + IntToStr(LReport.ContentContradictionCount) +
    ' unknown=' + IntToStr(LReport.UnknownComparisonCount) +
    ' notComparable=' + IntToStr(LReport.NotComparableCount));

  // R4-F: mixed-flag group gives BOTH escalations their own evidence, and
  // case-differing question ids keep both groups.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a', LReqA, 'choice', '{"answer":"approve"}'),
    R2Obs('b', LReqA, 'choice', '{"answer":"reject"}'),
    R2Obs('c', LReqA, 'score', '{"score":1}')], LCmpApprove);
  LPaths := TDbJudgeHumanPaths.FromContradictions(LReport);
  LRefCount := 0;
  if LPaths.Count > 1 then
    LRefCount := Length(LPaths.Paths[1].EvidenceRefs);
  AChecker.Check('R4F-a', 'mixed-flag group gives each escalation its own evidence',
    (LReport.ContentContradictionCount = 1) and
    (LReport.PrimitiveTagDivergenceCount = 1) and (LRefCount = 3),
    'paths=' + IntToStr(LPaths.Count) + ' divergenceRefs=' + IntToStr(LRefCount));

  LReqA := Req('case-1', 'Q', 'obj-r4', 'v1', LCtx);
  LReqB := Req('case-2', 'q', 'obj-r4', 'v1', LCtx);
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('a1', LReqA, 'choice', '{"answer":"approve"}'),
    R2Obs('b1', LReqA, 'choice', '{"answer":"reject"}'),
    R2Obs('a2', LReqB, 'choice', '{"answer":"approve"}'),
    R2Obs('b2', LReqB, 'choice', '{"answer":"reject"}')], LCmpApprove);
  LRefCount := 0;
  for I := 0 to High(LReport.Groups) do
    Inc(LRefCount, Length(LReport.Groups[I].ObservationIds));
  AChecker.Check('R4F-b', 'case-differing question ids keep both groups and all evidence',
    (LReport.GroupCount = 2) and (LRefCount = 4),
    'groups=' + IntToStr(LReport.GroupCount) + ' evidenceRefs=' + IntToStr(LRefCount));

  // R4-G: the reference gate lives in the fixture; Core has no concrete gate.
  LGate := TProbeReferenceDomainGate.Create;
  LAuth := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-r4', 'existing-policy');
  LS1 := TDbJudgeService.Create;
  try
    LP1 := TProbeR2Provider.Create;
    LH1 := LP1;
    LS1.RegisterProvider(LP1);
    LObsNew := LS1.Submit(Req('r-r4g', 'q-r4g', 'obj-r4', 'v1', LCtx));
    // Valid standing coverage passes the PRODUCT-side reference gate.
    LDecision := LGate.AuthorizeAdoption(LObsNew, LS1, LAuth, 'scope-r4');
    AChecker.Check('R4G-a', 'reference gate honors valid standing coverage without re-sign',
      LDecision.Passes and
      (LDecision.Reason = 'authority-valid-no-re-sign-required'),
      'outcome=' + LDecision.OutcomeText + ' reason=' + LDecision.Reason);
    // Expired coverage is rejected.
    LAuth := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-r4',
      'existing-policy', 0.0, Now - 1);
    LDecision := LGate.AuthorizeAdoption(LObsNew, LS1, LAuth, 'scope-r4');
    AChecker.Check('R4G-b', 'reference gate rejects expired coverage',
      (not LDecision.Passes) and (LDecision.Outcome = aoRejected),
      'outcome=' + LDecision.OutcomeText + ' reason=' + LDecision.Reason);
    // Non-covering scope is rejected (fail-closed).
    LAuth := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-OTHER',
      'existing-policy');
    LDecision := LGate.AuthorizeAdoption(LObsNew, LS1, LAuth, 'scope-r4');
    AChecker.Check('R4G-c', 'reference gate rejects non-covering scope',
      (not LDecision.Passes) and (LDecision.Outcome = aoRejected),
      'outcome=' + LDecision.OutcomeText + ' reason=' + LDecision.Reason);
    // A stale observation is rejected even under valid coverage.
    LS1.Cancel('r-r4g');
    LAuth := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-r4', 'existing-policy');
    LDecision := LGate.AuthorizeAdoption(LObsNew, LS1, LAuth, 'scope-r4');
    AChecker.Check('R4G-d', 'reference gate rejects a non-current observation under valid coverage',
      (not LDecision.Passes) and (LDecision.Outcome = aoRejected) and
      LDecision.Reason.Contains('observation-not-adoptable'),
      'outcome=' + LDecision.OutcomeText + ' reason=' + LDecision.Reason);
  finally
    LH1 := nil;
    LS1.Free;
  end;
end;

end.

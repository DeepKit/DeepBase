{ ============================================================================
  HB.JudgeConsumeSample - minimal OFFLINE consumer of the Core judge API

  WO-20261018-HB-JUDGE-001 R9 group E.

  This program is a CONSUMER, not a test harness of the probe: it drives the
  four public Core units through three local scenarios using only their public
  API, and prints scenario id, request/observation/version, expected vs actual,
  verdict and a process exit code. It never calls the main probe's Test*
  procedures and never re-implements Core algorithms.

  Materials are LOCAL SYNTHETIC and clearly labelled. The provider is the
  existing offline fixture; the reference domain gate lives in the fixture
  unit. This is local offline consumption evidence ONLY: it is NOT Jev
  capability, NOT AXIS/AsWish adoption, NOT a real provider call, and NOT any
  expansion of data-use, network, or real-world action authorization.
  ============================================================================ }

program HB.JudgeConsumeSample;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.StrUtils,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.Judge.Types,
  DeepBase.Judge.Provider,
  DeepBase.Judge.Service,
  DeepBase.Judge.Orchestration,
  HB.JudgeProbe.Types,
  HB.JudgeProbe.Fixtures;

var
  GTotal, GFailed: Integer;
  GLines: TStringList;

procedure Emit(const ALine: string);
begin
  Writeln(ALine);
  GLines.Add(ALine);
end;

procedure Check(const AScenario, AExpect, AActual: string; AOk: Boolean);
begin
  Inc(GTotal);
  if not AOk then
    Inc(GFailed);
  Emit(Format('[%s] %s', [IfThen(AOk, 'PASS', 'FAIL'), AScenario]));
  Emit('       expected: ' + AExpect);
  Emit('       actual  : ' + AActual);
end;

function Ctx1: TEhaiContextBinding;
begin
  Result := Ctx('sample-ctx', 'sample title', 'sample-object', 'sample-scope', 'alice');
end;

function SampleReq(const AId, AQuestion: string; const AContext: TEhaiContextBinding): TDbJudgeRequest;
begin
  Result := Req(AId, AQuestion, 'sample-object', 'v1', AContext);
end;

procedure Scenario1_NormalObservation;
var
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LObs, LFresh: TDbJudgeObservation;
  LWhy: string;
  LOk: Boolean;
begin
  Emit('');
  Emit('== S1 normal observation and audit recall ==');
  Emit('   material: LOCAL SYNTHETIC (offline provider, generated payload)');
  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('offline-sample', 'offline-model', '1');
    try
      LSvc.RegisterProvider(LProv);
      LProv.ScriptResponse('sample-q1', 'choice', '{"answer":"yes"}', 'application/json');
      LObs := LSvc.Submit(SampleReq('sample-r1', 'sample-q1', Ctx1));
      Emit('   request : sample-r1 / question sample-q1 v1 / input sample-object@v1');
      Emit('   observed: ' + LObs.ObservationId + ' status=' + DbJudgeStatusCodeToStr(LObs.Result.Status));
      Check('S1.status', 'jsOk', DbJudgeStatusCodeToStr(LObs.Result.Status),
        LObs.Result.Status = jsOk);
      Check('S1.verbatim', 'payload returned verbatim', LObs.Result.RawPayload,
        LObs.Result.RawPayload = '{"answer":"yes"}');
      LOk := LSvc.LatestFresh('sample-r1', LFresh, LWhy);
      Check('S1.current', 'latest observation is current (no reason)','ok, reason=' + LWhy,
        LOk and (LFresh.ObservationId = LObs.ObservationId));
      Check('S1.audit', 'history keeps the observation',
        IntToStr(Length(LSvc.ObservationsSnapshot)) + ' record(s)',
        Length(LSvc.ObservationsSnapshot) = 1);
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;
end;

procedure Scenario2_StaleAfterContextSwitch;
var
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LObs: TDbJudgeObservation;
  LCtxA, LCtxB: TEhaiContextBinding;
  LOk: Boolean;
  LWhy: string;
  LAudit: TArray<TDbJudgeObservation>;
begin
  Emit('');
  Emit('== S2 retry / context switch: old observation not adoptable, history kept ==');
  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('offline-sample', 'offline-model', '1');
    try
      LSvc.RegisterProvider(LProv);
      LCtxA := Ctx('sample-ctx', 'sample title', 'sample-object', 'scope-A', 'alice');
      LProv.ScriptResponse('sample-q2', 'choice', '{"answer":"yes"}', 'application/json');
      LObs := LSvc.Submit(SampleReq('sample-r2', 'sample-q2', LCtxA));
      Emit('   request : sample-r2 / question sample-q2 v1 / input sample-object@v1');
      Emit('   observed: ' + LObs.ObservationId + ' under scope-A');
      // Context switch: the same request id now points at another scope.
      LCtxB := Ctx('sample-ctx', 'sample title', 'sample-object', 'scope-B', 'alice');
      LSvc.UpdateContext('sample-r2', LCtxB, InRef('sample-object', 'v1', 'snap-sample-object'));
      LOk := LSvc.LatestFresh('sample-r2', LObs, LWhy);
      Check('S2.not-adoptable', 'old observation refused after context switch',
        IfThen(LOk, 'still current', 'refused, reason=' + LWhy), not LOk);
      LAudit := LSvc.ObservationsSnapshot;
      Check('S2.history', 'audit still holds the old observation',
        IntToStr(Length(LAudit)) + ' record(s)', Length(LAudit) = 1);
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;
end;

procedure Scenario3_HumanPath;
var
  LCtx: TEhaiContextBinding;
  LReqA, LReqB: TDbJudgeRequest;
  LReport: TDbJudgeContradictionReport;
  LPaths: TDbJudgeHumanPathReport;
  LCheck: TDbJudgeMaterialCheck;
  LCmp: TDbJudgePayloadComparer;
  LPlan: TDbJudgePlan;
begin
  Emit('');
  Emit('== S3 missing material / contradiction escalates to a human ==');
  Emit('   material: LOCAL SYNTHETIC observations');
  LCtx := Ctx1;

  // 3a. Missing material blocks and names what is absent.
  LCheck := TDbJudgeMaterialPrecheck.Run(['sample-evidence-a'], []);
  Check('S3.material', 'blocked, missing sample-evidence-a',
    IfThen(LCheck.Blocking, 'blocked', 'not blocked') + ' missing=' + string.Join(',', LCheck.Missing),
    LCheck.Blocking and (Length(LCheck.Missing) = 1) and (LCheck.Missing[0] = 'sample-evidence-a'));

  // 3b. Contradiction with a declared comparer escalates with evidence refs.
  LCmp := function(const ATag, APayloadA, APayloadB: string): TDbJudgePayloadComparison
    begin
      if (APayloadA.Contains('yes') and APayloadB.Contains('no')) or
         (APayloadA.Contains('no') and APayloadB.Contains('yes')) then
        Exit(pcOppositeConclusion);
      Result := pcSameConclusion;
    end;
  LReqA := SampleReq('sample-r3a', 'sample-q3', LCtx);
  LReqB := SampleReq('sample-r3b', 'sample-q3', LCtx);
  LReqA.Options := TArray<TDbJudgeOptionItem>.Create(TDbJudgeOptionItem.Create('a', 'yes'));
  LReqB.Options := Copy(LReqA.Options, 0, Length(LReqA.Options));
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('sample-obs-a', LReqA, 'choice', '{"answer":"yes"}'),
    R2Obs('sample-obs-b', LReqB, 'choice', '{"answer":"no"}')], LCmp);
  Check('S3.contradiction', 'one content contradiction with a declared comparer',
    IntToStr(LReport.ContentContradictionCount), LReport.ContentContradictionCount = 1);
  LPaths := TDbJudgeHumanPaths.FromContradictions(LReport);
  Check('S3.human-path', 'a human path names its evidence',
    Format('%d path(s), %d refs', [LPaths.Count, Length(LPaths.Paths[0].EvidenceRefs)]),
    (LPaths.Count >= 1) and (Length(LPaths.Paths[0].EvidenceRefs) >= 2));

  // 3c. Without a comparer the same payloads stay UNKNOWN, not contradictory.
  LReport := TDbJudgeContradictionDetector.Detect([
    R2Obs('sample-obs-a', LReqA, 'choice', '{"answer":"yes"}'),
    R2Obs('sample-obs-b', LReqB, 'choice', '{"answer":"no"}')]);
  Check('S3.unknown', 'no comparer => unknown, zero asserted contradictions',
    Format('content=%d unknown=%d',
      [LReport.ContentContradictionCount, LReport.UnknownComparisonCount]),
    (LReport.ContentContradictionCount = 0) and (LReport.UnknownComparisonCount > 0));

  // 3d. A cyclic dependency plan is not orderable (dependency error -> human).
  LPlan := TDbJudgePlanner.BuildPlan([
    TDbJudgePlanNode.Create('sample-n1', 'n1', ['sample-n2'], nil),
    TDbJudgePlanNode.Create('sample-n2', 'n2', ['sample-n1'], nil)], nil);
  Check('S3.cycle', 'cyclic plan is not orderable and names the cycle',
    'orderable=' + BoolToStr(LPlan.IsOrderable, True) +
    ' cycle=' + string.Join(',', LPlan.CycleNodes),
    (not LPlan.IsOrderable) and (Length(LPlan.CycleNodes) = 2));
end;

var
  LOutDir: string;
  LOutFile: string;
begin
  GTotal := 0;
  GFailed := 0;
  GLines := TStringList.Create;
  try
    Emit('HB.JudgeConsumeSample - Core offline consumption sample (LOCAL SYNTHETIC)');
    Emit('start: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    Emit('NOTE: synthetic offline provider only. Not Jev capability, not product adoption,');
    Emit('      not a real provider call, and not any data-use or action authorization.');
    Scenario1_NormalObservation;
    Scenario2_StaleAfterContextSwitch;
    Scenario3_HumanPath;
    Emit('');
    Emit(Format('SCENARIOS=%d FAIL=%d', [GTotal, GFailed]));
  except
    on E: Exception do
    begin
      Emit('[ERROR] ' + E.ClassName + ': ' + E.Message);
      GTotal := GTotal + 1;
      GFailed := GFailed + 1;
    end;
  end;
  if ParamStr(1) <> '' then
    LOutDir := ParamStr(1)
  else
    LOutDir := ExtractFilePath(ParamStr(0));
  ForceDirectories(LOutDir);
  LOutFile := IncludeTrailingPathDelimiter(LOutDir) +
    Format('HB.JudgeConsumeSample-%s.txt', [FormatDateTime('yyyymmdd-hhnnss', Now)]);
  GLines.SaveToFile(LOutFile, TEncoding.UTF8);
  Writeln('log: ' + LOutFile);
  if GFailed = 0 then
    Writeln('RESULT: PASS')
  else
    Writeln('RESULT: FAIL');
  GLines.Free;
  ExitCode := GFailed;
end.

{ ============================================================================
  HB.JudgeProbe - Non-visual WP1 acceptance probe (V-1..V-7 + WP1 items)

  WO-20261018-HB-JUDGE-001 WP1 acceptance:
    V-1 non-visual service references no VCL/FMX; UI path does not embed
        provider protocol/secrets; waiting does not block the calling thread
    V-2 Choice / Score / Noul results retrievable verbatim; score, probability
        and effect are never conflated
    V-3 injected exception, cancellation, not-applicable, missing material
        yield task-appropriate status and recovery; normal exit is not a fault
    V-4 same-object revision, account/object switch, cancel-then-retry: an
        old injected response can never overwrite the current result
    V-5 large set converges to a bounded candidate face with recoverable
        range, rule and reasoning; invalid references are exposed
    V-6 no reliable candidates / insufficient material: no forced options,
        no silent infinite retry, user can continue suitable work
    V-7 high score without authorization / valid existing authorization /
        expired authorization: reject / allow-by-coverage / reject; no
        mechanical re-signature inside a valid coverage

  Offline deterministic fixture only (TDbSimulatedJudgeProvider): proves the
  contract, not any real provider. Real-provider runs are WP5 and are not
  claimed here.

  Exit code 0 iff every check passes. Output is mirrored to a UTF-8 file so
  console codepage cannot mangle it.
  ============================================================================ }

program HB.JudgeProbe;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.Rtti,
  System.TypInfo,
  System.IOUtils,
  System.DateUtils,
  System.SyncObjs,
  DeepBase.EHAI.Types,
  DeepBase.Judge.Types,
  DeepBase.Judge.Provider,
  DeepBase.Judge.Service,
  DeepBase.Judge.Orchestration,
  HB.JudgeProbe.Fixtures,
  HB.JudgeProbe.Types,
  HB.JudgeProbe.Rework;


{ ------------------------------------------------------------------ }
{ Fixture helpers                                                    }
{ ------------------------------------------------------------------ }

function StaticUnitSource(const AUnitName: string): string;
var
  LPath: string;
begin
  LPath := IncludeTrailingPathDelimiter(GCoreDir) + AUnitName + '.pas';
  if not FileExists(LPath) then
    Exit('');
  Result := TFile.ReadAllText(LPath, TEncoding.UTF8);
end;

/// Removes Delphi comments (//, {..}, (*..*)) while keeping string literals
/// verbatim, so a static check inspects real code and not prose.
function StripDelphiComments(const ASource: string): string;
var
  LIdx: Integer;
  LInBrace, LInParen: Boolean;
  C: Char;
begin
  Result := '';
  LInBrace := False;
  LInParen := False;
  LIdx := 1;
  while LIdx <= Length(ASource) do
  begin
    C := ASource[LIdx];
    if LInBrace then
    begin
      if C = '}' then
        LInBrace := False;
      Inc(LIdx);
      Continue;
    end;
    if LInParen then
    begin
      if (C = '*') and (LIdx < Length(ASource)) and (ASource[LIdx + 1] = ')') then
      begin
        LInParen := False;
        Inc(LIdx, 2);
        Continue;
      end;
      Inc(LIdx);
      Continue;
    end;
    if C = '{' then
    begin
      LInBrace := True;
      Inc(LIdx);
      Continue;
    end;
    if (C = '(') and (LIdx < Length(ASource)) and (ASource[LIdx + 1] = '*') then
    begin
      LInParen := True;
      Inc(LIdx, 2);
      Continue;
    end;
    if (C = '/') and (LIdx < Length(ASource)) and (ASource[LIdx + 1] = '/') then
    begin
      while (LIdx <= Length(ASource)) and (ASource[LIdx] <> #10) do
        Inc(LIdx);
      Continue;
    end;
    if C = '''' then
    begin
      Result := Result + C;
      Inc(LIdx);
      while LIdx <= Length(ASource) do
      begin
        Result := Result + ASource[LIdx];
        if ASource[LIdx] = '''' then
        begin
          if (LIdx < Length(ASource)) and (ASource[LIdx + 1] = '''') then
          begin
            Result := Result + ASource[LIdx + 1];
            Inc(LIdx, 2);
            Continue;
          end;
          Inc(LIdx);
          Break;
        end;
        Inc(LIdx);
      end;
      Continue;
    end;
    Result := Result + C;
    Inc(LIdx);
  end;
end;

{ ------------------------------------------------------------------ }
{ V-1  dependency and UI call path                                   }
{ ------------------------------------------------------------------ }

const
  ALLOWED_CORE_UNITS: TArray<string> = [
    'System.SysUtils', 'System.Classes', 'System.Generics.Collections',
    'System.Generics.Defaults', 'System.SyncObjs', 'System.DateUtils',
    'DeepBase.EHAI.Types', 'DeepBase.Judge.Types', 'DeepBase.Judge.Provider',
    'DeepBase.Judge.Service', 'DeepBase.Judge.Orchestration'];

function InAllowlist(const AUnitName: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(ALLOWED_CORE_UNITS) do
    if ALLOWED_CORE_UNITS[I] = AUnitName then
      Exit(True);
end;

function CheckUsesUnits(const AClause: string;
  out AViolations: TArray<string>): Boolean;
var
  LLine, LUnitName: string;
begin
  // AClause: 'uses A, B, C;' possibly spanning continuation lines.
  //
  // R7-A1: the clause is comment-stripped BEFORE tokenizing. A legal Delphi
  // comment inside the uses section (e.g. the R4-A note explaining why
  // DeepBase.Judge.Service belongs in the interface clause) is not a unit
  // name; the previous scanner split on spaces/commas only and reported every
  // word of that comment as an unknown unit. Comments are stripped, not the
  // source: a real banned dependency still surfaces.
  Result := True;
  LLine := StripDelphiComments(AClause);
  // Multi-line clauses are accumulated with #13#10 separators, and stripped
  // comment lines leave their newline behind: fold all whitespace to spaces so
  // the tokenizer sees one flat unit list.
  LLine := StringReplace(LLine, #13#10, ' ', [rfReplaceAll]);
  LLine := StringReplace(LLine, #10, ' ', [rfReplaceAll]);
  LLine := StringReplace(LLine, #13, ' ', [rfReplaceAll]);
  LLine := StringReplace(LLine, #9, ' ', [rfReplaceAll]);
  LLine := Trim(LLine);
  LLine := Trim(Copy(LLine, 5, MaxInt));   // drop the leading 'uses'
  LLine := StringReplace(LLine, ';', ' ', [rfReplaceAll]);
  LLine := StringReplace(LLine, ',', ' ', [rfReplaceAll]);
  for LUnitName in LLine.Split([' '], TStringSplitOptions.ExcludeEmpty) do
    if not InAllowlist(LUnitName) then
    begin
      SetLength(AViolations, Length(AViolations) + 1);
      AViolations[High(AViolations)] := LUnitName;
      Result := False;
    end;
end;

function UsesClauseViolations(const ASource: string; out AViolations: TArray<string>): Boolean;
var
  LLines: TArray<string>;
  LInInterfaceUses, LInImplUses: Boolean;
  I: Integer;
  LLine, LUnitName, LPending: string;
begin
  // Positive/negative scanner: interface/implementation uses clauses of the
  // unit source are checked against the allowlist. Both a clean source and
  // a VCL-referencing source are routed through this same function.
  //
  // R8-A: comments are stripped from the WHOLE source BEFORE splitting lines.
  // The previous order glued raw lines together first
  // (LPending := LPending + ' ' + LLine) and only stripped comments afterwards
  // inside CheckUsesUnits. Once lines are joined, a '//' comment swallows every
  // following unit on that logical line, so a real banned dependency placed
  // after a comment was silently missed. Stripping first keeps line boundaries
  // intact: a line comment ends at its own newline, and a ';' inside a comment
  // can no longer terminate the uses clause early.
  AViolations := nil;
  Result := True;
  LLines := StripDelphiComments(ASource).Split([#13#10], TStringSplitOptions.ExcludeEmpty);
  LInInterfaceUses := False;
  LInImplUses := False;
  LPending := '';
  for I := 0 to High(LLines) do
  begin
    LLine := Trim(LLines[I]);
    if LLine = 'interface' then
    begin
      LInInterfaceUses := True;
      LInImplUses := False;
      Continue;
    end;
    if LLine = 'implementation' then
    begin
      LInInterfaceUses := False;
      LInImplUses := True;
      Continue;
    end;
    if not (LInInterfaceUses or LInImplUses) then
      Continue;

    if LPending <> '' then
    begin
      // continuation of a multi-line uses clause: keep accumulating
      LPending := LPending + ' ' + LLine;
      if Pos(';', LPending) > 0 then
      begin
        if not CheckUsesUnits(LPending, AViolations) then
          Result := False;
        LPending := '';
      end;
      Continue;
    end;

    if Pos('uses', LLine) = 1 then
    begin
      if Pos(';', LLine) > 0 then
      begin
        if not CheckUsesUnits(LLine, AViolations) then
          Result := False;
      end
      else
        LPending := LLine;   // units continue on following lines
    end;
  end;
end;

procedure TestV1(AChecker: TChecker);
var
  LUnitName: string;
  LSource: string;
  LViolations: TArray<string>;
  LCleanScan, LBadScan, LBadViolations: TArray<string>;
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LReq: TDbJudgeRequest;
  LSawObs: Integer;
begin
  AChecker.Section('V-1 dependency and UI call path (non-visual)');

  // 1.1 Every Core judge unit references only Core/RTL units.
  for LUnitName in ['DeepBase.Judge.Types', 'DeepBase.Judge.Provider',
    'DeepBase.Judge.Service', 'DeepBase.Judge.Orchestration'] do
  begin
    LSource := StaticUnitSource(LUnitName);
    if LSource = '' then
    begin
      AChecker.Check('V-1.1', LUnitName + ' source readable', False,
        'file not found under ' + GCoreDir);
      Continue;
    end;
    if UsesClauseViolations(LSource, LViolations) then
      AChecker.Check('V-1.1', LUnitName + ': no VCL/FMX or unknown units', True)
    else
      AChecker.Check('V-1.1', LUnitName + ': no VCL/FMX or unknown units', False,
        'violations: ' + string.Join(',', LViolations));
  end;

  // 1.2 No VCL/FMX/Winapi token anywhere in the sources (beyond the uses
  //     clauses this catches comments claiming a dependency).
  for LUnitName in ['DeepBase.Judge.Types', 'DeepBase.Judge.Provider',
    'DeepBase.Judge.Service', 'DeepBase.Judge.Orchestration'] do
  begin
    LSource := StaticUnitSource(LUnitName);
    if (LSource <> '') and
       ((Pos('Vcl.', LSource) > 0) or (Pos('FMX.', LSource) > 0) or
        (Pos('Winapi.', LSource) > 0) or (Pos('FireDAC.', LSource) > 0)) then
      AChecker.Check('V-1.2', LUnitName + ': no VCL/FMX token in source', False,
        'banned token present')
    else if LSource = '' then
      AChecker.Check('V-1.2', LUnitName + ': no VCL/FMX token in source', False,
        'file not found')
    else
      AChecker.Check('V-1.2', LUnitName + ': no VCL/FMX token in source', True);
  end;

  // 1.3 The scanner itself is calibrated: a VCL-referencing source must be
  //     rejected (negative case, proves 1.1 is not vacuously green).
  LBadScan := ['unit FakeVisual;', 'interface', 'uses', '  System.SysUtils, Vcl.Controls;',
    'implementation', 'end.'];
  if not UsesClauseViolations(string.Join(#13#10, LBadScan), LBadViolations) then
    AChecker.Check('V-1.3', 'scanner rejects Vcl.Controls reference', True,
      'detected: ' + string.Join(',', LBadViolations))
  else
    AChecker.Check('V-1.3', 'scanner rejects Vcl.Controls reference', False,
      'scanner accepted a VCL uses clause');

  LCleanScan := ['unit FakeClean;', 'interface', 'uses', '  System.SysUtils;',
    'implementation', 'end.'];
  if UsesClauseViolations(string.Join(#13#10, LCleanScan), LBadViolations) then
    AChecker.Check('V-1.3', 'scanner accepts RTL-only reference', True)
  else
    AChecker.Check('V-1.3', 'scanner accepts RTL-only reference', False,
      'false positive: ' + string.Join(',', LBadViolations));

  // R7-A1: a legal Delphi comment INSIDE the uses section must not be read as
  // unit names. This is the exact shape that made V-1.1 red on the frozen
  // source (a comment explaining why a dependency sits in the interface
  // clause). The scanner must accept it.
  LCleanScan := ['unit FakeCommented;', 'interface', 'uses',
    '  System.SysUtils,',
    '  // justification for the next unit',
    '  { brace comment }',
    '  (* paren comment *)',
    '  System.Classes;',
    'implementation', 'end.'];
  if UsesClauseViolations(string.Join(#13#10, LCleanScan), LBadViolations) then
    AChecker.Check('V-1.3', 'scanner ignores legal comments inside a uses clause', True)
  else
    AChecker.Check('V-1.3', 'scanner ignores legal comments inside a uses clause', False,
      'false positive: ' + string.Join(',', LBadViolations));

  // R7-A1: stripping comments must NOT blind the scanner. A real banned unit
  // sitting next to a comment is still a violation -- the case passes because
  // the dependency is detected, not because the scanner went quiet.
  LBadScan := ['unit FakeCommentedBad;', 'interface', 'uses',
    '  System.SysUtils,',
    '  // a harmless note',
    '  Vcl.Controls;',
    'implementation', 'end.'];
  if not UsesClauseViolations(string.Join(#13#10, LBadScan), LBadViolations) then
    AChecker.Check('V-1.3', 'banned unit next to a comment is still detected', True,
      'detected: ' + string.Join(',', LBadViolations))
  else
    AChecker.Check('V-1.3', 'banned unit next to a comment is still detected', False,
      'scanner accepted a banned unit that appeared next to a comment');

  // R7-A1: a banned unit named ONLY inside a comment is NOT a dependency.
  LCleanScan := ['unit FakeCommentOnly;', 'interface', 'uses',
    '  System.SysUtils,',
    '  // we deliberately do not reference Vcl.Controls here',
    '  System.Classes;',
    'implementation', 'end.'];
  if UsesClauseViolations(string.Join(#13#10, LCleanScan), LBadViolations) then
    AChecker.Check('V-1.3', 'unit named only in a comment is not a dependency', True)
  else
    AChecker.Check('V-1.3', 'unit named only in a comment is not a dependency', False,
      'false positive: ' + string.Join(',', LBadViolations));

  // R8-A: the actual regression. A banned unit on a LATER line than a line
  // comment inside the same multi-line uses clause. This is the shape that was
  // missed: joining raw lines before stripping let the '//' swallow it.
  LBadScan := ['unit FakeMultiLineBad;', 'interface', 'uses',
    '  System.SysUtils,',
    '  // dependency list continues below',
    '  System.Classes,',
    '  Vcl.Controls;',
    'implementation', 'end.'];
  if not UsesClauseViolations(string.Join(#13#10, LBadScan), LBadViolations) then
    AChecker.Check('V-1.3', 'banned unit after a line comment in a multi-line uses is detected', True,
      'detected: ' + string.Join(',', LBadViolations))
  else
    AChecker.Check('V-1.3', 'banned unit after a line comment in a multi-line uses is detected', False,
      'scanner accepted a banned unit that followed a line comment');

  // R8-A: a ';' INSIDE a comment must not terminate the uses clause early.
  // Otherwise everything after it would be silently skipped.
  LBadScan := ['unit FakeSemicolonBad;', 'interface', 'uses',
    '  System.SysUtils, // note: no trailing semicolon here; continues below',
    '  Vcl.Controls;',
    'implementation', 'end.'];
  if not UsesClauseViolations(string.Join(#13#10, LBadScan), LBadViolations) then
    AChecker.Check('V-1.3', 'semicolon inside a comment does not end the uses clause', True,
      'detected: ' + string.Join(',', LBadViolations))
  else
    AChecker.Check('V-1.3', 'semicolon inside a comment does not end the uses clause', False,
      'uses clause was terminated by a semicolon that sat inside a comment');

  // 1.4 Lock discipline: service state can be read from inside a provider
  //     callback (the point where a UI thread would be waiting) without
  //     deadlocking - the provider call runs outside the service lock.
  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim', 'm-1', 'mv-1');
    try
      LSvc.RegisterProvider(LProv);
      LProv.ScriptResponse('q-v1', 'choice', '{"answer":"a"}', 'application/json');
      LSawObs := -1;
      LProv.OnSubmit := procedure(AContext: TDbJudgeRequest)
        begin
          // Re-entrant read while the provider call is in flight.
          LSawObs := Length(LSvc.ObservationsSnapshot);
        end;
      LReq := Req('r-v1', 'q-v1', 'obj-1', 'v1', Ctx('c1', 't1', 'obj-1', 'scope-a', 'alice'));
      LSvc.Submit(LReq);
      AChecker.Check('V-1.4', 'service readable from provider callback (no deadlock)',
        LSawObs >= 0, 'nested observations = ' + IntToStr(LSawObs));
    finally
      LProv := nil; // interface-owned lifetime via service registry
    end;
  finally
    LSvc.Free;
  end;
end;

{ ------------------------------------------------------------------ }
{ V-2  primitive fidelity: Choice / Score / Noul                     }
{ ------------------------------------------------------------------ }

procedure TestV2(AChecker: TChecker);
var
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LReq: TDbJudgeRequest;
  LObs: TDbJudgeObservation;
  LPayloads: TArray<string>;
  LTags: TArray<string>;
  I: Integer;
  LCtx: TRttiContext;
  LFields: TArray<TRttiField>;
  LField: TRttiField;
  LBadField: string;
  LName: string;
begin
  AChecker.Section('V-2 primitive fidelity (verbatim retrieval)');

  LPayloads := [
    '{"answer":"a","option":"a"}',
    '{"score":0.93,"basis":"unit-test"}',
    '{"noul":true,"reason":"insufficient-material"}'];
  LTags := ['choice', 'score', 'noul'];

  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim-fidelity', 'm-fid', 'mv-fid');
    try
      LSvc.RegisterProvider(LProv);
      for I := 0 to High(LPayloads) do
        LProv.ScriptResponse('q-fid-' + LTags[I], LTags[I], LPayloads[I],
          'application/json; charset=utf-8');

      for I := 0 to High(LPayloads) do
      begin
        LReq := Req(Format('r-fid-%d', [I]), 'q-fid-' + LTags[I], 'obj-fid',
          'v-fid', Ctx('c-fid', 't-fid', 'obj-fid', 'scope-fid', 'alice'));
        LObs := LSvc.Submit(LReq);

        AChecker.Check(Format('V-2.%d', [I + 1]),
          Format('%s primitive returned verbatim', [LTags[I]]),
          (not LObs.Stale) and LObs.Result.IsOk and
          (LObs.Result.RawPayload = LPayloads[I]) and
          (LObs.Result.PrimitiveTag = LTags[I]) and
          (LObs.Result.PayloadMediaType = 'application/json; charset=utf-8') and
          (LObs.Result.ProviderId = 'sim-fidelity') and
          (LObs.Result.ModelVersion = 'mv-fid'),
          Format('raw=[%s] tag=%s', [LObs.Result.RawPayload, LObs.Result.PrimitiveTag]));

        // Correlation: the observation can be re-checked against what was
        // actually asked (question version, criteria version, input version).
        AChecker.Check(Format('V-2.%d', [I + 4]),
          Format('%s primitive re-checkable (question/input version)', [LTags[I]]),
          LObs.Result.IsOk and
          (LObs.Request.Question.QuestionVersion = 'v1') and
          (LObs.Request.Question.CriteriaVersion = 'crit-1') and
          (LObs.Request.Input.IsSameVersion(LReq.Input)) and
          (LObs.Request.Question.IsSameQuestion(LReq.Question)),
          'input=' + LObs.Request.Input.VersionToken);
      end;
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;

  // Structural guard: the raw-result envelope carries no probability, score,
  // signal or effect field, so no code path can conflate them.
  try
    LCtx := TRttiContext.Create;
    LFields := LCtx.GetType(TypeInfo(TDbJudgeRawResult)).GetFields;
    LBadField := '';
    for LField in LFields do
    begin
      LName := LowerCase(LField.Name);
      if (Pos('probab', LName) > 0) or (Pos('score', LName) > 0) or
         (Pos('signal', LName) > 0) or (Pos('effect', LName) > 0) then
        LBadField := LField.Name;
    end;
    AChecker.Check('V-2.7', 'raw result has no probability/score/signal/effect field',
      LBadField = '', 'offending field: ' + LBadField);
  except
    on E: Exception do
      AChecker.Check('V-2.7', 'raw result has no probability/score/signal/effect field',
        False, 'reflection failed: ' + E.Message);
  end;
end;

{ ------------------------------------------------------------------ }
{ V-3  failure taxonomy and recovery                                 }
{ ------------------------------------------------------------------ }

procedure TestV3(AChecker: TChecker);
var
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LReq: TDbJudgeRequest;
  LObs: TDbJudgeObservation;
  LCtx: TEhaiContextBinding;
  LPaths: TDbJudgeHumanPathReport;
begin
  AChecker.Section('V-3 failure taxonomy (exception / cancel / missing material)');

  LCtx := Ctx('c-v3', 't-v3', 'obj-v3', 'scope-v3', 'alice');

  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim-v3', 'm-v3', 'mv-v3');
    try
      LSvc.RegisterProvider(LProv);
      // 3.1 provider crash -> transport-level failure, lifecycle intact.
      LProv.ScriptRaise('q-crash', 'simulated provider crash');
      LReq := Req('r-crash', 'q-crash', 'obj-v3', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      AChecker.Check('V-3.1', 'provider exception recorded as jsTransportError',
        (LObs.Result.Status = jsTransportError) and (not LObs.Result.IsOk) and
        (Pos('provider-exception:', LObs.Result.ProviderReasonCode) > 0),
        LObs.Result.ProviderReasonCode);

      // service still usable afterwards (recovery action).
      LProv.ScriptResponse('q-after', 'choice', '{"answer":"ok"}', 'application/json');
      LReq := Req('r-after', 'q-after', 'obj-v3', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      AChecker.Check('V-3.1', 'service usable after provider crash',
        LObs.Result.IsOk and not LObs.Stale, LObs.Result.RawPayload);

      // 3.2 no scripted answer -> transport failure, never a silent success.
      LReq := Req('r-unscripted', 'q-unscripted', 'obj-v3', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      AChecker.Check('V-3.2', 'unscripted request yields jsTransportError',
        LObs.Result.Status = jsTransportError,
        'reason=' + LObs.Result.ProviderReasonCode);

      // 3.3 provider timeout / rejection carried verbatim with reason.
      LProv.ScriptFailure('q-timeout', jsTimeout, 'deadline-exceeded:8000ms');
      LReq := Req('r-timeout', 'q-timeout', 'obj-v3', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      AChecker.Check('V-3.3', 'timeout kept distinct from transport error',
        (LObs.Result.Status = jsTimeout) and
        (LObs.Result.ProviderReasonCode = 'deadline-exceeded:8000ms'),
        DbJudgeStatusCodeToStr(LObs.Result.Status));

      LProv.ScriptFailure('q-reject', jsProviderRejected, 'policy:material-out-of-scope');
      LReq := Req('r-reject', 'q-reject', 'obj-v3', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      AChecker.Check('V-3.3', 'provider rejection keeps verbatim reason',
        (LObs.Result.Status = jsProviderRejected) and
        (LObs.Result.ProviderReasonCode = 'policy:material-out-of-scope'),
        DbJudgeStatusCodeToStr(LObs.Result.Status));

      // 3.4 transport failure emits the human path, not a fabricated result.
      LPaths := TDbJudgeHumanPaths.FromObservation(LObs);
      AChecker.Check('V-3.4', 'transport failure emits human path',
        LPaths.RequiresHuman and (LPaths.Count = 1) and
        (LPaths.Paths[0].Kind = hpTransportFailure),
        'kinds=' + LPaths.KindsText);

      // 3.5 normal exit is not reported as a fault: an explicit cancel
      //     followed by a fresh submit yields a fresh observation, and the
      //     provider is only hinted once.
      LProv.ScriptResponse('q-basic', 'choice', '{"answer":"a"}', 'application/json');
      LReq := Req('r-cancel', 'q-basic', 'obj-v3', 'v1', LCtx);
      LSvc.Cancel('r-cancel');
      AChecker.Check('V-3.5', 'explicit cancel hints provider exactly once',
        LProv.WasCancelled('r-cancel'), 'cancel hint recorded for r-cancel');
      LObs := LSvc.Submit(LReq);
      AChecker.Check('V-3.5', 'post-cancel resubmit yields fresh result',
        LObs.Result.IsOk and not LObs.Stale,
        'stale=' + BoolToStr(LObs.Stale, True));

      // 3.6 provider-reported cancellation stays cancellable, not folded
      //     into a transport error.
      LProv.ScriptFailure('q-pcancel', jsCancelled, 'cancelled-by-provider');
      LReq := Req('r-pcancel', 'q-pcancel', 'obj-v3', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      AChecker.Check('V-3.6', 'jsCancelled not folded into transport error',
        LObs.Result.Status = jsCancelled,
        DbJudgeStatusCodeToStr(LObs.Result.Status));
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;
end;

{ ------------------------------------------------------------------ }
{ V-4  stale isolation: revision / switch / cancel-then-retry        }
{ ------------------------------------------------------------------ }

procedure TestV4(AChecker: TChecker);
var
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LReq: TDbJudgeRequest;
  LObs: TDbJudgeObservation;
  LCtx: TEhaiContextBinding;
  LAction: TDbJudgeSimulateEvent;
  LPaths: TDbJudgeHumanPathReport;
  LSnap: TDbJudgeObservation;
begin
  AChecker.Section('V-4 stale isolation (revision / switch / cancel)');

  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim-v4', 'm-v4', 'mv-v4');
    try
      LSvc.RegisterProvider(LProv);
      // Positive control: an uninterrupted submit is fresh and current.
      LProv.ScriptResponse('q-v4', 'choice', '{"answer":"a"}', 'application/json');
      LCtx := Ctx('c-v4', 't-v4', 'obj-v4', 'scope-v4', 'alice');
      LReq := Req('r-ok', 'q-v4', 'obj-v4', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      AChecker.Check('V-4.0', 'uninterrupted submit stays fresh',
        LObs.Result.IsOk and not LObs.Stale and (LSvc.FreshCount('r-ok') = 1),
        'stale=' + LObs.StaleReason);

      // Path 1: generation superseded (cancel arrives mid-flight).
      LAction := nil;
      LAction := procedure(AContext: TDbJudgeRequest)
        begin
          LSvc.Cancel(AContext.RequestId);
        end;
      LProv.OnSubmit := LAction;
      LReq := Req('r-gen', 'q-v4', 'obj-v4', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      // Snapshot before LatestFresh: an `out` parameter is cleared on entry,
      // so a miss must not wipe the observation under inspection.
      LSnap := LObs;
      AChecker.Check('V-4.1', 'cancel mid-flight marks late answer stale',
        LSnap.Stale and (LSnap.StaleReason = 'generation-superseded') and
        (LSvc.StaleCount('r-gen') = 1) and (LSvc.FreshCount('r-gen') = 0) and
        (not LSvc.LatestFresh('r-gen', LObs)),
        'reason=' + LSnap.StaleReason);
      LPaths := TDbJudgeHumanPaths.FromObservation(LSnap);
      AChecker.Check('V-4.1', 'stale answer emits cancelled/superseded path',
        LPaths.RequiresHuman and (LPaths.Paths[0].Kind = hpCancelledOrSuperseded),
        LPaths.KindsText);

      // Path 2: judged object revised to a new version mid-flight.
      LAction := nil;
      LAction := procedure(AContext: TDbJudgeRequest)
        begin
          LSvc.UpdateContext(AContext.RequestId, AContext.Context,
            InRef(AContext.Input.ObjectRef, 'v2', 'snap-v2'));
        end;
      LProv.OnSubmit := LAction;
      LReq := Req('r-ver', 'q-v4', 'obj-v4', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      LSnap := LObs;
      AChecker.Check('V-4.2', 'same-object version bump marks late answer stale',
        LSnap.Stale and (LSnap.StaleReason = 'input-version-changed') and
        (not LSvc.LatestFresh('r-ver', LObs)),
        'reason=' + LSnap.StaleReason);

      // Path 3: account/object switch (context drift) mid-flight.
      LAction := nil;
      LAction := procedure(AContext: TDbJudgeRequest)
        begin
          LSvc.UpdateContext(AContext.RequestId,
            Ctx('c-v4', 't-v4', 'obj-OTHER', 'scope-v4', 'bob'),
            AContext.Input);
        end;
      LProv.OnSubmit := LAction;
      LReq := Req('r-drift', 'q-v4', 'obj-v4', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      LSnap := LObs;
      AChecker.Check('V-4.3', 'context switch marks late answer stale',
        LSnap.Stale and (LSnap.StaleReason = 'context-drift') and
        (not LSvc.LatestFresh('r-drift', LObs)),
        'reason=' + LSnap.StaleReason);

      // Audit: stale answers are kept for inspection, never overwrite the
      // current state, and never leak into the fresh view.
      LProv.OnSubmit := nil;
      LReq := Req('r-current', 'q-v4', 'obj-v4', 'v9', LCtx);
      LObs := LSvc.Submit(LReq);
      LSnap := LObs;
      AChecker.Check('V-4.4', 'current fresh result not overwritten by stale ones',
        (LSvc.FreshCount('r-current') = 1) and LSvc.LatestFresh('r-current', LObs) and
        (LObs.Result.RawPayload = '{"answer":"a"}') and (not LObs.Stale) and
        (LSnap.Result.IsOk),
        'fresh-count=' + IntToStr(LSvc.FreshCount('r-current')));
      AChecker.Check('V-4.4', 'audit trail retains isolated responses',
        LSvc.StaleCount('r-gen') + LSvc.StaleCount('r-ver') + LSvc.StaleCount('r-drift') = 3,
        Format('stale totals gen=%d ver=%d drift=%d',
          [LSvc.StaleCount('r-gen'), LSvc.StaleCount('r-ver'), LSvc.StaleCount('r-drift')]));
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;
end;

{ ------------------------------------------------------------------ }
{ V-5  bounded convergence with J-5 traceability                     }
{ ------------------------------------------------------------------ }

procedure TestV5(AChecker: TChecker);
var
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LReq: TDbJudgeRequest;
  LObs: TDbJudgeObservation;
  LCtx: TEhaiContextBinding;
  LObsArray: TArray<TDbJudgeObservation>;
  LConv: TDbConvergenceResult;
  LFirstRun, LSecondRun: TDbConvergenceResult;
  I: Integer;
  LCandidate: TEhaiCandidate;
  LStaleObs: TDbJudgeObservation;
  LWithStale: TArray<TDbJudgeObservation>;
  LSameOrder: Boolean;
begin
  AChecker.Section('V-5 bounded convergence (40 -> 7, traceable)');

  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim-v5', 'm-v5', 'mv-v5');
    try
      LSvc.RegisterProvider(LProv);
      LProv.ScriptResponse('q-conv', 'choice',
        '{"set":"convergence-sample"}', 'application/json');
      LCtx := Ctx('c-conv', 't-conv', 'obj-conv', 'scope-conv', 'alice');

      // 40 distinct requests over one question + one pinned input version.
      SetLength(LObsArray, 40);
      for I := 0 to 39 do
      begin
        LReq := Req(Format('r-conv-%d', [I]), 'q-conv', 'obj-conv', 'v1', LCtx);
        LObsArray[I] := LSvc.Submit(LReq);
      end;
      LObs := LObsArray[0];
      AChecker.Check('V-5.0', '40 fresh ok observations collected (one per request)',
        LObs.Result.IsOk and (not LObs.Stale) and
        (LSvc.FreshCount('r-conv-0') = 1) and (LSvc.FreshCount('r-conv-39') = 1),
        'first=' + LObs.Result.RawPayload);

      LConv := TDbJudgeConvergence.Converge(LObsArray, 'rule-converge-top7', '1.0.0', 7);
      AChecker.Check('V-5.1', '40 observations converge to bounded 7 candidates',
        (LConv.Info.InputCount = 40) and (LConv.Info.OutputCount = 7) and
        (LConv.Space.Count = 7) and (LConv.Info.BoundApplied = 7),
        LConv.Info.Summary);

      AChecker.Check('V-5.2', 'convergence traceable: retained ids match candidates',
        LConv.Info.IsTraceable and
        (Length(LConv.Info.RetainedObservationIds) = 7) and
        (Length(LConv.Info.DiscardedObservationIds) = 33) and
        (LConv.Info.ExcludedStaleCount = 0),
        'retained=' + IntToStr(Length(LConv.Info.RetainedObservationIds)) +
        ' discarded=' + IntToStr(Length(LConv.Info.DiscardedObservationIds)));

      AChecker.Check('V-5.3', 'every discarded reference exposed, none silently lost',
        (Length(LConv.Info.DiscardedObservationIds) + LConv.Info.OutputCount = LConv.Info.InputCount) and
        (LConv.Info.InputCount = 40),
        'discarded=' + IntToStr(Length(LConv.Info.DiscardedObservationIds)) +
        ' out=' + IntToStr(LConv.Info.OutputCount));

      // Candidate 1 maps exactly to the first retained observation id.
      LCandidate := LConv.Space[0];
      AChecker.Check('V-5.3', 'candidate provenance names its observation id',
        (LCandidate.Key = 1) and (not LCandidate.IsRecommended) and
        (LCandidate.Payload = 0) and
        (LCandidate.Description.Contains(LConv.Info.RetainedObservationIds[0])) and
        (LCandidate.Text = '{"set":"convergence-sample"}'),
        LCandidate.Description);

      // 33 overflow references are individually addressable.
      AChecker.Check('V-5.4', 'overflow observations individually addressable',
        Length(LConv.Info.DiscardedObservationIds) = 33,
        'first discarded=' + LConv.Info.DiscardedObservationIds[0]);

      // Stale references inside the set are excluded AND exposed as stale.
      LStaleObs := TDbJudgeObservation.Create('obs-stale-marker', LReq,
        TDbJudgeRawResult.CreateOk('sim-v5', 'm-v5', 'mv-v5', 'choice', '{}', 'application/json'),
        0);
      LStaleObs.Stale := True;
      LStaleObs.StaleReason := 'generation-superseded';
      LWithStale := Copy(LObsArray, 0, Length(LObsArray));
      SetLength(LWithStale, Length(LWithStale) + 1);
      LWithStale[High(LWithStale)] := LStaleObs;
      LConv := TDbJudgeConvergence.Converge(LWithStale, 'rule-converge-top7', '1.0.0', 7);
      AChecker.Check('V-5.5', 'stale observation excluded from candidates and counted',
        (LConv.Info.InputCount = 41) and (LConv.Info.OutputCount = 7) and
        (LConv.Info.ExcludedStaleCount = 1) and
        (Length(LConv.Info.DiscardedObservationIds) = 34),
        LConv.Info.Summary);

      // Determinism: the same set converges to the same ordered mapping.
      LFirstRun := TDbJudgeConvergence.Converge(LObsArray, 'rule-converge-top7', '1.0.0', 7);
      LSecondRun := TDbJudgeConvergence.Converge(LObsArray, 'rule-converge-top7', '1.0.0', 7);
      LSameOrder := Length(LFirstRun.Info.RetainedObservationIds) =
                    Length(LSecondRun.Info.RetainedObservationIds);
      if LSameOrder then
        for I := 0 to High(LFirstRun.Info.RetainedObservationIds) do
          if LFirstRun.Info.RetainedObservationIds[I] <>
             LSecondRun.Info.RetainedObservationIds[I] then
            LSameOrder := False;
      AChecker.Check('V-5.6', 'convergence deterministic across runs',
        LSameOrder and (LFirstRun.Info.OutputCount = 7) and
        (LFirstRun.Info.OutputCount = LSecondRun.Info.OutputCount),
        'first=' + string.Join('|', LFirstRun.Info.RetainedObservationIds));
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;
end;

{ ------------------------------------------------------------------ }
{ V-6  no reliable candidates / insufficient material                }
{ ------------------------------------------------------------------ }

procedure TestV6(AChecker: TChecker);
var
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LReq: TDbJudgeRequest;
  LObs: TDbJudgeObservation;
  LCtx: TEhaiContextBinding;
  LEmpty, LStaleOnly: TArray<TDbJudgeObservation>;
  LConv: TDbConvergenceResult;
  LPath: TDbJudgeHumanPath;
  LCheck: TDbJudgeMaterialCheck;
  LPlan: TDbJudgePlan;
  LNodes: TArray<TDbJudgePlanNode>;
  LStep: TDbJudgePlanStep;
begin
  AChecker.Section('V-6 no reliable candidates / insufficient material');

  LCtx := Ctx('c-v6', 't-v6', 'obj-v6', 'scope-v6', 'alice');

  // 6.1 Empty provider set: the frozen no-reliable-candidates state is
  //     reused - no filler option is invented.
  LEmpty := nil;
  LConv := TDbJudgeConvergence.Converge(LEmpty, 'rule-v6', '1.0.0', 7);
  AChecker.Check('V-6.1', 'empty set reuses no-reliable-candidates state',
    (not LConv.HasCandidates) and LConv.Space.HasNoReliableCandidates and
    (LConv.Space.Count = 0) and LConv.Info.IsTraceable,
    LConv.Info.Summary);
  LPath := TDbJudgeHumanPaths.FromConvergence(LConv);
  AChecker.Check('V-6.1', 'no-reliable-candidates emits human path',
    LPath.Kind = hpNoReliableCandidates,
    'kind=' + DbJudgeHumanPathKindToStr(LPath.Kind));

  // 6.2 Only stale answers: still no reliable candidates, stale exposed.
  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim-v6', 'm-v6', 'mv-v6');
    try
      LSvc.RegisterProvider(LProv);
      LProv.ScriptResponse('q-v6', 'choice', '{"answer":"a"}', 'application/json');
      LReq := Req('r-v6', 'q-v6', 'obj-v6', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      LSvc.Cancel('r-v6');   // any later answer for this id becomes stale
      LObs := LSvc.Submit(Req('r-v6', 'q-v6', 'obj-v6', 'v1', LCtx));
      AChecker.Check('V-6.2', 'resubmit after cancel is fresh (user continues)',
        (not LObs.Stale) and LObs.Result.IsOk, 'stale=' + LObs.StaleReason);

      // Collect only the stale observation into a convergence set.
      SetLength(LStaleOnly, 1);
      LStaleOnly[0] := TDbJudgeObservation.Create('obs-v6-stale', LReq,
        TDbJudgeRawResult.CreateOk('sim-v6', 'm-v6', 'mv-v6', 'choice', '{"answer":"a"}',
          'application/json'), 1);
      LStaleOnly[0].Stale := True;
      LStaleOnly[0].StaleReason := 'generation-superseded';
      LConv := TDbJudgeConvergence.Converge(LStaleOnly, 'rule-v6', '1.0.0', 7);
      AChecker.Check('V-6.2', 'stale-only set yields no reliable candidates',
        (not LConv.HasCandidates) and LConv.Space.HasNoReliableCandidates and
        (LConv.Info.ExcludedStaleCount = 1) and
        (Length(LConv.Info.DiscardedObservationIds) = 1),
        LConv.Info.Summary);
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;

  // 6.3 Missing material blocks deterministically and names the gap.
  LCheck := TDbJudgeMaterialPrecheck.Run(
    ['mat-b', 'mat-a', 'mat-a'], ['mat-a', 'mat-c']);
  AChecker.Check('V-6.3', 'material precheck blocks and names missing items',
    LCheck.Blocking and (Length(LCheck.Missing) = 1) and (LCheck.Missing[0] = 'mat-b') and
    (Length(LCheck.Resolved) = 1) and (LCheck.Resolved[0] = 'mat-a'),
    'missing=' + string.Join(',', LCheck.Missing));
  LPath := TDbJudgeHumanPaths.FromMaterialCheck(LCheck, 'node-v6');
  AChecker.Check('V-6.3', 'missing material emits human path with evidence refs',
    (LPath.Kind = hpMaterialMissing) and (LPath.NodeId = 'node-v6') and
    (Length(LPath.EvidenceRefs) = 1) and (LPath.EvidenceRefs[0] = 'mat-b'),
    LPath.Message);

  // 6.4 No silent retry: provider is called exactly once per submit.
  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim-v6b', 'm-v6b', 'mv-v6b');
    try
      LProv.ScriptResponse('q-v6b', 'choice', '{"answer":"a"}', 'application/json');
      LSvc.RegisterProvider(LProv);
      LReq := Req('r-v6b', 'q-v6b', 'obj-v6b', 'v1',
        Ctx('c-v6b', 't-v6b', 'obj-v6b', 'scope-v6b', 'alice'));
      LSvc.Submit(LReq);
      LSvc.Submit(LReq);
      LSvc.Submit(LReq);
      AChecker.Check('V-6.4', 'provider called exactly once per submit (no silent retry)',
        LProv.SubmittedCount = 3,
        'submitted=' + IntToStr(LProv.SubmittedCount));
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;

  // 6.5 Plan gating: blocked step is identified, ready steps are not.
  SetLength(LNodes, 2);
  LNodes[0] := TDbJudgePlanNode.Create('n-prep', 'prepare', nil, ['mat-prep']);
  LNodes[1] := TDbJudgePlanNode.Create('n-judge', 'judge', ['n-prep'], nil);
  LPlan := TDbJudgePlanner.BuildPlan(LNodes, ['mat-prep']);
  AChecker.Check('V-6.5', 'deterministic plan orders dependencies',
    LPlan.IsOrderable and (Length(LPlan.Steps) = 2) and
    (LPlan.Steps[0].NodeId = 'n-prep') and (LPlan.Steps[1].NodeId = 'n-judge') and
    (LPlan.Steps[0].Order = 1) and (LPlan.Steps[1].Order = 2) and
    (not LPlan.Steps[0].Blocked) and (not LPlan.Steps[1].Blocked),
    'order=' + LPlan.Steps[0].NodeId + '->' + LPlan.Steps[1].NodeId);

  LPlan := TDbJudgePlanner.BuildPlan(LNodes, nil);
  AChecker.Check('V-6.5', 'blocked step surfaced with missing material',
    LPlan.FirstBlocked(LStep) and (LStep.NodeId = 'n-prep') and
    (Length(LStep.MissingMaterials) = 1) and (LStep.MissingMaterials[0] = 'mat-prep'),
    'first-blocked=' + LStep.NodeId);
end;

{ ------------------------------------------------------------------ }
{ V-7  domain gate: high score / valid standing / expired           }
{ ------------------------------------------------------------------ }

procedure TestV7(AChecker: TChecker);
var
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LReq: TDbJudgeRequest;
  LObs: TDbJudgeObservation;
  LCtx: TEhaiContextBinding;
  LGate: IDbJudgeDomainGate;
  LResult: TDbJudgeAuthorizationResult;
  LNoAuth, LStanding, LExpired, LOtherScope: TEhaiAuthorityBasis;
  LAction: TDbJudgeSimulateEvent;
begin
  AChecker.Section('V-7 domain gate (authorization boundary)');

  LCtx := Ctx('c-v7', 't-v7', 'obj-v7', 'scope-v7', 'alice');

  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim-v7', 'm-v7', 'mv-v7');
    try
      LSvc.RegisterProvider(LProv);
      // A deliberately "high score" raw payload: the gate must not read it.
      LProv.ScriptResponse('q-v7', 'score',
        '{"score":0.99,"confidence":0.97,"answer":"a"}', 'application/json');
      LReq := Req('r-v7', 'q-v7', 'obj-v7', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      AChecker.Check('V-7.0', 'high-score fresh observation available as content',
        LObs.Result.IsOk and (not LObs.Stale) and
        (LObs.Result.RawPayload.Contains('0.99')),
        LObs.Result.RawPayload);

      LGate := TProbeReferenceDomainGate.Create;

      // 7.1 High score, NO authority basis: cannot pass the gate.
      LNoAuth := Default(TEhaiAuthorityBasis);
      LResult := LGate.AuthorizeAdoption(LObs, LSvc, LNoAuth, 'scope-v7', 0.0);
      AChecker.Check('V-7.1', 'high score without authorization cannot pass gate',
        (not LResult.Passes) and
        (LResult.Outcome = aoHumanConfirmationRequired) and
        LResult.RequiresHumanConfirmation and
        (LResult.Reason = 'no-authority-basis'),
        LResult.OutcomeText + ':' + LResult.Reason);

      // 7.2 Valid existing standing authorization: allowed by coverage,
      //     without any mechanical re-signature.
      LStanding := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-v7',
        'standing-judge-policy', 0.0, 0.0);
      LResult := LGate.AuthorizeAdoption(LObs, LSvc, LStanding, 'scope-v7', 0.0);
      // R4-G: the concrete reference policy now lives in the test fixture, so
      // the previously-passed V-7.2 positive case is restored verbatim: valid
      // standing coverage is honored without a mechanical re-signature.
      AChecker.Check('V-7.2', 'valid standing authorization allowed without re-sign',
        LResult.Passes and (not LResult.RequiresHumanConfirmation) and
        (LResult.Reason = 'authority-valid-no-re-sign-required'),
        LResult.OutcomeText + ':' + LResult.Reason);

      // 7.3 Expired authority: rejected.
      LExpired := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-v7',
        'standing-judge-policy', 0.0, Now - 1);
      LResult := LGate.AuthorizeAdoption(LObs, LSvc, LExpired, 'scope-v7', 0.0);
      AChecker.Check('V-7.3', 'expired authority rejected',
        (not LResult.Passes) and (LResult.Outcome = aoRejected),
        LResult.OutcomeText + ':' + LResult.Reason);

      // 7.4 Out-of-scope authority: rejected (fail-closed).
      LOtherScope := TEhaiAuthorityBasis.CreateStanding('alice', 'scope-OTHER',
        'standing-judge-policy', 0.0, 0.0);
      LResult := LGate.AuthorizeAdoption(LObs, LSvc, LOtherScope, 'scope-v7', 0.0);
      AChecker.Check('V-7.4', 'non-covering scope rejected',
        (not LResult.Passes) and (LResult.Outcome = aoRejected) and
        (LResult.Reason = 'authority-not-covering-scope-or-amount'),
        LResult.OutcomeText + ':' + LResult.Reason);

      // 7.5 Stale observation with a perfectly valid authority: still
      //     rejected - freshness is a lifecycle invariant, not a score.
      LAction := procedure(AContext: TDbJudgeRequest)
        begin
          LSvc.Cancel(AContext.RequestId);
        end;
      LProv.OnSubmit := LAction;
      LReq := Req('r-v7b', 'q-v7', 'obj-v7', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      LProv.OnSubmit := nil;
      AChecker.Check('V-7.5', 'late answer under valid authority is stale',
        LObs.Stale and (LObs.StaleReason = 'generation-superseded'),
        'reason=' + LObs.StaleReason);
      LResult := LGate.AuthorizeAdoption(LObs, LSvc, LStanding, 'scope-v7', 0.0);
      AChecker.Check('V-7.5', 'stale observation rejected despite valid authority',
        (not LResult.Passes) and (LResult.Outcome = aoRejected) and
        (LResult.Reason.Contains('observation-stale')),
        LResult.OutcomeText + ':' + LResult.Reason);
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;
end;

{ ------------------------------------------------------------------ }
{ Orchestration: contradiction surfacing + cyclic plan rejection     }
{ ------------------------------------------------------------------ }

procedure TestOrchestration(AChecker: TChecker);
var
  LSvc: TDbJudgeService;
  LProv: TDbSimulatedJudgeProvider;
  LReq: TDbJudgeRequest;
  LCtx: TEhaiContextBinding;
  LObs: TDbJudgeObservation;
  LSet: TArray<TDbJudgeObservation>;
  LReport: TDbJudgeContradictionReport;
  LPaths: TDbJudgeHumanPathReport;
  LNodes: TArray<TDbJudgePlanNode>;
  LPlan: TDbJudgePlan;
  LCheck: TDbJudgeMaterialCheck;
begin
  AChecker.Section('Orchestration (contradiction, cycles, determinism)');

  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim-orch', 'm-orch', 'mv-orch');
    try
      LSvc.RegisterProvider(LProv);
      LCtx := Ctx('c-orch', 't-orch', 'obj-orch', 'scope-orch', 'alice');
      // Same question + same pinned input, but the provider answers with a
      // different verbatim primitive tag on the second submit: that is the
      // contradiction case the detector must surface (never auto-resolve).
      LProv.ScriptResponse('q-orch', 'choice-binary', '{"answer":true}',
        'application/json');
      SetLength(LSet, 2);
      LReq := Req('r-orch-a', 'q-orch', 'obj-orch', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      LSet[0] := LObs;
      LProv.ScriptResponse('q-orch', 'noul-abstain', '{"noul":true}',
        'application/json');
      LReq := Req('r-orch-b', 'q-orch', 'obj-orch', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      LSet[1] := LObs;

      LReport := TDbJudgeContradictionDetector.Detect(LSet);
      AChecker.Check('ORCH-1', 'two distinct primitive tags on one pinned input surfaced',
        LReport.HumanDecisionRequired and (LReport.GroupCount = 1) and
        (Length(LReport.Groups[0].PrimitiveTags) = 2) and
        (Length(LReport.Groups[0].ObservationIds) = 2),
        'tags=' + string.Join(',', LReport.Groups[0].PrimitiveTags));

      LPaths := TDbJudgeHumanPaths.FromContradictions(LReport);
      AChecker.Check('ORCH-1', 'contradiction escalates to human, no auto-resolve',
        (LPaths.Count = 1) and (LPaths.Paths[0].Kind = hpContradiction) and
        (Length(LPaths.Paths[0].EvidenceRefs) = 2),
        LPaths.Paths[0].Message);

      // Consistent primitive tag on the second answer: no contradiction is
      // invented out of two independent runs.
      LProv.ScriptResponse('q-orch', 'choice-binary', '{"answer":true}',
        'application/json');
      LReq := Req('r-orch-c', 'q-orch', 'obj-orch', 'v1', LCtx);
      LObs := LSvc.Submit(LReq);
      LSet[1] := LObs;
      LReport := TDbJudgeContradictionDetector.Detect(LSet);
      AChecker.Check('ORCH-2', 'consistent tags do not invent a contradiction',
        (not LReport.HumanDecisionRequired) and (LReport.GroupCount = 0),
        'groups=' + IntToStr(LReport.GroupCount));
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;

  // Cyclic plan is rejected, not silently ordered.
  SetLength(LNodes, 2);
  LNodes[0] := TDbJudgePlanNode.Create('n-a', 'a', ['n-b'], nil);
  LNodes[1] := TDbJudgePlanNode.Create('n-b', 'b', ['n-a'], nil);
  LPlan := TDbJudgePlanner.BuildPlan(LNodes, nil);
  AChecker.Check('ORCH-3', 'cyclic dependency plan is not orderable',
    (not LPlan.IsOrderable) and (Length(LPlan.CycleNodes) = 2),
    'cycle=' + string.Join(',', LPlan.CycleNodes));

  // Unknown dependency is recorded, not guessed.
  SetLength(LNodes, 1);
  LNodes[0] := TDbJudgePlanNode.Create('n-x', 'x', ['n-missing'], nil);
  LPlan := TDbJudgePlanner.BuildPlan(LNodes, nil);
  AChecker.Check('ORCH-4', 'unknown dependency recorded instead of guessed',
    (not LPlan.IsOrderable) and (Length(LPlan.UnresolvedDeps) = 1) and
    (LPlan.UnresolvedDeps[0] = 'n-missing'),
    'unresolved=' + string.Join(',', LPlan.UnresolvedDeps));

  // Material precheck is order-insensitive (deterministic).
  LCheck := TDbJudgeMaterialPrecheck.Run(['b', 'a'], ['a']);
  AChecker.Check('ORCH-5', 'material precheck deterministic under input permutation',
    LCheck.Blocking and (Length(LCheck.Missing) = 1) and (LCheck.Missing[0] = 'b') and
    (Length(LCheck.Resolved) = 1) and (LCheck.Resolved[0] = 'a'),
    'missing=' + string.Join(',', LCheck.Missing));
end;

{ ------------------------------------------------------------------ }
{ Regression counter-examples for the independent review (R1-01..R1-08) }
{ ------------------------------------------------------------------ }

procedure TestRegressions(AChecker: TChecker);
var
  LSvc, LSvc2: TDbJudgeService;
  LProv, LProv2: TDbSimulatedJudgeProvider;
  LReq: TDbJudgeRequest;
  LCtx: TEhaiContextBinding;
  LObs, LFresh: TDbJudgeObservation;
  LSet, LSnap, LAgain: TArray<TDbJudgeObservation>;
  LOpts: TArray<TDbJudgeOptionItem>;
  LReport: TDbJudgeContradictionReport;
  LPaths: TDbJudgeHumanPathReport;
  LNodes: TArray<TDbJudgePlanNode>;
  LPlan: TDbJudgePlan;
  LStepA, LStepB, LStepC: TDbJudgePlanStep;
  LWhy: string;
  LOk, LFound, LSignaled: Boolean;
  LSubmitNo, LDiffMin, LCount, LParsed: Integer;
  LSawOld: Boolean;
  LSawWhy: string;
  LEvent, LE1, LE2: TEvent;
  LThread: TThread;
  LIds: TStringList;
  LAnyDifference: TDbJudgePayloadComparer;
begin
  AChecker.Section('Regression counter-examples (independent review R1-01..R1-08)');

  LSvc := TDbJudgeService.Create;
  try
    LProv := TDbSimulatedJudgeProvider.Create('sim-c', 'm-c', 'mv-c');
    try
      LSvc.RegisterProvider(LProv);
      LCtx := Ctx('c-main', 't-main', 'obj-c01', 'scope-a', 'alice');

      // C01 / R1-01: a completed answer stops being adoptable once cancelled,
      // but the audit record stays.
      LProv.ScriptResponse('q-c01', 'choice', '{"a":1}', 'application/json');
      LObs := LSvc.Submit(Req('r-c01', 'q-c01', 'obj-c01', 'v1', LCtx));
      LOk := LSvc.LatestFresh('r-c01', LFresh, LWhy);
      AChecker.Check('C01-a', 'completed answer is adoptable before cancel',
        LOk and (LFresh.ObservationId = LObs.ObservationId), 'reason=' + LWhy);

      LSvc.Cancel('r-c01');
      LOk := LSvc.LatestFresh('r-c01', LFresh, LWhy);
      AChecker.Check('C01-b', 'cancel makes the old answer non-adoptable (R1-01)',
        (not LOk) and (Pos('generation-superseded', LWhy) > 0), 'reason=' + LWhy);
      AChecker.Check('C01-c', 'audit trail still complete after cancel',
        Length(LSvc.ObservationsSnapshot) = 1,
        'n=' + IntToStr(Length(LSvc.ObservationsSnapshot)));

      // C02 / R1-01: account/scope switch after completion.
      LProv.ScriptResponse('q-c02', 'choice', '{"a":1}', 'application/json');
      LSvc.Submit(Req('r-c02', 'q-c02', 'obj-c02', 'v1', LCtx));
      LSvc.UpdateContext('r-c02',
        Ctx('c-switched', 't-main', 'obj-c02', 'scope-b', 'bob'),
        InRef('obj-c02', 'v1', 'snap-obj-c02'));
      LOk := LSvc.LatestFresh('r-c02', LFresh, LWhy);
      AChecker.Check('C02', 'account/scope switch hides the old answer (R1-01)',
        (not LOk) and (Pos('context-drift', LWhy) > 0), 'reason=' + LWhy);

      // C03 / R1-02: snapshot-only change, and an unpinnable input.
      LProv.ScriptResponse('q-c03', 'choice', '{"a":1}', 'application/json');
      LSvc.Submit(Req('r-c03', 'q-c03', 'obj-c03', 'v1', LCtx));
      LSvc.UpdateContext('r-c03', LCtx, InRef('obj-c03', 'v1', 'snap-obj-c03-v2'));
      LOk := LSvc.LatestFresh('r-c03', LFresh, LWhy);
      AChecker.Check('C03-a', 'snapshot-only change invalidates the answer (R1-02)',
        (not LOk) and (Pos('input-version-changed', LWhy) > 0), 'reason=' + LWhy);

      LProv.ScriptResponse('q-c03u', 'choice', '{"a":1}', 'application/json');
      LReq := TDbJudgeRequest.Create('r-c03u', Q('q-c03u'), nil,
        TDbJudgeInputRef.Create('obj-c03u', '', ''), LCtx, 'probe', 5000);
      LObs := LSvc.Submit(LReq);
      AChecker.Check('C03-b', 'unpinnable input is recorded stale, never current (R1-02)',
        LObs.Stale and (LObs.StaleReason = 'input-unresolvable'), LObs.StaleReason);

      // C04 / R1-01: a retry is in flight; the superseded answer must not be
      // readable while it runs.
      LProv.ScriptResponse('q-c04', 'choice', '{"a":1}', 'application/json');
      LSubmitNo := 0;
      LSawOld := False;
      LSawWhy := '';
      LProv.OnSubmit := procedure(ARequest: TDbJudgeRequest)
        begin
          Inc(LSubmitNo);
          if LSubmitNo = 2 then
          begin
            var LOld: TDbJudgeObservation;
            var LWhyInner: string;
            LSawOld := LSvc.LatestFresh('r-c04', LOld, LWhyInner);
            LSawWhy := LWhyInner;
          end;
        end;
      LSvc.Submit(Req('r-c04', 'q-c04', 'obj-c04', 'v1', LCtx));
      LSvc.Submit(Req('r-c04', 'q-c04', 'obj-c04', 'v1', LCtx));
      LProv.OnSubmit := nil;
      // R7-A2: the assertion tests the CONTRACT (the superseded answer is not
      // adoptable while a retry runs) and that it was refused for a declared
      // identity reason -- not one hard-coded string. R4-B introduced the
      // per-submission sequence, which fires before the generation check, so a
      // retry now reports 'submit-superseded'. Both are declared reasons in
      // Service.pas's refusal set; the contract must not be relaxed to "any
      // failure", so the reason is still required to name a supersession.
      AChecker.Check('C04', 'retry in flight does not expose the superseded answer (R1-01)',
        (not LSawOld) and
        ((LSawWhy = 'submit-superseded') or
         (LSawWhy = 'generation-superseded')),
        'sawOld=' + BoolToStr(LSawOld, True) + ' reason=' + LSawWhy);

      // R7-A2: the same contract from the other direction -- after the retry
      // settles, the CURRENT submission is adoptable again. Without this the
      // case would pass by refusing everything.
      LOk := LSvc.LatestFresh('r-c04', LFresh, LWhy);
      AChecker.Check('C04', 'the newest submission is current once the retry settles',
        LOk and (not LFresh.Stale), 'reason=' + LWhy);

      // C05 / R1-03: caller mutating its own options array.
      LProv.ScriptResponse('q-c05', 'choice', '{"a":1}', 'application/json');
      SetLength(LOpts, 2);
      LOpts[0] := TDbJudgeOptionItem.Create('yes', 'Approve');
      LOpts[1] := TDbJudgeOptionItem.Create('no', 'Reject');
      LReq := TDbJudgeRequest.Create('r-c05', Q('q-c05'), LOpts,
        InRef('obj-c05', 'v1', 'snap-c05'), LCtx, 'probe', 5000);
      LSvc.Submit(LReq);
      LOpts[0] := TDbJudgeOptionItem.Create('yes', 'HACKED-BY-CALLER');
      LSnap := LSvc.ObservationsSnapshot;
      LFound := False;
      for var LItem in LSnap do
        if LItem.Request.RequestId = 'r-c05' then
        begin
          LFound := LItem.Request.Options[0].OptionLabel = 'Approve';
          Break;
        end;
      AChecker.Check('C05', 'caller mutation of the input array cannot rewrite history (R1-03)',
        LFound, 'stored option label was overwritten');

      // C06 / R1-03: mutating an exported audit copy.
      for var LIdx := 0 to High(LSnap) do
        if LSnap[LIdx].Request.RequestId = 'r-c05' then
          LSnap[LIdx].Request.Options[0].OptionLabel := 'EXPORT-HACK';
      LAgain := LSvc.ObservationsSnapshot;
      LFound := False;
      for var LIdx2 := 0 to High(LAgain) do
        if LAgain[LIdx2].Request.RequestId = 'r-c05' then
        begin
          LFound := LAgain[LIdx2].Request.Options[0].OptionLabel = 'Approve';
          Break;
        end;
      AChecker.Check('C06', 'mutating an exported snapshot cannot rewrite history (R1-03)',
        LFound, 'export mutation leaked into service history');

      // C07 / R1-04: content contradiction vs primitive-tag divergence.
      LProv.ScriptResponse('q-c07a', 'choice', '{"a":1}', 'application/json');
      LSvc.Submit(Req('r-c07a1', 'q-c07a', 'obj-c07', 'v1', LCtx));
      LProv.ScriptResponse('q-c07a', 'choice', '{"a":2}', 'application/json');
      LSvc.Submit(Req('r-c07a2', 'q-c07a', 'obj-c07', 'v1', LCtx));
      LProv.ScriptResponse('q-c07b', 'choice', '{"b":1}', 'application/json');
      LSvc.Submit(Req('r-c07b1', 'q-c07b', 'obj-c07', 'v1', LCtx));
      LProv.ScriptResponse('q-c07b', 'score', '{"b":0.9}', 'application/json');
      LSvc.Submit(Req('r-c07b2', 'q-c07b', 'obj-c07', 'v1', LCtx));

      LSet := LSvc.ObservationsSnapshot;

      // R7-A3: a payload difference alone is NOT a content contradiction. The
      // established boundary (R3-B) is "no comparer => unknown", so the case
      // that claims a content contradiction must supply an explicit comparison
      // contract. Core is not taught to guess at JSON.
      LReport := TDbJudgeContradictionDetector.Detect(LSet);
      AChecker.Check('C07-a', 'no comparer: same-tag payload difference stays unknown (R1-04)',
        (LReport.ContentContradictionCount = 0) and
        (LReport.UnknownComparisonCount > 0),
        'content=' + IntToStr(LReport.ContentContradictionCount) +
        ' unknown=' + IntToStr(LReport.UnknownComparisonCount));

      // R7-A3: with a declared comparer the SAME set yields one content
      // contradiction (choice {"a":1} vs {"a":2}) plus one tag divergence
      // (choice vs score). The two are separate claims and are never merged.
      // The comparer is the explicit product-side contract: any payload
      // difference inside one primitive tag is an opposing conclusion.
      LAnyDifference := function(const ATag, APayloadA, APayloadB: string): TDbJudgePayloadComparison
        begin
          if APayloadA <> APayloadB then
            Result := pcOppositeConclusion
          else
            Result := pcSameConclusion;
        end;
      LReport := TDbJudgeContradictionDetector.Detect(LSet, LAnyDifference);
      AChecker.Check('C07-a', 'declared comparer: same tag + opposite payload = content contradiction (R1-04)',
        (LReport.ContentContradictionCount = 1) and
        (LReport.PrimitiveTagDivergenceCount = 1),
        Format('content=%d divergence=%d',
          [LReport.ContentContradictionCount, LReport.PrimitiveTagDivergenceCount]));

      LPaths := TDbJudgeHumanPaths.FromContradictions(LReport);
      AChecker.Check('C07-b', 'both claim kinds escalate as separate human paths (R1-04)',
        (LPaths.Count = 2) and
        (Pos('content contradiction', LPaths.Paths[0].Message) > 0) and
        (Pos('NOT asserted contradictory', LPaths.Paths[1].Message) > 0) and
        (Length(LPaths.Paths[0].EvidenceRefs) > 0) and
        (Length(LPaths.Paths[1].EvidenceRefs) > 0),
        'paths=' + LPaths.KindsText);

      // C08 / R1-05: upstream block propagates, independent branch continues.
      SetLength(LNodes, 3);
      LNodes[0] := TDbJudgePlanNode.Create('n-a', 'A', nil, ['m-missing']);
      LNodes[1] := TDbJudgePlanNode.Create('n-b', 'B', ['n-a'], nil);
      LNodes[2] := TDbJudgePlanNode.Create('n-c', 'C', nil, nil);
      LPlan := TDbJudgePlanner.BuildPlan(LNodes, nil);
      LStepA := Default(TDbJudgePlanStep);
      LStepB := Default(TDbJudgePlanStep);
      LStepC := Default(TDbJudgePlanStep);
      for var LStep in LPlan.Steps do
      begin
        if LStep.NodeId = 'n-a' then
          LStepA := LStep
        else if LStep.NodeId = 'n-b' then
          LStepB := LStep
        else if LStep.NodeId = 'n-c' then
          LStepC := LStep;
      end;
      AChecker.Check('C08-a', 'missing material blocks its own step',
        LStepA.Blocked and (LStepA.BlockedReason = 'missing-materials:1'),
        LStepA.BlockedReason);
      AChecker.Check('C08-b', 'upstream block propagates to dependents (R1-05)',
        LStepB.Blocked and (LStepB.BlockedReason = 'upstream-blocked:n-a'),
        LStepB.BlockedReason);
      AChecker.Check('C08-c', 'independent branch stays ready (no global stop)',
        (not LStepC.Blocked) and (LStepC.BlockedReason = ''), LStepC.BlockedReason);

      // C09 / R1-06: provider cancel is a lifecycle outcome, not a fault.
      LProv.ScriptFailure('q-c09', jsCancelled, 'user-cancel');
      LObs := LSvc.Submit(Req('r-c09', 'q-c09', 'obj-c09', 'v1', LCtx));
      LPaths := TDbJudgeHumanPaths.FromObservation(LObs);
      AChecker.Check('C09', 'provider cancel routes to cancelled path (R1-06)',
        (LPaths.Count = 1) and (LPaths.Paths[0].Kind = hpCancelledOrSuperseded),
        'paths=' + LPaths.KindsText);

      // C10 / R1-07: a provider callback that re-enters the service during
      // Cancel must not deadlock - the provider call runs outside the lock.
      LProv.OnCancel := procedure(const ARequestId: string)
        begin
          LSvc.WasCancelled(ARequestId);   // re-enters the service lock
        end;
      LEvent := TEvent.Create(nil, True, False, '');
      LThread := TThread.CreateAnonymousThread(
        procedure
        begin
          LSvc.Cancel('r-c10');
          LEvent.SetEvent;
        end);
      LThread.FreeOnTerminate := True;
      LThread.Start;
      LSignaled := LEvent.WaitFor(5000) = wrSignaled;
      if LSignaled then
        LEvent.Free;
      LProv.OnCancel := nil;
      AChecker.Check('C10', 'cancel calls the provider outside the service lock (R1-07)',
        LSignaled, 'watchdog timeout: cancel deadlocked on the service lock');

      // C11 / R1-08: every *Utc field is true UTC.
      LProv.ScriptResponse('q-c11', 'choice', '{"a":1}', 'application/json');
      LObs := LSvc.Submit(Req('r-c11', 'q-c11', 'obj-c11', 'v1', LCtx));
      LDiffMin := Abs(MinutesBetween(TTimeZone.Local.ToUniversalTime(Now),
        LObs.RecordedAtUtc));
      AChecker.Check('C11-a', 'RecordedAtUtc is true UTC (R1-08)',
        LDiffMin <= 2, 'drift=' + IntToStr(LDiffMin) + ' min');
      LDiffMin := Abs(MinutesBetween(TTimeZone.Local.ToUniversalTime(Now),
        LObs.Request.RequestedAtUtc));
      AChecker.Check('C11-b', 'RequestedAtUtc is true UTC (R1-08)',
        LDiffMin <= 2, 'drift=' + IntToStr(LDiffMin) + ' min');
      LDiffMin := Abs(MinutesBetween(TTimeZone.Local.ToUniversalTime(Now),
        LObs.Result.CapturedAtUtc));
      AChecker.Check('C11-c', 'CapturedAtUtc is true UTC (R1-08)',
        LDiffMin <= 2, 'drift=' + IntToStr(LDiffMin) + ' min');
    finally
      LProv := nil;
    end;
  finally
    LSvc.Free;
  end;

  // C12 / R1-08 + R1-03: concurrent submits cannot collide on audit identity.
  LSvc2 := TDbJudgeService.Create;
  try
    LProv2 := TDbSimulatedJudgeProvider.Create('sim-c12', 'm-c12', 'mv-c12');
    try
      LSvc2.RegisterProvider(LProv2);
      LProv2.ScriptResponse('q-c12', 'choice', '{}', 'application/json');
      LCount := 120;
      LE1 := TEvent.Create(nil, True, False, '');
      LE2 := TEvent.Create(nil, True, False, '');
      LThread := TThread.CreateAnonymousThread(
        procedure
        begin
          for var LIdx := 1 to LCount do
            LSvc2.Submit(Req('r-c12-a-' + IntToStr(LIdx), 'q-c12',
              'obj-c12', 'v1', Ctx('c-c12', 't-c12', 'obj-c12', 'scope-c12', 'alice')));
          LE1.SetEvent;
        end);
      LThread.FreeOnTerminate := True;
      LThread.Start;
      LThread := TThread.CreateAnonymousThread(
        procedure
        begin
          for var LIdx := 1 to LCount do
            LSvc2.Submit(Req('r-c12-b-' + IntToStr(LIdx), 'q-c12',
              'obj-c12', 'v1', Ctx('c-c12', 't-c12', 'obj-c12', 'scope-c12', 'alice')));
          LE2.SetEvent;
        end);
      LThread.FreeOnTerminate := True;
      LThread.Start;
      LSignaled := (LE1.WaitFor(30000) = wrSignaled) and
                   (LE2.WaitFor(30000) = wrSignaled);
      LSnap := LSvc2.ObservationsSnapshot;
      LIds := TStringList.Create;
      try
        LIds.Sorted := True;
        LIds.Duplicates := dupIgnore;
        for var LItem in LSnap do
          LIds.Add(LItem.ObservationId);
        AChecker.Check('C12', 'concurrent submits keep observation ids unique',
          LSignaled and (Length(LSnap) = 2 * LCount) and (LIds.Count = 2 * LCount),
          Format('signaled=%s n=%d unique=%d',
            [BoolToStr(LSignaled, True), Length(LSnap), LIds.Count]));
      finally
        LIds.Free;
        LE1.Free;
        LE2.Free;
      end;
    finally
      LProv2 := nil;
    end;
  finally
    LSvc2.Free;
  end;

  // Static discipline checks: they guard the fixes from being undone by a
  // later edit that no runtime case would notice.
  var LTypesSrc := StaticUnitSource('DeepBase.Judge.Types');
  AChecker.Check('STAT-1', 'no local-clock assignment in judge types (R1-08)',
    (Pos(':= Now;', LTypesSrc) = 0) and (Pos('ToUniversalTime', LTypesSrc) > 0),
    'local Now assigned to a *Utc field');

  var LSvcSrc := StripDelphiComments(StaticUnitSource('DeepBase.Judge.Service'));
  AChecker.Check('STAT-2', 'service decides no authorization (R1-09)',
    (Pos('IDbJudgeDomainGate', LSvcSrc) = 0) and
    (Pos('TEhaiAuthorityBasis', LSvcSrc) = 0) and
    (Pos('AuthorizeAdoption', LSvcSrc) = 0),
    'authorization decision token found in service code');

  // R4-G / R3-D: Core must carry no concrete domain gate at all. The
  // reference authorization policy moved to this test fixture, so any
  // reappearance of a gate CLASS, or of Covers / IsValidAt, means Core has
  // silently become an authorizer again.
  var LOrchSrc := StripDelphiComments(StaticUnitSource('DeepBase.Judge.Orchestration'));
  AChecker.Check('STAT-4', 'Core contains no concrete domain gate and evaluates no authority (R4-G)',
    (Pos('TDbJudgeDomainGate = class', LOrchSrc) = 0) and
    (Pos('.Covers(', LOrchSrc) = 0) and (Pos('.IsValidAt(', LOrchSrc) = 0) and
    (Pos('IDbJudgeDomainGate = interface', LOrchSrc) > 0),
    'concrete gate or authority evaluation found in Core');

  // Calibration: the stripper must drop prose and keep code, otherwise
  // STAT-2 could pass for the wrong reason.
  var LProbeSrc := StripDelphiComments(
    'unit X; // IDbJudgeDomainGate in a line comment' + #13#10 +
    '{ IDbJudgeDomainGate in a brace comment }' + #13#10 +
    'begin TEhaiAuthorityBasis end;');
  AChecker.Check('STAT-2b', 'comment stripper ignores prose, keeps code',
    (Pos('IDbJudgeDomainGate', LProbeSrc) = 0) and
    (Pos('TEhaiAuthorityBasis', LProbeSrc) > 0),
    'stripper calibration failed');

  LParsed := 0;
  for var LUnit in ['DeepBase.Judge.Types', 'DeepBase.Judge.Provider',
    'DeepBase.Judge.Service', 'DeepBase.Judge.Orchestration'] do
  begin
    var LSrc := StaticUnitSource(LUnit);
    if (Pos('TJSON', LSrc) > 0) or (Pos('System.JSON', LSrc) > 0) then
      Inc(LParsed);
  end;
  AChecker.Check('STAT-3', 'raw payload is never parsed by Core (R-04)',
    LParsed = 0, 'JSON parsing token found in ' + IntToStr(LParsed) + ' unit(s)');
end;

{ ------------------------------------------------------------------ }
{ R2 counter-examples (work order §9 / E01..E13)                      }
{ ------------------------------------------------------------------ }

/// A provider that can mutate what it receives, swap itself out mid-flight
/// and observe its own final release. TInterfacedObject keeps the object
/// alive while a local interface reference exists, so the release ordering
/// is deterministic inside the test.

{ ------------------------------------------------------------------ }

{ ------------------------------------------------------------------ }

{ ------------------------------------------------------------------ }
{ Main                                                               }
{ ------------------------------------------------------------------ }

var
  LChecker: TChecker;
  LArg: string;
  LStartedAt, LEndedAt: string;
  LOutFile: string;
begin
  LStartedAt := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
  Writeln('HB.JudgeProbe - WP1 non-visual acceptance probe (V-1..V-7 + orchestration)');
  Writeln('start: ' + LStartedAt);
  LArg := ParamStr(1);
  if LArg <> '' then
    GCoreDir := LArg
  else
    GCoreDir := ExtractFilePath(ParamStr(0)) + '..\..\..\Core';
  GCoreDir := ExpandFileName(GCoreDir);

  LArg := ParamStr(2);
  if LArg <> '' then
    GOutDir := LArg
  else
    GOutDir := ExtractFilePath(ParamStr(0)) + 'out';
  GOutDir := ExpandFileName(GOutDir);
  ForceDirectories(GOutDir);

  Writeln('core dir: ' + GCoreDir);
  Writeln('out  dir: ' + GOutDir);

  LChecker := TChecker.Create;
  try
    TestV1(LChecker);
    TestV2(LChecker);
    TestV3(LChecker);
    TestV4(LChecker);
    TestV5(LChecker);
    TestV6(LChecker);
    TestV7(LChecker);
    TestOrchestration(LChecker);
    TestRegressions(LChecker);
    TestR2(LChecker);
    TestR3(LChecker);
    TestR4(LChecker);

    LEndedAt := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
    LChecker.Section('Summary');
    LChecker.Note('start: ' + LStartedAt);
    LChecker.Note('end  : ' + LEndedAt);
    LChecker.Emit(Format('TOTAL=%d FAIL=%d', [LChecker.Total, LChecker.Failed]));
    LOutFile := IncludeTrailingPathDelimiter(GOutDir) +
      Format('HB.JudgeProbe-%s.txt', [FormatDateTime('yyyymmdd-hhnnss', Now)]);
    LChecker.FlushToFile(LOutFile);
    Writeln('log: ' + LOutFile);
    if LChecker.Failed = 0 then
      Writeln('RESULT: PASS')
    else
      Writeln('RESULT: FAIL');
    ExitCode := LChecker.Failed;   // 0 iff every check passed
  finally
    LChecker.Free;
  end;
end.

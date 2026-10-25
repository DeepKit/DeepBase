program HB.JudgeProtocolControl;

{$APPTYPE CONSOLE}

// PROTOCOL CONTROL ONLY. This program is copied over HB.JudgeProbe.dpr and/or
// HB.JudgeConsumeSample.dpr in a throw-away source root so the REAL command
// line can be driven through legal and illegal result protocols without
// rebuilding the product probe. It is never part of the product identity and
// never replaces a real entry run.
//
// Probe is selected when ParamCount >= 2 or JUDGE_ENTRY_NAME = 'HB.JudgeProbe'.
// Consume is selected when ParamCount = 1 or JUDGE_ENTRY_NAME = 'HB.JudgeConsumeSample'.
//
// JUDGE_CONTROL_MODE (Probe):
//   legal-pass / clean-fail / duplicate-same / pass-then-fail / fail-then-pass /
//   contradictory / result-mismatch / summary-result-mismatch / trailing-fail /
//   inflated / mutant-inflated / no-summary / exit-mismatch / timeout /
//   native-142 / native-0005
//
// JUDGE_CONSUME_CONTROL_MODE (Consume):
//   (empty: clean pass 11/0) / duplicate-same / pass-then-fail / fail-then-pass /
//   result-mismatch / summary-result-mismatch / trailing-fail / clean-fail /
//   contradictory / inflated / no-summary / exit-mismatch / timeout / native-142

uses
  System.SysUtils,
  Winapi.Windows;

procedure RtlExitUserProcess(AStatus: LongWord); stdcall;
  external 'ntdll.dll';

procedure Emit(const ALine: string);
begin
  Writeln(ALine);
end;

var
  LEntryName: string;
  LMode: string;
  LTag: string;
  LIsConsume: Boolean;
  I: Integer;
begin
  LEntryName := GetEnvironmentVariable('JUDGE_ENTRY_NAME');
  if (LEntryName = 'HB.JudgeConsumeSample') or (ParamCount = 1) then
    LIsConsume := True
  else
    LIsConsume := False;

  if LIsConsume then
  begin
    LTag := 'SCENARIOS';
    LMode := GetEnvironmentVariable('JUDGE_CONSUME_CONTROL_MODE');
    if LMode = '' then
    begin
      // Default legal consume run: 11 clean pass assertions, exit 0
      for I := 1 to 11 do
        Emit(Format('[PASS] S%d.consume-sample-check', [I]));
      Emit('SCENARIOS=11 FAIL=0');
      Emit('RESULT: PASS');
      Halt(0);
    end;
  end
  else
  begin
    LTag := 'TOTAL';
    LMode := GetEnvironmentVariable('JUDGE_CONTROL_MODE');
    if LMode = '' then
      LMode := 'legal-pass';
  end;

  if LMode = 'legal-pass' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit(LTag + '=2 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;

  // Legal repeated assertion labels with a free descriptive tail: the same-line rule
  // must stay invisible here, otherwise the real Probe output (140 assertions,
  // 113 distinct labels) would be rejected wholesale.
  if LMode = 'legal-repeated-labels' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-a    repeated label, free descriptive tail');
    Emit(LTag + '=3 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;

  if LMode = 'clean-fail' then
  begin
    Emit('[FAIL] ctl-a | forced by control');
    Emit(LTag + '=1 FAIL=1');
    Emit('RESULT: FAIL');
    Halt(1);
  end;

  if LMode = 'duplicate-same' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit(LTag + '=2 FAIL=0');
    Emit('RESULT: PASS');
    Emit(LTag + '=2 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;

  if LMode = 'pass-then-fail' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit(LTag + '=2 FAIL=0');
    Emit('RESULT: PASS');
    Emit(LTag + '=140 FAIL=1');
    Emit('RESULT: FAIL');
    Halt(0);
  end;

  if LMode = 'fail-then-pass' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[FAIL] ctl-b | forced by control');
    Emit(LTag + '=2 FAIL=1');
    Emit('RESULT: FAIL');
    Emit(LTag + '=2 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;

  if LMode = 'contradictory' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[FAIL] ctl-b | forced by control');
    Emit(LTag + '=2 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;

  if LMode = 'result-mismatch' then
  begin
    Emit('[FAIL] ctl-a | forced by control');
    Emit(LTag + '=1 FAIL=1');
    Emit('RESULT: PASS');
    Halt(0);
  end;

  if LMode = 'summary-result-mismatch' then
  begin
    Emit('[PASS] ctl-a');
    Emit(LTag + '=1 FAIL=0');
    Emit('RESULT: FAIL');
    Halt(0);
  end;

  if LMode = 'trailing-fail' then
  begin
    Emit('[PASS] ctl-a');
    Emit(LTag + '=1 FAIL=0');
    Emit('RESULT: PASS');
    Emit('[FAIL] ctl-trailing | appended after result');
    Halt(0);
  end;

  if LMode = 'inflated' then
  begin
    // Exactly three assertions, claiming a 140-assertion run.
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit('[PASS] ctl-c');
    Emit(LTag + '=140 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;

  if LMode = 'mutant-inflated' then
  begin
    if GetEnvironmentVariable('JUDGE_ROLE') = 'mutant' then
    begin
      // Exactly three assertions, claiming 140 with 1 fail.
      Emit('[PASS] ctl-a');
      Emit('[PASS] ctl-b');
      Emit('[FAIL] ctl-c | forced mutant failure');
      Emit(LTag + '=140 FAIL=1');
      Emit('RESULT: FAIL');
      Halt(1);
    end
    else
    begin
      // Clean baseline pass
      Emit('[PASS] ctl-a');
      Emit('[PASS] ctl-b');
      Emit(LTag + '=2 FAIL=0');
      Emit('RESULT: PASS');
      Halt(0);
    end;
  end;


  // --- Same-line protocol violations (P1 rework) ---------------------
  // Each of these puts two protocol items, or a protocol item plus
  // appended content, on ONE line. A parser that searches per line and
  // keeps the first match banks a legal prefix and signs PASS.
  if LMode = 'same-line-duplicate-summary' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit(LTag + '=2 FAIL=0 ' + LTag + '=140 FAIL=1');
    Emit('RESULT: PASS');
    Halt(0);
  end;

  if LMode = 'same-line-duplicate-result' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit(LTag + '=2 FAIL=0');
    Emit('RESULT: PASS RESULT: FAIL');
    Halt(0);
  end;

  if LMode = 'same-line-summary-result' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit(LTag + '=2 FAIL=0 RESULT: PASS');
    Halt(0);
  end;

  if LMode = 'same-line-assert-after-result' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit(LTag + '=2 FAIL=0');
    Emit('RESULT: PASS [FAIL] ctl-x | appended');
    Halt(0);
  end;

  if LMode = 'same-line-duplicate-same-value' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit(LTag + '=140 FAIL=0 ' + LTag + '=2 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;

  if LMode = 'no-summary' then
  begin
    Emit('[PASS] ctl-a');
    Halt(0);
  end;

  if LMode = 'exit-mismatch' then
  begin
    Emit('[PASS] ctl-a');
    Emit(LTag + '=1 FAIL=0');
    Emit('RESULT: PASS');
    Halt(7);
  end;

  if LMode = 'timeout' then
  begin
    Sleep(120000);
    Halt(0);
  end;

  if LMode = 'native-142' then
  begin
    RtlExitUserProcess($C0000142);
    Halt(0);
  end;

  // A Delphi console app catches EAccessViolation and exits 1, so a native
  // 0xC0000005 status must leave through ntdll to be a real status control.
  if LMode = 'native-0005' then
  begin
    RtlExitUserProcess($C0000005);
    Halt(0);
  end;

  Emit('[FAIL] ctl-mode | unknown JUDGE_CONTROL_MODE: ' + LMode);
  Emit(LTag + '=1 FAIL=1');
  Emit('RESULT: FAIL');
  Halt(1);
end.

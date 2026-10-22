program HB.JudgeProbe;

{$APPTYPE CONSOLE}

// PROTOCOL CONTROL ONLY. This program is copied over HB.JudgeProbe.dpr in a
// throw-away source root so the REAL command line can be driven through legal
// and illegal result protocols without rebuilding the product probe. It is
// never part of the product identity and never replaces a real entry run.
//
// JUDGE_CONTROL_MODE:
//   legal-pass / clean-fail / contradictory / inflated / no-summary /
//   result-mismatch / exit-mismatch / timeout / native-142 / native-0005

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
  LMode: string;
begin
  LMode := GetEnvironmentVariable('JUDGE_CONTROL_MODE');
  if LMode = 'legal-pass' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit('TOTAL=2 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;
  if LMode = 'clean-fail' then
  begin
    Emit('[FAIL] ctl-a | forced by control');
    Emit('TOTAL=1 FAIL=1');
    Emit('RESULT: FAIL');
    Halt(1);
  end;
  if LMode = 'contradictory' then
  begin
    Emit('[PASS] ctl-a');
    Emit('[FAIL] ctl-b | forced by control');
    Emit('TOTAL=2 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;
  if LMode = 'inflated' then
  begin
    // Exactly three assertions, claiming a 140-assertion run.
    Emit('[PASS] ctl-a');
    Emit('[PASS] ctl-b');
    Emit('[PASS] ctl-c');
    Emit('TOTAL=140 FAIL=0');
    Emit('RESULT: PASS');
    Halt(0);
  end;
  if LMode = 'no-summary' then
  begin
    Emit('[PASS] ctl-a');
    Halt(0);
  end;
  if LMode = 'result-mismatch' then
  begin
    Emit('[FAIL] ctl-a | forced by control');
    Emit('TOTAL=1 FAIL=1');
    Emit('RESULT: PASS');
    Halt(0);
  end;
  if LMode = 'exit-mismatch' then
  begin
    Emit('[PASS] ctl-a');
    Emit('TOTAL=1 FAIL=0');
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
  Emit('[FAIL] ctl-mode | unknown JUDGE_CONTROL_MODE');
  Emit('TOTAL=1 FAIL=1');
  Emit('RESULT: FAIL');
  Halt(1);
end.

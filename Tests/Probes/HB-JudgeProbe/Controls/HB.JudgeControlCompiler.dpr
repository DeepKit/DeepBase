program HB.JudgeControlCompiler;

{$APPTYPE CONSOLE}

// PROTOCOL CONTROL ONLY. A stand-in toolchain for the build-stage controls;
// it never produces an executable and must not be used for a real entry.
//
// JUDGE_CONTROL_BUILD_MODE:
//   fail     -> exit 3 (ordinary build failure)
//   timeout  -> hang (the entry must bound it)
//   native   -> leave through RtlExitUserProcess(0xC0000142)
//   noexe    -> exit 0 while producing no exe

uses
  System.SysUtils,
  Winapi.Windows;

procedure RtlExitUserProcess(AStatus: LongWord); stdcall;
  external 'ntdll.dll';

var
  LMode: string;
begin
  LMode := GetEnvironmentVariable('JUDGE_CONTROL_BUILD_MODE');
  if LMode = 'fail' then
    Halt(3);
  if LMode = 'timeout' then
  begin
    Sleep(120000);
    Halt(0);
  end;
  if LMode = 'native' then
  begin
    RtlExitUserProcess($C0000142);
    Halt(0);
  end;
  if LMode = 'noexe' then
    Halt(0);
  Halt(2);
end.

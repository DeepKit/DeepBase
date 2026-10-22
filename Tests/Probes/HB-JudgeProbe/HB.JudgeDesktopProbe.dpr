program HB.JudgeDesktopProbe;

{$APPTYPE GUI}

// GUI-linked on purpose: a console child can inherit output handles but the
// process station/desktop choice is what R14-C must prove. The probe asks the
// OS which station/desktop THIS process is attached to, so a requested value
// is never echoed back as if it were a readback.
//
// JUDGE_DESKTOP_PROBE_MODE exists only for negative controls:
//   query-fail  -> exit 1 without a file (query failure)
//   none-values -> write the "None<TAB>None" shaped non-answer
//   empty       -> write an empty file
//   wrong       -> write two valid names that are NOT the requested desktop
// The default mode is the only real readback.

uses
  System.SysUtils,
  System.Classes,
  Winapi.Windows,
  Vcl.Forms;

function ObjName(AObj: THandle): string;
var
  LBuf: array[0..255] of Char;
  LNeed: DWORD;
begin
  Result := '';
  LNeed := 0;
  if GetUserObjectInformation(AObj, UOI_NAME, @LBuf, SizeOf(LBuf), LNeed) then
    Result := LBuf;
end;

var
  LText, LMode, LOutFile: string;
  LFile: TFileStream;
  LBytes: TBytes;
begin
  Application.Initialize;
  LMode := GetEnvironmentVariable('JUDGE_DESKTOP_PROBE_MODE');
  if ParamStr(1) = '' then
    Halt(2);
  LOutFile := ParamStr(1);
  if LMode = 'query-fail' then
    Halt(1);
  if LMode = 'none-values' then
    LText := 'None'#9'None'
  else if LMode = 'empty' then
    LText := ''
  else if LMode = 'wrong' then
    LText := 'WinSta0'#9'NotTheRequestedDesktop'
  else
    LText := ObjName(GetProcessWindowStation) + #9 +
      ObjName(GetThreadDesktop(GetCurrentThreadId));
  LFile := TFileStream.Create(LOutFile, fmCreate);
  try
    LBytes := TEncoding.UTF8.GetBytes(LText + sLineBreak);
    if Length(LBytes) > 0 then
      LFile.WriteBuffer(LBytes[0], Length(LBytes));
  finally
    LFile.Free;
  end;
  Halt(0);
end.

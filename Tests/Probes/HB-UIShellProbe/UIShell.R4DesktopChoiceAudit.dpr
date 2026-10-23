program UIShellR4DesktopChoiceAudit;
{$APPTYPE CONSOLE}

{
  R4-G / §17.6 桌面选择控制夹具：证明子 GUI 进程运行在哪一块桌面，是由一个"真的被
  投递并被读回"的操作系统字段（STARTUPINFOW.lpDesktop）决定的，用来替换一个静默不生效、
  只自报属性的 Python STARTUPINFO 写法。子进程用自己的 exe 再唤起自身（child 模式），
  父进程只认子进程向 OS 读回的桌面名，绝不把"请求字符串"当作证据。

  四类结果各自独立成行、绝不折叠：进程派生失败(带 win32 错误码) / 子进程非零退出 /
  子进程超时(timed_out=true) / 断言失败。保留首个失败；零观测的运行最多重试一次，
  且重试必须打印 RETRY-ATTEMPTED（审计禁止把零观测的 AV 粉饰成通过）。
}

uses
  Winapi.Windows, System.SysUtils, System.IOUtils;

const
  UOI_NAME_LOCAL = 2;              // USEROBJECTFLAGS: 名称字段
  CHILD_TIMEOUT_MS = 15000;        // WaitForSingleObject 的显式超时
  DESK_DEFAULT = 'winsta0\Default';
  DESK_NONEXIST = 'winsta0\R4NonexistentDesktop';

type
  TOutcome = (otSpawnFail, otTimeout, otNonzeroExit, otZeroOutput, otOk);

var
  Total, Failed: Integer;
  // 最近一次成功读回的子进程证据（父进程从中取断言）
  gChildDesk, gChildStation, gChildWinOk, gChildWinErr: string;

procedure Check(const AId: string; AOk: Boolean; const ADetail: string);
begin
  Inc(Total);
  if not AOk then
    Inc(Failed);
  if AOk then
    Write('[PASS] ')
  else
    Write('[FAIL] ');
  Writeln(AId, ' | ', ADetail);
  Flush(Output);
end;

// 向 OS 读回当前线程所在桌面名（不猜、不信请求字符串）。
function ReadbackDesktop(out AName: string): Boolean;
var
  h: HWINSTA;
  buf: array[0..255] of WideChar;
  need: Cardinal;
begin
  AName := '';
  Result := False;
  // GetThreadDesktop 要的是线程 ID，不是 GetCurrentThread 的伪句柄；传句柄会静默失败。
  h := GetThreadDesktop(GetCurrentThreadId);
  if h = 0 then
    Exit;
  need := 0;
  FillChar(buf, SizeOf(buf), 0);
  if not GetUserObjectInformationW(h, UOI_NAME_LOCAL, @buf, SizeOf(buf), need) then
    Exit;
  AName := string(PWideChar(@buf));
  Result := AName <> '';
end;

function ReadbackStation(out AName: string): Boolean;
var
  h: HWINSTA;
  buf: array[0..255] of WideChar;
  need: Cardinal;
begin
  AName := '';
  Result := False;
  h := GetProcessWindowStation;
  if h = 0 then
    Exit;
  need := 0;
  FillChar(buf, SizeOf(buf), 0);
  if not GetUserObjectInformationW(h, UOI_NAME_LOCAL, @buf, SizeOf(buf), need) then
    Exit;
  AName := string(PWideChar(@buf));
  Result := AName <> '';
end;

// D02：子进程在目标桌面上创建一个隐藏窗口并尝试显示，报告成功/失败与最后错误码，
// 让"无法呈现的桌面"作为证据被看见，而不是静默崩溃。
procedure ChildTryWindow(out AOk: Boolean; out AErr: Cardinal);
var
  wc: TWndClass;
  hWin: HWND;
  hMod: HMODULE;
begin
  AOk := False;
  AErr := 0;
  hMod := GetModuleHandle(nil);
  FillChar(wc, SizeOf(wc), 0);
  wc.lpfnWndProc := @DefWindowProc;
  wc.hInstance := hMod;
  wc.lpszClassName := 'R4ProbeWndClass';
  if RegisterClass(wc) = 0 then
  begin
    AErr := GetLastError;
    Exit;
  end;
  hWin := CreateWindowEx(0, 'R4ProbeWndClass', 'probe', WS_POPUP, 0, 0, 40, 40,
    GetDesktopWindow, 0, hMod, nil);
  if hWin = 0 then
  begin
    AErr := GetLastError;
    UnregisterClass('R4ProbeWndClass', hMod);
    Exit;
  end;
  ShowWindow(hWin, SW_SHOW);
  AOk := IsWindow(hWin);
  if not AOk then
    AErr := GetLastError;
  DestroyWindow(hWin);
  UnregisterClass('R4ProbeWndClass', hMod);
end;

procedure ChildRun;
var
  desk, station: string;
  ok: Boolean;
  werr: Cardinal;
begin
  Writeln('CHILD_PID=', GetCurrentProcessId);
  if ReadbackDesktop(desk) then
    Writeln('CHILD_DESKTOP=', desk)
  else
    Writeln('CHILD_DESKTOP=');
  if ReadbackStation(station) then
    Writeln('CHILD_STATION=', station)
  else
    Writeln('CHILD_STATION=');
  ChildTryWindow(ok, werr);
  if ok then
    Writeln('CHILD_WINDOW_OK=true')
  else
    Writeln('CHILD_WINDOW_OK=false');
  Writeln('CHILD_WINDOW_ERR=', werr);
  Flush(Output);
  ExitCode := 0;   // 子进程是证据发射器，正常退出码 0（呈现失败由上面的行反映）
end;

// 用 STARTUPINFOW.lpDesktop 指定桌面再唤起自身；返回是否派生成功，失败时带 win32 错误码。
function StartChild(const ADesktop, AOutFile: string; out AProc: THandle;
  out AErr: Cardinal): Boolean;
var
  si: TStartupInfo;
  pi: TProcessInformation;
  sa: TSecurityAttributes;
  hFile: THandle;
  cmd: string;
  pCmd: PWideChar;
  ok: LongBool;
begin
  AProc := 0;
  AErr := 0;
  Result := False;
  sa.nLength := SizeOf(sa);
  sa.lpSecurityDescriptor := nil;
  sa.bInheritHandle := True;
  hFile := CreateFileW(PWideChar(AOutFile), GENERIC_WRITE, FILE_SHARE_READ or FILE_SHARE_WRITE,
    @sa, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
  cmd := '"' + ParamStr(0) + '" child';
  GetMem(pCmd, (Length(cmd) + 1) * SizeOf(WideChar));
  try
    StringToWideChar(cmd, pCmd, Length(cmd) + 1);
    FillChar(si, SizeOf(si), 0);
    si.cb := SizeOf(si);
    si.lpDesktop := PWideChar(ADesktop);           // 真正的 OS 字段（非 Python 属性）
    si.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
    si.wShowWindow := SW_HIDE;
    si.hStdInput := GetStdHandle(STD_INPUT_HANDLE);
    si.hStdOutput := hFile;
    si.hStdError := hFile;
    ok := CreateProcessW(nil, pCmd, nil, nil, True, 0, nil, nil, si, pi);
    AErr := GetLastError;
    if hFile <> INVALID_HANDLE_VALUE then
      CloseHandle(hFile);
    if ok then
    begin
      CloseHandle(pi.hThread);
      AProc := pi.hProcess;
      Result := True;
    end;
  finally
    FreeMem(pCmd);
  end;
end;

procedure ExtractValue(const AText, AKey: string; out AVal: string);
var
  p, e: Integer;
begin
  AVal := '';
  p := Pos(AKey + '=', AText);
  if p = 0 then
    Exit;
  Inc(p, Length(AKey) + 1);
  e := p;
  while (e <= Length(AText)) and (AText[e] <> #13) and (AText[e] <> #10) do
    Inc(e);
  AVal := Copy(AText, p, e - p);
end;

// 派生并等待一次，按四类结果分别归类；成功读回时填充 gChild* 证据。
function AttemptDesktop(const ADesktop, AOutFile: string; out AW32: Cardinal;
  out AExit: Cardinal): TOutcome;
var
  hProc: THandle;
  wr: Cardinal;
  txt: string;
  spawned: Boolean;
  attempt: Integer;
begin
  AW32 := 0;
  AExit := 0;
  gChildDesk := '';
  gChildStation := '';
  gChildWinOk := '';
  gChildWinErr := '';
  spawned := StartChild(ADesktop, AOutFile, hProc, AW32);
  if not spawned then
    Exit(otSpawnFail);
  wr := WaitForSingleObject(hProc, CHILD_TIMEOUT_MS);
  if wr = WAIT_TIMEOUT then
  begin
    TerminateProcess(hProc, 1);
    CloseHandle(hProc);
    Exit(otTimeout);
  end;
  if wr <> WAIT_OBJECT_0 then
  begin
    AW32 := GetLastError;
    CloseHandle(hProc);
    Exit(otSpawnFail);   // 等待句柄失败：进程未能正常运行，归为派生类失败
  end;
  GetExitCodeProcess(hProc, AExit);
  CloseHandle(hProc);
  if AExit <> 0 then
    Exit(otNonzeroExit);
  txt := '';
  for attempt := 1 to 5 do
  begin
    try
      txt := TFile.ReadAllText(AOutFile);
      Break;
    except
      Sleep(50);
    end;
  end;
  ExtractValue(txt, 'CHILD_DESKTOP', gChildDesk);
  ExtractValue(txt, 'CHILD_STATION', gChildStation);
  ExtractValue(txt, 'CHILD_WINDOW_OK', gChildWinOk);
  ExtractValue(txt, 'CHILD_WINDOW_ERR', gChildWinErr);
  if gChildDesk = '' then
    Exit(otZeroOutput);   // 退出码 0 却没有可读回的观测
  Result := otOk;
end;

function GetOutcomeName(AOutcome: TOutcome): string;
begin
  case AOutcome of
    otSpawnFail:   Result := 'process-spawn-failure';
    otTimeout:     Result := 'child-timeout';
    otNonzeroExit: Result := 'child-nonzero-exit';
    otZeroOutput:  Result := 'zero-observation';
  else
    Result := 'ok-readback';
  end;
end;

procedure ParentRun;
var
  baseDir, outOk, outBad: string;
  oc: TOutcome;
  w32, exitc: Cardinal;
  parentDesk, parentStation: string;
  badSize: Int64;
  retryPrinted: Boolean;
begin
  baseDir := ExtractFilePath(ParamStr(0));
  outOk := IncludeTrailingPathDelimiter(baseDir) + 'r4-child-default.txt';
  outBad := IncludeTrailingPathDelimiter(baseDir) + 'r4-child-nonexistent.txt';

  // D00 POSITIVE：请求 Default，只认子进程向 OS 读回的桌面名。
  oc := AttemptDesktop(DESK_DEFAULT, outOk, w32, exitc);
  retryPrinted := False;
  if oc = otZeroOutput then
  begin
    Writeln('RETRY-ATTEMPTED');
    retryPrinted := True;
    oc := AttemptDesktop(DESK_DEFAULT, outOk, w32, exitc);
  end;
  case oc of
    otSpawnFail:    Check('D00', False, 'OUTCOME=process-spawn-failure win32=' + IntToStr(w32));
    otTimeout:      Check('D00', False, 'OUTCOME=child-timeout timed_out=true budget_ms=' + IntToStr(CHILD_TIMEOUT_MS));
    otNonzeroExit:  Check('D00', False, 'OUTCOME=child-nonzero-exit code=' + IntToStr(exitc));
    otZeroOutput:   Check('D00', False, 'OUTCOME=zero-observation' +
                     BoolToStr(retryPrinted, True) + ' after retry; a run with no read-back is never a pass');
    otOk:           Check('D00', SameText(gChildDesk, 'Default'),
                     'OS read-back desktop="' + gChildDesk + '" from child (request string never treated as proof); station="' + gChildStation + '"');
  end;

  // D01 NEGATIVE CONTROL：请求不存在的桌面。不同 Windows 版本在这里表现不同：
  // 有的在 CreateProcessW 直接拒绝，有的接受请求但子进程起不来。负对照只认
  // “拿不到任何子进程证据”（派生失败或子进程非零退出），绝不把超时/零观测算通过。
  oc := AttemptDesktop(DESK_NONEXIST, outBad, w32, exitc);
  badSize := -1;
  if TFile.Exists(outBad) then
    badSize := TFile.GetSize(outBad);
  Check('D01', (oc in [otSpawnFail, otNonzeroExit]) and (badSize = 0) and (gChildDesk = ''),
    'nonexistent desktop yields no usable child; outcome=' + GetOutcomeName(oc) +
    ' win32=' + IntToStr(w32) + ' exit=' + IntToStr(exitc) +
    ' out_bytes=' + IntToStr(badSize) + ' readback="' + gChildDesk + '"');

  // D02：子进程能否在目标桌面创建并显示窗口——作为证据呈现，不能呈现的桌面在此现形。
  if oc <> otOk then
  begin
    // 复用 D00 的成功读回做窗口呈现证据（D01 的桌面本就不该派生出子进程）
    oc := AttemptDesktop(DESK_DEFAULT, outOk, w32, exitc);
  end;
  if oc = otOk then
    Check('D02', SameText(gChildWinOk, 'true'),
      'child reported create+show window on target desktop: ok=' + gChildWinOk + ' lasterr=' + gChildWinErr)
  else
    Check('D02', False, 'OUTCOME=D02-cannot-observe-window; child readback unavailable (' + GetOutcomeName(oc) + ')');

  // D03：父进程用同一套读回记录自身桌面/站点身份，让比较落在同一页。
  parentDesk := '';
  parentStation := '';
  ReadbackDesktop(parentDesk);
  ReadbackStation(parentStation);
  Check('D03', (parentDesk <> '') and (parentStation <> ''),
    'parent identity via the same read-back path: desktop="' + parentDesk + '" station="' + parentStation + '"');
  Writeln('COMPARE child_desktop=' + gChildDesk + ' parent_desktop=' + parentDesk);
end;

begin
  if SameText(ParamStr(1), 'child') then
  begin
    ChildRun;
    Exit;
  end;
  try
    ParentRun;
  except
    on E: Exception do
    begin
      Inc(Total);
      Inc(Failed);
      Writeln('[EXCEPTION] ', E.ClassName, ': ', E.Message);
    end;
  end;
  Writeln('TOTAL=', Total, ' FAIL=', Failed);
  ExitCode := Failed;
end.

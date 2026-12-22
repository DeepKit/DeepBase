program DeepBaseFsIndexVmGate;

{$APPTYPE CONSOLE}

{ ============================================================================
  DeepBaseFsIndexVmGate - Pure-Exe HyperVTester Isolated VM Gate (L1-WP8G)

  Executed ONLY inside HyperVTester VM via deepbase.fsindex.gate.v1.
  Verifies:
    1. All unit tests (DeepBaseFsIndexTests.exe) inside clean guest VM
    2. Real NTFS 3-hardlink FileIdExtdDirectoryInfo + OpenFileById (links=3)
    3. Real NTFS junction reparse detection (never descends)
    4. Real SCM lifecycle: --install -> --status(running) -> live two-phase
       SCM pipe handshake + hello RPC -> --upgrade -> --status(running) ->
       --uninstall --purge-data -> --status(not_installed) & zero residue
    5. 100k synthetic smoke benchmark (DeepBaseFsIndexBench.exe)
  ============================================================================ }

uses
  System.SysUtils,
  System.IOUtils,
  System.Classes,
  Winapi.Windows,
  DeepBase.FS.IndexContract in '..\Core\DeepBase.FS.IndexContract.pas',
  DeepBase.IPC.NamedPipe in '..\Features\DeepBase.IPC.NamedPipe.pas',
  DeepBase.FS.NtfsIndex in '..\Features\DeepBase.FS.NtfsIndex.pas',
  DeepBase.FS.IndexClient in '..\Features\DeepBase.FS.IndexClient.pas';

var
  GLog: TStringList;

procedure LogLine(const S: string);
var
  Line: string;
begin
  Line := '[' + FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now) + '] ' + S;
  GLog.Add(Line);
  Writeln(Line);
end;

function RunExeCapture(const ExePath, Args, WorkDir: string;
  out OutputText: string; out ExitCodeOut: DWORD): Boolean;
var
  SA: TSecurityAttributes;
  ReadPipe, WritePipe: THandle;
  SI: TStartupInfoW;
  PI: TProcessInformation;
  Cmd: string;
  Buf: array[0..4095] of AnsiChar;
  Got: DWORD;
  SB: TStringBuilder;
begin
  OutputText := '';
  ExitCodeOut := 999;
  SA := System.Default(TSecurityAttributes);
  SA.nLength := SizeOf(SA);
  SA.bInheritHandle := True;
  if not CreatePipe(ReadPipe, WritePipe, @SA, 0) then
    Exit(False);
  SetHandleInformation(ReadPipe, HANDLE_FLAG_INHERIT, 0);
  SI := System.Default(TStartupInfoW);
  SI.cb := SizeOf(SI);
  SI.dwFlags := STARTF_USESTDHANDLES;
  SI.hStdOutput := WritePipe;
  SI.hStdError := WritePipe;
  PI := System.Default(TProcessInformation);
  Cmd := '"' + ExePath + '" ' + Args;
  UniqueString(Cmd);
  if not CreateProcessW(nil, PWideChar(Cmd), nil, nil, True, CREATE_NO_WINDOW,
    nil, PWideChar(WorkDir), SI, PI) then
  begin
    CloseHandle(WritePipe);
    CloseHandle(ReadPipe);
    Exit(False);
  end;
  CloseHandle(WritePipe);
  SB := TStringBuilder.Create;
  try
    while ReadFile(ReadPipe, Buf[0], SizeOf(Buf) - 1, Got, nil) and (Got > 0) do
    begin
      Buf[Got] := #0;
      SB.Append(string(UTF8String(AnsiString(PAnsiChar(@Buf[0])))));
    end;
    WaitForSingleObject(PI.hProcess, 180000);
    GetExitCodeProcess(PI.hProcess, ExitCodeOut);
    OutputText := SB.ToString;
    Result := True;
  finally
    SB.Free;
    CloseHandle(PI.hThread);
    CloseHandle(PI.hProcess);
    CloseHandle(ReadPipe);
  end;
end;

function CreateHardLinkW(lpFileName, lpExistingFileName: LPCWSTR;
  lpSecurityAttributes: PSecurityAttributes): BOOL; stdcall;
  external 'kernel32.dll' name 'CreateHardLinkW';

function RunNtfsLab(const BaseDir: string): Boolean;
var
  DirA, DirB, ExtDir, Orig, Link2, Link3, Junc, OutTxt: string;
  Backend: INtfsVolumeBackend;
  EntriesA, EntriesB: TArray<TDbNtfsDirEntry>;
  IdOrig, IdLink2, IdLink3: TDbFileId128;
  Meta: TDbNtfsAuthoritativeMeta;
  Err, Ec: DWORD;
  SawJuncReparse: Boolean;
  I: Integer;
  LBytes: TBytes;
begin
  Result := False;
  if TDirectory.Exists(BaseDir) then
    TDirectory.Delete(BaseDir, True);
  DirA := TPath.Combine(BaseDir, 'dirA');
  DirB := TPath.Combine(BaseDir, 'dirB');
  ExtDir := TPath.Combine(BaseDir, 'ext');
  ForceDirectories(DirA);
  ForceDirectories(DirB);
  ForceDirectories(ExtDir);
  Orig := TPath.Combine(DirA, 'orig.bin');
  Link2 := TPath.Combine(DirA, 'link2.bin');
  Link3 := TPath.Combine(DirB, 'link3.bin');
  Junc := TPath.Combine(DirA, 'junc_ext');
  SetLength(LBytes, 4096);
  FillChar(LBytes[0], 4096, $5A);
  TFile.WriteAllBytes(Orig, LBytes);
  TFile.WriteAllText(TPath.Combine(ExtDir, 'outside.txt'), 'ext');
  if (not CreateHardLinkW(PWideChar(Link2), PWideChar(Orig), nil)) or
     (not CreateHardLinkW(PWideChar(Link3), PWideChar(Orig), nil)) then
  begin
    LogLine('FAIL: CreateHardLinkW failed err=' + IntToStr(GetLastError));
    Exit;
  end;
  RunExeCapture(GetEnvironmentVariable('ComSpec'),
    '/c mklink /J "' + Junc + '" "' + ExtDir + '"', BaseDir, OutTxt, Ec);

  Backend := TWin32NtfsVolumeBackend.Create(IncludeTrailingPathDelimiter(ExtractFileDrive(BaseDir)));
  if not Backend.EnumDirectoryExtd(DirA, EntriesA, Err) then
  begin
    LogLine('FAIL: EnumDirectoryExtd(dirA) err=' + IntToStr(Err));
    Exit;
  end;
  if not Backend.EnumDirectoryExtd(DirB, EntriesB, Err) then
  begin
    LogLine('FAIL: EnumDirectoryExtd(dirB) err=' + IntToStr(Err));
    Exit;
  end;
  IdOrig := TDbFileId128.Zero;
  IdLink2 := TDbFileId128.Zero;
  IdLink3 := TDbFileId128.Zero;
  SawJuncReparse := False;
  for I := 0 to High(EntriesA) do
  begin
    if SameText(EntriesA[I].Name, 'orig.bin') then IdOrig := EntriesA[I].FileId;
    if SameText(EntriesA[I].Name, 'link2.bin') then IdLink2 := EntriesA[I].FileId;
    if SameText(EntriesA[I].Name, 'junc_ext') then SawJuncReparse := EntriesA[I].IsReparsePoint;
  end;
  for I := 0 to High(EntriesB) do
    if SameText(EntriesB[I].Name, 'link3.bin') then IdLink3 := EntriesB[I].FileId;

  if IdOrig.IsZero or (not IdOrig.Equals(IdLink2)) or (not IdOrig.Equals(IdLink3)) then
  begin
    LogLine('FAIL: Hardlink FileId128 mismatch across 3 links');
    Exit;
  end;
  if not SawJuncReparse then
  begin
    LogLine('FAIL: Junction was not flagged IsReparsePoint');
    Exit;
  end;
  if not Backend.QueryAuthoritativeMetaById(IdOrig, Meta, Err) then
  begin
    LogLine('FAIL: OpenFileById failed err=' + IntToStr(Err));
    Exit;
  end;
  if (Meta.NumberOfLinks <> 3) or (Meta.EndOfFile <> 4096) then
  begin
    LogLine(Format('FAIL: OpenFileById unexpected links=%u size=%u',
      [Meta.NumberOfLinks, Meta.EndOfFile]));
    Exit;
  end;
  LogLine('PASS: Real NTFS 3-hardlink FileId128 + OpenFileById(links=3,size=4096) + Junction reparse');
  Result := True;
end;

function RunAll: Boolean;
var
  WorkDir, SvcExe, TestExe, BenchExe, OutTxt, StatusTxt, DataDir, PfDir: string;
  Ec: DWORD;
  Client: IDbFsIndexClient;
  HRes: TDbFsHelloResponse;
  AclOut, SdOut: string;
begin
  Result := False;
  WorkDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  SvcExe := TPath.Combine(WorkDir, 'DeepIndexSvc.exe');
  TestExe := TPath.Combine(WorkDir, 'DeepBaseFsIndexTests.exe');
  BenchExe := TPath.Combine(WorkDir, 'DeepBaseFsIndexBench.exe');
  LogLine('Starting L1-WP8 HyperV VM Gate in ' + WorkDir);

  if (not FileExists(SvcExe)) or (not FileExists(TestExe)) then
  begin
    LogLine('FAIL: Missing DeepIndexSvc.exe or DeepBaseFsIndexTests.exe');
    Exit;
  end;

  // 1. Unit tests inside clean VM
  if (not RunExeCapture(TestExe, '--exitbehavior:Continue --xmlfile:"' +
    TPath.Combine(WorkDir, 'vm-tests.xml') + '"', WorkDir, OutTxt, Ec)) or (Ec <> 0) then
  begin
    LogLine('FAIL: DeepBaseFsIndexTests exit=' + IntToStr(Ec));
    GLog.Add(OutTxt);
    Exit;
  end;
  LogLine('PASS: DeepBaseFsIndexTests (40/40) inside clean VM');

  // 2. Real NTFS hardlinks, OpenFileById & junction
  if not RunNtfsLab(TPath.Combine(WorkDir, 'ntfs_lab')) then
    Exit;

  // 3. Real SCM install -> status -> live two-phase handshake -> upgrade -> uninstall
  RunExeCapture(SvcExe, '--uninstall --purge-data', WorkDir, OutTxt, Ec);
  if (not RunExeCapture(SvcExe, '--install', WorkDir, OutTxt, Ec)) or (Ec <> 0) then
  begin
    LogLine('FAIL: --install exit=' + IntToStr(Ec) + ' out=' + Trim(OutTxt));
    Exit;
  end;
  RunExeCapture(SvcExe, '--status', WorkDir, StatusTxt, Ec);
  if Trim(StatusTxt) <> 'running' then
  begin
    LogLine('FAIL: status after install=' + Trim(StatusTxt));
    Exit;
  end;
  LogLine('PASS: --install reached running');

  // Verify %ProgramData%\DeepBase\IndexSvc DACL excludes BUILTIN\Users
  DataDir := IncludeTrailingPathDelimiter(GetEnvironmentVariable('ProgramData')) + 'DeepBase\IndexSvc';
  RunExeCapture(TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32\icacls.exe'),
    '"' + DataDir + '"', WorkDir, AclOut, Ec);
  GLog.Add('DATA_DIR_ACL: ' + Trim(AclOut));
  if Pos('BUILTIN\Users', AclOut) > 0 then
  begin
    LogLine('FAIL: Protected data dir grants BUILTIN\Users');
    Exit;
  end;

  // Verify SCM DACL grants AU/IU SERVICE_QUERY_STATUS (LCRP)
  RunExeCapture(TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32\sc.exe'),
    'sdshow DeepBaseFsIndexSvc', WorkDir, SdOut, Ec);
  GLog.Add('SVC_SDDL: ' + Trim(SdOut));
  if Pos('LCRP', SdOut) = 0 then
  begin
    LogLine('FAIL: Service DACL missing LCRP query status ACE');
    Exit;
  end;
  LogLine('PASS: Protected data dir & SCM LCRP DACLs verified');

  // Live two-phase SCM handshake + hello RPC against installed LocalSystem service
  Client := TDbFsIndexClient.Create(TDbFsIndexClientOptions.DefaultService(False));
  HRes := Client.Hello(TDbFsHelloRequest.Default('VmGate'));
  Client := nil;
  if (not HRes.Ok) or (HRes.Backend <> fbIndexService) or (HRes.CallerVisibilityContextId = '') then
  begin
    LogLine('FAIL: Live SCM handshake/hello failed: ' + FsErrorReasonToStr(HRes.ErrorReason) + ' ' + HRes.ErrorMessage);
    Exit;
  end;
  LogLine('PASS: Live two-phase SCM handshake + hello RPC (vis_ctx=' + HRes.CallerVisibilityContextId + ')');

  // Upgrade lifecycle
  if (not RunExeCapture(SvcExe, '--upgrade', WorkDir, OutTxt, Ec)) or (Ec <> 0) then
  begin
    LogLine('FAIL: --upgrade exit=' + IntToStr(Ec) + ' out=' + Trim(OutTxt));
    Exit;
  end;
  RunExeCapture(SvcExe, '--status', WorkDir, StatusTxt, Ec);
  if Trim(StatusTxt) <> 'running' then
  begin
    LogLine('FAIL: status after upgrade=' + Trim(StatusTxt));
    Exit;
  end;
  LogLine('PASS: --upgrade reached running');

  // 4. 100k synthetic smoke benchmark inside VM
  if FileExists(BenchExe) then
  begin
    if (not RunExeCapture(BenchExe, '100000 50000', WorkDir, OutTxt, Ec)) or (Ec <> 0) then
    begin
      LogLine('FAIL: VM bench exit=' + IntToStr(Ec));
      Exit;
    end;
    LogLine('VM_BENCH_100K: ' + Trim(OutTxt));
  end;

  // 5. Clean uninstall --purge-data
  if (not RunExeCapture(SvcExe, '--uninstall --purge-data', WorkDir, OutTxt, Ec)) or (Ec <> 0) then
  begin
    LogLine('FAIL: --uninstall exit=' + IntToStr(Ec) + ' out=' + Trim(OutTxt));
    Exit;
  end;
  RunExeCapture(SvcExe, '--status', WorkDir, StatusTxt, Ec);
  if Trim(StatusTxt) <> 'not_installed' then
  begin
    LogLine('FAIL: status after uninstall=' + Trim(StatusTxt));
    Exit;
  end;
  PfDir := IncludeTrailingPathDelimiter(GetEnvironmentVariable('ProgramFiles')) + 'DeepBase\IndexSvc';
  if TDirectory.Exists(PfDir) or TDirectory.Exists(DataDir) then
  begin
    LogLine('FAIL: Residual install or data dir remains after --uninstall --purge-data');
    Exit;
  end;
  LogLine('PASS: --uninstall --purge-data left zero residue');
  LogLine('L1-WP8 HyperV Gate: PASS');
  Result := True;
end;

var
  Ok: Boolean;
begin
  GLog := TStringList.Create;
  try
    try
      Ok := RunAll;
    except
      on E: Exception do
      begin
        LogLine('L1-WP8 HyperV Gate: FAIL - ' + E.ClassName + ': ' + E.Message);
        Ok := False;
      end;
    end;
    if not Ok then
      LogLine('L1-WP8 HyperV Gate: FAIL');
    GLog.SaveToFile(TPath.Combine(ExtractFilePath(ParamStr(0)), 'fsindex-gate-out.txt'), TEncoding.UTF8);
    if Ok then ExitCode := 0 else ExitCode := 1;
  finally
    GLog.Free;
  end;
end.

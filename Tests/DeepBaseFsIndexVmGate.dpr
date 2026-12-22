program DeepBaseFsIndexVmGate;

{$APPTYPE CONSOLE}

{ ============================================================================
  DeepBaseFsIndexVmGate - Pure-Exe HyperVTester Isolated VM Gate (L1-WP8G/8H)

  Executed ONLY inside HyperVTester VM via deepbase.fsindex.gate.v1.
  Verifies:
    1. All unit tests (DeepBaseFsIndexTests.exe) inside clean guest VM
    2. Real NTFS 3-hardlink FileIdExtdDirectoryInfo + OpenFileById (links=3)
    3. Real NTFS junction reparse detection (never descends)
    4. Real SCM lifecycle: --install -> wait live C:\ vsReady ->
       live CJK + Pinyin ('bb') search -> live scan_tree (safe_for_reconcile=true)
       -> live stats(tree) -> live create/dir-rename/delete + changes(cursor) &
       reconcile_scopes[] -> --upgrade restart -> snapshot reload + fresh
       ChangeLogEpochGuid rejecting old cursor (resync_required=true) ->
       --uninstall --purge-data zero residue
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

function PrepareLiveDataDir(const LiveRoot, ExtRoot: string; out CjkName: string): Boolean;
var
  SubDir, MvDir, F1, F2, Junc, OutTxt: string;
  Ec: DWORD;
  Buf: TBytes;
begin
  Result := False;
  if TDirectory.Exists(LiveRoot) then TDirectory.Delete(LiveRoot, True);
  if TDirectory.Exists(ExtRoot) then TDirectory.Delete(ExtRoot, True);
  SubDir := TPath.Combine(LiveRoot, 'sub');
  MvDir := TPath.Combine(LiveRoot, 'mv_src');
  ForceDirectories(SubDir);
  ForceDirectories(MvDir);
  ForceDirectories(ExtRoot);
  // U+62A5 U+8868 = baobiao (initials: bb)
  CjkName := Char($62A5) + Char($8868) + '_2026.txt';
  TFile.WriteAllText(TPath.Combine(SubDir, CjkName), 'live cjk 2026 report', TEncoding.UTF8);
  SetLength(Buf, 4096);
  FillChar(Buf[0], 4096, $42);
  F1 := TPath.Combine(SubDir, 'hl_a.bin');
  F2 := TPath.Combine(SubDir, 'hl_b.bin');
  TFile.WriteAllBytes(F1, Buf);
  if not CreateHardLinkW(PWideChar(F2), PWideChar(F1), nil) then
    Exit;
  TFile.WriteAllText(TPath.Combine(MvDir, 'inside.txt'), 'move child');
  TFile.WriteAllText(TPath.Combine(ExtRoot, 'outside_only.txt'), 'must not descend');
  Junc := TPath.Combine(SubDir, 'junc_to_ext');
  RunExeCapture(GetEnvironmentVariable('ComSpec'),
    '/c mklink /J "' + Junc + '" "' + ExtRoot + '"', LiveRoot, OutTxt, Ec);
  Result := True;
end;

function WaitForVolumeReady(const Client: IDbFsIndexClient;
  TimeoutMs: Cardinal; out HRes: TDbFsHelloResponse; out VolIdx: Integer): Boolean;
var
  Deadline, LastLogTick, NowTick: UInt64;
  I: Integer;
  LastState: TDbFsVolumeState;
begin
  Result := False;
  VolIdx := -1;
  LastState := vsUnavailable;
  LastLogTick := 0;
  Deadline := GetTickCount64 + UInt64(TimeoutMs);
  while GetTickCount64 < Deadline do
  begin
    HRes := Client.Hello(TDbFsHelloRequest.Default('VmGateLive'));
    NowTick := GetTickCount64;
    if HRes.Ok then
    begin
      for I := 0 to High(HRes.Volumes) do
      begin
        if SameText(HRes.Volumes[I].DriveRoot, 'C:\') then
        begin
          if (HRes.Volumes[I].State <> LastState) or (NowTick - LastLogTick >= 10000) then
          begin
            LastState := HRes.Volumes[I].State;
            LastLogTick := NowTick;
            LogLine(Format('Volume C:\ state=%s objects=%u edges=%u failed_dirs=%u',
              [FsVolumeStateToStr(LastState), HRes.Volumes[I].ObjectCount,
               HRes.Volumes[I].EdgeCount, HRes.Volumes[I].FailedDirCount]));
          end;
          if LastState in [vsReady, vsDegradedPartial] then
          begin
            VolIdx := I;
            Exit(True);
          end;
        end;
      end;
    end
    else if (NowTick - LastLogTick >= 10000) then
    begin
      LastLogTick := NowTick;
      LogLine('Hello retry err=' + HRes.ErrorMessage);
    end;
    Sleep(500);
  end;
end;

procedure DumpColdBuildLog(const DataDir: string);
var
  P: string;
begin
  P := TPath.Combine(DataDir, 'coldbuild.log');
  if FileExists(P) then
  begin
    GLog.Add('--- coldbuild.log ---');
    try
      GLog.Add(TFile.ReadAllText(P, TEncoding.UTF8));
    except
      on E: Exception do
        GLog.Add('coldbuild.log read error: ' + E.Message);
    end;
    GLog.Add('--- end coldbuild.log ---');
  end;
end;

function RunAll: Boolean;
var
  WorkDir, SvcExe, TestExe, BenchExe, LiveRoot, ExtRoot, CjkName: string;
  OutTxt, StatusTxt, DataDir, PfDir, AclOut, SdOut, CreatedFile, MvSrc, MvDst: string;
  Ec: DWORD;
  Client: IDbFsIndexClient;
  HRes, HRes2: TDbFsHelloResponse;
  VolIdx, I: Integer;
  SReq: TDbFsSearchRequest;
  SRes: TDbFsSearchResult;
  TReq: TDbFsScanTreeRequest;
  TRes: TDbFsScanTreeResult;
  StRes: TDbFsStatsResult;
  ChReq: TDbFsChangesRequest;
  ChRes: TDbFsChangesResult;
  SavedCursor: TDbFsCursor;
  SawCjk, SawPinyin, SawOutside, SawHlMeta, SawCreate, SawRename, SawDelete, SawScope, SawNoiseAdvance: Boolean;
  ExtNoiseFile, ExtNoiseRenamed: string;
  StartSeq: UInt64;
  WaitDl: UInt64;
begin
  Result := False;
  WorkDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  SvcExe := TPath.Combine(WorkDir, 'DeepIndexSvc.exe');
  TestExe := TPath.Combine(WorkDir, 'DeepBaseFsIndexTests.exe');
  BenchExe := TPath.Combine(WorkDir, 'DeepBaseFsIndexBench.exe');
  LiveRoot := 'C:\AsToldLab\FsIndexLiveData';
  ExtRoot := 'C:\AsToldLab\FsIndexLiveExt';
  LogLine('Starting L1-WP8H HyperV VM Gate in ' + WorkDir);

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
  LogLine('PASS: DeepBaseFsIndexTests (all passed) inside clean VM');

  // 2. Real NTFS hardlinks, OpenFileById & junction
  if not RunNtfsLab(TPath.Combine(WorkDir, 'ntfs_lab')) then
    Exit;

  // 3. Prepare real live test directory BEFORE --install (tests cold build + CJK + Pinyin + hardlink + junction)
  if not PrepareLiveDataDir(LiveRoot, ExtRoot, CjkName) then
  begin
    LogLine('FAIL: PrepareLiveDataDir failed');
    Exit;
  end;

  // 4. Real SCM install -> wait for live C:\ ready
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

  DataDir := IncludeTrailingPathDelimiter(GetEnvironmentVariable('ProgramData')) + 'DeepBase\IndexSvc';
  RunExeCapture(TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32\icacls.exe'),
    '"' + DataDir + '"', WorkDir, AclOut, Ec);
  GLog.Add('DATA_DIR_ACL: ' + Trim(AclOut));
  if Pos('BUILTIN\Users', AclOut) > 0 then
  begin
    LogLine('FAIL: Protected data dir grants BUILTIN\Users');
    Exit;
  end;
  RunExeCapture(TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32\sc.exe'),
    'sdshow DeepBaseFsIndexSvc', WorkDir, SdOut, Ec);
  GLog.Add('SVC_SDDL: ' + Trim(SdOut));
  if Pos('LCRP', SdOut) = 0 then
  begin
    LogLine('FAIL: Service DACL missing LCRP query status ACE');
    Exit;
  end;
  LogLine('PASS: Protected data dir & SCM LCRP DACLs verified');

  Client := TDbFsIndexClient.Create(TDbFsIndexClientOptions.DefaultService(False));
  if not WaitForVolumeReady(Client, 210000, HRes, VolIdx) then
  begin
    DumpColdBuildLog(DataDir);
    LogLine('FAIL: Live volume C:\ did not reach ready/degraded_partial within 210s');
    Exit;
  end;
  DumpColdBuildLog(DataDir);
  if (Length(HRes.Volumes) = 0) or (HRes.ChangeLogEpochGuid = '') then
  begin
    LogLine('FAIL: hello returned empty volumes[] or epoch_guid');
    Exit;
  end;
  LogLine(Format('PASS: Live two-phase SCM handshake + volumes[%d] C:\ ready (objects=%u edges=%u applied_usn=%d epoch=%s)',
    [Length(HRes.Volumes), HRes.Volumes[VolIdx].ObjectCount, HRes.Volumes[VolIdx].EdgeCount,
     HRes.Volumes[VolIdx].AppliedUsn, HRes.ChangeLogEpochGuid]));

  // 5. Live search (CJK exact + Pinyin initials 'bb')
  SReq := TDbFsSearchRequest.Default(CjkName);
  SReq.RootPath := LiveRoot;
  SReq.UsePinyin := True;
  SRes := Client.Search(SReq);
  SawCjk := False;
  if SRes.Ok then
    for I := 0 to High(SRes.Items) do
      if Pos('_2026.txt', SRes.Items[I].Path) > 0 then
        SawCjk := True;
  if not SawCjk then
  begin
    LogLine(Format('FAIL: Live CJK search did not find %s (ok=%s count=%d err=%s)',
      [CjkName, BoolToStr(SRes.Ok, True), Length(SRes.Items), SRes.ErrorMessage]));
    Exit;
  end;

  SReq := TDbFsSearchRequest.Default('bb');
  SReq.RootPath := LiveRoot;
  SReq.UsePinyin := True;
  SRes := Client.Search(SReq);
  SawPinyin := False;
  if SRes.Ok then
    for I := 0 to High(SRes.Items) do
      if Pos('_2026.txt', SRes.Items[I].Path) > 0 then
        SawPinyin := True;
  if not SawPinyin then
  begin
    LogLine(Format('FAIL: Live Pinyin search "bb" did not find %s (ok=%s count=%d)',
      [CjkName, BoolToStr(SRes.Ok, True), Length(SRes.Items)]));
    Exit;
  end;
  LogLine('PASS: Live CJK + Pinyin ("bb") search found ' + CjkName);

  // 6. Live scan_tree on FsIndexLiveData (safe_for_reconcile=true, junction NOT descended, metadata + policy_digest)
  SawOutside := False;
  SawHlMeta := False;
  TReq := TDbFsScanTreeRequest.Default(LiveRoot);
  TReq.PolicyDigest := 'vm-gate-pol-v1';
  TRes := Client.ScanTree(TReq,
    function(const Items: TArray<TDbFsTreeItem>): Boolean
    var
      K: Integer;
    begin
      for K := 0 to High(Items) do
      begin
        if Pos('outside_only.txt', LowerCase(Items[K].RelativePath)) > 0 then
          SawOutside := True;
        if SameText(Items[K].Name, 'hl_a.bin') and
           Items[K].MetaAvailable and
           (Items[K].EndOfFile = 4096) and
           (Items[K].Attributes <> 0) and
           (not Items[K].ParentFileId.IsZero) then
          SawHlMeta := True;
      end;
      Result := True;
    end);
  if (not TRes.Ok) or (not TRes.SafeForReconcile) or (TRes.ItemCount < 4) or
     SawOutside or (not SawHlMeta) or (TRes.Cursor.PolicyDigest <> 'vm-gate-pol-v1') then
  begin
    LogLine(Format('FAIL: Live scan_tree ok=%s safe=%s items=%u saw_outside=%s hl_meta=%s pol=%s',
      [BoolToStr(TRes.Ok, True), BoolToStr(TRes.SafeForReconcile, True),
       TRes.ItemCount, BoolToStr(SawOutside, True), BoolToStr(SawHlMeta, True),
       TRes.Cursor.PolicyDigest]));
    Exit;
  end;
  SavedCursor := TRes.Cursor;
  LogLine(Format('PASS: Live scan_tree items=%u safe_for_reconcile=true seq=%u junction_skipped=true meta=true pol=%s',
    [TRes.ItemCount, SavedCursor.Seq, SavedCursor.PolicyDigest]));

  // 6b. Live shared-volume C:\ outside-subtree noise MUST NOT trigger resync_required + policy_digest mismatch MUST trigger it
  StartSeq := SavedCursor.Seq;
  ExtNoiseFile := TPath.Combine(ExtRoot, 'outside_noise.log');
  ExtNoiseRenamed := TPath.Combine(ExtRoot, 'outside_noise_2.log');
  TFile.WriteAllText(ExtNoiseFile, 'outside noise');
  MoveFileW(PWideChar(ExtNoiseFile), PWideChar(ExtNoiseRenamed));
  TFile.Delete(ExtNoiseRenamed);
  SawNoiseAdvance := False;
  WaitDl := GetTickCount64 + 8000;
  while (GetTickCount64 < WaitDl) and (not SawNoiseAdvance) do
  begin
    ChRes := Client.Changes(TDbFsChangesRequest.Default(LiveRoot, SavedCursor));
    if (not ChRes.Ok) or ChRes.ResyncRequired or (not ChRes.SafeForReconcile) or
       (Length(ChRes.Events) > 0) or (Length(ChRes.ReconcileScopes) > 0) then
    begin
      LogLine(Format('FAIL: Live outside-noise changes ok=%s resync=%s safe=%s ev=%d scopes=%d',
        [BoolToStr(ChRes.Ok, True), BoolToStr(ChRes.ResyncRequired, True),
         BoolToStr(ChRes.SafeForReconcile, True), Length(ChRes.Events),
         Length(ChRes.ReconcileScopes)]));
      Exit;
    end;
    if ChRes.Cursor.Seq > StartSeq then
    begin
      SavedCursor := ChRes.Cursor;
      SawNoiseAdvance := True;
    end
    else
      Sleep(300);
  end;
  if not SawNoiseAdvance then
  begin
    LogLine(Format('FAIL: Live outside-noise cursor did not advance past seq=%u', [StartSeq]));
    Exit;
  end;
  ChReq := TDbFsChangesRequest.Default(LiveRoot, SavedCursor);
  ChReq.PolicyDigest := 'vm-gate-pol-v2';
  ChRes := Client.Changes(ChReq);
  if (not ChRes.ResyncRequired) or (ChRes.ErrorReason <> erResyncRequired) then
  begin
    LogLine(Format('FAIL: PolicyDigest mismatch expected resync_required got resync=%s err=%s',
      [BoolToStr(ChRes.ResyncRequired, True), FsErrorReasonToStr(ChRes.ErrorReason)]));
    Exit;
  end;
  LogLine(Format('PASS: Live C:\ outside-noise changes kept resync_required=false (seq %u->%u) & policy_digest mismatch triggered erResyncRequired',
    [StartSeq, SavedCursor.Seq]));

  // 7. Live stats(kind=tree)
  StRes := Client.Stats(TDbFsStatsRequest.Default(LiveRoot, skTree));
  if (not StRes.Ok) or (StRes.FileCount < 3) or (StRes.PathLogicalBytes < 8192) then
  begin
    LogLine(Format('FAIL: Live stats ok=%s files=%u logical=%u unique_alloc=%u',
      [BoolToStr(StRes.Ok, True), StRes.FileCount, StRes.PathLogicalBytes, StRes.UniqueAllocatedBytes]));
    Exit;
  end;
  LogLine(Format('PASS: Live stats files=%u dirs=%u logical=%u unique_alloc=%u ext_hl_known=%s',
    [StRes.FileCount, StRes.DirCount, StRes.PathLogicalBytes, StRes.UniqueAllocatedBytes,
     BoolToStr(StRes.VisibleExternalHardlinkKnown, True)]));

  // 8. Live USN mutations (create, dir rename, delete) + changes(SavedCursor)
  CreatedFile := TPath.Combine(LiveRoot, 'live_created.txt');
  MvSrc := TPath.Combine(LiveRoot, 'mv_src');
  MvDst := TPath.Combine(LiveRoot, 'mv_dst');
  TFile.WriteAllText(CreatedFile, 'new file');
  MoveFileW(PWideChar(MvSrc), PWideChar(MvDst));
  TFile.Delete(CreatedFile);

  SawCreate := False;
  SawRename := False;
  SawDelete := False;
  SawScope := False;
  WaitDl := GetTickCount64 + 8000;
  while (GetTickCount64 < WaitDl) and (not (SawCreate and SawRename and SawDelete)) do
  begin
    ChRes := Client.Changes(TDbFsChangesRequest.Default(LiveRoot, SavedCursor));
    if ChRes.ResyncRequired then
    begin
      LogLine('FAIL: Live inside changes unexpectedly returned resync_required=true');
      Exit;
    end;
    if ChRes.Ok then
    begin
      for I := 0 to High(ChRes.Events) do
      begin
        if ChRes.Events[I].Kind = ckCreate then SawCreate := True;
        if ChRes.Events[I].Kind = ckRenameMove then SawRename := True;
        if ChRes.Events[I].Kind = ckDelete then SawDelete := True;
      end;
      for I := 0 to High(ChRes.ReconcileScopes) do
        if SameText(ExcludeTrailingPathDelimiter(ChRes.ReconcileScopes[I]), LiveRoot) then
          SawScope := True;
      if ChRes.Cursor.Seq > SavedCursor.Seq then
        SavedCursor := ChRes.Cursor;
    end;
    if not (SawCreate and SawRename and SawDelete) then
      Sleep(300);
  end;
  if not (SawCreate and SawRename and SawDelete and SawScope) then
  begin
    LogLine(Format('FAIL: Live changes create=%s rename=%s delete=%s scope=%s',
      [BoolToStr(SawCreate, True), BoolToStr(SawRename, True),
       BoolToStr(SawDelete, True), BoolToStr(SawScope, True)]));
    Exit;
  end;
  LogLine('PASS: Live USN changes observed create+rename+delete & parent reconcile_scopes[]');
  Client := nil;

  // 9. --upgrade restart -> verify snapshot reload + fresh ChangeLogEpochGuid rejects old cursor
  if (not RunExeCapture(SvcExe, '--upgrade', WorkDir, OutTxt, Ec)) or (Ec <> 0) then
  begin
    LogLine('FAIL: --upgrade exit=' + IntToStr(Ec) + ' out=' + Trim(OutTxt));
    Exit;
  end;
  Client := TDbFsIndexClient.Create(TDbFsIndexClientOptions.DefaultService(False));
  if not WaitForVolumeReady(Client, 150000, HRes2, VolIdx) then
  begin
    LogLine('FAIL: Post-upgrade volume C:\ did not reach ready');
    Exit;
  end;
  if HRes2.ChangeLogEpochGuid = SavedCursor.ChangeLogEpochGuid then
  begin
    LogLine('FAIL: Post-upgrade ChangeLogEpochGuid did not change!');
    Exit;
  end;
  ChRes := Client.Changes(TDbFsChangesRequest.Default(LiveRoot, SavedCursor));
  if not ChRes.ResyncRequired then
  begin
    LogLine('FAIL: Old pre-restart cursor was not rejected with resync_required=true');
    Exit;
  end;
  LogLine(Format('PASS: Post-upgrade snapshot reload + new epoch (%s) rejected old cursor with resync_required=true',
    [HRes2.ChangeLogEpochGuid]));
  Client := nil;

  // 10. 100k synthetic smoke benchmark inside VM
  if FileExists(BenchExe) then
  begin
    if (not RunExeCapture(BenchExe, '100000 50000', WorkDir, OutTxt, Ec)) or (Ec <> 0) then
    begin
      LogLine('FAIL: VM bench exit=' + IntToStr(Ec));
      Exit;
    end;
    LogLine('VM_BENCH_100K: ' + Trim(OutTxt));
  end;

  // 11. Clean uninstall --purge-data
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

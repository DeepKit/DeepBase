unit Test.DeepBase.FS.ScanQuery;

{ ============================================================================
  Test.DeepBase.FS.ScanQuery - Counterfactual Test Suite for L1-WP6 Wave A

  Covers Astra's WO-20261220-DEEPBASE-FS-SCAN-QUERY §6 matrix:
    - DeepBase.FS.Glob (pure RTL): IsValid, wildcards/classes/case, anchored
      drive/UNC/trailing slash, all 22 DeepSync default rules, DeepLaunch targets
    - DeepBase.FS.FastScanner: empty/2000-file/mixed/options, cancel, OnError
      skip vs abort, LARGE_FETCH ERROR_INVALID_PARAMETER fallback, UNC/reserved
      pass-through, >270-char \\?\ long paths, NTFS mklink /J junctions
      (no-follow, follow outside, cycle break, broken junction)
    - Ordering proof: SQLite UTF-8 COLLATE BINARY vs Delphi CompareStr (UTF-16)
      on BMP, supplementary-plane surrogate pairs, mixed case, prefix conflicts
    - DeepBase.Everything.Ipc (DeepLaunch @ 62de6fc1 5-DWORD LIST2 contract):
      wire sizes, file: filter, valid 5-DWORD LIST2, empty vs malformed/overflow
      ($FFFFFFFF), live HWND_MESSAGE mock round-trip, timeout/late-reply/exit,
      2-thread concurrency + same-thread re-entrancy, arg/length guards
    - Static boundary scan: Glob pure RTL, zero FileWatcher/DLL/Pointer leaks
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.RegularExpressions,
  System.Generics.Collections,
  System.Generics.Defaults,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.Messages,
  {$ENDIF}
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Error,
  FireDAC.Stan.Param,
  FireDAC.Stan.Def,
  FireDAC.Stan.Pool,
  FireDAC.Stan.Async,
  FireDAC.Phys,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.DApt,
  FireDAC.Comp.Client,
  DeepBase.FS.Glob,
  DeepBase.FS.FastScanner,
  DeepBase.Everything.Ipc;

type
  [TestFixture]
  TTestDeepBaseFsScanQuery = class
  public
    // Glob (5)
    [Test] procedure Test_Glob_IsValid_AcceptsValidAndRejectsMalformed;
    [Test] procedure Test_Glob_WildcardsClassesAndCaseSensitivity;
    [Test] procedure Test_Glob_TrailingSlashDriveAndUncAnchors;
    [Test] procedure Test_Glob_DeepSync22DefaultRulesEquivalence;
    [Test] procedure Test_Glob_DeepLaunchTargetsAndReservedNamesNotBlocked;

    // FastScanner (6)
    [Test] procedure Test_Scanner_EmptyLargeDirMixedAndOptionsToggles;
    [Test] procedure Test_Scanner_CancelMidCallbackStopsAndClosesHandle;
    [Test] procedure Test_Scanner_OnError_SkipSubtreeVsAbortAndRootFailure;
    [Test] procedure Test_Scanner_FakeBackend_LargeFetchFallbackUncAndReserved;
    [Test] procedure Test_Scanner_LongPathExtendedPrefixOver270Chars;
    [Test] procedure Test_Scanner_Junctions_NoFollowFollowCycleOutsideAndBroken;

    // Ordering (1)
    [Test] procedure Test_Ordering_CompareStrVsSqliteUtf8Binary_SurrogateCounterexample;

    // Everything IPC (7)
    [Test] procedure Test_EverythingIpc_WireSizesAndFileFilter_MatchesDeepLaunch62de6fc1;
    [Test] procedure Test_EverythingIpc_ParseList2_Valid5DwordAndEmpty;
    [Test] procedure Test_EverythingIpc_ParseList2_MalformedTruncatedAndOverflow;
    [Test] procedure Test_EverythingIpc_LiveMock_RoundTripFileFilterEmptyAndMalformed;
    [Test] procedure Test_EverythingIpc_LiveMock_TimeoutLateReplyAndTargetExit;
    [Test] procedure Test_EverythingIpc_LiveMock_ConcurrencyAndSameThreadReentry;
    [Test] procedure Test_EverythingIpc_Guards_NotRunningInvalidArgsAndLengthLimits;

    // Static Boundary (1)
    [Test] procedure Test_Boundary_GlobPureRtl_PlatformZeroFileWatcherDllOrPointer;
  end;

implementation

const
  CDeepSync22Rules: array[0..21] of string = (
    '.git/', '.svn/', '.hg/', 'node_modules/', '__pycache__/', '.pytest_cache/',
    'pytest-*/', '__history/', '__recovery/', '.worktrees/', '.claude/worktrees/',
    '.claude/', '.idea/', '.vscode/', 'build/', 'bin/Win64/', 'Win64/',
    '*.dcu', '*.exe', '*.dll', '*.identcache', '*.dproj.local'
  );

function MakeTempDir(const APrefix: string): string;
begin
  Result := TPath.Combine(TPath.GetTempPath,
    APrefix + '_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '').Replace('-', ''));
  ForceDirectories(Result);
end;

procedure SafeDeleteDir(const ADir: string);
begin
  if (ADir <> '') and TDirectory.Exists(ADir) then
  try
    TDirectory.Delete(ADir, True);
  except
  end;
end;

function RunCmdSilent(const ACmdLine: string; out AExitCode: Cardinal): Boolean;
var
  LSi: TStartupInfoW;
  LPi: TProcessInformation;
  LCmd: string;
begin
  AExitCode := 1;
  LSi := Default(TStartupInfoW);
  LSi.cb := SizeOf(LSi);
  LSi.dwFlags := STARTF_USESHOWWINDOW;
  LSi.wShowWindow := SW_HIDE;
  LPi := Default(TProcessInformation);
  LCmd := ACmdLine;
  UniqueString(LCmd);
  Result := CreateProcessW(nil, PWideChar(LCmd), nil, nil, False,
    CREATE_NO_WINDOW, nil, nil, LSi, LPi);
  if not Result then
    Exit;
  try
    WaitForSingleObject(LPi.hProcess, 10000);
    GetExitCodeProcess(LPi.hProcess, AExitCode);
  finally
    CloseHandle(LPi.hThread);
    CloseHandle(LPi.hProcess);
  end;
end;

function FindRepoRoot: string;
var
  LDir: string;
begin
  LDir := ExtractFilePath(ParamStr(0));
  while LDir <> '' do
  begin
    if TFile.Exists(TPath.Combine(LDir, 'DeepBaseCore.dpk')) and
       TFile.Exists(TPath.Combine(LDir, 'DeepBasePlatform.dpk')) then
      Exit(LDir);
    if TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(LDir)) = '' then
      Break;
    LDir := IncludeTrailingPathDelimiter(
      TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(LDir)));
  end;
  Assert.Fail('Could not locate DeepBase repo root from ' + ParamStr(0));
  Result := '';
end;

function StripCommentsAndStrings(const AText: string): string;
begin
  Result := TRegEx.Replace(AText, '\{[^$][^}]*\}|\(\*[\s\S]*?\*\)|//[^\r\n]*|''([^'']|'''')*''', ' ');
end;

procedure WriteDWord(AStream: TMemoryStream; AVal: Cardinal);
begin
  AStream.WriteBuffer(AVal, SizeOf(Cardinal));
end;

procedure WriteIpcWideStr(AStream: TMemoryStream; const AText: string; AIncludeNul: Boolean = True);
var
  LLen: Cardinal;
  LNull: WideChar;
begin
  LLen := Cardinal(Length(AText));
  WriteDWord(AStream, LLen);
  if LLen > 0 then
    AStream.WriteBuffer(PWideChar(AText)^, Integer(LLen) * SizeOf(WideChar));
  LNull := #0;
  if not AIncludeNul then
    LNull := 'X';
  AStream.WriteBuffer(LNull, SizeOf(WideChar));
end;

function BuildList2Buffer(const ANames, AFolders: array of string;
  const AFlags: array of Cardinal; ARequestFlags: Cardinal = 3;
  ASortType: Cardinal = 1; AOffset: Cardinal = 0): TBytes;
var
  LStream: TMemoryStream;
  LCount: Integer;
  LOffs: TArray<Cardinal>;
  I: Integer;
begin
  LCount := Length(ANames);
  LStream := TMemoryStream.Create;
  try
    SetLength(LOffs, LCount);
    LStream.Size := SizeOf(TEverythingIpcList2) + LCount * SizeOf(TEverythingIpcItem2);
    LStream.Position := LStream.Size;
    for I := 0 to LCount - 1 do
    begin
      LOffs[I] := Cardinal(LStream.Position);
      WriteIpcWideStr(LStream, ANames[I]);
      WriteIpcWideStr(LStream, AFolders[I]);
    end;
    LStream.Position := 0;
    WriteDWord(LStream, Cardinal(LCount)); // TotItems
    WriteDWord(LStream, Cardinal(LCount)); // NumItems
    WriteDWord(LStream, AOffset);          // Offset
    WriteDWord(LStream, ARequestFlags);    // RequestFlags
    WriteDWord(LStream, ASortType);        // SortType
    for I := 0 to LCount - 1 do
    begin
      WriteDWord(LStream, AFlags[I]);
      WriteDWord(LStream, LOffs[I]);
    end;
    SetLength(Result, LStream.Size);
    if LStream.Size > 0 then
      Move(LStream.Memory^, Result[0], LStream.Size);
  finally
    LStream.Free;
  end;
end;

{ Fake Find Backend for deterministic FastScanner edge tests }

type
  TFakeFindEntry = record
    Name: string;
    Attrs: Cardinal;
    Size: UInt64;
  end;

  TFakeFindCursor = class
    Entries: TArray<TFakeFindEntry>;
    Index: Integer;
  end;

  TFakeFsFindBackend = class(TInterfacedObject, IDbFsFindBackend)
  public
    Dirs: TDictionary<string, TArray<TFakeFindEntry>>;
    Calls: TList<string>;
    FailLargeFetch: Boolean;
    OpenCount: Integer;
    CloseCount: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure AddDir(const APattern: string; const AEntries: array of TFakeFindEntry);
    function FindFirst(const Pattern: string; AdditionalFlags: Cardinal;
      out FindData: TWin32FindDataW; out LastError: Cardinal): THandle;
    function FindNext(Handle: THandle; out FindData: TWin32FindDataW;
      out LastError: Cardinal): Boolean;
    procedure FindClose(Handle: THandle);
    function TryGetDirectoryIdentity(const DirPath: string;
      out IdentityKey: string): Boolean;
  end;

constructor TFakeFsFindBackend.Create;
begin
  inherited Create;
  Dirs := TDictionary<string, TArray<TFakeFindEntry>>.Create;
  Calls := TList<string>.Create;
end;

destructor TFakeFsFindBackend.Destroy;
begin
  Calls.Free;
  Dirs.Free;
  inherited Destroy;
end;

procedure TFakeFsFindBackend.AddDir(const APattern: string;
  const AEntries: array of TFakeFindEntry);
var
  LArr: TArray<TFakeFindEntry>;
  I: Integer;
begin
  SetLength(LArr, Length(AEntries));
  for I := 0 to High(AEntries) do
    LArr[I] := AEntries[I];
  Dirs.AddOrSetValue(LowerCase(APattern), LArr);
end;

function TFakeFsFindBackend.FindFirst(const Pattern: string;
  AdditionalFlags: Cardinal; out FindData: TWin32FindDataW;
  out LastError: Cardinal): THandle;
var
  LArr: TArray<TFakeFindEntry>;
  LCursor: TFakeFindCursor;
begin
  FindData := Default(TWin32FindDataW);
  Calls.Add(Format('%d|%s', [AdditionalFlags, Pattern]));
  if FailLargeFetch and (AdditionalFlags = DB_FIND_FIRST_EX_LARGE_FETCH) then
  begin
    LastError := ERROR_INVALID_PARAMETER;
    Exit(INVALID_HANDLE_VALUE);
  end;
  if not Dirs.TryGetValue(LowerCase(Pattern), LArr) then
  begin
    LastError := ERROR_PATH_NOT_FOUND;
    Exit(INVALID_HANDLE_VALUE);
  end;
  if Length(LArr) = 0 then
  begin
    LastError := ERROR_FILE_NOT_FOUND;
    Exit(INVALID_HANDLE_VALUE);
  end;
  Inc(OpenCount);
  LCursor := TFakeFindCursor.Create;
  LCursor.Entries := LArr;
  LCursor.Index := 0;
  StrPLCopy(FindData.cFileName, LArr[0].Name, Length(FindData.cFileName) - 1);
  FindData.dwFileAttributes := LArr[0].Attrs;
  FindData.nFileSizeLow := Cardinal(LArr[0].Size and $FFFFFFFF);
  FindData.nFileSizeHigh := Cardinal(LArr[0].Size shr 32);
  LastError := ERROR_SUCCESS;
  Result := THandle(LCursor);
end;

function TFakeFsFindBackend.FindNext(Handle: THandle;
  out FindData: TWin32FindDataW; out LastError: Cardinal): Boolean;
var
  LCursor: TFakeFindCursor;
begin
  FindData := Default(TWin32FindDataW);
  LCursor := TFakeFindCursor(Handle);
  Inc(LCursor.Index);
  if LCursor.Index >= Length(LCursor.Entries) then
  begin
    LastError := ERROR_NO_MORE_FILES;
    Exit(False);
  end;
  StrPLCopy(FindData.cFileName, LCursor.Entries[LCursor.Index].Name,
    Length(FindData.cFileName) - 1);
  FindData.dwFileAttributes := LCursor.Entries[LCursor.Index].Attrs;
  FindData.nFileSizeLow := Cardinal(LCursor.Entries[LCursor.Index].Size and $FFFFFFFF);
  FindData.nFileSizeHigh := Cardinal(LCursor.Entries[LCursor.Index].Size shr 32);
  LastError := ERROR_SUCCESS;
  Result := True;
end;

procedure TFakeFsFindBackend.FindClose(Handle: THandle);
begin
  if Handle <> INVALID_HANDLE_VALUE then
  begin
    Inc(CloseCount);
    TFakeFindCursor(Handle).Free;
  end;
end;

function TFakeFsFindBackend.TryGetDirectoryIdentity(const DirPath: string;
  out IdentityKey: string): Boolean;
begin
  IdentityKey := 'fake:' + LowerCase(DirPath);
  Result := True;
end;

{ Mock Everything IPC Server Window & Background Thread }

const
  WM_MOCK_STOP = WM_APP + 101;
  WM_MOCK_ASYNC_REPLY = WM_APP + 102;

type
  TMockServerMode = (msmEchoValid, msmEmpty, msmMalformed, msmDelay,
    msmDestroyOnReceive, msmReentrant, msmAsyncReply);

  PMockServerState = ^TMockServerState;
  TMockServerState = record
    Mode: TMockServerMode;
    DelayMs: Cardinal;
    LastQueryText: string;
    RequestCount: Integer;
    NestedOk: Boolean;
    NestedItemCount: Integer;
    NestedQueryTarget: HWND;
    OuterSentNested: Boolean;
    PendingReplyHwnd: HWND;
    PendingReplyMsgId: Cardinal;
    PendingReplyBuf: TBytes;
  end;

  TMockIpcServerThread = class(TThread)
  private
    FReady: TEvent;
    FStopEvent: TEvent;
    FClassName: string;
    FHwnd: HWND;
    FState: TMockServerState;
  protected
    procedure Execute; override;
  public
    constructor Create(AMode: TMockServerMode; ADelayMs: Cardinal = 0);
    destructor Destroy; override;
    function WaitReady(ATimeoutMs: Cardinal = 3000): HWND;
    procedure StopServer;
    property LastQueryText: string read FState.LastQueryText;
    property RequestCount: Integer read FState.RequestCount;
  end;

function MockServerWndProc(AHwnd: HWND; AMsg: UINT; AWParam: WPARAM;
  ALParam: LPARAM): LRESULT; stdcall;
var
  LState: PMockServerState;
  LCds: PCopyDataStruct;
  LQuery: TEverythingIpcQuery2;
  LTextBytes: Integer;
  LText: string;
  LReplyBuf: TBytes;
  LReplyCds: TCopyDataStruct;
  LNestedItems: TArray<TDbEverythingItem>;
  LNestedErr: Cardinal;
  LSendRes: DWORD_PTR;
begin
  if AMsg = WM_MOCK_STOP then
  begin
    PostQuitMessage(0);
    Exit(0);
  end;
  if AMsg = WM_MOCK_ASYNC_REPLY then
  begin
    LState := PMockServerState(GetWindowLongPtrW(AHwnd, GWLP_USERDATA));
    if (LState <> nil) and (LState^.PendingReplyHwnd <> 0) and
       (Length(LState^.PendingReplyBuf) > 0) then
    begin
      Sleep(25);
      LReplyCds := Default(TCopyDataStruct);
      LReplyCds.dwData := LState^.PendingReplyMsgId;
      LReplyCds.cbData := Cardinal(Length(LState^.PendingReplyBuf));
      LReplyCds.lpData := @LState^.PendingReplyBuf[0];
      LSendRes := 0;
      SendMessageTimeoutW(LState^.PendingReplyHwnd, WM_COPYDATA, WPARAM(AHwnd),
        LPARAM(@LReplyCds), SMTO_ABORTIFHUNG, 500, @LSendRes);
      LState^.PendingReplyHwnd := 0;
      LState^.PendingReplyMsgId := 0;
      LState^.PendingReplyBuf := nil;
    end;
    Exit(0);
  end;
  if AMsg = WM_COPYDATA then
  begin
    LState := PMockServerState(GetWindowLongPtrW(AHwnd, GWLP_USERDATA));
    LCds := PCopyDataStruct(ALParam);
    if (LState <> nil) and (LCds <> nil) and
       (LCds^.dwData = EVERYTHING_IPC_COPYDATA_QUERY2W) and
       (LCds^.cbData >= SizeOf(TEverythingIpcQuery2)) then
    begin
      Inc(LState^.RequestCount);
      Move(LCds^.lpData^, LQuery, SizeOf(LQuery));
      LTextBytes := Integer(LCds^.cbData) - SizeOf(TEverythingIpcQuery2);
      LText := '';
      if LTextBytes >= SizeOf(WideChar) then
      begin
        SetString(LText,
          PWideChar(NativeUInt(LCds^.lpData) + SizeOf(TEverythingIpcQuery2)),
          LTextBytes div SizeOf(WideChar));
        LText := string(PWideChar(LText));
      end;
      LState^.LastQueryText := LText;

      if LState^.Mode = msmDestroyOnReceive then
      begin
        DestroyWindow(AHwnd);
        Exit(0);
      end;

      if LState^.Mode = msmAsyncReply then
      begin
        LState^.PendingReplyHwnd := HWND(LQuery.ReplyHwnd);
        LState^.PendingReplyMsgId := LQuery.ReplyCopyDataMessage;
        LState^.PendingReplyBuf := BuildList2Buffer([LText + '.async'], ['C:\Async'], [0], 3);
        PostMessageW(AHwnd, WM_MOCK_ASYNC_REPLY, 0, 0);
        Exit(1);
      end;

      if LState^.Mode = msmReentrant then
      begin
        if not LState^.OuterSentNested then
        begin
          LState^.OuterSentNested := True;
          LState^.NestedOk := QueryEverythingWindow(
            LState^.NestedQueryTarget, 'inner-token', 10, 500, False,
            LNestedItems, LNestedErr);
          LState^.NestedItemCount := Length(LNestedItems);
        end;
        LReplyBuf := BuildList2Buffer([LText + '.txt'], ['C:\Echo'], [0], 3);
      end
      else if LState^.Mode = msmEmpty then
        LReplyBuf := BuildList2Buffer([], [], [], 3)
      else if LState^.Mode = msmMalformed then
      begin
        SetLength(LReplyBuf, 19); // truncated header
        FillChar(LReplyBuf[0], 19, 1);
      end
      else if LState^.Mode = msmDelay then
      begin
        Sleep(LState^.DelayMs);
        LReplyBuf := BuildList2Buffer(['late.txt'], ['C:\Late'], [0], 3);
      end
      else
        LReplyBuf := BuildList2Buffer(['sub', LText + '.txt'], ['C:\Dir', 'C:\Dir'], [1, 0], 3);

      LReplyCds := Default(TCopyDataStruct);
      LReplyCds.dwData := LQuery.ReplyCopyDataMessage;
      LReplyCds.cbData := Cardinal(Length(LReplyBuf));
      LReplyCds.lpData := @LReplyBuf[0];
      LSendRes := 0;
      SendMessageTimeoutW(HWND(LQuery.ReplyHwnd), WM_COPYDATA, WPARAM(AHwnd),
        LPARAM(@LReplyCds), SMTO_ABORTIFHUNG, 500, @LSendRes);
      Exit(1);
    end;
  end;
  Result := DefWindowProcW(AHwnd, AMsg, AWParam, ALParam);
end;

constructor TMockIpcServerThread.Create(AMode: TMockServerMode; ADelayMs: Cardinal);
begin
  inherited Create(False);
  FreeOnTerminate := False;
  FReady := TEvent.Create(nil, True, False, '');
  FStopEvent := TEvent.Create(nil, True, False, '');
  FClassName := 'DbWp6MockEv_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '').Replace('-', '');
  FState := Default(TMockServerState);
  FState.Mode := AMode;
  FState.DelayMs := ADelayMs;
end;

destructor TMockIpcServerThread.Destroy;
begin
  StopServer;
  FStopEvent.Free;
  FReady.Free;
  inherited Destroy;
end;

procedure TMockIpcServerThread.Execute;
var
  LWc: TWndClassExW;
  LMsg: TMsg;
  LStopHandle: THandle;
  LWait: Cardinal;
begin
  LWc := Default(TWndClassExW);
  LWc.cbSize := SizeOf(LWc);
  LWc.lpfnWndProc := @MockServerWndProc;
  LWc.hInstance := HInstance;
  LWc.lpszClassName := PWideChar(FClassName);
  RegisterClassExW(LWc);
  try
    FHwnd := CreateWindowExW(0, PWideChar(FClassName), '', 0,
      0, 0, 0, 0, HWND_MESSAGE, 0, HInstance, nil);
    if FHwnd <> 0 then
      SetWindowLongPtrW(FHwnd, GWLP_USERDATA, LONG_PTR(@FState));
    FReady.SetEvent;
    if FHwnd = 0 then
      Exit;
    LStopHandle := FStopEvent.Handle;
    while not Terminated do
    begin
      while PeekMessageW(LMsg, 0, 0, 0, PM_REMOVE) do
      begin
        if (LMsg.message = WM_QUIT) or (LMsg.message = WM_MOCK_STOP) then
          Exit;
        TranslateMessage(LMsg);
        DispatchMessageW(LMsg);
      end;
      if Terminated or (WaitForSingleObject(LStopHandle, 0) = WAIT_OBJECT_0) then
        Break;
      LWait := MsgWaitForMultipleObjects(1, LStopHandle, False, 100, QS_ALLINPUT);
      if (LWait = WAIT_OBJECT_0) or (LWait = WAIT_FAILED) then
        Break;
    end;
  finally
    if (FHwnd <> 0) and IsWindow(FHwnd) then
    begin
      SetWindowLongPtrW(FHwnd, GWLP_USERDATA, 0);
      DestroyWindow(FHwnd);
    end;
    FHwnd := 0;
    UnregisterClassW(PWideChar(FClassName), HInstance);
  end;
end;

function TMockIpcServerThread.WaitReady(ATimeoutMs: Cardinal): HWND;
begin
  FReady.WaitFor(ATimeoutMs);
  Result := FHwnd;
end;

procedure TMockIpcServerThread.StopServer;
begin
  Terminate;
  if FStopEvent <> nil then
    FStopEvent.SetEvent;
  if (FHwnd <> 0) and IsWindow(FHwnd) then
    PostMessageW(FHwnd, WM_MOCK_STOP, 0, 0);
  if not Finished then
    WaitFor;
end;

type
  TClientQueryThread = class(TThread)
  private
    FTarget: HWND;
    FPrefix: string;
    FCount: Integer;
  protected
    procedure Execute; override;
  public
    Succeeded: Integer;
    Mismatches: Integer;
    constructor Create(ATarget: HWND; const APrefix: string; ACount: Integer);
  end;

constructor TClientQueryThread.Create(ATarget: HWND; const APrefix: string; ACount: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FTarget := ATarget;
  FPrefix := APrefix;
  FCount := ACount;
end;

procedure TClientQueryThread.Execute;
var
  I: Integer;
  LQ: string;
  LItems: TArray<TDbEverythingItem>;
  LErr: Cardinal;
begin
  for I := 1 to FCount do
  begin
    LQ := Format('%s_%d', [FPrefix, I]);
    if QueryEverythingWindow(FTarget, LQ, 10, 1000, False, LItems, LErr) and
       (Length(LItems) = 2) and (LItems[1].Name = LQ + '.txt') then
      Inc(Succeeded)
    else
      Inc(Mismatches);
  end;
end;

{ TTestDeepBaseFsScanQuery }

procedure TTestDeepBaseFsScanQuery.Test_Glob_IsValid_AcceptsValidAndRejectsMalformed;
var
  LErr: string;
begin
  Assert.IsTrue(TDbGlob.IsValid('*.pas', LErr), LErr);
  Assert.IsTrue(TDbGlob.IsValid('docs/**/*.md', LErr), LErr);
  Assert.IsTrue(TDbGlob.IsValid('C:\Repo\src\[a-z]*.pas', LErr), LErr);
  Assert.IsTrue(TDbGlob.IsValid('\\server\share\dir\*', LErr), LErr);
  Assert.IsTrue(TDbGlob.IsValid('node_modules/', LErr), LErr);
  Assert.IsTrue(TDbGlob.IsValid('\\?\C:\Repo\**\*.pas', LErr), LErr);
  Assert.IsTrue(TDbGlob.IsValid('\\?\UNC\server\share\dir\*', LErr), LErr);

  Assert.IsFalse(TDbGlob.IsValid('', LErr));
  Assert.IsTrue(LErr <> '');
  Assert.IsFalse(TDbGlob.IsValid('   ', LErr));
  Assert.IsFalse(TDbGlob.IsValid('\\?\', LErr));
  Assert.IsFalse(TDbGlob.IsValid('\\?\C:\a:b', LErr));
  Assert.IsFalse(TDbGlob.IsValid('a[bc', LErr));
  Assert.IsFalse(TDbGlob.IsValid('abc]', LErr));
  Assert.IsFalse(TDbGlob.IsValid('a[]b', LErr));
  Assert.IsFalse(TDbGlob.IsValid('a[!]b', LErr));
  Assert.IsFalse(TDbGlob.IsValid('a[z-a]b', LErr));
  Assert.IsFalse(TDbGlob.IsValid('a[[b]', LErr));
  Assert.IsFalse(TDbGlob.IsValid('foo:bar', LErr));
  Assert.IsFalse(TDbGlob.IsValid('C:\a:b', LErr));
  Assert.IsFalse(TDbGlob.IsValid('a|b', LErr));
  Assert.IsFalse(TDbGlob.IsValid('a<b', LErr));
  Assert.IsFalse(TDbGlob.IsValid('a"b', LErr));
  Assert.IsFalse(TDbGlob.IsValid('a' + #0 + 'b', LErr));
  Assert.IsFalse(TDbGlob.IsValid('***', LErr));
  Assert.IsFalse(TDbGlob.IsValid('src/a**b.pas', LErr));
end;

procedure TTestDeepBaseFsScanQuery.Test_Glob_WildcardsClassesAndCaseSensitivity;
begin
  Assert.IsTrue(TDbGlob.MatchesPath('src\app.pas', 'src\*.pas', True));
  Assert.IsFalse(TDbGlob.MatchesPath('src\sub\app.pas', 'src\*.pas', True));
  Assert.IsTrue(TDbGlob.MatchesPath('src\sub\app.pas', 'src\**\*.pas', True));
  Assert.IsTrue(TDbGlob.MatchesPath('src\app.pas', 'src\**\*.pas', True));
  Assert.IsTrue(TDbGlob.MatchesPath('a1.txt', 'a?.txt', True));
  Assert.IsFalse(TDbGlob.MatchesPath('a12.txt', 'a?.txt', True));
  Assert.IsTrue(TDbGlob.MatchesPath('cat.log', '[a-d]at.log', True));
  Assert.IsFalse(TDbGlob.MatchesPath('zat.log', '[a-d]at.log', True));
  Assert.IsTrue(TDbGlob.MatchesPath('zat.log', '[!a-d]at.log', True));
  Assert.IsTrue(TDbGlob.MatchesPath('_x.log', '[A-z]x.log', True));
  Assert.IsTrue(TDbGlob.MatchesPath('_x.log', '[Z-a]x.log', True));
  Assert.IsTrue(TDbGlob.MatchesPath('SRC\APP.PAS', 'src\*.pas', True));
  Assert.IsFalse(TDbGlob.MatchesPath('SRC\APP.PAS', 'src\*.pas', False));
  Assert.IsTrue(TDbGlob.MatchesPath('C:\x\y\app.pas', '**\*.pas', True));
  Assert.IsTrue(TDbGlob.MatchesPath('any\nested\file.pas', '**/*.pas', True));
end;

procedure TTestDeepBaseFsScanQuery.Test_Glob_TrailingSlashDriveAndUncAnchors;
begin
  Assert.AreEqual('\\server\share\dir\a.txt',
    TDbGlob.NormalizePath('//server/share//dir/a.txt'));
  Assert.AreEqual('\\server\share\dir\a.txt',
    TDbGlob.NormalizePath('\\?\UNC\server\share\dir\a.txt'));
  Assert.AreEqual('C:\long\file.pas',
    TDbGlob.NormalizePath('\\?\C:\long\file.pas'));

  Assert.IsTrue(TDbGlob.MatchesPath('C:\repo\src\a.pas', 'C:\repo\**\*.pas'));
  Assert.IsTrue(TDbGlob.MatchesPath('C:\repo\src\a.pas', '\\?\C:\repo\**\*.pas'));
  Assert.IsFalse(TDbGlob.MatchesPath('D:\repo\src\a.pas', 'C:\repo\**\*.pas'));
  Assert.IsTrue(TDbGlob.MatchesPath('C:\repo\dir\sub\x.txt', 'C:\repo\dir\'));
  Assert.IsTrue(TDbGlob.MatchesPath('\\srv\sh\logs\a.log', '\\srv\sh\logs\*'));
  Assert.IsTrue(TDbGlob.MatchesPath('\\srv\sh\logs\a.log', '\\?\UNC\srv\sh\logs\*'));
  Assert.IsFalse(TDbGlob.MatchesPath('\\srv2\sh\logs\a.log', '\\srv\sh\logs\*'));
  Assert.IsTrue(TDbGlob.MatchesPath('C:\repo\build\out.o', 'build/'));
  Assert.IsFalse(TDbGlob.MatchesPath('C:\repo\rebuild\out.o', 'build/'));
end;

procedure TTestDeepBaseFsScanQuery.Test_Glob_DeepSync22DefaultRulesEquivalence;
const
  CPositive: array[0..21] of string = (
    'C:\r\.git\config', 'C:\r\.svn\entries', 'C:\r\.hg\store',
    'C:\r\node_modules\pkg\index.js', 'C:\r\__pycache__\a.pyc',
    'C:\r\.pytest_cache\v', 'C:\r\pytest-of-ci\t1\a.txt',
    'C:\r\__history\u.pas.~1~', 'C:\r\__recovery\u.pas',
    'C:\r\.worktrees\wt1\a.pas', 'C:\r\.claude\worktrees\wt2\a.pas',
    'C:\r\.claude\settings.json', 'C:\r\.idea\misc.xml',
    'C:\r\.vscode\tasks.json', 'C:\r\build\app.o',
    'C:\r\bin\Win64\app.bin', 'C:\r\Win64\Release\a.dcp',
    'C:\r\src\Unit1.dcu', 'C:\r\app.exe', 'C:\r\lib.dll',
    'C:\r\proj.identcache', 'C:\r\proj.dproj.local'
  );
  CNegative: array[0..21] of string = (
    'C:\r\mygit\config', 'C:\r\svn_backup\a', 'C:\r\hgtools\a',
    'C:\r\node_modules_old\a.js', 'C:\r\pycache\a.py',
    'C:\r\pytest_cache\a', 'C:\r\mypytest-1\a.txt',
    'C:\r\history\a.txt', 'C:\r\recovery\a.txt',
    'C:\r\worktrees\a.pas', 'C:\r\claude\worktrees\a.pas',
    'C:\r\claude\a.txt', 'C:\r\idea\a.txt',
    'C:\r\vscode\a.txt', 'C:\r\rebuild\a.pas',
    'C:\r\bin\Linux64\app.bin', 'C:\r\Win32\a.pas',
    'C:\r\src\Unit1.pas', 'C:\r\app.exe.bak', 'C:\r\lib.dll.txt',
    'C:\r\proj.ident', 'C:\r\proj.dproj'
  );
var
  I: Integer;
begin
  for I := 0 to High(CDeepSync22Rules) do
  begin
    Assert.IsTrue(TDbGlob.MatchesPath(CPositive[I], CDeepSync22Rules[I]),
      Format('Rule %s should match %s', [CDeepSync22Rules[I], CPositive[I]]));
    Assert.IsFalse(TDbGlob.MatchesPath(CNegative[I], CDeepSync22Rules[I]),
      Format('Rule %s must NOT match %s', [CDeepSync22Rules[I], CNegative[I]]));
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_Glob_DeepLaunchTargetsAndReservedNamesNotBlocked;
begin
  // DeepBase.FS.Glob carries zero default excludes or reserved-device filters.
  Assert.IsTrue(TDbGlob.MatchesPath('C:\Tools\app.exe', '*.exe'));
  Assert.IsTrue(TDbGlob.MatchesPath('C:\Desktop\tool.lnk', '*.lnk'));
  Assert.IsTrue(TDbGlob.MatchesPath('C:\Scripts\run.cmd', '*.cmd'));
  Assert.IsTrue(TDbGlob.MatchesPath('C:\Dir\NUL.txt', '*.txt'));
  Assert.IsTrue(TDbGlob.MatchesPath('C:\Dir\COM1', 'COM1'));
end;

procedure TTestDeepBaseFsScanQuery.Test_Scanner_EmptyLargeDirMixedAndOptionsToggles;
var
  LRoot: string;
  LSub: string;
  LOpts: TDbScanOptions;
  LFiles: Integer;
  LDirs: Integer;
  I: Integer;
begin
  LRoot := MakeTempDir('wp6_scan');
  try
    LOpts := TDbScanOptions.Default;
    LFiles := 0;
    LDirs := 0;
    Assert.IsTrue(ScanDirectory(LRoot, LOpts,
      function(const E: TDbScanEntry): Boolean
      begin
        if E.IsDirectory then Inc(LDirs) else Inc(LFiles);
        Result := True;
      end));
    Assert.AreEqual(0, LFiles);
    Assert.AreEqual(0, LDirs);

    LSub := TPath.Combine(LRoot, 'sub');
    ForceDirectories(LSub);
    for I := 1 to 2000 do
      TFile.WriteAllText(TPath.Combine(LRoot, Format('f%0.4d.txt', [I])), 'x');
    TFile.WriteAllText(TPath.Combine(LSub, 'nested.exe'), 'mz');

    LFiles := 0; LDirs := 0;
    LOpts := TDbScanOptions.Default;
    LOpts.IncludeDirectories := True;
    Assert.IsTrue(ScanDirectory(LRoot, LOpts,
      function(const E: TDbScanEntry): Boolean
      begin
        if E.IsDirectory then Inc(LDirs) else Inc(LFiles);
        Result := True;
      end));
    Assert.AreEqual(2001, LFiles);
    Assert.AreEqual(1, LDirs);

    // Non-recursive, files only
    LFiles := 0; LDirs := 0;
    LOpts := TDbScanOptions.Default;
    LOpts.Recurse := False;
    Assert.IsTrue(ScanDirectory(LRoot, LOpts,
      function(const E: TDbScanEntry): Boolean
      begin
        if E.IsDirectory then Inc(LDirs) else Inc(LFiles);
        Result := True;
      end));
    Assert.AreEqual(2000, LFiles);
    Assert.AreEqual(0, LDirs);
  finally
    SafeDeleteDir(LRoot);
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_Scanner_CancelMidCallbackStopsAndClosesHandle;
var
  LRoot: string;
  LCount: Integer;
  I: Integer;
  LFake: TFakeFsFindBackend;
  LBackend: IDbFsFindBackend;
  LFakeEntries: array[0..4] of TFakeFindEntry;
begin
  LRoot := MakeTempDir('wp6_cancel');
  try
    for I := 1 to 25 do
      TFile.WriteAllText(TPath.Combine(LRoot, Format('item_%d.txt', [I])), 'data');
    LCount := 0;
    Assert.IsFalse(ScanDirectory(LRoot, TDbScanOptions.Default,
      function(const E: TDbScanEntry): Boolean
      begin
        Inc(LCount);
        Result := LCount < 5;
      end));
    Assert.AreEqual(5, LCount);
  finally
    SafeDeleteDir(LRoot);
  end;

  // Verify handle closure count deterministically via fake backend.
  LFake := TFakeFsFindBackend.Create;
  LBackend := LFake;
  try
    for I := 0 to High(LFakeEntries) do
    begin
      LFakeEntries[I].Name := Format('f%d.txt', [I]);
      LFakeEntries[I].Attrs := FILE_ATTRIBUTE_NORMAL;
      LFakeEntries[I].Size := 1;
    end;
    LFake.AddDir('C:\cancel\*', LFakeEntries);
    LCount := 0;
    Assert.IsFalse(ScanDirectoryWithBackend('C:\cancel', TDbScanOptions.Default,
      function(const E: TDbScanEntry): Boolean
      begin
        Inc(LCount);
        Result := LCount < 2;
      end, nil, LBackend));
    Assert.AreEqual(2, LCount);
    Assert.AreEqual(LFake.OpenCount, LFake.CloseCount);
  finally
    LBackend := nil;
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_Scanner_OnError_SkipSubtreeVsAbortAndRootFailure;
var
  LFake: TFakeFsFindBackend;
  LBackend: IDbFsFindBackend;
  LFiles: TList<string>;
  LErrors: TList<string>;
  LOpts: TDbScanOptions;
  LDirEntry: TFakeFindEntry;
  LFileEntry: TFakeFindEntry;
  LMissingRoot: string;
begin
  LFake := TFakeFsFindBackend.Create;
  LBackend := LFake;
  LFiles := TList<string>.Create;
  LErrors := TList<string>.Create;
  try
    LDirEntry.Name := 'blocked'; LDirEntry.Attrs := FILE_ATTRIBUTE_DIRECTORY; LDirEntry.Size := 0;
    LFileEntry.Name := 'ok.txt'; LFileEntry.Attrs := FILE_ATTRIBUTE_NORMAL; LFileEntry.Size := 3;
    LFake.AddDir('C:\root\*', [LDirEntry, LFileEntry]);

    LOpts := TDbScanOptions.Default;
    Assert.IsTrue(ScanDirectoryWithBackend('C:\root', LOpts,
      function(const E: TDbScanEntry): Boolean
      begin
        LFiles.Add(E.Path);
        Result := True;
      end,
      function(const ADir: string; ACode: Cardinal): TDbScanErrorAction
      begin
        LErrors.Add(ADir);
        Result := seaSkipSubtree;
      end,
      LBackend));
    Assert.AreEqual(1, Integer(LErrors.Count));
    Assert.AreEqual(1, Integer(LFiles.Count));
    Assert.AreEqual(LFake.OpenCount, LFake.CloseCount);

    LErrors.Clear;
    Assert.IsFalse(ScanDirectoryWithBackend('C:\root', LOpts,
      nil,
      function(const ADir: string; ACode: Cardinal): TDbScanErrorAction
      begin
        LErrors.Add(ADir);
        Result := seaAbort;
      end,
      LBackend));
    Assert.AreEqual(1, Integer(LErrors.Count));

    LMissingRoot := TPath.Combine(TPath.GetTempPath, 'wp6_missing_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', ''));
    Assert.IsFalse(ScanDirectory(LMissingRoot, LOpts, nil, nil));
  finally
    LBackend := nil;
    LErrors.Free;
    LFiles.Free;
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_Scanner_FakeBackend_LargeFetchFallbackUncAndReserved;
var
  LFake: TFakeFsFindBackend;
  LBackend: IDbFsFindBackend;
  LEntries: TList<string>;
  LRes1, LRes2, LRes3: TFakeFindEntry;
begin
  LFake := TFakeFsFindBackend.Create;
  LBackend := LFake;
  LFake.FailLargeFetch := True;
  LEntries := TList<string>.Create;
  try
    LRes1.Name := 'CON'; LRes1.Attrs := FILE_ATTRIBUTE_NORMAL; LRes1.Size := 1;
    LRes2.Name := 'NUL'; LRes2.Attrs := FILE_ATTRIBUTE_NORMAL; LRes2.Size := 2;
    LRes3.Name := 'COM1'; LRes3.Attrs := FILE_ATTRIBUTE_NORMAL; LRes3.Size := 3;
    LFake.AddDir('\\srv\share\root\*', [LRes1, LRes2, LRes3]);

    Assert.IsTrue(ScanDirectoryWithBackend('\\srv\share\root', TDbScanOptions.Default,
      function(const E: TDbScanEntry): Boolean
      begin
        LEntries.Add(E.Path);
        Result := True;
      end, nil, LBackend));
    Assert.AreEqual(3, Integer(LEntries.Count));
    Assert.AreEqual(2, Integer(LFake.Calls.Count));
    Assert.IsTrue(Pos('2|', LFake.Calls[0]) = 1);
    Assert.IsTrue(Pos('0|', LFake.Calls[1]) = 1);
    Assert.AreEqual(LFake.OpenCount, LFake.CloseCount);
  finally
    LBackend := nil;
    LEntries.Free;
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_Scanner_LongPathExtendedPrefixOver270Chars;
var
  LRoot: string;
  LDeep: string;
  LSeg: string;
  LFile: string;
  LFound: Boolean;
begin
  Assert.IsTrue(FormatWin32ScanPattern('C:\short') = 'C:\short\*');
  Assert.IsTrue(FormatWin32ScanPattern('\\srv\share\' + StringOfChar('a', 260))
    .StartsWith('\\?\UNC\srv\share\'));

  LRoot := MakeTempDir('wp6_long');
  try
    LSeg := StringOfChar('d', 40);
    LDeep := LRoot;
    while Length(LDeep) < 275 do
      LDeep := TPath.Combine(LDeep, LSeg);
    ForceDirectories('\\?\' + LDeep);
    LFile := '\\?\' + TPath.Combine(LDeep, 'deep_target.txt');
    TFile.WriteAllText(LFile, 'ok');

    LFound := False;
    Assert.IsTrue(ScanDirectory(LRoot, TDbScanOptions.Default,
      function(const E: TDbScanEntry): Boolean
      begin
        if SameText(ExtractFileName(E.Path), 'deep_target.txt') then
          LFound := True;
        Result := True;
      end));
    Assert.IsTrue(LFound, 'Scanner must find file beyond 260-char MAX_PATH');
  finally
    if DirectoryExists('\\?\' + LRoot) then
    try
      // Remove deep dirs cleanly via extended prefix
      TDirectory.Delete('\\?\' + LRoot, True);
    except
    end;
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_Scanner_Junctions_NoFollowFollowCycleOutsideAndBroken;
var
  LBase: string;
  LRoot: string;
  LOutside: string;
  LBrokenTarget: string;
  LJOutside: string;
  LJLoop: string;
  LJBroken: string;
  LExitCode: Cardinal;
  LOpts: TDbScanOptions;
  LFoundOutside: Boolean;
  LFoundLoopDir: Boolean;
  LRootFileHits: Integer;
  LOutsideHits: Integer;
  LBrokenErrors: Integer;
begin
  LBase := MakeTempDir('wp6_junc');
  LRoot := TPath.Combine(LBase, 'root');
  LOutside := TPath.Combine(LBase, 'outside');
  LBrokenTarget := TPath.Combine(LBase, 'gone');
  ForceDirectories(LRoot);
  ForceDirectories(LOutside);
  ForceDirectories(LBrokenTarget);
  TFile.WriteAllText(TPath.Combine(LRoot, 'inside.txt'), 'in');
  TFile.WriteAllText(TPath.Combine(LOutside, 'out.txt'), 'out');

  LJOutside := TPath.Combine(LRoot, 'j_out');
  LJLoop := TPath.Combine(LRoot, 'j_loop');
  LJBroken := TPath.Combine(LRoot, 'j_broken');
  try
    Assert.IsTrue(RunCmdSilent(Format('cmd.exe /c mklink /J "%s" "%s"', [LJOutside, LOutside]), LExitCode) and (LExitCode = 0));
    Assert.IsTrue(RunCmdSilent(Format('cmd.exe /c mklink /J "%s" "%s"', [LJLoop, LRoot]), LExitCode) and (LExitCode = 0));
    Assert.IsTrue(RunCmdSilent(Format('cmd.exe /c mklink /J "%s" "%s"', [LJBroken, LBrokenTarget]), LExitCode) and (LExitCode = 0));
    TDirectory.Delete(LBrokenTarget, True);

    // FollowReparsePoints = False: do not descend into junctions.
    LOpts := TDbScanOptions.Default;
    LOpts.IncludeDirectories := True;
    LOpts.FollowReparsePoints := False;
    LFoundOutside := False;
    LFoundLoopDir := False;
    LBrokenErrors := 0;
    Assert.IsTrue(ScanDirectory(LRoot, LOpts,
      function(const E: TDbScanEntry): Boolean
      begin
        if SameText(ExtractFileName(E.Path), 'out.txt') then LFoundOutside := True;
        if E.IsDirectory and SameText(ExtractFileName(E.Path), 'j_loop') then LFoundLoopDir := True;
        Result := True;
      end,
      function(const ADir: string; ACode: Cardinal): TDbScanErrorAction
      begin
        Inc(LBrokenErrors);
        Result := seaSkipSubtree;
      end));
    Assert.IsFalse(LFoundOutside);
    Assert.IsTrue(LFoundLoopDir);
    Assert.AreEqual(0, LBrokenErrors);

    // FollowReparsePoints = True: follow outside once, break self-loop, report broken link.
    LOpts.FollowReparsePoints := True;
    LRootFileHits := 0;
    LOutsideHits := 0;
    LBrokenErrors := 0;
    Assert.IsTrue(ScanDirectory(LRoot, LOpts,
      function(const E: TDbScanEntry): Boolean
      begin
        if SameText(ExtractFileName(E.Path), 'out.txt') then Inc(LOutsideHits);
        if SameText(ExtractFileName(E.Path), 'inside.txt') then Inc(LRootFileHits);
        Result := True;
      end,
      function(const ADir: string; ACode: Cardinal): TDbScanErrorAction
      begin
        if SameText(ExtractFileName(ADir), 'j_broken') then Inc(LBrokenErrors);
        Result := seaSkipSubtree;
      end));
    Assert.AreEqual(1, LRootFileHits, 'Self-loop junction must not re-enumerate inside.txt');
    Assert.AreEqual(1, LOutsideHits, 'Outside junction must enumerate out.txt exactly once');
    Assert.AreEqual(1, LBrokenErrors);
  finally
    RemoveDirectoryW(PWideChar(LJOutside));
    RemoveDirectoryW(PWideChar(LJLoop));
    RemoveDirectoryW(PWideChar(LJBroken));
    SafeDeleteDir(LBase);
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_Ordering_CompareStrVsSqliteUtf8Binary_SurrogateCounterexample;
var
  LConn: TFDConnection;
  LQry: TFDQuery;
  LSqlOrder: TList<string>;
  LUtf16Order: TList<string>;
  LSup: string;
  LPua: string;
  LCjk: string;
begin
  // Supplementary plane U+1F600 (UTF-16: D83D DE00 < E000; UTF-8: F0 9F 98 80 > EE 80 80).
  LSup := #$D83D#$DE00;
  LPua := #$E000;
  LCjk := #$4E2D;
  Assert.IsTrue(CompareStr(LSup, LPua) < 0, 'UTF-16 CompareStr orders U+1F600 before U+E000');

  LConn := TFDConnection.Create(nil);
  LQry := TFDQuery.Create(nil);
  LSqlOrder := TList<string>.Create;
  LUtf16Order := TList<string>.Create;
  try
    LConn.DriverName := 'SQLite';
    LConn.Params.Values['Database'] := ':memory:';
    LConn.Params.Values['OpenMode'] := 'CreateUTF8';
    LConn.Params.Values['StringFormat'] := 'Unicode';
    LConn.Open;
    LQry.Connection := LConn;
    LQry.Open('PRAGMA encoding');
    Assert.IsTrue(SameText(LQry.Fields[0].AsWideString, 'UTF-8'),
      'Expected UTF-8 SQLite encoding, got: ' + LQry.Fields[0].AsWideString);
    LQry.Close;
    LQry.ExecSQL('CREATE TABLE t (p TEXT NOT NULL)');
    LQry.SQL.Text := 'INSERT INTO t (p) VALUES (:p)';
    LQry.Params[0].AsWideString := LSup; LQry.ExecSQL;
    LQry.Params[0].AsWideString := LPua; LQry.ExecSQL;
    LQry.Params[0].AsWideString := LCjk; LQry.ExecSQL;
    LQry.Params[0].AsWideString := 'dir.txt'; LQry.ExecSQL;
    LQry.Params[0].AsWideString := 'dir\a.txt'; LQry.ExecSQL;
    LQry.Params[0].AsWideString := 'Dir\a.txt'; LQry.ExecSQL;

    LQry.Open('SELECT p FROM t ORDER BY p COLLATE BINARY');
    while not LQry.Eof do
    begin
      LSqlOrder.Add(LQry.Fields[0].AsWideString);
      LQry.Next;
    end;

    LUtf16Order.AddRange(LSqlOrder);
    LUtf16Order.Sort(TComparer<string>.Construct(
      function(const L, R: string): Integer
      begin
        Result := CompareStr(L, R);
      end));

    // Prove UTF-8 BINARY reverses U+1F600 vs U+E000 relative to UTF-16 CompareStr.
    Assert.IsTrue(LSqlOrder.IndexOf(LPua) >= 0, 'PUA U+E000 missing from SQLite result');
    Assert.IsTrue(LSqlOrder.IndexOf(LSup) >= 0, 'Supplementary U+1F600 missing from SQLite result');
    Assert.IsTrue(LSqlOrder.IndexOf(LPua) < LSqlOrder.IndexOf(LSup));
    Assert.IsTrue(LUtf16Order.IndexOf(LSup) < LUtf16Order.IndexOf(LPua));
    Assert.IsTrue(LSqlOrder.IndexOf('Dir\a.txt') < LSqlOrder.IndexOf('dir.txt'));
    Assert.IsTrue(LSqlOrder.IndexOf('dir.txt') < LSqlOrder.IndexOf('dir\a.txt'));
  finally
    LUtf16Order.Free;
    LSqlOrder.Free;
    LQry.Free;
    LConn.Free;
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_EverythingIpc_WireSizesAndFileFilter_MatchesDeepLaunch62de6fc1;
begin
  Assert.AreEqual(28, SizeOf(TEverythingIpcQuery2));
  Assert.AreEqual(20, SizeOf(TEverythingIpcList2));
  Assert.AreEqual(8, SizeOf(TEverythingIpcItem2));

  Assert.AreEqual('foo', ApplyEverythingFileFilter('foo', False));
  Assert.AreEqual('file: foo', ApplyEverythingFileFilter('foo', True));
  Assert.AreEqual('file:<a|b>', ApplyEverythingFileFilter('a|b', True));
  Assert.AreEqual('file: bar', ApplyEverythingFileFilter('file: bar', True));
  Assert.AreEqual('folder: baz', ApplyEverythingFileFilter('folder: baz', True));
end;

procedure TTestDeepBaseFsScanQuery.Test_EverythingIpc_ParseList2_Valid5DwordAndEmpty;
var
  LBuf: TBytes;
  LItems: TArray<TDbEverythingItem>;
begin
  LBuf := BuildList2Buffer(
    ['Sub', 'v3_draft.md'],
    ['C:\Docs', 'D:\Scratch'],
    [EVERYTHING_IPC_FOLDER, 0], 3, 1, 0);

  Assert.IsTrue(ParseEverythingIpcList2(LBuf, 10, True, LItems));
  Assert.AreEqual(1, Integer(Length(LItems)));
  Assert.AreEqual('D:\Scratch\v3_draft.md', LItems[0].FullPath);
  Assert.IsFalse(LItems[0].IsFolder);

  Assert.IsTrue(ParseEverythingIpcList2(LBuf, 10, False, LItems));
  Assert.AreEqual(2, Integer(Length(LItems)));
  Assert.IsTrue(LItems[0].IsFolder);
  Assert.AreEqual('C:\Docs\Sub', LItems[0].FullPath);

  // MaxResults = 1 truncates a 2-item reply cleanly.
  Assert.IsTrue(ParseEverythingIpcList2(LBuf, 1, False, LItems));
  Assert.AreEqual(1, Integer(Length(LItems)));

  LBuf := BuildList2Buffer([], [], [], 3);
  Assert.IsTrue(ParseEverythingIpcList2(LBuf, 10, False, LItems));
  Assert.AreEqual(0, Integer(Length(LItems)));
end;

procedure TTestDeepBaseFsScanQuery.Test_EverythingIpc_ParseList2_MalformedTruncatedAndOverflow;
var
  LBuf: TBytes;
  LBadNul: TMemoryStream;
  LItems: TArray<TDbEverythingItem>;
begin
  Assert.IsFalse(ParseEverythingIpcList2Ptr(nil, 20, 10, False, LItems));
  Assert.IsFalse(ParseEverythingIpcList2(nil, 10, False, LItems));

  LBuf := BuildList2Buffer(['a.txt'], ['C:\X'], [0], 3);
  Assert.IsFalse(ParseEverythingIpcList2Ptr(@LBuf[0], 19, 10, False, LItems));
  Assert.AreEqual(0, Integer(Length(LItems)));

  // Wrong RequestFlags = 0
  PCardinal(@LBuf[12])^ := 0;
  Assert.IsFalse(ParseEverythingIpcList2(LBuf, 10, False, LItems));
  PCardinal(@LBuf[12])^ := 3;

  // Overflow NumItems = $FFFFFFFF
  PCardinal(@LBuf[4])^ := $FFFFFFFF;
  Assert.IsFalse(ParseEverythingIpcList2(LBuf, 10, False, LItems));
  PCardinal(@LBuf[4])^ := 1;

  // DataOffset inside header
  PCardinal(@LBuf[24])^ := 4;
  Assert.IsFalse(ParseEverythingIpcList2(LBuf, 10, False, LItems));

  // DataOffset = $FFFFFFFF
  PCardinal(@LBuf[24])^ := $FFFFFFFF;
  Assert.IsFalse(ParseEverythingIpcList2(LBuf, 10, False, LItems));

  // NameLen = $FFFFFFFF
  PCardinal(@LBuf[24])^ := 28;
  PCardinal(@LBuf[28])^ := $FFFFFFFF;
  Assert.IsFalse(ParseEverythingIpcList2(LBuf, 10, False, LItems));

  // Missing trailing NUL in wide string
  LBadNul := TMemoryStream.Create;
  try
    LBadNul.Size := 20 + 8;
    LBadNul.Position := 28;
    WriteIpcWideStr(LBadNul, 'bad', False);
    WriteIpcWideStr(LBadNul, 'C:\X', True);
    LBadNul.Position := 0;
    WriteDWord(LBadNul, 1); WriteDWord(LBadNul, 1); WriteDWord(LBadNul, 0);
    WriteDWord(LBadNul, 3); WriteDWord(LBadNul, 1);
    WriteDWord(LBadNul, 0); WriteDWord(LBadNul, 28);
    SetLength(LBuf, LBadNul.Size);
    Move(LBadNul.Memory^, LBuf[0], LBadNul.Size);
    Assert.IsFalse(ParseEverythingIpcList2(LBuf, 10, False, LItems));
  finally
    LBadNul.Free;
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_EverythingIpc_LiveMock_RoundTripFileFilterEmptyAndMalformed;
var
  LSrv: TMockIpcServerThread;
  LHwnd: HWND;
  LItems: TArray<TDbEverythingItem>;
  LErr: Cardinal;
begin
  LSrv := TMockIpcServerThread.Create(msmEchoValid);
  try
    LHwnd := LSrv.WaitReady;
    Assert.IsTrue(LHwnd <> 0, 'msmEchoValid WaitReady returned 0');
    Assert.IsTrue(QueryEverythingWindow(LHwnd, 'alpha|beta', 10, 1000, True, LItems, LErr),
      Format('msmEchoValid failed: err=%d hwnd=%d', [LErr, LHwnd]));
    Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_OK), LErr);
    Assert.AreEqual('file:<alpha|beta>', LSrv.LastQueryText);
    Assert.AreEqual(1, Integer(Length(LItems)));
  finally
    LSrv.Free;
  end;

  LSrv := TMockIpcServerThread.Create(msmEmpty);
  try
    LHwnd := LSrv.WaitReady;
    Assert.IsTrue(LHwnd <> 0, 'msmEmpty WaitReady returned 0');
    Assert.IsTrue(QueryEverythingWindow(LHwnd, 'nothing', 10, 1000, False, LItems, LErr),
      Format('msmEmpty failed: err=%d hwnd=%d', [LErr, LHwnd]));
    Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_OK), LErr);
    Assert.AreEqual(0, Integer(Length(LItems)));
  finally
    LSrv.Free;
  end;

  LSrv := TMockIpcServerThread.Create(msmMalformed);
  try
    LHwnd := LSrv.WaitReady;
    Assert.IsTrue(LHwnd <> 0, 'msmMalformed WaitReady returned 0');
    Assert.IsFalse(QueryEverythingWindow(LHwnd, 'bad', 10, 1000, False, LItems, LErr),
      Format('msmMalformed unexpectedly succeeded: err=%d hwnd=%d', [LErr, LHwnd]));
    Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_MALFORMED_REPLY), LErr);
    Assert.AreEqual(0, Integer(Length(LItems)));
  finally
    LSrv.Free;
  end;

  // Post-send asynchronous reply exercises MsgWaitForMultipleObjectsEx + PeekMessageW loop.
  LSrv := TMockIpcServerThread.Create(msmAsyncReply);
  try
    LHwnd := LSrv.WaitReady;
    Assert.IsTrue(LHwnd <> 0, 'msmAsyncReply WaitReady returned 0');
    Assert.IsTrue(QueryEverythingWindow(LHwnd, 'async-q', 10, 1000, False, LItems, LErr),
      Format('msmAsyncReply failed: err=%d hwnd=%d', [LErr, LHwnd]));
    Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_OK), LErr);
    Assert.AreEqual(1, Integer(Length(LItems)));
    Assert.AreEqual('C:\Async\async-q.async', LItems[0].FullPath);
  finally
    LSrv.Free;
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_EverythingIpc_LiveMock_TimeoutLateReplyAndTargetExit;
var
  LSrv: TMockIpcServerThread;
  LHwnd: HWND;
  LItems: TArray<TDbEverythingItem>;
  LErr: Cardinal;
begin
  // Delayed reply past deadline returns TIMEOUT; late reply hits destroyed window safely.
  LSrv := TMockIpcServerThread.Create(msmDelay, 350);
  try
    LHwnd := LSrv.WaitReady;
    Assert.IsFalse(QueryEverythingWindow(LHwnd, 'slow', 10, 80, False, LItems, LErr));
    Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_TIMEOUT), LErr);
    Sleep(420);
  finally
    LSrv.Free;
  end;

  // Target window destroyed during SendMessageTimeoutW returns NOT_RUNNING or TIMEOUT cleanly.
  LSrv := TMockIpcServerThread.Create(msmDestroyOnReceive);
  try
    LHwnd := LSrv.WaitReady;
    Assert.IsFalse(QueryEverythingWindow(LHwnd, 'die', 10, 500, False, LItems, LErr));
    Assert.IsTrue((LErr = DB_EVERYTHING_ERR_NOT_RUNNING) or (LErr = DB_EVERYTHING_ERR_TIMEOUT));
  finally
    LSrv.Free;
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_EverythingIpc_LiveMock_ConcurrencyAndSameThreadReentry;
var
  LSrv: TMockIpcServerThread;
  LHwnd: HWND;
  LC1, LC2: TClientQueryThread;
  LClass: string;
  LWc: TWndClassExW;
  LOuter: HWND;
  LState: TMockServerState;
  LItems: TArray<TDbEverythingItem>;
  LErr: Cardinal;
begin
  // 2 concurrent client threads hitting mock server thread.
  LSrv := TMockIpcServerThread.Create(msmEchoValid);
  try
    LHwnd := LSrv.WaitReady;
    LC1 := TClientQueryThread.Create(LHwnd, 't1', 10);
    LC2 := TClientQueryThread.Create(LHwnd, 't2', 10);
    try
      LC1.Start;
      LC2.Start;
      LC1.WaitFor;
      LC2.WaitFor;
      Assert.AreEqual(10, LC1.Succeeded);
      Assert.AreEqual(0, LC1.Mismatches);
      Assert.AreEqual(10, LC2.Succeeded);
      Assert.AreEqual(0, LC2.Mismatches);
    finally
      LC2.Free;
      LC1.Free;
    end;

    // Same-thread re-entrancy: outer mock window triggers nested query to LSrv.
    LClass := 'DbWp6Reent_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '').Replace('-', '');
    LWc := Default(TWndClassExW);
    LWc.cbSize := SizeOf(LWc);
    LWc.lpfnWndProc := @MockServerWndProc;
    LWc.hInstance := HInstance;
    LWc.lpszClassName := PWideChar(LClass);
    Assert.IsTrue(RegisterClassExW(LWc) <> 0);
    try
      LOuter := CreateWindowExW(0, PWideChar(LClass), '', 0,
        0, 0, 0, 0, HWND_MESSAGE, 0, HInstance, nil);
      Assert.IsTrue(LOuter <> 0);
      try
        LState := Default(TMockServerState);
        LState.Mode := msmReentrant;
        LState.NestedQueryTarget := LHwnd;
        SetWindowLongPtrW(LOuter, GWLP_USERDATA, LONG_PTR(@LState));
        Assert.IsTrue(QueryEverythingWindow(LOuter, 'outer-token', 10, 1000, False, LItems, LErr));
        Assert.IsTrue(LState.NestedOk);
        Assert.AreEqual(2, LState.NestedItemCount);
        Assert.AreEqual(1, Integer(Length(LItems)));
        Assert.AreEqual('outer-token.txt', LItems[0].Name);
      finally
        SetWindowLongPtrW(LOuter, GWLP_USERDATA, 0);
        DestroyWindow(LOuter);
      end;
    finally
      UnregisterClassW(PWideChar(LClass), HInstance);
    end;
  finally
    LSrv.Free;
  end;
end;

procedure TTestDeepBaseFsScanQuery.Test_EverythingIpc_Guards_NotRunningInvalidArgsAndLengthLimits;
var
  LItems: TArray<TDbEverythingItem>;
  LErr: Cardinal;
begin
  Assert.IsFalse(QueryEverythingWindow(0, 'abc', 10, 100, False, LItems, LErr));
  Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_NOT_RUNNING), LErr);

  Assert.IsFalse(QueryEverythingWindow(1, '', 10, 100, False, LItems, LErr));
  Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_INVALID_ARGS), LErr);

  Assert.IsFalse(QueryEverythingWindow(1, 'abc', 0, 100, False, LItems, LErr));
  Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_INVALID_ARGS), LErr);

  Assert.IsFalse(QueryEverythingWindow(1, 'abc', DB_EVERYTHING_MAX_RESULTS_CAP + 1, 100, False, LItems, LErr));
  Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_INVALID_ARGS), LErr);

  Assert.IsFalse(QueryEverythingWindow(1, StringOfChar('a', DB_EVERYTHING_MAX_QUERY_CHARS + 1),
    10, 100, False, LItems, LErr));
  Assert.AreEqual(Cardinal(DB_EVERYTHING_ERR_QUERY_TOO_LONG), LErr);
end;

procedure TTestDeepBaseFsScanQuery.Test_Boundary_GlobPureRtl_PlatformZeroFileWatcherDllOrPointer;
const
  CGlobForbidden: array[0..5] of string = (
    '\bWinapi\.', '\bVcl\.', '\bFMX\.', '\bSystem\.Masks\b', '\bFileWatcher\b', '\bPointer\b'
  );
  CPlatForbidden: array[0..7] of string = (
    '\bVcl\.Forms\b', '\bFMX\.', '\bDeepBase\.FileWatcher\b', '\bDeepBase\.LLM',
    '\bDeepBase\.Browser', '\bEverything64\.dll\b', '\bEverything\.dll\b', '\bPointer\b'
  );
var
  LRoot: string;
  LGlobCode: string;
  LScanCode: string;
  LIpcCode: string;
  LPat: string;
begin
  LRoot := FindRepoRoot;
  LGlobCode := StripCommentsAndStrings(
    TFile.ReadAllText(TPath.Combine(LRoot, 'Core\DeepBase.FS.Glob.pas'), TEncoding.UTF8));
  for LPat in CGlobForbidden do
    Assert.IsFalse(TRegEx.IsMatch(LGlobCode, LPat, [roIgnoreCase]), 'Glob boundary hit: ' + LPat);

  LScanCode := StripCommentsAndStrings(
    TFile.ReadAllText(TPath.Combine(LRoot, 'Features\DeepBase.FS.FastScanner.pas'), TEncoding.UTF8));
  LIpcCode := StripCommentsAndStrings(
    TFile.ReadAllText(TPath.Combine(LRoot, 'Features\DeepBase.Everything.Ipc.pas'), TEncoding.UTF8));
  for LPat in CPlatForbidden do
  begin
    Assert.IsFalse(TRegEx.IsMatch(LScanCode, LPat, [roIgnoreCase]), 'FastScanner boundary hit: ' + LPat);
    Assert.IsFalse(TRegEx.IsMatch(LIpcCode, LPat, [roIgnoreCase]), 'Everything.Ipc boundary hit: ' + LPat);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDeepBaseFsScanQuery);

end.

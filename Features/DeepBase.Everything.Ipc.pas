unit DeepBase.Everything.Ipc;

{ ============================================================================
  DeepBase.Everything.Ipc - Synchronous IPC-only Everything QUERY2W Client

  Contract (WO-20261220-DEEPBASE-FS-SCAN-QUERY + DeepLaunch @ 62de6fc1):
    - Lives in DeepBasePlatform.dpk; zero DLL fallback, zero FileWatcher coupling.
    - Wire layout matches live Everything.exe QUERY2W responses:
      * TEverythingIpcQuery2 = 7 DWORDs (28 bytes), ReplyHwnd stays 32-bit DWORD.
      * TEverythingIpcList2  = 5 DWORDs (20 bytes):
          TotItems, NumItems, Offset, RequestFlags, SortType.
        (NOT v1's 7-DWORD header.)
      * TEverythingIpcItem2  = 2 DWORDs (8 bytes): Flags, DataOffset.
    - Validates RequestFlags includes NAME | PATH; distinguishes valid empty
      results (True, nil) from malformed/truncated replies (False, nil).
    - Checked UInt64 arithmetic on every offset/length and trailing NUL checks.
    - Dedicated message-only window + unique ReplyCopyDataMessage per request.
    - Single total deadline shared across SendMessageTimeoutW and reply wait.
    - ApplyEverythingFileFilter matches DeepLaunch @ 62de6fc1 'file:' semantics.
    - Note: synchronous up to TimeoutMs; avoid calling on interactive UI threads.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.SyncObjs,
  System.Math
  {$IFDEF MSWINDOWS}
  , Winapi.Windows,
  Winapi.Messages
  {$ENDIF};

const
  EVERYTHING_IPC_WNDCLASS = 'EVERYTHING_TASKBAR_NOTIFICATION';
  EVERYTHING_IPC_COPYDATA_QUERY2W = 18;
  EVERYTHING_IPC_QUERY2_REQUEST_NAME = $00000001;
  EVERYTHING_IPC_QUERY2_REQUEST_PATH = $00000002;
  EVERYTHING_IPC_SORT_NAME_ASCENDING = 1;
  EVERYTHING_IPC_FOLDER = $00000001;

  DB_EVERYTHING_MAX_RESULTS_CAP = 65536;
  DB_EVERYTHING_MAX_QUERY_CHARS = 32768;

  DB_EVERYTHING_ERR_OK = 0;
  DB_EVERYTHING_ERR_INVALID_ARGS = 87;
  DB_EVERYTHING_ERR_NOT_RUNNING = 1062;
  DB_EVERYTHING_ERR_TIMEOUT = 1460;
  DB_EVERYTHING_ERR_MALFORMED_REPLY = 13;
  DB_EVERYTHING_ERR_QUERY_TOO_LONG = 206;
  DB_EVERYTHING_ERR_WINDOW_CREATE_FAILED = 1400;
  DB_EVERYTHING_ERR_HWND_EXCEEDS_DWORD = 534;
  DB_EVERYTHING_ERR_UNSUPPORTED = 50;

type
  TDbEverythingItem = record
    Name: string;
    FolderPath: string;
    FullPath: string;
    IsFolder: Boolean;
    class function Create(const AName, AFolderPath: string;
      AIsFolder: Boolean): TDbEverythingItem; static;
  end;

  // Wire format per Everything IPC QUERY2W spec (ReplyHwnd is 32-bit even on Win64).
  TEverythingIpcQuery2 = packed record
    ReplyHwnd: Cardinal;
    ReplyCopyDataMessage: Cardinal;
    SearchFlags: Cardinal;
    Offset: Cardinal;
    MaxResults: Cardinal;
    RequestFlags: Cardinal;
    SortType: Cardinal;
  end;

  // Wire format per live Everything IPC EVERYTHING_IPC_LIST2 spec:
  // 5 DWORDs = 20 bytes (v1 EVERYTHING_IPC_LIST had 7 DWORDs).
  TEverythingIpcList2 = packed record
    TotItems: Cardinal;
    NumItems: Cardinal;
    Offset: Cardinal;
    RequestFlags: Cardinal;
    SortType: Cardinal;
  end;
  PEverythingIpcList2 = ^TEverythingIpcList2;

  TEverythingIpcItem2 = packed record
    Flags: Cardinal;
    DataOffset: Cardinal;
  end;
  PEverythingIpcItem2 = ^TEverythingIpcItem2;

function IsEverythingIpcAvailable: Boolean;
function ApplyEverythingFileFilter(const Query: string; SkipFolders: Boolean): string;
function ParseEverythingIpcList2Ptr(const Data: PByte; DataSize: Cardinal;
  MaxResults: Cardinal; SkipFolders: Boolean;
  out Items: TArray<TDbEverythingItem>): Boolean;
function ParseEverythingIpcList2(const Data: TBytes; MaxResults: Cardinal;
  SkipFolders: Boolean; out Items: TArray<TDbEverythingItem>): Boolean;
function QueryEverything(const Query: string; MaxResults: Cardinal;
  TimeoutMs: Cardinal; out Items: TArray<TDbEverythingItem>;
  out ErrorCode: Cardinal): Boolean;
function QueryEverythingEx(const Query: string; MaxResults: Cardinal;
  TimeoutMs: Cardinal; SkipFolders: Boolean;
  out Items: TArray<TDbEverythingItem>; out ErrorCode: Cardinal): Boolean;
{$IFDEF MSWINDOWS}
function QueryEverythingWindow(TargetHwnd: HWND; const Query: string;
  MaxResults: Cardinal; TimeoutMs: Cardinal; SkipFolders: Boolean;
  out Items: TArray<TDbEverythingItem>; out ErrorCode: Cardinal): Boolean;
{$ENDIF}

implementation

const
  IPC_RECEIVER_CLASS = 'DeepBaseEverythingIpcReceiver';
  REQ_NAME_AND_PATH = EVERYTHING_IPC_QUERY2_REQUEST_NAME or EVERYTHING_IPC_QUERY2_REQUEST_PATH;
  INITIAL_REPLY_MSG_ID = $44424900; // 'DBI'#0

var
  GNextReplyMsgId: Integer = INITIAL_REPLY_MSG_ID;
  {$IFDEF MSWINDOWS}
  GClassLock: TCriticalSection = nil;
  GClassRegistered: Boolean = False;
  {$ENDIF}

{ TDbEverythingItem }

class function TDbEverythingItem.Create(const AName, AFolderPath: string;
  AIsFolder: Boolean): TDbEverythingItem;
begin
  Result.Name := AName;
  Result.FolderPath := AFolderPath;
  Result.IsFolder := AIsFolder;
  if (AFolderPath <> '') and (AName <> '') then
    Result.FullPath := IncludeTrailingPathDelimiter(AFolderPath) + AName
  else if AName <> '' then
    Result.FullPath := AName
  else
    Result.FullPath := AFolderPath;
end;

function ApplyEverythingFileFilter(const Query: string; SkipFolders: Boolean): string;
var
  LLower: string;
begin
  Result := Trim(Query);
  if (Result = '') or (not SkipFolders) then
    Exit;
  LLower := LowerCase(Result);
  if (Pos('file:', LLower) = 0) and (Pos('folder:', LLower) = 0) then
  begin
    if Pos('|', Result) > 0 then
      Result := 'file:<' + Result + '>'
    else
      Result := 'file: ' + Result;
  end;
end;

function ParseEverythingIpcList2Ptr(const Data: PByte; DataSize: Cardinal;
  MaxResults: Cardinal; SkipFolders: Boolean;
  out Items: TArray<TDbEverythingItem>): Boolean;
var
  LHeader: PEverythingIpcList2;
  LSize64: UInt64;
  LHeaderSize: UInt64;
  LCount: UInt64;
  LMaxCap: UInt64;
  LItemsBytes: UInt64;
  LDataStart: UInt64;
  LBase: NativeUInt;
  LItemsBase: NativeUInt;
  I: UInt64;
  LItemPtr: PEverythingIpcItem2;
  LOff64: UInt64;
  LByteLen: UInt64;
  LNameLen: Cardinal;
  LPathLen: Cardinal;
  LNamePtr: PWideChar;
  LPathPtr: PWideChar;
  LNameStr: string;
  LPathStr: string;
  LIsFolder: Boolean;
  LResults: TArray<TDbEverythingItem>;
  LOutCount: Integer;
begin
  Items := nil;
  LResults := nil;
  if (Data = nil) or (DataSize < SizeOf(TEverythingIpcList2)) then
    Exit(False);

  LSize64 := DataSize;
  LHeaderSize := SizeOf(TEverythingIpcList2);
  LHeader := PEverythingIpcList2(Data);
  if (LHeader^.RequestFlags and REQ_NAME_AND_PATH) <> REQ_NAME_AND_PATH then
    Exit(False);

  LCount := LHeader^.NumItems;
  if LCount = 0 then
    Exit(True);

  LMaxCap := Min(Max(UInt64(MaxResults), UInt64(4096)), UInt64(DB_EVERYTHING_MAX_RESULTS_CAP));
  if LCount > LMaxCap then
    Exit(False);

  LItemsBytes := LCount * UInt64(SizeOf(TEverythingIpcItem2));
  if (LItemsBytes > LSize64) or (LHeaderSize > LSize64 - LItemsBytes) then
    Exit(False);
  LDataStart := LHeaderSize + LItemsBytes;

  LBase := NativeUInt(Data);
  LItemsBase := LBase + NativeUInt(LHeaderSize);
  SetLength(LResults, Integer(Min(LCount, Max(UInt64(MaxResults), UInt64(1)))));
  LOutCount := 0;

  for I := 0 to LCount - 1 do
  begin
    LItemPtr := PEverythingIpcItem2(LItemsBase + NativeUInt(I) * SizeOf(TEverythingIpcItem2));
    LOff64 := LItemPtr^.DataOffset;
    if (LOff64 < LDataStart) or (LOff64 > LSize64) or
       (UInt64(SizeOf(Cardinal)) > LSize64 - LOff64) then
      Exit(False);

    LNameLen := PCardinal(LBase + NativeUInt(LOff64))^;
    Inc(LOff64, SizeOf(Cardinal));
    if LNameLen > (High(Integer) div 4) then
      Exit(False);
    LByteLen := (UInt64(LNameLen) + 1) * SizeOf(WideChar);
    if (LOff64 > LSize64) or (LByteLen > LSize64 - LOff64) then
      Exit(False);
    LNamePtr := PWideChar(LBase + NativeUInt(LOff64));
    if LNamePtr[LNameLen] <> #0 then
      Exit(False);
    Inc(LOff64, LByteLen);

    if (LOff64 > LSize64) or (UInt64(SizeOf(Cardinal)) > LSize64 - LOff64) then
      Exit(False);
    LPathLen := PCardinal(LBase + NativeUInt(LOff64))^;
    Inc(LOff64, SizeOf(Cardinal));
    if LPathLen > (High(Integer) div 4) then
      Exit(False);
    LByteLen := (UInt64(LPathLen) + 1) * SizeOf(WideChar);
    if (LOff64 > LSize64) or (LByteLen > LSize64 - LOff64) then
      Exit(False);
    LPathPtr := PWideChar(LBase + NativeUInt(LOff64));
    if LPathPtr[LPathLen] <> #0 then
      Exit(False);

    LIsFolder := (LItemPtr^.Flags and EVERYTHING_IPC_FOLDER) <> 0;
    if (SkipFolders and LIsFolder) or
       ((MaxResults > 0) and (Cardinal(LOutCount) >= MaxResults)) then
      Continue;

    SetString(LNameStr, LNamePtr, Integer(LNameLen));
    SetString(LPathStr, LPathPtr, Integer(LPathLen));
    if (LNameStr <> '') or (LPathStr <> '') then
    begin
      if LOutCount >= Length(LResults) then
        SetLength(LResults, LOutCount + 64);
      LResults[LOutCount] := TDbEverythingItem.Create(LNameStr, LPathStr, LIsFolder);
      Inc(LOutCount);
    end;
  end;

  SetLength(LResults, LOutCount);
  Items := LResults;
  Result := True;
end;

function ParseEverythingIpcList2(const Data: TBytes; MaxResults: Cardinal;
  SkipFolders: Boolean; out Items: TArray<TDbEverythingItem>): Boolean;
begin
  if Length(Data) = 0 then
  begin
    Items := nil;
    Exit(False);
  end;
  Result := ParseEverythingIpcList2Ptr(
    @Data[0], Cardinal(Length(Data)), MaxResults, SkipFolders, Items);
end;

{$IFDEF MSWINDOWS}
type
  TEverythingIpcContext = record
    Received: Boolean;
    ParseOk: Boolean;
    ExpectedMsgId: Cardinal;
    SkipFolders: Boolean;
    MaxResults: Cardinal;
    Items: TArray<TDbEverythingItem>;
  end;
  PEverythingIpcContext = ^TEverythingIpcContext;

function IpcReceiverWndProc(AHwnd: HWND; AMsg: UINT; AWParam: WPARAM;
  ALParam: LPARAM): LRESULT; stdcall;
var
  LCtx: PEverythingIpcContext;
  LCds: PCopyDataStruct;
begin
  if AMsg = WM_COPYDATA then
  begin
    LCtx := PEverythingIpcContext(GetWindowLongPtrW(AHwnd, GWLP_USERDATA));
    LCds := PCopyDataStruct(ALParam);
    if (LCtx <> nil) and (LCds <> nil) and
       (LCds^.dwData = NativeUInt(LCtx^.ExpectedMsgId)) then
    begin
      LCtx^.ParseOk := ParseEverythingIpcList2Ptr(
        PByte(LCds^.lpData), LCds^.cbData,
        LCtx^.MaxResults, LCtx^.SkipFolders, LCtx^.Items);
      LCtx^.Received := True;
      Exit(1);
    end;
  end;
  Result := DefWindowProcW(AHwnd, AMsg, AWParam, ALParam);
end;

function EnsureReceiverClass: Boolean;
var
  LWndClass: TWndClassExW;
begin
  GClassLock.Enter;
  try
    if GClassRegistered then
      Exit(True);
    LWndClass := Default(TWndClassExW);
    if GetClassInfoExW(HInstance, IPC_RECEIVER_CLASS, LWndClass) then
    begin
      GClassRegistered := True;
      Exit(True);
    end;
    LWndClass.cbSize := SizeOf(TWndClassExW);
    LWndClass.lpfnWndProc := @IpcReceiverWndProc;
    LWndClass.hInstance := HInstance;
    LWndClass.lpszClassName := IPC_RECEIVER_CLASS;
    GClassRegistered := RegisterClassExW(LWndClass) <> 0;
    Result := GClassRegistered;
  finally
    GClassLock.Leave;
  end;
end;

function NextReplyMsgId: Cardinal;
var
  LRaw: Integer;
begin
  LRaw := TInterlocked.Increment(GNextReplyMsgId);
  Result := Cardinal(LRaw);
  if Result = 0 then
    Result := Cardinal(TInterlocked.Increment(GNextReplyMsgId));
end;

function IsEverythingIpcAvailable: Boolean;
begin
  Result := FindWindowW(EVERYTHING_IPC_WNDCLASS, nil) <> 0;
end;

function QueryEverythingWindow(TargetHwnd: HWND; const Query: string;
  MaxResults: Cardinal; TimeoutMs: Cardinal; SkipFolders: Boolean;
  out Items: TArray<TDbEverythingItem>; out ErrorCode: Cardinal): Boolean;
var
  LSearchText: string;
  LPayloadBytes: UInt64;
  LQueryBytes: TBytes;
  LQuery: TEverythingIpcQuery2;
  LReplyHwnd: HWND;
  LReplyMsgId: Cardinal;
  LCtx: TEverythingIpcContext;
  LCds: TCopyDataStruct;
  LRes: DWORD_PTR;
  LDeadline: UInt64;
  LNow: UInt64;
  LRemMs: Cardinal;
  LMsg: TMsg;
begin
  Items := nil;
  ErrorCode := DB_EVERYTHING_ERR_OK;
  LSearchText := Trim(Query);
  if (LSearchText = '') or (MaxResults = 0) or (MaxResults > DB_EVERYTHING_MAX_RESULTS_CAP) then
  begin
    ErrorCode := DB_EVERYTHING_ERR_INVALID_ARGS;
    Exit(False);
  end;
  if Length(LSearchText) > DB_EVERYTHING_MAX_QUERY_CHARS then
  begin
    ErrorCode := DB_EVERYTHING_ERR_QUERY_TOO_LONG;
    Exit(False);
  end;
  if (TargetHwnd = 0) or (not IsWindow(TargetHwnd)) then
  begin
    ErrorCode := DB_EVERYTHING_ERR_NOT_RUNNING;
    Exit(False);
  end;
  if not EnsureReceiverClass then
  begin
    ErrorCode := DB_EVERYTHING_ERR_WINDOW_CREATE_FAILED;
    Exit(False);
  end;

  LSearchText := ApplyEverythingFileFilter(LSearchText, SkipFolders);
  if Length(LSearchText) > (DB_EVERYTHING_MAX_QUERY_CHARS + 16) then
  begin
    ErrorCode := DB_EVERYTHING_ERR_QUERY_TOO_LONG;
    Exit(False);
  end;
  LPayloadBytes := UInt64(SizeOf(TEverythingIpcQuery2)) +
    (UInt64(Length(LSearchText)) + 1) * SizeOf(WideChar);
  if LPayloadBytes > $7FFFFFFF then
  begin
    ErrorCode := DB_EVERYTHING_ERR_QUERY_TOO_LONG;
    Exit(False);
  end;

  if TimeoutMs = 0 then
    TimeoutMs := 400;

  LReplyHwnd := CreateWindowExW(0, IPC_RECEIVER_CLASS, '', 0,
    0, 0, 0, 0, HWND_MESSAGE, 0, HInstance, nil);
  if LReplyHwnd = 0 then
  begin
    ErrorCode := DB_EVERYTHING_ERR_WINDOW_CREATE_FAILED;
    Exit(False);
  end;
  try
    // QUERY2 wire field ReplyHwnd is 32-bit even on Win64; refuse truncated handles.
    if NativeUInt(LReplyHwnd) > $FFFFFFFF then
    begin
      ErrorCode := DB_EVERYTHING_ERR_HWND_EXCEEDS_DWORD;
      Exit(False);
    end;

    LReplyMsgId := NextReplyMsgId;
    LCtx := Default(TEverythingIpcContext);
    LCtx.ExpectedMsgId := LReplyMsgId;
    LCtx.SkipFolders := SkipFolders;
    LCtx.MaxResults := MaxResults;
    SetWindowLongPtrW(LReplyHwnd, GWLP_USERDATA, LONG_PTR(@LCtx));
    // Refresh the calling thread's Win32 message queue timestamp (timeLastRead)
    // so Everything.exe's reply SendMessageTimeoutW(..., SMTO_ABORTIFHUNG) never
    // treats a console/worker thread idle for >5s as hung.
    PeekMessageW(LMsg, LReplyHwnd, 0, 0, PM_NOREMOVE);

    SetLength(LQueryBytes, Integer(LPayloadBytes));
    FillChar(LQueryBytes[0], Length(LQueryBytes), 0);
    LQuery := Default(TEverythingIpcQuery2);
    LQuery.ReplyHwnd := Cardinal(NativeUInt(LReplyHwnd));
    LQuery.ReplyCopyDataMessage := LReplyMsgId;
    LQuery.MaxResults := MaxResults;
    LQuery.RequestFlags := REQ_NAME_AND_PATH;
    LQuery.SortType := EVERYTHING_IPC_SORT_NAME_ASCENDING;
    Move(LQuery, LQueryBytes[0], SizeOf(LQuery));
    if Length(LSearchText) > 0 then
      Move(PWideChar(LSearchText)^, LQueryBytes[SizeOf(LQuery)],
        Length(LSearchText) * SizeOf(WideChar));

    LCds := Default(TCopyDataStruct);
    LCds.dwData := EVERYTHING_IPC_COPYDATA_QUERY2W;
    LCds.cbData := Cardinal(Length(LQueryBytes));
    LCds.lpData := @LQueryBytes[0];

    LDeadline := GetTickCount64 + UInt64(TimeoutMs);
    LNow := GetTickCount64;
    if LNow >= LDeadline then
    begin
      ErrorCode := DB_EVERYTHING_ERR_TIMEOUT;
      Exit(False);
    end;
    LRemMs := Cardinal(LDeadline - LNow);

    LRes := 0;
    if SendMessageTimeoutW(TargetHwnd, WM_COPYDATA, WPARAM(LReplyHwnd),
      LPARAM(@LCds), SMTO_ABORTIFHUNG, LRemMs, @LRes) = 0 then
    begin
      if not IsWindow(TargetHwnd) then
        ErrorCode := DB_EVERYTHING_ERR_NOT_RUNNING
      else
        ErrorCode := DB_EVERYTHING_ERR_TIMEOUT;
      Exit(False);
    end;

    while not LCtx.Received do
    begin
      while PeekMessageW(LMsg, LReplyHwnd, 0, 0, PM_REMOVE) do
      begin
        TranslateMessage(LMsg);
        DispatchMessageW(LMsg);
        if LCtx.Received then
          Break;
      end;
      if LCtx.Received then
        Break;
      LNow := GetTickCount64;
      if LNow >= LDeadline then
        Break;
      LRemMs := Cardinal(LDeadline - LNow);
      MsgWaitForMultipleObjectsEx(0, PHandle(nil)^, LRemMs,
        QS_SENDMESSAGE or QS_POSTMESSAGE, 0);
    end;

    if not LCtx.Received then
    begin
      ErrorCode := DB_EVERYTHING_ERR_TIMEOUT;
      Exit(False);
    end;
    if not LCtx.ParseOk then
    begin
      ErrorCode := DB_EVERYTHING_ERR_MALFORMED_REPLY;
      Exit(False);
    end;
    Items := LCtx.Items;
    Result := True;
  finally
    SetWindowLongPtrW(LReplyHwnd, GWLP_USERDATA, 0);
    DestroyWindow(LReplyHwnd);
  end;
end;

function QueryEverythingEx(const Query: string; MaxResults: Cardinal;
  TimeoutMs: Cardinal; SkipFolders: Boolean;
  out Items: TArray<TDbEverythingItem>; out ErrorCode: Cardinal): Boolean;
var
  LTarget: HWND;
begin
  LTarget := FindWindowW(EVERYTHING_IPC_WNDCLASS, nil);
  if LTarget = 0 then
  begin
    Items := nil;
    ErrorCode := DB_EVERYTHING_ERR_NOT_RUNNING;
    Exit(False);
  end;
  Result := QueryEverythingWindow(
    LTarget, Query, MaxResults, TimeoutMs, SkipFolders, Items, ErrorCode);
end;
{$ELSE}
function IsEverythingIpcAvailable: Boolean;
begin
  Result := False;
end;

function QueryEverythingEx(const Query: string; MaxResults: Cardinal;
  TimeoutMs: Cardinal; SkipFolders: Boolean;
  out Items: TArray<TDbEverythingItem>; out ErrorCode: Cardinal): Boolean;
begin
  Items := nil;
  ErrorCode := DB_EVERYTHING_ERR_UNSUPPORTED;
  Result := False;
end;
{$ENDIF}

function QueryEverything(const Query: string; MaxResults: Cardinal;
  TimeoutMs: Cardinal; out Items: TArray<TDbEverythingItem>;
  out ErrorCode: Cardinal): Boolean;
begin
  Result := QueryEverythingEx(Query, MaxResults, TimeoutMs, False, Items, ErrorCode);
end;

{$IFDEF MSWINDOWS}
initialization
  GClassLock := TCriticalSection.Create;

finalization
  GClassLock.Free;
{$ENDIF}

end.

unit IndexSvc.RpcServer;

{ ============================================================================
  IndexSvc.RpcServer - Dual-Queue Read-Only Overlapped RPC Server

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.4 & 3.5):
    - Separate fast interactive queue (hello/search) and bulk stream queue
      (scan_tree/changes/stats) with bounded concurrency.
    - First pipe instance ALWAYS passes FILE_FLAG_FIRST_PIPE_INSTANCE.
    - Strictly enforces bounded hello read (<= 16 KiB, <= 1000ms) BEFORE
      ImpersonateAndCaptureCallerToken; rejects incompatible proto_ver and
      aborts immediately if impersonation fails (never queries as SYSTEM).
    - 5 read-only RPCs: hello, search, scan_tree, changes, stats.
      Zero total_count in search, zero reclaimable_bytes in stats.
    - Backpressure via blocking Overlapped writes keeps 500k streams O(batch).
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.SyncObjs,
  System.Generics.Collections,
  System.Generics.Defaults,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.IPC.NamedPipe,
  IndexSvc.Engine;

const
  DB_SVC_VERSION_STR = '1.0.0';
  DB_RPC_FAST_WORKERS = 4;
  DB_RPC_BULK_WORKERS = 2;
  DB_BULK_TOTAL_TIMEOUT_MS = 180000;

type
  TDbIndexRpcServer = class
  private
    FPipeName: string;
    FServerMode: TDbFsServerMode;
    FStopEvent: THandle;
    FChecker: IDbVisibilityChecker;
    FVolumesLock: TCriticalSection;
    FVolumes: TList<TDbVolumeIndexEngine>;
    FWorkers: TList<TThread>;
    FActiveFast: Integer;
    FActiveBulk: Integer;
    function FindVolumeForPath(const Path: string): TDbVolumeIndexEngine;
    function BuildVolumeStatusArray: TJSONArray;
    procedure HandleClientPipe(PipeHandle: THandle);
    procedure HandleHello(PipeHandle: THandle; const Req: TJSONObject;
      var Caller: TDbCallerVisContext; var HelloDone: Boolean;
      out ClientSupportsB64: Boolean; DeadlineTick: UInt64);
    procedure HandleSearch(PipeHandle: THandle; const Req: TJSONObject;
      const Caller: TDbCallerVisContext; ClientSupportsB64: Boolean;
      DeadlineTick: UInt64);
    procedure HandleScanTree(PipeHandle: THandle; const Req: TJSONObject;
      const Caller: TDbCallerVisContext; ClientSupportsB64: Boolean;
      DeadlineTick: UInt64);
    procedure HandleChanges(PipeHandle: THandle; const Req: TJSONObject;
      const Caller: TDbCallerVisContext; ClientSupportsB64: Boolean;
      DeadlineTick: UInt64);
    procedure HandleStats(PipeHandle: THandle; const Req: TJSONObject;
      const Caller: TDbCallerVisContext; ClientSupportsB64: Boolean;
      DeadlineTick: UInt64);
    procedure WriteErrorEnd(PipeHandle: THandle; const ReqId: string;
      Reason: TDbFsErrorReason; const Msg: string; DeadlineTick: UInt64);
    function WriteStreamFrame(PipeHandle: THandle; const Obj: TJSONObject;
      DeadlineTick: UInt64): Boolean;
    procedure PruneFinishedWorkers;
    function GetWorkerCount: Integer;
  public
    constructor Create(const APipeName: string; AServerMode: TDbFsServerMode;
      AStopEvent: THandle; const AChecker: IDbVisibilityChecker = nil);
    destructor Destroy; override;
    procedure AddVolume(const Engine: TDbVolumeIndexEngine);
    procedure RunAcceptLoop(const OnReady: TProc);
    property ActiveFast: Integer read FActiveFast;
    property ActiveBulk: Integer read FActiveBulk;
    property WorkerCount: Integer read GetWorkerCount;
  end;

implementation

type
  TClientWorkerThread = class(TThread)
  private
    FOwner: TDbIndexRpcServer;
    FPipeHandle: THandle;
    FDone: Integer;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TDbIndexRpcServer; APipeHandle: THandle);
    function IsDone: Boolean;
  end;

constructor TClientWorkerThread.Create(AOwner: TDbIndexRpcServer;
  APipeHandle: THandle);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FOwner := AOwner;
  FPipeHandle := APipeHandle;
  FDone := 0;
end;

function TClientWorkerThread.IsDone: Boolean;
begin
  Result := TInterlocked.CompareExchange(FDone, 0, 0) <> 0;
end;

procedure TClientWorkerThread.Execute;
begin
  try
    try
      FOwner.HandleClientPipe(FPipeHandle);
    finally
      DisconnectNamedPipe(FPipeHandle);
      CloseHandle(FPipeHandle);
    end;
  finally
    TInterlocked.Exchange(FDone, 1);
  end;
end;

{ TDbIndexRpcServer }

constructor TDbIndexRpcServer.Create(const APipeName: string;
  AServerMode: TDbFsServerMode; AStopEvent: THandle;
  const AChecker: IDbVisibilityChecker);
begin
  inherited Create;
  FPipeName := APipeName;
  FServerMode := AServerMode;
  FStopEvent := AStopEvent;
  if AChecker <> nil then
    FChecker := AChecker
  else
    FChecker := TWin32ReparseSafeVisibilityChecker.Create;
  FVolumesLock := TCriticalSection.Create;
  FVolumes := TList<TDbVolumeIndexEngine>.Create;
  FWorkers := TList<TThread>.Create;
end;

destructor TDbIndexRpcServer.Destroy;
var
  T: TThread;
begin
  for T in FWorkers do
  begin
    T.Terminate;
    T.WaitFor;
    T.Free;
  end;
  FWorkers.Free;
  FVolumes.Free;
  FVolumesLock.Free;
  inherited Destroy;
end;

procedure TDbIndexRpcServer.AddVolume(const Engine: TDbVolumeIndexEngine);
begin
  if Engine = nil then
    Exit;
  FVolumesLock.Acquire;
  try
    FVolumes.Add(Engine);
  finally
    FVolumesLock.Release;
  end;
end;

function TDbIndexRpcServer.FindVolumeForPath(const Path: string): TDbVolumeIndexEngine;
var
  V: TDbVolumeIndexEngine;
  Norm: string;
begin
  Result := nil;
  Norm := UpperCase(StringReplace(Trim(Path), '/', '\', [rfReplaceAll]));
  FVolumesLock.Acquire;
  try
    if Norm = '' then
    begin
      if FVolumes.Count = 1 then
        Result := FVolumes[0];
      Exit;
    end;
    for V in FVolumes do
    begin
      if SameText(Copy(Norm, 1, Length(V.DriveRoot)), UpperCase(V.DriveRoot)) then
        Exit(V);
    end;
  finally
    FVolumesLock.Release;
  end;
end;

function TDbIndexRpcServer.BuildVolumeStatusArray: TJSONArray;
var
  V: TDbVolumeIndexEngine;
begin
  Result := TJSONArray.Create;
  FVolumesLock.Acquire;
  try
    for V in FVolumes do
      Result.AddElement(V.GetVolumeStatus.ToJsonObject);
  finally
    FVolumesLock.Release;
  end;
end;

function TDbIndexRpcServer.WriteStreamFrame(PipeHandle: THandle;
  const Obj: TJSONObject; DeadlineTick: UInt64): Boolean;
var
  LErr: DWORD;
  LMsg: string;
begin
  Result := PipeWriteJsonFrame(PipeHandle, Obj, DB_FS_INDEX_MAX_FRAME_BYTES,
    FStopEvent, DB_DEFAULT_IDLE_TIMEOUT_MS, DeadlineTick, LErr, LMsg);
end;

procedure TDbIndexRpcServer.WriteErrorEnd(PipeHandle: THandle;
  const ReqId: string; Reason: TDbFsErrorReason; const Msg: string;
  DeadlineTick: UInt64);
var
  BeginObj, Obj: TJSONObject;
begin
  BeginObj := TJSONObject.Create;
  try
    BeginObj.AddPair('frame', 'begin');
    BeginObj.AddPair('req_id', ReqId);
    BeginObj.AddPair('proto_ver', TJSONNumber.Create(DB_FS_INDEX_PROTO_VERSION));
    if not WriteStreamFrame(PipeHandle, BeginObj, DeadlineTick) then
      Exit;
  finally
    BeginObj.Free;
  end;
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('frame', 'end');
    Obj.AddPair('req_id', ReqId);
    Obj.AddPair('ok', TJSONBool.Create(False));
    Obj.AddPair('complete', TJSONBool.Create(False));
    Obj.AddPair('safe_for_reconcile', TJSONBool.Create(False));
    Obj.AddPair('resync_required', TJSONBool.Create(Reason = erResyncRequired));
    Obj.AddPair('error_reason', FsErrorReasonToStr(Reason));
    Obj.AddPair('error_message', Msg);
    WriteStreamFrame(PipeHandle, Obj, DeadlineTick);
  finally
    Obj.Free;
  end;
end;

procedure TDbIndexRpcServer.HandleHello(PipeHandle: THandle;
  const Req: TJSONObject; var Caller: TDbCallerVisContext;
  var HelloDone: Boolean; out ClientSupportsB64: Boolean;
  DeadlineTick: UInt64);
var
  ProtoVer: Integer;
  Tok: TDbCallerTokenInfo;
  ErrMsg, Epoch: string;
  Resp: TJSONObject;
  CapsArr: TJSONArray;
begin
  ClientSupportsB64 := False;
  ProtoVer := 0;
  Req.TryGetValue<Integer>('proto_ver', ProtoVer);
  Req.TryGetValue<Boolean>('supports_utf16_b64', ClientSupportsB64);

  // Impersonate STRICTLY after bounded hello read.
  if not ImpersonateAndCaptureCallerToken(PipeHandle, Tok, ErrMsg) then
  begin
    Resp := TJSONObject.Create;
    try
      Resp.AddPair('ok', TJSONBool.Create(False));
      Resp.AddPair('error_reason', FsErrorReasonToStr(erAccessDenied));
      Resp.AddPair('error_message', ErrMsg);
      WriteStreamFrame(PipeHandle, Resp, DeadlineTick);
    finally
      Resp.Free;
    end;
    Exit;
  end;

  if ProtoVer <> DB_FS_INDEX_PROTO_VERSION then
  begin
    Tok.Close;
    Resp := TJSONObject.Create;
    try
      Resp.AddPair('ok', TJSONBool.Create(False));
      Resp.AddPair('proto_ver', TJSONNumber.Create(DB_FS_INDEX_PROTO_VERSION));
      Resp.AddPair('error_reason', FsErrorReasonToStr(erVersionMismatch));
      Resp.AddPair('error_message', Format('Unsupported proto_ver %d (expected %d)',
        [ProtoVer, DB_FS_INDEX_PROTO_VERSION]));
      WriteStreamFrame(PipeHandle, Resp, DeadlineTick);
    finally
      Resp.Free;
    end;
    Exit;
  end;

  if Caller.TokenHandle <> 0 then
    CloseHandle(Caller.TokenHandle);
  Caller.TokenHandle := Tok.TokenHandle;
  Caller.ContextId := Tok.ContextId;
  HelloDone := True;

  Epoch := '';
  FVolumesLock.Acquire;
  try
    if FVolumes.Count > 0 then
      Epoch := FVolumes[0].EpochGuid;
  finally
    FVolumesLock.Release;
  end;

  Resp := TJSONObject.Create;
  try
    Resp.AddPair('ok', TJSONBool.Create(True));
    Resp.AddPair('proto_ver', TJSONNumber.Create(DB_FS_INDEX_PROTO_VERSION));
    Resp.AddPair('server_version', DB_SVC_VERSION_STR);
    Resp.AddPair('backend', FsBackendKindToStr(fbIndexService));
    CapsArr := TJSONArray.Create;
    CapsArr.Add('search');
    CapsArr.Add('pinyin');
    CapsArr.Add('scan_tree');
    CapsArr.Add('changes');
    CapsArr.Add('stats');
    Resp.AddPair('capabilities', CapsArr);
    Resp.AddPair('epoch_guid', Epoch);
    Resp.AddPair('vis_ctx_id', Caller.ContextId);
    Resp.AddPair('volumes', BuildVolumeStatusArray);
    WriteStreamFrame(PipeHandle, Resp, DeadlineTick);
  finally
    Resp.Free;
  end;
end;

procedure TDbIndexRpcServer.HandleSearch(PipeHandle: THandle;
  const Req: TJSONObject; const Caller: TDbCallerVisContext;
  ClientSupportsB64: Boolean; DeadlineTick: UInt64);
var
  SReq: TDbFsSearchRequest;
  SRes, PartRes: TDbFsSearchResult;
  Vol: TDbVolumeIndexEngine;
  VolList: TArray<TDbVolumeIndexEngine>;
  Merged: TList<TDbFsSearchItem>;
  ReqId, SortStr: string;
  BeginObj, BatchObj, EndObj, ItemObj: TJSONObject;
  Arr: TJSONArray;
  I, EffectiveLimit, OkVolCount, OptInt: Integer;
begin
  TInterlocked.Increment(FActiveFast);
  try
    Req.TryGetValue<string>('req_id', ReqId);
    SReq := TDbFsSearchRequest.Default;
    Req.TryGetValue<string>('query', SReq.Query);
    Req.TryGetValue<string>('root_path', SReq.RootPath);
    Req.TryGetValue<Boolean>('include_files', SReq.IncludeFiles);
    Req.TryGetValue<Boolean>('include_dirs', SReq.IncludeDirs);
    Req.TryGetValue<Integer>('limit', SReq.Limit);
    Req.TryGetValue<Boolean>('use_pinyin', SReq.UsePinyin);
    Req.TryGetValue<Boolean>('allow_skeleton_preview', SReq.AllowSkeletonPreview);
    if Req.TryGetValue<Integer>('auth_deadline_ms', OptInt) then
    begin
      if OptInt < 1 then OptInt := 1
      else if OptInt > 5000 then OptInt := 5000;
      SReq.AuthDeadlineMs := Cardinal(OptInt);
    end;
    if Req.TryGetValue<Integer>('max_auth_checks', OptInt) then
    begin
      if OptInt < 1 then OptInt := 1
      else if OptInt > 4096 then OptInt := 4096;
      SReq.MaxAuthChecks := OptInt;
    end;
    SReq.SupportsUtf16B64 := ClientSupportsB64;
    if Req.TryGetValue<string>('sort', SortStr) then
      StrToFsSearchSort(SortStr, SReq.Sort);

    EffectiveLimit := SReq.Limit;
    if EffectiveLimit <= 0 then
      EffectiveLimit := DB_FS_INDEX_DEFAULT_LIMIT;
    if EffectiveLimit > DB_FS_INDEX_MAX_LIMIT then
      EffectiveLimit := DB_FS_INDEX_MAX_LIMIT;

    if Trim(SReq.RootPath) = '' then
    begin
      FVolumesLock.Acquire;
      try
        VolList := FVolumes.ToArray;
      finally
        FVolumesLock.Release;
      end;
      if Length(VolList) = 0 then
      begin
        WriteErrorEnd(PipeHandle, ReqId, erVolumeUnavailable, 'No indexed volume', DeadlineTick);
        Exit;
      end;
      if Length(VolList) = 1 then
        SRes := VolList[0].Search(SReq, Caller, FChecker)
      else
      begin
        SRes := System.Default(TDbFsSearchResult);
        SRes.Backend := fbIndexService;
        OkVolCount := 0;
        Merged := TList<TDbFsSearchItem>.Create;
        try
          for I := 0 to High(VolList) do
          begin
            PartRes := VolList[I].Search(SReq, Caller, FChecker);
            if PartRes.Ok then
            begin
              Inc(OkVolCount);
              SRes.Generation := SRes.Generation xor PartRes.Generation;
              SRes.CompletenessReasons := SRes.CompletenessReasons + PartRes.CompletenessReasons;
              if PartRes.HasMore then
                SRes.HasMore := True;
              if PartRes.TruncatedByBudget then
                SRes.TruncatedByBudget := True;
              Merged.AddRange(PartRes.Items);
            end
            else if PartRes.ErrorReason = erVolumeUnavailable then
              Include(SRes.CompletenessReasons, crSkeletonOnly)
            else
            begin
              SRes := PartRes;
              OkVolCount := -1;
              Break;
            end;
          end;
          if OkVolCount > 0 then
          begin
            Merged.Sort(TComparer<TDbFsSearchItem>.Construct(
              function(const L, R: TDbFsSearchItem): Integer
              begin
                case SReq.Sort of
                  ssNameAsc:
                    Result := CompareStr(LowerCase(L.Name), LowerCase(R.Name));
                  ssSizeDesc:
                    if L.EndOfFile > R.EndOfFile then Result := -1
                    else if L.EndOfFile < R.EndOfFile then Result := 1
                    else Result := CompareStr(LowerCase(L.Name), LowerCase(R.Name));
                  ssMtimeDesc:
                    if L.LastWriteTimeUtc > R.LastWriteTimeUtc then Result := -1
                    else if L.LastWriteTimeUtc < R.LastWriteTimeUtc then Result := 1
                    else Result := CompareStr(LowerCase(L.Name), LowerCase(R.Name));
                else
                  Result := R.MatchScore - L.MatchScore;
                  if Result = 0 then
                    Result := CompareStr(LowerCase(L.Name), LowerCase(R.Name));
                end;
                if Result = 0 then
                  Result := CompareStr(LowerCase(L.Path), LowerCase(R.Path));
              end));
            if Merged.Count > EffectiveLimit then
            begin
              SRes.HasMore := True;
              Merged.Count := EffectiveLimit;
            end;
            SRes.Items := Merged.ToArray;
            SRes.SafeForReconcile := ComputeSafeForReconcile(not SRes.TruncatedByBudget,
              True, True, SRes.CompletenessReasons);
            SRes.Ok := True;
          end
          else if OkVolCount = 0 then
          begin
            SRes.Ok := False;
            SRes.ErrorReason := erVolumeUnavailable;
            SRes.ErrorMessage := 'All indexed volumes unavailable';
          end;
        finally
          Merged.Free;
        end;
      end;
    end
    else
    begin
      Vol := FindVolumeForPath(SReq.RootPath);
      if Vol = nil then
      begin
        WriteErrorEnd(PipeHandle, ReqId, erVolumeUnavailable, 'No indexed volume', DeadlineTick);
        Exit;
      end;
      SRes := Vol.Search(SReq, Caller, FChecker);
    end;
    BeginObj := TJSONObject.Create;
    try
      BeginObj.AddPair('frame', 'begin');
      BeginObj.AddPair('req_id', ReqId);
      BeginObj.AddPair('proto_ver', TJSONNumber.Create(DB_FS_INDEX_PROTO_VERSION));
      BeginObj.AddPair('backend', FsBackendKindToStr(SRes.Backend));
      BeginObj.AddPair('generation', UIntToStr(SRes.Generation));
      if not WriteStreamFrame(PipeHandle, BeginObj, DeadlineTick) then
        Exit;
    finally
      BeginObj.Free;
    end;

    if Length(SRes.Items) > 0 then
    begin
      BatchObj := TJSONObject.Create;
      try
        BatchObj.AddPair('frame', 'batch');
        BatchObj.AddPair('seq', TJSONNumber.Create(1));
        Arr := TJSONArray.Create;
        for I := 0 to High(SRes.Items) do
        begin
          ItemObj := TJSONObject.Create;
          ItemObj.AddPair('volume_guid', SRes.Items[I].VolumeGuid);
          ItemObj.AddPair('file_id', SRes.Items[I].FileId.ToHex);
          ItemObj.AddPair('parent_file_id', SRes.Items[I].ParentFileId.ToHex);
          ItemObj.AddPair('name_encoding', FsNameEncodingToStr(SRes.Items[I].NameEncoding));
          if SRes.Items[I].NameEncoding = neUtf16LeB64 then
            ItemObj.AddPair('path_utf16_b64', SRes.Items[I].PathUtf16B64)
          else
          begin
            ItemObj.AddPair('name', SRes.Items[I].Name);
            ItemObj.AddPair('path', SRes.Items[I].Path);
          end;
          ItemObj.AddPair('is_dir', TJSONBool.Create(SRes.Items[I].IsDir));
          ItemObj.AddPair('authoritative', TJSONBool.Create(SRes.Items[I].Authoritative));
          ItemObj.AddPair('meta_available', TJSONBool.Create(SRes.Items[I].MetaAvailable));
          if SRes.Items[I].MetaAvailable then
          begin
            ItemObj.AddPair('end_of_file', UIntToStr(SRes.Items[I].EndOfFile));
            ItemObj.AddPair('allocation_size', UIntToStr(SRes.Items[I].AllocationSize));
            ItemObj.AddPair('last_write_utc', UIntToStr(SRes.Items[I].LastWriteTimeUtc));
          end;
          ItemObj.AddPair('match_score', TJSONNumber.Create(SRes.Items[I].MatchScore));
          Arr.AddElement(ItemObj);
        end;
        BatchObj.AddPair('items', Arr);
        if not WriteStreamFrame(PipeHandle, BatchObj, DeadlineTick) then
          Exit;
      finally
        BatchObj.Free;
      end;
    end;

    // V3.1: intentionally NO global total_count field.
    EndObj := TJSONObject.Create;
    try
      EndObj.AddPair('frame', 'end');
      EndObj.AddPair('req_id', ReqId);
      EndObj.AddPair('ok', TJSONBool.Create(SRes.Ok));
      EndObj.AddPair('has_more', TJSONBool.Create(SRes.HasMore));
      EndObj.AddPair('truncated_by_budget', TJSONBool.Create(SRes.TruncatedByBudget));
      EndObj.AddPair('safe_for_reconcile', TJSONBool.Create(SRes.SafeForReconcile));
      EndObj.AddPair('completeness_reasons', FsReasonsToJsonArray(SRes.CompletenessReasons));
      EndObj.AddPair('error_reason', FsErrorReasonToStr(SRes.ErrorReason));
      EndObj.AddPair('error_message', SRes.ErrorMessage);
      WriteStreamFrame(PipeHandle, EndObj, DeadlineTick);
    finally
      EndObj.Free;
    end;
  finally
    TInterlocked.Decrement(FActiveFast);
  end;
end;

procedure TDbIndexRpcServer.HandleScanTree(PipeHandle: THandle;
  const Req: TJSONObject; const Caller: TDbCallerVisContext;
  ClientSupportsB64: Boolean; DeadlineTick: UInt64);
var
  TReq: TDbFsScanTreeRequest;
  TRes: TDbFsScanTreeResult;
  Vol: TDbVolumeIndexEngine;
  ReqId: string;
  BeginObj, EndObj: TJSONObject;
  ExclArr: TJSONArray;
  I, BatchSeq: Integer;
begin
  TInterlocked.Increment(FActiveBulk);
  try
    Req.TryGetValue<string>('req_id', ReqId);
    TReq := TDbFsScanTreeRequest.Default('');
    Req.TryGetValue<string>('root_path', TReq.RootPath);
    Req.TryGetValue<Boolean>('include_files', TReq.IncludeFiles);
    Req.TryGetValue<Boolean>('include_dirs', TReq.IncludeDirs);
    Req.TryGetValue<string>('policy_digest', TReq.PolicyDigest);
    if Req.TryGetValue<TJSONArray>('exclude_globs', ExclArr) and (ExclArr <> nil) then
    begin
      SetLength(TReq.ExcludeGlobs, ExclArr.Count);
      for I := 0 to ExclArr.Count - 1 do
        TReq.ExcludeGlobs[I] := ExclArr.Items[I].Value;
    end;
    TReq.SupportsUtf16B64 := ClientSupportsB64;

    Vol := FindVolumeForPath(TReq.RootPath);
    if Vol = nil then
    begin
      WriteErrorEnd(PipeHandle, ReqId, erVolumeUnavailable, 'No indexed volume', DeadlineTick);
      Exit;
    end;

    BeginObj := TJSONObject.Create;
    try
      BeginObj.AddPair('frame', 'begin');
      BeginObj.AddPair('req_id', ReqId);
      BeginObj.AddPair('proto_ver', TJSONNumber.Create(DB_FS_INDEX_PROTO_VERSION));
      BeginObj.AddPair('backend', FsBackendKindToStr(fbIndexService));
      if not WriteStreamFrame(PipeHandle, BeginObj, DeadlineTick) then
        Exit;
    finally
      BeginObj.Free;
    end;

    BatchSeq := 0;
    TRes := Vol.ScanTree(TReq, Caller, FChecker,
      function(const Items: TArray<TDbFsTreeItem>): Boolean
      var
        BatchObj, ItemObj: TJSONObject;
        Arr: TJSONArray;
        I: Integer;
      begin
        Inc(BatchSeq);
        BatchObj := TJSONObject.Create;
        try
          BatchObj.AddPair('frame', 'batch');
          BatchObj.AddPair('seq', TJSONNumber.Create(BatchSeq));
          Arr := TJSONArray.Create;
          for I := 0 to High(Items) do
          begin
            ItemObj := TJSONObject.Create;
            ItemObj.AddPair('file_id', Items[I].FileId.ToHex);
            ItemObj.AddPair('parent_file_id', Items[I].ParentFileId.ToHex);
            ItemObj.AddPair('name_encoding', FsNameEncodingToStr(Items[I].NameEncoding));
            if Items[I].NameEncoding = neUtf16LeB64 then
              ItemObj.AddPair('path_utf16_b64', Items[I].PathUtf16B64)
            else
            begin
              ItemObj.AddPair('name', Items[I].Name);
              ItemObj.AddPair('path', Items[I].RelativePath);
            end;
            ItemObj.AddPair('is_dir', TJSONBool.Create(Items[I].IsDir));
            ItemObj.AddPair('is_reparse', TJSONBool.Create(Items[I].IsReparsePoint));
            ItemObj.AddPair('is_cloud', TJSONBool.Create(Items[I].IsCloudPlaceholder));
            ItemObj.AddPair('attributes', TJSONNumber.Create(Items[I].Attributes));
            ItemObj.AddPair('end_of_file', UIntToStr(Items[I].EndOfFile));
            ItemObj.AddPair('allocation_size', UIntToStr(Items[I].AllocationSize));
            ItemObj.AddPair('last_write_utc', UIntToStr(Items[I].LastWriteTimeUtc));
            ItemObj.AddPair('meta_available', TJSONBool.Create(Items[I].MetaAvailable));
            Arr.AddElement(ItemObj);
          end;
          BatchObj.AddPair('items', Arr);
          Result := WriteStreamFrame(PipeHandle, BatchObj, DeadlineTick);
        finally
          BatchObj.Free;
        end;
      end);

    EndObj := TJSONObject.Create;
    try
      EndObj.AddPair('frame', 'end');
      EndObj.AddPair('req_id', ReqId);
      EndObj.AddPair('ok', TJSONBool.Create(TRes.Ok));
      EndObj.AddPair('complete', TJSONBool.Create(TRes.Complete));
      EndObj.AddPair('safe_for_reconcile', TJSONBool.Create(TRes.SafeForReconcile));
      EndObj.AddPair('resync_required', TJSONBool.Create(TRes.ResyncRequired));
      EndObj.AddPair('item_count', UIntToStr(TRes.ItemCount));
      EndObj.AddPair('completeness_reasons', FsReasonsToJsonArray(TRes.CompletenessReasons));
      EndObj.AddPair('cursor', TRes.Cursor.ToJsonObject);
      EndObj.AddPair('error_reason', FsErrorReasonToStr(TRes.ErrorReason));
      EndObj.AddPair('error_message', TRes.ErrorMessage);
      WriteStreamFrame(PipeHandle, EndObj, DeadlineTick);
    finally
      EndObj.Free;
    end;
  finally
    TInterlocked.Decrement(FActiveBulk);
  end;
end;

procedure TDbIndexRpcServer.HandleChanges(PipeHandle: THandle;
  const Req: TJSONObject; const Caller: TDbCallerVisContext;
  ClientSupportsB64: Boolean; DeadlineTick: UInt64);
const
  CChangesBatchSize = 128;
  CMaxReconcileScopes = 256;
var
  CReq: TDbFsChangesRequest;
  CRes: TDbFsChangesResult;
  CurObj: TJSONObject;
  Vol: TDbVolumeIndexEngine;
  ReqId: string;
  BeginObj, BatchObj, EndObj, EvObj: TJSONObject;
  Arr, ScopesArr: TJSONArray;
  I, StartIdx, EndIdx, BatchSeq: Integer;
begin
  TInterlocked.Increment(FActiveBulk);
  try
    Req.TryGetValue<string>('req_id', ReqId);
    CReq := TDbFsChangesRequest.Default('', System.Default(TDbFsCursor));
    Req.TryGetValue<string>('root_path', CReq.RootPath);
    Req.TryGetValue<Integer>('max_events', CReq.MaxEvents);
    CReq.SupportsUtf16B64 := ClientSupportsB64;
    if Req.TryGetValue<TJSONObject>('cursor', CurObj) then
      TDbFsCursor.FromJsonObject(CurObj, CReq.Cursor);
    CReq.PolicyDigest := CReq.Cursor.PolicyDigest;
    Req.TryGetValue<string>('policy_digest', CReq.PolicyDigest);

    Vol := FindVolumeForPath(CReq.RootPath);
    if Vol = nil then
    begin
      WriteErrorEnd(PipeHandle, ReqId, erVolumeUnavailable, 'No indexed volume', DeadlineTick);
      Exit;
    end;

    CRes := Vol.Changes(CReq, Caller, FChecker);
    BeginObj := TJSONObject.Create;
    try
      BeginObj.AddPair('frame', 'begin');
      BeginObj.AddPair('req_id', ReqId);
      BeginObj.AddPair('proto_ver', TJSONNumber.Create(DB_FS_INDEX_PROTO_VERSION));
      if not WriteStreamFrame(PipeHandle, BeginObj, DeadlineTick) then
        Exit;
    finally
      BeginObj.Free;
    end;

    // Chunk events into bounded frames so bursts never exceed 256 KiB.
    StartIdx := 0;
    BatchSeq := 0;
    while StartIdx < Length(CRes.Events) do
    begin
      Inc(BatchSeq);
      EndIdx := StartIdx + CChangesBatchSize - 1;
      if EndIdx > High(CRes.Events) then
        EndIdx := High(CRes.Events);
      BatchObj := TJSONObject.Create;
      try
        BatchObj.AddPair('frame', 'batch');
        BatchObj.AddPair('seq', TJSONNumber.Create(BatchSeq));
        Arr := TJSONArray.Create;
        for I := StartIdx to EndIdx do
        begin
          EvObj := TJSONObject.Create;
          EvObj.AddPair('seq', UIntToStr(CRes.Events[I].Seq));
          EvObj.AddPair('kind', FsChangeKindToStr(CRes.Events[I].Kind));
          EvObj.AddPair('file_id', CRes.Events[I].FileId.ToHex);
          EvObj.AddPair('visible_old', TJSONBool.Create(CRes.Events[I].VisibleOld));
          EvObj.AddPair('visible_new', TJSONBool.Create(CRes.Events[I].VisibleNew));
          if CRes.Events[I].VisibleOld then
            EvObj.AddPair('old_path', CRes.Events[I].OldPath);
          if CRes.Events[I].VisibleNew then
            EvObj.AddPair('new_path', CRes.Events[I].NewPath);
          Arr.AddElement(EvObj);
        end;
        BatchObj.AddPair('items', Arr);
        if not WriteStreamFrame(PipeHandle, BatchObj, DeadlineTick) then
          Exit;
      finally
        BatchObj.Free;
      end;
      StartIdx := EndIdx + 1;
    end;

    if Length(CRes.ReconcileScopes) > CMaxReconcileScopes then
    begin
      CRes.ResyncRequired := True;
      CRes.SafeForReconcile := False;
      CRes.ReconcileScopes := nil;
    end;

    EndObj := TJSONObject.Create;
    try
      EndObj.AddPair('frame', 'end');
      EndObj.AddPair('req_id', ReqId);
      EndObj.AddPair('ok', TJSONBool.Create(CRes.Ok));
      EndObj.AddPair('complete', TJSONBool.Create(True));
      EndObj.AddPair('safe_for_reconcile', TJSONBool.Create(CRes.SafeForReconcile));
      EndObj.AddPair('resync_required', TJSONBool.Create(CRes.ResyncRequired));
      EndObj.AddPair('root_identity_changed', TJSONBool.Create(CRes.RootIdentityChanged));
      ScopesArr := TJSONArray.Create;
      for I := 0 to High(CRes.ReconcileScopes) do
        ScopesArr.Add(CRes.ReconcileScopes[I]);
      EndObj.AddPair('reconcile_scopes', ScopesArr);
      EndObj.AddPair('completeness_reasons', FsReasonsToJsonArray(CRes.CompletenessReasons));
      EndObj.AddPair('cursor', CRes.Cursor.ToJsonObject);
      EndObj.AddPair('error_reason', FsErrorReasonToStr(CRes.ErrorReason));
      WriteStreamFrame(PipeHandle, EndObj, DeadlineTick);
    finally
      EndObj.Free;
    end;
  finally
    TInterlocked.Decrement(FActiveBulk);
  end;
end;

procedure TDbIndexRpcServer.HandleStats(PipeHandle: THandle;
  const Req: TJSONObject; const Caller: TDbCallerVisContext;
  ClientSupportsB64: Boolean; DeadlineTick: UInt64);
var
  SReq: TDbFsStatsRequest;
  SRes: TDbFsStatsResult;
  Vol: TDbVolumeIndexEngine;
  ReqId, KindStr, MinStr: string;
  BeginObj, EndObj: TJSONObject;
begin
  TInterlocked.Increment(FActiveBulk);
  try
    Req.TryGetValue<string>('req_id', ReqId);
    SReq := TDbFsStatsRequest.Default('');
    Req.TryGetValue<string>('root_path', SReq.RootPath);
    if Req.TryGetValue<string>('kind', KindStr) then
      StrToFsStatsKind(KindStr, SReq.Kind);
    Req.TryGetValue<Integer>('top_limit', SReq.TopLimit);
    if Req.TryGetValue<string>('min_size_bytes', MinStr) then
      TryParseUInt64Str(MinStr, SReq.MinSizeBytes);
    SReq.SupportsUtf16B64 := ClientSupportsB64;

    Vol := FindVolumeForPath(SReq.RootPath);
    if Vol = nil then
    begin
      WriteErrorEnd(PipeHandle, ReqId, erVolumeUnavailable, 'No indexed volume', DeadlineTick);
      Exit;
    end;

    SRes := Vol.Stats(SReq, Caller, FChecker);
    BeginObj := TJSONObject.Create;
    try
      BeginObj.AddPair('frame', 'begin');
      BeginObj.AddPair('req_id', ReqId);
      BeginObj.AddPair('proto_ver', TJSONNumber.Create(DB_FS_INDEX_PROTO_VERSION));
      if not WriteStreamFrame(PipeHandle, BeginObj, DeadlineTick) then
        Exit;
    finally
      BeginObj.Free;
    end;

    // V3.1: intentionally NO reclaimable_bytes field.
    EndObj := TJSONObject.Create;
    try
      EndObj.AddPair('frame', 'end');
      EndObj.AddPair('req_id', ReqId);
      EndObj.AddPair('ok', TJSONBool.Create(SRes.Ok));
      EndObj.AddPair('complete', TJSONBool.Create(SRes.Ok));
      EndObj.AddPair('safe_for_reconcile', TJSONBool.Create(SRes.SafeForReconcile));
      EndObj.AddPair('path_logical_bytes', UIntToStr(SRes.PathLogicalBytes));
      EndObj.AddPair('unique_allocated_bytes', UIntToStr(SRes.UniqueAllocatedBytes));
      EndObj.AddPair('file_count', UIntToStr(SRes.FileCount));
      EndObj.AddPair('dir_count', UIntToStr(SRes.DirCount));
      EndObj.AddPair('denied_dir_count', UIntToStr(SRes.DeniedDirCount));
      EndObj.AddPair('cloud_placeholder_bytes', UIntToStr(SRes.CloudPlaceholderBytes));
      if SRes.VisibleExternalHardlinkKnown then
      begin
        EndObj.AddPair('visible_external_hardlink_count',
          UIntToStr(SRes.VisibleExternalHardlinkCount));
        EndObj.AddPair('visible_external_hardlink_bytes',
          UIntToStr(SRes.VisibleExternalHardlinkBytes));
      end;
      EndObj.AddPair('completeness_reasons', FsReasonsToJsonArray(SRes.CompletenessReasons));
      EndObj.AddPair('error_reason', FsErrorReasonToStr(SRes.ErrorReason));
      WriteStreamFrame(PipeHandle, EndObj, DeadlineTick);
    finally
      EndObj.Free;
    end;
  finally
    TInterlocked.Decrement(FActiveBulk);
  end;
end;

procedure TDbIndexRpcServer.HandleClientPipe(PipeHandle: THandle);
var
  Caller: TDbCallerVisContext;
  HelloDone, SupportsB64: Boolean;
  Req: TJSONObject;
  Err: DWORD;
  ErrMsg, Op, ReqId: string;
  MaxBytes: Cardinal;
  IdleMs: Cardinal;
  Deadline: UInt64;
begin
  Caller := System.Default(TDbCallerVisContext);
  HelloDone := False;
  SupportsB64 := False;
  try
    while WaitForSingleObject(FStopEvent, 0) <> WAIT_OBJECT_0 do
    begin
      if HelloDone then
      begin
        MaxBytes := DB_FS_INDEX_MAX_FRAME_BYTES;
        IdleMs := DB_DEFAULT_IDLE_TIMEOUT_MS;
        Deadline := MakeDeadlineTick(DB_DEFAULT_TOTAL_TIMEOUT_MS);
      end
      else
      begin
        // Strict bounded hello read (<= 16 KiB, <= 1000ms).
        MaxBytes := DB_FS_INDEX_MAX_HELLO_BYTES;
        IdleMs := DB_DEFAULT_HELLO_TIMEOUT_MS;
        Deadline := MakeDeadlineTick(DB_DEFAULT_HELLO_TIMEOUT_MS);
      end;
      if not PipeReadJsonFrame(PipeHandle, MaxBytes, FStopEvent, IdleMs,
        Deadline, Req, Err, ErrMsg) then
        Break;
      try
        Op := '';
        ReqId := '';
        Req.TryGetValue<string>('op', Op);
        Req.TryGetValue<string>('req_id', ReqId);
        Op := LowerCase(Trim(Op));
        if not HelloDone then
        begin
          if Op <> 'hello' then
            Break;
          HandleHello(PipeHandle, Req, Caller, HelloDone, SupportsB64, Deadline);
          if not HelloDone then
          begin
            // Allow client to drain the rejection frame before DisconnectNamedPipe.
            WaitForSingleObject(FStopEvent, 250);
            Break;
          end;
        end
        else if Op = 'search' then
          HandleSearch(PipeHandle, Req, Caller, SupportsB64, Deadline)
        else if Op = 'scan_tree' then
          HandleScanTree(PipeHandle, Req, Caller, SupportsB64, MakeDeadlineTick(DB_BULK_TOTAL_TIMEOUT_MS))
        else if Op = 'changes' then
          HandleChanges(PipeHandle, Req, Caller, SupportsB64, MakeDeadlineTick(DB_BULK_TOTAL_TIMEOUT_MS))
        else if Op = 'stats' then
          HandleStats(PipeHandle, Req, Caller, SupportsB64, MakeDeadlineTick(DB_BULK_TOTAL_TIMEOUT_MS))
        else
          WriteErrorEnd(PipeHandle, ReqId, erUnsupportedCapability, 'Unknown op: ' + Op, Deadline);
      finally
        Req.Free;
      end;
    end;
  finally
    if Caller.TokenHandle <> 0 then
      CloseHandle(Caller.TokenHandle);
  end;
end;

procedure TDbIndexRpcServer.PruneFinishedWorkers;
var
  I: Integer;
begin
  for I := FWorkers.Count - 1 downto 0 do
  begin
    if TClientWorkerThread(FWorkers[I]).IsDone then
    begin
      FWorkers[I].WaitFor;
      FWorkers[I].Free;
      FWorkers.Delete(I);
    end;
  end;
end;

function TDbIndexRpcServer.GetWorkerCount: Integer;
begin
  Result := FWorkers.Count;
end;

procedure TDbIndexRpcServer.RunAcceptLoop(const OnReady: TProc);
var
  FirstInstance: Boolean;
  hPipe: THandle;
  LErr: DWORD;
  LMsg: string;
  Worker: TClientWorkerThread;
  ReadyFired: Boolean;
begin
  FirstInstance := True;
  ReadyFired := False;
  while WaitForSingleObject(FStopEvent, 0) <> WAIT_OBJECT_0 do
  begin
    if not CreateSecureNamedPipeInstance(FPipeName, FServerMode, FirstInstance,
      PIPE_UNLIMITED_INSTANCES, DB_DEFAULT_PIPE_BUF_BYTES, DB_DEFAULT_PIPE_BUF_BYTES,
      hPipe, LErr, LMsg) then
      Break;
    FirstInstance := False;
    if not ReadyFired then
    begin
      ReadyFired := True;
      if Assigned(OnReady) then
        OnReady();
    end;
    if not WaitPipeClientConnected(hPipe, FStopEvent, INFINITE, LErr) then
    begin
      CloseHandle(hPipe);
      Break;
    end;
    PruneFinishedWorkers;
    Worker := TClientWorkerThread.Create(Self, hPipe);
    FWorkers.Add(Worker);
    Worker.Start;
  end;
end;

end.

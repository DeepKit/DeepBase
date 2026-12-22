unit DeepBase.FS.IndexClient;

{ ============================================================================
  DeepBase.FS.IndexClient - Unified Capability-Routed FS Index Facade

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.5):
    - Primary Tier-1 path: DeepIndexSvc over Named Pipe with SCM two-phase
      identity verification (zero SetNamedPipeHandleState, exact $00100083).
    - Tier-0 fallback: ONLY on erServiceNotInstalled / erServiceStopped when
      AllowTier0Fallback=True. Routes explicit scope requests to hardened
      DeepBase.FS.FastScanner.ScanDirectoryEx (scPartial -> SafeForReconcile=False).
    - Optional Everything adapter hook (OnEverythingSearch) ONLY for capSearch
      when explicitly enabled; NEVER used for scan_tree / changes / stats.
    - Fail-closed: erAccessDenied, erUntrustedServer, erServiceTransitioning,
      erVersionMismatch, erProtocolError NEVER fall back to Tier-0 or Everything.
    - Zero VCL / zero static Everything / zero FileWatcher dependency.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.FastScanner,
  DeepBase.IPC.NamedPipe;

type
  TDbEverythingSearchHook = reference to function(
    const Req: TDbFsSearchRequest): TDbFsSearchResult;

  TDbFsIndexClientOptions = record
    PipeName: string;
    ServerMode: TDbFsServerMode;
    ServiceName: string;
    ExpectedImagePath: string;
    AllowTier0Fallback: Boolean;
    AllowEverythingForSearch: Boolean;
    RequiredCaps: TDbFsIndexCapabilities;
    ConnectTimeoutMs: Cardinal;
    IdleTimeoutMs: Cardinal;
    TotalTimeoutMs: Cardinal;
    class function DefaultService(
      AllowTier0: Boolean = True): TDbFsIndexClientOptions; static;
    class function DefaultSameUser(const APipeName: string;
      AllowTier0: Boolean = False): TDbFsIndexClientOptions; static;
  end;

  TDbFsIndexClient = class(TInterfacedObject, IDbFsIndexClient)
  private
    FOptions: TDbFsIndexClientOptions;
    FVerifier: IDbPipeScmVerifier;
    FEverythingHook: TDbEverythingSearchHook;
    FStopEvent: THandle;
    FHandle: THandle;
    FHelloDone: Boolean;
    FReqSeq: UInt64;
    function NextReqId: string;
    function EnsureConnected(out ErrReason: TDbFsErrorReason;
      out ErrMsg: string): Boolean;
    procedure ClosePipe;
    function Tier0ScanTree(const Req: TDbFsScanTreeRequest;
      const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
    function Tier0Search(const Req: TDbFsSearchRequest): TDbFsSearchResult;
  public
    constructor Create(const AOptions: TDbFsIndexClientOptions;
      const AVerifier: IDbPipeScmVerifier = nil;
      const AEverythingHook: TDbEverythingSearchHook = nil);
    destructor Destroy; override;
    function Hello(const Req: TDbFsHelloRequest): TDbFsHelloResponse;
    function Search(const Req: TDbFsSearchRequest): TDbFsSearchResult;
    function ScanTree(const Req: TDbFsScanTreeRequest;
      const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
    function Changes(const Req: TDbFsChangesRequest): TDbFsChangesResult;
    function Stats(const Req: TDbFsStatsRequest): TDbFsStatsResult;
  end;

implementation

{ TDbFsIndexClientOptions }

class function TDbFsIndexClientOptions.DefaultService(
  AllowTier0: Boolean): TDbFsIndexClientOptions;
begin
  Result := System.Default(TDbFsIndexClientOptions);
  Result.PipeName := DB_FS_INDEX_PIPE_NAME;
  Result.ServerMode := smService;
  Result.ServiceName := DB_FS_INDEX_SERVICE_NAME;
  Result.ExpectedImagePath := GetDefaultProtectedServiceExePath;
  Result.AllowTier0Fallback := AllowTier0;
  Result.AllowEverythingForSearch := False;
  Result.RequiredCaps := [capSearch, capPinyin, capScanTree, capChanges, capStats];
  Result.ConnectTimeoutMs := 2000;
  Result.IdleTimeoutMs := 15000;
  Result.TotalTimeoutMs := 60000;
end;

class function TDbFsIndexClientOptions.DefaultSameUser(const APipeName: string;
  AllowTier0: Boolean): TDbFsIndexClientOptions;
begin
  Result := DefaultService(AllowTier0);
  Result.PipeName := APipeName;
  Result.ServerMode := smSameUser;
  Result.ExpectedImagePath := '';
end;

{ TDbFsIndexClient }

constructor TDbFsIndexClient.Create(const AOptions: TDbFsIndexClientOptions;
  const AVerifier: IDbPipeScmVerifier;
  const AEverythingHook: TDbEverythingSearchHook);
begin
  inherited Create;
  FOptions := AOptions;
  FVerifier := AVerifier;
  FEverythingHook := AEverythingHook;
  FHandle := INVALID_HANDLE_VALUE;
  FStopEvent := CreateEventW(nil, True, False, nil);
end;

destructor TDbFsIndexClient.Destroy;
begin
  ClosePipe;
  if FStopEvent <> 0 then
    CloseHandle(FStopEvent);
  inherited Destroy;
end;

procedure TDbFsIndexClient.ClosePipe;
begin
  if FHandle <> INVALID_HANDLE_VALUE then
  begin
    CloseHandle(FHandle);
    FHandle := INVALID_HANDLE_VALUE;
  end;
  FHelloDone := False;
end;

function TDbFsIndexClient.NextReqId: string;
begin
  Inc(FReqSeq);
  Result := 'db-' + UIntToStr(FReqSeq);
end;

function TDbFsIndexClient.EnsureConnected(out ErrReason: TDbFsErrorReason;
  out ErrMsg: string): Boolean;
var
  ConnOpts: TDbPipeConnectOptions;
  ConnRes: TDbPipeConnectResult;
  HRes: TDbFsHelloResponse;
begin
  ErrReason := erNone;
  ErrMsg := '';
  if (FHandle <> INVALID_HANDLE_VALUE) and FHelloDone then
    Exit(True);
  if FHandle = INVALID_HANDLE_VALUE then
  begin
    ConnOpts := System.Default(TDbPipeConnectOptions);
    ConnOpts.PipeName := FOptions.PipeName;
    ConnOpts.ServerMode := FOptions.ServerMode;
    ConnOpts.ServiceName := FOptions.ServiceName;
    ConnOpts.ExpectedImagePath := FOptions.ExpectedImagePath;
    ConnOpts.ConnectTimeoutMs := FOptions.ConnectTimeoutMs;
    ConnRes := ConnectAndVerifyPipe(ConnOpts, FStopEvent, FVerifier);
    if not ConnRes.Ok then
    begin
      ErrReason := ConnRes.ErrorReason;
      ErrMsg := ConnRes.ErrorMessage;
      Exit(False);
    end;
    FHandle := ConnRes.Handle;
  end;
  HRes := Hello(TDbFsHelloRequest.Default);
  if not HRes.Ok then
  begin
    ErrReason := HRes.ErrorReason;
    ErrMsg := HRes.ErrorMessage;
    ClosePipe;
    Exit(False);
  end;
  Result := True;
end;

function TDbFsIndexClient.Hello(const Req: TDbFsHelloRequest): TDbFsHelloResponse;
var
  ConnOpts: TDbPipeConnectOptions;
  ConnRes: TDbPipeConnectResult;
  JReq, JResp: TJSONObject;
  CapsArr, VolArr: TJSONArray;
  Cap: TDbFsIndexCapability;
  LErr: DWORD;
  LMsg, ReasonStr: string;
  I: Integer;
  VStat: TDbFsVolumeStatus;
begin
  Result := System.Default(TDbFsHelloResponse);
  if FHandle = INVALID_HANDLE_VALUE then
  begin
    ConnOpts := System.Default(TDbPipeConnectOptions);
    ConnOpts.PipeName := FOptions.PipeName;
    ConnOpts.ServerMode := FOptions.ServerMode;
    ConnOpts.ServiceName := FOptions.ServiceName;
    ConnOpts.ExpectedImagePath := FOptions.ExpectedImagePath;
    ConnOpts.ConnectTimeoutMs := FOptions.ConnectTimeoutMs;
    ConnRes := ConnectAndVerifyPipe(ConnOpts, FStopEvent, FVerifier);
    if not ConnRes.Ok then
    begin
      Result.ErrorReason := ConnRes.ErrorReason;
      Result.ErrorMessage := ConnRes.ErrorMessage;
      Exit;
    end;
    FHandle := ConnRes.Handle;
  end;

  JReq := TJSONObject.Create;
  try
    JReq.AddPair('op', 'hello');
    JReq.AddPair('req_id', NextReqId);
    JReq.AddPair('proto_ver', TJSONNumber.Create(Req.ProtoVersion));
    JReq.AddPair('client_name', Req.ClientName);
    JReq.AddPair('supports_utf16_b64', TJSONBool.Create(Req.SupportsUtf16B64));
    CapsArr := TJSONArray.Create;
    for Cap := Low(TDbFsIndexCapability) to High(TDbFsIndexCapability) do
      if Cap in Req.Capabilities then
        CapsArr.Add(FsCapabilityToStr(Cap));
    JReq.AddPair('capabilities', CapsArr);
    if not PipeWriteJsonFrame(FHandle, JReq, DB_FS_INDEX_MAX_HELLO_BYTES,
      FStopEvent, FOptions.IdleTimeoutMs, MakeDeadlineTick(FOptions.TotalTimeoutMs),
      LErr, LMsg) then
    begin
      Result.ErrorReason := erProtocolError;
      Result.ErrorMessage := LMsg;
      ClosePipe;
      Exit;
    end;
  finally
    JReq.Free;
  end;

  if not PipeReadJsonFrame(FHandle, DB_FS_INDEX_MAX_FRAME_BYTES, FStopEvent,
    FOptions.IdleTimeoutMs, MakeDeadlineTick(FOptions.TotalTimeoutMs),
    JResp, LErr, LMsg) then
  begin
    Result.ErrorReason := erProtocolError;
    Result.ErrorMessage := LMsg;
    ClosePipe;
    Exit;
  end;
  try
    JResp.TryGetValue<Boolean>('ok', Result.Ok);
    if not Result.Ok then
    begin
      if JResp.TryGetValue<string>('error_reason', ReasonStr) then
        StrToFsErrorReason(ReasonStr, Result.ErrorReason)
      else
        Result.ErrorReason := erInternalError;
      JResp.TryGetValue<string>('error_message', Result.ErrorMessage);
      ClosePipe;
      Exit;
    end;
    Result.Backend := fbIndexService;
    JResp.TryGetValue<Integer>('proto_ver', Result.ProtoVersion);
    JResp.TryGetValue<string>('server_version', Result.ServerVersion);
    JResp.TryGetValue<string>('epoch_guid', Result.ChangeLogEpochGuid);
    JResp.TryGetValue<string>('vis_ctx_id', Result.CallerVisibilityContextId);
    if JResp.TryGetValue<TJSONArray>('capabilities', CapsArr) then
      for I := 0 to CapsArr.Count - 1 do
        if StrToFsCapability(CapsArr.Items[I].Value, Cap) then
          Include(Result.Capabilities, Cap);
    if JResp.TryGetValue<TJSONArray>('volumes', VolArr) then
    begin
      SetLength(Result.Volumes, VolArr.Count);
      for I := 0 to VolArr.Count - 1 do
        if VolArr.Items[I] is TJSONObject then
        begin
          TDbFsVolumeStatus.FromJsonObject(TJSONObject(VolArr.Items[I]), VStat);
          Result.Volumes[I] := VStat;
        end;
    end;
    FHelloDone := True;
  finally
    JResp.Free;
  end;
end;

function TDbFsIndexClient.Tier0ScanTree(const Req: TDbFsScanTreeRequest;
  const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
var
  Opts: TDbScanOptions;
  Batch: TList<TDbFsTreeItem>;
  Summary: TDbScanSummary;
  CountOut: UInt64;
  LReasons: TDbFsCompletenessReasons;
begin
  Result := System.Default(TDbFsScanTreeResult);
  Result.Backend := fbFastScannerTier0;
  Opts := TDbScanOptions.Default;
  Opts.IncludeFiles := Req.IncludeFiles;
  Opts.IncludeDirectories := Req.IncludeDirs;
  Opts.Recurse := True;
  Opts.FollowReparsePoints := False;
  CountOut := 0;
  LReasons := [];
  Batch := TList<TDbFsTreeItem>.Create;
  try
    Summary := ScanDirectoryEx(Req.RootPath, Opts,
      function(const E: TDbScanEntry): Boolean
      var
        Item: TDbFsTreeItem;
        TextP, B64P: string;
        Enc: TDbFsNameEncoding;
      begin
        Item := System.Default(TDbFsTreeItem);
        EncodePathLossless(E.Path, Req.SupportsUtf16B64, TextP, B64P, Enc,
          LReasons);
        if Enc = neUtf16LeB64 then
          Item.PathUtf16B64 := B64P
        else
        begin
          Item.RelativePath := TextP;
          Item.Name := ExtractFileName(TextP);
        end;
        Item.NameEncoding := Enc;
        Item.IsDir := E.IsDirectory;
        Item.IsReparsePoint := (E.Attributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
        Item.Attributes := E.Attributes;
        Item.EndOfFile := E.Size;
        Item.AllocationSize := E.Size;
        Item.LastWriteTimeUtc := (UInt64(E.LastWriteTime.dwHighDateTime) shl 32) or
          UInt64(E.LastWriteTime.dwLowDateTime);
        Item.MetaAvailable := True;
        Batch.Add(Item);
        Inc(CountOut);
        Result := True;
        if Batch.Count >= 256 then
        begin
          if Assigned(OnBatch) then
            Result := OnBatch(Batch.ToArray);
          Batch.Clear;
        end;
      end, nil, nil);
    if (Batch.Count > 0) and (Summary.Completion <> scCancelled) and Assigned(OnBatch) then
      OnBatch(Batch.ToArray);
    Result.ItemCount := CountOut;
    Result.CompletenessReasons := LReasons;
    if Summary.Completion = scPartial then
      Include(Result.CompletenessReasons, crPartialIo)
    else if Summary.Completion = scCancelled then
      Include(Result.CompletenessReasons, crCancelled)
    else if Summary.Completion = scFailed then
    begin
      Include(Result.CompletenessReasons, crPartialIo);
      Result.ErrorReason := erVolumeUnavailable;
    end;
    Result.Complete := (Summary.Completion = scComplete) or (Summary.Completion = scPartial);
    Result.SafeForReconcile := ComputeSafeForReconcile(
      Summary.Completion = scComplete, True, True, Result.CompletenessReasons);
    Result.Ok := (Summary.Completion <> scFailed);
  finally
    Batch.Free;
  end;
end;

function TDbFsIndexClient.Tier0Search(
  const Req: TDbFsSearchRequest): TDbFsSearchResult;
var
  Opts: TDbScanOptions;
  Items: TList<TDbFsSearchItem>;
  QLower: string;
  Summary: TDbScanSummary;
  LimitN: Integer;
  LHasMore: Boolean;
begin
  Result := System.Default(TDbFsSearchResult);
  Result.Backend := fbFastScannerTier0;
  if Req.RootPath = '' then
  begin
    Result.ErrorReason := erUnsupportedCapability;
    Result.ErrorMessage := 'Tier-0 FastScanner search requires explicit RootPath';
    Exit;
  end;
  LimitN := Req.Limit;
  if LimitN <= 0 then
    LimitN := DB_FS_INDEX_DEFAULT_LIMIT;
  QLower := LowerCase(Trim(Req.Query));
  Opts := TDbScanOptions.Default;
  Opts.IncludeFiles := Req.IncludeFiles;
  Opts.IncludeDirectories := Req.IncludeDirs;
  Opts.Recurse := True;
  LHasMore := False;
  Items := TList<TDbFsSearchItem>.Create;
  try
    Summary := ScanDirectoryEx(Req.RootPath, Opts,
      function(const E: TDbScanEntry): Boolean
      var
        NameStr: string;
        Item: TDbFsSearchItem;
      begin
        Result := True;
        NameStr := ExtractFileName(E.Path);
        if (QLower <> '') and (Pos(QLower, LowerCase(NameStr)) = 0) then
          Exit;
        if Items.Count >= LimitN then
        begin
          LHasMore := True;
          Exit(False);
        end;
        Item := System.Default(TDbFsSearchItem);
        Item.Name := NameStr;
        Item.Path := E.Path;
        Item.NameEncoding := neUtf8;
        Item.IsDir := E.IsDirectory;
        Item.Attributes := E.Attributes;
        Item.Authoritative := True;
        Item.MetaAvailable := True;
        Item.EndOfFile := E.Size;
        Item.AllocationSize := E.Size;
        Items.Add(Item);
      end, nil, nil);
    if Summary.Completion = scPartial then
      Include(Result.CompletenessReasons, crPartialIo);
    Result.Items := Items.ToArray;
    Result.HasMore := LHasMore;
    Result.SafeForReconcile := (Summary.Completion = scComplete);
    Result.Ok := (Summary.Completion <> scFailed);
  finally
    Items.Free;
  end;
end;

function TDbFsIndexClient.Search(const Req: TDbFsSearchRequest): TDbFsSearchResult;
var
  ErrReason: TDbFsErrorReason;
  ErrMsg, FrameKind, ReasonStr: string;
  JReq, JFrame, JItem: TJSONObject;
  Arr: TJSONArray;
  Items: TList<TDbFsSearchItem>;
  Deadline: UInt64;
  LErr: DWORD;
  I: Integer;
  Item: TDbFsSearchItem;
  S: string;
begin
  Result := System.Default(TDbFsSearchResult);
  if not EnsureConnected(ErrReason, ErrMsg) then
  begin
    if CanFallbackToTier0(ErrReason, FOptions.AllowTier0Fallback) then
    begin
      if FOptions.AllowEverythingForSearch and Assigned(FEverythingHook) and
         (Req.RootPath = '') then
        Exit(FEverythingHook(Req));
      Exit(Tier0Search(Req));
    end;
    Result.ErrorReason := ErrReason;
    Result.ErrorMessage := ErrMsg;
    Exit;
  end;
  Deadline := MakeDeadlineTick(FOptions.TotalTimeoutMs);
  JReq := TJSONObject.Create;
  try
    JReq.AddPair('op', 'search');
    JReq.AddPair('req_id', NextReqId);
    JReq.AddPair('query', Req.Query);
    JReq.AddPair('root_path', Req.RootPath);
    JReq.AddPair('include_files', TJSONBool.Create(Req.IncludeFiles));
    JReq.AddPair('include_dirs', TJSONBool.Create(Req.IncludeDirs));
    JReq.AddPair('limit', TJSONNumber.Create(Req.Limit));
    JReq.AddPair('sort', FsSearchSortToStr(Req.Sort));
    JReq.AddPair('use_pinyin', TJSONBool.Create(Req.UsePinyin));
    JReq.AddPair('allow_skeleton_preview', TJSONBool.Create(Req.AllowSkeletonPreview));
    if not PipeWriteJsonFrame(FHandle, JReq, DB_FS_INDEX_MAX_FRAME_BYTES,
      FStopEvent, FOptions.IdleTimeoutMs, Deadline, LErr, ErrMsg) then
    begin
      Result.ErrorReason := erProtocolError;
      Result.ErrorMessage := ErrMsg;
      ClosePipe;
      Exit;
    end;
  finally
    JReq.Free;
  end;

  Items := TList<TDbFsSearchItem>.Create;
  try
    Result.Backend := fbIndexService;
    while True do
    begin
      if not PipeReadJsonFrame(FHandle, DB_FS_INDEX_MAX_FRAME_BYTES, FStopEvent,
        FOptions.IdleTimeoutMs, Deadline, JFrame, LErr, ErrMsg) then
      begin
        Result.ErrorReason := erProtocolError;
        Result.ErrorMessage := ErrMsg;
        ClosePipe;
        Exit;
      end;
      try
        JFrame.TryGetValue<string>('frame', FrameKind);
        if FrameKind = 'batch' then
        begin
          if JFrame.TryGetValue<TJSONArray>('items', Arr) then
            for I := 0 to Arr.Count - 1 do
              if Arr.Items[I] is TJSONObject then
              begin
                JItem := TJSONObject(Arr.Items[I]);
                Item := System.Default(TDbFsSearchItem);
                JItem.TryGetValue<string>('volume_guid', Item.VolumeGuid);
                if JItem.TryGetValue<string>('file_id', S) then
                  TDbFileId128.TryParseHex(S, Item.FileId);
                if JItem.TryGetValue<string>('name_encoding', S) then
                  StrToFsNameEncoding(S, Item.NameEncoding);
                JItem.TryGetValue<string>('name', Item.Name);
                JItem.TryGetValue<string>('path', Item.Path);
                JItem.TryGetValue<string>('path_utf16_b64', Item.PathUtf16B64);
                JItem.TryGetValue<Boolean>('is_dir', Item.IsDir);
                JItem.TryGetValue<Boolean>('authoritative', Item.Authoritative);
                JItem.TryGetValue<Boolean>('meta_available', Item.MetaAvailable);
                if JItem.TryGetValue<string>('end_of_file', S) then
                  TryParseUInt64Str(S, Item.EndOfFile);
                if JItem.TryGetValue<string>('allocation_size', S) then
                  TryParseUInt64Str(S, Item.AllocationSize);
                if JItem.TryGetValue<string>('last_write_utc', S) then
                  TryParseUInt64Str(S, Item.LastWriteTimeUtc);
                Items.Add(Item);
              end;
        end
        else if FrameKind = 'end' then
        begin
          JFrame.TryGetValue<Boolean>('ok', Result.Ok);
          JFrame.TryGetValue<Boolean>('has_more', Result.HasMore);
          JFrame.TryGetValue<Boolean>('truncated_by_budget', Result.TruncatedByBudget);
          JFrame.TryGetValue<Boolean>('safe_for_reconcile', Result.SafeForReconcile);
          if JFrame.TryGetValue<TJSONArray>('completeness_reasons', Arr) then
            Result.CompletenessReasons := FsJsonArrayToReasons(Arr);
          if JFrame.TryGetValue<string>('error_reason', ReasonStr) then
            StrToFsErrorReason(ReasonStr, Result.ErrorReason);
          JFrame.TryGetValue<string>('error_message', Result.ErrorMessage);
          Break;
        end;
      finally
        JFrame.Free;
      end;
    end;
    Result.Items := Items.ToArray;
  finally
    Items.Free;
  end;
end;

function TDbFsIndexClient.ScanTree(const Req: TDbFsScanTreeRequest;
  const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
var
  ErrReason: TDbFsErrorReason;
  ErrMsg, FrameKind, ReasonStr, S: string;
  JReq, JFrame, JItem, CurObj: TJSONObject;
  Arr: TJSONArray;
  Deadline: UInt64;
  LErr: DWORD;
  I: Integer;
  LAttrI64: Int64;
  LHasEof: Boolean;
  Items: TArray<TDbFsTreeItem>;
begin
  Result := System.Default(TDbFsScanTreeResult);
  if not EnsureConnected(ErrReason, ErrMsg) then
  begin
    // NEVER route scan_tree to Everything! Only Tier-0 FastScanner on absent/stopped service.
    if CanFallbackToTier0(ErrReason, FOptions.AllowTier0Fallback) then
      Exit(Tier0ScanTree(Req, OnBatch));
    Result.ErrorReason := ErrReason;
    Result.ErrorMessage := ErrMsg;
    Exit;
  end;
  Deadline := MakeDeadlineTick(FOptions.TotalTimeoutMs);
  JReq := TJSONObject.Create;
  try
    JReq.AddPair('op', 'scan_tree');
    JReq.AddPair('req_id', NextReqId);
    JReq.AddPair('root_path', Req.RootPath);
    JReq.AddPair('include_files', TJSONBool.Create(Req.IncludeFiles));
    JReq.AddPair('include_dirs', TJSONBool.Create(Req.IncludeDirs));
    JReq.AddPair('policy_digest', Req.PolicyDigest);
    if not PipeWriteJsonFrame(FHandle, JReq, DB_FS_INDEX_MAX_FRAME_BYTES,
      FStopEvent, FOptions.IdleTimeoutMs, Deadline, LErr, ErrMsg) then
    begin
      Result.ErrorReason := erProtocolError;
      Result.ErrorMessage := ErrMsg;
      ClosePipe;
      Exit;
    end;
  finally
    JReq.Free;
  end;
  Result.Backend := fbIndexService;
  while True do
  begin
    if not PipeReadJsonFrame(FHandle, DB_FS_INDEX_MAX_FRAME_BYTES, FStopEvent,
      FOptions.IdleTimeoutMs, Deadline, JFrame, LErr, ErrMsg) then
    begin
      Result.ErrorReason := erProtocolError;
      Result.ErrorMessage := ErrMsg;
      ClosePipe;
      Exit;
    end;
    try
      JFrame.TryGetValue<string>('frame', FrameKind);
      if FrameKind = 'batch' then
      begin
        if JFrame.TryGetValue<TJSONArray>('items', Arr) then
        begin
          SetLength(Items, Arr.Count);
          for I := 0 to Arr.Count - 1 do
            if Arr.Items[I] is TJSONObject then
            begin
              JItem := TJSONObject(Arr.Items[I]);
              Items[I] := System.Default(TDbFsTreeItem);
              if JItem.TryGetValue<string>('file_id', S) then
                TDbFileId128.TryParseHex(S, Items[I].FileId);
              if JItem.TryGetValue<string>('parent_file_id', S) then
                TDbFileId128.TryParseHex(S, Items[I].ParentFileId);
              if JItem.TryGetValue<string>('name_encoding', S) then
                StrToFsNameEncoding(S, Items[I].NameEncoding);
              JItem.TryGetValue<string>('name', Items[I].Name);
              JItem.TryGetValue<string>('path', Items[I].RelativePath);
              JItem.TryGetValue<string>('path_utf16_b64', Items[I].PathUtf16B64);
              JItem.TryGetValue<Boolean>('is_dir', Items[I].IsDir);
              JItem.TryGetValue<Boolean>('is_reparse', Items[I].IsReparsePoint);
              JItem.TryGetValue<Boolean>('is_cloud', Items[I].IsCloudPlaceholder);
              if JItem.TryGetValue<Int64>('attributes', LAttrI64) and (LAttrI64 >= 0) then
                Items[I].Attributes := Cardinal(LAttrI64);
              LHasEof := JItem.TryGetValue<string>('end_of_file', S);
              if LHasEof then
                TryParseUInt64Str(S, Items[I].EndOfFile);
              if JItem.TryGetValue<string>('allocation_size', S) then
                TryParseUInt64Str(S, Items[I].AllocationSize);
              if JItem.TryGetValue<string>('last_write_utc', S) then
                TryParseUInt64Str(S, Items[I].LastWriteTimeUtc);
              if not JItem.TryGetValue<Boolean>('meta_available', Items[I].MetaAvailable) then
                Items[I].MetaAvailable := LHasEof;
            end;
          Inc(Result.ItemCount, UInt64(Length(Items)));
          if Assigned(OnBatch) and (not OnBatch(Items)) then
          begin
            ClosePipe;
            Include(Result.CompletenessReasons, crCancelled);
            Exit;
          end;
        end;
      end
      else if FrameKind = 'end' then
      begin
        JFrame.TryGetValue<Boolean>('ok', Result.Ok);
        JFrame.TryGetValue<Boolean>('complete', Result.Complete);
        JFrame.TryGetValue<Boolean>('safe_for_reconcile', Result.SafeForReconcile);
        JFrame.TryGetValue<Boolean>('resync_required', Result.ResyncRequired);
        if JFrame.TryGetValue<TJSONArray>('completeness_reasons', Arr) then
          Result.CompletenessReasons := FsJsonArrayToReasons(Arr);
        if JFrame.TryGetValue<TJSONObject>('cursor', CurObj) then
          TDbFsCursor.FromJsonObject(CurObj, Result.Cursor);
        if JFrame.TryGetValue<string>('error_reason', ReasonStr) then
          StrToFsErrorReason(ReasonStr, Result.ErrorReason);
        JFrame.TryGetValue<string>('error_message', Result.ErrorMessage);
        Break;
      end;
    finally
      JFrame.Free;
    end;
  end;
end;

function TDbFsIndexClient.Changes(const Req: TDbFsChangesRequest): TDbFsChangesResult;
var
  ErrReason: TDbFsErrorReason;
  ErrMsg, FrameKind, ReasonStr, S: string;
  JReq, JFrame, CurObj, EvObj: TJSONObject;
  Arr: TJSONArray;
  EvList: TList<TDbFsChangeEvent>;
  Ev: TDbFsChangeEvent;
  Deadline: UInt64;
  LErr: DWORD;
  I: Integer;
begin
  Result := System.Default(TDbFsChangesResult);
  if not EnsureConnected(ErrReason, ErrMsg) then
  begin
    // changes requires DeepIndexSvc; never fake with Everything.
    Result.ErrorReason := ErrReason;
    Result.ErrorMessage := ErrMsg;
    Exit;
  end;
  Deadline := MakeDeadlineTick(FOptions.TotalTimeoutMs);
  JReq := TJSONObject.Create;
  try
    JReq.AddPair('op', 'changes');
    JReq.AddPair('req_id', NextReqId);
    JReq.AddPair('root_path', Req.RootPath);
    JReq.AddPair('cursor', Req.Cursor.ToJsonObject);
    JReq.AddPair('max_events', TJSONNumber.Create(Req.MaxEvents));
    JReq.AddPair('policy_digest', Req.PolicyDigest);
    if not PipeWriteJsonFrame(FHandle, JReq, DB_FS_INDEX_MAX_FRAME_BYTES,
      FStopEvent, FOptions.IdleTimeoutMs, Deadline, LErr, ErrMsg) then
    begin
      Result.ErrorReason := erProtocolError;
      Result.ErrorMessage := ErrMsg;
      ClosePipe;
      Exit;
    end;
  finally
    JReq.Free;
  end;
  Result.Backend := fbIndexService;
  EvList := TList<TDbFsChangeEvent>.Create;
  try
    while True do
    begin
      if not PipeReadJsonFrame(FHandle, DB_FS_INDEX_MAX_FRAME_BYTES, FStopEvent,
        FOptions.IdleTimeoutMs, Deadline, JFrame, LErr, ErrMsg) then
      begin
        Result.ErrorReason := erProtocolError;
        Result.ErrorMessage := ErrMsg;
        ClosePipe;
        Exit;
      end;
      try
        JFrame.TryGetValue<string>('frame', FrameKind);
        if FrameKind = 'batch' then
        begin
          if JFrame.TryGetValue<TJSONArray>('items', Arr) then
            for I := 0 to Arr.Count - 1 do
              if Arr.Items[I] is TJSONObject then
              begin
                EvObj := TJSONObject(Arr.Items[I]);
                Ev := System.Default(TDbFsChangeEvent);
                if EvObj.TryGetValue<string>('seq', S) then
                  TryParseUInt64Str(S, Ev.Seq);
                if EvObj.TryGetValue<string>('kind', S) then
                  StrToFsChangeKind(S, Ev.Kind);
                if EvObj.TryGetValue<string>('file_id', S) then
                  TDbFileId128.TryParseHex(S, Ev.FileId);
                EvObj.TryGetValue<Boolean>('visible_old', Ev.VisibleOld);
                EvObj.TryGetValue<Boolean>('visible_new', Ev.VisibleNew);
                EvObj.TryGetValue<string>('old_path', Ev.OldPath);
                EvObj.TryGetValue<string>('new_path', Ev.NewPath);
                EvList.Add(Ev);
              end;
        end
        else if FrameKind = 'end' then
        begin
          JFrame.TryGetValue<Boolean>('ok', Result.Ok);
          JFrame.TryGetValue<Boolean>('resync_required', Result.ResyncRequired);
          JFrame.TryGetValue<Boolean>('root_identity_changed', Result.RootIdentityChanged);
          JFrame.TryGetValue<Boolean>('safe_for_reconcile', Result.SafeForReconcile);
          if JFrame.TryGetValue<TJSONObject>('cursor', CurObj) then
            TDbFsCursor.FromJsonObject(CurObj, Result.Cursor);
          if JFrame.TryGetValue<TJSONArray>('reconcile_scopes', Arr) then
          begin
            SetLength(Result.ReconcileScopes, Arr.Count);
            for I := 0 to Arr.Count - 1 do
              Result.ReconcileScopes[I] := Arr.Items[I].Value;
          end;
          if JFrame.TryGetValue<TJSONArray>('completeness_reasons', Arr) then
            Result.CompletenessReasons := FsJsonArrayToReasons(Arr);
          if JFrame.TryGetValue<string>('error_reason', ReasonStr) then
            StrToFsErrorReason(ReasonStr, Result.ErrorReason);
          Break;
        end;
      finally
        JFrame.Free;
      end;
    end;
    Result.Events := EvList.ToArray;
  finally
    EvList.Free;
  end;
end;

function TDbFsIndexClient.Stats(const Req: TDbFsStatsRequest): TDbFsStatsResult;
var
  ErrReason: TDbFsErrorReason;
  ErrMsg, FrameKind, ReasonStr, S: string;
  JReq, JFrame: TJSONObject;
  Arr: TJSONArray;
  Deadline: UInt64;
  LErr: DWORD;
begin
  Result := System.Default(TDbFsStatsResult);
  Result.Kind := Req.Kind;
  if not EnsureConnected(ErrReason, ErrMsg) then
  begin
    Result.ErrorReason := ErrReason;
    Result.ErrorMessage := ErrMsg;
    Exit;
  end;
  Deadline := MakeDeadlineTick(FOptions.TotalTimeoutMs);
  JReq := TJSONObject.Create;
  try
    JReq.AddPair('op', 'stats');
    JReq.AddPair('req_id', NextReqId);
    JReq.AddPair('root_path', Req.RootPath);
    JReq.AddPair('kind', FsStatsKindToStr(Req.Kind));
    JReq.AddPair('top_limit', TJSONNumber.Create(Req.TopLimit));
    JReq.AddPair('min_size_bytes', UIntToStr(Req.MinSizeBytes));
    if not PipeWriteJsonFrame(FHandle, JReq, DB_FS_INDEX_MAX_FRAME_BYTES,
      FStopEvent, FOptions.IdleTimeoutMs, Deadline, LErr, ErrMsg) then
    begin
      Result.ErrorReason := erProtocolError;
      Result.ErrorMessage := ErrMsg;
      ClosePipe;
      Exit;
    end;
  finally
    JReq.Free;
  end;
  Result.Backend := fbIndexService;
  while True do
  begin
    if not PipeReadJsonFrame(FHandle, DB_FS_INDEX_MAX_FRAME_BYTES, FStopEvent,
      FOptions.IdleTimeoutMs, Deadline, JFrame, LErr, ErrMsg) then
    begin
      Result.ErrorReason := erProtocolError;
      Result.ErrorMessage := ErrMsg;
      ClosePipe;
      Exit;
    end;
    try
      JFrame.TryGetValue<string>('frame', FrameKind);
      if FrameKind = 'end' then
      begin
        JFrame.TryGetValue<Boolean>('ok', Result.Ok);
        JFrame.TryGetValue<Boolean>('safe_for_reconcile', Result.SafeForReconcile);
        if JFrame.TryGetValue<string>('path_logical_bytes', S) then
          TryParseUInt64Str(S, Result.PathLogicalBytes);
        if JFrame.TryGetValue<string>('unique_allocated_bytes', S) then
          TryParseUInt64Str(S, Result.UniqueAllocatedBytes);
        if JFrame.TryGetValue<string>('file_count', S) then
          TryParseUInt64Str(S, Result.FileCount);
        if JFrame.TryGetValue<string>('dir_count', S) then
          TryParseUInt64Str(S, Result.DirCount);
        if JFrame.TryGetValue<string>('denied_dir_count', S) then
          TryParseUInt64Str(S, Result.DeniedDirCount);
        if JFrame.TryGetValue<string>('cloud_placeholder_bytes', S) then
          TryParseUInt64Str(S, Result.CloudPlaceholderBytes);
        if JFrame.TryGetValue<string>('visible_external_hardlink_count', S) then
        begin
          Result.VisibleExternalHardlinkKnown := True;
          TryParseUInt64Str(S, Result.VisibleExternalHardlinkCount);
        end;
        if JFrame.TryGetValue<string>('visible_external_hardlink_bytes', S) then
          TryParseUInt64Str(S, Result.VisibleExternalHardlinkBytes);
        if JFrame.TryGetValue<TJSONArray>('completeness_reasons', Arr) then
          Result.CompletenessReasons := FsJsonArrayToReasons(Arr);
        if JFrame.TryGetValue<string>('error_reason', ReasonStr) then
          StrToFsErrorReason(ReasonStr, Result.ErrorReason);
        Break;
      end;
    finally
      JFrame.Free;
    end;
  end;
end;

end.

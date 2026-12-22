unit IndexSvc.Queries;

{ ============================================================================
  IndexSvc.Queries - Read-Only Query Executors for TDbVolumeIndexEngine

  Split out of IndexSvc.Engine.pas (L1-WP8I) to keep every source unit <= 1500
  lines while preserving zero-copy SoA access and exact public signatures on
  TDbVolumeIndexEngine.
    - NO disk I/O or caller token impersonation ever runs inside SRWLOCK.
    - Search: unique-NameId pre-match, no global total_count, lazy Top-K ACL.
    - ScanTree: FileId128 work stack, DirVersion retry, ring watermark check.
    - Changes: half-open (cursor.Seq, EndSeq], minimal parent reconcile_scopes.
    - Stats: PathLogicalBytes, UniqueAllocatedBytes, visible external hardlinks.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.NtfsIndex,
  DeepBase.Text.Pinyin,
  IndexSvc.Visibility,
  IndexSvc.Engine;

function EngineSearch(Engine: TDbVolumeIndexEngine;
  const Req: TDbFsSearchRequest; const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsSearchResult;
function EngineScanTree(Engine: TDbVolumeIndexEngine;
  const Req: TDbFsScanTreeRequest; const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker;
  const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
function EngineComputeReconcileScope(Engine: TDbVolumeIndexEngine;
  const RootId, OldParentId, NewParentId: TDbFileId128;
  out NeedsFullResync: Boolean): TArray<string>;
function EngineChanges(Engine: TDbVolumeIndexEngine;
  const Req: TDbFsChangesRequest; const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsChangesResult;
function EngineStats(Engine: TDbVolumeIndexEngine;
  const Req: TDbFsStatsRequest; const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsStatsResult;

implementation

type
  // Protected-member friend accessor (zero-copy direct read into SoA columns).
  TEngineAccess = class(TDbVolumeIndexEngine);

procedure AddUniqueStr(var Arr: TArray<string>; const S: string);
var
  I: Integer;
begin
  if S = '' then
    Exit;
  for I := 0 to High(Arr) do
    if SameText(Arr[I], S) then
      Exit;
  I := Length(Arr);
  SetLength(Arr, I + 1);
  Arr[I] := S;
end;

function ContainsAsciiCI(const Haystack, NeedleLower: string): Boolean;
begin
  if NeedleLower = '' then
    Exit(True);
  Result := Pos(NeedleLower, LowerCase(Haystack)) > 0;
end;

function EngineSearch(Engine: TDbVolumeIndexEngine;
  const Req: TDbFsSearchRequest; const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsSearchResult;
type
  TCand = record
    ObjIdx: UInt32;
    EdgeIdx: UInt32;
    ParentObj: UInt32;
    NameId: UInt32;
    Score: Integer;
    MatchKind: Integer;
    IsDir: Boolean;
    IsAuth: Boolean;
    MetaAvail: Boolean;
    EndOfFile: UInt64;
    AllocSize: UInt64;
    LastWriteUtc: UInt64;
    Attrs: DWORD;
    NameSort: string;
  end;
var
  A: TEngineAccess;
  LQueryLower: string;
  LLimit, LMaxChecks, LChecksDone, I, Collected: Integer;
  LDeadline: UInt64;
  LRootObj, E, ChildObj, PObj: UInt32;
  LIsSkeleton: Boolean;
  LCands: TList<TCand>;
  C: TCand;
  LScratch: TDbPinyinScratch;
  LName: string;
  LPyKind: TDbPinyinMatchKind;
  LChainIds: TArray<TDbFileId128>;
  LChainNames: TArray<string>;
  LFullPath, LTextPath, LB64: string;
  LEnc: TDbFsNameEncoding;
  LItem: TDbFsSearchItem;
  LItems: TList<TDbFsSearchItem>;
  LVis: TDbVisibilityCheckResult;
  LRetryEx, LQueryIsAscii: Boolean;
  LNameScore: TArray<SmallInt>;
  LNamePyKind: TArray<Byte>;
  LQBytes: TBytes;
  LNId, LOff, LNextOff: UInt32;
  LNameLen, LQLen, J, K: Integer;
  LB: Byte;
  LAsciiHit: Boolean;
begin
  A := TEngineAccess(Engine);
  Result := System.Default(TDbFsSearchResult);
  Result.Backend := fbIndexService;
  LLimit := Req.Limit;
  if LLimit <= 0 then
    LLimit := DB_FS_INDEX_DEFAULT_LIMIT;
  if LLimit > DB_FS_INDEX_MAX_LIMIT then
    LLimit := DB_FS_INDEX_MAX_LIMIT;
  LMaxChecks := Req.MaxAuthChecks;
  if LMaxChecks <= 0 then
    LMaxChecks := DB_FS_INDEX_DEFAULT_MAX_AUTH_CHECKS;
  if Req.AuthDeadlineMs > 0 then
    LDeadline := GetTickCount64 + UInt64(Req.AuthDeadlineMs)
  else
    LDeadline := GetTickCount64 + UInt64(DB_FS_INDEX_DEFAULT_AUTH_DEADLINE_MS);

  LQueryLower := LowerCase(Trim(Req.Query));
  LCands := TList<TCand>.Create;
  LItems := TList<TDbFsSearchItem>.Create;
  try
    // Phase 1: short shared lock to collect candidate edges (no ACL I/O!).
    A.LockShared;
    try
      Result.Generation := A.FGeneration;
      if A.FVolumeState = vsUnavailable then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Result.ErrorMessage := 'Volume index unavailable';
        Exit;
      end;
      LIsSkeleton := (A.FVolumeState = vsBuildingSkeleton);
      if LIsSkeleton and (not Req.AllowSkeletonPreview) then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Result.ErrorMessage := 'Volume skeleton preview disabled';
        Exit;
      end;
      if LIsSkeleton then
        Include(Result.CompletenessReasons, crSkeletonOnly);
      if A.FHasDirtyMeta then
        Include(Result.CompletenessReasons, crMetadataDirty);

      LRootObj := A.ResolvePathLocked(Req.RootPath);
      if (Req.RootPath <> '') and (LRootObj = DB_INVALID_IDX) then
      begin
        Result.Ok := True;
        Exit;
      end;

      // Pre-match unique NameIds once (eliminates repeated UTF-8 decode & pinyin DP on duplicate names).
      SetLength(LNameScore, A.FNameCount);
      SetLength(LNamePyKind, A.FNameCount);
      LQueryIsAscii := True;
      LQLen := Length(LQueryLower);
      SetLength(LQBytes, LQLen);
      for J := 1 to LQLen do
      begin
        if Ord(LQueryLower[J]) >= $80 then
        begin
          LQueryIsAscii := False;
          Break;
        end;
        LQBytes[J - 1] := Byte(Ord(LQueryLower[J]));
      end;

      LScratch := System.Default(TDbPinyinScratch);
      if (LQLen > 0) and (A.FNameCount > 0) then
      begin
        for LNId := 0 to A.FNameCount - 1 do
        begin
          LOff := A.FNameOffsets[LNId];
          LNextOff := A.FNameOffsets[LNId + 1];
          LNameLen := Integer(LNextOff - LOff);
          if LQueryIsAscii and (LNameLen > 0) and (not A.FSurrogateNames.ContainsKey(LNId)) then
          begin
            LAsciiHit := False;
            if LNameLen >= LQLen then
              for J := 0 to LNameLen - LQLen do
              begin
                LAsciiHit := True;
                for K := 0 to LQLen - 1 do
                begin
                  LB := A.FNameArena[LOff + UInt32(J + K)];
                  if (LB >= 65) and (LB <= 90) then
                    LB := LB + 32;
                  if LB <> LQBytes[K] then
                  begin
                    LAsciiHit := False;
                    Break;
                  end;
                end;
                if LAsciiHit then
                  Break;
              end;
            if LAsciiHit then
            begin
              if LNameLen = LQLen then
                LNameScore[LNId] := 100
              else
                LNameScore[LNId] := 60;
            end
            else if Req.UsePinyin and A.FPinyinPool.HasEntry(LNId) and
                    A.FPinyinPool.MatchNameId(LNId, LQueryLower, LScratch, LPyKind) then
            begin
              LNamePyKind[LNId] := Byte(Ord(LPyKind));
              LNameScore[LNId] := SmallInt(30 + Ord(LPyKind) * 5);
            end;
          end
          else
          begin
            LName := A.GetNameLocked(LNId);
            if SameText(LName, Req.Query) then
              LNameScore[LNId] := 100
            else if ContainsAsciiCI(LName, LQueryLower) then
              LNameScore[LNId] := 60
            else if Req.UsePinyin and A.FPinyinPool.HasEntry(LNId) and
                    A.FPinyinPool.MatchNameId(LNId, LQueryLower, LScratch, LPyKind) then
            begin
              LNamePyKind[LNId] := Byte(Ord(LPyKind));
              LNameScore[LNId] := SmallInt(30 + Ord(LPyKind) * 5);
            end;
          end;
        end;
      end;

      for E := 0 to A.FEdgeCount - 1 do
      begin
        if (A.FEdgeState[E] and DB_EDGE_DELETED) <> 0 then
          Continue;
        C.IsAuth := (TDbFsEdgeState(A.FEdgeState[E] and DB_EDGE_STATE_MASK) = esAuthoritative);
        if (not C.IsAuth) and (not Req.AllowSkeletonPreview) then
          Continue;
        C.NameId := A.FEdgeNameId[E];
        if LQLen = 0 then
        begin
          C.Score := 10;
          C.MatchKind := 0;
        end
        else
        begin
          C.Score := LNameScore[C.NameId];
          if C.Score = 0 then
            Continue;
          C.MatchKind := LNamePyKind[C.NameId];
        end;
        ChildObj := A.FEdgeChildObj[E];
        PObj := A.FEdgeParentObj[E];
        C.IsDir := (A.FObjFlags[ChildObj] and DB_OBJ_FLAG_DIR) <> 0;
        if (C.IsDir and (not Req.IncludeDirs)) or ((not C.IsDir) and (not Req.IncludeFiles)) then
          Continue;
        if (LRootObj <> DB_INVALID_IDX) and
           ((ChildObj = LRootObj) or (not A.IsAncestorLocked(LRootObj, ChildObj))) then
          Continue;

        C.ObjIdx := ChildObj;
        C.EdgeIdx := E;
        C.ParentObj := PObj;
        C.Attrs := A.FObjAttrs[ChildObj];
        C.MetaAvail := C.IsAuth and (A.GetObjMetaStateLocked(ChildObj) in [msHydrated, msDirty]);
        if C.MetaAvail then
        begin
          C.EndOfFile := A.FObjEndOfFile[ChildObj];
          C.AllocSize := A.FObjAllocSize[ChildObj];
          C.LastWriteUtc := A.FObjLastWriteUtc[ChildObj];
        end
        else
        begin
          C.EndOfFile := 0;
          C.AllocSize := 0;
          C.LastWriteUtc := 0;
        end;
        C.NameSort := LowerCase(A.GetNameLocked(C.NameId));
        LCands.Add(C);
      end;
    finally
      A.UnlockShared;
    end;

    // Sort candidates strictly according to requested sort order.
    LCands.Sort(TComparer<TCand>.Construct(
      function(const L, R: TCand): Integer
      begin
        case Req.Sort of
          ssNameAsc:
            Result := CompareStr(L.NameSort, R.NameSort);
          ssSizeDesc:
            if L.EndOfFile > R.EndOfFile then Result := -1
            else if L.EndOfFile < R.EndOfFile then Result := 1
            else Result := CompareStr(L.NameSort, R.NameSort);
          ssMtimeDesc:
            if L.LastWriteUtc > R.LastWriteUtc then Result := -1
            else if L.LastWriteUtc < R.LastWriteUtc then Result := 1
            else Result := CompareStr(L.NameSort, R.NameSort);
        else
          Result := R.Score - L.Score;
          if Result = 0 then
            Result := CompareStr(L.NameSort, R.NameSort);
        end;
      end));

    // Phase 2: lazy ACL verification strictly outside SRWLOCK, stopping at Limit+1.
    LChecksDone := 0;
    Collected := 0;
    for I := 0 to LCands.Count - 1 do
    begin
      if (LChecksDone >= LMaxChecks) or (GetTickCount64 >= LDeadline) then
      begin
        Result.TruncatedByBudget := True;
        Include(Result.CompletenessReasons, crBudgetTruncated);
        Break;
      end;
      C := LCands[I];
      A.LockShared;
      try
        if not A.BuildChainFromObjLocked(C.ParentObj, LChainIds, LChainNames, LFullPath) then
          Continue;
        LName := A.GetNameLocked(C.NameId);
        LFullPath := EngineJoinWinPath(LFullPath, LName);
      finally
        A.UnlockShared;
      end;
      Inc(LChecksDone);
      LVis := A.CheckDirVisWithRetry(Checker, Caller, LChainIds, LChainNames, True, LRetryEx);
      if LRetryEx then
        Include(Result.CompletenessReasons, crAuthRetryExhausted);
      if LVis <> vrAllowed then
        Continue;

      Inc(Collected);
      if Collected > LLimit then
      begin
        Result.HasMore := True;
        Break;
      end;

      LItem := System.Default(TDbFsSearchItem);
      LItem.VolumeGuid := A.FVolumeGuid;
      A.LockShared;
      try
        LItem.FileId := A.GetObjFileIdLocked(C.ObjIdx);
        LItem.ParentFileId := A.GetObjFileIdLocked(C.ParentObj);
      finally
        A.UnlockShared;
      end;
      EncodePathLossless(LFullPath, Req.SupportsUtf16B64, LTextPath, LB64, LEnc,
        Result.CompletenessReasons);
      LItem.Name := LName;
      if LEnc = neUtf16LeB64 then
      begin
        LItem.Name := '';
        LItem.Path := '';
        LItem.PathUtf16B64 := LB64;
      end
      else
        LItem.Path := LTextPath;
      LItem.NameEncoding := LEnc;
      LItem.IsDir := C.IsDir;
      LItem.IsReparsePoint := (C.Attrs and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
      LItem.IsCloudPlaceholder := IsCloudPlaceholderAttrs(C.Attrs);
      LItem.Attributes := C.Attrs;
      LItem.Authoritative := C.IsAuth and (not LIsSkeleton);
      LItem.MetaAvailable := C.MetaAvail;
      LItem.EndOfFile := C.EndOfFile;
      LItem.AllocationSize := C.AllocSize;
      LItem.LastWriteTimeUtc := C.LastWriteUtc;
      LItem.MatchScore := C.Score;
      LItem.MatchKind := C.MatchKind;
      LItems.Add(LItem);
    end;

    Result.Items := LItems.ToArray;
    Result.SafeForReconcile := ComputeSafeForReconcile(not Result.TruncatedByBudget,
      True, True, Result.CompletenessReasons);
    Result.Ok := True;
  finally
    LItems.Free;
    LCands.Free;
  end;
end;

function EngineScanTree(Engine: TDbVolumeIndexEngine;
  const Req: TDbFsScanTreeRequest; const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker;
  const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
type
  TChildSnap = record
    FileId: TDbFileId128;
    Name: string;
    IsDir: Boolean;
    IsReparse: Boolean;
    IsCloud: Boolean;
    Attrs: DWORD;
    EndOfFile: UInt64;
    AllocSize: UInt64;
    LastWriteUtc: UInt64;
    MetaAvail: Boolean;
  end;
var
  A: TEngineAccess;
  LEpoch: string;
  LStartSeq: UInt64;
  LRootId, LCurDirId: TDbFileId128;
  LStack: TList<TDbFileId128>;
  LChildren: TArray<TChildSnap>;
  LBatch: TList<TDbFsTreeItem>;
  LDirIdx, LMetaIdx, LVer1, LVer2, E, CIdx: UInt32;
  LAttempt, I: Integer;
  LDirPath, LItemPath, LTextPath, LB64: string;
  LChainIds: TArray<TDbFileId128>;
  LChainNames: TArray<string>;
  LVis: TDbVisibilityCheckResult;
  LRetryEx, LInRing, LRootUnchanged, LCancelled: Boolean;
  LChild: TChildSnap;
  LTreeItem: TDbFsTreeItem;
  LEnc: TDbFsNameEncoding;
begin
  A := TEngineAccess(Engine);
  Result := System.Default(TDbFsScanTreeResult);
  Result.Backend := fbIndexService;
  LStack := TList<TDbFileId128>.Create;
  LBatch := TList<TDbFsTreeItem>.Create;
  try
    // Step 1: atomically snapshot epoch, StartSeq, and RootFileId128.
    A.LockShared;
    try
      Result.Generation := A.FGeneration;
      if A.FVolumeState = vsBuildingSkeleton then
      begin
        Include(Result.CompletenessReasons, crSkeletonOnly);
        Result.ErrorReason := erVolumeUnavailable;
        Result.ErrorMessage := 'Skeleton-only volume cannot serve scan_tree';
        Exit;
      end;
      if A.FVolumeState = vsUnavailable then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Exit;
      end;
      if A.FHasDirtyMeta then
        Include(Result.CompletenessReasons, crMetadataDirty);
      LDirIdx := A.ResolvePathLocked(Req.RootPath);
      if LDirIdx = DB_INVALID_IDX then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Result.ErrorMessage := 'Root path not found in index';
        Exit;
      end;
      LEpoch := A.FEpochGuid;
      LStartSeq := A.FHeadSeq;
      LRootId := A.GetObjFileIdLocked(LDirIdx);
    finally
      A.UnlockShared;
    end;

    LStack.Add(LRootId);
    LCancelled := False;
    while (LStack.Count > 0) and (not LCancelled) do
    begin
      LCurDirId := LStack[LStack.Count - 1];
      LStack.Delete(LStack.Count - 1);

      // Step 2: dir-versioned copy of direct children (never hold array index across lock!).
      LChildren := nil;
      for LAttempt := 1 to DB_FS_INDEX_MAX_DIR_RETRIES do
      begin
        A.LockShared;
        try
          LDirIdx := A.FindObjIdxLocked(LCurDirId);
          if LDirIdx = DB_INVALID_IDX then
          begin
            LChildren := nil;
            Break;
          end;
          if A.FFailedDirs.ContainsKey(LCurDirId) then
            Include(Result.CompletenessReasons, crPartialIo);
          LMetaIdx := A.FObjDirMetaIdx[LDirIdx];
          if LMetaIdx = 0 then
            Break;
          LVer1 := A.FDirMetas[LMetaIdx - 1].DirVersion;
          A.BuildChainFromObjLocked(LDirIdx, LChainIds, LChainNames, LDirPath);
          SetLength(LChildren, 0);
          E := A.FDirMetas[LMetaIdx - 1].FirstChildEdge;
          while E <> DB_INVALID_IDX do
          begin
            if ((A.FEdgeState[E] and DB_EDGE_DELETED) = 0) and
               (TDbFsEdgeState(A.FEdgeState[E] and DB_EDGE_STATE_MASK) = esAuthoritative) then
            begin
              CIdx := A.FEdgeChildObj[E];
              LChild.FileId := A.GetObjFileIdLocked(CIdx);
              LChild.Name := A.GetNameLocked(A.FEdgeNameId[E]);
              LChild.IsDir := (A.FObjFlags[CIdx] and DB_OBJ_FLAG_DIR) <> 0;
              LChild.IsReparse := (A.FObjFlags[CIdx] and DB_OBJ_FLAG_REPARSE) <> 0;
              LChild.IsCloud := (A.FObjFlags[CIdx] and DB_OBJ_FLAG_CLOUD) <> 0;
              LChild.Attrs := A.FObjAttrs[CIdx];
              LChild.MetaAvail := A.GetObjMetaStateLocked(CIdx) in [msHydrated, msDirty];
              LChild.EndOfFile := A.FObjEndOfFile[CIdx];
              LChild.AllocSize := A.FObjAllocSize[CIdx];
              LChild.LastWriteUtc := A.FObjLastWriteUtc[CIdx];
              I := Length(LChildren);
              SetLength(LChildren, I + 1);
              LChildren[I] := LChild;
            end;
            E := A.FEdgeNextSibling[E];
          end;
          LVer2 := A.FDirMetas[LMetaIdx - 1].DirVersion;
        finally
          A.UnlockShared;
        end;
        if LVer1 = LVer2 then
          Break;
        if LAttempt = DB_FS_INDEX_MAX_DIR_RETRIES then
          Include(Result.CompletenessReasons, crDirRetryExhausted);
      end;

      if Length(LChainIds) = 0 then
        Continue;

      // Step 3: ACL verification strictly outside SRWLOCK.
      LVis := A.CheckDirVisWithRetry(Checker, Caller, LChainIds, LChainNames, True, LRetryEx);
      if LRetryEx then
        Include(Result.CompletenessReasons, crAuthRetryExhausted);
      if LVis <> vrAllowed then
      begin
        if LVis = vrError then
          Include(Result.CompletenessReasons, crPartialIo);
        Continue;
      end;

      // Deterministic order by FileId128.
      TArray.Sort<TChildSnap>(LChildren, TComparer<TChildSnap>.Construct(
        function(const L, R: TChildSnap): Integer
        begin
          Result := L.FileId.CompareTo(R.FileId);
        end));

      LBatch.Clear;
      for I := 0 to High(LChildren) do
      begin
        LChild := LChildren[I];
        if LChild.IsDir and (not LChild.IsReparse) then
          LStack.Add(LChild.FileId);
        if (LChild.IsDir and (not Req.IncludeDirs)) or
           ((not LChild.IsDir) and (not Req.IncludeFiles)) then
          Continue;
        LItemPath := EngineJoinWinPath(LDirPath, LChild.Name);
        EncodePathLossless(LItemPath, Req.SupportsUtf16B64, LTextPath, LB64, LEnc,
          Result.CompletenessReasons);
        LTreeItem := System.Default(TDbFsTreeItem);
        LTreeItem.FileId := LChild.FileId;
        LTreeItem.ParentFileId := LCurDirId;
        if LEnc = neUtf16LeB64 then
        begin
          LTreeItem.Name := '';
          LTreeItem.RelativePath := '';
          LTreeItem.PathUtf16B64 := LB64;
        end
        else
        begin
          LTreeItem.Name := LChild.Name;
          LTreeItem.RelativePath := LTextPath;
        end;
        LTreeItem.NameEncoding := LEnc;
        LTreeItem.IsDir := LChild.IsDir;
        LTreeItem.IsReparsePoint := LChild.IsReparse;
        LTreeItem.IsCloudPlaceholder := LChild.IsCloud;
        LTreeItem.Attributes := LChild.Attrs;
        LTreeItem.EndOfFile := LChild.EndOfFile;
        LTreeItem.AllocationSize := LChild.AllocSize;
        LTreeItem.LastWriteTimeUtc := LChild.LastWriteUtc;
        LTreeItem.MetaAvailable := LChild.MetaAvail;
        LBatch.Add(LTreeItem);
        Inc(Result.ItemCount);
        if LBatch.Count >= 256 then
        begin
          if Assigned(OnBatch) and (not OnBatch(LBatch.ToArray)) then
          begin
            LCancelled := True;
            Include(Result.CompletenessReasons, crCancelled);
            Break;
          end;
          LBatch.Clear;
        end;
      end;
      if (not LCancelled) and (LBatch.Count > 0) and Assigned(OnBatch) then
      begin
        if not OnBatch(LBatch.ToArray) then
        begin
          LCancelled := True;
          Include(Result.CompletenessReasons, crCancelled);
        end;
      end;
    end;

    // Step 4: verify epoch, root identity, and ring window before end frame.
    A.LockShared;
    try
      LInRing := (LStartSeq >= A.RingMinSeqLocked);
      LRootUnchanged := (A.FEpochGuid = LEpoch) and (A.ResolvePathLocked(Req.RootPath) <> DB_INVALID_IDX) and
        A.GetObjFileIdLocked(A.ResolvePathLocked(Req.RootPath)).Equals(LRootId);
    finally
      A.UnlockShared;
    end;
    if not LInRing then
    begin
      Include(Result.CompletenessReasons, crRingOverflow);
      Result.ResyncRequired := True;
    end;
    if not LRootUnchanged then
    begin
      Include(Result.CompletenessReasons, crRootIdentityChanged);
      Result.ResyncRequired := True;
    end;

    Result.Complete := not LCancelled;
    Result.SafeForReconcile := ComputeSafeForReconcile(Result.Complete, LInRing,
      LRootUnchanged, Result.CompletenessReasons);
    Result.Cursor.VolumeGuid := A.FVolumeGuid;
    Result.Cursor.RootFileId := LRootId;
    Result.Cursor.ChangeLogEpochGuid := LEpoch;
    Result.Cursor.Seq := LStartSeq;
    Result.Cursor.CallerVisibilityContextId := Caller.ContextId;
    Result.Cursor.PolicyDigest := Req.PolicyDigest;
    Result.Ok := True;
  finally
    LBatch.Free;
    LStack.Free;
  end;
end;

function EngineComputeReconcileScope(Engine: TDbVolumeIndexEngine;
  const RootId, OldParentId, NewParentId: TDbFileId128;
  out NeedsFullResync: Boolean): TArray<string>;
var
  A: TEngineAccess;
  RootIdx: UInt32;

  function NearestVerifiableParent(const PId: TDbFileId128): string;
  var
    Cur, E, Depth: UInt32;
    Ids: TArray<TDbFileId128>;
    Names: TArray<string>;
    Full: string;
    Found: Boolean;
  begin
    Result := '';
    if PId.IsZero then
      Exit;
    Cur := A.FindObjIdxLocked(PId);
    Depth := 0;
    while (Cur <> DB_INVALID_IDX) and (Depth < 64) do
    begin
      if A.IsAncestorLocked(RootIdx, Cur) then
      begin
        if A.BuildChainFromObjLocked(Cur, Ids, Names, Full) then
          Exit(Full);
      end;
      E := A.FObjFirstEdge[Cur];
      Found := False;
      while E <> DB_INVALID_IDX do
      begin
        if (A.FEdgeState[E] and DB_EDGE_DELETED) = 0 then
        begin
          Cur := A.FEdgeParentObj[E];
          Found := True;
          Break;
        end;
        E := A.FEdgeNextObjEdge[E];
      end;
      if not Found then
        Break;
      Inc(Depth);
    end;
  end;

var
  OldScope, NewScope: string;
begin
  A := TEngineAccess(Engine);
  Result := nil;
  NeedsFullResync := False;
  A.LockShared;
  try
    RootIdx := A.FindObjIdxLocked(RootId);
    if RootIdx = DB_INVALID_IDX then
    begin
      NeedsFullResync := True;
      Exit;
    end;
    OldScope := NearestVerifiableParent(OldParentId);
    NewScope := NearestVerifiableParent(NewParentId);
    AddUniqueStr(Result, OldScope);
    AddUniqueStr(Result, NewScope);
    if Length(Result) = 0 then
      NeedsFullResync := True;
  finally
    A.UnlockShared;
  end;
end;

function EngineChanges(Engine: TDbVolumeIndexEngine;
  const Req: TDbFsChangesRequest; const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsChangesResult;
var
  A: TEngineAccess;
  LEndSeq, LMinSeq, S: UInt64;
  LRootIdx: UInt32;
  LRootId: TDbFileId128;
  LBatch: TList<TDbChangeRingEntry>;
  LEvents: TList<TDbFsChangeEvent>;
  Entry: TDbChangeRingEntry;
  Ev: TDbFsChangeEvent;
  LScopes, LAllScopes: TArray<string>;
  LNeedsResync, LRetryEx: Boolean;
  LOldIds, LNewIds: TArray<TDbFileId128>;
  LOldNames, LNewNames: TArray<string>;
  LOldPath, LNewPath, LText, LB64: string;
  LEnc: TDbFsNameEncoding;
  I, J: Integer;
begin
  A := TEngineAccess(Engine);
  Result := System.Default(TDbFsChangesResult);
  Result.Backend := fbIndexService;
  LBatch := TList<TDbChangeRingEntry>.Create;
  LEvents := TList<TDbFsChangeEvent>.Create;
  try
    A.LockShared;
    try
      Result.Generation := A.FGeneration;
      // Strict cursor binding validation (including post-restart new EpochGuid).
      if (Req.Cursor.ChangeLogEpochGuid = '') or
         (Req.Cursor.ChangeLogEpochGuid <> A.FEpochGuid) or
         (Req.Cursor.VolumeGuid <> A.FVolumeGuid) or
         (Req.Cursor.CallerVisibilityContextId <> Caller.ContextId) or
         (Req.Cursor.PolicyDigest <> Caller.PolicyDigest) then
      begin
        Result.ResyncRequired := True;
        Result.ErrorReason := erResyncRequired;
        Result.Ok := True;
        Exit;
      end;
      LRootIdx := A.ResolvePathLocked(Req.RootPath);
      if LRootIdx = DB_INVALID_IDX then
      begin
        Result.RootIdentityChanged := True;
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRootIdentityChanged);
        Result.Ok := True;
        Exit;
      end;
      LRootId := A.GetObjFileIdLocked(LRootIdx);
      if not LRootId.Equals(Req.Cursor.RootFileId) then
      begin
        Result.RootIdentityChanged := True;
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRootIdentityChanged);
        Result.Ok := True;
        Exit;
      end;
      LMinSeq := A.RingMinSeqLocked;
      LEndSeq := A.FHeadSeq;
      if (Req.Cursor.Seq > LEndSeq) or (Req.Cursor.Seq < LMinSeq) then
      begin
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRingOverflow);
        Result.Ok := True;
        Exit;
      end;
      // Half-open interval: (cursor.Seq, EndSeq].
      S := Req.Cursor.Seq + 1;
      while (S <= LEndSeq) and ((Req.MaxEvents <= 0) or (LBatch.Count < Req.MaxEvents)) do
      begin
        LBatch.Add(A.FChangeRing[Integer((S - 1) mod A.FRingCap)]);
        Inc(S);
      end;
      if S <= LEndSeq then
        LEndSeq := S - 1;
    finally
      A.UnlockShared;
    end;

    LAllScopes := nil;
    for I := 0 to LBatch.Count - 1 do
    begin
      Entry := LBatch[I];
      if Entry.Kind = ckOverflow then
      begin
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRingOverflow);
        Break;
      end;
      if Entry.FileId.Equals(LRootId) and (Entry.Kind in [ckDelete, ckRenameMove]) then
      begin
        Result.RootIdentityChanged := True;
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRootIdentityChanged);
        Ev := System.Default(TDbFsChangeEvent);
        Ev.Seq := Entry.Seq;
        Ev.Kind := ckRootIdentityChanged;
        Ev.FileId := Entry.FileId;
        Ev.UtcTime := Entry.UtcTime;
        LEvents.Add(Ev);
        Break;
      end;

      Ev := System.Default(TDbFsChangeEvent);
      Ev.Seq := Entry.Seq;
      Ev.Kind := Entry.Kind;
      Ev.FileId := Entry.FileId;
      Ev.OldParentFileId := Entry.OldParentFileId;
      Ev.NewParentFileId := Entry.NewParentFileId;
      Ev.UtcTime := Entry.UtcTime;

      // Verify old parent visibility outside lock; never leak hidden deleted path!
      if not Entry.OldParentFileId.IsZero then
      begin
        A.LockShared;
        try
          LOldIds := nil; LOldNames := nil; LOldPath := '';
          if A.FindObjIdxLocked(Entry.OldParentFileId) <> DB_INVALID_IDX then
            A.BuildChainFromObjLocked(A.FindObjIdxLocked(Entry.OldParentFileId),
              LOldIds, LOldNames, LOldPath);
        finally
          A.UnlockShared;
        end;
        if (Length(LOldIds) > 0) and
           (A.CheckDirVisWithRetry(Checker, Caller, LOldIds, LOldNames, True, LRetryEx) = vrAllowed) then
        begin
          Ev.VisibleOld := True;
          EncodePathLossless(Entry.OldPath, Req.SupportsUtf16B64, LText, LB64, LEnc,
            Result.CompletenessReasons);
          if LEnc = neUtf16LeB64 then
          begin
            Ev.OldPathUtf16B64 := LB64;
            Ev.NameEncoding := neUtf16LeB64;
          end
          else
            Ev.OldPath := LText;
        end
        else
          Ev.VisibleOld := False;
      end;

      if not Entry.NewParentFileId.IsZero then
      begin
        A.LockShared;
        try
          LNewIds := nil; LNewNames := nil; LNewPath := '';
          if A.FindObjIdxLocked(Entry.NewParentFileId) <> DB_INVALID_IDX then
            A.BuildChainFromObjLocked(A.FindObjIdxLocked(Entry.NewParentFileId),
              LNewIds, LNewNames, LNewPath);
        finally
          A.UnlockShared;
        end;
        if (Length(LNewIds) > 0) and
           (A.CheckDirVisWithRetry(Checker, Caller, LNewIds, LNewNames, True, LRetryEx) = vrAllowed) then
        begin
          Ev.VisibleNew := True;
          EncodePathLossless(Entry.NewPath, Req.SupportsUtf16B64, LText, LB64, LEnc,
            Result.CompletenessReasons);
          if LEnc = neUtf16LeB64 then
          begin
            Ev.NewPathUtf16B64 := LB64;
            Ev.NameEncoding := neUtf16LeB64;
          end
          else
            Ev.NewPath := LText;
        end
        else
          Ev.VisibleNew := False;
      end;

      // Compute minimal verifiable parent reconcile_scopes (never old deleted dir!).
      LScopes := EngineComputeReconcileScope(Engine, LRootId, Entry.OldParentFileId,
        Entry.NewParentFileId, LNeedsResync);
      if LNeedsResync then
      begin
        Result.ResyncRequired := True;
        Break;
      end;
      for J := 0 to High(LScopes) do
        AddUniqueStr(LAllScopes, LScopes[J]);
      if Ev.VisibleOld or Ev.VisibleNew then
        LEvents.Add(Ev);
    end;

    Result.Events := LEvents.ToArray;
    Result.ReconcileScopes := LAllScopes;
    // Always advance cursor to EndSeq even when 0 visible events occurred.
    Result.Cursor := Req.Cursor;
    Result.Cursor.Seq := LEndSeq;
    Result.SafeForReconcile := ComputeSafeForReconcile(not Result.ResyncRequired,
      not (crRingOverflow in Result.CompletenessReasons),
      not Result.RootIdentityChanged, Result.CompletenessReasons);
    Result.Ok := True;
  finally
    LEvents.Free;
    LBatch.Free;
  end;
end;

function EngineStats(Engine: TDbVolumeIndexEngine;
  const Req: TDbFsStatsRequest; const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsStatsResult;
type
  TStatEdge = record
    ObjIdx: UInt32;
    ParentObj: UInt32;
    NameId: UInt32;
    IsDir: Boolean;
    IsCloud: Boolean;
    EndOfFile: UInt64;
    AllocSize: UInt64;
    Attrs: DWORD;
    LastWriteUtc: UInt64;
    ExternalParents: TArray<UInt32>;
    ExternalEdgeIds: TArray<UInt32>;
  end;
var
  A: TEngineAccess;
  LRootObj, E, OE, ChildObj, PObj: UInt32;
  LEdges: TList<TStatEdge>;
  SeenObjs: TDictionary<UInt32, Byte>;
  SeenExtObjs: TDictionary<UInt32, Byte>;
  SeenExtEdges: TDictionary<UInt32, Byte>;
  SizeMap: TDictionary<UInt64, TDbFsSizeGroup>;
  SE: TStatEdge;
  LIds: TArray<TDbFileId128>;
  LNames: TArray<string>;
  LPath, LText, LB64: string;
  LRetryEx, AllExtKnown: Boolean;
  I, J: Integer;
  LVis: TDbVisibilityCheckResult;
  LTop: TList<TDbFsTreeItem>;
  LItem: TDbFsTreeItem;
  LEnc: TDbFsNameEncoding;
  LGroup: TDbFsSizeGroup;
  Pair: TPair<UInt64, TDbFsSizeGroup>;
  LGroups: TList<TDbFsSizeGroup>;
  ExtArr: TList<UInt32>;
  ExtEdgeArr: TList<UInt32>;
begin
  A := TEngineAccess(Engine);
  Result := System.Default(TDbFsStatsResult);
  Result.Backend := fbIndexService;
  Result.Kind := Req.Kind;
  LEdges := TList<TStatEdge>.Create;
  SeenObjs := TDictionary<UInt32, Byte>.Create;
  SeenExtObjs := TDictionary<UInt32, Byte>.Create;
  SeenExtEdges := TDictionary<UInt32, Byte>.Create;
  SizeMap := TDictionary<UInt64, TDbFsSizeGroup>.Create;
  LTop := TList<TDbFsTreeItem>.Create;
  LGroups := TList<TDbFsSizeGroup>.Create;
  ExtArr := TList<UInt32>.Create;
  ExtEdgeArr := TList<UInt32>.Create;
  try
    A.LockShared;
    try
      Result.Generation := A.FGeneration;
      if A.FVolumeState = vsBuildingSkeleton then
      begin
        Include(Result.CompletenessReasons, crSkeletonOnly);
        Result.ErrorReason := erVolumeUnavailable;
        Exit;
      end;
      if A.FHasDirtyMeta then
        Include(Result.CompletenessReasons, crMetadataDirty);
      LRootObj := A.ResolvePathLocked(Req.RootPath);
      if LRootObj = DB_INVALID_IDX then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Exit;
      end;
      for E := 0 to A.FEdgeCount - 1 do
      begin
        if ((A.FEdgeState[E] and DB_EDGE_DELETED) <> 0) or
           (TDbFsEdgeState(A.FEdgeState[E] and DB_EDGE_STATE_MASK) <> esAuthoritative) then
          Continue;
        PObj := A.FEdgeParentObj[E];
        if not A.IsAncestorLocked(LRootObj, PObj) then
          Continue;
        ChildObj := A.FEdgeChildObj[E];
        SE := System.Default(TStatEdge);
        SE.ObjIdx := ChildObj;
        SE.ParentObj := PObj;
        SE.NameId := A.FEdgeNameId[E];
        SE.IsDir := (A.FObjFlags[ChildObj] and DB_OBJ_FLAG_DIR) <> 0;
        SE.IsCloud := (A.FObjFlags[ChildObj] and DB_OBJ_FLAG_CLOUD) <> 0;
        SE.EndOfFile := A.FObjEndOfFile[ChildObj];
        SE.AllocSize := A.FObjAllocSize[ChildObj];
        SE.Attrs := A.FObjAttrs[ChildObj];
        SE.LastWriteUtc := A.FObjLastWriteUtc[ChildObj];
        // Collect external hardlink parents (if any) outside query scope.
        ExtArr.Clear;
        ExtEdgeArr.Clear;
        OE := A.FObjFirstEdge[ChildObj];
        while OE <> DB_INVALID_IDX do
        begin
          if ((A.FEdgeState[OE] and DB_EDGE_DELETED) = 0) and
             (OE <> E) and (not A.IsAncestorLocked(LRootObj, A.FEdgeParentObj[OE])) then
          begin
            ExtArr.Add(A.FEdgeParentObj[OE]);
            ExtEdgeArr.Add(OE);
          end;
          OE := A.FEdgeNextObjEdge[OE];
        end;
        SE.ExternalParents := ExtArr.ToArray;
        SE.ExternalEdgeIds := ExtEdgeArr.ToArray;
        LEdges.Add(SE);
      end;
    finally
      A.UnlockShared;
    end;

    AllExtKnown := True;
    for I := 0 to LEdges.Count - 1 do
    begin
      SE := LEdges[I];
      A.LockShared;
      try
        A.BuildChainFromObjLocked(SE.ParentObj, LIds, LNames, LPath);
        LPath := EngineJoinWinPath(LPath, A.GetNameLocked(SE.NameId));
      finally
        A.UnlockShared;
      end;
      LVis := A.CheckDirVisWithRetry(Checker, Caller, LIds, LNames, True, LRetryEx);
      if LRetryEx then
        Include(Result.CompletenessReasons, crAuthRetryExhausted);
      if LVis <> vrAllowed then
      begin
        if SE.IsDir then
          Inc(Result.DeniedDirCount);
        Continue;
      end;
      if SE.IsDir then
      begin
        Inc(Result.DirCount);
        Continue;
      end;
      Inc(Result.FileCount);
      Inc(Result.PathLogicalBytes, SE.EndOfFile);
      if SE.IsCloud then
        Inc(Result.CloudPlaceholderBytes, SE.EndOfFile);
      if not SeenObjs.ContainsKey(SE.ObjIdx) then
      begin
        SeenObjs.Add(SE.ObjIdx, 1);
        Inc(Result.UniqueAllocatedBytes, SE.AllocSize);
      end;
      // Caller-visible external hardlinks only (dedup by external edge ID).
      for J := 0 to High(SE.ExternalParents) do
      begin
        if SeenExtEdges.ContainsKey(SE.ExternalEdgeIds[J]) then
          Continue;
        A.LockShared;
        try
          A.BuildChainFromObjLocked(SE.ExternalParents[J], LIds, LNames, LPath);
        finally
          A.UnlockShared;
        end;
        LVis := A.CheckDirVisWithRetry(Checker, Caller, LIds, LNames, True, LRetryEx);
        if LVis = vrAllowed then
        begin
          SeenExtEdges.Add(SE.ExternalEdgeIds[J], 1);
          Inc(Result.VisibleExternalHardlinkCount);
          if not SeenExtObjs.ContainsKey(SE.ObjIdx) then
          begin
            SeenExtObjs.Add(SE.ObjIdx, 1);
            Inc(Result.VisibleExternalHardlinkBytes, SE.AllocSize);
          end;
        end
        else if LVis = vrError then
          AllExtKnown := False;
      end;

      if Req.Kind = skTopFiles then
      begin
        LItem := System.Default(TDbFsTreeItem);
        EncodePathLossless(LPath, Req.SupportsUtf16B64, LText, LB64, LEnc,
          Result.CompletenessReasons);
        if LEnc = neUtf16LeB64 then
          LItem.PathUtf16B64 := LB64
        else
          LItem.RelativePath := LText;
        LItem.NameEncoding := LEnc;
        LItem.EndOfFile := SE.EndOfFile;
        LItem.AllocationSize := SE.AllocSize;
        LItem.LastWriteTimeUtc := SE.LastWriteUtc;
        LItem.MetaAvailable := True;
        LTop.Add(LItem);
      end
      else if (Req.Kind = skSizeGroups) and (SE.EndOfFile >= Req.MinSizeBytes) then
      begin
        if not SizeMap.TryGetValue(SE.EndOfFile, LGroup) then
        begin
          LGroup := System.Default(TDbFsSizeGroup);
          LGroup.SizeBytes := SE.EndOfFile;
        end;
        Inc(LGroup.FileCount);
        if Length(LGroup.SamplePaths) < 5 then
          AddUniqueStr(LGroup.SamplePaths, LPath);
        SizeMap.AddOrSetValue(SE.EndOfFile, LGroup);
      end;
    end;

    Result.VisibleExternalHardlinkKnown := AllExtKnown;
    if Req.Kind = skTopFiles then
    begin
      LTop.Sort(TComparer<TDbFsTreeItem>.Construct(
        function(const L, R: TDbFsTreeItem): Integer
        begin
          if L.EndOfFile > R.EndOfFile then Result := -1
          else if L.EndOfFile < R.EndOfFile then Result := 1
          else Result := 0;
        end));
      if (Req.TopLimit > 0) and (LTop.Count > Req.TopLimit) then
        LTop.Count := Req.TopLimit;
      Result.TopFiles := LTop.ToArray;
    end
    else if Req.Kind = skSizeGroups then
    begin
      for Pair in SizeMap do
        if Pair.Value.FileCount >= 2 then
          LGroups.Add(Pair.Value);
      Result.SizeGroups := LGroups.ToArray;
    end;
    Result.SafeForReconcile := ComputeSafeForReconcile(True, True, True,
      Result.CompletenessReasons);
    Result.Ok := True;
  finally
    ExtEdgeArr.Free;
    ExtArr.Free;
    LGroups.Free;
    LTop.Free;
    SizeMap.Free;
    SeenExtEdges.Free;
    SeenExtObjs.Free;
    SeenObjs.Free;
    LEdges.Free;
  end;
end;

end.

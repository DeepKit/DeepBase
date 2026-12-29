unit Test.DeepBase.FS.IndexEngine;

{ ============================================================================
  Test.DeepBase.FS.IndexEngine - L1-WP8E Engine & Snapshot Unit Tests
  ============================================================================ }

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.IOUtils,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.NtfsIndex,
  IndexSvc.Visibility,
  IndexSvc.Engine,
  IndexSvc.Snapshot;

type
  [TestFixture]
  TTestDeepBaseFsIndexEngine = class
  public
    [Test] procedure Test_SkeletonPreview_SearchOnlyAndNoScanOrStats;
    [Test] procedure Test_Search_LazyTopKStopsAtLimitPlusOneAndPinyinWorks;
    [Test] procedure Test_Hardlinks_StatsUniqueAllocAndVisibleExternalNoLeak;
    [Test] procedure Test_Changes_HalfOpenCursorScopesHiddenDeleteAndRootChange;
    [Test] procedure Test_Snapshot_CrcAtomicRestartEpochAndBitFlipReject;
    [Test] procedure Test_LoneSurrogate_ZeroCollisionAndUtf16B64;
    [Test] procedure Test_ScanTree_ConcurrentRenameNeverDropsSiblings;
    [Test] procedure Test_Changes_OutsideSubtreeNoiseZeroAclAndNoResync;
    [Test] procedure Test_Changes_InsideDeletedSubdirFallsBackToNearestLiveParent;
    [Test] procedure Test_Changes_CrossBoundaryMoveEmitsInsideSideOnly;
    [Test] procedure Test_Changes_AncestorRenameTriggersRootIdentityAndRetryExhaustedResyncs;
    [Test] procedure Test_Changes_MixedLiveTombstoneChainsAndDeletedOutsideSubtree;
    [Test] procedure Test_Changes_EdgeCases_VolRootAmbiguousOrphanMetaChangeAndSingleAcl;
    [Test] procedure Test_Snapshot_DirectSaveStreamLoadConsumeAndPinyinTrim;
  end;

implementation

type
  TTestEngineFriend = class(TDbVolumeIndexEngine);

  TTestBypassVisibilityChecker = class(TInterfacedObject, IDbVisibilityChecker)
  public
    function CheckPathChain(const Caller: TDbCallerVisContext;
      const VolumeRoot: string; VolumeSerial: UInt64;
      const ChainFileIds: TArray<TDbFileId128>;
      const ChainNames: TArray<string>;
      RequireListOnLast: Boolean): TDbVisibilityCheckResult;
  end;

  TControlledVisChecker = class(TInterfacedObject, IDbVisibilityChecker)
  public
    DeniedSubstrings: TList<string>;
    CallCount: Integer;
    ReturnRetry: Boolean;
    constructor Create;
    destructor Destroy; override;
    function CheckPathChain(const Caller: TDbCallerVisContext;
      const VolumeRoot: string; VolumeSerial: UInt64;
      const ChainFileIds: TArray<TDbFileId128>;
      const ChainNames: TArray<string>;
      RequireListOnLast: Boolean): TDbVisibilityCheckResult;
  end;

function TTestBypassVisibilityChecker.CheckPathChain(
  const Caller: TDbCallerVisContext; const VolumeRoot: string;
  VolumeSerial: UInt64; const ChainFileIds: TArray<TDbFileId128>;
  const ChainNames: TArray<string>; RequireListOnLast: Boolean): TDbVisibilityCheckResult;
begin
  Result := vrAllowed;
end;

constructor TControlledVisChecker.Create;
begin
  inherited Create;
  DeniedSubstrings := TList<string>.Create;
end;

destructor TControlledVisChecker.Destroy;
begin
  DeniedSubstrings.Free;
  inherited Destroy;
end;

function TControlledVisChecker.CheckPathChain(const Caller: TDbCallerVisContext;
  const VolumeRoot: string; VolumeSerial: UInt64;
  const ChainFileIds: TArray<TDbFileId128>; const ChainNames: TArray<string>;
  RequireListOnLast: Boolean): TDbVisibilityCheckResult;
var
  Joined, Den: string;
begin
  Inc(CallCount);
  if ReturnRetry then
    Result := vrRetryNeeded
  else
  begin
    Joined := LowerCase(string.Join('\', ChainNames));
    Result := vrAllowed;
    for Den in DeniedSubstrings do
      if Pos(LowerCase(Den), Joined) > 0 then
        Result := vrDenied;
  end;
end;

function MakeCaller(const CtxId: string = 'ctx-u1'; const Pol: string = ''): TDbCallerVisContext;
begin
  Result := System.Default(TDbCallerVisContext);
  Result.ContextId := CtxId;
  Result.PolicyDigest := Pol;
end;

function SetupBasicEngine(out RootId, DirA, DirB: TDbFileId128): TDbVolumeIndexEngine;
begin
  Result := TDbVolumeIndexEngine.Create('\\?\Volume{test-vol-1}\', 'Z:\', 12345, 32);
  RootId := TDbFileId128.Create(5, 0);
  DirA := TDbFileId128.Create(10, 0);
  DirB := TDbFileId128.Create(20, 0);
  Result.SetRootFileId(RootId);
  Result.UpsertObject(DirA, RootId, 'DirA', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 100,
    msHydrated, esAuthoritative);
  Result.UpsertObject(DirB, RootId, 'DirB', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 100,
    msHydrated, esAuthoritative);
  Result.SetVolumeState(vsReady);
end;

procedure TTestDeepBaseFsIndexEngine.Test_SkeletonPreview_SearchOnlyAndNoScanOrStats;
var
  Eng: TDbVolumeIndexEngine;
  RootId, FileId: TDbFileId128;
  Vis: IDbVisibilityChecker;
  SReq: TDbFsSearchRequest;
  SRes: TDbFsSearchResult;
  TRes: TDbFsScanTreeResult;
  StRes: TDbFsStatsResult;
begin
  Eng := TDbVolumeIndexEngine.Create('\\?\Volume{skel}\', 'Z:\', 1);
  Vis := TControlledVisChecker.Create;
  try
    RootId := TDbFileId128.Create(5);
    FileId := TDbFileId128.Create(101);
    Eng.SetRootFileId(RootId);
    Eng.SetVolumeState(vsBuildingSkeleton);
    Eng.UpsertObject(FileId, RootId, 'skel_item.txt', FILE_ATTRIBUTE_ARCHIVE,
      999, 4096, 555, msProvisional, esProvisional);

    SReq := TDbFsSearchRequest.Default('skel');
    SReq.AllowSkeletonPreview := True;
    SRes := Eng.Search(SReq, MakeCaller, Vis);
    Assert.IsTrue(SRes.Ok);
    Assert.AreEqual(1, Integer(Length(SRes.Items)));
    Assert.IsFalse(SRes.Items[0].Authoritative);
    Assert.IsFalse(SRes.Items[0].MetaAvailable);
    Assert.AreEqual(UInt64(0), SRes.Items[0].EndOfFile);
    Assert.IsTrue(crSkeletonOnly in SRes.CompletenessReasons);

    SReq.AllowSkeletonPreview := False;
    SRes := Eng.Search(SReq, MakeCaller, Vis);
    Assert.IsFalse(SRes.Ok);

    TRes := Eng.ScanTree(TDbFsScanTreeRequest.Default('Z:\'), MakeCaller, Vis, nil);
    Assert.IsFalse(TRes.Ok);
    Assert.IsTrue(crSkeletonOnly in TRes.CompletenessReasons);

    StRes := Eng.Stats(TDbFsStatsRequest.Default('Z:\'), MakeCaller, Vis);
    Assert.IsFalse(StRes.Ok);
    Assert.IsTrue(crSkeletonOnly in StRes.CompletenessReasons);

    var ProdVis: IDbVisibilityChecker := TWin32ReparseSafeVisibilityChecker.Create;
    Assert.AreEqual(Ord(vrDenied),
      Ord(ProdVis.CheckPathChain(MakeCaller, 'Z:\', 1, [RootId], [''], False)),
      'production visibility checker must fail closed with zero bypass field');
    var BypassVis: IDbVisibilityChecker := TTestBypassVisibilityChecker.Create;
    Assert.AreEqual(Ord(vrAllowed),
      Ord(BypassVis.CheckPathChain(MakeCaller, 'Z:\', 1, [RootId], [''], False)),
      'test-only IDbVisibilityChecker implementation provides bypass');
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Search_LazyTopKStopsAtLimitPlusOneAndPinyinWorks;
var
  Eng: TDbVolumeIndexEngine;
  RootId, DirA, DirB: TDbFileId128;
  Checker: TControlledVisChecker;
  Vis: IDbVisibilityChecker;
  SReq: TDbFsSearchRequest;
  SRes: TDbFsSearchResult;
  I: Integer;
begin
  Eng := SetupBasicEngine(RootId, DirA, DirB);
  Checker := TControlledVisChecker.Create;
  Vis := Checker;
  try
    for I := 1 to 10 do
      Eng.UpsertObject(TDbFileId128.Create(UInt64(100 + I)), DirA,
        Format('report_%0.2d.txt', [I]), FILE_ATTRIBUTE_ARCHIVE,
        UInt64(I * 100), 4096, UInt64(I), msHydrated, esAuthoritative);
    // U+6D4B U+8BD5 = ceshi
    Eng.UpsertObject(TDbFileId128.Create(200), DirA,
      Char($6D4B) + Char($8BD5) + '_note.md', FILE_ATTRIBUTE_ARCHIVE,
      50, 4096, 99, msHydrated, esAuthoritative);

    Checker.CallCount := 0;
    SReq := TDbFsSearchRequest.Default('report_');
    SReq.Limit := 2;
    SReq.Sort := ssNameAsc;
    SRes := Eng.Search(SReq, MakeCaller, Vis);
    Assert.IsTrue(SRes.Ok);
    Assert.AreEqual(2, Integer(Length(SRes.Items)));
    Assert.IsTrue(SRes.HasMore);
    Assert.AreEqual(3, Checker.CallCount, 'Lazy Top-K ACL check must stop at Limit + 1');

    // Pinyin recall inside engine
    SReq := TDbFsSearchRequest.Default('ceshi');
    SReq.UsePinyin := True;
    SRes := Eng.Search(SReq, MakeCaller, Vis);
    Assert.IsTrue(SRes.Ok);
    Assert.AreEqual(1, Integer(Length(SRes.Items)));
    Assert.IsTrue(SRes.Items[0].MatchKind > 0);
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Hardlinks_StatsUniqueAllocAndVisibleExternalNoLeak;
var
  Eng: TDbVolumeIndexEngine;
  RootId, DirA, DirB, SharedId: TDbFileId128;
  Checker: TControlledVisChecker;
  Vis: IDbVisibilityChecker;
  StRes: TDbFsStatsResult;
begin
  Eng := SetupBasicEngine(RootId, DirA, DirB);
  Checker := TControlledVisChecker.Create;
  Vis := Checker;
  try
    // 3 hardlinks to same object: 2 in DirA, 1 external in DirB.
    SharedId := TDbFileId128.Create(777, $1234);
    Eng.UpsertObject(SharedId, DirA, 'link1.bin', FILE_ATTRIBUTE_ARCHIVE, 1000, 4096, 10,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SharedId, DirA, 'link2.bin', FILE_ATTRIBUTE_ARCHIVE, 1000, 4096, 10,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SharedId, DirB, 'ext_link3.bin', FILE_ATTRIBUTE_ARCHIVE, 1000, 4096, 10,
      msHydrated, esAuthoritative);

    StRes := Eng.Stats(TDbFsStatsRequest.Default('Z:\DirA', skTree), MakeCaller, Vis);
    Assert.IsTrue(StRes.Ok);
    Assert.AreEqual(UInt64(2), StRes.FileCount);
    Assert.AreEqual(UInt64(2000), StRes.PathLogicalBytes);
    Assert.AreEqual(UInt64(4096), StRes.UniqueAllocatedBytes);
    Assert.IsTrue(StRes.VisibleExternalHardlinkKnown);
    Assert.AreEqual(UInt64(1), StRes.VisibleExternalHardlinkCount);
    Assert.AreEqual(UInt64(4096), StRes.VisibleExternalHardlinkBytes);

    // Deny DirB -> external hardlink count MUST drop to 0 (no cross-user leak!).
    Checker.DeniedSubstrings.Add('dirb');
    StRes := Eng.Stats(TDbFsStatsRequest.Default('Z:\DirA', skTree), MakeCaller, Vis);
    Assert.IsTrue(StRes.Ok);
    Assert.AreEqual(UInt64(0), StRes.VisibleExternalHardlinkCount);
    Assert.AreEqual(UInt64(0), StRes.VisibleExternalHardlinkBytes);
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Changes_HalfOpenCursorScopesHiddenDeleteAndRootChange;
var
  Eng: TDbVolumeIndexEngine;
  RootId, DirA, DirB, F1, SecretDir, SecretFile: TDbFileId128;
  Checker: TControlledVisChecker;
  Vis: IDbVisibilityChecker;
  ScanRes: TDbFsScanTreeResult;
  ChReq: TDbFsChangesRequest;
  ChRes: TDbFsChangesResult;
  Caller: TDbCallerVisContext;
begin
  Eng := SetupBasicEngine(RootId, DirA, DirB);
  Checker := TControlledVisChecker.Create;
  Vis := Checker;
  Caller := MakeCaller('u1', 'pol1');
  try
    SecretDir := TDbFileId128.Create(30, 0);
    SecretFile := TDbFileId128.Create(31, 0);
    F1 := TDbFileId128.Create(101, 0);
    Eng.UpsertObject(SecretDir, RootId, 'Secret', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SecretFile, SecretDir, 'private.doc', FILE_ATTRIBUTE_ARCHIVE, 50, 4096, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(F1, DirA, 'move_me.txt', FILE_ATTRIBUTE_ARCHIVE, 50, 4096, 1,
      msHydrated, esAuthoritative);
    Checker.DeniedSubstrings.Add('secret');

    var TReq := TDbFsScanTreeRequest.Default('Z:\');
    TReq.PolicyDigest := 'pol1';
    ScanRes := Eng.ScanTree(TReq, Caller, Vis, nil);
    Assert.IsTrue(ScanRes.Ok);
    Assert.IsTrue(ScanRes.SafeForReconcile);

    // 1. Move F1 from DirA -> DirB: reconcile_scopes must contain both parents.
    Eng.RenameOrMove(F1, DirA, DirB, 'move_me.txt', 'moved.txt', 200);
    // 2. Delete hidden SecretFile: must NOT leak OldPath!
    Eng.RemoveEdge(SecretFile, SecretDir, 'private.doc', 201);

    ChReq := TDbFsChangesRequest.Default('Z:\', ScanRes.Cursor);
    ChRes := Eng.Changes(ChReq, Caller, Vis);
    Assert.IsTrue(ChRes.Ok);
    Assert.IsFalse(ChRes.ResyncRequired);
    Assert.AreEqual(1, Integer(Length(ChRes.Events)));
    Assert.AreEqual(ckRenameMove, ChRes.Events[0].Kind);
    Assert.IsTrue(Integer(Length(ChRes.ReconcileScopes)) >= 2);
    Assert.IsTrue(ChRes.Cursor.Seq > ScanRes.Cursor.Seq);

    // 3. No new changes -> half-open returns 0 events cleanly without resync.
    ChReq.Cursor := ChRes.Cursor;
    ChRes := Eng.Changes(ChReq, Caller, Vis);
    Assert.IsTrue(ChRes.Ok);
    Assert.AreEqual(0, Integer(Length(ChRes.Events)));
    Assert.AreEqual(ChReq.Cursor.Seq, ChRes.Cursor.Seq);

    // 4. Ring overflow triggers resync_required.
    Eng.RecordSyntheticOverflow;
    ChRes := Eng.Changes(ChReq, Caller, Vis);
    Assert.IsTrue(ChRes.ResyncRequired);
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Snapshot_CrcAtomicRestartEpochAndBitFlipReject;
var
  Eng1, Eng2: TDbVolumeIndexEngine;
  RootId, DirA, DirB, V3Id: TDbFileId128;
  SnapPath, Err: string;
  Raw: TDbSnapshotRawData;
  Vis: IDbVisibilityChecker;
  ScanRes: TDbFsScanTreeResult;
  ChRes: TDbFsChangesResult;
  Bytes: TBytes;
begin
  Eng1 := SetupBasicEngine(RootId, DirA, DirB);
  Eng2 := nil;
  Vis := TControlledVisChecker.Create;
  SnapPath := TPath.Combine(TPath.GetTempPath,
    'wp8e_snap_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '') + '.dbidx');
  try
    V3Id := TDbFileId128.Create($DEADBEEF, $CAFEBABE11223344);
    Eng1.UpsertObject(V3Id, DirA, 'v3_file.dat', FILE_ATTRIBUTE_ARCHIVE, 4096, 4096, 999,
      msHydrated, esAuthoritative);
    Eng1.PublishAppliedWatermark(55, 123456);
    ScanRes := Eng1.ScanTree(TDbFsScanTreeRequest.Default('Z:\'), MakeCaller, Vis, nil);
    Assert.IsTrue(ScanRes.Ok);

    Assert.IsTrue(SaveEngineSnapshotAtomic(SnapPath, Eng1.ExportSnapshot, Err), Err);
    Assert.IsTrue(LoadEngineSnapshot(SnapPath, Raw, Err), Err);
    Assert.AreEqual(Int64(123456), Raw.AppliedUsn);
    Assert.AreEqual(UInt64(55), Raw.AppliedJournalId);

    Eng2 := TDbVolumeIndexEngine.Create('\\?\Volume{tmp}\', 'Z:\', 1);
    Eng2.ImportSnapshot(Raw);
    Eng2.SetVolumeState(vsReady);
    Assert.AreNotEqual(Eng1.EpochGuid, Eng2.EpochGuid,
      'Restart must generate fresh ChangeLogEpochGuid');

    // Old cursor from Eng1 MUST return resync_required on Eng2!
    ChRes := Eng2.Changes(TDbFsChangesRequest.Default('Z:\', ScanRes.Cursor), MakeCaller, Vis);
    Assert.IsTrue(ChRes.ResyncRequired);

    // Flip 1 byte in snapshot -> CRC32C MUST reject!
    Bytes := TFile.ReadAllBytes(SnapPath);
    Bytes[10] := Bytes[10] xor $FF;
    TFile.WriteAllBytes(SnapPath, Bytes);
    Assert.IsFalse(LoadEngineSnapshot(SnapPath, Raw, Err));
  finally
    Eng2.Free;
    Eng1.Free;
    if TFile.Exists(SnapPath) then
      TFile.Delete(SnapPath);
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_LoneSurrogate_ZeroCollisionAndUtf16B64;
var
  Eng: TDbVolumeIndexEngine;
  RootId, DirA, DirB: TDbFileId128;
  Vis: IDbVisibilityChecker;
  SReq: TDbFsSearchRequest;
  SRes: TDbFsSearchResult;
begin
  Eng := SetupBasicEngine(RootId, DirA, DirB);
  Vis := TControlledVisChecker.Create;
  try
    Eng.UpsertObject(TDbFileId128.Create(501), DirA, 'bad_' + Char($D800),
      FILE_ATTRIBUTE_ARCHIVE, 1, 4096, 1, msHydrated, esAuthoritative);
    Eng.UpsertObject(TDbFileId128.Create(502), DirA, 'bad_' + Char($D801),
      FILE_ATTRIBUTE_ARCHIVE, 2, 4096, 1, msHydrated, esAuthoritative);
    Assert.AreEqual(UInt32(2), Eng.NameCount - 2); // DirA, DirB + 2 distinct lone surrogate names

    SReq := TDbFsSearchRequest.Default('');
    SReq.RootPath := 'Z:\DirA';
    SReq.SupportsUtf16B64 := True;
    SRes := Eng.Search(SReq, MakeCaller, Vis);
    Assert.AreEqual(2, Integer(Length(SRes.Items)));
    Assert.AreEqual(neUtf16LeB64, SRes.Items[0].NameEncoding);
    Assert.AreEqual(neUtf16LeB64, SRes.Items[1].NameEncoding);
    Assert.AreNotEqual(SRes.Items[0].PathUtf16B64, SRes.Items[1].PathUtf16B64);
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_ScanTree_ConcurrentRenameNeverDropsSiblings;
var
  Eng: TDbVolumeIndexEngine;
  RootId, DirA, DirB, FA, FB, FC: TDbFileId128;
  Vis: IDbVisibilityChecker;
  Seen: TList<string>;
  Mutated: Boolean;
  ScanRes: TDbFsScanTreeResult;
begin
  Eng := SetupBasicEngine(RootId, DirA, DirB);
  Vis := TControlledVisChecker.Create;
  Seen := TList<string>.Create;
  try
    FA := TDbFileId128.Create(101);
    FB := TDbFileId128.Create(102);
    FC := TDbFileId128.Create(103);
    Eng.UpsertObject(FA, DirA, 'A.txt', FILE_ATTRIBUTE_ARCHIVE, 1, 4096, 1, msHydrated, esAuthoritative);
    Eng.UpsertObject(FB, DirA, 'B.txt', FILE_ATTRIBUTE_ARCHIVE, 2, 4096, 1, msHydrated, esAuthoritative);
    Eng.UpsertObject(FC, DirA, 'C.txt', FILE_ATTRIBUTE_ARCHIVE, 3, 4096, 1, msHydrated, esAuthoritative);

    Mutated := False;
    var TReq := TDbFsScanTreeRequest.Default('Z:\DirA');
    TReq.IncludeDirs := False;
    ScanRes := Eng.ScanTree(TReq, MakeCaller, Vis,
      function(const Batch: TArray<TDbFsTreeItem>): Boolean
      var
        Item: TDbFsTreeItem;
      begin
        for Item in Batch do
        begin
          Seen.Add(Item.Name);
          if not Mutated then
          begin
            Mutated := True;
            // Remove A mid-stream (must not disturb B or C!).
            Eng.RenameOrMove(FA, DirA, DirB, 'A.txt', 'A_moved.txt', 100);
          end;
        end;
        Result := True;
      end);
    Assert.IsTrue(ScanRes.Ok);
    Assert.IsTrue(Seen.Contains('B.txt'));
    Assert.IsTrue(Seen.Contains('C.txt'));
  finally
    Seen.Free;
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Changes_OutsideSubtreeNoiseZeroAclAndNoResync;
var
  Eng: TDbVolumeIndexEngine;
  RootId, TargetDir, OutsideDir, OutsideSub, NoiseFile: TDbFileId128;
  Checker: TControlledVisChecker;
  Vis: IDbVisibilityChecker;
  ScanRes: TDbFsScanTreeResult;
  ChRes: TDbFsChangesResult;
  Scopes: TArray<string>;
  NeedsResync: Boolean;
begin
  Eng := TDbVolumeIndexEngine.Create('\\?\Volume{sub-noise}\', 'Z:\', 12345, 64);
  Checker := TControlledVisChecker.Create;
  Vis := Checker;
  try
    RootId := TDbFileId128.Create(5);
    TargetDir := TDbFileId128.Create(10);
    OutsideDir := TDbFileId128.Create(20);
    OutsideSub := TDbFileId128.Create(21);
    NoiseFile := TDbFileId128.Create(22);
    Eng.SetRootFileId(RootId);
    Eng.UpsertObject(TargetDir, RootId, 'Target', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(OutsideDir, RootId, 'Outside', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(OutsideSub, OutsideDir, 'Sub', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.SetVolumeState(vsReady);

    ScanRes := Eng.ScanTree(TDbFsScanTreeRequest.Default('Z:\Target'), MakeCaller, Vis, nil);
    Assert.IsTrue(ScanRes.Ok);
    Checker.CallCount := 0;

    Eng.UpsertObject(NoiseFile, OutsideSub, 'noise.log', FILE_ATTRIBUTE_ARCHIVE, 128, 4096, 2,
      msHydrated, esAuthoritative, True, 200);
    Eng.RenameOrMove(NoiseFile, OutsideSub, OutsideDir, 'noise.log', 'noise2.log', 201);
    Eng.RemoveEdge(OutsideSub, OutsideDir, 'Sub', 202);

    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Target', ScanRes.Cursor), MakeCaller, Vis);
    Assert.IsTrue(ChRes.Ok);
    Assert.IsFalse(ChRes.ResyncRequired);
    Assert.IsTrue(ChRes.SafeForReconcile);
    Assert.AreEqual(0, Integer(Length(ChRes.Events)));
    Assert.AreEqual(0, Integer(Length(ChRes.ReconcileScopes)));
    Assert.AreEqual(0, Checker.CallCount, 'outside noise must trigger zero ACL syscalls');
    Assert.IsTrue(ChRes.Cursor.Seq > ScanRes.Cursor.Seq, 'cursor must advance past outside noise');

    Scopes := Eng.ComputeReconcileScope(TargetDir, OutsideDir, OutsideSub, NeedsResync);
    Assert.IsFalse(NeedsResync);
    Assert.AreEqual(0, Integer(Length(Scopes)));
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Changes_InsideDeletedSubdirFallsBackToNearestLiveParent;
var
  Eng: TDbVolumeIndexEngine;
  RootId, TargetDir, SubA, SubB, FileF: TDbFileId128;
  Checker: TControlledVisChecker;
  Vis: IDbVisibilityChecker;
  ScanRes: TDbFsScanTreeResult;
  ChRes: TDbFsChangesResult;
  Scopes: TArray<string>;
  NeedsResync: Boolean;
  FoundSubA: Boolean;
  S: string;
begin
  Eng := TDbVolumeIndexEngine.Create('\\?\Volume{sub-del}\', 'Z:\', 12345, 64);
  Checker := TControlledVisChecker.Create;
  Vis := Checker;
  try
    RootId := TDbFileId128.Create(5);
    TargetDir := TDbFileId128.Create(10);
    SubA := TDbFileId128.Create(11);
    SubB := TDbFileId128.Create(12);
    FileF := TDbFileId128.Create(13);
    Eng.SetRootFileId(RootId);
    Eng.UpsertObject(TargetDir, RootId, 'Target', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SubA, TargetDir, 'SubA', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SubB, SubA, 'SubB', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(FileF, SubB, 'f.txt', FILE_ATTRIBUTE_ARCHIVE, 10, 4096, 1,
      msHydrated, esAuthoritative);
    Eng.SetVolumeState(vsReady);

    ScanRes := Eng.ScanTree(TDbFsScanTreeRequest.Default('Z:\Target'), MakeCaller, Vis, nil);
    Assert.IsTrue(ScanRes.Ok);

    Eng.RemoveEdge(FileF, SubB, 'f.txt', 300);
    Eng.RemoveEdge(SubB, SubA, 'SubB', 301);

    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Target', ScanRes.Cursor), MakeCaller, Vis);
    Assert.IsTrue(ChRes.Ok);
    Assert.IsFalse(ChRes.ResyncRequired);
    FoundSubA := False;
    for S in ChRes.ReconcileScopes do
      if SameText(S, 'Z:\Target\SubA') then
        FoundSubA := True;
    Assert.IsTrue(FoundSubA, 'ReconcileScopes must fall back to nearest live parent Z:\Target\SubA');
    Assert.AreEqual(1, Integer(Length(ChRes.Events)), 'only SubB delete under live SubA is visible');
    Assert.IsTrue(ChRes.Events[0].FileId.Equals(SubB));

    Scopes := Eng.ComputeReconcileScope(TargetDir, SubB, TDbFileId128.Zero, NeedsResync);
    Assert.IsFalse(NeedsResync);
    Assert.AreEqual(1, Integer(Length(Scopes)));
    Assert.IsTrue(SameText(Scopes[0], 'Z:\Target\SubA'));
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Changes_CrossBoundaryMoveEmitsInsideSideOnly;
var
  Eng: TDbVolumeIndexEngine;
  RootId, TargetDir, OutsideDir, ExtFile, OutFile: TDbFileId128;
  Checker: TControlledVisChecker;
  Vis: IDbVisibilityChecker;
  ScanRes: TDbFsScanTreeResult;
  ChRes: TDbFsChangesResult;
begin
  Eng := TDbVolumeIndexEngine.Create('\\?\Volume{sub-xb}\', 'Z:\', 12345, 64);
  Checker := TControlledVisChecker.Create;
  Vis := Checker;
  try
    RootId := TDbFileId128.Create(5);
    TargetDir := TDbFileId128.Create(10);
    OutsideDir := TDbFileId128.Create(20);
    ExtFile := TDbFileId128.Create(30);
    OutFile := TDbFileId128.Create(31);
    Eng.SetRootFileId(RootId);
    Eng.UpsertObject(TargetDir, RootId, 'Target', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(OutsideDir, RootId, 'Outside', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(ExtFile, OutsideDir, 'ext.txt', FILE_ATTRIBUTE_ARCHIVE, 10, 4096, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(OutFile, TargetDir, 'out.txt', FILE_ATTRIBUTE_ARCHIVE, 10, 4096, 1,
      msHydrated, esAuthoritative);
    Eng.SetVolumeState(vsReady);

    ScanRes := Eng.ScanTree(TDbFsScanTreeRequest.Default('Z:\Target'), MakeCaller, Vis, nil);
    Assert.IsTrue(ScanRes.Ok);

    Eng.RenameOrMove(ExtFile, OutsideDir, TargetDir, 'ext.txt', 'in.txt', 400);
    Eng.RenameOrMove(OutFile, TargetDir, OutsideDir, 'out.txt', 'out_moved.txt', 401);

    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Target', ScanRes.Cursor), MakeCaller, Vis);
    Assert.IsTrue(ChRes.Ok);
    Assert.IsFalse(ChRes.ResyncRequired);
    Assert.AreEqual(2, Integer(Length(ChRes.Events)));

    Assert.IsFalse(ChRes.Events[0].VisibleOld);
    Assert.AreEqual('', ChRes.Events[0].OldPath);
    Assert.IsTrue(ChRes.Events[0].VisibleNew);
    Assert.IsTrue(SameText(ChRes.Events[0].NewPath, 'Z:\Target\in.txt'));

    Assert.IsTrue(ChRes.Events[1].VisibleOld);
    Assert.IsTrue(SameText(ChRes.Events[1].OldPath, 'Z:\Target\out.txt'));
    Assert.IsFalse(ChRes.Events[1].VisibleNew);
    Assert.AreEqual('', ChRes.Events[1].NewPath);

    Assert.AreEqual(1, Integer(Length(ChRes.ReconcileScopes)));
    Assert.IsTrue(SameText(ChRes.ReconcileScopes[0], 'Z:\Target'));
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Changes_AncestorRenameTriggersRootIdentityAndRetryExhaustedResyncs;
var
  Eng: TDbVolumeIndexEngine;
  RootId, ParentDir, ChildDir, FileA: TDbFileId128;
  Checker: TControlledVisChecker;
  Vis: IDbVisibilityChecker;
  ScanRes: TDbFsScanTreeResult;
  ChRes: TDbFsChangesResult;
begin
  Eng := TDbVolumeIndexEngine.Create('\\?\Volume{sub-anc}\', 'Z:\', 12345, 64);
  Checker := TControlledVisChecker.Create;
  Vis := Checker;
  try
    RootId := TDbFileId128.Create(5);
    ParentDir := TDbFileId128.Create(10);
    ChildDir := TDbFileId128.Create(11);
    FileA := TDbFileId128.Create(12);
    Eng.SetRootFileId(RootId);
    Eng.UpsertObject(ParentDir, RootId, 'Parent', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(ChildDir, ParentDir, 'Child', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.SetVolumeState(vsReady);

    ScanRes := Eng.ScanTree(TDbFsScanTreeRequest.Default('Z:\Parent\Child'), MakeCaller, Vis, nil);
    Assert.IsTrue(ScanRes.Ok);

    Eng.UpsertObject(FileA, ChildDir, 'a.txt', FILE_ATTRIBUTE_ARCHIVE, 10, 4096, 2,
      msHydrated, esAuthoritative, True, 500);
    Checker.ReturnRetry := True;
    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Parent\Child', ScanRes.Cursor), MakeCaller, Vis);
    Assert.IsTrue(ChRes.ResyncRequired);
    Assert.IsTrue(crAuthRetryExhausted in ChRes.CompletenessReasons);
    Checker.ReturnRetry := False;

    Eng.RenameOrMove(ParentDir, RootId, RootId, 'Parent', 'ParentRenamed', 501);
    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\ParentRenamed\Child', ScanRes.Cursor), MakeCaller, Vis);
    Assert.IsTrue(ChRes.RootIdentityChanged);
    Assert.IsTrue(ChRes.ResyncRequired);
    Assert.IsTrue(crRootIdentityChanged in ChRes.CompletenessReasons);
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Changes_MixedLiveTombstoneChainsAndDeletedOutsideSubtree;
var
  Eng: TDbVolumeIndexEngine;
  RootId, TargetDir, SubA, SubB, SubC, FileF: TDbFileId128;
  OutsideDir, OutSub, OutFile: TDbFileId128;
  Checker: TControlledVisChecker;
  Vis: IDbVisibilityChecker;
  ScanRes: TDbFsScanTreeResult;
  ChRes: TDbFsChangesResult;
  Scopes: TArray<string>;
  NeedsResync, FoundSubA: Boolean;
  S: string;
begin
  // Case 1: Target -> SubA (live) -> SubB (tombstone) -> SubC (live)
  Eng := TDbVolumeIndexEngine.Create('\\?\Volume{mix-1}\', 'Z:\', 12345, 64);
  Checker := TControlledVisChecker.Create;
  Vis := Checker;
  try
    RootId := TDbFileId128.Create(5);
    TargetDir := TDbFileId128.Create(10);
    SubA := TDbFileId128.Create(11);
    SubB := TDbFileId128.Create(12);
    SubC := TDbFileId128.Create(13);
    FileF := TDbFileId128.Create(14);
    OutsideDir := TDbFileId128.Create(20);
    OutSub := TDbFileId128.Create(21);
    OutFile := TDbFileId128.Create(22);
    Eng.SetRootFileId(RootId);
    Eng.UpsertObject(TargetDir, RootId, 'Target', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SubA, TargetDir, 'SubA', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SubB, SubA, 'SubB', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SubC, SubB, 'SubC', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(FileF, SubC, 'f.txt', FILE_ATTRIBUTE_ARCHIVE, 10, 4096, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(OutsideDir, RootId, 'Outside', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(OutSub, OutsideDir, 'OutSub', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(OutFile, OutSub, 'x.txt', FILE_ATTRIBUTE_ARCHIVE, 10, 4096, 1,
      msHydrated, esAuthoritative);
    Eng.SetVolumeState(vsReady);

    ScanRes := Eng.ScanTree(TDbFsScanTreeRequest.Default('Z:\Target'), MakeCaller, Vis, nil);
    Assert.IsTrue(ScanRes.Ok);

    // Delete outside file and outside subdir -> still psProvablyOutside via tombstone edges
    Checker.CallCount := 0;
    Eng.RemoveEdge(OutFile, OutSub, 'x.txt', 600);
    Eng.RemoveEdge(OutSub, OutsideDir, 'OutSub', 601);
    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Target', ScanRes.Cursor), MakeCaller, Vis);
    Assert.IsTrue(ChRes.Ok);
    Assert.IsFalse(ChRes.ResyncRequired);
    Assert.AreEqual(0, Integer(Length(ChRes.Events)));
    Assert.AreEqual(0, Integer(Length(ChRes.ReconcileScopes)));
    Assert.AreEqual(0, Checker.CallCount, 'deleted outside subtree must trigger zero ACL syscalls');
    Assert.IsTrue(ChRes.Cursor.Seq > ScanRes.Cursor.Seq);

    // Delete FileF in SubC, then delete SubB (leaving SubC->SubB live, SubB->SubA tombstone)
    ScanRes.Cursor := ChRes.Cursor;
    Eng.RemoveEdge(FileF, SubC, 'f.txt', 602);
    Eng.RemoveEdge(SubB, SubA, 'SubB', 603);
    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Target', ScanRes.Cursor), MakeCaller, Vis);
    Assert.IsTrue(ChRes.Ok);
    Assert.IsFalse(ChRes.ResyncRequired);
    FoundSubA := False;
    for S in ChRes.ReconcileScopes do
      if SameText(S, 'Z:\Target\SubA') then
        FoundSubA := True;
    Assert.IsTrue(FoundSubA, 'mixed live-then-tombstone chain must fall back to Z:\Target\SubA');
    Assert.AreEqual(1, Integer(Length(ChRes.Events)), 'only SubB delete under live SubA is visible');
    Assert.IsTrue(ChRes.Events[0].FileId.Equals(SubB));

    Scopes := Eng.ComputeReconcileScope(TargetDir, SubC, TDbFileId128.Zero, NeedsResync);
    Assert.IsFalse(NeedsResync);
    Assert.AreEqual(1, Integer(Length(Scopes)));
    Assert.IsTrue(SameText(Scopes[0], 'Z:\Target\SubA'));

    // Case 3: SubC deleted as well (Target -> SubA [live] -> SubB [tombstone] -> SubC [tombstone])
    Eng.RemoveEdge(SubC, SubB, 'SubC', 604);
    Scopes := Eng.ComputeReconcileScope(TargetDir, SubC, TDbFileId128.Zero, NeedsResync);
    Assert.IsFalse(NeedsResync);
    Assert.AreEqual(1, Integer(Length(Scopes)));
    Assert.IsTrue(SameText(Scopes[0], 'Z:\Target\SubA'));

    // Case 2: SubA deleted too (Target -> SubA [tombstone] -> SubB [tombstone] -> SubC [tombstone])
    Eng.RemoveEdge(SubA, TargetDir, 'SubA', 605);
    Scopes := Eng.ComputeReconcileScope(TargetDir, SubC, TDbFileId128.Zero, NeedsResync);
    Assert.IsFalse(NeedsResync);
    Assert.AreEqual(1, Integer(Length(Scopes)));
    Assert.IsTrue(SameText(Scopes[0], 'Z:\Target'));
  finally
    Eng.Free;
  end;

  // Case 2b: Target -> SubA (tombstone) -> SubB (live) -> SubC (tombstone)
  Eng := TDbVolumeIndexEngine.Create('\\?\Volume{mix-2}\', 'Z:\', 12345, 64);
  try
    RootId := TDbFileId128.Create(5);
    TargetDir := TDbFileId128.Create(10);
    SubA := TDbFileId128.Create(11);
    SubB := TDbFileId128.Create(12);
    SubC := TDbFileId128.Create(13);
    Eng.SetRootFileId(RootId);
    Eng.UpsertObject(TargetDir, RootId, 'Target', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SubA, TargetDir, 'SubA', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SubB, SubA, 'SubB', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.UpsertObject(SubC, SubB, 'SubC', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.RemoveEdge(SubC, SubB, 'SubC', 700);
    Eng.RemoveEdge(SubA, TargetDir, 'SubA', 701);
    Scopes := Eng.ComputeReconcileScope(TargetDir, SubC, TDbFileId128.Zero, NeedsResync);
    Assert.IsFalse(NeedsResync);
    Assert.AreEqual(1, Integer(Length(Scopes)));
    Assert.IsTrue(SameText(Scopes[0], 'Z:\Target'));
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Changes_EdgeCases_VolRootAmbiguousOrphanMetaChangeAndSingleAcl;
var
  Eng: TDbVolumeIndexEngine;
  RootId, TargetDir, FileA, OrphanId, FileO: TDbFileId128;
  Checker: TControlledVisChecker;
  Vis: IDbVisibilityChecker;
  ScanVol, ScanSub: TDbFsScanTreeResult;
  ChRes: TDbFsChangesResult;
  Cur: TDbFsCursor;
  Scopes: TArray<string>;
  NeedsResync: Boolean;
begin
  Eng := TDbVolumeIndexEngine.Create('\\?\Volume{edge-all}\', 'Z:\', 12345, 64);
  Checker := TControlledVisChecker.Create;
  Vis := Checker;
  try
    RootId := TDbFileId128.Create(5);
    TargetDir := TDbFileId128.Create(10);
    FileA := TDbFileId128.Create(11);
    OrphanId := TDbFileId128.Create(99);
    FileO := TDbFileId128.Create(100);
    Eng.SetRootFileId(RootId);
    Eng.UpsertObject(TargetDir, RootId, 'Target', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    // Orphan node intentionally inserted with zero parent so it has no parent edge
    Eng.UpsertObject(OrphanId, TDbFileId128.Zero, '', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 1,
      msHydrated, esAuthoritative);
    Eng.SetVolumeState(vsReady);

    // (a) Volume-root query (LRootIdx = LVolRootIdx) + (e) single ACL check on live parent
    ScanVol := Eng.ScanTree(TDbFsScanTreeRequest.Default('Z:\'), MakeCaller, Vis, nil);
    Assert.IsTrue(ScanVol.Ok);
    Checker.CallCount := 0;
    Eng.UpsertObject(FileA, TargetDir, 'a.txt', FILE_ATTRIBUTE_ARCHIVE, 10, 4096, 2,
      msHydrated, esAuthoritative, True, 800);
    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\', ScanVol.Cursor), MakeCaller, Vis);
    Assert.IsTrue(ChRes.Ok);
    Assert.IsFalse(ChRes.ResyncRequired);
    Assert.AreEqual(1, Integer(Length(ChRes.Events)));
    Assert.IsTrue(ChRes.Events[0].VisibleNew);
    Assert.AreEqual(1, Checker.CallCount, 'live parent must reuse ExactVis without duplicate ACL call');

    // (d) ckMetaChange on LRootId itself must NOT trigger RootIdentityChanged
    ScanSub := Eng.ScanTree(TDbFsScanTreeRequest.Default('Z:\Target'), MakeCaller, Vis, nil);
    Assert.IsTrue(ScanSub.Ok);
    Cur := ScanSub.Cursor;
    Checker.CallCount := 0;
    TTestEngineFriend(Eng).LockExclusive;
    try
      TTestEngineFriend(Eng).AppendChangeLocked(ckMetaChange, TargetDir, RootId, RootId,
        'Z:\Target', 'Z:\Target', 801, False);
    finally
      TTestEngineFriend(Eng).UnlockExclusive;
    end;
    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Target', Cur), MakeCaller, Vis);
    Assert.IsTrue(ChRes.Ok);
    Assert.IsFalse(ChRes.RootIdentityChanged);
    Assert.IsFalse(ChRes.ResyncRequired);
    Assert.AreEqual(0, Checker.CallCount);
    Cur := ChRes.Cursor;

    // (b) Entry.Ambiguous = True -> fail-closed ResyncRequired = True
    TTestEngineFriend(Eng).LockExclusive;
    try
      TTestEngineFriend(Eng).AppendChangeLocked(ckCreate, FileA, TDbFileId128.Zero, TargetDir,
        '', 'Z:\Target\a.txt', 802, True);
    finally
      TTestEngineFriend(Eng).UnlockExclusive;
    end;
    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Target', Cur), MakeCaller, Vis);
    Assert.IsTrue(ChRes.ResyncRequired, 'ambiguous event must fail closed');
    Cur.Seq := Eng.HeadSeq;

    // (c) Zero-zero parents -> fail-closed ResyncRequired = True
    TTestEngineFriend(Eng).LockExclusive;
    try
      TTestEngineFriend(Eng).AppendChangeLocked(ckMetaChange, FileA, TDbFileId128.Zero, TDbFileId128.Zero,
        '', '', 803, False);
    finally
      TTestEngineFriend(Eng).UnlockExclusive;
    end;
    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Target', Cur), MakeCaller, Vis);
    Assert.IsTrue(ChRes.ResyncRequired, 'zero-zero parent event must fail closed');
    Cur.Seq := Eng.HeadSeq;

    // Orphan parent (no parent edge) -> psUnknown -> fail-closed ResyncRequired = True
    Scopes := Eng.ComputeReconcileScope(TargetDir, OrphanId, TDbFileId128.Zero, NeedsResync);
    Assert.IsTrue(NeedsResync, 'unlinked orphan parent must stay psUnknown and fail closed');
    Assert.AreEqual(0, Integer(Length(Scopes)));
    TTestEngineFriend(Eng).LockExclusive;
    try
      TTestEngineFriend(Eng).AppendChangeLocked(ckCreate, FileO, TDbFileId128.Zero, OrphanId,
        '', 'orphan\o.txt', 804, False);
    finally
      TTestEngineFriend(Eng).UnlockExclusive;
    end;
    ChRes := Eng.Changes(TDbFsChangesRequest.Default('Z:\Target', Cur), MakeCaller, Vis);
    Assert.IsTrue(ChRes.ResyncRequired, 'event under unlinked orphan parent must fail closed');
  finally
    Eng.Free;
  end;
end;

procedure TTestDeepBaseFsIndexEngine.Test_Snapshot_DirectSaveStreamLoadConsumeAndPinyinTrim;
var
  Eng1, Eng2: TDbVolumeIndexEngine;
  RootId, DirA, DirB, V3Id, FailedId: TDbFileId128;
  SnapPath, Err: string;
  Raw: TDbSnapshotRawData;
  Vis: IDbVisibilityChecker;
  SReq: TDbFsSearchRequest;
  SRes: TDbFsSearchResult;
  Bytes: TBytes;
  SawCjk, SawSurr, SawV3: Boolean;
  Item: TDbFsSearchItem;
begin
  Eng1 := SetupBasicEngine(RootId, DirA, DirB);
  Eng2 := nil;
  Vis := TControlledVisChecker.Create;
  SnapPath := TPath.Combine(TPath.GetTempPath,
    'wp8e_direct_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '') + '.dbidx');
  try
    V3Id := TDbFileId128.Create($12345678, $99AABBCCDDEEFF00);
    FailedId := TDbFileId128.Create(777);
    Eng1.UpsertObject(V3Id, DirA, 'v3_direct.bin', FILE_ATTRIBUTE_ARCHIVE, 8192, 8192, 4242,
      msHydrated, esAuthoritative);
    Eng1.UpsertObject(TDbFileId128.Create(601), DirA, #$6D4B#$8BD5#$62A5#$544A'.txt',
      FILE_ATTRIBUTE_ARCHIVE, 128, 4096, 123, msHydrated, esAuthoritative);
    Eng1.UpsertObject(TDbFileId128.Create(602), DirA, 'surr_' + Char($D800),
      FILE_ATTRIBUTE_ARCHIVE, 16, 4096, 124, msHydrated, esAuthoritative);
    Eng1.MarkDirFailed(FailedId);
    Eng1.TrimPinyinExcess;
    Eng1.PublishAppliedWatermark(88, 654321);

    Assert.IsTrue(SaveEngineSnapshotDirect(Eng1, SnapPath, Err), Err);
    Assert.IsTrue(LoadEngineSnapshot(SnapPath, Raw, Err), Err);
    Assert.AreEqual(UInt64(88), Raw.AppliedJournalId);
    Assert.AreEqual(Int64(654321), Raw.AppliedUsn);
    Assert.AreEqual(1, Integer(Length(Raw.FailedDirs)));

    Eng2 := TDbVolumeIndexEngine.Create('\\?\Volume{direct}\', 'Z:\', 1);
    Eng2.ImportSnapshotConsume(Raw);
    Assert.AreEqual(0, Integer(Length(Raw.ObjFileIdLo)), 'Consume import must clear caller array refs');
    Assert.AreEqual(0, Integer(Length(Raw.NameArena)), 'Consume import must clear NameArena ref');
    Assert.AreEqual(UInt64(1), Eng2.GetVolumeStatus.FailedDirCount);
    Eng2.SetVolumeState(vsReady);

    // Pinyin search must still find CJK filename after streaming load + $E0 gate + TrimExcess.
    SReq := TDbFsSearchRequest.Default('ceshibaogao');
    SReq.RootPath := 'Z:\DirA';
    SReq.UsePinyin := True;
    SRes := Eng2.Search(SReq, MakeCaller, Vis);
    SawCjk := False;
    for Item in SRes.Items do
      if Item.Name = #$6D4B#$8BD5#$62A5#$544A'.txt' then
        SawCjk := True;
    Assert.IsTrue(SawCjk, 'CJK pinyin match lost after streaming ImportSnapshotConsume + TrimExcess');

    // Surrogate & V3Hi128 must round-trip losslessly.
    SReq := TDbFsSearchRequest.Default('');
    SReq.RootPath := 'Z:\DirA';
    SReq.SupportsUtf16B64 := True;
    SRes := Eng2.Search(SReq, MakeCaller, Vis);
    SawSurr := False;
    SawV3 := False;
    for Item in SRes.Items do
    begin
      if Item.NameEncoding = neUtf16LeB64 then
        SawSurr := True;
      if Item.FileId.Equals(V3Id) and (Item.EndOfFile = 8192) then
        SawV3 := True;
    end;
    Assert.IsTrue(SawSurr, 'Lone surrogate lost after SaveEngineSnapshotDirect/LoadEngineSnapshot');
    Assert.IsTrue(SawV3, 'V3 Hi64 FileId lost after SaveEngineSnapshotDirect/LoadEngineSnapshot');

    // Truncated file and flipped CRC byte must fail cleanly.
    Bytes := TFile.ReadAllBytes(SnapPath);
    Bytes[High(Bytes) - 6] := Bytes[High(Bytes) - 6] xor $01;
    TFile.WriteAllBytes(SnapPath, Bytes);
    Assert.IsFalse(LoadEngineSnapshot(SnapPath, Raw, Err), 'Corrupted CRC must be rejected');

    SetLength(Bytes, 10);
    TFile.WriteAllBytes(SnapPath, Bytes);
    Assert.IsFalse(LoadEngineSnapshot(SnapPath, Raw, Err), 'Truncated snapshot must be rejected');
  finally
    Eng2.Free;
    Eng1.Free;
    if TFile.Exists(SnapPath) then
      TFile.Delete(SnapPath);
  end;
end;

end.

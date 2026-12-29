unit Test.DeepBase.Sync.Native;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Hash,
  System.Diagnostics,
  Winapi.Windows,
  Winapi.Winsock2,
  DeepBase.Crypto.AES,
  DeepBase.Crypto.Random,
  DeepBase.FS.IndexContract,
  DeepBase.Sync.Types,
  DeepBase.Sync.StateStore,
  DeepBase.Sync.Engine,
  DeepBase.Sync.LanTransport;

type
  /// <summary>Fault-injecting transport wrapper to test resumable chunk checkpoints.</summary>
  TFailingOnceTransport = class(TInterfacedObject, IDbSyncTransport)
  private
    FInner: IDbSyncTransport;
    FFailAfterChunks: Integer;
    FUploadedCount: Integer;
    FArmed: Boolean;
  public
    constructor Create(const AInner: IDbSyncTransport; AFailAfterChunks: Integer);
    function ListRemoteEntries: TArray<TDbSyncFileEntry>;
    function HasChunk(const ASha256Hex: string): Boolean;
    procedure PutChunk(const ASha256Hex: string; const AData: TBytes);
    function GetChunk(const ASha256Hex: string): TBytes;
    procedure CommitRemoteFile(const AEntry: TDbSyncFileEntry;
      const AOldRelPathToMove: string = '');
    function RenameRemoteFile(const AOldRelPath, ANewRelPath: string): Boolean;
    procedure DeleteRemoteFile(const ARelPath: string);
  end;

  [TestFixture]
  TTestDeepBaseSyncNative = class
  private
    FTempRoot: string;
    FDirA: string;
    FDirB: string;
    function MakeDeterministicBytes(ASize: Integer; ASeed: Cardinal): TBytes;
    function FileSha256(const APath: string): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_Loopback_OneWayMirror_MultiChunk_And_RenameZeroRetransfer;
    [Test]
    procedure Test_ResumableCheckpoint_SkipsUploadedChunksAfterFailure;
    [Test]
    procedure Test_TwoWayControlled_ConcurrentEdit_CreatesConflictCopy;
    [Test]
    procedure Test_TwoWayControlled_MidConflictDisconnect_RecoversWithoutDataLossOrDuplicate;
    [Test]
    procedure Test_SameSizeSameMtimeSameFileId_InPlaceMutation_DetectedAndSynced;
    [Test]
    procedure Test_Security_ReparsePointDirectoryJunction_FailsClosedWithoutRemoteDelete;
    [Test]
    procedure Test_Security_PrivateHostAllowlist_RejectsPublicWan;
    [Test]
    procedure Test_Security_RelativePath_RejectsTraversalAndReservedNames;
    [Test]
    procedure Test_Security_WrongSecret_RejectedByMutualHandshake;
    [Test]
    procedure Test_Security_TamperedAndReplayedGcmFrames_Rejected;
  end;

implementation

{ TFailingOnceTransport }

constructor TFailingOnceTransport.Create(const AInner: IDbSyncTransport;
  AFailAfterChunks: Integer);
begin
  inherited Create;
  FInner := AInner;
  FFailAfterChunks := AFailAfterChunks;
  FUploadedCount := 0;
  FArmed := True;
end;

function TFailingOnceTransport.ListRemoteEntries: TArray<TDbSyncFileEntry>;
begin
  Result := FInner.ListRemoteEntries;
end;

function TFailingOnceTransport.HasChunk(const ASha256Hex: string): Boolean;
begin
  Result := FInner.HasChunk(ASha256Hex);
end;

procedure TFailingOnceTransport.PutChunk(const ASha256Hex: string; const AData: TBytes);
begin
  if FArmed and (FUploadedCount >= FFailAfterChunks) then
  begin
    FArmed := False;
    raise EDbSyncException.Create('Injected mid-transfer disconnect');
  end;
  FInner.PutChunk(ASha256Hex, AData);
  Inc(FUploadedCount);
end;

function TFailingOnceTransport.GetChunk(const ASha256Hex: string): TBytes;
begin
  Result := FInner.GetChunk(ASha256Hex);
end;

procedure TFailingOnceTransport.CommitRemoteFile(const AEntry: TDbSyncFileEntry;
  const AOldRelPathToMove: string);
begin
  FInner.CommitRemoteFile(AEntry, AOldRelPathToMove);
end;

function TFailingOnceTransport.RenameRemoteFile(const AOldRelPath, ANewRelPath: string): Boolean;
begin
  Result := FInner.RenameRemoteFile(AOldRelPath, ANewRelPath);
end;

procedure TFailingOnceTransport.DeleteRemoteFile(const ARelPath: string);
begin
  FInner.DeleteRemoteFile(ARelPath);
end;

{ TTestDeepBaseSyncNative }

function TTestDeepBaseSyncNative.MakeDeterministicBytes(ASize: Integer;
  ASeed: Cardinal): TBytes;
var
  I: Integer;
  LX: Cardinal;
begin
  SetLength(Result, ASize);
  LX := ASeed;
  for I := 0 to ASize - 1 do
  begin
    LX := LX xor (LX shl 13);
    LX := LX xor (LX shr 17);
    LX := LX xor (LX shl 5);
    Result[I] := Byte(LX and $FF);
  end;
end;

function TTestDeepBaseSyncNative.FileSha256(const APath: string): string;
begin
  Result := LowerCase(THashSHA2.GetHashStringFromFile(APath, THashSHA2.TSHA2Version.SHA256));
end;

procedure TTestDeepBaseSyncNative.Setup;
var
  LG: TGUID;
begin
  CreateGUID(LG);
  FTempRoot := TPath.Combine(TPath.GetTempPath, 'db_sync_test_' + Copy(GUIDToString(LG), 2, 8));
  FDirA := TPath.Combine(FTempRoot, 'peerA');
  FDirB := TPath.Combine(FTempRoot, 'peerB');
  TDirectory.CreateDirectory(FDirA);
  TDirectory.CreateDirectory(FDirB);
end;

procedure TTestDeepBaseSyncNative.TearDown;
begin
  if (FTempRoot <> '') and TDirectory.Exists(FTempRoot) then
    try TDirectory.Delete(FTempRoot, True); except end;
end;

procedure TTestDeepBaseSyncNative.Test_Loopback_OneWayMirror_MultiChunk_And_RenameZeroRetransfer;
var
  LServer: TDbSyncLanServer;
  LClient: TDbSyncLanClient;
  LClientIntf: IDbSyncTransport;
  LEngine: TDbSyncEngine;
  LStats: TDbSyncStats;
  LPayload: TBytes;
  LSrcPath, LRenameSrc, LDstPath, LRenameDst: string;
  LSrcHash: string;
  LSw: TStopwatch;
begin
  // 2.5 MiB payload with 512 KiB chunks -> 5 chunks over loopback AES-256-GCM TCP
  LPayload := MakeDeterministicBytes(2621440, $13579BDF);
  LSrcPath := TPath.Combine(FDirA, 'bigdata.bin');
  TFile.WriteAllBytes(LSrcPath, LPayload);
  LSrcHash := FileSha256(LSrcPath);

  LServer := TDbSyncLanServer.Create('127.0.0.1', 0, 'test-secret-phase4-lan!', FDirB);
  LEngine := TDbSyncEngine.Create(524288);
  try
    LServer.Start;
    LClient := TDbSyncLanClient.Create('127.0.0.1', LServer.Port, 'test-secret-phase4-lan!');
    LClientIntf := LClient;
    LClient.Connect;
    try
      LEngine.SyncOnce(FDirA, LClientIntf, smOneWayMirror, scpKeepBothConflictCopy, LStats);
      Assert.AreEqual(1, LStats.FilesUploaded);
      Assert.AreEqual(5, LStats.ChunksUploaded);
      LDstPath := TPath.Combine(FDirB, 'bigdata.bin');
      Assert.IsTrue(TFile.Exists(LDstPath), 'Mirrored file must exist on server');
      Assert.AreEqual(LSrcHash, FileSha256(LDstPath), 'SHA-256 must match byte-for-byte');

      // Rename locally -> zero retransfer on second sync
      LRenameSrc := TPath.Combine(FDirA, 'renamed_dir\bigdata_moved.bin');
      TDirectory.CreateDirectory(TPath.GetDirectoryName(LRenameSrc));
      TFile.Move(LSrcPath, LRenameSrc);

      LEngine.SyncOnce(FDirA, LClientIntf, smOneWayMirror, scpKeepBothConflictCopy, LStats);
      Assert.AreEqual(1, LStats.FilesRenamedMoved, 'Rename/move should be detected');
      Assert.AreEqual(Int64(0), LStats.BytesUploaded, 'Rename/move must upload 0 bytes');
      LRenameDst := TPath.Combine(FDirB, 'renamed_dir\bigdata_moved.bin');
      Assert.IsTrue(TFile.Exists(LRenameDst), 'Renamed file must exist on remote');
      Assert.IsFalse(TFile.Exists(LDstPath), 'Old path must be gone after rename');
      Assert.AreEqual(LSrcHash, FileSha256(LRenameDst));
    finally
      LClient.Disconnect;
      LClientIntf := nil;
    end;

    LSw := TStopwatch.StartNew;
    LServer.Stop;
    LSw.Stop;
    Assert.IsTrue(LSw.ElapsedMilliseconds < 2000, 'Server Stop must terminate cleanly and rapidly');
  finally
    LEngine.Free;
    LServer.Free;
  end;
end;

procedure TTestDeepBaseSyncNative.Test_ResumableCheckpoint_SkipsUploadedChunksAfterFailure;
var
  LInner: TDbSyncFolderTransport;
  LFaulty: TFailingOnceTransport;
  LTransportIntf: IDbSyncTransport;
  LEngine: TDbSyncEngine;
  LStats: TDbSyncStats;
  LPayload: TBytes;
  LSrcPath, LDstPath: string;
  LSrcHash: string;
  LRaised: Boolean;
begin
  LPayload := MakeDeterministicBytes(2621440, $2468ACE0); // 5 x 512 KiB chunks
  LSrcPath := TPath.Combine(FDirA, 'resume.bin');
  TFile.WriteAllBytes(LSrcPath, LPayload);
  LSrcHash := FileSha256(LSrcPath);

  LInner := TDbSyncFolderTransport.Create(FDirB);
  LFaulty := TFailingOnceTransport.Create(LInner, 2);
  LTransportIntf := LFaulty;
  LEngine := TDbSyncEngine.Create(524288);
  try
    LRaised := False;
    try
      LEngine.SyncOnce(FDirA, LTransportIntf, smOneWayMirror, scpKeepBothConflictCopy, LStats);
    except
      on EDbSyncException do
        LRaised := True;
    end;
    Assert.IsTrue(LRaised, 'First sync should fail after injected disconnect');
    Assert.IsTrue(TFile.Exists(TPath.Combine(FDirA, DB_SYNC_CKPT_FILENAME)),
      'Checkpoint file must persist after mid-file disconnect');

    // Resume on same transport -> first 2 chunks skipped, remaining 3 uploaded
    LEngine.SyncOnce(FDirA, LTransportIntf, smOneWayMirror, scpKeepBothConflictCopy, LStats);
    Assert.IsTrue(LStats.ChunksSkippedByResume >= 2,
      Format('Expected >=2 skipped chunks on resume, got %d', [LStats.ChunksSkippedByResume]));
    Assert.AreEqual(3, LStats.ChunksUploaded, 'Only remaining 3 chunks should upload');
    LDstPath := TPath.Combine(FDirB, 'resume.bin');
    Assert.IsTrue(TFile.Exists(LDstPath));
    Assert.AreEqual(LSrcHash, FileSha256(LDstPath));
    Assert.IsFalse(TFile.Exists(TPath.Combine(FDirA, DB_SYNC_CKPT_FILENAME)),
      'Checkpoint must clear after successful commit');
  finally
    LEngine.Free;
    LTransportIntf := nil;
  end;
end;

procedure TTestDeepBaseSyncNative.Test_TwoWayControlled_ConcurrentEdit_CreatesConflictCopy;
var
  LServer: TDbSyncLanServer;
  LClient: TDbSyncLanClient;
  LTransport: IDbSyncTransport;
  LEngine: TDbSyncEngine;
  LStats: TDbSyncStats;
  LFileA, LFileB, LConflictName, LConflictB: string;
  LConflictFilesA, LConflictFilesB: TArray<string>;
begin
  LFileA := TPath.Combine(FDirA, 'notes.txt');
  TFile.WriteAllText(LFileA, 'baseline-v1', TEncoding.UTF8);

  LServer := TDbSyncLanServer.Create('127.0.0.1', 0, 'conflict-lan-secret-v1!', FDirB);
  LEngine := TDbSyncEngine.Create(65536);
  try
    LServer.Start;
    LClient := TDbSyncLanClient.Create('127.0.0.1', LServer.Port, 'conflict-lan-secret-v1!');
    LTransport := LClient;
    LClient.Connect;
    try
      // Round 1: initial sync over real AES-256-GCM LAN TCP establishes baseline on both sides
      LEngine.SyncOnce(FDirA, LTransport, smTwoWayControlled, scpKeepBothConflictCopy, LStats);
      LFileB := TPath.Combine(FDirB, 'notes.txt');
      Assert.IsTrue(TFile.Exists(LFileB));

      // Round 2: concurrent divergent edits on A and B -> both versions preserved and converged
      TFile.WriteAllText(LFileA, 'local-edit-A-content', TEncoding.UTF8);
      TFile.WriteAllText(LFileB, 'remote-edit-B-content', TEncoding.UTF8);

      LEngine.SyncOnce(FDirA, LTransport, smTwoWayControlled, scpKeepBothConflictCopy, LStats);
      Assert.AreEqual(1, LStats.ConflictsCreated, 'Divergent edits must create 1 conflict copy');
      Assert.AreEqual('local-edit-A-content', TFile.ReadAllText(LFileA, TEncoding.UTF8));
      Assert.AreEqual('local-edit-A-content', TFile.ReadAllText(LFileB, TEncoding.UTF8),
        'Remote canonical file must converge to local A after conflict copy is saved');

      LConflictFilesA := TDirectory.GetFiles(FDirA, 'notes.conflict-*.txt');
      Assert.AreEqual(1, Integer(Length(LConflictFilesA)), 'Conflict copy file must exist in peerA');
      Assert.AreEqual('remote-edit-B-content', TFile.ReadAllText(LConflictFilesA[0], TEncoding.UTF8));
      LConflictName := TPath.GetFileName(LConflictFilesA[0]);
      LConflictB := TPath.Combine(FDirB, LConflictName);
      Assert.IsTrue(TFile.Exists(LConflictB), 'Conflict copy file must also persist in peerB');
      Assert.AreEqual('remote-edit-B-content', TFile.ReadAllText(LConflictB, TEncoding.UTF8));

      // Round 3: immediate no-op sync must preserve both A and conflict copy B with zero churn
      LEngine.SyncOnce(FDirA, LTransport, smTwoWayControlled, scpKeepBothConflictCopy, LStats);
      Assert.AreEqual(0, LStats.ConflictsCreated, 'Round 3 must not create new conflicts');
      Assert.AreEqual(0, LStats.FilesUploaded, 'Round 3 must upload 0 files');
      Assert.AreEqual(0, LStats.FilesDownloaded, 'Round 3 must download 0 files');
      Assert.AreEqual(0, LStats.FilesDeleted, 'Round 3 must delete 0 files');
      Assert.AreEqual('local-edit-A-content', TFile.ReadAllText(LFileA, TEncoding.UTF8),
        'Local A must survive Round 3 intact');
      Assert.AreEqual('local-edit-A-content', TFile.ReadAllText(LFileB, TEncoding.UTF8),
        'Remote A must survive Round 3 intact');
      Assert.IsTrue(TFile.Exists(LConflictFilesA[0]), 'Local conflict copy B must survive Round 3');
      Assert.IsTrue(TFile.Exists(LConflictB), 'Remote conflict copy B must survive Round 3');
      Assert.AreEqual('remote-edit-B-content', TFile.ReadAllText(LConflictFilesA[0], TEncoding.UTF8));
      Assert.AreEqual('remote-edit-B-content', TFile.ReadAllText(LConflictB, TEncoding.UTF8));

      // Round 4: subsequent unilateral remote edit propagates without deleting conflict copy
      TFile.WriteAllText(LFileB, 'remote-followup-C', TEncoding.UTF8);
      LEngine.SyncOnce(FDirA, LTransport, smTwoWayControlled, scpKeepBothConflictCopy, LStats);
      Assert.AreEqual(0, LStats.ConflictsCreated, 'Round 4 must not create conflict');
      Assert.AreEqual(1, LStats.FilesDownloaded, 'Round 4 must download remote follow-up C');
      Assert.AreEqual(0, LStats.FilesDeleted, 'Round 4 must not delete conflict copy');
      Assert.AreEqual('remote-followup-C', TFile.ReadAllText(LFileA, TEncoding.UTF8));
      LConflictFilesB := TDirectory.GetFiles(FDirB, 'notes.conflict-*.txt');
      Assert.AreEqual(1, Integer(Length(LConflictFilesB)));
      Assert.AreEqual('remote-edit-B-content', TFile.ReadAllText(LConflictFilesA[0], TEncoding.UTF8));
      Assert.AreEqual('remote-edit-B-content', TFile.ReadAllText(LConflictFilesB[0], TEncoding.UTF8));
    finally
      LClient.Disconnect;
      LTransport := nil;
    end;
    LServer.Stop;
  finally
    LEngine.Free;
    LServer.Free;
  end;
end;

procedure TTestDeepBaseSyncNative.Test_TwoWayControlled_MidConflictDisconnect_RecoversWithoutDataLossOrDuplicate;
var
  LInner: TDbSyncFolderTransport;
  LFaulty: TFailingOnceTransport;
  LTransport: IDbSyncTransport;
  LEngine: TDbSyncEngine;
  LStats: TDbSyncStats;
  LFileA, LFileB, LConflictB: string;
  LConflictFilesA, LConflictFilesB: TArray<string>;
  LRaised: Boolean;
begin
  LFileA := TPath.Combine(FDirA, 'notes.txt');
  TFile.WriteAllText(LFileA, 'baseline-v1', TEncoding.UTF8);

  LInner := TDbSyncFolderTransport.Create(FDirB);
  LEngine := TDbSyncEngine.Create(65536);
  try
    // Round 1: establish baseline on both peers without fault injection
    LTransport := LInner;
    LEngine.SyncOnce(FDirA, LTransport, smTwoWayControlled, scpKeepBothConflictCopy, LStats);
    LFileB := TPath.Combine(FDirB, 'notes.txt');

    // Round 2: divergent edits; disconnect on very first PutChunk (after local conflict copy B is saved)
    TFile.WriteAllText(LFileA, 'local-edit-A-midcrash', TEncoding.UTF8);
    TFile.WriteAllText(LFileB, 'remote-edit-B-midcrash', TEncoding.UTF8);

    LFaulty := TFailingOnceTransport.Create(LInner, 0);
    LTransport := LFaulty;
    LRaised := False;
    try
      LEngine.SyncOnce(FDirA, LTransport, smTwoWayControlled, scpKeepBothConflictCopy, LStats);
    except
      on EDbSyncException do
        LRaised := True;
    end;
    Assert.IsTrue(LRaised, 'Mid-conflict sync must raise on injected PutChunk disconnect');
    LConflictFilesA := TDirectory.GetFiles(FDirA, 'notes.conflict-*.txt');
    Assert.AreEqual(1, Integer(Length(LConflictFilesA)), 'Local conflict copy B must already be saved');
    Assert.AreEqual('remote-edit-B-midcrash', TFile.ReadAllText(LFileB, TEncoding.UTF8),
      'Remote canonical file must still hold B before recovery');

    // Retry Round 2: must recover cleanly, converge both peers to A + conflict copy B, zero duplicates
    LEngine.SyncOnce(FDirA, LTransport, smTwoWayControlled, scpKeepBothConflictCopy, LStats);
    Assert.AreEqual(0, LStats.ConflictsCreated, 'Retry must reuse existing conflict copy without duplicating');
    LConflictFilesA := TDirectory.GetFiles(FDirA, 'notes.conflict-*.txt');
    LConflictFilesB := TDirectory.GetFiles(FDirB, 'notes.conflict-*.txt');
    Assert.AreEqual(1, Integer(Length(LConflictFilesA)), 'Exactly 1 conflict copy must exist in peerA');
    Assert.AreEqual(1, Integer(Length(LConflictFilesB)), 'Exactly 1 conflict copy must exist in peerB');
    LConflictB := LConflictFilesB[0];
    Assert.AreEqual('local-edit-A-midcrash', TFile.ReadAllText(LFileA, TEncoding.UTF8));
    Assert.AreEqual('local-edit-A-midcrash', TFile.ReadAllText(LFileB, TEncoding.UTF8));
    Assert.AreEqual('remote-edit-B-midcrash', TFile.ReadAllText(LConflictFilesA[0], TEncoding.UTF8));
    Assert.AreEqual('remote-edit-B-midcrash', TFile.ReadAllText(LConflictB, TEncoding.UTF8));

    // Round 3: idempotent no-op sync
    LEngine.SyncOnce(FDirA, LTransport, smTwoWayControlled, scpKeepBothConflictCopy, LStats);
    Assert.AreEqual(0, LStats.ConflictsCreated);
    Assert.AreEqual(0, LStats.FilesUploaded);
    Assert.AreEqual(0, LStats.FilesDownloaded);
    Assert.AreEqual(0, LStats.FilesDeleted);
  finally
    LTransport := nil;
    LEngine.Free;
  end;
end;

procedure TTestDeepBaseSyncNative.Test_SameSizeSameMtimeSameFileId_InPlaceMutation_DetectedAndSynced;
var
  LTransport: IDbSyncTransport;
  LEngine: TDbSyncEngine;
  LStore: TDbSyncStateStore;
  LStats: TDbSyncStats;
  LFileA, LFileB, LExpectedSha: string;
  LOrigId, LAfterId: TDbFileId128;
  LOrigMtime, LAfterMtime: Int64;
  LOrigSize, LAfterSize: Int64;
  LBytes: TBytes;
  LStream: TFileStream;
  LScanned: TArray<TDbSyncFileEntry>;
begin
  LFileA := TPath.Combine(FDirA, 'inplace.dat');
  LFileB := TPath.Combine(FDirB, 'inplace.dat');
  LBytes := TEncoding.ASCII.GetBytes('AAAA-1111-BBBB-2222');
  TFile.WriteAllBytes(LFileA, LBytes);

  LTransport := TDbSyncFolderTransport.Create(FDirB);
  LEngine := TDbSyncEngine.Create(65536);
  try
    Assert.IsTrue(LEngine.VerifyContentHashes, 'Engine must default to strong content hashing');
    LEngine.SyncOnce(FDirA, LTransport, smOneWayMirror, scpKeepBothConflictCopy, LStats);
    Assert.AreEqual(1, LStats.FilesUploaded);
    Assert.AreEqual('AAAA-1111-BBBB-2222', TEncoding.ASCII.GetString(TFile.ReadAllBytes(LFileB)));

    LOrigSize := TFile.GetSize(LFileA);
    LOrigMtime := GetFileMtimeUtcMs(LFileA);
    Assert.IsTrue(TryQueryWin32FileId128(LFileA, LOrigId));

    // Overwrite in-place with identical length and restore exact original mtime (same FileId128)
    LBytes := TEncoding.ASCII.GetBytes('ZZZZ-9999-YYYY-8888');
    LStream := TFileStream.Create(LFileA, fmOpenReadWrite or fmShareDenyNone);
    try
      LStream.Position := 0;
      LStream.WriteBuffer(LBytes[0], Length(LBytes));
    finally
      LStream.Free;
    end;
    SetFileMtimeUtcMs(LFileA, LOrigMtime);

    LAfterSize := TFile.GetSize(LFileA);
    LAfterMtime := GetFileMtimeUtcMs(LFileA);
    Assert.IsTrue(TryQueryWin32FileId128(LFileA, LAfterId));
    Assert.AreEqual(LOrigSize, LAfterSize, 'Size must remain identical');
    Assert.AreEqual(LOrigMtime, LAfterMtime, 'Mtime must remain identical');
    Assert.IsTrue(LOrigId.Equals(LAfterId), 'FileId128 must remain identical');

    LEngine.SyncOnce(FDirA, LTransport, smOneWayMirror, scpKeepBothConflictCopy, LStats);
    Assert.AreEqual(1, LStats.FilesUploaded, 'In-place mutation with same metadata must upload');
    Assert.AreEqual('ZZZZ-9999-YYYY-8888', TEncoding.ASCII.GetString(TFile.ReadAllBytes(LFileB)));

    // Even when fast metadata caching is enabled, AForceRehash=True must detect same-metadata change
    LEngine.VerifyContentHashes := False;
    LBytes := TEncoding.ASCII.GetBytes('MMMM-3333-NNNN-4444');
    LStream := TFileStream.Create(LFileA, fmOpenReadWrite or fmShareDenyNone);
    try
      LStream.Position := 0;
      LStream.WriteBuffer(LBytes[0], Length(LBytes));
    finally
      LStream.Free;
    end;
    SetFileMtimeUtcMs(LFileA, LOrigMtime);
    LExpectedSha := FileSha256(LFileA);

    LStore := TDbSyncStateStore.Create(FDirA);
    try
      LScanned := LEngine.ScanDirectory(FDirA, LStore.LoadBaseline, nil, True);
    finally
      LStore.Free;
    end;
    Assert.AreEqual(1, Integer(Length(LScanned)));
    Assert.AreEqual(LExpectedSha, LowerCase(LScanned[0].WholeSha256),
      'ForceRehash must compute fresh SHA-256 even when metadata matches baseline');
  finally
    LEngine.Free;
  end;
end;

procedure TTestDeepBaseSyncNative.Test_Security_ReparsePointDirectoryJunction_FailsClosedWithoutRemoteDelete;
var
  LTransport: IDbSyncTransport;
  LEngine: TDbSyncEngine;
  LStats: TDbSyncStats;
  LSubA, LSubB, LProtectedA, LProtectedB, LOutsideDir, LOutsideFile, LCmd: string;
  LSI: TStartupInfoW;
  LPI: TProcessInformation;
  LExitCode: DWORD;
  LAttr: DWORD;
  LRaised: Boolean;
begin
  LSubA := TPath.Combine(FDirA, 'sub');
  LSubB := TPath.Combine(FDirB, 'sub');
  LProtectedA := TPath.Combine(LSubA, 'protected.txt');
  LProtectedB := TPath.Combine(LSubB, 'protected.txt');
  LOutsideDir := TPath.Combine(FTempRoot, 'outside_target');
  LOutsideFile := TPath.Combine(LOutsideDir, 'outside.txt');

  TDirectory.CreateDirectory(LSubA);
  TFile.WriteAllText(LProtectedA, 'precious-remote-backup', TEncoding.UTF8);

  LTransport := TDbSyncFolderTransport.Create(FDirB);
  LEngine := TDbSyncEngine.Create(65536);
  try
    LEngine.SyncOnce(FDirA, LTransport, smOneWayMirror, scpKeepBothConflictCopy, LStats);
    Assert.IsTrue(TFile.Exists(LProtectedB));

    // Replace synced subdirectory with a non-admin NTFS junction pointing outside the sync root
    TDirectory.Delete(LSubA, True);
    TDirectory.CreateDirectory(LOutsideDir);
    TFile.WriteAllText(LOutsideFile, 'secret-outside-root', TEncoding.UTF8);

    FillChar(LSI, SizeOf(LSI), 0);
    LSI.cb := SizeOf(LSI);
    FillChar(LPI, SizeOf(LPI), 0);
    LCmd := Format('cmd.exe /c mklink /J "%s" "%s"', [LSubA, LOutsideDir]);
    UniqueString(LCmd);
    Assert.IsTrue(CreateProcessW(nil, PChar(LCmd), nil, nil, False, CREATE_NO_WINDOW,
      nil, nil, LSI, LPI), 'mklink /J CreateProcessW must succeed');
    try
      WaitForSingleObject(LPI.hProcess, 5000);
      GetExitCodeProcess(LPI.hProcess, LExitCode);
    finally
      CloseHandle(LPI.hThread);
      CloseHandle(LPI.hProcess);
    end;
    Assert.AreEqual(DWORD(0), LExitCode, 'mklink /J must return exit code 0');

    LAttr := GetFileAttributesW(PChar(LSubA));
    Assert.IsTrue((LAttr <> DWORD($FFFFFFFF)) and ((LAttr and $00000400) <> 0),
      'Junction directory must carry FILE_ATTRIBUTE_REPARSE_POINT');

    try
      LRaised := False;
      try
        LEngine.SyncOnce(FDirA, LTransport, smOneWayMirror, scpKeepBothConflictCopy, LStats);
      except
        on EDbSyncSecurityException do
          LRaised := True;
      end;
      Assert.IsTrue(LRaised, 'ScanDirectory must fail closed with EDbSyncSecurityException on junction');
      Assert.IsTrue(TFile.Exists(LProtectedB),
        'Remote protected.txt must NOT be deleted when local directory becomes a junction');
      Assert.AreEqual('precious-remote-backup', TFile.ReadAllText(LProtectedB, TEncoding.UTF8));
      Assert.IsFalse(TFile.Exists(TPath.Combine(LSubB, 'outside.txt')),
        'Files from outside the junction target must NOT be uploaded');
    finally
      RemoveDirectoryW(PChar(LSubA));
    end;
  finally
    LTransport := nil;
    LEngine.Free;
  end;
end;

procedure TTestDeepBaseSyncNative.Test_Security_PrivateHostAllowlist_RejectsPublicWan;
var
  LRaised: Boolean;
  LClient: TDbSyncLanClient;
begin
  Assert.IsTrue(IsAllowedPrivateSyncHost('127.0.0.1'));
  Assert.IsTrue(IsAllowedPrivateSyncHost('localhost'));
  Assert.IsTrue(IsAllowedPrivateSyncHost('10.20.30.40'));
  Assert.IsTrue(IsAllowedPrivateSyncHost('172.16.0.1'));
  Assert.IsTrue(IsAllowedPrivateSyncHost('192.168.1.50'));
  Assert.IsTrue(IsAllowedPrivateSyncHost('169.254.10.20'));
  Assert.IsTrue(IsAllowedPrivateSyncHost('100.64.0.5'));
  Assert.IsTrue(IsAllowedPrivateSyncHost('::1'));
  Assert.IsTrue(IsAllowedPrivateSyncHost('fd12:3456:789a::1'));
  Assert.IsTrue(IsAllowedPrivateSyncHost('fe80::1%eth0'));

  Assert.IsFalse(IsAllowedPrivateSyncHost('8.8.8.8'));
  Assert.IsFalse(IsAllowedPrivateSyncHost('1.1.1.1'));
  Assert.IsFalse(IsAllowedPrivateSyncHost('0.0.0.0'));
  Assert.IsFalse(IsAllowedPrivateSyncHost('93.184.216.34'));
  Assert.IsFalse(IsAllowedPrivateSyncHost('172.32.0.1'));
  Assert.IsFalse(IsAllowedPrivateSyncHost('example.com'));
  Assert.IsFalse(IsAllowedPrivateSyncHost('2001:4860:4860::8888'));
  Assert.IsFalse(IsAllowedPrivateSyncHost('::ffff:8.8.8.8'));

  LRaised := False;
  try
    LClient := TDbSyncLanClient.Create('8.8.8.8', 40000, 'secret');
    LClient.Free;
  except
    on EDbSyncSecurityException do
      LRaised := True;
  end;
  Assert.IsTrue(LRaised, 'Client must fail-closed on public WAN IP 8.8.8.8');
end;

procedure TTestDeepBaseSyncNative.Test_Security_RelativePath_RejectsTraversalAndReservedNames;
begin
  Assert.IsTrue(IsSafeRelativeSyncPath('docs/readme.md'));
  Assert.IsTrue(IsSafeRelativeSyncPath('sub\file.txt'));
  Assert.IsFalse(IsSafeRelativeSyncPath('..\..\evil.dll'));
  Assert.IsFalse(IsSafeRelativeSyncPath('a/../../../b.txt'));
  Assert.IsFalse(IsSafeRelativeSyncPath('C:\Windows\win.ini'));
  Assert.IsFalse(IsSafeRelativeSyncPath('\\server\share\a.txt'));
  Assert.IsFalse(IsSafeRelativeSyncPath('/etc/passwd'));
  Assert.IsFalse(IsSafeRelativeSyncPath('CON.txt'));
  Assert.IsFalse(IsSafeRelativeSyncPath('sub\NUL'));
  Assert.IsFalse(IsSafeRelativeSyncPath('COM1'));
  Assert.IsFalse(IsSafeRelativeSyncPath('.dbsync.state.json'));
  Assert.IsFalse(IsSafeRelativeSyncPath('trailingdot.'));
  Assert.IsFalse(IsSafeRelativeSyncPath('ads:stream'));
end;

procedure TTestDeepBaseSyncNative.Test_Security_WrongSecret_RejectedByMutualHandshake;
var
  LServer: TDbSyncLanServer;
  LClient: TDbSyncLanClient;
  LRaised: Boolean;
begin
  LServer := TDbSyncLanServer.Create('127.0.0.1', 0, 'correct-secret-xyz', FDirB);
  try
    LServer.Start;
    LClient := TDbSyncLanClient.Create('127.0.0.1', LServer.Port, 'wrong-secret-000');
    try
      LRaised := False;
      try
        LClient.Connect;
      except
        on EDbSyncAuthException do
          LRaised := True;
      end;
      Assert.IsTrue(LRaised, 'Wrong secret must raise EDbSyncAuthException');
    finally
      LClient.Free;
    end;
  finally
    LServer.Stop;
    LServer.Free;
  end;
end;

procedure TTestDeepBaseSyncNative.Test_Security_TamperedAndReplayedGcmFrames_Rejected;

  procedure RawSend(ASock: TSocket; const B: TBytes);
  var
    LSent, LN: Integer;
  begin
    LSent := 0;
    while LSent < Length(B) do
    begin
      LN := send(ASock, B[LSent], Length(B) - LSent, 0);
      if LN <= 0 then raise Exception.Create('raw send failed');
      Inc(LSent, LN);
    end;
  end;

  function RawRecv(ASock: TSocket; ACount: Integer): TBytes;
  var
    LGot, LN: Integer;
  begin
    SetLength(Result, ACount);
    LGot := 0;
    while LGot < ACount do
    begin
      LN := recv(ASock, Result[LGot], ACount - LGot, 0);
      if LN <= 0 then raise Exception.Create('raw recv closed');
      Inc(LGot, LN);
    end;
  end;

  function BuildRawFrame(const AKey: TBytes; ASeq: UInt64;
    const APlain: TBytes; AFlipTag: Boolean): TBytes;
  var
    LAAD, LWire: TBytes;
    LAES: TAESCrypto;
  begin
    LAAD := BuildSyncFrameAAD(DB_SYNC_DIR_C2S, ASeq, Cardinal(Length(APlain)));
    LAES := TAESCrypto.Create(aes256, aesGCM);
    try
      LAES.SetKey(AKey);
      LWire := LAES.Encrypt(APlain, LAAD);
    finally
      LAES.Free;
    end;
    if AFlipTag then
      LWire[High(LWire)] := LWire[High(LWire)] xor $FF;
    SetLength(Result, 12 + Length(LWire));
    Result[0] := Byte((ASeq shr 56) and $FF);
    Result[1] := Byte((ASeq shr 48) and $FF);
    Result[2] := Byte((ASeq shr 40) and $FF);
    Result[3] := Byte((ASeq shr 32) and $FF);
    Result[4] := Byte((ASeq shr 24) and $FF);
    Result[5] := Byte((ASeq shr 16) and $FF);
    Result[6] := Byte((ASeq shr 8) and $FF);
    Result[7] := Byte(ASeq and $FF);
    Result[8] := Byte((Length(APlain) shr 24) and $FF);
    Result[9] := Byte((Length(APlain) shr 16) and $FF);
    Result[10] := Byte((Length(APlain) shr 8) and $FF);
    Result[11] := Byte(Length(APlain) and $FF);
    Move(LWire[0], Result[12], Length(LWire));
  end;

var
  LServer: TDbSyncLanServer;
  LSock: TSocket;
  LAddr: TSockAddrIn;
  LData: TWSAData;
  LCN, LSN, LKeyC, LKeyS, LSvrP, LCliP, LPkt, LResp, LFrame, LDummy: TBytes;
  LRecvClosed: Boolean;
begin
  WSAStartup($0202, LData);
  LServer := TDbSyncLanServer.Create('127.0.0.1', 0, 'gcm-test-secret-99', FDirB);
  try
    LServer.Start;

    // Case 1: Tampered GCM authentication tag -> server drops connection
    LSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    try
      FillChar(LAddr, SizeOf(LAddr), 0);
      LAddr.sin_family := AF_INET;
      LAddr.sin_port := htons(LServer.Port);
      LAddr.sin_addr.S_addr := inet_addr('127.0.0.1');
      Assert.AreEqual(0, Winapi.Winsock2.connect(LSock, TSockAddr(LAddr), SizeOf(LAddr)));

      LCN := CryptoRandomBytes(32);
      SetLength(LPkt, 37);
      Move(DB_SYNC_PROTO_MAGIC[0], LPkt[0], 4);
      LPkt[4] := DB_SYNC_PROTO_VERSION;
      Move(LCN[0], LPkt[5], 32);
      RawSend(LSock, LPkt);

      LResp := RawRecv(LSock, 69);
      LSN := Copy(LResp, 5, 32);
      DeriveSyncSessionKeys('gcm-test-secret-99', LCN, LSN, LKeyC, LKeyS, LSvrP, LCliP);
      RawSend(LSock, LCliP);

      LFrame := BuildRawFrame(LKeyC, 1, TEncoding.UTF8.GetBytes('{"cmd":"list"}'), True);
      RawSend(LSock, LFrame);

      LRecvClosed := False;
      try
        LDummy := RawRecv(LSock, 12);
      except
        LRecvClosed := True;
      end;
      Assert.IsTrue(LRecvClosed, 'Tampered GCM frame must close connection');
    finally
      closesocket(LSock);
    end;

    // Case 2: Replayed sequence frame (seq=1 sent twice) -> server drops connection
    LSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    try
      FillChar(LAddr, SizeOf(LAddr), 0);
      LAddr.sin_family := AF_INET;
      LAddr.sin_port := htons(LServer.Port);
      LAddr.sin_addr.S_addr := inet_addr('127.0.0.1');
      Assert.AreEqual(0, Winapi.Winsock2.connect(LSock, TSockAddr(LAddr), SizeOf(LAddr)));

      LCN := CryptoRandomBytes(32);
      SetLength(LPkt, 37);
      Move(DB_SYNC_PROTO_MAGIC[0], LPkt[0], 4);
      LPkt[4] := DB_SYNC_PROTO_VERSION;
      Move(LCN[0], LPkt[5], 32);
      RawSend(LSock, LPkt);

      LResp := RawRecv(LSock, 69);
      LSN := Copy(LResp, 5, 32);
      DeriveSyncSessionKeys('gcm-test-secret-99', LCN, LSN, LKeyC, LKeyS, LSvrP, LCliP);
      RawSend(LSock, LCliP);

      LFrame := BuildRawFrame(LKeyC, 1, TEncoding.UTF8.GetBytes('{"cmd":"list"}'), False);
      RawSend(LSock, LFrame);
      // Read valid response header + payload for seq=1
      LDummy := RawRecv(LSock, 12);
      var LRespLen := (Cardinal(LDummy[8]) shl 24) or (Cardinal(LDummy[9]) shl 16) or
                      (Cardinal(LDummy[10]) shl 8) or Cardinal(LDummy[11]);
      LDummy := RawRecv(LSock, AES_GCM_NONCE_SIZE + Integer(LRespLen) + AES_GCM_TAG_SIZE);

      // Replay exact same seq=1 frame
      RawSend(LSock, LFrame);
      LRecvClosed := False;
      try
        LDummy := RawRecv(LSock, 12);
      except
        LRecvClosed := True;
      end;
      Assert.IsTrue(LRecvClosed, 'Replayed sequence frame must close connection');
    finally
      closesocket(LSock);
    end;
  finally
    LServer.Stop;
    LServer.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDeepBaseSyncNative);

end.

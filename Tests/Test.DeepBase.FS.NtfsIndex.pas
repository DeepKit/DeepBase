unit Test.DeepBase.FS.NtfsIndex;

{ ============================================================================
  Test.DeepBase.FS.NtfsIndex - L1-WP8D Synthetic NTFS Volume Unit Tests
  ============================================================================ }

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.NtfsIndex;

type
  [TestFixture]
  TTestDeepBaseFsNtfsIndex = class
  public
    [Test] procedure Test_ParseUsn_V2AndV3PreserveSeqAnd128BitIds;
    [Test] procedure Test_ParseUsn_RejectsTruncatedUnknownVersionAndNameOverflow;
    [Test] procedure Test_Continuity_SameJournalWrappedLowestVsFirstTriggersRebuild;
    [Test] procedure Test_HardlinkConflict_UsesOpenFileByIdAuthoritativeMeta;
    [Test] procedure Test_DirtyMetaQueue_BackoffCloseClearAndOverflow;
    [Test] procedure Test_CloudPlaceholderAndHydrationWorkerSelection;
  end;

implementation

type
  TFakeNtfsBackend = class(TInterfacedObject, INtfsVolumeBackend)
  public
    AuthMeta: TDbNtfsAuthoritativeMeta;
    OpenByIdCalls: Integer;
    function QueryUsnJournal(out Info: TDbUsnJournalInfo;
      out Win32Error: DWORD; out ErrorMessage: string): Boolean;
    function EnumUsnData(StartFrn: UInt64; MaxUsn: Int64): TDbEnumUsnResult;
    function ReadUsnJournal(JournalId: UInt64; StartUsn: Int64;
      ReasonMask: DWORD; TimeoutMs: Cardinal): TDbUsnParseResult;
    function EnumDirectoryExtd(const DirPath: string;
      out Entries: TArray<TDbNtfsDirEntry>; out Win32Error: DWORD): Boolean;
    function QueryAuthoritativeMetaById(const FileId: TDbFileId128;
      out Meta: TDbNtfsAuthoritativeMeta; out Win32Error: DWORD): Boolean;
  end;

function TFakeNtfsBackend.QueryUsnJournal(out Info: TDbUsnJournalInfo;
  out Win32Error: DWORD; out ErrorMessage: string): Boolean;
begin
  Info := System.Default(TDbUsnJournalInfo);
  Win32Error := ERROR_SUCCESS;
  ErrorMessage := '';
  Result := True;
end;

function TFakeNtfsBackend.EnumUsnData(StartFrn: UInt64;
  MaxUsn: Int64): TDbEnumUsnResult;
begin
  Result := System.Default(TDbEnumUsnResult);
  Result.Ok := True;
  Result.EndOfData := True;
end;

function TFakeNtfsBackend.ReadUsnJournal(JournalId: UInt64; StartUsn: Int64;
  ReasonMask: DWORD; TimeoutMs: Cardinal): TDbUsnParseResult;
begin
  Result := System.Default(TDbUsnParseResult);
  Result.Ok := True;
end;

function TFakeNtfsBackend.EnumDirectoryExtd(const DirPath: string;
  out Entries: TArray<TDbNtfsDirEntry>; out Win32Error: DWORD): Boolean;
begin
  Entries := nil;
  Win32Error := ERROR_SUCCESS;
  Result := True;
end;

function TFakeNtfsBackend.QueryAuthoritativeMetaById(const FileId: TDbFileId128;
  out Meta: TDbNtfsAuthoritativeMeta; out Win32Error: DWORD): Boolean;
begin
  Inc(OpenByIdCalls);
  Meta := AuthMeta;
  Win32Error := ERROR_SUCCESS;
  Result := True;
end;

function BuildUsnV2Bytes(Frn, ParentFrn: UInt64; Usn: Int64; Reason, Attrs: DWORD;
  const Name: string): TBytes;
var
  NameBytes, RecLen, Off: DWORD;
  Maj, Min, NameLenW, NameOffW: Word;
begin
  NameBytes := DWORD(Length(Name) * 2);
  RecLen := 60 + NameBytes;
  SetLength(Result, RecLen);
  FillChar(Result[0], RecLen, 0);
  Maj := 2; Min := 0; Off := 60;
  NameLenW := Word(NameBytes);
  NameOffW := Word(Off);
  Move(RecLen, Result[0], 4);
  Move(Maj, Result[4], 2);
  Move(Min, Result[6], 2);
  Move(Frn, Result[8], 8);
  Move(ParentFrn, Result[16], 8);
  Move(Usn, Result[24], 8);
  Move(Reason, Result[40], 4);
  Move(Attrs, Result[52], 4);
  Move(NameLenW, Result[56], 2);
  Move(NameOffW, Result[58], 2);
  if NameBytes > 0 then
    Move(PWideChar(Name)^, Result[60], NameBytes);
end;

function BuildUsnV3Bytes(const FileId, ParentId: TDbFileId128; Usn: Int64;
  Reason, Attrs: DWORD; const Name: string): TBytes;
var
  NameBytes, RecLen: DWORD;
  Maj, Min, NameLenW, NameOffW: Word;
begin
  NameBytes := DWORD(Length(Name) * 2);
  RecLen := 76 + NameBytes;
  SetLength(Result, RecLen);
  FillChar(Result[0], RecLen, 0);
  Maj := 3; Min := 0;
  NameLenW := Word(NameBytes);
  NameOffW := 76;
  Move(RecLen, Result[0], 4);
  Move(Maj, Result[4], 2);
  Move(Min, Result[6], 2);
  Move(FileId, Result[8], 16);
  Move(ParentId, Result[24], 16);
  Move(Usn, Result[40], 8);
  Move(Reason, Result[56], 4);
  Move(Attrs, Result[68], 4);
  Move(NameLenW, Result[72], 2);
  Move(NameOffW, Result[74], 2);
  if NameBytes > 0 then
    Move(PWideChar(Name)^, Result[76], NameBytes);
end;

procedure TTestDeepBaseFsNtfsIndex.Test_ParseUsn_V2AndV3PreserveSeqAnd128BitIds;
var
  R2, R3, Combined: TBytes;
  Lead: Int64;
  Recs: TArray<TDbUsnRecord>;
  Err: string;
  FrnA, FrnB: UInt64;
  Id3, P3: TDbFileId128;
begin
  // Same 48-bit table index $1234, different 16-bit sequence numbers ($0001 vs $0002).
  FrnA := $0001000000001234;
  FrnB := $0002000000001234;
  R2 := BuildUsnV2Bytes(FrnA, $0001000000000005, 100, DB_USN_REASON_FILE_CREATE,
    FILE_ATTRIBUTE_ARCHIVE, 'v2_a.txt');
  Id3 := TDbFileId128.Create($AAAABBBBCCCCDDDD, $1111222233334444);
  P3 := TDbFileId128.Create($5, $0);
  R3 := BuildUsnV3Bytes(Id3, P3, 200, DB_USN_REASON_HARD_LINK_CHANGE,
    FILE_ATTRIBUTE_ARCHIVE, 'v3_b.bin');
  SetLength(Combined, 8 + Length(R2) + Length(R3));
  Lead := 250;
  Move(Lead, Combined[0], 8);
  Move(R2[0], Combined[8], Length(R2));
  Move(R3[0], Combined[8 + Length(R2)], Length(R3));

  Assert.IsTrue(ParseUsnRecordBuffer(@Combined[0], Cardinal(Length(Combined)),
    True, Lead, Recs, Err), Err);
  Assert.AreEqual(Int64(250), Lead);
  Assert.AreEqual(2, Integer(Length(Recs)));
  Assert.AreEqual(Word(2), Recs[0].MajorVersion);
  Assert.AreEqual(FrnA, Recs[0].FileId.Lo);
  Assert.AreNotEqual(FrnB, Recs[0].FileId.Lo, '16-bit FRN sequence number must be preserved');
  Assert.AreEqual('v2_a.txt', Recs[0].FileName);
  Assert.AreEqual(Word(3), Recs[1].MajorVersion);
  Assert.IsTrue(Recs[1].FileId.Equals(Id3));
  Assert.AreEqual('v3_b.bin', Recs[1].FileName);
end;

procedure TTestDeepBaseFsNtfsIndex.Test_ParseUsn_RejectsTruncatedUnknownVersionAndNameOverflow;
var
  Buf: TBytes;
  Lead: Int64;
  Recs: TArray<TDbUsnRecord>;
  Err: string;
  BadVer, BadLen: Word;
begin
  // 1. Truncated V2 record
  Buf := BuildUsnV2Bytes(1, 5, 10, 1, 0, 'abc');
  Assert.IsFalse(ParseUsnRecordBuffer(@Buf[0], 20, False, Lead, Recs, Err));

  // 2. Unsupported MajorVersion = 4
  Buf := BuildUsnV2Bytes(1, 5, 10, 1, 0, 'abc');
  BadVer := 4;
  Move(BadVer, Buf[4], 2);
  Assert.IsFalse(ParseUsnRecordBuffer(@Buf[0], Cardinal(Length(Buf)), False, Lead, Recs, Err));

  // 3. NameLength overflow past RecordLength
  Buf := BuildUsnV2Bytes(1, 5, 10, 1, 0, 'abc');
  BadLen := 500;
  Move(BadLen, Buf[56], 2);
  Assert.IsFalse(ParseUsnRecordBuffer(@Buf[0], Cardinal(Length(Buf)), False, Lead, Recs, Err));
end;

procedure TTestDeepBaseFsNtfsIndex.Test_Continuity_SameJournalWrappedLowestVsFirstTriggersRebuild;
var
  Live: TDbUsnJournalInfo;
  Reason: string;
begin
  Live := System.Default(TDbUsnJournalInfo);
  Live.JournalId := 77;
  Live.LowestValidUsn := 1000;
  Live.FirstUsn := 2000;
  Live.NextUsn := 5000;

  // Same JournalID, ReplayStart between LowestValidUsn and FirstUsn MUST FAIL!
  Assert.IsFalse(CheckUsnContinuity(Live, 77, 1500, Reason));
  Assert.IsTrue(Reason <> '');

  // Valid boundary at max(FirstUsn, LowestValidUsn) and NextUsn
  Assert.IsTrue(CheckUsnContinuity(Live, 77, 2000, Reason), Reason);
  Assert.IsTrue(CheckUsnContinuity(Live, 77, 5000, Reason), Reason);

  // Changed JournalID must fail
  Assert.IsFalse(CheckUsnContinuity(Live, 78, 3000, Reason));

  // Future ReplayStartUsn ahead of NextUsn must fail
  Assert.IsFalse(CheckUsnContinuity(Live, 77, 5001, Reason));
end;

procedure TTestDeepBaseFsNtfsIndex.Test_HardlinkConflict_UsesOpenFileByIdAuthoritativeMeta;
var
  Fake: TFakeNtfsBackend;
  Backend: INtfsVolumeBackend;
  A, B, Resolved: TDbNtfsAuthoritativeMeta;
  UsedById: Boolean;
  Err: DWORD;
  Id: TDbFileId128;
begin
  Fake := TFakeNtfsBackend.Create;
  Backend := Fake;
  Id := TDbFileId128.Create(42, 0);
  A := System.Default(TDbNtfsAuthoritativeMeta);
  A.EndOfFile := 100; A.AllocationSize := 4096; A.LastWriteTimeUtc := 10;
  B := A;
  B.EndOfFile := 200; // stale cache conflict across hardlinks!
  Fake.AuthMeta := A;
  Fake.AuthMeta.EndOfFile := 300;
  Fake.AuthMeta.NumberOfLinks := 3;

  // 3 hardlinks + conflict -> MUST call OpenFileById and return 300 (not last writer 200).
  Assert.IsTrue(ResolveHardlinkMeta(Backend, Id, 3, A, B, Resolved, UsedById, Err));
  Assert.IsTrue(UsedById);
  Assert.AreEqual(1, Fake.OpenByIdCalls);
  Assert.AreEqual(UInt64(300), Resolved.EndOfFile);
  Assert.AreEqual(DWORD(3), Resolved.NumberOfLinks);
end;

procedure TTestDeepBaseFsNtfsIndex.Test_DirtyMetaQueue_BackoffCloseClearAndOverflow;
var
  Q: TDbDirtyMetaQueue;
  Id1, Id2, Id3: TDbFileId128;
  Due: TArray<TDbFileId128>;
begin
  Q := TDbDirtyMetaQueue.Create(2);
  try
    Id1 := TDbFileId128.Create(1);
    Id2 := TDbFileId128.Create(2);
    Id3 := TDbFileId128.Create(3);
    Assert.IsTrue(IsUsnWriteReasonWithoutClose(DB_USN_REASON_DATA_OVERWRITE));
    Assert.IsFalse(IsUsnWriteReasonWithoutClose(DB_USN_REASON_DATA_OVERWRITE or DB_USN_REASON_CLOSE));

    Q.MarkDirty(Id1, 1000);
    Q.MarkDirty(Id2, 1000);
    Assert.IsFalse(Q.Overflowed);
    Q.MarkDirty(Id3, 1000);
    Assert.IsTrue(Q.Overflowed, 'Exceeding bounded dirty queue must set Overflowed');

    Due := Q.PopDue(2999, 10);
    Assert.AreEqual(0, Integer(Length(Due)));
    Due := Q.PopDue(3000, 10); // 1000 + 2000ms stage 0
    Assert.AreEqual(2, Integer(Length(Due)));
    // Backoff advanced to stage 1 (10s)
    Due := Q.PopDue(12999, 10);
    Assert.AreEqual(0, Integer(Length(Due)));
    Due := Q.PopDue(13000, 10);
    Assert.AreEqual(2, Integer(Length(Due)));

    Q.ClearDirty(Id1);
    Assert.AreEqual(1, Q.Count);
    Assert.IsFalse(Q.Overflowed);
  finally
    Q.Free;
  end;
end;

procedure TTestDeepBaseFsNtfsIndex.Test_CloudPlaceholderAndHydrationWorkerSelection;
begin
  Assert.IsTrue(IsCloudPlaceholderAttrs(DB_FILE_ATTRIBUTE_OFFLINE));
  Assert.IsTrue(IsCloudPlaceholderAttrs(DB_FILE_ATTRIBUTE_RECALL_ON_OPEN));
  Assert.IsTrue(IsCloudPlaceholderAttrs(DB_FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS));
  Assert.IsFalse(IsCloudPlaceholderAttrs(FILE_ATTRIBUTE_ARCHIVE));
  Assert.AreEqual(4, ChooseHydrationWorkers(True, False));
  Assert.AreEqual(1, ChooseHydrationWorkers(True, True));
  Assert.AreEqual(1, ChooseHydrationWorkers(False, False));
end;

end.

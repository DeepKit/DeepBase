unit Test.DeepBase.FS.IndexContract;

{ ============================================================================
  Test.DeepBase.FS.IndexContract - L1-WP8A Contract & FastScanner Hardening Tests
  ============================================================================ }

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.JSON,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.FastScanner;

type
  [TestFixture]
  TTestDeepBaseFsIndexContract = class
  public
    [Test] procedure Test_FileId128_RoundTripCompareAndRejectInvalid;
    [Test] procedure Test_FrameCodec_ValidZeroOversizeAndTruncatedHeader;
    [Test] procedure Test_StrictUtf8_RejectsOverlongSurrogatesAndTruncated;
    [Test] procedure Test_LosslessUtf16B64_LoneSurrogateZeroCollision;
    [Test] procedure Test_SafeForReconcile_AndReasonMatrix;
    [Test] procedure Test_CanFallbackToTier0_StrictAllowList;
    [Test] procedure Test_CursorAndVolumeStatus_JsonRoundTrip64And128;
    [Test] procedure Test_FastScannerEx_SubdirFailureIsPartial;
    [Test] procedure Test_FastScannerEx_FindNextErrorIsPartial;
    [Test] procedure Test_FastScannerEx_FollowIdentityFailureFailsClosed;
    [Test] procedure Test_FastScannerEx_BeforeEnterDirPrunesCleanly;
    [Test] procedure Test_FastScannerEx_CancelAndRootFailure;
    [Test] procedure Test_Boundary_IndexContractPureRtlAndNoForbiddenFields;
  end;

implementation

uses
  System.IOUtils;

type
  TStubFindItem = record
    Name: string;
    Attrs: Cardinal;
    Size: UInt64;
  end;

  TStubCursor = class
    Items: TArray<TStubFindItem>;
    Index: Integer;
    InjectNextErrorAt: Integer;
    InjectNextErrorCode: Cardinal;
  end;

  TStubFsBackend = class(TInterfacedObject, IDbFsFindBackend)
  public
    Dirs: TDictionary<string, TArray<TStubFindItem>>;
    FailIdentityDirs: TDictionary<string, Byte>;
    NextErrDirs: TDictionary<string, Cardinal>;
    EnteredDirs: TList<string>;
    OpenCount: Integer;
    CloseCount: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure AddDir(const APattern: string; const AItems: array of TStubFindItem);
    function FindFirst(const Pattern: string; AdditionalFlags: Cardinal;
      out FindData: TWin32FindDataW; out LastError: Cardinal): THandle;
    function FindNext(Handle: THandle; out FindData: TWin32FindDataW;
      out LastError: Cardinal): Boolean;
    procedure FindClose(Handle: THandle);
    function TryGetDirectoryIdentity(const DirPath: string;
      out IdentityKey: string): Boolean;
  end;

constructor TStubFsBackend.Create;
begin
  inherited Create;
  Dirs := TDictionary<string, TArray<TStubFindItem>>.Create;
  FailIdentityDirs := TDictionary<string, Byte>.Create;
  NextErrDirs := TDictionary<string, Cardinal>.Create;
  EnteredDirs := TList<string>.Create;
end;

destructor TStubFsBackend.Destroy;
begin
  EnteredDirs.Free;
  NextErrDirs.Free;
  FailIdentityDirs.Free;
  Dirs.Free;
  inherited Destroy;
end;

procedure TStubFsBackend.AddDir(const APattern: string;
  const AItems: array of TStubFindItem);
var
  Arr: TArray<TStubFindItem>;
  I: Integer;
begin
  SetLength(Arr, Length(AItems));
  for I := 0 to High(AItems) do
    Arr[I] := AItems[I];
  Dirs.AddOrSetValue(LowerCase(APattern), Arr);
end;

function TStubFsBackend.FindFirst(const Pattern: string;
  AdditionalFlags: Cardinal; out FindData: TWin32FindDataW;
  out LastError: Cardinal): THandle;
var
  Arr: TArray<TStubFindItem>;
  Cur: TStubCursor;
  Key: string;
  InjectErr: Cardinal;
begin
  FindData := Default(TWin32FindDataW);
  Key := LowerCase(Pattern);
  EnteredDirs.Add(Key);
  if not Dirs.TryGetValue(Key, Arr) then
  begin
    LastError := ERROR_ACCESS_DENIED;
    Result := INVALID_HANDLE_VALUE;
  end
  else if Length(Arr) = 0 then
  begin
    LastError := ERROR_FILE_NOT_FOUND;
    Result := INVALID_HANDLE_VALUE;
  end
  else
  begin
    Inc(OpenCount);
    Cur := TStubCursor.Create;
    Cur.Items := Arr;
    Cur.Index := 0;
    Cur.InjectNextErrorAt := -1;
    if NextErrDirs.TryGetValue(Key, InjectErr) then
    begin
      Cur.InjectNextErrorAt := 1;
      Cur.InjectNextErrorCode := InjectErr;
    end;
    StrPLCopy(FindData.cFileName, Arr[0].Name, Length(FindData.cFileName) - 1);
    FindData.dwFileAttributes := Arr[0].Attrs;
    FindData.nFileSizeLow := Cardinal(Arr[0].Size and $FFFFFFFF);
    FindData.nFileSizeHigh := Cardinal(Arr[0].Size shr 32);
    LastError := ERROR_SUCCESS;
    Result := THandle(Cur);
  end;
end;

function TStubFsBackend.FindNext(Handle: THandle; out FindData: TWin32FindDataW;
  out LastError: Cardinal): Boolean;
var
  Cur: TStubCursor;
begin
  FindData := Default(TWin32FindDataW);
  Cur := TStubCursor(Handle);
  Inc(Cur.Index);
  if (Cur.InjectNextErrorAt >= 0) and (Cur.Index = Cur.InjectNextErrorAt) then
  begin
    LastError := Cur.InjectNextErrorCode;
    Result := False;
  end
  else if Cur.Index >= Length(Cur.Items) then
  begin
    LastError := ERROR_NO_MORE_FILES;
    Result := False;
  end
  else
  begin
    StrPLCopy(FindData.cFileName, Cur.Items[Cur.Index].Name, Length(FindData.cFileName) - 1);
    FindData.dwFileAttributes := Cur.Items[Cur.Index].Attrs;
    FindData.nFileSizeLow := Cardinal(Cur.Items[Cur.Index].Size and $FFFFFFFF);
    FindData.nFileSizeHigh := Cardinal(Cur.Items[Cur.Index].Size shr 32);
    LastError := ERROR_SUCCESS;
    Result := True;
  end;
end;

procedure TStubFsBackend.FindClose(Handle: THandle);
begin
  if Handle <> INVALID_HANDLE_VALUE then
  begin
    Inc(CloseCount);
    TStubCursor(Handle).Free;
  end;
end;

function TStubFsBackend.TryGetDirectoryIdentity(const DirPath: string;
  out IdentityKey: string): Boolean;
begin
  if FailIdentityDirs.ContainsKey(LowerCase(DirPath)) then
  begin
    IdentityKey := '';
    Result := False;
  end
  else
  begin
    IdentityKey := 'id:' + LowerCase(DirPath);
    Result := True;
  end;
end;

procedure TTestDeepBaseFsIndexContract.Test_FileId128_RoundTripCompareAndRejectInvalid;
var
  A, B, Parsed: TDbFileId128;
begin
  A := TDbFileId128.Create($0001000000001234, $FEDCBA9876543210);
  B := TDbFileId128.Create($0001000000001235, $FEDCBA9876543210);
  Assert.IsFalse(A.IsZero);
  Assert.IsTrue(TDbFileId128.Zero.IsZero);
  Assert.IsTrue(A.CompareTo(B) < 0);
  Assert.IsTrue(B.CompareTo(A) > 0);
  Assert.AreEqual(0, A.CompareTo(A));
  Assert.AreEqual('fedcba98765432100001000000001234', A.ToHex);
  Assert.IsTrue(TDbFileId128.TryParseHex(A.ToHex, Parsed));
  Assert.IsTrue(A.Equals(Parsed));
  Assert.IsFalse(TDbFileId128.TryParseHex('1234', Parsed));
  Assert.IsFalse(TDbFileId128.TryParseHex('zzzzba98765432100001000000001234', Parsed));
end;

procedure TTestDeepBaseFsIndexContract.Test_FrameCodec_ValidZeroOversizeAndTruncatedHeader;
var
  LObj, LDecoded: TJSONObject;
  LFrame, LPayload: TBytes;
  LHdr: array[0..3] of Byte;
  LLen: Cardinal;
  LErr: string;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('op', 'hello');
    LFrame := EncodeFrameJson(LObj);
  finally
    LObj.Free;
  end;
  Move(LFrame[0], LHdr[0], 4);
  Assert.IsTrue(TryDecodeFrameLength(LHdr, DB_FS_INDEX_MAX_FRAME_BYTES, LLen, LErr), LErr);
  Assert.AreEqual(Cardinal(Length(LFrame) - 4), LLen);
  SetLength(LPayload, LLen);
  Move(LFrame[4], LPayload[0], LLen);
  Assert.IsTrue(TryDecodeFrameJson(LPayload, LDecoded, LErr), LErr);
  try
    Assert.AreEqual('hello', LDecoded.GetValue<string>('op'));
  finally
    LDecoded.Free;
  end;

  // Zero-length frame rejected.
  LHdr[0] := 0; LHdr[1] := 0; LHdr[2] := 0; LHdr[3] := 0;
  Assert.IsFalse(TryDecodeFrameLength(LHdr, DB_FS_INDEX_MAX_FRAME_BYTES, LLen, LErr));

  // Oversize frame (> 256 KiB) rejected.
  LLen := DB_FS_INDEX_MAX_FRAME_BYTES + 1;
  LHdr[0] := Byte(LLen and $FF);
  LHdr[1] := Byte((LLen shr 8) and $FF);
  LHdr[2] := Byte((LLen shr 16) and $FF);
  LHdr[3] := Byte((LLen shr 24) and $FF);
  Assert.IsFalse(TryDecodeFrameLength(LHdr, DB_FS_INDEX_MAX_FRAME_BYTES, LLen, LErr));

  // Truncated header rejected.
  Assert.IsFalse(TryDecodeFrameLength([1, 2], DB_FS_INDEX_MAX_FRAME_BYTES, LLen, LErr));

  // Encode rejects oversize payload.
  SetLength(LPayload, DB_FS_INDEX_MAX_FRAME_BYTES + 1);
  FillChar(LPayload[0], Length(LPayload), Ord('a'));
  Assert.WillRaise(
    procedure
    begin
      EncodeFrameBytes(LPayload);
    end,
    EArgumentException);
end;

procedure TTestDeepBaseFsIndexContract.Test_StrictUtf8_RejectsOverlongSurrogatesAndTruncated;
begin
  Assert.IsTrue(IsValidStrictUtf8(TEncoding.UTF8.GetBytes('hello')));
  // Overlong 2-byte encoding of '/' ($C0 $AF).
  Assert.IsFalse(IsValidStrictUtf8([$C0, $AF]));
  // Encoded UTF-16 surrogate U+D800 ($ED $A0 $80).
  Assert.IsFalse(IsValidStrictUtf8([$ED, $A0, $80]));
  // Truncated 3-byte sequence.
  Assert.IsFalse(IsValidStrictUtf8([$E4, $B8]));
  // Codepoint > U+10FFFF ($F4 $90 $80 $80).
  Assert.IsFalse(IsValidStrictUtf8([$F4, $90, $80, $80]));
  // Valid 4-byte emoji U+1F600 ($F0 $9F $98 $80).
  Assert.IsTrue(IsValidStrictUtf8([$F0, $9F, $98, $80]));
end;

procedure TTestDeepBaseFsIndexContract.Test_LosslessUtf16B64_LoneSurrogateZeroCollision;
var
  S1, S2, LText, LB64A, LB64B, LDecoded: string;
  LEnc: TDbFsNameEncoding;
  LReasons: TDbFsCompletenessReasons;
begin
  S1 := 'a' + Char($D800) + 'b';
  S2 := 'a' + Char($D801) + 'b';
  Assert.IsTrue(HasLoneUtf16Surrogate(S1));
  Assert.IsFalse(HasLoneUtf16Surrogate('normal'));

  LReasons := [];
  Assert.IsTrue(EncodePathLossless(S1, True, LText, LB64A, LEnc, LReasons));
  Assert.AreEqual(neUtf16LeB64, LEnc);
  Assert.AreEqual('', LText);
  Assert.IsTrue(LReasons = []);

  Assert.IsTrue(EncodePathLossless(S2, True, LText, LB64B, LEnc, LReasons));
  Assert.AreNotEqual(LB64A, LB64B, 'Distinct lone surrogates must never collide');
  Assert.IsTrue(TryDecodeUtf16LeBase64(LB64A, LDecoded));
  Assert.AreEqual(S1, LDecoded);

  // Client lacking supports_utf16_b64 gets crNonUtf8Unsupported and safe_for_reconcile=false.
  LReasons := [];
  Assert.IsFalse(EncodePathLossless(S1, False, LText, LB64A, LEnc, LReasons));
  Assert.IsTrue(crNonUtf8Unsupported in LReasons);
  Assert.IsFalse(ComputeSafeForReconcile(True, True, True, LReasons));
end;

procedure TTestDeepBaseFsIndexContract.Test_SafeForReconcile_AndReasonMatrix;
begin
  Assert.IsTrue(ComputeSafeForReconcile(True, True, True, []));
  // crMetadataDirty / crBudgetTruncated do not block reconcile by themselves unless incomplete.
  Assert.IsTrue(ComputeSafeForReconcile(True, True, True, [crMetadataDirty]));
  // Any blocking reason forces False.
  Assert.IsFalse(ComputeSafeForReconcile(True, True, True, [crPartialIo]));
  Assert.IsFalse(ComputeSafeForReconcile(True, True, True, [crSkeletonOnly]));
  Assert.IsFalse(ComputeSafeForReconcile(True, True, True, [crAuthRetryExhausted]));
  Assert.IsFalse(ComputeSafeForReconcile(True, True, True, [crDirRetryExhausted]));
  Assert.IsFalse(ComputeSafeForReconcile(True, True, True, [crRingOverflow]));
  Assert.IsFalse(ComputeSafeForReconcile(True, True, True, [crCancelled]));
  Assert.IsFalse(ComputeSafeForReconcile(True, True, True, [crNonUtf8Unsupported]));
  Assert.IsFalse(ComputeSafeForReconcile(True, True, True, [crRootIdentityChanged]));
  Assert.IsFalse(ComputeSafeForReconcile(False, True, True, []));
  Assert.IsFalse(ComputeSafeForReconcile(True, False, True, []));
  Assert.IsFalse(ComputeSafeForReconcile(True, True, False, []));
end;

procedure TTestDeepBaseFsIndexContract.Test_CanFallbackToTier0_StrictAllowList;
begin
  Assert.IsTrue(CanFallbackToTier0(erServiceNotInstalled, True));
  Assert.IsTrue(CanFallbackToTier0(erServiceStopped, True));
  Assert.IsFalse(CanFallbackToTier0(erServiceNotInstalled, False));
  Assert.IsFalse(CanFallbackToTier0(erServiceStopped, False));
  // Fail-closed: security/transitioning/protocol errors NEVER fall back to Tier-0.
  Assert.IsFalse(CanFallbackToTier0(erAccessDenied, True));
  Assert.IsFalse(CanFallbackToTier0(erUntrustedServer, True));
  Assert.IsFalse(CanFallbackToTier0(erServiceTransitioning, True));
  Assert.IsFalse(CanFallbackToTier0(erVersionMismatch, True));
  Assert.IsFalse(CanFallbackToTier0(erProtocolError, True));
  Assert.IsFalse(CanFallbackToTier0(erTimeout, True));
end;

procedure TTestDeepBaseFsIndexContract.Test_CursorAndVolumeStatus_JsonRoundTrip64And128;
var
  C1, C2: TDbFsCursor;
  V1, V2: TDbFsVolumeStatus;
  Obj: TJSONObject;
begin
  C1.VolumeGuid := '\\?\Volume{11111111-2222-3333-4444-555555555555}\';
  C1.RootFileId := TDbFileId128.Create($000500000000ABCD, $0123456789ABCDEF);
  C1.ChangeLogEpochGuid := 'epoch-001';
  C1.Seq := High(UInt64) - 5;
  C1.CallerVisibilityContextId := 'ctx-a';
  C1.PolicyDigest := 'sha256:abc';
  Obj := C1.ToJsonObject;
  try
    Assert.IsTrue(TDbFsCursor.FromJsonObject(Obj, C2));
    Assert.AreEqual(C1.VolumeGuid, C2.VolumeGuid);
    Assert.IsTrue(C1.RootFileId.Equals(C2.RootFileId));
    Assert.AreEqual(C1.Seq, C2.Seq);
    Assert.AreEqual(C1.CallerVisibilityContextId, C2.CallerVisibilityContextId);
    Assert.AreEqual(C1.PolicyDigest, C2.PolicyDigest);
  finally
    Obj.Free;
  end;

  V1 := Default(TDbFsVolumeStatus);
  V1.VolumeGuid := C1.VolumeGuid;
  V1.DriveRoot := 'C:\';
  V1.VolumeSerial := High(UInt64);
  V1.State := vsHydratingMeta;
  V1.Generation := 42;
  V1.AppliedJournalId := 9999999999999;
  V1.AppliedUsn := 1234567890123;
  V1.ObjectCount := 1000000;
  V1.EdgeCount := 1000500;
  V1.FailedDirCount := 2;
  V1.HasDirtyMeta := True;
  Obj := V1.ToJsonObject;
  try
    Assert.IsTrue(TDbFsVolumeStatus.FromJsonObject(Obj, V2));
    Assert.AreEqual(V1.VolumeSerial, V2.VolumeSerial);
    Assert.AreEqual(V1.State, V2.State);
    Assert.AreEqual(V1.AppliedUsn, V2.AppliedUsn);
    Assert.AreEqual(V1.HasDirtyMeta, V2.HasDirtyMeta);
  finally
    Obj.Free;
  end;
end;

procedure TTestDeepBaseFsIndexContract.Test_FastScannerEx_SubdirFailureIsPartial;
var
  Stub: TStubFsBackend;
  Backend: IDbFsFindBackend;
  Summary: TDbScanSummary;
  D1, F1: TStubFindItem;
begin
  Stub := TStubFsBackend.Create;
  Backend := Stub;
  D1.Name := 'locked'; D1.Attrs := FILE_ATTRIBUTE_DIRECTORY; D1.Size := 0;
  F1.Name := 'ok.txt'; F1.Attrs := FILE_ATTRIBUTE_NORMAL; F1.Size := 10;
  Stub.AddDir('c:\root\*', [D1, F1]);

  Summary := ScanDirectoryWithBackendEx('C:\root', TDbScanOptions.Default, nil, nil, Backend, nil);
  Assert.AreEqual(scPartial, Summary.Completion);
  Assert.AreEqual(1, Summary.ErrorCount);
  Assert.AreEqual(Stub.OpenCount, Stub.CloseCount);
  // Without OnError, legacy ScanDirectory returns False on partial scan.
  Assert.IsFalse(ScanDirectoryWithBackend('C:\root', TDbScanOptions.Default, nil, nil, Backend));
end;

procedure TTestDeepBaseFsIndexContract.Test_FastScannerEx_FindNextErrorIsPartial;
var
  Stub: TStubFsBackend;
  Backend: IDbFsFindBackend;
  Summary: TDbScanSummary;
  F1, F2: TStubFindItem;
begin
  Stub := TStubFsBackend.Create;
  Backend := Stub;
  F1.Name := 'a.txt'; F1.Attrs := FILE_ATTRIBUTE_NORMAL; F1.Size := 1;
  F2.Name := 'b.txt'; F2.Attrs := FILE_ATTRIBUTE_NORMAL; F2.Size := 2;
  Stub.AddDir('c:\root\*', [F1, F2]);
  Stub.NextErrDirs.Add('c:\root\*', ERROR_IO_DEVICE);

  Summary := ScanDirectoryWithBackendEx('C:\root', TDbScanOptions.Default, nil, nil, Backend, nil);
  Assert.AreEqual(scPartial, Summary.Completion);
  Assert.AreEqual(1, Summary.ErrorCount);
  Assert.AreEqual(Cardinal(ERROR_IO_DEVICE), Summary.FirstErrorCode);
  Assert.AreEqual(Stub.OpenCount, Stub.CloseCount);
end;

procedure TTestDeepBaseFsIndexContract.Test_FastScannerEx_FollowIdentityFailureFailsClosed;
var
  Stub: TStubFsBackend;
  Backend: IDbFsFindBackend;
  Opts: TDbScanOptions;
  Summary: TDbScanSummary;
  D1, F1: TStubFindItem;
begin
  Stub := TStubFsBackend.Create;
  Backend := Stub;
  D1.Name := 'mystery'; D1.Attrs := FILE_ATTRIBUTE_DIRECTORY; D1.Size := 0;
  F1.Name := 'inside.txt'; F1.Attrs := FILE_ATTRIBUTE_NORMAL; F1.Size := 5;
  Stub.AddDir('c:\root\*', [D1]);
  Stub.AddDir('c:\root\mystery\*', [F1]);
  Stub.FailIdentityDirs.Add('c:\root\mystery', 1);

  Opts := TDbScanOptions.Default;
  Opts.FollowReparsePoints := True;
  Summary := ScanDirectoryWithBackendEx('C:\root', Opts, nil, nil, Backend, nil);
  Assert.AreEqual(scPartial, Summary.Completion);
  Assert.AreEqual(1, Summary.ErrorCount);
  Assert.IsFalse(Stub.EnteredDirs.Contains('c:\root\mystery\*'),
    'Must refuse recursion when directory identity cannot be verified');
  Assert.AreEqual(Stub.OpenCount, Stub.CloseCount);
end;

procedure TTestDeepBaseFsIndexContract.Test_FastScannerEx_BeforeEnterDirPrunesCleanly;
var
  Stub: TStubFsBackend;
  Backend: IDbFsFindBackend;
  Summary: TDbScanSummary;
  D1, D2: TStubFindItem;
begin
  Stub := TStubFsBackend.Create;
  Backend := Stub;
  D1.Name := 'pruned_dir'; D1.Attrs := FILE_ATTRIBUTE_DIRECTORY; D1.Size := 0;
  D2.Name := 'kept_dir'; D2.Attrs := FILE_ATTRIBUTE_DIRECTORY; D2.Size := 0;
  Stub.AddDir('c:\root\*', [D1, D2]);
  Stub.AddDir('c:\root\pruned_dir\*', []);
  Stub.AddDir('c:\root\kept_dir\*', []);

  Summary := ScanDirectoryWithBackendEx('C:\root', TDbScanOptions.Default, nil, nil, Backend,
    function(const ADir: string): Boolean
    begin
      Result := not SameText(ADir, 'C:\root\pruned_dir');
    end);
  Assert.AreEqual(1, Summary.PrunedDirCount);
  Assert.IsFalse(Stub.EnteredDirs.Contains('c:\root\pruned_dir\*'));
  Assert.IsTrue(Stub.EnteredDirs.Contains('c:\root\kept_dir\*'));
end;

procedure TTestDeepBaseFsIndexContract.Test_FastScannerEx_CancelAndRootFailure;
var
  Stub: TStubFsBackend;
  Backend: IDbFsFindBackend;
  Summary: TDbScanSummary;
  F1: TStubFindItem;
begin
  Stub := TStubFsBackend.Create;
  Backend := Stub;
  Summary := ScanDirectoryWithBackendEx('C:\missing', TDbScanOptions.Default, nil, nil, Backend, nil);
  Assert.AreEqual(scFailed, Summary.Completion);

  F1.Name := 'a.txt'; F1.Attrs := FILE_ATTRIBUTE_NORMAL; F1.Size := 1;
  Stub.AddDir('c:\root\*', [F1]);
  Summary := ScanDirectoryWithBackendEx('C:\root', TDbScanOptions.Default,
    function(const E: TDbScanEntry): Boolean
    begin
      Result := False;
    end, nil, Backend, nil);
  Assert.AreEqual(scCancelled, Summary.Completion);
  Assert.AreEqual(Stub.OpenCount, Stub.CloseCount);
end;

procedure TTestDeepBaseFsIndexContract.Test_Boundary_IndexContractPureRtlAndNoForbiddenFields;
var
  LPath, LText, LCode: string;
  I, Len: Integer;
  InBrace, InLineComment: Boolean;
begin
  LPath := ExtractFilePath(ParamStr(0));
  while (LPath <> '') and (not TFile.Exists(TPath.Combine(LPath, 'Core\DeepBase.FS.IndexContract.pas'))) do
    LPath := TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(LPath));
  Assert.IsTrue(LPath <> '', 'Could not locate repo root');
  LText := TFile.ReadAllText(TPath.Combine(LPath, 'Core\DeepBase.FS.IndexContract.pas'), TEncoding.UTF8);
  LCode := '';
  I := 1;
  Len := Length(LText);
  InBrace := False;
  InLineComment := False;
  while I <= Len do
  begin
    if InBrace then
    begin
      if LText[I] = '}' then
        InBrace := False;
    end
    else if InLineComment then
    begin
      if LText[I] = #10 then
      begin
        InLineComment := False;
        LCode := LCode + #10;
      end;
    end
    else if LText[I] = '{' then
      InBrace := True
    else if (LText[I] = '/') and (I + 1 <= Len) and (LText[I + 1] = '/') then
    begin
      InLineComment := True;
      Inc(I);
    end
    else
      LCode := LCode + LText[I];
    Inc(I);
  end;
  Assert.IsFalse(LCode.Contains('Winapi.'), 'IndexContract must not import Winapi.*');
  Assert.IsFalse(LCode.Contains('Vcl.'), 'IndexContract must not import Vcl.*');
  Assert.IsFalse(LCode.Contains('FMX.'), 'IndexContract must not import FMX.*');
  Assert.IsFalse(LCode.Contains('FireDAC'), 'IndexContract must not import FireDAC');
  Assert.IsFalse(LCode.Contains('TotalCount:'), 'V3.1 search must not expose global TotalCount');
  Assert.IsFalse(LCode.Contains('ReclaimableBytes:'), 'V1 stats must not expose ReclaimableBytes');
end;

end.

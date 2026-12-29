unit DeepBase.Sync.LanTransport;

{*******************************************************************************
  DeepBase.Sync.LanTransport - Folder Store & Private-LAN AES-256-GCM Transport
  Enforces fail-closed private-network host allowlist, CNG PBKDF2-SHA256 mutual
  HMAC-SHA256 handshake, per-frame AES-256-GCM with monotonic sequence AAD,
  and deterministic <500ms server shutdown. Zero Syncthing / Indy / UI deps.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  System.JSON,
  System.Hash,
  System.IOUtils,
  System.NetEncoding,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.Winsock2,
  {$ENDIF}
  DeepBase.Crypto.Platform,
  DeepBase.Crypto.Random,
  DeepBase.Crypto.AES,
  DeepBase.Sync.Types,
  DeepBase.Sync.StateStore,
  DeepBase.Sync.Engine;

const
  DB_SYNC_DIR_C2S = 1;
  DB_SYNC_DIR_S2C = 2;

type
  /// <summary>Content-addressed local/UNC directory transport.</summary>
  TDbSyncFolderTransport = class(TInterfacedObject, IDbSyncTransport)
  private type
    TChunkSourceRef = record
      RelPath: string;
      Offset: Int64;
      Size: Integer;
    end;
  private
    FRootDir: string;
    FChunksDir: string;
    FFileChunkIndex: TDictionary<string, TChunkSourceRef>;
    FLock: TCriticalSection;
    function ChunkFilePath(const ASha256Hex: string): string;
    function ResolveTargetPath(const ARelPath: string): string;
  public
    constructor Create(const ARootDir: string);
    destructor Destroy; override;

    function ListRemoteEntries: TArray<TDbSyncFileEntry>;
    function HasChunk(const ASha256Hex: string): Boolean;
    procedure PutChunk(const ASha256Hex: string; const AData: TBytes);
    function GetChunk(const ASha256Hex: string): TBytes;
    procedure CommitRemoteFile(const AEntry: TDbSyncFileEntry;
      const AOldRelPathToMove: string = '');
    function RenameRemoteFile(const AOldRelPath, ANewRelPath: string): Boolean;
    procedure DeleteRemoteFile(const ARelPath: string);

    property RootDir: string read FRootDir;
  end;

  {$IFDEF MSWINDOWS}
  /// <summary>Encrypted private-LAN TCP server backed by a TDbSyncFolderTransport.</summary>
  TDbSyncLanServer = class
  private
    FBindHost: string;
    FPort: Word;
    FSharedSecret: string;
    FTransport: IDbSyncTransport;
    FListenSock: TSocket;
    FStopFlag: Integer;
    FListenerThread: TThread;
    FClientThreads: TList<TThread>;
    FLock: TCriticalSection;
    procedure ListenLoop;
    procedure HandleClient(AClientSock: TSocket; const APeerIp: string);
    function DispatchRpc(const AReqJson: TJSONObject): TJSONObject;
  public
    constructor Create(const ABindHost: string; APort: Word;
      const ASharedSecret: string; const ABackingRootDir: string);
    destructor Destroy; override;

    procedure Start;
    procedure Stop;

    property BindHost: string read FBindHost;
    property Port: Word read FPort;
  end;

  /// <summary>Encrypted private-LAN TCP client implementing IDbSyncTransport.</summary>
  TDbSyncLanClient = class(TInterfacedObject, IDbSyncTransport)
  private
    FHost: string;
    FPort: Word;
    FSharedSecret: string;
    FSock: TSocket;
    FKeyC2S: TBytes;
    FKeyS2C: TBytes;
    FSendSeq: UInt64;
    FRecvSeq: UInt64;
    FConnected: Boolean;
    FLock: TCriticalSection;
    function SendRpc(AReq: TJSONObject): TJSONObject;
  public
    constructor Create(const AHost: string; APort: Word; const ASharedSecret: string);
    destructor Destroy; override;

    procedure Connect;
    procedure Disconnect;

    function ListRemoteEntries: TArray<TDbSyncFileEntry>;
    function HasChunk(const ASha256Hex: string): Boolean;
    procedure PutChunk(const ASha256Hex: string; const AData: TBytes);
    function GetChunk(const ASha256Hex: string): TBytes;
    procedure CommitRemoteFile(const AEntry: TDbSyncFileEntry;
      const AOldRelPathToMove: string = '');
    function RenameRemoteFile(const AOldRelPath, ANewRelPath: string): Boolean;
    procedure DeleteRemoteFile(const ARelPath: string);

    property Connected: Boolean read FConnected;
  end;
  {$ENDIF}

procedure DeriveSyncSessionKeys(const ASharedSecret: string;
  const AClientNonce, AServerNonce: TBytes;
  out AKeyC2S, AKeyS2C, AServerProof, AClientProof: TBytes);
function BuildSyncFrameNonce(ADirByte: Byte; ASeq: UInt64): TBytes;
function BuildSyncFrameAAD(ADirByte: Byte; ASeq: UInt64; APlainLen: Cardinal): TBytes;

implementation

procedure WriteUInt32BE(var ABuf: TBytes; AOffset: Integer; AVal: Cardinal);
begin
  ABuf[AOffset] := Byte((AVal shr 24) and $FF);
  ABuf[AOffset + 1] := Byte((AVal shr 16) and $FF);
  ABuf[AOffset + 2] := Byte((AVal shr 8) and $FF);
  ABuf[AOffset + 3] := Byte(AVal and $FF);
end;

function ReadUInt32BE(const ABuf: TBytes; AOffset: Integer): Cardinal;
begin
  Result := (Cardinal(ABuf[AOffset]) shl 24) or
            (Cardinal(ABuf[AOffset + 1]) shl 16) or
            (Cardinal(ABuf[AOffset + 2]) shl 8) or
            Cardinal(ABuf[AOffset + 3]);
end;

procedure WriteUInt64BE(var ABuf: TBytes; AOffset: Integer; AVal: UInt64);
begin
  WriteUInt32BE(ABuf, AOffset, Cardinal((AVal shr 32) and $FFFFFFFF));
  WriteUInt32BE(ABuf, AOffset + 4, Cardinal(AVal and $FFFFFFFF));
end;

function ReadUInt64BE(const ABuf: TBytes; AOffset: Integer): UInt64;
begin
  Result := (UInt64(ReadUInt32BE(ABuf, AOffset)) shl 32) or
            UInt64(ReadUInt32BE(ABuf, AOffset + 4));
end;

function ConcatBytes(const A, B: TBytes): TBytes;
begin
  SetLength(Result, Length(A) + Length(B));
  if Length(A) > 0 then Move(A[0], Result[0], Length(A));
  if Length(B) > 0 then Move(B[0], Result[Length(A)], Length(B));
end;

function HmacSha256Raw(const AKey, AData: TBytes): TBytes;
begin
  Result := THashSHA2.GetHMACAsBytes(AData, AKey, THashSHA2.TSHA2Version.SHA256);
end;

procedure DeriveSyncSessionKeys(const ASharedSecret: string;
  const AClientNonce, AServerNonce: TBytes;
  out AKeyC2S, AKeyS2C, AServerProof, AClientProof: TBytes);
var
  LSecretBytes, LSalt, LMaster, LLabelS, LLabelC: TBytes;
begin
  if ASharedSecret = '' then
    raise EDbSyncAuthException.Create('Sync shared secret must not be empty');
  LSecretBytes := TEncoding.UTF8.GetBytes(ASharedSecret);
  LSalt := ConcatBytes(AClientNonce, AServerNonce);
  try
    LMaster := CNG_PBKDF2_SHA256(LSecretBytes, LSalt, DB_SYNC_PBKDF2_ITERATIONS, 64);
    try
      AKeyC2S := Copy(LMaster, 0, 32);
      AKeyS2C := Copy(LMaster, 32, 32);
      LLabelS := TEncoding.UTF8.GetBytes('DBSYNC-S2C-v1');
      LLabelC := TEncoding.UTF8.GetBytes('DBSYNC-C2S-v1');
      AServerProof := HmacSha256Raw(AKeyS2C, ConcatBytes(LLabelS, LSalt));
      AClientProof := HmacSha256Raw(AKeyC2S, ConcatBytes(LLabelC, LSalt));
    finally
      if Length(LMaster) > 0 then FillChar(LMaster[0], Length(LMaster), 0);
    end;
  finally
    if Length(LSecretBytes) > 0 then FillChar(LSecretBytes[0], Length(LSecretBytes), 0);
  end;
end;

function BuildSyncFrameNonce(ADirByte: Byte; ASeq: UInt64): TBytes;
begin
  SetLength(Result, AES_GCM_NONCE_SIZE);
  FillChar(Result[0], AES_GCM_NONCE_SIZE, 0);
  Result[0] := ADirByte;
  WriteUInt64BE(Result, 4, ASeq);
end;

function BuildSyncFrameAAD(ADirByte: Byte; ASeq: UInt64; APlainLen: Cardinal): TBytes;
begin
  SetLength(Result, 13);
  Result[0] := ADirByte;
  WriteUInt64BE(Result, 1, ASeq);
  WriteUInt32BE(Result, 9, APlainLen);
end;

{ TDbSyncFolderTransport }

constructor TDbSyncFolderTransport.Create(const ARootDir: string);
begin
  inherited Create;
  FRootDir := IncludeTrailingPathDelimiter(TPath.GetFullPath(ARootDir));
  FChunksDir := TPath.Combine(FRootDir, DB_SYNC_CHUNK_DIRNAME);
  FFileChunkIndex := TDictionary<string, TChunkSourceRef>.Create;
  FLock := TCriticalSection.Create;
  if not TDirectory.Exists(FRootDir) then TDirectory.CreateDirectory(FRootDir);
  if not TDirectory.Exists(FChunksDir) then TDirectory.CreateDirectory(FChunksDir);
end;

destructor TDbSyncFolderTransport.Destroy;
begin
  FreeAndNil(FLock);
  FreeAndNil(FFileChunkIndex);
  inherited;
end;

function TDbSyncFolderTransport.ChunkFilePath(const ASha256Hex: string): string;
var
  LHex: string;
begin
  LHex := LowerCase(ASha256Hex);
  if not IsValidSha256Hex(LHex) then
    raise EDbSyncSecurityException.CreateFmt('Invalid chunk SHA-256 hex: "%s"', [ASha256Hex]);
  Result := TPath.Combine(TPath.Combine(FChunksDir, Copy(LHex, 1, 2)), LHex);
end;

function TDbSyncFolderTransport.ResolveTargetPath(const ARelPath: string): string;
var
  LNorm, LCand: string;
begin
  if not NormalizeSafeRelativeSyncPath(ARelPath, LNorm) then
    raise EDbSyncSecurityException.CreateFmt('Unsafe sync path rejected: "%s"', [ARelPath]);
  LCand := TPath.GetFullPath(TPath.Combine(FRootDir,
    StringReplace(LNorm, '/', PathDelim, [rfReplaceAll])));
  if not LCand.StartsWith(FRootDir, True) then
    raise EDbSyncSecurityException.CreateFmt('Sync path escapes folder root: "%s"', [ARelPath]);
  EnsureNoReparsePointUnderRoot(FRootDir, LCand);
  Result := LCand;
end;

function TDbSyncFolderTransport.ListRemoteEntries: TArray<TDbSyncFileEntry>;
var
  LEngine: TDbSyncEngine;
  I, J: Integer;
  LRef: TChunkSourceRef;
begin
  FLock.Enter;
  try
    LEngine := TDbSyncEngine.Create;
    try
      Result := LEngine.ScanDirectory(FRootDir, nil, nil);
    finally
      LEngine.Free;
    end;
    FFileChunkIndex.Clear;
    for I := 0 to High(Result) do
      for J := 0 to High(Result[I].Chunks) do
      begin
        LRef.RelPath := Result[I].RelPath;
        LRef.Offset := Result[I].Chunks[J].Offset;
        LRef.Size := Result[I].Chunks[J].Size;
        FFileChunkIndex.AddOrSetValue(LowerCase(Result[I].Chunks[J].Sha256Hex), LRef);
      end;
  finally
    FLock.Leave;
  end;
end;

function TDbSyncFolderTransport.HasChunk(const ASha256Hex: string): Boolean;
begin
  Result := TFile.Exists(ChunkFilePath(ASha256Hex));
end;

procedure TDbSyncFolderTransport.PutChunk(const ASha256Hex: string; const AData: TBytes);
var
  LSha, LPath: string;
  LHasher: THashSHA2;
begin
  LHasher := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(AData) > 0 then
    LHasher.Update(AData[0], Length(AData));
  LSha := LowerCase(LHasher.HashAsString);
  if not SameText(LSha, ASha256Hex) then
    raise EDbSyncSecurityException.Create('Chunk SHA-256 verification failed on PutChunk');
  LPath := ChunkFilePath(ASha256Hex);
  FLock.Enter;
  try
    if not TFile.Exists(LPath) then
      WriteBytesAtomicDurable(LPath, AData);
  finally
    FLock.Leave;
  end;
end;

function TDbSyncFolderTransport.GetChunk(const ASha256Hex: string): TBytes;
var
  LPath, LHex, LFilePath, LActual: string;
  LRef: TChunkSourceRef;
  LFound: Boolean;
  LHasher: THashSHA2;
begin
  LHex := LowerCase(ASha256Hex);
  LPath := ChunkFilePath(LHex);
  if TFile.Exists(LPath) then
    Exit(TFile.ReadAllBytes(LPath));

  FLock.Enter;
  try
    LFound := FFileChunkIndex.TryGetValue(LHex, LRef);
  finally
    FLock.Leave;
  end;
  if LFound then
  begin
    LFilePath := ResolveTargetPath(LRef.RelPath);
    if TFile.Exists(LFilePath) then
    begin
      Result := ReadFileChunkBytes(LFilePath, LRef.Offset, LRef.Size);
      LHasher := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
      if Length(Result) > 0 then
        LHasher.Update(Result[0], Length(Result));
      LActual := LowerCase(LHasher.HashAsString);
      if SameText(LActual, LHex) then
        Exit;
    end;
  end;
  raise EDbSyncException.CreateFmt('Chunk not found: %s', [ASha256Hex]);
end;

procedure TDbSyncFolderTransport.CommitRemoteFile(const AEntry: TDbSyncFileEntry;
  const AOldRelPathToMove: string);
var
  LFinalPath, LPartPath, LDir, LWholeSha: string;
  LStream: TFileStream;
  LWholeHash: THashSHA2;
  LChunk: TDbSyncChunkInfo;
  LData: TBytes;
  I: Integer;
  {$IFDEF MSWINDOWS}
  LMoveOk: Boolean;
  {$ENDIF}
begin
  if AOldRelPathToMove <> '' then
    if RenameRemoteFile(AOldRelPathToMove, AEntry.RelPath) then Exit;

  LFinalPath := ResolveTargetPath(AEntry.RelPath);
  LDir := TPath.GetDirectoryName(LFinalPath);
  FLock.Enter;
  try
    if (LDir <> '') and (not TDirectory.Exists(LDir)) then
      TDirectory.CreateDirectory(LDir);
    LPartPath := LFinalPath + '.' + NewSyncGuid8 + DB_SYNC_PART_SUFFIX;
    LWholeHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
    try
      LStream := TFileStream.Create(LPartPath, fmCreate or fmShareExclusive);
      try
        for I := 0 to High(AEntry.Chunks) do
        begin
          LChunk := AEntry.Chunks[I];
          LData := GetChunk(LChunk.Sha256Hex);
          if Length(LData) > 0 then
          begin
            LStream.WriteBuffer(LData[0], Length(LData));
            LWholeHash.Update(LData[0], Length(LData));
          end;
        end;
        LWholeSha := LowerCase(LWholeHash.HashAsString);
        if (AEntry.WholeSha256 <> '') and (not SameText(LWholeSha, AEntry.WholeSha256)) then
          raise EDbSyncSecurityException.Create('CommitRemoteFile whole SHA-256 mismatch');
        {$IFDEF MSWINDOWS}
        if not FlushFileBuffers(LStream.Handle) then
          RaiseLastOSError;
        {$ENDIF}
      finally
        LStream.Free;
      end;

      {$IFDEF MSWINDOWS}
      LMoveOk := MoveFileExW(PChar(LPartPath), PChar(LFinalPath),
        MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH);
      if not LMoveOk then RaiseLastOSError;
      {$ELSE}
      if TFile.Exists(LFinalPath) then TFile.Delete(LFinalPath);
      TFile.Move(LPartPath, LFinalPath);
      {$ENDIF}
      SetFileMtimeUtcMs(LFinalPath, AEntry.MtimeUtcMs);
    except
      if TFile.Exists(LPartPath) then
        try TFile.Delete(LPartPath); except end;
      raise;
    end;
  finally
    FLock.Leave;
  end;
end;

function TDbSyncFolderTransport.RenameRemoteFile(const AOldRelPath, ANewRelPath: string): Boolean;
var
  LOldFull, LNewFull, LDir: string;
begin
  LOldFull := ResolveTargetPath(AOldRelPath);
  LNewFull := ResolveTargetPath(ANewRelPath);
  FLock.Enter;
  try
    if not TFile.Exists(LOldFull) then Exit(False);
    LDir := TPath.GetDirectoryName(LNewFull);
    if (LDir <> '') and (not TDirectory.Exists(LDir)) then
      TDirectory.CreateDirectory(LDir);
    {$IFDEF MSWINDOWS}
    Result := MoveFileExW(PChar(LOldFull), PChar(LNewFull),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH);
    {$ELSE}
    if TFile.Exists(LNewFull) then TFile.Delete(LNewFull);
    TFile.Move(LOldFull, LNewFull);
    Result := True;
    {$ENDIF}
  finally
    FLock.Leave;
  end;
end;

procedure TDbSyncFolderTransport.DeleteRemoteFile(const ARelPath: string);
var
  LFull: string;
begin
  LFull := ResolveTargetPath(ARelPath);
  FLock.Enter;
  try
    if TFile.Exists(LFull) then
      TFile.Delete(LFull);
  finally
    FLock.Leave;
  end;
end;

{$IFDEF MSWINDOWS}
var
  GWsaInitLock: TCriticalSection = nil;
  GWsaReady: Boolean = False;

procedure EnsureWinsockStarted;
var
  LData: TWSAData;
begin
  if GWsaReady then Exit;
  GWsaInitLock.Enter;
  try
    if not GWsaReady then
    begin
      if WSAStartup($0202, LData) <> 0 then
        raise EDbSyncException.Create('WSAStartup failed');
      GWsaReady := True;
    end;
  finally
    GWsaInitLock.Leave;
  end;
end;

procedure SendAll(ASock: TSocket; const ABuf: TBytes);
var
  LSent, LTotal, LN: Integer;
begin
  LTotal := Length(ABuf);
  LSent := 0;
  while LSent < LTotal do
  begin
    LN := send(ASock, ABuf[LSent], LTotal - LSent, 0);
    if LN <= 0 then
      raise EDbSyncException.Create('Socket send failed or peer closed connection');
    Inc(LSent, LN);
  end;
end;

procedure RecvExact(ASock: TSocket; ACount: Integer; out ABuf: TBytes);
var
  LGot, LN: Integer;
begin
  SetLength(ABuf, ACount);
  LGot := 0;
  while LGot < ACount do
  begin
    LN := recv(ASock, ABuf[LGot], ACount - LGot, 0);
    if LN <= 0 then
      raise EDbSyncException.Create('Socket recv failed or peer closed connection');
    Inc(LGot, LN);
  end;
end;

procedure SendEncryptedFrame(ASock: TSocket; const AKey: TBytes;
  ADirByte: Byte; var ASeq: UInt64; const APlain: TBytes);
var
  LAAD, LWire, LHdr: TBytes;
  LAES: TAESCrypto;
begin
  if Cardinal(Length(APlain)) > DB_SYNC_MAX_FRAME_BYTES then
    raise EDbSyncSecurityException.Create('Frame plaintext exceeds safety limit');
  Inc(ASeq);
  LAAD := BuildSyncFrameAAD(ADirByte, ASeq, Cardinal(Length(APlain)));
  LAES := TAESCrypto.Create(aes256, aesGCM);
  try
    LAES.SetKey(AKey);
    // TAESCrypto(aesGCM) generates a fresh random 12-byte CNG nonce per call;
    // direction + monotonic sequence + plaintext length are bound via AAD.
    LWire := LAES.Encrypt(APlain, LAAD); // nonce(12) || ciphertext || tag(16)
  finally
    LAES.Free;
  end;
  SetLength(LHdr, 12);
  WriteUInt64BE(LHdr, 0, ASeq);
  WriteUInt32BE(LHdr, 8, Cardinal(Length(APlain)));
  SendAll(ASock, LHdr);
  SendAll(ASock, LWire);
end;

function RecvEncryptedFrame(ASock: TSocket; const AKey: TBytes;
  ADirByte: Byte; var AExpectedSeq: UInt64): TBytes;
var
  LHdr, LWire, LAAD: TBytes;
  LSeq: UInt64;
  LPlainLen: Cardinal;
  LAES: TAESCrypto;
begin
  RecvExact(ASock, 12, LHdr);
  LSeq := ReadUInt64BE(LHdr, 0);
  LPlainLen := ReadUInt32BE(LHdr, 8);
  Inc(AExpectedSeq);
  if LSeq <> AExpectedSeq then
    raise EDbSyncSecurityException.CreateFmt(
      'Frame sequence replay/reorder detected (expected %d, got %d)', [AExpectedSeq, LSeq]);
  if LPlainLen > DB_SYNC_MAX_FRAME_BYTES then
    raise EDbSyncSecurityException.Create('Frame length exceeds safety limit');

  RecvExact(ASock, AES_GCM_NONCE_SIZE + Integer(LPlainLen) + AES_GCM_TAG_SIZE, LWire);
  LAAD := BuildSyncFrameAAD(ADirByte, LSeq, LPlainLen);
  LAES := TAESCrypto.Create(aes256, aesGCM);
  try
    LAES.SetKey(AKey);
    try
      Result := LAES.Decrypt(LWire, LAAD);
    except
      on E: Exception do
        raise EDbSyncSecurityException.Create('AES-256-GCM frame authentication failed: ' + E.Message);
    end;
  finally
    LAES.Free;
  end;
end;

function PeerAddrToIPv4(const AAddr: TSockAddrIn): string;
begin
  Result := string(AnsiString(inet_ntoa(AAddr.sin_addr)));
end;

{ TDbSyncLanServer }

constructor TDbSyncLanServer.Create(const ABindHost: string; APort: Word;
  const ASharedSecret, ABackingRootDir: string);
begin
  inherited Create;
  if not IsAllowedPrivateSyncHost(ABindHost) then
    raise EDbSyncSecurityException.CreateFmt(
      'Refusing to bind sync server on non-private host: "%s"', [ABindHost]);
  if ASharedSecret = '' then
    raise EDbSyncAuthException.Create('Sync server shared secret must not be empty');
  FBindHost := ABindHost;
  FPort := APort;
  FSharedSecret := ASharedSecret;
  FTransport := TDbSyncFolderTransport.Create(ABackingRootDir);
  FListenSock := INVALID_SOCKET;
  FClientThreads := TList<TThread>.Create;
  FLock := TCriticalSection.Create;
end;

destructor TDbSyncLanServer.Destroy;
begin
  Stop;
  FreeAndNil(FLock);
  FreeAndNil(FClientThreads);
  FTransport := nil;
  inherited;
end;

procedure TDbSyncLanServer.Start;
var
  LAddr, LBound: TSockAddrIn;
  LBoundLen, LOpt: Integer;
  LIpAnsi: AnsiString;
  LHostStr: string;
begin
  EnsureWinsockStarted;
  TInterlocked.Exchange(FStopFlag, 0);

  FListenSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if FListenSock = INVALID_SOCKET then
    raise EDbSyncException.Create('Failed to create TCP listener socket');
  try
    LOpt := 1;
    setsockopt(FListenSock, SOL_SOCKET, SO_REUSEADDR, PAnsiChar(@LOpt), SizeOf(LOpt));
    FillChar(LAddr, SizeOf(LAddr), 0);
    LAddr.sin_family := AF_INET;
    LAddr.sin_port := htons(FPort);
    LHostStr := FBindHost;
    if SameText(LHostStr, 'localhost') then LHostStr := '127.0.0.1';
    LIpAnsi := AnsiString(LHostStr);
    LAddr.sin_addr.S_addr := inet_addr(PAnsiChar(LIpAnsi));
    if LAddr.sin_addr.S_addr = INADDR_NONE then
      raise EDbSyncSecurityException.CreateFmt('Unsupported bind address: "%s"', [FBindHost]);

    if bind(FListenSock, TSockAddr(LAddr), SizeOf(LAddr)) <> 0 then
      raise EDbSyncException.CreateFmt('bind failed with WSA error %d', [WSAGetLastError]);
    if listen(FListenSock, 16) <> 0 then
      raise EDbSyncException.CreateFmt('listen failed with WSA error %d', [WSAGetLastError]);

    LBoundLen := SizeOf(LBound);
    if getsockname(FListenSock, TSockAddr(LBound), LBoundLen) = 0 then
      FPort := ntohs(LBound.sin_port);

    FListenerThread := TThread.CreateAnonymousThread(ListenLoop);
    FListenerThread.FreeOnTerminate := False;
    FListenerThread.Start;
  except
    closesocket(FListenSock);
    FListenSock := INVALID_SOCKET;
    raise;
  end;
end;

procedure TDbSyncLanServer.Stop;
var
  LListSock: TSocket;
  LListener: TThread;
  LClients: TArray<TThread>;
  LT: TThread;
begin
  TInterlocked.Exchange(FStopFlag, 1);
  LListSock := FListenSock;
  FListenSock := INVALID_SOCKET;
  if LListSock <> INVALID_SOCKET then
    closesocket(LListSock);

  LListener := FListenerThread;
  FListenerThread := nil;
  if Assigned(LListener) then
  begin
    LListener.Terminate;
    LListener.WaitFor;
    LListener.Free;
  end;

  FLock.Enter;
  try
    LClients := FClientThreads.ToArray;
    FClientThreads.Clear;
  finally
    FLock.Leave;
  end;
  for LT in LClients do
  begin
    LT.Terminate;
    LT.WaitFor;
    LT.Free;
  end;
end;

procedure TDbSyncLanServer.ListenLoop;
var
  LReadSet: TFDSet;
  LTimeout: TTimeVal;
  LPeerAddr: TSockAddrIn;
  LPeerLen: Integer;
  LClientSock: TSocket;
  LPeerIp: string;
  LWorker: TThread;
  LRet: Integer;
begin
  while TInterlocked.CompareExchange(FStopFlag, 0, 0) = 0 do
  begin
    if FListenSock = INVALID_SOCKET then Break;
    FD_ZERO(LReadSet);
    _FD_SET(FListenSock, LReadSet);
    LTimeout.tv_sec := 0;
    LTimeout.tv_usec := 50000; // 50 ms responsive shutdown
    LRet := select(0, @LReadSet, nil, nil, @LTimeout);
    if LRet <= 0 then
    begin
      if LRet = SOCKET_ERROR then Break;
      Continue;
    end;
    LPeerLen := SizeOf(LPeerAddr);
    LClientSock := accept(FListenSock, @LPeerAddr, @LPeerLen);
    if LClientSock = INVALID_SOCKET then
      Continue;

    LPeerIp := PeerAddrToIPv4(LPeerAddr);
    if not IsAllowedPrivateSyncHost(LPeerIp) then
    begin
      closesocket(LClientSock);
      Continue;
    end;

    LWorker := TThread.CreateAnonymousThread(
      procedure
      begin
        HandleClient(LClientSock, LPeerIp);
      end);
    LWorker.FreeOnTerminate := False;
    FLock.Enter;
    try
      FClientThreads.Add(LWorker);
    finally
      FLock.Leave;
    end;
    LWorker.Start;
  end;
end;

function TDbSyncLanServer.DispatchRpc(const AReqJson: TJSONObject): TJSONObject;
var
  LCmd, LSha, LRel, LOldRel, LDataB64: string;
  LData: TBytes;
  LEntry: TDbSyncFileEntry;
  LObj: TJSONObject;
begin
  Result := TJSONObject.Create;
  try
    LCmd := AReqJson.GetValue<string>('cmd', '');
    if LCmd = 'list' then
    begin
      Result.AddPair('ok', TJSONBool.Create(True));
      Result.AddPair('entries', SyncEntriesArrayToJson(FTransport.ListRemoteEntries));
    end
    else if LCmd = 'has_chunk' then
    begin
      LSha := AReqJson.GetValue<string>('sha256', '');
      Result.AddPair('ok', TJSONBool.Create(True));
      Result.AddPair('exists', TJSONBool.Create(FTransport.HasChunk(LSha)));
    end
    else if LCmd = 'put_chunk' then
    begin
      LSha := AReqJson.GetValue<string>('sha256', '');
      LDataB64 := AReqJson.GetValue<string>('data', '');
      if LDataB64 <> '' then
        LData := TNetEncoding.Base64.DecodeStringToBytes(LDataB64)
      else
        SetLength(LData, 0);
      FTransport.PutChunk(LSha, LData);
      Result.AddPair('ok', TJSONBool.Create(True));
    end
    else if LCmd = 'get_chunk' then
    begin
      LSha := AReqJson.GetValue<string>('sha256', '');
      LData := FTransport.GetChunk(LSha);
      Result.AddPair('ok', TJSONBool.Create(True));
      Result.AddPair('data', TNetEncoding.Base64.EncodeBytesToString(LData));
    end
    else if LCmd = 'commit' then
    begin
      LObj := AReqJson.GetValue<TJSONObject>('entry');
      LEntry := TDbSyncFileEntry.FromJsonObject(LObj);
      LOldRel := AReqJson.GetValue<string>('oldRelPath', '');
      FTransport.CommitRemoteFile(LEntry, LOldRel);
      Result.AddPair('ok', TJSONBool.Create(True));
    end
    else if LCmd = 'rename' then
    begin
      LOldRel := AReqJson.GetValue<string>('oldRelPath', '');
      LRel := AReqJson.GetValue<string>('newRelPath', '');
      Result.AddPair('ok', TJSONBool.Create(True));
      Result.AddPair('renamed', TJSONBool.Create(FTransport.RenameRemoteFile(LOldRel, LRel)));
    end
    else if LCmd = 'delete' then
    begin
      LRel := AReqJson.GetValue<string>('relPath', '');
      FTransport.DeleteRemoteFile(LRel);
      Result.AddPair('ok', TJSONBool.Create(True));
    end
    else
    begin
      Result.AddPair('ok', TJSONBool.Create(False));
      Result.AddPair('error', 'Unknown command: ' + LCmd);
    end;
  except
    on E: Exception do
    begin
      Result.Free;
      Result := TJSONObject.Create;
      Result.AddPair('ok', TJSONBool.Create(False));
      Result.AddPair('error', E.Message);
    end;
  end;
end;

procedure TDbSyncLanServer.HandleClient(AClientSock: TSocket; const APeerIp: string);
var
  LHdr, LClientNonce, LServerNonce, LKeyC2S, LKeyS2C: TBytes;
  LSvrProof, LExpectedCliProof, LCliProof, LRespHdr, LReqBytes, LRespBytes: TBytes;
  LRecvSeq, LSendSeq: UInt64;
  LReqJson, LRespJson: TJSONObject;
  LTimeoutMs: Cardinal;
  LReadSet: TFDSet;
  LTimeout: TTimeVal;
  LRet: Integer;
begin
  try
    LTimeoutMs := 5000;
    setsockopt(AClientSock, SOL_SOCKET, SO_RCVTIMEO, PAnsiChar(@LTimeoutMs), SizeOf(LTimeoutMs));
    setsockopt(AClientSock, SOL_SOCKET, SO_SNDTIMEO, PAnsiChar(@LTimeoutMs), SizeOf(LTimeoutMs));

    // Handshake step 1: magic(4) + ver(1) + clientNonce(32)
    RecvExact(AClientSock, 37, LHdr);
    if (LHdr[0] <> DB_SYNC_PROTO_MAGIC[0]) or (LHdr[1] <> DB_SYNC_PROTO_MAGIC[1]) or
       (LHdr[2] <> DB_SYNC_PROTO_MAGIC[2]) or (LHdr[3] <> DB_SYNC_PROTO_MAGIC[3]) or
       (LHdr[4] <> DB_SYNC_PROTO_VERSION) then
      Exit;
    LClientNonce := Copy(LHdr, 5, 32);
    LServerNonce := CryptoRandomBytes(32);
    DeriveSyncSessionKeys(FSharedSecret, LClientNonce, LServerNonce,
      LKeyC2S, LKeyS2C, LSvrProof, LExpectedCliProof);

    // Handshake step 2: magic(4) + ver(1) + serverNonce(32) + serverProof(32)
    SetLength(LRespHdr, 69);
    Move(DB_SYNC_PROTO_MAGIC[0], LRespHdr[0], 4);
    LRespHdr[4] := DB_SYNC_PROTO_VERSION;
    Move(LServerNonce[0], LRespHdr[5], 32);
    Move(LSvrProof[0], LRespHdr[37], 32);
    SendAll(AClientSock, LRespHdr);

    // Handshake step 3: clientProof(32) verified in constant time.
    RecvExact(AClientSock, 32, LCliProof);
    if not ConstantTimeBytesEqual(LCliProof, LExpectedCliProof) then
      Exit;

    LRecvSeq := 0;
    LSendSeq := 0;
    while TInterlocked.CompareExchange(FStopFlag, 0, 0) = 0 do
    begin
      FD_ZERO(LReadSet);
      _FD_SET(AClientSock, LReadSet);
      LTimeout.tv_sec := 0;
      LTimeout.tv_usec := 50000;
      LRet := select(0, @LReadSet, nil, nil, @LTimeout);
      if LRet = 0 then Continue;
      if LRet < 0 then Break;
      LReqBytes := RecvEncryptedFrame(AClientSock, LKeyC2S, DB_SYNC_DIR_C2S, LRecvSeq);
      LReqJson := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LReqBytes)) as TJSONObject;
      if LReqJson = nil then Break;
      try
        LRespJson := DispatchRpc(LReqJson);
        try
          LRespBytes := TEncoding.UTF8.GetBytes(LRespJson.ToJSON);
        finally
          LRespJson.Free;
        end;
      finally
        LReqJson.Free;
      end;
      SendEncryptedFrame(AClientSock, LKeyS2C, DB_SYNC_DIR_S2C, LSendSeq, LRespBytes);
    end;
  except
    // Fail-closed: close connection on any auth/crypto/protocol error.
  end;
  if Length(LKeyC2S) > 0 then FillChar(LKeyC2S[0], Length(LKeyC2S), 0);
  if Length(LKeyS2C) > 0 then FillChar(LKeyS2C[0], Length(LKeyS2C), 0);
  closesocket(AClientSock);
end;

{ TDbSyncLanClient }

constructor TDbSyncLanClient.Create(const AHost: string; APort: Word;
  const ASharedSecret: string);
begin
  inherited Create;
  // Fail-closed before socket creation!
  if not IsAllowedPrivateSyncHost(AHost) then
    raise EDbSyncSecurityException.CreateFmt(
      'Refusing to connect sync client to non-private host: "%s"', [AHost]);
  if ASharedSecret = '' then
    raise EDbSyncAuthException.Create('Sync client shared secret must not be empty');
  FHost := AHost;
  FPort := APort;
  FSharedSecret := ASharedSecret;
  FSock := INVALID_SOCKET;
  FLock := TCriticalSection.Create;
end;

destructor TDbSyncLanClient.Destroy;
begin
  Disconnect;
  FreeAndNil(FLock);
  inherited;
end;

procedure TDbSyncLanClient.Connect;
var
  LAddr: TSockAddrIn;
  LIpAnsi: AnsiString;
  LHostStr: string;
  LClientNonce, LServerNonce, LExpectedSvrProof, LClientProof, LPkt, LResp: TBytes;
  LTimeoutMs: Cardinal;
begin
  EnsureWinsockStarted;
  Disconnect;
  if not IsAllowedPrivateSyncHost(FHost) then
    raise EDbSyncSecurityException.Create('Non-private sync host rejected');

  FSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if FSock = INVALID_SOCKET then
    raise EDbSyncException.Create('Failed to create TCP client socket');
  try
    LTimeoutMs := 5000;
    setsockopt(FSock, SOL_SOCKET, SO_RCVTIMEO, PAnsiChar(@LTimeoutMs), SizeOf(LTimeoutMs));
    setsockopt(FSock, SOL_SOCKET, SO_SNDTIMEO, PAnsiChar(@LTimeoutMs), SizeOf(LTimeoutMs));

    FillChar(LAddr, SizeOf(LAddr), 0);
    LAddr.sin_family := AF_INET;
    LAddr.sin_port := htons(FPort);
    LHostStr := FHost;
    if SameText(LHostStr, 'localhost') then LHostStr := '127.0.0.1';
    LIpAnsi := AnsiString(LHostStr);
    LAddr.sin_addr.S_addr := inet_addr(PAnsiChar(LIpAnsi));
    if LAddr.sin_addr.S_addr = INADDR_NONE then
      raise EDbSyncSecurityException.CreateFmt('Unsupported connect address: "%s"', [FHost]);

    if Winapi.Winsock2.connect(FSock, TSockAddr(LAddr), SizeOf(LAddr)) <> 0 then
      raise EDbSyncException.CreateFmt('connect failed with WSA error %d', [WSAGetLastError]);

    LClientNonce := CryptoRandomBytes(32);
    SetLength(LPkt, 37);
    Move(DB_SYNC_PROTO_MAGIC[0], LPkt[0], 4);
    LPkt[4] := DB_SYNC_PROTO_VERSION;
    Move(LClientNonce[0], LPkt[5], 32);
    SendAll(FSock, LPkt);

    RecvExact(FSock, 69, LResp);
    if (LResp[0] <> DB_SYNC_PROTO_MAGIC[0]) or (LResp[1] <> DB_SYNC_PROTO_MAGIC[1]) or
       (LResp[2] <> DB_SYNC_PROTO_MAGIC[2]) or (LResp[3] <> DB_SYNC_PROTO_MAGIC[3]) or
       (LResp[4] <> DB_SYNC_PROTO_VERSION) then
      raise EDbSyncAuthException.Create('Invalid sync server handshake header');
    LServerNonce := Copy(LResp, 5, 32);
    DeriveSyncSessionKeys(FSharedSecret, LClientNonce, LServerNonce,
      FKeyC2S, FKeyS2C, LExpectedSvrProof, LClientProof);
    if not ConstantTimeBytesEqual(Copy(LResp, 37, 32), LExpectedSvrProof) then
      raise EDbSyncAuthException.Create('Server mutual HMAC authentication failed');

    SendAll(FSock, LClientProof);
    FSendSeq := 0;
    FRecvSeq := 0;
    FConnected := True;
  except
    Disconnect;
    raise;
  end;
end;

procedure TDbSyncLanClient.Disconnect;
begin
  FConnected := False;
  if FSock <> INVALID_SOCKET then
  begin
    closesocket(FSock);
    FSock := INVALID_SOCKET;
  end;
  if Length(FKeyC2S) > 0 then
  begin
    FillChar(FKeyC2S[0], Length(FKeyC2S), 0);
    SetLength(FKeyC2S, 0);
  end;
  if Length(FKeyS2C) > 0 then
  begin
    FillChar(FKeyS2C[0], Length(FKeyS2C), 0);
    SetLength(FKeyS2C, 0);
  end;
end;

function TDbSyncLanClient.SendRpc(AReq: TJSONObject): TJSONObject;
var
  LReqBytes, LRespBytes: TBytes;
begin
  FLock.Enter;
  try
    if not FConnected then Connect;
    LReqBytes := TEncoding.UTF8.GetBytes(AReq.ToJSON);
    SendEncryptedFrame(FSock, FKeyC2S, DB_SYNC_DIR_C2S, FSendSeq, LReqBytes);
    LRespBytes := RecvEncryptedFrame(FSock, FKeyS2C, DB_SYNC_DIR_S2C, FRecvSeq);
    Result := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LRespBytes)) as TJSONObject;
    if Result = nil then
      raise EDbSyncException.Create('Invalid JSON response from sync server');
    if not Result.GetValue<Boolean>('ok', False) then
    begin
      var LErr := Result.GetValue<string>('error', 'unknown');
      Result.Free;
      raise EDbSyncException.Create('Sync RPC failed: ' + LErr);
    end;
  finally
    FLock.Leave;
  end;
end;

function TDbSyncLanClient.ListRemoteEntries: TArray<TDbSyncFileEntry>;
var
  LReq, LResp: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('cmd', 'list');
    LResp := SendRpc(LReq);
    try
      Result := SyncEntriesArrayFromJson(LResp.GetValue<TJSONArray>('entries'));
    finally
      LResp.Free;
    end;
  finally
    LReq.Free;
  end;
end;

function TDbSyncLanClient.HasChunk(const ASha256Hex: string): Boolean;
var
  LReq, LResp: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('cmd', 'has_chunk');
    LReq.AddPair('sha256', LowerCase(ASha256Hex));
    LResp := SendRpc(LReq);
    try
      Result := LResp.GetValue<Boolean>('exists', False);
    finally
      LResp.Free;
    end;
  finally
    LReq.Free;
  end;
end;

procedure TDbSyncLanClient.PutChunk(const ASha256Hex: string; const AData: TBytes);
var
  LReq, LResp: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('cmd', 'put_chunk');
    LReq.AddPair('sha256', LowerCase(ASha256Hex));
    LReq.AddPair('data', TNetEncoding.Base64.EncodeBytesToString(AData));
    LResp := SendRpc(LReq);
    LResp.Free;
  finally
    LReq.Free;
  end;
end;

function TDbSyncLanClient.GetChunk(const ASha256Hex: string): TBytes;
var
  LReq, LResp: TJSONObject;
  LB64: string;
begin
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('cmd', 'get_chunk');
    LReq.AddPair('sha256', LowerCase(ASha256Hex));
    LResp := SendRpc(LReq);
    try
      LB64 := LResp.GetValue<string>('data', '');
      if LB64 <> '' then
        Result := TNetEncoding.Base64.DecodeStringToBytes(LB64)
      else
        SetLength(Result, 0);
    finally
      LResp.Free;
    end;
  finally
    LReq.Free;
  end;
end;

procedure TDbSyncLanClient.CommitRemoteFile(const AEntry: TDbSyncFileEntry;
  const AOldRelPathToMove: string);
var
  LReq, LResp: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('cmd', 'commit');
    LReq.AddPair('entry', AEntry.ToJsonObject);
    LReq.AddPair('oldRelPath', AOldRelPathToMove);
    LResp := SendRpc(LReq);
    LResp.Free;
  finally
    LReq.Free;
  end;
end;

function TDbSyncLanClient.RenameRemoteFile(const AOldRelPath, ANewRelPath: string): Boolean;
var
  LReq, LResp: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('cmd', 'rename');
    LReq.AddPair('oldRelPath', AOldRelPath);
    LReq.AddPair('newRelPath', ANewRelPath);
    LResp := SendRpc(LReq);
    try
      Result := LResp.GetValue<Boolean>('renamed', False);
    finally
      LResp.Free;
    end;
  finally
    LReq.Free;
  end;
end;

procedure TDbSyncLanClient.DeleteRemoteFile(const ARelPath: string);
var
  LReq, LResp: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('cmd', 'delete');
    LReq.AddPair('relPath', ARelPath);
    LResp := SendRpc(LReq);
    LResp.Free;
  finally
    LReq.Free;
  end;
end;

initialization
  GWsaInitLock := TCriticalSection.Create;

finalization
  if GWsaReady then
  begin
    WSACleanup;
    GWsaReady := False;
  end;
  FreeAndNil(GWsaInitLock);
{$ENDIF}

end.

unit DeepBase.Sync.WanTypes;

{*******************************************************************************
  DeepBase.Sync.WanTypes - Pure-RTL WAN v3.1 Contracts, Interfaces & Policy
  Zero Winapi.*, Vcl.*, FMX.*, FireDAC*, or Data.* dependency.

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.Sync.Types.pas:IDbSyncTransport / IsAllowedPrivateSyncHost。
  2. 不复用理由：现有契约仅覆盖私网/IPv4 串行同步，WAN v3.1 需要独立的 DBW3/DRL3 常量、
     IDbSecretBuffer、IDbSyncByteStream 与双栈公网候选地址策略，且不能改动既有局域网白名单语义。
  3. 落位：新路径是 DeepBase/AGENTS.md Layout 清单中的 Core（Core/DeepBase.Sync.WanTypes.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  DeepBase.Sync.Types;

const
  DBW3_MAGIC: array[0..3] of Byte = ($44, $42, $57, $33);   // 'DBW3'
  DBW3_PROTO_VERSION = 3;
  DBW3_HEADER_LEN = 24;
  DBW3_TAG_LEN = 16;
  DBW3_NONCE_LEN = 12;
  DBW3_NONCE_PREFIX_LEN = 4;
  DBW3_MAX_CIPHER_LEN = 2101248;  // 2 MiB + 4 KiB
  DBW3_REKEY_SOFT_SEQ = UInt64($80000000); // 2^31 clean reconnect rotation (G-05)
  DBW3_REKEY_HARD_SEQ = UInt64($FFFFFFFF);
  DBW3_FLAG_PADDED = $01;

  DRL3_MAGIC: array[0..3] of Byte = ($44, $52, $4C, $33);   // 'DRL3'
  DRL3_HEADER_LEN = 16;                                     // G-04
  DRL3_MAX_DATA_LEN = 65536;                                // 64 KiB single cap (G-04)

  DBCF_MAGIC: array[0..3] of Byte = ($44, $42, $43, $46);   // 'DBCF'
  DBCF_SIGN_PART_LEN = 92;
  DBCF_FRAME_LEN = 156;

  DB_WAN_KNOCK_LEN = 44;                                    // Tag8 + Salt16 + Mac20
  DB_WAN_KNOCK_TAG_LEN = 8;
  DB_WAN_KNOCK_SALT_LEN = 16;
  DB_WAN_KNOCK_MAC_LEN = 20;
  DB_WAN_KNOCK_TIMEOUT_MS = 500;
  DB_WAN_ROTATE_WINDOW_SEC = 600;                           // 10 min bucket
  DB_WAN_PAIR_ROLE_HOST = 1;
  DB_WAN_PAIR_ROLE_JOINER = 2;
  DB_WAN_MAX_CANDIDATES = 8;
  DB_WAN_MAX_PEERS = 256;
  DB_WAN_DEFAULT_WINDOW_BYTES = 8 * 1024 * 1024;            // 8 MiB
  DB_WAN_MAX_MANIFEST_PAGE_BYTES = 131072;                  // 128 KiB
  DB_WAN_MAX_QUERY_HASHES = 1024;                           // <= 32 KiB req -> <= 128 B bitmap
  DB_WAN_SMALL_FILE_THRESHOLD = 131072;                     // 128 KiB
  DB_WAN_SMALL_PACK_MAX_FILES = 256;
  DB_WAN_SMALL_PACK_MAX_BYTES = 2 * 1024 * 1024;            // 2 MiB
  DB_WAN_LARGE_FILE_THRESHOLD = 64 * 1024 * 1024;           // 64 MiB
  DB_WAN_LARGE_CHUNK_SIZE = 2 * 1024 * 1024;                // 2 MiB
  DB_WAN_SERVER_TIME_MIN = Int64(1700000000);
  DB_WAN_SERVER_TIME_MAX = Int64(4102444800);
  DB_WAN_CLOCK_WARN_SKEW_SEC = Int64(300);
  DB_WAN_DSWAN3_PREFIX = 'DSWAN3:';
  DB_WAN_DSK3_PREFIX = 'DSK3:';
  DB_WAN_DSWAN3_TTL_SEC = 600;
  DB_WAN_DSK3_TTL_SEC = 300;
  DB_WAN_PENDING_ACK_TIMEOUT_SEC = 180;
  DB_WAN_MAX_GENERATIONS_PER_RUN = 3;
  DB_WAN_HOT_FILE_COOLOFF_MS = 10000;
  DB_WAN_DELTA_LOG_FILENAME = '.dbsync.delta.v3.log';
  DB_WAN_HEAD_FILENAME = '.dbsync.head.v3.json';
  DB_WAN_CKPT_V3_FILENAME = '.dbsync.ckpt.v3.json';
  DB_WAN_PACK_JOURNAL_FILENAME = '.dbsync.packjournal.v3.json';
  DB_WAN_DELTA_MAGIC: array[0..3] of Byte = ($44, $4C, $44, $33); // 'DLD3'
  DB_WAN_DBV3_MAGIC: array[0..3] of Byte = ($44, $42, $56, $33);  // 'DBV3'
  DB_WAN_DBV3_PBKDF2_ITERS = 210000;

  // DBW3 FrameType (G-05 removes in-band ftRekeyRequest)
  DBW3_FT_HELLO = $01;
  DBW3_FT_HELLO_ACK = $02;
  DBW3_FT_PAIR_CONFIRM = $03;
  DBW3_FT_PAIR_COMMIT_ACK = $04;
  DBW3_FT_GET_MANIFEST_HEAD = $10;
  DBW3_FT_GET_MANIFEST_DELTA = $11;
  DBW3_FT_GET_MANIFEST_PAGE = $12;
  DBW3_FT_QUERY_CHUNKS_PRESENCE = $13;
  DBW3_FT_CHUNK_DATA = $14;
  DBW3_FT_SMALL_FILE_PACK = $15;
  DBW3_FT_PACK_ACK = $16;
  DBW3_FT_COMMIT_FILE_IF_MATCH = $17;
  DBW3_FT_ABORT_FILE_UPLOAD = $18;
  DBW3_FT_KEEP_ALIVE = $19;
  DBW3_FT_CANCEL = $1A;
  DBW3_FT_RPC_RESPONSE = $20;
  DBW3_FT_CLOSE_FINAL = $FF;

  // DRL3 RelayOp
  DRL3_OP_BIND_HOST = $01;
  DRL3_OP_BIND_JOINER = $02;
  DRL3_OP_BIND_READY = $03;
  DRL3_OP_DATA = $04;
  DRL3_OP_PING = $05;
  DRL3_OP_PONG = $06;
  DRL3_OP_PEER_HALF_CLOSE = $07;
  DRL3_OP_ERROR_CLOSE = $08;

  // CloseFinal reasons
  DBW3_CLOSE_NORMAL = 0;
  DBW3_CLOSE_KEY_ROTATION = 1;
  DBW3_CLOSE_USER_CANCEL = 2;
  DBW3_CLOSE_PAIR_ABORT = 3;

type
  EDbWanException = class(EDbSyncException);
  EDbWanCryptoException = class(EDbWanException);
  EDbWanProtocolException = class(EDbWanException);
  EDbWanTruncatedStreamError = class(EDbWanProtocolException);
  EDbWanAuthException = class(EDbWanException);
  EDbWanPathSecurityException = class(EDbSyncSecurityException);

  TBytes16 = array[0..15] of Byte;
  TBytes20 = array[0..19] of Byte;
  TBytes32 = array[0..31] of Byte;
  TBytes64 = array[0..63] of Byte;
  TBytes65 = array[0..64] of Byte;

  TDbWanPairingState = (
    wpsIdle,
    wpsOfferActive,
    wpsTransportConnected,
    wpsHandshakeAuthenticated,
    wpsSasDisplayed,
    wpsWaitPeerConfirm,
    wpsWaitLocalConfirm,
    wpsBothConfirmed,
    wpsCommitted,
    wpsAbortedZeroized
  );

  TDbWanPeerTrustState = (
    ptsPendingAck,
    ptsActive,
    ptsRevoked
  );

  TDbWanReachabilityLevel = (
    wrlDirectPrivate,
    wrlDirectPublic,
    wrlRelayFallback,
    wrlUnreachable
  );

  TDbWanTransportKind = (
    tkDirectTcp,
    tkRelay
  );

  TDbWanPackFileStatus = (
    pfsCommitted,
    pfsAlreadyCommittedIdempotent,
    pfsLockedRetryable,
    pfsQuarantinedOrAccessDenied,
    pfsConflict,
    pfsPathCollision
  );

  TDbWanCommitResult = (
    wcrCommitted,
    wcrAlreadyMatched,
    wcrConflict,
    wcrTargetChanged,
    wcrStaleTombstoneBlocked,
    wcrTargetLocked,
    wcrAccessDenied,
    wcrPathRejected
  );

  TDbWanTombstoneOp = (
    topUpsert,
    topDelete,
    topRenameFrom
  );

  TDbWanCandidate = record
    Host: string;
    Port: Word;
    IsIPv6: Boolean;
    IsPrivateOrVpn: Boolean;
    Priority: Integer;
    function ToEndpointText: string;
  end;

  TDbWanRelayBinding = record
    RelayHostLower: string;
    RelaySpkiSha256: TBytes32;
    RelaySessionId: TBytes16;
    HostBindNonce: TBytes16;
    JoinerBindNonce: TBytes16;
  end;

  TDbWanDbw3Header = record
    Version: Byte;
    FrameType: Byte;
    Flags: Byte;
    Reserved: Byte;
    FrameSeq: UInt64;
    RequestId: Cardinal;
    CipherPayloadLen: Cardinal;
  end;

  TDbWanDrl3Header = record
    RelayOp: Byte;
    Flags: Byte;
    Reserved: Word;
    OuterSeq: Cardinal;
    PayloadLen: Cardinal;
  end;

  TDbWanConfirmFrame = record
    ProtoVer: Byte;
    SenderRole: Byte;
    ExplicitUserConfirmed: Byte;
    Reserved: Byte;
    PairSessionId: TBytes16;
    SenderDeviceId: TBytes16;
    SenderConfirmNonce: TBytes16;
    ConfirmCounter: Cardinal;
    TranscriptHash: TBytes32;
    SignatureP1363: TBytes64;
  end;

  TDbWanKnockPacket = record
    RoutingTag: UInt64;
    RandomSalt: TBytes16;
    KnockMac: TBytes20;
  end;

  TDbWanUriOffer = record
    Version: Byte;
    PairSessionId: TBytes16;
    OneTimePairSecret: TBytes32;
    HostPubFp128: TBytes16;
    ExpiresAtUtcSec: Int64;
    Candidates: TArray<TDbWanCandidate>;
  end;

  TDbWanDsk3Key = record
    OfferId: TBytes16;
    ClaimSecret: TBytes16;
  end;

  TDbWanManifestHead = record
    GenerationId: UInt64;
    MinRetainedGen: UInt64;
    EntryCount: Integer;
    TotalBytes: Int64;
    ChunkSize: Integer;
    WholeManifestHash: string;
  end;

  TDbWanDeltaRecord = record
    GenId: UInt64;
    PrevGenId: UInt64;
    Op: TDbWanTombstoneOp;
    RelPath: string;
    RenamedToPath: string;
    DeletedFromWholeSha256: string;
    Entry: TDbSyncFileEntry;
  end;

  TDbWanPackFileResult = record
    Index: Integer;
    RelPath: string;
    Status: TDbWanPackFileStatus;
    Detail: string;
  end;

  TDbWanUploadSyncReport = record
    GenerationsExecuted: Integer;
    FilesCommitted: Integer;
    FilesAlreadyMatched: Integer;
    FilesAbortedInFlight: Integer;
    FilesDeferredHot: Integer;
    DeferredHotRelPaths: TArray<string>;
    ConflictedRelPaths: TArray<string>;
  end;

  /// <summary>Exclusive unmanaged zeroizing buffer; intentionally exposes no ToBytes alias.</summary>
  IDbSecretBuffer = interface
    ['{7B4D20C8-91F3-4E6A-B512-0E8A4C73D91F}']
    function GetDataPtr: PByte;
    function GetSize: Integer;
    function GetIsLockedInRam: Boolean;
    procedure Zeroize;
    property DataPtr: PByte read GetDataPtr;
    property Size: Integer read GetSize;
    property IsLockedInRam: Boolean read GetIsLockedInRam;
  end;

  /// <summary>Unified ordered byte stream abstraction for dual-stack TCP and DRL3 relay.</summary>
  IDbSyncByteStream = interface
    ['{C391F4B2-6A1E-4D87-9F05-2B6E8C14A7D2}']
    procedure ReadExact(var ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure WriteAll(const ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure CloseStream;
    function GetPeerEndpointDesc: string;
    function GetTransportKind: TDbWanTransportKind;
    function GetRelayBinding: TDbWanRelayBinding;
    property PeerEndpointDesc: string read GetPeerEndpointDesc;
    property TransportKind: TDbWanTransportKind read GetTransportKind;
    property RelayBinding: TDbWanRelayBinding read GetRelayBinding;
  end;

  TDbWanCandidatePolicy = class
  private
    class function ParseStrictIPv4(const AText: string; out ABytes: array of Byte): Boolean; static;
    class function ParseIPv616(const AText: string; out ABytes: array of Byte): Boolean; static;
    class function ClassifyLiteral(const AHost: string; out AIsIPv6, AIsPrivate: Boolean;
      out APriority: Integer): Boolean; static;
  public
    class function IsAllowedWanHost(const AHost: string): Boolean; static;
    class function NormalizeAndFilter(const ACandidates: TArray<TDbWanCandidate>;
      AMaxCount: Integer = DB_WAN_MAX_CANDIDATES): TArray<TDbWanCandidate>; static;
  end;

implementation

uses
  System.Math;

{ TDbWanCandidate }

function TDbWanCandidate.ToEndpointText: string;
begin
  if IsIPv6 then
    Result := '[' + Trim(Host) + ']:' + IntToStr(Port)
  else
    Result := Trim(Host) + ':' + IntToStr(Port);
end;

{ TDbWanCandidatePolicy }

class function TDbWanCandidatePolicy.ParseStrictIPv4(const AText: string;
  out ABytes: array of Byte): Boolean;
var
  LParts: TArray<string>;
  I, J, LVal: Integer;
  LP: string;
begin
  Result := False;
  if Length(ABytes) < 4 then Exit;
  LParts := AText.Split(['.']);
  if Length(LParts) <> 4 then Exit;
  for I := 0 to 3 do
  begin
    LP := LParts[I];
    if (LP = '') or (Length(LP) > 3) then Exit;
    if (Length(LP) > 1) and (LP[1] = '0') then Exit;
    for J := 1 to Length(LP) do
      if not CharInSet(LP[J], ['0'..'9']) then Exit;
    if (not TryStrToInt(LP, LVal)) or (LVal < 0) or (LVal > 255) then Exit;
    ABytes[I] := Byte(LVal);
  end;
  Result := True;
end;

class function TDbWanCandidatePolicy.ParseIPv616(const AText: string;
  out ABytes: array of Byte): Boolean;
var
  LWork, LLeft, LRight: string;
  LHalves, LLParts, LRParts: TArray<string>;
  LWords: array[0..7] of Word;
  I, LCountL, LCountR, LVal: Integer;
  LV4: array[0..3] of Byte;
  LIdx: Integer;

  function ParseHextet(const S: string; out W: Word): Boolean;
  var
    K: Integer;
  begin
    W := 0;
    if (S = '') or (Length(S) > 4) then Exit(False);
    for K := 1 to Length(S) do
      if not CharInSet(S[K], ['0'..'9', 'a'..'f', 'A'..'F']) then Exit(False);
    Result := TryStrToInt('$' + S, LVal) and (LVal >= 0) and (LVal <= $FFFF);
    if Result then W := Word(LVal);
  end;

begin
  Result := False;
  if Length(ABytes) < 16 then Exit;
  FillChar(LWords, SizeOf(LWords), 0);
  LWork := AText;
  if not LWork.Contains(':') then Exit;
  if LWork.Contains('::') then
  begin
    if Pos('::', Copy(LWork, Pos('::', LWork) + 2, MaxInt)) > 0 then Exit;
    LHalves := LWork.Split(['::']);
    if Length(LHalves) <> 2 then Exit;
    LLeft := LHalves[0];
    LRight := LHalves[1];
  end
  else
  begin
    LLeft := LWork;
    LRight := '';
  end;

  LCountL := 0;
  if LLeft <> '' then
  begin
    LLParts := LLeft.Split([':']);
    for I := 0 to High(LLParts) do
    begin
      if LCountL >= 8 then Exit;
      if not ParseHextet(LLParts[I], LWords[LCountL]) then Exit;
      Inc(LCountL);
    end;
  end;

  LCountR := 0;
  if LRight <> '' then
  begin
    LRParts := LRight.Split([':']);
    if LRParts[High(LRParts)].Contains('.') then
    begin
      if not ParseStrictIPv4(LRParts[High(LRParts)], LV4) then Exit;
      if LCountL + Length(LRParts) + 1 > 8 then Exit;
      LIdx := 6;
      for I := High(LRParts) - 1 downto 0 do
      begin
        Dec(LIdx);
        if LIdx < LCountL then Exit;
        if not ParseHextet(LRParts[I], LWords[LIdx]) then Exit;
      end;
      LWords[6] := (Word(LV4[0]) shl 8) or LV4[1];
      LWords[7] := (Word(LV4[2]) shl 8) or LV4[3];
      LCountR := 2 + Length(LRParts) - 1;
      if LCountL + LCountR > 8 then Exit;
    end
    else
    begin
      LCountR := Length(LRParts);
      if LCountL + LCountR > 8 then Exit;
      for I := 0 to LCountR - 1 do
        if not ParseHextet(LRParts[I], LWords[8 - LCountR + I]) then Exit;
    end;
  end;

  if (not LWork.Contains('::')) and (LCountL <> 8) then Exit;
  for I := 0 to 7 do
  begin
    ABytes[I * 2] := Byte(LWords[I] shr 8);
    ABytes[I * 2 + 1] := Byte(LWords[I] and $FF);
  end;
  Result := True;
end;

class function TDbWanCandidatePolicy.ClassifyLiteral(const AHost: string;
  out AIsIPv6, AIsPrivate: Boolean; out APriority: Integer): Boolean;
var
  LHost: string;
  LV4: array[0..3] of Byte;
  LV6: array[0..15] of Byte;
  LAllZero, LIsLoopV6, LIsV4Mapped: Boolean;
  I: Integer;
begin
  Result := False;
  AIsIPv6 := False;
  AIsPrivate := False;
  APriority := 999;
  LHost := LowerCase(Trim(AHost));
  if (LHost = '') or (Length(LHost) > 128) then Exit;
  if LHost.StartsWith('[') and LHost.EndsWith(']') then
    LHost := Copy(LHost, 2, Length(LHost) - 2);
  if Pos('%', LHost) > 0 then Exit; // strip/reject zone-scoped literals for WAN exchange

  if ParseStrictIPv4(LHost, LV4) then
  begin
    if LV4[0] = 0 then Exit;                                      // 0.0.0.0/8
    if (LV4[0] >= 224) then Exit;                                 // multicast + reserved + broadcast
    if (LV4[0] = 127) then begin AIsPrivate := True; APriority := 10; Exit(True); end;
    if (LV4[0] = 10) or ((LV4[0] = 172) and (LV4[1] >= 16) and (LV4[1] <= 31)) or
       ((LV4[0] = 192) and (LV4[1] = 168)) then
    begin AIsPrivate := True; APriority := 20; Exit(True); end;
    if (LV4[0] = 100) and (LV4[1] >= 64) and (LV4[1] <= 127) then // CGNAT / VPN
    begin AIsPrivate := True; APriority := 25; Exit(True); end;
    if (LV4[0] = 169) and (LV4[1] = 254) then Exit;               // link-local non-routable
    if (LV4[0] = 192) and (LV4[1] = 0) and (LV4[2] = 0) then Exit;
    if (LV4[0] = 198) and ((LV4[1] = 18) or (LV4[1] = 19)) then Exit;
    APriority := 50;
    Exit(True);
  end;

  if ParseIPv616(LHost, LV6) then
  begin
    AIsIPv6 := True;
    LAllZero := True;
    for I := 0 to 15 do if LV6[I] <> 0 then LAllZero := False;
    if LAllZero then Exit;                                        // ::
    if LV6[0] = $FF then Exit;                                    // multicast ff00::/8
    if (LV6[0] = $FE) and ((LV6[1] and $C0) = $80) then Exit;     // link-local fe80::/10

    LIsLoopV6 := True;
    for I := 0 to 14 do if LV6[I] <> 0 then LIsLoopV6 := False;
    if LIsLoopV6 and (LV6[15] = 1) then
    begin AIsPrivate := True; APriority := 11; Exit(True); end;

    LIsV4Mapped := True;
    for I := 0 to 9 do if LV6[I] <> 0 then LIsV4Mapped := False;
    if LIsV4Mapped and (LV6[10] = $FF) and (LV6[11] = $FF) then
      Exit; // reject IPv4-mapped IPv6 ambiguity in candidate list

    if (LV6[0] and $FE) = $FC then                                // fc00::/7 ULA
    begin AIsPrivate := True; APriority := 22; Exit(True); end;
    if (LV6[0] and $E0) = $20 then                                // 2000::/3 global unicast
    begin
      if (LV6[0] = $20) and (LV6[1] = $01) and (LV6[2] = $0D) and (LV6[3] = $B8) then
        Exit; // RFC 3849 doc range
      APriority := 40;
      Exit(True);
    end;
    Exit(False);
  end;
  Result := False;
end;

class function TDbWanCandidatePolicy.IsAllowedWanHost(const AHost: string): Boolean;
var
  LIsV6, LIsPriv: Boolean;
  LPrio: Integer;
begin
  Result := ClassifyLiteral(AHost, LIsV6, LIsPriv, LPrio);
end;

class function TDbWanCandidatePolicy.NormalizeAndFilter(
  const ACandidates: TArray<TDbWanCandidate>;
  AMaxCount: Integer): TArray<TDbWanCandidate>;
var
  LCap, I, J, LPrio: Integer;
  LIsV6, LIsPriv, LDup: Boolean;
  LCand, LTemp: TDbWanCandidate;
  LKey: string;
  LSeen: TStringList;
  LCount: Integer;
begin
  SetLength(Result, 0);
  LCap := Min(Max(AMaxCount, 0), DB_WAN_MAX_CANDIDATES);
  if (LCap = 0) or (Length(ACandidates) = 0) then Exit;
  LSeen := TStringList.Create;
  try
    LSeen.CaseSensitive := False;
    LCount := 0;
    SetLength(Result, Length(ACandidates));
    for I := 0 to High(ACandidates) do
    begin
      LCand := ACandidates[I];
      if LCand.Port = 0 then Continue;
      LCand.Host := LowerCase(Trim(LCand.Host));
      if LCand.Host.StartsWith('[') and LCand.Host.EndsWith(']') then
        LCand.Host := Copy(LCand.Host, 2, Length(LCand.Host) - 2);
      if not ClassifyLiteral(LCand.Host, LIsV6, LIsPriv, LPrio) then Continue;
      LCand.IsIPv6 := LIsV6;
      LCand.IsPrivateOrVpn := LIsPriv;
      LCand.Priority := LPrio;
      LKey := LCand.ToEndpointText;
      LDup := LSeen.IndexOf(LKey) >= 0;
      if LDup then Continue;
      LSeen.Add(LKey);
      Result[LCount] := LCand;
      Inc(LCount);
    end;
    SetLength(Result, LCount);
    for I := 0 to LCount - 2 do
      for J := I + 1 to LCount - 1 do
        if (Result[J].Priority < Result[I].Priority) or
           ((Result[J].Priority = Result[I].Priority) and
            (CompareText(Result[J].ToEndpointText, Result[I].ToEndpointText) < 0)) then
        begin
          LTemp := Result[I];
          Result[I] := Result[J];
          Result[J] := LTemp;
        end;
    if LCount > LCap then
      SetLength(Result, LCap);
  finally
    LSeen.Free;
  end;
end;

end.

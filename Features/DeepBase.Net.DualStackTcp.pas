unit DeepBase.Net.DualStackTcp;

{*******************************************************************************
  DeepBase.Net.DualStackTcp - Dual-Stack IPv4/IPv6 Byte Stream, Happy-Eyeballs
  Connector & O(1) Dual-Source Pre-Auth Knock Listener

  Gate 0:
  1. 复用检查：现有最近邻是 Features/DeepBase.Sync.LanTransport.pas（仅 AF_INET/私网）。
  2. 不复用理由：LanTransport 仅支持 IPv4 且串行 SendRpc 无多路流接口与 O(1) 敲门防探测；
     本单元提供双栈 IDbSyncByteStream、Happy-Eyeballs 与首次配对/轮换双源 O(1) 敲门监听。
  3. 落位：新路径是 DeepBase/AGENTS.md Layout 清单中的 Features（Features/DeepBase.Net.DualStackTcp.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  DeepBase.Sync.WanTypes;

type
  TDbKnockTargetKind = (
    ktPairingSession,
    ktPairedPeer
  );

  TDbKnockMatchInfo = record
    Kind: TDbKnockTargetKind;
    PairSessionId: TBytes16;
    PeerDeviceId: TBytes16;
    PeerEndpointDesc: string;
    MatchedBucketW: Int64;
  end;

  TDbWanKnockPeerEntry = record
    PeerDeviceId: TBytes16;
    PairSecret: IDbSecretBuffer;
  end;

  TDbAuthorizedStreamProc = reference to procedure(
    const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo);

  /// <summary>Dual-stack TCP stream implementing IDbSyncByteStream with strict deadlines.</summary>
  TDbDualStackTcpStream = class(TInterfacedObject, IDbSyncByteStream)
  private
    FSock: NativeUInt;
    FEndpointDesc: string;
    FLock: TCriticalSection;
    procedure CloseUnlocked;
  public
    constructor Create(ASock: NativeUInt; const AEndpointDesc: string);
    destructor Destroy; override;
    procedure ReadExact(var ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure WriteAll(const ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure CloseStream;
    function GetPeerEndpointDesc: string;
    function GetTransportKind: TDbWanTransportKind;
    function GetRelayBinding: TDbWanRelayBinding;
  end;

  TDbKnockRouteEntry = record
    Kind: TDbKnockTargetKind;
    RoutingTag: UInt64;
    KnockMacKey: IDbSecretBuffer;
    PairSessionId: TBytes16;
    PeerDeviceId: TBytes16;
    BucketW: Int64;
    ExpiresUtcSec: Int64;
  end;

  /// <summary>O(1) RoutingTag hash-table pre-auth knock listener with dummy-HMAC anti-oracle.</summary>
  TDbWanKnockListener = class
  private
    FBindHost: string;
    FPort: Word;
    FListenSock: NativeUInt;
    FStopFlag: Integer;
    FListenerThread: TThread;
    FWorkerLock: TCriticalSection;
    FWorkerThreads: TList<TThread>;
    FRouteLock: TCriticalSection;
    FRouteTable: TDictionary<UInt64, TArray<TDbKnockRouteEntry>>;
    FPairEntries: TList<TDbKnockRouteEntry>;
    FPeerEntries: TList<TDbKnockRouteEntry>;
    FReplayLock: TCriticalSection;
    FReplayQueue: TQueue<string>;
    FReplaySet: TDictionary<string, Byte>;
    FRateLock: TCriticalSection;
    FSourceWindowHits: TDictionary<string, Int64>;
    FDummyKey: IDbSecretBuffer;
    FPendingKnocks: Integer;
    FOnAuthorized: TDbAuthorizedStreamProc;
    procedure AddRouteUnlocked(const AEntry: TDbKnockRouteEntry);
    procedure RebuildTableUnlocked;
    function CheckAndRecordReplay(ARoutingTag: UInt64; const ASalt: TBytes16): Boolean;
    function CheckSourceRate(const ASourcePrefix: string): Boolean;
    function VerifyKnockPacket(const APkt: TDbWanKnockPacket; AUtcNow: Int64;
      out AMatch: TDbKnockMatchInfo): Boolean;
    function SpawnKnockWorker(AClientSock: NativeUInt;
      const APeerDesc, APrefix: string): TThread;
    procedure AcceptLoop;
    procedure HandleIncomingSocket(AClientSock: NativeUInt; const APeerDesc, ASrcPrefix: string);
  public
    constructor Create(const ABindHost: string; APort: Word;
      const AOnAuthorized: TDbAuthorizedStreamProc);
    destructor Destroy; override;

    procedure Start;
    procedure Stop;

    procedure RegisterPairingKnock(const APairSessionId: TBytes16;
      const APairKnockBaseKey: IDbSecretBuffer; AExpiresUtcSec: Int64);
    procedure UnregisterPairingKnock(const APairSessionId: TBytes16);
    procedure RefreshPairedPeerRoutes(const AListenerDevId: TBytes16;
      const APeers: TArray<TDbWanKnockPeerEntry>; AUtcLocal, AUtcHint: Int64);
    function ActiveRouteCount: Integer;
    function TestLookupKnock(const AKnockBytes44: TBytes; AUtcNow: Int64;
      out AMatch: TDbKnockMatchInfo): Boolean;

    property Port: Word read FPort;
    property BindHost: string read FBindHost;
  end;

function DerivePairingKnockMaterial(const APairSessionId: TBytes16;
  const APairKnockBaseKey: IDbSecretBuffer; out ARoutingTag: UInt64;
  out AMacKey: IDbSecretBuffer): Boolean;
function DerivePeerKnockMaterial(const AListenerDevId: TBytes16;
  const APairSecret: IDbSecretBuffer; ABucketW: Int64; out ARoutingTag: UInt64;
  out AMacKey: IDbSecretBuffer): Boolean;
function BuildKnockPacketBytes(ARoutingTag: UInt64;
  const AMacKey: IDbSecretBuffer): TBytes;

function ConnectDualStackTcp(const AHost: string; APort: Word;
  ATimeoutMs: Integer): IDbSyncByteStream;
function ConnectHappyEyeballsWithKnock(const ACandidates: TArray<TDbWanCandidate>;
  ARoutingTag: UInt64; const AMacKey: IDbSecretBuffer;
  out ASelectedEndpoint: string; AStaggerMs: Integer = 250;
  APerCandidateTimeoutMs: Integer = 4000): IDbSyncByteStream;
function FormatDualStackSockAddrForTest(const AStorageBytes: TBytes;
  out APrefixKey: string): string;

implementation

uses
  Winapi.Windows,
  Winapi.Winsock2,
  System.DateUtils,
  DeepBase.Crypto.Random,
  DeepBase.Crypto.SecureBuffer,
  DeepBase.Crypto.CNGEcc,
  DeepBase.Sync.WanCodec;

const
  INVALID_SOCK_CONST = NativeUInt(INVALID_SOCKET);
  AF_INET6_CONST = 23;
  AF_UNSPEC_CONST = 0;
  IPPROTO_IPV6_CONST = 41;
  IPV6_V6ONLY_CONST = 27;
  AI_PASSIVE_CONST = 1;
  MAX_PENDING_KNOCKS = 32;
  MAX_REPLAY_ENTRIES = 4096;
  MAX_BUCKET_CHAIN = 2;

type
  TWanAddrInfoA = record
    ai_flags: Integer;
    ai_family: Integer;
    ai_socktype: Integer;
    ai_protocol: Integer;
    ai_addrlen: NativeUInt;
    ai_canonname: PAnsiChar;
    ai_addr: PSockAddr;
    ai_next: Pointer;
  end;
  PWanAddrInfoA = ^TWanAddrInfoA;

  TWanSockAddrStorage = array[0..127] of Byte;

function ws2_getaddrinfo(pNodeName, pServiceName: PAnsiChar;
  pHints: PWanAddrInfoA; out ppResult: PWanAddrInfoA): Integer; stdcall;
  external 'ws2_32.dll' name 'getaddrinfo';
procedure ws2_freeaddrinfo(pAddrInfo: PWanAddrInfoA); stdcall;
  external 'ws2_32.dll' name 'freeaddrinfo';
function ws2_inet_ntop(Family: Integer; pAddr: Pointer;
  pStringBuf: PAnsiChar; StringBufSize: NativeUInt): PAnsiChar; stdcall;
  external 'ws2_32.dll' name 'inet_ntop';

var
  GWsaLock: TCriticalSection;
  GWsaReady: Boolean = False;

procedure EnsureWsaReady;
var
  LData: TWSAData;
begin
  if GWsaReady then Exit;
  GWsaLock.Acquire;
  try
    if not GWsaReady then
    begin
      if WSAStartup($0202, LData) <> 0 then
        raise EDbWanProtocolException.Create('WSAStartup failed');
      GWsaReady := True;
    end;
  finally
    GWsaLock.Release;
  end;
end;

function CurrentUtcUnixSec: Int64;
begin
  Result := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True);
end;

function FormatSockAddr(const AStorage: TWanSockAddrStorage;
  out APrefixKey: string): string;
var
  LFamily: Word;
  LBuf: array[0..63] of AnsiChar;
  LRes: PAnsiChar;
  LP: PByte;
  LStr: string;
begin
  FillChar(LBuf, SizeOf(LBuf), 0);
  LFamily := PWord(@AStorage[0])^;
  if LFamily = AF_INET then
  begin
    LRes := ws2_inet_ntop(AF_INET, @AStorage[4], @LBuf[0], SizeOf(LBuf));
    if LRes <> nil then LStr := string(AnsiString(LRes)) else LStr := '0.0.0.0';
    APrefixKey := LStr;
    Result := LStr + ':' + IntToStr(ntohs(PWord(@AStorage[2])^));
  end
  else if LFamily = AF_INET6_CONST then
  begin
    LP := @AStorage[8];
    // Extract IPv4-mapped IPv6 (::ffff:a.b.c.d) so each IPv4 client gets its own bucket
    if (LP[0] = 0) and (LP[1] = 0) and (LP[2] = 0) and (LP[3] = 0) and
       (LP[4] = 0) and (LP[5] = 0) and (LP[6] = 0) and (LP[7] = 0) and
       (LP[8] = 0) and (LP[9] = 0) and (LP[10] = $FF) and (LP[11] = $FF) then
    begin
      LRes := ws2_inet_ntop(AF_INET, LP + 12, @LBuf[0], SizeOf(LBuf));
      if LRes <> nil then LStr := string(AnsiString(LRes)) else LStr := '0.0.0.0';
      APrefixKey := LStr;
      Result := LStr + ':' + IntToStr(ntohs(PWord(@AStorage[2])^));
    end
    else
    begin
      LRes := ws2_inet_ntop(AF_INET6_CONST, LP, @LBuf[0], SizeOf(LBuf));
      if LRes <> nil then LStr := string(AnsiString(LRes)) else LStr := '::';
      APrefixKey := BytesToHexLower(LP, 8); // IPv6 /64 prefix rate-limit key
      Result := '[' + LStr + ']:' + IntToStr(ntohs(PWord(@AStorage[2])^));
    end;
  end
  else
  begin
    APrefixKey := 'unknown';
    Result := 'unknown';
  end;
end;

function FormatDualStackSockAddrForTest(const AStorageBytes: TBytes;
  out APrefixKey: string): string;
var
  LStorage: TWanSockAddrStorage;
  LCopy: Integer;
begin
  FillChar(LStorage, SizeOf(LStorage), 0);
  LCopy := Length(AStorageBytes);
  if LCopy > SizeOf(LStorage) then LCopy := SizeOf(LStorage);
  if LCopy > 0 then Move(AStorageBytes[0], LStorage[0], LCopy);
  Result := FormatSockAddr(LStorage, APrefixKey);
end;

procedure SetSocketNonBlocking(ASock: NativeUInt; ANonBlock: Boolean);
var
  LMode: u_long;
begin
  if ANonBlock then LMode := 1 else LMode := 0;
  ioctlsocket(TSocket(ASock), Longint(FIONBIO), LMode);
end;

function WaitSocketReady(ASock: NativeUInt; AForWrite: Boolean; ATimeoutMs: Integer): Boolean;
var
  LSet: TFDSet;
  LTime: TTimeVal;
  LRc: Integer;
begin
  FD_ZERO(LSet);
  _FD_SET(TSocket(ASock), LSet);
  LTime.tv_sec := ATimeoutMs div 1000;
  LTime.tv_usec := (ATimeoutMs mod 1000) * 1000;
  if AForWrite then
    LRc := select(0, nil, @LSet, nil, @LTime)
  else
    LRc := select(0, @LSet, nil, nil, @LTime);
  Result := LRc > 0;
end;

function DerivePairingKnockMaterial(const APairSessionId: TBytes16;
  const APairKnockBaseKey: IDbSecretBuffer; out ARoutingTag: UInt64;
  out AMacKey: IDbSecretBuffer): Boolean;
var
  LTagIn, LKeyIn: TBytes;
  LTagMac, LKeyMac: TBytes32;
begin
  Result := False;
  ARoutingTag := 0;
  AMacKey := nil;
  if (APairKnockBaseKey = nil) or (APairKnockBaseKey.Size < 32) then Exit;
  LTagIn := TEncoding.ASCII.GetBytes('DBSYNC-PAIR-TAG-V3');
  SetLength(LTagIn, Length(LTagIn) + 16);
  Move(APairSessionId[0], LTagIn[Length(LTagIn) - 16], 16);
  LTagMac := CngHmacSha256(APairKnockBaseKey.DataPtr, APairKnockBaseKey.Size,
    @LTagIn[0], Length(LTagIn));
  ARoutingTag := ReadUInt64BE(TBytes.Create(LTagMac[0], LTagMac[1], LTagMac[2], LTagMac[3],
    LTagMac[4], LTagMac[5], LTagMac[6], LTagMac[7]), 0);

  LKeyIn := TEncoding.ASCII.GetBytes('DBSYNC-PAIR-KNOCK-KEY-V3');
  SetLength(LKeyIn, Length(LKeyIn) + 16);
  Move(APairSessionId[0], LKeyIn[Length(LKeyIn) - 16], 16);
  LKeyMac := CngHmacSha256(APairKnockBaseKey.DataPtr, APairKnockBaseKey.Size,
    @LKeyIn[0], Length(LKeyIn));
  try
    AMacKey := CreateSecretBufferCopy(@LKeyMac[0], 32);
    Result := True;
  finally
    SecureZeroRawMemory(@LKeyMac[0], SizeOf(LKeyMac));
  end;
end;

function DerivePeerKnockMaterial(const AListenerDevId: TBytes16;
  const APairSecret: IDbSecretBuffer; ABucketW: Int64; out ARoutingTag: UInt64;
  out AMacKey: IDbSecretBuffer): Boolean;
var
  LWinIn, LTagLbl, LMacLbl: TBytes;
  LWinKey, LTagMac, LKeyMac: TBytes32;
begin
  Result := False;
  ARoutingTag := 0;
  AMacKey := nil;
  if (APairSecret = nil) or (APairSecret.Size < 32) then Exit;
  LWinIn := EncodePeerWindowKeyInput(AListenerDevId, ABucketW);
  LWinKey := CngHmacSha256(APairSecret.DataPtr, APairSecret.Size, @LWinIn[0], Length(LWinIn));
  try
    LTagLbl := TEncoding.ASCII.GetBytes('DBSYNC-TAG-V3');
    LTagMac := CngHmacSha256(@LWinKey[0], 32, @LTagLbl[0], Length(LTagLbl));
    ARoutingTag := ReadUInt64BE(TBytes.Create(LTagMac[0], LTagMac[1], LTagMac[2], LTagMac[3],
      LTagMac[4], LTagMac[5], LTagMac[6], LTagMac[7]), 0);
    LMacLbl := TEncoding.ASCII.GetBytes('DBSYNC-MAC-KEY-V3');
    LKeyMac := CngHmacSha256(@LWinKey[0], 32, @LMacLbl[0], Length(LMacLbl));
    try
      AMacKey := CreateSecretBufferCopy(@LKeyMac[0], 32);
      Result := True;
    finally
      SecureZeroRawMemory(@LKeyMac[0], SizeOf(LKeyMac));
    end;
  finally
    SecureZeroRawMemory(@LWinKey[0], SizeOf(LWinKey));
  end;
end;

function BuildKnockPacketBytes(ARoutingTag: UInt64;
  const AMacKey: IDbSecretBuffer): TBytes;
var
  LPkt: TDbWanKnockPacket;
  LSalt, LMacIn: TBytes;
  LMac: TBytes32;
begin
  LPkt.RoutingTag := ARoutingTag;
  LSalt := CryptoRandomBytes(16);
  Move(LSalt[0], LPkt.RandomSalt[0], 16);
  LMacIn := BuildKnockMacInput(ARoutingTag, LPkt.RandomSalt);
  LMac := CngHmacSha256(AMacKey.DataPtr, AMacKey.Size, @LMacIn[0], Length(LMacIn));
  Move(LMac[0], LPkt.KnockMac[0], 20);
  Result := EncodeKnockPacket44(LPkt);
end;

{ TDbDualStackTcpStream }

constructor TDbDualStackTcpStream.Create(ASock: NativeUInt; const AEndpointDesc: string);
var
  LNoDelay: Integer;
begin
  inherited Create;
  FSock := ASock;
  FEndpointDesc := AEndpointDesc;
  FLock := TCriticalSection.Create;
  SetSocketNonBlocking(FSock, False);
  LNoDelay := 1;
  setsockopt(TSocket(FSock), IPPROTO_TCP, TCP_NODELAY, @LNoDelay, SizeOf(LNoDelay));
end;

destructor TDbDualStackTcpStream.Destroy;
begin
  CloseStream;
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TDbDualStackTcpStream.CloseUnlocked;
begin
  if FSock <> INVALID_SOCK_CONST then
  begin
    shutdown(TSocket(FSock), SD_BOTH);
    closesocket(TSocket(FSock));
    FSock := INVALID_SOCK_CONST;
  end;
end;

procedure TDbDualStackTcpStream.CloseStream;
begin
  FLock.Acquire;
  try
    CloseUnlocked;
  finally
    FLock.Release;
  end;
end;

procedure TDbDualStackTcpStream.ReadExact(var ABuffer; ACount, ATimeoutMs: Integer);
var
  LP: PByte;
  LRemain, LGot: Integer;
  LDeadline, LNow: UInt64;
  LWait: Integer;
begin
  if ACount <= 0 then Exit;
  LP := @ABuffer;
  LRemain := ACount;
  LDeadline := GetTickCount64 + UInt64(ATimeoutMs);
  while LRemain > 0 do
  begin
    LNow := GetTickCount64;
    if LNow >= LDeadline then
      raise EDbWanProtocolException.Create('TCP read timeout');
    LWait := Integer(LDeadline - LNow);
    if not WaitSocketReady(FSock, False, LWait) then
      raise EDbWanProtocolException.Create('TCP read timeout');
    LGot := recv(TSocket(FSock), LP^, LRemain, 0);
    if LGot = 0 then
      raise EDbWanTruncatedStreamError.Create('TCP stream closed unexpectedly (EOF)');
    if LGot < 0 then
      raise EDbWanProtocolException.CreateFmt('TCP recv error: %d', [WSAGetLastError]);
    Inc(LP, LGot);
    Dec(LRemain, LGot);
  end;
end;

procedure TDbDualStackTcpStream.WriteAll(const ABuffer; ACount, ATimeoutMs: Integer);
var
  LP: PByte;
  LRemain, LSent: Integer;
  LDeadline, LNow: UInt64;
  LWait: Integer;
begin
  if ACount <= 0 then Exit;
  LP := @ABuffer;
  LRemain := ACount;
  LDeadline := GetTickCount64 + UInt64(ATimeoutMs);
  while LRemain > 0 do
  begin
    LNow := GetTickCount64;
    if LNow >= LDeadline then
      raise EDbWanProtocolException.Create('TCP write timeout');
    LWait := Integer(LDeadline - LNow);
    if not WaitSocketReady(FSock, True, LWait) then
      raise EDbWanProtocolException.Create('TCP write timeout');
    LSent := send(TSocket(FSock), LP^, LRemain, 0);
    if LSent <= 0 then
      raise EDbWanProtocolException.CreateFmt('TCP send error: %d', [WSAGetLastError]);
    Inc(LP, LSent);
    Dec(LRemain, LSent);
  end;
end;

function TDbDualStackTcpStream.GetPeerEndpointDesc: string;
begin
  Result := FEndpointDesc;
end;

function TDbDualStackTcpStream.GetTransportKind: TDbWanTransportKind;
begin
  Result := tkDirectTcp;
end;

function TDbDualStackTcpStream.GetRelayBinding: TDbWanRelayBinding;
begin
  Result := Default(TDbWanRelayBinding);
end;

function ConnectDualStackTcp(const AHost: string; APort: Word;
  ATimeoutMs: Integer): IDbSyncByteStream;
var
  LCleanHost: string;
  LHints, LRes, LCur: PWanAddrInfoA;
  LHostAnsi, LPortAnsi: AnsiString;
  LSock: TSocket;
  LErr, LOptErr, LOptLen: Integer;
  LConnected: Boolean;
begin
  EnsureWsaReady;
  LCleanHost := Trim(AHost);
  if LCleanHost.StartsWith('[') and LCleanHost.EndsWith(']') then
    LCleanHost := Copy(LCleanHost, 2, Length(LCleanHost) - 2);
  FillChar(LHints, SizeOf(LHints), 0);
  LHints := nil;
  New(LHints);
  try
    FillChar(LHints^, SizeOf(LHints^), 0);
    LHints.ai_family := AF_UNSPEC_CONST;
    LHints.ai_socktype := SOCK_STREAM;
    LHints.ai_protocol := IPPROTO_TCP;
    LHostAnsi := AnsiString(LCleanHost);
    LPortAnsi := AnsiString(IntToStr(APort));
    LRes := nil;
    if ws2_getaddrinfo(PAnsiChar(LHostAnsi), PAnsiChar(LPortAnsi), LHints, LRes) <> 0 then
      raise EDbWanProtocolException.CreateFmt('Cannot resolve endpoint %s:%d', [LCleanHost, APort]);
    try
      LConnected := False;
      LCur := LRes;
      while LCur <> nil do
      begin
        LSock := socket(LCur.ai_family, LCur.ai_socktype, LCur.ai_protocol);
        if LSock <> INVALID_SOCKET then
        begin
          SetSocketNonBlocking(NativeUInt(LSock), True);
          LErr := connect(LSock, LCur.ai_addr^, Integer(LCur.ai_addrlen));
          if LErr = 0 then
            LConnected := True
          else if WSAGetLastError = WSAEWOULDBLOCK then
          begin
            if WaitSocketReady(NativeUInt(LSock), True, ATimeoutMs) then
            begin
              LOptErr := 0;
              LOptLen := SizeOf(LOptErr);
              if (getsockopt(LSock, SOL_SOCKET, SO_ERROR, @LOptErr, LOptLen) = 0) and
                 (LOptErr = 0) then
                LConnected := True;
            end;
          end;
          if LConnected then
          begin
            Result := TDbDualStackTcpStream.Create(NativeUInt(LSock),
              LCleanHost + ':' + IntToStr(APort));
            Exit;
          end;
          closesocket(LSock);
        end;
        LCur := PWanAddrInfoA(LCur.ai_next);
      end;
      raise EDbWanProtocolException.CreateFmt('Failed to connect to %s:%d', [LCleanHost, APort]);
    finally
      if LRes <> nil then ws2_freeaddrinfo(LRes);
    end;
  finally
    Dispose(LHints);
  end;
end;

function ConnectHappyEyeballsWithKnock(const ACandidates: TArray<TDbWanCandidate>;
  ARoutingTag: UInt64; const AMacKey: IDbSecretBuffer;
  out ASelectedEndpoint: string; AStaggerMs: Integer;
  APerCandidateTimeoutMs: Integer): IDbSyncByteStream;
var
  LList: TArray<TDbWanCandidate>;
  LLock: TCriticalSection;
  LWon: Integer;
  LWinner: IDbSyncByteStream;
  LWinEp: string;
  LThreads: array of TThread;
  I: Integer;
  LKnockBytes: TBytes;
    function MakeCandidateThread(AIdx: Integer): TThread;
    begin
      Result := TThread.CreateAnonymousThread(
        procedure
        var
          LCand: TDbWanCandidate;
          LS: IDbSyncByteStream;
        begin
          LCand := LList[AIdx];
          if AIdx > 0 then Sleep(AIdx * AStaggerMs);
          if TInterlocked.CompareExchange(LWon, 0, 0) <> 0 then Exit;
          try
            LS := ConnectDualStackTcp(LCand.Host, LCand.Port, APerCandidateTimeoutMs);
            LS.WriteAll(LKnockBytes[0], Length(LKnockBytes), APerCandidateTimeoutMs);
            LLock.Acquire;
            try
              if LWon = 0 then
              begin
                TInterlocked.Exchange(LWon, 1);
                LWinner := LS;
                LWinEp := LCand.ToEndpointText;
                LS := nil;
              end;
            finally
              LLock.Release;
            end;
            if LS <> nil then LS.CloseStream;
          except
            // Candidate failed; sibling candidate may succeed
          end;
        end);
    end;

begin
  Result := nil;
  ASelectedEndpoint := '';
  LList := TDbWanCandidatePolicy.NormalizeAndFilter(ACandidates, DB_WAN_MAX_CANDIDATES);
  if Length(LList) = 0 then
    raise EDbWanProtocolException.Create('No valid WAN candidates available');
  LKnockBytes := BuildKnockPacketBytes(ARoutingTag, AMacKey);
  LLock := TCriticalSection.Create;
  try
    LWon := 0;
    LWinner := nil;
    LWinEp := '';
    SetLength(LThreads, Length(LList));
    for I := 0 to High(LList) do
    begin
      LThreads[I] := MakeCandidateThread(I);
      LThreads[I].FreeOnTerminate := False;
      LThreads[I].Start;
    end;
    for I := 0 to High(LThreads) do
    begin
      LThreads[I].WaitFor;
      LThreads[I].Free;
    end;
    if LWinner = nil then
      raise EDbWanProtocolException.Create('All direct WAN candidates failed');
    Result := LWinner;
    ASelectedEndpoint := LWinEp;
  finally
    FreeAndNil(LLock);
  end;
end;

{ TDbWanKnockListener }

constructor TDbWanKnockListener.Create(const ABindHost: string; APort: Word;
  const AOnAuthorized: TDbAuthorizedStreamProc);
var
  LRnd: TBytes;
begin
  inherited Create;
  EnsureWsaReady;
  FBindHost := Trim(ABindHost);
  FPort := APort;
  FListenSock := INVALID_SOCK_CONST;
  FOnAuthorized := AOnAuthorized;
  FRouteLock := TCriticalSection.Create;
  FRouteTable := TDictionary<UInt64, TArray<TDbKnockRouteEntry>>.Create;
  FPairEntries := TList<TDbKnockRouteEntry>.Create;
  FPeerEntries := TList<TDbKnockRouteEntry>.Create;
  FReplayLock := TCriticalSection.Create;
  FReplayQueue := TQueue<string>.Create;
  FReplaySet := TDictionary<string, Byte>.Create;
  FRateLock := TCriticalSection.Create;
  FSourceWindowHits := TDictionary<string, Int64>.Create;
  FWorkerLock := TCriticalSection.Create;
  FWorkerThreads := TList<TThread>.Create;
  LRnd := CryptoRandomBytes(32);
  FDummyKey := CreateSecretBufferCopy(@LRnd[0], 32);
  SecureZeroRawMemory(@LRnd[0], Length(LRnd));
end;

destructor TDbWanKnockListener.Destroy;
begin
  Stop;
  if FDummyKey <> nil then FDummyKey.Zeroize;
  FreeAndNil(FWorkerThreads);
  FreeAndNil(FWorkerLock);
  FreeAndNil(FSourceWindowHits);
  FreeAndNil(FRateLock);
  FreeAndNil(FReplaySet);
  FreeAndNil(FReplayQueue);
  FreeAndNil(FReplayLock);
  FreeAndNil(FPairEntries);
  FreeAndNil(FPeerEntries);
  FreeAndNil(FRouteTable);
  FreeAndNil(FRouteLock);
  inherited Destroy;
end;

procedure TDbWanKnockListener.AddRouteUnlocked(const AEntry: TDbKnockRouteEntry);
var
  LArr: TArray<TDbKnockRouteEntry>;
begin
  if not FRouteTable.TryGetValue(AEntry.RoutingTag, LArr) then
    SetLength(LArr, 0);
  if Length(LArr) >= MAX_BUCKET_CHAIN then Exit; // hard cap <= 2 candidates/tag
  SetLength(LArr, Length(LArr) + 1);
  LArr[High(LArr)] := AEntry;
  FRouteTable.AddOrSetValue(AEntry.RoutingTag, LArr);
end;

procedure TDbWanKnockListener.RebuildTableUnlocked;
var
  E: TDbKnockRouteEntry;
begin
  FRouteTable.Clear;
  for E in FPairEntries do AddRouteUnlocked(E);
  for E in FPeerEntries do AddRouteUnlocked(E);
end;

procedure TDbWanKnockListener.RegisterPairingKnock(const APairSessionId: TBytes16;
  const APairKnockBaseKey: IDbSecretBuffer; AExpiresUtcSec: Int64);
var
  LEntry: TDbKnockRouteEntry;
begin
  LEntry := Default(TDbKnockRouteEntry);
  LEntry.Kind := ktPairingSession;
  LEntry.PairSessionId := APairSessionId;
  LEntry.ExpiresUtcSec := AExpiresUtcSec;
  if not DerivePairingKnockMaterial(APairSessionId, APairKnockBaseKey,
    LEntry.RoutingTag, LEntry.KnockMacKey) then
    raise EDbWanCryptoException.Create('Failed to derive pairing knock key');
  FRouteLock.Acquire;
  try
    FPairEntries.Add(LEntry);
    RebuildTableUnlocked;
  finally
    FRouteLock.Release;
  end;
end;

procedure TDbWanKnockListener.UnregisterPairingKnock(const APairSessionId: TBytes16);
var
  I: Integer;
  LEntry: TDbKnockRouteEntry;
begin
  FRouteLock.Acquire;
  try
    for I := FPairEntries.Count - 1 downto 0 do
    begin
      LEntry := FPairEntries[I];
      if CompareMem(@LEntry.PairSessionId[0], @APairSessionId[0], 16) then
      begin
        if LEntry.KnockMacKey <> nil then
          LEntry.KnockMacKey.Zeroize;
        FPairEntries.Delete(I);
      end;
    end;
    RebuildTableUnlocked;
  finally
    FRouteLock.Release;
  end;
end;

procedure TDbWanKnockListener.RefreshPairedPeerRoutes(const AListenerDevId: TBytes16;
  const APeers: TArray<TDbWanKnockPeerEntry>; AUtcLocal, AUtcHint: Int64);
var
  LNewList: TList<TDbKnockRouteEntry>;
  LBuckets: TList<Int64>;
  LWLocal, LWHint, W: Int64;
  I, J: Integer;
  LEntry: TDbKnockRouteEntry;
begin
  LNewList := TList<TDbKnockRouteEntry>.Create;
  LBuckets := TList<Int64>.Create;
  try
    LWLocal := ComputeMailboxBucket(AUtcLocal);
    LBuckets.Add(LWLocal - 1); LBuckets.Add(LWLocal); LBuckets.Add(LWLocal + 1);
    if (AUtcHint >= DB_WAN_SERVER_TIME_MIN) and (AUtcHint <= DB_WAN_SERVER_TIME_MAX) then
    begin
      LWHint := ComputeMailboxBucket(AUtcHint);
      for W := LWHint - 1 to LWHint + 1 do
        if not LBuckets.Contains(W) then LBuckets.Add(W);
    end;
    for I := 0 to High(APeers) do
    begin
      if I >= DB_WAN_MAX_PEERS then Break;
      if APeers[I].PairSecret = nil then Continue;
      for J := 0 to LBuckets.Count - 1 do
      begin
        LEntry := Default(TDbKnockRouteEntry);
        LEntry.Kind := ktPairedPeer;
        LEntry.PeerDeviceId := APeers[I].PeerDeviceId;
        LEntry.BucketW := LBuckets[J];
        if DerivePeerKnockMaterial(AListenerDevId, APeers[I].PairSecret, LBuckets[J],
          LEntry.RoutingTag, LEntry.KnockMacKey) then
          LNewList.Add(LEntry);
      end;
    end;
    FRouteLock.Acquire;
    try
      for I := 0 to FPeerEntries.Count - 1 do
        if FPeerEntries[I].KnockMacKey <> nil then
          FPeerEntries[I].KnockMacKey.Zeroize;
      FPeerEntries.Clear;
      FPeerEntries.AddRange(LNewList);
      RebuildTableUnlocked;
    finally
      FRouteLock.Release;
    end;
  finally
    LBuckets.Free;
    LNewList.Free;
  end;
end;

function TDbWanKnockListener.ActiveRouteCount: Integer;
begin
  FRouteLock.Acquire;
  try
    Result := FPairEntries.Count + FPeerEntries.Count;
  finally
    FRouteLock.Release;
  end;
end;

function TDbWanKnockListener.CheckAndRecordReplay(ARoutingTag: UInt64;
  const ASalt: TBytes16): Boolean;
var
  LKey, LOld: string;
begin
  LKey := IntToHex(ARoutingTag, 16) + ':' + BytesToHexLower(@ASalt[0], 16);
  FReplayLock.Acquire;
  try
    if FReplaySet.ContainsKey(LKey) then Exit(False);
    if FReplayQueue.Count >= MAX_REPLAY_ENTRIES then
    begin
      LOld := FReplayQueue.Dequeue;
      FReplaySet.Remove(LOld);
    end;
    FReplayQueue.Enqueue(LKey);
    FReplaySet.AddOrSetValue(LKey, 1);
    Result := True;
  finally
    FReplayLock.Release;
  end;
end;

function TDbWanKnockListener.CheckSourceRate(const ASourcePrefix: string): Boolean;
var
  LNowTick, LPrev: Int64;
begin
  LNowTick := Int64(GetTickCount64 div 100); // 100ms buckets
  FRateLock.Acquire;
  try
    if FSourceWindowHits.Count > 1024 then FSourceWindowHits.Clear;
    if FSourceWindowHits.TryGetValue(ASourcePrefix, LPrev) and (LNowTick - LPrev < 2) then
      Exit(False);
    FSourceWindowHits.AddOrSetValue(ASourcePrefix, LNowTick);
    Result := True;
  finally
    FRateLock.Release;
  end;
end;

function TDbWanKnockListener.VerifyKnockPacket(const APkt: TDbWanKnockPacket;
  AUtcNow: Int64; out AMatch: TDbKnockMatchInfo): Boolean;
var
  LCands: TArray<TDbKnockRouteEntry>;
  LMacIn: TBytes;
  LCalc: TBytes32;
  I: Integer;
begin
  Result := False;
  AMatch := Default(TDbKnockMatchInfo);
  LMacIn := BuildKnockMacInput(APkt.RoutingTag, APkt.RandomSalt);
  FRouteLock.Acquire;
  try
    if not FRouteTable.TryGetValue(APkt.RoutingTag, LCands) then
      SetLength(LCands, 0);
  finally
    FRouteLock.Release;
  end;
  if Length(LCands) = 0 then
  begin
    // Constant-work anti-oracle dummy HMAC on tag miss
    CngHmacSha256(FDummyKey.DataPtr, FDummyKey.Size, @LMacIn[0], Length(LMacIn));
    Exit(False);
  end;
  for I := 0 to High(LCands) do
  begin
    if (LCands[I].Kind = ktPairingSession) and (AUtcNow > LCands[I].ExpiresUtcSec) then
      Continue;
    LCalc := CngHmacSha256(LCands[I].KnockMacKey.DataPtr, LCands[I].KnockMacKey.Size,
      @LMacIn[0], Length(LMacIn));
    if ConstantTimeEqualPtr(@LCalc[0], @APkt.KnockMac[0], 20) then
    begin
      if not CheckAndRecordReplay(APkt.RoutingTag, APkt.RandomSalt) then Exit(False);
      AMatch.Kind := LCands[I].Kind;
      AMatch.PairSessionId := LCands[I].PairSessionId;
      AMatch.PeerDeviceId := LCands[I].PeerDeviceId;
      AMatch.MatchedBucketW := LCands[I].BucketW;
      Exit(True);
    end;
  end;
end;

function TDbWanKnockListener.TestLookupKnock(const AKnockBytes44: TBytes;
  AUtcNow: Int64; out AMatch: TDbKnockMatchInfo): Boolean;
var
  LPkt: TDbWanKnockPacket;
begin
  if not TryDecodeKnockPacket44(AKnockBytes44, LPkt) then
  begin
    AMatch := Default(TDbKnockMatchInfo);
    Exit(False);
  end;
  Result := VerifyKnockPacket(LPkt, AUtcNow, AMatch);
end;

procedure TDbWanKnockListener.Start;
var
  LSock: TSocket;
  LZero: Integer;
  LReuse: Integer;
  LAddr4: TSockAddrIn;
  LAddr6: array[0..27] of Byte;
  LNameLen: Integer;
  LBoundDual: Boolean;
begin
  if FListenSock <> INVALID_SOCK_CONST then Exit;
  LSock := INVALID_SOCKET;
  TInterlocked.Exchange(FStopFlag, 0);
  LBoundDual := False;
  if (FBindHost = '') or (FBindHost = '::') then
  begin
    LSock := socket(AF_INET6_CONST, SOCK_STREAM, IPPROTO_TCP);
    if LSock <> INVALID_SOCKET then
    begin
      LZero := 0;
      LReuse := 1;
      setsockopt(LSock, IPPROTO_IPV6_CONST, IPV6_V6ONLY_CONST, @LZero, SizeOf(LZero));
      setsockopt(LSock, SOL_SOCKET, SO_REUSEADDR, @LReuse, SizeOf(LReuse));
      FillChar(LAddr6, SizeOf(LAddr6), 0);
      PWord(@LAddr6[0])^ := AF_INET6_CONST;
      PWord(@LAddr6[2])^ := htons(FPort);
      if bind(LSock, PSockAddr(@LAddr6[0])^, SizeOf(LAddr6)) = 0 then
      begin
        LBoundDual := True;
        LNameLen := SizeOf(LAddr6);
        if getsockname(LSock, PSockAddr(@LAddr6[0])^, LNameLen) = 0 then
          FPort := ntohs(PWord(@LAddr6[2])^);
      end
      else
        closesocket(LSock);
    end;
  end;
  if not LBoundDual then
  begin
    LSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if LSock = INVALID_SOCKET then
      raise EDbWanProtocolException.Create('Failed to create listener socket');
    LReuse := 1;
    setsockopt(LSock, SOL_SOCKET, SO_REUSEADDR, @LReuse, SizeOf(LReuse));
    FillChar(LAddr4, SizeOf(LAddr4), 0);
    LAddr4.sin_family := AF_INET;
    LAddr4.sin_port := htons(FPort);
    if (FBindHost = '') or (FBindHost = '0.0.0.0') or (FBindHost = '::') then
      LAddr4.sin_addr.S_addr := INADDR_ANY
    else
      LAddr4.sin_addr.S_addr := inet_addr(PAnsiChar(AnsiString(FBindHost)));
    if bind(LSock, TSockAddr(LAddr4), SizeOf(LAddr4)) <> 0 then
    begin
      closesocket(LSock);
      raise EDbWanProtocolException.CreateFmt('bind(%s:%d) failed: %d', [FBindHost, FPort, WSAGetLastError]);
    end;
    LNameLen := SizeOf(LAddr4);
    if getsockname(LSock, TSockAddr(LAddr4), LNameLen) = 0 then
      FPort := ntohs(LAddr4.sin_port);
  end;
  if listen(LSock, 32) <> 0 then
  begin
    closesocket(LSock);
    raise EDbWanProtocolException.Create('listen failed');
  end;
  FListenSock := NativeUInt(LSock);
  FListenerThread := TThread.CreateAnonymousThread(AcceptLoop);
  FListenerThread.FreeOnTerminate := False;
  FListenerThread.Start;
end;

procedure TDbWanKnockListener.Stop;
var
  I: Integer;
begin
  TInterlocked.Exchange(FStopFlag, 1);
  if FListenSock <> INVALID_SOCK_CONST then
  begin
    closesocket(TSocket(FListenSock));
    FListenSock := INVALID_SOCK_CONST;
  end;
  if FListenerThread <> nil then
  begin
    FListenerThread.WaitFor;
    FreeAndNil(FListenerThread);
  end;
  FWorkerLock.Acquire;
  try
    for I := 0 to FWorkerThreads.Count - 1 do
    begin
      FWorkerThreads[I].WaitFor;
      FWorkerThreads[I].Free;
    end;
    FWorkerThreads.Clear;
  finally
    FWorkerLock.Release;
  end;
end;

function TDbWanKnockListener.SpawnKnockWorker(AClientSock: NativeUInt;
  const APeerDesc, APrefix: string): TThread;
var
  I: Integer;
begin
  Result := TThread.CreateAnonymousThread(
    procedure
    begin
      try
        HandleIncomingSocket(AClientSock, APeerDesc, APrefix);
      finally
        TInterlocked.Decrement(FPendingKnocks);
      end;
    end);
  Result.FreeOnTerminate := False;
  FWorkerLock.Acquire;
  try
    for I := FWorkerThreads.Count - 1 downto 0 do
      if FWorkerThreads[I].Finished then
      begin
        FWorkerThreads[I].Free;
        FWorkerThreads.Delete(I);
      end;
    FWorkerThreads.Add(Result);
  finally
    FWorkerLock.Release;
  end;
  Result.Start;
end;

procedure TDbWanKnockListener.AcceptLoop;
var
  LStorage: TWanSockAddrStorage;
  LLen: Integer;
  LClient: TSocket;
  LPeerDesc, LPrefix: string;
begin
  while TInterlocked.CompareExchange(FStopFlag, 0, 0) = 0 do
  begin
    if FListenSock = INVALID_SOCK_CONST then Break;
    if not WaitSocketReady(FListenSock, False, 100) then Continue;
    LLen := SizeOf(LStorage);
    FillChar(LStorage, SizeOf(LStorage), 0);
    LClient := accept(TSocket(FListenSock), PSockAddr(@LStorage[0]), @LLen);
    if LClient = INVALID_SOCKET then Continue;
    if TInterlocked.CompareExchange(FStopFlag, 0, 0) <> 0 then
    begin
      closesocket(LClient);
      Break;
    end;
    LPeerDesc := FormatSockAddr(LStorage, LPrefix);
    if (TInterlocked.Increment(FPendingKnocks) > MAX_PENDING_KNOCKS) or
       (not CheckSourceRate(LPrefix)) then
    begin
      TInterlocked.Decrement(FPendingKnocks);
      closesocket(LClient); // silent 0-byte drop
      Continue;
    end;
    SpawnKnockWorker(NativeUInt(LClient), LPeerDesc, LPrefix);
  end;
end;

procedure TDbWanKnockListener.HandleIncomingSocket(AClientSock: NativeUInt;
  const APeerDesc, ASrcPrefix: string);
var
  LStream: IDbSyncByteStream;
  LKnockBuf: TBytes;
  LPkt: TDbWanKnockPacket;
  LMatch: TDbKnockMatchInfo;
begin
  LStream := TDbDualStackTcpStream.Create(AClientSock, APeerDesc);
  try
    SetLength(LKnockBuf, DB_WAN_KNOCK_LEN);
    LStream.ReadExact(LKnockBuf[0], DB_WAN_KNOCK_LEN, DB_WAN_KNOCK_TIMEOUT_MS);
    if not TryDecodeKnockPacket44(LKnockBuf, LPkt) then
    begin
      LStream.CloseStream;
      Exit;
    end;
    if not VerifyKnockPacket(LPkt, CurrentUtcUnixSec, LMatch) then
    begin
      LStream.CloseStream; // silent 0-byte reject
      Exit;
    end;
    LMatch.PeerEndpointDesc := APeerDesc;
    if Assigned(FOnAuthorized) then
      FOnAuthorized(LStream, LMatch)
    else
      LStream.CloseStream;
  except
    LStream.CloseStream;
  end;
end;

initialization
  GWsaLock := TCriticalSection.Create;

finalization
  FreeAndNil(GWsaLock);

end.

unit DeepBase.Net.WanAdapters;

{*******************************************************************************
  DeepBase.Net.WanAdapters - Bounded UPnP/PCP Probe & Outbound DRL3 Relay Stream
  Zero Vcl.* / FMX.* dependencies. Preserves MAP_UI_HITS=0.

  Gate 0:
  1. 复用检查：现有最近邻是 Features/DeepBase.Net.DualStackTcp.pas:IDbSyncByteStream。
  2. 不复用理由：UPnP/PCP 有界探测与 DRL3 16B 外层中转分片/背压/防拼接客户端与直连 TCP
     传输职责不同，分离以便独立审计资源上限与截断语义。
  3. 落位：新路径是 DeepBase/AGENTS.md Layout 清单中的 Features（Features/DeepBase.Net.WanAdapters.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  DeepBase.Sync.WanTypes;

type
  /// <summary>Outbound DRL3 relay byte stream enforcing G-04 16B header, 64 KiB cap & OuterSeq.</summary>
  TDbOutboundRelayByteStream = class(TInterfacedObject, IDbSyncByteStream)
  private
    FInner: IDbSyncByteStream;
    FBinding: TDbWanRelayBinding;
    FTxOuterSeq: Cardinal;
    FRxOuterSeq: Cardinal;
    FReadBuf: TBytes;
    FReadPos: Integer;
    FReadLen: Integer;
    FPeerHalfClosed: Boolean;
    FLock: TCriticalSection;
    procedure SendDrl3Frame(AOp: Byte; const APayload: TBytes; ATimeoutMs: Integer);
    procedure RecvDrl3Frame(out AOp: Byte; out APayload: TBytes; ATimeoutMs: Integer);
  public
    constructor CreateBound(const AInner: IDbSyncByteStream;
      const ABinding: TDbWanRelayBinding);
    destructor Destroy; override;

    class function OpenRelayStream(const AInnerTlsOrLoopback: IDbSyncByteStream;
      AIsHost: Boolean;
      const AChannelId32: TBytes32;
      const ARelayHostLower: string;
      const ARelaySpkiSha256: TBytes32;
      ATimeoutMs: Integer = 30000): IDbSyncByteStream; static;

    procedure ReadExact(var ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure WriteAll(const ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure CloseStream;
    function GetPeerEndpointDesc: string;
    function GetTransportKind: TDbWanTransportKind;
    function GetRelayBinding: TDbWanRelayBinding;
  end;

function TryProbeUpnpOrPcpExternalEndpoint(ALocalPort: Word;
  out AExternalHost: string; out AExternalPort: Word;
  ATimeoutMs: Integer = 1200): Boolean;

implementation

uses
  Winapi.Windows,
  Winapi.Winsock2,
  DeepBase.Crypto.Random,
  DeepBase.Sync.WanCodec;

function TryProbeUpnpOrPcpExternalEndpoint(ALocalPort: Word;
  out AExternalHost: string; out AExternalPort: Word;
  ATimeoutMs: Integer): Boolean;
var
  LSock: TSocket;
  LDest: TSockAddrIn;
  LReq: AnsiString;
  LSet: TFDSet;
  LTime: TTimeVal;
  LBuf: array[0..1023] of AnsiChar;
  LGot, LFromLen: Integer;
  LFrom: TSockAddrIn;
  LResp: string;
  LLines: TArray<string>;
  LLine: string;
begin
  // Bounded <= 1200ms SSDP/UPnP discovery stub; never blocks main WAN connect flow.
  Result := False;
  AExternalHost := '';
  AExternalPort := ALocalPort;
  if (ALocalPort = 0) or (ATimeoutMs <= 0) then Exit;
  if ATimeoutMs > 1200 then ATimeoutMs := 1200;
  LSock := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  if LSock = INVALID_SOCKET then Exit;
  try
    FillChar(LDest, SizeOf(LDest), 0);
    LDest.sin_family := AF_INET;
    LDest.sin_port := htons(1900);
    LDest.sin_addr.S_addr := inet_addr('239.255.255.250');
    LReq := 'M-SEARCH * HTTP/1.1'#13#10 +
            'HOST: 239.255.255.250:1900'#13#10 +
            'MAN: "ssdp:discover"'#13#10 +
            'MX: 1'#13#10 +
            'ST: urn:schemas-upnp-org:service:WANIPConnection:1'#13#10#13#10;
    sendto(LSock, PAnsiChar(LReq)^, Length(LReq), 0, PSockAddr(@LDest), SizeOf(LDest));
    FD_ZERO(LSet);
    _FD_SET(LSock, LSet);
    LTime.tv_sec := ATimeoutMs div 1000;
    LTime.tv_usec := (ATimeoutMs mod 1000) * 1000;
    if select(0, @LSet, nil, nil, @LTime) <= 0 then Exit;
    LFromLen := SizeOf(LFrom);
    FillChar(LBuf, SizeOf(LBuf), 0);
    LGot := recvfrom(LSock, LBuf[0], SizeOf(LBuf) - 1, 0, TSockAddr(LFrom), LFromLen);
    if LGot <= 0 then Exit;
    LResp := string(AnsiString(LBuf));
    LLines := LResp.Split([#13#10, #10]);
    for LLine in LLines do
      if LowerCase(Trim(LLine)).StartsWith('location:') then
        Exit(False); // Discovery succeeded; SOAP mapping intentionally skipped without trusted IGD XML parser
  finally
    closesocket(LSock);
  end;
end;

{ TDbOutboundRelayByteStream }

constructor TDbOutboundRelayByteStream.CreateBound(const AInner: IDbSyncByteStream;
  const ABinding: TDbWanRelayBinding);
begin
  inherited Create;
  FInner := AInner;
  FBinding := ABinding;
  FTxOuterSeq := 0;
  FRxOuterSeq := 0;
  FReadPos := 0;
  FReadLen := 0;
  FPeerHalfClosed := False;
  FLock := TCriticalSection.Create;
end;

destructor TDbOutboundRelayByteStream.Destroy;
begin
  CloseStream;
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TDbOutboundRelayByteStream.SendDrl3Frame(AOp: Byte;
  const APayload: TBytes; ATimeoutMs: Integer);
var
  LHdr: TDbWanDrl3Header;
  LHdrBytes: TBytes;
begin
  if Length(APayload) > DRL3_MAX_DATA_LEN then
    raise EDbWanProtocolException.Create('DRL3 outbound payload exceeds 64 KiB cap');
  FLock.Acquire;
  try
    if FInner = nil then
      raise EDbWanTruncatedStreamError.Create('Relay inner transport closed');
    LHdr.RelayOp := AOp;
    LHdr.Flags := 0;
    LHdr.Reserved := 0;
    LHdr.OuterSeq := FTxOuterSeq;
    LHdr.PayloadLen := Cardinal(Length(APayload));
    Inc(FTxOuterSeq);
    LHdrBytes := EncodeDrl3Header(LHdr);
    FInner.WriteAll(LHdrBytes[0], DRL3_HEADER_LEN, ATimeoutMs);
    if Length(APayload) > 0 then
      FInner.WriteAll(APayload[0], Length(APayload), ATimeoutMs);
  finally
    FLock.Release;
  end;
end;

procedure TDbOutboundRelayByteStream.RecvDrl3Frame(out AOp: Byte;
  out APayload: TBytes; ATimeoutMs: Integer);
var
  LHdrBytes: TBytes;
  LHdr: TDbWanDrl3Header;
  LErr: string;
begin
  SetLength(LHdrBytes, DRL3_HEADER_LEN);
  FInner.ReadExact(LHdrBytes[0], DRL3_HEADER_LEN, ATimeoutMs);
  if not TryDecodeDrl3Header(LHdrBytes, LHdr, LErr) then
    raise EDbWanProtocolException.Create('Invalid DRL3 header: ' + LErr);
  // G-04 strict contiguous in-order OuterSeq check
  if LHdr.OuterSeq <> FRxOuterSeq then
    raise EDbWanProtocolException.CreateFmt(
      'DRL3 OuterSeq violation: got %u expected %u', [LHdr.OuterSeq, FRxOuterSeq]);
  Inc(FRxOuterSeq);
  // PayloadLen <= 65536 already validated BEFORE allocation
  SetLength(APayload, Integer(LHdr.PayloadLen));
  if LHdr.PayloadLen > 0 then
    FInner.ReadExact(APayload[0], Integer(LHdr.PayloadLen), ATimeoutMs);
  AOp := LHdr.RelayOp;
end;

class function TDbOutboundRelayByteStream.OpenRelayStream(
  const AInnerTlsOrLoopback: IDbSyncByteStream;
  AIsHost: Boolean;
  const AChannelId32: TBytes32;
  const ARelayHostLower: string;
  const ARelaySpkiSha256: TBytes32;
  ATimeoutMs: Integer): IDbSyncByteStream;
var
  LClientNonce: TBytes;
  LBindPayload, LRespPayload: TBytes;
  LOp, LRespOp: Byte;
  LObj: TDbOutboundRelayByteStream;
  LBinding: TDbWanRelayBinding;
begin
  if AInnerTlsOrLoopback = nil then
    raise EDbWanProtocolException.Create('Relay inner transport is nil');
  LBinding := Default(TDbWanRelayBinding);
  LBinding.RelayHostLower := LowerCase(Trim(ARelayHostLower));
  LBinding.RelaySpkiSha256 := ARelaySpkiSha256;
  LClientNonce := CryptoRandomBytes(16);
  if AIsHost then
  begin
    LOp := DRL3_OP_BIND_HOST;
    Move(LClientNonce[0], LBinding.HostBindNonce[0], 16);
  end
  else
  begin
    LOp := DRL3_OP_BIND_JOINER;
    Move(LClientNonce[0], LBinding.JoinerBindNonce[0], 16);
  end;
  LObj := TDbOutboundRelayByteStream.CreateBound(AInnerTlsOrLoopback, LBinding);
  try
    SetLength(LBindPayload, 32 + 16);
    Move(AChannelId32[0], LBindPayload[0], 32);
    Move(LClientNonce[0], LBindPayload[32], 16);
    LObj.SendDrl3Frame(LOp, LBindPayload, ATimeoutMs);
    LObj.RecvDrl3Frame(LRespOp, LRespPayload, ATimeoutMs);
    if LRespOp <> DRL3_OP_BIND_READY then
      raise EDbWanProtocolException.CreateFmt('Relay bind rejected (op=%d)', [LRespOp]);
    if Length(LRespPayload) <> 48 then
      raise EDbWanProtocolException.Create('Invalid BIND_READY payload length');
    Move(LRespPayload[0], LObj.FBinding.RelaySessionId[0], 16);
    Move(LRespPayload[16], LObj.FBinding.HostBindNonce[0], 16);
    Move(LRespPayload[32], LObj.FBinding.JoinerBindNonce[0], 16);
    if AIsHost and (not CompareMem(@LObj.FBinding.HostBindNonce[0], @LClientNonce[0], 16)) then
      raise EDbWanAuthException.Create('Relay echoed mismatched HostBindNonce');
    if (not AIsHost) and (not CompareMem(@LObj.FBinding.JoinerBindNonce[0], @LClientNonce[0], 16)) then
      raise EDbWanAuthException.Create('Relay echoed mismatched JoinerBindNonce');
    Result := LObj;
  except
    LObj.Free;
    raise;
  end;
end;

procedure TDbOutboundRelayByteStream.ReadExact(var ABuffer; ACount, ATimeoutMs: Integer);
var
  LP: PByte;
  LRemain, LAvail, LCopy: Integer;
  LOp: Byte;
  LPayload: TBytes;
begin
  if ACount <= 0 then Exit;
  LP := @ABuffer;
  LRemain := ACount;
  while LRemain > 0 do
  begin
    LAvail := FReadLen - FReadPos;
    if LAvail > 0 then
    begin
      LCopy := LRemain;
      if LCopy > LAvail then LCopy := LAvail;
      Move(FReadBuf[FReadPos], LP^, LCopy);
      Inc(FReadPos, LCopy);
      Inc(LP, LCopy);
      Dec(LRemain, LCopy);
      Continue;
    end;
    if FPeerHalfClosed then
      raise EDbWanTruncatedStreamError.Create('Relay peer half-closed before CloseFinal');
    RecvDrl3Frame(LOp, LPayload, ATimeoutMs);
    case LOp of
      DRL3_OP_DATA:
        begin
          FReadBuf := LPayload;
          FReadPos := 0;
          FReadLen := Length(LPayload);
        end;
      DRL3_OP_PING:
        SendDrl3Frame(DRL3_OP_PONG, LPayload, ATimeoutMs);
      DRL3_OP_PONG:
        ; // ignore keepalive reply
      DRL3_OP_PEER_HALF_CLOSE:
        begin
          FPeerHalfClosed := True;
          raise EDbWanTruncatedStreamError.Create('Relay PEER_HALF_CLOSE before DBW3 CloseFinal');
        end;
      DRL3_OP_ERROR_CLOSE:
        raise EDbWanTruncatedStreamError.Create('Relay returned ERROR_CLOSE');
    else
      raise EDbWanProtocolException.CreateFmt('Unexpected DRL3 opcode: %d', [LOp]);
    end;
  end;
end;

procedure TDbOutboundRelayByteStream.WriteAll(const ABuffer; ACount, ATimeoutMs: Integer);
var
  LP: PByte;
  LRemain, LChunk: Integer;
  LFrag: TBytes;
begin
  if ACount <= 0 then Exit;
  FLock.Acquire;
  try
    LP := @ABuffer;
    LRemain := ACount;
    while LRemain > 0 do
    begin
      LChunk := LRemain;
      if LChunk > DRL3_MAX_DATA_LEN then LChunk := DRL3_MAX_DATA_LEN;
      SetLength(LFrag, LChunk);
      Move(LP^, LFrag[0], LChunk);
      SendDrl3Frame(DRL3_OP_DATA, LFrag, ATimeoutMs);
      Inc(LP, LChunk);
      Dec(LRemain, LChunk);
    end;
  finally
    FLock.Release;
  end;
end;

procedure TDbOutboundRelayByteStream.CloseStream;
var
  LEmpty: TBytes;
begin
  FLock.Acquire;
  try
    if FInner <> nil then
    begin
      try
        SetLength(LEmpty, 0);
        SendDrl3Frame(DRL3_OP_PEER_HALF_CLOSE, LEmpty, 1000);
      except
      end;
      FInner.CloseStream;
      FInner := nil;
    end;
  finally
    FLock.Release;
  end;
end;

function TDbOutboundRelayByteStream.GetPeerEndpointDesc: string;
begin
  Result := 'relay://' + FBinding.RelayHostLower;
end;

function TDbOutboundRelayByteStream.GetTransportKind: TDbWanTransportKind;
begin
  Result := tkRelay;
end;

function TDbOutboundRelayByteStream.GetRelayBinding: TDbWanRelayBinding;
begin
  Result := FBinding;
end;

end.

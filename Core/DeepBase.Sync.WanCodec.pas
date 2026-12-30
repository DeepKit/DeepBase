unit DeepBase.Sync.WanCodec;

{*******************************************************************************
  DeepBase.Sync.WanCodec - Pure Wire Codec for DBW3/DRL3/Confirm/Knock/Pairing
  Zero Winapi.*, Vcl.*, FMX.*, FireDAC*, or Data.* dependency.

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.Sync.Types.pas:BuildSyncConflictCopyPath。
  2. 不复用理由：WAN v3.1 需要 DBW3 24B AAD 帧头、DRL3 16B 外层帧头、156B 双边确认帧、
     44B O(1) 敲门包、DSWAN3/DSK3 Crockford-Base32+CRC、无偏 SAS 与全量作者 ID 冲突哈希，
     均不适合塞入既有 LAN 契约单元。
  3. 落位：新路径是 DeepBase/AGENTS.md Layout 清单中的 Core（Core/DeepBase.Sync.WanCodec.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  DeepBase.Sync.Types,
  DeepBase.Sync.WanTypes;

procedure WriteUInt16BE(var ABuf: TBytes; AOffset: Integer; AVal: Word);
procedure WriteUInt32BE(var ABuf: TBytes; AOffset: Integer; AVal: Cardinal);
procedure WriteUInt64BE(var ABuf: TBytes; AOffset: Integer; AVal: UInt64);
procedure WriteInt64BE(var ABuf: TBytes; AOffset: Integer; AVal: Int64);
function ReadUInt16BE(const ABuf: TBytes; AOffset: Integer): Word;
function ReadUInt32BE(const ABuf: TBytes; AOffset: Integer): Cardinal;
function ReadUInt64BE(const ABuf: TBytes; AOffset: Integer): UInt64;
function ReadInt64BE(const ABuf: TBytes; AOffset: Integer): Int64;

function BytesToHexLower(const ABuf: TBytes): string; overload;
function BytesToHexLower(APtr: PByte; ALen: Integer): string; overload;
function TryHexToBytes(const AHex: string; out AOut: TBytes): Boolean;
function Base64UrlEncode(const ABuf: TBytes): string;
function TryBase64UrlDecode(const AText: string; out AOut: TBytes): Boolean;
function ConstantTimeEqualPtr(const A, B: PByte; ALen: Integer): Boolean;

function ComputeCrc10(const ABytes: array of Byte; ALen: Integer): Word;
function ComputeCrc16Ccitt(const ABytes: TBytes; ALen: Integer): Word;

function EncodeHkdfInfo(const ALabel: string; const AParts: array of TBytes): TBytes;
function BuildDbw3Nonce12(const APrefix4: array of Byte; AFrameSeq: UInt64): TBytes;

function EncodeDbw3Header(const AHeader: TDbWanDbw3Header): TBytes;
function TryDecodeDbw3Header(const ABuf: TBytes; out AHeader: TDbWanDbw3Header;
  out AErr: string): Boolean;
function TryUnpadDbw3ControlPlain(const APlain: TBytes; out AUnpadded: TBytes;
  out AErr: string): Boolean;

function EncodeDrl3Header(const AHeader: TDbWanDrl3Header): TBytes;
function TryDecodeDrl3Header(const ABuf: TBytes; out AHeader: TDbWanDrl3Header;
  out AErr: string): Boolean;

function BuildConfirmFrameSignInput(const AFrame: TDbWanConfirmFrame): TBytes;
function EncodeConfirmFrame156(const AFrame: TDbWanConfirmFrame): TBytes;
function TryDecodeConfirmFrame156(const ABuf: TBytes; out AFrame: TDbWanConfirmFrame;
  out AErr: string): Boolean;

function BuildKnockMacInput(ARoutingTag: UInt64; const ARandomSalt: TBytes16): TBytes;
function EncodeKnockPacket44(const APkt: TDbWanKnockPacket): TBytes;
function TryDecodeKnockPacket44(const ABuf: TBytes; out APkt: TDbWanKnockPacket): Boolean;

function EncodeCrockfordBase32Bits(const AData: array of Byte; ABitCount: Integer): string;
function TryDecodeCrockfordBase32Bits(const AText: string; ABitCount: Integer;
  out AData: TBytes): Boolean;

function EncodeDsk3PairingKey(const AKey: TDbWanDsk3Key): string;
function TryDecodeDsk3PairingKey(const AText: string; out AKey: TDbWanDsk3Key;
  out AErr: string): Boolean;

function EncodeDswan3Uri(const AOffer: TDbWanUriOffer): string;
function TryDecodeDswan3Uri(const AText: string; out AOffer: TDbWanUriOffer;
  out AErr: string): Boolean;

function DeriveDeviceId16FromPub65(const APub65: TBytes65): TBytes16;
function DeriveHostPubFp128(const APub65: TBytes65): TBytes16;
function BuildWanTranscriptHash(
  const APairSessionId: TBytes16;
  const AHostDevId, AJoinerDevId: TBytes16;
  const AHostStaticPub65, AJoinerStaticPub65: TBytes65;
  const AHostEphPub65, AJoinerEphPub65: TBytes65;
  const AHostNonce, AJoinerNonce: TBytes32;
  ATransportKind: TDbWanTransportKind;
  const ARelayBinding: TDbWanRelayBinding;
  AIsPairingMode: Boolean): TBytes32;

function ComputeUnbiasedSas6(const ASasMaterial32: TBytes): string;

function ComputeWanConflictId10(
  const ANormRelPathUpper: string;
  const ABaseShaOrZeroHex: string;
  const ALoserAuthorDevId, AWinnerAuthorDevId: TBytes16;
  const ALoserShaHex, AWinnerShaHex: string): string;
function OrdinalUpperUtf16LEBytes(const ARelPath: string): TBytes;

function BuildWanConflictCopyPath(
  const ARelPath: string;
  const ALoserAuthorDevId: TBytes16;
  const AConflictId10: string): string;

procedure SelectSymmetricConflictWinner(
  const ADevA: TBytes16; const AShaA: string;
  const ADevB: TBytes16; const AShaB: string;
  out AWinnerDev, ALoserDev: TBytes16;
  out AWinnerSha, ALoserSha: string);

function IsSafeWanRelativePath(const ARelPath: string; out ANorm: string): Boolean;
function ComputeMailboxBucket(AUtcSec: Int64): Int64;
function ComputeAlternatingPollBuckets(AUtcLocal, AUtcHint: Int64;
  ACycleIndex: Integer): TArray<Int64>;
function EncodeMailboxSlotInput(const APublisherDevId: TBytes16; ABucketW: Int64): TBytes;
function EncodeMailboxAad(const APairId, APublisherDevId: TBytes16; ABucketW: Int64): TBytes;
function EncodePeerWindowKeyInput(const AListenerDevId: TBytes16; ABucketW: Int64): TBytes;

implementation

uses
  System.Hash,
  System.NetEncoding,
  System.Character;

const
  CROCKFORD_ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

procedure AppendBytes(var ADst: TBytes; const ASrc: array of Byte);
var
  LOld, LAdd: Integer;
begin
  LAdd := Length(ASrc);
  if LAdd = 0 then Exit;
  LOld := Length(ADst);
  SetLength(ADst, LOld + LAdd);
  Move(ASrc[0], ADst[LOld], LAdd);
end;

procedure AppendRawBytes(var ADst: TBytes; const ASrc: TBytes);
var
  LOld, LAdd: Integer;
begin
  LAdd := Length(ASrc);
  if LAdd = 0 then Exit;
  LOld := Length(ADst);
  SetLength(ADst, LOld + LAdd);
  Move(ASrc[0], ADst[LOld], LAdd);
end;

procedure AppendUInt16BE(var ADst: TBytes; AVal: Word);
var
  LOff: Integer;
begin
  LOff := Length(ADst);
  SetLength(ADst, LOff + 2);
  WriteUInt16BE(ADst, LOff, AVal);
end;

procedure AppendUInt32BE(var ADst: TBytes; AVal: Cardinal);
var
  LOff: Integer;
begin
  LOff := Length(ADst);
  SetLength(ADst, LOff + 4);
  WriteUInt32BE(ADst, LOff, AVal);
end;

procedure AppendLenPrefixedUtf8(var ADst: TBytes; const S: string);
var
  LB: TBytes;
begin
  LB := TEncoding.UTF8.GetBytes(S);
  if Length(LB) > 65535 then
    raise EDbWanProtocolException.Create('UTF-8 field exceeds uint16 limit');
  AppendUInt16BE(ADst, Word(Length(LB)));
  AppendRawBytes(ADst, LB);
end;

procedure WriteUInt16BE(var ABuf: TBytes; AOffset: Integer; AVal: Word);
begin
  ABuf[AOffset] := Byte((AVal shr 8) and $FF);
  ABuf[AOffset + 1] := Byte(AVal and $FF);
end;

procedure WriteUInt32BE(var ABuf: TBytes; AOffset: Integer; AVal: Cardinal);
begin
  ABuf[AOffset] := Byte((AVal shr 24) and $FF);
  ABuf[AOffset + 1] := Byte((AVal shr 16) and $FF);
  ABuf[AOffset + 2] := Byte((AVal shr 8) and $FF);
  ABuf[AOffset + 3] := Byte(AVal and $FF);
end;

procedure WriteUInt64BE(var ABuf: TBytes; AOffset: Integer; AVal: UInt64);
begin
  WriteUInt32BE(ABuf, AOffset, Cardinal((AVal shr 32) and $FFFFFFFF));
  WriteUInt32BE(ABuf, AOffset + 4, Cardinal(AVal and $FFFFFFFF));
end;

procedure WriteInt64BE(var ABuf: TBytes; AOffset: Integer; AVal: Int64);
begin
  WriteUInt64BE(ABuf, AOffset, UInt64(AVal));
end;

function ReadUInt16BE(const ABuf: TBytes; AOffset: Integer): Word;
begin
  Result := (Word(ABuf[AOffset]) shl 8) or Word(ABuf[AOffset + 1]);
end;

function ReadUInt32BE(const ABuf: TBytes; AOffset: Integer): Cardinal;
begin
  Result := (Cardinal(ABuf[AOffset]) shl 24) or
            (Cardinal(ABuf[AOffset + 1]) shl 16) or
            (Cardinal(ABuf[AOffset + 2]) shl 8) or
            Cardinal(ABuf[AOffset + 3]);
end;

function ReadUInt64BE(const ABuf: TBytes; AOffset: Integer): UInt64;
begin
  Result := (UInt64(ReadUInt32BE(ABuf, AOffset)) shl 32) or
            UInt64(ReadUInt32BE(ABuf, AOffset + 4));
end;

function ReadInt64BE(const ABuf: TBytes; AOffset: Integer): Int64;
begin
  Result := Int64(ReadUInt64BE(ABuf, AOffset));
end;

function BytesToHexLower(APtr: PByte; ALen: Integer): string;
const
  HEX: array[0..15] of Char = '0123456789abcdef';
var
  I: Integer;
begin
  SetLength(Result, ALen * 2);
  for I := 0 to ALen - 1 do
  begin
    Result[I * 2 + 1] := HEX[(APtr[I] shr 4) and $0F];
    Result[I * 2 + 2] := HEX[APtr[I] and $0F];
  end;
end;

function BytesToHexLower(const ABuf: TBytes): string;
begin
  if Length(ABuf) = 0 then Exit('');
  Result := BytesToHexLower(@ABuf[0], Length(ABuf));
end;

function TryHexToBytes(const AHex: string; out AOut: TBytes): Boolean;
var
  S: string;
  I, V: Integer;
begin
  SetLength(AOut, 0);
  S := Trim(AHex);
  if (Length(S) mod 2) <> 0 then Exit(False);
  SetLength(AOut, Length(S) div 2);
  for I := 0 to High(AOut) do
  begin
    if not TryStrToInt('$' + Copy(S, I * 2 + 1, 2), V) then
    begin
      SetLength(AOut, 0);
      Exit(False);
    end;
    AOut[I] := Byte(V);
  end;
  Result := True;
end;

function Base64UrlEncode(const ABuf: TBytes): string;
begin
  Result := TNetEncoding.Base64.EncodeBytesToString(ABuf);
  Result := StringReplace(Result, #13, '', [rfReplaceAll]);
  Result := StringReplace(Result, #10, '', [rfReplaceAll]);
  Result := StringReplace(Result, '+', '-', [rfReplaceAll]);
  Result := StringReplace(Result, '/', '_', [rfReplaceAll]);
  Result := StringReplace(Result, '=', '', [rfReplaceAll]);
end;

function TryBase64UrlDecode(const AText: string; out AOut: TBytes): Boolean;
var
  S: string;
begin
  SetLength(AOut, 0);
  S := StringReplace(StringReplace(Trim(AText), '-', '+', [rfReplaceAll]), '_', '/', [rfReplaceAll]);
  while (Length(S) mod 4) <> 0 do
    S := S + '=';
  try
    AOut := TNetEncoding.Base64.DecodeStringToBytes(S);
    Result := True;
  except
    SetLength(AOut, 0);
    Result := False;
  end;
end;

function ConstantTimeEqualPtr(const A, B: PByte; ALen: Integer): Boolean;
var
  I: Integer;
  LDiff: Byte;
begin
  LDiff := 0;
  for I := 0 to ALen - 1 do
    LDiff := LDiff or (A[I] xor B[I]);
  Result := LDiff = 0;
end;

function ComputeCrc10(const ABytes: array of Byte; ALen: Integer): Word;
var
  I, J: Integer;
  LCrc: Word;
begin
  LCrc := $03FF;
  for I := 0 to ALen - 1 do
  begin
    LCrc := LCrc xor (Word(ABytes[I]) shl 2);
    for J := 0 to 7 do
      if (LCrc and $0200) <> 0 then
        LCrc := ((LCrc shl 1) xor $0233) and $03FF
      else
        LCrc := (LCrc shl 1) and $03FF;
  end;
  Result := LCrc and $03FF;
end;

function ComputeCrc16Ccitt(const ABytes: TBytes; ALen: Integer): Word;
var
  I, J: Integer;
  LCrc: Word;
begin
  LCrc := $FFFF;
  for I := 0 to ALen - 1 do
  begin
    LCrc := LCrc xor (Word(ABytes[I]) shl 8);
    for J := 0 to 7 do
      if (LCrc and $8000) <> 0 then
        LCrc := (LCrc shl 1) xor $1021
      else
        LCrc := LCrc shl 1;
  end;
  Result := LCrc;
end;

function EncodeHkdfInfo(const ALabel: string; const AParts: array of TBytes): TBytes;
var
  I: Integer;
begin
  Result := TEncoding.ASCII.GetBytes('DBW3-HKDF');
  AppendLenPrefixedUtf8(Result, ALabel);
  SetLength(Result, Length(Result) + 1);
  Result[High(Result)] := Byte(Length(AParts));
  for I := 0 to High(AParts) do
  begin
    if Length(AParts[I]) > 65535 then
      raise EDbWanProtocolException.Create('HKDF info part too large');
    AppendUInt16BE(Result, Word(Length(AParts[I])));
    AppendRawBytes(Result, AParts[I]);
  end;
end;

function BuildDbw3Nonce12(const APrefix4: array of Byte; AFrameSeq: UInt64): TBytes;
begin
  if Length(APrefix4) <> 4 then
    raise EDbWanProtocolException.Create('Nonce prefix must be 4 bytes');
  SetLength(Result, DBW3_NONCE_LEN);
  Move(APrefix4[0], Result[0], 4);
  WriteUInt64BE(Result, 4, AFrameSeq);
end;

function EncodeDbw3Header(const AHeader: TDbWanDbw3Header): TBytes;
begin
  if (AHeader.Flags and (not DBW3_FLAG_PADDED)) <> 0 then
    raise EDbWanProtocolException.Create('Unsupported DBW3 flag bits');
  if AHeader.CipherPayloadLen > DBW3_MAX_CIPHER_LEN then
    raise EDbWanProtocolException.Create('DBW3 ciphertext exceeds maximum cap');
  SetLength(Result, DBW3_HEADER_LEN);
  Move(DBW3_MAGIC[0], Result[0], 4);
  Result[4] := DBW3_PROTO_VERSION;
  Result[5] := AHeader.FrameType;
  Result[6] := AHeader.Flags;
  Result[7] := 0;
  WriteUInt64BE(Result, 8, AHeader.FrameSeq);
  WriteUInt32BE(Result, 16, AHeader.RequestId);
  WriteUInt32BE(Result, 20, AHeader.CipherPayloadLen);
end;

function TryDecodeDbw3Header(const ABuf: TBytes; out AHeader: TDbWanDbw3Header;
  out AErr: string): Boolean;
begin
  Result := False;
  AHeader := Default(TDbWanDbw3Header);
  if Length(ABuf) <> DBW3_HEADER_LEN then begin AErr := 'bad header length'; Exit; end;
  if not CompareMem(@ABuf[0], @DBW3_MAGIC[0], 4) then begin AErr := 'bad DBW3 magic'; Exit; end;
  if ABuf[4] <> DBW3_PROTO_VERSION then begin AErr := 'unsupported DBW3 version'; Exit; end;
  if (ABuf[6] and (not DBW3_FLAG_PADDED)) <> 0 then begin AErr := 'unknown DBW3 flags'; Exit; end;
  if ABuf[7] <> 0 then begin AErr := 'non-zero DBW3 reserved byte'; Exit; end;
  AHeader.Version := ABuf[4];
  AHeader.FrameType := ABuf[5];
  AHeader.Flags := ABuf[6];
  AHeader.Reserved := ABuf[7];
  AHeader.FrameSeq := ReadUInt64BE(ABuf, 8);
  AHeader.RequestId := ReadUInt32BE(ABuf, 16);
  AHeader.CipherPayloadLen := ReadUInt32BE(ABuf, 20);
  if AHeader.CipherPayloadLen > DBW3_MAX_CIPHER_LEN then
  begin AErr := 'DBW3 payload exceeds 2MiB+4KiB cap'; Exit; end;
  AErr := '';
  Result := True;
end;

function TryUnpadDbw3ControlPlain(const APlain: TBytes; out AUnpadded: TBytes;
  out AErr: string): Boolean;
var
  LUnpadLen: Cardinal;
begin
  Result := False;
  SetLength(AUnpadded, 0);
  AErr := '';
  if Length(APlain) < 4 then
  begin
    AErr := 'Bad padded frame';
    Exit;
  end;
  LUnpadLen := ReadUInt32BE(APlain, 0);
  if Int64(LUnpadLen) > Int64(Length(APlain)) - 4 then
  begin
    AErr := 'Invalid padded payload length';
    Exit;
  end;
  SetLength(AUnpadded, Integer(LUnpadLen));
  if LUnpadLen > 0 then
    Move(APlain[4], AUnpadded[0], Integer(LUnpadLen));
  Result := True;
end;

function EncodeDrl3Header(const AHeader: TDbWanDrl3Header): TBytes;
begin
  if AHeader.PayloadLen > DRL3_MAX_DATA_LEN then
    raise EDbWanProtocolException.Create('DRL3 payload exceeds 64 KiB cap');
  SetLength(Result, DRL3_HEADER_LEN);
  Move(DRL3_MAGIC[0], Result[0], 4);
  Result[4] := AHeader.RelayOp;
  Result[5] := AHeader.Flags;
  WriteUInt16BE(Result, 6, 0);
  WriteUInt32BE(Result, 8, AHeader.OuterSeq);
  WriteUInt32BE(Result, 12, AHeader.PayloadLen);
end;

function TryDecodeDrl3Header(const ABuf: TBytes; out AHeader: TDbWanDrl3Header;
  out AErr: string): Boolean;
begin
  Result := False;
  AHeader := Default(TDbWanDrl3Header);
  if Length(ABuf) <> DRL3_HEADER_LEN then begin AErr := 'bad DRL3 header length'; Exit; end;
  if not CompareMem(@ABuf[0], @DRL3_MAGIC[0], 4) then begin AErr := 'bad DRL3 magic'; Exit; end;
  if ABuf[5] <> 0 then begin AErr := 'unknown DRL3 flags'; Exit; end;
  if ReadUInt16BE(ABuf, 6) <> 0 then begin AErr := 'non-zero DRL3 reserved bytes'; Exit; end;
  AHeader.RelayOp := ABuf[4];
  AHeader.Flags := ABuf[5];
  AHeader.Reserved := 0;
  AHeader.OuterSeq := ReadUInt32BE(ABuf, 8);
  AHeader.PayloadLen := ReadUInt32BE(ABuf, 12);
  if AHeader.PayloadLen > DRL3_MAX_DATA_LEN then
  begin AErr := 'DRL3 payload exceeds 64 KiB cap'; Exit; end;
  AErr := '';
  Result := True;
end;

function BuildConfirmFrameSignInput(const AFrame: TDbWanConfirmFrame): TBytes;
var
  LPrefix: TBytes;
begin
  LPrefix := TEncoding.ASCII.GetBytes('DBSYNC-CONFIRM-SIG-V3');
  SetLength(Result, Length(LPrefix) + DBCF_SIGN_PART_LEN);
  Move(LPrefix[0], Result[0], Length(LPrefix));
  Move(DBCF_MAGIC[0], Result[Length(LPrefix) + 0], 4);
  Result[Length(LPrefix) + 4] := AFrame.ProtoVer;
  Result[Length(LPrefix) + 5] := AFrame.SenderRole;
  Result[Length(LPrefix) + 6] := AFrame.ExplicitUserConfirmed;
  Result[Length(LPrefix) + 7] := 0;
  Move(AFrame.PairSessionId[0], Result[Length(LPrefix) + 8], 16);
  Move(AFrame.SenderDeviceId[0], Result[Length(LPrefix) + 24], 16);
  Move(AFrame.SenderConfirmNonce[0], Result[Length(LPrefix) + 40], 16);
  WriteUInt32BE(Result, Length(LPrefix) + 56, AFrame.ConfirmCounter);
  Move(AFrame.TranscriptHash[0], Result[Length(LPrefix) + 60], 32);
end;

function EncodeConfirmFrame156(const AFrame: TDbWanConfirmFrame): TBytes;
begin
  SetLength(Result, DBCF_FRAME_LEN);
  Move(DBCF_MAGIC[0], Result[0], 4);
  Result[4] := AFrame.ProtoVer;
  Result[5] := AFrame.SenderRole;
  Result[6] := AFrame.ExplicitUserConfirmed;
  Result[7] := 0;
  Move(AFrame.PairSessionId[0], Result[8], 16);
  Move(AFrame.SenderDeviceId[0], Result[24], 16);
  Move(AFrame.SenderConfirmNonce[0], Result[40], 16);
  WriteUInt32BE(Result, 56, AFrame.ConfirmCounter);
  Move(AFrame.TranscriptHash[0], Result[60], 32);
  Move(AFrame.SignatureP1363[0], Result[92], 64);
end;

function TryDecodeConfirmFrame156(const ABuf: TBytes; out AFrame: TDbWanConfirmFrame;
  out AErr: string): Boolean;
begin
  Result := False;
  AFrame := Default(TDbWanConfirmFrame);
  if Length(ABuf) <> DBCF_FRAME_LEN then begin AErr := 'bad ConfirmFrame length'; Exit; end;
  if not CompareMem(@ABuf[0], @DBCF_MAGIC[0], 4) then begin AErr := 'bad DBCF magic'; Exit; end;
  if ABuf[4] <> DBW3_PROTO_VERSION then begin AErr := 'bad ConfirmFrame version'; Exit; end;
  if (ABuf[5] <> DB_WAN_PAIR_ROLE_HOST) and (ABuf[5] <> DB_WAN_PAIR_ROLE_JOINER) then
  begin AErr := 'bad sender role'; Exit; end;
  if ABuf[6] <> 1 then begin AErr := 'peer did not explicitly confirm'; Exit; end;
  if ABuf[7] <> 0 then begin AErr := 'non-zero ConfirmFrame reserved byte'; Exit; end;
  AFrame.ProtoVer := ABuf[4];
  AFrame.SenderRole := ABuf[5];
  AFrame.ExplicitUserConfirmed := ABuf[6];
  AFrame.Reserved := 0;
  Move(ABuf[8], AFrame.PairSessionId[0], 16);
  Move(ABuf[24], AFrame.SenderDeviceId[0], 16);
  Move(ABuf[40], AFrame.SenderConfirmNonce[0], 16);
  AFrame.ConfirmCounter := ReadUInt32BE(ABuf, 56);
  if AFrame.ConfirmCounter <> 1 then begin AErr := 'invalid confirm counter'; Exit; end;
  Move(ABuf[60], AFrame.TranscriptHash[0], 32);
  Move(ABuf[92], AFrame.SignatureP1363[0], 64);
  AErr := '';
  Result := True;
end;

function BuildKnockMacInput(ARoutingTag: UInt64; const ARandomSalt: TBytes16): TBytes;
var
  LPrefix: TBytes;
begin
  LPrefix := TEncoding.ASCII.GetBytes('DBSYNC-KNOCK-MAC-V3');
  SetLength(Result, Length(LPrefix) + 8 + 16);
  Move(LPrefix[0], Result[0], Length(LPrefix));
  WriteUInt64BE(Result, Length(LPrefix), ARoutingTag);
  Move(ARandomSalt[0], Result[Length(LPrefix) + 8], 16);
end;

function EncodeKnockPacket44(const APkt: TDbWanKnockPacket): TBytes;
begin
  SetLength(Result, DB_WAN_KNOCK_LEN);
  WriteUInt64BE(Result, 0, APkt.RoutingTag);
  Move(APkt.RandomSalt[0], Result[8], 16);
  Move(APkt.KnockMac[0], Result[24], 20);
end;

function TryDecodeKnockPacket44(const ABuf: TBytes; out APkt: TDbWanKnockPacket): Boolean;
begin
  APkt := Default(TDbWanKnockPacket);
  if Length(ABuf) <> DB_WAN_KNOCK_LEN then Exit(False);
  APkt.RoutingTag := ReadUInt64BE(ABuf, 0);
  Move(ABuf[8], APkt.RandomSalt[0], 16);
  Move(ABuf[24], APkt.KnockMac[0], 20);
  Result := True;
end;

function EncodeCrockfordBase32Bits(const AData: array of Byte; ABitCount: Integer): string;
var
  LChars, LPos, LBit, LVal: Integer;
  LByteIdx, LBitInByte: Integer;
begin
  LChars := (ABitCount + 4) div 5;
  SetLength(Result, LChars);
  for LPos := 0 to LChars - 1 do
  begin
    LVal := 0;
    for LBit := 0 to 4 do
    begin
      LVal := LVal shl 1;
      if (LPos * 5 + LBit) < ABitCount then
      begin
        LByteIdx := (LPos * 5 + LBit) shr 3;
        LBitInByte := 7 - ((LPos * 5 + LBit) and 7);
        if (AData[LByteIdx] and (1 shl LBitInByte)) <> 0 then
          LVal := LVal or 1;
      end;
    end;
    Result[LPos + 1] := CROCKFORD_ALPHABET[LVal + 1];
  end;
end;

function TryCrockfordValue(ACh: Char; out AVal: Integer): Boolean;
var
  U: Char;
begin
  U := UpCase(ACh);
  if U = 'O' then U := '0'
  else if (U = 'I') or (U = 'L') then U := '1';
  AVal := Pos(U, CROCKFORD_ALPHABET) - 1;
  Result := AVal >= 0;
end;

function TryDecodeCrockfordBase32Bits(const AText: string; ABitCount: Integer;
  out AData: TBytes): Boolean;
var
  LClean: string;
  C: Char;
  LExpectedChars, LOutBytes, LPos, LBit, LVal, LTotalBit, LByteIdx, LBitInByte: Integer;
begin
  Result := False;
  SetLength(AData, 0);
  LClean := '';
  for C in AText do
    if (C <> '-') and (C <> ' ') and (C <> #9) then
      LClean := LClean + C;
  LExpectedChars := (ABitCount + 4) div 5;
  if Length(LClean) <> LExpectedChars then Exit;
  LOutBytes := (ABitCount + 7) div 8;
  SetLength(AData, LOutBytes);
  FillChar(AData[0], LOutBytes, 0);
  for LPos := 0 to LExpectedChars - 1 do
  begin
    if not TryCrockfordValue(LClean[LPos + 1], LVal) then Exit;
    for LBit := 0 to 4 do
    begin
      LTotalBit := LPos * 5 + LBit;
      if LTotalBit >= ABitCount then
      begin
        if ((LVal shr (4 - LBit)) and 1) <> 0 then Exit; // non-zero pad bit rejected
      end
      else if ((LVal shr (4 - LBit)) and 1) <> 0 then
      begin
        LByteIdx := LTotalBit shr 3;
        LBitInByte := 7 - (LTotalBit and 7);
        AData[LByteIdx] := AData[LByteIdx] or Byte(1 shl LBitInByte);
      end;
    end;
  end;
  Result := True;
end;

function EncodeDsk3PairingKey(const AKey: TDbWanDsk3Key): string;
var
  LRaw: array[0..33] of Byte;
  LCrc: Word;
  LB32: string;
  I: Integer;
begin
  FillChar(LRaw, SizeOf(LRaw), 0);
  Move(AKey.OfferId[0], LRaw[0], 16);
  Move(AKey.ClaimSecret[0], LRaw[16], 16);
  LCrc := ComputeCrc10(LRaw, 32);
  LRaw[32] := Byte((LCrc shr 2) and $FF);
  LRaw[33] := Byte((LCrc and $03) shl 6);
  LB32 := EncodeCrockfordBase32Bits(LRaw, 266);
  Result := DB_WAN_DSK3_PREFIX;
  for I := 0 to 8 do
  begin
    if I > 0 then Result := Result + '-';
    Result := Result + Copy(LB32, I * 6 + 1, 6);
  end;
end;

function TryDecodeDsk3PairingKey(const AText: string; out AKey: TDbWanDsk3Key;
  out AErr: string): Boolean;
var
  LWork: string;
  LRaw: TBytes;
  LCrcGot, LCrcExp: Word;
begin
  Result := False;
  AKey := Default(TDbWanDsk3Key);
  LWork := Trim(AText);
  if SameText(Copy(LWork, 1, Length(DB_WAN_DSK3_PREFIX)), DB_WAN_DSK3_PREFIX) then
    LWork := Copy(LWork, Length(DB_WAN_DSK3_PREFIX) + 1, MaxInt);
  if not TryDecodeCrockfordBase32Bits(LWork, 266, LRaw) then
  begin AErr := '配对钥匙格式或填充校验无效'; Exit; end;
  if Length(LRaw) <> 34 then begin AErr := '配对钥匙长度无效'; Exit; end;
  LCrcGot := (Word(LRaw[32]) shl 2) or (Word(LRaw[33]) shr 6);
  LCrcExp := ComputeCrc10(LRaw, 32);
  if LCrcGot <> LCrcExp then begin AErr := '配对钥匙校验位不匹配，请检查是否漏字或错字'; Exit; end;
  Move(LRaw[0], AKey.OfferId[0], 16);
  Move(LRaw[16], AKey.ClaimSecret[0], 16);
  FillChar(LRaw[0], Length(LRaw), 0);
  AErr := '';
  Result := True;
end;

function EncodeDswan3Uri(const AOffer: TDbWanUriOffer): string;
var
  LBuf, LHostBytes: TBytes;
  LFiltered: TArray<TDbWanCandidate>;
  I: Integer;
  LCrc: Word;
begin
  LFiltered := TDbWanCandidatePolicy.NormalizeAndFilter(AOffer.Candidates, DB_WAN_MAX_CANDIDATES);
  SetLength(LBuf, 1 + 16 + 32 + 16 + 8 + 1);
  LBuf[0] := DBW3_PROTO_VERSION;
  Move(AOffer.PairSessionId[0], LBuf[1], 16);
  Move(AOffer.OneTimePairSecret[0], LBuf[17], 32);
  Move(AOffer.HostPubFp128[0], LBuf[49], 16);
  WriteInt64BE(LBuf, 65, AOffer.ExpiresAtUtcSec);
  LBuf[73] := Byte(Length(LFiltered));
  for I := 0 to High(LFiltered) do
  begin
    LHostBytes := TEncoding.UTF8.GetBytes(LFiltered[I].Host);
    SetLength(LBuf, Length(LBuf) + 1 + Length(LHostBytes) + 2);
    LBuf[Length(LBuf) - Length(LHostBytes) - 3] := Byte(Length(LHostBytes));
    if Length(LHostBytes) > 0 then
      Move(LHostBytes[0], LBuf[Length(LBuf) - Length(LHostBytes) - 2], Length(LHostBytes));
    WriteUInt16BE(LBuf, Length(LBuf) - 2, LFiltered[I].Port);
  end;
  LCrc := ComputeCrc16Ccitt(LBuf, Length(LBuf));
  AppendUInt16BE(LBuf, LCrc);
  Result := DB_WAN_DSWAN3_PREFIX + Base64UrlEncode(LBuf);
end;

function TryDecodeDswan3Uri(const AText: string; out AOffer: TDbWanUriOffer;
  out AErr: string): Boolean;
var
  LWork: string;
  LBuf: TBytes;
  LPos, LCount, I, LHLen: Integer;
  LCrcGot, LCrcExp: Word;
  LCands: TArray<TDbWanCandidate>;
begin
  Result := False;
  AOffer := Default(TDbWanUriOffer);
  LWork := Trim(AText);
  if not SameText(Copy(LWork, 1, Length(DB_WAN_DSWAN3_PREFIX)), DB_WAN_DSWAN3_PREFIX) then
  begin AErr := '远程直连配对串须以 DSWAN3: 开头'; Exit; end;
  LWork := Copy(LWork, Length(DB_WAN_DSWAN3_PREFIX) + 1, MaxInt);
  if not TryBase64UrlDecode(LWork, LBuf) then
  begin AErr := 'DSWAN3 配对串 Base64 解码失败'; Exit; end;
  if Length(LBuf) < 76 then begin AErr := 'DSWAN3 配对串长度不足'; Exit; end;
  LCrcGot := ReadUInt16BE(LBuf, Length(LBuf) - 2);
  LCrcExp := ComputeCrc16Ccitt(LBuf, Length(LBuf) - 2);
  if LCrcGot <> LCrcExp then begin AErr := 'DSWAN3 配对串校验失败'; Exit; end;
  if LBuf[0] <> DBW3_PROTO_VERSION then begin AErr := '不支持的配对串版本'; Exit; end;
  AOffer.Version := LBuf[0];
  Move(LBuf[1], AOffer.PairSessionId[0], 16);
  Move(LBuf[17], AOffer.OneTimePairSecret[0], 32);
  Move(LBuf[49], AOffer.HostPubFp128[0], 16);
  AOffer.ExpiresAtUtcSec := ReadInt64BE(LBuf, 65);
  LCount := LBuf[73];
  if LCount > DB_WAN_MAX_CANDIDATES then begin AErr := '候选地址数量超限'; Exit; end;
  LPos := 74;
  SetLength(LCands, LCount);
  for I := 0 to LCount - 1 do
  begin
    if LPos >= Length(LBuf) - 2 then begin AErr := '候选地址截断'; Exit; end;
    LHLen := LBuf[LPos]; Inc(LPos);
    if (LHLen = 0) or (LPos + LHLen + 2 > Length(LBuf) - 2) then
    begin AErr := '候选地址格式损坏'; Exit; end;
    LCands[I].Host := TEncoding.UTF8.GetString(LBuf, LPos, LHLen);
    Inc(LPos, LHLen);
    LCands[I].Port := ReadUInt16BE(LBuf, LPos);
    Inc(LPos, 2);
  end;
  if LPos <> Length(LBuf) - 2 then begin AErr := 'DSWAN3 存在多余尾部字节'; Exit; end;
  AOffer.Candidates := TDbWanCandidatePolicy.NormalizeAndFilter(LCands, DB_WAN_MAX_CANDIDATES);
  FillChar(LBuf[0], Length(LBuf), 0);
  AErr := '';
  Result := True;
end;

function Sha256Bytes(const AData: TBytes): TBytes;
var
  LH: THashSHA2;
begin
  LH := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(AData) > 0 then LH.Update(AData[0], Length(AData));
  Result := LH.HashAsBytes;
end;

function DeriveTag16(const ADomain: string; const APub65: TBytes65): TBytes16;
var
  LIn, LD: TBytes;
begin
  LIn := TEncoding.ASCII.GetBytes(ADomain);
  AppendBytes(LIn, APub65);
  LD := Sha256Bytes(LIn);
  Move(LD[0], Result[0], 16);
end;

function DeriveDeviceId16FromPub65(const APub65: TBytes65): TBytes16;
begin
  Result := DeriveTag16('DBSYNC-DEVID-V3', APub65);
end;

function DeriveHostPubFp128(const APub65: TBytes65): TBytes16;
begin
  Result := DeriveTag16('DBSYNC-PUBFP-V3', APub65);
end;

function BuildWanTranscriptHash(
  const APairSessionId: TBytes16;
  const AHostDevId, AJoinerDevId: TBytes16;
  const AHostStaticPub65, AJoinerStaticPub65: TBytes65;
  const AHostEphPub65, AJoinerEphPub65: TBytes65;
  const AHostNonce, AJoinerNonce: TBytes32;
  ATransportKind: TDbWanTransportKind;
  const ARelayBinding: TDbWanRelayBinding;
  AIsPairingMode: Boolean): TBytes32;
var
  LBuf, LD: TBytes;
begin
  LBuf := TEncoding.ASCII.GetBytes('DBSYNC-TRANSCRIPT-V3');
  AppendBytes(LBuf, [DBW3_PROTO_VERSION, Ord(AIsPairingMode), Ord(ATransportKind)]);
  AppendBytes(LBuf, APairSessionId);
  AppendBytes(LBuf, AHostDevId);
  AppendBytes(LBuf, AJoinerDevId);
  AppendBytes(LBuf, AHostStaticPub65);
  AppendBytes(LBuf, AJoinerStaticPub65);
  AppendBytes(LBuf, AHostEphPub65);
  AppendBytes(LBuf, AJoinerEphPub65);
  AppendBytes(LBuf, AHostNonce);
  AppendBytes(LBuf, AJoinerNonce);
  if ATransportKind = tkRelay then
  begin
    AppendLenPrefixedUtf8(LBuf, LowerCase(Trim(ARelayBinding.RelayHostLower)));
    AppendBytes(LBuf, ARelayBinding.RelaySpkiSha256);
    AppendBytes(LBuf, ARelayBinding.RelaySessionId);
    AppendBytes(LBuf, ARelayBinding.HostBindNonce);
    AppendBytes(LBuf, ARelayBinding.JoinerBindNonce);
  end;
  LD := Sha256Bytes(LBuf);
  Move(LD[0], Result[0], 32);
end;

function ComputeUnbiasedSas6(const ASasMaterial32: TBytes): string;
const
  SAS_BOUND = UInt64(4294000000); // floor(2^32 / 1000000) * 1000000
var
  I: Integer;
  LV: Cardinal;
  LExt: TBytes;
begin
  if Length(ASasMaterial32) < 32 then
    raise EDbWanProtocolException.Create('SAS material must be at least 32 bytes');
  for I := 0 to (Length(ASasMaterial32) div 4) - 1 do
  begin
    LV := ReadUInt32BE(ASasMaterial32, I * 4);
    if UInt64(LV) < SAS_BOUND then
      Exit(Format('%.6u', [LV mod 1000000]));
  end;
  LExt := Sha256Bytes(ASasMaterial32);
  for I := 0 to 7 do
  begin
    LV := ReadUInt32BE(LExt, I * 4);
    if UInt64(LV) < SAS_BOUND then
      Exit(Format('%.6u', [LV mod 1000000]));
  end;
  Result := Format('%.6u', [ReadUInt32BE(LExt, 0) mod 1000000]);
end;

function OrdinalUpperUtf16LEBytes(const ARelPath: string): TBytes;
var
  LNorm, LFolded, LUp: string;
  I: Integer;
  C: Char;
begin
  LNorm := StringReplace(ARelPath, '\', '/', [rfReplaceAll]);
  LFolded := '';
  for I := 1 to Length(LNorm) do
  begin
    C := LNorm[I];
    // Preserve 1-to-1 invariant ordinal mapping matching Win32 CompareStringOrdinal
    if (C = #$00DF) or (C = #$0131) or (C = #$017F) or (C = #$212A) then
      LFolded := LFolded + C
    else
    begin
      LUp := C.ToUpper;
      if Length(LUp) = 1 then
        LFolded := LFolded + LUp
      else
        LFolded := LFolded + C;
    end;
  end;
  Result := TEncoding.Unicode.GetBytes(LFolded);
end;

function ComputeWanConflictId10(
  const ANormRelPathUpper: string;
  const ABaseShaOrZeroHex: string;
  const ALoserAuthorDevId, AWinnerAuthorDevId: TBytes16;
  const ALoserShaHex, AWinnerShaHex: string): string;
var
  LBuf, LD, LBase, LLoser, LWinner: TBytes;
begin
  if not TryHexToBytes(ABaseShaOrZeroHex, LBase) or (Length(LBase) <> 32) then
  begin
    SetLength(LBase, 32);
    FillChar(LBase[0], 32, 0);
  end;
  if (not TryHexToBytes(ALoserShaHex, LLoser)) or (Length(LLoser) <> 32) or
     (not TryHexToBytes(AWinnerShaHex, LWinner)) or (Length(LWinner) <> 32) then
    raise EDbWanProtocolException.Create('Conflict SHA-256 input must be 32 bytes');
  LBuf := TEncoding.ASCII.GetBytes('DBSYNC-CONFLICT-V3');
  AppendRawBytes(LBuf, OrdinalUpperUtf16LEBytes(ANormRelPathUpper));
  AppendRawBytes(LBuf, LBase);
  AppendBytes(LBuf, ALoserAuthorDevId);
  AppendRawBytes(LBuf, LLoser);
  AppendBytes(LBuf, AWinnerAuthorDevId);
  AppendRawBytes(LBuf, LWinner);
  LD := Sha256Bytes(LBuf);
  Result := BytesToHexLower(@LD[0], 5);
end;

function BuildWanConflictCopyPath(
  const ARelPath: string;
  const ALoserAuthorDevId: TBytes16;
  const AConflictId10: string): string;
var
  LNorm, LDir, LFile, LExt, LStem, LDev4: string;
  LSlash, LDot: Integer;
begin
  if not IsSafeWanRelativePath(ARelPath, LNorm) then
    raise EDbWanPathSecurityException.CreateFmt('Unsafe conflict path: %s', [ARelPath]);
  LSlash := LNorm.LastIndexOf('/');
  if LSlash >= 0 then
  begin
    LDir := Copy(LNorm, 1, LSlash + 1);
    LFile := Copy(LNorm, LSlash + 2, MaxInt);
  end
  else
  begin
    LDir := '';
    LFile := LNorm;
  end;
  LDot := LFile.LastIndexOf('.');
  if LDot > 0 then
  begin
    LStem := Copy(LFile, 1, LDot);
    LExt := Copy(LFile, LDot + 1, MaxInt);
  end
  else
  begin
    LStem := LFile;
    LExt := '';
  end;
  LDev4 := BytesToHexLower(@ALoserAuthorDevId[0], 2);
  Result := LDir + LStem + '.conflict-' + LDev4 + '-' + LowerCase(AConflictId10) + LExt;
end;

procedure SelectSymmetricConflictWinner(
  const ADevA: TBytes16; const AShaA: string;
  const ADevB: TBytes16; const AShaB: string;
  out AWinnerDev, ALoserDev: TBytes16;
  out AWinnerSha, ALoserSha: string);
var
  LCmp: Integer;
begin
  LCmp := CompareText(AShaA, AShaB);
  if LCmp = 0 then
    LCmp := CompareText(BytesToHexLower(@ADevA[0], 16), BytesToHexLower(@ADevB[0], 16));
  if LCmp >= 0 then
  begin
    AWinnerDev := ADevA; AWinnerSha := LowerCase(AShaA);
    ALoserDev := ADevB;  ALoserSha := LowerCase(AShaB);
  end
  else
  begin
    AWinnerDev := ADevB; AWinnerSha := LowerCase(AShaB);
    ALoserDev := ADevA;  ALoserSha := LowerCase(AShaA);
  end;
end;

function IsSafeWanRelativePath(const ARelPath: string; out ANorm: string): Boolean;
var
  LSegs: TArray<string>;
  LSeg, LUpper: string;
begin
  Result := NormalizeSafeRelativeSyncPath(ARelPath, ANorm);
  if not Result then Exit;
  LSegs := ANorm.Split(['/']);
  for LSeg in LSegs do
  begin
    LUpper := UpperCase(LSeg);
    if (LUpper = 'CONIN$') or (LUpper = 'CONOUT$') or LUpper.StartsWith('.DBSYNC') then
    begin
      ANorm := '';
      Exit(False);
    end;
  end;
end;

function ComputeMailboxBucket(AUtcSec: Int64): Int64;
begin
  if AUtcSec >= 0 then
    Result := AUtcSec div DB_WAN_ROTATE_WINDOW_SEC
  else
    Result := ((AUtcSec + 1) div DB_WAN_ROTATE_WINDOW_SEC) - 1;
end;

function ComputeAlternatingPollBuckets(AUtcLocal, AUtcHint: Int64;
  ACycleIndex: Integer): TArray<Int64>;
var
  LWLocal, LWHint, LBase: Int64;
begin
  LWLocal := ComputeMailboxBucket(AUtcLocal);
  LWHint := ComputeMailboxBucket(AUtcHint);
  if (AUtcHint < DB_WAN_SERVER_TIME_MIN) or (AUtcHint > DB_WAN_SERVER_TIME_MAX) or
     (LWHint = LWLocal) then
    LBase := LWLocal
  else if (ACycleIndex and 1) = 0 then
    LBase := LWHint
  else
    LBase := LWLocal;
  SetLength(Result, 3);
  Result[0] := LBase - 1;
  Result[1] := LBase;
  Result[2] := LBase + 1;
end;

function EncodeMailboxSlotInput(const APublisherDevId: TBytes16; ABucketW: Int64): TBytes;
var
  LPrefix: TBytes;
begin
  LPrefix := TEncoding.ASCII.GetBytes('DBSYNC-RV-SLOT-V3');
  SetLength(Result, Length(LPrefix) + 16 + 8);
  Move(LPrefix[0], Result[0], Length(LPrefix));
  Move(APublisherDevId[0], Result[Length(LPrefix)], 16);
  WriteInt64BE(Result, Length(LPrefix) + 16, ABucketW);
end;

function EncodeMailboxAad(const APairId, APublisherDevId: TBytes16; ABucketW: Int64): TBytes;
var
  LPrefix: TBytes;
begin
  LPrefix := TEncoding.ASCII.GetBytes('DBSYNC-RV-AAD-V3');
  SetLength(Result, Length(LPrefix) + 16 + 16 + 8);
  Move(LPrefix[0], Result[0], Length(LPrefix));
  Move(APairId[0], Result[Length(LPrefix)], 16);
  Move(APublisherDevId[0], Result[Length(LPrefix) + 16], 16);
  WriteInt64BE(Result, Length(LPrefix) + 32, ABucketW);
end;

function EncodePeerWindowKeyInput(const AListenerDevId: TBytes16; ABucketW: Int64): TBytes;
var
  LPrefix: TBytes;
begin
  LPrefix := TEncoding.ASCII.GetBytes('DBSYNC-PEER-KNOCK-V3');
  SetLength(Result, Length(LPrefix) + 16 + 8);
  Move(LPrefix[0], Result[0], Length(LPrefix));
  Move(AListenerDevId[0], Result[Length(LPrefix)], 16);
  WriteInt64BE(Result, Length(LPrefix) + 16, ABucketW);
end;

end.

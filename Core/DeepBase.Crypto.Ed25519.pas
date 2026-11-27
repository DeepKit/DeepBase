unit DeepBase.Crypto.Ed25519;

interface

uses
  System.SysUtils,
  System.NetEncoding,
  DeepBase.Crypto.Hash;

type
  TEd25519PublicKey = record
    KeyId: string;
    PublicKeyBase64: string;
  end;

  TEd25519Verifier = class
  public
    class function Verify(const AMessage, ASignature,
      APublicKey: TBytes): Boolean; static;
    class function VerifyEncoded(const AMessage: TBytes; const ASignature,
      APublicKey: string): Boolean; static;
  end;

implementation

type
  TEd25519Field = array[0..15] of Int64;
  TEd25519Point = array[0..3] of TEd25519Field;

const
  Ed25519Order: array[0..3] of UInt64 = (
    UInt64(6346243789798364141),
    UInt64(1503914060200516822),
    0,
    UInt64(1152921504606846976)
  );
  Ed25519OrderLittle: array[0..31] of Byte = (
    $ed, $d3, $f5, $5c, $1a, $63, $12, $58,
    $d6, $9c, $f7, $a2, $de, $f9, $de, $14,
    $00, $00, $00, $00, $00, $00, $00, $00,
    $00, $00, $00, $00, $00, $00, $00, $10
  );
  Ed25519BasePointEncoded =
    '5866666666666666666666666666666666666666666666666666666666666666';
  Ed25519DEncoded =
    'a3785913ca4deb75abd841414d0a700098e879777940c78c73fe6f2bee6c0352';
  // (p+3)/8 = 2^252-2, little-endian — exponent of the square-root candidate.
  Ed25519SqrtExpEnc =
    'feffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff0f';
  // 2^((p-1)/4) = sqrt(-1) mod p, little-endian.
  Ed25519SqrtMinusOneEnc =
    'b0a00e4a271beec478e42fad0618432fa7d7fb3d99004d2b0bdfc14f8024832b';

function IsHexText(const AText: string): Boolean;
var
  I: Integer;
begin
  Result := (Length(AText) > 0) and (Length(AText) mod 2 = 0);
  if not Result then
    Exit;
  for I := 1 to Length(AText) do
    if not CharInSet(AText[I], ['0'..'9', 'a'..'f', 'A'..'F']) then
      Exit(False);
end;

function DecodeHexBytes(const AText: string; out ABytes: TBytes): Boolean;
var
  I, Value: Integer;
begin
  ABytes := nil;
  if not IsHexText(AText) then
    Exit(False);
  SetLength(ABytes, Length(AText) div 2);
  for I := 0 to Length(ABytes) - 1 do
  begin
    if not TryStrToInt('$' + Copy(AText, I * 2 + 1, 2), Value) then
      Exit(False);
    ABytes[I] := Byte(Value);
  end;
  Result := True;
end;

function DecodeEncodedBytes(const AText: string; out ABytes: TBytes): Boolean;
var
  Value: string;
begin
  ABytes := nil;
  Value := Trim(AText);
  if IsHexText(Value) then
    Exit(DecodeHexBytes(Value, ABytes));
  Value := Value.Replace('-', '+').Replace('_', '/');
  if Length(Value) mod 4 <> 0 then
    Value := Value + StringOfChar('=', (4 - Length(Value) mod 4) mod 4);
  try
    ABytes := TNetEncoding.Base64.DecodeStringToBytes(Value);
    Result := Length(ABytes) > 0;
  except
    Result := False;
  end;
end;

function Load16(const ABytes: TBytes; AOffset: Integer): Int64;
begin
  Result := ABytes[AOffset] or (ABytes[AOffset + 1] shl 8);
end;

procedure Store16(var ABytes: TBytes; AOffset: Integer; const AValue: Int64);
begin
  ABytes[AOffset] := Byte(AValue);
  ABytes[AOffset + 1] := Byte(AValue shr 8);
end;

procedure FieldZero(var AField: TEd25519Field);
var
  I: Integer;
begin
  for I := 0 to 15 do
    AField[I] := 0;
end;

procedure FieldOne(var AField: TEd25519Field);
begin
  FieldZero(AField);
  AField[0] := 1;
end;

// Delphi's shr is a logical shift, so negative limbs need an explicit
// floor division to keep the carry chain identical to the reference.
function FloorShift16(const AValue: Int64): Int64;
begin
  Result := (AValue - (AValue and $FFFF)) div 65536;
end;

procedure FieldCarry(var AField: TEd25519Field);
var
  I: Integer;
  Carry: Int64;
begin
  for I := 0 to 15 do
  begin
    Inc(AField[I], 65536);
    Carry := FloorShift16(AField[I]);
    if I = 15 then
      Inc(AField[0], Carry - 1 + 37 * (Carry - 1))
    else
      Inc(AField[I + 1], Carry - 1);
    AField[I] := AField[I] - (Carry shl 16);
  end;
end;

procedure FieldAdd(var AResult: TEd25519Field;
  const A, B: TEd25519Field);
var
  I: Integer;
begin
  for I := 0 to 15 do
    AResult[I] := A[I] + B[I];
end;

procedure FieldSub(var AResult: TEd25519Field;
  const A, B: TEd25519Field);
var
  I: Integer;
begin
  for I := 0 to 15 do
    AResult[I] := A[I] - B[I];
end;

procedure FieldMul(var AResult: TEd25519Field;
  const A, B: TEd25519Field);
var
  Temp: array[0..30] of Int64;
  I, J: Integer;
begin
  for I := Low(Temp) to High(Temp) do
    Temp[I] := 0;
  for I := 0 to 15 do
    for J := 0 to 15 do
      Inc(Temp[I + J], A[I] * B[J]);
  for I := 0 to 14 do
    Inc(Temp[I], 38 * Temp[I + 16]);
  for I := 0 to 15 do
    AResult[I] := Temp[I];
  FieldCarry(AResult);
  FieldCarry(AResult);
end;

procedure FieldSquare(var AResult: TEd25519Field;
  const A: TEd25519Field);
begin
  FieldMul(AResult, A, A);
end;

procedure FieldInvert(var AResult: TEd25519Field;
  const A: TEd25519Field);
var
  Temp: TEd25519Field;
  I: Integer;
begin
  Temp := A;
  for I := 253 downto 0 do
  begin
    FieldSquare(Temp, Temp);
    if (I <> 2) and (I <> 4) then
      FieldMul(Temp, Temp, A);
  end;
  AResult := Temp;
end;

procedure PowField(var AResult: TEd25519Field;
  const ABase: TEd25519Field; const AExponent: TBytes);
var
  Acc: TEd25519Field;
  Bit: Integer;
begin
  FieldOne(Acc);
  for Bit := (Length(AExponent) * 8 - 1) downto 0 do
  begin
    FieldSquare(Acc, Acc);
    if ((AExponent[Bit shr 3] shr (Bit and 7)) and 1) <> 0 then
      FieldMul(Acc, Acc, ABase);
  end;
  AResult := Acc;
end;

procedure FieldSelect(var A, B: Int64; const AChooseB: Int64);
var
  Mask, Temp: Int64;
begin
  Mask := 0 - AChooseB;
  Temp := Mask and (A xor B);
  A := A xor Temp;
  B := B xor Temp;
end;

procedure FieldFromBytes(var AField: TEd25519Field;
  const ABytes: TBytes);
var
  I: Integer;
begin
  FieldZero(AField);
  for I := 0 to 15 do
    AField[I] := Load16(ABytes, I * 2);
end;

procedure PackField(const AField: TEd25519Field; out ABytes: TBytes);
var
  Temp, Modulus: TEd25519Field;
  J, I: Integer;
  Borrow: Int64;
  Selector: Int64;
begin
  SetLength(ABytes, 32);
  Temp := AField;
  FieldCarry(Temp);
  FieldCarry(Temp);
  FieldCarry(Temp);
  for J := 0 to 1 do
  begin
    Modulus[0] := Temp[0] - 65517;
    for I := 1 to 14 do
    begin
      Borrow := Ord(Modulus[I - 1] < 0);
      Modulus[I] := Temp[I] - 65535 - Borrow;
      Modulus[I - 1] := Modulus[I - 1] and $FFFF;
    end;
    Borrow := Ord(Modulus[14] < 0);
    Modulus[15] := Temp[15] - 32767 - Borrow;
    Modulus[14] := Modulus[14] and $FFFF;
    Selector := 1 - Ord(Modulus[15] < 0);
    for I := 0 to 15 do
      FieldSelect(Temp[I], Modulus[I], Selector);
  end;
  for I := 0 to 15 do
    Store16(ABytes, I * 2, Temp[I] and 65535);
end;

function FieldsEqual(const A, B: TEd25519Field): Boolean;
var
  AText, BText: TBytes;
  Different: Byte;
  I: Integer;
begin
  PackField(A, AText);
  PackField(B, BText);
  Different := 0;
  for I := 0 to 31 do
    Different := Different or (AText[I] xor BText[I]);
  Result := Different = 0;
end;

function FieldIsZero(const AField: TEd25519Field): Boolean;
var
  Bytes: TBytes;
  Different: Byte;
  I: Integer;
begin
  PackField(AField, Bytes);
  Different := 0;
  for I := 0 to 31 do
    Different := Different or Bytes[I];
  Result := Different = 0;
end;

function DecodePoint(const ABytes: TBytes; out APoint: TEd25519Point): Boolean;
var
  Canonical, XBytes, ConstantBytes: TBytes;
  Sign: Byte;
  Y, Y2, X2, D, One, Temp, X, Zero: TEd25519Field;
  I: Integer;
begin
  Result := False;
  if Length(ABytes) <> 32 then
    Exit;
  Canonical := Copy(ABytes, 0, 32);
  Sign := Canonical[31] and $80;
  Canonical[31] := Canonical[31] and $7F;
  FieldFromBytes(Y, Canonical);
  PackField(Y, XBytes);
  if Length(Canonical) <> Length(XBytes) then
    Exit;
  for I := 0 to 31 do
    if Canonical[I] <> XBytes[I] then
      Exit;

  // Y must stay the affine y coordinate: APoint[1] and T = X*Y both use it,
  // so the square has to land in its own variable.
  FieldSquare(Y2, Y);
  FieldOne(One);
  FieldSub(X2, Y2, One);
  if not DecodeEncodedBytes(Ed25519DEncoded, ConstantBytes) then
    Exit;
  FieldFromBytes(D, ConstantBytes);
  FieldMul(Temp, D, Y2);
  FieldAdd(Temp, Temp, One);
  FieldInvert(Temp, Temp);
  FieldMul(X2, X2, Temp);

  // x = sqrt(u/v): the (p+3)/8 power is a root when it squares back to u/v,
  // otherwise multiplying it by sqrt(-1) gives the root; neither means the
  // encoded y is not on the curve.
  if not DecodeEncodedBytes(Ed25519SqrtExpEnc, ConstantBytes) then
    Exit;
  PowField(Temp, X2, ConstantBytes);
  FieldSquare(X, Temp);
  if not FieldsEqual(X, X2) then
  begin
    if not DecodeEncodedBytes(Ed25519SqrtMinusOneEnc, ConstantBytes) then
      Exit;
    FieldFromBytes(D, ConstantBytes);
    FieldMul(Temp, Temp, D);
    FieldSquare(X, Temp);
    if not FieldsEqual(X, X2) then
      Exit;
  end;
  PackField(Temp, XBytes);
  if ((XBytes[0] and 1) <> (Sign shr 7)) then
  begin
    FieldZero(Zero);
    FieldSub(X, Zero, Temp);
  end
  else
    X := Temp;
  if (Sign <> 0) and FieldIsZero(X) then
    Exit;

  APoint[0] := X;
  APoint[1] := Y;
  FieldOne(APoint[2]);
  FieldMul(APoint[3], X, Y);
  Result := True;
end;

procedure EncodePoint(const APoint: TEd25519Point; out ABytes: TBytes);
var
  X, Y, InverseZ: TEd25519Field;
  XBytes: TBytes;
begin
  FieldInvert(InverseZ, APoint[2]);
  FieldMul(X, APoint[0], InverseZ);
  FieldMul(Y, APoint[1], InverseZ);
  PackField(Y, ABytes);
  PackField(X, XBytes);
  ABytes[31] := ABytes[31] or (XBytes[0] and $80);
end;

procedure PointAdd(var AResult: TEd25519Point;
  const A, B: TEd25519Point);
var
  AValue, BValue, C, D, E, F, G, H, Temp, TwoD: TEd25519Field;
  ConstantBytes: TBytes;
begin
  FieldSub(AValue, A[1], A[0]);
  FieldSub(Temp, B[1], B[0]);
  FieldMul(AValue, AValue, Temp);
  FieldAdd(BValue, A[1], A[0]);
  FieldAdd(Temp, B[0], B[1]);
  FieldMul(BValue, BValue, Temp);
  FieldMul(C, A[3], B[3]);
  if not DecodeEncodedBytes(Ed25519DEncoded, ConstantBytes) then
    raise Exception.Create('invalid Ed25519 curve constant');
  FieldFromBytes(TwoD, ConstantBytes);
  FieldAdd(TwoD, TwoD, TwoD);
  FieldMul(C, C, TwoD);
  FieldMul(D, A[2], B[2]);
  FieldAdd(D, D, D);
  FieldSub(E, BValue, AValue);
  FieldSub(F, D, C);
  FieldAdd(G, D, C);
  FieldAdd(H, BValue, AValue);
  FieldMul(AResult[0], E, F);
  FieldMul(AResult[1], G, H);
  FieldMul(AResult[2], F, G);
  FieldMul(AResult[3], E, H);
end;

procedure PointDouble(var AResult: TEd25519Point;
  const APoint: TEd25519Point);
begin
  PointAdd(AResult, APoint, APoint);
end;

procedure ScalarMult(var APoint: TEd25519Point;
  const AScalar: TBytes; const ABase: TEd25519Point);
var
  Current, Temp: TEd25519Point;
  Bit: Integer;
begin
  Current := ABase;
  FieldZero(APoint[0]);
  FieldOne(APoint[1]);
  FieldOne(APoint[2]);
  FieldZero(APoint[3]);
  for Bit := 255 downto 0 do
  begin
    PointDouble(Temp, APoint);
    APoint := Temp;
    if ((AScalar[Bit shr 3] shr (Bit and 7)) and 1) <> 0 then
    begin
      PointAdd(Temp, APoint, Current);
      APoint := Temp;
    end;
  end;
end;

function ScalarLtOrder(const AScalar: TBytes): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(AScalar) <> 32 then
    Exit;
  for I := 31 downto 0 do
  begin
    if AScalar[I] < Ed25519OrderLittle[I] then
      Exit(True);
    if AScalar[I] > Ed25519OrderLittle[I] then
      Exit(False);
  end;
end;

procedure ReduceHashScalar(const AHash: TBytes; out AScalar: TBytes);
var
  Remainder: array[0..3] of UInt64;
  Bit, I: Integer;
  Carry, OldCarry, Borrow: UInt64;
  Borrowed, GreaterEqual: Boolean;
begin
  SetLength(AScalar, 32);
  for I := 0 to 3 do
    Remainder[I] := 0;
  for Bit := 511 downto 0 do
  begin
    Carry := ((AHash[Bit shr 3] shr (Bit and 7)) and 1);
    // Little-endian limbs: the incoming bit belongs to limb 0, and each limb's
    // overflow feeds the next higher limb, so this must run low to high.
    for I := 0 to 3 do
    begin
      OldCarry := Carry;
      Carry := Remainder[I] shr 63;
      Remainder[I] := (Remainder[I] shl 1) or OldCarry;
    end;
    GreaterEqual := True;
    for I := 3 downto 0 do
    begin
      if Remainder[I] > Ed25519Order[I] then
        Break;
      if Remainder[I] < Ed25519Order[I] then
      begin
        GreaterEqual := False;
        Break;
      end;
    end;
    if GreaterEqual then
    begin
      Borrow := 0;
      for I := 0 to 3 do
      begin
        Borrowed := Remainder[I] < Ed25519Order[I] + Borrow;
        Remainder[I] := Remainder[I] - Ed25519Order[I] - Borrow;
        Borrow := UInt64(Ord(Borrowed));
      end;
    end;
  end;
  for I := 0 to 31 do
    AScalar[I] := Byte((Remainder[I shr 3] shr ((I and 7) * 8)) and $FF);
end;

function BytesEqual(const A, B: TBytes): Boolean;
var
  Different: Byte;
  I: Integer;
begin
  if Length(A) <> Length(B) then
    Exit(False);
  Different := 0;
  for I := 0 to Length(A) - 1 do
    Different := Different or (A[I] xor B[I]);
  Result := Different = 0;
end;

class function TEd25519Verifier.Verify(const AMessage, ASignature,
  APublicKey: TBytes): Boolean;
var
  HashInput, Hash, ScalarH, ScalarS: TBytes;
  PublicPoint, RPoint, BasePoint, Right, Temp: TEd25519Point;
  BaseBytes, ExpectedBytes, RightBytes: TBytes;
  I: Integer;
begin
  Result := False;
  if (Length(ASignature) <> 64) or (Length(APublicKey) <> 32) then
    Exit;
  try
    SetLength(HashInput, 64 + Length(AMessage));
    for I := 0 to 31 do
    begin
      HashInput[I] := ASignature[I];
      HashInput[32 + I] := APublicKey[I];
    end;
    for I := 0 to Length(AMessage) - 1 do
      HashInput[64 + I] := AMessage[I];
    Hash := THashUtils.SHA512(HashInput);
    ReduceHashScalar(Hash, ScalarH);
    ScalarS := Copy(ASignature, 32, 32);
    if not ScalarLtOrder(ScalarS) then
      Exit;
    if not DecodePoint(APublicKey, PublicPoint) then
      Exit;
    if not DecodePoint(Copy(ASignature, 0, 32), RPoint) then
      Exit;
    if not DecodeEncodedBytes(Ed25519BasePointEncoded, BaseBytes) or
      not DecodePoint(BaseBytes, BasePoint) then
      Exit;
    ScalarMult(Temp, ScalarS, BasePoint);
    ScalarMult(Right, ScalarH, PublicPoint);
    PointAdd(Right, Right, RPoint);
    EncodePoint(Temp, ExpectedBytes);
    EncodePoint(Right, RightBytes);
    Result := BytesEqual(ExpectedBytes, RightBytes);
  except
    Result := False;
  end;
end;

class function TEd25519Verifier.VerifyEncoded(const AMessage: TBytes;
  const ASignature, APublicKey: string): Boolean;
var
  SignatureBytes, KeyBytes: TBytes;
begin
  Result := False;
  try
    if not DecodeEncodedBytes(ASignature, SignatureBytes) or
      not DecodeEncodedBytes(APublicKey, KeyBytes) then
      Exit;
    Result := Verify(AMessage, SignatureBytes, KeyBytes);
  except
    Result := False;
  end;
end;

end.

unit DeepBase.Crypto.JCS;

{ ============================================================================
  DeepBase.Crypto.JCS - RFC 8785 JSON Canonicalization Scheme (JCS)

  79.protocol §13：所有制品（参数、规则、DSL、JS、DLL、PluginHost、EXE）
  的统一 Manifest 使用同一 JCS 规范化后再签名/哈希，保证跨实现一致性。

  本单元是 RFC 8785 JCS 的唯一真相源。此前 Features/DeepBase.Config.Upload.pas
  持有同一份实现的副本（双实现 SSOT 漂移面），已收敛为 uses 引用本单元：
  不留兼容层、不留双写。
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.JSON,
  DeepBase.Crypto.Hash;

type
  { RFC 8785 JCS 规范化器：输入 TJSONValue，输出规范 JSON 字符串。 }
  TJsonCanonicalizer = class sealed
  private
    class function CanonicalizeValue(AValue: TJSONValue): string; static;
  public
    class function Canonicalize(AValue: TJSONValue): string; static;
    class function Sha256(AValue: TJSONValue): string; static;
  end;

  { RFC 8785 §3.2.2.2 JSON 字符串转义（JCS 公开组件，供制品统一复用）。 }
  function JsonString(const AValue: string): string;

implementation

uses
  System.Math,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.Character;

function JsonString(const AValue: string): string;
var
  I: Integer;
  C: Char;
begin
  Result := '"';
  I := 1;
  while I <= Length(AValue) do
  begin
    C := AValue[I];
    case Ord(C) of
      $08: Result := Result + '\b';
      $09: Result := Result + '\t';
      $0A: Result := Result + '\n';
      $0C: Result := Result + '\f';
      $0D: Result := Result + '\r';
      $22: Result := Result + '\"';
      $5C: Result := Result + '\\';
      $00..$07, $0B, $0E..$1F:
        Result := Result + '\u' + LowerCase(IntToHex(Ord(C), 4));
      $D800..$DBFF:
        begin
          if (I = Length(AValue)) or
             (Ord(AValue[I + 1]) < $DC00) or (Ord(AValue[I + 1]) > $DFFF) then
            raise EArgumentException.Create('JCS rejects an unpaired high surrogate');
          Result := Result + C + AValue[I + 1];
          Inc(I);
        end;
      $DC00..$DFFF:
        raise EArgumentException.Create('JCS rejects an unpaired low surrogate');
    else
      Result := Result + C;
    end;
    Inc(I);
  end;
  Result := Result + '"';
end;

{ RFC 8785 / ECMAScript Number::toString 以 IEEE-754 binary64 正确舍入为前提。
  Delphi RTL 的 StrToFloat / TryStrToFloat 对 >=17 位有效数字不是正确舍入：
  官方向量 '333333333.33333329' 被解析成 ...325（低 1 ULP），正确值是 ...331，
  最短往返输出因此错成 333333333.33333325。msvcrt 的 strtod 经 21 组边界
  向量（subnormal / max double / 2^53+1 / -0 / overflow）位模式对拍与
  Python float 逐值一致，故数值入口与往返回读统一走该正确舍入解析器。

  locale 加固（R2-7）：数值入口不再依赖进程/线程的运行时 locale。裸 strtod
  的小数点语义由 CRT 依 LC_NUMERIC 决定，属于「读全局可变状态」——它在不同
  区域设置下的行为不是本单元可证明的性质。改用 _strtod_l + 显式创建的
  C locale（_create_locale(LC_ALL, 'C')）在数值入口前置锁定十进制点语义：
  与运行时 locale 完全解耦，且只依赖 msvcrt 的 _l 族接口，不引入任何平台
  fallback、条件编译分支或第二套解析器。}
function crt_create_locale(Category: Integer; const LocaleName: PAnsiChar): Pointer;
  cdecl; external 'msvcrt.dll' name '_create_locale';

procedure crt_free_locale(Locale: Pointer);
  cdecl; external 'msvcrt.dll' name '_free_locale';

function crt_strtod_l(const S: PAnsiChar; EndPtr: Pointer; Locale: Pointer): Double;
  cdecl; external 'msvcrt.dll' name '_strtod_l';

const
  { LC_ALL = 0, LC_NUMERIC = 1（msvcrt 分类常量）。 }
  CRT_LC_ALL = 0;

var
  { 显式 C locale：数值入口唯一的小数点语义来源。
    单元初始化时创建、finalization 时释放，生命周期覆盖所有调用点。 }
  GCNumericLocale: Pointer = nil;

function JsonNumberToDouble(const AText: string): Double;
var
  A: AnsiString;
begin
  A := AnsiString(AText);
  // 前置固定十进制点语义：使用显式 C locale 解析，不读运行时 locale。
  Result := crt_strtod_l(PAnsiChar(A), nil, GCNumericLocale);
end;

function SameDoubleBits(A, B: Double): Boolean;
var
  BitsA, BitsB: Int64;
begin
  // 往返相等必须按 IEEE-754 位模式判定。此前用 ffGeneral 的 17 位字符串比较，
  // 1 ULP 差异会隐身，CanonicalNumber 的最短拼写循环因此提前收敛到 15 位。
  Move(A, BitsA, SizeOf(BitsA));
  Move(B, BitsB, SizeOf(BitsB));
  Result := BitsA = BitsB;
end;
function NormalizeExponent(const AValue: string): string;
var
  P, Exponent: Integer;
  Mantissa, ExpText: string;
begin
  Result := LowerCase(AValue);
  P := Pos('e', Result);
  if P = 0 then
    Exit;
  Mantissa := Copy(Result, 1, P - 1);
  ExpText := Copy(Result, P + 1, MaxInt);
  Exponent := StrToInt(ExpText);
  if Exponent >= 0 then
    Result := Mantissa + 'e+' + IntToStr(Exponent)
  else
    Result := Mantissa + 'e' + IntToStr(Exponent);
end;

function ScientificToDecimal(const AValue: string): string;
var
  EPos, DotPos, Exponent, DecimalPos: Integer;
  Mantissa, Digits: string;
  Negative: Boolean;
begin
  EPos := Pos('e', LowerCase(AValue));
  if EPos = 0 then
    Exit(AValue);
  Mantissa := Copy(AValue, 1, EPos - 1);
  Exponent := StrToInt(Copy(AValue, EPos + 1, MaxInt));
  Negative := (Mantissa <> '') and (Mantissa[1] = '-');
  if Negative then
    Delete(Mantissa, 1, 1);
  DotPos := Pos('.', Mantissa);
  if DotPos = 0 then
    DotPos := Length(Mantissa) + 1;
  Digits := StringReplace(Mantissa, '.', '', []);
  DecimalPos := DotPos - 1 + Exponent;
  if DecimalPos <= 0 then
    Result := '0.' + StringOfChar('0', -DecimalPos) + Digits
  else if DecimalPos >= Length(Digits) then
    Result := Digits + StringOfChar('0', DecimalPos - Length(Digits))
  else
    Result := Copy(Digits, 1, DecimalPos) + '.' +
      Copy(Digits, DecimalPos + 1, MaxInt);
  if Negative then
    Result := '-' + Result;
end;

function DecimalToScientific(const AValue: string): string;
var
  S, Digits: string;
  Negative: Boolean;
  DotPos, FirstNonZero, Exponent: Integer;
begin
  S := AValue;
  Negative := (S <> '') and (S[1] = '-');
  if Negative then
    Delete(S, 1, 1);
  DotPos := Pos('.', S);
  if DotPos = 0 then
    DotPos := Length(S) + 1;
  Digits := StringReplace(S, '.', '', []);
  FirstNonZero := 1;
  while (FirstNonZero <= Length(Digits)) and (Digits[FirstNonZero] = '0') do
    Inc(FirstNonZero);
  if FirstNonZero > Length(Digits) then
    Exit('0');
  Exponent := (DotPos - 1) - FirstNonZero;
  Delete(Digits, 1, FirstNonZero - 1);
  while (Length(Digits) > 1) and (Digits[Length(Digits)] = '0') do
    Delete(Digits, Length(Digits), 1);
  if Length(Digits) > 1 then
    Result := Digits[1] + '.' + Copy(Digits, 2, MaxInt)
  else
    Result := Digits;
  if Negative then
    Result := '-' + Result;
  if Exponent >= 0 then
    Result := Result + 'e+' + IntToStr(Exponent)
  else
    Result := Result + 'e' + IntToStr(Exponent);
end;

function CanonicalNumber(ANumber: TJSONNumber): string;
var
  Value, Parsed: Double;
  Precision, EPos, Exponent: Integer;
  Candidate, Best: string;
  Fmt: TFormatSettings;
begin
  Fmt := TFormatSettings.Invariant;
  Value := JsonNumberToDouble(ANumber.Value);
  if IsNan(Value) or IsInfinite(Value) then
    raise EArgumentException.Create('JCS rejects NaN and Infinity');
  if Value = 0 then
    Exit('0');

  Best := FloatToStrF(Value, ffGeneral, 17, 0, Fmt);
  // 从最短拼写向高精度枚举，取第一个按位往返相等者：即 ECMAScript
  // Number::toString / RFC 8785 要求的双精度最短往返表示。
  for Precision := 1 to 17 do
  begin
    Candidate := FloatToStrF(Value, ffGeneral, Precision, 0, Fmt);
    Parsed := JsonNumberToDouble(Candidate);
    if SameDoubleBits(Value, Parsed) then
    begin
      Best := Candidate;
      Break;
    end;
  end;
  Best := LowerCase(Best);
  EPos := Pos('e', Best);
  if EPos > 0 then
  begin
    Exponent := StrToInt(Copy(Best, EPos + 1, MaxInt));
    if (Exponent >= -6) and (Exponent < 21) then
      Best := ScientificToDecimal(Best)
    else
      Best := NormalizeExponent(Best);
  end
  else
  begin
    if (Abs(Value) >= 1E21) or (Abs(Value) < 1E-6) then
      Best := DecimalToScientific(Best);
  end;
  Result := Best;
end;

function CompareUtf16(const Left, Right: string): Integer;
var
  I, L: Integer;
begin
  L := Min(Length(Left), Length(Right));
  for I := 1 to L do
  begin
    if Ord(Left[I]) < Ord(Right[I]) then Exit(-1);
    if Ord(Left[I]) > Ord(Right[I]) then Exit(1);
  end;
  Result := Length(Left) - Length(Right);
end;

{ TJsonCanonicalizer }

class function TJsonCanonicalizer.CanonicalizeValue(
  AValue: TJSONValue): string;
var
  Obj: TJSONObject;
  Arr: TJSONArray;
  Names: TList<string>;
  Pair: TJSONPair;
  Name: string;
  I: Integer;
begin
  if AValue = nil then
    raise EArgumentNilException.Create('JSON value is required');
  if AValue is TJSONObject then
  begin
    Obj := TJSONObject(AValue);
    Names := TList<string>.Create(TComparer<string>.Construct(
      function(const Left, Right: string): Integer
      begin
        Result := CompareUtf16(Left, Right);
      end));
    try
      for Pair in Obj do
      begin
        if Names.Contains(Pair.JsonString.Value) then
          raise EArgumentException.CreateFmt('JCS rejects duplicate key: %s',
            [Pair.JsonString.Value]);
        Names.Add(Pair.JsonString.Value);
      end;
      Names.Sort;
      Result := '{';
      for I := 0 to Names.Count - 1 do
      begin
        if I > 0 then Result := Result + ',';
        Name := Names[I];
        Result := Result + JsonString(Name) + ':' +
          CanonicalizeValue(Obj.Values[Name]);
      end;
      Result := Result + '}';
    finally
      Names.Free;
    end;
  end
  else if AValue is TJSONArray then
  begin
    Arr := TJSONArray(AValue);
    Result := '[';
    for I := 0 to Arr.Count - 1 do
    begin
      if I > 0 then Result := Result + ',';
      Result := Result + CanonicalizeValue(Arr.Items[I]);
    end;
    Result := Result + ']';
  end
  else if AValue is TJSONString then
    Result := JsonString(TJSONString(AValue).Value)
  else if AValue is TJSONNumber then
    Result := CanonicalNumber(TJSONNumber(AValue))
  else if AValue is TJSONTrue then
    Result := 'true'
  else if AValue is TJSONFalse then
    Result := 'false'
  else if AValue is TJSONNull then
    Result := 'null'
  else
    raise EArgumentException.CreateFmt('Unsupported JSON type: %s',
      [AValue.ClassName]);
end;

class function TJsonCanonicalizer.Canonicalize(AValue: TJSONValue): string;
begin
  Result := CanonicalizeValue(AValue);
end;

class function TJsonCanonicalizer.Sha256(AValue: TJSONValue): string;
begin
  Result := THashUtils.SHA256(Canonicalize(AValue));
end;

initialization
  // 数值入口的十进制点语义在此显式锁定为 C locale：_create_locale 失败
  // （本机 msvcrt 必提供 'C'）即抛错，绝不降级到「读运行时 locale」——
  // 那会让数值结果取决于调用方的区域设置。
  GCNumericLocale := crt_create_locale(CRT_LC_ALL, 'C');
  if GCNumericLocale = nil then
    raise EArgumentException.Create(
      'JCS requires an explicit C locale for numeric parsing');

finalization
  if GCNumericLocale <> nil then
  begin
    crt_free_locale(GCNumericLocale);
    GCNumericLocale := nil;
  end;

end.

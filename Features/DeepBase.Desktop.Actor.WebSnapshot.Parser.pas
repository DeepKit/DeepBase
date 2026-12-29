unit DeepBase.Desktop.Actor.WebSnapshot.Parser;
{ ============================================================================
  DeepBase.Desktop.Actor.WebSnapshot.Parser - Pure-RTL FIPS 180-4 SHA-256,
  strict Wire v1 JSON validator/helpers, text sanitization, ref validation,
  and monotonic risk lattice evaluator.
  Zero Winapi/VCL/FMX/Browser/LLM dependencies.
  Belongs to: DeepBaseDesktopActor (sibling unit of WebSnapshot).
  ============================================================================ }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.JSON,
  System.RegularExpressions,
  DeepBase.Desktop.Actor.Types;

const
  WEBDOM_PARSER_MAX_SNAPSHOT_JSON_BYTES = 32768;
  WEBDOM_PARSER_MAX_LABEL_CHARS = 80;

function WebDomSha256HexImpl(const AData: TBytes): string;
function WebDomSha256StrImpl(const AText: string): string;
function SanitizeWebDomTextImpl(const AText: string; AMaxChars: Integer): string;
function IsValidWebDomRefIdImpl(const ARefId: string): Boolean;
function IsValidWebDomFrameRefIdImpl(const ARefId: string): Boolean;
function IsIconOnlyVisibleTextImpl(const AText: string): Boolean;
function MaxGuiRiskImpl(A, B: TGuiRiskLevel): TGuiRiskLevel;
procedure EvaluateWebDomLabelAndRiskImpl(const ALabelSources: TArray<string>;
  const ALabelText, AInputType: string; var AHasConflict, AHasHiddenOrPseudo: Boolean;
  var ARisk: TGuiRiskLevel);

function ValidateRawJsonWire(const AJson: string; out AErr: string): Boolean;
function FindJsonPair(AObj: TJSONObject; const AName: string): TJSONPair;
function TryGetReqStr(AObj: TJSONObject; const AName: string; out AVal: string): Boolean;
function GetOptStr(AObj: TJSONObject; const AName: string; out AValid: Boolean): string;
function TryGetReqInt64(AObj: TJSONObject; const AName: string; out AVal: Int64): Boolean;
function GetOptInt64(AObj: TJSONObject; const AName: string; ADefault: Int64;
  out AValid: Boolean): Int64;
function GetOptBool(AObj: TJSONObject; const AName: string; ADefault: Boolean;
  out AValid: Boolean): Boolean;
function GetOptStrArray(AObj: TJSONObject; const AName: string;
  out AValid: Boolean): TArray<string>;
function EscapePromptJson(const AJson: string): string;
function StrArrayToJsonArray(const AItems: TArray<string>): TJSONArray;

implementation

function WebDomSha256HexImpl(const AData: TBytes): string;
const
  K: array[0..63] of Cardinal = (
    $428A2F98, $71374491, $B5C0FBCF, $E9B5DBA5, $3956C25B, $59F111F1, $923F82A4, $AB1C5ED5,
    $D807AA98, $12835B01, $243185BE, $550C7DC3, $72BE5D74, $80DEB1FE, $9BDC06A7, $C19BF174,
    $E49B69C1, $EFBE4786, $0FC19DC6, $240CA1CC, $2DE92C6F, $4A7484AA, $5CB0A9DC, $76F988DA,
    $983E5152, $A831C66D, $B00327C8, $BF597FC7, $C6E00BF3, $D5A79147, $06CA6351, $14292967,
    $27B70A85, $2E1B2138, $4D2C6DFC, $53380D13, $650A7354, $766A0ABB, $81C2C92E, $92722C85,
    $A2BFE8A1, $A81A664B, $C24B8B70, $C76C51A3, $D192E819, $D6990624, $F40E3585, $106AA070,
    $19A4C116, $1E376C08, $2748774C, $34B0BCB5, $391C0CB3, $4ED8AA4A, $5B9CCA4F, $682E6FF3,
    $748F82EE, $78A5636F, $84C87814, $8CC70208, $90BEFFFA, $A4506CEB, $BEF9A3F7, $C67178F2
  );

  function RotR(AX: Cardinal; AN: Byte): Cardinal; inline;
  begin
    Result := (AX shr AN) or (AX shl (32 - AN));
  end;

var
  H: array[0..7] of Cardinal;
  W: array[0..63] of Cardinal;
  LPad: TBytes;
  LLen, LPadLen, I, J: Integer;
  LBitLen: UInt64;
  A, B, C, D, E, F, G, HH, S0, S1, Ch, Maj, T1, T2: Cardinal;
begin
  H[0] := $6A09E667; H[1] := $BB67AE85; H[2] := $3C6EF372; H[3] := $A54FF53A;
  H[4] := $510E527F; H[5] := $9B05688C; H[6] := $1F83D9AB; H[7] := $5BE0CD19;

  LLen := Length(AData);
  LBitLen := UInt64(LLen) * 8;
  LPadLen := LLen + 9;
  if (LPadLen mod 64) <> 0 then
    LPadLen := LPadLen + (64 - (LPadLen mod 64));
  SetLength(LPad, LPadLen);
  if LLen > 0 then
    Move(AData[0], LPad[0], LLen);
  LPad[LLen] := $80;
  for I := 0 to 7 do
    LPad[LPadLen - 1 - I] := Byte((LBitLen shr (I * 8)) and $FF);

  I := 0;
  while I < LPadLen do
  begin
    for J := 0 to 15 do
      W[J] := (Cardinal(LPad[I + J * 4]) shl 24) or
              (Cardinal(LPad[I + J * 4 + 1]) shl 16) or
              (Cardinal(LPad[I + J * 4 + 2]) shl 8) or
              Cardinal(LPad[I + J * 4 + 3]);
    for J := 16 to 63 do
    begin
      S0 := RotR(W[J - 15], 7) xor RotR(W[J - 15], 18) xor (W[J - 15] shr 3);
      S1 := RotR(W[J - 2], 17) xor RotR(W[J - 2], 19) xor (W[J - 2] shr 10);
      W[J] := Cardinal(W[J - 16] + S0 + W[J - 7] + S1);
    end;
    A := H[0]; B := H[1]; C := H[2]; D := H[3];
    E := H[4]; F := H[5]; G := H[6]; HH := H[7];
    for J := 0 to 63 do
    begin
      S1 := RotR(E, 6) xor RotR(E, 11) xor RotR(E, 25);
      Ch := (E and F) xor ((not E) and G);
      T1 := Cardinal(HH + S1 + Ch + K[J] + W[J]);
      S0 := RotR(A, 2) xor RotR(A, 13) xor RotR(A, 22);
      Maj := (A and B) xor (A and C) xor (B and C);
      T2 := Cardinal(S0 + Maj);
      HH := G; G := F; F := E; E := Cardinal(D + T1);
      D := C; C := B; B := A; A := Cardinal(T1 + T2);
    end;
    H[0] := Cardinal(H[0] + A); H[1] := Cardinal(H[1] + B);
    H[2] := Cardinal(H[2] + C); H[3] := Cardinal(H[3] + D);
    H[4] := Cardinal(H[4] + E); H[5] := Cardinal(H[5] + F);
    H[6] := Cardinal(H[6] + G); H[7] := Cardinal(H[7] + HH);
    Inc(I, 64);
  end;

  Result := LowerCase(Format('%.8x%.8x%.8x%.8x%.8x%.8x%.8x%.8x',
    [H[0], H[1], H[2], H[3], H[4], H[5], H[6], H[7]]));
end;

function WebDomSha256StrImpl(const AText: string): string;
begin
  Result := WebDomSha256HexImpl(TEncoding.UTF8.GetBytes(AText));
end;

function MaxGuiRiskImpl(A, B: TGuiRiskLevel): TGuiRiskLevel;
begin
  if Ord(A) >= Ord(B) then Result := A else Result := B;
end;

function IsStripCodePoint(ACode: Word): Boolean;
begin
  Result :=
    (ACode <= $001F) or
    ((ACode >= $007F) and (ACode <= $009F)) or
    (ACode = $061C) or
    (ACode = $200B) or (ACode = $200C) or (ACode = $200D) or
    (ACode = $200E) or (ACode = $200F) or
    ((ACode >= $202A) and (ACode <= $202E)) or
    (ACode = $2060) or
    ((ACode >= $2066) and (ACode <= $2069)) or
    (ACode = $FEFF);
end;

function SanitizeWebDomTextImpl(const AText: string; AMaxChars: Integer): string;
var
  LBuf: TStringBuilder;
  I: Integer;
  LCh: Char;
  LCode: Word;
  LPrevSpace: Boolean;
begin
  LBuf := TStringBuilder.Create(Length(AText));
  try
    LPrevSpace := True;
    for I := 1 to Length(AText) do
    begin
      LCh := AText[I];
      LCode := Ord(LCh);
      if (LCh = #9) or (LCh = #10) or (LCh = #13) or (LCh = ' ') or
         (LCode = $00A0) or (LCode = $3000) then
      begin
        if not LPrevSpace then
        begin
          LBuf.Append(' ');
          LPrevSpace := True;
        end;
        Continue;
      end;
      if IsStripCodePoint(LCode) then
        Continue;
      LBuf.Append(LCh);
      LPrevSpace := False;
    end;
    Result := Trim(LBuf.ToString);
  finally
    LBuf.Free;
  end;
  if (AMaxChars > 0) and (Length(Result) > AMaxChars) then
    Result := Copy(Result, 1, AMaxChars);
end;

function IsValidWebDomRefIdImpl(const ARefId: string): Boolean;
begin
  Result := TRegEx.IsMatch(ARefId, '^@[1-9][0-9]{0,3}$');
end;

function IsValidWebDomFrameRefIdImpl(const ARefId: string): Boolean;
begin
  Result := TRegEx.IsMatch(ARefId, '^@f[1-9][0-9]{0,2}$');
end;

function IsAsciiOrCjkWordChar(ACh: Char): Boolean;
var
  O: Word;
begin
  O := Ord(ACh);
  Result :=
    ((O >= Ord('0')) and (O <= Ord('9'))) or
    ((O >= Ord('a')) and (O <= Ord('z'))) or
    ((O >= Ord('A')) and (O <= Ord('Z'))) or
    ((O >= $3400) and (O <= $4DBF)) or
    ((O >= $4E00) and (O <= $9FFF)) or
    ((O >= $F900) and (O <= $FAFF));
end;

function IsIconOnlyVisibleTextImpl(const AText: string): Boolean;
var
  LClean: string;
  I, LNonSpaceCount: Integer;
begin
  LClean := SanitizeWebDomTextImpl(AText, WEBDOM_PARSER_MAX_LABEL_CHARS);
  if LClean = '' then
    Exit(True);
  LNonSpaceCount := 0;
  for I := 1 to Length(LClean) do
  begin
    if LClean[I] = ' ' then
      Continue;
    if IsAsciiOrCjkWordChar(LClean[I]) then
      Exit(False);
    Inc(LNonSpaceCount);
  end;
  Result := LNonSpaceCount <= 2;
end;

function StripSafeReadOnlyClaims(const AText: string): string;
begin
  Result := TRegEx.Replace(AText, '\[SAFE_READ_ONLY\]', '', [roIgnoreCase]);
  Result := Trim(Result);
end;

function ContainsAnyKeyword(const ALower: string; const AKeywords: array of string): Boolean;
var
  KW: string;
begin
  for KW in AKeywords do
    if Pos(KW, ALower) > 0 then
      Exit(True);
  Result := False;
end;

function ClassifyPhraseRisk(const AText: string; out AIsBenign: Boolean): TGuiRiskLevel;
const
  DESTRUCTIVE_KWS: array[0..10] of string = (
    '删除', '注销', '销毁', '彻底移除', '清空全部',
    'delete', 'destroy', 'revoke account', 'wipe', 'terminate account',
    'permanently remove'
  );
  COMMIT_KWS: array[0..25] of string = (
    '转账', '支付', '付款', '下单', '提交', '确认', '购买', '扣款', '解绑', '发送', '导出',
    'transfer', 'pay', 'payment', 'checkout', 'purchase', 'submit', 'confirm',
    'send money', 'wire', 'approve', 'authorize', 'export', 'withdraw', 'buy now',
    'place order'
  );
  BENIGN_KWS: array[0..17] of string = (
    'summary', 'details', 'detail', 'show', 'view', 'close', 'cancel', 'back', 'help', 'info',
    '详情', '摘要', '查看', '关闭', '取消', '返回', '帮助', '说明'
  );
var
  LClean: string;
begin
  Result := grlRead;
  LClean := LowerCase(StripSafeReadOnlyClaims(SanitizeWebDomTextImpl(AText, 256)));
  AIsBenign := False;
  if LClean = '' then
    Exit;
  if ContainsAnyKeyword(LClean, DESTRUCTIVE_KWS) then
    Exit(grlDestructive);
  if ContainsAnyKeyword(LClean, COMMIT_KWS) or
     TRegEx.IsMatch(LClean, '[$¥€£]\s*\d') then
    Exit(grlCommit);
  AIsBenign := ContainsAnyKeyword(LClean, BENIGN_KWS);
end;

function ExtractSubstantiveTokens(const AText: string): TArray<string>;
var
  LClean: string;
  LMatches: TMatchCollection;
  I: Integer;
begin
  Result := nil;
  LClean := LowerCase(StripSafeReadOnlyClaims(SanitizeWebDomTextImpl(AText, 256)));
  if LClean = '' then
    Exit;
  LMatches := TRegEx.Matches(LClean, '[a-z0-9]+|[\x{3400}-\x{4dbf}\x{4e00}-\x{9fff}]{1,6}');
  if LMatches.Count = 0 then
    Exit;
  SetLength(Result, LMatches.Count);
  for I := 0 to LMatches.Count - 1 do
    Result[I] := LMatches[I].Value;
end;

function TokenArraysOverlap(const A, B: TArray<string>): Boolean;
var
  X, Y: string;
begin
  for X in A do
    for Y in B do
      if (X = Y) or ((Length(X) >= 2) and (Length(Y) >= 2) and
         ((Pos(X, Y) > 0) or (Pos(Y, X) > 0))) then
        Exit(True);
  Result := False;
end;

procedure EvaluateWebDomLabelAndRiskImpl(const ALabelSources: TArray<string>;
  const ALabelText, AInputType: string; var AHasConflict, AHasHiddenOrPseudo: Boolean;
  var ARisk: TGuiRiskLevel);
type
  TSourceItem = record
    Kind: string;
    Text: string;
    Risk: TGuiRiskLevel;
    IsBenign: Boolean;
    Tokens: TArray<string>;
  end;
var
  LItems: TList<TSourceItem>;
  LItem: TSourceItem;
  LRaw, LPrefix, LVal: string;
  LColon, I, J: Integer;
  LMinRisk, LMaxRisk: TGuiRiskLevel;
  LHasBenign, LHasHighRisk: Boolean;
  LBaseBenign: Boolean;
  LBaseRisk: TGuiRiskLevel;
begin
  LBaseRisk := ClassifyPhraseRisk(ALabelText, LBaseBenign);
  ARisk := MaxGuiRiskImpl(ARisk, LBaseRisk);

  if SameText(AInputType, 'password') or
     SameText(AInputType, 'one-time-code') then
    ARisk := MaxGuiRiskImpl(ARisk, grlWrite);

  LItems := TList<TSourceItem>.Create;
  try
    for LRaw in ALabelSources do
    begin
      LColon := Pos(':', LRaw);
      if LColon > 0 then
      begin
        LPrefix := LowerCase(Trim(Copy(LRaw, 1, LColon - 1)));
        LVal := SanitizeWebDomTextImpl(Copy(LRaw, LColon + 1, MaxInt), 256);
      end
      else
      begin
        LPrefix := 'raw';
        LVal := SanitizeWebDomTextImpl(LRaw, 256);
      end;

      if (LPrefix = 'hidden') or (LPrefix = 'pseudo') then
        if LVal <> '' then
          AHasHiddenOrPseudo := True;

      if LVal = '' then
        Continue;

      LItem.Kind := LPrefix;
      LItem.Text := LVal;
      LItem.Risk := ClassifyPhraseRisk(LVal, LItem.IsBenign);
      ARisk := MaxGuiRiskImpl(ARisk, LItem.Risk);

      if ((LPrefix = 'vis') or (LPrefix = 'visible')) and IsIconOnlyVisibleTextImpl(LVal) then
        Continue;

      LItem.Tokens := ExtractSubstantiveTokens(LVal);
      if Length(LItem.Tokens) > 0 then
        LItems.Add(LItem);
    end;

    if LItems.Count >= 2 then
    begin
      LMinRisk := grlDestructive;
      LMaxRisk := grlRead;
      LHasBenign := False;
      LHasHighRisk := False;
      for I := 0 to LItems.Count - 1 do
      begin
        if Ord(LItems[I].Risk) < Ord(LMinRisk) then LMinRisk := LItems[I].Risk;
        if Ord(LItems[I].Risk) > Ord(LMaxRisk) then LMaxRisk := LItems[I].Risk;
        if LItems[I].IsBenign then LHasBenign := True;
        if LItems[I].Risk >= grlCommit then LHasHighRisk := True;
      end;

      if LHasHighRisk and (LHasBenign or (LMinRisk < LMaxRisk)) then
        AHasConflict := True
      else
      begin
        for I := 0 to LItems.Count - 2 do
          for J := I + 1 to LItems.Count - 1 do
            if (LItems[I].Kind <> LItems[J].Kind) and
               (not TokenArraysOverlap(LItems[I].Tokens, LItems[J].Tokens)) then
            begin
              AHasConflict := True;
              Break;
            end;
      end;
    end;
  finally
    LItems.Free;
  end;

  if AHasConflict then
    ARisk := MaxGuiRiskImpl(ARisk, grlCommit);
end;

function ValidateRawJsonWire(const AJson: string; out AErr: string): Boolean;
var
  LP: Integer;
  LLen: Integer;

  procedure SkipWs;
  begin
    while (LP <= LLen) and
          ((AJson[LP] = ' ') or (AJson[LP] = #9) or (AJson[LP] = #10) or (AJson[LP] = #13)) do
      Inc(LP);
  end;

  function ReadJsonString(out AValue: string): Boolean;
  var
    LBuf: TStringBuilder;
    LHex: string;
    LCode: Integer;
    LCh: Char;
  begin
    AValue := '';
    if (LP > LLen) or (AJson[LP] <> '"') then
    begin
      AErr := 'expected json string';
      Exit(False);
    end;
    Inc(LP);
    LBuf := TStringBuilder.Create;
    try
      while LP <= LLen do
      begin
        LCh := AJson[LP];
        if Ord(LCh) < 32 then
        begin
          AErr := 'unescaped control character in json string';
          Exit(False);
        end;
        if LCh = '"' then
        begin
          Inc(LP);
          AValue := LBuf.ToString;
          Exit(True);
        end;
        if LCh = '\' then
        begin
          Inc(LP);
          if LP > LLen then
          begin
            AErr := 'truncated json escape';
            Exit(False);
          end;
          case AJson[LP] of
            '"', '\', '/': LBuf.Append(AJson[LP]);
            'b': LBuf.Append(#8);
            'f': LBuf.Append(#12);
            'n': LBuf.Append(#10);
            'r': LBuf.Append(#13);
            't': LBuf.Append(#9);
            'u':
              begin
                if LP + 4 > LLen then
                begin
                  AErr := 'truncated unicode escape';
                  Exit(False);
                end;
                LHex := Copy(AJson, LP + 1, 4);
                if (not CharInSet(LHex[1], ['0'..'9', 'a'..'f', 'A'..'F'])) or
                   (not CharInSet(LHex[2], ['0'..'9', 'a'..'f', 'A'..'F'])) or
                   (not CharInSet(LHex[3], ['0'..'9', 'a'..'f', 'A'..'F'])) or
                   (not CharInSet(LHex[4], ['0'..'9', 'a'..'f', 'A'..'F'])) or
                   (not TryStrToInt('$' + LHex, LCode)) then
                begin
                  AErr := 'invalid unicode escape';
                  Exit(False);
                end;
                LBuf.Append(Char(LCode));
                Inc(LP, 4);
              end;
          else
            AErr := 'invalid json escape character';
            Exit(False);
          end;
          Inc(LP);
          Continue;
        end;
        LBuf.Append(LCh);
        Inc(LP);
      end;
      AErr := 'unterminated json string';
      Result := False;
    finally
      LBuf.Free;
    end;
  end;

  function ParseValue(ADepth: Integer): Boolean; forward;

  function ParseObject(ADepth: Integer): Boolean;
  var
    LKeys: TDictionary<string, Byte>;
    LKey: string;
  begin
    if ADepth > 16 then
    begin
      AErr := 'json nesting depth exceeded';
      Exit(False);
    end;
    Inc(LP);
    SkipWs;
    if (LP <= LLen) and (AJson[LP] = '}') then
    begin
      Inc(LP);
      Exit(True);
    end;
    LKeys := TDictionary<string, Byte>.Create;
    try
      while True do
      begin
        SkipWs;
        if not ReadJsonString(LKey) then
          Exit(False);
        if LKeys.ContainsKey(LKey) then
        begin
          AErr := 'duplicate json key: ' + LKey;
          Exit(False);
        end;
        LKeys.Add(LKey, 1);
        SkipWs;
        if (LP > LLen) or (AJson[LP] <> ':') then
        begin
          AErr := 'expected colon after json key';
          Exit(False);
        end;
        Inc(LP);
        SkipWs;
        if not ParseValue(ADepth + 1) then
          Exit(False);
        SkipWs;
        if LP > LLen then
        begin
          AErr := 'unterminated json object';
          Exit(False);
        end;
        if AJson[LP] = '}' then
        begin
          Inc(LP);
          Exit(True);
        end;
        if AJson[LP] <> ',' then
        begin
          AErr := 'expected comma or closing brace in json object';
          Exit(False);
        end;
        Inc(LP);
      end;
    finally
      LKeys.Free;
    end;
  end;

  function ParseArray(ADepth: Integer): Boolean;
  begin
    if ADepth > 16 then
    begin
      AErr := 'json nesting depth exceeded';
      Exit(False);
    end;
    Inc(LP);
    SkipWs;
    if (LP <= LLen) and (AJson[LP] = ']') then
    begin
      Inc(LP);
      Exit(True);
    end;
    while True do
    begin
      SkipWs;
      if not ParseValue(ADepth + 1) then
        Exit(False);
      SkipWs;
      if LP > LLen then
      begin
        AErr := 'unterminated json array';
        Exit(False);
      end;
      if AJson[LP] = ']' then
      begin
        Inc(LP);
        Exit(True);
      end;
      if AJson[LP] <> ',' then
      begin
        AErr := 'expected comma or closing bracket in json array';
        Exit(False);
      end;
      Inc(LP);
    end;
  end;

  function ParseNumber: Boolean;
  var
    LStart: Integer;
  begin
    LStart := LP;
    if (LP <= LLen) and (AJson[LP] = '-') then Inc(LP);
    if (LP > LLen) or not CharInSet(AJson[LP], ['0'..'9']) then
    begin
      AErr := 'invalid json number';
      Exit(False);
    end;
    if AJson[LP] = '0' then Inc(LP)
    else while (LP <= LLen) and CharInSet(AJson[LP], ['0'..'9']) do Inc(LP);
    if (LP <= LLen) and (AJson[LP] = '.') then
    begin
      Inc(LP);
      if (LP > LLen) or not CharInSet(AJson[LP], ['0'..'9']) then
      begin
        AErr := 'invalid json fraction';
        Exit(False);
      end;
      while (LP <= LLen) and CharInSet(AJson[LP], ['0'..'9']) do Inc(LP);
    end;
    if (LP <= LLen) and CharInSet(AJson[LP], ['e', 'E']) then
    begin
      Inc(LP);
      if (LP <= LLen) and CharInSet(AJson[LP], ['+', '-']) then Inc(LP);
      if (LP > LLen) or not CharInSet(AJson[LP], ['0'..'9']) then
      begin
        AErr := 'invalid json exponent';
        Exit(False);
      end;
      while (LP <= LLen) and CharInSet(AJson[LP], ['0'..'9']) do Inc(LP);
    end;
    Result := LP > LStart;
  end;

  function ParseValue(ADepth: Integer): Boolean;
  var
    LDummy: string;
  begin
    if LP > LLen then
    begin
      AErr := 'unexpected end of json';
      Exit(False);
    end;
    case AJson[LP] of
      '{': Result := ParseObject(ADepth);
      '[': Result := ParseArray(ADepth);
      '"': Result := ReadJsonString(LDummy);
      '-', '0'..'9': Result := ParseNumber;
      't':
        if Copy(AJson, LP, 4) = 'true' then begin Inc(LP, 4); Result := True; end
        else begin AErr := 'invalid json literal'; Result := False; end;
      'f':
        if Copy(AJson, LP, 5) = 'false' then begin Inc(LP, 5); Result := True; end
        else begin AErr := 'invalid json literal'; Result := False; end;
      'n':
        if Copy(AJson, LP, 4) = 'null' then begin Inc(LP, 4); Result := True; end
        else begin AErr := 'invalid json literal'; Result := False; end;
    else
      AErr := 'unexpected json token';
      Result := False;
    end;
  end;

var
  LUtf8Bytes: Integer;
begin
  AErr := '';
  if AJson = '' then
  begin
    AErr := 'empty json payload';
    Exit(False);
  end;
  LUtf8Bytes := TEncoding.UTF8.GetByteCount(AJson);
  if LUtf8Bytes > WEBDOM_PARSER_MAX_SNAPSHOT_JSON_BYTES then
  begin
    AErr := Format('json payload exceeds %d bytes (%d)', [WEBDOM_PARSER_MAX_SNAPSHOT_JSON_BYTES, LUtf8Bytes]);
    Exit(False);
  end;
  LLen := Length(AJson);
  LP := 1;
  SkipWs;
  if (LP > LLen) or (AJson[LP] <> '{') then
  begin
    AErr := 'root json value must be an object';
    Exit(False);
  end;
  if not ParseObject(0) then
    Exit(False);
  SkipWs;
  if LP <= LLen then
  begin
    AErr := 'trailing data after root json object';
    Exit(False);
  end;
  Result := True;
end;

function FindJsonPair(AObj: TJSONObject; const AName: string): TJSONPair;
var
  I: Integer;
begin
  Result := nil;
  if AObj = nil then
    Exit;
  for I := 0 to AObj.Count - 1 do
    if AObj.Pairs[I].JsonString.Value = AName then
      Exit(AObj.Pairs[I]);
end;

function TryGetReqStr(AObj: TJSONObject; const AName: string; out AVal: string): Boolean;
var
  LPair: TJSONPair;
begin
  AVal := '';
  LPair := FindJsonPair(AObj, AName);
  if (LPair = nil) or not (LPair.JsonValue is TJSONString) then
    Exit(False);
  AVal := TJSONString(LPair.JsonValue).Value;
  Result := True;
end;

function GetOptStr(AObj: TJSONObject; const AName: string; out AValid: Boolean): string;
var
  LPair: TJSONPair;
begin
  Result := '';
  AValid := True;
  LPair := FindJsonPair(AObj, AName);
  if (LPair = nil) or (LPair.JsonValue is TJSONNull) then
    Exit;
  if LPair.JsonValue is TJSONString then
    Result := TJSONString(LPair.JsonValue).Value
  else
    AValid := False;
end;

function TryGetReqInt64(AObj: TJSONObject; const AName: string; out AVal: Int64): Boolean;
var
  LPair: TJSONPair;
begin
  AVal := 0;
  LPair := FindJsonPair(AObj, AName);
  if (LPair = nil) or not (LPair.JsonValue is TJSONNumber) then
    Exit(False);
  Result := TryStrToInt64(TJSONNumber(LPair.JsonValue).Value, AVal);
end;

function GetOptInt64(AObj: TJSONObject; const AName: string; ADefault: Int64;
  out AValid: Boolean): Int64;
var
  LPair: TJSONPair;
begin
  Result := ADefault;
  AValid := True;
  LPair := FindJsonPair(AObj, AName);
  if (LPair = nil) or (LPair.JsonValue is TJSONNull) then
    Exit;
  if LPair.JsonValue is TJSONNumber then
    AValid := TryStrToInt64(TJSONNumber(LPair.JsonValue).Value, Result)
  else
    AValid := False;
end;

function GetOptBool(AObj: TJSONObject; const AName: string; ADefault: Boolean;
  out AValid: Boolean): Boolean;
var
  LPair: TJSONPair;
begin
  Result := ADefault;
  AValid := True;
  LPair := FindJsonPair(AObj, AName);
  if (LPair = nil) or (LPair.JsonValue is TJSONNull) then
    Exit;
  if LPair.JsonValue is TJSONBool then
    Result := TJSONBool(LPair.JsonValue).AsBoolean
  else
    AValid := False;
end;

function GetOptStrArray(AObj: TJSONObject; const AName: string;
  out AValid: Boolean): TArray<string>;
var
  LPair: TJSONPair;
  LArr: TJSONArray;
  I: Integer;
begin
  Result := nil;
  AValid := True;
  LPair := FindJsonPair(AObj, AName);
  if (LPair = nil) or (LPair.JsonValue is TJSONNull) then
    Exit;
  if not (LPair.JsonValue is TJSONArray) then
  begin
    AValid := False;
    Exit;
  end;
  LArr := TJSONArray(LPair.JsonValue);
  SetLength(Result, LArr.Count);
  for I := 0 to LArr.Count - 1 do
  begin
    if not (LArr.Items[I] is TJSONString) then
    begin
      AValid := False;
      Exit;
    end;
    Result[I] := TJSONString(LArr.Items[I]).Value;
  end;
end;

function EscapePromptJson(const AJson: string): string;
begin
  Result := StringReplace(AJson, '</', '<\/', [rfReplaceAll]);
end;

function StrArrayToJsonArray(const AItems: TArray<string>): TJSONArray;
var
  S: string;
begin
  Result := TJSONArray.Create;
  for S in AItems do
    Result.Add(S);
end;

end.

{ ============================================================================
  DeepBase.Privacy.Sanitizer - Linear-Time PII/Path/Secret Scrubber & Guard

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.Validation.pas（通用表单格式校验，
     无 NFKC 全角归一化、密钥/高熵串脱敏或公共经验池白名单阻断）。
  2. 不复用理由：跨产品共用的全字段 ShareCard 脱敏、公共经验池入池前 Fail-Closed
     门禁及仅本机生效的自定义敏感词典须独立成纯 RTL 核心单元（<=550 行）。
  3. 落位：DeepBase/Core/DeepBase.Privacy.Sanitizer.pas（登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.Privacy.Sanitizer;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.JSON,
  System.Generics.Collections;

const
  PRIVACY_MAX_SCAN_LEN = 8192;
  POOL_MAX_PAYLOAD_BYTES = 16384;
  POOL_MAX_TITLE_LEN = 120;
  POOL_MAX_STR_LEN = 240;

type
  TSanitizeResult = record
    CleanText: string;
    WasRedacted: Boolean;
    BlockedReason: string;
    HitCategories: TArray<string>;
    class function IsSafe(const AR: TSanitizeResult): Boolean; static;
  end;

  TLocalSensitiveWordDict = class
  private
    FWords: TList<string>;
  public
    constructor Create;
    destructor Destroy; override;
    procedure AddWord(const AWord: string);
    procedure Clear;
    function Count: Integer;
    function Scrub(const AText: string; out AHitCount: Integer): string;
  end;

function NormalizeFullWidthAscii(const AText: string): string;
function ScanAndRedactText(const AText: string; ALocalDict: TLocalSensitiveWordDict = nil;
  AMaxLen: Integer = PRIVACY_MAX_SCAN_LEN): TSanitizeResult;
function RedactAllVisibleText(const AText: string;
  ALocalDict: TLocalSensitiveWordDict = nil): string;
function ContainsSensitiveData(const AText: string;
  ALocalDict: TLocalSensitiveWordDict = nil): Boolean;
function BuildSanitizedPoolTemplateJson(const AAppId, ACategory, ATitle,
  ASceneTag, AStepSummary: string; const ATags: TArray<string>;
  ALocalDict: TLocalSensitiveWordDict; out AJsonOut, AErrorOut: string): Boolean;

implementation

uses
  System.Hash;

const
  ALLOWED_POOL_KEYS: array[0..10] of string = (
    'schema', 'app_id', 'category', 'title', 'scene_tag',
    'step_summary', 'error_code', 'win_version', 'template_fields', 'tags', 'version'
  );

function IsDigitAscii(C: Char): Boolean; inline;
begin
  Result := (C >= '0') and (C <= '9');
end;

function IsAlphaAscii(C: Char): Boolean; inline;
begin
  Result := ((C >= 'a') and (C <= 'z')) or ((C >= 'A') and (C <= 'Z'));
end;

function IsAlnumToken(C: Char): Boolean; inline;
begin
  Result := IsDigitAscii(C) or IsAlphaAscii(C) or (C = '_') or (C = '-') or
            (C = '+') or (C = '/') or (C = '=');
end;

class function TSanitizeResult.IsSafe(const AR: TSanitizeResult): Boolean;
begin
  Result := (AR.BlockedReason = '') and (Length(AR.HitCategories) = 0);
end;

constructor TLocalSensitiveWordDict.Create;
begin
  inherited Create;
  FWords := TList<string>.Create;
end;

destructor TLocalSensitiveWordDict.Destroy;
begin
  FWords.Free;
  inherited Destroy;
end;

procedure TLocalSensitiveWordDict.AddWord(const AWord: string);
var
  W: string;
begin
  W := Trim(NormalizeFullWidthAscii(AWord));
  if (W <> '') and (not FWords.Contains(W)) then
    FWords.Add(W);
end;

procedure TLocalSensitiveWordDict.Clear;
begin
  FWords.Clear;
end;

function TLocalSensitiveWordDict.Count: Integer;
begin
  Result := FWords.Count;
end;

function TLocalSensitiveWordDict.Scrub(const AText: string; out AHitCount: Integer): string;
var
  I: Integer;
  W: string;
begin
  AHitCount := 0;
  Result := AText;
  for I := 0 to FWords.Count - 1 do
  begin
    W := FWords[I];
    if (W <> '') and (Pos(LowerCase(W), LowerCase(Result)) > 0) then
    begin
      Result := StringReplace(Result, W, '[已脱敏词]', [rfReplaceAll, rfIgnoreCase]);
      Inc(AHitCount);
    end;
  end;
end;

function NormalizeFullWidthAscii(const AText: string): string;
var
  I, Code: Integer;
  SB: TStringBuilder;
begin
  SB := TStringBuilder.Create(Length(AText));
  try
    for I := 1 to Length(AText) do
    begin
      Code := Ord(AText[I]);
      if (Code >= $FF01) and (Code <= $FF5E) then
        SB.Append(Char(Code - $FEE0))
      else if Code = $3000 then
        SB.Append(' ')
      else if (Code = $200B) or (Code = $200C) or (Code = $200D) or (Code = $FEFF) then
        Continue
      else
        SB.Append(AText[I]);
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

procedure AddHit(var AHits: TArray<string>; const ACat: string);
var
  I: Integer;
begin
  for I := 0 to High(AHits) do
    if AHits[I] = ACat then
      Exit;
  AHits := AHits + [ACat];
end;

function CalcEntropy(const S: string): Double;
var
  Counts: array[0..127] of Integer;
  I, Code: Integer;
  P, N: Double;
begin
  Result := 0.0;
  if S = '' then Exit;
  FillChar(Counts, SizeOf(Counts), 0);
  N := Length(S);
  for I := 1 to Length(S) do
  begin
    Code := Ord(S[I]);
    if Code < 128 then
      Inc(Counts[Code]);
  end;
  for I := 0 to 127 do
    if Counts[I] > 0 then
    begin
      P := Counts[I] / N;
      Result := Result - P * Log2(P);
    end;
end;

function LooksLikeUuid(const S: string): Boolean;
var
  I: Integer;
begin
  if Length(S) <> 36 then Exit(False);
  for I := 1 to 36 do
    if I in [9, 14, 19, 24] then
    begin
      if S[I] <> '-' then Exit(False);
    end
    else if not CharInSet(S[I], ['0'..'9', 'a'..'f', 'A'..'F']) then
      Exit(False);
  Result := True;
end;

function IsHighEntropySecret(const Tok: string): Boolean;
var
  I, Classes: Integer;
  HasLo, HasHi, HasDig, HasSym: Boolean;
begin
  if (Length(Tok) < 24) or (Length(Tok) > 128) or LooksLikeUuid(Tok) then
    Exit(False);
  HasLo := False; HasHi := False; HasDig := False; HasSym := False;
  for I := 1 to Length(Tok) do
  begin
    if (Tok[I] >= 'a') and (Tok[I] <= 'z') then HasLo := True
    else if (Tok[I] >= 'A') and (Tok[I] <= 'Z') then HasHi := True
    else if IsDigitAscii(Tok[I]) then HasDig := True
    else if CharInSet(Tok[I], ['+', '/', '=', '_']) then HasSym := True;
  end;
  Classes := Ord(HasLo) + Ord(HasHi) + Ord(HasDig) + Ord(HasSym);
  Result := (Classes >= 3) and (CalcEntropy(Tok) >= 3.8);
end;

function HasSecretPrefix(const Tok: string): Boolean;
const
  PREFIXES: array[0..8] of string = (
    'sk-', 'pk_', 'rk_', 'AKIA', 'ghp_', 'gho_', 'xoxb-', 'xoxp-', 'AIza'
  );
var
  I: Integer;
begin
  if Length(Tok) < 15 then Exit(False);
  for I := 0 to High(PREFIXES) do
    if Tok.StartsWith(PREFIXES[I], False) then
      Exit(True);
  Result := False;
end;

function RedactPhonesAndIds(const S: string; var AHits: TArray<string>;
  var AChanged: Boolean): string;
var
  I, J, DigitCnt, Len: Integer;
  SB: TStringBuilder;
  Chunk: string;
  PrevIsDig, NextIsDig: Boolean;
begin
  Len := Length(S);
  SB := TStringBuilder.Create(Len);
  try
    I := 1;
    while I <= Len do
    begin
      PrevIsDig := (I > 1) and IsDigitAscii(S[I - 1]);
      // +86 / 86 / 1[3-9]...
      if (not PrevIsDig) and ((S[I] = '+') or IsDigitAscii(S[I])) then
      begin
        J := I;
        if S[J] = '+' then Inc(J);
        DigitCnt := 0;
        Chunk := '';
        while (J <= Len) and (DigitCnt < 19) do
        begin
          if IsDigitAscii(S[J]) then
          begin
            Inc(DigitCnt);
            Chunk := Chunk + S[J];
            Inc(J);
          end
          else if CharInSet(S[J], [' ', '-']) and (DigitCnt > 0) and (DigitCnt < 13) then
            Inc(J)
          else if (DigitCnt = 17) and CharInSet(S[J], ['x', 'X']) then
          begin
            Inc(DigitCnt);
            Chunk := Chunk + S[J];
            Inc(J);
            Break;
          end
          else
            Break;
        end;
        NextIsDig := (J <= Len) and IsDigitAscii(S[J]);
        if (not NextIsDig) and (DigitCnt = 18) and CharInSet(Chunk[1], ['1'..'9']) then
        begin
          SB.Append('[已隐证件号]');
          AddHit(AHits, 'id_card_18');
          AChanged := True;
          I := J;
          Continue;
        end;
        if (not NextIsDig) and (DigitCnt = 13) and Chunk.StartsWith('861') and CharInSet(Chunk[4], ['3'..'9']) then
        begin
          SB.Append('[已隐手机号]');
          AddHit(AHits, 'phone_cn');
          AChanged := True;
          I := J;
          Continue;
        end;
        if (not NextIsDig) and (DigitCnt = 11) and (Chunk[1] = '1') and CharInSet(Chunk[2], ['3'..'9']) then
        begin
          SB.Append('[已隐手机号]');
          AddHit(AHits, 'phone_cn');
          AChanged := True;
          I := J;
          Continue;
        end;
        if (not NextIsDig) and (DigitCnt = 15) and CharInSet(Chunk[1], ['1'..'9']) then
        begin
          SB.Append('[已隐证件号]');
          AddHit(AHits, 'id_card_15');
          AChanged := True;
          I := J;
          Continue;
        end;
      end;
      SB.Append(S[I]);
      Inc(I);
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function RedactPathsEmailsSecrets(const S: string; var AHits: TArray<string>;
  var AChanged: Boolean): string;
var
  I, J, Len, AtPos, DotPos: Integer;
  SB: TStringBuilder;
  Tok: string;
begin
  Result := S;
  if Pos('-----BEGIN ', Result) > 0 then
  begin
    Result := '[已隐私钥内容]';
    AddHit(AHits, 'secret_pem');
    AChanged := True;
    Exit;
  end;
  Len := Length(Result);
  SB := TStringBuilder.Create(Len);
  try
    I := 1;
    while I <= Len do
    begin
      // Windows drive path C:\...
      if (I + 2 <= Len) and IsAlphaAscii(Result[I]) and (Result[I + 1] = ':') and
         ((Result[I + 2] = '\') or (Result[I + 2] = '/')) then
      begin
        J := I + 3;
        while (J <= Len) and (not CharInSet(Result[J], ['"', '''', ',', ';', ')', #13, #10, #9, ' '])) do
          Inc(J);
        SB.Append('[已隐本机路径]');
        AddHit(AHits, 'win_path');
        AChanged := True;
        I := J;
        Continue;
      end;
      // POSIX sensitive paths /home/, /Users/, /root/, /etc/
      if (Result[I] = '/') and (
           Copy(Result, I, 6).Equals('/home/') or
           Copy(Result, I, 7).Equals('/Users/') or
           Copy(Result, I, 6).Equals('/root/') or
           Copy(Result, I, 5).Equals('/etc/') or
           Copy(Result, I, 5).Equals('/var/')) then
      begin
        J := I + 1;
        while (J <= Len) and (not CharInSet(Result[J], ['"', '''', ',', ';', ')', #13, #10, #9, ' '])) do
          Inc(J);
        SB.Append('[已隐路径]');
        AddHit(AHits, 'unix_path');
        AChanged := True;
        I := J;
        Continue;
      end;
      // Token scan (email / secret prefix / high entropy)
      if IsAlnumToken(Result[I]) or (Result[I] = '.') or (Result[I] = '@') then
      begin
        J := I;
        while (J <= Len) and (IsAlnumToken(Result[J]) or (Result[J] = '.') or (Result[J] = '@') or (Result[J] = '%')) do
          Inc(J);
        Tok := Copy(Result, I, J - I);
        AtPos := Pos('@', Tok);
        DotPos := LastDelimiter('.', Tok);
        if (AtPos > 1) and (DotPos > AtPos + 1) and (DotPos < Length(Tok)) then
        begin
          SB.Append('[已隐邮箱]');
          AddHit(AHits, 'email');
          AChanged := True;
        end
        else if HasSecretPrefix(Tok) then
        begin
          SB.Append('[已隐密钥]');
          AddHit(AHits, 'secret_prefix');
          AChanged := True;
        end
        else if IsHighEntropySecret(Tok) then
        begin
          SB.Append('[已隐令牌]');
          AddHit(AHits, 'high_entropy_token');
          AChanged := True;
        end
        else
          SB.Append(Tok);
        I := J;
        Continue;
      end;
      SB.Append(Result[I]);
      Inc(I);
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function ScanAndRedactText(const AText: string; ALocalDict: TLocalSensitiveWordDict;
  AMaxLen: Integer): TSanitizeResult;
var
  Work: string;
  DictHits: Integer;
begin
  Result := Default(TSanitizeResult);
  if Length(AText) > AMaxLen then
  begin
    Result.BlockedReason := 'input_too_long';
    Result.CleanText := '';
    Result.WasRedacted := True;
    AddHit(Result.HitCategories, 'input_too_long');
    Exit;
  end;
  Work := NormalizeFullWidthAscii(AText);
  // Reject binary / NUL bytes fail-closed.
  if Pos(#0, Work) > 0 then
  begin
    Result.BlockedReason := 'binary_control_char';
    Result.CleanText := '';
    Result.WasRedacted := True;
    AddHit(Result.HitCategories, 'binary_control_char');
    Exit;
  end;
  Work := RedactPhonesAndIds(Work, Result.HitCategories, Result.WasRedacted);
  Work := RedactPathsEmailsSecrets(Work, Result.HitCategories, Result.WasRedacted);
  if ALocalDict <> nil then
  begin
    Work := ALocalDict.Scrub(Work, DictHits);
    if DictHits > 0 then
    begin
      Result.WasRedacted := True;
      AddHit(Result.HitCategories, 'local_custom_word');
    end;
  end;
  Result.CleanText := Work;
end;

function RedactAllVisibleText(const AText: string;
  ALocalDict: TLocalSensitiveWordDict): string;
var
  R: TSanitizeResult;
begin
  R := ScanAndRedactText(AText, ALocalDict, PRIVACY_MAX_SCAN_LEN);
  if R.BlockedReason <> '' then
    Exit('[内容过长或含异常字符，已拦截]');
  Result := R.CleanText;
end;

function ContainsSensitiveData(const AText: string;
  ALocalDict: TLocalSensitiveWordDict): Boolean;
begin
  Result := not TSanitizeResult.IsSafe(ScanAndRedactText(AText, ALocalDict, PRIVACY_MAX_SCAN_LEN));
end;

function BuildSanitizedPoolTemplateJson(const AAppId, ACategory, ATitle,
  ASceneTag, AStepSummary: string; const ATags: TArray<string>;
  ALocalDict: TLocalSensitiveWordDict; out AJsonOut, AErrorOut: string): Boolean;
var
  RTitle, RScene, RSum, RTag: TSanitizeResult;
  Obj: TJSONObject;
  TagArr: TJSONArray;
  I: Integer;
begin
  Result := False;
  AJsonOut := '';
  AErrorOut := '';
  if (Trim(AAppId) = '') or (Trim(ACategory) = '') or (Trim(ATitle) = '') then
  begin
    AErrorOut := '标题、软件名与分类不能为空';
    Exit;
  end;
  RTitle := ScanAndRedactText(ATitle, ALocalDict, POOL_MAX_TITLE_LEN);
  if not TSanitizeResult.IsSafe(RTitle) then
  begin
    AErrorOut := '标题仍含敏感信息，请先移除后再投稿';
    Exit;
  end;
  RScene := ScanAndRedactText(ASceneTag, ALocalDict, POOL_MAX_STR_LEN);
  RSum := ScanAndRedactText(AStepSummary, ALocalDict, POOL_MAX_STR_LEN);
  if (not TSanitizeResult.IsSafe(RScene)) or (not TSanitizeResult.IsSafe(RSum)) then
  begin
    AErrorOut := '模板摘要含手机号、路径、邮箱、密钥或本地敏感词，已拦截';
    Exit;
  end;

  Obj := TJSONObject.Create;
  try
    Obj.AddPair('schema', 'deepkit.pool_template.v1');
    Obj.AddPair('scene_tag', Trim(RScene.CleanText));
    Obj.AddPair('step_summary', Trim(RSum.CleanText));
    TagArr := TJSONArray.Create;
    for I := 0 to Min(High(ATags), 15) do
    begin
      RTag := ScanAndRedactText(ATags[I], ALocalDict, 32);
      if not TSanitizeResult.IsSafe(RTag) then
      begin
        AErrorOut := '标签含敏感信息，已拦截';
        TagArr.Free;
        Exit;
      end;
      if Trim(RTag.CleanText) <> '' then
        TagArr.Add(Trim(RTag.CleanText));
    end;
    Obj.AddPair('tags', TagArr);
    AJsonOut := Obj.ToJSON;
    if Length(TEncoding.UTF8.GetBytes(AJsonOut)) > POOL_MAX_PAYLOAD_BYTES then
    begin
      AJsonOut := '';
      AErrorOut := '公共模板超出 16 KB 上限';
      Exit;
    end;
    Result := True;
  finally
    Obj.Free;
  end;
end;

end.

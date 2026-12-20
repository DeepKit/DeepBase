unit DeepBase.FS.Glob;

{ ============================================================================
  DeepBase.FS.Glob - Pure RTL Path Glob Validation and Matching

  Contract (WO-20261220-DEEPBASE-FS-SCAN-QUERY):
    - Pure RTL only (zero Winapi, zero System.Masks, zero VCL/FMX).
    - No default exclude lists, no YAML loading, no reserved-device filtering.
    - Deterministic O(N*M) iterative DP matching (no regex/backtracking blowup):
      * '*' matches 0+ chars within a single segment (never crosses '\').
      * '?' matches 1 non-separator char.
      * '[abc]', '[a-z]', '[!a-z]', '[^a-z]' match a single segment char.
      * '**' matches 0+ whole path segments.
      * Relative trailing-slash pattern ('node_modules/', 'bin/Win64/', 'pytest-*/')
        matches any contiguous directory segment slice (directory or descendant).
      * Relative single-segment pattern ('*.dcu', '*.exe') matches basename.
      * Relative multi-segment non-trailing-slash pattern ('src/*.pas',
        'docs/**/*.md') matches from start of Path (use '**/...' for anywhere).
      * Drive ('C:\...'), UNC ('\\srv\share\...'), or root ('\...') patterns
        anchor to the matching root prefix.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Generics.Collections;

type
  TDbGlob = record
    class function IsValid(const Pattern: string; out ErrorText: string): Boolean; static;
    class function NormalizePath(const Path: string): string; static;
    class function MatchesPath(const Path, Pattern: string;
      IgnoreCase: Boolean = True): Boolean; static;
  end;

implementation

type
  TRootKind = (rkRelative, rkRooted, rkDrive, rkUnc);

  TParsedPath = record
    RootKind: TRootKind;
    RootPrefix: string;
    Segments: TArray<string>;
    HasTrailingSlash: Boolean;
  end;

function FoldChar(C: Char; IgnoreCase: Boolean): Char; inline;
var
  S: string;
begin
  if not IgnoreCase then
    Exit(C);
  if (C >= 'A') and (C <= 'Z') then
    Exit(Char(Ord(C) + 32));
  if Ord(C) < 128 then
    Exit(C);
  S := AnsiLowerCase(C);
  if Length(S) = 1 then
    Result := S[1]
  else
    Result := C;
end;

function IsAsciiLetter(C: Char): Boolean; inline;
begin
  Result := ((C >= 'A') and (C <= 'Z')) or ((C >= 'a') and (C <= 'z'));
end;

function NormalizeRaw(const APath: string): string;
var
  S: string;
  LIsUnc: Boolean;
  I: Integer;
  LPrevSlash: Boolean;
begin
  S := StringReplace(Trim(APath), '/', '\', [rfReplaceAll]);
  if S = '' then
    Exit('');

  if (Length(S) >= 8) and SameText(Copy(S, 1, 8), '\\?\UNC\') then
    S := '\\' + Copy(S, 9, MaxInt)
  else if (Length(S) >= 4) and (Copy(S, 1, 4) = '\\?\') then
    S := Copy(S, 5, MaxInt);

  LIsUnc := (Length(S) >= 2) and (S[1] = '\') and (S[2] = '\');
  Result := '';
  LPrevSlash := False;
  I := 1;
  if LIsUnc then
  begin
    Result := '\\';
    I := 3;
    while (I <= Length(S)) and (S[I] = '\') do
      Inc(I);
  end;

  while I <= Length(S) do
  begin
    if S[I] = '\' then
    begin
      if not LPrevSlash then
      begin
        Result := Result + '\';
        LPrevSlash := True;
      end;
    end
    else
    begin
      Result := Result + S[I];
      LPrevSlash := False;
    end;
    Inc(I);
  end;
end;

function SplitParsedPath(const AInput: string): TParsedPath;
var
  S: string;
  LIdx1: Integer;
  LIdx2: Integer;
  LRest: string;
  LParts: TArray<string>;
  LList: TList<string>;
  LPart: string;
begin
  Result := Default(TParsedPath);
  S := NormalizeRaw(AInput);
  if S = '' then
    Exit;

  Result.HasTrailingSlash := (S[Length(S)] = '\');

  if (Length(S) >= 2) and (S[1] = '\') and (S[2] = '\') then
  begin
    Result.RootKind := rkUnc;
    LRest := Copy(S, 3, MaxInt);
    LIdx1 := Pos('\', LRest);
    if LIdx1 = 0 then
    begin
      Result.RootPrefix := '\\' + LRest;
      LRest := '';
    end
    else
    begin
      LIdx2 := Pos('\', Copy(LRest, LIdx1 + 1, MaxInt));
      if LIdx2 = 0 then
      begin
        Result.RootPrefix := '\\' + LRest;
        LRest := '';
      end
      else
      begin
        Result.RootPrefix := '\\' + Copy(LRest, 1, LIdx1 + LIdx2 - 1);
        LRest := Copy(LRest, LIdx1 + LIdx2 + 1, MaxInt);
      end;
    end;
  end
  else if (Length(S) >= 2) and IsAsciiLetter(S[1]) and (S[2] = ':') then
  begin
    Result.RootKind := rkDrive;
    Result.RootPrefix := Copy(S, 1, 2);
    LRest := Copy(S, 3, MaxInt);
    if (LRest <> '') and (LRest[1] = '\') then
      Delete(LRest, 1, 1);
  end
  else if S[1] = '\' then
  begin
    Result.RootKind := rkRooted;
    Result.RootPrefix := '\';
    LRest := Copy(S, 2, MaxInt);
  end
  else
  begin
    Result.RootKind := rkRelative;
    Result.RootPrefix := '';
    LRest := S;
  end;

  LList := TList<string>.Create;
  try
    if LRest <> '' then
    begin
      LParts := LRest.Split(['\']);
      for LPart in LParts do
        if LPart <> '' then
          LList.Add(LPart);
    end;
    Result.Segments := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function MatchCharClass(const APat: string; AStartIdx: Integer; ATarget: Char;
  AIgnoreCase: Boolean; out ANextIdx: Integer): Boolean;
var
  I: Integer;
  LNegate: Boolean;
  LMatched: Boolean;
  LFirst: Boolean;
  LCur: Char;
  LRawStart: Char;
  LRawEnd: Char;
  LUpTgt: Char;
  LTgt: Char;
begin
  Result := False;
  ANextIdx := AStartIdx;
  I := AStartIdx + 1;
  LNegate := False;
  if (I <= Length(APat)) and ((APat[I] = '!') or (APat[I] = '^')) then
  begin
    LNegate := True;
    Inc(I);
  end;

  LTgt := FoldChar(ATarget, AIgnoreCase);
  LMatched := False;
  LFirst := True;
  while I <= Length(APat) do
  begin
    if (not LFirst) and (APat[I] = ']') then
    begin
      ANextIdx := I + 1;
      Exit(LMatched xor LNegate);
    end;
    LFirst := False;
    if (I + 2 <= Length(APat)) and (APat[I + 1] = '-') and (APat[I + 2] <> ']') then
    begin
      LRawStart := APat[I];
      LRawEnd := APat[I + 2];
      if (Ord(ATarget) >= Ord(LRawStart)) and (Ord(ATarget) <= Ord(LRawEnd)) then
        LMatched := True
      else if AIgnoreCase then
      begin
        LUpTgt := UpCase(ATarget);
        if ((Ord(LTgt) >= Ord(LRawStart)) and (Ord(LTgt) <= Ord(LRawEnd))) or
           ((Ord(LUpTgt) >= Ord(LRawStart)) and (Ord(LUpTgt) <= Ord(LRawEnd))) then
          LMatched := True;
      end;
      Inc(I, 3);
    end
    else
    begin
      LCur := FoldChar(APat[I], AIgnoreCase);
      if LTgt = LCur then
        LMatched := True;
      Inc(I);
    end;
  end;
end;

function MatchSegment(const AText, APat: string; AIgnoreCase: Boolean): Boolean;
var
  LTokens: TArray<Integer>; // Start indices into APat
  LTokenCount: Integer;
  LTextLen: Integer;
  LPos: Integer;
  I: Integer;
  J: Integer;
  LTokIdx: Integer;
  LTokChar: Char;
  LNextIdx: Integer;
  LPrev: TArray<Boolean>;
  LCurr: TArray<Boolean>;
  LClassMatch: Boolean;
begin
  LTokenCount := 0;
  SetLength(LTokens, Length(APat));
  LPos := 1;
  while LPos <= Length(APat) do
  begin
    LTokens[LTokenCount] := LPos;
    Inc(LTokenCount);
    if APat[LPos] = '[' then
    begin
      Inc(LPos);
      if (LPos <= Length(APat)) and ((APat[LPos] = '!') or (APat[LPos] = '^')) then
        Inc(LPos);
      if LPos <= Length(APat) then
        Inc(LPos); // first char in class may be ']'
      while (LPos <= Length(APat)) and (APat[LPos] <> ']') do
        Inc(LPos);
      if LPos <= Length(APat) then
        Inc(LPos);
    end
    else
      Inc(LPos);
  end;

  LTextLen := Length(AText);
  SetLength(LPrev, LTokenCount + 1);
  SetLength(LCurr, LTokenCount + 1);
  LPrev[0] := True;
  for J := 1 to LTokenCount do
    LPrev[J] := LPrev[J - 1] and (APat[LTokens[J - 1]] = '*');

  for I := 1 to LTextLen do
  begin
    LCurr[0] := False;
    for J := 1 to LTokenCount do
    begin
      LTokIdx := LTokens[J - 1];
      LTokChar := APat[LTokIdx];
      if LTokChar = '*' then
        LCurr[J] := LCurr[J - 1] or LPrev[J]
      else if LTokChar = '?' then
        LCurr[J] := LPrev[J - 1]
      else if LTokChar = '[' then
      begin
        LClassMatch := MatchCharClass(APat, LTokIdx, AText[I], AIgnoreCase, LNextIdx);
        LCurr[J] := LPrev[J - 1] and LClassMatch;
      end
      else
        LCurr[J] := LPrev[J - 1] and
          (FoldChar(AText[I], AIgnoreCase) = FoldChar(LTokChar, AIgnoreCase));
    end;
    LPrev := Copy(LCurr, 0, LTokenCount + 1);
  end;

  Result := LPrev[LTokenCount];
end;

function MatchSegmentsRange(const APathSegs: TArray<string>; APathStart, APathLen: Integer;
  const APatSegs: TArray<string>; AIgnoreCase: Boolean): Boolean;
var
  LPatLen: Integer;
  LPrev: TArray<Boolean>;
  LCurr: TArray<Boolean>;
  I: Integer;
  J: Integer;
begin
  LPatLen := Length(APatSegs);
  SetLength(LPrev, LPatLen + 1);
  SetLength(LCurr, LPatLen + 1);
  LPrev[0] := True;
  for J := 1 to LPatLen do
    LPrev[J] := LPrev[J - 1] and (APatSegs[J - 1] = '**');

  for I := 1 to APathLen do
  begin
    LCurr[0] := False;
    for J := 1 to LPatLen do
    begin
      if APatSegs[J - 1] = '**' then
        LCurr[J] := LCurr[J - 1] or LPrev[J]
      else
        LCurr[J] := LPrev[J - 1] and
          MatchSegment(APathSegs[APathStart + I - 1], APatSegs[J - 1], AIgnoreCase);
    end;
    LPrev := Copy(LCurr, 0, LPatLen + 1);
  end;

  Result := LPrev[LPatLen];
end;

function RootsMatch(const APath, APat: TParsedPath; AIgnoreCase: Boolean): Boolean;
begin
  if APath.RootKind <> APat.RootKind then
    Exit(False);
  if AIgnoreCase then
    Result := SameText(APath.RootPrefix, APat.RootPrefix)
  else
    Result := APath.RootPrefix = APat.RootPrefix;
end;

{ TDbGlob }

class function TDbGlob.NormalizePath(const Path: string): string;
begin
  Result := NormalizeRaw(Path);
end;

class function TDbGlob.IsValid(const Pattern: string; out ErrorText: string): Boolean;
var
  S: string;
  I: Integer;
  Ch: Char;
  LInClass: Boolean;
  LClassLen: Integer;
  LFirstInClass: Boolean;
  LColonCount: Integer;
  LColonPos: Integer;
  LNorm: string;
  LParsed: TParsedPath;
  LSeg: string;
  LCurChar: Char;
  LEndChar: Char;
begin
  ErrorText := '';
  S := Trim(Pattern);
  if S = '' then
  begin
    ErrorText := 'Glob pattern cannot be empty';
    Exit(False);
  end;

  for I := 1 to Length(S) do
  begin
    Ch := S[I];
    if (Ch = '<') or (Ch = '>') or (Ch = '"') or (Ch = '|') or
       (Ch = #0) or (Ch = #10) or (Ch = #13) then
    begin
      ErrorText := Format('Illegal character (code %d) in glob pattern', [Ord(Ch)]);
      Exit(False);
    end;
  end;

  LNorm := NormalizeRaw(S);
  if LNorm = '' then
  begin
    ErrorText := 'Glob pattern cannot be empty';
    Exit(False);
  end;

  LInClass := False;
  LClassLen := 0;
  LFirstInClass := False;
  LColonCount := 0;
  LColonPos := 0;

  I := 1;
  while I <= Length(LNorm) do
  begin
    Ch := LNorm[I];
    if Ch = ':' then
    begin
      Inc(LColonCount);
      LColonPos := I;
    end;

    if LInClass then
    begin
      if LFirstInClass and ((Ch = '!') or (Ch = '^')) then
      begin
        LFirstInClass := False;
        Inc(I);
        Continue;
      end;
      if (Ch = '[') then
      begin
        ErrorText := 'Nested ''['' is not allowed in glob character class: ' + S;
        Exit(False);
      end;
      if (Ch = ']') and (LClassLen > 0) then
      begin
        LInClass := False;
        Inc(I);
        Continue;
      end;
      LFirstInClass := False;
      if (I + 2 <= Length(LNorm)) and (LNorm[I + 1] = '-') and (LNorm[I + 2] <> ']') then
      begin
        LCurChar := Ch;
        LEndChar := LNorm[I + 2];
        if Ord(LEndChar) < Ord(LCurChar) then
        begin
          ErrorText := Format('Reversed character range [%s-%s] in pattern: %s',
            [LCurChar, LEndChar, S]);
          Exit(False);
        end;
        Inc(LClassLen, 3);
        Inc(I, 3);
        Continue;
      end;
      Inc(LClassLen);
    end
    else
    begin
      if Ch = '[' then
      begin
        LInClass := True;
        LClassLen := 0;
        LFirstInClass := True;
      end
      else if Ch = ']' then
      begin
        ErrorText := 'Unmatched closing bracket '']'' in pattern: ' + S;
        Exit(False);
      end;
    end;
    Inc(I);
  end;

  if LInClass then
  begin
    ErrorText := 'Unclosed bracket ''['' in pattern: ' + S;
    Exit(False);
  end;

  if LColonCount > 0 then
  begin
    if (LColonCount > 1) or (LColonPos <> 2) or (Length(LNorm) < 2) or (not IsAsciiLetter(LNorm[1])) then
    begin
      ErrorText := 'Illegal colon in pattern (only valid as drive specifier): ' + S;
      Exit(False);
    end;
  end;

  if Pos('***', LNorm) > 0 then
  begin
    ErrorText := 'Invalid wildcard sequence ''***'' in pattern: ' + S;
    Exit(False);
  end;

  LParsed := SplitParsedPath(LNorm);
  for LSeg in LParsed.Segments do
  begin
    if (Pos('**', LSeg) > 0) and (LSeg <> '**') then
    begin
      ErrorText := 'Double wildcard ''**'' must occupy a full path segment: ' + S;
      Exit(False);
    end;
  end;

  Result := True;
end;

class function TDbGlob.MatchesPath(const Path, Pattern: string;
  IgnoreCase: Boolean): Boolean;
var
  LErr: string;
  LPath: TParsedPath;
  LPat: TParsedPath;
  LStart: Integer;
  LLen: Integer;
  LPathCount: Integer;
begin
  if (Trim(Path) = '') or (not IsValid(Pattern, LErr)) then
    Exit(False);

  LPath := SplitParsedPath(Path);
  LPat := SplitParsedPath(Pattern);
  LPathCount := Length(LPath.Segments);

  // Anchored pattern (drive / UNC / leading backslash)
  if LPat.RootKind <> rkRelative then
  begin
    if not RootsMatch(LPath, LPat, IgnoreCase) then
      Exit(False);
    if Length(LPat.Segments) = 0 then
      Exit(LPat.HasTrailingSlash or (LPathCount = 0));
    if LPat.HasTrailingSlash then
    begin
      for LLen := 1 to LPathCount do
        if MatchSegmentsRange(LPath.Segments, 0, LLen, LPat.Segments, IgnoreCase) then
          Exit(True);
      Exit(False);
    end;
    Exit(MatchSegmentsRange(LPath.Segments, 0, LPathCount, LPat.Segments, IgnoreCase));
  end;

  if Length(LPat.Segments) = 0 then
    Exit(False);

  // Relative trailing-slash directory pattern: match any contiguous segment slice
  // (e.g., 'node_modules/', 'bin/Win64/', 'pytest-*/', '.claude/worktrees/').
  if LPat.HasTrailingSlash then
  begin
    for LStart := 0 to LPathCount - 1 do
      for LLen := 1 to LPathCount - LStart do
        if MatchSegmentsRange(LPath.Segments, LStart, LLen, LPat.Segments, IgnoreCase) then
          Exit(True);
    Exit(False);
  end;

  // Relative single-segment pattern matches basename (e.g., '*.dcu', '*.exe').
  if Length(LPat.Segments) = 1 then
  begin
    if LPat.Segments[0] = '**' then
      Exit(True);
    if LPathCount = 0 then
      Exit(False);
    Exit(MatchSegment(LPath.Segments[LPathCount - 1], LPat.Segments[0], IgnoreCase));
  end;

  // Relative multi-segment non-trailing-slash pattern matches from start of Path.
  Result := MatchSegmentsRange(LPath.Segments, 0, LPathCount, LPat.Segments, IgnoreCase);
end;

end.

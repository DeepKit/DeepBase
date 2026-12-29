unit DeepBase.Template.Engine;

{*******************************************************************************
  DeepBase.Template.Engine - Built-In Filters, Functions & Expression Helpers
  Extracted from DeepBase.Template to keep parser/renderer facade concise.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.Variants,
  System.StrUtils,
  System.IOUtils,
  System.Math,
  System.NetEncoding,
  DeepBase.Template;

procedure RegisterBuiltInTemplateFilters(ARenderer: TTemplateRenderer);
procedure RegisterBuiltInTemplateFunctions(ARenderer: TTemplateRenderer);
function TemplateParseFilterArgs(const AFilter: string; out AFilterName: string;
  out AArgs: TArray<Variant>): Boolean;
function TemplateResolveValue(const APath: string;
  const AContext: ITemplateContext; AStrictMode: Boolean): Variant;
function TemplateEvaluateCondition(const ACondition: string;
  const AContext: ITemplateContext; AStrictMode: Boolean): Boolean;
function TemplateVariantToString(const AValue: Variant): string;
function TemplateHtmlEscape(const AValue: string): string;
function TemplateIsTruthy(const AValue: Variant): Boolean;
function TemplateDefaultIncludeResolve(const ABasePath, ATemplateName: string): string;

implementation

procedure RegisterBuiltInTemplateFilters(ARenderer: TTemplateRenderer);
begin
  // String filters
  ARenderer.RegisterFilter('upper', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := UpperCase(VarToStr(AValue));
    end);
  ARenderer.RegisterFilter('lower', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := LowerCase(VarToStr(AValue));
    end);
  ARenderer.RegisterFilter('capitalize', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      S: string;
    begin
      S := VarToStr(AValue);
      if S <> '' then
        S := UpperCase(S[1]) + LowerCase(Copy(S, 2));
      Result := S;
    end);
  ARenderer.RegisterFilter('title', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      S: string;
      Words: TArray<string>;
      I: Integer;
    begin
      S := VarToStr(AValue);
      Words := S.Split([' ']);
      for I := 0 to High(Words) do
        if Words[I] <> '' then
          Words[I] := UpperCase(Words[I][1]) + LowerCase(Copy(Words[I], 2));
      Result := string.Join(' ', Words);
    end);
  ARenderer.RegisterFilter('trim', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := Trim(VarToStr(AValue));
    end);
  ARenderer.RegisterFilter('ltrim', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := TrimLeft(VarToStr(AValue));
    end);
  ARenderer.RegisterFilter('rtrim', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := TrimRight(VarToStr(AValue));
    end);
  ARenderer.RegisterFilter('truncate', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      S, Suffix: string;
      Len: Integer;
    begin
      S := VarToStr(AValue);
      Len := 50;
      Suffix := '...';
      if Length(AArgs) > 0 then Len := AArgs[0];
      if Length(AArgs) > 1 then Suffix := VarToStr(AArgs[1]);
      if Length(S) > Len then
        S := Copy(S, 1, Len) + Suffix;
      Result := S;
    end);
  ARenderer.RegisterFilter('replace', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      if Length(AArgs) >= 2 then
        Result := StringReplace(VarToStr(AValue), VarToStr(AArgs[0]), VarToStr(AArgs[1]), [rfReplaceAll])
      else
        Result := AValue;
    end);
  ARenderer.RegisterFilter('split', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      Delim: string;
    begin
      Delim := ',';
      if Length(AArgs) > 0 then Delim := VarToStr(AArgs[0]);
      Result := VarToStr(AValue).Split([Delim]);
    end);
  ARenderer.RegisterFilter('join', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      Delim, S: string;
      I: Integer;
    begin
      Delim := ', ';
      if Length(AArgs) > 0 then Delim := VarToStr(AArgs[0]);
      if VarIsArray(AValue) then
      begin
        S := '';
        for I := VarArrayLowBound(AValue, 1) to VarArrayHighBound(AValue, 1) do
        begin
          if S <> '' then S := S + Delim;
          S := S + VarToStr(AValue[I]);
        end;
        Result := S;
      end
      else
        Result := AValue;
    end);

  // Number filters
  ARenderer.RegisterFilter('abs', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := Abs(Double(AValue));
    end);
  ARenderer.RegisterFilter('round', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      Decimals: Integer;
    begin
      Decimals := 0;
      if Length(AArgs) > 0 then Decimals := AArgs[0];
      Result := RoundTo(Double(AValue), -Decimals);
    end);
  ARenderer.RegisterFilter('floor', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := Floor(Double(AValue));
    end);
  ARenderer.RegisterFilter('ceil', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := Ceil(Double(AValue));
    end);
  ARenderer.RegisterFilter('format', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      Fmt: string;
    begin
      Fmt := '%s';
      if Length(AArgs) > 0 then Fmt := VarToStr(AArgs[0]);
      Result := Format(Fmt, [AValue]);
    end);
  ARenderer.RegisterFilter('number', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      Decimals: Integer;
    begin
      Decimals := 0;
      if Length(AArgs) > 0 then Decimals := AArgs[0];
      Result := FormatFloat('#,##0.' + StringOfChar('0', Decimals), Double(AValue));
    end);

  // Date filters
  ARenderer.RegisterFilter('date', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      Fmt: string;
    begin
      Fmt := 'yyyy-mm-dd';
      if Length(AArgs) > 0 then Fmt := VarToStr(AArgs[0]);
      Result := FormatDateTime(Fmt, VarToDateTime(AValue));
    end);
  ARenderer.RegisterFilter('time', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      Fmt: string;
    begin
      Fmt := 'hh:nn:ss';
      if Length(AArgs) > 0 then Fmt := VarToStr(AArgs[0]);
      Result := FormatDateTime(Fmt, VarToDateTime(AValue));
    end);
  ARenderer.RegisterFilter('datetime', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      Fmt: string;
    begin
      Fmt := 'yyyy-mm-dd hh:nn:ss';
      if Length(AArgs) > 0 then Fmt := VarToStr(AArgs[0]);
      Result := FormatDateTime(Fmt, VarToDateTime(AValue));
    end);

  // Collection filters
  ARenderer.RegisterFilter('length', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      if VarIsArray(AValue) then
        Result := VarArrayHighBound(AValue, 1) - VarArrayLowBound(AValue, 1) + 1
      else if VarIsStr(AValue) then
        Result := Length(VarToStr(AValue))
      else
        Result := 0;
    end);
  ARenderer.RegisterFilter('first', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      S: string;
    begin
      if VarIsArray(AValue) then
        Result := AValue[VarArrayLowBound(AValue, 1)]
      else if VarIsStr(AValue) then
      begin
        S := VarToStr(AValue);
        if S <> '' then Result := S[1] else Result := '';
      end
      else
        Result := AValue;
    end);
  ARenderer.RegisterFilter('last', function(const AValue: Variant; const AArgs: array of Variant): Variant
    var
      S: string;
    begin
      if VarIsArray(AValue) then
        Result := AValue[VarArrayHighBound(AValue, 1)]
      else if VarIsStr(AValue) then
      begin
        S := VarToStr(AValue);
        if S <> '' then Result := S[Length(S)] else Result := '';
      end
      else
        Result := AValue;
    end);
  ARenderer.RegisterFilter('reverse', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      if VarIsStr(AValue) then
        Result := ReverseString(VarToStr(AValue))
      else
        Result := AValue;
    end);

  // Encoding / conditional filters
  ARenderer.RegisterFilter('default', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      if VarIsNull(AValue) or VarIsEmpty(AValue) or (VarToStr(AValue) = '') then
      begin
        if Length(AArgs) > 0 then Result := AArgs[0] else Result := '';
      end
      else
        Result := AValue;
    end);
  ARenderer.RegisterFilter('escape', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := TNetEncoding.HTML.Encode(VarToStr(AValue));
    end);
  ARenderer.RegisterFilter('raw', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := AValue;
    end);
  ARenderer.RegisterFilter('nl2br', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := StringReplace(VarToStr(AValue), #13#10, '<br/>', [rfReplaceAll]);
      Result := StringReplace(VarToStr(Result), #10, '<br/>', [rfReplaceAll]);
    end);
  ARenderer.RegisterFilter('json', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      if VarIsStr(AValue) then
        Result := '"' + StringReplace(StringReplace(VarToStr(AValue), '\', '\\', [rfReplaceAll]), '"', '\"', [rfReplaceAll]) + '"'
      else
        Result := VarToStr(AValue);
    end);
  ARenderer.RegisterFilter('urlencode', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := TNetEncoding.URL.Encode(VarToStr(AValue));
    end);
  ARenderer.RegisterFilter('base64', function(const AValue: Variant; const AArgs: array of Variant): Variant
    begin
      Result := TNetEncoding.Base64.Encode(VarToStr(AValue));
    end);
end;

procedure RegisterBuiltInTemplateFunctions(ARenderer: TTemplateRenderer);
begin
  ARenderer.RegisterFunction('now', function(const AArgs: array of Variant; const AContext: ITemplateContext): Variant
    begin
      Result := Now;
    end);
  ARenderer.RegisterFunction('today', function(const AArgs: array of Variant; const AContext: ITemplateContext): Variant
    begin
      Result := Date;
    end);
  ARenderer.RegisterFunction('random', function(const AArgs: array of Variant; const AContext: ITemplateContext): Variant
    var
      LMin, LMax: Integer;
    begin
      LMin := 0;
      LMax := MaxInt;
      if Length(AArgs) > 0 then LMax := AArgs[0];
      if Length(AArgs) > 1 then
      begin
        LMin := AArgs[0];
        LMax := AArgs[1];
      end;
      Result := LMin + Random(LMax - LMin + 1);
    end);
  ARenderer.RegisterFunction('range', function(const AArgs: array of Variant; const AContext: ITemplateContext): Variant
    var
      Start, Stop, Step, I, Idx: Integer;
      Arr: Variant;
    begin
      Start := 0;
      Stop := 10;
      Step := 1;
      if Length(AArgs) >= 1 then Stop := AArgs[0];
      if Length(AArgs) >= 2 then
      begin
        Start := AArgs[0];
        Stop := AArgs[1];
      end;
      if Length(AArgs) >= 3 then Step := AArgs[2];
      if Step = 0 then Step := 1;

      Arr := VarArrayCreate([0, Abs((Stop - Start) div Step)], varInteger);
      Idx := 0;
      I := Start;
      while ((Step > 0) and (I < Stop)) or ((Step < 0) and (I > Stop)) do
      begin
        Arr[Idx] := I;
        Inc(Idx);
        Inc(I, Step);
      end;
      Result := Arr;
    end);
  ARenderer.RegisterFunction('concat', function(const AArgs: array of Variant; const AContext: ITemplateContext): Variant
    var
      I: Integer;
      S: string;
    begin
      S := '';
      for I := 0 to High(AArgs) do
        S := S + VarToStr(AArgs[I]);
      Result := S;
    end);
  ARenderer.RegisterFunction('iif', function(const AArgs: array of Variant; const AContext: ITemplateContext): Variant
    begin
      if Length(AArgs) >= 3 then
      begin
        if AArgs[0] then Result := AArgs[1] else Result := AArgs[2];
      end
      else
        Result := Null;
    end);
end;

function TemplateParseFilterArgs(const AFilter: string; out AFilterName: string;
  out AArgs: TArray<Variant>): Boolean;
var
  LParenPos, LColonPos: Integer;
  LArgsStr: string;
  LArgStrings: TArray<string>;

  procedure ParseArgs;
  var
    I, LIntArg: Integer;
    LArg: string;
    LFloatArg: Double;
  begin
    if LArgsStr <> '' then
    begin
      SetLength(AArgs, Length(LArgStrings));
      for I := 0 to High(LArgStrings) do
      begin
        LArg := Trim(LArgStrings[I]);
        if (LArg <> '') and ((LArg[1] = '"') or (LArg[1] = '''')) then
          AArgs[I] := Copy(LArg, 2, Length(LArg) - 2)
        else if TryStrToInt(LArg, LIntArg) then
          AArgs[I] := LIntArg
        else if TryStrToFloat(LArg, LFloatArg) then
          AArgs[I] := LFloatArg
        else
          AArgs[I] := LArg;
      end;
    end
    else
      SetLength(AArgs, 0);
  end;

begin
  Result := True;
  LParenPos := Pos('(', AFilter);
  if LParenPos > 0 then
  begin
    AFilterName := Trim(Copy(AFilter, 1, LParenPos - 1));
    LArgsStr := Copy(AFilter, LParenPos + 1);
    LArgsStr := Trim(Copy(LArgsStr, 1, Length(LArgsStr) - 1));
    LArgStrings := LArgsStr.Split([',']);
    ParseArgs;
  end
  else
  begin
    LColonPos := Pos(':', AFilter);
    if LColonPos > 0 then
    begin
      AFilterName := Trim(Copy(AFilter, 1, LColonPos - 1));
      LArgsStr := Copy(AFilter, LColonPos + 1);
      LArgStrings := LArgsStr.Split([':']);
      ParseArgs;
    end
    else
    begin
      AFilterName := Trim(AFilter);
      SetLength(AArgs, 0);
    end;
  end;
end;

function TemplateResolveValue(const APath: string;
  const AContext: ITemplateContext; AStrictMode: Boolean): Variant;
var
  LParts: TArray<string>;
  LValue: Variant;
  LIdx, LBracketPos, LIntVal, I, J: Integer;
  LFloatVal: Double;
  LPart, LArrayPart, LNestedPath: string;
begin
  if APath = '' then
    Exit(Null);

  if (APath[1] = '"') or (APath[1] = '''') then
    Exit(Copy(APath, 2, Length(APath) - 2));
  if TryStrToInt(APath, LIntVal) then
    Exit(LIntVal);
  if TryStrToFloat(APath, LFloatVal) then
    Exit(LFloatVal);
  if SameText(APath, 'true') then
    Exit(True);
  if SameText(APath, 'false') then
    Exit(False);
  if SameText(APath, 'null') or SameText(APath, 'nil') then
    Exit(Null);

  if AContext.HasValue(APath) then
    Exit(AContext.GetValue(APath));

  if (Pos('.', APath) = 0) and (Pos('[', APath) = 0) then
  begin
    if AStrictMode then
      raise ETemplateRenderException.CreateFmt('Undefined variable: %s', [APath]);
    Exit(Null);
  end;

  LParts := APath.Split(['.']);
  LValue := AContext.GetValue(LParts[0]);
  LBracketPos := Pos('[', LParts[0]);
  if LBracketPos > 0 then
  begin
    LPart := Copy(LParts[0], 1, LBracketPos - 1);
    LArrayPart := Copy(LParts[0], LBracketPos + 1);
    LArrayPart := Copy(LArrayPart, 1, Length(LArrayPart) - 1);
    LValue := AContext.GetValue(LPart);
    if VarIsArray(LValue) and TryStrToInt(LArrayPart, LIdx) then
      LValue := LValue[LIdx];
  end;

  for I := 1 to High(LParts) do
  begin
    if VarIsNull(LValue) then
      Break;
    LPart := LParts[I];
    LBracketPos := Pos('[', LPart);
    if LBracketPos > 0 then
    begin
      LArrayPart := Copy(LPart, LBracketPos + 1);
      LArrayPart := Copy(LArrayPart, 1, Length(LArrayPart) - 1);
      LPart := Copy(LPart, 1, LBracketPos - 1);
      if (LPart <> '') and AContext.HasValue(LParts[0] + '.' + LPart) then
        LValue := AContext.GetValue(LParts[0] + '.' + LPart);
      if VarIsArray(LValue) and TryStrToInt(LArrayPart, LIdx) then
        LValue := LValue[LIdx];
    end
    else
    begin
      LNestedPath := '';
      for J := 0 to I do
      begin
        if LNestedPath <> '' then LNestedPath := LNestedPath + '.';
        LNestedPath := LNestedPath + LParts[J];
      end;
      if AContext.HasValue(LNestedPath) then
        LValue := AContext.GetValue(LNestedPath)
      else if AStrictMode then
        raise ETemplateRenderException.CreateFmt('Undefined variable: %s', [APath])
      else
        LValue := Null;
    end;
  end;
  Result := LValue;
end;

function TemplateEvaluateCondition(const ACondition: string;
  const AContext: ITemplateContext; AStrictMode: Boolean): Boolean;
var
  LCondition, LPart: string;
  LParts: TArray<string>;
  LLeft, LRight: Variant;
begin
  LCondition := Trim(ACondition);
  if StartsText('not ', LCondition) or StartsText('!', LCondition) then
  begin
    if StartsText('not ', LCondition) then
      LCondition := Trim(Copy(LCondition, 5))
    else
      LCondition := Trim(Copy(LCondition, 2));
    Exit(not TemplateEvaluateCondition(LCondition, AContext, AStrictMode));
  end;

  if ContainsText(LCondition, ' and ') then
  begin
    LParts := LCondition.Split([' and '], TStringSplitOptions.None);
    Result := True;
    for LPart in LParts do
      Result := Result and TemplateEvaluateCondition(LPart, AContext, AStrictMode);
    Exit;
  end;

  if ContainsText(LCondition, ' or ') then
  begin
    LParts := LCondition.Split([' or '], TStringSplitOptions.None);
    Result := False;
    for LPart in LParts do
      Result := Result or TemplateEvaluateCondition(LPart, AContext, AStrictMode);
    Exit;
  end;

  if ContainsText(LCondition, '==') or ContainsText(LCondition, '=') then
  begin
    if ContainsText(LCondition, '==') then LParts := LCondition.Split(['=='])
    else LParts := LCondition.Split(['=']);
    if Length(LParts) = 2 then
    begin
      LLeft := TemplateResolveValue(Trim(LParts[0]), AContext, AStrictMode);
      LRight := TemplateResolveValue(Trim(LParts[1]), AContext, AStrictMode);
      Exit(VarToStr(LLeft) = VarToStr(LRight));
    end;
  end;

  if ContainsText(LCondition, '!=') or ContainsText(LCondition, '<>') then
  begin
    if ContainsText(LCondition, '!=') then LParts := LCondition.Split(['!='])
    else LParts := LCondition.Split(['<>']);
    if Length(LParts) = 2 then
    begin
      LLeft := TemplateResolveValue(Trim(LParts[0]), AContext, AStrictMode);
      LRight := TemplateResolveValue(Trim(LParts[1]), AContext, AStrictMode);
      Exit(VarToStr(LLeft) <> VarToStr(LRight));
    end;
  end;

  if ContainsText(LCondition, '>=') then
  begin
    LParts := LCondition.Split(['>=']);
    if Length(LParts) = 2 then
    begin
      LLeft := TemplateResolveValue(Trim(LParts[0]), AContext, AStrictMode);
      LRight := TemplateResolveValue(Trim(LParts[1]), AContext, AStrictMode);
      Exit(Double(LLeft) >= Double(LRight));
    end;
  end;

  if ContainsText(LCondition, '<=') then
  begin
    LParts := LCondition.Split(['<=']);
    if Length(LParts) = 2 then
    begin
      LLeft := TemplateResolveValue(Trim(LParts[0]), AContext, AStrictMode);
      LRight := TemplateResolveValue(Trim(LParts[1]), AContext, AStrictMode);
      Exit(Double(LLeft) <= Double(LRight));
    end;
  end;

  if ContainsText(LCondition, '>') then
  begin
    LParts := LCondition.Split(['>']);
    if Length(LParts) = 2 then
    begin
      LLeft := TemplateResolveValue(Trim(LParts[0]), AContext, AStrictMode);
      LRight := TemplateResolveValue(Trim(LParts[1]), AContext, AStrictMode);
      Exit(Double(LLeft) > Double(LRight));
    end;
  end;

  if ContainsText(LCondition, '<') then
  begin
    LParts := LCondition.Split(['<']);
    if Length(LParts) = 2 then
    begin
      LLeft := TemplateResolveValue(Trim(LParts[0]), AContext, AStrictMode);
      LRight := TemplateResolveValue(Trim(LParts[1]), AContext, AStrictMode);
      Exit(Double(LLeft) < Double(LRight));
    end;
  end;

  LLeft := TemplateResolveValue(LCondition, AContext, AStrictMode);
  Result := TemplateIsTruthy(LLeft);
end;

function TemplateVariantToString(const AValue: Variant): string;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then
    Result := ''
  else if VarType(AValue) = varBoolean then
  begin
    if AValue then Result := 'true' else Result := 'false';
  end
  else
    Result := VarToStr(AValue);
end;

function TemplateHtmlEscape(const AValue: string): string;
begin
  Result := AValue;
  Result := StringReplace(Result, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
  Result := StringReplace(Result, '''', '&#39;', [rfReplaceAll]);
end;

function TemplateIsTruthy(const AValue: Variant): Boolean;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then
    Result := False
  else if VarType(AValue) = varBoolean then
    Result := AValue
  else if VarIsNumeric(AValue) then
    Result := AValue <> 0
  else if VarIsStr(AValue) then
    Result := VarToStr(AValue) <> ''
  else if VarIsArray(AValue) then
    Result := VarArrayHighBound(AValue, 1) >= VarArrayLowBound(AValue, 1)
  else
    Result := True;
end;

function TemplateDefaultIncludeResolve(const ABasePath, ATemplateName: string): string;
var
  LPath, LResolved, LBase: string;
begin
  Result := '';
  // A16/Top20#16: SSTI path traversal guard.
  if (ATemplateName = '') or (Pos('\', ATemplateName) > 0) or
     ((Pos('/', ATemplateName) > 0) and (Pos('..', ATemplateName) > 0)) or
     TPath.IsPathRooted(ATemplateName) then
    Exit;

  if ABasePath <> '' then
  begin
    LPath := TPath.Combine(ABasePath, ATemplateName);
    LResolved := TPath.GetFullPath(LPath);
    LBase := TPath.GetFullPath(ABasePath);
    if not LResolved.StartsWith(LBase, True) then
      Exit;
  end
  else
    LPath := ATemplateName;

  if TFile.Exists(LPath) then
    Result := TFile.ReadAllText(LPath, TEncoding.UTF8);
end;

end.

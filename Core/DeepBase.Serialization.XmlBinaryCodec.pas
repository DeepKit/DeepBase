unit DeepBase.Serialization.XmlBinaryCodec;

{*******************************************************************************
  DeepBase.Serialization.XmlBinaryCodec - XML & Binary Serialization Codecs
  Extracted from DeepBase.Serialization preserving CR-015/CR-016/CR-017/CR-018
  guards (bounds checks, type-kind match, allowlist, enum range checks).
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.TypInfo,
  System.Rtti,
  DeepBase.Serialization,
  DeepBase.Serialization.JsonCodec;

function XmlEscapeStr(const AValue: string): string;
function XmlUnescapeStr(const AValue: string): string;
function XmlGetPropertyName(AProp: TRttiProperty;
  const AOptions: TSerializationOptions): string;
function XmlShouldSerializeProp(AProp: TRttiProperty): Boolean;
function XmlValueToStr(const AValue: TValue; const AName: string;
  AIndent: Integer; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): string;
function XmlObjectToStr(AObject: TObject; const AName: string;
  AIndent: Integer; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): string;
function XmlDeserializeDocument(const AData: string; AClass: TClass;
  AContext: TSerializationContext; const AOptions: TSerializationOptions;
  var ARttiContext: TRttiContext): TObject;

procedure BinWriteString(AStream: TStream; const AValue: string);
function BinReadString(AStream: TStream): string;
procedure BinWriteInteger(AStream: TStream; AValue: Int64);
function BinReadInteger(AStream: TStream): Int64;
procedure BinWriteFloat(AStream: TStream; AValue: Double);
function BinReadFloat(AStream: TStream): Double;
function BinShouldSerializeProp(AProp: TRttiProperty): Boolean;
procedure BinWriteValue(AStream: TStream; const AValue: TValue;
  AContext: TSerializationContext; var ARttiContext: TRttiContext);
procedure BinWriteObject(AStream: TStream; AObject: TObject;
  AContext: TSerializationContext; var ARttiContext: TRttiContext);
function BinReadValue(AStream: TStream; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; ATypeRegistry: TTypeRegistry;
  var ARttiContext: TRttiContext): TValue;
function BinReadObject(AStream: TStream; AClass: TClass;
  AContext: TSerializationContext; ATypeRegistry: TTypeRegistry;
  var ARttiContext: TRttiContext): TObject;

implementation

function XmlEscapeStr(const AValue: string): string;
begin
  Result := AValue;
  Result := StringReplace(Result, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
  Result := StringReplace(Result, '''', '&apos;', [rfReplaceAll]);
end;

function XmlUnescapeStr(const AValue: string): string;
begin
  Result := AValue;
  Result := StringReplace(Result, '&lt;', '<', [rfReplaceAll]);
  Result := StringReplace(Result, '&gt;', '>', [rfReplaceAll]);
  Result := StringReplace(Result, '&quot;', '"', [rfReplaceAll]);
  Result := StringReplace(Result, '&apos;', '''', [rfReplaceAll]);
  Result := StringReplace(Result, '&amp;', '&', [rfReplaceAll]);
end;

function XmlGetPropertyName(AProp: TRttiProperty;
  const AOptions: TSerializationOptions): string;
var
  LAttr: TCustomAttribute;
begin
  for LAttr in AProp.GetAttributes do
    if (LAttr is SerializeAttribute) and (SerializeAttribute(LAttr).Name <> '') then
      Exit(SerializeAttribute(LAttr).Name);

  Result := AProp.Name;
  if AOptions.UseCamelCase and (Length(Result) > 0) then
    Result[1] := LowerCase(Result[1])[1];
end;

function XmlShouldSerializeProp(AProp: TRttiProperty): Boolean;
begin
  Result := JsonShouldSerializeProp(AProp);
end;

function XmlValueToStr(const AValue: TValue; const AName: string;
  AIndent: Integer; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): string;
var
  LIndentStr, LNewLine: string;
begin
  if AOptions.PrettyPrint then
  begin
    LIndentStr := StringOfChar(' ', AIndent * AOptions.IndentSize);
    LNewLine := sLineBreak;
  end
  else
  begin
    LIndentStr := '';
    LNewLine := '';
  end;

  if AValue.IsEmpty then
    Exit(LIndentStr + '<' + AName + '/>' + LNewLine);

  case AValue.Kind of
    tkInteger, tkInt64:
      Result := LIndentStr + '<' + AName + '>' + IntToStr(AValue.AsInt64) + '</' + AName + '>' + LNewLine;
    tkFloat:
      if AValue.TypeInfo = TypeInfo(TDateTime) then
        Result := LIndentStr + '<' + AName + '>' + FormatDateTime(AOptions.DateFormat, AValue.AsExtended) + '</' + AName + '>' + LNewLine
      else
        Result := LIndentStr + '<' + AName + '>' + FloatToStr(AValue.AsExtended) + '</' + AName + '>' + LNewLine;
    tkString, tkLString, tkWString, tkUString:
      Result := LIndentStr + '<' + AName + '>' + XmlEscapeStr(AValue.AsString) + '</' + AName + '>' + LNewLine;
    tkEnumeration:
      if AValue.TypeInfo = TypeInfo(Boolean) then
        Result := LIndentStr + '<' + AName + '>' + BoolToStr(AValue.AsBoolean, True) + '</' + AName + '>' + LNewLine
      else if AOptions.EnumAsString then
        Result := LIndentStr + '<' + AName + '>' + GetEnumName(AValue.TypeInfo, AValue.AsOrdinal) + '</' + AName + '>' + LNewLine
      else
        Result := LIndentStr + '<' + AName + '>' + IntToStr(AValue.AsOrdinal) + '</' + AName + '>' + LNewLine;
    tkClass:
      Result := XmlObjectToStr(AValue.AsObject, AName, AIndent, AContext, AOptions, ARttiContext);
    tkRecord, tkMRecord:
      raise ESerializationException.CreateFmt(
        'XML 序列化暂不支持 record 字段: %s（请改用 JSON 序列化器）',
        [AValue.TypeInfo.Name]);
  else
    Result := LIndentStr + '<' + AName + '/>' + LNewLine;
  end;
end;

function XmlObjectToStr(AObject: TObject; const AName: string;
  AIndent: Integer; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): string;
var
  LType: TRttiType;
  LProp: TRttiProperty;
  LValue: TValue;
  LPropName, LIndentStr, LNewLine: string;
begin
  if not Assigned(AObject) then
  begin
    if AOptions.IncludeNulls then
      Result := StringOfChar(' ', AIndent * AOptions.IndentSize) + '<' + AName + '/>'
    else
      Result := '';
    Exit;
  end;

  if AOptions.PrettyPrint then
  begin
    LIndentStr := StringOfChar(' ', AIndent * AOptions.IndentSize);
    LNewLine := sLineBreak;
  end
  else
  begin
    LIndentStr := '';
    LNewLine := '';
  end;

  AContext.EnterObject(AObject);
  try
    Result := LIndentStr + '<' + AName + '>' + LNewLine;
    LType := ARttiContext.GetType(AObject.ClassType);
    for LProp in LType.GetProperties do
    begin
      if not XmlShouldSerializeProp(LProp) then
        Continue;
      LPropName := XmlGetPropertyName(LProp, AOptions);
      AContext.PushPath(LPropName);
      try
        LValue := LProp.GetValue(AObject);
        if LValue.IsEmpty and (not AOptions.IncludeNulls) then
          Continue;
        if (LValue.Kind = tkClass) and (LValue.AsObject = nil) and (not AOptions.IncludeNulls) then
          Continue;
        Result := Result + XmlValueToStr(LValue, LPropName, AIndent + 1, AContext, AOptions, ARttiContext);
      finally
        AContext.PopPath;
      end;
    end;
    Result := Result + LIndentStr + '</' + AName + '>' + LNewLine;
  finally
    AContext.LeaveObject(AObject);
  end;
end;

function XmlExtractTagContent(const AXml, ATag: string; out AContent: string): Boolean;
var
  OpenTag, CloseTag: string;
  StartPos, EndPos: Integer;
begin
  OpenTag := '<' + ATag + '>';
  CloseTag := '</' + ATag + '>';
  StartPos := AXml.IndexOf(OpenTag);
  if StartPos < 0 then
    Exit(False);
  StartPos := StartPos + Length(OpenTag);
  EndPos := AXml.IndexOf(CloseTag, StartPos);
  if EndPos < 0 then
    Exit(False);
  AContent := AXml.Substring(StartPos, EndPos - StartPos).Trim;
  Result := True;
end;

function XmlDeserializeDocument(const AData: string; AClass: TClass;
  AContext: TSerializationContext; const AOptions: TSerializationOptions;
  var ARttiContext: TRttiContext): TObject;

  procedure ParseElementToValue(const AText: string; ATypeInfo: PTypeInfo; out AValue: TValue);
  var
    LConverter: ISerializerValueConverter;
    LStr: string;
    LDT: TDateTime;
    LOrdinal: Integer;
  begin
    LStr := XmlUnescapeStr(AText);
    LConverter := AContext.FindConverter(ATypeInfo);
    if Assigned(LConverter) then
    begin
      AValue := LConverter.Deserialize(TValue.From<string>(LStr), ATypeInfo, AContext);
      Exit;
    end;

    case ATypeInfo.Kind of
      tkInteger:
        AValue := TValue.From<Integer>(StrToIntDef(LStr, 0));
      tkInt64:
        AValue := TValue.From<Int64>(StrToInt64Def(LStr, 0));
      tkFloat:
        if ATypeInfo = TypeInfo(TDateTime) then
        begin
          ParsePersistedDateTime(LStr, LDT);
          AValue := TValue.From<TDateTime>(LDT);
        end
        else
          AValue := TValue.From<Double>(StrToFloatDef(LStr, 0));
      tkString, tkLString, tkWString, tkUString:
        AValue := TValue.From<string>(LStr);
      tkEnumeration:
        if ATypeInfo = TypeInfo(Boolean) then
          AValue := TValue.From<Boolean>(SameText(LStr, 'True'))
        else
        begin
          LOrdinal := GetEnumValue(ATypeInfo, LStr);
          ValidateEnumOrdinal(ATypeInfo, LOrdinal, LStr);
          AValue := TValue.FromOrdinal(ATypeInfo, LOrdinal);
        end;
      tkRecord, tkMRecord:
        raise ESerializationException.CreateFmt(
          'XML 反序列化暂不支持 record 字段: %s（请改用 JSON 序列化器）',
          [ATypeInfo.Name]);
    else
      AValue := TValue.Empty;
    end;
  end;

  function XmlToObject(const AXml: string; ATargetClass: TClass): TObject;
  var
    LType: TRttiType;
    LProp: TRttiProperty;
    LPropName, LContent: string;
    LValue: TValue;
  begin
    if not AContext.IsAllowedType(ATargetClass) then
      raise ESerializationException.CreateFmt('Unauthorized type for deserialization: %s', [ATargetClass.ClassName]);

    LType := ARttiContext.GetType(ATargetClass);
    Result := LType.AsInstance.MetaclassType.Create;
    AContext.EnterObject(Result);
    try
      for LProp in LType.GetProperties do
      begin
        if not XmlShouldSerializeProp(LProp) then
          Continue;
        LPropName := XmlGetPropertyName(LProp, AOptions);
        AContext.PushPath(LPropName);
        try
          if not XmlExtractTagContent(AXml, LPropName, LContent) then
            Continue;
          if LProp.PropertyType.TypeKind = tkClass then
          begin
            if LContent <> '' then
              LValue := TValue.From<TObject>(XmlToObject(LContent, LProp.PropertyType.AsInstance.MetaclassType))
            else
              LValue := TValue.Empty;
          end
          else
            ParseElementToValue(LContent, LProp.PropertyType.Handle, LValue);

          if not LValue.IsEmpty then
            LProp.SetValue(Result, LValue);
        finally
          AContext.PopPath;
        end;
      end;
    finally
      AContext.LeaveObject(Result);
    end;
  end;

var
  LXml, LClassName, LRootContent: string;
  LDeclEnd: Integer;
begin
  if AData.Trim.IsEmpty then
    raise ESerializationException.Create('Cannot deserialize empty XML');

  LXml := AData.Trim;
  if LXml.StartsWith('<?xml') then
  begin
    LDeclEnd := LXml.IndexOf('?>');
    if LDeclEnd >= 0 then
      LXml := LXml.Substring(LDeclEnd + 2).Trim;
  end;

  LClassName := AClass.ClassName;

  if not AContext.IsAllowedType(AClass) then
    raise ESerializationException.CreateFmt('Unauthorized type for deserialization: %s', [AClass.ClassName]);

  if XmlExtractTagContent(LXml, LClassName, LRootContent) then
    Result := XmlToObject(LRootContent, AClass)
  else
    Result := XmlToObject(LXml, AClass);
end;

procedure BinWriteString(AStream: TStream; const AValue: string);
var
  LLen: Integer;
  LBytes: TBytes;
begin
  LBytes := TEncoding.UTF8.GetBytes(AValue);
  LLen := Length(LBytes);
  AStream.WriteBuffer(LLen, SizeOf(LLen));
  if LLen > 0 then
    AStream.WriteBuffer(LBytes[0], LLen);
end;

function BinReadString(AStream: TStream): string;
const
  // CR-017: guard against forged 2GB length allocations.
  MAX_BINARY_STRING_BYTES = 16 * 1024 * 1024;
var
  LLen: Integer;
  LBytes: TBytes;
begin
  AStream.ReadBuffer(LLen, SizeOf(LLen));
  if (LLen < 0) or (LLen > MAX_BINARY_STRING_BYTES) then
    raise ESerializationException.CreateFmt('二进制流字符串长度非法: %d', [LLen]);
  if LLen > 0 then
  begin
    SetLength(LBytes, LLen);
    AStream.ReadBuffer(LBytes[0], LLen);
    Result := TEncoding.UTF8.GetString(LBytes);
  end
  else
    Result := '';
end;

procedure BinWriteInteger(AStream: TStream; AValue: Int64);
begin
  AStream.WriteBuffer(AValue, SizeOf(AValue));
end;

function BinReadInteger(AStream: TStream): Int64;
begin
  AStream.ReadBuffer(Result, SizeOf(Result));
end;

procedure BinWriteFloat(AStream: TStream; AValue: Double);
begin
  AStream.WriteBuffer(AValue, SizeOf(AValue));
end;

function BinReadFloat(AStream: TStream): Double;
begin
  AStream.ReadBuffer(Result, SizeOf(Result));
end;

function BinShouldSerializeProp(AProp: TRttiProperty): Boolean;
begin
  Result := JsonShouldSerializeProp(AProp);
end;

procedure BinWriteValue(AStream: TStream; const AValue: TValue;
  AContext: TSerializationContext; var ARttiContext: TRttiContext);
var
  LKind: Byte;
begin
  if AValue.IsEmpty then
  begin
    LKind := 0;
    AStream.WriteBuffer(LKind, 1);
    Exit;
  end;

  LKind := Byte(AValue.Kind);
  AStream.WriteBuffer(LKind, 1);
  case AValue.Kind of
    tkInteger, tkInt64:
      BinWriteInteger(AStream, AValue.AsInt64);
    tkFloat:
      BinWriteFloat(AStream, AValue.AsExtended);
    tkString, tkLString, tkWString, tkUString:
      BinWriteString(AStream, AValue.AsString);
    tkEnumeration:
      BinWriteInteger(AStream, AValue.AsOrdinal);
    tkClass:
      BinWriteObject(AStream, AValue.AsObject, AContext, ARttiContext);
    tkRecord, tkMRecord:
      raise ESerializationException.CreateFmt(
        '二进制序列化暂不支持 record 字段: %s（请改用 JSON 序列化器）',
        [AValue.TypeInfo.Name]);
  end;
end;

procedure BinWriteObject(AStream: TStream; AObject: TObject;
  AContext: TSerializationContext; var ARttiContext: TRttiContext);
var
  LType: TRttiType;
  LProp: TRttiProperty;
  LValue: TValue;
  LIsNull: Byte;
  LPropCount: Integer;
  LProps: TList<TRttiProperty>;
begin
  if not Assigned(AObject) then
  begin
    LIsNull := 1;
    AStream.WriteBuffer(LIsNull, 1);
    Exit;
  end;

  LIsNull := 0;
  AStream.WriteBuffer(LIsNull, 1);
  AContext.EnterObject(AObject);
  try
    BinWriteString(AStream, AObject.ClassName);
    LProps := TList<TRttiProperty>.Create;
    try
      LType := ARttiContext.GetType(AObject.ClassType);
      for LProp in LType.GetProperties do
        if BinShouldSerializeProp(LProp) then
          LProps.Add(LProp);
      LPropCount := LProps.Count;
      AStream.WriteBuffer(LPropCount, SizeOf(LPropCount));
      for LProp in LProps do
      begin
        BinWriteString(AStream, LProp.Name);
        LValue := LProp.GetValue(AObject);
        BinWriteValue(AStream, LValue, AContext, ARttiContext);
      end;
    finally
      LProps.Free;
    end;
  finally
    AContext.LeaveObject(AObject);
  end;
end;

function BinReadValue(AStream: TStream; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; ATypeRegistry: TTypeRegistry;
  var ARttiContext: TRttiContext): TValue;
var
  LKind: Byte;
  LOrdinal: Integer;
begin
  AStream.ReadBuffer(LKind, 1);
  if LKind = 0 then
    Exit(TValue.Empty);

  // CR-017: enforce kind byte matches target property type.
  if Assigned(ATypeInfo) and
     not ((TTypeKind(LKind) = ATypeInfo.Kind) or
          ((TTypeKind(LKind) in [tkInteger, tkInt64]) and
           (ATypeInfo.Kind in [tkInteger, tkInt64]))) then
    raise ESerializationException.CreateFmt(
      '二进制流类型不匹配: 流内 kind=%d，目标 %s (kind=%d)',
      [LKind, ATypeInfo.Name, Ord(ATypeInfo.Kind)]);

  case TTypeKind(LKind) of
    tkInteger:
      Result := TValue.From<Integer>(BinReadInteger(AStream));
    tkInt64:
      Result := TValue.From<Int64>(BinReadInteger(AStream));
    tkFloat:
      Result := TValue.From<Double>(BinReadFloat(AStream));
    tkString, tkLString, tkWString, tkUString:
      Result := TValue.From<string>(BinReadString(AStream));
    tkEnumeration:
      begin
        LOrdinal := BinReadInteger(AStream);
        ValidateEnumOrdinal(ATypeInfo, LOrdinal, IntToStr(LOrdinal));
        Result := TValue.FromOrdinal(ATypeInfo, LOrdinal);
      end;
    tkClass:
      if Assigned(ATypeInfo) then
        Result := TValue.From<TObject>(BinReadObject(AStream,
          GetTypeData(ATypeInfo).ClassType, AContext, ATypeRegistry, ARttiContext))
      else
        Result := TValue.From<TObject>(BinReadObject(AStream, nil, AContext,
          ATypeRegistry, ARttiContext));
    tkRecord, tkMRecord:
      raise ESerializationException.CreateFmt(
        '二进制反序列化不支持 record kind: %s', [ATypeInfo.Name]);
  else
    raise ESerializationException.CreateFmt('二进制流包含不支持的值类型 kind=%d', [LKind]);
  end;
end;

function BinReadObject(AStream: TStream; AClass: TClass;
  AContext: TSerializationContext; ATypeRegistry: TTypeRegistry;
  var ARttiContext: TRttiContext): TObject;
var
  LIsNull: Byte;
  LClassName, LPropName: string;
  LPropCount, I: Integer;
  LType: TRttiType;
  LProp: TRttiProperty;
  LValue: TValue;
  LActualClass: TClass;
begin
  AStream.ReadBuffer(LIsNull, 1);
  if LIsNull = 1 then
    Exit(nil);

  LClassName := BinReadString(AStream);
  if not ATypeRegistry.TryGetClass(LClassName, LActualClass) then
    LActualClass := AClass;
  if not Assigned(LActualClass) then
    raise ESerializationException.CreateFmt('Cannot deserialize unknown class: %s', [LClassName]);

  // CR-017: enforce allowlist and hierarchy compatibility on binary stream.
  if not AContext.IsAllowedType(LActualClass) then
    raise ESerializationException.CreateFmt('类型不在反序列化白名单内: %s', [LActualClass.ClassName]);
  if (AClass <> nil) and (not LActualClass.InheritsFrom(AClass)) then
    raise ESerializationException.CreateFmt('流内类 %s 与声明类型 %s 不兼容',
      [LActualClass.ClassName, AClass.ClassName]);

  LType := ARttiContext.GetType(LActualClass);
  Result := LType.AsInstance.MetaclassType.Create;
  AContext.EnterObject(Result);
  try
    AStream.ReadBuffer(LPropCount, SizeOf(LPropCount));
    if (LPropCount < 0) or (LPropCount > 100000) then
      raise ESerializationException.CreateFmt('二进制流属性数非法: %d', [LPropCount]);
    for I := 0 to LPropCount - 1 do
    begin
      LPropName := BinReadString(AStream);
      LProp := LType.GetProperty(LPropName);
      if Assigned(LProp) then
      begin
        LValue := BinReadValue(AStream, LProp.PropertyType.Handle, AContext,
          ATypeRegistry, ARttiContext);
        if not LValue.IsEmpty then
          LProp.SetValue(Result, LValue);
      end
      else
        BinReadValue(AStream, nil, AContext, ATypeRegistry, ARttiContext);
    end;
  finally
    AContext.LeaveObject(Result);
  end;
end;

end.

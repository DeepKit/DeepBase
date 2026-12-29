unit DeepBase.Serialization.JsonCodec;

{*******************************************************************************
  DeepBase.Serialization.JsonCodec - JSON RTTI Codec & Type-Guard Validation
  Extracted from DeepBase.Serialization while preserving exact A5-R04/CR-015/
  CR-016/CR-018 validation semantics.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  System.Rtti,
  System.JSON,
  System.DateUtils,
  DeepBase.Serialization;

type
  /// A5-R04: shared JSON value-kind classification table.
  TJsonValueKind = (vkNull, vkNumber, vkString, vkBoolean, vkObject, vkArray);
  TJsonValueKinds = set of TJsonValueKind;

function TryParsePersistedDateTime(const S: string; out DT: TDateTime): Boolean;
procedure ParsePersistedDateTime(const S: string; out DT: TDateTime);
procedure ValidateEnumOrdinal(ATypeInfo: PTypeInfo; AOrdinal: Integer;
  const AValueText: string);
function JsonValueKindOf(AJson: TJSONValue): TJsonValueKind;
function AcceptedJsonKindsForType(ATypeInfo: PTypeInfo): TJsonValueKinds;
procedure RequireJsonValueKind(AJson: TJSONValue; AContext: TSerializationContext;
  const ATargetTypeName: string; const AAllowed: TJsonValueKinds);
procedure ValidateScalarJsonValue(AJson: TJSONValue; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext);
procedure ValidateContainerJsonValue(AJson: TJSONValue; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; AContainerKind: TJsonValueKind);

function JsonGetPropertyName(AProp: TRttiProperty;
  const AOptions: TSerializationOptions): string;
function JsonShouldSerializeProp(AProp: TRttiProperty): Boolean;
function JsonValueToJson(const AValue: TValue; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): TJSONValue;
function JsonRecordToJson(const AValue: TValue; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): TJSONObject;
function JsonObjectToJson(AObject: TObject; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext;
  AIsRoot: Boolean = False): TJSONObject;
function JsonArrayToJson(const AValue: TValue; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): TJSONArray;
function JsonDeserializeValue(AJson: TJSONValue; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; var ARttiContext: TRttiContext): TValue;
function JsonDeserializeRecord(AJson: TJSONObject; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; var ARttiContext: TRttiContext): TValue;
function JsonDeserializeObject(AJson: TJSONObject; AClass: TClass;
  AContext: TSerializationContext; const AOptions: TSerializationOptions;
  var ARttiContext: TRttiContext): TObject;
function JsonDeserializeArray(AJson: TJSONArray; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; var ARttiContext: TRttiContext): TValue;

implementation

const
  JSON_VALUE_KIND_NAMES: array[TJsonValueKind] of string =
    ('null', 'number', 'string', 'boolean', 'object', 'array');

function TryParsePersistedDateTime(const S: string; out DT: TDateTime): Boolean;
var
  FS: TFormatSettings;
begin
  // CR-016: locale-independent parsing; naive local ISO first to avoid TZ drift.
  FS := TFormatSettings.Invariant;
  Result := TryStrToDateTime(S, DT, FS);
  if not Result then
    Result := TryISO8601ToDate(S, DT, True);
end;

procedure ParsePersistedDateTime(const S: string; out DT: TDateTime);
begin
  if not TryParsePersistedDateTime(S, DT) then
    raise ESerializationException.CreateFmt('无法按固定格式解析日期时间: "%s"', [S]);
end;

procedure ValidateEnumOrdinal(ATypeInfo: PTypeInfo; AOrdinal: Integer;
  const AValueText: string);
var
  TypeData: PTypeData;
begin
  if AOrdinal < 0 then
    raise ESerializationException.CreateFmt('未知枚举值 "%s" (%s)',
      [AValueText, ATypeInfo.Name]);
  TypeData := GetTypeData(ATypeInfo);
  if (AOrdinal < TypeData.MinValue) or (AOrdinal > TypeData.MaxValue) then
    raise ESerializationException.CreateFmt(
      '枚举序数 %d 超出 %s 的范围 [%d..%d]',
      [AOrdinal, ATypeInfo.Name, TypeData.MinValue, TypeData.MaxValue]);
end;

function JsonValueKindOf(AJson: TJSONValue): TJsonValueKind;
begin
  // TJSONObject inherits TJSONArray; check TJSONObject first.
  if AJson is TJSONNull then
    Result := vkNull
  else if AJson is TJSONNumber then
    Result := vkNumber
  else if AJson is TJSONString then
    Result := vkString
  else if AJson is TJSONBool then
    Result := vkBoolean
  else if AJson is TJSONObject then
    Result := vkObject
  else
    Result := vkArray;
end;

function AcceptedJsonKindsForType(ATypeInfo: PTypeInfo): TJsonValueKinds;
begin
  case ATypeInfo.Kind of
    tkInteger, tkInt64:
      Result := [vkNumber];
    tkFloat:
      if ATypeInfo = TypeInfo(TDateTime) then
        Result := [vkNumber, vkString]
      else
        Result := [vkNumber];
    tkString, tkLString, tkWString, tkUString:
      Result := [vkString];
    tkRecord, tkMRecord:
      Result := [vkObject];
    tkEnumeration:
      if ATypeInfo = TypeInfo(Boolean) then
        Result := [vkBoolean]
      else
        Result := [vkString, vkNumber];
  else
    Result := [];
  end;
end;

procedure RequireJsonValueKind(AJson: TJSONValue; AContext: TSerializationContext;
  const ATargetTypeName: string; const AAllowed: TJsonValueKinds);
var
  LActual: TJsonValueKind;
  LKind: TJsonValueKind;
  LExpected: string;
  LPath: string;
begin
  LActual := JsonValueKindOf(AJson);
  if LActual in AAllowed then
    Exit;

  LExpected := '';
  for LKind := Low(TJsonValueKind) to High(TJsonValueKind) do
    if LKind in AAllowed then
    begin
      if LExpected <> '' then
        LExpected := LExpected + '/';
      LExpected := LExpected + JSON_VALUE_KIND_NAMES[LKind];
    end;

  LPath := AContext.GetPath;
  if LPath = '' then
    LPath := '<root>';
  raise ESerializationTypeMismatchException.Create(
    LPath, ATargetTypeName, LExpected, JSON_VALUE_KIND_NAMES[LActual]);
end;

procedure ValidateScalarJsonValue(AJson: TJSONValue; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext);
var
  LAccepted: TJsonValueKinds;
begin
  if ATypeInfo = nil then
    Exit;
  LAccepted := AcceptedJsonKindsForType(ATypeInfo);
  if LAccepted = [] then
    Exit;
  RequireJsonValueKind(AJson, AContext, string(ATypeInfo.Name), LAccepted);
end;

procedure ValidateContainerJsonValue(AJson: TJSONValue; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; AContainerKind: TJsonValueKind);
begin
  RequireJsonValueKind(AJson, AContext, string(ATypeInfo.Name),
    [AContainerKind, vkNull]);
end;

function GetSerializeAttributeOf(AProp: TRttiProperty): SerializeAttribute;
var
  LAttr: TCustomAttribute;
begin
  Result := nil;
  for LAttr in AProp.GetAttributes do
    if LAttr is SerializeAttribute then
      Exit(SerializeAttribute(LAttr));
end;

function JsonGetPropertyName(AProp: TRttiProperty;
  const AOptions: TSerializationOptions): string;
var
  LAttr: SerializeAttribute;
begin
  LAttr := GetSerializeAttributeOf(AProp);
  if Assigned(LAttr) and (LAttr.Name <> '') then
    Result := LAttr.Name
  else
  begin
    Result := AProp.Name;
    if AOptions.UseCamelCase and (Length(Result) > 0) then
      Result[1] := LowerCase(Result[1])[1];
  end;
end;

function JsonShouldSerializeProp(AProp: TRttiProperty): Boolean;
var
  LAttr: TCustomAttribute;
begin
  Result := AProp.Visibility = mvPublished;
  for LAttr in AProp.GetAttributes do
  begin
    if LAttr is SerializeIgnoreAttribute then
      Exit(False);
    if LAttr is SerializeAttribute then
      Exit(True);
  end;
end;

function JsonValueToJson(const AValue: TValue; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): TJSONValue;
var
  LConverter: ISerializerValueConverter;
  LConverted: TValue;
begin
  if AValue.IsEmpty then
    Exit(TJSONNull.Create);

  LConverter := AContext.FindConverter(AValue.TypeInfo);
  if Assigned(LConverter) then
  begin
    LConverted := LConverter.Serialize(AValue, AContext);
    if LConverted.TypeInfo = TypeInfo(string) then
      Exit(TJSONString.Create(LConverted.AsString))
    else if LConverted.TypeInfo = TypeInfo(Int64) then
      Exit(TJSONNumber.Create(LConverted.AsInt64))
    else if LConverted.TypeInfo = TypeInfo(Double) then
      Exit(TJSONNumber.Create(LConverted.AsExtended));
  end;

  case AValue.Kind of
    tkInteger, tkInt64:
      Result := TJSONNumber.Create(AValue.AsInt64);
    tkFloat:
      if AValue.TypeInfo = TypeInfo(TDateTime) then
        Result := TJSONString.Create(FormatDateTime(AOptions.DateFormat, AValue.AsExtended))
      else
        Result := TJSONNumber.Create(AValue.AsExtended);
    tkString, tkLString, tkWString, tkUString:
      Result := TJSONString.Create(AValue.AsString);
    tkEnumeration:
      if AValue.TypeInfo = TypeInfo(Boolean) then
        Result := TJSONBool.Create(AValue.AsBoolean)
      else if AOptions.EnumAsString then
        Result := TJSONString.Create(GetEnumName(AValue.TypeInfo, AValue.AsOrdinal))
      else
        Result := TJSONNumber.Create(AValue.AsOrdinal);
    tkClass:
      Result := JsonObjectToJson(AValue.AsObject, AContext, AOptions, ARttiContext);
    tkDynArray, tkArray:
      Result := JsonArrayToJson(AValue, AContext, AOptions, ARttiContext);
    tkRecord, tkMRecord:
      // CR-015: recurse into record fields.
      Result := JsonRecordToJson(AValue, AContext, AOptions, ARttiContext);
  else
    Result := TJSONNull.Create;
  end;
end;

function JsonRecordToJson(const AValue: TValue; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): TJSONObject;
var
  LType: TRttiType;
  LField: TRttiField;
begin
  Result := TJSONObject.Create;
  try
    LType := ARttiContext.GetType(AValue.TypeInfo);
    for LField in LType.GetFields do
      Result.AddPair(LField.Name,
        JsonValueToJson(LField.GetValue(AValue.GetReferenceToRawData),
          AContext, AOptions, ARttiContext));
  except
    Result.Free;
    raise;
  end;
end;

function JsonObjectToJson(AObject: TObject; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext;
  AIsRoot: Boolean): TJSONObject;
var
  LType: TRttiType;
  LProp: TRttiProperty;
  LValue: TValue;
  LJsonValue: TJSONValue;
  LName: string;
  LKind: TTypeKind;
begin
  if not Assigned(AObject) then
    Exit(nil);

  AContext.EnterObject(AObject);
  try
    Result := TJSONObject.Create;
    try
      LType := ARttiContext.GetType(AObject.ClassType);
      for LProp in LType.GetProperties do
      begin
        if not JsonShouldSerializeProp(LProp) then
          Continue;

        LName := JsonGetPropertyName(LProp, AOptions);
        AContext.PushPath(LName);
        try
          LValue := LProp.GetValue(AObject);
          LKind := LValue.Kind;
          if LValue.IsEmpty and (not AOptions.IncludeNulls) then
            Continue;
          if (LKind = tkClass) and (LValue.AsObject = nil) and (not AOptions.IncludeNulls) then
            Continue;

          LJsonValue := JsonValueToJson(LValue, AContext, AOptions, ARttiContext);
          Result.AddPair(LName, LJsonValue);
        finally
          AContext.PopPath;
        end;
      end;

      // CR-283: root object producing 0 fields fails loudly instead of silently losing data.
      if AIsRoot and (Result.Count = 0) then
        raise ESerializationException.CreateFmt(
          '%s 序列化结果为空: 未找到任何可序列化属性。请为属性添加 [Serialize] 特性，' +
          '或为类启用 {$M+}/继承 TPersistent。',
          [AObject.ClassName]);
    except
      Result.Free;
      raise;
    end;
  finally
    AContext.LeaveObject(AObject);
  end;
end;

function JsonArrayToJson(const AValue: TValue; AContext: TSerializationContext;
  const AOptions: TSerializationOptions; var ARttiContext: TRttiContext): TJSONArray;
var
  I, LCount: Integer;
begin
  Result := TJSONArray.Create;
  try
    LCount := AValue.GetArrayLength;
    for I := 0 to LCount - 1 do
      Result.AddElement(JsonValueToJson(AValue.GetArrayElement(I), AContext, AOptions, ARttiContext));
  except
    Result.Free;
    raise;
  end;
end;

function JsonDeserializeValue(AJson: TJSONValue; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; var ARttiContext: TRttiContext): TValue;
var
  LConverter: ISerializerValueConverter;
  LDT: TDateTime;
  LOrdinal: Integer;
begin
  if AJson = nil then
    Exit(TValue.Empty);

  LConverter := AContext.FindConverter(ATypeInfo);
  if Assigned(LConverter) then
  begin
    if AJson is TJSONString then
      Exit(LConverter.Deserialize(TValue.From<string>(TJSONString(AJson).Value), ATypeInfo, AContext))
    else if AJson is TJSONNumber then
      Exit(LConverter.Deserialize(TValue.From<Double>(TJSONNumber(AJson).AsDouble), ATypeInfo, AContext));
  end;

  ValidateScalarJsonValue(AJson, ATypeInfo, AContext);
  if AJson is TJSONNull then
    Exit(TValue.Empty);

  case ATypeInfo.Kind of
    tkInteger:
      Result := TValue.From<Integer>(TJSONNumber(AJson).AsInt);
    tkInt64:
      Result := TValue.From<Int64>(TJSONNumber(AJson).AsInt64);
    tkFloat:
      if ATypeInfo = TypeInfo(TDateTime) then
      begin
        if AJson is TJSONString then
        begin
          ParsePersistedDateTime(TJSONString(AJson).Value, LDT);
          Result := TValue.From<TDateTime>(LDT);
        end
        else
          Result := TValue.From<TDateTime>(TJSONNumber(AJson).AsDouble);
      end
      else
        Result := TValue.From<Double>(TJSONNumber(AJson).AsDouble);
    tkString, tkLString, tkWString, tkUString:
      Result := TValue.From<string>(TJSONString(AJson).Value);
    tkRecord, tkMRecord:
      Result := JsonDeserializeRecord(TJSONObject(AJson), ATypeInfo, AContext, ARttiContext);
    tkEnumeration:
      if ATypeInfo = TypeInfo(Boolean) then
        Result := TValue.From<Boolean>((AJson as TJSONBool).AsBoolean)
      else if AJson is TJSONString then
      begin
        LOrdinal := GetEnumValue(ATypeInfo, TJSONString(AJson).Value);
        ValidateEnumOrdinal(ATypeInfo, LOrdinal, TJSONString(AJson).Value);
        Result := TValue.FromOrdinal(ATypeInfo, LOrdinal);
      end
      else
      begin
        LOrdinal := TJSONNumber(AJson).AsInt;
        ValidateEnumOrdinal(ATypeInfo, LOrdinal, AJson.ToJSON);
        Result := TValue.FromOrdinal(ATypeInfo, LOrdinal);
      end;
  else
    Result := TValue.Empty;
  end;
end;

function JsonDeserializeRecord(AJson: TJSONObject; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; var ARttiContext: TRttiContext): TValue;
var
  LType: TRttiType;
  LField: TRttiField;
  LFieldVal: TValue;
  LV: TJSONValue;
  LData, LDataRef: Pointer;
begin
  GetMem(LData, GetTypeData(ATypeInfo).RecSize);
  try
    FillChar(LData^, GetTypeData(ATypeInfo).RecSize, 0);
    TValue.Make(LData, ATypeInfo, Result);
  finally
    FinalizeRecord(LData, ATypeInfo);
    FreeMem(LData);
  end;

  LType := ARttiContext.GetType(ATypeInfo);
  LDataRef := Result.GetReferenceToRawData;
  for LField in LType.GetFields do
  begin
    LV := AJson.FindValue(LField.Name);
    if LV <> nil then
    begin
      AContext.PushPath(LField.Name);
      try
        LFieldVal := JsonDeserializeValue(LV, LField.FieldType.Handle, AContext, ARttiContext);
      finally
        AContext.PopPath;
      end;
      if not LFieldVal.IsEmpty then
        LField.SetValue(LDataRef, LFieldVal);
    end;
  end;
end;

function JsonDeserializeObject(AJson: TJSONObject; AClass: TClass;
  AContext: TSerializationContext; const AOptions: TSerializationOptions;
  var ARttiContext: TRttiContext): TObject;
var
  LType: TRttiType;
  LProp: TRttiProperty;
  LPair: TJSONPair;
  LValue: TValue;
  LName: string;
begin
  if not Assigned(AJson) then
    Exit(nil);

  if not AContext.IsAllowedType(AClass) then
    raise ESerializationException.CreateFmt('Unauthorized type for deserialization: %s', [AClass.ClassName]);

  LType := ARttiContext.GetType(AClass);
  Result := LType.AsInstance.MetaclassType.Create;
  AContext.EnterObject(Result);
  try
    for LProp in LType.GetProperties do
    begin
      if not JsonShouldSerializeProp(LProp) then
        Continue;
      LName := JsonGetPropertyName(LProp, AOptions);
      LPair := AJson.Get(LName);
      if not Assigned(LPair) then
        Continue;

      AContext.PushPath(LName);
      try
        if LProp.PropertyType.TypeKind = tkClass then
        begin
          ValidateContainerJsonValue(LPair.JsonValue, LProp.PropertyType.Handle,
            AContext, vkObject);
          if LPair.JsonValue is TJSONObject then
            LValue := TValue.From<TObject>(JsonDeserializeObject(
              TJSONObject(LPair.JsonValue),
              LProp.PropertyType.AsInstance.MetaclassType,
              AContext, AOptions, ARttiContext))
          else
            LValue := TValue.Empty;
        end
        else if LProp.PropertyType.TypeKind in [tkDynArray, tkArray] then
        begin
          ValidateContainerJsonValue(LPair.JsonValue, LProp.PropertyType.Handle,
            AContext, vkArray);
          if LPair.JsonValue is TJSONArray then
            LValue := JsonDeserializeArray(TJSONArray(LPair.JsonValue),
              LProp.PropertyType.Handle, AContext, ARttiContext)
          else
            LValue := TValue.Empty;
        end
        else
          LValue := JsonDeserializeValue(LPair.JsonValue, LProp.PropertyType.Handle,
            AContext, ARttiContext);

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

function JsonDeserializeArray(AJson: TJSONArray; ATypeInfo: PTypeInfo;
  AContext: TSerializationContext; var ARttiContext: TRttiContext): TValue;
var
  LLen, I: Integer;
  LElementType: PTypeInfo;
  LValues: TArray<TValue>;
begin
  LLen := AJson.Count;
  SetLength(LValues, LLen);
  if (ATypeInfo <> nil) and (ATypeInfo.Kind = tkDynArray) then
    LElementType := GetTypeData(ATypeInfo)^.ElType2^
  else
    LElementType := nil;
  for I := 0 to LLen - 1 do
    LValues[I] := JsonDeserializeValue(AJson.Items[I], LElementType, AContext, ARttiContext);
  Result := TValue.FromArray(ATypeInfo, LValues);
end;

end.

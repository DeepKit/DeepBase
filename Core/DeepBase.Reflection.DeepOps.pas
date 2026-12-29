unit DeepBase.Reflection.DeepOps;

{*******************************************************************************
  DeepBase.Reflection.DeepOps - Non-Generic RTTI Inspection, Diff & Conversion
  Extracted from DeepBase.Reflection to keep generic facade concise.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  System.Rtti,
  System.Generics.Collections,
  DeepBase.Reflection;

function ReflGetBaseTypes(AType: TRttiType): TArray<TRttiType>;
function ReflGetInterfaces(AType: TRttiType): TArray<TRttiInterfaceType>;
function ReflGetPropertyInfo(AInstance: TObject;
  const APropertyName: string): TPropertyInfoEx;
function ReflGetProperties(AClass: TClass;
  AVisibilities: TMemberVisibilities): TArray<TPropertyInfoEx>;
function ReflGetPropertyNames(AClass: TClass): TArray<string>;
procedure ReflCopyProperties(ASource, ATarget: TObject;
  const AExclude: TArray<string>);
function ReflGetFieldInfo(AInstance: TObject;
  const AFieldName: string): TFieldInfoEx;
function ReflGetFields(AClass: TClass;
  AVisibilities: TMemberVisibilities): TArray<TFieldInfoEx>;
function ReflGetMethodInfo(AInstance: TObject;
  const AMethodName: string): TMethodInfoEx;
function ReflGetMethods(AClass: TClass;
  AVisibilities: TMemberVisibilities): TArray<TMethodInfoEx>;
function ReflObjEquals(AObj1, AObj2: TObject;
  const AExclude: TArray<string>): Boolean;
function ReflObjDifferences(AObj1, AObj2: TObject): TArray<string>;
function ReflObjToDictionary(AInstance: TObject): TDictionary<string, TValue>;
procedure ReflObjFromDictionary(AInstance: TObject;
  const AValues: TDictionary<string, TValue>);
function ReflCreateInstance(AClass: TClass;
  const AArgs: array of TValue): TObject;
function ReflValueToString(const AValue: TValue): string;
function ReflValueFromString(const AValue: string; ATargetType: TRttiType): TValue;
function ReflCanConvert(const AValue: TValue; ATargetType: TRttiType): Boolean;
function ReflListGetItemType(AList: TObject): TRttiType;
function ReflListIsList(AType: TRttiType): Boolean;

implementation

function ReflGetBaseTypes(AType: TRttiType): TArray<TRttiType>;
var
  LList: TList<TRttiType>;
  LCurrent: TRttiType;
begin
  LList := TList<TRttiType>.Create;
  try
    LCurrent := AType;
    while LCurrent <> nil do
    begin
      LList.Add(LCurrent);
      if LCurrent is TRttiInstanceType then
        LCurrent := TRttiInstanceType(LCurrent).BaseType
      else
        LCurrent := nil;
    end;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function ReflGetInterfaces(AType: TRttiType): TArray<TRttiInterfaceType>;
var
  LList: TList<TRttiInterfaceType>;
  LIntf: TRttiInterfaceType;
begin
  LList := TList<TRttiInterfaceType>.Create;
  try
    if AType is TRttiInstanceType then
      for LIntf in TRttiInstanceType(AType).GetImplementedInterfaces do
        LList.Add(LIntf);
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function ReflGetPropertyInfo(AInstance: TObject;
  const APropertyName: string): TPropertyInfoEx;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LProp: TRttiProperty;
begin
  LContext := TTypeInfo.Context;
  LType := LContext.GetType(AInstance.ClassType);
  if LType = nil then
    raise EReflectionException.CreateFmt('Type not found for %s', [AInstance.ClassName]);
  LProp := LType.GetProperty(APropertyName);
  if LProp = nil then
    raise EReflectionException.CreateFmt('Property %s not found', [APropertyName]);

  Result.Name := LProp.Name;
  Result.TypeName := LProp.PropertyType.Name;
  Result.TypeKind := LProp.PropertyType.TypeKind;
  if LProp.IsReadable and LProp.IsWritable then Result.Access := paReadWrite
  else if LProp.IsReadable then Result.Access := paRead
  else Result.Access := paWrite;
  Result.Visibility := TMemberVisibility(LProp.Visibility);
  Result.HasDefault := False;
end;

function ReflGetProperties(AClass: TClass;
  AVisibilities: TMemberVisibilities): TArray<TPropertyInfoEx>;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LProp: TRttiProperty;
  LList: TList<TPropertyInfoEx>;
  LInfo: TPropertyInfoEx;
begin
  LList := TList<TPropertyInfoEx>.Create;
  try
    LContext := TTypeInfo.Context;
    LType := LContext.GetType(AClass);
    if LType <> nil then
      for LProp in LType.GetProperties do
        if TMemberVisibility(LProp.Visibility) in AVisibilities then
        begin
          LInfo.Name := LProp.Name;
          LInfo.TypeName := LProp.PropertyType.Name;
          LInfo.TypeKind := LProp.PropertyType.TypeKind;
          if LProp.IsReadable and LProp.IsWritable then LInfo.Access := paReadWrite
          else if LProp.IsReadable then LInfo.Access := paRead
          else LInfo.Access := paWrite;
          LInfo.Visibility := TMemberVisibility(LProp.Visibility);
          LInfo.HasDefault := False;
          LList.Add(LInfo);
        end;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function ReflGetPropertyNames(AClass: TClass): TArray<string>;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LProp: TRttiProperty;
  LList: TList<string>;
begin
  LList := TList<string>.Create;
  try
    LContext := TTypeInfo.Context;
    LType := LContext.GetType(AClass);
    if LType <> nil then
      for LProp in LType.GetProperties do
        LList.Add(LProp.Name);
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

procedure ReflCopyProperties(ASource, ATarget: TObject;
  const AExclude: TArray<string>);
var
  LContext: TRttiContext;
  LSourceType, LTargetType: TRttiType;
  LSourceProp, LTargetProp: TRttiProperty;
  LExcludeSet: TDictionary<string, Boolean>;
  LName: string;
begin
  LExcludeSet := TDictionary<string, Boolean>.Create;
  try
    for LName in AExclude do
      LExcludeSet.AddOrSetValue(LName.ToLower, True);
    LContext := TTypeInfo.Context;
    LSourceType := LContext.GetType(ASource.ClassType);
    LTargetType := LContext.GetType(ATarget.ClassType);
    if (LSourceType = nil) or (LTargetType = nil) then Exit;
    for LSourceProp in LSourceType.GetProperties do
    begin
      if LExcludeSet.ContainsKey(LSourceProp.Name.ToLower) then Continue;
      if not LSourceProp.IsReadable then Continue;
      LTargetProp := LTargetType.GetProperty(LSourceProp.Name);
      if (LTargetProp <> nil) and LTargetProp.IsWritable then
        LTargetProp.SetValue(ATarget, LSourceProp.GetValue(ASource));
    end;
  finally
    LExcludeSet.Free;
  end;
end;

function ReflGetFieldInfo(AInstance: TObject;
  const AFieldName: string): TFieldInfoEx;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LField: TRttiField;
begin
  LContext := TTypeInfo.Context;
  LType := LContext.GetType(AInstance.ClassType);
  if LType = nil then
    raise EReflectionException.CreateFmt('Type not found for %s', [AInstance.ClassName]);
  LField := LType.GetField(AFieldName);
  if LField = nil then
    raise EReflectionException.CreateFmt('Field %s not found', [AFieldName]);
  Result.Name := LField.Name;
  Result.TypeName := LField.FieldType.Name;
  Result.TypeKind := LField.FieldType.TypeKind;
  Result.Offset := LField.Offset;
  Result.Visibility := TMemberVisibility(LField.Visibility);
end;

function ReflGetFields(AClass: TClass;
  AVisibilities: TMemberVisibilities): TArray<TFieldInfoEx>;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LField: TRttiField;
  LList: TList<TFieldInfoEx>;
  LInfo: TFieldInfoEx;
begin
  LList := TList<TFieldInfoEx>.Create;
  try
    LContext := TTypeInfo.Context;
    LType := LContext.GetType(AClass);
    if LType <> nil then
      for LField in LType.GetFields do
        if TMemberVisibility(LField.Visibility) in AVisibilities then
        begin
          LInfo.Name := LField.Name;
          LInfo.TypeName := LField.FieldType.Name;
          LInfo.TypeKind := LField.FieldType.TypeKind;
          LInfo.Offset := LField.Offset;
          LInfo.Visibility := TMemberVisibility(LField.Visibility);
          LList.Add(LInfo);
        end;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function ReflGetMethodInfo(AInstance: TObject;
  const AMethodName: string): TMethodInfoEx;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LMethod: TRttiMethod;
  LParams: TArray<TRttiParameter>;
  I: Integer;
begin
  LContext := TTypeInfo.Context;
  LType := LContext.GetType(AInstance.ClassType);
  if LType = nil then
    raise EReflectionException.CreateFmt('Type not found for %s', [AInstance.ClassName]);
  LMethod := LType.GetMethod(AMethodName);
  if LMethod = nil then
    raise EReflectionException.CreateFmt('Method %s not found', [AMethodName]);

  Result.Name := LMethod.Name;
  Result.IsFunction := LMethod.ReturnType <> nil;
  if Result.IsFunction then Result.ReturnType := LMethod.ReturnType.Name
  else Result.ReturnType := '';
  Result.IsClassMethod := LMethod.IsClassMethod;
  Result.IsStatic := LMethod.IsStatic;
  Result.Visibility := TMemberVisibility(LMethod.Visibility);
  LParams := LMethod.GetParameters;
  Result.ParameterCount := Length(LParams);
  SetLength(Result.Parameters, Result.ParameterCount);
  for I := 0 to High(LParams) do
    Result.Parameters[I] := LParams[I].Name + ': ' + LParams[I].ParamType.Name;
end;

function ReflGetMethods(AClass: TClass;
  AVisibilities: TMemberVisibilities): TArray<TMethodInfoEx>;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LMethod: TRttiMethod;
  LList: TList<TMethodInfoEx>;
  LInfo: TMethodInfoEx;
  LParams: TArray<TRttiParameter>;
  I: Integer;
begin
  LList := TList<TMethodInfoEx>.Create;
  try
    LContext := TTypeInfo.Context;
    LType := LContext.GetType(AClass);
    if LType <> nil then
      for LMethod in LType.GetMethods do
        if TMemberVisibility(LMethod.Visibility) in AVisibilities then
        begin
          LInfo.Name := LMethod.Name;
          LInfo.IsFunction := LMethod.ReturnType <> nil;
          if LInfo.IsFunction then LInfo.ReturnType := LMethod.ReturnType.Name
          else LInfo.ReturnType := '';
          LInfo.IsClassMethod := LMethod.IsClassMethod;
          LInfo.IsStatic := LMethod.IsStatic;
          LInfo.Visibility := TMemberVisibility(LMethod.Visibility);
          LParams := LMethod.GetParameters;
          LInfo.ParameterCount := Length(LParams);
          SetLength(LInfo.Parameters, LInfo.ParameterCount);
          for I := 0 to High(LParams) do
            if LParams[I].ParamType <> nil then
              LInfo.Parameters[I] := LParams[I].Name + ': ' + LParams[I].ParamType.Name
            else
              LInfo.Parameters[I] := LParams[I].Name + ': ?';
          LList.Add(LInfo);
        end;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function ReflObjEquals(AObj1, AObj2: TObject;
  const AExclude: TArray<string>): Boolean;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LProp: TRttiProperty;
  LValue1, LValue2: TValue;
  LExcludeSet: TDictionary<string, Boolean>;
  LName: string;
begin
  if (AObj1 = nil) and (AObj2 = nil) then Exit(True);
  if (AObj1 = nil) or (AObj2 = nil) then Exit(False);
  if AObj1.ClassType <> AObj2.ClassType then Exit(False);

  LExcludeSet := TDictionary<string, Boolean>.Create;
  try
    for LName in AExclude do
      LExcludeSet.AddOrSetValue(LName.ToLower, True);
    LContext := TTypeInfo.Context;
    LType := LContext.GetType(AObj1.ClassType);
    if LType <> nil then
      for LProp in LType.GetProperties do
      begin
        if LExcludeSet.ContainsKey(LProp.Name.ToLower) then Continue;
        if not LProp.IsReadable then Continue;
        LValue1 := LProp.GetValue(AObj1);
        LValue2 := LProp.GetValue(AObj2);
        if LValue1.ToString <> LValue2.ToString then Exit(False);
      end;
    Result := True;
  finally
    LExcludeSet.Free;
  end;
end;

function ReflObjDifferences(AObj1, AObj2: TObject): TArray<string>;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LProp: TRttiProperty;
  LValue1, LValue2: TValue;
  LList: TList<string>;
begin
  LList := TList<string>.Create;
  try
    if (AObj1 = nil) or (AObj2 = nil) then
    begin
      LList.Add('One or both objects are nil');
      Exit(LList.ToArray);
    end;
    LContext := TTypeInfo.Context;
    LType := LContext.GetType(AObj1.ClassType);
    if LType <> nil then
      for LProp in LType.GetProperties do
      begin
        if not LProp.IsReadable then Continue;
        LValue1 := LProp.GetValue(AObj1);
        LValue2 := LProp.GetValue(AObj2);
        if LValue1.ToString <> LValue2.ToString then
          LList.Add(LProp.Name);
      end;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function ReflObjToDictionary(AInstance: TObject): TDictionary<string, TValue>;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LProp: TRttiProperty;
begin
  Result := TDictionary<string, TValue>.Create;
  if AInstance = nil then Exit;
  LContext := TTypeInfo.Context;
  LType := LContext.GetType(AInstance.ClassType);
  if LType <> nil then
    for LProp in LType.GetProperties do
      if LProp.IsReadable then
        Result.Add(LProp.Name, LProp.GetValue(AInstance));
end;

procedure ReflObjFromDictionary(AInstance: TObject;
  const AValues: TDictionary<string, TValue>);
var
  LContext: TRttiContext;
  LType: TRttiType;
  LProp: TRttiProperty;
  LPair: TPair<string, TValue>;
begin
  if AInstance = nil then Exit;
  LContext := TTypeInfo.Context;
  LType := LContext.GetType(AInstance.ClassType);
  if LType <> nil then
    for LPair in AValues do
    begin
      LProp := LType.GetProperty(LPair.Key);
      if (LProp <> nil) and LProp.IsWritable then
        LProp.SetValue(AInstance, LPair.Value);
    end;
end;

function ReflCreateInstance(AClass: TClass;
  const AArgs: array of TValue): TObject;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LMethod: TRttiMethod;
  LParams: TArray<TRttiParameter>;
  LValue: TValue;
begin
  LContext := TTypeInfo.Context;
  LType := LContext.GetType(AClass);
  if LType = nil then
    raise EReflectionException.CreateFmt('Type not found for %s', [AClass.ClassName]);

  for LMethod in LType.GetMethods do
    if LMethod.IsConstructor then
    begin
      LParams := LMethod.GetParameters;
      if Length(LParams) = Length(AArgs) then
      begin
        LValue := LMethod.Invoke(AClass, AArgs);
        Exit(LValue.AsObject);
      end;
    end;

  for LMethod in LType.GetMethods do
    if LMethod.IsConstructor and (Length(LMethod.GetParameters) = 0) then
    begin
      LValue := LMethod.Invoke(AClass, []);
      Exit(LValue.AsObject);
    end;

  raise EReflectionException.CreateFmt('No suitable constructor found for %s', [AClass.ClassName]);
end;

function ReflValueToString(const AValue: TValue): string;
begin
  case AValue.Kind of
    tkUnknown: Result := '';
    tkInteger: Result := IntToStr(AValue.AsInteger);
    tkChar: Result := string(AValue.AsType<AnsiChar>);
    tkEnumeration:
      if AValue.TypeInfo = TypeInfo(Boolean) then
        Result := BoolToStr(AValue.AsBoolean, True)
      else
        Result := System.TypInfo.GetEnumName(AValue.TypeInfo, AValue.AsOrdinal);
    tkFloat: Result := FloatToStr(AValue.AsExtended);
    tkString, tkLString, tkWString, tkUString: Result := AValue.AsString;
    tkClass:
      if AValue.AsObject <> nil then Result := AValue.AsObject.ClassName
      else Result := 'nil';
    tkInt64: Result := IntToStr(AValue.AsInt64);
  else
    Result := AValue.ToString;
  end;
end;

function ReflValueFromString(const AValue: string; ATargetType: TRttiType): TValue;
begin
  if ATargetType = nil then
    raise EReflectionException.Create('Target type is nil');
  case ATargetType.TypeKind of
    tkInteger: Result := StrToIntDef(AValue, 0);
    tkFloat: Result := StrToFloatDef(AValue, 0);
    tkString, tkLString, tkWString, tkUString: Result := AValue;
    tkEnumeration:
      if ATargetType.Handle = TypeInfo(Boolean) then
        Result := StrToBoolDef(AValue, False)
      else
        Result := TValue.FromOrdinal(ATargetType.Handle,
          System.TypInfo.GetEnumValue(ATargetType.Handle, AValue));
    tkInt64: Result := StrToInt64Def(AValue, 0);
  else
    Result := TValue.Empty;
  end;
end;

function ReflCanConvert(const AValue: TValue; ATargetType: TRttiType): Boolean;
begin
  try
    AValue.Cast(ATargetType.Handle);
    Result := True;
  except
    Result := False;
  end;
end;

function ReflListGetItemType(AList: TObject): TRttiType;
var
  LContext: TRttiContext;
  LType: TRttiType;
  LMethod: TRttiMethod;
begin
  Result := nil;
  LContext := TTypeInfo.Context;
  LType := LContext.GetType(AList.ClassType);
  if LType = nil then Exit;
  LMethod := LType.GetMethod('GetItem');
  if (LMethod <> nil) and (LMethod.ReturnType <> nil) then
    Result := LMethod.ReturnType;
end;

function ReflListIsList(AType: TRttiType): Boolean;
begin
  Result := (AType <> nil) and
            (AType.QualifiedName.StartsWith('System.Generics.Collections.TList<') or
             AType.QualifiedName.StartsWith('System.Generics.Collections.TObjectList<'));
end;

end.

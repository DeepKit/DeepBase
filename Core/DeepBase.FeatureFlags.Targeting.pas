unit DeepBase.FeatureFlags.Targeting;

{*******************************************************************************
  DeepBase.FeatureFlags.Targeting - Rule Evaluation, Rollout Hashing & JSON I/O
  Extracted from DeepBase.FeatureFlags to keep manager/API facade concise.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  System.JSON,
  System.IOUtils,
  System.DateUtils,
  System.Hash,
  System.Variants,
  System.RegularExpressions,
  DeepBase.FeatureFlags;

function FFCompareSemVer(const AVersionA, AVersionB: string): Integer;
function FFOperatorToStr(AOp: TTargetOperator): string;
function FFStrToOperator(const AStr: string): TTargetOperator;
function FFStateToStr(AState: TFlagState): string;
function FFStrToState(const AStr: string): TFlagState;
function FFEvaluateRule(const AAttribute: string; AOperator: TTargetOperator;
  const AValue: Variant; const AValues: TArray<string>;
  const AContext: TFlagContext): Boolean;
function FFRuleToJson(const AAttribute: string; AOperator: TTargetOperator;
  const AValue: Variant; const AValues: TArray<string>): TJSONObject;
function FFRuleFromJson(AJSON: TJSONObject): TTargetingRule;
function FFIsScheduleActive(AStartTime, AEndTime: TDateTime;
  ADaysOfWeek: TDaysOfWeekSet; AStartHour, AEndHour: Integer): Boolean;
function FFEvaluateRollout(const AKey: string; APercentage: Integer;
  const AContext: TFlagContext): Boolean;
function FFSelectVariant(const AKey: string;
  AVariants: TObjectList<TFlagVariant>;
  const AContext: TFlagContext): TFlagVariant;
function FFFlagToJson(AFlag: TFeatureFlag): TJSONObject;
function FFFlagFromJson(AJSON: TJSONObject): TFeatureFlag;
function FFLoadFlagsFile(const AFilePath: string): TObjectList<TFeatureFlag>;
procedure FFSaveFlagsFile(const AFilePath: string;
  const AFlags: TObjectList<TFeatureFlag>);
function FFEvaluateFlag(AFlag: TFeatureFlag; const AContext: TFlagContext;
  const AFlagManager: TObject): Boolean;
function FFExportFlagsJson(const AFlags: TObjectDictionary<string, TFeatureFlag>): string;
procedure FFImportFlagsJson(const AJSON: string;
  AFlags: TObjectDictionary<string, TFeatureFlag>);

implementation

function FFCompareSemVer(const AVersionA, AVersionB: string): Integer;

  procedure ParseSemVer(const AVersion: string; var AMajor, AMinor, APatch: Integer; var AValid: Boolean);
  var
    LParts: TArray<string>;
  begin
    AValid := False;
    LParts := AVersion.Split(['.']);
    if Length(LParts) <> 3 then Exit;
    try
      AMajor := StrToInt(LParts[0]);
      AMinor := StrToInt(LParts[1]);
      APatch := StrToInt(LParts[2]);
      AValid := True;
    except
      on EConvertError do Exit;
    end;
  end;

var
  LMajA, LMinA, LPatA, LMajB, LMinB, LPatB: Integer;
  LValidA, LValidB: Boolean;
begin
  ParseSemVer(AVersionA, LMajA, LMinA, LPatA, LValidA);
  ParseSemVer(AVersionB, LMajB, LMinB, LPatB, LValidB);
  if (not LValidA) or (not LValidB) then Exit(0);
  if LMajA <> LMajB then begin if LMajA > LMajB then Exit(1) else Exit(-1); end;
  if LMinA <> LMinB then begin if LMinA > LMinB then Exit(1) else Exit(-1); end;
  if LPatA <> LPatB then begin if LPatA > LPatB then Exit(1) else Exit(-1); end;
  Result := 0;
end;

function FFOperatorToStr(AOp: TTargetOperator): string;
begin
  case AOp of
    toEquals: Result := 'equals';
    toNotEquals: Result := 'notEquals';
    toContains: Result := 'contains';
    toNotContains: Result := 'notContains';
    toStartsWith: Result := 'startsWith';
    toEndsWith: Result := 'endsWith';
    toIn: Result := 'in';
    toNotIn: Result := 'notIn';
    toGreaterThan: Result := 'gt';
    toLessThan: Result := 'lt';
    toGreaterOrEqual: Result := 'gte';
    toLessOrEqual: Result := 'lte';
    toRegex: Result := 'regex';
    toSemVerGT: Result := 'semverGt';
    toSemVerLT: Result := 'semverLt';
    toSemVerEQ: Result := 'semverEq';
  else
    Result := 'equals';
  end;
end;

function FFStrToOperator(const AStr: string): TTargetOperator;
begin
  if AStr = 'equals' then Result := toEquals
  else if AStr = 'notEquals' then Result := toNotEquals
  else if AStr = 'contains' then Result := toContains
  else if AStr = 'notContains' then Result := toNotContains
  else if AStr = 'startsWith' then Result := toStartsWith
  else if AStr = 'endsWith' then Result := toEndsWith
  else if AStr = 'in' then Result := toIn
  else if AStr = 'notIn' then Result := toNotIn
  else if AStr = 'gt' then Result := toGreaterThan
  else if AStr = 'lt' then Result := toLessThan
  else if AStr = 'gte' then Result := toGreaterOrEqual
  else if AStr = 'lte' then Result := toLessOrEqual
  else if AStr = 'regex' then Result := toRegex
  else if AStr = 'semverGt' then Result := toSemVerGT
  else if AStr = 'semverLt' then Result := toSemVerLT
  else if AStr = 'semverEq' then Result := toSemVerEQ
  else Result := toEquals;
end;

function FFStateToStr(AState: TFlagState): string;
begin
  case AState of
    fsDisabled: Result := 'disabled';
    fsEnabled: Result := 'enabled';
    fsRollout: Result := 'rollout';
    fsTargeted: Result := 'targeted';
    fsScheduled: Result := 'scheduled';
    fsVariant: Result := 'variant';
  else
    Result := 'disabled';
  end;
end;

function FFStrToState(const AStr: string): TFlagState;
begin
  if AStr = 'enabled' then Result := fsEnabled
  else if AStr = 'rollout' then Result := fsRollout
  else if AStr = 'targeted' then Result := fsTargeted
  else if AStr = 'scheduled' then Result := fsScheduled
  else if AStr = 'variant' then Result := fsVariant
  else Result := fsDisabled;
end;

function FFEvaluateRule(const AAttribute: string; AOperator: TTargetOperator;
  const AValue: Variant; const AValues: TArray<string>;
  const AContext: TFlagContext): Boolean;
var
  LAttrValue: Variant;
  LStrValue, LAttrStr: string;
  I, LCompare: Integer;
begin
  Result := False;
  if not AContext.HasAttribute(AAttribute) then Exit;

  LAttrValue := AContext.GetAttribute(AAttribute);
  LAttrStr := VarToStr(LAttrValue);
  LStrValue := VarToStr(AValue);

  case AOperator of
    toEquals: Result := LAttrStr = LStrValue;
    toNotEquals: Result := LAttrStr <> LStrValue;
    toContains: Result := Pos(LStrValue, LAttrStr) > 0;
    toNotContains: Result := Pos(LStrValue, LAttrStr) = 0;
    toStartsWith: Result := Copy(LAttrStr, 1, Length(LStrValue)) = LStrValue;
    toEndsWith:
      if Length(LStrValue) > Length(LAttrStr) then
        Result := False
      else
        Result := Copy(LAttrStr, Length(LAttrStr) - Length(LStrValue) + 1, Length(LStrValue)) = LStrValue;
    toIn:
      for I := 0 to High(AValues) do
        if LAttrStr = AValues[I] then Exit(True);
    toNotIn:
      begin
        Result := True;
        for I := 0 to High(AValues) do
          if LAttrStr = AValues[I] then Exit(False);
      end;
    toGreaterThan:
      if VarIsNumeric(LAttrValue) and VarIsNumeric(AValue) then
        Result := Double(LAttrValue) > Double(AValue)
      else
        Result := LAttrStr > LStrValue;
    toLessThan:
      if VarIsNumeric(LAttrValue) and VarIsNumeric(AValue) then
        Result := Double(LAttrValue) < Double(AValue)
      else
        Result := LAttrStr < LStrValue;
    toGreaterOrEqual:
      if VarIsNumeric(LAttrValue) and VarIsNumeric(AValue) then
        Result := Double(LAttrValue) >= Double(AValue)
      else
        Result := LAttrStr >= LStrValue;
    toLessOrEqual:
      if VarIsNumeric(LAttrValue) and VarIsNumeric(AValue) then
        Result := Double(LAttrValue) <= Double(AValue)
      else
        Result := LAttrStr <= LStrValue;
    toRegex:
      try
        Result := TRegEx.IsMatch(LAttrStr, LStrValue);
      except
        Result := False;
      end;
    toSemVerGT, toSemVerLT, toSemVerEQ:
      begin
        LCompare := FFCompareSemVer(LAttrStr, LStrValue);
        case AOperator of
          toSemVerGT: Result := LCompare > 0;
          toSemVerLT: Result := LCompare < 0;
          toSemVerEQ: Result := LCompare = 0;
        end;
      end;
  end;
end;

function FFRuleToJson(const AAttribute: string; AOperator: TTargetOperator;
  const AValue: Variant; const AValues: TArray<string>): TJSONObject;
var
  LValues: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('attribute', AAttribute);
  Result.AddPair('operator', FFOperatorToStr(AOperator));
  if Length(AValues) > 0 then
  begin
    LValues := TJSONArray.Create;
    for I := 0 to High(AValues) do
      LValues.Add(AValues[I]);
    Result.AddPair('values', LValues);
  end
  else
    Result.AddPair('value', VarToStr(AValue));
end;

function FFRuleFromJson(AJSON: TJSONObject): TTargetingRule;
var
  LOperator: TTargetOperator;
  LValues: TJSONArray;
  LValueStrings: TArray<string>;
  I: Integer;
begin
  LOperator := FFStrToOperator(AJSON.GetValue<string>('operator', 'equals'));
  if AJSON.TryGetValue<TJSONArray>('values', LValues) then
  begin
    SetLength(LValueStrings, LValues.Count);
    for I := 0 to LValues.Count - 1 do
      LValueStrings[I] := LValues.Items[I].Value;
    Result := TTargetingRule.Create(
      AJSON.GetValue<string>('attribute', ''), LOperator, LValueStrings);
  end
  else
    Result := TTargetingRule.Create(
      AJSON.GetValue<string>('attribute', ''), LOperator,
      AJSON.GetValue<string>('value', ''));
end;

function FFIsScheduleActive(AStartTime, AEndTime: TDateTime;
  ADaysOfWeek: TDaysOfWeekSet; AStartHour, AEndHour: Integer): Boolean;
var
  LNow: TDateTime;
  LDayOfWeek, LHour: Integer;
begin
  LNow := Now;
  if (AStartTime > 0) and (LNow < AStartTime) then Exit(False);
  if (AEndTime > 0) and (LNow > AEndTime) then Exit(False);
  LDayOfWeek := DayOfTheWeek(LNow) mod 7;
  if not (LDayOfWeek in ADaysOfWeek) then Exit(False);
  LHour := HourOf(LNow);
  if (AStartHour <> 0) or (AEndHour <> 24) then
    if (LHour < AStartHour) or (LHour >= AEndHour) then Exit(False);
  Result := True;
end;

function FFEvaluateRollout(const AKey: string; APercentage: Integer;
  const AContext: TFlagContext): Boolean;
var
  LHash: Int64;
  LKey: string;
begin
  if AContext.UserId <> '' then
    LKey := AKey + ':' + AContext.UserId
  else
    LKey := AKey;
  LHash := THashBobJenkins.GetHashValue(LKey);
  if LHash < 0 then
    Inc(LHash, Int64(High(Cardinal)) + 1);
  Result := Integer(LHash mod Int64(100)) < APercentage;
end;

function FFSelectVariant(const AKey: string;
  AVariants: TObjectList<TFlagVariant>;
  const AContext: TFlagContext): TFlagVariant;
var
  LTotalWeight, LBucket, LRunning: Integer;
  LHash: Int64;
  LKey: string;
  LVariant: TFlagVariant;
begin
  Result := nil;
  if AVariants.Count = 0 then Exit;
  LTotalWeight := 0;
  for LVariant in AVariants do
    Inc(LTotalWeight, LVariant.Weight);
  if LTotalWeight = 0 then Exit(AVariants[0]);

  if AContext.UserId <> '' then
    LKey := AKey + ':variant:' + AContext.UserId
  else
    LKey := AKey + ':variant';
  LHash := THashBobJenkins.GetHashValue(LKey);
  if LHash < 0 then
    Inc(LHash, Int64(High(Cardinal)) + 1);
  LBucket := Integer(LHash mod Int64(LTotalWeight));

  LRunning := 0;
  for LVariant in AVariants do
  begin
    Inc(LRunning, LVariant.Weight);
    if LBucket < LRunning then Exit(LVariant);
  end;
  Result := AVariants[AVariants.Count - 1];
end;

function FFFlagToJson(AFlag: TFeatureFlag): TJSONObject;
var
  LRules, LVariants, LDeps, LTags: TJSONArray;
  LRule: TTargetingRule;
  LVariant: TFlagVariant;
  LVarObj, LSchedule, LMetadata: TJSONObject;
  LPair: TPair<string, string>;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('key', AFlag.Key);
  Result.AddPair('name', AFlag.Name);
  Result.AddPair('description', AFlag.Description);
  Result.AddPair('defaultValue', TJSONBool.Create(AFlag.DefaultValue));
  Result.AddPair('rolloutPercentage', TJSONNumber.Create(AFlag.RolloutPercentage));
  Result.AddPair('state', FFStateToStr(AFlag.State));

  LRules := TJSONArray.Create;
  for LRule in AFlag.TargetingRules do
    LRules.AddElement(LRule.ToJSON);
  Result.AddPair('rules', LRules);

  LVariants := TJSONArray.Create;
  for LVariant in AFlag.Variants do
  begin
    LVarObj := TJSONObject.Create;
    LVarObj.AddPair('name', LVariant.Name);
    LVarObj.AddPair('weight', TJSONNumber.Create(LVariant.Weight));
    LVarObj.AddPair('value', VarToStr(LVariant.Value));
    LVariants.AddElement(LVarObj);
  end;
  Result.AddPair('variants', LVariants);

  if Assigned(AFlag.Schedule) then
  begin
    LSchedule := TJSONObject.Create;
    if AFlag.Schedule.StartTime > 0 then
      LSchedule.AddPair('startTime', DateToISO8601(AFlag.Schedule.StartTime, False));
    if AFlag.Schedule.EndTime > 0 then
      LSchedule.AddPair('endTime', DateToISO8601(AFlag.Schedule.EndTime, False));
    Result.AddPair('schedule', LSchedule);
  end;

  LDeps := TJSONArray.Create;
  for I := 0 to High(AFlag.Dependencies) do
    LDeps.Add(AFlag.Dependencies[I]);
  Result.AddPair('dependencies', LDeps);

  LTags := TJSONArray.Create;
  for I := 0 to High(AFlag.Tags) do
    LTags.Add(AFlag.Tags[I]);
  Result.AddPair('tags', LTags);

  LMetadata := TJSONObject.Create;
  for LPair in AFlag.Metadata do
    LMetadata.AddPair(LPair.Key, LPair.Value);
  Result.AddPair('metadata', LMetadata);

  Result.AddPair('version', TJSONNumber.Create(AFlag.Version));
  Result.AddPair('createdAt', DateToISO8601(AFlag.CreatedAt, False));
  Result.AddPair('updatedAt', DateToISO8601(AFlag.UpdatedAt, False));
end;

function FFFlagFromJson(AJSON: TJSONObject): TFeatureFlag;
var
  LRules, LVariants, LDeps, LTags: TJSONArray;
  LVarObj, LSchedule, LMetadata: TJSONObject;
  LVariant: TFlagVariant;
  LStrArr: TArray<string>;
  LPair: TJSONPair;
  I: Integer;
begin
  Result := TFeatureFlag.Create(AJSON.GetValue<string>('key', ''));
  try
    Result.Name := AJSON.GetValue<string>('name', '');
    Result.Description := AJSON.GetValue<string>('description', '');
    Result.DefaultValue := AJSON.GetValue<Boolean>('defaultValue', False);
    Result.RolloutPercentage := AJSON.GetValue<Integer>('rolloutPercentage', 0);
    Result.State := FFStrToState(AJSON.GetValue<string>('state', 'disabled'));

    if AJSON.TryGetValue<TJSONArray>('rules', LRules) then
      for I := 0 to LRules.Count - 1 do
        Result.TargetingRules.Add(TTargetingRule.FromJSON(LRules.Items[I] as TJSONObject));

    if AJSON.TryGetValue<TJSONArray>('variants', LVariants) then
      for I := 0 to LVariants.Count - 1 do
      begin
        LVarObj := LVariants.Items[I] as TJSONObject;
        LVariant := TFlagVariant.Create(
          LVarObj.GetValue<string>('name', ''),
          LVarObj.GetValue<Integer>('weight', 1));
        LVariant.Value := LVarObj.GetValue<string>('value', '');
        Result.Variants.Add(LVariant);
      end;

    if AJSON.TryGetValue<TJSONObject>('schedule', LSchedule) then
    begin
      Result.Schedule := TFlagSchedule.Create;
      Result.Schedule.StartTime := ISO8601ToDate(LSchedule.GetValue<string>('startTime', ''), False);
      Result.Schedule.EndTime := ISO8601ToDate(LSchedule.GetValue<string>('endTime', ''), False);
    end;

    if AJSON.TryGetValue<TJSONArray>('dependencies', LDeps) then
    begin
      SetLength(LStrArr, LDeps.Count);
      for I := 0 to LDeps.Count - 1 do
        LStrArr[I] := LDeps.Items[I].Value;
      Result.Dependencies := LStrArr;
    end;

    if AJSON.TryGetValue<TJSONArray>('tags', LTags) then
    begin
      SetLength(LStrArr, LTags.Count);
      for I := 0 to LTags.Count - 1 do
        LStrArr[I] := LTags.Items[I].Value;
      Result.Tags := LStrArr;
    end;

    if AJSON.TryGetValue<TJSONObject>('metadata', LMetadata) then
      for LPair in LMetadata do
        Result.Metadata.AddOrSetValue(LPair.JsonString.Value, LPair.JsonValue.Value);
  except
    Result.Free;
    raise;
  end;
end;

function FFLoadFlagsFile(const AFilePath: string): TObjectList<TFeatureFlag>;
var
  LJSON: TJSONObject;
  LFlags: TJSONArray;
  LContent: string;
  I: Integer;
begin
  Result := TObjectList<TFeatureFlag>.Create(True);
  if not TFile.Exists(AFilePath) then Exit;
  LContent := TFile.ReadAllText(AFilePath, TEncoding.UTF8);
  LJSON := TJSONObject.ParseJSONValue(LContent) as TJSONObject;
  if not Assigned(LJSON) then Exit;
  try
    if LJSON.TryGetValue<TJSONArray>('flags', LFlags) then
      for I := 0 to LFlags.Count - 1 do
        Result.Add(TFeatureFlag.FromJSON(LFlags.Items[I] as TJSONObject));
  finally
    LJSON.Free;
  end;
end;

procedure FFSaveFlagsFile(const AFilePath: string;
  const AFlags: TObjectList<TFeatureFlag>);
var
  LJSON: TJSONObject;
  LFlagsArray: TJSONArray;
  LFlag: TFeatureFlag;
begin
  LJSON := TJSONObject.Create;
  try
    LFlagsArray := TJSONArray.Create;
    for LFlag in AFlags do
      LFlagsArray.AddElement(LFlag.ToJSON);
    LJSON.AddPair('flags', LFlagsArray);
    LJSON.AddPair('version', '1.0');
    LJSON.AddPair('savedAt', DateToISO8601(Now, False));
    TFile.WriteAllText(AFilePath, LJSON.Format(2), TEncoding.UTF8);
  finally
    LJSON.Free;
  end;
end;

function FFEvaluateFlag(AFlag: TFeatureFlag; const AContext: TFlagContext;
  const AFlagManager: TObject): Boolean;
var
  LManager: TFeatureFlagManager;
  LDep: string;
  LRule: TTargetingRule;
begin
  if (Length(AFlag.Dependencies) > 0) and Assigned(AFlagManager) and
     (AFlagManager is TFeatureFlagManager) then
  begin
    LManager := TFeatureFlagManager(AFlagManager);
    for LDep in AFlag.Dependencies do
      if not LManager.IsEnabled(LDep, AContext) then
        Exit(False);
  end;

  case AFlag.State of
    fsDisabled: Result := False;
    fsEnabled: Result := True;
    fsRollout: Result := FFEvaluateRollout(AFlag.Key, AFlag.RolloutPercentage, AContext);
    fsTargeted:
      begin
        if AFlag.TargetingRules.Count = 0 then Exit(AFlag.DefaultValue);
        for LRule in AFlag.TargetingRules do
          if not LRule.Evaluate(AContext) then Exit(False);
        Result := True;
      end;
    fsScheduled:
      if Assigned(AFlag.Schedule) and (not AFlag.Schedule.IsActive) then
        Result := False
      else if AFlag.TargetingRules.Count > 0 then
      begin
        for LRule in AFlag.TargetingRules do
          if not LRule.Evaluate(AContext) then Exit(False);
        Result := True;
      end
      else
        Result := AFlag.DefaultValue;
    fsVariant:
      if AFlag.TargetingRules.Count > 0 then
      begin
        for LRule in AFlag.TargetingRules do
          if not LRule.Evaluate(AContext) then Exit(False);
        Result := True;
      end
      else
        Result := AFlag.DefaultValue;
  else
    Result := AFlag.DefaultValue;
  end;
end;

function FFExportFlagsJson(const AFlags: TObjectDictionary<string, TFeatureFlag>): string;
var
  LJSONObj: TJSONObject;
  LFlags: TJSONArray;
  LPair: TPair<string, TFeatureFlag>;
begin
  LJSONObj := TJSONObject.Create;
  try
    LFlags := TJSONArray.Create;
    for LPair in AFlags do
      LFlags.AddElement(LPair.Value.ToJSON);
    LJSONObj.AddPair('flags', LFlags);
    LJSONObj.AddPair('exportedAt', DateToISO8601(Now, False));
    Result := LJSONObj.Format(2);
  finally
    LJSONObj.Free;
  end;
end;

procedure FFImportFlagsJson(const AJSON: string;
  AFlags: TObjectDictionary<string, TFeatureFlag>);
var
  LJSONObj: TJSONObject;
  LFlags: TJSONArray;
  I: Integer;
  LFlag: TFeatureFlag;
begin
  LJSONObj := TJSONObject.ParseJSONValue(AJSON) as TJSONObject;
  if not Assigned(LJSONObj) then
    raise EFeatureFlagException.Create('Invalid JSON');
  try
    if LJSONObj.TryGetValue<TJSONArray>('flags', LFlags) then
      for I := 0 to LFlags.Count - 1 do
      begin
        LFlag := TFeatureFlag.FromJSON(LFlags.Items[I] as TJSONObject);
        AFlags.AddOrSetValue(LFlag.Key, LFlag);
      end;
  finally
    LJSONObj.Free;
  end;
end;

end.

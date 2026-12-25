{ ============================================================================
  DeepBase.FeatureMastery - Feature-Scoped Mastery Persistence Engine

  Description: Manages per-FeatureID proficiency progression (L0..L3), DB1
               (ConfigDB) persistence via IDeepBaseConfig / DeepBase.Config,
               annoyance-decay dismissal, context-aware explore suggestions,
               and plain-language keyword search.
  Thread Safety: Thread-safe via internal TCriticalSection.
  ============================================================================ }

unit DeepBase.FeatureMastery;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.DateUtils,
  System.Math,
  System.SyncObjs,
  System.Generics.Collections,
  System.Generics.Defaults,
  DeepBase.Interfaces,
  DeepBase.FeatureMastery.Types;

type
  /// <summary>
  /// Persistent store for feature-level mastery states backed by DB1 (ConfigDB).
  /// </summary>
  TFeatureMasteryStore = class
  private
    FConfig: IDeepBaseConfig;
    FMemoryStore: TDictionary<string, string>;
    FEphemeralMode: Boolean;
    FLock: TCriticalSection;
    FDescriptors: TDictionary<string, TFeatureMasteryDescriptor>;
    FRecords: TDictionary<string, TFeatureMasteryRecord>;

    function NormalizeId(const AFeatureID: string): string;
    function ConfigKeyFor(const AFeatureID: string): string;
    function ReadConfigValue(const AKey, ADefault: string): string;
    procedure WriteConfigValue(const AKey, AValue: string);
    procedure DeleteConfigValue(const AKey: string);
    function ConfigKeyExists(const AKey: string): Boolean;
    function NowUtcIso: string;

    function SerializeRecord(const ARec: TFeatureMasteryRecord): string;
    function TryDeserializeRecord(const AFeatureID, AJson: string;
      out ARec: TFeatureMasteryRecord): Boolean;
    function LoadOrCreateRecordLocked(const AFeatureID: string): TFeatureMasteryRecord;
    procedure SaveRecordLocked(const ARec: TFeatureMasteryRecord);
    function NormalizeDescriptor(const ADesc: TFeatureMasteryDescriptor): TFeatureMasteryDescriptor;
    function ComputeSearchScore(const ADesc: TFeatureMasteryDescriptor;
      const AQueryLower: string; const ATokens: TArray<string>): Integer;
  public
    constructor Create(const AConfig: IDeepBaseConfig = nil);
    destructor Destroy; override;

    procedure RegisterFeature(const ADesc: TFeatureMasteryDescriptor);
    function TryGetDescriptor(const AFeatureID: string;
      out ADesc: TFeatureMasteryDescriptor): Boolean;
    function GetAllDescriptors: TArray<TFeatureMasteryDescriptor>;

    function GetLevel(const AFeatureID: string): TFeatureMasteryLevel;
    function GetRecord(const AFeatureID: string): TFeatureMasteryRecord;
    procedure MarkGuideCompleted(const AFeatureID: string);
    procedure RecordUse(const AFeatureID: string);
    procedure SetPromptDismissed(const AFeatureID: string; ADismissed: Boolean);
    procedure ResetFeature(const AFeatureID: string);

    function GetNextExploreRecommendation(const AContextTags: TArray<string>): string;
    function SearchFeatures(const AQuery: string): TArray<string>;
    property EphemeralMode: Boolean read FEphemeralMode write FEphemeralMode;
  end;

implementation

function IsSubsequenceMatch(const AText, APattern: string): Boolean;
var
  TI, PI, TLen, PLen: Integer;
begin
  if APattern = '' then
    Exit(True);
  TI := 1;
  PI := 1;
  TLen := Length(AText);
  PLen := Length(APattern);
  while (TI <= TLen) and (PI <= PLen) do
  begin
    if AText[TI] = APattern[PI] then
      Inc(PI);
    Inc(TI);
  end;
  Result := PI > PLen;
end;

{ TFeatureMasteryStore }

constructor TFeatureMasteryStore.Create(const AConfig: IDeepBaseConfig);
begin
  inherited Create;
  FConfig := AConfig;
  FMemoryStore := TDictionary<string, string>.Create;
  FEphemeralMode := False;
  FLock := TCriticalSection.Create;
  FDescriptors := TDictionary<string, TFeatureMasteryDescriptor>.Create;
  FRecords := TDictionary<string, TFeatureMasteryRecord>.Create;
end;

destructor TFeatureMasteryStore.Destroy;
begin
  FRecords.Free;
  FDescriptors.Free;
  FMemoryStore.Free;
  FLock.Free;
  inherited Destroy;
end;

function TFeatureMasteryStore.NormalizeId(const AFeatureID: string): string;
begin
  Result := Trim(AFeatureID);
  if Result = '' then
    raise EFeatureMasteryException.Create('FeatureID cannot be empty');
end;

function TFeatureMasteryStore.ConfigKeyFor(const AFeatureID: string): string;
begin
  Result := C_FEATURE_MASTERY_KEY_PREFIX + Trim(AFeatureID);
end;

function TFeatureMasteryStore.ReadConfigValue(const AKey, ADefault: string): string;
begin
  if FEphemeralMode then
    Exit(ADefault);
  if Assigned(FConfig) then
    Result := FConfig.GetConfig(AKey, ADefault)
  else if not FMemoryStore.TryGetValue(AKey, Result) then
    Result := ADefault;
end;

procedure TFeatureMasteryStore.WriteConfigValue(const AKey, AValue: string);
begin
  if FEphemeralMode then
    Exit;
  if Assigned(FConfig) then
    FConfig.SetConfig(AKey, AValue, C_FEATURE_MASTERY_CONFIG_CATEGORY)
  else
    FMemoryStore.AddOrSetValue(AKey, AValue);
end;

procedure TFeatureMasteryStore.DeleteConfigValue(const AKey: string);
begin
  if FEphemeralMode then
    Exit;
  if Assigned(FConfig) then
    FConfig.DeleteConfig(AKey)
  else
    FMemoryStore.Remove(AKey);
end;

function TFeatureMasteryStore.ConfigKeyExists(const AKey: string): Boolean;
begin
  if FEphemeralMode then
    Exit(False);
  if Assigned(FConfig) then
    Result := FConfig.ConfigExists(AKey)
  else
    Result := FMemoryStore.ContainsKey(AKey);
end;

function TFeatureMasteryStore.NowUtcIso: string;
begin
  Result := DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True);
end;

function TFeatureMasteryStore.NormalizeDescriptor(
  const ADesc: TFeatureMasteryDescriptor): TFeatureMasteryDescriptor;
begin
  Result := ADesc;
  Result.FeatureID := NormalizeId(ADesc.FeatureID);
  Result.DisplayName := Trim(ADesc.DisplayName);
  if Result.DisplayName = '' then
    Result.DisplayName := Result.FeatureID;
  Result.Keywords := Copy(ADesc.Keywords);
  Result.ContextTags := Copy(ADesc.ContextTags);
  if Result.PromoteToProficientAt <= 0 then
    Result.PromoteToProficientAt := C_FEATURE_MASTERY_DEFAULT_PROFICIENT_AT;
  if Result.PromoteToExpertAt < Result.PromoteToProficientAt then
    Result.PromoteToExpertAt := Max(Result.PromoteToProficientAt,
      C_FEATURE_MASTERY_DEFAULT_EXPERT_AT);
end;

function TFeatureMasteryStore.SerializeRecord(const ARec: TFeatureMasteryRecord): string;
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('feature_id', ARec.FeatureID);
    Obj.AddPair('level', TJSONNumber.Create(FeatureMasteryLevelToInt(ARec.Level)));
    Obj.AddPair('use_count', TJSONNumber.Create(ARec.UseCount));
    Obj.AddPair('guide_completed_count', TJSONNumber.Create(ARec.GuideCompletedCount));
    Obj.AddPair('prompt_dismissed', TJSONBool.Create(ARec.PromptDismissed));
    Obj.AddPair('last_used_utc', ARec.LastUsedUtc);
    Obj.AddPair('explore_priority', TJSONNumber.Create(ARec.ExplorePriority));
    Result := Obj.ToJSON;
  finally
    Obj.Free;
  end;
end;

function TFeatureMasteryStore.TryDeserializeRecord(const AFeatureID, AJson: string;
  out ARec: TFeatureMasteryRecord): Boolean;
var
  Val: TJSONValue;
  Obj: TJSONObject;
  IntVal: Integer;
  BoolVal: Boolean;
  StrVal: string;
begin
  Result := False;
  if Trim(AJson) = '' then
    Exit;

  Val := TJSONObject.ParseJSONValue(AJson);
  if not (Val is TJSONObject) then
  begin
    Val.Free;
    Exit;
  end;

  Obj := TJSONObject(Val);
  try
    ARec := TFeatureMasteryRecord.CreateDefault(AFeatureID);
    if Obj.TryGetValue<string>('feature_id', StrVal) and (Trim(StrVal) <> '') then
      ARec.FeatureID := Trim(StrVal);
    if Obj.TryGetValue<Integer>('level', IntVal) then
      ARec.Level := IntToFeatureMasteryLevel(IntVal);
    if Obj.TryGetValue<Integer>('use_count', IntVal) then
      ARec.UseCount := Max(0, IntVal);
    if Obj.TryGetValue<Integer>('guide_completed_count', IntVal) then
      ARec.GuideCompletedCount := Max(0, IntVal);
    if Obj.TryGetValue<Boolean>('prompt_dismissed', BoolVal) then
      ARec.PromptDismissed := BoolVal;
    if Obj.TryGetValue<string>('last_used_utc', StrVal) then
      ARec.LastUsedUtc := StrVal;
    if Obj.TryGetValue<Integer>('explore_priority', IntVal) then
      ARec.ExplorePriority := IntVal;
    Result := True;
  finally
    Obj.Free;
  end;
end;

function TFeatureMasteryStore.LoadOrCreateRecordLocked(
  const AFeatureID: string): TFeatureMasteryRecord;
var
  CleanId, RawJson, Key: string;
  Desc: TFeatureMasteryDescriptor;
  DefaultWeight: Integer;
begin
  CleanId := NormalizeId(AFeatureID);
  if FRecords.TryGetValue(CleanId, Result) then
    Exit;

  DefaultWeight := C_FEATURE_MASTERY_DEFAULT_EXPLORE_WEIGHT;
  if FDescriptors.TryGetValue(CleanId, Desc) then
    DefaultWeight := Desc.ExploreWeight;

  Key := ConfigKeyFor(CleanId);
  if ConfigKeyExists(Key) then
  begin
    RawJson := ReadConfigValue(Key, '');
    if TryDeserializeRecord(CleanId, RawJson, Result) then
    begin
      if FDescriptors.TryGetValue(CleanId, Desc) and (Result.ExplorePriority = 0) and
         (Desc.ExploreWeight <> 0) then
        Result.ExplorePriority := Desc.ExploreWeight;
      FRecords.AddOrSetValue(CleanId, Result);
      Exit;
    end;
  end;

  Result := TFeatureMasteryRecord.CreateDefault(CleanId, DefaultWeight);
  FRecords.AddOrSetValue(CleanId, Result);
end;

procedure TFeatureMasteryStore.SaveRecordLocked(const ARec: TFeatureMasteryRecord);
begin
  FRecords.AddOrSetValue(ARec.FeatureID, ARec);
  WriteConfigValue(ConfigKeyFor(ARec.FeatureID), SerializeRecord(ARec));
end;

procedure TFeatureMasteryStore.RegisterFeature(const ADesc: TFeatureMasteryDescriptor);
var
  CleanDesc: TFeatureMasteryDescriptor;
  Rec: TFeatureMasteryRecord;
begin
  CleanDesc := NormalizeDescriptor(ADesc);
  FLock.Enter;
  try
    FDescriptors.AddOrSetValue(CleanDesc.FeatureID, CleanDesc);
    Rec := LoadOrCreateRecordLocked(CleanDesc.FeatureID);
    Rec.ExplorePriority := CleanDesc.ExploreWeight;
    FRecords.AddOrSetValue(CleanDesc.FeatureID, Rec);
  finally
    FLock.Leave;
  end;
end;

function TFeatureMasteryStore.TryGetDescriptor(const AFeatureID: string;
  out ADesc: TFeatureMasteryDescriptor): Boolean;
begin
  FLock.Enter;
  try
    Result := FDescriptors.TryGetValue(Trim(AFeatureID), ADesc);
  finally
    FLock.Leave;
  end;
end;

function TFeatureMasteryStore.GetAllDescriptors: TArray<TFeatureMasteryDescriptor>;
var
  List: TList<TFeatureMasteryDescriptor>;
  Pair: TPair<string, TFeatureMasteryDescriptor>;
begin
  List := TList<TFeatureMasteryDescriptor>.Create;
  try
    FLock.Enter;
    try
      for Pair in FDescriptors do
        List.Add(Pair.Value);
    finally
      FLock.Leave;
    end;
    List.Sort(TComparer<TFeatureMasteryDescriptor>.Construct(
      function(const A, B: TFeatureMasteryDescriptor): Integer
      begin
        Result := CompareText(A.FeatureID, B.FeatureID);
      end));
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TFeatureMasteryStore.GetLevel(const AFeatureID: string): TFeatureMasteryLevel;
begin
  Result := GetRecord(AFeatureID).Level;
end;

function TFeatureMasteryStore.GetRecord(const AFeatureID: string): TFeatureMasteryRecord;
begin
  FLock.Enter;
  try
    Result := LoadOrCreateRecordLocked(AFeatureID);
  finally
    FLock.Leave;
  end;
end;

procedure TFeatureMasteryStore.MarkGuideCompleted(const AFeatureID: string);
var
  Rec: TFeatureMasteryRecord;
begin
  FLock.Enter;
  try
    Rec := LoadOrCreateRecordLocked(AFeatureID);
    Inc(Rec.GuideCompletedCount);
    if Rec.Level < fmlBeginner then
      Rec.Level := fmlBeginner;
    Rec.LastUsedUtc := NowUtcIso;
    SaveRecordLocked(Rec);
  finally
    FLock.Leave;
  end;
end;

procedure TFeatureMasteryStore.RecordUse(const AFeatureID: string);
var
  Rec: TFeatureMasteryRecord;
  Desc: TFeatureMasteryDescriptor;
  ProficientAt, ExpertAt: Integer;
begin
  FLock.Enter;
  try
    Rec := LoadOrCreateRecordLocked(AFeatureID);
    Inc(Rec.UseCount);
    Rec.LastUsedUtc := NowUtcIso;

    ProficientAt := C_FEATURE_MASTERY_DEFAULT_PROFICIENT_AT;
    ExpertAt := C_FEATURE_MASTERY_DEFAULT_EXPERT_AT;
    if FDescriptors.TryGetValue(Rec.FeatureID, Desc) then
    begin
      ProficientAt := Desc.PromoteToProficientAt;
      ExpertAt := Desc.PromoteToExpertAt;
    end;

    if (Rec.Level < fmlBeginner) and (Rec.UseCount >= 1) then
      Rec.Level := fmlBeginner;
    if (Rec.Level < fmlProficient) and (Rec.UseCount >= ProficientAt) then
      Rec.Level := fmlProficient;
    if (Rec.Level < fmlExpert) and (Rec.UseCount >= ExpertAt) then
      Rec.Level := fmlExpert;

    SaveRecordLocked(Rec);
  finally
    FLock.Leave;
  end;
end;

procedure TFeatureMasteryStore.SetPromptDismissed(const AFeatureID: string;
  ADismissed: Boolean);
var
  Rec: TFeatureMasteryRecord;
begin
  FLock.Enter;
  try
    Rec := LoadOrCreateRecordLocked(AFeatureID);
    Rec.PromptDismissed := ADismissed;
    SaveRecordLocked(Rec);
  finally
    FLock.Leave;
  end;
end;

procedure TFeatureMasteryStore.ResetFeature(const AFeatureID: string);
var
  CleanId: string;
begin
  CleanId := NormalizeId(AFeatureID);
  FLock.Enter;
  try
    FRecords.Remove(CleanId);
    DeleteConfigValue(ConfigKeyFor(CleanId));
  finally
    FLock.Leave;
  end;
end;

function TFeatureMasteryStore.GetNextExploreRecommendation(
  const AContextTags: TArray<string>): string;
var
  Pair: TPair<string, TFeatureMasteryDescriptor>;
  Desc: TFeatureMasteryDescriptor;
  Rec: TFeatureMasteryRecord;
  BestScore, Score, MatchedTags: Integer;
  Tag, CtxTag: string;
begin
  Result := '';
  BestScore := Low(Integer);

  FLock.Enter;
  try
    for Pair in FDescriptors do
    begin
      Desc := Pair.Value;
      Rec := LoadOrCreateRecordLocked(Desc.FeatureID);
      if (Rec.Level <> fmlNew) or Rec.PromptDismissed then
        Continue;

      MatchedTags := 0;
      for CtxTag in AContextTags do
      begin
        if Trim(CtxTag) = '' then
          Continue;
        for Tag in Desc.ContextTags do
        begin
          if SameText(Trim(CtxTag), Trim(Tag)) then
          begin
            Inc(MatchedTags);
            Break;
          end;
        end;
      end;

      Score := MatchedTags * 10000 + Desc.ExploreWeight;
      if (Result = '') or (Score > BestScore) or
         ((Score = BestScore) and (CompareText(Desc.FeatureID, Result) < 0)) then
      begin
        BestScore := Score;
        Result := Desc.FeatureID;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TFeatureMasteryStore.ComputeSearchScore(
  const ADesc: TFeatureMasteryDescriptor; const AQueryLower: string;
  const ATokens: TArray<string>): Integer;
var
  IdLower, NameLower, KwLower: string;
  Kw, Tok: string;
  AllMatched: Boolean;
  TokenScore, BestTokenScore: Integer;
begin
  Result := 0;
  IdLower := LowerCase(ADesc.FeatureID);
  NameLower := LowerCase(ADesc.DisplayName);

  if (NameLower = AQueryLower) or (IdLower = AQueryLower) then
    Exit(10000);
  if NameLower.StartsWith(AQueryLower) then
    Exit(8500);

  for Kw in ADesc.Keywords do
  begin
    KwLower := LowerCase(Trim(Kw));
    if KwLower = AQueryLower then
      Exit(9000);
    if KwLower.StartsWith(AQueryLower) then
      Exit(8000);
  end;

  AllMatched := Length(ATokens) > 0;
  TokenScore := 0;
  for Tok in ATokens do
  begin
    BestTokenScore := 0;
    if NameLower.Contains(Tok) then
      BestTokenScore := Max(BestTokenScore, 500)
    else if IdLower.Contains(Tok) then
      BestTokenScore := Max(BestTokenScore, 350);

    for Kw in ADesc.Keywords do
    begin
      KwLower := LowerCase(Trim(Kw));
      if KwLower = Tok then
        BestTokenScore := Max(BestTokenScore, 700)
      else if KwLower.Contains(Tok) then
        BestTokenScore := Max(BestTokenScore, 600)
      else if IsSubsequenceMatch(KwLower, Tok) then
        BestTokenScore := Max(BestTokenScore, 150);
    end;

    if (BestTokenScore = 0) and IsSubsequenceMatch(NameLower, Tok) then
      BestTokenScore := 120;

    if BestTokenScore = 0 then
    begin
      AllMatched := False;
      Break;
    end;
    Inc(TokenScore, BestTokenScore);
  end;

  if AllMatched then
    Result := 1000 + TokenScore;
end;

function TFeatureMasteryStore.SearchFeatures(const AQuery: string): TArray<string>;
type
  TSearchHit = record
    FeatureID: string;
    Score: Integer;
  end;
var
  CleanQuery, QueryLower: string;
  RawParts: TArray<string>;
  Tokens: TList<string>;
  Part: string;
  Pair: TPair<string, TFeatureMasteryDescriptor>;
  Hits: TList<TSearchHit>;
  Hit: TSearchHit;
  Score, I: Integer;
begin
  CleanQuery := Trim(AQuery);
  if CleanQuery = '' then
    Exit(nil);

  QueryLower := LowerCase(CleanQuery);
  RawParts := QueryLower.Split([' ', #9], TStringSplitOptions.ExcludeEmpty);
  Tokens := TList<string>.Create;
  Hits := TList<TSearchHit>.Create;
  try
    for Part in RawParts do
      Tokens.Add(Part);

    FLock.Enter;
    try
      for Pair in FDescriptors do
      begin
        Score := ComputeSearchScore(Pair.Value, QueryLower, Tokens.ToArray);
        if Score > 0 then
        begin
          Hit.FeatureID := Pair.Value.FeatureID;
          Hit.Score := Score;
          Hits.Add(Hit);
        end;
      end;
    finally
      FLock.Leave;
    end;

    Hits.Sort(TComparer<TSearchHit>.Construct(
      function(const A, B: TSearchHit): Integer
      begin
        Result := B.Score - A.Score;
        if Result = 0 then
          Result := CompareText(A.FeatureID, B.FeatureID);
      end));

    SetLength(Result, Hits.Count);
    for I := 0 to Hits.Count - 1 do
      Result[I] := Hits[I].FeatureID;
  finally
    Hits.Free;
    Tokens.Free;
  end;
end;

end.

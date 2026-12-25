{ ============================================================================
  DeepBase.HB.MorphShell.Types - Four-Morph Companion Shell Contracts

  Description: Domain-agnostic state model, 96-DPI DIP geometry defaults,
               pinned tool list, deduplicated MRU tool history, and DB1
               (ConfigDB) persistence for THbMorphShellForm.
  ============================================================================ }

unit DeepBase.HB.MorphShell.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Math,
  System.Generics.Collections,
  DeepBase.Interfaces,
  DeepBase.HB.Theme.Types;

const
  C_MORPH_SHELL_CONFIG_CATEGORY = 'MorphShell';
  C_MORPH_SHELL_KEY_PREFIX = 'MorphShell.';
  C_MORPH_SHELL_DEFAULT_MAX_HISTORY = 16;

type
  THbMorphMode = DeepBase.HB.Theme.Types.THbMorphMode;
  THbMorphSignalState = DeepBase.HB.Theme.Types.THbMorphSignalState;

const
  mmHorizontalBar = DeepBase.HB.Theme.Types.mmHorizontalBar;
  mmVerticalBar = DeepBase.HB.Theme.Types.mmVerticalBar;
  mmCompactBar = DeepBase.HB.Theme.Types.mmCompactBar;
  mmCapsule = DeepBase.HB.Theme.Types.mmCapsule;

  msCalm = DeepBase.HB.Theme.Types.msCalm;
  msActiveTimer = DeepBase.HB.Theme.Types.msActiveTimer;
  msGentleHint = DeepBase.HB.Theme.Types.msGentleHint;
  msAlert = DeepBase.HB.Theme.Types.msAlert;
  msSuccess = DeepBase.HB.Theme.Types.msSuccess;

type

  /// <summary>
  /// Logical 96-DPI DIP placement and dimensions for a single morph mode.
  /// </summary>
  THbMorphModeGeometryDip = record
    LeftDip: Single;
    TopDip: Single;
    WidthDip: Single;
    HeightDip: Single;
    MonitorIndex: Integer;
    HasPosition: Boolean;
    class function DefaultForMode(AMode: THbMorphMode): THbMorphModeGeometryDip; static;
  end;

  /// <summary>
  /// Generic tool item descriptor for Row 1 (Pinned) and Row 2 (History).
  /// </summary>
  THbMorphToolItem = record
    ToolID: string;
    Caption: string;
    IconName: string;
    Hint: string;
    Pinned: Boolean;
    class function Create(const AToolID, ACaption: string;
      const AIconName: string = ''; const AHint: string = '';
      APinned: Boolean = False): THbMorphToolItem; static;
  end;

  THbMorphToolEvent = procedure(Sender: TObject; const AToolID: string) of object;
  THbMorphToolDropPinEvent = procedure(Sender: TObject; const AToolID: string;
    AInsertIndex: Integer) of object;
  THbMorphModeChangedEvent = procedure(Sender: TObject; ANewMode: THbMorphMode) of object;

  /// <summary>
  /// Non-visual state and DB1 persistence model for THbMorphShellForm.
  /// </summary>
  THbMorphShellModel = class
  private
    FShellId: string;
    FConfig: IDeepBaseConfig;
    FMemoryStore: TDictionary<string, string>;
    FEphemeralMode: Boolean;
    FCurrentMode: THbMorphMode;
    FLastExpandedMode: THbMorphMode;
    FSignalState: THbMorphSignalState;
    FMaxHistoryCount: Integer;
    FGeometries: array[THbMorphMode] of THbMorphModeGeometryDip;
    FToolsById: TDictionary<string, THbMorphToolItem>;
    FPinnedOrder: TList<string>;
    FHistoryOrder: TList<string>;

    function ConfigKey: string;
    function ReadRaw(const AKey: string): string;
    procedure WriteRaw(const AKey, AValue: string);
  public
    constructor Create(const AShellId: string = 'DefaultShell';
      const AConfig: IDeepBaseConfig = nil);
    destructor Destroy; override;

    procedure SetDefaultTools(const AItems: array of THbMorphToolItem);
    procedure RegisterOrUpdateTool(const AItem: THbMorphToolItem);
    function TryGetTool(const AToolID: string; out AItem: THbMorphToolItem): Boolean;

    procedure PinTool(const AToolID: string; AInsertIndex: Integer = -1);
    procedure UnpinTool(const AToolID: string);
    procedure MovePinnedTool(const AToolID: string; ANewIndex: Integer);
    function GetPinnedToolIds: TArray<string>;
    function GetPinnedTools: TArray<THbMorphToolItem>;

    procedure RecordToolActivation(const AToolID: string; const ACaption: string = '');
    function GetToolHistoryIds: TArray<string>;
    function GetToolHistoryItems: TArray<THbMorphToolItem>;
    procedure ClearHistory;

    function GetGeometry(AMode: THbMorphMode): THbMorphModeGeometryDip;
    procedure SetGeometry(AMode: THbMorphMode; const AGeom: THbMorphModeGeometryDip);
    procedure SetModeDefaultSizeDip(AMode: THbMorphMode; AWidthDip, AHeightDip: Single);

    function ToJson: string;
    function FromJson(const AJson: string): Boolean;
    procedure SaveToConfig;
    function LoadFromConfig: Boolean;

    property ShellId: string read FShellId;
    property EphemeralMode: Boolean read FEphemeralMode write FEphemeralMode;
    property CurrentMode: THbMorphMode read FCurrentMode write FCurrentMode;
    property LastExpandedMode: THbMorphMode read FLastExpandedMode write FLastExpandedMode;
    property SignalState: THbMorphSignalState read FSignalState write FSignalState;
    property MaxHistoryCount: Integer read FMaxHistoryCount write FMaxHistoryCount;
  end;

function MorphModeToStr(AMode: THbMorphMode): string;
function TryStrToMorphMode(const AStr: string; out AMode: THbMorphMode): Boolean;

implementation

function MorphModeToStr(AMode: THbMorphMode): string;
begin
  case AMode of
    mmHorizontalBar: Result := 'horizontal';
    mmVerticalBar: Result := 'vertical';
    mmCompactBar: Result := 'compact';
    mmCapsule: Result := 'capsule';
  else
    Result := 'horizontal';
  end;
end;

function TryStrToMorphMode(const AStr: string; out AMode: THbMorphMode): Boolean;
var
  Clean: string;
begin
  Clean := LowerCase(Trim(AStr));
  if Clean = 'horizontal' then
  begin
    AMode := mmHorizontalBar;
    Result := True;
  end
  else if Clean = 'vertical' then
  begin
    AMode := mmVerticalBar;
    Result := True;
  end
  else if Clean = 'compact' then
  begin
    AMode := mmCompactBar;
    Result := True;
  end
  else if Clean = 'capsule' then
  begin
    AMode := mmCapsule;
    Result := True;
  end
  else
    Result := False;
end;

{ THbMorphModeGeometryDip }

class function THbMorphModeGeometryDip.DefaultForMode(
  AMode: THbMorphMode): THbMorphModeGeometryDip;
begin
  Result := Default(THbMorphModeGeometryDip);
  Result.MonitorIndex := 0;
  Result.HasPosition := False;
  case AMode of
    mmHorizontalBar:
      begin
        Result.WidthDip := 760.0;
        Result.HeightDip := 128.0;
      end;
    mmVerticalBar:
      begin
        Result.WidthDip := 196.0;
        Result.HeightDip := 580.0;
      end;
    mmCompactBar:
      begin
        Result.WidthDip := 360.0;
        Result.HeightDip := 52.0;
      end;
    mmCapsule:
      begin
        Result.WidthDip := 172.0;
        Result.HeightDip := 36.0;
      end;
  end;
end;

{ THbMorphToolItem }

class function THbMorphToolItem.Create(const AToolID, ACaption, AIconName,
  AHint: string; APinned: Boolean): THbMorphToolItem;
begin
  Result := Default(THbMorphToolItem);
  Result.ToolID := Trim(AToolID);
  Result.Caption := Trim(ACaption);
  if Result.Caption = '' then
    Result.Caption := Result.ToolID;
  Result.IconName := Trim(AIconName);
  Result.Hint := Trim(AHint);
  Result.Pinned := APinned;
end;

{ THbMorphShellModel }

constructor THbMorphShellModel.Create(const AShellId: string;
  const AConfig: IDeepBaseConfig);
var
  M: THbMorphMode;
begin
  inherited Create;
  FShellId := Trim(AShellId);
  if FShellId = '' then
    FShellId := 'DefaultShell';
  FConfig := AConfig;
  FMemoryStore := TDictionary<string, string>.Create;
  FEphemeralMode := False;
  FCurrentMode := mmHorizontalBar;
  FLastExpandedMode := mmHorizontalBar;
  FSignalState := msCalm;
  FMaxHistoryCount := C_MORPH_SHELL_DEFAULT_MAX_HISTORY;

  for M := Low(THbMorphMode) to High(THbMorphMode) do
    FGeometries[M] := THbMorphModeGeometryDip.DefaultForMode(M);

  FToolsById := TDictionary<string, THbMorphToolItem>.Create;
  FPinnedOrder := TList<string>.Create;
  FHistoryOrder := TList<string>.Create;
end;

destructor THbMorphShellModel.Destroy;
begin
  FHistoryOrder.Free;
  FPinnedOrder.Free;
  FToolsById.Free;
  FMemoryStore.Free;
  inherited Destroy;
end;

function THbMorphShellModel.ConfigKey: string;
begin
  Result := C_MORPH_SHELL_KEY_PREFIX + FShellId;
end;

function THbMorphShellModel.ReadRaw(const AKey: string): string;
begin
  if FEphemeralMode then
    Exit('');
  if Assigned(FConfig) then
    Result := FConfig.GetConfig(AKey, '')
  else if not FMemoryStore.TryGetValue(AKey, Result) then
    Result := '';
end;

procedure THbMorphShellModel.WriteRaw(const AKey, AValue: string);
begin
  if FEphemeralMode then
    Exit;
  if Assigned(FConfig) then
    FConfig.SetConfig(AKey, AValue, C_MORPH_SHELL_CONFIG_CATEGORY)
  else
    FMemoryStore.AddOrSetValue(AKey, AValue);
end;

procedure THbMorphShellModel.SetDefaultTools(
  const AItems: array of THbMorphToolItem);
var
  I: Integer;
  Item: THbMorphToolItem;
begin
  for I := 0 to High(AItems) do
  begin
    Item := AItems[I];
    if Item.ToolID = '' then
      Continue;
    RegisterOrUpdateTool(Item);
    if Item.Pinned and (not FPinnedOrder.Contains(Item.ToolID)) then
      FPinnedOrder.Add(Item.ToolID);
  end;
end;

procedure THbMorphShellModel.RegisterOrUpdateTool(const AItem: THbMorphToolItem);
var
  Clean: THbMorphToolItem;
begin
  Clean := AItem;
  Clean.ToolID := Trim(Clean.ToolID);
  if Clean.ToolID = '' then
    Exit;
  if Clean.Caption = '' then
    Clean.Caption := Clean.ToolID;
  FToolsById.AddOrSetValue(Clean.ToolID, Clean);
end;

function THbMorphShellModel.TryGetTool(const AToolID: string;
  out AItem: THbMorphToolItem): Boolean;
begin
  Result := FToolsById.TryGetValue(Trim(AToolID), AItem);
end;

procedure THbMorphShellModel.PinTool(const AToolID: string; AInsertIndex: Integer);
var
  CleanId: string;
  Item: THbMorphToolItem;
  ExistingIdx, TargetIdx: Integer;
begin
  CleanId := Trim(AToolID);
  if CleanId = '' then
    Exit;

  if not FToolsById.TryGetValue(CleanId, Item) then
    Item := THbMorphToolItem.Create(CleanId, CleanId, '', '', True)
  else
    Item.Pinned := True;
  FToolsById.AddOrSetValue(CleanId, Item);

  ExistingIdx := FPinnedOrder.IndexOf(CleanId);
  if ExistingIdx >= 0 then
    FPinnedOrder.Delete(ExistingIdx);

  if (AInsertIndex < 0) or (AInsertIndex >= FPinnedOrder.Count) then
    FPinnedOrder.Add(CleanId)
  else
  begin
    TargetIdx := Max(0, AInsertIndex);
    FPinnedOrder.Insert(TargetIdx, CleanId);
  end;
end;

procedure THbMorphShellModel.UnpinTool(const AToolID: string);
var
  CleanId: string;
  Item: THbMorphToolItem;
begin
  CleanId := Trim(AToolID);
  FPinnedOrder.Remove(CleanId);
  if FToolsById.TryGetValue(CleanId, Item) then
  begin
    Item.Pinned := False;
    FToolsById.AddOrSetValue(CleanId, Item);
  end;
end;

procedure THbMorphShellModel.MovePinnedTool(const AToolID: string; ANewIndex: Integer);
var
  CleanId: string;
  OldIdx, ClampedIdx: Integer;
begin
  CleanId := Trim(AToolID);
  OldIdx := FPinnedOrder.IndexOf(CleanId);
  if OldIdx < 0 then
    Exit;
  FPinnedOrder.Delete(OldIdx);
  ClampedIdx := Max(0, Min(ANewIndex, FPinnedOrder.Count));
  FPinnedOrder.Insert(ClampedIdx, CleanId);
end;

function THbMorphShellModel.GetPinnedToolIds: TArray<string>;
begin
  Result := FPinnedOrder.ToArray;
end;

function THbMorphShellModel.GetPinnedTools: TArray<THbMorphToolItem>;
var
  I: Integer;
  Item: THbMorphToolItem;
begin
  SetLength(Result, FPinnedOrder.Count);
  for I := 0 to FPinnedOrder.Count - 1 do
  begin
    if FToolsById.TryGetValue(FPinnedOrder[I], Item) then
      Result[I] := Item
    else
      Result[I] := THbMorphToolItem.Create(FPinnedOrder[I], FPinnedOrder[I], '', '', True);
  end;
end;

procedure THbMorphShellModel.RecordToolActivation(const AToolID, ACaption: string);
var
  CleanId: string;
  Idx: Integer;
  Item: THbMorphToolItem;
begin
  CleanId := Trim(AToolID);
  if CleanId = '' then
    Exit;

  if not FToolsById.TryGetValue(CleanId, Item) then
  begin
    Item := THbMorphToolItem.Create(CleanId, ACaption);
    FToolsById.AddOrSetValue(CleanId, Item);
  end
  else if (Trim(ACaption) <> '') and (Item.Caption = Item.ToolID) then
  begin
    Item.Caption := Trim(ACaption);
    FToolsById.AddOrSetValue(CleanId, Item);
  end;

  Idx := FHistoryOrder.IndexOf(CleanId);
  if Idx >= 0 then
    FHistoryOrder.Delete(Idx);
  FHistoryOrder.Insert(0, CleanId);

  while FHistoryOrder.Count > Max(1, FMaxHistoryCount) do
    FHistoryOrder.Delete(FHistoryOrder.Count - 1);
end;

function THbMorphShellModel.GetToolHistoryIds: TArray<string>;
begin
  Result := FHistoryOrder.ToArray;
end;

function THbMorphShellModel.GetToolHistoryItems: TArray<THbMorphToolItem>;
var
  I: Integer;
  Item: THbMorphToolItem;
begin
  SetLength(Result, FHistoryOrder.Count);
  for I := 0 to FHistoryOrder.Count - 1 do
  begin
    if FToolsById.TryGetValue(FHistoryOrder[I], Item) then
      Result[I] := Item
    else
      Result[I] := THbMorphToolItem.Create(FHistoryOrder[I], FHistoryOrder[I]);
  end;
end;

procedure THbMorphShellModel.ClearHistory;
begin
  FHistoryOrder.Clear;
end;

function THbMorphShellModel.GetGeometry(AMode: THbMorphMode): THbMorphModeGeometryDip;
begin
  Result := FGeometries[AMode];
end;

procedure THbMorphShellModel.SetGeometry(AMode: THbMorphMode;
  const AGeom: THbMorphModeGeometryDip);
begin
  FGeometries[AMode] := AGeom;
end;

procedure THbMorphShellModel.SetModeDefaultSizeDip(AMode: THbMorphMode;
  AWidthDip, AHeightDip: Single);
begin
  if AWidthDip > 40.0 then
    FGeometries[AMode].WidthDip := AWidthDip;
  if AHeightDip > 24.0 then
    FGeometries[AMode].HeightDip := AHeightDip;
end;

function THbMorphShellModel.ToJson: string;
var
  Obj, GeomsObj, GeomObj, ToolObj: TJSONObject;
  PinnedArr, HistArr, ToolsArr: TJSONArray;
  M: THbMorphMode;
  I: Integer;
  Pair: TPair<string, THbMorphToolItem>;
begin
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('shell_id', FShellId);
    Obj.AddPair('current_mode', MorphModeToStr(FCurrentMode));
    Obj.AddPair('last_expanded_mode', MorphModeToStr(FLastExpandedMode));

    PinnedArr := TJSONArray.Create;
    for I := 0 to FPinnedOrder.Count - 1 do
      PinnedArr.Add(FPinnedOrder[I]);
    Obj.AddPair('pinned_tools', PinnedArr);

    HistArr := TJSONArray.Create;
    for I := 0 to FHistoryOrder.Count - 1 do
      HistArr.Add(FHistoryOrder[I]);
    Obj.AddPair('tool_history', HistArr);

    ToolsArr := TJSONArray.Create;
    for Pair in FToolsById do
    begin
      ToolObj := TJSONObject.Create;
      ToolObj.AddPair('tool_id', Pair.Value.ToolID);
      ToolObj.AddPair('caption', Pair.Value.Caption);
      ToolObj.AddPair('icon_name', Pair.Value.IconName);
      ToolObj.AddPair('hint', Pair.Value.Hint);
      ToolObj.AddPair('pinned', TJSONBool.Create(Pair.Value.Pinned));
      ToolsArr.AddElement(ToolObj);
    end;
    Obj.AddPair('tools', ToolsArr);

    GeomsObj := TJSONObject.Create;
    for M := Low(THbMorphMode) to High(THbMorphMode) do
    begin
      GeomObj := TJSONObject.Create;
      GeomObj.AddPair('left_dip', TJSONNumber.Create(FGeometries[M].LeftDip));
      GeomObj.AddPair('top_dip', TJSONNumber.Create(FGeometries[M].TopDip));
      GeomObj.AddPair('width_dip', TJSONNumber.Create(FGeometries[M].WidthDip));
      GeomObj.AddPair('height_dip', TJSONNumber.Create(FGeometries[M].HeightDip));
      GeomObj.AddPair('monitor_index', TJSONNumber.Create(FGeometries[M].MonitorIndex));
      GeomObj.AddPair('has_position', TJSONBool.Create(FGeometries[M].HasPosition));
      GeomsObj.AddPair(MorphModeToStr(M), GeomObj);
    end;
    Obj.AddPair('geometries', GeomsObj);

    Result := Obj.ToJSON;
  finally
    Obj.Free;
  end;
end;

function THbMorphShellModel.FromJson(const AJson: string): Boolean;
var
  Val: TJSONValue;
  Obj, GeomsObj, GeomObj, ToolObj: TJSONObject;
  PinnedArr, HistArr, ToolsArr: TJSONArray;
  ModeStr: string;
  ParsedMode: THbMorphMode;
  M: THbMorphMode;
  Geom: THbMorphModeGeometryDip;
  Item: THbMorphToolItem;
  DVal: Double;
  IVal, I: Integer;
  BVal: Boolean;
begin
  Result := False;
  if Trim(AJson) = '' then
    Exit;

  Val := TJSONObject.ParseJSONValue(AJson, False, True);
  if not (Val is TJSONObject) then
  begin
    Val.Free;
    Exit;
  end;

  Obj := TJSONObject(Val);
  try
    if Obj.TryGetValue<string>('current_mode', ModeStr) and
       TryStrToMorphMode(ModeStr, ParsedMode) then
      FCurrentMode := ParsedMode;
    if Obj.TryGetValue<string>('last_expanded_mode', ModeStr) and
       TryStrToMorphMode(ModeStr, ParsedMode) then
      FLastExpandedMode := ParsedMode;

    ToolsArr := Obj.GetValue('tools') as TJSONArray;
    if ToolsArr <> nil then
    begin
      for I := 0 to ToolsArr.Count - 1 do
      begin
        if ToolsArr.Items[I] is TJSONObject then
        begin
          ToolObj := TJSONObject(ToolsArr.Items[I]);
          Item := Default(THbMorphToolItem);
          ToolObj.TryGetValue<string>('tool_id', Item.ToolID);
          ToolObj.TryGetValue<string>('caption', Item.Caption);
          ToolObj.TryGetValue<string>('icon_name', Item.IconName);
          ToolObj.TryGetValue<string>('hint', Item.Hint);
          ToolObj.TryGetValue<Boolean>('pinned', Item.Pinned);
          if Trim(Item.ToolID) <> '' then
            RegisterOrUpdateTool(Item);
        end;
      end;
    end;

    PinnedArr := Obj.GetValue('pinned_tools') as TJSONArray;
    if PinnedArr <> nil then
    begin
      FPinnedOrder.Clear;
      for I := 0 to PinnedArr.Count - 1 do
        if (Trim(PinnedArr.Items[I].Value) <> '') and
           (not FPinnedOrder.Contains(Trim(PinnedArr.Items[I].Value))) then
          FPinnedOrder.Add(Trim(PinnedArr.Items[I].Value));
    end;

    HistArr := Obj.GetValue('tool_history') as TJSONArray;
    if HistArr <> nil then
    begin
      FHistoryOrder.Clear;
      for I := 0 to HistArr.Count - 1 do
        if (Trim(HistArr.Items[I].Value) <> '') and
           (not FHistoryOrder.Contains(Trim(HistArr.Items[I].Value))) then
          FHistoryOrder.Add(Trim(HistArr.Items[I].Value));
    end;

    GeomsObj := Obj.GetValue('geometries') as TJSONObject;
    if GeomsObj <> nil then
    begin
      for M := Low(THbMorphMode) to High(THbMorphMode) do
      begin
        GeomObj := GeomsObj.GetValue(MorphModeToStr(M)) as TJSONObject;
        if GeomObj <> nil then
        begin
          Geom := THbMorphModeGeometryDip.DefaultForMode(M);
          if GeomObj.TryGetValue<Double>('left_dip', DVal) then Geom.LeftDip := DVal;
          if GeomObj.TryGetValue<Double>('top_dip', DVal) then Geom.TopDip := DVal;
          if GeomObj.TryGetValue<Double>('width_dip', DVal) and (DVal > 40.0) then
            Geom.WidthDip := DVal;
          if GeomObj.TryGetValue<Double>('height_dip', DVal) and (DVal > 24.0) then
            Geom.HeightDip := DVal;
          if GeomObj.TryGetValue<Integer>('monitor_index', IVal) then
            Geom.MonitorIndex := Max(0, IVal);
          if GeomObj.TryGetValue<Boolean>('has_position', BVal) then
            Geom.HasPosition := BVal;
          FGeometries[M] := Geom;
        end;
      end;
    end;

    Result := True;
  finally
    Obj.Free;
  end;
end;

procedure THbMorphShellModel.SaveToConfig;
begin
  WriteRaw(ConfigKey, ToJson);
end;

function THbMorphShellModel.LoadFromConfig: Boolean;
var
  Raw: string;
begin
  Raw := ReadRaw(ConfigKey);
  Result := FromJson(Raw);
end;

end.

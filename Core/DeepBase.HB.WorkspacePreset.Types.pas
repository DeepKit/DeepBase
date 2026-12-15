{ ============================================================================
  DeepBase.HB.WorkspacePreset.Types - Workspace Preset & Override Pure Model

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure RTL model for WP5-A THbWorkspacePresetManager:
               - Named workspace presets (visibility whitelist, layout JSON, density)
               - Per-preset user override JSON storage, reset, and export/import
  ============================================================================ }

unit DeepBase.HB.WorkspacePreset.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Generics.Collections,
  DeepBase.HB.Core;

type
  EHbWorkspacePresetException = class(Exception);

  THbWorkspacePreset = record
    PresetId: string;
    DisplayName: string;
    VisiblePanelIds: TArray<string>;
    DefaultLayoutJson: string;
    DefaultDensity: THbDensity;
    HideSinglePanelHeader: Boolean;
    class function Create(const APresetId, ADisplayName: string;
      const AVisiblePanelIds: TArray<string>;
      const ADefaultLayoutJson: string = '';
      ADefaultDensity: THbDensity = hdComfortable;
      AHideSinglePanelHeader: Boolean = False): THbWorkspacePreset; static;
    function IsPanelVisible(const APanelId: string): Boolean;
  end;

  THbPresetAppliedEvent = procedure(Sender: TObject; const APreset: THbWorkspacePreset;
    const ADroppedIds: TArray<string>) of object;
  THbTabFloatEvent = procedure(Sender: TObject; const ATabId: string; APanel: TObject) of object;

  /// <summary>
  /// Pure RTL store for named workspace presets and user layout overrides.
  /// </summary>
  THbPresetStoreModel = class
  private
    FPresets: TDictionary<string, THbWorkspacePreset>;
    FOrder: TList<string>;
    FUserOverrides: TDictionary<string, string>;
    FActivePresetId: string;
    function NormalizeId(const APresetId: string): string;
  public
    constructor Create;
    destructor Destroy; override;

    procedure RegisterPreset(const APreset: THbWorkspacePreset);
    function UnregisterPreset(const APresetId: string): Boolean;
    function TryGetPreset(const APresetId: string; out APreset: THbWorkspacePreset): Boolean;
    function HasPreset(const APresetId: string): Boolean;
    function GetPresetIds: TArray<string>;
    function PresetCount: Integer;

    function ResolveEffectiveLayoutJson(const APresetId: string): string;
    procedure SetUserOverride(const APresetId, ALayoutJson: string);
    procedure ClearUserOverride(const APresetId: string);
    function HasUserOverride(const APresetId: string): Boolean;
    function ExportAllOverridesJson: string;
    function ImportAllOverridesJson(const AJson: string): Boolean;

    property ActivePresetId: string read FActivePresetId write FActivePresetId;
  end;

implementation

{ THbWorkspacePreset }

class function THbWorkspacePreset.Create(const APresetId, ADisplayName: string;
  const AVisiblePanelIds: TArray<string>; const ADefaultLayoutJson: string;
  ADefaultDensity: THbDensity; AHideSinglePanelHeader: Boolean): THbWorkspacePreset;
begin
  Result.PresetId := Trim(APresetId);
  Result.DisplayName := Trim(ADisplayName);
  Result.VisiblePanelIds := Copy(AVisiblePanelIds);
  Result.DefaultLayoutJson := ADefaultLayoutJson;
  Result.DefaultDensity := ADefaultDensity;
  Result.HideSinglePanelHeader := AHideSinglePanelHeader;
end;

function THbWorkspacePreset.IsPanelVisible(const APanelId: string): Boolean;
var
  LId: string;
begin
  if Length(VisiblePanelIds) = 0 then
    Exit(True);
  for LId in VisiblePanelIds do
    if SameText(Trim(LId), Trim(APanelId)) then
      Exit(True);
  Result := False;
end;

{ THbPresetStoreModel }

constructor THbPresetStoreModel.Create;
begin
  inherited Create;
  FPresets := TDictionary<string, THbWorkspacePreset>.Create;
  FOrder := TList<string>.Create;
  FUserOverrides := TDictionary<string, string>.Create;
  FActivePresetId := '';
end;

destructor THbPresetStoreModel.Destroy;
begin
  FUserOverrides.Free;
  FOrder.Free;
  FPresets.Free;
  inherited Destroy;
end;

function THbPresetStoreModel.NormalizeId(const APresetId: string): string;
begin
  Result := LowerCase(Trim(APresetId));
end;

procedure THbPresetStoreModel.RegisterPreset(const APreset: THbWorkspacePreset);
var
  LKey: string;
begin
  LKey := NormalizeId(APreset.PresetId);
  if LKey = '' then
    raise EHbWorkspacePresetException.Create('预设 ID 不能为空');
  if not FPresets.ContainsKey(LKey) then
    FOrder.Add(LKey);
  FPresets.AddOrSetValue(LKey, APreset);
end;

function THbPresetStoreModel.UnregisterPreset(const APresetId: string): Boolean;
var
  LKey: string;
begin
  LKey := NormalizeId(APresetId);
  Result := FPresets.ContainsKey(LKey);
  if Result then
  begin
    FPresets.Remove(LKey);
    FOrder.Remove(LKey);
    FUserOverrides.Remove(LKey);
    if SameText(FActivePresetId, APresetId) then
      FActivePresetId := '';
  end;
end;

function THbPresetStoreModel.TryGetPreset(const APresetId: string;
  out APreset: THbWorkspacePreset): Boolean;
begin
  Result := FPresets.TryGetValue(NormalizeId(APresetId), APreset);
end;

function THbPresetStoreModel.HasPreset(const APresetId: string): Boolean;
begin
  Result := FPresets.ContainsKey(NormalizeId(APresetId));
end;

function THbPresetStoreModel.GetPresetIds: TArray<string>;
var
  I: Integer;
  LPreset: THbWorkspacePreset;
begin
  SetLength(Result, FOrder.Count);
  for I := 0 to FOrder.Count - 1 do
    if FPresets.TryGetValue(FOrder[I], LPreset) then
      Result[I] := LPreset.PresetId
    else
      Result[I] := FOrder[I];
end;

function THbPresetStoreModel.PresetCount: Integer;
begin
  Result := FPresets.Count;
end;

function THbPresetStoreModel.ResolveEffectiveLayoutJson(const APresetId: string): string;
var
  LKey: string;
  LPreset: THbWorkspacePreset;
begin
  LKey := NormalizeId(APresetId);
  if FUserOverrides.TryGetValue(LKey, Result) and (Trim(Result) <> '') then
    Exit;
  if FPresets.TryGetValue(LKey, LPreset) then
    Result := LPreset.DefaultLayoutJson
  else
    Result := '';
end;

procedure THbPresetStoreModel.SetUserOverride(const APresetId, ALayoutJson: string);
var
  LKey: string;
begin
  LKey := NormalizeId(APresetId);
  if LKey = '' then
    raise EHbWorkspacePresetException.Create('设置覆盖时预设 ID 不能为空');
  if Trim(ALayoutJson) = '' then
    FUserOverrides.Remove(LKey)
  else
    FUserOverrides.AddOrSetValue(LKey, ALayoutJson);
end;

procedure THbPresetStoreModel.ClearUserOverride(const APresetId: string);
begin
  FUserOverrides.Remove(NormalizeId(APresetId));
end;

function THbPresetStoreModel.HasUserOverride(const APresetId: string): Boolean;
var
  LVal: string;
begin
  Result := FUserOverrides.TryGetValue(NormalizeId(APresetId), LVal) and (Trim(LVal) <> '');
end;

function THbPresetStoreModel.ExportAllOverridesJson: string;
var
  LRoot, LMap: TJSONObject;
  LPair: TPair<string, string>;
begin
  LRoot := TJSONObject.Create;
  try
    LMap := TJSONObject.Create;
    for LPair in FUserOverrides do
      LMap.AddPair(LPair.Key, LPair.Value);
    LRoot.AddPair('schema', 'hb.workspace.preset.overrides/v1');
    LRoot.AddPair('activePresetId', FActivePresetId);
    LRoot.AddPair('overrides', LMap);
    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

function THbPresetStoreModel.ImportAllOverridesJson(const AJson: string): Boolean;
var
  LVal, LOvrVal: TJSONValue;
  LRoot, LMap: TJSONObject;
  LPair: TJSONPair;
  LNext: TDictionary<string, string>;
begin
  Result := False;
  if Trim(AJson) = '' then
    Exit;
  LVal := TJSONObject.ParseJSONValue(AJson);
  if not (LVal is TJSONObject) then
  begin
    LVal.Free;
    Exit;
  end;
  LRoot := TJSONObject(LVal);
  try
    LOvrVal := LRoot.GetValue('overrides');
    if not (LOvrVal is TJSONObject) then
      Exit(False);
    LMap := TJSONObject(LOvrVal);
    LNext := TDictionary<string, string>.Create;
    try
      for LPair in LMap do
        if (LPair.JsonString <> nil) and (LPair.JsonValue is TJSONString) then
          LNext.AddOrSetValue(NormalizeId(LPair.JsonString.Value), LPair.JsonValue.Value);
      FUserOverrides.Clear;
      for var K in LNext do
        FUserOverrides.AddOrSetValue(K.Key, K.Value);
      if LRoot.GetValue('activePresetId') is TJSONString then
        FActivePresetId := LRoot.GetValue<string>('activePresetId', FActivePresetId);
      Result := True;
    finally
      LNext.Free;
    end;
  finally
    LRoot.Free;
  end;
end;

end.

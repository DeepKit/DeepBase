{ ============================================================================
  DeepBase.HB.GuidedFlow.Types - Data-Driven Waterfall x 0..9 Flow Contracts

  Description: Declarative JSON flow schema v1.0, persistent dialog session
               state/store backed by DB1 (ConfigDB with optional DPAPI
               encryption), and domain-agnostic flow events.
  ============================================================================ }

unit DeepBase.HB.GuidedFlow.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.NetEncoding,
  System.DateUtils,
  System.Generics.Collections,
  DeepBase.Interfaces,
  DeepBase.Security;

const
  C_GUIDED_FLOW_CONFIG_CATEGORY = 'GuidedFlow';
  C_GUIDED_FLOW_SESSION_PREFIX = 'GuidedFlow.Session.';
  C_GUIDED_FLOW_ENC_PREFIX = 'ENC1:';

type
  EHbGuidedFlowException = class(Exception);

  THbGuidedFlowMode = (
    gfmFeatureGuide,
    gfmPersistentDialog
  );

  /// <summary>
  /// Single contextual choice inside a guided flow node (keys 1..7).
  /// </summary>
  THbGuidedChoiceSpec = record
    Key: Integer;
    ChoiceLabel: string;
    Description: string;
    Recommended: Boolean;
    NextNodeId: string;
    EmitActionId: string;
    EmitPayloadJson: string;
  end;

  /// <summary>
  /// Declarative node definition for Waterfall card + 0..9 ChoiceDeck options.
  /// </summary>
  THbGuidedNodeSpec = record
    NodeId: string;
    CardTitle: string;
    CardSummary: string;
    CardDetail: string;
    Choices: TArray<THbGuidedChoiceSpec>;
    AllowRegenerate: Boolean;
    AllowFreeInput: Boolean;
    AllowBack: Boolean;
    IsTerminal: Boolean;
    function FindChoiceByKey(AKey: Integer; out AChoice: THbGuidedChoiceSpec): Boolean;
  end;

  /// <summary>
  /// Parsed declarative JSON script (Schema v1.0) for guided flow / persistent dialog.
  /// </summary>
  THbGuidedFlowSpec = record
    FlowId: string;
    FeatureId: string;
    Mode: THbGuidedFlowMode;
    EntryNodeId: string;
    Nodes: TArray<THbGuidedNodeSpec>;
    function FindNode(const ANodeId: string; out ANode: THbGuidedNodeSpec): Boolean;
    class function ParseJson(const AJson: string; out ASpec: THbGuidedFlowSpec;
      out AError: string): Boolean; static;
  end;

  /// <summary>
  /// Recorded step in waterfall/dialog traversal history.
  /// </summary>
  THbGuidedHistoryStep = record
    CardId: string;
    NodeId: string;
    Title: string;
    Summary: string;
    Detail: string;
    SelectedKey: Integer;
    SelectedText: string;
    ActionId: string;
    PayloadJson: string;
    TimestampUtc: string;
    IsCompleted: Boolean;
  end;

  /// <summary>
  /// Persistent session snapshot for gfmPersistentDialog (and active flow tracking).
  /// </summary>
  THbGuidedSessionState = record
    SessionKey: string;
    FeatureId: string;
    FlowId: string;
    CurrentNodeId: string;
    CandidateOffset: Integer;
    RegenerateCount: Integer;
    Completed: Boolean;
    Steps: TArray<THbGuidedHistoryStep>;
    BackStack: TArray<string>;
    function ToJson: string;
    class function FromJson(const AJson: string; out AState: THbGuidedSessionState): Boolean; static;
  end;

  /// <summary>
  /// Pluggable session persistence interface for GuidedFlow. Allows hosts to
  /// inject DB1 ConfigDB or run pure in-memory without implicit global Config.
  /// </summary>
  IHbGuidedSessionStore = interface
    ['{D42A91B8-5E3C-47F2-9A01-7B6C8D9E0F12}']
    procedure SaveSession(const AState: THbGuidedSessionState);
    function LoadSession(const ASessionKey: string; out AState: THbGuidedSessionState): Boolean;
    function SessionExists(const ASessionKey: string): Boolean;
    procedure ResetSession(const ASessionKey: string);
    procedure SetEncryptPayload(AValue: Boolean);
  end;

  /// <summary>
  /// Session persistence helper supporting optional IDeepBaseConfig (DB1) or
  /// isolated in-memory storage when no external config store is injected.
  /// </summary>
  THbGuidedSessionStore = class(TInterfacedObject, IHbGuidedSessionStore)
  private
    FConfig: IDeepBaseConfig;
    FMemoryStore: TDictionary<string, string>;
    FEncryptPayload: Boolean;
    function ConfigKeyFor(const ASessionKey: string): string;
    function ReadRaw(const AKey: string): string;
    procedure WriteRaw(const AKey, AValue: string);
    procedure DeleteRaw(const AKey: string);
    function RawExists(const AKey: string): Boolean;
  public
    constructor Create(const AConfig: IDeepBaseConfig = nil; AEncryptPayload: Boolean = False);
    destructor Destroy; override;
    procedure SaveSession(const AState: THbGuidedSessionState);
    function LoadSession(const ASessionKey: string; out AState: THbGuidedSessionState): Boolean;
    function SessionExists(const ASessionKey: string): Boolean;
    procedure ResetSession(const ASessionKey: string);
    procedure SetEncryptPayload(AValue: Boolean);
    property EncryptPayload: Boolean read FEncryptPayload write SetEncryptPayload;
  end;

  THbGuidedFlowActionEvent = procedure(Sender: TObject;
    const AFeatureID, AActionID, APayloadJson: string) of object;
  THbGuidedFlowCompletedEvent = procedure(Sender: TObject;
    const AFeatureID, AResultJson: string) of object;
  THbGuidedOpenTargetSurfaceEvent = procedure(Sender: TObject;
    const AFeatureID: string; AGuideCompleted: Boolean) of object;
  THbGuidedFreeInputEvent = procedure(Sender: TObject;
    const AFeatureID, ANodeID, AInputText: string; var Handled: Boolean) of object;
  THbGuidedRegenerateEvent = procedure(Sender: TObject;
    const AFeatureID, ANodeID: string; var Handled: Boolean) of object;

function GuidedFlowModeToStr(AMode: THbGuidedFlowMode): string;
function TryStrToGuidedFlowMode(const AStr: string; out AMode: THbGuidedFlowMode): Boolean;

implementation

function GuidedFlowModeToStr(AMode: THbGuidedFlowMode): string;
begin
  case AMode of
    gfmFeatureGuide: Result := 'feature_guide';
    gfmPersistentDialog: Result := 'persistent_dialog';
  else
    Result := 'feature_guide';
  end;
end;

function TryStrToGuidedFlowMode(const AStr: string; out AMode: THbGuidedFlowMode): Boolean;
var
  Clean: string;
begin
  Clean := LowerCase(Trim(AStr));
  if Clean = 'feature_guide' then
  begin
    AMode := gfmFeatureGuide;
    Result := True;
  end
  else if Clean = 'persistent_dialog' then
  begin
    AMode := gfmPersistentDialog;
    Result := True;
  end
  else
    Result := False;
end;

function ExtractJsonFieldAsString(AObj: TJSONObject; const AName: string): string;
var
  Val: TJSONValue;
begin
  Result := '';
  Val := AObj.GetValue(AName);
  if Val = nil then
    Exit;
  if Val is TJSONString then
    Result := TJSONString(Val).Value
  else if not (Val is TJSONNull) then
    Result := Val.ToJSON;
end;

{ THbGuidedNodeSpec }

function THbGuidedNodeSpec.FindChoiceByKey(AKey: Integer;
  out AChoice: THbGuidedChoiceSpec): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(Choices) do
  begin
    if Choices[I].Key = AKey then
    begin
      AChoice := Choices[I];
      Exit(True);
    end;
  end;
  AChoice := Default(THbGuidedChoiceSpec);
  Result := False;
end;

{ THbGuidedFlowSpec }

function THbGuidedFlowSpec.FindNode(const ANodeId: string;
  out ANode: THbGuidedNodeSpec): Boolean;
var
  I: Integer;
  Target: string;
begin
  Target := Trim(ANodeId);
  for I := 0 to High(Nodes) do
  begin
    if SameText(Nodes[I].NodeId, Target) then
    begin
      ANode := Nodes[I];
      Exit(True);
    end;
  end;
  ANode := Default(THbGuidedNodeSpec);
  Result := False;
end;

class function THbGuidedFlowSpec.ParseJson(const AJson: string;
  out ASpec: THbGuidedFlowSpec; out AError: string): Boolean;
var
  RootVal: TJSONValue;
  RootObj, NodeObj, ChoiceObj: TJSONObject;
  NodesArr, ChoicesArr: TJSONArray;
  ModeStr, NodeIdStr: string;
  NodeIds: TDictionary<string, Boolean>;
  UsedKeys: TDictionary<Integer, Boolean>;
  NodeSpec: THbGuidedNodeSpec;
  ChoiceSpec: THbGuidedChoiceSpec;
  I, J, K: Integer;
  BVal: Boolean;
begin
  ASpec := Default(THbGuidedFlowSpec);
  AError := '';
  Result := False;

  if Trim(AJson) = '' then
  begin
    AError := 'Flow JSON cannot be empty';
    Exit;
  end;

  RootVal := TJSONObject.ParseJSONValue(AJson, False, True);
  if not (RootVal is TJSONObject) then
  begin
    RootVal.Free;
    AError := 'Flow JSON root must be a valid JSON object';
    Exit;
  end;

  RootObj := TJSONObject(RootVal);
  NodeIds := TDictionary<string, Boolean>.Create;
  try
    if (not RootObj.TryGetValue<string>('flow_id', ASpec.FlowId)) or
       (Trim(ASpec.FlowId) = '') then
    begin
      AError := 'Missing required non-empty field: flow_id';
      Exit;
    end;
    ASpec.FlowId := Trim(ASpec.FlowId);

    if (not RootObj.TryGetValue<string>('feature_id', ASpec.FeatureId)) or
       (Trim(ASpec.FeatureId) = '') then
    begin
      AError := 'Missing required non-empty field: feature_id';
      Exit;
    end;
    ASpec.FeatureId := Trim(ASpec.FeatureId);

    if not RootObj.TryGetValue<string>('mode', ModeStr) then
      ModeStr := 'feature_guide';
    if not TryStrToGuidedFlowMode(ModeStr, ASpec.Mode) then
    begin
      AError := Format('Invalid flow mode "%s" (expected feature_guide or persistent_dialog)', [ModeStr]);
      Exit;
    end;

    if (not RootObj.TryGetValue<string>('entry_node_id', ASpec.EntryNodeId)) or
       (Trim(ASpec.EntryNodeId) = '') then
    begin
      AError := 'Missing required non-empty field: entry_node_id';
      Exit;
    end;
    ASpec.EntryNodeId := Trim(ASpec.EntryNodeId);

    NodesArr := RootObj.GetValue('nodes') as TJSONArray;
    if (NodesArr = nil) or (NodesArr.Count = 0) then
    begin
      AError := 'Flow JSON must define at least one node in "nodes"';
      Exit;
    end;

    SetLength(ASpec.Nodes, NodesArr.Count);
    for I := 0 to NodesArr.Count - 1 do
    begin
      if not (NodesArr.Items[I] is TJSONObject) then
      begin
        AError := Format('nodes[%d] must be an object', [I]);
        Exit;
      end;
      NodeObj := TJSONObject(NodesArr.Items[I]);
      NodeSpec := Default(THbGuidedNodeSpec);

      if (not NodeObj.TryGetValue<string>('node_id', NodeIdStr)) or
         (Trim(NodeIdStr) = '') then
      begin
        AError := Format('nodes[%d] missing required non-empty node_id', [I]);
        Exit;
      end;
      NodeSpec.NodeId := Trim(NodeIdStr);
      if NodeIds.ContainsKey(LowerCase(NodeSpec.NodeId)) then
      begin
        AError := Format('Duplicate node_id "%s"', [NodeSpec.NodeId]);
        Exit;
      end;
      NodeIds.Add(LowerCase(NodeSpec.NodeId), True);

      if (not NodeObj.TryGetValue<string>('card_title', NodeSpec.CardTitle)) or
         (Trim(NodeSpec.CardTitle) = '') then
      begin
        AError := Format('Node "%s" missing required card_title', [NodeSpec.NodeId]);
        Exit;
      end;
      NodeObj.TryGetValue<string>('card_summary', NodeSpec.CardSummary);
      NodeObj.TryGetValue<string>('card_detail', NodeSpec.CardDetail);

      NodeSpec.AllowRegenerate := True;
      if NodeObj.TryGetValue<Boolean>('allow_regenerate', BVal) then
        NodeSpec.AllowRegenerate := BVal;
      NodeSpec.AllowFreeInput := True;
      if NodeObj.TryGetValue<Boolean>('allow_free_input', BVal) then
        NodeSpec.AllowFreeInput := BVal;
      NodeSpec.AllowBack := True;
      if NodeObj.TryGetValue<Boolean>('allow_back', BVal) then
        NodeSpec.AllowBack := BVal;
      NodeSpec.IsTerminal := False;
      if NodeObj.TryGetValue<Boolean>('is_terminal', BVal) then
        NodeSpec.IsTerminal := BVal;

      ChoicesArr := NodeObj.GetValue('choices') as TJSONArray;
      if ChoicesArr <> nil then
      begin
        SetLength(NodeSpec.Choices, ChoicesArr.Count);
        UsedKeys := TDictionary<Integer, Boolean>.Create;
        try
          for J := 0 to ChoicesArr.Count - 1 do
          begin
            if not (ChoicesArr.Items[J] is TJSONObject) then
            begin
              AError := Format('Node "%s" choices[%d] must be an object', [NodeSpec.NodeId, J]);
              Exit;
            end;
            ChoiceObj := TJSONObject(ChoicesArr.Items[J]);
            ChoiceSpec := Default(THbGuidedChoiceSpec);

            if (not ChoiceObj.TryGetValue<Integer>('key', K)) or (K < 1) or (K > 7) then
            begin
              AError := Format('Node "%s" choices[%d] key must be in range 1..7', [NodeSpec.NodeId, J]);
              Exit;
            end;
            if UsedKeys.ContainsKey(K) then
            begin
              AError := Format('Node "%s" has duplicate choice key %d', [NodeSpec.NodeId, K]);
              Exit;
            end;
            UsedKeys.Add(K, True);
            ChoiceSpec.Key := K;

            if (not ChoiceObj.TryGetValue<string>('label', ChoiceSpec.ChoiceLabel)) or
               (Trim(ChoiceSpec.ChoiceLabel) = '') then
            begin
              AError := Format('Node "%s" choice key %d missing required label', [NodeSpec.NodeId, K]);
              Exit;
            end;
            ChoiceObj.TryGetValue<string>('description', ChoiceSpec.Description);
            ChoiceObj.TryGetValue<Boolean>('recommended', ChoiceSpec.Recommended);
            ChoiceObj.TryGetValue<string>('next_node_id', ChoiceSpec.NextNodeId);
            ChoiceSpec.NextNodeId := Trim(ChoiceSpec.NextNodeId);
            ChoiceObj.TryGetValue<string>('emit_action_id', ChoiceSpec.EmitActionId);
            ChoiceSpec.EmitActionId := Trim(ChoiceSpec.EmitActionId);
            ChoiceSpec.EmitPayloadJson := ExtractJsonFieldAsString(ChoiceObj, 'emit_payload');
            NodeSpec.Choices[J] := ChoiceSpec;
          end;
        finally
          UsedKeys.Free;
        end;
      end;

      ASpec.Nodes[I] := NodeSpec;
    end;

    if not NodeIds.ContainsKey(LowerCase(ASpec.EntryNodeId)) then
    begin
      AError := Format('entry_node_id "%s" does not match any node in "nodes"', [ASpec.EntryNodeId]);
      Exit;
    end;

    for I := 0 to High(ASpec.Nodes) do
      for J := 0 to High(ASpec.Nodes[I].Choices) do
        if (ASpec.Nodes[I].Choices[J].NextNodeId <> '') and
           (not NodeIds.ContainsKey(LowerCase(ASpec.Nodes[I].Choices[J].NextNodeId))) then
        begin
          AError := Format('Node "%s" choice %d points to unknown next_node_id "%s"',
            [ASpec.Nodes[I].NodeId, ASpec.Nodes[I].Choices[J].Key,
             ASpec.Nodes[I].Choices[J].NextNodeId]);
          Exit;
        end;

    Result := True;
  finally
    NodeIds.Free;
    RootObj.Free;
  end;
end;

{ THbGuidedSessionState }

function THbGuidedSessionState.ToJson: string;
var
  Obj, StepObj: TJSONObject;
  StepsArr, BackArr: TJSONArray;
  I: Integer;
begin
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('session_key', SessionKey);
    Obj.AddPair('feature_id', FeatureId);
    Obj.AddPair('flow_id', FlowId);
    Obj.AddPair('current_node_id', CurrentNodeId);
    Obj.AddPair('candidate_offset', TJSONNumber.Create(CandidateOffset));
    Obj.AddPair('regenerate_count', TJSONNumber.Create(RegenerateCount));
    Obj.AddPair('completed', TJSONBool.Create(Completed));

    StepsArr := TJSONArray.Create;
    for I := 0 to High(Steps) do
    begin
      StepObj := TJSONObject.Create;
      StepObj.AddPair('card_id', Steps[I].CardId);
      StepObj.AddPair('node_id', Steps[I].NodeId);
      StepObj.AddPair('title', Steps[I].Title);
      StepObj.AddPair('summary', Steps[I].Summary);
      StepObj.AddPair('detail', Steps[I].Detail);
      StepObj.AddPair('selected_key', TJSONNumber.Create(Steps[I].SelectedKey));
      StepObj.AddPair('selected_text', Steps[I].SelectedText);
      StepObj.AddPair('action_id', Steps[I].ActionId);
      StepObj.AddPair('payload_json', Steps[I].PayloadJson);
      StepObj.AddPair('timestamp_utc', Steps[I].TimestampUtc);
      StepObj.AddPair('is_completed', TJSONBool.Create(Steps[I].IsCompleted));
      StepsArr.AddElement(StepObj);
    end;
    Obj.AddPair('steps', StepsArr);

    BackArr := TJSONArray.Create;
    for I := 0 to High(BackStack) do
      BackArr.Add(BackStack[I]);
    Obj.AddPair('back_stack', BackArr);

    Result := Obj.ToJSON;
  finally
    Obj.Free;
  end;
end;

class function THbGuidedSessionState.FromJson(const AJson: string;
  out AState: THbGuidedSessionState): Boolean;
var
  Val: TJSONValue;
  Obj, StepObj: TJSONObject;
  StepsArr, BackArr: TJSONArray;
  I: Integer;
begin
  AState := Default(THbGuidedSessionState);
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
    Obj.TryGetValue<string>('session_key', AState.SessionKey);
    Obj.TryGetValue<string>('feature_id', AState.FeatureId);
    Obj.TryGetValue<string>('flow_id', AState.FlowId);
    Obj.TryGetValue<string>('current_node_id', AState.CurrentNodeId);
    Obj.TryGetValue<Integer>('candidate_offset', AState.CandidateOffset);
    Obj.TryGetValue<Integer>('regenerate_count', AState.RegenerateCount);
    Obj.TryGetValue<Boolean>('completed', AState.Completed);

    StepsArr := Obj.GetValue('steps') as TJSONArray;
    if StepsArr <> nil then
    begin
      SetLength(AState.Steps, StepsArr.Count);
      for I := 0 to StepsArr.Count - 1 do
      begin
        if StepsArr.Items[I] is TJSONObject then
        begin
          StepObj := TJSONObject(StepsArr.Items[I]);
          StepObj.TryGetValue<string>('card_id', AState.Steps[I].CardId);
          StepObj.TryGetValue<string>('node_id', AState.Steps[I].NodeId);
          StepObj.TryGetValue<string>('title', AState.Steps[I].Title);
          StepObj.TryGetValue<string>('summary', AState.Steps[I].Summary);
          StepObj.TryGetValue<string>('detail', AState.Steps[I].Detail);
          StepObj.TryGetValue<Integer>('selected_key', AState.Steps[I].SelectedKey);
          StepObj.TryGetValue<string>('selected_text', AState.Steps[I].SelectedText);
          StepObj.TryGetValue<string>('action_id', AState.Steps[I].ActionId);
          StepObj.TryGetValue<string>('payload_json', AState.Steps[I].PayloadJson);
          StepObj.TryGetValue<string>('timestamp_utc', AState.Steps[I].TimestampUtc);
          StepObj.TryGetValue<Boolean>('is_completed', AState.Steps[I].IsCompleted);
        end;
      end;
    end;

    BackArr := Obj.GetValue('back_stack') as TJSONArray;
    if BackArr <> nil then
    begin
      SetLength(AState.BackStack, BackArr.Count);
      for I := 0 to BackArr.Count - 1 do
        AState.BackStack[I] := BackArr.Items[I].Value;
    end;

    Result := Trim(AState.FeatureId) <> '';
  finally
    Obj.Free;
  end;
end;

{ THbGuidedSessionStore }

constructor THbGuidedSessionStore.Create(const AConfig: IDeepBaseConfig;
  AEncryptPayload: Boolean);
begin
  inherited Create;
  FConfig := AConfig;
  FMemoryStore := TDictionary<string, string>.Create;
  FEncryptPayload := AEncryptPayload;
end;

destructor THbGuidedSessionStore.Destroy;
begin
  FMemoryStore.Free;
  inherited Destroy;
end;

function THbGuidedSessionStore.ConfigKeyFor(const ASessionKey: string): string;
begin
  Result := C_GUIDED_FLOW_SESSION_PREFIX + Trim(ASessionKey);
end;

function THbGuidedSessionStore.ReadRaw(const AKey: string): string;
begin
  if Assigned(FConfig) then
    Result := FConfig.GetConfig(AKey, '')
  else if not FMemoryStore.TryGetValue(AKey, Result) then
    Result := '';
end;

procedure THbGuidedSessionStore.WriteRaw(const AKey, AValue: string);
begin
  if Assigned(FConfig) then
    FConfig.SetConfig(AKey, AValue, C_GUIDED_FLOW_CONFIG_CATEGORY)
  else
    FMemoryStore.AddOrSetValue(AKey, AValue);
end;

procedure THbGuidedSessionStore.DeleteRaw(const AKey: string);
begin
  if Assigned(FConfig) then
    FConfig.DeleteConfig(AKey)
  else
    FMemoryStore.Remove(AKey);
end;

function THbGuidedSessionStore.RawExists(const AKey: string): Boolean;
begin
  if Assigned(FConfig) then
    Result := FConfig.ConfigExists(AKey)
  else
    Result := FMemoryStore.ContainsKey(AKey);
end;

procedure THbGuidedSessionStore.SaveSession(const AState: THbGuidedSessionState);
var
  Key, JsonText, StoredText: string;
  Sec: TDeepBaseSecurity;
  EncBytes: TBytes;
begin
  if Trim(AState.SessionKey) = '' then
    raise EHbGuidedFlowException.Create('SessionKey cannot be empty');

  Key := ConfigKeyFor(AState.SessionKey);
  JsonText := AState.ToJson;
  if FEncryptPayload then
  begin
    Sec := TDeepBaseSecurity.Create(nil, nil);
    try
      EncBytes := Sec.ProtectString(JsonText);
      StoredText := C_GUIDED_FLOW_ENC_PREFIX +
        TNetEncoding.Base64.EncodeBytesToString(EncBytes);
    finally
      Sec.Free;
    end;
  end
  else
    StoredText := JsonText;

  WriteRaw(Key, StoredText);
end;

function THbGuidedSessionStore.LoadSession(const ASessionKey: string;
  out AState: THbGuidedSessionState): Boolean;
var
  Key, RawText, JsonText: string;
  Sec: TDeepBaseSecurity;
  EncBytes: TBytes;
begin
  AState := Default(THbGuidedSessionState);
  Result := False;
  if Trim(ASessionKey) = '' then
    Exit;

  Key := ConfigKeyFor(ASessionKey);
  if not RawExists(Key) then
    Exit;

  RawText := ReadRaw(Key);
  if RawText = '' then
    Exit;

  if RawText.StartsWith(C_GUIDED_FLOW_ENC_PREFIX) then
  begin
    Sec := TDeepBaseSecurity.Create(nil, nil);
    try
      EncBytes := TNetEncoding.Base64.DecodeStringToBytes(
        Copy(RawText, Length(C_GUIDED_FLOW_ENC_PREFIX) + 1, MaxInt));
      JsonText := Sec.UnprotectString(EncBytes);
    finally
      Sec.Free;
    end;
  end
  else
    JsonText := RawText;

  Result := THbGuidedSessionState.FromJson(JsonText, AState);
end;

function THbGuidedSessionStore.SessionExists(const ASessionKey: string): Boolean;
begin
  if Trim(ASessionKey) = '' then
    Exit(False);
  Result := RawExists(ConfigKeyFor(ASessionKey));
end;

procedure THbGuidedSessionStore.ResetSession(const ASessionKey: string);
begin
  if Trim(ASessionKey) = '' then
    Exit;
  DeleteRaw(ConfigKeyFor(ASessionKey));
end;

procedure THbGuidedSessionStore.SetEncryptPayload(AValue: Boolean);
begin
  FEncryptPayload := AValue;
end;

end.

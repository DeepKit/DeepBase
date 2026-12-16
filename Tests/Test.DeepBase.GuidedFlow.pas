{ ============================================================================
  Test.DeepBase.GuidedFlow - DUnitX Tests for THbGuidedFeatureFlow

  Verifies WO-20261216-058 Module 2:
  - Declarative JSON Schema v1.0 validation & error diagnostics
  - Composition of THbFacetWaterfall + THbChoiceDeck (0..9 semantics)
  - L0 auto-guide -> L1 silent promotion; L1..L3 direct OnOpenTargetSurface
  - ReplayGuide forcing re-entry regardless of mastery level
  - Keys 1..7 choice traversal, 8 regenerate, 9 free input, 0 back
  - gfmPersistentDialog DB1 persistence across reload + ResetSession clear
  ============================================================================ }

unit Test.DeepBase.GuidedFlow;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Vcl.Forms,
  Vcl.Controls,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Error,
  FireDAC.UI.Intf,
  FireDAC.Phys.Intf,
  FireDAC.Stan.Def,
  FireDAC.Stan.Pool,
  FireDAC.Stan.Async,
  FireDAC.Phys,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs,
  FireDAC.Comp.Client,
  DeepBase.Interfaces,
  DeepBase.Storage.Interfaces,
  DeepBase.Schema,
  DeepBase.Config,
  DeepBase.Persistence.Config.FireDAC,
  DeepBase.FeatureMastery.Types,
  DeepBase.FeatureMastery,
  DeepBase.HB.GuidedFlow.Types,
  DeepBase.VCL.HB.GuidedFlow;

type
  [TestFixture]
  TTestDeepBaseGuidedFlow = class
  private
    FTempDir: string;
    FDbPath: string;
    FConn: TFDConnection;
    FConfig: IDeepBaseConfig;
    FMastery: TFeatureMasteryStore;
    FForm: TForm;
    FFlow: THbGuidedFeatureFlow;

    FLastActionId: string;
    FLastActionPayload: string;
    FLastCompletedFeature: string;
    FLastCompletedJson: string;
    FOpenSurfaceCalls: Integer;
    FLastOpenSurfaceLevel: TFeatureMasteryLevel;
    FRegenerateCalls: Integer;
    FLastFreeInputText: string;

    procedure HandleFlowAction(Sender: TObject; const AFeatureID, AActionID, APayloadJson: string);
    procedure HandleFlowCompleted(Sender: TObject; const AFeatureID, AResultJson: string);
    procedure HandleOpenTargetSurface(Sender: TObject; const AFeatureID: string; ALevel: TFeatureMasteryLevel);
    procedure HandleRegenerateRequested(Sender: TObject; const AFeatureID, ANodeID: string; var Handled: Boolean);
    procedure HandleFreeInputSubmit(Sender: TObject; const AFeatureID, ANodeID, AInputText: string; var Handled: Boolean);

    function BuildSampleGuideJson: string;
    function BuildSampleDialogJson: string;
    procedure CreateEnv;
    procedure DestroyEnv;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_SchemaValidation_RejectsInvalidJsonAndBadLinks;

    [Test]
    procedure Test_L0AutoGuide_ToL1_DirectPenetration_And_ReplayGuide;

    [Test]
    procedure Test_ZeroToNineSemantics_Regenerate_FreeInput_Back_And_Keys;

    [Test]
    procedure Test_PersistentDialog_DB1ReloadAndResetSession;
  end;

implementation

procedure TTestDeepBaseGuidedFlow.HandleFlowAction(Sender: TObject;
  const AFeatureID, AActionID, APayloadJson: string);
begin
  FLastActionId := AActionID;
  FLastActionPayload := APayloadJson;
end;

procedure TTestDeepBaseGuidedFlow.HandleFlowCompleted(Sender: TObject;
  const AFeatureID, AResultJson: string);
begin
  FLastCompletedFeature := AFeatureID;
  FLastCompletedJson := AResultJson;
end;

procedure TTestDeepBaseGuidedFlow.HandleOpenTargetSurface(Sender: TObject;
  const AFeatureID: string; ALevel: TFeatureMasteryLevel);
begin
  Inc(FOpenSurfaceCalls);
  FLastOpenSurfaceLevel := ALevel;
end;

procedure TTestDeepBaseGuidedFlow.HandleRegenerateRequested(Sender: TObject;
  const AFeatureID, ANodeID: string; var Handled: Boolean);
begin
  Inc(FRegenerateCalls);
  Handled := False;
end;

procedure TTestDeepBaseGuidedFlow.HandleFreeInputSubmit(Sender: TObject;
  const AFeatureID, ANodeID, AInputText: string; var Handled: Boolean);
begin
  FLastFreeInputText := AInputText;
  Handled := False;
end;

function TTestDeepBaseGuidedFlow.BuildSampleGuideJson: string;
begin
  Result :=
    '{' +
    '  "flow_id": "flow.workbench.setup",' +
    '  "feature_id": "feat.workbench_setup",' +
    '  "mode": "feature_guide",' +
    '  "entry_node_id": "step_scope",' +
    '  "nodes": [' +
    '    {' +
    '      "node_id": "step_scope",' +
    '      "card_title": "选择工作场景",' +
    '      "card_summary": "决定默认工具面板布局",' +
    '      "allow_regenerate": true,' +
    '      "allow_free_input": true,' +
    '      "allow_back": false,' +
    '      "choices": [' +
    '        {"key": 1, "label": "轻量整理", "description": "聚焦基础编辑工具", "recommended": true, "next_node_id": "step_confirm"},' +
    '        {"key": 2, "label": "深度编排", "description": "展开全量结构视图", "next_node_id": "step_confirm"}' +
    '      ]' +
    '    },' +
    '    {' +
    '      "node_id": "step_confirm",' +
    '      "card_title": "确认启用配置",' +
    '      "card_summary": "写入偏好后自动生效",' +
    '      "allow_regenerate": false,' +
    '      "allow_free_input": false,' +
    '      "allow_back": true,' +
    '      "is_terminal": true,' +
    '      "choices": [' +
    '        {"key": 1, "label": "立即应用", "emit_action_id": "apply_preset", "emit_payload": {"preset": "clean"}}' +
    '      ]' +
    '    }' +
    '  ]' +
    '}';
end;

function TTestDeepBaseGuidedFlow.BuildSampleDialogJson: string;
begin
  Result :=
    '{' +
    '  "flow_id": "flow.companion.chat",' +
    '  "feature_id": "feat.companion_dialog",' +
    '  "mode": "persistent_dialog",' +
    '  "entry_node_id": "turn_1",' +
    '  "nodes": [' +
    '    {' +
    '      "node_id": "turn_1",' +
    '      "card_title": "第 1 轮梳理",' +
    '      "card_summary": "确认当前目标",' +
    '      "choices": [' +
    '        {"key": 1, "label": "继续细化", "next_node_id": "turn_2"}' +
    '      ]' +
    '    },' +
    '    {' +
    '      "node_id": "turn_2",' +
    '      "card_title": "第 2 轮收敛",' +
    '      "card_summary": "收敛执行方案",' +
    '      "allow_back": true,' +
    '      "choices": [' +
    '        {"key": 1, "label": "生成摘要", "emit_action_id": "emit_summary"}' +
    '      ]' +
    '    }' +
    '  ]' +
    '}';
end;

procedure TTestDeepBaseGuidedFlow.CreateEnv;
var
  Storage: IConfigStorage;
begin
  FConn := TFDConnection.Create(nil);
  FConn.DriverName := 'SQLite';
  FConn.Params.Values['Database'] := FDbPath;
  FConn.Params.Values['BusyTimeout'] := '5000';
  FConn.LoginPrompt := False;
  FConn.Connected := True;
  FConn.ExecSQL(SQL_TIER0_SETTINGS);

  Storage := CreateConfigStorage(FConn);
  FConfig := TDeepBaseConfig.Create(Storage, nil);
  FMastery := TFeatureMasteryStore.Create(FConfig);

  FForm := TForm.CreateNew(nil);
  FForm.Position := poDesigned;
  FForm.Left := -32000;
  FForm.Top := -32000;
  FForm.ClientWidth := 820;
  FForm.ClientHeight := 640;
  FForm.Visible := False;

  FFlow := THbGuidedFeatureFlow.Create(FForm);
  FFlow.Parent := FForm;
  FFlow.Align := alClient;
  FFlow.BindStores(FMastery, FConfig, False);
  FFlow.OnFlowAction := HandleFlowAction;
  FFlow.OnFlowCompleted := HandleFlowCompleted;
  FFlow.OnOpenTargetSurface := HandleOpenTargetSurface;
  FFlow.OnRegenerateRequested := HandleRegenerateRequested;
  FFlow.OnFreeInputSubmit := HandleFreeInputSubmit;
end;

procedure TTestDeepBaseGuidedFlow.DestroyEnv;
begin
  FFlow := nil;
  FreeAndNil(FForm);
  FreeAndNil(FMastery);
  FConfig := nil;
  if Assigned(FConn) then
  begin
    try
      FConn.Connected := False;
    except
    end;
    FreeAndNil(FConn);
  end;
end;

procedure TTestDeepBaseGuidedFlow.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    Format('DeepBase_GuidedFlowTest_%d_%d', [GetCurrentProcessId, GetTickCount]));
  ForceDirectories(FTempDir);
  FDbPath := TPath.Combine(FTempDir, 'guidedflow_cfg.sqlite');

  FLastActionId := '';
  FLastActionPayload := '';
  FLastCompletedFeature := '';
  FLastCompletedJson := '';
  FOpenSurfaceCalls := 0;
  FLastOpenSurfaceLevel := fmlNew;
  FRegenerateCalls := 0;
  FLastFreeInputText := '';

  CreateEnv;
end;

procedure TTestDeepBaseGuidedFlow.TearDown;
begin
  DestroyEnv;
  if DirectoryExists(FTempDir) then
  try
    TDirectory.Delete(FTempDir, True);
  except
  end;
end;

procedure TTestDeepBaseGuidedFlow.Test_SchemaValidation_RejectsInvalidJsonAndBadLinks;
var
  Spec: THbGuidedFlowSpec;
  Err: string;
begin
  Assert.IsFalse(THbGuidedFlowSpec.ParseJson('', Spec, Err));
  Assert.AreNotEqual('', Err);

  Assert.IsFalse(THbGuidedFlowSpec.ParseJson('{"feature_id":"x"}', Spec, Err));
  Assert.Contains(Err, 'flow_id');

  // Out-of-range choice key 8 must be rejected (1..7 reserved for contextual choices)
  Assert.IsFalse(THbGuidedFlowSpec.ParseJson(
    '{"flow_id":"f1","feature_id":"x","entry_node_id":"n1","nodes":[' +
    '{"node_id":"n1","card_title":"T","choices":[{"key":8,"label":"Bad"}]}]}',
    Spec, Err));
  Assert.Contains(Err, '1..7');

  // Broken next_node_id target
  Assert.IsFalse(THbGuidedFlowSpec.ParseJson(
    '{"flow_id":"f1","feature_id":"x","entry_node_id":"n1","nodes":[' +
    '{"node_id":"n1","card_title":"T","choices":[{"key":1,"label":"Go","next_node_id":"missing"}]}]}',
    Spec, Err));
  Assert.Contains(Err, 'missing');
end;

procedure TTestDeepBaseGuidedFlow.Test_L0AutoGuide_ToL1_DirectPenetration_And_ReplayGuide;
begin
  FFlow.RegisterFlowJson('feat.workbench_setup', BuildSampleGuideJson);
  Assert.IsTrue(FFlow.HasFlow('feat.workbench_setup'));

  // L0 open starts guide automatically without triggering OnOpenTargetSurface
  FFlow.OpenFeature('feat.workbench_setup');
  Assert.IsTrue(FFlow.HasActiveFlow);
  Assert.AreEqual('step_scope', FFlow.CurrentNodeId);
  Assert.AreEqual(0, FOpenSurfaceCalls);
  Assert.AreEqual(1, FFlow.GetStepCount);
  Assert.AreEqual(1, Integer(FFlow.Waterfall.Items.Count));

  // Select choice 1 -> transitions to step_confirm
  FFlow.ChoiceDeck.SelectKey(1);
  Assert.AreEqual('step_confirm', FFlow.CurrentNodeId);
  Assert.AreEqual(2, FFlow.GetStepCount);

  // Terminal choice 1 -> emits action, completes flow, promotes L0 -> L1
  FFlow.ChoiceDeck.SelectKey(1);
  Assert.IsFalse(FFlow.HasActiveFlow);
  Assert.AreEqual('apply_preset', FLastActionId);
  Assert.Contains(FLastActionPayload, 'clean');
  Assert.AreEqual('feat.workbench_setup', FLastCompletedFeature);
  Assert.AreEqual(Ord(fmlBeginner), Ord(FMastery.GetLevel('feat.workbench_setup')));

  // Second OpenFeature at L1 must penetrate directly to OnOpenTargetSurface
  FFlow.OpenFeature('feat.workbench_setup');
  Assert.AreEqual(1, FOpenSurfaceCalls);
  Assert.AreEqual(Ord(fmlBeginner), Ord(FLastOpenSurfaceLevel));
  Assert.IsFalse(FFlow.HasActiveFlow);

  // ReplayGuide forces interactive waterfall+0..9 guide again
  FFlow.ReplayGuide('feat.workbench_setup');
  Assert.IsTrue(FFlow.HasActiveFlow);
  Assert.AreEqual('step_scope', FFlow.CurrentNodeId);
end;

procedure TTestDeepBaseGuidedFlow.Test_ZeroToNineSemantics_Regenerate_FreeInput_Back_And_Keys;
var
  Key: Word;
begin
  FFlow.RegisterFlowJson('feat.workbench_setup', BuildSampleGuideJson);
  FFlow.OpenFeature('feat.workbench_setup');

  // Key '8' -> regenerate candidate hook
  Key := Ord('8');
  Assert.IsTrue(FFlow.HandleGuideKey(Key, []));
  Assert.AreEqual(1, FRegenerateCalls);
  Assert.AreEqual(1, FFlow.RegenerateCount);

  // Key '9' / SubmitFreeInput -> updates current waterfall step with custom input
  FFlow.ChoiceDeck.SubmitFreeInput('保留精简侧栏并开启双列预览');
  Assert.AreEqual('保留精简侧栏并开启双列预览', FLastFreeInputText);
  Assert.AreEqual(1, FFlow.GetStepCount);
  Assert.AreEqual(9, FFlow.GetStepsSnapshot[0].SelectedKey);
  Assert.AreEqual('保留精简侧栏并开启双列预览', FFlow.GetStepsSnapshot[0].SelectedText);

  // Key '1' -> advance to step_confirm, then Key '0' -> back to step_scope
  Key := Ord('1');
  Assert.IsTrue(FFlow.HandleGuideKey(Key, []));
  Assert.AreEqual('step_confirm', FFlow.CurrentNodeId);
  Assert.AreEqual(2, FFlow.GetStepCount);

  Key := Ord('0');
  Assert.IsTrue(FFlow.HandleGuideKey(Key, []));
  Assert.AreEqual('step_scope', FFlow.CurrentNodeId);
  Assert.AreEqual(1, FFlow.GetStepCount);
end;

procedure TTestDeepBaseGuidedFlow.Test_PersistentDialog_DB1ReloadAndResetSession;
var
  StepsBefore: Integer;
begin
  FFlow.EncryptSession := True;
  FFlow.RegisterFlowJson('feat.companion_dialog', BuildSampleDialogJson);
  FFlow.OpenPersistentDialog('feat.companion_dialog', 'sess.unit.alpha');
  Assert.AreEqual('turn_1', FFlow.CurrentNodeId);

  // Advance dialog to turn_2 and capture step count
  FFlow.ChoiceDeck.SelectKey(1);
  Assert.AreEqual('turn_2', FFlow.CurrentNodeId);
  StepsBefore := FFlow.GetStepCount;
  Assert.AreEqual(2, StepsBefore);

  // Tear down form + DB1 and recreate fresh instance
  DestroyEnv;
  CreateEnv;
  FFlow.EncryptSession := True;
  FFlow.RegisterFlowJson('feat.companion_dialog', BuildSampleDialogJson);
  FFlow.OpenPersistentDialog('feat.companion_dialog', 'sess.unit.alpha');

  Assert.AreEqual('turn_2', FFlow.CurrentNodeId,
    'Persistent dialog must resume exact node from encrypted DB1 snapshot');
  Assert.AreEqual(StepsBefore, FFlow.GetStepCount);

  // ResetSession wipes DB1 completely and rewinds back to entry node
  FFlow.ResetSession('sess.unit.alpha');
  Assert.AreEqual('turn_1', FFlow.CurrentNodeId);
  Assert.AreEqual(1, FFlow.GetStepCount);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDeepBaseGuidedFlow);

end.

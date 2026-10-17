{ ============================================================================
  Test.DeepBase.HB.Touchpoint - HB Touchpoint Contract, Registry & Anti-Pollution Tests

  Version: 2.0 (Delphi 13.1 on Win64 / DUnitX)
  Description: Verification of IHbTouchpoint, TTouchEvidence, THbTouchpointLevel,
               THbTouchpointEngine sampling policies, Grid aggregations,
               State slot registration with audit log, and Core anti-pollution text scanning.
               Complies with WO-20260904-001 Task C1.
  ============================================================================ }

unit Test.DeepBase.HB.Touchpoint;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Forms,
  DUnitX.TestFramework,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.HB.StateSlot.Types,
  DeepBase.HB.Runtime,
  DeepBase.HB.FourSelf.Metrics,
  DeepBase.HB.FourSelf.Evolution,
  DeepBase.HB.FourSelf.Scoring,
  DeepBase.HB.Voice.Types,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Dialogs,
  DeepBase.VCL.HB.Voice,
  DeepBase.VCL.HB.Waterfall,
  DeepBase.VCL.HB.Choice,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.CommandPalette;

type
  /// <summary>
  /// Mock Touchpoint implementation for contract verification
  /// </summary>
  TMockTouchpoint = class(TInterfacedObject, IHbTouchpoint)
  private
    FId: string;
    FSurfaceId: string;
    FLevel: THbTouchpointLevel;
    FBeforeState: string;
    FAction: string;
    FAfterState: string;
    FMeasure: TMetricDefinition;
    FNextActionExecuted: Boolean;
    FFallbackActionExecuted: Boolean;
  public
    constructor Create(const AId, ASurface: string; ALevel: THbTouchpointLevel;
      const ABefore, AAction, AAfter: string);

    function GetID: string;
    function GetLevel: THbTouchpointLevel;
    function GetBeforeState: string;
    function GetAction: string;
    function GetAfterState: string;
    function GetMeasure: TMetricDefinition;
    function EmitEvidence: TTouchEvidence;
    procedure ExecuteNextAction;
    procedure ExecuteFallbackAction;

    property NextActionExecuted: Boolean read FNextActionExecuted;
    property FallbackActionExecuted: Boolean read FFallbackActionExecuted;
  end;

  /// <summary>
  /// Mock State Slot provider for runtime slot tests
  /// </summary>
  TMockStateSlot = class(TInterfacedObject, IHbStateSlotProvider)
  private
    FSlotId: string;
    FLabel: string;
    FRank: Integer;
  public
    constructor Create(const ASlotId, ALabel: string; ARank: Integer);
    function GetSlotId: string;
    function GetStateLabel: string;
    function GetStateRank: Integer;
  end;

  [TestFixture]
  TTestHbTouchpoint = class
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestTouchpointContract_MethodsAndEvidence;
    [Test]
    procedure TestTouchpointLevel_CriticalFullEvidence;
    [Test]
    procedure TestTouchpointLevel_StandardLightweightEvidence;
    [Test]
    procedure TestTouchpointLevel_UnregisteredZeroCost;
    [Test]
    procedure TestGridAggregation_100kInteractions_ReducesEvidenceVolume;
    [Test]
    procedure TestStateSlot_Register_Override_AuditChain;
    [Test]
    procedure TestAntiPollution_CoreUnitsZeroBusinessEnums;

    // Phase A - Container Touchpoints
    [Test]
    procedure Test_PhaseA_ContainerTouchpoints_VCL;

    // Phase B - FourSelf Metrics & PII Guard
    [Test]
    procedure Test_PhaseB_FourSelfMetrics_ManualTableReproduction;
    [Test]
    procedure Test_PhaseB_PII_MaskingAndZeroAssertion;

    // Phase C - Evolution Diff & Breakpoints
    [Test]
    procedure Test_PhaseC_Evolution_DiffAndBreakpoints;
    [Test]
    procedure Test_PhaseC_Evolution_NegativeSample_NoChange;

    // Phase D - Scoring & Fail-Closed Gate
    [Test]
    procedure Test_PhaseD_Scoring_FailClosed_SmallN;
    [Test]
    procedure Test_PhaseD_Scoring_AntiDarkPattern_Veto;
    [Test]
    procedure Test_PhaseD_Scoring_GateProgression_G1_to_G4;
  end;

implementation

{ TMockTouchpoint }

constructor TMockTouchpoint.Create(const AId, ASurface: string; ALevel: THbTouchpointLevel;
  const ABefore, AAction, AAfter: string);
begin
  inherited Create;
  FId := AId;
  FSurfaceId := ASurface;
  FLevel := ALevel;
  FBeforeState := ABefore;
  FAction := AAction;
  FAfterState := AAfter;
  FNextActionExecuted := False;
  FFallbackActionExecuted := False;

  FMeasure.MetricKey := 'SDR';
  FMeasure.BaseValue := 0.20;
  FMeasure.TargetValue := 0.05;
  FMeasure.AchievedValue := 0.02;
end;

function TMockTouchpoint.GetID: string;
begin
  Result := FId;
end;

function TMockTouchpoint.GetLevel: THbTouchpointLevel;
begin
  Result := FLevel;
end;

function TMockTouchpoint.GetBeforeState: string;
begin
  Result := FBeforeState;
end;

function TMockTouchpoint.GetAction: string;
begin
  Result := FAction;
end;

function TMockTouchpoint.GetAfterState: string;
begin
  Result := FAfterState;
end;

function TMockTouchpoint.GetMeasure: TMetricDefinition;
begin
  Result := FMeasure;
end;

function TMockTouchpoint.EmitEvidence: TTouchEvidence;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.TouchpointId := FId;
  Result.SurfaceId := FSurfaceId;
  Result.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
  Result.DwellTimeMs := 850;
  Result.Success := True;
  Result.BeforeState := FBeforeState;
  Result.AfterState := FAfterState;
  Result.ActionType := FAction;
  Result.ExitPosition := '';
  Result.ErrorCode := 0;
  Result.SupportDeflected := True;
end;

procedure TMockTouchpoint.ExecuteNextAction;
begin
  FNextActionExecuted := True;
end;

procedure TMockTouchpoint.ExecuteFallbackAction;
begin
  FFallbackActionExecuted := True;
end;

{ TMockStateSlot }

constructor TMockStateSlot.Create(const ASlotId, ALabel: string; ARank: Integer);
begin
  inherited Create;
  FSlotId := ASlotId;
  FLabel := ALabel;
  FRank := ARank;
end;

function TMockStateSlot.GetSlotId: string;
begin
  Result := FSlotId;
end;

function TMockStateSlot.GetStateLabel: string;
begin
  Result := FLabel;
end;

function TMockStateSlot.GetStateRank: Integer;
begin
  Result := FRank;
end;

{ TTestHbTouchpoint }

procedure TTestHbTouchpoint.Setup;
begin
  THbTouchpointEngine.Instance.Reset;
  THbRuntime.ResetRegistry;
end;

procedure TTestHbTouchpoint.TearDown;
begin
  THbTouchpointEngine.Instance.Reset;
  THbRuntime.ResetRegistry;
end;

procedure TTestHbTouchpoint.TestTouchpointContract_MethodsAndEvidence;
var
  Tp: IHbTouchpoint;
  MockTp: TMockTouchpoint;
  Ev: TTouchEvidence;
  Measure: TMetricDefinition;
begin
  MockTp := TMockTouchpoint.Create('tp_mock_1', 'frm_mock', tlCritical, 'Browsing', 'Confirm', 'StateCompleted');
  Tp := MockTp;

  Assert.AreEqual('tp_mock_1', Tp.GetID);
  Assert.AreEqual(Ord(tlCritical), Ord(Tp.GetLevel));
  Assert.AreEqual('Browsing', Tp.GetBeforeState);
  Assert.AreEqual('Confirm', Tp.GetAction);
  Assert.AreEqual('StateCompleted', Tp.GetAfterState);

  Measure := Tp.GetMeasure;
  Assert.AreEqual('SDR', Measure.MetricKey);
  Assert.AreEqual(0.20, Measure.BaseValue, 0.001);
  Assert.AreEqual(0.05, Measure.TargetValue, 0.001);

  Ev := Tp.EmitEvidence;
  Assert.AreEqual('tp_mock_1', Ev.TouchpointId);
  Assert.AreEqual('frm_mock', Ev.SurfaceId);
  Assert.AreEqual(Cardinal(850), Ev.DwellTimeMs);
  Assert.IsTrue(Ev.Success);
  Assert.AreEqual('Browsing', Ev.BeforeState);
  Assert.AreEqual('StateCompleted', Ev.AfterState);
  Assert.AreEqual('Confirm', Ev.ActionType);
  Assert.AreEqual(0, Ev.ErrorCode);
  Assert.IsTrue(Ev.SupportDeflected);

  Tp.ExecuteNextAction;
  Assert.IsTrue(MockTp.NextActionExecuted);

  Tp.ExecuteFallbackAction;
  Assert.IsTrue(MockTp.FallbackActionExecuted);
end;

procedure TTestHbTouchpoint.TestTouchpointLevel_CriticalFullEvidence;
var
  Engine: THbTouchpointEngine;
  EvIn, EvOut: TTouchEvidence;
begin
  Engine := THbTouchpointEngine.Instance;
  Engine.RegisterTouchpoint('tp_crit_order', tlCritical, 'frm_checkout', 'Paid');
  Assert.IsTrue(Engine.IsRegistered('tp_crit_order'));

  FillChar(EvIn, SizeOf(EvIn), 0);
  EvIn.TouchpointId := 'tp_crit_order';
  EvIn.SurfaceId := 'frm_checkout';
  EvIn.TimestampUtc := 1700000000000;
  EvIn.DwellTimeMs := 3400;
  EvIn.Success := True;
  EvIn.BeforeState := 'Unpaid';
  EvIn.AfterState := 'Paid';
  EvIn.ActionType := 'SubmitPayment';
  EvIn.ExitPosition := 'None';
  EvIn.ErrorCode := 0;
  EvIn.SupportDeflected := True;

  Assert.IsTrue(Engine.EmitEvidence(EvIn));
  Assert.AreEqual(1, Engine.GetBufferedCount);

  Assert.IsTrue(Engine.ReadEvidence(EvOut));
  Assert.AreEqual('tp_crit_order', EvOut.TouchpointId);
  Assert.AreEqual('frm_checkout', EvOut.SurfaceId);
  Assert.AreEqual(Int64(1700000000000), EvOut.TimestampUtc);
  Assert.AreEqual(Cardinal(3400), EvOut.DwellTimeMs);
  Assert.IsTrue(EvOut.Success);
  Assert.AreEqual('Unpaid', EvOut.BeforeState);
  Assert.AreEqual('Paid', EvOut.AfterState);
  Assert.AreEqual('SubmitPayment', EvOut.ActionType);
  Assert.AreEqual('None', EvOut.ExitPosition);
  Assert.AreEqual(0, EvOut.ErrorCode);
  Assert.IsTrue(EvOut.SupportDeflected);
end;

procedure TTestHbTouchpoint.TestTouchpointLevel_StandardLightweightEvidence;
var
  Engine: THbTouchpointEngine;
  EvIn, EvOut: TTouchEvidence;
begin
  Engine := THbTouchpointEngine.Instance;
  Engine.RegisterTouchpoint('tp_std_filter', tlStandard, 'frm_list', 'Filtered');
  Assert.IsTrue(Engine.IsRegistered('tp_std_filter'));

  FillChar(EvIn, SizeOf(EvIn), 0);
  EvIn.TouchpointId := 'tp_std_filter';
  EvIn.SurfaceId := 'frm_list';
  EvIn.TimestampUtc := 1700000001000;
  EvIn.DwellTimeMs := 1200;
  EvIn.Success := True;
  EvIn.BeforeState := 'All';
  EvIn.AfterState := 'Filtered';
  EvIn.ActionType := 'ChipToggle';
  EvIn.ExitPosition := 'Tab2';
  EvIn.ErrorCode := 0;
  EvIn.SupportDeflected := True;

  Assert.IsTrue(Engine.EmitEvidence(EvIn));
  Assert.AreEqual(1, Engine.GetBufferedCount);

  Assert.IsTrue(Engine.ReadEvidence(EvOut));
  // Standard 触点仅保留 TouchpointId, ActionType, TimestampUtc
  Assert.AreEqual('tp_std_filter', EvOut.TouchpointId);
  Assert.AreEqual('ChipToggle', EvOut.ActionType);
  Assert.AreEqual(Int64(1700000001000), EvOut.TimestampUtc);
  // 其余字段必须为默认零/空值（轻量开销保障）
  Assert.AreEqual('', EvOut.BeforeState);
  Assert.AreEqual('', EvOut.AfterState);
  Assert.AreEqual(Cardinal(0), EvOut.DwellTimeMs);
  Assert.AreEqual(0, EvOut.ErrorCode);
  Assert.IsFalse(EvOut.SupportDeflected);
end;

procedure TTestHbTouchpoint.TestTouchpointLevel_UnregisteredZeroCost;
var
  Engine: THbTouchpointEngine;
  EvIn: TTouchEvidence;
begin
  Engine := THbTouchpointEngine.Instance;
  FillChar(EvIn, SizeOf(EvIn), 0);
  EvIn.TouchpointId := 'tp_non_registered_button';
  EvIn.ActionType := 'Click';

  Assert.IsFalse(Engine.EmitEvidence(EvIn));
  Assert.AreEqual(0, Engine.GetBufferedCount);
end;

procedure TTestHbTouchpoint.TestGridAggregation_100kInteractions_ReducesEvidenceVolume;
var
  Engine: THbTouchpointEngine;
  I: Integer;
  Count: Integer;
begin
  Engine := THbTouchpointEngine.Instance;
  Engine.RegisterTouchpoint('tp_datagrid', tlStandard, 'frm_main', 'DataExplored');
  Engine.AggregationThreshold := 50;

  for I := 1 to 100000 do
    Engine.RecordGridInteraction('tp_datagrid', 'frm_main', 'RowSelect', True);

  Engine.FlushGridAggregations;
  Count := Engine.GetBufferedCount;

  // 100,000 次交互以 N=50 聚合，必须产生恰好 2000 条聚合证据 (<= ceil(100000/50))
  Assert.IsTrue(Count <= 2000, Format('Expected <= 2000 aggregated evidences, but got %d', [Count]));
  Assert.AreEqual(2000, Count);
end;

procedure TTestHbTouchpoint.TestStateSlot_Register_Override_AuditChain;
var
  Slot1, Slot2, Retrieved: IHbStateSlotProvider;
  SlotIds: TArray<string>;
  Audit: TArray<THbStateSlotAuditRecord>;
begin
  THbRuntime.ResetRegistry;

  Slot1 := TMockStateSlot.Create('business', 'PendingReview', 1);
  THbRuntime.RegisterStateSlot('WO-20260904-001', Slot1);

  SlotIds := THbRuntime.GetRegisteredSlotIds;
  Assert.AreEqual(1, Integer(Length(SlotIds)));
  Assert.AreEqual('business', SlotIds[0]);

  Retrieved := THbRuntime.GetStateSlot('business');
  Assert.IsNotNull(Retrieved);
  Assert.AreEqual('PendingReview', Retrieved.GetStateLabel);
  Assert.AreEqual(1, Retrieved.GetStateRank);

  Audit := THbRuntime.GetStateSlotAuditLog;
  Assert.AreEqual(1, Integer(Length(Audit)));
  Assert.AreEqual('WO-20260904-001', Audit[0].WorkOrder);
  Assert.AreEqual('business', Audit[0].SlotId);

  // 重复 SlotId 注册：后注册覆盖并记录审计链，不抛异常
  Slot2 := TMockStateSlot.Create('business', 'Approved', 2);
  THbRuntime.RegisterStateSlot('WO-20260904-002', Slot2);

  Retrieved := THbRuntime.GetStateSlot('business');
  Assert.AreEqual('Approved', Retrieved.GetStateLabel);
  Assert.AreEqual(2, Retrieved.GetStateRank);

  Audit := THbRuntime.GetStateSlotAuditLog;
  Assert.AreEqual(2, Integer(Length(Audit)));
  Assert.AreEqual('WO-20260904-002', Audit[1].WorkOrder);
end;

procedure TTestHbTouchpoint.TestAntiPollution_CoreUnitsZeroBusinessEnums;
var
  CoreDir: string;
  Files: TArray<string>;
  FileName, FileContent: string;
  BannedTokens: TArray<string>;
  BannedToken: string;
  ViolationFound: Boolean;
  Violations: TStringList;
begin
  // 扫描 Core 目录下所有 DeepBase.HB.*.pas 源文件，确保零业务枚举污染
  CoreDir := TPath.Combine(TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)), '..\..\')), 'Core');
  if not TDirectory.Exists(CoreDir) then
    CoreDir := 'D:\_Progs\02Business\DeepBase\Core';

  Assert.IsTrue(TDirectory.Exists(CoreDir), 'Core directory must exist for anti-pollution scan');

  Files := TDirectory.GetFiles(CoreDir, 'DeepBase.HB.*.pas');
  Assert.IsTrue(Length(Files) > 0, 'Must find DeepBase.HB.*.pas files in Core');

  BannedTokens := ['bsNeedFollowUp', 'bsHighValue', 'tsMedium', 'bsCritical', 'bsPendingReview'];
  Violations := TStringList.Create;
  try
    for FileName in Files do
    begin
      FileContent := TFile.ReadAllText(FileName);
      for BannedToken in BannedTokens do
      begin
        if FileContent.Contains(BannedToken) then
          Violations.Add(Format('Unit [%s] contains banned business token [%s]', [TPath.GetFileName(FileName), BannedToken]));
      end;
    end;

    ViolationFound := Violations.Count > 0;
    Assert.IsFalse(ViolationFound, 'Anti-pollution violation detected in Core layer: ' + Violations.Text);
  finally
    Violations.Free;
  end;
end;

procedure TTestHbTouchpoint.Test_PhaseA_ContainerTouchpoints_VCL;
var
  Engine: THbTouchpointEngine;
  Ev: TTouchEvidence;
  Tp: IHbTouchpoint;
  Deck: THbChoiceDeck;
  Waterfall: THbFacetWaterfall;
  Grid: THbDataGrid;
  Palette: THbCommandPalette;
  Items: TArray<THbVoiceFieldItem>;
  ConfirmedCount: Integer;
  Recorded: Boolean;
begin
  Engine := THbTouchpointEngine.Instance;
  Engine.Reset;

  // 1. THbDialog (Level: tlCritical)
  Engine.RegisterTouchpoint('tp_dialog_confirm', tlCritical, 'VclDialog', 'Closed');
  THbDialog.ModalRunner := function(AForm: TForm): TModalResult
  begin
    Result := mrOk;
  end;
  try
    Assert.IsTrue(THbDialog.Confirm('确认标题', '确认文本'));
    Assert.IsTrue(Engine.ReadEvidence(Ev));
    Assert.AreEqual('tp_dialog_confirm', Ev.TouchpointId);
    Assert.AreEqual('Confirm', Ev.ActionType);
    Assert.IsTrue(Ev.Success);
  finally
    THbDialog.ModalRunner := nil;
  end;

  // THbDialog Cancel path
  THbDialog.ModalRunner := function(AForm: TForm): TModalResult
  begin
    Result := mrCancel;
  end;
  try
    Assert.IsFalse(THbDialog.Confirm('取消标题', '取消文本'));
    Assert.IsTrue(Engine.ReadEvidence(Ev));
    Assert.AreEqual('tp_dialog_confirm', Ev.TouchpointId);
    Assert.AreEqual('Cancel', Ev.ActionType);
    Assert.IsFalse(Ev.Success);
  finally
    THbDialog.ModalRunner := nil;
  end;

  // 2. THbChoiceDeck (Level: tlStandard)
  Engine.RegisterTouchpoint('tp_hb_choice_deck', tlStandard, 'ChoiceDeck', 'Selected');
  Deck := THbChoiceDeck.Create(nil);
  try
    Deck.TouchpointId := 'tp_hb_choice_deck';
    Tp := Deck;
    Assert.AreEqual(Ord(tlStandard), Ord(Tp.GetLevel));
    Deck.RecordTouchpoint('CandidateSelect', True);
    Assert.IsTrue(Engine.ReadEvidence(Ev));
    Assert.AreEqual('tp_hb_choice_deck', Ev.TouchpointId);
    Assert.AreEqual('CandidateSelect', Ev.ActionType);
  finally
    Tp := nil;
    Deck.Free;
  end;

  // 3. THbFacetWaterfall (Level: tlStandard)
  Engine.RegisterTouchpoint('tp_hb_waterfall', tlStandard, 'Waterfall', 'FacetFiltered');
  Waterfall := THbFacetWaterfall.Create(nil);
  try
    Waterfall.TouchpointId := 'tp_hb_waterfall';
    Tp := Waterfall;
    Assert.AreEqual(Ord(tlStandard), Ord(Tp.GetLevel));
    Waterfall.RecordTouchpoint('FacetToggle', True);
    Assert.IsTrue(Engine.ReadEvidence(Ev));
    Assert.AreEqual('tp_hb_waterfall', Ev.TouchpointId);
    Assert.AreEqual('FacetToggle', Ev.ActionType);
  finally
    Tp := nil;
    Waterfall.Free;
  end;

  // 4. THbDataGrid (Level: tlStandard)
  Engine.RegisterTouchpoint('tp_hb_grid', tlStandard, 'Grid', 'RowSelected');
  Grid := THbDataGrid.Create(nil);
  try
    Grid.TouchpointId := 'tp_hb_grid';
    Tp := Grid;
    Assert.AreEqual(Ord(tlStandard), Ord(Tp.GetLevel));
    Assert.AreEqual('InteractionThroughput', Grid.GetMeasure.MetricKey);
    Grid.RecordGridInteraction('RowSelect', 0);
    Engine.FlushGridAggregations;
    Assert.IsTrue(Engine.ReadEvidence(Ev));
    Assert.AreEqual('tp_hb_grid', Ev.TouchpointId);
  finally
    Tp := nil;
    Grid.Free;
  end;

  // 5. THbCommandPalette (Level: tlStandard)
  Engine.RegisterTouchpoint('tp_hb_command_palette', tlStandard, 'Palette', 'Executed');
  Palette := THbCommandPalette.Create(nil);
  try
    Palette.TouchpointId := 'tp_hb_command_palette';
    Tp := Palette;
    Assert.AreEqual(Ord(tlStandard), Ord(Tp.GetLevel));
    Palette.RecordTouchpoint('PaletteExecute', True);
    Assert.IsTrue(Engine.ReadEvidence(Ev));
    Assert.AreEqual('tp_hb_command_palette', Ev.TouchpointId);
    Assert.AreEqual('PaletteExecute', Ev.ActionType);
  finally
    Tp := nil;
    Palette.Free;
  end;

  // 6. THbVoiceDialog (Level: tlCritical)
  Engine.RegisterTouchpoint('tp_voice_dialog_confirm', tlCritical, 'VoiceDialog', 'Confirmed');
  SetLength(Items, 1);
  Items[0].FieldKey := 'test_field';
  Items[0].FieldLabel := '测试字段';
  Items[0].ExtractedValue := '测试值';
  Items[0].CurrentValue := '测试值';
  Items[0].Status := vfsAccepted;

  THbVoiceDialog.ModalRunner := function(AForm: TForm): TModalResult
  begin
    Result := mrOk;
  end;
  try
    ConfirmedCount := 0;
    Assert.IsTrue(THbVoiceDialog.Execute('语音确认', Items, ConfirmedCount));
    Assert.IsTrue(Engine.ReadEvidence(Ev));
    Assert.AreEqual('tp_voice_dialog_confirm', Ev.TouchpointId);
    Assert.AreEqual('Confirm', Ev.ActionType);
    Assert.IsTrue(Ev.Success);
  finally
    THbVoiceDialog.ModalRunner := nil;
  end;

  // 7. Unregistered touchpoint rejection
  Ev := Default(TTouchEvidence);
  Ev.TouchpointId := 'tp_unregistered_xyz';
  Ev.SurfaceId := 'VclTest';
  Ev.ActionType := 'Click';
  Recorded := THbTouchpointEngine.RecordEvidence(Ev);
  Assert.IsFalse(Recorded, 'Unregistered touchpoint must be rejected');
end;

procedure TTestHbTouchpoint.Test_PhaseB_FourSelfMetrics_ManualTableReproduction;
var
  Evs: TArray<TTouchEvidence>;
  Metrics: TFourSelfMetrics;

  function MakeEv(const ATp, ASurf, ABefore, AAfter, AAction, AExit: string;
    ADwell: Cardinal; ASuccess, ADeflected: Boolean; ATs: Int64): TTouchEvidence;
  begin
    Result := Default(TTouchEvidence);
    Result.TouchpointId := ATp;
    Result.SurfaceId := ASurf;
    Result.BeforeState := ABefore;
    Result.AfterState := AAfter;
    Result.ActionType := AAction;
    Result.ExitPosition := AExit;
    Result.DwellTimeMs := ADwell;
    Result.Success := ASuccess;
    Result.SupportDeflected := ADeflected;
    Result.TimestampUtc := ATs;
  end;

begin
  SetLength(Evs, 10);
  Evs[0] := MakeEv('tp_home', 's_main', 'Init', 'Home', 'Navigate', '', 1200, True, True, 1000);
  Evs[1] := MakeEv('tp_dialog', 's_main', 'Home', 'DialogDone', 'Confirm', '', 5000, True, True, 2000);
  Evs[2] := MakeEv('tp_dialog', 's_main', 'DialogDone', 'Success', 'Confirm', '', 3000, True, True, 3000);
  Evs[3] := MakeEv('tp_deck', 's_order', 'Browsing', 'Aborted', 'Cancel', 'Step2_Payment', 2000, False, False, 4000);
  Evs[4] := MakeEv('tp_deck', 's_order', 'Browsing', 'Checkout', 'Select', '', 1500, True, True, 5000);
  Evs[5] := MakeEv('tp_deck', 's_order', 'Checkout', 'Complete', 'Select', '', 1200, True, True, 6000);
  Evs[6] := MakeEv('tp_grid', 's_report', 'GridLoad', 'RowSelected', 'RowSelect', '', 800, True, True, 7000);
  Evs[7] := MakeEv('tp_grid', 's_report', 'RowSelected', 'Error', 'RowDblClick', 'Grid_ColumnFilter', 600, False, False, 8000);
  Evs[8] := MakeEv('tp_palette', 's_global', 'Closed', 'Executed', 'PaletteExecute', '', 400, True, True, 9000);
  Evs[9] := MakeEv('tp_voice', 's_input', 'Listening', 'Done', 'VoiceConfirm', '', 2500, True, True, 10000);

  Metrics := CalculateFourSelfMetrics(Evs);

  Assert.AreEqual(10, Metrics.TotalEvidences);

  // SM (Self-Discovery)
  Assert.AreEqual(0.80, Metrics.DiscoveryRate, 0.001);
  Assert.AreEqual(0.20, Metrics.TouchpointExitRate, 0.001);
  Assert.AreEqual(0.80, Metrics.SelfTransitionRate, 0.001);

  // SO (Self-Onboarding)
  Assert.AreEqual(0.80, Metrics.CompletionRate, 0.001);
  Assert.AreEqual(0.20, Metrics.DropOffRate, 0.001);
  Assert.AreEqual(0.80, Metrics.SelfResolutionRate, 0.001);

  // SG (Self-Growth)
  Assert.AreEqual(2600.0, Metrics.FirstDwellTimeAvgMs, 0.01);
  Assert.AreEqual(1700.0, Metrics.SecondDwellTimeAvgMs, 0.01);
  Assert.AreEqual(900.0, Metrics.LearningGainMs, 0.01);
  Assert.AreEqual(900.0 / 2600.0, Metrics.LearningGainRatio, 0.01);
  Assert.IsTrue(Metrics.HasPositiveLearningGain);

  // LS (Low-Service)
  Assert.AreEqual(0.80, Metrics.SupportDeflectionRate, 0.001);
  Assert.AreEqual(0.20, Metrics.UnresolvedWithoutSupportRate, 0.001);
  Assert.IsTrue(Metrics.IsLowServiceQualified);
end;

procedure TTestHbTouchpoint.Test_PhaseB_PII_MaskingAndZeroAssertion;
var
  CleanEv, DirtyEv: TTouchEvidence;
  Masked: string;
begin
  // ContainsPII checks
  Assert.IsTrue(ContainsPII('用户手机: 13812345678'));
  Assert.IsTrue(ContainsPII('身份证号: 110101199003072345'));
  Assert.IsTrue(ContainsPII('联系邮箱: alice@example.com'));
  Assert.IsFalse(ContainsPII('纯界面操作: ButtonClick Confirm'));

  // MaskPII checks
  Masked := MaskPII('手机 13812345678 邮箱 test@deepbase.org');
  Assert.IsFalse(Masked.Contains('13812345678'));
  Assert.IsTrue(Masked.Contains('138****5678'));

  // AssertZeroPII on clean evidence
  CleanEv := Default(TTouchEvidence);
  CleanEv.TouchpointId := 'tp_clean';
  CleanEv.ActionType := 'SelectTab';
  CleanEv.BeforeState := 'Tab1';
  CleanEv.AfterState := 'Tab2';
  Assert.IsTrue(AssertZeroPII([CleanEv]));

  // AssertZeroPII on dirty evidence
  DirtyEv := Default(TTouchEvidence);
  DirtyEv.TouchpointId := 'tp_dirty';
  DirtyEv.ActionType := 'Call 13987654321';
  Assert.IsFalse(AssertZeroPII([DirtyEv]), 'AssertZeroPII must return False on dirty evidence containing phone number');
end;

procedure TTestHbTouchpoint.Test_PhaseC_Evolution_DiffAndBreakpoints;
var
  V1, V2: TArray<TTouchEvidence>;
  Breakpoints: TArray<TBreakpointItem>;
  Report: TEvolutionReport;
  I: Integer;

  function MakeEv(const ATp, AExit: string; ASuccess: Boolean; ADwell: Cardinal): TTouchEvidence;
  begin
    Result := Default(TTouchEvidence);
    Result.TouchpointId := ATp;
    Result.ExitPosition := AExit;
    Result.Success := ASuccess;
    Result.DwellTimeMs := ADwell;
  end;

begin
  SetLength(V1, 10);
  for I := 0 to 5 do
    V1[I] := MakeEv('tp_order', '', True, 2000);
  V1[6] := MakeEv('tp_order', 'Step2_Payment', False, 4000);
  V1[7] := MakeEv('tp_order', 'Step2_Payment', False, 4500);
  V1[8] := MakeEv('tp_order', 'Step1_Address', False, 3000);
  V1[9] := MakeEv('tp_order', 'Step1_Address', False, 3200);

  // Breakpoints check on V1
  Breakpoints := LocateTopBreakpoints(V1, 2);
  Assert.AreEqual(2, Integer(Length(Breakpoints)));
  Assert.AreEqual(2, Breakpoints[0].Count);
  Assert.AreEqual(50.0, Breakpoints[0].Percentage, 0.01);

  // Version 2 (Improved: 9 successes, 1 drop)
  SetLength(V2, 10);
  for I := 0 to 8 do
    V2[I] := MakeEv('tp_order', '', True, 1200);
  V2[9] := MakeEv('tp_order', 'Step2_Payment', False, 3000);

  Report := CompareEvidenceVersions(V1, V2, 0.05);
  Assert.IsTrue(Report.HasSignificantChange);
  Assert.AreEqual(0.30, Report.GlobalDeltaCompletionRate, 0.01);
  Assert.IsTrue(Report.MarkdownReport.Contains('# HB 证据驱动 UI 闭环差异分析报告'));
  Assert.IsTrue(Length(Report.TouchpointDiffs) > 0);
end;

procedure TTestHbTouchpoint.Test_PhaseC_Evolution_NegativeSample_NoChange;
var
  V1: TArray<TTouchEvidence>;
  Report: TEvolutionReport;
  I: Integer;
begin
  SetLength(V1, 10);
  for I := 0 to 9 do
  begin
    V1[I] := Default(TTouchEvidence);
    V1[I].TouchpointId := 'tp_mock';
    V1[I].Success := True;
    V1[I].DwellTimeMs := 1500;
  end;

  Report := CompareEvidenceVersions(V1, V1, 0.05);
  Assert.IsFalse(Report.HasSignificantChange);
  Assert.IsTrue(Report.MarkdownReport.Contains('无显著变化'));
end;

procedure TTestHbTouchpoint.Test_PhaseD_Scoring_FailClosed_SmallN;
var
  Evs: TArray<TTouchEvidence>;
  Score: TScoringResult;
  I: Integer;
begin
  SetLength(Evs, 3); // N=3 < 5
  for I := 0 to 2 do
  begin
    Evs[I] := Default(TTouchEvidence);
    Evs[I].TouchpointId := 'tp_test';
    Evs[I].Success := True;
    Evs[I].SupportDeflected := True;
  end;

  Score := EvaluateFourSelfScore(CalculateFourSelfMetrics(Evs), 0);
  Assert.AreEqual(Ord(glG0), Ord(Score.GateLevel));
  Assert.AreEqual(0.0, Score.TotalScore, 0.001);
  Assert.IsFalse(Score.IsPassed);
  Assert.IsTrue(Score.FailClosedTriggered);
  Assert.IsTrue(Length(Score.ZeroScoreExplanations) > 0);
  Assert.IsTrue(Score.VerdictSummary.Contains('N=3 < 5') or Score.ZeroScoreExplanations[0].Contains('不足 5 条'));
end;

procedure TTestHbTouchpoint.Test_PhaseD_Scoring_AntiDarkPattern_Veto;
var
  Evs: TArray<TTouchEvidence>;
  Score: TScoringResult;
  I: Integer;
begin
  SetLength(Evs, 10);
  for I := 0 to 9 do
  begin
    Evs[I] := Default(TTouchEvidence);
    Evs[I].TouchpointId := 'tp_test';
    Evs[I].Success := True;
    Evs[I].SupportDeflected := True;
  end;

  Score := EvaluateFourSelfScore(CalculateFourSelfMetrics(Evs), DARK_PATTERN_FORCED_PROMPT);
  Assert.AreEqual(Ord(glRejected), Ord(Score.GateLevel));
  Assert.AreEqual(0.0, Score.TotalScore, 0.001);
  Assert.IsFalse(Score.IsPassed);
  Assert.IsTrue(Score.AntiDarkPatternTriggered);
  Assert.IsTrue(Length(Score.ZeroScoreExplanations) > 0);
  Assert.IsTrue(Score.VerdictSummary.Contains('一票否决') or Score.ZeroScoreExplanations[0].Contains('诱导型触点'));
end;

procedure TTestHbTouchpoint.Test_PhaseD_Scoring_GateProgression_G1_to_G4;
var
  Evs: TArray<TTouchEvidence>;
  Score: TScoringResult;
  I: Integer;
begin
  // High-performance dataset: 10 interactions, 100% completion, 100% deflection, positive learning gain
  SetLength(Evs, 10);
  for I := 0 to 9 do
  begin
    Evs[I] := Default(TTouchEvidence);
    Evs[I].TouchpointId := 'tp_' + IntToStr(I mod 3);
    Evs[I].SurfaceId := 'surf_' + IntToStr(I mod 2);
    Evs[I].BeforeState := 'State_' + IntToStr(I);
    Evs[I].AfterState := 'State_' + IntToStr(I + 1);
    Evs[I].ActionType := 'Action_' + IntToStr(I);
    Evs[I].ExitPosition := '';
    Evs[I].Success := True;
    Evs[I].SupportDeflected := True;
    if I < 3 then
      Evs[I].DwellTimeMs := 3000
    else
      Evs[I].DwellTimeMs := 1000;
  end;

  Score := EvaluateFourSelfScore(CalculateFourSelfMetrics(Evs), 0);
  Assert.IsTrue(Score.TotalScore >= 7.0, Format('Expected TotalScore >= 7.0, got %f', [Score.TotalScore]));
  Assert.AreEqual(Ord(glG4), Ord(Score.GateLevel));
  Assert.IsTrue(Score.IsPassed);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbTouchpoint);

end.

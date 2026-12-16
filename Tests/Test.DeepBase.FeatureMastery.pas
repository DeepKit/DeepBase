{ ============================================================================
  Test.DeepBase.FeatureMastery - DUnitX Tests for Feature Mastery Store

  Verifies WO-20261216-058 Module 1:
  - Strict FeatureID isolation (L0..L3 never global)
  - MarkGuideCompleted L0 -> L1 progression & invisible default state
  - RecordUse threshold promotion L1 -> L2 -> L3
  - SetPromptDismissed annoyance-decay exclusion from GetNextExploreRecommendation
  - Plain-language SearchFeatures keyword/synonym matching
  - Real SQLite DB1 (ConfigDB via TFireDACConfigStorage) cross-reopen persistence
  ============================================================================ }

unit Test.DeepBase.FeatureMastery;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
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
  DeepBase.FeatureMastery;

type
  [TestFixture]
  TTestDeepBaseFeatureMastery = class
  private
    FTempDir: string;
    FDbPath: string;
    FConn: TFDConnection;
    FConfig: IDeepBaseConfig;
    FStore: TFeatureMasteryStore;
    procedure OpenDbAndStore;
    procedure CloseDbAndStore;
    procedure RegisterSampleCatalog(AStore: TFeatureMasteryStore);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_PerFeatureIsolation_MarkGuideCompleted_And_L0ToL3Promotion;

    [Test]
    procedure Test_PromptDismissed_And_ExploreRecommendation_ContextWeighting;

    [Test]
    procedure Test_SearchFeatures_PlainLanguageAndSubsequenceRanking;

    [Test]
    procedure Test_DB1SQLitePersistence_SurvivesReopenWithoutLoss;
  end;

implementation

procedure TTestDeepBaseFeatureMastery.OpenDbAndStore;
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
  FStore := TFeatureMasteryStore.Create(FConfig);
end;

procedure TTestDeepBaseFeatureMastery.CloseDbAndStore;
begin
  FreeAndNil(FStore);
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

procedure TTestDeepBaseFeatureMastery.RegisterSampleCatalog(AStore: TFeatureMasteryStore);
begin
  AStore.RegisterFeature(TFeatureMasteryDescriptor.Create(
    'tool.quick_format',
    '格式快速整理',
    ['快速整理', '排版规范', '自动对齐', 'clean layout'],
    ['editing', 'layout'],
    3, 6, 120));
  AStore.RegisterFeature(TFeatureMasteryDescriptor.Create(
    'tool.batch_export',
    '批量导出打包',
    ['一键输出', '导出归档', 'batch bundle'],
    ['export', 'editing'],
    4, 8, 90));
  AStore.RegisterFeature(TFeatureMasteryDescriptor.Create(
    'tool.template_picker',
    '结构模板库',
    ['挑模板', '套用框架', 'preset gallery'],
    ['drafting'],
    5, 10, 150));
end;

procedure TTestDeepBaseFeatureMastery.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    Format('DeepBase_MasteryTest_%d_%d', [GetCurrentProcessId, GetTickCount]));
  ForceDirectories(FTempDir);
  FDbPath := TPath.Combine(FTempDir, 'mastery_cfg.sqlite');
  OpenDbAndStore;
  RegisterSampleCatalog(FStore);
end;

procedure TTestDeepBaseFeatureMastery.TearDown;
begin
  CloseDbAndStore;
  if DirectoryExists(FTempDir) then
  try
    TDirectory.Delete(FTempDir, True);
  except
  end;
end;

procedure TTestDeepBaseFeatureMastery.Test_PerFeatureIsolation_MarkGuideCompleted_And_L0ToL3Promotion;
var
  RecA, RecB: TFeatureMasteryRecord;
  I: Integer;
begin
  Assert.AreEqual(Ord(fmlNew), Ord(FStore.GetLevel('tool.quick_format')));
  Assert.AreEqual(Ord(fmlNew), Ord(FStore.GetLevel('tool.batch_export')));

  FStore.MarkGuideCompleted('tool.quick_format');
  Assert.AreEqual(Ord(fmlBeginner), Ord(FStore.GetLevel('tool.quick_format')),
    'Completing first guide must promote feature A from L0 to L1');
  Assert.AreEqual(Ord(fmlNew), Ord(FStore.GetLevel('tool.batch_export')),
    'Feature B must remain strictly isolated at L0 when feature A progresses');

  // Threshold for tool.quick_format: ProficientAt=3, ExpertAt=6
  for I := 1 to 2 do
    FStore.RecordUse('tool.quick_format');
  Assert.AreEqual(Ord(fmlBeginner), Ord(FStore.GetLevel('tool.quick_format')));

  FStore.RecordUse('tool.quick_format');
  Assert.AreEqual(Ord(fmlProficient), Ord(FStore.GetLevel('tool.quick_format')),
    'UseCount=3 must silently promote feature A to L2');

  for I := 1 to 3 do
    FStore.RecordUse('tool.quick_format');
  RecA := FStore.GetRecord('tool.quick_format');
  RecB := FStore.GetRecord('tool.batch_export');

  Assert.AreEqual(Ord(fmlExpert), Ord(RecA.Level));
  Assert.AreEqual(6, RecA.UseCount);
  Assert.AreEqual(1, RecA.GuideCompletedCount);
  Assert.AreNotEqual('', RecA.LastUsedUtc);
  Assert.IsFalse(RecA.PromptDismissed);

  Assert.AreEqual(Ord(fmlNew), Ord(RecB.Level));
  Assert.AreEqual(0, RecB.UseCount);
end;

procedure TTestDeepBaseFeatureMastery.Test_PromptDismissed_And_ExploreRecommendation_ContextWeighting;
var
  NextId: string;
begin
  // Matching 'editing' context should rank tool.quick_format (weight 120) above tool.batch_export (90)
  NextId := FStore.GetNextExploreRecommendation(['editing']);
  Assert.AreEqual('tool.quick_format', NextId);

  // Dismiss quick_format -> should advance cleanly to next unused feature
  FStore.SetPromptDismissed('tool.quick_format', True);
  NextId := FStore.GetNextExploreRecommendation(['editing']);
  Assert.AreEqual('tool.batch_export', NextId,
    'Dismissed feature must not be repeatedly pushed by Explore recommendations');

  // Complete batch_export -> no longer fmlNew, falls back to template_picker
  FStore.MarkGuideCompleted('tool.batch_export');
  NextId := FStore.GetNextExploreRecommendation(['editing']);
  Assert.AreEqual('tool.template_picker', NextId);

  // Dismiss remaining L0 feature -> returns empty string (stop pestering)
  FStore.SetPromptDismissed('tool.template_picker', True);
  NextId := FStore.GetNextExploreRecommendation(['editing']);
  Assert.AreEqual('', NextId);
end;

procedure TTestDeepBaseFeatureMastery.Test_SearchFeatures_PlainLanguageAndSubsequenceRanking;
var
  Hits: TArray<string>;
begin
  Hits := FStore.SearchFeatures('快速整理');
  Assert.IsTrue(Length(Hits) >= 1);
  Assert.AreEqual('tool.quick_format', Hits[0]);

  Hits := FStore.SearchFeatures('排版 规范');
  Assert.IsTrue(Length(Hits) >= 1);
  Assert.AreEqual('tool.quick_format', Hits[0]);

  // Fuzzy subsequence fallback
  Hits := FStore.SearchFeatures('模板库');
  Assert.IsTrue(Length(Hits) >= 1);
  Assert.AreEqual('tool.template_picker', Hits[0]);
end;

procedure TTestDeepBaseFeatureMastery.Test_DB1SQLitePersistence_SurvivesReopenWithoutLoss;
var
  Rec: TFeatureMasteryRecord;
begin
  FStore.MarkGuideCompleted('tool.quick_format');
  FStore.RecordUse('tool.quick_format');
  FStore.RecordUse('tool.quick_format');
  FStore.RecordUse('tool.quick_format');
  FStore.SetPromptDismissed('tool.batch_export', True);

  // Close DB1 + destroy store cleanly
  CloseDbAndStore;

  // Reopen fresh DB1 connection + fresh TFeatureMasteryStore
  OpenDbAndStore;
  RegisterSampleCatalog(FStore);

  Rec := FStore.GetRecord('tool.quick_format');
  Assert.AreEqual(Ord(fmlProficient), Ord(Rec.Level),
    'Promoted level L2 must survive DB1 close/reopen');
  Assert.AreEqual(3, Rec.UseCount);
  Assert.AreEqual(1, Rec.GuideCompletedCount);

  Rec := FStore.GetRecord('tool.batch_export');
  Assert.IsTrue(Rec.PromptDismissed,
    'Annoyance-decay dismissal flag must survive DB1 close/reopen');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDeepBaseFeatureMastery);

end.

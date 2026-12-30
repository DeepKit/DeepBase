{ ============================================================================
  Gate 0:
  1. 复用检查：现有最近邻是 Tests\Test.DeepBase.Persistence.Speech.Voiceprint.FireDAC.pas:TTestDBVoiceProfileStorage（实际读取）。
  2. 不复用理由：该测试仅覆盖语音声纹表（需外部 TFDConnection），不包含新接口 OpenLocalSqliteSession、ProfileStore/Calibration/DispatchLedger 无 FireDAC 冒烟以及无 Vcl.Forms 的 TAIErrorHandler 回调与 RuntimeContext 阶段追踪测试。
  3. 落位：Tests\Test.DeepBase.SQLiteLocalAndErrorHandler.pas（DeepBase 既有 Tests\ 目录）。
  ============================================================================ }

unit Test.DeepBase.SQLiteLocalAndErrorHandler;

interface

uses
  System.SysUtils, System.DateUtils, System.IOUtils, DUnitX.TestFramework;

type
  [TestFixture]
  TTestSQLiteLocalAndErrorHandler = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Test_LocalSqlite_CrudParamsBlobAndTransactions;
    [Test]
    procedure Test_LocalSqlite_ReadOnlyAndMissingFile;
    [Test]
    procedure Test_ProfileStore_SchemaAuditAndCommitLifecycle;
    [Test]
    procedure Test_CalibrationStore_SaveAndLoadLease;
    [Test]
    procedure Test_DispatchLedger_AcquireConfirmAndDuplicateBlock;
    [Test]
    procedure Test_AIErrorHandler_HeadlessHooksAndSilentMode;
    [Test]
    procedure Test_RuntimeComponent_TracksLifecyclePhases;
  end;

implementation

uses
  DeepBase.Persistence.SQLiteLocal.FireDAC, DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Calibration, DeepBase.Desktop.Actor.DispatchLedger,
  DeepBase.AIErrorHandler, DeepBase.RuntimeContext;

procedure TTestSQLiteLocalAndErrorHandler.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    'db_track1_' + FormatDateTime('yyyymmddhhnnsszzz', Now) + '_' + IntToStr(Random(100000)));
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TTestSQLiteLocalAndErrorHandler.TearDown;
begin
  TAIErrorHandler.SetUiHook(nil);
  TAIErrorHandler.SetAppTerminateHook(nil);
  TAIErrorHandler.SetAICallback(TAIAnalysisCallback(nil));
  TAIErrorHandler.ClearCache;
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    try TDirectory.Delete(FTempDir, True); except end;
end;

procedure TTestSQLiteLocalAndErrorHandler.Test_LocalSqlite_CrudParamsBlobAndTransactions;
var
  LSession: IDbLocalSqliteSession;
  LCur: IDbLocalSqliteCursor;
  LBlobIn, LBlobOut: TBytes;
begin
  LSession := OpenLocalSqliteSession(TPath.Combine(FTempDir, 'local_crud.db'), False, [
    'CREATE TABLE items (id INTEGER PRIMARY KEY, name TEXT, big_val INTEGER, ratio REAL, active INTEGER, payload BLOB, note TEXT)'
  ]);
  Assert.IsNotNull(LSession);
  Assert.IsTrue(LSession.TableExists('items'));
  Assert.IsTrue(LSession.TableHasColumn('items', 'payload'));
  Assert.IsFalse(LSession.TableHasColumn('items', 'missing_col'));

  LBlobIn := TBytes.Create(0, 17, 127, 200, 255);
  LSession.BeginImmediate;
  try
    LSession.ExecSQL(
      'INSERT INTO items(id, name, big_val, ratio, active, payload, note) VALUES(:id,:name,:big,:ratio,:active,:payload,:note)', [
      TDbSqliteParam.Int('id', 1), TDbSqliteParam.Str('name', 'alpha'),
      TDbSqliteParam.I64('big', 900719925474099), TDbSqliteParam.Flt('ratio', 3.25),
      TDbSqliteParam.Bool('active', True), TDbSqliteParam.Bytes('payload', LBlobIn),
      TDbSqliteParam.Null('note')]);
    Assert.IsTrue(LSession.InTransaction);
    LSession.Commit;
  except
    LSession.Rollback;
    raise;
  end;
  Assert.IsFalse(LSession.InTransaction);

  LSession.BeginImmediate;
  LSession.ExecSQL('INSERT INTO items(id, name, big_val, ratio, active, payload, note) VALUES(2,''rolled_back'',0,0.0,0,NULL,NULL)');
  LSession.Rollback;

  LCur := LSession.Query('SELECT * FROM items WHERE id = :id', [TDbSqliteParam.Int('id', 1)]);
  Assert.IsFalse(LCur.Eof);
  Assert.AreEqual('alpha', LCur.AsString('name'));
  Assert.AreEqual<Int64>(900719925474099, LCur.AsInt64('big_val'));
  Assert.AreEqual(3.25, LCur.AsFloat('ratio'), 1e-9);
  Assert.IsTrue(LCur.AsBoolean('active'));
  Assert.IsTrue(LCur.IsNull('note'));
  LBlobOut := LCur.AsBytes('payload');
  Assert.AreEqual<Integer>(Length(LBlobIn), Length(LBlobOut));
  Assert.AreEqual<Byte>(255, LBlobOut[4]);
  Assert.IsTrue(LSession.Query('SELECT 1 FROM items WHERE id = 2').Eof);
  Assert.AreEqual<Int64>(1, LSession.ExecSQLAffected(
    'UPDATE items SET name = :name WHERE id = :id',
    [TDbSqliteParam.Str('name', 'beta'), TDbSqliteParam.Int('id', 1)]));
end;

procedure TTestSQLiteLocalAndErrorHandler.Test_LocalSqlite_ReadOnlyAndMissingFile;
var
  LDbPath: string;
  LWrite, LRead: IDbLocalSqliteSession;
  LWriteFailed: Boolean;
begin
  Assert.IsNull(OpenLocalSqliteSession(TPath.Combine(FTempDir, 'does_not_exist.db'), True, []));
  LDbPath := TPath.Combine(FTempDir, 'readonly_test.db');
  LWrite := OpenLocalSqliteSession(LDbPath, False, ['CREATE TABLE t(id INTEGER PRIMARY KEY)']);
  LWrite.ExecSQL('INSERT INTO t(id) VALUES(1)');
  LWrite := nil;

  LRead := OpenLocalSqliteSession(LDbPath, True, []);
  Assert.IsNotNull(LRead);
  Assert.IsTrue(LRead.IsReadOnly);
  Assert.AreEqual<Integer>(1, LRead.Query('SELECT COUNT(*) FROM t').AsInteger(0));
  LWriteFailed := False;
  try LRead.ExecSQL('INSERT INTO t(id) VALUES(2)'); except LWriteFailed := True; end;
  Assert.IsTrue(LWriteFailed, 'query_only read-only connection must reject writes');
end;

procedure TTestSQLiteLocalAndErrorHandler.Test_ProfileStore_SchemaAuditAndCommitLifecycle;
var
  LStore: TGuiProfileStore;
  LNow: TDateTime;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LStore := TGuiProfileStore.Create(TPath.Combine(FTempDir, 'shared.db'), TPath.Combine(FTempDir, 'consumer.db'));
  try
    LStore.EnsureSchemas;
    LStore.RecordAudit('act-1', 'prof-1', 'ctrl-1', 'ok', 'env-1', LNow);
    Assert.IsTrue(LStore.TryBeginCommit('act-1', 'prof-1', 'ctrl-1', 1, 'env-1', LNow));
    Assert.IsFalse(LStore.TryBeginCommit('act-1', 'prof-1', 'ctrl-1', 1, 'env-1', LNow));
    Assert.AreEqual('in_flight', LStore.GetCommitState('act-1'));
    Assert.IsTrue(LStore.MarkCommitConfirmed('act-1', LNow));
    Assert.AreEqual('confirmed', LStore.GetCommitState('act-1'));
  finally
    LStore.Free;
  end;
end;

procedure TTestSQLiteLocalAndErrorHandler.Test_CalibrationStore_SaveAndLoadLease;
var
  LConsumer, LGuid, LErr: string;
  LProfileStore: TGuiProfileStore;
  LCalStore: TGuiCalibrationStore;
  LLease, LLoaded: TGuiCalibrationLease;
  LNow: TDateTime;
  LTombRev: Int64;
begin
  LConsumer := TPath.Combine(FTempDir, 'cal_consumer.db');
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LProfileStore := TGuiProfileStore.Create(TPath.Combine(FTempDir, 'cal_shared.db'), LConsumer);
  try LProfileStore.EnsureSchemas; finally LProfileStore.Free; end;

  LCalStore := TGuiCalibrationStore.Create(TPath.Combine(FTempDir, 'gui_calibration.db'), LConsumer);
  try
    LCalStore.EnsureSchema;
    Assert.IsTrue(LCalStore.GetDbInstanceGuid(LGuid));
    Assert.AreNotEqual('', LGuid);
    LLease := Default(TGuiCalibrationLease);
    LLease.ConsumerId := 'unit-test';
    LLease.ProfileKey := 'sample.profile';
    LLease.ProfileGeneration := 1;
    LLease.ControlKey := 'btn_ok';
    LLease.ScreenScopeKey := '1920x1080@100';
    LLease.ScopeKey := MakeCalibrationScopeKey(LLease.ConsumerId, LLease.ProfileKey, 1, 'btn_ok', '1920x1080@100');
    LLease.AnchorCorner := acTopLeft;
    LLease.BaseClientW := 800; LLease.BaseClientH := 600;
    LLease.OffsetDx := 4; LLease.OffsetDy := -2;
    LLease.LeaseMode := clmShift12h;
    LLease.LogonLuidHex := '0000000000000001';
    LLease.ExpiresAtUtc := IncHour(LNow, 2);
    Assert.IsTrue(LCalStore.TrySaveLease(LLease, 0, LNow, LErr), LErr);
    Assert.AreEqual<Int64>(1, LLease.LeaseRev);
    Assert.AreEqual(clsActive, LCalStore.TryLoadActiveLease(LLease.ScopeKey, LLease.LogonLuidHex, LNow, LLoaded, LTombRev, LErr), LErr);
    Assert.AreEqual<Integer>(4, LLoaded.OffsetDx);
    Assert.AreEqual<Integer>(-2, LLoaded.OffsetDy);
  finally
    LCalStore.Free;
  end;
end;

procedure TTestSQLiteLocalAndErrorHandler.Test_DispatchLedger_AcquireConfirmAndDuplicateBlock;
var
  LErr: string;
  LLedger: TCuDispatchLedger;
  LIntent: TDispatchIntentKey;
  LEv: TDispatchEvidence;
  LRec, LReadBack: TDispatchRecord;
  LNow: TDateTime;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LIntent.Domain := 'orders'; LIntent.TenantOrAccount := 't1'; LIntent.EntityId := 'e1';
  LIntent.ActionVerb := 'submit'; LIntent.IntentInstanceId := 'inst-1';
  LEv := Default(TDispatchEvidence);
  LEv.BindingSha256 := 'bindsha'; LEv.StepKey := 'step1'; LEv.PayloadSha256 := 'paysha';
  LEv.PublisherNs := 'official'; LEv.SlotKey := 'slot1'; LEv.ProfileKey := 'pk1';
  LEv.ProfileGen := 1; LEv.ProfileSha256 := 'psha1'; LEv.EnvHash := 'env1';
  LLedger := TCuDispatchLedger.Create(TPath.Combine(FTempDir, 'cu_dispatch_ledger.db'));
  try
    LLedger.EnsureSchema;
    Assert.AreEqual(dlrAcquired, LLedger.TryAcquireDispatch(LIntent, LEv, 30, LNow, LRec, LErr), LErr);
    Assert.AreEqual(dlsDispatching, LRec.State);
    Assert.IsTrue(LLedger.TryMarkConfirmed(LRec.IntentKeySha256, LRec.OwnerToken, LRec.FencingEpoch, 'receipt-sha', 'ok', LNow, LErr), LErr);
    Assert.IsTrue(LLedger.TryGetRecord(LRec.IntentKeySha256, LReadBack));
    Assert.AreEqual(dlsConfirmed, LReadBack.State);
    Assert.AreEqual(dlrAlreadyConfirmed, LLedger.TryAcquireDispatch(LIntent, LEv, 30, LNow, LRec, LErr));
  finally
    LLedger.Free;
  end;
end;

procedure TTestSQLiteLocalAndErrorHandler.Test_AIErrorHandler_HeadlessHooksAndSilentMode;
var
  LCfg: TAIErrorConfig;
  LUiCalls: Integer;
  LLastMsg: string;
  LLastLevel: TErrorLevel;
begin
  LUiCalls := 0; LLastMsg := ''; LLastLevel := elIgnore;
  LCfg := TAIErrorConfig.Default; LCfg.AIEnabled := True; LCfg.SilentMode := False;
  TAIErrorHandler.Config := LCfg;
  TAIErrorHandler.SetAICallback(function(const APrompt: string): string begin Result := 'friendly-explanation'; end);
  TAIErrorHandler.SetUiHook(procedure(const AMessage: string; ALevel: TErrorLevel)
    begin Inc(LUiCalls); LLastMsg := AMessage; LLastLevel := ALevel; end);

  SafeRun('ignore-op', procedure begin Abort; end);
  Assert.AreEqual<Integer>(0, LUiCalls);
  SafeRun('autofix-op', procedure begin raise EConvertError.Create('bad int'); end);
  Assert.AreEqual<Integer>(0, LUiCalls);
  SafeRun('ai-op', procedure begin raise Exception.Create('boom'); end);
  Assert.AreEqual<Integer>(1, LUiCalls);
  Assert.AreEqual(elAIAnalyze, LLastLevel);
  Assert.AreEqual('friendly-explanation', LLastMsg);

  LCfg.SilentMode := True; TAIErrorHandler.Config := LCfg;
  SafeRun('silent-op', procedure begin raise Exception.Create('quiet'); end);
  Assert.AreEqual<Integer>(1, LUiCalls, 'SilentMode must suppress UI hook');
end;

procedure TTestSQLiteLocalAndErrorHandler.Test_RuntimeComponent_TracksLifecyclePhases;
var LComp: TDeepBaseRuntimeComponent;
begin
  LComp := TDeepBaseRuntimeComponent.Create('track1-comp');
  try
    Assert.AreEqual<Integer>(0, LComp.PhaseCount);
    LComp.Configure; LComp.Initialize; LComp.Start; LComp.Stop; LComp.Shutdown;
    Assert.AreEqual<Integer>(5, LComp.PhaseCount);
    Assert.AreEqual('Shutdown', LComp.LastPhase);
  finally
    LComp.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSQLiteLocalAndErrorHandler);

end.

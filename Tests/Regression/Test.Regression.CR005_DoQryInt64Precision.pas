unit Test.Regression.CR005_DoQryInt64Precision;

interface

uses
  System.SysUtils,
  FireDAC.Comp.Client,
  DUnitX.TestFramework,
  Test.Regression.Base,
  DeepBase.DB.DoQry;

type
  [TestFixture]
  [Category('regression')]
  TCR005_DoQryInt64PrecisionTest = class(TRegressionTestBase)
  private
    FConnection: TFDConnection;
  protected
    function GetBugNumber: string; override;
    function GetBugDescription: string; override;
    function GetFixDate: string; override;
    function GetPriority: string; override;
    function GetAffectedFile: string; override;
  public
    [Setup]
    procedure SetUp; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure Test_LargeInt64_GreaterThan2Pow53_PreservesPrecision;

    [Test]
    procedure Test_Int64Boundary_MaxValue_PreservesPrecision;

    [Test]
    procedure Test_FloatNumber_BindsAsFloat;
  end;

implementation

procedure TCR005_DoQryInt64PrecisionTest.SetUp;
var
  Q: TFDQuery;
begin
  inherited;
  UniDbInit(ExtractFilePath(ParamStr(0)));
  UniDbSetDirectSQLAllowed(True);

  FConnection := TFDConnection.Create(nil);
  FConnection.DriverName := 'SQLite';
  FConnection.Params.Database := ':memory:';
  FConnection.Open;

  Q := TFDQuery.Create(nil);
  try
    Q.Connection := FConnection;
    Q.SQL.Text := 'CREATE TABLE snowflake_ids (id INT64 PRIMARY KEY, tag TEXT, val REAL)';
    Q.ExecSQL;
  finally
    Q.Free;
  end;
end;

procedure TCR005_DoQryInt64PrecisionTest.TearDown;
begin
  UniDbSetDirectSQLAllowed(False);
  FConnection.Free;
  inherited;
end;

function TCR005_DoQryInt64PrecisionTest.GetBugNumber: string;
begin
  Result := 'CR-005';
end;

function TCR005_DoQryInt64PrecisionTest.GetBugDescription: string;
begin
  Result := 'DoQry BindJsonParams must bind integers as Int64 to prevent >2^53 precision loss';
end;

function TCR005_DoQryInt64PrecisionTest.GetFixDate: string;
begin
  Result := '2026-10-11';
end;

function TCR005_DoQryInt64PrecisionTest.GetPriority: string;
begin
  Result := 'P1';
end;

function TCR005_DoQryInt64PrecisionTest.GetAffectedFile: string;
begin
  Result := 'Persistence/DeepBase.DB.DoQry.pas';
end;

procedure TCR005_DoQryInt64PrecisionTest.Test_LargeInt64_GreaterThan2Pow53_PreservesPrecision;
var
  Ctx: TUniQueryContext;
  LId1, LId2: Int64;
  LCount: Int64;
  LFoundTag: string;
begin
  Ctx := UniDbMakeContext(FConnection, udbSQLite);

  // 2^53 = 9007199254740992.
  // In IEEE-754 double precision (53 bits significand), 2^53 + 1 and 2^53 + 2
  // collide when cast to double: both round to 9007199254740992.
  LId1 := 9007199254740993; // 2^53 + 1
  LId2 := 9007199254740995; // 2^53 + 3

  UniDbExec(
    'INSERT INTO snowflake_ids (id, tag) VALUES (:id, :tag)',
    Format('{"id": %d, "tag": "item1"}', [LId1]),
    Ctx
  );

  UniDbExec(
    'INSERT INTO snowflake_ids (id, tag) VALUES (:id, :tag)',
    Format('{"id": %d, "tag": "item2"}', [LId2]),
    Ctx
  );

  // Verify exact lookup by >2^53 integer ID
  LFoundTag := UniDbScalar(
    'SELECT tag FROM snowflake_ids WHERE id = :id',
    Format('{"id": %d}', [LId1]),
    Ctx
  );
  Assert.AreEqual('item1', LFoundTag, 'Lookup with 2^53 + 1 must match item1 without precision loss');

  LFoundTag := UniDbScalar(
    'SELECT tag FROM snowflake_ids WHERE id = :id',
    Format('{"id": %d}', [LId2]),
    Ctx
  );
  Assert.AreEqual('item2', LFoundTag, 'Lookup with 2^53 + 3 must match item2 without precision loss');

  // Verify count
  LCount := StrToInt64Def(UniDbScalar(
    'SELECT COUNT(*) FROM snowflake_ids WHERE id IN (:id1, :id2)',
    Format('{"id1": %d, "id2": %d}', [LId1, LId2]),
    Ctx
  ), 0);
  Assert.AreEqual(Int64(2), LCount, 'Both distinct >2^53 IDs must exist');
end;

procedure TCR005_DoQryInt64PrecisionTest.Test_Int64Boundary_MaxValue_PreservesPrecision;
var
  Ctx: TUniQueryContext;
  LMaxId: Int64;
  LFoundTag: string;
begin
  Ctx := UniDbMakeContext(FConnection, udbSQLite);

  // Int64.MaxValue = 9223372036854775807
  LMaxId := 9223372036854775807;

  UniDbExec(
    'INSERT INTO snowflake_ids (id, tag) VALUES (:id, :tag)',
    Format('{"id": %d, "tag": "max_val"}', [LMaxId]),
    Ctx
  );

  LFoundTag := UniDbScalar(
    'SELECT tag FROM snowflake_ids WHERE id = :id',
    Format('{"id": %d}', [LMaxId]),
    Ctx
  );
  Assert.AreEqual('max_val', LFoundTag, 'Int64.MaxValue binding must preserve full precision');
end;

procedure TCR005_DoQryInt64PrecisionTest.Test_FloatNumber_BindsAsFloat;
var
  Ctx: TUniQueryContext;
  LVal: string;
begin
  Ctx := UniDbMakeContext(FConnection, udbSQLite);

  UniDbExec(
    'INSERT INTO snowflake_ids (id, tag, val) VALUES (:id, :tag, :val)',
    '{"id": 1, "tag": "float_test", "val": 123.456}',
    Ctx
  );

  LVal := UniDbScalar(
    'SELECT val FROM snowflake_ids WHERE id = :id',
    '{"id": 1}',
    Ctx
  );
  Assert.IsTrue(StrToFloatDef(LVal, 0.0) > 123.4, 'Float values with dot must bind as floating point');
end;

initialization
  TDUnitX.RegisterTestFixture(TCR005_DoQryInt64PrecisionTest);

end.

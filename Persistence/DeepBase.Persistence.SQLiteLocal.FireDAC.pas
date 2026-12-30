{ ============================================================================
  Gate 0:
  1. 复用检查：现有最近邻是 Persistence\DeepBase.DB.Factory.pas:TDBConnectionFactory（实际读取）。
  2. 不复用理由：TDBConnectionFactory 绑定命名 PG/本地配置档（需先 Configure），无法按输入文件路径打开任意本地 SQLite 库（只读 query_only、WAL/DELETE 模式探测、BusyTimeout 与 BLOB 流参数化）且向调用方暴露 TFDConnection。
  3. 落位：Persistence\DeepBase.Persistence.SQLiteLocal.FireDAC.pas（DeepBase 既有 Persistence\ 分层目录）。
  ============================================================================ }

{ ============================================================================
  DeepBase.Persistence.SQLiteLocal.FireDAC
  Pure-RTL + FireDAC interface adapter for arbitrary local SQLite files.
  ============================================================================ }

unit DeepBase.Persistence.SQLiteLocal.FireDAC;

interface

uses
  System.SysUtils;

type
  TDbSqliteParamKind = (
    spkNull, spkString, spkInt64, spkInteger, spkFloat, spkBoolean, spkBytes
  );

  TDbSqliteParam = record
    Name: string;
    Kind: TDbSqliteParamKind;
    StrVal: string;
    Int64Val: Int64;
    FloatVal: Double;
    BoolVal: Boolean;
    BytesVal: TBytes;
    class function Str(const AName, AValue: string): TDbSqliteParam; static;
    class function I64(const AName: string; AValue: Int64): TDbSqliteParam; static;
    class function Int(const AName: string; AValue: Integer): TDbSqliteParam; static;
    class function Flt(const AName: string; AValue: Double): TDbSqliteParam; static;
    class function Bool(const AName: string; AValue: Boolean): TDbSqliteParam; static;
    class function Bytes(const AName: string; const AValue: TBytes): TDbSqliteParam; static;
    class function Null(const AName: string): TDbSqliteParam; static;
  end;

  TDbLocalSqliteOptions = record
    ReadOnly: Boolean;
    JournalMode: string;
    DetectWalWhenReadOnly: Boolean;
    BusyTimeoutMs: Integer;
    Synchronous: string;
    LockingMode: string;
    CreateParentDir: Boolean;
    RequireJournalMode: string;
    class function Default(AReadOnly: Boolean = False): TDbLocalSqliteOptions; static;
  end;

  IDbLocalSqliteCursor = interface
    ['{8F2C7E3A-6A4B-4D19-9E52-3C7D1A4B8E21}']
    function Eof: Boolean;
    procedure Next;
    function HasField(const AName: string): Boolean;
    function IsNull(const AIndex: Integer): Boolean; overload;
    function IsNull(const AName: string): Boolean; overload;
    function AsString(const AIndex: Integer): string; overload;
    function AsString(const AName: string): string; overload;
    function AsInt64(const AIndex: Integer): Int64; overload;
    function AsInt64(const AName: string): Int64; overload;
    function AsInteger(const AIndex: Integer): Integer; overload;
    function AsInteger(const AName: string): Integer; overload;
    function AsFloat(const AIndex: Integer): Double; overload;
    function AsFloat(const AName: string): Double; overload;
    function AsBoolean(const AIndex: Integer): Boolean; overload;
    function AsBoolean(const AName: string): Boolean; overload;
    function AsBytes(const AIndex: Integer): TBytes; overload;
    function AsBytes(const AName: string): TBytes; overload;
  end;

  IDbLocalSqliteSession = interface
    ['{4B9E1D6C-2F8A-43E7-B0C5-9D3A7F1E5C42}']
    function DbPath: string;
    function IsReadOnly: Boolean;
    procedure ExecSQL(const ASql: string); overload;
    procedure ExecSQL(const ASql: string; const AParams: array of TDbSqliteParam); overload;
    function ExecSQLAffected(const ASql: string): Int64; overload;
    function ExecSQLAffected(const ASql: string; const AParams: array of TDbSqliteParam): Int64; overload;
    function Query(const ASql: string): IDbLocalSqliteCursor; overload;
    function Query(const ASql: string; const AParams: array of TDbSqliteParam): IDbLocalSqliteCursor; overload;
    procedure BeginTrans;
    procedure BeginImmediate;
    procedure Commit;
    procedure Rollback;
    function InTransaction: Boolean;
    function TableExists(const ATableName: string): Boolean;
    function TableHasColumn(const ATableName, AColumnName: string): Boolean;
  end;

function OpenLocalSqliteSession(const ADbPath: string; AReadOnly: Boolean;
  const AInitSql: array of string): IDbLocalSqliteSession; overload;
function OpenLocalSqliteSession(const ADbPath: string;
  const AOptions: TDbLocalSqliteOptions;
  const AInitSql: array of string): IDbLocalSqliteSession; overload;
function OpenLocalSqliteSession(const ADbPath: string; AReadOnly: Boolean;
  const AJournalMode: string; ABusyTimeoutMs: Integer = 1500;
  ADetectWalOnReadOnly: Boolean = False; ACreateParentDir: Boolean = False;
  const ARequireJournalMode: string = ''): IDbLocalSqliteSession; overload;

implementation

uses
  System.Classes, System.IOUtils, Data.DB,
  FireDAC.Comp.Client, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Error, FireDAC.Stan.Def, FireDAC.Stan.Param,
  FireDAC.Stan.Async, FireDAC.Stan.ExprFuncs, FireDAC.DatS, FireDAC.DApt,
  FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef, FireDAC.Phys.SQLiteWrapper.Stat;

type
  TDbLocalSqliteCursor = class(TInterfacedObject, IDbLocalSqliteCursor)
  private
    FSessionRef: IInterface;
    FQuery: TFDQuery;
  public
    constructor Create(const ASessionRef: IInterface; AQuery: TFDQuery);
    destructor Destroy; override;
    function Eof: Boolean;
    procedure Next;
    function HasField(const AName: string): Boolean;
    function IsNull(const AIndex: Integer): Boolean; overload;
    function IsNull(const AName: string): Boolean; overload;
    function AsString(const AIndex: Integer): string; overload;
    function AsString(const AName: string): string; overload;
    function AsInt64(const AIndex: Integer): Int64; overload;
    function AsInt64(const AName: string): Int64; overload;
    function AsInteger(const AIndex: Integer): Integer; overload;
    function AsInteger(const AName: string): Integer; overload;
    function AsFloat(const AIndex: Integer): Double; overload;
    function AsFloat(const AName: string): Double; overload;
    function AsBoolean(const AIndex: Integer): Boolean; overload;
    function AsBoolean(const AName: string): Boolean; overload;
    function AsBytes(const AIndex: Integer): TBytes; overload;
    function AsBytes(const AName: string): TBytes; overload;
  end;

  TDbLocalSqliteSession = class(TInterfacedObject, IDbLocalSqliteSession)
  private
    FDbPath: string;
    FReadOnly: Boolean;
    FConn: TFDConnection;
    FInTrans: Boolean;
    function NewQuery(const ASql: string; const AParams: array of TDbSqliteParam): TFDQuery;
  public
    constructor Create(const ADbPath: string; AReadOnly: Boolean; AConn: TFDConnection);
    destructor Destroy; override;
    function DbPath: string;
    function IsReadOnly: Boolean;
    procedure ExecSQL(const ASql: string); overload;
    procedure ExecSQL(const ASql: string; const AParams: array of TDbSqliteParam); overload;
    function ExecSQLAffected(const ASql: string): Int64; overload;
    function ExecSQLAffected(const ASql: string; const AParams: array of TDbSqliteParam): Int64; overload;
    function Query(const ASql: string): IDbLocalSqliteCursor; overload;
    function Query(const ASql: string; const AParams: array of TDbSqliteParam): IDbLocalSqliteCursor; overload;
    procedure BeginTrans;
    procedure BeginImmediate;
    procedure Commit;
    procedure Rollback;
    function InTransaction: Boolean;
    function TableExists(const ATableName: string): Boolean;
    function TableHasColumn(const ATableName, AColumnName: string): Boolean;
  end;

function IsSafeSqliteIdent(const AName: string): Boolean;
var I: Integer;
begin
  Result := AName <> '';
  for I := 1 to Length(AName) do
    if not CharInSet(AName[I], ['a'..'z', 'A'..'Z', '0'..'9', '_']) then
      Exit(False);
end;

function FileHasWalHeader(const APath: string): Boolean;
var LF: THandle; LHdr: array[0..19] of Byte;
begin
  Result := False;
  LF := FileOpen(APath, fmOpenRead or fmShareDenyNone);
  if LF <> THandle(-1) then
  try
    Result := (FileRead(LF, LHdr, 20) = 20) and (LHdr[18] = 2);
  finally
    FileClose(LF);
  end;
end;

procedure BindParamValue(AParam: TFDParam; const ASpec: TDbSqliteParam);
var LStream: TMemoryStream;
begin
  case ASpec.Kind of
    spkNull: begin AParam.DataType := ftWideString; AParam.Clear; end;
    spkString: AParam.AsString := ASpec.StrVal;
    spkInt64: AParam.AsLargeInt := ASpec.Int64Val;
    spkInteger: AParam.AsInteger := Integer(ASpec.Int64Val);
    spkFloat: AParam.AsFloat := ASpec.FloatVal;
    spkBoolean: AParam.AsInteger := Ord(ASpec.BoolVal);
    spkBytes:
      begin
        LStream := TMemoryStream.Create;
        try
          if Length(ASpec.BytesVal) > 0 then
            LStream.WriteBuffer(ASpec.BytesVal[0], Length(ASpec.BytesVal));
          LStream.Position := 0;
          AParam.DataType := ftBlob;
          AParam.LoadFromStream(LStream, ftBlob);
        finally
          LStream.Free;
        end;
      end;
  end;
end;

procedure BindParams(AQuery: TFDQuery; const AParams: array of TDbSqliteParam);
var I, J: Integer; LMatched: Boolean;
begin
  for I := 0 to High(AParams) do
  begin
    LMatched := False;
    for J := 0 to AQuery.Params.Count - 1 do
      if SameText(AQuery.Params[J].Name, AParams[I].Name) then
      begin
        BindParamValue(AQuery.Params[J], AParams[I]);
        LMatched := True;
      end;
    if not LMatched then
      raise EArgumentException.CreateFmt('SQLite parameter not found: %s', [AParams[I].Name]);
  end;
end;

{ TDbSqliteParam }

class function TDbSqliteParam.Str(const AName, AValue: string): TDbSqliteParam;
begin Result := Default(TDbSqliteParam); Result.Name := AName; Result.Kind := spkString; Result.StrVal := AValue; end;
class function TDbSqliteParam.I64(const AName: string; AValue: Int64): TDbSqliteParam;
begin Result := Default(TDbSqliteParam); Result.Name := AName; Result.Kind := spkInt64; Result.Int64Val := AValue; end;
class function TDbSqliteParam.Int(const AName: string; AValue: Integer): TDbSqliteParam;
begin Result := Default(TDbSqliteParam); Result.Name := AName; Result.Kind := spkInteger; Result.Int64Val := AValue; end;
class function TDbSqliteParam.Flt(const AName: string; AValue: Double): TDbSqliteParam;
begin Result := Default(TDbSqliteParam); Result.Name := AName; Result.Kind := spkFloat; Result.FloatVal := AValue; end;
class function TDbSqliteParam.Bool(const AName: string; AValue: Boolean): TDbSqliteParam;
begin Result := Default(TDbSqliteParam); Result.Name := AName; Result.Kind := spkBoolean; Result.BoolVal := AValue; end;
class function TDbSqliteParam.Bytes(const AName: string; const AValue: TBytes): TDbSqliteParam;
begin Result := Default(TDbSqliteParam); Result.Name := AName; Result.Kind := spkBytes; Result.BytesVal := Copy(AValue, 0, Length(AValue)); end;
class function TDbSqliteParam.Null(const AName: string): TDbSqliteParam;
begin Result := Default(TDbSqliteParam); Result.Name := AName; Result.Kind := spkNull; end;

{ TDbLocalSqliteOptions }

class function TDbLocalSqliteOptions.Default(AReadOnly: Boolean): TDbLocalSqliteOptions;
begin
  Result := System.Default(TDbLocalSqliteOptions);
  Result.ReadOnly := AReadOnly;
  Result.BusyTimeoutMs := 1500;
  Result.Synchronous := 'Full';
  Result.LockingMode := 'Normal';
end;

{ TDbLocalSqliteCursor }

constructor TDbLocalSqliteCursor.Create(const ASessionRef: IInterface; AQuery: TFDQuery);
begin inherited Create; FSessionRef := ASessionRef; FQuery := AQuery; end;
destructor TDbLocalSqliteCursor.Destroy;
begin FQuery.Free; FSessionRef := nil; inherited; end;
function TDbLocalSqliteCursor.Eof: Boolean; begin Result := FQuery.Eof; end;
procedure TDbLocalSqliteCursor.Next; begin FQuery.Next; end;
function TDbLocalSqliteCursor.HasField(const AName: string): Boolean; begin Result := FQuery.FindField(AName) <> nil; end;
function TDbLocalSqliteCursor.IsNull(const AIndex: Integer): Boolean; begin Result := FQuery.Fields[AIndex].IsNull; end;
function TDbLocalSqliteCursor.IsNull(const AName: string): Boolean; begin Result := FQuery.FieldByName(AName).IsNull; end;
function TDbLocalSqliteCursor.AsString(const AIndex: Integer): string; begin Result := FQuery.Fields[AIndex].AsString; end;
function TDbLocalSqliteCursor.AsString(const AName: string): string; begin Result := FQuery.FieldByName(AName).AsString; end;
function TDbLocalSqliteCursor.AsInt64(const AIndex: Integer): Int64; begin Result := FQuery.Fields[AIndex].AsLargeInt; end;
function TDbLocalSqliteCursor.AsInt64(const AName: string): Int64; begin Result := FQuery.FieldByName(AName).AsLargeInt; end;
function TDbLocalSqliteCursor.AsInteger(const AIndex: Integer): Integer; begin Result := FQuery.Fields[AIndex].AsInteger; end;
function TDbLocalSqliteCursor.AsInteger(const AName: string): Integer; begin Result := FQuery.FieldByName(AName).AsInteger; end;
function TDbLocalSqliteCursor.AsFloat(const AIndex: Integer): Double; begin Result := FQuery.Fields[AIndex].AsFloat; end;
function TDbLocalSqliteCursor.AsFloat(const AName: string): Double; begin Result := FQuery.FieldByName(AName).AsFloat; end;
function TDbLocalSqliteCursor.AsBoolean(const AIndex: Integer): Boolean; begin Result := FQuery.Fields[AIndex].AsInteger <> 0; end;
function TDbLocalSqliteCursor.AsBoolean(const AName: string): Boolean; begin Result := FQuery.FieldByName(AName).AsInteger <> 0; end;
function TDbLocalSqliteCursor.AsBytes(const AIndex: Integer): TBytes; begin Result := FQuery.Fields[AIndex].AsBytes; end;
function TDbLocalSqliteCursor.AsBytes(const AName: string): TBytes; begin Result := FQuery.FieldByName(AName).AsBytes; end;

{ TDbLocalSqliteSession }

constructor TDbLocalSqliteSession.Create(const ADbPath: string; AReadOnly: Boolean; AConn: TFDConnection);
begin inherited Create; FDbPath := ADbPath; FReadOnly := AReadOnly; FConn := AConn; end;

destructor TDbLocalSqliteSession.Destroy;
begin
  if (FConn <> nil) and FInTrans then try FConn.ExecSQL('ROLLBACK'); except end;
  FConn.Free;
  inherited;
end;

function TDbLocalSqliteSession.NewQuery(const ASql: string; const AParams: array of TDbSqliteParam): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  try
    Result.Connection := FConn;
    Result.SQL.Text := ASql;
    if Length(AParams) > 0 then BindParams(Result, AParams);
  except
    Result.Free;
    raise;
  end;
end;

function TDbLocalSqliteSession.DbPath: string; begin Result := FDbPath; end;
function TDbLocalSqliteSession.IsReadOnly: Boolean; begin Result := FReadOnly; end;
procedure TDbLocalSqliteSession.ExecSQL(const ASql: string); begin ExecSQLAffected(ASql, []); end;
procedure TDbLocalSqliteSession.ExecSQL(const ASql: string; const AParams: array of TDbSqliteParam); begin ExecSQLAffected(ASql, AParams); end;
function TDbLocalSqliteSession.ExecSQLAffected(const ASql: string): Int64; begin Result := ExecSQLAffected(ASql, []); end;
function TDbLocalSqliteSession.Query(const ASql: string): IDbLocalSqliteCursor; begin Result := Query(ASql, []); end;
procedure TDbLocalSqliteSession.BeginTrans; begin ExecSQL('BEGIN'); FInTrans := True; end;
procedure TDbLocalSqliteSession.BeginImmediate; begin ExecSQL('BEGIN IMMEDIATE'); FInTrans := True; end;
procedure TDbLocalSqliteSession.Commit; begin ExecSQL('COMMIT'); FInTrans := False; end;
procedure TDbLocalSqliteSession.Rollback; begin try ExecSQL('ROLLBACK'); finally FInTrans := False; end; end;
function TDbLocalSqliteSession.InTransaction: Boolean; begin Result := FInTrans or ((FConn <> nil) and FConn.InTransaction); end;

function TDbLocalSqliteSession.ExecSQLAffected(const ASql: string; const AParams: array of TDbSqliteParam): Int64;
var LQ: TFDQuery;
begin
  LQ := NewQuery(ASql, AParams);
  try LQ.ExecSQL; Result := LQ.RowsAffected; finally LQ.Free; end;
end;

function TDbLocalSqliteSession.Query(const ASql: string; const AParams: array of TDbSqliteParam): IDbLocalSqliteCursor;
var LQ: TFDQuery;
begin
  LQ := NewQuery(ASql, AParams);
  try LQ.Open; Result := TDbLocalSqliteCursor.Create(Self, LQ); except LQ.Free; raise; end;
end;

function TDbLocalSqliteSession.TableExists(const ATableName: string): Boolean;
begin
  Result := not Query('SELECT 1 FROM sqlite_master WHERE type=''table'' AND name=:n',
    [TDbSqliteParam.Str('n', ATableName)]).Eof;
end;

function TDbLocalSqliteSession.TableHasColumn(const ATableName, AColumnName: string): Boolean;
var LCur: IDbLocalSqliteCursor;
begin
  Result := False;
  if not IsSafeSqliteIdent(ATableName) then
    raise EArgumentException.CreateFmt('Unsafe SQLite table identifier: %s', [ATableName]);
  LCur := Query('PRAGMA table_info(' + ATableName + ')');
  while not LCur.Eof do
  begin
    if SameText(LCur.AsString('name'), AColumnName) then Exit(True);
    LCur.Next;
  end;
end;

function OpenLocalSqliteSession(const ADbPath: string;
  const AOptions: TDbLocalSqliteOptions;
  const AInitSql: array of string): IDbLocalSqliteSession;
var
  LConn: TFDConnection;
  LLink: TFDPhysSQLiteDriverLink;
  LDir, LMode: string;
  LCur: IDbLocalSqliteCursor;
  LIsMemory: Boolean;
  I: Integer;
begin
  LIsMemory := SameText(ADbPath, ':memory:');
  if AOptions.ReadOnly and (not LIsMemory) and ((ADbPath = '') or (not TFile.Exists(ADbPath))) then Exit(nil);
  if (not AOptions.ReadOnly) and AOptions.CreateParentDir and (not LIsMemory) then
  begin
    LDir := ExtractFileDir(ADbPath);
    if (LDir <> '') and (not TDirectory.Exists(LDir)) then TDirectory.CreateDirectory(LDir);
  end;
  LConn := TFDConnection.Create(nil);
  try
    LLink := TFDPhysSQLiteDriverLink.Create(LConn);
    LLink.DriverID := 'SQLite';
    LConn.DriverName := 'SQLite';
    LConn.LoginPrompt := False;
    LConn.FormatOptions.OwnMapRules := True;
    with LConn.FormatOptions.MapRules.Add do
    begin
      SourceDataType := dtInt32;
      TargetDataType := dtInt64;
    end;
    LConn.Params.Database := ADbPath;
    if AOptions.LockingMode <> '' then LConn.Params.Add('LockingMode=' + AOptions.LockingMode);
    if AOptions.Synchronous <> '' then LConn.Params.Add('Synchronous=' + AOptions.Synchronous);
    if AOptions.BusyTimeoutMs > 0 then LConn.Params.Add('BusyTimeout=' + IntToStr(AOptions.BusyTimeoutMs));
    if AOptions.ReadOnly then
    begin
      LConn.Params.Add('OpenMode=ReadOnly');
      if AOptions.DetectWalWhenReadOnly and (not LIsMemory) and FileHasWalHeader(ADbPath) then
        LConn.Params.Add('JournalMode=WAL');
    end
    else
    begin
      LConn.Params.Add('OpenMode=CreateUTF8');
      if AOptions.JournalMode <> '' then LConn.Params.Add('JournalMode=' + AOptions.JournalMode);
    end;
    LConn.Connected := True;
    Result := TDbLocalSqliteSession.Create(ADbPath, AOptions.ReadOnly, LConn);
    LConn := nil;
  except
    LConn.Free;
    raise;
  end;
  if AOptions.ReadOnly then
    Result.ExecSQL('PRAGMA query_only=ON')
  else
  begin
    if AOptions.RequireJournalMode <> '' then
    begin
      if not IsSafeSqliteIdent(AOptions.RequireJournalMode) then
        raise EArgumentException.CreateFmt('Unsafe SQLite journal mode: %s', [AOptions.RequireJournalMode]);
      LCur := Result.Query('PRAGMA journal_mode=' + UpperCase(AOptions.RequireJournalMode));
      if LCur.Eof then LMode := '' else LMode := LowerCase(Trim(LCur.AsString(0)));
      if LMode <> LowerCase(AOptions.RequireJournalMode) then
        raise Exception.Create('LEDGER_JOURNAL_MODE_NOT_' + UpperCase(AOptions.RequireJournalMode) + ':' + LMode);
    end;
    for I := 0 to High(AInitSql) do
      if Trim(AInitSql[I]) <> '' then Result.ExecSQL(AInitSql[I]);
  end;
end;

function OpenLocalSqliteSession(const ADbPath: string; AReadOnly: Boolean;
  const AInitSql: array of string): IDbLocalSqliteSession;
begin
  Result := OpenLocalSqliteSession(ADbPath, TDbLocalSqliteOptions.Default(AReadOnly), AInitSql);
end;

function OpenLocalSqliteSession(const ADbPath: string; AReadOnly: Boolean;
  const AJournalMode: string; ABusyTimeoutMs: Integer;
  ADetectWalOnReadOnly: Boolean; ACreateParentDir: Boolean;
  const ARequireJournalMode: string): IDbLocalSqliteSession;
var LOpts: TDbLocalSqliteOptions;
begin
  LOpts := TDbLocalSqliteOptions.Default(AReadOnly);
  LOpts.JournalMode := AJournalMode;
  LOpts.BusyTimeoutMs := ABusyTimeoutMs;
  LOpts.DetectWalWhenReadOnly := ADetectWalOnReadOnly;
  LOpts.CreateParentDir := ACreateParentDir;
  LOpts.RequireJournalMode := ARequireJournalMode;
  Result := OpenLocalSqliteSession(ADbPath, LOpts, []);
end;

end.

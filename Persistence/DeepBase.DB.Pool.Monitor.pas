unit DeepBase.DB.Pool.Monitor;

{*******************************************************************************
  DeepBase.DB.Pool.Monitor - Connection Pool Types, Profile Validation,
  Connection Configuration, and Statistics Formatting Helpers.

  Belongs to: DeepBasePersistence (zero UI / non-persistence dependencies)
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.TimeSpan,
  FireDAC.Comp.Client, DeepBase.Exceptions;

type
  /// <summary>Supported database engine types.</summary>
  TDatabaseType = (
    dbSQLite,
    dbMySQL,
    dbPostgreSQL,
    dbSQLServer,
    dbOracle,
    dbFirebird,
    dbInterBase
  );

  /// <summary>Explicit database connection profile for app-level named pools.</summary>
  TDBConnectionProfile = record
    DatabaseType: TDatabaseType;
    Database: string;
    Host: string;
    Port: Integer;
    Username: string;
    Password: string;
    CharacterSet: string;
    ApplicationName: string;
    SSLMode: string;
    VendorLib: string;
    SQLiteLockingMode: string;
    SQLiteSynchronous: string;
    SQLiteJournalMode: string;
    SQLiteOpenMode: string;
    ConnectTimeoutSec: Integer;
    CommandTimeoutSec: Integer;
    Pooled: Boolean;
    PoolMaxItems: Integer;
    ExtraParams: string;

    class function SQLite(const DatabasePath: string): TDBConnectionProfile; static;
    class function PostgreSQL(const Host, Database, Username,
      Password: string; Port: Integer = 5432): TDBConnectionProfile; static;
    procedure Validate;
    function SameConnectionAs(const Other: TDBConnectionProfile): Boolean;
  end;

  /// <summary>Pooled connection lifecycle state.</summary>
  TConnectionState = (
    csIdle,
    csInUse,
    csInvalid,
    csValidating
  );

  /// <summary>Pool monitoring event kinds.</summary>
  TPoolEventType = (
    peConnectionCreated,
    peConnectionDestroyed,
    peConnectionAcquired,
    peConnectionReleased,
    peConnectionValidated,
    peConnectionInvalidated,
    peConnectionLeakDetected,
    pePoolExhausted
  );

  /// <summary>Pool monitoring callback event.</summary>
  TPoolEvent = procedure(Sender: TObject; EventType: TPoolEventType;
    const Message: string) of object;

  /// <summary>Pool runtime statistics snapshot.</summary>
  TPoolStatistics = record
    TotalConnections: Integer;
    ActiveConnections: Integer;
    IdleConnections: Integer;
    WaitingRequests: Integer;
    TotalAcquires: Int64;
    TotalReleases: Int64;
    TotalCreates: Int64;
    TotalDestroys: Int64;
    TotalTimeouts: Int64;
    TotalValidations: Int64;
    TotalInvalidations: Int64;
    AverageWaitTimeMs: Double;
    MaxWaitTimeMs: Int64;
    LeaksDetected: Integer;
    PoolUptime: TTimeSpan;
    function ToString: string;
  end;

  /// <summary>Connection pool tuning and health-check configuration.</summary>
  TPoolConfig = record
    MinSize: Integer;
    MaxSize: Integer;
    AcquireTimeoutMs: Cardinal;
    IdleTimeoutSec: Integer;
    MaxLifetimeSec: Integer;
    ValidationIntervalSec: Integer;
    LeakDetectionThresholdSec: Integer;
    ValidationQuery: string;
    AutoCommit: Boolean;
    class function Default: TPoolConfig; static;
  end;

function PoolDatabaseTypeToText(DatabaseType: TDatabaseType): string;
function PoolDriverNameForType(DatabaseType: TDatabaseType): string;
function PoolDefaultValidationQuery(DatabaseType: TDatabaseType): string;
function SamePoolConfig(const Left, Right: TPoolConfig): Boolean;
function SplitConnStrRight(const S: string; FieldCount: Integer): TArray<string>;
procedure ApplyExtraParamsToConnection(Conn: TFDConnection; const ExtraParams: string);
procedure ConfigureConnectionFromProfileHelper(Conn: TFDConnection;
  const AProfile: TDBConnectionProfile; const AConfig: TPoolConfig);
procedure ConfigureLegacyConnectionHelper(Conn: TFDConnection;
  ADatabaseType: TDatabaseType; const AConnectionString: string;
  const AConfig: TPoolConfig);

implementation

function PoolDatabaseTypeToText(DatabaseType: TDatabaseType): string;
begin
  case DatabaseType of
    dbSQLite: Result := 'SQLite';
    dbMySQL: Result := 'MySQL';
    dbPostgreSQL: Result := 'PostgreSQL';
    dbSQLServer: Result := 'SQLServer';
    dbOracle: Result := 'Oracle';
    dbFirebird: Result := 'Firebird';
    dbInterBase: Result := 'InterBase';
  else
    Result := 'Unknown';
  end;
end;

function PoolDriverNameForType(DatabaseType: TDatabaseType): string;
begin
  case DatabaseType of
    dbSQLite:     Result := 'SQLite';
    dbMySQL:      Result := 'MySQL';
    dbPostgreSQL: Result := 'PG';
    dbSQLServer:  Result := 'MSSQL';
    dbOracle:     Result := 'Ora';
    dbFirebird:   Result := 'FB';
    dbInterBase:  Result := 'IB';
  else
    Result := 'SQLite';
  end;
end;

function PoolDefaultValidationQuery(DatabaseType: TDatabaseType): string;
begin
  case DatabaseType of
    dbSQLite, dbMySQL, dbPostgreSQL, dbSQLServer:
      Result := 'SELECT 1';
    dbOracle:
      Result := 'SELECT 1 FROM DUAL';
    dbFirebird, dbInterBase:
      Result := 'SELECT 1 FROM RDB$DATABASE';
  else
    Result := 'SELECT 1';
  end;
end;

function SamePoolConfig(const Left, Right: TPoolConfig): Boolean;
begin
  Result :=
    (Left.MinSize = Right.MinSize) and
    (Left.MaxSize = Right.MaxSize) and
    (Left.AcquireTimeoutMs = Right.AcquireTimeoutMs) and
    (Left.IdleTimeoutSec = Right.IdleTimeoutSec) and
    (Left.MaxLifetimeSec = Right.MaxLifetimeSec) and
    (Left.ValidationIntervalSec = Right.ValidationIntervalSec) and
    (Left.LeakDetectionThresholdSec = Right.LeakDetectionThresholdSec) and
    (Left.ValidationQuery = Right.ValidationQuery) and
    (Left.AutoCommit = Right.AutoCommit);
end;

function SplitConnStrRight(const S: string; FieldCount: Integer): TArray<string>;
begin
  SetLength(Result, FieldCount);
  var Remaining := S;
  for var I := FieldCount - 1 downto 1 do
  begin
    var Sep := Remaining.LastDelimiter(';');
    if Sep < 0 then
    begin
      Result[I] := Remaining;
      SetLength(Result, I + 1);
      Exit;
    end;
    Result[I] := Remaining.Substring(Sep + 1);
    Remaining := Remaining.Substring(0, Sep);
  end;
  Result[0] := Remaining;
end;

procedure ApplyExtraParamsToConnection(Conn: TFDConnection;
  const ExtraParams: string);
var
  Items: TArray<string>;
  Item: string;
  Sep: Integer;
  Key, Value: string;
begin
  if ExtraParams = '' then
    Exit;

  Items := ExtraParams.Split([';']);
  for Item in Items do
  begin
    if Trim(Item) = '' then
      Continue;

    Sep := Item.IndexOf('=');
    if Sep <= 0 then
      Continue;

    Key := Trim(Item.Substring(0, Sep));
    Value := Trim(Item.Substring(Sep + 1));
    if Key <> '' then
      Conn.Params.Values[Key] := Value;
  end;
end;

procedure ConfigureConnectionFromProfileHelper(Conn: TFDConnection;
  const AProfile: TDBConnectionProfile; const AConfig: TPoolConfig);
begin
  Conn.DriverName := PoolDriverNameForType(AProfile.DatabaseType);

  case AProfile.DatabaseType of
    dbSQLite:
      begin
        Conn.Params.Database := AProfile.Database;
        Conn.Params.Values['LockingMode'] := AProfile.SQLiteLockingMode;
        Conn.Params.Values['Synchronous'] := AProfile.SQLiteSynchronous;
        Conn.Params.Values['JournalMode'] := AProfile.SQLiteJournalMode;
        Conn.Params.Values['OpenMode'] := AProfile.SQLiteOpenMode;
      end;

    dbPostgreSQL:
      begin
        Conn.Params.Values['Server'] := AProfile.Host;
        Conn.Params.Values['Port'] := IntToStr(AProfile.Port);
        Conn.Params.Database := AProfile.Database;
        Conn.Params.UserName := AProfile.Username;
        Conn.Params.Password := AProfile.Password;
        Conn.Params.Values['CharacterSet'] := AProfile.CharacterSet;
        Conn.Params.Values['ApplicationName'] := AProfile.ApplicationName;
        if AProfile.SSLMode <> '' then
          Conn.Params.Values['PGAdvanced'] := 'sslmode=' + AProfile.SSLMode;
        if AProfile.ConnectTimeoutSec > 0 then
          Conn.Params.Values['LoginTimeout'] := IntToStr(AProfile.ConnectTimeoutSec);
        if AProfile.VendorLib <> '' then
          Conn.Params.Values['VendorLib'] := AProfile.VendorLib;
        if AProfile.Pooled then
        begin
          Conn.Params.Values['Pooled'] := 'True';
          if AProfile.PoolMaxItems > 0 then
            Conn.Params.Values['POOL_MaximumItems'] := IntToStr(AProfile.PoolMaxItems);
        end;
      end;
  else
    begin
      Conn.Params.Database := AProfile.Database;
      if AProfile.Host <> '' then
        Conn.Params.Values['Server'] := AProfile.Host;
      if AProfile.Port > 0 then
        Conn.Params.Values['Port'] := IntToStr(AProfile.Port);
      if AProfile.Username <> '' then
        Conn.Params.UserName := AProfile.Username;
      if AProfile.Password <> '' then
        Conn.Params.Password := AProfile.Password;
    end;
  end;

  ApplyExtraParamsToConnection(Conn, AProfile.ExtraParams);
  Conn.LoginPrompt := False;
  Conn.TxOptions.AutoCommit := AConfig.AutoCommit;
  Conn.ResourceOptions.AutoReconnect := True;
  Conn.ResourceOptions.KeepConnection := True;
  if AProfile.CommandTimeoutSec > 0 then
    Conn.ResourceOptions.CmdExecTimeout := AProfile.CommandTimeoutSec * 1000;
end;

procedure ConfigureLegacyConnectionHelper(Conn: TFDConnection;
  ADatabaseType: TDatabaseType; const AConnectionString: string;
  const AConfig: TPoolConfig);
begin
  Conn.DriverName := PoolDriverNameForType(ADatabaseType);

  case ADatabaseType of
    dbSQLite:
      begin
        Conn.Params.Database := AConnectionString;
        Conn.Params.Values['LockingMode'] := 'Normal';
        Conn.Params.Values['Synchronous'] := 'Normal';
        Conn.Params.Values['JournalMode'] := 'WAL';
        Conn.Params.Values['OpenMode'] := 'CreateUTF8';
      end;

    dbMySQL:
      begin
        var Parts := SplitConnStrRight(AConnectionString, 5);
        if Length(Parts) >= 5 then
        begin
          Conn.Params.Values['Server'] := Parts[0];
          Conn.Params.Values['Port'] := Parts[1];
          Conn.Params.Database := Parts[2];
          Conn.Params.UserName := Parts[3];
          Conn.Params.Password := Parts[4];
        end
        else
          Conn.Params.Database := AConnectionString;
        Conn.Params.Values['CharacterSet'] := 'utf8mb4';
      end;

    dbPostgreSQL:
      begin
        var Parts := SplitConnStrRight(AConnectionString, 5);
        if Length(Parts) >= 5 then
        begin
          Conn.Params.Values['Server'] := Parts[0];
          Conn.Params.Values['Port'] := Parts[1];
          Conn.Params.Database := Parts[2];
          Conn.Params.UserName := Parts[3];
          Conn.Params.Password := Parts[4];
        end
        else
          Conn.Params.Database := AConnectionString;
        Conn.Params.Values['CharacterSet'] := 'UTF8';
      end;

    dbSQLServer:
      begin
        var Parts := SplitConnStrRight(AConnectionString, 4);
        if Length(Parts) >= 4 then
        begin
          Conn.Params.Values['Server'] := Parts[0];
          Conn.Params.Database := Parts[1];
          Conn.Params.UserName := Parts[2];
          Conn.Params.Password := Parts[3];
        end
        else
          Conn.Params.Database := AConnectionString;
      end;

    dbOracle:
      begin
        var Parts := SplitConnStrRight(AConnectionString, 3);
        if Length(Parts) >= 3 then
        begin
          Conn.Params.Database := Parts[0];
          Conn.Params.UserName := Parts[1];
          Conn.Params.Password := Parts[2];
        end
        else
          Conn.Params.Database := AConnectionString;
      end;

    dbFirebird, dbInterBase:
      begin
        var Parts := SplitConnStrRight(AConnectionString, 4);
        if Length(Parts) >= 4 then
        begin
          Conn.Params.Database := Parts[0];
          Conn.Params.UserName := Parts[1];
          Conn.Params.Password := Parts[2];
          Conn.Params.Values['CharacterSet'] := 'UTF8';
        end
        else
          Conn.Params.Database := AConnectionString;
      end;
  end;

  Conn.LoginPrompt := False;
  Conn.TxOptions.AutoCommit := AConfig.AutoCommit;
  Conn.ResourceOptions.AutoReconnect := True;
  Conn.ResourceOptions.KeepConnection := True;
end;

{ TPoolStatistics }

function TPoolStatistics.ToString: string;
begin
  Result := Format(
    'Connection pool statistics' + sLineBreak +
    '  Total connections: %d' + sLineBreak +
    '  Active connections: %d' + sLineBreak +
    '  Idle connections: %d' + sLineBreak +
    '  Waiting requests: %d' + sLineBreak +
    '  Total acquires: %d' + sLineBreak +
    '  Total releases: %d' + sLineBreak +
    '  Total creates: %d' + sLineBreak +
    '  Total destroys: %d' + sLineBreak +
    '  Timeouts: %d' + sLineBreak +
    '  Validations: %d' + sLineBreak +
    '  Invalidations: %d' + sLineBreak +
    '  Average wait: %.2f ms' + sLineBreak +
    '  Max wait: %d ms' + sLineBreak +
    '  Leaks detected: %d' + sLineBreak +
    '  Uptime: %s',
    [TotalConnections, ActiveConnections, IdleConnections, WaitingRequests,
     TotalAcquires, TotalReleases, TotalCreates, TotalDestroys,
     TotalTimeouts, TotalValidations, TotalInvalidations,
     AverageWaitTimeMs, MaxWaitTimeMs, LeaksDetected,
     Format('%d days %d hours %d minutes',
       [Trunc(PoolUptime.TotalDays), PoolUptime.Hours, PoolUptime.Minutes])]);
end;

{ TDBConnectionProfile }

class function TDBConnectionProfile.SQLite(
  const DatabasePath: string): TDBConnectionProfile;
begin
  Result := Default(TDBConnectionProfile);
  Result.DatabaseType := dbSQLite;
  Result.Database := DatabasePath;
  Result.SQLiteLockingMode := 'Normal';
  Result.SQLiteSynchronous := 'Normal';
  Result.SQLiteJournalMode := 'WAL';
  Result.SQLiteOpenMode := 'CreateUTF8';
  Result.CharacterSet := 'UTF8';
  Result.ApplicationName := 'DeepBase';
  Result.ConnectTimeoutSec := 30;
  Result.CommandTimeoutSec := 0;
  Result.Pooled := False;
  Result.PoolMaxItems := 0;
end;

class function TDBConnectionProfile.PostgreSQL(const Host, Database, Username,
  Password: string; Port: Integer): TDBConnectionProfile;
begin
  Result := Default(TDBConnectionProfile);
  Result.DatabaseType := dbPostgreSQL;
  Result.Host := Host;
  Result.Port := Port;
  Result.Database := Database;
  Result.Username := Username;
  Result.Password := Password;
  Result.CharacterSet := 'UTF8';
  Result.ApplicationName := 'DeepBase';
  Result.SSLMode := 'prefer';
  Result.ConnectTimeoutSec := 30;
  Result.CommandTimeoutSec := 0;
  Result.Pooled := False;
  Result.PoolMaxItems := 0;
end;

procedure TDBConnectionProfile.Validate;
begin
  case DatabaseType of
    dbSQLite:
      begin
        if Trim(Database) = '' then
          raise EDatabaseException.Create('SQLite profile requires a database path');
      end;

    dbPostgreSQL:
      begin
        if Trim(Host) = '' then
          raise EDatabaseException.Create('PostgreSQL profile requires a host');
        if (Port <= 0) or (Port > 65535) then
          raise EDatabaseException.CreateFmt('PostgreSQL profile has invalid port: %d', [Port]);
        if Trim(Database) = '' then
          raise EDatabaseException.Create('PostgreSQL profile requires a database name');
        if Trim(Username) = '' then
          raise EDatabaseException.Create('PostgreSQL profile requires a username');
      end;
  else
    raise EDatabaseException.CreateFmt(
      'Explicit connection profiles currently support SQLite and PostgreSQL only, not %s',
      [PoolDatabaseTypeToText(DatabaseType)]);
  end;

  if ConnectTimeoutSec < 0 then
    raise EDatabaseException.Create('Connection profile connect timeout must be >= 0');
  if CommandTimeoutSec < 0 then
    raise EDatabaseException.Create('Connection profile command timeout must be >= 0');
  if PoolMaxItems < 0 then
    raise EDatabaseException.Create('Connection profile pool max items must be >= 0');
end;

function TDBConnectionProfile.SameConnectionAs(
  const Other: TDBConnectionProfile): Boolean;
begin
  Result :=
    (DatabaseType = Other.DatabaseType) and
    (Database = Other.Database) and
    SameText(Host, Other.Host) and
    (Port = Other.Port) and
    (Username = Other.Username) and
    (Password = Other.Password) and
    (CharacterSet = Other.CharacterSet) and
    (ApplicationName = Other.ApplicationName) and
    (SSLMode = Other.SSLMode) and
    (VendorLib = Other.VendorLib) and
    (SQLiteLockingMode = Other.SQLiteLockingMode) and
    (SQLiteSynchronous = Other.SQLiteSynchronous) and
    (SQLiteJournalMode = Other.SQLiteJournalMode) and
    (SQLiteOpenMode = Other.SQLiteOpenMode) and
    (ConnectTimeoutSec = Other.ConnectTimeoutSec) and
    (CommandTimeoutSec = Other.CommandTimeoutSec) and
    (Pooled = Other.Pooled) and
    (PoolMaxItems = Other.PoolMaxItems) and
    (ExtraParams = Other.ExtraParams);
end;

{ TPoolConfig }

class function TPoolConfig.Default: TPoolConfig;
begin
  Result.MinSize := 2;
  Result.MaxSize := 10;
  Result.AcquireTimeoutMs := 30000;
  Result.IdleTimeoutSec := 300;
  Result.MaxLifetimeSec := 3600;
  Result.ValidationIntervalSec := 60;
  Result.LeakDetectionThresholdSec := 120;
  Result.ValidationQuery := 'SELECT 1';
  Result.AutoCommit := True;
end;

end.

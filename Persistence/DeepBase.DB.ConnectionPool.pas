{ ============================================================================
  DeepBase.DB.ConnectionPool - Database Connection Pool

  Version: 1.0
  Package: DeepBasePersistence
  Description: Simple connection pool for SQLite database.
  Thread Safety: All public methods are thread-safe.

  Usage:
    Pool := TDBConnectionPool.Create('path/to/db.sqlite', 5);
    try
      Conn := Pool.Acquire;
      try
        // use Conn
      finally
        Pool.Release(Conn);
      end;
    finally
      Pool.Free;
    end;
  ============================================================================ }

unit DeepBase.DB.ConnectionPool;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  FireDAC.Comp.Client,
  FireDAC.Stan.Def,
  FireDAC.Stan.Async,
  FireDAC.DApt,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef;

type
  /// <summary>
  /// Base exception for connection pool errors
  /// </summary>
  EConnectionPoolException = class(Exception);

  /// <summary>
  /// Raised when acquiring a connection times out
  /// </summary>
  EConnectionPoolTimeout = class(EConnectionPoolException);

  /// <summary>
  /// Connection wrapper with metadata
  /// </summary>
  TPooledConnection = class
  private
    FConnection: TFDConnection;
    FInUse: Boolean;
    FLastUsed: TDateTime;
    FCreatedAt: TDateTime;
  public
    constructor Create(AConnection: TFDConnection);
    destructor Destroy; override;

    property Connection: TFDConnection read FConnection;
    property InUse: Boolean read FInUse write FInUse;
    property LastUsed: TDateTime read FLastUsed write FLastUsed;
    property CreatedAt: TDateTime read FCreatedAt;
  end;

  /// <summary>
  /// Database connection pool
  /// </summary>
  TDBConnectionPool = class
  private
    FDBPath: string;
    FMaxPoolSize: Integer;
    FMinPoolSize: Integer;
    FConnectionTimeout: Integer; // seconds

    FPool: TObjectList<TPooledConnection>;
    FLock: TCriticalSection;
    FAvailableEvent: TEvent;
    FShuttingDown: Boolean;

    function CreateConnection: TFDConnection;
    function FindAvailableConnection: TPooledConnection;
    procedure ConfigureConnection(Conn: TFDConnection);

  public
    constructor Create(const ADBPath: string; AMaxPoolSize: Integer = 5);
    destructor Destroy; override;

    /// <summary>
    /// Shutdown connection pool and drain active connections (CR-403)
    /// </summary>
    procedure Shutdown;

    /// <summary>
    /// Acquire a connection from the pool (blocks if none available)
    /// </summary>
    function Acquire: TFDConnection;

    /// <summary>
    /// Acquire with timeout (returns nil if timeout)
    /// </summary>
    function AcquireTimeout(TimeoutMs: Cardinal): TFDConnection;

    /// <summary>
    /// Release a connection back to the pool
    /// </summary>
    procedure Release(AConnection: TFDConnection);

    /// <summary>
    /// Get current pool statistics
    /// </summary>
    function GetPoolStats: string;

    /// <summary>
    /// Number of connections currently in use
    /// </summary>
    function GetActiveCount: Integer;

    /// <summary>
    /// Number of available connections
    /// </summary>
    function GetAvailableCount: Integer;

    /// <summary>
    /// Total connections in pool
    /// </summary>
    function GetTotalCount: Integer;

    /// <summary>Database path</summary>
    property DBPath: string read FDBPath;

    /// <summary>Maximum pool size</summary>
    property MaxPoolSize: Integer read FMaxPoolSize write FMaxPoolSize;

    /// <summary>Minimum pool size (pre-created)</summary>
    property MinPoolSize: Integer read FMinPoolSize write FMinPoolSize;

    /// <summary>Connection acquisition timeout (seconds)</summary>
    property ConnectionTimeout: Integer read FConnectionTimeout write FConnectionTimeout;

    /// <summary>Whether the pool is shutting down</summary>
    property ShuttingDown: Boolean read FShuttingDown;
  end deprecated 'Use TUniConnectionPool from DeepBase.DB.Pool with DatabaseType := dbSQLite';

implementation

uses
  System.Math,
  System.DateUtils,
  DeepBase.Logging;

{ TPooledConnection }

constructor TPooledConnection.Create(AConnection: TFDConnection);
begin
  inherited Create;
  FConnection := AConnection;
  FInUse := False;
  FLastUsed := Now;
  FCreatedAt := Now;
end;

destructor TPooledConnection.Destroy;
begin
  if Assigned(FConnection) then
  begin
    if FConnection.Connected then
      FConnection.Close;
    FreeAndNil(FConnection);
  end;
  inherited;
end;

{ TDBConnectionPool }

constructor TDBConnectionPool.Create(const ADBPath: string; AMaxPoolSize: Integer);
var
  i: Integer;
begin
  inherited Create;
  FDBPath := ADBPath;
  FMaxPoolSize := AMaxPoolSize;
  FMinPoolSize := 1;
  FConnectionTimeout := 30; // 30 seconds default

  FShuttingDown := False;
  FPool := TObjectList<TPooledConnection>.Create(True); // owns objects
  FLock := TCriticalSection.Create;
  FAvailableEvent := TEvent.Create(nil, True, True, ''); // manual reset, initially signaled

  // Pre-create minimum connections
  for i := 1 to FMinPoolSize do
  begin
    try
      FPool.Add(TPooledConnection.Create(CreateConnection));
    except
      on E: Exception do
      begin
        // R-006: 初始池创建失败时输出调试信息
        {$IF DEFINED(DEBUG) AND DEFINED(MSWINDOWS)}
        OutputDebugString(PChar('DeepBase.ConnectionPool pre-create failed: ' + E.Message));
        {$ENDIF}
      end;
    end;
  end;
end;

procedure TDBConnectionPool.Shutdown;
var
  DrainStart: TDateTime;
  HasActive: Boolean;
  DrainTimeoutMs: Cardinal;
  I: Integer;
  Pooled: TPooledConnection;
  SkippedInUse: Integer;
begin
  FLock.Enter;
  try
    if FShuttingDown then
      Exit;
    FShuttingDown := True;
  finally
    FLock.Leave;
  end;

  // Wake up any waiting callers
  if Assigned(FAvailableEvent) then
    FAvailableEvent.SetEvent;

  // CR-403: Bounded drain waiting for active connections to be returned
  DrainTimeoutMs := Cardinal(FConnectionTimeout) * 1000;
  if DrainTimeoutMs > 5000 then
    DrainTimeoutMs := 5000; // Cap drain timeout at 5 seconds
  if DrainTimeoutMs = 0 then
    DrainTimeoutMs := 3000;

  DrainStart := Now;
  repeat
    HasActive := False;
    FLock.Enter;
    try
      if Assigned(FPool) then
      begin
        for I := 0 to FPool.Count - 1 do
        begin
          if FPool[I].InUse then
          begin
            HasActive := True;
            Break;
          end;
        end;
      end;
    finally
      FLock.Leave;
    end;

    if HasActive then
    begin
      if Assigned(FAvailableEvent) then
        FAvailableEvent.WaitFor(50)
      else
        Sleep(50);
    end;
  until (not HasActive) or (MilliSecondsBetween(Now, DrainStart) >= DrainTimeoutMs);

  // CR-403 / P-DB-05: Release only idle connections.
  // Any connection still in use is extracted (leaked) rather than freed to prevent UAF.
  FLock.Enter;
  try
    if Assigned(FPool) then
    begin
      SkippedInUse := 0;
      for I := FPool.Count - 1 downto 0 do
      begin
        Pooled := FPool[I];
        if Pooled.InUse then
        begin
          Inc(SkippedInUse);
          FPool.Extract(Pooled);
          {$IFDEF DEBUG}
          {$IFDEF MSWINDOWS}
          OutputDebugString(PChar('DeepBase.DB.ConnectionPool: Shutdown skipped in-use connection - intentional leak to avoid UAF'));
          {$ENDIF}
          {$ENDIF}
        end;
      end;

      if SkippedInUse > 0 then
      begin
        if DeepBase.Logging.Logger <> nil then
          DeepBase.Logging.Logger.Warn(Format('Connection pool shut down: %d connection(s) still in-use were retained to prevent UAF', [SkippedInUse]));
      end;

      FreeAndNil(FPool);
    end;
  finally
    FLock.Leave;
  end;
end;

destructor TDBConnectionPool.Destroy;
begin
  Shutdown;
  FreeAndNil(FLock);
  FreeAndNil(FAvailableEvent);
  inherited;
end;

function TDBConnectionPool.CreateConnection: TFDConnection;
begin
  Result := TFDConnection.Create(nil);
  try
    ConfigureConnection(Result);
    Result.Open;
  except
    Result.Free;
    raise;
  end;
end;

procedure TDBConnectionPool.ConfigureConnection(Conn: TFDConnection);
begin
  Conn.DriverName := 'SQLite';
  Conn.Params.Database := FDBPath;
  Conn.Params.Values['LockingMode'] := 'Normal';
  Conn.Params.Values['Synchronous'] := 'Normal';
  Conn.Params.Values['JournalMode'] := 'WAL';
  Conn.Params.Values['OpenMode'] := 'CreateUTF8';
end;

function TDBConnectionPool.FindAvailableConnection: TPooledConnection;
var
  i: Integer;
  Pooled: TPooledConnection;
begin
  Result := nil;

  // Reverse iteration to avoid skipping entries when Delete shifts indices
  for i := FPool.Count - 1 downto 0 do
  begin
    Pooled := FPool[i];
    if not Pooled.InUse then
    begin
      // Check if connection is still valid
      if Pooled.Connection.Connected then
      begin
        Result := Pooled;
        Exit;
      end
      else
      begin
        // Try to reconnect
        try
          Pooled.Connection.Open;
          Result := Pooled;
          Exit;
        except
          on E: Exception do
          begin
            // BUG-076+079 FIX: Logger.Warning → Warn; FPool.Delete (OwnsObjects=True) auto-frees
            if DeepBase.Logging.Logger <> nil then
              DeepBase.Logging.Logger.Warn('Connection pool reconnect failed: ' + E.Message);
            FPool.Delete(i);
            // Continue checking remaining connections after deletion
          end;
        end;
      end;
    end;
  end;
end;

function TDBConnectionPool.Acquire: TFDConnection;
begin
  Result := AcquireTimeout(Cardinal(FConnectionTimeout) * 1000);
  if Result = nil then
    raise EConnectionPoolTimeout.Create('Connection pool timeout: no available connections');
end;

function TDBConnectionPool.AcquireTimeout(TimeoutMs: Cardinal): TFDConnection;
var
  StartTime: TDateTime;
  Pooled: TPooledConnection;
  ElapsedMs: Int64;
begin
  Result := nil;
  if FShuttingDown then
    Exit(nil);

  StartTime := Now;

  while True do
  begin
    FLock.Enter;
    try
      if FShuttingDown or (FPool = nil) then
        Exit(nil);

      // Try to find available connection
      Pooled := FindAvailableConnection;

      if Pooled <> nil then
      begin
        Pooled.InUse := True;
        Pooled.LastUsed := Now;
        Result := Pooled.Connection;
        Exit;
      end;

      // No available connection, can we create new?
      if FPool.Count < FMaxPoolSize then
      begin
        try
          Pooled := TPooledConnection.Create(CreateConnection);
          Pooled.InUse := True;
          FPool.Add(Pooled);
          Result := Pooled.Connection;
          Exit;
        except
          on E: Exception do
          begin
            // 新连接创建失败，记录日志
            if DeepBase.Logging.Logger <> nil then
              DeepBase.Logging.Logger.Error('Connection pool new connection failed: ' + E.Message);
          end;
        end;
      end;

      // Pool full and all in use - need to wait
      FAvailableEvent.ResetEvent;
    finally
      FLock.Leave;
    end;

    // Check timeout
    ElapsedMs := MilliSecondsBetween(Now, StartTime);
    if ElapsedMs >= TimeoutMs then
      Exit(nil);

    // Wait for a connection to become available
    FAvailableEvent.WaitFor(Min(1000, TimeoutMs - Cardinal(ElapsedMs)));
  end;
end;

procedure TDBConnectionPool.Release(AConnection: TFDConnection);
var
  i: Integer;
  Pooled: TPooledConnection;
begin
  if AConnection = nil then
    Exit;

  FLock.Enter;
  try
    if FPool = nil then
    begin
      // Pool dismantled; safely dispose connection to avoid leak
      try
        if AConnection.Connected then
          AConnection.Close;
      finally
        AConnection.Free;
      end;
      Exit;
    end;

    for i := 0 to FPool.Count - 1 do
    begin
      Pooled := FPool[i];
      if Pooled.Connection = AConnection then
      begin
        Pooled.InUse := False;
        Pooled.LastUsed := Now;
        // ResetEvent + SetEvent in same lock to prevent lost wakeups
        FAvailableEvent.ResetEvent;
        FAvailableEvent.SetEvent;
        Exit;
      end;
    end;

    // Connection not found in pool - might be externally created or extracted during shutdown
    if FShuttingDown then
    begin
      try
        if AConnection.Connected then
          AConnection.Close;
      finally
        AConnection.Free;
      end;
      Exit;
    end;

    // BUG-076 FIX: Logger.Warning → Warn
    if DeepBase.Logging.Logger <> nil then
      DeepBase.Logging.Logger.Warn('Attempting to release connection not in pool - possible connection leak');
  finally
    FLock.Leave;
  end;
end;

function TDBConnectionPool.GetPoolStats: string;
var
  LActive, LTotal: Integer;
  i: Integer;
begin
  FLock.Enter;
  try
    LTotal := FPool.Count;
    LActive := 0;
    for i := 0 to LTotal - 1 do
      if FPool[i].InUse then
        Inc(LActive);
    Result := Format('Pool: %d total, %d active, %d available, max %d',
      [LTotal, LActive, LTotal - LActive, FMaxPoolSize]);
  finally
    FLock.Leave;
  end;
end;

function TDBConnectionPool.GetActiveCount: Integer;
var
  i: Integer;
begin
  Result := 0;
  FLock.Enter;
  try
    for i := 0 to FPool.Count - 1 do
      if FPool[i].InUse then
        Inc(Result);
  finally
    FLock.Leave;
  end;
end;

function TDBConnectionPool.GetAvailableCount: Integer;
var
  i: Integer;
begin
  Result := 0;
  FLock.Enter;
  try
    for i := 0 to FPool.Count - 1 do
      if not FPool[i].InUse then
        Inc(Result);
  finally
    FLock.Leave;
  end;
end;

function TDBConnectionPool.GetTotalCount: Integer;
begin
  FLock.Enter;
  try
    Result := FPool.Count;
  finally
    FLock.Leave;
  end;
end;

end.

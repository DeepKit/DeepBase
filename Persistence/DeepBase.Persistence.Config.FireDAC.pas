{ ============================================================================
  DeepBase.Persistence.Config.FireDAC - FireDAC adapter for config storage
  ============================================================================
  Registers FireDAC implementation for IConfigStorage.
  ============================================================================ }

unit DeepBase.Persistence.Config.FireDAC;

interface

uses
  DeepBase.Storage.Interfaces,
  FireDAC.Comp.Client;

function CreateConfigStorage(AConnection: TFDConnection): IConfigStorage;
procedure RegisterConfigStorageFactory;

implementation

uses
  System.Classes,
  System.SysUtils,
  System.SyncObjs,
  System.Generics.Collections,
  FireDAC.Stan.Param,
  Data.DB,
  DeepBase.Config;

type
  TConfigConnWatcher = class(TComponent)
  private
    FOnConnFree: TProc;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    FTarget: TComponent;
    property OnConnFree: TProc read FOnConnFree write FOnConnFree;
  end;

  TFireDACConfigStorage = class(TInterfacedObject, IConfigStorage)
  private
    FConnection: TFDConnection;
    FLock: TCriticalSection;
    FWatcher: TConfigConnWatcher;
    FUpsertQuery: TFDQuery;
    FUpsertConnRef: TFDConnection;
    FUpsertDbName: string;
    FPKey, FPValue, FPCategory, FPValueType, FPDescription: TFDParam;
    FReadQuery: TFDQuery;
    FPReadKey: TFDParam;
    FReadConnRef: TFDConnection;
    FReadDbName: string;
    procedure ReleaseCachedQueries;
    procedure HandleConnectionFreed;
    function EnsureUpsertQuery: Boolean;
    function EnsureReadQuery: Boolean;
    procedure BindUpsertParams(const Key, Value, Category, ValueType,
      Description: string);
  public
    constructor Create(AConnection: TFDConnection);
    destructor Destroy; override;
    function ReadValue(const Key: string; const Default: string = ''): string;
    procedure WriteValue(const Key, Value, Category, ValueType,
      Description: string);
    procedure LoadAll(AValues: TDictionary<string, string>);
    procedure LoadByCategory(const Category: string;
      AValues: TDictionary<string, string>);
    procedure DeleteValue(const Key: string);
    function ValueExists(const Key: string): Boolean;
  end;

procedure TConfigConnWatcher.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FTarget) then
  begin
    FTarget := nil;
    if Assigned(FOnConnFree) then
      FOnConnFree();
  end;
end;

procedure TFireDACConfigStorage.ReleaseCachedQueries;
begin
  if Assigned(FUpsertQuery) then
  begin
    try
      if Assigned(FUpsertQuery.Connection) and FUpsertQuery.Connection.Connected then
      begin
        try
          if FUpsertQuery.Prepared then
            FUpsertQuery.Unprepare;
        except
        end;
      end;
    finally
      try
        FUpsertQuery.Connection := nil;
      except
      end;
      FreeAndNil(FUpsertQuery);
    end;
  end;

  if Assigned(FReadQuery) then
  begin
    try
      if Assigned(FReadQuery.Connection) and FReadQuery.Connection.Connected then
      begin
        try
          if FReadQuery.Prepared then
            FReadQuery.Unprepare;
        except
        end;
      end;
    finally
      try
        FReadQuery.Connection := nil;
      except
      end;
      FreeAndNil(FReadQuery);
    end;
  end;

  FPKey := nil;
  FPValue := nil;
  FPCategory := nil;
  FPValueType := nil;
  FPDescription := nil;
  FPReadKey := nil;
  FUpsertConnRef := nil;
  FUpsertDbName := '';
  FReadConnRef := nil;
  FReadDbName := '';
end;

procedure TFireDACConfigStorage.HandleConnectionFreed;
begin
  if not Assigned(FLock) then
    Exit;

  FLock.Acquire;
  try
    ReleaseCachedQueries;
    FConnection := nil;
  finally
    FLock.Release;
  end;
end;

function TFireDACConfigStorage.EnsureUpsertQuery: Boolean;
const
  SUpsertSQL = 'INSERT INTO Settings (Key, Value, Category, ValueType, ' +
    'Description) VALUES (:Key, :Value, :Category, :ValueType, :Description) ' +
    'ON CONFLICT(Key) DO UPDATE SET Value = excluded.Value, ' +
    'Category = excluded.Category, ValueType = excluded.ValueType, ' +
    'Description = excluded.Description, UpdatedAt = datetime(''now'')';
begin
  Result := False;
  if not Assigned(FConnection) or not FConnection.Connected then
  begin
    ReleaseCachedQueries;
    Exit;
  end;

  if Assigned(FUpsertQuery) and
     (FUpsertQuery.Connection = FConnection) and
     (FUpsertConnRef = FConnection) and
     (FUpsertDbName = FConnection.Params.Database) then
  begin
    if not FUpsertQuery.Prepared then
    begin
      try
        FUpsertQuery.Prepare;
      except
        ReleaseCachedQueries;
        raise;
      end;
    end;
    Result := True;
    Exit;
  end;

  ReleaseCachedQueries;
  FUpsertQuery := TFDQuery.Create(nil);
  try
    FUpsertQuery.Connection := FConnection;
    FUpsertQuery.ResourceOptions.MacroCreate := False;
    FUpsertQuery.ResourceOptions.MacroExpand := False;
    FUpsertQuery.SQL.Text := SUpsertSQL;

    FPKey := FUpsertQuery.ParamByName('Key');
    FPKey.DataType := ftWideString;
    FPValue := FUpsertQuery.ParamByName('Value');
    FPValue.DataType := ftWideString;
    FPCategory := FUpsertQuery.ParamByName('Category');
    FPCategory.DataType := ftWideString;
    FPValueType := FUpsertQuery.ParamByName('ValueType');
    FPValueType.DataType := ftWideString;
    FPDescription := FUpsertQuery.ParamByName('Description');
    FPDescription.DataType := ftWideString;

    FUpsertQuery.Prepare;
    FUpsertConnRef := FConnection;
    FUpsertDbName := FConnection.Params.Database;
    Result := True;
  except
    ReleaseCachedQueries;
    raise;
  end;
end;

function TFireDACConfigStorage.EnsureReadQuery: Boolean;
const
  SReadSQL = 'SELECT Value FROM Settings WHERE Key = :Key';
begin
  Result := False;
  if not Assigned(FConnection) or not FConnection.Connected then
  begin
    ReleaseCachedQueries;
    Exit;
  end;

  if Assigned(FReadQuery) and
     (FReadQuery.Connection = FConnection) and
     (FReadConnRef = FConnection) and
     (FReadDbName = FConnection.Params.Database) then
  begin
    if not FReadQuery.Prepared then
    begin
      try
        FReadQuery.Prepare;
      except
        ReleaseCachedQueries;
        raise;
      end;
    end;
    Result := True;
    Exit;
  end;

  ReleaseCachedQueries;
  FReadQuery := TFDQuery.Create(nil);
  try
    FReadQuery.Connection := FConnection;
    FReadQuery.ResourceOptions.MacroCreate := False;
    FReadQuery.ResourceOptions.MacroExpand := False;
    FReadQuery.SQL.Text := SReadSQL;

    FPReadKey := FReadQuery.ParamByName('Key');
    FPReadKey.DataType := ftWideString;

    FReadQuery.Prepare;
    FReadConnRef := FConnection;
    FReadDbName := FConnection.Params.Database;
    Result := True;
  except
    ReleaseCachedQueries;
    raise;
  end;
end;

procedure TFireDACConfigStorage.BindUpsertParams(const Key, Value, Category,
  ValueType, Description: string);
begin
  if not Assigned(FUpsertQuery) then
    Exit;

  if not Assigned(FPKey) then
    FPKey := FUpsertQuery.ParamByName('Key');
  if not Assigned(FPValue) then
    FPValue := FUpsertQuery.ParamByName('Value');
  if not Assigned(FPCategory) then
    FPCategory := FUpsertQuery.ParamByName('Category');
  if not Assigned(FPValueType) then
    FPValueType := FUpsertQuery.ParamByName('ValueType');
  if not Assigned(FPDescription) then
    FPDescription := FUpsertQuery.ParamByName('Description');

  FPKey.AsWideString := Key;
  FPValue.AsWideString := Value;
  FPCategory.AsWideString := Category;
  FPValueType.AsWideString := ValueType;
  FPDescription.AsWideString := Description;
end;

destructor TFireDACConfigStorage.Destroy;
begin
  if Assigned(FLock) then
  begin
    FLock.Acquire;
    try
      if Assigned(FConnection) and Assigned(FWatcher) then
      begin
        FConnection.RemoveFreeNotification(FWatcher);
        FWatcher.FTarget := nil;
        FWatcher.OnConnFree := nil;
      end;
      ReleaseCachedQueries;
      FConnection := nil;
    finally
      FLock.Release;
    end;
  end;

  FreeAndNil(FWatcher);
  FreeAndNil(FLock);
  inherited Destroy;
end;

constructor TFireDACConfigStorage.Create(AConnection: TFDConnection);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FWatcher := TConfigConnWatcher.Create(nil);
  FWatcher.OnConnFree := HandleConnectionFreed;
  FConnection := AConnection;
  if Assigned(FConnection) then
  begin
    FWatcher.FTarget := FConnection;
    FConnection.FreeNotification(FWatcher);
  end;
end;

function TFireDACConfigStorage.ReadValue(const Key: string;
  const Default: string): string;
var
  Retry: Boolean;
begin
  Result := Default;
  if not Assigned(FLock) then
    Exit;

  FLock.Acquire;
  try
    if not Assigned(FConnection) or not FConnection.Connected then
      Exit;

    Retry := True;
    if not EnsureReadQuery then
      Exit;

    try
      if not Assigned(FPReadKey) then
        FPReadKey := FReadQuery.ParamByName('Key');
      FPReadKey.AsWideString := Key;
      FReadQuery.Open;
      try
        if not FReadQuery.Eof then
          Result := FReadQuery.FieldByName('Value').AsString;
      finally
        FReadQuery.Close;
      end;
    except
      if not Retry then
        raise;
      Retry := False;
      ReleaseCachedQueries;
      if not EnsureReadQuery then
        Exit;

      if not Assigned(FPReadKey) then
        FPReadKey := FReadQuery.ParamByName('Key');
      FPReadKey.AsWideString := Key;
      FReadQuery.Open;
      try
        if not FReadQuery.Eof then
          Result := FReadQuery.FieldByName('Value').AsString;
      finally
        FReadQuery.Close;
      end;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TFireDACConfigStorage.WriteValue(const Key, Value, Category,
  ValueType, Description: string);
begin
  if not Assigned(FLock) then
    Exit;

  FLock.Acquire;
  try
    if not EnsureUpsertQuery then
      Exit;

    BindUpsertParams(Key, Value, Category, ValueType, Description);
    try
      FUpsertQuery.ExecSQL;
    except
      // Schema may have been recreated while this statement was prepared.
      // Rebuild the cached statement once and retry exactly once.
      ReleaseCachedQueries;
      if not EnsureUpsertQuery then
        raise;
      BindUpsertParams(Key, Value, Category, ValueType, Description);
      FUpsertQuery.ExecSQL;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TFireDACConfigStorage.LoadAll(AValues: TDictionary<string, string>);
var
  Query: TFDQuery;
begin
  if not Assigned(AValues) then
    Exit;
  AValues.Clear;
  if not Assigned(FLock) then
    Exit;

  FLock.Acquire;
  try
    if not Assigned(FConnection) or not FConnection.Connected then
      Exit;

    Query := TFDQuery.Create(nil);
    try
      Query.Connection := FConnection;
      Query.SQL.Text := 'SELECT Key, Value FROM Settings';
      Query.Open;

      while not Query.Eof do
      begin
        AValues.AddOrSetValue(
          Query.FieldByName('Key').AsString,
          Query.FieldByName('Value').AsString
        );
        Query.Next;
      end;
    finally
      Query.Free;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TFireDACConfigStorage.LoadByCategory(const Category: string;
  AValues: TDictionary<string, string>);
var
  Query: TFDQuery;
begin
  if not Assigned(AValues) then
    Exit;
  AValues.Clear;
  if not Assigned(FLock) then
    Exit;

  FLock.Acquire;
  try
    if not Assigned(FConnection) or not FConnection.Connected then
      Exit;

    Query := TFDQuery.Create(nil);
    try
      Query.Connection := FConnection;
      Query.SQL.Text := 'SELECT Key, Value FROM Settings WHERE Category = :Category';
      Query.ParamByName('Category').AsWideString := Category;
      Query.Open;

      while not Query.Eof do
      begin
        AValues.Add(
          Query.FieldByName('Key').AsString,
          Query.FieldByName('Value').AsString
        );
        Query.Next;
      end;
    finally
      Query.Free;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TFireDACConfigStorage.DeleteValue(const Key: string);
var
  Query: TFDQuery;
begin
  if not Assigned(FLock) then
    Exit;

  FLock.Acquire;
  try
    if not Assigned(FConnection) or not FConnection.Connected then
      Exit;

    Query := TFDQuery.Create(nil);
    try
      Query.Connection := FConnection;
      Query.SQL.Text := 'DELETE FROM Settings WHERE Key = :Key';
      Query.ParamByName('Key').AsWideString := Key;
      Query.ExecSQL;
    finally
      Query.Free;
    end;
  finally
    FLock.Release;
  end;
end;

function TFireDACConfigStorage.ValueExists(const Key: string): Boolean;
var
  Query: TFDQuery;
begin
  Result := False;
  if not Assigned(FLock) then
    Exit;

  FLock.Acquire;
  try
    if not Assigned(FConnection) or not FConnection.Connected then
      Exit;

    Query := TFDQuery.Create(nil);
    try
      Query.Connection := FConnection;
      Query.SQL.Text := 'SELECT 1 FROM Settings WHERE Key = :Key';
      Query.ParamByName('Key').AsWideString := Key;
      Query.Open;
      Result := not Query.Eof;
    finally
      Query.Free;
    end;
  finally
    FLock.Release;
  end;
end;

function CreateConfigStorage(AConnection: TFDConnection): IConfigStorage;
begin
  Result := TFireDACConfigStorage.Create(AConnection);
end;

procedure RegisterConfigStorageFactory;
begin
  TDeepBaseConfig.SetConnectionStorageFactory(
    function(AConnection: TObject): IConfigStorage
    var
      FDConnection: TFDConnection;
    begin
      if not (AConnection is TFDConnection) then
        raise EInvalidCast.Create(
          'Expected TFDConnection for Config FireDAC storage.');
      FDConnection := TFDConnection(AConnection);
      Result := CreateConfigStorage(FDConnection);
    end);
end;

initialization
  RegisterConfigStorageFactory;

end.

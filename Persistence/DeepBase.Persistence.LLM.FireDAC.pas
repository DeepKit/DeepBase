{ ============================================================================
  DeepBase.Persistence.LLM.FireDAC - FireDAC adapter for DeepBase.LLM
  ============================================================================
  Implements ILLMStorage for Core\DeepBase.LLM.
  ============================================================================
}

unit DeepBase.Persistence.LLM.FireDAC;

interface

uses
  DeepBase.LLM,
  FireDAC.Comp.Client;

function CreateLLMStorage(AConnection: TFDConnection): ILLMStorage;
procedure RegisterLLMStorageFactory;

implementation

uses
  System.SysUtils,
  System.Variants,
  Data.DB,
  FireDAC.Stan.Param,
  DeepBase.LLM.Manager,
  DeepBase.SQL.Utils;

type
  TFireDACLLMRowSet = class(TInterfacedObject, ILLMRowSet)
  private
    FQuery: TFDQuery;
  public
    constructor Create(AQuery: TFDQuery);
    destructor Destroy; override;
    function Eof: Boolean;
    procedure Next;
    function HasField(const FieldName: string): Boolean;
    function IsNull(const FieldName: string): Boolean;
    function GetString(const FieldName: string; const DefaultValue: string = ''): string;
    function GetInteger(const FieldName: string; DefaultValue: Integer = 0): Integer;
    function GetBoolean(const FieldName: string; DefaultValue: Boolean = False): Boolean;
    function GetFloat(const FieldName: string; DefaultValue: Double = 0): Double;
    function GetDateTime(const FieldName: string): TDateTime;
  end;

  TFireDACLLMStorage = class(TInterfacedObject, ILLMStorage)
  private
    FConnection: TFDConnection;
    function PrepareQuery(const SQL: string;
      const Params: array of TLLMStorageParam): TFDQuery;
  public
    constructor Create(AConnection: TFDConnection);
    function IsConnected: Boolean;
    function TableExists(const TableName: string): Boolean;
    function TableHasColumn(const TableName, ColumnName: string): Boolean;
    function OpenRows(const SQL: string;
      const Params: array of TLLMStorageParam): ILLMRowSet;
    function Execute(const SQL: string;
      const Params: array of TLLMStorageParam): Integer;
    function ExecuteScalar(const SQL: string;
      const Params: array of TLLMStorageParam): Variant;
    function IsPostgreSQL: Boolean;
  end;

constructor TFireDACLLMRowSet.Create(AQuery: TFDQuery);
begin
  inherited Create;
  if AQuery = nil then
    raise EArgumentNilException.Create('AQuery');
  FQuery := AQuery;
end;

destructor TFireDACLLMRowSet.Destroy;
begin
  FreeAndNil(FQuery);
  inherited;
end;

function TFireDACLLMRowSet.Eof: Boolean;
begin
  Result := FQuery.Eof;
end;

procedure TFireDACLLMRowSet.Next;
begin
  FQuery.Next;
end;

function TFireDACLLMRowSet.HasField(const FieldName: string): Boolean;
begin
  Result := FQuery.FindField(FieldName) <> nil;
end;

function TFireDACLLMRowSet.IsNull(const FieldName: string): Boolean;
var
  Field: TField;
begin
  Field := FQuery.FindField(FieldName);
  Result := (Field = nil) or Field.IsNull;
end;

function TFireDACLLMRowSet.GetString(const FieldName: string;
  const DefaultValue: string): string;
var
  Field: TField;
begin
  Result := DefaultValue;
  Field := FQuery.FindField(FieldName);
  if (Field = nil) or Field.IsNull then
    Exit;
  Result := Field.AsString;
end;

function TFireDACLLMRowSet.GetInteger(const FieldName: string;
  DefaultValue: Integer): Integer;
var
  Field: TField;
begin
  Result := DefaultValue;
  Field := FQuery.FindField(FieldName);
  if (Field = nil) or Field.IsNull then
    Exit;
  Result := Field.AsInteger;
end;

function TFireDACLLMRowSet.GetBoolean(const FieldName: string;
  DefaultValue: Boolean): Boolean;
var
  Field: TField;
  Value: string;
begin
  Result := DefaultValue;
  Field := FQuery.FindField(FieldName);
  if (Field = nil) or Field.IsNull then
    Exit;

  try
    Result := Field.AsBoolean;
    Exit;
  except
    // Some SQLite/FireDAC field mappings reject AsBoolean for INTEGER/TEXT.
  end;

  try
    Result := Field.AsInteger <> 0;
    Exit;
  except
    Value := Trim(Field.AsString);
  end;

  Result := SameText(Value, 'true') or (Value = '1') or SameText(Value, 'yes');
end;

function TFireDACLLMRowSet.GetFloat(const FieldName: string;
  DefaultValue: Double): Double;
var
  Field: TField;
begin
  Result := DefaultValue;
  Field := FQuery.FindField(FieldName);
  if (Field = nil) or Field.IsNull then
    Exit;
  Result := Field.AsFloat;
end;

function TFireDACLLMRowSet.GetDateTime(const FieldName: string): TDateTime;
var
  Field: TField;
begin
  Result := 0;
  Field := FQuery.FindField(FieldName);
  if (Field = nil) or Field.IsNull then
    Exit;
  try
    Result := Field.AsDateTime;
  except
    Result := 0;
  end;
end;

constructor TFireDACLLMStorage.Create(AConnection: TFDConnection);
begin
  inherited Create;
  if not Assigned(AConnection) then
    raise EArgumentNilException.Create('AConnection');
  FConnection := AConnection;
end;

function TFireDACLLMStorage.IsConnected: Boolean;
begin
  Result := Assigned(FConnection) and FConnection.Connected;
end;

function TFireDACLLMStorage.PrepareQuery(const SQL: string;
  const Params: array of TLLMStorageParam): TFDQuery;
var
  I: Integer;
  Param: TFDParam;
  V: Variant;
begin
  Result := TFDQuery.Create(nil);
  Result.Connection := FConnection;
  Result.SQL.Text := SQL;
  for I := 0 to High(Params) do
  begin
    Param := Result.Params.FindParam(Params[I].Name);
    if Assigned(Param) then
    begin
      V := Params[I].Value;
      if VarIsNull(V) or VarIsEmpty(V) then
      begin
        Param.DataType := ftInteger;
        Param.Clear;
      end
      else if VarIsType(V, varBoolean) then
      begin
        if IsPostgreSQL then
        begin
          Param.DataType := ftBoolean;
          Param.AsBoolean := Boolean(V);
        end
        else
        begin
          Param.DataType := ftInteger;
          Param.AsInteger := Ord(Boolean(V));
        end;
      end
      else if VarIsType(V, varInteger) or VarIsType(V, varSmallint) then
      begin
        Param.DataType := ftInteger;
        Param.AsInteger := Integer(V);
      end
      else if VarIsType(V, varInt64) or VarIsType(V, varWord) or VarIsType(V, varLongWord) then
      begin
        Param.DataType := ftLargeint;
        Param.AsLargeInt := V;
      end
      else if VarIsType(V, varDouble) or VarIsType(V, varSingle) then
      begin
        Param.DataType := ftFloat;
        Param.AsFloat := Double(V);
      end
      else
      begin
        Param.DataType := ftWideString;
        Param.AsWideString := VarToStr(V);
      end;
    end;
  end;
end;

function TFireDACLLMStorage.OpenRows(const SQL: string;
  const Params: array of TLLMStorageParam): ILLMRowSet;
var
  Query: TFDQuery;
begin
  Query := PrepareQuery(SQL, Params);
  try
    Query.Open;
    Result := TFireDACLLMRowSet.Create(Query);
  except
    Query.Free;
    raise;
  end;
end;

function TFireDACLLMStorage.Execute(const SQL: string;
  const Params: array of TLLMStorageParam): Integer;
var
  Query: TFDQuery;
begin
  Query := PrepareQuery(SQL, Params);
  try
    Query.ExecSQL;
    Result := Query.RowsAffected;
  finally
    Query.Free;
  end;
end;

function TFireDACLLMStorage.ExecuteScalar(const SQL: string;
  const Params: array of TLLMStorageParam): Variant;
var
  Query: TFDQuery;
begin
  Query := PrepareQuery(SQL, Params);
  try
    Query.Open;
    if not Query.IsEmpty then
      Result := Query.Fields[0].Value
    else
      Result := Null;
  finally
    Query.Free;
  end;
end;

function TFireDACLLMStorage.IsPostgreSQL: Boolean;
var
  DriverName: string;
begin
  if not Assigned(FConnection) then
    Exit(False);
  DriverName := FConnection.DriverName;
  if DriverName = '' then
    DriverName := FConnection.Params.Values['DriverID'];
  Result := SameText(DriverName, 'PG') or SameText(DriverName, 'PostgreSQL');
end;

function TFireDACLLMStorage.TableExists(const TableName: string): Boolean;
var
  Rows: ILLMRowSet;
  Query: TFDQuery;
begin
  Result := False;
  if not IsConnected then
    Exit;

  try
    if IsPostgreSQL then
    begin
      Query := TFDQuery.Create(nil);
      try
        Query.Connection := FConnection;
        Query.SQL.Text :=
          'SELECT COUNT(*) FROM information_schema.tables ' +
          'WHERE table_schema = current_schema() AND table_name = :TableName';
        Query.ParamByName('TableName').AsString := TableName;
        Query.Open;
        Result := Query.Fields[0].AsInteger > 0;
      finally
        Query.Free;
      end;
    end
    else
    begin
      Rows := OpenRows(
        'SELECT name FROM sqlite_master WHERE type = ''table'' AND name = :Name',
        [TLLMStorageParam.Create('Name', TableName)]);
      Result := not Rows.Eof;
    end;
  except
    Result := False;
  end;
end;

function TFireDACLLMStorage.TableHasColumn(const TableName,
  ColumnName: string): Boolean;
var
  Rows: ILLMRowSet;
begin
  Result := False;

  // Validate identifiers to prevent SQL injection (DATA2-018)
  TSQLUtils.ValidateIdentifier(TableName, 'TableName');
  TSQLUtils.ValidateIdentifier(ColumnName, 'ColumnName');

  if not TableExists(TableName) then
    Exit;

  try
    Rows := OpenRows(Format('SELECT * FROM %s WHERE 1 = 0', [TableName]), []);
    Result := Rows.HasField(ColumnName);
  except
    Result := False;
  end;
end;

function CreateLLMStorage(AConnection: TFDConnection): ILLMStorage;
begin
  Result := TFireDACLLMStorage.Create(AConnection);
end;

procedure RegisterLLMStorageFactory;
begin
  TDeepBaseLLM.SetStorageFactory(
    function(AConnection: TObject): ILLMStorage
    var
      FDConnection: TFDConnection;
    begin
      if not (AConnection is TFDConnection) then
        raise EInvalidCast.Create(
          'Expected TFDConnection for LLM FireDAC storage.');
      FDConnection := TFDConnection(AConnection);
      Result := CreateLLMStorage(FDConnection);
    end);

  TLLMManager.SetStorageFactory(
    function(AConnection: TObject): ILLMStorage
    var
      FDConnection: TFDConnection;
    begin
      if not (AConnection is TFDConnection) then
        raise EInvalidCast.Create(
          'Expected TFDConnection for LLM FireDAC storage.');
      FDConnection := TFDConnection(AConnection);
      Result := CreateLLMStorage(FDConnection);
    end);
end;

initialization
  RegisterLLMStorageFactory;

end.

unit DeepBase.DB.BundleStore;

{ ============================================================================
  DeepBase.DB.BundleStore - DB1 Read-Only & Atomic Signed SQLite Bundle Store
  ----------------------------------------------------------------------------
  Provides strict read-only SQLite bundle opening (PRAGMA query_only = ON)
  and atomic write-then-verify bundle publication for downstream DB1 consumers.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  FireDAC.Comp.Client;

type
  EDbBundleStoreError = class(Exception);

  IDbBundleStore = interface
    ['{BAACF549-C676-41A6-8C37-7CA1533B08AD}']
    function OpenReadOnly(const ADbPath: string): TFDConnection;
    function ComputeFileSha256Hex(const AFilePath: string): string;
    function VerifyBundleIntegrity(const ADbPath, AExpectedSha256Hex: string;
      out AActualSha256Hex, AError: string): Boolean;
    procedure WriteBundleAtomic(const ATargetDbPath: string;
      const ABuildProc: TProc<TFDConnection>; out ASha256Hex: string);
  end;

  TDbBundleStore = class(TInterfacedObject, IDbBundleStore)
  private
    class function MakeTempPath(const ABasePath, ATag: string): string; static;
    class procedure VerifySqliteIntegrity(AConn: TFDConnection;
      const AContext: string); static;
    class procedure SafeDeleteFile(const AFilePath: string); static;
  public
    function OpenReadOnly(const ADbPath: string): TFDConnection;
    function ComputeFileSha256Hex(const AFilePath: string): string;
    function VerifyBundleIntegrity(const ADbPath, AExpectedSha256Hex: string;
      out AActualSha256Hex, AError: string): Boolean;
    procedure WriteBundleAtomic(const ATargetDbPath: string;
      const ABuildProc: TProc<TFDConnection>; out ASha256Hex: string);
  end;

implementation

uses
  System.IOUtils,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Def,
  FireDAC.Stan.Async,
  FireDAC.DApt,
  FireDAC.Stan.Option,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs,
  DeepBase.Crypto.Hash;

{ TDbBundleStore }

class function TDbBundleStore.MakeTempPath(const ABasePath,
  ATag: string): string;
var
  LGuid: string;
begin
  LGuid := GUIDToString(TGUID.NewGuid);
  LGuid := LGuid.Replace('{', '').Replace('}', '').Replace('-', '');
  Result := ABasePath + '.' + ATag + '.' + LGuid;
end;

class procedure TDbBundleStore.SafeDeleteFile(const AFilePath: string);
begin
  if (AFilePath <> '') and TFile.Exists(AFilePath) then
  begin
    try
      TFile.Delete(AFilePath);
    except
      // Best-effort temp cleanup.
    end;
  end;
end;

class procedure TDbBundleStore.VerifySqliteIntegrity(AConn: TFDConnection;
  const AContext: string);
var
  LQuery: TFDQuery;
  LStatus: string;
begin
  LQuery := TFDQuery.Create(nil);
  try
    LQuery.Connection := AConn;
    LQuery.SQL.Text := 'PRAGMA integrity_check;';
    LQuery.Open;
    if LQuery.Eof then
      raise EDbBundleStoreError.CreateFmt(
        'SQLite integrity_check returned empty result (%s)', [AContext]);
    LStatus := Trim(LQuery.Fields[0].AsString);
    if not SameText(LStatus, 'ok') then
      raise EDbBundleStoreError.CreateFmt(
        'SQLite integrity_check failed (%s): %s', [AContext, LStatus]);
  finally
    LQuery.Free;
  end;
end;

function TDbBundleStore.OpenReadOnly(const ADbPath: string): TFDConnection;
var
  LFullPath: string;
begin
  LFullPath := Trim(ADbPath);
  if LFullPath = '' then
    raise EDbBundleStoreError.Create('Bundle database path is empty');
  LFullPath := TPath.GetFullPath(LFullPath);
  if not TFile.Exists(LFullPath) then
    raise EDbBundleStoreError.CreateFmt(
      'Bundle database file does not exist: %s', [LFullPath]);

  Result := TFDConnection.Create(nil);
  try
    Result.LoginPrompt := False;
    Result.DriverName := 'SQLite';
    Result.Params.Values['Database'] := LFullPath;
    Result.Params.Values['OpenMode'] := 'ReadOnly';
    Result.Params.Values['LockingMode'] := 'Normal';
    Result.Connected := True;
    Result.ExecSQL('PRAGMA query_only = ON;');
  except
    Result.Free;
    raise;
  end;
end;

function TDbBundleStore.ComputeFileSha256Hex(const AFilePath: string): string;
var
  LFullPath: string;
begin
  LFullPath := Trim(AFilePath);
  if LFullPath = '' then
    raise EDbBundleStoreError.Create('File path for SHA-256 is empty');
  LFullPath := TPath.GetFullPath(LFullPath);
  if not TFile.Exists(LFullPath) then
    raise EDbBundleStoreError.CreateFmt(
      'File not found for SHA-256 calculation: %s', [LFullPath]);
  Result := THashUtils.SHA256File(LFullPath).ToLowerInvariant;
end;

function TDbBundleStore.VerifyBundleIntegrity(const ADbPath,
  AExpectedSha256Hex: string; out AActualSha256Hex, AError: string): Boolean;
var
  LFullPath: string;
  LExpected: string;
  LManifestPath: string;
  LConn: TFDConnection;
begin
  AActualSha256Hex := '';
  AError := '';

  LFullPath := Trim(ADbPath);
  if (LFullPath = '') or not TFile.Exists(LFullPath) then
  begin
    AError := 'Bundle database file not found: ' + ADbPath;
    Exit(False);
  end;
  LFullPath := TPath.GetFullPath(LFullPath);

  LExpected := Trim(AExpectedSha256Hex).ToLowerInvariant;
  if LExpected = '' then
  begin
    LManifestPath := LFullPath + '.sha256';
    if not TFile.Exists(LManifestPath) then
    begin
      AError := 'Expected SHA-256 digest not provided and .sha256 manifest is missing';
      Exit(False);
    end;
    LExpected := Trim(TFile.ReadAllText(LManifestPath, TEncoding.UTF8)).ToLowerInvariant;
    if LExpected = '' then
    begin
      AError := 'Bundle .sha256 manifest is empty';
      Exit(False);
    end;
  end;

  try
    AActualSha256Hex := ComputeFileSha256Hex(LFullPath);
  except
    on E: Exception do
    begin
      AError := 'Failed to compute bundle SHA-256: ' + E.Message;
      Exit(False);
    end;
  end;

  if not SameText(AActualSha256Hex, LExpected) then
  begin
    AError := Format('Bundle SHA-256 mismatch (expected=%s actual=%s)',
      [LExpected, AActualSha256Hex]);
    Exit(False);
  end;

  try
    LConn := OpenReadOnly(LFullPath);
    try
      VerifySqliteIntegrity(LConn, LFullPath);
    finally
      LConn.Free;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      AError := 'Bundle SQLite integrity check failed: ' + E.Message;
      Result := False;
    end;
  end;
end;

procedure TDbBundleStore.WriteBundleAtomic(const ATargetDbPath: string;
  const ABuildProc: TProc<TFDConnection>; out ASha256Hex: string);
var
  LTargetPath: string;
  LParentDir: string;
  LTmpPath: string;
  LBakPath: string;
  LManifestPath: string;
  LTmpManifestPath: string;
  LConn: TFDConnection;
begin
  ASha256Hex := '';
  if Trim(ATargetDbPath) = '' then
    raise EDbBundleStoreError.Create('Target bundle database path is empty');
  if not Assigned(ABuildProc) then
    raise EDbBundleStoreError.Create('Bundle builder callback is nil');

  LTargetPath := TPath.GetFullPath(Trim(ATargetDbPath));
  LParentDir := ExtractFileDir(LTargetPath);
  if LParentDir <> '' then
    ForceDirectories(LParentDir);

  LTmpPath := MakeTempPath(LTargetPath, 'tmp');
  LBakPath := MakeTempPath(LTargetPath, 'bak');
  LManifestPath := LTargetPath + '.sha256';
  LTmpManifestPath := MakeTempPath(LManifestPath, 'tmp');

  LConn := TFDConnection.Create(nil);
  try
    try
      LConn.LoginPrompt := False;
      LConn.DriverName := 'SQLite';
      LConn.Params.Values['Database'] := LTmpPath;
      LConn.Params.Values['OpenMode'] := 'CreateUTF8';
      LConn.Params.Values['JournalMode'] := 'Delete';
      LConn.Params.Values['Synchronous'] := 'Full';
      LConn.Connected := True;

      ABuildProc(LConn);

      LConn.ExecSQL('PRAGMA journal_mode = DELETE;');
      VerifySqliteIntegrity(LConn, LTmpPath);
      LConn.Connected := False;
    finally
      FreeAndNil(LConn);
    end;

    ASha256Hex := ComputeFileSha256Hex(LTmpPath);

    if TFile.Exists(LTargetPath) then
    begin
      TFile.Replace(LTmpPath, LTargetPath, LBakPath, True);
      SafeDeleteFile(LBakPath);
    end
    else
      TFile.Move(LTmpPath, LTargetPath);

    TFile.WriteAllText(LTmpManifestPath, ASha256Hex,
      TEncoding.ASCII);
    if TFile.Exists(LManifestPath) then
    begin
      TFile.Replace(LTmpManifestPath, LManifestPath, LBakPath, True);
      SafeDeleteFile(LBakPath);
    end
    else
      TFile.Move(LTmpManifestPath, LManifestPath);
  except
    SafeDeleteFile(LTmpPath);
    SafeDeleteFile(LTmpManifestPath);
    SafeDeleteFile(LBakPath);
    raise;
  end;
end;

end.

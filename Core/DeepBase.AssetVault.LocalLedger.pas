{ ============================================================================
  DeepBase.AssetVault.LocalLedger - Local Personal Work Vault Asset Ledger

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.HB.State.Storage.pas（通用 KV 状态存储），
     无六类资产索引、IsSeed 计数排除、孤儿冲突副本认领及 409 崩溃安全状态机。
  2. 不复用理由：个人家当台账须支持免登录首日积累、种子项仅排计数不拦读导、
     便携模式数据根隔离及崩溃重启后自动认领 *-conflict-* 副本。
  3. 落位：DeepBase/Core/DeepBase.AssetVault.LocalLedger.pas（登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.AssetVault.LocalLedger;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.SyncObjs,
  System.Generics.Collections,
  DeepBase.Portable;

type
  TAssetKind = (
    akScheduleRecipe,
    akPrintTemplate,
    akAcademicRuleCard,
    akCustomerLedger,
    akModelVerdict,
    akWorkspaceLayout,
    akConflictCopy
  );

  TAssetSyncState = (
    assLocalOnly,
    assSynced,
    assDirty,
    assPendingConflictUpload,
    assPendingQuotaConflict
  );

  TVaultAssetEntry = record
    AssetId: string;
    ObjectKey: string;
    Kind: TAssetKind;
    Title: string;
    AppId: string;
    LocalFilePath: string;
    ContentSha256: string;
    ServerVer: Int64;
    SizeBytes: Int64;
    IsSeed: Boolean;
    SyncState: TAssetSyncState;
    UpdatedUtc: string;
  end;

  TLocalAssetLedger = class
  private
    FLock: TCriticalSection;
    FLedgerPath: string;
    FVaultDir: string;
    FItems: TList<TVaultAssetEntry>;
    function SaveUnlocked: Boolean;
    function LoadUnlocked: Boolean;
  public
    constructor Create(const AVaultDir: string = '');
    destructor Destroy; override;

    class function KindToStr(AKind: TAssetKind): string; static;
    class function StrToKind(const S: string): TAssetKind; static;
    class function SyncStateToStr(AState: TAssetSyncState): string; static;
    class function StrToSyncState(const S: string): TAssetSyncState; static;

    function UpsertAsset(const AEntry: TVaultAssetEntry): Boolean;
    function TryGetByKey(const AObjectKey: string; out AEntry: TVaultAssetEntry): Boolean;
    function RemoveByKey(const AObjectKey: string): Boolean;
    function AllAssets: TArray<TVaultAssetEntry>;
    { Seed items are excluded ONLY from count/funnel/recommendations, never from read/export. }
    function OwnedAssetCount: Integer;
    function SummaryBadgeText: string;
    function ExportPlaintextJson(const AObjectKey: string; out AJsonOut: string): Boolean;
    function UpdateSyncState(const AObjectKey: string; ANewState: TAssetSyncState;
      AServerVer: Int64 = -1): Boolean;
    function AdoptOrphanConflictFiles: Integer;
    function IndexLegacyUserFiles(const AFolder, AAppId: string; AKind: TAssetKind): Integer;
    function SaveDurable: Boolean;

    property VaultDir: string read FVaultDir;
    property LedgerPath: string read FLedgerPath;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.DateUtils,
  System.Hash;

function WriteLedgerAtomicDurable(const ATargetPath: string; const ABytes: TBytes): Boolean;
var
  LTmp, LDir: string;
  LStream: TFileStream;
begin
  Result := False;
  LDir := ExtractFileDir(ATargetPath);
  if LDir <> '' then
    TDirectory.CreateDirectory(LDir);
  LTmp := ATargetPath + '.tmp';
  try
    LStream := TFileStream.Create(LTmp, fmCreate or fmShareExclusive);
    try
      if Length(ABytes) > 0 then
        LStream.WriteBuffer(ABytes[0], Length(ABytes));
      {$IFDEF MSWINDOWS}
      FlushFileBuffers(LStream.Handle);
      {$ENDIF}
    finally
      LStream.Free;
    end;
    {$IFDEF MSWINDOWS}
    Result := MoveFileExW(PChar(LTmp), PChar(ATargetPath),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH);
    if not Result then
      try TFile.Delete(LTmp); except end;
    {$ELSE}
    if TFile.Exists(ATargetPath) then TFile.Delete(ATargetPath);
    TFile.Move(LTmp, ATargetPath);
    Result := True;
    {$ENDIF}
  except
    if TFile.Exists(LTmp) then
      try TFile.Delete(LTmp); except end;
    Result := False;
  end;
end;

class function TLocalAssetLedger.KindToStr(AKind: TAssetKind): string;
begin
  case AKind of
    akScheduleRecipe:   Result := 'schedule_recipe';
    akPrintTemplate:    Result := 'print_template';
    akAcademicRuleCard: Result := 'academic_rule_card';
    akCustomerLedger:   Result := 'customer_ledger';
    akModelVerdict:     Result := 'model_verdict';
    akWorkspaceLayout:  Result := 'workspace_layout';
    akConflictCopy:     Result := 'conflict_copy';
  else
    Result := 'schedule_recipe';
  end;
end;

class function TLocalAssetLedger.StrToKind(const S: string): TAssetKind;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'print_template' then Result := akPrintTemplate
  else if L = 'academic_rule_card' then Result := akAcademicRuleCard
  else if L = 'customer_ledger' then Result := akCustomerLedger
  else if L = 'model_verdict' then Result := akModelVerdict
  else if L = 'workspace_layout' then Result := akWorkspaceLayout
  else if L = 'conflict_copy' then Result := akConflictCopy
  else Result := akScheduleRecipe;
end;

class function TLocalAssetLedger.SyncStateToStr(AState: TAssetSyncState): string;
begin
  case AState of
    assSynced:                Result := 'synced';
    assDirty:                 Result := 'dirty';
    assPendingConflictUpload: Result := 'pending_conflict_upload';
    assPendingQuotaConflict:  Result := 'pending_quota_conflict';
  else
    Result := 'local_only';
  end;
end;

class function TLocalAssetLedger.StrToSyncState(const S: string): TAssetSyncState;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'synced' then Result := assSynced
  else if L = 'dirty' then Result := assDirty
  else if L = 'pending_conflict_upload' then Result := assPendingConflictUpload
  else if L = 'pending_quota_conflict' then Result := assPendingQuotaConflict
  else Result := assLocalOnly;
end;

constructor TLocalAssetLedger.Create(const AVaultDir: string);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FItems := TList<TVaultAssetEntry>.Create;
  if Trim(AVaultDir) <> '' then
    FVaultDir := ExcludeTrailingPathDelimiter(AVaultDir)
  else
    FVaultDir := ResolveDeepKitSharedVaultDir;
  TDirectory.CreateDirectory(FVaultDir);
  FLedgerPath := TPath.Combine(FVaultDir, 'vault_ledger.json');
  FLock.Enter;
  try
    LoadUnlocked;
  finally
    FLock.Leave;
  end;
  AdoptOrphanConflictFiles;
end;

destructor TLocalAssetLedger.Destroy;
begin
  FreeAndNil(FItems);
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TLocalAssetLedger.LoadUnlocked: Boolean;
var
  LVal: TJSONValue;
  LArr: TJSONArray;
  LObj: TJSONObject;
  I: Integer;
  E: TVaultAssetEntry;
  S: string;
begin
  Result := False;
  FItems.Clear;
  if not TFile.Exists(FLedgerPath) then Exit(True);
  try
    LVal := TJSONObject.ParseJSONValue(TFile.ReadAllText(FLedgerPath, TEncoding.UTF8));
    if not (LVal is TJSONArray) then
    begin
      LVal.Free;
      Exit(False);
    end;
    try
      LArr := TJSONArray(LVal);
      for I := 0 to LArr.Count - 1 do
      begin
        if not (LArr.Items[I] is TJSONObject) then Continue;
        LObj := TJSONObject(LArr.Items[I]);
        E := Default(TVaultAssetEntry);
        LObj.TryGetValue<string>('asset_id', E.AssetId);
        LObj.TryGetValue<string>('object_key', E.ObjectKey);
        LObj.TryGetValue<string>('kind', S); E.Kind := StrToKind(S);
        LObj.TryGetValue<string>('title', E.Title);
        LObj.TryGetValue<string>('app_id', E.AppId);
        LObj.TryGetValue<string>('local_file_path', E.LocalFilePath);
        LObj.TryGetValue<string>('content_sha256', E.ContentSha256);
        LObj.TryGetValue<Int64>('server_ver', E.ServerVer);
        LObj.TryGetValue<Int64>('size_bytes', E.SizeBytes);
        LObj.TryGetValue<Boolean>('is_seed', E.IsSeed);
        LObj.TryGetValue<string>('sync_state', S); E.SyncState := StrToSyncState(S);
        LObj.TryGetValue<string>('updated_utc', E.UpdatedUtc);
        if E.ObjectKey <> '' then
          FItems.Add(E);
      end;
      Result := True;
    finally
      LVal.Free;
    end;
  except
    Result := False;
  end;
end;

function TLocalAssetLedger.SaveUnlocked: Boolean;
var
  LArr: TJSONArray;
  LObj: TJSONObject;
  I: Integer;
begin
  LArr := TJSONArray.Create;
  try
    for I := 0 to FItems.Count - 1 do
    begin
      LObj := TJSONObject.Create;
      LObj.AddPair('asset_id', FItems[I].AssetId);
      LObj.AddPair('object_key', FItems[I].ObjectKey);
      LObj.AddPair('kind', KindToStr(FItems[I].Kind));
      LObj.AddPair('title', FItems[I].Title);
      LObj.AddPair('app_id', FItems[I].AppId);
      LObj.AddPair('local_file_path', FItems[I].LocalFilePath);
      LObj.AddPair('content_sha256', FItems[I].ContentSha256);
      LObj.AddPair('server_ver', TJSONNumber.Create(FItems[I].ServerVer));
      LObj.AddPair('size_bytes', TJSONNumber.Create(FItems[I].SizeBytes));
      LObj.AddPair('is_seed', TJSONBool.Create(FItems[I].IsSeed));
      LObj.AddPair('sync_state', SyncStateToStr(FItems[I].SyncState));
      LObj.AddPair('updated_utc', FItems[I].UpdatedUtc);
      LArr.AddElement(LObj);
    end;
    Result := WriteLedgerAtomicDurable(FLedgerPath, TEncoding.UTF8.GetBytes(LArr.ToJSON));
  finally
    LArr.Free;
  end;
end;

function TLocalAssetLedger.SaveDurable: Boolean;
begin
  FLock.Enter;
  try
    Result := SaveUnlocked;
  finally
    FLock.Leave;
  end;
end;

function TLocalAssetLedger.UpsertAsset(const AEntry: TVaultAssetEntry): Boolean;
var
  I: Integer;
  E: TVaultAssetEntry;
begin
  E := AEntry;
  if E.UpdatedUtc = '' then
    E.UpdatedUtc := DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True);
  if E.AssetId = '' then
    E.AssetId := 'ast_' + Copy(THashSHA2.GetHashString(E.ObjectKey + E.UpdatedUtc), 1, 12);
  FLock.Enter;
  try
    for I := 0 to FItems.Count - 1 do
      if SameText(FItems[I].ObjectKey, E.ObjectKey) then
      begin
        FItems[I] := E;
        Exit(SaveUnlocked);
      end;
    FItems.Add(E);
    Result := SaveUnlocked;
  finally
    FLock.Leave;
  end;
end;

function TLocalAssetLedger.TryGetByKey(const AObjectKey: string;
  out AEntry: TVaultAssetEntry): Boolean;
var
  I: Integer;
begin
  Result := False;
  AEntry := Default(TVaultAssetEntry);
  FLock.Enter;
  try
    for I := 0 to FItems.Count - 1 do
      if SameText(FItems[I].ObjectKey, AObjectKey) then
      begin
        AEntry := FItems[I];
        Exit(True);
      end;
  finally
    FLock.Leave;
  end;
end;

function TLocalAssetLedger.RemoveByKey(const AObjectKey: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  FLock.Enter;
  try
    for I := FItems.Count - 1 downto 0 do
      if SameText(FItems[I].ObjectKey, AObjectKey) then
      begin
        FItems.Delete(I);
        Exit(SaveUnlocked);
      end;
  finally
    FLock.Leave;
  end;
end;

function TLocalAssetLedger.AllAssets: TArray<TVaultAssetEntry>;
begin
  FLock.Enter;
  try
    Result := FItems.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TLocalAssetLedger.OwnedAssetCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  FLock.Enter;
  try
    for I := 0 to FItems.Count - 1 do
      if (not FItems[I].IsSeed) and (FItems[I].Kind <> akConflictCopy) then
        Inc(Result);
  finally
    FLock.Leave;
  end;
end;

function TLocalAssetLedger.SummaryBadgeText: string;
begin
  Result := Format('已在深工坊妥善保管 %d 份家当', [OwnedAssetCount]);
end;

function TLocalAssetLedger.ExportPlaintextJson(const AObjectKey: string;
  out AJsonOut: string): Boolean;
var
  E: TVaultAssetEntry;
  Obj: TJSONObject;
begin
  // Graceful exit rule: even IsSeed or expired subscriptions can ALWAYS read & export plaintext.
  Result := False;
  AJsonOut := '';
  if not TryGetByKey(AObjectKey, E) then
    Exit;
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('object_key', E.ObjectKey);
    Obj.AddPair('kind', KindToStr(E.Kind));
    Obj.AddPair('title', E.Title);
    Obj.AddPair('app_id', E.AppId);
    Obj.AddPair('is_seed', TJSONBool.Create(E.IsSeed));
    if (E.LocalFilePath <> '') and TFile.Exists(E.LocalFilePath) then
      Obj.AddPair('content', TFile.ReadAllText(E.LocalFilePath, TEncoding.UTF8))
    else
      Obj.AddPair('content', '');
    AJsonOut := Obj.ToJSON;
    Result := True;
  finally
    Obj.Free;
  end;
end;

function TLocalAssetLedger.UpdateSyncState(const AObjectKey: string;
  ANewState: TAssetSyncState; AServerVer: Int64): Boolean;
var
  I: Integer;
  E: TVaultAssetEntry;
begin
  Result := False;
  FLock.Enter;
  try
    for I := 0 to FItems.Count - 1 do
      if SameText(FItems[I].ObjectKey, AObjectKey) then
      begin
        E := FItems[I];
        E.SyncState := ANewState;
        if AServerVer >= 0 then
          E.ServerVer := AServerVer;
        E.UpdatedUtc := DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True);
        FItems[I] := E;
        Exit(SaveUnlocked);
      end;
  finally
    FLock.Leave;
  end;
end;

function TLocalAssetLedger.AdoptOrphanConflictFiles: Integer;
var
  LFiles: TArray<string>;
  LFile, LName, LKey: string;
  LExists: Boolean;
  I: Integer;
  E: TVaultAssetEntry;
begin
  Result := 0;
  if not TDirectory.Exists(FVaultDir) then Exit;
  LFiles := TDirectory.GetFiles(FVaultDir, '*-conflict-*');
  for LFile in LFiles do
  begin
    LName := ExtractFileName(LFile);
    LKey := LowerCase(ChangeFileExt(LName, ''));
    LExists := False;
    FLock.Enter;
    try
      for I := 0 to FItems.Count - 1 do
        if SameText(FItems[I].LocalFilePath, LFile) or SameText(FItems[I].ObjectKey, LKey) then
        begin
          LExists := True;
          Break;
        end;
    finally
      FLock.Leave;
    end;
    if not LExists then
    begin
      E := Default(TVaultAssetEntry);
      E.ObjectKey := Copy(LKey, 1, 120);
      E.Kind := akConflictCopy;
      E.Title := '待上传冲突副本：' + LName;
      E.AppId := 'deepkit';
      E.LocalFilePath := LFile;
      E.SizeBytes := TFile.GetSize(LFile);
      E.ContentSha256 := LowerCase(THashSHA2.GetHashStringFromFile(LFile));
      E.SyncState := assPendingConflictUpload;
      if UpsertAsset(E) then
        Inc(Result);
    end;
  end;
end;

function TLocalAssetLedger.IndexLegacyUserFiles(const AFolder, AAppId: string;
  AKind: TAssetKind): Integer;
var
  LFiles: TArray<string>;
  LFile, LKey: string;
  E, Existing: TVaultAssetEntry;
begin
  Result := 0;
  if not TDirectory.Exists(AFolder) then Exit;
  LFiles := TDirectory.GetFiles(AFolder, '*.json');
  for LFile in LFiles do
  begin
    LKey := LowerCase(AAppId + '.' + ChangeFileExt(ExtractFileName(LFile), ''));
    if TryGetByKey(LKey, Existing) then Continue;
    E := Default(TVaultAssetEntry);
    E.ObjectKey := Copy(LKey, 1, 120);
    E.Kind := AKind;
    E.Title := ChangeFileExt(ExtractFileName(LFile), '');
    E.AppId := AAppId;
    E.LocalFilePath := LFile;
    E.SizeBytes := TFile.GetSize(LFile);
    E.ContentSha256 := LowerCase(THashSHA2.GetHashStringFromFile(LFile));
    E.SyncState := assLocalOnly;
    if UpsertAsset(E) then
      Inc(Result);
  end;
end;

end.

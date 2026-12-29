unit DeepBase.Updater.Verifier;

{*******************************************************************************
  DeepBase.Updater.Verifier - Update Metadata Parsing, Fail-Closed Manifest &
  Package Signature/Hash Verification, and Zip Path-Traversal Guard.

  Belongs to: DeepBasePlatform (sibling unit of DeepBase.Updater)
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Hash,
  System.DateUtils,
  System.IOUtils,
  System.Zip,
  System.Generics.Collections,
  DeepBase.Exceptions,
  DeepBase.Gate.Verdict,
  DeepBase.Update.Contracts
  {$IFDEF MSWINDOWS}
  , DeepBase.Crypto.RSA
  {$ENDIF}
  {$IF DEFINED(MACOS) OR DEFINED(LINUX)}
  , DeepBase.Crypto.OpenSSL
  {$ENDIF};

function ParseUpdateInfoFromJsonObject(const JSON: TJSONObject;
  ADefaultInstallMode: TUpdateInstallMode): TUpdateInfo;

function VerifyUpdateRsaSignature(const Data, Signature, PublicKeyPEM: string;
  out ErrorMsg: string): TGateVerdict;

function VerifyUpdateFileSha256(const FilePath, ExpectedHash: string;
  out ErrorMsg: string): TGateVerdict;

function VerifyUpdateManifestGate(const Info: TUpdateInfo;
  const PublicKeyPEM: string; out ErrorMsg: string): TGateVerdict;

function StageAndVerifyUpdatePackageCore(const AInfo: TUpdateInfo;
  const APackagePath, APublicKeyPEM: string; out AErrMsg: string): TGateVerdict;

procedure ValidateAndExtractUpdateZip(const PackagePath, ExtractPath: string);

implementation

function ReadJsonStr(const AObj: TJSONObject; const PrimaryKey, FallbackKey: string;
  const DefaultValue: string = ''): string;
begin
  Result := DefaultValue;
  if AObj = nil then
    Exit;
  Result := AObj.GetValue<string>(PrimaryKey, DefaultValue);
  if (Result = '') and (FallbackKey <> '') then
    Result := AObj.GetValue<string>(FallbackKey, DefaultValue);
end;

function ReadJsonBool(const AObj: TJSONObject; const PrimaryKey, FallbackKey: string;
  const DefaultValue: Boolean): Boolean;
begin
  Result := DefaultValue;
  if AObj = nil then
    Exit;
  if AObj.GetValue(PrimaryKey) <> nil then
    Exit(AObj.GetValue<Boolean>(PrimaryKey, DefaultValue));
  if (FallbackKey <> '') and (AObj.GetValue(FallbackKey) <> nil) then
    Exit(AObj.GetValue<Boolean>(FallbackKey, DefaultValue));
end;

function ReadJsonInt(const AObj: TJSONObject; const PrimaryKey, FallbackKey: string;
  const DefaultValue: Integer): Integer;
begin
  Result := DefaultValue;
  if AObj = nil then
    Exit;
  if AObj.GetValue(PrimaryKey) <> nil then
    Exit(AObj.GetValue<Integer>(PrimaryKey, DefaultValue));
  if (FallbackKey <> '') and (AObj.GetValue(FallbackKey) <> nil) then
    Exit(AObj.GetValue<Integer>(FallbackKey, DefaultValue));
end;

function ParseUpdateInfoFromJsonObject(const JSON: TJSONObject;
  ADefaultInstallMode: TUpdateInstallMode): TUpdateInfo;
var
  FilesArray: TJSONArray;
  FileObj: TJSONObject;
  PolicyObj: TJSONObject;
  I: Integer;
  LMode: string;
  LReleaseNotes: string;
  LDownloadUrl: string;
  LDownloadSize: Int64;
  LPackageHash: string;
  LDateStr: string;
  LVersion: string;
begin
  Result := Default(TUpdateInfo);
  if JSON = nil then
    Exit;

  Result.AppId := JSON.GetValue<string>('appId', '');
  if Result.AppId = '' then
    Result.AppId := JSON.GetValue<string>('app_id', '');
  LVersion := JSON.GetValue<string>('version', '');
  if LVersion = '' then
    LVersion := JSON.GetValue<string>('latest_version', '');
  if LVersion = '' then
    LVersion := JSON.GetValue<string>('latestVersion', '');
  Result.Version := TSemanticVersion.Parse(LVersion);
  Result.Title := JSON.GetValue<string>('title', '');
  Result.Description := JSON.GetValue<string>('description', '');
  LReleaseNotes := JSON.GetValue<string>('release_notes', '');
  if LReleaseNotes = '' then
    LReleaseNotes := JSON.GetValue<string>('releaseNotes', '');
  Result.ReleaseNotes := LReleaseNotes;

  LDownloadUrl := JSON.GetValue<string>('package_url', '');
  if LDownloadUrl = '' then
    LDownloadUrl := JSON.GetValue<string>('packageUrl', '');
  if LDownloadUrl = '' then
    LDownloadUrl := JSON.GetValue<string>('download_url', '');
  if LDownloadUrl = '' then
    LDownloadUrl := JSON.GetValue<string>('downloadUrl', '');
  if LDownloadUrl = '' then
    LDownloadUrl := JSON.GetValue<string>('manifest_url', '');
  if LDownloadUrl = '' then
    LDownloadUrl := JSON.GetValue<string>('manifestUrl', '');
  Result.DownloadUrl := LDownloadUrl;

  LDownloadSize := JSON.GetValue<Int64>('download_size', 0);
  if LDownloadSize = 0 then
    LDownloadSize := JSON.GetValue<Int64>('downloadSize', 0);
  if LDownloadSize = 0 then
    LDownloadSize := JSON.GetValue<Int64>('package_size', 0);
  if LDownloadSize = 0 then
    LDownloadSize := JSON.GetValue<Int64>('packageSize', 0);
  if LDownloadSize = 0 then
    LDownloadSize := JSON.GetValue<Int64>('fileSize', 0);
  Result.DownloadSize := LDownloadSize;

  LPackageHash := JSON.GetValue<string>('package_hash', '');
  if LPackageHash = '' then
    LPackageHash := JSON.GetValue<string>('packageHash', '');
  if LPackageHash = '' then
    LPackageHash := JSON.GetValue<string>('sha256', '');
  Result.PackageHash := NormalizePackageHash(LPackageHash);
  Result.Signature := JSON.GetValue<string>('signature', '');
  Result.ManifestHash := JSON.GetValue<string>('manifestHash', '');
  if Result.ManifestHash = '' then
    Result.ManifestHash := JSON.GetValue<string>('manifest_hash', '');
  Result.ManifestSignature := JSON.GetValue<string>('manifestSignature', '');
  if Result.ManifestSignature = '' then
    Result.ManifestSignature := JSON.GetValue<string>('manifest_signature', '');
  Result.IsMandatory := ReadJsonBool(JSON, 'mandatory', 'is_mandatory', False);
  if not Result.IsMandatory then
    Result.IsMandatory := ReadJsonBool(JSON, 'force_update', 'forceUpdate', False);
  Result.Channel := ParseChannel(JSON.GetValue<string>('channel', 'stable'));
  Result.InstallPolicy.Mode := ADefaultInstallMode;
  Result.InstallPolicy.AllowSilent := False;
  Result.InstallPolicy.BackgroundDownload := True;
  Result.InstallPolicy.IdleWindowMinutes := 0;
  Result.InstallPolicy.ForceRestart := Result.IsMandatory;

  if JSON.GetValue<string>('update_type', '') = 'incremental' then
    Result.UpdateType := utIncremental
  else if JSON.GetValue<string>('update_type', '') = 'patch' then
    Result.UpdateType := utPatch
  else
    Result.UpdateType := utFull;

  Result.MinVersion := TSemanticVersion.Parse(
    JSON.GetValue<string>('min_version', ''));

  LDateStr := JSON.GetValue<string>('release_date', '');
  if LDateStr = '' then
    LDateStr := JSON.GetValue<string>('releaseDate', '');
  if LDateStr = '' then
    LDateStr := JSON.GetValue<string>('publishedAt', '');
  if LDateStr <> '' then
  begin
    try
      Result.ReleaseDate := ISO8601ToDate(LDateStr);
    except
      Result.ReleaseDate := Now;
    end;
  end
  else
    Result.ReleaseDate := Now;

  PolicyObj := JSON.GetValue<TJSONObject>('installPolicy', nil);
  if PolicyObj = nil then
    PolicyObj := JSON.GetValue<TJSONObject>('install_policy', nil);

  if PolicyObj <> nil then
  begin
    LMode := ReadJsonStr(PolicyObj, 'mode', 'installMode', '');
    if LMode = '' then
      LMode := ReadJsonStr(PolicyObj, 'install_mode', '', '');
    if LMode <> '' then
      Result.InstallPolicy.Mode := ParseInstallMode(LMode);

    Result.InstallPolicy.AllowSilent := ReadJsonBool(PolicyObj, 'allowSilent', 'allow_silent',
      Result.InstallPolicy.AllowSilent);
    Result.InstallPolicy.BackgroundDownload := ReadJsonBool(PolicyObj, 'backgroundDownload',
      'background_download', Result.InstallPolicy.BackgroundDownload);
    Result.InstallPolicy.IdleWindowMinutes := ReadJsonInt(PolicyObj, 'idleWindowMinutes',
      'idle_window_minutes', Result.InstallPolicy.IdleWindowMinutes);
    Result.InstallPolicy.ForceRestart := ReadJsonBool(PolicyObj, 'forceRestart', 'force_restart',
      Result.InstallPolicy.ForceRestart);
  end
  else
  begin
    LMode := ReadJsonStr(JSON, 'installMode', 'install_mode', '');
    if LMode <> '' then
      Result.InstallPolicy.Mode := ParseInstallMode(LMode);
    Result.InstallPolicy.AllowSilent := ReadJsonBool(JSON, 'allowSilent', 'allow_silent',
      Result.InstallPolicy.AllowSilent);
    Result.InstallPolicy.BackgroundDownload := ReadJsonBool(JSON, 'backgroundDownload',
      'background_download', Result.InstallPolicy.BackgroundDownload);
    Result.InstallPolicy.IdleWindowMinutes := ReadJsonInt(JSON, 'idleWindowMinutes',
      'idle_window_minutes', Result.InstallPolicy.IdleWindowMinutes);
    Result.InstallPolicy.ForceRestart := ReadJsonBool(JSON, 'forceRestart', 'force_restart',
      Result.InstallPolicy.ForceRestart);
  end;

  FilesArray := JSON.GetValue<TJSONArray>('files', nil);
  if FilesArray <> nil then
  begin
    SetLength(Result.Files, FilesArray.Count);
    for I := 0 to FilesArray.Count - 1 do
    begin
      FileObj := FilesArray.Items[I] as TJSONObject;
      Result.Files[I].FileName := FileObj.GetValue<string>('name', '');
      Result.Files[I].RelativePath := FileObj.GetValue<string>('path', '');
      Result.Files[I].Size := FileObj.GetValue<Int64>('size', 0);
      Result.Files[I].Hash := FileObj.GetValue<string>('hash', '');
      if Result.Files[I].Hash = '' then
        Result.Files[I].Hash := FileObj.GetValue<string>('sha256', '');
      Result.Files[I].Action := FileObj.GetValue<string>('action', 'update');

      if I = 0 then
      begin
        if Result.DownloadUrl = '' then
        begin
          Result.DownloadUrl := FileObj.GetValue<string>('url', '');
          if Result.DownloadUrl = '' then
            Result.DownloadUrl := FileObj.GetValue<string>('downloadUrl', '');
        end;
        if Result.DownloadSize = 0 then
          Result.DownloadSize := Result.Files[I].Size;
        if Result.PackageHash = '' then
          Result.PackageHash := NormalizePackageHash(Result.Files[I].Hash);
      end;
    end;
  end;
end;

function VerifyUpdateRsaSignature(const Data, Signature, PublicKeyPEM: string;
  out ErrorMsg: string): TGateVerdict;
{$IFDEF MSWINDOWS}
var
  LVerifier: TRSAVerifier;
{$ENDIF}
{$IF DEFINED(MACOS) OR DEFINED(LINUX)}
var
  LDataBytes: TBytes;
  LError: string;
{$ENDIF}

  function Reject(const AReason: string): TGateVerdict;
  begin
    ErrorMsg := AReason;
    Result := TGateVerdict.Rejected(AReason);
  end;

begin
  ErrorMsg := '';
  if Signature = '' then
    Exit(Reject('Signature is empty'));
  if PublicKeyPEM = '' then
    Exit(Reject('RSA public key is not configured. Cannot verify update signature.'));

  {$IFDEF MSWINDOWS}
  LVerifier := TRSAVerifier.Create;
  try
    if not LVerifier.LoadPublicKeyPEM(PublicKeyPEM) then
      Exit(Reject('Failed to load public key: ' + LVerifier.LastError));

    if not LVerifier.VerifySignature(Data, Signature) then
      Exit(Reject('Signature verification failed: ' + LVerifier.LastError));
  finally
    LVerifier.Free;
  end;
  {$ELSE}
    {$IF DEFINED(MACOS) OR DEFINED(LINUX)}
    LDataBytes := TEncoding.UTF8.GetBytes(Data);
    if not OpenSSL_RSAVerifySHA256(PublicKeyPEM, LDataBytes, Signature, LError) then
      Exit(Reject(LError));
    {$ELSE}
    Exit(Reject('RSA signature verifier requires Windows CNG or POSIX OpenSSL backend'));
    {$ENDIF}
  {$ENDIF}
  Result := TGateVerdict.Approved;
end;

function VerifyUpdateFileSha256(const FilePath, ExpectedHash: string;
  out ErrorMsg: string): TGateVerdict;
var
  FileStream: TFileStream;
  ActualHash: string;

  function Reject(const AReason: string): TGateVerdict;
  begin
    ErrorMsg := AReason;
    Result := TGateVerdict.Rejected(AReason);
  end;

begin
  ErrorMsg := '';
  if not FileExists(FilePath) then
    Exit(Reject('File not found for hash verification: ' + FilePath));
  if ExpectedHash = '' then
    Exit(Reject('Package hash is missing. Cannot verify update integrity.'));

  FileStream := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyWrite);
  try
    ActualHash := THashSHA2.GetHashString(FileStream, SHA256);
  finally
    FreeAndNil(FileStream);
  end;

  if not SameText(ActualHash, NormalizePackageHash(ExpectedHash)) then
    Exit(Reject('File hash mismatch: expected ' + ExpectedHash + ', got ' + ActualHash));
  Result := TGateVerdict.Approved;
end;

function VerifyUpdateManifestGate(const Info: TUpdateInfo;
  const PublicKeyPEM: string; out ErrorMsg: string): TGateVerdict;
var
  ManifestPayload, ComputedManifestHash, ExpectedManifestHash: string;
  LVerdict: TGateVerdict;
  LSigErr: string;
begin
  ErrorMsg := '';
  if Info.PackageHash = '' then
  begin
    ErrorMsg := 'Package hash is missing; update refused (fail-closed)';
    Exit(TGateVerdict.Rejected(ErrorMsg));
  end;
  if Info.Signature = '' then
  begin
    ErrorMsg := 'Package signature is missing; update refused (fail-closed)';
    Exit(TGateVerdict.Rejected(ErrorMsg));
  end;
  if Info.ManifestSignature = '' then
  begin
    ErrorMsg := 'Manifest signature is missing; update refused (fail-closed)';
    Exit(TGateVerdict.Rejected(ErrorMsg));
  end;
  if PublicKeyPEM = '' then
  begin
    ErrorMsg := 'RSA public key is not configured; update refused (fail-closed)';
    Exit(TGateVerdict.Rejected(ErrorMsg));
  end;

  ManifestPayload := BuildManifestSignaturePayload(Info);
  ComputedManifestHash := LowerCase(THashSHA2.GetHashString(ManifestPayload));
  ExpectedManifestHash := NormalizePackageHash(Info.ManifestHash);
  if Trim(ExpectedManifestHash) = '' then
  begin
    ErrorMsg := 'Manifest hash is missing; update refused (fail-closed)';
    Exit(TGateVerdict.Rejected(ErrorMsg));
  end;
  if not SameText(ExpectedManifestHash, ComputedManifestHash) then
  begin
    ErrorMsg := 'Manifest hash verification failed';
    Exit(TGateVerdict.Rejected(ErrorMsg));
  end;

  LVerdict := VerifyUpdateRsaSignature(ManifestPayload, Info.ManifestSignature, PublicKeyPEM, LSigErr);
  if not LVerdict.IsApproved then
  begin
    ErrorMsg := 'Manifest signature verification failed: ' + LVerdict.Reason;
    Exit(TGateVerdict.Rejected(ErrorMsg));
  end;

  Result := TGateVerdict.Approved;
end;

function StageAndVerifyUpdatePackageCore(const AInfo: TUpdateInfo;
  const APackagePath, APublicKeyPEM: string; out AErrMsg: string): TGateVerdict;
var
  LComputedHash: string;
  {$IFDEF MSWINDOWS}
  LVerifier: TRSAVerifier;
  {$ENDIF}
  {$IF DEFINED(MACOS) OR DEFINED(LINUX)}
  LErr: string;
  {$ENDIF}

  function Reject(const AReason: string): TGateVerdict;
  begin
    AErrMsg := AReason;
    Result := TGateVerdict.Rejected(AReason);
  end;

begin
  AErrMsg := '';
  if not TFile.Exists(APackagePath) then
    Exit(Reject('Package file does not exist: ' + APackagePath));
  if Trim(AInfo.PackageHash) = '' then
    Exit(Reject('Package hash is missing; update refused (fail-closed)'));
  if Trim(AInfo.Signature) = '' then
    Exit(Reject('Package signature is missing; update refused (fail-closed)'));
  if Trim(APublicKeyPEM) = '' then
    Exit(Reject('No RSA public key configured; cannot verify package signature (fail-closed)'));

  LComputedHash := LowerCase(THashSHA2.GetHashStringFromFile(APackagePath));
  if not SameText(LComputedHash, NormalizePackageHash(AInfo.PackageHash)) then
    Exit(Reject(Format('Package hash mismatch: expected %s, got %s',
      [NormalizePackageHash(AInfo.PackageHash), LComputedHash])));

  try
    {$IFDEF MSWINDOWS}
    LVerifier := TRSAVerifier.Create;
    try
      if not LVerifier.LoadPublicKeyPEM(APublicKeyPEM) then
        Exit(Reject('Failed to load RSA public key: ' + LVerifier.LastError));

      if not LVerifier.VerifySignature(NormalizePackageHash(AInfo.PackageHash), AInfo.Signature) then
        Exit(Reject('Package RSA-SHA256 signature verification failed: ' + LVerifier.LastError));
    finally
      LVerifier.Free;
    end;
    {$ELSE}
      {$IF DEFINED(MACOS) OR DEFINED(LINUX)}
      if not OpenSSL_RSAVerifySHA256(APublicKeyPEM,
        TEncoding.UTF8.GetBytes(NormalizePackageHash(AInfo.PackageHash)),
        AInfo.Signature, LErr) then
        Exit(Reject('Package RSA-SHA256 signature verification failed: ' + LErr));
      {$ELSE}
      Exit(Reject('RSA signature verifier requires Windows CNG or POSIX OpenSSL backend'));
      {$ENDIF}
    {$ENDIF}
  except
    on E: Exception do
      Exit(Reject('RSA verification exception: ' + E.Message));
  end;

  Result := TGateVerdict.Approved;
end;

procedure ValidateAndExtractUpdateZip(const PackagePath, ExtractPath: string);
var
  Zip: TZipFile;
  CanonicalExtract, CanonicalDest, FileName: string;
  I: Integer;
begin
  CanonicalExtract := IncludeTrailingPathDelimiter(TPath.GetFullPath(ExtractPath));
  Zip := TZipFile.Create;
  try
    Zip.Open(PackagePath, zmRead);
    for I := 0 to Zip.FileCount - 1 do
    begin
      FileName := Zip.FileNames[I];
      if TPath.IsPathRooted(FileName) then
        raise EInvalidOperationException.CreateFmt(
          'Unsafe zip entry (absolute path): %s', [FileName]);
      if Pos('..', FileName) > 0 then
        raise EInvalidOperationException.CreateFmt(
          'Unsafe zip entry (path traversal): %s', [FileName]);
      CanonicalDest := TPath.GetFullPath(TPath.Combine(ExtractPath, FileName));
      if not CanonicalDest.StartsWith(CanonicalExtract, True) then
        raise EInvalidOperationException.CreateFmt(
          'Unsafe zip entry (escapes target): %s', [FileName]);
    end;
    Zip.ExtractAll(ExtractPath);
    Zip.Close;
  finally
    Zip.Free;
  end;
end;

end.

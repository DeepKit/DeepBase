{ ============================================================================
  DeepBase.Portable - Unified Portable Flag & Dual-Anchor Data Root Resolver

  Rules (FINAL-SPEC §二.2):
  - Checks `<ExeDir>\portable.flag` (or test override).
  - Portable mode routes all DeepKit state to `<ExeDir>\data\<AppId>\` and
    `<ExeDir>\data\_shared_vault\`, with ZERO HKCU / Credential Manager writes.
  - Dual-file monotonic anti-rollback anchor (`anchor_a.dat` / `anchor_b.dat`)
    using SHA-256 integrity tag; if both are missing, reports NeedsOnlineCalibration.
  Pure RTL, cross-platform safe.
  ============================================================================ }

unit DeepBase.Portable;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Hash;

type
  TPortableAnchorRead = record
    Valid: Boolean;
    NeedsOnlineCalibration: Boolean;
    HighestGeneration: Int64;
    HighestUnixSec: Int64;
    UsedBackupFallback: Boolean;
  end;

function ResolveDeepKitExeDir(const AExeDir: string = ''): string;
function IsDeepKitPortableMode(const AExeDir: string = ''): Boolean;
function ResolveDeepKitDataBaseDir(const AExeDir: string = ''): string;
function ResolveDeepKitAppDataDir(const AAppId: string; const AExeDir: string = ''): string;
function ResolveDeepKitSharedVaultDir(const AExeDir: string = ''): string;
function ReadPortableDualAnchor(const AAnchorDir: string): TPortableAnchorRead;
function WritePortableDualAnchor(const AAnchorDir: string;
  AHighestGen, AHighestUnixSec: Int64): Boolean;
procedure SetDeepKitPortableOverrideForTest(AEnabled: Boolean; const ABaseDir: string);
procedure ClearDeepKitPortableOverrideForTest;

implementation

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows;
{$ENDIF}

const
  PORTABLE_FLAG_NAME = 'portable.flag';
  ANCHOR_A_NAME = 'anchor_a.dat';
  ANCHOR_B_NAME = 'anchor_b.dat';
  ANCHOR_SALT = 'DeepKit.PortableAnchor.v1|';

var
  GTestOverrideActive: Boolean = False;
  GTestOverridePortable: Boolean = False;
  GTestOverrideBaseDir: string = '';

function ResolveDeepKitExeDir(const AExeDir: string): string;
begin
  if Trim(AExeDir) <> '' then
    Exit(ExcludeTrailingPathDelimiter(ExpandFileName(AExeDir)));
  Result := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
end;

function IsDeepKitPortableMode(const AExeDir: string): Boolean;
var
  Dir: string;
begin
  if GTestOverrideActive and (Trim(AExeDir) = '') then
    Exit(GTestOverridePortable);
  Dir := ResolveDeepKitExeDir(AExeDir);
  Result := TFile.Exists(TPath.Combine(Dir, PORTABLE_FLAG_NAME));
end;

function ResolveDeepKitDataBaseDir(const AExeDir: string): string;
var
  Dir: string;
begin
  if GTestOverrideActive and (Trim(AExeDir) = '') and (GTestOverrideBaseDir <> '') then
    Exit(ExcludeTrailingPathDelimiter(GTestOverrideBaseDir));
  if IsDeepKitPortableMode(AExeDir) then
  begin
    Dir := TPath.Combine(ResolveDeepKitExeDir(AExeDir), 'data');
    Exit(Dir);
  end;
  {$IFDEF MSWINDOWS}
  Dir := GetEnvironmentVariable('LOCALAPPDATA');
  if Dir = '' then
    Dir := TPath.GetHomePath;
  Result := TPath.Combine(Dir, 'DeepKit');
  {$ELSE}
  Result := TPath.Combine(TPath.GetHomePath, '.deepkit');
  {$ENDIF}
end;

function SanitizeAppToken(const AAppId: string): string;
var
  C: Char;
begin
  Result := '';
  for C in LowerCase(Trim(AAppId)) do
    if CharInSet(C, ['a'..'z', '0'..'9', '-', '_', '.']) then
      Result := Result + C;
  if (Result = '') or (Result = '.') or (Result = '..') then
    Result := 'default';
end;

function ResolveDeepKitAppDataDir(const AAppId, AExeDir: string): string;
begin
  Result := TPath.Combine(ResolveDeepKitDataBaseDir(AExeDir), SanitizeAppToken(AAppId));
  TDirectory.CreateDirectory(Result);
end;

function ResolveDeepKitSharedVaultDir(const AExeDir: string): string;
begin
  Result := TPath.Combine(ResolveDeepKitDataBaseDir(AExeDir), '_shared_vault');
  TDirectory.CreateDirectory(Result);
end;

function ComputeAnchorMac(AGen, AUnixSec: Int64): string;
begin
  Result := LowerCase(THashSHA2.GetHashString(
    Format('%s%d|%d', [ANCHOR_SALT, AGen, AUnixSec]), THashSHA2.TSHA2Version.SHA256));
end;

function TryReadSingleAnchor(const APath: string; out AGen, AUnixSec: Int64): Boolean;
var
  Lines: TStringList;
  Mac: string;
begin
  Result := False;
  AGen := 0;
  AUnixSec := 0;
  if not TFile.Exists(APath) then
    Exit;
  Lines := TStringList.Create;
  try
    try
      Lines.LoadFromFile(APath, TEncoding.UTF8);
    except
      Exit(False);
    end;
    if Lines.Count < 3 then
      Exit;
    if not TryStrToInt64(Trim(Lines[0]), AGen) then
      Exit;
    if not TryStrToInt64(Trim(Lines[1]), AUnixSec) then
      Exit;
    Mac := LowerCase(Trim(Lines[2]));
    Result := (AGen >= 0) and (AUnixSec >= 0) and (Mac = ComputeAnchorMac(AGen, AUnixSec));
  finally
    Lines.Free;
  end;
end;

function WriteSingleAnchorAtomic(const APath: string; AGen, AUnixSec: Int64): Boolean;
var
  Tmp, Content: string;
  Bytes: TBytes;
  FS: TFileStream;
begin
  Result := False;
  Content := Format('%d'#13#10'%d'#13#10'%s'#13#10, [AGen, AUnixSec, ComputeAnchorMac(AGen, AUnixSec)]);
  Bytes := TEncoding.UTF8.GetBytes(Content);
  Tmp := APath + '.tmp';
  try
    FS := TFileStream.Create(Tmp, fmCreate or fmShareExclusive);
    try
      FS.WriteBuffer(Bytes[0], Length(Bytes));
      {$IFDEF MSWINDOWS}
      FlushFileBuffers(FS.Handle);
      {$ENDIF}
    finally
      FS.Free;
    end;
    {$IFDEF MSWINDOWS}
    Result := MoveFileExW(PChar(Tmp), PChar(APath),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH);
    if not Result then
      try TFile.Delete(Tmp); except end;
    {$ELSE}
    if TFile.Exists(APath) then
      TFile.Delete(APath);
    TFile.Move(Tmp, APath);
    Result := True;
    {$ENDIF}
  except
    if TFile.Exists(Tmp) then
      try TFile.Delete(Tmp); except end;
    Result := False;
  end;
end;

function ReadPortableDualAnchor(const AAnchorDir: string): TPortableAnchorRead;
var
  OkA, OkB: Boolean;
  GenA, SecA, GenB, SecB: Int64;
begin
  Result := Default(TPortableAnchorRead);
  OkA := TryReadSingleAnchor(TPath.Combine(AAnchorDir, ANCHOR_A_NAME), GenA, SecA);
  OkB := TryReadSingleAnchor(TPath.Combine(AAnchorDir, ANCHOR_B_NAME), GenB, SecB);
  if (not OkA) and (not OkB) then
  begin
    Result.Valid := False;
    Result.NeedsOnlineCalibration := True;
    Exit;
  end;
  Result.Valid := True;
  Result.NeedsOnlineCalibration := False;
  if OkA and OkB then
  begin
    if GenA >= GenB then
      Result.HighestGeneration := GenA
    else
      Result.HighestGeneration := GenB;
    if SecA >= SecB then
      Result.HighestUnixSec := SecA
    else
      Result.HighestUnixSec := SecB;
    Exit;
  end;
  Result.UsedBackupFallback := not OkA;
  if OkA then
  begin
    Result.HighestGeneration := GenA;
    Result.HighestUnixSec := SecA;
  end
  else
  begin
    Result.HighestGeneration := GenB;
    Result.HighestUnixSec := SecB;
  end;
end;

function WritePortableDualAnchor(const AAnchorDir: string;
  AHighestGen, AHighestUnixSec: Int64): Boolean;
var
  Existing: TPortableAnchorRead;
  Gen, Sec: Int64;
begin
  TDirectory.CreateDirectory(AAnchorDir);
  Existing := ReadPortableDualAnchor(AAnchorDir);
  Gen := AHighestGen;
  Sec := AHighestUnixSec;
  if Existing.Valid then
  begin
    if Existing.HighestGeneration > Gen then
      Gen := Existing.HighestGeneration;
    if Existing.HighestUnixSec > Sec then
      Sec := Existing.HighestUnixSec;
  end;
  Result := WriteSingleAnchorAtomic(TPath.Combine(AAnchorDir, ANCHOR_A_NAME), Gen, Sec) and
            WriteSingleAnchorAtomic(TPath.Combine(AAnchorDir, ANCHOR_B_NAME), Gen, Sec);
end;

procedure SetDeepKitPortableOverrideForTest(AEnabled: Boolean; const ABaseDir: string);
begin
  GTestOverrideActive := True;
  GTestOverridePortable := AEnabled;
  GTestOverrideBaseDir := ABaseDir;
end;

procedure ClearDeepKitPortableOverrideForTest;
begin
  GTestOverrideActive := False;
  GTestOverridePortable := False;
  GTestOverrideBaseDir := '';
end;

end.

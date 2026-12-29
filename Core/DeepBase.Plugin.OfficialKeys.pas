{ ============================================================================
  DeepBase.Plugin.OfficialKeys - Workshop Master Public Key, Channel & Edition SSOT

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.Plugins.Verifier.pas（通用验签器，不含全工坊
     统一公钥、通道语法或日期展示名 helper）与各产品宿主（如 DeepLaunchPluginHost.pas）。
  2. 不复用理由：跨产品共享的官方主公钥、严格小写通道校验、宿主兼容范围校验及 D4=A
     「内数字、外日期」版本格式化须置于无 VCL/DB 依赖的单一 Core 单元，避免各仓分叉。
  3. 落位：DeepBase/Core/DeepBase.Plugin.OfficialKeys.pas（已登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.Plugin.OfficialKeys;

interface

uses
  System.SysUtils,
  System.StrUtils,
  System.DateUtils;

const
  DEEPKIT_OFFICIAL_PLUGIN_KEY_ID = 'deepkit-official-2026';
  DEEPKIT_OFFICIAL_PLUGIN_KEY_USAGE = 'plugin_official_bundle';
  DEEPKIT_OFFICIAL_PLUGIN_CABI = '1.2';
  DEEPKIT_OFFICIAL_PLUGIN_PUB_PEM =
    '-----BEGIN PUBLIC KEY-----' + #10 +
    'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAqFTNFsGxG6aA1hhf3e1a' + #10 +
    'pcXLgkaJAja30xHovn+IVa4huqGtUUgZ5RYjb6k1mFbrRvwiiEsjoOtb9HAY4QUP' + #10 +
    '8/t2H7kqGz6fqGUjQJBbNrNYE9izQlbbKlUGTKHbXNtSGqXOpvUAhmQaoz3qTHbM' + #10 +
    'QgEJ+5x4koeZ8gB/70DbSZ35t1h4zPzYMXxgiC5k76DnpfOvDGIVflkWPGQNVzGG' + #10 +
    'D7FOQb56iUPaV/Iy2H63wSTtXtSF4ERyU32B627q33YCyWm4nEX0YERhT7Inaopn' + #10 +
    '1arktc6IplLwHYNeIcEP5LaY2+ndyOHcwNS7CbuOGl4xru1soCj8xZR8Kr8+MOF/' + #10 +
    'JwIDAQAB' + #10 +
    '-----END PUBLIC KEY-----';

function IsValidPluginChannelName(const AChannel: string): Boolean;
function IsPackOnlyChannel(const AChannel: string): Boolean;
function BuildHostDefaultChannel(const AHostVersion: string): string;
function TryParseStrictSemVer(const ARaw: string; out AMajor, AMinor, APatch: Integer): Boolean;
function IsHostVersionRangeValid(const AMinHost, AMaxHost: string): Boolean;
function IsHostVersionCompatible(const AHostVersion, AMinHost, AMaxHost: string): Boolean;
function FormatPluginHumanEdition(AIssuedUtc: TDateTime; AGeneration: Int64 = 0): string; overload;
function FormatPluginHumanEdition(const AIssuedIso: string; AGeneration: Int64 = 0): string; overload;
function IsPortableFlagActive(const AExeDir: string = ''): Boolean;

implementation

uses
  System.IOUtils;

function IsValidPluginChannelName(const AChannel: string): Boolean;
var
  I, LLen: Integer;
  C: Char;
begin
  Result := False;
  LLen := Length(AChannel);
  if (LLen < 1) or (LLen > 48) then
    Exit;
  C := AChannel[1];
  if not (((C >= 'a') and (C <= 'z')) or ((C >= '0') and (C <= '9'))) then
    Exit;
  for I := 2 to LLen do
  begin
    C := AChannel[I];
    if not (((C >= 'a') and (C <= 'z')) or ((C >= '0') and (C <= '9')) or (C = '-')) then
      Exit;
  end;
  Result := True;
end;

function IsPackOnlyChannel(const AChannel: string): Boolean;
begin
  Result := AChannel.StartsWith('pack-', False) and IsValidPluginChannelName(AChannel);
end;

function TryParseStrictSemVer(const ARaw: string; out AMajor, AMinor, APatch: Integer): Boolean;
var
  LText, LCore: string;
  LParts: TArray<string>;
  LNums: array[0..2] of Integer;
  I, J, LCut: Integer;
  C: Char;
begin
  Result := False;
  AMajor := 0;
  AMinor := 0;
  APatch := 0;
  LText := Trim(ARaw);
  if LText = '' then
    Exit;
  if (LText[1] = 'v') or (LText[1] = 'V') then
    Delete(LText, 1, 1);
  LCore := LText;
  LCut := Pos('-', LCore);
  if LCut > 0 then
    LCore := Copy(LCore, 1, LCut - 1);
  LCut := Pos('+', LCore);
  if LCut > 0 then
    LCore := Copy(LCore, 1, LCut - 1);
  if LCore = '' then
    Exit;
  LParts := LCore.Split(['.']);
  if (Length(LParts) < 1) or (Length(LParts) > 4) then
    Exit;
  for I := 0 to High(LParts) do
  begin
    if LParts[I] = '' then
      Exit;
    for J := 1 to Length(LParts[I]) do
    begin
      C := LParts[I][J];
      if not ((C >= '0') and (C <= '9')) then
        Exit;
    end;
  end;
  LNums[0] := 0;
  LNums[1] := 0;
  LNums[2] := 0;
  for I := 0 to High(LParts) do
    if I <= 2 then
      if not TryStrToInt(LParts[I], LNums[I]) then
        Exit;
  AMajor := LNums[0];
  AMinor := LNums[1];
  APatch := LNums[2];
  Result := True;
end;

function CompareSemVerTriples(AMajA, AMinA, APatA, AMajB, AMinB, APatB: Integer): Integer;
begin
  if AMajA <> AMajB then
    Exit(AMajA - AMajB);
  if AMinA <> AMinB then
    Exit(AMinA - AMinB);
  Result := APatA - APatB;
end;

function BuildHostDefaultChannel(const AHostVersion: string): string;
var
  LMaj, LMin, LPat: Integer;
begin
  if TryParseStrictSemVer(AHostVersion, LMaj, LMin, LPat) and (LMaj >= 0) then
    Result := Format('stable-v%d', [LMaj])
  else
    Result := 'stable-v1';
end;

function IsHostVersionRangeValid(const AMinHost, AMaxHost: string): Boolean;
var
  LMinS, LMaxS: string;
  LMinMaj, LMinMin, LMinPat: Integer;
  LMaxMaj, LMaxMin, LMaxPat: Integer;
  LHasMin, LHasMax: Boolean;
begin
  LMinS := Trim(AMinHost);
  LMaxS := Trim(AMaxHost);
  LHasMin := LMinS <> '';
  LHasMax := LMaxS <> '';
  if LHasMin and (not TryParseStrictSemVer(LMinS, LMinMaj, LMinMin, LMinPat)) then
    Exit(False);
  if LHasMax and (not TryParseStrictSemVer(LMaxS, LMaxMaj, LMaxMin, LMaxPat)) then
    Exit(False);
  if LHasMin and LHasMax then
    if CompareSemVerTriples(LMinMaj, LMinMin, LMinPat, LMaxMaj, LMaxMin, LMaxPat) > 0 then
      Exit(False);
  Result := True;
end;

function IsHostVersionCompatible(const AHostVersion, AMinHost, AMaxHost: string): Boolean;
var
  LMinS, LMaxS: string;
  LHMaj, LHMin, LHPat: Integer;
  LMinMaj, LMinMin, LMinPat: Integer;
  LMaxMaj, LMaxMin, LMaxPat: Integer;
begin
  if not IsHostVersionRangeValid(AMinHost, AMaxHost) then
    Exit(False);
  LMinS := Trim(AMinHost);
  LMaxS := Trim(AMaxHost);
  if (LMinS = '') and (LMaxS = '') then
    Exit(True);
  if not TryParseStrictSemVer(AHostVersion, LHMaj, LHMin, LHPat) then
    Exit(False);
  if LMinS <> '' then
  begin
    TryParseStrictSemVer(LMinS, LMinMaj, LMinMin, LMinPat);
    if CompareSemVerTriples(LHMaj, LHMin, LHPat, LMinMaj, LMinMin, LMinPat) < 0 then
      Exit(False);
  end;
  if LMaxS <> '' then
  begin
    TryParseStrictSemVer(LMaxS, LMaxMaj, LMaxMin, LMaxPat);
    if CompareSemVerTriples(LHMaj, LHMin, LHPat, LMaxMaj, LMaxMin, LMaxPat) > 0 then
      Exit(False);
  end;
  Result := True;
end;

function FormatPluginHumanEdition(AIssuedUtc: TDateTime; AGeneration: Int64): string;
var
  LDate: string;
begin
  if AIssuedUtc <= 0 then
  begin
    if AGeneration > 0 then
      Exit(Format('第 %d 代', [AGeneration]));
    Exit('未签名');
  end;
  LDate := FormatDateTime('yyyy-mm-dd', AIssuedUtc);
  if AGeneration > 1 then
    Result := Format('%s 版 · #%d', [LDate, AGeneration])
  else
    Result := LDate + ' 版';
end;

function FormatPluginHumanEdition(const AIssuedIso: string; AGeneration: Int64): string;
var
  LDt: TDateTime;
begin
  LDt := 0;
  if Trim(AIssuedIso) <> '' then
  try
    LDt := ISO8601ToDate(Trim(AIssuedIso), True);
  except
    LDt := 0;
  end;
  Result := FormatPluginHumanEdition(LDt, AGeneration);
end;

function IsPortableFlagActive(const AExeDir: string): Boolean;
var
  LDir: string;
begin
  LDir := Trim(AExeDir);
  if LDir = '' then
    LDir := ExtractFileDir(ParamStr(0));
  Result := (LDir <> '') and TFile.Exists(TPath.Combine(LDir, 'portable.flag'));
end;

end.

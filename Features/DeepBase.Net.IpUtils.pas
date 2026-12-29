unit DeepBase.Net.IpUtils;

{*******************************************************************************
  DeepBase.Net.IpUtils - Pure RTL IP/CIDR/URL/Service/Header Helpers
  Zero Indy dependency; consumed by DeepBase.Net facade and DeepBase.Sync.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.RegularExpressions,
  System.NetEncoding,
  System.Net.URLClient;

function ParseIPv4Octets(const AAddress: string; out A0, A1, A2, A3: Byte): Boolean;
function IPv4OctetsToCardinal(A0, A1, A2, A3: Byte): Cardinal;
function CardinalToIPv4String(AValue: Cardinal): string;
function IsPrivateIPv4Octets(A0, A1: Byte): Boolean;
function IsValidIPv4Addr(const AAddress: string): Boolean;
function IsValidIPv6Addr(const AAddress: string): Boolean;
function IsValidHostNameStr(const AHostname: string): Boolean;
function IsLinkLocalIPStr(const AAddress: string): Boolean;
function IsReservedIPv4Str(const AAddress: string): Boolean;
function CompareIPv4Str(const A, B: string): Integer;
function SortIPv4StrList(const AAddresses: TArray<string>): TArray<string>;
function GetWellKnownServiceName(APort: Integer): string;
function GetWellKnownServicePort(const AServiceName: string): Integer;
function IsValidHttpHeaderPair(const AName, AValue: string): Boolean;
function IsUnsafeResolvedAddr(const AAddress: string;
  AAllowPrivateNet, AAllowLocalHost: Boolean): Boolean;
function BuildQueryUrl(const ABase: string;
  const AParams: array of TPair<string, string>): string;
function ParseUrlParts(const AUrl: string; out AScheme, AHost, APath: string;
  out APort: Integer): Boolean;
function JoinRelativeUrl(const ABase, ARelative: string): string;
function ResolveHttpRedirectUrl(const ABaseUrl, ALocation: string): string;

implementation

function ParseIPv4Octets(const AAddress: string; out A0, A1, A2, A3: Byte): Boolean;
var
  LParts: TArray<string>;
  LValues: array[0..3] of Integer;
  I: Integer;
begin
  A0 := 0; A1 := 0; A2 := 0; A3 := 0;
  LParts := AAddress.Split(['.']);
  if Length(LParts) <> 4 then Exit(False);
  for I := 0 to 3 do
  begin
    if not TryStrToInt(LParts[I], LValues[I]) then Exit(False);
    if (LValues[I] < 0) or (LValues[I] > 255) then Exit(False);
  end;
  A0 := LValues[0]; A1 := LValues[1]; A2 := LValues[2]; A3 := LValues[3];
  Result := True;
end;

function IPv4OctetsToCardinal(A0, A1, A2, A3: Byte): Cardinal;
begin
  Result := (Cardinal(A0) shl 24) or (Cardinal(A1) shl 16) or
            (Cardinal(A2) shl 8) or Cardinal(A3);
end;

function CardinalToIPv4String(AValue: Cardinal): string;
begin
  Result := Format('%d.%d.%d.%d', [
    (AValue shr 24) and $FF, (AValue shr 16) and $FF,
    (AValue shr 8) and $FF, AValue and $FF]);
end;

function IsPrivateIPv4Octets(A0, A1: Byte): Boolean;
begin
  Result := (A0 = 10) or
            ((A0 = 172) and (A1 >= 16) and (A1 <= 31)) or
            ((A0 = 192) and (A1 = 168));
end;

function IsValidIPv4Addr(const AAddress: string): Boolean;
var
  B0, B1, B2, B3: Byte;
begin
  Result := ParseIPv4Octets(AAddress, B0, B1, B2, B3);
end;

function IsValidIPv6Addr(const AAddress: string): Boolean;
begin
  Result := TRegEx.IsMatch(AAddress,
    '^([0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}$|' +
    '^([0-9a-fA-F]{1,4}:){1,7}:$|' +
    '^([0-9a-fA-F]{1,4}:){1,6}:[0-9a-fA-F]{1,4}$|' +
    '^::([0-9a-fA-F]{1,4}:){0,5}[0-9a-fA-F]{1,4}$|' +
    '^::$');
end;

function IsValidHostNameStr(const AHostname: string): Boolean;
begin
  if (Length(AHostname) = 0) or (Length(AHostname) > 253) then Exit(False);
  Result := TRegEx.IsMatch(AHostname,
    '^(?=.{1,253}$)(?!-)[a-zA-Z0-9-]{1,63}(?<!-)(\.[a-zA-Z0-9-]{1,63})*$');
end;

function IsLinkLocalIPStr(const AAddress: string): Boolean;
var
  B0, B1, B2, B3: Byte;
  LLower: string;
begin
  if ParseIPv4Octets(AAddress, B0, B1, B2, B3) then
    Exit((B0 = 169) and (B1 = 254));
  LLower := LowerCase(Trim(AAddress));
  Result := LLower.StartsWith('fe8') or LLower.StartsWith('fe9') or
            LLower.StartsWith('fea') or LLower.StartsWith('feb');
end;

function IsReservedIPv4Str(const AAddress: string): Boolean;
var
  B0, B1, B2, B3: Byte;
begin
  if not ParseIPv4Octets(AAddress, B0, B1, B2, B3) then Exit(False);
  if B0 = 0 then Exit(True);
  if (B0 = 100) and (B1 >= 64) and (B1 <= 127) then Exit(True);
  if (B0 = 169) and (B1 = 254) then Exit(True);
  if (B0 = 192) and (B1 = 0) and ((B2 = 0) or (B2 = 2)) then Exit(True);
  if (B0 = 198) and (B1 = 51) and (B2 = 100) then Exit(True);
  if (B0 = 203) and (B1 = 0) and (B2 = 113) then Exit(True);
  if B0 >= 240 then Exit(True);
  Result := False;
end;

function CompareIPv4Str(const A, B: string): Integer;
var
  A0, A1, A2, A3, B0, B1, B2, B3: Byte;
  LA, LB: Cardinal;
begin
  if not ParseIPv4Octets(A, A0, A1, A2, A3) then
    raise EArgumentException.CreateFmt('Invalid IPv4 address: %s', [A]);
  if not ParseIPv4Octets(B, B0, B1, B2, B3) then
    raise EArgumentException.CreateFmt('Invalid IPv4 address: %s', [B]);
  LA := IPv4OctetsToCardinal(A0, A1, A2, A3);
  LB := IPv4OctetsToCardinal(B0, B1, B2, B3);
  if LA < LB then Result := -1
  else if LA > LB then Result := 1
  else Result := 0;
end;

function SortIPv4StrList(const AAddresses: TArray<string>): TArray<string>;
begin
  Result := Copy(AAddresses);
  TArray.Sort<string>(Result, TComparer<string>.Construct(
    function(const A, B: string): Integer
    begin
      Result := CompareIPv4Str(A, B);
    end));
end;

function GetWellKnownServiceName(APort: Integer): string;
begin
  case APort of
    20: Result := 'FTP Data'; 21: Result := 'FTP'; 22: Result := 'SSH';
    23: Result := 'Telnet'; 25: Result := 'SMTP'; 53: Result := 'DNS';
    67: Result := 'DHCP Server'; 68: Result := 'DHCP Client'; 69: Result := 'TFTP';
    80: Result := 'HTTP'; 110: Result := 'POP3'; 119: Result := 'NNTP';
    123: Result := 'NTP'; 135: Result := 'RPC';
    137: Result := 'NetBIOS Name'; 138: Result := 'NetBIOS Datagram';
    139: Result := 'NetBIOS Session'; 143: Result := 'IMAP';
    161: Result := 'SNMP'; 162: Result := 'SNMP Trap'; 389: Result := 'LDAP';
    443: Result := 'HTTPS'; 445: Result := 'SMB'; 465: Result := 'SMTPS';
    514: Result := 'Syslog'; 587: Result := 'SMTP Submission'; 636: Result := 'LDAPS';
    993: Result := 'IMAPS'; 995: Result := 'POP3S'; 1433: Result := 'MS SQL';
    1521: Result := 'Oracle'; 3306: Result := 'MySQL'; 3389: Result := 'RDP';
    5432: Result := 'PostgreSQL'; 5900: Result := 'VNC'; 6379: Result := 'Redis';
    8080: Result := 'HTTP Proxy'; 8443: Result := 'HTTPS Alt'; 27017: Result := 'MongoDB';
  else
    Result := '';
  end;
end;

function GetWellKnownServicePort(const AServiceName: string): Integer;
var
  LName: string;
begin
  LName := LowerCase(AServiceName);
  if LName = 'ftp' then Result := 21
  else if LName = 'ssh' then Result := 22
  else if LName = 'telnet' then Result := 23
  else if LName = 'smtp' then Result := 25
  else if LName = 'dns' then Result := 53
  else if LName = 'http' then Result := 80
  else if LName = 'pop3' then Result := 110
  else if LName = 'imap' then Result := 143
  else if LName = 'https' then Result := 443
  else if LName = 'smtps' then Result := 465
  else if LName = 'imaps' then Result := 993
  else if LName = 'pop3s' then Result := 995
  else if LName = 'mssql' then Result := 1433
  else if LName = 'mysql' then Result := 3306
  else if LName = 'rdp' then Result := 3389
  else if LName = 'postgresql' then Result := 5432
  else if LName = 'redis' then Result := 6379
  else if LName = 'mongodb' then Result := 27017
  else Result := 0;
end;

function IsValidHttpHeaderPair(const AName, AValue: string): Boolean;
var
  C: Char;
begin
  if AName.IsEmpty or (Length(AName) > 255) then Exit(False);
  for C in AName do
    if (Ord(C) < 33) or (Ord(C) > 126) or
       CharInSet(C, ['(', ')', '<', '>', '@', ',', ';', ':', '\', '"', '/', '[', ']', '?', '=', '{', '}', ' ', #9]) then
      Exit(False);
  if Length(AValue) > 8192 then Exit(False);
  for C in AValue do
    if ((Ord(C) < 32) and (C <> #9)) or (Ord(C) = 127) then Exit(False);
  if AValue.Contains(#13) or AValue.Contains(#10) then Exit(False);
  Result := True;
end;

function IsUnsafeResolvedAddr(const AAddress: string;
  AAllowPrivateNet, AAllowLocalHost: Boolean): Boolean;
var
  LAddress: string;
  LZoneIndex: Integer;
  B0, B1, B2, B3: Byte;
begin
  LAddress := LowerCase(Trim(AAddress));
  if LAddress = '' then Exit(True);
  if (Length(LAddress) > 2) and LAddress.StartsWith('[') and LAddress.EndsWith(']') then
    LAddress := Copy(LAddress, 2, Length(LAddress) - 2);
  LZoneIndex := Pos('%', LAddress);
  if LZoneIndex > 0 then LAddress := Copy(LAddress, 1, LZoneIndex - 1);
  if (not AAllowPrivateNet) then
  begin
    if (ParseIPv4Octets(LAddress, B0, B1, B2, B3) and IsPrivateIPv4Octets(B0, B1)) or
       IsLinkLocalIPStr(LAddress) then
      Exit(True);
    if IsValidIPv6Addr(LAddress) and (LAddress.StartsWith('fc') or LAddress.StartsWith('fd')) then
      Exit(True);
  end;
  if (not AAllowLocalHost) and
     ((ParseIPv4Octets(LAddress, B0, B1, B2, B3) and (B0 = 127)) or
      SameText(LAddress, '::1') or SameText(LAddress, '0:0:0:0:0:0:0:1')) then
    Exit(True);
  Result := SameText(LAddress, '169.254.169.254');
end;

function BuildQueryUrl(const ABase: string;
  const AParams: array of TPair<string, string>): string;
var
  LPair: TPair<string, string>;
  LQuery: string;
begin
  Result := ABase;
  LQuery := '';
  for LPair in AParams do
  begin
    if LQuery <> '' then LQuery := LQuery + '&';
    LQuery := LQuery + TNetEncoding.URL.Encode(LPair.Key) + '=' + TNetEncoding.URL.Encode(LPair.Value);
  end;
  if LQuery <> '' then
    if Pos('?', Result) > 0 then Result := Result + '&' + LQuery
    else Result := Result + '?' + LQuery;
end;

function ParseUrlParts(const AUrl: string; out AScheme, AHost, APath: string;
  out APort: Integer): Boolean;
var
  LUri: TURI;
begin
  try
    LUri := TURI.Create(AUrl);
    AScheme := LUri.Scheme;
    AHost := LUri.Host;
    APath := LUri.Path;
    APort := LUri.Port;
    if APort = 0 then
      if AScheme = 'https' then APort := 443 else APort := 80;
    Result := True;
  except
    Result := False;
  end;
end;

function JoinRelativeUrl(const ABase, ARelative: string): string;
begin
  if ARelative.StartsWith('http://') or ARelative.StartsWith('https://') then Exit(ARelative);
  if ARelative.StartsWith('/') then
  begin
    if ABase.EndsWith('/') then Result := ABase + ARelative.Substring(1)
    else Result := ABase + ARelative;
  end
  else
  begin
    if ABase.EndsWith('/') then Result := ABase + ARelative
    else Result := ABase + '/' + ARelative;
  end;
end;

function ResolveHttpRedirectUrl(const ABaseUrl, ALocation: string): string;
var
  LUri: TURI;
  LBase, LPath, LDir: string;
  LSlash: Integer;
begin
  if ALocation.StartsWith('http://') or ALocation.StartsWith('https://') or
     (Pos('://', ALocation) > 1) then
    Exit(ALocation);
  LUri := TURI.Create(ABaseUrl);
  LBase := LUri.Scheme + '://' + LUri.Host;
  if (LUri.Port <> 0) and
     not (((LUri.Scheme = 'http') and (LUri.Port = 80)) or
          ((LUri.Scheme = 'https') and (LUri.Port = 443))) then
    LBase := LBase + ':' + LUri.Port.ToString;
  if ALocation.StartsWith('/') then Exit(LBase + ALocation);
  if ALocation.StartsWith('?') then Exit(LBase + LUri.Path + ALocation);
  LPath := LUri.Path;
  LSlash := LPath.LastIndexOf('/');
  if LSlash < 0 then LDir := '/' else LDir := LPath.Substring(0, LSlash + 1);
  Result := LBase + LDir + ALocation;
end;

end.

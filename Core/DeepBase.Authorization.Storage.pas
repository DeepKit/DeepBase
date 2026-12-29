unit DeepBase.Authorization.Storage;

{*******************************************************************************
  DeepBase.Authorization.Storage
  Shared pure helpers for TAuthorizationManager:
  - Constant-time case-sensitive UTF-8 token comparison (C-SEC-05)
  - Audit action enum-ordinal string mapping
  - Wildcard permission matching and effective-permission traversal
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Generics.Collections;

const
  AUTH_ACTION_NAMES: array[0..15] of string = (
    'LOGIN', 'LOGOUT', 'LOGIN_FAILED',
    'PERMISSION_GRANTED', 'PERMISSION_DENIED', 'PERMISSION_REVOKED',
    'ROLE_ASSIGNED', 'ROLE_REVOKED',
    'USER_CREATED', 'USER_UPDATED', 'USER_DELETED',
    'ROLE_CREATED', 'ROLE_UPDATED', 'ROLE_DELETED',
    'RESOURCE_ACCESSED', 'RESOURCE_MODIFIED'
  );

type
  TAuthRoleSnapshot = record
    Name: string;
    ParentRole: string;
    IsActive: Boolean;
    Permissions: TArray<string>;
  end;

function ConstantTimeTokenEquals(const AExpected, AActual: string): Boolean;
function AuthActionOrdinalToName(AOrdinal: Integer): string;
function AuthActionNameToOrdinal(const AActionStr: string): Integer;
function MatchesGrantedPermission(const AGranted, ARequested: string): Boolean;
function ResolveEffectivePermissionSet(const AUserRoles: TArray<string>;
  const ARoles: TArray<TAuthRoleSnapshot>): TArray<string>;

implementation

function ConstantTimeTokenEquals(const AExpected, AActual: string): Boolean;
var
  LExpBytes, LActBytes: TBytes;
  LMaxLen, I: Integer;
  LDiff: Byte;
  LB1, LB2: Byte;
begin
  if (AExpected = '') or (AActual = '') then
    Exit(False);

  LExpBytes := TEncoding.UTF8.GetBytes(AExpected);
  LActBytes := TEncoding.UTF8.GetBytes(AActual);
  if (Length(LExpBytes) = 0) or (Length(LActBytes) = 0) then
    Exit(False);

  LMaxLen := Length(LExpBytes);
  if Length(LActBytes) > LMaxLen then
    LMaxLen := Length(LActBytes);

  LDiff := Byte(Ord(Length(LExpBytes) <> Length(LActBytes)));
  for I := 0 to LMaxLen - 1 do
  begin
    if I < Length(LExpBytes) then LB1 := LExpBytes[I] else LB1 := 0;
    if I < Length(LActBytes) then LB2 := LActBytes[I] else LB2 := 0;
    LDiff := LDiff or (LB1 xor LB2);
  end;

  FillChar(LExpBytes[0], Length(LExpBytes), 0);
  FillChar(LActBytes[0], Length(LActBytes), 0);
  Result := LDiff = 0;
end;

function AuthActionOrdinalToName(AOrdinal: Integer): string;
begin
  if (AOrdinal >= Low(AUTH_ACTION_NAMES)) and (AOrdinal <= High(AUTH_ACTION_NAMES)) then
    Result := AUTH_ACTION_NAMES[AOrdinal]
  else
    Result := AUTH_ACTION_NAMES[14];
end;

function AuthActionNameToOrdinal(const AActionStr: string): Integer;
var
  I: Integer;
begin
  for I := Low(AUTH_ACTION_NAMES) to High(AUTH_ACTION_NAMES) do
    if AActionStr = AUTH_ACTION_NAMES[I] then
      Exit(I);
  Result := 14; // aaResourceAccessed
end;

function MatchesGrantedPermission(const AGranted, ARequested: string): Boolean;
var
  LPrefix: string;
begin
  if SameText(AGranted, ARequested) or (AGranted = '*') then
    Exit(True);

  if (Length(AGranted) > 2) and (Copy(AGranted, Length(AGranted) - 1, 2) = '.*') then
  begin
    LPrefix := Copy(AGranted, 1, Length(AGranted) - 2);
    Exit(SameText(Copy(ARequested, 1, Length(LPrefix) + 1), LPrefix + '.'));
  end;

  Result := False;
end;

function ResolveEffectivePermissionSet(const AUserRoles: TArray<string>;
  const ARoles: TArray<TAuthRoleSnapshot>): TArray<string>;
var
  LMap: TDictionary<string, TAuthRoleSnapshot>;
  LVisited: TDictionary<string, Boolean>;
  LSeen: TDictionary<string, Boolean>;
  LR: TAuthRoleSnapshot;
  LRoleName: string;

  procedure VisitRole(const AName: string);
  var
    LSnap: TAuthRoleSnapshot;
    LPerm: string;
  begin
    if (AName = '') or LVisited.ContainsKey(AName) then
      Exit;
    LVisited.Add(AName, True);
    if (not LMap.TryGetValue(AName, LSnap)) or (not LSnap.IsActive) then
      Exit;
    for LPerm in LSnap.Permissions do
      LSeen.AddOrSetValue(LPerm, True);
    if LSnap.ParentRole <> '' then
      VisitRole(LSnap.ParentRole);
  end;

begin
  SetLength(Result, 0);
  if (Length(AUserRoles) = 0) or (Length(ARoles) = 0) then
    Exit;

  LMap := TDictionary<string, TAuthRoleSnapshot>.Create;
  LVisited := TDictionary<string, Boolean>.Create;
  LSeen := TDictionary<string, Boolean>.Create;
  try
    for LR in ARoles do
      LMap.AddOrSetValue(LR.Name, LR);
    for LRoleName in AUserRoles do
      VisitRole(LRoleName);
    Result := LSeen.Keys.ToArray;
  finally
    LSeen.Free;
    LVisited.Free;
    LMap.Free;
  end;
end;

end.

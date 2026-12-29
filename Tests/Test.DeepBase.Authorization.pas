{ ============================================================================
  Test.DeepBase.Authorization - Authorization Module Unit Tests
  ============================================================================ }

unit Test.DeepBase.Authorization;

{$WARN SYMBOL_DEPRECATED OFF}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  FireDAC.Comp.Client,
  DeepBase.Authorization;

type
  [TestFixture]
  TAuthorizationTests = class
  private
    FAuthManager: TAuthorizationManager;
    // BUG EXP-P1-006 FIX: SetCurrentUser is deprecated and now raises. Tests
    // use this helper which stores a known test token on the user and then
    // calls SetCurrentUserWithToken — exercising the verified path.
    procedure LoginTestUser(const AUsername: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    // User Management Tests
    [Test]
    procedure Test_CreateUser_Success;
    [Test]
    procedure Test_CreateUser_Duplicate_Fails;
    [Test]
    procedure Test_GetUser_Exists;
    [Test]
    procedure Test_GetUser_NotExists_ReturnsNil;
    [Test]
    procedure Test_DeleteUser_Success;
    [Test]
    procedure Test_DeleteUser_NotExists_Raises;
    
    // Role Management Tests
    [Test]
    procedure Test_CreateRole_Success;
    [Test]
    procedure Test_CreateRole_Duplicate_Fails;
    [Test]
    procedure Test_DeleteRole_Success;
    
    // Permission Tests
    [Test]
    procedure Test_GrantPermission_Success;
    [Test]
    procedure Test_RevokePermission_Success;
    [Test]
    procedure Test_HasPermission_Direct;
    [Test]
    procedure Test_HasPermission_NoPermission;
    
    // Role Assignment Tests
    [Test]
    procedure Test_AssignRole_Success;
    [Test]
    procedure Test_RemoveRole_Success;
    [Test]
    procedure Test_UserHasRole;
    
    // Permission Inheritance Tests
    [Test]
    procedure Test_HasPermission_FromRole;
    [Test]
    procedure Test_HasPermission_FromParentRole;
    [Test]
    procedure Test_HasAnyPermission;
    [Test]
    procedure Test_HasAllPermissions;
    
    // Current User Context Tests
    [Test]
    procedure Test_SetCurrentUser_Success;
    [Test]
    procedure Test_CurrentUserCan_HasPermission;
    [Test]
    procedure Test_CurrentUserCan_NoPermission;
    [Test]
    procedure Test_RequirePermission_Success;
    [Test]
    procedure Test_RequirePermission_Denied;
    
    // Audit Tests
    [Test]
    procedure Test_AuditLog_UserCreated;
    [Test]
    procedure Test_AuditLog_PermissionDenied;
    [Test]
    procedure Test_GetAuditLog;
    [Test]
    procedure Test_StorageInjection_BasicFlow;
    [Test]
    procedure Test_SetCurrentUserWithToken_CaseSensitiveAndConstantTime;
  end;

  { CR-014 / PG01: PostgreSQL 事务删除联机验证。
    只自建自删：测试数据落在独立 schema（deepbase_cr014_test），
    不读写 public 下的既有 auth_* 对象，更不删除既有角色/用户。 }
  [TestFixture]
  [Category('PostgreSQL')]
  TTestAuthorizationPG = class
  private
    FConnection: TFDConnection;
    FStorage: IAuthorizationStorage;
    FAvailable: Boolean;
    FUnavailableReason: string;
    FSchema: string;
    procedure CheckAvailableOrSkip;
    function ScalarCount(const SQL, ParamName, ParamValue: string): Integer;
    function UserExists(const Username: string): Boolean;
    function RoleExists(const RoleName: string): Boolean;
    function AssignmentCount(const Username, RoleName: string): Integer;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Test_PG_DeleteRole_RemovesAssignmentsInTransaction;
    [Test]
    procedure Test_PG_DeleteUser_RemovesAssignmentsInTransaction;
  end;

implementation

uses
  FireDAC.Phys.PG,
  FireDAC.Phys.PGDef,
  FireDAC.Stan.Param,
  DeepBase.Persistence.Authorization.FireDAC;

type
  TInMemoryAuthorizationStorage = class(TInterfacedObject, IAuthorizationStorage)
  private
    FRoles: TDictionary<string, TAuthorizationRoleData>;
    FUsers: TDictionary<string, TAuthorizationUserData>;
    FRolePermissions: TList<TAuthorizationRolePermissionData>;
    FUserRoles: TList<TAuthorizationUserRoleData>;
    FAudit: TList<TAuthorizationAuditData>;
    FNextRoleId: Integer;
    FNextUserId: Integer;
    FNextAuditId: Int64;
    function TryFindRoleNameById(RoleId: Integer; out RoleName: string): Boolean;
    function TryFindUserNameById(UserId: Integer; out Username: string): Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure EnsureTablesExist;
    function ReadRoles: TArray<TAuthorizationRoleData>;
    function ReadRolePermissions: TArray<TAuthorizationRolePermissionData>;
    function ReadUsers: TArray<TAuthorizationUserData>;
    function ReadUserRoles: TArray<TAuthorizationUserRoleData>;
    function InsertUser(const Data: TAuthorizationUserData): Integer;
    procedure UpdateUser(const Data: TAuthorizationUserData);
    procedure DeleteUser(const Username: string);
    function InsertRole(const Data: TAuthorizationRoleData): Integer;
    procedure UpdateRole(const Data: TAuthorizationRoleData);
    procedure ReplaceRolePermissions(RoleId: Integer; const Permissions: TArray<string>);
    procedure DeleteRole(const RoleName: string);
    procedure AssignUserRole(UserId, RoleId: Integer);
    procedure RemoveUserRole(UserId, RoleId: Integer);
    procedure InsertAudit(const Username, ActionName, Resource, Details: string;
      Success: Boolean);
    function ReadAudit(const Username: string; StartDate, EndDate: TDateTime;
      MaxEntries: Integer): TArray<TAuthorizationAuditData>;
    procedure ClearAuditBefore(const CutoffDate: TDateTime);
  end;

constructor TInMemoryAuthorizationStorage.Create;
begin
  inherited Create;
  FRoles := TDictionary<string, TAuthorizationRoleData>.Create;
  FUsers := TDictionary<string, TAuthorizationUserData>.Create;
  FRolePermissions := TList<TAuthorizationRolePermissionData>.Create;
  FUserRoles := TList<TAuthorizationUserRoleData>.Create;
  FAudit := TList<TAuthorizationAuditData>.Create;
  FNextRoleId := 1;
  FNextUserId := 1;
  FNextAuditId := 1;
end;

destructor TInMemoryAuthorizationStorage.Destroy;
begin
  FAudit.Free;
  FUserRoles.Free;
  FRolePermissions.Free;
  FUsers.Free;
  FRoles.Free;
  inherited;
end;

procedure TInMemoryAuthorizationStorage.EnsureTablesExist;
begin
  // no-op for in-memory storage
end;

function TInMemoryAuthorizationStorage.ReadRoles: TArray<TAuthorizationRoleData>;
var
  Data: TAuthorizationRoleData;
begin
  SetLength(Result, 0);
  for Data in FRoles.Values do
    if Data.IsActive then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Data;
    end;
end;

function TInMemoryAuthorizationStorage.ReadRolePermissions: TArray<TAuthorizationRolePermissionData>;
begin
  Result := FRolePermissions.ToArray;
end;

function TInMemoryAuthorizationStorage.ReadUsers: TArray<TAuthorizationUserData>;
var
  Data: TAuthorizationUserData;
begin
  SetLength(Result, 0);
  for Data in FUsers.Values do
    if Data.IsActive then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Data;
    end;
end;

function TInMemoryAuthorizationStorage.ReadUserRoles: TArray<TAuthorizationUserRoleData>;
begin
  Result := FUserRoles.ToArray;
end;

function TInMemoryAuthorizationStorage.InsertUser(const Data: TAuthorizationUserData): Integer;
var
  Stored: TAuthorizationUserData;
begin
  Stored := Data;
  Stored.Id := FNextUserId;
  Inc(FNextUserId);
  if Stored.CreatedAt = 0 then
    Stored.CreatedAt := Now;
  Stored.UpdatedAt := Now;
  FUsers.AddOrSetValue(Stored.Username, Stored);
  Result := Stored.Id;
end;

procedure TInMemoryAuthorizationStorage.UpdateUser(const Data: TAuthorizationUserData);
begin
  FUsers.AddOrSetValue(Data.Username, Data);
end;

procedure TInMemoryAuthorizationStorage.DeleteUser(const Username: string);
var
  I: Integer;
begin
  FUsers.Remove(Username);
  for I := FUserRoles.Count - 1 downto 0 do
    if SameText(FUserRoles[I].Username, Username) then
      FUserRoles.Delete(I);
end;

function TInMemoryAuthorizationStorage.InsertRole(const Data: TAuthorizationRoleData): Integer;
var
  Stored: TAuthorizationRoleData;
begin
  Stored := Data;
  Stored.Id := FNextRoleId;
  Inc(FNextRoleId);
  if Stored.CreatedAt = 0 then
    Stored.CreatedAt := Now;
  Stored.UpdatedAt := Now;
  FRoles.AddOrSetValue(Stored.Name, Stored);
  Result := Stored.Id;
end;

procedure TInMemoryAuthorizationStorage.UpdateRole(const Data: TAuthorizationRoleData);
begin
  FRoles.AddOrSetValue(Data.Name, Data);
end;

function TInMemoryAuthorizationStorage.TryFindRoleNameById(RoleId: Integer;
  out RoleName: string): Boolean;
var
  Pair: TPair<string, TAuthorizationRoleData>;
begin
  for Pair in FRoles do
    if Pair.Value.Id = RoleId then
    begin
      RoleName := Pair.Key;
      Exit(True);
    end;
  RoleName := '';
  Result := False;
end;

function TInMemoryAuthorizationStorage.TryFindUserNameById(UserId: Integer;
  out Username: string): Boolean;
var
  Pair: TPair<string, TAuthorizationUserData>;
begin
  for Pair in FUsers do
    if Pair.Value.Id = UserId then
    begin
      Username := Pair.Key;
      Exit(True);
    end;
  Username := '';
  Result := False;
end;

procedure TInMemoryAuthorizationStorage.ReplaceRolePermissions(RoleId: Integer;
  const Permissions: TArray<string>);
var
  RoleName: string;
  I: Integer;
  Item: TAuthorizationRolePermissionData;
  Permission: string;
begin
  if not TryFindRoleNameById(RoleId, RoleName) then
    Exit;

  for I := FRolePermissions.Count - 1 downto 0 do
    if SameText(FRolePermissions[I].RoleName, RoleName) then
      FRolePermissions.Delete(I);

  for Permission in Permissions do
  begin
    Item.RoleName := RoleName;
    Item.Permission := Permission;
    FRolePermissions.Add(Item);
  end;
end;

procedure TInMemoryAuthorizationStorage.DeleteRole(const RoleName: string);
var
  I: Integer;
begin
  FRoles.Remove(RoleName);

  for I := FRolePermissions.Count - 1 downto 0 do
    if SameText(FRolePermissions[I].RoleName, RoleName) then
      FRolePermissions.Delete(I);

  for I := FUserRoles.Count - 1 downto 0 do
    if SameText(FUserRoles[I].RoleName, RoleName) then
      FUserRoles.Delete(I);
end;

procedure TInMemoryAuthorizationStorage.AssignUserRole(UserId, RoleId: Integer);
var
  Username: string;
  RoleName: string;
  I: Integer;
  Item: TAuthorizationUserRoleData;
begin
  if not TryFindUserNameById(UserId, Username) then
    Exit;
  if not TryFindRoleNameById(RoleId, RoleName) then
    Exit;

  for I := 0 to FUserRoles.Count - 1 do
    if SameText(FUserRoles[I].Username, Username) and
       SameText(FUserRoles[I].RoleName, RoleName) then
      Exit;

  Item.Username := Username;
  Item.RoleName := RoleName;
  FUserRoles.Add(Item);
end;

procedure TInMemoryAuthorizationStorage.RemoveUserRole(UserId, RoleId: Integer);
var
  Username: string;
  RoleName: string;
  I: Integer;
begin
  if not TryFindUserNameById(UserId, Username) then
    Exit;
  if not TryFindRoleNameById(RoleId, RoleName) then
    Exit;

  for I := FUserRoles.Count - 1 downto 0 do
    if SameText(FUserRoles[I].Username, Username) and
       SameText(FUserRoles[I].RoleName, RoleName) then
      FUserRoles.Delete(I);
end;

procedure TInMemoryAuthorizationStorage.InsertAudit(const Username, ActionName,
  Resource, Details: string; Success: Boolean);
var
  Item: TAuthorizationAuditData;
begin
  Item.Id := FNextAuditId;
  Inc(FNextAuditId);
  Item.Timestamp := Now;
  Item.Username := Username;
  Item.Action := ActionName;
  Item.Resource := Resource;
  Item.Details := Details;
  Item.IPAddress := '';
  Item.Success := Success;
  FAudit.Add(Item);
end;

function TInMemoryAuthorizationStorage.ReadAudit(const Username: string;
  StartDate, EndDate: TDateTime; MaxEntries: Integer): TArray<TAuthorizationAuditData>;
var
  I: Integer;
  Item: TAuthorizationAuditData;
begin
  SetLength(Result, 0);
  for I := FAudit.Count - 1 downto 0 do
  begin
    Item := FAudit[I];
    if (Username <> '') and (not SameText(Item.Username, Username)) then
      Continue;
    if (StartDate > 0) and (Item.Timestamp < StartDate) then
      Continue;
    if (EndDate > 0) and (Item.Timestamp > EndDate) then
      Continue;

    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Item;
    if (MaxEntries > 0) and (Length(Result) >= MaxEntries) then
      Break;
  end;
end;

procedure TInMemoryAuthorizationStorage.ClearAuditBefore(const CutoffDate: TDateTime);
var
  I: Integer;
begin
  for I := FAudit.Count - 1 downto 0 do
    if FAudit[I].Timestamp < CutoffDate then
      FAudit.Delete(I);
end;

{ TAuthorizationTests }

procedure TAuthorizationTests.Setup;
var
  Storage: IAuthorizationStorage;
begin
  Storage := TInMemoryAuthorizationStorage.Create;
  FAuthManager := TAuthorizationManager.Create(Storage);
end;

procedure TAuthorizationTests.TearDown;
begin
  FAuthManager.Free;
end;

// ============================================================================
// User Management Tests
// ============================================================================

procedure TAuthorizationTests.Test_CreateUser_Success;
var
  User: TUser;
begin
  User := FAuthManager.CreateUser('testuser', 'Test User');
  
  Assert.IsNotNull(User);
  Assert.AreEqual('testuser', User.Username);
  Assert.AreEqual('Test User', User.DisplayName);
  Assert.IsTrue(User.Id > 0);
  Assert.IsTrue(User.IsActive);
end;

procedure TAuthorizationTests.Test_CreateUser_Duplicate_Fails;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  
  Assert.WillRaise(
    procedure
    begin
      FAuthManager.CreateUser('testuser', 'Another User');
    end,
    EAuthorizationException
  );
end;

procedure TAuthorizationTests.Test_GetUser_Exists;
var
  User: TUser;
begin
  FAuthManager.CreateUser('testuser', 'Test User');

  User := FAuthManager.GetUser('testuser');
  try
    Assert.IsNotNull(User);
    Assert.AreEqual('testuser', User.Username);
  finally
    User.Free;
  end;
end;

procedure TAuthorizationTests.Test_GetUser_NotExists_ReturnsNil;
var
  User: TUser;
begin
  User := FAuthManager.GetUser('nonexistent');
  
  Assert.IsNull(User);
end;

procedure TAuthorizationTests.Test_DeleteUser_Success;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  
  FAuthManager.DeleteUser('testuser');
  
  Assert.IsFalse(FAuthManager.UserExists('testuser'));
end;

procedure TAuthorizationTests.Test_DeleteUser_NotExists_Raises;
begin
  Assert.WillRaise(
    procedure
    begin
      FAuthManager.DeleteUser('nonexistent');
    end,
    EUserNotFoundException
  );
end;

// ============================================================================
// Role Management Tests
// ============================================================================

procedure TAuthorizationTests.Test_CreateRole_Success;
var
  Role: TRole;
begin
  Role := FAuthManager.CreateRole('admin', 'Administrator');
  
  Assert.IsNotNull(Role);
  Assert.AreEqual('admin', Role.Name);
  Assert.AreEqual('Administrator', Role.DisplayName);
  Assert.IsTrue(Role.Id > 0);
end;

procedure TAuthorizationTests.Test_CreateRole_Duplicate_Fails;
begin
  FAuthManager.CreateRole('admin', 'Administrator');
  
  Assert.WillRaise(
    procedure
    begin
      FAuthManager.CreateRole('admin', 'Another Admin');
    end,
    EAuthorizationException
  );
end;

procedure TAuthorizationTests.Test_DeleteRole_Success;
begin
  FAuthManager.CreateRole('admin', 'Administrator');
  
  FAuthManager.DeleteRole('admin');
  
  Assert.IsFalse(FAuthManager.RoleExists('admin'));
end;

// ============================================================================
// Permission Tests
// ============================================================================

procedure TAuthorizationTests.Test_GrantPermission_Success;
var
  Role: TRole;
begin
  FAuthManager.CreateRole('admin', 'Administrator');
  
  FAuthManager.GrantPermission('admin', 'users.manage');

  Role := FAuthManager.GetRole('admin');
  try
    Assert.IsTrue(Role.HasPermission('users.manage'));
  finally
    Role.Free;
  end;
end;

procedure TAuthorizationTests.Test_RevokePermission_Success;
var
  Role: TRole;
begin
  FAuthManager.CreateRole('admin', 'Administrator');
  FAuthManager.GrantPermission('admin', 'users.manage');
  
  FAuthManager.RevokePermission('admin', 'users.manage');

  Role := FAuthManager.GetRole('admin');
  try
    Assert.IsFalse(Role.HasPermission('users.manage'));
  finally
    Role.Free;
  end;
end;

procedure TAuthorizationTests.Test_HasPermission_Direct;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.CreateRole('admin', 'Administrator');
  FAuthManager.GrantPermission('admin', 'users.manage');
  FAuthManager.AssignRole('testuser', 'admin');
  
  Assert.IsTrue(FAuthManager.HasPermission('testuser', 'users.manage'));
end;

procedure TAuthorizationTests.Test_HasPermission_NoPermission;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  
  Assert.IsFalse(FAuthManager.HasPermission('testuser', 'users.manage'));
end;

// ============================================================================
// Role Assignment Tests
// ============================================================================

procedure TAuthorizationTests.Test_AssignRole_Success;
var
  Roles: TArray<string>;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.CreateRole('admin', 'Administrator');
  
  FAuthManager.AssignRole('testuser', 'admin');
  
  Roles := FAuthManager.GetUserRoles('testuser');
  Assert.AreEqual<Integer>(1, Length(Roles));
  Assert.AreEqual('admin', Roles[0]);
end;

procedure TAuthorizationTests.Test_RemoveRole_Success;
var
  Roles: TArray<string>;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.CreateRole('admin', 'Administrator');
  FAuthManager.AssignRole('testuser', 'admin');
  
  FAuthManager.RemoveRole('testuser', 'admin');
  
  Roles := FAuthManager.GetUserRoles('testuser');
  Assert.AreEqual<Integer>(0, Length(Roles));
end;

procedure TAuthorizationTests.Test_UserHasRole;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.CreateRole('admin', 'Administrator');
  FAuthManager.AssignRole('testuser', 'admin');
  
  Assert.IsTrue(FAuthManager.UserHasRole('testuser', 'admin'));
  Assert.IsFalse(FAuthManager.UserHasRole('testuser', 'viewer'));
end;

// ============================================================================
// Permission Inheritance Tests
// ============================================================================

procedure TAuthorizationTests.Test_HasPermission_FromRole;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.CreateRole('editor', 'Editor');
  FAuthManager.GrantPermission('editor', 'articles.edit');
  FAuthManager.GrantPermission('editor', 'articles.view');
  FAuthManager.AssignRole('testuser', 'editor');
  
  Assert.IsTrue(FAuthManager.HasPermission('testuser', 'articles.edit'));
  Assert.IsTrue(FAuthManager.HasPermission('testuser', 'articles.view'));
  Assert.IsFalse(FAuthManager.HasPermission('testuser', 'articles.delete'));
end;

procedure TAuthorizationTests.Test_HasPermission_FromParentRole;
var
  Role: TRole;
begin
  // Create parent role with base permissions
  FAuthManager.CreateRole('viewer', 'Viewer');
  FAuthManager.GrantPermission('viewer', 'articles.view');
  
  // Create child role that inherits from parent
  Role := FAuthManager.CreateRole('editor', 'Editor');
  Role.ParentRole := 'viewer';
  FAuthManager.UpdateRole(Role);
  FAuthManager.GrantPermission('editor', 'articles.edit');
  
  // Create user with child role
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.AssignRole('testuser', 'editor');
  
  // Should have both direct and inherited permissions
  Assert.IsTrue(FAuthManager.HasPermission('testuser', 'articles.edit'));
  Assert.IsTrue(FAuthManager.HasPermission('testuser', 'articles.view'));
end;

procedure TAuthorizationTests.Test_HasAnyPermission;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.CreateRole('editor', 'Editor');
  FAuthManager.GrantPermission('editor', 'articles.edit');
  FAuthManager.AssignRole('testuser', 'editor');
  
  Assert.IsTrue(FAuthManager.HasAnyPermission('testuser', 
    ['articles.edit', 'articles.delete']));
  Assert.IsFalse(FAuthManager.HasAnyPermission('testuser', 
    ['users.manage', 'users.delete']));
end;

procedure TAuthorizationTests.Test_HasAllPermissions;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.CreateRole('editor', 'Editor');
  FAuthManager.GrantPermission('editor', 'articles.edit');
  FAuthManager.GrantPermission('editor', 'articles.view');
  FAuthManager.AssignRole('testuser', 'editor');
  
  Assert.IsTrue(FAuthManager.HasAllPermissions('testuser', 
    ['articles.edit', 'articles.view']));
  Assert.IsFalse(FAuthManager.HasAllPermissions('testuser', 
    ['articles.edit', 'articles.delete']));
end;

// ============================================================================
// Current User Context Tests
// ============================================================================

procedure TAuthorizationTests.LoginTestUser(const AUsername: string);
var
  LToken: string;
begin
  LToken := 'test-token-' + AUsername;
  Assert.IsTrue(FAuthManager.UserExists(AUsername),
    'User must exist before login: ' + AUsername);
  // CORE-R3-001: write the token on the live user via the locked manager
  // mutator, not by mutating a GetUser snapshot (which is now a deep clone).
  Assert.IsTrue(FAuthManager.SetUserMetadata(AUsername, 'token', LToken),
    'SetUserMetadata must target an existing user: ' + AUsername);
  Assert.IsTrue(FAuthManager.SetCurrentUserWithToken(AUsername, LToken),
    'SetCurrentUserWithToken must succeed for test user');
end;

procedure TAuthorizationTests.Test_SetCurrentUser_Success;
var
  Raised: Boolean;
begin
  FAuthManager.CreateUser('testuser', 'Test User');

  // BUG EXP-P1-006 FIX: the deprecated SetCurrentUser must now raise at
  // runtime, forcing callers to migrate to SetCurrentUserWithToken.
  Raised := False;
  try
    FAuthManager.SetCurrentUser('testuser');
  except
    on E: EAuthorizationException do
      Raised := True;
  end;
  Assert.IsTrue(Raised, 'deprecated SetCurrentUser must raise EAuthorizationException');

  // The verified path still establishes context correctly.
  LoginTestUser('testuser');
  Assert.IsNotNull(FAuthManager.CurrentUser);
  Assert.AreEqual('testuser', FAuthManager.CurrentUser.Username);
end;

procedure TAuthorizationTests.Test_CurrentUserCan_HasPermission;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.CreateRole('admin', 'Administrator');
  FAuthManager.GrantPermission('admin', 'users.manage');
  FAuthManager.AssignRole('testuser', 'admin');
  LoginTestUser('testuser');
  
  Assert.IsTrue(FAuthManager.CurrentUserCan('users.manage'));
end;

procedure TAuthorizationTests.Test_CurrentUserCan_NoPermission;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  LoginTestUser('testuser');
  
  Assert.IsFalse(FAuthManager.CurrentUserCan('users.manage'));
end;

procedure TAuthorizationTests.Test_RequirePermission_Success;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  FAuthManager.CreateRole('admin', 'Administrator');
  FAuthManager.GrantPermission('admin', 'users.manage');
  FAuthManager.AssignRole('testuser', 'admin');
  LoginTestUser('testuser');
  
  // Should not raise
  FAuthManager.RequirePermission('users.manage');
end;

procedure TAuthorizationTests.Test_RequirePermission_Denied;
var
  Raised: Boolean;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  LoginTestUser('testuser');

  Raised := False;
  try
    FAuthManager.RequirePermission('users.manage');
  except
    on E: EPermissionDeniedException do
      Raised := True;
  end;
  Assert.IsTrue(Raised);
end;

// ============================================================================
// Audit Tests
// ============================================================================

procedure TAuthorizationTests.Test_AuditLog_UserCreated;
var
  Logs: TArray<TAuditLogEntry>;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  
  Logs := FAuthManager.GetAuditLog('testuser');
  
  Assert.IsTrue(Length(Logs) >= 1);
end;

procedure TAuthorizationTests.Test_AuditLog_PermissionDenied;
var
  Logs: TArray<TAuditLogEntry>;
begin
  FAuthManager.CreateUser('testuser', 'Test User');
  LoginTestUser('testuser');
  
  try
    FAuthManager.RequirePermission('users.manage');
  except
    // Expected
  end;
  
  Logs := FAuthManager.GetAuditLog('testuser');
  
  // Should have login and permission denied entries
  Assert.IsTrue(Length(Logs) >= 2);
end;

procedure TAuthorizationTests.Test_GetAuditLog;
var
  Logs: TArray<TAuditLogEntry>;
begin
  FAuthManager.CreateUser('user1', 'User 1');
  FAuthManager.CreateUser('user2', 'User 2');
  FAuthManager.CreateRole('admin', 'Admin');
  
  // Get all logs
  Logs := FAuthManager.GetAuditLog('', 0, 0, 100);
  Assert.IsTrue(Length(Logs) >= 3);
  
  // Get logs for specific user
  Logs := FAuthManager.GetAuditLog('user1');
  Assert.IsTrue(Length(Logs) >= 1);
end;

procedure TAuthorizationTests.Test_StorageInjection_BasicFlow;
var
  Storage: IAuthorizationStorage;
  ManagerA: TAuthorizationManager;
  ManagerB: TAuthorizationManager;
begin
  Storage := TInMemoryAuthorizationStorage.Create;

  ManagerA := TAuthorizationManager.Create(Storage);
  try
    ManagerA.CreateUser('inject_user', 'Inject User');
    ManagerA.CreateRole('inject_admin', 'Inject Admin');
    ManagerA.GrantPermission('inject_admin', 'users.manage');
    ManagerA.AssignRole('inject_user', 'inject_admin');
    Assert.IsTrue(ManagerA.HasPermission('inject_user', 'users.manage'));
  finally
    ManagerA.Free;
  end;

  ManagerB := TAuthorizationManager.Create(Storage);
  try
    Assert.IsTrue(ManagerB.UserExists('inject_user'));
    Assert.IsTrue(ManagerB.RoleExists('inject_admin'));
    Assert.IsTrue(ManagerB.HasPermission('inject_user', 'users.manage'));
  finally
    ManagerB.Free;
  end;
end;

procedure TAuthorizationTests.Test_SetCurrentUserWithToken_CaseSensitiveAndConstantTime;
begin
  FAuthManager.CreateUser('secuser', 'Sec User');
  Assert.IsTrue(FAuthManager.SetUserMetadata('secuser', 'token', 'MySecret123'));
  Assert.IsFalse(FAuthManager.SetCurrentUserWithToken('secuser', 'mysecret123'),
    'Wrong-case token must be rejected');
  Assert.IsFalse(FAuthManager.SetCurrentUserWithToken('secuser', ''),
    'Empty token must be rejected');
  Assert.IsFalse(FAuthManager.SetCurrentUserWithToken('secuser', 'MySecret12'),
    'Prefix token must be rejected');
  Assert.IsTrue(FAuthManager.SetCurrentUserWithToken('secuser', 'MySecret123'),
    'Exact token must be accepted');
end;

{ TTestAuthorizationPG }

procedure TTestAuthorizationPG.CheckAvailableOrSkip;
begin
  if not FAvailable then
    Assert.Pass('SKIPPED: PostgreSQL environment unavailable (' + FUnavailableReason + ')');
end;

procedure TTestAuthorizationPG.Setup;
var
  Host, Database, Username, Password: string;
  Port: Integer;
begin
  FAvailable := False;
  FUnavailableReason := '';
  FConnection := nil;
  FStorage := nil;
  FSchema := 'deepbase_cr014_test';

  Host := GetEnvironmentVariable('DB3_SERVER');
  if Host = '' then
    Host := '127.0.0.1';
  Port := StrToIntDef(GetEnvironmentVariable('DB3_PORT'), 5432);
  Database := GetEnvironmentVariable('DB3_DATABASE');
  if Database = '' then
    Database := 'bcw_runtime';
  Username := GetEnvironmentVariable('DB3_USER');
  if Username = '' then
    Username := 'postgres';
  // PG01: 密码只从进程环境变量读取，不落盘、不进日志
  Password := GetEnvironmentVariable('DB3_PASSWORD');
  if Password = '' then
    Password := GetEnvironmentVariable('PGPASSWORD');

  try
    FConnection := TFDConnection.Create(nil);
    FConnection.DriverName := 'PG';
    FConnection.Params.Values['Server'] := Host;
    FConnection.Params.Values['Port'] := IntToStr(Port);
    FConnection.Params.Database := Database;
    FConnection.Params.UserName := Username;
    FConnection.Params.Password := Password;
    FConnection.Params.Values['LoginTimeout'] := '3';
    FConnection.Open;

    // 独立 schema：绝不触碰 public 下既有 auth_* 对象
    FConnection.ExecSQL('DROP SCHEMA IF EXISTS ' + FSchema + ' CASCADE');
    FConnection.ExecSQL('CREATE SCHEMA ' + FSchema);
    FConnection.ExecSQL('SET search_path TO ' + FSchema);

    FStorage := CreateAuthorizationStorage(FConnection);
    FStorage.EnsureTablesExist;
    // PG01 联机取证：证明用例真的连上了库（密码只来自环境变量，不打印）
    System.Writeln(Format('  CR-014 PG: connected host=%s port=%d db=%s user=%s schema=%s (password from env)',
      [Host, Port, Database, Username, FSchema]));
    FAvailable := True;
  except
    on E: Exception do
    begin
      FAvailable := False;
      FUnavailableReason := E.Message;
      FStorage := nil;
      FreeAndNil(FConnection);
    end;
  end;
end;

procedure TTestAuthorizationPG.TearDown;
begin
  if FConnection <> nil then
  begin
    if FAvailable and FConnection.Connected then
      try
        FConnection.ExecSQL('DROP SCHEMA IF EXISTS ' + FSchema + ' CASCADE');
      except
        // 清理失败不掩盖用例结论
      end;
    FStorage := nil;
    FreeAndNil(FConnection);
  end;
  FStorage := nil;
end;

function TTestAuthorizationPG.ScalarCount(const SQL, ParamName, ParamValue: string): Integer;
var
  Q: TFDQuery;
begin
  Result := -1;
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := FConnection;
    Q.SQL.Text := SQL;
    if ParamName <> '' then
      Q.ParamByName(ParamName).AsString := ParamValue;
    Q.Open;
    if not Q.Eof then
      Result := Q.Fields[0].AsInteger;
  finally
    Q.Free;
  end;
end;

function TTestAuthorizationPG.UserExists(const Username: string): Boolean;
begin
  Result := ScalarCount('SELECT COUNT(*) FROM auth_users WHERE username = :username',
    'username', Username) > 0;
end;

function TTestAuthorizationPG.RoleExists(const RoleName: string): Boolean;
begin
  Result := ScalarCount('SELECT COUNT(*) FROM auth_roles WHERE name = :name',
    'name', RoleName) > 0;
end;

function TTestAuthorizationPG.AssignmentCount(const Username, RoleName: string): Integer;
var
  Q: TFDQuery;
begin
  Result := -1;
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := FConnection;
    Q.SQL.Text :=
      'SELECT COUNT(*) FROM auth_user_roles ur ' +
      'JOIN auth_users u ON u.id = ur.user_id ' +
      'JOIN auth_roles r ON r.id = ur.role_id ' +
      'WHERE u.username = :username AND r.name = :name';
    Q.ParamByName('username').AsString := Username;
    Q.ParamByName('name').AsString := RoleName;
    Q.Open;
    if not Q.Eof then
      Result := Q.Fields[0].AsInteger;
  finally
    Q.Free;
  end;
end;

procedure TTestAuthorizationPG.Test_PG_DeleteRole_RemovesAssignmentsInTransaction;
const
  RoleName = 'pg01_cr014_role_r';
  UserName = 'pg01_cr014_user_r';
var
  RoleData: TAuthorizationRoleData;
  UserData: TAuthorizationUserData;
  RoleId, UserId: Integer;
begin
  CheckAvailableOrSkip;

  RoleData := Default(TAuthorizationRoleData);
  RoleData.Name := RoleName;
  RoleData.DisplayName := 'PG01 CR-014 Role';
  RoleData.IsActive := True;
  RoleId := FStorage.InsertRole(RoleData);
  Assert.IsTrue(RoleId > 0, 'PG InsertRole must return generated id');

  UserData := Default(TAuthorizationUserData);
  UserData.Username := UserName;
  UserData.DisplayName := 'PG01 CR-014 User';
  UserData.IsActive := True;
  UserId := FStorage.InsertUser(UserData);
  Assert.IsTrue(UserId > 0, 'PG InsertUser must return generated id');

  FStorage.AssignUserRole(UserId, RoleId);
  Assert.AreEqual(1, AssignmentCount(UserName, RoleName),
    'assignment must exist before DeleteRole');

  FStorage.DeleteRole(RoleName);

  Assert.AreEqual(0, AssignmentCount(UserName, RoleName),
    'CR-014: DeleteRole must remove auth_user_roles rows on PG');
  Assert.IsFalse(RoleExists(RoleName), 'auth_roles row must be gone');
  Assert.IsTrue(UserExists(UserName), 'DeleteRole must not delete the user');
  Assert.IsFalse(FConnection.InTransaction,
    'CR-014 OwnTx must commit and leave no open transaction');
end;

procedure TTestAuthorizationPG.Test_PG_DeleteUser_RemovesAssignmentsInTransaction;
const
  RoleName = 'pg01_cr014_role_u';
  UserName = 'pg01_cr014_user_u';
var
  RoleData: TAuthorizationRoleData;
  UserData: TAuthorizationUserData;
  RoleId, UserId: Integer;
begin
  CheckAvailableOrSkip;

  RoleData := Default(TAuthorizationRoleData);
  RoleData.Name := RoleName;
  RoleData.DisplayName := 'PG01 CR-014 Role';
  RoleData.IsActive := True;
  RoleId := FStorage.InsertRole(RoleData);
  Assert.IsTrue(RoleId > 0, 'PG InsertRole must return generated id');

  UserData := Default(TAuthorizationUserData);
  UserData.Username := UserName;
  UserData.DisplayName := 'PG01 CR-014 User';
  UserData.IsActive := True;
  UserId := FStorage.InsertUser(UserData);
  Assert.IsTrue(UserId > 0, 'PG InsertUser must return generated id');

  FStorage.AssignUserRole(UserId, RoleId);
  Assert.AreEqual(1, AssignmentCount(UserName, RoleName),
    'assignment must exist before DeleteUser');

  FStorage.DeleteUser(UserName);

  Assert.AreEqual(0, AssignmentCount(UserName, RoleName),
    'CR-014: DeleteUser must remove auth_user_roles rows on PG');
  Assert.IsFalse(UserExists(UserName), 'auth_users row must be gone');
  Assert.IsTrue(RoleExists(RoleName), 'DeleteUser must not delete the role');
  Assert.IsFalse(FConnection.InTransaction,
    'CR-014 OwnTx must commit and leave no open transaction');
end;

initialization
  TDUnitX.RegisterTestFixture(TAuthorizationTests);
  TDUnitX.RegisterTestFixture(TTestAuthorizationPG);

end.

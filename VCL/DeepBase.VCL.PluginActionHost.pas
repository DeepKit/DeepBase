{ ============================================================================
  DeepBase.VCL.PluginActionHost - Host-Owned Action Executor & Permission Policy

  Implements IPluginActionHost for signed zero-code data plugins (plkDataJson).
  Enforces strict Declared + Host-Approved permission checks on EVERY invocation,
  with defense-in-depth URL validation and zero shell/process execution in v1.
  ============================================================================ }

unit DeepBase.VCL.PluginActionHost;

interface

uses
  Winapi.Windows,
  Winapi.ShellAPI,
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  Vcl.Clipbrd,
  DeepBase.Plugin,
  DeepBase.Plugin.UI.Types,
  DeepBase.PluginManager;

type
  TPluginClipboardWriteHook = reference to procedure(const AText: string);
  TPluginOpenUrlHook = reference to procedure(const AUrl: string);
  { P-7: First-use lazy consent callback (PluginID, Permission) -> True if approved. }
  TPluginConsentCallback = reference to function(const APluginID: TGUID;
    const APermission: string): Boolean;

  /// <summary>
  /// Tracks host-approved permissions per PluginID (signed != authorized).
  /// Revoking a permission takes effect immediately on the next action call.
  /// </summary>
  TPluginPermissionPolicy = class
  private
    FLock: TCriticalSection;
    FApproved: TObjectDictionary<TGUID, TDictionary<string, Boolean>>;
    FRevoked: TObjectDictionary<TGUID, TDictionary<string, Boolean>>;
    FAutoApproveLowRisk: Boolean;
    class function IsLowRiskPermission(const APerm: string): Boolean; static;
  public
    constructor Create(AAutoApproveLowRisk: Boolean = True);
    destructor Destroy; override;

    procedure GrantPermission(const APluginID: TGUID; const APerm: string);
    procedure RevokePermission(const APluginID: TGUID; const APerm: string);
    procedure ClearPluginPolicy(const APluginID: TGUID);
    function IsPermissionApproved(const APluginID: TGUID; const APerm: string): Boolean;

    property AutoApproveLowRisk: Boolean read FAutoApproveLowRisk write FAutoApproveLowRisk;
  end;

  /// <summary>
  /// Default safe IPluginActionHost supporting Phase 1 allowlisted actions:
  /// clipboard_set, open_url (strict http/https), and call_host_service.
  /// </summary>
  TDefaultPluginActionHost = class(TInterfacedObject, IPluginActionHost)
  private
    FManager: TDeepBasePluginManager;
    FPolicy: TPluginPermissionPolicy;
    FOwnsPolicy: Boolean;
    FOnClipboardWrite: TPluginClipboardWriteHook;
    FOnOpenUrl: TPluginOpenUrlHook;
    FOnRequestConsent: TPluginConsentCallback;
    class function ContainsPerm(const APerms: TArray<string>; const APerm: string): Boolean; static;
    procedure ExecuteActionOnMainThread(const AKind, ATarget, APayload: string;
      AHasOpenUrlHook, AHasClipHook: Boolean; out ASuccess: Boolean; out AErr: string);
  public
    constructor Create(AManager: TDeepBasePluginManager;
      APolicy: TPluginPermissionPolicy = nil; AOwnsPolicy: Boolean = False);
    destructor Destroy; override;

    function ExecuteAction(const APluginID: TGUID; const ADeclaredPermissions: TArray<string>;
      const ARequest: TPluginActionRequest; out AResponse: TPluginActionResponse): Boolean;

    property Policy: TPluginPermissionPolicy read FPolicy;
    property OnClipboardWrite: TPluginClipboardWriteHook read FOnClipboardWrite write FOnClipboardWrite;
    property OnOpenUrl: TPluginOpenUrlHook read FOnOpenUrl write FOnOpenUrl;
    property OnRequestConsent: TPluginConsentCallback read FOnRequestConsent write FOnRequestConsent;
  end;

implementation

uses
  System.StrUtils;

{ TPluginPermissionPolicy }

constructor TPluginPermissionPolicy.Create(AAutoApproveLowRisk: Boolean);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FApproved := TObjectDictionary<TGUID, TDictionary<string, Boolean>>.Create([doOwnsValues]);
  FRevoked := TObjectDictionary<TGUID, TDictionary<string, Boolean>>.Create([doOwnsValues]);
  FAutoApproveLowRisk := AAutoApproveLowRisk;
end;

destructor TPluginPermissionPolicy.Destroy;
begin
  FRevoked.Free;
  FApproved.Free;
  FLock.Free;
  inherited Destroy;
end;

class function TPluginPermissionPolicy.IsLowRiskPermission(const APerm: string): Boolean;
begin
  Result := SameText(APerm, 'clipboard.read') or
            SameText(APerm, 'clipboard.write') or
            SameText(APerm, 'url.open') or
            SameText(APerm, 'hotkey.register');
end;

procedure TPluginPermissionPolicy.GrantPermission(const APluginID: TGUID; const APerm: string);
var
  LKey: string;
  LMap: TDictionary<string, Boolean>;
begin
  LKey := LowerCase(Trim(APerm));
  if LKey = '' then
    Exit;
  FLock.Enter;
  try
    if FRevoked.TryGetValue(APluginID, LMap) then
      LMap.Remove(LKey);
    if not FApproved.TryGetValue(APluginID, LMap) then
    begin
      LMap := TDictionary<string, Boolean>.Create;
      FApproved.Add(APluginID, LMap);
    end;
    LMap.AddOrSetValue(LKey, True);
  finally
    FLock.Leave;
  end;
end;

procedure TPluginPermissionPolicy.RevokePermission(const APluginID: TGUID; const APerm: string);
var
  LKey: string;
  LMap: TDictionary<string, Boolean>;
begin
  LKey := LowerCase(Trim(APerm));
  if LKey = '' then
    Exit;
  FLock.Enter;
  try
    if FApproved.TryGetValue(APluginID, LMap) then
      LMap.Remove(LKey);
    if not FRevoked.TryGetValue(APluginID, LMap) then
    begin
      LMap := TDictionary<string, Boolean>.Create;
      FRevoked.Add(APluginID, LMap);
    end;
    LMap.AddOrSetValue(LKey, True);
  finally
    FLock.Leave;
  end;
end;

procedure TPluginPermissionPolicy.ClearPluginPolicy(const APluginID: TGUID);
begin
  FLock.Enter;
  try
    FApproved.Remove(APluginID);
    FRevoked.Remove(APluginID);
  finally
    FLock.Leave;
  end;
end;

function TPluginPermissionPolicy.IsPermissionApproved(const APluginID: TGUID;
  const APerm: string): Boolean;
var
  LKey: string;
  LMap: TDictionary<string, Boolean>;
begin
  LKey := LowerCase(Trim(APerm));
  if LKey = '' then
    Exit(False);
  FLock.Enter;
  try
    if FRevoked.TryGetValue(APluginID, LMap) and LMap.ContainsKey(LKey) then
      Exit(False);
    if FApproved.TryGetValue(APluginID, LMap) and LMap.ContainsKey(LKey) then
      Exit(True);
    Result := FAutoApproveLowRisk and IsLowRiskPermission(LKey);
  finally
    FLock.Leave;
  end;
end;

{ TDefaultPluginActionHost }

constructor TDefaultPluginActionHost.Create(AManager: TDeepBasePluginManager;
  APolicy: TPluginPermissionPolicy; AOwnsPolicy: Boolean);
begin
  inherited Create;
  FManager := AManager;
  if APolicy <> nil then
  begin
    FPolicy := APolicy;
    FOwnsPolicy := AOwnsPolicy;
  end
  else
  begin
    FPolicy := TPluginPermissionPolicy.Create(True);
    FOwnsPolicy := True;
  end;
end;

destructor TDefaultPluginActionHost.Destroy;
begin
  if FOwnsPolicy then
    FreeAndNil(FPolicy);
  inherited Destroy;
end;

class function TDefaultPluginActionHost.ContainsPerm(const APerms: TArray<string>;
  const APerm: string): Boolean;
var
  P: string;
begin
  for P in APerms do
    if SameText(P, APerm) then
      Exit(True);
  Result := False;
end;

procedure TDefaultPluginActionHost.ExecuteActionOnMainThread(const AKind, ATarget,
  APayload: string; AHasOpenUrlHook, AHasClipHook: Boolean; out ASuccess: Boolean;
  out AErr: string);
var
  LRet: HINST;
begin
  ASuccess := False;
  AErr := '';
  if AKind = 'clipboard_set' then
  begin
    if AHasClipHook then
      FOnClipboardWrite(APayload)
    else
    begin
      try
        Clipboard.AsText := APayload;
      except
        on E: Exception do
        begin
          AErr := 'Clipboard write failed: ' + E.Message;
          Exit;
        end;
      end;
    end;
    ASuccess := True;
  end
  else if AKind = 'open_url' then
  begin
    if AHasOpenUrlHook then
      FOnOpenUrl(ATarget)
    else
    begin
      LRet := ShellExecuteW(0, 'open', PChar(ATarget), nil, nil, SW_SHOWNORMAL);
      if LRet <= 32 then
      begin
        AErr := Format('ShellExecuteW failed (code %d)', [NativeInt(LRet)]);
        Exit;
      end;
    end;
    ASuccess := True;
  end;
end;

function TDefaultPluginActionHost.ExecuteAction(const APluginID: TGUID;
  const ADeclaredPermissions: TArray<string>; const ARequest: TPluginActionRequest;
  out AResponse: TPluginActionResponse): Boolean;
var
  LKind, LErr, LTextCopy, LUrlCopy: string;
  LReqBytes, LSvcResp: TBytes;
  LOk, LHasOpenHook, LHasClipHook: Boolean;
begin
  Result := False;
  AResponse := Default(TPluginActionResponse);

  if ARequest.RequiredPermission = '' then
  begin
    AResponse.ErrorMessage := 'Missing required permission on action request';
    Exit;
  end;
  if not ContainsPerm(ADeclaredPermissions, ARequest.RequiredPermission) then
  begin
    AResponse.ErrorMessage := 'Action permission not declared by plugin: ' + ARequest.RequiredPermission;
    Exit;
  end;
  if not FPolicy.IsPermissionApproved(APluginID, ARequest.RequiredPermission) then
  begin
    if Assigned(FOnRequestConsent) and FOnRequestConsent(APluginID, ARequest.RequiredPermission) then
      FPolicy.GrantPermission(APluginID, ARequest.RequiredPermission)
    else
    begin
      AResponse.ErrorMessage := 'Host policy denied permission: ' + ARequest.RequiredPermission;
      Exit;
    end;
  end;

  LKind := LowerCase(Trim(ARequest.ActionKind));
  if LKind = 'clipboard_set' then
  begin
    LTextCopy := ARequest.Payload;
    LHasClipHook := Assigned(FOnClipboardWrite);
    if TThread.CurrentThread.ThreadID = MainThreadID then
    begin
      ExecuteActionOnMainThread('clipboard_set', '', LTextCopy, False, LHasClipHook, LOk, LErr);
      AResponse.Success := LOk;
      AResponse.ErrorMessage := LErr;
      Exit(LOk);
    end;
    var LClipHook := FOnClipboardWrite;
    TThread.ForceQueue(nil, TThreadProcedure(
      procedure
      begin
        try
          if Assigned(LClipHook) then
            LClipHook(LTextCopy)
          else
            Clipboard.AsText := LTextCopy;
        except
        end;
      end));
    AResponse.Success := True;
    Exit(True);
  end;

  if LKind = 'open_url' then
  begin
    if not ValidateSafeHttpUrl(ARequest.Target, LErr) then
    begin
      AResponse.ErrorMessage := 'Blocked unsafe URL: ' + LErr;
      Exit;
    end;
    LUrlCopy := ARequest.Target;
    LHasOpenHook := Assigned(FOnOpenUrl);
    if TThread.CurrentThread.ThreadID = MainThreadID then
    begin
      ExecuteActionOnMainThread('open_url', LUrlCopy, '', LHasOpenHook, False, LOk, LErr);
      AResponse.Success := LOk;
      AResponse.ErrorMessage := LErr;
      Exit(LOk);
    end;
    // Never invoke ShellExecuteW on an uninitialized background thread; capture locals only.
    var LOpenHook := FOnOpenUrl;
    TThread.ForceQueue(nil, TThreadProcedure(
      procedure
      begin
        try
          if Assigned(LOpenHook) then
            LOpenHook(LUrlCopy)
          else
            ShellExecuteW(0, 'open', PChar(LUrlCopy), nil, nil, SW_SHOWNORMAL);
        except
        end;
      end));
    AResponse.Success := True;
    Exit(True);
  end;

  if LKind = 'call_host_service' then
  begin
    if FManager = nil then
    begin
      AResponse.ErrorMessage := 'Plugin manager unavailable for host service call';
      Exit;
    end;
    LReqBytes := TEncoding.UTF8.GetBytes(ARequest.Payload);
    if not FManager.InvokeHostService(ARequest.Target, LReqBytes, LSvcResp, LErr) then
    begin
      AResponse.ErrorMessage := LErr;
      Exit(False);
    end;
    if Length(LSvcResp) > 0 then
      AResponse.OutputText := TEncoding.UTF8.GetString(LSvcResp);
    AResponse.Success := True;
    Exit(True);
  end;

  AResponse.ErrorMessage := 'Disallowed or unsupported action kind: ' + ARequest.ActionKind;
end;

end.

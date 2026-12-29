{ ============================================================================
  DeepBase.PluginManager.ArtifactLoader - External Artifact Load & Invoke Helpers

  Stateless helper unit (DeepBaseCore.dpk, RTL-only).
  Extracts C-ABI DLL / DataJson activation orchestration, shared plugin invoke
  execution, scoped context wiring, and UI metadata snapshot construction out of
  DeepBase.PluginManager so FLock, FPlugins, FInFlight, LoadEpoch, and lifecycle
  state transitions remain uniquely owned by TDeepBasePluginManager.
  ============================================================================ }

unit DeepBase.PluginManager.ArtifactLoader;

interface

uses
  System.SysUtils,
  DeepBase.Plugin,
  DeepBase.Plugin.UI.Types,
  DeepBase.Plugins.SafeGuard,
  DeepBase.PluginManager.Context;

type
  TPluginErrorNotifyProc = reference to procedure(const APluginID: TGUID;
    const APluginName, AErrorMsg: string; AIsFatal: Boolean);
  TPluginRecordDisabledProc = reference to procedure(const AInfo: TPluginInfo;
    const ASourcePath: string; ALoadKind: TPluginLoadKind);
  TPluginCheckAlreadyActiveFunc = reference to function(const APluginID: TGUID): Boolean;
  TPluginCheckVersionFunc = reference to function(const AMinVersion: string): Boolean;
  TPluginCheckDepsFunc = reference to function(const AInfo: TPluginInfo): Boolean;
  TPluginGetEnabledFunc = reference to function(const APluginID: TGUID): Boolean;
  TPluginSetErrorStateProc = reference to procedure(const APluginID: TGUID; const AErrorMsg: string);
  TPluginActivateFunc = reference to function(const APlugin: IDeepBasePlugin;
    const AInfo: TPluginInfo; ALoadKind: TPluginLoadKind;
    const ASourcePath: string; APackageHandle: HMODULE;
    const APriorState: TPluginState; APersistEnabled: Boolean;
    out AErrorMsg: string): Boolean;
  TPluginBplLoadFunc = reference to function(const APath: string): HMODULE;
  TPluginBplUnloadProc = reference to procedure(AHandle: HMODULE);
  TPluginBplGetRegFunc = reference to function(AHandle: HMODULE): TRegisterPluginFunc;
  TPluginBplValidPathFunc = reference to function(const APath: string): Boolean;
  TPluginBplVerifySigFunc = reference to function(const APath: string; out AStatus: Longint): Boolean;

  TArtifactLoadEnv = record
    PluginsDir: string;
    DeepBaseVersion: string;
    TrustVerifier: IDeepBaseDllTrustVerifier;
    ActionHost: IPluginActionHost;
    OnError: TPluginErrorNotifyProc;
    OnGetEnabled: TPluginGetEnabledFunc;
    OnRecordDisabled: TPluginRecordDisabledProc;
    OnCheckAlreadyActive: TPluginCheckAlreadyActiveFunc;
    OnCheckVersion: TPluginCheckVersionFunc;
    OnCheckDeps: TPluginCheckDepsFunc;
    OnSetErrorState: TPluginSetErrorStateProc;
    OnActivate: TPluginActivateFunc;
    OnLoadBpl: TPluginBplLoadFunc;
    OnUnloadBpl: TPluginBplUnloadProc;
    OnGetBplRegFunc: TPluginBplGetRegFunc;
    OnIsValidBplPath: TPluginBplValidPathFunc;
    OnVerifyBplSig: TPluginBplVerifySigFunc;
  end;

function LoadExternalBplArtifact(const AEnv: TArtifactLoadEnv;
  const ABplPath: string; out AErrorMsg: string): Boolean;

function ActivateBuiltinFactoryArtifact(const AEnv: TArtifactLoadEnv;
  const APluginID: TGUID; const AName: string; const AInfo: TPluginInfo;
  const AFactory: TFunc<IDeepBasePlugin>; APriorState: TPluginState;
  out AErrorMsg: string): Boolean;

function ProbeBuiltinFactoryInfo(const APluginID: TGUID;
  const AFactory: TFunc<IDeepBasePlugin>; out AInfo: TPluginInfo;
  out AErrorMsg: string): Boolean;

function PlatformLoadBpl(const APath: string): HMODULE;
procedure PlatformUnloadBpl(AHandle: HMODULE);
function PlatformGetRegisterPluginFunc(AHandle: HMODULE;
  const AFuncName: string): TRegisterPluginFunc;

function LoadExternalDllArtifact(const AEnv: TArtifactLoadEnv;
  const ADllPath: string; const AExpectedID: TGUID; AHasExpectedID: Boolean;
  APriorState: TPluginState; APersistEnabled, AHonorDisabledSetting: Boolean;
  out AErrorMsg: string): Boolean;

function LoadDataJsonArtifact(const AEnv: TArtifactLoadEnv;
  const AJsonPath: string; const AExpectedID: TGUID; AHasExpectedID: Boolean;
  APriorState: TPluginState; APersistEnabled, AHonorDisabledSetting: Boolean;
  out AErrorMsg: string): Boolean;

function ExecutePluginInvocation(const APluginID: TGUID; const AName: string;
  const APlugin: IDeepBasePlugin; ASafeGuard: TPluginSafeGuard;
  const ARequest: TBytes; out AResponse: TBytes; out AErrorMsg: string;
  const AOnError: TPluginErrorNotifyProc): Boolean;

function BuildPluginUiMetaSnapshot(const APlugin: IDeepBasePlugin;
  const AInfo: TPluginInfo; ALoadKind: TPluginLoadKind;
  out AMeta: TPluginUiMetaSnapshot): Boolean;

function BuildScopedPluginContext(const AHost: IDeepBasePluginContext;
  const APluginID: TGUID;
  const ATryGetService: TPluginTryGetServiceFunc): IDeepBasePluginContext;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.Classes,
  System.IOUtils,
  DeepBase.Plugins.CAbi,
  DeepBase.Plugins.CAbiLoader,
  DeepBase.Plugin.DataRuntime,
  DeepBase.PluginManager.Discovery;

function PlatformLoadBpl(const APath: string): HMODULE;
begin
  Result := 0;
  if not TFile.Exists(APath) then
    Exit;
  try
    {$IFDEF MSWINDOWS}
    Result := LoadPackage(APath);
    {$ENDIF}
  except
    Result := 0;
  end;
end;

procedure PlatformUnloadBpl(AHandle: HMODULE);
begin
  if AHandle = 0 then
    Exit;
  try
    {$IFDEF MSWINDOWS}
    UnloadPackage(AHandle);
    {$ENDIF}
  except
    on E: Exception do
      {$IFDEF DEBUG}
      OutputDebugString(PChar('DeepBase.PluginManager: UnloadPackage failed: ' + E.Message));
      {$ENDIF}
  end;
end;

function PlatformGetRegisterPluginFunc(AHandle: HMODULE;
  const AFuncName: string): TRegisterPluginFunc;
var
  LProcAddr: Pointer;
begin
  Result := nil;
  if AHandle = 0 then
    Exit;
  {$IFDEF MSWINDOWS}
  LProcAddr := GetProcAddress(AHandle, PChar(AFuncName));
  if LProcAddr <> nil then
    Result := TRegisterPluginFunc(LProcAddr);
  {$ENDIF}
end;

function ProbeBuiltinFactoryInfo(const APluginID: TGUID;
  const AFactory: TFunc<IDeepBasePlugin>; out AInfo: TPluginInfo;
  out AErrorMsg: string): Boolean;
var
  LProbe: IDeepBasePlugin;
begin
  Result := False;
  AInfo := Default(TPluginInfo);
  AErrorMsg := '';
  if (APluginID = TGUID.Empty) or not Assigned(AFactory) then
  begin
    AErrorMsg := 'PluginID empty or factory nil';
    Exit;
  end;
  try
    LProbe := AFactory();
  except
    on E: Exception do
    begin
      AErrorMsg := 'Factory probe failed: ' + E.Message;
      Exit;
    end;
  end;
  if LProbe = nil then
  begin
    AErrorMsg := 'Factory returned nil';
    Exit;
  end;
  AInfo := LProbe.GetPluginInfo;
  LProbe := nil;
  if AInfo.ID <> APluginID then
  begin
    AErrorMsg := 'Factory plugin ID mismatch';
    Exit;
  end;
  Result := True;
end;

function LoadExternalBplArtifact(const AEnv: TArtifactLoadEnv;
  const ABplPath: string; out AErrorMsg: string): Boolean;
var
  LHandle: HMODULE;
  LRegFunc: TRegisterPluginFunc;
  LPlugin: IDeepBasePlugin;
  LInfo: TPluginInfo;
  LErrorID: TGUID;
  LErrorName: string;
  LErrorFatal: Boolean;
  LTrustStatus: Longint;
begin
  Result := False;
  AErrorMsg := '';
  LErrorID := TGUID.Empty;
  LErrorName := ExtractFileName(ABplPath);
  LErrorFatal := False;
  LPlugin := nil;
  LInfo := Default(TPluginInfo);

  if (not Assigned(AEnv.OnIsValidBplPath)) or (not AEnv.OnIsValidBplPath(ABplPath)) then
  begin
    if Assigned(AEnv.OnError) then
      AEnv.OnError(TGUID.Empty, LErrorName,
        'Invalid plugin path (potential path traversal): ' + ABplPath, True);
    Exit;
  end;

  LTrustStatus := 0;
  if (not Assigned(AEnv.OnVerifyBplSig)) or (not AEnv.OnVerifyBplSig(ABplPath, LTrustStatus)) then
  begin
    if Assigned(AEnv.OnError) then
      AEnv.OnError(TGUID.Empty, LErrorName,
        Format('Plugin signature verification failed (0x%.8x): %s',
          [Cardinal(LTrustStatus), ABplPath]), True);
    Exit;
  end;

  LHandle := 0;
  if Assigned(AEnv.OnLoadBpl) then
    LHandle := AEnv.OnLoadBpl(ABplPath);
  if LHandle = 0 then
  begin
    if Assigned(AEnv.OnError) then
      AEnv.OnError(TGUID.Empty, LErrorName, 'Failed to load BPL: ' + ABplPath, False);
    Exit;
  end;

  try
    LRegFunc := nil;
    if Assigned(AEnv.OnGetBplRegFunc) then
      LRegFunc := AEnv.OnGetBplRegFunc(LHandle);
    if not Assigned(LRegFunc) then
    begin
      AErrorMsg := 'Plugin does not export RegisterPlugin function';
      Exit;
    end;

    try
      LPlugin := LRegFunc();
    except
      on E: Exception do
      begin
        AErrorMsg := 'RegisterPlugin failed: ' + E.Message;
        Exit;
      end;
    end;

    if LPlugin = nil then
    begin
      AErrorMsg := 'RegisterPlugin returned nil';
      Exit;
    end;

    LInfo := LPlugin.GetPluginInfo;
    LErrorID := LInfo.ID;
    LErrorName := LInfo.Name;

    if Assigned(AEnv.OnGetEnabled) and (not AEnv.OnGetEnabled(LInfo.ID)) then
    begin
      if Assigned(AEnv.OnRecordDisabled) then
        AEnv.OnRecordDisabled(LInfo, ABplPath, plkExternalBpl);
      LPlugin := nil;
      if Assigned(AEnv.OnUnloadBpl) then
        AEnv.OnUnloadBpl(LHandle);
      LHandle := 0;
      Exit(False);
    end;

    if Assigned(AEnv.OnCheckAlreadyActive) and AEnv.OnCheckAlreadyActive(LInfo.ID) then
    begin
      AErrorMsg := 'Plugin already loaded: ' + LInfo.Name;
      Exit;
    end;

    if Assigned(AEnv.OnCheckVersion) and (not AEnv.OnCheckVersion(LInfo.MinDeepBaseVersion)) then
    begin
      AErrorMsg := Format('Plugin requires DeepBase %s, but current version is %s',
        [LInfo.MinDeepBaseVersion, AEnv.DeepBaseVersion]);
      Exit;
    end;

    if Assigned(AEnv.OnCheckDeps) and (not AEnv.OnCheckDeps(LInfo)) then
    begin
      AErrorMsg := 'Required dependencies not loaded';
      Exit;
    end;

    if (not Assigned(AEnv.OnActivate)) or
       (not AEnv.OnActivate(LPlugin, LInfo, plkExternalBpl, ABplPath, LHandle,
         psUnloaded, False, AErrorMsg)) then
      Exit;

    LHandle := 0;
    LPlugin := nil;
    Result := True;
  finally
    LPlugin := nil;
    if (not Result) and (LHandle <> 0) and Assigned(AEnv.OnUnloadBpl) then
      AEnv.OnUnloadBpl(LHandle);
    if (not Result) and (AErrorMsg <> '') and Assigned(AEnv.OnError) then
      AEnv.OnError(LErrorID, LErrorName, AErrorMsg, LErrorFatal);
  end;
end;

function ActivateBuiltinFactoryArtifact(const AEnv: TArtifactLoadEnv;
  const APluginID: TGUID; const AName: string; const AInfo: TPluginInfo;
  const AFactory: TFunc<IDeepBasePlugin>; APriorState: TPluginState;
  out AErrorMsg: string): Boolean;
var
  LPlugin: IDeepBasePlugin;
  LInfo: TPluginInfo;
begin
  Result := False;
  AErrorMsg := '';
  if not Assigned(AFactory) then
    Exit;

  if Assigned(AEnv.OnCheckDeps) and (not AEnv.OnCheckDeps(AInfo)) then
  begin
    AErrorMsg := 'Required dependencies not loaded';
    if Assigned(AEnv.OnSetErrorState) then
      AEnv.OnSetErrorState(APluginID, AErrorMsg);
    if Assigned(AEnv.OnError) then
      AEnv.OnError(APluginID, AName, AErrorMsg, False);
    Exit;
  end;

  LPlugin := nil;
  try
    LPlugin := AFactory();
  except
    on E: Exception do
    begin
      AErrorMsg := 'Factory failed: ' + E.Message;
      if Assigned(AEnv.OnSetErrorState) then
        AEnv.OnSetErrorState(APluginID, AErrorMsg);
      if Assigned(AEnv.OnError) then
        AEnv.OnError(APluginID, AName, AErrorMsg, False);
      Exit;
    end;
  end;

  if LPlugin = nil then
  begin
    AErrorMsg := 'Factory returned nil';
    if Assigned(AEnv.OnSetErrorState) then
      AEnv.OnSetErrorState(APluginID, AErrorMsg);
    if Assigned(AEnv.OnError) then
      AEnv.OnError(APluginID, AName, AErrorMsg, False);
    Exit;
  end;

  LInfo := LPlugin.GetPluginInfo;
  if (not Assigned(AEnv.OnActivate)) or
     (not AEnv.OnActivate(LPlugin, LInfo, plkBuiltin, '', 0, APriorState, True, AErrorMsg)) then
  begin
    LPlugin := nil;
    if Assigned(AEnv.OnSetErrorState) then
      AEnv.OnSetErrorState(APluginID, AErrorMsg);
    if Assigned(AEnv.OnError) then
      AEnv.OnError(APluginID, AName, AErrorMsg, False);
    Exit;
  end;

  LPlugin := nil;
  Result := True;
end;

function LoadExternalDllArtifact(const AEnv: TArtifactLoadEnv;
  const ADllPath: string; const AExpectedID: TGUID; AHasExpectedID: Boolean;
  APriorState: TPluginState; APersistEnabled, AHonorDisabledSetting: Boolean;
  out AErrorMsg: string): Boolean;
var
  LCAbi: TCAbiPlugin;
  LInfo: TPluginInfo;
  LAdapter: IDeepBasePlugin;
  LErrorID: TGUID;
  LErrorName: string;
  LErrorFatal: Boolean;
begin
  Result := False;
  AErrorMsg := '';
  LCAbi := nil;
  LAdapter := nil;
  LInfo := Default(TPluginInfo);
  LErrorID := AExpectedID;
  LErrorName := ExtractFileName(ADllPath);
  LErrorFatal := False;

  if not ProbePinnedCAbiDll(ADllPath, AEnv.PluginsDir, AEnv.TrustVerifier, True,
    LCAbi, LInfo, AErrorMsg, LErrorFatal) then
  begin
    if Assigned(AEnv.OnError) then
      AEnv.OnError(LErrorID, LErrorName, AErrorMsg, LErrorFatal);
    Exit;
  end;

  try
    LErrorID := LInfo.ID;
    LErrorName := LInfo.Name;

    if AHasExpectedID and (LInfo.ID <> AExpectedID) then
    begin
      AErrorMsg := Format('DLL plugin ID mismatch: expected %s, got %s',
        [GUIDToString(AExpectedID), GUIDToString(LInfo.ID)]);
      Exit;
    end;

    if AHonorDisabledSetting and Assigned(AEnv.OnGetEnabled) and
       (not AEnv.OnGetEnabled(LInfo.ID)) then
    begin
      if Assigned(AEnv.OnRecordDisabled) then
        AEnv.OnRecordDisabled(LInfo, ADllPath, plkExternalDll);
      FreeAndNil(LCAbi);
      Exit(False);
    end;

    if (not AHasExpectedID) and Assigned(AEnv.OnCheckAlreadyActive) and
       AEnv.OnCheckAlreadyActive(LInfo.ID) then
    begin
      AErrorMsg := 'Plugin already loaded: ' + LInfo.Name;
      Exit;
    end;

    if Assigned(AEnv.OnCheckVersion) and (not AEnv.OnCheckVersion(LInfo.MinDeepBaseVersion)) then
    begin
      AErrorMsg := Format('Plugin requires DeepBase %s, but current version is %s',
        [LInfo.MinDeepBaseVersion, AEnv.DeepBaseVersion]);
      Exit;
    end;

    if Assigned(AEnv.OnCheckDeps) and (not AEnv.OnCheckDeps(LInfo)) then
    begin
      AErrorMsg := 'Required dependencies not loaded';
      Exit;
    end;

    LAdapter := TCAbiPluginAdapter.Create(LCAbi, LInfo);
    LCAbi := nil;

    if (not Assigned(AEnv.OnActivate)) or
       (not AEnv.OnActivate(LAdapter, LInfo, plkExternalDll, ADllPath, 0,
         APriorState, APersistEnabled, AErrorMsg)) then
      Exit;

    LAdapter := nil;
    Result := True;
  finally
    LAdapter := nil;
    FreeAndNil(LCAbi);
    if (not Result) and (AErrorMsg <> '') and Assigned(AEnv.OnError) then
      AEnv.OnError(LErrorID, LErrorName, AErrorMsg, LErrorFatal);
  end;
end;

function LoadDataJsonArtifact(const AEnv: TArtifactLoadEnv;
  const AJsonPath: string; const AExpectedID: TGUID; AHasExpectedID: Boolean;
  APriorState: TPluginState; APersistEnabled, AHonorDisabledSetting: Boolean;
  out AErrorMsg: string): Boolean;
var
  LBytes: TBytes;
  LInfo: TPluginInfo;
  LPlugin: IDeepBasePlugin;
  LErrorID: TGUID;
  LErrorName: string;
  LErrorFatal: Boolean;
begin
  Result := False;
  AErrorMsg := '';
  LBytes := nil;
  LPlugin := nil;
  LInfo := Default(TPluginInfo);
  LErrorID := AExpectedID;
  LErrorName := ExtractFileName(AJsonPath);
  LErrorFatal := False;

  if not ProbeVerifiedDataPlugin(AJsonPath, AEnv.PluginsDir, AEnv.TrustVerifier,
    LBytes, LInfo, AErrorMsg, LErrorFatal) then
  begin
    if Assigned(AEnv.OnError) then
      AEnv.OnError(LErrorID, LErrorName, AErrorMsg, LErrorFatal);
    Exit;
  end;

  try
    LErrorID := LInfo.ID;
    LErrorName := LInfo.Name;

    if AHasExpectedID and (LInfo.ID <> AExpectedID) then
    begin
      AErrorMsg := Format('Data plugin ID mismatch: expected %s, got %s',
        [GUIDToString(AExpectedID), GUIDToString(LInfo.ID)]);
      Exit;
    end;

    if AHonorDisabledSetting and Assigned(AEnv.OnGetEnabled) and
       (not AEnv.OnGetEnabled(LInfo.ID)) then
    begin
      if Assigned(AEnv.OnRecordDisabled) then
        AEnv.OnRecordDisabled(LInfo, AJsonPath, plkDataJson);
      Exit(False);
    end;

    if (not AHasExpectedID) and Assigned(AEnv.OnCheckAlreadyActive) and
       AEnv.OnCheckAlreadyActive(LInfo.ID) then
    begin
      AErrorMsg := 'Plugin already loaded: ' + LInfo.Name;
      Exit;
    end;

    if Assigned(AEnv.OnCheckVersion) and (not AEnv.OnCheckVersion(LInfo.MinDeepBaseVersion)) then
    begin
      AErrorMsg := Format('Plugin requires DeepBase %s, but current version is %s',
        [LInfo.MinDeepBaseVersion, AEnv.DeepBaseVersion]);
      Exit;
    end;

    if Assigned(AEnv.OnCheckDeps) and (not AEnv.OnCheckDeps(LInfo)) then
    begin
      AErrorMsg := 'Required dependencies not loaded';
      Exit;
    end;

    LPlugin := TDataJsonPlugin.Create(LBytes, AEnv.ActionHost);
    if (not Assigned(AEnv.OnActivate)) or
       (not AEnv.OnActivate(LPlugin, LInfo, plkDataJson, AJsonPath, 0,
         APriorState, APersistEnabled, AErrorMsg)) then
      Exit;

    LPlugin := nil;
    Result := True;
  finally
    LPlugin := nil;
    if (not Result) and (AErrorMsg <> '') and Assigned(AEnv.OnError) then
      AEnv.OnError(LErrorID, LErrorName, AErrorMsg, LErrorFatal);
  end;
end;

function ExecutePluginInvocation(const APluginID: TGUID; const AName: string;
  const APlugin: IDeepBasePlugin; ASafeGuard: TPluginSafeGuard;
  const ARequest: TBytes; out AResponse: TBytes; out AErrorMsg: string;
  const AOnError: TPluginErrorNotifyProc): Boolean;
var
  LKey: string;
  LInvokable: IDeepBaseInvokablePlugin;
  LErrCode: Integer;
begin
  Result := False;
  AResponse := nil;
  AErrorMsg := '';
  LKey := GUIDToString(APluginID);

  if not Supports(APlugin, IDeepBaseInvokablePlugin, LInvokable) then
  begin
    AErrorMsg := 'Plugin does not support IDeepBaseInvokablePlugin: ' + AName;
    Exit;
  end;

  try
    if APlugin is TCAbiPluginAdapter then
    begin
      LErrCode := DBP_OK;
      Result := TCAbiPluginAdapter(APlugin).InvokeEx(ARequest, AResponse, LErrCode, AErrorMsg);
      if Result then
        ASafeGuard.ResetCrashCount(LKey)
      else if LErrCode = DBP_ERR_INTERNAL then
      begin
        ASafeGuard.RecordCrash(LKey);
        if Assigned(ASafeGuard.OnCrash) then
          ASafeGuard.OnCrash(LKey, 'DBP_ERR_INTERNAL', AErrorMsg);
        if Assigned(AOnError) then
          AOnError(APluginID, AName, 'Plugin internal error: ' + AErrorMsg, False);
      end;
    end
    else
    begin
      Result := LInvokable.Invoke(ARequest, AResponse);
      if Result then
        ASafeGuard.ResetCrashCount(LKey)
      else
        AErrorMsg := LInvokable.GetLastInvokeError;
    end;
  except
    on E: Exception do
    begin
      ASafeGuard.RecordCrash(LKey);
      if Assigned(ASafeGuard.OnCrash) then
        ASafeGuard.OnCrash(LKey, E.ClassName, E.Message);
      AErrorMsg := 'Plugin invocation exception: ' + E.Message;
      if Assigned(AOnError) then
        AOnError(APluginID, AName, AErrorMsg, False);
      Result := False;
    end;
  end;
end;

function BuildPluginUiMetaSnapshot(const APlugin: IDeepBasePlugin;
  const AInfo: TPluginInfo; ALoadKind: TPluginLoadKind;
  out AMeta: TPluginUiMetaSnapshot): Boolean;
var
  LProvider: IDeepBasePluginUiMetaProvider;
  LJson, LErr: string;
begin
  AMeta := Default(TPluginUiMetaSnapshot);
  LJson := '';
  if (APlugin <> nil) and Supports(APlugin, IDeepBasePluginUiMetaProvider, LProvider) then
    LJson := LProvider.GetUiMetaJson;
  LProvider := nil;

  if LJson <> '' then
  begin
    Result := ParsePluginUiMetaFromJson(LJson, AInfo.ID, ALoadKind, AMeta, LErr);
    if Result then
    begin
      if AMeta.Name = '' then
        AMeta.Name := AInfo.Name;
      if AMeta.Version = '' then
        AMeta.Version := AInfo.Version;
      if AMeta.Description = '' then
        AMeta.Description := AInfo.Description;
    end;
    Exit;
  end;

  AMeta.PluginID := AInfo.ID;
  AMeta.Name := AInfo.Name;
  AMeta.Version := AInfo.Version;
  AMeta.Description := AInfo.Description;
  AMeta.LoadKindStr := PluginLoadKindToStr(ALoadKind);
  AMeta.HasUiProtocol := False;
  Result := True;
end;

function BuildScopedPluginContext(const AHost: IDeepBasePluginContext;
  const APluginID: TGUID;
  const ATryGetService: TPluginTryGetServiceFunc): IDeepBasePluginContext;
var
  LRoot: string;
begin
  if Assigned(AHost) then
    LRoot := AHost.GetRootPath
  else
    LRoot := '';

  Result := TPluginContext.Create(
    function(const Key, Default: string): string
    begin
      if Assigned(AHost) then
        Result := AHost.GetConfig(Key, Default)
      else
        Result := Default;
    end,
    procedure(const Key, Value: string)
    begin
      if Assigned(AHost) then
        AHost.SetConfig(Key, Value);
    end,
    function(const Text: string): string
    begin
      if Assigned(AHost) then
        Result := AHost.Translate(Text)
      else
        Result := Text;
    end,
    procedure(const Msg: string; Level: Integer)
    begin
      if Assigned(AHost) then
        AHost.Log(Msg, Level);
    end,
    LRoot,
    APluginID,
    ATryGetService);
end;

end.

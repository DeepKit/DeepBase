{ ============================================================================
  DeepBase.PluginManager.Discovery - Pinned C-ABI DLL Probing & Topo-Sort

  Description: Probes candidate *.dll plugins with read-pin + trust checks and
               computes Kahn topological load ordering + cycle detection for
               external C-ABI plugins.
  ============================================================================ }

unit DeepBase.PluginManager.Discovery;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  DeepBase.Plugin,
  DeepBase.Plugins.CAbiLoader;

type
  TPluginDiscoveryErrorProc = reference to procedure(const APluginID: TGUID;
    const APluginName, AErrorMsg: string; AIsFatal: Boolean);

function ProbePinnedCAbiDll(const ADllPath, APluginsDir: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier;
  AKeepLoadedCAbi: Boolean; out ACAbi: TCAbiPlugin; out AInfo: TPluginInfo;
  out AErrorMsg: string; out AIsFatal: Boolean): Boolean;

procedure DiscoverAndSortCAbiDlls(const APluginsDir: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier;
  const AOnError: TPluginDiscoveryErrorProc;
  out AOrderedDllPaths: TArray<string>);

function ProbeVerifiedDataPlugin(const AJsonPath, APluginsDir: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier;
  out AVerifiedBytes: TBytes; out AInfo: TPluginInfo;
  out AErrorMsg: string; out AIsFatal: Boolean): Boolean;

procedure DiscoverAndSortDataJsonPlugins(const APluginsDir: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier;
  const AOnError: TPluginDiscoveryErrorProc;
  out AOrderedJsonPaths: TArray<string>);

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.StrUtils,
  DeepBase.Plugin.UI.Types,
  DeepBase.Plugin.DataRuntime,
  DeepBase.PluginManager.Security;

function ProbePinnedCAbiDll(const ADllPath, APluginsDir: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier;
  AKeepLoadedCAbi: Boolean; out ACAbi: TCAbiPlugin; out AInfo: TPluginInfo;
  out AErrorMsg: string; out AIsFatal: Boolean): Boolean;
var
  LReason: string;
  LMetaBytes: TBytes;
  LCAbi: TCAbiPlugin;
  {$IFDEF MSWINDOWS}
  LPinHandle: THandle;
  {$ENDIF}
begin
  Result := False;
  ACAbi := nil;
  AInfo := Default(TPluginInfo);
  AErrorMsg := '';
  AIsFatal := False;
  LCAbi := nil;

  if not IsValidPluginPathWithinDir(ADllPath, APluginsDir, '.dll') then
  begin
    AErrorMsg := 'Invalid DLL plugin path (potential path traversal): ' + ADllPath;
    AIsFatal := True;
    Exit;
  end;

  try
    {$IFDEF MSWINDOWS}
    LPinHandle := INVALID_HANDLE_VALUE;
    if not OpenDllReadPinHandle(ADllPath, LPinHandle) then
    begin
      AErrorMsg := Format('Failed to open/pin DLL for trust verification (Win32 error %d): %s',
        [GetLastError, ADllPath]);
      AIsFatal := True;
      Exit;
    end;
    try
    {$ENDIF}
      if not VerifyPluginDllTrust(ADllPath, ADllTrustVerifier, LReason) then
      begin
        AErrorMsg := LReason;
        AIsFatal := True;
        Exit;
      end;

      try
        LCAbi := TCAbiPlugin.Create(ADllPath);
      except
        on E: Exception do
        begin
          AErrorMsg := 'Failed to probe C-ABI DLL plugin: ' + E.Message;
          Exit;
        end;
      end;
    {$IFDEF MSWINDOWS}
    finally
      if LPinHandle <> INVALID_HANDLE_VALUE then
        CloseHandle(LPinHandle);
    end;
    {$ENDIF}

    try
      LMetaBytes := LCAbi.GetMetadata;
    except
      on E: Exception do
      begin
        AErrorMsg := 'Failed to read C-ABI plugin metadata: ' + E.Message;
        Exit;
      end;
    end;

    if not ParseCAbiMetadataToPluginInfo(LMetaBytes, ADllPath, AInfo, AErrorMsg) then
      Exit;

    if AKeepLoadedCAbi then
    begin
      ACAbi := LCAbi;
      LCAbi := nil;
    end;
    Result := True;
  finally
    FreeAndNil(LCAbi);
  end;
end;

procedure DiscoverAndSortCAbiDlls(const APluginsDir: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier;
  const AOnError: TPluginDiscoveryErrorProc;
  out AOrderedDllPaths: TArray<string>);
type
  TDllCandidate = record
    DllPath: string;
    Info: TPluginInfo;
  end;
var
  LFiles: TArray<string>;
  LDllPath, LErrMsg: string;
  LIsFatal: Boolean;
  LDummyCAbi: TCAbiPlugin;
  LCandidates: TList<TDllCandidate>;
  LIdToIdx: TDictionary<TGUID, Integer>;
  LAdj: TArray<TList<Integer>>;
  LInDegree: TArray<Integer>;
  LQueue: TList<Integer>;
  LOrdered: TList<Integer>;
  LCand: TDllCandidate;
  I, J, LDepIdx, LCur, LNext, LHead: Integer;
  LDepID: TGUID;
begin
  SetLength(AOrderedDllPaths, 0);
  if not TDirectory.Exists(APluginsDir) then
    Exit;

  LFiles := TDirectory.GetFiles(APluginsDir, '*.dll');
  if Length(LFiles) = 0 then
    Exit;
  TArray.Sort<string>(LFiles);

  LCandidates := TList<TDllCandidate>.Create;
  LIdToIdx := TDictionary<TGUID, Integer>.Create;
  LQueue := TList<Integer>.Create;
  LOrdered := TList<Integer>.Create;
  try
    // Phase 1: Path + pinned trust verification BEFORE LoadLibrary, then probe metadata.
    for LDllPath in LFiles do
    begin
      LDummyCAbi := nil;
      if not ProbePinnedCAbiDll(LDllPath, APluginsDir, ADllTrustVerifier, False,
        LDummyCAbi, LCand.Info, LErrMsg, LIsFatal) then
      begin
        if Assigned(AOnError) then
          AOnError(TGUID.Empty, ExtractFileName(LDllPath), LErrMsg, LIsFatal);
        Continue;
      end;

      if LIdToIdx.ContainsKey(LCand.Info.ID) then
      begin
        if Assigned(AOnError) then
          AOnError(LCand.Info.ID, LCand.Info.Name,
            'Duplicate external DLL plugin ID discovered: ' + GUIDToString(LCand.Info.ID), False);
        Continue;
      end;

      LCand.DllPath := LDllPath;
      LIdToIdx.Add(LCand.Info.ID, LCandidates.Count);
      LCandidates.Add(LCand);
    end;

    if LCandidates.Count = 0 then
      Exit;

    // Phase 2: Kahn topological sort on intra-batch dependencies + cycle detection.
    SetLength(LAdj, LCandidates.Count);
    SetLength(LInDegree, LCandidates.Count);
    for I := 0 to LCandidates.Count - 1 do
    begin
      LAdj[I] := TList<Integer>.Create;
      LInDegree[I] := 0;
    end;
    try
      for I := 0 to LCandidates.Count - 1 do
      begin
        for LDepID in LCandidates[I].Info.Dependencies do
        begin
          if LDepID = LCandidates[I].Info.ID then
            Inc(LInDegree[I]) // self-cycle
          else if LIdToIdx.TryGetValue(LDepID, LDepIdx) then
          begin
            LAdj[LDepIdx].Add(I);
            Inc(LInDegree[I]);
          end;
        end;
      end;

      for I := 0 to LCandidates.Count - 1 do
        if LInDegree[I] = 0 then
          LQueue.Add(I);

      LHead := 0;
      while LHead < LQueue.Count do
      begin
        LCur := LQueue[LHead];
        Inc(LHead);
        LOrdered.Add(LCur);
        for J := 0 to LAdj[LCur].Count - 1 do
        begin
          LNext := LAdj[LCur][J];
          Dec(LInDegree[LNext]);
          if LInDegree[LNext] = 0 then
            LQueue.Add(LNext);
        end;
      end;

      SetLength(AOrderedDllPaths, LOrdered.Count);
      for I := 0 to LOrdered.Count - 1 do
        AOrderedDllPaths[I] := LCandidates[LOrdered[I]].DllPath;

      if Assigned(AOnError) then
        for I := 0 to LCandidates.Count - 1 do
          if LInDegree[I] > 0 then
            AOnError(LCandidates[I].Info.ID, LCandidates[I].Info.Name,
              'Dependency cycle detected among external DLL plugins', False);
    finally
      for I := 0 to High(LAdj) do
        LAdj[I].Free;
    end;
  finally
    LOrdered.Free;
    LQueue.Free;
    LIdToIdx.Free;
    LCandidates.Free;
  end;
end;

function ProbeVerifiedDataPlugin(const AJsonPath, APluginsDir: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier;
  out AVerifiedBytes: TBytes; out AInfo: TPluginInfo;
  out AErrorMsg: string; out AIsFatal: Boolean): Boolean;
var
  LBytesVerifier: IDeepBaseArtifactBytesVerifier;
  LReason: string;
begin
  Result := False;
  AVerifiedBytes := nil;
  AInfo := Default(TPluginInfo);
  AErrorMsg := '';
  AIsFatal := False;

  if (not EndsText('.plugin.json', AJsonPath)) or
     (not IsValidPluginPathWithinDir(AJsonPath, APluginsDir, '.json')) then
  begin
    AErrorMsg := 'Invalid data plugin path (potential path traversal): ' + AJsonPath;
    AIsFatal := True;
    Exit;
  end;

  if (ADllTrustVerifier = nil) or
     (not Supports(ADllTrustVerifier, IDeepBaseArtifactBytesVerifier, LBytesVerifier)) then
  begin
    AErrorMsg := 'Signed manifest artifact verifier is required for data JSON plugins (fail-closed)';
    AIsFatal := True;
    Exit;
  end;

  if not LBytesVerifier.VerifyArtifactBytes(AJsonPath, DBP_MAX_DATA_PLUGIN_BYTES,
    AVerifiedBytes, LReason) then
  begin
    AErrorMsg := Format('Data plugin trust verification failed (%s): %s', [LReason, AJsonPath]);
    AIsFatal := True;
    Exit;
  end;

  if not TDataJsonPlugin.TryParseMetadataOnly(AVerifiedBytes, AInfo, AErrorMsg) then
  begin
    AVerifiedBytes := nil;
    Exit;
  end;

  Result := True;
end;

procedure DiscoverAndSortDataJsonPlugins(const APluginsDir: string;
  const ADllTrustVerifier: IDeepBaseDllTrustVerifier;
  const AOnError: TPluginDiscoveryErrorProc;
  out AOrderedJsonPaths: TArray<string>);
var
  LFiles: TArray<string>;
  LPath, LErrMsg: string;
  LIsFatal: Boolean;
  LBytes: TBytes;
  LInfo: TPluginInfo;
  LSeenIds: TDictionary<TGUID, Boolean>;
begin
  SetLength(AOrderedJsonPaths, 0);
  if not TDirectory.Exists(APluginsDir) then
    Exit;

  LFiles := TDirectory.GetFiles(APluginsDir, '*.plugin.json');
  if Length(LFiles) = 0 then
    Exit;
  TArray.Sort<string>(LFiles);

  LSeenIds := TDictionary<TGUID, Boolean>.Create;
  try
    for LPath in LFiles do
    begin
      LBytes := nil;
      if not ProbeVerifiedDataPlugin(LPath, APluginsDir, ADllTrustVerifier,
        LBytes, LInfo, LErrMsg, LIsFatal) then
      begin
        if Assigned(AOnError) then
          AOnError(TGUID.Empty, ExtractFileName(LPath), LErrMsg, LIsFatal);
        Continue;
      end;
      if LSeenIds.ContainsKey(LInfo.ID) then
      begin
        if Assigned(AOnError) then
          AOnError(LInfo.ID, LInfo.Name,
            'Duplicate data JSON plugin ID discovered: ' + GUIDToString(LInfo.ID), False);
        Continue;
      end;
      LSeenIds.Add(LInfo.ID, True);
      AOrderedJsonPaths := AOrderedJsonPaths + [LPath];
    end;
  finally
    LSeenIds.Free;
  end;
end;

end.

{ ============================================================================
  DeepVoiceInput - Official Universal Offline Voice Input C-ABI 1.2 DLL Plugin

  Gate 0:
  1. 复用检查：现有最近邻是 Examples/PluginExample/SampleTaskDll.dpr（纯 C-ABI 1.2
     双阶段缓冲模板）、Core/DeepBase.VoiceInput.Engine.pas 与
     Features/DeepBase.VoiceInput.ModelFetcher.pas。
  2. 不复用理由：SampleTaskDll 仅为演示模板，不含 SenseVoice/SAPI 离线识别与
     HTTP-Range 模型续传动作；本插件按 WO-20261230-DEEPBASE-VOICE-PLUGIN 封装为
     独立可签名的官方通用动态库，供全系软件按需加载与热启停。
  3. 落位：DeepBase/Examples/VoiceInputPlugin/DeepVoiceInput.dpr（匹配 Examples/ 目录）。

  特性：
  - 纯 C-ABI 1.2，零 ShareMem、零 -LU 运行时包、零 VCL/FMX/Skia/FireDAC 依赖；
  - 严格两阶段输出缓冲缓存，保证带副作用调用（如 voice.fetch_model）仅执行一次；
  - 加载、初始化与空闲态零后台线程、零 onnxruntime.dll 提前加载。
  ============================================================================ }

library DeepVoiceInput;

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.JSON,
  System.NetEncoding,
  System.IOUtils,
  System.Hash,
  DeepBase.Plugins.CAbi in '..\..\Core\DeepBase.Plugins.CAbi.pas',
  DeepBase.Plugins.Verifier in '..\..\Core\DeepBase.Plugins.Verifier.pas',
  DeepBase.Plugin.OfficialKeys in '..\..\Core\DeepBase.Plugin.OfficialKeys.pas',
  DeepBase.VoiceInput.Engine in '..\..\Core\DeepBase.VoiceInput.Engine.pas',
  DeepBase.VoiceInput.ModelFetcher in '..\..\Features\DeepBase.VoiceInput.ModelFetcher.pas',
  DeepBase.IoC in '..\..\Core\DeepBase.IoC.pas',
  DeepBase.Inference.Service in '..\..\Features\DeepBase.Inference.Service.pas',
  DeepBase.Inference.IoC in '..\..\Features\DeepBase.Inference.IoC.pas',
  DeepBase.Speech.Types in '..\..\Features\DeepBase.Speech.Types.pas',
  DeepBase.Speech.ASR.SenseVoice in '..\..\Features\DeepBase.Speech.ASR.SenseVoice.pas',
  DeepBase.Speech.ASR.SAPI in '..\..\Features\DeepBase.Speech.ASR.SAPI.pas';

const
  PLUGIN_ID_STR = '{4C8E2F1A-7B63-4D52-9E0A-1F3B5D7C9A2E}';
  PLUGIN_NAME   = 'DeepVoiceInput';
  PLUGIN_VER    = '1.0.0';

type
  TVoicePluginInstance = class
  private
    FLock: TCriticalSection;
    FInitialized: Boolean;
    FCallCount: UInt64;
    FErrorCount: UInt64;
    FLastError: string;
    FHasHostApi: Boolean;
    FHostApi: dbp_host_api;
    FHasPendingResp: Boolean;
    FPendingReqBytes: TBytes;
    FPendingResp: TBytes;
    FInferenceInitTried: Boolean;
    FOnnxLoaded: Boolean;
    FIoCContainer: TIoCContainer;
    FSenseVoice: TDeepBaseSenseVoiceASR;
    FFetcher: TDeepBaseSharedModelFetcher;

    procedure HostLog(ALevel: Int32; const AMsg: string);
    function EnsureOnnxLoaded(const AModelDir: string): Boolean;
    function EnsureSenseVoiceReady(const AOverrideDir: string; out AError: string): Boolean;
    function TranscribePcm16(const APCM16: TBytes; ASampleRate: Integer;
      AAllowHighAccuracy: Boolean; const AModelDir: string;
      out AEngineName, AError: string; out AUsedFallback: Boolean): string;
    function RecognizeViaSapi(const APCM16: TBytes; ASampleRate: Integer;
      out AError: string): string;
    function HandlePing(ARespObj: TJSONObject): Int32;
    function HandleCapabilities(ARespObj: TJSONObject): Int32;
    function HandleModelStatus(AReqObj, ARespObj: TJSONObject): Int32;
    function HandleTranscribe(AReqObj, ARespObj: TJSONObject): Int32;
    function HandleFetchModel(AReqObj, ARespObj: TJSONObject): Int32;
  public
    constructor Create;
    destructor Destroy; override;
    function Execute(const AReqBytes: TBytes; out ARespBytes: TBytes): Int32;
  end;

function WriteOutBytes(const ABytes: TBytes; AOut: Pdbp_out_buffer): Int32;
var
  LLen: Integer;
begin
  if AOut = nil then
    Exit(DBP_ERR_INVALID_INPUT);
  LLen := Length(ABytes);
  if LLen = 0 then
    Exit(0);
  if (AOut^.data = nil) or (AOut^.capacity < UInt32(LLen)) then
    Exit(Int32(LLen));
  Move(ABytes[0], AOut^.data^, LLen);
  Result := Int32(LLen);
end;

function WriteOutUtf8(const AText: string; AOut: Pdbp_out_buffer): Int32;
begin
  Result := WriteOutBytes(TEncoding.UTF8.GetBytes(AText), AOut);
end;

{ TVoicePluginInstance }

constructor TVoicePluginInstance.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TVoicePluginInstance.Destroy;
begin
  if Assigned(FFetcher) then
    FFetcher.Abort;
  FreeAndNil(FFetcher);
  FreeAndNil(FSenseVoice);
  FreeAndNil(FIoCContainer);
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TVoicePluginInstance.HostLog(ALevel: Int32; const AMsg: string);
var
  LBytes: TBytes;
  LBuf: dbp_buffer;
begin
  if (not FHasHostApi) or (not Assigned(FHostApi.log)) then
    Exit;
  LBytes := TEncoding.UTF8.GetBytes(AMsg);
  LBuf.data := nil;
  LBuf.length := Length(LBytes);
  if LBuf.length > 0 then
    LBuf.data := @LBytes[0];
  FHostApi.log(FHostApi.user_ctx, ALevel, @LBuf);
end;

type
  TWinTrustFileInfo = record
    cbStruct: DWORD;
    pcwszFilePath: PWideChar;
    hFile: THandle;
    pgKnownSubject: PGUID;
  end;

  TWinTrustData = record
    cbStruct: DWORD;
    pPolicyCallbackData: Pointer;
    pSIPClientData: Pointer;
    dwUIChoice: DWORD;
    fdwRevocationChecks: DWORD;
    dwUnionChoice: DWORD;
    pFile: ^TWinTrustFileInfo;
    dwStateAction: DWORD;
    hWVTStateData: THandle;
    pwszURLReference: PWideChar;
    dwProvFlags: DWORD;
    dwUIContext: DWORD;
    pSignatureSettings: Pointer;
  end;

function WinVerifyTrust(hwnd: THandle; pgActionID: PGUID; pWVTData: Pointer): LONG; stdcall;
  external 'wintrust.dll' name 'WinVerifyTrust';

function ComputeLockedHandleSha256(ALockedHandle: THandle): string;
var
  LSha: THashSHA2;
  LBuf: array[0..65535] of Byte;
  LRead: DWORD;
  LZero: Int64;
  LNewPos: Int64;
begin
  Result := '';
  LZero := 0;
  if not SetFilePointerEx(ALockedHandle, LZero, @LNewPos, FILE_BEGIN) then
    Exit;
  LSha := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  repeat
    LRead := 0;
    if not ReadFile(ALockedHandle, LBuf[0], SizeOf(LBuf), LRead, nil) then
      Exit;
    if LRead > 0 then
      LSha.Update(LBuf[0], LRead);
  until LRead = 0;
  SetFilePointerEx(ALockedHandle, LZero, @LNewPos, FILE_BEGIN);
  Result := LowerCase(LSha.HashAsString);
end;

function VerifyLockedOnnxTrust(const APath: string; ALockedHandle: THandle;
  out AReason: string): Boolean;
const
  WINTRUST_ACTION_GENERIC_VERIFY_V2: TGUID = '{00AAC56B-CD44-11d0-8CC2-00C04FC295EE}';
  WTD_UI_NONE = 2;
  WTD_REVOKE_NONE = 0;
  WTD_CHOICE_FILE = 1;
  WTD_STATEACTION_VERIFY = 1;
  WTD_STATEACTION_CLOSE = 2;
  WTD_CACHE_ONLY_URL_RETRIEVAL = $00001000;
  FILE_FLAG_OPEN_REPARSE_POINT_VAL = $00200000;
var
  LFileInfo: TWinTrustFileInfo;
  LData: TWinTrustData;
  LAction: TGUID;
  LWvtRc: LONG;
  LManifestPath, LHandleSha, LDiskSha: string;
  LVerifier: TSignedManifestDllTrustVerifier;
begin
  Result := False;
  AReason := '';

  // Anchor A: Windows embedded Authenticode verified on locked handle (offline-safe cache-only).
  FillChar(LFileInfo, SizeOf(LFileInfo), 0);
  LFileInfo.cbStruct := SizeOf(LFileInfo);
  LFileInfo.pcwszFilePath := PWideChar(APath);
  LFileInfo.hFile := ALockedHandle;

  FillChar(LData, SizeOf(LData), 0);
  LData.cbStruct := SizeOf(LData);
  LData.dwUIChoice := WTD_UI_NONE;
  LData.fdwRevocationChecks := WTD_REVOKE_NONE;
  LData.dwUnionChoice := WTD_CHOICE_FILE;
  LData.pFile := @LFileInfo;
  LData.dwStateAction := WTD_STATEACTION_VERIFY;
  LData.dwProvFlags := WTD_CACHE_ONLY_URL_RETRIEVAL;

  LAction := WINTRUST_ACTION_GENERIC_VERIFY_V2;
  try
    LWvtRc := WinVerifyTrust(THandle(INVALID_HANDLE_VALUE), @LAction, @LData);
  finally
    LData.dwStateAction := WTD_STATEACTION_CLOSE;
    WinVerifyTrust(THandle(INVALID_HANDLE_VALUE), @LAction, @LData);
  end;
  if LWvtRc = 0 then
    Exit(True);

  // Anchor B: Official DeepKit RSA-2048 JCS signed plugins.manifest.json in the same dir.
  LManifestPath := TPath.Combine(ExtractFileDir(APath), 'plugins.manifest.json');
  if TFile.Exists(LManifestPath) and
     (not TDeepBaseSharedModelFetcher.HasReparsePointOnPathOrAncestors(LManifestPath)) then
  begin
    LHandleSha := ComputeLockedHandleSha256(ALockedHandle);
    if LHandleSha <> '' then
    begin
      LVerifier := TSignedManifestDllTrustVerifier.Create(LManifestPath, 1);
      try
        LVerifier.ExpectedKeyUsage := 'plugin_official_bundle';
        LVerifier.AddTrustedKey(DEEPKIT_OFFICIAL_PLUGIN_KEY_ID, DEEPKIT_OFFICIAL_PLUGIN_PUB_PEM);
        if LVerifier.VerifyDllTrust(APath, AReason) then
        begin
          LDiskSha := LowerCase(TDeepBaseSharedModelFetcher.ComputeFileSha256(APath));
          if SameText(LHandleSha, LDiskSha) then
            Exit(True);
          AReason := 'onnxruntime.dll hash changed during verification';
        end;
      finally
        LVerifier.Free;
      end;
    end;
  end;

  if AReason = '' then
    AReason := Format('onnxruntime.dll failed Authenticode (0x%x) and no signed official manifest matched',
      [Cardinal(LWvtRc)]);
end;

function TVoicePluginInstance.EnsureOnnxLoaded(const AModelDir: string): Boolean;
var
  LPath, LReason: string;
  LHFile: THandle;
  LInfo: TByHandleFileInformation;
  LHandle: HMODULE;
begin
  if FOnnxLoaded then
    Exit(True);
  LHandle := GetModuleHandleW('onnxruntime.dll');
  if LHandle <> 0 then
  begin
    FOnnxLoaded := True;
    Exit(True);
  end;
  LPath := TVoiceInputEngine.FindOnnxRuntimePath('', AModelDir);
  if (LPath <> '') and TFile.Exists(LPath) then
  begin
    if TDeepBaseSharedModelFetcher.HasReparsePointOnPathOrAncestors(LPath) then
    begin
      HostLog(2, 'Rejected onnxruntime.dll with reparse point: ' + LPath);
      Exit(False);
    end;
    LHFile := CreateFileW(PChar(LPath), GENERIC_READ, FILE_SHARE_READ, nil,
      OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT_VAL, 0);
    if LHFile = INVALID_HANDLE_VALUE then
    begin
      HostLog(2, Format('Failed to open onnxruntime.dll safely (err=%d)', [GetLastError]));
      Exit(False);
    end;
    try
      if (not GetFileInformationByHandle(LHFile, LInfo)) or
         ((LInfo.dwFileAttributes and (FILE_ATTRIBUTE_DIRECTORY or FILE_ATTRIBUTE_REPARSE_POINT)) <> 0) then
      begin
        HostLog(2, 'Rejected onnxruntime.dll directory/reparse handle');
        Exit(False);
      end;
      if not VerifyLockedOnnxTrust(LPath, LHFile, LReason) then
      begin
        HostLog(2, 'Rejected untrusted onnxruntime.dll: ' + LReason);
        Exit(False);
      end;
      LHandle := LoadLibraryExW(PChar(LPath), 0,
        $00000100 or $00000800); // LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR or LOAD_LIBRARY_SEARCH_SYSTEM32
      if LHandle <> 0 then
      begin
        FOnnxLoaded := True;
        Exit(True);
      end;
    finally
      CloseHandle(LHFile);
    end;
  end;
  Result := False;
end;

function TVoicePluginInstance.EnsureSenseVoiceReady(const AOverrideDir: string;
  out AError: string): Boolean;
var
  LModelDir: string;
begin
  AError := '';
  if Assigned(FSenseVoice) and FSenseVoice.IsAvailable then
    Exit(True);

  LModelDir := TVoiceInputEngine.FindSenseVoiceModelDir('', AOverrideDir);
  if LModelDir = '' then
  begin
    AError := '未找到离线 SenseVoice 模型';
    Exit(False);
  end;

  if not FInferenceInitTried then
  begin
    FInferenceInitTried := True;
    if not EnsureOnnxLoaded(LModelDir) then
    begin
      AError := '未找到 onnxruntime.dll';
      Exit(False);
    end;
    if not TInferenceService.IsReady then
    begin
      try
        if FIoCContainer = nil then
          FIoCContainer := TIoCContainer.Create;
        TInferenceIoCRegistration.RegisterAll(FIoCContainer);
      except
        on E: Exception do
        begin
          AError := '推理运行时初始化失败：' + E.Message;
          Exit(False);
        end;
      end;
    end;
  end;

  if not TInferenceService.IsReady then
  begin
    AError := '推理服务尚未就绪';
    Exit(False);
  end;

  if FSenseVoice = nil then
  begin
    FSenseVoice := TDeepBaseSenseVoiceASR.Create;
    FSenseVoice.ModelDir := LModelDir;
  end;

  if not FSenseVoice.IsAvailable then
  begin
    FSenseVoice.CheckStatus(AError);
    if AError = '' then
      AError := 'SenseVoice 初始化未完成';
    Exit(False);
  end;
  Result := True;
end;

function TVoicePluginInstance.RecognizeViaSapi(const APCM16: TBytes;
  ASampleRate: Integer; out AError: string): string;
var
  LWavPath: string;
  LWavBytes: TBytes;
  LSapi: TDeepBaseSAPIASR;
begin
  Result := '';
  AError := '';
  if ASampleRate <= 0 then
    ASampleRate := VOICE_SAMPLE_RATE;
  LWavPath := TPath.Combine(TPath.GetTempPath,
    Format('deepvoice_plugin_%d_%d.wav', [GetCurrentThreadId, GetTickCount64]));
  LSapi := nil;
  try
    try
      LWavBytes := TVoiceInputEngine.BuildWavBytes(APCM16, ASampleRate);
      TFile.WriteAllBytes(LWavPath, LWavBytes);
      LSapi := TDeepBaseSAPIASR.Create;
      Result := Trim(LSapi.RecognizeWavFile(LWavPath, 15000));
      if Result = '' then
        AError := '系统语音识别未返回内容';
    except
      on E: Exception do
        AError := '系统语音识别不可用：' + E.Message;
    end;
  finally
    FreeAndNil(LSapi);
    try
      if TFile.Exists(LWavPath) then
        TFile.Delete(LWavPath);
    except
    end;
  end;
end;

function TVoicePluginInstance.TranscribePcm16(const APCM16: TBytes;
  ASampleRate: Integer; AAllowHighAccuracy: Boolean; const AModelDir: string;
  out AEngineName, AError: string; out AUsedFallback: Boolean): string;
var
  LAudio: TSpeechAudioData;
  LOpts: TSpeechRecognitionOptions;
  LRes: TSpeechRecognitionResult;
  LSvErr, LSapiErr: string;
begin
  Result := '';
  AEngineName := '';
  AError := '';
  AUsedFallback := False;

  if Length(APCM16) = 0 then
  begin
    AError := '音频数据为空';
    Exit;
  end;
  if ASampleRate <= 0 then
    ASampleRate := VOICE_SAMPLE_RATE;

  LSvErr := '';
  if AAllowHighAccuracy and EnsureSenseVoiceReady(AModelDir, LSvErr) then
  begin
    try
      LAudio := TSpeechAudioData.FromPCM16(APCM16, ASampleRate);
      LOpts := TSpeechRecognitionOptions.Default;
      LOpts.Language := 'auto';
      LRes := FSenseVoice.Recognize(LAudio, LOpts);
      if LRes.Success then
      begin
        AEngineName := 'SenseVoice';
        AUsedFallback := False;
        Exit(Trim(LRes.Text));
      end;
      LSvErr := LRes.ErrorMessage;
    except
      on E: Exception do
        LSvErr := E.Message;
    end;
  end;

  Result := RecognizeViaSapi(APCM16, ASampleRate, LSapiErr);
  AEngineName := 'SAPI';
  AUsedFallback := True;
  if (Result = '') and (LSapiErr <> '') then
  begin
    if (not AAllowHighAccuracy) then
      AError := LSapiErr
    else if LSvErr <> '' then
      AError := '离线识别失败：' + LSvErr
    else
      AError := LSapiErr;
  end;
end;

function TVoicePluginInstance.HandlePing(ARespObj: TJSONObject): Int32;
begin
  ARespObj.AddPair('ok', TJSONBool.Create(True));
  ARespObj.AddPair('plugin', PLUGIN_NAME);
  ARespObj.AddPair('version', PLUGIN_VER);
  ARespObj.AddPair('abi', '1.2');
  ARespObj.AddPair('calls', TJSONNumber.Create(Int64(FCallCount)));
  Result := DBP_OK;
end;

function TVoicePluginInstance.HandleCapabilities(ARespObj: TJSONObject): Int32;
var
  LEngines: TJSONArray;
begin
  LEngines := TJSONArray.Create;
  LEngines.Add('sensevoice');
  LEngines.Add('sapi');
  ARespObj.AddPair('ok', TJSONBool.Create(True));
  ARespObj.AddPair('engines', LEngines);
  ARespObj.AddPair('sample_rate', TJSONNumber.Create(VOICE_SAMPLE_RATE));
  ARespObj.AddPair('portable_mode', TJSONBool.Create(TVoiceInputEngine.IsPortableModeActive));
  ARespObj.AddPair('shared_model_dir', TVoiceInputEngine.ResolveSharedModelDir);
  Result := DBP_OK;
end;

function TVoicePluginInstance.HandleModelStatus(AReqObj, ARespObj: TJSONObject): Int32;
var
  LOverride, LModelDir, LOnnxPath, LAllowedDir: string;
begin
  LOverride := '';
  AReqObj.TryGetValue<string>('model_dir', LOverride);
  LAllowedDir := ExcludeTrailingPathDelimiter(TPath.GetFullPath(TVoiceInputEngine.ResolveSharedModelDir));
  if Trim(LOverride) <> '' then
  begin
    if (not SameText(ExcludeTrailingPathDelimiter(TPath.GetFullPath(LOverride)), LAllowedDir)) or
       TDeepBaseSharedModelFetcher.HasReparsePointOnPathOrAncestors(LOverride) then
    begin
      FLastError := 'model_dir outside trusted shared model dir or contains reparse point';
      Inc(FErrorCount);
      Exit(DBP_ERR_INVALID_INPUT);
    end;
  end;
  LModelDir := TVoiceInputEngine.FindSenseVoiceModelDir('', LOverride);
  LOnnxPath := TVoiceInputEngine.FindOnnxRuntimePath('', LModelDir);
  ARespObj.AddPair('ok', TJSONBool.Create(True));
  ARespObj.AddPair('model_ready', TJSONBool.Create((LModelDir <> '') and (LOnnxPath <> '')));
  ARespObj.AddPair('model_dir', LModelDir);
  ARespObj.AddPair('onnx_present', TJSONBool.Create(LOnnxPath <> ''));
  ARespObj.AddPair('target_dir', TVoiceInputEngine.ResolveSharedModelDir);
  ARespObj.AddPair('portable_mode', TJSONBool.Create(TVoiceInputEngine.IsPortableModeActive));
  Result := DBP_OK;
end;

function TVoicePluginInstance.HandleTranscribe(AReqObj, ARespObj: TJSONObject): Int32;
var
  LB64, LModelDir, LText, LEngine, LErr: string;
  LRate: Integer;
  LAllowHi, LUsedFb: Boolean;
  LPcm: TBytes;
begin
  LB64 := '';
  AReqObj.TryGetValue<string>('pcm16_b64', LB64);
  if Trim(LB64) = '' then
  begin
    FLastError := 'Missing pcm16_b64';
    Inc(FErrorCount);
    Exit(DBP_ERR_INVALID_INPUT);
  end;
  try
    LPcm := TNetEncoding.Base64.DecodeStringToBytes(LB64);
  except
    on E: Exception do
    begin
      FLastError := 'Invalid base64 audio: ' + E.Message;
      Inc(FErrorCount);
      Exit(DBP_ERR_INVALID_INPUT);
    end;
  end;
  LRate := VOICE_SAMPLE_RATE;
  AReqObj.TryGetValue<Integer>('sample_rate', LRate);
  LAllowHi := False; // Fail-closed: caller must explicitly authorize high-accuracy mode
  AReqObj.TryGetValue<Boolean>('allow_high_accuracy', LAllowHi);
  LModelDir := '';
  AReqObj.TryGetValue<string>('model_dir', LModelDir);
  if Trim(LModelDir) <> '' then
  begin
    if (not SameText(ExcludeTrailingPathDelimiter(TPath.GetFullPath(LModelDir)),
         ExcludeTrailingPathDelimiter(TPath.GetFullPath(TVoiceInputEngine.ResolveSharedModelDir)))) or
       TDeepBaseSharedModelFetcher.HasReparsePointOnPathOrAncestors(LModelDir) then
    begin
      FLastError := 'model_dir outside trusted shared model dir or contains reparse point';
      Inc(FErrorCount);
      Exit(DBP_ERR_INVALID_INPUT);
    end;
  end;

  LText := TranscribePcm16(LPcm, LRate, LAllowHi, LModelDir, LEngine, LErr, LUsedFb);
  ARespObj.AddPair('ok', TJSONBool.Create(LErr = ''));
  ARespObj.AddPair('text', LText);
  ARespObj.AddPair('engine', LEngine);
  ARespObj.AddPair('fallback_used', TJSONBool.Create(LUsedFb));
  if LErr <> '' then
    ARespObj.AddPair('error', LErr);
  Result := DBP_OK;
end;

function TVoicePluginInstance.HandleFetchModel(AReqObj, ARespObj: TJSONObject): Int32;
var
  LTargetDir: string;
  LArr: TJSONArray;
  LItem: TJSONObject;
  LSpecs: TArray<TModelAssetSpec>;
  LRes: TModelFetchResult;
  I: Integer;
begin
  LTargetDir := '';
  AReqObj.TryGetValue<string>('target_dir', LTargetDir);
  if Trim(LTargetDir) <> '' then
  begin
    if (not SameText(ExcludeTrailingPathDelimiter(TPath.GetFullPath(LTargetDir)),
         ExcludeTrailingPathDelimiter(TPath.GetFullPath(TVoiceInputEngine.ResolveSharedModelDir)))) or
       TDeepBaseSharedModelFetcher.HasReparsePointOnPathOrAncestors(LTargetDir) then
    begin
      FLastError := 'target_dir outside trusted shared model dir or contains reparse point';
      Inc(FErrorCount);
      Exit(DBP_ERR_INVALID_INPUT);
    end;
  end;
  if not AReqObj.TryGetValue<TJSONArray>('assets', LArr) or (LArr = nil) or (LArr.Count = 0) then
  begin
    FLastError := 'assets array is required for voice.fetch_model';
    Inc(FErrorCount);
    Exit(DBP_ERR_INVALID_INPUT);
  end;

  SetLength(LSpecs, LArr.Count);
  for I := 0 to LArr.Count - 1 do
  begin
    if not (LArr.Items[I] is TJSONObject) then
    begin
      FLastError := 'Invalid asset entry in voice.fetch_model';
      Inc(FErrorCount);
      Exit(DBP_ERR_INVALID_INPUT);
    end;
    LItem := TJSONObject(LArr.Items[I]);
    LSpecs[I] := Default(TModelAssetSpec);
    LItem.TryGetValue<string>('file_name', LSpecs[I].FileName);
    LItem.TryGetValue<string>('url', LSpecs[I].Url);
    LItem.TryGetValue<string>('sha256', LSpecs[I].ExpectedSha256);
    LItem.TryGetValue<Int64>('bytes', LSpecs[I].ExpectedBytes);
  end;

  if FFetcher = nil then
    FFetcher := TDeepBaseSharedModelFetcher.Create;
  FFetcher.ResetAbort;
  HostLog(1, 'DeepVoiceInput voice.fetch_model started');
  LRes := FFetcher.FetchAssets(LTargetDir, LSpecs, nil);

  ARespObj.AddPair('ok', TJSONBool.Create(LRes.Success));
  ARespObj.AddPair('target_dir', LRes.TargetDir);
  ARespObj.AddPair('files_verified', TJSONNumber.Create(LRes.FilesVerified));
  ARespObj.AddPair('resumed_bytes', TJSONNumber.Create(LRes.ResumedBytes));
  ARespObj.AddPair('aborted', TJSONBool.Create(LRes.Aborted));
  if LRes.ErrorMessage <> '' then
    ARespObj.AddPair('error', LRes.ErrorMessage);
  Result := DBP_OK;
end;

function TVoicePluginInstance.Execute(const AReqBytes: TBytes;
  out ARespBytes: TBytes): Int32;
var
  LReqText, LAction: string;
  LRoot: TJSONValue;
  LReqObj, LRespObj: TJSONObject;
begin
  ARespBytes := nil;
  FLastError := '';
  Inc(FCallCount);

  LReqText := TEncoding.UTF8.GetString(AReqBytes);
  LRoot := TJSONObject.ParseJSONValue(LReqText);
  if (LRoot = nil) or (not (LRoot is TJSONObject)) then
  begin
    LRoot.Free;
    Inc(FErrorCount);
    FLastError := 'Request must be a UTF-8 JSON object';
    Exit(DBP_ERR_INVALID_INPUT);
  end;

  LRespObj := TJSONObject.Create;
  try
    LReqObj := TJSONObject(LRoot);
    LAction := '';
    LReqObj.TryGetValue<string>('action', LAction);

    if SameText(LAction, 'voice.ping') then
      Result := HandlePing(LRespObj)
    else if SameText(LAction, 'voice.capabilities') then
      Result := HandleCapabilities(LRespObj)
    else if SameText(LAction, 'voice.model_status') then
      Result := HandleModelStatus(LReqObj, LRespObj)
    else if SameText(LAction, 'voice.transcribe_pcm16') then
      Result := HandleTranscribe(LReqObj, LRespObj)
    else if SameText(LAction, 'voice.fetch_model') then
      Result := HandleFetchModel(LReqObj, LRespObj)
    else
    begin
      Inc(FErrorCount);
      FLastError := 'Unknown action: ' + LAction;
      Exit(DBP_ERR_INVALID_INPUT);
    end;

    if Result = DBP_OK then
      ARespBytes := TEncoding.UTF8.GetBytes(LRespObj.ToJSON);
  finally
    LRespObj.Free;
    LRoot.Free;
  end;
end;

{ ============================ C ABI 导出函数 ================================ }

function dbp_get_abi: dbp_abi_info; stdcall;
begin
  Result.major := DBP_ABI_MAJOR;
  Result.minor := DBP_ABI_MINOR;
end;

function dbp_create(const AConfig: Pdbp_buffer): dbp_plugin_handle; stdcall;
begin
  try
    Result := Pointer(TVoicePluginInstance.Create);
  except
    Result := nil;
  end;
end;

procedure dbp_destroy(AHandle: dbp_plugin_handle); stdcall;
begin
  if AHandle <> nil then
    try
      TVoicePluginInstance(AHandle).Free;
    except
    end;
end;

function dbp_set_host_api(AHandle: dbp_plugin_handle;
  const AApi: Pdbp_host_api): Int32; stdcall;
var
  LInst: TVoicePluginInstance;
begin
  try
    if (AHandle = nil) or (AApi = nil) or (AApi^.struct_size < SizeOf(dbp_host_api)) then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TVoicePluginInstance(AHandle);
    LInst.FHostApi := AApi^;
    LInst.FHasHostApi := True;
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_initialize(AHandle: dbp_plugin_handle;
  const AConfig: Pdbp_buffer): Int32; stdcall;
var
  LInst: TVoicePluginInstance;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TVoicePluginInstance(AHandle);
    LInst.FInitialized := True;
    LInst.HostLog(1, 'DeepVoiceInput initialized (lazy mode, zero background threads)');
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_shutdown(AHandle: dbp_plugin_handle): Int32; stdcall;
var
  LInst: TVoicePluginInstance;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TVoicePluginInstance(AHandle);
    if Assigned(LInst.FFetcher) then
      LInst.FFetcher.Abort;
    LInst.FLock.Enter;
    try
      FreeAndNil(LInst.FSenseVoice);
      FreeAndNil(LInst.FIoCContainer);
      LInst.FPendingResp := nil;
      LInst.FHasPendingResp := False;
      LInst.FInitialized := False;
    finally
      LInst.FLock.Leave;
    end;
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_reload_config(AHandle: dbp_plugin_handle;
  const AConfig: Pdbp_buffer): Int32; stdcall;
begin
  if AHandle = nil then
    Exit(DBP_ERR_INVALID_INPUT);
  Result := DBP_OK;
end;

function dbp_get_metadata(AHandle: dbp_plugin_handle;
  AOut: Pdbp_out_buffer): Int32; stdcall;
var
  LMeta: string;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LMeta :=
      '{"id":"' + PLUGIN_ID_STR + '",' +
      '"name":"' + PLUGIN_NAME + '",' +
      '"version":"' + PLUGIN_VER + '",' +
      '"author":"DeepKit",' +
      '"description":"Official universal offline voice input C-ABI 1.2 plugin (SenseVoice + SAPI fallback)",' +
      '"min_deepbase_version":"0.3",' +
      '"capabilities":["invoke","host_api","voice_input"]}';
    Result := WriteOutUtf8(LMeta, AOut);
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_get_health(AHandle: dbp_plugin_handle;
  AOut: Pdbp_health_info): Int32; stdcall;
var
  LInst: TVoicePluginInstance;
  LErrUtf8: TBytes;
  LCopyLen: Integer;
begin
  try
    if (AHandle = nil) or (AOut = nil) then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TVoicePluginInstance(AHandle);
    FillChar(AOut^, SizeOf(dbp_health_info), 0);
    if LInst.FInitialized then
      AOut^.is_healthy := 1
    else
      AOut^.is_healthy := 0;
    AOut^.request_count := LInst.FCallCount;
    AOut^.error_count := LInst.FErrorCount;
    if LInst.FLastError <> '' then
    begin
      LErrUtf8 := TEncoding.UTF8.GetBytes(LInst.FLastError);
      LCopyLen := Length(LErrUtf8);
      if LCopyLen > 255 then
        LCopyLen := 255;
      if LCopyLen > 0 then
        Move(LErrUtf8[0], AOut^.error_message[0], LCopyLen);
    end;
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_get_last_error(AHandle: dbp_plugin_handle;
  AOut: Pdbp_out_buffer): Int32; stdcall;
var
  LInst: TVoicePluginInstance;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TVoicePluginInstance(AHandle);
    LInst.FLock.Enter;
    try
      Result := WriteOutUtf8(LInst.FLastError, AOut);
    finally
      LInst.FLock.Leave;
    end;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

procedure dbp_free_buffer(APtr: Pointer); stdcall;
begin
  // Two-phase host-allocated buffers only; foreign pointers are no-ops.
end;

function dbp_invoke(AHandle: dbp_plugin_handle; const ARequest: Pdbp_buffer;
  AOut: Pdbp_out_buffer): Int32; stdcall;
var
  LInst: TVoicePluginInstance;
  LReqBytes, LRespBytes: TBytes;
  LCode: Int32;
begin
  try
    if (AHandle = nil) or (ARequest = nil) or (AOut = nil) then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TVoicePluginInstance(AHandle);
    if (ARequest^.data = nil) or (ARequest^.length = 0) then
    begin
      LInst.FLock.Enter;
      try
        LInst.FLastError := 'Empty request buffer';
      finally
        LInst.FLock.Leave;
      end;
      Exit(DBP_ERR_INVALID_INPUT);
    end;

    LInst.FLock.Enter;
    try
      if (AOut^.data <> nil) and LInst.FHasPendingResp and
         (Length(LInst.FPendingReqBytes) = Integer(ARequest^.length)) and
         ((ARequest^.length = 0) or CompareMem(@LInst.FPendingReqBytes[0], ARequest^.data, ARequest^.length)) then
      begin
        Result := WriteOutBytes(LInst.FPendingResp, AOut);
        if (Result >= 0) and (UInt32(Result) <= AOut^.capacity) then
        begin
          LInst.FPendingResp := nil;
          LInst.FPendingReqBytes := nil;
          LInst.FHasPendingResp := False;
        end;
        Exit;
      end;

      SetLength(LReqBytes, ARequest^.length);
      Move(ARequest^.data^, LReqBytes[0], ARequest^.length);

      LInst.FPendingResp := nil;
      LInst.FPendingReqBytes := nil;
      LInst.FHasPendingResp := False;
      LCode := LInst.Execute(LReqBytes, LRespBytes);
      if LCode <> DBP_OK then
        Exit(LCode);

      if (AOut^.data = nil) or (AOut^.capacity < UInt32(Length(LRespBytes))) then
      begin
        LInst.FPendingReqBytes := Copy(LReqBytes);
        LInst.FPendingResp := LRespBytes;
        LInst.FHasPendingResp := True;
        Exit(Int32(Length(LRespBytes)));
      end;

      Result := WriteOutBytes(LRespBytes, AOut);
    finally
      LInst.FLock.Leave;
    end;
  except
    on E: Exception do
    begin
      if AHandle <> nil then
      begin
        LInst := TVoicePluginInstance(AHandle);
        LInst.FLock.Enter;
        try
          LInst.FLastError := E.Message;
        finally
          LInst.FLock.Leave;
        end;
      end;
      Result := DBP_ERR_INTERNAL;
    end;
  end;
end;

exports
  dbp_get_abi,
  dbp_create,
  dbp_destroy,
  dbp_set_host_api,
  dbp_initialize,
  dbp_shutdown,
  dbp_reload_config,
  dbp_get_metadata,
  dbp_get_health,
  dbp_get_last_error,
  dbp_free_buffer,
  dbp_invoke;

begin
end.

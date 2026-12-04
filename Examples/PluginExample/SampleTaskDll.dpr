{ ============================================================================
  SampleTaskDll - DeepBase 单 EXE 外部业务/任务 DLL 插件模板（纯 C ABI 1.2）

  特性：
  - 零 ShareMem、零 -LU 运行时包依赖，单 EXE 静态宿主可直接加载与卸载；
  - 严格遵守 include/deepbase_plugins_c.h 纯 C 数据面契约（dbp_* stdcall）；
  - 演示：初始化/关闭、元数据声明、dbp_invoke 业务分发、ABI 1.2 宿主回调
    （写宿主日志、按 PluginID 隔离读写配置、调用宿主服务）。

  编译（Win64，从仓库根目录）：
    dcc64 -B -Q -UCore -EOutput Examples\PluginExample\SampleTaskDll.dpr
  ============================================================================ }

library SampleTaskDll;

uses
  System.SysUtils,
  System.SyncObjs,
  System.JSON,
  DeepBase.Plugins.CAbi in '..\..\Core\DeepBase.Plugins.CAbi.pas';

const
  PLUGIN_ID_STR = '{A1B2C3D4-E5F6-4789-ABCD-1234567890EF}';
  PLUGIN_NAME   = 'SampleTaskDll';
  PLUGIN_VER    = '1.0.0';

type
  TSampleTaskInstance = class
  private
    FLock: TCriticalSection;
    FInitialized: Boolean;
    FCallCount: UInt64;
    FErrorCount: UInt64;
    FLastError: string;
    FHasHostApi: Boolean;
    FHostApi: dbp_host_api;
    FHasPendingResp: Boolean;
    FPendingResp: TBytes;
    procedure HostLog(ALevel: Int32; const AMsg: string);
    function HostSetConfig(const AKey, AValue: string): Int32;
    function HostGetConfig(const AKey: string; out AValue: string): Int32;
    function HostCallService(const AServiceId: string; const AReq: TBytes;
      out AResp: TBytes): Int32;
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

{ TSampleTaskInstance }

constructor TSampleTaskInstance.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TSampleTaskInstance.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

procedure TSampleTaskInstance.HostLog(ALevel: Int32; const AMsg: string);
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

function TSampleTaskInstance.HostSetConfig(const AKey, AValue: string): Int32;
var
  LKeyBytes, LValBytes: TBytes;
  LKeyBuf, LValBuf: dbp_buffer;
begin
  if (not FHasHostApi) or (not Assigned(FHostApi.set_config)) then
    Exit(DBP_ERR_INVALID_INPUT);
  LKeyBytes := TEncoding.UTF8.GetBytes(AKey);
  LValBytes := TEncoding.UTF8.GetBytes(AValue);
  LKeyBuf.data := nil;
  LKeyBuf.length := Length(LKeyBytes);
  if LKeyBuf.length > 0 then
    LKeyBuf.data := @LKeyBytes[0];
  LValBuf.data := nil;
  LValBuf.length := Length(LValBytes);
  if LValBuf.length > 0 then
    LValBuf.data := @LValBytes[0];
  Result := FHostApi.set_config(FHostApi.user_ctx, @LKeyBuf, @LValBuf);
end;

function TSampleTaskInstance.HostGetConfig(const AKey: string; out AValue: string): Int32;
var
  LKeyBytes, LOutBytes: TBytes;
  LKeyBuf: dbp_buffer;
  LOutBuf: dbp_out_buffer;
  LNeed: Int32;
begin
  AValue := '';
  if (not FHasHostApi) or (not Assigned(FHostApi.get_config)) then
    Exit(DBP_ERR_INVALID_INPUT);
  LKeyBytes := TEncoding.UTF8.GetBytes(AKey);
  LKeyBuf.data := nil;
  LKeyBuf.length := Length(LKeyBytes);
  if LKeyBuf.length > 0 then
    LKeyBuf.data := @LKeyBytes[0];

  LOutBuf.data := nil;
  LOutBuf.capacity := 0;
  LNeed := FHostApi.get_config(FHostApi.user_ctx, @LKeyBuf, @LOutBuf);
  if LNeed < 0 then
    Exit(LNeed);
  if LNeed = 0 then
    Exit(DBP_OK);

  SetLength(LOutBytes, LNeed);
  LOutBuf.data := @LOutBytes[0];
  LOutBuf.capacity := LNeed;
  LNeed := FHostApi.get_config(FHostApi.user_ctx, @LKeyBuf, @LOutBuf);
  if LNeed < 0 then
    Exit(LNeed);
  if LNeed > 0 then
  begin
    if LNeed < Length(LOutBytes) then
      SetLength(LOutBytes, LNeed);
    AValue := TEncoding.UTF8.GetString(LOutBytes);
  end;
  Result := DBP_OK;
end;

function TSampleTaskInstance.HostCallService(const AServiceId: string;
  const AReq: TBytes; out AResp: TBytes): Int32;
var
  LSvcBytes: TBytes;
  LSvcBuf, LReqBuf: dbp_buffer;
  LOutBuf: dbp_out_buffer;
  LNeed: Int32;
begin
  AResp := nil;
  if (not FHasHostApi) or (not Assigned(FHostApi.call_host)) then
    Exit(DBP_ERR_INVALID_INPUT);

  LSvcBytes := TEncoding.UTF8.GetBytes(AServiceId);
  LSvcBuf.data := nil;
  LSvcBuf.length := Length(LSvcBytes);
  if LSvcBuf.length > 0 then
    LSvcBuf.data := @LSvcBytes[0];

  LReqBuf.data := nil;
  LReqBuf.length := Length(AReq);
  if LReqBuf.length > 0 then
    LReqBuf.data := @AReq[0];

  LOutBuf.data := nil;
  LOutBuf.capacity := 0;
  LNeed := FHostApi.call_host(FHostApi.user_ctx, @LSvcBuf, @LReqBuf, @LOutBuf);
  if LNeed < 0 then
    Exit(LNeed);
  if LNeed = 0 then
    Exit(DBP_OK);

  SetLength(AResp, LNeed);
  LOutBuf.data := @AResp[0];
  LOutBuf.capacity := LNeed;
  LNeed := FHostApi.call_host(FHostApi.user_ctx, @LSvcBuf, @LReqBuf, @LOutBuf);
  if LNeed < 0 then
  begin
    AResp := nil;
    Exit(LNeed);
  end;
  if LNeed < Length(AResp) then
    SetLength(AResp, LNeed);
  Result := DBP_OK;
end;

function TSampleTaskInstance.Execute(const AReqBytes: TBytes;
  out ARespBytes: TBytes): Int32;
var
  LReqText, LAction, LKey, LVal, LStored, LSvc, LPayload: string;
  LRoot: TJSONValue;
  LReqObj, LRespObj: TJSONObject;
  LCode: Int32;
  LHostResp: TBytes;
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

    if SameText(LAction, 'ping') then
    begin
      LRespObj.AddPair('ok', TJSONBool.Create(True));
      LRespObj.AddPair('plugin', PLUGIN_NAME);
      LRespObj.AddPair('version', PLUGIN_VER);
      LRespObj.AddPair('calls', TJSONNumber.Create(Int64(FCallCount)));
      Result := DBP_OK;
    end
    else if SameText(LAction, 'echo') then
    begin
      LVal := '';
      LReqObj.TryGetValue<string>('text', LVal);
      LRespObj.AddPair('ok', TJSONBool.Create(True));
      LRespObj.AddPair('echo', LVal);
      Result := DBP_OK;
    end
    else if SameText(LAction, 'config_roundtrip') then
    begin
      LKey := '';
      LVal := '';
      LReqObj.TryGetValue<string>('key', LKey);
      LReqObj.TryGetValue<string>('value', LVal);
      HostLog(1, 'SampleTaskDll config_roundtrip: ' + LKey);
      LCode := HostSetConfig(LKey, LVal);
      if LCode <> DBP_OK then
      begin
        LRespObj.AddPair('ok', TJSONBool.Create(False));
        LRespObj.AddPair('code', TJSONNumber.Create(LCode));
        Result := DBP_OK;
      end
      else
      begin
        LCode := HostGetConfig(LKey, LStored);
        LRespObj.AddPair('ok', TJSONBool.Create(LCode = DBP_OK));
        LRespObj.AddPair('stored', LStored);
        Result := DBP_OK;
      end;
    end
    else if SameText(LAction, 'config_read') then
    begin
      LKey := '';
      LReqObj.TryGetValue<string>('key', LKey);
      LCode := HostGetConfig(LKey, LStored);
      LRespObj.AddPair('ok', TJSONBool.Create(LCode = DBP_OK));
      LRespObj.AddPair('code', TJSONNumber.Create(LCode));
      LRespObj.AddPair('value', LStored);
      Result := DBP_OK;
    end
    else if SameText(LAction, 'call_host') then
    begin
      LSvc := '';
      LPayload := '';
      LReqObj.TryGetValue<string>('service', LSvc);
      LReqObj.TryGetValue<string>('payload', LPayload);
      LCode := HostCallService(LSvc, TEncoding.UTF8.GetBytes(LPayload), LHostResp);
      LRespObj.AddPair('ok', TJSONBool.Create(LCode = DBP_OK));
      LRespObj.AddPair('code', TJSONNumber.Create(LCode));
      if Length(LHostResp) > 0 then
        LRespObj.AddPair('host_resp', TEncoding.UTF8.GetString(LHostResp));
      Result := DBP_OK;
    end
    else if SameText(LAction, 'fail_internal') then
    begin
      Inc(FErrorCount);
      FLastError := 'Simulated internal task failure';
      Exit(DBP_ERR_INTERNAL);
    end
    else if SameText(LAction, 'fail_invalid') then
    begin
      Inc(FErrorCount);
      FLastError := 'Simulated invalid task input';
      Exit(DBP_ERR_INVALID_INPUT);
    end
    else
    begin
      Inc(FErrorCount);
      FLastError := 'Unknown action: ' + LAction;
      Exit(DBP_ERR_INVALID_INPUT);
    end;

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
    Result := Pointer(TSampleTaskInstance.Create);
  except
    Result := nil;
  end;
end;

procedure dbp_destroy(AHandle: dbp_plugin_handle); stdcall;
begin
  if AHandle <> nil then
    try
      TSampleTaskInstance(AHandle).Free;
    except
    end;
end;

function dbp_set_host_api(AHandle: dbp_plugin_handle;
  const AApi: Pdbp_host_api): Int32; stdcall;
var
  LInst: TSampleTaskInstance;
begin
  try
    if (AHandle = nil) or (AApi = nil) or (AApi^.struct_size < SizeOf(dbp_host_api)) then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TSampleTaskInstance(AHandle);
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
  LInst: TSampleTaskInstance;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TSampleTaskInstance(AHandle);
    LInst.FInitialized := True;
    LInst.HostLog(1, 'SampleTaskDll initialized');
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_shutdown(AHandle: dbp_plugin_handle): Int32; stdcall;
var
  LInst: TSampleTaskInstance;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TSampleTaskInstance(AHandle);
    LInst.HostLog(1, 'SampleTaskDll shutdown');
    LInst.FInitialized := False;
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
      '"author":"DeepBase",' +
      '"description":"Pure C-ABI business/task plugin template for single-EXE hosts",' +
      '"min_deepbase_version":"0.3",' +
      '"capabilities":["invoke","host_api"]}';
    Result := WriteOutUtf8(LMeta, AOut);
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_get_health(AHandle: dbp_plugin_handle;
  AOut: Pdbp_health_info): Int32; stdcall;
var
  LInst: TSampleTaskInstance;
  LErrUtf8: TBytes;
  LCopyLen: Integer;
begin
  try
    if (AHandle = nil) or (AOut = nil) then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TSampleTaskInstance(AHandle);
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
  LInst: TSampleTaskInstance;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TSampleTaskInstance(AHandle);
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
  // SampleTaskDll uses two-phase host-allocated buffers and never hands out
  // plugin-owned pointers; per deepbase_plugins_c.h, foreign pointers are no-ops.
end;

function dbp_invoke(AHandle: dbp_plugin_handle; const ARequest: Pdbp_buffer;
  AOut: Pdbp_out_buffer): Int32; stdcall;
var
  LInst: TSampleTaskInstance;
  LReqBytes, LRespBytes: TBytes;
  LCode: Int32;
begin
  try
    if (AHandle = nil) or (ARequest = nil) or (AOut = nil) then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TSampleTaskInstance(AHandle);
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
      // Two-phase buffer contract: Phase 1 (data=nil) executes once and caches
      // the response bytes; Phase 2 (data<>nil) copies and clears the cache so
      // side effects (call count, config write, host service call) run exactly once.
      if (AOut^.data <> nil) and LInst.FHasPendingResp then
      begin
        Result := WriteOutBytes(LInst.FPendingResp, AOut);
        if (Result >= 0) and (UInt32(Result) <= AOut^.capacity) then
        begin
          LInst.FPendingResp := nil;
          LInst.FHasPendingResp := False;
        end;
        Exit;
      end;

      SetLength(LReqBytes, ARequest^.length);
      Move(ARequest^.data^, LReqBytes[0], ARequest^.length);

      LInst.FPendingResp := nil;
      LInst.FHasPendingResp := False;
      LCode := LInst.Execute(LReqBytes, LRespBytes);
      if LCode <> DBP_OK then
        Exit(LCode);

      if (AOut^.data = nil) or (AOut^.capacity < UInt32(Length(LRespBytes))) then
      begin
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
        LInst := TSampleTaskInstance(AHandle);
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

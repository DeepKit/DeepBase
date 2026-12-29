{ ============================================================================
  DeepBase.Plugins.CAbiLoader - 宿主侧纯 C ABI 加载器（r2/1.2）

  权威：include/deepbase_plugins_c.h + Core/DeepBase.Plugins.CAbi.pas
  法源：docs/77.extend.PluginHotReload §5（纯 C 数据面）
        docs/77a.adr.Plugin-ABI-and-Lifetime §2.1/§2.3/§2.4

  职责：
  - LoadLibrary + GetProcAddress 解析固定导出名 dbp_*（不依赖 Delphi 接口）；
  - ABI 能力协商（77a §2.1：MAJOR 必须相等，MINOR 宿主 >= 插件）；
  - 封装跨边界调用为 Pascal 方法（TBytes 入参/出参），宿主内部可安全使用；
  - 跨边界内存所有权：变长输出走两次调用（宿主分配 dbp_out_buffer）
    或 dbp_free_buffer（插件分配/宿主释放），本类负责正确释放；
  - 错误码显式返回，禁止跨边界异常（SafeGuard 层在更上层）。
  ============================================================================ }

unit DeepBase.Plugins.CAbiLoader;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, Winapi.Windows,
  DeepBase.Plugin, DeepBase.Plugins.CAbi;

type
  { 插件无 dbp_invoke 导出（加载的是 ABI 1.0 插件） }
  EMissingInvoke = class(Exception)
  public
    constructor Create(const APluginName: string);
  end;

  { dbp_invoke 返回负错误码（跨边界契约：异常已映射为 DBP_ERR_INTERNAL） }
  EPluginInvokeError = class(Exception)
  private
    FCode: Integer;
  public
    constructor Create(const ACode: Integer; const AMessage: string);
    property Code: Integer read FCode;
  end;

  { C ABI 插件实例：持有 DLL 模块句柄与全部导出函数指针 }
  TCAbiPlugin = class
  private
    FModule: HMODULE;
    FAbi: dbp_abi_info;
    FHandle: dbp_plugin_handle;
    FCreate: TDbpCreateFunc;
    FDestroy: TDbpDestroyFunc;
    FGetAbi: TDbpGetAbiFunc;
    FInitialize: TDbpInitializeFunc;
    FShutdown: TDbpShutdownFunc;
    FReloadConfig: TDbpReloadConfigFunc;
    FGetMetadata: TDbpGetMetadataFunc;
    FGetHealth: TDbpGetHealthFunc;
    FGetLastError: TDbpGetLastErrorFunc;
    FFreeBuffer: TDbpFreeBufferFunc;
    FInvoke: TDbpInvokeFunc;          { ABI 1.1 可选，nil 表示无 dbp_invoke }
    FHasInvoke: Boolean;
    FSetHostApi: TDbpSetHostApiFunc;  { ABI 1.2 可选，nil 表示无 dbp_set_host_api }
    FHasHostApi: Boolean;
    FLoaded: Boolean;
    FInitialized: Boolean;
    FShutdownCalled: Boolean;
    function ResolveProc(const AName: string): Pointer;
    function ResolveOptionalProc(const AName: string): Pointer;
  public
    constructor Create(const ADllPath: string);
    destructor Destroy; override;

    { ABI 能力（加载时协商） }
    property Abi: dbp_abi_info read FAbi;
    property Loaded: Boolean read FLoaded;

    { dbp_invoke 可用性（ABI 1.1 可选导出） }
    property HasInvoke: Boolean read FHasInvoke;
    { dbp_set_host_api 可用性（ABI 1.2 可选导出） }
    property HasHostApi: Boolean read FHasHostApi;

    { 生命周期（返回 DBP_* 错误码） }
    function SetHostApi(const AApi: Pdbp_host_api): Integer;
    function Initialize(const AConfigBytes: TBytes): Integer;
    function Shutdown: Integer;
    function ReloadConfig(const AConfigBytes: TBytes): Integer;

    { 元数据 / 健康 / 错误文本（两次调用模式，自动释放插件缓冲） }
    function GetMetadata: TBytes;
    function GetHealth: dbp_health_info;
    function GetLastErrorText: string;

    { 通用业务调用（ABI 1.1）。HasInvoke 为 False 时抛 EMissingInvoke。
      ARequest 传入调用方只读字节，AResponse 返回宿主分配的响应字节。
      对 nil handle / nil request / 空输入 / 大输入做确定性处理；
      插件返回负错误码时抛出 EPluginInvokeError（含 GetLastErrorText）。}
    procedure Invoke(const ARequest: TBytes; out AResponse: TBytes);
  end;

  TPendingHostCallResp = record
    ServiceId: string;
    ReqBytes: TBytes;
    RespBytes: TBytes;
  end;

  { Adapts an external pure C-ABI DLL (TCAbiPlugin) into the unified
    IDeepBasePlugin / IDeepBasePluginContextAware / IDeepBaseInvokablePlugin
    lifecycle so TDeepBasePluginManager enforces identical scoping, drain,
    state tracking, and deterministic FreeLibrary unloading. }
  TCAbiPluginAdapter = class(TInterfacedObject,
    IDeepBasePlugin, IDeepBasePluginContextAware, IDeepBaseInvokablePlugin,
    IDeepBasePluginUiMetaProvider)
  private
    FCAbi: TCAbiPlugin;
    FInfo: TPluginInfo;
    FMetadataJson: string;
    FContext: IDeepBasePluginContext;
    FState: TPluginState;
    FLastError: string;
    FLastInvokeError: string;
    FHostApi: dbp_host_api;
    FInvokeLock: TObject;
    FHostCallLock: TObject;
    FPendingHostCalls: TDictionary<TThreadID, TPendingHostCallResp>;
    class function BytesEqual(const A, B: TBytes): Boolean; static;
    class function ReadBufferBytes(const ABuf: Pdbp_buffer): TBytes; static;
    class function ReadBufferUtf8(const ABuf: Pdbp_buffer): string; static;
    class function WriteOutBuffer(const ABytes: TBytes; AOut: Pdbp_out_buffer): Int32; static;
    class function HostApiLog(AUserCtx: Pointer; ALevel: Int32;
      const AMsgUtf8: Pdbp_buffer): Int32; stdcall; static;
    class function HostApiGetConfig(AUserCtx: Pointer; const AKeyUtf8: Pdbp_buffer;
      AOutUtf8: Pdbp_out_buffer): Int32; stdcall; static;
    class function HostApiSetConfig(AUserCtx: Pointer; const AKeyUtf8: Pdbp_buffer;
      const AValUtf8: Pdbp_buffer): Int32; stdcall; static;
    class function HostApiCallHost(AUserCtx: Pointer; const AServiceIdUtf8: Pdbp_buffer;
      const ARequest: Pdbp_buffer; AOutResp: Pdbp_out_buffer): Int32; stdcall; static;
  public
    constructor Create(ACAbi: TCAbiPlugin; const AInfo: TPluginInfo);
    destructor Destroy; override;

    procedure SetContext(const AContext: IDeepBasePluginContext);
    function GetPluginInfo: TPluginInfo;
    function Initialize: Boolean;
    function Finalize: Boolean;
    function GetState: TPluginState;
    function GetLastError: string;

    function InvokeEx(const ARequest: TBytes; out AResponse: TBytes;
      out AErrCode: Integer; out AErrMsg: string): Boolean;
    function Invoke(const ARequest: TBytes; out AResponse: TBytes): Boolean;
    function GetLastInvokeError: string;
    function GetUiMetaJson: string;
  end;

function ParseCAbiMetadataToPluginInfo(const AMetaBytes: TBytes;
  const ADllPath: string; out AInfo: TPluginInfo; out AErrorMsg: string): Boolean;

implementation

uses
  System.JSON;

{ ============================================================================ }
{ 两次调用模式：先问长度，宿主分配缓冲，再取数据，最后释放插件缓冲。        }
{ 返回 True=成功，False=调用返回负错误码（AErrCode 回传）。                  }
function TwoPhaseFetch(AGet: TDbpGetMetadataFunc; AHandle: dbp_plugin_handle;
  out AErrCode: Integer; out ABytes: TBytes): Boolean;
var
  LOut: dbp_out_buffer;
  LNeed: Int32;
  LRetries: Integer;
begin
  Result := False;
  AErrCode := DBP_ERR_INVALID_INPUT;
  ABytes := nil;

  { Phase 1: 查询所需长度（data=NULL, capacity=0） }
  LOut.data := nil;
  LOut.capacity := 0;
  LNeed := AGet(AHandle, @LOut);
  if LNeed < 0 then
  begin
    AErrCode := LNeed;
    Exit;
  end;
  if LNeed = 0 then
  begin
    AErrCode := DBP_OK;
    Exit(True);
  end;

  { Phase 2: 宿主分配缓冲，被调方只写；若返回所需长度 > capacity 说明容量不足，
    扩容重试（容量不足报告所需长度契约，最多 3 次防死循环） }
  LRetries := 0;
  repeat
    SetLength(ABytes, LNeed);
    LOut.data := @ABytes[0];
    LOut.capacity := LNeed;
    LNeed := AGet(AHandle, @LOut);
    Inc(LRetries);
    if LNeed < 0 then
    begin
      AErrCode := LNeed;
      ABytes := nil;
      Exit;
    end;
  until (LNeed <= Integer(LOut.capacity)) or (LRetries >= 3);

  if LNeed > Integer(LOut.capacity) then
  begin
    AErrCode := LNeed;   { 3 次仍不足：报告所需长度，调用方感知 }
    ABytes := nil;
    Exit(False);
  end;

  { 收缩到实际写入长度（若小于 capacity） }
  if LNeed < Length(ABytes) then
    SetLength(ABytes, LNeed);

  AErrCode := DBP_OK;
  Result := True;
end;

{ ============================================================================ }
{ TCAbiPlugin                                                                    }
{ ============================================================================ }

const
  LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR = $00000100;
  LOAD_LIBRARY_SEARCH_DEFAULT_DIRS = $00001000;

constructor TCAbiPlugin.Create(const ADllPath: string);
begin
  inherited Create;
  FModule := LoadLibraryEx(PChar(ADllPath), 0,
    LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR or LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
  if FModule = 0 then
    raise Exception.CreateFmt('CAbiLoader: LoadLibraryEx 失败: %s (Win32 error %d)',
      [ADllPath, GetLastError]);

  try
    FCreate       := TDbpCreateFunc(ResolveProc(DBP_EXPORT_CREATE));
    FDestroy      := TDbpDestroyFunc(ResolveProc(DBP_EXPORT_DESTROY));
    FGetAbi       := TDbpGetAbiFunc(ResolveProc(DBP_EXPORT_GET_ABI));
    FInitialize   := TDbpInitializeFunc(ResolveProc(DBP_EXPORT_INITIALIZE));
    FShutdown     := TDbpShutdownFunc(ResolveProc(DBP_EXPORT_SHUTDOWN));
    FReloadConfig := TDbpReloadConfigFunc(ResolveProc(DBP_EXPORT_RELOAD_CFG));
    FGetMetadata  := TDbpGetMetadataFunc(ResolveProc(DBP_EXPORT_GET_METADATA));
    FGetHealth    := TDbpGetHealthFunc(ResolveProc(DBP_EXPORT_GET_HEALTH));
    FGetLastError := TDbpGetLastErrorFunc(ResolveProc(DBP_EXPORT_GET_LAST_ERR));
    FFreeBuffer   := TDbpFreeBufferFunc(ResolveProc(DBP_EXPORT_FREE_BUFFER));

    { dbp_invoke 为 ABI 1.1 可选导出：缺少时基础生命周期照常加载 }
    FInvoke     := TDbpInvokeFunc(ResolveOptionalProc(DBP_EXPORT_INVOKE));
    FHasInvoke  := Assigned(FInvoke);

    { dbp_set_host_api 为 ABI 1.2 可选导出：缺少时向后兼容 ABI 1.0/1.1 }
    FSetHostApi := TDbpSetHostApiFunc(ResolveOptionalProc(DBP_EXPORT_SET_HOST_API));
    FHasHostApi := Assigned(FSetHostApi);

    { ABI 协商（77a §2.1） }
    FAbi := FGetAbi;
    if FAbi.major <> DBP_ABI_MAJOR then
      raise Exception.CreateFmt('CAbiLoader: ABI MAJOR 不匹配 host=%u plugin=%u',
        [DBP_ABI_MAJOR, FAbi.major]);
    if DBP_ABI_MINOR < FAbi.minor then
      raise Exception.CreateFmt('CAbiLoader: ABI MINOR 不兼容 host=%u < plugin=%u',
        [DBP_ABI_MINOR, FAbi.minor]);
    { 若插件声明 MINOR>=1 声称支持 ABI 1.1，则必须实际带 dbp_invoke 导出；
      否则能力协商与实际导出不一致，拒绝加载（77a §2.1 宿主检查 capability） }
    if (FAbi.minor >= 1) and (not FHasInvoke) then
      raise Exception.CreateFmt(
        'CAbiLoader: 插件声明 MINOR>=%u 但缺少 dbp_invoke 导出，capability 不一致',
        [FAbi.minor]);

    { 创建实例（空配置） }
    FHandle := FCreate(nil);
    if FHandle = nil then
      raise Exception.Create('CAbiLoader: dbp_create 返回 NULL');
  except
    if FModule <> 0 then
    begin
      FreeLibrary(FModule);
      FModule := 0;
    end;
    raise;
  end;
  FLoaded := True;
end;

destructor TCAbiPlugin.Destroy;
begin
  try
    if FHandle <> nil then
    begin
      if FInitialized and (not FShutdownCalled) and Assigned(FShutdown) then
      begin
        FShutdownCalled := True;
        try
          FShutdown(FHandle);   { 尽力 shutdown，隔离异常确保 FreeLibrary 必执行 }
        except
        end;
      end;
      if Assigned(FDestroy) then
      begin
        try
          FDestroy(FHandle);    { 同模块销毁，禁止跨模块 }
        except
        end;
      end;
      FHandle := nil;
    end;
  finally
    if FModule <> 0 then
    begin
      FreeLibrary(FModule);
      FModule := 0;
    end;
  end;
  inherited Destroy;
end;

function TCAbiPlugin.ResolveProc(const AName: string): Pointer;
begin
  Result := GetProcAddress(FModule, PAnsiChar(AnsiString(AName)));
  if Result = nil then
    raise Exception.CreateFmt('CAbiLoader: 缺少导出函数 %s (Win32 error %d)',
      [AName, GetLastError]);
end;

function TCAbiPlugin.ResolveOptionalProc(const AName: string): Pointer;
begin
  Result := GetProcAddress(FModule, PAnsiChar(AnsiString(AName)));
  { 可选导出：GetProcAddress 失败时返回 nil，不抛异常 }
end;

function TCAbiPlugin.SetHostApi(const AApi: Pdbp_host_api): Integer;
begin
  if not FHasHostApi then
    Exit(DBP_OK);
  Result := FSetHostApi(FHandle, AApi);
end;

function TCAbiPlugin.Initialize(const AConfigBytes: TBytes): Integer;
var
  LBuf: dbp_buffer;
  LCode: Int32;
begin
  LBuf.data := nil;
  LBuf.length := 0;
  if Length(AConfigBytes) > 0 then
  begin
    LBuf.data := @AConfigBytes[0];
    LBuf.length := Length(AConfigBytes);
  end;
  LCode := FInitialize(FHandle, @LBuf);
  if LCode = DBP_OK then
    FInitialized := True;
  Result := LCode;
end;

function TCAbiPlugin.Shutdown: Integer;
begin
  if (not FInitialized) or FShutdownCalled then
    Exit(DBP_OK);
  FShutdownCalled := True;
  Result := FShutdown(FHandle);
end;

function TCAbiPlugin.ReloadConfig(const AConfigBytes: TBytes): Integer;
var
  LBuf: dbp_buffer;
begin
  LBuf.data := nil;
  LBuf.length := 0;
  if Length(AConfigBytes) > 0 then
  begin
    LBuf.data := @AConfigBytes[0];
    LBuf.length := Length(AConfigBytes);
  end;
  Result := FReloadConfig(FHandle, @LBuf);
end;

function TCAbiPlugin.GetMetadata: TBytes;
var
  LErr: Integer;
begin
  if not TwoPhaseFetch(FGetMetadata, FHandle, LErr, Result) then
    raise Exception.CreateFmt('CAbiLoader: dbp_get_metadata 失败 code=%d',
      [LErr]);
end;

function TCAbiPlugin.GetHealth: dbp_health_info;
var
  LCode: Int32;
begin
  FillChar(Result, SizeOf(Result), 0);
  LCode := FGetHealth(FHandle, @Result);
  if LCode <> DBP_OK then
    raise Exception.CreateFmt('CAbiLoader: dbp_get_health 失败 code=%d', [LCode]);
end;

function TCAbiPlugin.GetLastErrorText: string;
var
  LBytes: TBytes;
  LErr: Integer;
begin
  if not TwoPhaseFetch(FGetLastError, FHandle, LErr, LBytes) then
    Exit('');
  Result := TEncoding.UTF8.GetString(LBytes);
end;

procedure TCAbiPlugin.Invoke(const ARequest: TBytes; out AResponse: TBytes);
var
  LReq: dbp_buffer;
  LOut: dbp_out_buffer;
  LNeed: Int32;
  LCode: Int32;
  LRetries: Integer;
begin
  AResponse := nil;

  { 确定性输入校验 }
  if not FHasInvoke then
    raise EMissingInvoke.Create('CAbiPlugin');
  if FHandle = nil then
    raise EPluginInvokeError.Create(DBP_ERR_INVALID_INPUT, 'nil handle');
  if Length(ARequest) = 0 then
    raise EPluginInvokeError.Create(DBP_ERR_INVALID_INPUT, 'empty request');

  { 输入缓冲：调用方只读，被调方只读 }
  LReq.data := nil;
  LReq.length := 0;
  if Length(ARequest) > 0 then
  begin
    LReq.data := @ARequest[0];
    LReq.length := Length(ARequest);
  end;

  { Phase 1: 查询所需输出长度（data=NULL, capacity=0）。
    返回正长度=需要 capacity；返回 0=无输出；返回负=DBP_* 错误码 }
  LOut.data := nil;
  LOut.capacity := 0;
  LCode := FInvoke(FHandle, @LReq, @LOut);
  if LCode < 0 then
    raise EPluginInvokeError.Create(LCode, GetLastErrorText);
  LNeed := LCode;
  if LNeed = 0 then
    Exit;                    { 输出为空，AResponse 保持 nil }

  { Phase 2: 宿主分配缓冲，被调方只写。容量不足返回所需长度，扩容重试（最多 3 次） }
  LRetries := 0;
  repeat
    SetLength(AResponse, LNeed);
    LOut.data := @AResponse[0];
    LOut.capacity := LNeed;
    LCode := FInvoke(FHandle, @LReq, @LOut);
    Inc(LRetries);
    if LCode < 0 then
      raise EPluginInvokeError.Create(LCode, GetLastErrorText);
    if LCode = 0 then
    begin
      AResponse := nil;      { 无输出 }
      Exit;
    end;
    if LCode <= Integer(LOut.capacity) then
      Break;                 { 实际写入长度 <= capacity，成功 }
    { 所需长度 > capacity 继续扩容重试 }
    LNeed := LCode;
    if LRetries >= 3 then
      raise EPluginInvokeError.Create(LCode,
        'dbp_invoke 输出容量持续不足（3 次重试后所需长度 ' + IntToStr(LNeed) + '）');
  until False;

  { 收缩到实际写入长度 }
  if LCode < Integer(LOut.capacity) then
    SetLength(AResponse, LCode);
end;

{ EMissingInvoke }

constructor EMissingInvoke.Create(const APluginName: string);
begin
  inherited CreateFmt('%s 插件未导出 dbp_invoke（ABI 1.0 或无 invoke 能力）',
    [APluginName]);
end;

{ EPluginInvokeError }

constructor EPluginInvokeError.Create(const ACode: Integer; const AMessage: string);
begin
  FCode := ACode;
  inherited CreateFmt('dbp_invoke 调用失败 code=%d: %s', [ACode, AMessage]);
end;

function ParseCAbiMetadataToPluginInfo(const AMetaBytes: TBytes;
  const ADllPath: string; out AInfo: TPluginInfo; out AErrorMsg: string): Boolean;
var
  LJsonText, LIdStr, LName, LVer, LAuthor, LDesc, LMinVer, LDepStr: string;
  LRoot: TJSONValue;
  LObj: TJSONObject;
  LDepsVal: TJSONValue;
  LDepsArr: TJSONArray;
  LDeps: TList<TGUID>;
  I: Integer;
  LDepGuid: TGUID;
begin
  Result := False;
  AInfo := Default(TPluginInfo);
  AErrorMsg := '';

  if Length(AMetaBytes) = 0 then
  begin
    AErrorMsg := 'C-ABI plugin returned empty metadata';
    Exit;
  end;

  LJsonText := TEncoding.UTF8.GetString(AMetaBytes);
  LRoot := TJSONObject.ParseJSONValue(LJsonText);
  if (LRoot = nil) or (not (LRoot is TJSONObject)) then
  begin
    LRoot.Free;
    AErrorMsg := 'C-ABI plugin metadata is not a valid JSON object';
    Exit;
  end;

  LDeps := TList<TGUID>.Create;
  try
    LObj := TJSONObject(LRoot);
    if (not LObj.TryGetValue<string>('id', LIdStr)) or (Trim(LIdStr) = '') then
    begin
      AErrorMsg := 'C-ABI plugin metadata missing required "id" GUID';
      Exit;
    end;
    try
      AInfo.ID := StringToGUID(Trim(LIdStr));
    except
      on E: Exception do
      begin
        AErrorMsg := 'C-ABI plugin metadata has invalid "id" GUID: ' + LIdStr;
        Exit;
      end;
    end;
    if AInfo.ID = TGUID.Empty then
    begin
      AErrorMsg := 'C-ABI plugin metadata "id" cannot be empty GUID';
      Exit;
    end;

    if (not LObj.TryGetValue<string>('name', LName)) or (Trim(LName) = '') then
      LName := ChangeFileExt(ExtractFileName(ADllPath), '');
    if (not LObj.TryGetValue<string>('version', LVer)) or (Trim(LVer) = '') then
      LVer := '1.0.0';
    if not LObj.TryGetValue<string>('author', LAuthor) then
      LAuthor := '';
    if not LObj.TryGetValue<string>('description', LDesc) then
      LDesc := '';
    if (not LObj.TryGetValue<string>('min_deepbase_version', LMinVer)) or (Trim(LMinVer) = '') then
      LMinVer := '0.3';

    LDepsVal := LObj.GetValue('depends_on');
    if (LDepsVal <> nil) and (LDepsVal is TJSONArray) then
    begin
      LDepsArr := TJSONArray(LDepsVal);
      for I := 0 to LDepsArr.Count - 1 do
      begin
        LDepStr := Trim(LDepsArr.Items[I].Value);
        if LDepStr = '' then
          Continue;
        try
          LDepGuid := StringToGUID(LDepStr);
        except
          AErrorMsg := 'C-ABI plugin metadata has invalid dependency GUID: ' + LDepStr;
          Exit;
        end;
        LDeps.Add(LDepGuid);
      end;
    end;

    AInfo.Name := LName;
    AInfo.Version := LVer;
    AInfo.Author := LAuthor;
    AInfo.Description := LDesc;
    AInfo.MinDeepBaseVersion := LMinVer;
    AInfo.Capabilities := [pcBackgroundTask];
    AInfo.Dependencies := LDeps.ToArray;
    Result := True;
  finally
    LDeps.Free;
    LRoot.Free;
  end;
end;

{ TCAbiPluginAdapter }

constructor TCAbiPluginAdapter.Create(ACAbi: TCAbiPlugin; const AInfo: TPluginInfo);
var
  LMetaBytes: TBytes;
begin
  inherited Create;
  FCAbi := ACAbi;
  FInfo := AInfo;
  FMetadataJson := '';
  if FCAbi <> nil then
  begin
    try
      LMetaBytes := FCAbi.GetMetadata;
      if Length(LMetaBytes) > 0 then
        FMetadataJson := TEncoding.UTF8.GetString(LMetaBytes);
    except
      FMetadataJson := '';
    end;
  end;
  FState := psLoaded;
  FLastError := '';
  FLastInvokeError := '';
  FInvokeLock := TObject.Create;
  FHostCallLock := TObject.Create;
  FPendingHostCalls := TDictionary<TThreadID, TPendingHostCallResp>.Create;
  FillChar(FHostApi, SizeOf(FHostApi), 0);
  FHostApi.struct_size := SizeOf(dbp_host_api);
  FHostApi.user_ctx := Self;
  FHostApi.log := HostApiLog;
  FHostApi.get_config := HostApiGetConfig;
  FHostApi.set_config := HostApiSetConfig;
  FHostApi.call_host := HostApiCallHost;
end;

destructor TCAbiPluginAdapter.Destroy;
begin
  FContext := nil;
  FreeAndNil(FCAbi);
  FreeAndNil(FPendingHostCalls);
  FreeAndNil(FHostCallLock);
  FreeAndNil(FInvokeLock);
  inherited Destroy;
end;

class function TCAbiPluginAdapter.BytesEqual(const A, B: TBytes): Boolean;
begin
  Result := Length(A) = Length(B);
  if Result and (Length(A) > 0) then
    Result := CompareMem(@A[0], @B[0], Length(A));
end;

class function TCAbiPluginAdapter.ReadBufferBytes(const ABuf: Pdbp_buffer): TBytes;
begin
  Result := nil;
  if (ABuf = nil) or (ABuf^.data = nil) or (ABuf^.length = 0) then
    Exit;
  SetLength(Result, ABuf^.length);
  Move(ABuf^.data^, Result[0], ABuf^.length);
end;

class function TCAbiPluginAdapter.ReadBufferUtf8(const ABuf: Pdbp_buffer): string;
var
  LBytes: TBytes;
begin
  LBytes := ReadBufferBytes(ABuf);
  if Length(LBytes) = 0 then
    Exit('');
  Result := TEncoding.UTF8.GetString(LBytes);
end;

class function TCAbiPluginAdapter.WriteOutBuffer(const ABytes: TBytes;
  AOut: Pdbp_out_buffer): Int32;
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

class function TCAbiPluginAdapter.HostApiLog(AUserCtx: Pointer; ALevel: Int32;
  const AMsgUtf8: Pdbp_buffer): Int32; stdcall;
var
  LAdapter: TCAbiPluginAdapter;
begin
  try
    if AUserCtx = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LAdapter := TCAbiPluginAdapter(AUserCtx);
    if LAdapter.FContext <> nil then
      LAdapter.FContext.Log(ReadBufferUtf8(AMsgUtf8), ALevel);
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

class function TCAbiPluginAdapter.HostApiGetConfig(AUserCtx: Pointer;
  const AKeyUtf8: Pdbp_buffer; AOutUtf8: Pdbp_out_buffer): Int32; stdcall;
var
  LAdapter: TCAbiPluginAdapter;
  LStrictReader: IDeepBaseStrictConfigReader;
  LKey, LVal, LOwnPrefix, LScopedKey: string;
begin
  try
    if (AUserCtx = nil) or (AOutUtf8 = nil) then
      Exit(DBP_ERR_INVALID_INPUT);
    LAdapter := TCAbiPluginAdapter(AUserCtx);
    if LAdapter.FContext = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LKey := ReadBufferUtf8(AKeyUtf8);
    if LKey = '' then
      Exit(DBP_ERR_INVALID_INPUT);

    if Supports(LAdapter.FContext, IDeepBaseStrictConfigReader, LStrictReader) then
      LVal := LStrictReader.GetStrictScopedConfig(LKey, '')
    else
    begin
      LOwnPrefix := 'Plugin.' + GUIDToShortString(LAdapter.FInfo.ID) + '.';
      if LKey.StartsWith('Plugin.', True) then
      begin
        if not LKey.StartsWith(LOwnPrefix, True) then
          Exit(DBP_ERR_INVALID_INPUT);
        LScopedKey := LKey;
      end
      else
        LScopedKey := LOwnPrefix + LKey;
      LVal := LAdapter.FContext.GetConfig(LScopedKey, '');
    end;
    Result := WriteOutBuffer(TEncoding.UTF8.GetBytes(LVal), AOutUtf8);
  except
    on EInvalidOpException do
      Result := DBP_ERR_INVALID_INPUT;
    else
      Result := DBP_ERR_INTERNAL;
  end;
end;

class function TCAbiPluginAdapter.HostApiSetConfig(AUserCtx: Pointer;
  const AKeyUtf8, AValUtf8: Pdbp_buffer): Int32; stdcall;
var
  LAdapter: TCAbiPluginAdapter;
  LKey, LVal: string;
begin
  try
    if AUserCtx = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LAdapter := TCAbiPluginAdapter(AUserCtx);
    if LAdapter.FContext = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LKey := ReadBufferUtf8(AKeyUtf8);
    if LKey = '' then
      Exit(DBP_ERR_INVALID_INPUT);
    LVal := ReadBufferUtf8(AValUtf8);
    LAdapter.FContext.SetConfig(LKey, LVal);
    Result := DBP_OK;
  except
    on EInvalidOpException do
      Result := DBP_ERR_INVALID_INPUT;
    else
      Result := DBP_ERR_INTERNAL;
  end;
end;

class function TCAbiPluginAdapter.HostApiCallHost(AUserCtx: Pointer;
  const AServiceIdUtf8, ARequest: Pdbp_buffer; AOutResp: Pdbp_out_buffer): Int32; stdcall;
var
  LAdapter: TCAbiPluginAdapter;
  LProvider: IDeepBasePluginServiceProvider;
  LSvcIntf: IInterface;
  LHandler: IDeepBaseHostCallService;
  LServiceId: string;
  LReqBytes, LRespBytes: TBytes;
  LTid: TThreadID;
  LPending: TPendingHostCallResp;
  LHaveCached: Boolean;
begin
  try
    if (AUserCtx = nil) or (AOutResp = nil) then
      Exit(DBP_ERR_INVALID_INPUT);
    LAdapter := TCAbiPluginAdapter(AUserCtx);
    if (LAdapter.FContext = nil) or
       (not Supports(LAdapter.FContext, IDeepBasePluginServiceProvider, LProvider)) then
      Exit(DBP_ERR_INVALID_INPUT);
    LServiceId := ReadBufferUtf8(AServiceIdUtf8);
    if LServiceId = '' then
      Exit(DBP_ERR_INVALID_INPUT);
    LReqBytes := ReadBufferBytes(ARequest);

    LTid := TThread.CurrentThread.ThreadID;
    if AOutResp^.data <> nil then
    begin
      LHaveCached := False;
      TMonitor.Enter(LAdapter.FHostCallLock);
      try
        if LAdapter.FPendingHostCalls.TryGetValue(LTid, LPending) and
           SameText(LPending.ServiceId, LServiceId) and
           BytesEqual(LPending.ReqBytes, LReqBytes) then
        begin
          LHaveCached := True;
          LRespBytes := LPending.RespBytes;
        end;
      finally
        TMonitor.Exit(LAdapter.FHostCallLock);
      end;
      if LHaveCached then
      begin
        Result := WriteOutBuffer(LRespBytes, AOutResp);
        if (Result >= 0) and (UInt32(Result) <= AOutResp^.capacity) then
        begin
          TMonitor.Enter(LAdapter.FHostCallLock);
          try
            LAdapter.FPendingHostCalls.Remove(LTid);
          finally
            TMonitor.Exit(LAdapter.FHostCallLock);
          end;
        end;
        Exit;
      end;
    end;

    if not LProvider.TryGetService(LServiceId, LSvcIntf) then
      Exit(DBP_ERR_INVALID_INPUT);
    if not Supports(LSvcIntf, IDeepBaseHostCallService, LHandler) then
      Exit(DBP_ERR_INVALID_INPUT);
    LRespBytes := nil;
    if not LHandler.HandleHostCall(LReqBytes, LRespBytes) then
      Exit(DBP_ERR_INTERNAL);

    if (Length(LRespBytes) > 0) and
       ((AOutResp^.data = nil) or (AOutResp^.capacity < UInt32(Length(LRespBytes)))) then
    begin
      LPending.ServiceId := LServiceId;
      LPending.ReqBytes := LReqBytes;
      LPending.RespBytes := LRespBytes;
      TMonitor.Enter(LAdapter.FHostCallLock);
      try
        LAdapter.FPendingHostCalls.AddOrSetValue(LTid, LPending);
      finally
        TMonitor.Exit(LAdapter.FHostCallLock);
      end;
      Exit(Int32(Length(LRespBytes)));
    end;

    Result := WriteOutBuffer(LRespBytes, AOutResp);
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

procedure TCAbiPluginAdapter.SetContext(const AContext: IDeepBasePluginContext);
begin
  FContext := AContext;
end;

function TCAbiPluginAdapter.GetPluginInfo: TPluginInfo;
begin
  Result := FInfo;
end;

function TCAbiPluginAdapter.Initialize: Boolean;
var
  LCode: Integer;
begin
  Result := False;
  FLastError := '';
  if FCAbi = nil then
  begin
    FState := psError;
    FLastError := 'C-ABI plugin module is not loaded';
    Exit;
  end;

  if FCAbi.HasHostApi then
  begin
    LCode := FCAbi.SetHostApi(@FHostApi);
    if LCode <> DBP_OK then
    begin
      FState := psError;
      FLastError := Format('dbp_set_host_api failed (code=%d): %s',
        [LCode, FCAbi.GetLastErrorText]);
      Exit;
    end;
  end;

  LCode := FCAbi.Initialize(nil);
  if LCode <> DBP_OK then
  begin
    FState := psError;
    FLastError := Format('dbp_initialize failed (code=%d): %s',
      [LCode, FCAbi.GetLastErrorText]);
    Exit;
  end;

  FState := psActive;
  Result := True;
end;

function TCAbiPluginAdapter.Finalize: Boolean;
begin
  if FCAbi <> nil then
    FCAbi.Shutdown;
  FState := psUnloaded;
  Result := True;
end;

function TCAbiPluginAdapter.GetState: TPluginState;
begin
  Result := FState;
end;

function TCAbiPluginAdapter.GetLastError: string;
begin
  Result := FLastError;
end;

function TCAbiPluginAdapter.InvokeEx(const ARequest: TBytes; out AResponse: TBytes;
  out AErrCode: Integer; out AErrMsg: string): Boolean;
var
  LTid: TThreadID;
begin
  AResponse := nil;
  AErrCode := DBP_OK;
  AErrMsg := '';
  if FCAbi = nil then
  begin
    AErrCode := DBP_ERR_LOAD_FAILED;
    AErrMsg := 'C-ABI plugin module is not loaded';
    Exit(False);
  end;

  LTid := TThread.CurrentThread.ThreadID;
  TMonitor.Enter(FInvokeLock);
  try
    try
      FCAbi.Invoke(ARequest, AResponse);
      Result := True;
    except
      on E: EPluginInvokeError do
      begin
        AErrCode := E.Code;
        AErrMsg := E.Message;
        Result := False;
      end;
      on E: EMissingInvoke do
      begin
        AErrCode := DBP_ERR_INVALID_INPUT;
        AErrMsg := E.Message;
        Result := False;
      end;
    end;
    FLastInvokeError := AErrMsg;
  finally
    TMonitor.Exit(FInvokeLock);
    TMonitor.Enter(FHostCallLock);
    try
      FPendingHostCalls.Remove(LTid);
    finally
      TMonitor.Exit(FHostCallLock);
    end;
  end;
end;

function TCAbiPluginAdapter.Invoke(const ARequest: TBytes; out AResponse: TBytes): Boolean;
var
  LCode: Integer;
  LErr: string;
begin
  Result := InvokeEx(ARequest, AResponse, LCode, LErr);
end;

function TCAbiPluginAdapter.GetLastInvokeError: string;
begin
  TMonitor.Enter(FInvokeLock);
  try
    Result := FLastInvokeError;
  finally
    TMonitor.Exit(FInvokeLock);
  end;
end;

function TCAbiPluginAdapter.GetUiMetaJson: string;
begin
  Result := FMetadataJson;
end;

end.

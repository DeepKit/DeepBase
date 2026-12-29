{ ============================================================================
  DeepBase.VCL.PluginUI - HB Standard Declarative Plugin UI Host

  Architecture invariants:
  - Return-driven UI + strictly Modeless HB windows (zero ShowModal in runtime)
  - Host-owned session_id (<GUIDShort>:<LoadEpoch>:<RandomHex16>)
  - Single In-Flight + Trailing Latest-Wins coalescing per UI session
  - Ref-counted IPluginUiHostLifeToken prevents UAF if TPluginUiHost is freed
    while anonymous worker threads or ForceQueue callbacks are still pending
  - OnPluginStopping cancels active sessions and releases modeless windows
    before PluginManager drains in-flight calls
  - Only non-blocking rate-limited ui.toast is exposed via call_host
  ============================================================================ }

unit DeepBase.VCL.PluginUI;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Math,
  System.SyncObjs,
  System.JSON,
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Clipbrd,
  DeepBase.Plugin,
  DeepBase.Plugin.UI.Types,
  DeepBase.PluginManager,
  DeepBase.VCL.HB.Splash,
  DeepBase.VCL.HB.ToastStack,
  DeepBase.VCL.PluginActionHost,
  DeepBase.VCL.PluginUI.Windows;

type
  TPluginUiSessionState = DeepBase.VCL.PluginUI.Windows.TPluginUiSessionState;
  IPluginUiSession = DeepBase.VCL.PluginUI.Windows.IPluginUiSession;
  THbPluginStatusBanner = DeepBase.VCL.PluginUI.Windows.THbPluginStatusBanner;

  TPluginUiToastEvent = reference to procedure(const APluginName: string;
    const AToast: TPluginToastSpec);

  TPluginUiHost = class;

  /// <summary>
  /// Ref-counted lifetime token shared by worker threads and ForceQueue callbacks.
  /// Workers NEVER capture raw TPluginUiHost Self; UI callbacks run serially on
  /// MainThreadID and inspect IsAlive before dereferencing Host.
  /// </summary>
  IPluginUiHostLifeToken = interface
    ['{1E8B4A7C-9D32-4F56-B2C0-6A4D7E91C3B8}']
    function IsAlive: Boolean;
    function GetHost: TPluginUiHost;
    procedure Invalidate;
    property Host: TPluginUiHost read GetHost;
  end;

  TPluginUiHostLifeToken = class(TInterfacedObject, IPluginUiHostLifeToken)
  private
    FAlive: Integer;
    FHost: TPluginUiHost;
  public
    constructor Create(AHost: TPluginUiHost);
    function IsAlive: Boolean;
    function GetHost: TPluginUiHost;
    procedure Invalidate;
  end;

  TPluginUiSession = class(TInterfacedObject, IPluginUiSession)
  private
    FPluginID: TGUID;
    FPluginName: string;
    FLoadEpoch: UInt64;
    FSessionId: string;
    FCommandId: string;
    FCancelled: Integer;
    FState: TPluginUiSessionState;
    FInFlight: Boolean;
    FHasPendingChange: Boolean;
    FPendingChange: TPluginUiEvent;
    FHasPendingSubmit: Boolean;
    FPendingSubmit: TPluginUiEvent;
    FSeq: UInt64;
    FDirtyFields: TDictionary<string, Boolean>;
    FPrevFocusWnd: HWND;
    FRestoreFocus: Boolean;
    FWindow: TForm;
  public
    constructor Create(AHost: TPluginUiHost; const APluginID: TGUID;
      const APluginName: string; ALoadEpoch: UInt64; const ASessionId, ACommandId: string;
      APrevFocusWnd: HWND);
    destructor Destroy; override;

    function GetPluginID: TGUID;
    function GetPluginName: string;
    function GetLoadEpoch: UInt64;
    function GetSessionId: string;
    function GetCommandId: string;
    function IsCancelled: Boolean;
    procedure Cancel;

    procedure MarkFieldDirty(const AFieldId: string; ADirty: Boolean);
    function IsFieldDirty(const AFieldId: string): Boolean;
    function GetDirtyFieldArray: TArray<string>;
    function NextSeq: UInt64;
    procedure ClearPending;
    procedure DetachAndCloseWindow(ARestoreFocus: Boolean);

    property PluginID: TGUID read FPluginID;
    property PluginName: string read FPluginName;
    property LoadEpoch: UInt64 read FLoadEpoch;
    property SessionId: string read FSessionId;
    property CommandId: string read FCommandId;
    property State: TPluginUiSessionState read FState write FState;
    property InFlight: Boolean read FInFlight write FInFlight;
    property HasPendingChange: Boolean read FHasPendingChange write FHasPendingChange;
    property PendingChange: TPluginUiEvent read FPendingChange write FPendingChange;
    property HasPendingSubmit: Boolean read FHasPendingSubmit write FHasPendingSubmit;
    property PendingSubmit: TPluginUiEvent read FPendingSubmit write FPendingSubmit;
    property Seq: UInt64 read FSeq;
    property RestoreFocus: Boolean read FRestoreFocus write FRestoreFocus;
    property Window: TForm read FWindow write FWindow;
  end;

  TPluginUiHost = class
  private
    FLifeToken: IPluginUiHostLifeToken;
    FWindowHostAdapter: IPluginUiWindowHost;
    FManager: TDeepBasePluginManager;
    FPolicy: TPluginPermissionPolicy;
    FOwnsPolicy: Boolean;
    FSessions: TList<TPluginUiSession>;
    FToastRateLock: TCriticalSection;
    FToastTicks: TObjectDictionary<string, TList<Int64>>;
    FNextRequestId: Int64;
    FShuttingDown: Integer;
    FPrevStoppingEvent: TPluginStoppingEvent;
    FHeadlessMode: Boolean;
    FOnToastEmit: TPluginUiToastEvent;
    FOnLastError: TProc<string>;
    FToastService: IDeepBaseHostCallService;

    function NextRequestId: UInt64;
    function GenerateSessionId(const APluginID: TGUID; ALoadEpoch: UInt64): string;
    function AllowToastRate(const APluginKey: string): Boolean;
    function FindSessionObj(const ASession: IPluginUiSession): TPluginUiSession;
    procedure HandlePluginStopping(Sender: TObject; const PluginID: TGUID; LoadEpoch: UInt64);
    procedure DispatchEventNow(const ASession: TPluginUiSession; const AEvent: TPluginUiEvent);
    procedure OnWorkerEventCompleted(const ASession: TPluginUiSession; const AEvent: TPluginUiEvent;
      AInvokeOk: Boolean; const ARespJson, AInvokeErr: string);
    procedure ApplyResponseOnMainThread(const ASession: TPluginUiSession;
      const AResp: TPluginUiResponse; AIsInitialCommand: Boolean);
    procedure OpenFormWindow(const ASession: TPluginUiSession; const ASpec: TPluginFormSpec);
    procedure OpenPickerWindow(const ASession: TPluginUiSession; const ASpec: TPluginPickerSpec);
    procedure OpenDialogWindow(const ASession: TPluginUiSession; const ASpec: TPluginDialogSpec);
    procedure CloseExistingSessionsForPlugin(const APluginID: TGUID; AOnlyEpoch: UInt64 = 0);
    procedure RemoveSession(const ASession: TPluginUiSession);
  public
    constructor Create(AManager: TDeepBasePluginManager;
      APolicy: TPluginPermissionPolicy = nil; AOwnsPolicy: Boolean = False);
    destructor Destroy; override;

    function IsShuttingDown: Boolean;
    procedure EmitToast(const APluginName: string; const AToast: TPluginToastSpec);

    function RunPluginCommand(const APluginID: TGUID; const ACommandId: string;
      const AClipboardOverride: string = ''; AUseClipboardOverride: Boolean = False): Boolean;

    procedure QueueSessionEvent(const ASession: TPluginUiSession; const AEvent: TPluginUiEvent);
    function ActiveSessionCount: Integer;
    function ActiveSessionCountFor(const APluginID: TGUID): Integer;

    property Manager: TDeepBasePluginManager read FManager;
    property Policy: TPluginPermissionPolicy read FPolicy;
    property HeadlessMode: Boolean read FHeadlessMode write FHeadlessMode;
    property OnToastEmit: TPluginUiToastEvent read FOnToastEmit write FOnToastEmit;
    property OnLastError: TProc<string> read FOnLastError write FOnLastError;
  end;

implementation

uses
  System.StrUtils;

type
  TUiToastHostService = class(TInterfacedObject, IDeepBaseHostCallService)
  private
    FLife: IPluginUiHostLifeToken;
    FToastLock: TCriticalSection;
    FToastTicks: TObjectDictionary<string, TList<Int64>>;
    function AllowRateLocal(const APluginKey: string): Boolean;
  public
    constructor Create(const ALife: IPluginUiHostLifeToken);
    destructor Destroy; override;
    function HandleHostCall(const ARequest: TBytes; out AResponse: TBytes): Boolean;
  end;

  TPluginUiWindowHostAdapter = class(TInterfacedObject, IPluginUiWindowHost)
  private
    FLife: IPluginUiHostLifeToken;
  public
    constructor Create(const ALife: IPluginUiHostLifeToken);
    procedure QueueWindowEvent(const ASession: IPluginUiSession; const AEvent: TPluginUiEvent);
    procedure CloseWindowSession(const ASession: IPluginUiSession; ARestoreFocus: Boolean);
    procedure NotifyWindowClosed(const ASession: IPluginUiSession);
    procedure SetFieldDirty(const ASession: IPluginUiSession; const AFieldId: string; ADirty: Boolean);
    function IsFieldDirty(const ASession: IPluginUiSession; const AFieldId: string): Boolean;
    function GetDirtyFieldArray(const ASession: IPluginUiSession): TArray<string>;
  end;

{ TPluginUiHostLifeToken }

constructor TPluginUiHostLifeToken.Create(AHost: TPluginUiHost);
begin
  inherited Create;
  FHost := AHost;
  FAlive := 1;
end;

function TPluginUiHostLifeToken.IsAlive: Boolean;
begin
  Result := TInterlocked.CompareExchange(FAlive, 0, 0) <> 0;
end;

function TPluginUiHostLifeToken.GetHost: TPluginUiHost;
begin
  if IsAlive then
    Result := FHost
  else
    Result := nil;
end;

procedure TPluginUiHostLifeToken.Invalidate;
begin
  TInterlocked.Exchange(FAlive, 0);
  FHost := nil;
end;

{ TUiToastHostService }

constructor TUiToastHostService.Create(const ALife: IPluginUiHostLifeToken);
begin
  inherited Create;
  FLife := ALife;
  FToastLock := TCriticalSection.Create;
  FToastTicks := TObjectDictionary<string, TList<Int64>>.Create([doOwnsValues]);
end;

destructor TUiToastHostService.Destroy;
begin
  FToastTicks.Free;
  FToastLock.Free;
  FLife := nil;
  inherited Destroy;
end;

function TUiToastHostService.AllowRateLocal(const APluginKey: string): Boolean;
var
  LKey: string;
  LList: TList<Int64>;
  LNow: Int64;
  I: Integer;
begin
  LKey := LowerCase(Trim(APluginKey));
  if LKey = '' then
    LKey := '_anon';
  LNow := Int64(GetTickCount64);
  FToastLock.Enter;
  try
    if not FToastTicks.TryGetValue(LKey, LList) then
    begin
      LList := TList<Int64>.Create;
      FToastTicks.Add(LKey, LList);
    end;
    for I := LList.Count - 1 downto 0 do
      if LNow - LList[I] > 1000 then
        LList.Delete(I);
    if LList.Count >= 3 then
      Exit(False);
    LList.Add(LNow);
    Result := True;
  finally
    FToastLock.Leave;
  end;
end;

function TUiToastHostService.HandleHostCall(const ARequest: TBytes;
  out AResponse: TBytes): Boolean;
var
  LText, LPluginName, LTitle, LMsg, LToneStr: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LToast: TPluginToastSpec;
  LLife: IPluginUiHostLifeToken;
begin
  AResponse := nil;
  LLife := FLife;
  if (LLife = nil) or (not LLife.IsAlive) then
    Exit(False);

  LText := TEncoding.UTF8.GetString(ARequest);
  LVal := TJSONObject.ParseJSONValue(LText);
  if not (LVal is TJSONObject) then
  begin
    LVal.Free;
    Exit(False);
  end;
  try
    LObj := TJSONObject(LVal);
    LPluginName := '';
    LTitle := '';
    LMsg := '';
    LToneStr := '';
    LObj.TryGetValue<string>('plugin', LPluginName);
    LObj.TryGetValue<string>('title', LTitle);
    LObj.TryGetValue<string>('text', LMsg);
    LObj.TryGetValue<string>('tone', LToneStr);
    if (LTitle = '') and (LMsg = '') then
      Exit(False);

    if not AllowRateLocal(LPluginName) then
    begin
      AResponse := TEncoding.UTF8.GetBytes('{"ok":false,"error":"rate_limited"}');
      Exit(True);
    end;

    LToast := Default(TPluginToastSpec);
    LToast.Tone := StrToPluginUiTone(LToneStr);
    LToast.Title := LTitle;
    LToast.Text := LMsg;
    if not LObj.TryGetValue<Integer>('duration_ms', LToast.DurationMs) then
      LToast.DurationMs := 2800;

    if TThread.CurrentThread.ThreadID = MainThreadID then
    begin
      if LLife.IsAlive and (LLife.Host <> nil) then
        LLife.Host.EmitToast(LPluginName, LToast);
    end
    else
    begin
      TThread.ForceQueue(nil, TThreadProcedure(
        procedure
        var
          LHost: TPluginUiHost;
        begin
          LHost := LLife.Host;
          if LHost <> nil then
            LHost.EmitToast(LPluginName, LToast);
        end));
    end;
    AResponse := TEncoding.UTF8.GetBytes('{"ok":true}');
    Result := True;
  finally
    LVal.Free;
  end;
end;

{ TPluginUiWindowHostAdapter }

constructor TPluginUiWindowHostAdapter.Create(const ALife: IPluginUiHostLifeToken);
begin
  inherited Create;
  FLife := ALife;
end;

procedure TPluginUiWindowHostAdapter.QueueWindowEvent(const ASession: IPluginUiSession;
  const AEvent: TPluginUiEvent);
var
  LHost: TPluginUiHost;
  LSess: TPluginUiSession;
begin
  LHost := FLife.Host;
  if LHost = nil then
    Exit;
  LSess := LHost.FindSessionObj(ASession);
  if LSess <> nil then
    LHost.QueueSessionEvent(LSess, AEvent);
end;

procedure TPluginUiWindowHostAdapter.CloseWindowSession(const ASession: IPluginUiSession;
  ARestoreFocus: Boolean);
var
  LHost: TPluginUiHost;
  LSess: TPluginUiSession;
begin
  LHost := FLife.Host;
  if LHost = nil then
    Exit;
  LSess := LHost.FindSessionObj(ASession);
  if LSess <> nil then
  begin
    LSess.DetachAndCloseWindow(ARestoreFocus);
    LHost.RemoveSession(LSess);
  end;
end;

procedure TPluginUiWindowHostAdapter.NotifyWindowClosed(const ASession: IPluginUiSession);
var
  LHost: TPluginUiHost;
  LSess: TPluginUiSession;
begin
  LHost := FLife.Host;
  if LHost = nil then
    Exit;
  LSess := LHost.FindSessionObj(ASession);
  if LSess <> nil then
  begin
    LSess.Window := nil;
    LSess.State := usClosed;
    LHost.RemoveSession(LSess);
  end;
end;

procedure TPluginUiWindowHostAdapter.SetFieldDirty(const ASession: IPluginUiSession;
  const AFieldId: string; ADirty: Boolean);
var
  LHost: TPluginUiHost;
  LSess: TPluginUiSession;
begin
  LHost := FLife.Host;
  if LHost = nil then
    Exit;
  LSess := LHost.FindSessionObj(ASession);
  if LSess <> nil then
    LSess.MarkFieldDirty(AFieldId, ADirty);
end;

function TPluginUiWindowHostAdapter.IsFieldDirty(const ASession: IPluginUiSession;
  const AFieldId: string): Boolean;
var
  LHost: TPluginUiHost;
  LSess: TPluginUiSession;
begin
  Result := False;
  LHost := FLife.Host;
  if LHost = nil then
    Exit;
  LSess := LHost.FindSessionObj(ASession);
  if LSess <> nil then
    Result := LSess.IsFieldDirty(AFieldId);
end;

function TPluginUiWindowHostAdapter.GetDirtyFieldArray(
  const ASession: IPluginUiSession): TArray<string>;
var
  LHost: TPluginUiHost;
  LSess: TPluginUiSession;
begin
  SetLength(Result, 0);
  LHost := FLife.Host;
  if LHost = nil then
    Exit;
  LSess := LHost.FindSessionObj(ASession);
  if LSess <> nil then
    Result := LSess.GetDirtyFieldArray;
end;

{ TPluginUiSession }

constructor TPluginUiSession.Create(AHost: TPluginUiHost; const APluginID: TGUID;
  const APluginName: string; ALoadEpoch: UInt64; const ASessionId, ACommandId: string;
  APrevFocusWnd: HWND);
begin
  inherited Create;
  FPluginID := APluginID;
  FPluginName := APluginName;
  FLoadEpoch := ALoadEpoch;
  FSessionId := ASessionId;
  FCommandId := ACommandId;
  FCancelled := 0;
  FState := usOpening;
  FInFlight := False;
  FHasPendingChange := False;
  FHasPendingSubmit := False;
  FSeq := 0;
  FDirtyFields := TDictionary<string, Boolean>.Create;
  FPrevFocusWnd := APrevFocusWnd;
  FRestoreFocus := True;
  FWindow := nil;
end;

destructor TPluginUiSession.Destroy;
begin
  FDirtyFields.Free;
  inherited Destroy;
end;

function TPluginUiSession.GetPluginID: TGUID;
begin
  Result := FPluginID;
end;

function TPluginUiSession.GetPluginName: string;
begin
  Result := FPluginName;
end;

function TPluginUiSession.GetLoadEpoch: UInt64;
begin
  Result := FLoadEpoch;
end;

function TPluginUiSession.GetSessionId: string;
begin
  Result := FSessionId;
end;

function TPluginUiSession.GetCommandId: string;
begin
  Result := FCommandId;
end;

function TPluginUiSession.IsCancelled: Boolean;
begin
  Result := TInterlocked.CompareExchange(FCancelled, 0, 0) <> 0;
end;

procedure TPluginUiSession.Cancel;
begin
  TInterlocked.Exchange(FCancelled, 1);
end;

procedure TPluginUiSession.MarkFieldDirty(const AFieldId: string; ADirty: Boolean);
begin
  if AFieldId = '' then
    Exit;
  if ADirty then
    FDirtyFields.AddOrSetValue(AFieldId, True)
  else
    FDirtyFields.Remove(AFieldId);
end;

function TPluginUiSession.IsFieldDirty(const AFieldId: string): Boolean;
begin
  Result := FDirtyFields.ContainsKey(AFieldId);
end;

function TPluginUiSession.GetDirtyFieldArray: TArray<string>;
var
  K: string;
  I: Integer;
begin
  SetLength(Result, FDirtyFields.Count);
  I := 0;
  for K in FDirtyFields.Keys do
  begin
    Result[I] := K;
    Inc(I);
  end;
end;

function TPluginUiSession.NextSeq: UInt64;
begin
  Inc(FSeq);
  Result := FSeq;
end;

procedure TPluginUiSession.ClearPending;
begin
  FHasPendingChange := False;
  FPendingChange := Default(TPluginUiEvent);
  FHasPendingSubmit := False;
  FPendingSubmit := Default(TPluginUiEvent);
end;

procedure TPluginUiSession.DetachAndCloseWindow(ARestoreFocus: Boolean);
var
  LWnd: TForm;
  LPrev: HWND;
begin
  LWnd := FWindow;
  FWindow := nil;
  LPrev := FPrevFocusWnd;
  FPrevFocusWnd := 0;
  FState := usClosed;
  ClearPending;
  if LWnd <> nil then
  begin
    LWnd.Hide;
    LWnd.Release;
  end;
  if ARestoreFocus and FRestoreFocus and (LPrev <> 0) and IsWindow(LPrev) and IsWindowVisible(LPrev) then
    SetForegroundWindow(LPrev);
end;

{ TPluginUiHost }

constructor TPluginUiHost.Create(AManager: TDeepBasePluginManager;
  APolicy: TPluginPermissionPolicy; AOwnsPolicy: Boolean);
begin
  inherited Create;
  FLifeToken := TPluginUiHostLifeToken.Create(Self);
  FWindowHostAdapter := TPluginUiWindowHostAdapter.Create(FLifeToken);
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
  FSessions := TList<TPluginUiSession>.Create;
  FToastRateLock := TCriticalSection.Create;
  FToastTicks := TObjectDictionary<string, TList<Int64>>.Create([doOwnsValues]);
  FNextRequestId := 0;
  FShuttingDown := 0;
  FHeadlessMode := False;

  if FManager <> nil then
  begin
    FPrevStoppingEvent := FManager.OnPluginStopping;
    FManager.OnPluginStopping := HandlePluginStopping;
    FToastService := TUiToastHostService.Create(FLifeToken);
    FManager.RegisterHostService('ui.toast', FToastService);
  end;
end;

destructor TPluginUiHost.Destroy;
var
  I: Integer;
  LSess: TPluginUiSession;
begin
  TInterlocked.Exchange(FShuttingDown, 1);
  if FLifeToken <> nil then
    FLifeToken.Invalidate;

  if FManager <> nil then
  begin
    FManager.UnregisterHostService('ui.toast');
    FManager.OnPluginStopping := FPrevStoppingEvent;
  end;
  FToastService := nil;

  for I := FSessions.Count - 1 downto 0 do
  begin
    LSess := FSessions[I];
    LSess.Cancel;
    LSess.DetachAndCloseWindow(False);
    LSess._Release;
  end;
  FSessions.Clear;
  FSessions.Free;

  FToastRateLock.Free;
  FToastTicks.Free;

  if FOwnsPolicy then
    FreeAndNil(FPolicy);
  FWindowHostAdapter := nil;
  FLifeToken := nil;
  inherited Destroy;
end;

function TPluginUiHost.IsShuttingDown: Boolean;
begin
  Result := TInterlocked.CompareExchange(FShuttingDown, 0, 0) <> 0;
end;

function TPluginUiHost.NextRequestId: UInt64;
begin
  Result := UInt64(TInterlocked.Increment(FNextRequestId));
end;

function TPluginUiHost.GenerateSessionId(const APluginID: TGUID; ALoadEpoch: UInt64): string;
var
  LRnd: TGUID;
begin
  CreateGUID(LRnd);
  Result := Format('%s:%u:%s', [
    GUIDToShortString(APluginID),
    ALoadEpoch,
    Copy(GUIDToShortString(LRnd), 1, 16)
  ]);
end;

function TPluginUiHost.FindSessionObj(const ASession: IPluginUiSession): TPluginUiSession;
var
  I: Integer;
begin
  Result := nil;
  if ASession = nil then
    Exit;
  for I := 0 to FSessions.Count - 1 do
    if SameText(FSessions[I].SessionId, ASession.SessionId) then
      Exit(FSessions[I]);
end;

function TPluginUiHost.AllowToastRate(const APluginKey: string): Boolean;
var
  LKey: string;
  LList: TList<Int64>;
  LNow: Int64;
  I: Integer;
begin
  LKey := LowerCase(Trim(APluginKey));
  if LKey = '' then
    LKey := '_anon';
  LNow := Int64(GetTickCount64);
  FToastRateLock.Enter;
  try
    if not FToastTicks.TryGetValue(LKey, LList) then
    begin
      LList := TList<Int64>.Create;
      FToastTicks.Add(LKey, LList);
    end;
    for I := LList.Count - 1 downto 0 do
      if LNow - LList[I] > 1000 then
        LList.Delete(I);
    if LList.Count >= 3 then
      Exit(False);
    LList.Add(LNow);
    Result := True;
  finally
    FToastRateLock.Leave;
  end;
end;

procedure TPluginUiHost.EmitToast(const APluginName: string; const AToast: TPluginToastSpec);
var
  LNameCopy: string;
  LToastCopy: TPluginToastSpec;
  LLife: IPluginUiHostLifeToken;
begin
  if IsShuttingDown then
    Exit;
  LNameCopy := APluginName;
  LToastCopy := AToast;
  if TThread.CurrentThread.ThreadID <> MainThreadID then
  begin
    LLife := FLifeToken;
    TThread.ForceQueue(nil, TThreadProcedure(
      procedure
      var
        LHost: TPluginUiHost;
      begin
        LHost := LLife.Host;
        if LHost <> nil then
          LHost.EmitToast(LNameCopy, LToastCopy);
      end));
    Exit;
  end;

  if Assigned(FOnToastEmit) then
    FOnToastEmit(LNameCopy, LToastCopy);
  if FHeadlessMode then
    Exit;

  THbToastStack.Push(
    IfThen(LToastCopy.Title <> '', LToastCopy.Title, LNameCopy),
    LToastCopy.Text,
    ToneToSplashSeverity(LToastCopy.Tone),
    Max(1, Round(LToastCopy.DurationMs / 1000.0)),
    'plugin_' + LNameCopy);
end;

procedure TPluginUiHost.HandlePluginStopping(Sender: TObject;
  const PluginID: TGUID; LoadEpoch: UInt64);
begin
  CloseExistingSessionsForPlugin(PluginID, LoadEpoch);
  if Assigned(FPrevStoppingEvent) then
    FPrevStoppingEvent(Sender, PluginID, LoadEpoch);
end;

procedure TPluginUiHost.CloseExistingSessionsForPlugin(const APluginID: TGUID;
  AOnlyEpoch: UInt64);
var
  I: Integer;
  LSess: TPluginUiSession;
begin
  for I := FSessions.Count - 1 downto 0 do
  begin
    LSess := FSessions[I];
    if (LSess.PluginID = APluginID) and
       ((AOnlyEpoch = 0) or (LSess.LoadEpoch = AOnlyEpoch)) then
    begin
      FSessions.Delete(I);
      LSess.Cancel;
      LSess.DetachAndCloseWindow(False);
      LSess._Release;
    end;
  end;
end;

procedure TPluginUiHost.RemoveSession(const ASession: TPluginUiSession);
var
  LIdx: Integer;
begin
  LIdx := FSessions.IndexOf(ASession);
  if LIdx >= 0 then
  begin
    FSessions.Delete(LIdx);
    ASession._Release;
  end;
end;

function TPluginUiHost.ActiveSessionCount: Integer;
begin
  Result := FSessions.Count;
end;

function TPluginUiHost.ActiveSessionCountFor(const APluginID: TGUID): Integer;
var
  LSess: TPluginUiSession;
begin
  Result := 0;
  for LSess in FSessions do
    if LSess.PluginID = APluginID then
      Inc(Result);
end;

function TryReadClipboardTextSafe(out AText: string): Boolean;
var
  LAttempt: Integer;
begin
  Result := False;
  AText := '';
  for LAttempt := 1 to 4 do
  begin
    try
      if Clipboard.HasFormat(CF_UNICODETEXT) or Clipboard.HasFormat(CF_TEXT) then
      begin
        AText := Clipboard.AsText;
        Exit(True);
      end;
      Exit(False);
    except
      Sleep(15);
    end;
  end;
end;

function TryCaptureSelectedTextFromForeground(out ACapturedText: string): Boolean;
var
  LOldText, LNewText: string;
  LHadOldText: Boolean;
  LSeqBefore: DWORD;
  LInputs: array[0..11] of TInput;
  LCount, LWaitMs: Integer;

  procedure AddKey(AVk: Word; AKeyUp: Boolean);
  begin
    FillChar(LInputs[LCount], SizeOf(TInput), 0);
    LInputs[LCount].Itype := INPUT_KEYBOARD;
    LInputs[LCount].ki.wVk := AVk;
    if AKeyUp then
      LInputs[LCount].ki.dwFlags := KEYEVENTF_KEYUP;
    Inc(LCount);
  end;

begin
  Result := False;
  ACapturedText := '';
  LHadOldText := TryReadClipboardTextSafe(LOldText);
  LSeqBefore := GetClipboardSequenceNumber;

  LCount := 0;
  AddKey(VK_LMENU, True);
  AddKey(VK_RMENU, True);
  AddKey(VK_LSHIFT, True);
  AddKey(VK_RSHIFT, True);
  AddKey(VK_LWIN, True);
  AddKey(VK_RWIN, True);
  AddKey(Ord('L'), True);
  AddKey(Ord('W'), True);
  AddKey(VK_CONTROL, False);
  AddKey(Ord('C'), False);
  AddKey(Ord('C'), True);
  AddKey(VK_CONTROL, True);
  SendInput(LCount, LInputs[0], SizeOf(TInput));

  LWaitMs := 0;
  while LWaitMs < 180 do
  begin
    Sleep(15);
    Inc(LWaitMs, 15);
    if GetClipboardSequenceNumber <> LSeqBefore then
      Break;
  end;

  if GetClipboardSequenceNumber <> LSeqBefore then
  begin
    if TryReadClipboardTextSafe(LNewText) then
    begin
      ACapturedText := Trim(LNewText);
      Result := ACapturedText <> '';
    end;
    if LHadOldText then
    begin
      try
        Clipboard.AsText := LOldText;
      except
      end;
    end;
  end;
end;

function TPluginUiHost.RunPluginCommand(const APluginID: TGUID;
  const ACommandId: string; const AClipboardOverride: string;
  AUseClipboardOverride: Boolean): Boolean;
var
  LEpoch: UInt64;
  LMeta: TPluginUiMetaSnapshot;
  LCmd: TPluginCommandDef;
  LPrefillClip, LHasClipPerm: Boolean;
  LClipText, LSessionId, LReqJson: string;
  LSess: TPluginUiSession;
  LSessIntf: IPluginUiSession;
  LLife: IPluginUiHostLifeToken;
  LManager: TDeepBasePluginManager;
  LPrevFocus: HWND;
  LReqId: UInt64;
  P: string;
begin
  Result := False;
  if IsShuttingDown or (FManager = nil) then
    Exit;

  LEpoch := FManager.GetPluginLoadEpoch(APluginID);
  if LEpoch = 0 then
    Exit;
  if not FManager.GetPluginUiMeta(APluginID, LMeta) then
    Exit;

  LPrefillClip := False;
  for LCmd in LMeta.Commands do
    if SameText(LCmd.Id, ACommandId) then
    begin
      LPrefillClip := LCmd.PrefillClipboard;
      Break;
    end;

  LHasClipPerm := False;
  for P in LMeta.Permissions do
    if SameText(P, 'clipboard.read') then
    begin
      LHasClipPerm := True;
      Break;
    end;

  LPrevFocus := GetForegroundWindow;
  LClipText := '';
  if LPrefillClip and LHasClipPerm and FPolicy.IsPermissionApproved(APluginID, 'clipboard.read') then
  begin
    if AUseClipboardOverride then
      LClipText := AClipboardOverride
    else if not FHeadlessMode then
    begin
      if not TryCaptureSelectedTextFromForeground(LClipText) then
        if TryReadClipboardTextSafe(LClipText) then
          LClipText := Trim(LClipText);
    end;
  end;

  CloseExistingSessionsForPlugin(APluginID, 0);

  LSessionId := GenerateSessionId(APluginID, LEpoch);
  LSess := TPluginUiSession.Create(Self, APluginID, LMeta.Name, LEpoch,
    LSessionId, ACommandId, LPrevFocus);
  LSess._AddRef;
  FSessions.Add(LSess);
  LSess.InFlight := True;

  LReqId := NextRequestId;
  LReqJson := BuildCommandRunRequestJson(LReqId, LSessionId, ACommandId,
    LClipText, LPrefillClip and LHasClipPerm);
  LSessIntf := LSess;
  LLife := FLifeToken;
  LManager := FManager;

  TThread.CreateAnonymousThread(
    procedure
    var
      LRespJson, LErr: string;
      LOk: Boolean;
    begin
      LOk := False;
      LRespJson := '';
      LErr := '';
      if LLife.IsAlive and (not LSessIntf.IsCancelled) then
        LOk := LManager.InvokePluginJsonForEpoch(
          LSessIntf.PluginID, LSessIntf.LoadEpoch, LReqJson, LRespJson, LErr);

      TThread.ForceQueue(nil, TThreadProcedure(
        procedure
        var
          LHost: TPluginUiHost;
          LTarget: TPluginUiSession;
          LResp: TPluginUiResponse;
          LParseErr: string;
        begin
          LHost := LLife.Host;
          if (LHost = nil) or LSessIntf.IsCancelled then
            Exit;
          LTarget := LHost.FindSessionObj(LSessIntf);
          if LTarget = nil then
            Exit;
          if LHost.FManager.GetPluginLoadEpoch(LSessIntf.PluginID) <> LSessIntf.LoadEpoch then
          begin
            LHost.RemoveSession(LTarget);
            Exit;
          end;

          LTarget.InFlight := False;
          if not LOk then
          begin
            if Assigned(LHost.FOnLastError) then
              LHost.FOnLastError(LErr);
            LHost.RemoveSession(LTarget);
            Exit;
          end;

          if not ParsePluginUiResponseJson(LRespJson, LResp, LParseErr) then
          begin
            if Assigned(LHost.FOnLastError) then
              LHost.FOnLastError(LParseErr);
            LHost.RemoveSession(LTarget);
            Exit;
          end;

          LHost.ApplyResponseOnMainThread(LTarget, LResp, True);
        end));
    end).Start;

  Result := True;
end;

procedure TPluginUiHost.QueueSessionEvent(const ASession: TPluginUiSession;
  const AEvent: TPluginUiEvent);
var
  LEvt: TPluginUiEvent;
begin
  if IsShuttingDown or (ASession = nil) or ASession.IsCancelled then
    Exit;

  LEvt := AEvent;
  LEvt.RequestId := NextRequestId;
  LEvt.Seq := ASession.NextSeq;

  if ASession.InFlight then
  begin
    if SameText(LEvt.EventType, 'submit') or SameText(LEvt.EventType, 'select') or
       SameText(LEvt.EventType, 'confirm') then
    begin
      ASession.HasPendingChange := False;
      ASession.PendingSubmit := LEvt;
      ASession.HasPendingSubmit := True;
    end
    else if not ASession.HasPendingSubmit then
    begin
      ASession.PendingChange := LEvt;
      ASession.HasPendingChange := True;
    end;
    Exit;
  end;

  DispatchEventNow(ASession, LEvt);
end;

procedure TPluginUiHost.DispatchEventNow(const ASession: TPluginUiSession;
  const AEvent: TPluginUiEvent);
var
  LSessIntf: IPluginUiSession;
  LLife: IPluginUiHostLifeToken;
  LManager: TDeepBasePluginManager;
  LReqJson: string;
  LEvtCopy: TPluginUiEvent;
begin
  if IsShuttingDown or ASession.IsCancelled then
    Exit;

  ASession.InFlight := True;
  LEvtCopy := AEvent;
  LSessIntf := ASession;
  LLife := FLifeToken;
  LManager := FManager;
  LReqJson := BuildUiEventRequestJson(LEvtCopy);

  TThread.CreateAnonymousThread(
    procedure
    var
      LRespJson, LErr: string;
      LOk: Boolean;
    begin
      LOk := False;
      LRespJson := '';
      LErr := '';
      if LLife.IsAlive and (not LSessIntf.IsCancelled) then
        LOk := LManager.InvokePluginJsonForEpoch(
          LSessIntf.PluginID, LSessIntf.LoadEpoch, LReqJson, LRespJson, LErr);

      TThread.ForceQueue(nil, TThreadProcedure(
        procedure
        var
          LHost: TPluginUiHost;
          LTarget: TPluginUiSession;
        begin
          LHost := LLife.Host;
          if (LHost = nil) or LSessIntf.IsCancelled then
            Exit;
          LTarget := LHost.FindSessionObj(LSessIntf);
          if LTarget <> nil then
            LHost.OnWorkerEventCompleted(LTarget, LEvtCopy, LOk, LRespJson, LErr);
        end));
    end).Start;
end;

procedure TPluginUiHost.OnWorkerEventCompleted(const ASession: TPluginUiSession;
  const AEvent: TPluginUiEvent; AInvokeOk: Boolean; const ARespJson, AInvokeErr: string);
var
  LResp: TPluginUiResponse;
  LParseErr: string;
  LNextEvt: TPluginUiEvent;
begin
  ASession.InFlight := False;

  if IsShuttingDown or ASession.IsCancelled then
    Exit;
  if FManager.GetPluginLoadEpoch(ASession.PluginID) <> ASession.LoadEpoch then
  begin
    ASession.Cancel;
    ASession.DetachAndCloseWindow(False);
    RemoveSession(ASession);
    Exit;
  end;

  if (AEvent.Seq = ASession.Seq) or SameText(AEvent.EventType, 'submit') or
     SameText(AEvent.EventType, 'select') or SameText(AEvent.EventType, 'confirm') then
  begin
    if not AInvokeOk then
    begin
      if Assigned(FOnLastError) then
        FOnLastError(AInvokeErr);
      if ASession.Window is TPluginFormWindow then
        TPluginFormWindow(ASession.Window).ApplyError(AInvokeErr);
    end
    else if not ParsePluginUiResponseJson(ARespJson, LResp, LParseErr) then
    begin
      if Assigned(FOnLastError) then
        FOnLastError(LParseErr);
      if ASession.Window is TPluginFormWindow then
        TPluginFormWindow(ASession.Window).ApplyError(LParseErr);
    end
    else
      ApplyResponseOnMainThread(ASession, LResp, False);
  end;

  if (not ASession.IsCancelled) and (ASession.State <> usClosed) then
  begin
    if ASession.HasPendingSubmit then
    begin
      LNextEvt := ASession.PendingSubmit;
      ASession.HasPendingSubmit := False;
      DispatchEventNow(ASession, LNextEvt);
    end
    else if ASession.HasPendingChange then
    begin
      LNextEvt := ASession.PendingChange;
      ASession.HasPendingChange := False;
      DispatchEventNow(ASession, LNextEvt);
    end;
  end;
end;

procedure TPluginUiHost.ApplyResponseOnMainThread(const ASession: TPluginUiSession;
  const AResp: TPluginUiResponse; AIsInitialCommand: Boolean);
begin
  if not AResp.Ok then
  begin
    if Assigned(FOnLastError) then
      FOnLastError(AResp.Error);
    if ASession.Window is TPluginFormWindow then
      TPluginFormWindow(ASession.Window).ApplyError(AResp.Error)
    else if AIsInitialCommand then
      RemoveSession(ASession);
    Exit;
  end;

  if AResp.HasToast then
    EmitToast(ASession.PluginName, AResp.Toast);

  if AResp.CloseWindow then
  begin
    ASession.Cancel;
    ASession.DetachAndCloseWindow(True);
    RemoveSession(ASession);
    Exit;
  end;

  if AResp.HasPatch and (ASession.Window <> nil) then
  begin
    if ASession.Window is TPluginFormWindow then
      TPluginFormWindow(ASession.Window).ApplyPatch(AResp.Patch)
    else if (ASession.Window is TPluginPickerWindow) and AResp.Patch.HasPickerItems then
      TPluginPickerWindow(ASession.Window).ReplaceItems(AResp.Patch.PickerItems);
  end;

  case AResp.UiKind of
    purForm:
      OpenFormWindow(ASession, AResp.Form);
    purPicker:
      OpenPickerWindow(ASession, AResp.Picker);
    purDialog:
      OpenDialogWindow(ASession, AResp.Dialog);
    purToast, purNone:
      if AIsInitialCommand then
      begin
        ASession.State := usClosed;
        RemoveSession(ASession);
      end;
  end;
end;

procedure TPluginUiHost.OpenFormWindow(const ASession: TPluginUiSession;
  const ASpec: TPluginFormSpec);
var
  LWin: TPluginFormWindow;
begin
  ASession.RestoreFocus := ASpec.RestoreFocus;
  ASession.State := usOpen;
  if FHeadlessMode then
    Exit;
  LWin := TPluginFormWindow.CreatePluginForm(FWindowHostAdapter, ASession, ASpec);
  ASession.Window := LWin;
  LWin.Show;
  SetForegroundWindow(LWin.Handle);
end;

procedure TPluginUiHost.OpenPickerWindow(const ASession: TPluginUiSession;
  const ASpec: TPluginPickerSpec);
var
  LWin: TPluginPickerWindow;
begin
  ASession.RestoreFocus := ASpec.RestoreFocus;
  ASession.State := usOpen;
  if FHeadlessMode then
    Exit;
  LWin := TPluginPickerWindow.CreatePluginPicker(FWindowHostAdapter, ASession, ASpec);
  ASession.Window := LWin;
  LWin.Show;
  SetForegroundWindow(LWin.Handle);
end;

procedure TPluginUiHost.OpenDialogWindow(const ASession: TPluginUiSession;
  const ASpec: TPluginDialogSpec);
var
  LWin: TPluginDialogWindow;
begin
  ASession.State := usOpen;
  if FHeadlessMode then
    Exit;
  LWin := TPluginDialogWindow.CreatePluginDialog(FWindowHostAdapter, ASession, ASpec);
  ASession.Window := LWin;
  LWin.Show;
  SetForegroundWindow(LWin.Handle);
end;

end.

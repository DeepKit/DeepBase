{==============================================================================
  DeepBase.ManagedWorker - TManagedWorker：后台工作线程生命周期统一纪律组件

  问题（全库审计 T3 / WO-20260919-AUDIT-乙 B4）：同一模式反复出现——
  匿名线程/后台 worker 未 WaitFor 即销毁宿主、FreeOnTerminate 运行中翻转、
  超时抛弃线程造成对象所有权二义。

  纪律：把「取消 → WaitFor → 置 nil」三步封装进组件 Destroy，调用方只暴露
  必要生命周期与 API：
    Create(proc) / Start / Cancel / Wait(ms) / Finished / Evacuate / JoinTimeoutMs
  - FreeOnTerminate 恒为 False（消灭 RTL 自动释放与外部引用的竞态）；
  - 协作式取消：Cancel 置位 CancelEvent 并 Terminate；工作体用
    CancelEvent.WaitFor(ms) 替代 Sleep 即可协作退出（TThread.CheckTerminated 亦可）；
  - Destroy 默认 JoinTimeoutMs=0：Cancel → 无限 WaitFor → 释放（与改动前一致，
    避免「Destroy 已返回但线程仍活着碰已释放状态」的所有权二义）；
  - 仅当调用方显式 JoinTimeoutMs>0：Cancel → Wait(timeout)；成功则 WaitFor→释放；
    超时则 detach 到隔离 twin，由看护回收。DeepPulse 是第一个真实使用方；
  - Evacuate：显式超时抛弃出口（不等 Destroy）；移交后调用方不得再 Free 本对象。
  - DoneEvent / FFinished 在 TCoreThread.DoTerminate 发布：RTL ThreadProc 的
    finally 无条件调用 DoTerminate，即使 Terminate 抢在 Execute 之前（跳过
    Execute）也会置位，Destroy Join 不会永久挂起。

  法源：WO-20260919-AUDIT-乙 §B4；H9。
 ==============================================================================}
unit DeepBase.ManagedWorker;

{$R+.}{$WARNINGS ON}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  System.Threading, Winapi.Windows;

type
  /// <summary>单后台工作线程的生命周期管理器：取消→WaitFor→释放 内聚于 Destroy。</summary>
  TManagedWorker = class sealed
  strict private
    type
      /// <summary>内部线程壳：仅承载工作体与完成事件，生命周期恒由 TManagedWorker 管。</summary>
      TCoreThread = class(TThread)
      private
        FProc: TThreadProcedure;
        FOwner: TManagedWorker;
        FDoneEvent: TEvent;
      protected
        procedure Execute; override;
        procedure DoTerminate; override;
      public
        constructor Create(const AProc: TThreadProcedure; AOwner: TManagedWorker;
          ADoneEvent: TEvent);
      end;

      /// <summary>隔离看护线程：周期性回收已结束的被隔离 worker。</summary>
      TJanitor = class(TThread)
      protected
        procedure Execute; override;
      end;

    class var FQuarantineLock: TCriticalSection;
    class var FQuarantine: TList<TManagedWorker>;
    class var FJanitor: TJanitor;
    class var FJanitorStop: TEvent;

    class procedure EnsureJanitor; static;
  strict private
    FThread: TCoreThread;
    FName: string;
    FCancelEvent: TEvent;
    FDoneEvent: TEvent;
    FFinished: Boolean;          // 原子语义：仅由线程终态置 True，外部只读
    FEvacuated: Boolean;         // 仅 FQuarantineLock 内读写（或 Destroy detach 路径）
    FJoinTimeoutMs: Cardinal;
    /// <summary>隔离 twin：不创建新线程，仅承接 detach 的存活资源。</summary>
    constructor CreateQuarantineShell(const AName: string);
    function GetFinished: Boolean;
  public
    /// <summary>仅供本单元 initialization/finalization 使用：类外无法触达 strict private 类变量，经此收口。</summary>
    class procedure InitQuarantine; static;
    class procedure DoneQuarantine; static;
    /// <summary>清扫隔离区内已结束的 worker 并回收其资源。</summary>
    class procedure SweepQuarantine; static;
    /// <summary>诊断口径：当前仍在隔离区的 worker 数（含已结待扫/仍挂起）。供门禁与压测断言“无泄漏”。</summary>
    class function QuarantinedWorkerCount: Integer; static;
    /// <summary>创建但不启动。AName 仅用于调试诊断。</summary>
    constructor Create(const AProcedure: TThreadProcedure; const AName: string = '');
    /// <summary>默认无限 WaitFor；仅 JoinTimeoutMs&gt;0 时有界等待并可 quarantine detach。</summary>
    destructor Destroy; override;
    procedure Start;
    /// <summary>协作式取消：置 CancelEvent + Terminate。不阻塞。</summary>
    procedure Cancel;
    /// <summary>等待结束。返回 True=已结束；False=超时（调用方可 Continue 等待或 Evacuate）。</summary>
    function Wait(ATimeoutMs: Cardinal): Boolean; overload;
    function Wait: Boolean; overload;
    /// <summary>显式超时抛弃出口：移交隔离区，本对象此后不得再被调用方 Free。</summary>
    procedure Evacuate;
    /// <summary>协作退出信号：工作体内 CancelEvent.WaitFor(INFINITE/超时) 检测。</summary>
    property CancelEvent: TEvent read FCancelEvent;
    property Finished: Boolean read GetFinished;
    property Name: string read FName;
    /// <summary>0=Destroy 无限等待（默认）；&gt;0 才启用有界 Destroy+隔离移交。</summary>
    property JoinTimeoutMs: Cardinal read FJoinTimeoutMs write FJoinTimeoutMs;
    /// <summary>诊断：底层 TThread 状态（次序矩阵看门狗 FAIL 文案用）。</summary>
    function CoreStarted: Boolean;
    function CoreSuspended: Boolean;
    function CoreTerminated: Boolean;
  end;

implementation

{ TManagedWorker }

class procedure TManagedWorker.InitQuarantine;
begin
  FQuarantineLock := TCriticalSection.Create;
  FQuarantine := TList<TManagedWorker>.Create;
end;

class procedure TManagedWorker.DoneQuarantine;
var
  Deadline: TDateTime;
begin
  if FQuarantineLock = nil then
    Exit;
  // 看护线程本身遵守本组件纪律：停 → WaitFor → 释放；隔离区中仍挂起的
  // worker 不等待（维持终态一致的受控保留，由 OS 于进程退出回收）
  FQuarantineLock.Enter;
  try
    if FJanitor <> nil then
    begin
      FJanitorStop.SetEvent;
      FJanitor.WaitFor;
      FreeAndNil(FJanitor);
    end;
  finally
    FQuarantineLock.Leave;
  end;

  // 终态清扫：回收所有已结束的隔离区 worker，等待最近刚退出的线程
  Deadline := Now + (500.0 / 86400000.0);
  repeat
    SweepQuarantine;
    if (QuarantinedWorkerCount = 0) or (Now >= Deadline) then
      Break;
    Sleep(10);
  until False;
  SweepQuarantine;

  FQuarantineLock.Enter;
  try
    FreeAndNil(FQuarantine);
    FreeAndNil(FJanitorStop);
  finally
    FQuarantineLock.Leave;
    FreeAndNil(FQuarantineLock);
  end;
end;

class function TManagedWorker.QuarantinedWorkerCount: Integer;
begin
  FQuarantineLock.Enter;
  try
    Result := 0;
    if FQuarantine <> nil then
      Result := FQuarantine.Count;
  finally
    FQuarantineLock.Leave;
  end;
end;

class procedure TManagedWorker.EnsureJanitor;
begin
  FQuarantineLock.Enter;
  try
    if FJanitorStop = nil then
      FJanitorStop := TEvent.Create(nil, True, False, '');
    if (FJanitor <> nil) and FJanitor.Finished then
    begin
      // 上一轮隔离已扫完，看护线程自然退出：回收后按需重建（避免重复登记泄漏）
      FJanitor.WaitFor;
      FreeAndNil(FJanitor);
    end;
    if FJanitor = nil then
    begin
      FJanitorStop.ResetEvent;
      FJanitor := TJanitor.Create(False);
    end;
  finally
    FQuarantineLock.Leave;
  end;
end;

class procedure TManagedWorker.SweepQuarantine;
var
  I: Integer;
  W: TManagedWorker;
begin
  if FQuarantineLock = nil then
    Exit;
  FQuarantineLock.Enter;
  try
    if FQuarantine = nil then
      Exit;
    I := 0;
    while I < FQuarantine.Count do
    begin
      W := FQuarantine[I];
      if W.FFinished then
      begin
        // 已结束：线程对象可安全 WaitFor+Free（线程已退出，WaitFor 立即返回）
        FQuarantine.Delete(I);
        if W.FThread <> nil then
        begin
          W.FThread.WaitFor;
          FreeAndNil(W.FThread);
        end;
        W.Free;
      end
      else
        Inc(I);
    end;
  finally
    FQuarantineLock.Leave;
  end;
end;

constructor TManagedWorker.Create(const AProcedure: TThreadProcedure; const AName: string);
begin
  inherited Create;
  FName := AName;
  FJoinTimeoutMs := 0; // 默认无限等待：保持既有调用方 Destroy 语义
  FCancelEvent := TEvent.Create(nil, True, False, '');
  FDoneEvent := TEvent.Create(nil, True, False, '');
  FThread := TCoreThread.Create(AProcedure, Self, FDoneEvent);
  // FreeOnTerminate 恒 False：生命周期唯一真相源在本组件
end;

constructor TManagedWorker.CreateQuarantineShell(const AName: string);
begin
  // Gate 0：不新建单元；twin 仅承接已 detach 的存活线程资源，禁止再造 TCoreThread。
  inherited Create;
  FName := AName;
  FJoinTimeoutMs := 0;
  FThread := nil;
  FCancelEvent := nil;
  FDoneEvent := nil;
  FFinished := False;
  FEvacuated := True;
end;

destructor TManagedWorker.Destroy;
var
  Twin: TManagedWorker;
  Joined: Boolean;
begin
  // 看护回收路径：对象已在隔离区，线程必已结束（Sweep 以 FFinished 为凭据）。
  if FEvacuated then
  begin
    if FThread <> nil then
    begin
      FThread.WaitFor;
      FreeAndNil(FThread);
    end;
    FreeAndNil(FCancelEvent);
    FreeAndNil(FDoneEvent);
    inherited;
    Exit;
  end;

  if FThread <> nil then
  begin
    // Never started (still create-suspended): do not Wait DoneEvent — Execute /
    // DoTerminate never ran. Free the TThread; ShutdownThread Terminates,
    // Resumes, and Joins (System.Classes TThread.ShutdownThread).
    if not FThread.Started then
    begin
      FreeAndNil(FThread);
      FreeAndNil(FCancelEvent);
      FreeAndNil(FDoneEvent);
      inherited;
      Exit;
    end;

    if not FFinished then
      Cancel;
    // 0 = 无限等待（不可写成 Wait(0)：TEvent.WaitFor(0) 是立即轮询）。
    // 先等 DoneEvent，确保工作体已退出后再 WaitFor 收句柄——与改动前 Destroy 同序。
    if FJoinTimeoutMs = 0 then
      Joined := Wait(INFINITE)
    else
      Joined := Wait(FJoinTimeoutMs);

    if Joined then
    begin
      FThread.WaitFor;
      FreeAndNil(FThread);
    end
    else
    begin
      // 仅显式超时：detach 到隔离 twin，Destroy 有界返回。
      Twin := TManagedWorker.CreateQuarantineShell(FName);
      Twin.FThread := FThread;
      Twin.FCancelEvent := FCancelEvent;
      Twin.FDoneEvent := FDoneEvent;
      Twin.FFinished := FFinished;
      FThread.FOwner := Twin;
      FThread := nil;
      FCancelEvent := nil;
      FDoneEvent := nil;
      FQuarantineLock.Enter;
      try
        EnsureJanitor;
        FQuarantine.Add(Twin);
      finally
        FQuarantineLock.Leave;
      end;
    end;
  end;
  FreeAndNil(FCancelEvent);
  FreeAndNil(FDoneEvent);
  inherited;
end;

function TManagedWorker.GetFinished: Boolean;
begin
  Result := FFinished;
end;

function TManagedWorker.CoreStarted: Boolean;
begin
  Result := (FThread <> nil) and FThread.Started;
end;

function TManagedWorker.CoreSuspended: Boolean;
begin
  Result := (FThread <> nil) and FThread.Suspended;
end;

function TManagedWorker.CoreTerminated: Boolean;
begin
  Result := (FThread <> nil) and FThread.Terminated;
end;

procedure TManagedWorker.Start;
begin
  FThread.Start;
end;

procedure TManagedWorker.Cancel;
begin
  if FCancelEvent <> nil then
    FCancelEvent.SetEvent;
  if FThread <> nil then
    FThread.Terminate;
end;

function TManagedWorker.Wait(ATimeoutMs: Cardinal): Boolean;
begin
  Result := (FDoneEvent.WaitFor(ATimeoutMs) = wrSignaled);
end;

function TManagedWorker.Wait: Boolean;
begin
  Result := Wait(INFINITE);
end;

procedure TManagedWorker.Evacuate;
begin
  // 隔离决策与清扫互斥：防止 Sweep 并发判定后双道释放；FEvacuated 保证幂等
  FQuarantineLock.Enter;
  try
    if FEvacuated then
      Exit; // 已隔离：重复 Evacuate 不得二次登记
    FEvacuated := True;
    // Never-started：Cancel 只能 Terminate；须 Resume/Start 才会跑 ThreadProc→DoTerminate。
    // 直接 Free 挂起壳，交 RTL ShutdownThread Join，避免隔离区永等 FFinished。
    if (FThread <> nil) and not FThread.Started then
    begin
      FreeAndNil(FThread);
      FFinished := True;
      FreeAndNil(FCancelEvent);
      FreeAndNil(FDoneEvent);
      Exit;
    end;
    Cancel;
    EnsureJanitor;
    FQuarantine.Add(Self);
  finally
    FQuarantineLock.Leave;
  end;
end;

{ TManagedWorker.TCoreThread }

constructor TManagedWorker.TCoreThread.Create(const AProc: TThreadProcedure;
  AOwner: TManagedWorker; ADoneEvent: TEvent);
begin
  inherited Create(True); // suspended：Start 前一切引用可确定
  FreeOnTerminate := False;
  FProc := AProc;
  FOwner := AOwner;
  FDoneEvent := ADoneEvent;
end;

procedure TManagedWorker.TCoreThread.Execute;
begin
  if Assigned(FProc) then
    FProc();
end;

procedure TManagedWorker.TCoreThread.DoTerminate;
begin
  // RTL ThreadProc finally 无条件调用此处：Execute 被 Terminated 跳过时也走这里。
  // 顺序契约：先 FFinished、后 DoneEvent（SetEvent 即发布点/内存屏障）。
  FOwner.FFinished := True;
  if FDoneEvent <> nil then
    FDoneEvent.SetEvent;
  inherited;
end;

{ TManagedWorker.TJanitor }

procedure TManagedWorker.TJanitor.Execute;
begin
  while not Terminated do
  begin
    if TManagedWorker.FJanitorStop.WaitFor(500) = wrSignaled then
      Break;
    TManagedWorker.SweepQuarantine;
  end;
end;

initialization
  TManagedWorker.InitQuarantine;

finalization
  TManagedWorker.DoneQuarantine;

end.

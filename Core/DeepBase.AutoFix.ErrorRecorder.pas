{ ============================================================================
  DeepBase.AutoFix.ErrorRecorder

  Records runtime exceptions to JSONL for the AutoFix loop.
  Only active when --autofix-mode is on the command line.

  Captures:
    L1: Application.OnException (VCL main thread)  -- via DeepBase.AutoFix.VclHook
    L2: System.ExceptProc (global unhandled, all threads)
    L3: SafeRun wrapper (DeepBase managed threads) -- via RecordFromSafeRun

  Handler contract (WO-20261031-AUTOFIX-DIFF, hardening design §2):
    The L2 hook is installed unconditionally at Install time (not gated on
    --autofix-mode). Its body is allocation-free: it asks the wired
    TUnhandledRecordProc (implemented by CrashDumper, composing unit = the
    facade) to append one preallocated-buffer record, then ALWAYS falls
    back -- ChainedExceptProc when a host opted in, else the RTL handler
    captured at Install (System.SysUtils's ExceptHandler = ShowException +
    Halt), else a bare ShowException + TerminateAtFault last resort. This
    restores the pre-work-order baseline behaviour (§4.2 of round 3).

    WHY the fallback is back: the round-2 theory that ShowException's modal
    MessageBox deadlocks via TSF/loader-lock was superseded by the round-4
    closure -- the crash cause was jpTSF.ime's own DllMain (NULL_CLASS_PTR_
    READ under LdrpCallInitRoutine), our handlers are not on that stack, and
    the baseline world ran this exact fallback for years on machines with
    the same IME installed. Recording stays one-shot per process; a healthy
    launch still performs zero file IO (Property 19).

    The confirmed-fatal contract is preserved without managed code: when
    SelfTerminator.IsFatal AND TerminationConfirmed, the record is marked
    fatal_confirmed and the handler terminates the process with exit code 2
    instead of falling back (the old path called HandleFatal, which built
    strings and wrote exit-reason.json from inside the exception dispatcher).

  Usage:
    TAutoFixErrorRecorder.Install;  // one line in .dpr (or AutoFix.Install facade)

  See: design v2.0 §3.1 / §4.2
  ============================================================================ }

unit DeepBase.AutoFix.ErrorRecorder;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  Winapi.Windows,
  DeepBase.AutoFix.StackWalker;

type
  TExceptProcType = procedure(ExceptObject: TObject; ExceptAddr: Pointer);

  /// <summary>Writer for the ExceptProc termination path's minimal record.
  /// Implemented by DeepBase.AutoFix.CrashDumper.WriteUnhandledRecordRaw (the
  /// single fault-log writer) and wired by the DeepBase.AutoFix facade at
  /// Install. This unit must NOT import CrashDumper: CrashDumper already
  /// imports this unit, and a second direction is a circular unit
  /// reference.</summary>
  TUnhandledRecordProc = procedure(AExceptObject: TObject;
    AExceptAddr: Pointer; AIsMainThread, AFatalConfirmed: Boolean);

  TAutoFixErrorRecorder = class
  private class var
    FInstalled: Boolean;
    FActive: Boolean;
    FRunId: string;
    FIteration: Integer;
    FOutputDir: string;
    FCurrentScenario: string;
    FTotalErrors: Integer;
    FActiveWriters: Integer;
    FShuttingDown: Boolean;
    FLock: TCriticalSection;
    FFileStream: TStreamWriter;
    FOldExceptProc: TExceptProcType;
    FChainedExceptProc: TExceptProcType;
    FUnhandledRecordProc: TUnhandledRecordProc;
    FHasTimestampOverride: Boolean;
    FOverrideLocalTime: TDateTime;
    FOverrideUtcOffsetMinutes: Integer;
  private
    class procedure ParseCommandLine;
    class procedure OpenLogFile;
    class function BuildDedupKey(const AClass, AModuleName: string;
      ARva: NativeUInt; const AScenario: string): string;
    class function EscapeJson(const S: string): string;
    class function FormatHex(AValue: NativeUInt): string;
    class function GetCurrentScenarioSafe: string; static;
    class function NewRunId: string;
    class function StackToJson(const AStack: TArray<TStackFrame>): string;
  public
    /// <summary>Install AutoFix error recording (core, cross-platform).
    /// Works for both VCL and FMX projects.
    /// VCL projects can additionally call TAutoFixVclHook.Install for L1 capture.</summary>
    class procedure Install;
    /// <summary>Record an exception. Public for adapters (VCL hook, SafeRun, etc).</summary>
    class procedure WriteRecord(E: Exception; AExceptAddr: Pointer;
      const AContext, AThread: string;
      const AParams: string = ''; const AState: string = '');
    /// <summary>Record an exception from SafeRun or thread wrapper.</summary>
    class procedure RecordFromSafeRun(E: Exception; const AContext: string);
    /// <summary>Resolve an address to module name + base + RVA.</summary>
    class function ResolveModule(AAddr: Pointer; out AModuleName: string;
      out AModuleBase: NativeUInt; out ARva: NativeUInt): Boolean;
    /// <summary>Internal hook used by AutoFixGlobalExceptHandler. Public so
    /// the handler procedure (file scope) can chain the previous handler.</summary>
    class property OldExceptProc: TExceptProcType read FOldExceptProc;
    /// <summary>Downstream hook the global handler calls after recording.
    /// nil by default, and nil is the correct value: the RTL default
    /// (System.SysUtils.ExceptHandler) ends in a modal MessageBox that
    /// WO-20261028-CRASH-013 proved causes a loader-lock deadlock. Hosts
    /// opt in explicitly with SetFallbackExceptProc before Install.</summary>
    class property ChainedExceptProc: TExceptProcType read FChainedExceptProc;
    /// <summary>Opt in to a downstream ExceptProc hook. Must be called
    /// BEFORE Install. Pass nil to clear. When no hook is opted in, the
    /// handler falls back to the RTL handler captured at Install
    /// (ShowException + Halt) -- baseline behaviour.</summary>
    class procedure SetFallbackExceptProc(AProc: TExceptProcType);
    /// <summary>Wire the minimal unhandled-record writer (composer = the
    /// DeepBase.AutoFix facade; implementation = CrashDumper). Nil (default)
    /// means the handler falls back without recording.</summary>
    class procedure SetUnhandledRecordWriter(AProc: TUnhandledRecordProc);
    /// <summary>True if autofix mode is active.</summary>
    class property Active: Boolean read FActive;
    /// <summary>True once the global hook has been installed. Read by hosts
    /// that want to prove the guard was in place before their own startup
    /// code ran (a .dpr cannot observe unit initialization any other way).</summary>
    class property Installed: Boolean read FInstalled;
    /// <summary>Current run ID (UUID v4 string, lower-case, no braces).</summary>
    class property RunId: string read FRunId;
    /// <summary>Current iteration number.</summary>
    class property Iteration: Integer read FIteration;
    /// <summary>Output directory for JSONL files.</summary>
    class property OutputDir: string read FOutputDir;
    /// <summary>Total number of errors recorded since Install (thread-safe).</summary>
    class property TotalErrors: Integer read FTotalErrors;
    /// <summary>Set the currently executing scenario under the recorder lock.</summary>
    class procedure SetCurrentScenario(const AName: string);
    /// <summary>Wait for in-flight writers and close runtime-errors.jsonl.
    /// Called by SelfTerminator on the confirmed termination path so the
    /// log is complete before Halt.</summary>
    class procedure CloseLogFile;
    /// <summary>Name of the currently executing scenario. Thread-safe snapshot.</summary>
    class property CurrentScenario: string read GetCurrentScenarioSafe;
    /// <summary>Test scaffold: forces autofix mode active with the supplied
    /// run_id / output dir / iteration, opens runtime-errors.jsonl, but does
    /// NOT replace System.ExceptProc. Pair with ResetForTest in TearDown.
    /// Production callers must use Install instead.</summary>
    class procedure ActivateForTest(const ARunId, AOutputDir: string;
      AIteration: Integer = 1);
    /// <summary>Test scaffold: closes the log file and resets every class-
    /// level field touched by ActivateForTest / Install. Safe to call when
    /// nothing was activated.</summary>
    class procedure ResetForTest;
    /// <summary>Test scaffold: puts Install back to its pre-install state --
    /// FInstalled/FActive cleared, hook state dropped, and System.ExceptProc
    /// restored to the value Install captured (the RTL handler). ResetForTest
    /// alone cannot do this because Install replaces the hook even without
    /// --autofix-mode. Test code only; never call at runtime.</summary>
    class procedure ResetInstallStateForTest;
    /// <summary>Format a local timestamp with an explicit UTC offset (minutes).</summary>
    class function FormatTimestampWithOffset(const ALocalTime: TDateTime;
      AUtcOffsetMinutes: Integer): string; static;
    /// <summary>Format current local time with the host's actual UTC offset (B14-01 SSOT).</summary>
    class function FormatCurrentTimestamp: string; static;
    /// <summary>Test seam: inject fixed local time and UTC offset minutes.</summary>
    class procedure SetTimestampSourceForTest(const ALocalTime: TDateTime;
      AUtcOffsetMinutes: Integer);
    /// <summary>Test seam: restore live host clock and timezone offset.</summary>
    class procedure ResetTimestampSourceForTest;
  end;

implementation

uses
  System.IOUtils, System.StrUtils, System.DateUtils,
  DeepBase.AutoFix.SelfTerminator;

threadvar
  GInHandler: Boolean;

procedure AutoFixGlobalExceptHandler(ExceptObject: TObject; ExceptAddr: Pointer); forward;

/// <summary>End the process at the point of failure, without running unit
/// finalization. Halt() looks equivalent but it runs every unit's finalization
/// section, which tears FMX down and unloads the TSF client DLLs while the
/// state that raised the exception is still live. On this host that produced a
/// *second* fault inside ntdll!RtlAllocateHeap+0x20
/// (cmp dword ptr [rbx+10h],0DDEEDDEEh -- the heap-signature check) stacked on
/// top of the original one, i.e. one defect reported as two crashes.
/// TerminateProcess ends the process where it broke; the recorder's writer is
/// AutoFlush, so nothing that was already written is lost.</summary>
procedure TerminateAtFault(ACode: Integer);
begin
  TerminateProcess(GetCurrentProcess, DWORD(ACode));
  // TerminateProcess only returns when it fails (e.g. access denied on a
  // protected handle). Fall back to the abrupt RTL exit so the process still
  // cannot resume an unwound exception dispatcher.
  ExitProcess(DWORD(ACode));
end;

{ Global ExceptProc handler -- standalone procedure with the exact TExceptProc
  signature, forward-declared above so Install can take its address with @.
  Contract (unit header): one allocation-free minimal record, then ALWAYS fall
  back. Runs inside the exception dispatcher -- nothing here may allocate,
  take a lock, or perform file IO directly. }
procedure AutoFixGlobalExceptHandler(ExceptObject: TObject; ExceptAddr: Pointer);
var
  LMask:  UINT;
  LChain: TExceptProcType;
  LWriter: TUnhandledRecordProc;
  LReentrant, LFatalConfirmed: Boolean;
begin
  // Re-entry guard. A fault inside our own record path lands back here;
  // recursing would turn a single error into unbounded exception nesting
  // (the 0xC00000FD class).
  LReentrant := GInHandler;
  if not LReentrant then
  begin
    GInHandler := True;
    try
      if (ExceptObject is Exception) then
      begin
        // 确认型自杀契约（A2-03）：IsFatal 且宿主已 ConfirmTermination 时，
        // 记录带 fatal_confirmed 标记后以码 2 终止——不回落弹窗。判定全部是
        // 类层次只读操作；TerminateAtFault 不运行任何 finalization。
        LFatalConfirmed :=
          TAutoFixSelfTerminator.IsFatal(Exception(ExceptObject)) and
          TAutoFixSelfTerminator.TerminationConfirmed;

        // 最小记录走预分配缓冲 + 单一写者（CrashDumper，经 facade 接线）。
        // 未接线（nil）时跳过记录直接回落。线程名用裸比较，不碰
        // TThread.CurrentThread（它会为当前线程构造 TThread 实例——分配）。
        LWriter := TAutoFixErrorRecorder.FUnhandledRecordProc;
        if Assigned(LWriter) then
          LWriter(ExceptObject, ExceptAddr,
            GetCurrentThreadId = MainThreadID, LFatalConfirmed);

        if LFatalConfirmed then
        begin
          LMask := SetErrorMode(SEM_FAILCRITICALERRORS or SEM_NOGPFAULTERRORBOX);
          if LMask <> (LMask or SEM_FAILCRITICALERRORS or SEM_NOGPFAULTERRORBOX) then
            SetErrorMode(LMask or SEM_FAILCRITICALERRORS or SEM_NOGPFAULTERRORBOX);
          TerminateAtFault(2);
        end;
      end;
    finally
      GInHandler := False;
    end;
  end;

  // A nested failure means our own recording path is broken. Retrying the
  // chain would just re-enter it; fail fast and silently instead.
  if LReentrant then
  begin
    SetErrorMode(SEM_FAILCRITICALERRORS or SEM_NOGPFAULTERRORBOX);
    TerminateAtFault(1);
  end;

  // 兜底永在（硬约束 2）：宿主显式接管 > Install 时捕获的 RTL 处理器
  // （SysUtils ExceptHandler = ShowException + Halt，基线行为）> 裸 System
  // 宿主的等价兜底。不再有「为空则 TerminateAtFault」的静默终局。
  LChain := TAutoFixErrorRecorder.ChainedExceptProc;
  if not Assigned(LChain) then
    LChain := TAutoFixErrorRecorder.OldExceptProc;
  if Assigned(LChain) then
  begin
    LChain(ExceptObject, ExceptAddr);
    Exit;
  end;

  // 裸 System 宿主（理论分支，SysUtils 未初始化）：等价 RTL 兜底。
  // SEM_* flags mask Win32 error dialogs only; they never touch the Delphi
  // exception path, so ordinary except blocks still see exceptions normally.
  if ExceptObject is Exception then
    ShowException(Exception(ExceptObject), ExceptAddr);
  LMask := SetErrorMode(SEM_FAILCRITICALERRORS or SEM_NOGPFAULTERRORBOX);
  if LMask <> (LMask or SEM_FAILCRITICALERRORS or SEM_NOGPFAULTERRORBOX) then
    SetErrorMode(LMask or SEM_FAILCRITICALERRORS or SEM_NOGPFAULTERRORBOX);
  TerminateAtFault(1);
end;

{ TAutoFixErrorRecorder }

class procedure TAutoFixErrorRecorder.SetFallbackExceptProc(AProc: TExceptProcType);
begin
  FChainedExceptProc := AProc;
end;

class procedure TAutoFixErrorRecorder.SetUnhandledRecordWriter(
  AProc: TUnhandledRecordProc);
begin
  FUnhandledRecordProc := AProc;
end;

class procedure TAutoFixErrorRecorder.Install;
begin
  if FInstalled then Exit;
  FInstalled := True;

  ParseCommandLine;

  // L2: System.ExceptProc, replaced unconditionally (WO-20261031-AUTOFIX-DIFF).
  // The 15:25 gate (if FActive) is removed together with the "39/40 vs 20/20"
  // data it cited -- retracted in round 3 (§5: same-window A and C were both
  // 20/20; the crash differences between groups were IME load-rate drift, and
  // round 4 + the minidump pinned the cause on jpTSF.ime's DllMain, not on
  // anything this hook does). With the hardened handler (allocation-free
  // record + unconditional fallback) the hook is baseline-parity: an escaped
  // exception is recorded once and the RTL's own ShowException+Halt path
  // still runs.
  if not Assigned(FLock) then
    FLock := TCriticalSection.Create;

  // Capture the previous value (the RTL handler installed by
  // System.SysUtils.InitExceptions: ExceptHandler = ShowException + Halt).
  // It is the fallback the handler chains to when no host opted in via
  // SetFallbackExceptProc. ResetInstallStateForTest restores it.
  @FOldExceptProc := System.ExceptProc;
  // FChainedExceptProc is left alone here: SetFallbackExceptProc may have
  // registered a downstream hook; nil (the default) means "fall to
  // FOldExceptProc".
  System.ExceptProc := @AutoFixGlobalExceptHandler;

  if not FActive then Exit;

  if FRunId = '' then
    FRunId := NewRunId;

  FShuttingDown := False;
  FActiveWriters := 0;
  OpenLogFile;
end;

class procedure TAutoFixErrorRecorder.ResetInstallStateForTest;
begin
  FInstalled := False;
  FActive := False;
  FRunId := '';
  FIteration := 1;
  FOutputDir := '';
  FCurrentScenario := '';
  FTotalErrors := 0;
  // 恢复 Install 捕获的前值（RTL ExceptHandler），而不是硬编码 @ShowException：
  // Install 替换的是「当时的」ExceptProc，恢复也应对称地还原当时的值。
  // 过程变量经 @ 取其码地址（{$T-} 下为无类型指针），不能直接与 nil 比较。
  if @FOldExceptProc <> nil then
    System.ExceptProc := @FOldExceptProc
  else
    System.ExceptProc := @ShowException;
  FOldExceptProc := nil;
  FChainedExceptProc := nil;
  FUnhandledRecordProc := nil;
end;

class procedure TAutoFixErrorRecorder.ParseCommandLine;
begin
  FActive := False;
  FRunId := '';
  FIteration := 1;
  FOutputDir := '';

  for var I := 1 to ParamCount do
  begin
    var LParam := ParamStr(I);
    if SameText(LParam, '--autofix-mode') then
      FActive := True
    else if LParam.StartsWith('--autofix-run-id=', True) then
      FRunId := LParam.Substring(Length('--autofix-run-id='))
    else if LParam.StartsWith('--autofix-iteration=', True) then
      FIteration := StrToIntDef(LParam.Substring(Length('--autofix-iteration=')), 1)
    else if LParam.StartsWith('--autofix-output=', True) then
      FOutputDir := LParam.Substring(Length('--autofix-output='));
  end;

  if FActive and (FOutputDir = '') then
    FOutputDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'autofix-output');

  if FActive then
    ForceDirectories(FOutputDir);
end;

class procedure TAutoFixErrorRecorder.OpenLogFile;
begin
  var LPath := TPath.Combine(FOutputDir, 'runtime-errors.jsonl');
  // BUG-282: Two issues with TStreamWriter in Delphi 37:
  // 1) TStreamWriter.Create(Stream, Encoding) sets FOwnsStream=False, so
  //    freeing the writer leaks the TFileStream → handle stays open →
  //    next OpenLogFile fails with ERROR_SHARING_VIOLATION.
  //    Fix: call OwnStream so the writer frees the stream on Destroy.
  // 2) TStreamWriter.Create(Path, Append=True) uses fmShareDenyWrite,
  //    blocking concurrent readers. Use fmShareDenyNone instead.
  if not TFile.Exists(LPath) then
    TFile.WriteAllText(LPath, '');
  var LStream := TFileStream.Create(LPath, fmOpenReadWrite or fmShareDenyNone);
  LStream.Seek(0, soEnd);
  FFileStream := TStreamWriter.Create(LStream, TEncoding.UTF8);
  FFileStream.OwnStream;
  FFileStream.AutoFlush := True;
end;

class procedure TAutoFixErrorRecorder.CloseLogFile;
begin
  FShuttingDown := True;
  for var I := 1 to 50 do
  begin
    if FActiveWriters <= 0 then Break;
    Sleep(10);
  end;
  if FLock <> nil then FLock.Enter;
  try
    FreeAndNil(FFileStream);
  finally
    if FLock <> nil then FLock.Leave;
  end;
end;

class function TAutoFixErrorRecorder.NewRunId: string;
var
  LGuid: TGUID;
begin
  if CreateGUID(LGuid) <> S_OK then
    Exit('00000000-0000-4000-8000-000000000000');
  Result := GUIDToString(LGuid).Trim(['{', '}']).ToLower;
end;

class function TAutoFixErrorRecorder.FormatHex(AValue: NativeUInt): string;
begin
  Result := '$' + IntToHex(AValue, SizeOf(NativeUInt) * 2);
end;

class function TAutoFixErrorRecorder.GetCurrentScenarioSafe: string;
begin
  if FLock <> nil then FLock.Enter;
  try
    Result := FCurrentScenario;
  finally
    if FLock <> nil then FLock.Leave;
  end;
end;

class procedure TAutoFixErrorRecorder.SetCurrentScenario(const AName: string);
begin
  if FLock <> nil then FLock.Enter;
  try
    FCurrentScenario := AName;
  finally
    if FLock <> nil then FLock.Leave;
  end;
end;

class function TAutoFixErrorRecorder.ResolveModule(AAddr: Pointer;
  out AModuleName: string; out AModuleBase: NativeUInt;
  out ARva: NativeUInt): Boolean;
begin
  Result := DeepBase.AutoFix.StackWalker.ResolveAddr(
    AAddr, AModuleName, AModuleBase, ARva);
end;

class function TAutoFixErrorRecorder.BuildDedupKey(const AClass,
  AModuleName: string; ARva: NativeUInt; const AScenario: string): string;
begin
  Result := AClass + '|' + AModuleName + ':' + FormatHex(ARva) + '|' + AScenario;
end;

class function TAutoFixErrorRecorder.EscapeJson(const S: string): string;
begin
  Result := S;
  Result := Result.Replace('\', '\\');
  Result := Result.Replace('"', '\"');
  Result := Result.Replace(#13, '\r');
  Result := Result.Replace(#10, '\n');
  Result := Result.Replace(#9, '\t');
end;

class function TAutoFixErrorRecorder.StackToJson(
  const AStack: TArray<TStackFrame>): string;
begin
  if Length(AStack) = 0 then Exit('[]');

  var LBuilder := TStringBuilder.Create;
  try
    LBuilder.Append('[');
    for var I := 0 to High(AStack) do
    begin
      if I > 0 then LBuilder.Append(',');
      LBuilder
        .Append('{"module_name":"').Append(EscapeJson(AStack[I].ModuleName))
        .Append('","module_base":"').Append(FormatHex(AStack[I].ModuleBase))
        .Append('","rva":"').Append(FormatHex(AStack[I].Rva))
        .Append('"}');
    end;
    LBuilder.Append(']');
    Result := LBuilder.ToString;
  finally
    LBuilder.Free;
  end;
end;

class procedure TAutoFixErrorRecorder.WriteRecord(E: Exception;
  AExceptAddr: Pointer; const AContext, AThread: string;
  const AParams: string = ''; const AState: string = '');
var
  LModuleName: string;
  LModuleBase, LRva: NativeUInt;
  LStack: TArray<TStackFrame>;
  LStackTruncated: Boolean;
begin
  // 休眠模式完全无操作（P19 契约：inactive 时连内存计数也不动）。此前只有
  // 文件写入被 FFileStream=nil 兜住，TotalErrors 仍会增长——diff 自带的
  // Property19 断言锁定的就是这个缺口。
  if (not FActive) or GInHandler or FShuttingDown then Exit;
  TInterlocked.Increment(FActiveWriters);
  GInHandler := True;
  try
    try
      ResolveModule(AExceptAddr, LModuleName, LModuleBase, LRva);

      LStackTruncated := False;
      LStack := nil;
      try
        // Skip 2: the handler proc + this method itself.
        LStack := DeepBase.AutoFix.StackWalker.CaptureStack(2, 20, LStackTruncated);
      except
        LStack := nil;
        LStackTruncated := False;
      end;

      var LLevel: string;
      // EStackOverflow 在新 RTL 已 deprecated：不再引用该类型，改用类名识别，
      // 保留「栈溢出仍记为 fatal」的原意（RTL 若仍抛出同名异常类即可命中）。
      if (E is EAccessViolation) or (E is EOutOfMemory) or
         (E is EExternalException) or SameText(E.ClassName, 'EStackOverflow')
      then LLevel := 'fatal' else LLevel := 'error';

      var LScenario: string;
      LScenario := GetCurrentScenarioSafe;
      var LDedupKey := BuildDedupKey(E.ClassName, LModuleName, LRva, LScenario);
      var LTs := FormatCurrentTimestamp;

      var LBuilder := TStringBuilder.Create;
      try
        LBuilder
          .Append('{"run_id":"').Append(EscapeJson(FRunId)).Append('"')
          .Append(',"iteration":').Append(FIteration)
          .Append(',"ts":"').Append(LTs).Append('"')
          .Append(',"level":"').Append(LLevel).Append('"')
          .Append(',"class":"').Append(EscapeJson(E.ClassName)).Append('"')
          .Append(',"msg":"').Append(EscapeJson(Copy(E.Message, 1, 500))).Append('"')
          .Append(',"module_name":"').Append(EscapeJson(LModuleName)).Append('"')
          .Append(',"module_base":"').Append(FormatHex(LModuleBase)).Append('"')
          .Append(',"rva":"').Append(FormatHex(LRva)).Append('"')
          .Append(',"stack":').Append(StackToJson(LStack))
          .Append(',"stack_truncated":')
            .Append(IfThen(LStackTruncated, 'true', 'false'))
          .Append(',"context":"').Append(EscapeJson(AContext)).Append('"')
          .Append(',"params":"').Append(EscapeJson(AParams)).Append('"')
          .Append(',"state":"').Append(EscapeJson(AState)).Append('"')
          .Append(',"thread":"').Append(EscapeJson(AThread)).Append('"')
          .Append(',"scenario":"').Append(EscapeJson(LScenario)).Append('"')
          .Append(',"dedup_key":"').Append(EscapeJson(LDedupKey)).Append('"')
          .Append('}');

        var LJson := LBuilder.ToString;

        FLock.Enter;
        try
          if FFileStream <> nil then
            FFileStream.WriteLine(LJson);
        finally
          FLock.Leave;
        end;

        TInterlocked.Increment(FTotalErrors);
      finally
        LBuilder.Free;
      end;
    except
      OutputDebugString(PChar('AutoFix.ErrorRecorder: write failed'));
    end;
  finally
    GInHandler := False;
    TInterlocked.Decrement(FActiveWriters);
  end;
end;

class procedure TAutoFixErrorRecorder.RecordFromSafeRun(E: Exception;
  const AContext: string);
var
  LThread: string;
begin
  if not FActive then Exit;
  if (TThread.CurrentThread = nil) or
     (TThread.CurrentThread.ThreadID = MainThreadID) then
    LThread := 'main'
  else
    LThread := 'thread-' + TThread.CurrentThread.ThreadID.ToString;
  WriteRecord(E, ExceptAddr, AContext, LThread);
end;

class procedure TAutoFixErrorRecorder.ActivateForTest(const ARunId,
  AOutputDir: string; AIteration: Integer);
begin
  // Tear down any prior test or production state first so the file lock
  // is released and the log handle is rebound to AOutputDir.
  ResetForTest;

  FInstalled := True;
  FActive := True;
  if ARunId = '' then FRunId := NewRunId else FRunId := ARunId;
  FOutputDir := AOutputDir;
  FIteration := AIteration;
  FCurrentScenario := '';
  FTotalErrors := 0;
  FActiveWriters := 0;
  FShuttingDown := False;

  if FLock = nil then
    FLock := TCriticalSection.Create;

  if FOutputDir <> '' then
  begin
    ForceDirectories(FOutputDir);
    OpenLogFile;
  end;
end;

class procedure TAutoFixErrorRecorder.ResetForTest;
begin
  CloseLogFile;
  FInstalled := False;
  FActive := False;
  FRunId := '';
  FOutputDir := '';
  FIteration := 1;
  FCurrentScenario := '';
  FTotalErrors := 0;
  FActiveWriters := 0;
  FShuttingDown := False;
  FHasTimestampOverride := False;
  FOverrideLocalTime := 0;
  FOverrideUtcOffsetMinutes := 0;
  // Note: System.ExceptProc is intentionally not restored here. Tests that
  // exercise Install call ResetInstallStateForTest first, which is the only
  // scaffold that clears FInstalled and drops the hook.
end;

class function TAutoFixErrorRecorder.FormatTimestampWithOffset(
  const ALocalTime: TDateTime; AUtcOffsetMinutes: Integer): string;
var
  LSign: Char;
  LAbsMin: Integer;
  LHours: Integer;
  LMins: Integer;
begin
  if AUtcOffsetMinutes < 0 then
  begin
    LSign := '-';
    LAbsMin := -AUtcOffsetMinutes;
  end
  else
  begin
    LSign := '+';
    LAbsMin := AUtcOffsetMinutes;
  end;
  LHours := LAbsMin div 60;
  LMins := LAbsMin mod 60;
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss.zzz', ALocalTime) +
    Format('%s%.2d:%.2d', [LSign, LHours, LMins]);
end;

class function TAutoFixErrorRecorder.FormatCurrentTimestamp: string;
var
  LNow: TDateTime;
  LOffsetMin: Integer;
begin
  if FHasTimestampOverride then
    Exit(FormatTimestampWithOffset(FOverrideLocalTime, FOverrideUtcOffsetMinutes));
  LNow := Now;
  LOffsetMin := Round(TTimeZone.Local.GetUtcOffset(LNow).TotalMinutes);
  Result := FormatTimestampWithOffset(LNow, LOffsetMin);
end;

class procedure TAutoFixErrorRecorder.SetTimestampSourceForTest(
  const ALocalTime: TDateTime; AUtcOffsetMinutes: Integer);
begin
  FOverrideLocalTime := ALocalTime;
  FOverrideUtcOffsetMinutes := AUtcOffsetMinutes;
  FHasTimestampOverride := True;
end;

class procedure TAutoFixErrorRecorder.ResetTimestampSourceForTest;
begin
  FHasTimestampOverride := False;
  FOverrideLocalTime := 0;
  FOverrideUtcOffsetMinutes := 0;
end;

initialization

finalization
  TAutoFixErrorRecorder.CloseLogFile;
  FreeAndNil(TAutoFixErrorRecorder.FLock);

end.

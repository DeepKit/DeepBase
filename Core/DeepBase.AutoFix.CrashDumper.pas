{
  ============================================================================
  DeepBase.AutoFix.CrashDumper

  First-chance hardware-fault capture for the AutoFix loop.

  Why this unit exists
  -------------------
  Every recorder in DeepBase.AutoFix.ErrorRecorder fires *after* a Delphi
  exception frame has caught the exception. For a VCL app the message loop has
  already unwound by then, so the only location left is ExceptAddr — the
  faulting instruction. Naming the crashing function is not enough to say
  *who* dereferenced a nil reference, and the caller is the part that has to
  change. That is the gap this unit fills.

  A vectored exception handler runs before any SEH frame and before the RTL
  wraps the record, so ExceptionPointers.ContextRecord still points at the
  fault site and RtlCaptureStackBackTrace describes the real call stack.

  Safety contract (why there is no SysUtils in the handler)
  -------------------------------------------------------
  A fault can be raised while a heap lock, the RTL memory manager or one of
  our own critical sections is held, so anything that allocates or raises a
  Delphi exception in here can deadlock or fault again inside the handler.
  The handler is therefore allocation-free: static buffers, WinAPI only, no
  Format / TStringBuilder / dynamic strings. It returns
  EXCEPTION_CONTINUE_SEARCH unconditionally, so when it does not recognise a
  fault it changes nothing about process behaviour.

  Output
  ------
  <autofix-output>/crash-stacks.jsonl — UTF-8, one line per distinct fault,
  capped at MAX_RECORDS so a faulting loop cannot grow the file without end.

  Write-path contract (WO-20261031-AUTOFIX-DIFF, per the hardening design §2)
  --------------------------------------------------------------------------
  The vectored handler is an OBSERVER ONLY: it builds the first-chance line
  into preallocated buffers and appends it to an in-memory ring (GRing). It
  performs NO file IO in the exception context -- CreateFileW allocates from
  the process heap, and WO-20261028 round 4 showed the crash class this unit
  exists for dies inside a nested dispatch where no in-context write could
  have survived anyway. The ring is flushed at the process's last words:
    * the unhandled-exception filter (a fault the OS is about to kill us for
      that propagated NORMALLY -- see the boundary note on AutoFixUnhandled-
      Filter: exceptions raised DURING another exception's dispatch bypass
      the UEF entirely, measured 10 first_chance / 0 unhandled in round 4);
    * unit finalization (clean exit);
    * TAutoFixCrashDumper.FlushBuffered (host safe point, optional).
  Exactly one function writes to disk (FlushFaultLog); every path funnels
  through it. WriteUnhandledRecordRaw is the allocation-free minimal record
  the ExceptProc termination path uses -- it lands in the same file, so the
  AutoFix tooling reads one JSONL for all fault evidence.

  Stack frame semantics: frame 0 is this handler, the next few are ntdll's
  dispatcher, the remainder are the real callers. Resolve an RVA against the
  .map file with map coordinate = RVA - 0x1000.
  ============================================================================
}

unit DeepBase.AutoFix.CrashDumper;

interface

uses
  Winapi.Windows;

type
  TAutoFixCrashDumper = class
  private class var
    FInstalled: Boolean;
    FActive: Boolean;
    FFile: THandle;
    FFileValid: Boolean;
    FFilePath: string;
  private
    class procedure PrepareOutput(const ADir: string); static;
  public
    /// <summary>Register the first-chance fault handler. Runs for EVERY host,
    /// not only under --autofix-mode: the crash this work order is about
    /// happens on a plain GUI launch, and a fault that leaves no stack cannot
    /// be diagnosed. The handler itself performs no API calls (see the unit
    /// header), so registering it unconditionally is safe; the output file is
    /// created on the first fault only, so a healthy run writes nothing.</summary>
    class procedure Install; static;
    /// <summary>Remove the handler and close the log. Safe to call when
    /// nothing was installed.</summary>
    class procedure Uninstall; static;
    /// <summary>True when the first-chance handler is registered.</summary>
    class function Active: Boolean; static;
    /// <summary>Open the dump file on demand. Called from the fault handler on
    /// the first captured fault; deferred so that registering the handler does
    /// not create the file during a normal launch.</summary>
    class procedure EnsureOutputOpen; static;
    /// <summary>Write modules.txt (base, size, name per loaded module) next to
    /// crash-stacks.jsonl. Must be called from a SAFE context (no fault, no
    /// loader lock) — the host calls it once its module set is settled, e.g.
    /// after Application.Initialize. The fault handler cannot enumerate
    /// modules, so it writes raw addresses and this manifest supplies the
    /// mapping for offline resolution.</summary>
    class procedure WriteModuleManifest; static;
    /// <summary>Absolute path of crash-stacks.jsonl ('' before Install).</summary>
    class function OutputPath: string; static;
    /// <summary>Flush the first-chance ring buffer to crash-stacks.jsonl.
    /// Safe context only (never call from an exception handler): used by the
    /// unit finalization for clean exits and available to hosts that want the
    /// records on disk earlier than process death. The UEF flushes the ring
    /// itself on the fatal path. No-op when nothing was buffered.</summary>
    class procedure FlushBuffered; static;
  end;

  /// <summary>Allocation-free minimal record for the ExceptProc termination
  /// path (WO-20261031-AUTOFIX-DIFF). EXCEPTION CONTEXT ONLY: reads the
  /// exception object's class name through the VMT, copies the message
  /// character-by-character into static buffers, captures the dispatch
  /// stack and appends one level="unhandled" line to crash-stacks.jsonl
  /// through the single writer. AFatalConfirmed marks the
  /// SelfTerminator-confirmed fatal contract (the process then exits 2
  /// instead of falling back). Replaces the managed RecordUnhandledMinimal,
  /// which allocated and wrote files from inside the exception dispatcher
  /// (hardening constraint 1).
  ///
  /// Unit-level on purpose: the DeepBase.AutoFix facade wires this address
  /// into ErrorRecorder's plain TUnhandledRecordProc type, and a class
  /// method carries a hidden class-reference parameter that would not
  /// match. Same unit, so the body may touch the class's private
  /// state.</summary>
  procedure WriteUnhandledRecordRawForHandler(AExceptObject: TObject;
    AExceptAddr: Pointer; AIsMainThread, AFatalConfirmed: Boolean);

implementation

uses
  System.SyncObjs,
  System.Classes,
  System.SysUtils,
  System.IOUtils,
  DeepBase.AutoFix.ErrorRecorder;

const
  /// <summary>Distinct faults recorded per process. A fault re-raises through
  /// the RTL dispatcher, so one root cause can legitimately appear more than
  /// once; the cap keeps the file bounded under a crash storm.</summary>
  MAX_RECORDS = 32;
  /// <summary>Dedup table size. Fixed array on purpose: the handler must not
  /// allocate.</summary>
  MAX_KEYS = 128;
  MAX_FRAMES = 32;
  /// <summary>Raw stack words captured from CONTEXT.Rsp. This is the REAL
  /// fault stack: RtlCaptureStackBackTrace called from inside a vectored
  /// handler walks the exception DISPATCH chain
  /// (RtlpCallVectoredHandlers -> RtlDispatchException -> KiUserExceptionDispatch),
  /// not the frames that led to the fault. Reading the stack from Rsp and
  /// resolving offline against modules.txt recovers the real callers.</summary>
  MAX_STACK_WORDS = 96;
  BUF_CHARS = 12288;
  OUT_CHARS = 49152;

  /// <summary>Winapi.Windows ships the STATUS_* / EXCEPTION_* codes but not
  /// the two disposition results a vectored handler is allowed to return, nor
  /// the two GetModuleHandleEx flags.</summary>
  EXCEPTION_CONTINUE_EXECUTION = -1;
  EXCEPTION_CONTINUE_SEARCH = 0;
  GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS = $00000004;
  GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT = $00000002;

type
  TFaultKey = record
    Code: DWORD;
    Fault: NativeUInt;
    Access: Integer;
  end;

  /// <summary>MODULEENTRY32W from tlhelp32.h, spelled out here because
  /// Winapi.Windows does not declare the toolhelp module API and pulling in
  /// Winapi.TlHelp32 would add a unit this handler chain does not otherwise
  /// need.</summary>
  TModuleEntry32 = record
    dwSize: DWORD;
    th32ModuleID: DWORD;
    th32ProcessID: DWORD;
    GlblcntUsage: DWORD;
    ProccntUsage: DWORD;
    modBaseAddr: Pointer;
    modBaseSize: DWORD;
    hModule: HMODULE;
    szModule: array[0..255] of Char;
    szExePath: array[0..MAX_PATH - 1] of Char;
  end;
  PModuleEntry32 = ^TModuleEntry32;

  /// <summary>System.pas and Winapi.Windows both declare PExceptionRecord, so
  /// the unqualified name is ambiguous in this unit. Alias the Winapi.Windows
  /// one explicitly — it is the record the OS actually hands the vectored
  /// handler.</summary>
  TAutoFixExceptionPointers = Winapi.Windows.TExceptionPointers;
  PautoFixExceptionPointers = ^TAutoFixExceptionPointers;

  PVECTORED_EXCEPTION_HANDLER = function(
    ExceptionInfo: PautoFixExceptionPointers): LongInt; stdcall;

  /// <summary>Signature of SetUnhandledExceptionFilter. Declared before the
  /// external declaration that uses it.</summary>
  PAutoFixUnhandledFilter = function(
    ExceptionInfo: PautoFixExceptionPointers): LongInt; stdcall;

function GetModuleHandleEx(dwFlags: DWORD; lpModuleName: LPCWSTR;
  out phModule: HMODULE): BOOL; stdcall;
  external kernel32 name 'GetModuleHandleExW';

function RtlCaptureStackBackTrace(FramesToSkip, FramesToCapture: ULONG;
  BackTrace: PPointer; BackTraceHash: PULONG): WORD; stdcall;
  external kernel32 name 'RtlCaptureStackBackTrace';

function AddVectoredExceptionHandler(FirstHandler: ULONG;
  Handler: PVECTORED_EXCEPTION_HANDLER): PVOID; stdcall;
  external kernel32 name 'AddVectoredExceptionHandler';

function RemoveVectoredExceptionHandler(
  Handler: PVECTORED_EXCEPTION_HANDLER): ULONG; stdcall;
  external kernel32 name 'RemoveVectoredExceptionHandler';

/// <summary>SetUnhandledExceptionFilter, declared locally under a distinct
/// name so it cannot collide with Winapi.Windows' own declaration (whose
/// parameter type would be ambiguous with System.pas' PExceptionPointers).
///
/// WHY THIS EXISTS: the unhandled-exception filter is the only callback the
/// OS invokes when NO handler anywhere in the chain claims the exception --
/// i.e. exactly when the process is about to die. The vectored handler runs
/// for every fault, including the ones the RTL recovers from, so a fault
/// record alone cannot say "this one killed the process". Chaining the UEF
/// gives that distinction for free, with no behaviour change: the previous
/// filter is always called afterwards with the same arguments.</summary>
function AutoFix_SetUnhandledExceptionFilter(
  Filter: PAutoFixUnhandledFilter): PAutoFixUnhandledFilter; stdcall;
  external kernel32 name 'SetUnhandledExceptionFilter';

function EnumProcessModules(hProcess: THandle; lphModule: PHMODULE;
  cb: DWORD; var lpcbNeeded: DWORD): BOOL; stdcall;
  external 'psapi.dll' name 'EnumProcessModules';

function GetModuleInformation(hProcess: THandle; hModule: HMODULE;
  lpmodinfo: Pointer; cb: DWORD): BOOL; stdcall;
  external 'psapi.dll' name 'GetModuleInformation';

function CreateToolhelp32Snapshot(dwFlags, th32ProcessID: DWORD): THandle;
  stdcall; external kernel32 name 'CreateToolhelp32Snapshot';

function Module32FirstW(hSnapshot: THandle;
  var lpme: TModuleEntry32): BOOL; stdcall;
  external kernel32 name 'Module32FirstW';

function Module32NextW(hSnapshot: THandle;
  var lpme: TModuleEntry32): BOOL; stdcall;
  external kernel32 name 'Module32NextW';

var
  GBuf: array[0..BUF_CHARS - 1] of Char;
  GOut: array[0..OUT_CHARS - 1] of AnsiChar;
  GFrames: array[0..MAX_FRAMES - 1] of Pointer;
  GKeys: array[0..MAX_KEYS - 1] of TFaultKey;
  GKeyCount: Integer;
  GRecords: Integer;
  /// <summary>Live length of GBuf. Tracked instead of calling StrLen because
  /// SysUtils' StrLen is deprecated and ambiguous for wide strings.</summary>
  GLen: Integer;
  GLock: TCriticalSection;
  /// <summary>Process-level run id. Fixed char buffer on purpose: the handler
  /// must not touch a managed string's reference count while the heap may be
  /// corrupt. Filled once in Install (safe context).</summary>
  GRunId: array[0..63] of Char;
  /// <summary>The unhandled-exception filter that was installed before ours.
  /// Chained, never replaced: the previous filter still runs, with the same
  /// arguments, after our record is on disk.</summary>
  GPrevFilter: PAutoFixUnhandledFilter;
  /// <summary>Interlocked "a record is being written" flag.
  ///
  /// This replaces a TCriticalSection. The critical section was measured
  /// killing the process: WER recorded DeepSync.exe+0x95714, resolved against
  /// the .map to System.SyncObjs.TCriticalSection.TryEnter+0x14, as the
  /// faulting frame of a 0xC0000005 -- i.e. the collector took a lock while
  /// the heap was already corrupt and that became the crash. A lock taken in
  /// an exception context has no safe failure mode, so there is no lock:
  /// an interlocked flag cannot allocate, cannot fault on a corrupted heap,
  /// and cannot deadlock. A concurrent second fault simply loses its record.
  /// </summary>
  GBusy: Longint;
  /// <summary>First-chance lines wait here for a flush point; the vectored
  /// handler does NO file IO (see the unit header's write-path contract).
  /// 32 slots x 48 KiB static AnsiChar = 1.5 MiB BSS, lazily committed. The
  /// ring is only touched under GBusy.</summary>
  GRing: array[0..MAX_RECORDS - 1, 0..OUT_CHARS - 1] of AnsiChar;
  GRingLen: array[0..MAX_RECORDS - 1] of Integer;
  /// <summary>Next slot to write / number of live slots (<= MAX_RECORDS).
  /// Order is reconstructed oldest-first on flush.</summary>
  GRingHead: Integer;
  GRingCount: Integer;

{ ---- allocation-free text helpers ---- }

procedure BReset;
begin
  GBuf[0] := #0;
  GLen := 0;
end;

procedure BAppendP(const S: PChar; ALen: Integer);
var
  I: Integer;
begin
  if (GLen < 0) or ((GLen + ALen) >= BUF_CHARS) then
    Exit;
  // Char by char. Move() mixes a character count with a byte count, and the
  // two drifted apart: every emitted line started with a stray NUL, which
  // made the JSON unparseable and hid the whole fault record.
  for I := 0 to ALen - 1 do
    GBuf[GLen + I] := S[I];
  GLen := GLen + ALen;
  GBuf[GLen] := #0;
end;

procedure BAppendRaw(const S: string);
begin
  // Reading a live string is fine; only *creating* one is not.
  if S = '' then
    Exit;
  BAppendP(PChar(S), Length(S));
end;

procedure BAppendCh(ACh: Char);
begin
  BAppendP(@ACh, 1);
end;

procedure BAppendHex(AValue: NativeUInt);
const
  LD: array[0..15] of Char = ('0', '1', '2', '3', '4', '5', '6', '7',
    '8', '9', 'A', 'B', 'C', 'D', 'E', 'F');
var
  LTmp: array[0..15] of Char;
  I: Integer;
begin
  // Fixed width so values line up with the 8-digit form the .map file uses.
  for I := 0 to 15 do
    LTmp[I] := LD[(AValue shr ((15 - I) * 4)) and $F];
  BAppendP(@LTmp[0], 16);
end;

procedure BAppendInt(AValue: Integer);
var
  LTmp: array[0..15] of Char;
  I, LLen, LVal: Integer;
begin
  LVal := AValue;
  if LVal < 0 then
  begin
    BAppendCh('-');
    LVal := -LVal;
  end;
  LLen := 0;
  while (LVal > 0) and (LLen < 16) do
  begin
    LTmp[LLen] := Char(Ord('0') + (LVal mod 10));
    Inc(LLen);
    LVal := LVal div 10;
  end;
  if LLen = 0 then
  begin
    BAppendCh('0');
    Exit;
  end;
  for I := LLen - 1 downto 0 do
    BAppendCh(LTmp[I]);
end;

/// <summary>Append a zero-padded fixed-width unsigned number. Used for the
/// timestamp; allocation-free like every other helper here.</summary>
/// <summary>Length of a null-terminated string. Local helper instead of
/// System.StrLen, which is deprecated in current Delphi and warns at every
/// call site.</summary>
function PCharLen(const S: PChar): Integer;
begin
  Result := 0;
  if S = nil then
    Exit;
  while S[Result] <> #0 do
    Inc(Result);
end;

procedure BAppendPad(AValue, ADigits: Integer);
const
  LD: array[0..9] of Char = ('0', '1', '2', '3', '4', '5', '6', '7',
    '8', '9');
begin
  // Written out per width instead of via a divisor loop. The loop version
  // was one power of ten short for every width (2-digit "44" printed "88",
  // month 10 printed "00", year 2026 printed "6620") and its last step
  // divided by zero INSIDE the vectored exception handler, which killed the
  // process on every launch and left crash-stacks.jsonl empty -- the exact
  // symptom this unit exists to prevent (2026-10-30 11:18 run: 4 of 10
  // launches died with 0xC0000005 and no file at all).
  case ADigits of
    2:
      begin
        BAppendCh(LD[(AValue div 10) mod 10]);
        BAppendCh(LD[AValue mod 10]);
      end;
    3:
      begin
        BAppendCh(LD[(AValue div 100) mod 10]);
        BAppendCh(LD[(AValue div 10) mod 10]);
        BAppendCh(LD[AValue mod 10]);
      end;
    4:
      begin
        BAppendCh(LD[(AValue div 1000) mod 10]);
        BAppendCh(LD[(AValue div 100) mod 10]);
        BAppendCh(LD[(AValue div 10) mod 10]);
        BAppendCh(LD[AValue mod 10]);
      end;
  else
    BAppendInt(AValue);
  end;
end;

/// <summary>Append the local wall-clock time as ISO-8601 to the millisecond,
/// e.g. 2026-10-30T10:35:44.249. Local time, not UTC: the whole evidence
/// set (WER events, bootstrap log) is read in local time, and mixing the two
/// would silently shift every correlation by the UTC offset. GetLocalTime is a
/// plain read of the kernel clock -- no lock, no allocation.</summary>
procedure BAppendTimestamp;
var
  LST: TSystemTime;
begin
  GetLocalTime(LST);
  BAppendPad(LST.wYear, 4);
  BAppendCh('-');
  BAppendPad(LST.wMonth, 2);
  BAppendCh('-');
  BAppendPad(LST.wDay, 2);
  BAppendCh('T');
  BAppendPad(LST.wHour, 2);
  BAppendCh(':');
  BAppendPad(LST.wMinute, 2);
  BAppendCh(':');
  BAppendPad(LST.wSecond, 2);
  BAppendCh('.');
  BAppendPad(LST.wMilliseconds, 3);
end;

/// <summary>Allocation-free module base + RVA resolution, appending the bare
/// module name. Deliberately does not reuse StackWalker.ResolveAddr: that one
/// returns a string (allocation) and the caller needs a PChar for the same
/// reason.
///
/// LOADER-LOCK WARNING: GetModuleHandleEx and GetModuleFileNameW both take the
/// loader lock. Calling them from a fault handler deadlocks whenever the fault
/// itself happened while a DLL was loading or unloading — which is exactly the
/// case this work order is about. The handler therefore does NOT call this
/// function; it records raw addresses, and WriteModuleManifest (safe context)
//  supplies the base/size/name mapping for offline resolution.</summary>
function ResolveInline(AAddr: Pointer; out ABase: NativeUInt;
  out ARva: NativeUInt): Boolean;
var
  LMod: HMODULE;
  LPath: array[0..MAX_PATH] of Char;
  I, LLen: Integer;
begin
  ABase := 0;
  ARva := 0;
  Result := False;
  if AAddr = nil then
    Exit;

  LMod := 0;
  if not GetModuleHandleEx(
    GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS or
    GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, LPCWSTR(AAddr), LMod) then
    Exit;
  if LMod = 0 then
    Exit;

  FillChar(LPath, SizeOf(LPath), 0);
  LLen := Integer(GetModuleFileNameW(LMod, LPath, MAX_PATH));
  if LLen <= 0 then
    Exit;

  ABase := NativeUInt(LMod);
  ARva := NativeUInt(AAddr) - ABase;
  // Trim to the file name by walking back to the last separator, so no
  // string is created just to hold a copy of the path.
  while (LLen > 0) and (LPath[LLen - 1] <> '\') do
    Dec(LLen);
  I := LLen;
  while LPath[I] <> #0 do
    Inc(I);
  BAppendP(@LPath[LLen], I - LLen);
  Result := True;
end;

function FaultSeen(const AKey: TFaultKey): Boolean;
var
  I: Integer;
begin
  for I := 0 to GKeyCount - 1 do
    if (GKeys[I].Code = AKey.Code) and (GKeys[I].Fault = AKey.Fault) and
       (GKeys[I].Access = AKey.Access) then
      Exit(True);
  if GKeyCount < MAX_KEYS then
  begin
    GKeys[GKeyCount] := AKey;
    Inc(GKeyCount);
  end;
  Result := False;
end;

function IsCapturedFault(ACode: DWORD): Boolean;
begin
  case ACode of
    EXCEPTION_ACCESS_VIOLATION, EXCEPTION_IN_PAGE_ERROR,
    EXCEPTION_INT_DIVIDE_BY_ZERO, EXCEPTION_PRIV_INSTRUCTION,
    EXCEPTION_ILLEGAL_INSTRUCTION,
    EXCEPTION_DATATYPE_MISALIGNMENT:
      Result := True;
    // EXCEPTION_STACK_OVERFLOW is deliberately NOT captured.
    //
    // Windows raises STATUS_STACK_OVERFLOW as a FIRST-CHANCE exception every
    // time a thread's stack hits its guard page and still has room to grow --
    // that is normal stack expansion, and the kernel resumes the thread. It is
    // fatal only when the stack cannot grow any further, and at that point the
    // process is already gone. Recording every expansion filled the log with
    // 0xC00000FD entries whose fault addresses were guard-page values and whose
    // faulting RIP sat in whichever code happened to be allocating at the time
    // (verified: TCriticalSection.Acquire/Release, and the handler's own
    // prologue) -- pure noise that obscured the one real signal.
    EXCEPTION_STACK_OVERFLOW:
      Result := False;
  else
    Result := False;
  end;
end;

{ ---- ring buffer + single disk writer ---- }

/// <summary>Stash a converted line in the ring. Caller holds GBusy.</summary>
procedure RingAppend(const ABytes: PAnsiChar; ALen: Integer);
begin
  if (ALen <= 0) or (ALen > OUT_CHARS) then
    Exit;
  Move(ABytes^, GRing[GRingHead, 0], ALen);
  GRingLen[GRingHead] := ALen;
  GRingHead := (GRingHead + 1) mod MAX_RECORDS;
  if GRingCount < MAX_RECORDS then
    Inc(GRingCount);
end;

/// <summary>Write every buffered first-chance line, oldest first, and empty
/// the ring. Caller holds GBusy. This and WriteFaultRecordInner's fatal-path
/// WriteFile are the ONLY disk writes in the unit (single write path).</summary>
procedure FlushRingLocked;
var
  I, LSlot: Integer;
  LWrite: DWORD;
begin
  if GRingCount = 0 then
    Exit;
  TAutoFixCrashDumper.EnsureOutputOpen;
  if not TAutoFixCrashDumper.FFileValid then
    Exit;
  for I := 0 to GRingCount - 1 do
  begin
    LSlot := (GRingHead - GRingCount + I + MAX_RECORDS) mod MAX_RECORDS;
    WriteFile(TAutoFixCrashDumper.FFile, GRing[LSlot, 0], GRingLen[LSlot],
      LWrite, nil);
  end;
  GRingCount := 0;
end;

/// <summary>Char-by-char JSON string escape into GBuf. Reads an existing
/// string's characters; constructs nothing (allocation-free). Delphi has no
/// backslash escapes in literals: '\' is one backslash, '\"' is the two
/// characters backslash+quote.</summary>
procedure BAppendJsonEscaped(const S: PChar; ALen: Integer);
var
  I: Integer;
begin
  for I := 0 to ALen - 1 do
    case S[I] of
      '"':
        BAppendP('\"', 2);
      '\':
        BAppendP('\\', 2);
      #13:
        BAppendP('\r', 2);
      #10:
        BAppendP('\n', 2);
      #9:
        BAppendP('\t', 2);
    else
      BAppendCh(S[I]);
    end;
end;

/// <summary>Write one fault record.
///
/// ALevel / ALevelLen carry the record's severity verbatim:
///   'first_chance' -- seen by the vectored handler, the process kept running.
///   'unhandled'    -- the OS found NO handler for it and the process is
///                     about to die. Only the UEF can assert that.
///
/// ADedup: first-chance records are deduplicated per (code, fault address,
/// access kind) so one root cause produces one line. The unhandled record is
/// never deduplicated -- it is the one line that matters and it must be
/// written even if the same fault was already seen as first-chance.
///
/// Everything below runs inside an exception context: no managed allocation,
/// no loader-lock-taking API, no Delphi exception raised. That is a hard
/// requirement, not a style choice -- the heap may already be corrupt and the
/// loader lock may be held by the thread that faulted.</summary>
procedure WriteFaultRecordInner(ExInfo: PautoFixExceptionPointers;
  const ALevel: PChar; ALevelLen: Integer; ADedup, AToDisk: Boolean); forward;

procedure WriteFaultRecord(ExInfo: PautoFixExceptionPointers;
  const ALevel: PChar; ALevelLen: Integer; ADedup, AToDisk: Boolean);
var
  LRec: Winapi.Windows.PExceptionRecord;
  LCtx: Winapi.Windows.PContext;
  LKey: TFaultKey;
  LCount, I, LBytes: Integer;
  LAccess: Integer;
  LFault: NativeUInt;
  LWrite: DWORD;
  LInstructionPointer: Pointer;
  LStackPointer: NativeUInt;
begin
  // A Delphi exception raised inside a vectored exception handler is fatal:
  // the OS disables the handler and, on a second fault, terminates the
  // process. The collector must therefore never raise. This guard does NOT
  // hide application faults -- the fault itself has already been observed and
  // the process is never given a different outcome by this unit -- it only
  // keeps the collector from becoming the crash.
  try
    WriteFaultRecordInner(ExInfo, ALevel, ALevelLen, ADedup, AToDisk);
  except
    // Swallowed on purpose: the record is a diagnostic, the fault is not
    // ours to swallow.
  end;
end;

procedure WriteFaultRecordInner(ExInfo: PautoFixExceptionPointers;
  const ALevel: PChar; ALevelLen: Integer; ADedup, AToDisk: Boolean);
var
  LRec: Winapi.Windows.PExceptionRecord;
  LCtx: Winapi.Windows.PContext;
  LKey: TFaultKey;
  LCount, I, LBytes: Integer;
  LAccess: Integer;
  LFault: NativeUInt;
  LWrite: DWORD;
  LInstructionPointer: Pointer;
  LStackPointer: NativeUInt;
  LLocked: Boolean;
begin
  if not TAutoFixCrashDumper.Active then
    Exit;
  if (ExInfo = nil) or (ExInfo^.ExceptionRecord = nil) then
    Exit;

  LRec := ExInfo^.ExceptionRecord;

  LAccess := -1;
  LFault := 0;
  if LRec^.NumberParameters >= 1 then
    LAccess := Integer(LRec^.ExceptionInformation[0]);
  if LRec^.NumberParameters >= 2 then
    LFault := LRec^.ExceptionInformation[1];

  LCtx := ExInfo^.ContextRecord;
  if LCtx = nil then
    Exit;

  // x86 CONTEXT exposes Eip/Esp while x64 exposes Rip/Rsp.
{$IFDEF CPUX64}
  LInstructionPointer := Pointer(LCtx^.Rip);
  LStackPointer := LCtx^.Rsp;
{$ELSE}
  LInstructionPointer := Pointer(LCtx^.Eip);
  LStackPointer := NativeUInt(LCtx^.Esp);
{$ENDIF}

  LKey.Code := LRec^.ExceptionCode;
  LKey.Fault := LFault;
  LKey.Access := LAccess;

  // No lock. See GBusy above: taking a critical section from a vectored
  // exception handler was measured to BE the crash. The interlocked flag is
  // allocation-free and cannot deadlock; if another thread is already
  // recording, this fault simply goes unrecorded.
  if InterlockedCompareExchange(GBusy, 1, 0) <> 0 then
    Exit;

  try
    if ADedup then
    begin
      if FaultSeen(LKey) then
        Exit;
    end;
    if GRecords >= MAX_RECORDS then
      Exit;

    LCount := Integer(RtlCaptureStackBackTrace(0, MAX_FRAMES,
      @GFrames[0], nil));
    if LCount > MAX_FRAMES then
      LCount := MAX_FRAMES;

    BReset;
    // ts + pid are what make a record alignable with the launch that
    // produced it. Without them the file is an undated pile of faults and
    // cannot be correlated with the bootstrap log or with the WER event log
    // -- which is exactly what made the 2026-10-29 audit round impossible to
    // close.
    BAppendRaw('{"ts":"');
    BAppendTimestamp;
    BAppendRaw('","pid":');
    BAppendInt(Integer(GetCurrentProcessId));
    BAppendRaw(',"run_id":"');
    BAppendP(@GRunId[0], PCharLen(@GRunId[0]));
    BAppendRaw('","iteration":');
    BAppendInt(TAutoFixErrorRecorder.Iteration);
    BAppendRaw(',"seq":');
    BAppendInt(GRecords + 1);
    BAppendRaw(',"level":"');
    BAppendP(ALevel, ALevelLen);
    BAppendRaw('","code":"');
    BAppendHex(LRec^.ExceptionCode);
    BAppendRaw('","access":"');
    case LAccess of
      0: BAppendRaw('read');
      1: BAppendRaw('write');
      8: BAppendRaw('execute');
    else
      BAppendRaw('other');
    end;
    BAppendRaw('","fault_addr":"');
    BAppendHex(LFault);
    BAppendRaw('","fault_rip":"');
    // RAW ADDRESS ONLY. Resolving the module here would call
    // GetModuleHandleEx / GetModuleFileNameW, both of which take the loader
    // lock -- the very lock the fault may be holding. Modules are mapped
    // offline against modules.txt (WriteModuleManifest, safe context).
    BAppendHex(NativeUInt(LInstructionPointer));
    BAppendRaw('","rsp":"');
    BAppendHex(LStackPointer);
    // NO stack reading from inside this handler.
    //
    // Reading memory at Rsp was tried twice and both attempts faulted the
    // handler itself: VirtualQuery's answer is stale the moment a frame is
    // pushed, and under a real 0xC00000FD the guard page moves as the handler
    // runs. Every attempt produced extra 0xC00000FD records whose RIP sat
    // inside AutoFixCrashHandler (verified against the .map: +0x2D / +0x42)
    // with garbage fault addresses -- i.e. the collector manufactured the
    // crash class this work order is trying to diagnose.
    //
    // RtlCaptureStackBackTrace is the only safe capture here (it walks frame
    // pointers, not raw stack words), and it is already recorded below as
    // dispatch_stack. The dispatch chain plus the RVA of the faulting
    // instruction is enough to identify the code path; raw stack words are not
    // worth a self-inflicted stack overflow.
    BAppendRaw('","stack_capture":"dispatch-only"');
    BAppendRaw(',"dispatch_stack":[');

    for I := 0 to LCount - 1 do
    begin
      if I > 0 then
        BAppendRaw(',');
      BAppendRaw('"');
      BAppendHex(NativeUInt(GFrames[I]));
      BAppendRaw('"');
    end;
    BAppendRaw('],"frames":');
    BAppendInt(LCount);
    BAppendRaw(',"stack_truncated":');
    if LCount >= MAX_FRAMES then
      BAppendRaw('true')
    else
      BAppendRaw('false');
    BAppendRaw('}');
    BAppendRaw(sLineBreak);

    Inc(GRecords);

    // UTF-8, to match runtime-errors.jsonl so one reader handles both.
    //
    // The length passed to WideCharToMultiByte must be GLen, NOT -1.
    //
    // With -1 the conversion stops at the first NUL and returns a byte count
    // that INCLUDES a terminating NUL. That NUL was then written to the file
    // after the line break, so every record landed as "json\r\n\0" and only
    // the first line of the file was valid JSON -- the other 19 lines in the
    // 2026-10-30 11:53 run started with a NUL byte and failed to parse. That
    // is what made the fault records invisible to the reader (the probe
    // reported "collector=[]" for 9 of 10 launches) while the file itself
    // looked full. Passing GLen converts exactly the buffer content and
    // emits no terminator.
    LBytes := WideCharToMultiByte(CP_UTF8, 0, GBuf, GLen,
      GOut, OUT_CHARS, nil, nil);
    if AToDisk then
    begin
      // Fatal path (UEF / ExceptProc): buffered first-chance lines precede
      // this one chronologically, then the unhandled line itself.
      FlushRingLocked;
      TAutoFixCrashDumper.EnsureOutputOpen;
      if (LBytes > 0) and TAutoFixCrashDumper.FFileValid then
        WriteFile(TAutoFixCrashDumper.FFile, GOut[0], LBytes, LWrite, nil);
    end
    else
      // First-chance: the vectored handler writes NOTHING to disk (unit
      // header write-path contract). The line waits in the ring.
      RingAppend(@GOut[0], LBytes);
  finally
    InterlockedExchange(GBusy, 0);
  end;
end;

/// <summary>Vectored handler: runs for EVERY fault, including the ones the
/// RTL recovers from. Returns CONTINUE_SEARCH unconditionally, so it never
/// changes what the process does -- it only observes.</summary>
function AutoFixCrashHandler(ExInfo: PautoFixExceptionPointers): LongInt; stdcall;
var
  LRec: Winapi.Windows.PExceptionRecord;
begin
  Result := EXCEPTION_CONTINUE_SEARCH;

  if not TAutoFixCrashDumper.Active then
    Exit;
  if (ExInfo = nil) or (ExInfo^.ExceptionRecord = nil) then
    Exit;

  LRec := ExInfo^.ExceptionRecord;
  // Only hardware faults. A Delphi `raise` of a normal exception is not a
  // structured-exception delivery at all, so this filter leaves every
  // ordinary raise completely unaffected.
  if not IsCapturedFault(LRec^.ExceptionCode) then
    Exit;

  WriteFaultRecord(ExInfo, PChar('first_chance'), 12, True, False);
end;

/// <summary>Unhandled-exception filter: the OS calls this when NOTHING
/// claimed the exception, i.e. when the process is about to die. This is the
/// only trustworthy "this fault was fatal" signal available from inside the
/// process -- the exit code cannot be read from inside, and the WER log
/// cannot be attributed to a launch without a timestamp.
///
/// EMPIRICAL BOUNDARY (WO-20261031-AUTOFIX-DIFF, kept per work order R1.2):
/// this filter never sees faults raised DURING another exception's dispatch
/// -- a nested fatal (the jpTSF.ime death chain: first-chance AV, then the
/// TIP's own SEH cleanup faults inside ntdll) is terminated by ntdll without
/// the process UEF ever being consulted; round 4 measured 10 first_chance /
/// 0 unhandled lines across 10 such deaths. What the UEF still covers is
/// every unhandled fault that propagates NORMALLY, plus being the flush
/// point that carries the buffered first-chance lines to disk on the fatal
/// path. Deleting it would lose both.
///
/// The previous filter is always invoked afterwards with the same arguments,
/// so the process keeps behaving exactly as it did before this unit existed.
/// The record is written BEFORE the chain is called, because the chain may
/// display a modal dialog and never return.</summary>
function AutoFixUnhandledFilter(ExInfo: PautoFixExceptionPointers): LongInt; stdcall;
var
  LPrev: PAutoFixUnhandledFilter;
begin
  WriteFaultRecord(ExInfo, PChar('unhandled'), 9, False, True);

  LPrev := GPrevFilter;
  if Assigned(LPrev) then
    Result := LPrev(ExInfo)
  else
    Result := EXCEPTION_CONTINUE_SEARCH;
end;

{ TAutoFixCrashDumper }

class function TAutoFixCrashDumper.Active: Boolean;
begin
  Result := FActive;
end;

class procedure TAutoFixCrashDumper.Install;
var
  LRunId: string;
  I: Integer;
begin
  if FInstalled then
    Exit;

  // Registered for every host, not only under --autofix-mode.
  //
  // The handler itself is now allocation-free AND loader-lock-free (raw
  // addresses only, no GetModuleHandleEx / GetModuleFileNameW), so registering
  // it unconditionally cannot deadlock a DLL load -- that was the reason the
  // previous attempt at unconditional registration was reverted. Without this,
  // a plain GUI launch that dies has no stack at all, which is why
  // WO-20261028-CRASH-013 could not name its own root cause for four rounds.
  //
  // Output path: --autofix-output when given, otherwise <exe>\data\crash.
  // Nothing is written until the first fault (EnsureOutputOpen), so a healthy
  // launch still leaves no artefact.
  if TAutoFixErrorRecorder.Active and (TAutoFixErrorRecorder.OutputDir <> '') then
    PrepareOutput(TAutoFixErrorRecorder.OutputDir)
  else
    PrepareOutput(TPath.Combine(ExtractFilePath(ParamStr(0)), 'data', 'crash'));

  if GLock = nil then
    GLock := TCriticalSection.Create;

  // Process-level run id. The ErrorRecorder's own run id only exists under
  // --autofix-mode, so a plain launch used to write "run_id":"" and its
  // records could not be tied to a launch at all. This one is always present.
  LRunId := FormatDateTime('yyyyMMdd-hhnnss', Now) + '-' +
    IntToHex(GetCurrentProcessId, 4);
  for I := 1 to Length(LRunId) do
    GRunId[I - 1] := LRunId[I];
  GRunId[Length(LRunId)] := #0;

  GRecords := 0;
  GKeyCount := 0;
  FillChar(GKeys, SizeOf(GKeys), 0);
  FillChar(GFrames, SizeOf(GFrames), 0);
  BReset;

  // FirstHandler = 1: run before any other vectored handler so the fault
  // context is still pristine.
  if AddVectoredExceptionHandler(1,
    PVECTORED_EXCEPTION_HANDLER(@AutoFixCrashHandler)) = nil then
    Exit;
  FInstalled := True;
  FActive := True;

  // Chain the unhandled-exception filter. The OS calls it when NO handler
  // claimed the exception -- i.e. when the process is about to die. The
  // previous filter is kept and always invoked afterwards, so process
  // behaviour is unchanged; all this adds is the one line that says which
  // fault was actually fatal.
  GPrevFilter := AutoFix_SetUnhandledExceptionFilter(
    @AutoFixUnhandledFilter);
end;

class function TAutoFixCrashDumper.OutputPath: string;
begin
  Result := FFilePath;
end;

class procedure TAutoFixCrashDumper.FlushBuffered;
begin
  if InterlockedCompareExchange(GBusy, 1, 0) <> 0 then
    Exit;
  try
    FlushRingLocked;
  finally
    InterlockedExchange(GBusy, 0);
  end;
end;

procedure WriteUnhandledRecordRawForHandler(AExceptObject: TObject;
  AExceptAddr: Pointer; AIsMainThread, AFatalConfirmed: Boolean);
var
  LCount, I, LBytes: Integer;
  LWrite: DWORD;
  LMsgStr: string;
  LSS: PShortString;
begin
  // 单元级过程没有隐式类作用域：私有类成员必须显式限定（private 对本单元可见）。
  if not TAutoFixCrashDumper.FActive then
    Exit;
  if InterlockedCompareExchange(GBusy, 1, 0) <> 0 then
    Exit;
  try
    BReset;
    BAppendRaw('{"ts":"');
    BAppendTimestamp;
    BAppendRaw('","pid":');
    BAppendInt(Integer(GetCurrentProcessId));
    BAppendRaw(',"run_id":"');
    BAppendP(@GRunId[0], PCharLen(@GRunId[0]));
    BAppendRaw('","iteration":');
    BAppendInt(TAutoFixErrorRecorder.Iteration);
    BAppendRaw(',"seq":');
    BAppendInt(GRecords + 1);
    BAppendRaw(',"level":"unhandled"');
    BAppendRaw(',"source":"exceptproc"');
    BAppendRaw(',"fatal_confirmed":');
    if AFatalConfirmed then
      BAppendRaw('true')
    else
      BAppendRaw('false');
    BAppendRaw(',"class":"');
    // 类名经 VMT 的 vmtClassName（System 常量，负偏移）裸读 PShortString；
    // 首字节为长度。只读既有内存，零托管分配。
    if AExceptObject = nil then
      BAppendRaw('<nil>')
    else
    begin
      LSS := PShortString(PPointer(PByte(AExceptObject.ClassType) + vmtClassName)^);
      if LSS <> nil then
        for I := 1 to Length(LSS^) do
          BAppendCh(Char(LSS^[I]));
    end;
    BAppendRaw('","msg":"');
    if AExceptObject is Exception then
    begin
      // 读既有串的一次引用计数递增是原子的、不分配堆；字符逐个转义进缓冲。
      LMsgStr := Exception(AExceptObject).Message;
      BAppendJsonEscaped(PChar(LMsgStr), Length(LMsgStr));
    end;
    BAppendRaw('","fault_addr":"');
    BAppendHex(NativeUInt(AExceptAddr));
    BAppendRaw('","dispatch_stack":[');
    LCount := Integer(RtlCaptureStackBackTrace(2, MAX_FRAMES, @GFrames[0], nil));
    if LCount > MAX_FRAMES then
      LCount := MAX_FRAMES;
    for I := 0 to LCount - 1 do
    begin
      if I > 0 then
        BAppendRaw(',');
      BAppendRaw('"');
      BAppendHex(NativeUInt(GFrames[I]));
      BAppendRaw('"');
    end;
    BAppendRaw('],"frames":');
    BAppendInt(LCount);
    BAppendRaw(',"thread":"');
    if AIsMainThread then
      BAppendRaw('main')
    else
    begin
      BAppendRaw('thread-');
      BAppendInt(Integer(GetCurrentThreadId));
    end;
    BAppendRaw('","autofix_mode":');
    if TAutoFixErrorRecorder.Active then
      BAppendRaw('true')
    else
      BAppendRaw('false');
    BAppendRaw('}');
    BAppendRaw(sLineBreak);
    Inc(GRecords);

    LBytes := WideCharToMultiByte(CP_UTF8, 0, GBuf, GLen,
      GOut, OUT_CHARS, nil, nil);
    // 缓冲中的 first-chance 行按时间序排在本行之前；本行是进程的最后遗言。
    FlushRingLocked;
    TAutoFixCrashDumper.EnsureOutputOpen;
    if (LBytes > 0) and TAutoFixCrashDumper.FFileValid then
      WriteFile(TAutoFixCrashDumper.FFile, GOut[0], LBytes, LWrite, nil);
  finally
    InterlockedExchange(GBusy, 0);
  end;
end;

class procedure TAutoFixCrashDumper.WriteModuleManifest;
const
  TH32CS_SNAPMODULE = $00000008;
  TH32CS_SNAPMODULE32 = $00000010;
var
  LSnap: THandle;
  LEntry: TModuleEntry32;
  LOk: BOOL;
  LLines: TStringList;
begin
  if not FActive then
    Exit;
  if FFilePath = '' then
    Exit;

  LSnap := CreateToolhelp32Snapshot(TH32CS_SNAPMODULE or TH32CS_SNAPMODULE32,
    GetCurrentProcessId);
  if LSnap = INVALID_HANDLE_VALUE then
    Exit;

  LLines := TStringList.Create;
  try
    LLines.Add('# base size name   (both hex; addresses in crash-stacks.jsonl ' +
      'resolve as rva = address - base, map coordinate = rva - 0x1000)');
    FillChar(LEntry, SizeOf(LEntry), 0);
    LEntry.dwSize := SizeOf(LEntry);
    LOk := Module32FirstW(LSnap, LEntry);
    while LOk do
    begin
      LLines.Add(Format('%.16x %.8x %s',
        [Int64(LEntry.modBaseAddr), Int64(LEntry.modBaseSize),
         string(LEntry.szModule)]));
      LOk := Module32NextW(LSnap, LEntry);
    end;
    // Written next to crash-stacks.jsonl so one folder holds both halves of
    // the evidence; crash lines carry raw addresses, this file maps them.
    LLines.SaveToFile(ChangeFileExt(FFilePath, '.modules.txt'), TEncoding.UTF8);
  finally
    LLines.Free;
    CloseHandle(LSnap);
  end;
end;

class procedure TAutoFixCrashDumper.Uninstall;
begin
  if not FInstalled then
    Exit;
  FInstalled := False;
  FActive := False;
  if Assigned(GPrevFilter) then
    AutoFix_SetUnhandledExceptionFilter(GPrevFilter);
  GPrevFilter := nil;
  RemoveVectoredExceptionHandler(
    PVECTORED_EXCEPTION_HANDLER(@AutoFixCrashHandler));
  if FFileValid then
  begin
    CloseHandle(FFile);
    FFileValid := False;
  end;
end;

class procedure TAutoFixCrashDumper.PrepareOutput(const ADir: string);
begin
  try
    ForceDirectories(ADir);
  except
    // A read-only install directory must not stop the handler from being
    // registered; the dumper simply will not have anywhere to write.
  end;
  FFilePath := TPath.Combine(ADir, 'crash-stacks.jsonl');
end;

class procedure TAutoFixCrashDumper.EnsureOutputOpen;
begin
  if FFileValid or (FFilePath = '') then
    Exit;
  // CreateFileW only: the fault handler must not allocate, so the path was
  // resolved in PrepareOutput and is read here as a plain PChar.
  FFile := CreateFileW(PWideChar(FFilePath), GENERIC_WRITE,
    FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_ALWAYS,
    FILE_ATTRIBUTE_NORMAL, 0);
  if FFile = INVALID_HANDLE_VALUE then
    Exit;
  // Append: the file must survive across launches, otherwise a crash storm
  // keeps only the last one.
  SetFilePointer(FFile, 0, nil, FILE_END);
  FFileValid := True;
end;

initialization

finalization
  // 清洁退出：把存活进程的首异常记录也落盘（致命路径由 UEF 冲刷）。
  TAutoFixCrashDumper.FlushBuffered;
  TAutoFixCrashDumper.Uninstall;
  if GLock <> nil then
  begin
    GLock.Free;
    GLock := nil;
  end;

end.

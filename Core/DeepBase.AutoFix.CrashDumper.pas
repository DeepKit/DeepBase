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
  private
    class procedure OpenOutput(const ADir: string); static;
  public
    /// <summary>Register the first-chance fault handler. No-op unless AutoFix
    /// mode is active (same --autofix-* command line as ErrorRecorder), so a
    /// normal run registers nothing. Must be called after
    /// TAutoFixErrorRecorder.Install, which parses those flags.</summary>
    class procedure Install; static;
    /// <summary>Remove the handler and close the log. Safe to call when
    /// nothing was installed.</summary>
    class procedure Uninstall; static;
    /// <summary>True when the first-chance handler is registered.</summary>
    class function Active: Boolean; static;
  end;

implementation

uses
  System.SyncObjs,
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
  BUF_CHARS = 8192;
  OUT_CHARS = 32768;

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

  /// <summary>System.pas and Winapi.Windows both declare PExceptionRecord, so
  /// the unqualified name is ambiguous in this unit. Alias the Winapi.Windows
  /// one explicitly — it is the record the OS actually hands the vectored
  /// handler.</summary>
  TAutoFixExceptionPointers = Winapi.Windows.TExceptionPointers;
  PautoFixExceptionPointers = ^TAutoFixExceptionPointers;

  PVECTORED_EXCEPTION_HANDLER = function(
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

{ ---- allocation-free text helpers ---- }

procedure BReset;
begin
  GBuf[0] := #0;
  GLen := 0;
end;

procedure BAppendP(const S: PChar; ALen: Integer);
begin
  if (GLen < 0) or ((GLen + ALen) >= BUF_CHARS) then
    Exit;
  Move(S^, GBuf[GLen], ALen * SizeOf(Char));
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

/// <summary>Allocation-free module base + RVA resolution, appending the bare
/// module name. Deliberately does not reuse StackWalker.ResolveAddr: that one
/// returns a string (allocation) and the caller needs a PChar for the same
/// reason.</summary>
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
    EXCEPTION_ILLEGAL_INSTRUCTION, EXCEPTION_STACK_OVERFLOW,
    EXCEPTION_DATATYPE_MISALIGNMENT:
      Result := True;
  else
    Result := False;
  end;
end;

function AutoFixCrashHandler(ExInfo: PautoFixExceptionPointers): LongInt; stdcall;
var
  LRec: Winapi.Windows.PExceptionRecord;
  LCtx: Winapi.Windows.PContext;
  LKey: TFaultKey;
  LBase, LRva: NativeUInt;
  LCount, I, LBytes: Integer;
  LAccess: Integer;
  LFault: NativeUInt;
  LWrite: DWORD;
begin
  Result := EXCEPTION_CONTINUE_SEARCH;
  if not TAutoFixCrashDumper.Active then
    Exit;
  if (ExInfo = nil) or (ExInfo^.ExceptionRecord = nil) or (GLock = nil) then
    Exit;

  LRec := ExInfo^.ExceptionRecord;
  // Only hardware faults. A Delphi `raise` of a normal exception is not a
  // structured-exception delivery at all, so this filter leaves every
  // ordinary raise completely unaffected.
  if not IsCapturedFault(LRec^.ExceptionCode) then
    Exit;

  LAccess := -1;
  LFault := 0;
  if LRec^.NumberParameters >= 1 then
    LAccess := Integer(LRec^.ExceptionInformation[0]);
  if LRec^.NumberParameters >= 2 then
    LFault := LRec^.ExceptionInformation[1];

  LKey.Code := LRec^.ExceptionCode;
  LKey.Fault := LFault;
  LKey.Access := LAccess;

  LCtx := ExInfo^.ContextRecord;
  if LCtx = nil then
    Exit;

  // Dedup by (code, faulting address, access kind): one root cause, one line.
  GLock.Enter;
  try
    if FaultSeen(LKey) then
      Exit;
    if GRecords >= MAX_RECORDS then
      Exit;
    Inc(GRecords);

    LCount := Integer(RtlCaptureStackBackTrace(0, MAX_FRAMES,
      @GFrames[0], nil));
    if LCount > MAX_FRAMES then
      LCount := MAX_FRAMES;

    BReset;
    BAppendRaw('{"run_id":"');
    BAppendRaw(TAutoFixErrorRecorder.RunId);
    BAppendRaw('","iteration":');
    BAppendInt(TAutoFixErrorRecorder.Iteration);
    BAppendRaw(',"seq":');
    BAppendInt(GRecords);
    BAppendRaw(',"level":"fault","code":"');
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
    if ResolveInline(Pointer(LCtx^.Rip), LBase, LRva) then
    begin
      BAppendRaw('","rva":"');
      BAppendHex(LRva);
    end;
    BAppendRaw('","rsp":"');
    BAppendHex(LCtx^.Rsp);
    BAppendRaw('","stack":[');

    for I := 0 to LCount - 1 do
    begin
      if I > 0 then
        BAppendRaw(',');
      BAppendRaw('{"module_name":"');
      if ResolveInline(GFrames[I], LBase, LRva) then
      begin
        BAppendRaw('","rva":"');
        BAppendHex(LRva);
        BAppendRaw('"}');
      end
      else
        BAppendRaw('<unknown>","rva":"0000000000000000"}');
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

    // UTF-8, to match runtime-errors.jsonl so one reader handles both.
    LBytes := WideCharToMultiByte(CP_UTF8, 0, GBuf, -1,
      GOut, OUT_CHARS, nil, nil);
    if (LBytes > 0) and TAutoFixCrashDumper.FFileValid then
      WriteFile(TAutoFixCrashDumper.FFile, GOut[0], LBytes, LWrite, nil);
  finally
    GLock.Leave;
  end;
end;

{ TAutoFixCrashDumper }

class function TAutoFixCrashDumper.Active: Boolean;
begin
  Result := FActive;
end;

class procedure TAutoFixCrashDumper.Install;
begin
  if FInstalled then
    Exit;
  // Gated on the same command-line switch as the rest of AutoFix, so a
  // normal production run never registers a handler.
  if not TAutoFixErrorRecorder.Active then
    Exit;
  if TAutoFixErrorRecorder.OutputDir = '' then
    Exit;

  if GLock = nil then
    GLock := TCriticalSection.Create;

  OpenOutput(TAutoFixErrorRecorder.OutputDir);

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
end;

class procedure TAutoFixCrashDumper.Uninstall;
begin
  if not FInstalled then
    Exit;
  FInstalled := False;
  FActive := False;
  RemoveVectoredExceptionHandler(
    PVECTORED_EXCEPTION_HANDLER(@AutoFixCrashHandler));
  if FFileValid then
  begin
    CloseHandle(FFile);
    FFileValid := False;
  end;
end;

class procedure TAutoFixCrashDumper.OpenOutput(const ADir: string);
var
  LPath: string;
begin
  ForceDirectories(ADir);
  LPath := TPath.Combine(ADir, 'crash-stacks.jsonl');
  FFile := CreateFileW(PChar(LPath), GENERIC_WRITE,
    FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_ALWAYS,
    FILE_ATTRIBUTE_NORMAL, 0);
  if FFile = INVALID_HANDLE_VALUE then
    Exit;
  // Append: the file must survive across iterations of the AutoFix loop.
  SetFilePointer(FFile, 0, nil, FILE_END);
  FFileValid := True;
end;

initialization

finalization
  TAutoFixCrashDumper.Uninstall;
  if GLock <> nil then
  begin
    GLock.Free;
    GLock := nil;
  end;

end.

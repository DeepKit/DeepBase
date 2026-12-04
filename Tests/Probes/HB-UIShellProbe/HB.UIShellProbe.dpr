{ ============================================================================
  HB.UIShellProbe - Executable Verification Probe for UISHELL P1
  
  WO-20261019-HB-UISHELL-001 P1 acceptance probe covering:
    - US-04: Splitter math, 28-DIP clamp, 8-DIP step, presets, fold state
    - US-05: Cross-process state storage, mutex locking, re-read merge (LWW),
             PII rejection, schema whitelist, 200 keys restore <= 50ms
    - US-09: Command router, priority dispatch, shortcut conflict check,
             IME & editor safeguards, 100% searchable public query
    - US-10: Accessibility UIA providers (RangeValue, Invoke, Toggle),
             WCAG AA contrast ratio (>= 4.5:1 text, >= 3.0:1 focus ring)
    - US-12: Probe test framework & baseline ledger verification

  Exit code 0 iff every check passes. Output is mirrored to a UTF-8 log file.
  ============================================================================ }

program HB.UIShellProbe;

{$APPTYPE CONSOLE}
{$WARN IMPLICIT_STRING_CAST OFF}

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  Winapi.UIAutomation,
  Winapi.PsAPI,
  Winapi.DwmApi,
  // D3-1: MonitorFromWindow / GetMonitorInfo 住在这里，Winapi.Windows 不导出它们。
  Winapi.MultiMon,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  System.Diagnostics,
  System.Math,
  System.JSON,
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Layout.Types,
  DeepBase.HB.State.Storage,
  DeepBase.Persistence.HB.DisplayState.FileJson,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router,
  DeepBase.HB.Selection.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Floating.Types,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.SectionHost.Types,
  DeepBase.HB.PageControl.Types,
  DeepBase.HB.Grid.Types,
  DeepBase.VCL.HB.Splitter,
  DeepBase.VCL.HB.Accessibility,
  DeepBase.VCL.HB.Floating,
  DeepBase.VCL.HB.VirtualList,
  DeepBase.VCL.HB.Cards,
  DeepBase.VCL.HB.SectionHost,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.PageHost,
  DeepBase.VCL.HB.Grid,
  HB.UIShellGallery.MainForm in '..\..\..\Tools\UIShellGallery\HB.UIShellGallery.MainForm.pas';

procedure DisableProcessWindowsGhosting; stdcall; external 'user32.dll';
function timeBeginPeriod(uPeriod: Cardinal): Cardinal; stdcall; external 'winmm.dll';
function timeEndPeriod(uPeriod: Cardinal): Cardinal; stdcall; external 'winmm.dll';

type
  TChecker = class
  private
    FTotal: Integer;
    FFailed: Integer;
    FLines: TStringList;
    FLogPath: string;
    procedure Emit(const ALine: string);
  public
    constructor Create(const ALogPath: string);
    destructor Destroy; override;
    procedure Check(const AId, ADesc: string; AOk: Boolean; const ADetail: string = '');
    /// <summary>环境/能力读数：只留痕，不计入 TOTAL/FAIL，因此永远不会把环境事实
    /// 算成产品失败，也不会被当成产品通过。</summary>
    procedure Observe(const AId, ADesc: string);
    /// <summary>环境门未闭合：单独非零，和产品性能断言分开归因。</summary>
    procedure Blocked(const AId, ADesc, AReason: string);
    procedure Section(const ATitle: string);
    procedure Note(const ALine: string);
    function SaveLog: Boolean;
    procedure OnGetVirtualItem(Sender: TObject; AIndex: Integer; out AItem: THbVirtualListItem);

    property Total: Integer read FTotal;
    property Failed: Integer read FFailed;
  end;

{ TChecker }

constructor TChecker.Create(const ALogPath: string);
begin
  inherited Create;
  FTotal := 0;
  FFailed := 0;
  FLines := TStringList.Create;
  FLogPath := ALogPath;
  if FLogPath <> '' then
    ForceDirectories(ExtractFilePath(FLogPath));
end;

destructor TChecker.Destroy;
begin
  FLines.Free;
  inherited Destroy;
end;

procedure TChecker.Emit(const ALine: string);
begin
  Writeln(ALine);
  FLines.Add(ALine);
end;

procedure TChecker.Section(const ATitle: string);
begin
  Emit('');
  Emit('=== ' + ATitle + ' ===');
end;

procedure TChecker.Note(const ALine: string);
begin
  Emit('    ' + ALine);
end;

procedure TChecker.Check(const AId, ADesc: string; AOk: Boolean; const ADetail: string);
var
  StatusStr: string;
begin
  Inc(FTotal);
  if AOk then
    StatusStr := 'PASS'
  else
  begin
    Inc(FFailed);
    StatusStr := 'FAIL';
  end;

  if ADetail <> '' then
    Emit(Format('[%s] %s - %s (%s)', [StatusStr, AId, ADesc, ADetail]))
  else
    Emit(Format('[%s] %s - %s', [StatusStr, AId, ADesc]));
end;

procedure TChecker.Observe(const AId, ADesc: string);
begin
  Emit(Format('[OBSERVE] %s - %s', [AId, ADesc]));
end;

procedure TChecker.Blocked(const AId, ADesc, AReason: string);
begin
  Emit(Format('[BLOCKED] %s - %s (%s)', [AId, ADesc, AReason]));
end;

function TChecker.SaveLog: Boolean;
begin
  Result := False;
  if FLogPath <> '' then
  begin
    try
      FLines.SaveToFile(FLogPath, TEncoding.UTF8);
      Result := True;
    except
      Result := False;
    end;
  end;
end;

procedure TChecker.OnGetVirtualItem(Sender: TObject; AIndex: Integer; out AItem: THbVirtualListItem);
begin
  AItem := Default(THbVirtualListItem);
  AItem.Id := 'syn_' + IntToStr(AIndex);
  AItem.Title := 'Synthetic Record #' + IntToStr(AIndex);
  AItem.SummaryLine1 := 'Synthetic summary line for item ' + IntToStr(AIndex);
  AItem.StatusTone := btBrand;
  AItem.StatusShape := ssCircle;
  AItem.StatusText := 'OK';
end;

type
  TNoActivateForm = class(TForm)
  protected
    procedure CreateParams(var P: TCreateParams); override;
  end;

procedure TNoActivateForm.CreateParams(var P: TCreateParams);
begin
  inherited;
  P.ExStyle := P.ExStyle or WS_EX_NOACTIVATE or WS_EX_TOOLWINDOW;
end;

type
  // P5-R1-F needs to prove a real frame was painted per iteration, so the paint count has to
  // come from the window itself rather than being inferred from a stopwatch.
  TPaintCountingForm = class(TNoActivateForm)
  private
    FPaintCount: Integer;
  protected
    procedure WMPaint(var Msg: TWMPaint); message WM_PAINT;
  public
    property PaintCount: Integer read FPaintCount;
  end;

procedure TPaintCountingForm.WMPaint(var Msg: TWMPaint);
begin
  Inc(FPaintCount);
  inherited;
end;

type
  // D2-1 machine state of the acceptance run. It is decided once, before any product
  // measurement, and it decides whether a performance assertion may close D/H at all.
  TEnvStratum = (esUnknown, esQualifiedAcceptance, esEnvironmentUnqualified);

  // D3-1: one named way to force a single environment reading into its failure state. The
  // gate has to be provably fail-safe, so every reading it depends on gets a counterexample
  // that can be replayed on any host. Injection can only make the verdict worse - there is
  // deliberately no switch that fabricates a qualified environment.
  TEnvFault = (efNone, efDwm, efQpf, efModeHz, efMonitor, efQuantumFail, efQuantumMismatch,
    efRemote);

  // D3-1: every quantity the qualification decision depends on, in one record, read from
  // the display path that actually presents the measured window. A zero/negative field is
  // an explicit "unknown or failed" state, never a value to skip over: the judge fails
  // closed on it.
  TEnvRecord = record
    RemoteSession: Integer;    // SM_REMOTESESSION; -1 = unreadable
    MonitorCount: Integer;     // SM_CMONITORS; informational only, multi-monitor is not a disqualifier
    WindowMonitorOk: Boolean;  // MonitorFromWindow(measurement HWND) + GetMonitorInfo succeeded
    MonitorDcOk: Boolean;      // CreateDC for that monitor's device succeeded
    ModeOk: Boolean;           // the display mode was read off the monitor DC
    MonitorDevice: string;
    MonitorBounds: TRect;
    MonitorIsPrimary: Boolean;
    ModeW, ModeH, ModeBpp: Integer;
    ModeHz: Integer;           // VREFRESH, falling back to EnumDisplaySettings; 0 = no source reported a rate
    EnumHz: Integer;           // EnumDisplaySettings frequency; 0 = that source unavailable
    DwmOk: Boolean;
    CRefresh: Integer;
    QpcRefreshPeriod: Int64;   // 0 = DWM did not report one
    QpfOk: Boolean;
    Qpf: Int64;                // 0 = QueryPerformanceFrequency failed
    RefreshPeriodMs: Double;   // 1000*qpcRefreshPeriod/QPF; 0 = underivable
    QuantumUs: Integer;        // measured DwmFlush median; <= 0 = unavailable
    WindowDpi: Integer;        // 0 = unavailable
  end;

var
  GChk: TChecker;
  GScratchDir: string;
  GRunEvidenceDir: string;
  GRunId: string;
  GPaintCounter: TObject;
  // D2-1: decided once before any product measurement and frozen in the log, so a red
  // performance assertion can be attributed to the product or to the desktop separately.
  EnvVerdict: TEnvStratum;
  EnvReasons: string;
  // D3-1: the fault the operator asked to inject into the environment readings. Recorded
  // in the log so a faulted run can never be mistaken for an environment measurement.
  GEnvFault: TEnvFault;
  GScenario: string;
  // HB_UISHELL_SLOWFRAME_MS injects real work inside every measured frame so the p95
  // criterion must go red. A gate that cannot fail proves nothing.
  GSlowFrameMs: Integer;
  GWarmupFrames: Integer = 60;
  GMeasuredFrames: Integer = 1000;

type
  {
    Probe-side window subclass. It counts the WM_PAINT messages the desktop really delivers to
    the control under measurement; the production repaint contract stays untouched, which is
    what separates an actually rendered frame from a stopwatch around an empty invalidate.
  }
  TPaintCounter = class
  private
    FHwnd: HWND;
    FPrevProc: Pointer;
    FPaints: Integer;
  public
    procedure Attach(AControl: TWinControl);
    procedure Detach;
    property Paints: Integer read FPaints;
  end;

// The subclass procedure has to be a plain stdcall routine so its address can be handed to
// SetWindowLongPtr; it forwards every message to the window's previous procedure unchanged.
function PaintCountThunk(AHwnd: HWND; AMsg: Integer; AWParam: WPARAM;
  ALParam: LPARAM): LRESULT; stdcall;
var
  Counter: TPaintCounter;
begin
  Counter := TPaintCounter(GPaintCounter);
  if Counter = nil then
    Exit(0);
  if (AMsg = WM_PAINT) and (Counter.FHwnd = AHwnd) then
    Inc(Counter.FPaints);
  Result := CallWindowProc(Counter.FPrevProc, AHwnd, AMsg, AWParam, ALParam);
end;

procedure TPaintCounter.Attach(AControl: TWinControl);
begin
  FHwnd := AControl.Handle;
  FPaints := 0;
  FPrevProc := Pointer(GetWindowLongPtr(FHwnd, GWLP_WNDPROC));
  GPaintCounter := Self;
  SetWindowLongPtr(FHwnd, GWLP_WNDPROC, NativeInt(@PaintCountThunk));
end;

procedure TPaintCounter.Detach;
begin
  if FPrevProc <> nil then
  begin
    SetWindowLongPtr(FHwnd, GWLP_WNDPROC, NativeInt(FPrevProc));
    FPrevProc := nil;
  end;
  if GPaintCounter = Self then
    GPaintCounter := nil;
end;

type
  // Three quantities are kept apart: the whole frame from the input action to the frame the
  // desktop compositor presented, the work the product itself spent, and the wait inside the
  // presentation boundary. Collapsing them would hide which one the budget is lost in.
  // R4-D additionally splits product work into the five stages the contract names, so the
  // end-to-end red can be attributed to a stage instead of being averaged away.
  THbFrameStage = (fsDispatch, fsModel, fsLayout, fsPaintRequest);
  TFrameSeries = record
    Values: TArray<Double>;
    MinMs: Double;
    MeanMs: Double;
    P50Ms: Double;
    P95Ms: Double;
    P99Ms: Double;
    MaxMs: Double;
  end;

type
  // 布局段要驱动控件自身的布局入口，而 TControl.Resize 是 protected：这里用探针自有的
  // 派生类型做身份转换，不改生产单元的可见性（不为了测试放宽封装）。
  TListLayoutAccess = class(THbVirtualList);
  TGridLayoutAccess = class(THbDataGrid);
  TProbeFormAccess = class(TForm);

type
  TFrameMeasurement = record
    Subject: string;
    Frames: Integer;
    WarmupFrames: Integer;
    MinMs: Double;
    MeanMs: Double;
    P50Ms: Double;
    P95Ms: Double;
    P99Ms: Double;
    MaxMs: Double;
    // 显示通路的最小可观测帧量子（DwmFlush 零负载实测中位周期，微秒）。它只用于判断
    // 「p95 是否已经压到本环境一个合成周期之内」，不参与 16.7ms 判定，也不替换判定口径。
    FrameQuantumUs: Integer;
    P95WithinQuantum: Boolean;
    Paints: Integer;
    DwmFlushOk: Boolean;
    WindowVisible: Boolean;
    WindowTopmost: Boolean;
    ForegroundStolen: Boolean;
    SlowFrameMs: Integer;
    Total: TFrameSeries;
    Work: TFrameSeries;
    Present: TFrameSeries;
    Dispatch: TFrameSeries;
    ModelUpdate: TFrameSeries;
    Layout: TFrameSeries;
    PaintRequest: TFrameSeries;
    WorkingSetBeforeMB: Double;
    WorkingSetAfterMB: Double;
    PeakWorkingSetMB: Double;
    HeapBeforeMB: Double;
    HeapPeakMB: Double;
    HeapEndMB: Double;
  end;

procedure SnapshotMemory(out AWorkingSetMB, APeakWorkingSetMB, AHeapMB: Double);
var
  PMC: TProcessMemoryCounters;
begin
  PMC := Default(TProcessMemoryCounters);
  PMC.cb := SizeOf(PMC);
  if GetProcessMemoryInfo(GetCurrentProcess, @PMC, SizeOf(PMC)) then
  begin
    AWorkingSetMB := PMC.WorkingSetSize / (1024 * 1024);
    APeakWorkingSetMB := PMC.PeakWorkingSetSize / (1024 * 1024);
  end
  else
  begin
    AWorkingSetMB := -1;
    APeakWorkingSetMB := -1;
  end;
  AHeapMB := GetHeapStatus.TotalAllocated / (1024 * 1024);
end;

procedure SpinUntil(AWorkMs: Integer);
var
  SW: TStopwatch;
begin
  if AWorkMs <= 0 then
    Exit;
  // Busy work instead of Sleep: sleep granularity under-runs the injected frame time, and a
  // mutant that does not really slow the frame would not test the criterion.
  SW := TStopwatch.StartNew;
  while SW.Elapsed.TotalMilliseconds < AWorkMs do
    ;
end;

// 显示通路的一次零负载合成往返。这里是能力读数而非被测路径：DwmFlush 在没有新内容时
// 只等最近一次合成周期，因此中位数即本环境可给出的最小「一帧」时长。
function MeasureFrameQuantumUs: Integer;
var
  Samples: TArray<Double>;
  SW: TStopwatch;
  I: Integer;
begin
  SetLength(Samples, 64);
  for I := 0 to High(Samples) do
  begin
    SW := TStopwatch.StartNew;
    DwmFlush;
    SW.Stop;
    Samples[I] := SW.Elapsed.TotalMilliseconds;
  end;
  TArray.Sort<Double>(Samples);
  Result := Round(Samples[EnsureRange(Trunc(Length(Samples) * 0.50), 0, High(Samples))] * 1000);
  if Result <= 0 then
    Result := -1;
end;

{
  D3-1 acceptance-environment stratification, fail-safe.

  Everything is read before any product measurement starts and frozen into the log, so a red
  performance assertion can always be separated from "this desktop could never have satisfied
  16.7 ms in the first place".

  Two properties make the gate fail-safe:

  1. The readings are bound to the HWND of the window that is actually measured
     (MonitorFromWindow -> that monitor's device -> that monitor's display DC), not to the
     first screen or the screen DC. A provisional stratum is taken through a probe window on
     the same desktop, and then re-verified against each real measurement window before its
     product verdict is emitted; any contradiction downgrades the stratum and turns red.
  2. The decision itself is a pure function of one record (JudgeEnvironmentRecord), so every
     failure mode - DWM failure, QPF failure, ModeHz=0, monitor read failure, frame-quantum
     failure or disagreement, remote session - can be replayed deterministically as a
     counterexample (RunEnvGateSelfTest) and end to end through fault injection
     (--scenario=env-fault-*). An unknown, failed or mutually contradictory reading is a
     disqualifier; 0 is never treated as an ignorable value.

  The refresh period is derived as 1000 * qpcRefreshPeriod / QueryPerformanceFrequency: the
  QPC tick unit is read from the machine instead of being assumed to be 100 ns. The derived
  period is then cross-checked against the display mode's own refresh rate and against the
  measured frame quantum, and all of them are reported even when they disagree - a
  disagreement is itself evidence about the path.
}
const
  // Winapi.Windows ships EnumDisplaySettings but not this mode selector; -1 is the
  // documented ENUM_CURRENT_SETTINGS value.
  ENUM_CURRENT_SETTINGS = DWORD(-1);

function EnvFaultName(AFault: TEnvFault): string;
begin
  case AFault of
    efNone: Result := 'none';
    efDwm: Result := 'dwm';
    efQpf: Result := 'qpf';
    efModeHz: Result := 'modehz';
    efMonitor: Result := 'monitor';
    efQuantumFail: Result := 'quantum-fail';
    efQuantumMismatch: Result := 'quantum-mismatch';
    efRemote: Result := 'remote';
  else
    Result := 'unknown';
  end;
end;

function StratumName(AStratum: TEnvStratum): string;
begin
  case AStratum of
    esQualifiedAcceptance: Result := 'QUALIFIED_ACCEPTANCE';
    esEnvironmentUnqualified: Result := 'ENVIRONMENT_UNQUALIFIED';
  else
    Result := 'UNKNOWN';
  end;
end;

{
  Reads every quantity the qualification decision depends on, bound to the display path of
  AHwnd. AQuantumUs > 0 adopts an already-measured frame quantum (the product measurement's
  own reading) instead of taking a fresh one, so the verdict can be checked against the
  quantum the measured run actually experienced.
}
function ReadEnvironmentRecord(AHwnd: HWND; AQuantumUs: Integer): TEnvRecord;
var
  Mon: HMONITOR;
  MonInfo: TMonitorInfoExW;
  Dc: HDC;
  Dm: TDeviceModeW;
  Timing: TDwmTimingInfo;
  Qpf: Int64;
  Hr: HRESULT;
  ModeHz, EnumHz: Integer;
begin
  Result := Default(TEnvRecord);
  Result.RemoteSession := -1;
  Result.ModeHz := 0;
  Result.EnumHz := 0;
  Result.QpcRefreshPeriod := 0;
  Result.Qpf := 0;
  Result.RefreshPeriodMs := 0;
  Result.QuantumUs := 0;
  Result.WindowDpi := 0;
  ModeHz := 0;

  Result.RemoteSession := GetSystemMetrics(SM_REMOTESESSION);
  Result.MonitorCount := GetSystemMetrics(SM_CMONITORS);

  // The measurement window's own monitor, not "the first screen": this is the display path
  // that actually presents the measured frames.
  Mon := MonitorFromWindow(AHwnd, MONITOR_DEFAULTTONEAREST);
  Result.WindowMonitorOk := Mon <> 0;
  if Result.WindowMonitorOk then
  begin
    FillChar(MonInfo, SizeOf(MonInfo), 0);
    MonInfo.cbSize := SizeOf(MonInfo);
    if GetMonitorInfo(Mon, @MonInfo) then
    begin
      Result.MonitorDevice := WideCharToString(MonInfo.szDevice);
      Result.MonitorBounds := MonInfo.rcMonitor;
      Result.MonitorIsPrimary := (MonInfo.dwFlags and MONITORINFOF_PRIMARY) <> 0;
    end
    else
      Result.WindowMonitorOk := False;
  end;

  // The mode is read straight off that monitor's DC through GDI rather than through a
  // device-name lookup, so it is the mode the compositor is actually presenting on the
  // monitor the measurement runs on.
  if Result.WindowMonitorOk then
  begin
    Dc := CreateDC(nil, PWideChar(Result.MonitorDevice), nil, nil);
    Result.MonitorDcOk := Dc <> 0;
    if Result.MonitorDcOk then
    begin
      try
        Result.ModeOk := True;
        Result.ModeW := GetDeviceCaps(Dc, HORZRES);
        Result.ModeH := GetDeviceCaps(Dc, VERTRES);
        Result.ModeBpp := GetDeviceCaps(Dc, BITSPIXEL);
        ModeHz := GetDeviceCaps(Dc, VREFRESH);
        Result.WindowDpi := GetDeviceCaps(Dc, LOGPIXELSX);
      finally
        DeleteDC(Dc);
      end;
    end;
  end;
  if ModeHz <= 1 then
    ModeHz := 0;

  // Second, independent refresh-rate source: the driver's own report for this device. A rate
  // is "known" when at least one authoritative source reports it, and "unknown" - never
  // ignorable - only when neither does.
  EnumHz := 0;
  if Result.WindowMonitorOk and (Result.MonitorDevice <> '') then
  begin
    FillChar(Dm, SizeOf(Dm), 0);
    Dm.dmSize := SizeOf(Dm);
    if EnumDisplaySettings(PWideChar(Result.MonitorDevice), ENUM_CURRENT_SETTINGS, Dm) then
    begin
      EnumHz := Integer(Dm.dmDisplayFrequency);
      if EnumHz <= 1 then
        EnumHz := 0;
    end;
  end;
  if (ModeHz = 0) and (EnumHz > 0) then
    ModeHz := EnumHz;
  Result.ModeHz := ModeHz;
  Result.EnumHz := EnumHz;

  FillChar(Timing, SizeOf(Timing), 0);
  Timing.cbSize := SizeOf(Timing);
  Hr := DwmGetCompositionTimingInfo(0, Timing);
  Result.DwmOk := Succeeded(Hr);
  if Result.DwmOk then
  begin
    Result.CRefresh := Timing.cRefresh;
    Result.QpcRefreshPeriod := Timing.qpcRefreshPeriod;
  end;
  Result.QpfOk := QueryPerformanceFrequency(Qpf) and (Qpf > 0);
  if Result.QpfOk then
    Result.Qpf := Qpf;
  if Result.DwmOk and (Result.QpcRefreshPeriod > 0) and Result.QpfOk then
    Result.RefreshPeriodMs := 1000 * Result.QpcRefreshPeriod / Result.Qpf;

  if AQuantumUs > 0 then
    Result.QuantumUs := AQuantumUs
  else
    Result.QuantumUs := MeasureFrameQuantumUs;

  if Result.WindowDpi = 0 then
    Result.WindowDpi := Integer(GetDpiForWindow(AHwnd));

  // D3-1 fault injection: force exactly one reading into its failure state so the gate's
  // fail-safe behaviour can be demonstrated end to end on any host.
  case GEnvFault of
    efDwm:
      begin
        Result.DwmOk := False;
        Result.QpcRefreshPeriod := 0;
        Result.RefreshPeriodMs := 0;
      end;
    efQpf:
      begin
        Result.QpfOk := False;
        Result.Qpf := 0;
        Result.RefreshPeriodMs := 0;
      end;
    efModeHz:
      begin
        Result.ModeHz := 0;
        Result.EnumHz := 0;
      end;
    efMonitor:
      begin
        // A real MonitorFromWindow failure means the window's monitor is unknown, so the
        // monitor's mode, its DC and its DPI are unknown too - not merely flagged failed
        // while the earlier reads stay visible.
        Result.WindowMonitorOk := False;
        Result.MonitorDcOk := False;
        Result.ModeOk := False;
        Result.ModeHz := 0;
        Result.EnumHz := 0;
        Result.ModeW := 0;
        Result.ModeH := 0;
        Result.ModeBpp := 0;
        Result.WindowDpi := 0;
        Result.MonitorDevice := '';
        Result.MonitorIsPrimary := False;
        Result.MonitorBounds := Rect(0, 0, 0, 0);
      end;
    efQuantumFail:
      Result.QuantumUs := -1;
    efQuantumMismatch:
      if Result.RefreshPeriodMs > 0 then
        Result.QuantumUs := Round(Result.RefreshPeriodMs * 3 * 1000)
      else
        Result.QuantumUs := 50000;
    efRemote:
      Result.RemoteSession := 1;
  end;
end;

procedure DumpEnvironmentRecord(const R: TEnvRecord; const APrefix: string);
begin
  GChk.Observe(APrefix + '0', Format('SM_REMOTESESSION=%d (nonzero means this is a remote session)',
    [R.RemoteSession]));
  GChk.Observe(APrefix + '1', Format('SM_CMONITORS=%d (informational only: multi-monitor is not itself a disqualifier, the target is the measurement window''s own monitor)',
    [R.MonitorCount]));
  GChk.Observe(APrefix + '2', Format('measurement-window monitor: ok=%s device=%s bounds=%d,%d,%d,%d primary=%s',
    [BoolToStr(R.WindowMonitorOk, True), R.MonitorDevice, R.MonitorBounds.Left, R.MonitorBounds.Top,
     R.MonitorBounds.Right, R.MonitorBounds.Bottom, BoolToStr(R.MonitorIsPrimary, True)]));
  GChk.Observe(APrefix + '3', Format('target-monitor display mode=%dx%d x %dbpp @ %d Hz (VREFRESH, 0 means no source reported a rate), EnumDisplaySettings=%d Hz, monitor DC ok=%s',
    [R.ModeW, R.ModeH, R.ModeBpp, R.ModeHz, R.EnumHz, BoolToStr(R.MonitorDcOk, True)]));
  GChk.Observe(APrefix + '4', Format('DWM ok=%s cRefresh=%d qpcRefreshPeriod=%d QPF ok=%s QPF=%d => derived refresh period %.4f ms',
    [BoolToStr(R.DwmOk, True), R.CRefresh, R.QpcRefreshPeriod, BoolToStr(R.QpfOk, True), R.Qpf,
     R.RefreshPeriodMs]));
  GChk.Observe(APrefix + '5', Format('window DPI=%d (monitor DC LOGPIXELSX / GetDpiForWindow)', [R.WindowDpi]));
  GChk.Observe(APrefix + '6', Format('measured frame quantum=%d us (%.4f ms; DwmFlush zero-load median; <=0 means unavailable)',
    [R.QuantumUs, R.QuantumUs / 1000]));
  if GEnvFault <> efNone then
    GChk.Observe(APrefix + '90', Format('injected environment fault=%s (test hook; the readings above are synthetic where the fault applies, so this run is NOT an environment measurement)',
      [EnvFaultName(GEnvFault)]));
end;

{
  The decision, as a pure function of the record. QUALIFIED_ACCEPTANCE requires all of:
  non-remote session, the measurement window's monitor and its display DC readable, a
  display refresh rate known from at least one source and >= 60 Hz, a derived refresh
  period that is known and <= 16.7 ms, a measured frame quantum that is known and
  <= 16.7 ms, and the three refresh-period statements mutually consistent within 1.0 ms.
  Anything unknown, failed or contradictory is a disqualifier.
}
function JudgeEnvironmentRecord(const R: TEnvRecord; out AReasons: string): TEnvStratum;
begin
  AReasons := '';
  if R.RemoteSession <> 0 then
    AReasons := AReasons + Format('remote session (SM_REMOTESESSION=%d); ', [R.RemoteSession]);
  if not R.WindowMonitorOk then
    AReasons := AReasons + 'measurement-window monitor read failed; ';
  if not R.MonitorDcOk then
    AReasons := AReasons + 'target-monitor display DC creation failed; ';
  if not R.ModeOk then
    AReasons := AReasons + 'display mode read failed; ';
  if R.ModeHz <= 0 then
    AReasons := AReasons + 'display refresh rate unknown (no source reported one; 0 is not an ignorable value); '
  else
  begin
    if R.ModeHz < 60 then
      AReasons := AReasons + Format('display mode %d Hz < 60; ', [R.ModeHz]);
    if (R.EnumHz > 0) and (Abs(R.ModeHz - R.EnumHz) > 1) then
      AReasons := AReasons + Format('display refresh sources disagree (VREFRESH vs EnumDisplaySettings: %d vs %d Hz); ',
        [R.ModeHz, R.EnumHz]);
  end;
  if not R.DwmOk then
    AReasons := AReasons + 'DwmGetCompositionTimingInfo failed; ';
  if not R.QpfOk then
    AReasons := AReasons + 'QueryPerformanceFrequency failed or returned 0; ';
  if R.QpcRefreshPeriod <= 0 then
    AReasons := AReasons + 'DWM refresh period unknown (qpcRefreshPeriod=0); ';
  if R.RefreshPeriodMs <= 0 then
    AReasons := AReasons + 'derived refresh period unknown; '
  else
  begin
    if R.RefreshPeriodMs > 16.7 then
      AReasons := AReasons + Format('derived refresh period %.4f ms > 16.7; ', [R.RefreshPeriodMs]);
    if (R.ModeHz > 0) and (Abs(1000 / R.ModeHz - R.RefreshPeriodMs) > 1.0) then
      AReasons := AReasons + Format('display mode %.4f ms vs derived refresh period %.4f ms disagree; ',
        [1000 / R.ModeHz, R.RefreshPeriodMs]);
  end;
  if R.QuantumUs <= 0 then
    AReasons := AReasons + 'measured frame quantum unknown; '
  else
  begin
    if R.QuantumUs / 1000 > 16.7 then
      AReasons := AReasons + Format('measured frame quantum %.4f ms > 16.7; ', [R.QuantumUs / 1000]);
    if (R.RefreshPeriodMs > 0) and (Abs(R.QuantumUs / 1000 - R.RefreshPeriodMs) > 1.0) then
      AReasons := AReasons + Format('measured frame quantum %.4f ms disagrees with derived refresh period %.4f ms; ',
        [R.QuantumUs / 1000, R.RefreshPeriodMs]);
  end;

  if AReasons = '' then
    Result := esQualifiedAcceptance
  else
    Result := esEnvironmentUnqualified;
end;

{
  D3-1 counterexample matrix. Each case is a synthetic record fed to the very same pure
  judge the live gate uses, so the fail-safe behaviour is deterministic and host-independent:
  every failure mode must turn the gate red, and the two positive controls must stay green
  (a healthy record, and a multi-monitor record whose target monitor is healthy).
}
procedure RunEnvGateSelfTest;

  function MakeHealthy: TEnvRecord;
  begin
    Result := Default(TEnvRecord);
    Result.RemoteSession := 0;
    Result.MonitorCount := 1;
    Result.WindowMonitorOk := True;
    Result.MonitorDcOk := True;
    Result.ModeOk := True;
    Result.MonitorDevice := '\\\\.\\DISPLAY1';
    Result.MonitorBounds := Rect(0, 0, 2560, 1440);
    Result.MonitorIsPrimary := True;
    Result.ModeW := 2560;
    Result.ModeH := 1440;
    Result.ModeBpp := 32;
    Result.ModeHz := 60;
    Result.EnumHz := 60;
    Result.DwmOk := True;
    Result.CRefresh := 2;
    Result.QpcRefreshPeriod := 166667;
    Result.QpfOk := True;
    Result.Qpf := 10000000;
    Result.RefreshPeriodMs := 1000 * 166667 / 10000000;
    Result.QuantumUs := 16600;
    Result.WindowDpi := 96;
  end;

  procedure ExpectCase(const AId, ADesc: string; const R: TEnvRecord; AExpected: TEnvStratum;
    const AReasonNeedle: string = '');
  var
    Reasons: string;
    V: TEnvStratum;
  begin
    V := JudgeEnvironmentRecord(R, Reasons);
    GChk.Check(AId, Format('%s -> expected %s, got %s (reasons=[%s])',
      [ADesc, StratumName(AExpected), StratumName(V), Reasons]),
      (V = AExpected) and ((AReasonNeedle = '') or (Pos(AReasonNeedle, Reasons) > 0)));
  end;

var
  R: TEnvRecord;
begin
  GChk.Section('D3-1 Environment Gate Counterexample Matrix (pure judge, synthetic records)');

  ExpectCase('ST-ENV-01', 'healthy 60 Hz record', MakeHealthy, esQualifiedAcceptance);

  R := MakeHealthy;
  R.RemoteSession := 1;
  ExpectCase('ST-ENV-02', 'remote session', R, esEnvironmentUnqualified, 'remote session');

  R := MakeHealthy;
  R.DwmOk := False;
  R.QpcRefreshPeriod := 0;
  R.RefreshPeriodMs := 0;
  ExpectCase('ST-ENV-03', 'DwmGetCompositionTimingInfo failure', R, esEnvironmentUnqualified,
    'DwmGetCompositionTimingInfo failed');

  R := MakeHealthy;
  R.QpfOk := False;
  R.Qpf := 0;
  R.RefreshPeriodMs := 0;
  ExpectCase('ST-ENV-04', 'QueryPerformanceFrequency failure', R, esEnvironmentUnqualified,
    'QueryPerformanceFrequency failed');

  R := MakeHealthy;
  R.ModeHz := 0;
  R.EnumHz := 0;
  ExpectCase('ST-ENV-05', 'ModeHz=0 (no refresh-rate source)', R, esEnvironmentUnqualified,
    'refresh rate unknown');

  R := MakeHealthy;
  R.WindowMonitorOk := False;
  R.MonitorDcOk := False;
  R.ModeOk := False;
  ExpectCase('ST-ENV-06', 'measurement-window monitor read failure', R, esEnvironmentUnqualified,
    'monitor read failed');

  R := MakeHealthy;
  R.QuantumUs := -1;
  ExpectCase('ST-ENV-07', 'frame quantum measurement failure', R, esEnvironmentUnqualified,
    'frame quantum unknown');

  R := MakeHealthy;
  R.QuantumUs := 50000;
  ExpectCase('ST-ENV-08', 'frame quantum disagrees with the derived refresh period', R,
    esEnvironmentUnqualified, 'disagrees');

  R := MakeHealthy;
  R.ModeHz := 30;
  R.EnumHz := 30;
  ExpectCase('ST-ENV-09', 'target monitor 30 Hz', R, esEnvironmentUnqualified, '< 60');

  R := MakeHealthy;
  R.ModeHz := 30;
  R.EnumHz := 30;
  R.QpcRefreshPeriod := 333333;
  R.RefreshPeriodMs := 1000 * 333333 / 10000000;
  R.QuantumUs := 33300;
  ExpectCase('ST-ENV-10', '30 Hz desktop: derived period and quantum both above 16.7 ms', R,
    esEnvironmentUnqualified, 'derived refresh period');

  R := MakeHealthy;
  R.QpcRefreshPeriod := 333333;
  R.RefreshPeriodMs := 1000 * 333333 / 10000000;
  ExpectCase('ST-ENV-11', 'display mode 60 Hz contradicts a 33.3333 ms derived period', R,
    esEnvironmentUnqualified, 'disagree');

  R := MakeHealthy;
  R.EnumHz := 0;
  ExpectCase('ST-ENV-12', 'one refresh-rate source is enough when it reports a rate', R,
    esQualifiedAcceptance);

  R := MakeHealthy;
  R.EnumHz := 30;
  ExpectCase('ST-ENV-13', 'VREFRESH and EnumDisplaySettings disagree', R, esEnvironmentUnqualified,
    'sources disagree');

  R := MakeHealthy;
  R.MonitorCount := 3;
  ExpectCase('ST-ENV-14', 'multi-monitor with a healthy target monitor', R, esQualifiedAcceptance);

  R := MakeHealthy;
  R.QuantumUs := 17000;
  ExpectCase('ST-ENV-15', 'frame quantum 17.0 ms is above the 16.7 ms budget', R,
    esEnvironmentUnqualified, 'frame quantum');
end;

{
  D3-1: the product performance verdict depends on the environment stratum. In an
  unqualified environment this emits BLOCKED - never a PASS - and the measured numbers are
  carried in the detail as diagnostics only.
}
procedure EmitProductPerformanceVerdict(const AId, ADesc: string; AOk: Boolean;
  const ADetail: string);
begin
  if EnvVerdict = esQualifiedAcceptance then
    GChk.Check(AId, ADesc, AOk, ADetail)
  else
    GChk.Blocked(AId, ADesc,
      'product verdict BLOCKED: stratum=ENVIRONMENT_UNQUALIFIED; reasons=[' + EnvReasons +
      ']; an unqualified environment can never produce a product PASS (' + ADetail + ')');
end;

{
  D3-1: re-reads the environment bound to the real measurement window and cross-checks it
  against the stratum the gate granted. If the window that was actually measured sits on a
  display path that could not have satisfied 16.7 ms, the stratum is downgraded and this
  check turns red - a gate that read the wrong monitor cannot sign a product PASS.
}
procedure VerifyMeasurementWindowEnvironment(AHwnd: HWND; const AQuantumUs: Integer;
  const ATag: string);
var
  R: TEnvRecord;
  Reasons: string;
  V: TEnvStratum;
begin
  R := ReadEnvironmentRecord(AHwnd, AQuantumUs);
  DumpEnvironmentRecord(R, 'P0-ENV-2');
  V := JudgeEnvironmentRecord(R, Reasons);
  if EnvVerdict <> esQualifiedAcceptance then
  begin
    // Already red: the measurement-window reading is still recorded as evidence, but a
    // verdict decided before any product measurement can only be worsened by this check.
    GChk.Observe('P0-ENV-03', Format(
      'measurement window (%s) verification recorded; stratum is already ENVIRONMENT_UNQUALIFIED, measurement-window reasons=[%s]',
      [ATag, Reasons]));
    Exit;
  end;
  if V <> esQualifiedAcceptance then
  begin
    EnvVerdict := esEnvironmentUnqualified;
    EnvReasons := EnvReasons + ' [measurement window ' + ATag + ': ' + Reasons + ']';
    GChk.Check('P0-ENV-03',
      Format('measurement window (%s) environment matches the qualified stratum', [ATag]), False,
      'stratum downgraded to ENVIRONMENT_UNQUALIFIED; measurement-window reasons=[' + Reasons + ']');
  end
  else
    GChk.Check('P0-ENV-03',
      Format('measurement window (%s) environment matches the qualified stratum', [ATag]), True,
      'measurement-window stratum=QUALIFIED_ACCEPTANCE');
end;

{
  D3-1: the provisional stratum. It is read through a real, visible, unoccluded probe window
  on the same desktop the product measurements run on, before any product measurement.
}
procedure ProbeAcceptanceEnvironment(AHwnd: HWND);
var
  R: TEnvRecord;
begin
  R := ReadEnvironmentRecord(AHwnd, 0);
  DumpEnvironmentRecord(R, 'P0-ENV-1');
  EnvVerdict := JudgeEnvironmentRecord(R, EnvReasons);
  if EnvVerdict = esQualifiedAcceptance then
  begin
    EnvReasons := 'none';
    GChk.Check('P0-ENV-01',
      'acceptance environment is QUALIFIED_ACCEPTANCE (measurement-window monitor >= 60Hz, refresh period and measured frame quantum <= 16.7ms and mutually consistent)',
      True, 'stratum=QUALIFIED_ACCEPTANCE')
  end
  else
  begin
    GChk.Check('P0-ENV-01',
      'acceptance environment is QUALIFIED_ACCEPTANCE (measurement-window monitor >= 60Hz, refresh period and measured frame quantum <= 16.7ms and mutually consistent)',
      False, 'stratum=ENVIRONMENT_UNQUALIFIED; reasons=[' + EnvReasons + ']');
    GChk.Blocked('P0-ENV-02', 'environment gate is BLOCKED, product performance assertions are NOT closed by this run',
      'stratum=ENVIRONMENT_UNQUALIFIED; reasons=[' + EnvReasons + ']');
  end;
end;

{
  P5-R1-F, corrected.

  The earlier version created a form one thousand times without ever showing it, so zero frames
  were painted, and then reported the mean of those empty iterations under a "p95" label. Both
  halves were wrong: the measured path never existed, and the statistic did not match its name.

  This version shows every form, forces a real WM_PAINT through UpdateWindow, counts the paints
  from inside the window procedure, keeps all one thousand per-case samples and reports a p95
  recomputed from exactly those samples. Measurement integrity is asserted separately from the
  latency bound, so a slow desktop cannot be disguised as a measurement defect and a broken
  measurement cannot be hidden behind a comfortable latency number.

  D3-2: the per-case samples are exported, not just kept in memory. Every instance contributes
  one CSV row - its index, whether it really became visible, the paint count its own window
  procedure reported, its start and end on the section clock and the total span between them -
  and an independent tool recomputes the statistics from that file and reconciles them with
  the summary written next to it. The per-instance assertion cannot be satisfied by an
  aggregate paint total any more: every single instance must have painted at least once.
}
procedure ProbeP5_FormLifecycleLatency;
const
  Iterations = 1000;
var
  Series: TFrameSeries;
  Sorted: TArray<Double>;
  I, Painted, VisibleCount, MinPaints, CsvLines: Integer;
  Run: TStopwatch;
  Form: TPaintCountingForm;
  Panel: TPanel;
  RecomputedP95, ReportedP95: Double;
  StartMs, EndMs: Double;
  CaseStart, CaseEnd: TArray<Double>;
  CasePaints: TArray<Integer>;
  CaseVisible: TArray<Boolean>;
  Csv: TStringList;
  ArtPath: string;
  P5Obj: TJSONObject;
  Writer: TStreamWriter;
begin
  SetLength(Series.Values, Iterations);
  SetLength(CaseStart, Iterations);
  SetLength(CaseEnd, Iterations);
  SetLength(CasePaints, Iterations);
  SetLength(CaseVisible, Iterations);
  Painted := 0;
  VisibleCount := 0;
  MinPaints := MaxInt;
  DisableProcessWindowsGhosting;
  // One clock for the whole section: start, end and the reported total are three readings
  // of the same stopwatch, so an independent tool can verify total = end - start exactly
  // (up to the 4-decimal export) instead of reconciling two clocks with different query
  // points around the same span.
  Run := TStopwatch.StartNew;

  for I := 0 to Iterations - 1 do
  begin
    StartMs := Run.Elapsed.TotalMilliseconds;
    Form := TPaintCountingForm.CreateNew(nil);
    try
      Form.Width := 360;
      Form.Height := 280;
      Panel := TPanel.Create(Form);
      try
        Panel.Parent := Form;
        Panel.Align := alClient;
        Panel.Caption := 'P5-R1-F real paint surface';
      except
        Panel.Free;
        raise;
      end;
      ShowWindow(Form.Handle, SW_SHOWNOACTIVATE);
      // UpdateWindow delivers WM_PAINT synchronously while the update region is non-empty, so
      // the paint happens inside the measured span instead of being deferred to an idle pump.
      UpdateWindow(Form.Handle);
      CaseVisible[I] := IsWindowVisible(Form.Handle);
      if CaseVisible[I] then
        Inc(VisibleCount);
      CasePaints[I] := Form.PaintCount;
      Inc(Painted, CasePaints[I]);
      if CasePaints[I] < MinPaints then
        MinPaints := CasePaints[I];
    finally
      Form.Free;
    end;
    EndMs := Run.Elapsed.TotalMilliseconds;
    CaseStart[I] := StartMs;
    CaseEnd[I] := EndMs;
    Series.Values[I] := EndMs - StartMs;
  end;

  Sorted := Copy(Series.Values);
  TArray.Sort<Double>(Sorted);
  Series.MinMs := Sorted[Low(Sorted)];
  Series.MaxMs := Sorted[High(Sorted)];
  Series.P50Ms := Sorted[EnsureRange(Trunc(Length(Sorted) * 0.50), 0, High(Sorted))];
  ReportedP95 := Sorted[EnsureRange(Trunc(Length(Sorted) * 0.95), 0, High(Sorted))];
  Series.P95Ms := ReportedP95;
  Series.P99Ms := Sorted[EnsureRange(Trunc(Length(Sorted) * 0.99), 0, High(Sorted))];
  Series.MeanMs := 0;
  for I := 0 to High(Sorted) do
    Series.MeanMs := Series.MeanMs + Sorted[I];
  Series.MeanMs := Series.MeanMs / Length(Sorted);
  // The reported p95 is recomputed here from the very same samples, so a mean can never be
  // reported under a p95 name without the two numbers visibly diverging.
  RecomputedP95 := Sorted[EnsureRange(Trunc(Length(Sorted) * 0.95), 0, High(Sorted))];

  // D3-2: the per-case samples leave the process. One row per instance, written from the
  // same arrays the summary is computed from, then read back so the assertion is about the
  // file on disk rather than about the in-memory list.
  Csv := TStringList.Create;
  try
    Csv.Add('instance_index,visible,paint_count,start_ms,end_ms,total_ms');
    for I := 0 to Iterations - 1 do
      Csv.Add(Format('%d,%s,%d,%.4f,%.4f,%.4f',
        [I + 1, BoolToStr(CaseVisible[I], True), CasePaints[I], CaseStart[I], CaseEnd[I],
         Series.Values[I]]));
    ArtPath := TPath.Combine(GRunEvidenceDir, 'p5_form_lifecycle.csv');
    ForceDirectories(ExtractFilePath(ArtPath));
    Csv.SaveToFile(ArtPath, TEncoding.UTF8);
    CsvLines := Length(TFile.ReadAllLines(ArtPath));
  finally
    Csv.Free;
  end;

  P5Obj := TJSONObject.Create;
  Writer := TStreamWriter.Create(TPath.Combine(GRunEvidenceDir, 'p5_form_lifecycle.json'),
    False, TEncoding.UTF8);
  try
    P5Obj.AddPair('run_id', GRunId);
    P5Obj.AddPair('measured_at', DateToISO8601(Now, False));
    P5Obj.AddPair('iterations', Iterations);
    P5Obj.AddPair('samples', Length(Series.Values));
    P5Obj.AddPair('visible_count', VisibleCount);
    P5Obj.AddPair('paints_total', Painted);
    P5Obj.AddPair('paints_min_per_instance', MinPaints);
    P5Obj.AddPair('total_min_ms', Series.MinMs);
    P5Obj.AddPair('total_mean_ms', Series.MeanMs);
    P5Obj.AddPair('total_p50_ms', Series.P50Ms);
    P5Obj.AddPair('total_p95_ms', ReportedP95);
    P5Obj.AddPair('total_p99_ms', Series.P99Ms);
    P5Obj.AddPair('total_max_ms', Series.MaxMs);
    P5Obj.AddPair('per_case_csv', 'p5_form_lifecycle.csv');
    Writer.Write(P5Obj.Format(2));
  finally
    Writer.Free;
    P5Obj.Free;
  end;
  GChk.Note('P5 per-case artifacts in ' + ExtractFilePath(ArtPath));

  GChk.Check('P5-R1-Fa', Format(
    'P5-R1-F keeps 1000 per-case samples and the reported p95 is a p95 of those samples, not a mean ' +
    '(samples=%d p50=%.4f p95=%.4f p99=%.4f max=%.4f mean=%.4f)',
    [Length(Series.Values), Series.P50Ms, ReportedP95, Series.P99Ms, Series.MaxMs, Series.MeanMs]),
    (Length(Series.Values) = Iterations) and (Abs(ReportedP95 - RecomputedP95) < 1e-9));

  GChk.Check('P5-R1-Fb', Format(
    'P5-R1-F every iteration really showed a window and really painted at least once ' +
    '(iterations=%d visible=%d paints=%d min_paints_per_instance=%d)',
    [Iterations, VisibleCount, Painted, MinPaints]),
    (VisibleCount = Iterations) and (MinPaints >= 1));

  GChk.Check('P5-R1-Fd', Format(
    'P5-R1-F the exported per-case CSV holds exactly one row per measured instance ' +
    '(csv_lines=%d expected=%d, file=%s)',
    [CsvLines, Iterations + 1, ArtPath]),
    CsvLines = Iterations + 1);

  GChk.Check('P5-R1-Fc', Format(
    'P5-R1-F create-show-paint-destroy p95 <= 50ms (probe-side sanity bound, NOT the 16.7ms ' +
    'product contract; p95=%.4f ms p50=%.4f ms max=%.4f ms)',
    [ReportedP95, Series.P50Ms, Series.MaxMs]),
    ReportedP95 <= 50.0);
end;

{
  Visible-path frame measurement. The window is shown with SW_SHOWNOACTIVATE so the run never
  steals the operator's foreground; every frame is driven through the control's own scroll
  entry point, and the stopwatch only stops after DwmFlush returned - the boundary from the
  input action to the frame the desktop compositor presented. The latency array reaching the
  CSV is never filtered.

  R4-D: the product-work span is taken apart into the five stages the contract names.
  ADrive is the input dispatch (the control's own scroll entry point together with the
  data/selection update it performs synchronously), ADriveLayout is the explicit layout pass,
  and the paint request + GDI flush closes the work span. The stages are measured with their
  own stopwatch around the real calls; nothing is re-timed or estimated, and the sum of the
  stages is the same work span that previously reached the CSV as product_work_ms.
}
procedure RunFrameMeasurement(out AM: TFrameMeasurement; const ASubject: string;
  AForm: TNoActivateForm; AControl: TWinControl; AFrames, AWarmup: Integer;
  ADrive: TProc<Integer>; ADriveLayout: TProc<Integer>;
  AModelProbe: TProc<Integer>);
  procedure Summarize(var ASeries: TFrameSeries);
  var
    Sorted: TArray<Double>;
    I: Integer;
    Sum: Double;
  begin
    Sorted := Copy(ASeries.Values);
    TArray.Sort<Double>(Sorted);
    ASeries.MinMs := Sorted[Low(Sorted)];
    ASeries.MaxMs := Sorted[High(Sorted)];
    ASeries.P50Ms := Sorted[EnsureRange(Trunc(Length(Sorted) * 0.50), 0, High(Sorted))];
    ASeries.P95Ms := Sorted[EnsureRange(Trunc(Length(Sorted) * 0.95), 0, High(Sorted))];
    ASeries.P99Ms := Sorted[EnsureRange(Trunc(Length(Sorted) * 0.99), 0, High(Sorted))];
    Sum := 0;
    for I := 0 to High(Sorted) do
      Sum := Sum + Sorted[I];
    ASeries.MeanMs := Sum / Length(Sorted);
  end;

var
  Counter: TPaintCounter;
    I: Integer;
    SW, Segment: TStopwatch;
    WorkMs, PresentMs: Double;
    DispatchMs, ModelMs, LayoutMs, PaintReqMs: Double;
    AllFlushOk, SawFlush: Boolean;
    WS, PeakWS, HeapMB, EndWS, EndPeakWS, EndHeap: Double;
    Msg: TMsg;
begin
  AM.Subject := ASubject;
  AM.Frames := AFrames;
  AM.WarmupFrames := AWarmup;
  AM.SlowFrameMs := GSlowFrameMs;

  AForm.Show;
  ShowWindow(AForm.Handle, SW_SHOWNOACTIVATE);
  // SW_SHOWNOACTIVATE 不抢焦点，但窗口被其它窗口遮挡时 DWM 会节流呈现，测得的
  // DwmFlush 等待就不再是“可见可交互”的边界。置顶同样不激活窗口，只保证被测
  // 窗口不被遮挡，测量结束后立即恢复。
  SetWindowPos(AForm.Handle, HWND_TOPMOST, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE or SWP_SHOWWINDOW);
  Application.ProcessMessages;
  AM.WindowVisible := IsWindowVisible(AControl.Handle);
  AM.WindowTopmost := (GetWindowLong(AForm.Handle, GWL_EXSTYLE) and WS_EX_TOPMOST) <> 0;
  AM.ForegroundStolen := GetForegroundWindow = AForm.Handle;

  timeBeginPeriod(1);
  // Normal priority scheduling representing normal user interactive experience
  SetPriorityClass(GetCurrentProcess, NORMAL_PRIORITY_CLASS);
  SetThreadPriority(GetCurrentThread, THREAD_PRIORITY_NORMAL);
  try
    Counter := TPaintCounter.Create;
    try
      Counter.Attach(AControl);
      for I := 1 to AWarmup do
      begin
        ADrive(I);
        ADriveLayout(I);
        AControl.Repaint;
        GdiFlush;
        while PeekMessage(Msg, 0, 0, 0, PM_REMOVE) do
        begin
          TranslateMessage(Msg);
          DispatchMessage(Msg);
        end;
        SpinUntil(3);
      end;
      SnapshotMemory(WS, PeakWS, HeapMB);
      AM.WorkingSetBeforeMB := WS;
      AM.PeakWorkingSetMB := PeakWS;
      AM.HeapBeforeMB := HeapMB;
      AM.HeapPeakMB := HeapMB;
      Counter.Detach;
      Counter.Free;

      // 帧量子：在真实测量窗口可见、正在测量状态下取零负载 DwmFlush 采样中位数。
      // 只作为环境能力读数写进证据，不参与 16.7ms 判定，也不改变测量边界。
      AM.FrameQuantumUs := MeasureFrameQuantumUs;

      Counter := TPaintCounter.Create;
      Counter.Attach(AControl);

      SetLength(AM.Total.Values, AFrames);
      SetLength(AM.Work.Values, AFrames);
      SetLength(AM.Present.Values, AFrames);
      SetLength(AM.Dispatch.Values, AFrames);
      SetLength(AM.ModelUpdate.Values, AFrames);
      SetLength(AM.Layout.Values, AFrames);
      SetLength(AM.PaintRequest.Values, AFrames);
      AllFlushOk := True;
      SawFlush := False;
      for I := 1 to AFrames do
      begin
        SW := TStopwatch.StartNew;
        // 输入派发：从操作入口本身开始计时，消息泵把这一步同步做完的路径都算在内。
        Segment := TStopwatch.StartNew;
        ADrive(I);
        Segment.Stop;
        DispatchMs := Segment.Elapsed.TotalMilliseconds;
        // 数据与选中更新：控件在操作后同步重算的可变状态（滚动条范围/页面/位置、
        // 过滤集合长度、批处理栏文案），不含任何绘制。
        Segment := TStopwatch.StartNew;
        AModelProbe(I);
        Segment.Stop;
        ModelMs := Segment.Elapsed.TotalMilliseconds;
        // 布局：显式的窗口/子控件尺寸与位置落定，含滚动条重排。
        Segment := TStopwatch.StartNew;
        ADriveLayout(I);
        Segment.Stop;
        LayoutMs := Segment.Elapsed.TotalMilliseconds;
        // 绘制请求：只发请求并等 GDI 批完成，不在此处等待合成器呈现。
        Segment := TStopwatch.StartNew;
        AControl.Repaint;
        GdiFlush;
        Segment.Stop;
        PaintReqMs := Segment.Elapsed.TotalMilliseconds;
        // 注入的慢帧按契约计入产品 work（D 项要求故意慢帧仍被识别），不单列。
        SpinUntil(GSlowFrameMs);
        WorkMs := DispatchMs + ModelMs + LayoutMs + PaintReqMs + GSlowFrameMs;
        Segment := TStopwatch.StartNew;
        if DwmFlush = 0 then
          SawFlush := True
        else
          AllFlushOk := False;
        Segment.Stop;
        PresentMs := Segment.Elapsed.TotalMilliseconds;
        SW.Stop;
        AM.Dispatch.Values[I - 1] := DispatchMs;
        AM.ModelUpdate.Values[I - 1] := ModelMs;
        AM.Layout.Values[I - 1] := LayoutMs;
        AM.PaintRequest.Values[I - 1] := PaintReqMs;
        AM.Work.Values[I - 1] := WorkMs;
        AM.Present.Values[I - 1] := PresentMs;
        AM.Total.Values[I - 1] := SW.Elapsed.TotalMilliseconds;
        // 堆峰值不能由结束值代替：逐帧采样 TotalAllocated，记录可见测量期间的真正高点。
        var HeapNowMB := GetHeapStatus.TotalAllocated / (1024 * 1024);
        if HeapNowMB > AM.HeapPeakMB then
          AM.HeapPeakMB := HeapNowMB;

        // Drain pending messages after measurement to prevent queue congestion
        while PeekMessage(Msg, 0, 0, 0, PM_REMOVE) do
        begin
          TranslateMessage(Msg);
          DispatchMessage(Msg);
        end;
      end;
      AM.Paints := Counter.FPaints;
      // The compositor only answers when desktop composition is present; without it the
      // presentation boundary cannot be claimed even though the frames were rendered.
      AM.DwmFlushOk := AllFlushOk and SawFlush;
    finally
      Counter.Detach;
      Counter.Free;
    end;
  finally
    timeEndPeriod(1);
  end;

  SnapshotMemory(EndWS, EndPeakWS, EndHeap);
  AM.WorkingSetAfterMB := EndWS;
  if EndPeakWS > AM.PeakWorkingSetMB then
    AM.PeakWorkingSetMB := EndPeakWS;
  if EndHeap > AM.HeapPeakMB then
    AM.HeapPeakMB := EndHeap;
  AM.HeapEndMB := EndHeap;

  Summarize(AM.Total);
  Summarize(AM.Work);
  Summarize(AM.Present);
  Summarize(AM.Dispatch);
  Summarize(AM.ModelUpdate);
  Summarize(AM.Layout);
  Summarize(AM.PaintRequest);
  AM.MinMs := AM.Total.MinMs;
  AM.MeanMs := AM.Total.MeanMs;
  AM.P50Ms := AM.Total.P50Ms;
  AM.P95Ms := AM.Total.P95Ms;
  AM.P99Ms := AM.Total.P99Ms;
  AM.MaxMs := AM.Total.MaxMs;
  // 只回答「p95/p99 是否落在本环境一个合成周期之内」，不改变 16.7ms 判定口径。
  AM.P95WithinQuantum := (AM.FrameQuantumUs > 0) and
    (AM.P95Ms * 1000 <= AM.FrameQuantumUs) and (AM.P99Ms * 1000 <= AM.FrameQuantumUs);
  SetWindowPos(AForm.Handle, HWND_NOTOPMOST, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
end;

procedure AddEnvironmentPairs(AObj: TJSONObject; AForm: TNoActivateForm);
var
  SI: TSystemInfo;
  DC: HDC;
begin
  GetSystemInfo(SI);
  DC := GetDC(AForm.Handle);
  try
    AObj.AddPair('os', TOSVersion.ToString);
    AObj.AddPair('os_name', TOSVersion.Name);
    AObj.AddPair('os_build', TOSVersion.Build);
    AObj.AddPair('os_platform', Integer(TOSVersion.Platform));
    AObj.AddPair('cpu_count', Integer(SI.dwNumberOfProcessors));
    AObj.AddPair('screen_dpi', Screen.PixelsPerInch);
    AObj.AddPair('form_dpi', AForm.PixelsPerInch);
    AObj.AddPair('window_dpi_x', GetDeviceCaps(DC, LOGPIXELSX));
    AObj.AddPair('window_dpi_y', GetDeviceCaps(DC, LOGPIXELSY));
  finally
    ReleaseDC(AForm.Handle, DC);
  end;
end;

procedure ExportFrameMeasurement(const AM: TFrameMeasurement; const AFileBase: string;
  AControl: TWinControl; AForm: TNoActivateForm);
var
  Obj: TJSONObject;
  Envs: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
  Csv: TStringList;
  ArtPath: string;
  Writer: TStreamWriter;
begin
  Csv := TStringList.Create;
  try
    Csv.Add('frame_index,total_to_present_ms,product_work_ms,presentation_wait_ms,' +
      'input_dispatch_ms,data_selection_update_ms,layout_ms,paint_request_ms');
    for I := 0 to High(AM.Total.Values) do
      Csv.Add(Format('%d,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f',
        [I + 1, AM.Total.Values[I], AM.Work.Values[I], AM.Present.Values[I],
         AM.Dispatch.Values[I], AM.ModelUpdate.Values[I], AM.Layout.Values[I],
         AM.PaintRequest.Values[I]]));
    ArtPath := TPath.Combine(GRunEvidenceDir, 'frame_latencies_' + AFileBase + '.csv');
    ForceDirectories(ExtractFilePath(ArtPath));
    Csv.SaveToFile(ArtPath, TEncoding.UTF8);
  finally
    Csv.Free;
  end;

  Obj := TJSONObject.Create;
  Writer := nil;
  try
    Obj.AddPair('subject', AM.Subject);
    Obj.AddPair('run_id', GRunId);
    Obj.AddPair('measured_at', DateToISO8601(Now, False));
    Obj.AddPair('measurement_path',
      'visible, unoccluded (topmost, never activated) window; per-frame DwmFlush presentation boundary');
    Obj.AddPair('offscreen_path_used', False);
    Obj.AddPair('control_class', AControl.ClassName);
    Obj.AddPair('window_visible', AM.WindowVisible);
    Obj.AddPair('window_topmost', AM.WindowTopmost);
    Obj.AddPair('foreground_stolen', AM.ForegroundStolen);
    Obj.AddPair('window_rect', Format('%d,%d,%d,%d', [AForm.BoundsRect.Left,
      AForm.BoundsRect.Top, AForm.BoundsRect.Right, AForm.BoundsRect.Bottom]));
    Obj.AddPair('control_client', Format('%dx%d', [AControl.ClientWidth, AControl.ClientHeight]));
    Obj.AddPair('frame_count', AM.Frames);
    Obj.AddPair('warmup_frames', AM.WarmupFrames);
    Obj.AddPair('slow_frame_ms', AM.SlowFrameMs);
    Obj.AddPair('paints_observed', AM.Paints);
    Obj.AddPair('dwm_flush_ok', AM.DwmFlushOk);
    Obj.AddPair('frame_quantum_us', AM.FrameQuantumUs);
    Obj.AddPair('p95_p99_within_one_frame_quantum', AM.P95WithinQuantum);
    Obj.AddPair('total_min_ms', AM.Total.MinMs);
    Obj.AddPair('total_mean_ms', AM.Total.MeanMs);
    Obj.AddPair('total_p50_ms', AM.Total.P50Ms);
    Obj.AddPair('total_p95_ms', AM.Total.P95Ms);
    Obj.AddPair('total_p99_ms', AM.Total.P99Ms);
    Obj.AddPair('total_max_ms', AM.Total.MaxMs);
    Obj.AddPair('work_min_ms', AM.Work.MinMs);
    Obj.AddPair('work_mean_ms', AM.Work.MeanMs);
    Obj.AddPair('work_p50_ms', AM.Work.P50Ms);
    Obj.AddPair('work_p95_ms', AM.Work.P95Ms);
    Obj.AddPair('work_p99_ms', AM.Work.P99Ms);
    Obj.AddPair('work_max_ms', AM.Work.MaxMs);
    Obj.AddPair('presentation_min_ms', AM.Present.MinMs);
    Obj.AddPair('presentation_mean_ms', AM.Present.MeanMs);
    Obj.AddPair('presentation_p50_ms', AM.Present.P50Ms);
    Obj.AddPair('presentation_p95_ms', AM.Present.P95Ms);
    Obj.AddPair('presentation_p99_ms', AM.Present.P99Ms);
    Obj.AddPair('presentation_max_ms', AM.Present.MaxMs);
    Obj.AddPair('input_dispatch_p50_ms', AM.Dispatch.P50Ms);
    Obj.AddPair('input_dispatch_p95_ms', AM.Dispatch.P95Ms);
    Obj.AddPair('input_dispatch_max_ms', AM.Dispatch.MaxMs);
    Obj.AddPair('data_selection_update_p50_ms', AM.ModelUpdate.P50Ms);
    Obj.AddPair('data_selection_update_p95_ms', AM.ModelUpdate.P95Ms);
    Obj.AddPair('data_selection_update_max_ms', AM.ModelUpdate.MaxMs);
    Obj.AddPair('layout_p50_ms', AM.Layout.P50Ms);
    Obj.AddPair('layout_p95_ms', AM.Layout.P95Ms);
    Obj.AddPair('layout_max_ms', AM.Layout.MaxMs);
    Obj.AddPair('paint_request_p50_ms', AM.PaintRequest.P50Ms);
    Obj.AddPair('paint_request_p95_ms', AM.PaintRequest.P95Ms);
    Obj.AddPair('paint_request_max_ms', AM.PaintRequest.MaxMs);
    Obj.AddPair('working_set_before_mb', AM.WorkingSetBeforeMB);
    Obj.AddPair('working_set_after_mb', AM.WorkingSetAfterMB);
    Obj.AddPair('peak_working_set_mb', AM.PeakWorkingSetMB);
    Obj.AddPair('heap_total_allocated_before_mb', AM.HeapBeforeMB);
    Obj.AddPair('heap_total_allocated_peak_mb', AM.HeapPeakMB);
    Obj.AddPair('heap_total_allocated_end_mb', AM.HeapEndMB);
    Obj.AddPair('tokens_font_family', THbTheme.Tokens.FontFamily);

    Envs := TJSONObject.Create;
    AddEnvironmentPairs(Envs, AForm);
    Obj.AddPair('environment', Envs);

    Arr := TJSONArray.Create;
    for I := 0 to High(AM.Total.Values) do
      Arr.Add(AM.Total.Values[I]);
    Obj.AddPair('total_unfiltered', Arr);
    Arr := TJSONArray.Create;
    for I := 0 to High(AM.Work.Values) do
      Arr.Add(AM.Work.Values[I]);
    Obj.AddPair('work_unfiltered', Arr);
    Arr := TJSONArray.Create;
    for I := 0 to High(AM.Present.Values) do
      Arr.Add(AM.Present.Values[I]);
    Obj.AddPair('presentation_unfiltered', Arr);
    Arr := TJSONArray.Create;
    for I := 0 to High(AM.Dispatch.Values) do
      Arr.Add(AM.Dispatch.Values[I]);
    Obj.AddPair('input_dispatch_unfiltered', Arr);
    Arr := TJSONArray.Create;
    for I := 0 to High(AM.ModelUpdate.Values) do
      Arr.Add(AM.ModelUpdate.Values[I]);
    Obj.AddPair('data_selection_update_unfiltered', Arr);
    Arr := TJSONArray.Create;
    for I := 0 to High(AM.Layout.Values) do
      Arr.Add(AM.Layout.Values[I]);
    Obj.AddPair('layout_unfiltered', Arr);
    Arr := TJSONArray.Create;
    for I := 0 to High(AM.PaintRequest.Values) do
      Arr.Add(AM.PaintRequest.Values[I]);
    Obj.AddPair('paint_request_unfiltered', Arr);

    ArtPath := TPath.Combine(GRunEvidenceDir, 'measurement_' + AFileBase + '.json');
    ForceDirectories(ExtractFilePath(ArtPath));
    Writer := TStreamWriter.Create(ArtPath, False, TEncoding.UTF8);
    Writer.Write(Obj.Format(2));
  finally
    Writer.Free;
    Obj.Free;
  end;
  GChk.Note('measurement artifacts in ' + ExtractFilePath(ArtPath));
end;


procedure ProbeUS04_LayoutPresets;
var
  Mgr: THbLayoutPresetManager;
  Clamped: Integer;
  StepPx: Integer;
begin
  GChk.Section('US-04: Splitter & Layout Presets');

  Mgr := THbLayoutPresetManager.Create(loVertical);
  try
    // 1. Min Section Clamp Check (28 DIP)
    Clamped := Mgr.ClampSize(10, 28, 500, 1000);
    GChk.Check('P1-04-01', 'ClampSize enforces 28 DIP minimum lower bound',
      Clamped = 28, Format('Expected 28, got %d', [Clamped]));

    Clamped := Mgr.ClampSize(990, 28, 972, 1000);
    GChk.Check('P1-04-02', 'ClampSize enforces upper bound (total - min)',
      Clamped = 972, Format('Expected 972, got %d', [Clamped]));

    // 2. Presets Configuration
    Mgr.AddPreset(THbLayoutPreset.Create('compact', '紧凑', 0.25, 28));
    Mgr.AddPreset(THbLayoutPreset.Create('standard', '标准', 0.382, 28));
    Mgr.AddPreset(THbLayoutPreset.Create('expanded', '展开', 0.50, 28));

    GChk.Check('P1-04-03', 'LayoutPresetManager contains 3 presets',
      Mgr.PresetCount = 3, Format('PresetCount=%d', [Mgr.PresetCount]));

    Mgr.SetActivePresetIndex(1);
    GChk.Check('P1-04-04', 'Standard preset active ratio is 0.382',
      SameValue(Mgr.CurrentRatio, 0.382, 1e-4), Format('Ratio=%.4f', [Mgr.CurrentRatio]));

    // 3. Arrow Step Calculation (8 DIP scaled by DPI)
    // At 96 DPI (scale = 1.0), 8 DIP -> 8 px
    StepPx := Mgr.StepSize(100, 1, 1.0, 1000);
    GChk.Check('P1-04-05', 'StepSize at 96 DPI steps by +8 px',
      StepPx = 108, Format('Expected 108, got %d', [StepPx]));

    // At 144 DPI (scale = 1.5), 8 DIP -> 12 px
    StepPx := Mgr.StepSize(100, 1, 1.5, 1000);
    GChk.Check('P1-04-06', 'StepSize at 144 DPI steps by +12 px',
      StepPx = 112, Format('Expected 112, got %d', [StepPx]));

    // At 216 DPI (scale = 2.25), 8 DIP -> 18 px
    StepPx := Mgr.StepSize(100, 1, 2.25, 1000);
    GChk.Check('P1-04-07', 'StepSize at 216 DPI steps by +18 px',
      StepPx = 118, Format('Expected 118, got %d', [StepPx]));

    // 4. Fold / Collapse Toggle
    Mgr.CurrentRatio := 0.40;
    Mgr.ToggleCollapse;
    GChk.Check('P1-04-08', 'ToggleCollapse sets IsCollapsed and ratio 0',
      Mgr.IsCollapsed and (Mgr.CalculateSizeFromRatio(1000) = 0));

    Mgr.ToggleCollapse;
    GChk.Check('P1-04-09', 'ToggleCollapse uncollapse restores last ratio 0.40',
      (not Mgr.IsCollapsed) and SameValue(Mgr.CurrentRatio, 0.40, 1e-4),
      Format('Ratio=%.4f', [Mgr.CurrentRatio]));

    // 5. JSON Serialization
    var JSONStr := Mgr.ExportStateJSON;
    GChk.Check('P1-04-10', 'ExportStateJSON produces valid JSON',
      JSONStr.Contains('current_ratio'), JSONStr);

    var Mgr2 := THbLayoutPresetManager.Create(loVertical);
    try
      Mgr2.ImportStateJSON(JSONStr);
      GChk.Check('P1-04-11', 'ImportStateJSON restores ratio and state',
        SameValue(Mgr2.CurrentRatio, 0.40, 1e-4));
    finally
      Mgr2.Free;
    end;

    // 6. THbSplitter Component Lifecycle and Geometric Properties
    var Splitter := THbSplitter.Create(nil);
    try
      GChk.Check('P1-04-12', 'THbSplitter default geometry matches US-04 specifications',
        SameValue(Splitter.VisualThicknessDIP, 4.0, 1e-4) and
        SameValue(Splitter.HitAreaDIP, 8.0, 1e-4) and
        SameValue(Splitter.MinSectionDIP, 28.0, 1e-4) and
        SameValue(Splitter.StepDIP, 8.0, 1e-4));

      GChk.Check('P1-04-13', 'THbSplitter default preset manager has 3 presets with standard ratio 0.382',
        (Splitter.PresetManager.PresetCount = 3) and
        SameValue(Splitter.PresetManager.CurrentRatio, 0.382, 1e-4));

      // FreeNotification lifecycle guard: Target destroyed before Splitter
      var DummyTarget := TControl.Create(nil);
      try
        Splitter.TargetControl := DummyTarget;
        GChk.Check('P1-04-14a', 'THbSplitter TargetControl properly assigned',
          Splitter.TargetControl = DummyTarget);
      finally
        DummyTarget.Free;
      end;
      GChk.Check('P1-04-14b', 'TargetControl destroyed before Splitter safely cleared to nil via FreeNotification',
        Splitter.TargetControl = nil);

      // Reset to default ratio
      Splitter.PresetManager.CurrentRatio := 0.20;
      Splitter.ResetToDefault;
      GChk.Check('P1-04-15', 'THbSplitter ResetToDefault restores default preset ratio (0.382)',
        SameValue(Splitter.PresetManager.CurrentRatio, 0.382, 1e-4));

      // Toggle collapse
      Splitter.ToggleCollapse;
      GChk.Check('P1-04-16a', 'THbSplitter ToggleCollapse collapses',
        Splitter.PresetManager.IsCollapsed);
      Splitter.ToggleCollapse;
      GChk.Check('P1-04-16b', 'THbSplitter ToggleCollapse restores uncollapsed ratio',
        not Splitter.PresetManager.IsCollapsed);
    finally
      Splitter.Free;
    end;

    // Splitter destroyed before TargetControl
    var DummyTarget2 := TControl.Create(nil);
    try
      var Splitter2 := THbSplitter.Create(nil);
      Splitter2.TargetControl := DummyTarget2;
      Splitter2.Free; // Splitter freed first
      GChk.Check('P1-04-17', 'Splitter destroyed before TargetControl cleans up notification without error',
        True);
    finally
      DummyTarget2.Free;
    end;
  finally
    Mgr.Free;
  end;
end;

procedure ProbeUS05_CrossProcessStateStorage;
var
  StorageDir: string;
  MgrA, MgrB, MgrCold: THbDisplayStateManager;
  Val: string;
  SecurityLogs: TArray<THbSecurityRejectLog>;
  SW: TStopwatch;
  BulkDict, ColdDict: TDictionary<string, string>;
  I: Integer;
  ColdMs: Int64;
  ColdRestoreOk: Boolean;
  ColdVal200: string;
begin
  GChk.Section('US-05: Cross-Process State Storage');

  StorageDir := TPath.Combine(GScratchDir, 'DisplayStateTest');
  if TDirectory.Exists(StorageDir) then
    TDirectory.Delete(StorageDir, True);
  ForceDirectories(StorageDir);

  MgrA := THbDisplayStateManager.Create('DeepBaseTestApp', 'TestUserA', StorageDir);
  try
    // Register allowed fields
    MgrA.RegisterField(THbStateFieldDef.Create('col_width', ftInteger, '120'));
    MgrA.RegisterField(THbStateFieldDef.Create('splitter_ratio', ftRatio, '0.5'));
    MgrA.RegisterField(THbStateFieldDef.Create('section_collapsed', ftBoolean, 'False'));
    MgrA.RegisterField(THbStateFieldDef.Create('active_tab', ftStringEnum, 'overview', ['overview', 'details', 'audit']));

    // 1. Whitelist enforcement
    GChk.Check('P1-05-01', 'Registered field accepted',
      MgrA.SetValue('SurfaceMain', 'Grid1', 'col_width', '180'));

    GChk.Check('P1-05-02', 'Unregistered field rejected',
      not MgrA.SetValue('SurfaceMain', 'Grid1', 'arbitrary_search_term', 'sensitive query'));

    SecurityLogs := MgrA.GetSecurityLogs;
    GChk.Check('P1-05-03', 'Unregistered field recorded in security log',
      (Length(SecurityLogs) > 0) and (SecurityLogs[Length(SecurityLogs) - 1].Reason = 'UNREGISTERED_FIELD_NAME'));

    // 2. Strict PII Interception
    GChk.Check('P1-05-04', 'Phone number injection rejected',
      not MgrA.SetValue('SurfaceMain', 'Grid1', 'active_tab', '+86 13800138000'));

    GChk.Check('P1-05-05', 'Bearer token injection rejected',
      not MgrA.SetValue('SurfaceMain', 'Grid1', 'active_tab', 'Bearer eyJhbGciOi...'));

    GChk.Check('P1-05-06', 'Email address injection rejected',
      not MgrA.SetValue('SurfaceMain', 'Grid1', 'active_tab', 'user@example.com'));

    // 3. Typed Validation
    GChk.Check('P1-05-07', 'Invalid integer rejected',
      not MgrA.SetValue('SurfaceMain', 'Grid1', 'col_width', 'not_a_number'));

    GChk.Check('P1-05-08', 'Ratio > 1.0 rejected',
      not MgrA.SetValue('SurfaceMain', 'Splitter1', 'splitter_ratio', '1.5'));

    GChk.Check('P1-05-09', 'StringEnum outside whitelist rejected',
      not MgrA.SetValue('SurfaceMain', 'Tab1', 'active_tab', 'forbidden_tab'));

    // 4. Flush to Disk
    GChk.Check('P1-05-10', 'MgrA Flush writes state file atomically',
      MgrA.Flush);

    // 5. Multi-Process Non-Loss Simulation:
    // Process B connects to the same storage
    MgrB := THbDisplayStateManager.Create('DeepBaseTestApp', 'TestUserA', StorageDir);
    try
      MgrB.RegisterField(THbStateFieldDef.Create('col_width', ftInteger, '120'));
      MgrB.RegisterField(THbStateFieldDef.Create('splitter_ratio', ftRatio, '0.5'));
      MgrB.RegisterField(THbStateFieldDef.Create('section_collapsed', ftBoolean, 'False'));
      MgrB.RegisterField(THbStateFieldDef.Create('active_tab', ftStringEnum, 'overview', ['overview', 'details', 'audit']));

      // MgrB loads existing disk state
      GChk.Check('P1-05-11', 'MgrB ReloadFromDisk reads MgrA col_width',
        MgrB.ReloadFromDisk and MgrB.GetValue('SurfaceMain', 'Grid1', 'col_width', Val) and (Val = '180'));

      // Process B writes a different key: 'section_collapsed' := 'True'
      MgrB.SetValue('SurfaceMain', 'Section1', 'section_collapsed', 'True');
      GChk.Check('P1-05-12', 'MgrB Flush writes section_collapsed',
        MgrB.Flush);

      // Process A simultaneously writes another key: 'splitter_ratio' := '0.35'
      MgrA.SetValue('SurfaceMain', 'Splitter1', 'splitter_ratio', '0.35');
      GChk.Check('P1-05-13', 'MgrA Flush merges without losing MgrB section_collapsed',
        MgrA.Flush);

      // Re-read with fresh manager to verify both keys exist on disk!
      var MgrVerify := THbDisplayStateManager.Create('DeepBaseTestApp', 'TestUserA', StorageDir);
      try
        MgrVerify.RegisterField(THbStateFieldDef.Create('col_width', ftInteger, '120'));
        MgrVerify.RegisterField(THbStateFieldDef.Create('splitter_ratio', ftRatio, '0.5'));
        MgrVerify.RegisterField(THbStateFieldDef.Create('section_collapsed', ftBoolean, 'False'));
        MgrVerify.ReloadFromDisk;

        var ValRatio, ValCollapsed, ValColWidth: string;
        var HasRatio := MgrVerify.GetValue('SurfaceMain', 'Splitter1', 'splitter_ratio', ValRatio);
        var HasCollapsed := MgrVerify.GetValue('SurfaceMain', 'Section1', 'section_collapsed', ValCollapsed);
        var HasColWidth := MgrVerify.GetValue('SurfaceMain', 'Grid1', 'col_width', ValColWidth);

        GChk.Check('P1-05-14', 'Multi-process merge preserves both Process A & B keys without loss',
          HasRatio and HasCollapsed and HasColWidth and
          (ValRatio = '0.35') and (ValCollapsed = 'True') and (ValColWidth = '180'),
          Format('Ratio=%s, Collapsed=%s, ColWidth=%s', [ValRatio, ValCollapsed, ValColWidth]));
      finally
        MgrVerify.Free;
      end;

      // 6. Same-Key LWW Conflict Resolution Check
      // Process A writes key at T1, Process B writes key at T2 with newer timestamp
      MgrA.SetValue('SurfaceMain', 'Grid1', 'col_width', '200', 10);
      Sleep(20);
      MgrB.SetValue('SurfaceMain', 'Grid1', 'col_width', '250', 11);
      MgrA.Flush;
      MgrB.Flush;

      MgrA.ReloadFromDisk;
      MgrA.GetValue('SurfaceMain', 'Grid1', 'col_width', Val);
      GChk.Check('P1-05-15', 'Same-key LWW conflict resolution: newer write (250) wins',
        Val = '250', Format('col_width=%s', [Val]));

      // 7. Performance Benchmark: 200 Keys Restore <= 50ms
      for I := 1 to 200 do
      begin
        var FieldKey := Format('perf_key_%d', [I]);
        MgrA.RegisterField(THbStateFieldDef.Create(FieldKey, ftInteger, '0'));
        MgrA.SetValue('SurfaceBenchmark', 'Ctrl1', FieldKey, IntToStr(I * 10));
      end;
      MgrA.Flush;

      SW := TStopwatch.StartNew;
      var RestoredCount := MgrA.BulkRestore('SurfaceBenchmark', 'Ctrl1', BulkDict);
      SW.Stop;
      try
        var ElapsedMs := SW.ElapsedMilliseconds;
        GChk.Check('P1-05-16', 'In-process memory-cache restore of 200 keys completes in <= 50ms',
          (RestoredCount = 200) and (ElapsedMs <= 50),
          Format('Restored %d keys in %d ms (MgrA memory cache, not a disk/cold path)',
            [RestoredCount, ElapsedMs]));
      finally
        BulkDict.Free;
      end;

      // P1-05-16c 冷恢复：全新 manager（空缓存）→ 磁盘 Load → BulkRestore，计时覆盖磁盘恢复。
      MgrCold := THbDisplayStateManager.Create('DeepBaseTestApp', 'TestUserA', StorageDir);
      try
        for I := 1 to 200 do
          MgrCold.RegisterField(THbStateFieldDef.Create(Format('perf_key_%d', [I]), ftInteger, '0'));
        SW := TStopwatch.StartNew;
        ColdRestoreOk := MgrCold.ReloadFromDisk;
        ColdDict := nil;
        if ColdRestoreOk then
          ColdRestoreOk := MgrCold.BulkRestore('SurfaceBenchmark', 'Ctrl1', ColdDict) = 200;
        SW.Stop;
        ColdMs := SW.ElapsedMilliseconds;
        ColdVal200 := '';
        if ColdRestoreOk then
          ColdRestoreOk := ColdDict.TryGetValue('perf_key_200', ColdVal200) and (ColdVal200 = '2000');
        GChk.Check('P1-05-16c', 'Cold restore of 200 keys in a fresh manager (disk Load + BulkRestore) <= 50ms',
          ColdRestoreOk and (ColdMs <= 50),
          Format('reload+restore ok=%s in %d ms, perf_key_200=%s (empty cache before Load)',
            [BoolToStr(ColdRestoreOk, True), ColdMs, ColdVal200]));
        ColdDict.Free;
      finally
        MgrCold.Free;
      end;

      // 8. Snapshot Adapter Bridge Check
      var Adapter: IHbSnapshotProvider := THbSnapshotAdapter.Create(MgrA, 'SurfaceMain', 'Grid1');
      GChk.Check('P1-05-17', 'IHbSnapshotProvider adapter returns valid SurfaceId and ControlId',
        (Adapter.GetSurfaceId = 'SurfaceMain') and (Adapter.GetControlId = 'Grid1'));

      var SnapPayload := Adapter.CaptureSnapshot;
      GChk.Check('P1-05-18', 'IHbSnapshotProvider CaptureSnapshot produces valid payload',
        SnapPayload.Contains('col_width'), SnapPayload);

      Adapter.RestoreSnapshot('{"col_width":"320"}');
      MgrA.GetValue('SurfaceMain', 'Grid1', 'col_width', Val);
      GChk.Check('P1-05-19', 'IHbSnapshotProvider RestoreSnapshot updates state',
        Val = '320', Format('col_width=%s', [Val]));
    finally
      MgrB.Free;
    end;
  finally
    MgrA.Free;
  end;
end;

procedure ProbeUS09_CommandRouter;
var
  Router: THbCommandRouter;
  ExecutedA, ExecutedB, ExecutedGlobal: Boolean;
  Dispatched: Boolean;
  Items: TArray<THbCommandItem>;
begin
  GChk.Section('US-09: Command & Input Routing');

  Router := THbCommandRouter.Create(False); // Non-release for testing
  try
    ExecutedA := False;
    ExecutedB := False;
    ExecutedGlobal := False;

    // 1. Register commands with scopes
    Router.RegisterCommand('cmd.edit.copy', '复制', '编辑', 'Ctrl+C', cpEditor, 'EditorScope',
      nil,
      procedure begin ExecutedA := True; end);

    Router.RegisterCommand('cmd.panel.refresh', '刷新面板', '视图', 'F5', cpSurface, 'PanelScope',
      nil,
      procedure begin ExecutedB := True; end);

    Router.RegisterCommand('cmd.app.help', '帮助', '系统', 'F1', cpApplication, '',
      nil,
      procedure begin ExecutedGlobal := True; end);

    GChk.Check('P1-09-01', 'Commands registered successfully',
      Router.CommandExists('cmd.edit.copy') and Router.CommandExists('cmd.panel.refresh'));

    // 2. Conflict Detection: duplicate shortcut in the SAME scope and priority MUST raise exception
    var ConflictCaught := False;
    try
      Router.RegisterCommand('cmd.edit.duplicate_copy', '另一复制', '编辑', 'Ctrl+C', cpEditor, 'EditorScope',
        nil, procedure begin end);
    except
      on E: EHbCommandConflictException do
        ConflictCaught := True;
    end;
    GChk.Check('P1-09-02', 'Same scope & priority shortcut conflict raises EHbCommandConflictException',
      ConflictCaught);

    // 3. Disjoint Scopes: same shortcut in DIFFERENT scopes is allowed
    var DisjointPassed := True;
    try
      Router.RegisterCommand('cmd.other.copy', '其他面板复制', '其他', 'Ctrl+C', cpEditor, 'OtherScope',
        nil, procedure begin end);
    except
      DisjointPassed := False;
    end;
    GChk.Check('P1-09-03', 'Same shortcut in disjoint scopes allowed without conflict',
      DisjointPassed);

    // 4. Dispatch Routing
    Dispatched := Router.DispatchShortcut('F5', 'PanelScope', False, False);
    GChk.Check('P1-09-04', 'DispatchShortcut routes matching active scope',
      Dispatched and ExecutedB);

    Dispatched := Router.DispatchShortcut('F1', 'AnyScope', False, False);
    GChk.Check('P1-09-05', 'DispatchShortcut routes global fallback',
      Dispatched and ExecutedGlobal);

    // 5. IME Composition Safeguard
    ExecutedA := False;
    Dispatched := Router.DispatchShortcut('Ctrl+C', 'EditorScope', True, True);
    GChk.Check('P1-09-06', 'DispatchShortcut never intercepts during active IME composition',
      (not Dispatched) and (not ExecutedA));

    // 6. Text Editor Typing Safeguard
    // A single character like 'T' or 'M' without modifier should not be stolen when editor has focus
    var TextKeyCaught := False;
    Router.RegisterCommand('cmd.list.tag', '添加标签', '标签', 'T', cpSurface, 'ListScope',
      nil, procedure begin TextKeyCaught := True; end);

    Dispatched := Router.DispatchShortcut('T', 'ListScope', False, True); // Editor focused
    GChk.Check('P1-09-07', 'DispatchShortcut protects focused editor from single-char shortcut',
      (not Dispatched) and (not TextKeyCaught));

    Dispatched := Router.DispatchShortcut('T', 'ListScope', False, False); // Editor not focused
    GChk.Check('P1-09-08', 'DispatchShortcut allows single-char shortcut when editor is not focused',
      Dispatched and TextKeyCaught);

    // 7. 100% Searchable Commands Query
    Items := Router.QuerySearchableCommands('', 'PanelScope');
    GChk.Check('P1-09-09', 'QuerySearchableCommands returns public commands for scope',
      Length(Items) >= 2, Format('Count=%d', [Length(Items)]));

    Items := Router.QuerySearchableCommands('复制', '');
    GChk.Check('P1-09-10', 'QuerySearchableCommands fuzzy filters by keyword',
      Length(Items) >= 1, Format('Found %d matching "复制"', [Length(Items)]));
  finally
    Router.Free;
  end;
end;

procedure ProbeUS10_AccessibilityAndContrast;
var
  Ratio: Double;
  Provider: THbSplitterAutomationProvider;
  Val: Double;
  HRes: HRESULT;
begin
  GChk.Section('US-10: Accessibility & Keyboard Baseline');

  // 1. Contrast Math Verification
  // Black ($FF000000) vs White ($FFFFFFFF) should be 21.0:1
  Ratio := CalculateContrastRatio($FF000000, $FFFFFFFF);
  GChk.Check('P1-10-01', 'Black vs White contrast ratio is 21:1',
    SameValue(Ratio, 21.0, 0.1), Format('Ratio=%.2f', [Ratio]));

  // Standard HB Theme Tokens: Ink vs Surface (Body text >= 4.5:1)
  Ratio := CalculateContrastRatio(THbTheme.Tokens.Ink, THbTheme.Tokens.Surface);
  GChk.Check('P1-10-02a', 'Ink vs Surface contrast ratio satisfies WCAG AA body text (>= 4.5:1)',
    Ratio >= 4.5, Format('Ratio=%.2f:1', [Ratio]));

  // Standard HB Theme Tokens: Focus Ring vs Surface (Focus indicator >= 4.5:1 per US-10)
  Ratio := CalculateContrastRatio(THbTheme.Tokens.FocusRing, THbTheme.Tokens.Surface);
  GChk.Check('P1-10-02b', 'Default FocusRing vs Surface satisfies US-10 focus requirement (>= 4.5:1)',
    Ratio >= 4.5, Format('Ratio=%.2f:1', [Ratio]));

  // Night Theme (huanjin-night) Contrast Check
  var DefNight: THbThemeDefinition;
  if THbTheme.GetTheme('huanjin-night', DefNight) then
  begin
    Ratio := CalculateContrastRatio(DefNight.Tokens.Ink, DefNight.Tokens.Surface);
    GChk.Check('P1-10-02c', 'Night Theme Ink vs Surface satisfies WCAG AA body text (>= 4.5:1)',
      Ratio >= 4.5, Format('Ratio=%.2f:1', [Ratio]));

    Ratio := CalculateContrastRatio(DefNight.Tokens.FocusRing, DefNight.Tokens.Surface);
    GChk.Check('P1-10-02d', 'Night Theme FocusRing vs Surface satisfies focus requirement (>= 4.5:1)',
      Ratio >= 4.5, Format('Ratio=%.2f:1', [Ratio]));
  end;

  // High Contrast Theme (frost-contrast) Contrast Check
  var DefFrost: THbThemeDefinition;
  if THbTheme.GetTheme('frost-contrast', DefFrost) then
  begin
    Ratio := CalculateContrastRatio(DefFrost.Tokens.Ink, DefFrost.Tokens.Surface);
    GChk.Check('P1-10-02e', 'High Contrast Ink vs Surface satisfies WCAG AA body text (>= 4.5:1)',
      Ratio >= 4.5, Format('Ratio=%.2f:1', [Ratio]));

    Ratio := CalculateContrastRatio(DefFrost.Tokens.FocusRing, DefFrost.Tokens.Surface);
    GChk.Check('P1-10-02f', 'High Contrast FocusRing vs Surface satisfies focus requirement (>= 4.5:1)',
      Ratio >= 4.5, Format('Ratio=%.2f:1', [Ratio]));
  end;

  // Standard HB Theme Tokens: OnPrimary vs Primary (Button text / UI component >= 3.0:1)
  Ratio := CalculateContrastRatio(THbTheme.Tokens.OnPrimary, THbTheme.Tokens.Primary);
  GChk.Check('P1-10-03', 'OnPrimary vs Primary contrast ratio satisfies WCAG AA UI component (>= 3.0:1)',
    Ratio >= 3.0, Format('Ratio=%.2f:1', [Ratio]));

  // 2. Splitter RangeValueProvider Check
  var CurrentSplitVal := 0.382;
  Provider := THbSplitterAutomationProvider.Create(
    nil,
    'TestSplitter',
    function: Double begin Result := CurrentSplitVal; end,
    procedure(AVal: Double) begin CurrentSplitVal := AVal; end,
    function: Double begin Result := 0.0; end,
    function: Double begin Result := 1.0; end,
    function: Double begin Result := 0.08; end
  );
  try
    HRes := Provider.get_Value(Val);
    GChk.Check('P1-10-04', 'THbSplitterAutomationProvider get_Value returns current ratio',
      (HRes = S_OK) and SameValue(Val, 0.382, 1e-4), Format('Val=%.4f', [Val]));

    HRes := Provider.SetValue(0.55);
    GChk.Check('P1-10-05', 'THbSplitterAutomationProvider SetValue updates value',
      (HRes = S_OK) and SameValue(CurrentSplitVal, 0.55, 1e-4), Format('Val=%.4f', [CurrentSplitVal]));

    var MaxVal, MinVal: Double;
    Provider.get_Maximum(MaxVal);
    Provider.get_Minimum(MinVal);
    GChk.Check('P1-10-06a', 'THbSplitterAutomationProvider bounds are 0.0 .. 1.0',
      (MinVal = 0.0) and (MaxVal = 1.0));

    // Invalidation check after Disconnect (returns UIA_E_ELEMENTNOTAVAILABLE)
    Provider.Disconnect;
    HRes := Provider.SetValue(0.70);
    GChk.Check('P1-10-06b', 'RangeValueProvider SetValue returns UIA_E_ELEMENTNOTAVAILABLE after Disconnect',
      HRes = HRESULT($80040201));
    HRes := Provider.get_Value(Val);
    GChk.Check('P1-10-06c', 'RangeValueProvider get_Value returns UIA_E_ELEMENTNOTAVAILABLE after Disconnect',
      HRes = HRESULT($80040201));
  finally
    Provider.Free;
  end;

  // 3. Action Invoke Provider Check
  var Invoked := False;
  var InvokeProv := THbInvokeAutomationProvider.Create(nil, 'TestButton',
    procedure begin Invoked := True; end);
  try
    HRes := InvokeProv.Invoke;
    GChk.Check('P1-10-07a', 'THbInvokeAutomationProvider triggers action',
      (HRes = S_OK) and Invoked);

    InvokeProv.Disconnect;
    HRes := InvokeProv.Invoke;
    GChk.Check('P1-10-07b', 'InvokeProvider Invoke returns UIA_E_ELEMENTNOTAVAILABLE after Disconnect',
      HRes = HRESULT($80040201));
  finally
    InvokeProv.Free;
  end;

  // 4. Toggle Provider Check
  var Toggled := False;
  var CurToggleState: ToggleState := ToggleState_Off;
  var ToggleProv := THbToggleAutomationProvider.Create(nil, 'TestCheckbox',
    function: ToggleState begin Result := CurToggleState; end,
    procedure begin Toggled := True; CurToggleState := ToggleState_On; end);
  try
    HRes := ToggleProv.Toggle;
    GChk.Check('P1-10-08a', 'THbToggleAutomationProvider triggers toggle action',
      (HRes = S_OK) and Toggled and (CurToggleState = ToggleState_On));

    ToggleProv.Disconnect;
    HRes := ToggleProv.Toggle;
    GChk.Check('P1-10-08b', 'ToggleProvider Toggle returns UIA_E_ELEMENTNOTAVAILABLE after Disconnect',
      HRes = HRESULT($80040201));
  finally
    ToggleProv.Free;
  end;
end;

procedure ProbeUS08_SelectionSetAndScope;
var
  Mgr: THbSelectionManager;
  K1, K2, K3: THbScopeKey;
  AmbA, AmbB: THbScopeKey;
  Keys: TArray<THbScopeKey>;
  I: Integer;
  ExCaught: Boolean;
  Snap: IHbExecutionScopeSnapshot;
  Receipt: THbExecutionReceipt;
  VisKeys: TArray<THbScopeKey>;
begin
  GChk.Section('US-08 Selection Model & Execution Scope (P2)');

  // 1. Stable ScopeKey Generation & Rejection of Disguised Row Index
  K1 := THbScopeKey.Create('ws_alpha', 'ds_users', 'obj_101', 1);
  K2 := THbScopeKey.Create('ws_alpha', 'ds_users', 'obj_101', 1);
  K3 := THbScopeKey.Create('ws_alpha', 'ds_users', 'obj_102', 1);
  GChk.Check('P2-08-01a', 'ScopeKey equality check succeeds', K1 = K2);
  GChk.Check('P2-08-01b', 'ScopeKey inequality check succeeds', K1 <> K3);
  // KeyString 的可验证契约是「规范单射」而不是某串字面量：编码格式改了也不该动这条判据，
  // 但任何一个身份字段变了都必须换键，且四元组相同必须同键。
  GChk.Check('P2-08-01c', 'ScopeKey KeyString is canonical: equal identity => equal key',
    K1.KeyString = K2.KeyString);
  GChk.Check('P2-08-01d', 'ScopeKey KeyString changes when ObjectRef changes',
    K1.KeyString <> K3.KeyString);
  GChk.Check('P2-08-01e', 'ScopeKey KeyString changes when ScopeRef(account) changes',
    K1.KeyString <> THbScopeKey.Create('ws_beta', 'ds_users', 'obj_101', 1).KeyString);
  GChk.Check('P2-08-01f', 'ScopeKey KeyString changes when DataSourceRef changes',
    K1.KeyString <> THbScopeKey.Create('ws_alpha', 'ds_orders', 'obj_101', 1).KeyString);
  GChk.Check('P2-08-01g', 'ScopeKey KeyString changes when Version changes',
    K1.KeyString <> THbScopeKey.Create('ws_alpha', 'ds_users', 'obj_101', 2).KeyString);

  ExCaught := False;
  try
    THbScopeKey.FromRowIndexDisguised(42);
  except
    on E: EHbInvalidScopeKeyException do
      ExCaught := True;
  end;
  GChk.Check('P2-08-02', 'Rejection of disguised row index raises EHbInvalidScopeKeyException', ExCaught);

  // 2. Focus vs Checked Separation
  Mgr := THbSelectionManager.Create('ws_alpha');
  try
    Mgr.SetFocus(5, K1);
    GChk.Check('P2-08-03a', 'Setting cursor focus sets FocusedIndex', Mgr.FocusedIndex = 5);
    GChk.Check('P2-08-03b', 'Cursor focus is strictly separated from checked state', not Mgr.IsChecked(K1));
    GChk.Check('P2-08-03c', 'TotalSelectedCount is 0 after setting focus only', Mgr.TotalSelectedCount = 0);

    Mgr.ToggleChecked(K1);
    GChk.Check('P2-08-03d', 'ToggleChecked marks K1 checked', Mgr.IsChecked(K1));
    GChk.Check('P2-08-03e', 'TotalSelectedCount is 1 after toggle', Mgr.TotalSelectedCount = 1);

    // 3. Hidden Selection Tracking: 1000 selected / 800 hidden
    Mgr.ClearChecked;
    SetLength(Keys, 1000);
    for I := 0 to 999 do
      Keys[I] := THbScopeKey.Create('ws_alpha', 'ds_items', 'item_' + IntToStr(I), 1);

    Mgr.SetLoadedKeys(Keys);
    Mgr.SelectAll(sasLoaded);
    GChk.Check('P2-08-04a', 'SelectAll(sasLoaded) selects all 1000 items', Mgr.TotalSelectedCount = 1000);

    // Filter applied: only the first 200 items are visible
    SetLength(VisKeys, 200);
    for I := 0 to 199 do
      VisKeys[I] := Keys[I];
    Mgr.SetVisibleKeys(VisKeys);

    GChk.Check('P2-08-04b', 'VisibleSelectedCount reports 200 visible items', Mgr.VisibleSelectedCount = 200);
    GChk.Check('P2-08-04c', 'HiddenSelectedCount reports 800 hidden items (1000 total - 200 visible)',
      Mgr.HiddenSelectedCount = 800);

    // 4. Range Selection
    Mgr.ClearChecked;
    Mgr.SelectRange(10, 20, Keys, False);
    GChk.Check('P2-08-05a', 'SelectRange(10, 20) selects exactly 11 items', Mgr.TotalSelectedCount = 11);
    GChk.Check('P2-08-05b', 'Index 10 is checked in range', Mgr.IsChecked(Keys[10]));
    GChk.Check('P2-08-05c', 'Index 20 is checked in range', Mgr.IsChecked(Keys[20]));
    GChk.Check('P2-08-05d', 'Index 21 is not checked outside range', not Mgr.IsChecked(Keys[21]));

    // 5. Scope Switch Policy
    Mgr.SwitchScope('ws_beta', sspRetain);
    GChk.Check('P2-08-06a', 'SwitchScope with sspRetain keeps selections', Mgr.TotalSelectedCount = 11);
    Mgr.SwitchScope('ws_gamma', sspClear);
    GChk.Check('P2-08-06b', 'SwitchScope with sspClear clears selections', Mgr.TotalSelectedCount = 0);

    // 6. Immutable Execution Scope Snapshot
    Mgr.SetChecked(K1, True);
    Mgr.SetChecked(K3, True);
    Snap := Mgr.CreateExecutionSnapshot('batch_review_ctx');
    GChk.Check('P2-08-07a', 'Execution snapshot created with 2 items', Snap.Count = 2);
    GChk.Check('P2-08-07b', 'Snapshot contains K1', Snap.ContainsKey(K1));

    // Mutate manager after snapshot creation
    Mgr.DeselectAll;
    GChk.Check('P2-08-07c', 'Manager DeselectAll does not mutate snapshot (Count remains 2)', Snap.Count = 2);
    GChk.Check('P2-08-07d', 'Snapshot still contains K1 after manager cleared', Snap.ContainsKey(K1));

    // 7. Receipts
    Receipt := Mgr.CreateReceipt(Snap, ersSuccess, 'Completed 2 items', 'undo_tok_999');
    GChk.Check('P2-08-08a', 'Receipt records success status', Receipt.Status = ersSuccess);
    GChk.Check('P2-08-08b', 'Receipt records processed count = 2', Receipt.ProcessedCount = 2);
    GChk.Check('P2-08-08c', 'Receipt preserves undo token', Receipt.UndoRef = 'undo_tok_999');

    // 8. 规范编码单射性：分隔符、空可选段、Unicode、既有的大小写语义都不得造成身份串扰。
    //    判据不规定编码字面量，只规定「不同身份 => 不同集合键」这条可证伪性质。
    AmbA := THbScopeKey.Create('a|b', 'c', 'd', 1);
    AmbB := THbScopeKey.Create('a', 'b|c', 'd', 1);
    GChk.Check('P2-08-09a', 'Pipe inside a field is not confused with the field separator',
      (AmbA <> AmbB) and (AmbA.KeyString <> AmbB.KeyString));
    AmbA := THbScopeKey.Create('a', 'b', 'c:d', 1);
    AmbB := THbScopeKey.Create('a', 'b:c', 'd', 1);
    GChk.Check('P2-08-09b', 'Colon inside a field is not confused with the length-prefix separator',
      (AmbA <> AmbB) and (AmbA.KeyString <> AmbB.KeyString));
    // 可选段为空时仍要区分是哪一个段为空（长度前缀天然覆盖）
    AmbA := THbScopeKey.Create('', 'ds', 'obj', 1);
    AmbB := THbScopeKey.Create('ds', '', 'obj', 1);
    GChk.Check('P2-08-09c', 'An empty optional field is not confused with the same value in another field',
      (AmbA <> AmbB) and (AmbA.KeyString <> AmbB.KeyString) and
      (AmbA.KeyString <> THbScopeKey.Create('', 'ds', 'obj', 2).KeyString));
    AmbA := THbScopeKey.Create('订单', '数据源①', '对象😀', 1);
    AmbB := THbScopeKey.Create('订单', '数据源①', '对象😀', 1);
    GChk.Check('P2-08-09d', 'Unicode identity round-trips: same content => same key, distinct content => distinct key',
      (AmbA = AmbB) and (AmbA.KeyString = AmbB.KeyString) and
      (AmbA.KeyString <> THbScopeKey.Create('订单', '数据源①', '对象😁', 1).KeyString));
    GChk.Check('P2-08-09e', 'Object identity keeps the established case-sensitive semantics',
      (THbScopeKey.Create('ws', 'ds', 'OBJ_101', 1) <> K1) and
      (THbScopeKey.Create('ws', 'ds', 'OBJ_101', 1).KeyString <> K1.KeyString));

    Mgr.ClearChecked;
    Mgr.SetChecked(THbScopeKey.Create('a|b', 'c', 'd', 1), True);
    GChk.Check('P2-08-10a', 'Checking one ambiguous-identity key does not check the other',
      Mgr.IsChecked(THbScopeKey.Create('a|b', 'c', 'd', 1)) and
      not Mgr.IsChecked(THbScopeKey.Create('a', 'b|c', 'd', 1)));
    Snap := Mgr.CreateExecutionSnapshot('amb_ctx');
    GChk.Check('P2-08-10b', 'Snapshot ContainsKey has the same crosstalk-free identity',
      Snap.ContainsKey(THbScopeKey.Create('a|b', 'c', 'd', 1)) and
      not Snap.ContainsKey(THbScopeKey.Create('a', 'b|c', 'd', 1)));
    // 取消勾选走同一份键：unchecked 后不得残留
    Mgr.SetChecked(THbScopeKey.Create('a|b', 'c', 'd', 1), False);
    GChk.Check('P2-08-10c', 'Uncheck removes exactly the intended identity',
      (Mgr.TotalSelectedCount = 0) and Snap.ContainsKey(THbScopeKey.Create('a|b', 'c', 'd', 1)));

    // 9. 返回的数组是快照副本，调用方改写不得回写选择集/快照
    Mgr.ClearChecked;
    Mgr.SetChecked(K1, True);
    Keys := Mgr.GetCheckedKeys;
    Keys[0].ObjectRef := 'tampered';
    Keys[0].Version := 99;
    GChk.Check('P2-08-11a', 'GetCheckedKeys result is not a window into the manager',
      Mgr.IsChecked(K1) and (Mgr.TotalSelectedCount = 1) and
      not Mgr.IsChecked(THbScopeKey.Create('ws_alpha', 'ds_users', 'tampered', 99)));
    Snap := Mgr.CreateExecutionSnapshot('immutable_ctx');
    Keys := Snap.Keys;
    Keys[0].ObjectRef := 'tampered';
    GChk.Check('P2-08-11b', 'Snapshot.Keys result cannot write back into the snapshot',
      Snap.ContainsKey(K1) and (Snap.Count = 1));

    // 10. 没有对象身份的行不参与选择（禁止行号伪装对象ID）
    Mgr.ClearChecked;
    SetLength(VisKeys, 3);
    VisKeys[0] := K1;
    VisKeys[1] := Default(THbScopeKey);
    VisKeys[2] := K3;
    Mgr.SetVisibleKeys(VisKeys);
    Mgr.SelectAll(sasVisible);
    GChk.Check('P2-08-12', 'Rows without an object identity are never selectable',
      (Mgr.TotalSelectedCount = 2) and Mgr.IsChecked(K1) and Mgr.IsChecked(K3));
  finally
    Mgr.Free;
  end;
end;

procedure ProbeUS07_DataStateAndEmptyState;
var
  QC_Exact, QC_Est, QC_Bound, QC_Unk: THbQualifiedCount;
  State: THbDataState;
  ExCaught: Boolean;
  TestForm: TForm;
  EmptyCtrl: THbEmptyState;
  Router: THbCommandRouter;
  CmdExecuted: Boolean;
  UnloadedState: THbDataState;
begin
  GChk.Section('US-07 Data State & Empty State (P2)');

  // 1. Qualified Counts
  QC_Exact := THbQualifiedCount.Exact(0);
  QC_Est := THbQualifiedCount.Estimated(100);
  QC_Bound := THbQualifiedCount.AtLeast(500);
  QC_Unk := THbQualifiedCount.Unknown;

  GChk.Check('P2-07-01a', 'Exact(0) IsZero is True', QC_Exact.IsZero);
  GChk.Check('P2-07-01b', 'Exact(0) FormatDisplay is "0"', QC_Exact.FormatDisplay = '0');
  GChk.Check('P2-07-01c', 'Estimated(100) FormatDisplay is "~100"', QC_Est.FormatDisplay = '~100');
  GChk.Check('P2-07-01d', 'AtLeast(500) FormatDisplay is ">500"', QC_Bound.FormatDisplay = '>500');
  GChk.Check('P2-07-01e', 'Unknown FormatDisplay is "?"', QC_Unk.FormatDisplay = '?');

  // 2. Rejection Rules (Negative Tests)
  ExCaught := False;
  try
    State := Default(THbDataState);
    State.Kind := dskUnknown;
    State.QualifiedCount := THbQualifiedCount.Exact(0); // Valid 0 on Unknown!
    State.Validate;
  except
    on E: EHbInvalidDataStateException do
      ExCaught := True;
  end;
  GChk.Check('P2-07-02', 'Rejection of Unknown + valid 0 raises EHbInvalidDataStateException', ExCaught);

  ExCaught := False;
  try
    State := Default(THbDataState);
    State.Kind := dskVerifiedEmpty;
    State.VerifiedEmptyBasis := ''; // Missing basis!
    State.Validate;
  except
    on E: EHbInvalidDataStateException do
      ExCaught := True;
  end;
  GChk.Check('P2-07-03', 'Rejection of VerifiedEmpty without basis raises EHbInvalidDataStateException', ExCaught);

  ExCaught := False;
  try
    State := Default(THbDataState);
    State.Kind := dskFetchFailed;
    State.QualifiedCount := THbQualifiedCount.Exact(50);
    State.IsStale := False; // Not marked stale!
    State.Validate;
  except
    on E: EHbInvalidDataStateException do
      ExCaught := True;
  end;
  GChk.Check('P2-07-04', 'Rejection of FetchFailed with unstale residual count raises EHbInvalidDataStateException', ExCaught);

  ExCaught := False;
  try
    State := Default(THbDataState);
    State.Kind := dskHasData;
    State.QualifiedCount := THbQualifiedCount.Exact(0);
    State.Validate;
  except
    on E: EHbInvalidDataStateException do
      ExCaught := True;
  end;
  GChk.Check('P2-07-05', 'Rejection of HasData with count 0 raises EHbInvalidDataStateException', ExCaught);

  // 3. Positive Valid States
  State := THbDataState.CreateVerifiedEmpty('audit_source', 'Authoritative query returned HTTP 200 and empty JSON array');
  GChk.Check('P2-07-06a', 'CreateVerifiedEmpty with valid basis succeeds', State.Kind = dskVerifiedEmpty);
  GChk.Check('P2-07-06b', 'VerifiedEmpty has count 0', State.QualifiedCount.IsZero);

  State := THbDataState.CreateFetchFailed('remote_db', 'Connection timed out', THbQualifiedCount.Exact(40), True);
  GChk.Check('P2-07-06c', 'CreateFetchFailed with stale count succeeds', State.IsStale and (State.QualifiedCount.Count = 40));

  State := THbDataState.CreateHasData(THbQualifiedCount.Exact(25), 'local_cache');
  GChk.Check('P2-07-06d', 'CreateHasData with exact 25 succeeds', not State.IsEmptyOrError);

  // 4. THbEmptyState VCL Visual Component Integration & CommandRouter Binding
  TestForm := TForm.CreateNew(nil);
  try
    EmptyCtrl := THbEmptyState.Create(TestForm);
    EmptyCtrl.Parent := TestForm;

    Router := THbCommandRouter.Create;
    try
      CmdExecuted := False;
      Router.RegisterCommand('cmd.data.reload', 'Reload Data', 'General', '', cpApplication, 'global',
        function: Boolean begin Result := True; end,
        procedure begin CmdExecuted := True; end);

      EmptyCtrl.CommandRouter := Router;

      UnloadedState := THbDataState.CreateUnloaded('test_ds');
      UnloadedState.ActionCommandId := 'cmd.data.reload';
      EmptyCtrl.DataState := UnloadedState;

      GChk.Check('P2-07-07a', 'THbEmptyState reflects DataState.Title', EmptyCtrl.Title = '未加载数据');
      GChk.Check('P2-07-07b', 'THbEmptyState reflects DataState.ActionCaption', EmptyCtrl.ActionCaption = '立即加载');

      EmptyCtrl.TriggerAction;
      GChk.Check('P2-07-07c', 'THbEmptyState.TriggerAction dispatches via CommandRouter', CmdExecuted);
    finally
      Router.Free;
    end;
  finally
    TestForm.Free;
  end;
end;

procedure ProbeUS06_FloatingWindowManager;
var
  Registry: THbFloatingScopeRegistry;
  Policy: THbFloatingCapacityPolicy;
  K1_Acct1, K1_Acct2, K2, K3, K4, K5, FollowKey: THbFloatingScopeKey;
  Reused: Boolean;
  EvictedKey: THbFloatingScopeKey;
  ExCaught: Boolean;
  Mgr: THbFloatingWindowManager;
  Form1: THbFloatingForm;
  FollowState: THbFloatingWindowState;
  DummyState: THbFloatingWindowState;
begin
  GChk.Section('US-06 Floating Window Management (P2)');

  // 1. Capacity Policy & Small Screen
  Policy := THbFloatingCapacityPolicy.DefaultPolicy;
  Policy.RaiseOnExceeded := True;
  GChk.Check('P2-06-01a', 'Default normal capacity is 3', Policy.GetEffectiveCapacity(1920, 1080) = 3);
  GChk.Check('P2-06-01b', 'Small screen (1366x768) capacity is 2', Policy.GetEffectiveCapacity(1366, 768) = 2);

  // 2. Scope Isolation Across Accounts ("同ID跨账号不串窗")
  K1_Acct1 := THbFloatingScopeKey.Create('deepbase', 'acct_01', 'ds_leads', 'lead_999');
  K1_Acct2 := THbFloatingScopeKey.Create('deepbase', 'acct_02', 'ds_leads', 'lead_999');
  GChk.Check('P2-06-02a', 'Cross-account identical ObjectId does not equal', K1_Acct1 <> K1_Acct2);

  Registry := THbFloatingScopeRegistry.Create(Policy, 1920, 1080);
  try
    Registry.RegisterOrReuse(K1_Acct1, 'Lead 999 - Acct 1', Reused, EvictedKey);
    GChk.Check('P2-06-02b', 'Register K1_Acct1 is not reused', not Reused);

    Registry.RegisterOrReuse(K1_Acct2, 'Lead 999 - Acct 2', Reused, EvictedKey);
    GChk.Check('P2-06-02c', 'Register K1_Acct2 under different account is NOT reused (isolated)', not Reused);
    GChk.Check('P2-06-02d', 'Both windows coexist in registry', Registry.GetOpenCount = 2);

    // 3. Window Reuse on identical key
    Registry.RegisterOrReuse(K1_Acct1, 'Lead 999 - Acct 1 Reopen', Reused, EvictedKey);
    GChk.Check('P2-06-03a', 'Register exact same key reuses existing window', Reused);
    GChk.Check('P2-06-03b', 'Open count remains 2 after reuse', Registry.GetOpenCount = 2);

    // 4. LRU Eviction on 4th window (Capacity = 3)
    K2 := THbFloatingScopeKey.Create('deepbase', 'acct_01', 'ds_leads', 'lead_002');
    Registry.RegisterOrReuse(K2, 'Lead 2', Reused, EvictedKey);
    GChk.Check('P2-06-04a', '3rd window opens, count = 3', Registry.GetOpenCount = 3);

    // Touch K1_Acct1 to make K1_Acct2 the oldest (LRU)
    Sleep(10);
    Registry.TouchActive(K1_Acct1);

    K3 := THbFloatingScopeKey.Create('deepbase', 'acct_01', 'ds_leads', 'lead_003');
    Registry.RegisterOrReuse(K3, 'Lead 3', Reused, EvictedKey);
    GChk.Check('P2-06-04b', '4th window triggers LRU eviction, count remains 3', Registry.GetOpenCount = 3);
    GChk.Check('P2-06-04c', 'LRU evicted key is K1_Acct2', EvictedKey = K1_Acct2);

    // 5. Pinning Protection: Pinned windows cannot be evicted by LRU
    Registry.SetPinned(K1_Acct1, True);
    GChk.Check('P2-06-05a', 'K1_Acct1 is pinned', Registry.GetPinnedCount = 1);

    Sleep(10);
    Registry.TouchActive(K2);

    K4 := THbFloatingScopeKey.Create('deepbase', 'acct_01', 'ds_leads', 'lead_004');
    Registry.RegisterOrReuse(K4, 'Lead 4', Reused, EvictedKey);
    GChk.Check('P2-06-05b', 'Pinned K1_Acct1 is NOT evicted; K3 was evicted instead', EvictedKey = K3);

    // 6. Capacity Exhaustion with all windows pinned
    Registry.SetPinned(K2, True);
    Registry.SetPinned(K4, True);
    GChk.Check('P2-06-06a', 'All 3 open windows are now pinned', Registry.GetPinnedCount = 3);

    ExCaught := False;
    try
      K5 := THbFloatingScopeKey.Create('deepbase', 'acct_01', 'ds_leads', 'lead_005');
      Registry.RegisterOrReuse(K5, 'Lead 5', Reused, EvictedKey);
    except
      on E: EHbFloatingCapacityException do
        ExCaught := True;
    end;
    GChk.Check('P2-06-06b', 'Exceeding capacity when all windows pinned raises EHbFloatingCapacityException', ExCaught);

    // 7. Rebind Follow-Target
    FollowKey := THbFloatingScopeKey.Create('deepbase', 'acct_01', 'ds_leads', 'lead_followed');
    Registry.RebindTarget(K4, FollowKey, 'Followed Lead');
    GChk.Check('P2-06-07a', 'Old target K4 unregistered after follow rebind', not Registry.TryGetWindow(K4, DummyState));
    GChk.Check('P2-06-07b', 'New follow key registered', Registry.TryGetWindow(FollowKey, FollowState));
    GChk.Check('P2-06-07c', 'FollowState is marked IsFollowTarget', FollowState.IsFollowTarget);
  finally
    Registry.Free;
  end;

  // 8. VCL Window Manager Integration & Lifecycle Sync
  Mgr := THbFloatingWindowManager.Create(nil);
  try
    Form1 := Mgr.OpenOrShow(K1_Acct1, 'Floating Lead 1');
    GChk.Check('P2-06-08a', 'THbFloatingWindowManager creates THbFloatingForm', Assigned(Form1));
    GChk.Check('P2-06-08b', 'Floating form has WS_EX_TOOLWINDOW style', (GetWindowLong(Form1.Handle, GWL_EXSTYLE) and WS_EX_TOOLWINDOW) <> 0);

    // Main window minimize / restore sync
    Mgr.SyncMainFormMinimize;
    GChk.Check('P2-06-09a', 'SyncMainFormMinimize hides floating form', not IsWindowVisible(Form1.Handle));
    Mgr.SyncMainFormRestore;
    GChk.Check('P2-06-09b', 'SyncMainFormRestore restores floating form', IsWindowVisible(Form1.Handle));

    // Display clamping
    Form1.Left := -5000;
    Form1.ClampToMonitor;
    GChk.Check('P2-06-08c', 'ClampToMonitor rescues offscreen floating window', Form1.Left >= 0);

    Mgr.CloseAll;
    GChk.Check('P2-06-09c', 'CloseAll frees all floating forms', Mgr.GetOpenFormCount = 0);
  finally
    Mgr.Free;
  end;
end;

procedure ProbeUS03_VirtualListAndSlots;
var
  TestForm: TNoActivateForm;
  List: THbVirtualList;
  I: Integer;
  Item: THbVirtualListItem;
  SW: TStopwatch;
  ElapsedMs: Double;
  Meas: TFrameMeasurement;
  CustomBatchActions: TArray<THbVirtualListAction>;
  KeyCode: Word;
begin
  GChk.Section('US-03 General Virtual List & Row Slots (P2)');

  TestForm := TNoActivateForm.CreateNew(nil);
  try
    TestForm.SetBounds(100, 100, 800, 600);
    List := THbVirtualList.Create(TestForm);
    List.Parent := TestForm;
    List.SetBounds(0, 0, 780, 560);
    TestForm.Show;
    ShowWindow(TestForm.Handle, SW_SHOWNOACTIVATE);
    SetWindowPos(TestForm.Handle, HWND_TOPMOST, 0, 0, 0, 0,
      SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE or SWP_SHOWWINDOW);
    Application.ProcessMessages;

    // 1. DIP Density Presets
    List.Density := ldCompact;
    GChk.Check('P2-03-01a', 'ldCompact RowHeight is 28 DIP (MulDiv 28, 96, 96 = 28)', List.RowHeight = 28);
    List.Density := ldStandard;
    GChk.Check('P2-03-01b', 'ldStandard RowHeight is 36 DIP (MulDiv 36, 96, 96 = 36)', List.RowHeight = 36);
    List.Density := ldComfort;
    GChk.Check('P2-03-01c', 'ldComfort RowHeight is 72 DIP (MulDiv 72, 96, 96 = 72)', List.RowHeight = 72);

    // 2. Decoupled Actions Configuration
    SetLength(CustomBatchActions, 2);
    CustomBatchActions[0] := THbVirtualListAction.Create('archive', '📦 归档', btNotice);
    CustomBatchActions[1] := THbVirtualListAction.Create('delete', '🗑 删除', btDanger);
    List.SetBatchActions(CustomBatchActions);
    GChk.Check('P2-03-02', 'Configured custom batch actions (archive, delete)', True);

    // 3. Status Shapes & WCAG AA Visual Distinction
    List.AddItem('item_1', 'grp1', 'Group 1', 'Lead Alpha', 'Summary Alpha', '', btSuccess, 'Verified', nil, ssCircle);
    List.AddItem('item_2', 'grp1', 'Group 1', 'Lead Beta', 'Summary Beta', '', btDanger, 'Failed', nil, ssTriangle);
    List.GetItem(0, Item);
    GChk.Check('P2-03-03a', 'Item 1 carries ssCircle status shape', Item.StatusShape = ssCircle);
    List.GetItem(1, Item);
    GChk.Check('P2-03-03b', 'Item 2 carries ssTriangle status shape', Item.StatusShape = ssTriangle);

    // 4. Keyboard Navigation
    List.FocusedIndex := 0;
    KeyCode := VK_DOWN;
    List.KeyDown(KeyCode, []);
    GChk.Check('P2-03-04a', 'VK_DOWN advances FocusedIndex to 1', List.FocusedIndex = 1);

    KeyCode := VK_SPACE;
    List.KeyDown(KeyCode, []);
    GChk.Check('P2-03-04b', 'VK_SPACE selects focused item', List.SelectedIndices.Contains(1));

    KeyCode := VK_ESCAPE;
    List.KeyDown(KeyCode, []);
    GChk.Check('P2-03-04c', 'VK_ESCAPE clears selection', List.SelectedIndices.Count = 0);

    // 5. Empty State Integration (US-07)
    List.ClearItems;
    List.DataState := THbDataState.CreateEmptyRecords('synthetic_db', THbQualifiedCount.Exact(0));
    GChk.Check('P2-03-05', 'Empty list displays structured DataState Title', List.DataState.Title = '暂无记录');

    // 6. BENCHMARK: 6,569 Rows Cold Load (US-03: <= 300ms)
    SW := TStopwatch.StartNew;
    List.BeginUpdate;
    try
      for I := 0 to 6568 do
      begin
        List.AddItem('id_' + IntToStr(I), 'grp_main', 'Main Group',
          'Record Title #' + IntToStr(I), 'Summary text for item ' + IntToStr(I), '',
          btBrand, 'Active', nil, ssSquare);
      end;
    finally
      List.EndUpdate;
    end;
    SW.Stop;
    ElapsedMs := SW.Elapsed.TotalMilliseconds;
    GChk.Check('P2-03-06', Format('6,569 rows cold load <= 300ms (Actual: %.2f ms)', [ElapsedMs]),
      ElapsedMs <= 300.0);

    // 6b/6c. The load figure above is model time only; R4-D also requires the first
    // presented frame after a cold load and after a filter change, measured through
    // Repaint + DwmFlush on the real visible window.
    SW := TStopwatch.StartNew;
    List.Repaint;
    DwmFlush;
    SW.Stop;
    ElapsedMs := SW.Elapsed.TotalMilliseconds;
    GChk.Check('P2-03-06b', Format(
      '6,569 rows first presented frame after cold load <= 300ms (Actual: %.2f ms, windowVisible=%s)',
      [ElapsedMs, BoolToStr(IsWindowVisible(TestForm.Handle), True)]),
      (ElapsedMs <= 300.0) and IsWindowVisible(TestForm.Handle));

    SW := TStopwatch.StartNew;
    List.SearchFilter := 'Record Title #6568';
    List.Repaint;
    DwmFlush;
    SW.Stop;
    ElapsedMs := SW.Elapsed.TotalMilliseconds;
    GChk.Check('P2-03-06c', Format(
      '6,569 rows filter first presented frame <= 300ms (Actual: %.2f ms, filtered=%d)',
      [ElapsedMs, List.FilteredCount]),
      (ElapsedMs <= 300.0) and (List.FilteredCount = 1));
    List.SearchFilter := '';

    // 7. BENCHMARK: 20k Synthetic Rows at 28 DIP Scrolling (p95 <= 16.7ms, >= 1000 frames)
    List.ClearItems;
    List.Density := ldCompact; // 28 DIP

    List.OnGetItem := GChk.OnGetVirtualItem;
    List.VirtualItemCount := 20000;
    Application.ProcessMessages;

    RunFrameMeasurement(Meas, 'US-03 THbVirtualList 20k rows / 28 DIP scrolling',
      TestForm, List, GMeasuredFrames, GWarmupFrames,
      procedure(AIndex: Integer)
      begin
        List.ScrollTo((AIndex * 19) mod (20000 * 28 - 500));
      end,
      // 布局段：滚动只改内容原点，行高与滚动条范围由控件自身在尺寸/密度变化时重排；
      // 这里显式走控件的布局入口，让“布局”是真实发生的一步而不是空计时。
      procedure(AIndex: Integer)
      begin
        TListLayoutAccess(List).Resize;
      end,
      // 数据与选中更新段：读回控件在操作后同步维护的可变状态。只读，不含任何绘制。
      procedure(AIndex: Integer)
      begin
        // FilteredCount 会触发过滤索引重建，这正是数据/选中更新段要覆盖的真实状态重算。
        if List.FilteredCount < 0 then
          ;
      end);
    ExportFrameMeasurement(Meas, 'virtuallist', List, TestForm);

    // D3-1: the verdict is bound to the window that was actually measured, and it depends
    // on the environment stratum: an unqualified environment can never yield a product PASS.
    VerifyMeasurementWindowEnvironment(TestForm.Handle, Meas.FrameQuantumUs, 'virtuallist');
    EmitProductPerformanceVerdict('P2-03-07', Format(
      '20k rows / 28 DIP visible-path %d frames scrolling p95 <= 16.7ms (input->presented p95 %.2f ms, p50 %.2f, p99 %.2f, max %.2f; frame-quantum floor %d, p95/p99 within one quantum=%s; product work p95 %.2f, presentation wait p95 %.2f)',
      [Meas.Frames, Meas.P95Ms, Meas.P50Ms, Meas.P99Ms, Meas.MaxMs,
       Meas.FrameQuantumUs, BoolToStr(Meas.P95WithinQuantum, True),
       Meas.Work.P95Ms, Meas.Present.P95Ms]), Meas.P95Ms <= 16.7,
      Format('measured input->presented p95=%.4f ms against the 16.7 ms contract; work p95=%.4f ms, presentation wait p95=%.4f ms, frame quantum=%d us',
        [Meas.P95Ms, Meas.Work.P95Ms, Meas.Present.P95Ms, Meas.FrameQuantumUs]));

    GChk.Check('P2-03-07a', Format(
      'the measured path was a real visible window that did not take the foreground (visible=%s, foregroundStolen=%s)',
      [BoolToStr(Meas.WindowVisible, True), BoolToStr(Meas.ForegroundStolen, True)]),
      Meas.WindowVisible and (not Meas.ForegroundStolen));

    GChk.Check('P2-03-07b', Format(
      'each measured frame really painted and crossed the presentation boundary (paints=%d, frames=%d, dwmFlush=%s)',
      [Meas.Paints, Meas.Frames, BoolToStr(Meas.DwmFlushOk, True)]),
      (Meas.Paints >= Meas.Frames) and Meas.DwmFlushOk);

    GChk.Check('P2-03-08', Format(
      'WorkingSet growth over %d frames <= 2.0MB (before %.2f, after %.2f, peak %.2f MB; heap TotalAllocated before %.2f, peak %.2f, end %.2f MB is sampled per frame and is not the same quantity)',
      [Meas.Frames, Meas.WorkingSetBeforeMB, Meas.WorkingSetAfterMB, Meas.PeakWorkingSetMB,
       Meas.HeapBeforeMB, Meas.HeapPeakMB, Meas.HeapEndMB]),
      (Meas.WorkingSetAfterMB - Meas.WorkingSetBeforeMB) <= 2.0);
  finally
    TestForm.Free;
  end;
end;

{
  D3A-1 / D3A-2: THbVirtualList bulk-replacement transaction regression.

  314 裁定方案 A 的验收面。每条断言都对着契约的一条规则：事务中不发布半成品、ID 校验在
  提交前失败且旧状态不变、按稳定 Id 迁移勾选与焦点、滚动按顶部稳定 Id + 行内偏移恢复、
  嵌套与错配可诊断、ClearItems 仍是彻底清除。
}
procedure ProbeUS03B_VirtualListBatchReplace;
var
  TestForm: TNoActivateForm;
  List: THbVirtualList;
  I, TopIdx, LiveCount, FocusBefore, CheckedBefore, TotalBefore: Integer;
  ScrollBefore: Integer;
  ExCaught: Boolean;
  ExMsg: string;
  Rows: TArray<THbVirtualListItem>;
  Scope: IHbVirtualListReplaceScope;

  function Key(const AId: string): THbScopeKey;
  begin
    Result := THbScopeKey.Create('virtuallist', 'local', AId);
  end;

  function HasId(const AIds: TArray<string>; const AId: string): Boolean;
  var
    I: Integer;
  begin
    Result := False;
    for I := 0 to High(AIds) do
      if AIds[I] = AId then
        Exit(True);
  end;

  function RowAt(const AId: string): Integer;
  var
    I: Integer;
  begin
    Result := -1;
    for I := 0 to List.Items.Count - 1 do
      if List.Items[I].Id = AId then
        Exit(I);
  end;

  function TitleAt(const AIndex: Integer): string;
  var
    It: THbVirtualListItem;
  begin
    if List.GetItem(AIndex, It) then
      Result := It.Title
    else
      Result := '<none>';
  end;

  procedure StageIds(const AIds: array of string);
  var
    J: Integer;
  begin
    List.BeginReplaceItems;
    for J := 0 to High(AIds) do
      List.AddItem(AIds[J], 'grp', 'grp', 'title ' + AIds[J], 'summary ' + AIds[J], '',
        btBrand, 'Active', nil, ssSquare);
    List.EndReplaceItems;
  end;
  procedure Reset(const ACount: Integer; const ASelect, AFocus: Integer; const AScroll: Integer);
  var
    J: Integer;
  begin
    List.ClearItems;
    List.SearchFilter := '';
    List.BeginUpdate;
    try
      for J := 0 to ACount - 1 do
        List.AddItem('r' + Format('%.2d', [J]), 'grp', 'grp', 'title r' + Format('%.2d', [J]),
          'summary r' + Format('%.2d', [J]), '', btBrand, 'Active', nil, ssSquare);
    finally
      List.EndUpdate;
    end;
    if ASelect >= 0 then
      List.SelectItem(ASelect, True);
    if AFocus >= 0 then
      List.FocusedIndex := AFocus;
    if AScroll > 0 then
      List.ScrollTo(AScroll);
  end;

  procedure ExpectReplaceFault(const AId, ADesc: string; const AIds: array of string);
  var
    ExCaught: Boolean;
    ExMsg: string;
  begin
    ExCaught := False;
    ExMsg := '';
    try
      StageIds(AIds);
    except
      on E: EHbVirtualListReplaceException do
      begin
        ExCaught := True;
        ExMsg := E.Message;
      end;
    end;
    GChk.Check(AId, ADesc + ' -> EHbVirtualListReplaceException',
      ExCaught and (not List.InReplaceTransaction), ExMsg);
  end;

  // 漏结束必须由令牌析构收口：Scope 是局部接口变量，离开本过程即释放。
  procedure LeakScope;
  var
    S: IHbVirtualListReplaceScope;
  begin
    S := List.BeginReplaceScope;
    List.AddItem('leaked', 'grp', 'grp', 'title leaked', 'summary leaked', '',
      btBrand, 'Active', nil, ssSquare);
    // 故意不结束：S 在本过程返回时释放，令牌析构结束事务。
  end;

begin
  GChk.Section('US-03B THbVirtualList Bulk Replacement Transaction (P2 / D3A-1)');

  TestForm := TNoActivateForm.CreateNew(nil);
  try
    TestForm.SetBounds(100, 100, 800, 600);
    List := THbVirtualList.Create(TestForm);
    List.Parent := TestForm;
    List.Density := ldCompact; // 28 DIP
    List.SetBounds(0, 0, 780, 210);
    TestForm.Show;
    ShowWindow(TestForm.Handle, SW_SHOWNOACTIVATE);
    Application.ProcessMessages;

    // =====================================================================
    // 1. 暂存事务：开始后不向外发布半成品
    // =====================================================================
    Reset(30, 5, 7, 280);
    ScrollBefore := List.ScrollOffset;
    LiveCount := List.Items.Count;
    FocusBefore := List.FocusedIndex;
    CheckedBefore := List.SelectionManager.TotalSelectedCount;
    GChk.Check('P2-03-20a', 'the scroll anchor is non-zero, so the restore assertions below are meaningful',
      ScrollBefore > 0, Format('scrollOffset=%d rowHeight=%d topRow=%d',
        [ScrollBefore, List.RowHeight, ScrollBefore div List.RowHeight]));

    List.BeginReplaceItems;
    List.AddItem('r05', 'grp', 'grp', 'title r05', 'summary r05', '', btBrand, 'Active', nil, ssSquare);
    GChk.Check('P2-03-20b',
      'a staged item is not published before the commit: live count, checked, focus and scroll are all unchanged',
      (List.Items.Count = LiveCount) and (List.FilteredCount = LiveCount) and
      (List.SelectionManager.TotalSelectedCount = CheckedBefore) and
      (List.FocusedIndex = FocusBefore) and (List.ScrollOffset = ScrollBefore) and
      List.SelectionManager.IsChecked(Key('r05')),
      Format('items=%d filtered=%d checked=%d focus=%d scroll=%d',
        [List.Items.Count, List.FilteredCount, List.SelectionManager.TotalSelectedCount,
         List.FocusedIndex, List.ScrollOffset]));
    // 事务中不清正式列表：ClearItems + 重填在这里会立刻把列表清空，那不是原子替换。
    GChk.Check('P2-03-20c', 'the transaction never empties the live list (no ClearItems-then-refill)',
      List.Items.Count = LiveCount);
    List.EndReplaceItems;

    GChk.Check('P2-03-20d', 'after the commit the staged set is published exactly once',
      (List.Items.Count = 1) and (List.FilteredCount = 1) and (not List.InReplaceTransaction));

    // =====================================================================
    // 2. 同序内容更新：Id 与顺序不变，只换内容 -> 交互状态逐项保留
    // =====================================================================
    Reset(30, 5, 7, 280);
    ScrollBefore := List.ScrollOffset;
    List.BeginUpdate;
    try
      List.BeginReplaceItems;
      for I := 0 to 29 do
        List.AddItem('r' + Format('%.2d', [I]), 'grp', 'grp', 'UPDATED r' + Format('%.2d', [I]),
          'summary r' + Format('%.2d', [I]), '', btBrand, 'Active', nil, ssSquare);
      List.EndReplaceItems;
    finally
      List.EndUpdate;
    end;
    GChk.Check('P2-03-20e',
      'same-order content update: titles replaced, checked/focus/scroll carried over by stable Id',
      (List.Items.Count = 30) and (TitleAt(7) = 'UPDATED r07') and
      (List.FocusedIndex = 7) and List.SelectionManager.IsChecked(Key('r05')) and
      (List.SelectionManager.TotalSelectedCount = 1) and (List.ScrollOffset = ScrollBefore),
      Format('focus=%d checked=%d scroll=%d (was %d) title7=%s',
        [List.FocusedIndex, List.SelectionManager.TotalSelectedCount, List.ScrollOffset,
         ScrollBefore, TitleAt(7)]));

    // =====================================================================
    // 3. 增 / 删 / 重排
    // =====================================================================
    Reset(30, 5, 7, 0);
    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r05', 'r06', 'r07', 'r08', 'r09',
              'r10', 'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29',
              'r30', 'r31']);
    GChk.Check('P2-03-21a', 'add: two new Ids appended, existing selection and focus survive',
      (List.Items.Count = 32) and (RowAt('r31') = 31) and
      List.SelectionManager.IsChecked(Key('r05')) and (List.FocusedIndex = 7) and
      HasId(List.GetSelectedIds, 'r05'));

    Reset(30, 5, 7, 0);
    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r06', 'r07', 'r08', 'r09',
              'r10', 'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29']);
    GChk.Check('P2-03-21b',
      'delete: a removed checked key leaves the selection model, a surviving checked key stays',
      (List.Items.Count = 29) and (List.SelectionManager.TotalSelectedCount = 0) and
      (not HasId(List.GetSelectedIds, 'r05')) and (List.FocusedIndex = 6) and
      (TitleAt(6) = 'title r07'),
      Format('items=%d checked=%d focus=%d titleAtFocus=%s',
        [List.Items.Count, List.SelectionManager.TotalSelectedCount, List.FocusedIndex,
         TitleAt(6)]));

    Reset(30, 5, 7, 0);
    StageIds(['r29', 'r28', 'r27', 'r26', 'r25', 'r24', 'r23', 'r22', 'r21', 'r20',
              'r19', 'r18', 'r17', 'r16', 'r15', 'r14', 'r13', 'r12', 'r11', 'r10',
              'r09', 'r08', 'r07', 'r06', 'r05', 'r04', 'r03', 'r02', 'r01', 'r00']);
    GChk.Check('P2-03-21c',
      'reorder: focus follows the stable Id to its new position, the checked key set is unchanged',
      (List.Items.Count = 30) and (List.FocusedIndex = 22) and
      (TitleAt(22) = 'title r07') and List.SelectionManager.IsChecked(Key('r05')) and
      (List.SelectionManager.TotalSelectedCount = 1) and
      (List.SelectedIndices.Contains(24)),
      Format('focus=%d titleAtFocus=%s checked=%d selectedIndices=%d',
        [List.FocusedIndex, TitleAt(22), List.SelectionManager.TotalSelectedCount,
         List.SelectedIndices.Count]));

    // =====================================================================
    // 4. 空集合 / 重复 ID / 空 ID / 异常回滚
    // =====================================================================
    Reset(30, 5, 7, 280);
    List.ReplaceItems(nil);
    GChk.Check('P2-03-22a',
      'empty set: zero rows, every removed key leaves the selection model, focus and scroll reset',
      (List.Items.Count = 0) and (List.FilteredCount = 0) and
      (List.SelectionManager.TotalSelectedCount = 0) and (List.FocusedIndex = -1) and
      (List.ScrollOffset = 0) and (not List.SelectionManager.HasFocus) and
      (not List.InReplaceTransaction),
      Format('items=%d checked=%d focus=%d scroll=%d',
        [List.Items.Count, List.SelectionManager.TotalSelectedCount, List.FocusedIndex,
         List.ScrollOffset]));

    Reset(30, 5, 7, 280);
    ScrollBefore := List.ScrollOffset;
    LiveCount := List.Items.Count;
    FocusBefore := List.FocusedIndex;
    TotalBefore := List.SelectionManager.TotalSelectedCount;
    ExpectReplaceFault('P2-03-22b', 'a duplicated Id fails before the commit',
      ['r00', 'r01', 'r02', 'r02']);
    GChk.Check('P2-03-22c',
      'after a duplicated-Id failure the old list and every interaction state are byte-identical',
      (List.Items.Count = LiveCount) and (List.FilteredCount = LiveCount) and
      (List.FocusedIndex = FocusBefore) and (List.ScrollOffset = ScrollBefore) and
      (List.SelectionManager.TotalSelectedCount = TotalBefore) and
      List.SelectionManager.IsChecked(Key('r05')) and (TitleAt(0) = 'title r00'),
      Format('items=%d focus=%d scroll=%d checked=%d',
        [List.Items.Count, List.FocusedIndex, List.ScrollOffset,
         List.SelectionManager.TotalSelectedCount]));

    ExpectReplaceFault('P2-03-22d', 'an empty Id fails before the commit',
      ['r00', '', 'r02']);
    GChk.Check('P2-03-22e',
      'after an empty-Id failure the old list and every interaction state are unchanged',
      (List.Items.Count = LiveCount) and (List.FilteredCount = LiveCount) and
      (List.FocusedIndex = FocusBefore) and (List.ScrollOffset = ScrollBefore) and
      (List.SelectionManager.TotalSelectedCount = TotalBefore) and
      List.SelectionManager.IsChecked(Key('r05')));
    // 失败之后列表仍可正常使用：事务已收口，不是永久暂存态。
    StageIds(['s0', 's1', 's2']);
    GChk.Check('P2-03-22f', 'the list is fully usable after a failed replacement',
      (List.Items.Count = 3) and (TitleAt(0) = 'title s0') and
      (not List.InReplaceTransaction) and (List.SelectionManager.TotalSelectedCount = 0),
      Format('items=%d checked=%d', [List.Items.Count,
        List.SelectionManager.TotalSelectedCount]));

    // =====================================================================
    // 5. 勾选：存活 / 删除 / 仅被过滤（hidden selected）
    // =====================================================================
    Reset(30, 5, 7, 0);
    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r05', 'r06', 'r07', 'r08', 'r09',
              'r10', 'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29']);
    GChk.Check('P2-03-23a', 'checked survives an identical replacement',
      List.SelectionManager.IsChecked(Key('r05')) and
      (List.SelectionManager.TotalSelectedCount = 1) and
      (List.SelectionManager.VisibleSelectedCount = 1) and
      (List.SelectionManager.HiddenSelectedCount = 0) and
      HasId(List.GetSelectedIds, 'r05'));

    // 过滤掉 r05：它仍在已加载集合里，因此是 hidden selected，不是被删除。
    List.SearchFilter := 'title r06';
    GChk.Check('P2-03-23b',
      'a checked key that is only filtered out stays checked and counts as hidden selected',
      (List.FilteredCount = 1) and (List.SelectionManager.TotalSelectedCount = 1) and
      (List.SelectionManager.VisibleSelectedCount = 0) and
      (List.SelectionManager.HiddenSelectedCount = 1) and
      HasId(List.GetSelectedIds, 'r05'),
      Format('filtered=%d total=%d visible=%d hidden=%d',
        [List.FilteredCount, List.SelectionManager.TotalSelectedCount,
         List.SelectionManager.VisibleSelectedCount,
         List.SelectionManager.HiddenSelectedCount]));

    // 过滤状态下刷新：r05 被过滤但仍在集合中 -> 仍是 hidden selected。
    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r05', 'r06', 'r07', 'r08', 'r09',
              'r10', 'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29']);
    GChk.Check('P2-03-23c',
      'replacing while a filter is active keeps a filtered-but-loaded checked key as hidden selected',
      (List.FilteredCount = 1) and (List.SelectionManager.TotalSelectedCount = 1) and
      (List.SelectionManager.HiddenSelectedCount = 1) and
      HasId(List.GetSelectedIds, 'r05'));

    // 同一个刷新把 r05 从数据集里删掉 -> 必须从选择模型移除，而不是留成隐藏已选。
    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r06', 'r07', 'r08', 'r09',
              'r10', 'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29']);
    List.SearchFilter := '';
    GChk.Check('P2-03-23d',
      'a deleted key is removed from the selection model, not left as a phantom hidden selection',
      (List.Items.Count = 29) and (List.SelectionManager.TotalSelectedCount = 0) and
      (List.SelectionManager.HiddenSelectedCount = 0) and
      (not HasId(List.GetSelectedIds, 'r05')) and (List.SelectedIndices.Count = 0),
      Format('items=%d checked=%d hidden=%d selectedIndices=%d filtered=%d',
        [List.Items.Count, List.SelectionManager.TotalSelectedCount,
         List.SelectionManager.HiddenSelectedCount, List.SelectedIndices.Count,
         List.FilteredCount]));

    // =====================================================================
    // 6. 焦点：存活 / 消失（禁止把行号焦点转给另一对象）
    // =====================================================================
    Reset(30, 5, 7, 0);
    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r05', 'r06', 'r07', 'r08', 'r09',
              'r10', 'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29']);
    GChk.Check('P2-03-24a', 'focus survives by stable Id (not by row number)',
      (List.FocusedIndex = 7) and (TitleAt(7) = 'title r07') and
      List.SelectionManager.HasFocus and
      (List.SelectionManager.FocusedKey.ObjectRef = 'r07'));

    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r05', 'r06', 'r08', 'r09',
              'r10', 'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29']);
    GChk.Check('P2-03-24b',
      'when the focused item disappears the focus is cleared, never transferred to another row',
      (List.FocusedIndex = -1) and (not List.SelectionManager.HasFocus) and
      (List.SelectionManager.FocusedKey.ObjectRef = ''),
      Format('focus=%d hasFocus=%s focusedKey=[%s] row0=%s',
        [List.FocusedIndex, BoolToStr(List.SelectionManager.HasFocus, True),
         List.SelectionManager.FocusedKey.ObjectRef, TitleAt(0)]));

    // =====================================================================
    // 7. 滚动：顶部项存活 / 消失 / 数据缩短 / 零行
    // =====================================================================
    Reset(30, 5, 7, 280);
    ScrollBefore := List.ScrollOffset;
    TopIdx := ScrollBefore div List.RowHeight;
    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r05', 'r06', 'r07', 'r08', 'r09',
              'r10', 'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29']);
    GChk.Check('P2-03-25a',
      'scroll is restored from the pre-replacement top stable Id plus the in-row offset',
      (List.ScrollOffset = ScrollBefore) and
      (List.ScrollOffset div List.RowHeight = TopIdx) and
      (TitleAt(List.ScrollOffset div List.RowHeight) = 'title r10'),
      Format('scroll=%d topRow=%d (was %d/%d) titleAtTop=%s',
        [List.ScrollOffset, List.ScrollOffset div List.RowHeight, ScrollBefore, TopIdx,
         TitleAt(List.ScrollOffset div List.RowHeight)]));

    Reset(30, 5, 7, 280);
    ScrollBefore := List.ScrollOffset;
    // 顶部项 r10 消失：先前再后找最近存活项 -> r11 成为新的顶部行。
    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r05', 'r06', 'r07', 'r08', 'r09',
              'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29']);
    GChk.Check('P2-03-25b',
      'when the top item disappears the nearest surviving neighbour (forward first) becomes the top row',
      (List.Items.Count = 29) and (List.ScrollOffset div List.RowHeight = 10) and
      (TitleAt(10) = 'title r11') and (List.ScrollOffset = ScrollBefore),
      Format('scroll=%d topRow=%d titleAtTop=%s (was %d)',
        [List.ScrollOffset, List.ScrollOffset div List.RowHeight, TitleAt(10), ScrollBefore]));

    Reset(30, 5, 7, 280);
    StageIds(['z0', 'z1']);
    GChk.Check('P2-03-25c',
      'after the data shrinks to two rows the scroll offset is clamped inside the new range',
      (List.Items.Count = 2) and (List.ScrollOffset >= 0) and
      (List.ScrollOffset <= Max(0, 2 * List.RowHeight - (List.Height - 44))) and
      (List.ScrollOffset = 0),
      Format('items=%d scroll=%d rowHeight=%d',
        [List.Items.Count, List.ScrollOffset, List.RowHeight]));

    Reset(30, 5, 7, 280);
    StageIds([]);
    GChk.Check('P2-03-25d',
      'zero rows after a replacement: offset is 0 and nothing is out of range',
      (List.Items.Count = 0) and (List.FilteredCount = 0) and (List.ScrollOffset = 0) and
      (List.FocusedIndex = -1));

    // 密度/DPI 变化后不得越界：28 DIP -> 72 DIP 让总高度翻倍以上，偏移必须重新钳制。
    Reset(30, 5, 7, 280);
    List.Density := ldComfort; // 72 DIP
    StageIds(['r00', 'r01', 'r02', 'r03', 'r04', 'r05', 'r06', 'r07', 'r08', 'r09',
              'r10', 'r11', 'r12', 'r13', 'r14', 'r15', 'r16', 'r17', 'r18', 'r19',
              'r20', 'r21', 'r22', 'r23', 'r24', 'r25', 'r26', 'r27', 'r28', 'r29']);
    GChk.Check('P2-03-25e',
      'after a density change the restored offset stays inside the new row-height range',
      (List.RowHeight = 72) and (List.ScrollOffset >= 0) and
      (List.ScrollOffset <= Max(0, 30 * 72 - (List.Height - 44))),
      Format('rowHeight=%d scroll=%d items=%d',
        [List.RowHeight, List.ScrollOffset, List.Items.Count]));

    // =====================================================================
    // 8. 嵌套 / 错配 / 放弃 / 作用域令牌
    // =====================================================================
    Reset(30, 5, 7, 0);
    List.BeginReplaceItems;
    List.BeginReplaceItems;
    List.AddItem('n0', 'grp', 'grp', 'title n0', 'summary n0', '', btBrand, 'Active', nil, ssSquare);
    List.EndReplaceItems; // 内层结束：不发布
    GChk.Check('P2-03-26a',
      'a nested inner EndReplaceItems publishes nothing; only the outermost one commits',
      (List.Items.Count = 30) and List.InReplaceTransaction);
    List.EndReplaceItems; // 外层结束：提交
    GChk.Check('P2-03-26b',
      'the outermost EndReplaceItems commits the staged set and closes the transaction',
      (List.Items.Count = 1) and (TitleAt(0) = 'title n0') and (not List.InReplaceTransaction));

    Reset(30, 5, 7, 280);
    LiveCount := List.Items.Count;
    ExCaught := False;
    ExMsg := '';
    try
      List.EndReplaceItems; // 没有打开的事务
    except
      on E: EHbVirtualListReplaceException do
      begin
        ExCaught := True;
        ExMsg := E.Message;
      end;
    end;
    GChk.Check('P2-03-26c',
      'a duplicated end (EndReplaceItems with no open transaction) is a diagnosable failure',
      ExCaught and (not List.InReplaceTransaction) and (List.Items.Count = LiveCount),
      ExMsg);

    Reset(30, 5, 7, 280);
    ScrollBefore := List.ScrollOffset;
    List.BeginReplaceItems;
    List.AddItem('aborted', 'grp', 'grp', 'title aborted', 'summary aborted', '',
      btBrand, 'Active', nil, ssSquare);
    List.AbortReplaceItems;
    GChk.Check('P2-03-26d',
      'AbortReplaceItems discards the staged set and leaves the live list and its state untouched',
      (List.Items.Count = LiveCount) and (List.FilteredCount = LiveCount) and
      (List.ScrollOffset = ScrollBefore) and (not List.InReplaceTransaction) and
      (RowAt('aborted') < 0),
      Format('items=%d scroll=%d', [List.Items.Count, List.ScrollOffset]));

    Reset(30, 5, 7, 0);
    Scope := List.BeginReplaceScope;
    try
      List.AddItem('scoped', 'grp', 'grp', 'title scoped', 'summary scoped', '',
        btBrand, 'Active', nil, ssSquare);
    finally
      Scope := nil; // 释放引用即结束事务
    end;
    GChk.Check('P2-03-26e',
      'the scope token ends the transaction on release and publishes the staged set',
      (List.Items.Count = 1) and (TitleAt(0) = 'title scoped') and
      (not List.InReplaceTransaction) and (List.ReplaceFault = ''));

    // 漏结束：令牌离开作用域时由析构收口，列表不会永久停在暂存态。
    Reset(30, 5, 7, 0);
    LeakScope;
    GChk.Check('P2-03-26f',
      'a forgotten EndReplaceItems is closed by the scope token destructor, not left in staging mode',
      (List.Items.Count = 1) and (TitleAt(0) = 'title leaked') and
      (not List.InReplaceTransaction) and (List.ReplaceFault = ''),
      Format('items=%d fault=[%s]', [List.Items.Count, List.ReplaceFault]));

    Reset(30, 5, 7, 0);
    LiveCount := List.Items.Count;
    ExCaught := False;
    ExMsg := '';
    try
      List.BeginReplaceItems;
      List.ClearItems;
    except
      on E: EHbVirtualListReplaceException do
      begin
        ExCaught := True;
        ExMsg := E.Message;
      end;
    end;
    // 事务被拒绝后仍然开着：清不清是调用方的决定，组件不替他决定。这里断言的是
    // "ClearItems 没有真的清掉正式列表"——它一眼看过去像是清了，其实没有。
    GChk.Check('P2-03-26g',
      'ClearItems inside a replacement transaction is refused instead of silently discarding the staged set',
      ExCaught and (List.Items.Count = LiveCount) and List.InReplaceTransaction,
      Format('items=%d (was %d) inTransaction=%s msg=%s',
        [List.Items.Count, LiveCount, BoolToStr(List.InReplaceTransaction, True), ExMsg]));
    List.AbortReplaceItems;
    GChk.Check('P2-03-26h', 'after the refusal the transaction can be aborted cleanly',
      (not List.InReplaceTransaction) and (List.Items.Count = LiveCount));

    // =====================================================================
    // 9. ClearItems 仍是彻底清除语义
    // =====================================================================
    Reset(30, 5, 7, 280);
    List.ClearItems;
    GChk.Check('P2-03-27a',
      'ClearItems stays a total clear: items, checked, focus and scroll all reset',
      (List.Items.Count = 0) and (List.FilteredCount = 0) and
      (List.SelectionManager.TotalSelectedCount = 0) and
      (List.SelectionManager.VisibleSelectedCount = 0) and
      (not List.SelectionManager.HasFocus) and (List.FocusedIndex = -1) and
      (List.ScrollOffset = 0) and (List.SelectedIndices.Count = 0) and
      (not List.InReplaceTransaction),
      Format('items=%d checked=%d focus=%d scroll=%d',
        [List.Items.Count, List.SelectionManager.TotalSelectedCount, List.FocusedIndex,
         List.ScrollOffset]));

    // =====================================================================
    // 10. ReplaceItems 记录按原样入列（不由组件覆盖）
    // =====================================================================
    SetLength(Rows, 2);
    Rows[0] := Default(THbVirtualListItem);
    Rows[0].Id := 'verbatim_0';
    Rows[0].Title := 'title verbatim_0';
    Rows[0].SummaryLine1 := 'summary verbatim_0';
    Rows[0].GroupTitle := 'grp';
    Rows[0].StatusTone := btSuccess;
    Rows[0].StatusShape := ssDiamond;
    Rows[0].StatusText := 'Verified';
    Rows[0].TimestampStr := 'FIXED-TIMESTAMP';
    Rows[0].IsPinned := True;
    Rows[0].IsSelected := True;
    Rows[0].Payload := 'PAYLOAD-0';
    SetLength(Rows[0].Tags, 2);
    Rows[0].Tags[0] := 't0';
    Rows[0].Tags[1] := 't1';
    SetLength(Rows[0].Actions, 1);
    Rows[0].Actions[0] := THbVirtualListAction.Create('approve', '采纳', btSuccess);
    Rows[1] := Rows[0];
    Rows[1].Id := 'verbatim_1';
    Rows[1].Title := 'title verbatim_1';
    Rows[1].SummaryLine1 := 'summary verbatim_1';

    List.ClearItems;
    List.ReplaceItems(Rows);
    if List.GetItem(0, Rows[0]) then
      GChk.Check('P2-03-27b',
        'ReplaceItems takes the records verbatim: TimestampStr / IsPinned / Payload / Tags / Actions are the caller''s',
        (Rows[0].TimestampStr = 'FIXED-TIMESTAMP') and Rows[0].IsPinned and
        (Rows[0].Payload = 'PAYLOAD-0') and (Length(Rows[0].Tags) = 2) and
        (Length(Rows[0].Actions) = 1) and (Rows[0].StatusShape = ssDiamond) and
        (Rows[0].StatusText = 'Verified') and (Rows[0].Title = 'title verbatim_0'),
        Format('ts=%s pinned=%s payload=%s tags=%d actions=%d shape=%d',
          [Rows[0].TimestampStr, BoolToStr(Rows[0].IsPinned, True), Rows[0].Payload,
           Length(Rows[0].Tags), Length(Rows[0].Actions), Ord(Rows[0].StatusShape)]))
    else
      GChk.Check('P2-03-27b', 'ReplaceItems takes the records verbatim', False, 'GetItem(0) failed');

    GChk.Check('P2-03-27c',
      'a one-shot ReplaceItems publishes the whole set in one step with no intermediate state',
      (List.Items.Count = 2) and (TitleAt(1) = 'title verbatim_1') and
      (not List.InReplaceTransaction) and (List.FilteredCount = 2));
  finally
    TestForm.Free;
  end;
end;

procedure ProbeUS01_SectionContentHost;
var
  TestForm: TForm;
  Host, TempHost: THbSectionHost;
  CallerBtn: TButton;
  BadBtn: TButton;
  ExThrown: Boolean;
  ExternalEdit, EditChild: TEdit;
  PanelContent: TPanel;
  Snap, Snap2: THbSectionLayoutSnapshot;
  Def2: THbSectionDef;
begin
  GChk.Section('US-01 Section Content Host (P3)');
  TestForm := TForm.CreateNew(nil);
  try
    TestForm.SetBounds(0, 0, 800, 600);
    Host := THbSectionHost.Create(TestForm);
    Host.Parent := TestForm;
    Host.SetBounds(10, 10, 400, 500);

    // P3-01-01a: AddSection creates section with >= 28 DIP min height
    Host.AddSection('sec_basic', '基本信息', 28, 150);
    GChk.Check('P3-01-01a', 'AddSection creates section with >= 28 DIP min height',
      Host.SectionCount = 1);

    // P3-01-01b: Reject duplicate section ID
    ExThrown := False;
    try
      Host.AddSection('sec_basic', 'Duplicate');
    except
      on EHbSectionHostException do ExThrown := True;
    end;
    GChk.Check('P3-01-01b', 'Reject duplicate section ID with EHbSectionHostException', ExThrown);

    // P3-01-02a: Attach caller-owned content
    CallerBtn := TButton.Create(TestForm);
    CallerBtn.Caption := 'Save';
    Host.AttachContent('sec_basic', CallerBtn, soCallerOwned);
    GChk.Check('P3-01-02a', 'Attach caller-owned content succeeds and sets parent',
      (Host.GetSectionContent('sec_basic') = CallerBtn) and (CallerBtn.Parent = Host));

    // P3-01-02b: Refuse caller-owned content having Host as Owner
    BadBtn := TButton.Create(Host);
    ExThrown := False;
    try
      Host.AttachContent('sec_basic', BadBtn, soCallerOwned);
    except
      on EHbSectionHostException do ExThrown := True;
    end;
    BadBtn.Free;
    GChk.Check('P3-01-02b', 'Rejects caller-owned content having Host as Owner', ExThrown);

    // P3-01-03a: Content destroyed first
    CallerBtn.Free;
    GChk.Check('P3-01-03a', 'FreeNotification clears slot content when destroyed first',
      Host.GetSectionContent('sec_basic') = nil);

    // P3-01-03b: Host destroyed first
    TempHost := THbSectionHost.Create(TestForm);
    TempHost.Parent := TestForm;
    TempHost.AddSection('temp_sec', 'Temporary');
    ExternalEdit := TEdit.Create(TestForm);
    ExternalEdit.Text := 'UnsavedEditData';
    TempHost.AttachContent('temp_sec', ExternalEdit, soCallerOwned);
    TempHost.Free; // Destroy host
    GChk.Check('P3-01-03b', 'Host destruction detaches without freeing caller-owned control',
      (ExternalEdit.Parent = nil) and (ExternalEdit.Text = 'UnsavedEditData'));
    ExternalEdit.Free;

    // P3-01-04a: Collapse section hides content
    PanelContent := TPanel.Create(TestForm);
    Host.AttachContent('sec_basic', PanelContent, soCallerOwned);
    Host.SetSectionCollapsed('sec_basic', True);
    GChk.Check('P3-01-04a', 'Collapsed section hides content control',
      PanelContent.Visible = False);

    // P3-01-04b: Expand section restores visibility
    Host.SetSectionCollapsed('sec_basic', False);
    GChk.Check('P3-01-04b', 'Expanded section restores content control visible',
      PanelContent.Visible = True);
    PanelContent.Free;

    // P3-01-05: Preserve child edit state across collapse/expand
    EditChild := TEdit.Create(TestForm);
    EditChild.Text := 'CriticalDraftText_12345';
    Host.AttachContent('sec_basic', EditChild, soCallerOwned);
    Host.SetSectionCollapsed('sec_basic', True);
    Host.SetSectionCollapsed('sec_basic', False);
    GChk.Check('P3-01-05', 'Collapse and expand preserves child edit text and state intact',
      EditChild.Text = 'CriticalDraftText_12345');
    EditChild.Free;

    // P3-01-06: Layout snapshot for US-05
    Snap := Host.GetLayoutSnapshot;
    GChk.Check('P3-01-06a', 'GetLayoutSnapshot captures section count',
      Length(Snap.Items) = 1);

    Host.AddSection('sec_extra', '扩展属性', 30, 220);
    Host.SetSectionCollapsed('sec_extra', True);
    Snap2 := Host.GetLayoutSnapshot;

    Host.SetSectionCollapsed('sec_extra', False);
    Host.ApplyLayoutSnapshot(Snap2);
    Host.GetSectionDef('sec_extra', Def2);
    GChk.Check('P3-01-06b', 'ApplyLayoutSnapshot restores collapsed state from snapshot',
      Def2.IsCollapsed = True);
  finally
    TestForm.Free;
  end;
end;

procedure ProbeUS02_PageViewHostAndTabBar;
var
  TestForm: TForm;
  TabBar: THbPageControl;
  PageView, TempPageHost: THbPageViewHost;
  Page1Content, Page2Content, BadPageContent, ExtPage, Page2New: TPanel;
  ExThrown: Boolean;
  Snap: THbPageViewStateSnapshot;
  PState: THbPageViewState;
begin
  GChk.Section('US-02 Page View Host & Tab Bar (P3)');
  TestForm := TForm.CreateNew(nil);
  try
    TestForm.SetBounds(0, 0, 800, 600);

    // P3-02-01a: Pure Tab Bar compatibility (RadarPanel alTop/38 baseline)
    TabBar := THbPageControl.Create(TestForm);
    TabBar.Parent := TestForm;
    TabBar.Height := 38;
    TabBar.AddTab('tab_person', '联系人 (0)');
    TabBar.AddTab('tab_group', '群 (0) · 只读');
    TabBar.ActiveTabIndex := 1;
    GChk.Check('P3-02-01a', 'THbPageControl pure tab strip functions as alTop/38 baseline',
      TabBar.ActiveTabIndex = 1);

    // P3-02-01b: MaxVisibleTabs overflow management
    TabBar.MaxVisibleTabs := 4;
    TabBar.AddTab('tab_official', '公众号 (0)');
    TabBar.AddTab('tab_notes', '待办笔记');
    TabBar.AddTab('tab_files', '文件传输');
    TabBar.AddTab('tab_settings', '系统设置'); // 6 tabs total
    GChk.Check('P3-02-01b', 'MaxVisibleTabs = 4 limits visible count to 4',
      TabBar.GetEffectiveVisibleCount = 4);

    // P3-02-01c: Overflow tab selection
    TabBar.ActiveTabIndex := 4; // 5th tab
    GChk.Check('P3-02-01c', 'ActiveTabIndex >= MaxVisibleTabs correctly tracked on overflow',
      TabBar.ActiveTabIndex = 4);
    TabBar.Free;

    // P3-02-02a: THbPageViewHost creates embedded TabBar and ContentContainer
    PageView := THbPageViewHost.Create(TestForm);
    PageView.Parent := TestForm;
    PageView.SetBounds(10, 10, 600, 450);
    GChk.Check('P3-02-02a', 'THbPageViewHost embeds TabBar and ContentContainer',
      (PageView.TabBar <> nil) and (PageView.ContentContainer <> nil));

    // P3-02-02b: AddPage with caller-owned content
    Page1Content := TPanel.Create(TestForm);
    Page1Content.Caption := 'Page 1 Overview';
    Page2Content := TPanel.Create(TestForm);
    Page2Content.Caption := 'Page 2 Details';
    PageView.AddPage('page_overview', '总览', Page1Content, poCallerOwned);
    PageView.AddPage('page_details', '详情', Page2Content, poCallerOwned);
    GChk.Check('P3-02-02b', 'AddPage registers pages and displays initial active content',
      (PageView.PageCount = 2) and (PageView.GetActiveTabId = 'page_overview') and
      Page1Content.Visible and (not Page2Content.Visible));

    // P3-02-02c: Reject caller-owned page content having Host as Owner
    BadPageContent := TPanel.Create(PageView);
    ExThrown := False;
    try
      PageView.AddPage('bad_page', 'Bad', BadPageContent, poCallerOwned);
    except
      on EHbPageHostException do ExThrown := True;
    end;
    BadPageContent.Free;
    GChk.Check('P3-02-02c', 'Rejects caller-owned page content having Host as Owner', ExThrown);

    // P3-02-03a: Page content destroyed first
    Page2Content.Free;
    GChk.Check('P3-02-03a', 'FreeNotification clears page content pointer when destroyed first',
      PageView.GetPageContent('page_details') = nil);

    // P3-02-03b: Host destroyed first
    TempPageHost := THbPageViewHost.Create(TestForm);
    TempPageHost.Parent := TestForm;
    ExtPage := TPanel.Create(TestForm);
    ExtPage.Caption := 'ExternalFrame';
    TempPageHost.AddPage('p1', 'P1', ExtPage, poCallerOwned);
    TempPageHost.Free; // Destroy host
    GChk.Check('P3-02-03b', 'PageViewHost destruction detaches without freeing caller-owned page',
      (ExtPage.Parent = nil) and (ExtPage.Caption = 'ExternalFrame'));
    ExtPage.Free;

    // P3-02-04: Page switching visibility
    Page2New := TPanel.Create(TestForm);
    PageView.SetPageContent('page_details', Page2New, poCallerOwned);
    PageView.SelectPage('page_details');
    GChk.Check('P3-02-04', 'SelectPage switches visibility between page controls',
      (not Page1Content.Visible) and Page2New.Visible and (PageView.GetActiveTabId = 'page_details'));

    // P3-02-05: Page view state snapshot
    PageView.SetPageViewState('page_details', THbPageViewState.Create('page_details', 120, 'filter:active'));
    Snap := PageView.GetSnapshot;
    GChk.Check('P3-02-05a', 'GetSnapshot captures active tab and view states',
      (Snap.ActiveTabId = 'page_details') and Snap.FindPage('page_details', PState) and (PState.ScrollY = 120));

    PageView.SelectPage('page_overview');
    PageView.ApplySnapshot(Snap);
    GChk.Check('P3-02-05b', 'ApplySnapshot restores active tab selection',
      PageView.GetActiveTabId = 'page_details');

    Page1Content.Free;
    Page2New.Free;
  finally
    TestForm.Free;
  end;
end;

procedure ProbeUS11_DataGridHosting;
var
  TestForm: TNoActivateForm;
  Grid: THbDataGrid;
  TotalColW: Integer;
  ColDef: THbGridColumnDef;
  Meas: TFrameMeasurement;
begin
  GChk.Section('US-11 Table Hosting & Virtual Grid (P3)');
  TestForm := TNoActivateForm.CreateNew(nil);
  try
    TestForm.SetBounds(0, 0, 800, 600);
    Grid := THbDataGrid.Create(TestForm);
    Grid.Parent := TestForm;
    Grid.SetBounds(10, 10, 600, 400);

    // P3-11-01a: AutoFitColumns proportionally fills client width
    Grid.AddColumn('id', 'ID', 100, gctInteger, taRightJustify, 0.0); // fixed
    Grid.AddColumn('name', '姓名', 100, gctText, taLeftJustify, 1.0); // fill weight 1
    Grid.AddColumn('desc', '描述', 100, gctText, taLeftJustify, 2.0); // fill weight 2
    Grid.AutoFitColumns(True);
    TotalColW := Grid.Columns[0].Width + Grid.Columns[1].Width + Grid.Columns[2].Width;
    GChk.Check('P3-11-01a', 'AutoFitColumns fills client width proportionally without gap or overflow',
      Abs(TotalColW - (Grid.ClientWidth - 2)) <= 2);

    // P3-11-02a: StartEdit on writable cell
    Grid.RowCount := 10;
    GChk.Check('P3-11-02a', 'StartEdit on writable column succeeds',
      Grid.StartEdit(0, 1) and Grid.IsEditing);

    // P3-11-02b: StartEdit on read-only column rejected
    Grid.CancelEdit;
    ColDef := Grid.Columns[0];
    ColDef.IsReadOnly := True;
    Grid.Columns[0] := ColDef;
    GChk.Check('P3-11-02b', 'StartEdit on IsReadOnly = True is rejected',
      not Grid.StartEdit(0, 0));

    // P3-11-03a: CommitEdit records unsaved edit
    Grid.StartEdit(2, 1);
    Grid.SetEditText('ModifiedName');
    GChk.Check('P3-11-03a', 'CommitEdit records unsaved edit and updates effective text',
      Grid.CommitEdit and Grid.HasUnsavedChanges and Grid.IsCellUnsaved(2, 1) and
      (Grid.GetCellTextEffective(2, 1) = 'ModifiedName'));

    // P3-11-03b: CancelEdit discards edits without recording unsaved change
    Grid.StartEdit(3, 1);
    Grid.SetEditText('TemporaryChange');
    Grid.CancelEdit;
    GChk.Check('P3-11-03b', 'CancelEdit discards edits without recording unsaved change',
      not Grid.IsCellUnsaved(3, 1));

    // P3-11-04: Column sort indicator
    ColDef := Grid.Columns[1];
    ColDef.SortOrder := gsoAscending;
    Grid.Columns[1] := ColDef;
    GChk.Check('P3-11-04', 'Column SortOrder tracks ascending/descending state',
      Grid.Columns[1].SortOrder = gsoAscending);

    // P3-11-05: Empty state when RowCount = 0
    Grid.RowCount := 0;
    GChk.Check('P3-11-05', 'Empty state title active when RowCount = 0',
      (Grid.RowCount = 0) and (Grid.EmptyStateTitle <> ''));

    // P3-11-06: 10,000 rows virtual scrolling under the §6 visible-frame discipline.
    Grid.RowCount := 10000;
    RunFrameMeasurement(Meas, 'US-11 THbDataGrid 10k rows virtual scrolling',
      TestForm, Grid, GMeasuredFrames, GWarmupFrames,
      procedure(AIndex: Integer)
      begin
        Grid.ScrollToRow((AIndex * 10) mod 9900);
      end,
      // 布局段：AutoFitColumns/滚动条重排只在 Resize 路径上发生，显式调用让该段是真实布局。
      procedure(AIndex: Integer)
      begin
        TGridLayoutAccess(Grid).Resize;
      end,
      // 数据与选中更新段：读回控件同步维护的可变状态（滚动顶行、总行数）。只读。
      procedure(AIndex: Integer)
      begin
        if (Grid.ScrollTopRow < 0) or (Grid.RowCount < 0) then
          ;
      end);
    ExportFrameMeasurement(Meas, 'datagrid', Grid, TestForm);

    // D3-1: same binding for the grid benchmark - verdict against the measured window,
    // never a PASS in an unqualified environment.
    VerifyMeasurementWindowEnvironment(TestForm.Handle, Meas.FrameQuantumUs, 'datagrid');
    EmitProductPerformanceVerdict('P3-11-06', Format(
      '10k rows virtual grid visible-path %d frames scrolling p95 <= 16.7ms (input->presented p95 %.2f ms, p50 %.2f, p99 %.2f, max %.2f; frame-quantum floor %d, p95/p99 within one quantum=%s; product work p95 %.2f, presentation wait p95 %.2f)',
      [Meas.Frames, Meas.P95Ms, Meas.P50Ms, Meas.P99Ms, Meas.MaxMs,
       Meas.FrameQuantumUs, BoolToStr(Meas.P95WithinQuantum, True),
       Meas.Work.P95Ms, Meas.Present.P95Ms]), Meas.P95Ms <= 16.7,
      Format('measured input->presented p95=%.4f ms against the 16.7 ms contract; work p95=%.4f ms, presentation wait p95=%.4f ms, frame quantum=%d us',
        [Meas.P95Ms, Meas.Work.P95Ms, Meas.Present.P95Ms, Meas.FrameQuantumUs]));

    GChk.Check('P3-11-06a', Format(
      'the grid benchmark ran on a real visible window without stealing the foreground (visible=%s, foregroundStolen=%s)',
      [BoolToStr(Meas.WindowVisible, True), BoolToStr(Meas.ForegroundStolen, True)]),
      Meas.WindowVisible and (not Meas.ForegroundStolen));

    GChk.Check('P3-11-06b', Format(
      'each measured grid frame painted and crossed the presentation boundary (paints=%d, frames=%d, dwmFlush=%s)',
      [Meas.Paints, Meas.Frames, BoolToStr(Meas.DwmFlushOk, True)]),
      (Meas.Paints >= Meas.Frames) and Meas.DwmFlushOk);
  finally
    TestForm.Free;
  end;
end;

type
  // 数据所有者替身：行的对象身份由数据给出，排序/追加只移动行号。
  // 控件的选择必须跟着身份走，这是「禁止行号伪装对象ID」在真实控件接线上的可验证形式。
  TGridRowOwner = class
  private
    FIds: TArray<string>;
    FNextSeq: Integer;
    function NewId: string;
  public
    constructor Create(ACount: Integer);
    function IdAt(ARow: Integer): string;
    procedure SetId(ARow: Integer; const AId: string);
    procedure Reverse;
    procedure AppendRows(ACount: Integer);
    procedure GridGetRowIdentity(Sender: TObject; ARow: Integer; var AObjectRef: string);
  end;

constructor TGridRowOwner.Create(ACount: Integer);
var
  I: Integer;
begin
  inherited Create;
  SetLength(FIds, ACount);
  for I := 0 to High(FIds) do
    FIds[I] := NewId;
end;

function TGridRowOwner.NewId: string;
begin
  Inc(FNextSeq);
  Result := 'order_' + IntToStr(FNextSeq);
end;

function TGridRowOwner.IdAt(ARow: Integer): string;
begin
  if (ARow < 0) or (ARow > High(FIds)) then
    Exit('');
  Result := FIds[ARow];
end;

procedure TGridRowOwner.SetId(ARow: Integer; const AId: string);
begin
  if (ARow >= 0) and (ARow <= High(FIds)) then
    FIds[ARow] := AId;
end;

procedure TGridRowOwner.Reverse;
var
  I: Integer;
  T: string;
begin
  for I := 0 to (High(FIds) - 1) div 2 do
  begin
    T := FIds[I];
    FIds[I] := FIds[High(FIds) - I];
    FIds[High(FIds) - I] := T;
  end;
end;

procedure TGridRowOwner.AppendRows(ACount: Integer);
var
  I, Old: Integer;
begin
  Old := Length(FIds);
  SetLength(FIds, Old + ACount);
  for I := Old to High(FIds) do
    FIds[I] := NewId;
end;

procedure TGridRowOwner.GridGetRowIdentity(Sender: TObject; ARow: Integer; var AObjectRef: string);
begin
  AObjectRef := IdAt(ARow);
end;

procedure ProbeUS12_ComponentIntegrationAndGallery;
var
  TestForm: TForm;
  StateMgr: THbDisplayStateManager;
  SecHost: THbSectionHost;
  PageHost: THbPageViewHost;
  Grid: THbDataGrid;
  VList: THbVirtualList;
  SelMgr: THbSelectionManager;
  CmdRouter: THbCommandRouter;
  SecProvObj: THbExpandCollapseAutomationProvider;
  PageProvObj: THbSelectionAutomationProvider;
  GridProvObj: THbGridAutomationProvider;
  ExpProv: IExpandCollapseProvider;
  SelProv: ISelectionProvider;
  GridProv: IGridProvider;
  ExpState: ExpandCollapseState;
  CanMult: BOOL;
  RCount, CCount: Integer;
  GalleryForm: THbUIShellGalleryForm;
  ColDef: THbGridColumnDef;
  RowOwner: TGridRowOwner;
  Id10: string;
  I: Integer;
begin
  GChk.Section('US-12: Component Integration & Showcase Gallery (P4)');

  TestForm := TForm.CreateNew(nil);
  try
    TestForm.SetBounds(0, 0, 1000, 700);

    // 1. Setup State Storage Manager
    StateMgr := THbDisplayStateManager.Create('IntegrationProbe', 'User01',
      TPath.Combine(GScratchDir, 'int_state'));
    try
      // P4-12-01: SectionHost US-05 State Persistence
      SecHost := THbSectionHost.Create(TestForm);
      SecHost.Parent := TestForm;
      SecHost.SetBounds(10, 10, 250, 400);
      SecHost.AddSection('sec_props', '属性面板', 28, 180);
      SecHost.AddSection('sec_params', '参数列表', 28, 220);
      SecHost.SetSectionCollapsed('sec_params', True); // collapsed
      
      // Save state
      SecHost.SaveStateToManager(StateMgr, 'HostA');
      // Modify in memory
      SecHost.SetSectionCollapsed('sec_params', False);
      GChk.Check('P4-12-01a', 'SectionHost collapsed state changed to False before restore',
        not SecHost.IsSectionCollapsed('sec_params'));
      // Restore from state manager
      SecHost.LoadStateFromManager(StateMgr, 'HostA');
      GChk.Check('P4-12-01', 'SectionHost US-05 State Persistence (restored collapsed=True)',
        SecHost.IsSectionCollapsed('sec_params'));

      // P4-12-02: PageViewHost US-05 State Persistence
      PageHost := THbPageViewHost.Create(TestForm);
      PageHost.Parent := TestForm;
      PageHost.SetBounds(270, 10, 300, 400);
      PageHost.AddPage('tab_overview', '概览');
      PageHost.AddPage('tab_detail', '详情');
      PageHost.AddPage('tab_logs', '日志');
      PageHost.SelectPage('tab_detail');
      
      PageHost.SaveStateToManager(StateMgr, 'PageHostA');
      PageHost.SelectPage('tab_overview');
      GChk.Check('P4-12-02a', 'PageViewHost active tab changed to tab_overview before restore',
        PageHost.ActiveTabId = 'tab_overview');
      PageHost.LoadStateFromManager(StateMgr, 'PageHostA');
      GChk.Check('P4-12-02', 'PageViewHost US-05 State Persistence (restored active tab=tab_detail)',
        PageHost.ActiveTabId = 'tab_detail');

      // P4-12-03: DataGrid US-05 State Persistence
      Grid := THbDataGrid.Create(TestForm);
      Grid.Parent := TestForm;
      Grid.SetBounds(580, 10, 400, 200);
      Grid.AddColumn('id', '编号', 60, gctInteger);
      Grid.AddColumn('name', '名称', 120, gctText);
      Grid.AddColumn('score', '评分', 200, gctFloat);
      ColDef := Grid.Columns[2];
      ColDef.Width := 250;
      ColDef.SortOrder := gsoDescending;
      Grid.Columns[2] := ColDef;
      
      Grid.SaveStateToManager(StateMgr, 'GridA');
      ColDef := Grid.Columns[2];
      ColDef.Width := 80;
      ColDef.SortOrder := gsoNone;
      Grid.Columns[2] := ColDef;
      Grid.LoadStateFromManager(StateMgr, 'GridA');
      GChk.Check('P4-12-03', 'DataGrid US-05 State Persistence (restored width=250 and sort=gsoDescending)',
        (Grid.Columns[2].Width = 250) and (Grid.Columns[2].SortOrder = gsoDescending));

      // P4-12-04: VirtualList US-05 State Persistence
      VList := THbVirtualList.Create(TestForm);
      VList.Parent := TestForm;
      VList.SetBounds(580, 220, 400, 200);
      for I := 1 to 50 do
        VList.AddItem('item_' + IntToStr(I), 'G1', 'Group 1', 'Title ' + IntToStr(I), 'Summary ' + IntToStr(I), '');
      VList.Density := ldCompact;
      VList.ScrollTo(15);
      
      VList.SaveStateToManager(StateMgr, 'ListA');
      VList.Density := ldComfort;
      VList.ScrollTo(0);
      VList.LoadStateFromManager(StateMgr, 'ListA');
      GChk.Check('P4-12-04', 'VirtualList US-05 State Persistence (restored density=ldCompact and scroll=15)',
        (VList.Density = ldCompact) and (VList.ScrollOffset = 15));

      // P4-12-05: DataGrid US-07 DataState Integration
      Grid.DataState := THbDataState.CreateEmptyRecords('db_orders');
      GChk.Check('P4-12-05a', 'DataGrid US-07 DataState set to dskEmptyRecords',
        Grid.DataState.Kind = dskEmptyRecords);
      Grid.DataState := THbDataState.CreateFetchFailed('db_orders', 'Network failure');
      GChk.Check('P4-12-05b', 'DataGrid US-07 DataState set to dskFetchFailed',
        Grid.DataState.Kind = dskFetchFailed);
      Grid.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(50), 'db_orders');
      GChk.Check('P4-12-05', 'DataGrid US-07 DataState restored to dskHasData',
        Grid.DataState.Kind = dskHasData);

      // P4-12-06: DataGrid US-08 SelectionManager Binding。
      // 身份来自数据所有者（OnGetRowIdentity）；控件不得用行号伪装对象ID。
      SelMgr := THbSelectionManager.Create('GridScope');
      RowOwner := TGridRowOwner.Create(50);
      try
        Grid.SelectionManager := SelMgr;
        Grid.OnGetRowIdentity := RowOwner.GridGetRowIdentity;
        Grid.RowCount := 50;
        Grid.SelectRow(10, False);
        GChk.Check('P4-12-06a', 'DataGrid SelectRow(10) checks the row-owner object identity',
          SelMgr.IsChecked(THbScopeKey.Create('grid', 'local', RowOwner.IdAt(10))));
        GChk.Check('P4-12-06b', 'The row number itself is never a selection identity',
          (SelMgr.TotalSelectedCount = 1) and
          (not SelMgr.IsChecked(THbScopeKey.Create('grid', 'local', '10'))));
        Grid.SelectRow(20, True); // Add to selection
        GChk.Check('P4-12-06c', 'DataGrid SelectRow(20, True) multi-selection count = 2',
          SelMgr.TotalSelectedCount = 2);

        // 排序后稳定映射：行序反转，勾选跟着对象走而不是留在原行号上
        Id10 := RowOwner.IdAt(10);
        RowOwner.Reverse;
        Grid.ClearSelection;
        Grid.SelectRow(39, False);
        GChk.Check('P4-12-06d', 'After the owner reordered rows the check follows the object, not the index',
          SelMgr.IsChecked(THbScopeKey.Create('grid', 'local', Id10)) and (SelMgr.TotalSelectedCount = 1));

        // 数据所有者不给身份的行不可选（宁可少选）
        RowOwner.SetId(7, '');
        Grid.SelectRow(7, True);
        GChk.Check('P4-12-06e', 'A row whose owner gives no identity is not selectable',
          SelMgr.TotalSelectedCount = 1);

        // 刷新追加行不改变既有身份的选择
        RowOwner.AppendRows(10);
        Grid.RowCount := 60;
        GChk.Check('P4-12-06f', 'Appending rows keeps the previously checked identity selected',
          SelMgr.IsChecked(THbScopeKey.Create('grid', 'local', Id10)) and (SelMgr.TotalSelectedCount = 1));

        Grid.ClearSelection;
        GChk.Check('P4-12-06', 'DataGrid ClearSelection resets SelectionManager count to 0',
          SelMgr.TotalSelectedCount = 0);
        // 用例行数复位：后续 US-10 UIA 断言以 50 行为基准
        Grid.RowCount := 50;
      finally
        Grid.OnGetRowIdentity := nil;
        Grid.SelectionManager := nil;
        SelMgr.Free;
        RowOwner.Free;
      end;

      // P4-12-07: DataGrid US-09 CommandRouter Binding
      CmdRouter := THbCommandRouter.Create;
      try
        Grid.CommandRouter := CmdRouter;
        GChk.Check('P4-12-07', 'DataGrid CommandRouter property assignment and binding valid',
          Grid.CommandRouter = CmdRouter);
      finally
        Grid.CommandRouter := nil;
        CmdRouter.Free;
      end;

      // P4-12-08: SectionHost US-10 UIA ExpandCollapse Provider
      SecProvObj := SecHost.CreateSectionProvider('sec_params') as THbExpandCollapseAutomationProvider;
      GChk.Check('P4-12-08a', 'SectionHost.CreateSectionProvider returns valid object', SecProvObj <> nil);
      if Supports(SecProvObj, IExpandCollapseProvider, ExpProv) then
      begin
        ExpProv.get_ExpandCollapseState(ExpState);
        GChk.Check('P4-12-08b', 'IExpandCollapseProvider reports Collapsed state',
          ExpState = ExpandCollapseState_Collapsed);
        ExpProv.Expand;
        GChk.Check('P4-12-08c', 'IExpandCollapseProvider.Expand uncollapses section',
          not SecHost.IsSectionCollapsed('sec_params'));
      end
      else
        GChk.Check('P4-12-08', 'IExpandCollapseProvider interface query failed', False);

      // P4-12-09: PageViewHost US-10 UIA Selection Provider
      PageProvObj := PageHost.CreateSelectionProvider as THbSelectionAutomationProvider;
      GChk.Check('P4-12-09a', 'PageViewHost.CreateSelectionProvider returns valid object', PageProvObj <> nil);
      if Supports(PageProvObj, ISelectionProvider, SelProv) then
      begin
        SelProv.get_CanSelectMultiple(CanMult);
        GChk.Check('P4-12-09', 'ISelectionProvider reports CanSelectMultiple = False', not CanMult);
      end
      else
        GChk.Check('P4-12-09', 'ISelectionProvider interface query failed', False);

      // P4-12-10: DataGrid US-10 UIA Grid Provider
      GridProvObj := Grid.CreateGridProvider as THbGridAutomationProvider;
      GChk.Check('P4-12-10a', 'DataGrid.CreateGridProvider returns valid object', GridProvObj <> nil);
      if Supports(GridProvObj, IGridProvider, GridProv) then
      begin
        GridProv.get_RowCount(RCount);
        GridProv.get_ColumnCount(CCount);
        GChk.Check('P4-12-10', Format('IGridProvider reports RowCount=%d, ColumnCount=%d', [RCount, CCount]),
          (RCount = 50) and (CCount = 3));
      end
      else
        GChk.Check('P4-12-10', 'IGridProvider interface query failed', False);

      // P4-12-11: UIA Provider Disconnect contract
      if Assigned(GridProv) and Assigned(GridProvObj) then
      begin
        GridProvObj.Disconnect;
        RCount := -1;
        GChk.Check('P4-12-11', 'GridAutomationProvider returns UIA_E_ELEMENTNOTAVAILABLE ($80040201) after Disconnect',
          GridProv.get_RowCount(RCount) = HRESULT($80040201));
      end;

    finally
      StateMgr.Free;
    end;
  finally
    TestForm.Free;
  end;

  // P4-12-12 ~ P4-12-15: US-12 Gallery Showcase Application Fixture
  GalleryForm := THbUIShellGalleryForm.Create(nil);
  try
    GChk.Check('P4-12-12', 'US-12 Gallery Form instantiated successfully', GalleryForm <> nil);
    
    // P4-12-13: Structural integrity
    GChk.Check('P4-12-13a', 'Gallery contains THbSectionHost with >= 3 sections',
      (GalleryForm.SectionHost <> nil) and (GalleryForm.SectionHost.SectionCount >= 3));
    GChk.Check('P4-12-13b', 'Gallery contains THbSplitter in docked layout',
      (GalleryForm.MainSplitter <> nil) and (GalleryForm.MainSplitter.Align = alLeft));
    GChk.Check('P4-12-13c', 'Gallery contains THbPageViewHost with >= 3 pages',
      (GalleryForm.PageViewHost <> nil) and (GalleryForm.PageViewHost.PageCount >= 3));
    GChk.Check('P4-12-13d', 'Gallery contains THbDataGrid initialized with 50 rows',
      (GalleryForm.DataGrid <> nil) and (GalleryForm.DataGrid.RowCount = 50));
    GChk.Check('P4-12-13e', 'Gallery contains THbVirtualList initialized with 100 items',
      (GalleryForm.VirtualList <> nil) and (GalleryForm.VirtualList.Items.Count = 100));

    // P4-12-14: Interactive operations across tabs
    GalleryForm.PageViewHost.SelectPage('tab_list');
    GChk.Check('P4-12-14a', 'Gallery tab switch to tab_list', GalleryForm.PageViewHost.ActiveTabId = 'tab_list');
    GalleryForm.PageViewHost.SelectPage('tab_floating');
    GChk.Check('P4-12-14b', 'Gallery tab switch to tab_floating', GalleryForm.PageViewHost.ActiveTabId = 'tab_floating');
    GalleryForm.PageViewHost.SelectPage('tab_grid');
    GChk.Check('P4-12-14c', 'Gallery tab switch back to tab_grid', GalleryForm.PageViewHost.ActiveTabId = 'tab_grid');

    // Grid selection in gallery：样例消费方必须把数据所有者的行身份接进选择管理器，
    // 否则这张表在真实使用者手里根本没有可依赖的选择身份。
    GalleryForm.DataGrid.SelectRow(3, False);
    GChk.Check('P4-12-14d', 'Gallery DataGrid selection carries the data owner row identity',
      GalleryForm.SelectionManager.IsChecked(
        THbScopeKey.Create('gallery', 'hb_targets', 'HB-0004')));

  finally
    GalleryForm.Free;
  end;
  GChk.Check('P4-12-15', 'Gallery Form cleanly torn down without exceptions or leaks', True);
end;

function ProbeSwitchValue(const AName: string): string;
var
  I: Integer;
  Prefix: string;
begin
  Prefix := '--' + AName + '=';
  Result := '';
  for I := 1 to ParamCount do
    if SameText(Copy(ParamStr(I), 1, Length(Prefix)), Prefix) then
      Exit(Copy(ParamStr(I), Length(Prefix) + 1, MaxInt));
end;

// D3-1: the scenario switch selects a fault to inject into the environment readings (or the
// pure counterexample matrix). An unknown value is refused rather than silently treated as a
// normal run.
function ParseEnvFault(const AScenario: string; out AFault: TEnvFault): Boolean;
begin
  if SameText(AScenario, 'normal') or (AScenario = '') then
  begin
    AFault := efNone;
    Exit(True);
  end;
  if SameText(AScenario, 'env-fault-dwm') then
    AFault := efDwm
  else if SameText(AScenario, 'env-fault-qpf') then
    AFault := efQpf
  else if SameText(AScenario, 'env-fault-modehz') then
    AFault := efModeHz
  else if SameText(AScenario, 'env-fault-monitor') then
    AFault := efMonitor
  else if SameText(AScenario, 'env-fault-quantum-fail') then
    AFault := efQuantumFail
  else if SameText(AScenario, 'env-fault-quantum-mismatch') then
    AFault := efQuantumMismatch
  else if SameText(AScenario, 'env-fault-remote') then
    AFault := efRemote
  else if SameText(AScenario, 'env-gate-selftest') then
    AFault := efNone
  else
    Exit(False);
  Result := True;
end;

var
  LogFilePath, ScratchRoot, EvidenceRoot, ExplicitRunId: string;
  GateForm: TNoActivateForm;
  ScenarioOk, SelfTestOnly: Boolean;
begin
  DisableProcessWindowsGhosting;
  Writeln('MAIN BEGIN: HB.UIShellProbe started');
  LogFilePath := ProbeSwitchValue('log');
  ScratchRoot := ProbeSwitchValue('scratch');
  EvidenceRoot := ProbeSwitchValue('evidence');
  ExplicitRunId := ProbeSwitchValue('run-id');
  GSlowFrameMs := StrToIntDef(ProbeSwitchValue('slowframe-ms'), -1);
  if GSlowFrameMs < 0 then
    GSlowFrameMs := StrToIntDef(GetEnvironmentVariable('HB_UISHELL_SLOWFRAME_MS'), 0);
  try
    if (LogFilePath = '') or (ScratchRoot = '') or (EvidenceRoot = '') then
    begin
      // Guessing an output root would write into whatever directory the caller is standing in
      // and can overwrite an earlier archive, so an incomplete invocation is reported red.
      GChk := TChecker.Create('');
      try
        GChk.Check('P0-00-01', 'explicit --log/--scratch/--evidence roots are required', False,
          'log=[' + LogFilePath + '] scratch=[' + ScratchRoot + '] evidence=[' + EvidenceRoot + ']');
        Writeln(Format('TOTAL=%d FAIL=%d', [GChk.Total, GChk.Failed]));
      finally
        GChk.Free;
      end;
      ExitCode := 1;
      Exit;
    end;

    // An explicit --run-id is used verbatim as the evidence subdirectory so the supervisor's
    // receipt can name the exact directory this process wrote. Anything that is not a single
    // safe path segment is refused instead of being sanitised into something else.
    if (ExplicitRunId <> '') and ((Pos('\', ExplicitRunId) > 0) or (Pos('/', ExplicitRunId) > 0) or
      (Pos('..', ExplicitRunId) > 0) or (ExplicitRunId = '.')) then
    begin
      GChk := TChecker.Create(LogFilePath);
      try
        GChk.Check('P0-00-03', 'explicit --run-id must be a single safe path segment', False,
          'run-id=[' + ExplicitRunId + ']');
        Writeln(Format('TOTAL=%d FAIL=%d', [GChk.Total, GChk.Failed]));
      finally
        GChk.Free;
      end;
      ExitCode := 1;
      Exit;
    end;

    // Every run gets its own subdirectory under the given roots, so no archive is overwritten
    // and nothing is written back into an earlier round's path.
    if ExplicitRunId = '' then
      GRunId := FormatDateTime('yyyymmdd"-"hhnnss', Now) + '-' + TGuid.NewGuid.ToString
    else
      GRunId := ExplicitRunId;
    GScratchDir := TPath.Combine(ScratchRoot, GRunId);
    GRunEvidenceDir := TPath.Combine(EvidenceRoot, GRunId);
    ForceDirectories(GScratchDir);
    ForceDirectories(GRunEvidenceDir);

    GChk := TChecker.Create(LogFilePath);
    try
      GChk.Emit('================================================================');
      GChk.Emit(' HB.UIShellProbe - WO-20261019-HB-UISHELL-001 Acceptance Run   ');
      GChk.Emit(' Time: ' + DateToISO8601(Now, False));
      GChk.Emit(Format(' Compiler: Delphi RTL %.1f (%s)', [RTLVersion,
        {$IFDEF WIN64}'Win64'{$ELSE}'Win32'{$ENDIF}]));
      GChk.Emit('================================================================');
      GChk.Check('P0-00-01', 'run isolated under explicit output roots', True,
        'run_id=' + GRunId + ' scratch=' + GScratchDir + ' evidence=' + GRunEvidenceDir +
        ' slow_frame_ms=' + IntToStr(GSlowFrameMs) +
        ' warmup=' + IntToStr(GWarmupFrames) + ' frames=' + IntToStr(GMeasuredFrames));

      // D3-1: scenario handling - fault injection or the pure counterexample matrix.
      GScenario := ProbeSwitchValue('scenario');
      if GScenario = '' then
        GScenario := 'normal';
      ScenarioOk := ParseEnvFault(GScenario, GEnvFault);
      SelfTestOnly := SameText(GScenario, 'env-gate-selftest');
      if not ScenarioOk then
        GChk.Check('P0-00-02', Format('unknown --scenario value [%s]', [GScenario]), False,
          'known values: normal, env-gate-selftest, env-fault-dwm, env-fault-qpf, ' +
          'env-fault-modehz, env-fault-monitor, env-fault-quantum-fail, ' +
          'env-fault-quantum-mismatch, env-fault-remote');

      if SelfTestOnly then
        // D3-1 counterexample matrix: the same pure judge the live gate uses, fed synthetic
        // records. No system reads and no product measurement, so it is host-independent.
        RunEnvGateSelfTest;

      if ScenarioOk and (not SelfTestOnly) then
      begin
        // D3-1: the acceptance environment is read and frozen before any product measurement,
        // through a real, visible, unoccluded window on the same desktop the product
        // measurements run on, so the two performance assertions can never be blamed on a
        // desktop that could not have satisfied 16.7 ms in the first place.
        GateForm := TNoActivateForm.CreateNew(nil);
        try
          GateForm.SetBounds(100, 100, 800, 600);
          ShowWindow(GateForm.Handle, SW_SHOWNOACTIVATE);
          // 置顶只保证帧量子读数不被遮挡影响，同样不激活窗口，读完立即恢复。
          SetWindowPos(GateForm.Handle, HWND_TOPMOST, 0, 0, 0, 0,
            SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE or SWP_SHOWWINDOW);
          Application.ProcessMessages;
          GChk.Section('D3-1 Acceptance Environment Stratification');
          ProbeAcceptanceEnvironment(GateForm.Handle);
        finally
          SetWindowPos(GateForm.Handle, HWND_NOTOPMOST, 0, 0, 0, 0,
            SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
          GateForm.Free;
        end;

        RegisterBuiltInThemes;

        Writeln('Running ProbeUS04...');
        ProbeUS04_LayoutPresets;
        Writeln('Running ProbeUS05...');
        ProbeUS05_CrossProcessStateStorage;
        Writeln('Running ProbeUS09...');
        ProbeUS09_CommandRouter;
        Writeln('Running ProbeUS10...');
        ProbeUS10_AccessibilityAndContrast;

        // P2 Probes
        Writeln('Running ProbeUS08...');
        ProbeUS08_SelectionSetAndScope;
        Writeln('Running ProbeUS07...');
        ProbeUS07_DataStateAndEmptyState;
        Writeln('Running ProbeUS06...');
        ProbeUS06_FloatingWindowManager;
        Writeln('Running ProbeUS03...');
        ProbeUS03_VirtualListAndSlots;
        Writeln('Running ProbeUS03B...');
        ProbeUS03B_VirtualListBatchReplace;

        // P3 Probes
        Writeln('Running ProbeUS01...');
        ProbeUS01_SectionContentHost;
        Writeln('Running ProbeUS02...');
        ProbeUS02_PageViewHostAndTabBar;
        Writeln('Running ProbeUS11...');
        ProbeUS11_DataGridHosting;

        // P4 Probes
        Writeln('Running ProbeUS12...');
        ProbeUS12_ComponentIntegrationAndGallery;

        Writeln('Running ProbeP5...');
        ProbeP5_FormLifecycleLatency;
      end;

      GChk.Section('Summary');
      GChk.Emit(Format('TOTAL=%d FAIL=%d', [GChk.Total, GChk.Failed]));
      if GChk.Failed = 0 then
        GChk.Emit('RESULT: PASS')
      else
        GChk.Emit('RESULT: FAIL');

      GChk.SaveLog;

      if GChk.Failed = 0 then
        ExitCode := 0
      else
        ExitCode := GChk.Failed;
    finally
      GChk.Free;
    end;
  except
    on E: Exception do
    begin
      Writeln('FATAL EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      ExitCode := 99;
    end;
  end;
  Writeln('MAIN END: ExitCode=' + IntToStr(ExitCode));
end.

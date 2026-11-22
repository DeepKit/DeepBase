{ ============================================================================
  DeepBase.AutoFix

  Single public entry point for the AutoFix runtime. Wraps the four core
  units (ErrorRecorder, ScenarioRunner, HealthSignal, SelfTerminator) so
  application code only needs:

    AutoFix.Install;                 // before Application.Initialize
    AutoFix.RegisterScenario(...);   // any time after Install
    AutoFix.NotifyShellShown;        // after AfterShellShown / OnShow
    AutoFix.ConfirmSelfTermination('MyApp:updater'); // only if the host
        // accepts that fatal scenarios Halt this process (termination gate
        // lives in SelfTerminator); without it AutoFix records but never exits.

  When --autofix-mode is absent from the command line, every facade method
  is a cheap no-op and zero files are written.

  See: design v2.0 §3.5
  ============================================================================ }

unit DeepBase.AutoFix;

interface

uses
  System.Classes,
  DeepBase.AutoFix.ScenarioRunner;

type
  TAutoFixScenarioProc = TScenarioProc;

  AutoFix = class sealed
  public
    /// <summary>Parses --autofix-* command line, installs L2 ExceptProc and
    /// initializes the scenario runner. Idempotent.</summary>
    class procedure Install; static;
    /// <summary>Register a named scenario callback.</summary>
    class procedure RegisterScenario(const AName: string;
      AProc: TScenarioProc); static;
    /// <summary>Call after the main shell is fully shown. Writes
    /// health-signal.json and queues scenario execution to the next idle
    /// frame so the UI thread is not blocked.</summary>
    class procedure NotifyShellShown; static;
    /// <summary>True when --autofix-mode is on the command line.</summary>
    class function Active: Boolean; static;
    /// <summary>True once the global crash guard is installed. A GUI host is
    /// guarded during unit initialization (before FMX), so by the time the
    /// .dpr's begin block runs this must already be True. Logged at bootstrap
    /// as proof that the guard covers the unit-initialization phase.</summary>
    class function GuardInstalled: Boolean; static;
    /// <summary>Write the loaded-module manifest next to crash-stacks.jsonl so
    /// the raw addresses a crash record contains can be resolved offline.
    /// Safe context only: call once the module set has settled (after
    /// Application.Initialize). No-op when the dumper is not active.</summary>
    class procedure WriteModuleManifest; static;
    /// <summary>Host opt-in for SelfTerminator's fatal path (exit-reason.json
    /// + Halt 2). --autofix-mode alone never terminates the process; the
    /// ASource names the confirming component for the audit trail.</summary>
    class procedure ConfirmSelfTermination(const ASource: string); static;
  end;

implementation

uses
  System.SysUtils,
  DeepBase.AutoFix.ErrorRecorder,
  DeepBase.AutoFix.HealthSignal,
  DeepBase.AutoFix.SelfTerminator,
  DeepBase.AutoFix.CrashDumper;

{ AutoFix }

class procedure AutoFix.Install;
begin
  TAutoFixErrorRecorder.Install;
  TAutoFixCrashDumper.Install;
  // WO-20261031-AUTOFIX-DIFF：ExceptProc 终止路径的最小记录写者由 facade
  // 接线——ErrorRecorder 不得 import CrashDumper（后者已 import 它，
  // 反向即循环单元引用）。
  TAutoFixErrorRecorder.SetUnhandledRecordWriter(WriteUnhandledRecordRawForHandler);
  TAutoFixScenarioRunner.Initialize;
end;

class procedure AutoFix.RegisterScenario(const AName: string;
  AProc: TScenarioProc);
begin
  TAutoFixScenarioRunner.RegisterScenario(AName, AProc);
end;

class procedure AutoFix.NotifyShellShown;
begin
  if not TAutoFixErrorRecorder.Active then Exit;

  TAutoFixHealthSignal.Emit;

  // BIZ-R3-014 FIX: Use TThread.Queue instead of TThread.ForceQueue to ensure
  // the scenario runner executes on the main thread. ForceQueue uses the thread
  // pool, and if TAutoFixScenarioRunner.Run calls Halt (via HandleFatal),
  // non-main-thread Halt can cause incomplete process cleanup.
  TThread.ForceQueue(nil,
    procedure
    begin
      TAutoFixScenarioRunner.Run;
    end);
end;

class function AutoFix.Active: Boolean;
begin
  Result := TAutoFixErrorRecorder.Active;
end;

class function AutoFix.GuardInstalled: Boolean;
begin
  Result := TAutoFixErrorRecorder.Installed;
end;

class procedure AutoFix.WriteModuleManifest;
begin
  TAutoFixCrashDumper.WriteModuleManifest;
end;

class procedure AutoFix.ConfirmSelfTermination(const ASource: string);
begin
  TAutoFixSelfTerminator.ConfirmTermination(ASource);
end;

initialization
  // Install during unit initialization, not from the .dpr's begin block.
  //
  // A .dpr's first statement still runs *after* every unit listed in the program
  // has been initialized, so a .dpr-level Install leaves the whole unit
  // initialization phase -- FMX, FireDAC, the app's own forms and frames --
  // running with the RTL's default System.ExceptProc. An exception raised
  // there reaches ShowException, whose non-console branch builds a modal
  // MessageBox, which is exactly the loader-lock deadlock chain
  // WO-20261028-CRASH-013 documents. Those launches left no Bootstrap log line
  // and no stack, which is why the crash looked like it "moved around".
  //
  // This unit must be listed before FMX in the host's uses clause for the
  // window to actually close; DeepSync.dpr does that.
  //
  // Only GUI hosts install here. The MessageBox path above exists only in the
  // non-console branch of ShowException, so a console host gains nothing and a
  // test runner would get its global ExceptProc replaced by a library unit it
  // is trying to test in isolation.
  if not IsConsole then
    AutoFix.Install;

end.

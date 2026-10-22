{ ============================================================================
  HB.JudgeProbe.Types - shared checker and paths for HB.JudgeProbe

  R4-H structural split: the probe program passed the 2000-line review
  threshold. The result checker and the probe's runtime paths are shared by
  the main program and by HB.JudgeProbe.Rework, so they live in their own unit.
  ============================================================================ }

unit HB.JudgeProbe.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  DeepBase.EHAI.Types,
  DeepBase.Judge.Types;

type
  TChecker = class
  private
    FTotal: Integer;
    FFailed: Integer;
    FLines: TStringList;
  public
    /// Raw log line. Public because the main program emits its own summary
    /// lines across the unit boundary (R5-A: E2361 private symbol access).
    procedure Emit(const ALine: string);
    constructor Create;
    destructor Destroy; override;
    procedure Check(const AId, ADesc: string; AOk: Boolean; const ADetail: string = '');
    procedure Section(const ATitle: string);
    procedure Note(const ALine: string);
    procedure FlushToFile(const APath: string);
    property Failed: Integer read FFailed;
    property Total: Integer read FTotal;
  end;

var
  /// Core source directory the static checks read from (set by the program).
  GCoreDir: string;
  /// Output directory the probe mirrors its log into (set by the program).
  GOutDir: string;

type
  /// R8-B: the explicit owner of the helper objects a probe reader touched.
  ///
  /// The E12/R3E fixtures create a reader thread plus the service and events it
  /// reads. Ownership used to be implicit and, on timeout, simply abandoned to
  /// process exit. This class makes ownership explicit and gives every path a
  /// real return route:
  ///   - normal completion: ReleaseNow frees everything immediately;
  ///   - timeout: DeferToTimeoutHandover starts a bounded reaper that frees the
  ///     objects the moment the reader eventually finishes, so a late reader is
  ///     still reclaimed instead of leaking;
  ///   - exception before the reader exists: ReleaseNow frees what was created.
  /// The reader is never freed under a running thread: every free goes through
  /// the same join-then-free order.
  TProbeResourceOwner = class
  private
    FService: TObject;
    FEventA: TObject;
    FEventB: TObject;
    FReader: TThread;
    FFreedCount: Integer;
    FHandedOver: Boolean;
    FReaper: TThread;
    procedure FreeAll;
  public
    constructor Create(AService, AEventA, AEventB: TObject);
    destructor Destroy; override;
    /// Registers the reader thread created by the fixture callback.
    procedure AttachReader(AReader: TThread);
    /// Frees everything, joining the reader first. Safe to call more than once.
    procedure ReleaseNow;
    /// Hands a still-running reader and its objects to a bounded reaper thread
    /// that frees them when the reader finishes. Returns False when no reader
    /// was created (nothing to defer) or the objects were already released.
    function DeferToTimeoutHandover: Boolean;
    /// Number of helper objects actually freed so far (0..3).
    property FreedCount: Integer read FFreedCount;
    property HandedOver: Boolean read FHandedOver;
    /// The registered reader, or nil when the fixture never created one.
    property Reader: TThread read FReader;
    /// Called by the reaper once the late reader finished: frees everything and
    /// then frees this owner. This is the deferred path's single return point.
    procedure FinishHandover;
  end;

/// Shared request fixtures used by the probe and the rework tests.
function Ctx(const AContextId, ATitle, AObjectRef, AScope, AAuthority: string;
  const AStep: string = 'step-1'): TEhaiContextBinding;
function Q(const AQuestionId: string): TDbJudgeQuestionRef;
function InRef(const AObjectRef, AVersionToken, ASnapshotId: string): TDbJudgeInputRef;
function Req(const ARequestId, AQuestionId, AObjectRef, AVersionToken: string;
  const AContext: TEhaiContextBinding): TDbJudgeRequest;

implementation

{ TProbeResourceOwner }

constructor TProbeResourceOwner.Create(AService, AEventA, AEventB: TObject);
begin
  inherited Create;
  FService := AService;
  FEventA := AEventA;
  FEventB := AEventB;
  FReader := nil;
  FFreedCount := 0;
  FHandedOver := False;
  FReaper := nil;
end;

destructor TProbeResourceOwner.Destroy;
begin
  // A handed-over owner must NOT be freed by its creator: the reaper still
  // needs it to reclaim a late reader. Nothing to do here in that case -- the
  // reaper owns the remainder of this object's life.
  if FHandedOver then
  begin
    inherited;
    Exit;
  end;
  // R9-A: the reaper is created with FreeOnTerminate = True, so it releases
  // ITSELF when it finishes. Nobody may join it -- and in particular the owner
  // must never call FReaper.WaitFor from FinishHandover, which runs ON the
  // reaper: that self-join blocked forever (the RTL work-thread WaitFor is an
  // infinite WaitForSingleObject). The stale handle is simply dropped.
  FReaper := nil;
  // Anything not yet released at this point is released by the owner itself:
  // destruction is the final return route. Safe on the reaper too -- the reader
  // it would join is already finished by definition.
  ReleaseNow;
  inherited;
end;

procedure TProbeResourceOwner.AttachReader(AReader: TThread);
begin
  FReader := AReader;
end;

procedure TProbeResourceOwner.FinishHandover;
begin
  // Join the late reader first: nothing is freed under a running thread.
  FreeAll;
  // The owner now holds nothing; clear the hand-over flag so the destructor
  // runs its normal (now no-op) final cleanup, and free the owner itself. This
  // is the deferred path's single return point.
  FHandedOver := False;
  Free;
end;

procedure TProbeResourceOwner.FreeAll;
begin
  // Join-then-free order: the reader is only freed once it has finished.
  if Assigned(FReader) then
  begin
    FReader.WaitFor;
    FreeAndNil(FReader);
  end;
  if Assigned(FEventB) then
  begin
    FreeAndNil(FEventB);
    Inc(FFreedCount);
  end;
  if Assigned(FEventA) then
  begin
    FreeAndNil(FEventA);
    Inc(FFreedCount);
  end;
  if Assigned(FService) then
  begin
    FreeAndNil(FService);
    Inc(FFreedCount);
  end;
end;

procedure TProbeResourceOwner.ReleaseNow;
begin
  // Idempotent: once the objects are freed the fields are nil, so a second
  // call is a no-op. This covers all three paths -- normal completion, an
  // exception thrown before the reader existed (service/events already
  // allocated), and the deferred case after the reaper ran.
  FHandedOver := False;
  FreeAll;
end;

function TProbeResourceOwner.DeferToTimeoutHandover: Boolean;
var
  LOwner: TProbeResourceOwner;
begin
  Result := False;
  if FHandedOver or (not Assigned(FReader)) or (FFreedCount > 0) then
    Exit;
  FHandedOver := True;
  Result := True;
  // The reaper is the explicit owner of the deferred remainder: it joins the
  // late reader, then frees the reader, both events and the service.
  //
  // Lifetime: the reaper touches this owner, so the owner must outlive the
  // reaper. Destroy() joins FReaper BEFORE it does anything else, which means
  // the owner is still fully alive for every reaper access; a reaper that has
  // already finished is simply discarded. The reader itself is never freed
  // under a running thread -- the reaper joins it first.
  LOwner := Self;
  FReaper := TThread.CreateAnonymousThread(
    procedure
    var
      LDone: TProbeResourceOwner;
    begin
      LDone := LOwner;
      LDone.FinishHandover;
    end);
  // R9-A: the reaper releases ITSELF when it terminates. FreeOnTerminate=True
  // means the thread object is gone without anyone joining it, so the reaper's
  // own handle is returned on the normal and the late path alike -- releasing
  // the three resources was never the same thing as releasing the thread.
  FReaper.FreeOnTerminate := True;
  FReaper.Start;
end;

function Ctx(const AContextId, ATitle, AObjectRef, AScope, AAuthority: string;
  const AStep: string = 'step-1'): TEhaiContextBinding;
begin
  Result := TEhaiContextBinding.Create(AContextId, ATitle, AStep,
    AObjectRef, AScope, AAuthority);
end;

function Q(const AQuestionId: string): TDbJudgeQuestionRef;
begin
  Result := TDbJudgeQuestionRef.Create(AQuestionId, 'v1', 'crit-1');
end;

function InRef(const AObjectRef, AVersionToken, ASnapshotId: string): TDbJudgeInputRef;
begin
  Result := TDbJudgeInputRef.Create(AObjectRef, AVersionToken, ASnapshotId);
end;

function Req(const ARequestId, AQuestionId, AObjectRef, AVersionToken: string;
  const AContext: TEhaiContextBinding): TDbJudgeRequest;
begin
  Result := TDbJudgeRequest.Create(ARequestId, Q(AQuestionId), nil,
    InRef(AObjectRef, AVersionToken, 'snap-' + AObjectRef),
    AContext, 'judge-service', 5000);
end;


constructor TChecker.Create;
begin
  inherited Create;
  FTotal := 0;
  FFailed := 0;
  FLines := TStringList.Create;
end;

destructor TChecker.Destroy;
begin
  FLines.Free;
  inherited;
end;

procedure TChecker.Emit(const ALine: string);
begin
  Writeln(ALine);
  FLines.Add(ALine);
end;

procedure TChecker.Check(const AId, ADesc: string; AOk: Boolean; const ADetail: string);
begin
  Inc(FTotal);
  if not AOk then
    Inc(FFailed);
  if AOk then
    Emit(Format('[PASS] %-8s %s', [AId, ADesc]))
  else
    Emit(Format('[FAIL] %-8s %s | %s', [AId, ADesc, ADetail]));
  if ADetail <> '' then
    Emit(Format('       %-8s detail: %s', [AId, ADetail]));
end;

procedure TChecker.Section(const ATitle: string);
begin
  Emit('');
  Emit('== ' + ATitle + ' ==');
end;

procedure TChecker.Note(const ALine: string);
begin
  Emit('    note: ' + ALine);
end;

procedure TChecker.FlushToFile(const APath: string);
begin
  FLines.SaveToFile(APath, TEncoding.UTF8);
end;

end.

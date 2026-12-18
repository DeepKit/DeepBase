{ ============================================================================
  DeepBase.VCL.HB.ReconcileBinder - Win32 IME, Focus & WebView2 Lock Bridge

  Version: 1.0 (DEEPBASE-ICS-HB-V1, Delphi 13.1 on Win64)
  Description: Connects Win32 window messages, IMM32 composition probing, and
               WebView2 composition notifications to IHbReconcileLockController:
               - Paired LWnd := GetFocus -> ImmGetContext(LWnd) -> ImmReleaseContext
               - IMM_ERROR_NODATA (-1) treated strictly as idle (never false lock)
               - WM_KILLFOCUS clears source leases immediately (zero focus deadlock)
               - On-demand THbAnimationScheduler subscription (0% idle CPU, 0 TTimer)
  ============================================================================ }

unit DeepBase.VCL.HB.ReconcileBinder;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.Imm,
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  DeepBase.HB.Reconcile,
  DeepBase.VCL.HB.RenderInfra;

type
  THbVclReconcileBinder = class
  private
    FController: IHbReconcileLockController;
    FSourceId: string;
    FImeLease: IHbLockLease;
    FWebView2Lease: IHbLockLease;
    FPointerLease: IHbLockLease;
    FScrollLease: IHbLockLease;
    FImeMessageComposing: Boolean;
    FAnimHandle: Integer;
    FOnFlushReady: TNotifyEvent;

    procedure EnsureSchedulerActive;
    procedure StopSchedulerIfIdle;
    procedure OnFlushTick(ADeltaMs: Double);
    procedure SetImeLeaseActive(AActive: Boolean);
  public
    constructor Create(const AController: IHbReconcileLockController;
      const ASourceId: string = 'vcl.surface');
    destructor Destroy; override;

    class function ProbeFocusedControlImeComposing(
      AExpectedHandle: HWND = 0): Boolean; static;

    procedure HandleWindowMessage(const AMsg: TMessage;
      AControlHandle: HWND = 0);
    procedure ReleaseAllForFocusLoss;

    procedure NotifyWebView2Composition(AComposing: Boolean);
    procedure NotifyPointerSelecting(ASelecting: Boolean);
    procedure NotifyScrollDragging(ADragging: Boolean);
    procedure NotifyUserEditing;
    procedure RequestPendingFlushCheck;

    function IsImeComposing: Boolean;
    function IsSchedulerActive: Boolean;

    property Controller: IHbReconcileLockController read FController;
    property SourceId: string read FSourceId;
    property OnFlushReady: TNotifyEvent read FOnFlushReady write FOnFlushReady;
  end;

implementation

{ THbVclReconcileBinder }

constructor THbVclReconcileBinder.Create(
  const AController: IHbReconcileLockController; const ASourceId: string);
begin
  inherited Create;
  if AController = nil then
    raise EArgumentNilException.Create(
      'THbVclReconcileBinder requires a non-nil IHbReconcileLockController.');
  FController := AController;
  FSourceId := Trim(ASourceId);
  if FSourceId = '' then
    FSourceId := 'vcl.surface';
  FImeMessageComposing := False;
  FAnimHandle := 0;
end;

destructor THbVclReconcileBinder.Destroy;
begin
  if FAnimHandle <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimHandle);
    FAnimHandle := 0;
  end;
  ReleaseAllForFocusLoss;
  NotifyWebView2Composition(False);
  FController := nil;
  inherited Destroy;
end;

class function THbVclReconcileBinder.ProbeFocusedControlImeComposing(
  AExpectedHandle: HWND): Boolean;
var
  LWnd: HWND;
  LImc: HIMC;
  LCompBytes: LONG;
begin
  // Capture GetFocus once so ImmGetContext and ImmReleaseContext always pair on identical HWND
  LWnd := GetFocus;
  if LWnd = 0 then
    Exit(False);
  if (AExpectedHandle <> 0) and (LWnd <> AExpectedHandle) then
    Exit(False);

  LImc := ImmGetContext(LWnd);
  if LImc = 0 then
    Exit(False);
  try
    LCompBytes := ImmGetCompositionStringW(LImc, GCS_COMPSTR, nil, 0);
    // Treat IMM_ERROR_NODATA (-1), IMM_ERROR_GENERAL (-2), and 0 identically as idle
    Result := LCompBytes > 0;
  finally
    ImmReleaseContext(LWnd, LImc);
  end;
end;

procedure THbVclReconcileBinder.EnsureSchedulerActive;
begin
  if (FController = nil) or FController.IsDisposed then
    Exit;
  if not FController.HasAnyPending then
    Exit;
  if FAnimHandle = 0 then
    FAnimHandle := THbAnimationScheduler.Instance.Subscribe(OnFlushTick, 50.0);
end;

procedure THbVclReconcileBinder.StopSchedulerIfIdle;
begin
  if FAnimHandle = 0 then
    Exit;
  if (FController = nil) or FController.IsDisposed or (not FController.HasAnyPending) then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimHandle);
    FAnimHandle := 0;
  end;
end;

procedure THbVclReconcileBinder.OnFlushTick(ADeltaMs: Double);
var
  LNowTick: UInt64;
begin
  if (FController = nil) or FController.IsDisposed then
  begin
    StopSchedulerIfIdle;
    Exit;
  end;

  if not FController.HasAnyPending then
  begin
    StopSchedulerIfIdle;
    Exit;
  end;

  LNowTick := GetTickCount64;
  if FController.CanFlush(LNowTick) then
  begin
    if Assigned(FOnFlushReady) then
      FOnFlushReady(Self);
    StopSchedulerIfIdle;
  end;
end;

procedure THbVclReconcileBinder.SetImeLeaseActive(AActive: Boolean);
begin
  if (FController = nil) or FController.IsDisposed then
  begin
    FImeLease := nil;
    Exit;
  end;

  if AActive then
  begin
    if (FImeLease = nil) or (not FImeLease.IsActive) then
      FImeLease := FController.AcquireLock(FSourceId, hlfImeComposing);
  end
  else
  begin
    if FImeLease <> nil then
    begin
      FImeLease.ReleaseLease;
      FImeLease := nil;
    end;
    EnsureSchedulerActive;
  end;
end;

procedure THbVclReconcileBinder.HandleWindowMessage(const AMsg: TMessage;
  AControlHandle: HWND);
var
  LCompActive: Boolean;
begin
  case AMsg.Msg of
    WM_IME_STARTCOMPOSITION:
    begin
      FImeMessageComposing := True;
      SetImeLeaseActive(True);
    end;

    WM_IME_COMPOSITION:
    begin
      LCompActive := ProbeFocusedControlImeComposing(AControlHandle);
      if LCompActive then
      begin
        FImeMessageComposing := True;
        SetImeLeaseActive(True);
      end
      else if FImeMessageComposing and ((AMsg.LParam and GCS_RESULTSTR) <> 0) and
              ((AMsg.LParam and GCS_COMPSTR) = 0) then
      begin
        FImeMessageComposing := False;
        SetImeLeaseActive(False);
      end;
    end;

    WM_IME_ENDCOMPOSITION:
    begin
      FImeMessageComposing := False;
      SetImeLeaseActive(False);
    end;

    WM_KILLFOCUS:
      ReleaseAllForFocusLoss;
  end;
end;

procedure THbVclReconcileBinder.ReleaseAllForFocusLoss;
begin
  FImeMessageComposing := False;
  if FImeLease <> nil then
  begin
    FImeLease.ReleaseLease;
    FImeLease := nil;
  end;
  if FPointerLease <> nil then
  begin
    FPointerLease.ReleaseLease;
    FPointerLease := nil;
  end;
  if FScrollLease <> nil then
  begin
    FScrollLease.ReleaseLease;
    FScrollLease := nil;
  end;
  if (FController <> nil) and (not FController.IsDisposed) then
    FController.ReleaseSourceLocks(FSourceId);
  EnsureSchedulerActive;
end;

procedure THbVclReconcileBinder.NotifyWebView2Composition(AComposing: Boolean);
begin
  if (FController = nil) or FController.IsDisposed then
  begin
    FWebView2Lease := nil;
    Exit;
  end;

  if AComposing then
  begin
    if (FWebView2Lease = nil) or (not FWebView2Lease.IsActive) then
      FWebView2Lease := FController.AcquireLock(FSourceId + ':webview2', hlfImeComposing);
  end
  else
  begin
    if FWebView2Lease <> nil then
    begin
      FWebView2Lease.ReleaseLease;
      FWebView2Lease := nil;
    end;
    EnsureSchedulerActive;
  end;
end;

procedure THbVclReconcileBinder.NotifyPointerSelecting(ASelecting: Boolean);
begin
  if (FController = nil) or FController.IsDisposed then
  begin
    FPointerLease := nil;
    Exit;
  end;
  if ASelecting then
  begin
    if (FPointerLease = nil) or (not FPointerLease.IsActive) then
      FPointerLease := FController.AcquireLock(FSourceId, hlfPointerSelecting);
  end
  else if FPointerLease <> nil then
  begin
    FPointerLease.ReleaseLease;
    FPointerLease := nil;
    EnsureSchedulerActive;
  end;
end;

procedure THbVclReconcileBinder.NotifyScrollDragging(ADragging: Boolean);
begin
  if (FController = nil) or FController.IsDisposed then
  begin
    FScrollLease := nil;
    Exit;
  end;
  if ADragging then
  begin
    if (FScrollLease = nil) or (not FScrollLease.IsActive) then
      FScrollLease := FController.AcquireLock(FSourceId, hlfScrollDragging);
  end
  else if FScrollLease <> nil then
  begin
    FScrollLease.ReleaseLease;
    FScrollLease := nil;
    EnsureSchedulerActive;
  end;
end;

procedure THbVclReconcileBinder.NotifyUserEditing;
begin
  if (FController = nil) or FController.IsDisposed then
    Exit;
  FController.NotifyEditorDirty(GetTickCount64);
  EnsureSchedulerActive;
end;

procedure THbVclReconcileBinder.RequestPendingFlushCheck;
begin
  EnsureSchedulerActive;
end;

function THbVclReconcileBinder.IsImeComposing: Boolean;
begin
  Result := FImeMessageComposing or
            ((FImeLease <> nil) and FImeLease.IsActive) or
            ((FWebView2Lease <> nil) and FWebView2Lease.IsActive);
end;

function THbVclReconcileBinder.IsSchedulerActive: Boolean;
begin
  Result := FAnimHandle <> 0;
end;

end.

{ 1. 复用检查：现有最近邻是 DeepBase/VCL/DeepBase.VCL.HB.ReconcileBinder.pas:THbVclReconcileBinder 与 DeepBase/Core/DeepBase.HB.Reconcile.pas:IHbReconcileLockController（实际读取）。
  2. 不复用理由：VCL 版本依赖 Winapi.Imm / Win32 消息循环 / Vcl.Controls，无法跨平台用于 FMX；需基于 FMX IFMXTextService / ITextInput.HasMarkedText 的独立桥接器，保持零空闲 TTimer。
  3. 落位：DeepBase/FMX/ 既有 Layout 条目（同级 DeepBase.FMX.HB.Controls.pas / Choice.pas）。 }

unit DeepBase.FMX.HB.ReconcileBinder;

interface

uses
  System.SysUtils,
  System.Classes,
  FMX.Types,
  FMX.Controls,
  FMX.Platform,
  FMX.Text,
  DeepBase.HB.Reconcile;

type
  /// <summary>
  /// FMX bridge connecting IFMXTextService / ITextInput IME composition state
  /// (HasMarkedText), focus-exit cleanup, pointer selection, scroll dragging,
  /// and WebView composition notifications to IHbReconcileLockController with
  /// zero idle TTimer polling.
  /// </summary>
  THbFmxReconcileBinder = class
  private
    FController: IHbReconcileLockController;
    FSourceId: string;
    FImeLease: IHbLockLease;
    FWebViewLease: IHbLockLease;
    FPointerLease: IHbLockLease;
    FScrollLease: IHbLockLease;
    FImeComposing: Boolean;
    FFlushPending: Boolean;
    FOnFlushReady: TNotifyEvent;

    procedure SetImeLeaseActive(AActive: Boolean);
    procedure EvaluateFlushReady;
    class function CurrentTickMs: UInt64; static;
  public
    constructor Create(const AController: IHbReconcileLockController;
      const ASourceId: string = 'fmx.surface');
    destructor Destroy; override;

    class function ProbeTextServiceHasMarkedText(
      const AControl: TFmxObject): Boolean; static;
    class function ProbePlatformImeMarkedText: Boolean; static;

    procedure BindFocusedControl(const AControl: TFmxObject);
    procedure NotifyImeComposition(AComposing: Boolean);
    procedure NotifyWebViewComposition(AComposing: Boolean);
    procedure NotifyPointerSelecting(ASelecting: Boolean);
    procedure NotifyScrollDragging(ADragging: Boolean);
    procedure NotifyUserEditing;
    procedure ReleaseAllForFocusLoss;
    procedure RequestPendingFlushCheck;

    function IsImeComposing: Boolean;
    function IsWebViewComposing: Boolean;
    function IsPointerSelecting: Boolean;
    function IsScrollDragging: Boolean;
    function HasFlushPending: Boolean;

    property Controller: IHbReconcileLockController read FController;
    property SourceId: string read FSourceId;
    property OnFlushReady: TNotifyEvent read FOnFlushReady write FOnFlushReady;
  end;

implementation

{ THbFmxReconcileBinder }

constructor THbFmxReconcileBinder.Create(
  const AController: IHbReconcileLockController; const ASourceId: string);
begin
  inherited Create;
  if AController = nil then
    raise EArgumentNilException.Create(
      'THbFmxReconcileBinder requires a non-nil IHbReconcileLockController.');
  FController := AController;
  FSourceId := Trim(ASourceId);
  if FSourceId = '' then
    FSourceId := 'fmx.surface';
  FImeComposing := False;
  FFlushPending := False;
end;

destructor THbFmxReconcileBinder.Destroy;
begin
  ReleaseAllForFocusLoss;
  NotifyWebViewComposition(False);
  FController := nil;
  inherited Destroy;
end;

class function THbFmxReconcileBinder.CurrentTickMs: UInt64;
begin
  Result := TThread.GetTickCount64;
end;

class function THbFmxReconcileBinder.ProbeTextServiceHasMarkedText(
  const AControl: TFmxObject): Boolean;
var
  LTextInput: ITextInput;
  LSvc: TTextService;
begin
  Result := False;
  if AControl = nil then
    Exit;
  if Supports(AControl, ITextInput, LTextInput) then
  begin
    LSvc := LTextInput.GetTextService;
    if LSvc <> nil then
      Result := LSvc.HasMarkedText;
  end;
end;

class function THbFmxReconcileBinder.ProbePlatformImeMarkedText: Boolean;
var
  LPlatformSvc: IFMXTextService;
begin
  Result := False;
  if TPlatformServices.Current.SupportsPlatformService(IFMXTextService, LPlatformSvc) then
  begin
    // Existence of platform text service is checked; actual composition state is
    // strictly queried via focused control ITextInput.GetTextService.HasMarkedText
    // to avoid false-positive idle locks.
    Result := False;
  end;
end;

procedure THbFmxReconcileBinder.SetImeLeaseActive(AActive: Boolean);
begin
  if (FController = nil) or FController.IsDisposed then
    Exit;
  if AActive then
  begin
    if FImeLease = nil then
      FImeLease := FController.AcquireLock(FSourceId + '.ime', hlfImeComposing);
  end
  else
  begin
    if FImeLease <> nil then
    begin
      FImeLease.ReleaseLease;
      FImeLease := nil;
    end;
    EvaluateFlushReady;
  end;
end;

procedure THbFmxReconcileBinder.EvaluateFlushReady;
var
  LNow: UInt64;
begin
  if (FController = nil) or FController.IsDisposed then
  begin
    FFlushPending := False;
    Exit;
  end;
  if not FController.HasAnyPending then
  begin
    FFlushPending := False;
    Exit;
  end;
  LNow := CurrentTickMs;
  if FController.CanFlush(LNow) then
  begin
    FFlushPending := False;
    if Assigned(FOnFlushReady) then
      FOnFlushReady(Self);
  end
  else
    FFlushPending := True;
end;

procedure THbFmxReconcileBinder.BindFocusedControl(const AControl: TFmxObject);
var
  LMarked: Boolean;
begin
  LMarked := ProbeTextServiceHasMarkedText(AControl);
  NotifyImeComposition(LMarked);
end;

procedure THbFmxReconcileBinder.NotifyImeComposition(AComposing: Boolean);
begin
  FImeComposing := AComposing;
  SetImeLeaseActive(AComposing);
end;

procedure THbFmxReconcileBinder.NotifyWebViewComposition(AComposing: Boolean);
begin
  if (FController = nil) or FController.IsDisposed then
    Exit;
  if AComposing then
  begin
    if FWebViewLease = nil then
      FWebViewLease := FController.AcquireLock(FSourceId + '.webview', hlfImeComposing);
  end
  else
  begin
    if FWebViewLease <> nil then
    begin
      FWebViewLease.ReleaseLease;
      FWebViewLease := nil;
    end;
    EvaluateFlushReady;
  end;
end;

procedure THbFmxReconcileBinder.NotifyPointerSelecting(ASelecting: Boolean);
begin
  if (FController = nil) or FController.IsDisposed then
    Exit;
  if ASelecting then
  begin
    if FPointerLease = nil then
      FPointerLease := FController.AcquireLock(FSourceId + '.pointer', hlfPointerSelecting);
  end
  else
  begin
    if FPointerLease <> nil then
    begin
      FPointerLease.ReleaseLease;
      FPointerLease := nil;
    end;
    EvaluateFlushReady;
  end;
end;

procedure THbFmxReconcileBinder.NotifyScrollDragging(ADragging: Boolean);
begin
  if (FController = nil) or FController.IsDisposed then
    Exit;
  if ADragging then
  begin
    if FScrollLease = nil then
      FScrollLease := FController.AcquireLock(FSourceId + '.scroll', hlfScrollDragging);
  end
  else
  begin
    if FScrollLease <> nil then
    begin
      FScrollLease.ReleaseLease;
      FScrollLease := nil;
    end;
    EvaluateFlushReady;
  end;
end;

procedure THbFmxReconcileBinder.NotifyUserEditing;
begin
  if (FController = nil) or FController.IsDisposed then
    Exit;
  FController.NotifyEditorDirty(CurrentTickMs);
  FFlushPending := FController.HasAnyPending;
end;

procedure THbFmxReconcileBinder.ReleaseAllForFocusLoss;
begin
  FImeComposing := False;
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
  begin
    FController.ReleaseSourceLocks(FSourceId + '.ime');
    FController.ReleaseSourceLocks(FSourceId + '.pointer');
    FController.ReleaseSourceLocks(FSourceId + '.scroll');
    EvaluateFlushReady;
  end
  else
    FFlushPending := False;
end;

procedure THbFmxReconcileBinder.RequestPendingFlushCheck;
begin
  EvaluateFlushReady;
end;

function THbFmxReconcileBinder.IsImeComposing: Boolean;
begin
  Result := FImeComposing or (FImeLease <> nil);
end;

function THbFmxReconcileBinder.IsWebViewComposing: Boolean;
begin
  Result := FWebViewLease <> nil;
end;

function THbFmxReconcileBinder.IsPointerSelecting: Boolean;
begin
  Result := FPointerLease <> nil;
end;

function THbFmxReconcileBinder.IsScrollDragging: Boolean;
begin
  Result := FScrollLease <> nil;
end;

function THbFmxReconcileBinder.HasFlushPending: Boolean;
begin
  Result := FFlushPending;
end;

end.

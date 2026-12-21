unit DeepBase.Desktop.Actor.InputWin32;

{ ============================================================================
  DeepBase.Desktop.Actor.InputWin32 - DesktopActor Win32 Input Device Adapter

  Description: Bridges DeepBase.Platform.Win32.Input (TWin32InputDriver) into
               IDesktopInputDevice while keeping DeepBasePlatform free of any
               dependency on DeepBaseDesktopActor.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Types,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.ClipboardGuard,
  DeepBase.Platform.Win32.Input,
  DeepBase.Desktop.Actor.Types;

type
  IDesktopInputTargetBindable = interface
    ['{2C7D9E14-5A8B-43F1-B204-8E6F1A9C3D05}']
    procedure BindTargetWindow(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
  end;

  IDesktopInputGeometryBindable = interface
    ['{2C7D9E14-5A8B-43F1-B204-8E6F1A9C3D06}']
    procedure BindGeometryWindow(AGeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
    procedure BindLiveForegroundGate(ARequire: Boolean);
  end;

  TWin32DesktopInputDevice = class(TInterfacedObject, IDesktopInputDevice,
    IDesktopInputDeviceEx, IDesktopInputTargetBindable, IDesktopInputGeometryBindable)
  private
    FDriver: TWin32InputDriver;
    FOwnsDriver: Boolean;
    FGeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF};
    FRequireLiveForeground: Boolean;
    FLastOutcome: TWin32InputOutcome;
    FLastDispatchState: TGuiDispatchState;
    FLastError: string;
    function RecordOutcome(AOutcome: TWin32InputOutcome): TGuiGateVerdict;
  public
    constructor Create(ADriver: TWin32InputDriver = nil;
      AOwnsDriver: Boolean = False);
    destructor Destroy; override;

    procedure BindTargetWindow(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
    procedure BindGeometryWindow(AGeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
    procedure BindLiveForegroundGate(ARequire: Boolean);
    function MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
    function MoveAndLeftClickEx(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>; AFrameRootHwnd: HWND;
      const AClientScreenRectPx, ALocatedRectPx: TRect;
      out ADispatchState: TGuiDispatchState): TGuiGateVerdict;
    function GetLastDispatchState: TGuiDispatchState;
    function HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
    function SendUnicodeText(const AText: string): TGuiGateVerdict;
    function PasteWithGuard(const AText: string; const AGuard: IClipboardGuard;
      ARestoreDelayMs: Cardinal = 200): TGuiGateVerdict;
    function SendShortcut(const AVkModifiers: TArray<Word>;
      AKey: Word): TGuiGateVerdict;

    property Driver: TWin32InputDriver read FDriver;
    property LastOutcome: TWin32InputOutcome read FLastOutcome;
    property LastDispatchState: TGuiDispatchState read FLastDispatchState;
    property LastError: string read FLastError;
  end;

function MapWin32InputOutcomeToVerdict(AOutcome: TWin32InputOutcome): TGuiGateVerdict;
function MapWin32DispatchPhase(APhase: TWin32DispatchPhase): TGuiDispatchState;

implementation

function MapWin32InputOutcomeToVerdict(
  AOutcome: TWin32InputOutcome): TGuiGateVerdict;
begin
  case AOutcome of
    wioOk:                Result := gvOk;
    wioUipiBlocked:       Result := gvUipiBlocked;
    wioAborted:           Result := gvWindowOccluded;
    wioOutOfBounds:       Result := gvGeometryOutOfBounds;
    wioUserInterrupted:   Result := gvUserInterrupted;
    wioDispatchUncertain: Result := gvCommitUncertain;
  else
    Result := gvInputDispatchFailed;
  end;
end;

function MapWin32DispatchPhase(APhase: TWin32DispatchPhase): TGuiDispatchState;
begin
  case APhase of
    wdpDispatchUncertain: Result := gdsDispatchUncertain;
    wdpDispatched:        Result := gdsDispatched;
  else
    Result := gdsNotDispatched;
  end;
end;

{ TWin32DesktopInputDevice }

constructor TWin32DesktopInputDevice.Create(ADriver: TWin32InputDriver;
  AOwnsDriver: Boolean);
begin
  inherited Create;
  if ADriver <> nil then
  begin
    FDriver := ADriver;
    FOwnsDriver := AOwnsDriver;
  end
  else
  begin
    FDriver := TWin32InputDriver.Create;
    FOwnsDriver := True;
  end;
  FLastOutcome := wioOk;
  FLastDispatchState := gdsNotDispatched;
  FLastError := '';
end;

destructor TWin32DesktopInputDevice.Destroy;
begin
  if FOwnsDriver then
    FreeAndNil(FDriver);
  inherited Destroy;
end;

function TWin32DesktopInputDevice.RecordOutcome(
  AOutcome: TWin32InputOutcome): TGuiGateVerdict;
begin
  FLastOutcome := AOutcome;
  FLastDispatchState := MapWin32DispatchPhase(FDriver.LastDispatchPhase);
  FLastError := FDriver.LastError;
  Result := MapWin32InputOutcomeToVerdict(AOutcome);
end;

procedure TWin32DesktopInputDevice.BindTargetWindow(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
begin
  FGeometryHwnd := 0;
  FRequireLiveForeground := False;
  FDriver.BindTargetWindow(ATargetHwnd);
end;

procedure TWin32DesktopInputDevice.BindGeometryWindow(
  AGeometryHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
begin
  FGeometryHwnd := AGeometryHwnd;
  FDriver.BindGeometryWindow(AGeometryHwnd);
end;

procedure TWin32DesktopInputDevice.BindLiveForegroundGate(ARequire: Boolean);
begin
  FRequireLiveForeground := ARequire;
end;

function TWin32DesktopInputDevice.MoveAndLeftClick(const AScreenPt: TPoint;
  AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
begin
  Result := RecordOutcome(FDriver.MoveAndLeftClick(AScreenPt, AHoverSettleMs, AAbortCheck));
end;

function TWin32DesktopInputDevice.MoveAndLeftClickEx(const AScreenPt: TPoint;
  AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>;
  AFrameRootHwnd: HWND; const AClientScreenRectPx, ALocatedRectPx: TRect;
  out ADispatchState: TGuiDispatchState): TGuiGateVerdict;
var
  LGuard: TWin32PreClickGuard;
  LPhase: TWin32DispatchPhase;
begin
  LGuard := Default(TWin32PreClickGuard);
  LGuard.FrameRootHwnd := AFrameRootHwnd;
  LGuard.GeometryHwnd := FGeometryHwnd;
  LGuard.ClientScreenRectPx := AClientScreenRectPx;
  LGuard.LocatedRectPx := ALocatedRectPx;
  LGuard.ClickPointPx := AScreenPt;
  LGuard.RequireLiveForeground := FRequireLiveForeground;
  LGuard.Enforced := (AFrameRootHwnd <> 0) or (not AClientScreenRectPx.IsEmpty) or FRequireLiveForeground;
  Result := RecordOutcome(
    FDriver.MoveAndLeftClickEx(AScreenPt, AHoverSettleMs, AAbortCheck, LGuard, LPhase));
  ADispatchState := MapWin32DispatchPhase(LPhase);
  FLastDispatchState := ADispatchState;
end;

function TWin32DesktopInputDevice.GetLastDispatchState: TGuiDispatchState;
begin
  Result := FLastDispatchState;
end;

function TWin32DesktopInputDevice.HoverMove(
  const AScreenPt: TPoint): TGuiGateVerdict;
begin
  Result := RecordOutcome(FDriver.HoverMove(AScreenPt));
end;

function TWin32DesktopInputDevice.SendUnicodeText(
  const AText: string): TGuiGateVerdict;
begin
  Result := RecordOutcome(FDriver.SendUnicodeText(AText));
end;

function TWin32DesktopInputDevice.PasteWithGuard(const AText: string;
  const AGuard: IClipboardGuard; ARestoreDelayMs: Cardinal): TGuiGateVerdict;
begin
  Result := RecordOutcome(FDriver.PasteWithGuard(AText, AGuard, ARestoreDelayMs));
end;

function TWin32DesktopInputDevice.SendShortcut(const AVkModifiers: TArray<Word>;
  AKey: Word): TGuiGateVerdict;
begin
  Result := RecordOutcome(FDriver.SendShortcut(AVkModifiers, AKey));
end;

end.

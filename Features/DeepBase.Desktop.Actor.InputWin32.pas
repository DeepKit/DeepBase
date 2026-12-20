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

  TWin32DesktopInputDevice = class(TInterfacedObject, IDesktopInputDevice,
    IDesktopInputTargetBindable)
  private
    FDriver: TWin32InputDriver;
    FOwnsDriver: Boolean;
    FLastOutcome: TWin32InputOutcome;
    FLastError: string;
    function RecordOutcome(AOutcome: TWin32InputOutcome): TGuiGateVerdict;
  public
    constructor Create(ADriver: TWin32InputDriver = nil;
      AOwnsDriver: Boolean = False);
    destructor Destroy; override;

    procedure BindTargetWindow(ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
    function MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
    function HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
    function SendUnicodeText(const AText: string): TGuiGateVerdict;
    function PasteWithGuard(const AText: string; const AGuard: IClipboardGuard;
      ARestoreDelayMs: Cardinal = 200): TGuiGateVerdict;
    function SendShortcut(const AVkModifiers: TArray<Word>;
      AKey: Word): TGuiGateVerdict;

    property Driver: TWin32InputDriver read FDriver;
    property LastOutcome: TWin32InputOutcome read FLastOutcome;
    property LastError: string read FLastError;
  end;

function MapWin32InputOutcomeToVerdict(AOutcome: TWin32InputOutcome): TGuiGateVerdict;

implementation

function MapWin32InputOutcomeToVerdict(
  AOutcome: TWin32InputOutcome): TGuiGateVerdict;
begin
  case AOutcome of
    wioOk:          Result := gvOk;
    wioUipiBlocked: Result := gvUipiBlocked;
    wioAborted:     Result := gvWindowOccluded;
    wioOutOfBounds: Result := gvGeometryOutOfBounds;
  else
    Result := gvInputDispatchFailed;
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
  FLastError := FDriver.LastError;
  Result := MapWin32InputOutcomeToVerdict(AOutcome);
end;

procedure TWin32DesktopInputDevice.BindTargetWindow(
  ATargetHwnd: {$IFDEF MSWINDOWS}HWND{$ELSE}NativeUInt{$ENDIF});
begin
  FDriver.BindTargetWindow(ATargetHwnd);
end;

function TWin32DesktopInputDevice.MoveAndLeftClick(const AScreenPt: TPoint;
  AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
begin
  Result := RecordOutcome(FDriver.MoveAndLeftClick(AScreenPt, AHoverSettleMs, AAbortCheck));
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

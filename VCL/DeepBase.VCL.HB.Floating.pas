{ ============================================================================
  DeepBase.VCL.HB.Floating - Floating Window Management for VCL (US-06)
  
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: VCL floating forms, multi-instance window reuse, non-focus-stealing
               activation (SW_SHOWNOACTIVATE), monitor clamping, and main form sync.
  ============================================================================ }

unit DeepBase.VCL.HB.Floating;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Floating.Types,
  DeepBase.VCL.HB.Theme;

type
  THbFloatingForm = class;

  /// <summary>
  /// Event fired when a floating window is closed by user or evicted by manager.
  /// </summary>
  THbFloatingFormCloseEvent = procedure(Sender: TObject; const AKey: THbFloatingScopeKey) of object;

  /// <summary>
  /// VCL Form base for managed floating windows.
  /// </summary>
  THbFloatingForm = class(TCustomForm)
  private
    FScopeKey: THbFloatingScopeKey;
    FIsPinned: Boolean;
    FOnFloatingClose: THbFloatingFormCloseEvent;
    procedure SetIsPinned(Value: Boolean);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure Paint; override;
    procedure WMActivate(var Message: TWMActivate); message WM_ACTIVATE;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    procedure ClampToMonitor;
    procedure ShowNoActivate;

    property ScopeKey: THbFloatingScopeKey read FScopeKey write FScopeKey;
    property IsPinned: Boolean read FIsPinned write SetIsPinned;
    property OnFloatingClose: THbFloatingFormCloseEvent read FOnFloatingClose write FOnFloatingClose;
  end;

  /// <summary>
  /// VCL Floating Window Manager orchestrating window reuse, capacity limits,
  /// pinning, non-stealing focus, and main window lifecycle events.
  /// </summary>
  THbFloatingWindowManager = class
  private
    FRegistry: THbFloatingScopeRegistry;
    FForms: TDictionary<string, THbFloatingForm>;
    FMainForm: TCustomForm;
    procedure OnFormClosed(Sender: TObject; const AKey: THbFloatingScopeKey);
  public
    constructor Create(AMainForm: TCustomForm = nil); overload;
    constructor Create(AMainForm: TCustomForm;
      const APolicy: THbFloatingCapacityPolicy); overload;
    destructor Destroy; override;

    function OpenOrShow(const AKey: THbFloatingScopeKey; const ATitle: string = '';
      AStealFocus: Boolean = False): THbFloatingForm;
    procedure CloseForm(const AKey: THbFloatingScopeKey);
    procedure CloseAll;
    procedure SetPinned(const AKey: THbFloatingScopeKey; APinned: Boolean);
    procedure RebindFollowTarget(const AOldKey, ANewKey: THbFloatingScopeKey; const ANewTitle: string = '');

    // Main window lifecycle synchronization
    procedure SyncMainFormMinimize;
    procedure SyncMainFormRestore;
    procedure SyncMainFormClose;

    // Display configuration changes
    procedure ClampAllToMonitors;

    function GetOpenFormCount: Integer;
    function TryGetForm(const AKey: THbFloatingScopeKey; out AForm: THbFloatingForm): Boolean;

    property Registry: THbFloatingScopeRegistry read FRegistry;
    property MainForm: TCustomForm read FMainForm write FMainForm;
  end;

implementation

{ THbFloatingForm }

constructor THbFloatingForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsSizeToolWin;
  Position := poDesigned;
  Width := 460;
  Height := 340;
  DoubleBuffered := True;
  KeyPreview := True;
end;

procedure THbFloatingForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.ExStyle := Params.ExStyle or WS_EX_TOOLWINDOW;
end;

procedure THbFloatingForm.SetIsPinned(Value: Boolean);
begin
  if FIsPinned <> Value then
  begin
    FIsPinned := Value;
    Invalidate;
  end;
end;

procedure THbFloatingForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited;
  // Only the focused floating window closes on Escape
  if (Key = VK_ESCAPE) and (Shift = []) then
  begin
    Key := 0;
    Close;
    if Assigned(FOnFloatingClose) then
      FOnFloatingClose(Self, FScopeKey);
  end;
end;

procedure THbFloatingForm.WMActivate(var Message: TWMActivate);
begin
  inherited;
  Invalidate;
end;

procedure THbFloatingForm.Paint;
var
  Tokens: THbTokens;
begin
  inherited;
  Tokens := THbTheme.Tokens;
  Canvas.Brush.Color := AlphaColorToColor(Tokens.Surface);
  Canvas.Pen.Color := AlphaColorToColor(Tokens.Border);
  Canvas.Rectangle(0, 0, ClientWidth, ClientHeight);

  // Pin indicator in upper right
  if FIsPinned then
  begin
    Canvas.Font.Size := 9;
    Canvas.Font.Color := AlphaColorToColor(Tokens.Primary);
    Canvas.TextOut(ClientWidth - 50, 8, '[PIN]');
  end;
end;

procedure THbFloatingForm.ClampToMonitor;
var
  Mon: TMonitor;
  WorkR: TRect;
begin
  Mon := Screen.MonitorFromWindow(Handle);
  if not Assigned(Mon) then
    Mon := Screen.PrimaryMonitor;

  if Assigned(Mon) then
  begin
    WorkR := Mon.WorkareaRect;
    if Width > WorkR.Width then
      Width := WorkR.Width;
    if Height > WorkR.Height then
      Height := WorkR.Height;

    if Left < WorkR.Left then
      Left := WorkR.Left;
    if Top < WorkR.Top then
      Top := WorkR.Top;
    if Left + Width > WorkR.Right then
      Left := WorkR.Right - Width;
    if Top + Height > WorkR.Bottom then
      Top := WorkR.Bottom - Height;
  end;
end;

procedure THbFloatingForm.ShowNoActivate;
begin
  if not HandleAllocated then
    HandleNeeded;
  ShowWindow(Handle, SW_SHOWNOACTIVATE);
  Visible := True;
end;

{ THbFloatingWindowManager }

constructor THbFloatingWindowManager.Create(AMainForm: TCustomForm);
begin
  Create(AMainForm, THbFloatingCapacityPolicy.DefaultPolicy);
end;

constructor THbFloatingWindowManager.Create(AMainForm: TCustomForm;
  const APolicy: THbFloatingCapacityPolicy);
var
  Pol: THbFloatingCapacityPolicy;
begin
  inherited Create;
  FMainForm := AMainForm;
  if APolicy.NormalCapacity > 0 then
    Pol := APolicy
  else
    Pol := THbFloatingCapacityPolicy.DefaultPolicy;

  FRegistry := THbFloatingScopeRegistry.Create(Pol, Screen.Width, Screen.Height);
  FForms := TDictionary<string, THbFloatingForm>.Create;
end;

destructor THbFloatingWindowManager.Destroy;
begin
  CloseAll;
  FForms.Free;
  FRegistry.Free;
  inherited;
end;

function THbFloatingWindowManager.OpenOrShow(const AKey: THbFloatingScopeKey;
  const ATitle: string; AStealFocus: Boolean): THbFloatingForm;
var
  Reused: Boolean;
  EvictedKey: THbFloatingScopeKey;
  Form: THbFloatingForm;
  OldForm: THbFloatingForm;
  TitleText: string;
begin
  if ATitle <> '' then
    TitleText := ATitle
  else
    TitleText := 'Floating - ' + AKey.ObjectId;

  // Sync screen dimensions
  FRegistry.SetScreenDimensions(Screen.Width, Screen.Height);

  // Register in registry (may throw EHbFloatingCapacityException)
  FRegistry.RegisterOrReuse(AKey, TitleText, Reused, EvictedKey);

  // If a window was evicted, close and free its VCL form
  if EvictedKey.IsValid then
  begin
    if FForms.TryGetValue(EvictedKey.KeyString, OldForm) then
    begin
      FForms.Remove(EvictedKey.KeyString);
      OldForm.Close;
      OldForm.Free;
    end;
  end;

  if Reused and FForms.TryGetValue(AKey.KeyString, Form) then
  begin
    Form.Caption := TitleText;
    Form.ClampToMonitor;
    if AStealFocus then
      Form.Show
    else
      Form.ShowNoActivate;
    Result := Form;
    Exit;
  end;

  // Create new VCL form
  Form := THbFloatingForm.CreateNew(nil);
  Form.ScopeKey := AKey;
  Form.Caption := TitleText;
  Form.OnFloatingClose := OnFormClosed;
  Form.ClampToMonitor;

  FForms.Add(AKey.KeyString, Form);

  if AStealFocus then
    Form.Show
  else
    Form.ShowNoActivate;

  Result := Form;
end;

procedure THbFloatingWindowManager.OnFormClosed(Sender: TObject;
  const AKey: THbFloatingScopeKey);
begin
  FRegistry.UnregisterWindow(AKey);
  FForms.Remove(AKey.KeyString);
end;

procedure THbFloatingWindowManager.CloseForm(const AKey: THbFloatingScopeKey);
var
  Form: THbFloatingForm;
begin
  if FForms.TryGetValue(AKey.KeyString, Form) then
  begin
    FForms.Remove(AKey.KeyString);
    FRegistry.UnregisterWindow(AKey);
    Form.Close;
    Form.Free;
  end;
end;

procedure THbFloatingWindowManager.CloseAll;
var
  Pair: TPair<string, THbFloatingForm>;
begin
  for Pair in FForms do
  begin
    Pair.Value.Close;
    Pair.Value.Free;
  end;
  FForms.Clear;
  // Clear registry
  for var W in FRegistry.GetOpenWindows do
    FRegistry.UnregisterWindow(W.Key);
end;

procedure THbFloatingWindowManager.SetPinned(const AKey: THbFloatingScopeKey;
  APinned: Boolean);
var
  Form: THbFloatingForm;
begin
  FRegistry.SetPinned(AKey, APinned);
  if FForms.TryGetValue(AKey.KeyString, Form) then
    Form.IsPinned := APinned;
end;

procedure THbFloatingWindowManager.RebindFollowTarget(const AOldKey,
  ANewKey: THbFloatingScopeKey; const ANewTitle: string);
var
  Form: THbFloatingForm;
begin
  FRegistry.RebindTarget(AOldKey, ANewKey, ANewTitle);
  if FForms.TryGetValue(AOldKey.KeyString, Form) then
  begin
    FForms.Remove(AOldKey.KeyString);
    Form.ScopeKey := ANewKey;
    if ANewTitle <> '' then
      Form.Caption := ANewTitle;
    FForms.Add(ANewKey.KeyString, Form);
  end;
end;

procedure THbFloatingWindowManager.SyncMainFormMinimize;
var
  Pair: TPair<string, THbFloatingForm>;
begin
  for Pair in FForms do
    ShowWindow(Pair.Value.Handle, SW_HIDE);
end;

procedure THbFloatingWindowManager.SyncMainFormRestore;
var
  Pair: TPair<string, THbFloatingForm>;
begin
  for Pair in FForms do
    ShowWindow(Pair.Value.Handle, SW_SHOWNOACTIVATE);
end;

procedure THbFloatingWindowManager.SyncMainFormClose;
begin
  CloseAll;
end;

procedure THbFloatingWindowManager.ClampAllToMonitors;
var
  Pair: TPair<string, THbFloatingForm>;
begin
  for Pair in FForms do
    Pair.Value.ClampToMonitor;
end;

function THbFloatingWindowManager.GetOpenFormCount: Integer;
begin
  Result := FForms.Count;
end;

function THbFloatingWindowManager.TryGetForm(const AKey: THbFloatingScopeKey;
  out AForm: THbFloatingForm): Boolean;
begin
  Result := FForms.TryGetValue(AKey.KeyString, AForm);
end;

end.

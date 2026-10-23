{ ============================================================================
  DeepBase.VCL.HB.Splitter - High-Precision Modern Vector Splitter for VCL
  
  Version: 1.0 (Delphi 13.1 on Win64 / VCL)
  Description: Token-themed, high-DPI accessible splitter control adhering
               to US-04 requirements:
               - 4 DIP visual line, 8 DIP hit-test expansion
               - 28 DIP minimum section size safeguard
               - 8 DIP arrow key stepping, 2 DIP vector focus ring
               - Double-click preset reset & fold toggle
               - Native UI Automation (UIA) RangeValueProvider integration
               - CurrentPPI-based scaling (no global Screen.PixelsPerInch copy)
  Thread Safety: Main UI thread.
  ============================================================================ }

unit DeepBase.VCL.HB.Splitter;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  Winapi.UIAutomation,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Layout.Types,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Accessibility;

type
  /// <summary>
  /// High-precision vector splitter control adhering to HB design tokens.
  /// </summary>
  THbSplitter = class(THbCustomControl)
  private
    FTargetControl: TControl;
    FPresetManager: THbLayoutPresetManager;
    FOwnsPresetManager: Boolean;
    FIsDragging: Boolean;
    FDragStartPos: TPoint;
    FDragStartSize: Integer;
    FMinSectionDIP: Double;
    FVisualThicknessDIP: Double;
    FHitAreaDIP: Double;
    FStepDIP: Double;
    FOnResized: TNotifyEvent;
    FOnPresetChanged: TNotifyEvent;

    function IsHorizontal: Boolean;
    function FindDefaultTargetControl: TControl;
    function GetEffectiveTargetControl: TControl;
    procedure UpdateCursor;
    function GetSplitterRatio: Double;
    procedure SetSplitterRatio(ARatio: Double);
    procedure SetTargetControl(Value: TControl);
    procedure SetAlignProperty(Value: TAlign);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;

    // UI Automation Integration (US-10)
    {$IF COMPILERVERSION >= 37.0}
    function InitUIAutomationProvider: IRawElementProviderSimple; override;
    {$ELSE}
    function InitUIAutomationProvider: IRawElementProviderSimple; virtual;
    {$IFEND}

    // Sizing Helpers
    function GetMinSectionPx: Integer;
    function GetVisualThicknessPx: Integer;
    function GetHitAreaPx: Integer;
    function GetStepPx: Integer;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure ResetToDefault;
    procedure ToggleCollapse;
    procedure ApplyPresetIndex(AIndex: Integer);

    property PresetManager: THbLayoutPresetManager read FPresetManager;
  published
    property Align write SetAlignProperty;
    property Anchors;
    property TargetControl: TControl read FTargetControl write SetTargetControl;
    property MinSectionDIP: Double read FMinSectionDIP write FMinSectionDIP;
    property VisualThicknessDIP: Double read FVisualThicknessDIP write FVisualThicknessDIP;
    property HitAreaDIP: Double read FHitAreaDIP write FHitAreaDIP;
    property StepDIP: Double read FStepDIP write FStepDIP;
    property TabStop default True;
    property Enabled;
    property Visible;
    property OnResized: TNotifyEvent read FOnResized write FOnResized;
    property OnPresetChanged: TNotifyEvent read FOnPresetChanged write FOnPresetChanged;
  end;

implementation

{ THbSplitter }

constructor THbSplitter.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  TabStop := True;
  FMinSectionDIP := 28.0;      // 28 DIP min section size safeguard
  FVisualThicknessDIP := 4.0;  // 4 DIP visual line
  FHitAreaDIP := 8.0;          // 8 DIP hit-test area
  FStepDIP := 8.0;             // 8 DIP arrow key step
  FIsDragging := False;

  Align := alLeft;
  Width := ScalePixels(FHitAreaDIP);
  Height := 100;

  FPresetManager := THbLayoutPresetManager.Create(loVertical);
  FOwnsPresetManager := True;

  // Standard 3 presets for AXIS (Compact: 25%, Standard: 38.2%, Expanded: 50%)
  FPresetManager.AddPreset(THbLayoutPreset.Create('preset_compact', '紧凑', 0.25, 28));
  FPresetManager.AddPreset(THbLayoutPreset.Create('preset_standard', '标准', 0.382, 28));
  FPresetManager.AddPreset(THbLayoutPreset.Create('preset_expanded', '展开', 0.50, 28));
  FPresetManager.SetActivePresetIndex(1); // Standard default

  UpdateCursor;
end;

procedure THbSplitter.SetTargetControl(Value: TControl);
begin
  if FTargetControl <> Value then
  begin
    if FTargetControl <> nil then
      FTargetControl.RemoveFreeNotification(Self);
    FTargetControl := Value;
    if FTargetControl <> nil then
      FTargetControl.FreeNotification(Self);
  end;
end;

procedure THbSplitter.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FTargetControl) then
    FTargetControl := nil;
end;

destructor THbSplitter.Destroy;
begin
  if FTargetControl <> nil then
  begin
    FTargetControl.RemoveFreeNotification(Self);
    FTargetControl := nil;
  end;
  if FOwnsPresetManager then
    FreeAndNil(FPresetManager);
  inherited Destroy;
end;

function THbSplitter.IsHorizontal: Boolean;
begin
  Result := Align in [alTop, alBottom];
end;

function THbSplitter.GetMinSectionPx: Integer;
begin
  Result := ScalePixels(FMinSectionDIP);
end;

function THbSplitter.GetVisualThicknessPx: Integer;
begin
  Result := ScalePixels(FVisualThicknessDIP);
end;

function THbSplitter.GetHitAreaPx: Integer;
begin
  Result := ScalePixels(FHitAreaDIP);
end;

function THbSplitter.GetStepPx: Integer;
begin
  Result := ScalePixels(FStepDIP);
end;

procedure THbSplitter.UpdateCursor;
begin
  if IsHorizontal then
    Cursor := crVSplit
  else
    Cursor := crHSplit;
end;

procedure THbSplitter.SetAlignProperty(Value: TAlign);
begin
  inherited Align := Value;
  if IsHorizontal then
  begin
    Height := GetHitAreaPx;
    if FPresetManager <> nil then
      FPresetManager.Orientation := loHorizontal;
  end
  else
  begin
    Width := GetHitAreaPx;
    if FPresetManager <> nil then
      FPresetManager.Orientation := loVertical;
  end;
  UpdateCursor;
end;

procedure THbSplitter.Resize;
begin
  inherited Resize;
  if IsHorizontal and (Height <> GetHitAreaPx) then
    Height := GetHitAreaPx
  else if (not IsHorizontal) and (Width <> GetHitAreaPx) then
    Width := GetHitAreaPx;
end;

function THbSplitter.FindDefaultTargetControl: TControl;
var
  ParentCtrl: TWinControl;
  I: Integer;
  Idx: Integer;
begin
  Result := nil;
  ParentCtrl := Parent;
  if ParentCtrl = nil then
    Exit;

  Idx := -1;
  for I := 0 to ParentCtrl.ControlCount - 1 do
  begin
    if ParentCtrl.Controls[I] = Self then
    begin
      Idx := I;
      Break;
    end;
  end;

  if Idx < 0 then
    Exit;

  // Scan backwards for preceding docked control matching alignment
  for I := Idx - 1 downto 0 do
  begin
    var C := ParentCtrl.Controls[I];
    if C.Visible and (C.Align = Self.Align) then
      Exit(C);
  end;

  // Scan forwards if not found
  for I := Idx + 1 to ParentCtrl.ControlCount - 1 do
  begin
    var C := ParentCtrl.Controls[I];
    if C.Visible and (C.Align = Self.Align) then
      Exit(C);
  end;
end;

function THbSplitter.GetEffectiveTargetControl: TControl;
begin
  if FTargetControl <> nil then
    Result := FTargetControl
  else
    Result := FindDefaultTargetControl;
end;

function THbSplitter.GetSplitterRatio: Double;
var
  Target: TControl;
  TotalAvail: Integer;
begin
  Target := GetEffectiveTargetControl;
  if (Target = nil) or (Parent = nil) then
    Exit(0.5);

  if IsHorizontal then
  begin
    TotalAvail := Parent.ClientHeight;
    if TotalAvail > 0 then
      Result := Target.Height / TotalAvail
    else
      Result := 0.5;
  end
  else
  begin
    TotalAvail := Parent.ClientWidth;
    if TotalAvail > 0 then
      Result := Target.Width / TotalAvail
    else
      Result := 0.5;
  end;
end;

procedure THbSplitter.SetSplitterRatio(ARatio: Double);
var
  Target: TControl;
  TotalAvail, NewSize, MinPx: Integer;
begin
  Target := GetEffectiveTargetControl;
  if (Target = nil) or (Parent = nil) then
    Exit;

  ARatio := EnsureRange(ARatio, 0.0, 1.0);
  MinPx := GetMinSectionPx;

  if IsHorizontal then
  begin
    TotalAvail := Parent.ClientHeight;
    NewSize := FPresetManager.ClampSize(Round(TotalAvail * ARatio), MinPx, TotalAvail - MinPx, TotalAvail);
    Target.Height := NewSize;
  end
  else
  begin
    TotalAvail := Parent.ClientWidth;
    NewSize := FPresetManager.ClampSize(Round(TotalAvail * ARatio), MinPx, TotalAvail - MinPx, TotalAvail);
    Target.Width := NewSize;
  end;

  FPresetManager.CurrentRatio := ARatio;
  if Assigned(FOnResized) then
    FOnResized(Self);
  Invalidate;
end;

procedure THbSplitter.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Target: TControl;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if (Button = mbLeft) and Enabled then
  begin
    Target := GetEffectiveTargetControl;
    if Target <> nil then
    begin
      FIsDragging := True;
      MouseCapture := True;
      FDragStartPos := ClientToScreen(Point(X, Y));
      if IsHorizontal then
        FDragStartSize := Target.Height
      else
        FDragStartSize := Target.Width;
    end;
    SetFocus;
  end;
end;

procedure THbSplitter.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  CurPos: TPoint;
  Delta, NewSize, TotalAvail, MinPx: Integer;
  Target: TControl;
begin
  inherited MouseMove(Shift, X, Y);
  if FIsDragging and (Parent <> nil) then
  begin
    Target := GetEffectiveTargetControl;
    if Target = nil then
      Exit;

    CurPos := ClientToScreen(Point(X, Y));
    MinPx := GetMinSectionPx;

    if IsHorizontal then
    begin
      TotalAvail := Parent.ClientHeight;
      if Align = alBottom then
        Delta := FDragStartPos.Y - CurPos.Y
      else
        Delta := CurPos.Y - FDragStartPos.Y;

      NewSize := FPresetManager.ClampSize(FDragStartSize + Delta, MinPx, TotalAvail - MinPx, TotalAvail);
      Target.Height := NewSize;
      FPresetManager.CurrentRatio := FPresetManager.CalculateRatioFromSize(NewSize, TotalAvail);
    end
    else
    begin
      TotalAvail := Parent.ClientWidth;
      if Align = alRight then
        Delta := FDragStartPos.X - CurPos.X
      else
        Delta := CurPos.X - FDragStartPos.X;

      NewSize := FPresetManager.ClampSize(FDragStartSize + Delta, MinPx, TotalAvail - MinPx, TotalAvail);
      Target.Width := NewSize;
      FPresetManager.CurrentRatio := FPresetManager.CalculateRatioFromSize(NewSize, TotalAvail);
    end;

    if Assigned(FOnResized) then
      FOnResized(Self);
  end;
end;

procedure THbSplitter.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if FIsDragging then
  begin
    FIsDragging := False;
    MouseCapture := False;
    Invalidate;
  end;
end;

procedure THbSplitter.DblClick;
begin
  inherited DblClick;
  ResetToDefault;
end;

procedure THbSplitter.ResetToDefault;
begin
  if FPresetManager <> nil then
  begin
    FPresetManager.ResetToDefault;
    SetSplitterRatio(FPresetManager.CurrentRatio);
    if Assigned(FOnPresetChanged) then
      FOnPresetChanged(Self);
  end;
end;

procedure THbSplitter.ToggleCollapse;
begin
  if FPresetManager <> nil then
  begin
    FPresetManager.ToggleCollapse;
    SetSplitterRatio(FPresetManager.CurrentRatio);
    if Assigned(FOnPresetChanged) then
      FOnPresetChanged(Self);
  end;
end;

procedure THbSplitter.ApplyPresetIndex(AIndex: Integer);
begin
  if (FPresetManager <> nil) and (AIndex >= 0) and (AIndex < FPresetManager.PresetCount) then
  begin
    FPresetManager.SetActivePresetIndex(AIndex);
    SetSplitterRatio(FPresetManager.CurrentRatio);
    if Assigned(FOnPresetChanged) then
      FOnPresetChanged(Self);
  end;
end;

procedure THbSplitter.KeyDown(var Key: Word; Shift: TShiftState);
var
  StepDirection: Integer;
  Target: TControl;
  TotalAvail, CurSize: Integer;
begin
  inherited KeyDown(Key, Shift);
  Target := GetEffectiveTargetControl;
  if (Target = nil) or (Parent = nil) then
    Exit;

  StepDirection := 0;

  if IsHorizontal then
  begin
    TotalAvail := Parent.ClientHeight;
    CurSize := Target.Height;
    if Key = VK_UP then
    begin
      if Align = alBottom then StepDirection := 1 else StepDirection := -1;
    end
    else if Key = VK_DOWN then
    begin
      if Align = alBottom then StepDirection := -1 else StepDirection := 1;
    end;
  end
  else
  begin
    TotalAvail := Parent.ClientWidth;
    CurSize := Target.Width;
    if Key = VK_LEFT then
    begin
      if Align = alRight then StepDirection := 1 else StepDirection := -1;
    end
    else if Key = VK_RIGHT then
    begin
      if Align = alRight then StepDirection := -1 else StepDirection := 1;
    end;
  end;

  if StepDirection <> 0 then
  begin
    var NewSize := FPresetManager.StepSize(CurSize, StepDirection, CurrentPPI / 96.0, TotalAvail);
    if IsHorizontal then
      Target.Height := NewSize
    else
      Target.Width := NewSize;

    if Assigned(FOnResized) then
      FOnResized(Self);
    Key := 0;
  end
  else if (Key = VK_SPACE) or (Key = VK_RETURN) then
  begin
    ResetToDefault;
    Key := 0;
  end
  else if Key = VK_HOME then
  begin
    // Jump to minimal size
    if IsHorizontal then
      Target.Height := GetMinSectionPx
    else
      Target.Width := GetMinSectionPx;
    if Assigned(FOnResized) then
      FOnResized(Self);
    Key := 0;
  end;
end;

function THbSplitter.InitUIAutomationProvider: IRawElementProviderSimple;
begin
  Result := THbSplitterAutomationProvider.Create(
    Self,
    'HbSplitter',
    function: Double
    begin
      Result := GetSplitterRatio;
    end,
    procedure(AVal: Double)
    begin
      SetSplitterRatio(AVal);
    end,
    function: Double
    begin
      Result := 0.0;
    end,
    function: Double
    begin
      Result := 1.0;
    end,
    function: Double
    begin
      Result := 0.02;
    end
  );
end;

procedure THbSplitter.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  LinePen: TGPPen;
  LineColor: TAlphaColor;
  VisualThick: Single;
  MidPos: Single;
  CtrlState: THbControlState;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);

    CtrlState := GetCurrentState;
    if FIsDragging or (CtrlState = csPressed) then
      LineColor := Tokens.Primary
    else if CtrlState = csHover then
      LineColor := HbColorWithAlpha(Tokens.Primary, 200)
    else
      LineColor := Tokens.Border;

    VisualThick := ScaleDIP(FVisualThicknessDIP);

    if IsHorizontal then
      MidPos := Height * 0.5
    else
      MidPos := Width * 0.5;

    // 1. Draw 4 DIP visual line
    LinePen := TGPPen.Create(ColorToARGB(LineColor), VisualThick);
    try
      if IsHorizontal then
        Graphics.DrawLine(LinePen, 0.0, MidPos, Single(Width), MidPos)
      else
        Graphics.DrawLine(LinePen, MidPos, 0.0, MidPos, Single(Height));
    finally
      LinePen.Free;
    end;

    // 2. Draw 2 DIP focus ring when focused
    if Focused then
    begin
      DrawFocusRing(Graphics, MakeRect(1.0, 1.0, Width - 2.0, Height - 2.0), ScaleDIP(Tokens.RadiusS));
    end;
  finally
    Graphics.Free;
  end;
end;

end.

{ 1. 复用检查：现有最近邻是 DeepBase/VCL/DeepBase.VCL.HB.SectionHost.pas:THbSectionHost 与 DeepBase/Core/DeepBase.HB.SectionHost.Types.pas:THbSectionDef（实际读取）。
  2. 不复用理由：VCL 版本依赖 Winapi.GDIPOBJ / Win32 滚动条 / Vcl.Controls，无法跨平台用于 FMX；核心类型不含折叠头矢量渲染与外部 FMX TControl FreeNotification 双重保护。
  3. 落位：DeepBase/FMX/ 既有 Layout 条目（同级 DeepBase.FMX.HB.Dock.pas / PageControl.pas）。 }

unit DeepBase.FMX.HB.SectionHost;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  FMX.Types,
  FMX.Controls,
  FMX.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.SectionHost.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.Controls,
  DeepBase.FMX.HB.Controls.Primitives;

type
  THbFmxSectionSlot = class
  public
    Def: THbSectionDef;
    ContentControl: TControl;
    Ownership: THbSectionOwnership;
    HeaderRect: TRectF;
    ContentRect: TRectF;
    constructor Create(const ADef: THbSectionDef; AOwnership: THbSectionOwnership);
  end;

  /// <summary>
  /// Cross-platform FMX collapsible section host with FreeNotification
  /// non-ownership double-guard (soCallerOwned controls are never freed),
  /// BeginUpdate/EndUpdate, SingleFocusMode, child state preservation, and
  /// Up/Down/Space/Enter keyboard navigation with 2px Tokens.FocusRing.
  /// </summary>
  THbFmxSectionHost = class(THbFmxControl)
  private
    FSections: TObjectList<THbFmxSectionSlot>;
    FFocusedIndex: Integer;
    FHoverIndex: Integer;
    FPressedIndex: Integer;
    FHeaderHeightDip: Single;
    FScrollOffsetY: Single;
    FUpdateCount: Integer;
    FSingleFocusMode: Boolean;
    FOnSectionCollapse: THbSectionCollapseEvent;
    FOnSectionLayoutChange: THbSectionLayoutChangeEvent;

    function FindSlot(const AId: string; out AIndex: Integer): Boolean;
    procedure SetSingleFocusMode(Value: Boolean);
    procedure SetHeaderHeightDip(Value: Single);
    procedure DrawChevron(const Canvas: TCanvas; CX, CY: Single;
      ACollapsed: Boolean; AColor: TAlphaColor);
  protected
    procedure Resize; override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF;
      const Tokens: THbTokens); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Single); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState;
      X, Y: Single); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState;
      X, Y: Single); override;
    procedure DoMouseLeave; override;
    procedure KeyDown(var Key: Word; var KeyChar: WideChar;
      Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    function AddSection(const AId, ATitle: string; AMinHeight: Integer = 28;
      ADesiredHeight: Integer = 200): Integer;
    procedure RemoveSection(const AId: string);
    procedure ClearSections;

    function AttachContent(const ASectionId: string; AControl: TControl;
      AOwnership: THbSectionOwnership = soCallerOwned): Boolean;
    function DetachContent(const ASectionId: string): TControl;

    procedure SetSectionCollapsed(const ASectionId: string; ACollapsed: Boolean);
    procedure ToggleSection(const ASectionId: string);
    function IsSectionCollapsed(const ASectionId: string): Boolean;
    procedure SetSectionHeight(const ASectionId: string; ADesiredHeight: Integer);
    procedure SetSectionMetadata(const ASectionId, ABadge, ASummary: string;
      AState: THbSectionStepState);

    function GetSectionDef(const ASectionId: string; out ADef: THbSectionDef): Boolean;
    function GetSectionContent(const ASectionId: string): TControl;
    function GetSectionCount: Integer;

    procedure BeginUpdate; override;
    procedure EndUpdate; override;
    procedure RecalculateLayout;
    function HandleNavigationKey(AKey: Word): Boolean;

    function GetLayoutSnapshot: THbSectionLayoutSnapshot;
    procedure ApplyLayoutSnapshot(const ASnapshot: THbSectionLayoutSnapshot);

    property FocusedIndex: Integer read FFocusedIndex write FFocusedIndex;
    property SectionCount: Integer read GetSectionCount;
  published
    property Align;
    property Anchors;
    property Enabled;
    property TabOrder;
    property TabStop;
    property Visible;
    property HeaderHeightDip: Single read FHeaderHeightDip write SetHeaderHeightDip;
    property SingleFocusMode: Boolean read FSingleFocusMode write SetSingleFocusMode default False;
    property OnSectionCollapse: THbSectionCollapseEvent
      read FOnSectionCollapse write FOnSectionCollapse;
    property OnSectionLayoutChange: THbSectionLayoutChangeEvent
      read FOnSectionLayoutChange write FOnSectionLayoutChange;
  end;

  THbSectionHost = THbFmxSectionHost;

implementation

{ THbFmxSectionSlot }

constructor THbFmxSectionSlot.Create(const ADef: THbSectionDef;
  AOwnership: THbSectionOwnership);
begin
  inherited Create;
  Def := ADef;
  ContentControl := nil;
  Ownership := AOwnership;
  HeaderRect := RectF(0, 0, 0, 0);
  ContentRect := RectF(0, 0, 0, 0);
end;

{ THbFmxSectionHost }

constructor THbFmxSectionHost.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FSections := TObjectList<THbFmxSectionSlot>.Create(True);
  FFocusedIndex := -1;
  FHoverIndex := -1;
  FPressedIndex := -1;
  FHeaderHeightDip := 34.0;
  FScrollOffsetY := 0.0;
  FUpdateCount := 0;
  FSingleFocusMode := False;
  CanFocus := True;
  TabStop := True;
  Cursor := crHandPoint;
  Width := 420;
  Height := 360;
end;

destructor THbFmxSectionHost.Destroy;
begin
  ClearSections;
  FreeAndNil(FSections);
  inherited Destroy;
end;

procedure THbFmxSectionHost.Notification(AComponent: TComponent;
  Operation: TOperation);
var
  I: Integer;
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (FSections <> nil) then
  begin
    for I := 0 to FSections.Count - 1 do
      if FSections[I].ContentControl = AComponent then
      begin
        FSections[I].ContentControl := nil;
        Break;
      end;
  end;
end;

function THbFmxSectionHost.FindSlot(const AId: string; out AIndex: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to FSections.Count - 1 do
    if SameText(FSections[I].Def.Id, AId) then
    begin
      AIndex := I;
      Exit(True);
    end;
  AIndex := -1;
  Result := False;
end;

procedure THbFmxSectionHost.SetSingleFocusMode(Value: Boolean);
var
  I, LExpandedIdx: Integer;
begin
  if FSingleFocusMode = Value then
    Exit;
  FSingleFocusMode := Value;
  if FSingleFocusMode then
  begin
    LExpandedIdx := -1;
    for I := 0 to FSections.Count - 1 do
      if not FSections[I].Def.IsCollapsed then
      begin
        if LExpandedIdx < 0 then
          LExpandedIdx := I
        else
          FSections[I].Def.IsCollapsed := True;
      end;
    RecalculateLayout;
  end;
end;

procedure THbFmxSectionHost.SetHeaderHeightDip(Value: Single);
begin
  if Value < 24.0 then
    Value := 24.0;
  if Abs(FHeaderHeightDip - Value) > 0.1 then
  begin
    FHeaderHeightDip := Value;
    RecalculateLayout;
  end;
end;

function THbFmxSectionHost.AddSection(const AId, ATitle: string;
  AMinHeight, ADesiredHeight: Integer): Integer;
var
  LDef: THbSectionDef;
  LIdx: Integer;
begin
  if Trim(AId) = '' then
    raise EHbSectionHostException.Create('Section Id cannot be empty.');
  if FindSlot(AId, LIdx) then
    raise EHbSectionHostException.CreateFmt('Duplicate section Id "%s".', [AId]);
  LDef := THbSectionDef.Create(AId, ATitle, AMinHeight);
  LDef.DesiredHeight := Max(LDef.MinHeight, ADesiredHeight);
  Result := FSections.Add(THbFmxSectionSlot.Create(LDef, soCallerOwned));
  if FFocusedIndex < 0 then
    FFocusedIndex := 0;
  if FUpdateCount = 0 then
    RecalculateLayout;
end;

procedure THbFmxSectionHost.RemoveSection(const AId: string);
var
  LIdx: Integer;
  LCtrl: TControl;
  LOwn: THbSectionOwnership;
begin
  if not FindSlot(AId, LIdx) then
    Exit;
  LCtrl := FSections[LIdx].ContentControl;
  LOwn := FSections[LIdx].Ownership;
  FSections[LIdx].ContentControl := nil;
  if LCtrl <> nil then
  begin
    LCtrl.RemoveFreeNotification(Self);
    if LOwn = soHostOwned then
      LCtrl.Free
    else if LCtrl.Parent = Self then
      LCtrl.Parent := nil;
  end;
  FSections.Delete(LIdx);
  if FFocusedIndex >= FSections.Count then
    FFocusedIndex := FSections.Count - 1;
  if FUpdateCount = 0 then
    RecalculateLayout;
end;

procedure THbFmxSectionHost.ClearSections;
var
  I: Integer;
  LCtrl: TControl;
  LOwn: THbSectionOwnership;
begin
  if FSections = nil then
    Exit;
  for I := FSections.Count - 1 downto 0 do
  begin
    LCtrl := FSections[I].ContentControl;
    LOwn := FSections[I].Ownership;
    FSections[I].ContentControl := nil;
    if LCtrl <> nil then
    begin
      LCtrl.RemoveFreeNotification(Self);
      if LOwn = soHostOwned then
        LCtrl.Free
      else if LCtrl.Parent = Self then
        LCtrl.Parent := nil;
    end;
  end;
  FSections.Clear;
  FFocusedIndex := -1;
  if FUpdateCount = 0 then
    Repaint;
end;

function THbFmxSectionHost.AttachContent(const ASectionId: string;
  AControl: TControl; AOwnership: THbSectionOwnership): Boolean;
var
  LIdx: Integer;
  LOld: TControl;
  LOldOwn: THbSectionOwnership;
begin
  if not FindSlot(ASectionId, LIdx) then
    Exit(False);
  LOld := FSections[LIdx].ContentControl;
  LOldOwn := FSections[LIdx].Ownership;
  if LOld = AControl then
  begin
    FSections[LIdx].Ownership := AOwnership;
    Exit(True);
  end;
  if LOld <> nil then
  begin
    LOld.RemoveFreeNotification(Self);
    if LOldOwn = soHostOwned then
      LOld.Free
    else if LOld.Parent = Self then
      LOld.Parent := nil;
  end;
  FSections[LIdx].ContentControl := AControl;
  FSections[LIdx].Ownership := AOwnership;
  if AControl <> nil then
  begin
    AControl.FreeNotification(Self);
    AControl.Parent := Self;
  end;
  if FUpdateCount = 0 then
    RecalculateLayout;
  Result := True;
end;

function THbFmxSectionHost.DetachContent(const ASectionId: string): TControl;
var
  LIdx: Integer;
begin
  Result := nil;
  if not FindSlot(ASectionId, LIdx) then
    Exit;
  Result := FSections[LIdx].ContentControl;
  if Result <> nil then
  begin
    Result.RemoveFreeNotification(Self);
    if Result.Parent = Self then
      Result.Parent := nil;
    FSections[LIdx].ContentControl := nil;
  end;
  FSections[LIdx].Ownership := soCallerOwned;
  if FUpdateCount = 0 then
    RecalculateLayout;
end;

procedure THbFmxSectionHost.SetSectionCollapsed(const ASectionId: string;
  ACollapsed: Boolean);
var
  LIdx, I: Integer;
begin
  if not FindSlot(ASectionId, LIdx) then
    Exit;
  if not FSections[LIdx].Def.IsCollapsible then
    Exit;
  if FSections[LIdx].Def.IsCollapsed = ACollapsed then
    Exit;

  if (not ACollapsed) and FSingleFocusMode then
  begin
    for I := 0 to FSections.Count - 1 do
      if (I <> LIdx) and (not FSections[I].Def.IsCollapsed) and
         FSections[I].Def.IsCollapsible then
      begin
        FSections[I].Def.IsCollapsed := True;
        if Assigned(FOnSectionCollapse) then
          FOnSectionCollapse(Self, FSections[I].Def.Id, True);
      end;
  end;

  FSections[LIdx].Def.IsCollapsed := ACollapsed;
  if FUpdateCount = 0 then
    RecalculateLayout;
  if Assigned(FOnSectionCollapse) then
    FOnSectionCollapse(Self, FSections[LIdx].Def.Id, ACollapsed);
end;

procedure THbFmxSectionHost.ToggleSection(const ASectionId: string);
var
  LIdx: Integer;
begin
  if FindSlot(ASectionId, LIdx) then
    SetSectionCollapsed(ASectionId, not FSections[LIdx].Def.IsCollapsed);
end;

function THbFmxSectionHost.IsSectionCollapsed(const ASectionId: string): Boolean;
var
  LIdx: Integer;
begin
  Result := False;
  if FindSlot(ASectionId, LIdx) then
    Result := FSections[LIdx].Def.IsCollapsed;
end;

procedure THbFmxSectionHost.SetSectionHeight(const ASectionId: string;
  ADesiredHeight: Integer);
var
  LIdx, LClamped: Integer;
begin
  if not FindSlot(ASectionId, LIdx) then
    Exit;
  LClamped := Max(FSections[LIdx].Def.MinHeight, ADesiredHeight);
  if FSections[LIdx].Def.DesiredHeight = LClamped then
    Exit;
  FSections[LIdx].Def.DesiredHeight := LClamped;
  if FUpdateCount = 0 then
    RecalculateLayout;
  if Assigned(FOnSectionLayoutChange) then
    FOnSectionLayoutChange(Self, FSections[LIdx].Def.Id, LClamped);
end;

procedure THbFmxSectionHost.SetSectionMetadata(const ASectionId, ABadge,
  ASummary: string; AState: THbSectionStepState);
var
  LIdx: Integer;
begin
  if not FindSlot(ASectionId, LIdx) then
    Exit;
  FSections[LIdx].Def.StepBadge := ABadge;
  FSections[LIdx].Def.SummaryText := ASummary;
  FSections[LIdx].Def.StepState := AState;
  if FUpdateCount = 0 then
    Repaint;
end;

function THbFmxSectionHost.GetSectionDef(const ASectionId: string;
  out ADef: THbSectionDef): Boolean;
var
  LIdx: Integer;
begin
  Result := FindSlot(ASectionId, LIdx);
  if Result then
    ADef := FSections[LIdx].Def
  else
    ADef := Default(THbSectionDef);
end;

function THbFmxSectionHost.GetSectionContent(const ASectionId: string): TControl;
var
  LIdx: Integer;
begin
  if FindSlot(ASectionId, LIdx) then
    Result := FSections[LIdx].ContentControl
  else
    Result := nil;
end;

function THbFmxSectionHost.GetSectionCount: Integer;
begin
  Result := FSections.Count;
end;

procedure THbFmxSectionHost.BeginUpdate;
begin
  inherited BeginUpdate;
  Inc(FUpdateCount);
end;

procedure THbFmxSectionHost.EndUpdate;
begin
  inherited EndUpdate;
  if FUpdateCount > 0 then
  begin
    Dec(FUpdateCount);
    if FUpdateCount = 0 then
      RecalculateLayout;
  end;
end;

procedure THbFmxSectionHost.RecalculateLayout;
var
  I: Integer;
  LY, LContentH: Single;
  LSlot: THbFmxSectionSlot;
begin
  LY := 4.0 - FScrollOffsetY;
  for I := 0 to FSections.Count - 1 do
  begin
    LSlot := FSections[I];
    if not LSlot.Def.IsVisible then
    begin
      LSlot.HeaderRect := RectF(0, 0, 0, 0);
      LSlot.ContentRect := RectF(0, 0, 0, 0);
      if LSlot.ContentControl <> nil then
        LSlot.ContentControl.Visible := False;
      Continue;
    end;

    LSlot.HeaderRect := RectF(4.0, LY, Max(40.0, Width - 4.0), LY + FHeaderHeightDip);
    LY := LY + FHeaderHeightDip;

    if LSlot.Def.IsCollapsed then
    begin
      LSlot.ContentRect := RectF(0, 0, 0, 0);
      // Preserve child state: hide without detaching or destroying
      if LSlot.ContentControl <> nil then
        LSlot.ContentControl.Visible := False;
    end
    else
    begin
      LContentH := Max(LSlot.Def.MinHeight, LSlot.Def.DesiredHeight);
      LSlot.ContentRect := RectF(8.0, LY + 2.0, Max(48.0, Width - 8.0),
        LY + 2.0 + LContentH);
      if LSlot.ContentControl <> nil then
      begin
        LSlot.ContentControl.SetBounds(LSlot.ContentRect.Left,
          LSlot.ContentRect.Top, LSlot.ContentRect.Width,
          LSlot.ContentRect.Height);
        LSlot.ContentControl.Visible := True;
      end;
      LY := LY + LContentH + 4.0;
    end;
    LY := LY + 4.0;
  end;
  Repaint;
end;

procedure THbFmxSectionHost.Resize;
begin
  inherited Resize;
  if FUpdateCount = 0 then
    RecalculateLayout;
end;

function THbFmxSectionHost.GetLayoutSnapshot: THbSectionLayoutSnapshot;
var
  I: Integer;
begin
  Result.SurfaceId := Name;
  SetLength(Result.Items, FSections.Count);
  for I := 0 to FSections.Count - 1 do
  begin
    Result.Items[I].SectionId := FSections[I].Def.Id;
    Result.Items[I].IsCollapsed := FSections[I].Def.IsCollapsed;
    Result.Items[I].Height := FSections[I].Def.DesiredHeight;
  end;
end;

procedure THbFmxSectionHost.ApplyLayoutSnapshot(
  const ASnapshot: THbSectionLayoutSnapshot);
var
  I: Integer;
  LItem: THbSectionStateItem;
begin
  BeginUpdate;
  try
    for I := 0 to FSections.Count - 1 do
      if ASnapshot.FindItem(FSections[I].Def.Id, LItem) then
      begin
        FSections[I].Def.IsCollapsed := LItem.IsCollapsed;
        FSections[I].Def.DesiredHeight := Max(FSections[I].Def.MinHeight, LItem.Height);
      end;
  finally
    EndUpdate;
  end;
end;

function THbFmxSectionHost.HandleNavigationKey(AKey: Word): Boolean;
begin
  Result := False;
  if FSections.Count = 0 then
    Exit;
  case AKey of
    vkUp:
      begin
        if FFocusedIndex <= 0 then
          FFocusedIndex := 0
        else
          Dec(FFocusedIndex);
        Repaint;
        Result := True;
      end;
    vkDown:
      begin
        if FFocusedIndex < 0 then
          FFocusedIndex := 0
        else if FFocusedIndex < FSections.Count - 1 then
          Inc(FFocusedIndex);
        Repaint;
        Result := True;
      end;
    vkSpace, vkReturn:
      if (FFocusedIndex >= 0) and (FFocusedIndex < FSections.Count) then
      begin
        ToggleSection(FSections[FFocusedIndex].Def.Id);
        Result := True;
      end;
  end;
end;

procedure THbFmxSectionHost.KeyDown(var Key: Word; var KeyChar: WideChar;
  Shift: TShiftState);
begin
  if Enabled and HandleNavigationKey(Key) then
    Key := 0
  else
    inherited;
end;

procedure THbFmxSectionHost.MouseMove(Shift: TShiftState; X, Y: Single);
var
  I, LHit: Integer;
begin
  inherited;
  if not Enabled then
    Exit;
  LHit := -1;
  for I := 0 to FSections.Count - 1 do
    if FSections[I].Def.IsVisible and FSections[I].HeaderRect.Contains(PointF(X, Y)) then
    begin
      LHit := I;
      Break;
    end;
  if LHit <> FHoverIndex then
  begin
    FHoverIndex := LHit;
    Repaint;
  end;
end;

procedure THbFmxSectionHost.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Single);
var
  I: Integer;
begin
  inherited;
  if (not Enabled) or (Button <> TMouseButton.mbLeft) then
    Exit;
  if CanFocus then
    SetFocus;
  FPressedIndex := -1;
  for I := 0 to FSections.Count - 1 do
    if FSections[I].Def.IsVisible and FSections[I].HeaderRect.Contains(PointF(X, Y)) then
    begin
      FPressedIndex := I;
      FFocusedIndex := I;
      Break;
    end;
  Repaint;
end;

procedure THbFmxSectionHost.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Single);
var
  I, LOld: Integer;
begin
  inherited;
  LOld := FPressedIndex;
  FPressedIndex := -1;
  if (not Enabled) or (Button <> TMouseButton.mbLeft) then
  begin
    Repaint;
    Exit;
  end;
  for I := 0 to FSections.Count - 1 do
    if FSections[I].Def.IsVisible and FSections[I].HeaderRect.Contains(PointF(X, Y)) then
    begin
      if I = LOld then
        ToggleSection(FSections[I].Def.Id);
      Break;
    end;
  Repaint;
end;

procedure THbFmxSectionHost.DoMouseLeave;
begin
  inherited;
  if (FHoverIndex <> -1) or (FPressedIndex <> -1) then
  begin
    FHoverIndex := -1;
    FPressedIndex := -1;
    Repaint;
  end;
end;

procedure THbFmxSectionHost.DrawChevron(const Canvas: TCanvas; CX, CY: Single;
  ACollapsed: Boolean; AColor: TAlphaColor);
var
  LPath: TPathData;
begin
  LPath := TPathData.Create;
  try
    if ACollapsed then
    begin
      LPath.MoveTo(PointF(CX - 3, CY - 4.5));
      LPath.LineTo(PointF(CX + 2.5, CY));
      LPath.LineTo(PointF(CX - 3, CY + 4.5));
    end
    else
    begin
      LPath.MoveTo(PointF(CX - 4.5, CY - 2.5));
      LPath.LineTo(PointF(CX, CY + 2.5));
      LPath.LineTo(PointF(CX + 4.5, CY - 2.5));
    end;
    Canvas.Stroke.Kind := TBrushKind.Solid;
    Canvas.Stroke.Color := AColor;
    Canvas.Stroke.Thickness := 1.6;
    Canvas.Stroke.Cap := TStrokeCap.Round;
    Canvas.Stroke.Join := TStrokeJoin.Round;
    Canvas.DrawPath(LPath, 1.0);
  finally
    LPath.Free;
  end;
end;

procedure THbFmxSectionHost.DrawHbControl(const Canvas: TCanvas;
  const ARect: TRectF; const Tokens: THbTokens);
var
  I: Integer;
  LSlot: THbFmxSectionSlot;
  LHR, LBadgeR: TRectF;
  LFill, LAccent: TAlphaColor;
  LState: THbControlState;
begin
  LState := GetEffectiveState;
  Canvas.Font.Family := Tokens.FontFamily;
  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := Tokens.Surface;
  Canvas.FillRect(ARect, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

  for I := 0 to FSections.Count - 1 do
  begin
    LSlot := FSections[I];
    if not LSlot.Def.IsVisible then
      Continue;
    LHR := RectF(ARect.Left + LSlot.HeaderRect.Left,
      ARect.Top + LSlot.HeaderRect.Top,
      ARect.Left + LSlot.HeaderRect.Right,
      ARect.Top + LSlot.HeaderRect.Bottom);

    if I = FPressedIndex then
      LFill := HbScaleAlpha(Tokens.Primary, 0.14)
    else if I = FHoverIndex then
      LFill := Tokens.Soft
    else
      LFill := Tokens.SurfaceAlt;

    Canvas.Fill.Color := LFill;
    Canvas.FillRect(LHR, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

    if (I = FFocusedIndex) and (LState = stFocused) then
    begin
      Canvas.Stroke.Color := Tokens.FocusRing;
      Canvas.Stroke.Thickness := 2.0;
    end
    else
    begin
      Canvas.Stroke.Color := Tokens.Border;
      Canvas.Stroke.Thickness := 1.0;
    end;
    Canvas.DrawRect(LHR, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

    DrawChevron(Canvas, LHR.Left + 14.0, (LHR.Top + LHR.Bottom) * 0.5,
      LSlot.Def.IsCollapsed, Tokens.InkMuted);

    var LTitleX: Single := LHR.Left + 28.0;
    if LSlot.Def.StepBadge <> '' then
    begin
      case LSlot.Def.StepState of
        ssActive:    LAccent := Tokens.Primary;
        ssCompleted: LAccent := Tokens.Success;
        ssWarning:   LAccent := Tokens.Warning;
      else
        LAccent := Tokens.InkMuted;
      end;
      LBadgeR := RectF(LTitleX, LHR.Top + 6, LTitleX + 36, LHR.Bottom - 6);
      Canvas.Fill.Color := HbScaleAlpha(LAccent, 0.14);
      Canvas.FillRect(LBadgeR, 4, 4, AllCorners, 1.0);
      Canvas.Fill.Color := LAccent;
      Canvas.Font.Size := 10.5;
      Canvas.Font.Style := [TFontStyle.fsBold];
      Canvas.FillText(LBadgeR, LSlot.Def.StepBadge, False, 1.0, [],
        TTextAlign.Center, TTextAlign.Center);
      LTitleX := LBadgeR.Right + 8.0;
    end;

    Canvas.Fill.Color := Tokens.Ink;
    Canvas.Font.Size := 12.5;
    Canvas.Font.Style := [TFontStyle.fsBold];
    Canvas.FillText(RectF(LTitleX, LHR.Top, LHR.Right - 10, LHR.Bottom),
      LSlot.Def.Title, False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
  end;
end;

end.

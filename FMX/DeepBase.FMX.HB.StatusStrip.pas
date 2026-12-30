{ 1. 复用检查：现有最近邻是 DeepBase/VCL/DeepBase.VCL.HB.StatusStrip.pas:THbStatusStrip 与 DeepBase/Core/DeepBase.HB.StatusStrip.Types.pas:THbStatusStripLayout（实际读取）。
  2. 不复用理由：VCL 版本依赖 Winapi.GDIPOBJ / THbPopupMenu / Vcl.Controls，无法跨平台用于 FMX；纯 RTL 布局引擎不含矢量绘制、鼠标点击与命令路由回调。
  3. 落位：DeepBase/FMX/ 既有 Layout 条目（同级 DeepBase.FMX.HB.Controls.pas / CommandPalette.pas）。 }

unit DeepBase.FMX.HB.StatusStrip;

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
  DeepBase.EHAI.Types,
  DeepBase.HB.Core,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router,
  DeepBase.HB.StatusStrip.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.Controls,
  DeepBase.FMX.HB.Controls.Primitives;

type
  THbFmxStatusStripOverflowEvent = procedure(Sender: TObject;
    const AOverflowIds: TArray<string>) of object;

  /// <summary>
  /// Cross-platform FMX three-slot (Left / Center / Right) status strip
  /// (38 DIP top control bar / 26 DIP bottom strip) consuming
  /// THbStatusStripLayout for narrow-width priority overflow folding and
  /// THbCommandRouter for action execution.
  /// </summary>
  THbFmxStatusStrip = class(THbFmxControl)
  private
    FStripRole: THbStatusStripRole;
    FHeightDip: Single;
    FItems: TList<THbStatusStripItem>;
    FCustomControls: TDictionary<string, TControl>;
    FLayout: THbStatusStripLayoutResult;
    FHoveredIndex: Integer;
    FPressedIndex: Integer;
    FFocusedIndex: Integer;
    FHoveredOverflow: Boolean;
    FCommandRouter: THbCommandRouter;
    FOnItemClick: THbStatusStripItemClickEvent;
    FOnOverflowClick: THbFmxStatusStripOverflowEvent;

    procedure SetStripRole(AValue: THbStatusStripRole);
    function MeasureItemWidthPx(const AItem: THbStatusStripItem;
      ACustom: TControl): Integer;
    procedure RecalcLayout;
    function ToneColors(ATone: THbBadgeTone; const Tokens: THbTokens;
      out AFg, ABg: TAlphaColor): Boolean;
    function HitTestIndex(X, Y: Single; out AIsOverflow: Boolean): Integer;
    function FindItemIndexById(const AItemId: string): Integer;
    function IsItemActionBound(const AItem: THbStatusStripItem): Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Resize; override;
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

    function AddItem(const AItem: THbStatusStripItem;
      ACustomControl: TControl = nil): Integer;
    function UpdateItemCaption(const AItemId, ACaption: string): Boolean;
    function UpdateItemTone(const AItemId: string; ATone: THbBadgeTone): Boolean;
    function RemoveItem(const AItemId: string): Boolean;
    procedure ClearItems;
    function ItemCount: Integer;
    function GetLayoutResult: THbStatusStripLayoutResult;
    function GetOverflowItemIds: TArray<string>;
    function SimulateItemClick(const AItemId: string): Boolean;
    function ValidateBoundActions(out AUnboundIds: TArray<string>): Boolean;
    procedure BindAssistanceMode(AMode: TUserAssistanceMode);

    property CommandRouter: THbCommandRouter
      read FCommandRouter write FCommandRouter;
    property HeightDip: Single read FHeightDip;
    property FocusedItemIndex: Integer read FFocusedIndex write FFocusedIndex;
  published
    property Align;
    property Anchors;
    property Enabled;
    property TabOrder;
    property TabStop;
    property Visible;
    property StripRole: THbStatusStripRole
      read FStripRole write SetStripRole default srTopControlBar;
    property OnItemClick: THbStatusStripItemClickEvent
      read FOnItemClick write FOnItemClick;
    property OnOverflowClick: THbFmxStatusStripOverflowEvent
      read FOnOverflowClick write FOnOverflowClick;
  end;

  THbStatusStrip = THbFmxStatusStrip;

implementation

{ THbFmxStatusStrip }

constructor THbFmxStatusStrip.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FStripRole := srTopControlBar;
  FHeightDip := THbStatusStripLayout.DefaultHeightDip(FStripRole);
  FItems := TList<THbStatusStripItem>.Create;
  FCustomControls := TDictionary<string, TControl>.Create;
  FHoveredIndex := -1;
  FPressedIndex := -1;
  FFocusedIndex := -1;
  FHoveredOverflow := False;
  CanFocus := True;
  TabStop := True;
  Cursor := crHandPoint;
  Width := 680;
  Height := FHeightDip;
end;

destructor THbFmxStatusStrip.Destroy;
var
  LCtrl: TControl;
begin
  for LCtrl in FCustomControls.Values do
    if Assigned(LCtrl) then
    begin
      LCtrl.RemoveFreeNotification(Self);
      if LCtrl.Parent = Self then
        LCtrl.Parent := nil;
    end;
  FreeAndNil(FCustomControls);
  FreeAndNil(FItems);
  inherited Destroy;
end;

procedure THbFmxStatusStrip.Notification(AComponent: TComponent;
  Operation: TOperation);
var
  LPair: TPair<string, TControl>;
  LKey: string;
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and Assigned(FCustomControls) then
  begin
    LKey := '';
    for LPair in FCustomControls do
      if LPair.Value = AComponent then
      begin
        LKey := LPair.Key;
        Break;
      end;
    if LKey <> '' then
      FCustomControls.Remove(LKey);
  end;
end;

procedure THbFmxStatusStrip.SetStripRole(AValue: THbStatusStripRole);
begin
  if FStripRole = AValue then
    Exit;
  FStripRole := AValue;
  FHeightDip := THbStatusStripLayout.DefaultHeightDip(FStripRole);
  Height := FHeightDip;
  RecalcLayout;
  Repaint;
end;

function THbFmxStatusStrip.FindItemIndexById(const AItemId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
    if SameText(FItems[I].Id, AItemId) then
      Exit(I);
  Result := -1;
end;

function THbFmxStatusStrip.IsItemActionBound(
  const AItem: THbStatusStripItem): Boolean;
begin
  Result := Assigned(FOnItemClick) or
    (Assigned(FCommandRouter) and FCommandRouter.CommandExists(AItem.Id));
end;

function THbFmxStatusStrip.MeasureItemWidthPx(const AItem: THbStatusStripItem;
  ACustom: TControl): Integer;
var
  LPad: Single;
begin
  if AItem.Kind = sikHairlineDivider then
    Exit(1);
  if AItem.Kind = sikCustomControl then
  begin
    if Assigned(ACustom) and (ACustom.Width > 0) then
      Exit(Round(ACustom.Width));
    if AItem.PreferredWidthDip > 0 then
      Exit(Round(AItem.PreferredWidthDip));
    Exit(80);
  end;
  if AItem.PreferredWidthDip > 0 then
    Exit(Max(24, Round(AItem.PreferredWidthDip)));
  LPad := 16.0;
  case AItem.Kind of
    sikDotLabel:     LPad := 26.0;
    sikPillBadge:    LPad := 22.0;
    sikActionButton: LPad := 24.0;
  end;
  Result := Max(28, Round(Max(32.0, Length(AItem.Caption) * 8.0 + LPad)));
end;

procedure THbFmxStatusStrip.RecalcLayout;
var
  LArr: TArray<THbStatusStripItem>;
  LWidths: TArray<Integer>;
  I: Integer;
  LCtrl: TControl;
  LPlaced: THbStatusStripPlacedItem;
begin
  LArr := FItems.ToArray;
  SetLength(LWidths, Length(LArr));
  for I := 0 to High(LArr) do
  begin
    LCtrl := nil;
    if LArr[I].Kind = sikCustomControl then
      FCustomControls.TryGetValue(LArr[I].Id, LCtrl);
    LWidths[I] := MeasureItemWidthPx(LArr[I], LCtrl);
  end;

  FLayout := THbStatusStripLayout.ComputeLayout(LArr, LWidths,
    Max(40, Round(Width)), Max(20, Round(Height)), 96);

  for I := 0 to High(FLayout.Placed) do
  begin
    LPlaced := FLayout.Placed[I];
    if (LPlaced.ItemIndex >= 0) and (LPlaced.ItemIndex < FItems.Count) and
       (FItems[LPlaced.ItemIndex].Kind = sikCustomControl) and
       FCustomControls.TryGetValue(LPlaced.ItemId, LCtrl) and Assigned(LCtrl) then
    begin
      LCtrl.Visible := (not LPlaced.Overflowed) and FItems[LPlaced.ItemIndex].Visible;
      if LCtrl.Visible then
        LCtrl.SetBounds(LPlaced.BoundsPx.Left, LPlaced.BoundsPx.Top,
          LPlaced.BoundsPx.Width, LPlaced.BoundsPx.Height);
    end;
  end;
end;

procedure THbFmxStatusStrip.Resize;
begin
  inherited Resize;
  RecalcLayout;
end;

function THbFmxStatusStrip.AddItem(const AItem: THbStatusStripItem;
  ACustomControl: TControl): Integer;
var
  LIdx: Integer;
begin
  if Trim(AItem.Id) = '' then
    raise EHbStatusStripException.Create('StatusStrip item Id cannot be empty.');
  LIdx := FindItemIndexById(AItem.Id);
  if LIdx >= 0 then
    FItems[LIdx] := AItem
  else
    LIdx := FItems.Add(AItem);
  if Assigned(ACustomControl) then
  begin
    ACustomControl.FreeNotification(Self);
    ACustomControl.Parent := Self;
    FCustomControls.AddOrSetValue(AItem.Id, ACustomControl);
  end;
  RecalcLayout;
  Repaint;
  Result := LIdx;
end;

function THbFmxStatusStrip.UpdateItemCaption(const AItemId,
  ACaption: string): Boolean;
var
  LIdx: Integer;
  LItem: THbStatusStripItem;
begin
  LIdx := FindItemIndexById(AItemId);
  if LIdx < 0 then
    Exit(False);
  LItem := FItems[LIdx];
  LItem.Caption := ACaption;
  FItems[LIdx] := LItem;
  RecalcLayout;
  Repaint;
  Result := True;
end;

function THbFmxStatusStrip.UpdateItemTone(const AItemId: string;
  ATone: THbBadgeTone): Boolean;
var
  LIdx: Integer;
  LItem: THbStatusStripItem;
begin
  LIdx := FindItemIndexById(AItemId);
  if LIdx < 0 then
    Exit(False);
  LItem := FItems[LIdx];
  LItem.Tone := ATone;
  FItems[LIdx] := LItem;
  Repaint;
  Result := True;
end;

function THbFmxStatusStrip.RemoveItem(const AItemId: string): Boolean;
var
  LIdx: Integer;
  LCtrl: TControl;
begin
  LIdx := FindItemIndexById(AItemId);
  if LIdx < 0 then
    Exit(False);
  if FCustomControls.TryGetValue(AItemId, LCtrl) then
  begin
    if Assigned(LCtrl) then
    begin
      LCtrl.RemoveFreeNotification(Self);
      if LCtrl.Parent = Self then
        LCtrl.Parent := nil;
    end;
    FCustomControls.Remove(AItemId);
  end;
  FItems.Delete(LIdx);
  RecalcLayout;
  Repaint;
  Result := True;
end;

procedure THbFmxStatusStrip.ClearItems;
var
  LCtrl: TControl;
begin
  for LCtrl in FCustomControls.Values do
    if Assigned(LCtrl) then
    begin
      LCtrl.RemoveFreeNotification(Self);
      if LCtrl.Parent = Self then
        LCtrl.Parent := nil;
    end;
  FCustomControls.Clear;
  FItems.Clear;
  FHoveredIndex := -1;
  FPressedIndex := -1;
  FFocusedIndex := -1;
  RecalcLayout;
  Repaint;
end;

function THbFmxStatusStrip.ItemCount: Integer;
begin
  Result := FItems.Count;
end;

function THbFmxStatusStrip.GetLayoutResult: THbStatusStripLayoutResult;
begin
  RecalcLayout;
  Result := FLayout;
end;

function THbFmxStatusStrip.GetOverflowItemIds: TArray<string>;
begin
  RecalcLayout;
  Result := Copy(FLayout.OverflowIds);
end;

function THbFmxStatusStrip.SimulateItemClick(const AItemId: string): Boolean;
var
  LIdx: Integer;
  LItem: THbStatusStripItem;
begin
  LIdx := FindItemIndexById(AItemId);
  if LIdx < 0 then
    Exit(False);
  LItem := FItems[LIdx];
  if (not LItem.Visible) or (not LItem.Enabled) or
     (LItem.Kind = sikHairlineDivider) then
    Exit(False);
  Result := False;
  if Assigned(FCommandRouter) and FCommandRouter.CommandExists(LItem.Id) then
    Result := FCommandRouter.ExecuteCommand(LItem.Id);
  if Assigned(FOnItemClick) then
  begin
    FOnItemClick(Self, LItem.Id);
    Result := True;
  end;
end;

function THbFmxStatusStrip.ValidateBoundActions(
  out AUnboundIds: TArray<string>): Boolean;
var
  LList: TList<string>;
  I: Integer;
begin
  LList := TList<string>.Create;
  try
    for I := 0 to FItems.Count - 1 do
      if FItems[I].RequiresBoundHandler and (not IsItemActionBound(FItems[I])) then
        LList.Add(FItems[I].Id);
    AUnboundIds := LList.ToArray;
    Result := LList.Count = 0;
  finally
    LList.Free;
  end;
end;

procedure THbFmxStatusStrip.BindAssistanceMode(AMode: TUserAssistanceMode);
begin
  if Assigned(FCommandRouter) then
    FCommandRouter.AssistanceMode := AMode;
  Repaint;
end;

function THbFmxStatusStrip.ToneColors(ATone: THbBadgeTone;
  const Tokens: THbTokens; out AFg, ABg: TAlphaColor): Boolean;
begin
  Result := True;
  case ATone of
    btBrand:      begin AFg := Tokens.Primary;    ABg := Tokens.Soft; end;
    btSuccess:    begin AFg := Tokens.Success;    ABg := Tokens.SuccessSoft; end;
    btWarning:    begin AFg := Tokens.Warning;    ABg := Tokens.WarningSoft; end;
    btDanger:     begin AFg := Tokens.Danger;     ABg := Tokens.DangerSoft; end;
    btChange:     begin AFg := Tokens.Change;     ABg := Tokens.ChangeSoft; end;
    btNotice:     begin AFg := Tokens.Notice;     ABg := Tokens.NoticeSoft; end;
    btUnresolved: begin AFg := Tokens.Unresolved; ABg := Tokens.UnresolvedSoft; end;
  else
    AFg := Tokens.InkMuted;
    ABg := Tokens.Surface;
  end;
end;

function THbFmxStatusStrip.HitTestIndex(X, Y: Single;
  out AIsOverflow: Boolean): Integer;
var
  I: Integer;
  LR: TRect;
  LPt: TPointF;
begin
  AIsOverflow := False;
  Result := -1;
  LPt := PointF(X, Y);
  if FLayout.HasOverflowButton then
  begin
    LR := FLayout.OverflowButtonRect;
    if RectF(LR.Left, LR.Top, LR.Right, LR.Bottom).Contains(LPt) then
    begin
      AIsOverflow := True;
      Exit;
    end;
  end;
  for I := 0 to High(FLayout.Placed) do
    if (not FLayout.Placed[I].Overflowed) and
       (FLayout.Placed[I].ItemIndex >= 0) and
       (FLayout.Placed[I].ItemIndex < FItems.Count) then
    begin
      LR := FLayout.Placed[I].BoundsPx;
      if RectF(LR.Left, LR.Top, LR.Right, LR.Bottom).Contains(LPt) then
        Exit(FLayout.Placed[I].ItemIndex);
    end;
end;

procedure THbFmxStatusStrip.MouseMove(Shift: TShiftState; X, Y: Single);
var
  LIsOvf: Boolean;
  LIdx: Integer;
begin
  inherited;
  if not Enabled then
    Exit;
  LIdx := HitTestIndex(X, Y, LIsOvf);
  if (LIdx <> FHoveredIndex) or (LIsOvf <> FHoveredOverflow) then
  begin
    FHoveredIndex := LIdx;
    FHoveredOverflow := LIsOvf;
    Repaint;
  end;
end;

procedure THbFmxStatusStrip.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Single);
var
  LIsOvf: Boolean;
begin
  inherited;
  if (not Enabled) or (Button <> TMouseButton.mbLeft) then
    Exit;
  if CanFocus then
    SetFocus;
  FPressedIndex := HitTestIndex(X, Y, LIsOvf);
  if FPressedIndex >= 0 then
    FFocusedIndex := FPressedIndex;
  Repaint;
end;

procedure THbFmxStatusStrip.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Single);
var
  LIsOvf: Boolean;
  LIdx, LOld: Integer;
begin
  inherited;
  LOld := FPressedIndex;
  FPressedIndex := -1;
  if (not Enabled) or (Button <> TMouseButton.mbLeft) then
  begin
    Repaint;
    Exit;
  end;
  LIdx := HitTestIndex(X, Y, LIsOvf);
  if LIsOvf then
  begin
    if Assigned(FOnOverflowClick) then
      FOnOverflowClick(Self, Copy(FLayout.OverflowIds));
  end
  else if (LIdx >= 0) and (LIdx = LOld) then
    SimulateItemClick(FItems[LIdx].Id);
  Repaint;
end;

procedure THbFmxStatusStrip.DoMouseLeave;
begin
  inherited;
  if (FHoveredIndex <> -1) or (FPressedIndex <> -1) or FHoveredOverflow then
  begin
    FHoveredIndex := -1;
    FPressedIndex := -1;
    FHoveredOverflow := False;
    Repaint;
  end;
end;

procedure THbFmxStatusStrip.KeyDown(var Key: Word; var KeyChar: WideChar;
  Shift: TShiftState);
begin
  if (not Enabled) or (FItems.Count = 0) then
  begin
    inherited;
    Exit;
  end;
  case Key of
    vkLeft:
      begin
        if FFocusedIndex <= 0 then
          FFocusedIndex := 0
        else
          Dec(FFocusedIndex);
        Key := 0;
        Repaint;
      end;
    vkRight:
      begin
        if FFocusedIndex < 0 then
          FFocusedIndex := 0
        else if FFocusedIndex < FItems.Count - 1 then
          Inc(FFocusedIndex);
        Key := 0;
        Repaint;
      end;
    vkReturn, vkSpace:
      if (FFocusedIndex >= 0) and (FFocusedIndex < FItems.Count) then
      begin
        SimulateItemClick(FItems[FFocusedIndex].Id);
        Key := 0;
      end;
  else
    inherited;
  end;
end;

procedure THbFmxStatusStrip.DrawHbControl(const Canvas: TCanvas;
  const ARect: TRectF; const Tokens: THbTokens);
var
  I: Integer;
  LPlaced: THbStatusStripPlacedItem;
  LItem: THbStatusStripItem;
  LR, LOvfR, LDotR: TRectF;
  LFg, ABg: TAlphaColor;
  LAlpha: Single;
  LState: THbControlState;
begin
  RecalcLayout;
  LState := GetEffectiveState;
  Canvas.Font.Family := Tokens.FontFamily;

  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := Tokens.SurfaceAlt;
  Canvas.FillRect(ARect, 0, 0, [], 1.0);
  Canvas.Stroke.Kind := TBrushKind.Solid;
  Canvas.Stroke.Color := Tokens.Border;
  Canvas.Stroke.Thickness := 1.0;
  if FStripRole = srTopControlBar then
    Canvas.DrawLine(PointF(ARect.Left, ARect.Bottom - 0.5),
      PointF(ARect.Right, ARect.Bottom - 0.5), 1.0)
  else
    Canvas.DrawLine(PointF(ARect.Left, ARect.Top + 0.5),
      PointF(ARect.Right, ARect.Top + 0.5), 1.0);

  for I := 0 to High(FLayout.Placed) do
  begin
    LPlaced := FLayout.Placed[I];
    if LPlaced.Overflowed or (LPlaced.ItemIndex < 0) or
       (LPlaced.ItemIndex >= FItems.Count) then
      Continue;
    LItem := FItems[LPlaced.ItemIndex];
    if LItem.Kind = sikCustomControl then
      Continue;

    LR := RectF(ARect.Left + LPlaced.BoundsPx.Left,
      ARect.Top + LPlaced.BoundsPx.Top,
      ARect.Left + LPlaced.BoundsPx.Right,
      ARect.Top + LPlaced.BoundsPx.Bottom);
    LAlpha := IfThen(Enabled and LItem.Enabled, 1.0, 0.45);
    ToneColors(LItem.Tone, Tokens, LFg, ABg);

    case LItem.Kind of
      sikHairlineDivider:
        begin
          Canvas.Stroke.Color := Tokens.Border;
          Canvas.Stroke.Thickness := 1.0;
          Canvas.DrawLine(PointF(LR.Left, LR.Top + 4),
            PointF(LR.Left, LR.Bottom - 4), 1.0);
        end;
      sikPillBadge, sikActionButton:
        begin
          if (LPlaced.ItemIndex = FPressedIndex) and LItem.Enabled then
            Canvas.Fill.Color := HbScaleAlpha(LFg, 0.24)
          else if (LPlaced.ItemIndex = FHoveredIndex) and LItem.Enabled then
            Canvas.Fill.Color := HbScaleAlpha(LFg, 0.14)
          else
            Canvas.Fill.Color := ABg;
          Canvas.FillRect(LR, 6, 6, AllCorners, LAlpha);
          Canvas.Stroke.Color := LFg;
          Canvas.Stroke.Thickness := 1.0;
          Canvas.DrawRect(LR, 6, 6, AllCorners, LAlpha);
          Canvas.Fill.Color := LFg;
          Canvas.Font.Size := IfThen(FStripRole = srTopControlBar, 11.5, 10.5);
          Canvas.Font.Style := [TFontStyle.fsBold];
          Canvas.FillText(LR, LItem.Caption, False, LAlpha, [],
            TTextAlign.Center, TTextAlign.Center);
        end;
      sikDotLabel:
        begin
          LDotR := RectF(LR.Left + 4, (LR.Top + LR.Bottom) * 0.5 - 4,
            LR.Left + 12, (LR.Top + LR.Bottom) * 0.5 + 4);
          Canvas.Fill.Color := LFg;
          Canvas.FillEllipse(LDotR, LAlpha);
          Canvas.Fill.Color := Tokens.Ink;
          Canvas.Font.Size := IfThen(FStripRole = srTopControlBar, 11.5, 10.5);
          Canvas.Font.Style := [];
          Canvas.FillText(RectF(LDotR.Right + 6, LR.Top, LR.Right, LR.Bottom),
            LItem.Caption, False, LAlpha, [],
            TTextAlign.Leading, TTextAlign.Center);
        end;
      sikText:
        begin
          Canvas.Fill.Color := Tokens.InkMuted;
          Canvas.Font.Size := IfThen(FStripRole = srTopControlBar, 11.5, 10.5);
          Canvas.Font.Style := [];
          Canvas.FillText(LR, LItem.Caption, False, LAlpha, [],
            TTextAlign.Leading, TTextAlign.Center);
        end;
    end;

    if (LPlaced.ItemIndex = FFocusedIndex) and (LState = stFocused) then
    begin
      Canvas.Stroke.Color := Tokens.FocusRing;
      Canvas.Stroke.Thickness := 2.0;
      Canvas.DrawRect(LR, 6, 6, AllCorners, 1.0);
    end;
  end;

  if FLayout.HasOverflowButton then
  begin
    LOvfR := RectF(ARect.Left + FLayout.OverflowButtonRect.Left,
      ARect.Top + FLayout.OverflowButtonRect.Top,
      ARect.Left + FLayout.OverflowButtonRect.Right,
      ARect.Top + FLayout.OverflowButtonRect.Bottom);
    if FHoveredOverflow then
      Canvas.Fill.Color := Tokens.Soft
    else
      Canvas.Fill.Color := Tokens.Surface;
    Canvas.FillRect(LOvfR, 6, 6, AllCorners, 1.0);
    Canvas.Stroke.Color := Tokens.Border;
    Canvas.Stroke.Thickness := 1.0;
    Canvas.DrawRect(LOvfR, 6, 6, AllCorners, 1.0);
    Canvas.Fill.Color := Tokens.Ink;
    Canvas.Font.Size := 12.0;
    Canvas.Font.Style := [TFontStyle.fsBold];
    Canvas.FillText(LOvfR, '...', False, 1.0, [],
      TTextAlign.Center, TTextAlign.Center);
  end;
end;

end.

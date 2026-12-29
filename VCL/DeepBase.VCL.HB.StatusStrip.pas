{ ============================================================================
  DeepBase.VCL.HB.StatusStrip - Top Control Bar & Bottom Status Strip Control

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: WP2 THbStatusStrip:
               - Three-slot (Left / Center / Right) vector container
               - TopControlBar (38 DIP) / BottomStatusBar (26 DIP)
               - Text, Dot+Label, Pill/Badge, ActionButton, HairlineDivider, CustomControl
               - Priority-based narrow-window folding into WP6 THbPopupMenu
  ============================================================================ }

unit DeepBase.VCL.HB.StatusStrip;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  {$ENDIF}
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.EHAI.Types,
  DeepBase.HB.Core,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router,
  DeepBase.HB.StatusStrip.Types,
  DeepBase.HB.Menu.Types,
  DeepBase.ICS.Contracts,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Status,
  DeepBase.VCL.HB.Menu;

type
  THbStatusStrip = class(THbCustomControl)
  private
    FStripRole: THbStatusStripRole;
    FHeightDip: Single;
    FItems: TList<THbStatusStripItem>;
    FCustomControls: TDictionary<string, TControl>;
    FLayout: THbStatusStripLayoutResult;
    FHoveredIndex: Integer;
    FPressedIndex: Integer;
    FHoveredOverflow: Boolean;
    FOverflowMenu: THbPopupMenu;
    FCommandRouter: THbCommandRouter;
    FOnItemClick: THbStatusStripItemClickEvent;
    procedure SetStripRole(AValue: THbStatusStripRole);
    function MeasureItemWidthPx(const AItem: THbStatusStripItem; ACustom: TControl): Integer;
    procedure RecalcLayout;
    function ToneColors(ATone: THbBadgeTone; const ATokens: THbTokens; out AFg, ABg: TAlphaColor): Boolean;
    function HitTestIndex(X, Y: Integer; out AIsOverflow: Boolean): Integer;
    procedure ShowOverflowMenu;
    procedure HandleOverflowItemExecute(Sender: TObject; AItem: THbMenuItem);
    function FindItemIndexById(const AItemId: string): Integer;
    function IsItemActionBound(const AItem: THbStatusStripItem): Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Paint; override;
    procedure Resize; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetBounds(ALeft, ATop, AWidth, AHeight: Integer); override;

    function AddItem(const AItem: THbStatusStripItem; ACustomControl: TControl = nil): Integer;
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
    procedure SyncFlowShield(const AShield: TIcsFlowShieldAccumulator);

    property CommandRouter: THbCommandRouter read FCommandRouter write FCommandRouter;
    property HeightDip: Single read FHeightDip;
    property OverflowMenu: THbPopupMenu read FOverflowMenu;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property TabStop;
    property StripRole: THbStatusStripRole read FStripRole write SetStripRole default srTopControlBar;
    property OnItemClick: THbStatusStripItemClickEvent read FOnItemClick write FOnItemClick;
  end;

implementation

constructor THbStatusStrip.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque, csAcceptsControls];
  DoubleBuffered := True;
  FStripRole := srTopControlBar;
  FHeightDip := THbStatusStripLayout.DefaultHeightDip(FStripRole);
  FItems := TList<THbStatusStripItem>.Create;
  FCustomControls := TDictionary<string, TControl>.Create;
  FOverflowMenu := THbPopupMenu.Create(Self);
  FHoveredIndex := -1;
  FPressedIndex := -1;
  Height := ScalePixels(FHeightDip);
end;

destructor THbStatusStrip.Destroy;
var
  LCtrl: TControl;
begin
  for LCtrl in FCustomControls.Values do
    if Assigned(LCtrl) then
      LCtrl.RemoveFreeNotification(Self);
  FreeAndNil(FCustomControls);
  FreeAndNil(FItems);
  inherited Destroy;
end;

procedure THbStatusStrip.Notification(AComponent: TComponent; Operation: TOperation);
var
  LPair: TPair<string, TControl>;
  LKeyToRemove: string;
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and Assigned(FCustomControls) then
  begin
    LKeyToRemove := '';
    for LPair in FCustomControls do
      if LPair.Value = AComponent then
      begin
        LKeyToRemove := LPair.Key;
        Break;
      end;
    if LKeyToRemove <> '' then
      FCustomControls.Remove(LKeyToRemove);
  end;
end;

procedure THbStatusStrip.SetStripRole(AValue: THbStatusStripRole);
begin
  if FStripRole = AValue then Exit;
  FStripRole := AValue;
  FHeightDip := THbStatusStripLayout.DefaultHeightDip(FStripRole);
  Height := ScalePixels(FHeightDip);
  RecalcLayout;
  Invalidate;
end;

function THbStatusStrip.FindItemIndexById(const AItemId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
    if SameText(FItems[I].Id, AItemId) then
      Exit(I);
  Result := -1;
end;

function THbStatusStrip.AddItem(const AItem: THbStatusStripItem; ACustomControl: TControl): Integer;
begin
  Result := FItems.Add(AItem);
  if (AItem.Kind = sikCustomControl) and Assigned(ACustomControl) then
  begin
    ACustomControl.Parent := Self;
    ACustomControl.FreeNotification(Self);
    FCustomControls.AddOrSetValue(LowerCase(AItem.Id), ACustomControl);
  end;
  RecalcLayout;
  Invalidate;
end;

function THbStatusStrip.UpdateItemCaption(const AItemId, ACaption: string): Boolean;
var
  LIdx: Integer;
  LItem: THbStatusStripItem;
begin
  LIdx := FindItemIndexById(AItemId);
  if LIdx < 0 then Exit(False);
  LItem := FItems[LIdx];
  LItem.Caption := ACaption;
  FItems[LIdx] := LItem;
  RecalcLayout;
  Invalidate;
  Result := True;
end;

function THbStatusStrip.UpdateItemTone(const AItemId: string; ATone: THbBadgeTone): Boolean;
var
  LIdx: Integer;
  LItem: THbStatusStripItem;
begin
  LIdx := FindItemIndexById(AItemId);
  if LIdx < 0 then Exit(False);
  LItem := FItems[LIdx];
  LItem.Tone := ATone;
  FItems[LIdx] := LItem;
  Invalidate;
  Result := True;
end;

function THbStatusStrip.RemoveItem(const AItemId: string): Boolean;
var
  LIdx: Integer;
  LCtrl: TControl;
begin
  LIdx := FindItemIndexById(AItemId);
  if LIdx < 0 then Exit(False);
  if FCustomControls.TryGetValue(LowerCase(AItemId), LCtrl) then
  begin
    if Assigned(LCtrl) then
    begin
      LCtrl.RemoveFreeNotification(Self);
      if LCtrl.Parent = Self then LCtrl.Parent := nil;
    end;
    FCustomControls.Remove(LowerCase(AItemId));
  end;
  FItems.Delete(LIdx);
  RecalcLayout;
  Invalidate;
  Result := True;
end;

procedure THbStatusStrip.ClearItems;
var
  LCtrl: TControl;
begin
  for LCtrl in FCustomControls.Values do
    if Assigned(LCtrl) then
    begin
      LCtrl.RemoveFreeNotification(Self);
      if LCtrl.Parent = Self then LCtrl.Parent := nil;
    end;
  FCustomControls.Clear;
  FItems.Clear;
  RecalcLayout;
  Invalidate;
end;

function THbStatusStrip.ItemCount: Integer;
begin
  Result := FItems.Count;
end;

function THbStatusStrip.GetLayoutResult: THbStatusStripLayoutResult;
begin
  Result := FLayout;
end;

function THbStatusStrip.GetOverflowItemIds: TArray<string>;
begin
  Result := Copy(FLayout.OverflowIds);
end;

function THbStatusStrip.IsItemActionBound(const AItem: THbStatusStripItem): Boolean;
begin
  if not AItem.RequiresBoundHandler then
    Exit(True);
  if Assigned(FOnItemClick) then
    Exit(True);
  if Assigned(FCommandRouter) and (Trim(AItem.Id) <> '') and FCommandRouter.CommandExists(AItem.Id) then
    Exit(True);
  Result := False;
end;

function THbStatusStrip.ValidateBoundActions(out AUnboundIds: TArray<string>): Boolean;
var
  I: Integer;
  Unbound: TList<string>;
begin
  Unbound := TList<string>.Create;
  try
    for I := 0 to FItems.Count - 1 do
    begin
      if FItems[I].Visible and FItems[I].RequiresBoundHandler and (not IsItemActionBound(FItems[I])) then
        Unbound.Add(FItems[I].Id);
    end;
    AUnboundIds := Unbound.ToArray;
    Result := Length(AUnboundIds) = 0;
  finally
    Unbound.Free;
  end;
end;

procedure THbStatusStrip.BindAssistanceMode(AMode: TUserAssistanceMode);
var
  Idx: Integer;
  CaptionStr: string;
  ToneVal: THbBadgeTone;
  Item: THbStatusStripItem;
begin
  case AMode of
    uamPureTool:
    begin
      CaptionStr := HbUiTr('hb.status.pure', '纯工具直控 · 0 AI');
      ToneVal := btNeutral;
    end;
    uamDeterministicAssist:
    begin
      CaptionStr := HbUiTr('hb.status.rule', '规则辅助');
      ToneVal := btNotice;
    end;
  else
    CaptionStr := HbUiTr('hb.status.collab', '协同会意');
    ToneVal := btBrand;
  end;

  Idx := FindItemIndexById('ics.assist_mode');
  if Idx >= 0 then
  begin
    Item := FItems[Idx];
    Item.Caption := CaptionStr;
    Item.Tone := ToneVal;
    Item.Visible := True;
    FItems[Idx] := Item;
    RecalcLayout;
    Invalidate;
  end
  else
  begin
    Item := THbStatusStripItem.Create('ics.assist_mode', CaptionStr, ssRight,
      sikPillBadge, 108, ToneVal);
    AddItem(Item);
  end;
end;

procedure THbStatusStrip.SyncFlowShield(const AShield: TIcsFlowShieldAccumulator);
var
  Idx: Integer;
  TextStr: string;
  Item: THbStatusStripItem;
  ToneVal: THbBadgeTone;
begin
  TextStr := AShield.BuildNeutralStatusText;
  if AShield.AssistanceMode = uamPureTool then
    ToneVal := btNeutral
  else
    ToneVal := btNotice;

  Idx := FindItemIndexById('ics.flow_shield');
  if TextStr = '' then
  begin
    if Idx >= 0 then
    begin
      Item := FItems[Idx];
      Item.Visible := False;
      FItems[Idx] := Item;
      RecalcLayout;
      Invalidate;
    end;
    Exit;
  end;

  if Idx >= 0 then
  begin
    Item := FItems[Idx];
    Item.Caption := TextStr;
    Item.Tone := ToneVal;
    Item.Visible := True;
    FItems[Idx] := Item;
    RecalcLayout;
    Invalidate;
  end
  else
  begin
    Item := THbStatusStripItem.Create('ics.flow_shield', TextStr, ssLeft,
      sikText, 35, ToneVal);
    AddItem(Item);
  end;
end;

function THbStatusStrip.MeasureItemWidthPx(const AItem: THbStatusStripItem; ACustom: TControl): Integer;
var
  LPPI, I: Integer;
  LTextDip: Single;
begin
  LPPI := Max(96, GetControlPPI);
  if AItem.Kind = sikHairlineDivider then
    Exit(Max(1, THbStatusStripLayout.ScaleDipToPx(1.0, LPPI)));
  if (AItem.Kind = sikCustomControl) and Assigned(ACustom) then
  begin
    if AItem.PreferredWidthDip > 0 then
      Exit(THbStatusStripLayout.ScaleDipToPx(AItem.PreferredWidthDip, LPPI));
    Exit(Max(24, ACustom.Width));
  end;
  if AItem.PreferredWidthDip > 0 then
    Exit(Max(24, THbStatusStripLayout.ScaleDipToPx(AItem.PreferredWidthDip, LPPI)));
  LTextDip := 0.0;
  for I := 1 to Length(AItem.Caption) do
    if Ord(AItem.Caption[I]) > 255 then
      LTextDip := LTextDip + 13.5
    else
      LTextDip := LTextDip + 7.8;
  case AItem.Kind of
    sikDotLabel: Result := THbStatusStripLayout.ScaleDipToPx(LTextDip + 26.0, LPPI);
    sikPillBadge: Result := THbStatusStripLayout.ScaleDipToPx(LTextDip + 22.0, LPPI);
    sikActionButton: Result := THbStatusStripLayout.ScaleDipToPx(LTextDip + 24.0, LPPI);
    else Result := THbStatusStripLayout.ScaleDipToPx(LTextDip + 14.0, LPPI);
  end;
  Result := Max(THbStatusStripLayout.ScaleDipToPx(Max(24.0, AItem.MinWidthDip), LPPI), Result);
end;

procedure THbStatusStrip.RecalcLayout;
var
  LArr: TArray<THbStatusStripItem>;
  LWidths: TArray<Integer>;
  I: Integer;
  LCtrl: TControl;
begin
  LArr := FItems.ToArray;
  SetLength(LWidths, Length(LArr));
  for I := 0 to High(LArr) do
  begin
    // RT-Z07 Anti-Placebo Guard: hide unbound feedback/action buttons silently
    if LArr[I].RequiresBoundHandler and (not IsItemActionBound(LArr[I])) then
      LArr[I].Visible := False;
    LCtrl := nil;
    if LArr[I].Kind = sikCustomControl then
      FCustomControls.TryGetValue(LowerCase(LArr[I].Id), LCtrl);
    LWidths[I] := MeasureItemWidthPx(LArr[I], LCtrl);
  end;

  FLayout := THbStatusStripLayout.ComputeLayout(LArr, LWidths, Width, Height, GetControlPPI);

  for I := 0 to High(FLayout.Placed) do
    if (FLayout.Placed[I].ItemIndex < FItems.Count) and
       (FItems[FLayout.Placed[I].ItemIndex].Kind = sikCustomControl) and
       FCustomControls.TryGetValue(LowerCase(FLayout.Placed[I].ItemId), LCtrl) and
       Assigned(LCtrl) then
    begin
      LCtrl.Visible := not FLayout.Placed[I].Overflowed;
      if LCtrl.Visible then
        LCtrl.BoundsRect := FLayout.Placed[I].BoundsPx;
    end;
end;

function THbStatusStrip.ToneColors(ATone: THbBadgeTone; const ATokens: THbTokens;
  out AFg, ABg: TAlphaColor): Boolean;
begin
  Result := True;
  case ATone of
    btBrand: begin AFg := ATokens.Primary; ABg := HbColorWithAlpha(ATokens.Primary, 32); end;
    btSuccess: begin AFg := ATokens.Success; ABg := ATokens.SuccessSoft; end;
    btWarning: begin AFg := ATokens.Warning; ABg := ATokens.WarningSoft; end;
    btDanger: begin AFg := ATokens.Danger; ABg := ATokens.DangerSoft; end;
    btChange: begin AFg := ATokens.Change; ABg := ATokens.ChangeSoft; end;
    btNotice: begin AFg := ATokens.Notice; ABg := ATokens.NoticeSoft; end;
    btUnresolved: begin AFg := ATokens.Unresolved; ABg := ATokens.UnresolvedSoft; end;
    else begin AFg := ATokens.Ink; ABg := ATokens.Soft; end;
  end;
end;

function THbStatusStrip.HitTestIndex(X, Y: Integer; out AIsOverflow: Boolean): Integer;
var
  I: Integer;
  Pt: TPoint;
begin
  Result := -1;
  AIsOverflow := False;
  Pt := Point(X, Y);
  if FLayout.HasOverflowButton and PtInRect(FLayout.OverflowButtonRect, Pt) then
  begin
    AIsOverflow := True;
    Exit;
  end;
  for I := 0 to High(FLayout.Placed) do
    if (not FLayout.Placed[I].Overflowed) and PtInRect(FLayout.Placed[I].BoundsPx, Pt) then
      Exit(FLayout.Placed[I].ItemIndex);
end;

function THbStatusStrip.SimulateItemClick(const AItemId: string): Boolean;
var
  LIdx: Integer;
  LRec: THbCommandReceipt;
begin
  LIdx := FindItemIndexById(AItemId);
  if (LIdx < 0) or (not FItems[LIdx].Enabled) or (not FItems[LIdx].Visible) or
     (FItems[LIdx].Kind = sikHairlineDivider) then
    Exit(False);
  if FItems[LIdx].RequiresBoundHandler and (not IsItemActionBound(FItems[LIdx])) then
    Exit(False);

  Result := False;
  if Assigned(FCommandRouter) and FCommandRouter.CommandExists(FItems[LIdx].Id) then
    Result := FCommandRouter.TryExecuteCommand(FItems[LIdx].Id, '', LRec) and LRec.Accepted;

  if Assigned(FOnItemClick) then
  begin
    FOnItemClick(Self, FItems[LIdx].Id);
    Result := True;
  end
  else if not FItems[LIdx].RequiresBoundHandler then
    Result := True;
end;

procedure THbStatusStrip.HandleOverflowItemExecute(Sender: TObject; AItem: THbMenuItem);
begin
  if Assigned(AItem) then
    SimulateItemClick(AItem.Id);
end;

procedure THbStatusStrip.ShowOverflowMenu;
var
  LId: string;
  LIdx: Integer;
  LMItem: THbMenuItem;
  LPt: TPoint;
begin
  if Length(FLayout.OverflowIds) = 0 then Exit;
  FOverflowMenu.Clear;
  for LId in FLayout.OverflowIds do
  begin
    LIdx := FindItemIndexById(LId);
    if LIdx < 0 then Continue;
    LMItem := FOverflowMenu.AddItem(FItems[LIdx].Id, FItems[LIdx].Caption);
    LMItem.Enabled := FItems[LIdx].Enabled;
    LMItem.Tag := LIdx;
  end;
  FOverflowMenu.OnItemExecute := HandleOverflowItemExecute;
  LPt := ClientToScreen(Point(FLayout.OverflowButtonRect.Left, Height));
  FOverflowMenu.Popup(LPt.X, LPt.Y);
end;

procedure THbStatusStrip.SetBounds(ALeft, ATop, AWidth, AHeight: Integer);
begin
  inherited SetBounds(ALeft, ATop, AWidth, AHeight);
  if Assigned(FItems) then
    RecalcLayout;
end;

procedure THbStatusStrip.Resize;
begin
  inherited Resize;
  RecalcLayout;
  Invalidate;
end;

procedure THbStatusStrip.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
    UpdateDpiMetrics(GetControlPPI);
end;

procedure THbStatusStrip.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  Height := Max(20, THbStatusStripLayout.ScaleDipToPx(FHeightDip, ANewPPI));
  RecalcLayout;
  Invalidate;
end;

procedure THbStatusStrip.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbStatusStrip.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
  LOver: Boolean;
begin
  inherited MouseMove(Shift, X, Y);
  LIdx := HitTestIndex(X, Y, LOver);
  if LOver or ((LIdx >= 0) and FItems[LIdx].Enabled and
     (FItems[LIdx].Kind in [sikActionButton, sikPillBadge, sikDotLabel])) then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
  if (LIdx <> FHoveredIndex) or (LOver <> FHoveredOverflow) then
  begin
    FHoveredIndex := LIdx;
    FHoveredOverflow := LOver;
    Invalidate;
  end;
end;

procedure THbStatusStrip.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if (FHoveredIndex <> -1) or FHoveredOverflow then
  begin
    FHoveredIndex := -1;
    FHoveredOverflow := False;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbStatusStrip.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
  LOver: Boolean;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  LIdx := HitTestIndex(X, Y, LOver);
  if LOver then
  begin
    ShowOverflowMenu;
    Exit;
  end;
  FPressedIndex := LIdx;
  Invalidate;
end;

procedure THbStatusStrip.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
  LOver: Boolean;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  LIdx := HitTestIndex(X, Y, LOver);
  if (not LOver) and (LIdx >= 0) and (LIdx = FPressedIndex) then
    SimulateItemClick(FItems[LIdx].Id);
  FPressedIndex := -1;
  Invalidate;
end;

procedure THbStatusStrip.Paint;
{$IFDEF MSWINDOWS}
var
  LG: TGPGraphics;
  LTokens: THbTokens;
  LFont, LFontBold: TGPFont;
  I: Integer;
  LPlaced: THbStatusStripPlacedItem;
  LItem: THbStatusStripItem;
  LR, LTextR: TGPRectF;
  LPath: TGPGraphicsPath;
  LFg, LBg: TAlphaColor;
  LAlpha, LBgAlpha: Byte;
  LDotSz: Single;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  LTokens := GetTokens;
  LG := TGPGraphics.Create(Canvas.Handle);
  try
    LG.SetSmoothingMode(SmoothingModeAntiAlias);
    LG.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    LG.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    LG.FillRectangle(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.SurfaceAlt)),
      0.0, 0.0, Single(Width), Single(Height));
    if FStripRole = srTopControlBar then
      LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border, 160), 1.0),
        0.0, Single(Height) - 0.5, Single(Width), Single(Height) - 0.5)
    else
      LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border, 160), 1.0),
        0.0, 0.5, Single(Width), 0.5);

    if FStripRole = srTopControlBar then
    begin
      LFont := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeS), FontStyleRegular);
      LFontBold := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeS), FontStyleBold);
    end
    else
    begin
      LFont := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeXS), FontStyleRegular);
      LFontBold := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeXS), FontStyleBold);
    end;

    for I := 0 to High(FLayout.Placed) do
    begin
      LPlaced := FLayout.Placed[I];
      if LPlaced.Overflowed or (LPlaced.ItemIndex >= FItems.Count) then Continue;
      LItem := FItems[LPlaced.ItemIndex];
      if LItem.Kind = sikCustomControl then Continue;

      LR := MakeRect(Single(LPlaced.BoundsPx.Left) + 0.5, Single(LPlaced.BoundsPx.Top) + 0.5,
        Max(1.0, Single(LPlaced.BoundsPx.Width) - 1.0), Max(1.0, Single(LPlaced.BoundsPx.Height) - 1.0));
      if LItem.Enabled then LAlpha := 255 else LAlpha := 102;
      ToneColors(LItem.Tone, LTokens, LFg, LBg);

      case LItem.Kind of
        sikHairlineDivider:
          LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border, 160), 1.0),
            LR.X, LR.Y + ScaleDIP(3.0), LR.X, LR.Y + LR.Height - ScaleDIP(3.0));

        sikText:
          LG.DrawString(LItem.Caption, Length(LItem.Caption), LFont, LR,
            THbGdiPlusScratchpad.StringFormatNear,
            THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.InkMuted, LAlpha)));

        sikDotLabel:
        begin
          LDotSz := ScaleDIP(7.0);
          LG.FillEllipse(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LFg, LAlpha)),
            LR.X + ScaleDIP(4.0), LR.Y + (LR.Height - LDotSz) * 0.5, LDotSz, LDotSz);
          LTextR := MakeRect(LR.X + ScaleDIP(15.0), LR.Y, Max(8.0, LR.Width - ScaleDIP(15.0)), LR.Height);
          LG.DrawString(LItem.Caption, Length(LItem.Caption), LFont, LTextR,
            THbGdiPlusScratchpad.StringFormatNear,
            THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Ink, LAlpha)));
        end;

        sikPillBadge:
        begin
          LBgAlpha := Byte(((Cardinal(LBg) shr 24) * Cardinal(LAlpha)) div 255);
          LPath := HbCreateRoundRectPath(LR, LR.Height * 0.5);
          try
            LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LBg, LBgAlpha)), LPath);
            LG.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LFg, Min(LAlpha, 120)), 1.0), LPath);
          finally LPath.Free; end;
          LG.DrawString(LItem.Caption, Length(LItem.Caption), LFontBold, LR,
            THbGdiPlusScratchpad.StringFormatCenter,
            THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LFg, LAlpha)));
        end;

        sikActionButton:
        begin
          LPath := HbCreateRoundRectPath(LR, ScaleDIP(6.0));
          try
            if LItem.Tone = btBrand then
              LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Primary, LAlpha)), LPath)
            else if LPlaced.ItemIndex = FPressedIndex then
              LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Sunken, LAlpha)), LPath)
            else if LPlaced.ItemIndex = FHoveredIndex then
              LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Soft, LAlpha)), LPath)
            else
              LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Surface, LAlpha)), LPath);
            LG.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border, LAlpha), 1.0), LPath);
          finally LPath.Free; end;
          if LItem.Tone = btBrand then LFg := LTokens.OnPrimary else LFg := LTokens.Ink;
          LG.DrawString(LItem.Caption, Length(LItem.Caption), LFontBold, LR,
            THbGdiPlusScratchpad.StringFormatCenter,
            THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LFg, LAlpha)));
        end;
      end;
    end;

    if FLayout.HasOverflowButton then
    begin
      LR := MakeRect(Single(FLayout.OverflowButtonRect.Left) + 0.5, Single(FLayout.OverflowButtonRect.Top) + 0.5,
        Single(FLayout.OverflowButtonRect.Width) - 1.0, Single(FLayout.OverflowButtonRect.Height) - 1.0);
      LPath := HbCreateRoundRectPath(LR, ScaleDIP(6.0));
      try
        if FHoveredOverflow then
          LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Soft)), LPath)
        else
          LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Surface)), LPath);
        LG.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border), 1.0), LPath);
      finally LPath.Free; end;
      LG.DrawString('...', 3, LFontBold, LR,
        THbGdiPlusScratchpad.StringFormatCenter,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Ink)));
    end;
  finally
    LG.Free;
  end;
  {$ENDIF}
end;

end.

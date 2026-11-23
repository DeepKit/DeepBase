{ ============================================================================
  DeepBase.VCL.HB.SectionHost - Modern Collapsible Section Content Host for VCL

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: THbSectionHost (US-01):
               - Collapsible section content slots (external Frame/Control)
               - Non-ownership lifecycle discipline (caller-owned content is
                 never freed by the host; FreeNotification double-guard)
               - Batch updates (BeginUpdate / EndUpdate)
               - Preserves child editing/scroll state upon collapse/expand
               - DIP density-aware layout with CurrentPPI
               - Keyboard accessibility (Up/Down headers, Space/Enter toggle)
  ============================================================================ }

unit DeepBase.VCL.HB.SectionHost;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPOBJ,
  Winapi.GDIPAPI,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.SectionHost.Types,
  DeepBase.HB.State.Storage,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Theme;

type
  /// <summary>
  /// Internal runtime descriptor for a section slot.
  /// </summary>
  THbSectionSlot = class
  public
    Def: THbSectionDef;
    ContentControl: TControl;
    Ownership: THbSectionOwnership;
    HeaderRect: TRect;
    ContentRect: TRect;
    constructor Create(const ADef: THbSectionDef; AOwnership: THbSectionOwnership);
  end;

  /// <summary>
  /// THbSectionHost: Modern Collapsible Section Content Host Component.
  /// </summary>
  THbSectionHost = class(TCustomControl, IHbSurfaceProvider)
  private
    FSections: TObjectList<THbSectionSlot>;
    FFocusedIndex: Integer;
    FHoverIndex: Integer;
    FHeaderHeightDIP: Integer;
    FScrollOffsetY: Integer;
    FUpdateCount: Integer;
    FOnSectionCollapse: THbSectionCollapseEvent;
    FOnSectionLayoutChange: THbSectionLayoutChangeEvent;

    function ScaleDIP(APixels: Integer): Integer;
    function FindSlot(const AId: string; out AIndex: Integer): Boolean;
    procedure UpdateScrollBars;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure Resize; override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure WMVScroll(var Message: TWMVScroll); message WM_VSCROLL;
    procedure CMMouseWheel(var Message: TCMMouseWheel); message CM_MOUSEWHEEL;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    function GetSurfaceColor: TAlphaColor;

    function AddSection(const AId, ATitle: string; AMinHeight: Integer = 28; ADesiredHeight: Integer = 200): Integer;
    procedure RemoveSection(const AId: string);
    procedure ClearSections;

    function AttachContent(const ASectionId: string; AControl: TControl;
      AOwnership: THbSectionOwnership = soCallerOwned): Boolean;
    function DetachContent(const ASectionId: string): TControl;

    procedure SetSectionCollapsed(const ASectionId: string; ACollapsed: Boolean);
    procedure ToggleSection(const ASectionId: string);
    function IsSectionCollapsed(const ASectionId: string): Boolean;
    procedure SetSectionHeight(const ASectionId: string; ADesiredHeight: Integer);

    function GetSectionDef(const ASectionId: string; out ADef: THbSectionDef): Boolean;
    function GetSectionContent(const ASectionId: string): TControl;
    function GetSectionCount: Integer;

    procedure BeginUpdate;
    procedure EndUpdate;
    procedure RecalculateLayout;

    function GetLayoutSnapshot: THbSectionLayoutSnapshot;
    procedure ApplyLayoutSnapshot(const ASnapshot: THbSectionLayoutSnapshot);
    procedure SaveStateToManager(AManager: THbDisplayStateManager; const AHostId: string);
    procedure LoadStateFromManager(AManager: THbDisplayStateManager; const AHostId: string);
    function CreateSectionProvider(const ASectionId: string): TObject;

    property FocusedIndex: Integer read FFocusedIndex write FFocusedIndex;
    property SectionCount: Integer read GetSectionCount;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property TabStop;
    property HeaderHeightDIP: Integer read FHeaderHeightDIP write FHeaderHeightDIP default 32;
    property OnSectionCollapse: THbSectionCollapseEvent read FOnSectionCollapse write FOnSectionCollapse;
    property OnSectionLayoutChange: THbSectionLayoutChangeEvent read FOnSectionLayoutChange write FOnSectionLayoutChange;
  end;

implementation

uses
  DeepBase.VCL.HB.Accessibility,
  Winapi.UIAutomation;

{ THbSectionSlot }

constructor THbSectionSlot.Create(const ADef: THbSectionDef; AOwnership: THbSectionOwnership);
begin
  inherited Create;
  Def := ADef;
  ContentControl := nil;
  Ownership := AOwnership;
  HeaderRect := TRect.Empty;
  ContentRect := TRect.Empty;
end;

{ THbSectionHost }

constructor THbSectionHost.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 400;
  Height := 500;
  DoubleBuffered := True;
  TabStop := True;
  FSections := TObjectList<THbSectionSlot>.Create(True);
  FFocusedIndex := -1;
  FHoverIndex := -1;
  FHeaderHeightDIP := 32;
  FScrollOffsetY := 0;
  FUpdateCount := 0;
end;

destructor THbSectionHost.Destroy;
var
  I: Integer;
  Slot: THbSectionSlot;
  Ctrl: TControl;
begin
  for I := 0 to FSections.Count - 1 do
  begin
    Slot := FSections[I];
    Ctrl := Slot.ContentControl;
    if Assigned(Ctrl) then
    begin
      if Slot.Ownership = soCallerOwned then
      begin
        Ctrl.RemoveFreeNotification(Self);
        if (Owner = nil) or not (csDestroying in Owner.ComponentState) then
          Ctrl.Parent := nil;
        Slot.ContentControl := nil;
      end
      else
      begin
        Slot.ContentControl := nil;
        Ctrl.Free;
      end;
    end;
  end;
  FSections.Free;
  inherited Destroy;
end;

function THbSectionHost.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

function THbSectionHost.ScaleDIP(APixels: Integer): Integer;
begin
  Result := MulDiv(APixels, CurrentPPI, 96);
end;

function THbSectionHost.FindSlot(const AId: string; out AIndex: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to FSections.Count - 1 do
  begin
    if SameText(FSections[I].Def.Id, AId) then
    begin
      AIndex := I;
      Exit(True);
    end;
  end;
  AIndex := -1;
  Result := False;
end;

function THbSectionHost.GetSectionCount: Integer;
begin
  Result := FSections.Count;
end;

function THbSectionHost.AddSection(const AId, ATitle: string; AMinHeight, ADesiredHeight: Integer): Integer;
var
  Def: THbSectionDef;
  Slot: THbSectionSlot;
  ExistingIdx: Integer;
begin
  if FindSlot(AId, ExistingIdx) then
    raise EHbSectionHostException.CreateFmt('Section ID "%s" already exists', [AId]);

  Def := THbSectionDef.Create(AId, ATitle, AMinHeight);
  Def.DesiredHeight := ADesiredHeight;
  Slot := THbSectionSlot.Create(Def, soCallerOwned);
  Result := FSections.Add(Slot);

  if FFocusedIndex = -1 then
    FFocusedIndex := 0;

  if FUpdateCount = 0 then
    RecalculateLayout;
end;

procedure THbSectionHost.RemoveSection(const AId: string);
var
  Idx: Integer;
  Slot: THbSectionSlot;
  Ctrl: TControl;
begin
  if FindSlot(AId, Idx) then
  begin
    Slot := FSections[Idx];
    Ctrl := Slot.ContentControl;
    if Assigned(Ctrl) then
    begin
      if Slot.Ownership = soCallerOwned then
      begin
        Ctrl.RemoveFreeNotification(Self);
        Ctrl.Parent := nil;
      end
      else
      begin
        Slot.ContentControl := nil;
        Ctrl.Free;
      end;
    end;
    FSections.Delete(Idx);

    if FFocusedIndex >= FSections.Count then
      FFocusedIndex := FSections.Count - 1;

    if FUpdateCount = 0 then
      RecalculateLayout;
  end;
end;

procedure THbSectionHost.ClearSections;
var
  I: Integer;
  Slot: THbSectionSlot;
  Ctrl: TControl;
begin
  BeginUpdate;
  try
    for I := FSections.Count - 1 downto 0 do
    begin
      Slot := FSections[I];
      Ctrl := Slot.ContentControl;
      if Assigned(Ctrl) then
      begin
        if Slot.Ownership = soCallerOwned then
        begin
          Ctrl.RemoveFreeNotification(Self);
          Ctrl.Parent := nil;
        end
        else
        begin
          Slot.ContentControl := nil;
          Ctrl.Free;
        end;
      end;
    end;
    FSections.Clear;
    FFocusedIndex := -1;
    FHoverIndex := -1;
  finally
    EndUpdate;
  end;
end;

function THbSectionHost.AttachContent(const ASectionId: string; AControl: TControl;
  AOwnership: THbSectionOwnership): Boolean;
var
  Idx: Integer;
  Slot: THbSectionSlot;
begin
  if not FindSlot(ASectionId, Idx) then
    raise EHbSectionHostException.CreateFmt('Section "%s" not found for AttachContent', [ASectionId]);

  Slot := FSections[Idx];

  // If already holding a control, detach old one first
  if Assigned(Slot.ContentControl) then
    DetachContent(ASectionId);

  if Assigned(AControl) then
  begin
    if AOwnership = soCallerOwned then
    begin
      if AControl.Owner = Self then
        raise EHbSectionHostException.Create('Caller-owned content cannot have Host as Owner');
      AControl.FreeNotification(Self);
    end;

    Slot.Ownership := AOwnership;
    Slot.ContentControl := AControl;
    AControl.Parent := Self;
    AControl.Visible := not Slot.Def.IsCollapsed;
  end;

  if FUpdateCount = 0 then
    RecalculateLayout;
  Result := True;
end;

function THbSectionHost.DetachContent(const ASectionId: string): TControl;
var
  Idx: Integer;
  Slot: THbSectionSlot;
begin
  if not FindSlot(ASectionId, Idx) then
    Exit(nil);

  Slot := FSections[Idx];
  Result := Slot.ContentControl;
  if Assigned(Result) then
  begin
    if Slot.Ownership = soCallerOwned then
      Result.RemoveFreeNotification(Self);
    Result.Parent := nil;
    Slot.ContentControl := nil;
  end;

  if FUpdateCount = 0 then
    RecalculateLayout;
end;

procedure THbSectionHost.SetSectionCollapsed(const ASectionId: string; ACollapsed: Boolean);
var
  Idx: Integer;
  Slot: THbSectionSlot;
begin
  if FindSlot(ASectionId, Idx) then
  begin
    Slot := FSections[Idx];
    if Slot.Def.IsCollapsible and (Slot.Def.IsCollapsed <> ACollapsed) then
    begin
      Slot.Def.IsCollapsed := ACollapsed;
      if Assigned(Slot.ContentControl) then
        Slot.ContentControl.Visible := not ACollapsed;

      if FUpdateCount = 0 then
        RecalculateLayout;

      if Assigned(FOnSectionCollapse) then
        FOnSectionCollapse(Self, ASectionId, ACollapsed);
    end;
  end;
end;

procedure THbSectionHost.ToggleSection(const ASectionId: string);
var
  Idx: Integer;
begin
  if FindSlot(ASectionId, Idx) then
    SetSectionCollapsed(ASectionId, not FSections[Idx].Def.IsCollapsed);
end;

function THbSectionHost.IsSectionCollapsed(const ASectionId: string): Boolean;
var
  Idx: Integer;
begin
  if FindSlot(ASectionId, Idx) then
    Result := FSections[Idx].Def.IsCollapsed
  else
    Result := False;
end;

procedure THbSectionHost.SetSectionHeight(const ASectionId: string; ADesiredHeight: Integer);
var
  Idx: Integer;
  Slot: THbSectionSlot;
begin
  if FindSlot(ASectionId, Idx) then
  begin
    Slot := FSections[Idx];
    if ADesiredHeight < Slot.Def.MinHeight then
      ADesiredHeight := Slot.Def.MinHeight;

    if Slot.Def.DesiredHeight <> ADesiredHeight then
    begin
      Slot.Def.DesiredHeight := ADesiredHeight;
      if FUpdateCount = 0 then
        RecalculateLayout;

      if Assigned(FOnSectionLayoutChange) then
        FOnSectionLayoutChange(Self, ASectionId, ADesiredHeight);
    end;
  end;
end;

function THbSectionHost.GetSectionDef(const ASectionId: string; out ADef: THbSectionDef): Boolean;
var
  Idx: Integer;
begin
  Result := FindSlot(ASectionId, Idx);
  if Result then
    ADef := FSections[Idx].Def;
end;

function THbSectionHost.GetSectionContent(const ASectionId: string): TControl;
var
  Idx: Integer;
begin
  if FindSlot(ASectionId, Idx) then
    Result := FSections[Idx].ContentControl
  else
    Result := nil;
end;

procedure THbSectionHost.BeginUpdate;
begin
  Inc(FUpdateCount);
end;

procedure THbSectionHost.EndUpdate;
begin
  if FUpdateCount > 0 then
  begin
    Dec(FUpdateCount);
    if FUpdateCount = 0 then
      RecalculateLayout;
  end;
end;

procedure THbSectionHost.Notification(AComponent: TComponent; Operation: TOperation);
var
  I: Integer;
  Slot: THbSectionSlot;
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and Assigned(FSections) then
  begin
    for I := 0 to FSections.Count - 1 do
    begin
      Slot := FSections[I];
      if Slot.ContentControl = AComponent then
      begin
        Slot.ContentControl := nil;
        if FUpdateCount = 0 then
          RecalculateLayout;
        Break;
      end;
    end;
  end;
end;

procedure THbSectionHost.RecalculateLayout;
var
  I: Integer;
  Slot: THbSectionSlot;
  CurY: Integer;
  HdrH, ContentH: Integer;
  HostW: Integer;
begin
  if (FUpdateCount > 0) or (csDestroying in ComponentState) then
    Exit;

  HostW := ClientWidth;
  CurY := -FScrollOffsetY;
  HdrH := ScaleDIP(FHeaderHeightDIP);

  for I := 0 to FSections.Count - 1 do
  begin
    Slot := FSections[I];
    if not Slot.Def.IsVisible then
    begin
      Slot.HeaderRect := TRect.Empty;
      Slot.ContentRect := TRect.Empty;
      if Assigned(Slot.ContentControl) then
        Slot.ContentControl.Visible := False;
      Continue;
    end;

    // Position Header
    Slot.HeaderRect := Rect(0, CurY, HostW, CurY + HdrH);
    CurY := CurY + HdrH;

    // Position Content
    if Slot.Def.IsCollapsed then
    begin
      Slot.ContentRect := TRect.Empty;
      if Assigned(Slot.ContentControl) then
        Slot.ContentControl.Visible := False;
    end
    else
    begin
      ContentH := ScaleDIP(Slot.Def.DesiredHeight);
      if ContentH < ScaleDIP(Slot.Def.MinHeight) then
        ContentH := ScaleDIP(Slot.Def.MinHeight);

      Slot.ContentRect := Rect(0, CurY, HostW, CurY + ContentH);
      if Assigned(Slot.ContentControl) then
      begin
        Slot.ContentControl.SetBounds(0, CurY, HostW, ContentH);
        Slot.ContentControl.Visible := True;
      end;
      CurY := CurY + ContentH;
    end;
  end;

  UpdateScrollBars;
  Invalidate;
end;

procedure THbSectionHost.UpdateScrollBars;
var
  TotalHeight: Integer;
  SI: TScrollInfo;
  I: Integer;
  Slot: THbSectionSlot;
begin
  TotalHeight := 0;
  for I := 0 to FSections.Count - 1 do
  begin
    Slot := FSections[I];
    if Slot.Def.IsVisible then
    begin
      TotalHeight := TotalHeight + ScaleDIP(FHeaderHeightDIP);
      if not Slot.Def.IsCollapsed then
        TotalHeight := TotalHeight + ScaleDIP(Slot.Def.DesiredHeight);
    end;
  end;

  SI := Default(TScrollInfo);
  SI.cbSize := SizeOf(SI);
  SI.fMask := SIF_RANGE or SIF_PAGE or SIF_POS;
  SI.nMin := 0;
  SI.nMax := TotalHeight;
  SI.nPage := ClientHeight;
  SI.nPos := FScrollOffsetY;
  SetScrollInfo(Handle, SB_VERT, SI, True);
end;

procedure THbSectionHost.Resize;
begin
  inherited Resize;
  RecalculateLayout;
end;

procedure THbSectionHost.WMVScroll(var Message: TWMVScroll);
var
  NewOffset: Integer;
begin
  NewOffset := FScrollOffsetY;
  case Message.ScrollCode of
    SB_LINEUP: Dec(NewOffset, ScaleDIP(20));
    SB_LINEDOWN: Inc(NewOffset, ScaleDIP(20));
    SB_PAGEUP: Dec(NewOffset, ClientHeight);
    SB_PAGEDOWN: Inc(NewOffset, ClientHeight);
    SB_THUMBPOSITION, SB_THUMBTRACK: NewOffset := Message.Pos;
  end;

  if NewOffset < 0 then
    NewOffset := 0;

  if NewOffset <> FScrollOffsetY then
  begin
    FScrollOffsetY := NewOffset;
    RecalculateLayout;
  end;
end;

procedure THbSectionHost.CMMouseWheel(var Message: TCMMouseWheel);
var
  Delta: Integer;
begin
  Delta := Message.WheelDelta;
  if Delta > 0 then
    Dec(FScrollOffsetY, ScaleDIP(30))
  else
    Inc(FScrollOffsetY, ScaleDIP(30));

  if FScrollOffsetY < 0 then
    FScrollOffsetY := 0;

  RecalculateLayout;
  Message.Result := 1;
end;

procedure THbSectionHost.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
  Slot: THbSectionSlot;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
  begin
    SetFocus;
    for I := 0 to FSections.Count - 1 do
    begin
      Slot := FSections[I];
      if Slot.Def.IsVisible and Slot.HeaderRect.Contains(Point(X, Y)) then
      begin
        FFocusedIndex := I;
        ToggleSection(Slot.Def.Id);
        Invalidate;
        Break;
      end;
    end;
  end;
end;

procedure THbSectionHost.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
  Slot: THbSectionSlot;
  NewHover: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  NewHover := -1;
  for I := 0 to FSections.Count - 1 do
  begin
    Slot := FSections[I];
    if Slot.Def.IsVisible and Slot.HeaderRect.Contains(Point(X, Y)) then
    begin
      NewHover := I;
      Break;
    end;
  end;

  if NewHover <> FHoverIndex then
  begin
    FHoverIndex := NewHover;
    Invalidate;
  end;
end;

procedure THbSectionHost.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  case Key of
    VK_UP:
      begin
        if FFocusedIndex > 0 then
        begin
          Dec(FFocusedIndex);
          Invalidate;
        end;
      end;
    VK_DOWN:
      begin
        if FFocusedIndex < FSections.Count - 1 then
        begin
          Inc(FFocusedIndex);
          Invalidate;
        end;
      end;
    VK_SPACE, VK_RETURN:
      begin
        if (FFocusedIndex >= 0) and (FFocusedIndex < FSections.Count) then
          ToggleSection(FSections[FFocusedIndex].Def.Id);
      end;
  end;
end;

procedure THbSectionHost.Paint;
var
  G: TGPGraphics;
  BgBrush, HdrBrush, TextBrush, MutedBrush: TGPSolidBrush;
  BorderPen, FocusPen: TGPPen;
  FontFam: TGPFontFamily;
  TitleFont, SubFont: TGPFont;
  I: Integer;
  Slot: THbSectionSlot;
  R: TRect;
  ArrowStr: string;
begin
  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.SetSmoothingMode(SmoothingModeAntiAlias);
    G.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    // Background
    BgBrush := TGPSolidBrush.Create(THbTheme.Tokens.Surface);
    try
      G.FillRectangle(BgBrush, 0, 0, ClientWidth, ClientHeight);
    finally
      BgBrush.Free;
    end;

    BorderPen := TGPPen.Create(THbTheme.Tokens.Border, 1);
    FocusPen := TGPPen.Create(THbTheme.Tokens.FocusRing, 2);
    TextBrush := TGPSolidBrush.Create(THbTheme.Tokens.Ink);
    MutedBrush := TGPSolidBrush.Create(THbTheme.Tokens.InkMuted);
    FontFam := TGPFontFamily.Create(Font.Name);
    TitleFont := TGPFont.Create(FontFam, 10, FontStyleBold, UnitPoint);
    SubFont := TGPFont.Create(FontFam, 9, FontStyleRegular, UnitPoint);
    try
      for I := 0 to FSections.Count - 1 do
      begin
        Slot := FSections[I];
        if not Slot.Def.IsVisible then
          Continue;

        R := Slot.HeaderRect;
        if (R.Bottom <= 0) or (R.Top >= ClientHeight) then
          Continue;

        // Header Background
        if I = FHoverIndex then
          HdrBrush := TGPSolidBrush.Create(THbTheme.Tokens.SurfaceAlt)
        else
          HdrBrush := TGPSolidBrush.Create(THbTheme.Tokens.Surface);
        try
          G.FillRectangle(HdrBrush, R.Left, R.Top, R.Width, R.Height);
        finally
          HdrBrush.Free;
        end;

        // Bottom separator border
        G.DrawLine(BorderPen, R.Left, R.Bottom - 1, R.Right, R.Bottom - 1);

        // Arrow indicator: > if collapsed, v if expanded
        if Slot.Def.IsCollapsed then
          ArrowStr := #$25B6  // Black right-pointing triangle
        else
          ArrowStr := #$25BC; // Black down-pointing triangle

        G.DrawString(ArrowStr, Length(ArrowStr), TitleFont,
          MakePoint(Single(R.Left + ScaleDIP(10)), Single(R.Top + ScaleDIP(6))), TextBrush);

        // Title
        G.DrawString(Slot.Def.Title, Length(Slot.Def.Title), TitleFont,
          MakePoint(Single(R.Left + ScaleDIP(28)), Single(R.Top + ScaleDIP(6))), TextBrush);

        // Subtitle
        if Slot.Def.Subtitle <> '' then
        begin
          G.DrawString(Slot.Def.Subtitle, Length(Slot.Def.Subtitle), SubFont,
            MakePoint(Single(R.Left + ScaleDIP(150)), Single(R.Top + ScaleDIP(8))), MutedBrush);
        end;

        // Focus Ring
        if Focused and (I = FFocusedIndex) then
        begin
          G.DrawRectangle(FocusPen, R.Left + 2, R.Top + 2, R.Width - 4, R.Height - 4);
        end;
      end;
    finally
      SubFont.Free;
      TitleFont.Free;
      FontFam.Free;
      MutedBrush.Free;
      TextBrush.Free;
      FocusPen.Free;
      BorderPen.Free;
    end;
  finally
    G.Free;
  end;
end;

function THbSectionHost.GetLayoutSnapshot: THbSectionLayoutSnapshot;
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

procedure THbSectionHost.ApplyLayoutSnapshot(const ASnapshot: THbSectionLayoutSnapshot);
var
  Item: THbSectionStateItem;
  Idx: Integer;
begin
  BeginUpdate;
  try
    for Item in ASnapshot.Items do
    begin
      if FindSlot(Item.SectionId, Idx) then
      begin
        FSections[Idx].Def.IsCollapsed := Item.IsCollapsed;
        if Item.Height >= FSections[Idx].Def.MinHeight then
          FSections[Idx].Def.DesiredHeight := Item.Height;

        if Assigned(FSections[Idx].ContentControl) then
          FSections[Idx].ContentControl.Visible := not Item.IsCollapsed;
      end;
    end;
  finally
    EndUpdate;
  end;
end;

procedure THbSectionHost.SaveStateToManager(AManager: THbDisplayStateManager; const AHostId: string);
var
  Snap: THbSectionLayoutSnapshot;
  I: Integer;
  Prefix: string;
begin
  if AManager = nil then Exit;
  Snap := GetLayoutSnapshot;
  Prefix := AHostId;
  if Prefix = '' then Prefix := 'SectionHost';
  for I := 0 to Length(Snap.Items) - 1 do
  begin
    AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_' + Snap.Items[I].SectionId + '_collapsed', ftBoolean, 'False'));
    AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_' + Snap.Items[I].SectionId + '_height', ftInteger, '200'));
    AManager.SetValue('host', Prefix, Prefix + '_' + Snap.Items[I].SectionId + '_collapsed', BoolToStr(Snap.Items[I].IsCollapsed, True));
    AManager.SetValue('host', Prefix, Prefix + '_' + Snap.Items[I].SectionId + '_height', IntToStr(Snap.Items[I].Height));
  end;
end;

procedure THbSectionHost.LoadStateFromManager(AManager: THbDisplayStateManager; const AHostId: string);
var
  Snap: THbSectionLayoutSnapshot;
  I: Integer;
  Prefix, ValStr: string;
begin
  if AManager = nil then Exit;
  Snap := GetLayoutSnapshot;
  Prefix := AHostId;
  if Prefix = '' then Prefix := 'SectionHost';
  for I := 0 to Length(Snap.Items) - 1 do
  begin
    if AManager.GetValue('host', Prefix, Prefix + '_' + Snap.Items[I].SectionId + '_collapsed', ValStr) then
      Snap.Items[I].IsCollapsed := SameText(ValStr, 'True');
    if AManager.GetValue('host', Prefix, Prefix + '_' + Snap.Items[I].SectionId + '_height', ValStr) then
      Snap.Items[I].Height := StrToIntDef(ValStr, Snap.Items[I].Height);
  end;
  ApplyLayoutSnapshot(Snap);
end;

function THbSectionHost.CreateSectionProvider(const ASectionId: string): TObject;
var
  SlotIdx: Integer;
  TargetId: string;
begin
  if not FindSlot(ASectionId, SlotIdx) then
    Exit(nil);
  TargetId := ASectionId;
  Result := THbExpandCollapseAutomationProvider.Create(
    Self,
    ASectionId,
    function: ExpandCollapseState
    var
      Def: THbSectionDef;
    begin
      if GetSectionDef(TargetId, Def) and Def.IsCollapsed then
        Result := ExpandCollapseState_Collapsed
      else
        Result := ExpandCollapseState_Expanded;
    end,
    procedure
    begin
      SetSectionCollapsed(TargetId, False);
    end,
    procedure
    begin
      SetSectionCollapsed(TargetId, True);
    end
  );
end;

end.

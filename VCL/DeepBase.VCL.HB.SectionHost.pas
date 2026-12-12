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
  System.Math,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.SectionHost.Types,
  DeepBase.HB.State.Storage,
  DeepBase.VCL.HB.RenderInfra,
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
    FSingleFocusMode: Boolean;
    FOnSectionCollapse: THbSectionCollapseEvent;
    FOnSectionLayoutChange: THbSectionLayoutChangeEvent;

    function ScaleDIP(APixels: Integer): Integer;
    function FindSlot(const AId: string; out AIndex: Integer): Boolean;
    procedure SetSingleFocusMode(Value: Boolean);
    procedure UpdateScrollBars;
    function FocusFirstChildInFocusedSection: Boolean;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure Paint; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure Resize; override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure WMVScroll(var Message: TWMVScroll); message WM_VSCROLL;
    procedure WMGetDlgCode(var Message: TWMGetDlgCode); message WM_GETDLGCODE;
    procedure CMDialogKey(var Message: TCMDialogKey); message CM_DIALOGKEY;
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
    procedure SetSectionStepBadge(const ASectionId, ABadge: string);
    procedure SetSectionSummary(const ASectionId, ASummary: string);
    procedure SetSectionStepState(const ASectionId: string; AState: THbSectionStepState);
    procedure SetSectionMetadata(const ASectionId, ABadge, ASummary: string; AState: THbSectionStepState);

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
    property SingleFocusMode: Boolean read FSingleFocusMode write SetSingleFocusMode default False;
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
  // Disable parent double-buffering so hosted child HWNDs (THbButton/TPanel) are never
  // wiped or swallowed by full-client background fills on host repaint.
  DoubleBuffered := False;
  TabStop := True;
  FSections := TObjectList<THbSectionSlot>.Create(True);
  FFocusedIndex := -1;
  FHoverIndex := -1;
  FHeaderHeightDIP := 32;
  FScrollOffsetY := 0;
  FUpdateCount := 0;
  FSingleFocusMode := False;
end;

procedure THbSectionHost.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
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

procedure THbSectionHost.SetSingleFocusMode(Value: Boolean);
var
  I, KeepIdx: Integer;
begin
  if FSingleFocusMode <> Value then
  begin
    FSingleFocusMode := Value;
    if FSingleFocusMode then
    begin
      KeepIdx := -1;
      if (FFocusedIndex >= 0) and (FFocusedIndex < FSections.Count) and
         (not FSections[FFocusedIndex].Def.IsCollapsed) then
        KeepIdx := FFocusedIndex
      else
      begin
        for I := 0 to FSections.Count - 1 do
          if not FSections[I].Def.IsCollapsed then
          begin
            KeepIdx := I;
            Break;
          end;
      end;

      if KeepIdx >= 0 then
      begin
        BeginUpdate;
        try
          for I := 0 to FSections.Count - 1 do
          begin
            if (I <> KeepIdx) and FSections[I].Def.IsCollapsible and (not FSections[I].Def.IsCollapsed) then
            begin
              FSections[I].Def.IsCollapsed := True;
              if Assigned(FSections[I].ContentControl) then
                FSections[I].ContentControl.Visible := False;
              if Assigned(FOnSectionCollapse) then
                FOnSectionCollapse(Self, FSections[I].Def.Id, True);
            end;
          end;
        finally
          EndUpdate;
        end;
      end;
    end;
  end;
end;

procedure THbSectionHost.SetSectionCollapsed(const ASectionId: string; ACollapsed: Boolean);
var
  Idx, I: Integer;
  Slot, OtherSlot: THbSectionSlot;
begin
  if FindSlot(ASectionId, Idx) then
  begin
    Slot := FSections[Idx];
    if Slot.Def.IsCollapsible and (Slot.Def.IsCollapsed <> ACollapsed) then
    begin
      if FSingleFocusMode and (not ACollapsed) then
      begin
        BeginUpdate;
        try
          for I := 0 to FSections.Count - 1 do
          begin
            if I <> Idx then
            begin
              OtherSlot := FSections[I];
              if OtherSlot.Def.IsCollapsible and (not OtherSlot.Def.IsCollapsed) then
              begin
                OtherSlot.Def.IsCollapsed := True;
                if Assigned(OtherSlot.ContentControl) then
                  OtherSlot.ContentControl.Visible := False;
                if Assigned(FOnSectionCollapse) then
                  FOnSectionCollapse(Self, OtherSlot.Def.Id, True);
              end;
            end;
          end;
          Slot.Def.IsCollapsed := False;
          if Assigned(Slot.ContentControl) then
            Slot.ContentControl.Visible := True;
          FFocusedIndex := Idx;
        finally
          EndUpdate;
        end;
        if Assigned(FOnSectionCollapse) then
          FOnSectionCollapse(Self, ASectionId, False);
      end
      else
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

procedure THbSectionHost.SetSectionStepBadge(const ASectionId, ABadge: string);
var
  Idx: Integer;
begin
  if FindSlot(ASectionId, Idx) and (FSections[Idx].Def.StepBadge <> ABadge) then
  begin
    FSections[Idx].Def.StepBadge := ABadge;
    Invalidate;
  end;
end;

procedure THbSectionHost.SetSectionSummary(const ASectionId, ASummary: string);
var
  Idx: Integer;
begin
  if FindSlot(ASectionId, Idx) and (FSections[Idx].Def.SummaryText <> ASummary) then
  begin
    FSections[Idx].Def.SummaryText := ASummary;
    Invalidate;
  end;
end;

procedure THbSectionHost.SetSectionStepState(const ASectionId: string; AState: THbSectionStepState);
var
  Idx: Integer;
begin
  if FindSlot(ASectionId, Idx) and (FSections[Idx].Def.StepState <> AState) then
  begin
    FSections[Idx].Def.StepState := AState;
    Invalidate;
  end;
end;

procedure THbSectionHost.SetSectionMetadata(const ASectionId, ABadge, ASummary: string;
  AState: THbSectionStepState);
var
  Idx: Integer;
begin
  if FindSlot(ASectionId, Idx) then
  begin
    FSections[Idx].Def.StepBadge := ABadge;
    FSections[Idx].Def.SummaryText := ASummary;
    FSections[Idx].Def.StepState := AState;
    Invalidate;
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

procedure THbSectionHost.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange or (M <> D) then
  begin
    RecalculateLayout;
    Invalidate;
  end;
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
    if CanFocus and Showing then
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

  if NewHover >= 0 then
    Cursor := crHandPoint
  else
    Cursor := crDefault;

  if NewHover <> FHoverIndex then
  begin
    FHoverIndex := NewHover;
    Invalidate;
  end;
end;

function FindFirstFocusableWinControl(ACtrl: TControl): TWinControl;
var
  I: Integer;
  WC: TWinControl;
  List: TList;
  Child: TControl;
begin
  Result := nil;
  if (ACtrl = nil) or (not ACtrl.Visible) or (not ACtrl.Enabled) then
    Exit;
  if ACtrl is TWinControl then
  begin
    WC := TWinControl(ACtrl);
    List := TList.Create;
    try
      WC.GetTabOrderList(List);
      for I := 0 to List.Count - 1 do
      begin
        Child := TControl(List[I]);
        if (Child is TWinControl) and TWinControl(Child).TabStop and TWinControl(Child).CanFocus then
          Exit(TWinControl(Child));
      end;
    finally
      List.Free;
    end;
    if WC.TabStop and WC.CanFocus then
      Exit(WC);
  end;
end;

function THbSectionHost.FocusFirstChildInFocusedSection: Boolean;
var
  Slot: THbSectionSlot;
  Target: TWinControl;
begin
  Result := False;
  if (FFocusedIndex < 0) or (FFocusedIndex >= FSections.Count) then
    Exit;
  Slot := FSections[FFocusedIndex];
  if (not Slot.Def.IsVisible) or Slot.Def.IsCollapsed or (Slot.ContentControl = nil) then
    Exit;
  Target := FindFirstFocusableWinControl(Slot.ContentControl);
  if (Target <> nil) and Target.CanFocus then
  begin
    if Target.Showing then
      Target.SetFocus;
    Result := True;
  end;
end;

procedure THbSectionHost.WMGetDlgCode(var Message: TWMGetDlgCode);
begin
  inherited;
  Message.Result := Message.Result or DLGC_WANTARROWS;
end;

procedure THbSectionHost.CMDialogKey(var Message: TCMDialogKey);
begin
  if Focused and (Message.CharCode = VK_TAB) and (GetKeyState(VK_SHIFT) >= 0) then
  begin
    if FocusFirstChildInFocusedSection then
    begin
      Message.Result := 1;
      Exit;
    end;
  end;
  inherited;
end;

procedure THbSectionHost.KeyDown(var Key: Word; Shift: TShiftState);
var
  NextIdx: Integer;
begin
  inherited KeyDown(Key, Shift);
  case Key of
    VK_UP:
      begin
        NextIdx := FFocusedIndex - 1;
        while (NextIdx >= 0) and (not FSections[NextIdx].Def.IsVisible) do
          Dec(NextIdx);
        if NextIdx >= 0 then
        begin
          FFocusedIndex := NextIdx;
          Key := 0;
          Invalidate;
        end;
      end;
    VK_DOWN:
      begin
        NextIdx := FFocusedIndex + 1;
        while (NextIdx < FSections.Count) and (not FSections[NextIdx].Def.IsVisible) do
          Inc(NextIdx);
        if NextIdx < FSections.Count then
        begin
          FFocusedIndex := NextIdx;
          Key := 0;
          Invalidate;
        end;
      end;
    VK_SPACE, VK_RETURN:
      begin
        if (FFocusedIndex >= 0) and (FFocusedIndex < FSections.Count) then
        begin
          ToggleSection(FSections[FFocusedIndex].Def.Id);
          Key := 0;
        end;
      end;
    VK_TAB:
      begin
        if (Shift = []) and FocusFirstChildInFocusedSection then
          Key := 0;
      end;
  end;
end;

procedure THbSectionHost.Paint;
var
  G: TGPGraphics;
  BorderPen, FocusPen, ActivePen, CheckPen: TGPPen;
  FontFam: TGPFontFamily;
  TitleFont, SubFont, BadgeFont: TGPFont;
  StrFmtBadge: TGPStringFormat;
  I: Integer;
  Slot: THbSectionSlot;
  R: TRect;
  ArrowStr, InfoText: string;
  CurX, RightEdge, BadgeW, BadgeH, TextMaxW: Single;
  TitleSize, InfoSize: TGPRectF;
  Tokens: THbTokens;
  BadgeBg, BadgeFg: TAlphaColor;
begin
  Tokens := THbTheme.Tokens;
  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.SetSmoothingMode(SmoothingModeAntiAlias);
    G.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    // Background
    G.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface)), 0, 0, ClientWidth, ClientHeight);

    BorderPen := TGPPen.Create(ColorToARGB(Tokens.Border), 1);
    FocusPen := TGPPen.Create(ColorToARGB(Tokens.FocusRing), 2);
    ActivePen := TGPPen.Create(ColorToARGB(Tokens.Primary), 1.5);
    CheckPen := TGPPen.Create(ColorToARGB(Tokens.Success), Max(1.6, ScaleDIP(2) * 1.0));
    CheckPen.SetStartCap(LineCapRound);
    CheckPen.SetEndCap(LineCapRound);
    CheckPen.SetLineJoin(LineJoinRound);
    FontFam := TGPFontFamily.Create(Tokens.FontFamily);
    TitleFont := TGPFont.Create(FontFam, ScaleDIP(13), FontStyleBold, UnitPixel);
    SubFont := TGPFont.Create(FontFam, ScaleDIP(12), FontStyleRegular, UnitPixel);
    BadgeFont := TGPFont.Create(FontFam, ScaleDIP(11), FontStyleBold, UnitPixel);
    StrFmtBadge := TGPStringFormat.Create;
    StrFmtBadge.SetAlignment(StringAlignmentCenter);
    StrFmtBadge.SetLineAlignment(StringAlignmentCenter);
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
          G.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.SurfaceAlt)), R.Left, R.Top, R.Width, R.Height)
        else
          G.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface)), R.Left, R.Top, R.Width, R.Height);

        // Active / Single-Focus Highlight Border
        if Slot.Def.StepState = ssActive then
        begin
          G.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)),
            MakeRect(Single(R.Left), Single(R.Top) + 2.0, Single(ScaleDIP(3)), Single(R.Height) - 4.0));
          G.DrawRectangle(ActivePen, R.Left + 1, R.Top + 1, R.Width - 2, R.Height - 2);
        end;

        // Bottom separator border
        G.DrawLine(BorderPen, R.Left, R.Bottom - 1, R.Right, R.Bottom - 1);

        // Arrow indicator: > if collapsed, v if expanded
        if Slot.Def.IsCollapsed then
          ArrowStr := #$25B6
        else
          ArrowStr := #$25BC;

        CurX := R.Left + ScaleDIP(10);
        G.DrawString(ArrowStr, Length(ArrowStr), TitleFont,
          MakePoint(CurX, Single(R.Top) + (R.Height - ScaleDIP(16)) * 0.5),
          THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
        CurX := CurX + ScaleDIP(18);

        // Optional Step Badge
        if Slot.Def.StepBadge <> '' then
        begin
          BadgeH := Max(Single(ScaleDIP(18)), 16.0);
          G.MeasureString(Slot.Def.StepBadge, Length(Slot.Def.StepBadge), BadgeFont,
            MakePoint(0.0, 0.0), TitleSize);
          BadgeW := Max(BadgeH, TitleSize.Width + ScaleDIP(10));
          case Slot.Def.StepState of
            ssActive:
              begin BadgeBg := Tokens.Primary; BadgeFg := Tokens.OnPrimary; end;
            ssCompleted:
              begin BadgeBg := Tokens.Success; BadgeFg := Tokens.OnPrimary; end;
            ssWarning:
              begin BadgeBg := Tokens.Warning; BadgeFg := Tokens.OnPrimary; end;
          else
            BadgeBg := Tokens.SurfaceAlt;
            BadgeFg := Tokens.Ink;
          end;
          BadgeFg := HbEnsureContrastColor(BadgeFg, BadgeBg, Tokens.Ink, 4.5);
          var BadgeRect := MakeRect(CurX, Single(R.Top) + (R.Height - BadgeH) * 0.5, BadgeW, BadgeH);
          var BadgePath := HbCreateRoundRectPath(BadgeRect, BadgeH * 0.5);
          try
            G.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(BadgeBg)), BadgePath);
            if Slot.Def.StepState = ssNormal then
              G.DrawPath(BorderPen, BadgePath);
          finally
            BadgePath.Free;
          end;
          G.DrawString(Slot.Def.StepBadge, Length(Slot.Def.StepBadge), BadgeFont,
            BadgeRect, StrFmtBadge, THbGdiPlusScratchpad.SolidBrush(ColorToARGB(BadgeFg)));
          CurX := CurX + BadgeW + ScaleDIP(8);
        end;

        // Right-side Completion Checkmark / Warning indicator
        RightEdge := R.Right - ScaleDIP(12);
        if Slot.Def.StepState = ssCompleted then
        begin
          var MidY := Single(R.Top) + R.Height * 0.5;
          var Cx := RightEdge - ScaleDIP(10);
          var Pts: array[0..2] of TGPPointF;
          Pts[0] := MakePoint(Cx - ScaleDIP(5), MidY);
          Pts[1] := MakePoint(Cx - ScaleDIP(1), MidY + ScaleDIP(4));
          Pts[2] := MakePoint(Cx + ScaleDIP(6), MidY - ScaleDIP(4));
          G.DrawLines(CheckPen, PGPPointF(@Pts[0]), 3);
          RightEdge := Cx - ScaleDIP(12);
        end
        else if Slot.Def.StepState = ssWarning then
        begin
          var DotD := Single(ScaleDIP(8));
          var DotRect := MakeRect(RightEdge - DotD, Single(R.Top) + (R.Height - DotD) * 0.5, DotD, DotD);
          var DotPath := HbCreateRoundRectPath(DotRect, DotD * 0.5);
          try
            G.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Warning)), DotPath);
          finally
            DotPath.Free;
          end;
          RightEdge := RightEdge - DotD - ScaleDIP(8);
        end;

        // Title
        G.MeasureString(Slot.Def.Title, Length(Slot.Def.Title), TitleFont, MakePoint(0.0, 0.0), TitleSize);
        TextMaxW := Max(Single(ScaleDIP(40)), RightEdge - CurX);
        var TitleRect := MakeRect(CurX, Single(R.Top) + (R.Height - ScaleDIP(18)) * 0.5,
          Min(TextMaxW, TitleSize.Width + ScaleDIP(6)), Single(ScaleDIP(20)));
        G.DrawString(Slot.Def.Title, Length(Slot.Def.Title), TitleFont,
          TitleRect, nil, THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
        CurX := TitleRect.X + TitleRect.Width + ScaleDIP(8);

        // SummaryText (preferred) or Subtitle
        if Slot.Def.SummaryText <> '' then
          InfoText := Slot.Def.SummaryText
        else
          InfoText := Slot.Def.Subtitle;
        if (InfoText <> '') and (CurX < RightEdge - ScaleDIP(20)) then
        begin
          G.MeasureString(InfoText, Length(InfoText), SubFont, MakePoint(0.0, 0.0), InfoSize);
          var InfoFmt := TGPStringFormat.Create;
          try
            InfoFmt.SetTrimming(StringTrimmingEllipsisCharacter);
            InfoFmt.SetFormatFlags(StringFormatFlagsNoWrap);
            var InfoRect := MakeRect(CurX, Single(R.Top) + (R.Height - ScaleDIP(16)) * 0.5,
              Max(4.0, RightEdge - CurX), Single(ScaleDIP(18)));
            G.DrawString(InfoText, Length(InfoText), SubFont, InfoRect, InfoFmt,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
          finally
            InfoFmt.Free;
          end;
        end;

        // Focus Ring
        if Focused and (I = FFocusedIndex) then
          G.DrawRectangle(FocusPen, R.Left + 2, R.Top + 2, R.Width - 4, R.Height - 4);
      end;
    finally
      StrFmtBadge.Free;
      BadgeFont.Free;
      SubFont.Free;
      TitleFont.Free;
      FontFam.Free;
      CheckPen.Free;
      ActivePen.Free;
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

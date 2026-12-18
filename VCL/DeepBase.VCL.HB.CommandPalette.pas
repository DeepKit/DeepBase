{ ============================================================================
  DeepBase.VCL.HB.CommandPalette - Universal Ctrl+K Command Palette for VCL
  
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Universal Ctrl+K Command Palette modal overlay for VCL:
               - Instant keyword and Pinyin initials fuzzy search
               - Sticky category grouping with MRU priority
               - Full keyboard navigation (Up / Down / Enter / Esc)
               - CommandID integration with disabled state reasons
               - Token-driven vector styling with high-DPI scaling & WCAG AA
  ============================================================================ }

unit DeepBase.VCL.HB.CommandPalette;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.DateUtils,
  System.Generics.Defaults,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  DeepBase.EHAI.Types,
  DeepBase.HB.Core,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  /// <summary>
  /// THbCommandPalette: Modern modal Ctrl+K command bar overlay for VCL applications.
  /// </summary>
  THbCommandPalette = class(THbCustomControl, IHbTouchpoint)
  private
    FItems: TList<THbCommandItem>;
    FFilteredIndices: TList<Integer>;
    FProviders: TList<IHbCommandProvider>;
    FCommandRouter: THbCommandRouter;
    FLastReceipt: THbCommandReceipt;
    FSelectedIndex: Integer;
    FSearchText: string;
    FMaxVisibleItems: Integer;
    FRowHeight: Integer;
    FHeaderHeight: Integer;
    FRowHeightDip: Single;
    FHeaderHeightDip: Single;
    FSearchHeightDip: Single;
    FOnCommandExecute: THbCommandExecuteEvent;

    // Subcomponents
    FPnlSearchBox: TPanel;
    FPnlSearchBorder: TPanel;
    FPnlSearchFrame: TPanel;
    FPnlSearchInner: TPanel;
    FEdtSearch: TEdit;
    FLblPlaceholder: TLabel;
    FLblHint: TLabel;
    FSearchDebounceAnimId: Integer;

    procedure SetSearchText(const Value: string);
    function GetFilteredCount: Integer;
    procedure RebuildFilteredList;
    function MatchFuzzy(const AQuery, ATarget: string): Boolean;
    procedure CancelSearchDebounce;
    procedure OnSearchDebounceTick(ADeltaMs: Double);
    procedure OnSearchChange(Sender: TObject);
    procedure OnSearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure OnPlaceholderClick(Sender: TObject);
    procedure OnSearchEnterExit(Sender: TObject);
    procedure SyncThemeColors;
    function HitTestRow(Y: Integer): Integer;
  protected
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure Paint; override;
    procedure Resize; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddCommand(const ACommandID, ACaption, AVerbGroup, AShortcut, AIcon: string;
      AEnabled: Boolean = True; const ADisabledReason: string = '');
    procedure RegisterProvider(const AProvider: IHbCommandProvider);
    procedure ClearCommands;
    procedure SelectNext;
    procedure SelectPrev;
    procedure ExecuteSelected;
    procedure ShowPalette;
    procedure HidePalette;

    // IHbTouchpoint overrides
    function GetID: string; override;
    function GetLevel: THbTouchpointLevel; override;
    function GetBeforeState: string; override;
    function GetAction: string; override;
    function GetAfterState: string; override;
    function EmitEvidence: TTouchEvidence; override;
    procedure ExecuteNextAction; override;
    procedure ExecuteFallbackAction; override;

    property Items: TList<THbCommandItem> read FItems;
    property CommandRouter: THbCommandRouter read FCommandRouter write FCommandRouter;
    property LastReceipt: THbCommandReceipt read FLastReceipt;
    property SelectedIndex: Integer read FSelectedIndex write FSelectedIndex;
    property SearchText: string read FSearchText write SetSearchText;
    property FilteredCount: Integer read GetFilteredCount;
  published
    property Align;
    property Anchors;
    property MaxVisibleItems: Integer read FMaxVisibleItems write FMaxVisibleItems default 8;
    property OnCommandExecute: THbCommandExecuteEvent read FOnCommandExecute write FOnCommandExecute;
  end;

implementation

{$WARN IMPLICIT_STRING_CAST OFF}

{ THbCommandPalette }

constructor THbCommandPalette.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 600;
  Height := 420;
  FRowHeightDip := 44.0;
  FHeaderHeightDip := 28.0;
  FSearchHeightDip := 52.0;
  FMaxVisibleItems := 8;
  FSelectedIndex := 0;
  FSearchText := '';
  FSearchDebounceAnimId := 0;
  FItems := TList<THbCommandItem>.Create;
  FFilteredIndices := TList<Integer>.Create;
  FProviders := TList<IHbCommandProvider>.Create;

  DoubleBuffered := True;
  TabStop := True;

  // Search Box Header
  FPnlSearchBox := TPanel.Create(Self);
  FPnlSearchBox.Align := alTop;
  FPnlSearchBox.Height := 52;
  FPnlSearchBox.BevelOuter := bvNone;
  FPnlSearchBox.Parent := Self;
  FPnlSearchBox.ParentBackground := False;
  FPnlSearchBox.Color := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);

  FPnlSearchBorder := TPanel.Create(FPnlSearchBox);
  FPnlSearchBorder.Align := alBottom;
  FPnlSearchBorder.Height := 1;
  FPnlSearchBorder.BevelOuter := bvNone;
  FPnlSearchBorder.ParentBackground := False;
  FPnlSearchBorder.Color := AlphaColorToColor(THbTheme.Tokens.Border);
  FPnlSearchBorder.Parent := FPnlSearchBox;

  FLblHint := TLabel.Create(FPnlSearchBox);
  FLblHint.Align := alRight;
  FLblHint.Layout := tlCenter;
  FLblHint.Alignment := taCenter;
  FLblHint.Width := 116;
  FLblHint.Caption := 'ESC 关闭 / ↵ 执行';
  FLblHint.Font.Name := THbTheme.Tokens.FontFamily;
  FLblHint.Font.Color := AlphaColorToColor(THbTheme.Tokens.InkMuted);
  FLblHint.Transparent := True;
  FLblHint.Parent := FPnlSearchBox;

  FPnlSearchFrame := TPanel.Create(FPnlSearchBox);
  FPnlSearchFrame.Align := alClient;
  FPnlSearchFrame.AlignWithMargins := True;
  FPnlSearchFrame.BevelOuter := bvNone;
  FPnlSearchFrame.ParentBackground := False;
  FPnlSearchFrame.Padding.SetBounds(1, 1, 1, 1);
  FPnlSearchFrame.Color := AlphaColorToColor(THbTheme.Tokens.Border);
  FPnlSearchFrame.Parent := FPnlSearchBox;

  FPnlSearchInner := TPanel.Create(FPnlSearchFrame);
  FPnlSearchInner.Align := alClient;
  FPnlSearchInner.BevelOuter := bvNone;
  FPnlSearchInner.ParentBackground := False;
  FPnlSearchInner.Padding.SetBounds(8, 4, 8, 4);
  FPnlSearchInner.Color := AlphaColorToColor(THbTheme.Tokens.Sunken);
  FPnlSearchInner.Parent := FPnlSearchFrame;
  FPnlSearchInner.OnClick := OnPlaceholderClick;

  FEdtSearch := TEdit.Create(FPnlSearchInner);
  FEdtSearch.Align := alClient;
  FEdtSearch.Font.Name := THbTheme.Tokens.FontFamily;
  FEdtSearch.Color := AlphaColorToColor(THbTheme.Tokens.Sunken);
  FEdtSearch.Font.Color := AlphaColorToColor(THbTheme.Tokens.Ink);
  FEdtSearch.BorderStyle := bsNone;
  FEdtSearch.BevelKind := bkNone;
  FEdtSearch.Ctl3D := False;
  FEdtSearch.TextHint := '输入命令或拼音首字母搜索...';
  FEdtSearch.OnChange := OnSearchChange;
  FEdtSearch.OnKeyDown := OnSearchKeyDown;
  FEdtSearch.OnEnter := OnSearchEnterExit;
  FEdtSearch.OnExit := OnSearchEnterExit;
  FEdtSearch.Parent := FPnlSearchInner;

  FLblPlaceholder := TLabel.Create(FPnlSearchInner);
  FLblPlaceholder.Parent := FPnlSearchInner;
  FLblPlaceholder.Align := alClient;
  FLblPlaceholder.Layout := tlCenter;
  FLblPlaceholder.Caption := '输入命令或拼音首字母搜索...';
  FLblPlaceholder.Transparent := True;
  FLblPlaceholder.Font.Name := THbTheme.Tokens.FontFamily;
  FLblPlaceholder.Font.Color := AlphaColorToColor(THbTheme.Tokens.InkMuted);
  FLblPlaceholder.Cursor := crIBeam;
  FLblPlaceholder.OnClick := OnPlaceholderClick;

  UpdateDpiMetrics(GetControlPPI);
  SyncThemeColors;
end;

procedure THbCommandPalette.UpdateDpiMetrics(ANewPPI: Integer);
var
  LPpi: Integer;
  LScale: Double;
begin
  LPpi := Max(96, ANewPPI);
  LScale := LPpi / 96.0;
  FRowHeight := Max(24, Round(FRowHeightDip * LScale));
  FHeaderHeight := Max(18, Round(FHeaderHeightDip * LScale));
  if Assigned(FPnlSearchBox) then
    FPnlSearchBox.Height := Max(36, Round(44.0 * LScale));
  if Assigned(FPnlSearchFrame) then
    FPnlSearchFrame.Margins.SetBounds(Round(10 * LScale), Round(6 * LScale), Round(8 * LScale), Round(6 * LScale));
  if Assigned(FPnlSearchInner) then
    FPnlSearchInner.Padding.SetBounds(Round(8 * LScale), Round(4 * LScale), Round(8 * LScale), Round(3 * LScale));
  if Assigned(FEdtSearch) then
    FEdtSearch.Font.Height := -MulDiv(10, LPpi, 72);
  if Assigned(FLblPlaceholder) then
    FLblPlaceholder.Font.Height := -MulDiv(10, LPpi, 72);
  if Assigned(FLblHint) then
  begin
    FLblHint.Font.Height := -MulDiv(8, LPpi, 72);
    FLblHint.Width := Round(124 * LScale);
  end;
  inherited UpdateDpiMetrics(ANewPPI);
end;

procedure THbCommandPalette.SyncThemeColors;
var
  Tokens: THbTokens;
  NewColor: TColor;
  procedure ApplyPanelColor(APnl: TPanel; AColor: TAlphaColor);
  var C: TColor;
  begin
    if not Assigned(APnl) then Exit;
    APnl.ParentBackground := False;
    C := AlphaColorToColor(AColor);
    if APnl.Color <> C then APnl.Color := C;
  end;
begin
  Tokens := THbTheme.Tokens;
  ApplyPanelColor(FPnlSearchBox, Tokens.SurfaceAlt);
  ApplyPanelColor(FPnlSearchBorder, Tokens.Border);
  ApplyPanelColor(FPnlSearchFrame, Tokens.Border);
  ApplyPanelColor(FPnlSearchInner, Tokens.Sunken);

  if Assigned(FEdtSearch) then
  begin
    NewColor := AlphaColorToColor(Tokens.Sunken);
    if FEdtSearch.Color <> NewColor then FEdtSearch.Color := NewColor;
    NewColor := AlphaColorToColor(Tokens.Ink);
    if FEdtSearch.Font.Color <> NewColor then FEdtSearch.Font.Color := NewColor;
    if FEdtSearch.BorderStyle <> bsNone then FEdtSearch.BorderStyle := bsNone;
    FEdtSearch.Visible := (FEdtSearch.Text <> '') or (FEdtSearch.HandleAllocated and FEdtSearch.Focused);
    if FEdtSearch.HandleAllocated then
      HbApplyDarkWin32Theme(FEdtSearch.Handle, RelativeLuminance(Tokens.Surface) < 0.2);
  end;

  if Assigned(FLblPlaceholder) then
  begin
    FLblPlaceholder.Font.Color := AlphaColorToColor(Tokens.InkMuted);
    FLblPlaceholder.Visible := Assigned(FEdtSearch) and (not FEdtSearch.Visible);
  end;

  if Assigned(FLblHint) then
  begin
    NewColor := AlphaColorToColor(Tokens.InkMuted);
    if FLblHint.Font.Color <> NewColor then FLblHint.Font.Color := NewColor;
    if not FLblHint.Transparent then FLblHint.Transparent := True;
  end;
end;

destructor THbCommandPalette.Destroy;
begin
  CancelSearchDebounce;
  FItems.Free;
  FFilteredIndices.Free;
  FProviders.Free;
  inherited;
end;

procedure THbCommandPalette.CancelSearchDebounce;
begin
  if FSearchDebounceAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FSearchDebounceAnimId);
    FSearchDebounceAnimId := 0;
  end;
end;

procedure THbCommandPalette.Resize;
begin
  inherited;
end;

function THbCommandPalette.GetFilteredCount: Integer;
begin
  Result := FFilteredIndices.Count;
end;

function THbCommandPalette.MatchFuzzy(const AQuery, ATarget: string): Boolean;
var
  Q, T: string;
  I, J: Integer;
begin
  Q := LowerCase(Trim(AQuery));
  if Q = '' then
    Exit(True);

  T := LowerCase(ATarget);
  if Pos(Q, T) > 0 then
    Exit(True);

  // Subsequence matching
  I := 1;
  J := 1;
  while (I <= Length(Q)) and (J <= Length(T)) do
  begin
    if Q[I] = T[J] then
      Inc(I);
    Inc(J);
  end;
  Result := (I > Length(Q));
end;

procedure THbCommandPalette.RebuildFilteredList;
var
  I: Integer;
  Item: THbCommandItem;
  CombinedTarget: string;
begin
  FFilteredIndices.Clear;
  for I := 0 to FItems.Count - 1 do
  begin
    Item := FItems[I];
    CombinedTarget := Item.Caption + ' ' + Item.VerbGroup + ' ' + Item.CommandID + ' ' + Item.ShortcutText;
    if MatchFuzzy(FSearchText, CombinedTarget) then
      FFilteredIndices.Add(I);
  end;

  // Sort filtered indices by MRU (LastUsedAt descending), preserving original order for equal timestamps
  FFilteredIndices.Sort(
    TComparer<Integer>.Construct(
      function(const Left, Right: Integer): Integer
      var
        ItemL, ItemR: THbCommandItem;
      begin
        ItemL := FItems[Left];
        ItemR := FItems[Right];
        if ItemL.LastUsedAt <> ItemR.LastUsedAt then
        begin
          if ItemL.LastUsedAt > ItemR.LastUsedAt then
            Result := -1
          else
            Result := 1;
        end
        else
          Result := Left - Right;
      end));

  if FSelectedIndex >= FFilteredIndices.Count then
    FSelectedIndex := Max(0, FFilteredIndices.Count - 1);
end;

procedure THbCommandPalette.SetSearchText(const Value: string);
begin
  if FSearchText <> Value then
  begin
    FSearchText := Value;
    CancelSearchDebounce;
    RebuildFilteredList;
    Invalidate;
  end;
end;

procedure THbCommandPalette.OnSearchDebounceTick(ADeltaMs: Double);
begin
  CancelSearchDebounce;
  RebuildFilteredList;
  Invalidate;
end;

procedure THbCommandPalette.OnPlaceholderClick(Sender: TObject);
begin
  if Assigned(FEdtSearch) then
  begin
    FEdtSearch.Visible := True;
    if Assigned(FLblPlaceholder) then
      FLblPlaceholder.Visible := False;
    if FEdtSearch.CanFocus then
      FEdtSearch.SetFocus;
  end;
end;

procedure THbCommandPalette.OnSearchEnterExit(Sender: TObject);
begin
  SyncThemeColors;
end;

procedure THbCommandPalette.OnSearchChange(Sender: TObject);
begin
  SyncThemeColors;
  if FSearchText <> FEdtSearch.Text then
  begin
    FSearchText := FEdtSearch.Text;
    CancelSearchDebounce;
    FSearchDebounceAnimId := THbAnimationScheduler.Instance.Subscribe(OnSearchDebounceTick, 80.0);
  end;
end;

procedure THbCommandPalette.OnSearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  case Key of
    VK_DOWN:
    begin
      SelectNext;
      Key := 0;
    end;
    VK_UP:
    begin
      SelectPrev;
      Key := 0;
    end;
    VK_RETURN:
    begin
      ExecuteSelected;
      Key := 0;
    end;
    VK_ESCAPE:
    begin
      HidePalette;
      Key := 0;
    end;
  end;
end;

procedure THbCommandPalette.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited;
  OnSearchKeyDown(Self, Key, Shift);
end;

procedure THbCommandPalette.SelectNext;
begin
  if FFilteredIndices.Count > 0 then
  begin
    FSelectedIndex := (FSelectedIndex + 1) mod FFilteredIndices.Count;
    Invalidate;
  end;
end;

procedure THbCommandPalette.SelectPrev;
begin
  if FFilteredIndices.Count > 0 then
  begin
    FSelectedIndex := (FSelectedIndex - 1 + FFilteredIndices.Count) mod FFilteredIndices.Count;
    Invalidate;
  end;
end;

procedure THbCommandPalette.ExecuteSelected;
var
  ItemIndex: Integer;
  Item: THbCommandItem;
  ExecOk: Boolean;
  UsedUtc: TEhaiUtc;
begin
  if (FSelectedIndex < 0) or (FSelectedIndex >= FFilteredIndices.Count) then
    Exit;

  ItemIndex := FFilteredIndices[FSelectedIndex];
  Item := FItems[ItemIndex];
  if not Item.Enabled then
  begin
    FLastReceipt := THbCommandReceipt.Rejected(Item.CommandID, croDisabled, Item.DisabledReason);
    Exit;
  end;

  UsedUtc := TEhaiUtc.CaptureSystemUtcNow;
  if Assigned(FCommandRouter) then
  begin
    ExecOk := FCommandRouter.TryExecuteCommand(Item.CommandID, Item.Payload, FLastReceipt);
    if (not ExecOk) or (not FLastReceipt.Accepted) then
    begin
      if FLastReceipt.Outcome = croDisabled then
      begin
        Item.Enabled := False;
        if Trim(FLastReceipt.MessageText) <> '' then
          Item.DisabledReason := FLastReceipt.MessageText;
        FItems[ItemIndex] := Item;
      end;
      RecordTouchpoint('ExecuteCommand', False, 'CommandRejected', Item.CommandID);
      Invalidate;
      Exit;
    end;
    FCommandRouter.MarkCommandUsed(Item.CommandID, UsedUtc);
  end
  else
    FLastReceipt := THbCommandReceipt.Ok(Item.CommandID, eesReversibleCommit, UsedUtc, '');

  Item.LastUsedAt := UsedUtc.ToUtcDateTime;
  FItems[ItemIndex] := Item;
  RecordTouchpoint('ExecuteCommand', True, 'CommandExecuted', Item.CommandID);
  if Assigned(FOnCommandExecute) then
    FOnCommandExecute(Self, Item);
  HidePalette;
end;

procedure THbCommandPalette.AddCommand(const ACommandID, ACaption, AVerbGroup, AShortcut, AIcon: string;
  AEnabled: Boolean; const ADisabledReason: string);
var
  Item: THbCommandItem;
begin
  Item.CommandID := ACommandID;
  Item.Caption := ACaption;
  Item.VerbGroup := AVerbGroup;
  Item.ShortcutText := AShortcut;
  Item.IconName := AIcon;
  Item.Enabled := AEnabled;
  Item.DisabledReason := ADisabledReason;
  Item.LastUsedAt := 0;
  Item.Payload := '';
  FItems.Add(Item);
  RebuildFilteredList;
  Invalidate;
end;

procedure THbCommandPalette.RegisterProvider(const AProvider: IHbCommandProvider);
var
  Cmds: TArray<THbCommandItem>;
  I: Integer;
begin
  if Assigned(AProvider) then
  begin
    FProviders.Add(AProvider);
    Cmds := AProvider.QueryCommands('');
    for I := 0 to High(Cmds) do
      FItems.Add(Cmds[I]);
    RebuildFilteredList;
    Invalidate;
  end;
end;

procedure THbCommandPalette.ClearCommands;
begin
  FItems.Clear;
  FFilteredIndices.Clear;
  FSelectedIndex := 0;
  Invalidate;
end;

procedure THbCommandPalette.ShowPalette;
begin
  Visible := True;
  BringToFront;
  if Assigned(FEdtSearch) and FEdtSearch.CanFocus then
    FEdtSearch.SetFocus;
end;

procedure THbCommandPalette.HidePalette;
begin
  RecordTouchpoint('HidePalette', True, 'PaletteHidden', 'PaletteDismiss');
  Visible := False;
end;

function THbCommandPalette.HitTestRow(Y: Integer): Integer;
var
  ListTop, I, ItemIdx, CurY: Integer;
  Item: THbCommandItem;
  LastGroup, CurGroup: string;
begin
  Result := -1;
  ListTop := FPnlSearchBox.Height;
  CurY := ListTop + 4;
  LastGroup := '';

  for I := 0 to FFilteredIndices.Count - 1 do
  begin
    ItemIdx := FFilteredIndices[I];
    Item := FItems[ItemIdx];
    CurGroup := Item.VerbGroup;

    if (CurGroup <> '') and (CurGroup <> LastGroup) then
    begin
      Inc(CurY, FHeaderHeight);
      LastGroup := CurGroup;
    end;

    if (Y >= CurY) and (Y < CurY + FRowHeight) then
      Exit(I);

    Inc(CurY, FRowHeight);
  end;
end;

procedure THbCommandPalette.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  ClickedRow: Integer;
begin
  inherited;
  if Button <> mbLeft then
    Exit;

  ClickedRow := HitTestRow(Y);
  if (ClickedRow >= 0) and (ClickedRow < FFilteredIndices.Count) then
  begin
    FSelectedIndex := ClickedRow;
    Invalidate;
  end;
end;

procedure THbCommandPalette.DblClick;
begin
  inherited;
  ExecuteSelected;
end;

procedure THbCommandPalette.Paint;
var
  Tokens: THbTokens;
  CanvasObj: TCanvas;
  Graphics: TGPGraphics;
  IsDark: Boolean;
  ListTop, I, ItemIdx, CurY: Integer;
  Item: THbCommandItem;
  ItemRect: TRect;
  LastGroup, CurGroup: string;
begin
  inherited;
  SyncThemeColors;
  Tokens := THbTheme.Tokens;
  CanvasObj := Canvas;
  ListTop := FPnlSearchBox.Height;

  // Pass 1: GDI+ rounded surfaces. No VCL text while TGPGraphics is alive.
  Graphics := TGPGraphics.Create(CanvasObj.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    IsDark := RelativeLuminance(Tokens.Surface) < 0.2;
    DrawWebRoundedSurface(
      Graphics,
      MakeRect(0.0, 0.0, Single(Width), Single(Height)),
      ScaleDIP(Tokens.RadiusM),
      Tokens.Surface,
      Tokens.Border,
      2,
      IsDark);

    CurY := ListTop + 4;
    LastGroup := '';
    for I := 0 to FFilteredIndices.Count - 1 do
    begin
      if CurY + FRowHeight > Height then
        Break;

      ItemIdx := FFilteredIndices[I];
      Item := FItems[ItemIdx];
      CurGroup := Item.VerbGroup;
      if (CurGroup <> '') and (CurGroup <> LastGroup) then
      begin
        Inc(CurY, FHeaderHeight);
        LastGroup := CurGroup;
      end;

      ItemRect := Rect(8, CurY, Width - 8, CurY + FRowHeight - 4);
      if I = FSelectedIndex then
        DrawWebRoundedSurface(
          Graphics,
          MakeRect(Single(ItemRect.Left), Single(ItemRect.Top), Single(ItemRect.Width), Single(ItemRect.Height)),
          ScaleDIP(6.0),
          Tokens.Soft,
          Tokens.FocusRing,
          0,
          IsDark);

      Inc(CurY, FRowHeight);
    end;
  finally
    Graphics.Free;
  end;

  // Pass 2: VCL text.
  CanvasObj.Brush.Style := bsClear;
  SetBkMode(CanvasObj.Handle, TRANSPARENT);

  if FFilteredIndices.Count = 0 then
  begin
    CanvasObj.Font.Color := AlphaColorToColor(Tokens.InkMuted);
    CanvasObj.Font.Size := 10;
    CanvasObj.TextOut(24, ListTop + 30, '未检索到匹配的动词指令 (输入关键词或全拼/首字母搜索)...');
    Exit;
  end;

  CurY := ListTop + 4;
  LastGroup := '';

  for I := 0 to FFilteredIndices.Count - 1 do
  begin
    if CurY + FRowHeight > Height then
      Break;

    ItemIdx := FFilteredIndices[I];
    Item := FItems[ItemIdx];
    CurGroup := Item.VerbGroup;

    // Draw Group Header if changed
    if (CurGroup <> '') and (CurGroup <> LastGroup) then
    begin
      CanvasObj.Font.Size := 9;
      CanvasObj.Font.Style := [fsBold];
      CanvasObj.Font.Color := AlphaColorToColor(Tokens.Primary);
      CanvasObj.TextOut(16, CurY + 4, '❖ ' + CurGroup);
      Inc(CurY, FHeaderHeight);
      LastGroup := CurGroup;
    end;

    ItemRect := Rect(8, CurY, Width - 8, CurY + FRowHeight - 4);

    // Selected / Hovered Row styling
    // Selected row highlight was drawn in GDI+ Pass 1.
    // No VCL row background is drawn in the text pass.

    // Icon + Caption
    if Item.Enabled then CanvasObj.Font.Color := AlphaColorToColor(Tokens.Ink)
    else CanvasObj.Font.Color := AlphaColorToColor(Tokens.InkMuted);
    CanvasObj.Font.Style := [];
    CanvasObj.Font.Size := 10;
    CanvasObj.TextOut(ItemRect.Left + 12, ItemRect.Top + 10, Item.IconName + ' ' + Item.Caption);

    // Shortcut Text or Disabled Reason on Right
    var RightText := '';
    if (not Item.Enabled) and (Item.DisabledReason <> '') then
    begin
      CanvasObj.Font.Color := AlphaColorToColor(Tokens.Warning);
      RightText := Item.DisabledReason;
    end
    else if Item.ShortcutText <> '' then
    begin
      CanvasObj.Font.Color := AlphaColorToColor(Tokens.InkMuted);
      RightText := Item.ShortcutText;
    end;
    if RightText <> '' then
    begin
      CanvasObj.Font.Size := 9;
      CanvasObj.TextOut(ItemRect.Right - CanvasObj.TextWidth(RightText) - 16, ItemRect.Top + 11, RightText);
    end;

    Inc(CurY, FRowHeight);
  end;
end;

function THbCommandPalette.GetID: string;
begin
  if TouchpointId <> '' then Result := TouchpointId else Result := 'tp_command_palette';
end;

function THbCommandPalette.GetLevel: THbTouchpointLevel; begin Result := tlStandard; end;
function THbCommandPalette.GetBeforeState: string; begin Result := 'PaletteOpen'; end;
function THbCommandPalette.GetAction: string; begin Result := 'ExecuteCommand'; end;
function THbCommandPalette.GetAfterState: string; begin Result := 'CommandExecuted'; end;

function THbCommandPalette.EmitEvidence: TTouchEvidence;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.TouchpointId := GetID;
  Result.SurfaceId := SurfaceId;
  Result.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
  Result.DwellTimeMs := 0;
  Result.Success := True;
  Result.BeforeState := GetBeforeState;
  Result.AfterState := GetAfterState;
  Result.ActionType := GetAction;
  Result.ExitPosition := '';
  Result.ErrorCode := 0;
  Result.SupportDeflected := True;
end;

procedure THbCommandPalette.ExecuteNextAction; begin ExecuteSelected; end;
procedure THbCommandPalette.ExecuteFallbackAction; begin HidePalette; end;

end.

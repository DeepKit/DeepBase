{ ============================================================================
  DeepBase.HB.Menu.Types - Vector MenuBar & PopupMenu Pure Model (SSOT)

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure RTL contracts for WP6 THbMenuBar & THbPopupMenu:
               - THbMenuItem with direct THbCommandRouter SSOT binding
               - Mnemonic parsing (&File / && escape) and keyboard routing
               - Multi-monitor / negative-coordinate / HiDPI popup flip math
  ============================================================================ }

unit DeepBase.HB.Menu.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  DeepBase.HB.Core,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router;

type
  EHbMenuException = class(Exception);

  THbMenuItemKind = (
    mikAction,
    mikCheck,
    mikRadio,
    mikSeparator,
    mikSubMenu
  );

  THbMenuItem = class
  private
    FId: string;
    FCaption: string;
    FCommandId: string;
    FShortcutText: string;
    FIconName: string;
    FKind: THbMenuItemKind;
    FEnabled: Boolean;
    FChecked: Boolean;
    FRadioGroupIndex: Integer;
    FVisible: Boolean;
    FTag: NativeInt;
    FDisabledReason: string;
    FOnClick: TNotifyEvent;
    FParent: THbMenuItem;
    FChildren: TObjectList<THbMenuItem>;
    procedure EnforceRadioExclusive;
  public
    constructor Create(const AId: string = ''; const ACaption: string = '';
      AKind: THbMenuItemKind = mikAction);
    destructor Destroy; override;

    function AddChild(const AId, ACaption: string; const ACommandId: string = '';
      AOnClick: TNotifyEvent = nil; const AShortcut: string = ''): THbMenuItem;
    function AddCheckChild(const AId, ACaption: string; AChecked: Boolean = False;
      AOnClick: TNotifyEvent = nil): THbMenuItem;
    function AddRadioChild(const AId, ACaption: string; AGroupIndex: Integer;
      AChecked: Boolean = False; AOnClick: TNotifyEvent = nil): THbMenuItem;
    function AddSeparator: THbMenuItem;
    function HasChildren: Boolean;

    function MnemonicChar: Char;
    function DisplayCaption: string;
    procedure SyncFromRouter(ARouter: THbCommandRouter; const AActiveScopeId: string = '');
    procedure SyncTreeFromRouter(ARouter: THbCommandRouter; const AActiveScopeId: string = '');
    function Execute(ASender: TObject; ARouter: THbCommandRouter;
      const AActiveScopeId: string = ''): Boolean;

    property Id: string read FId write FId;
    property Caption: string read FCaption write FCaption;
    property CommandId: string read FCommandId write FCommandId;
    property ShortcutText: string read FShortcutText write FShortcutText;
    property IconName: string read FIconName write FIconName;
    property Kind: THbMenuItemKind read FKind write FKind;
    property Enabled: Boolean read FEnabled write FEnabled;
    property Checked: Boolean read FChecked write FChecked;
    property RadioGroupIndex: Integer read FRadioGroupIndex write FRadioGroupIndex;
    property Visible: Boolean read FVisible write FVisible;
    property Tag: NativeInt read FTag write FTag;
    property DisabledReason: string read FDisabledReason write FDisabledReason;
    property OnClick: TNotifyEvent read FOnClick write FOnClick;
    property Parent: THbMenuItem read FParent;
    property Children: TObjectList<THbMenuItem> read FChildren;
  end;

  THbMenuItemEvent = procedure(Sender: TObject; AItem: THbMenuItem) of object;

  /// <summary>
  /// Pure multi-monitor / negative-coordinate / HiDPI popup placement math.
  /// </summary>
  THbMenuPopupPlacementMath = record
    class function ComputePopupRect(const AAnchorPt: TPoint; APopupWidthPx, APopupHeightPx: Integer;
      const AWorkarea: TRect; ADPI: Integer; const ASubMenuParentRect: TRect;
      AIsSubMenu: Boolean): TRect; static;
    class function FindMnemonicIndex(const AItems: TArray<THbMenuItem>; AKeyChar: Char): Integer; static;
  end;

implementation

{ THbMenuItem }

constructor THbMenuItem.Create(const AId, ACaption: string; AKind: THbMenuItemKind);
begin
  inherited Create;
  FId := AId;
  FCaption := ACaption;
  FKind := AKind;
  FEnabled := True;
  FVisible := True;
  FChildren := TObjectList<THbMenuItem>.Create(True);
end;

destructor THbMenuItem.Destroy;
begin
  FChildren.Free;
  inherited Destroy;
end;

function THbMenuItem.AddChild(const AId, ACaption, ACommandId: string;
  AOnClick: TNotifyEvent; const AShortcut: string): THbMenuItem;
begin
  Result := THbMenuItem.Create(AId, ACaption, mikAction);
  Result.CommandId := ACommandId;
  Result.ShortcutText := AShortcut;
  Result.OnClick := AOnClick;
  Result.FParent := Self;
  FChildren.Add(Result);
  if (FKind = mikAction) and (FChildren.Count > 0) then
    FKind := mikSubMenu;
end;

function THbMenuItem.AddCheckChild(const AId, ACaption: string; AChecked: Boolean;
  AOnClick: TNotifyEvent): THbMenuItem;
begin
  Result := THbMenuItem.Create(AId, ACaption, mikCheck);
  Result.Checked := AChecked;
  Result.OnClick := AOnClick;
  Result.FParent := Self;
  FChildren.Add(Result);
  if FKind = mikAction then
    FKind := mikSubMenu;
end;

function THbMenuItem.AddRadioChild(const AId, ACaption: string; AGroupIndex: Integer;
  AChecked: Boolean; AOnClick: TNotifyEvent): THbMenuItem;
begin
  Result := THbMenuItem.Create(AId, ACaption, mikRadio);
  Result.RadioGroupIndex := AGroupIndex;
  Result.Checked := AChecked;
  Result.OnClick := AOnClick;
  Result.FParent := Self;
  FChildren.Add(Result);
  if FKind = mikAction then
    FKind := mikSubMenu;
  if AChecked then
    Result.EnforceRadioExclusive;
end;

function THbMenuItem.AddSeparator: THbMenuItem;
begin
  Result := THbMenuItem.Create('', '', mikSeparator);
  Result.Enabled := False;
  Result.FParent := Self;
  FChildren.Add(Result);
end;

function THbMenuItem.HasChildren: Boolean;
begin
  Result := FChildren.Count > 0;
end;

procedure THbMenuItem.EnforceRadioExclusive;
var
  LSibling: THbMenuItem;
begin
  if (FParent = nil) or (FKind <> mikRadio) then
    Exit;
  for LSibling in FParent.Children do
    if (LSibling <> Self) and (LSibling.Kind = mikRadio) and
       (LSibling.RadioGroupIndex = FRadioGroupIndex) then
      LSibling.Checked := False;
end;

function THbMenuItem.MnemonicChar: Char;
var
  I, Len: Integer;
begin
  Result := #0;
  Len := Length(FCaption);
  I := 1;
  while I <= Len do
  begin
    if FCaption[I] = '&' then
    begin
      if (I < Len) and (FCaption[I + 1] = '&') then
        Inc(I, 2)
      else if I < Len then
      begin
        Result := UpCase(FCaption[I + 1]);
        Exit;
      end
      else
        Inc(I);
    end
    else
      Inc(I);
  end;
end;

function THbMenuItem.DisplayCaption: string;
var
  I, Len: Integer;
  SB: TStringBuilder;
begin
  Len := Length(FCaption);
  if Pos('&', FCaption) = 0 then
    Exit(FCaption);
  SB := TStringBuilder.Create(Len);
  try
    I := 1;
    while I <= Len do
    begin
      if FCaption[I] = '&' then
      begin
        if (I < Len) and (FCaption[I + 1] = '&') then
        begin
          SB.Append('&');
          Inc(I, 2);
        end
        else
          Inc(I);
      end
      else
      begin
        SB.Append(FCaption[I]);
        Inc(I);
      end;
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

procedure THbMenuItem.SyncFromRouter(ARouter: THbCommandRouter; const AActiveScopeId: string);
var
  LCmd: THbRegisteredCommand;
  LDisableInfo: IHbCommandDisableInfo;
begin
  if (ARouter = nil) or (Trim(FCommandId) = '') then
    Exit;
  if ARouter.GetCommand(FCommandId, LCmd) then
  begin
    if LCmd.Item.ShortcutText <> '' then
      FShortcutText := LCmd.Item.ShortcutText;
    if (Trim(FCaption) = '') and (LCmd.Item.Caption <> '') then
      FCaption := LCmd.Item.Caption;
    if LCmd.ScopeApplies(AActiveScopeId) and Assigned(LCmd.Source) then
      FEnabled := LCmd.Source.CanPreviewExecute(FCommandId)
    else
      FEnabled := False;
    if (not FEnabled) and Assigned(LCmd.Source) and
       Supports(LCmd.Source, IHbCommandDisableInfo, LDisableInfo) then
      FDisabledReason := LDisableInfo.GetDisabledReason(FCommandId)
    else
      FDisabledReason := '';
  end
  else
  begin
    FEnabled := False;
    FDisabledReason := '命令未注册: ' + FCommandId;
  end;
end;

procedure THbMenuItem.SyncTreeFromRouter(ARouter: THbCommandRouter; const AActiveScopeId: string);
var
  LChild: THbMenuItem;
begin
  SyncFromRouter(ARouter, AActiveScopeId);
  for LChild in FChildren do
    LChild.SyncTreeFromRouter(ARouter, AActiveScopeId);
end;

function THbMenuItem.Execute(ASender: TObject; ARouter: THbCommandRouter;
  const AActiveScopeId: string): Boolean;
begin
  if (not FVisible) or (not FEnabled) or (FKind = mikSeparator) or HasChildren then
    Exit(False);

  if FKind = mikCheck then
    FChecked := not FChecked
  else if FKind = mikRadio then
  begin
    FChecked := True;
    EnforceRadioExclusive;
  end;

  if (Trim(FCommandId) <> '') and Assigned(ARouter) then
    Result := ARouter.ExecuteCommandInScope(FCommandId, '', AActiveScopeId)
  else
  begin
    if Assigned(FOnClick) then
      FOnClick(ASender);
    Result := True;
  end;
end;

{ THbMenuPopupPlacementMath }

class function THbMenuPopupPlacementMath.ComputePopupRect(const AAnchorPt: TPoint;
  APopupWidthPx, APopupHeightPx: Integer; const AWorkarea: TRect; ADPI: Integer;
  const ASubMenuParentRect: TRect; AIsSubMenu: Boolean): TRect;
var
  LScale: Single;
  LMargin, LOverlap, LW, LH, LX, LY, LMaxW, LMaxH: Integer;
begin
  LScale := Max(96, ADPI) / 96.0;
  LMargin := Max(4, Round(4.0 * LScale));
  LOverlap := Max(2, Round(4.0 * LScale));

  LMaxW := Max(80, AWorkarea.Width - LMargin * 2);
  LMaxH := Max(40, AWorkarea.Height - LMargin * 2);
  LW := Min(Max(60, APopupWidthPx), LMaxW);
  LH := Min(Max(32, APopupHeightPx), LMaxH);

  if AIsSubMenu then
  begin
    LX := ASubMenuParentRect.Right - LOverlap;
    if LX + LW > AWorkarea.Right - LMargin then
      LX := ASubMenuParentRect.Left - LW + LOverlap;
    LY := ASubMenuParentRect.Top;
    if LY + LH > AWorkarea.Bottom - LMargin then
      LY := AWorkarea.Bottom - LMargin - LH;
  end
  else
  begin
    LX := AAnchorPt.X;
    LY := AAnchorPt.Y;
    if LX + LW > AWorkarea.Right - LMargin then
      LX := AAnchorPt.X - LW;
    if LY + LH > AWorkarea.Bottom - LMargin then
      LY := AAnchorPt.Y - LH;
  end;

  if LX < AWorkarea.Left + LMargin then
    LX := AWorkarea.Left + LMargin;
  if LX + LW > AWorkarea.Right - LMargin then
    LX := AWorkarea.Right - LMargin - LW;
  if LY < AWorkarea.Top + LMargin then
    LY := AWorkarea.Top + LMargin;
  if LY + LH > AWorkarea.Bottom - LMargin then
    LY := AWorkarea.Bottom - LMargin - LH;

  Result := Rect(LX, LY, LX + LW, LY + LH);
end;

class function THbMenuPopupPlacementMath.FindMnemonicIndex(const AItems: TArray<THbMenuItem>;
  AKeyChar: Char): Integer;
var
  I: Integer;
  LTarget: Char;
begin
  Result := -1;
  LTarget := UpCase(AKeyChar);
  if LTarget = #0 then
    Exit;
  for I := 0 to High(AItems) do
    if Assigned(AItems[I]) and AItems[I].Visible and AItems[I].Enabled and
       (AItems[I].Kind <> mikSeparator) and (AItems[I].MnemonicChar = LTarget) then
      Exit(I);
end;

end.

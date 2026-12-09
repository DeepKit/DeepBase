{ ============================================================================
  DeepBase.VCL.HB.PageHost - Modern Page View Host Component for VCL

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: THbPageViewHost (US-02):
               - Complete page view host combining THbPageControl tab strip
                 with a dedicated content panel
               - Non-ownership lifecycle discipline (caller-owned content frames
                 are never freed by the host; FreeNotification double-guard)
               - Independent view state tracking (ScrollY, FilterText) per page
               - Overflow tab management and configurable MaxVisibleTabs
               - US-05 snapshot import/export for tab state persistence
  ============================================================================ }

unit DeepBase.VCL.HB.PageHost;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.UIAutomation,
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
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.PageControl.Types,
  DeepBase.HB.State.Storage,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.Accessibility;

type
  /// <summary>
  /// Internal runtime slot descriptor for a hosted page.
  /// </summary>
  THbPageSlot = class
  public
    TabId: string;
    Title: string;
    Content: TControl;
    Ownership: THbPageOwnership;
    ViewState: THbPageViewState;
    constructor Create(const ATabId, ATitle: string; AContent: TControl; AOwnership: THbPageOwnership);
  end;

  /// <summary>
  /// Event fired when the active hosted page changes.
  /// </summary>
  THbPageChangeEvent = procedure(Sender: TObject; const ANewTabId: string; APageIndex: Integer) of object;

  /// <summary>
  /// THbPageViewHost: Modern Full Page View Host Component for VCL.
  /// </summary>
  THbPageViewHost = class(TCustomControl, IHbSurfaceProvider, IHbAutomationHost)
  private
    FTabBar: THbPageControl;
    FContentContainer: TPanel;
    FPages: TObjectList<THbPageSlot>;
    FActivePageIndex: Integer;
    FExportedSelectionProvider: TObject;
    FRegisteredProviders: TList<TObject>;
    FOnPageChange: THbPageChangeEvent;

    function FindPageSlot(const ATabId: string; out AIndex: Integer): Boolean;
    procedure HandleTabBarChange(Sender: TObject; ANewIndex: Integer);
    procedure SyncActivePageContent(AOldIndex, ANewIndex: Integer);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Resize; override;
    procedure WMGetObject(var Message: TMessage); message WM_GETOBJECT;
    {$IF COMPILERVERSION >= 37.0}
    function InitUIAutomationProvider: IRawElementProviderSimple; override;
    {$ELSE}
    function InitUIAutomationProvider: IRawElementProviderSimple; virtual;
    {$IFEND}
  public
    // IHbAutomationHost
    procedure RegisterProvider(AProvider: TObject);
    procedure UnregisterProvider(AProvider: TObject);
    function GetAutomationProvider: IRawElementProviderSimple;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    function GetSurfaceColor: TAlphaColor;

    function AddPage(const ATabId, ATitle: string; AContent: TControl = nil;
      AOwnership: THbPageOwnership = poCallerOwned): Integer;
    procedure RemovePage(const ATabId: string);
    procedure ClearPages;

    procedure SelectPage(const ATabId: string);
    function GetActivePageContent: TControl;
    function GetActiveTabId: string;
    function GetPageContent(const ATabId: string): TControl;
    function GetPageCount: Integer;

    procedure SetPageContent(const ATabId: string; AContent: TControl;
      AOwnership: THbPageOwnership = poCallerOwned);

    procedure SetPageViewState(const ATabId: string; const AState: THbPageViewState);
    function GetPageViewState(const ATabId: string; out AState: THbPageViewState): Boolean;

    function GetSnapshot: THbPageViewStateSnapshot;
    procedure ApplySnapshot(const ASnapshot: THbPageViewStateSnapshot);
    procedure SaveStateToManager(AManager: THbDisplayStateManager; const AHostId: string);
    procedure LoadStateFromManager(AManager: THbDisplayStateManager; const AHostId: string);
    function CreateSelectionProvider: TObject;

    property TabBar: THbPageControl read FTabBar;
    property ContentContainer: TPanel read FContentContainer;
    property ActivePageIndex: Integer read FActivePageIndex;
    property ActiveTabId: string read GetActiveTabId;
    property PageCount: Integer read GetPageCount;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property TabStop;
    property OnPageChange: THbPageChangeEvent read FOnPageChange write FOnPageChange;
  end;

implementation

{ THbPageSlot }

constructor THbPageSlot.Create(const ATabId, ATitle: string; AContent: TControl; AOwnership: THbPageOwnership);
begin
  inherited Create;
  TabId := ATabId;
  Title := ATitle;
  Content := AContent;
  Ownership := AOwnership;
  ViewState := THbPageViewState.Create(ATabId, 0, '');
end;

{ THbPageViewHost }

constructor THbPageViewHost.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 600;
  Height := 450;
  DoubleBuffered := True;
  TabStop := True;
  FPages := TObjectList<THbPageSlot>.Create(True);
  FActivePageIndex := -1;
  FRegisteredProviders := TList<TObject>.Create;

  // 1. Top Tab Strip
  FTabBar := THbPageControl.Create(Self);
  FTabBar.Parent := Self;
  FTabBar.Align := alTop;
  FTabBar.Height := 38;
  FTabBar.OnTabChange := HandleTabBarChange;

  // 2. Client Content Area
  FContentContainer := TPanel.Create(Self);
  FContentContainer.Parent := Self;
  FContentContainer.Align := alClient;
  FContentContainer.BevelOuter := bvNone;
  // TColor has no alpha channel; keep only the RGB bits of the ARGB theme token.
  FContentContainer.Color := TColor(THbTheme.Tokens.Surface and $00FFFFFF);
  FContentContainer.DoubleBuffered := True;
end;

destructor THbPageViewHost.Destroy;
var
  I: Integer;
  Slot: THbPageSlot;
  Ctrl: TControl;
  Prov: TObject;
begin
  if Assigned(FRegisteredProviders) then
  begin
    for Prov in FRegisteredProviders.ToArray do
    begin
      if Prov is THbBaseAutomationProvider then
        THbBaseAutomationProvider(Prov).Disconnect;
    end;
    FRegisteredProviders.Free;
    FRegisteredProviders := nil;
  end;
  FExportedSelectionProvider := nil;

  for I := 0 to FPages.Count - 1 do
  begin
    Slot := FPages[I];
    Ctrl := Slot.Content;
    if Assigned(Ctrl) then
    begin
      if Slot.Ownership = poCallerOwned then
      begin
        Ctrl.RemoveFreeNotification(Self);
        // 只摘仍停在本宿主里的内容；已被外部挪走（如 Dock 换面时停进中转宿主）的，句柄不能在这里被销毁
        if (Ctrl.Parent = FContentContainer) and
          ((Owner = nil) or not (csDestroying in Owner.ComponentState)) then
          Ctrl.Parent := nil;
        Slot.Content := nil;
      end
      else
      begin
        Slot.Content := nil;
        Ctrl.Free;
      end;
    end;
  end;
  FPages.Free;
  // 必须置 nil：随后 inherited Destroy 销毁 TabBar/容器时 VCL 会回调 Notification(opRemove)，
  // 而 Notification 正靠 Assigned(FPages) 判断页表是否还在（悬垂读页表 = 关窗/换面偶发 AV）。
  FPages := nil;
  inherited Destroy;
end;

function THbPageViewHost.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

function THbPageViewHost.FindPageSlot(const ATabId: string; out AIndex: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to FPages.Count - 1 do
  begin
    if SameText(FPages[I].TabId, ATabId) then
    begin
      AIndex := I;
      Exit(True);
    end;
  end;
  AIndex := -1;
  Result := False;
end;

function THbPageViewHost.GetPageCount: Integer;
begin
  Result := FPages.Count;
end;

function THbPageViewHost.GetActiveTabId: string;
begin
  if (FActivePageIndex >= 0) and (FActivePageIndex < FPages.Count) then
    Result := FPages[FActivePageIndex].TabId
  else
    Result := '';
end;

function THbPageViewHost.GetActivePageContent: TControl;
begin
  if (FActivePageIndex >= 0) and (FActivePageIndex < FPages.Count) then
    Result := FPages[FActivePageIndex].Content
  else
    Result := nil;
end;

function THbPageViewHost.GetPageContent(const ATabId: string): TControl;
var
  Idx: Integer;
begin
  if FindPageSlot(ATabId, Idx) then
    Result := FPages[Idx].Content
  else
    Result := nil;
end;

function THbPageViewHost.AddPage(const ATabId, ATitle: string; AContent: TControl;
  AOwnership: THbPageOwnership): Integer;
var
  Slot: THbPageSlot;
  ExistingIdx: Integer;
begin
  if FindPageSlot(ATabId, ExistingIdx) then
    raise EHbPageHostException.CreateFmt('Page TabId "%s" already exists in PageViewHost', [ATabId]);

  if Assigned(AContent) and (AOwnership = poCallerOwned) then
  begin
    if AContent.Owner = Self then
      raise EHbPageHostException.Create('Caller-owned page content cannot have Host as Owner');
    AContent.FreeNotification(Self);
  end;

  Slot := THbPageSlot.Create(ATabId, ATitle, AContent, AOwnership);
  Result := FPages.Add(Slot);

  // Sync to TabBar
  FTabBar.AddTab(ATabId, ATitle);

  if Assigned(AContent) then
  begin
    AContent.Parent := FContentContainer;
    AContent.Align := alClient;
    AContent.Visible := (Result = 0);
  end;

  if FActivePageIndex = -1 then
  begin
    FActivePageIndex := 0;
    FTabBar.ActiveTabIndex := 0;
  end;
end;

procedure THbPageViewHost.RemovePage(const ATabId: string);
var
  Idx: Integer;
  Slot: THbPageSlot;
  Ctrl: TControl;
  OldActiveTabId: string;
  RemovingActive: Boolean;
  NewActiveIdx: Integer;
  I: Integer;
begin
  if FindPageSlot(ATabId, Idx) then
  begin
    OldActiveTabId := GetActiveTabId;
    RemovingActive := SameText(OldActiveTabId, ATabId);

    Slot := FPages[Idx];
    Ctrl := Slot.Content;
    if Assigned(Ctrl) then
    begin
      if Slot.Ownership = poCallerOwned then
      begin
        Ctrl.RemoveFreeNotification(Self);
        Ctrl.Parent := nil;
      end
      else
      begin
        Slot.Content := nil;
        Ctrl.Free;
      end;
    end;

    FPages.Delete(Idx);
    FTabBar.RemoveTab(Idx);

    if FPages.Count = 0 then
    begin
      FActivePageIndex := -1;
      FTabBar.ActiveTabIndex := -1;
    end
    else
    begin
      if not RemovingActive then
      begin
        // Active page was not removed; locate its new index after deletion
        if FindPageSlot(OldActiveTabId, NewActiveIdx) then
          FActivePageIndex := NewActiveIdx
        else
          FActivePageIndex := 0;
      end
      else
      begin
        // Active page was removed; select the page that shifted into this slot, or preceding
        if Idx < FPages.Count then
          FActivePageIndex := Idx
        else
          FActivePageIndex := FPages.Count - 1;
      end;

      FTabBar.ActiveTabIndex := FActivePageIndex;

      // Synchronize visibility of all pages: only active page content is visible
      for I := 0 to FPages.Count - 1 do
      begin
        if Assigned(FPages[I].Content) then
        begin
          if I = FActivePageIndex then
          begin
            FPages[I].Content.Parent := FContentContainer;
            FPages[I].Content.Align := alClient;
            FPages[I].Content.Visible := True;
          end
          else
            FPages[I].Content.Visible := False;
        end;
      end;

      if Assigned(FOnPageChange) and (FActivePageIndex >= 0) and (FActivePageIndex < FPages.Count) then
        FOnPageChange(Self, FPages[FActivePageIndex].TabId, FActivePageIndex);
    end;
  end;
end;

procedure THbPageViewHost.ClearPages;
var
  I: Integer;
  Slot: THbPageSlot;
  Ctrl: TControl;
begin
  for I := FPages.Count - 1 downto 0 do
  begin
    Slot := FPages[I];
    Ctrl := Slot.Content;
    if Assigned(Ctrl) then
    begin
      if Slot.Ownership = poCallerOwned then
      begin
        Ctrl.RemoveFreeNotification(Self);
        Ctrl.Parent := nil;
      end
      else
      begin
        Slot.Content := nil;
        Ctrl.Free;
      end;
    end;
  end;
  FPages.Clear;
  FTabBar.ClearTabs;
  FActivePageIndex := -1;
end;

procedure THbPageViewHost.SetPageContent(const ATabId: string; AContent: TControl;
  AOwnership: THbPageOwnership);
var
  Idx: Integer;
  Slot: THbPageSlot;
begin
  if not FindPageSlot(ATabId, Idx) then
    raise EHbPageHostException.CreateFmt('Page "%s" not found for SetPageContent', [ATabId]);

  Slot := FPages[Idx];
  if Assigned(Slot.Content) then
  begin
    if Slot.Ownership = poCallerOwned then
      Slot.Content.RemoveFreeNotification(Self);
    Slot.Content.Parent := nil;
    if Slot.Ownership = poHostOwned then
      Slot.Content.Free;
    Slot.Content := nil;
  end;

  if Assigned(AContent) then
  begin
    if AOwnership = poCallerOwned then
    begin
      if AContent.Owner = Self then
        raise EHbPageHostException.Create('Caller-owned page content cannot have Host as Owner');
      AContent.FreeNotification(Self);
    end;

    Slot.Ownership := AOwnership;
    Slot.Content := AContent;
    AContent.Parent := FContentContainer;
    AContent.Align := alClient;
    AContent.Visible := (Idx = FActivePageIndex);
  end;
end;

procedure THbPageViewHost.SelectPage(const ATabId: string);
var
  Idx: Integer;
begin
  if FindPageSlot(ATabId, Idx) then
  begin
    if FActivePageIndex <> Idx then
    begin
      FTabBar.ActiveTabIndex := Idx;
      // HandleTabBarChange will be triggered and call SyncActivePageContent
    end;
  end;
end;

procedure THbPageViewHost.HandleTabBarChange(Sender: TObject; ANewIndex: Integer);
var
  OldIndex: Integer;
begin
  if (ANewIndex >= 0) and (ANewIndex < FPages.Count) and (ANewIndex <> FActivePageIndex) then
  begin
    OldIndex := FActivePageIndex;
    FActivePageIndex := ANewIndex;
    SyncActivePageContent(OldIndex, ANewIndex);

    if Assigned(FOnPageChange) then
      FOnPageChange(Self, FPages[ANewIndex].TabId, ANewIndex);
  end;
end;

procedure THbPageViewHost.SyncActivePageContent(AOldIndex, ANewIndex: Integer);
var
  OldCtrl, NewCtrl: TControl;
begin
  if (AOldIndex >= 0) and (AOldIndex < FPages.Count) then
  begin
    OldCtrl := FPages[AOldIndex].Content;
    if Assigned(OldCtrl) then
      OldCtrl.Visible := False;
  end;

  if (ANewIndex >= 0) and (ANewIndex < FPages.Count) then
  begin
    NewCtrl := FPages[ANewIndex].Content;
    if Assigned(NewCtrl) then
    begin
      NewCtrl.Parent := FContentContainer;
      NewCtrl.Align := alClient;
      NewCtrl.Visible := True;
    end;
  end;
end;

procedure THbPageViewHost.Notification(AComponent: TComponent; Operation: TOperation);
var
  I: Integer;
  Slot: THbPageSlot;
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and Assigned(FPages) then
  begin
    for I := 0 to FPages.Count - 1 do
    begin
      Slot := FPages[I];
      if Slot.Content = AComponent then
      begin
        Slot.Content := nil;
        Break;
      end;
    end;
  end;
end;

procedure THbPageViewHost.Resize;
begin
  inherited Resize;
end;

procedure THbPageViewHost.SetPageViewState(const ATabId: string; const AState: THbPageViewState);
var
  Idx: Integer;
begin
  if FindPageSlot(ATabId, Idx) then
    FPages[Idx].ViewState := AState;
end;

function THbPageViewHost.GetPageViewState(const ATabId: string; out AState: THbPageViewState): Boolean;
var
  Idx: Integer;
begin
  Result := FindPageSlot(ATabId, Idx);
  if Result then
    AState := FPages[Idx].ViewState;
end;

function THbPageViewHost.GetSnapshot: THbPageViewStateSnapshot;
var
  I: Integer;
begin
  Result.ActiveTabId := GetActiveTabId;
  SetLength(Result.Pages, FPages.Count);
  for I := 0 to FPages.Count - 1 do
    Result.Pages[I] := FPages[I].ViewState;
end;

procedure THbPageViewHost.ApplySnapshot(const ASnapshot: THbPageViewStateSnapshot);
var
  P: THbPageViewState;
  Idx: Integer;
begin
  for P in ASnapshot.Pages do
  begin
    if FindPageSlot(P.TabId, Idx) then
      FPages[Idx].ViewState := P;
  end;

  if ASnapshot.ActiveTabId <> '' then
    SelectPage(ASnapshot.ActiveTabId);
end;

procedure THbPageViewHost.SaveStateToManager(AManager: THbDisplayStateManager; const AHostId: string);
var
  Snap: THbPageViewStateSnapshot;
  I: Integer;
  Prefix: string;
begin
  if AManager = nil then Exit;
  Snap := GetSnapshot;
  Prefix := AHostId;
  if Prefix = '' then Prefix := 'PageHost';
  AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_active_tab', ftIdentifier, ''));
  // ftIdentifier 不接受空值：没有选中页时不写该字段，避免把空标识当成一次写入拒绝。
  if Snap.ActiveTabId <> '' then
    AManager.SetValue('host', Prefix, Prefix + '_active_tab', Snap.ActiveTabId);
  for I := 0 to Length(Snap.Pages) - 1 do
  begin
    AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_' + Snap.Pages[I].TabId + '_scroll', ftInteger, '0'));
    AManager.SetValue('host', Prefix, Prefix + '_' + Snap.Pages[I].TabId + '_scroll', IntToStr(Snap.Pages[I].ScrollY));
  end;
end;

procedure THbPageViewHost.LoadStateFromManager(AManager: THbDisplayStateManager; const AHostId: string);
var
  Snap: THbPageViewStateSnapshot;
  I: Integer;
  Prefix, ValStr: string;
begin
  if AManager = nil then Exit;
  Snap := GetSnapshot;
  Prefix := AHostId;
  if Prefix = '' then Prefix := 'PageHost';
  if AManager.GetValue('host', Prefix, Prefix + '_active_tab', ValStr) and (ValStr <> '') then
    Snap.ActiveTabId := ValStr;
  for I := 0 to Length(Snap.Pages) - 1 do
  begin
    if AManager.GetValue('host', Prefix, Prefix + '_' + Snap.Pages[I].TabId + '_scroll', ValStr) then
      Snap.Pages[I].ScrollY := StrToIntDef(ValStr, Snap.Pages[I].ScrollY);
  end;
  ApplySnapshot(Snap);
end;

procedure THbPageViewHost.RegisterProvider(AProvider: TObject);
begin
  if Assigned(FRegisteredProviders) and Assigned(AProvider) and (not FRegisteredProviders.Contains(AProvider)) then
    FRegisteredProviders.Add(AProvider);
end;

procedure THbPageViewHost.UnregisterProvider(AProvider: TObject);
begin
  if AProvider = FExportedSelectionProvider then
    FExportedSelectionProvider := nil;
  if Assigned(FRegisteredProviders) then
    FRegisteredProviders.Remove(AProvider);
end;

function THbPageViewHost.GetAutomationProvider: IRawElementProviderSimple;
var
  O: TObject;
begin
  O := CreateSelectionProvider;
  Supports(O, IRawElementProviderSimple, Result);
end;

function THbPageViewHost.InitUIAutomationProvider: IRawElementProviderSimple;
begin
  Result := GetAutomationProvider;
end;

procedure THbPageViewHost.WMGetObject(var Message: TMessage);
var
  SimpleProv: IRawElementProviderSimple;
begin
  if (DWORD(Message.LParam) = DWORD(UiaRootObjectId)) or (Message.LParam = -25) then
  begin
    SimpleProv := GetAutomationProvider;
    if Assigned(SimpleProv) then
      Message.Result := UiaReturnRawElementProvider(Handle, Message.WParam, Message.LParam, SimpleProv)
    else
      Message.Result := 0;
  end
  else
    inherited;
end;

function THbPageViewHost.CreateSelectionProvider: TObject;
begin
  if FExportedSelectionProvider = nil then
  begin
    FExportedSelectionProvider := THbSelectionAutomationProvider.Create(
      Self,
      'PageViewHost',
      False,
      True,
      function: TArray<IRawElementProviderSimple>
      var
        CurTab: string;
        Item: THbSelectionItemAutomationProvider;
      begin
        CurTab := GetActiveTabId;
        if CurTab <> '' then
        begin
          Item := THbSelectionItemAutomationProvider.Create(Self, CurTab,
            function: Boolean begin Result := True; end, procedure begin end);
          Result := [Item as IRawElementProviderSimple];
        end
        else
          SetLength(Result, 0);
      end
    );
  end;
  Result := FExportedSelectionProvider;
end;

end.

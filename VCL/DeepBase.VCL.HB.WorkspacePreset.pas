{ ============================================================================
  DeepBase.VCL.HB.WorkspacePreset - Preset Manager & Tab-to-Float Bridge

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: WP5-A THbWorkspacePresetManager & WP5-B THbPageTabFloatBridge.
               Composes THbDockSite / THbPageViewHost / THbPageControl public APIs
               without expanding DeepBase.VCL.HB.Dock.pas or Floating.pas.
  ============================================================================ }

unit DeepBase.VCL.HB.WorkspacePreset;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.PageControl.Types,
  DeepBase.HB.WorkspacePreset.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Dock,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.PageHost;

type
  /// <summary>
  /// Manages named workspace presets over a THbDockSite without modifying Dock.pas.
  /// </summary>
  THbWorkspacePresetManager = class(TComponent)
  private
    FDockSite: THbDockSite;
    FStore: THbPresetStoreModel;
    FOnPresetApplied: THbPresetAppliedEvent;
    procedure SetDockSite(AValue: THbDockSite);
    function GetActivePresetId: string;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure RegisterPreset(const APreset: THbWorkspacePreset);
    function ApplyPreset(const APresetId: string): Boolean;
    function SaveUserOverride(const APresetId: string = ''): Boolean;
    function ResetCurrentPreset: Boolean;
    function ExportAllOverridesJson: string;
    function ImportAllOverridesJson(const AJson: string): Boolean;

    property Store: THbPresetStoreModel read FStore;
    property ActivePresetId: string read GetActivePresetId;
    property DockSite: THbDockSite read FDockSite write SetDockSite;
  published
    property OnPresetApplied: THbPresetAppliedEvent read FOnPresetApplied write FOnPresetApplied;
  end;

  THbFloatedTabEntry = class
  public
    TabId: string;
    Title: string;
    Content: TControl;
    Panel: THbDockPanel;
    ViewState: THbPageViewState;
  end;

  /// <summary>
  /// Bridges THbPageViewHost tabs and THbDockSite panels so tabs can tear out
  /// to split/floating windows and dock back with zero control destruction.
  /// </summary>
  THbPageTabFloatBridge = class(TComponent)
  private
    FPageHost: THbPageViewHost;
    FDockSite: THbDockSite;
    FFloatedEntries: TObjectDictionary<string, THbFloatedTabEntry>;
    FTearOutThresholdDip: Single;
    FDragActiveTabId: string;
    FDragStartPt: TPoint;
    FShowFloatFormOnTearOut: Boolean;
    FOnTabFloated: THbTabFloatEvent;
    FOnTabReturned: THbTabFloatEvent;
    procedure SetPageHost(AValue: THbPageViewHost);
    procedure SetDockSite(AValue: THbDockSite);
    procedure UnhookPageHost;
    procedure HookPageHost;
    procedure HandleTabDrag(Sender: TObject; ATabIndex: Integer; APhase: THbTabDragPhase;
      const AScreenPt: TPoint);
    procedure HandleTabPopOut(Sender: TObject; ATabIndex: Integer; const ATabId: string;
      const AScreenPt: TPoint);
    function FindTabTitle(const ATabId: string): string;
    function TearOutThresholdPx: Integer;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure EnableTabMicroActions(AShowPopOut: Boolean = True);
    function TearOutTabToFloat(const ATabId: string; const AScreenPt: TPoint;
      AShowFloatForm: Boolean = True): THbDockPanel;
    function ReturnTabToHost(const ATabId: string): Boolean;
    function IsTabFloated(const ATabId: string): Boolean;
    function FloatedCount: Integer;
    function GetFloatedPanel(const ATabId: string): THbDockPanel;

    property PageHost: THbPageViewHost read FPageHost write SetPageHost;
    property DockSite: THbDockSite read FDockSite write SetDockSite;
    property TearOutThresholdDip: Single read FTearOutThresholdDip write FTearOutThresholdDip;
    property ShowFloatFormOnTearOut: Boolean read FShowFloatFormOnTearOut write FShowFloatFormOnTearOut;
  published
    property OnTabFloated: THbTabFloatEvent read FOnTabFloated write FOnTabFloated;
    property OnTabReturned: THbTabFloatEvent read FOnTabReturned write FOnTabReturned;
  end;

implementation

{ THbWorkspacePresetManager }

constructor THbWorkspacePresetManager.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FStore := THbPresetStoreModel.Create;
end;

destructor THbWorkspacePresetManager.Destroy;
begin
  if Assigned(FDockSite) then
    FDockSite.RemoveFreeNotification(Self);
  FDockSite := nil;
  FreeAndNil(FStore);
  inherited Destroy;
end;

procedure THbWorkspacePresetManager.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FDockSite) then
    FDockSite := nil;
end;

procedure THbWorkspacePresetManager.SetDockSite(AValue: THbDockSite);
begin
  if FDockSite = AValue then Exit;
  if Assigned(FDockSite) then
    FDockSite.RemoveFreeNotification(Self);
  FDockSite := AValue;
  if Assigned(FDockSite) then
    FDockSite.FreeNotification(Self);
end;

function THbWorkspacePresetManager.GetActivePresetId: string;
begin
  Result := FStore.ActivePresetId;
end;

procedure THbWorkspacePresetManager.RegisterPreset(const APreset: THbWorkspacePreset);
begin
  FStore.RegisterPreset(APreset);
end;

function THbWorkspacePresetManager.ApplyPreset(const APresetId: string): Boolean;
var
  LPreset: THbWorkspacePreset;
  LPanel: THbDockPanel;
  LLayoutJson: string;
  LDropped: TArray<string>;
begin
  if not FStore.TryGetPreset(APresetId, LPreset) then
    Exit(False);

  LDropped := nil;
  if Assigned(FDockSite) then
  begin
    for LPanel in FDockSite.Panels do
      LPanel.Visible := LPreset.IsPanelVisible(LPanel.InstanceId);
    FDockSite.HideSinglePanelHeader := LPreset.HideSinglePanelHeader;
    LLayoutJson := FStore.ResolveEffectiveLayoutJson(APresetId);
    if Trim(LLayoutJson) <> '' then
      FDockSite.ApplyLayoutJson(LLayoutJson, LDropped);
  end;

  THbTheme.SetDensity(LPreset.DefaultDensity);
  FStore.ActivePresetId := LPreset.PresetId;
  if Assigned(FOnPresetApplied) then
    FOnPresetApplied(Self, LPreset, LDropped);
  Result := True;
end;

function THbWorkspacePresetManager.SaveUserOverride(const APresetId: string): Boolean;
var
  LTargetId, LJson: string;
begin
  LTargetId := Trim(APresetId);
  if LTargetId = '' then
    LTargetId := FStore.ActivePresetId;
  if (LTargetId = '') or (not FStore.HasPreset(LTargetId)) or (FDockSite = nil) then
    Exit(False);
  LJson := FDockSite.ExportLayoutJson;
  FStore.SetUserOverride(LTargetId, LJson);
  Result := True;
end;

function THbWorkspacePresetManager.ResetCurrentPreset: Boolean;
var
  LCurrent: string;
begin
  LCurrent := FStore.ActivePresetId;
  if (LCurrent = '') or (not FStore.HasPreset(LCurrent)) then
    Exit(False);
  FStore.ClearUserOverride(LCurrent);
  Result := ApplyPreset(LCurrent);
end;

function THbWorkspacePresetManager.ExportAllOverridesJson: string;
begin
  Result := FStore.ExportAllOverridesJson;
end;

function THbWorkspacePresetManager.ImportAllOverridesJson(const AJson: string): Boolean;
begin
  Result := FStore.ImportAllOverridesJson(AJson);
end;

{ THbPageTabFloatBridge }

constructor THbPageTabFloatBridge.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FFloatedEntries := TObjectDictionary<string, THbFloatedTabEntry>.Create([doOwnsValues]);
  FTearOutThresholdDip := 28.0;
  FShowFloatFormOnTearOut := True;
end;

destructor THbPageTabFloatBridge.Destroy;
var
  LEntry: THbFloatedTabEntry;
begin
  UnhookPageHost;
  if Assigned(FDockSite) then
    FDockSite.RemoveFreeNotification(Self);
  // Detach caller-owned content cleanly before freeing bridge tracking records.
  for LEntry in FFloatedEntries.Values do
    if Assigned(LEntry.Panel) then
      LEntry.Panel.DetachContent;
  FreeAndNil(FFloatedEntries);
  FDockSite := nil;
  inherited Destroy;
end;

procedure THbPageTabFloatBridge.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation = opRemove then
  begin
    if AComponent = FPageHost then
      FPageHost := nil
    else if AComponent = FDockSite then
      FDockSite := nil;
  end;
end;

procedure THbPageTabFloatBridge.UnhookPageHost;
begin
  if Assigned(FPageHost) then
  begin
    if Assigned(FPageHost.TabBar) then
    begin
      FPageHost.TabBar.OnTabDrag := nil;
      FPageHost.TabBar.OnTabPopOut := nil;
    end;
    FPageHost.RemoveFreeNotification(Self);
    FPageHost := nil;
  end;
end;

procedure THbPageTabFloatBridge.HookPageHost;
begin
  if Assigned(FPageHost) and Assigned(FPageHost.TabBar) then
  begin
    FPageHost.TabBar.OnTabDrag := HandleTabDrag;
    FPageHost.TabBar.OnTabPopOut := HandleTabPopOut;
  end;
end;

procedure THbPageTabFloatBridge.SetPageHost(AValue: THbPageViewHost);
begin
  if FPageHost = AValue then Exit;
  UnhookPageHost;
  FPageHost := AValue;
  if Assigned(FPageHost) then
  begin
    FPageHost.FreeNotification(Self);
    HookPageHost;
  end;
end;

procedure THbPageTabFloatBridge.SetDockSite(AValue: THbDockSite);
begin
  if FDockSite = AValue then Exit;
  if Assigned(FDockSite) then
    FDockSite.RemoveFreeNotification(Self);
  FDockSite := AValue;
  if Assigned(FDockSite) then
    FDockSite.FreeNotification(Self);
end;

procedure THbPageTabFloatBridge.EnableTabMicroActions(AShowPopOut: Boolean);
begin
  if Assigned(FPageHost) and Assigned(FPageHost.TabBar) then
  begin
    FPageHost.TabBar.ShowPopOutButton := AShowPopOut;
    FPageHost.TabBar.Invalidate;
  end;
end;

function THbPageTabFloatBridge.TearOutThresholdPx: Integer;
var
  LPPI: Integer;
begin
  LPPI := 96;
  if Assigned(FPageHost) then
    LPPI := Max(96, FPageHost.CurrentPPI);
  Result := Max(16, Round(FTearOutThresholdDip * LPPI / 96.0));
end;

function THbPageTabFloatBridge.FindTabTitle(const ATabId: string): string;
var
  LIdx: Integer;
begin
  Result := ATabId;
  if Assigned(FPageHost) and Assigned(FPageHost.TabBar) and
     FPageHost.TabBar.GetTabById(ATabId, LIdx) and (LIdx >= 0) and (LIdx < FPageHost.TabBar.Tabs.Count) then
    Result := FPageHost.TabBar.Tabs[LIdx].Title;
end;

procedure THbPageTabFloatBridge.HandleTabDrag(Sender: TObject; ATabIndex: Integer;
  APhase: THbTabDragPhase; const AScreenPt: TPoint);
begin
  if (FPageHost = nil) or (FPageHost.TabBar = nil) then Exit;
  case APhase of
    tdpPress:
    begin
      if (ATabIndex >= 0) and (ATabIndex < FPageHost.TabBar.Tabs.Count) then
        FDragActiveTabId := FPageHost.TabBar.Tabs[ATabIndex].Id
      else
        FDragActiveTabId := '';
      FDragStartPt := AScreenPt;
    end;
    tdpDrop:
    begin
      if (FDragActiveTabId <> '') and
         (Abs(AScreenPt.Y - FDragStartPt.Y) >= TearOutThresholdPx) then
        TearOutTabToFloat(FDragActiveTabId, AScreenPt, FShowFloatFormOnTearOut);
      FDragActiveTabId := '';
    end;
    tdpCancel:
      FDragActiveTabId := '';
  end;
end;

procedure THbPageTabFloatBridge.HandleTabPopOut(Sender: TObject; ATabIndex: Integer;
  const ATabId: string; const AScreenPt: TPoint);
begin
  TearOutTabToFloat(ATabId, AScreenPt, FShowFloatFormOnTearOut);
end;

function THbPageTabFloatBridge.TearOutTabToFloat(const ATabId: string;
  const AScreenPt: TPoint; AShowFloatForm: Boolean): THbDockPanel;
var
  LContent: TControl;
  LTitle: string;
  LState: THbPageViewState;
  LPanel: THbDockPanel;
  LEntry: THbFloatedTabEntry;
begin
  Result := nil;
  if (FPageHost = nil) or (FDockSite = nil) or (Trim(ATabId) = '') then
    Exit;
  if FFloatedEntries.TryGetValue(LowerCase(ATabId), LEntry) then
    Exit(LEntry.Panel);

  LContent := FPageHost.GetPageContent(ATabId);
  if LContent = nil then
    Exit;

  LTitle := FindTabTitle(ATabId);
  if not FPageHost.GetPageViewState(ATabId, LState) then
    LState := THbPageViewState.Create(ATabId, 0, '');

  // Zero-destroy handoff: detach from caller-owned PageHost, attach to caller-owned DockPanel.
  FPageHost.RemovePage(ATabId);
  LPanel := THbDockPanel.Create(Self);
  LPanel.InstanceId := 'float_tab_' + ATabId;
  LPanel.Title := LTitle;
  LPanel.AttachContent(LContent, dpoCallerOwned);
  FDockSite.DockPanel(LPanel, dpCenterTab);
  if AShowFloatForm then
  begin
    LPanel.TearOffToFloat;
    if Assigned(LPanel.FloatForm) then
      LPanel.FloatForm.SetBounds(AScreenPt.X, AScreenPt.Y,
        Max(320, LPanel.FloatForm.Width), Max(240, LPanel.FloatForm.Height));
  end;

  LEntry := THbFloatedTabEntry.Create;
  LEntry.TabId := ATabId;
  LEntry.Title := LTitle;
  LEntry.Content := LContent;
  LEntry.Panel := LPanel;
  LEntry.ViewState := LState;
  FFloatedEntries.Add(LowerCase(ATabId), LEntry);

  if Assigned(FOnTabFloated) then
    FOnTabFloated(Self, ATabId, LPanel);
  Result := LPanel;
end;

function THbPageTabFloatBridge.ReturnTabToHost(const ATabId: string): Boolean;
var
  LKey: string;
  LEntry: THbFloatedTabEntry;
  LContent: TControl;
  LPanel: THbDockPanel;
begin
  Result := False;
  if (FPageHost = nil) or (FDockSite = nil) then
    Exit;
  LKey := LowerCase(Trim(ATabId));
  if not FFloatedEntries.TryGetValue(LKey, LEntry) then
    Exit;

  LContent := LEntry.Content;
  LPanel := LEntry.Panel;
  if Assigned(LPanel) then
  begin
    if LPanel.IsFloating then
      LPanel.DockBackTo(FDockSite, dpCenterTab);
    LPanel.DetachContent;
    FDockSite.UndockPanel(LPanel);
  end;

  FPageHost.AddPage(LEntry.TabId, LEntry.Title, LContent, poCallerOwned);
  FPageHost.SetPageViewState(LEntry.TabId, LEntry.ViewState);
  FPageHost.SelectPage(LEntry.TabId);

  FFloatedEntries.Remove(LKey);
  FreeAndNil(LPanel);

  if Assigned(FOnTabReturned) then
    FOnTabReturned(Self, ATabId, LContent);
  Result := True;
end;

function THbPageTabFloatBridge.IsTabFloated(const ATabId: string): Boolean;
begin
  Result := FFloatedEntries.ContainsKey(LowerCase(Trim(ATabId)));
end;

function THbPageTabFloatBridge.FloatedCount: Integer;
begin
  Result := FFloatedEntries.Count;
end;

function THbPageTabFloatBridge.GetFloatedPanel(const ATabId: string): THbDockPanel;
var
  LEntry: THbFloatedTabEntry;
begin
  if FFloatedEntries.TryGetValue(LowerCase(Trim(ATabId)), LEntry) then
    Result := LEntry.Panel
  else
    Result := nil;
end;

end.

{ ============================================================================
  DeepBase.FMX.HB.Dock - Model-Driven Docking Layout & Panel Host for FMX

  Version: 2.0 (Delphi 13.1 on Win64 / Cross-Platform)
  Description: Upgrades the FMX dock surface to consume THbDockLayoutModel and
               IHbDockPanelContent lifecycle contracts (closing
               DEBT-20261204-DOCK-FMX-PLACEHOLDER) while preserving the
               backward-compatible THbFmxDockPanel control API.
  ============================================================================ }

unit DeepBase.FMX.HB.Dock;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.Generics.Collections,
  FMX.Types,
  FMX.Controls,
  FMX.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Dock.Model,
  DeepBase.HB.Layout.Types,
  DeepBase.FMX.HB.Theme;

type
  /// <summary>
  /// THbFmxDockPanel: Dockable panel container for FMX backed by optional
  /// IHbDockPanelContent lifecycle and deterministic subscription cleanup.
  /// </summary>
  THbFmxDockPanel = class(TControl)
  private
    FTitle: string;
    FPosition: THbDockPosition;
    FInstanceId: string;
    FContent: IHbDockPanelContent;
    FSubscriptions: IHbDockSubscriptionBag;
    FAttached: Boolean;
    FDisposed: Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure BindContent(const AContent: IHbDockPanelContent;
      ASite: TObject = nil);
    procedure NotifyBeforeReparent(ANewSurface: THbDockPosition);
    procedure NotifyAfterReparent(ANewSurface: THbDockPosition);
    function RequestClose: Boolean;
    procedure NotifyClosed;
    procedure DisposeContent;

    property InstanceId: string read FInstanceId write FInstanceId;
    property Content: IHbDockPanelContent read FContent;
    property Subscriptions: IHbDockSubscriptionBag read FSubscriptions;
  published
    property Align;
    property Title: string read FTitle write FTitle;
    property Position: THbDockPosition read FPosition write FPosition default dpCenterTab;
  end;

  /// <summary>
  /// THbFmxDockSite: Non-native model-driven FMX docking host delegating tree
  /// invariants and JSON persistence directly to THbDockLayoutModel.
  /// </summary>
  THbFmxDockSite = class(TControl)
  private
    FModel: THbDockLayoutModel;
    FPanels: TDictionary<string, THbFmxDockPanel>;
    procedure HandleModelChanged(Sender: TObject);
    procedure LayoutNode(ANode: THbDockNode; const ABounds: TRectF);
  protected
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    function DockPanel(APanel: THbFmxDockPanel;
      APosition: THbDockPosition = dpCenterTab;
      const ATargetInstanceId: string = ''; ARatio: Single = 0.35): Boolean;
    function UndockPanel(const AInstanceId: string): Boolean;
    function ClosePanel(const AInstanceId: string): Boolean;
    function ActivatePanel(const AInstanceId: string): Boolean;
    function FindPanel(const AInstanceId: string;
      out APanel: THbFmxDockPanel): Boolean;
    function PanelCount: Integer;

    procedure ApplyLayoutBounds;
    function ExportLayoutJson: string;
    function TryImportLayoutJson(const AJson: string;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      out AResult: THbDockLayoutImportResult): Boolean;

    property Model: THbDockLayoutModel read FModel;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
  end;

implementation

{ THbFmxDockPanel }

constructor THbFmxDockPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 200;
  Height := 200;
  FTitle := 'Dock Panel';
  FPosition := dpCenterTab;
  FInstanceId := '';
  FSubscriptions := THbDockSubscriptionBag.Create;
  FAttached := False;
  FDisposed := False;
end;

destructor THbFmxDockPanel.Destroy;
begin
  DisposeContent;
  FSubscriptions := nil;
  inherited Destroy;
end;

procedure THbFmxDockPanel.BindContent(const AContent: IHbDockPanelContent;
  ASite: TObject);
begin
  if Assigned(FContent) and (FContent <> AContent) then
    DisposeContent;
  FContent := AContent;
  FDisposed := False;
  FAttached := False;
  if FSubscriptions = nil then
    FSubscriptions := THbDockSubscriptionBag.Create;
  if Assigned(FContent) then
  begin
    if Trim(FInstanceId) = '' then
      FInstanceId := FContent.GetInstanceId;
    if Trim(FContent.GetTitle) <> '' then
      FTitle := FContent.GetTitle;
    if ASite <> nil then
    begin
      FContent.OnAttached(ASite, FSubscriptions);
      FAttached := True;
    end;
  end;
end;

procedure THbFmxDockPanel.NotifyBeforeReparent(ANewSurface: THbDockPosition);
begin
  if Assigned(FContent) and (not FDisposed) then
    FContent.OnBeforeReparent(ANewSurface);
end;

procedure THbFmxDockPanel.NotifyAfterReparent(ANewSurface: THbDockPosition);
begin
  FPosition := ANewSurface;
  if Assigned(FContent) and (not FDisposed) then
    FContent.OnAfterReparent(ANewSurface);
end;

function THbFmxDockPanel.RequestClose: Boolean;
begin
  Result := True;
  if Assigned(FContent) and (not FDisposed) then
    FContent.OnBeforeClose(Result);
end;

procedure THbFmxDockPanel.NotifyClosed;
begin
  if Assigned(FContent) and (not FDisposed) then
    FContent.OnClosed;
end;

procedure THbFmxDockPanel.DisposeContent;
var
  LContent: IHbDockPanelContent;
begin
  if FDisposed then
    Exit;
  FDisposed := True;
  LContent := FContent;
  FContent := nil;
  FAttached := False;
  if FSubscriptions <> nil then
    FSubscriptions.DisposeAll;
  if Assigned(LContent) then
    LContent.OnDispose;
end;

{ THbFmxDockSite }

constructor THbFmxDockSite.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 640;
  Height := 480;
  FModel := THbDockLayoutModel.Create;
  FModel.OnChanged := HandleModelChanged;
  FPanels := TDictionary<string, THbFmxDockPanel>.Create;
end;

destructor THbFmxDockSite.Destroy;
var
  LPair: TPair<string, THbFmxDockPanel>;
begin
  if FModel <> nil then
    FModel.OnChanged := nil;
  if FPanels <> nil then
  begin
    for LPair in FPanels do
      if LPair.Value <> nil then
        LPair.Value.DisposeContent;
    FreeAndNil(FPanels);
  end;
  FreeAndNil(FModel);
  inherited Destroy;
end;

procedure THbFmxDockSite.HandleModelChanged(Sender: TObject);
begin
  ApplyLayoutBounds;
end;

procedure THbFmxDockSite.Resize;
begin
  inherited Resize;
  ApplyLayoutBounds;
end;

function THbFmxDockSite.DockPanel(APanel: THbFmxDockPanel;
  APosition: THbDockPosition; const ATargetInstanceId: string;
  ARatio: Single): Boolean;
var
  LId: string;
  LAlreadyRegistered: Boolean;
begin
  if APanel = nil then
    Exit(False);
  LId := Trim(APanel.InstanceId);
  if (LId = '') and Assigned(APanel.Content) then
  begin
    LId := Trim(APanel.Content.GetInstanceId);
    APanel.InstanceId := LId;
  end;
  if LId = '' then
  begin
    LId := Format('fmx-panel-%p', [Pointer(APanel)]);
    APanel.InstanceId := LId;
  end;

  LAlreadyRegistered := FPanels.ContainsKey(LId);
  if LAlreadyRegistered then
    APanel.NotifyBeforeReparent(APosition);

  Result := FModel.Dock(LId, APosition, ATargetInstanceId, ARatio);
  if not Result then
    Exit(False);

  APanel.Parent := Self;
  APanel.Align := TAlignLayout.None;
  FPanels.AddOrSetValue(LId, APanel);
  if LAlreadyRegistered then
    APanel.NotifyAfterReparent(APosition)
  else
  begin
    APanel.Position := APosition;
    if Assigned(APanel.Content) and (not APanel.FAttached) then
    begin
      APanel.Content.OnAttached(Self, APanel.Subscriptions);
      APanel.FAttached := True;
    end;
  end;
  ApplyLayoutBounds;
end;

function THbFmxDockSite.UndockPanel(const AInstanceId: string): Boolean;
var
  LPanel: THbFmxDockPanel;
begin
  Result := FModel.Undock(AInstanceId);
  if Result and FPanels.TryGetValue(AInstanceId, LPanel) then
  begin
    LPanel.Visible := False;
    FPanels.Remove(AInstanceId);
    ApplyLayoutBounds;
  end;
end;

function THbFmxDockSite.ClosePanel(const AInstanceId: string): Boolean;
var
  LPanel: THbFmxDockPanel;
begin
  if FPanels.TryGetValue(AInstanceId, LPanel) then
  begin
    if not LPanel.RequestClose then
      Exit(False);
    LPanel.NotifyClosed;
    FModel.Close(AInstanceId);
    FPanels.Remove(AInstanceId);
    LPanel.Visible := False;
    LPanel.DisposeContent;
    ApplyLayoutBounds;
    Exit(True);
  end;
  Result := FModel.Close(AInstanceId);
  if Result then
    ApplyLayoutBounds;
end;

function THbFmxDockSite.ActivatePanel(const AInstanceId: string): Boolean;
begin
  Result := FModel.SetActiveTab(AInstanceId);
  if Result then
    ApplyLayoutBounds;
end;

function THbFmxDockSite.FindPanel(const AInstanceId: string;
  out APanel: THbFmxDockPanel): Boolean;
begin
  Result := FPanels.TryGetValue(AInstanceId, APanel);
end;

function THbFmxDockSite.PanelCount: Integer;
begin
  Result := FPanels.Count;
end;

procedure THbFmxDockSite.LayoutNode(ANode: THbDockNode; const ABounds: TRectF);
var
  LSplit: THbDockSplitNode;
  LGroup: THbDockTabGroupNode;
  LRatio: Single;
  LFirstR, LSecondR: TRectF;
  LActiveId: string;
  I: Integer;
  LId: string;
  LPanel: THbFmxDockPanel;
begin
  if ANode = nil then
    Exit;
  if ANode is THbDockSplitNode then
  begin
    LSplit := THbDockSplitNode(ANode);
    LRatio := EnsureRange(LSplit.Ratio, 0.1, 0.9);
    if LSplit.Orientation = dsoHorizontal then
    begin
      LFirstR := RectF(ABounds.Left, ABounds.Top,
        ABounds.Left + ABounds.Width * LRatio, ABounds.Bottom);
      LSecondR := RectF(LFirstR.Right, ABounds.Top,
        ABounds.Right, ABounds.Bottom);
    end
    else
    begin
      LFirstR := RectF(ABounds.Left, ABounds.Top,
        ABounds.Right, ABounds.Top + ABounds.Height * LRatio);
      LSecondR := RectF(ABounds.Left, LFirstR.Bottom,
        ABounds.Right, ABounds.Bottom);
    end;
    LayoutNode(LSplit.First, LFirstR);
    LayoutNode(LSplit.Second, LSecondR);
  end
  else if ANode is THbDockTabGroupNode then
  begin
    LGroup := THbDockTabGroupNode(ANode);
    LActiveId := LGroup.ActiveInstanceId;
    if (LActiveId = '') and (LGroup.InstanceIds.Count > 0) then
      LActiveId := LGroup.InstanceIds[0];
    for I := 0 to LGroup.InstanceIds.Count - 1 do
    begin
      LId := LGroup.InstanceIds[I];
      if FPanels.TryGetValue(LId, LPanel) and (LPanel <> nil) then
      begin
        LPanel.Visible := SameText(LId, LActiveId);
        if LPanel.Visible then
          LPanel.SetBounds(ABounds.Left, ABounds.Top,
            Max(0.0, ABounds.Width), Max(0.0, ABounds.Height));
      end;
    end;
  end;
end;

procedure THbFmxDockSite.ApplyLayoutBounds;
begin
  if (FModel = nil) or (FModel.Root = nil) then
    Exit;
  LayoutNode(FModel.Root, RectF(0.0, 0.0, Max(0.0, Width), Max(0.0, Height)));
end;

function THbFmxDockSite.ExportLayoutJson: string;
begin
  Result := FModel.ExportToJson;
end;

function THbFmxDockSite.TryImportLayoutJson(const AJson: string;
  const AMonitors: TArray<THbMonitorWorkareaInfo>;
  out AResult: THbDockLayoutImportResult): Boolean;
var
  LIds: TArray<string>;
begin
  LIds := FPanels.Keys.ToArray;
  Result := FModel.TryImportFromJson(AJson, LIds, AMonitors, AResult);
  if Result then
    ApplyLayoutBounds;
end;

end.

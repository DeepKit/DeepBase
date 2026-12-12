{ ============================================================================
  DeepBase.HB.Dock.Model - Non-Visual Docking Layout Tree & JSON Serializer

  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Non-visual Split / TabGroup / Float layout tree with invariant
               enforcement (no empty TabGroup, no single-child Split), opaque
               InstanceId tracking, hb.dock.layout.v1 JSON serialization with
               strict size/depth/node limits, placeholder retention for unknown
               instances, and THbMonitorGuardMath coordinate sanitization.
  ============================================================================ }

unit DeepBase.HB.Dock.Model;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.JSON,
  System.Generics.Collections,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Layout.Types,
  DeepBase.HB.State.Storage;

const
  HB_DOCK_LAYOUT_SCHEMA_V1 = 'hb.dock.layout.v1';
  HB_DOCK_MAX_JSON_BYTES   = 65536; // 64KB hard cap against oversized payloads
  HB_DOCK_MAX_TREE_DEPTH   = 8;     // prevents pathological deep recursion
  HB_DOCK_MAX_NODE_COUNT   = 32;

type
  THbDockNodeKind = (dnkSplit, dnkTabGroup, dnkFloat);
  THbDockSplitOrientation = (dsoHorizontal, dsoVertical);

  THbDockLayoutImportResult = record
    Success: Boolean;
    DroppedUnknownInstanceIds: TArray<string>;
    ErrorCode: string;
    ErrorMessage: string;
  end;

  THbDockNode = class
  private
    FNodeId: string;
    FParent: THbDockNode;
  protected
    procedure SetParentInternal(AParent: THbDockNode);
  public
    function Kind: THbDockNodeKind; virtual; abstract;
    function Clone: THbDockNode; virtual; abstract;
    property NodeId: string read FNodeId write FNodeId;
    property Parent: THbDockNode read FParent;
  end;

  THbDockSplitNode = class(THbDockNode)
  private
    FOrientation: THbDockSplitOrientation;
    FRatio: Single;
    FFirst: THbDockNode;
    FSecond: THbDockNode;
    procedure SetRatio(Value: Single);
    procedure SetFirst(Value: THbDockNode);
    procedure SetSecond(Value: THbDockNode);
  public
    constructor Create(AOrientation: THbDockSplitOrientation; ARatio: Single = 0.5);
    destructor Destroy; override;
    function Kind: THbDockNodeKind; override;
    function Clone: THbDockNode; override;
    function DetachChild(AChild: THbDockNode): Boolean;
    property Orientation: THbDockSplitOrientation read FOrientation write FOrientation;
    property Ratio: Single read FRatio write SetRatio;
    property First: THbDockNode read FFirst write SetFirst;
    property Second: THbDockNode read FSecond write SetSecond;
  end;

  THbDockTabGroupNode = class(THbDockNode)
  private
    FInstanceIds: TList<string>;
    FPlaceholderIds: TList<string>;
    FActiveInstanceId: string;
  public
    constructor Create;
    destructor Destroy; override;
    function Kind: THbDockNodeKind; override;
    function Clone: THbDockNode; override;
    function HasAnyContent: Boolean;
    function IndexOfInstance(const AInstanceId: string): Integer;
    property InstanceIds: TList<string> read FInstanceIds;
    property PlaceholderIds: TList<string> read FPlaceholderIds;
    property ActiveInstanceId: string read FActiveInstanceId write FActiveInstanceId;
  end;

  THbDockFloatNode = class(THbDockNode)
  private
    FInstanceIds: TList<string>;
    FPlaceholderIds: TList<string>;
    FActiveInstanceId: string;
    FPlacement: THbMonitorPlacement;
    FIsPinned: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    function Kind: THbDockNodeKind; override;
    function Clone: THbDockNode; override;
    function HasAnyContent: Boolean;
    function IndexOfInstance(const AInstanceId: string): Integer;
    property InstanceIds: TList<string> read FInstanceIds;
    property PlaceholderIds: TList<string> read FPlaceholderIds;
    property ActiveInstanceId: string read FActiveInstanceId write FActiveInstanceId;
    property Placement: THbMonitorPlacement read FPlacement write FPlacement;
    property IsPinned: Boolean read FIsPinned write FIsPinned;
  end;

  /// <summary>
  /// Non-visual docking layout tree maintaining invariants (no empty TabGroup,
  /// no single-child Split). Treats InstanceId as an opaque identifier.
  /// </summary>
  THbDockLayoutModel = class
  private
    FRoot: THbDockNode;
    FFloatNodes: TObjectList<THbDockFloatNode>;
    FNextNodeSeq: Int64;
    FOnChanged: TNotifyEvent;
    function NextNodeId(const APrefix: string): string;
    procedure NotifyChanged;
    function FindGroupInNode(ANode: THbDockNode; const AInstanceId: string): THbDockTabGroupNode;
    function FindFirstGroupInNode(ANode: THbDockNode): THbDockTabGroupNode;
    function FindNodeByIdInNode(ANode: THbDockNode; const ANodeId: string): THbDockNode;
    function ComputeNodeDepthAndCount(ANode: THbDockNode; ACurDepth: Integer;
      out AMaxDepth, ANodeCount: Integer): Boolean;
    function RemoveInstanceInternal(const AInstanceId: string; ARemovePlaceholders: Boolean): Boolean;
    procedure NormalizeTree;
    function NormalizeNode(ANode: THbDockNode): THbDockNode;
    function ValidateNode(ANode: THbDockNode; ACurDepth: Integer;
      ASeenIds: TDictionary<string, Boolean>; var ANodeCount: Integer;
      out AErrorReason: string): Boolean;
    function ExportNodeToJson(ANode: THbDockNode): TJSONObject;
    function ImportNodeFromJson(AObj: TJSONObject; ACurDepth: Integer;
      var ANodeCount: Integer; AKnownSet: TDictionary<string, Boolean>;
      ASeenLiveSet: TDictionary<string, Boolean>;
      ADroppedList: TList<string>; out AErrorCode, AErrorMsg: string): THbDockNode;
  public
    constructor Create;
    destructor Destroy; override;

    procedure Clear;
    function Dock(const AInstanceId: string; ATargetPosition: THbDockPosition;
      const ATargetInstanceId: string = ''; ARatio: Single = 0.35): Boolean;
    function Undock(const AInstanceId: string): Boolean;
    function MoveToTab(const AInstanceId, ATargetGroupOrInstanceId: string;
      AInsertIndex: Integer = -1): Boolean;
    function Float(const AInstanceId: string; const APlacement: THbMonitorPlacement): Boolean;
    /// <summary>原地更新悬浮实例的位置；实例不在悬浮节点里时返回 False。</summary>
    function SetFloatPlacement(const AInstanceId: string;
      const APlacement: THbMonitorPlacement): Boolean;
    function Close(const AInstanceId: string): Boolean;
    function ReorderTab(const AGroupNodeId, AInstanceId: string; ANewIndex: Integer): Boolean;
    function SetActiveTab(const AInstanceId: string): Boolean;
    function SetSplitRatio(const ASplitNodeId: string; ARatio: Single): Boolean;
    function FindGroupByInstance(const AInstanceId: string; out AGroup: THbDockTabGroupNode): Boolean;
    function FindFloatByInstance(const AInstanceId: string; out AFloat: THbDockFloatNode): Boolean;
    /// <summary>树里最靠前的标签组（空树返回 nil）："并入中央标签组"的落点。</summary>
    function FindFirstGroup: THbDockTabGroupNode;
    function ContainsInstance(const AInstanceId: string): Boolean;
    function GetSplitDepthForInstance(const AInstanceId: string): Integer;
    function ValidateTree(out AErrorReason: string): Boolean;

    function ExportToJson: string;
    function TryImportFromJson(const AJson: string;
      const AKnownInstanceIds: TArray<string>;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      out AResult: THbDockLayoutImportResult): Boolean;
    /// <summary>
    /// 读取布局 JSON 里出现过的实例号（树的阅读顺序、悬浮节点在后，去重），不校验也不改模型：
    /// 应用层恢复布局时先用它把面板建出来，再导入布局。载荷无效时返回空数组。
    /// </summary>
    class function InstanceIdsInJson(const AJson: string): TArray<string>; static;
    /// <summary>
    /// 所有停靠实例按树的阅读顺序并回首个标签组，分屏随之清零；悬浮节点不动。
    /// “重置布局”的模型侧入口。
    /// </summary>
    function CollapseToSingleGroup: Boolean;

    function SaveToStateManager(AManager: THbDisplayStateManager;
      const AContext: THbLayoutContextKey): Boolean;
    function LoadFromStateManager(AManager: THbDisplayStateManager;
      const AContext: THbLayoutContextKey;
      const AKnownInstanceIds: TArray<string>;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      out AResult: THbDockLayoutImportResult): Boolean;

    property Root: THbDockNode read FRoot;
    property FloatNodes: TObjectList<THbDockFloatNode> read FFloatNodes;
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;
  end;

implementation

function IsFiniteSingle(Value: Double): Boolean;
begin
  Result := (not IsNan(Value)) and (not IsInfinite(Value));
end;

{ THbDockNode }

procedure THbDockNode.SetParentInternal(AParent: THbDockNode);
begin
  FParent := AParent;
end;

{ THbDockSplitNode }

constructor THbDockSplitNode.Create(AOrientation: THbDockSplitOrientation; ARatio: Single);
begin
  inherited Create;
  FOrientation := AOrientation;
  SetRatio(ARatio);
  FFirst := nil;
  FSecond := nil;
end;

destructor THbDockSplitNode.Destroy;
begin
  FreeAndNil(FFirst);
  FreeAndNil(FSecond);
  inherited Destroy;
end;

function THbDockSplitNode.Kind: THbDockNodeKind;
begin
  Result := dnkSplit;
end;

procedure THbDockSplitNode.SetRatio(Value: Single);
begin
  if not IsFiniteSingle(Value) then
    FRatio := 0.5
  else
    FRatio := EnsureRange(Value, 0.05, 0.95);
end;

procedure THbDockSplitNode.SetFirst(Value: THbDockNode);
begin
  if FFirst = Value then
    Exit;
  FreeAndNil(FFirst);
  FFirst := Value;
  if FFirst <> nil then
    FFirst.SetParentInternal(Self);
end;

procedure THbDockSplitNode.SetSecond(Value: THbDockNode);
begin
  if FSecond = Value then
    Exit;
  FreeAndNil(FSecond);
  FSecond := Value;
  if FSecond <> nil then
    FSecond.SetParentInternal(Self);
end;

function THbDockSplitNode.DetachChild(AChild: THbDockNode): Boolean;
begin
  Result := False;
  if AChild = nil then
    Exit;
  if FFirst = AChild then
  begin
    FFirst.SetParentInternal(nil);
    FFirst := nil;
    Result := True;
  end
  else if FSecond = AChild then
  begin
    FSecond.SetParentInternal(nil);
    FSecond := nil;
    Result := True;
  end;
end;

function THbDockSplitNode.Clone: THbDockNode;
var
  Res: THbDockSplitNode;
begin
  Res := THbDockSplitNode.Create(FOrientation, FRatio);
  Res.NodeId := FNodeId;
  if FFirst <> nil then
    Res.First := FFirst.Clone;
  if FSecond <> nil then
    Res.Second := FSecond.Clone;
  Result := Res;
end;

{ THbDockTabGroupNode }

constructor THbDockTabGroupNode.Create;
begin
  inherited Create;
  FInstanceIds := TList<string>.Create;
  FPlaceholderIds := TList<string>.Create;
  FActiveInstanceId := '';
end;

destructor THbDockTabGroupNode.Destroy;
begin
  FPlaceholderIds.Free;
  FInstanceIds.Free;
  inherited Destroy;
end;

function THbDockTabGroupNode.Kind: THbDockNodeKind;
begin
  Result := dnkTabGroup;
end;

function THbDockTabGroupNode.HasAnyContent: Boolean;
begin
  Result := (FInstanceIds.Count > 0) or (FPlaceholderIds.Count > 0);
end;

function THbDockTabGroupNode.IndexOfInstance(const AInstanceId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FInstanceIds.Count - 1 do
    if FInstanceIds[I] = AInstanceId then
      Exit(I);
  Result := -1;
end;

function THbDockTabGroupNode.Clone: THbDockNode;
var
  Res: THbDockTabGroupNode;
  S: string;
begin
  Res := THbDockTabGroupNode.Create;
  Res.NodeId := FNodeId;
  Res.ActiveInstanceId := FActiveInstanceId;
  for S in FInstanceIds do
    Res.InstanceIds.Add(S);
  for S in FPlaceholderIds do
    Res.PlaceholderIds.Add(S);
  Result := Res;
end;

{ THbDockFloatNode }

constructor THbDockFloatNode.Create;
begin
  inherited Create;
  FInstanceIds := TList<string>.Create;
  FPlaceholderIds := TList<string>.Create;
  FActiveInstanceId := '';
  FPlacement := THbMonitorPlacement.DefaultPlacement;
  FIsPinned := False;
end;

destructor THbDockFloatNode.Destroy;
begin
  FPlaceholderIds.Free;
  FInstanceIds.Free;
  inherited Destroy;
end;

function THbDockFloatNode.Kind: THbDockNodeKind;
begin
  Result := dnkFloat;
end;

function THbDockFloatNode.HasAnyContent: Boolean;
begin
  Result := (FInstanceIds.Count > 0) or (FPlaceholderIds.Count > 0);
end;

function THbDockFloatNode.IndexOfInstance(const AInstanceId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FInstanceIds.Count - 1 do
    if FInstanceIds[I] = AInstanceId then
      Exit(I);
  Result := -1;
end;

function THbDockFloatNode.Clone: THbDockNode;
var
  Res: THbDockFloatNode;
  S: string;
begin
  Res := THbDockFloatNode.Create;
  Res.NodeId := FNodeId;
  Res.ActiveInstanceId := FActiveInstanceId;
  Res.Placement := FPlacement;
  Res.IsPinned := FIsPinned;
  for S in FInstanceIds do
    Res.InstanceIds.Add(S);
  for S in FPlaceholderIds do
    Res.PlaceholderIds.Add(S);
  Result := Res;
end;

{ THbDockLayoutModel }

constructor THbDockLayoutModel.Create;
begin
  inherited Create;
  FRoot := nil;
  FFloatNodes := TObjectList<THbDockFloatNode>.Create(True);
  FNextNodeSeq := 0;
end;

destructor THbDockLayoutModel.Destroy;
begin
  FFloatNodes.Free;
  FreeAndNil(FRoot);
  inherited Destroy;
end;

function THbDockLayoutModel.NextNodeId(const APrefix: string): string;
begin
  Inc(FNextNodeSeq);
  Result := Format('%s_%d', [APrefix, FNextNodeSeq]);
end;

procedure THbDockLayoutModel.NotifyChanged;
begin
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

procedure THbDockLayoutModel.Clear;
begin
  FreeAndNil(FRoot);
  FFloatNodes.Clear;
  NotifyChanged;
end;

function THbDockLayoutModel.FindGroupInNode(ANode: THbDockNode;
  const AInstanceId: string): THbDockTabGroupNode;
var
  Split: THbDockSplitNode;
  Grp: THbDockTabGroupNode;
begin
  Result := nil;
  if ANode = nil then
    Exit;
  if ANode is THbDockTabGroupNode then
  begin
    Grp := THbDockTabGroupNode(ANode);
    if Grp.IndexOfInstance(AInstanceId) >= 0 then
      Result := Grp;
  end
  else if ANode is THbDockSplitNode then
  begin
    Split := THbDockSplitNode(ANode);
    Result := FindGroupInNode(Split.First, AInstanceId);
    if Result = nil then
      Result := FindGroupInNode(Split.Second, AInstanceId);
  end;
end;

function THbDockLayoutModel.FindFirstGroupInNode(ANode: THbDockNode): THbDockTabGroupNode;
var
  Split: THbDockSplitNode;
begin
  Result := nil;
  if ANode = nil then
    Exit;
  if ANode is THbDockTabGroupNode then
    Exit(THbDockTabGroupNode(ANode));
  if ANode is THbDockSplitNode then
  begin
    Split := THbDockSplitNode(ANode);
    Result := FindFirstGroupInNode(Split.First);
    if Result = nil then
      Result := FindFirstGroupInNode(Split.Second);
  end;
end;

function THbDockLayoutModel.FindNodeByIdInNode(ANode: THbDockNode;
  const ANodeId: string): THbDockNode;
var
  Split: THbDockSplitNode;
begin
  Result := nil;
  if (ANode = nil) or (ANodeId = '') then
    Exit;
  if SameText(ANode.NodeId, ANodeId) then
    Exit(ANode);
  if ANode is THbDockSplitNode then
  begin
    Split := THbDockSplitNode(ANode);
    Result := FindNodeByIdInNode(Split.First, ANodeId);
    if Result = nil then
      Result := FindNodeByIdInNode(Split.Second, ANodeId);
  end;
end;

function THbDockLayoutModel.ComputeNodeDepthAndCount(ANode: THbDockNode;
  ACurDepth: Integer; out AMaxDepth, ANodeCount: Integer): Boolean;
var
  Split: THbDockSplitNode;
  D1, C1, D2, C2: Integer;
begin
  AMaxDepth := 0;
  ANodeCount := 0;
  if ANode = nil then
    Exit(True);

  AMaxDepth := ACurDepth;
  ANodeCount := 1;
  if ANode is THbDockSplitNode then
  begin
    Split := THbDockSplitNode(ANode);
    ComputeNodeDepthAndCount(Split.First, ACurDepth + 1, D1, C1);
    ComputeNodeDepthAndCount(Split.Second, ACurDepth + 1, D2, C2);
    AMaxDepth := Max(AMaxDepth, Max(D1, D2));
    ANodeCount := ANodeCount + C1 + C2;
  end;
  Result := True;
end;

function THbDockLayoutModel.NormalizeNode(ANode: THbDockNode): THbDockNode;
var
  Split: THbDockSplitNode;
  Grp: THbDockTabGroupNode;
  NewFirst, NewSecond, Survivor: THbDockNode;
begin
  if ANode = nil then
    Exit(nil);

  if ANode is THbDockTabGroupNode then
  begin
    Grp := THbDockTabGroupNode(ANode);
    if not Grp.HasAnyContent then
    begin
      Grp.Free;
      Exit(nil);
    end;
    if (Grp.InstanceIds.Count > 0) and (Grp.IndexOfInstance(Grp.ActiveInstanceId) < 0) then
      Grp.ActiveInstanceId := Grp.InstanceIds[0]
    else if Grp.InstanceIds.Count = 0 then
      Grp.ActiveInstanceId := '';
    Exit(Grp);
  end;

  if ANode is THbDockSplitNode then
  begin
    Split := THbDockSplitNode(ANode);
    NewFirst := NormalizeNode(Split.First);
    if NewFirst <> Split.First then
    begin
      // Old First was freed or replaced; prevent double free when reassigning.
      if Split.First <> nil then
      begin
        Split.DetachChild(Split.First);
      end;
      Split.First := NewFirst;
    end;

    NewSecond := NormalizeNode(Split.Second);
    if NewSecond <> Split.Second then
    begin
      if Split.Second <> nil then
      begin
        Split.DetachChild(Split.Second);
      end;
      Split.Second := NewSecond;
    end;

    if (Split.First = nil) and (Split.Second = nil) then
    begin
      Split.Free;
      Exit(nil);
    end;
    if (Split.First <> nil) and (Split.Second = nil) then
    begin
      Survivor := Split.First;
      Split.DetachChild(Survivor);
      Split.Free;
      Exit(Survivor);
    end;
    if (Split.First = nil) and (Split.Second <> nil) then
    begin
      Survivor := Split.Second;
      Split.DetachChild(Survivor);
      Split.Free;
      Exit(Survivor);
    end;
    Exit(Split);
  end;

  Result := ANode;
end;

procedure THbDockLayoutModel.NormalizeTree;
var
  I: Integer;
  Flt: THbDockFloatNode;
  NormalizedRoot: THbDockNode;
begin
  if FRoot <> nil then
  begin
    NormalizedRoot := NormalizeNode(FRoot);
    if NormalizedRoot <> FRoot then
      FRoot := NormalizedRoot;
    if FRoot <> nil then
      FRoot.SetParentInternal(nil);
  end;

  for I := FFloatNodes.Count - 1 downto 0 do
  begin
    Flt := FFloatNodes[I];
    if not Flt.HasAnyContent then
      FFloatNodes.Delete(I)
    else
    begin
      if (Flt.InstanceIds.Count > 0) and (Flt.IndexOfInstance(Flt.ActiveInstanceId) < 0) then
        Flt.ActiveInstanceId := Flt.InstanceIds[0]
      else if Flt.InstanceIds.Count = 0 then
        Flt.ActiveInstanceId := '';
    end;
  end;
end;

function THbDockLayoutModel.RemoveInstanceInternal(const AInstanceId: string;
  ARemovePlaceholders: Boolean): Boolean;
var
  Grp: THbDockTabGroupNode;
  I, Idx: Integer;
  Flt: THbDockFloatNode;
begin
  Result := False;
  if Trim(AInstanceId) = '' then
    Exit;

  Grp := FindGroupInNode(FRoot, AInstanceId);
  if Grp <> nil then
  begin
    Idx := Grp.IndexOfInstance(AInstanceId);
    if Idx >= 0 then
    begin
      Grp.InstanceIds.Delete(Idx);
      Result := True;
    end;
  end;

  for I := 0 to FFloatNodes.Count - 1 do
  begin
    Flt := FFloatNodes[I];
    Idx := Flt.IndexOfInstance(AInstanceId);
    if Idx >= 0 then
    begin
      Flt.InstanceIds.Delete(Idx);
      Result := True;
    end;
    if ARemovePlaceholders then
    begin
      Idx := Flt.PlaceholderIds.IndexOf(AInstanceId);
      if Idx >= 0 then
      begin
        Flt.PlaceholderIds.Delete(Idx);
        Result := True;
      end;
    end;
  end;

  if ARemovePlaceholders and (FRoot <> nil) then
  begin
    // Remove matching placeholders across tree groups
    var Stack := TList<THbDockNode>.Create;
    try
      Stack.Add(FRoot);
      while Stack.Count > 0 do
      begin
        var Cur := Stack[Stack.Count - 1];
        Stack.Delete(Stack.Count - 1);
        if Cur is THbDockTabGroupNode then
        begin
          Idx := THbDockTabGroupNode(Cur).PlaceholderIds.IndexOf(AInstanceId);
          if Idx >= 0 then
          begin
            THbDockTabGroupNode(Cur).PlaceholderIds.Delete(Idx);
            Result := True;
          end;
        end
        else if Cur is THbDockSplitNode then
        begin
          if THbDockSplitNode(Cur).First <> nil then
            Stack.Add(THbDockSplitNode(Cur).First);
          if THbDockSplitNode(Cur).Second <> nil then
            Stack.Add(THbDockSplitNode(Cur).Second);
        end;
      end;
    finally
      Stack.Free;
    end;
  end;

  if Result then
    NormalizeTree;
end;

function THbDockLayoutModel.Dock(const AInstanceId: string; ATargetPosition: THbDockPosition;
  const ATargetInstanceId: string; ARatio: Single): Boolean;
var
  TargetGroup: THbDockTabGroupNode;
  TargetNode, NewGroup, NewSplit, ParentNode: THbDockNode;
  ParentSplit: THbDockSplitNode;
  Orient: THbDockSplitOrientation;
  EffRatio: Single;
  MaxD, TotalC: Integer;
begin
  if Trim(AInstanceId) = '' then
    Exit(False);

  if ATargetPosition = dpFloatWindow then
    Exit(Float(AInstanceId, THbMonitorPlacement.DefaultPlacement));

  RemoveInstanceInternal(AInstanceId, True);

  if FRoot = nil then
  begin
    TargetGroup := THbDockTabGroupNode.Create;
    TargetGroup.NodeId := NextNodeId('tab');
    TargetGroup.InstanceIds.Add(AInstanceId);
    TargetGroup.ActiveInstanceId := AInstanceId;
    FRoot := TargetGroup;
    NotifyChanged;
    Exit(True);
  end;

  if ATargetPosition = dpCenterTab then
  begin
    TargetGroup := nil;
    if ATargetInstanceId <> '' then
      TargetGroup := FindGroupInNode(FRoot, ATargetInstanceId);
    if TargetGroup = nil then
      TargetGroup := FindFirstGroupInNode(FRoot);
    if TargetGroup = nil then
      Exit(False);
    TargetGroup.InstanceIds.Add(AInstanceId);
    TargetGroup.ActiveInstanceId := AInstanceId;
    NotifyChanged;
    Exit(True);
  end;

  // Edge split dock (dpLeft, dpRight, dpTop, dpBottom)
  TargetNode := nil;
  if ATargetInstanceId <> '' then
    TargetNode := FindGroupInNode(FRoot, ATargetInstanceId);
  if TargetNode = nil then
    TargetNode := FRoot;

  ComputeNodeDepthAndCount(FRoot, 1, MaxD, TotalC);
  if TotalC + 2 > HB_DOCK_MAX_NODE_COUNT then
    Exit(False);

  NewGroup := THbDockTabGroupNode.Create;
  NewGroup.NodeId := NextNodeId('tab');
  THbDockTabGroupNode(NewGroup).InstanceIds.Add(AInstanceId);
  THbDockTabGroupNode(NewGroup).ActiveInstanceId := AInstanceId;

  if ATargetPosition in [dpLeft, dpRight] then
    Orient := dsoVertical
  else
    Orient := dsoHorizontal;

  EffRatio := EnsureRange(ARatio, 0.05, 0.95);
  ParentNode := TargetNode.Parent;

  if ATargetPosition in [dpLeft, dpTop] then
    NewSplit := THbDockSplitNode.Create(Orient, EffRatio)
  else
    NewSplit := THbDockSplitNode.Create(Orient, 1.0 - EffRatio);
  NewSplit.NodeId := NextNodeId('split');

  if ParentNode = nil then
  begin
    FRoot := NewSplit;
  end
  else if ParentNode is THbDockSplitNode then
  begin
    ParentSplit := THbDockSplitNode(ParentNode);
    if ParentSplit.First = TargetNode then
    begin
      ParentSplit.DetachChild(TargetNode);
      ParentSplit.First := NewSplit;
    end
    else
    begin
      ParentSplit.DetachChild(TargetNode);
      ParentSplit.Second := NewSplit;
    end;
  end;

  if ATargetPosition in [dpLeft, dpTop] then
  begin
    THbDockSplitNode(NewSplit).First := NewGroup;
    THbDockSplitNode(NewSplit).Second := TargetNode;
  end
  else
  begin
    THbDockSplitNode(NewSplit).First := TargetNode;
    THbDockSplitNode(NewSplit).Second := NewGroup;
  end;

  ComputeNodeDepthAndCount(FRoot, 1, MaxD, TotalC);
  if MaxD > HB_DOCK_MAX_TREE_DEPTH then
  begin
    // Roll back oversized split beyond depth cap.
    Undock(AInstanceId);
    Exit(False);
  end;

  NotifyChanged;
  Result := True;
end;

function THbDockLayoutModel.Undock(const AInstanceId: string): Boolean;
begin
  Result := RemoveInstanceInternal(AInstanceId, False);
  if Result then
    NotifyChanged;
end;

function THbDockLayoutModel.MoveToTab(const AInstanceId, ATargetGroupOrInstanceId: string;
  AInsertIndex: Integer): Boolean;
var
  TargetGroup: THbDockTabGroupNode;
  TargetNode: THbDockNode;
  Idx: Integer;
begin
  if (Trim(AInstanceId) = '') or (Trim(ATargetGroupOrInstanceId) = '') then
    Exit(False);

  TargetNode := FindNodeByIdInNode(FRoot, ATargetGroupOrInstanceId);
  if TargetNode is THbDockTabGroupNode then
    TargetGroup := THbDockTabGroupNode(TargetNode)
  else
    TargetGroup := FindGroupInNode(FRoot, ATargetGroupOrInstanceId);

  if TargetGroup = nil then
    Exit(False);

  if TargetGroup.IndexOfInstance(AInstanceId) >= 0 then
    Exit(ReorderTab(TargetGroup.NodeId, AInstanceId, AInsertIndex));

  RemoveInstanceInternal(AInstanceId, True);
  // Re-acquire in case normalization collapsed an ancestor split (group pointer itself survives).
  if (AInsertIndex >= 0) and (AInsertIndex <= TargetGroup.InstanceIds.Count) then
    Idx := AInsertIndex
  else
    Idx := TargetGroup.InstanceIds.Count;
  TargetGroup.InstanceIds.Insert(Idx, AInstanceId);
  TargetGroup.ActiveInstanceId := AInstanceId;
  NotifyChanged;
  Result := True;
end;

function THbDockLayoutModel.Float(const AInstanceId: string;
  const APlacement: THbMonitorPlacement): Boolean;
var
  Flt: THbDockFloatNode;
begin
  if Trim(AInstanceId) = '' then
    Exit(False);

  RemoveInstanceInternal(AInstanceId, True);
  Flt := THbDockFloatNode.Create;
  Flt.NodeId := NextNodeId('float');
  Flt.InstanceIds.Add(AInstanceId);
  Flt.ActiveInstanceId := AInstanceId;
  Flt.Placement := APlacement;
  FFloatNodes.Add(Flt);
  NotifyChanged;
  Result := True;
end;

function THbDockLayoutModel.SetFloatPlacement(const AInstanceId: string;
  const APlacement: THbMonitorPlacement): Boolean;
var
  Flt: THbDockFloatNode;
begin
  Result := FindFloatByInstance(AInstanceId, Flt);
  if not Result then
    Exit;
  Flt.Placement := APlacement;
  NotifyChanged;
end;

function THbDockLayoutModel.Close(const AInstanceId: string): Boolean;
begin
  Result := RemoveInstanceInternal(AInstanceId, True);
  if Result then
    NotifyChanged;
end;

function THbDockLayoutModel.ReorderTab(const AGroupNodeId, AInstanceId: string;
  ANewIndex: Integer): Boolean;
var
  Node: THbDockNode;
  Grp: THbDockTabGroupNode;
  OldIdx, ClampedIdx: Integer;
begin
  Grp := nil;
  if AGroupNodeId <> '' then
  begin
    Node := FindNodeByIdInNode(FRoot, AGroupNodeId);
    if Node is THbDockTabGroupNode then
      Grp := THbDockTabGroupNode(Node);
  end;
  if Grp = nil then
    Grp := FindGroupInNode(FRoot, AInstanceId);
  if Grp = nil then
    Exit(False);

  OldIdx := Grp.IndexOfInstance(AInstanceId);
  if OldIdx < 0 then
    Exit(False);

  ClampedIdx := EnsureRange(ANewIndex, 0, Grp.InstanceIds.Count - 1);
  if ClampedIdx <> OldIdx then
  begin
    Grp.InstanceIds.Delete(OldIdx);
    Grp.InstanceIds.Insert(ClampedIdx, AInstanceId);
    NotifyChanged;
  end;
  Result := True;
end;

function THbDockLayoutModel.SetActiveTab(const AInstanceId: string): Boolean;
var
  Grp: THbDockTabGroupNode;
  Flt: THbDockFloatNode;
begin
  if FindGroupByInstance(AInstanceId, Grp) then
  begin
    Grp.ActiveInstanceId := AInstanceId;
    NotifyChanged;
    Exit(True);
  end;
  if FindFloatByInstance(AInstanceId, Flt) then
  begin
    Flt.ActiveInstanceId := AInstanceId;
    NotifyChanged;
    Exit(True);
  end;
  Result := False;
end;

function THbDockLayoutModel.SetSplitRatio(const ASplitNodeId: string; ARatio: Single): Boolean;
var
  Node: THbDockNode;
begin
  Node := FindNodeByIdInNode(FRoot, ASplitNodeId);
  if not (Node is THbDockSplitNode) then
    Exit(False);
  THbDockSplitNode(Node).Ratio := ARatio;
  NotifyChanged;
  Result := True;
end;

function THbDockLayoutModel.FindGroupByInstance(const AInstanceId: string;
  out AGroup: THbDockTabGroupNode): Boolean;
begin
  AGroup := FindGroupInNode(FRoot, AInstanceId);
  Result := AGroup <> nil;
end;

function THbDockLayoutModel.FindFloatByInstance(const AInstanceId: string;
  out AFloat: THbDockFloatNode): Boolean;
var
  I: Integer;
begin
  for I := 0 to FFloatNodes.Count - 1 do
  begin
    if FFloatNodes[I].IndexOfInstance(AInstanceId) >= 0 then
    begin
      AFloat := FFloatNodes[I];
      Exit(True);
    end;
  end;
  AFloat := nil;
  Result := False;
end;

function THbDockLayoutModel.FindFirstGroup: THbDockTabGroupNode;
begin
  Result := FindFirstGroupInNode(FRoot);
end;

function THbDockLayoutModel.ContainsInstance(const AInstanceId: string): Boolean;
var
  Grp: THbDockTabGroupNode;
  Flt: THbDockFloatNode;
begin
  Result := FindGroupByInstance(AInstanceId, Grp) or FindFloatByInstance(AInstanceId, Flt);
end;

function THbDockLayoutModel.GetSplitDepthForInstance(const AInstanceId: string): Integer;
var
  Grp: THbDockTabGroupNode;
  Cur: THbDockNode;
begin
  Result := 0;
  if not FindGroupByInstance(AInstanceId, Grp) then
    Exit;
  Cur := Grp.Parent;
  while Cur <> nil do
  begin
    if Cur is THbDockSplitNode then
      Inc(Result);
    Cur := Cur.Parent;
  end;
end;

function THbDockLayoutModel.ValidateNode(ANode: THbDockNode; ACurDepth: Integer;
  ASeenIds: TDictionary<string, Boolean>; var ANodeCount: Integer;
  out AErrorReason: string): Boolean;
var
  Split: THbDockSplitNode;
  Grp: THbDockTabGroupNode;
  S: string;
begin
  if ANode = nil then
    Exit(True);

  if ACurDepth > HB_DOCK_MAX_TREE_DEPTH then
  begin
    AErrorReason := 'MAX_DEPTH_EXCEEDED';
    Exit(False);
  end;
  Inc(ANodeCount);
  if ANodeCount > HB_DOCK_MAX_NODE_COUNT then
  begin
    AErrorReason := 'MAX_NODES_EXCEEDED';
    Exit(False);
  end;

  if ANode is THbDockSplitNode then
  begin
    Split := THbDockSplitNode(ANode);
    if (Split.First = nil) or (Split.Second = nil) then
    begin
      AErrorReason := 'SINGLE_CHILD_SPLIT';
      Exit(False);
    end;
    if (Split.Ratio < 0.05) or (Split.Ratio > 0.95) then
    begin
      AErrorReason := 'INVALID_SPLIT_RATIO';
      Exit(False);
    end;
    if not ValidateNode(Split.First, ACurDepth + 1, ASeenIds, ANodeCount, AErrorReason) then
      Exit(False);
    if not ValidateNode(Split.Second, ACurDepth + 1, ASeenIds, ANodeCount, AErrorReason) then
      Exit(False);
    Exit(True);
  end;

  if ANode is THbDockTabGroupNode then
  begin
    Grp := THbDockTabGroupNode(ANode);
    if not Grp.HasAnyContent then
    begin
      AErrorReason := 'EMPTY_TAB_GROUP';
      Exit(False);
    end;
    for S in Grp.InstanceIds do
    begin
      if ASeenIds.ContainsKey(S) then
      begin
        AErrorReason := 'DUPLICATE_INSTANCE_ID';
        Exit(False);
      end;
      ASeenIds.Add(S, True);
    end;
    Exit(True);
  end;

  Result := True;
end;

function THbDockLayoutModel.ValidateTree(out AErrorReason: string): Boolean;
var
  Seen: TDictionary<string, Boolean>;
  NodeCount, I: Integer;
  Flt: THbDockFloatNode;
  S: string;
begin
  AErrorReason := '';
  Seen := TDictionary<string, Boolean>.Create;
  try
    NodeCount := 0;
    if not ValidateNode(FRoot, 1, Seen, NodeCount, AErrorReason) then
      Exit(False);

    for I := 0 to FFloatNodes.Count - 1 do
    begin
      Inc(NodeCount);
      if NodeCount > HB_DOCK_MAX_NODE_COUNT then
      begin
        AErrorReason := 'MAX_NODES_EXCEEDED';
        Exit(False);
      end;
      Flt := FFloatNodes[I];
      if not Flt.HasAnyContent then
      begin
        AErrorReason := 'EMPTY_FLOAT_NODE';
        Exit(False);
      end;
      for S in Flt.InstanceIds do
      begin
        if Seen.ContainsKey(S) then
        begin
          AErrorReason := 'DUPLICATE_INSTANCE_ID';
          Exit(False);
        end;
        Seen.Add(S, True);
      end;
    end;

    Result := True;
  finally
    Seen.Free;
  end;
end;

function THbDockLayoutModel.ExportNodeToJson(ANode: THbDockNode): TJSONObject;
var
  Split: THbDockSplitNode;
  Grp: THbDockTabGroupNode;
  Arr, PhArr: TJSONArray;
  S: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('node_id', ANode.NodeId);
  if ANode is THbDockSplitNode then
  begin
    Split := THbDockSplitNode(ANode);
    Result.AddPair('kind', 'split');
    if Split.Orientation = dsoVertical then
      Result.AddPair('orientation', 'vertical')
    else
      Result.AddPair('orientation', 'horizontal');
    Result.AddPair('ratio', TJSONNumber.Create(Split.Ratio));
    if Split.First <> nil then
      Result.AddPair('first', ExportNodeToJson(Split.First));
    if Split.Second <> nil then
      Result.AddPair('second', ExportNodeToJson(Split.Second));
  end
  else if ANode is THbDockTabGroupNode then
  begin
    Grp := THbDockTabGroupNode(ANode);
    Result.AddPair('kind', 'tab_group');
    Result.AddPair('active_instance_id', Grp.ActiveInstanceId);
    Arr := TJSONArray.Create;
    for S in Grp.InstanceIds do
      Arr.Add(S);
    Result.AddPair('instance_ids', Arr);
    if Grp.PlaceholderIds.Count > 0 then
    begin
      PhArr := TJSONArray.Create;
      for S in Grp.PlaceholderIds do
        PhArr.Add(S);
      Result.AddPair('placeholders', PhArr);
    end;
  end;
end;

function THbDockLayoutModel.ExportToJson: string;
var
  RootObj, FltObj, PlaceObj: TJSONObject;
  FloatsArr, Arr, PhArr: TJSONArray;
  I: Integer;
  Flt: THbDockFloatNode;
  S: string;
begin
  RootObj := TJSONObject.Create;
  try
    RootObj.AddPair('schema', HB_DOCK_LAYOUT_SCHEMA_V1);
    if FRoot <> nil then
      RootObj.AddPair('root', ExportNodeToJson(FRoot))
    else
      RootObj.AddPair('root', TJSONNull.Create);

    FloatsArr := TJSONArray.Create;
    for I := 0 to FFloatNodes.Count - 1 do
    begin
      Flt := FFloatNodes[I];
      FltObj := TJSONObject.Create;
      FltObj.AddPair('node_id', Flt.NodeId);
      FltObj.AddPair('active_instance_id', Flt.ActiveInstanceId);
      FltObj.AddPair('pinned', TJSONBool.Create(Flt.IsPinned));

      Arr := TJSONArray.Create;
      for S in Flt.InstanceIds do
        Arr.Add(S);
      FltObj.AddPair('instance_ids', Arr);

      if Flt.PlaceholderIds.Count > 0 then
      begin
        PhArr := TJSONArray.Create;
        for S in Flt.PlaceholderIds do
          PhArr.Add(S);
        FltObj.AddPair('placeholders', PhArr);
      end;

      PlaceObj := TJSONObject.Create;
      PlaceObj.AddPair('monitor_id', Flt.Placement.MonitorId);
      PlaceObj.AddPair('rel_left_dip', TJSONNumber.Create(Flt.Placement.RelLeftDip));
      PlaceObj.AddPair('rel_top_dip', TJSONNumber.Create(Flt.Placement.RelTopDip));
      PlaceObj.AddPair('width_dip', TJSONNumber.Create(Flt.Placement.WidthDip));
      PlaceObj.AddPair('height_dip', TJSONNumber.Create(Flt.Placement.HeightDip));
      PlaceObj.AddPair('saved_dpi', TJSONNumber.Create(Flt.Placement.SavedDPI));
      FltObj.AddPair('placement', PlaceObj);

      FloatsArr.AddElement(FltObj);
    end;
    RootObj.AddPair('floats', FloatsArr);
    Result := RootObj.ToJSON;
  finally
    RootObj.Free;
  end;
end;

function THbDockLayoutModel.ImportNodeFromJson(AObj: TJSONObject; ACurDepth: Integer;
  var ANodeCount: Integer; AKnownSet: TDictionary<string, Boolean>;
  ASeenLiveSet: TDictionary<string, Boolean>; ADroppedList: TList<string>;
  out AErrorCode, AErrorMsg: string): THbDockNode;
var
  KindStr, OrientStr, NodeIdStr, ActiveStr, InstId: string;
  RatioVal: Double;
  RatioJson, FirstVal, SecondVal, ArrVal, PhVal, ItemVal: TJSONValue;
  FirstNode, SecondNode: THbDockNode;
  Split: THbDockSplitNode;
  Grp: THbDockTabGroupNode;
  Orient: THbDockSplitOrientation;
begin
  Result := nil;
  AErrorCode := '';
  AErrorMsg := '';

  if ACurDepth > HB_DOCK_MAX_TREE_DEPTH then
  begin
    AErrorCode := 'MAX_DEPTH_EXCEEDED';
    AErrorMsg := Format('Dock tree depth exceeds limit %d', [HB_DOCK_MAX_TREE_DEPTH]);
    Exit;
  end;

  Inc(ANodeCount);
  if ANodeCount > HB_DOCK_MAX_NODE_COUNT then
  begin
    AErrorCode := 'MAX_NODES_EXCEEDED';
    AErrorMsg := Format('Dock node count exceeds limit %d', [HB_DOCK_MAX_NODE_COUNT]);
    Exit;
  end;

  KindStr := AObj.GetValue<string>('kind', '');
  NodeIdStr := AObj.GetValue<string>('node_id', '');

  if KindStr = 'split' then
  begin
    OrientStr := AObj.GetValue<string>('orientation', '');
    if OrientStr = 'vertical' then
      Orient := dsoVertical
    else if OrientStr = 'horizontal' then
      Orient := dsoHorizontal
    else
    begin
      AErrorCode := 'INVALID_ORIENTATION';
      AErrorMsg := 'Split orientation must be vertical or horizontal';
      Exit;
    end;

    RatioJson := AObj.GetValue('ratio');
    if not (RatioJson is TJSONNumber) then
    begin
      AErrorCode := 'INVALID_RATIO';
      AErrorMsg := 'Split ratio must be a number';
      Exit;
    end;
    RatioVal := TJSONNumber(RatioJson).AsDouble;
    if (not IsFiniteSingle(RatioVal)) or (RatioVal <= 0.0) or (RatioVal >= 1.0) then
    begin
      AErrorCode := 'INVALID_RATIO';
      AErrorMsg := 'Split ratio out of (0, 1) range';
      Exit;
    end;

    FirstVal := AObj.GetValue('first');
    SecondVal := AObj.GetValue('second');
    if not (FirstVal is TJSONObject) or not (SecondVal is TJSONObject) then
    begin
      AErrorCode := 'INVALID_SPLIT_CHILDREN';
      AErrorMsg := 'Split node must have two child objects';
      Exit;
    end;

    FirstNode := ImportNodeFromJson(TJSONObject(FirstVal), ACurDepth + 1, ANodeCount,
      AKnownSet, ASeenLiveSet, ADroppedList, AErrorCode, AErrorMsg);
    if FirstNode = nil then
      Exit;

    SecondNode := ImportNodeFromJson(TJSONObject(SecondVal), ACurDepth + 1, ANodeCount,
      AKnownSet, ASeenLiveSet, ADroppedList, AErrorCode, AErrorMsg);
    if SecondNode = nil then
    begin
      FirstNode.Free;
      Exit;
    end;

    Split := THbDockSplitNode.Create(Orient, Single(RatioVal));
    if NodeIdStr <> '' then
      Split.NodeId := NodeIdStr
    else
      Split.NodeId := NextNodeId('split');
    Split.First := FirstNode;
    Split.Second := SecondNode;
    Result := Split;
    Exit;
  end;

  if KindStr = 'tab_group' then
  begin
    ArrVal := AObj.GetValue('instance_ids');
    if not (ArrVal is TJSONArray) then
    begin
      AErrorCode := 'INVALID_INSTANCE_LIST';
      AErrorMsg := 'TabGroup instance_ids must be an array';
      Exit;
    end;

    Grp := THbDockTabGroupNode.Create;
    try
      if NodeIdStr <> '' then
        Grp.NodeId := NodeIdStr
      else
        Grp.NodeId := NextNodeId('tab');

      for ItemVal in TJSONArray(ArrVal) do
      begin
        if not (ItemVal is TJSONString) then
        begin
          AErrorCode := 'INVALID_INSTANCE_ID';
          AErrorMsg := 'instance_ids elements must be strings';
          Exit;
        end;
        InstId := Trim(TJSONString(ItemVal).Value);
        if InstId = '' then
          Continue;

        if AKnownSet.ContainsKey(InstId) then
        begin
          if ASeenLiveSet.ContainsKey(InstId) then
          begin
            AErrorCode := 'DUPLICATE_INSTANCE_ID';
            AErrorMsg := 'Duplicate InstanceId in layout: ' + InstId;
            Exit;
          end;
          ASeenLiveSet.Add(InstId, True);
          Grp.InstanceIds.Add(InstId);
        end
        else
        begin
          if not ADroppedList.Contains(InstId) then
            ADroppedList.Add(InstId);
          if Grp.PlaceholderIds.IndexOf(InstId) < 0 then
            Grp.PlaceholderIds.Add(InstId);
        end;
      end;

      // Also carry over prior placeholders if re-importing a previously degraded layout.
      PhVal := AObj.GetValue('placeholders');
      if PhVal is TJSONArray then
      begin
        for ItemVal in TJSONArray(PhVal) do
        begin
          if ItemVal is TJSONString then
          begin
            InstId := Trim(TJSONString(ItemVal).Value);
            if InstId <> '' then
            begin
              if AKnownSet.ContainsKey(InstId) and (not ASeenLiveSet.ContainsKey(InstId)) then
              begin
                ASeenLiveSet.Add(InstId, True);
                Grp.InstanceIds.Add(InstId);
              end
              else if Grp.PlaceholderIds.IndexOf(InstId) < 0 then
                Grp.PlaceholderIds.Add(InstId);
            end;
          end;
        end;
      end;

      if not Grp.HasAnyContent then
      begin
        AErrorCode := 'EMPTY_TAB_GROUP';
        AErrorMsg := 'TabGroup cannot be completely empty';
        Exit;
      end;

      ActiveStr := AObj.GetValue<string>('active_instance_id', '');
      if (Grp.InstanceIds.Count > 0) and (Grp.IndexOfInstance(ActiveStr) >= 0) then
        Grp.ActiveInstanceId := ActiveStr
      else if Grp.InstanceIds.Count > 0 then
        Grp.ActiveInstanceId := Grp.InstanceIds[0]
      else
        Grp.ActiveInstanceId := '';

      Result := Grp;
      Grp := nil;
    finally
      Grp.Free;
    end;
    Exit;
  end;

  AErrorCode := 'UNKNOWN_NODE_KIND';
  AErrorMsg := 'Unknown node kind: ' + KindStr;
end;

function THbDockLayoutModel.TryImportFromJson(const AJson: string;
  const AKnownInstanceIds: TArray<string>;
  const AMonitors: TArray<THbMonitorWorkareaInfo>;
  out AResult: THbDockLayoutImportResult): Boolean;
var
  JsonVal, RootNodeVal, FloatsVal, FltItemVal, ArrVal, PhVal, ItemVal, PlaceVal: TJSONValue;
  RootObj, FltObj, PlaceObj: TJSONObject;
  SchemaStr, InstId, ActiveStr: string;
  KnownSet, SeenLiveSet: TDictionary<string, Boolean>;
  DroppedList: TList<string>;
  NewRoot: THbDockNode;
  NewFloats: TObjectList<THbDockFloatNode>;
  Flt: THbDockFloatNode;
  NodeCount: Integer;
  S: string;
  Place: THbMonitorPlacement;
  ResolvedRect: TRect;
  TargetMonIdx: Integer;
begin
  AResult := Default(THbDockLayoutImportResult);

  if Trim(AJson) = '' then
  begin
    AResult.ErrorCode := 'EMPTY_JSON';
    AResult.ErrorMessage := 'Dock layout JSON is empty';
    Exit(False);
  end;

  if TEncoding.UTF8.GetByteCount(AJson) > HB_DOCK_MAX_JSON_BYTES then
  begin
    AResult.ErrorCode := 'PAYLOAD_TOO_LARGE';
    AResult.ErrorMessage := Format('Dock layout JSON exceeds %d bytes', [HB_DOCK_MAX_JSON_BYTES]);
    Exit(False);
  end;

  try
    JsonVal := TJSONObject.ParseJSONValue(AJson, False, True);
  except
    on E: Exception do
    begin
      AResult.ErrorCode := 'INVALID_JSON';
      AResult.ErrorMessage := E.Message;
      Exit(False);
    end;
  end;

  if not (JsonVal is TJSONObject) then
  begin
    JsonVal.Free;
    AResult.ErrorCode := 'INVALID_JSON';
    AResult.ErrorMessage := 'Root JSON value must be an object';
    Exit(False);
  end;

  RootObj := TJSONObject(JsonVal);
  KnownSet := TDictionary<string, Boolean>.Create;
  SeenLiveSet := TDictionary<string, Boolean>.Create;
  DroppedList := TList<string>.Create;
  NewFloats := TObjectList<THbDockFloatNode>.Create(True);
  NewRoot := nil;
  try
    for S in AKnownInstanceIds do
      if Trim(S) <> '' then
        KnownSet.AddOrSetValue(Trim(S), True);

    SchemaStr := RootObj.GetValue<string>('schema', '');
    if SchemaStr <> HB_DOCK_LAYOUT_SCHEMA_V1 then
    begin
      AResult.ErrorCode := 'UNSUPPORTED_SCHEMA';
      AResult.ErrorMessage := 'Expected schema ' + HB_DOCK_LAYOUT_SCHEMA_V1;
      Exit(False);
    end;

    NodeCount := 0;
    RootNodeVal := RootObj.GetValue('root');
    if (RootNodeVal <> nil) and not (RootNodeVal is TJSONNull) then
    begin
      if not (RootNodeVal is TJSONObject) then
      begin
        AResult.ErrorCode := 'INVALID_ROOT';
        AResult.ErrorMessage := 'root must be an object or null';
        Exit(False);
      end;
      NewRoot := ImportNodeFromJson(TJSONObject(RootNodeVal), 1, NodeCount,
        KnownSet, SeenLiveSet, DroppedList, AResult.ErrorCode, AResult.ErrorMessage);
      if NewRoot = nil then
        Exit(False);
    end;

    FloatsVal := RootObj.GetValue('floats');
    if FloatsVal <> nil then
    begin
      if not (FloatsVal is TJSONArray) then
      begin
        AResult.ErrorCode := 'INVALID_FLOATS';
        AResult.ErrorMessage := 'floats must be an array';
        Exit(False);
      end;
      for FltItemVal in TJSONArray(FloatsVal) do
      begin
        if not (FltItemVal is TJSONObject) then
        begin
          AResult.ErrorCode := 'INVALID_FLOAT_NODE';
          AResult.ErrorMessage := 'float entry must be an object';
          Exit(False);
        end;
        Inc(NodeCount);
        if NodeCount > HB_DOCK_MAX_NODE_COUNT then
        begin
          AResult.ErrorCode := 'MAX_NODES_EXCEEDED';
          AResult.ErrorMessage := Format('Dock node count exceeds limit %d', [HB_DOCK_MAX_NODE_COUNT]);
          Exit(False);
        end;

        FltObj := TJSONObject(FltItemVal);
        ArrVal := FltObj.GetValue('instance_ids');
        if not (ArrVal is TJSONArray) then
        begin
          AResult.ErrorCode := 'INVALID_INSTANCE_LIST';
          AResult.ErrorMessage := 'Float instance_ids must be an array';
          Exit(False);
        end;

        Flt := THbDockFloatNode.Create;
        NewFloats.Add(Flt);
        Flt.NodeId := FltObj.GetValue<string>('node_id', NextNodeId('float'));
        Flt.IsPinned := FltObj.GetValue<Boolean>('pinned', False);

        for ItemVal in TJSONArray(ArrVal) do
        begin
          if not (ItemVal is TJSONString) then
          begin
            AResult.ErrorCode := 'INVALID_INSTANCE_ID';
            AResult.ErrorMessage := 'float instance_ids must contain strings';
            Exit(False);
          end;
          InstId := Trim(TJSONString(ItemVal).Value);
          if InstId = '' then
            Continue;
          if KnownSet.ContainsKey(InstId) then
          begin
            if SeenLiveSet.ContainsKey(InstId) then
            begin
              AResult.ErrorCode := 'DUPLICATE_INSTANCE_ID';
              AResult.ErrorMessage := 'Duplicate InstanceId in layout: ' + InstId;
              Exit(False);
            end;
            SeenLiveSet.Add(InstId, True);
            Flt.InstanceIds.Add(InstId);
          end
          else
          begin
            if not DroppedList.Contains(InstId) then
              DroppedList.Add(InstId);
            if Flt.PlaceholderIds.IndexOf(InstId) < 0 then
              Flt.PlaceholderIds.Add(InstId);
          end;
        end;

        PhVal := FltObj.GetValue('placeholders');
        if PhVal is TJSONArray then
        begin
          for ItemVal in TJSONArray(PhVal) do
            if ItemVal is TJSONString then
            begin
              InstId := Trim(TJSONString(ItemVal).Value);
              if InstId <> '' then
              begin
                if KnownSet.ContainsKey(InstId) and (not SeenLiveSet.ContainsKey(InstId)) then
                begin
                  SeenLiveSet.Add(InstId, True);
                  Flt.InstanceIds.Add(InstId);
                end
                else if Flt.PlaceholderIds.IndexOf(InstId) < 0 then
                  Flt.PlaceholderIds.Add(InstId);
              end;
            end;
        end;

        if not Flt.HasAnyContent then
        begin
          AResult.ErrorCode := 'EMPTY_FLOAT_NODE';
          AResult.ErrorMessage := 'Float node cannot be empty';
          Exit(False);
        end;

        ActiveStr := FltObj.GetValue<string>('active_instance_id', '');
        if (Flt.InstanceIds.Count > 0) and (Flt.IndexOfInstance(ActiveStr) >= 0) then
          Flt.ActiveInstanceId := ActiveStr
        else if Flt.InstanceIds.Count > 0 then
          Flt.ActiveInstanceId := Flt.InstanceIds[0]
        else
          Flt.ActiveInstanceId := '';

        Place := THbMonitorPlacement.DefaultPlacement;
        PlaceVal := FltObj.GetValue('placement');
        if PlaceVal is TJSONObject then
        begin
          PlaceObj := TJSONObject(PlaceVal);
          Place.MonitorId := PlaceObj.GetValue<string>('monitor_id', '');
          Place.RelLeftDip := Single(PlaceObj.GetValue<Double>('rel_left_dip', 80.0));
          Place.RelTopDip := Single(PlaceObj.GetValue<Double>('rel_top_dip', 80.0));
          Place.WidthDip := Max(80.0, Single(PlaceObj.GetValue<Double>('width_dip', 460.0)));
          Place.HeightDip := Max(60.0, Single(PlaceObj.GetValue<Double>('height_dip', 340.0)));
          Place.SavedDPI := Max(96, PlaceObj.GetValue<Integer>('saved_dpi', 96));
        end;

        if Length(AMonitors) > 0 then
        begin
          ResolvedRect := THbMonitorGuardMath.ResolveRelativePlacement(Place, AMonitors, 0.92);
          TargetMonIdx := THbMonitorGuardMath.SelectTargetMonitor(ResolvedRect, AMonitors, Place.MonitorId);
          if TargetMonIdx >= 0 then
            Place := THbMonitorGuardMath.CaptureRelativePlacement(ResolvedRect, AMonitors[TargetMonIdx]);
        end;
        Flt.Placement := Place;
      end;
    end;

    // Commit atomically only after full validation succeeds.
    FreeAndNil(FRoot);
    FRoot := NewRoot;
    NewRoot := nil;
    if FRoot <> nil then
      FRoot.SetParentInternal(nil);

    FFloatNodes.Clear;
    while NewFloats.Count > 0 do
    begin
      Flt := NewFloats.ExtractAt(0);
      FFloatNodes.Add(Flt);
    end;

    NormalizeTree;
    AResult.Success := True;
    AResult.DroppedUnknownInstanceIds := DroppedList.ToArray;
    NotifyChanged;
    Result := True;
  finally
    NewRoot.Free;
    NewFloats.Free;
    DroppedList.Free;
    SeenLiveSet.Free;
    KnownSet.Free;
    RootObj.Free;
  end;
end;

class function THbDockLayoutModel.InstanceIdsInJson(const AJson: string): TArray<string>;
var
  Root, Floats: TJSONValue;
  I: Integer;
  Ids: TList<string>;

  procedure CollectFrom(AValue: TJSONValue);
  var
    Obj: TJSONObject;
    Arr: TJSONArray;
    J: Integer;
    S: string;
  begin
    if not (AValue is TJSONObject) then
      Exit;
    Obj := TJSONObject(AValue);
    if Obj.GetValue('instance_ids') is TJSONArray then
    begin
      Arr := TJSONArray(Obj.GetValue('instance_ids'));
      for J := 0 to Arr.Count - 1 do
        if Arr.Items[J] is TJSONString then
        begin
          S := Trim(TJSONString(Arr.Items[J]).Value);
          if (S <> '') and (Ids.IndexOf(S) < 0) then
            Ids.Add(S);
        end;
    end;
    for J := 0 to Obj.Count - 1 do
      if (Obj.Pairs[J].JsonString.Value = 'first') or (Obj.Pairs[J].JsonString.Value = 'second') then
        CollectFrom(Obj.Pairs[J].JsonValue);
  end;

begin
  SetLength(Result, 0);
  Ids := TList<string>.Create;
  try
    Root := TJSONObject.ParseJSONValue(AJson);
    try
      if Root is TJSONObject then
      begin
        CollectFrom(TJSONObject(Root).GetValue('root'));
        Floats := TJSONObject(Root).GetValue('floats');
        if Floats is TJSONArray then
          for I := 0 to TJSONArray(Floats).Count - 1 do
            CollectFrom(TJSONArray(Floats).Items[I]);
      end;
    finally
      Root.Free;
    end;
    Result := Ids.ToArray;
  finally
    Ids.Free;
  end;
end;

function THbDockLayoutModel.CollapseToSingleGroup: Boolean;

  procedure Collect(ANode: THbDockNode; AIds: TList<string>);
  var
    Split: THbDockSplitNode;
  begin
    if ANode is THbDockSplitNode then
    begin
      Split := THbDockSplitNode(ANode);
      Collect(Split.First, AIds);
      Collect(Split.Second, AIds);
    end
    else if ANode is THbDockTabGroupNode then
      AIds.AddRange(THbDockTabGroupNode(ANode).InstanceIds);
  end;

var
  Grp: THbDockTabGroupNode;
  Ids: TList<string>;
  PriorActive: string;
  I: Integer;
begin
  Result := False;
  Grp := FindFirstGroupInNode(FRoot);
  if Grp = nil then
    Exit;
  Ids := TList<string>.Create;
  try
    PriorActive := Grp.ActiveInstanceId;
    Collect(FRoot, Ids);
    for I := 0 to Ids.Count - 1 do
      if Grp.IndexOfInstance(Ids[I]) < 0 then
        Result := MoveToTab(Ids[I], Grp.NodeId, -1) or Result;
    // MoveToTab 会把刚并入的实例设为活跃标签：并回后恢复首个标签组原本的活跃标签
    if Grp.IndexOfInstance(PriorActive) >= 0 then
      SetActiveTab(PriorActive);
  finally
    Ids.Free;
  end;
end;

function THbDockLayoutModel.SaveToStateManager(AManager: THbDisplayStateManager;
  const AContext: THbLayoutContextKey): Boolean;
var
  FieldName, Payload: string;
begin
  if AManager = nil then
    Exit(False);
  FieldName := 'dock_layout_json';
  AManager.RegisterField(THbStateFieldDef.Create(FieldName, ftLayoutJson, '{}'));
  Payload := ExportToJson;
  Result := AManager.SetValue(AContext.SurfaceId, AContext.ToString, FieldName, Payload);
end;

function THbDockLayoutModel.LoadFromStateManager(AManager: THbDisplayStateManager;
  const AContext: THbLayoutContextKey;
  const AKnownInstanceIds: TArray<string>;
  const AMonitors: TArray<THbMonitorWorkareaInfo>;
  out AResult: THbDockLayoutImportResult): Boolean;
var
  Payload: string;
begin
  AResult := Default(THbDockLayoutImportResult);
  if AManager = nil then
  begin
    AResult.ErrorCode := 'NO_STATE_MANAGER';
    AResult.ErrorMessage := 'StateManager is nil';
    Exit(False);
  end;
  if not AManager.GetValue(AContext.SurfaceId, AContext.ToString, 'dock_layout_json', Payload) then
  begin
    AResult.ErrorCode := 'NOT_FOUND';
    AResult.ErrorMessage := 'No saved dock layout for context';
    Exit(False);
  end;
  Result := TryImportFromJson(Payload, AKnownInstanceIds, AMonitors, AResult);
end;

end.

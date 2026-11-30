{ ============================================================================
  DeepBase.HB.VirtualTree.Types - Framework-Agnostic Virtual Tree Data Contracts

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Pure data model and event contracts for THbVirtualTree
               (reference architecture: VirtualTreeView flat-visible virtual cache).
               Supports arbitrary multi-level collapsible trees (e.g. L0 Root ->
               L1 Category -> L2 SubCategory -> L3 Group), 4-state checkboxes
               including filter exclusion, protection locks, and multi-skin
               semantic accent modes.
  ============================================================================ }

unit DeepBase.HB.VirtualTree.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Generics.Collections,
  DeepBase.HB.Core;

type
  THbTreeCheckState = (
    tcsNone,
    tcsUnchecked,
    tcsChecked,
    tcsMixed,
    tcsExcluded
  );

  THbTreeHitZone = (
    thzNowhere,
    thzExpander,
    thzCheckbox,
    thzLabel,
    thzRow
  );

  THbTreeVisualMode = (
    tvmStandard,
    tvmAssignAccent,
    tvmFilterAccent
  );

  THbTreeNodeKind = (
    tnkRoot,
    tnkCategory,
    tnkSubCategory,
    tnkGroup,
    tnkItem
  );

  THbTreeNode = class
  private
    FId: string;
    FParent: THbTreeNode;
    FChildren: TObjectList<THbTreeNode>;
    FText: string;
    FBadgeText: string;
    FBadgeTone: THbBadgeTone;
    FKind: THbTreeNodeKind;
    FCheckState: THbTreeCheckState;
    FExpanded: Boolean;
    FIsLocked: Boolean;
    FIsSuggested: Boolean;
    FExclusiveGroup: Boolean;
    FTagInt: NativeInt;
    FTagStr: string;
  public
    constructor Create(const AId, AText: string; AKind: THbTreeNodeKind = tnkItem;
      AParent: THbTreeNode = nil);
    destructor Destroy; override;

    function AddChild(const AId, AText: string; AKind: THbTreeNodeKind = tnkItem;
      const ABadge: string = ''; ABadgeTone: THbBadgeTone = btNeutral): THbTreeNode;
    procedure ClearChildren;
    function Depth: Integer;
    function HasChildren: Boolean;
    function FindById(const AId: string): THbTreeNode;

    property Id: string read FId write FId;
    property Parent: THbTreeNode read FParent;
    property Children: TObjectList<THbTreeNode> read FChildren;
    property Text: string read FText write FText;
    property BadgeText: string read FBadgeText write FBadgeText;
    property BadgeTone: THbBadgeTone read FBadgeTone write FBadgeTone;
    property Kind: THbTreeNodeKind read FKind write FKind;
    property CheckState: THbTreeCheckState read FCheckState write FCheckState;
    property Expanded: Boolean read FExpanded write FExpanded;
    property IsLocked: Boolean read FIsLocked write FIsLocked;
    property IsSuggested: Boolean read FIsSuggested write FIsSuggested;
    property ExclusiveGroup: Boolean read FExclusiveGroup write FExclusiveGroup;
    property TagInt: NativeInt read FTagInt write FTagInt;
    property TagStr: string read FTagStr write FTagStr;
  end;

  THbTreeNodeEvent = procedure(Sender: TObject; ANode: THbTreeNode) of object;
  THbTreeNodeCheckEvent = procedure(Sender: TObject; ANode: THbTreeNode;
    ANewState: THbTreeCheckState) of object;
  THbTreeNodeContextMenuEvent = procedure(Sender: TObject; ANode: THbTreeNode;
    const AScreenPos: TPoint) of object;

implementation

{ THbTreeNode }

constructor THbTreeNode.Create(const AId, AText: string; AKind: THbTreeNodeKind;
  AParent: THbTreeNode);
begin
  inherited Create;
  FId := AId;
  FText := AText;
  FKind := AKind;
  FParent := AParent;
  FChildren := TObjectList<THbTreeNode>.Create(True);
  FBadgeTone := btNeutral;
  FCheckState := tcsNone;
  FExpanded := True;
  FIsLocked := False;
  FIsSuggested := False;
  FExclusiveGroup := False;
end;

destructor THbTreeNode.Destroy;
begin
  FChildren.Free;
  inherited Destroy;
end;

function THbTreeNode.AddChild(const AId, AText: string; AKind: THbTreeNodeKind;
  const ABadge: string; ABadgeTone: THbBadgeTone): THbTreeNode;
begin
  Result := THbTreeNode.Create(AId, AText, AKind, Self);
  Result.BadgeText := ABadge;
  Result.BadgeTone := ABadgeTone;
  FChildren.Add(Result);
end;

procedure THbTreeNode.ClearChildren;
begin
  FChildren.Clear;
end;

function THbTreeNode.Depth: Integer;
var
  LP: THbTreeNode;
begin
  Result := 0;
  LP := FParent;
  while LP <> nil do
  begin
    Inc(Result);
    LP := LP.FParent;
  end;
end;

function THbTreeNode.HasChildren: Boolean;
begin
  Result := (FChildren <> nil) and (FChildren.Count > 0);
end;

function THbTreeNode.FindById(const AId: string): THbTreeNode;
var
  I: Integer;
begin
  if SameText(FId, AId) then
    Exit(Self);
  for I := 0 to FChildren.Count - 1 do
  begin
    Result := FChildren[I].FindById(AId);
    if Result <> nil then
      Exit;
  end;
  Result := nil;
end;

end.

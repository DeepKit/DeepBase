{ ============================================================================
  DeepBase.HB.Timeline.Types - Three-Layer Explicit Drill-Down Timeline Model

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure RTL state machine for WP7 THbTimelineStrip (co-designed
               with AsWish v0.3.2 & DeepRW):
               - Explicit 3-layer drill-down (tlMacro Indigo / tlShot Cyan / tlFrame Amber)
               - Single-click selects only (anti-misdrill invariant)
               - Double-click / Enter drills down; Esc returns up; LockedLayer guards
               - Breadcrumb path text & playback stepping cursor
  ============================================================================ }

unit DeepBase.HB.Timeline.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  System.Math,
  DeepBase.HB.Core;

type
  EHbTimelineException = class(Exception);

  THbTimelineLayer = (
    tlMacro, // 故事线 (Indigo)
    tlShot,  // 镜头 (Cyan/Teal)
    tlFrame  // 帧 (Amber)
  );

  THbTimelineNodeStatus = (
    tnsNormal,
    tnsActive,
    tnsAttention,
    tnsDone
  );

  THbTimelineNode = record
    Id: string;
    Title: string;
    Subtitle: string;
    Status: THbTimelineNodeStatus;
    Children: TArray<THbTimelineNode>;
    Tag: NativeInt;
    class function Create(const AId, ATitle: string;
      const ASubtitle: string = ''; AStatus: THbTimelineNodeStatus = tnsNormal;
      ATag: NativeInt = 0): THbTimelineNode; static;
    function HasChildren: Boolean;
  end;

  THbTimelineNodeSelectEvent = procedure(Sender: TObject; ALayer: THbTimelineLayer;
    AIndex: Integer; const ANode: THbTimelineNode) of object;
  THbTimelineLayerChangedEvent = procedure(Sender: TObject; AOldLayer, ANewLayer: THbTimelineLayer;
    const ABreadcrumbText: string) of object;
  THbTimelineLockedBlockedEvent = procedure(Sender: TObject; const AAttemptedAction: string;
    ACurrentLayer: THbTimelineLayer) of object;

  /// <summary>
  /// Pure RTL three-layer drill-down timeline state machine.
  /// </summary>
  THbTimelineModel = class
  private
    FRoots: TArray<THbTimelineNode>;
    FLayer: THbTimelineLayer;
    FMacroIndex: Integer;
    FShotIndex: Integer;
    FFrameIndex: Integer;
    FLockedLayer: Boolean;
    FCollapsed: Boolean;
    FIsPlaying: Boolean;
    FPlayIntervalMs: Integer;
    function GetSelectedIndex: Integer;
    procedure SetSelectedIndex(AValue: Integer);
    procedure ClampIndices;
  public
    constructor Create;

    procedure SetRoots(const ARoots: TArray<THbTimelineNode>);
    function GetCurrentNodes: TArray<THbTimelineNode>;
    function GetSelectedNode(out ANode: THbTimelineNode): Boolean;
    function SelectIndex(AIndex: Integer): Boolean;
    function CanDrillDown: Boolean;
    function CanDrillUp: Boolean;
    function TryDrillDown(out ABlockedByLock: Boolean): Boolean;
    function TryDrillUp(out ABlockedByLock: Boolean): Boolean;
    function TrySwitchLayer(ATargetLayer: THbTimelineLayer; out ABlockedByLock: Boolean): Boolean;
    function StepNext: Boolean;
    function StepPrev: Boolean;
    function BreadcrumbText: string;
    class function LayerCaption(ALayer: THbTimelineLayer): string; static;
    class function LayerAccentColor(ALayer: THbTimelineLayer; AIsDark: Boolean): TAlphaColor; static;

    property Roots: TArray<THbTimelineNode> read FRoots;
    property Layer: THbTimelineLayer read FLayer;
    property SelectedIndex: Integer read GetSelectedIndex write SetSelectedIndex;
    property MacroIndex: Integer read FMacroIndex;
    property ShotIndex: Integer read FShotIndex;
    property FrameIndex: Integer read FFrameIndex;
    property LockedLayer: Boolean read FLockedLayer write FLockedLayer;
    property Collapsed: Boolean read FCollapsed write FCollapsed;
    property IsPlaying: Boolean read FIsPlaying write FIsPlaying;
    property PlayIntervalMs: Integer read FPlayIntervalMs write FPlayIntervalMs;
  end;

implementation

{ THbTimelineNode }

class function THbTimelineNode.Create(const AId, ATitle, ASubtitle: string;
  AStatus: THbTimelineNodeStatus; ATag: NativeInt): THbTimelineNode;
begin
  Result := Default(THbTimelineNode);
  Result.Id := Trim(AId);
  Result.Title := ATitle;
  Result.Subtitle := ASubtitle;
  Result.Status := AStatus;
  Result.Tag := ATag;
end;

function THbTimelineNode.HasChildren: Boolean;
begin
  Result := Length(Children) > 0;
end;

{ THbTimelineModel }

constructor THbTimelineModel.Create;
begin
  inherited Create;
  FLayer := tlMacro;
  FMacroIndex := -1;
  FShotIndex := -1;
  FFrameIndex := -1;
  FLockedLayer := False;
  FCollapsed := False;
  FIsPlaying := False;
  FPlayIntervalMs := 900;
end;

procedure THbTimelineModel.SetRoots(const ARoots: TArray<THbTimelineNode>);
begin
  FRoots := Copy(ARoots);
  FLayer := tlMacro;
  if Length(FRoots) > 0 then FMacroIndex := 0 else FMacroIndex := -1;
  FShotIndex := -1;
  FFrameIndex := -1;
  FIsPlaying := False;
end;

procedure THbTimelineModel.ClampIndices;
var
  LShots, LFrames: TArray<THbTimelineNode>;
begin
  if Length(FRoots) = 0 then
  begin
    FMacroIndex := -1; FShotIndex := -1; FFrameIndex := -1; FLayer := tlMacro;
    Exit;
  end;
  FMacroIndex := EnsureRange(FMacroIndex, 0, High(FRoots));
  LShots := FRoots[FMacroIndex].Children;
  if Length(LShots) = 0 then
  begin
    FShotIndex := -1; FFrameIndex := -1;
    if FLayer > tlMacro then FLayer := tlMacro;
    Exit;
  end;
  if FShotIndex >= 0 then
    FShotIndex := EnsureRange(FShotIndex, 0, High(LShots));
  if FShotIndex >= 0 then
  begin
    LFrames := LShots[FShotIndex].Children;
    if Length(LFrames) = 0 then
    begin
      FFrameIndex := -1;
      if FLayer = tlFrame then FLayer := tlShot;
    end
    else if FFrameIndex >= 0 then
      FFrameIndex := EnsureRange(FFrameIndex, 0, High(LFrames));
  end;
end;

function THbTimelineModel.GetCurrentNodes: TArray<THbTimelineNode>;
begin
  Result := nil;
  if Length(FRoots) = 0 then Exit;
  case FLayer of
    tlMacro:
      Result := FRoots;
    tlShot:
      if (FMacroIndex >= 0) and (FMacroIndex < Length(FRoots)) then
        Result := FRoots[FMacroIndex].Children;
    tlFrame:
      if (FMacroIndex >= 0) and (FMacroIndex < Length(FRoots)) and
         (FShotIndex >= 0) and (FShotIndex < Length(FRoots[FMacroIndex].Children)) then
        Result := FRoots[FMacroIndex].Children[FShotIndex].Children;
  end;
end;

function THbTimelineModel.GetSelectedIndex: Integer;
begin
  case FLayer of
    tlMacro: Result := FMacroIndex;
    tlShot: Result := FShotIndex;
    tlFrame: Result := FFrameIndex;
    else Result := -1;
  end;
end;

procedure THbTimelineModel.SetSelectedIndex(AValue: Integer);
begin
  SelectIndex(AValue);
end;

function THbTimelineModel.GetSelectedNode(out ANode: THbTimelineNode): Boolean;
var
  LNodes: TArray<THbTimelineNode>;
  LIdx: Integer;
begin
  ANode := Default(THbTimelineNode);
  LNodes := GetCurrentNodes;
  LIdx := GetSelectedIndex;
  if (LIdx < 0) or (LIdx >= Length(LNodes)) then
    Exit(False);
  ANode := LNodes[LIdx];
  Result := True;
end;

function THbTimelineModel.SelectIndex(AIndex: Integer): Boolean;
var
  LNodes: TArray<THbTimelineNode>;
begin
  // Anti-misdrill invariant: selection NEVER changes FLayer.
  LNodes := GetCurrentNodes;
  if (AIndex < 0) or (AIndex >= Length(LNodes)) then
    Exit(False);
  case FLayer of
    tlMacro: FMacroIndex := AIndex;
    tlShot: FShotIndex := AIndex;
    tlFrame: FFrameIndex := AIndex;
  end;
  Result := True;
end;

function THbTimelineModel.CanDrillDown: Boolean;
var
  LNode: THbTimelineNode;
begin
  Result := (FLayer < tlFrame) and GetSelectedNode(LNode) and LNode.HasChildren;
end;

function THbTimelineModel.CanDrillUp: Boolean;
begin
  Result := FLayer > tlMacro;
end;

function THbTimelineModel.TryDrillDown(out ABlockedByLock: Boolean): Boolean;
var
  LNode: THbTimelineNode;
begin
  ABlockedByLock := False;
  if FLockedLayer then
  begin
    ABlockedByLock := True;
    Exit(False);
  end;
  if not CanDrillDown then
    Exit(False);
  if not GetSelectedNode(LNode) then
    Exit(False);
  if FLayer = tlMacro then
  begin
    FLayer := tlShot;
    FShotIndex := 0;
    FFrameIndex := -1;
  end
  else if FLayer = tlShot then
  begin
    FLayer := tlFrame;
    FFrameIndex := 0;
  end;
  ClampIndices;
  Result := True;
end;

function THbTimelineModel.TryDrillUp(out ABlockedByLock: Boolean): Boolean;
begin
  ABlockedByLock := False;
  if FLockedLayer then
  begin
    ABlockedByLock := True;
    Exit(False);
  end;
  if not CanDrillUp then
    Exit(False);
  if FLayer = tlFrame then
    FLayer := tlShot
  else if FLayer = tlShot then
    FLayer := tlMacro;
  ClampIndices;
  Result := True;
end;

function THbTimelineModel.TrySwitchLayer(ATargetLayer: THbTimelineLayer;
  out ABlockedByLock: Boolean): Boolean;
begin
  ABlockedByLock := False;
  if ATargetLayer = FLayer then
    Exit(True);
  if FLockedLayer then
  begin
    ABlockedByLock := True;
    Exit(False);
  end;
  if Length(FRoots) = 0 then
    Exit(False);
  case ATargetLayer of
    tlMacro:
    begin
      FLayer := tlMacro;
      ClampIndices;
      Exit(True);
    end;
    tlShot:
    begin
      if (FMacroIndex < 0) then FMacroIndex := 0;
      if Length(FRoots[FMacroIndex].Children) = 0 then Exit(False);
      FLayer := tlShot;
      if FShotIndex < 0 then FShotIndex := 0;
      ClampIndices;
      Exit(True);
    end;
    tlFrame:
    begin
      if (FMacroIndex < 0) then FMacroIndex := 0;
      if Length(FRoots[FMacroIndex].Children) = 0 then Exit(False);
      if FShotIndex < 0 then FShotIndex := 0;
      if Length(FRoots[FMacroIndex].Children[FShotIndex].Children) = 0 then Exit(False);
      FLayer := tlFrame;
      if FFrameIndex < 0 then FFrameIndex := 0;
      ClampIndices;
      Exit(True);
    end;
  end;
  Result := False;
end;

function THbTimelineModel.StepNext: Boolean;
var
  LNodes: TArray<THbTimelineNode>;
  LIdx: Integer;
begin
  LNodes := GetCurrentNodes;
  if Length(LNodes) = 0 then Exit(False);
  LIdx := GetSelectedIndex;
  if (LIdx < 0) or (LIdx >= High(LNodes)) then
    LIdx := 0
  else
    Inc(LIdx);
  Result := SelectIndex(LIdx);
end;

function THbTimelineModel.StepPrev: Boolean;
var
  LNodes: TArray<THbTimelineNode>;
  LIdx: Integer;
begin
  LNodes := GetCurrentNodes;
  if Length(LNodes) = 0 then Exit(False);
  LIdx := GetSelectedIndex;
  if LIdx <= 0 then
    LIdx := High(LNodes)
  else
    Dec(LIdx);
  Result := SelectIndex(LIdx);
end;

function THbTimelineModel.BreadcrumbText: string;
begin
  Result := LayerCaption(FLayer);
  if (FMacroIndex >= 0) and (FMacroIndex < Length(FRoots)) then
  begin
    Result := FRoots[FMacroIndex].Title;
    if (FLayer >= tlShot) and (FShotIndex >= 0) and
       (FShotIndex < Length(FRoots[FMacroIndex].Children)) then
    begin
      Result := Result + ' / ' + FRoots[FMacroIndex].Children[FShotIndex].Title;
      if (FLayer = tlFrame) and (FFrameIndex >= 0) and
         (FFrameIndex < Length(FRoots[FMacroIndex].Children[FShotIndex].Children)) then
        Result := Result + ' / ' + FRoots[FMacroIndex].Children[FShotIndex].Children[FFrameIndex].Title;
    end;
  end;
end;

class function THbTimelineModel.LayerCaption(ALayer: THbTimelineLayer): string;
begin
  case ALayer of
    tlMacro: Result := '故事线';
    tlShot:  Result := '镜头';
    tlFrame: Result := '帧';
    else     Result := '';
  end;
end;

class function THbTimelineModel.LayerAccentColor(ALayer: THbTimelineLayer;
  AIsDark: Boolean): TAlphaColor;
begin
  case ALayer of
    tlMacro:
      if AIsDark then Result := $FF818CF8 else Result := $FF4F46E5; // Indigo
    tlShot:
      if AIsDark then Result := $FF22D3EE else Result := $FF0891B2; // Cyan/Teal
    tlFrame:
      if AIsDark then Result := $FFFBBF24 else Result := $FFD97706; // Amber
    else
      Result := $FF4F46E5;
  end;
end;

end.

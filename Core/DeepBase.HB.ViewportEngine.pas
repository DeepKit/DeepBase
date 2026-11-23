unit DeepBase.HB.ViewportEngine;

interface

uses
  System.SysUtils,
  System.Math,
  System.Generics.Collections;

type
  THbViewportItem = record
    Id: string;
    Height: Integer;
  end;

  THbViewportEngine = class
  private
    FItems: TList<THbViewportItem>;
    FIdToIndex: TDictionary<string, Integer>;
    FPrefixTops: TArray<Integer>;
    FDirtyFrom: Integer;
    FUpdateDepth: Integer;
    FGeneration: Int64;
    procedure EnsurePrefixSums;
  public
    constructor Create;
    destructor Destroy; override;

    procedure BeginUpdate;
    procedure EndUpdate;
    procedure Clear;

    function AddItem(const AId: string; AHeight: Integer): Integer;
    function SetItemHeight(const AId: string; ANewHeight: Integer): Boolean;
    function TryGetItemTop(const AId: string; out ATop: Integer): Boolean;
    function GetItemTop(AIndex: Integer): Integer;
    function GetItemHeight(AIndex: Integer): Integer;
    procedure GetVisibleRange(AScrollTop, AViewportHeight, ABufferCount: Integer;
      out AFirstIdx, ALastIdx: Integer);

    function ItemCount: Integer;
    function TotalHeight: Integer;
    property Generation: Int64 read FGeneration;
  end;

implementation

{ THbViewportEngine }

constructor THbViewportEngine.Create;
begin
  inherited Create;
  FItems := TList<THbViewportItem>.Create;
  FIdToIndex := TDictionary<string, Integer>.Create;
  SetLength(FPrefixTops, 1);
  FPrefixTops[0] := 0;
  FDirtyFrom := MaxInt;
  FUpdateDepth := 0;
  FGeneration := 0;
end;

destructor THbViewportEngine.Destroy;
begin
  FIdToIndex.Free;
  FItems.Free;
  inherited Destroy;
end;

procedure THbViewportEngine.EnsurePrefixSums;
var
  StartIdx, I: Integer;
begin
  if (FDirtyFrom >= FItems.Count) and (Length(FPrefixTops) = FItems.Count + 1) then
    Exit;

  SetLength(FPrefixTops, FItems.Count + 1);
  StartIdx := Max(0, Min(FDirtyFrom, FItems.Count));
  if StartIdx = 0 then
    FPrefixTops[0] := 0;

  for I := StartIdx to FItems.Count - 1 do
    FPrefixTops[I + 1] := FPrefixTops[I] + Max(1, FItems[I].Height);

  FDirtyFrom := MaxInt;
end;

procedure THbViewportEngine.BeginUpdate;
begin
  Inc(FUpdateDepth);
end;

procedure THbViewportEngine.EndUpdate;
begin
  if FUpdateDepth > 0 then
  begin
    Dec(FUpdateDepth);
    if FUpdateDepth = 0 then
      EnsurePrefixSums;
  end;
end;

procedure THbViewportEngine.Clear;
begin
  FItems.Clear;
  FIdToIndex.Clear;
  FPrefixTops := nil;
  FDirtyFrom := 0;
  Inc(FGeneration);
end;

function THbViewportEngine.AddItem(const AId: string; AHeight: Integer): Integer;
var
  Item: THbViewportItem;
  Idx: Integer;
begin
  Item.Id := AId;
  Item.Height := Max(1, AHeight);
  Idx := FItems.Add(Item);
  FIdToIndex.AddOrSetValue(AId, Idx);
  FDirtyFrom := Min(FDirtyFrom, Idx);
  Inc(FGeneration);
  if FUpdateDepth = 0 then
    EnsurePrefixSums;
  Result := Idx;
end;

function THbViewportEngine.SetItemHeight(const AId: string; ANewHeight: Integer): Boolean;
var
  Idx, NewH: Integer;
  Item: THbViewportItem;
begin
  Result := FIdToIndex.TryGetValue(AId, Idx);
  if not Result then
    Exit;

  NewH := Max(1, ANewHeight);
  Item := FItems[Idx];
  if Item.Height <> NewH then
  begin
    Item.Height := NewH;
    FItems[Idx] := Item;
    FDirtyFrom := Min(FDirtyFrom, Idx);
    Inc(FGeneration);
    if FUpdateDepth = 0 then
      EnsurePrefixSums;
  end;
end;

function THbViewportEngine.TryGetItemTop(const AId: string; out ATop: Integer): Boolean;
var
  Idx: Integer;
begin
  EnsurePrefixSums;
  if FIdToIndex.TryGetValue(AId, Idx) and (Idx >= 0) and (Idx < FItems.Count) then
  begin
    ATop := FPrefixTops[Idx];
    Result := True;
  end
  else
  begin
    ATop := 0;
    Result := False;
  end;
end;

function THbViewportEngine.GetItemTop(AIndex: Integer): Integer;
begin
  EnsurePrefixSums;
  if (AIndex >= 0) and (AIndex <= FItems.Count) then
    Result := FPrefixTops[AIndex]
  else
    Result := 0;
end;

function THbViewportEngine.GetItemHeight(AIndex: Integer): Integer;
begin
  if (AIndex >= 0) and (AIndex < FItems.Count) then
    Result := FItems[AIndex].Height
  else
    Result := 0;
end;

procedure THbViewportEngine.GetVisibleRange(AScrollTop, AViewportHeight, ABufferCount: Integer;
  out AFirstIdx, ALastIdx: Integer);
var
  ScrollY, BottomY: Integer;
  Lo, Hi, Mid: Integer;
  FirstIdx, LastIdx, Buf: Integer;
begin
  if FItems.Count = 0 then
  begin
    AFirstIdx := 0;
    ALastIdx := -1;
    Exit;
  end;

  EnsurePrefixSums;
  ScrollY := Max(0, AScrollTop);
  BottomY := ScrollY + Max(1, AViewportHeight);

  Lo := 0;
  Hi := FItems.Count - 1;
  FirstIdx := FItems.Count - 1;
  while Lo <= Hi do
  begin
    Mid := Lo + (Hi - Lo) shr 1;
    if FPrefixTops[Mid + 1] > ScrollY then
    begin
      FirstIdx := Mid;
      Hi := Mid - 1;
    end
    else
      Lo := Mid + 1;
  end;

  Lo := 0;
  Hi := FItems.Count - 1;
  LastIdx := 0;
  while Lo <= Hi do
  begin
    Mid := Lo + (Hi - Lo) shr 1;
    if FPrefixTops[Mid] < BottomY then
    begin
      LastIdx := Mid;
      Lo := Mid + 1;
    end
    else
      Hi := Mid - 1;
  end;

  Buf := Max(0, ABufferCount);
  AFirstIdx := Max(0, FirstIdx - Buf);
  ALastIdx := Min(FItems.Count - 1, LastIdx + Buf);
end;

function THbViewportEngine.ItemCount: Integer;
begin
  Result := FItems.Count;
end;

function THbViewportEngine.TotalHeight: Integer;
begin
  EnsurePrefixSums;
  if Length(FPrefixTops) > 0 then
    Result := FPrefixTops[FItems.Count]
  else
    Result := 0;
end;

end.

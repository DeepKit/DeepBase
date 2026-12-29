unit DeepBase.Graph.Algorithms;

{*******************************************************************************
  DeepBase.Graph.Algorithms - Extracted Graph Traversal, Shortest-Path,
  Topological Sort, Cycle Detection, and Connectivity Helpers.

  Belongs to: DeepBasePlatform (sibling unit of DeepBase.Graph).
  Note: Uses generic class methods instead of open generic type aliases to
  avoid Delphi 37.0 E2508 while preserving exact public types in DeepBase.Graph.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.Math;

type
  EGraphAlgException = class(Exception);
  EGraphAlgNegativeWeight = class(EGraphAlgException);

  TGraphAlgVisitor<T> = reference to procedure(const ANode: T; var AContinue: Boolean);

  TGraphAlgHeap<T> = class
  private type
    TItem = record
      Value: T;
      Priority: Double;
    end;
  private
    FItems: TList<TItem>;
    FComparer: IEqualityComparer<T>;
    procedure HeapifyUp(AIndex: Integer);
    procedure HeapifyDown(AIndex: Integer);
  public
    constructor Create(AComparer: IEqualityComparer<T>);
    destructor Destroy; override;
    procedure Enqueue(const AValue: T; APriority: Double);
    function Dequeue: T;
    function Contains(const AValue: T): Boolean;
    procedure UpdatePriority(const AValue: T; ANewPriority: Double);
    function IsEmpty: Boolean;
  end;

  TGraphAlgorithms = class
  private
    class function NeighborsOf<T>(AAdjacency: TDictionary<T, TList<T>>;
      const ANode: T): TList<T>; static;
    class function WeightOf<T>(AWeights: TDictionary<T, TDictionary<T, Double>>;
      const ASource, ATarget: T): Double; static;
  public
    class procedure BFS<T>(AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>; const AStart: T;
      AVisitor: TGraphAlgVisitor<T>); overload; static;
    class procedure BFS<T>(AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>; const AStart: T;
      AVisitor: TProc<T, Boolean>); overload; static;
    class function BFSPath<T>(AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>; const AStart, AEnd: T;
      out ANodes: TArray<T>; out ATotalWeight: Double): Boolean; static;
    class procedure DFS<T>(AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>; const AStart: T;
      AVisitor: TGraphAlgVisitor<T>); overload; static;
    class procedure DFS<T>(AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>; const AStart: T;
      AVisitor: TProc<T, Boolean>); overload; static;
    class function DFSPath<T>(AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>; const AStart, AEnd: T;
      out ANodes: TArray<T>; out ATotalWeight: Double): Boolean; static;
    class function DijkstraShortestPath<T>(ANodes: TList<T>;
      AAdjacency: TDictionary<T, TList<T>>;
      AWeights: TDictionary<T, TDictionary<T, Double>>;
      AComparer: IEqualityComparer<T>; const AStart, AEnd: T;
      out APathNodes: TArray<T>; out ATotalWeight: Double): Boolean; static;
    class procedure DijkstraAllPaths<T>(ANodes: TList<T>;
      AAdjacency: TDictionary<T, TList<T>>;
      AWeights: TDictionary<T, TDictionary<T, Double>>;
      AComparer: IEqualityComparer<T>; const AStart: T;
      AOutDist: TDictionary<T, Double>;
      AOutParent: TDictionary<T, T>); static;
    class function TryTopologicalSort<T>(ADirected: Boolean; ANodes: TList<T>;
      AAdjacency: TDictionary<T, TList<T>>; AComparer: IEqualityComparer<T>;
      out ASorted: TArray<T>): Boolean; static;
    class function FindCycle<T>(ANodes: TList<T>;
      AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>): TArray<T>; static;
    class function IsConnected<T>(ANodes: TList<T>;
      AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>): Boolean; static;
    class function ConnectedComponents<T>(ANodes: TList<T>;
      AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>): TArray<TArray<T>>; static;
    class function StronglyConnectedComponents<T>(ANodes: TList<T>;
      AAdjacency, ATransposed: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>): TArray<TArray<T>>; static;
    class function IsReachable<T>(AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>; const AFrom, ATo: T): Boolean; static;
    class function ReachableFrom<T>(AAdjacency: TDictionary<T, TList<T>>;
      AComparer: IEqualityComparer<T>; const ANode: T): TArray<T>; static;
  end;

implementation

{ TGraphAlgHeap<T> }

constructor TGraphAlgHeap<T>.Create(AComparer: IEqualityComparer<T>);
begin
  inherited Create;
  FItems := TList<TItem>.Create;
  FComparer := AComparer;
  if FComparer = nil then
    FComparer := TEqualityComparer<T>.Default;
end;

destructor TGraphAlgHeap<T>.Destroy;
begin
  FreeAndNil(FItems);
  inherited;
end;

procedure TGraphAlgHeap<T>.HeapifyUp(AIndex: Integer);
var
  LParent: Integer;
  LTemp: TItem;
begin
  while AIndex > 0 do
  begin
    LParent := (AIndex - 1) div 2;
    if FItems[AIndex].Priority < FItems[LParent].Priority then
    begin
      LTemp := FItems[AIndex];
      FItems[AIndex] := FItems[LParent];
      FItems[LParent] := LTemp;
      AIndex := LParent;
    end
    else
      Break;
  end;
end;

procedure TGraphAlgHeap<T>.HeapifyDown(AIndex: Integer);
var
  LLeft, LRight, LSmallest: Integer;
  LTemp: TItem;
begin
  while True do
  begin
    LLeft := 2 * AIndex + 1;
    LRight := 2 * AIndex + 2;
    LSmallest := AIndex;
    if (LLeft < FItems.Count) and (FItems[LLeft].Priority < FItems[LSmallest].Priority) then
      LSmallest := LLeft;
    if (LRight < FItems.Count) and (FItems[LRight].Priority < FItems[LSmallest].Priority) then
      LSmallest := LRight;
    if LSmallest <> AIndex then
    begin
      LTemp := FItems[AIndex];
      FItems[AIndex] := FItems[LSmallest];
      FItems[LSmallest] := LTemp;
      AIndex := LSmallest;
    end
    else
      Break;
  end;
end;

procedure TGraphAlgHeap<T>.Enqueue(const AValue: T; APriority: Double);
var
  LItem: TItem;
begin
  LItem.Value := AValue;
  LItem.Priority := APriority;
  FItems.Add(LItem);
  HeapifyUp(FItems.Count - 1);
end;

function TGraphAlgHeap<T>.Dequeue: T;
begin
  Result := FItems[0].Value;
  FItems[0] := FItems[FItems.Count - 1];
  FItems.Delete(FItems.Count - 1);
  if FItems.Count > 0 then
    HeapifyDown(0);
end;

function TGraphAlgHeap<T>.Contains(const AValue: T): Boolean;
begin
  for var LItem in FItems do
    if FComparer.Equals(LItem.Value, AValue) then
      Exit(True);
  Result := False;
end;

procedure TGraphAlgHeap<T>.UpdatePriority(const AValue: T; ANewPriority: Double);
var
  I: Integer;
  LItem: TItem;
begin
  for I := 0 to FItems.Count - 1 do
  begin
    if FComparer.Equals(FItems[I].Value, AValue) then
    begin
      LItem := FItems[I];
      LItem.Priority := ANewPriority;
      FItems[I] := LItem;
      HeapifyUp(I);
      HeapifyDown(I);
      Exit;
    end;
  end;
end;

function TGraphAlgHeap<T>.IsEmpty: Boolean;
begin
  Result := FItems.Count = 0;
end;

{ TGraphAlgorithms }

class function TGraphAlgorithms.NeighborsOf<T>(
  AAdjacency: TDictionary<T, TList<T>>; const ANode: T): TList<T>;
begin
  if not AAdjacency.TryGetValue(ANode, Result) then
    Result := nil;
end;

class function TGraphAlgorithms.WeightOf<T>(
  AWeights: TDictionary<T, TDictionary<T, Double>>;
  const ASource, ATarget: T): Double;
var
  LMap: TDictionary<T, Double>;
begin
  if AWeights.TryGetValue(ASource, LMap) then
  begin
    if not LMap.TryGetValue(ATarget, Result) then
      Result := 1.0;
  end
  else
    Result := 1.0;
end;

class procedure TGraphAlgorithms.BFS<T>(AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>; const AStart: T;
  AVisitor: TGraphAlgVisitor<T>);
var
  LQueue: TQueue<T>;
  LVisited: TDictionary<T, Boolean>;
  LComparer: IEqualityComparer<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
  LContinue: Boolean;
begin
  if (AAdjacency = nil) or (not AAdjacency.ContainsKey(AStart)) then
    Exit;
  LComparer := AComparer;
  if LComparer = nil then
    LComparer := TEqualityComparer<T>.Default;

  LQueue := TQueue<T>.Create;
  LVisited := TDictionary<T, Boolean>.Create(LComparer);
  try
    LQueue.Enqueue(AStart);
    LVisited.Add(AStart, True);
    while LQueue.Count > 0 do
    begin
      LCurrent := LQueue.Dequeue;
      LContinue := True;
      if Assigned(AVisitor) then
        AVisitor(LCurrent, LContinue);
      if not LContinue then
        Break;
      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
          if not LVisited.ContainsKey(LNeighbor) then
          begin
            LVisited.Add(LNeighbor, True);
            LQueue.Enqueue(LNeighbor);
          end;
    end;
  finally
    LVisited.Free;
    LQueue.Free;
  end;
end;

class procedure TGraphAlgorithms.BFS<T>(AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>; const AStart: T;
  AVisitor: TProc<T, Boolean>);
begin
  BFS<T>(AAdjacency, AComparer, AStart,
    TGraphAlgVisitor<T>(
      procedure(const ANode: T; var AContinue: Boolean)
      begin
        if Assigned(AVisitor) then
          AVisitor(ANode, AContinue);
      end));
end;

class function TGraphAlgorithms.BFSPath<T>(AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>; const AStart, AEnd: T;
  out ANodes: TArray<T>; out ATotalWeight: Double): Boolean;
var
  LQueue: TQueue<T>;
  LVisited: TDictionary<T, Boolean>;
  LParent: TDictionary<T, T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
  LPath: TList<T>;
begin
  ANodes := nil;
  ATotalWeight := 0;
  Result := False;
  if (not AAdjacency.ContainsKey(AStart)) or (not AAdjacency.ContainsKey(AEnd)) then
    Exit;

  LQueue := TQueue<T>.Create;
  LVisited := TDictionary<T, Boolean>.Create(AComparer);
  LParent := TDictionary<T, T>.Create(AComparer);
  try
    LQueue.Enqueue(AStart);
    LVisited.Add(AStart, True);
    while LQueue.Count > 0 do
    begin
      LCurrent := LQueue.Dequeue;
      if AComparer.Equals(LCurrent, AEnd) then
      begin
        LPath := TList<T>.Create;
        try
          LPath.Add(LCurrent);
          while LParent.ContainsKey(LCurrent) do
          begin
            LCurrent := LParent[LCurrent];
            LPath.Insert(0, LCurrent);
          end;
          ANodes := LPath.ToArray;
          ATotalWeight := LPath.Count - 1;
          Result := True;
        finally
          LPath.Free;
        end;
        Break;
      end;
      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
          if not LVisited.ContainsKey(LNeighbor) then
          begin
            LVisited.Add(LNeighbor, True);
            LParent.Add(LNeighbor, LCurrent);
            LQueue.Enqueue(LNeighbor);
          end;
    end;
  finally
    LParent.Free;
    LVisited.Free;
    LQueue.Free;
  end;
end;

class procedure TGraphAlgorithms.DFS<T>(AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>; const AStart: T;
  AVisitor: TGraphAlgVisitor<T>);
var
  LStack: TStack<T>;
  LVisited: TDictionary<T, Boolean>;
  LComparer: IEqualityComparer<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
  LContinue: Boolean;
begin
  if (AAdjacency = nil) or (not AAdjacency.ContainsKey(AStart)) then
    Exit;
  LComparer := AComparer;
  if LComparer = nil then
    LComparer := TEqualityComparer<T>.Default;

  LStack := TStack<T>.Create;
  LVisited := TDictionary<T, Boolean>.Create(LComparer);
  try
    LStack.Push(AStart);
    while LStack.Count > 0 do
    begin
      LCurrent := LStack.Pop;
      if LVisited.ContainsKey(LCurrent) then
        Continue;
      LVisited.Add(LCurrent, True);
      LContinue := True;
      if Assigned(AVisitor) then
        AVisitor(LCurrent, LContinue);
      if not LContinue then
        Break;
      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
          if not LVisited.ContainsKey(LNeighbor) then
            LStack.Push(LNeighbor);
    end;
  finally
    LVisited.Free;
    LStack.Free;
  end;
end;

class procedure TGraphAlgorithms.DFS<T>(AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>; const AStart: T;
  AVisitor: TProc<T, Boolean>);
begin
  DFS<T>(AAdjacency, AComparer, AStart,
    TGraphAlgVisitor<T>(
      procedure(const ANode: T; var AContinue: Boolean)
      begin
        if Assigned(AVisitor) then
          AVisitor(ANode, AContinue);
      end));
end;

class function TGraphAlgorithms.DFSPath<T>(AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>; const AStart, AEnd: T;
  out ANodes: TArray<T>; out ATotalWeight: Double): Boolean;
var
  LStack: TStack<T>;
  LVisited: TDictionary<T, Boolean>;
  LParent: TDictionary<T, T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
  LPath: TList<T>;
begin
  ANodes := nil;
  ATotalWeight := 0;
  Result := False;
  if (not AAdjacency.ContainsKey(AStart)) or (not AAdjacency.ContainsKey(AEnd)) then
    Exit;

  LStack := TStack<T>.Create;
  LVisited := TDictionary<T, Boolean>.Create(AComparer);
  LParent := TDictionary<T, T>.Create(AComparer);
  try
    LStack.Push(AStart);
    while LStack.Count > 0 do
    begin
      LCurrent := LStack.Pop;
      if LVisited.ContainsKey(LCurrent) then
        Continue;
      LVisited.Add(LCurrent, True);
      if AComparer.Equals(LCurrent, AEnd) then
      begin
        LPath := TList<T>.Create;
        try
          LPath.Add(LCurrent);
          while LParent.ContainsKey(LCurrent) do
          begin
            LCurrent := LParent[LCurrent];
            LPath.Insert(0, LCurrent);
          end;
          ANodes := LPath.ToArray;
          ATotalWeight := LPath.Count - 1;
          Result := True;
        finally
          LPath.Free;
        end;
        Break;
      end;
      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
          if not LVisited.ContainsKey(LNeighbor) then
          begin
            if not LParent.ContainsKey(LNeighbor) then
              LParent.Add(LNeighbor, LCurrent);
            LStack.Push(LNeighbor);
          end;
    end;
  finally
    LParent.Free;
    LVisited.Free;
    LStack.Free;
  end;
end;

class function TGraphAlgorithms.DijkstraShortestPath<T>(ANodes: TList<T>;
  AAdjacency: TDictionary<T, TList<T>>;
  AWeights: TDictionary<T, TDictionary<T, Double>>;
  AComparer: IEqualityComparer<T>; const AStart, AEnd: T;
  out APathNodes: TArray<T>; out ATotalWeight: Double): Boolean;
var
  LDist: TDictionary<T, Double>;
  LParent: TDictionary<T, T>;
  LPQ: TGraphAlgHeap<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
  LNewDist, LEdgeWeight: Double;
  LPath: TList<T>;
  LPair: TPair<T, TDictionary<T, Double>>;
  LWeightPair: TPair<T, Double>;
begin
  APathNodes := nil;
  ATotalWeight := 0;
  Result := False;
  if (not AAdjacency.ContainsKey(AStart)) or (not AAdjacency.ContainsKey(AEnd)) then
    Exit;

  // Reject negative edge weights - Dijkstra produces incorrect results with them
  for LPair in AWeights do
    for LWeightPair in LPair.Value do
      if LWeightPair.Value < 0 then
        raise EGraphAlgNegativeWeight.Create(
          'Dijkstra does not support negative edge weights. Use BellmanFord instead.');

  LDist := TDictionary<T, Double>.Create(AComparer);
  LParent := TDictionary<T, T>.Create(AComparer);
  LPQ := TGraphAlgHeap<T>.Create(AComparer);
  try
    for var LNode in ANodes do
      LDist.Add(LNode, MaxDouble);
    LDist[AStart] := 0;
    LPQ.Enqueue(AStart, 0);

    while not LPQ.IsEmpty do
    begin
      LCurrent := LPQ.Dequeue;
      if AComparer.Equals(LCurrent, AEnd) then
      begin
        LPath := TList<T>.Create;
        try
          LPath.Add(LCurrent);
          while LParent.ContainsKey(LCurrent) do
          begin
            LCurrent := LParent[LCurrent];
            LPath.Insert(0, LCurrent);
          end;
          APathNodes := LPath.ToArray;
          ATotalWeight := LDist[AEnd];
          Result := True;
        finally
          LPath.Free;
        end;
        Break;
      end;

      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
        begin
          LEdgeWeight := WeightOf<T>(AWeights, LCurrent, LNeighbor);
          LNewDist := LDist[LCurrent] + LEdgeWeight;
          if LNewDist < LDist[LNeighbor] then
          begin
            LDist[LNeighbor] := LNewDist;
            LParent.AddOrSetValue(LNeighbor, LCurrent);
            if LPQ.Contains(LNeighbor) then
              LPQ.UpdatePriority(LNeighbor, LNewDist)
            else
              LPQ.Enqueue(LNeighbor, LNewDist);
          end;
        end;
    end;
  finally
    LPQ.Free;
    LParent.Free;
    LDist.Free;
  end;
end;

class procedure TGraphAlgorithms.DijkstraAllPaths<T>(ANodes: TList<T>;
  AAdjacency: TDictionary<T, TList<T>>;
  AWeights: TDictionary<T, TDictionary<T, Double>>;
  AComparer: IEqualityComparer<T>; const AStart: T;
  AOutDist: TDictionary<T, Double>; AOutParent: TDictionary<T, T>);
var
  LPQ: TGraphAlgHeap<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
  LNewDist, LEdgeWeight: Double;
  LPair: TPair<T, TDictionary<T, Double>>;
  LWeightPair: TPair<T, Double>;
begin
  if not AAdjacency.ContainsKey(AStart) then
    Exit;

  // Reject negative edge weights - Dijkstra produces incorrect results with them
  for LPair in AWeights do
    for LWeightPair in LPair.Value do
      if LWeightPair.Value < 0 then
        raise EGraphAlgNegativeWeight.Create(
          'Dijkstra does not support negative edge weights. Use BellmanFord instead.');

  LPQ := TGraphAlgHeap<T>.Create(AComparer);
  try
    for var LNode in ANodes do
      AOutDist.Add(LNode, MaxDouble);
    AOutDist[AStart] := 0;
    LPQ.Enqueue(AStart, 0);

    while not LPQ.IsEmpty do
    begin
      LCurrent := LPQ.Dequeue;
      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
        begin
          LEdgeWeight := WeightOf<T>(AWeights, LCurrent, LNeighbor);
          LNewDist := AOutDist[LCurrent] + LEdgeWeight;
          if LNewDist < AOutDist[LNeighbor] then
          begin
            AOutDist[LNeighbor] := LNewDist;
            AOutParent.AddOrSetValue(LNeighbor, LCurrent);
            if LPQ.Contains(LNeighbor) then
              LPQ.UpdatePriority(LNeighbor, LNewDist)
            else
              LPQ.Enqueue(LNeighbor, LNewDist);
          end;
        end;
    end;
  finally
    LPQ.Free;
  end;
end;

class function TGraphAlgorithms.TryTopologicalSort<T>(ADirected: Boolean;
  ANodes: TList<T>; AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>; out ASorted: TArray<T>): Boolean;
var
  LInDegree: TDictionary<T, Integer>;
  LQueue: TQueue<T>;
  LResult: TList<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
  LDeg: Integer;
begin
  if not ADirected then
    raise EGraphAlgException.Create('Topological sort only works on directed graphs');

  ASorted := nil;
  LInDegree := TDictionary<T, Integer>.Create(AComparer);
  LQueue := TQueue<T>.Create;
  LResult := TList<T>.Create;
  try
    for var LNode in ANodes do
      LInDegree.Add(LNode, 0);
    for var LPair in AAdjacency do
      for LNeighbor in LPair.Value do
        LInDegree[LNeighbor] := LInDegree[LNeighbor] + 1;
    for var LNode in ANodes do
      if LInDegree[LNode] = 0 then
        LQueue.Enqueue(LNode);

    while LQueue.Count > 0 do
    begin
      LCurrent := LQueue.Dequeue;
      LResult.Add(LCurrent);
      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
        begin
          LDeg := LInDegree[LNeighbor] - 1;
          LInDegree[LNeighbor] := LDeg;
          if LDeg = 0 then
            LQueue.Enqueue(LNeighbor);
        end;
    end;

    Result := LResult.Count = ANodes.Count;
    if Result then
      ASorted := LResult.ToArray;
  finally
    LResult.Free;
    LQueue.Free;
    LInDegree.Free;
  end;
end;

class function TGraphAlgorithms.FindCycle<T>(ANodes: TList<T>;
  AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>): TArray<T>;
var
  LVisited, LRecStack: TDictionary<T, Boolean>;
  LParent: TDictionary<T, T>;
  LCycle: TList<T>;
  LFound: Boolean;
  LStack: TStack<T>;
  LCurrent, LNeighbor, LTemp: T;
  LNeighbors: TList<T>;
begin
  Result := nil;
  LVisited := TDictionary<T, Boolean>.Create(AComparer);
  LRecStack := TDictionary<T, Boolean>.Create(AComparer);
  LParent := TDictionary<T, T>.Create(AComparer);
  LCycle := TList<T>.Create;
  LStack := TStack<T>.Create;
  try
    for var LNode in ANodes do
    begin
      LVisited.AddOrSetValue(LNode, False);
      LRecStack.AddOrSetValue(LNode, False);
    end;

    LFound := False;
    for var LNode in ANodes do
    begin
      if not LVisited[LNode] then
      begin
        LStack.Clear;
        LStack.Push(LNode);
        while (LStack.Count > 0) and (not LFound) do
        begin
          LCurrent := LStack.Pop;
          if not LVisited[LCurrent] then
          begin
            LVisited[LCurrent] := True;
            LRecStack[LCurrent] := True;
            LStack.Push(LCurrent);
            LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
            if Assigned(LNeighbors) then
              for LNeighbor in LNeighbors do
              begin
                if not LVisited[LNeighbor] then
                begin
                  LParent.AddOrSetValue(LNeighbor, LCurrent);
                  LStack.Push(LNeighbor);
                end
                else if LRecStack.ContainsKey(LNeighbor) and LRecStack[LNeighbor] then
                begin
                  LCycle.Clear;
                  LTemp := LCurrent;
                  LCycle.Add(LNeighbor);
                  while not AComparer.Equals(LTemp, LNeighbor) do
                  begin
                    LCycle.Insert(0, LTemp);
                    if LParent.ContainsKey(LTemp) then
                      LTemp := LParent[LTemp]
                    else
                      Break;
                  end;
                  LCycle.Insert(0, LNeighbor);
                  LFound := True;
                  Break;
                end;
              end;
          end
          else
            LRecStack[LCurrent] := False;
        end;
        if LFound then
          Break;
      end;
    end;
    if LFound then
      Result := LCycle.ToArray;
  finally
    LStack.Free;
    LCycle.Free;
    LParent.Free;
    LRecStack.Free;
    LVisited.Free;
  end;
end;

class function TGraphAlgorithms.IsConnected<T>(ANodes: TList<T>;
  AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>): Boolean;
var
  LVisited: TDictionary<T, Boolean>;
  LQueue: TQueue<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
begin
  if ANodes.Count = 0 then
    Exit(True);
  LVisited := TDictionary<T, Boolean>.Create(AComparer);
  LQueue := TQueue<T>.Create;
  try
    LQueue.Enqueue(ANodes[0]);
    LVisited.Add(ANodes[0], True);
    while LQueue.Count > 0 do
    begin
      LCurrent := LQueue.Dequeue;
      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
          if not LVisited.ContainsKey(LNeighbor) then
          begin
            LVisited.Add(LNeighbor, True);
            LQueue.Enqueue(LNeighbor);
          end;
    end;
    Result := LVisited.Count = ANodes.Count;
  finally
    LQueue.Free;
    LVisited.Free;
  end;
end;

class function TGraphAlgorithms.ConnectedComponents<T>(ANodes: TList<T>;
  AAdjacency: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>): TArray<TArray<T>>;
var
  LVisited: TDictionary<T, Boolean>;
  LComponents: TList<TArray<T>>;
  LComponent: TList<T>;
  LQueue: TQueue<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
begin
  LVisited := TDictionary<T, Boolean>.Create(AComparer);
  LComponents := TList<TArray<T>>.Create;
  LQueue := TQueue<T>.Create;
  try
    for var LNode in ANodes do
      if not LVisited.ContainsKey(LNode) then
      begin
        LComponent := TList<T>.Create;
        try
          LQueue.Clear;
          LQueue.Enqueue(LNode);
          LVisited.Add(LNode, True);
          LComponent.Add(LNode);
          while LQueue.Count > 0 do
          begin
            LCurrent := LQueue.Dequeue;
            LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
            if Assigned(LNeighbors) then
              for LNeighbor in LNeighbors do
                if not LVisited.ContainsKey(LNeighbor) then
                begin
                  LVisited.Add(LNeighbor, True);
                  LComponent.Add(LNeighbor);
                  LQueue.Enqueue(LNeighbor);
                end;
          end;
          LComponents.Add(LComponent.ToArray);
        finally
          LComponent.Free;
        end;
      end;
    Result := LComponents.ToArray;
  finally
    LQueue.Free;
    LComponents.Free;
    LVisited.Free;
  end;
end;

class function TGraphAlgorithms.StronglyConnectedComponents<T>(ANodes: TList<T>;
  AAdjacency, ATransposed: TDictionary<T, TList<T>>;
  AComparer: IEqualityComparer<T>): TArray<TArray<T>>;
var
  LVisited, LInProcess: TDictionary<T, Boolean>;
  LFinishOrder, LDFSStack: TStack<T>;
  LComponents: TList<TArray<T>>;
  LComponent: TList<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
begin
  LVisited := TDictionary<T, Boolean>.Create(AComparer);
  LFinishOrder := TStack<T>.Create;
  LDFSStack := TStack<T>.Create;
  LInProcess := TDictionary<T, Boolean>.Create(AComparer);
  LComponents := TList<TArray<T>>.Create;
  try
    for var LNode in ANodes do
      LVisited.Add(LNode, False);

    for var LNode in ANodes do
      if not LVisited[LNode] then
      begin
        LDFSStack.Clear;
        LInProcess.Clear;
        LDFSStack.Push(LNode);
        while LDFSStack.Count > 0 do
        begin
          LCurrent := LDFSStack.Peek;
          if not LVisited[LCurrent] then
          begin
            LVisited[LCurrent] := True;
            LInProcess.AddOrSetValue(LCurrent, True);
          end;
          LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
          var LFoundUnvisited := False;
          if Assigned(LNeighbors) then
            for LNeighbor in LNeighbors do
              if not LVisited[LNeighbor] then
              begin
                LDFSStack.Push(LNeighbor);
                LFoundUnvisited := True;
                Break;
              end;
          if not LFoundUnvisited then
          begin
            LDFSStack.Pop;
            if LInProcess.ContainsKey(LCurrent) and LInProcess[LCurrent] then
            begin
              LFinishOrder.Push(LCurrent);
              LInProcess[LCurrent] := False;
            end;
          end;
        end;
      end;

    for var LNode in ANodes do
      LVisited[LNode] := False;

    while LFinishOrder.Count > 0 do
    begin
      var LNode := LFinishOrder.Pop;
      if not LVisited[LNode] then
      begin
        LComponent := TList<T>.Create;
        try
          LDFSStack.Clear;
          LDFSStack.Push(LNode);
          while LDFSStack.Count > 0 do
          begin
            LCurrent := LDFSStack.Pop;
            if not LVisited[LCurrent] then
            begin
              LVisited[LCurrent] := True;
              LComponent.Add(LCurrent);
              LNeighbors := NeighborsOf<T>(ATransposed, LCurrent);
              if Assigned(LNeighbors) then
                for LNeighbor in LNeighbors do
                  if not LVisited[LNeighbor] then
                    LDFSStack.Push(LNeighbor);
            end;
          end;
          LComponents.Add(LComponent.ToArray);
        finally
          LComponent.Free;
        end;
      end;
    end;
    Result := LComponents.ToArray;
  finally
    LInProcess.Free;
    LDFSStack.Free;
    LFinishOrder.Free;
    LComponents.Free;
    LVisited.Free;
  end;
end;

class function TGraphAlgorithms.IsReachable<T>(
  AAdjacency: TDictionary<T, TList<T>>; AComparer: IEqualityComparer<T>;
  const AFrom, ATo: T): Boolean;
var
  LVisited: TDictionary<T, Boolean>;
  LQueue: TQueue<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
begin
  Result := False;
  if (not AAdjacency.ContainsKey(AFrom)) or (not AAdjacency.ContainsKey(ATo)) then
    Exit;
  if AComparer.Equals(AFrom, ATo) then
    Exit(True);

  LVisited := TDictionary<T, Boolean>.Create(AComparer);
  LQueue := TQueue<T>.Create;
  try
    LQueue.Enqueue(AFrom);
    LVisited.Add(AFrom, True);
    while LQueue.Count > 0 do
    begin
      LCurrent := LQueue.Dequeue;
      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
        begin
          if AComparer.Equals(LNeighbor, ATo) then
            Exit(True);
          if not LVisited.ContainsKey(LNeighbor) then
          begin
            LVisited.Add(LNeighbor, True);
            LQueue.Enqueue(LNeighbor);
          end;
        end;
    end;
  finally
    LQueue.Free;
    LVisited.Free;
  end;
end;

class function TGraphAlgorithms.ReachableFrom<T>(
  AAdjacency: TDictionary<T, TList<T>>; AComparer: IEqualityComparer<T>;
  const ANode: T): TArray<T>;
var
  LReachable: TList<T>;
  LVisited: TDictionary<T, Boolean>;
  LQueue: TQueue<T>;
  LCurrent, LNeighbor: T;
  LNeighbors: TList<T>;
begin
  LReachable := TList<T>.Create;
  LVisited := TDictionary<T, Boolean>.Create(AComparer);
  LQueue := TQueue<T>.Create;
  try
    if not AAdjacency.ContainsKey(ANode) then
      Exit(nil);
    LQueue.Enqueue(ANode);
    LVisited.Add(ANode, True);
    LReachable.Add(ANode);
    while LQueue.Count > 0 do
    begin
      LCurrent := LQueue.Dequeue;
      LNeighbors := NeighborsOf<T>(AAdjacency, LCurrent);
      if Assigned(LNeighbors) then
        for LNeighbor in LNeighbors do
          if not LVisited.ContainsKey(LNeighbor) then
          begin
            LVisited.Add(LNeighbor, True);
            LReachable.Add(LNeighbor);
            LQueue.Enqueue(LNeighbor);
          end;
    end;
    Result := LReachable.ToArray;
  finally
    LQueue.Free;
    LVisited.Free;
    LReachable.Free;
  end;
end;

end.

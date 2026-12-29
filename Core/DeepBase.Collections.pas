unit DeepBase.Collections;

{*******************************************************************************
  DeepBase Extended Collections
  A comprehensive collection of advanced data structures:
  - TSortedList<T> - Sorted list with binary search
  - TCircularBuffer<T> - Fixed-size circular/ring buffer
  - TLRUCache<K,V> - Least Recently Used cache
  - TBidiDictionary<K,V> - Bidirectional dictionary
  - TMultiMap<K,V> - Dictionary with multiple values per key
  - TOrderedDictionary<K,V> - Insertion-order preserving dictionary
  - TDeque<T> - Double-ended queue
  - TCountingSet<T> - Set with element counts
  
  Author: DeepBase Team
  Created: 2025-11-29
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  System.Generics.Defaults, System.SyncObjs, System.Math,
  DeepBase.Collections.Internals;

type
  ECollectionException = DeepBase.Collections.Internals.ECollectionException;

  /// <summary>Sorted list with binary search</summary>
  TSortedList<T> = class
  private
    FItems: TList<T>;
    FComparer: IComparer<T>;
    FDuplicates: TDuplicates;
    
    function BinarySearch(const AItem: T; out AIndex: Integer): Boolean;
    function GetItem(AIndex: Integer): T;
  public
    constructor Create; overload;
    constructor Create(AComparer: IComparer<T>); overload;
    destructor Destroy; override;
    
    function Add(const AItem: T): Integer;
    procedure Delete(AIndex: Integer);
    function Remove(const AItem: T): Boolean;
    function Contains(const AItem: T): Boolean;
    function IndexOf(const AItem: T): Integer;
    procedure Clear;
    
    function First: T;
    function Last: T;
    function GetRange(AStart, ACount: Integer): TArray<T>;
    
    function ToArray: TArray<T>;
    function GetEnumerator: TEnumerator<T>;
    
    function Count: Integer;
    function IsEmpty: Boolean;
    
    property Items[AIndex: Integer]: T read GetItem; default;
    property Duplicates: TDuplicates read FDuplicates write FDuplicates;
  end;

  /// <summary>Fixed-size circular buffer</summary>
  TCircularBuffer<T> = class
  private
    FItems: array of T;
    FCapacity: Integer;
    FHead: Integer;
    FTail: Integer;
    FCount: Integer;
    FLock: TCriticalSection;
    
    function GetItem(AIndex: Integer): T;
  public
    constructor Create(ACapacity: Integer);
    destructor Destroy; override;
    
    procedure Push(const AItem: T);
    function Pop: T;
    function TryPop(out AItem: T): Boolean;
    function Peek: T;
    function TryPeek(out AItem: T): Boolean;
    
    procedure Clear;
    function ToArray: TArray<T>;
    
    function IsFull: Boolean;
    function IsEmpty: Boolean;
    
    property Items[AIndex: Integer]: T read GetItem; default;
    property Count: Integer read FCount;
    property Capacity: Integer read FCapacity;
  end;

  /// <summary>LRU cache entry</summary>
  TLRUCacheEntry<K,V> = class
    Key: K;
    Value: V;
    Prev: TLRUCacheEntry<K,V>;
    Next: TLRUCacheEntry<K,V>;
  end;

  /// <summary>Least Recently Used cache</summary>
  TLRUCache<K,V> = class
  private
    FCapacity: Integer;
    FMap: TDictionary<K, TLRUCacheEntry<K,V>>;
    FHead: TLRUCacheEntry<K,V>;  // least recently used
    FTail: TLRUCacheEntry<K,V>;  // most recently used
    FLock: TCriticalSection;
    FOnEvict: TProc<K, V>;

    procedure UnlinkNode(ANode: TLRUCacheEntry<K,V>);
    procedure AppendTail(ANode: TLRUCacheEntry<K,V>);
    procedure MoveToTail(const AKey: K);
    procedure Evict;
    function EvictOne(out AEvictedKey: K; out AEvictedValue: V): Boolean;
  public
    constructor Create(ACapacity: Integer);
    destructor Destroy; override;
    
    procedure Put(const AKey: K; const AValue: V);
    function Get(const AKey: K): V;
    function TryGet(const AKey: K; out AValue: V): Boolean;
    function Contains(const AKey: K): Boolean;
    procedure Remove(const AKey: K);
    procedure Clear;
    
    function Count: Integer;
    function IsFull: Boolean;
    function Keys: TArray<K>;
    
    property Capacity: Integer read FCapacity;
    property OnEvict: TProc<K, V> read FOnEvict write FOnEvict;
  end;

  /// <summary>Bidirectional dictionary (key-value and value-key lookup)</summary>
  TBidiDictionary<K,V> = class(TBidiDictionaryBase<K,V>);

  /// <summary>Dictionary with multiple values per key</summary>
  TMultiMap<K,V> = class(TMultiMapBase<K,V>);

  /// <summary>Insertion-order preserving dictionary</summary>
  TOrderedDictionary<K,V> = class(TOrderedDictionaryBase<K,V>);

  /// <summary>Double-ended queue</summary>
  TDeque<T> = class
  private
    FItems: TList<T>;
    FLock: TCriticalSection;
    
    function GetItem(AIndex: Integer): T;
  public
    constructor Create;
    destructor Destroy; override;
    
    procedure PushFront(const AItem: T);
    procedure PushBack(const AItem: T);
    function PopFront: T;
    function PopBack: T;
    function TryPopFront(out AItem: T): Boolean;
    function TryPopBack(out AItem: T): Boolean;
    
    function PeekFront: T;
    function PeekBack: T;
    function TryPeekFront(out AItem: T): Boolean;
    function TryPeekBack(out AItem: T): Boolean;
    
    procedure Clear;
    function ToArray: TArray<T>;
    
    function Count: Integer;
    function IsEmpty: Boolean;
    
    property Items[AIndex: Integer]: T read GetItem; default;
  end;

  /// <summary>Set with element counts (multiset/bag)</summary>
  TCountingSet<T> = class(TCountingSetBase<T>);

  /// <summary>Stack with min/max tracking</summary>
  TMinMaxStack<T> = class(TMinMaxStackBase<T>);

  /// <summary>Thread-safe blocking queue</summary>
  TBlockingQueue<T> = class(TBlockingQueueBase<T>);

  /// <summary>Interval/Range</summary>
  TInterval<T> = record
    Start: T;
    Stop: T;
    
    constructor Create(AStart, AStop: T);
    function Contains(const AValue: T; AComparer: IComparer<T>): Boolean;
    function Overlaps(const AOther: TInterval<T>; AComparer: IComparer<T>): Boolean;
  end;

  /// <summary>Collections static helper</summary>
  TCollections = class
  public
    /// <summary>Create sorted list</summary>
    class function SortedList<T>: TSortedList<T>; static;
    
    /// <summary>Create circular buffer</summary>
    class function CircularBuffer<T>(ACapacity: Integer): TCircularBuffer<T>; static;
    
    /// <summary>Create LRU cache</summary>
    class function LRUCache<K,V>(ACapacity: Integer): TLRUCache<K,V>; static;
    
    /// <summary>Create bidirectional dictionary</summary>
    class function BidiDict<K,V>: TBidiDictionary<K,V>; static;
    
    /// <summary>Create multi-map</summary>
    class function MultiMap<K,V>: TMultiMap<K,V>; static;
    
    /// <summary>Create ordered dictionary</summary>
    class function OrderedDict<K,V>: TOrderedDictionary<K,V>; static;
    
    /// <summary>Create deque</summary>
    class function Deque<T>: TDeque<T>; static;
    
    /// <summary>Create counting set</summary>
    class function CountingSet<T>: TCountingSet<T>; static;
    
    /// <summary>Create blocking queue</summary>
    class function BlockingQueue<T>(AMaxSize: Integer = 0): TBlockingQueue<T>; static;
  end;

implementation

{ TSortedList<T> }

constructor TSortedList<T>.Create;
begin
  Create(TComparer<T>.Default);
end;

constructor TSortedList<T>.Create(AComparer: IComparer<T>);
begin
  inherited Create;
  FItems := TList<T>.Create;
  FComparer := AComparer;
  FDuplicates := dupAccept;
end;

destructor TSortedList<T>.Destroy;
begin
  FreeAndNil(FItems);
  inherited;
end;

function TSortedList<T>.BinarySearch(const AItem: T; out AIndex: Integer): Boolean;
var
  L, H: Integer;
begin
  Result := False;
  L := 0;
  H := FItems.Count - 1;
  
  while L <= H do
  begin
    var M := (L + H) shr 1;
    var C := FComparer.Compare(FItems[M], AItem);

    if C = 0 then
    begin
      AIndex := M;
      Exit(True);
    end;

    L := if C < 0 then M + 1 else L;
    H := if C > 0 then M - 1 else H;
  end;
  
  AIndex := L;
end;

function TSortedList<T>.GetItem(AIndex: Integer): T;
begin
  Result := FItems[AIndex];
end;

function TSortedList<T>.Add(const AItem: T): Integer;
var
  LIndex: Integer;
begin
  if BinarySearch(AItem, LIndex) then
  begin
    case FDuplicates of
      dupIgnore: Exit(LIndex);
      dupError: raise ECollectionException.Create('Duplicate item');
    end;
  end;
  
  FItems.Insert(LIndex, AItem);
  Result := LIndex;
end;

procedure TSortedList<T>.Delete(AIndex: Integer);
begin
  FItems.Delete(AIndex);
end;

function TSortedList<T>.Remove(const AItem: T): Boolean;
var
  LIndex: Integer;
begin
  Result := BinarySearch(AItem, LIndex);
  if Result then
    FItems.Delete(LIndex);
end;

function TSortedList<T>.Contains(const AItem: T): Boolean;
var
  LIndex: Integer;
begin
  Result := BinarySearch(AItem, LIndex);
end;

function TSortedList<T>.IndexOf(const AItem: T): Integer;
begin
  if not BinarySearch(AItem, Result) then
    Result := -1;
end;

procedure TSortedList<T>.Clear;
begin
  FItems.Clear;
end;

function TSortedList<T>.First: T;
begin
  if FItems.Count = 0 then
    raise ECollectionException.Create('List is empty');
  Result := FItems[0];
end;

function TSortedList<T>.Last: T;
begin
  if FItems.Count = 0 then
    raise ECollectionException.Create('List is empty');
  Result := FItems[FItems.Count - 1];
end;

function TSortedList<T>.GetRange(AStart, ACount: Integer): TArray<T>;
var
  I: Integer;
begin
  SetLength(Result, ACount);
  for I := 0 to ACount - 1 do
    Result[I] := FItems[AStart + I];
end;

function TSortedList<T>.ToArray: TArray<T>;
begin
  Result := FItems.ToArray;
end;

function TSortedList<T>.GetEnumerator: TEnumerator<T>;
begin
  Result := FItems.GetEnumerator;
end;

function TSortedList<T>.Count: Integer;
begin
  Result := FItems.Count;
end;

function TSortedList<T>.IsEmpty: Boolean;
begin
  Result := FItems.Count = 0;
end;

{ TCircularBuffer<T> }

constructor TCircularBuffer<T>.Create(ACapacity: Integer);
begin
  // A2-07/B-COL-01：容量 <=0 会让 Push/GetItem 的 mod FCapacity 除零并越界写，
  // 构造期直接拒绝，杜绝带病实例流入调用方。
  if ACapacity <= 0 then
    raise ECollectionException.CreateFmt(
      'TCircularBuffer: capacity must be positive (got %d)', [ACapacity]);
  inherited Create;
  FCapacity := ACapacity;
  SetLength(FItems, ACapacity);
  FHead := 0;
  FTail := 0;
  FCount := 0;
  FLock := TCriticalSection.Create;
end;

destructor TCircularBuffer<T>.Destroy;
begin
  FreeAndNil(FLock);
  inherited;
end;

function TCircularBuffer<T>.GetItem(AIndex: Integer): T;
begin
  FLock.Enter;
  try
    if (AIndex < 0) or (AIndex >= FCount) then
      raise ECollectionException.Create('Index out of bounds');
    Result := FItems[(FHead + AIndex) mod FCapacity];
  finally
    FLock.Leave;
  end;
end;

procedure TCircularBuffer<T>.Push(const AItem: T);
begin
  FLock.Enter;
  try
    FItems[FTail] := AItem;
    FTail := (FTail + 1) mod FCapacity;
    
    if FCount = FCapacity then
      // Overwrite oldest
      FHead := (FHead + 1) mod FCapacity
    else
      Inc(FCount);
  finally
    FLock.Leave;
  end;
end;

function TCircularBuffer<T>.Pop: T;
begin
  if not TryPop(Result) then
    raise ECollectionException.Create('Buffer is empty');
end;

function TCircularBuffer<T>.TryPop(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FCount > 0;
    if Result then
    begin
      AItem := FItems[FHead];
      FHead := (FHead + 1) mod FCapacity;
      Dec(FCount);
    end;
  finally
    FLock.Leave;
  end;
end;

function TCircularBuffer<T>.Peek: T;
begin
  if not TryPeek(Result) then
    raise ECollectionException.Create('Buffer is empty');
end;

function TCircularBuffer<T>.TryPeek(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FCount > 0;
    if Result then
      AItem := FItems[FHead];
  finally
    FLock.Leave;
  end;
end;

procedure TCircularBuffer<T>.Clear;
begin
  FLock.Enter;
  try
    FHead := 0;
    FTail := 0;
    FCount := 0;
  finally
    FLock.Leave;
  end;
end;

function TCircularBuffer<T>.ToArray: TArray<T>;
var
  I: Integer;
begin
  FLock.Enter;
  try
    SetLength(Result, FCount);
    for I := 0 to FCount - 1 do
      Result[I] := FItems[(FHead + I) mod FCapacity];
  finally
    FLock.Leave;
  end;
end;

function TCircularBuffer<T>.IsFull: Boolean;
begin
  FLock.Enter;
  try
    Result := FCount = FCapacity;
  finally
    FLock.Leave;
  end;
end;

function TCircularBuffer<T>.IsEmpty: Boolean;
begin
  FLock.Enter;
  try
    Result := FCount = 0;
  finally
    FLock.Leave;
  end;
end;

{ TLRUCache<K,V> }

constructor TLRUCache<K,V>.Create(ACapacity: Integer);
begin
  inherited Create;
  FCapacity := ACapacity;
  FMap := TDictionary<K, TLRUCacheEntry<K,V>>.Create;
  FHead := nil;
  FTail := nil;
  FLock := TCriticalSection.Create;
end;

destructor TLRUCache<K,V>.Destroy;
begin
  Clear;
  FreeAndNil(FLock);
  FreeAndNil(FMap);
  inherited;
end;

procedure TLRUCache<K,V>.UnlinkNode(ANode: TLRUCacheEntry<K,V>);
begin
  if ANode.Prev <> nil then
    ANode.Prev.Next := ANode.Next
  else
    FHead := ANode.Next;

  if ANode.Next <> nil then
    ANode.Next.Prev := ANode.Prev
  else
    FTail := ANode.Prev;

  ANode.Prev := nil;
  ANode.Next := nil;
end;

procedure TLRUCache<K,V>.AppendTail(ANode: TLRUCacheEntry<K,V>);
begin
  ANode.Prev := FTail;
  ANode.Next := nil;
  if FTail <> nil then
    FTail.Next := ANode
  else
    FHead := ANode;
  FTail := ANode;
end;

procedure TLRUCache<K,V>.MoveToTail(const AKey: K);
var
  Node: TLRUCacheEntry<K,V>;
begin
  if FMap.TryGetValue(AKey, Node) and (Node <> FTail) then
  begin
    UnlinkNode(Node);
    AppendTail(Node);
  end;
end;

procedure TLRUCache<K,V>.Evict;
var
  Node: TLRUCacheEntry<K,V>;
  LEvictedKey: K;
  LEvictedValue: V;
begin
  // Perform all structural mutation and node release FIRST, then fire the
  // callback. We copy Key/Value to locals because Node is freed before the
  // callback runs, so the callback never touches freed memory. Callers that
  // hold FLock (the common Put path) still fire the callback under the lock
  // here; the dedicated Put path below fires OUTSIDE the lock to avoid
  // reentrancy on a half-updated list (CORE-R3-010 fix).
  if EvictOne(LEvictedKey, LEvictedValue) then
  begin
    if Assigned(FOnEvict) then
      FOnEvict(LEvictedKey, LEvictedValue);
  end;
end;

function TLRUCache<K,V>.EvictOne(out AEvictedKey: K; out AEvictedValue: V): Boolean;
var
  Node: TLRUCacheEntry<K,V>;
begin
  Result := False;
  if FHead = nil then
    Exit;
  Node := FHead;
  AEvictedKey := Node.Key;
  AEvictedValue := Node.Value;
  FMap.Remove(Node.Key);
  UnlinkNode(Node);
  Node.Free;
  Result := True;
end;

procedure TLRUCache<K,V>.Put(const AKey: K; const AValue: V);
var
  Node: TLRUCacheEntry<K,V>;
  LEvictedKey: K;
  LEvictedValue: V;
  LDidEvict: Boolean;
begin
  LDidEvict := False;
  FLock.Enter;
  try
    if FMap.TryGetValue(AKey, Node) then
    begin
      Node.Value := AValue;
      MoveToTail(AKey);
    end
    else
    begin
      if FMap.Count >= FCapacity then
        // Evict structurally under the lock, but capture the evicted Key/Value
        // so we can fire FOnEvict OUTSIDE the lock after releasing it. Firing
        // the callback under the lock lets a reentrant Put/Evict operate on a
        // half-updated list and AV (CORE-R3-010 fix).
        LDidEvict := EvictOne(LEvictedKey, LEvictedValue);

      Node := TLRUCacheEntry<K,V>.Create;
      Node.Key := AKey;
      Node.Value := AValue;
      FMap.Add(AKey, Node);
      AppendTail(Node);
    end;
  finally
    FLock.Leave;
  end;

  if LDidEvict and Assigned(FOnEvict) then
    FOnEvict(LEvictedKey, LEvictedValue);
end;

function TLRUCache<K,V>.Get(const AKey: K): V;
begin
  if not TryGet(AKey, Result) then
    raise ECollectionException.Create('Key not found');
end;

function TLRUCache<K,V>.TryGet(const AKey: K; out AValue: V): Boolean;
var
  Node: TLRUCacheEntry<K,V>;
begin
  FLock.Enter;
  try
    Result := FMap.TryGetValue(AKey, Node);
    if Result then
    begin
      AValue := Node.Value;
      MoveToTail(AKey);
    end
    else
      AValue := Default(V);
  finally
    FLock.Leave;
  end;
end;

function TLRUCache<K,V>.Contains(const AKey: K): Boolean;
begin
  FLock.Enter;
  try
    Result := FMap.ContainsKey(AKey);
  finally
    FLock.Leave;
  end;
end;

procedure TLRUCache<K,V>.Remove(const AKey: K);
var
  Node: TLRUCacheEntry<K,V>;
begin
  FLock.Enter;
  try
    if FMap.TryGetValue(AKey, Node) then
    begin
      FMap.Remove(AKey);
      UnlinkNode(Node);
      Node.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TLRUCache<K,V>.Clear;
var
  Node: TLRUCacheEntry<K,V>;
begin
  FLock.Enter;
  try
    for Node in FMap.Values do
      Node.Free;
    FMap.Clear;
    FHead := nil;
    FTail := nil;
  finally
    FLock.Leave;
  end;
end;

function TLRUCache<K,V>.Count: Integer;
begin
  FLock.Enter;
  try
    Result := FMap.Count;
  finally
    FLock.Leave;
  end;
end;

function TLRUCache<K,V>.IsFull: Boolean;
begin
  FLock.Enter;
  try
    Result := FMap.Count >= FCapacity;
  finally
    FLock.Leave;
  end;
end;

function TLRUCache<K,V>.Keys: TArray<K>;
var
  Node: TLRUCacheEntry<K,V>;
  I: Integer;
begin
  FLock.Enter;
  try
    SetLength(Result, FMap.Count);
    Node := FHead;
    I := 0;
    while Node <> nil do
    begin
      Result[I] := Node.Key;
      Inc(I);
      Node := Node.Next;
    end;
  finally
    FLock.Leave;
  end;
end;

{ TDeque<T> }

constructor TDeque<T>.Create;
begin
  inherited Create;
  FItems := TList<T>.Create;
  FLock := TCriticalSection.Create;
end;

destructor TDeque<T>.Destroy;
begin
  FreeAndNil(FLock);
  FreeAndNil(FItems);
  inherited;
end;

function TDeque<T>.GetItem(AIndex: Integer): T;
begin
  FLock.Enter;
  try
    Result := FItems[AIndex];
  finally
    FLock.Leave;
  end;
end;

procedure TDeque<T>.PushFront(const AItem: T);
begin
  FLock.Enter;
  try
    FItems.Insert(0, AItem);
  finally
    FLock.Leave;
  end;
end;

procedure TDeque<T>.PushBack(const AItem: T);
begin
  FLock.Enter;
  try
    FItems.Add(AItem);
  finally
    FLock.Leave;
  end;
end;

function TDeque<T>.PopFront: T;
begin
  if not TryPopFront(Result) then
    raise ECollectionException.Create('Deque is empty');
end;

function TDeque<T>.PopBack: T;
begin
  if not TryPopBack(Result) then
    raise ECollectionException.Create('Deque is empty');
end;

function TDeque<T>.TryPopFront(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.Count > 0;
    if Result then
    begin
      AItem := FItems[0];
      FItems.Delete(0);
    end;
  finally
    FLock.Leave;
  end;
end;

function TDeque<T>.TryPopBack(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.Count > 0;
    if Result then
    begin
      AItem := FItems[FItems.Count - 1];
      FItems.Delete(FItems.Count - 1);
    end;
  finally
    FLock.Leave;
  end;
end;

function TDeque<T>.PeekFront: T;
begin
  if not TryPeekFront(Result) then
    raise ECollectionException.Create('Deque is empty');
end;

function TDeque<T>.PeekBack: T;
begin
  if not TryPeekBack(Result) then
    raise ECollectionException.Create('Deque is empty');
end;

function TDeque<T>.TryPeekFront(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.Count > 0;
    if Result then
      AItem := FItems[0];
  finally
    FLock.Leave;
  end;
end;

function TDeque<T>.TryPeekBack(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.Count > 0;
    if Result then
      AItem := FItems[FItems.Count - 1];
  finally
    FLock.Leave;
  end;
end;

procedure TDeque<T>.Clear;
begin
  FLock.Enter;
  try
    FItems.Clear;
  finally
    FLock.Leave;
  end;
end;

function TDeque<T>.ToArray: TArray<T>;
begin
  FLock.Enter;
  try
    Result := FItems.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TDeque<T>.Count: Integer;
begin
  FLock.Enter;
  try
    Result := FItems.Count;
  finally
    FLock.Leave;
  end;
end;

function TDeque<T>.IsEmpty: Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.Count = 0;
  finally
    FLock.Leave;
  end;
end;

{ TInterval<T> }

constructor TInterval<T>.Create(AStart, AStop: T);
begin
  Start := AStart;
  Stop := AStop;
end;

function TInterval<T>.Contains(const AValue: T; AComparer: IComparer<T>): Boolean;
begin
  Result := (AComparer.Compare(AValue, Start) >= 0) and (AComparer.Compare(AValue, Stop) <= 0);
end;

function TInterval<T>.Overlaps(const AOther: TInterval<T>; AComparer: IComparer<T>): Boolean;
begin
  Result := (AComparer.Compare(Start, AOther.Stop) <= 0) and (AComparer.Compare(Stop, AOther.Start) >= 0);
end;

{ TCollections }

class function TCollections.SortedList<T>: TSortedList<T>;
begin
  Result := TSortedList<T>.Create;
end;

class function TCollections.CircularBuffer<T>(ACapacity: Integer): TCircularBuffer<T>;
begin
  Result := TCircularBuffer<T>.Create(ACapacity);
end;

class function TCollections.LRUCache<K,V>(ACapacity: Integer): TLRUCache<K,V>;
begin
  Result := TLRUCache<K,V>.Create(ACapacity);
end;

class function TCollections.BidiDict<K,V>: TBidiDictionary<K,V>;
begin
  Result := TBidiDictionary<K,V>.Create;
end;

class function TCollections.MultiMap<K,V>: TMultiMap<K,V>;
begin
  Result := TMultiMap<K,V>.Create;
end;

class function TCollections.OrderedDict<K,V>: TOrderedDictionary<K,V>;
begin
  Result := TOrderedDictionary<K,V>.Create;
end;

class function TCollections.Deque<T>: TDeque<T>;
begin
  Result := TDeque<T>.Create;
end;

class function TCollections.CountingSet<T>: TCountingSet<T>;
begin
  Result := TCountingSet<T>.Create;
end;

class function TCollections.BlockingQueue<T>(AMaxSize: Integer): TBlockingQueue<T>;
begin
  Result := TBlockingQueue<T>.Create(AMaxSize);
end;

end.

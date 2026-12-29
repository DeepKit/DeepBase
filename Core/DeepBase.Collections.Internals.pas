unit DeepBase.Collections.Internals;

{*******************************************************************************
  DeepBase.Collections.Internals - Shared Base Generic Containers
  Extracted from DeepBase.Collections because Delphi 37.0 forbids open generic
  type aliases (E2508). DeepBase.Collections re-exposes exact public class
  names via inheritance while preserving ECollectionException identity.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.SyncObjs;

type
  ECollectionException = class(Exception);

  /// <summary>Base class for TBidiDictionary&lt;K,V&gt;</summary>
  TBidiDictionaryBase<K,V> = class
  private
    FForward: TDictionary<K, V>;
    FReverse: TDictionary<V, K>;
    FLock: TCriticalSection;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const AKey: K; const AValue: V);
    procedure Remove(const AKey: K);
    procedure RemoveValue(const AValue: V);
    procedure Clear;
    function ContainsKey(const AKey: K): Boolean;
    function ContainsValue(const AValue: V): Boolean;
    function GetValue(const AKey: K): V;
    function GetKey(const AValue: V): K;
    function TryGetValue(const AKey: K; out AValue: V): Boolean;
    function TryGetKey(const AValue: V; out AKey: K): Boolean;
    function Count: Integer;
    function Keys: TArray<K>;
    function Values: TArray<V>;
  end;

  /// <summary>Base class for TMultiMap&lt;K,V&gt;</summary>
  TMultiMapBase<K,V> = class
  private
    FMap: TDictionary<K, TList<V>>;
    FKeyComparer: IEqualityComparer<K>;
    FLock: TCriticalSection;
  public
    constructor Create; overload;
    constructor Create(AKeyComparer: IEqualityComparer<K>); overload;
    destructor Destroy; override;
    procedure Add(const AKey: K; const AValue: V);
    procedure AddRange(const AKey: K; const AValues: array of V);
    procedure Remove(const AKey: K; const AValue: V);
    procedure RemoveKey(const AKey: K);
    procedure Clear;
    function Contains(const AKey: K; const AValue: V): Boolean;
    function ContainsKey(const AKey: K): Boolean;
    function GetValues(const AKey: K): TArray<V>;
    function TryGetValues(const AKey: K; out AValues: TArray<V>): Boolean;
    function KeyCount: Integer;
    function ValueCount: Integer;
    function ValueCountFor(const AKey: K): Integer;
    function Keys: TArray<K>;
    function AllValues: TArray<V>;
  end;

  /// <summary>Base class for TOrderedDictionary&lt;K,V&gt;</summary>
  TOrderedDictionaryBase<K,V> = class
  private
    FMap: TDictionary<K, V>;
    FKeys: TList<K>;
    FLock: TCriticalSection;
    function GetItem(const AKey: K): V;
    procedure SetItem(const AKey: K; const AValue: V);
    function GetItemByIndex(AIndex: Integer): TPair<K, V>;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const AKey: K; const AValue: V);
    procedure AddOrSet(const AKey: K; const AValue: V);
    procedure Remove(const AKey: K);
    procedure Clear;
    function ContainsKey(const AKey: K): Boolean;
    function TryGetValue(const AKey: K; out AValue: V): Boolean;
    function IndexOf(const AKey: K): Integer;
    function First: TPair<K, V>;
    function Last: TPair<K, V>;
    function Count: Integer;
    function Keys: TArray<K>;
    function Values: TArray<V>;
    function ToArray: TArray<TPair<K, V>>;
    property Items[const AKey: K]: V read GetItem write SetItem; default;
    property ItemsByIndex[AIndex: Integer]: TPair<K, V> read GetItemByIndex;
  end;

  /// <summary>Base class for TCountingSet&lt;T&gt;</summary>
  TCountingSetBase<T> = class
  private
    FCounts: TDictionary<T, Integer>;
    FTotalCount: Integer;
    FLock: TCriticalSection;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const AItem: T; ACount: Integer = 1);
    procedure Remove(const AItem: T; ACount: Integer = 1);
    procedure RemoveAll(const AItem: T);
    procedure Clear;
    function Contains(const AItem: T): Boolean;
    function CountOf(const AItem: T): Integer;
    function UniqueCount: Integer;
    function TotalCount: Integer;
    function MostCommon(ACount: Integer = 10): TArray<TPair<T, Integer>>;
    function Items: TArray<T>;
    function ToArray: TArray<TPair<T, Integer>>;
  end;

  /// <summary>Base class for TMinMaxStack&lt;T&gt;</summary>
  TMinMaxStackBase<T> = class
  private
    FItems: TStack<T>;
    FMinStack: TStack<T>;
    FMaxStack: TStack<T>;
    FComparer: IComparer<T>;
    FLock: TCriticalSection;
  public
    constructor Create; overload;
    constructor Create(AComparer: IComparer<T>); overload;
    destructor Destroy; override;
    procedure Push(const AItem: T);
    function Pop: T;
    function Peek: T;
    function TryPop(out AItem: T): Boolean;
    function TryPeek(out AItem: T): Boolean;
    function Min: T;
    function Max: T;
    function TryGetMin(out AItem: T): Boolean;
    function TryGetMax(out AItem: T): Boolean;
    procedure Clear;
    function Count: Integer;
    function IsEmpty: Boolean;
  end;

  /// <summary>Base class for TBlockingQueue&lt;T&gt;</summary>
  TBlockingQueueBase<T> = class
  private
    FItems: TList<T>;
    FLock: TCriticalSection;
    FNotEmpty: TEvent;
    FMaxSize: Integer;
  public
    constructor Create(AMaxSize: Integer = 0);
    destructor Destroy; override;
    procedure Enqueue(const AItem: T);
    function Dequeue: T;
    function TryDequeue(out AItem: T; ATimeoutMs: Cardinal = 0): Boolean;
    function Peek: T;
    function TryPeek(out AItem: T): Boolean;
    procedure Clear;
    function Count: Integer;
    function IsEmpty: Boolean;
    function IsFull: Boolean;
    property MaxSize: Integer read FMaxSize;
  end;

implementation

{ TBidiDictionaryBase<K,V> }

constructor TBidiDictionaryBase<K,V>.Create;
begin
  inherited Create;
  FForward := TDictionary<K, V>.Create;
  FReverse := TDictionary<V, K>.Create;
  FLock := TCriticalSection.Create;
end;

destructor TBidiDictionaryBase<K,V>.Destroy;
begin
  FreeAndNil(FLock);
  FreeAndNil(FReverse);
  FreeAndNil(FForward);
  inherited;
end;

procedure TBidiDictionaryBase<K,V>.Add(const AKey: K; const AValue: V);
begin
  FLock.Enter;
  try
    if FForward.ContainsKey(AKey) then
      raise ECollectionException.Create('Duplicate key');
    if FReverse.ContainsKey(AValue) then
      raise ECollectionException.Create('Duplicate value');
    FForward.Add(AKey, AValue);
    FReverse.Add(AValue, AKey);
  finally
    FLock.Leave;
  end;
end;

procedure TBidiDictionaryBase<K,V>.Remove(const AKey: K);
var
  LValue: V;
begin
  FLock.Enter;
  try
    if FForward.TryGetValue(AKey, LValue) then
    begin
      FForward.Remove(AKey);
      FReverse.Remove(LValue);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TBidiDictionaryBase<K,V>.RemoveValue(const AValue: V);
var
  LKey: K;
begin
  FLock.Enter;
  try
    if FReverse.TryGetValue(AValue, LKey) then
    begin
      FReverse.Remove(AValue);
      FForward.Remove(LKey);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TBidiDictionaryBase<K,V>.Clear;
begin
  FLock.Enter;
  try
    FForward.Clear;
    FReverse.Clear;
  finally
    FLock.Leave;
  end;
end;

function TBidiDictionaryBase<K,V>.ContainsKey(const AKey: K): Boolean;
begin
  FLock.Enter;
  try
    Result := FForward.ContainsKey(AKey);
  finally
    FLock.Leave;
  end;
end;

function TBidiDictionaryBase<K,V>.ContainsValue(const AValue: V): Boolean;
begin
  FLock.Enter;
  try
    Result := FReverse.ContainsKey(AValue);
  finally
    FLock.Leave;
  end;
end;

function TBidiDictionaryBase<K,V>.GetValue(const AKey: K): V;
begin
  FLock.Enter;
  try
    Result := FForward[AKey];
  finally
    FLock.Leave;
  end;
end;

function TBidiDictionaryBase<K,V>.GetKey(const AValue: V): K;
begin
  FLock.Enter;
  try
    Result := FReverse[AValue];
  finally
    FLock.Leave;
  end;
end;

function TBidiDictionaryBase<K,V>.TryGetValue(const AKey: K; out AValue: V): Boolean;
begin
  FLock.Enter;
  try
    Result := FForward.TryGetValue(AKey, AValue);
  finally
    FLock.Leave;
  end;
end;

function TBidiDictionaryBase<K,V>.TryGetKey(const AValue: V; out AKey: K): Boolean;
begin
  FLock.Enter;
  try
    Result := FReverse.TryGetValue(AValue, AKey);
  finally
    FLock.Leave;
  end;
end;

function TBidiDictionaryBase<K,V>.Count: Integer;
begin
  FLock.Enter;
  try
    Result := FForward.Count;
  finally
    FLock.Leave;
  end;
end;

function TBidiDictionaryBase<K,V>.Keys: TArray<K>;
begin
  FLock.Enter;
  try
    Result := FForward.Keys.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TBidiDictionaryBase<K,V>.Values: TArray<V>;
begin
  FLock.Enter;
  try
    Result := FForward.Values.ToArray;
  finally
    FLock.Leave;
  end;
end;

{ TMultiMapBase<K,V> }

constructor TMultiMapBase<K,V>.Create;
begin
  Create(nil);
end;

constructor TMultiMapBase<K,V>.Create(AKeyComparer: IEqualityComparer<K>);
begin
  inherited Create;
  FKeyComparer := AKeyComparer;
  if FKeyComparer = nil then
    FMap := TDictionary<K, TList<V>>.Create
  else
    FMap := TDictionary<K, TList<V>>.Create(FKeyComparer);
  FLock := TCriticalSection.Create;
end;

destructor TMultiMapBase<K,V>.Destroy;
var
  LList: TList<V>;
begin
  for LList in FMap.Values do
    LList.Free;
  FreeAndNil(FMap);
  FreeAndNil(FLock);
  inherited;
end;

procedure TMultiMapBase<K,V>.Add(const AKey: K; const AValue: V);
var
  LList: TList<V>;
begin
  FLock.Enter;
  try
    if not FMap.TryGetValue(AKey, LList) then
    begin
      LList := TList<V>.Create;
      FMap.Add(AKey, LList);
    end;
    LList.Add(AValue);
  finally
    FLock.Leave;
  end;
end;

procedure TMultiMapBase<K,V>.AddRange(const AKey: K; const AValues: array of V);
var
  LValue: V;
begin
  for LValue in AValues do
    Add(AKey, LValue);
end;

procedure TMultiMapBase<K,V>.Remove(const AKey: K; const AValue: V);
var
  LList: TList<V>;
begin
  FLock.Enter;
  try
    if FMap.TryGetValue(AKey, LList) then
    begin
      LList.Remove(AValue);
      if LList.Count = 0 then
      begin
        LList.Free;
        FMap.Remove(AKey);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TMultiMapBase<K,V>.RemoveKey(const AKey: K);
var
  LList: TList<V>;
begin
  FLock.Enter;
  try
    if FMap.TryGetValue(AKey, LList) then
    begin
      LList.Free;
      FMap.Remove(AKey);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TMultiMapBase<K,V>.Clear;
var
  LList: TList<V>;
begin
  FLock.Enter;
  try
    for LList in FMap.Values do
      LList.Free;
    FMap.Clear;
  finally
    FLock.Leave;
  end;
end;

function TMultiMapBase<K,V>.Contains(const AKey: K; const AValue: V): Boolean;
var
  LList: TList<V>;
begin
  FLock.Enter;
  try
    Result := FMap.TryGetValue(AKey, LList) and LList.Contains(AValue);
  finally
    FLock.Leave;
  end;
end;

function TMultiMapBase<K,V>.ContainsKey(const AKey: K): Boolean;
begin
  FLock.Enter;
  try
    Result := FMap.ContainsKey(AKey);
  finally
    FLock.Leave;
  end;
end;

function TMultiMapBase<K,V>.GetValues(const AKey: K): TArray<V>;
var
  LList: TList<V>;
begin
  FLock.Enter;
  try
    if FMap.TryGetValue(AKey, LList) then
      Result := LList.ToArray
    else
      Result := nil;
  finally
    FLock.Leave;
  end;
end;

function TMultiMapBase<K,V>.TryGetValues(const AKey: K; out AValues: TArray<V>): Boolean;
var
  LList: TList<V>;
begin
  FLock.Enter;
  try
    Result := FMap.TryGetValue(AKey, LList);
    if Result then
      AValues := LList.ToArray
    else
      AValues := nil;
  finally
    FLock.Leave;
  end;
end;

function TMultiMapBase<K,V>.KeyCount: Integer;
begin
  FLock.Enter;
  try
    Result := FMap.Count;
  finally
    FLock.Leave;
  end;
end;

function TMultiMapBase<K,V>.ValueCount: Integer;
var
  LList: TList<V>;
begin
  FLock.Enter;
  try
    Result := 0;
    for LList in FMap.Values do
      Inc(Result, LList.Count);
  finally
    FLock.Leave;
  end;
end;

function TMultiMapBase<K,V>.ValueCountFor(const AKey: K): Integer;
var
  LList: TList<V>;
begin
  FLock.Enter;
  try
    if FMap.TryGetValue(AKey, LList) then
      Result := LList.Count
    else
      Result := 0;
  finally
    FLock.Leave;
  end;
end;

function TMultiMapBase<K,V>.Keys: TArray<K>;
begin
  FLock.Enter;
  try
    Result := FMap.Keys.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TMultiMapBase<K,V>.AllValues: TArray<V>;
var
  LResult: TList<V>;
  LList: TList<V>;
begin
  FLock.Enter;
  try
    LResult := TList<V>.Create;
    try
      for LList in FMap.Values do
        LResult.AddRange(LList.ToArray);
      Result := LResult.ToArray;
    finally
      LResult.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

{ TOrderedDictionaryBase<K,V> }

constructor TOrderedDictionaryBase<K,V>.Create;
begin
  inherited Create;
  FMap := TDictionary<K, V>.Create;
  FKeys := TList<K>.Create;
  FLock := TCriticalSection.Create;
end;

destructor TOrderedDictionaryBase<K,V>.Destroy;
begin
  FreeAndNil(FLock);
  FreeAndNil(FKeys);
  FreeAndNil(FMap);
  inherited;
end;

function TOrderedDictionaryBase<K,V>.GetItem(const AKey: K): V;
begin
  FLock.Enter;
  try
    Result := FMap[AKey];
  finally
    FLock.Leave;
  end;
end;

procedure TOrderedDictionaryBase<K,V>.SetItem(const AKey: K; const AValue: V);
begin
  AddOrSet(AKey, AValue);
end;

function TOrderedDictionaryBase<K,V>.GetItemByIndex(AIndex: Integer): TPair<K, V>;
begin
  FLock.Enter;
  try
    Result.Key := FKeys[AIndex];
    Result.Value := FMap[Result.Key];
  finally
    FLock.Leave;
  end;
end;

procedure TOrderedDictionaryBase<K,V>.Add(const AKey: K; const AValue: V);
begin
  FLock.Enter;
  try
    if FMap.ContainsKey(AKey) then
      raise ECollectionException.Create('Duplicate key');
    FMap.Add(AKey, AValue);
    FKeys.Add(AKey);
  finally
    FLock.Leave;
  end;
end;

procedure TOrderedDictionaryBase<K,V>.AddOrSet(const AKey: K; const AValue: V);
begin
  FLock.Enter;
  try
    if not FMap.ContainsKey(AKey) then
      FKeys.Add(AKey);
    FMap.AddOrSetValue(AKey, AValue);
  finally
    FLock.Leave;
  end;
end;

procedure TOrderedDictionaryBase<K,V>.Remove(const AKey: K);
var
  I: Integer;
begin
  FLock.Enter;
  try
    FMap.Remove(AKey);
    for I := FKeys.Count - 1 downto 0 do
      if TComparer<K>.Default.Compare(FKeys[I], AKey) = 0 then
      begin
        FKeys.Delete(I);
        Break;
      end;
  finally
    FLock.Leave;
  end;
end;

procedure TOrderedDictionaryBase<K,V>.Clear;
begin
  FLock.Enter;
  try
    FMap.Clear;
    FKeys.Clear;
  finally
    FLock.Leave;
  end;
end;

function TOrderedDictionaryBase<K,V>.ContainsKey(const AKey: K): Boolean;
begin
  FLock.Enter;
  try
    Result := FMap.ContainsKey(AKey);
  finally
    FLock.Leave;
  end;
end;

function TOrderedDictionaryBase<K,V>.TryGetValue(const AKey: K; out AValue: V): Boolean;
begin
  FLock.Enter;
  try
    Result := FMap.TryGetValue(AKey, AValue);
  finally
    FLock.Leave;
  end;
end;

function TOrderedDictionaryBase<K,V>.IndexOf(const AKey: K): Integer;
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := 0 to FKeys.Count - 1 do
      if TComparer<K>.Default.Compare(FKeys[I], AKey) = 0 then
        Exit(I);
    Result := -1;
  finally
    FLock.Leave;
  end;
end;

function TOrderedDictionaryBase<K,V>.First: TPair<K, V>;
begin
  FLock.Enter;
  try
    if FKeys.Count = 0 then
      raise ECollectionException.Create('Dictionary is empty');
    Result.Key := FKeys[0];
    Result.Value := FMap[Result.Key];
  finally
    FLock.Leave;
  end;
end;

function TOrderedDictionaryBase<K,V>.Last: TPair<K, V>;
begin
  FLock.Enter;
  try
    if FKeys.Count = 0 then
      raise ECollectionException.Create('Dictionary is empty');
    Result.Key := FKeys[FKeys.Count - 1];
    Result.Value := FMap[Result.Key];
  finally
    FLock.Leave;
  end;
end;

function TOrderedDictionaryBase<K,V>.Count: Integer;
begin
  FLock.Enter;
  try
    Result := FMap.Count;
  finally
    FLock.Leave;
  end;
end;

function TOrderedDictionaryBase<K,V>.Keys: TArray<K>;
begin
  FLock.Enter;
  try
    Result := FKeys.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TOrderedDictionaryBase<K,V>.Values: TArray<V>;
var
  I: Integer;
begin
  FLock.Enter;
  try
    SetLength(Result, FKeys.Count);
    for I := 0 to FKeys.Count - 1 do
      Result[I] := FMap[FKeys[I]];
  finally
    FLock.Leave;
  end;
end;

function TOrderedDictionaryBase<K,V>.ToArray: TArray<TPair<K, V>>;
var
  I: Integer;
begin
  FLock.Enter;
  try
    SetLength(Result, FKeys.Count);
    for I := 0 to FKeys.Count - 1 do
    begin
      Result[I].Key := FKeys[I];
      Result[I].Value := FMap[FKeys[I]];
    end;
  finally
    FLock.Leave;
  end;
end;

{ TCountingSetBase<T> }

constructor TCountingSetBase<T>.Create;
begin
  inherited Create;
  FCounts := TDictionary<T, Integer>.Create;
  FTotalCount := 0;
  FLock := TCriticalSection.Create;
end;

destructor TCountingSetBase<T>.Destroy;
begin
  FreeAndNil(FLock);
  FreeAndNil(FCounts);
  inherited;
end;

procedure TCountingSetBase<T>.Add(const AItem: T; ACount: Integer);
var
  LCurrent: Integer;
begin
  // CORE-R3-009 fix: reject negative counts up front.
  if ACount < 0 then
    raise ECollectionException.CreateFmt(
      'TCountingSet.Add: count must be non-negative (got %d)', [ACount]);
  FLock.Enter;
  try
    if FCounts.TryGetValue(AItem, LCurrent) then
      FCounts[AItem] := LCurrent + ACount
    else
      FCounts.Add(AItem, ACount);
    Inc(FTotalCount, ACount);
  finally
    FLock.Leave;
  end;
end;

procedure TCountingSetBase<T>.Remove(const AItem: T; ACount: Integer);
var
  LCurrent: Integer;
begin
  // CR-264: symmetric negative-count guard.
  if ACount < 0 then
    raise ECollectionException.CreateFmt(
      'CountingSet.Remove: count 不能为负数 (%d)', [ACount]);
  FLock.Enter;
  try
    if FCounts.TryGetValue(AItem, LCurrent) then
    begin
      if LCurrent <= ACount then
      begin
        Dec(FTotalCount, LCurrent);
        FCounts.Remove(AItem);
      end
      else
      begin
        FCounts[AItem] := LCurrent - ACount;
        Dec(FTotalCount, ACount);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TCountingSetBase<T>.RemoveAll(const AItem: T);
var
  LCurrent: Integer;
begin
  FLock.Enter;
  try
    if FCounts.TryGetValue(AItem, LCurrent) then
    begin
      Dec(FTotalCount, LCurrent);
      FCounts.Remove(AItem);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TCountingSetBase<T>.Clear;
begin
  FLock.Enter;
  try
    FCounts.Clear;
    FTotalCount := 0;
  finally
    FLock.Leave;
  end;
end;

function TCountingSetBase<T>.Contains(const AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FCounts.ContainsKey(AItem);
  finally
    FLock.Leave;
  end;
end;

function TCountingSetBase<T>.CountOf(const AItem: T): Integer;
begin
  FLock.Enter;
  try
    if not FCounts.TryGetValue(AItem, Result) then
      Result := 0;
  finally
    FLock.Leave;
  end;
end;

function TCountingSetBase<T>.UniqueCount: Integer;
begin
  FLock.Enter;
  try
    Result := FCounts.Count;
  finally
    FLock.Leave;
  end;
end;

function TCountingSetBase<T>.TotalCount: Integer;
begin
  FLock.Enter;
  try
    Result := FTotalCount;
  finally
    FLock.Leave;
  end;
end;

function TCountingSetBase<T>.MostCommon(ACount: Integer): TArray<TPair<T, Integer>>;
var
  LList: TList<TPair<T, Integer>>;
  LPair: TPair<T, Integer>;
begin
  FLock.Enter;
  try
    LList := TList<TPair<T, Integer>>.Create;
    try
      for LPair in FCounts do
        LList.Add(LPair);
      LList.Sort(TComparer<TPair<T, Integer>>.Construct(
        function(const A, B: TPair<T, Integer>): Integer
        begin
          Result := B.Value - A.Value;
        end));
      if ACount > LList.Count then
        ACount := LList.Count;
      SetLength(Result, ACount);
      for var I := 0 to ACount - 1 do
        Result[I] := LList[I];
    finally
      LList.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

function TCountingSetBase<T>.Items: TArray<T>;
begin
  FLock.Enter;
  try
    Result := FCounts.Keys.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TCountingSetBase<T>.ToArray: TArray<TPair<T, Integer>>;
var
  LList: TList<TPair<T, Integer>>;
  LPair: TPair<T, Integer>;
begin
  FLock.Enter;
  try
    LList := TList<TPair<T, Integer>>.Create;
    try
      for LPair in FCounts do
        LList.Add(LPair);
      Result := LList.ToArray;
    finally
      LList.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

{ TMinMaxStackBase<T> }

constructor TMinMaxStackBase<T>.Create;
begin
  Create(TComparer<T>.Default);
end;

constructor TMinMaxStackBase<T>.Create(AComparer: IComparer<T>);
begin
  inherited Create;
  FComparer := AComparer;
  FItems := TStack<T>.Create;
  FMinStack := TStack<T>.Create;
  FMaxStack := TStack<T>.Create;
  FLock := TCriticalSection.Create;
end;

destructor TMinMaxStackBase<T>.Destroy;
begin
  FreeAndNil(FLock);
  FreeAndNil(FMaxStack);
  FreeAndNil(FMinStack);
  FreeAndNil(FItems);
  inherited;
end;

procedure TMinMaxStackBase<T>.Push(const AItem: T);
begin
  FLock.Enter;
  try
    FItems.Push(AItem);
    if (FMinStack.Count = 0) or (FComparer.Compare(AItem, FMinStack.Peek) <= 0) then
      FMinStack.Push(AItem);
    if (FMaxStack.Count = 0) or (FComparer.Compare(AItem, FMaxStack.Peek) >= 0) then
      FMaxStack.Push(AItem);
  finally
    FLock.Leave;
  end;
end;

function TMinMaxStackBase<T>.Pop: T;
begin
  if not TryPop(Result) then
    raise ECollectionException.Create('Stack is empty');
end;

function TMinMaxStackBase<T>.Peek: T;
begin
  if not TryPeek(Result) then
    raise ECollectionException.Create('Stack is empty');
end;

function TMinMaxStackBase<T>.TryPop(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.Count > 0;
    if Result then
    begin
      AItem := FItems.Pop;
      if FComparer.Compare(AItem, FMinStack.Peek) = 0 then
        FMinStack.Pop;
      if FComparer.Compare(AItem, FMaxStack.Peek) = 0 then
        FMaxStack.Pop;
    end;
  finally
    FLock.Leave;
  end;
end;

function TMinMaxStackBase<T>.TryPeek(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.Count > 0;
    if Result then
      AItem := FItems.Peek;
  finally
    FLock.Leave;
  end;
end;

function TMinMaxStackBase<T>.Min: T;
begin
  if not TryGetMin(Result) then
    raise ECollectionException.Create('Stack is empty');
end;

function TMinMaxStackBase<T>.Max: T;
begin
  if not TryGetMax(Result) then
    raise ECollectionException.Create('Stack is empty');
end;

function TMinMaxStackBase<T>.TryGetMin(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FMinStack.Count > 0;
    if Result then
      AItem := FMinStack.Peek;
  finally
    FLock.Leave;
  end;
end;

function TMinMaxStackBase<T>.TryGetMax(out AItem: T): Boolean;
begin
  FLock.Enter;
  try
    Result := FMaxStack.Count > 0;
    if Result then
      AItem := FMaxStack.Peek;
  finally
    FLock.Leave;
  end;
end;

procedure TMinMaxStackBase<T>.Clear;
begin
  FLock.Enter;
  try
    FItems.Clear;
    FMinStack.Clear;
    FMaxStack.Clear;
  finally
    FLock.Leave;
  end;
end;

function TMinMaxStackBase<T>.Count: Integer;
begin
  FLock.Enter;
  try
    Result := FItems.Count;
  finally
    FLock.Leave;
  end;
end;

function TMinMaxStackBase<T>.IsEmpty: Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.Count = 0;
  finally
    FLock.Leave;
  end;
end;

{ TBlockingQueueBase<T> }

constructor TBlockingQueueBase<T>.Create(AMaxSize: Integer);
begin
  inherited Create;
  FMaxSize := AMaxSize;
  FItems := TList<T>.Create;
  FLock := TCriticalSection.Create;
  FNotEmpty := TEvent.Create(nil, True, False, '');
end;

destructor TBlockingQueueBase<T>.Destroy;
begin
  FreeAndNil(FNotEmpty);
  FreeAndNil(FLock);
  FreeAndNil(FItems);
  inherited;
end;

procedure TBlockingQueueBase<T>.Enqueue(const AItem: T);
begin
  FLock.Enter;
  try
    if (FMaxSize > 0) and (FItems.Count >= FMaxSize) then
      raise ECollectionException.Create('Queue is full');
    FItems.Add(AItem);
    FNotEmpty.SetEvent;
  finally
    FLock.Leave;
  end;
end;

function TBlockingQueueBase<T>.Dequeue: T;
begin
  if not TryDequeue(Result, INFINITE) then
    raise ECollectionException.Create('Queue is empty');
end;

function TBlockingQueueBase<T>.TryDequeue(out AItem: T; ATimeoutMs: Cardinal): Boolean;
var
  LDeadline: TDateTime;
  LRemainingMs: Double;
begin
  LDeadline := 0;
  LRemainingMs := 0;
  if (ATimeoutMs > 0) and (ATimeoutMs <> INFINITE) then
    LDeadline := Now + (ATimeoutMs / MSecsPerDay);

  while True do
  begin
    FLock.Enter;
    try
      if FItems.Count > 0 then
      begin
        AItem := FItems[0];
        FItems.Delete(0);
        if FItems.Count = 0 then
          FNotEmpty.ResetEvent;
        Exit(True);
      end;
      // BUG-283: compute remaining ms as Double to avoid Cardinal wraparound.
      if ATimeoutMs = 0 then
        Exit(False);
      if ATimeoutMs <> INFINITE then
      begin
        LRemainingMs := (LDeadline - Now) * MSecsPerDay;
        if LRemainingMs <= 0 then
          Exit(False);
      end;
    finally
      FLock.Leave;
    end;

    if ATimeoutMs = INFINITE then
      FNotEmpty.WaitFor(INFINITE)
    else
      FNotEmpty.WaitFor(Cardinal(Round(LRemainingMs)));
  end;
end;

function TBlockingQueueBase<T>.Peek: T;
begin
  if not TryPeek(Result) then
    raise ECollectionException.Create('Queue is empty');
end;

function TBlockingQueueBase<T>.TryPeek(out AItem: T): Boolean;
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

procedure TBlockingQueueBase<T>.Clear;
begin
  FLock.Enter;
  try
    FItems.Clear;
    FNotEmpty.ResetEvent;
  finally
    FLock.Leave;
  end;
end;

function TBlockingQueueBase<T>.Count: Integer;
begin
  FLock.Enter;
  try
    Result := FItems.Count;
  finally
    FLock.Leave;
  end;
end;

function TBlockingQueueBase<T>.IsEmpty: Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.Count = 0;
  finally
    FLock.Leave;
  end;
end;

function TBlockingQueueBase<T>.IsFull: Boolean;
begin
  FLock.Enter;
  try
    Result := (FMaxSize > 0) and (FItems.Count >= FMaxSize);
  finally
    FLock.Leave;
  end;
end;

end.

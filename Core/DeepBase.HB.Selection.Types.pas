{ ============================================================================
  DeepBase.HB.Selection.Types - Stable Selection Model & Execution Scope (US-08)
  
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Provides stable object-scoped selection sets, focus vs checked
               separation, range selection, hidden selection tracking, and
               immutable execution scope snapshots with undo receipts.
  ============================================================================ }

unit DeepBase.HB.Selection.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.DateUtils,
  System.Generics.Collections,
  DeepBase.EHAI.Types;

type
  /// <summary>
  /// Exception raised when an invalid or disguised scope key is encountered.
  /// </summary>
  EHbInvalidScopeKeyException = class(Exception);

  /// <summary>
  /// Stable object scope identity key. View indices must never be disguised as object keys.
  /// </summary>
  THbScopeKey = record
  private
    // 段编码：长度前缀 + 原文。段内出现任何字符（含分隔符本身）都不会与相邻段
    // 混淆，因此「结构身份」与「集合键」由同一份编码派生，不可能各自漂移。
    class function EncodeSegment(const AValue: string): string; static;
  public
    ScopeRef: string;
    DataSourceRef: string;
    ObjectRef: string;
    Version: Int64;

    class function Create(const AScopeRef, ADataSourceRef, AObjectRef: string; AVersion: Int64 = 1): THbScopeKey; static;
    class function FromRowIndexDisguised(AIndex: Integer): THbScopeKey; static;
    function IsValid: Boolean;

    /// <summary>
    /// Canonical collection key for the record's four identity fields. Injective:
    /// two different structural identities can never share a KeyString, and two
    /// equal identities always share one.
    /// </summary>
    function KeyString: string;

    class operator Equal(const A, B: THbScopeKey): Boolean;
    class operator NotEqual(const A, B: THbScopeKey): Boolean;
  end;

  /// <summary>
  /// Scope boundary target for Select-All and Invert operations.
  /// </summary>
  THbSelectAllScope = (
    sasVisible,    // Only currently visible / filtered records
    sasLoaded,     // All loaded records in the current client cache
    sasAllSource   // Entire remote or full source dataset
  );

  /// <summary>
  /// Retention policy when switching active context/account/scope.
  /// </summary>
  THbScopeSwitchPolicy = (
    sspClear,      // Clear all checked items on scope switch (default)
    sspRetain      // Retain checked items across scope switch
  );

  /// <summary>
  /// Status of an execution receipt for batch operations.
  /// </summary>
  THbExecutionReceiptStatus = (
    ersSuccess,
    ersPartialSuccess,
    ersFailed,
    ersNotExecuted,
    ersExpiredUndo
  );

  /// <summary>
  /// Immutable execution scope snapshot interface.
  /// </summary>
  IHbExecutionScopeSnapshot = interface
    ['{8E1A3C45-6B7D-4F8A-9012-3C4D5E6F7A8B}']
    function GetContextRef: string;
    function GetCreatedAt: TDateTime;
    function GetCreatedAtUtc: TEhaiUtc;
    function GetKeys: TArray<THbScopeKey>;
    function GetCount: Integer;
    function ContainsKey(const AKey: THbScopeKey): Boolean;

    property ContextRef: string read GetContextRef;
    property CreatedAt: TDateTime read GetCreatedAt;
    property CreatedAtUtc: TEhaiUtc read GetCreatedAtUtc;
    property Keys: TArray<THbScopeKey> read GetKeys;
    property Count: Integer read GetCount;
  end;

  /// <summary>
  /// Immutable snapshot concrete implementation.
  /// </summary>
  THbExecutionScopeSnapshot = class(TInterfacedObject, IHbExecutionScopeSnapshot)
  private
    FContextRef: string;
    FCreatedAtUtc: TEhaiUtc;
    FKeys: TArray<THbScopeKey>;
    FKeySet: TDictionary<string, Boolean>;
  public
    constructor Create(const AContextRef: string; const AKeys: TArray<THbScopeKey>); overload;
    constructor Create(const AContextRef: string; const AKeys: TArray<THbScopeKey>;
      const ACreatedAtUtc: TEhaiUtc); overload;
    destructor Destroy; override;

    function GetContextRef: string;
    function GetCreatedAt: TDateTime;
    function GetCreatedAtUtc: TEhaiUtc;
    function GetKeys: TArray<THbScopeKey>;
    function GetCount: Integer;
    function ContainsKey(const AKey: THbScopeKey): Boolean;
  end;

  /// <summary>
  /// Execution receipt carrying execution status and undo token.
  /// </summary>
  THbExecutionReceipt = record
    SnapshotContextRef: string;
    Status: THbExecutionReceiptStatus;
    Message: string;
    UndoRef: string;
    Timestamp: TDateTime;
    TimestampUtc: TEhaiUtc;
    ProcessedCount: Integer;
    TotalCount: Integer;
  end;

  /// <summary>
  /// Selection manager separating cursor focus from checked set, supporting
  /// stable key tracking, hidden counts, and immutable snapshots.
  /// </summary>
  THbSelectionManager = class
  private
    FCurrentScopeRef: string;
    FFocusedIndex: Integer;
    FFocusedKey: THbScopeKey;
    FHasFocus: Boolean;
    FCheckedMap: TDictionary<string, THbScopeKey>;
    FVisibleKeys: TList<THbScopeKey>;
    FLoadedKeys: TList<THbScopeKey>;
    FTotalSourceCount: Integer;
    FOnChange: TNotifyEvent;

    procedure DoChange;
  public
    constructor Create(const AInitialScopeRef: string = 'default');
    destructor Destroy; override;

    // Focus Management (Separated from Checked State)
    procedure SetFocus(AIndex: Integer; const AKey: THbScopeKey);
    procedure ClearFocus;
    function HasFocus: Boolean;
    property FocusedIndex: Integer read FFocusedIndex;
    property FocusedKey: THbScopeKey read FFocusedKey;

    // Checked Management (Stable Key Tracking)
    procedure ToggleChecked(const AKey: THbScopeKey);
    procedure SetChecked(const AKey: THbScopeKey; AChecked: Boolean);
    function IsChecked(const AKey: THbScopeKey): Boolean;
    procedure ClearChecked;

    // Range & Batch Operations
    procedure SelectRange(AFromIndex, AToIndex: Integer; const AKeys: TArray<THbScopeKey>; AAppend: Boolean = False);
    procedure SelectAll(AScope: THbSelectAllScope);
    procedure DeselectAll;
    procedure InvertSelection(AScope: THbSelectAllScope);

    // Visible / Loaded Context Synchronizers
    procedure SetVisibleKeys(const AKeys: TArray<THbScopeKey>);
    procedure SetLoadedKeys(const AKeys: TArray<THbScopeKey>);
    procedure SetTotalSourceCount(ACount: Integer);

    // Scope / Account Switching
    procedure SwitchScope(const ANewScopeRef: string; APolicy: THbScopeSwitchPolicy);
    property CurrentScopeRef: string read FCurrentScopeRef;

    // Counts & Stats
    function TotalSelectedCount: Integer;
    function VisibleSelectedCount: Integer;
    function HiddenSelectedCount: Integer;
    function GetCheckedKeys: TArray<THbScopeKey>;

    // Execution Scope Snapshot & Receipts
    function CreateExecutionSnapshot(const AContextRef: string): IHbExecutionScopeSnapshot; overload;
    function CreateExecutionSnapshot(const AContextRef: string;
      const ACreatedAtUtc: TEhaiUtc): IHbExecutionScopeSnapshot; overload;
    function CreateReceipt(const ASnapshot: IHbExecutionScopeSnapshot;
      AStatus: THbExecutionReceiptStatus; const AMessage: string;
      const AUndoRef: string = ''): THbExecutionReceipt; overload;
    function CreateReceipt(const ASnapshot: IHbExecutionScopeSnapshot;
      AStatus: THbExecutionReceiptStatus; const AMessage: string;
      AActualProcessedCount: Integer; const ATimestampUtc: TEhaiUtc;
      const AUndoRef: string = ''): THbExecutionReceipt; overload;

    property OnChange: TNotifyEvent read FOnChange write FOnChange;
  end;

implementation

{ THbScopeKey }

class function THbScopeKey.Create(const AScopeRef, ADataSourceRef, AObjectRef: string;
  AVersion: Int64): THbScopeKey;
begin
  if Trim(AObjectRef) = '' then
    raise EHbInvalidScopeKeyException.Create('ScopeKey ObjectRef cannot be empty.');
  Result.ScopeRef := AScopeRef;
  Result.DataSourceRef := ADataSourceRef;
  Result.ObjectRef := AObjectRef;
  Result.Version := AVersion;
end;

class function THbScopeKey.FromRowIndexDisguised(AIndex: Integer): THbScopeKey;
begin
  // Specifically forbids and rejects using raw row index as object ID
  raise EHbInvalidScopeKeyException.CreateFmt(
    'Disguising row index %d as object ID is rejected. A valid ObjectRef must be provided.', [AIndex]);
end;

function THbScopeKey.IsValid: Boolean;
begin
  Result := (Trim(ObjectRef) <> '');
end;

class function THbScopeKey.EncodeSegment(const AValue: string): string;
begin
  Result := IntToStr(Length(AValue)) + ':' + AValue;
end;

function THbScopeKey.KeyString: string;
begin
  Result := EncodeSegment(ScopeRef) + EncodeSegment(DataSourceRef) +
            EncodeSegment(ObjectRef) + 'v' + IntToStr(Version);
end;

class operator THbScopeKey.Equal(const A, B: THbScopeKey): Boolean;
begin
  Result := (A.ScopeRef = B.ScopeRef) and
            (A.DataSourceRef = B.DataSourceRef) and
            (A.ObjectRef = B.ObjectRef) and
            (A.Version = B.Version);
end;

class operator THbScopeKey.NotEqual(const A, B: THbScopeKey): Boolean;
begin
  Result := not (A = B);
end;

{ THbExecutionScopeSnapshot }

constructor THbExecutionScopeSnapshot.Create(const AContextRef: string;
  const AKeys: TArray<THbScopeKey>);
begin
  Create(AContextRef, AKeys, TEhaiUtc.Unset);
end;

constructor THbExecutionScopeSnapshot.Create(const AContextRef: string;
  const AKeys: TArray<THbScopeKey>; const ACreatedAtUtc: TEhaiUtc);
var
  K: THbScopeKey;
begin
  inherited Create;
  FContextRef := AContextRef;
  FCreatedAtUtc := ACreatedAtUtc;
  FKeys := Copy(AKeys); // Defensive immutable copy
  FKeySet := TDictionary<string, Boolean>.Create;
  for K in FKeys do
    FKeySet.AddOrSetValue(K.KeyString, True);
end;

destructor THbExecutionScopeSnapshot.Destroy;
begin
  FKeySet.Free;
  inherited;
end;

function THbExecutionScopeSnapshot.GetContextRef: string;
begin
  Result := FContextRef;
end;

function THbExecutionScopeSnapshot.GetCreatedAt: TDateTime;
begin
  Result := FCreatedAtUtc.ToUtcDateTime;
end;

function THbExecutionScopeSnapshot.GetCreatedAtUtc: TEhaiUtc;
begin
  Result := FCreatedAtUtc;
end;

function THbExecutionScopeSnapshot.GetKeys: TArray<THbScopeKey>;
begin
  Result := Copy(FKeys); // Defensive return
end;

function THbExecutionScopeSnapshot.GetCount: Integer;
begin
  Result := Length(FKeys);
end;

function THbExecutionScopeSnapshot.ContainsKey(const AKey: THbScopeKey): Boolean;
begin
  Result := Assigned(FKeySet) and FKeySet.ContainsKey(AKey.KeyString);
end;

{ THbSelectionManager }

constructor THbSelectionManager.Create(const AInitialScopeRef: string);
begin
  inherited Create;
  FCurrentScopeRef := AInitialScopeRef;
  FFocusedIndex := -1;
  FFocusedKey := Default(THbScopeKey);
  FHasFocus := False;
  FCheckedMap := TDictionary<string, THbScopeKey>.Create;
  FVisibleKeys := TList<THbScopeKey>.Create;
  FLoadedKeys := TList<THbScopeKey>.Create;
  FTotalSourceCount := 0;
end;

destructor THbSelectionManager.Destroy;
begin
  FCheckedMap.Free;
  FVisibleKeys.Free;
  FLoadedKeys.Free;
  inherited;
end;

procedure THbSelectionManager.DoChange;
begin
  if Assigned(FOnChange) then
    FOnChange(Self);
end;

procedure THbSelectionManager.SetFocus(AIndex: Integer; const AKey: THbScopeKey);
begin
  FFocusedIndex := AIndex;
  FFocusedKey := AKey;
  FHasFocus := True;
  DoChange;
end;

procedure THbSelectionManager.ClearFocus;
begin
  FFocusedIndex := -1;
  FFocusedKey := Default(THbScopeKey);
  FHasFocus := False;
  DoChange;
end;

function THbSelectionManager.HasFocus: Boolean;
begin
  Result := FHasFocus;
end;

procedure THbSelectionManager.ToggleChecked(const AKey: THbScopeKey);
var
  KS: string;
begin
  if not AKey.IsValid then
    raise EHbInvalidScopeKeyException.Create('Cannot toggle invalid scope key.');
  KS := AKey.KeyString;
  if FCheckedMap.ContainsKey(KS) then
    FCheckedMap.Remove(KS)
  else
    FCheckedMap.Add(KS, AKey);
  DoChange;
end;

procedure THbSelectionManager.SetChecked(const AKey: THbScopeKey; AChecked: Boolean);
var
  KS: string;
begin
  if not AKey.IsValid then
    raise EHbInvalidScopeKeyException.Create('Cannot set checked on invalid scope key.');
  KS := AKey.KeyString;
  if AChecked then
    FCheckedMap.AddOrSetValue(KS, AKey)
  else
    FCheckedMap.Remove(KS);
  DoChange;
end;

function THbSelectionManager.IsChecked(const AKey: THbScopeKey): Boolean;
begin
  if not AKey.IsValid then
    Exit(False);
  Result := FCheckedMap.ContainsKey(AKey.KeyString);
end;

procedure THbSelectionManager.ClearChecked;
begin
  if FCheckedMap.Count > 0 then
  begin
    FCheckedMap.Clear;
    DoChange;
  end;
end;

procedure THbSelectionManager.SelectRange(AFromIndex, AToIndex: Integer;
  const AKeys: TArray<THbScopeKey>; AAppend: Boolean);
var
  LowIdx, HighIdx, I: Integer;
begin
  if not AAppend then
    FCheckedMap.Clear;

  LowIdx := Min(AFromIndex, AToIndex);
  HighIdx := Max(AFromIndex, AToIndex);

  LowIdx := Max(0, LowIdx);
  HighIdx := Min(High(AKeys), HighIdx);

  for I := LowIdx to HighIdx do
  begin
    if AKeys[I].IsValid then
      FCheckedMap.AddOrSetValue(AKeys[I].KeyString, AKeys[I]);
  end;
  DoChange;
end;

procedure THbSelectionManager.SelectAll(AScope: THbSelectAllScope);
var
  K: THbScopeKey;
begin
  case AScope of
    sasVisible:
    begin
      for K in FVisibleKeys do
      begin
        if K.IsValid then
          FCheckedMap.AddOrSetValue(K.KeyString, K);
      end;
    end;

    sasLoaded, sasAllSource:
    begin
      for K in FLoadedKeys do
      begin
        if K.IsValid then
          FCheckedMap.AddOrSetValue(K.KeyString, K);
      end;
    end;
  end;
  DoChange;
end;

procedure THbSelectionManager.DeselectAll;
begin
  ClearChecked;
end;

procedure THbSelectionManager.InvertSelection(AScope: THbSelectAllScope);
var
  K: THbScopeKey;
  TargetList: TList<THbScopeKey>;
begin
  if AScope = sasVisible then
    TargetList := FVisibleKeys
  else
    TargetList := FLoadedKeys;

  for K in TargetList do
  begin
    if K.IsValid then
    begin
      if FCheckedMap.ContainsKey(K.KeyString) then
        FCheckedMap.Remove(K.KeyString)
      else
        FCheckedMap.Add(K.KeyString, K);
    end;
  end;
  DoChange;
end;

procedure THbSelectionManager.SetVisibleKeys(const AKeys: TArray<THbScopeKey>);
var
  K: THbScopeKey;
begin
  FVisibleKeys.Clear;
  for K in AKeys do
    // 没有对象身份的行不参与选择：勾选、全选与可见计数都必须按身份走。
    if K.IsValid then
      FVisibleKeys.Add(K);
  DoChange;
end;

procedure THbSelectionManager.SetLoadedKeys(const AKeys: TArray<THbScopeKey>);
var
  K: THbScopeKey;
begin
  FLoadedKeys.Clear;
  for K in AKeys do
    if K.IsValid then
      FLoadedKeys.Add(K);
  DoChange;
end;

procedure THbSelectionManager.SetTotalSourceCount(ACount: Integer);
begin
  FTotalSourceCount := Max(0, ACount);
  DoChange;
end;

procedure THbSelectionManager.SwitchScope(const ANewScopeRef: string;
  APolicy: THbScopeSwitchPolicy);
begin
  FCurrentScopeRef := ANewScopeRef;
  ClearFocus;
  if APolicy = sspClear then
    ClearChecked;
  DoChange;
end;

function THbSelectionManager.TotalSelectedCount: Integer;
begin
  Result := FCheckedMap.Count;
end;

function THbSelectionManager.VisibleSelectedCount: Integer;
var
  K: THbScopeKey;
  Cnt: Integer;
begin
  if FCheckedMap.Count = 0 then
    Exit(0);
  Cnt := 0;
  for K in FVisibleKeys do
  begin
    if FCheckedMap.ContainsKey(K.KeyString) then
      Inc(Cnt);
  end;
  Result := Cnt;
end;

function THbSelectionManager.HiddenSelectedCount: Integer;
begin
  Result := Max(0, TotalSelectedCount - VisibleSelectedCount);
end;

function THbSelectionManager.GetCheckedKeys: TArray<THbScopeKey>;
var
  Arr: TArray<THbScopeKey>;
  Pair: TPair<string, THbScopeKey>;
  Idx: Integer;
begin
  SetLength(Arr, FCheckedMap.Count);
  Idx := 0;
  for Pair in FCheckedMap do
  begin
    Arr[Idx] := Pair.Value;
    Inc(Idx);
  end;
  Result := Arr;
end;

function THbSelectionManager.CreateExecutionSnapshot(const AContextRef: string): IHbExecutionScopeSnapshot;
begin
  Result := CreateExecutionSnapshot(AContextRef, TEhaiUtc.Unset);
end;

function THbSelectionManager.CreateExecutionSnapshot(const AContextRef: string;
  const ACreatedAtUtc: TEhaiUtc): IHbExecutionScopeSnapshot;
begin
  Result := THbExecutionScopeSnapshot.Create(AContextRef, GetCheckedKeys, ACreatedAtUtc);
end;

function THbSelectionManager.CreateReceipt(const ASnapshot: IHbExecutionScopeSnapshot;
  AStatus: THbExecutionReceiptStatus; const AMessage: string;
  const AUndoRef: string): THbExecutionReceipt;
var
  LProcessed: Integer;
begin
  if AStatus = ersPartialSuccess then
    raise EArgumentException.Create(
      'THbSelectionManager.CreateReceipt(ersPartialSuccess) requires explicit AActualProcessedCount.');
  if Assigned(ASnapshot) and (AStatus = ersSuccess) then
    LProcessed := ASnapshot.Count
  else
    LProcessed := 0;
  Result := CreateReceipt(ASnapshot, AStatus, AMessage, LProcessed, TEhaiUtc.Unset, AUndoRef);
end;

function THbSelectionManager.CreateReceipt(const ASnapshot: IHbExecutionScopeSnapshot;
  AStatus: THbExecutionReceiptStatus; const AMessage: string;
  AActualProcessedCount: Integer; const ATimestampUtc: TEhaiUtc;
  const AUndoRef: string): THbExecutionReceipt;
begin
  Result := Default(THbExecutionReceipt);
  if Assigned(ASnapshot) then
  begin
    Result.SnapshotContextRef := ASnapshot.ContextRef;
    Result.TotalCount := ASnapshot.Count;
    Result.ProcessedCount := EnsureRange(AActualProcessedCount, 0, ASnapshot.Count);
  end
  else
  begin
    Result.SnapshotContextRef := '';
    Result.TotalCount := 0;
    Result.ProcessedCount := 0;
  end;
  Result.Status := AStatus;
  Result.Message := AMessage;
  Result.UndoRef := AUndoRef;
  Result.TimestampUtc := ATimestampUtc;
  Result.Timestamp := ATimestampUtc.ToUtcDateTime;
end;

end.

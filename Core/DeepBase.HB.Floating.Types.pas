{ ============================================================================
  DeepBase.HB.Floating.Types - Non-Visual Floating Window Strategy & Scope (US-06)
  
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Multi-instance floating window scope keys, capacity enforcement,
               LRU eviction, pin protection, and follow-target rebinding.
  ============================================================================ }

unit DeepBase.HB.Floating.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.DateUtils,
  System.Generics.Collections;

type
  /// <summary>
  /// Exception raised when floating window capacity is exceeded and policy is to reject.
  /// </summary>
  EHbFloatingCapacityException = class(Exception);

  /// <summary>
  /// Exception raised when an invalid floating window key or state is passed.
  /// </summary>
  EHbFloatingException = class(Exception);

  /// <summary>
  /// Stable composite scope key for floating window reuse.
  /// Cross-account windows never alias even with matching ObjectIds.
  /// </summary>
  THbFloatingScopeKey = record
    AppId: string;
    AccountId: string;
    DataSourceId: string;
    ObjectId: string;

    class function Create(const AAppId, AAccountId, ADataSourceId, AObjectId: string): THbFloatingScopeKey; static;
    function KeyString: string;
    function IsValid: Boolean;

    class operator Equal(const A, B: THbFloatingScopeKey): Boolean;
    class operator NotEqual(const A, B: THbFloatingScopeKey): Boolean;
  end;

  /// <summary>
  /// Strategy when floating window capacity is exceeded.
  /// </summary>
  THbCapacityExceededAction = (
    ceaReplaceLRUUnpinned,  // Evict least-recently-used unpinned window
    ceaReject               // Reject creation and raise exception
  );

  THbFloatingAnchor = (
    faNone,
    faTopLeft,
    faTopRight,
    faBottomLeft,
    faBottomRight,
    faCenter
  );

  /// <summary>
  /// Extended Win32 behavior options for THbFloatingForm.
  /// Opacity is pinned to Win32 raw Alpha Byte [102..255] (default 255).
  /// </summary>
  THbFloatingOptions = record
    Topmost: Boolean;
    Opacity: Byte;
    ClickThrough: Boolean;
    NoActivate: Boolean;
    Anchor: THbFloatingAnchor;
    AnchorOffsetDip: TPoint;

    class function DefaultOptions: THbFloatingOptions; static;
    class function PercentToAlpha(APercent: Integer): Byte; static;
    class function NormalizeAlpha(AAlpha: Byte): Byte; static;
  end;

  /// <summary>
  /// Capacity and small-screen viewport policy. AXIS 271: normally 3, <=1366x768 is 2.
  /// Hosts can opt into Unlimited mode or legacy RaiseOnExceeded behavior.
  /// </summary>
  THbFloatingCapacityPolicy = record
    NormalCapacity: Integer;
    SmallScreenCapacity: Integer;
    SmallScreenWidth: Integer;
    SmallScreenHeight: Integer;
    ActionOnExceeded: THbCapacityExceededAction;
    Unlimited: Boolean;
    RaiseOnExceeded: Boolean;

    class function DefaultPolicy: THbFloatingCapacityPolicy; static;
    class function UnlimitedPolicy(ARaiseOnExceeded: Boolean = False): THbFloatingCapacityPolicy; static;
    function GetEffectiveCapacity(AScreenW, AScreenH: Integer): Integer;
  end;

  /// <summary>
  /// Snapshot state of a managed floating window instance.
  /// </summary>
  THbFloatingWindowState = record
    Key: THbFloatingScopeKey;
    Title: string;
    IsPinned: Boolean;
    LastActiveTime: TDateTime;
    LastActiveTick: Int64;
    Left: Integer;
    Top: Integer;
    Width: Integer;
    Height: Integer;
    DPI: Integer;
    IsFollowTarget: Boolean;
  end;

  /// <summary>
  /// Non-visual manager / registry for floating window scope keys, capacity,
  /// pinning, LRU tracking, and following.
  /// </summary>
  THbFloatingScopeRegistry = class
  private
    FWindows: TDictionary<string, THbFloatingWindowState>;
    FPolicy: THbFloatingCapacityPolicy;
    FScreenWidth: Integer;
    FScreenHeight: Integer;
    FSequenceCounter: Int64;
  public
    constructor Create(const APolicy: THbFloatingCapacityPolicy;
      AScreenWidth: Integer = 1920; AScreenHeight: Integer = 1080);
    destructor Destroy; override;

    function TryGetWindow(const AKey: THbFloatingScopeKey; out AState: THbFloatingWindowState): Boolean;
    function RegisterOrReuse(const AKey: THbFloatingScopeKey; const ATitle: string;
      out AReused: Boolean; out AEvictedKey: THbFloatingScopeKey): Boolean;
    procedure UnregisterWindow(const AKey: THbFloatingScopeKey);

    procedure SetPinned(const AKey: THbFloatingScopeKey; APinned: Boolean);
    procedure TouchActive(const AKey: THbFloatingScopeKey);
    procedure UpdateBounds(const AKey: THbFloatingScopeKey; ALeft, ATop, AWidth, AHeight, ADPI: Integer);
    procedure RebindTarget(const AOldKey, ANewKey: THbFloatingScopeKey; const ANewTitle: string);

    function FindLRUUnpinned(out AKey: THbFloatingScopeKey): Boolean;
    function GetOpenWindows: TArray<THbFloatingWindowState>;
    function GetOpenCount: Integer;
    function GetPinnedCount: Integer;

    procedure SetScreenDimensions(AWidth, AHeight: Integer);
    property Policy: THbFloatingCapacityPolicy read FPolicy write FPolicy;
    property ScreenWidth: Integer read FScreenWidth write FScreenWidth;
    property ScreenHeight: Integer read FScreenHeight write FScreenHeight;
  end;

implementation

{ THbFloatingScopeKey }

class function THbFloatingScopeKey.Create(const AAppId, AAccountId, ADataSourceId,
  AObjectId: string): THbFloatingScopeKey;
begin
  if Trim(AObjectId) = '' then
    raise EHbFloatingException.Create('FloatingScopeKey ObjectId cannot be empty.');
  Result.AppId := AAppId;
  Result.AccountId := AAccountId;
  Result.DataSourceId := ADataSourceId;
  Result.ObjectId := AObjectId;
end;

function THbFloatingScopeKey.KeyString: string;
begin
  Result := Format('%d:%s:%d:%s:%d:%s:%d:%s', [
    Length(AppId), AppId,
    Length(AccountId), AccountId,
    Length(DataSourceId), DataSourceId,
    Length(ObjectId), ObjectId
  ]);
end;

function THbFloatingScopeKey.IsValid: Boolean;
begin
  Result := (Trim(ObjectId) <> '');
end;

class operator THbFloatingScopeKey.Equal(const A, B: THbFloatingScopeKey): Boolean;
begin
  Result := (A.AppId = B.AppId) and
            (A.AccountId = B.AccountId) and
            (A.DataSourceId = B.DataSourceId) and
            (A.ObjectId = B.ObjectId);
end;

class operator THbFloatingScopeKey.NotEqual(const A, B: THbFloatingScopeKey): Boolean;
begin
  Result := not (A = B);
end;

{ THbFloatingOptions }

class function THbFloatingOptions.DefaultOptions: THbFloatingOptions;
begin
  Result.Topmost := False;
  Result.Opacity := 255;
  Result.ClickThrough := False;
  Result.NoActivate := False;
  Result.Anchor := faNone;
  Result.AnchorOffsetDip := Point(0, 0);
end;

class function THbFloatingOptions.PercentToAlpha(APercent: Integer): Byte;
var
  Clamped: Integer;
begin
  Clamped := EnsureRange(APercent, 40, 100);
  Result := Byte(EnsureRange(Round(Clamped * 255.0 / 100.0), 102, 255));
end;

class function THbFloatingOptions.NormalizeAlpha(AAlpha: Byte): Byte;
begin
  if AAlpha = 0 then
    Exit(255);
  Result := Byte(EnsureRange(AAlpha, 102, 255));
end;

{ THbFloatingCapacityPolicy }

class function THbFloatingCapacityPolicy.DefaultPolicy: THbFloatingCapacityPolicy;
begin
  Result.NormalCapacity := 3;
  Result.SmallScreenCapacity := 2;
  Result.SmallScreenWidth := 1366;
  Result.SmallScreenHeight := 768;
  Result.ActionOnExceeded := ceaReplaceLRUUnpinned;
  Result.Unlimited := False;
  Result.RaiseOnExceeded := False;
end;

class function THbFloatingCapacityPolicy.UnlimitedPolicy(ARaiseOnExceeded: Boolean): THbFloatingCapacityPolicy;
begin
  Result := DefaultPolicy;
  Result.NormalCapacity := 0;
  Result.SmallScreenCapacity := 0;
  Result.Unlimited := True;
  Result.RaiseOnExceeded := ARaiseOnExceeded;
end;

function THbFloatingCapacityPolicy.GetEffectiveCapacity(AScreenW, AScreenH: Integer): Integer;
begin
  if Unlimited then
    Exit(High(Integer));
  if (AScreenW <= SmallScreenWidth) or (AScreenH <= SmallScreenHeight) then
    Result := SmallScreenCapacity
  else
    Result := NormalCapacity;
end;

{ THbFloatingScopeRegistry }

constructor THbFloatingScopeRegistry.Create(const APolicy: THbFloatingCapacityPolicy;
  AScreenWidth, AScreenHeight: Integer);
begin
  inherited Create;
  FPolicy := APolicy;
  FScreenWidth := AScreenWidth;
  FScreenHeight := AScreenHeight;
  FWindows := TDictionary<string, THbFloatingWindowState>.Create;
end;

destructor THbFloatingScopeRegistry.Destroy;
begin
  FWindows.Free;
  inherited;
end;

function THbFloatingScopeRegistry.TryGetWindow(const AKey: THbFloatingScopeKey;
  out AState: THbFloatingWindowState): Boolean;
begin
  Result := FWindows.TryGetValue(AKey.KeyString, AState);
end;

function THbFloatingScopeRegistry.FindLRUUnpinned(out AKey: THbFloatingScopeKey): Boolean;
var
  Pair: TPair<string, THbFloatingWindowState>;
  OldestTick: Int64;
  Found: Boolean;
begin
  Found := False;
  OldestTick := High(Int64);
  AKey := Default(THbFloatingScopeKey);

  for Pair in FWindows do
  begin
    if not Pair.Value.IsPinned then
    begin
      if (not Found) or (Pair.Value.LastActiveTick < OldestTick) then
      begin
        OldestTick := Pair.Value.LastActiveTick;
        AKey := Pair.Value.Key;
        Found := True;
      end;
    end;
  end;
  Result := Found;
end;

function THbFloatingScopeRegistry.RegisterOrReuse(const AKey: THbFloatingScopeKey;
  const ATitle: string; out AReused: Boolean; out AEvictedKey: THbFloatingScopeKey): Boolean;
var
  Existing: THbFloatingWindowState;
  Capacity: Integer;
  LRUKey: THbFloatingScopeKey;
  NewState: THbFloatingWindowState;
begin
  AReused := False;
  AEvictedKey := Default(THbFloatingScopeKey);

  if not AKey.IsValid then
    raise EHbFloatingException.Create('Invalid floating scope key.');

  // Check reuse
  if FWindows.TryGetValue(AKey.KeyString, Existing) then
  begin
    Existing.LastActiveTime := Now;
    Inc(FSequenceCounter);
    Existing.LastActiveTick := FSequenceCounter;
    if ATitle <> '' then
      Existing.Title := ATitle;
    FWindows.AddOrSetValue(AKey.KeyString, Existing);
    AReused := True;
    Exit(True);
  end;

  Capacity := FPolicy.GetEffectiveCapacity(FScreenWidth, FScreenHeight);

  // Check capacity
  if (not FPolicy.Unlimited) and (FWindows.Count >= Capacity) then
  begin
    case FPolicy.ActionOnExceeded of
      ceaReject:
      begin
        if FPolicy.RaiseOnExceeded then
          raise EHbFloatingCapacityException.CreateFmt(
            'Floating window capacity of %d reached; request rejected.', [Capacity]);
        Exit(False);
      end;

      ceaReplaceLRUUnpinned:
      begin
        if not FindLRUUnpinned(LRUKey) then
        begin
          // All existing windows are pinned! Pinning does not grant extra capacity.
          if FPolicy.RaiseOnExceeded then
            raise EHbFloatingCapacityException.CreateFmt(
              'Cannot open window: all %d windows are pinned and capacity is exhausted.', [Capacity]);
          Exit(False);
        end;
        // Evict LRU unpinned window
        AEvictedKey := LRUKey;
        FWindows.Remove(LRUKey.KeyString);
      end;
    end;
  end;

  NewState := Default(THbFloatingWindowState);
  NewState.Key := AKey;
  NewState.Title := ATitle;
  NewState.IsPinned := False;
  NewState.LastActiveTime := Now;
  Inc(FSequenceCounter);
  NewState.LastActiveTick := FSequenceCounter;
  NewState.DPI := 96;
  NewState.Width := 480;
  NewState.Height := 360;

  FWindows.Add(AKey.KeyString, NewState);
  Result := True;
end;

procedure THbFloatingScopeRegistry.UnregisterWindow(const AKey: THbFloatingScopeKey);
begin
  FWindows.Remove(AKey.KeyString);
end;

procedure THbFloatingScopeRegistry.SetPinned(const AKey: THbFloatingScopeKey; APinned: Boolean);
var
  State: THbFloatingWindowState;
begin
  if FWindows.TryGetValue(AKey.KeyString, State) then
  begin
    State.IsPinned := APinned;
    FWindows.AddOrSetValue(AKey.KeyString, State);
  end;
end;

procedure THbFloatingScopeRegistry.TouchActive(const AKey: THbFloatingScopeKey);
var
  State: THbFloatingWindowState;
begin
  if FWindows.TryGetValue(AKey.KeyString, State) then
  begin
    State.LastActiveTime := Now;
    Inc(FSequenceCounter);
    State.LastActiveTick := FSequenceCounter;
    FWindows.AddOrSetValue(AKey.KeyString, State);
  end;
end;

procedure THbFloatingScopeRegistry.UpdateBounds(const AKey: THbFloatingScopeKey;
  ALeft, ATop, AWidth, AHeight, ADPI: Integer);
var
  State: THbFloatingWindowState;
begin
  if FWindows.TryGetValue(AKey.KeyString, State) then
  begin
    State.Left := ALeft;
    State.Top := ATop;
    State.Width := AWidth;
    State.Height := AHeight;
    State.DPI := ADPI;
    FWindows.AddOrSetValue(AKey.KeyString, State);
  end;
end;

procedure THbFloatingScopeRegistry.RebindTarget(const AOldKey, ANewKey: THbFloatingScopeKey;
  const ANewTitle: string);
var
  State, TargetState: THbFloatingWindowState;
  OldKeyStr, NewKeyStr: string;
begin
  if not ANewKey.IsValid then
    raise EHbFloatingException.Create('Invalid new target key for rebind.');

  OldKeyStr := AOldKey.KeyString;
  NewKeyStr := ANewKey.KeyString;

  if not FWindows.TryGetValue(OldKeyStr, State) then
    Exit;

  if FWindows.TryGetValue(NewKeyStr, TargetState) then
  begin
    // Target window already exists!
    // A rebinds to follow the existing target B.
    // The source window A is retired/closed.
    FWindows.Remove(OldKeyStr);

    // Update target window B's active timestamp, but preserve its existing pinned state!
    TargetState.LastActiveTime := Now;
    Inc(FSequenceCounter);
    TargetState.LastActiveTick := FSequenceCounter;
    if ANewTitle <> '' then
      TargetState.Title := ANewTitle;
    TargetState.IsFollowTarget := True;
    // Note: TargetState.IsPinned remains intact (preserves true if B was pinned)!
    FWindows.AddOrSetValue(NewKeyStr, TargetState);
  end
  else
  begin
    // Target does not exist yet: migrate source A to new key B
    FWindows.Remove(OldKeyStr);
    State.Key := ANewKey;
    if ANewTitle <> '' then
      State.Title := ANewTitle;
    State.LastActiveTime := Now;
    Inc(FSequenceCounter);
    State.LastActiveTick := FSequenceCounter;
    State.IsFollowTarget := True;
    FWindows.Add(NewKeyStr, State);
  end;
end;

function THbFloatingScopeRegistry.GetOpenWindows: TArray<THbFloatingWindowState>;
var
  Pair: TPair<string, THbFloatingWindowState>;
  Arr: TArray<THbFloatingWindowState>;
  Idx: Integer;
begin
  SetLength(Arr, FWindows.Count);
  Idx := 0;
  for Pair in FWindows do
  begin
    Arr[Idx] := Pair.Value;
    Inc(Idx);
  end;
  Result := Arr;
end;

function THbFloatingScopeRegistry.GetOpenCount: Integer;
begin
  Result := FWindows.Count;
end;

function THbFloatingScopeRegistry.GetPinnedCount: Integer;
var
  Pair: TPair<string, THbFloatingWindowState>;
  Cnt: Integer;
begin
  Cnt := 0;
  for Pair in FWindows do
  begin
    if Pair.Value.IsPinned then
      Inc(Cnt);
  end;
  Result := Cnt;
end;

procedure THbFloatingScopeRegistry.SetScreenDimensions(AWidth, AHeight: Integer);
begin
  FScreenWidth := AWidth;
  FScreenHeight := AHeight;
end;

end.

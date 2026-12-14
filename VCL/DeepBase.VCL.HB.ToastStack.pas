{ ============================================================================
  DeepBase.VCL.HB.ToastStack - Zero-Child-HWND Desktop Toast Stack Engine

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Non-focus-stealing desktop toast stack reusing THbSplashForm's
               zero-child-HWND GDI+ render kernel and THbMonitorGuardMath:
               - Max 3 concurrent visible toast windows in bottom-right stack
               - High-frequency burst coalescing ("+N 条相似通知")
               - High-severity (ssDanger) protection against low-severity eviction
               - Automatic modal yield via THbDialog / THbSplash hooks
  ============================================================================ }

unit DeepBase.VCL.HB.ToastStack;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.Generics.Collections,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Splash;

const
  HB_TOAST_MAX_VISIBLE = 3;

type
  THbToastItem = record
    ToastId: string;
    GroupKey: string;
    Title: string;
    Message: string;
    Severity: THbSplashSeverity;
    Actions: TArray<THbSplashAction>;
    DurationSec: Integer;
    CreatedTickMs: Int64;
    CoalescedCount: Integer;
    // WO-20261210-022 WP2/WP1 extensions (appended; Create defaults every field):
    SizePreset: THbSplashSizePreset;
    ShowLiveClock: Boolean;
    OnOpenMainClick: THbSplashOpenMainEvent;
    OpenMainHint: string; // default '打开主窗口' (WO-20261210-022 WP2)
    Anchor: THbSplashAnchor;
    FollowActiveMonitor: Boolean;
    class function Create(const ATitle, AMessage: string;
      ASeverity: THbSplashSeverity = ssInfo; ADurationSec: Integer = 5;
      const AGroupKey: string = ''): THbToastItem; static;
  end;

  /// <summary>
  /// Pure stack layout and burst-coalescing model for headless unit tests.
  /// High-severity protection: low-severity (ssInfo/ssWarn/ssSuccess) never evicts
  /// active ssDanger; incoming ssDanger preferentially replaces the oldest low-severity slot.
  /// </summary>
  THbToastStackModel = class
  private
    FItems: TList<THbToastItem>;
    FMaxVisible: Integer;
    FBurstWindowMs: Int64;
    FOverflowCoalescedCount: Integer;
    FSeq: Int64;
    function FindIndexById(const AToastId: string): Integer;
    function FindGroupIndex(const AGroupKey: string): Integer;
    function FindOldestLowSeverityIndex: Integer;
    function FindOldestIndex: Integer;
  public
    constructor Create(AMaxVisible: Integer = HB_TOAST_MAX_VISIBLE; ABurstWindowMs: Int64 = 1500);
    destructor Destroy; override;

    function Push(const AItem: THbToastItem; ANowTickMs: Int64): string;
    function Dismiss(const AToastId: string): Boolean;
    procedure Clear;
    function VisibleItems: TArray<THbToastItem>;
    function VisibleCount: Integer;
    function CoalescedOverflowCount: Integer;
    class function CoalescedSummaryText(ACount: Integer): string; static;
    class function ComputeStackSlots(const ASizesDip: TArray<TSize>;
      const AWorkarea: TRect; ADPI: Integer; AGapDip: Single = 10.0;
      AMarginDip: Single = 16.0): TArray<TRect>; static;
    class function ComputeStackSlotsForAnchor(const ASizesDip: TArray<TSize>;
      const AWorkarea: TRect; ADPI: Integer; AAnchor: THbSplashAnchor;
      AGapDip: Single = 10.0; AMarginDip: Single = 16.0): TArray<TRect>; static;
    class function AnchorGrowsUpward(AAnchor: THbSplashAnchor): Boolean; static;

    property MaxVisible: Integer read FMaxVisible;
    property BurstWindowMs: Int64 read FBurstWindowMs;
  end;

  /// <summary>
  /// VCL desktop toast stack host reusing THbSplashForm's zero-child-HWND painting
  /// and THbAnimationScheduler. Never steals focus (AllowActivate = False).
  /// </summary>
  /// <summary>WO-046 WP-3: per-slot last-shown content snapshot. A slot whose
  /// ToastId + content + anchor offset are all unchanged is skipped entirely
  /// by SyncVisualStack, so one toast arriving/leaving never re-shows (and
  /// therefore never flickers) the other visible slots.</summary>
  THbToastSlotSnapshot = record
    ToastId: string;
    Title: string;
    Message: string;
    Severity: THbSplashSeverity;
    CoalescedCount: Integer;
    ActionCount: Integer;
    DurationSec: Integer;
    SizePreset: THbSplashSizePreset;
    ShowLiveClock: Boolean;
    Anchor: THbSplashAnchor;
    OffsetDip: Single;
    function Matches(const AItem: THbToastItem; AOffsetDip: Single): Boolean;
  end;

  THbToastStack = class
  private
    class var FInstance: THbToastStack;
  private
    FModel: THbToastStackModel;
    FForms: TObjectList<THbSplashForm>;
    FActiveIds: TList<string>;
    FSlotSnapshots: TArray<THbToastSlotSnapshot>;
    FShowSplashCallCount: Integer;
    procedure EnsureSlotCapacity;
    procedure SyncVisualStack;
    procedure OnSlotAutoClosed(Sender: TObject);
    procedure OnSlotUserHide(Sender: TObject);
    procedure OnSlotActionClick(Sender: TObject; const AActionId: string);
    class function EnsureInstance: THbToastStack; static;
  public
    constructor Create;
    destructor Destroy; override;

    class function Push(const ATitle, AMessage: string;
      ASeverity: THbSplashSeverity = ssInfo; ADurationSec: Integer = 5;
      const AGroupKey: string = ''): string; static;
    class function PushItem(const AItem: THbToastItem): string; static;
    class procedure Dismiss(const AToastId: string); static;
    class procedure DismissAll; static;
    class procedure YieldForModal; static;
    class function ActiveWindowCount: Integer; static;
    class function ModelOrNil: THbToastStackModel; static;
    class procedure ReleaseInstance; static;
    /// <summary>WO-046 WP-3 regression counters (read-only test surface).</summary>
    class function InstanceForTest: THbToastStack; static;
    function ShowSplashCallCountForTest: Integer;
    function SlotFormForTest(AIndex: Integer): THbSplashForm;
    procedure SyncVisualStackForTest;
  end;

implementation

uses
  DeepBase.VCL.HB.Dialogs;

{ THbToastItem }

{ THbToastSlotSnapshot }

function THbToastSlotSnapshot.Matches(const AItem: THbToastItem; AOffsetDip: Single): Boolean;
begin
  Result :=
    (SameText(ToastId, AItem.ToastId)) and
    (Title = AItem.Title) and
    (Message = AItem.Message) and
    (Severity = AItem.Severity) and
    (CoalescedCount = AItem.CoalescedCount) and
    (ActionCount = Length(AItem.Actions)) and
    (DurationSec = AItem.DurationSec) and
    (SizePreset = AItem.SizePreset) and
    (ShowLiveClock = AItem.ShowLiveClock) and
    (Anchor = AItem.Anchor) and
    (Abs(OffsetDip - AOffsetDip) < 0.5);
end;

class function THbToastItem.Create(const ATitle, AMessage: string;
  ASeverity: THbSplashSeverity; ADurationSec: Integer; const AGroupKey: string): THbToastItem;
begin
  Result := Default(THbToastItem);
  Result.Title := ATitle;
  Result.Message := AMessage;
  Result.Severity := ASeverity;
  Result.DurationSec := Max(0, ADurationSec);
  Result.GroupKey := AGroupKey;
  Result.CoalescedCount := 0;
  Result.SizePreset := ssMedium;
  Result.ShowLiveClock := False;
  Result.OnOpenMainClick := nil;
  Result.OpenMainHint := '打开主窗口';
  Result.Anchor := saBottomRight;
  Result.FollowActiveMonitor := True;
end;

{ THbToastStackModel }

constructor THbToastStackModel.Create(AMaxVisible: Integer; ABurstWindowMs: Int64);
begin
  inherited Create;
  FMaxVisible := Max(1, AMaxVisible);
  FBurstWindowMs := Max(0, ABurstWindowMs);
  FItems := TList<THbToastItem>.Create;
  FOverflowCoalescedCount := 0;
  FSeq := 0;
end;

destructor THbToastStackModel.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

function THbToastStackModel.FindIndexById(const AToastId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
    if SameText(FItems[I].ToastId, AToastId) then
      Exit(I);
  Result := -1;
end;

function THbToastStackModel.FindGroupIndex(const AGroupKey: string): Integer;
var
  I: Integer;
begin
  if Trim(AGroupKey) = '' then
    Exit(-1);
  for I := 0 to FItems.Count - 1 do
    if SameText(FItems[I].GroupKey, AGroupKey) then
      Exit(I);
  Result := -1;
end;

function THbToastStackModel.FindOldestLowSeverityIndex: Integer;
var
  I: Integer;
  BestTick: Int64;
begin
  Result := -1;
  BestTick := High(Int64);
  for I := 0 to FItems.Count - 1 do
  begin
    if FItems[I].Severity < ssDanger then
    begin
      if (Result < 0) or (FItems[I].CreatedTickMs < BestTick) then
      begin
        BestTick := FItems[I].CreatedTickMs;
        Result := I;
      end;
    end;
  end;
end;

function THbToastStackModel.FindOldestIndex: Integer;
var
  I: Integer;
  BestTick: Int64;
begin
  Result := -1;
  BestTick := High(Int64);
  for I := 0 to FItems.Count - 1 do
  begin
    if (Result < 0) or (FItems[I].CreatedTickMs < BestTick) then
    begin
      BestTick := FItems[I].CreatedTickMs;
      Result := I;
    end;
  end;
end;

function THbToastStackModel.Push(const AItem: THbToastItem; ANowTickMs: Int64): string;
var
  Item, Existing: THbToastItem;
  GrpIdx, TargetIdx: Integer;
begin
  Item := AItem;
  Inc(FSeq);
  if Trim(Item.ToastId) = '' then
    Item.ToastId := Format('toast_%d', [FSeq]);
  Item.CreatedTickMs := ANowTickMs;
  Result := Item.ToastId;

  // 1. Burst/group coalescing into an active slot with matching GroupKey.
  GrpIdx := FindGroupIndex(Item.GroupKey);
  if (GrpIdx >= 0) and
     ((FItems.Count >= FMaxVisible) or ((ANowTickMs - FItems[GrpIdx].CreatedTickMs) <= FBurstWindowMs)) then
  begin
    Existing := FItems[GrpIdx];
    Inc(Existing.CoalescedCount);
    Inc(FOverflowCoalescedCount);
    if Item.Severity > Existing.Severity then
      Existing.Severity := Item.Severity;
    Existing.Title := Item.Title;
    Existing.Message := Item.Message;
    Existing.CreatedTickMs := ANowTickMs;
    if Item.DurationSec > 0 then
      Existing.DurationSec := Item.DurationSec;
    FItems[GrpIdx] := Existing;
    Exit(Existing.ToastId);
  end;

  // 2. Room available in stack.
  if FItems.Count < FMaxVisible then
  begin
    FItems.Add(Item);
    Exit(Item.ToastId);
  end;

  // 3. Stack full: high-severity protection rules.
  if Item.Severity = ssDanger then
  begin
    TargetIdx := FindOldestLowSeverityIndex;
    if TargetIdx >= 0 then
    begin
      // Incoming ssDanger preferentially evicts oldest low-severity slot.
      Inc(FOverflowCoalescedCount, 1 + FItems[TargetIdx].CoalescedCount);
      FItems[TargetIdx] := Item;
      Exit(Item.ToastId);
    end;
    // All active slots are already ssDanger: coalesce into oldest ssDanger slot.
    TargetIdx := FindOldestIndex;
    if TargetIdx >= 0 then
    begin
      Existing := FItems[TargetIdx];
      Inc(Existing.CoalescedCount);
      Inc(FOverflowCoalescedCount);
      Existing.Title := Item.Title;
      Existing.Message := Item.Message;
      Existing.CreatedTickMs := ANowTickMs;
      FItems[TargetIdx] := Existing;
      Exit(Existing.ToastId);
    end;
  end
  else
  begin
    // Low-severity must NEVER evict active ssDanger.
    TargetIdx := FindOldestLowSeverityIndex;
    if TargetIdx >= 0 then
    begin
      Existing := FItems[TargetIdx];
      Inc(Existing.CoalescedCount);
      Inc(FOverflowCoalescedCount);
      if Item.Severity > Existing.Severity then
        Existing.Severity := Item.Severity;
      Existing.Title := Item.Title;
      Existing.Message := Item.Message;
      Existing.CreatedTickMs := ANowTickMs;
      FItems[TargetIdx] := Existing;
      Exit(Existing.ToastId);
    end
    else
    begin
      // All slots hold ssDanger: drop/coalesce into overflow counter without touching ssDanger.
      Inc(FOverflowCoalescedCount);
      Exit('');
    end;
  end;
end;

function THbToastStackModel.Dismiss(const AToastId: string): Boolean;
var
  Idx: Integer;
begin
  Idx := FindIndexById(AToastId);
  if Idx < 0 then
    Exit(False);
  FItems.Delete(Idx);
  if FItems.Count = 0 then
    FOverflowCoalescedCount := 0;
  Result := True;
end;

procedure THbToastStackModel.Clear;
begin
  FItems.Clear;
  FOverflowCoalescedCount := 0;
end;

function THbToastStackModel.VisibleItems: TArray<THbToastItem>;
begin
  Result := FItems.ToArray;
end;

function THbToastStackModel.VisibleCount: Integer;
begin
  Result := FItems.Count;
end;

function THbToastStackModel.CoalescedOverflowCount: Integer;
begin
  Result := FOverflowCoalescedCount;
end;

class function THbToastStackModel.CoalescedSummaryText(ACount: Integer): string;
begin
  if ACount > 0 then
    Result := Format('+%d 条相似通知', [ACount])
  else
    Result := '';
end;

class function THbToastStackModel.ComputeStackSlots(const ASizesDip: TArray<TSize>;
  const AWorkarea: TRect; ADPI: Integer; AGapDip, AMarginDip: Single): TArray<TRect>;
begin
  // Historical behavior: bottom-right, growing upward.
  Result := ComputeStackSlotsForAnchor(ASizesDip, AWorkarea, ADPI, saBottomRight, AGapDip, AMarginDip);
end;

class function THbToastStackModel.AnchorGrowsUpward(AAnchor: THbSplashAnchor): Boolean;
begin
  Result := THbSplashForm.AnchorGrowsUpward(AAnchor);
end;

class function THbToastStackModel.ComputeStackSlotsForAnchor(const ASizesDip: TArray<TSize>;
  const AWorkarea: TRect; ADPI: Integer; AAnchor: THbSplashAnchor;
  AGapDip, AMarginDip: Single): TArray<TRect>;
var
  I, N: Integer;
  Scale: Single;
  GapPx, MarginPx, W, H, L, T: Integer;
  LBase: TRect;
  LGrowsUp: Boolean;
begin
  { WO-20261210-022 WP1: first slot comes from the shared nine-grid resolver
    (THbSplashForm.ResolveAnchorRect + monitor clamp); subsequent slots grow
    away from the anchor edge (bottom row grows upward, top/middle rows grow
    downward), each clamped to the workarea like the model has always done. }
  N := Length(ASizesDip);
  SetLength(Result, N);
  if N = 0 then
    Exit;

  if ADPI <= 0 then
    ADPI := 96;
  Scale := ADPI / 96.0;
  GapPx := Max(2, Round(AGapDip * Scale));
  MarginPx := Max(0, Round(AMarginDip * Scale));
  LGrowsUp := AnchorGrowsUpward(AAnchor);

  for I := 0 to N - 1 do
  begin
    W := Max(240, Round(Max(240, ASizesDip[I].cx) * Scale));
    H := Max(72, Round(Max(72, ASizesDip[I].cy) * Scale));
    if I = 0 then
    begin
      LBase := THbSplashForm.ResolveAnchorRect(AWorkarea, AAnchor, W, H, MarginPx);
      L := LBase.Left;
      T := LBase.Top;
    end
    else if LGrowsUp then
    begin
      L := Result[I - 1].Left;
      T := Result[I - 1].Top - GapPx - H;
    end
    else
    begin
      L := Result[I - 1].Left;
      T := Result[I - 1].Bottom + GapPx;
    end;
    Result[I] := THbMonitorGuardMath.ClampOverlayToWorkarea(
      Rect(L, T, L + W, T + H),
      AWorkarea,
      ADPI,
      4.0
    );
  end;
end;

{ THbToastStack }

constructor THbToastStack.Create;
begin
  inherited Create;
  FModel := THbToastStackModel.Create(HB_TOAST_MAX_VISIBLE, 1500);
  FForms := TObjectList<THbSplashForm>.Create(True);
  FActiveIds := TList<string>.Create;
  SetLength(FSlotSnapshots, HB_TOAST_MAX_VISIBLE);
  FShowSplashCallCount := 0;
end;

destructor THbToastStack.Destroy;
begin
  DismissAll;
  FActiveIds.Free;
  FForms.Free;
  FModel.Free;
  inherited Destroy;
end;

class function THbToastStack.EnsureInstance: THbToastStack;
begin
  if FInstance = nil then
    FInstance := THbToastStack.Create;
  Result := FInstance;
end;

procedure THbToastStack.EnsureSlotCapacity;
var
  Form: THbSplashForm;
begin
  while FForms.Count < HB_TOAST_MAX_VISIBLE do
  begin
    Form := THbSplashForm.CreateNew(nil);
    Form.OnAutoClosed := OnSlotAutoClosed;
    Form.OnUserHide := OnSlotUserHide;
    Form.OnActionClick := OnSlotActionClick;
    FForms.Add(Form);
    FActiveIds.Add('');
  end;
end;

procedure THbToastStack.SyncVisualStack;
var
  Items: TArray<THbToastItem>;
  I: Integer;
  Opts: THbSplashOptions;
  OffsetDip: Single;
  HighlightText: string;
  FormPPI: Integer;
  Mon: TMonitor;
begin
  EnsureSlotCapacity;
  Items := FModel.VisibleItems;
  OffsetDip := 0.0;

  for I := 0 to FForms.Count - 1 do
  begin
    if I < Length(Items) then
    begin
      // WO-046 WP-3: skip unchanged visible slots entirely (no Options
      // rebuild, no ShowSplash). The OFFSET is part of the key: if a slot
      // below/above changed, OffsetDip differs and the slot re-shows (moves)
      // instead of falsely skipping. Skipped slots still advance OffsetDip
      // by their CURRENT height so later slots keep correct stacking.
      if FForms[I].Visible and FSlotSnapshots[I].Matches(Items[I], OffsetDip) then
      begin
        FormPPI := HbGetDpiForWindow(FForms[I].Handle);
        if FormPPI <= 0 then
          FormPPI := 96;
        OffsetDip := OffsetDip + (FForms[I].Height / Max(1.0, FormPPI / 96.0)) + 10.0;
        Continue;
      end;
      FActiveIds[I] := Items[I].ToastId;
      HighlightText := THbToastStackModel.CoalescedSummaryText(Items[I].CoalescedCount);
      Opts := THbSplashOptions.Create(Items[I].Title, HighlightText, Items[I].Message, nil);
      Opts.ShowProgress := False;
      { WO-20261210-022 WP2: the item preset decides the width (ssMedium ~400
        default); ssCustom keeps the historical 360 DIP toast width. }
      if Items[I].SizePreset = ssCustom then
        Opts.MinWidthDip := 360;
      Opts.Severity := Items[I].Severity;
      Opts.Actions := Items[I].Actions;
      Opts.AutoCloseSec := Items[I].DurationSec;
      Opts.AllowActivate := False;
      Opts.Anchor := Items[I].Anchor;
      Opts.SizePreset := Items[I].SizePreset;
      Opts.ShowLiveClock := Items[I].ShowLiveClock;
      Opts.OnOpenMainClick := Items[I].OnOpenMainClick;
      Opts.OpenMainHint := Items[I].OpenMainHint;
      Opts.FollowActiveMonitor := Items[I].FollowActiveMonitor;
      Opts.OnAutoClosed := OnSlotAutoClosed;
      Opts.OnActionClick := OnSlotActionClick;

      FForms[I].SetAnchorOffsetYDip(OffsetDip);
      FForms[I].ShowSplash(Opts);
      Inc(FShowSplashCallCount);
      // Record the just-shown snapshot AFTER a successful show.
      FSlotSnapshots[I].ToastId := Items[I].ToastId;
      FSlotSnapshots[I].Title := Items[I].Title;
      FSlotSnapshots[I].Message := Items[I].Message;
      FSlotSnapshots[I].Severity := Items[I].Severity;
      FSlotSnapshots[I].CoalescedCount := Items[I].CoalescedCount;
      FSlotSnapshots[I].ActionCount := Length(Items[I].Actions);
      FSlotSnapshots[I].DurationSec := Items[I].DurationSec;
      FSlotSnapshots[I].SizePreset := Items[I].SizePreset;
      FSlotSnapshots[I].ShowLiveClock := Items[I].ShowLiveClock;
      FSlotSnapshots[I].Anchor := Items[I].Anchor;
      FSlotSnapshots[I].OffsetDip := OffsetDip;
      FormPPI := HbGetDpiForWindow(FForms[I].Handle);
      if FormPPI <= 0 then
      begin
        Mon := Screen.MonitorFromWindow(FForms[I].Handle, mdNearest);
        if (Mon <> nil) and (Mon.PixelsPerInch > 0) then
          FormPPI := Mon.PixelsPerInch
        else
          FormPPI := 96;
      end;
      OffsetDip := OffsetDip + (FForms[I].Height / Max(1.0, FormPPI / 96.0)) + 10.0;
    end
    else
    begin
      FActiveIds[I] := '';
      if FForms[I].Visible then
        FForms[I].DismissSplash;
    end;
  end;
end;

{ THbToastStack test surface (WO-046 WP-3) }

function THbToastStack.ShowSplashCallCountForTest: Integer;
begin
  Result := FShowSplashCallCount;
end;

function THbToastStack.SlotFormForTest(AIndex: Integer): THbSplashForm;
begin
  if (AIndex >= 0) and (AIndex < FForms.Count) then
    Result := FForms[AIndex]
  else
    Result := nil;
end;

procedure THbToastStack.SyncVisualStackForTest;
begin
  SyncVisualStack;
end;

class function THbToastStack.InstanceForTest: THbToastStack;
begin
  Result := EnsureInstance;
end;

procedure THbToastStack.OnSlotAutoClosed(Sender: TObject);
var
  Idx: Integer;
begin
  if not (Sender is THbSplashForm) then
    Exit;
  Idx := FForms.IndexOf(THbSplashForm(Sender));
  if (Idx >= 0) and (Idx < FActiveIds.Count) and (FActiveIds[Idx] <> '') then
  begin
    FModel.Dismiss(FActiveIds[Idx]);
    SyncVisualStack;
  end;
end;

procedure THbToastStack.OnSlotUserHide(Sender: TObject);
begin
  OnSlotAutoClosed(Sender);
end;

procedure THbToastStack.OnSlotActionClick(Sender: TObject; const AActionId: string);
begin
  OnSlotAutoClosed(Sender);
end;

class function THbToastStack.Push(const ATitle, AMessage: string;
  ASeverity: THbSplashSeverity; ADurationSec: Integer; const AGroupKey: string): string;
begin
  Result := PushItem(THbToastItem.Create(ATitle, AMessage, ASeverity, ADurationSec, AGroupKey));
end;

class function THbToastStack.PushItem(const AItem: THbToastItem): string;
var
  Inst: THbToastStack;
  CopyItem: THbToastItem;
begin
  if TThread.CurrentThread.ThreadID <> MainThreadID then
  begin
    CopyItem := AItem;
    TThread.ForceQueue(nil, TThreadProcedure(
      procedure
      begin
        THbToastStack.PushItem(CopyItem);
      end));
    Exit(CopyItem.ToastId);
  end;

  Inst := EnsureInstance;
  Result := Inst.FModel.Push(AItem, Int64(GetTickCount64));
  Inst.SyncVisualStack;
end;

class procedure THbToastStack.Dismiss(const AToastId: string);
var
  IdCopy: string;
begin
  if TThread.CurrentThread.ThreadID <> MainThreadID then
  begin
    IdCopy := AToastId;
    TThread.ForceQueue(nil, TThreadProcedure(
      procedure
      begin
        THbToastStack.Dismiss(IdCopy);
      end));
    Exit;
  end;
  if FInstance <> nil then
  begin
    if FInstance.FModel.Dismiss(AToastId) then
      FInstance.SyncVisualStack;
  end;
end;

class procedure THbToastStack.DismissAll;
var
  I: Integer;
begin
  if FInstance = nil then
    Exit;
  FInstance.FModel.Clear;
  for I := 0 to FInstance.FForms.Count - 1 do
  begin
    FInstance.FActiveIds[I] := '';
    if FInstance.FForms[I].Visible then
      FInstance.FForms[I].DismissSplash;
  end;
end;

class procedure THbToastStack.YieldForModal;
var
  I: Integer;
begin
  if (FInstance = nil) or (TThread.CurrentThread.ThreadID <> MainThreadID) then
    Exit;
  for I := 0 to FInstance.FForms.Count - 1 do
    FInstance.FForms[I].YieldForModal;
end;

class function THbToastStack.ActiveWindowCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  if FInstance = nil then
    Exit;
  for I := 0 to FInstance.FForms.Count - 1 do
    if FInstance.FForms[I].Visible then
      Inc(Result);
end;

class function THbToastStack.ModelOrNil: THbToastStackModel;
begin
  if FInstance <> nil then
    Result := FInstance.FModel
  else
    Result := nil;
end;

class procedure THbToastStack.ReleaseInstance;
begin
  FreeAndNil(FInstance);
end;

initialization

finalization
  THbToastStack.ReleaseInstance;

end.

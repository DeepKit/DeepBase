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
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.ExtCtrls,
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
    TopMost: Boolean;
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
    function FindGroupIndex(const AGroupKey: string; AAnchor: THbSplashAnchor): Integer;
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
  /// WO-20261213-037 WP4: silent single-row capsule options pinned to the
  /// owner-form top-center. Defaults via Create; zero-initialized records get
  /// TopOffsetDip/MaxWidthDip normalized in Configure (14/560 DIP).
  /// </summary>
  THbSilentCapsuleOptions = record
    OwnerForm: TCustomForm;
    Text: string;
    Severity: THbSplashSeverity;
    Actions: TArray<THbSplashAction>;
    AutoCloseSec: Integer;
    TopOffsetDip: Single; // default 14.0
    MaxWidthDip: Single; // default 560.0
    class function Create(AOwnerForm: TCustomForm; const AText: string;
      ASeverity: THbSplashSeverity = ssInfo; AAutoCloseSec: Integer = 0;
      ATopOffsetDip: Single = 14.0; AMaxWidthDip: Single = 560.0): THbSilentCapsuleOptions; static;
  end;

  /// <summary>
  /// WO-20261213-037 WP4: top-center silent capsule attached to an owner form.
  /// Zero child HWND, WS_EX_NOACTIVATE + WS_EX_TOOLWINDOW, PopupMode pmExplicit
  /// with PopupParent = OwnerForm, never HWND_TOPMOST. Follows owner moves via
  /// a 50ms sync timer while visible; application-modal yield hides it.
  /// Height 34-38 DIP per DPI (36 DIP nominal), single-row full-round capsule.
  /// </summary>
  THbSilentCapsule = class(TCustomForm)
  private
    FConfig: THbSilentCapsuleOptions;
    FCapsuleId: string;
    FOwnerForm: TCustomForm;
    FSyncTimer: TTimer;
    FSeveritiesDot: TAlphaColor;
    FCloseRectPx: TRect;
    FActionRectsPx: array of TRect;
    FHiddenByYield: Boolean;
    FDismissed: Boolean;
    FOnActionClick: THbSplashActionEvent;
    FOnClosed: TNotifyEvent;
    procedure ApplyWindowStyles;
    procedure Configure(const AOptions: THbSilentCapsuleOptions);
    function SeverityColor(const ASeverity: THbSplashSeverity): TAlphaColor;
    function EffectivePPI: Integer;
    function RepositionTopCenter: Boolean;
    function CapsuleWidthDip: Single;
    procedure SyncTimerTick(Sender: TObject);
    procedure DismissInternal;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWindowHandle(const Params: TCreateParams); override;
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure ShowCapsule(const AOptions: THbSilentCapsuleOptions);
    procedure DismissCapsule;
    procedure YieldForModal;
    property CapsuleId: string read FCapsuleId;
    property Config: THbSilentCapsuleOptions read FConfig;
    property OnActionClick: THbSplashActionEvent read FOnActionClick write FOnActionClick;
    property OnClosed: TNotifyEvent read FOnClosed write FOnClosed;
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
    TopMost: Boolean;
    OffsetDip: Single;
    function Matches(const AItem: THbToastItem; AOffsetDip: Single): Boolean;
  end;

  THbToastStack = class
  private
    class var FInstance: THbToastStack;
    class var FCapsules: TList<THbSilentCapsule>;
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
    class function CapsuleList: TList<THbSilentCapsule>; static;
    class procedure PruneCapsules; static;
    class function ShowOwnerCapsule(const AOptions: THbSilentCapsuleOptions): string; static;
    class procedure DismissOwnerCapsule(AOwnerForm: TCustomForm); static;
    class function CapsuleCount: Integer; static;
    class procedure ReleaseInstance; static;
    /// <summary>WO-046 WP-3 regression counters (read-only test surface).</summary>
    class function InstanceForTest: THbToastStack; static;
    function ShowSplashCallCountForTest: Integer;
    function SlotFormForTest(AIndex: Integer): THbSplashForm;
    procedure SyncVisualStackForTest;
  end;

implementation

uses
  DeepBase.VCL.HB.Dialogs,
  DeepBase.VCL.HB.Theme;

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
    (TopMost = AItem.TopMost) and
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
  Result.TopMost := True;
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

function THbToastStackModel.FindGroupIndex(const AGroupKey: string;
  AAnchor: THbSplashAnchor): Integer;
var
  I: Integer;
begin
  if Trim(AGroupKey) = '' then
    Exit(-1);
  for I := 0 to FItems.Count - 1 do
    if SameText(FItems[I].GroupKey, AGroupKey) and (FItems[I].Anchor = AAnchor) then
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

  // 1. Burst/group coalescing into an active slot with matching GroupKey + Anchor.
  GrpIdx := FindGroupIndex(Item.GroupKey, Item.Anchor);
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
    if Length(Item.Actions) > 0 then
      Existing.Actions := Item.Actions;
    Existing.SizePreset := Item.SizePreset;
    Existing.ShowLiveClock := Item.ShowLiveClock;
    if Assigned(Item.OnOpenMainClick) then
      Existing.OnOpenMainClick := Item.OnOpenMainClick;
    Existing.TopMost := Item.TopMost or Existing.TopMost;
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
  LBase, LCand: TRect;
  LGrowsUp: Boolean;
begin
  { WO-20261210-022 WP1 + non-overlap guard: first slot comes from the shared
    nine-grid resolver; subsequent slots step away from the previous slot edge
    and pass through THbSplashForm.ResolveOverlapFreeRect so unequal heights or
    workarea clamping can never stack two cards on top of each other. }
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
      Result[I] := THbMonitorGuardMath.ClampOverlayToWorkarea(
        LBase, AWorkarea, ADPI, 4.0);
    end
    else
    begin
      L := Result[I - 1].Left;
      if LGrowsUp then
        T := Result[I - 1].Top - GapPx - H
      else
        T := Result[I - 1].Bottom + GapPx;
      LCand := Rect(L, T, L + W, T + H);
      Result[I] := THbSplashForm.ResolveOverlapFreeRect(
        LCand, AWorkarea, AAnchor, Copy(Result, 0, I), ADPI, AGapDip, 4.0);
    end;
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
  AnchorOffsets: array [THbSplashAnchor] of Single;
  A: THbSplashAnchor;
  Obstacles: TArray<TRect>;
  HighlightText: string;
  FormPPI: Integer;
  Mon: TMonitor;

  function RectIntersectsAny(const R: TRect; const AList: TArray<TRect>): Boolean;
  var
    K: Integer;
  begin
    Result := False;
    for K := 0 to High(AList) do
      if (not AList[K].IsEmpty) and
         (R.Left < AList[K].Right) and (R.Right > AList[K].Left) and
         (R.Top < AList[K].Bottom) and (R.Bottom > AList[K].Top) then
        Exit(True);
  end;

  function ResolveFormPpi(AForm: THbSplashForm): Integer;
  begin
    Result := 0;
    if (AForm <> nil) and AForm.HandleAllocated then
    begin
      Mon := Screen.MonitorFromWindow(AForm.Handle, mdNearest);
      if (Mon <> nil) and (Mon.PixelsPerInch >= 96) then
        Result := Mon.PixelsPerInch
      else
        Result := HbGetDpiForWindow(AForm.Handle);
    end;
    if Result < 96 then
      Result := 96;
  end;

  procedure AppendObstacle(const R: TRect);
  var
    N: Integer;
  begin
    if R.IsEmpty then
      Exit;
    N := Length(Obstacles);
    SetLength(Obstacles, N + 1);
    Obstacles[N] := R;
  end;

begin
  EnsureSlotCapacity;
  Items := FModel.VisibleItems;
  for A := Low(THbSplashAnchor) to High(THbSplashAnchor) do
    AnchorOffsets[A] := 0.0;

  Obstacles := nil;
  if (THbSplash.InstanceOrNil <> nil) and THbSplash.IsVisible and
     THbSplash.InstanceOrNil.HandleAllocated then
  begin
    SetLength(Obstacles, 1);
    Obstacles[0] := THbSplash.InstanceOrNil.BoundsRect;
  end;

  for I := 0 to FForms.Count - 1 do
  begin
    if I < Length(Items) then
    begin
      OffsetDip := AnchorOffsets[Items[I].Anchor];
      // WO-046 WP-3: skip unchanged visible slots entirely (no Options
      // rebuild, no ShowSplash) as long as the slot does not intersect any
      // placed obstacle or earlier sibling.
      if FForms[I].Visible and
         FSlotSnapshots[I].Matches(Items[I], OffsetDip) and
         (not RectIntersectsAny(FForms[I].BoundsRect, Obstacles)) then
      begin
        FormPPI := ResolveFormPpi(FForms[I]);
        AnchorOffsets[Items[I].Anchor] := OffsetDip + (FForms[I].Height / Max(1.0, FormPPI / 96.0)) + 10.0;
        AppendObstacle(FForms[I].BoundsRect);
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
      Opts.TopMost := Items[I].TopMost;
      Opts.AvoidRects := Copy(Obstacles);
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
      FSlotSnapshots[I].TopMost := Items[I].TopMost;
      FSlotSnapshots[I].OffsetDip := OffsetDip;
      FormPPI := ResolveFormPpi(FForms[I]);
      AnchorOffsets[Items[I].Anchor] := OffsetDip + (FForms[I].Height / Max(1.0, FormPPI / 96.0)) + 10.0;
      AppendObstacle(FForms[I].BoundsRect);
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
  Caps: TList<THbSilentCapsule>;
begin
  if TThread.CurrentThread.ThreadID <> MainThreadID then
    Exit;
  if FInstance <> nil then
    for I := 0 to FInstance.FForms.Count - 1 do
      FInstance.FForms[I].YieldForModal;
  // WP4: silent capsules always yield to application-modal dialogs too.
  if FCapsules <> nil then
  begin
    Caps := TList<THbSilentCapsule>.Create;
    try
      Caps.AddRange(FCapsules);
      for I := 0 to Caps.Count - 1 do
        Caps[I].YieldForModal;
    finally
      Caps.Free;
    end;
  end;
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
  if FCapsules <> nil then
  begin
    while FCapsules.Count > 0 do
      FCapsules[0].Free;
    FreeAndNil(FCapsules);
  end;
end;

class function THbToastStack.CapsuleList: TList<THbSilentCapsule>;
begin
  if FCapsules = nil then
    FCapsules := TList<THbSilentCapsule>.Create;
  Result := FCapsules;
end;

class procedure THbToastStack.PruneCapsules;
var
  I: Integer;
begin
  if FCapsules = nil then
    Exit;
  for I := FCapsules.Count - 1 downto 0 do
    if FCapsules[I] = nil then
      FCapsules.Delete(I);
end;

class function THbToastStack.CapsuleCount: Integer;
begin
  PruneCapsules;
  if FCapsules = nil then
    Result := 0
  else
    Result := FCapsules.Count;
end;

class function THbToastStack.ShowOwnerCapsule(const AOptions: THbSilentCapsuleOptions): string;
var
  Capsule: THbSilentCapsule;
begin
  Result := '';
  if (TThread.CurrentThread.ThreadID <> MainThreadID) or
     (AOptions.OwnerForm = nil) or (not AOptions.OwnerForm.HandleAllocated) then
    Exit;
  CapsuleList;
  PruneCapsules;
  Capsule := THbSilentCapsule.Create(nil);
  CapsuleList.Add(Capsule);
  try
    Capsule.ShowCapsule(AOptions);
    Result := Capsule.CapsuleId;
  except
    CapsuleList.Remove(Capsule);
    Capsule.Free;
    raise;
  end;
end;

class procedure THbToastStack.DismissOwnerCapsule(AOwnerForm: TCustomForm);
var
  I: Integer;
  Caps: TList<THbSilentCapsule>;
begin
  if (FCapsules = nil) or (AOwnerForm = nil) then
    Exit;
  PruneCapsules;
  Caps := TList<THbSilentCapsule>.Create;
  try
    Caps.AddRange(FCapsules);
    for I := Caps.Count - 1 downto 0 do
      if Caps[I].FOwnerForm = AOwnerForm then
        Caps[I].DismissCapsule;
  finally
    Caps.Free;
  end;
end;

{ THbSilentCapsuleOptions }

class function THbSilentCapsuleOptions.Create(AOwnerForm: TCustomForm;
  const AText: string; ASeverity: THbSplashSeverity; AAutoCloseSec: Integer;
  ATopOffsetDip, AMaxWidthDip: Single): THbSilentCapsuleOptions;
begin
  Result := Default(THbSilentCapsuleOptions);
  Result.OwnerForm := AOwnerForm;
  Result.Text := AText;
  Result.Severity := ASeverity;
  Result.AutoCloseSec := Max(0, AAutoCloseSec);
  Result.TopOffsetDip := ATopOffsetDip;
  Result.MaxWidthDip := AMaxWidthDip;
end;

{ THbSilentCapsule }


constructor THbSilentCapsule.Create(AOwner: TComponent);
var
  LId: string;
begin
  inherited CreateNew(AOwner);
  BorderStyle := bsNone;
  Caption := '';
  Color := clNone;
  DoubleBuffered := True;
  KeyPreview := False;
  Position := poDesigned;
  PopupMode := pmExplicit;
  PopupParent := nil;
  FormStyle := fsNormal;
  LId := 'capsule_' + IntToHex(GetTickCount64, 8) + '_' + IntToHex(Random(899999) + 100000, 6);
  FCapsuleId := LId;
  FSyncTimer := TTimer.Create(Self);
  FSyncTimer.Enabled := False;
  FSyncTimer.Interval := 50;
  FSyncTimer.OnTimer := SyncTimerTick;
end;

destructor THbSilentCapsule.Destroy;
begin
  FSyncTimer.Enabled := False;
  FDismissed := True;
  if THbToastStack.FCapsules <> nil then
    THbToastStack.FCapsules.Remove(Self);
  if FOwnerForm <> nil then
    THbToastStack.DismissOwnerCapsule(FOwnerForm);
  inherited Destroy;
end;

procedure THbSilentCapsule.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.ExStyle := Params.ExStyle or WS_EX_NOACTIVATE or WS_EX_TOOLWINDOW;
  Params.Style := (Params.Style and not WS_POPUP) or WS_POPUP;
  Params.WinClassName := 'HB_SilentCapsuleWnd';
end;

procedure THbSilentCapsule.CreateWindowHandle(const Params: TCreateParams);
begin
  inherited CreateWindowHandle(Params);
  ApplyWindowStyles;
end;

procedure THbSilentCapsule.ApplyWindowStyles;
var
  LExStyle: LongInt;
begin
  if not HandleAllocated then
    Exit;
  LExStyle := GetWindowLong(Handle, GWL_EXSTYLE) or WS_EX_NOACTIVATE or WS_EX_TOOLWINDOW;
  LExStyle := LExStyle and not WS_EX_TOPMOST;
  SetWindowLong(Handle, GWL_EXSTYLE, LExStyle);
end;

function THbSilentCapsule.SeverityColor(const ASeverity: THbSplashSeverity): TAlphaColor;
var
  LTokens: THbTokens;
begin
  LTokens := THbTokens.DefaultWarmGold;
  case ASeverity of
    ssSuccess: Result := LTokens.Success;
    ssWarn: Result := LTokens.Warning;
    ssDanger: Result := LTokens.Danger;
  else
    Result := LTokens.Info;
  end;
end;

function THbSilentCapsule.EffectivePPI: Integer;
begin
  Result := 96;
  if (FOwnerForm <> nil) and FOwnerForm.HandleAllocated then
    Result := HbGetDpiForWindow(FOwnerForm.Handle);
  if Result <= 0 then
    Result := 96;

  if HandleAllocated then
    Result := HbGetDpiForWindow(Handle);
  if Result <= 0 then
    Result := 96;
end;

procedure THbSilentCapsule.Configure(const AOptions: THbSilentCapsuleOptions);
begin
  FConfig := AOptions;
  FOwnerForm := AOptions.OwnerForm;
  if FConfig.TopOffsetDip <= 0 then
    FConfig.TopOffsetDip := 14.0;
  if FConfig.MaxWidthDip <= 0 then
    FConfig.MaxWidthDip := 560.0;
  if FConfig.AutoCloseSec < 0 then
    FConfig.AutoCloseSec := 0;
  FSeveritiesDot := SeverityColor(FConfig.Severity);
  PopupMode := pmExplicit;
  PopupParent := FOwnerForm;
end;

function THbSilentCapsule.CapsuleWidthDip: Single;
var
  LTextW: Integer;
  LPpi: Integer;
  LScale: Single;
  LDC: HDC;
  LFont: HFONT;
  LOldFont: HFONT;
  LMetric: TSize;
begin
  LPpi := EffectivePPI;
  LScale := LPpi / 96.0;
  LDC := GetDC(0);
  try
    LFont := CreateFontW(-Max(1, Round(13.0 * LScale)), 0, 0, 0, FW_NORMAL,
      0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE,
      PChar(THbTokens.DefaultWarmGold.FontFamily));
    LOldFont := SelectObject(LDC, LFont);
    try
      LMetric.cx := 0;
      LMetric.cy := 0;
      GetTextExtentPoint32W(LDC, PChar(FConfig.Text), Length(FConfig.Text), LMetric);
      LTextW := LMetric.cx;
    finally
      SelectObject(LDC, LOldFont);
      DeleteObject(LFont);
    end;
  finally
    ReleaseDC(0, LDC);
  end;
  Result := Max(120.0, (LTextW / LScale) + (20.0 * 2) + 12.0 + (Length(FConfig.Actions) * 72.0) + 36.0);
  Result := Min(Result, Max(180.0, FConfig.MaxWidthDip));
end;

function THbSilentCapsule.RepositionTopCenter: Boolean;
var
  LOwnerRect: TRect;
  LPpi: Integer;
  LScale: Single;
  LWpx, LHpx, LX, LY: Integer;
begin
  Result := False;
  if (FOwnerForm = nil) or (not FOwnerForm.HandleAllocated) or
     (not FOwnerForm.Visible) then
    Exit;
  ApplyWindowStyles;
  LPpi := EffectivePPI;
  LScale := LPpi / 96.0;
  LWpx := Max(1, Round(CapsuleWidthDip * LScale));
  LHpx := Max(1, Round(36.0 * LScale));
  Width := LWpx;
  Height := LHpx;
  GetWindowRect(FOwnerForm.Handle, LOwnerRect);
  LX := LOwnerRect.Left + ((LOwnerRect.Right - LOwnerRect.Left) - LWpx) div 2;
  LY := LOwnerRect.Top + Round(FConfig.TopOffsetDip * LScale);
  if HandleAllocated and ((Left <> LX) or (Top <> LY) or (Width <> LWpx) or (Height <> LHpx)) then
    SetWindowPos(Handle, HWND_TOP, LX, LY, LWpx, LHpx, SWP_NOACTIVATE or SWP_SHOWWINDOW);
  Left := LX;
  Top := LY;
  Result := True;
end;

procedure THbSilentCapsule.ShowCapsule(const AOptions: THbSilentCapsuleOptions);
begin
  Configure(AOptions);
  FDismissed := False;
  FHiddenByYield := False;
  if not RepositionTopCenter then
    Exit;
  ApplyWindowStyles;
  ShowWindow(Handle, SW_SHOWNOACTIVATE);
  Visible := True;
  FSyncTimer.Enabled := True;
  FSyncTimer.Interval := 50;
end;

procedure THbSilentCapsule.SyncTimerTick(Sender: TObject);
var
  LOwnerVisible: Boolean;
begin
  if (FOwnerForm = nil) or FDismissed then
    Exit;
  LOwnerVisible := FOwnerForm.Visible and FOwnerForm.HandleAllocated;
  if not LOwnerVisible then
  begin
    if Visible and not FHiddenByYield then
      Hide;
    Exit;
  end;
  if FHiddenByYield then
    Exit;
  RepositionTopCenter;
end;

procedure THbSilentCapsule.DismissInternal;
begin
  FSyncTimer.Enabled := False;
  FDismissed := True;
  FHiddenByYield := False;
  if Visible then
    Hide;
end;

procedure THbSilentCapsule.DismissCapsule;
begin
  DismissInternal;
  if Assigned(FOnClosed) then
    FOnClosed(Self);
  if (THbToastStack.FCapsules <> nil) then
    THbToastStack.FCapsules.Remove(Self);
  Free;
end;

procedure THbSilentCapsule.YieldForModal;
begin
  if FDismissed or not Visible then
    Exit;
  FSyncTimer.Enabled := False;
  FHiddenByYield := True;
  Hide;
end;

procedure THbSilentCapsule.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbSilentCapsule.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
  LAct: THbSplashAction;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then
    Exit;
  if PtInRect(FCloseRectPx, Point(X, Y)) then
  begin
    DismissCapsule;
    Exit;
  end;
  for I := 0 to Length(FActionRectsPx) - 1 do
    if PtInRect(FActionRectsPx[I], Point(X, Y)) then
    begin
      LAct := FConfig.Actions[I];
      if Assigned(LAct.OnClick) then
        LAct.OnClick(Self);
      if Assigned(FOnActionClick) then
        FOnActionClick(Self, LAct.ActionId);
      if LAct.CloseOnClick then
        DismissCapsule;
      Exit;
    end;
end;

procedure THbSilentCapsule.Paint;
var
  LTokens: THbTokens;
  LPpi: Integer;
  LScale: Single;
  LScope: THbPaintScope;
  LCardR: TGPRectF;
  LRadius: Single;
  LPen: TGPPen;
  LBrush: TGPSolidBrush;
  LPath: TGPGraphicsPath;
  LDotR: TGPRectF;
  LTextRect: TRect;
  LI: Integer;
  LDC: HDC;
  LFont: HFONT;
  LOldFont: HFONT;
  LPrevBk: Integer;
begin
  LTokens := THbTokens.DefaultWarmGold;
  LPpi := EffectivePPI;
  LScale := LPpi / 96.0;
  LScope := THbPaintScope.BeginPaint(Canvas, Canvas.ClipRect);
  try
    LCardR.X := 0.5;
    LCardR.Y := 0.5;
    LCardR.Width := ClientWidth - 1.0;
    LCardR.Height := ClientHeight - 1.0;
    LRadius := ClientHeight / 2.0;
    LBrush := THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Surface, 242));
    LPen := THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border), Max(1.0, LScale));
    try
      LPath := HbCreateRoundRectPath(LCardR, LRadius);
      try
        LScope.Graphics.FillPath(LBrush, LPath);
        LScope.Graphics.DrawPath(LPen, LPath);
      finally
        LPath.Free;
      end;
      LDotR.X := 16.0 * LScale;
      LDotR.Y := (ClientHeight - 10.0 * LScale) / 2.0;
      LDotR.Width := 10.0 * LScale;
      LDotR.Height := 10.0 * LScale;
      LBrush.SetColor(HbColorToARGB(FSeveritiesDot));
      LScope.Graphics.FillEllipse(LBrush, LDotR);

      LDC := Canvas.Handle;
      LPrevBk := SetBkMode(LDC, TRANSPARENT);
      try
        SetBkColor(LDC, ColorToRGB(clNone));
        LFont := CreateFontW(-Max(1, Round(13.0 * LScale)), 0, 0, 0, FW_NORMAL,
          0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
          CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE,
          PChar(LTokens.FontFamily));
        LOldFont := SelectObject(LDC, LFont);
        try
          SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTokens.Ink)));
          LTextRect := Rect(Round(34.0 * LScale), 0,
            Max(Round(34.0 * LScale), ClientWidth - Round((36.0 * Length(FConfig.Actions) + 52.0) * LScale)),
            ClientHeight);
          DrawTextW(LDC, PChar(FConfig.Text), -1, LTextRect,
            DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS);
          SetLength(FActionRectsPx, Length(FConfig.Actions));
          for LI := 0 to Length(FConfig.Actions) - 1 do
          begin
            FActionRectsPx[LI] := Rect(ClientWidth - Round((36.0 * (Length(FConfig.Actions) - LI) + 36.0) * LScale), Round(6.0 * LScale),
              ClientWidth - Round((36.0 * (Length(FConfig.Actions) - LI - 1) + 36.0) * LScale), ClientHeight - Round(6.0 * LScale));
            SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTokens.Primary)));
            DrawTextW(LDC, PChar(FConfig.Actions[LI].Caption), -1, FActionRectsPx[LI],
              DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS);
          end;
          FCloseRectPx := Rect(ClientWidth - Round(36.0 * LScale), Round(4.0 * LScale),
            ClientWidth - Round(8.0 * LScale), ClientHeight - Round(4.0 * LScale));
          SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTokens.InkMuted)));
          DrawTextW(LDC, '×', 1, FCloseRectPx, DT_CENTER or DT_VCENTER or DT_SINGLELINE);
        finally
          SelectObject(LDC, LOldFont);
          DeleteObject(LFont);
        end;
      finally
        SetBkMode(LDC, LPrevBk);
      end;
    finally
      { LBrush/LPen 借自 THbGdiPlusScratchpad 共享单例（RenderInfra），
        调用方不得 Free；LPath 为本函数新建，由上方 LPath.Free 释放。
        此前误 Free 共享单例导致全进程 0xC0000374 堆损坏间歇崩溃。 }
    end;
  finally
    LScope.EndPaint;
  end;
end;

initialization
  THbSplashForm.RegisterDesktopPartner('toast_stack',
    function: TArray<TRect>
    var
      K, C: Integer;
      Frm: THbSplashForm;
    begin
      Result := nil;
      if THbToastStack.ActiveWindowCount <= 0 then
        Exit;
      SetLength(Result, HB_TOAST_MAX_VISIBLE);
      C := 0;
      for K := 0 to HB_TOAST_MAX_VISIBLE - 1 do
      begin
        Frm := THbToastStack.InstanceForTest.SlotFormForTest(K);
        if (Frm <> nil) and Frm.Visible and Frm.HandleAllocated then
        begin
          Result[C] := Frm.BoundsRect;
          Inc(C);
        end;
      end;
      SetLength(Result, C);
    end,
    procedure
    begin
      THbToastStack.YieldForModal;
    end);

finalization
  THbSplashForm.UnregisterDesktopPartner('toast_stack');
  THbToastStack.ReleaseInstance;

end.

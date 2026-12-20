unit DeepBase.VCL.HB.Splash;

{ ============================================================================
  DeepBase.VCL.HB.Splash - Lightweight Theme-Synced Splash & Wait Floating Card

  Version: 1.1 (Delphi 13.1 on Win64)
  Description: Zero-child-HWND, lightweight, non-modal, HB-themed waiting /
               startup / long-task splash window. Separate component from modal
               THbDialog:
               - Configurable & live-updatable 3 fields:
                   Title (标题) | Highlight (要点) | Description (描述)
               - Self-painted GDI+ pill "隐藏" button (zero child HWND overhead
                 and flawless compositing/PrintWindow rendering) that hides the
                 splash without canceling background work.
               - Syncs automatically with THbTheme (Light/Dark) and Monitor DPI.
               - Lightweight indeterminate pulse bar driven by shared
                 THbAnimationScheduler (zero dedicated TTimer).
               - Auto-yields when any modal THbDialog opens (via decoupled hook).
  Thread Safety: Main UI thread (Show/Update/Hide safe to call from worker
                 threads via automatic TThread.Queue marshal).
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.DateUtils,
  Winapi.Windows,
  Winapi.MultiMon,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.PerfTier,
  DeepBase.HB.Dock.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbSplashSeverity = (ssInfo, ssSuccess, ssWarn, ssDanger);

  // WO-20261210-022 WP1: original three ordinals are frozen (compatibility);
  // the six appended values complete the 3x3 nine-grid without renumbering.
  THbSplashAnchor = (
    saCenter,        // Ord 0 (frozen) - center of host window or target workarea
    saBottomRight,   // Ord 1 (frozen)
    saTopCenter,     // Ord 2 (frozen)
    saTopLeft,       // Ord 3 - top-left
    saTopRight,      // Ord 4 - top-right
    saMiddleLeft,    // Ord 5 - middle-left
    saMiddleRight,   // Ord 6 - middle-right
    saBottomLeft,    // Ord 7 - bottom-left
    saBottomCenter   // Ord 8 - bottom-center
  );

  /// <summary>
  /// WO-20261210-022 WP2 size presets (DIP widths): ssSmall ~300, ssMedium ~400
  /// (work-order default), ssLarge ~540; ssCustom defers to MinWidthDip (legacy
  /// default 440).
  /// NOTE: value names intentionally share the ss* prefix with THbSplashSeverity
  /// but are a distinct enum type (no collision in Delphi).
  /// </summary>
  THbSplashSizePreset = (ssSmall, ssMedium, ssLarge, ssCustom);
  /// <summary>WO-20261210-022 WP2 alias matching the work-order name THbSplashSize.</summary>
  THbSplashSize = THbSplashSizePreset;

  /// <summary>Event raised when the title-bar "open main window" vector icon is clicked.</summary>
  THbSplashOpenMainEvent = procedure(Sender: TObject) of object;

  /// <summary>
  /// Event raised by the multi-item scroll queue when the user requests the
  /// previous/next queued reminder (ADirection: -1 = previous, +1 = next).
  /// </summary>
  THbSplashQueueNavEvent = procedure(Sender: TObject; ADirection: Integer) of object;

  THbSplashAction = record
    ActionId: string;
    Caption: string;
    IsPrimary: Boolean;
    CloseOnClick: Boolean;
    OnClick: TNotifyEvent;
    class function Create(const AActionId, ACaption: string;
      AIsPrimary: Boolean = False; ACloseOnClick: Boolean = True;
      AOnClick: TNotifyEvent = nil): THbSplashAction; static;
  end;

  THbSplashActionEvent = procedure(Sender: TObject; const AActionId: string) of object;
  THbSplashObstacleQueryFunc = reference to function: TArray<TRect>;

  THbSplashOptions = record
    Title: string;
    Highlight: string;
    Description: string;
    HideCaption: string;
    OwnerForm: TCustomForm;
    ShowProgress: Boolean;
    MinWidthDip: Integer;
    // 5 backward-compatible D4b extensions (Default()-safe):
    Severity: THbSplashSeverity;
    Actions: TArray<THbSplashAction>;
    AutoCloseSec: Integer;
    AllowActivate: Boolean; // False default = non-focus-stealing (WS_EX_NOACTIVATE)
    Anchor: THbSplashAnchor;
    OnActionClick: THbSplashActionEvent;
    OnAutoClosed: TNotifyEvent;
    // WO-20261210-022 WP2 additions (appended; defaults set by Create):
    SizePreset: THbSplashSizePreset;
    ShowLiveClock: Boolean;
    OnOpenMainClick: THbSplashOpenMainEvent;
    OpenMainHint: string; // default '打开主窗口'
    FollowActiveMonitor: Boolean; // True (WO default) = nine-grid resolves against the active monitor
    MultiScroll: Boolean; // WP3: form displays QueueItems with smooth vertical scrolling
    QueueHint: string; // WP3 caption hint for the dismiss-all button (tests assert the laid-out rect only)
    // WO-20261210-022 WP3 queue payload (appended last; Default() = empty):
    QueueItems: TArray<THbSplashOptions>;
    // Desktop topmost & non-overlap extensions (Create defaults TopMost := AOwnerForm = nil):
    TopMost: Boolean;
    AvoidRects: TArray<TRect>;
    class function Create(const ATitle, AHighlight, ADescription: string;
      AOwnerForm: TCustomForm = nil): THbSplashOptions; static;
  end;

  /// <summary>
  /// Lightweight zero-child-HWND non-modal splash card form. Consumers should
  /// prefer the THbSplash static facade unless managing an explicit instance.
  /// </summary>
  THbSplashForm = class(TCustomForm)
  private
    FTitle: string;
    FHighlight: string;
    FDescription: string;
    FHideCaption: string;
    FOwnerForm: TCustomForm;
    FShowProgress: Boolean;
    FMinWidthDip: Integer;
    FSeverity: THbSplashSeverity;
    FActions: TArray<THbSplashAction>;
    FAutoCloseSec: Integer;
    FAllowActivate: Boolean;
    FTopMost: Boolean;
    FAnchor: THbSplashAnchor;
    FAnchorOffsetYDip: Single;
    FAvoidRects: TArray<TRect>;
    FCountdownTotalMs: Double;
    FCountdownRemainingMs: Double;
    FIsMouseHovering: Boolean;
    FHiddenByUser: Boolean;
    FActiveSession: Boolean;
    FUserMoved: Boolean;
    FUsesDwmCorners: Boolean;
    FAnimId: Integer;
    FAnimPhase: Single;
    FSpinnerAngleDeg: Single;
    FHideBtnRect: TRect;
    FSpinnerRect: TRect;
    FActionRects: TArray<TRect>;
    FHoveredActionIdx: Integer;
    FPressedActionIdx: Integer;
    FOnUserHide: TNotifyEvent;
    FOnActionClick: THbSplashActionEvent;
    FOnAutoClosed: TNotifyEvent;
    // WO-20261210-022 WP2/WP3 state:
    FSizePreset: THbSplashSizePreset;
    FShowLiveClock: Boolean;
    FOnOpenMainClick: THbSplashOpenMainEvent;
    FFollowActiveMonitor: Boolean;
    FQueueTotal: Integer;       // total queued reminders (0/1 = no queue row)
    FQueueIndex: Integer;       // 1-based displayed index (0 = none)
    FQueuePrevRect: TRect;
    FQueueNextRect: TRect;
    FQueueDismissRect: TRect;
    FQueueDismissAllRect: TRect;
    FClockRect: TRect;
    FOpenMainRect: TRect;
    FOpenMainPressed: Boolean;
    FQueueCursor: Double;        // smoothed vertical-scroll cursor (display units)
    FQueueAutoAdvanceMs: Double; // accumulated auto-advance timer (hover pauses)
    FQueueDismissedCount: Integer;
    FQueueAllDismissed: Boolean;
    FOnQueueNav: THbSplashQueueNavEvent;
    FOnQueueDismissed: TNotifyEvent;
    FLastClockText: string;
    FQueueItems: TArray<THbSplashOptions>; // WP3 MultiScroll payload (plain records, owned by value)
    FQueueTargetIndex: Integer;  // WP3 slide target item (-1 = resting on FQueueIndex)
    FQueueSlideTo: Double;      // WP3 virtual cursor the slide travels to (wrap uses N / -1)
    FQueueSlideFrom: Double;    // WP3 virtual cursor the eased roll starts from
    FQueueDir: Integer;         // WP3 slide direction (+1 = next, -1 = previous)
    FQueueViewport: TRect;      // WP3 fixed clip rect the card bodies roll inside
    FTitleRowH: Integer;        // WP3 title row height resolved by the layout pass
    FClockAccMs: Double;        // WP2 accumulated ms since the last live-clock resolve
    FClockIntervalMs: Double;
    FQueueIntervalMs: Double;
    // WO-20261214-046 flicker fix: reusable off-screen back buffer (WP-1),
    // window-region cache (WP-3) and dirty-flag repaint accounting (WP-2).
    FBackBuffer: TBitmap;
    FBackBufferW: Integer;
    FBackBufferH: Integer;
    FBackBufferResizeCount: Integer;
    FLastRgnW: Integer;
    FLastRgnH: Integer;
    FLastRgnRadius: Integer;
    FOwnsWindowRgn: Boolean;
    FRgnCreateCount: Integer;
    FRgnCacheHitCount: Integer;
    FRepaintRequestCount: Integer;
    FClockDirtyPending: Boolean;
    FCountdownDirtyPending: Boolean;
    FLastCountdownBarPx: Integer;
    FQueueDirtyPending: Boolean;
    // WO-046 WP-3 zero-flash ShowSplash: content revision + last-show snapshot.
    FContentRevision: Integer;
    FWidthDip: Single;
    FHeightDip: Single;
    FLastShowRevision: Integer;
    FLastShowTitle: string;
    FLastShowHighlight: string;
    FLastShowDescription: string;
    FLastShowWidthDip: Single;
    FLastShowHeightDip: Single;
    FLastShowLeft: Integer;
    FLastShowTop: Integer;

    procedure ApplyOptionsInternal(const AOptions: THbSplashOptions);
    function EffectiveActions: TArray<THbSplashAction>;
    procedure ResolveTargetSurface(out AWorkarea: TRect; out APpi: Integer);
    function ResolveTargetWorkarea: TRect;
    function ResolveClockText: string;
    procedure ApplyQueueDisplay(ADisplayIdx: Integer; AResetTimer: Boolean);
    procedure AdvanceQueue(AAdvanceStepMs: Double);
    function QueueAutoAdvanceIntervalMs: Double;
    procedure BeginQueueSlide(ATargetIndex: Integer; AToCursor: Double; ADirection: Integer);
    procedure QueueArrive;
    procedure RequestQueueNav(ADirection: Integer);
    function MeasureHighlightHeight(const AText: string; const ATokens: THbTokens;
      AScale: Single; AContentW: Integer): Integer;
    function MeasureDescriptionHeight(const AText: string; const ATokens: THbTokens;
      AScale: Single; AContentW: Integer): Integer;
    procedure FireOpenMainClick;
    procedure FireQueueNav(ADirection: Integer);
    procedure DismissCurrentQueueItem;
    procedure HandleQueueDismissAll;
    procedure HandleQueueDismissCurrent;
    procedure AfterQueueMutation;
    procedure TriggerUserHide;
    procedure TriggerActionAt(AIndex: Integer);
    procedure OnAnimTick(ADeltaMs: Double);
    function EnsureBackBuffer(AWidth, AHeight: Integer): TCanvas;
    procedure NoteRepaintRequest;
    procedure ClearDirtyFlags;
    function CountdownBarPxOf(AWidthPx: Integer): Integer;
    procedure AdvanceAnimState(ADeltaMs: Double);
    procedure OnThemeChanged(Sender: TObject);
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMHbThemeChanged(var Message: TMessage); message WM_HB_THEME_CHANGED;
    procedure WMDpiChanged(var Message: TMessage); message WM_DPICHANGED;
    procedure WMNCHitTest(var Message: TWMNCHitTest); message WM_NCHITTEST;
    procedure WMMouseActivate(var Message: TWMMouseActivate); message WM_MOUSEACTIVATE;
    procedure WMExitSizeMove(var Message: TMessage); message WM_EXITSIZEMOVE;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure StartAnim;
    procedure StopAnim;
    procedure ApplyWindowChrome(ARadiusPx: Integer);
    function EffectivePPI: Integer;
    function GetIsAnimating: Boolean;
    function GetOuterBorderWidthPx: Single;
    procedure RecalcBoundsAndPosition(AReposition: Boolean);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    destructor Destroy; override;

    procedure ShowSplash(const AOptions: THbSplashOptions);
    procedure UpdateContent(const ATitle, AHighlight, ADescription: string);
    procedure DismissSplash;
    procedure YieldForModal;
    procedure SetAnchorOffsetYDip(AYOffsetDip: Single);

    /// <summary>Compute high-contrast outer border color that separates the splash card from same-theme background windows.</summary>
    class function ComputeOuterBorderColor(const ATokens: THbTokens; AIsDark: Boolean): TAlphaColor; static;
    /// <summary>Compute semantic accent color for the given severity token.</summary>
    class function ComputeAccentColor(const ATokens: THbTokens; ASeverity: THbSplashSeverity): TAlphaColor; static;
    /// <summary>Pure countdown step helper: pauses countdown when mouse hovers inside card.</summary>
    class function StepCountdownMs(ARemainingMs, ADeltaMs: Double; AIsHovered: Boolean): Double; static;
    /// <summary>Prepare layout and hit-test rects without showing a desktop window (for headless/offscreen tests).</summary>
    procedure PrepareLayoutForTest(const AOptions: THbSplashOptions);
    /// <summary>Advance spinner angle, progress phase, and countdown deterministically for offscreen testing.</summary>
    procedure AdvanceAnimationForTest(ADeltaMs: Double);
    /// <summary>Step the real OnAnimTick dirty-flag path headlessly (WO-046):
    /// bypasses the Visible gate only; production cadence still goes through
    /// the animation scheduler subscription in OnAnimTick.</summary>
    procedure TickForTest(ADeltaMs: Double);
    /// <summary>Deterministically step the multi-item queue (auto-advance + smooth cursor) for headless tests.</summary>
    procedure AdvanceQueueForTest(ADeltaMs: Double);
    /// <summary>WO-046 flicker regression counters (read-only; no test-only backdoor —
    /// same public-surface pattern as PrepareQueueForTest et al.).</summary>
    function ContentRevisionForTest: Integer;
    function RepaintRequestCountForTest: Integer;
    function RegionCreateCountForTest: Integer;
    function RegionCacheHitCountForTest: Integer;
    function BackBufferSizeForTest: TSize;
    function BackBufferObjectForTest: TObject;
    function BackBufferResizeCountForTest: Integer;
    procedure ResetFlickerCountersForTest;
    procedure NoteRepaintRequestForTest;
    /// <summary>Simulate a left-button click at a client point (queues prev/next, open-main icon, dismiss, hide).</summary>
    procedure ClickAtPointForTest(AX, AY: Integer);
    /// <summary>Configure the multi-item scroll queue viewport for headless tests/screenshot hosts.</summary>
    procedure PrepareQueueForTest(ATotal, ADisplayIndex: Integer);
    class function QueueAutoAdvanceStepMs(ACursor, ATargetIndex, AElapsedMs, AIntervalMs: Double): Double; static;

    /// <summary>Resolve the nine-grid anchor rectangle (candidate position before clamping) inside a workarea.</summary>
    class function ResolveAnchorRect(const AWorkarea: TRect; AAnchor: THbSplashAnchor;
      AWidthPx, AHeightPx, AMarginPx: Integer): TRect; static;
    /// <summary>Clamp an anchor candidate into the workarea (delegates to THbMonitorGuardMath.ClampOverlayToWorkarea).</summary>
    class function ClampAnchorToWorkarea(const ACandidateRect, AWorkarea: TRect;
      ATargetDPI: Integer; AMarginDip: Single): TRect; static;
    /// <summary>Resolve a candidate toast/splash rectangle so it sits cleanly inside AWorkarea without overlapping AObstacles.</summary>
    class function ResolveOverlapFreeRect(const ACandidate, AWorkarea: TRect;
      AAnchor: THbSplashAnchor; const AObstacles: TArray<TRect>;
      ADPI: Integer; AGapDip: Single = 10.0; AMarginDip: Single = 8.0): TRect; static;
    /// <summary>True when the anchor grows upward (bottom row) so stacks grow toward the screen interior.</summary>
    class function AnchorGrowsUpward(AAnchor: THbSplashAnchor): Boolean; static;
    /// <summary>Decoupled desktop partner hooks (obstacle query + modal yield, used by THbToastStack).</summary>
    class procedure RegisterDesktopPartner(const AId: string;
      const AQuery: THbSplashObstacleQueryFunc; const AYieldHook: TProc); static;
    class procedure UnregisterDesktopPartner(const AId: string); static;
    class function CollectRegisteredObstacles: TArray<TRect>; static;
    /// <summary>DIP width for a size preset (ssSmall 300 / ssMedium 400 / ssLarge 540 / ssCustom falls back to AMinWidthDip).</summary>
    class function PresetWidthDip(APreset: THbSplashSizePreset; AMinWidthDip: Integer): Integer; static;
    /// <summary>
    /// Smooth vertical-queue arrival rule: the displayed index adopts a neighbor once the
    /// eased cursor crosses the half-step, snapping exactly at arrival (never overshoots).
    /// </summary>
    class function QueueEaseInOut(AT: Double): Double; static;
    class function QueueArrivalIndex(ACursor, ATargetIndex: Double): Integer; static;
    /// <summary>Slide transition length in ms (~260ms roll-in/roll-out, WO-20261210-022 WP3).</summary>
    class function QueueSlideDurationMs: Double; static;

    property TitleText: string read FTitle;
    property HighlightText: string read FHighlight;
    property DescriptionText: string read FDescription;
    property HideButtonRect: TRect read FHideBtnRect;
    property ActionRects: TArray<TRect> read FActionRects;
    property SpinnerRect: TRect read FSpinnerRect;
    property HiddenByUser: Boolean read FHiddenByUser;
    property ActiveSession: Boolean read FActiveSession;
    property UserMoved: Boolean read FUserMoved;
    property AnimPhase: Single read FAnimPhase;
    property SpinnerAngleDeg: Single read FSpinnerAngleDeg;
    property CountdownRemainingMs: Double read FCountdownRemainingMs;
    property IsMouseHovering: Boolean read FIsMouseHovering write FIsMouseHovering;
    property IsAnimating: Boolean read GetIsAnimating;
    property OuterBorderWidthPx: Single read GetOuterBorderWidthPx;
    property Severity: THbSplashSeverity read FSeverity;
    property AllowActivate: Boolean read FAllowActivate;
    property TopMost: Boolean read FTopMost;
    property OnUserHide: TNotifyEvent read FOnUserHide write FOnUserHide;
    property OnActionClick: THbSplashActionEvent read FOnActionClick write FOnActionClick;
    property OnAutoClosed: TNotifyEvent read FOnAutoClosed write FOnAutoClosed;
    property SizePreset: THbSplashSizePreset read FSizePreset;
    property ShowLiveClock: Boolean read FShowLiveClock;
    property OnOpenMainClick: THbSplashOpenMainEvent read FOnOpenMainClick write FOnOpenMainClick;
    property FollowActiveMonitor: Boolean read FFollowActiveMonitor;
    property ClockRect: TRect read FClockRect;
    property OpenMainRect: TRect read FOpenMainRect;
    property QueueTotal: Integer read FQueueTotal write FQueueTotal;
    property QueueIndex: Integer read FQueueIndex write FQueueIndex;
    property QueuePrevRect: TRect read FQueuePrevRect;
    property QueueNextRect: TRect read FQueueNextRect;
    property QueueDismissRect: TRect read FQueueDismissRect;
    property QueueDismissAllRect: TRect read FQueueDismissAllRect;
    property QueueCursor: Double read FQueueCursor;
    property QueueTargetIndex: Integer read FQueueTargetIndex;
    property QueueViewport: TRect read FQueueViewport;
    property QueueDir: Integer read FQueueDir;
    property QueueDismissedCount: Integer read FQueueDismissedCount;
    property QueueAllDismissed: Boolean read FQueueAllDismissed;
    property OnQueueNav: THbSplashQueueNavEvent read FOnQueueNav write FOnQueueNav;
    property OnQueueDismissed: TNotifyEvent read FOnQueueDismissed write FOnQueueDismissed;
    property LastClockText: string read FLastClockText;
    property QueueItems: TArray<THbSplashOptions> read FQueueItems;
    property ClockIntervalMs: Double read FClockIntervalMs;
    property QueueIntervalMs: Double read FQueueIntervalMs;
  end;

  /// <summary>
  /// Application-wide singleton facade for the lightweight HB Splash window.
  /// </summary>
  THbSplash = class
  private
    class var FInstance: THbSplashForm;
    class function EnsureInstance: THbSplashForm; static;
  public
    class procedure Show(const ATitle, AHighlight, ADescription: string;
      AOwnerForm: TCustomForm = nil); static;
    class procedure ShowOptions(const AOptions: THbSplashOptions); static;
    class procedure Update(const ATitle, AHighlight, ADescription: string); static;
    class procedure UpdateProgress(const AHighlight: string; const ADescription: string = ''); static;
    class procedure Hide; static;
    class procedure Dismiss; static;
    class procedure YieldForModal; static;
    class procedure ReleaseInstance; static;

    class function IsVisible: Boolean; static;
    class function IsActive: Boolean; static;
    class function HiddenByUser: Boolean; static;
    class function InstanceOrNil: THbSplashForm; static;
  end;

implementation

uses
  DeepBase.VCL.HB.Dialogs;

{ THbSplashAction }

class function THbSplashAction.Create(const AActionId, ACaption: string;
  AIsPrimary, ACloseOnClick: Boolean; AOnClick: TNotifyEvent): THbSplashAction;
begin
  Result := Default(THbSplashAction);
  Result.ActionId := AActionId;
  Result.Caption := ACaption;
  Result.IsPrimary := AIsPrimary;
  Result.CloseOnClick := ACloseOnClick;
  Result.OnClick := AOnClick;
end;

{ THbSplashOptions }

class function THbSplashOptions.Create(const ATitle, AHighlight, ADescription: string;
  AOwnerForm: TCustomForm): THbSplashOptions;
begin
  Result := Default(THbSplashOptions);
  Result.Title := ATitle;
  Result.Highlight := AHighlight;
  Result.Description := ADescription;
  Result.HideCaption := '隐藏';
  Result.OwnerForm := AOwnerForm;
  Result.ShowProgress := True;
  Result.MinWidthDip := 0; // 0 = not overridden; SizePreset decides (WO-20261210-022 WP2)
  Result.Severity := ssInfo;
  Result.AllowActivate := False;
  Result.Anchor := saCenter;
  // WO-20261210-022 WP2 defaults: ssMedium = ~400 DIP (work order); legacy
  // MinWidthDip=440 only applies when SizePreset=ssCustom. Clock stays off so
  // existing callers are untouched; FollowActiveMonitor defaults True per WP1.
  Result.SizePreset := ssMedium;
  Result.ShowLiveClock := False;
  Result.FollowActiveMonitor := True; // WO-20261210-022 WP1 default per work order §1
  Result.MultiScroll := False;
  Result.OpenMainHint := '打开主窗口';
  Result.QueueHint := '全部隐藏';
  Result.TopMost := (AOwnerForm = nil);
  Result.AvoidRects := nil;
end;

{ THbSplashForm }

constructor THbSplashForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsNone;
  Position := poDesigned;
  FormStyle := fsNormal;
  DoubleBuffered := True;
  Color := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);
  ControlStyle := ControlStyle + [csOpaque] - [csParentBackground];
  FHideCaption := '隐藏';
  FShowProgress := True;
  FMinWidthDip := 0;
  FSeverity := ssInfo;
  FAutoCloseSec := 0;
  FAllowActivate := False;
  FTopMost := False;
  FAnchor := saCenter;
  FAnchorOffsetYDip := 0.0;
  FCountdownTotalMs := 0.0;
  FCountdownRemainingMs := 0.0;
  FIsMouseHovering := False;
  FHiddenByUser := False;
  FActiveSession := False;
  FUserMoved := False;
  FUsesDwmCorners := False;
  FAnimId := 0;
  FAnimPhase := 0.0;
  FSpinnerAngleDeg := 0.0;
  FHideBtnRect := TRect.Empty;
  FSpinnerRect := TRect.Empty;
  FHoveredActionIdx := -1;
  FPressedActionIdx := -1;
  // WO-20261210-022 defaults (mirror THbSplashOptions.Create):
  FSizePreset := ssMedium;
  FShowLiveClock := False;
  FFollowActiveMonitor := True;
  FQueueTotal := 0;
  FQueueIndex := 0;
  FQueuePrevRect := TRect.Empty;
  FQueueNextRect := TRect.Empty;
  FQueueDismissRect := TRect.Empty;
  FQueueDismissAllRect := TRect.Empty;
  FClockRect := TRect.Empty;
  FOpenMainRect := TRect.Empty;
  FOpenMainPressed := False;
  FQueueCursor := 0.0;
  FQueueAutoAdvanceMs := 0.0;
  FQueueDismissedCount := 0;
  FQueueAllDismissed := False;
  FClockIntervalMs := 1000.0;
  FQueueIntervalMs := 3500.0;
  FQueueTargetIndex := -1;
  FQueueSlideTo := 0.0;
  FQueueDir := 1;
  FQueueViewport := TRect.Empty;
  FTitleRowH := 0;
  FClockAccMs := 0.0;
  FBackBuffer := nil;
  FBackBufferW := 0;
  FBackBufferH := 0;
  FBackBufferResizeCount := 0;
  FLastRgnW := 0;
  FLastRgnH := 0;
  FLastRgnRadius := -1;
  FOwnsWindowRgn := False;
  FRgnCreateCount := 0;
  FRgnCacheHitCount := 0;
  FRepaintRequestCount := 0;
  FClockDirtyPending := False;
  FCountdownDirtyPending := False;
  FLastCountdownBarPx := -1;
  FQueueDirtyPending := False;
  FContentRevision := 0;
  FLastShowRevision := -1;
  FLastShowTitle := '';
  FLastShowHighlight := '';
  FLastShowDescription := '';
  FLastShowWidthDip := 0.0;
  FLastShowHeightDip := 0.0;
  FLastShowLeft := 0;
  FLastShowTop := 0;

  THbTheme.AddListener(OnThemeChanged);
end;

destructor THbSplashForm.Destroy;
begin
  StopAnim;
  FreeAndNil(FBackBuffer);
  FBackBufferW := 0;
  FBackBufferH := 0;
  try
    THbTheme.RemoveListener(OnThemeChanged);
  except
  end;
  if FOwnerForm <> nil then
  begin
    FOwnerForm.RemoveFreeNotification(Self);
    FOwnerForm := nil;
  end;
  inherited Destroy;
end;

procedure THbSplashForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := (Params.Style and not WS_CAPTION and not WS_THICKFRAME) or WS_POPUP;
  Params.ExStyle := (Params.ExStyle or WS_EX_TOOLWINDOW) and not WS_EX_APPWINDOW;
  if not FAllowActivate then
    Params.ExStyle := Params.ExStyle or WS_EX_NOACTIVATE;
  if FTopMost then
    Params.ExStyle := Params.ExStyle or WS_EX_TOPMOST
  else
    Params.ExStyle := Params.ExStyle and not WS_EX_TOPMOST;
  // System drop shadow separates the floating splash card from same-theme host windows.
  Params.WindowClass.Style := Params.WindowClass.Style or CS_DROPSHADOW;
  if (FOwnerForm <> nil) and FOwnerForm.HandleAllocated then
    Params.WndParent := FOwnerForm.Handle
  else if (not FTopMost) and (Application <> nil) and (Application.MainForm <> nil) and
          Application.MainForm.HandleAllocated then
    Params.WndParent := Application.MainForm.Handle
  else
    Params.WndParent := 0;
end;

function THbSplashForm.EnsureBackBuffer(AWidth, AHeight: Integer): TCanvas;
begin
  // WO-20261214-046 WP-1: reuse the off-screen back buffer; only a client-size
  // change (or first allocation) resizes it. Same-size repaints never rebuild.
  Result := nil;
  if (AWidth <= 0) or (AHeight <= 0) then
    Exit;
  if FBackBuffer = nil then
  begin
    FBackBuffer := TBitmap.Create;
    FBackBuffer.PixelFormat := pf32bit;
  end;
  if (FBackBufferW <> AWidth) or (FBackBufferH <> AHeight) then
  begin
    FBackBuffer.Width := AWidth;
    FBackBuffer.Height := AHeight;
    FBackBufferW := AWidth;
    FBackBufferH := AHeight;
    Inc(FBackBufferResizeCount);
  end;
  Result := FBackBuffer.Canvas;
end;

procedure THbSplashForm.NoteRepaintRequest;
begin
  Inc(FRepaintRequestCount);
  if HandleAllocated then
    Invalidate;
end;

procedure THbSplashForm.ClearDirtyFlags;
begin
  FClockDirtyPending := False;
  FCountdownDirtyPending := False;
  FQueueDirtyPending := False;
end;

function THbSplashForm.CountdownBarPxOf(AWidthPx: Integer): Integer;
begin
  // WO-046 WP-2(d): the bottom countdown bar repaints only when its pixel
  // width actually changes. Hover-paused remaining time never changes it.
  Result := -1;
  if (FCountdownTotalMs > 0.0) and (AWidthPx > 0) then
    Result := Round(AWidthPx * EnsureRange(
      Single(FCountdownRemainingMs / FCountdownTotalMs), 0.0, 1.0));
end;

function THbSplashForm.ContentRevisionForTest: Integer;
begin
  Result := FContentRevision;
end;

function THbSplashForm.RepaintRequestCountForTest: Integer;
begin
  Result := FRepaintRequestCount;
end;

function THbSplashForm.RegionCreateCountForTest: Integer;
begin
  Result := FRgnCreateCount;
end;

function THbSplashForm.RegionCacheHitCountForTest: Integer;
begin
  Result := FRgnCacheHitCount;
end;

function THbSplashForm.BackBufferSizeForTest: TSize;
begin
  Result.cx := FBackBufferW;
  Result.cy := FBackBufferH;
end;

function THbSplashForm.BackBufferObjectForTest: TObject;
begin
  Result := FBackBuffer;
end;

function THbSplashForm.BackBufferResizeCountForTest: Integer;
begin
  Result := FBackBufferResizeCount;
end;

procedure THbSplashForm.ResetFlickerCountersForTest;
begin
  FRepaintRequestCount := 0;
  FRgnCreateCount := 0;
  FRgnCacheHitCount := 0;
  FBackBufferResizeCount := 0;
end;

procedure THbSplashForm.NoteRepaintRequestForTest;
begin
  NoteRepaintRequest;
end;

procedure THbSplashForm.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FOwnerForm) then
    FOwnerForm := nil;
end;

function THbSplashForm.EffectivePPI: Integer;
var
  LMon: TMonitor;
begin
  Result := 96;
  if HandleAllocated then
  begin
    Result := GetDpiForWindow(Handle);
    if Result > 0 then Exit;
  end;
  if (FOwnerForm <> nil) and FOwnerForm.HandleAllocated then
  begin
    Result := GetDpiForWindow(FOwnerForm.Handle);
    if Result > 0 then Exit;
  end;
  if (Application <> nil) and (Application.MainForm <> nil) and
     Application.MainForm.HandleAllocated then
  begin
    Result := GetDpiForWindow(Application.MainForm.Handle);
    if Result > 0 then Exit;
  end;
  if (Screen <> nil) and (Screen.PrimaryMonitor <> nil) then
  begin
    LMon := Screen.PrimaryMonitor;
    if LMon.PixelsPerInch > 0 then
      Exit(LMon.PixelsPerInch);
  end;
end;

function THbSplashForm.MeasureHighlightHeight(const AText: string; const ATokens: THbTokens;
  AScale: Single; AContentW: Integer): Integer;
var
  LSz: TSize;
begin
  if Trim(AText) = '' then
    Exit(0);
  LSz := THbTextMeasureCache.MeasureText(0, AText, ATokens.FontFamily,
    ATokens.SizeM * AScale, 1, Max(80, AContentW - Round(24 * AScale)), True);
  Result := Max(Round(34 * AScale), LSz.cy + Round(16 * AScale));
end;

function THbSplashForm.MeasureDescriptionHeight(const AText: string; const ATokens: THbTokens;
  AScale: Single; AContentW: Integer): Integer;
var
  LSz: TSize;
begin
  if Trim(AText) = '' then
    Exit(0);
  LSz := THbTextMeasureCache.MeasureText(0, AText, ATokens.FontFamily,
    ATokens.SizeS * AScale, 0, AContentW, True);
  Result := Max(Round(20 * AScale), LSz.cy + Round(6 * AScale));
end;

procedure THbSplashForm.RecalcBoundsAndPosition(AReposition: Boolean);
var
  LPpi: Integer;
  LScale: Single;
  LTok: THbTokens;
  LW, LH, LPadX, LPadY, LTitleH, LHighlightH, LDescH, LBarH, LActionsH, LCountdownH, LQueueTop: Integer;
  LBtnW, LBtnH, LBtnGap: Integer;
  LContentW: Integer;
  LSz: TSize;
  LWork, LHostRect, LBounds: TRect;
  LLeft, LTop, LBtnTop, LBtnX, LBtnY: Integer;
  LRadius: Integer;
  LEffActions: TArray<THbSplashAction>;
  I, LActionRowStartY: Integer;
  LWidths: TArray<Integer>;
begin
  { WO-20261210-022 WP1: size clamp, DPI scale, and placement resolve against
    the SAME target monitor so primary vs secondary monitor DPI never diverges. }
  if AReposition then
    ResolveTargetSurface(LWork, LPpi)
  else
  begin
    LPpi := Max(96, EffectivePPI);
    LWork := ResolveTargetWorkarea;
  end;
  LPpi := Max(96, LPpi);
  LScale := LPpi / 96.0;
  LTok := THbTheme.Tokens;

  LPadX := Round(24 * LScale);
  LPadY := Round(20 * LScale);

  // WO-20261210-022 WP2: preset widths clamp AFTER CC-1 floor so ssSmall stays ~300 DIP.
  // Explicit MinWidthDip > 0 is honored (compat); otherwise SizePreset decides.
  LW := Round(PresetWidthDip(FSizePreset, FMinWidthDip) * LScale);
  LW := EnsureRange(LW, Round(256 * LScale),
    Max(Round(320 * LScale), Round(LWork.Width * 0.55)));
  LContentW := Max(Round(200 * LScale), LW - LPadX * 2);

  LEffActions := EffectiveActions;
  LBtnH := Round(28 * LScale);
  LBtnGap := Round(8 * LScale);
  SetLength(LWidths, Length(LEffActions));
  for I := 0 to High(LEffActions) do
  begin
    LSz := THbTextMeasureCache.MeasureText(0, LEffActions[I].Caption, LTok.FontFamily,
      LTok.SizeS * LScale, 1, LContentW, False);
    LWidths[I] := Max(Round(62 * LScale), LSz.cx + Round(24 * LScale));
  end;

  if Length(LEffActions) = 1 then
    LBtnW := LWidths[0]
  else
    LBtnW := 0;

  // Reserve space on the left of the title row for the animated activity spinner.
  LSz := THbTextMeasureCache.MeasureText(0, FTitle, LTok.FontFamily,
    LTok.SizeL * LScale, 1,
    Max(80, LContentW - LBtnW - Round(42 * LScale)), True);
  LTitleH := Max(LBtnH, LSz.cy + Round(4 * LScale));

  LHighlightH := MeasureHighlightHeight(FHighlight, LTok, LScale, LContentW);
  LDescH := MeasureDescriptionHeight(FDescription, LTok, LScale, LContentW);

  { WO-20261210-022 WP3: a multi-item queue keeps ONE fixed viewport sized by
    the tallest queued card, so cards roll through a stable window instead
    of resizing / jumping the floating layer on every item change. }
  if (FQueueTotal > 1) and (Length(FQueueItems) > 0) then
    for I := 0 to High(FQueueItems) do
    begin
      LSz := THbTextMeasureCache.MeasureText(0, FQueueItems[I].Title, LTok.FontFamily,
        LTok.SizeL * LScale, 1, Max(80, LContentW - LBtnW - Round(42 * LScale)), True);
      LTitleH := Max(LTitleH, Max(LBtnH, LSz.cy + Round(4 * LScale)));
      LHighlightH := Max(LHighlightH,
        MeasureHighlightHeight(FQueueItems[I].Highlight, LTok, LScale, LContentW));
      LDescH := Max(LDescH,
        MeasureDescriptionHeight(FQueueItems[I].Description, LTok, LScale, LContentW));
    end;

  if FShowProgress then
    LBarH := Round(7 * LScale)
  else
    LBarH := 0;

  if Length(LEffActions) > 1 then
    LActionsH := LBtnH
  else
    LActionsH := 0;

  if FCountdownTotalMs > 0 then
    LCountdownH := Round(6 * LScale)
  else
    LCountdownH := 0;

  // WO-20261210-022 WP3: queue indicator row height is folded into LH below.

  LH := LPadY + LTitleH;
  if LHighlightH > 0 then
    Inc(LH, Round(12 * LScale) + LHighlightH);
  if LDescH > 0 then
    Inc(LH, Round(10 * LScale) + LDescH);
  { WP3: title row + card body viewport (hit rects and paint share this). }
  FTitleRowH := LTitleH;
  FQueueViewport := Rect(LPadX, LPadY + LTitleH, LPadX + LContentW, LH);
  if LBarH > 0 then
    Inc(LH, Round(16 * LScale) + LBarH);
  if LActionsH > 0 then
    Inc(LH, Round(14 * LScale) + LActionsH);
  Inc(LH, LPadY + LCountdownH);
  // WO-20261210-022 WP3: queue row (1/N, up/down, dismiss) height, only when queue > 1.
  if FQueueTotal > 1 then
    Inc(LH, Round(10 * LScale) + Round(26 * LScale));
  if FShowLiveClock then
    Inc(LH, 0); // clock lives inside the title row; no extra height
  LH := EnsureRange(LH, Round(116 * LScale), Max(Round(240 * LScale), Round(LWork.Height * 0.6)));

  if AReposition then
  begin
    if FAnchor = saCenter then
    begin
      // Frozen legacy behavior when owner-bound without stack offset; desktop stacks grow downward from center.
      if (FAnchorOffsetYDip = 0.0) and (FOwnerForm <> nil) and FOwnerForm.Visible and
         FOwnerForm.HandleAllocated and (not IsIconic(FOwnerForm.Handle)) then
      begin
        GetWindowRect(FOwnerForm.Handle, LHostRect);
        LLeft := LHostRect.Left + (LHostRect.Width - LW) div 2;
        LTop := LHostRect.Top + (LHostRect.Height - LH) div 2;
      end
      else
      begin
        LBounds := ResolveAnchorRect(LWork, FAnchor, LW, LH, Round(16 * LScale));
        if FAnchorOffsetYDip <> 0.0 then
          LBounds.Top := LBounds.Top + Round(FAnchorOffsetYDip * LScale);
        LLeft := LBounds.Left;
        LTop := LBounds.Top;
      end;
    end
    else
    begin
      LBounds := ResolveAnchorRect(LWork, FAnchor, LW, LH, Round(16 * LScale));
      // ToastStack vertical stacking: bottom-row anchors grow upward, others downward.
      if FAnchorOffsetYDip <> 0.0 then
      begin
        if AnchorGrowsUpward(FAnchor) then
          LBounds.Top := LBounds.Top - Round(FAnchorOffsetYDip * LScale)
        else
          LBounds.Top := LBounds.Top + Round(FAnchorOffsetYDip * LScale);
      end;
      LLeft := LBounds.Left;
      LTop := LBounds.Top;
    end;
    if Length(FAvoidRects) > 0 then
      LBounds := ResolveOverlapFreeRect(Rect(LLeft, LTop, LLeft + LW, LTop + LH),
        LWork, FAnchor, FAvoidRects, LPpi, 10.0, 8.0)
    else
      LBounds := THbMonitorGuardMath.ClampOverlayToWorkarea(
        Rect(LLeft, LTop, LLeft + LW, LTop + LH), LWork, LPpi, 8.0);
    SetBounds(LBounds.Left, LBounds.Top, LBounds.Width, LBounds.Height);
  end
  else
    SetBounds(Left, Top, LW, LH);
  FWidthDip := Width / Max(1.0, LScale);
  FHeightDip := Height / Max(1.0, LScale);

  SetLength(FActionRects, Length(LEffActions));
  if Length(LEffActions) = 1 then
  begin
    LBtnTop := LPadY + Max(0, (LTitleH - LBtnH) div 2);
    FActionRects[0] := Rect(LW - LPadX - LWidths[0], LBtnTop, LW - LPadX, LBtnTop + LBtnH);
    FHideBtnRect := FActionRects[0];
  end
  else if Length(LEffActions) > 1 then
  begin
    LActionRowStartY := LH - LPadY - LCountdownH - LBtnH;
    LBtnX := LW - LPadX;
    for I := High(LEffActions) downto 0 do
    begin
      LBtnY := LActionRowStartY;
      FActionRects[I] := Rect(LBtnX - LWidths[I], LBtnY, LBtnX, LBtnY + LBtnH);
      LBtnX := FActionRects[I].Left - LBtnGap;
    end;
    FHideBtnRect := FActionRects[High(FActionRects)];
  end
  else
    FHideBtnRect := TRect.Empty;

  FSpinnerRect := Rect(LPadX, LPadY + Max(0, (LTitleH - Round(20 * LScale)) div 2),
    LPadX + Round(20 * LScale),
    LPadY + Max(0, (LTitleH - Round(20 * LScale)) div 2) + Round(20 * LScale));

  // WO-20261210-022 WP2/WP3 hit rects (all zero-child-HWND, drawn in OnPaint).
  FClockRect := TRect.Empty;
  FOpenMainRect := TRect.Empty;
  FQueuePrevRect := TRect.Empty;
  FQueueNextRect := TRect.Empty;
  FQueueDismissRect := TRect.Empty;
  FQueueDismissAllRect := TRect.Empty;
  if FShowLiveClock or Assigned(FOnOpenMainClick) then
  begin
    // Title row right cluster: [clock text][open-main icon 28 DIP square].
    // Icon is pinned to the right padding edge; clock sits left of it.
    if Assigned(FOnOpenMainClick) then
    begin
      // Pin to the right edge, or immediately left of the single hide pill.
      if (Length(LEffActions) = 1) and (Length(FActionRects) = 1) then
        FOpenMainRect := Rect(FActionRects[0].Left - Round(8 * LScale) - Round(28 * LScale), LPadY,
          FActionRects[0].Left - Round(8 * LScale), LPadY + Round(28 * LScale))
      else
        FOpenMainRect := Rect(LW - LPadX - Round(28 * LScale), LPadY,
          LW - LPadX, LPadY + Round(28 * LScale));
    end;
    if FShowLiveClock then
    begin
      if FOpenMainRect.IsEmpty then
        FClockRect := Rect(LW - LPadX - Round(72 * LScale), LPadY,
          LW - LPadX, LPadY + Round(28 * LScale))
      else
        FClockRect := Rect(FOpenMainRect.Left - Round(6 * LScale) - Round(72 * LScale), LPadY,
          FOpenMainRect.Left - Round(6 * LScale), LPadY + Round(28 * LScale));
    end;
  end;
  if FQueueTotal > 1 then
  begin
    // Queue row just above the bottom padding (below actions row when present).
    LQueueTop := LH - LPadY - LCountdownH - Round(26 * LScale);
    if Length(LEffActions) > 1 then
      Dec(LQueueTop, LBtnH + Round(10 * LScale));
    // [dismiss] [dismiss-all] ........... [prev][1/N][next]
    FQueueDismissRect := Rect(LPadX, LQueueTop, LPadX + Round(72 * LScale),
      LQueueTop + Round(26 * LScale));
    FQueueDismissAllRect := Rect(FQueueDismissRect.Right + Round(8 * LScale), LQueueTop,
      FQueueDismissRect.Right + Round(8 * LScale) + Round(84 * LScale),
      LQueueTop + Round(26 * LScale));
    FQueueNextRect := Rect(LW - LPadX - Round(28 * LScale), LQueueTop,
      LW - LPadX, LQueueTop + Round(26 * LScale));
    FQueuePrevRect := Rect(FQueueNextRect.Left - Round(6 * LScale) - Round(28 * LScale), LQueueTop,
      FQueueNextRect.Left - Round(6 * LScale), LQueueTop + Round(26 * LScale));
  end;

  if HandleAllocated then
  begin
    LRadius := Round(LTok.RadiusL * LScale);
    ApplyWindowChrome(LRadius);
  end;
end;

procedure THbSplashForm.ApplyWindowChrome(ARadiusPx: Integer);
var
  LRgn: HRGN;
begin
  if not HandleAllocated then Exit;
  // Prefer native Win11 DWM rounded corners + shadow so the border stays crisp;
  // fall back to a Win32 rounded region on older Windows builds.
  // WO-20261214-046 WP-3: cache (width, height, radius); skip HRGN rebuild +
  // SetWindowRgn when nothing changed. DWM-branch state is part of the key:
  // switching DWM -> fallback always clears FUsesDwmCorners first.
  if HbTrySetDwmRoundedCorners(Handle) then
  begin
    // DWM owns the rounding, but the cached key must still match: a resize or a
    // radius change must reset the fallback region bookkeeping so a later
    // DWM -> fallback switch cannot reuse a stale (width, height, radius) hit.
    if FUsesDwmCorners and (FLastRgnW = Width) and (FLastRgnH = Height) and
       (FLastRgnRadius = ARadiusPx) then
      Inc(FRgnCacheHitCount)
    else
    begin
      SetWindowRgn(Handle, 0, True);
      FUsesDwmCorners := True;
      FOwnsWindowRgn := False;
      FLastRgnW := Width;
      FLastRgnH := Height;
      FLastRgnRadius := ARadiusPx;
    end;
  end
  else
  begin
    FUsesDwmCorners := False;
    if (FLastRgnW = Width) and (FLastRgnH = Height) and
       (FLastRgnRadius = ARadiusPx) and FOwnsWindowRgn then
    begin
      Inc(FRgnCacheHitCount);
      Exit;
    end;
    LRgn := CreateRoundRectRgn(0, 0, Width + 1, Height + 1, ARadiusPx * 2, ARadiusPx * 2);
    Inc(FRgnCreateCount);
    if LRgn <> 0 then
    begin
      if SetWindowRgn(Handle, LRgn, True) <> 0 then
      begin
        // System now owns the HRGN (do not delete); previous one was released
        // by the window when this region replaced it.
        FOwnsWindowRgn := True;
        FLastRgnW := Width;
        FLastRgnH := Height;
        FLastRgnRadius := ARadiusPx;
      end
      else
        DeleteObject(LRgn);
    end;
  end;
end;

function THbSplashForm.GetIsAnimating: Boolean;
begin
  Result := FAnimId <> 0;
end;

function THbSplashForm.GetOuterBorderWidthPx: Single;
var
  LScale: Single;
begin
  LScale := Max(96, EffectivePPI) / 96.0;
  Result := Max(2.0, 2.0 * LScale);
end;

class function THbSplashForm.ComputeOuterBorderColor(const ATokens: THbTokens;
  AIsDark: Boolean): TAlphaColor;
begin
  // Deliberately high-contrast accent border so the floating splash never blends
  // into a same-theme host window underneath it.
  if AIsDark then
    Result := BlendAlphaColor(ATokens.Primary, TAlphaColor($FFFFFFFF), 0.30)
  else
    Result := BlendAlphaColor(ATokens.Ink, ATokens.Primary, 0.45);
end;

class function THbSplashForm.ComputeAccentColor(const ATokens: THbTokens;
  ASeverity: THbSplashSeverity): TAlphaColor;
begin
  case ASeverity of
    ssSuccess: Result := ATokens.Success;
    ssWarn:    Result := ATokens.Warning;
    ssDanger:  Result := ATokens.Danger;
  else
    Result := ATokens.Primary;
  end;
end;

class function THbSplashForm.StepCountdownMs(ARemainingMs, ADeltaMs: Double;
  AIsHovered: Boolean): Double;
begin
  if ARemainingMs <= 0.0 then
    Exit(0.0);
  if AIsHovered or (ADeltaMs <= 0.0) then
    Exit(ARemainingMs);
  Result := Max(0.0, ARemainingMs - ADeltaMs);
end;

function THbSplashForm.EffectiveActions: TArray<THbSplashAction>;
var
  Count, I: Integer;
  Cap: string;
begin
  Count := Min(3, Length(FActions));
  if Count > 0 then
  begin
    SetLength(Result, Count);
    for I := 0 to Count - 1 do
      Result[I] := FActions[I];
    Exit;
  end;
  Cap := FHideCaption;
  if Cap = '' then
    Cap := '隐藏';
  Result := [THbSplashAction.Create('hide', Cap, False, True, nil)];
end;

procedure THbSplashForm.SetAnchorOffsetYDip(AYOffsetDip: Single);
begin
  FAnchorOffsetYDip := AYOffsetDip;
end;

procedure THbSplashForm.StartAnim;
var
  LIntervalMs: Double;
begin
  // WO-20261210-022: live clock and multi-item queue also need the tick loop
  // even when progress/countdown are off (hidden => loop stops, see OnAnimTick).
  if (not FShowProgress) and (FCountdownTotalMs <= 0.0) and
     (not FShowLiveClock) and (FQueueTotal <= 1) then
  begin
    StopAnim;
    Exit;
  end;
  // A splash window's primary job is proving background work is alive: never
  // freeze into a static image when PerfTier degrades (e.g. RDP); step down to
  // a lightweight 120ms cadence instead.
  if THbPerfTier.CanAnimate then
    LIntervalMs := 33.0
  else
    LIntervalMs := 120.0;
  if FAnimId = 0 then
    FAnimId := THbAnimationScheduler.Instance.Subscribe(OnAnimTick, LIntervalMs);
end;

procedure THbSplashForm.StopAnim;
begin
  if FAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
    FAnimId := 0;
  end;
end;

procedure THbSplashForm.AdvanceAnimState(ADeltaMs: Double);
var
  LNowText: string;
begin
  if ADeltaMs <= 0 then Exit;
  if FShowProgress then
  begin
    FAnimPhase := FAnimPhase + Single(ADeltaMs) / 1200.0;
    if FAnimPhase >= 1.0 then
      FAnimPhase := FAnimPhase - Floor(FAnimPhase);
    // ~320 deg/sec smooth rotation for the activity spinner
    FSpinnerAngleDeg := FSpinnerAngleDeg + Single(ADeltaMs) * 0.32;
    if FSpinnerAngleDeg >= 360.0 then
      FSpinnerAngleDeg := FSpinnerAngleDeg - Floor(FSpinnerAngleDeg / 360.0) * 360.0;
  end;
  if FCountdownTotalMs > 0.0 then
    FCountdownRemainingMs := StepCountdownMs(FCountdownRemainingMs, ADeltaMs, FIsMouseHovering);
  // WO-20261210-022 WP3: smooth queue cursor + hover-paused auto-advance.
  AdvanceQueue(ADeltaMs);
  // WO-20261210-022 WP2: live clock refresh (1s granularity via text compare).
  if FShowLiveClock and Visible then
  begin
    { Resolve at most once per FClockIntervalMs (1s); the text compare
      then limits repaints to real minute changes. Hidden = no work. }
    FClockAccMs := FClockAccMs + ADeltaMs;
    if (FLastClockText = '') or (FClockAccMs >= FClockIntervalMs) then
    begin
      FClockAccMs := 0.0;
      LNowText := ResolveClockText;
      if LNowText <> FLastClockText then
      begin
        FLastClockText := LNowText;
        // WO-046 WP-2(c): clock text changed => dirty (at most once per second).
        FClockDirtyPending := True;
      end;
    end;
  end;
end;

procedure THbSplashForm.OnAnimTick(ADeltaMs: Double);
var
  LBarPx: Integer;
begin
  // Hidden => clock stops refreshing and queue pauses (WO-022 WP2/WP3).
  if (not Visible) or ((not FShowProgress) and (FCountdownTotalMs <= 0.0) and
     (not FShowLiveClock) and (FQueueTotal <= 1)) or (not HandleAllocated) then
  begin
    StopAnim;
    Exit;
  end;
  // WO-20261214-046 WP-2: dirty-flag repaint. Repaint only when something
  // actually changed: (a) progress on, (b) queue slide in flight,
  // (c) live-clock text changed, (d) countdown bar pixel width changed.
  // The 3.5s queue-dwell period therefore does zero repaints.
  ClearDirtyFlags;
  AdvanceAnimState(ADeltaMs);
  if (FCountdownTotalMs > 0.0) and (FCountdownRemainingMs <= 0.0) then
  begin
    DismissSplash;
    if Assigned(FOnAutoClosed) then
      FOnAutoClosed(Self);
    Exit;
  end;
  LBarPx := CountdownBarPxOf(ClientWidth);
  if LBarPx <> FLastCountdownBarPx then
  begin
    FLastCountdownBarPx := LBarPx;
    FCountdownDirtyPending := True;
  end;
  if FShowProgress or (FQueueTargetIndex >= 0) or FQueueDirtyPending or
     FClockDirtyPending or FCountdownDirtyPending then
    NoteRepaintRequest;
end;

procedure THbSplashForm.AdvanceAnimationForTest(ADeltaMs: Double);
begin
  AdvanceAnimState(ADeltaMs);
end;

procedure THbSplashForm.TickForTest(ADeltaMs: Double);
var
  LWasVisible: Boolean;
begin
  // WO-046: headless tests never create a desktop window; borrow the tick
  // path by treating the form as visible for this one call only.
  LWasVisible := Visible;
  if not LWasVisible then
    Visible := True;
  try
    OnAnimTick(ADeltaMs);
  finally
    Visible := LWasVisible;
  end;
end;

procedure THbSplashForm.TriggerUserHide;
begin
  FHiddenByUser := True;
  FHoveredActionIdx := -1;
  FPressedActionIdx := -1;
  Cursor := crDefault;
  StopAnim;
  if HandleAllocated then
    ShowWindow(Handle, SW_HIDE);
  Visible := False;
  if Assigned(FOnUserHide) then
    FOnUserHide(Self);
end;

procedure THbSplashForm.TriggerActionAt(AIndex: Integer);
var
  LEff: TArray<THbSplashAction>;
  LAct: THbSplashAction;
begin
  LEff := EffectiveActions;
  if (AIndex < 0) or (AIndex >= Length(LEff)) then
    Exit;
  LAct := LEff[AIndex];
  if (Length(FActions) = 0) and (LAct.ActionId = 'hide') then
  begin
    TriggerUserHide;
    Exit;
  end;
  if LAct.CloseOnClick then
    DismissSplash;
  if Assigned(LAct.OnClick) then
    LAct.OnClick(Self);
  if Assigned(FOnActionClick) then
    FOnActionClick(Self, LAct.ActionId);
end;

procedure THbSplashForm.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  I, NewHover: Integer;
begin
  inherited;
  FIsMouseHovering := PtInRect(ClientRect, Point(X, Y));
  NewHover := -1;
  for I := 0 to High(FActionRects) do
  begin
    if PtInRect(FActionRects[I], Point(X, Y)) then
    begin
      NewHover := I;
      Break;
    end;
  end;
  if NewHover <> FHoveredActionIdx then
  begin
    FHoveredActionIdx := NewHover;
    if FHoveredActionIdx >= 0 then
      Cursor := crHandPoint
    else
      Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbSplashForm.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  inherited;
  if Button = mbLeft then
  begin
    if (not FOpenMainRect.IsEmpty) and PtInRect(FOpenMainRect, Point(X, Y)) then
    begin
      FOpenMainPressed := True;
      Invalidate;
      Exit;
    end;
    for I := 0 to High(FActionRects) do
    begin
      if PtInRect(FActionRects[I], Point(X, Y)) then
      begin
        FPressedActionIdx := I;
        Invalidate;
        Break;
      end;
    end;
  end;
end;

procedure THbSplashForm.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
begin
  inherited;
  if FOpenMainPressed then
  begin
    FOpenMainPressed := False;
    if (Button = mbLeft) and (not FOpenMainRect.IsEmpty) and
       PtInRect(FOpenMainRect, Point(X, Y)) then
    begin
      FireOpenMainClick;
      Exit;
    end;
    Invalidate;
  end;
  // WP3 queue hit rects (zero child HWND, resolved on MouseUp).
  if (Button = mbLeft) and (FQueueTotal > 1) then
  begin
    if (not FQueuePrevRect.IsEmpty) and PtInRect(FQueuePrevRect, Point(X, Y)) then
    begin
      FireQueueNav(-1);
      RequestQueueNav(-1);
      Exit;
    end;
    if (not FQueueNextRect.IsEmpty) and PtInRect(FQueueNextRect, Point(X, Y)) then
    begin
      FireQueueNav(1);
      RequestQueueNav(1);
      Exit;
    end;
    if (not FQueueDismissAllRect.IsEmpty) and PtInRect(FQueueDismissAllRect, Point(X, Y)) then
    begin
      HandleQueueDismissAll;
      Exit;
    end;
    if (not FQueueDismissRect.IsEmpty) and PtInRect(FQueueDismissRect, Point(X, Y)) then
    begin
      HandleQueueDismissCurrent;
      Exit;
    end;
  end;
  LIdx := FPressedActionIdx;
  if LIdx >= 0 then
  begin
    FPressedActionIdx := -1;
    if (Button = mbLeft) and (LIdx <= High(FActionRects)) and
       PtInRect(FActionRects[LIdx], Point(X, Y)) then
      TriggerActionAt(LIdx)
    else
      Invalidate;
  end;
end;

procedure THbSplashForm.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  FIsMouseHovering := False;
  if (FHoveredActionIdx >= 0) or (FPressedActionIdx >= 0) then
  begin
    FHoveredActionIdx := -1;
    FPressedActionIdx := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbSplashForm.OnThemeChanged(Sender: TObject);
begin
  if csDestroying in ComponentState then Exit;
  Color := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);
  if Visible then
    NoteRepaintRequest; // WO-046 WP-1: counted repaint via back buffer
end;

procedure THbSplashForm.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbSplashForm.WMHbThemeChanged(var Message: TMessage);
begin
  OnThemeChanged(Self);
end;

procedure THbSplashForm.WMDpiChanged(var Message: TMessage);
begin
  inherited;
  RecalcBoundsAndPosition(False);
  NoteRepaintRequest; // WO-046 WP-1: counted repaint via back buffer
end;

procedure THbSplashForm.WMNCHitTest(var Message: TWMNCHitTest);
var
  LPt: TPoint;
  I: Integer;
begin
  inherited;
  LPt := ScreenToClient(Point(Message.XPos, Message.YPos));
  if (not FOpenMainRect.IsEmpty) and PtInRect(FOpenMainRect, LPt) then
  begin
    Message.Result := HTCLIENT;
    Exit;
  end;
  if (FQueueTotal > 1) and
     ((not FQueuePrevRect.IsEmpty) and PtInRect(FQueuePrevRect, LPt) or
      (not FQueueNextRect.IsEmpty) and PtInRect(FQueueNextRect, LPt) or
      (not FQueueDismissRect.IsEmpty) and PtInRect(FQueueDismissRect, LPt) or
      (not FQueueDismissAllRect.IsEmpty) and PtInRect(FQueueDismissAllRect, LPt)) then
  begin
    Message.Result := HTCLIENT;
    Exit;
  end;
  for I := 0 to High(FActionRects) do
  begin
    if PtInRect(FActionRects[I], LPt) then
    begin
      Message.Result := HTCLIENT;
      Exit;
    end;
  end;
  if PtInRect(ClientRect, LPt) then
    Message.Result := HTCAPTION;
end;

procedure THbSplashForm.WMMouseActivate(var Message: TWMMouseActivate);
begin
  if not FAllowActivate then
    Message.Result := MA_NOACTIVATE
  else
    inherited;
end;

procedure THbSplashForm.WMExitSizeMove(var Message: TMessage);
var
  LMon: TMonitor;
  LWork, LClamped: TRect;
  LPpi: Integer;
begin
  inherited;
  FUserMoved := True;
  if not HandleAllocated then Exit;
  LMon := Screen.MonitorFromWindow(Handle, mdNearest);
  if LMon <> nil then
  begin
    LWork := LMon.WorkareaRect;
    LPpi := Max(96, EffectivePPI);
    LClamped := THbMonitorGuardMath.ClampWindowToWorkarea(
      BoundsRect, LWork, LPpi, 32.0, 0.92, 48.0, False);
    if LClamped <> BoundsRect then
      SetBounds(LClamped.Left, LClamped.Top, LClamped.Width, LClamped.Height);
  end;
end;

procedure THbSplashForm.ApplyOptionsInternal(const AOptions: THbSplashOptions);
var
  I, LCount: Integer;
begin
  // WO-046 WP-3: revision bumps ONLY when visually relevant content changes,
  // so an identical re-show keeps FContentRevision = FLastShowRevision
  // (skip path). Callback/owner swaps alone do not invalidate the surface.
  if (AOptions.Title <> FTitle) or (AOptions.Highlight <> FHighlight) or
     (AOptions.Description <> FDescription) or
     (AOptions.Severity <> FSeverity) or
     (AOptions.ShowProgress <> FShowProgress) or
     (AOptions.ShowLiveClock <> FShowLiveClock) or
     (AOptions.SizePreset <> FSizePreset) or
     (AOptions.MinWidthDip <> FMinWidthDip) or
     (AOptions.AutoCloseSec <> FAutoCloseSec) or
     // MultiScroll has no state field of its own; a non-empty QueueItems
     // payload is the only thing that changes the surface, so the length
     // compare below covers it.
     (Length(AOptions.Actions) <> Length(FActions)) or
     (Length(AOptions.QueueItems) <> Length(FQueueItems)) then
    Inc(FContentRevision);
  FTitle := AOptions.Title;
  FHighlight := AOptions.Highlight;
  FDescription := AOptions.Description;
  if AOptions.HideCaption <> '' then
    FHideCaption := AOptions.HideCaption
  else
    FHideCaption := '隐藏';
  FShowProgress := AOptions.ShowProgress;
  if AOptions.MinWidthDip > 0 then
    FMinWidthDip := Max(0, AOptions.MinWidthDip)
  else
    FMinWidthDip := 0;
  FSeverity := AOptions.Severity;
  LCount := Min(3, Length(AOptions.Actions));
  SetLength(FActions, LCount);
  for I := 0 to LCount - 1 do
    FActions[I] := AOptions.Actions[I];
  FAutoCloseSec := Max(0, AOptions.AutoCloseSec);
  if FAutoCloseSec > 0 then
  begin
    FCountdownTotalMs := FAutoCloseSec * 1000.0;
    FCountdownRemainingMs := FCountdownTotalMs;
  end
  else
  begin
    FCountdownTotalMs := 0.0;
    FCountdownRemainingMs := 0.0;
  end;
  FAllowActivate := AOptions.AllowActivate;
  FTopMost := AOptions.TopMost;
  FAvoidRects := Copy(AOptions.AvoidRects);
  FAnchor := AOptions.Anchor;
  FOnActionClick := AOptions.OnActionClick;
  FOnAutoClosed := AOptions.OnAutoClosed;
  // WO-20261210-022 WP2: copy preset/clock/open-main/follow-monitor.
  FSizePreset := AOptions.SizePreset;
  FShowLiveClock := AOptions.ShowLiveClock;
  FOnOpenMainClick := AOptions.OnOpenMainClick;
  FFollowActiveMonitor := AOptions.FollowActiveMonitor;
  if not FShowLiveClock then
    FLastClockText := '';
  // WO-20261210-022 WP3: MultiScroll adopts the queue payload; the first
  // item becomes the visible card and FQueueTotal tracks the payload.
  FQueueItems := AOptions.QueueItems;
  if AOptions.MultiScroll and (Length(AOptions.QueueItems) > 0) then
  begin
    FQueueTotal := Length(AOptions.QueueItems);
    FQueueIndex := 0;
    FQueueCursor := 0.0;
    FQueueAutoAdvanceMs := 0.0;
    FQueueDismissedCount := 0;
    FQueueAllDismissed := False;
    FQueueTargetIndex := -1;
    FQueueDir := 1;
    { The first queued item is the visible card. }
    ApplyQueueDisplay(0, True);
  end
  else if Length(AOptions.QueueItems) > 0 then
  begin
    FQueueTotal := Length(AOptions.QueueItems);
    if FQueueIndex >= FQueueTotal then
      FQueueIndex := 0;
    FQueueCursor := FQueueIndex;
  end;
  FIsMouseHovering := False;
  FHoveredActionIdx := -1;
  FPressedActionIdx := -1;
end;

procedure THbSplashForm.PrepareLayoutForTest(const AOptions: THbSplashOptions);
begin
  ApplyOptionsInternal(AOptions);
  FHiddenByUser := False;
  FActiveSession := True;
  FUserMoved := False;
  FAnimPhase := 0.0;
  FSpinnerAngleDeg := 0.0;
  HandleNeeded;
  RecalcBoundsAndPosition(True);
  FLastCountdownBarPx := CountdownBarPxOf(ClientWidth);
end;

procedure THbSplashForm.ShowSplash(const AOptions: THbSplashOptions);
var
  LOldOwner: TCustomForm;
  LExStyle, LNewExStyle: NativeInt;
  LShowFlags: UINT;
  LInsertAfter, LPrevActive, LPrevFocus: HWND;
  LContentChanged, LBoundsChanged, LWasVisible, LOldTopMost: Boolean;
  LOldLeft, LOldTop, LOldWidth, LOldHeight: Integer;
begin
  LOldOwner := FOwnerForm;
  LOldTopMost := FTopMost;
  LWasVisible := Visible;
  LOldLeft := Left;
  LOldTop := Top;
  LOldWidth := Width;
  LOldHeight := Height;

  if (LOldOwner <> nil) and (LOldOwner <> AOptions.OwnerForm) then
    LOldOwner.RemoveFreeNotification(Self);
  FOwnerForm := AOptions.OwnerForm;
  if FOwnerForm <> nil then
    FOwnerForm.FreeNotification(Self);

  ApplyOptionsInternal(AOptions);
  FHiddenByUser := False;
  FActiveSession := True;
  FUserMoved := False;
  FAnimPhase := 0.0;
  FSpinnerAngleDeg := 0.0;
  FClockAccMs := 0.0;
  if FShowLiveClock then
    FLastClockText := ''; // resolved on the first visible tick (ResolveClockText)

  if HandleAllocated and
     ((LOldOwner <> FOwnerForm) or ((FOwnerForm = nil) and (LOldTopMost <> FTopMost))) then
    RecreateWnd;
  HandleNeeded;

  // WO-20261214-046 WP-3: already visible + identical content/bounds => skip
  // SetWindowLongPtr/ShowWindow/RedrawWindow entirely (zero-flash refresh).
  RecalcBoundsAndPosition(True);
  LContentChanged :=
    (FTitle <> FLastShowTitle) or (FHighlight <> FLastShowHighlight) or
    (FDescription <> FLastShowDescription);
  LBoundsChanged :=
    (Abs(FWidthDip - FLastShowWidthDip) > 0.5) or
    (Abs(FHeightDip - FLastShowHeightDip) > 0.5) or
    (Left <> FLastShowLeft) or (Top <> FLastShowTop);
  if LWasVisible and HandleAllocated and (not LContentChanged) and (not LBoundsChanged) and
     (FContentRevision = FLastShowRevision) and (FTopMost = LOldTopMost) then
  begin
    if FTopMost then
      SetWindowPos(Handle, HWND_TOPMOST, 0, 0, 0, 0,
        SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
    StartAnim;
    Exit;
  end;

  LExStyle := GetWindowLongPtr(Handle, GWL_EXSTYLE);
  LNewExStyle := LExStyle;
  if FAllowActivate then
    LNewExStyle := LNewExStyle and not NativeInt(WS_EX_NOACTIVATE)
  else
    LNewExStyle := LNewExStyle or NativeInt(WS_EX_NOACTIVATE);
  if FTopMost then
    LNewExStyle := LNewExStyle or NativeInt(WS_EX_TOPMOST)
  else
    LNewExStyle := LNewExStyle and not NativeInt(WS_EX_TOPMOST);
  if LNewExStyle <> LExStyle then
    SetWindowLongPtr(Handle, GWL_EXSTYLE, LNewExStyle);

  LShowFlags := SWP_SHOWWINDOW;
  if not FAllowActivate then
    LShowFlags := LShowFlags or SWP_NOACTIVATE;

  if FTopMost then
    LInsertAfter := HWND_TOPMOST
  else if (LExStyle and NativeInt(WS_EX_TOPMOST)) <> 0 then
    LInsertAfter := HWND_NOTOPMOST
  else
    LInsertAfter := HWND_TOP;

  LPrevActive := 0;
  LPrevFocus := 0;
  if not FAllowActivate then
  begin
    LPrevActive := GetActiveWindow;
    LPrevFocus := GetFocus;
  end;

  if (not LWasVisible) or (Left <> LOldLeft) or (Top <> LOldTop) or
     (Width <> LOldWidth) or (Height <> LOldHeight) or (FTopMost <> LOldTopMost) or
     (FTopMost and ((GetWindowLongPtr(Handle, GWL_EXSTYLE) and NativeInt(WS_EX_TOPMOST)) = 0)) then
  begin
    if not Visible then
      Visible := True;
    if not FAllowActivate then
      ShowWindow(Handle, SW_SHOWNOACTIVATE)
    else
      ShowWindow(Handle, SW_SHOW);
    SetWindowPos(Handle, LInsertAfter, Left, Top, Width, Height, LShowFlags);
  end
  else if FTopMost then
    SetWindowPos(Handle, HWND_TOPMOST, 0, 0, 0, 0,
      SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);

  if (not FAllowActivate) and (LPrevActive <> 0) and (LPrevActive <> Handle) and
     IsWindow(LPrevActive) and (GetActiveWindow = Handle) then
  begin
    SetActiveWindow(LPrevActive);
    if (LPrevFocus <> 0) and IsWindow(LPrevFocus) then
      Winapi.Windows.SetFocus(LPrevFocus);
  end;

  StartAnim;
  if LContentChanged or LBoundsChanged or (not LWasVisible) then
  begin
    NoteRepaintRequest;
    RedrawWindow(Handle, nil, 0, RDW_INVALIDATE or RDW_UPDATENOW);
  end;
  FLastShowTitle := FTitle;
  FLastShowHighlight := FHighlight;
  FLastShowDescription := FDescription;
  FLastShowWidthDip := FWidthDip;
  FLastShowHeightDip := FHeightDip;
  FLastShowLeft := Left;
  FLastShowTop := Top;
  FLastShowRevision := FContentRevision;
  FLastCountdownBarPx := CountdownBarPxOf(ClientWidth);
end;

procedure THbSplashForm.UpdateContent(const ATitle, AHighlight, ADescription: string);
var
  LChanged: Boolean;
begin
  LChanged := False;
  if (ATitle <> '') and (ATitle <> FTitle) then
  begin
    FTitle := ATitle;
    LChanged := True;
  end;
  if (AHighlight <> '') and (AHighlight <> FHighlight) then
  begin
    FHighlight := AHighlight;
    LChanged := True;
  end;
  if (ADescription <> '') and (ADescription <> FDescription) then
  begin
    FDescription := ADescription;
    LChanged := True;
  end;
  if LChanged then
    Inc(FContentRevision);

  if not FActiveSession then
    Exit;
  if FHiddenByUser or (not Visible) then
    Exit;
  if not LChanged then
    Exit; // WO-046 WP-3: identical refresh causes no repaint at all

  RecalcBoundsAndPosition(False);
  NoteRepaintRequest;
  Update;
end;

procedure THbSplashForm.DismissSplash;
begin
  FActiveSession := False;
  FHiddenByUser := False;
  FHoveredActionIdx := -1;
  FPressedActionIdx := -1;
  FIsMouseHovering := False;
  StopAnim;
  if HandleAllocated then
    ShowWindow(Handle, SW_HIDE);
  Visible := False;
end;

procedure THbSplashForm.YieldForModal;
begin
  if not Visible then
    Exit;
  StopAnim;
  if HandleAllocated then
    ShowWindow(Handle, SW_HIDE);
  Visible := False;
end;

procedure THbSplashForm.Paint;
var
  LTok: THbTokens;
  LPpi: Integer;
  LScale: Single;
  LScope: THbPaintScope;
  LIsDark: Boolean;
  LPadX, LPadY, LContentW, LCurY, LBtnW, LBtnH, LTitleH, LTitleRight, LTitleLeft: Integer;
  LRadius, LOuterBorderW, LInset, LInnerInset: Single;
  LCardRect, LInnerRect, LPillRect, LBtnRectF, LTrackRect, LThumbRect, LSpinnerRectF, LGripRect, LCountdownRect: TGPRectF;
  LPath: TGPGraphicsPath;
  LBrush: TGPSolidBrush;
  LPen: TGPPen;
  LTextRect: TRect;
  LDrawCanvas: TCanvas;
  LBufCanvas: TCanvas;
  LDC: HDC;
  LFont, LOldFont: HFONT;
  LPrevBk: Integer;
  LThumbW, LThumbX, LPhase2, LEased, LPulse, LDotSz, LHaloSz, LDotCX, LDotCY, LCountRatio: Single;
  LSz: TSize;
  LBorderColor, LInnerBorderColor, LGripColor, LPillBg, LPillBorder, LTrackBg, LHaloColor, LAccentColor: TAlphaColor;
  LBtnFill, LBtnBorder, LBtnInk: TAlphaColor;
  LEffActions: TArray<THbSplashAction>;
  I: Integer;
  LIsPrimary, LIsHover, LIsPress: Boolean;
  LQueueText, LSlideTitle, LSlideHighlight, LSlideDescription: string;
  LQueueShift, LQueueStep, LQueueSlideCount, LQueueI, LQueueDcSave: Integer;
  LSlideIdx, LSlideDy: array [0 .. 1] of Integer;
  LQueueState: GraphicsState;

  procedure ResolveSlideTexts(AIdx: Integer; out ATitle, AHighlight, ADescription: string);
  begin
    ATitle := FTitle;
    AHighlight := FHighlight;
    ADescription := FDescription;
    if (AIdx >= 0) and (AIdx < Length(FQueueItems)) and (AIdx <> FQueueIndex) then
    begin
      ATitle := FQueueItems[AIdx].Title;
      AHighlight := FQueueItems[AIdx].Highlight;
      ADescription := FQueueItems[AIdx].Description;
    end;
  end;

begin
  { WO-20261210-022 WP3 roll geometry: the resting card sits at dy = 0. While the
    eased cursor travels one index step the outgoing card leaves the viewport and
    the incoming one enters exactly one viewport-step apart (vertical roll). }
  LQueueSlideCount := 1;
  LSlideIdx[0] := FQueueIndex;
  LSlideDy[0] := 0;
  LQueueStep := Max(1, FQueueViewport.Height);
  if (FQueueTotal > 1) and (FQueueTargetIndex >= 0) and (not FQueueViewport.IsEmpty) then
  begin
    LQueueShift := -FQueueDir * Round(Abs(FQueueCursor - FQueueIndex) * LQueueStep);
    LSlideDy[0] := LQueueShift;
    LSlideIdx[1] := FQueueTargetIndex;
    LSlideDy[1] := LQueueShift + FQueueDir * LQueueStep;
    LQueueSlideCount := 2;
  end;
  LTok := THbTheme.Tokens;
  LPpi := Max(96, EffectivePPI);
  LScale := LPpi / 96.0;
  LIsDark := THbTheme.IsDarkSurface;
  LAccentColor := ComputeAccentColor(LTok, FSeverity);

  LPadX := Round(24 * LScale);
  LPadY := Round(20 * LScale);
  LContentW := Max(80, ClientWidth - LPadX * 2);
  LBtnH := Round(28 * LScale);
  LRadius := LTok.RadiusL * LScale;
  LOuterBorderW := Max(2.0, 2.0 * LScale);
  LEffActions := EffectiveActions;

  if (Length(LEffActions) = 1) and (Length(FActionRects) = 1) then
  begin
    LBtnW := FActionRects[0].Width;
    LTitleRight := FActionRects[0].Left - Round(10 * LScale);
  end
  else
  begin
    LBtnW := 0;
    LTitleRight := ClientWidth - LPadX;
  end;

  LBorderColor := ComputeOuterBorderColor(LTok, LIsDark);
  if LIsDark then
  begin
    LInnerBorderColor := BlendAlphaColor(LTok.SurfaceAlt, TAlphaColor($FFFFFFFF), 0.18);
    LGripColor := BlendAlphaColor(LTok.SurfaceAlt, TAlphaColor($FFFFFFFF), 0.28);
    LPillBg := BlendAlphaColor(LTok.SurfaceAlt, LAccentColor, 0.16);
    LPillBorder := BlendAlphaColor(LTok.Border, LAccentColor, 0.42);
    LTrackBg := BlendAlphaColor(LTok.Surface, LTok.Border, 0.50);
  end
  else
  begin
    LInnerBorderColor := BlendAlphaColor(LTok.SurfaceAlt, LAccentColor, 0.24);
    LGripColor := BlendAlphaColor(LTok.SurfaceAlt, LTok.Ink, 0.22);
    LPillBg := LTok.Soft;
    LPillBorder := BlendAlphaColor(LTok.Border, LAccentColor, 0.28);
    LTrackBg := BlendAlphaColor(LTok.Surface, LTok.Border, 0.65);
  end;

  // WO-20261214-046 WP-1: draw into the reusable back buffer, then submit with
  // a single BitBlt. Falls back to the screen canvas when no buffer is
  // available (zero-size client): zero intermediate flicker either way.
  LBufCanvas := EnsureBackBuffer(ClientWidth, ClientHeight);
  if LBufCanvas <> nil then
    LDrawCanvas := LBufCanvas
  else
    LDrawCanvas := Canvas;

  LDrawCanvas.Brush.Style := bsSolid;
  LDrawCanvas.Brush.Color := AlphaColorToColor(LTok.SurfaceAlt);
  LDrawCanvas.FillRect(ClientRect);

  LScope := THbPaintScope.BeginPaint(LDrawCanvas, ClientRect);
  try
    LScope.Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    LScope.Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);

    // 1. Card background + prominent high-contrast double border + severity top accent + drag grip
    LInset := LOuterBorderW * 0.5;
    LCardRect := MakeRect(LInset, LInset, Max(4.0, ClientWidth - LOuterBorderW), Max(4.0, ClientHeight - LOuterBorderW));
    LPath := HbCreateRoundRectPath(LCardRect, Max(2.0, LRadius - LInset));
    try
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LTok.SurfaceAlt));
      LScope.Graphics.FillPath(LBrush, LPath);

      LScope.Graphics.SetClip(LPath);
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LAccentColor));
      LScope.Graphics.FillRectangle(LBrush,
        MakeRect(0.0, 0.0, Single(ClientWidth), Max(3.0, 3.5 * LScale)));

      // Optional bottom countdown bar (pauses on hover via StepCountdownMs)
      if FCountdownTotalMs > 0.0 then
      begin
        LCountRatio := EnsureRange(Single(FCountdownRemainingMs / FCountdownTotalMs), 0.0, 1.0);
        LCountdownRect := MakeRect(0.0, Single(ClientHeight) - Max(3.0, 3.5 * LScale),
          Single(ClientWidth) * LCountRatio, Max(3.0, 3.5 * LScale));
        LScope.Graphics.FillRectangle(LBrush, LCountdownRect);
      end;
      LScope.Graphics.ResetClip;

      LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LBorderColor), LOuterBorderW);
      LScope.Graphics.DrawPath(LPen, LPath);
    finally
      LPath.Free;
    end;

    LInnerInset := LOuterBorderW + Max(1.0, LScale * 0.75);
    LInnerRect := MakeRect(LInnerInset, LInnerInset,
      Max(4.0, ClientWidth - LInnerInset * 2.0),
      Max(4.0, ClientHeight - LInnerInset * 2.0));
    LPath := HbCreateRoundRectPath(LInnerRect, Max(2.0, LRadius - LInnerInset));
    try
      LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LInnerBorderColor), Max(1.0, LScale * 0.85));
      LScope.Graphics.DrawPath(LPen, LPath);
    finally
      LPath.Free;
    end;

    LGripRect := MakeRect((ClientWidth - 36.0 * LScale) * 0.5, Max(6.0, 7.5 * LScale),
      36.0 * LScale, Max(2.5, 3.0 * LScale));
    LPath := HbCreateRoundRectPath(LGripRect, LGripRect.Height * 0.5);
    try
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LGripColor));
      LScope.Graphics.FillPath(LBrush, LPath);
    finally
      LPath.Free;
    end;

    // 2. Title row geometry & spinner / severity emblem
    LSz := THbTextMeasureCache.MeasureText(0, FTitle, LTok.FontFamily,
      LTok.SizeL * LScale, 1, Max(80, LContentW - LBtnW - Round(42 * LScale)), True);
    LTitleH := Max(LBtnH, LSz.cy + Round(4 * LScale));
    if (FQueueTotal > 1) and (FTitleRowH > 0) then
      LTitleH := FTitleRowH; // queue viewport height was resolved by the layout pass

    LSpinnerRectF := MakeRect(
      Single(FSpinnerRect.Left) + 1.5 * LScale,
      Single(FSpinnerRect.Top) + 1.5 * LScale,
      Max(8.0, Single(FSpinnerRect.Width) - 3.0 * LScale),
      Max(8.0, Single(FSpinnerRect.Height) - 3.0 * LScale));
    LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LTrackBg), Max(2.0, 2.5 * LScale));
    LScope.Graphics.DrawEllipse(LPen, LSpinnerRectF);
    LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LAccentColor), Max(2.0, 2.5 * LScale));
    LPen.SetStartCap(LineCapRound);
    LPen.SetEndCap(LineCapRound);
    try
      if FShowProgress then
        LScope.Graphics.DrawArc(LPen, LSpinnerRectF, FSpinnerAngleDeg, 250.0)
      else
        LScope.Graphics.DrawEllipse(LPen, LSpinnerRectF);
    finally
      LPen.SetStartCap(LineCapFlat);
      LPen.SetEndCap(LineCapFlat);
    end;

    // WO-20261210-022 WP2: title-bar open-main vector icon (zero child HWND).
    if not FOpenMainRect.IsEmpty then
    begin
      LBtnRectF := MakeRect(Single(FOpenMainRect.Left), Single(FOpenMainRect.Top),
        Single(FOpenMainRect.Width), Single(FOpenMainRect.Height));
      LPath := HbCreateRoundRectPath(LBtnRectF, Min(LBtnRectF.Width, LBtnRectF.Height) * 0.28);
      try
        if FOpenMainPressed then
          LBtnFill := BlendAlphaColor(LTok.Soft, LAccentColor, 0.30)
        else
          LBtnFill := BlendAlphaColor(LTok.Surface, LTok.SurfaceAlt, 0.5);
        LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LBtnFill));
        LScope.Graphics.FillPath(LBrush, LPath);
        LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LTok.Border), Max(1.0, LScale * 0.85));
        LScope.Graphics.DrawPath(LPen, LPath);
      finally
        LPath.Free;
      end;
      HbDrawVectorIcon(LScope.Graphics,
        MakeRect(LBtnRectF.X + LBtnRectF.Width * 0.22, LBtnRectF.Y + LBtnRectF.Height * 0.22,
          LBtnRectF.Width * 0.56, LBtnRectF.Height * 0.56),
        'external-link', LTok.Ink, Max(1.2, 1.6 * LScale));
    end;

    // WO-20261210-022 WP3: queue chrome backgrounds (1/N nav + dismiss circles).
    if FQueueTotal > 1 then
    begin
      for I := 0 to 3 do
      begin
        case I of
          0: LBtnRectF := MakeRect(Single(FQueueDismissRect.Left), Single(FQueueDismissRect.Top),
                 Single(FQueueDismissRect.Width), Single(FQueueDismissRect.Height));
          1: LBtnRectF := MakeRect(Single(FQueueDismissAllRect.Left), Single(FQueueDismissAllRect.Top),
                 Single(FQueueDismissAllRect.Width), Single(FQueueDismissAllRect.Height));
          2: LBtnRectF := MakeRect(Single(FQueuePrevRect.Left), Single(FQueuePrevRect.Top),
                 Single(FQueuePrevRect.Width), Single(FQueuePrevRect.Height));
        else
          LBtnRectF := MakeRect(Single(FQueueNextRect.Left), Single(FQueueNextRect.Top),
                 Single(FQueueNextRect.Width), Single(FQueueNextRect.Height));
        end;
        if LBtnRectF.Width <= 0 then
          Continue;
        LPath := HbCreateRoundRectPath(LBtnRectF, LBtnRectF.Height * 0.5);
        try
          LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(BlendAlphaColor(LTok.Soft, LTok.Surface, 0.5)));
          LScope.Graphics.FillPath(LBrush, LPath);
          LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LTok.Border), Max(1.0, LScale * 0.85));
          LScope.Graphics.DrawPath(LPen, LPath);
        finally
          LPath.Free;
        end;
      end;
    end;

    // Self-painted pill action buttons (<=3, zero child HWND)
    for I := 0 to Min(High(FActionRects), High(LEffActions)) do
    begin
      LIsPrimary := LEffActions[I].IsPrimary;
      LIsHover := (I = FHoveredActionIdx);
      LIsPress := (I = FPressedActionIdx);
      if LIsPrimary then
      begin
        LBtnFill := LAccentColor;
        if LIsPress then
          LBtnFill := BlendAlphaColor(LAccentColor, TAlphaColor($FF000000), 0.18)
        else if LIsHover then
          LBtnFill := BlendAlphaColor(LAccentColor, TAlphaColor($FFFFFFFF), 0.14);
        LBtnBorder := LBtnFill;
      end
      else if LIsDark then
      begin
        if LIsPress then
          LBtnFill := BlendAlphaColor(LTok.SurfaceAlt, LAccentColor, 0.30)
        else if LIsHover then
          LBtnFill := BlendAlphaColor(LTok.SurfaceAlt, LAccentColor, 0.20)
        else
          LBtnFill := BlendAlphaColor(LTok.Surface, LTok.SurfaceAlt, 0.35);
        if LIsHover or LIsPress then LBtnBorder := LAccentColor else LBtnBorder := LTok.Border;
      end
      else
      begin
        if LIsPress then
          LBtnFill := BlendAlphaColor(LTok.Soft, LAccentColor, 0.22)
        else if LIsHover then
          LBtnFill := LTok.Soft
        else
          LBtnFill := LTok.Surface;
        if LIsHover or LIsPress then LBtnBorder := LAccentColor else LBtnBorder := LTok.Border;
      end;

      LBtnRectF := MakeRect(
        Single(FActionRects[I].Left) + 0.5,
        Single(FActionRects[I].Top) + 0.5,
        Max(4.0, Single(FActionRects[I].Width) - 1.0),
        Max(4.0, Single(FActionRects[I].Height) - 1.0));
      LPath := HbCreateRoundRectPath(LBtnRectF, LBtnRectF.Height * 0.5);
      try
        LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LBtnFill));
        LScope.Graphics.FillPath(LBrush, LPath);
        LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LBtnBorder), Max(1.0, LScale * 0.85));
        LScope.Graphics.DrawPath(LPen, LPath);
      finally
        LPath.Free;
      end;
    end;

    // 3. Highlight pill box & pulsing active indicator dot
    //    WO-20261210-022 WP3: up to two card bodies (outgoing + incoming) roll
    //    vertically inside the fixed queue viewport; single-card mode is unchanged.
    for LQueueI := 0 to LQueueSlideCount - 1 do
    begin
      ResolveSlideTexts(LSlideIdx[LQueueI], LSlideTitle, LSlideHighlight, LSlideDescription);
      LQueueShift := LSlideDy[LQueueI];
      LCurY := LPadY + LTitleH + LQueueShift;

      if LQueueSlideCount > 1 then
      begin
        LQueueState := LScope.Graphics.Save;
        LScope.Graphics.IntersectClip(MakeRect(Single(FQueueViewport.Left),
          Single(FQueueViewport.Top), Single(FQueueViewport.Width), Single(FQueueViewport.Height)));
      end;
      try
        if Trim(LSlideHighlight) <> '' then
        begin
          Inc(LCurY, Round(12 * LScale));
          LSz := THbTextMeasureCache.MeasureText(0, LSlideHighlight, LTok.FontFamily,
            LTok.SizeM * LScale, 1, Max(80, LContentW - Round(24 * LScale)), True);
          LPillRect := MakeRect(Single(LPadX), Single(LCurY), Single(LContentW),
            Single(Max(Round(34 * LScale), LSz.cy + Round(16 * LScale))));
          LPath := HbCreateRoundRectPath(LPillRect, LTok.RadiusM * LScale);
          try
            LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LPillBg));
            LScope.Graphics.FillPath(LBrush, LPath);
            LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LPillBorder), 1.0);
            LScope.Graphics.DrawPath(LPen, LPath);
          finally
            LPath.Free;
          end;
          LPulse := 0.5 + 0.5 * Sin(FAnimPhase * 2.0 * Pi);
          LDotSz := 8.0 * LScale;
          LHaloSz := (10.0 + 5.0 * LPulse) * LScale;
          LDotCX := LPillRect.X + 14.0 * LScale;
          LDotCY := LPillRect.Y + LPillRect.Height * 0.5;
          LHaloColor := BlendAlphaColor(LPillBg, LAccentColor, 0.16 + 0.24 * (1.0 - LPulse));
          LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LHaloColor));
          LScope.Graphics.FillEllipse(LBrush,
            MakeRect(LDotCX - LHaloSz * 0.5, LDotCY - LHaloSz * 0.5, LHaloSz, LHaloSz));
          LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LAccentColor));
          LScope.Graphics.FillEllipse(LBrush,
            MakeRect(LDotCX - LDotSz * 0.5, LDotCY - LDotSz * 0.5, LDotSz, LDotSz));
        end;
      finally
        if LQueueSlideCount > 1 then
          LScope.Graphics.Restore(LQueueState);
      end;
    end;

    // Continue below the resting card body (the viewport itself never moves).
    LCurY := FQueueViewport.Bottom;

    // 4. Dual-sweep eased indeterminate progress bar
    if FShowProgress then
    begin
      Inc(LCurY, Round(14 * LScale));
      LTrackRect := MakeRect(Single(LPadX), Single(LCurY), Single(LContentW), Max(5.0, 6.0 * LScale));
      LPath := HbCreateRoundRectPath(LTrackRect, LTrackRect.Height * 0.5);
      try
        LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LTrackBg));
        LScope.Graphics.FillPath(LBrush, LPath);
      finally
        LPath.Free;
      end;

      LEased := FAnimPhase * FAnimPhase * (3.0 - 2.0 * FAnimPhase);
      LThumbW := LContentW * 0.36;
      LThumbX := LPadX + (LContentW + LThumbW) * LEased - LThumbW;
      LThumbRect := MakeRect(
        Max(Single(LPadX), LThumbX),
        LTrackRect.Y,
        Max(0.0, Min(Single(LPadX + LContentW), LThumbX + LThumbW) - Max(Single(LPadX), LThumbX)),
        LTrackRect.Height);
      if LThumbRect.Width > 2.0 then
      begin
        LPath := HbCreateRoundRectPath(LThumbRect, LTrackRect.Height * 0.5);
        try
          LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LAccentColor));
          LScope.Graphics.FillPath(LBrush, LPath);
        finally
          LPath.Free;
        end;
      end;

      LPhase2 := FAnimPhase + 0.5;
      if LPhase2 >= 1.0 then LPhase2 := LPhase2 - 1.0;
      LThumbW := LContentW * 0.20;
      LThumbX := LPadX + (LContentW + LThumbW) * LPhase2 - LThumbW;
      LThumbRect := MakeRect(
        Max(Single(LPadX), LThumbX),
        LTrackRect.Y,
        Max(0.0, Min(Single(LPadX + LContentW), LThumbX + LThumbW) - Max(Single(LPadX), LThumbX)),
        LTrackRect.Height);
      if LThumbRect.Width > 2.0 then
      begin
        LPath := HbCreateRoundRectPath(LThumbRect, LTrackRect.Height * 0.5);
        try
          LBrush := THbGdiPlusScratchpad.SolidBrush(
            ColorToARGB(BlendAlphaColor(LTrackBg, LAccentColor, 0.55)));
          LScope.Graphics.FillPath(LBrush, LPath);
        finally
          LPath.Free;
        end;
      end;
    end;
  finally
    LScope.EndPaint;
  end;

  // 5. Crisp ClearType GDI text (Title / Action buttons / Highlight / Description)
  LDC := LDrawCanvas.Handle;
  LPrevBk := SetBkMode(LDC, TRANSPARENT);
  try
    // WO-20261210-022 WP2: title text stops before the clock/open-main cluster.
    if not FClockRect.IsEmpty then
      LTitleRight := Min(LTitleRight, FClockRect.Left - Round(8 * LScale))
    else if not FOpenMainRect.IsEmpty then
      LTitleRight := Min(LTitleRight, FOpenMainRect.Left - Round(8 * LScale));
    LTitleLeft := FSpinnerRect.Right + Round(10 * LScale);
    for LQueueI := 0 to LQueueSlideCount - 1 do
    begin
      ResolveSlideTexts(LSlideIdx[LQueueI], LSlideTitle, LSlideHighlight, LSlideDescription);
      LQueueShift := LSlideDy[LQueueI];
      LQueueDcSave := 0;
      // Title text rolls with its card; spinner / clock / open-main icons stay pinned.
      if LQueueSlideCount > 1 then
      begin
        LQueueDcSave := SaveDC(LDC);
        IntersectClipRect(LDC, 0, LPadY, ClientWidth, LPadY + LTitleH);
      end;
      try
        LFont := CreateFontW(-Max(1, Round(LTok.SizeL * LScale)), 0, 0, 0, FW_BOLD,
          0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
          CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
        LOldFont := SelectObject(LDC, LFont);
        try
          SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.Ink)));
          LTextRect := Rect(LTitleLeft, LPadY + LQueueShift, LTitleRight, LPadY + LTitleH + LQueueShift);
          DrawTextW(LDC, PChar(LSlideTitle), Length(LSlideTitle), LTextRect,
            DT_LEFT or DT_WORDBREAK or DT_VCENTER or DT_NOPREFIX);
        finally
          SelectObject(LDC, LOldFont);
          DeleteObject(LFont);
        end;
      finally
        if LQueueSlideCount > 1 then
          RestoreDC(LDC, LQueueDcSave);
      end;
    end;

    // Action pill captions
    LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_MEDIUM,
      0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
    LOldFont := SelectObject(LDC, LFont);
    try
      for I := 0 to Min(High(FActionRects), High(LEffActions)) do
      begin
        if LEffActions[I].IsPrimary then
          LBtnInk := TAlphaColor($FFFFFFFF)
        else if LIsDark then
        begin
          if (I = FHoveredActionIdx) or (I = FPressedActionIdx) then
            LBtnInk := LTok.Ink
          else
            LBtnInk := LTok.InkMuted;
        end
        else
        begin
          if (I = FHoveredActionIdx) or (I = FPressedActionIdx) then
            LBtnInk := LAccentColor
          else
            LBtnInk := LTok.InkMuted;
        end;
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LBtnInk)));
        LTextRect := FActionRects[I];
        DrawTextW(LDC, PChar(LEffActions[I].Caption), Length(LEffActions[I].Caption), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
      end;
    finally
      SelectObject(LDC, LOldFont);
      DeleteObject(LFont);
    end;

    for LQueueI := 0 to LQueueSlideCount - 1 do
    begin
      ResolveSlideTexts(LSlideIdx[LQueueI], LSlideTitle, LSlideHighlight, LSlideDescription);
      LQueueShift := LSlideDy[LQueueI];
      LQueueDcSave := 0;
      LCurY := LPadY + LTitleH + LQueueShift;
      if LQueueSlideCount > 1 then
      begin
        LQueueDcSave := SaveDC(LDC);
        IntersectClipRect(LDC, FQueueViewport.Left, FQueueViewport.Top,
          FQueueViewport.Right, FQueueViewport.Bottom);
      end;
      try
      if Trim(LSlideHighlight) <> '' then
      begin
        Inc(LCurY, Round(12 * LScale));
        LSz := THbTextMeasureCache.MeasureText(0, LSlideHighlight, LTok.FontFamily,
          LTok.SizeM * LScale, 1, Max(80, LContentW - Round(24 * LScale)), True);
        LFont := CreateFontW(-Max(1, Round(LTok.SizeM * LScale)), 0, 0, 0, FW_SEMIBOLD,
          0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
          CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
        LOldFont := SelectObject(LDC, LFont);
        try
          SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LAccentColor)));
          LTextRect := Rect(LPadX + Round(24 * LScale), LCurY + Round(7 * LScale),
            ClientWidth - LPadX - Round(10 * LScale),
            LCurY + Max(Round(34 * LScale), LSz.cy + Round(16 * LScale)) - Round(6 * LScale));
          DrawTextW(LDC, PChar(LSlideHighlight), Length(LSlideHighlight), LTextRect,
            DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
        finally
          SelectObject(LDC, LOldFont);
          DeleteObject(LFont);
        end;
        Inc(LCurY, Max(Round(34 * LScale), LSz.cy + Round(16 * LScale)));
      end;

      if Trim(LSlideDescription) <> '' then
      begin
        Inc(LCurY, Round(10 * LScale));
        { Measure the description with its own (smaller) font: reusing the
          highlight metrics under-sized multi-line bodies and left LSz
          unassigned when a card has no highlight. }
        LSz := THbTextMeasureCache.MeasureText(0, LSlideDescription, LTok.FontFamily,
          LTok.SizeS * LScale, 1, Max(80, LContentW), True);
        LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_NORMAL,
          0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
          CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
        LOldFont := SelectObject(LDC, LFont);
        try
          SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.InkMuted)));
          LTextRect := Rect(LPadX, LCurY, ClientWidth - LPadX,
            LCurY + Max(Round(20 * LScale), LSz.cy + Round(6 * LScale)));
          DrawTextW(LDC, PChar(LSlideDescription), Length(LSlideDescription), LTextRect,
            DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
        finally
          SelectObject(LDC, LOldFont);
          DeleteObject(LFont);
        end;
      end;
      finally
        if LQueueSlideCount > 1 then
          RestoreDC(LDC, LQueueDcSave);
      end;
    end;

    // WO-20261210-022 WP2: live clock text (1s refresh owned by OnAnimTick).
    if FShowLiveClock and (not FClockRect.IsEmpty) then
    begin
      LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_MEDIUM,
        0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
      LOldFont := SelectObject(LDC, LFont);
      try
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.InkMuted)));
        LTextRect := FClockRect;
        DrawTextW(LDC, PChar(FLastClockText), Length(FLastClockText), LTextRect,
          DT_RIGHT or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
      finally
        SelectObject(LDC, LOldFont);
        DeleteObject(LFont);
      end;
    end;

    // WO-20261210-022 WP3: queue footer (counters use glyphs, no emoji).
    if FQueueTotal > 1 then
    begin
      LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_MEDIUM,
        0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
      LOldFont := SelectObject(LDC, LFont);
      try
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.Ink)));
        LTextRect := FQueueDismissRect;
        DrawTextW(LDC, '确认', Length('确认'), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
        LTextRect := FQueueDismissAllRect;
        DrawTextW(LDC, '全部隐藏', Length('全部隐藏'), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
        LTextRect := FQueuePrevRect;
        DrawTextW(LDC, '‹', Length('‹'), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
        LTextRect := FQueueNextRect;
        DrawTextW(LDC, '›', Length('›'), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
        // 1/N counter centered between prev/next.
        LTextRect := Rect(FQueuePrevRect.Left - Round(52 * LScale), FQueuePrevRect.Top,
          FQueuePrevRect.Left, FQueuePrevRect.Bottom);
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.InkMuted)));
        LQueueText := Format('%d / %d', [FQueueIndex + 1, FQueueTotal]);
        DrawTextW(LDC, PChar(LQueueText), Length(LQueueText), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
      finally
        SelectObject(LDC, LOldFont);
        DeleteObject(LFont);
      end;
    end;
  finally
    SetBkMode(LDC, LPrevBk);
  end;

  // WO-20261214-046 WP-1: submit the finished back buffer in one BitBlt.
  if (LBufCanvas <> nil) and (FBackBuffer <> nil) then
    BitBlt(Canvas.Handle, 0, 0, ClientWidth, ClientHeight,
      FBackBuffer.Canvas.Handle, 0, 0, SRCCOPY);
end;

{ THbSplash }

class function THbSplash.EnsureInstance: THbSplashForm;
begin
  if FInstance = nil then
    FInstance := THbSplashForm.CreateNew(nil);
  Result := FInstance;
end;

class procedure THbSplash.Show(const ATitle, AHighlight, ADescription: string;
  AOwnerForm: TCustomForm);
begin
  ShowOptions(THbSplashOptions.Create(ATitle, AHighlight, ADescription, AOwnerForm));
end;

class procedure THbSplash.ShowOptions(const AOptions: THbSplashOptions);
var
  LOpts: THbSplashOptions;
begin
  LOpts := AOptions;
  if TThread.CurrentThread.ThreadID <> MainThreadID then
  begin
    TThread.ForceQueue(nil,
      procedure
      begin
        THbSplash.ShowOptions(LOpts);
      end);
    Exit;
  end;
  if (Length(LOpts.AvoidRects) = 0) and (LOpts.TopMost or (LOpts.OwnerForm = nil)) then
    LOpts.AvoidRects := THbSplashForm.CollectRegisteredObstacles;
  EnsureInstance.ShowSplash(LOpts);
end;

class procedure THbSplash.Update(const ATitle, AHighlight, ADescription: string);
var
  LT, LH, LD: string;
begin
  LT := ATitle;
  LH := AHighlight;
  LD := ADescription;
  if TThread.CurrentThread.ThreadID <> MainThreadID then
  begin
    TThread.ForceQueue(nil,
      procedure
      begin
        THbSplash.Update(LT, LH, LD);
      end);
    Exit;
  end;
  if FInstance <> nil then
    FInstance.UpdateContent(LT, LH, LD);
end;

class procedure THbSplash.UpdateProgress(const AHighlight, ADescription: string);
begin
  Update('', AHighlight, ADescription);
end;

class procedure THbSplash.Hide;
begin
  Dismiss;
end;

class procedure THbSplash.Dismiss;
begin
  if TThread.CurrentThread.ThreadID <> MainThreadID then
  begin
    TThread.ForceQueue(nil,
      procedure
      begin
        THbSplash.Dismiss;
      end);
    Exit;
  end;
  if FInstance <> nil then
    FInstance.DismissSplash;
end;

function THbSplashForm.ResolveClockText: string;
begin
  Result := FormatDateTime('hh:nn:ss', TTimeZone.Local.ToLocalTime(Now));
end;

function THbSplashForm.QueueAutoAdvanceIntervalMs: Double;
begin
  if FQueueIntervalMs > 0.0 then
    Result := FQueueIntervalMs
  else
    Result := 3500.0;
end;

class function THbSplashForm.QueueAutoAdvanceStepMs(ACursor, ATargetIndex, AElapsedMs, AIntervalMs: Double): Double;
begin
  { WO-20261210-022 WP3: deterministic eased roll step shared by the tick path
    and headless tests. AElapsedMs is the time since the roll started and
    AIntervalMs the roll duration; the cursor travels exactly from ACursor to
    ATargetIndex over that duration (ease-in-out cubic, clamped so arrival is
    exact and never overshoots). AIntervalMs <= 0 means jump straight to the
    target. A proportional-of-remaining-distance approach is deliberately NOT
    used: it is asymptotic and would leave the roll unfinished forever. }
  Result := ATargetIndex;
  if AIntervalMs <= 0.0 then
    Exit;
  if AElapsedMs <= 0.0 then
    Exit(ACursor);
  if AElapsedMs < AIntervalMs then
    Result := ACursor + (ATargetIndex - ACursor) * QueueEaseInOut(AElapsedMs / AIntervalMs);
end;

class function THbSplashForm.QueueEaseInOut(AT: Double): Double;
begin
  { Cubic ease-in-out: slow start, fast middle, slow landing. }
  if AT <= 0.0 then
    Exit(0.0);
  if AT >= 1.0 then
    Exit(1.0);
  if AT < 0.5 then
    Result := 4.0 * AT * AT * AT
  else
    Result := 1.0 - IntPower(-2.0 * AT + 2.0, 3) / 2.0;
end;

class function THbSplashForm.QueueArrivalIndex(ACursor, ATargetIndex: Double): Integer;
begin
  if ACursor >= ATargetIndex - 0.5 then
    Result := Trunc(ATargetIndex)
  else
    Result := Trunc(ACursor);
end;

class function THbSplashForm.AnchorGrowsUpward(AAnchor: THbSplashAnchor): Boolean;
begin
  Result := AAnchor in [saBottomRight, saBottomLeft, saBottomCenter];
end;

class function THbSplashForm.PresetWidthDip(APreset: THbSplashSizePreset; AMinWidthDip: Integer): Integer;
begin
  { WO-20261210-022 WP2: an explicit MinWidthDip > 0 keeps the caller's width
    (compat rule); otherwise the preset decides. ssCustom without a width
    falls back to the historical 440 DIP splash width. }
  if AMinWidthDip > 0 then
    Exit(AMinWidthDip);
  case APreset of
    ssSmall: Result := 300;
    ssMedium: Result := 400;
    ssLarge: Result := 540;
  else
    Result := 440;
  end;
end;

class function THbSplashForm.QueueSlideDurationMs: Double;
begin
  Result := 260.0;
end;

class function THbSplashForm.ResolveAnchorRect(const AWorkarea: TRect; AAnchor: THbSplashAnchor;
  AWidthPx, AHeightPx, AMarginPx: Integer): TRect;
const
  HAligns: array [THbSplashAnchor] of Integer = (0, 1, 0, -1, 1, -1, 1, -1, 0);
  VAligns: array [THbSplashAnchor] of Integer = (0, 1, -1, -1, -1, 0, 0, 1, 1);
begin
  Result := THbMonitorGuardMath.ResolveGridAnchorRect(
    AWorkarea, HAligns[AAnchor], VAligns[AAnchor], AWidthPx, AHeightPx, AMarginPx);
end;

class function THbSplashForm.ClampAnchorToWorkarea(const ACandidateRect, AWorkarea: TRect;
  ATargetDPI: Integer; AMarginDip: Single): TRect;
begin
  Result := THbMonitorGuardMath.ClampOverlayToWorkarea(ACandidateRect, AWorkarea, ATargetDPI, AMarginDip);
end;

type
  THbSplashHookEntry = record
    Id: string;
    Query: THbSplashObstacleQueryFunc;
    YieldHook: TProc;
  end;

var
  GSplashHooks: array of THbSplashHookEntry;

class procedure THbSplashForm.RegisterDesktopPartner(const AId: string;
  const AQuery: THbSplashObstacleQueryFunc; const AYieldHook: TProc);
var
  I: Integer;
begin
  for I := 0 to High(GSplashHooks) do
    if SameText(GSplashHooks[I].Id, AId) then
    begin
      GSplashHooks[I].Query := AQuery;
      GSplashHooks[I].YieldHook := AYieldHook;
      Exit;
    end;
  I := Length(GSplashHooks);
  SetLength(GSplashHooks, I + 1);
  GSplashHooks[I].Id := AId;
  GSplashHooks[I].Query := AQuery;
  GSplashHooks[I].YieldHook := AYieldHook;
end;

class procedure THbSplashForm.UnregisterDesktopPartner(const AId: string);
var
  I: Integer;
begin
  for I := 0 to High(GSplashHooks) do
    if SameText(GSplashHooks[I].Id, AId) then
    begin
      GSplashHooks[I].Query := nil;
      GSplashHooks[I].YieldHook := nil;
    end;
end;

class function THbSplashForm.CollectRegisteredObstacles: TArray<TRect>;
var
  I, J, K: Integer;
  LPart: TArray<TRect>;
begin
  Result := nil;
  for I := 0 to High(GSplashHooks) do
    if Assigned(GSplashHooks[I].Query) then
    begin
      LPart := GSplashHooks[I].Query();
      if Length(LPart) = 0 then Continue;
      K := Length(Result);
      SetLength(Result, K + Length(LPart));
      for J := 0 to High(LPart) do
        Result[K + J] := LPart[J];
    end;
end;

class function THbSplashForm.ResolveOverlapFreeRect(const ACandidate, AWorkarea: TRect;
  AAnchor: THbSplashAnchor; const AObstacles: TArray<TRect>;
  ADPI: Integer; AGapDip, AMarginDip: Single): TRect;
var
  Scale: Single;
  BaseRect: TRect;
begin
  if ADPI <= 0 then ADPI := 96;
  Scale := ADPI / 96.0;
  BaseRect := ResolveAnchorRect(AWorkarea, AAnchor, Max(1, ACandidate.Width),
    Max(1, ACandidate.Height), Max(Round(16 * Scale), Max(0, Round(AMarginDip * Scale))));
  Result := THbMonitorGuardMath.ResolveNonOverlappingRect(ACandidate, BaseRect, AWorkarea,
    AnchorGrowsUpward(AAnchor), AAnchor in [saTopRight, saMiddleRight, saBottomRight],
    AObstacles, ADPI, AGapDip, AMarginDip);
end;

procedure THbSplashForm.ResolveTargetSurface(out AWorkarea: TRect; out APpi: Integer);
var
  LInfo: TMonitorInfo;
  LFront: HWND;
  LCursorPos: TPoint;

  function TryMonitor(AMon: TMonitor): Boolean;
  begin
    if AMon = nil then Exit(False);
    LInfo.cbSize := SizeOf(LInfo);
    Result := GetMonitorInfo(AMon.Handle, @LInfo);
    if not Result then Exit;
    AWorkarea := LInfo.rcWork;
    APpi := Max(96, AMon.PixelsPerInch);
  end;

begin
  AWorkarea := Rect(0, 0, Screen.Width, Screen.Height);
  APpi := Max(96, EffectivePPI);
  if FFollowActiveMonitor then
  begin
    if GetCursorPos(LCursorPos) and TryMonitor(Screen.MonitorFromPoint(LCursorPos, mdNearest)) then Exit;
    LFront := GetForegroundWindow;
    if (LFront <> 0) and TryMonitor(Screen.MonitorFromWindow(LFront, mdNearest)) then Exit;
  end;
  if (FOwnerForm <> nil) and FOwnerForm.HandleAllocated and
     TryMonitor(Screen.MonitorFromWindow(FOwnerForm.Handle, mdNearest)) then Exit;
  if HandleAllocated and TryMonitor(Screen.MonitorFromWindow(Handle, mdNearest)) then Exit;
  if TryMonitor(Screen.MonitorFromPoint(Point(0, 0), mdPrimary)) then Exit;
  SystemParametersInfo(SPI_GETWORKAREA, 0, @AWorkarea, 0);
end;

function THbSplashForm.ResolveTargetWorkarea: TRect;
var
  LDummyPpi: Integer;
begin
  ResolveTargetSurface(Result, LDummyPpi);
end;

procedure THbSplashForm.AfterQueueMutation;
begin
  { Re-layout after any queue change so the 1/N row and hit rects track. }
  if HandleAllocated then
    RecalcBoundsAndPosition(False);
end;

procedure THbSplashForm.FireOpenMainClick;
begin
  if Assigned(FOnOpenMainClick) then
    FOnOpenMainClick(Self);
end;

procedure THbSplashForm.FireQueueNav(ADirection: Integer);
begin
  if Assigned(FOnQueueNav) then
    FOnQueueNav(Self, ADirection);
end;

procedure THbSplashForm.DismissCurrentQueueItem;
var
  LRemovedIndex: Integer;
begin
  if FQueueTotal <= 0 then
    Exit;
  LRemovedIndex := FQueueIndex;
  if (LRemovedIndex < 0) or (LRemovedIndex >= FQueueTotal) then
    LRemovedIndex := 0;
  Dec(FQueueTotal);
  FQueueTargetIndex := -1;
  FQueueDir := 1;
  Inc(FQueueDismissedCount);
  if Length(FQueueItems) > LRemovedIndex then
  begin
    FQueueItems := Copy(FQueueItems, 0, LRemovedIndex) + Copy(FQueueItems, LRemovedIndex + 1, Length(FQueueItems) - LRemovedIndex - 1);
  end;
  if FQueueTotal <= 0 then
  begin
    FQueueTotal := 0;
    FQueueIndex := 0;
    FQueueCursor := 0.0;
    FQueueAllDismissed := True;
    DismissSplash;
    if Assigned(FOnQueueDismissed) then
      FOnQueueDismissed(Self);
    Exit;
  end;
  if FQueueIndex >= FQueueTotal then
    FQueueIndex := FQueueTotal - 1;
  FQueueCursor := FQueueIndex;
  FQueueAutoAdvanceMs := 0.0;
  ApplyQueueDisplay(FQueueIndex, True);
  AfterQueueMutation;
  if Assigned(FOnQueueDismissed) then
    FOnQueueDismissed(Self);
end;

procedure THbSplashForm.HandleQueueDismissCurrent;
begin
  DismissCurrentQueueItem;
end;

procedure THbSplashForm.HandleQueueDismissAll;
begin
  if FQueueTotal <= 0 then
    Exit;
  FQueueDismissedCount := FQueueTotal;
  FQueueTargetIndex := -1;
  FQueueDir := 1;
  FQueueTotal := 0;
  FQueueIndex := 0;
  FQueueCursor := 0.0;
  FQueueItems := nil;
  FQueueAllDismissed := True;
  DismissSplash;
  if Assigned(FOnQueueDismissed) then
    FOnQueueDismissed(Self);
end;

procedure THbSplashForm.ApplyQueueDisplay(ADisplayIdx: Integer; AResetTimer: Boolean);
var
  LItem: THbSplashOptions;
begin
  { WP3: adopt the queued item's visible fields (keeps the queue cursor
    continuous; caller updates FQueueIndex/FQueueCursor separately). }
  if (ADisplayIdx < 0) or (ADisplayIdx >= Length(FQueueItems)) then
    Exit;
  LItem := FQueueItems[ADisplayIdx];
  FTitle := LItem.Title;
  FHighlight := LItem.Highlight;
  FDescription := LItem.Description;
  FSeverity := LItem.Severity;
  FShowLiveClock := LItem.ShowLiveClock or FShowLiveClock;
  if AResetTimer then
    FQueueAutoAdvanceMs := 0.0;
end;

procedure THbSplashForm.BeginQueueSlide(ATargetIndex: Integer; AToCursor: Double;
  ADirection: Integer);
begin
  FQueueDirtyPending := True; // WO-046 WP-2(b): slide transition => repaint
  { WP3: start the ~260ms roll. AToCursor is the virtual index the eased cursor
    travels to; wrap-around uses N (next) / -1 (previous) so the roll is always
    exactly one viewport step. }
  FQueueTargetIndex := EnsureRange(ATargetIndex, 0, Max(0, FQueueTotal - 1));
  FQueueSlideFrom := FQueueCursor;
  FQueueSlideTo := AToCursor;
  FQueueDir := ADirection;
  FQueueAutoAdvanceMs := 0.0;
end;

procedure THbSplashForm.QueueArrive;
begin
  FQueueDirtyPending := True; // WO-046 WP-2(b): arrival frame => repaint
  FQueueCursor := FQueueTargetIndex;
  FQueueIndex := FQueueTargetIndex;
  FQueueTargetIndex := -1;
  FQueueDir := 1;
  ApplyQueueDisplay(FQueueIndex, True);
end;

procedure THbSplashForm.RequestQueueNav(ADirection: Integer);
var
  LBase: Integer;
begin
  { Manual prev/next shares the auto-advance roll (~260ms). Rapid clicks land
    the running slide first so the queue never interleaves two transitions. }
  if FQueueTotal <= 1 then
    Exit;
  if FQueueTargetIndex >= 0 then
    QueueArrive;
  LBase := FQueueIndex;
  if ADirection > 0 then
  begin
    if LBase >= FQueueTotal - 1 then
      BeginQueueSlide(0, FQueueTotal, 1)
    else
      BeginQueueSlide(LBase + 1, LBase + 1, 1);
  end
  else
  begin
    if LBase <= 0 then
      BeginQueueSlide(FQueueTotal - 1, -1, -1)
    else
      BeginQueueSlide(LBase - 1, LBase - 1, -1);
  end;
  if HandleAllocated then
    Invalidate;
end;

procedure THbSplashForm.AdvanceQueue(AAdvanceStepMs: Double);
var
  LInterval, LRemainder: Double;
  LTarget: Integer;
begin
  if (FQueueTotal <= 1) or (AAdvanceStepMs <= 0) then
    Exit;
  { Hover pauses both the dwell countdown AND the running roll (WP3). }
  if FIsMouseHovering then
    Exit;
  if FQueueTargetIndex >= 0 then
  begin
    { Phase 2: ~260ms eased roll from the start cursor to the requested item.
      The roll clock accumulates the tick deltas so arrival is exact. }
    FQueueAutoAdvanceMs := FQueueAutoAdvanceMs + AAdvanceStepMs;
    FQueueCursor := QueueAutoAdvanceStepMs(FQueueSlideFrom, FQueueSlideTo,
      FQueueAutoAdvanceMs, QueueSlideDurationMs);
    LRemainder := FQueueAutoAdvanceMs - QueueSlideDurationMs;
    if LRemainder < 0.0 then
      Exit;
    QueueArrive;
    { Carry an oversized tick remainder into the dwell of the item just shown. }
    if LRemainder > 0.0 then
      AdvanceQueue(LRemainder);
    Exit;
  end;
  { Phase 1: dwell on the current card. }
  LInterval := QueueAutoAdvanceIntervalMs;
  if LInterval <= 0.0 then
    Exit;
  FQueueAutoAdvanceMs := FQueueAutoAdvanceMs + AAdvanceStepMs;
  if FQueueAutoAdvanceMs < LInterval then
    Exit;
  LRemainder := FQueueAutoAdvanceMs - LInterval;
  FQueueAutoAdvanceMs := 0.0;
  LTarget := FQueueIndex + 1;
  if LTarget >= FQueueTotal then
    BeginQueueSlide(0, FQueueTotal, 1)
  else
    BeginQueueSlide(LTarget, LTarget, 1);
  { Consume the remainder of an oversized tick (headless tests step 5000 ms). }
  if LRemainder > 0.0 then
    AdvanceQueue(LRemainder);
end;
procedure THbSplashForm.AdvanceQueueForTest(ADeltaMs: Double);
begin
  AdvanceQueue(ADeltaMs);
end;

procedure THbSplashForm.PrepareQueueForTest(ATotal, ADisplayIndex: Integer);
begin
  FQueueTotal := ATotal;
  if FQueueTotal < 0 then
    FQueueTotal := 0;
  if FQueueTotal > 0 then
  begin
    FQueueIndex := EnsureRange(ADisplayIndex, 0, FQueueTotal - 1);
  end
  else
    FQueueIndex := 0;
  FQueueCursor := FQueueIndex;
  FQueueTargetIndex := -1;
  FQueueDir := 1;
  { Materialize the visual payload slots so ApplyQueueDisplay/paint can
    resolve a current item headlessly. }
  SetLength(FQueueItems, Max(1, FQueueTotal));
  AfterQueueMutation;
end;

procedure THbSplashForm.ClickAtPointForTest(AX, AY: Integer);
begin
  if FOpenMainRect.Contains(Point(AX, AY)) then
  begin
    FireOpenMainClick;
    Exit;
  end;
  if FQueuePrevRect.Contains(Point(AX, AY)) then
  begin
    FireQueueNav(-1);
    RequestQueueNav(-1);
    Exit;
  end;
  if FQueueNextRect.Contains(Point(AX, AY)) then
  begin
    FireQueueNav(1);
    RequestQueueNav(1);
    Exit;
  end;
  if FQueueDismissAllRect.Contains(Point(AX, AY)) then
  begin
    HandleQueueDismissAll;
    Exit;
  end;
  if FQueueDismissRect.Contains(Point(AX, AY)) then
  begin
    HandleQueueDismissCurrent;
    Exit;
  end;
  if FHideBtnRect.Contains(Point(AX, AY)) then
    TriggerUserHide;
end;

class procedure THbSplash.YieldForModal;
var
  I: Integer;
begin
  if TThread.CurrentThread.ThreadID <> MainThreadID then
    Exit;
  if FInstance <> nil then
    FInstance.YieldForModal;
  for I := 0 to High(GSplashHooks) do
    if Assigned(GSplashHooks[I].YieldHook) then
      GSplashHooks[I].YieldHook();
end;

class procedure THbSplash.ReleaseInstance;
begin
  FreeAndNil(FInstance);
end;

class function THbSplash.IsVisible: Boolean;
begin
  Result := (FInstance <> nil) and FInstance.Visible;
end;

class function THbSplash.IsActive: Boolean;
begin
  Result := (FInstance <> nil) and FInstance.ActiveSession;
end;

class function THbSplash.HiddenByUser: Boolean;
begin
  Result := (FInstance <> nil) and FInstance.HiddenByUser;
end;

class function THbSplash.InstanceOrNil: THbSplashForm;
begin
  Result := FInstance;
end;

initialization
  THbDialog.RegisterBeforeShowModalHook(
    procedure
    begin
      THbSplash.YieldForModal;
    end);

finalization
  THbDialog.RegisterBeforeShowModalHook(nil);
  GSplashHooks := nil;
  THbSplash.ReleaseInstance;

end.

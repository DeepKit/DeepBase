{ ============================================================================
  DeepBase.VCL.HB.Controls - HB Visual Infrastructure Core Atomic Controls

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Modern vector-rendered VCL controls adhering to HB Design Tokens:
               - THbButton (4 kinds x 3 sizes x 5 states)
               - THbDualButton (Free vs AI Points dual track)
               - THbChip & THbBadge (Pill filters & status tags)
               - THbAvatar (Hash seeded color + online breathing dot)
               - THbProgressRing (Conic/Arc progress + indeterminate)
               - THbToast (Light notification bubble)
               - THbSkeleton (Loading placeholders with sweep animation)
               - THbSectionHeader (Section title with count badge & action)
  Thread Safety: Main UI thread.
  ============================================================================ }

unit DeepBase.VCL.HB.Controls;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  System.UIConsts,
  System.Math,
  System.DateUtils,
  System.Types,
  System.Generics.Collections,
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.ExtCtrls,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.StateSlot.Types,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.HB.Runtime,
  DeepBase.HB.Lifecycle,
  DeepBase.HB.PerfTier,
  DeepBase.VCL.HB.Theme,
  DeepBase.HB.StyleResolver,
  DeepBase.VCL.HB.RenderInfra;

function GetCachedFontFamily(const AName: string): TGPFontFamily;
function GetCachedFont(const AName: string; ASize: Single; AStyle: Integer): TGPFont;
procedure HbDrawWebRoundedSurface(AGraphics: TGPGraphics; const ARect: TGPRectF;
  ARadius: Single; ABgColor, ABorderColor: TAlphaColor; AElevation: Integer; AIsDark: Boolean);
procedure HbDrawVectorIcon(AGraphics: TGPGraphics; const ARect: TGPRectF;
  const AIconName: string; AColor: TAlphaColor; AStrokeWidth: Single);

type
  THbControlState = (csNormal, csHover, csPressed, csDisabled);
  THbLifecyclePhase = DeepBase.HB.Runtime.THbLifecyclePhase;
  EHbLifecycleViolation = DeepBase.HB.Runtime.EHbLifecycleViolation;
  THbLifecycleErrorEvent = procedure(Sender: TObject; const AStep: string; AException: Exception) of object;

  THbBtnKind = (bkPrimary, bkGhost, bkSoft, bkDanger, bkRecommended);
  THbBtnSize = (bsS, bsM, bsL);

  THbFlexDirection = (fdRow, fdColumn);
  THbFlexAlign = (faStart, faCenter, faStretch);
  THbFlexJustify = (fjStart, fjCenter, fjEnd, fjSpaceBetween);

  THbChipTone = (ttNeutral, ttBrand, ttSuccess, ttWarning, ttDanger, ttChange, ttNotice, ttUnresolved);
  THbBadgeTone = DeepBase.HB.Core.THbBadgeTone;
  THbBadgeShape = (hpPill, hpSquare);
  THbAvatarSize = (avsS, avsM, avsL, avsXL);
  THbAvatarStatus = (sdNone, sdOnline, sdAway, sdOffline);

  THbToastKind = (tkSuccess, tkWarning, tkDanger, tkInfo);
  THbSkeletonVariant = (skLine, skCard, skCircle);

  { --------------------------------------------------------------------------
    THbCustomControl - Base class for all HB vector-rendered controls
    -------------------------------------------------------------------------- }
  THbCustomControl = class(TCustomControl, IHbSurfaceProvider, IHbTouchpoint)
  private
    FLife: THbLifecycleState;
    FTouchpoint: IHbTouchpoint;
    FOnLifecycleError: THbLifecycleErrorEvent;
    FIsHovered: Boolean;
    FIsPressed: Boolean;
    FHasFocus: Boolean;
    FHoverProgress: Single;
    FTargetHover: Single;
    FHoverAnimId: Integer;
    procedure OnHoverAnimTick(ADeltaMs: Double);
    procedure StartHoverTransition(ATarget: Single);
    procedure CMMouseEnter(var Message: TMessage); message CM_MOUSEENTER;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure WMSetFocus(var Message: TWMSetFocus); message WM_SETFOCUS;
    procedure WMKillFocus(var Message: TWMKillFocus); message WM_KILLFOCUS;
    procedure WMHbThemeChanged(var Message: TMessage); message WM_HB_THEME_CHANGED;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMPaint(var Message: TWMPaint); message WM_PAINT;
    procedure OnThemeChangedNotification(Sender: TObject);
    function GetLifecyclePhase: THbLifecyclePhase;
    procedure SetLifecyclePhase(Value: THbLifecyclePhase);
    function GetTouchpointId: string;
    procedure SetTouchpointId(const Value: string);
    function GetSurfaceId: string;
    procedure SetSurfaceId(const Value: string);
    function GetTargetState: string;
    procedure SetTargetState(const Value: string);
    function GetIsDisposed: Boolean;
  protected
    // 7-Step Lifecycle Pipeline
    procedure BindToken; virtual;
    procedure BindState; virtual;
    procedure AttachTouchpoint(const ATouchpoint: IHbTouchpoint); virtual;
    procedure Render; virtual;
    procedure EmitTelemetry; virtual;
    procedure HandleLifecycleError(const AStep: string; AException: Exception); virtual;

    function GetCurrentState: THbControlState; virtual;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
    function GetTokens: THbTokens; virtual;
    function ScaleDIP(AValue: Single): Single; virtual;
    function ScalePixels(AValue: Single): Integer; virtual;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); virtual;
    procedure ThemeChanged; virtual;
    function GetControlPPI: Integer; virtual;
    property HoverProgress: Single read FHoverProgress;

    // GDI+ Drawing Helpers
    procedure CreateParams(var Params: TCreateParams); override;
    procedure EraseBackground(AGraphics: TGPGraphics); virtual;
    procedure DrawFocusRing(AGraphics: TGPGraphics; const ARect: TGPRectF; ARadius: Single);
    function CreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure DoDispose; virtual;

    // Surface Provider & Background Resolution
    function GetContainerBgColor: TAlphaColor; virtual;
    function GetSurfaceColor: TAlphaColor; virtual;
    procedure DrawWebRoundedSurface(AGraphics: TGPGraphics; const ARect: TGPRectF;
      ARadius: Single; ABgColor, ABorderColor: TAlphaColor; AElevation: Integer; AIsDark: Boolean);
    procedure DrawHbVectorIcon(AGraphics: TGPGraphics; const ARect: TGPRectF;
      const AIconName: string; AColor: TAlphaColor; AStrokeWidth: Single);

    // IHbTouchpoint
    function GetID: string; virtual;
    function GetLevel: THbTouchpointLevel; virtual;
    function GetBeforeState: string; virtual;
    function GetAction: string; reintroduce; virtual;
    function GetAfterState: string; virtual;
    function GetMeasure: TMetricDefinition; virtual;
    function EmitEvidence: TTouchEvidence; virtual;
    procedure ExecuteNextAction; virtual;
    procedure ExecuteFallbackAction; virtual;
    procedure RecordTouchpoint(const AAction: string; ASuccess: Boolean;
      const AAfterState: string = ''; const AExitPos: string = ''; AErrorCode: Integer = 0); virtual;

    property LifecyclePhase: THbLifecyclePhase read GetLifecyclePhase write SetLifecyclePhase;
    property Touchpoint: IHbTouchpoint read FTouchpoint write FTouchpoint;
    property TouchpointId: string read GetTouchpointId write SetTouchpointId;
    property SurfaceId: string read GetSurfaceId write SetSurfaceId;
    property TargetState: string read GetTargetState write SetTargetState;
    property CurrentState: THbControlState read GetCurrentState;
    property IsDisposed: Boolean read GetIsDisposed;
    property OnLifecycleError: THbLifecycleErrorEvent read FOnLifecycleError write FOnLifecycleError;
  end;

  { --------------------------------------------------------------------------
    THbButton - 4 Kinds x 3 Sizes x 5 States Modern Button
    -------------------------------------------------------------------------- }
  THbButton = class(THbCustomControl)
  private
    FKind: THbBtnKind;
    FSize: THbBtnSize;
    FCaption: string;
    FPill: Boolean;
    FIconName: string;
    FAutoFitPadding: Boolean;
    FBaseWidthDip: Single;
    FBaseHeightDip: Single;
    FUpdatingDpiMetrics: Boolean;
    procedure SetKind(Value: THbBtnKind);
    procedure SetSize(Value: THbBtnSize);
    procedure SetCaption(const Value: string);
    procedure SetPill(Value: Boolean);
    procedure SetIconName(const Value: string);
    procedure SetAutoFitPadding(Value: Boolean);
    procedure RecalcAutoFitSize;
  protected
    procedure Paint; override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    function GetDefaultSize: TSize;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetBounds(ALeft, ATop, AWidth, AHeight: Integer); override;
    procedure Click; override;
  published
    property Kind: THbBtnKind read FKind write SetKind default bkPrimary;
    property Size: THbBtnSize read FSize write SetSize default bsM;
    property Caption: string read FCaption write SetCaption;
    property IconName: string read FIconName write SetIconName;
    property AutoFitPadding: Boolean read FAutoFitPadding write SetAutoFitPadding default False;
    property Pill: Boolean read FPill write SetPill default True;
    property Enabled;
    property TabStop default True;
    property TabOrder;
    property Visible;
    property OnClick;
  end;

  { --------------------------------------------------------------------------
    THbDualButton - Free vs AI Points Dual-Track Button
    -------------------------------------------------------------------------- }
  THbDualButton = class(THbCustomControl)
  private
    FCaptionFree: string;
    FCaptionPoints: string;
    FPointsCost: Integer;
    FShowYuanHint: Boolean;
    FFreeEnabledOnly: Boolean;
    FHoverPart: Integer; // 0=none, 1=free, 2=points
    FPressPart: Integer;
    FOnFreeClick: TNotifyEvent;
    FOnPointsClick: TNotifyEvent;
    procedure SetCaptionFree(const Value: string);
    procedure SetCaptionPoints(const Value: string);
    procedure SetPointsCost(Value: Integer);
    procedure SetShowYuanHint(Value: Boolean);
    procedure SetFreeEnabledOnly(Value: Boolean);
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property CaptionFree: string read FCaptionFree write SetCaptionFree;
    property CaptionPoints: string read FCaptionPoints write SetCaptionPoints;
    property PointsCost: Integer read FPointsCost write SetPointsCost default 5;
    property ShowYuanHint: Boolean read FShowYuanHint write SetShowYuanHint default True;
    property FreeEnabledOnly: Boolean read FFreeEnabledOnly write SetFreeEnabledOnly default False;
    property OnFreeClick: TNotifyEvent read FOnFreeClick write FOnFreeClick;
    property OnPointsClick: TNotifyEvent read FOnPointsClick write FOnPointsClick;
    property Enabled;
    property Visible;
  end;

  { --------------------------------------------------------------------------
    THbChip - Pill Filter Tag with Selected & Closable support
    -------------------------------------------------------------------------- }
  THbChip = class(THbCustomControl)
  private
    FTone: THbChipTone;
    FSelected: Boolean;
    FClosable: Boolean;
    FCaption: string;
    FOnClose: TNotifyEvent;
    FClosePressed: Boolean;
    FCloseHovered: Boolean;
    function GetCloseRect: TGPRectF;
    procedure SetTone(Value: THbChipTone);
    procedure SetSelected(Value: Boolean);
    procedure SetClosable(Value: Boolean);
    procedure SetCaption(const Value: string);
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Tone: THbChipTone read FTone write SetTone default ttNeutral;
    property Selected: Boolean read FSelected write SetSelected default False;
    property Closable: Boolean read FClosable write SetClosable default False;
    property Caption: string read FCaption write SetCaption;
    property OnClose: TNotifyEvent read FOnClose write FOnClose;
    property Enabled;
    property Visible;
    property OnClick;
  end;

  { --------------------------------------------------------------------------
    THbBadge - Compact Status Badge
    -------------------------------------------------------------------------- }
  THbBadge = class(THbCustomControl)
  private
    FTone: THbBadgeTone;
    FShape: THbBadgeShape;
    FCaption: string;
    procedure SetTone(Value: THbBadgeTone);
    procedure SetShape(Value: THbBadgeShape);
    procedure SetCaption(const Value: string);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Tone: THbBadgeTone read FTone write SetTone default btNeutral;
    property Shape: THbBadgeShape read FShape write SetShape default hpSquare;
    property Caption: string read FCaption write SetCaption;
    property Enabled;
    property Visible;
  end;

  { --------------------------------------------------------------------------
    THbAvatar - Hash Seeded Initials Avatar with Online Dot
    -------------------------------------------------------------------------- }
  THbAvatar = class(THbCustomControl)
  private
    FInitials: string;
    FSeed: string;
    FSize: THbAvatarSize;
    FStatusDot: THbAvatarStatus;
    procedure SetInitials(const Value: string);
    procedure SetSeed(const Value: string);
    procedure SetSize(Value: THbAvatarSize);
    procedure SetStatusDot(Value: THbAvatarStatus);
  protected
    procedure Paint; override;
    function GetSeedColor(const ASeed: string): TAlphaColor;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Initials: string read FInitials write SetInitials;
    property Seed: string read FSeed write SetSeed;
    property Size: THbAvatarSize read FSize write SetSize default avsM;
    property StatusDot: THbAvatarStatus read FStatusDot write SetStatusDot default sdNone;
    property Enabled;
    property Visible;
  end;

  { --------------------------------------------------------------------------
    THbProgressRing - Conic/Arc Circular Progress
    -------------------------------------------------------------------------- }
  THbProgressRing = class(THbCustomControl)
  private
    FPercent: Double;
    FThickness: Single;
    FIndeterminate: Boolean;
    FShowCaption: Boolean;
    FAnimId: Integer;
    FAnimAngle: Single;
    procedure SetPercent(Value: Double);
    procedure SetThickness(Value: Single);
    procedure SetIndeterminate(Value: Boolean);
    procedure SetShowCaption(Value: Boolean);
    procedure OnAnimTick(ADeltaMs: Double);
    procedure UpdateAnimSubscription;
    procedure CMShowingChanged(var Message: TMessage); message CM_SHOWINGCHANGED;
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  published
    property Percent: Double read FPercent write SetPercent;
    property Thickness: Single read FThickness write SetThickness;
    property Indeterminate: Boolean read FIndeterminate write SetIndeterminate default False;
    property ShowCaption: Boolean read FShowCaption write SetShowCaption default True;
    property Enabled;
    property Visible;
  end;

  { --------------------------------------------------------------------------
    THbToast - Lightweight Status Notification
    -------------------------------------------------------------------------- }
  THbToast = class(THbCustomControl)
  private
    FKind: THbToastKind;
    FMessageText: string;
    FActionCaption: string;
    FOnActionClick: TNotifyEvent;
    procedure SetKind(Value: THbToastKind);
    procedure SetMessageText(const Value: string);
    procedure SetActionCaption(const Value: string);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Kind: THbToastKind read FKind write SetKind default tkSuccess;
    property MessageText: string read FMessageText write SetMessageText;
    property ActionCaption: string read FActionCaption write SetActionCaption;
    property OnActionClick: TNotifyEvent read FOnActionClick write FOnActionClick;
    property Enabled;
    property Visible;
  end;

  { --------------------------------------------------------------------------
    THbSkeleton - Loading Placeholder with Sweep Animation
    -------------------------------------------------------------------------- }
  THbSkeleton = class(THbCustomControl)
  private
    FVariant: THbSkeletonVariant;
    FAnimated: Boolean;
    FAnimId: Integer;
    FAnimOffset: Single;
    procedure SetVariant(Value: THbSkeletonVariant);
    procedure SetAnimated(Value: Boolean);
    procedure OnAnimTick(ADeltaMs: Double);
    procedure UpdateAnimSubscription;
    procedure CMShowingChanged(var Message: TMessage); message CM_SHOWINGCHANGED;
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  published
    property Variant: THbSkeletonVariant read FVariant write SetVariant default skLine;
    property Animated: Boolean read FAnimated write SetAnimated default True;
    property Enabled;
    property Visible;
  end;

  { --------------------------------------------------------------------------
    THbSectionHeader - Section Header with Count Badge & Trailing Action
    -------------------------------------------------------------------------- }
  THbSectionHeader = class(THbCustomControl)
  private
    FTitle: string;
    FCount: Integer;
    FTrailingLink: string;
    FOnTrailingClick: TNotifyEvent;
    FTrailingPressed: Boolean;
    function GetTrailingRect: TGPRectF;
    procedure SetTitle(const Value: string);
    procedure SetCount(Value: Integer);
    procedure SetTrailingLink(const Value: string);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Title: string read FTitle write SetTitle;
    property Count: Integer read FCount write SetCount default -1;
    property TrailingLink: string read FTrailingLink write SetTrailingLink;
    property OnTrailingClick: TNotifyEvent read FOnTrailingClick write FOnTrailingClick;
    property Enabled;
    property Visible;
  end;

  { --------------------------------------------------------------------------
    THbFlexPanel - Lightweight flex container
    -------------------------------------------------------------------------- }
  THbFlexPanel = class(THbCustomControl)
  private
    FDirection: THbFlexDirection;
    FGapDip: Single;
    FPaddingDip: Single;
    FAlignItems: THbFlexAlign;
    FJustifyContent: THbFlexJustify;
    FIsReflowing: Boolean;
    procedure SetDirection(Value: THbFlexDirection);
    procedure SetGap(Value: Single);
    procedure SetFlexPadding(Value: Single);
    procedure SetAlignItems(Value: THbFlexAlign);
    procedure SetJustifyContent(Value: THbFlexJustify);
  protected
    procedure Resize; override;
    procedure AlignControls(AControl: TControl; var Rect: TRect); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Reflow;
    function GetSurfaceColor: TAlphaColor; override;
  published
    property Direction: THbFlexDirection read FDirection write SetDirection default fdRow;
    property Gap: Single read FGapDip write SetGap;
    property FlexPadding: Single read FPaddingDip write SetFlexPadding;
    property AlignItems: THbFlexAlign read FAlignItems write SetAlignItems default faCenter;
    property JustifyContent: THbFlexJustify read FJustifyContent write SetJustifyContent default fjStart;
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
  end;

// HB VCL 面唯一的 token 色 -> GDI+ ARGB 打包；透明度覆盖语义走 DeepBase.HB.Core.HbColorWithAlpha（SSOT）
function ColorToARGB(AColor: TAlphaColor; AAlphaOverride: Byte = 0): ARGB;

implementation

var
  GFontFamilyCache: TDictionary<string, TGPFontFamily>;
  GFontCache: TDictionary<string, TGPFont>;
  GFontCacheLock: TRTLCriticalSection;
  GStringFormatCenter: TGPStringFormat;

function GetCachedFontFamily(const AName: string): TGPFontFamily;
var
  FontName: string;
begin
  if AName <> '' then
    FontName := AName
  else
    FontName := THbTheme.Tokens.FontFamily;

  EnterCriticalSection(GFontCacheLock);
  try
    if not GFontFamilyCache.TryGetValue(FontName, Result) then
    begin
      Result := TGPFontFamily.Create(FontName);
      GFontFamilyCache.Add(FontName, Result);
    end;
  finally
    LeaveCriticalSection(GFontCacheLock);
  end;
end;

function GetCachedFont(const AName: string; ASize: Single; AStyle: Integer): TGPFont;
var
  FontName, Key: string;
  Family: TGPFontFamily;
  IntSize: Integer;
begin
  if AName <> '' then
    FontName := AName
  else
    FontName := THbTheme.Tokens.FontFamily;
  IntSize := Round(ASize * 10);
  Key := FontName + '#' + IntToStr(IntSize) + '#' + IntToStr(AStyle);
  EnterCriticalSection(GFontCacheLock);
  try
    if not GFontCache.TryGetValue(Key, Result) then
    begin
      Family := GetCachedFontFamily(FontName);
      Result := TGPFont.Create(Family, ASize, AStyle, UnitPixel);
      GFontCache.Add(Key, Result);
    end;
  finally
    LeaveCriticalSection(GFontCacheLock);
  end;
end;

{ THbCustomControl }

constructor THbCustomControl.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLife.ResetCreated;
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csCaptureMouse, csOpaque] - [csParentBackground];
  FIsHovered := False;
  FIsPressed := False;
  FHasFocus := False;
  FHoverProgress := 0.0;
  FTargetHover := 0.0;
  FHoverAnimId := 0;
  FTouchpoint := nil;

  try
    BindToken;
    BindState;
  except
    on E: Exception do
    begin
      HandleLifecycleError('Create/Binding', E);
      raise;
    end;
  end;

  THbTheme.AddListener(OnThemeChangedNotification);
end;

function THbCustomControl.GetLifecyclePhase: THbLifecyclePhase;
begin
  Result := FLife.Phase;
end;

procedure THbCustomControl.SetLifecyclePhase(Value: THbLifecyclePhase);
begin
  FLife.Phase := Value;
end;

function THbCustomControl.GetTouchpointId: string;
begin
  Result := FLife.TouchpointId;
end;

procedure THbCustomControl.SetTouchpointId(const Value: string);
begin
  FLife.TouchpointId := Value;
end;

function THbCustomControl.GetSurfaceId: string;
begin
  Result := FLife.SurfaceId;
end;

procedure THbCustomControl.SetSurfaceId(const Value: string);
begin
  FLife.SurfaceId := Value;
end;

function THbCustomControl.GetTargetState: string;
begin
  Result := FLife.TargetState;
end;

procedure THbCustomControl.SetTargetState(const Value: string);
begin
  FLife.TargetState := Value;
end;

function THbCustomControl.GetIsDisposed: Boolean;
begin
  Result := FLife.IsDisposed;
end;

procedure THbCustomControl.BindToken;
begin
  FLife.BindToken;
end;

procedure THbCustomControl.BindState;
begin
  FLife.BindState;
end;

procedure THbCustomControl.AttachTouchpoint(const ATouchpoint: IHbTouchpoint);
begin
  FTouchpoint := ATouchpoint;
  FLife.AttachTouchpoint(ATouchpoint, FLife.SurfaceId);
end;

procedure THbCustomControl.Render;
begin
  // Base vector render pipeline hook
end;

procedure THbCustomControl.EmitTelemetry;
begin
  FLife.EmitTelemetry(FTouchpoint, 'Render');
end;

procedure THbCustomControl.HandleLifecycleError(const AStep: string; AException: Exception);
begin
  try
    if Assigned(FOnLifecycleError) then
      FOnLifecycleError(Self, AStep, AException);
  finally
    try
      THbTouchpointEngine.Instance.FlushSink;
    except
    end;
    DoDispose;
  end;
end;

function THbCustomControl.GetID: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetID
  else if TouchpointId <> '' then
    Result := TouchpointId
  else
    Result := 'tp_' + LowerCase(ClassName);
end;

function THbCustomControl.GetLevel: THbTouchpointLevel;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetLevel
  else
    Result := tlStandard;
end;

function THbCustomControl.GetBeforeState: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetBeforeState
  else
    Result := 'Ready';
end;

function THbCustomControl.GetAction: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetAction
  else
    Result := 'Interact';
end;

function THbCustomControl.GetAfterState: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetAfterState
  else if TargetState <> '' then
    Result := TargetState
  else
    Result := 'Completed';
end;

function THbCustomControl.GetMeasure: TMetricDefinition;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetMeasure
  else
  begin
    FillChar(Result, SizeOf(Result), 0);
    Result.MetricKey := GetID;
    Result.TargetValue := 1.0;
  end;
end;

function THbCustomControl.EmitEvidence: TTouchEvidence;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.EmitEvidence
  else
  begin
    FillChar(Result, SizeOf(Result), 0);
    Result.TouchpointId := GetID;
    Result.SurfaceId := SurfaceId;
    Result.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
    Result.DwellTimeMs := 0;
    Result.Success := True;
    Result.BeforeState := GetBeforeState;
    Result.AfterState := GetAfterState;
    Result.ActionType := GetAction;
    Result.ExitPosition := '';
    Result.ErrorCode := 0;
    Result.SupportDeflected := True;
  end;
end;

procedure THbCustomControl.ExecuteNextAction;
begin
  if FTouchpoint <> nil then
    FTouchpoint.ExecuteNextAction;
end;

procedure THbCustomControl.ExecuteFallbackAction;
begin
  if FTouchpoint <> nil then
    FTouchpoint.ExecuteFallbackAction;
end;

procedure THbCustomControl.RecordTouchpoint(const AAction: string; ASuccess: Boolean;
  const AAfterState, AExitPos: string; AErrorCode: Integer);
var
  Ev: TTouchEvidence;
begin
  Ev := EmitEvidence;
  Ev.ActionType := AAction;
  Ev.Success := ASuccess;
  if AAfterState <> '' then
    Ev.AfterState := AAfterState;
  Ev.ExitPosition := AExitPos;
  Ev.ErrorCode := AErrorCode;
  THbTouchpointEngine.RecordEvidence(Ev);
end;

procedure THbCustomControl.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
  Params.WindowClass.Style := Params.WindowClass.Style and not (CS_HREDRAW or CS_VREDRAW);
end;

procedure THbCustomControl.Paint;
begin
  FLife.AssertPaintAllowed(ClassName);
  Render;
end;

procedure THbCustomControl.WMPaint(var Message: TWMPaint);
begin
  FLife.AssertPaintAllowed(ClassName);

  try
    inherited;
    EmitTelemetry;
    FLife.MarkRendered;
  except
    on E: Exception do
      HandleLifecycleError('Paint/Render', E);
  end;
end;

procedure THbCustomControl.DoDispose;
begin
  if FLife.IsDisposed then
    Exit;
  FLife.Dispose;
  THbTheme.RemoveListener(OnThemeChangedNotification);
  if FHoverAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FHoverAnimId);
    FHoverAnimId := 0;
  end;
  FTouchpoint := nil;
end;

destructor THbCustomControl.Destroy;
begin
  DoDispose;
  inherited Destroy;
end;

procedure THbCustomControl.ThemeChanged;
begin
  Invalidate;
end;

procedure THbCustomControl.OnThemeChangedNotification(Sender: TObject);
begin
  ThemeChanged;
end;

procedure THbCustomControl.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1; // Prevent background erase flicker
end;

procedure THbCustomControl.WMHbThemeChanged(var Message: TMessage);
begin
  ThemeChanged;
end;

procedure THbCustomControl.CMMouseEnter(var Message: TMessage);
begin
  inherited;
  FIsHovered := True;
  StartHoverTransition(1.0);
  Invalidate;
end;

procedure THbCustomControl.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  FIsHovered := False;
  FIsPressed := False;
  StartHoverTransition(0.0);
  Invalidate;
end;

procedure THbCustomControl.StartHoverTransition(ATarget: Single);
begin
  FTargetHover := ATarget;
  if (not THbPerfTier.CanAnimate) or (csDesigning in ComponentState) or (not HandleAllocated) then
  begin
    if FHoverAnimId <> 0 then
    begin
      THbAnimationScheduler.Instance.Unsubscribe(FHoverAnimId);
      FHoverAnimId := 0;
    end;
    FHoverProgress := ATarget;
    Invalidate;
    Exit;
  end;
  if FHoverAnimId = 0 then
    FHoverAnimId := THbAnimationScheduler.Instance.Subscribe(OnHoverAnimTick);
end;

procedure THbCustomControl.OnHoverAnimTick(ADeltaMs: Double);
var
  Step: Single;
begin
  THbPerfTier.RecordTick;
  Step := Max(0.02, ADeltaMs / 133.0);
  if (not THbPerfTier.CanAnimate) or (Abs(FTargetHover - FHoverProgress) < 0.001) then
  begin
    FHoverProgress := FTargetHover;
    if FHoverAnimId <> 0 then
    begin
      THbAnimationScheduler.Instance.Unsubscribe(FHoverAnimId);
      FHoverAnimId := 0;
    end;
    Invalidate;
    Exit;
  end;
  if FHoverProgress < FTargetHover then
    FHoverProgress := Min(FHoverProgress + Step, FTargetHover)
  else
    FHoverProgress := Max(FHoverProgress - Step, FTargetHover);
  if Abs(FTargetHover - FHoverProgress) < 0.001 then
  begin
    FHoverProgress := FTargetHover;
    if FHoverAnimId <> 0 then
    begin
      THbAnimationScheduler.Instance.Unsubscribe(FHoverAnimId);
      FHoverAnimId := 0;
    end;
  end;
  Invalidate;
end;

procedure THbCustomControl.WMSetFocus(var Message: TWMSetFocus);
begin
  inherited;
  FHasFocus := True;
  Invalidate;
end;

procedure THbCustomControl.WMKillFocus(var Message: TWMKillFocus);
begin
  inherited;
  FHasFocus := False;
  Invalidate;
end;

procedure THbCustomControl.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Button = mbLeft) and Enabled then
  begin
    FIsPressed := True;
    if CanFocus and TabStop then
      if CanFocus then SetFocus;
    Invalidate;
  end;
end;

procedure THbCustomControl.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button = mbLeft then
  begin
    FIsPressed := False;
    Invalidate;
  end;
end;

function THbCustomControl.GetCurrentState: THbControlState;
begin
  if not Enabled then
    Result := csDisabled
  else if FIsPressed then
    Result := csPressed
  else if FIsHovered then
    Result := csHover
  else
    Result := csNormal;
end;

function THbCustomControl.GetTokens: THbTokens;
begin
  Result := THbTheme.Tokens;
end;

type
  TControlCracker = class(TControl);

function THbCustomControl.GetContainerBgColor: TAlphaColor;
var
  P: TControl;
  Provider: IHbSurfaceProvider;
  RGBVal: Longint;
begin
  P := Parent;
  while P <> nil do
  begin
    if P is THbCustomControl then
      Exit(THbCustomControl(P).GetSurfaceColor);

    if Supports(P, IHbSurfaceProvider, Provider) then
      Exit(Provider.GetSurfaceColor);

    if (P is TWinControl) and (TControlCracker(P).Color <> clBtnFace) and (TControlCracker(P).Color <> clDefault) then
    begin
      RGBVal := ColorToRGB(TControlCracker(P).Color);
      Exit((ARGB(255) shl 24) or
           (ARGB(GetRValue(RGBVal)) shl 16) or
           (ARGB(GetGValue(RGBVal)) shl 8) or
           ARGB(GetBValue(RGBVal)));
    end;

    P := P.Parent;
  end;

  Result := GetTokens.Surface;
end;

function THbCustomControl.GetSurfaceColor: TAlphaColor;
begin
  Result := GetContainerBgColor;
end;

procedure THbCustomControl.EraseBackground(AGraphics: TGPGraphics);
begin
  // 动态解析父级容器（如 THbCard / 祖先表面）的实际 Token 底色，
  // 确保 Pill 按钮与圆角控件外侧完美无缝融入父容器，杜绝矩形底色露边
  Canvas.Brush.Color := AlphaColorToColor(GetContainerBgColor);
  Canvas.FillRect(ClientRect);
end;

function THbCustomControl.GetControlPPI: Integer;
var LForm: TCustomForm; Mon: TMonitor;
begin
  if CurrentPPI > 0 then Exit(CurrentPPI);
  LForm := GetParentForm(Self);
  if (LForm <> nil) and (LForm.Monitor <> nil) and (LForm.Monitor.PixelsPerInch > 0) then Exit(LForm.Monitor.PixelsPerInch);
  if HandleAllocated and (Screen <> nil) then
  begin
    Mon := Screen.MonitorFromWindow(Handle);
    if (Mon <> nil) and (Mon.PixelsPerInch > 0) then Exit(Mon.PixelsPerInch);
  end;
  Result := 96;
end;

procedure THbCustomControl.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then UpdateDpiMetrics(GetControlPPI);
end;

procedure THbCustomControl.UpdateDpiMetrics(ANewPPI: Integer);
begin
  Invalidate;
end;

function THbCustomControl.ScaleDIP(AValue: Single): Single;
begin
  Result := THbTheme.GetScaledDIP(AValue, GetControlPPI);
end;

function THbCustomControl.ScalePixels(AValue: Single): Integer;
begin
  Result := THbTheme.GetScaledPixels(AValue, GetControlPPI);
end;

function ColorToARGB(AColor: TAlphaColor; AAlphaOverride: Byte): ARGB;
var
  T: TAlphaColor;
begin
  T := HbColorWithAlpha(AColor, AAlphaOverride);
  Result := (ARGB(TAlphaColorRec(T).A) shl 24) or
            (ARGB(TAlphaColorRec(T).R) shl 16) or
            (ARGB(TAlphaColorRec(T).G) shl 8) or
            ARGB(TAlphaColorRec(T).B);
end;

function HbCreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
var R2: Single;
begin
  Result := TGPGraphicsPath.Create; R2 := ARadius * 2;
  if R2 > ARect.Width then R2 := ARect.Width;
  if R2 > ARect.Height then R2 := ARect.Height;
  if R2 <= 0.1 then Result.AddRectangle(ARect) else
  begin
    Result.AddArc(ARect.X, ARect.Y, R2, R2, 180, 90);
    Result.AddArc(ARect.X + ARect.Width - R2, ARect.Y, R2, R2, 270, 90);
    Result.AddArc(ARect.X + ARect.Width - R2, ARect.Y + ARect.Height - R2, R2, R2, 0, 90);
    Result.AddArc(ARect.X, ARect.Y + ARect.Height - R2, R2, R2, 90, 90);
    Result.CloseFigure;
  end;
end;

procedure HbDrawWebRoundedSurface(AGraphics: TGPGraphics; const ARect: TGPRectF;
  ARadius: Single; ABgColor, ABorderColor: TAlphaColor; AElevation: Integer; AIsDark: Boolean);
var
  BR, SR: TGPRectF; HR, X1, X2: Single;
  Path: TGPGraphicsPath; Brush: TGPSolidBrush; Pen: TGPPen; BC: TAlphaColor;
begin
  AGraphics.SetSmoothingMode(SmoothingModeAntiAlias); AGraphics.SetPixelOffsetMode(PixelOffsetModeHalf);
  if (ARect.Width <= 0) or (ARect.Height <= 0) then Exit;
  if (AElevation > 0) and THbPerfTier.CanMultiShadow then
  begin
    SR := ARect; SR.Y := ARect.Y + 2; Path := HbCreateRoundRectPath(SR, ARadius);
    try
      if AIsDark then Brush := THbGdiPlusScratchpad.SolidBrush(TAlphaColor($55000000)) else Brush := THbGdiPlusScratchpad.SolidBrush(TAlphaColor($2A000000));
      AGraphics.FillPath(Brush, Path);
    finally Path.Free; end;
    SR.Y := ARect.Y + 1; Path := HbCreateRoundRectPath(SR, ARadius);
    try
      if AIsDark then Brush := THbGdiPlusScratchpad.SolidBrush(TAlphaColor($33000000)) else Brush := THbGdiPlusScratchpad.SolidBrush(TAlphaColor($1F000000));
      AGraphics.FillPath(Brush, Path);
    finally Path.Free; end;
  end;
  BR := ARect; BR.X := ARect.X + 0.5; BR.Y := ARect.Y + 0.5;
  BR.Width := ARect.Width - 1; BR.Height := ARect.Height - 1;
  if (BR.Width <= 0) or (BR.Height <= 0) then Exit;
  HR := Max(0.5, ARadius - 0.5);
  if HR > BR.Width * 0.5 then HR := BR.Width * 0.5;
  if HR > BR.Height * 0.5 then HR := BR.Height * 0.5;
  Path := HbCreateRoundRectPath(BR, HR);
  try
    if ABgColor <> TAlphaColors.Null then
    begin
      Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ABgColor));
      AGraphics.FillPath(Brush, Path);
      if AIsDark then BC := TAlphaColor($28FFFFFF) else BC := TAlphaColor($38FFFFFF);
      Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(BC), 1.0);
      X1 := BR.X + HR; X2 := BR.X + BR.Width - HR;
      if X2 > X1 then AGraphics.DrawLine(Pen, MakePoint(X1, BR.Y + 1), MakePoint(X2, BR.Y + 1));
    end;
    if ABorderColor <> TAlphaColors.Null then BC := ABorderColor
    else if AElevation > 0 then
    begin
      if AIsDark then BC := TAlphaColor($14FFFFFF) else BC := TAlphaColor($12000000);
    end else BC := TAlphaColors.Null;
    if BC <> TAlphaColors.Null then
    begin
      Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(BC), 1.0);
      AGraphics.DrawPath(Pen, Path);
    end;
  finally Path.Free; end;
end;

procedure HbDrawVectorIcon(AGraphics: TGPGraphics; const ARect: TGPRectF;
  const AIconName: string; AColor: TAlphaColor; AStrokeWidth: Single);
var Name: string; Pen: TGPPen;
  function CR(CX, CY, R: Single): TGPRectF;
  var RR: Single;
  begin RR := R * Min(ARect.Width, ARect.Height); Result := MakeRect(ARect.X + CX * ARect.Width - RR, ARect.Y + CY * ARect.Height - RR, RR * 2, RR * 2); end;
  function Pt(X, Y: Single): TGPPointF; begin Result := MakePoint(ARect.X + X * ARect.Width, ARect.Y + Y * ARect.Height); end;
  procedure L(X1, Y1, X2, Y2: Single); begin AGraphics.DrawLine(Pen, Pt(X1, Y1), Pt(X2, Y2)); end;
  procedure Star(CX, CY, R: Single); begin L(CX - R, CY, CX + R, CY); L(CX, CY - R, CX, CY + R); end;
begin
  if (ARect.Width <= 0) or (ARect.Height <= 0) then Exit;
  Name := LowerCase(AIconName); Pen := TGPPen.Create(ColorToARGB(AColor), AStrokeWidth);
  try
    Pen.SetStartCap(LineCapRound); Pen.SetEndCap(LineCapRound); Pen.SetLineJoin(LineJoinRound);
    if Name = 'search' then begin AGraphics.DrawEllipse(Pen, CR(0.42, 0.42, 0.25)); L(0.60, 0.60, 0.86, 0.86); end
    else if Name = 'check' then begin L(0.18, 0.52, 0.42, 0.76); L(0.42, 0.76, 0.84, 0.24); end
    else if Name = 'close' then begin L(0.22, 0.22, 0.78, 0.78); L(0.78, 0.22, 0.22, 0.78); end
    else if Name = 'plus' then begin L(0.50, 0.18, 0.50, 0.82); L(0.18, 0.50, 0.82, 0.50); end
    else if Name = 'refresh' then begin AGraphics.DrawArc(Pen, CR(0.50, 0.50, 0.29), -60, 300); AGraphics.DrawArc(Pen, CR(0.50, 0.50, 0.15), 120, 220); L(0.70, 0.16, 0.84, 0.22); L(0.84, 0.22, 0.81, 0.36); L(0.30, 0.84, 0.16, 0.78); L(0.16, 0.78, 0.19, 0.64); end
    else if Name = 'settings' then begin AGraphics.DrawEllipse(Pen, CR(0.50, 0.50, 0.29)); AGraphics.DrawEllipse(Pen, CR(0.50, 0.50, 0.12)); L(0.50, 0.10, 0.50, 0.21); L(0.50, 0.79, 0.50, 0.90); L(0.10, 0.50, 0.21, 0.50); L(0.79, 0.50, 0.90, 0.50); L(0.22, 0.22, 0.30, 0.30); L(0.70, 0.70, 0.78, 0.78); L(0.78, 0.22, 0.70, 0.30); L(0.30, 0.70, 0.22, 0.78); end
    else if Name = 'sparkles' then begin Star(0.36, 0.38, 0.18); Star(0.72, 0.66, 0.12); Star(0.74, 0.24, 0.07); end
    else if Name = 'alert-triangle' then begin L(0.50, 0.14, 0.88, 0.82); L(0.88, 0.82, 0.12, 0.82); L(0.12, 0.82, 0.50, 0.14); L(0.50, 0.40, 0.50, 0.63); AGraphics.DrawEllipse(Pen, CR(0.50, 0.74, 0.025)); end
    else if Name = 'info' then begin AGraphics.DrawEllipse(Pen, CR(0.50, 0.50, 0.34)); L(0.50, 0.42, 0.50, 0.72); AGraphics.DrawEllipse(Pen, CR(0.50, 0.28, 0.025)); end
    else if Name = 'chevron-right' then begin L(0.36, 0.20, 0.64, 0.50); L(0.64, 0.50, 0.36, 0.80); end
    else if Name = 'chevron-down' then begin L(0.20, 0.36, 0.50, 0.64); L(0.50, 0.64, 0.80, 0.36); end
    else if Name = 'filter' then begin L(0.16, 0.28, 0.84, 0.28); L(0.28, 0.50, 0.72, 0.50); L(0.40, 0.72, 0.60, 0.72); end
    else if Name = 'trash' then begin L(0.20, 0.28, 0.80, 0.28); L(0.38, 0.18, 0.62, 0.18); L(0.28, 0.28, 0.32, 0.86); L(0.72, 0.28, 0.68, 0.86); L(0.32, 0.86, 0.68, 0.86); L(0.44, 0.42, 0.44, 0.74); L(0.56, 0.42, 0.56, 0.74); end
    else if Name = 'external-link' then begin L(0.62, 0.18, 0.84, 0.18); L(0.84, 0.18, 0.84, 0.40); L(0.84, 0.18, 0.48, 0.54); L(0.62, 0.30, 0.22, 0.30); L(0.22, 0.30, 0.22, 0.82); L(0.22, 0.82, 0.74, 0.82); L(0.74, 0.82, 0.74, 0.50); end
    else if Name = 'user' then begin AGraphics.DrawEllipse(Pen, CR(0.50, 0.34, 0.18)); AGraphics.DrawArc(Pen, CR(0.50, 0.82, 0.32), 200, 140); end
    else if Name = 'shield' then begin L(0.50, 0.12, 0.84, 0.26); L(0.84, 0.26, 0.76, 0.62); L(0.76, 0.62, 0.50, 0.90); L(0.50, 0.90, 0.24, 0.62); L(0.24, 0.62, 0.16, 0.26); L(0.16, 0.26, 0.50, 0.12); end;
  finally Pen.Free; end;
end;

function THbCustomControl.CreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
begin
  Result := HbCreateRoundRectPath(ARect, ARadius);
end;

procedure THbCustomControl.DrawWebRoundedSurface(AGraphics: TGPGraphics; const ARect: TGPRectF;
  ARadius: Single; ABgColor, ABorderColor: TAlphaColor; AElevation: Integer; AIsDark: Boolean);
begin
  HbDrawWebRoundedSurface(AGraphics, ARect, ARadius, ABgColor, ABorderColor, AElevation, AIsDark);
end;

procedure THbCustomControl.DrawHbVectorIcon(AGraphics: TGPGraphics; const ARect: TGPRectF;
  const AIconName: string; AColor: TAlphaColor; AStrokeWidth: Single);
begin
  HbDrawVectorIcon(AGraphics, ARect, AIconName, AColor, AStrokeWidth);
end;

procedure THbCustomControl.DrawFocusRing(AGraphics: TGPGraphics; const ARect: TGPRectF; ARadius: Single);
var
  RingPen: TGPPen;
  RingRect: TGPRectF;
  Path: TGPGraphicsPath;
  Tokens: THbTokens;
begin
  if not (FHasFocus and TabStop) then
    Exit;

  Tokens := GetTokens;
  RingPen := TGPPen.Create(ColorToARGB(Tokens.FocusRing), 1.5);
  try
    RingRect := ARect;
    // 严格限制在控件自身可见矩形内（缩进 1px），防止超出边界被 Windows 窗口矩形硬切成尖锐矩形边框
    if (RingRect.Width > 4.0) and (RingRect.Height > 4.0) then
    begin
      RingRect.X := RingRect.X + 1.0;
      RingRect.Y := RingRect.Y + 1.0;
      RingRect.Width := RingRect.Width - 2.0;
      RingRect.Height := RingRect.Height - 2.0;
    end;
    Path := CreateRoundRectPath(RingRect, Max(1.0, ARadius - 1.0));
    try
      AGraphics.DrawPath(RingPen, Path);
    finally
      Path.Free;
    end;
  finally
    RingPen.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbButton Implementation
  -------------------------------------------------------------------------- }

constructor THbButton.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FKind := bkPrimary; FSize := bsM; FPill := True; FCaption := 'Button';
  FIconName := ''; FAutoFitPadding := False; FUpdatingDpiMetrics := False;
  Cursor := crHandPoint; TabStop := True;
  var DefSz := GetDefaultSize;
  SetBounds(0, 0, DefSz.cx, DefSz.cy);
end;

function THbButton.GetDefaultSize: TSize;
begin
  case FSize of
    bsS: Result := TSize.Create(ScalePixels(72), ScalePixels(26));
    bsM: Result := TSize.Create(ScalePixels(96), ScalePixels(36));
    bsL: Result := TSize.Create(ScalePixels(120), ScalePixels(46));
  end;
end;

procedure THbButton.SetKind(Value: THbBtnKind);
begin
  if FKind <> Value then
  begin
    FKind := Value;
    Invalidate;
  end;
end;

procedure THbButton.SetSize(Value: THbBtnSize);
begin
  if FSize <> Value then
  begin
    FSize := Value;
    var Sz := GetDefaultSize;
    SetBounds(Left, Top, Sz.cx, Sz.cy);
    if FAutoFitPadding then RecalcAutoFitSize else Invalidate;
  end;
end;

procedure THbButton.SetCaption(const Value: string);
begin
  if FCaption <> Value then begin FCaption := Value; if FAutoFitPadding then RecalcAutoFitSize else Invalidate; end;
end;

procedure THbButton.SetIconName(const Value: string);
begin
  if FIconName <> Value then begin FIconName := Value; if FAutoFitPadding then RecalcAutoFitSize else Invalidate; end;
end;

procedure THbButton.SetAutoFitPadding(Value: Boolean);
begin
  if FAutoFitPadding <> Value then begin FAutoFitPadding := Value; if FAutoFitPadding then RecalcAutoFitSize else Invalidate; end;
end;

procedure THbButton.SetPill(Value: Boolean);
begin
  if FPill <> Value then begin FPill := Value; Invalidate; end;
end;

procedure THbButton.RecalcAutoFitSize;
var Tokens: THbTokens; FontSize, W, H: Single; Ch: Char;
begin
  Tokens := GetTokens;
  case FSize of bsS: FontSize := Tokens.SizeS; bsL: FontSize := Tokens.SizeL; else FontSize := Tokens.SizeM; end;
  W := 0.0; for Ch in FCaption do if Ord(Ch) > 127 then W := W + FontSize * 1.05 else W := W + FontSize * 0.62;
  if FIconName <> '' then W := W + FontSize * 2.0;
  W := W + Tokens.SpaceL * 2;
  H := 36.0; case FSize of bsS: H := 26.0; bsL: H := 46.0; end;
  FBaseWidthDip := Max(56.0, W); FBaseHeightDip := Max(H, FontSize * 1.8 + Tokens.SpaceS);
  FUpdatingDpiMetrics := True;
  try SetBounds(Left, Top, ScalePixels(FBaseWidthDip), ScalePixels(FBaseHeightDip)); finally FUpdatingDpiMetrics := False; end;
  Invalidate;
end;

procedure THbButton.SetBounds(ALeft, ATop, AWidth, AHeight: Integer);
var PPI: Integer;
begin
  inherited SetBounds(ALeft, ATop, AWidth, AHeight);
  if FUpdatingDpiMetrics or (csDestroying in ComponentState) then Exit;
  PPI := Max(1, GetControlPPI);
  FBaseWidthDip := AWidth * 96.0 / PPI; FBaseHeightDip := AHeight * 96.0 / PPI;
end;

procedure THbButton.UpdateDpiMetrics(ANewPPI: Integer);
begin
  if FAutoFitPadding then RecalcAutoFitSize else
  begin
    FUpdatingDpiMetrics := True;
    try SetBounds(Left, Top, THbTheme.GetScaledPixels(FBaseWidthDip, ANewPPI), THbTheme.GetScaledPixels(FBaseHeightDip, ANewPPI)); finally FUpdatingDpiMetrics := False; end;
  end;
  inherited UpdateDpiMetrics(ANewPPI);
end;

procedure THbButton.Click;
var
  Ev: TTouchEvidence;
begin
  inherited Click;
  if FTouchpoint <> nil then
  begin
    Ev := FTouchpoint.EmitEvidence;
    if Ev.TouchpointId = '' then
      Ev.TouchpointId := FTouchpoint.GetID;
    if (Ev.SurfaceId = '') and (SurfaceId <> '') then
      Ev.SurfaceId := SurfaceId;
    if Ev.ActionType = '' then
      Ev.ActionType := 'Click';
    if Ev.TimestampUtc <= 0 then
      Ev.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
    Ev.Success := True;
    Ev.SupportDeflected := True;
    THbTouchpointEngine.Instance.EmitEvidence(Ev);
  end
  else if TouchpointId <> '' then
  begin
    Ev := Default(TTouchEvidence);
    Ev.TouchpointId := TouchpointId;
    Ev.SurfaceId := SurfaceId;
    Ev.ActionType := 'Click';
    Ev.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
    Ev.Success := True;
    THbTouchpointEngine.Instance.EmitEvidence(Ev);
  end;
end;

procedure THbButton.Paint;
var
  Tokens: THbTokens;
  RadiusPx: Single;
  ParentBg: TAlphaColor;
  Style: THbResolvedButtonStyle;
  SurfaceRect, IconRect, TextRect: TGPRectF;
  Scope: THbPaintScope;
  Font: TGPFont;
  TextBrush: TGPSolidBrush;
  FontStyle: Integer;
  FontSize: Single;
  IsDark: Boolean;
  IconW, IconGap: Single;
begin
  inherited Paint;
  Tokens := GetTokens;
  ParentBg := GetContainerBgColor;
  IsDark := THbTheme.IsDarkSurface;
  RadiusPx := IfThen(FPill, Height * 0.5, ScaleDIP(Tokens.RadiusM));
  SurfaceRect := MakeRect(0.5, 0.5, Width - 1.0, Height - 1.0);
  Style := THbStyleResolver.ResolveButton(
    Tokens,
    THbStyleBtnKind(Ord(FKind)),
    THbStyleControlState(Ord(CurrentState)),
    FHoverProgress,
    ParentBg);

  Scope := THbPaintScope.BeginPaint(Canvas, Canvas.ClipRect);
  try
    EraseBackground(Scope.Graphics);
    DrawWebRoundedSurface(Scope.Graphics, SurfaceRect, RadiusPx, Style.BgColor, Style.BorderColor, Style.Elevation, IsDark);
    if FHasFocus and (CurrentState <> csDisabled) then
      DrawFocusRing(Scope.Graphics, SurfaceRect, RadiusPx);

    case FSize of
      bsS: FontSize := Tokens.SizeS;
      bsL: FontSize := Tokens.SizeL;
    else
      FontSize := Tokens.SizeM;
    end;
    if Style.IsBold then
      FontStyle := FontStyleBold
    else
      FontStyle := FontStyleRegular;
    Font := GetCachedFont(Tokens.FontFamily, ScaleDIP(FontSize), FontStyle);

    IconGap := 0.0;
    if FIconName <> '' then
    begin
      IconW := ScaleDIP(FontSize * 1.55);
      IconGap := IconW + ScaleDIP(Tokens.SpaceXS);
      IconRect := MakeRect(SurfaceRect.X + ScaleDIP(Tokens.SpaceS), SurfaceRect.Y + (SurfaceRect.Height - IconW) * 0.5, IconW, IconW);
      DrawHbVectorIcon(Scope.Graphics, IconRect, FIconName, Style.TextColor, Max(1.0, ScaleDIP(1.6)));
    end;
    TextRect := SurfaceRect;
    TextRect.X := TextRect.X + IconGap;
    TextRect.Width := Max(1.0, TextRect.Width - IconGap);
    TextBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Style.TextColor));
    Scope.Graphics.DrawString(FCaption, -1, Font, TextRect, GStringFormatCenter, TextBrush);
  finally
    Scope.EndPaint;
  end;
end;

{ --------------------------------------------------------------------------
  THbDualButton Implementation
  -------------------------------------------------------------------------- }

constructor THbDualButton.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Cursor := crHandPoint;
  FCaptionFree := '开场白 · 免费';
  FCaptionPoints := 'AI 方案';
  FPointsCost := 5;
  FShowYuanHint := True;
  FFreeEnabledOnly := False;
  FHoverPart := 0;
  FPressPart := 0;
  SetBounds(0, 0, ScalePixels(190), ScalePixels(32));
end;

procedure THbDualButton.SetCaptionFree(const Value: string);
begin
  if FCaptionFree <> Value then
  begin
    FCaptionFree := Value;
    Invalidate;
  end;
end;

procedure THbDualButton.SetCaptionPoints(const Value: string);
begin
  if FCaptionPoints <> Value then
  begin
    FCaptionPoints := Value;
    Invalidate;
  end;
end;

procedure THbDualButton.SetPointsCost(Value: Integer);
begin
  if FPointsCost <> Value then
  begin
    FPointsCost := Value;
    Invalidate;
  end;
end;

procedure THbDualButton.SetShowYuanHint(Value: Boolean);
begin
  if FShowYuanHint <> Value then
  begin
    FShowYuanHint := Value;
    Invalidate;
  end;
end;

procedure THbDualButton.SetFreeEnabledOnly(Value: Boolean);
begin
  if FFreeEnabledOnly <> Value then
  begin
    FFreeEnabledOnly := Value;
    Invalidate;
  end;
end;

procedure THbDualButton.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  HalfW: Single;
  NewPart: Integer;
begin
  inherited;
  HalfW := Width * 0.5;
  if X < HalfW then
    NewPart := 1
  else
    NewPart := 2;

  if FHoverPart <> NewPart then
  begin
    FHoverPart := NewPart;
    if (NewPart = 2) and FShowYuanHint and (FPointsCost > 0) then
      Hint := Format('消耗 %d 点 (≈ ¥%.2f)', [FPointsCost, FPointsCost * 0.1])
    else
      Hint := '';
    ShowHint := Hint <> '';
    Invalidate;
  end;
end;

procedure THbDualButton.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  FHoverPart := 0;
  FPressPart := 0;
  Invalidate;
end;

procedure THbDualButton.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Button = mbLeft) and Enabled then
  begin
    if X < (Width * 0.5) then
      FPressPart := 1
    else
      FPressPart := 2;
    Invalidate;
  end;
end;

procedure THbDualButton.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  HitPart: Integer;
begin
  inherited;
  if Button = mbLeft then
  begin
    HitPart := 0;
    if PtInRect(ClientRect, Point(X, Y)) then
    begin
      if X < (Width * 0.5) then
        HitPart := 1
      else
        HitPart := 2;
    end;

    if (FPressPart = 1) and (HitPart = 1) and Assigned(FOnFreeClick) then
      FOnFreeClick(Self)
    else if (FPressPart = 2) and (HitPart = 2) and Assigned(FOnPointsClick) then
      FOnPointsClick(Self);
    FPressPart := 0;
    Invalidate;
  end;
end;

procedure THbDualButton.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  LeftRect, RightRect: TGPRectF;
  Radius: Single;
  LeftPath, RightPath: TGPGraphicsPath;
  LeftBrush, RightBrush: TGPSolidBrush;
  LeftPen: TGPPen;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  TextBrush: TGPSolidBrush;
  PointsLabel: string;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    var HalfW := (Width - 8.0) * 0.5;
    LeftRect := MakeRect(1.0, 1.0, HalfW, Height - 2.0);
    RightRect := MakeRect(HalfW + 6.0, 1.0, HalfW, Height - 2.0);
    Radius := LeftRect.Height * 0.5;

    // 1. Draw Left Free Track (Ghost / Success Outlined)
    LeftPath := CreateRoundRectPath(LeftRect, Radius);
    try
      if (FHoverPart = 1) or (FPressPart = 1) then
      begin
        var LeftAlpha: Byte := 160;
        if (FHoverPart = 1) and (FPressPart = 1) then
          LeftAlpha := 255;
        LeftBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.SuccessSoft, LeftAlpha));
        try Graphics.FillPath(LeftBrush, LeftPath); finally LeftBrush.Free; end;
      end;
      LeftPen := TGPPen.Create(ColorToARGB(Tokens.Success), ScaleDIP(1.2));
      try Graphics.DrawPath(LeftPen, LeftPath); finally LeftPen.Free; end;
    finally
      LeftPath.Free;
    end;

    // 2. Draw Right Points Track (Solid Primary Gold)
    RightPath := CreateRoundRectPath(RightRect, Radius);
    try
      var PriColor := Tokens.Primary;
      if (FHoverPart = 2) and (FPressPart = 2) then
        PriColor := Tokens.PrimaryPressed
      else if (FHoverPart = 2) then
        PriColor := Tokens.PrimaryHover;

      RightBrush := TGPSolidBrush.Create(ColorToARGB(PriColor));
      try Graphics.FillPath(RightBrush, RightPath); finally RightBrush.Free; end;
    finally
      RightPath.Free;
    end;

    // 3. Render Texts
    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetAlignment(StringAlignmentCenter);
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          // Left Text (Success)
          TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Success));
          try Graphics.DrawString(FCaptionFree, -1, Font, LeftRect, StrFmt, TextBrush); finally TextBrush.Free; end;

          // Right Text (OnPrimary)
          if FPointsCost > 0 then
            PointsLabel := Format('%s · %d点', [FCaptionPoints, FPointsCost])
          else
            PointsLabel := FCaptionPoints;

          TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.OnPrimary));
          try Graphics.DrawString(PointsLabel, -1, Font, RightRect, StrFmt, TextBrush); finally TextBrush.Free; end;
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbChip Implementation
  -------------------------------------------------------------------------- }

constructor THbChip.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Cursor := crHandPoint;
  FTone := ttNeutral;
  FSelected := False;
  FClosable := False;
  FCaption := 'Chip';
  FClosePressed := False;
  SetBounds(0, 0, ScalePixels(70), ScalePixels(24));
end;

procedure THbChip.SetTone(Value: THbChipTone);
begin
  if FTone <> Value then
  begin
    FTone := Value;
    Invalidate;
  end;
end;

procedure THbChip.SetSelected(Value: Boolean);
begin
  if FSelected <> Value then
  begin
    FSelected := Value;
    Invalidate;
  end;
end;

procedure THbChip.SetClosable(Value: Boolean);
begin
  if FClosable <> Value then
  begin
    FClosable := Value;
    Invalidate;
  end;
end;

procedure THbChip.SetCaption(const Value: string);
begin
  if FCaption <> Value then
  begin
    FCaption := Value;
    Invalidate;
  end;
end;

function THbChip.GetCloseRect: TGPRectF;
var
  Sz: Single;
begin
  Sz := ScaleDIP(14.0);
  Result := MakeRect(Width - ScaleDIP(18.0), (Height - Sz) * 0.5, Sz, Sz);
end;

procedure THbChip.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  R: TGPRectF;
  NewHover: Boolean;
begin
  inherited;
  if FClosable then
  begin
    R := GetCloseRect;
    NewHover := (X >= R.X) and (X <= R.X + R.Width) and (Y >= R.Y) and (Y <= R.Y + R.Height);
    if FCloseHovered <> NewHover then
    begin
      FCloseHovered := NewHover;
      Invalidate;
    end;
  end;
end;

procedure THbChip.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FCloseHovered then
  begin
    FCloseHovered := False;
    Invalidate;
  end;
end;

procedure THbChip.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  R: TGPRectF;
begin
  inherited;
  if (Button = mbLeft) and FClosable then
  begin
    R := GetCloseRect;
    FClosePressed := (X >= R.X) and (X <= R.X + R.Width) and (Y >= R.Y) and (Y <= R.Y + R.Height);
  end
  else
    FClosePressed := False;
end;

procedure THbChip.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  R: TGPRectF;
  IsHit: Boolean;
begin
  inherited;
  if (Button = mbLeft) and FClosePressed and FClosable then
  begin
    R := GetCloseRect;
    IsHit := (X >= R.X) and (X <= R.X + R.Width) and (Y >= R.Y) and (Y <= R.Y + R.Height);
    if IsHit and Assigned(FOnClose) then
      FOnClose(Self);
  end;
  FClosePressed := False;
end;

procedure THbChip.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  RectF, TextRect, CloseR: TGPRectF;
  Radius: Single;
  Path: TGPGraphicsPath;
  Brush, CloseBgBrush: TGPSolidBrush;
  ClosePen: TGPPen;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  TextBrush: TGPSolidBrush;
  BgColor, TextColor: TAlphaColor;
  Pad: Single;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    RectF := MakeRect(1.0, 1.0, Width - 2.0, Height - 2.0);
    Radius := RectF.Height * 0.5;

    if FSelected then
    begin
      BgColor := Tokens.Primary;
      TextColor := Tokens.OnPrimary;
    end
    else
    begin
      case FTone of
        ttBrand:      begin BgColor := Tokens.Soft; TextColor := Tokens.Primary; end;
        ttSuccess:    begin BgColor := Tokens.SuccessSoft; TextColor := Tokens.Success; end;
        ttWarning:    begin BgColor := Tokens.WarningSoft; TextColor := Tokens.Warning; end;
        ttDanger:     begin BgColor := Tokens.DangerSoft; TextColor := Tokens.Danger; end;
        ttChange:     begin BgColor := Tokens.ChangeSoft; TextColor := Tokens.Change; end;
        ttNotice:     begin BgColor := Tokens.NoticeSoft; TextColor := Tokens.Notice; end;
        ttUnresolved: begin BgColor := Tokens.UnresolvedSoft; TextColor := Tokens.Unresolved; end;
        else          begin BgColor := Tokens.Soft; TextColor := Tokens.Ink; end;
      end;
    end;

    Path := CreateRoundRectPath(RectF, Radius);
    try
      Brush := TGPSolidBrush.Create(ColorToARGB(BgColor));
      try Graphics.FillPath(Brush, Path); finally Brush.Free; end;
    finally
      Path.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          if FClosable then
          begin
            StrFmt.SetAlignment(StringAlignmentNear);
            TextRect := MakeRect(ScaleDIP(Tokens.SpaceS), 0.0, Width - ScaleDIP(24.0), Height);
          end
          else
          begin
            StrFmt.SetAlignment(StringAlignmentCenter);
            TextRect := RectF;
          end;

          TextBrush := TGPSolidBrush.Create(ColorToARGB(TextColor));
          try Graphics.DrawString(FCaption, -1, Font, TextRect, StrFmt, TextBrush); finally TextBrush.Free; end;

          if FClosable then
          begin
            CloseR := GetCloseRect;
            if FCloseHovered or FClosePressed then
            begin
              CloseBgBrush := TGPSolidBrush.Create(ColorToARGB(TextColor, 40));
              try Graphics.FillEllipse(CloseBgBrush, CloseR); finally CloseBgBrush.Free; end;
            end;
            ClosePen := TGPPen.Create(ColorToARGB(TextColor), 1.2);
            try
              Pad := ScaleDIP(3.5);
              Graphics.DrawLine(ClosePen, CloseR.X + Pad, CloseR.Y + Pad, CloseR.X + CloseR.Width - Pad, CloseR.Y + CloseR.Height - Pad);
              Graphics.DrawLine(ClosePen, CloseR.X + CloseR.Width - Pad, CloseR.Y + Pad, CloseR.X + Pad, CloseR.Y + CloseR.Height - Pad);
            finally
              ClosePen.Free;
            end;
          end;
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbBadge Implementation
  -------------------------------------------------------------------------- }

constructor THbBadge.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTone := btNeutral;
  FShape := hpSquare;
  FCaption := 'Badge';
  SetBounds(0, 0, ScalePixels(56), ScalePixels(20));
end;

procedure THbBadge.SetTone(Value: THbBadgeTone);
begin
  if FTone <> Value then
  begin
    FTone := Value;
    Invalidate;
  end;
end;

procedure THbBadge.SetShape(Value: THbBadgeShape);
begin
  if FShape <> Value then
  begin
    FShape := Value;
    Invalidate;
  end;
end;

procedure THbBadge.SetCaption(const Value: string);
begin
  if FCaption <> Value then
  begin
    FCaption := Value;
    Invalidate;
  end;
end;

procedure THbBadge.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  RectF: TGPRectF;
  Radius: Single;
  Path: TGPGraphicsPath;
  Brush: TGPSolidBrush;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  TextBrush: TGPSolidBrush;
  BgColor, TextColor: TAlphaColor;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    RectF := MakeRect(1.0, 1.0, Width - 2.0, Height - 2.0);
    if FShape = hpPill then
      Radius := RectF.Height * 0.5
    else
      Radius := ScaleDIP(Tokens.RadiusS);

    case FTone of
      btBrand:      begin BgColor := Tokens.Soft; TextColor := Tokens.Primary; end;
      btSuccess:    begin BgColor := Tokens.SuccessSoft; TextColor := Tokens.Success; end;
      btWarning:    begin BgColor := Tokens.WarningSoft; TextColor := Tokens.Warning; end;
      btDanger:     begin BgColor := Tokens.DangerSoft; TextColor := Tokens.Danger; end;
      btChange:     begin BgColor := Tokens.ChangeSoft; TextColor := Tokens.Change; end;
      btNotice:     begin BgColor := Tokens.NoticeSoft; TextColor := Tokens.Notice; end;
      btUnresolved: begin BgColor := Tokens.UnresolvedSoft; TextColor := Tokens.Unresolved; end;
      else          begin BgColor := Tokens.SurfaceAlt; TextColor := Tokens.InkMuted; end;
    end;

    Path := CreateRoundRectPath(RectF, Radius);
    try
      Brush := TGPSolidBrush.Create(ColorToARGB(BgColor));
      try Graphics.FillPath(Brush, Path); finally Brush.Free; end;
    finally
      Path.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS * 0.95), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetAlignment(StringAlignmentCenter);
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          TextBrush := TGPSolidBrush.Create(ColorToARGB(TextColor));
          try Graphics.DrawString(FCaption, -1, Font, RectF, StrFmt, TextBrush); finally TextBrush.Free; end;
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbAvatar Implementation
  -------------------------------------------------------------------------- }

constructor THbAvatar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FInitials := '张';
  FSeed := '张';
  FSize := avsM;
  FStatusDot := sdNone;
  SetBounds(0, 0, ScalePixels(32), ScalePixels(32));
end;

procedure THbAvatar.SetInitials(const Value: string);
begin
  if FInitials <> Value then
  begin
    FInitials := Value;
    Invalidate;
  end;
end;

procedure THbAvatar.SetSeed(const Value: string);
begin
  if FSeed <> Value then
  begin
    FSeed := Value;
    Invalidate;
  end;
end;

procedure THbAvatar.SetSize(Value: THbAvatarSize);
var
  Dim: Integer;
begin
  if FSize <> Value then
  begin
    FSize := Value;
    Dim := ScalePixels(32);
    case FSize of
      avsS: Dim := ScalePixels(24);
      avsM: Dim := ScalePixels(32);
      avsL: Dim := ScalePixels(42);
      avsXL: Dim := ScalePixels(56);
    end;
    SetBounds(Left, Top, Dim, Dim);
    Invalidate;
  end;
end;

procedure THbAvatar.SetStatusDot(Value: THbAvatarStatus);
begin
  if FStatusDot <> Value then
  begin
    FStatusDot := Value;
    Invalidate;
  end;
end;

function THbAvatar.GetSeedColor(const ASeed: string): TAlphaColor;
begin
  Result := GetHbSeedColor(ASeed, GetTokens);
end;

procedure THbAvatar.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  RectF, DotRect: TGPRectF;
  Brush: TGPSolidBrush;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  TextBrush: TGPSolidBrush;
  DotPen: TGPPen;
  DotColor: TAlphaColor;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    RectF := MakeRect(1.0, 1.0, Width - 2.0, Height - 2.0);

    // Draw Circular Base
    var SeedBg := GetSeedColor(FSeed);
    Brush := TGPSolidBrush.Create(ColorToARGB(SeedBg));
    try
      Graphics.FillEllipse(Brush, RectF);
    finally
      Brush.Free;
    end;

    // Draw Initials (Width/Height are already DPI-scaled pixels; do not re-scale via ScaleDIP)
    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      var AvDiameter := Single(Min(Width, Height)) - 2.0;
      var FontPx := Max(9.0, AvDiameter * 0.42);
      if Length(FInitials) > 1 then
        FontPx := Max(8.0, AvDiameter * 0.34);
      Font := TGPFont.Create(FontFamily, FontPx, FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetAlignment(StringAlignmentCenter);
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          var TextColor: TAlphaColor := Tokens.Primary;
          if CalculateContrastRatio(TextColor, SeedBg) < 4.5 then
          begin
            if RelativeLuminance(SeedBg) > 0.5 then
              TextColor := $FF1E293B
            else
              TextColor := $FFFFFFFF;
          end;

          TextBrush := TGPSolidBrush.Create(ColorToARGB(TextColor));
          try Graphics.DrawString(FInitials, -1, Font, RectF, StrFmt, TextBrush); finally TextBrush.Free; end;
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;

    // Draw Status Dot with surface cutout ring
    if FStatusDot <> sdNone then
    begin
      DotColor := Tokens.Success;
      case FStatusDot of
        sdOnline:  DotColor := Tokens.Success;
        sdAway:    DotColor := Tokens.Warning;
        sdOffline: DotColor := Tokens.InkMuted;
      end;

      var DotD := Width * 0.28;
      DotRect := MakeRect(Width - DotD - 1, Height - DotD - 1, DotD, DotD);

      // Cutout Ring
      DotPen := TGPPen.Create(ColorToARGB(Tokens.Surface), 2.0);
      try Graphics.DrawEllipse(DotPen, DotRect); finally DotPen.Free; end;

      // Inner Dot
      Brush := TGPSolidBrush.Create(ColorToARGB(DotColor));
      try Graphics.FillEllipse(Brush, DotRect); finally Brush.Free; end;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbProgressRing Implementation
  -------------------------------------------------------------------------- }

constructor THbProgressRing.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FPercent := 68.0;
  FThickness := 8.0;
  FIndeterminate := False;
  FShowCaption := True;
  FAnimAngle := 0.0;
  FAnimId := 0;
  SetBounds(0, 0, ScalePixels(74), ScalePixels(74));
end;

destructor THbProgressRing.Destroy;
begin
  if FAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
    FAnimId := 0;
  end;
  inherited;
end;

procedure THbProgressRing.CMShowingChanged(var Message: TMessage);
begin
  inherited;
  UpdateAnimSubscription;
end;

procedure THbProgressRing.UpdateAnimSubscription;
var
  ShouldRun: Boolean;
begin
  ShouldRun := Showing and (not HandleAllocated or IsWindowVisible(Handle)) and
    (not (csDesigning in ComponentState)) and (not (csDestroying in ComponentState)) and
    THbPerfTier.CanAnimate and FIndeterminate;
  if ShouldRun and (FAnimId = 0) then
    FAnimId := THbAnimationScheduler.Instance.Subscribe(OnAnimTick)
  else if (not ShouldRun) and (FAnimId <> 0) then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
    FAnimId := 0;
  end;
end;

procedure THbProgressRing.SetPercent(Value: Double);
begin
  if FPercent <> Value then
  begin
    FPercent := EnsureRange(Value, 0.0, 100.0);
    Invalidate;
  end;
end;

procedure THbProgressRing.SetThickness(Value: Single);
begin
  if FThickness <> Value then
  begin
    FThickness := Value;
    Invalidate;
  end;
end;

procedure THbProgressRing.SetIndeterminate(Value: Boolean);
begin
  if FIndeterminate <> Value then
  begin
    FIndeterminate := Value;
    UpdateAnimSubscription;
    Invalidate;
  end;
end;

procedure THbProgressRing.SetShowCaption(Value: Boolean);
begin
  if FShowCaption <> Value then
  begin
    FShowCaption := Value;
    Invalidate;
  end;
end;

procedure THbProgressRing.OnAnimTick(ADeltaMs: Double);
begin
  if (not Showing) or (HandleAllocated and (not IsWindowVisible(Handle))) then
  begin
    if FAnimId <> 0 then
    begin
      THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
      FAnimId := 0;
    end;
    Exit;
  end;

  FAnimAngle := FAnimAngle + 16.0 * (ADeltaMs / 60.0);
  if FAnimAngle >= 360.0 then
    FAnimAngle := FAnimAngle - 360.0;
  Invalidate;
end;

procedure THbProgressRing.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  TrackPen, ActivePen: TGPPen;
  RectF: TGPRectF;
  SweepAngle, StartAngle: Single;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  TextBrush: TGPSolidBrush;
begin
  if FAnimId = 0 then
    UpdateAnimSubscription;

  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    var Thick := ScaleDIP(FThickness);
    var MinDim := Min(Width, Height);
    if Thick >= MinDim * 0.5 then
      Thick := MinDim * 0.25;
    if (Width - Thick - 2.0 <= 0) or (Height - Thick - 2.0 <= 0) then
      Exit;
    RectF := MakeRect(Thick * 0.5 + 1.0, Thick * 0.5 + 1.0, Width - Thick - 2.0, Height - Thick - 2.0);

    // Track
    TrackPen := TGPPen.Create(ColorToARGB(Tokens.Border), Thick);
    try
      Graphics.DrawEllipse(TrackPen, RectF);
    finally
      TrackPen.Free;
    end;

    // Active Arc
    ActivePen := TGPPen.Create(ColorToARGB(Tokens.Primary), Thick);
    try
      ActivePen.SetStartCap(LineCapRound);
      ActivePen.SetEndCap(LineCapRound);

      if FIndeterminate then
      begin
        StartAngle := FAnimAngle;
        SweepAngle := 100.0;
      end
      else
      begin
        StartAngle := -90.0;
        SweepAngle := (FPercent / 100.0) * 360.0;
      end;

      if SweepAngle > 0.1 then
        Graphics.DrawArc(ActivePen, RectF, StartAngle, SweepAngle);
    finally
      ActivePen.Free;
    end;

    // Text Caption
    if FShowCaption and not FIndeterminate then
    begin
      FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
      try
        Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeM), FontStyleBold, UnitPixel);
        try
          StrFmt := TGPStringFormat.Create;
          try
            StrFmt.SetAlignment(StringAlignmentCenter);
            StrFmt.SetLineAlignment(StringAlignmentCenter);

            TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Primary));
            try
              Graphics.DrawString(Format('%.0f%%', [FPercent]), -1, Font, RectF, StrFmt, TextBrush);
            finally
              TextBrush.Free;
            end;
          finally
            StrFmt.Free;
          end;
        finally
          Font.Free;
        end;
      finally
        FontFamily.Free;
      end;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbToast Implementation
  -------------------------------------------------------------------------- }

constructor THbToast.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FKind := tkSuccess;
  FMessageText := '操作已完成';
  FActionCaption := '';
  SetBounds(0, 0, ScalePixels(220), ScalePixels(36));
end;

procedure THbToast.SetKind(Value: THbToastKind);
begin
  if FKind <> Value then
  begin
    FKind := Value;
    Invalidate;
  end;
end;

procedure THbToast.SetMessageText(const Value: string);
begin
  if FMessageText <> Value then
  begin
    FMessageText := Value;
    Invalidate;
  end;
end;

procedure THbToast.SetActionCaption(const Value: string);
begin
  if FActionCaption <> Value then
  begin
    FActionCaption := Value;
    Invalidate;
  end;
end;

procedure THbToast.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  RectF, TextRect, IconRect: TGPRectF;
  Path: TGPGraphicsPath;
  Brush, IconBgBrush: TGPSolidBrush;
  Pen, IconPen: TGPPen;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  TextBrush: TGPSolidBrush;
  BgColor, BorderColor, TextColor: TAlphaColor;
  IconSz, IconX, IconY: Single;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    RectF := MakeRect(1.0, 1.0, Width - 2.0, Height - 2.0);

    case FKind of
      tkSuccess:
      begin
        BgColor := Tokens.Soft;
        BorderColor := Tokens.Success;
        TextColor := Tokens.Success;
      end;
      tkDanger:
      begin
        BgColor := Tokens.Soft;
        BorderColor := Tokens.Danger;
        TextColor := Tokens.Danger;
      end;
      tkWarning:
      begin
        BgColor := Tokens.Soft;
        BorderColor := Tokens.Warning;
        TextColor := Tokens.Warning;
      end;
      else
      begin
        BgColor := Tokens.Soft;
        BorderColor := Tokens.Info;
        TextColor := Tokens.Info;
      end;
    end;

    Path := CreateRoundRectPath(RectF, ScaleDIP(Tokens.RadiusM));
    try
      Brush := TGPSolidBrush.Create(ColorToARGB(BgColor));
      try Graphics.FillPath(Brush, Path); finally Brush.Free; end;

      Pen := TGPPen.Create(ColorToARGB(BorderColor), 1.0);
      try Graphics.DrawPath(Pen, Path); finally Pen.Free; end;
    finally
      Path.Free;
    end;

    // Vector Icon Circle + Shape
    IconSz := ScaleDIP(16.0);
    IconX := RectF.X + ScaleDIP(Tokens.SpaceS);
    IconY := (Height - IconSz) * 0.5;
    IconRect := MakeRect(IconX, IconY, IconSz, IconSz);

    IconBgBrush := TGPSolidBrush.Create(ColorToARGB(BorderColor, 35));
    try
      Graphics.FillEllipse(IconBgBrush, IconRect);
    finally
      IconBgBrush.Free;
    end;

    IconPen := TGPPen.Create(ColorToARGB(BorderColor), 1.4);
    try
      case FKind of
        tkSuccess:
        begin
          Graphics.DrawLine(IconPen, IconX + IconSz * 0.25, IconY + IconSz * 0.52, IconX + IconSz * 0.44, IconY + IconSz * 0.72);
          Graphics.DrawLine(IconPen, IconX + IconSz * 0.44, IconY + IconSz * 0.72, IconX + IconSz * 0.76, IconY + IconSz * 0.30);
        end;
        tkDanger:
        begin
          Graphics.DrawLine(IconPen, IconX + IconSz * 0.30, IconY + IconSz * 0.30, IconX + IconSz * 0.70, IconY + IconSz * 0.70);
          Graphics.DrawLine(IconPen, IconX + IconSz * 0.70, IconY + IconSz * 0.30, IconX + IconSz * 0.30, IconY + IconSz * 0.70);
        end;
        tkWarning:
        begin
          Graphics.DrawLine(IconPen, IconX + IconSz * 0.50, IconY + IconSz * 0.25, IconX + IconSz * 0.50, IconY + IconSz * 0.60);
          Graphics.DrawLine(IconPen, IconX + IconSz * 0.50, IconY + IconSz * 0.75, IconX + IconSz * 0.50, IconY + IconSz * 0.78);
        end;
        else
        begin
          Graphics.DrawLine(IconPen, IconX + IconSz * 0.50, IconY + IconSz * 0.25, IconX + IconSz * 0.50, IconY + IconSz * 0.28);
          Graphics.DrawLine(IconPen, IconX + IconSz * 0.50, IconY + IconSz * 0.45, IconX + IconSz * 0.50, IconY + IconSz * 0.75);
        end;
      end;
    finally
      IconPen.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetAlignment(StringAlignmentNear);
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          TextRect := MakeRect(IconX + IconSz + ScaleDIP(Tokens.SpaceS), 0.0, Width - (IconX + IconSz + ScaleDIP(Tokens.SpaceS * 2)), Height);

          TextBrush := TGPSolidBrush.Create(ColorToARGB(TextColor));
          try
            Graphics.DrawString(FMessageText, -1, Font, TextRect, StrFmt, TextBrush);
          finally
            TextBrush.Free;
          end;
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbSkeleton Implementation
  -------------------------------------------------------------------------- }

constructor THbSkeleton.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FVariant := skLine;
  FAnimated := True;
  FAnimOffset := 0.0;
  FAnimId := 0;
  SetBounds(0, 0, ScalePixels(160), ScalePixels(14));
  UpdateAnimSubscription;
end;

destructor THbSkeleton.Destroy;
begin
  if FAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
    FAnimId := 0;
  end;
  inherited;
end;

procedure THbSkeleton.CMShowingChanged(var Message: TMessage);
begin
  inherited;
  UpdateAnimSubscription;
end;

procedure THbSkeleton.UpdateAnimSubscription;
var
  ShouldRun: Boolean;
begin
  ShouldRun := Showing and (not HandleAllocated or IsWindowVisible(Handle)) and
    (not (csDesigning in ComponentState)) and (not (csDestroying in ComponentState)) and
    THbPerfTier.CanAnimate and FAnimated;
  if ShouldRun and (FAnimId = 0) then
    FAnimId := THbAnimationScheduler.Instance.Subscribe(OnAnimTick)
  else if (not ShouldRun) and (FAnimId <> 0) then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
    FAnimId := 0;
  end;
end;

procedure THbSkeleton.SetVariant(Value: THbSkeletonVariant);
begin
  if FVariant <> Value then
  begin
    FVariant := Value;
    Invalidate;
  end;
end;

procedure THbSkeleton.SetAnimated(Value: Boolean);
begin
  if FAnimated <> Value then
  begin
    FAnimated := Value;
    UpdateAnimSubscription;
    Invalidate;
  end;
end;

procedure THbSkeleton.OnAnimTick(ADeltaMs: Double);
begin
  if (not Showing) or (HandleAllocated and (not IsWindowVisible(Handle))) then
  begin
    if FAnimId <> 0 then
    begin
      THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
      FAnimId := 0;
    end;
    Exit;
  end;

  FAnimOffset := FAnimOffset + 0.08 * (ADeltaMs / 60.0);
  if FAnimOffset > 1.5 then
    FAnimOffset := -0.5;
  Invalidate;
end;

procedure THbSkeleton.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  RectF: TGPRectF;
  Radius: Single;
  Path: TGPGraphicsPath;
  Brush: TGPSolidBrush;
begin
  if FAnimId = 0 then
    UpdateAnimSubscription;

  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    EraseBackground(Graphics);

    RectF := MakeRect(1.0, 1.0, Width - 2.0, Height - 2.0);
    case FVariant of
      skCircle: Radius := RectF.Height * 0.5;
      skCard:   Radius := ScaleDIP(Tokens.RadiusM);
      else      Radius := ScaleDIP(Tokens.RadiusS);
    end;

    Path := CreateRoundRectPath(RectF, Radius);
    try
      Brush := TGPSolidBrush.Create(ColorToARGB(Tokens.Border));
      try
        Graphics.FillPath(Brush, Path);
      finally
        Brush.Free;
      end;
    finally
      Path.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbSectionHeader Implementation
  -------------------------------------------------------------------------- }

constructor THbSectionHeader.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTitle := '区段标题';
  FCount := -1;
  FTrailingLink := '';
  FTrailingPressed := False;
  SetBounds(0, 0, ScalePixels(240), ScalePixels(28));
end;

procedure THbSectionHeader.SetTitle(const Value: string);
begin
  if FTitle <> Value then
  begin
    FTitle := Value;
    Invalidate;
  end;
end;

procedure THbSectionHeader.SetCount(Value: Integer);
begin
  if FCount <> Value then
  begin
    FCount := Value;
    Invalidate;
  end;
end;

procedure THbSectionHeader.SetTrailingLink(const Value: string);
begin
  if FTrailingLink <> Value then
  begin
    FTrailingLink := Value;
    Invalidate;
  end;
end;

function THbSectionHeader.GetTrailingRect: TGPRectF;
var
  Tokens: THbTokens;
  Graphics: TGPGraphics;
  FontFamily: TGPFontFamily;
  Font: TGPFont;
  LayoutRect, BoundingBox: TGPRectF;
  StrFmt: TGPStringFormat;
begin
  if FTrailingLink = '' then
    Exit(MakeRect(0.0, 0.0, 0.0, 0.0));
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeM), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          LayoutRect := MakeRect(0.0, 0.0, Single(Width), Single(Height));
          Graphics.MeasureString(FTrailingLink, Length(FTrailingLink), Font, LayoutRect, StrFmt, BoundingBox);
          var LinkW := BoundingBox.Width + ScaleDIP(Tokens.SpaceS);
          Result := MakeRect(Width - LinkW - ScaleDIP(Tokens.SpaceXS), 0.0, LinkW, Single(Height));
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

procedure THbSectionHeader.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  R: TGPRectF;
begin
  inherited;
  if (Button = mbLeft) and (FTrailingLink <> '') then
  begin
    R := GetTrailingRect;
    FTrailingPressed := (X >= R.X) and (X <= R.X + R.Width) and (Y >= R.Y) and (Y <= R.Y + R.Height);
  end
  else
    FTrailingPressed := False;
end;

procedure THbSectionHeader.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  R: TGPRectF;
  IsHit: Boolean;
begin
  inherited;
  if (Button = mbLeft) and FTrailingPressed and (FTrailingLink <> '') then
  begin
    R := GetTrailingRect;
    IsHit := (X >= R.X) and (X <= R.X + R.Width) and (Y >= R.Y) and (Y <= R.Y + R.Height);
    if IsHit and Assigned(FOnTrailingClick) then
      FOnTrailingClick(Self);
  end;
  FTrailingPressed := False;
end;

procedure THbSectionHeader.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  TextBrush: TGPSolidBrush;
  TitleText: string;
  TrailingR: TGPRectF;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeM), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          // Left Title + Count
          if FCount >= 0 then
            TitleText := Format('%s (%d)', [FTitle, FCount])
          else
            TitleText := FTitle;

          StrFmt.SetFormatFlags(StrFmt.GetFormatFlags or StringFormatFlagsNoWrap);
          StrFmt.SetTrimming(StringTrimmingEllipsisCharacter);
          var TitleW := Single(Width);
          if FTrailingLink <> '' then
            TitleW := Single(Width) * 0.72;
          TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Ink));
          try
            StrFmt.SetAlignment(StringAlignmentNear);
            Graphics.DrawString(TitleText, -1, Font, MakeRect(0.0, 0.0, TitleW, Single(Height)), StrFmt, TextBrush);
          finally
            TextBrush.Free;
          end;

          // Trailing Link
          if FTrailingLink <> '' then
          begin
            TrailingR := GetTrailingRect;
            TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Primary));
            try
              StrFmt.SetAlignment(StringAlignmentFar);
              Graphics.DrawString(FTrailingLink, -1, Font, TrailingR, StrFmt, TextBrush);
            finally
              TextBrush.Free;
            end;
          end;
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ THbFlexPanel Implementation }

constructor THbFlexPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csAcceptsControls];
  FDirection := fdRow; FGapDip := 8.0; FPaddingDip := 14.0;
  FAlignItems := faCenter; FJustifyContent := fjStart; FIsReflowing := False;
end;

procedure THbFlexPanel.SetDirection(Value: THbFlexDirection);
begin if FDirection <> Value then begin FDirection := Value; Reflow; Invalidate; end; end;

procedure THbFlexPanel.SetGap(Value: Single);
begin if FGapDip <> Value then begin FGapDip := Value; Reflow; Invalidate; end; end;

procedure THbFlexPanel.SetFlexPadding(Value: Single);
begin if FPaddingDip <> Value then begin FPaddingDip := Value; Reflow; Invalidate; end; end;

procedure THbFlexPanel.SetAlignItems(Value: THbFlexAlign);
begin if FAlignItems <> Value then begin FAlignItems := Value; Reflow; Invalidate; end; end;

procedure THbFlexPanel.SetJustifyContent(Value: THbFlexJustify);
begin if FJustifyContent <> Value then begin FJustifyContent := Value; Reflow; Invalidate; end; end;

function THbFlexPanel.GetSurfaceColor: TAlphaColor;
begin Result := GetTokens.Surface; end;

procedure THbFlexPanel.Resize;
begin inherited; Reflow; end;

procedure THbFlexPanel.AlignControls(AControl: TControl; var Rect: TRect);
begin inherited; if not FIsReflowing then Reflow; end;

procedure THbFlexPanel.UpdateDpiMetrics(ANewPPI: Integer);
begin Reflow; inherited UpdateDpiMetrics(ANewPPI); end;

procedure THbFlexPanel.Reflow;
var
  I, N, WinCount, PadPx, GapPx, MainAvail, CrossAvail, MainUsed, GapActual, FreeSpace: Integer;
  Pos, CrossSize, CrossPos, MainSize, L, T, W, H: Integer;
  C: TControl;
  LDefer: Winapi.Windows.HDWP;
begin
  if FIsReflowing or (csDestroying in ComponentState) then Exit;
  FIsReflowing := True;
  try
    N := 0;
    WinCount := 0;
    for I := 0 to ControlCount - 1 do
    begin
      C := Controls[I];
      if C.Visible then
      begin
        Inc(N);
        if (C is TWinControl) and TWinControl(C).HandleAllocated then
          Inc(WinCount);
      end;
    end;
    if N = 0 then Exit;
    PadPx := ScalePixels(FPaddingDip); GapPx := ScalePixels(FGapDip);
    if FDirection = fdRow then begin MainAvail := Width - PadPx * 2; CrossAvail := Height - PadPx * 2; end
    else begin MainAvail := Height - PadPx * 2; CrossAvail := Width - PadPx * 2; end;
    MainUsed := 0;
    for I := 0 to ControlCount - 1 do if Controls[I].Visible then
      if FDirection = fdRow then Inc(MainUsed, Controls[I].Width) else Inc(MainUsed, Controls[I].Height);
    FreeSpace := MainAvail - MainUsed - GapPx * (N - 1);
    case FJustifyContent of
      fjCenter: begin GapActual := GapPx; Pos := PadPx + Max(0, FreeSpace div 2); end;
      fjEnd: begin GapActual := GapPx; Pos := PadPx + Max(0, FreeSpace); end;
      fjSpaceBetween: begin GapActual := GapPx; if N > 1 then GapActual := Max(GapPx, GapPx + FreeSpace div (N - 1)); Pos := PadPx; end;
    else
      GapActual := GapPx; Pos := PadPx;
    end;

    if HandleAllocated and (WinCount > 0) then
      LDefer := BeginDeferWindowPos(WinCount)
    else
      LDefer := 0;
    try
      for I := 0 to ControlCount - 1 do
      begin
        C := Controls[I]; if not C.Visible then Continue;
        if FDirection = fdRow then MainSize := C.Width else MainSize := C.Height;
        if FAlignItems = faStretch then CrossSize := Max(0, CrossAvail)
        else if FDirection = fdRow then CrossSize := C.Height else CrossSize := C.Width;
        CrossPos := PadPx;
        if FAlignItems = faCenter then CrossPos := PadPx + Max(0, (CrossAvail - CrossSize) div 2);
        if FDirection = fdRow then
        begin
          L := Pos;
          T := CrossPos;
          W := MainSize;
          H := CrossSize;
        end
        else
        begin
          L := CrossPos;
          T := Pos;
          W := CrossSize;
          H := MainSize;
        end;
        if (LDefer <> 0) and (C is TWinControl) and TWinControl(C).HandleAllocated then
        begin
          LDefer := DeferWindowPos(LDefer, TWinControl(C).Handle, 0, L, T, W, H, SWP_NOZORDER or SWP_NOACTIVATE);
          if LDefer = 0 then
            C.SetBounds(L, T, W, H);
        end
        else
          C.SetBounds(L, T, W, H);
        Pos := Pos + MainSize + GapActual;
      end;
    finally
      if LDefer <> 0 then
        EndDeferWindowPos(LDefer);
    end;
  finally FIsReflowing := False; end;
end;

procedure THbFlexPanel.Paint;
var Graphics: TGPGraphics; Brush: TGPSolidBrush; R: TGPRectF;
begin
  inherited Paint; Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias); Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);
    EraseBackground(Graphics); R := MakeRect(0.5, 0.5, Width - 1.0, Height - 1.0);
    Brush := TGPSolidBrush.Create(ColorToARGB(GetSurfaceColor));
    try Graphics.FillRectangle(Brush, R); finally Brush.Free; end;
  finally Graphics.Free; end;
end;

initialization
  InitializeCriticalSection(GFontCacheLock);
  GFontFamilyCache := TDictionary<string, TGPFontFamily>.Create;
  GFontCache := TDictionary<string, TGPFont>.Create;
  GStringFormatCenter := TGPStringFormat.Create;
  GStringFormatCenter.SetAlignment(StringAlignmentCenter);
  GStringFormatCenter.SetLineAlignment(StringAlignmentCenter);

finalization
  GStringFormatCenter.Free;
  for var F in GFontCache.Values do
    F.Free;
  GFontCache.Free;
  for var Family in GFontFamilyCache.Values do
    Family.Free;
  GFontFamilyCache.Free;
  DeleteCriticalSection(GFontCacheLock);

end.

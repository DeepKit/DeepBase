{ ============================================================================
  DeepBase.HB.Tray.Types - Universal Tray Icon, Menu & Flyout Contract Types

  Version: 2.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Shared contracts for token-driven tray icon, popup menu, and flyout:
               - Multi-zone items & severity badge levels (none/info/warn/error)
               - Pure multi-monitor 4-edge flyout positioning (via THbMonitorGuardMath)
               - Pure focus-loss dismiss & click/deactivate-race debounce predicates
  ============================================================================ }

unit DeepBase.HB.Tray.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types;

type
  /// <summary>
  /// Types of items in the modern HB tray menu.
  /// </summary>
  THbTrayItemKind = (
    tikHeader,      // Status header (App name, state badge, subtitle)
    tikItem,        // Standard clickable action
    tikSeparator,   // Divider line
    tikCheck,       // Toggle checkable item
    tikRadio        // Radio selectable item
  );

  /// <summary>
  /// Header status configuration for tray menu.
  /// </summary>
  THbTrayHeaderData = record
    Title: string;
    Subtitle: string;
    VersionText: string;
    Tone: THbBadgeTone;
    HasBreathingDot: Boolean;
    Visible: Boolean;
  end;

  /// <summary>
  /// Single item definition in the tray popup menu.
  /// </summary>
  THbTrayMenuItemData = record
    Id: string;
    Caption: string;
    ShortcutText: string;
    Kind: THbTrayItemKind;
    IsDefault: Boolean;      // Rendered in bold (e.g. Open Main Console)
    IsChecked: Boolean;      // Checked state for tikCheck/tikRadio
    IsDestructive: Boolean;  // Rendered in danger red on hover (e.g. Exit)
    IsEnabled: Boolean;
    BadgeText: string;
    BadgeTone: THbBadgeTone;
    Tag: NativeInt;
  end;

  /// <summary>
  /// Taskbar edge location relative to the current monitor.
  /// </summary>
  THbTaskbarEdge = (tbeBottom, tbeTop, tbeLeft, tbeRight, tbeUnknown);

  /// <summary>
  /// Tray icon status severity driving badge/dot color.
  /// </summary>
  THbTrayBadgeSeverity = (tbsNone, tbsInfo, tbsWarn, tbsError);

  /// <summary>
  /// Monitor + taskbar geometry passed into pure flyout placement math.
  /// </summary>
  THbTrayTaskbarInfo = record
    Edge: THbTaskbarEdge;
    TaskbarRect: TRect;
    WorkareaRect: TRect;
    DPI: Integer;
  end;

  /// <summary>
  /// Outcome of clicking tray icon when toggling a flyout that also auto-dismisses on focus loss.
  /// </summary>
  THbTrayToggleDecision = (ttdOpen, ttdClose, ttdSuppressAfterDismiss);

/// <summary>
/// Infers taskbar edge on a monitor by comparing WorkareaRect against BoundsRect so secondary
/// monitors with taskbars do not rely solely on primary-only Shell APIs.
/// </summary>
function InferTaskbarEdgeFromMonitor(const AWorkareaRect, ABoundsRect: TRect): THbTaskbarEdge;

/// <summary>
/// Computes flyout screen bounds anchored near AAnchorPt across all 4 taskbar edges,
/// clamped to WorkareaRect via THbMonitorGuardMath.
/// </summary>
function ComputeTrayFlyoutBounds(const AAnchorPt: TPoint; const AFlyoutSizeDip: TSize;
  const ATaskbar: THbTrayTaskbarInfo; AMarginDip: Single = 8.0): TRect;

/// <summary>
/// Pure focus-loss predicate for WM_ACTIVATE(WA_INACTIVE) / WM_KILLFOCUS:
/// dismiss only when target window is outside flyout, its children, and its GW_OWNER popup chain.
/// </summary>
function ShouldDismissTrayFlyout(ATargetHwnd, AFlyoutHwnd: NativeUInt;
  AIsChildOfFlyout, AIsInOwnerChain: Boolean): Boolean;

/// <summary>
/// Pure toggle/debounce decision resolving the race between tray-icon click and WA_INACTIVE dismiss.
/// </summary>
function ResolveTrayFlyoutToggle(AIsCurrentlyVisible: Boolean;
  AMsSinceLastDismiss, ADebounceMs: Int64): THbTrayToggleDecision;

implementation

function InferTaskbarEdgeFromMonitor(const AWorkareaRect, ABoundsRect: TRect): THbTaskbarEdge;
var
  TopGap, BottomGap, LeftGap, RightGap, MaxGap: Integer;
begin
  TopGap := Max(0, AWorkareaRect.Top - ABoundsRect.Top);
  BottomGap := Max(0, ABoundsRect.Bottom - AWorkareaRect.Bottom);
  LeftGap := Max(0, AWorkareaRect.Left - ABoundsRect.Left);
  RightGap := Max(0, ABoundsRect.Right - AWorkareaRect.Right);

  MaxGap := Max(Max(TopGap, BottomGap), Max(LeftGap, RightGap));
  if MaxGap <= 0 then
    Exit(tbeUnknown);

  if BottomGap = MaxGap then
    Result := tbeBottom
  else if TopGap = MaxGap then
    Result := tbeTop
  else if RightGap = MaxGap then
    Result := tbeRight
  else
    Result := tbeLeft;
end;

function ComputeTrayFlyoutBounds(const AAnchorPt: TPoint; const AFlyoutSizeDip: TSize;
  const ATaskbar: THbTrayTaskbarInfo; AMarginDip: Single): TRect;
var
  DPI: Integer;
  Scale: Single;
  W, H, MarginPx: Integer;
  L, T: Integer;
  Work: TRect;
  EffectiveEdge: THbTaskbarEdge;
begin
  DPI := ATaskbar.DPI;
  if DPI <= 0 then
    DPI := 96;
  Scale := DPI / 96.0;

  W := Max(120, Round(Max(120, AFlyoutSizeDip.cx) * Scale));
  H := Max(80, Round(Max(80, AFlyoutSizeDip.cy) * Scale));
  MarginPx := Max(0, Round(AMarginDip * Scale));
  Work := ATaskbar.WorkareaRect;

  EffectiveEdge := ATaskbar.Edge;
  if EffectiveEdge = tbeUnknown then
  begin
    if AAnchorPt.Y <= Work.Top + (Work.Height div 3) then
      EffectiveEdge := tbeTop
    else
      EffectiveEdge := tbeBottom;
  end;

  case EffectiveEdge of
    tbeTop:
      begin
        L := AAnchorPt.X - (W div 2);
        T := Work.Top + MarginPx;
      end;
    tbeLeft:
      begin
        L := Work.Left + MarginPx;
        T := AAnchorPt.Y - (H div 2);
      end;
    tbeRight:
      begin
        L := Work.Right - W - MarginPx;
        T := AAnchorPt.Y - (H div 2);
      end;
  else
    // tbeBottom (default Windows taskbar position)
    begin
      L := AAnchorPt.X - (W div 2);
      T := Work.Bottom - H - MarginPx;
    end;
  end;

  Result := THbMonitorGuardMath.ClampOverlayToWorkarea(
    Rect(L, T, L + W, T + H),
    Work,
    DPI,
    AMarginDip
  );
end;

function ShouldDismissTrayFlyout(ATargetHwnd, AFlyoutHwnd: NativeUInt;
  AIsChildOfFlyout, AIsInOwnerChain: Boolean): Boolean;
begin
  if AFlyoutHwnd = 0 then
    Exit(False);
  if (ATargetHwnd <> 0) and (ATargetHwnd = AFlyoutHwnd) then
    Exit(False);
  if AIsChildOfFlyout or AIsInOwnerChain then
    Exit(False);
  Result := True;
end;

function ResolveTrayFlyoutToggle(AIsCurrentlyVisible: Boolean;
  AMsSinceLastDismiss, ADebounceMs: Int64): THbTrayToggleDecision;
begin
  if AIsCurrentlyVisible then
    Exit(ttdClose);
  if (ADebounceMs > 0) and (AMsSinceLastDismiss >= 0) and (AMsSinceLastDismiss <= ADebounceMs) then
    Exit(ttdSuppressAfterDismiss);
  Result := ttdOpen;
end;

end.

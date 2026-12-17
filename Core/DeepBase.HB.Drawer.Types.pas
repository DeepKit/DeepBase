{ ============================================================================
  DeepBase.HB.Drawer.Types - Three-Edge Slide-Over Drawer Pure Math & Types

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure RTL contracts for WP4 THbDrawer:
               - Right / Left / Bottom slide-out edges
               - 96-DPI Single DIP sizing with <= 92% viewport ratio clamping
               - Ease-Out Cubic 150ms animation curve
  ============================================================================ }

unit DeepBase.HB.Drawer.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  DeepBase.HB.Core;

type
  EHbDrawerException = class(Exception);

  THbDrawerEdge = (
    deRight,
    deLeft,
    deBottom
  );

  THbDrawerState = (
    dsClosed,
    dsOpening,
    dsOpen,
    dsClosing
  );

  THbDrawerBeforeCloseEvent = procedure(Sender: TObject; var ACanClose: Boolean) of object;

  THbDrawerLayoutMath = record
  public const
    DEFAULT_SIZE_DIP = 460.0;
    DEFAULT_MAX_VIEWPORT_RATIO = 0.92;
    DEFAULT_ANIM_DURATION_MS = 150;
  public
    class function EaseOutCubic(AT: Single): Single; static;
    class function ScaleDipToPx(ADip: Single; ADPI: Integer): Integer; static;
    class function ComputeClampedSizePx(ASizeDip: Single; AEdge: THbDrawerEdge;
      const AHostClientRect: TRect; ADPI: Integer;
      AMaxViewportRatio: Single = DEFAULT_MAX_VIEWPORT_RATIO): Integer; static;
    class function ComputeDrawerRect(AEdge: THbDrawerEdge; ASizeDip: Single;
      const AHostClientRect: TRect; ADPI: Integer; AProgress: Single = 1.0;
      AMaxViewportRatio: Single = DEFAULT_MAX_VIEWPORT_RATIO): TRect; static;
  end;

implementation

{ THbDrawerLayoutMath }

class function THbDrawerLayoutMath.EaseOutCubic(AT: Single): Single;
var
  T, Inv: Single;
begin
  T := EnsureRange(AT, 0.0, 1.0);
  Inv := 1.0 - T;
  Result := 1.0 - (Inv * Inv * Inv);
end;

class function THbDrawerLayoutMath.ScaleDipToPx(ADip: Single; ADPI: Integer): Integer;
begin
  Result := Round(ADip * Max(96, ADPI) / 96.0);
end;

class function THbDrawerLayoutMath.ComputeClampedSizePx(ASizeDip: Single;
  AEdge: THbDrawerEdge; const AHostClientRect: TRect; ADPI: Integer;
  AMaxViewportRatio: Single): Integer;
var
  LViewportSpan, LMaxAllowed, LMinAllowed, LDesired: Integer;
  LRatio: Single;
begin
  if AEdge = deBottom then
    LViewportSpan := Max(0, AHostClientRect.Height)
  else
    LViewportSpan := Max(0, AHostClientRect.Width);

  if LViewportSpan <= 0 then
    Exit(Max(120, ScaleDipToPx(Max(120.0, ASizeDip), ADPI)));

  LRatio := EnsureRange(AMaxViewportRatio, 0.2, DEFAULT_MAX_VIEWPORT_RATIO);
  LMaxAllowed := Max(1, Floor(LViewportSpan * LRatio));
  LMinAllowed := Min(LMaxAllowed, ScaleDipToPx(120.0, ADPI));
  LDesired := ScaleDipToPx(Max(120.0, ASizeDip), ADPI);
  Result := EnsureRange(LDesired, LMinAllowed, LMaxAllowed);
end;

class function THbDrawerLayoutMath.ComputeDrawerRect(AEdge: THbDrawerEdge;
  ASizeDip: Single; const AHostClientRect: TRect; ADPI: Integer;
  AProgress, AMaxViewportRatio: Single): TRect;
var
  LSizePx, LOffset: Integer;
  LEased: Single;
begin
  LSizePx := ComputeClampedSizePx(ASizeDip, AEdge, AHostClientRect, ADPI, AMaxViewportRatio);
  LEased := EaseOutCubic(AProgress);
  LOffset := Round((1.0 - LEased) * LSizePx);

  case AEdge of
    deRight:
      Result := Rect(
        AHostClientRect.Right - LSizePx + LOffset,
        AHostClientRect.Top,
        AHostClientRect.Right + LOffset,
        AHostClientRect.Bottom);
    deLeft:
      Result := Rect(
        AHostClientRect.Left - LOffset,
        AHostClientRect.Top,
        AHostClientRect.Left + LSizePx - LOffset,
        AHostClientRect.Bottom);
    deBottom:
      Result := Rect(
        AHostClientRect.Left,
        AHostClientRect.Bottom - LSizePx + LOffset,
        AHostClientRect.Right,
        AHostClientRect.Bottom + LOffset);
  end;
end;

end.

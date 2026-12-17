{ ============================================================================
  DeepBase.HB.Breadcrumb.Types - Vector Breadcrumb Pure Layout & Overflow Model

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure RTL model for WP3 THbBreadcrumbBar:
               - THbBreadcrumbSegment data model
               - Middle-segment ellipsis collapse preserving first + last 2 segments
  ============================================================================ }

unit DeepBase.HB.Breadcrumb.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.Generics.Collections,
  DeepBase.HB.Core;

type
  EHbBreadcrumbException = class(Exception);

  THbBreadcrumbSegment = record
    Id: string;
    Caption: string;
    IconName: string;
    Tooltip: string;
    Enabled: Boolean;
    Tag: NativeInt;
    class function Create(const AId, ACaption: string;
      const AIconName: string = ''; const ATooltip: string = '';
      AEnabled: Boolean = True; ATag: NativeInt = 0): THbBreadcrumbSegment; static;
  end;

  THbBreadcrumbDisplayEntry = record
    IsEllipsis: Boolean;
    SegmentIndex: Integer;
    Id: string;
    Caption: string;
    IconName: string;
    Enabled: Boolean;
    IsActive: Boolean;
    BoundsPx: TRect;
  end;

  THbBreadcrumbLayoutResult = record
    Entries: TArray<THbBreadcrumbDisplayEntry>;
    CollapsedIndices: TArray<Integer>;
    HasOverflow: Boolean;
  end;

  THbBreadcrumbLayoutMath = record
    class function ScaleDipToPx(ADip: Single; ADPI: Integer): Integer; static;
    class function ComputeLayout(const ASegments: TArray<THbBreadcrumbSegment>;
      const ASegmentWidthsPx: TArray<Integer>;
      AAvailWidthPx, AHeightPx, ADPI: Integer): THbBreadcrumbLayoutResult; static;
  end;

  THbBreadcrumbClickEvent = procedure(Sender: TObject; AIndex: Integer;
    const ASegment: THbBreadcrumbSegment) of object;

implementation

{ THbBreadcrumbSegment }

class function THbBreadcrumbSegment.Create(const AId, ACaption, AIconName, ATooltip: string;
  AEnabled: Boolean; ATag: NativeInt): THbBreadcrumbSegment;
begin
  Result.Id := Trim(AId);
  Result.Caption := ACaption;
  Result.IconName := AIconName;
  Result.Tooltip := ATooltip;
  Result.Enabled := AEnabled;
  Result.Tag := ATag;
end;

{ THbBreadcrumbLayoutMath }

class function THbBreadcrumbLayoutMath.ScaleDipToPx(ADip: Single; ADPI: Integer): Integer;
begin
  Result := Round(ADip * Max(96, ADPI) / 96.0);
end;

class function THbBreadcrumbLayoutMath.ComputeLayout(const ASegments: TArray<THbBreadcrumbSegment>;
  const ASegmentWidthsPx: TArray<Integer>;
  AAvailWidthPx, AHeightPx, ADPI: Integer): THbBreadcrumbLayoutResult;
var
  N, I, LPadX, LChevW, LEllipsisW, LTotalW, LCurX, LTop, LItemH: Integer;
  LWidths: TArray<Integer>;
  LEntries: TList<THbBreadcrumbDisplayEntry>;
  LCollapsed: TList<Integer>;

  procedure AddSegEntry(ASegIdx: Integer);
  var
    LE: THbBreadcrumbDisplayEntry;
  begin
    LE := Default(THbBreadcrumbDisplayEntry);
    LE.IsEllipsis := False;
    LE.SegmentIndex := ASegIdx;
    LE.Id := ASegments[ASegIdx].Id;
    LE.Caption := ASegments[ASegIdx].Caption;
    LE.IconName := ASegments[ASegIdx].IconName;
    LE.Enabled := ASegments[ASegIdx].Enabled;
    LE.IsActive := ASegIdx = N - 1;
    LE.BoundsPx := Rect(LCurX, LTop, LCurX + LWidths[ASegIdx], LTop + LItemH);
    LEntries.Add(LE);
    Inc(LCurX, LWidths[ASegIdx] + LChevW);
  end;

  procedure AddEllipsisEntry;
  var
    LE: THbBreadcrumbDisplayEntry;
  begin
    LE := Default(THbBreadcrumbDisplayEntry);
    LE.IsEllipsis := True;
    LE.SegmentIndex := -1;
    LE.Id := '__ellipsis__';
    LE.Caption := '...';
    LE.Enabled := True;
    LE.IsActive := False;
    LE.BoundsPx := Rect(LCurX, LTop, LCurX + LEllipsisW, LTop + LItemH);
    LEntries.Add(LE);
    Inc(LCurX, LEllipsisW + LChevW);
  end;

begin
  Result := Default(THbBreadcrumbLayoutResult);
  N := Length(ASegments);
  if N = 0 then Exit;

  LPadX := Max(4, ScaleDipToPx(6.0, ADPI));
  LChevW := Max(12, ScaleDipToPx(16.0, ADPI));
  LEllipsisW := Max(24, ScaleDipToPx(28.0, ADPI));
  LTop := Max(2, ScaleDipToPx(3.0, ADPI));
  LItemH := Max(18, AHeightPx - LTop * 2);

  SetLength(LWidths, N);
  LTotalW := LPadX * 2;
  for I := 0 to N - 1 do
  begin
    if (I < Length(ASegmentWidthsPx)) and (ASegmentWidthsPx[I] > 0) then
      LWidths[I] := ASegmentWidthsPx[I]
    else
      LWidths[I] := Max(32, ScaleDipToPx(Max(32.0, Length(ASegments[I].Caption) * 8.2 + 18.0), ADPI));
    Inc(LTotalW, LWidths[I]);
    if I < N - 1 then
      Inc(LTotalW, LChevW);
  end;

  LEntries := TList<THbBreadcrumbDisplayEntry>.Create;
  LCollapsed := TList<Integer>.Create;
  try
    LCurX := LPadX;
    if (LTotalW <= AAvailWidthPx) or (N <= 3) then
    begin
      Result.HasOverflow := False;
      for I := 0 to N - 1 do
        AddSegEntry(I);
    end
    else
    begin
      // Preserve first segment + ellipsis + last two segments; collapse [1 .. N-3]
      Result.HasOverflow := True;
      AddSegEntry(0);
      AddEllipsisEntry;
      for I := 1 to N - 3 do
        LCollapsed.Add(I);
      AddSegEntry(N - 2);
      AddSegEntry(N - 1);
    end;

    Result.Entries := LEntries.ToArray;
    Result.CollapsedIndices := LCollapsed.ToArray;
  finally
    LCollapsed.Free;
    LEntries.Free;
  end;
end;

end.

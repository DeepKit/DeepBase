{ ============================================================================
  DeepBase.HB.StatusStrip.Types - Three-Slot Status Strip Pure Layout Engine

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure RTL model for WP2 THbStatusStrip:
               - Left / Center / Right three-slot DIP layout math
               - Top control bar (38.0 DIP) & bottom status bar (26.0 DIP)
               - Priority-ordered narrow-window overflow folding
  ============================================================================ }

unit DeepBase.HB.StatusStrip.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  System.Generics.Defaults,
  DeepBase.HB.Core;

type
  EHbStatusStripException = class(Exception);

  THbStatusStripRole = (
    srTopControlBar,
    srBottomStatusBar
  );

  THbStatusStripSlot = (
    ssLeft,
    ssCenter,
    ssRight
  );

  THbStatusStripItemKind = (
    sikText,
    sikDotLabel,
    sikPillBadge,
    sikActionButton,
    sikHairlineDivider,
    sikCustomControl
  );

  THbStatusStripItem = record
    Id: string;
    Caption: string;
    Tooltip: string;
    Slot: THbStatusStripSlot;
    Kind: THbStatusStripItemKind;
    Tone: THbBadgeTone;
    Priority: Integer;
    MinWidthDip: Single;
    PreferredWidthDip: Single;
    Enabled: Boolean;
    Visible: Boolean;
    Pulsing: Boolean;
    RequiresBoundHandler: Boolean;
    Tag: NativeInt;
    class function Create(const AId, ACaption: string; ASlot: THbStatusStripSlot;
      AKind: THbStatusStripItemKind; APriority: Integer = 50;
      ATone: THbBadgeTone = btNeutral; APreferredWidthDip: Single = 0): THbStatusStripItem; static;
    class function CreateFeedbackAction(const AId, ACaption: string;
      ASlot: THbStatusStripSlot = ssRight; APriority: Integer = 80;
      ATone: THbBadgeTone = btNeutral; APreferredWidthDip: Single = 0): THbStatusStripItem; static;
  end;

  THbStatusStripPlacedItem = record
    ItemIndex: Integer;
    ItemId: string;
    Slot: THbStatusStripSlot;
    BoundsPx: TRect;
    Overflowed: Boolean;
  end;

  THbStatusStripLayoutResult = record
    Placed: TArray<THbStatusStripPlacedItem>;
    OverflowIds: TArray<string>;
    HasOverflowButton: Boolean;
    OverflowButtonRect: TRect;
  end;

  THbStatusStripLayout = record
    class function DefaultHeightDip(ARole: THbStatusStripRole): Single; static;
    class function ScaleDipToPx(ADip: Single; ADPI: Integer): Integer; static;
    class function ComputeLayout(const AItems: TArray<THbStatusStripItem>;
      const AMeasuredWidthsPx: TArray<Integer>;
      AStripWidthPx, AStripHeightPx, ADPI: Integer): THbStatusStripLayoutResult; static;
  end;

  THbStatusStripItemClickEvent = procedure(Sender: TObject; const AItemId: string) of object;

implementation

{ THbStatusStripItem }

class function THbStatusStripItem.Create(const AId, ACaption: string;
  ASlot: THbStatusStripSlot; AKind: THbStatusStripItemKind; APriority: Integer;
  ATone: THbBadgeTone; APreferredWidthDip: Single): THbStatusStripItem;
begin
  Result := Default(THbStatusStripItem);
  Result.Id := Trim(AId);
  Result.Caption := ACaption;
  Result.Slot := ASlot;
  Result.Kind := AKind;
  Result.Tone := ATone;
  Result.Priority := APriority;
  Result.PreferredWidthDip := APreferredWidthDip;
  Result.Enabled := True;
  Result.Visible := True;
  Result.RequiresBoundHandler := False;
end;

class function THbStatusStripItem.CreateFeedbackAction(const AId, ACaption: string;
  ASlot: THbStatusStripSlot; APriority: Integer; ATone: THbBadgeTone;
  APreferredWidthDip: Single): THbStatusStripItem;
begin
  Result := Create(AId, ACaption, ASlot, sikActionButton, APriority, ATone, APreferredWidthDip);
  Result.RequiresBoundHandler := True;
end;

{ THbStatusStripLayout }

class function THbStatusStripLayout.DefaultHeightDip(ARole: THbStatusStripRole): Single;
begin
  if ARole = srTopControlBar then
    Result := 38.0
  else
    Result := 26.0;
end;

class function THbStatusStripLayout.ScaleDipToPx(ADip: Single; ADPI: Integer): Integer;
begin
  Result := Round(ADip * Max(96, ADPI) / 96.0);
end;

class function THbStatusStripLayout.ComputeLayout(const AItems: TArray<THbStatusStripItem>;
  const AMeasuredWidthsPx: TArray<Integer>;
  AStripWidthPx, AStripHeightPx, ADPI: Integer): THbStatusStripLayoutResult;
var
  LPadX, LGap, LOverflowW, LAvailW: Integer;
  LOverflowed: TArray<Boolean>;
  LWidths: TArray<Integer>;
  I, N, LTotalW, LCenterW, LRightW: Integer;
  LCandidates: TList<Integer>;
  LOverflowList: TList<string>;
  LCurX, LCenterStart, LRightStart, LItemTop, LItemH: Integer;

  function CalcNeededWidth(AReserveOverflow: Boolean): Integer;
  var
    K, LSlotCounts: Integer;
    LHasL, LHasC, LHasR: Boolean;
  begin
    Result := LPadX * 2;
    if AReserveOverflow then Inc(Result, LOverflowW + LGap);
    LHasL := False; LHasC := False; LHasR := False;
    LSlotCounts := 0;
    for K := 0 to N - 1 do
    begin
      if (not AItems[K].Visible) or LOverflowed[K] then Continue;
      Inc(Result, LWidths[K] + LGap);
      case AItems[K].Slot of
        ssLeft: LHasL := True;
        ssCenter: LHasC := True;
        ssRight: LHasR := True;
      end;
    end;
    if LHasL then Inc(LSlotCounts);
    if LHasC then Inc(LSlotCounts);
    if LHasR then Inc(LSlotCounts);
    if LSlotCounts > 1 then
      Inc(Result, (LSlotCounts - 1) * LGap);
  end;

begin
  Result := Default(THbStatusStripLayoutResult);
  N := Length(AItems);
  if N = 0 then Exit;

  LPadX := Max(4, ScaleDipToPx(8.0, ADPI));
  LGap := Max(3, ScaleDipToPx(6.0, ADPI));
  LOverflowW := Max(22, ScaleDipToPx(28.0, ADPI));
  LAvailW := Max(0, AStripWidthPx);
  LItemTop := Max(2, ScaleDipToPx(3.0, ADPI));
  LItemH := Max(16, AStripHeightPx - LItemTop * 2);

  SetLength(LOverflowed, N);
  SetLength(LWidths, N);
  for I := 0 to N - 1 do
  begin
    LOverflowed[I] := False;
    if (I < Length(AMeasuredWidthsPx)) and (AMeasuredWidthsPx[I] > 0) then
      LWidths[I] := AMeasuredWidthsPx[I]
    else if AItems[I].Kind = sikHairlineDivider then
      LWidths[I] := Max(1, ScaleDipToPx(1.0, ADPI))
    else if AItems[I].PreferredWidthDip > 0 then
      LWidths[I] := Max(16, ScaleDipToPx(AItems[I].PreferredWidthDip, ADPI))
    else
      LWidths[I] := Max(24, ScaleDipToPx(Max(32.0, Length(AItems[I].Caption) * 8.0 + 20.0), ADPI));
  end;

  LOverflowList := TList<string>.Create;
  LCandidates := TList<Integer>.Create;
  try
    LTotalW := CalcNeededWidth(False);
    if LTotalW > LAvailW then
    begin
      Result.HasOverflowButton := True;
      for I := 0 to N - 1 do
        if AItems[I].Visible and (AItems[I].Kind <> sikHairlineDivider) then
          LCandidates.Add(I);
      // Lowest Priority collapses first; preserve higher-priority alerts & primary CTA.
      LCandidates.Sort(TComparer<Integer>.Construct(
        function(const A, B: Integer): Integer
        begin
          Result := AItems[A].Priority - AItems[B].Priority;
          if Result = 0 then
            Result := B - A;
        end));

      for I := 0 to LCandidates.Count - 1 do
      begin
        if CalcNeededWidth(True) <= LAvailW then
          Break;
        LOverflowed[LCandidates[I]] := True;
        LOverflowList.Add(AItems[LCandidates[I]].Id);
      end;
    end;

    if Result.HasOverflowButton then
      Result.OverflowButtonRect := Rect(
        Max(LPadX, LAvailW - LPadX - LOverflowW), LItemTop,
        Max(LPadX + LOverflowW, LAvailW - LPadX), LItemTop + LItemH);

    LCenterW := 0; LRightW := 0;
    for I := 0 to N - 1 do
    begin
      if (not AItems[I].Visible) or LOverflowed[I] then Continue;
      case AItems[I].Slot of
        ssCenter: Inc(LCenterW, LWidths[I] + LGap);
        ssRight: Inc(LRightW, LWidths[I] + LGap);
      end;
    end;
    if LRightW > 0 then Dec(LRightW, LGap);
    if LCenterW > 0 then Dec(LCenterW, LGap);

    SetLength(Result.Placed, N);
    // Place Left slot
    LCurX := LPadX;
    for I := 0 to N - 1 do
    begin
      Result.Placed[I].ItemIndex := I;
      Result.Placed[I].ItemId := AItems[I].Id;
      Result.Placed[I].Slot := AItems[I].Slot;
      Result.Placed[I].Overflowed := (not AItems[I].Visible) or LOverflowed[I];
      Result.Placed[I].BoundsPx := TRect.Empty;
      if (not Result.Placed[I].Overflowed) and (AItems[I].Slot = ssLeft) then
      begin
        Result.Placed[I].BoundsPx := Rect(LCurX, LItemTop, LCurX + LWidths[I], LItemTop + LItemH);
        Inc(LCurX, LWidths[I] + LGap);
      end;
    end;

    // Place Right slot (before overflow button if present)
    if Result.HasOverflowButton then
      LRightStart := Result.OverflowButtonRect.Left - LGap - LRightW
    else
      LRightStart := LAvailW - LPadX - LRightW;
    if LRightStart < LCurX then
      LRightStart := LCurX;
    var RCurX := LRightStart;
    for I := 0 to N - 1 do
      if (not Result.Placed[I].Overflowed) and (AItems[I].Slot = ssRight) then
      begin
        Result.Placed[I].BoundsPx := Rect(RCurX, LItemTop, RCurX + LWidths[I], LItemTop + LItemH);
        Inc(RCurX, LWidths[I] + LGap);
      end;

    // Place Center slot centered between Left and Right without overlapping
    LCenterStart := Max(LCurX, (LAvailW - LCenterW) div 2);
    if (LRightW > 0) and (LCenterStart + LCenterW > LRightStart - LGap) then
      LCenterStart := Max(LCurX, LRightStart - LGap - LCenterW);
    var CCurX := LCenterStart;
    for I := 0 to N - 1 do
      if (not Result.Placed[I].Overflowed) and (AItems[I].Slot = ssCenter) then
      begin
        Result.Placed[I].BoundsPx := Rect(CCurX, LItemTop, CCurX + LWidths[I], LItemTop + LItemH);
        Inc(CCurX, LWidths[I] + LGap);
      end;

    Result.OverflowIds := LOverflowList.ToArray;
  finally
    LCandidates.Free;
    LOverflowList.Free;
  end;
end;

end.

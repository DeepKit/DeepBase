unit DeepBase.HB.StyleResolver;

interface

uses
  System.UITypes,
  System.Math,
  DeepBase.HB.Core;

type
  THbStyleBtnKind = (hbkPrimary, hbkGhost, hbkSoft, hbkDanger, hbkRecommended);
  THbStyleControlState = (hbsNormal, hbsHover, hbsPressed, hbsDisabled);

  THbResolvedButtonStyle = record
    BgColor: TAlphaColor;
    TextColor: TAlphaColor;
    BorderColor: TAlphaColor;
    Elevation: Integer;
    IsBold: Boolean;
  end;

  THbResolvedBadgeStyle = record
    BgColor: TAlphaColor;
    TextColor: TAlphaColor;
    BorderColor: TAlphaColor;
  end;

  THbStyleResolver = class
  public
    class function ResolveButton(const ATokens: THbTokens; AKind: THbStyleBtnKind;
      AState: THbStyleControlState; AHoverProgress: Single;
      AParentBg: TAlphaColor): THbResolvedButtonStyle; static;
    class function ResolveBadge(const ATokens: THbTokens;
      ATone: THbBadgeTone): THbResolvedBadgeStyle; static;
  end;

implementation

{ THbStyleResolver }

class function THbStyleResolver.ResolveButton(const ATokens: THbTokens;
  AKind: THbStyleBtnKind; AState: THbStyleControlState; AHoverProgress: Single;
  AParentBg: TAlphaColor): THbResolvedButtonStyle;
var
  NormalBg, HoverBg, NormalText, HoverText, NormalBorder, HoverBorder: TAlphaColor;
  ClampedHover: Single;
begin
  NormalBg := ATokens.Primary;
  HoverBg := ATokens.PrimaryHover;
  NormalText := ATokens.OnPrimary;
  HoverText := ATokens.OnPrimary;
  NormalBorder := TAlphaColors.Null;
  HoverBorder := TAlphaColors.Null;

  case AKind of
    hbkGhost:
      begin
        NormalBg := TAlphaColors.Null;
        HoverBg := ATokens.Soft;
        NormalText := HbEnsureContrastColor(ATokens.Ink, AParentBg, ATokens.Ink, 4.5);
        HoverText := HbEnsureContrastColor(ATokens.Ink, HoverBg, ATokens.Ink, 4.5);
        NormalBorder := ATokens.Border;
        HoverBorder := BlendAlphaColor(ATokens.Border, ATokens.InkMuted, 0.35);
      end;
    hbkSoft:
      begin
        NormalBg := ATokens.Soft;
        HoverBg := BlendAlphaColor(ATokens.Soft, ATokens.Border, 0.40);
        NormalText := HbEnsureContrastColor(ATokens.Ink, NormalBg, ATokens.Ink, 4.5);
        HoverText := HbEnsureContrastColor(ATokens.Ink, HoverBg, ATokens.Ink, 4.5);
      end;
    hbkDanger:
      begin
        NormalBg := ATokens.Danger;
        HoverBg := BlendAlphaColor(ATokens.Danger, TAlphaColor($FF000000), 0.12);
        NormalText := ATokens.OnPrimary;
        HoverText := ATokens.OnPrimary;
      end;
    hbkRecommended:
      begin
        NormalBg := BlendAlphaColor(AParentBg, ATokens.Primary, 0.12);
        HoverBg := BlendAlphaColor(AParentBg, ATokens.Primary, 0.19);
        NormalText := HbEnsureContrastColor(ATokens.Primary, NormalBg, ATokens.Ink, 4.5);
        HoverText := HbEnsureContrastColor(ATokens.Primary, HoverBg, ATokens.Ink, 4.5);
        NormalBorder := BlendAlphaColor(NormalBg, ATokens.Primary, 0.32);
        HoverBorder := BlendAlphaColor(HoverBg, ATokens.Primary, 0.45);
      end;
  end;

  if AState = hbsDisabled then
  begin
    case AKind of
      hbkPrimary:
        begin
          Result.BgColor := BlendAlphaColor(AParentBg, ATokens.Primary, 0.40);
          Result.TextColor := BlendAlphaColor(Result.BgColor, ATokens.OnPrimary, 0.55);
          Result.BorderColor := TAlphaColors.Null;
        end;
      hbkDanger:
        begin
          Result.BgColor := BlendAlphaColor(AParentBg, ATokens.Danger, 0.40);
          Result.TextColor := BlendAlphaColor(Result.BgColor, ATokens.OnPrimary, 0.55);
          Result.BorderColor := TAlphaColors.Null;
        end;
      hbkSoft:
        begin
          Result.BgColor := BlendAlphaColor(AParentBg, ATokens.Soft, 0.50);
          Result.TextColor := ATokens.InkMuted;
          Result.BorderColor := TAlphaColors.Null;
        end;
      hbkGhost:
        begin
          Result.BgColor := TAlphaColors.Null;
          Result.TextColor := ATokens.InkMuted;
          Result.BorderColor := ATokens.Border;
        end;
    else
      begin
        Result.BgColor := ATokens.Soft;
        Result.TextColor := ATokens.InkMuted;
        Result.BorderColor := ATokens.Border;
      end;
    end;
  end
  else if AState = hbsPressed then
  begin
    Result.BgColor := NormalBg;
    Result.TextColor := NormalText;
    Result.BorderColor := NormalBorder;
    case AKind of
      hbkPrimary:
        Result.BgColor := ATokens.PrimaryPressed;
      hbkDanger:
        Result.BgColor := BlendAlphaColor(ATokens.Danger, TAlphaColor($FF000000), 0.30);
      hbkSoft:
        begin
          Result.BgColor := BlendAlphaColor(ATokens.Soft, ATokens.Border, 0.70);
          Result.TextColor := HbEnsureContrastColor(ATokens.Ink, Result.BgColor, ATokens.Ink, 4.5);
        end;
      hbkRecommended:
        begin
          Result.BgColor := BlendAlphaColor(AParentBg, ATokens.Primary, 0.26);
          Result.BorderColor := BlendAlphaColor(Result.BgColor, ATokens.Primary, 0.55);
          Result.TextColor := HbEnsureContrastColor(ATokens.Primary, Result.BgColor, ATokens.Ink, 4.5);
        end;
      hbkGhost:
        begin
          Result.BgColor := BlendAlphaColor(ATokens.Soft, ATokens.Border, 0.55);
          Result.BorderColor := BlendAlphaColor(ATokens.Border, ATokens.InkMuted, 0.45);
          Result.TextColor := HbEnsureContrastColor(ATokens.Ink, Result.BgColor, ATokens.Ink, 4.5);
        end;
    end;
  end
  else
  begin
    Result.BgColor := NormalBg;
    Result.TextColor := NormalText;
    Result.BorderColor := NormalBorder;
    ClampedHover := EnsureRange(AHoverProgress, 0.0, 1.0);
    if ClampedHover > 0.001 then
    begin
      if NormalBg = TAlphaColors.Null then
        Result.BgColor := BlendAlphaColor(AParentBg, HoverBg, ClampedHover)
      else
        Result.BgColor := BlendAlphaColor(NormalBg, HoverBg, ClampedHover);
      Result.TextColor := BlendAlphaColor(NormalText, HoverText, ClampedHover);
      if NormalBorder <> TAlphaColors.Null then
        Result.BorderColor := BlendAlphaColor(NormalBorder, HoverBorder, ClampedHover);
    end;
  end;

  if AState <> hbsDisabled then
  begin
    var EffBg: TAlphaColor;
    if Result.BgColor = TAlphaColors.Null then
      EffBg := AParentBg
    else
      EffBg := Result.BgColor;
    if AKind in [hbkPrimary, hbkDanger] then
      Result.TextColor := HbEnsureContrastColor(Result.TextColor, EffBg, ATokens.Ink, 3.0)
    else
      Result.TextColor := HbEnsureContrastColor(Result.TextColor, EffBg, ATokens.Ink, 4.5);
  end;

  if (AKind in [hbkPrimary, hbkDanger]) and (AState in [hbsNormal, hbsHover]) then
    Result.Elevation := 1
  else
    Result.Elevation := 0;

  Result.IsBold := AKind in [hbkPrimary, hbkDanger, hbkRecommended];
end;

class function THbStyleResolver.ResolveBadge(const ATokens: THbTokens;
  ATone: THbBadgeTone): THbResolvedBadgeStyle;
begin
  case ATone of
    btSuccess:
      begin
        Result.BgColor := ATokens.SuccessSoft;
        Result.TextColor := ATokens.Success;
        Result.BorderColor := ATokens.Success;
      end;
    btWarning, btUnresolved:
      begin
        Result.BgColor := ATokens.WarningSoft;
        Result.TextColor := ATokens.Warning;
        Result.BorderColor := ATokens.Warning;
      end;
    btDanger:
      begin
        Result.BgColor := ATokens.DangerSoft;
        Result.TextColor := ATokens.Danger;
        Result.BorderColor := ATokens.Danger;
      end;
    btNotice:
      begin
        Result.BgColor := ATokens.NoticeSoft;
        Result.TextColor := ATokens.Notice;
        Result.BorderColor := ATokens.Notice;
      end;
    btChange:
      begin
        Result.BgColor := ATokens.ChangeSoft;
        Result.TextColor := ATokens.Change;
        Result.BorderColor := ATokens.Change;
      end;
    btBrand:
      begin
        Result.BgColor := ATokens.Soft;
        Result.TextColor := HbEnsureContrastColor(ATokens.Primary, Result.BgColor, ATokens.Ink, 4.5);
        Result.BorderColor := ATokens.Primary;
      end;
  else
    begin
      Result.BgColor := ATokens.SurfaceAlt;
      Result.TextColor := ATokens.InkMuted;
      Result.BorderColor := ATokens.Border;
    end;
  end;
  Result.TextColor := HbEnsureContrastColor(Result.TextColor, Result.BgColor, ATokens.Ink, 4.5);
end;

end.

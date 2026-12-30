{ ============================================================================
  DeepBase.FMX.HB.ShareCard - Offscreen Share & Proof Card Renderer for FMX
  
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform FMX)
  Description: Cross-platform FMX twin implementation of THbShareCardRenderer.
  ============================================================================ }

unit DeepBase.FMX.HB.ShareCard;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  FMX.Types,
  FMX.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.ShareCard.Types,
  DeepBase.Privacy.Sanitizer,
  DeepBase.FMX.HB.Theme;

type
  /// <summary>
  /// THbShareCardRenderer (FMX): Offscreen card renderer for FMX applications.
  /// </summary>
  THbShareCardRenderer = class
  public
    class function GetDimensions(AFormat: THbShareCardFormat; out AWidth, AHeight: Integer): Boolean;
    class function MaskSensitiveText(const AText: string): string;
    class function RenderToBitmap(const AData: THbShareCardData; AFormat: THbShareCardFormat): FMX.Graphics.TBitmap;
    class function SaveToFile(const AData: THbShareCardData; AFormat: THbShareCardFormat; const AFilePath: string): Boolean;
  end;

implementation

{ THbShareCardRenderer }

class function THbShareCardRenderer.GetDimensions(AFormat: THbShareCardFormat; out AWidth, AHeight: Integer): Boolean;
begin
  Result := True;
  case AFormat of
    scfLandscape16x9:
    begin
      AWidth := 1920;
      AHeight := 1080;
    end;
    scfSquare1x1:
    begin
      AWidth := 1080;
      AHeight := 1080;
    end;
    scfPortrait4x5:
    begin
      AWidth := 1080;
      AHeight := 1350;
    end;
  else
    AWidth := 1080;
    AHeight := 1080;
  end;
end;

class function THbShareCardRenderer.MaskSensitiveText(const AText: string): string;
begin
  Result := RedactAllVisibleText(AText);
end;

class function THbShareCardRenderer.RenderToBitmap(const AData: THbShareCardData; AFormat: THbShareCardFormat): FMX.Graphics.TBitmap;
var
  W, H, I: Integer;
  Bmp: FMX.Graphics.TBitmap;
  Tokens: THbTokens;
  TitleText, SubText, FootNote, CatText, BadgeText, MetricText: string;
  CurY: Single;
begin
  GetDimensions(AFormat, W, H);
  Tokens := THbTheme.Tokens;
  Bmp := FMX.Graphics.TBitmap.Create(W, H);
  try
    if AData.EnableAutoMasking then
    begin
      TitleText := MaskSensitiveText(AData.Title);
      SubText := MaskSensitiveText(AData.Subtitle);
      CatText := MaskSensitiveText(AData.HeaderCategory);
      BadgeText := MaskSensitiveText(AData.BadgeText);
      if AData.FooterNote <> '' then
        FootNote := MaskSensitiveText(AData.FooterNote)
      else
        FootNote := '通过本地门禁检查 ≠ 事实绝对正确 · 仅供专业审阅参考';
    end
    else
    begin
      TitleText := AData.Title;
      SubText := AData.Subtitle;
      CatText := AData.HeaderCategory;
      BadgeText := AData.BadgeText;
      if AData.FooterNote <> '' then
        FootNote := AData.FooterNote
      else
        FootNote := '通过本地门禁检查 ≠ 事实绝对正确 · 仅供专业审阅参考';
    end;

    if Bmp.Canvas.BeginScene then
    try
      // Clear Entire Background
      Bmp.Canvas.Clear(Tokens.Surface);

      // Background Outer (matches VCL 16px rounded surface with no border stroke)
      Bmp.Canvas.Fill.Color := Tokens.Surface;
      Bmp.Canvas.Fill.Kind := TBrushKind.Solid;
      Bmp.Canvas.FillRect(RectF(16, 16, W - 16, H - 16), 16, 16, AllCorners, 1.0);

      // Inner Card Container (matches VCL 12px rounded surface with 2px border)
      Bmp.Canvas.Fill.Color := Tokens.SurfaceAlt;
      Bmp.Canvas.FillRect(RectF(48, 48, W - 48, H - 48), 12, 12, AllCorners, 1.0);
      Bmp.Canvas.Stroke.Color := Tokens.Border;
      Bmp.Canvas.Stroke.Thickness := 2;
      Bmp.Canvas.DrawRect(RectF(48, 48, W - 48, H - 48), 12, 12, AllCorners, 1.0);

      Bmp.Canvas.Font.Family := Tokens.FontFamily;

      // Header Category Pill
      if CatText <> '' then
      begin
        Bmp.Canvas.Font.Size := 16;
        Bmp.Canvas.Font.Style := [TFontStyle.fsBold];
        Bmp.Canvas.Fill.Color := Tokens.Primary;
        Bmp.Canvas.FillText(RectF(80, 80, W - 80, 110), '❖ ' + CatText, False, 1.0, [], TTextAlign.Leading);
      end;

      // Title
      Bmp.Canvas.Font.Size := 28;
      Bmp.Canvas.Font.Style := [TFontStyle.fsBold];
      Bmp.Canvas.Fill.Color := Tokens.Ink;
      Bmp.Canvas.FillText(RectF(80, 130, W - 80, 180), TitleText, False, 1.0, [], TTextAlign.Leading);

      // Subtitle
      if SubText <> '' then
      begin
        Bmp.Canvas.Font.Size := 18;
        Bmp.Canvas.Font.Style := [];
        Bmp.Canvas.Fill.Color := Tokens.InkMuted;
        Bmp.Canvas.FillText(RectF(80, 185, W - 80, 225), SubText, False, 1.0, [], TTextAlign.Leading);
      end;

      // Metrics Rows
      CurY := 260;
      Bmp.Canvas.Font.Size := 16;
      Bmp.Canvas.Font.Style := [];
      Bmp.Canvas.Fill.Color := Tokens.Ink;
      for I := 0 to High(AData.MetricRows) do
      begin
        if CurY > H - 200 then
          Break;
        Bmp.Canvas.Stroke.Color := Tokens.Border;
        Bmp.Canvas.Stroke.Thickness := 1;
        Bmp.Canvas.DrawLine(PointF(80, CurY - 10), PointF(W - 80, CurY - 10), 1.0);
        if AData.EnableAutoMasking then
          MetricText := MaskSensitiveText(AData.MetricRows[I])
        else
          MetricText := AData.MetricRows[I];
        Bmp.Canvas.FillText(RectF(80, CurY, W - 80, CurY + 36), '• ' + MetricText, False, 1.0, [], TTextAlign.Leading);
        CurY := CurY + 50;
      end;

      // Watermark / Badge
      if (BadgeText <> '') or AData.WatermarkLocked then
      begin
        Bmp.Canvas.Font.Size := 20;
        Bmp.Canvas.Font.Style := [TFontStyle.fsBold];
        Bmp.Canvas.Fill.Color := Tokens.Primary;
        if BadgeText <> '' then
          Bmp.Canvas.FillText(RectF(W - 360, 80, W - 80, 120), '🛡 ' + BadgeText, False, 1.0, [], TTextAlign.Trailing)
        else
          Bmp.Canvas.FillText(RectF(W - 360, 80, W - 80, 120), '🛡 认知审计合格证', False, 1.0, [], TTextAlign.Trailing);
      end;

      // Optional deterministic QR placeholder matrix slot
      if Trim(AData.QRSlot) <> '' then
      begin
        Bmp.Canvas.Fill.Kind := TBrushKind.Solid;
        Bmp.Canvas.Fill.Color := TAlphaColors.White;
        Bmp.Canvas.FillRect(RectF(W - 220, H - 220, W - 76, H - 76), 0, 0, [], 1.0);
        Bmp.Canvas.Stroke.Color := Tokens.Border;
        Bmp.Canvas.Stroke.Thickness := 1;
        Bmp.Canvas.DrawRect(RectF(W - 220, H - 220, W - 76, H - 76), 0, 0, [], 1.0);
        Bmp.Canvas.Fill.Color := Tokens.Ink;
        for I := 0 to 48 do
          if (Ord(AData.QRSlot[(I mod Length(AData.QRSlot)) + 1]) + I) mod 2 = 0 then
            Bmp.Canvas.FillRect(
              RectF(W - 208 + (I mod 7) * 16, H - 208 + (I div 7) * 16,
                W - 194 + (I mod 7) * 16, H - 194 + (I div 7) * 16),
              0, 0, [], 1.0);
      end;

      // Footer
      Bmp.Canvas.Font.Size := 14;
      Bmp.Canvas.Fill.Color := Tokens.Warning;
      Bmp.Canvas.FillText(RectF(80, H - 120, W - 80, H - 90), '⚠ ' + FootNote, False, 1.0, [], TTextAlign.Leading);

      // Timestamp
      Bmp.Canvas.Font.Size := 12;
      Bmp.Canvas.Fill.Color := Tokens.InkMuted;
      if AData.TimestampStr <> '' then
        Bmp.Canvas.FillText(RectF(80, H - 85, W - 80, H - 60), '生成快照时间: ' + AData.TimestampStr, False, 1.0, [], TTextAlign.Leading)
      else
        Bmp.Canvas.FillText(RectF(80, H - 85, W - 80, H - 60), '生成快照时间: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now), False, 1.0, [], TTextAlign.Leading);
    finally
      Bmp.Canvas.EndScene;
    end;
    Result := Bmp;
  except
    Bmp.Free;
    raise;
  end;
end;

class function THbShareCardRenderer.SaveToFile(const AData: THbShareCardData; AFormat: THbShareCardFormat;
  const AFilePath: string): Boolean;
var
  Bmp: FMX.Graphics.TBitmap;
begin
  Bmp := RenderToBitmap(AData, AFormat);
  try
    Bmp.SaveToFile(AFilePath);
    Result := True;
  finally
    Bmp.Free;
  end;
end;

end.

{ ============================================================================
  DeepBase.VCL.HB.ShareCard - Offscreen Vector Share & Proof Card Renderer
  
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Offscreen GDI+ renderer for shareable audit receipts & proof cards:
               - Formats: 16:9 (1920x1080), 1:1 (1080x1080), 4:5 (1080x1350)
               - Multi-line metrics (MetricRows) with key-value alignment
               - Mandatory legal disclaimer (FooterNote)
               - Immutable watermark locking (WatermarkLocked)
               - Automatic privacy masking for PII / sensitive data
               - Direct export to TBitmap, PNG file, and Windows Clipboard
  ============================================================================ }

unit DeepBase.VCL.HB.ShareCard;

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
  Vcl.Graphics,
  Vcl.Clipbrd,
  Vcl.Imaging.pngimage,
  DeepBase.HB.Core,
  DeepBase.HB.ShareCard.Types,
  DeepBase.Privacy.Sanitizer,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls;

type
  /// <summary>
  /// THbShareCardRenderer: Utility class for offscreen share card vector rendering.
  /// </summary>
  THbShareCardRenderer = class
  public
    class function GetDimensions(AFormat: THbShareCardFormat; out AWidth, AHeight: Integer): Boolean;
    class function MaskSensitiveText(const AText: string): string;
    class function RenderToBitmap(const AData: THbShareCardData; AFormat: THbShareCardFormat): TBitmap;
    class function SaveToFile(const AData: THbShareCardData; AFormat: THbShareCardFormat; const AFilePath: string): Boolean;
    class function CopyToClipboard(const AData: THbShareCardData; AFormat: THbShareCardFormat): Boolean;
  end;

implementation

{$WARN IMPLICIT_STRING_CAST OFF}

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
  // Standard Component 3: Delegate to linear-time NFKC-aware DeepBase.Privacy.Sanitizer
  // covering +86/fullwidth phones, 18/15-digit IDs, emails, Win/POSIX paths, secrets & high-entropy tokens.
  Result := RedactAllVisibleText(AText);
end;

class function THbShareCardRenderer.RenderToBitmap(const AData: THbShareCardData; AFormat: THbShareCardFormat): TBitmap;
var
  W, H, I, CurY: Integer;
  Bmp: TBitmap;
  Tokens: THbTokens;
  Graphics: TGPGraphics;
  IsDark: Boolean;
  TitleText, SubText, FootNote, CatText, BadgeText, MetricText: string;
begin
  GetDimensions(AFormat, W, H);
  Tokens := THbTheme.Tokens;

  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(W, H);
    Bmp.PixelFormat := pf32bit;

    // Sanitize ALL visible fields when auto-masking is requested.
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

    // Fill Background
    Bmp.Canvas.Brush.Color := AlphaColorToColor(Tokens.Surface);
    Bmp.Canvas.FillRect(Rect(0, 0, W, H));

    // Pass 1: GDI+ rounded surfaces. No VCL text while TGPGraphics is alive.
    Graphics := TGPGraphics.Create(Bmp.Canvas.Handle);
    try
      Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
      Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);
      IsDark := RelativeLuminance(Tokens.Surface) < 0.2;

      HbDrawWebRoundedSurface(
        Graphics,
        MakeRect(16.0, 16.0, Single(W - 32), Single(H - 32)),
        16.0,
        Tokens.Surface,
        Tokens.Border,
        0,
        IsDark);
      HbDrawWebRoundedSurface(
        Graphics,
        MakeRect(48.0, 48.0, Single(W - 96), Single(H - 96)),
        12.0,
        Tokens.SurfaceAlt,
        Tokens.Border,
        2,
        IsDark);
    finally
      Graphics.Free;
    end;

    // Pass 2: VCL text and lines.
    Bmp.Canvas.Brush.Style := bsClear;
    SetBkMode(Bmp.Canvas.Handle, TRANSPARENT);

    // Inner card container was drawn in the GDI+ pass above.

    // Header Category Pill
    if CatText <> '' then
    begin
      Bmp.Canvas.Font.Name := Tokens.FontFamily;
      Bmp.Canvas.Font.Size := 16;
      Bmp.Canvas.Font.Style := [fsBold];
      Bmp.Canvas.Font.Color := AlphaColorToColor(Tokens.Primary);
      Bmp.Canvas.TextOut(80, 80, '❖ ' + CatText);
    end;

    // Title
    Bmp.Canvas.Font.Name := Tokens.FontFamily;
    Bmp.Canvas.Font.Size := 28;
    Bmp.Canvas.Font.Style := [fsBold];
    Bmp.Canvas.Font.Color := AlphaColorToColor(Tokens.Ink);
    Bmp.Canvas.TextOut(80, 130, TitleText);

    // Subtitle
    if SubText <> '' then
    begin
      Bmp.Canvas.Font.Name := Tokens.FontFamily;
      Bmp.Canvas.Font.Size := 18;
      Bmp.Canvas.Font.Style := [];
      Bmp.Canvas.Font.Color := AlphaColorToColor(Tokens.InkMuted);
      Bmp.Canvas.TextOut(80, 185, SubText);
    end;

    // Metrics Rows
    CurY := 260;
    Bmp.Canvas.Font.Name := Tokens.FontFamily;
    Bmp.Canvas.Font.Size := 16;
    Bmp.Canvas.Font.Style := [];
    Bmp.Canvas.Font.Color := AlphaColorToColor(Tokens.Ink);

    for I := 0 to High(AData.MetricRows) do
    begin
      if CurY > H - 200 then
        Break;
      Bmp.Canvas.Pen.Color := AlphaColorToColor(Tokens.Border);
      Bmp.Canvas.Pen.Width := 1;
      Bmp.Canvas.MoveTo(80, CurY - 10);
      Bmp.Canvas.LineTo(W - 80, CurY - 10);

      if AData.EnableAutoMasking then
        MetricText := MaskSensitiveText(AData.MetricRows[I])
      else
        MetricText := AData.MetricRows[I];
      Bmp.Canvas.TextOut(80, CurY, '• ' + MetricText);
      Inc(CurY, 50);
    end;

    // Watermark / Badge
    if (BadgeText <> '') or AData.WatermarkLocked then
    begin
      Bmp.Canvas.Font.Name := Tokens.FontFamily;
      Bmp.Canvas.Font.Size := 20;
      Bmp.Canvas.Font.Style := [fsBold];
      Bmp.Canvas.Font.Color := AlphaColorToColor(Tokens.Primary);
      if BadgeText <> '' then
        Bmp.Canvas.TextOut(W - 320, 80, '🛡 ' + BadgeText)
      else
        Bmp.Canvas.TextOut(W - 320, 80, '🛡 认知审计合格证');
    end;

    // Optional deterministic QR placeholder matrix slot
    if Trim(AData.QRSlot) <> '' then
    begin
      Bmp.Canvas.Brush.Style := bsSolid;
      Bmp.Canvas.Brush.Color := clWhite;
      Bmp.Canvas.Pen.Color := AlphaColorToColor(Tokens.Border);
      Bmp.Canvas.Rectangle(W - 220, H - 220, W - 76, H - 76);
      Bmp.Canvas.Brush.Color := AlphaColorToColor(Tokens.Ink);
      for I := 0 to 48 do
        if (Ord(AData.QRSlot[(I mod Length(AData.QRSlot)) + 1]) + I) mod 2 = 0 then
          Bmp.Canvas.FillRect(Rect(W - 208 + (I mod 7) * 16, H - 208 + (I div 7) * 16,
            W - 194 + (I mod 7) * 16, H - 194 + (I div 7) * 16));
      Bmp.Canvas.Brush.Style := bsClear;
    end;

    // Footer Disclaimer Note
    Bmp.Canvas.Font.Name := Tokens.FontFamily;
    Bmp.Canvas.Font.Size := 14;
    Bmp.Canvas.Font.Style := [];
    Bmp.Canvas.Font.Color := AlphaColorToColor(Tokens.Warning);
    Bmp.Canvas.TextOut(80, H - 120, '⚠ ' + FootNote);

    // Timestamp
    Bmp.Canvas.Font.Name := Tokens.FontFamily;
    Bmp.Canvas.Font.Size := 12;
    Bmp.Canvas.Font.Color := AlphaColorToColor(Tokens.InkMuted);
    if AData.TimestampStr <> '' then
      Bmp.Canvas.TextOut(80, H - 85, '生成快照时间: ' + AData.TimestampStr)
    else
      Bmp.Canvas.TextOut(80, H - 85, '生成快照时间: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));

    Result := Bmp;
  except
    Bmp.Free;
    raise;
  end;
end;

class function THbShareCardRenderer.SaveToFile(const AData: THbShareCardData; AFormat: THbShareCardFormat;
  const AFilePath: string): Boolean;
var
  Bmp: TBitmap;
  Png: TPngImage;
begin
  Bmp := RenderToBitmap(AData, AFormat);
  try
    if SameText(ExtractFileExt(AFilePath), '.png') or (ExtractFileExt(AFilePath) = '') then
    begin
      Png := TPngImage.Create;
      try
        Png.Assign(Bmp);
        Png.SaveToFile(AFilePath);
        Result := True;
      finally
        Png.Free;
      end;
    end
    else
    begin
      Bmp.SaveToFile(AFilePath);
      Result := True;
    end;
  finally
    Bmp.Free;
  end;
end;

class function THbShareCardRenderer.CopyToClipboard(const AData: THbShareCardData; AFormat: THbShareCardFormat): Boolean;
var
  Bmp: TBitmap;
begin
  Bmp := RenderToBitmap(AData, AFormat);
  try
    Clipboard.Assign(Bmp);
    Result := True;
  finally
    Bmp.Free;
  end;
end;

end.

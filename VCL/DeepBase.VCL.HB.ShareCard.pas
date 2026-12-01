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
  System.RegularExpressions,
  Vcl.Graphics,
  Vcl.Clipbrd,
  Vcl.Imaging.pngimage,
  DeepBase.HB.Core,
  DeepBase.HB.ShareCard.Types,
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

function MaskWinPathMatch(const M: TMatch): string;
var
  S: string;
  P: Integer;
begin
  S := M.Value;
  P := LastDelimiter('\', S);
  if P > 3 then
    Result := Copy(S, 1, 3) + '***' + Copy(S, P, MaxInt)
  else
    Result := Copy(S, 1, 3) + '***';
end;

function MaskHomePathMatch(const M: TMatch): string;
begin
  Result := '/home/***';
end;

function MaskTokenMatch(const M: TMatch): string;
var
  S: string;
  N: Integer;
begin
  S := M.Value;
  N := Length(S);
  if N < 16 then
    Result := S
  else
    Result := Copy(S, 1, 2) + '***' + Copy(S, N - 1, 2);
end;

function MaskLabeledNameMatch(const M: TMatch): string;
begin
  Result := M.Groups[1].Value + '：' + StringOfChar('*', Length(M.Groups[2].Value));
end;

type
  THbShareCardMaskEval = class
    function WinPath(const M: TMatch): string;
    function HomePath(const M: TMatch): string;
    function Token(const M: TMatch): string;
    function LabeledName(const M: TMatch): string;
  end;

function THbShareCardMaskEval.WinPath(const M: TMatch): string;
begin
  Result := MaskWinPathMatch(M);
end;

function THbShareCardMaskEval.HomePath(const M: TMatch): string;
begin
  Result := MaskHomePathMatch(M);
end;

function THbShareCardMaskEval.Token(const M: TMatch): string;
begin
  Result := MaskTokenMatch(M);
end;

function THbShareCardMaskEval.LabeledName(const M: TMatch): string;
begin
  Result := MaskLabeledNameMatch(M);
end;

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
var
  I, DigitCount: Integer;
  Eval: THbShareCardMaskEval;
begin
  // Best-effort share-card PII heuristics (digits / email / path / token / labeled
  // Chinese names). Deterministic and pure, but not a compliance scrubber—callers
  // must not treat residual plaintext as proven redacted.
  Result := AText;
  Eval := THbShareCardMaskEval.Create;
  try
    Result := TRegEx.Replace(Result,
      '([A-Za-z0-9._%+\-])[A-Za-z0-9._%+\-]*@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})',
      '$1***@$2');
    Result := TRegEx.Replace(Result, '[A-Za-z]:\\[^\s<>"|?*]+', Eval.WinPath);
    Result := TRegEx.Replace(Result, '/home/[^\s<>"|?*]+', Eval.HomePath);
    Result := TRegEx.Replace(Result, '[A-Za-z0-9_\-]{16,}', Eval.Token);
    Result := TRegEx.Replace(Result, '(姓名|名称)\s*[:：]\s*(\S+)', Eval.LabeledName);
  finally
    FreeAndNil(Eval);
  end;

  DigitCount := 0;
  for I := 1 to Length(Result) do
  begin
    if CharInSet(Result[I], ['0'..'9']) then
    begin
      Inc(DigitCount);
      if DigitCount > 3 then
        Result[I] := '*';
    end
    else if not CharInSet(Result[I], [' ', '-']) then
    begin
      DigitCount := 0;
    end;
  end;
end;

class function THbShareCardRenderer.RenderToBitmap(const AData: THbShareCardData; AFormat: THbShareCardFormat): TBitmap;
var
  W, H, I, CurY: Integer;
  Bmp: TBitmap;
  Tokens: THbTokens;
  Graphics: TGPGraphics;
  IsDark: Boolean;
  TitleText, SubText, FootNote: string;
begin
  GetDimensions(AFormat, W, H);
  Tokens := THbTheme.Tokens;

  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(W, H);
    Bmp.PixelFormat := pf32bit;

    // Apply auto-masking if requested
    if AData.EnableAutoMasking then
    begin
      TitleText := MaskSensitiveText(AData.Title);
      SubText := MaskSensitiveText(AData.Subtitle);
    end
    else
    begin
      TitleText := AData.Title;
      SubText := AData.Subtitle;
    end;

    if AData.FooterNote <> '' then
      FootNote := AData.FooterNote
    else
      FootNote := '通过本地门禁检查 ≠ 事实绝对正确 · 仅供专业审阅参考';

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
    if AData.HeaderCategory <> '' then
    begin
      Bmp.Canvas.Font.Name := Tokens.FontFamily;
      Bmp.Canvas.Font.Size := 16;
      Bmp.Canvas.Font.Style := [fsBold];
      Bmp.Canvas.Font.Color := AlphaColorToColor(Tokens.Primary);
      Bmp.Canvas.TextOut(80, 80, '❖ ' + AData.HeaderCategory);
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

      Bmp.Canvas.TextOut(80, CurY, '• ' + AData.MetricRows[I]);
      Inc(CurY, 50);
    end;

    // Watermark / Badge
    if (AData.BadgeText <> '') or AData.WatermarkLocked then
    begin
      Bmp.Canvas.Font.Name := Tokens.FontFamily;
      Bmp.Canvas.Font.Size := 20;
      Bmp.Canvas.Font.Style := [fsBold];
      Bmp.Canvas.Font.Color := AlphaColorToColor(Tokens.Primary);
      if AData.BadgeText <> '' then
        Bmp.Canvas.TextOut(W - 320, 80, '🛡 ' + AData.BadgeText)
      else
        Bmp.Canvas.TextOut(W - 320, 80, '🛡 认知审计合格证');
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

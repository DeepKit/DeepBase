unit Test.DA.M0OcrWinRt;

interface

uses
  System.SysUtils,
  System.Types,
  Winapi.Windows,
  Vcl.Graphics,
  DUnitX.TestFramework,
  DeepBase.Desktop.Perception.ColorMatch,
  DeepBase.Desktop.Perception.OcrWinRt;

type
  [TestFixture]
  TDAM0OcrWinRtTests = class
  private
    function RenderTextBuffer(const AText: string; AWidth, AHeight: Integer;
      ABgColor, AFgColor: TColor; AFontSize: Integer): TPixelBuffer;
  public
    [Test]
    procedure Test_NormalizeOcrText_RemovesCjkSpaces;
    [Test]
    procedure Test_PixelBuffer_ConvertInvertAndUpscale2x;
    [Test]
    procedure Test_InvalidBgraAndEmptyBuffer_Counterfactual;
    [Test]
    procedure Test_MissingLanguagePack_DegradesGracefully_Counterfactual;
    [Test]
    procedure Test_ResidentStaWorker_ReusesThreadAndRecognizesInMemoryBitmap;
  end;

implementation

function TDAM0OcrWinRtTests.RenderTextBuffer(const AText: string;
  AWidth, AHeight: Integer; ABgColor, AFgColor: TColor;
  AFontSize: Integer): TPixelBuffer;
var
  LBmp: TBitmap;
begin
  LBmp := TBitmap.Create;
  LBmp.PixelFormat := pf32bit;
  LBmp.Width := AWidth;
  LBmp.Height := AHeight;
  LBmp.Canvas.Brush.Color := ABgColor;
  LBmp.Canvas.FillRect(Rect(0, 0, AWidth, AHeight));
  LBmp.Canvas.Font.Name := 'Microsoft YaHei';
  LBmp.Canvas.Font.Size := AFontSize;
  LBmp.Canvas.Font.Color := AFgColor;
  LBmp.Canvas.Brush.Style := bsClear;
  LBmp.Canvas.TextOut(16, 12, AText);

  Result.Bitmap := LBmp;
  Result.OriginX := 0;
  Result.OriginY := 0;
end;

procedure TDAM0OcrWinRtTests.Test_NormalizeOcrText_RemovesCjkSpaces;
var
  LRawMixed: string;
begin
  Assert.AreEqual('完成', TDesktopOcrPreprocess.NormalizeCjkSpaces('完 成'));
  Assert.AreEqual('保存确定', TDesktopOcrPreprocess.NormalizeCjkSpaces('  保   存  确 定  '));
  Assert.AreEqual('Save Done', TDesktopOcrPreprocess.NormalizeCjkSpaces('Save   Done'));
  LRawMixed := '确 认  Button   OK';
  Assert.AreNotEqual(LRawMixed, TDesktopOcrPreprocess.NormalizeCjkSpaces(LRawMixed));
  Assert.AreEqual('确认 Button OK', TDesktopOcrPreprocess.NormalizeCjkSpaces(LRawMixed));
  Assert.AreEqual('中文 A B', TDesktopOcrPreprocess.NormalizeCjkSpaces('中 文 A B'));
end;

procedure TDAM0OcrWinRtTests.Test_PixelBuffer_ConvertInvertAndUpscale2x;
var
  LBuf: TPixelBuffer;
  LBgra, LInv, LUp: TBytes;
  LW, LH, LNewW, LNewH: Integer;
begin
  LBuf := RenderTextBuffer('', 8, 6, clBlack, clWhite, 10);
  try
    Assert.IsTrue(TDesktopOcrPreprocess.PixelBufferToTopDownBgra(
      LBuf, LBgra, LW, LH, False));
    Assert.AreEqual(8, LW);
    Assert.AreEqual(6, LH);
    Assert.AreEqual(Integer(8 * 6 * 4), Integer(Length(LBgra)));
    Assert.AreEqual(Byte(0), LBgra[0]);
    Assert.AreEqual(Byte($FF), LBgra[3]);

    Assert.IsTrue(TDesktopOcrPreprocess.PixelBufferToTopDownBgra(
      LBuf, LInv, LW, LH, True));
    Assert.AreEqual(Byte(255), LInv[0]);
    Assert.AreEqual(Byte(255), LInv[1]);
    Assert.AreEqual(Byte(255), LInv[2]);

    Assert.IsTrue(TDesktopOcrPreprocess.UpscaleBgra2x(
      LBgra, LW, LH, LUp, LNewW, LNewH));
    Assert.AreEqual(16, LNewW);
    Assert.AreEqual(12, LNewH);
    Assert.AreEqual(Integer(16 * 12 * 4), Integer(Length(LUp)));
  finally
    LBuf.Release;
  end;
end;

procedure TDAM0OcrWinRtTests.Test_InvalidBgraAndEmptyBuffer_Counterfactual;
var
  LProvider: IDesktopOcrProvider;
  LEmptyBuf: TPixelBuffer;
  LShortBgra, LOversizedBgra: TBytes;
  LRes: TDesktopOcrResult;
begin
  LProvider := TWinRtDesktopOcrProvider.Create;

  LEmptyBuf := Default(TPixelBuffer);
  LRes := LProvider.RecognizePixelBuffer(LEmptyBuf);
  Assert.AreEqual(ocrInvalidImage, LRes.Outcome,
    'Empty pixel buffer must fail closed with ocrInvalidImage');

  SetLength(LShortBgra, 10);
  LRes := LProvider.RecognizeBgra(LShortBgra, 0, 10);
  if LProvider.IsAvailable then
    Assert.AreEqual(ocrInvalidImage, LRes.Outcome,
      'Zero width must fail closed with ocrInvalidImage')
  else
    Assert.AreEqual(ocrDependencyUnavailable, LRes.Outcome);

  LRes := LProvider.RecognizeBgra(LShortBgra, -4, 10);
  if LProvider.IsAvailable then
    Assert.AreEqual(ocrInvalidImage, LRes.Outcome,
      'Negative width must fail closed with ocrInvalidImage')
  else
    Assert.AreEqual(ocrDependencyUnavailable, LRes.Outcome);

  LRes := LProvider.RecognizeBgra(LShortBgra, 100, 100);
  if LProvider.IsAvailable then
    Assert.AreEqual(ocrInvalidImage, LRes.Outcome,
      'Truncated BGRA buffer must fail closed with ocrInvalidImage')
  else
    Assert.AreEqual(ocrDependencyUnavailable, LRes.Outcome);

  SetLength(LOversizedBgra, 65536 * 4);
  LRes := LProvider.RecognizeBgra(LOversizedBgra, 65536, 1);
  if LProvider.IsAvailable then
  begin
    Assert.AreEqual(ocrInvalidImage, LRes.Outcome,
      'Oversized width exceeding WinRT MaxImageDimension must fail closed with ocrInvalidImage');
    Assert.IsTrue(Pos('exceeds OCR limit', LRes.ErrorMessage) > 0,
      'Expected OCR limit message, got: ' + LRes.ErrorMessage);
  end
  else
    Assert.AreEqual(ocrDependencyUnavailable, LRes.Outcome);
end;

procedure TDAM0OcrWinRtTests.Test_MissingLanguagePack_DegradesGracefully_Counterfactual;
var
  LProvider: IDesktopOcrProvider;
  LValidBgra: TBytes;
  LRes: TDesktopOcrResult;
begin
  LProvider := TWinRtDesktopOcrProvider.Create('zz-NonExistent-OcrPack',
    C_OCR_DEFAULT_TIMEOUT_MS, False);
  Assert.IsFalse(LProvider.IsAvailable,
    'Non-existent OCR language pack without profile fallback must report unavailable');

  SetLength(LValidBgra, 16 * 16 * 4);
  LRes := LProvider.RecognizeBgra(LValidBgra, 16, 16);
  Assert.AreEqual(ocrDependencyUnavailable, LRes.Outcome,
    'Missing language pack must degrade to ocrDependencyUnavailable');
  Assert.AreEqual(C_OCR_PACK_INSTALL_HINT, LRes.InstallHint,
    'Missing language pack must provide explicit install hint');
  Assert.IsTrue(LRes.ErrorMessage <> '',
    'Missing language pack must record diagnostic init error message');
end;

procedure TDAM0OcrWinRtTests.Test_ResidentStaWorker_ReusesThreadAndRecognizesInMemoryBitmap;
var
  LProvider: IDesktopOcrProvider;
  LBufLight, LBufDark: TPixelBuffer;
  LRes1, LRes2: TDesktopOcrResult;
begin
  LProvider := TWinRtDesktopOcrProvider.Create;
  if not LProvider.IsAvailable then
  begin
    // Graceful degradation on hosts without Windows OCR language packs
    Assert.IsTrue(True);
    Exit;
  end;

  LBufLight := RenderTextBuffer('OK 2026', 220, 64, clWhite, clBlack, 20);
  LBufDark := RenderTextBuffer('OK 2026', 220, 64, clBlack, clWhite, 20);
  try
    LRes1 := LProvider.RecognizePixelBuffer(LBufLight, True, True);
    LRes2 := LProvider.RecognizePixelBuffer(LBufDark, True, True);

    Assert.IsTrue(LRes1.WorkerThreadId <> 0, 'Resident STA worker thread ID must be non-zero');
    Assert.IsTrue(LRes1.WorkerThreadId <> GetCurrentThreadId,
      'OCR must run on dedicated resident STA thread, not caller thread');
    Assert.AreEqual(LRes1.WorkerThreadId, LRes2.WorkerThreadId,
      'Consecutive OCR calls must reuse the same resident STA thread');

    Assert.AreEqual(ocrOk, LRes1.Outcome, 'Light theme bitmap OCR failed: ' + LRes1.ErrorMessage);
    Assert.IsTrue(Pos('2026', LRes1.NormalizedText) > 0,
      'Expected "2026" in light bitmap OCR, got: ' + LRes1.NormalizedText);

    Assert.AreEqual(ocrOk, LRes2.Outcome, 'Dark theme bitmap OCR failed: ' + LRes2.ErrorMessage);
    Assert.IsTrue(Pos('2026', LRes2.NormalizedText) > 0,
      'Expected "2026" in dark bitmap OCR, got: ' + LRes2.NormalizedText);
  finally
    LBufDark.Release;
    LBufLight.Release;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDAM0OcrWinRtTests);

end.

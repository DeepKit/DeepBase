{ ============================================================================
  DeepBase.Desktop.Perception.OcrWinRt
  ---------------------------------------------------------------------------
  Description : Resident single-STA offline OCR provider backed by
                Windows.Media.Ocr (WinRT). Keeps one dedicated STA thread and
                reuses the initialized IOcrEngine across calls so callers on
                MTA/worker threads never trigger RPC_E_CHANGED_MODE or pay
                per-call thread/engine creation overhead.
                Provides TPixelBuffer -> top-down BGRA8 conversion, optional
                RGB inversion retry for dark/light theme resilience, 2x
                bilinear upscaling for small (<24px) button ROIs, and CJK
                inter-character space normalization.
                Pure mechanism: zero business semantics.
  ========================================================================== }

unit DeepBase.Desktop.Perception.OcrWinRt;

{$POINTERMATH ON}

interface

uses
  Winapi.Windows,
  Winapi.ActiveX,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.SyncObjs,
  Vcl.Graphics,
  DeepBase.Desktop.Perception.ColorMatch;

const
  C_OCR_PREFERRED_LANGUAGE = 'zh-Hans-CN';
  C_OCR_DEFAULT_TIMEOUT_MS = 5000;
  C_OCR_SMALL_ROI_HEIGHT_PX = 24;
  C_OCR_PACK_INSTALL_HINT =
    'Windows OCR language pack unavailable. Install Optical Character Recognition optional feature.';

type
  TDesktopOcrOutcome = (
    ocrOk,
    ocrEmptyText,
    ocrDependencyUnavailable,
    ocrInvalidImage,
    ocrTimedOut,
    ocrFailed
  );

  TDesktopOcrLine = record
    Text: string;
    NormalizedText: string;
    Bounds: TRect;
  end;

  TDesktopOcrResult = record
    Outcome: TDesktopOcrOutcome;
    Text: string;
    NormalizedText: string;
    Lines: TArray<TDesktopOcrLine>;
    LanguageTag: string;
    WorkerThreadId: DWORD;
    UsedInvertedRetry: Boolean;
    UsedUpscale2x: Boolean;
    ErrorMessage: string;
    InstallHint: string;
  end;

  IDesktopOcrProvider = interface
    ['{C8A41F2B-6D39-4E51-9B72-4F8E2A1D3C05}']
    function GetName: string;
    function IsAvailable: Boolean;
    function RecognizeBgra(const ABgra: TBytes; AWidth, AHeight: Integer): TDesktopOcrResult;
    function RecognizePixelBuffer(const ABuf: TPixelBuffer;
      AAutoUpscale: Boolean = True;
      AInvertRetryOnEmpty: Boolean = True): TDesktopOcrResult;
  end;

  TDesktopOcrPreprocess = class
  public
    class function IsValidBgraBuffer(const ABgra: TBytes;
      AWidth, AHeight: Integer): Boolean; static;
    class function PixelBufferToTopDownBgra(const ABuf: TPixelBuffer;
      out ABgra: TBytes; out AWidth, AHeight: Integer;
      AInvertRgb: Boolean = False): Boolean; static;
    class function UpscaleBgra2x(const ASrc: TBytes; AWidth, AHeight: Integer;
      out ADst: TBytes; out ANewWidth, ANewHeight: Integer): Boolean; static;
    class function IsCjkChar(ACh: Char): Boolean; static;
    class function NormalizeCjkSpaces(const AText: string): string; static;
  end;

  TWinRtDesktopOcrProvider = class(TInterfacedObject, IDesktopOcrProvider)
  private
    FLanguageTag: string;
    FTimeoutMs: Cardinal;
    FAllowProfileFallback: Boolean;
    FCallLock: TCriticalSection;
    FWorker: TThread;
    procedure EnsureWorkerStarted;
    procedure StopWorker;
  public
    constructor Create(const ALanguageTag: string = C_OCR_PREFERRED_LANGUAGE;
      ATimeoutMs: Cardinal = C_OCR_DEFAULT_TIMEOUT_MS;
      AAllowProfileFallback: Boolean = True);
    destructor Destroy; override;

    function GetName: string;
    function IsAvailable: Boolean;
    function RecognizeBgra(const ABgra: TBytes; AWidth, AHeight: Integer): TDesktopOcrResult;
    function RecognizePixelBuffer(const ABuf: TPixelBuffer;
      AAutoUpscale: Boolean = True;
      AInvertRetryOnEmpty: Boolean = True): TDesktopOcrResult;
  end;

implementation

uses
  Winapi.Winrt,
  Winapi.CommonTypes,
  WinAPI.Media,
  WinAPI.GraphicsRT,
  WinAPI.Storage.Streams,
  WinAPI.Foundation,
  WinAPI.Globalization,
  Winapi.CommonNames;

type
  IBufferByteAccess = interface(IUnknown)
    ['{905A0FEF-BC53-11DF-8C49-001E4FC686DA}']
    function Buffer(out ABuffer: PByte): HRESULT; stdcall;
  end;

  TResidentOcrThread = class(TThread)
  private
    FLanguageTag: string;
    FTimeoutMs: Cardinal;
    FAllowProfileFallback: Boolean;
    FReadyEvent: TEvent;
    FWorkEvent: TEvent;
    FDoneEvent: TEvent;
    FStopRequested: Integer;
    FWorkerThreadId: DWORD;
    FInitAvailable: Boolean;
    FInitError: string;
    FResolvedLangTag: string;
    FMaxImageDim: Cardinal;

    // Single-slot request/response guarded by provider FCallLock
    FReqBgra: TBytes;
    FReqWidth: Integer;
    FReqHeight: Integer;
    FResResult: TDesktopOcrResult;

    procedure RunSingleRecognition(
      const AStatics: Imaging_ISoftwareBitmapStatics;
      const AEngine: Ocr_IOcrEngine);
  protected
    procedure Execute; override;
  public
    constructor Create(const ALanguageTag: string; ATimeoutMs: Cardinal;
      AAllowProfileFallback: Boolean = True);
    destructor Destroy; override;
    function WaitReady(ATimeoutMs: Cardinal): Boolean;
    function SubmitAndWait(const ABgra: TBytes; AWidth, AHeight: Integer;
      ATimeoutMs: Cardinal): TDesktopOcrResult;
    procedure RequestShutdown;
    property InitAvailable: Boolean read FInitAvailable;
    property WorkerThreadId: DWORD read FWorkerThreadId;
  end;

function WideToStr(const AValue: HSTRING): string;
var
  LPtr: PCWSTR;
  LLen: Cardinal;
begin
  Result := '';
  if AValue = 0 then
    Exit;
  LPtr := WindowsGetStringRawBuffer(AValue, @LLen);
  if (LPtr <> nil) and (LLen > 0) then
    SetString(Result, LPtr, LLen);
end;

function MakeHString(const AValue: string): HSTRING;
var
  LText: string;
begin
  Result := 0;
  LText := AValue;
  if WindowsCreateString(PCNZWCH(PChar(LText)), Length(LText), Result) <> S_OK then
    Result := 0;
end;

procedure FreeHString(var AValue: HSTRING);
begin
  if AValue <> 0 then
  begin
    WindowsDeleteString(AValue);
    AValue := 0;
  end;
end;

function ActivateFactory(const AClassName: string; const AIid: TGUID): IInspectable;
var
  LClass: HSTRING;
begin
  Result := nil;
  LClass := MakeHString(AClassName);
  if LClass = 0 then
    Exit;
  try
    if not Succeeded(RoGetActivationFactory(LClass, AIid, Result)) then
      Result := nil;
  finally
    FreeHString(LClass);
  end;
end;

function BgraToBuffer(const ABgra: TBytes; out ABuffer: IBuffer;
  out AError: string): Boolean;
var
  LAccess: IBufferByteAccess;
  LDest: PByte;
begin
  ABuffer := nil;
  AError := '';
  Result := False;
  ABuffer := TBuffer.Create(Cardinal(Length(ABgra)));
  if ABuffer = nil then
  begin
    AError := 'Windows.Storage.Streams.Buffer unavailable';
    Exit;
  end;
  if not Succeeded(ABuffer.QueryInterface(IBufferByteAccess, LAccess)) then
  begin
    AError := 'IBufferByteAccess not available';
    Exit;
  end;
  LDest := nil;
  if not Succeeded(LAccess.Buffer(LDest)) or (LDest = nil) then
  begin
    AError := 'IBufferByteAccess.Buffer failed';
    Exit;
  end;
  Move(ABgra[0], LDest^, Length(ABgra));
  ABuffer.Length := Cardinal(Length(ABgra));
  Result := True;
end;

{ TDesktopOcrPreprocess }

class function TDesktopOcrPreprocess.IsValidBgraBuffer(const ABgra: TBytes;
  AWidth, AHeight: Integer): Boolean;
begin
  Result := (AWidth > 0) and (AHeight > 0) and
    (Int64(Length(ABgra)) >= Int64(AWidth) * Int64(AHeight) * 4);
end;

class function TDesktopOcrPreprocess.PixelBufferToTopDownBgra(
  const ABuf: TPixelBuffer; out ABgra: TBytes; out AWidth, AHeight: Integer;
  AInvertRgb: Boolean): Boolean;
var
  Y, X, LRowBytes, LDestOff: Integer;
  LSrcRow: PByte;
begin
  ABgra := nil;
  AWidth := 0;
  AHeight := 0;
  if not ABuf.IsValid then
    Exit(False);
  if ABuf.Bitmap.PixelFormat <> pf32bit then
    Exit(False);

  AWidth := ABuf.Width;
  AHeight := ABuf.Height;
  LRowBytes := AWidth * 4;
  SetLength(ABgra, Int64(LRowBytes) * Int64(AHeight));

  // VCL TBitmap.ScanLine[Y] always addresses top-down row Y (0 = top),
  // avoiding bottom-up DIB inversion issues regardless of underlying DIB sign.
  for Y := 0 to AHeight - 1 do
  begin
    LSrcRow := PByte(ABuf.Bitmap.ScanLine[Y]);
    LDestOff := Y * LRowBytes;
    if not AInvertRgb then
    begin
      Move(LSrcRow^, ABgra[LDestOff], LRowBytes);
      for X := 0 to AWidth - 1 do
        ABgra[LDestOff + X * 4 + 3] := $FF;
    end
    else
    begin
      for X := 0 to AWidth - 1 do
      begin
        ABgra[LDestOff + X * 4 + 0] := Byte(255 - LSrcRow[X * 4 + 0]);
        ABgra[LDestOff + X * 4 + 1] := Byte(255 - LSrcRow[X * 4 + 1]);
        ABgra[LDestOff + X * 4 + 2] := Byte(255 - LSrcRow[X * 4 + 2]);
        ABgra[LDestOff + X * 4 + 3] := $FF;
      end;
    end;
  end;
  Result := True;
end;

class function TDesktopOcrPreprocess.UpscaleBgra2x(const ASrc: TBytes;
  AWidth, AHeight: Integer; out ADst: TBytes;
  out ANewWidth, ANewHeight: Integer): Boolean;
var
  X, Y, SX0, SX1, SY0, SY1: Integer;
  O00, O10, O01, O11, DstOff, C: Integer;
  WX, WY, V: Integer;
begin
  ADst := nil;
  ANewWidth := 0;
  ANewHeight := 0;
  if not IsValidBgraBuffer(ASrc, AWidth, AHeight) then
    Exit(False);

  ANewWidth := AWidth * 2;
  ANewHeight := AHeight * 2;
  SetLength(ADst, Int64(ANewWidth) * Int64(ANewHeight) * 4);

  for Y := 0 to ANewHeight - 1 do
  begin
    SY0 := Y shr 1;
    SY1 := Min(SY0 + 1, AHeight - 1);
    WY := (Y and 1); // 0 on even rows, 1 (0.5 weight) on odd rows
    for X := 0 to ANewWidth - 1 do
    begin
      SX0 := X shr 1;
      SX1 := Min(SX0 + 1, AWidth - 1);
      WX := (X and 1);

      O00 := (SY0 * AWidth + SX0) * 4;
      O10 := (SY0 * AWidth + SX1) * 4;
      O01 := (SY1 * AWidth + SX0) * 4;
      O11 := (SY1 * AWidth + SX1) * 4;
      DstOff := (Y * ANewWidth + X) * 4;

      for C := 0 to 2 do
      begin
        if (WX = 0) and (WY = 0) then
          V := ASrc[O00 + C]
        else if (WX = 1) and (WY = 0) then
          V := (Integer(ASrc[O00 + C]) + Integer(ASrc[O10 + C])) shr 1
        else if (WX = 0) and (WY = 1) then
          V := (Integer(ASrc[O00 + C]) + Integer(ASrc[O01 + C])) shr 1
        else
          V := (Integer(ASrc[O00 + C]) + Integer(ASrc[O10 + C]) +
                Integer(ASrc[O01 + C]) + Integer(ASrc[O11 + C])) shr 2;
        ADst[DstOff + C] := Byte(V);
      end;
      ADst[DstOff + 3] := $FF;
    end;
  end;
  Result := True;
end;

class function TDesktopOcrPreprocess.IsCjkChar(ACh: Char): Boolean;
var
  LCode: Word;
begin
  LCode := Ord(ACh);
  Result :=
    ((LCode >= $4E00) and (LCode <= $9FFF)) or
    ((LCode >= $3400) and (LCode <= $4DBF)) or
    ((LCode >= $3000) and (LCode <= $303F)) or
    ((LCode >= $FF00) and (LCode <= $FFEF));
end;

class function TDesktopOcrPreprocess.NormalizeCjkSpaces(
  const AText: string): string;
var
  LSB: TStringBuilder;
  I, LLen: Integer;
  LCh, LPrev, LNext: Char;
  LHasPrev: Boolean;
begin
  Result := Trim(AText);
  if Result = '' then
    Exit;

  LSB := TStringBuilder.Create(Length(Result));
  try
    LLen := Length(Result);
    I := 1;
    LHasPrev := False;
    LPrev := #0;
    while I <= LLen do
    begin
      LCh := Result[I];
      if (LCh = ' ') or (LCh = #9) then
      begin
        // Collapse consecutive spaces/tabs
        while (I + 1 <= LLen) and ((Result[I + 1] = ' ') or (Result[I + 1] = #9)) do
          Inc(I);
        if I + 1 <= LLen then
          LNext := Result[I + 1]
        else
          LNext := #0;
        // Drop space inserted between two CJK characters by WinRT OCR
        if not (LHasPrev and (LNext <> #0) and IsCjkChar(LPrev) and IsCjkChar(LNext)) then
        begin
          LSB.Append(' ');
          LPrev := ' ';
          LHasPrev := True;
        end;
      end
      else
      begin
        LSB.Append(LCh);
        LPrev := LCh;
        LHasPrev := True;
      end;
      Inc(I);
    end;
    Result := Trim(LSB.ToString);
  finally
    LSB.Free;
  end;
end;

{ TResidentOcrThread }

constructor TResidentOcrThread.Create(const ALanguageTag: string;
  ATimeoutMs: Cardinal; AAllowProfileFallback: Boolean);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FLanguageTag := ALanguageTag;
  FTimeoutMs := ATimeoutMs;
  if FTimeoutMs = 0 then
    FTimeoutMs := C_OCR_DEFAULT_TIMEOUT_MS;
  FAllowProfileFallback := AAllowProfileFallback;
  FReadyEvent := TEvent.Create(nil, True, False, '');
  FWorkEvent := TEvent.Create(nil, False, False, '');
  FDoneEvent := TEvent.Create(nil, False, False, '');
  FStopRequested := 0;
  FWorkerThreadId := 0;
  FInitAvailable := False;
  FMaxImageDim := 0;
end;

destructor TResidentOcrThread.Destroy;
begin
  RequestShutdown;
  WaitFor;
  FDoneEvent.Free;
  FWorkEvent.Free;
  FReadyEvent.Free;
  inherited;
end;

procedure TResidentOcrThread.RequestShutdown;
begin
  TInterlocked.Exchange(FStopRequested, 1);
  Terminate;
  FWorkEvent.SetEvent;
end;

function TResidentOcrThread.WaitReady(ATimeoutMs: Cardinal): Boolean;
begin
  Result := FReadyEvent.WaitFor(ATimeoutMs) = wrSignaled;
end;

function TResidentOcrThread.SubmitAndWait(const ABgra: TBytes;
  AWidth, AHeight: Integer; ATimeoutMs: Cardinal): TDesktopOcrResult;
var
  LWaitMs: Cardinal;
begin
  Result := Default(TDesktopOcrResult);
  Result.WorkerThreadId := FWorkerThreadId;
  Result.LanguageTag := FResolvedLangTag;

  if not FInitAvailable then
  begin
    Result.Outcome := ocrDependencyUnavailable;
    Result.ErrorMessage := FInitError;
    Result.InstallHint := C_OCR_PACK_INSTALL_HINT;
    Exit;
  end;

  if not TDesktopOcrPreprocess.IsValidBgraBuffer(ABgra, AWidth, AHeight) then
  begin
    Result.Outcome := ocrInvalidImage;
    Result.ErrorMessage := Format('BGRA buffer does not match %dx%d', [AWidth, AHeight]);
    Exit;
  end;

  if (FMaxImageDim > 0) and
     ((Cardinal(AWidth) > FMaxImageDim) or (Cardinal(AHeight) > FMaxImageDim)) then
  begin
    Result.Outcome := ocrInvalidImage;
    Result.ErrorMessage := Format('Image %dx%d exceeds OCR limit %d',
      [AWidth, AHeight, FMaxImageDim]);
    Exit;
  end;

  FReqBgra := ABgra;
  FReqWidth := AWidth;
  FReqHeight := AHeight;
  FResResult := Default(TDesktopOcrResult);
  FDoneEvent.ResetEvent;
  FWorkEvent.SetEvent;

  LWaitMs := ATimeoutMs;
  if LWaitMs = 0 then
    LWaitMs := FTimeoutMs;
  if FDoneEvent.WaitFor(LWaitMs) <> wrSignaled then
  begin
    Result.Outcome := ocrTimedOut;
    Result.ErrorMessage := Format('Resident WinRT OCR timed out after %d ms', [LWaitMs]);
    Exit;
  end;
  Result := FResResult;
end;

procedure TResidentOcrThread.RunSingleRecognition(
  const AStatics: Imaging_ISoftwareBitmapStatics;
  const AEngine: Ocr_IOcrEngine);
var
  LBuffer: IBuffer;
  LBitmap: Imaging_ISoftwareBitmap;
  LAsync: IAsyncOperation_1__Ocr_IOcrResult;
  LAsyncInfo: IAsyncInfo;
  LOcrResult: Ocr_IOcrResult;
  LLines: IVectorView_1__Ocr_IOcrLine;
  LLine: Ocr_IOcrLine;
  LWords: IVectorView_1__Ocr_IOcrWord;
  LWord: Ocr_IOcrWord;
  LRectF: TRectF;
  LRect: TRect;
  LStatus: AsyncStatus;
  LStartTick: UInt64;
  LError: string;
  LParts: TStringList;
  LLineRec: TDesktopOcrLine;
  I, J: Integer;
begin
  FResResult := Default(TDesktopOcrResult);
  FResResult.WorkerThreadId := FWorkerThreadId;
  FResResult.LanguageTag := FResolvedLangTag;

  try
    if not BgraToBuffer(FReqBgra, LBuffer, LError) then
    begin
      FResResult.Outcome := ocrFailed;
      FResResult.ErrorMessage := LError;
      Exit;
    end;

    LBitmap := AStatics.CreateCopyFromBuffer(LBuffer,
      Imaging_BitmapPixelFormat.Bgra8, FReqWidth, FReqHeight,
      Imaging_BitmapAlphaMode.Ignore);
    if LBitmap = nil then
    begin
      FResResult.Outcome := ocrFailed;
      FResResult.ErrorMessage := 'SoftwareBitmap.CreateCopyFromBuffer returned nil';
      Exit;
    end;

    LAsync := AEngine.RecognizeAsync(LBitmap);
    if (LAsync = nil) or not Succeeded(LAsync.QueryInterface(IAsyncInfo, LAsyncInfo)) then
    begin
      FResResult.Outcome := ocrFailed;
      FResResult.ErrorMessage := 'RecognizeAsync/IAsyncInfo unavailable';
      Exit;
    end;

    LStartTick := GetTickCount64;
    repeat
      LStatus := LAsyncInfo.Status;
      if LStatus <> AsyncStatus.Started then
        Break;
      Sleep(2);
    until (GetTickCount64 - LStartTick) > UInt64(FTimeoutMs);

    if LStatus = AsyncStatus.Started then
    begin
      LAsyncInfo.Cancel;
      FResResult.Outcome := ocrTimedOut;
      FResResult.ErrorMessage := 'WinRT OCR async operation timed out';
      Exit;
    end;
    if LStatus = AsyncStatus.Error then
    begin
      FResResult.Outcome := ocrFailed;
      FResResult.ErrorMessage := Format('WinRT OCR error (0x%.8x)', [Cardinal(LAsyncInfo.ErrorCode)]);
      Exit;
    end;
    if LStatus = AsyncStatus.Canceled then
    begin
      FResResult.Outcome := ocrFailed;
      FResResult.ErrorMessage := 'WinRT OCR cancelled';
      Exit;
    end;

    LOcrResult := LAsync.GetResults;
    if LOcrResult = nil then
    begin
      FResResult.Outcome := ocrFailed;
      FResResult.ErrorMessage := 'WinRT OCR produced nil result';
      Exit;
    end;

    SetLength(FResResult.Lines, 0);
    LParts := TStringList.Create;
    try
      LLines := LOcrResult.Lines;
      if LLines <> nil then
        for I := 0 to Integer(LLines.Size) - 1 do
        begin
          LLine := LLines.GetAt(Cardinal(I));
          if LLine = nil then
            Continue;
          LLineRec.Text := WideToStr(LLine.Text);
          LLineRec.NormalizedText := TDesktopOcrPreprocess.NormalizeCjkSpaces(LLineRec.Text);
          LParts.Add(LLineRec.Text);

          LRect := Rect(MaxInt, MaxInt, -MaxInt, -MaxInt);
          LWords := LLine.Words;
          if LWords <> nil then
            for J := 0 to Integer(LWords.Size) - 1 do
            begin
              LWord := LWords.GetAt(Cardinal(J));
              if LWord = nil then
                Continue;
              LRectF := LWord.BoundingRect;
              LRect.Left := Min(LRect.Left, Floor(LRectF.Left));
              LRect.Top := Min(LRect.Top, Floor(LRectF.Top));
              LRect.Right := Max(LRect.Right, Ceil(LRectF.Right));
              LRect.Bottom := Max(LRect.Bottom, Ceil(LRectF.Bottom));
            end;
          if LRect.Left = MaxInt then
            LRect := Rect(0, 0, 0, 0);
          LLineRec.Bounds := LRect;
          SetLength(FResResult.Lines, Length(FResResult.Lines) + 1);
          FResResult.Lines[High(FResResult.Lines)] := LLineRec;
        end;

      FResResult.Text := Trim(LParts.Text);
      FResResult.NormalizedText := TDesktopOcrPreprocess.NormalizeCjkSpaces(FResResult.Text);
      if FResResult.Text = '' then
        FResResult.Outcome := ocrEmptyText
      else
        FResResult.Outcome := ocrOk;
    finally
      LParts.Free;
    end;
  except
    on E: Exception do
    begin
      FResResult.Outcome := ocrFailed;
      FResResult.ErrorMessage := E.ClassName + ': ' + E.Message;
    end;
  end;

  LOcrResult := nil;
  LAsyncInfo := nil;
  LAsync := nil;
  LBitmap := nil;
  LBuffer := nil;
end;

procedure TResidentOcrThread.Execute;
var
  LHr: HRESULT;
  LNeedUninit: Boolean;
  LStatics: Imaging_ISoftwareBitmapStatics;
  LOcrStatics: Ocr_IOcrEngineStatics;
  LEngine: Ocr_IOcrEngine;
  LFactory: ILanguageFactory;
  LLanguage: ILanguage;
  LTag: HSTRING;
begin
  FWorkerThreadId := GetCurrentThreadId;
  // Use CoInitializeEx (not RoInitialize) to bypass Delphi RTL's 1-byte
  // RO_INIT_TYPE enum ABI mismatch on Win64.
  LHr := CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  LNeedUninit := Succeeded(LHr);
  if (not LNeedUninit) and (LHr <> RPC_E_CHANGED_MODE) then
  begin
    FInitAvailable := False;
    FInitError := Format('CoInitializeEx failed (0x%.8x)', [Cardinal(LHr)]);
    FReadyEvent.SetEvent;
    Exit;
  end;

  LStatics := nil;
  LOcrStatics := nil;
  LEngine := nil;
  LFactory := nil;
  LLanguage := nil;
  try
    try
      if not Supports(ActivateFactory(SWindows_Graphics_Imaging_SoftwareBitmap,
        Imaging_ISoftwareBitmapStatics), Imaging_ISoftwareBitmapStatics, LStatics) then
      begin
        FInitError := 'SoftwareBitmap factory unavailable';
      end
      else if not Supports(ActivateFactory(SWindows_Media_Ocr_OcrEngine,
        Ocr_IOcrEngineStatics), Ocr_IOcrEngineStatics, LOcrStatics) then
      begin
        FInitError := 'OcrEngine factory unavailable';
      end
      else
      begin
        FMaxImageDim := LOcrStatics.MaxImageDimension;
        if (FLanguageTag <> '') and
           Supports(ActivateFactory(SWindows_Globalization_Language, ILanguageFactory),
             ILanguageFactory, LFactory) then
        begin
          LTag := MakeHString(FLanguageTag);
          try
            if LTag <> 0 then
              LLanguage := LFactory.CreateLanguage(LTag);
          finally
            FreeHString(LTag);
          end;
        end;

        if (LLanguage <> nil) and LOcrStatics.IsLanguageSupported(LLanguage) then
          LEngine := LOcrStatics.TryCreateFromLanguage(LLanguage);
        if (LEngine = nil) and FAllowProfileFallback then
          LEngine := LOcrStatics.TryCreateFromUserProfileLanguages;

        if LEngine <> nil then
        begin
          FResolvedLangTag := WideToStr(LEngine.RecognizerLanguage.LanguageTag);
          FInitAvailable := True;
        end
        else
          FInitError := Format('No OCR engine available for "%s"', [FLanguageTag]);
      end;
    except
      on E: Exception do
      begin
        FInitAvailable := False;
        FInitError := E.ClassName + ': ' + E.Message;
      end;
    end;

    FReadyEvent.SetEvent;

    while (not Terminated) and (TInterlocked.CompareExchange(FStopRequested, 0, 0) = 0) do
    begin
      if FWorkEvent.WaitFor(200) <> wrSignaled then
        Continue;
      if Terminated or (TInterlocked.CompareExchange(FStopRequested, 0, 0) <> 0) then
        Break;
      if FInitAvailable and (LStatics <> nil) and (LEngine <> nil) then
        RunSingleRecognition(LStatics, LEngine);
      FDoneEvent.SetEvent;
    end;
  finally
    // Explicitly release all WinRT COM references before CoUninitialize
    LLanguage := nil;
    LFactory := nil;
    LEngine := nil;
    LOcrStatics := nil;
    LStatics := nil;
    if LNeedUninit then
      CoUninitialize;
  end;
end;

{ TWinRtDesktopOcrProvider }

constructor TWinRtDesktopOcrProvider.Create(const ALanguageTag: string;
  ATimeoutMs: Cardinal; AAllowProfileFallback: Boolean);
begin
  inherited Create;
  FLanguageTag := ALanguageTag;
  FTimeoutMs := ATimeoutMs;
  if FTimeoutMs = 0 then
    FTimeoutMs := C_OCR_DEFAULT_TIMEOUT_MS;
  FAllowProfileFallback := AAllowProfileFallback;
  FCallLock := TCriticalSection.Create;
  FWorker := nil;
end;

destructor TWinRtDesktopOcrProvider.Destroy;
begin
  StopWorker;
  FCallLock.Free;
  inherited;
end;

procedure TWinRtDesktopOcrProvider.EnsureWorkerStarted;
var
  LThread: TResidentOcrThread;
begin
  if FWorker <> nil then
    Exit;
  LThread := TResidentOcrThread.Create(FLanguageTag, FTimeoutMs, FAllowProfileFallback);
  LThread.Start;
  LThread.WaitReady(FTimeoutMs);
  FWorker := LThread;
end;

procedure TWinRtDesktopOcrProvider.StopWorker;
begin
  FCallLock.Enter;
  try
    if FWorker <> nil then
    begin
      FreeAndNil(FWorker);
    end;
  finally
    FCallLock.Leave;
  end;
end;

function TWinRtDesktopOcrProvider.GetName: string;
begin
  Result := 'winrt-resident';
end;

function TWinRtDesktopOcrProvider.IsAvailable: Boolean;
begin
  FCallLock.Enter;
  try
    EnsureWorkerStarted;
    Result := (FWorker <> nil) and TResidentOcrThread(FWorker).InitAvailable;
  finally
    FCallLock.Leave;
  end;
end;

function TWinRtDesktopOcrProvider.RecognizeBgra(const ABgra: TBytes;
  AWidth, AHeight: Integer): TDesktopOcrResult;
begin
  FCallLock.Enter;
  try
    EnsureWorkerStarted;
    Result := TResidentOcrThread(FWorker).SubmitAndWait(ABgra, AWidth, AHeight, FTimeoutMs);
  finally
    FCallLock.Leave;
  end;
end;

function TWinRtDesktopOcrProvider.RecognizePixelBuffer(
  const ABuf: TPixelBuffer; AAutoUpscale,
  AInvertRetryOnEmpty: Boolean): TDesktopOcrResult;

  procedure DownscaleBoundsHalf(var ARes: TDesktopOcrResult);
  var
    I: Integer;
  begin
    for I := 0 to High(ARes.Lines) do
    begin
      ARes.Lines[I].Bounds.Left := ARes.Lines[I].Bounds.Left div 2;
      ARes.Lines[I].Bounds.Top := ARes.Lines[I].Bounds.Top div 2;
      ARes.Lines[I].Bounds.Right := (ARes.Lines[I].Bounds.Right + 1) div 2;
      ARes.Lines[I].Bounds.Bottom := (ARes.Lines[I].Bounds.Bottom + 1) div 2;
    end;
  end;

  function RunPass(AInvert: Boolean; out AUsedUpscale: Boolean): TDesktopOcrResult;
  var
    LBgra, LScaled: TBytes;
    LW, LH, LNewW, LNewH: Integer;
  begin
    AUsedUpscale := False;
    if not TDesktopOcrPreprocess.PixelBufferToTopDownBgra(ABuf, LBgra, LW, LH, AInvert) then
    begin
      Result := Default(TDesktopOcrResult);
      Result.Outcome := ocrInvalidImage;
      Result.ErrorMessage := 'Invalid or non-32bit TPixelBuffer';
      Exit;
    end;

    if AAutoUpscale and (LH < C_OCR_SMALL_ROI_HEIGHT_PX) then
    begin
      if TDesktopOcrPreprocess.UpscaleBgra2x(LBgra, LW, LH, LScaled, LNewW, LNewH) then
      begin
        LBgra := LScaled;
        LW := LNewW;
        LH := LNewH;
        AUsedUpscale := True;
      end;
    end;

    Result := RecognizeBgra(LBgra, LW, LH);
    Result.UsedUpscale2x := AUsedUpscale;
    Result.UsedInvertedRetry := AInvert;
    if AUsedUpscale and (Result.Outcome = ocrOk) then
      DownscaleBoundsHalf(Result);
  end;

var
  LUsedUp: Boolean;
  LRetryRes: TDesktopOcrResult;
begin
  Result := RunPass(False, LUsedUp);
  if AInvertRetryOnEmpty and (Result.Outcome = ocrEmptyText) then
  begin
    LRetryRes := RunPass(True, LUsedUp);
    if LRetryRes.Outcome = ocrOk then
      Result := LRetryRes;
  end;
end;

end.

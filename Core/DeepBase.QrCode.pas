{ ============================================================================
  DeepBase.QrCode - Pure RTL ISO/IEC 18004 QR Code Encoder (Versions 1..10, EC-M)

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.LicenseAuthDialog.pas:TVectorQrPaintBox
     （此前仅绘制 SHA-256 伪网格），跨仓同源实现为 DeepLaunch/src/Core/QrCodeEncoder.pas:EncodeQrMatrix。
  2. 不复用理由：二维码矩阵编码属零 UI 依赖的纯算法，需同时供 VCL 与 FMX 收银台共用，
     不能内嵌于 VCL 窗体单元；原 DeepLaunch 副本按先删后写原则上浮至底座单源维护。
  3. 落位：DeepBase/Core/DeepBase.QrCode.pas（登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.QrCode;

interface

uses
  System.SysUtils, System.Math;

type
  TQrEncodeError = class(Exception);

  TQrMatrix = record
    Size: Integer;
    Cells: TArray<Boolean>;
    function At(ACol, ARow: Integer): Boolean;
    function RowText(ARow: Integer): string;
  end;

{ Encodes AText in byte mode with EC level M. Picks the smallest version that
  fits and the mask with the lowest penalty score. Raises TQrEncodeError when
  the payload does not fit version 10. }
function EncodeQrMatrix(const AText: string): TQrMatrix;

implementation

const
  QR_MAX_VERSION = 10;
  QR_EC_LEVEL_BITS = 0; // Level M indicator, 2 bits.
  QR_PAD_BYTES: array[0..1] of Byte = ($EC, $11);

type
  TEcBlocks = record
    EcPerBlock: Integer;
    Group1Blocks: Integer;
    Group1Data: Integer;
    Group2Blocks: Integer;
    Group2Data: Integer;
  end;

const
  EC_M: array[1..QR_MAX_VERSION] of TEcBlocks = (
    (EcPerBlock: 10; Group1Blocks: 1; Group1Data: 16; Group2Blocks: 0; Group2Data: 0),
    (EcPerBlock: 16; Group1Blocks: 1; Group1Data: 28; Group2Blocks: 0; Group2Data: 0),
    (EcPerBlock: 26; Group1Blocks: 1; Group1Data: 44; Group2Blocks: 0; Group2Data: 0),
    (EcPerBlock: 18; Group1Blocks: 2; Group1Data: 32; Group2Blocks: 0; Group2Data: 0),
    (EcPerBlock: 24; Group1Blocks: 2; Group1Data: 43; Group2Blocks: 0; Group2Data: 0),
    (EcPerBlock: 16; Group1Blocks: 4; Group1Data: 27; Group2Blocks: 0; Group2Data: 0),
    (EcPerBlock: 18; Group1Blocks: 4; Group1Data: 31; Group2Blocks: 0; Group2Data: 0),
    (EcPerBlock: 22; Group1Blocks: 2; Group1Data: 38; Group2Blocks: 2; Group2Data: 39),
    (EcPerBlock: 22; Group1Blocks: 3; Group1Data: 36; Group2Blocks: 2; Group2Data: 37),
    (EcPerBlock: 26; Group1Blocks: 4; Group1Data: 43; Group2Blocks: 1; Group2Data: 44)
  );

var
  GfExp: array[0..511] of Byte;
  GfLog: array[0..255] of Integer;

procedure EnsureGaloisTables;
var
  I, LValue: Integer;
begin
  if GfLog[1] = 0 then
    Exit;
  LValue := 1;
  for I := 0 to 255 do
  begin
    GfExp[I] := Byte(LValue);
    GfLog[LValue] := I;
    LValue := LValue shl 1;
    if LValue >= 256 then
      LValue := LValue xor $11D;
  end;
  for I := 256 to 511 do
    GfExp[I] := GfExp[I - 255];
end;

function GfMul(A, B: Byte): Byte;
begin
  if (A = 0) or (B = 0) then
    Exit(0);
  Result := GfExp[GfLog[A] + GfLog[B]];
end;

function RsGenerator(ADegree: Integer): TArray<Byte>;
var
  I, J: Integer;
  LNext: TArray<Byte>;
begin
  SetLength(Result, 1);
  Result[0] := 1;
  for I := 0 to ADegree - 1 do
  begin
    SetLength(LNext, Length(Result) + 1);
    for J := 0 to High(LNext) do
      LNext[J] := 0;
    for J := 0 to High(Result) do
    begin
      LNext[J] := LNext[J] xor Result[J];
      LNext[J + 1] := LNext[J + 1] xor GfMul(Result[J], GfExp[I]);
    end;
    Result := LNext;
  end;
end;

function RsEncode(const AData: TArray<Byte>; AEcCount: Integer): TArray<Byte>;
var
  LGen: TArray<Byte>;
  I, J: Integer;
  LFactor: Byte;
begin
  LGen := RsGenerator(AEcCount);
  SetLength(Result, AEcCount);
  for I := 0 to AEcCount - 1 do
    Result[I] := 0;
  for I := 0 to High(AData) do
  begin
    LFactor := AData[I] xor Result[0];
    for J := 0 to AEcCount - 2 do
      Result[J] := Result[J + 1] xor GfMul(LGen[J + 1], LFactor);
    Result[AEcCount - 1] := GfMul(LGen[AEcCount], LFactor);
  end;
end;

function AlignmentPositions(AVersion: Integer): TArray<Integer>;
begin
  case AVersion of
    1: Result := nil;
    2: Result := [6, 18];
    3: Result := [6, 22];
    4: Result := [6, 26];
    5: Result := [6, 30];
    6: Result := [6, 34];
    7: Result := [6, 22, 38];
    8: Result := [6, 24, 42];
    9: Result := [6, 26, 46];
  else
    Result := [6, 28, 50];
  end;
end;

function DataCodewordCount(AVersion: Integer): Integer;
var
  LSpec: TEcBlocks;
begin
  LSpec := EC_M[AVersion];
  Result := LSpec.Group1Blocks * LSpec.Group1Data + LSpec.Group2Blocks * LSpec.Group2Data;
end;

function CountFieldBits(AVersion: Integer): Integer;
begin
  if AVersion <= 9 then
    Result := 8
  else
    Result := 16;
end;

function FormatBits(AMask: Integer): Integer;
var
  LData, I, LRem: Integer;
begin
  LData := (QR_EC_LEVEL_BITS shl 3) or (AMask and 7);
  LRem := LData;
  for I := 0 to 9 do
    LRem := (LRem shl 1) xor (((LRem shr 9) and 1) * $537);
  Result := ((LData shl 10) or (LRem and $3FF)) xor $5412;
end;

function VersionBits(AVersion: Integer): Integer;
var
  I, LRem: Integer;
begin
  LRem := AVersion;
  for I := 0 to 11 do
    LRem := (LRem shl 1) xor (((LRem shr 11) and 1) * $1F25);
  Result := (AVersion shl 12) or (LRem and $FFF);
end;

type
  TQrBuilder = class
  private
    FVersion: Integer;
    FSize: Integer;
    FModules: TArray<Byte>;
    FIsFunction: TArray<Boolean>;
    procedure SetFunction(ACol, ARow: Integer; ADark: Boolean);
    procedure DrawTimingPatterns;
    procedure DrawFinder(ALeft, ATop: Integer);
    procedure DrawAlignmentPatterns;
    procedure DrawFormatBits(AMask: Integer);
    procedure DrawVersionBits;
    procedure DrawFunctionPatterns;
    procedure PlaceData(const ACodewords: TArray<Byte>);
    procedure ApplyMask(AMask: Integer);
    function MaskBit(AMask, ACol, ARow: Integer): Boolean;
    function Penalty: Integer;
    function CopyModules: TArray<Byte>;
  public
    constructor Create(AVersion: Integer);
    function Build(const ACodewords: TArray<Byte>): TQrMatrix;
  end;

constructor TQrBuilder.Create(AVersion: Integer);
begin
  inherited Create;
  FVersion := AVersion;
  FSize := 17 + 4 * AVersion;
  SetLength(FModules, FSize * FSize);
  SetLength(FIsFunction, FSize * FSize);
end;

procedure TQrBuilder.SetFunction(ACol, ARow: Integer; ADark: Boolean);
begin
  if (ACol < 0) or (ARow < 0) or (ACol >= FSize) or (ARow >= FSize) then
    Exit;
  FModules[ARow * FSize + ACol] := Ord(ADark);
  FIsFunction[ARow * FSize + ACol] := True;
end;

procedure TQrBuilder.DrawTimingPatterns;
var
  I: Integer;
begin
  for I := 0 to FSize - 1 do
  begin
    if not FIsFunction[6 * FSize + I] then
      SetFunction(I, 6, (I mod 2) = 0);
    if not FIsFunction[I * FSize + 6] then
      SetFunction(6, I, (I mod 2) = 0);
  end;
end;

procedure TQrBuilder.DrawFinder(ALeft, ATop: Integer);
var
  DX, DY, LDist: Integer;
begin
  for DY := -1 to 7 do
    for DX := -1 to 7 do
    begin
      if (ALeft + DX < 0) or (ATop + DY < 0) or (ALeft + DX >= FSize) or (ATop + DY >= FSize) then
        Continue;
      LDist := Max(Abs(DX - 3), Abs(DY - 3));
      SetFunction(ALeft + DX, ATop + DY, (LDist <> 2) and (LDist <> 4));
    end;
end;

procedure TQrBuilder.DrawAlignmentPatterns;
var
  LPositions: TArray<Integer>;
  I, J, DX, DY, LCenterX, LCenterY: Integer;
begin
  LPositions := AlignmentPositions(FVersion);
  for I := 0 to High(LPositions) do
    for J := 0 to High(LPositions) do
    begin
      if ((I = 0) and (J = 0)) or ((I = 0) and (J = High(LPositions))) or
         ((I = High(LPositions)) and (J = 0)) then
        Continue;
      LCenterX := LPositions[I];
      LCenterY := LPositions[J];
      for DY := -2 to 2 do
        for DX := -2 to 2 do
          SetFunction(LCenterX + DX, LCenterY + DY, Max(Abs(DX), Abs(DY)) <> 1);
    end;
end;

procedure TQrBuilder.DrawFormatBits(AMask: Integer);
var
  LBits, I: Integer;

  function BitOf(AIndex: Integer): Boolean;
  begin
    Result := ((LBits shr AIndex) and 1) <> 0;
  end;

begin
  LBits := FormatBits(AMask);
  for I := 0 to 5 do
    SetFunction(8, I, BitOf(I));
  SetFunction(8, 7, BitOf(6));
  SetFunction(8, 8, BitOf(7));
  SetFunction(7, 8, BitOf(8));
  for I := 9 to 14 do
    SetFunction(14 - I, 8, BitOf(I));
  for I := 0 to 7 do
    SetFunction(FSize - 1 - I, 8, BitOf(I));
  for I := 8 to 14 do
    SetFunction(8, FSize - 15 + I, BitOf(I));
  SetFunction(8, FSize - 8, True);
end;

procedure TQrBuilder.DrawVersionBits;
var
  I, LBits, LA, LB: Integer;
begin
  if FVersion < 7 then
    Exit;
  LBits := VersionBits(FVersion);
  for I := 0 to 17 do
  begin
    LA := FSize - 11 + (I mod 3);
    LB := I div 3;
    SetFunction(LA, LB, ((LBits shr I) and 1) <> 0);
    SetFunction(LB, LA, ((LBits shr I) and 1) <> 0);
  end;
end;

procedure TQrBuilder.DrawFunctionPatterns;
begin
  DrawTimingPatterns;
  DrawFinder(0, 0);
  DrawFinder(FSize - 7, 0);
  DrawFinder(0, FSize - 7);
  DrawAlignmentPatterns;
  DrawFormatBits(0);
  DrawVersionBits;
end;

procedure TQrBuilder.PlaceData(const ACodewords: TArray<Byte>);
var
  LBitIndex, LTotalBits, LCol, LRow, LOffset, I: Integer;
  LUpward: Boolean;
  LBit: Byte;
begin
  LTotalBits := Length(ACodewords) * 8;
  LBitIndex := 0;
  LCol := FSize - 1;
  LUpward := True;
  while LCol > 0 do
  begin
    if LCol = 6 then
      Dec(LCol);
    for I := 0 to FSize - 1 do
    begin
      if LUpward then
        LRow := FSize - 1 - I
      else
        LRow := I;
      for LOffset := 0 to 1 do
      begin
        if FIsFunction[LRow * FSize + (LCol - LOffset)] then
          Continue;
        LBit := 0;
        if LBitIndex < LTotalBits then
        begin
          LBit := (ACodewords[LBitIndex div 8] shr (7 - (LBitIndex mod 8))) and 1;
          Inc(LBitIndex);
        end;
        FModules[LRow * FSize + (LCol - LOffset)] := LBit;
      end;
    end;
    Dec(LCol, 2);
    LUpward := not LUpward;
  end;
end;

function TQrBuilder.MaskBit(AMask, ACol, ARow: Integer): Boolean;
begin
  case AMask of
    0: Result := ((ARow + ACol) mod 2) = 0;
    1: Result := (ARow mod 2) = 0;
    2: Result := (ACol mod 3) = 0;
    3: Result := ((ARow + ACol) mod 3) = 0;
    4: Result := (((ARow div 2) + (ACol div 3)) mod 2) = 0;
    5: Result := (((ARow * ACol) mod 2) + ((ARow * ACol) mod 3)) = 0;
    6: Result := ((((ARow * ACol) mod 2) + ((ARow * ACol) mod 3)) mod 2) = 0;
  else
    Result := ((((ARow + ACol) mod 2) + ((ARow * ACol) mod 3)) mod 2) = 0;
  end;
end;

procedure TQrBuilder.ApplyMask(AMask: Integer);
var
  LRow, LCol, LIndex: Integer;
begin
  for LRow := 0 to FSize - 1 do
    for LCol := 0 to FSize - 1 do
    begin
      LIndex := LRow * FSize + LCol;
      if FIsFunction[LIndex] then
        Continue;
      if MaskBit(AMask, LCol, LRow) then
        FModules[LIndex] := FModules[LIndex] xor 1;
    end;
end;

function TQrBuilder.CopyModules: TArray<Byte>;
begin
  Result := Copy(FModules, 0, Length(FModules));
end;

function TQrBuilder.Penalty: Integer;
var
  LRow, LCol, LRun, I: Integer;
  LColor: Byte;
  LDark, LTotal: Integer;
  LDeviation: Integer;

  procedure AddRunPenalty;
  begin
    if LRun >= 5 then
      Inc(Result, 3 + (LRun - 5));
  end;

  function HasFinderLikePattern(ACells: TArray<Byte>; AStart, AStride: Integer): Boolean;
  const
    PATTERN: array[0..10] of Byte = (1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0);
    REVERSED: array[0..10] of Byte = (0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1);
  var
    K: Integer;
    LMatchA, LMatchB: Boolean;
  begin
    LMatchA := True;
    LMatchB := True;
    for K := 0 to 10 do
    begin
      if ACells[AStart + K * AStride] <> PATTERN[K] then
        LMatchA := False;
      if ACells[AStart + K * AStride] <> REVERSED[K] then
        LMatchB := False;
      if (not LMatchA) and (not LMatchB) then
        Exit(False);
    end;
    Result := LMatchA or LMatchB;
  end;

begin
  Result := 0;
  LDark := 0;

  for LRow := 0 to FSize - 1 do
  begin
    LRun := 1;
    LColor := FModules[LRow * FSize];
    for LCol := 1 to FSize - 1 do
    begin
      if FModules[LRow * FSize + LCol] = LColor then
        Inc(LRun)
      else
      begin
        AddRunPenalty;
        LColor := FModules[LRow * FSize + LCol];
        LRun := 1;
      end;
    end;
    AddRunPenalty;
  end;
  for LCol := 0 to FSize - 1 do
  begin
    LRun := 1;
    LColor := FModules[LCol];
    for LRow := 1 to FSize - 1 do
    begin
      if FModules[LRow * FSize + LCol] = LColor then
        Inc(LRun)
      else
      begin
        AddRunPenalty;
        LColor := FModules[LRow * FSize + LCol];
        LRun := 1;
      end;
    end;
    AddRunPenalty;
  end;

  for LRow := 0 to FSize - 2 do
    for LCol := 0 to FSize - 2 do
    begin
      LColor := FModules[LRow * FSize + LCol];
      if (FModules[LRow * FSize + LCol + 1] = LColor) and
         (FModules[(LRow + 1) * FSize + LCol] = LColor) and
         (FModules[(LRow + 1) * FSize + LCol + 1] = LColor) then
        Inc(Result, 3);
    end;

  for LRow := 0 to FSize - 1 do
    for LCol := 0 to FSize - 11 do
      if HasFinderLikePattern(FModules, LRow * FSize + LCol, 1) then
        Inc(Result, 40);
  for LCol := 0 to FSize - 1 do
    for LRow := 0 to FSize - 11 do
      if HasFinderLikePattern(FModules, LRow * FSize + LCol, FSize) then
        Inc(Result, 40);

  for I := 0 to High(FModules) do
    if FModules[I] <> 0 then
      Inc(LDark);
  LTotal := FSize * FSize;
  LDeviation := Abs((LDark * 100) div LTotal - 50);
  Inc(Result, (LDeviation div 5) * 10);
end;

function TQrBuilder.Build(const ACodewords: TArray<Byte>): TQrMatrix;
var
  LBase: TArray<Byte>;
  LBest, LBestPenalty, LMask, LPenalty: Integer;
begin
  DrawFunctionPatterns;
  PlaceData(ACodewords);
  LBase := CopyModules;
  LBest := 0;
  LBestPenalty := MaxInt;
  for LMask := 0 to 7 do
  begin
    FModules := Copy(LBase, 0, Length(LBase));
    ApplyMask(LMask);
    DrawFormatBits(LMask);
    LPenalty := Penalty;
    if LPenalty < LBestPenalty then
    begin
      LBestPenalty := LPenalty;
      LBest := LMask;
    end;
  end;

  FModules := Copy(LBase, 0, Length(LBase));
  ApplyMask(LBest);
  DrawFormatBits(LBest);

  Result.Size := FSize;
  SetLength(Result.Cells, FSize * FSize);
  for LMask := 0 to High(FModules) do
    Result.Cells[LMask] := FModules[LMask] <> 0;
end;

function TQrMatrix.At(ACol, ARow: Integer): Boolean;
begin
  if (Size <= 0) or (ACol < 0) or (ARow < 0) or (ACol >= Size) or (ARow >= Size) then
    Exit(False);
  Result := Cells[ARow * Size + ACol];
end;

function TQrMatrix.RowText(ARow: Integer): string;
var
  LCol: Integer;
begin
  Result := '';
  if (Size <= 0) or (ARow < 0) or (ARow >= Size) then
    Exit;
  SetLength(Result, Size);
  for LCol := 0 to Size - 1 do
    if Cells[ARow * Size + LCol] then
      Result[LCol + 1] := '1'
    else
      Result[LCol + 1] := '0';
end;

function PickVersion(AByteLength: Integer): Integer;
var
  LVersion, LNeeded, LCapacity: Integer;
begin
  for LVersion := 1 to QR_MAX_VERSION do
  begin
    LCapacity := DataCodewordCount(LVersion) * 8;
    LNeeded := 4 + CountFieldBits(LVersion) + AByteLength * 8;
    if LNeeded <= LCapacity then
      Exit(LVersion);
  end;
  raise TQrEncodeError.CreateFmt('Payload of %d bytes exceeds the QR capacity of version %d.',
    [AByteLength, QR_MAX_VERSION]);
end;

function BuildCodewords(const AText: string; AVersion: Integer): TArray<Byte>;
var
  LPayload: TBytes;
  LBits: TArray<Boolean>;
  LSpec: TEcBlocks;
  LCapacityBits, LBlockIndex, LIndex, LBitPos, LDataLen, LOffset: Integer;
  LDataBlocks, LEcBlocks: TArray<TArray<Byte>>;
  LBlockSizes: TArray<Integer>;
  LByte: Byte;
  LMaxBlockSize, LOut: Integer;
  LPadding: Integer;

  procedure AddBits(AValue, ACount: Integer);
  var
    K: Integer;
  begin
    for K := ACount - 1 downto 0 do
      LBits[LBitPos + (ACount - 1 - K)] := ((AValue shr K) and 1) <> 0;
    Inc(LBitPos, ACount);
  end;

begin
  LPayload := TEncoding.UTF8.GetBytes(AText);
  LSpec := EC_M[AVersion];
  LCapacityBits := DataCodewordCount(AVersion) * 8;
  SetLength(LBits, LCapacityBits);
  LBitPos := 0;

  AddBits(4, 4);
  AddBits(Length(LPayload), CountFieldBits(AVersion));
  for LIndex := 0 to High(LPayload) do
    AddBits(LPayload[LIndex], 8);

  LPadding := Min(4, LCapacityBits - LBitPos);
  AddBits(0, LPadding);
  while (LBitPos mod 8) <> 0 do
  begin
    LBits[LBitPos] := False;
    Inc(LBitPos);
  end;

  LIndex := 0;
  while LBitPos < LCapacityBits do
  begin
    AddBits(QR_PAD_BYTES[LIndex mod 2], 8);
    Inc(LIndex);
  end;

  SetLength(Result, LCapacityBits div 8);
  for LIndex := 0 to High(Result) do
  begin
    LByte := 0;
    for LOffset := 0 to 7 do
      if LBits[LIndex * 8 + LOffset] then
        LByte := LByte or (1 shl (7 - LOffset));
    Result[LIndex] := LByte;
  end;

  LDataLen := Length(Result);
  SetLength(LDataBlocks, LSpec.Group1Blocks + LSpec.Group2Blocks);
  SetLength(LBlockSizes, Length(LDataBlocks));
  LOffset := 0;
  for LBlockIndex := 0 to LSpec.Group1Blocks - 1 do
  begin
    LBlockSizes[LBlockIndex] := LSpec.Group1Data;
    LDataBlocks[LBlockIndex] := Copy(Result, LOffset, LSpec.Group1Data);
    Inc(LOffset, LSpec.Group1Data);
  end;
  for LBlockIndex := 0 to LSpec.Group2Blocks - 1 do
  begin
    LBlockSizes[LSpec.Group1Blocks + LBlockIndex] := LSpec.Group2Data;
    LDataBlocks[LSpec.Group1Blocks + LBlockIndex] := Copy(Result, LOffset, LSpec.Group2Data);
    Inc(LOffset, LSpec.Group2Data);
  end;
  if LOffset <> LDataLen then
    raise TQrEncodeError.Create('QR block split does not match the data capacity.');

  SetLength(LEcBlocks, Length(LDataBlocks));
  for LBlockIndex := 0 to High(LDataBlocks) do
    LEcBlocks[LBlockIndex] := RsEncode(LDataBlocks[LBlockIndex], LSpec.EcPerBlock);

  SetLength(Result, 0);
  LMaxBlockSize := 0;
  for LBlockIndex := 0 to High(LBlockSizes) do
    LMaxBlockSize := Max(LMaxBlockSize, LBlockSizes[LBlockIndex]);
  SetLength(Result, LDataLen + Length(LEcBlocks) * LSpec.EcPerBlock);
  LOut := 0;
  for LIndex := 0 to LMaxBlockSize - 1 do
    for LBlockIndex := 0 to High(LDataBlocks) do
      if LIndex < Length(LDataBlocks[LBlockIndex]) then
      begin
        Result[LOut] := LDataBlocks[LBlockIndex][LIndex];
        Inc(LOut);
      end;
  for LIndex := 0 to LSpec.EcPerBlock - 1 do
    for LBlockIndex := 0 to High(LEcBlocks) do
    begin
      Result[LOut] := LEcBlocks[LBlockIndex][LIndex];
      Inc(LOut);
    end;
  if LOut <> Length(Result) then
    raise TQrEncodeError.Create('QR interleaving produced an unexpected codeword count.');
end;

function EncodeQrMatrix(const AText: string): TQrMatrix;
var
  LVersion: Integer;
  LBuilder: TQrBuilder;
  LCodewords: TArray<Byte>;
begin
  EnsureGaloisTables;
  LVersion := PickVersion(Length(TEncoding.UTF8.GetBytes(AText)));
  LCodewords := BuildCodewords(AText, LVersion);
  LBuilder := TQrBuilder.Create(LVersion);
  try
    Result := LBuilder.Build(LCodewords);
  finally
    LBuilder.Free;
  end;
end;

initialization
  GfLog[1] := -1;

end.

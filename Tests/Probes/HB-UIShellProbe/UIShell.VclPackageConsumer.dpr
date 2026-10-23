{ ============================================================================
  UIShell.VclPackageConsumer - Public Runtime Package Consumer Probe
  Consumes DeepBaseVCL runtime package (BPL/DCP), executes UIShell public
  control behaviors, and records loaded module path and SHA-256 hash
  with value-equality assertion against frozen manifest.
  ============================================================================ }
program UIShellVclPackageConsumer;

{$APPTYPE CONSOLE}
{$WARN IMPLICIT_STRING_CAST OFF}

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Hash,
  System.JSON,
  System.UITypes,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.HB.Core,
  DeepBase.HB.VirtualList.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.VirtualList,
  DeepBase.VCL.HB.Splitter;

var
  GTotal: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const AId: string; AOk: Boolean; const ADesc: string);
begin
  Inc(GTotal);
  if AOk then
    Writeln('[PASS] ', AId, ' | ', ADesc)
  else
  begin
    Inc(GFailed);
    Writeln('[FAIL] ', AId, ' | ', ADesc);
  end;
  Flush(Output);
end;

function GetExpectedVclHash(const AManifestPath: string): string;
var
  JsonStr: string;
  JsonObj, PkgObj: TJSONObject;
  PkgsArr: TJSONArray;
  I: Integer;
begin
  Result := '';
  if not FileExists(AManifestPath) then
    Exit;
  try
    JsonStr := TFile.ReadAllText(AManifestPath, TEncoding.UTF8);
    JsonObj := TJSONObject.ParseJSONValue(JsonStr) as TJSONObject;
    if JsonObj <> nil then
    try
      PkgsArr := JsonObj.GetValue<TJSONArray>('packages', nil);
      if PkgsArr <> nil then
      begin
        for I := 0 to PkgsArr.Count - 1 do
        begin
          PkgObj := PkgsArr.Items[I] as TJSONObject;
          if (PkgObj <> nil) and SameText(PkgObj.GetValue<string>('name', ''), 'DeepBaseVCL.dpk') then
          begin
            Result := PkgObj.GetValue<string>('bpl_sha256', '');
            Break;
          end;
        end;
      end;
    finally
      JsonObj.Free;
    end;
  except
    on E: Exception do
      Writeln('[WARN] Failed to parse manifest JSON: ', E.Message);
  end;
end;

procedure RunConsumerTests;
var
  HMod: HMODULE;
  ModPathBuf: array[0..MAX_PATH] of Char;
  ModPath: string;
  ModHash: string;
  ExpectedHash: string;
  ManifestPath: string;
  Grid: THbDataGrid;
  VL: THbVirtualList;
  Splitter: THbSplitter;
  DensityH: Integer;
  Contrast: Double;
  I: Integer;
begin
  Writeln('================================================================');
  Writeln(' UIShell.VclPackageConsumer - DeepBaseVCL Runtime Package Consumer');
  Writeln('================================================================');

  // Parse --manifest parameter
  ManifestPath := '';
  for I := 1 to ParamCount do
  begin
    if SameText(Copy(ParamStr(I), 1, 11), '--manifest=') then
      ManifestPath := Copy(ParamStr(I), 12, MaxInt);
  end;
  if ManifestPath = '' then
  begin
    if FileExists('manifest-win64-14pkgs.json') then
      ManifestPath := 'manifest-win64-14pkgs.json'
    else if FileExists(TPath.Combine(ExtractFilePath(ParamStr(0)), 'manifest-win64-14pkgs.json')) then
      ManifestPath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'manifest-win64-14pkgs.json')
    else if FileExists('TestResults\manifest-win64-14pkgs.json') then
      ManifestPath := 'TestResults\manifest-win64-14pkgs.json'
    else if FileExists('ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\evidence\r4e-win64-build\manifest-win64-14pkgs.json') then
      ManifestPath := 'ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\evidence\r4e-win64-build\manifest-win64-14pkgs.json';
  end;

  ExpectedHash := '';
  if ManifestPath <> '' then
    ExpectedHash := GetExpectedVclHash(ManifestPath);

  // 1. Verify DeepBaseVCL package is loaded in process memory
  HMod := GetModuleHandle('DeepBaseVCL.bpl');
  Check('C-PKG-01', HMod <> 0,
    Format('DeepBaseVCL.bpl loaded as dynamic runtime package; ModuleHandle=$%p', [Pointer(HMod)]));

  if HMod <> 0 then
  begin
    FillChar(ModPathBuf, SizeOf(ModPathBuf), 0);
    GetModuleFileName(HMod, ModPathBuf, MAX_PATH);
    ModPath := string(ModPathBuf);
    Check('C-PKG-02', FileExists(ModPath), 'Loaded module physical path verified: ' + ModPath);

    if FileExists(ModPath) then
    begin
      ModHash := THashSHA2.GetHashStringFromFile(ModPath);
      if ExpectedHash <> '' then
        Check('C-PKG-03', SameText(ModHash, ExpectedHash),
          Format('Loaded module SHA-256 (%s) matches expected manifest SHA-256 (%s)', [ModHash, ExpectedHash]))
      else
        Check('C-PKG-03', False,
          Format('Manifest file not found or DeepBaseVCL hash missing to verify against: %s', [ModHash]));
    end;
  end;

  // 2. Consume UIShell Control: THbDataGrid
  Grid := THbDataGrid.Create(nil);
  try
    Grid.RowCount := 15;
    Check('C-GRID-01', Grid.RowCount = 15,
      Format('THbDataGrid consumed from DeepBaseVCL package: RowCount=%d, ColCount=%d',
        [Grid.RowCount, Grid.Columns.Count]));
  finally
    Grid.Free;
  end;

  // 3. Consume UIShell Control: THbVirtualList
  VL := THbVirtualList.Create(nil);
  try
    VL.Density := ldComfort;
    DensityH := VL.RowHeight;
    Check('C-VL-01', DensityH = 72,
      Format('THbVirtualList consumed from DeepBaseVCL package: Density=ldComfort, RowHeight=%d px', [DensityH]));
  finally
    VL.Free;
  end;

  // 4. Consume UIShell Control: THbSplitter
  Splitter := THbSplitter.Create(nil);
  try
    Splitter.MinSectionDIP := 28.0;
    Check('C-SPLIT-01', Splitter.MinSectionDIP = 28.0,
      Format('THbSplitter consumed from DeepBaseVCL package: MinSectionDIP=%.1f DIP clamp', [Splitter.MinSectionDIP]));
  finally
    Splitter.Free;
  end;

  // 5. Consume UIShell Theme Service function
  Contrast := CalculateContrastRatio(TAlphaColors.Black, TAlphaColors.White);
  Check('C-THEME-01', Contrast > 20.0,
    Format('DeepBase.VCL.HB.Theme service consumed from DeepBaseVCL package: Contrast Black/White=%.2f:1', [Contrast]));

  Writeln('');
  Writeln('=== Summary ===');
  Writeln(Format('TOTAL=%d FAIL=%d', [GTotal, GFailed]));
end;

begin
  try
    RunConsumerTests;
  except
    on E: Exception do
    begin
      Writeln('[ERROR] Fatal exception: ', E.ClassName, ': ', E.Message);
      Inc(GFailed);
    end;
  end;
  Halt(GFailed);
end.

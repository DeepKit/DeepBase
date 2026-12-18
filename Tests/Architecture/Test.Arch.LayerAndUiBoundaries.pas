unit Test.Arch.LayerAndUiBoundaries;

{ ============================================================================
  Test.Arch.LayerAndUiBoundaries - Runner, Core Allowlist & UI Adapter Tests
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  System.RegularExpressions,
  DUnitX.TestFramework,
  Test.Arch.PackageBoundaries;

type
  [TestFixture]
  [Category('Architecture')]
  TLayerAndUiBoundaryTests = class(TArchBoundaryBase)
  public
    [Test]
    procedure TestRunner_UsesWin64CompilerOnly;

    [Test]
    procedure RuntimePackages_DoNotContainTestHelperUnits;

    [Test]
    procedure SourceDirectories_DoNotContainDcuArtifacts;

    [Test]
    procedure CoreSource_UiDependenciesAreExplicitlyAllowlisted;

    [Test]
    procedure CoreSource_DbRuntimeDependenciesAreExplicitlyAllowlisted;

    [Test]
    procedure CoreSource_DoesNotDependOnManagerOutsideBootstrap;

    [Test]
    procedure ServicesRegistration_DoesNotStartBackgroundServices;

    [Test]
    procedure DownstreamPrimitives_DoNotDependOnHttpLlmNotifyOrBackgroundThreads;

    [Test]
    procedure UiAdapters_DoNotDependOnManagerConfigDB;

    [Test]
    procedure UiLogListView_UsesLoggerQueryPortOnly;

    [Test]
    procedure UiHotkeyEditor_UsesHotkeyStorageFactoryOnly;

    [Test]
    procedure UiLLMConfigPanels_UseLLMStorageFactoryOnly;

    [Test]
    procedure UiAboutFrames_UseAntiTamperDatabasePortOnly;

    [Test]
    procedure DesignPackages_RegisterControlsOnly_NoRuntimeBootstrap;
  end;

implementation

const
  CORE_UI_DEPENDENCY_ALLOWLIST: array[0..4] of string = (
    'DeepBase.Exception.pas',
    'DeepBase.Export.pas',
    'DeepBase.SingleInstance.pas',
    'DeepBase.SplashScreen.pas',
    'DeepBase.TestHelper.pas'
  );

  CORE_DB_RUNTIME_DEPENDENCY_ALLOWLIST: array[0..8] of string = (
    'DeepBase.Manager.pas',
    'DeepBase.Config.pas',
    'DeepBase.i18n.pas',
    'DeepBase.FormState.pas',
    'DeepBase.MRU.pas',
    'DeepBase.Hotkeys.pas',
    'DeepBase.Theme.pas',
    'DeepBase.Diagnose.pas',
    'DeepBase.Security.pas'
  );

  CORE_MANAGER_DEPENDENCY_ALLOWLIST: array[0..4] of string = (
    'DeepBase.Manager.pas',
    'DeepBase.Manager.Schema.pas',
    'DeepBase.Manager.Operational.pas',
    'DeepBase.Config.pas',
    'DeepBase.Security.pas'
  );

procedure TLayerAndUiBoundaryTests.TestRunner_UsesWin64CompilerOnly;
var
  ScriptText: string;
begin
  ScriptText := ReadRepoFile('Scripts\run_tests.ps1').ToLowerInvariant;

  Assert.IsTrue(TextContainsInsensitive(ScriptText, '$platform = ''win64'''),
    'Scripts\run_tests.ps1 must default to Win64 test platform');
  Assert.IsTrue(TextContainsInsensitive(ScriptText, 'dcc64.exe'),
    'Scripts\run_tests.ps1 must compile tests with dcc64');
  Assert.IsTrue(TextContainsInsensitive(ScriptText, 'dcu\$platform'),
    'Scripts\run_tests.ps1 must write DCUs into a Win64-specific directory');
  Assert.IsTrue(TextContainsInsensitive(ScriptText, 'if ($platform -eq ''win64'')'),
    'Scripts\run_tests.ps1 must explicitly route Win64 builds to dcc64');
end;

procedure TLayerAndUiBoundaryTests.RuntimePackages_DoNotContainTestHelperUnits;
const
  RUNTIME_PACKAGES: array[0..5] of string = (
    'DeepBaseCore.dpk',
    'DeepBaseServices.dpk',
    'DeepBasePersistence.dpk',
    'DeepBaseFeatures.dpk',
    'DeepBaseVCL.dpk',
    'DeepBaseFMX.dpk'
  );
var
  PackagePath, SourceFile, FileNameOnly: string;
  Violations: TStringList;
begin
  Violations := TStringList.Create;
  try
    for PackagePath in RUNTIME_PACKAGES do
      for SourceFile in PackageContainsSourceFiles(PackagePath) do
      begin
        FileNameOnly := ExtractFileName(SourceFile);
        if FileNameOnly.StartsWith('Test.', True) or
           FileNameOnly.Contains('TestHelper') then
          Violations.Add(PackagePath + ': ' + SourceFile);
      end;

    Assert.IsTrue(Violations.Count = 0,
      'Runtime packages must not contain test helper units:' + sLineBreak +
      Violations.Text);
  finally
    Violations.Free;
  end;
end;

procedure TLayerAndUiBoundaryTests.SourceDirectories_DoNotContainDcuArtifacts;
const
  SOURCE_DIRS: array[0..6] of string = (
    'Core', 'Persistence', 'Features', 'Tests', 'VCL', 'FMX', 'ThirdParty'
  );
var
  Root, RelativeDir, FullDir, DcuFile: string;
  Violations: TStringList;
begin
  Root := FindRepoRoot;
  Violations := TStringList.Create;
  try
    for RelativeDir in SOURCE_DIRS do
    begin
      FullDir := TPath.Combine(Root, RelativeDir);
      if not TDirectory.Exists(FullDir) then Continue;
      for DcuFile in TDirectory.GetFiles(FullDir, '*.dcu', TSearchOption.soAllDirectories) do
        Violations.Add(DcuFile);
    end;
    Assert.IsTrue(Violations.Count = 0,
      'Source directories must not contain .dcu artifacts:' + sLineBreak + Violations.Text);
  finally
    Violations.Free;
  end;
end;

procedure TLayerAndUiBoundaryTests.CoreSource_UiDependenciesAreExplicitlyAllowlisted;
var
  FilePath, FileNameOnly, Line, TrimmedLine: string;
  Lines: TArray<string>;
  Allowlist: TDictionary<string, Boolean>;
  Violations: TStringList;
begin
  Allowlist := TDictionary<string, Boolean>.Create;
  Violations := TStringList.Create;
  try
    for FileNameOnly in CORE_UI_DEPENDENCY_ALLOWLIST do
      Allowlist.AddOrSetValue(FileNameOnly.ToLowerInvariant, True);

    for FilePath in PackageContainsSourceFiles('DeepBaseCore.dpk') do
    begin
      Assert.IsTrue(TFile.Exists(FilePath), 'Missing source file: ' + FilePath);
      FileNameOnly := ExtractFileName(FilePath);
      if Allowlist.ContainsKey(FileNameOnly.ToLowerInvariant) then Continue;
      Lines := ReadTextFileLinesWithFallback(FilePath);
      for Line in Lines do
      begin
        TrimmedLine := Line.TrimLeft;
        if TrimmedLine.StartsWith('Vcl.', True) or
           TrimmedLine.StartsWith('FMX.', True) or
           TrimmedLine.StartsWith('DesignIntf', True) or
           TrimmedLine.StartsWith('DesignEditors', True) then
          Violations.Add(FileNameOnly + ': ' + TrimmedLine);
      end;
    end;
    Assert.IsTrue(Violations.Count = 0,
      'Unexpected Core UI dependencies outside allowlist:' + sLineBreak + Violations.Text);
  finally
    Violations.Free;
    Allowlist.Free;
  end;
end;

procedure TLayerAndUiBoundaryTests.CoreSource_DbRuntimeDependenciesAreExplicitlyAllowlisted;
var
  FilePath, FileNameOnly, SourceText: string;
  Allowlist: TDictionary<string, Boolean>;
  Violations: TStringList;
begin
  Allowlist := TDictionary<string, Boolean>.Create;
  Violations := TStringList.Create;
  try
    for FileNameOnly in CORE_DB_RUNTIME_DEPENDENCY_ALLOWLIST do
      Allowlist.AddOrSetValue(FileNameOnly.ToLowerInvariant, True);

    for FilePath in PackageContainsSourceFiles('DeepBaseCore.dpk') do
    begin
      Assert.IsTrue(TFile.Exists(FilePath), 'Missing source file: ' + FilePath);
      FileNameOnly := ExtractFileName(FilePath);
      if Allowlist.ContainsKey(FileNameOnly.ToLowerInvariant) then Continue;
      SourceText := StripPascalComments(ReadTextFileWithFallback(FilePath)).ToLowerInvariant;
      if SourceText.Contains('firedac.') or SourceText.Contains('tfdconnection') or
         SourceText.Contains('tfdquery') or SourceText.Contains('data.db') then
        Violations.Add(FileNameOnly);
    end;
    Assert.IsTrue(Violations.Count = 0,
      'DeepBaseCore.dpk units must not depend on FireDAC/Data.DB:' + sLineBreak + Violations.Text);
  finally
    Violations.Free;
    Allowlist.Free;
  end;
end;

procedure TLayerAndUiBoundaryTests.CoreSource_DoesNotDependOnManagerOutsideBootstrap;
var
  FilePath, FileNameOnly, SourceText: string;
  Allowlist: TDictionary<string, Boolean>;
  Violations: TStringList;
begin
  Allowlist := TDictionary<string, Boolean>.Create;
  Violations := TStringList.Create;
  try
    for FileNameOnly in CORE_MANAGER_DEPENDENCY_ALLOWLIST do
      Allowlist.AddOrSetValue(FileNameOnly.ToLowerInvariant, True);

    for FilePath in PackageContainsSourceFiles('DeepBaseCore.dpk') do
    begin
      Assert.IsTrue(TFile.Exists(FilePath), 'Missing source file: ' + FilePath);
      FileNameOnly := ExtractFileName(FilePath);
      if Allowlist.ContainsKey(FileNameOnly.ToLowerInvariant) then Continue;
      SourceText := StripPascalComments(ReadTextFileWithFallback(FilePath)).ToLowerInvariant;
      if SourceText.Contains('deepbase.manager') then
        Violations.Add(FileNameOnly);
    end;
    Assert.IsTrue(Violations.Count = 0,
      'DeepBaseCore.dpk units must not depend on DeepBase.Manager:' + sLineBreak + Violations.Text);
  finally
    Violations.Free;
    Allowlist.Free;
  end;
end;

procedure TLayerAndUiBoundaryTests.ServicesRegistration_DoesNotStartBackgroundServices;
var
  SourceText, RegisterBody: string;
begin
  SourceText := StripPascalComments(
    ReadRepoFile('Core\DeepBase.Services.Registration.pas')).ToLowerInvariant;
  RegisterBody := ExtractRoutineText(SourceText, 'RegisterFrameworkServices');
  AssertTextDoesNotContainAny(RegisterBody, 'RegisterFrameworkServices body',
    ['.start', 'tthread.create', 'ttask.run', 'scheduler.start',
     'workerqueue.start', 'eventbus.start']);
end;

procedure TLayerAndUiBoundaryTests.DownstreamPrimitives_DoNotDependOnHttpLlmNotifyOrBackgroundThreads;
const
  PRIMITIVE_UNITS: array[0..5] of string = (
    'Core\DeepBase.AppLifecycle.pas',
    'Persistence\DeepBase.DB.AutoRefreshConfig.pas',
    'Persistence\DeepBase.DB.Factory.pas',
    'Persistence\DeepBase.DB.JobQueue.pas',
    'Persistence\DeepBase.DB.Migrations.pas',
    'Persistence\DeepBase.DB.StatusMachine.pas'
  );
var
  RelativePath, SourceText: string;
begin
  for RelativePath in PRIMITIVE_UNITS do
  begin
    SourceText := StripPascalComments(ReadRepoFile(RelativePath)).ToLowerInvariant;
    AssertTextDoesNotContainAny(SourceText, RelativePath,
      ['DeepBase.llm', 'DeepBase.httpserver', 'idhttp', 'system.net.httpclient',
       'tfdeventalerter', ' pg_notify', ' notify ', ' listen ',
       'createthread', 'tthread.createanonymousthread']);
  end;
end;

procedure TLayerAndUiBoundaryTests.UiAdapters_DoNotDependOnManagerConfigDB;
const
  UI_DIRS: array[0..1] of string = ('VCL', 'FMX');
var
  Root, RelativeDir, FullDir, FilePath, SourceText: string;
  Violations: TStringList;
begin
  Root := FindRepoRoot;
  Violations := TStringList.Create;
  try
    for RelativeDir in UI_DIRS do
    begin
      FullDir := TPath.Combine(Root, RelativeDir);
      if not TDirectory.Exists(FullDir) then Continue;
      for FilePath in TDirectory.GetFiles(FullDir, '*.pas', TSearchOption.soAllDirectories) do
      begin
        if not ExtractFileName(FilePath).StartsWith('DeepBase.', True) then Continue;
        SourceText := StripPascalComments(ReadTextFileWithFallback(FilePath)).ToLowerInvariant;
        if TRegEx.IsMatch(SourceText, '\bDeepBase\.manager\.DeepBase\.configdb\b', [roIgnoreCase]) or
           TRegEx.IsMatch(SourceText, '\bDeepBase\.configdb\b', [roIgnoreCase]) then
          Violations.Add(FilePath);
      end;
    end;
    Assert.IsTrue(Violations.Count = 0,
      'UI adapters must not directly access DeepBase.Manager.DeepBase.ConfigDB:' + sLineBreak + Violations.Text);
  finally
    Violations.Free;
  end;
end;

procedure TLayerAndUiBoundaryTests.UiLogListView_UsesLoggerQueryPortOnly;
const
  FILES: array[0..1] of string = (
    'VCL\DeepBase.VCL.LogListView.pas',
    'FMX\DeepBase.FMX.LogListView.pas'
  );
var
  RelativePath, SourceText: string;
begin
  for RelativePath in FILES do
  begin
    SourceText := StripPascalComments(ReadRepoFile(RelativePath)).ToLowerInvariant;
    Assert.IsTrue(SourceText.Contains('readrecentlogs') and
                  SourceText.Contains('clearlogs') and
                  SourceText.Contains('message'),
      RelativePath + ' must keep stable projection for log viewer columns');
    AssertTextDoesNotContainAny(SourceText, RelativePath,
      ['firedac.', 'tfDconnection', 'tfDquery', 'tfDcommand', 'data.db',
       'deepbase.manager.deepbase.configdb', 'delete from logs']);
  end;
end;

procedure TLayerAndUiBoundaryTests.UiHotkeyEditor_UsesHotkeyStorageFactoryOnly;
var
  SourceText: string;
begin
  SourceText := StripPascalComments(
    ReadRepoFile('FMX\DeepBase.FMX.HotkeyEditor.pas')).ToLowerInvariant;
  Assert.IsTrue(SourceText.Contains('tdeepbasehotkeys.create(fconnection)'),
    'FMX hotkey editor must keep using the Core hotkey storage factory bridge.');
  AssertTextDoesNotContainAny(SourceText, 'FMX\DeepBase.FMX.HotkeyEditor.pas',
    ['firedac.', 'tfdconnection', 'tfdquery', 'tfdcommand', 'data.db']);
end;

procedure TLayerAndUiBoundaryTests.UiLLMConfigPanels_UseLLMStorageFactoryOnly;
var
  SourceText: string;
begin
  SourceText := StripPascalComments(
    ReadRepoFile('VCL\DeepBase.VCL.LLMSettingsFrame.pas')).ToLowerInvariant;
  Assert.IsTrue(SourceText.Contains('deepbase.llm.client') and
    SourceText.Contains('deepbase.llm.service'),
    'VCL\DeepBase.VCL.LLMSettingsFrame.pas must use DeepBase.LLM.Client/Service ports.');
  AssertTextDoesNotContainAny(SourceText, 'VCL\DeepBase.VCL.LLMSettingsFrame.pas',
    ['firedac.', 'tfdconnection', 'tfdquery', 'tfdcommand', 'data.db']);
end;

procedure TLayerAndUiBoundaryTests.UiAboutFrames_UseAntiTamperDatabasePortOnly;
const
  FILES: array[0..1] of string = (
    'VCL\DeepBase.VCL.AboutFrame.pas',
    'FMX\DeepBase.FMX.AboutFrame.pas'
  );
var
  RelativePath, SourceText: string;
begin
  for RelativePath in FILES do
  begin
    SourceText := StripPascalComments(ReadRepoFile(RelativePath)).ToLowerInvariant;
    Assert.IsTrue(SourceText.Contains('loadsecureimagebytesfromdatabase'),
      RelativePath + ' must delegate secure image loading behind AntiTamper.');
    AssertTextDoesNotContainAny(SourceText, RelativePath,
      ['firedac.', 'tfdconnection', 'tfdquery', 'tfdtable', 'tfdcommand', 'data.db']);
  end;
end;

procedure TLayerAndUiBoundaryTests.DesignPackages_RegisterControlsOnly_NoRuntimeBootstrap;
var
  VclDclRawText, FmxDclRawText, VclDclText, FmxDclText: string;
  VclControlsText, FmxControlsText, RegisterBody: string;
begin
  VclDclRawText := ReadRepoFile('dclDeepBaseVCL.dpk').ToLowerInvariant;
  FmxDclRawText := ReadRepoFile('dclDeepBaseFMX.dpk').ToLowerInvariant;
  VclDclText := StripPascalComments(VclDclRawText).ToLowerInvariant;
  FmxDclText := StripPascalComments(FmxDclRawText).ToLowerInvariant;

  Assert.IsTrue(VclDclRawText.Contains('{$designonly}'), 'dclDeepBaseVCL.dpk must remain design-only');
  Assert.IsTrue(FmxDclRawText.Contains('{$designonly}'), 'dclDeepBaseFMX.dpk must remain design-only');
  Assert.IsTrue(TextContainsInsensitive(VclDclText, 'DeepBase.VCL.Controls in ''VCL\DeepBase.VCL.Controls.pas'''),
    'dclDeepBaseVCL.dpk should only register controls through DeepBase.VCL.Controls');
  Assert.IsTrue(TextContainsInsensitive(FmxDclText, 'DeepBase.FMX.Controls in ''FMX\DeepBase.FMX.Controls.pas'''),
    'dclDeepBaseFMX.dpk should only register controls through DeepBase.FMX.Controls');

  VclControlsText := StripPascalComments(ReadRepoFile('VCL\DeepBase.VCL.Controls.pas')).ToLowerInvariant;
  RegisterBody := ExtractRoutineText(VclControlsText, 'Register');
  AssertTextDoesNotContainAny(RegisterBody, 'DeepBase.VCL.Controls.Register body',
    ['initialize', '.start', 'runtimecontext', 'createanonymousthread',
     'tthread.create', 'ttask.run', 'scheduler.start', 'workerqueue.start', 'eventbus.start']);

  FmxControlsText := StripPascalComments(ReadRepoFile('FMX\DeepBase.FMX.Controls.pas')).ToLowerInvariant;
  RegisterBody := ExtractRoutineText(FmxControlsText, 'Register');
  AssertTextDoesNotContainAny(RegisterBody, 'DeepBase.FMX.Controls.Register body',
    ['initialize', '.start', 'runtimecontext', 'createanonymousthread',
     'tthread.create', 'ttask.run', 'scheduler.start', 'workerqueue.start', 'eventbus.start']);
end;

initialization
  TDUnitX.RegisterTestFixture(TLayerAndUiBoundaryTests);

end.

{ ============================================================================
  Test.Arch.PackageBoundaries - Package boundary architecture tests

  These tests make package boundaries executable. They intentionally inspect
  .dpk and source files instead of relying on documentation claims.
  ============================================================================ }

unit Test.Arch.PackageBoundaries;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  System.RegularExpressions,
  DUnitX.TestFramework;

type
  TArchBoundaryBase = class
  protected
    function FindRepoRoot: string;
    function ReadTextFileWithFallback(const FilePath: string): string;
    function ReadTextFileLinesWithFallback(const FilePath: string): TArray<string>;
    function TextContainsInsensitive(const Text, Needle: string): Boolean;
    function ReadRepoFile(const RelativePath: string): string;
    function PackageContainsSourceFiles(const RelativePackagePath: string): TArray<string>;
    function StripPascalComments(const Text: string): string;
    function ExtractRoutineText(const Text, RoutineName: string): string;
    procedure AssertTextDoesNotContainAny(const Text, Subject: string;
      const Forbidden: array of string);
  end;

  [TestFixture]
  [Category('Architecture')]
  TPackageBoundaryTests = class(TArchBoundaryBase)
  public
    [Test]
    procedure CorePackage_DoesNotRequireUiOrDesignPackages;

    [Test]
    procedure CorePackage_DoesNotContainUiUnits;

    [Test]
    procedure CorePackage_DoesNotContainOptionalFeatureUnits;

    [Test]
    procedure ServicesPackage_DoesNotRequireUiOrDesignPackages;

    [Test]
    [Category('Architecture.KnownDebt')]
    procedure ServicesPackage_TracksKnownBoundaryViolations;

    [Test]
    procedure ServicesProject_DoesNotReferenceUiOrDbRuntime;

    [Test]
    procedure FeaturesMetaPackage_RequiresSubPackages;

    [Test]
    procedure FeaturesMetaPackage_ContainsIntentClarificationSubpackage;

    [Test]
    procedure FeaturesSource_OptionalFeatureImplementationsLiveUnderFeatures;

    [Test]
    procedure PersistencePackage_ExposesSQLiteAndPostgreSQLRuntime;

    [Test]
    procedure PersistenceSource_DatabaseImplementationsLiveUnderPersistence;

    [Test]
    procedure LayerScript_TracksFireDacOutsidePersistenceDebt;
  end;

implementation

function TArchBoundaryBase.FindRepoRoot: string;
var
  Dir: string;
begin
  Dir := ExtractFilePath(ParamStr(0));
  while Dir <> '' do
  begin
    if TFile.Exists(TPath.Combine(Dir, 'DeepBaseCore.dpk')) and
       TFile.Exists(TPath.Combine(Dir, 'tasks.md')) then
      Exit(Dir);

    if TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(Dir)) = '' then
      Break;

    Dir := IncludeTrailingPathDelimiter(
      TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(Dir)));
  end;

  Assert.Fail('Could not locate DeepBase repository root from ' + ParamStr(0));
  Result := '';
end;

function TArchBoundaryBase.ReadRepoFile(const RelativePath: string): string;
var
  FilePath: string;
begin
  FilePath := TPath.Combine(FindRepoRoot, RelativePath);
  Assert.IsTrue(TFile.Exists(FilePath), 'Missing file: ' + FilePath);
  Result := ReadTextFileWithFallback(FilePath);
end;

function TArchBoundaryBase.ReadTextFileWithFallback(
  const FilePath: string): string;
begin
  try
    Exit(TFile.ReadAllText(FilePath, TEncoding.UTF8));
  except
    on EEncodingError do
      ;
    on EArgumentException do
      ;
  end;

  try
    Exit(TFile.ReadAllText(FilePath, TEncoding.Default));
  except
    on EEncodingError do
      ;
    on EArgumentException do
      ;
  end;

  Result := TFile.ReadAllText(FilePath);
end;

function TArchBoundaryBase.ReadTextFileLinesWithFallback(
  const FilePath: string): TArray<string>;
var
  Normalized: string;
begin
  Normalized := ReadTextFileWithFallback(FilePath)
    .Replace(#13#10, #10)
    .Replace(#13, #10);
  Result := Normalized.Split([#10]);
end;

function TArchBoundaryBase.TextContainsInsensitive(const Text,
  Needle: string): Boolean;
begin
  Result := Text.ToLowerInvariant.Contains(Needle.ToLowerInvariant);
end;

function TArchBoundaryBase.PackageContainsSourceFiles(
  const RelativePackagePath: string): TArray<string>;
var
  Root: string;
  DpkText: string;
  Matches: TMatchCollection;
  Match: TMatch;
  RelativeSourcePath: string;
  SourceFilePath: string;
  Items: TList<string>;
begin
  Root := FindRepoRoot;
  DpkText := ReadRepoFile(RelativePackagePath);
  Matches := TRegEx.Matches(DpkText, '\bin\s+''([^'']+\.pas)''',
    [roIgnoreCase]);
  Items := TList<string>.Create;
  try
    for Match in Matches do
    begin
      RelativeSourcePath := Match.Groups[1].Value;
      SourceFilePath := TPath.Combine(Root,
        RelativeSourcePath.Replace('\', PathDelim));
      Items.Add(SourceFilePath);
    end;
    Result := Items.ToArray;
  finally
    Items.Free;
  end;
end;

function TArchBoundaryBase.StripPascalComments(const Text: string): string;
var
  Builder: TStringBuilder;
  I: Integer;
  Ch: Char;
  NextCh: Char;
  InBraceComment: Boolean;
  InParenStarComment: Boolean;
  InLineComment: Boolean;
begin
  Builder := TStringBuilder.Create;
  try
    I := 1;
    InBraceComment := False;
    InParenStarComment := False;
    InLineComment := False;

    while I <= Length(Text) do
    begin
      Ch := Text[I];
      if I < Length(Text) then
        NextCh := Text[I + 1]
      else
        NextCh := #0;

      if InLineComment then
      begin
        if CharInSet(Ch, [#10, #13]) then
        begin
          InLineComment := False;
          Builder.Append(Ch);
        end;
        Inc(I);
        Continue;
      end;

      if InBraceComment then
      begin
        if Ch = '}' then
          InBraceComment := False
        else if CharInSet(Ch, [#10, #13]) then
          Builder.Append(Ch);
        Inc(I);
        Continue;
      end;

      if InParenStarComment then
      begin
        if (Ch = '*') and (NextCh = ')') then
        begin
          InParenStarComment := False;
          Inc(I, 2);
          Continue;
        end;

        if CharInSet(Ch, [#10, #13]) then
          Builder.Append(Ch);
        Inc(I);
        Continue;
      end;

      if (Ch = '/') and (NextCh = '/') then
      begin
        InLineComment := True;
        Inc(I, 2);
        Continue;
      end;

      if Ch = '{' then
      begin
        InBraceComment := True;
        Inc(I);
        Continue;
      end;

      if (Ch = '(') and (NextCh = '*') then
      begin
        InParenStarComment := True;
        Inc(I, 2);
        Continue;
      end;

      Builder.Append(Ch);
      Inc(I);
    end;

    Result := Builder.ToString;
  finally
    Builder.Free;
  end;
end;

function TArchBoundaryBase.ExtractRoutineText(const Text,
  RoutineName: string): string;
var
  LowerText: string;
  Marker: string;
  ImplementationPos: Integer;
  StartPos: Integer;
  EndPos: Integer;
begin
  LowerText := Text.ToLowerInvariant;
  Marker := 'procedure ' + RoutineName.ToLowerInvariant;
  ImplementationPos := Pos('implementation', LowerText);
  Assert.IsTrue(ImplementationPos > 0,
    'Could not locate implementation section');

  StartPos := Pos(Marker, Copy(LowerText, ImplementationPos, MaxInt));
  Assert.IsTrue(StartPos > 0, 'Could not locate routine: ' + RoutineName);
  StartPos := ImplementationPos + StartPos - 1;

  EndPos := Pos('procedure ', Copy(LowerText, StartPos + Length(Marker),
    MaxInt));
  if EndPos > 0 then
    Result := Copy(Text, StartPos, Length(Marker) + EndPos - 2)
  else
    Result := Copy(Text, StartPos, MaxInt);
end;

procedure TArchBoundaryBase.AssertTextDoesNotContainAny(const Text,
  Subject: string; const Forbidden: array of string);
var
  LowerText: string;
  Item: string;
begin
  LowerText := Text.ToLowerInvariant;
  for Item in Forbidden do
    Assert.IsFalse(LowerText.Contains(Item.ToLowerInvariant),
      Format('%s must not contain "%s"', [Subject, Item]));
end;

procedure TPackageBoundaryTests.CorePackage_DoesNotRequireUiOrDesignPackages;
var
  DpkText: string;
begin
  DpkText := ReadRepoFile('DeepBaseCore.dpk').ToLowerInvariant;

  AssertTextDoesNotContainAny(DpkText, 'DeepBaseCore.dpk requires section',
    [' vcl,', ' vcl;', ' fmx,', ' fmx;', ' designide,', ' designide;',
     ' firedac,', ' firedac;', ' firedaccommondriver,',
     ' firedaccommondriver;', ' firedacsqlitedriver,',
     ' firedacsqlitedriver;', ' dbrtl,', ' dbrtl;']);
end;

procedure TPackageBoundaryTests.CorePackage_DoesNotContainUiUnits;
var
  DpkText: string;
begin
  DpkText := ReadRepoFile('DeepBaseCore.dpk');

  AssertTextDoesNotContainAny(DpkText, 'DeepBaseCore.dpk contains section',
    ['VCL\', 'FMX\', 'DeepBase.VCL.', 'DeepBase.FMX.']);
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Manager'),
    'DeepBaseCore.dpk must contain DeepBase.Manager');
end;

procedure TPackageBoundaryTests.CorePackage_DoesNotContainOptionalFeatureUnits;
var
  DpkText: string;
begin
  DpkText := ReadRepoFile('DeepBaseCore.dpk').ToLowerInvariant;

  AssertTextDoesNotContainAny(DpkText, 'DeepBaseCore.dpk contains section',
    ['DeepBase.llm.', 'DeepBase.updater', 'DeepBase.autoupdate',
     'DeepBase.antitamper', 'DeepBase.unlock']);
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Protection'),
    'DeepBaseCore.dpk keeps DeepBase.Protection as the core sensitive-data primitive');
end;

procedure TPackageBoundaryTests.ServicesPackage_DoesNotRequireUiOrDesignPackages;
var
  DpkText: string;
begin
  DpkText := ReadRepoFile('DeepBaseServices.dpk').ToLowerInvariant;

  AssertTextDoesNotContainAny(DpkText, 'DeepBaseServices.dpk requires section',
    [' fmx,', ' fmx;', ' designide,', ' designide;']);
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Services.Registration'),
    'DeepBaseServices.dpk must include Services.Registration');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Services.Crypto'),
    'DeepBaseServices.dpk must include Services.Crypto');
end;

procedure TPackageBoundaryTests.ServicesPackage_TracksKnownBoundaryViolations;
// BASIC-001/004: Services package previously violated L1 purity by requiring
// UI and database runtime packages. Keep this regression guard so those
// dependencies do not silently return.
var
  DpkText: string;
begin
  DpkText := ReadRepoFile('DeepBaseServices.dpk').ToLowerInvariant;

  Assert.IsFalse(TextContainsInsensitive(DpkText, 'vcl'),
    'DeepBaseServices.dpk must not regress to requiring VCL.');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'dbrtl'),
    'DeepBaseServices.dpk must not regress to requiring DBRTL.');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'firedac'),
    'DeepBaseServices.dpk must not regress to requiring FireDAC.');

  // These MUST remain forbidden even with current debt:
  AssertTextDoesNotContainAny(DpkText, 'DeepBaseServices.dpk contains section',
    ['features\']);
end;

procedure TPackageBoundaryTests.ServicesProject_DoesNotReferenceUiOrDbRuntime;
var
  DprojText: string;
begin
  DprojText := ReadRepoFile('DeepBaseServices.dproj').ToLowerInvariant;

  AssertTextDoesNotContainAny(DprojText, 'DeepBaseServices.dproj',
    ['<frameworktype>vcl</frameworktype>',
     '<dccreference include="vcl.dcp"',
     '<dccreference include="dbrtl.dcp"',
     '<dccreference include="firedac.dcp"',
     '<dccreference include="firedaccommondriver.dcp"',
     '<dccreference include="firedacsqlitedriver.dcp"',
     '<dccreference include="firedacpgdriver.dcp"',
     'core\deepbase.singleinstance.pas',
     'core\deepbase.feedback.pas',
     'core\deepbase.net.pas',
     'core\deepbase.orm.pas']);

  Assert.IsTrue(TextContainsInsensitive(DprojText,
    'Core\DeepBase.Security.SecretStore.pas'),
    'DeepBaseServices.dproj must stay aligned with DeepBaseServices.dpk');
end;

procedure TPackageBoundaryTests.FeaturesMetaPackage_RequiresSubPackages;
var
  DpkText: string;
begin
  DpkText := ReadRepoFile('DeepBaseFeatures.dpk').ToLowerInvariant;
  // DeepBaseFeatures is now a meta-package: requires sub-packages, no contains.
  AssertTextDoesNotContainAny(DpkText, 'DeepBaseFeatures.dpk requires section',
    [' vcl,', ' vcl;', ' fmx,', ' fmx;', ' designide,', ' designide;']);
  AssertTextDoesNotContainAny(DpkText, 'DeepBaseFeatures.dpk package boundary',
    [' dbrtl,', ' dbrtl;', 'firedac', 'firedaccommondriver',
     'deepbasepersistence', 'persistence\']);
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBaseCore'),
    'DeepBaseFeatures.dpk must require DeepBaseCore');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBaseLLM'),
    'DeepBaseFeatures.dpk must require DeepBaseLLM');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBaseIntentClarification'),
    'DeepBaseFeatures.dpk must require DeepBaseIntentClarification');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBaseBrowser'),
    'DeepBaseFeatures.dpk must require DeepBaseBrowser');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBaseCommerce'),
    'DeepBaseFeatures.dpk must require DeepBaseCommerce');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBaseInference'),
    'DeepBaseFeatures.dpk must require DeepBaseInference');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBaseSpeechCore'),
    'DeepBaseFeatures.dpk must require DeepBaseSpeechCore');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBasePlatform'),
    'DeepBaseFeatures.dpk must require DeepBasePlatform');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBaseDataPlatform'),
    'DeepBaseFeatures.dpk must require DeepBaseDataPlatform');
  // Meta-package should NOT contain any units directly
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'contains'),
    'DeepBaseFeatures.dpk meta-package must not contain units directly');
end;

procedure TPackageBoundaryTests.FeaturesMetaPackage_ContainsIntentClarificationSubpackage;
var
  DpkText: string;
  IcDpkText: string;
begin
  DpkText := ReadRepoFile('DeepBaseFeatures.dpk').ToLowerInvariant;
  // Features meta-package requires DeepBaseIntentClarification as sub-package
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBaseIntentClarification'),
    'DeepBaseFeatures.dpk must require DeepBaseIntentClarification sub-package');
  // IC Storage must stay in DeepBaseIntentClarification (or Persistence), not in Features
  Assert.IsFalse(TextContainsInsensitive(DpkText,
    'Features\DeepBase.IntentClarification.Storage.pas'),
    'IntentClarification FireDAC storage must stay in sub-package, not Features.');
  // Verify DeepBaseIntentClarification.dpk contains Phase 2 units
  IcDpkText := ReadRepoFile('DeepBaseIntentClarification.dpk').ToLowerInvariant;
  Assert.IsTrue(TextContainsInsensitive(IcDpkText, 'DeepBase.IntentClarification.Engine'),
    'DeepBaseIntentClarification.dpk must contain Engine unit');
  Assert.IsTrue(TextContainsInsensitive(IcDpkText, 'DeepBase.IntentClarification.IoC'),
    'DeepBaseIntentClarification.dpk must contain IoC unit');
  Assert.IsTrue(TextContainsInsensitive(IcDpkText, 'DeepBase.IntentClarification.Registration'),
    'DeepBaseIntentClarification.dpk must contain Registration');
  Assert.IsFalse(TextContainsInsensitive(IcDpkText,
    'DeepBase.IntentClarification.Storage.pas'),
    'IntentClarification FireDAC storage must NOT be in IC sub-package');
end;

procedure TPackageBoundaryTests.FeaturesSource_OptionalFeatureImplementationsLiveUnderFeatures;
const
  MOVED_FEATURE_UNITS: array[0..9] of string = (
    'DeepBase.Net.pas',
    'DeepBase.LLM.Types.pas',
    'DeepBase.LLM.Client.pas',
    'DeepBase.LLM.HTTP.pas',
    'DeepBase.LLM.Config.pas',
    'DeepBase.LLM.Service.pas',
    'DeepBase.Updater.pas',
    'DeepBase.AutoUpdate.pas',
    'DeepBase.AntiTamper.pas',
    'DeepBase.Unlock.pas'
  );
var
  Root: string;
  UnitFile: string;
begin
  Root := FindRepoRoot;

  for UnitFile in MOVED_FEATURE_UNITS do
  begin
    Assert.IsFalse(TFile.Exists(TPath.Combine(TPath.Combine(Root, 'Core'), UnitFile)),
      UnitFile + ' must not remain under Core');
    Assert.IsTrue(TFile.Exists(TPath.Combine(TPath.Combine(Root, 'Features'), UnitFile)),
      UnitFile + ' must live under Features');
  end;
end;

procedure TPackageBoundaryTests.PersistencePackage_ExposesSQLiteAndPostgreSQLRuntime;
var
  DpkText: string;
begin
  DpkText := ReadRepoFile('DeepBasePersistence.dpk').ToLowerInvariant;

  AssertTextDoesNotContainAny(DpkText, 'DeepBasePersistence.dpk requires section',
    [' vcl,', ' vcl;', ' fmx,', ' fmx;', ' designide,', ' designide;']);
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'FireDACSqliteDriver'),
    'DeepBasePersistence.dpk must require FireDAC SQLite driver');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'FireDACPGDriver'),
    'DeepBasePersistence.dpk must require FireDAC PostgreSQL driver');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.DB.Pool'),
    'DeepBasePersistence.dpk must contain DeepBase.DB.Pool');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.DB.Pool.pas'),
    'DeepBasePersistence.dpk must source DeepBase.DB.Pool from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.DB.Pool.pas'),
    'DeepBasePersistence.dpk must not source DeepBase.DB.Pool from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.DB.ConnectionPool'),
    'DeepBasePersistence.dpk must contain legacy DeepBase.DB.ConnectionPool');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.DB.ConnectionPool.pas'),
    'DeepBasePersistence.dpk must source DeepBase.DB.ConnectionPool from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.DB.ConnectionPool.pas'),
    'DeepBasePersistence.dpk must not source DeepBase.DB.ConnectionPool from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.SQLLogger'),
    'DeepBasePersistence.dpk must contain DeepBase.SQLLogger');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.SQLLogger.pas'),
    'DeepBasePersistence.dpk must source DeepBase.SQLLogger from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.SQLLogger.pas'),
    'DeepBasePersistence.dpk must not source DeepBase.SQLLogger from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.DB.DoQry'),
    'DeepBasePersistence.dpk must contain DeepBase.DB.DoQry');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.DB.DoQry.pas'),
    'DeepBasePersistence.dpk must source DeepBase.DB.DoQry from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.DB.DoQry.pas'),
    'DeepBasePersistence.dpk must not source DeepBase.DB.DoQry from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.DB.AutoRefreshConfig'),
    'DeepBasePersistence.dpk must contain DeepBase.DB.AutoRefreshConfig');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.FormState.FireDAC'),
    'DeepBasePersistence.dpk must contain FormState FireDAC adapter');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.Persistence.FormState.FireDAC.pas'),
    'DeepBasePersistence.dpk must source FormState FireDAC adapter from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.Persistence.FormState.FireDAC.pas'),
    'DeepBasePersistence.dpk must not source FormState FireDAC adapter from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.MRU.FireDAC'),
    'DeepBasePersistence.dpk must contain MRU FireDAC adapter');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.Persistence.MRU.FireDAC.pas'),
    'DeepBasePersistence.dpk must source MRU FireDAC adapter from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.Persistence.MRU.FireDAC.pas'),
    'DeepBasePersistence.dpk must not source MRU FireDAC adapter from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.Hotkeys.FireDAC'),
    'DeepBasePersistence.dpk must contain Hotkeys FireDAC adapter');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.Persistence.Hotkeys.FireDAC.pas'),
    'DeepBasePersistence.dpk must source Hotkeys FireDAC adapter from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.Persistence.Hotkeys.FireDAC.pas'),
    'DeepBasePersistence.dpk must not source Hotkeys FireDAC adapter from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.I18n.FireDAC'),
    'DeepBasePersistence.dpk must contain i18n FireDAC adapter');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.Persistence.I18n.FireDAC.pas'),
    'DeepBasePersistence.dpk must source i18n FireDAC adapter from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.Persistence.I18n.FireDAC.pas'),
    'DeepBasePersistence.dpk must not source i18n FireDAC adapter from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.Config.FireDAC'),
    'DeepBasePersistence.dpk must contain Config FireDAC adapter');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.Persistence.Config.FireDAC.pas'),
    'DeepBasePersistence.dpk must source Config FireDAC adapter from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.Persistence.Config.FireDAC.pas'),
    'DeepBasePersistence.dpk must not source Config FireDAC adapter from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.Logging.FireDAC'),
    'DeepBasePersistence.dpk must contain Logging FireDAC adapter');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.Persistence.Logging.FireDAC.pas'),
    'DeepBasePersistence.dpk must source Logging FireDAC adapter from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.Persistence.Logging.FireDAC.pas'),
    'DeepBasePersistence.dpk must not source Logging FireDAC adapter from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.Protection.FireDAC'),
    'DeepBasePersistence.dpk must contain Protection FireDAC adapter');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.Persistence.Protection.FireDAC.pas'),
    'DeepBasePersistence.dpk must source Protection FireDAC adapter from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.Persistence.Protection.FireDAC.pas'),
    'DeepBasePersistence.dpk must not source Protection FireDAC adapter from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.Theme.FireDAC'),
    'DeepBasePersistence.dpk must contain Theme FireDAC adapter');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.Persistence.Theme.FireDAC.pas'),
    'DeepBasePersistence.dpk must source Theme FireDAC adapter from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.Persistence.Theme.FireDAC.pas'),
    'DeepBasePersistence.dpk must not source Theme FireDAC adapter from Core');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.RuntimeRegistration'),
    'DeepBasePersistence.dpk must contain Persistence runtime registration helper');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.Persistence.RuntimeRegistration.pas'),
    'DeepBasePersistence.dpk must source runtime registration helper from Persistence');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'Core\DeepBase.Persistence.RuntimeRegistration.pas'),
    'DeepBasePersistence.dpk must not source runtime registration helper from Core');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'DeepBaseSpeechCore'),
    'DeepBasePersistence.dpk must not require DeepBaseSpeechCore');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'DeepBase.Speech.Schema'),
    'DeepBasePersistence.dpk must not contain Speech schema FireDAC helper');
  Assert.IsFalse(TextContainsInsensitive(DpkText, 'DeepBase.Persistence.Speech.Voiceprint.FireDAC'),
    'DeepBasePersistence.dpk must not contain Speech voiceprint FireDAC adapter');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.DB.BundleStore'),
    'DeepBasePersistence.dpk must contain DeepBase.DB.BundleStore');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'Persistence\DeepBase.DB.BundleStore.pas'),
    'DeepBasePersistence.dpk must source DeepBase.DB.BundleStore from Persistence');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.DB.Factory'),
    'DeepBasePersistence.dpk must contain DeepBase.DB.Factory');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.DB.JobQueue'),
    'DeepBasePersistence.dpk must contain DeepBase.DB.JobQueue');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.DB.Migrations'),
    'DeepBasePersistence.dpk must contain DeepBase.DB.Migrations');
  Assert.IsTrue(TextContainsInsensitive(DpkText, 'DeepBase.DB.StatusMachine'),
    'DeepBasePersistence.dpk must contain DeepBase.DB.StatusMachine');
end;

procedure TPackageBoundaryTests.PersistenceSource_DatabaseImplementationsLiveUnderPersistence;
const
  MOVED_DATABASE_UNITS: array[0..14] of string = (
    'DeepBase.DB.ConnectionPool.pas',
    'DeepBase.DB.Pool.pas',
    'DeepBase.DB.DoQry.pas',
    'DeepBase.SQLLogger.pas',
    'DeepBase.Persistence.Config.FireDAC.pas',
    'DeepBase.Persistence.FormState.FireDAC.pas',
    'DeepBase.Persistence.MRU.FireDAC.pas',
    'DeepBase.Persistence.Hotkeys.FireDAC.pas',
    'DeepBase.Persistence.I18n.FireDAC.pas',
    'DeepBase.Persistence.Logging.FireDAC.pas',
    'DeepBase.Persistence.Protection.FireDAC.pas',
    'DeepBase.Persistence.Theme.FireDAC.pas',
    'DeepBase.Persistence.RuntimeRegistration.pas',
    'DeepBase.IntentClarification.Storage.pas',
    'DeepBase.DB.BundleStore.pas'
  );
var
  Root: string;
  UnitFile: string;
begin
  Root := FindRepoRoot;

  for UnitFile in MOVED_DATABASE_UNITS do
  begin
    Assert.IsFalse(TFile.Exists(TPath.Combine(TPath.Combine(Root, 'Core'), UnitFile)),
      UnitFile + ' must not remain under Core');
    Assert.IsFalse(TFile.Exists(TPath.Combine(TPath.Combine(Root, 'Features'), UnitFile)),
      UnitFile + ' must not remain under Features');
    Assert.IsTrue(TFile.Exists(TPath.Combine(TPath.Combine(Root, 'Persistence'), UnitFile)),
      UnitFile + ' must live under Persistence');
  end;
end;

procedure TPackageBoundaryTests.LayerScript_TracksFireDacOutsidePersistenceDebt;
var
  ScriptText: string;
begin
  ScriptText := ReadRepoFile('Scripts\check-layer-violations.ps1').ToLowerInvariant;

  Assert.IsTrue(TextContainsInsensitive(ScriptText, 'FireDacOutsidePersistence'),
    'Layer check must keep the FireDAC-outside-Persistence gate.');
  Assert.IsTrue(TextContainsInsensitive(ScriptText, 'KnownFireDacOutsidePersistence'),
    'Layer check must track existing FireDAC adapter debt explicitly.');
  Assert.IsFalse(TextContainsInsensitive(ScriptText, 'Features\DeepBase.AntiTamper.pas'),
    'AntiTamper storage moved behind Persistence adapter and must not remain known FireDAC debt.');
  Assert.IsFalse(TextContainsInsensitive(ScriptText,
    'Features\DeepBase.IntentClarification.Storage.pas'),
    'IntentClarification storage moved to Persistence and must not remain known FireDAC debt.');
  Assert.IsTrue(TextContainsInsensitive(ScriptText,
    'Features\DeepBase.Speech.Schema.pas'),
    'Speech schema moved to DeepBaseSpeechVoice under Features and must be explicitly tracked.');
  Assert.IsFalse(TextContainsInsensitive(ScriptText, 'VCL\DeepBase.VCL.LogListView.pas'),
    'VCL log viewer must use the logger view port and must not remain known FireDAC debt.');
  Assert.IsFalse(TextContainsInsensitive(ScriptText, 'FMX\DeepBase.FMX.LogListView.pas'),
    'FMX log viewer must use the logger view port and must not remain known FireDAC debt.');
  Assert.IsFalse(TextContainsInsensitive(ScriptText, 'FMX\DeepBase.FMX.HotkeyEditor.pas'),
    'FMX hotkey editor must use the hotkey storage factory and must not remain known FireDAC debt.');
  Assert.IsFalse(TextContainsInsensitive(ScriptText, 'VCL\DeepBase.VCL.LLMConfigPanel.pas'),
    'VCL LLM config panel must use the LLM storage factory and must not remain known FireDAC debt.');
  Assert.IsFalse(TextContainsInsensitive(ScriptText, 'FMX\DeepBase.FMX.LLMConfigPanel.pas'),
    'FMX LLM config panel must use the LLM storage factory and must not remain known FireDAC debt.');
  Assert.IsFalse(TextContainsInsensitive(ScriptText, 'VCL\DeepBase.VCL.AboutFrame.pas'),
    'VCL about frame must use the anti-tamper database port and must not remain known FireDAC debt.');
  Assert.IsFalse(TextContainsInsensitive(ScriptText, 'FMX\DeepBase.FMX.AboutFrame.pas'),
    'FMX about frame must use the anti-tamper database port and must not remain known FireDAC debt.');
end;

initialization
  TDUnitX.RegisterTestFixture(TPackageBoundaryTests);

end.

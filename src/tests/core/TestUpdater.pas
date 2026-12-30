unit TestUpdater;

{ uUpdater: version compare, GitHub release JSON, sha256, package extraction,
  the rename-to-.old swap with rollback, .old cleanup and the check schedule.
  Everything runs on temp folders; the one live GitHub call SKIPs offline. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestUpdater = class
  public
    [SetupFixture] procedure SetupFixture;
    [TearDownFixture] procedure TearDownFixture;
    [Test] procedure TestVersions;
    [Test] procedure TestChangelogSince;
    [Test] procedure WhatsNewReplacesPreviousNotes;
    [Test] procedure WhatsNewFallsBackToSettings;
    [Test] procedure WhatsNewRequiresMatchingChanges;
    [Test] procedure TestReleaseJson;
    [Test] procedure TestDevReleaseJson;
    [Test] procedure TestSha256;
    [Test] procedure TestUnverifiedPackageNeedsConsent;
    [Test] procedure TestExtract;
    [Test] procedure TestApply;
    [Test] procedure TestMoveReplacesAFile;
    [Test] procedure TestFailedReplaceLeavesTheDestination;
    [Test] procedure TestCrossVolumeMoveReplacesAFileAndLeavesAFolder;
    [Test] procedure TestRollback;
    [Test] procedure TestSchedule;
    [Test] procedure TestSettingsJson;
    [Test] procedure TestPackageManaged;
    [Test] procedure TestExePathIsResolved;
    [Test] procedure TestLiveGitHub;
  end;

implementation

uses
  uTestPaths,
  System.SysUtils, System.Classes, System.IOUtils, System.Zip, System.DateUtils,
  uUpdater, uPlatformInfo, uPlatformPaths, uPlatformUpdate, uPlatformProcess
  {$IFDEF MSWINDOWS}, Winapi.Windows{$ENDIF};

const
  // The fixtures of the release parsers name Windows packages.
  cWinAssetSuffix = '-win64.zip';

var
  GTemp: string;

function ReadText(const AFile: string): string;
begin
  Result := TFile.ReadAllText(AFile);
end;

procedure WriteText(const AFile, AText: string);
begin
  ForceDirectories(ExtractFileDir(AFile));
  TFile.WriteAllText(AFile, AText);
end;

procedure TestExePathIsResolved;
begin
  Assert.IsTrue(TPath.IsPathRooted(PlatformExePath), 'the program path is absolute');
  Assert.IsTrue(TFile.Exists(PlatformExePath), 'the program path names the running file');
end;

procedure TestVersions;
var
  M, N, P, B: Integer;
begin
  Assert.IsTrue(TryParseVersion('v0.3.1', M, N, P) and (M = 0) and (N = 3) and (P = 1), 'v0.3.1 parses');
  Assert.IsTrue(TryParseVersion('10.20.30', M, N, P) and (P = 30), 'plain 10.20.30 parses');
  Assert.IsTrue(not TryParseVersion('0.3', M, N, P), '0.3 rejected');
  Assert.IsTrue(not TryParseVersion('v0.3.1-beta', M, N, P), 'suffix rejected');
  Assert.IsTrue(not TryParseVersion('', M, N, P), 'empty rejected');
  Assert.IsTrue(CompareVersions('0.3.10', '0.3.9') > 0, '0.3.10 > 0.3.9 (numeric, not text)');
  Assert.IsTrue(CompareVersions('v1.0.0', '0.99.99') > 0, 'major wins');
  Assert.IsTrue(CompareVersions('0.3.1', 'v0.3.1') = 0, 'v prefix ignored');
  Assert.IsTrue(IsNewerVersion('0.3.2', '0.3.1'), '0.3.2 is newer than 0.3.1');
  Assert.IsTrue(not IsNewerVersion('0.3.1', '0.3.1'), 'same version is not newer');
  Assert.IsTrue(not IsNewerVersion('0.3.0', '0.3.1'), 'older is not newer');
  Assert.IsTrue(IsNewerVersion('0.3.1', ''), 'any version beats an unknown current one');
  Assert.IsTrue(not IsNewerVersion('garbage', '0.3.1'), 'unparsable candidate never offered');
  Assert.IsTrue(IsNewerVersion('0.3.1.5', '0.3.1'), 'a dev build is newer than its release');
  Assert.IsTrue(IsNewerVersion('0.3.1.10', 'v0.3.1.9'), 'build numbers compare numerically');
  Assert.IsTrue(IsNewerVersion('0.3.2', '0.3.1.999'), 'the next release is newer than any dev build');
  Assert.IsTrue(not IsNewerVersion('0.3.1', '0.3.1.5'), 'the release is not newer than its dev build');
  Assert.IsTrue(CompareVersions('0.3.1.0', '0.3.1') = 0, 'build 0 equals no build');
  Assert.AreEqual('45%', DownloadProgressText(450, 1000));
  Assert.AreEqual('100%', DownloadProgressText(2000, 1000), 'capped at 100');
  Assert.AreEqual('1.5 MB', DownloadProgressText(1572864, 0), 'megabytes when the size is unknown');
  Assert.IsTrue(IsDevVersion('0.3.13.9'), 'a build number marks a dev build');
  Assert.IsFalse(IsDevVersion('0.3.13'), 'a release has no build number');
  Assert.IsFalse(IsDevVersion('0.3.13.0'), 'build 0 is the release itself');
  Assert.IsFalse(IsDevVersion('garbage'), 'unparsable is not a dev build');
  Assert.IsTrue(not TryParseVersionBuild('0.3.1.2.3', M, N, P, B), 'five numbers rejected');
  Assert.IsTrue(not TryParseVersion('0.3.1.5', M, N, P), 'three-number parser still takes exactly three');
end;

const
  cReleaseJson =
    '{"tag_name":"v0.3.2","draft":false,"prerelease":false,' +
    '"html_url":"https://github.com/Laex/MTN2/releases/tag/v0.3.2","assets":[' +
    '{"name":"notes.txt","size":3,"browser_download_url":"https://x/notes.txt"},' +
    '{"name":"MTN2-v0.3.2-win64.zip","size":21874456,' +
    '"digest":"sha256:517ECD50149C1456318F589BD5CD22D7C3226E20507643827E80F6E5072C9AE0",' +
    '"browser_download_url":"https://github.com/Laex/MTN2/releases/download/v0.3.2/MTN2-v0.3.2-win64.zip"}]}';

procedure TestReleaseJson;
var
  R: TUpdateRelease;
begin
  Assert.IsTrue(ParseLatestReleaseJson(cReleaseJson, cWinAssetSuffix, R), 'parses a normal release');
  Assert.AreEqual('v0.3.2.0', R.Version, 'version from tag');
  Assert.IsTrue(R.AssetName = 'MTN2-v0.3.2-win64.zip', 'picks the -win64.zip asset, not the first one');
  Assert.IsTrue(R.AssetSize = 21874456, 'asset size');
  Assert.IsTrue(R.AssetSha256 = '517ecd50149c1456318f589bd5cd22d7c3226e20507643827e80f6e5072c9ae0',
    'digest lowercased, sha256: prefix stripped');
  Assert.IsTrue(R.HtmlUrl.EndsWith('/v0.3.2'), 'release page url');
  Assert.IsTrue(ParseLatestReleaseJson(StringReplace(cReleaseJson, 'v0.3.2', 'v0.6.1',
    [rfReplaceAll]), cWinAssetSuffix, R));
  Assert.AreEqual('v0.6.1.0', R.Version);
  Assert.AreEqual('v0.6.1.13', NormalizeVersion('0.6.1.13'));
  Assert.IsFalse(IsNewerVersion(R.Version, NormalizeVersion('0.6.1.13')));
  Assert.IsFalse(IsNewerVersion(R.Version, NormalizeVersion('0.6.1')));
  Assert.IsTrue(IsNewerVersion('v0.6.1.14', 'v0.6.1.13'));
  Assert.IsTrue(IsNewerVersion('v0.6.2.0', 'v0.6.1.13'));
  Assert.IsTrue(ParseLatestReleaseJson(StringReplace(cReleaseJson, 'v0.3.2', 'v0.6.1.0',
    [rfReplaceAll]), cWinAssetSuffix, R));
  Assert.AreEqual('v0.6.1.0', R.Version);
  Assert.IsFalse(ParseLatestReleaseJson(StringReplace(cReleaseJson, 'v0.3.2', 'v0.6.1.13',
    [rfReplaceAll]), cWinAssetSuffix, R));
  Assert.IsTrue(not ParseLatestReleaseJson(StringReplace(cReleaseJson, '"draft":false', '"draft":true', []),
    cWinAssetSuffix, R), 'draft ignored');
  Assert.IsTrue(not ParseLatestReleaseJson(StringReplace(cReleaseJson, '"prerelease":false',
    '"prerelease":true', []), cWinAssetSuffix, R), 'prerelease ignored');
  Assert.IsTrue(not ParseLatestReleaseJson(StringReplace(cReleaseJson, '-win64.zip', '-linux.tar.gz',
    [rfReplaceAll]), cWinAssetSuffix, R), 'no win64 package -> nothing to offer');
  Assert.IsTrue(not ParseLatestReleaseJson(StringReplace(cReleaseJson, 'v0.3.2"', 'nightly"', []),
    cWinAssetSuffix, R), 'non-version tag ignored');
  Assert.IsTrue(not ParseLatestReleaseJson('not json', cWinAssetSuffix, R), 'garbage ignored');

  // Other packages of the same release, listed first, must not be taken for
  // the regular one -- even one whose name also ends in -win64.zip.
  Assert.IsTrue(ParseLatestReleaseJson(StringReplace(cReleaseJson, '"assets":[',
    '"assets":[{"name":"MTN2-v0.3.2-win64-portable.zip","size":1,' +
    '"browser_download_url":"https://x/portable.zip"},' +
    '{"name":"MTN2-v0.3.2-portable-win64.zip","size":2,' +
    '"browser_download_url":"https://x/portable2.zip"},', []), cWinAssetSuffix, R),
    'release with extra packages still parses');
  Assert.IsTrue(R.AssetName = 'MTN2-v0.3.2-win64.zip',
    'picks exactly MTN2-<tag>-win64.zip, not a portable package: ' + R.AssetName);
  Assert.IsTrue(not ParseLatestReleaseJson(StringReplace(cReleaseJson, 'MTN2-v0.3.2-win64.zip',
    'MTN2-v0.3.2-portable-win64.zip', [rfReplaceAll]), cWinAssetSuffix, R),
    'only a portable package -> nothing to offer');
  Assert.IsTrue(not ParseLatestReleaseJson(StringReplace(cReleaseJson, 'MTN2-v0.3.2-win64.zip',
    'MTN2-v0.3.1-win64.zip', [rfReplaceAll]), cWinAssetSuffix, R),
    'a package named for another tag is not this release''s package');
end;

const
  cDevJson =
    '{"tag_name":"dev","draft":false,"prerelease":true,' +
    '"html_url":"https://github.com/Laex/MTN2-dev/releases/tag/dev","assets":[' +
    '{"name":"MTN2-v0.3.12.9-win64-portable.zip","size":1,"browser_download_url":"https://x/p9.zip"},' +
    '{"name":"MTN2-v0.3.12.9-win64.zip","size":10,"digest":"sha256:ABCD",' +
    '"browser_download_url":"https://x/9.zip"},' +
    '{"name":"MTN2-v0.3.12.10-win64.zip","size":11,' +
    '"browser_download_url":"https://x/10.zip"}]}';

procedure TestDevReleaseJson;
var
  R: TUpdateRelease;
begin
  Assert.IsTrue(ParseDevReleaseJson(cDevJson, cWinAssetSuffix, R), 'parses the rolling prerelease');
  Assert.AreEqual('v0.3.12.10', R.Version, 'highest build wins, compared numerically');
  Assert.AreEqual('MTN2-v0.3.12.10-win64.zip', R.AssetName);
  Assert.AreEqual('https://x/10.zip', R.AssetUrl);
  Assert.AreEqual('v0.3.12.10', R.Tag);
  Assert.IsTrue(ParseDevReleaseJson(StringReplace(cDevJson, 'MTN2-v0.3.12.10-win64.zip',
    'MTN2-v0.3.12.10-win64-x.zip', []), cWinAssetSuffix, R), 'other packages skipped');
  Assert.AreEqual('v0.3.12.9', R.Version, 'portable and foreign names are not taken');
  Assert.AreEqual('abcd', R.AssetSha256, 'digest lowercased');
  Assert.IsTrue(not ParseDevReleaseJson(StringReplace(cDevJson, '"draft":false', '"draft":true', []),
    cWinAssetSuffix, R), 'draft ignored');
  Assert.IsTrue(not ParseDevReleaseJson(StringReplace(cDevJson, '0.3.12.', '0.3.12-', [rfReplaceAll]),
    cWinAssetSuffix, R), 'package without a build number ignored');
  Assert.IsTrue(not ParseDevReleaseJson('not json', cWinAssetSuffix, R), 'garbage ignored');
  Assert.IsTrue(ParseDevReleaseJson(StringReplace(StringReplace(cDevJson, '0.3.12.9', '0.3.13.0',
    [rfReplaceAll]), '0.3.12.10', '0.3.13.0', [rfReplaceAll]), cWinAssetSuffix, R),
    'build 0, the first build after a release, is a valid dev package');
  Assert.AreEqual('v0.3.13.0', R.Version, 'build 0 version');
end;

procedure TestSha256;
var
  F: string;
begin
  F := TPath.Combine(GTemp, 'abc.txt');
  TFile.WriteAllBytes(F, TEncoding.ASCII.GetBytes('abc'));
  Assert.IsTrue(FileSha256(F) = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    'sha256("abc") matches the FIPS vector');
end;

// A package without a published digest is refused before any network access
// unless the user agreed; the check comes before the download.
procedure TestUnverifiedPackageNeedsConsent;
var
  Rel: TUpdateRelease;
  Err: string;
begin
  Rel := Default(TUpdateRelease);
  Rel.AssetUrl := 'http://unverified.invalid/pkg.zip';
  Assert.IsFalse(DownloadAsset(Rel, TPath.Combine(GTemp, 'nohash.zip'), nil, Err));
  Assert.AreEqual('insecure download URL', Err, 'the scheme is judged first');
  Rel.AssetUrl := 'https://unverified.invalid/pkg.zip';
  Assert.IsFalse(DownloadAsset(Rel, TPath.Combine(GTemp, 'nohash.zip'), nil, Err));
  Assert.AreEqual('no checksum is published for this package', Err);
  Assert.IsFalse(TFile.Exists(TPath.Combine(GTemp, 'nohash.zip')), 'nothing was written');
end;

// A release package: a zip on Windows; on POSIX a tar.gz with a top folder,
// where a name starting with ../ becomes an entry that climbs out of it.
procedure MakePackage(const APackage: string; const ANames, ATexts: array of string);
var
  Z: TZipFile;
  I: Integer;
  Dir, Top, Output, Rel: string;
  Code: Cardinal;
  Args: TArray<string>;
begin
  if not PlatformPosixPaths then
  begin
    Z := TZipFile.Create;
    try
      Z.Open(APackage, zmWrite);
      for I := 0 to High(ANames) do
        Z.Add(TEncoding.UTF8.GetBytes(ATexts[I]), ANames[I]);
    finally
      Z.Free;
    end;
    Exit;
  end;
  Dir := TPath.Combine(GTemp, 'mk');
  if TDirectory.Exists(Dir) then
    TDirectory.Delete(Dir, True);
  Top := TPath.Combine(Dir, 'mtn2');
  ForceDirectories(Top);
  Args := ['-czf', APackage, '-C', Dir, 'mtn2'];
  for I := 0 to High(ANames) do
  begin
    Rel := ANames[I];
    if Rel.StartsWith('../') then
    begin
      TFile.WriteAllText(TPath.Combine(Top, 'escape'), ATexts[I], TEncoding.UTF8);
      Args := Args + ['--transform', 's,^mtn2/escape$,mtn2/' + Rel + ',S'];
    end
    else
    begin
      ForceDirectories(ExtractFileDir(TPath.Combine(Top, Rel)));
      TFile.WriteAllText(TPath.Combine(Top, Rel), ATexts[I], TEncoding.UTF8);
    end;
  end;
  if TFile.Exists(APackage) then
    TFile.Delete(APackage);
  PlatformRunCaptured('tar', Args, '', 60000, nil, Output, Code);
  Assert.AreEqual(0, Integer(Code), 'tar builds the package: ' + Output);
end;

procedure TestExtract;
var
  Zip, Stage, Err: string;
begin
  Zip := TPath.Combine(GTemp, 'pkg' + PlatformUpdateAssetSuffix);
  Stage := TPath.Combine(GTemp, 'stage');
  MakePackage(Zip, [PlatformUpdateMainFile, 'plugins/mtn.ws/plugin.json'], ['new exe', 'new plugin']);
  Assert.IsTrue(ExtractUpdate(Zip, Stage, Err), 'extracts a package: ' + Err);
  Assert.IsTrue(ReadText(TPath.Combine(Stage, NativePath('plugins/mtn.ws/plugin.json'))) = 'new plugin',
    'nested files keep their folders');

  MakePackage(Zip, ['readme.txt'], ['x']);
  Assert.IsTrue(not ExtractUpdate(Zip, Stage, Err) and (Pos(PlatformUpdateMainFile, Err) > 0),
    'package without the program file rejected');

  MakePackage(Zip, [PlatformUpdateMainFile, '../evil.txt'], ['x', 'y']);
  Assert.IsTrue(not ExtractUpdate(Zip, Stage, Err) and (Pos('unsafe', Err) > 0),
    'entry escaping the staging folder rejected');
  Assert.IsTrue(not TFile.Exists(TPath.Combine(GTemp, 'evil.txt')), 'nothing written outside');
end;

procedure PrepareApp(const AApp, AStage: string);
begin
  if TDirectory.Exists(AApp) then
    TDirectory.Delete(AApp, True);
  if TDirectory.Exists(AStage) then
    TDirectory.Delete(AStage, True);
  WriteText(TPath.Combine(AApp, 'MTN2.exe'), 'old exe');
  WriteText(TPath.Combine(AApp, NativePath('plugins/mtn.ws/plugin.json')), 'old plugin');
  WriteText(TPath.Combine(AApp, NativePath('plugins/mtn.7z/7z.dll')), 'user 7z');
  WriteText(TPath.Combine(AApp, 'keymap.json'), 'user keymap');
  WriteText(TPath.Combine(AStage, 'MTN2.exe'), 'new exe');
  WriteText(TPath.Combine(AStage, NativePath('plugins/mtn.ws/plugin.json')), 'new plugin');
  WriteText(TPath.Combine(AStage, NativePath('help/ru/index.md')), 'new help');
end;

procedure TestApply;
var
  App, Stage, Err: string;
begin
  App := TPath.Combine(GTemp, 'app');
  Stage := TPath.Combine(GTemp, 'stage2');
  PrepareApp(App, Stage);
  Assert.IsTrue(ApplyStagedUpdate(Stage, App, Err), 'applies: ' + Err);
  Assert.IsTrue(ReadText(TPath.Combine(App, 'MTN2.exe')) = 'new exe', 'exe replaced');
  Assert.IsTrue(ReadText(TPath.Combine(App, 'MTN2.exe.old')) = 'old exe', 'old exe kept as .old');
  Assert.IsTrue(ReadText(TPath.Combine(App, NativePath('plugins/mtn.ws/plugin.json'))) = 'new plugin', 'nested replaced');
  Assert.IsTrue(ReadText(TPath.Combine(App, NativePath('help/ru/index.md'))) = 'new help', 'new file added');
  Assert.IsTrue(ReadText(TPath.Combine(App, NativePath('plugins/mtn.7z/7z.dll'))) = 'user 7z', '7z.dll untouched');
  Assert.IsTrue(ReadText(TPath.Combine(App, 'keymap.json')) = 'user keymap', 'user file untouched');
  Assert.IsTrue(not TDirectory.Exists(Stage), 'staging folder removed');

  Writeln('CleanupOldFiles');
  WriteText(TPath.Combine(App, 'notes.old'), 'user notes');
  WriteText(TPath.Combine(App, 'MTN2.exe.old7'), 'older leftover');
  CleanupOldFiles(App);
  Assert.IsTrue(not TFile.Exists(TPath.Combine(App, 'MTN2.exe.old')), 'X.old removed when X exists');
  Assert.IsTrue(not TFile.Exists(TPath.Combine(App, 'MTN2.exe.old7')), 'X.oldN removed too');
  Assert.IsTrue(not TFile.Exists(TPath.Combine(App, NativePath('plugins/mtn.ws/plugin.json.old'))), 'nested .old removed');
  Assert.IsTrue(TFile.Exists(TPath.Combine(App, 'notes.old')), 'unrelated *.old user file kept');
end;

procedure TestRollback;
var
  App, Stage, Err: string;
  Lock: TFileStream;
begin
  if PlatformPosixPaths then
  begin
    Assert.Pass('An open file does not block a rename on this platform');
    Exit;
  end;
  App := TPath.Combine(GTemp, 'app2');
  Stage := TPath.Combine(GTemp, 'stage3');
  PrepareApp(App, Stage);
  // An open handle without FILE_SHARE_DELETE blocks renaming this file.
  Lock := TFileStream.Create(TPath.Combine(App, NativePath('plugins/mtn.ws/plugin.json')),
    fmOpenRead or fmShareDenyWrite);
  try
    Assert.IsTrue(not ApplyStagedUpdate(Stage, App, Err), 'a locked target fails the update: ' + Err);
  finally
    Lock.Free;
  end;
  Assert.IsTrue(ReadText(TPath.Combine(App, 'MTN2.exe')) = 'old exe', 'exe rolled back');
  Assert.IsTrue(ReadText(TPath.Combine(App, NativePath('plugins/mtn.ws/plugin.json'))) = 'old plugin', 'locked file intact');
  Assert.IsTrue(not TFile.Exists(TPath.Combine(App, 'MTN2.exe.old')), 'no .old left after rollback');
  Assert.IsTrue(not TFile.Exists(TPath.Combine(App, NativePath('help/ru/index.md'))), 'added file removed on rollback');
end;

procedure TestSchedule;
var
  S: TUpdateSettings;
  Now_: TDateTime;
begin
  Now_ := EncodeDateTime(2026, 9, 25, 12, 0, 0, 0);
  S := DefaultUpdateSettings;
  Assert.IsTrue(UpdateCheckDue(S, Now_), 'never checked -> due');
  S.LastCheck := IncHour(Now_, -1);
  Assert.IsTrue(not UpdateCheckDue(S, Now_), 'checked an hour ago -> not due');
  S.LastCheck := IncHour(Now_, -25);
  Assert.IsTrue(UpdateCheckDue(S, Now_), 'checked yesterday -> due');
  S.LastCheck := IncDay(Now_, 3);
  Assert.IsTrue(UpdateCheckDue(S, Now_), 'clock moved back -> due');
  S.CheckOnStart := False;
  Assert.IsTrue(not UpdateCheckDue(S, Now_), 'disabled -> never due');
end;

procedure TestSettingsJson;
var
  S: TUpdateSettings;
begin
  S := ParseUpdateSettingsJson('');
  Assert.IsTrue(S.CheckOnStart and S.ShowCheckNotice, 'no file -> check and notify');
  // update.json written before the notice existed: the notice is on.
  S := ParseUpdateSettingsJson('{"checkOnStart":true,"skipVersion":"v0.3.7"}');
  Assert.IsTrue(S.ShowCheckNotice, 'old file -> notice on');
  Assert.IsTrue(S.SkipVersion = 'v0.3.7', 'other fields kept');
  S.ShowCheckNotice := False;
  S.CheckOnStart := False;
  S := ParseUpdateSettingsJson(UpdateSettingsToJson(S));
  Assert.IsTrue(not S.ShowCheckNotice and not S.CheckOnStart, 'both switches round-trip');
  Assert.IsTrue(not S.DevChannel, 'old file -> release channel');
  Assert.AreEqual('', S.LastRunVersion, 'old file -> no last run version');
  S.LastRunVersion := '0.3.12.4';
  S := ParseUpdateSettingsJson(UpdateSettingsToJson(S));
  Assert.AreEqual('0.3.12.4', S.LastRunVersion, 'last run version round-trips');
  S.DevChannel := True;
  S := ParseUpdateSettingsJson(UpdateSettingsToJson(S));
  Assert.IsTrue(S.DevChannel, 'dev channel round-trips');
  S := ParseUpdateSettingsJson('not json');
  Assert.IsTrue(S.CheckOnStart and S.ShowCheckNotice and not S.DevChannel, 'bad JSON -> defaults');
end;

procedure TestPackageManaged;
var
  Dir: string;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-managed-' + TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  try
    Assert.IsFalse(UpdatesManagedByPackage(Dir), 'a plain folder updates itself');
    TFile.WriteAllText(TPath.Combine(Dir, 'no-self-update'), '');
    // Windows packages are updated by the program in every case.
    Assert.AreEqual(PlatformPosixPaths, UpdatesManagedByPackage(Dir),
      'the marker file hands updates to the package manager (POSIX only)');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TestLiveGitHub;
var
  R: TUpdateRelease;
  Err: string;
begin
  if not FetchLatestRelease(R, Err) then
  begin
    Writeln('  SKIP  ', Err);
    Exit;
  end;
  Assert.IsTrue(R.Version <> '', 'latest release has a version: ' + R.Tag);
  Assert.IsTrue(SameText(R.AssetName, cUpdateAssetPrefix + R.Tag + PlatformUpdateAssetSuffix),
    'has the regular win64 package: ' + R.AssetName);
  Assert.IsTrue(Length(R.AssetSha256) = 64, 'GitHub publishes its sha256');
end;

procedure TestMoveReplacesAFile;
var
  Src, Dst, Err: string;
begin
  Src := TPath.Combine(GTemp, 'move-src.txt');
  Dst := TPath.Combine(GTemp, 'move-dst.txt');
  TFile.WriteAllText(Src, 'new');
  TFile.WriteAllText(Dst, 'old');
  Assert.IsTrue(PlatformMoveFile(Src, Dst, True, Err), Err);
  Assert.AreEqual('new', TFile.ReadAllText(Dst), 'the destination has the new bytes');
  Assert.IsFalse(TFile.Exists(Src), 'the source name is gone');
end;

procedure TestFailedReplaceLeavesTheDestination;
var
  Src, Dst, Err: string;
begin
  Src := TPath.Combine(GTemp, 'move-src-dir');
  Dst := TPath.Combine(GTemp, 'move-dest.txt');
  ForceDirectories(Src);
  TFile.WriteAllText(TPath.Combine(Src, 'inside.txt'), 'from-source');
  TFile.WriteAllText(Dst, 'keep');
  {$IFDEF MSWINDOWS}
  // MoveFileEx replaces the destination in one step. The previous file is not
  // removed before the folder is at that name.
  Assert.IsTrue(PlatformMoveFile(Src, Dst, True, Err), Err);
  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'inside.txt')), 'the folder took the file name');
  Assert.IsFalse(TDirectory.Exists(Src) or TFile.Exists(Src), 'the source name is gone');
  {$ELSE}
  // rename() of a folder onto a file fails. The file must still be there:
  // deleting it first and then failing the move would drop the only copy.
  Assert.IsFalse(PlatformMoveFile(Src, Dst, True, Err), 'a folder does not replace a file');
  Assert.AreEqual('keep', TFile.ReadAllText(Dst), 'the file is unchanged');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Src, 'inside.txt')), 'the folder is unchanged');
  Assert.IsTrue(Err <> '', 'the failure is reported');
  {$ENDIF}
end;

{$IFDEF MSWINDOWS}
function VolumeSerial(const ARoot: string): DWORD;
var
  Serial, Len, Flags: DWORD;
begin
  Serial := 0;
  Len := 0;
  Flags := 0;
  if not GetVolumeInformation(PChar(ARoot), nil, 0, @Serial, Len, Flags, nil, 0) then
    Exit(0);
  Result := Serial;
end;

function OtherFixedDir: string;
var
  Mine, Serial, Mask, Bit: DWORD;
  Letter: Char;
  Root, Dir: string;
begin
  Result := '';
  Mine := VolumeSerial(ExtractFileDrive(GTemp) + '\');
  if Mine = 0 then
    Exit;
  Mask := GetLogicalDrives;
  Bit := 1;
  for Letter := 'A' to 'Z' do
  begin
    if (Mask and Bit) <> 0 then
    begin
      Root := Letter + ':\';
      Serial := VolumeSerial(Root);
      if (GetDriveType(PChar(Root)) = DRIVE_FIXED) and (Serial <> 0) and
         (Serial <> Mine) then
      begin
        Dir := Root + 'mtn2-move-' + IntToStr(PlatformCurrentProcessId);
        if not TDirectory.Exists(Dir) then
        begin
          try
            TDirectory.CreateDirectory(Dir);
            Exit(Dir);
          except
          end;
        end;
      end;
    end;
    Bit := Bit shl 1;
  end;
end;
{$ENDIF}

procedure TestCrossVolumeMoveReplacesAFileAndLeavesAFolder;
{$IFDEF MSWINDOWS}
var
  Dir, Src, Dst, Err: string;
{$ENDIF}
begin
  {$IFNDEF MSWINDOWS}
  Assert.Pass('volumes are a Windows path');
  {$ELSE}
  Dir := OtherFixedDir;
  if Dir = '' then
    Assert.Pass('this machine has one fixed volume');
  try
    Src := TPath.Combine(GTemp, 'cross-src.txt');
    Dst := TPath.Combine(Dir, 'cross-dst.txt');
    TFile.WriteAllText(Src, 'new');
    TFile.WriteAllText(Dst, 'old');
    Assert.IsTrue(PlatformMoveFile(Src, Dst, True, Err), Err);
    Assert.AreEqual('new', TFile.ReadAllText(Dst), 'the destination has the new bytes');
    Assert.IsFalse(TFile.Exists(Src), 'the source name is gone');
    Assert.IsFalse(TFile.Exists(Dst + '.mtntmp'), 'the staged copy is gone');

    Src := TPath.Combine(GTemp, 'cross-src-dir');
    ForceDirectories(Src);
    TFile.WriteAllText(TPath.Combine(Src, 'inside.txt'), 'from-source');
    TFile.WriteAllText(Dst, 'keep');
    Assert.IsFalse(PlatformMoveFile(Src, Dst, True, Err),
      'a folder is not copied onto the file');
    Assert.AreEqual('keep', TFile.ReadAllText(Dst), 'the file is unchanged');
    Assert.IsTrue(TFile.Exists(TPath.Combine(Src, 'inside.txt')), 'the folder is unchanged');
  finally
    TDirectory.Delete(Dir, True);
  end;
  {$ENDIF}
end;

{ TTestUpdater }

procedure TTestUpdater.SetupFixture;
begin
  GTemp := TPath.Combine(TPath.GetTempPath, 'mtn2-updater-test-' + IntToStr(Random(MaxInt)));
  ForceDirectories(GTemp);
end;

procedure TTestUpdater.TearDownFixture;
begin
  try
    TDirectory.Delete(GTemp, True);
  except
  end;
end;

procedure TTestUpdater.TestVersions;
begin
  TestUpdater.TestVersions;
end;

procedure TTestUpdater.WhatsNewReplacesPreviousNotes;
var
  App, Notes, Log: string;
begin
  App := TPath.Combine(GTemp, 'notes');
  Log := TPath.Combine(App, 'CHANGELOG.ru.md');
  WriteText(TPath.Combine(App, 'CHANGELOG.md'), '## v1.0.1'#10'English');
  WriteText(Log, '## v1.0.1'#10'First');
  Notes := SaveWhatsNew(App, GTemp, 'ru', '1.0.0', '1.0.1', 'Title');
  Assert.AreEqual(TPath.Combine(App, 'WHATS_NEW.md'), Notes);
  Assert.IsTrue(ReadText(Notes).Contains('First'));
  WriteText(Log, '## v1.0.2'#10'Second'#10'## v1.0.1'#10'First');
  Assert.AreEqual(Notes, SaveWhatsNew(App, GTemp, 'ru', '1.0.1', '1.0.2', 'New title'));
  Assert.IsTrue(ReadText(Notes).StartsWith('# New title'));
  Assert.IsTrue(ReadText(Notes).Contains('Second'));
  Assert.IsFalse(ReadText(Notes).Contains('First'));
end;

procedure TTestUpdater.WhatsNewFallsBackToSettings;
var
  App, Config, Notes, Log: string;
begin
  App := TPath.Combine(GTemp, 'blocked');
  Config := TPath.Combine(GTemp, 'settings');
  Log := TPath.Combine(App, 'CHANGELOG.md');
  WriteText(Log, '## v1.0.1'#10'Changes');
  // A directory at the target path blocks file creation even with elevated rights.
  ForceDirectories(TPath.Combine(App, 'WHATS_NEW.md'));
  Notes := SaveWhatsNew(App, Config, 'ru', '1.0.0', '1.0.1', 'Title');
  Assert.AreEqual(TPath.Combine(Config, 'WHATS_NEW.md'), Notes);
  Assert.IsTrue(ReadText(Notes).Contains('Changes'));
  Assert.AreEqual(Log, SaveWhatsNew(App, App, 'en', '1.0.0', '1.0.1', 'Title'));
end;

procedure TTestUpdater.WhatsNewRequiresMatchingChanges;
var
  App: string;
begin
  App := TPath.Combine(GTemp, 'missing-notes');
  WriteText(TPath.Combine(App, 'WHATS_NEW.md'), 'Previous');
  Assert.AreEqual('', SaveWhatsNew(App, GTemp, 'en', '1.0.0', '1.0.1', 'Title'));
  WriteText(TPath.Combine(App, 'CHANGELOG.md'), '## v1.0.0'#10'Old');
  Assert.AreEqual('', SaveWhatsNew(App, GTemp, 'en', '1.0.0', '1.0.1', 'Title'));
end;

procedure TTestUpdater.TestChangelogSince;
const
  cLog =
    '# What''s new'#10#10'Intro text.'#10#10'## Unreleased'#10#10'- pending'#10#10 +
    '## v0.5.11 - 2026-11-22'#10#10'### New'#10#10'- eleven'#10#10 +
    '## Dev v0.5.10.3 - 2026-11-20'#10#10'- dev three'#10#10 +
    '## v0.5.10 - 2026-11-17'#10#10'- ten'#10#10 +
    '## v0.5.9 - 2026-11-10'#10#10'- nine'#10;
var
  S: string;
begin
  S := ChangelogSince(cLog, '0.5.10', '0.5.11');
  Assert.IsTrue(S.Contains('- eleven'), 'the new release is listed');
  Assert.IsFalse(S.Contains('- ten'), 'the version already run is not listed');
  Assert.IsFalse(S.Contains('Intro text'), 'text before the first section is dropped');
  Assert.IsFalse(S.Contains('pending'), 'Unreleased is never listed');
  Assert.IsTrue(S.StartsWith('## v0.5.11'), 'sections keep their heading');
  Assert.IsFalse(S.EndsWith(#10), 'no trailing blank line');

  S := ChangelogSince(cLog, '0.5.9', '0.5.11');
  Assert.IsTrue(S.Contains('- eleven') and S.Contains('- dev three') and S.Contains('- ten'),
    'every section in between is listed');
  Assert.IsTrue(S.IndexOf('- eleven') < S.IndexOf('- ten'), 'file order is kept');
  Assert.IsFalse(S.Contains('- nine'), 'the version already run is not listed');

  S := ChangelogSince(cLog, '0.5.10', '0.5.10.3');
  Assert.IsTrue(S.Contains('- dev three') and not S.Contains('- eleven'),
    'a section above the installed version is not listed');

  Assert.AreEqual('', ChangelogSince(cLog, '0.5.11', '0.5.11'), 'nothing newer');
  Assert.AreEqual('', ChangelogSince('no sections here', '0.1.0', '0.2.0'), 'no sections');
  Assert.IsTrue(ChangelogSince('## v0.5.11 - d'#13#10'- crlf'#13#10, '0.5.10', '0.5.11').Contains('- crlf'),
    'CRLF text works');
end;

procedure TTestUpdater.TestReleaseJson;
begin
  TestUpdater.TestReleaseJson;
end;

procedure TTestUpdater.TestDevReleaseJson;
begin
  TestUpdater.TestDevReleaseJson;
end;

procedure TTestUpdater.TestSha256;
begin
  TestUpdater.TestSha256;
end;

procedure TTestUpdater.TestUnverifiedPackageNeedsConsent;
begin
  TestUpdater.TestUnverifiedPackageNeedsConsent;
end;

procedure TTestUpdater.TestExtract;
begin
  TestUpdater.TestExtract;
end;

procedure TTestUpdater.TestApply;
begin
  TestUpdater.TestApply;
end;

procedure TTestUpdater.TestMoveReplacesAFile;
begin
  TestUpdater.TestMoveReplacesAFile;
end;

procedure TTestUpdater.TestFailedReplaceLeavesTheDestination;
begin
  TestUpdater.TestFailedReplaceLeavesTheDestination;
end;

procedure TTestUpdater.TestCrossVolumeMoveReplacesAFileAndLeavesAFolder;
begin
  TestUpdater.TestCrossVolumeMoveReplacesAFileAndLeavesAFolder;
end;

procedure TTestUpdater.TestRollback;
begin
  TestUpdater.TestRollback;
end;

procedure TTestUpdater.TestSchedule;
begin
  TestUpdater.TestSchedule;
end;

procedure TTestUpdater.TestSettingsJson;
begin
  TestUpdater.TestSettingsJson;
end;

procedure TTestUpdater.TestPackageManaged;
begin
  TestUpdater.TestPackageManaged;
end;

procedure TTestUpdater.TestExePathIsResolved;
begin
  TestUpdater.TestExePathIsResolved;
end;

procedure TTestUpdater.TestLiveGitHub;
begin
  TestUpdater.TestLiveGitHub;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestUpdater);

end.

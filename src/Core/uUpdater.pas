unit uUpdater;

{ Self-update from GitHub Releases, without UI (uUpdateController drives it).

  Flow: FetchLatestRelease (GitHub API, latest non-draft/non-prerelease) ->
  IsNewerVersion against the exe's own version resource -> DownloadAsset
  (sha256 checked against the asset digest GitHub publishes) -> ExtractUpdate
  into <appdir>\.update-staging -> ApplyStagedUpdate -> RestartApplication.

  Files cannot be overwritten while MTN2.exe and its DLLs are loaded, but they
  can be renamed: ApplyStagedUpdate renames every file the package replaces
  to <name>.old, moves the new one in, and rolls everything back on the first
  failure. The restarted process (--wait-pid) runs CleanupOldFiles once the
  old one has exited. Only files present in the package are touched -- user
  config, 7z.dll and anything else in the app folder stay as they are.

  The OS-specific steps (file version, rename, process start/wait) are in
  uPlatformUpdate. }

interface

uses
  System.SysUtils, System.Classes, uStartupTargets;

const
  cUpdateRepo = 'Laex/MTN2';
  // Development builds live in their own repository, in one rolling
  // prerelease under cUpdateDevTag (.github/workflows/ci.yml).
  cUpdateDevRepo = 'Laex/MTN2-dev';
  cUpdateDevTag = 'dev';
  // Package name: <prefix><tag><suffix>, as src\tools\package-release.ps1
  // writes it.
  cUpdateAssetPrefix = 'MTN2-';
  cUpdateStagingDir = '.update-staging';
  cUpdateWaitPidSwitch = '--wait-pid';
  cNoSkiaSwitch = '--no-skia';
  cFpsSwitch = '--fps';
  cUpdateCheckIntervalHours = 24;

type
  TUpdateRelease = record
    Tag: string;            // 'v0.3.2' (dev channel: 'v0.3.2.57')
    Version: string;        // Four numeric components with a leading v
    HtmlUrl: string;        // release page
    AssetName: string;
    AssetUrl: string;
    AssetSize: Int64;
    AssetSha256: string;    // lowercase hex, '' when GitHub gave no digest
    /// <summary>The user agreed to install a package that has no digest to
    /// check it against; without it DownloadAsset refuses such a package.</summary>
    AllowUnverified: Boolean;
  end;

  TUpdateSettings = record
    CheckOnStart: Boolean;
    /// <summary>Toast "checking github.com for updates" when the startup check
    /// goes online, so the network access is never silent.</summary>
    ShowCheckNotice: Boolean;
    LastCheck: TDateTime;   // 0 = never
    SkipVersion: string;    // '' = none
    /// <summary>Follow the development builds instead of the releases.</summary>
    DevChannel: Boolean;
    /// <summary>Version that ran last: a newer running version means the
    /// program was updated since, and the "updated" dialog is due.</summary>
    LastRunVersion: string;
  end;

  /// <summary>Progress/abort hook for DownloadAsset: return False to abort.</summary>
  TUpdateProgress = reference to function(ADone, ATotal: Int64): Boolean;

/// <summary>'v1.2.3' / '1.2.3' -> 1,2,3. False for anything else.</summary>
function TryParseVersion(const AText: string; out AMajor, AMinor, APatch: Integer): Boolean;
/// <summary>'v1.2.3' / '1.2.3.45' -> 1,2,3,45 (build 0 when absent). The build
/// number is only set by development builds, which therefore sort above the
/// release they branch from and below the next one.</summary>
function TryParseVersionBuild(const AText: string; out AMajor, AMinor, APatch,
  ABuild: Integer): Boolean;
/// <summary>-1 / 0 / 1 like CompareStr. Unparsable sorts lowest.</summary>
function CompareVersions(const A, B: string): Integer;
function IsNewerVersion(const ACandidate, ACurrent: string): Boolean;
/// <summary>Progress of a download for a notice: "45%", or megabytes
/// ("12.3 MB") when the total size is unknown.</summary>
function DownloadProgressText(ADone, ATotal: Int64): string;
/// <summary>True for a development build: a version with a build number above 0.</summary>
function IsDevVersion(const AVersion: string): Boolean;
/// <summary>The sections of a changelog ("## v1.2.3 - date", "## Dev v1.2.3.4 - date")
/// whose version is above AFromVersion and not above AToVersion, in file order,
/// each with its heading. '' when there is none (Unreleased never counts).</summary>
function ChangelogSince(const AChangelog, AFromVersion, AToVersion: string): string;
/// <summary>Save the current update notes beside the program or in the
/// settings folder. Return the source log if neither location is writable.</summary>
function SaveWhatsNew(const AAppDir, AConfigDir, ALocale, APrevious, ACurrent,
  ATitle: string): string;

/// <summary>vMajor.Minor.Patch.Build, or an empty string for an invalid version.</summary>
function NormalizeVersion(const AText: string): string;
function FileVersionString(const AExeFile: string): string;
function AppVersionString: string;
function AppVersionNumber: string;

/// <summary>Parses a GitHub "get latest release" response. False for drafts,
/// prereleases, a malformed tag or no asset named exactly
/// cUpdateAssetPrefix + tag + AAssetSuffix (MTN2-v0.3.2-win64.zip) -- an
/// exact name, so another package in the same release (the portable
/// MTN2-v0.3.2-win64-portable.zip, or any future *-win64.zip) is never
/// picked up in its place.</summary>
function ParseLatestReleaseJson(const AJson, AAssetSuffix: string;
  out ARelease: TUpdateRelease): Boolean;
/// <summary>Parses the dev channel's rolling prerelease: the version comes from
/// the package name MTN2-v&lt;M.m.p.build&gt;-win64.zip (the tag is the fixed
/// cUpdateDevTag); the highest one wins. False for drafts and when no package
/// carries four numbers (build 0 is the first build after a release tag).</summary>
function ParseDevReleaseJson(const AJson, AAssetSuffix: string;
  out ARelease: TUpdateRelease): Boolean;
function FetchLatestRelease(out ARelease: TUpdateRelease; out AError: string): Boolean; overload;
function FetchLatestRelease(ADevChannel: Boolean; out ARelease: TUpdateRelease;
  out AError: string): Boolean; overload;

function FileSha256(const AFileName: string): string;
function DownloadAsset(const ARelease: TUpdateRelease; const ADestFile: string;
  const AProgress: TUpdateProgress; out AError: string): Boolean;

/// <summary>Unpacks the package AZipFile (a zip, or a tar.gz on POSIX) into
/// AStagingDir (recreated). Requires the program file at the package root and
/// rejects entries escaping the folder.</summary>
function ExtractUpdate(const AZipFile, AStagingDir: string; out AError: string): Boolean;
/// <summary>Moves every file under AStagingDir into AAppDir (same relative
/// path), renaming each replaced file to *.old first. All-or-nothing.</summary>
function ApplyStagedUpdate(const AStagingDir, AAppDir: string; out AError: string): Boolean;
/// <summary>Deletes X.old / X.oldNNN left by ApplyStagedUpdate where X exists,
/// and a leftover staging folder. Locked files are skipped silently.</summary>
procedure CleanupOldFiles(const AAppDir: string);
function CanWriteToDir(const ADir: string): Boolean;
/// <summary>True for a program installed from a package (.deb, .rpm): the
/// package manager updates it, not this updater.</summary>
function UpdatesManagedByPackage(const AAppDir: string): Boolean;

function AppDir: string;
function StagingDir: string;
/// <summary>Starts AExeFile with --wait-pid <this process>; the new process
/// waits for this one to exit before taking the single-instance lock.</summary>
function RestartApplication(const AExeFile: string; out AError: string): Boolean;
/// <summary>Called first thing in the dpr: honours --wait-pid.</summary>
procedure WaitForPreviousInstanceFromCommandLine;
/// <summary>The folders and files named on the command line; the updater and
/// display switches are not targets.</summary>
function StartupTargetsArgument: TStartupTargets;
/// <summary>True when the process was started with --no-skia.</summary>
function NoSkiaRequested: Boolean;
/// <summary>True when the process was started with --fps: frames per second
/// and frame times in the window caption.</summary>
function FpsRequested: Boolean;

function DefaultUpdateSettings: TUpdateSettings;
function LoadUpdateSettings: TUpdateSettings;
procedure SaveUpdateSettings(const ASettings: TUpdateSettings);
/// <summary>update.json text -> settings; missing fields and bad JSON keep
/// the defaults.</summary>
function ParseUpdateSettingsJson(const AJson: string): TUpdateSettings;
function UpdateSettingsToJson(const ASettings: TUpdateSettings): string;
function UpdateCheckDue(const ASettings: TUpdateSettings; ANow: TDateTime): Boolean;

implementation

uses
  uPlatformInfo,
  uPlatformUpdate, System.Math, System.IOUtils, System.JSON, System.Hash, System.Generics.Collections,
  System.DateUtils, System.Net.HttpClient, System.Net.URLClient,
  uSession, uVfsUtils, uConfigLocation;

function TryParseVersion(const AText: string; out AMajor, AMinor, APatch: Integer): Boolean;
var
  S: string;
  Parts: TArray<string>;
begin
  AMajor := 0;
  AMinor := 0;
  APatch := 0;
  S := Trim(AText);
  if (S <> '') and CharInSet(S[1], ['v', 'V']) then
    Delete(S, 1, 1);
  Parts := S.Split(['.']);
  Result := (Length(Parts) = 3) and TryStrToInt(Parts[0], AMajor) and
    TryStrToInt(Parts[1], AMinor) and TryStrToInt(Parts[2], APatch) and
    (AMajor >= 0) and (AMinor >= 0) and (APatch >= 0);
end;

function TryParseVersionBuild(const AText: string; out AMajor, AMinor, APatch,
  ABuild: Integer): Boolean;
var
  S: string;
  Parts: TArray<string>;
begin
  AMajor := 0;
  AMinor := 0;
  APatch := 0;
  ABuild := 0;
  S := Trim(AText);
  if (S <> '') and CharInSet(S[1], ['v', 'V']) then
    Delete(S, 1, 1);
  Parts := S.Split(['.']);
  Result := (Length(Parts) in [3, 4]) and TryStrToInt(Parts[0], AMajor) and
    TryStrToInt(Parts[1], AMinor) and TryStrToInt(Parts[2], APatch) and
    (AMajor >= 0) and (AMinor >= 0) and (APatch >= 0);
  if Result and (Length(Parts) = 4) then
    Result := TryStrToInt(Parts[3], ABuild) and (ABuild >= 0);
end;

function CompareVersions(const A, B: string): Integer;
var
  A1, A2, A3, A4, B1, B2, B3, B4: Integer;
  OkA, OkB: Boolean;
begin
  OkA := TryParseVersionBuild(A, A1, A2, A3, A4);
  OkB := TryParseVersionBuild(B, B1, B2, B3, B4);
  if not OkA or not OkB then
    Exit(Ord(OkA) - Ord(OkB));
  if A1 <> B1 then Exit(Ord(A1 > B1) * 2 - 1);
  if A2 <> B2 then Exit(Ord(A2 > B2) * 2 - 1);
  if A3 <> B3 then Exit(Ord(A3 > B3) * 2 - 1);
  if A4 <> B4 then Exit(Ord(A4 > B4) * 2 - 1);
  Result := 0;
end;

function DownloadProgressText(ADone, ATotal: Int64): string;
begin
  if ATotal > 0 then
    Result := IntToStr(EnsureRange(ADone * 100 div ATotal, 0, 100)) + '%'
  else
    Result := FormatFloat('0.0', ADone / (1024 * 1024)) + ' MB';
end;

function IsDevVersion(const AVersion: string): Boolean;
var
  M, N, P, B: Integer;
begin
  Result := TryParseVersionBuild(AVersion, M, N, P, B) and (B > 0);
end;

function IsNewerVersion(const ACandidate, ACurrent: string): Boolean;
var
  M, N, P, B: Integer;
begin
  Result := TryParseVersionBuild(ACandidate, M, N, P, B) and
    (CompareVersions(ACandidate, ACurrent) > 0);
end;

function ChangelogSince(const AChangelog, AFromVersion, AToVersion: string): string;
const
  cHead = '## ';
  cDev = 'Dev ';
var
  Lines: TArray<string>;
  Kept: TStringList;
  Line, Ver: string;
  Keep: Boolean;
  M, N, P, B, Sp: Integer;
begin
  Lines := AChangelog.Replace(#13#10, #10).Split([#10]);
  Kept := TStringList.Create;
  try
    Keep := False;
    for Line in Lines do
    begin
      if Line.StartsWith(cHead) then
      begin
        Ver := Trim(Copy(Line, Length(cHead) + 1, MaxInt));
        if Ver.StartsWith(cDev) then
          Ver := Trim(Copy(Ver, Length(cDev) + 1, MaxInt));
        Sp := Pos(' ', Ver);
        if Sp > 0 then
          Ver := Copy(Ver, 1, Sp - 1);
        Keep := TryParseVersionBuild(Ver, M, N, P, B) and
          IsNewerVersion(Ver, AFromVersion) and not IsNewerVersion(Ver, AToVersion);
      end;
      if Keep then
        Kept.Add(Line);
    end;
    while (Kept.Count > 0) and (Trim(Kept[Kept.Count - 1]) = '') do
      Kept.Delete(Kept.Count - 1);
    Result := Kept.Text.TrimRight([#13, #10]).Replace(sLineBreak, #10);
  finally
    Kept.Free;
  end;
end;

function SaveWhatsNew(const AAppDir, AConfigDir, ALocale, APrevious, ACurrent,
  ATitle: string): string;
var
  Source, Sections, Page: string;

  function TrySave(const ADir: string): string;
  begin
    Result := '';
    if ADir = '' then
      Exit;
    try
      if not ForceDirectories(ADir) then
        Exit;
      Result := TPath.Combine(ADir, 'WHATS_NEW.md');
      TFile.WriteAllText(Result, Page, TEncoding.UTF8);
    except
      on Exception do
        Result := '';
    end;
  end;

begin
  Result := '';
  Source := TPath.Combine(AAppDir, 'CHANGELOG.' + ALocale + '.md');
  if SameText(ALocale, 'en') or not TFile.Exists(Source) then
    Source := TPath.Combine(AAppDir, 'CHANGELOG.md');
  if not TFile.Exists(Source) then
    Exit;
  try
    Sections := ChangelogSince(TFile.ReadAllText(Source, TEncoding.UTF8), APrevious, ACurrent);
  except
    on Exception do
      Exit;
  end;
  if Sections = '' then
    Exit;
  Page := '# ' + ATitle + sLineBreak + sLineBreak + Sections + sLineBreak;
  Result := TrySave(AAppDir);
  if Result = '' then
    Result := TrySave(AConfigDir);
  if Result = '' then
    Result := Source;
end;

function NormalizeVersion(const AText: string): string;
var
  M, N, P, B: Integer;
begin
  if TryParseVersionBuild(AText, M, N, P, B) then
    Result := Format('v%d.%d.%d.%d', [M, N, P, B])
  else
    Result := '';
end;

function FileVersionString(const AExeFile: string): string;
begin
  Result := NormalizeVersion(PlatformFileVersion(AExeFile));
end;

function AppVersionNumber: string;
begin
  Result := PlatformFileVersion(PlatformExePath);
end;

function AppVersionString: string;
begin
  Result := NormalizeVersion(AppVersionNumber);
end;

function ParseLatestReleaseJson(const AJson, AAssetSuffix: string;
  out ARelease: TUpdateRelease): Boolean;
var
  Val: TJSONValue;
  Root, Asset: TJSONObject;
  Assets: TJSONArray;
  I: Integer;
  Digest: string;
begin
  Result := False;
  ARelease := Default(TUpdateRelease);
  Val := TJSONObject.ParseJSONValue(AJson);
  try
    if not (Val is TJSONObject) then
      Exit;
    Root := TJSONObject(Val);
    if Root.GetValue<Boolean>('draft', False) or Root.GetValue<Boolean>('prerelease', False) then
      Exit;
    ARelease.Tag := Root.GetValue<string>('tag_name', '');
    ARelease.Version := NormalizeVersion(ARelease.Tag);
    if (ARelease.Version = '') or IsDevVersion(ARelease.Version) then
      Exit;
    ARelease.HtmlUrl := Root.GetValue<string>('html_url', '');
    if not Root.TryGetValue<TJSONArray>('assets', Assets) then
      Exit;
    for I := 0 to Assets.Count - 1 do
    begin
      if not (Assets.Items[I] is TJSONObject) then
        Continue;
      Asset := TJSONObject(Assets.Items[I]);
      if not SameText(Asset.GetValue<string>('name', ''),
        cUpdateAssetPrefix + ARelease.Tag + AAssetSuffix) then
        Continue;
      ARelease.AssetName := Asset.GetValue<string>('name', '');
      ARelease.AssetUrl := Asset.GetValue<string>('browser_download_url', '');
      ARelease.AssetSize := Asset.GetValue<Int64>('size', 0);
      Digest := Asset.GetValue<string>('digest', '');
      if Digest.StartsWith('sha256:', True) then
        ARelease.AssetSha256 := LowerCase(Copy(Digest, 8, MaxInt));
      Exit(ARelease.AssetUrl <> '');
    end;
  finally
    Val.Free;
  end;
end;

function ParseDevReleaseJson(const AJson, AAssetSuffix: string;
  out ARelease: TUpdateRelease): Boolean;
var
  Val: TJSONValue;
  Root, Asset: TJSONObject;
  Assets: TJSONArray;
  I: Integer;
  Name, Middle, Digest, Version: string;
  Best: TUpdateRelease;
begin
  Result := False;
  ARelease := Default(TUpdateRelease);
  Best := Default(TUpdateRelease);
  Val := TJSONObject.ParseJSONValue(AJson);
  try
    if not (Val is TJSONObject) then
      Exit;
    Root := TJSONObject(Val);
    if Root.GetValue<Boolean>('draft', False) then
      Exit;
    if not Root.TryGetValue<TJSONArray>('assets', Assets) then
      Exit;
    for I := 0 to Assets.Count - 1 do
    begin
      if not (Assets.Items[I] is TJSONObject) then
        Continue;
      Asset := TJSONObject(Assets.Items[I]);
      Name := Asset.GetValue<string>('name', '');
      if not (Name.StartsWith(cUpdateAssetPrefix + 'v', True) and
        Name.EndsWith(AAssetSuffix, True)) then
        Continue;
      Middle := Copy(Name, Length(cUpdateAssetPrefix) + 1,
        Length(Name) - Length(cUpdateAssetPrefix) - Length(AAssetSuffix));
      Version := NormalizeVersion(Middle);
      if (Length(Middle.Split(['.'])) <> 4) or (Version = '') then
        Continue;
      if (Best.AssetUrl <> '') and not IsNewerVersion(Version, Best.Version) then
        Continue;
      Best.Version := Version;
      Best.Tag := Version;
      Best.HtmlUrl := Root.GetValue<string>('html_url', '');
      Best.AssetName := Name;
      Best.AssetUrl := Asset.GetValue<string>('browser_download_url', '');
      Best.AssetSize := Asset.GetValue<Int64>('size', 0);
      Best.AssetSha256 := '';
      Digest := Asset.GetValue<string>('digest', '');
      if Digest.StartsWith('sha256:', True) then
        Best.AssetSha256 := LowerCase(Copy(Digest, 8, MaxInt));
    end;
    if Best.AssetUrl <> '' then
    begin
      ARelease := Best;
      Result := True;
    end;
  finally
    Val.Free;
  end;
end;

function NewHttpClient(AResponseTimeoutMs: Integer): THTTPClient;
begin
  Result := THTTPClient.Create;
  Result.UserAgent := 'MTN2-updater/' + AppVersionString;
  Result.ConnectionTimeout := 15000;
  Result.ResponseTimeout := AResponseTimeoutMs;
  Result.HandleRedirects := True;
end;

function FetchLatestRelease(out ARelease: TUpdateRelease; out AError: string): Boolean;
begin
  Result := FetchLatestRelease(False, ARelease, AError);
end;

function FetchLatestRelease(ADevChannel: Boolean; out ARelease: TUpdateRelease;
  out AError: string): Boolean;
var
  Http: THTTPClient;
  Resp: IHTTPResponse;
  Url, Body: string;
begin
  Result := False;
  AError := '';
  ARelease := Default(TUpdateRelease);
  if ADevChannel then
    Url := Format('https://api.github.com/repos/%s/releases/tags/%s',
      [cUpdateDevRepo, cUpdateDevTag])
  else
    Url := Format('https://api.github.com/repos/%s/releases/latest', [cUpdateRepo]);
  Http := NewHttpClient(20000);
  try
    try
      Resp := Http.Get(Url, nil,
        [TNetHeader.Create('Accept', 'application/vnd.github+json')]);
      if Resp.StatusCode <> 200 then
      begin
        AError := Format('GitHub: HTTP %d', [Resp.StatusCode]);
        Exit;
      end;
      Body := Resp.ContentAsString(TEncoding.UTF8);
      if ADevChannel then
        Result := ParseDevReleaseJson(Body, PlatformUpdateAssetSuffix, ARelease)
      else
        Result := ParseLatestReleaseJson(Body, PlatformUpdateAssetSuffix, ARelease);
      if not Result then
        AError := 'GitHub: no suitable release package';
    except
      on E: Exception do
        AError := E.Message;
    end;
  finally
    Http.Free;
  end;
end;

function FileSha256(const AFileName: string): string;
begin
  Result := LowerCase(THashSHA2.GetHashStringFromFile(AFileName, SHA256));
end;

function DownloadAsset(const ARelease: TUpdateRelease; const ADestFile: string;
  const AProgress: TUpdateProgress; out AError: string): Boolean;
var
  Http: THTTPClient;
  Resp: IHTTPResponse;
  Stream: TFileStream;
  Aborted: Boolean;
  Actual: string;
begin
  AError := '';
  Aborted := False;
  // A package is never fetched over a plain-text or non-HTTP scheme.
  if not ARelease.AssetUrl.StartsWith('https://', True) then
  begin
    AError := 'insecure download URL';
    Exit(False);
  end;
  if (ARelease.AssetSha256 = '') and not ARelease.AllowUnverified then
  begin
    AError := 'no checksum is published for this package';
    Exit(False);
  end;
  ForceDirectories(ExtractFileDir(ADestFile));
  Http := NewHttpClient(60000);
  try
    Http.ReceiveDataCallBack :=
      procedure(const Sender: TObject; AContentLength, AReadCount: Int64; var AAbort: Boolean)
      begin
        if Assigned(AProgress) and not AProgress(AReadCount, AContentLength) then
        begin
          Aborted := True;
          AAbort := True;
        end;
      end;
    Stream := TFileStream.Create(ADestFile, fmCreate);
    try
      try
        Resp := Http.Get(ARelease.AssetUrl, Stream);
        if Aborted then
          AError := 'cancelled'
        else if Resp.StatusCode <> 200 then
          AError := Format('HTTP %d', [Resp.StatusCode]);
      except
        on E: Exception do
          if Aborted then
            AError := 'cancelled'
          else
            AError := E.Message;
      end;
    finally
      Stream.Free;
    end;
  finally
    Http.Free;
  end;
  if AError = '' then
  begin
    Actual := FileSha256(ADestFile);
    if (ARelease.AssetSha256 <> '') and not SameText(Actual, ARelease.AssetSha256) then
      AError := 'sha256 mismatch'
    else if (ARelease.AssetSize > 0) and (TFile.GetSize(ADestFile) <> ARelease.AssetSize) then
      AError := 'size mismatch';
  end;
  Result := AError = '';
  if not Result then
    System.SysUtils.DeleteFile(ADestFile);
end;

function ExtractUpdate(const AZipFile, AStagingDir: string; out AError: string): Boolean;
var
  Main: string;
begin
  Result := False;
  AError := '';
  try
    if TDirectory.Exists(AStagingDir) then
      TDirectory.Delete(AStagingDir, True);
    ForceDirectories(AStagingDir);
    if not PlatformUnpackPackage(AZipFile, AStagingDir, AError) then
      Exit;
    Main := PlatformUpdateMainFile;
    if not TFile.Exists(TPath.Combine(AStagingDir, Main)) then
    begin
      AError := 'package has no ' + Main;
      Exit;
    end;
    Result := True;
  except
    on E: Exception do
      AError := E.Message;
  end;
end;

type
  TAppliedFile = record
    Target: string;
    Backup: string;  // '' when the target did not exist before
  end;

function FreeBackupName(const ATarget: string): string;
var
  N: Integer;
begin
  Result := ATarget + '.old';
  if not FileExists(Result) or System.SysUtils.DeleteFile(Result) then
    Exit;
  // A previous .old is still locked (the process that loaded it is alive).
  for N := 1 to 999 do
  begin
    Result := ATarget + '.old' + IntToStr(N);
    if not FileExists(Result) or System.SysUtils.DeleteFile(Result) then
      Exit;
  end;
  Result := '';
end;

procedure RestoreAppliedFile(const AItem: TAppliedFile; var AError: string);
var
  Aside, MoveError: string;
begin
  if AItem.Backup = '' then
  begin
    // This file did not exist before the update.
    System.SysUtils.DeleteFile(AItem.Target);
    Exit;
  end;
  Aside := AItem.Target + '.undo';
  if not PlatformMoveFile(AItem.Target, Aside, False, MoveError) then
  begin
    // The new file is still at the live name.
    if AError = '' then
      AError := MoveError;
    Exit;
  end;
  if not PlatformMoveFile(AItem.Backup, AItem.Target, False, MoveError) then
  begin
    if AError = '' then
      AError := 'could not restore ' + AItem.Target;
    // The new file is at Aside. Put it back so the live name is not empty.
    if not PlatformMoveFile(Aside, AItem.Target, False, MoveError) then
      AError := AError + '; ' + MoveError;
    Exit;
  end;
  System.SysUtils.DeleteFile(Aside);
end;

function ApplyStagedUpdate(const AStagingDir, AAppDir: string; out AError: string): Boolean;
var
  Files: TArray<string>;
  Done: TArray<TAppliedFile>;
  Src, Rel, Root, MoveError: string;
  Item: TAppliedFile;
  I: Integer;
begin
  Result := False;
  AError := '';
  Root := IncludeTrailingPathDelimiter(TPath.GetFullPath(AStagingDir));
  Files := TDirectory.GetFiles(AStagingDir, '*', TSearchOption.soAllDirectories);
  SetLength(Done, 0);
  try
    for Src in Files do
    begin
      Rel := Copy(TPath.GetFullPath(Src), Length(Root) + 1, MaxInt);
      Item.Target := TPath.Combine(AAppDir, Rel);
      Item.Backup := '';
      ForceDirectories(ExtractFileDir(Item.Target));
      if FileExists(Item.Target) then
      begin
        Item.Backup := FreeBackupName(Item.Target);
        if (Item.Backup = '') or
           not PlatformMoveFile(Item.Target, Item.Backup, False, MoveError) then
        begin
          AError := Format('%s: %s', [Rel, MoveError]);
          Exit;
        end;
      end;
      if not PlatformMoveFile(Src, Item.Target, True, MoveError) then
      begin
        AError := Format('%s: %s', [Rel, MoveError]);
        // The previous file is still at Item.Backup. Put it back; if that
        // fails too, say so instead of reporting a rollback that did not happen.
        if (Item.Backup <> '') and
          not PlatformMoveFile(Item.Backup, Item.Target, False, MoveError) then
          AError := AError + '; restore failed: ' + MoveError;
        Exit;
      end;
      SetLength(Done, Length(Done) + 1);
      Done[High(Done)] := Item;
    end;
    Result := True;
  finally
    if not Result then
    begin
      // Roll back in reverse. The new file is moved aside and put back if the
      // backup cannot return, so a failed restore does not leave the name empty.
      for I := High(Done) downto 0 do
        RestoreAppliedFile(Done[I], AError);
    end
    else
      try
        TDirectory.Delete(AStagingDir, True);
      except
        // harmless leftover; CleanupOldFiles retries on the next start
      end;
  end;
end;

procedure CleanupOldFiles(const AAppDir: string);
var
  F, Suffix: string;
  P, N: Integer;
begin
  if not TDirectory.Exists(AAppDir) then
    Exit;
  try
    for F in TDirectory.GetFiles(AAppDir, '*.old*', TSearchOption.soAllDirectories) do
    begin
      P := F.LastIndexOf('.old'); // 0-based: F[1..P] is the original name
      if P <= 0 then
        Continue;
      // Only X.old / X.old<digits>, and only while X itself exists: never
      // touch an unrelated user file that merely ends in .old.
      Suffix := Copy(F, P + 5, MaxInt);
      if (Suffix <> '') and not TryStrToInt(Suffix, N) then
        Continue;
      if FileExists(Copy(F, 1, P)) then
        System.SysUtils.DeleteFile(F);
    end;
    if TDirectory.Exists(TPath.Combine(AAppDir, cUpdateStagingDir)) then
      TDirectory.Delete(TPath.Combine(AAppDir, cUpdateStagingDir), True);
  except
    // best effort
  end;
end;

function CanWriteToDir(const ADir: string): Boolean;
begin
  Result := PlatformCanWriteToDir(ADir);
end;

function UpdatesManagedByPackage(const AAppDir: string): Boolean;
begin
  Result := PlatformUpdatesManagedByPackage(AAppDir);
end;

function AppDir: string;
begin
  Result := ExtractFileDir(PlatformExePath);
end;

function StagingDir: string;
begin
  Result := TPath.Combine(AppDir, cUpdateStagingDir);
end;

function RestartApplication(const AExeFile: string; out AError: string): Boolean;
begin
  Result := PlatformStartProcess(AExeFile,
    Format('%s %d', [cUpdateWaitPidSwitch, PlatformCurrentProcessId]), AError);
end;

procedure WaitForPreviousInstanceFromCommandLine;
var
  I: Integer;
  Pid: Cardinal;
begin
  for I := 1 to ParamCount - 1 do
    if SameText(ParamStr(I), cUpdateWaitPidSwitch) and
       TryStrToUInt(ParamStr(I + 1), Pid) then
    begin
      PlatformWaitForProcess(Pid, 30000);
      Exit;
    end;
end;

function StartupTargetsArgument: TStartupTargets;
var
  I: Integer;
  Parser: TStartupTargetParser;
begin
  Parser := Default(TStartupTargetParser);
  I := 1;
  while I <= ParamCount do
  begin
    if SameText(ParamStr(I), cUpdateWaitPidSwitch) then
      Inc(I)
    else if not ProfileArgument(I) then
      Parser.Take(ParamStr(I));
    Inc(I);
  end;
  Result := Parser.Targets;
end;

function SwitchRequested(const ASwitch: string): Boolean;
var
  I: Integer;
begin
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), ASwitch) then
      Exit(True);
  Result := False;
end;

function NoSkiaRequested: Boolean;
begin
  Result := SwitchRequested(cNoSkiaSwitch);
end;

function FpsRequested: Boolean;
begin
  Result := SwitchRequested(cFpsSwitch);
end;

function UpdateSettingsFile: string;
begin
  Result := TPath.Combine(ExtractFileDir(DefaultSessionFilePath), 'update.json');
end;

function DefaultUpdateSettings: TUpdateSettings;
begin
  Result.CheckOnStart := True;
  Result.ShowCheckNotice := True;
  Result.LastCheck := 0;
  Result.SkipVersion := '';
  Result.DevChannel := False;
  Result.LastRunVersion := '';
end;

function ParseUpdateSettingsJson(const AJson: string): TUpdateSettings;
var
  Val: TJSONValue;
  Root: TJSONObject;
  S: string;
begin
  Result := DefaultUpdateSettings;
  try
    Val := TJSONObject.ParseJSONValue(AJson);
    try
      if not (Val is TJSONObject) then
        Exit;
      Root := TJSONObject(Val);
      Result.CheckOnStart := Root.GetValue<Boolean>('checkOnStart', True);
      Result.ShowCheckNotice := Root.GetValue<Boolean>('showCheckNotice', True);
      Result.SkipVersion := Root.GetValue<string>('skipVersion', '');
      Result.DevChannel := Root.GetValue<Boolean>('devChannel', False);
      Result.LastRunVersion := Root.GetValue<string>('lastRunVersion', '');
      S := Root.GetValue<string>('lastCheck', '');
      if S <> '' then
        Result.LastCheck := ISO8601ToDate(S, False);
    finally
      Val.Free;
    end;
  except
    Result := DefaultUpdateSettings;
  end;
end;

function UpdateSettingsToJson(const ASettings: TUpdateSettings): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('checkOnStart', TJSONBool.Create(ASettings.CheckOnStart));
    Root.AddPair('showCheckNotice', TJSONBool.Create(ASettings.ShowCheckNotice));
    Root.AddPair('devChannel', TJSONBool.Create(ASettings.DevChannel));
    if ASettings.LastRunVersion <> '' then
      Root.AddPair('lastRunVersion', ASettings.LastRunVersion);
    if ASettings.LastCheck > 0 then
      Root.AddPair('lastCheck', DateToISO8601(ASettings.LastCheck, False));
    if ASettings.SkipVersion <> '' then
      Root.AddPair('skipVersion', ASettings.SkipVersion);
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function LoadUpdateSettings: TUpdateSettings;
begin
  Result := DefaultUpdateSettings;
  try
    if TFile.Exists(UpdateSettingsFile) then
      Result := ParseUpdateSettingsJson(TFile.ReadAllText(UpdateSettingsFile, TEncoding.UTF8));
  except
    Result := DefaultUpdateSettings;
  end;
end;

procedure SaveUpdateSettings(const ASettings: TUpdateSettings);
begin
  try
    ForceDirectories(ExtractFileDir(UpdateSettingsFile));
    WriteTextFileSafely(UpdateSettingsFile, UpdateSettingsToJson(ASettings), TEncoding.UTF8);
  except
    // settings are a convenience; never fail the caller over them
  end;
end;

function UpdateCheckDue(const ASettings: TUpdateSettings; ANow: TDateTime): Boolean;
begin
  Result := ASettings.CheckOnStart and
    ((ASettings.LastCheck <= 0) or (ASettings.LastCheck > ANow) or
     (HoursBetween(ANow, ASettings.LastCheck) >= cUpdateCheckIntervalHours));
end;

end.

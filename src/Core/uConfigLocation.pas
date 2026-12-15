unit uConfigLocation;

{ Centralized Configuration Directory Resolver for MTN2.
  Supports Standard Mode and Portable Mode (portable.dat).

  The folder of a normal installation is PlatformConfigDir: %APPDATA%\MTN2 on
  Windows, $XDG_CONFIG_HOME/mtn2 (default ~/.config/mtn2) on Linux. }

interface

uses
  System.SysUtils, System.IOUtils;

const
  cPortableMarkerName = 'portable.dat';
  cConfigDirEnvVar = 'MTN2_CONFIG_DIR';

function IsPortableMode: Boolean;
/// <summary>The folder of the running program, with a trailing separator.</summary>
function ProgramDirectory: string;
/// <summary>The portable.dat whose presence next to the program switches the
/// settings to the program's own folder.</summary>
function PortableMarkerPath: string;
/// <summary>The settings folder of a normal (not portable) installation;
/// not created.</summary>
function StandardConfigDirectory: string;
/// <summary>True while SetConfigDirectoryOverride redirects the settings.</summary>
function ConfigDirectoryIsOverridden: Boolean;
/// <summary>Points every settings file (keymap.json, session.json, ...) at
/// ADir instead of the user's folder; '' restores the normal choice. The test
/// runner uses it so the tests see the built-in defaults, not a developer's
/// own files.</summary>
procedure SetConfigDirectoryOverride(const ADir: string);
/// <summary>The folder SetConfigDirectoryOverride set, '' when there is none. A
/// test that points the settings elsewhere for a while gives this back
/// afterwards, so the folder of the test runner stays in force.</summary>
function ConfigDirectoryOverride: string;
/// <summary>Points the settings at the folder named by the MTN2_CONFIG_DIR
/// environment variable (blank: nothing changes). Runs once at start-up;
/// like SetConfigDirectoryOverride it takes the place of the normal and the
/// portable choice, so the "Settings location" switch is unavailable.</summary>
procedure ApplyConfigDirectoryEnvironment(const AValue: string);
function GetConfigDirectory: string;
function GetConfigFilePath(const AFileName: string): string;

function ValidProfileName(const AName: string): Boolean;
function ProfileArgument(I: Integer): Boolean;
procedure SaveNextProfile(const AName, ASource: string);
function ProfileInstanceSuffix: string;
function ProfileError: string;
function ActiveProfileName: string;
procedure SelectProfile(const ABase, AEnv: string; const Args: TArray<string>);

implementation

uses
  System.Hash, uPlatformInfo;

var
  GConfigDirOverride, GProfileError, GProfileName: string;
  GProfileArgs: TArray<Boolean>;

function ActiveProfileName: string;
begin
  Result := GProfileName;
end;

function ProfileError: string;
begin
  Result := GProfileError;
end;

function ProfileArgument(I: Integer): Boolean;
begin
  Result := (I > 0) and (I <= Length(GProfileArgs)) and GProfileArgs[I-1];
end;

function ProfileInstanceSuffix: string;
var
  Dir: string;
begin
  Dir := GConfigDirOverride;
  if Dir = '' then Exit('');
  {$IFDEF MSWINDOWS}
  Dir := UpperCase(Dir);
  {$ENDIF}
  Result := '-' + Copy(THashSHA2.GetHashString(Dir), 1, 24);
end;

function ValidProfileName(const AName: string): Boolean;
var
  C: Char;
  Base: string;
begin
  Result := False;
  if (AName = '') or (AName <> Trim(AName)) or (Length(AName) > 80) or
     (AName[1] = '-') or AName.EndsWith('.') then Exit;
  for C in AName do
    if (Ord(C) < 32) or CharInSet(C, ['<','>',':','"','/','\','|','?','*']) then Exit;
  Base := UpperCase(Trim(AName.Split(['.'])[0]));
  if (Base = 'CON') or (Base = 'PRN') or (Base = 'AUX') or (Base = 'NUL') or
     (Base = 'CONIN$') or (Base = 'CONOUT$') then Exit;
  if (Length(Base) = 4) and (Base.StartsWith('COM') or Base.StartsWith('LPT')) and
     CharInSet(Base[4], ['0'..'9', #$B9, #$B2, #$B3]) then Exit;
  Result := True;
end;

procedure CheckLink(const P: string);
var
  Attr: Integer;
begin
  Attr := FileGetAttr(P, False);
  if (Attr <> -1) and ((Attr and faSymLink) <> 0) then
    raise EArgumentException.Create('Profile links are not allowed');
end;

function PrepareProfile(const ABase, Name: string; Source: string; Save: Boolean): string;
var
  Root, Marker, Dest, FileName, Path: string;
begin
  if not ValidProfileName(Name) or ((Source <> '') and not ValidProfileName(Source)) then
    raise EArgumentException.Create('Invalid profile name');
  Root := TPath.Combine(ABase, 'profiles');
  Marker := TPath.Combine(ABase, 'active-profile.txt');
  CheckLink(Root);
  Dest := TPath.Combine(Root, Name);
  CheckLink(Dest);
  if Source <> '' then
  begin
    Source := TPath.Combine(Root, Source);
    CheckLink(Source);
    if not DirectoryExists(Source) or DirectoryExists(Dest) then
      raise EArgumentException.Create('Cloning requires an existing source and a new profile');
  end;
  TDirectory.CreateDirectory(Dest);
  if Source <> '' then
    for FileName in TArray<string>.Create('keymap.json', 'plugin-keys.json', 'markdown-colors.json') do
    begin
      Path := TPath.Combine(Source, FileName);
      CheckLink(Path);
      if FileExists(Path) then TFile.Copy(Path, TPath.Combine(Dest, FileName), False);
    end;
  if Save then
  begin
    CheckLink(Marker);
    TFile.WriteAllText(Marker, Name, TEncoding.UTF8);
  end;
  Result := Dest;
end;

function ProfileBase: string;
begin
  if IsPortableMode then Result := ProgramDirectory else Result := StandardConfigDirectory;
end;

procedure SaveNextProfile(const AName, ASource: string);
var
  Marker: string;
begin
  if (AName = '') and (ASource = '') then
  begin
    Marker := TPath.Combine(ProfileBase, 'active-profile.txt');
    if FileExists(Marker) then TFile.Delete(Marker);
  end
  else PrepareProfile(ProfileBase, AName, ASource, True);
end;

procedure SelectProfile(const ABase, AEnv: string; const Args: TArray<string>);
var
  I: Integer;
  Name, Source, Root, Marker: string;
  Save, Reset: Boolean;

  function ReadName: string;
  begin
    Inc(I);
    if (I >= Length(Args)) or not ValidProfileName(Args[I]) then
      raise EArgumentException.Create('Invalid or missing profile name');
    GProfileArgs[I] := True;
    Result := Args[I];
  end;

begin
  GProfileName := '';
  GProfileArgs := nil;
  SetLength(GProfileArgs, Length(Args));
  Name := '';
  Source := '';
  Save := False;
  Reset := False;
  I := 0;
  while I < Length(Args) do
  begin
    if Args[I] = '--' then Break;
    GProfileArgs[I] := True;
    if Args[I] = '--profile' then Name := ReadName
    else if Args[I] = '--clone-from' then Source := ReadName
    else if Args[I] = '--save-profile' then Save := True
    else if Args[I] = '--reset-profile' then Reset := True
    else GProfileArgs[I] := False;
    Inc(I);
  end;
  if ((Save or (Source <> '')) and (Name = '')) or (Reset and (Name <> '')) then
    raise EArgumentException.Create('Use --profile NAME with --save-profile or --clone-from NAME');
  Root := TPath.Combine(ABase, 'profiles');
  Marker := TPath.Combine(ABase, 'active-profile.txt');
  GConfigDirOverride := '';
  if Reset and FileExists(Marker) then TFile.Delete(Marker);
  if Name = '' then
  begin
    ApplyConfigDirectoryEnvironment(AEnv);
    if (GConfigDirOverride <> '') or Reset or not FileExists(Marker) then Exit;
    CheckLink(Marker);
    Name := TFile.ReadAllText(Marker, TEncoding.UTF8);
    if not ValidProfileName(Name) or not DirectoryExists(TPath.Combine(Root, Name)) then Exit;
  end;
  GConfigDirOverride := PrepareProfile(ABase, Name, Source, Save);
  GProfileName := Name;
end;

procedure SetConfigDirectoryOverride(const ADir: string);
begin
  GProfileName := '';
  GConfigDirOverride := ADir;
end;

function ConfigDirectoryOverride: string;
begin
  Result := GConfigDirOverride;
end;

procedure ApplyConfigDirectoryEnvironment(const AValue: string);
var
  Dir: string;
begin
  Dir := Trim(AValue);
  if Dir = '' then
    Exit;
  // A relative value is taken from the folder the program was started in.
  GConfigDirOverride := ExpandFileName(ExcludeTrailingPathDelimiter(Dir));
end;

function ProgramDirectory: string;
begin
  Result := ExtractFilePath(PlatformExePath);
end;

function PortableMarkerPath: string;
begin
  Result := TPath.Combine(ProgramDirectory, cPortableMarkerName);
end;

function StandardConfigDirectory: string;
begin
  Result := PlatformConfigDir;
end;

function ConfigDirectoryIsOverridden: Boolean;
begin
  Result := GConfigDirOverride <> '';
end;

function IsPortableMode: Boolean;
begin
  // Only the exe's own folder decides. The current directory is wherever
  // MTN2 happened to be started from (a console, a shortcut's "Start in"),
  // and a portable.dat lying there must not flip an installed copy into
  // writing its settings next to the exe.
  Result := FileExists(PortableMarkerPath);
end;

function GetConfigDirectory: string;
begin
  if GConfigDirOverride <> '' then
  begin
    Result := GConfigDirOverride;
    if not DirectoryExists(Result) then
      ForceDirectories(Result);
  end
  else if IsPortableMode then
  begin
    Result := ExtractFilePath(PlatformExePath);
    if Result = '' then
      Result := GetCurrentDir;
  end
  else
  begin
    Result := PlatformConfigDir;
    if not DirectoryExists(Result) then
      ForceDirectories(Result);
  end;
end;

function GetConfigFilePath(const AFileName: string): string;
begin
  Result := TPath.Combine(GetConfigDirectory, AFileName);
end;

procedure InitProfile;
var
  Args: TArray<string>;
  I: Integer;
  Base: string;
begin
  try
    SetLength(Args, ParamCount);
    for I := 1 to ParamCount do Args[I-1] := ParamStr(I);
    Base := ProfileBase;
    SelectProfile(Base, GetEnvironmentVariable(cConfigDirEnvVar), Args);
  except
    on E: Exception do GProfileError := E.Message;
  end;
end;

initialization
  InitProfile;

end.

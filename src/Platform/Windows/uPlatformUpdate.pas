unit uPlatformUpdate;

{ OS services the self-updater needs (Windows build). The Posix build lives
  in Platform\Posix; each project puts exactly one of the two directories on
  its unit search path. }

interface

/// <summary>Major.Minor.Release[.Build] of the program file; '' when it has no
/// version information. The build number is left out when it is 0.</summary>
function PlatformFileVersion(const AExeFile: string): string;

/// <summary>Ending of the release package name for this platform
/// (-win64.zip, -linux-x64.tar.gz).</summary>
function PlatformUpdateAssetSuffix: string;

/// <summary>Name of the program file a package must hold at its top level.</summary>
function PlatformUpdateMainFile: string;

/// <summary>Unpacks APackage into the existing folder AStagingDir; the top
/// folder of a tar.gz package is dropped. Refuses entries that would land
/// outside AStagingDir.</summary>
function PlatformUnpackPackage(const APackage, AStagingDir: string;
  out AError: string): Boolean;

/// <summary>Renames or moves a file, also across volumes. With AReplace an
/// existing destination is overwritten; without it the move fails instead.
/// The previous destination stays until the new file replaces it.</summary>
function PlatformMoveFile(const ASource, ADest: string; AReplace: Boolean;
  out AError: string): Boolean;

/// <summary>True when a file can be created in ADir.</summary>
/// <summary>Windows packages are zip archives the program updates itself: always False.</summary>
function PlatformUpdatesManagedByPackage(const AAppDir: string): Boolean;

function PlatformCanWriteToDir(const ADir: string): Boolean;

function PlatformCurrentProcessId: Cardinal;

/// <summary>Starts AExeFile with AArguments as a separate process in its own
/// folder; it outlives the caller.</summary>
function PlatformStartProcess(const AExeFile, AArguments: string;
  out AError: string): Boolean;

/// <summary>Nothing to do here: the process PlatformStartProcess starts is
/// already running. The POSIX build starts its program from this call.</summary>
procedure PlatformExecPendingStart;

/// <summary>Waits until the process has exited or ATimeoutMs passed.</summary>
procedure PlatformWaitForProcess(APid: Cardinal; ATimeoutMs: Cardinal);

implementation

uses
  System.SysUtils, System.IOUtils, System.Zip, Winapi.Windows, uVfsTypes,
  uPlatformFileOps;

function PlatformFileVersion(const AExeFile: string): string;
var
  Handle, Size, Len: DWORD;
  Buf: TBytes;
  Info: PVSFixedFileInfo;
begin
  Result := '';
  Size := GetFileVersionInfoSize(PChar(AExeFile), Handle);
  if Size = 0 then
    Exit;
  SetLength(Buf, Size);
  if not GetFileVersionInfo(PChar(AExeFile), 0, Size, @Buf[0]) then
    Exit;
  if not VerQueryValue(@Buf[0], '\', Pointer(Info), Len) or (Len < SizeOf(TVSFixedFileInfo)) then
    Exit;
  Result := Format('%d.%d.%d', [HiWord(Info.dwFileVersionMS), LoWord(Info.dwFileVersionMS),
    HiWord(Info.dwFileVersionLS)]);
  if LoWord(Info.dwFileVersionLS) <> 0 then
    Result := Result + '.' + IntToStr(LoWord(Info.dwFileVersionLS));
end;

function PlatformUpdateAssetSuffix: string;
begin
  Result := '-win64.zip';
end;

function PlatformUpdateMainFile: string;
begin
  Result := 'MTN2.exe';
end;

function PlatformUnpackPackage(const APackage, AStagingDir: string;
  out AError: string): Boolean;
var
  Zip: TZipFile;
  I: Integer;
  Name, Full, Root: string;
begin
  Result := False;
  AError := '';
  try
    Root := IncludeTrailingPathDelimiter(TPath.GetFullPath(AStagingDir));
    Zip := TZipFile.Create;
    try
      Zip.Open(APackage, zmRead);
      for I := 0 to Zip.FileCount - 1 do
      begin
        Name := StringReplace(Zip.FileNames[I], '/', PathDelim, [rfReplaceAll]);
        Full := TPath.GetFullPath(TPath.Combine(Root, Name));
        if not Full.StartsWith(Root, True) then
        begin
          AError := 'unsafe path in package: ' + Zip.FileNames[I];
          Exit;
        end;
      end;
      Zip.ExtractAll(AStagingDir);
    finally
      Zip.Free;
    end;
    Result := True;
  except
    on E: Exception do
      AError := E.Message;
  end;
end;

function MovePathExists(const APath: string): Boolean;
var
  Attr: DWORD;
begin
  Attr := GetFileAttributes(PChar(WinApiPath(APath)));
  Result := Attr <> INVALID_FILE_ATTRIBUTES;
end;

function PlainFile(const APath: string): Boolean;
var
  Attr: DWORD;
begin
  Attr := GetFileAttributes(PChar(WinApiPath(APath)));
  Result := (Attr <> INVALID_FILE_ATTRIBUTES) and
    (Attr and (FILE_ATTRIBUTE_DIRECTORY or FILE_ATTRIBUTE_REPARSE_POINT) = 0);
end;

function FlushCopied(const APath: string; out ACode: DWORD): Boolean;
var
  Handle: THandle;
begin
  ACode := 0;
  Handle := CreateFile(PChar(WinApiPath(APath)), GENERIC_WRITE, FILE_SHARE_READ,
    nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if Handle = INVALID_HANDLE_VALUE then
  begin
    ACode := GetLastError;
    Exit(False);
  end;
  Result := FlushFileBuffers(Handle);
  if not Result then
    ACode := GetLastError;
  CloseHandle(Handle);
end;

function PlatformMoveFile(const ASource, ADest: string; AReplace: Boolean;
  out AError: string): Boolean;
var
  Flags, Code: DWORD;
  Staged: string;
  I: Integer;
begin
  AError := '';
  // WinApiPath keeps long paths working and a space or dot at the end of a name.
  // A rename that changes only the letter case finds the source itself under
  // the new name. Without REPLACE_EXISTING, MoveFileEx still refuses any other
  // file there.
  if (not AReplace) and MovePathExists(ADest) and
    not PlatformIsCaseOnlyRename(ASource, ADest) then
  begin
    AError := SysErrorMessage(ERROR_ALREADY_EXISTS);
    Exit(False);
  end;
  Flags := 0;
  if AReplace then
    Flags := MOVEFILE_REPLACE_EXISTING;
  // COPY_ALLOWED would copy onto an existing file and can empty it before the
  // copy finishes. A rename is one step. Across volumes a file is copied
  // beside the destination and that copy is renamed into place. A folder is
  // not copied over; the destination stays.
  if MoveFileEx(PChar(WinApiPath(ASource)), PChar(WinApiPath(ADest)), Flags) then
    Exit(True);
  Code := GetLastError;
  if (Code <> ERROR_NOT_SAME_DEVICE) or not PlainFile(ASource) then
  begin
    AError := SysErrorMessage(Code);
    Exit(False);
  end;
  Staged := '';
  for I := 0 to 99 do
  begin
    if I = 0 then
      Staged := ADest + '.mtntmp'
    else
      Staged := ADest + '.mtntmp' + IntToStr(I);
    if not MovePathExists(Staged) then
      Break;
    Staged := '';
  end;
  if Staged = '' then
  begin
    AError := SysErrorMessage(ERROR_ALREADY_EXISTS);
    Exit(False);
  end;
  if not CopyFile(PChar(WinApiPath(ASource)), PChar(WinApiPath(Staged)), True) then
  begin
    Code := GetLastError;
    DeleteFile(PChar(WinApiPath(Staged)));
    AError := SysErrorMessage(Code);
    Exit(False);
  end;
  if not FlushCopied(Staged, Code) then
  begin
    DeleteFile(PChar(WinApiPath(Staged)));
    AError := SysErrorMessage(Code);
    Exit(False);
  end;
  if not MoveFileEx(PChar(WinApiPath(Staged)), PChar(WinApiPath(ADest)), Flags) then
  begin
    Code := GetLastError;
    DeleteFile(PChar(WinApiPath(Staged)));
    AError := SysErrorMessage(Code);
    Exit(False);
  end;
  // The new bytes are already at the destination. A source that cannot be
  // removed is a second copy of those bytes; reporting failure here would make
  // the caller put the previous file back over a destination that is already
  // the new one, and that put-back refuses to replace it.
  DeleteFile(PChar(WinApiPath(ASource)));
  Result := True;
end;

function PlatformUpdatesManagedByPackage(const AAppDir: string): Boolean;
begin
  Result := False;
end;

function PlatformCanWriteToDir(const ADir: string): Boolean;
var
  Probe: string;
  H: THandle;
begin
  Probe := TPath.Combine(ADir, '.mtn2-write-probe-' + IntToStr(GetCurrentProcessId));
  H := CreateFile(PChar(Probe), GENERIC_WRITE, 0, nil, CREATE_ALWAYS,
    FILE_ATTRIBUTE_TEMPORARY or FILE_FLAG_DELETE_ON_CLOSE, 0);
  Result := H <> INVALID_HANDLE_VALUE;
  if Result then
    CloseHandle(H);
end;

function PlatformCurrentProcessId: Cardinal;
begin
  Result := GetCurrentProcessId;
end;

function PlatformStartProcess(const AExeFile, AArguments: string;
  out AError: string): Boolean;
var
  Cmd: string;
  Si: TStartupInfo;
  Pi: TProcessInformation;
begin
  AError := '';
  Cmd := Format('"%s" %s', [AExeFile, AArguments]);
  UniqueString(Cmd);
  ZeroMemory(@Si, SizeOf(Si));
  Si.cb := SizeOf(Si);
  Result := CreateProcess(nil, PChar(Cmd), nil, nil, False, 0, nil,
    PChar(ExtractFileDir(AExeFile)), Si, Pi);
  if Result then
  begin
    CloseHandle(Pi.hThread);
    CloseHandle(Pi.hProcess);
  end
  else
    AError := SysErrorMessage(GetLastError);
end;

procedure PlatformExecPendingStart;
begin
end;

procedure PlatformWaitForProcess(APid: Cardinal; ATimeoutMs: Cardinal);
var
  H: THandle;
begin
  H := OpenProcess(SYNCHRONIZE, False, APid);
  if H <> 0 then
  begin
    WaitForSingleObject(H, ATimeoutMs);
    CloseHandle(H);
  end;
end;

end.

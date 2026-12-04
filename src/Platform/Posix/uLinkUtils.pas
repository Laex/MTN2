unit uLinkUtils;

{ Symlink and hardlink creation (POSIX build): symlink() and link(). Junctions
  exist only on Windows. The Windows build lives in Platform\Windows; each
  project puts exactly one of the two directories on its unit search path. }

interface

uses
  System.SysUtils, uVfsTypes;

type
  TLinkKind = (lkSymlinkFile, lkSymlinkDir, lkHardlink, lkJunction);

/// <summary>Creates a link at ALinkPath pointing at ATargetPath. Junctions are
/// reported as not supported.</summary>
function CreateFileLink(const ALinkPath, ATargetPath: string; AKind: TLinkKind;
  out AError: TVfsError): Boolean;

/// <summary>True when this process can create symbolic links (always).</summary>
function CanCreateSymlinks: Boolean;

/// <summary>Index of the "Create link" dropdown entry that fits the target: a
/// symlink to a file or to a folder.</summary>
function SuggestLinkTypeIndex(const ATargetPath, ALinkFolder: string): Integer;

/// <summary>True for a symbolic link whose target text can be read.</summary>
function IsRecreatableLink(const APath: string): Boolean;

/// <summary>Creates at ADst a symbolic link with the same target text as the
/// link at ASrc, replacing an existing node when AOverwrite is set. The
/// previous node is moved aside and put back when the new link cannot be
/// created. A directory that is not empty is left as it is. The target is
/// not followed or copied.</summary>
function CopyLinkNode(const ASrc, ADst: string; AOverwrite: Boolean;
  out AError: TVfsError): Boolean;

/// <summary>Reads the target text and kind of the link node at APath (the
/// target is not opened). False for anything but a symbolic link or junction.</summary>
function ReadLinkInfo(const APath: string; out ATarget: string;
  out AKind: TLinkKind): Boolean;

/// <summary>Points the symbolic link or junction at APath to ATarget, keeping
/// its kind. The link is recreated: the previous node is moved aside and put
/// back when the new one cannot be created. A junction takes an absolute
/// target only.</summary>
function SetLinkTarget(const APath, ATarget: string; out AError: TVfsError): Boolean;

/// <summary>Removes the link node at APath itself, not its target.</summary>
function DeleteLinkNode(const APath: string; out AError: TVfsError): Boolean;

implementation

uses
  System.IOUtils, Posix.Base, Posix.SysStat, Posix.Errno;

function c_symlink(ATarget, ALink: MarshaledAString): Integer; cdecl;
  external libc name 'symlink';
function c_readlink(APath, ABuf: MarshaledAString; ASize: NativeUInt): NativeInt; cdecl;
  external libc name 'readlink';
function c_unlink(APath: MarshaledAString): Integer; cdecl;
  external libc name 'unlink';
function c_link(AExisting, ANew: MarshaledAString): Integer; cdecl;
  external libc name 'link';
function c_rename(AOld, ANew: MarshaledAString): Integer; cdecl;
  external libc name 'rename';
function c_rmdir(APath: MarshaledAString): Integer; cdecl;
  external libc name 'rmdir';

function CanCreateSymlinks: Boolean;
begin
  Result := True;
end;

function SuggestLinkTypeIndex(const ATargetPath, ALinkFolder: string): Integer;
begin
  Result := Ord(TDirectory.Exists(ATargetPath));
end;

function CreateFileLink(const ALinkPath, ATargetPath: string; AKind: TLinkKind;
  out AError: TVfsError): Boolean;
var
  Target, Link: UTF8String;
begin
  AError := TVfsError.Ok;
  Target := UTF8String(ATargetPath);
  Link := UTF8String(ALinkPath);
  case AKind of
    lkSymlinkFile, lkSymlinkDir:
      begin
        Result := c_symlink(MarshaledAString(Target), MarshaledAString(Link)) = 0;
        if not Result then
          AError := TVfsError.Make(vecIOError,
            'Cannot create symbolic link: ' + SysErrorMessage(GetLastError),
            PathToFileUri(ALinkPath));
      end;
    lkHardlink:
      begin
        Result := c_link(MarshaledAString(Target), MarshaledAString(Link)) = 0;
        if not Result then
          AError := TVfsError.Make(vecIOError,
            'Cannot create hard link: ' + SysErrorMessage(GetLastError),
            PathToFileUri(ALinkPath));
      end;
  else
    Result := False;
    AError := TVfsError.Make(vecNotSupported, 'Junctions are not supported on this system',
      PathToFileUri(ALinkPath));
  end;
end;

function ReadLinkTarget(const APath: string; out ATarget: string): Boolean;
var
  P: UTF8String;
  Buf: TBytes;
  N: NativeInt;
begin
  ATarget := '';
  P := UTF8String(ExcludeTrailingPathDelimiter(APath));
  SetLength(Buf, 4096);
  N := c_readlink(MarshaledAString(P), MarshaledAString(@Buf[0]), Length(Buf));
  Result := (N > 0) and (N < Length(Buf));
  if Result then
    ATarget := TEncoding.UTF8.GetString(Buf, 0, N);
end;

function IsRecreatableLink(const APath: string): Boolean;
var
  Target: string;
begin
  Result := (APath <> '') and ReadLinkTarget(APath, Target);
end;

function NodeBytes(const APath: string): UTF8String;
begin
  Result := UTF8String(APath);
end;

function NodeExists(const APath: string): Boolean;
var
  St: _stat;
begin
  Result := lstat(MarshaledAString(NodeBytes(APath)), St) = 0;
end;

function MoveNode(const AFrom, ATo: string): Boolean;
begin
  Result := c_rename(MarshaledAString(NodeBytes(AFrom)),
    MarshaledAString(NodeBytes(ATo))) = 0;
end;

function RemoveNode(const APath: string): Boolean;
var
  St: _stat;
  P: UTF8String;
begin
  P := NodeBytes(APath);
  if lstat(MarshaledAString(P), St) <> 0 then
    Exit(True);
  if S_ISDIR(St.st_mode) then
    Result := c_rmdir(MarshaledAString(P)) = 0
  else
    Result := c_unlink(MarshaledAString(P)) = 0;
end;

function DirectoryHasEntries(const APath: string): Boolean;
var
  Found: TSearchRec;
begin
  Result := False;
  if FindFirst(IncludeTrailingPathDelimiter(APath) + '*', faAnyFile, Found) <> 0 then
    Exit;
  try
    repeat
      if (Found.Name <> '.') and (Found.Name <> '..') then
        Exit(True);
    until FindNext(Found) <> 0;
  finally
    FindClose(Found);
  end;
end;

function HoldPath(const APath: string; AIndex: Integer): string;
begin
  if AIndex = 0 then
    Result := APath + '.mtnhold'
  else
    Result := APath + '.mtnhold' + IntToStr(AIndex);
end;

function ReadLinkInfo(const APath: string; out ATarget: string;
  out AKind: TLinkKind): Boolean;
begin
  Result := ReadLinkTarget(APath, ATarget);
  // A Posix symlink has one kind; the folder flavour only names what it points at.
  if Result and TDirectory.Exists(APath) then
    AKind := lkSymlinkDir
  else
    AKind := lkSymlinkFile;
end;

// Creates at ADst a symbolic link to ATarget; an existing node is replaced
// only with AOverwrite and comes back when the new link fails.
function PlaceLinkNode(const ADst, ATarget: string; AOverwrite: Boolean;
  out AError: TVfsError): Boolean;
var
  Node, Hold, RemoveMsg: string;
  St: _stat;
  I: Integer;
  Parked: Boolean;

  procedure RestoreHold;
  begin
    RemoveNode(Node);
    if not MoveNode(Hold, Node) then
    begin
      if AError.Message <> '' then
        AError.Message := AError.Message + '; the previous file is at ' + Hold
      else
        AError := TVfsError.Make(vecIOError, 'Cannot restore the previous file: ' +
          SysErrorMessage(GetLastError), PathToFileUri(Hold));
    end;
  end;

begin
  AError := TVfsError.Ok;
  Node := ExcludeTrailingPathDelimiter(ADst);
  Parked := False;
  Hold := '';
  if lstat(MarshaledAString(NodeBytes(Node)), St) = 0 then
  begin
    if not AOverwrite then
    begin
      AError := TVfsError.Make(vecAlreadyExists, 'Destination already exists',
        PathToFileUri(ADst));
      Exit(False);
    end;
    // lstat reports a symlink to a directory as a link, so only a real
    // directory can hold entries that must stay put.
    if S_ISDIR(St.st_mode) and DirectoryHasEntries(Node) then
    begin
      AError := TVfsError.Make(vecIOError, 'Cannot replace the destination: ' +
        SysErrorMessage(ENOTEMPTY), PathToFileUri(ADst));
      Exit(False);
    end;
    for I := 0 to 99 do
    begin
      Hold := HoldPath(Node, I);
      if NodeExists(Hold) then
        Continue;
      if MoveNode(Node, Hold) then
      begin
        Parked := True;
        Break;
      end;
      AError := TVfsError.Make(vecIOError, 'Cannot replace the destination: ' +
        SysErrorMessage(GetLastError), PathToFileUri(ADst));
      Exit(False);
    end;
    if not Parked then
    begin
      AError := TVfsError.Make(vecIOError, 'Cannot replace the destination',
        PathToFileUri(ADst));
      Exit(False);
    end;
  end;
  try
    Result := CreateFileLink(Node, ATarget, lkSymlinkFile, AError);
  except
    on E: Exception do
    begin
      Result := False;
      AError := TVfsError.Make(vecIOError, E.Message, PathToFileUri(ADst));
    end;
  end;
  if not Result then
  begin
    if Parked then
      RestoreHold;
    Exit(False);
  end;
  if Parked and not RemoveNode(Hold) then
  begin
    RemoveMsg := SysErrorMessage(GetLastError);
    RemoveNode(Node);
    if not MoveNode(Hold, Node) then
      AError := TVfsError.Make(vecIOError, 'Cannot restore the previous file: ' +
        SysErrorMessage(GetLastError), PathToFileUri(Hold))
    else
      AError := TVfsError.Make(vecIOError, 'Cannot remove the previous file: ' +
        RemoveMsg, PathToFileUri(ADst));
    Exit(False);
  end;
end;

function CopyLinkNode(const ASrc, ADst: string; AOverwrite: Boolean;
  out AError: TVfsError): Boolean;
var
  Target: string;
begin
  if not ReadLinkTarget(ASrc, Target) then
  begin
    AError := TVfsError.Make(vecIOError, 'Cannot read the link target', PathToFileUri(ASrc));
    Exit(False);
  end;
  Result := PlaceLinkNode(ADst, Target, AOverwrite, AError);
end;

function SetLinkTarget(const APath, ATarget: string; out AError: TVfsError): Boolean;
var
  Old: string;
begin
  if Trim(ATarget) = '' then
  begin
    AError := TVfsError.Make(vecNotSupported, 'The target is empty', PathToFileUri(APath));
    Exit(False);
  end;
  if not ReadLinkTarget(APath, Old) then
  begin
    AError := TVfsError.Make(vecIOError, 'Not a symbolic link', PathToFileUri(APath));
    Exit(False);
  end;
  Result := PlaceLinkNode(APath, Trim(ATarget), True, AError);
end;

function DeleteLinkNode(const APath: string; out AError: TVfsError): Boolean;
var
  P: UTF8String;
begin
  AError := TVfsError.Ok;
  P := UTF8String(ExcludeTrailingPathDelimiter(APath));
  Result := c_unlink(MarshaledAString(P)) = 0;
  if not Result then
    AError := TVfsError.Make(vecIOError, 'Cannot remove the link: ' +
      SysErrorMessage(GetLastError), PathToFileUri(APath));
end;

end.

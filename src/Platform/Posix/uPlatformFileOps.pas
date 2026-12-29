unit uPlatformFileOps;

{ Local-file operations whose behavior depends on the operating system:
  directory-entry attributes and times, attribute copy, and deletion (POSIX
  build). The Windows build lives in Platform\Windows; each project puts
  exactly one of the two directories on its unit search path. }

interface

uses
  System.SysUtils, System.Generics.Collections, uVfsTypes;

/// <summary>Fills the attribute flags and times of AEntry from a directory
/// scan record; Name, Extension, Size and IsDirectory are set by the caller.</summary>
procedure PlatformFillEntry(const SR: TSearchRec; var AEntry: TVfsEntry);

function PlatformCollectDirectoryEntries(const APath: string;
  AList: TList<TVfsEntry>; const AIsCancelled: TFunc<Boolean>;
  out AAccessDenied, ACancelled: Boolean): Boolean;

function PlatformStatPath(const APath: string; var AEntry: TVfsEntry): Boolean;

function PlatformFindFirstAny(const APattern: string; out ASR: TSearchRec): Integer;

/// <summary>Fills the attribute flags of AEntry from the file at APath.</summary>
procedure PlatformFillEntryByPath(const APath: string; var AEntry: TVfsEntry);

/// <summary>True when a FindFirst result code means "access denied".</summary>
function PlatformSearchDenied(ACode: Integer): Boolean;

/// <summary>The system error behind the code that ended a FindFirst/FindNext
/// loop, or 0 when the listing was read to its end. Call before anything else
/// can change errno.</summary>
function PlatformScanFailure(ACode: Integer): Integer;

/// <summary>Always False: there are no hidden system folders.</summary>
function PlatformIsProtectedSystemDir(const SR: TSearchRec): Boolean;

/// <summary>True when the scan record is a directory symbolic link, which a
/// recursive walk must not enter (it can point back at an ancestor).</summary>
function PlatformIsDirectoryLink(const SR: TSearchRec): Boolean;

/// <summary>True when E reports an access-denied failure of a file operation.</summary>
function PlatformIsAccessDenied(E: Exception): Boolean;

/// <summary>Copies the settable attributes (read-only, hidden, ...) or the
/// permission bits from ASrc to ADst; best effort.</summary>
procedure PlatformCopyAttributes(const ASrc, ADst: string);

/// <summary>True when the file at APath cannot be written to by its attributes.</summary>
function PlatformIsReadOnlyFile(const APath: string): Boolean;

/// <summary>True for a symbolic link, junction or other reparse point: a
/// node whose content lives elsewhere.</summary>
function PlatformIsReparsePoint(const APath: string): Boolean;

/// <summary>True for a file whose content is not on this computer and is
/// fetched from a cloud service when it is read (OneDrive, Dropbox and other
/// placeholders); always False on POSIX.</summary>
function PlatformIsCloudOnlyFile(const APath: string): Boolean;

/// <summary>Text of the system's "access denied" error.</summary>
function PlatformAccessDeniedText: string;

/// <summary>Removes the read-only attribute (the missing write permission on
/// POSIX) from APath; raises when that is not possible.</summary>
procedure PlatformClearReadOnly(const APath: string);

/// <summary>True for a regular file with an execute permission bit; always
/// False on Windows, where the file kind decides.</summary>
function PlatformIsExecutableFile(const APath: string): Boolean;

/// <summary>True for a symbolic link that must be removed as a single node
/// instead of being walked into.</summary>
function PlatformIsLinkNode(const APath: string): Boolean;

/// <summary>Removes one file or empty directory. A missing node counts as
/// removed.</summary>
function PlatformDeleteNode(const APath: string; AIsDir: Boolean;
  out AError: TVfsError): Boolean;

/// <summary>True when both paths reach one file or folder on disk, whatever
/// names lead there (symbolic or hard link, bind mount). False when either is
/// missing.</summary>
function PlatformIsSameFileObject(const AFirst, ASecond: string): Boolean;

/// <summary>Always False: names that differ in letter case are different
/// files.</summary>
function PlatformIsCaseOnlyRename(const ASrc, ADst: string): Boolean;

/// <summary>Size and last write time of the file at APath, following links.
/// The time is in system units, only to be compared with an earlier one.
/// False when they cannot be read.</summary>
function PlatformFileStamp(const APath: string; out ASize, ATime: Int64): Boolean;

/// <summary>Writes what the system still caches of the open file to the disk.
/// True also where the file system has no such request.</summary>
function PlatformFlushFile(AHandle: THandle): Boolean;

/// <summary>Names of the data streams a file holds besides its content, each
/// usable as APath + ':' + name; none where there are no such streams. False
/// when they could not be listed.</summary>
function PlatformFileStreams(const APath: string; out ANames: TArray<string>): Boolean;

/// <summary>True when the volume of the open file keeps extra data streams.</summary>
function PlatformKeepsStreams(AHandle: THandle): Boolean;

/// <summary>Lists the file shares exported by UNC host AServer; always False
/// on POSIX.</summary>
function PlatformListUncShares(const AServer: string;
  out ANames: TArray<string>; out ADenied: Boolean;
  out AErrorText: string): Boolean;

function PlatformFindIdentity(const APath: string): string;

implementation

uses
  Posix.Base, Posix.Errno, Posix.SysStat, Posix.Unistd, Posix.Stdio;

function c_rmdir(APath: MarshaledAString): Integer; cdecl;
  external libc name 'rmdir';
function c_unlink(APath: MarshaledAString): Integer; cdecl;
  external libc name 'unlink';

procedure PlatformFillEntry(const SR: TSearchRec; var AEntry: TVfsEntry);
begin
  {$WARN SYMBOL_PLATFORM OFF}
  // Dot-files are the hidden ones.
  AEntry.IsHidden := (Length(SR.Name) > 1) and (SR.Name[1] = '.');
  AEntry.IsReadOnly := (SR.Attr and faReadOnly) <> 0;
  AEntry.IsSystem := False;
  AEntry.IsArchive := False;
  AEntry.IsCompressed := False;
  AEntry.IsEncrypted := False;
  AEntry.IsTemporary := False;
  AEntry.IsOffline := False;
  AEntry.IsLink := (SR.Attr and faSymLink) <> 0;
  {$WARN SYMBOL_PLATFORM ON}
  AEntry.UnixMode := SR.Mode and $FFF;
  AEntry.ModificationTime := SR.TimeStamp;
  AEntry.CreationTime := AEntry.ModificationTime;
  AEntry.AccessTime := AEntry.ModificationTime;
end;

procedure PlatformFillEntryByPath(const APath: string; var AEntry: TVfsEntry);
var
  Attr: Integer;
begin
  {$WARN SYMBOL_PLATFORM OFF}
  Attr := FileGetAttr(APath);
  if Attr = -1 then
    Exit;
  AEntry.IsHidden := Copy(ExtractFileName(ExcludeTrailingPathDelimiter(APath)), 1, 1) = '.';
  AEntry.IsReadOnly := (Attr and faReadOnly) <> 0;
  AEntry.IsLink := (Attr and faSymLink) <> 0;
  {$WARN SYMBOL_PLATFORM ON}
end;

function SafeFileExtLower(const AName: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := Length(AName) downto 2 do
    if AName[I] = '.' then
      Exit(LowerCase(Copy(AName, I, Length(AName) - I + 1)));
end;

function PlatformCollectDirectoryEntries(const APath: string;
  AList: TList<TVfsEntry>; const AIsCancelled: TFunc<Boolean>;
  out AAccessDenied, ACancelled: Boolean): Boolean;
var
  SR: TSearchRec;
  Entry: TVfsEntry;
  Code: Integer;
begin
  Result := True;
  AAccessDenied := False;
  ACancelled := False;
  Code := FindFirst(IncludeTrailingPathDelimiter(APath) + '*', faAnyFile, SR);
  if PlatformSearchDenied(Code) then
  begin
    AAccessDenied := True;
    Exit(False);
  end;
  if Code <> 0 then
    Exit;
  try
    while Code = 0 do
    begin
      if Assigned(AIsCancelled) and AIsCancelled() then
      begin
        ACancelled := True;
        Result := False;
        Break;
      end;
      if (SR.Name <> '.') and (SR.Name <> '..') then
      begin
        Entry := Default(TVfsEntry);
        Entry.Name := SR.Name;
        Entry.IsDirectory := (SR.Attr and faDirectory) <> 0;
        PlatformFillEntry(SR, Entry);
        if Entry.IsDirectory then
        begin
          Entry.Size := -1;
          Entry.Extension := '';
        end
        else
        begin
          Entry.Size := SR.Size;
          Entry.Extension := SafeFileExtLower(SR.Name);
        end;
        AList.Add(Entry);
      end;
      Code := FindNext(SR);
    end;
  finally
    System.SysUtils.FindClose(SR);
  end;
end;

function PlatformStatPath(const APath: string; var AEntry: TVfsEntry): Boolean;

function PlatformFindFirstAny(const APattern: string; out ASR: TSearchRec): Integer;
var
  St: _stat;
  P: UTF8String;
begin
  P := UTF8String(ExcludeTrailingPathDelimiter(APath));
  if lstat(MarshaledAString(P), St) <> 0 then
    Exit(False);
  AEntry.IsLink := (St.st_mode and S_IFMT) = S_IFLNK;
  if AEntry.IsLink then
    stat(MarshaledAString(P), St);
  AEntry.IsDirectory := (St.st_mode and S_IFMT) = S_IFDIR;
  AEntry.IsHidden := Copy(ExtractFileName(ExcludeTrailingPathDelimiter(APath)), 1, 1) = '.';
  AEntry.UnixMode := St.st_mode and $FFF;
  AEntry.IsReadOnly := (St.st_mode and S_IWUSR) = 0;
  if AEntry.IsDirectory then
    AEntry.Size := -1
  else
    AEntry.Size := St.st_size;
  AEntry.ModificationTime := FileDateToDateTime(St.st_mtime);
  AEntry.CreationTime := AEntry.ModificationTime;
  AEntry.AccessTime := AEntry.ModificationTime;
  Result := True;
end;

function PlatformFindFirstAny(const APattern: string; out ASR: TSearchRec): Integer;
begin
  Result := FindFirst(APattern, faAnyFile, ASR);
end;

function PlatformSearchDenied(ACode: Integer): Boolean;
begin
  Result := (ACode = EACCES) or (ACode = EPERM);
end;

function PlatformScanFailure(ACode: Integer): Integer;
begin
  // The RTL returns -1 at the end of a listing or for no match, -2 when
  // reading failed (errno tells why), and errno when the folder did not open.
  if ACode = -1 then
    Exit(0);
  if ACode <> -2 then
    Exit(ACode);
  Result := GetLastError;
  if Result = 0 then
    Result := EIO;
end;

function PlatformIsProtectedSystemDir(const SR: TSearchRec): Boolean;
begin
  Result := False;
end;

function PlatformIsDirectoryLink(const SR: TSearchRec): Boolean;
begin
  {$WARN SYMBOL_PLATFORM OFF}
  Result := ((SR.Attr and faDirectory) <> 0) and ((SR.Attr and faSymLink) <> 0);
  {$WARN SYMBOL_PLATFORM ON}
end;

function PlatformIsAccessDenied(E: Exception): Boolean;
var
  Denied: string;
begin
  Denied := SysErrorMessage(EACCES);
  Result := ((E is EOSError) and
      ((EOSError(E).ErrorCode = EACCES) or (EOSError(E).ErrorCode = EPERM))) or
    ((Denied <> '') and (Pos(LowerCase(Denied), LowerCase(E.Message)) > 0));
end;

procedure PlatformCopyAttributes(const ASrc, ADst: string);
var
  St: _stat;
  Src, Dst: UTF8String;
begin
  Src := UTF8String(ASrc);
  Dst := UTF8String(ADst);
  if stat(MarshaledAString(Src), St) = 0 then
    chmod(MarshaledAString(Dst), St.st_mode and $FFF);
end;

function PlatformIsReadOnlyFile(const APath: string): Boolean;
var
  Attr: Integer;
begin
  {$WARN SYMBOL_PLATFORM OFF}
  Attr := FileGetAttr(APath);
  Result := (Attr <> -1) and ((Attr and faReadOnly) <> 0);
  {$WARN SYMBOL_PLATFORM ON}
end;

procedure PlatformClearReadOnly(const APath: string);
var
  St: _stat;
  P: UTF8String;
begin
  P := UTF8String(APath);
  if stat(MarshaledAString(P), St) <> 0 then
    RaiseLastOSError;
  if chmod(MarshaledAString(P), (St.st_mode and $FFF) or S_IWUSR) <> 0 then
    RaiseLastOSError;
end;

function PlatformIsExecutableFile(const APath: string): Boolean;
var
  St: _stat;
  P: UTF8String;
begin
  P := UTF8String(APath);
  Result := (stat(MarshaledAString(P), St) = 0) and
    ((St.st_mode and S_IFMT) = S_IFREG) and ((St.st_mode and $49) <> 0);
end;

function PlatformAccessDeniedText: string;
begin
  Result := SysErrorMessage(EACCES);
end;

function PlatformIsReparsePoint(const APath: string): Boolean;
begin
  Result := PlatformIsLinkNode(APath);
end;

function PlatformIsCloudOnlyFile(const APath: string): Boolean;
begin
  Result := False;
end;

function PlatformIsLinkNode(const APath: string): Boolean;
var
  St: _stat;
  P: UTF8String;
begin
  P := UTF8String(ExcludeTrailingPathDelimiter(APath));
  Result := (lstat(MarshaledAString(P), St) = 0) and
    ((St.st_mode and S_IFMT) = S_IFLNK);
end;

function PlatformDeleteNode(const APath: string; AIsDir: Boolean;
  out AError: TVfsError): Boolean;
var
  P: UTF8String;
  R, Code: Integer;
begin
  AError := TVfsError.Ok;
  P := UTF8String(ExcludeTrailingPathDelimiter(APath));
  if AIsDir then
    R := c_rmdir(MarshaledAString(P))
  else
    R := c_unlink(MarshaledAString(P));
  if R = 0 then
    Exit(True);
  Code := GetLastError;
  if (Code = ENOENT) or (Code = ENOTDIR) then
    Exit(True);
  if (Code = EACCES) or (Code = EPERM) or (Code = EROFS) then
    AError := TVfsError.Make(vecAccessDenied, SysErrorMessage(Code), PathToFileUri(APath))
  else
    AError := TVfsError.Make(vecIOError, SysErrorMessage(Code), PathToFileUri(APath));
  Result := False;
end;

function PlatformFindIdentity(const APath: string): string;
var
  St: _stat;
  P: UTF8String;
begin
  Result := '';
  P := UTF8String(APath);
  if (lstat(MarshaledAString(P), St) = 0) and (St.st_ino <> 0) then
    Result := UIntToStr(UInt64(St.st_dev)) + '/' + UIntToStr(UInt64(St.st_ino));
end;

function PlatformIsSameFileObject(const AFirst, ASecond: string): Boolean;
var
  A, B: _stat;
  First, Second: UTF8String;
begin
  First := UTF8String(AFirst);
  Second := UTF8String(ASecond);
  Result := (stat(MarshaledAString(First), A) = 0) and
    (stat(MarshaledAString(Second), B) = 0) and
    (A.st_dev = B.st_dev) and (A.st_ino = B.st_ino);
end;

function PlatformFileStamp(const APath: string; out ASize, ATime: Int64): Boolean;
var
  St: _stat;
  P: UTF8String;
begin
  P := UTF8String(APath);
  Result := stat(MarshaledAString(P), St) = 0;
  if not Result then
    Exit;
  ASize := St.st_size;
  ATime := Int64(St.st_mtime) * 1000000000 + Int64(St.st_mtimensec);
end;

function PlatformIsCaseOnlyRename(const ASrc, ADst: string): Boolean;
begin
  Result := False;
end;

function PlatformFlushFile(AHandle: THandle): Boolean;
var
  Code: Integer;
begin
  Result := fsync(Integer(AHandle)) = 0;
  if not Result then
  begin
    Code := GetLastError;
    Result := (Code = EINVAL) or (Code = EROFS) or (Code = ENOSYS);
  end;
end;

function PlatformFileStreams(const APath: string; out ANames: TArray<string>): Boolean;
begin
  ANames := nil;
  Result := True;
end;

function PlatformKeepsStreams(AHandle: THandle): Boolean;
begin
  Result := False;
end;

function PlatformListUncShares(const AServer: string;
  out ANames: TArray<string>; out ADenied: Boolean;
  out AErrorText: string): Boolean;
begin
  SetLength(ANames, 0);
  ADenied := False;
  AErrorText := 'Not supported';
  Result := False;
end;

end.

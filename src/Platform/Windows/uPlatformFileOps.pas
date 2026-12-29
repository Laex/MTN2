unit uPlatformFileOps;

{ Local-file operations whose behavior depends on the operating system:
  directory-entry attributes and times, attribute copy, and deletion with
  retry (Windows build). The POSIX build lives in Platform\Posix; each project
  puts exactly one of the two directories on its unit search path. }

interface

uses
  System.SysUtils, System.Generics.Collections, uVfsTypes;

/// <summary>Fills the attribute flags and times of AEntry from a directory
/// scan record; Name, Extension, Size and IsDirectory are set by the caller.</summary>
procedure PlatformFillEntry(const SR: TSearchRec; var AEntry: TVfsEntry);

/// <summary>Lists directory entries of APath into AList using the fastest
/// platform API (FindFirstFileExW with FindExInfoBasic and LARGE_FETCH on
/// Windows). Returns False if cancelled or access denied.</summary>
function PlatformCollectDirectoryEntries(const APath: string;
  AList: TList<TVfsEntry>; const AIsCancelled: TFunc<Boolean>;
  out AAccessDenied, ACancelled: Boolean): Boolean;

/// <summary>Populates size, directory flag, timestamps and attributes of
/// AEntry from APath in a single OS metadata call.</summary>
function PlatformStatPath(const APath: string; var AEntry: TVfsEntry): Boolean;

/// <summary>Starts a faAnyFile directory scan using FindFirstFileExW with
/// FindExInfoBasic and LARGE_FETCH on Windows; compatible with FindNext/FindClose.</summary>
function PlatformFindFirstAny(const APattern: string; out ASR: TSearchRec): Integer;

/// <summary>True when a FindFirst result code means "access denied".</summary>
function PlatformSearchDenied(ACode: Integer): Boolean;

/// <summary>The system error behind the code that ended a FindFirst/FindNext
/// loop, or 0 when the listing was read to its end.</summary>
function PlatformScanFailure(ACode: Integer): Integer;

/// <summary>True when the scan record is a hidden system folder, which the
/// system may keep closed to everyone ("System Volume Information").</summary>
function PlatformIsProtectedSystemDir(const SR: TSearchRec): Boolean;

/// <summary>True when the scan record is a directory symbolic link or junction,
/// which a recursive walk must not enter (it can point back at an ancestor).
/// Other reparse points (cloud placeholders) are ordinary folders.</summary>
function PlatformIsDirectoryLink(const SR: TSearchRec): Boolean;

/// <summary>True when E reports an access-denied failure of a file operation.</summary>
function PlatformIsAccessDenied(E: Exception): Boolean;

/// <summary>Copies the settable attributes (read-only, hidden, ...) or the
/// permission bits from ASrc to ADst; best effort.</summary>
procedure PlatformCopyAttributes(const ASrc, ADst: string);

/// <summary>Fills the attribute flags of AEntry from the file at APath.</summary>
procedure PlatformFillEntryByPath(const APath: string; var AEntry: TVfsEntry);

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

/// <summary>Removes one file or empty directory, retrying while it is briefly
/// locked. A missing node counts as removed.</summary>
function PlatformDeleteNode(const APath: string; AIsDir: Boolean;
  out AError: TVfsError): Boolean;

/// <summary>True when both paths reach one file or folder on disk, whatever
/// names lead there (junction, symbolic link, substituted drive, share).
/// False when either is missing or the file system gives no identity.</summary>
function PlatformIsSameFileObject(const AFirst, ASecond: string): Boolean;

/// <summary>True when ADst is ASrc spelled in another letter case, which the
/// file system treats as the same name.</summary>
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

/// <summary>Lists the file shares exported by UNC host AServer (such as
/// "\\host") into ANames; returns False when the host cannot be queried and
/// sets ADenied when the server refused access.</summary>
function PlatformListUncShares(const AServer: string;
  out ANames: TArray<string>; out ADenied: Boolean;
  out AErrorText: string): Boolean;

function PlatformFindIdentity(const APath: string): string;

implementation

uses
  Winapi.Windows;

type
  TStreamRecord = record
    Size: Int64;
    Name: array[0..MAX_PATH + 35] of WideChar;
  end;

function FindFirstStreamW(AFileName: PWideChar; AInfoLevel: Integer;
  var AData: TStreamRecord; AFlags: DWORD): THandle; stdcall;
  external kernel32 name 'FindFirstStreamW';
function FindNextStreamW(AHandle: THandle; var AData: TStreamRecord): BOOL; stdcall;
  external kernel32 name 'FindNextStreamW';
function GetVolumeInformationByHandleW(AFile: THandle; AVolumeName: PWideChar;
  AVolumeNameSize: DWORD; ASerial: PDWORD; var AMaxComponent, AFlags: DWORD;
  AFileSystemName: PWideChar; AFileSystemNameSize: DWORD): BOOL; stdcall;
  external kernel32 name 'GetVolumeInformationByHandleW';

type
  PSHARE_INFO_1 = ^TSHARE_INFO_1;
  TSHARE_INFO_1 = record
    shi1_netname: PWideChar;
    shi1_type: DWORD;
    shi1_remark: PWideChar;
  end;

function NetShareEnum(AServerName: PWideChar; ALevel: DWORD;
  out ABufPtr: Pointer; APrefMaxLen: DWORD; out AEntriesRead,
  ATotalEntries: DWORD; AResumeHandle: PDWORD): DWORD; stdcall;
  external 'netapi32.dll' name 'NetShareEnum';
function NetApiBufferFree(ABuffer: Pointer): DWORD; stdcall;
  external 'netapi32.dll' name 'NetApiBufferFree';

function PlatformFlushFile(AHandle: THandle): Boolean;
var
  Code: DWORD;
begin
  Result := FlushFileBuffers(AHandle);
  if not Result then
  begin
    Code := GetLastError;
    Result := (Code = ERROR_INVALID_FUNCTION) or (Code = ERROR_NOT_SUPPORTED);
  end;
end;

function PlatformFileStreams(const APath: string; out ANames: TArray<string>): Boolean;
const
  cContentStream = '::$DATA';
  cDataSuffix = ':$DATA';
var
  Handle: THandle;
  Data: TStreamRecord;
  Name: string;
  Code: DWORD;
begin
  ANames := nil;
  Handle := FindFirstStreamW(PChar(WinApiPath(APath)), 0, Data, 0);
  if Handle = INVALID_HANDLE_VALUE then
  begin
    // No streams at all, or a file system that has none.
    Code := GetLastError;
    Exit((Code = ERROR_HANDLE_EOF) or (Code = ERROR_INVALID_PARAMETER) or
      (Code = ERROR_INVALID_FUNCTION) or (Code = ERROR_NOT_SUPPORTED));
  end;
  try
    repeat
      Name := Data.Name;
      if (Name <> cContentStream) and Name.EndsWith(cDataSuffix) then
        ANames := ANames + [Copy(Name, 2, Length(Name) - 1 - Length(cDataSuffix))];
    until not FindNextStreamW(Handle, Data);
    Result := GetLastError = ERROR_HANDLE_EOF;
  finally
    Winapi.Windows.FindClose(Handle);
  end;
end;

function PlatformKeepsStreams(AHandle: THandle): Boolean;
const
  cNamedStreams = $00040000;
var
  Flags, MaxName: DWORD;
begin
  Result := GetVolumeInformationByHandleW(AHandle, nil, 0, nil, MaxName, Flags,
    nil, 0) and ((Flags and cNamedStreams) <> 0);
end;

function FileTimeToLocalDateTime(const AFT: TFileTime): TDateTime;
var
  LFT: TFileTime;
  ST: TSystemTime;
begin
  Result := 0;
  if (AFT.dwLowDateTime = 0) and (AFT.dwHighDateTime = 0) then
    Exit;
  if FileTimeToLocalFileTime(AFT, LFT) and FileTimeToSystemTime(LFT, ST) then
    Result := SystemTimeToDateTime(ST);
end;

// Reads the identity of a file or folder, following links.
function ReadFileIdentity(const APath: string;
  out AInfo: TByHandleFileInformation; AFlags: DWORD = 0): Boolean;
var
  Handle: THandle;
begin
  Handle := CreateFile(PChar(WinApiPath(APath)), 0,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
    FILE_FLAG_BACKUP_SEMANTICS or AFlags, 0);
  if Handle = INVALID_HANDLE_VALUE then
    Exit(False);
  try
    // A zero index is what a file system without file identifiers reports.
    Result := GetFileInformationByHandle(Handle, AInfo) and
      ((AInfo.nFileIndexLow <> 0) or (AInfo.nFileIndexHigh <> 0));
  finally
    CloseHandle(Handle);
  end;
end;

function PlatformFindIdentity(const APath: string): string;
var
  Info: TByHandleFileInformation;
begin
  Result := '';
  if ReadFileIdentity(APath, Info, FILE_FLAG_OPEN_REPARSE_POINT) then
    Result := IntToHex(Info.dwVolumeSerialNumber, 8) +
      IntToHex(Info.nFileIndexHigh, 8) + IntToHex(Info.nFileIndexLow, 8);
end;

function PlatformIsSameFileObject(const AFirst, ASecond: string): Boolean;
var
  A, B: TByHandleFileInformation;
begin
  // Size and times are compared too: the index alone is not unique on every
  // file system, and cloned volumes share their serial number.
  Result := ReadFileIdentity(AFirst, A) and ReadFileIdentity(ASecond, B) and
    (A.dwVolumeSerialNumber = B.dwVolumeSerialNumber) and
    (A.nFileIndexHigh = B.nFileIndexHigh) and (A.nFileIndexLow = B.nFileIndexLow) and
    (A.nFileSizeHigh = B.nFileSizeHigh) and (A.nFileSizeLow = B.nFileSizeLow) and
    (CompareFileTime(A.ftCreationTime, B.ftCreationTime) = 0) and
    (CompareFileTime(A.ftLastWriteTime, B.ftLastWriteTime) = 0);
end;

function PlatformFileStamp(const APath: string; out ASize, ATime: Int64): Boolean;
var
  Handle: THandle;
  Info: TByHandleFileInformation;
begin
  // Asked of the file itself: a directory entry can lag behind a file that
  // another process still holds open.
  Handle := CreateFile(PChar(WinApiPath(APath)), 0,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
    FILE_FLAG_BACKUP_SEMANTICS, 0);
  if Handle = INVALID_HANDLE_VALUE then
    Exit(False);
  try
    Result := GetFileInformationByHandle(Handle, Info);
    if not Result then
      Exit;
    ASize := (Int64(Info.nFileSizeHigh) shl 32) or Info.nFileSizeLow;
    ATime := (Int64(Info.ftLastWriteTime.dwHighDateTime) shl 32) or
      Info.ftLastWriteTime.dwLowDateTime;
  finally
    CloseHandle(Handle);
  end;
end;

function PlatformIsCaseOnlyRename(const ASrc, ADst: string): Boolean;
begin
  // Ordinal, as NTFS compares names. SameText folds ASCII letters only.
  Result := (ASrc <> ADst) and
    (CompareStringOrdinal(PChar(ASrc), Length(ASrc), PChar(ADst), Length(ADst),
      1) = CSTR_EQUAL);
end;

procedure PlatformFillEntry(const SR: TSearchRec; var AEntry: TVfsEntry);
begin
  {$WARN SYMBOL_PLATFORM OFF}
  AEntry.IsHidden := ((SR.Attr and faHidden) <> 0) or
    ((SR.Attr and faSysFile) <> 0);
  AEntry.IsReadOnly := (SR.Attr and faReadOnly) <> 0;
  AEntry.IsSystem := (SR.Attr and faSysFile) <> 0;
  AEntry.IsArchive := (SR.Attr and faArchive) <> 0;
  AEntry.IsCompressed := (SR.Attr and faCompressed) <> 0;
  AEntry.IsEncrypted := (SR.Attr and faEncrypted) <> 0;
  AEntry.IsTemporary := (DWORD(SR.Attr) and FILE_ATTRIBUTE_TEMPORARY) <> 0;
  AEntry.IsOffline := (DWORD(SR.Attr) and FILE_ATTRIBUTE_OFFLINE) <> 0;
  // faSymLink = FILE_ATTRIBUTE_REPARSE_POINT
  AEntry.IsLink := (SR.Attr and faSymLink) <> 0;
  AEntry.ModificationTime := FileTimeToLocalDateTime(SR.FindData.ftLastWriteTime);
  if AEntry.ModificationTime = 0 then
    AEntry.ModificationTime := SR.TimeStamp;
  AEntry.CreationTime := FileTimeToLocalDateTime(SR.FindData.ftCreationTime);
  if AEntry.CreationTime = 0 then
    AEntry.CreationTime := AEntry.ModificationTime;
  AEntry.AccessTime := FileTimeToLocalDateTime(SR.FindData.ftLastAccessTime);
  if AEntry.AccessTime = 0 then
    AEntry.AccessTime := AEntry.ModificationTime;
  {$WARN SYMBOL_PLATFORM ON}
end;

procedure PlatformFillEntryByPath(const APath: string; var AEntry: TVfsEntry);
var
  Attr: DWORD;
begin
  Attr := GetFileAttributes(PChar(WinApiPath(APath)));
  if Attr = INVALID_FILE_ATTRIBUTES then
    Exit;
  AEntry.IsHidden := ((Attr and FILE_ATTRIBUTE_HIDDEN) <> 0) or
    ((Attr and FILE_ATTRIBUTE_SYSTEM) <> 0);
  AEntry.IsReadOnly := (Attr and FILE_ATTRIBUTE_READONLY) <> 0;
  AEntry.IsSystem := (Attr and FILE_ATTRIBUTE_SYSTEM) <> 0;
  AEntry.IsArchive := (Attr and FILE_ATTRIBUTE_ARCHIVE) <> 0;
  AEntry.IsCompressed := (Attr and FILE_ATTRIBUTE_COMPRESSED) <> 0;
  AEntry.IsEncrypted := (Attr and FILE_ATTRIBUTE_ENCRYPTED) <> 0;
  AEntry.IsTemporary := (Attr and FILE_ATTRIBUTE_TEMPORARY) <> 0;
  AEntry.IsOffline := (Attr and FILE_ATTRIBUTE_OFFLINE) <> 0;
  AEntry.IsLink := (Attr and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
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
const
  cFindExInfoBasic = 1;
  cFindFirstExLargeFetch = 2;
var
  Pattern: string;
  H: THandle;
  FD: TWin32FindDataW;
  Entry: TVfsEntry;
  Attr, Err: DWORD;
  Name: string;
begin
  Result := True;
  AAccessDenied := False;
  ACancelled := False;
  Pattern := WinApiPath(IncludeTrailingPathDelimiter(APath) + '*');
  H := FindFirstFileExW(PChar(Pattern), TFindexInfoLevels(cFindExInfoBasic),
    @FD, FindExSearchNameMatch, nil, cFindFirstExLargeFetch);
  if H = INVALID_HANDLE_VALUE then
  begin
    Err := GetLastError;
    if Err = ERROR_ACCESS_DENIED then
    begin
      AAccessDenied := True;
      Result := False;
    end;
    Exit;
  end;
  try
    repeat
      if Assigned(AIsCancelled) and AIsCancelled() then
      begin
        ACancelled := True;
        Result := False;
        Break;
      end;
      Name := FD.cFileName;
      if (Name <> '.') and (Name <> '..') then
      begin
        Entry := Default(TVfsEntry);
        Attr := FD.dwFileAttributes;
        Entry.Name := Name;
        Entry.IsDirectory := (Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0;
        Entry.IsHidden := ((Attr and FILE_ATTRIBUTE_HIDDEN) <> 0) or
          ((Attr and FILE_ATTRIBUTE_SYSTEM) <> 0);
        Entry.IsReadOnly := (Attr and FILE_ATTRIBUTE_READONLY) <> 0;
        Entry.IsSystem := (Attr and FILE_ATTRIBUTE_SYSTEM) <> 0;
        Entry.IsArchive := (Attr and FILE_ATTRIBUTE_ARCHIVE) <> 0;
        Entry.IsCompressed := (Attr and FILE_ATTRIBUTE_COMPRESSED) <> 0;
        Entry.IsEncrypted := (Attr and FILE_ATTRIBUTE_ENCRYPTED) <> 0;
        Entry.IsTemporary := (Attr and FILE_ATTRIBUTE_TEMPORARY) <> 0;
        Entry.IsOffline := (Attr and FILE_ATTRIBUTE_OFFLINE) <> 0;
        Entry.IsLink := (Attr and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
        Entry.ModificationTime := FileTimeToLocalDateTime(FD.ftLastWriteTime);
        Entry.CreationTime := FileTimeToLocalDateTime(FD.ftCreationTime);
        if Entry.CreationTime = 0 then
          Entry.CreationTime := Entry.ModificationTime;
        Entry.AccessTime := FileTimeToLocalDateTime(FD.ftLastAccessTime);
        if Entry.AccessTime = 0 then
          Entry.AccessTime := Entry.ModificationTime;
        if Entry.IsDirectory then
        begin
          Entry.Size := -1;
          Entry.Extension := '';
        end
        else
        begin
          Entry.Size := (Int64(FD.nFileSizeHigh) shl 32) or Int64(FD.nFileSizeLow);
          Entry.Extension := SafeFileExtLower(Name);
        end;
        AList.Add(Entry);
      end;
    until not FindNextFileW(H, FD);
  finally
    Winapi.Windows.FindClose(H);
  end;
end;

function PlatformStatPath(const APath: string; var AEntry: TVfsEntry): Boolean;
var
  Info: TWin32FileAttributeData;
  Attr: DWORD;
begin
  Result := GetFileAttributesExW(PChar(WinApiPath(APath)), GetFileExInfoStandard, @Info);
  if not Result then
    Exit;
  Attr := Info.dwFileAttributes;
  AEntry.IsDirectory := (Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0;
  AEntry.IsHidden := ((Attr and FILE_ATTRIBUTE_HIDDEN) <> 0) or
    ((Attr and FILE_ATTRIBUTE_SYSTEM) <> 0);
  AEntry.IsReadOnly := (Attr and FILE_ATTRIBUTE_READONLY) <> 0;
  AEntry.IsSystem := (Attr and FILE_ATTRIBUTE_SYSTEM) <> 0;
  AEntry.IsArchive := (Attr and FILE_ATTRIBUTE_ARCHIVE) <> 0;
  AEntry.IsCompressed := (Attr and FILE_ATTRIBUTE_COMPRESSED) <> 0;
  AEntry.IsEncrypted := (Attr and FILE_ATTRIBUTE_ENCRYPTED) <> 0;
  AEntry.IsTemporary := (Attr and FILE_ATTRIBUTE_TEMPORARY) <> 0;
  AEntry.IsOffline := (Attr and FILE_ATTRIBUTE_OFFLINE) <> 0;
  AEntry.IsLink := (Attr and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
  if AEntry.IsDirectory then
    AEntry.Size := -1
  else
    AEntry.Size := (Int64(Info.nFileSizeHigh) shl 32) or Int64(Info.nFileSizeLow);
  AEntry.ModificationTime := FileTimeToLocalDateTime(Info.ftLastWriteTime);
  AEntry.CreationTime := FileTimeToLocalDateTime(Info.ftCreationTime);
  if AEntry.CreationTime = 0 then
    AEntry.CreationTime := AEntry.ModificationTime;
  AEntry.AccessTime := FileTimeToLocalDateTime(Info.ftLastAccessTime);
  if AEntry.AccessTime = 0 then
    AEntry.AccessTime := AEntry.ModificationTime;
end;

function PlatformFindFirstAny(const APattern: string; out ASR: TSearchRec): Integer;
const
  cFindExInfoBasic = 1;
  cFindFirstExLargeFetch = 2;
var
  LFT: TFileTime;
  DosDate, DosTime: Word;
begin
  {$WARN SYMBOL_PLATFORM OFF}
  ASR := Default(TSearchRec);
  ASR.ExcludeAttr := 0;
  ASR.FindHandle := FindFirstFileExW(PChar(APattern),
    TFindexInfoLevels(cFindExInfoBasic), @ASR.FindData,
    FindExSearchNameMatch, nil, cFindFirstExLargeFetch);
  if ASR.FindHandle = INVALID_HANDLE_VALUE then
    Exit(GetLastError);
  ASR.Attr := ASR.FindData.dwFileAttributes;
  ASR.Name := ASR.FindData.cFileName;
  ASR.Size := (Int64(ASR.FindData.nFileSizeHigh) shl 32) or
    Int64(ASR.FindData.nFileSizeLow);
  if FileTimeToLocalFileTime(ASR.FindData.ftLastWriteTime, LFT) and
     FileTimeToDosDateTime(LFT, DosDate, DosTime) then
  begin
    {$WARN SYMBOL_DEPRECATED OFF}
    ASR.Time := (Integer(DosDate) shl 16) or DosTime;
    {$WARN SYMBOL_DEPRECATED ON}
  end;
  {$WARN SYMBOL_PLATFORM ON}
  Result := 0;
end;

function PlatformSearchDenied(ACode: Integer): Boolean;
begin
  Result := ACode = ERROR_ACCESS_DENIED;
end;

function PlatformScanFailure(ACode: Integer): Integer;
begin
  // ERROR_FILE_NOT_FOUND is an empty drive root, which has no '.' entries.
  if (ACode = ERROR_NO_MORE_FILES) or (ACode = ERROR_FILE_NOT_FOUND) then
    Result := 0
  else
    Result := ACode;
end;

function PlatformIsProtectedSystemDir(const SR: TSearchRec): Boolean;
const
  cBoth = FILE_ATTRIBUTE_HIDDEN or FILE_ATTRIBUTE_SYSTEM;
begin
  Result := ((SR.Attr and faDirectory) <> 0) and
    ((DWORD(SR.Attr) and cBoth) = cBoth);
end;

function PlatformIsDirectoryLink(const SR: TSearchRec): Boolean;
const
  cReparseTagMountPoint = $A0000003;
  cReparseTagSymlink = $A000000C;
begin
  {$WARN SYMBOL_PLATFORM OFF}
  Result := ((SR.Attr and faDirectory) <> 0) and
    ((SR.Attr and faSymLink) <> 0) and
    ((SR.FindData.dwReserved0 = cReparseTagMountPoint) or
     (SR.FindData.dwReserved0 = cReparseTagSymlink));
  {$WARN SYMBOL_PLATFORM ON}
end;

// A failed create/write/move raises an exception that carries the Win32 error
// only as text ("Cannot create file ...: Access denied").
function PlatformIsAccessDenied(E: Exception): Boolean;
var
  Denied: string;
begin
  Denied := SysErrorMessage(ERROR_ACCESS_DENIED);
  Result := ((E is EOSError) and (EOSError(E).ErrorCode = ERROR_ACCESS_DENIED)) or
    ((Denied <> '') and (Pos(LowerCase(Denied), LowerCase(E.Message)) > 0));
end;

procedure PlatformCopyAttributes(const ASrc, ADst: string);
const
  // Only the bits SetFileAttributes accepts: DIRECTORY, REPARSE_POINT,
  // COMPRESSED, ENCRYPTED etc. cannot be set this way.
  AttrMask = FILE_ATTRIBUTE_READONLY or FILE_ATTRIBUTE_HIDDEN or
    FILE_ATTRIBUTE_SYSTEM or FILE_ATTRIBUTE_ARCHIVE or
    FILE_ATTRIBUTE_NOT_CONTENT_INDEXED or FILE_ATTRIBUTE_TEMPORARY or
    FILE_ATTRIBUTE_OFFLINE;
var
  Attr: DWORD;
begin
  Attr := GetFileAttributes(PChar(WinApiPath(ASrc)));
  if Attr <> INVALID_FILE_ATTRIBUTES then
    SetFileAttributes(PChar(WinApiPath(ADst)), Attr and AttrMask);
end;

function PlatformIsReadOnlyFile(const APath: string): Boolean;
var
  Attr: DWORD;
begin
  Attr := GetFileAttributes(PChar(WinApiPath(APath)));
  Result := (Attr <> INVALID_FILE_ATTRIBUTES) and
    ((Attr and FILE_ATTRIBUTE_READONLY) <> 0);
end;

function PlatformIsExecutableFile(const APath: string): Boolean;
begin
  Result := False;
end;

function PlatformAccessDeniedText: string;
begin
  Result := Format('0x%8.8x - %s', [ERROR_ACCESS_DENIED,
    SysErrorMessage(ERROR_ACCESS_DENIED)]);
end;

procedure PlatformClearReadOnly(const APath: string);
var
  Attr: DWORD;
begin
  Attr := GetFileAttributes(PChar(WinApiPath(APath)));
  if Attr = INVALID_FILE_ATTRIBUTES then
    RaiseLastOSError;
  if (Attr and FILE_ATTRIBUTE_READONLY) <> 0 then
    if not SetFileAttributes(PChar(WinApiPath(APath)),
         Attr and not FILE_ATTRIBUTE_READONLY) then
      RaiseLastOSError;
end;

function PlatformIsReparsePoint(const APath: string): Boolean;
var
  Attr: DWORD;
begin
  Attr := GetFileAttributes(PChar(WinApiPath(APath)));
  Result := (Attr <> INVALID_FILE_ATTRIBUTES) and
    ((Attr and FILE_ATTRIBUTE_REPARSE_POINT) <> 0);
end;

function PlatformIsCloudOnlyFile(const APath: string): Boolean;
const
  cRecallOnOpen = $00040000;
  cRecallOnDataAccess = $00400000;
var
  Attr: DWORD;
begin
  Attr := GetFileAttributes(PChar(WinApiPath(APath)));
  Result := (Attr <> INVALID_FILE_ATTRIBUTES) and
    ((Attr and FILE_ATTRIBUTE_DIRECTORY) = 0) and
    ((Attr and (FILE_ATTRIBUTE_OFFLINE or cRecallOnOpen or cRecallOnDataAccess)) <> 0);
end;

function PlatformIsLinkNode(const APath: string): Boolean;
const
  cTagMountPoint = $A0000003;
  cTagSymlink = $A000000C;
var
  H: THandle;
  FD: TWin32FindData;
begin
  Result := False;
  H := FindFirstFile(PChar(WinApiPath(ExcludeTrailingPathDelimiter(APath))), FD);
  if H = INVALID_HANDLE_VALUE then
    Exit;
  Winapi.Windows.FindClose(H);
  // Other reparse points (cloud placeholders, deduplicated files) hold real
  // content and are walked like a plain folder.
  Result := ((FD.dwFileAttributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0) and
    ((FD.dwReserved0 = cTagMountPoint) or (FD.dwReserved0 = cTagSymlink));
end;

procedure ClearDeleteBlockingAttr(const APath: string);
var
  Attr: DWORD;
begin
  Attr := GetFileAttributes(PChar(WinApiPath(APath)));
  if Attr = INVALID_FILE_ATTRIBUTES then
    Exit;
  if (Attr and (FILE_ATTRIBUTE_READONLY or FILE_ATTRIBUTE_HIDDEN or
      FILE_ATTRIBUTE_SYSTEM)) <> 0 then
    SetFileAttributes(PChar(WinApiPath(APath)), Attr and not
      (FILE_ATTRIBUTE_READONLY or FILE_ATTRIBUTE_HIDDEN or FILE_ATTRIBUTE_SYSTEM));
end;

function ExtendedWinPath(const APath: string): string;
var
  P: string;
begin
  P := ExcludeTrailingPathDelimiter(APath);
  if P.StartsWith('\\?\', True) then
    Exit(P);
  if (Length(P) >= 2) and (P[1] = '\') and (P[2] = '\') then
    Result := '\\?\UNC\' + Copy(P, 3, MaxInt)
  else
    Result := '\\?\' + P;
end;

function RetryWin32Delete(const APath: string; AIsDir: Boolean): DWORD;
const
  cMaxTries = 4;
var
  I: Integer;
  P: string;
  Ok, IsDir: Boolean;
  Attr: DWORD;
begin
  P := ExtendedWinPath(APath);
  // A link to a folder is removed with RemoveDirectory even when the caller
  // treats it as a single non-directory node.
  Attr := GetFileAttributes(PChar(P));
  IsDir := AIsDir or ((Attr <> INVALID_FILE_ATTRIBUTES) and
    ((Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0) and
    ((Attr and FILE_ATTRIBUTE_REPARSE_POINT) <> 0));
  for I := 1 to cMaxTries do
  begin
    ClearDeleteBlockingAttr(P);
    if IsDir then
      Ok := RemoveDirectory(PChar(P))
    else
      Ok := DeleteFile(PChar(P));
    if Ok then
      Exit(ERROR_SUCCESS);
    Result := GetLastError;
    if (Result = ERROR_FILE_NOT_FOUND) or (Result = ERROR_PATH_NOT_FOUND) then
      Exit(ERROR_SUCCESS);
    // Missing rights do not appear by waiting: only a transient block (an
    // antivirus scan, a handle about to close, a just-deleted child still
    // pending removal) is worth a few short retries. A file that stays busy
    // is reported at once so the caller can ask what to do.
    if (I < cMaxTries) and
       (((Result = ERROR_ACCESS_DENIED) and (I < 2)) or
        (Result = ERROR_SHARING_VIOLATION) or
        (Result = ERROR_DIR_NOT_EMPTY) or (Result = ERROR_LOCK_VIOLATION)) then
      Sleep(10 * I)
    else
      Break;
  end;
end;

function PlatformDeleteNode(const APath: string; AIsDir: Boolean;
  out AError: TVfsError): Boolean;
var
  Code: DWORD;
begin
  AError := TVfsError.Ok;
  Code := RetryWin32Delete(APath, AIsDir);
  Result := Code = ERROR_SUCCESS;
  if Result then
    Exit;
  if (Code = ERROR_ACCESS_DENIED) or (Code = ERROR_SHARING_VIOLATION) then
    AError := TVfsError.Make(vecAccessDenied, SysErrorMessage(Code), PathToFileUri(APath))
  else
    AError := TVfsError.Make(vecIOError, SysErrorMessage(Code), PathToFileUri(APath));
end;

function PlatformListUncShares(const AServer: string;
  out ANames: TArray<string>; out ADenied: Boolean;
  out AErrorText: string): Boolean;
const
  cMaxPreferredLength = DWORD(-1);
  cNerrSuccess = 0;
  cStypeMask = $FF;
  cStypeDiskTree = 0;
var
  Buf: Pointer;
  EntriesRead, TotalEntries, ResumeHandle, Res, I: DWORD;
  Entry: PSHARE_INFO_1;
  Count: Integer;
  ShareName: string;
begin
  SetLength(ANames, 0);
  ADenied := False;
  AErrorText := '';
  if AServer = '' then
    Exit(False);

  Count := 0;
  ResumeHandle := 0;
  repeat
    Buf := nil;
    EntriesRead := 0;
    TotalEntries := 0;
    Res := NetShareEnum(PWideChar(AServer), 1, Buf, cMaxPreferredLength,
      EntriesRead, TotalEntries, @ResumeHandle);
    try
      if (Res = cNerrSuccess) or (Res = ERROR_MORE_DATA) then
      begin
        Entry := PSHARE_INFO_1(Buf);
        if (Entry <> nil) and (EntriesRead > 0) then
        begin
          for I := 0 to EntriesRead - 1 do
          begin
            if (Entry^.shi1_type and cStypeMask) = cStypeDiskTree then
            begin
              ShareName := string(Entry^.shi1_netname);
              if ShareName <> '' then
              begin
                SetLength(ANames, Count + 1);
                ANames[Count] := ShareName;
                Inc(Count);
              end;
            end;
            Inc(Entry);
          end;
        end;
      end;
    finally
      if Buf <> nil then
        NetApiBufferFree(Buf);
    end;
  until Res <> ERROR_MORE_DATA;

  if Res = cNerrSuccess then
    Exit(True);
  ADenied := Res = ERROR_ACCESS_DENIED;
  AErrorText := SysErrorMessage(Res);
  Result := False;
end;

end.

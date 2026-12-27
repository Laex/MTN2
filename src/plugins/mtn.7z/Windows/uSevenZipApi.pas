unit uSevenZipApi;

{ Minimal stdcall COM wrapper around 7z.dll (CreateObject / IInArchive /
  IOutArchive). The DLL is loaded from a caller-supplied path so the host
  can keep a replaceable LGPL copy next to the plugin. }

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.DateUtils, System.IOUtils,
  Winapi.Windows, Winapi.ActiveX;

type
  T7zItem = record
    Index: UInt32;
    Path: string;
    Size: Int64;
    IsDir: Boolean;
    Encrypted: Boolean;
    MTime: TDateTime;
    Attrib: Cardinal;
  end;

  /// <summary>Outcome of SevenZipTestArchive: Checked files, Failed ones with
  /// "path (reason)" in Errors; Cancelled when the run was stopped.</summary>
  T7zTestResult = record
    Checked: Integer;
    Failed: Integer;
    Cancelled: Boolean;
    Errors: TArray<string>;
  end;

function SevenZipLoadEngine(const ADllPath: string): Boolean;
procedure SevenZipUnloadEngine;
function SevenZipEngineLoaded: Boolean;
function SevenZipListArchive(const AArchivePath: string; out AItems: TArray<T7zItem>;
  out AError: string): Boolean;
function SevenZipExtractFile(const AArchivePath, AInnerPath: string; AMaxBytes: Int64;
  out ABytes: TBytes; out AError: string): Boolean;
/// <summary>Unpacks one entry straight into a local file, so its size is not
/// bounded by the plugin buffer. The file takes the name only once it is whole;
/// a failed unpack leaves what was there.</summary>
function SevenZipExtractToFile(const AArchivePath, AInnerPath, ADestPath: string;
  out AError: string): Boolean;
/// <summary>Unpacks the contents of one archive folder (the root when AInnerDir
/// is empty) into a local folder in a single pass over the archive, so a solid
/// archive is not unpacked again from its start for every file. Without
/// AOverwrite nothing is written when any target file already exists
/// ('Already exists'). A failed unpack removes the file being written.</summary>
function SevenZipExtractTree(const AArchivePath, AInnerDir, ADestDir: string;
  AOverwrite: Boolean; out AError: string): Boolean;
function SevenZipCreateSimpleArchive(const AArchivePath, ASourceFile: string;
  out AError: string): Boolean;
function SevenZipAddLocalPath(const AArchivePath, ALocalPath, AInnerPath: string;
  AOverwrite: Boolean; out AError: string): Boolean;
/// <summary>Removes one entry, or a whole folder with its contents, from an
/// existing archive. The archive is rewritten; it stays unchanged on failure.</summary>
function SevenZipDeleteInner(const AArchivePath, AInnerPath: string;
  out AError: string): Boolean;
/// <summary>Checks every file of the archive against its stored checksums
/// without writing anything. False with AError when the archive cannot be tested
/// at all (not supported, encrypted); damaged files are reported in AResult.</summary>
function SevenZipTestArchive(const AArchivePath: string; const ACancelled: TFunc<Boolean>;
  out AResult: T7zTestResult; out AError: string): Boolean;
function SevenZipNormInner(const APath: string): string;
procedure SevenZipSetPassword(const AArchivePath, APassword: string);
procedure SevenZipClearPassword(const AArchivePath: string);
procedure SevenZipClearAllPasswords;
/// <summary>Packing into AArchivePath also encrypts the file names (7z header
/// encryption); it takes effect only while a password is set for the archive.</summary>
procedure SevenZipSetHeaderEncryption(const AArchivePath: string; AEnabled: Boolean);
/// <summary>Compression level (7-Zip -mx: 0 store ... 9 ultra) for entries packed
/// into AArchivePath from now on; a negative level restores the default.</summary>
procedure SevenZipSetCompressionLevel(const AArchivePath: string; ALevel: Integer);
function SevenZipTryGetPassword(const AArchivePath: string; out APassword: string): Boolean;

/// <summary>Extracts AEntryPath from AOuterArchivePath to a cached temp file
/// and returns its path, so the caller can re-open it as an archive in its
/// own right (archive-inside-archive chains, e.g. the .tar inside a .tar.gz).
/// Repeat calls for the same (outer archive, entry) pair reuse the cached
/// file as long as the outer archive's mtime hasn't changed.</summary>
function SevenZipResolveNestedArchive(const AOuterArchivePath, AEntryPath: string;
  out ATempFilePath: string; out AError: string): Boolean;

implementation

uses
  uSourceStream,
  System.Generics.Collections;

const
  IID_IProgress: TGUID = '{23170F69-40C1-278A-0000-000000050000}';
  IID_ISequentialInStream: TGUID = '{23170F69-40C1-278A-0000-000300010000}';
  IID_ISequentialOutStream: TGUID = '{23170F69-40C1-278A-0000-000300020000}';
  IID_IInStream: TGUID = '{23170F69-40C1-278A-0000-000300030000}';
  IID_IOutStream: TGUID = '{23170F69-40C1-278A-0000-000300040000}';
  IID_IInArchive: TGUID = '{23170F69-40C1-278A-0000-000600600000}';
  IID_IOutArchive: TGUID = '{23170F69-40C1-278A-0000-000600A00000}';
  IID_IArchiveExtractCallback: TGUID = '{23170F69-40C1-278A-0000-000600200000}';
  IID_IArchiveUpdateCallback: TGUID = '{23170F69-40C1-278A-0000-000600800000}';
  CLSID_CFormat7z: TGUID = '{23170F69-40C1-278A-1000-000110070000}';
  CLSID_CFormatRar: TGUID = '{23170F69-40C1-278A-1000-000110030000}';
  CLSID_CFormatRar5: TGUID = '{23170F69-40C1-278A-1000-000110CC0000}';

  kHandlerClassID = 1;
  kHandlerExtension = 2;

  kpidName = 4;
  kpidPath = 3;
  kpidIsDir = 6;
  kpidSize = 7;
  kpidAttrib = 9;
  kpidMTime = 12;
  kpidEncrypted = 15;

  STREAM_SEEK_SET = 0;
  STREAM_SEEK_CUR = 1;
  STREAM_SEEK_END = 2;

type
  PInt32 = ^Int32;
  PPWideCharArg = ^PWideChar;
  PPropVariantArg = ^TPropVariant;
  TCreateObjectFn = function(clsid, iid: PGUID; outObj: Pointer): HRESULT; stdcall;
  TGetNumberOfFormatsFn = function(numFormats: PUInt32): HRESULT; stdcall;
  TGetHandlerProperty2Fn = function(formatIndex, propID: UInt32;
    out value: TPropVariant): HRESULT; stdcall;

  T7zFormatInfo = record
    ClassID: TGUID;
    Extensions: string;
  end;

  IProgress = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000000050000}']
    function SetTotal(total: UInt64): HRESULT; stdcall;
    function SetCompleted(completeValue: PUInt64): HRESULT; stdcall;
  end;

  ISequentialInStream = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000300010000}']
    function Read(data: Pointer; size: UInt32; processedSize: PUInt32): HRESULT; stdcall;
  end;

  ISequentialOutStream = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000300020000}']
    function Write(data: Pointer; size: UInt32; processedSize: PUInt32): HRESULT; stdcall;
  end;

  IInStream = interface(ISequentialInStream)
    ['{23170F69-40C1-278A-0000-000300030000}']
    function Seek(offset: Int64; seekOrigin: UInt32; newPosition: PUInt64): HRESULT; stdcall;
  end;

  IOutStream = interface(ISequentialOutStream)
    ['{23170F69-40C1-278A-0000-000300040000}']
    function Seek(offset: Int64; seekOrigin: UInt32; newPosition: PUInt64): HRESULT; stdcall;
    function SetSize(newSize: UInt64): HRESULT; stdcall;
  end;

  IArchiveOpenCallback = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000600100000}']
    function SetTotal(files, bytes: PUInt64): HRESULT; stdcall;
    function SetCompleted(files, bytes: PUInt64): HRESULT; stdcall;
  end;

  /// <summary>Lets 7z.dll fetch the other volumes of a split archive
  /// (name.7z.001, name.7z.002, ...) from the folder of the first one.</summary>
  IArchiveOpenVolumeCallback = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000600300000}']
    function GetProperty(propID: UInt32; out value: TPropVariant): HRESULT; stdcall;
    function GetStream(name: PWideChar; out inStream: IInStream): HRESULT; stdcall;
  end;

  ICryptoGetTextPassword = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000500100000}']
    function CryptoGetTextPassword(out password: TBStr): HRESULT; stdcall;
  end;

  ICryptoGetTextPassword2 = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000500110000}']
    function CryptoGetTextPassword2(out passwordIsDefined: Int32;
      out password: TBStr): HRESULT; stdcall;
  end;

  IArchiveExtractCallback = interface(IProgress)
    ['{23170F69-40C1-278A-0000-000600200000}']
    function GetStream(index: UInt32; out outStream: ISequentialOutStream;
      askExtractMode: Int32): HRESULT; stdcall;
    function PrepareOperation(askExtractMode: Int32): HRESULT; stdcall;
    function SetOperationResult(opRes: Int32): HRESULT; stdcall;
  end;

  IArchiveUpdateCallback = interface(IProgress)
    ['{23170F69-40C1-278A-0000-000600800000}']
    function GetUpdateItemInfo(index: UInt32; newData, newProperties: PInt32;
      indexInArchive: PUInt32): HRESULT; stdcall;
    function GetProperty(index: UInt32; propID: UInt32; out value: TPropVariant): HRESULT; stdcall;
    function GetStream(index: UInt32; out inStream: ISequentialInStream): HRESULT; stdcall;
    function SetOperationResult(opRes: Int32): HRESULT; stdcall;
  end;

  IInArchive = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000600600000}']
    function Open(stream: IInStream; maxCheckStartPosition: PUInt64;
      openCallback: IArchiveOpenCallback): HRESULT; stdcall;
    function Close: HRESULT; stdcall;
    function GetNumberOfItems(out numItems: UInt32): HRESULT; stdcall;
    function GetProperty(index: UInt32; propID: UInt32; out value: TPropVariant): HRESULT; stdcall;
    function Extract(indices: PUInt32; numItems: UInt32; testMode: Int32;
      extractCallback: IArchiveExtractCallback): HRESULT; stdcall;
    function GetArchiveProperty(propID: UInt32; out value: TPropVariant): HRESULT; stdcall;
    function GetNumberOfProperties(out numProps: UInt32): HRESULT; stdcall;
    function GetPropertyInfo(index: UInt32; out name: TBStr; out propID: UInt32;
      out varType: TVarType): HRESULT; stdcall;
    function GetNumberOfArchiveProperties(out numProps: UInt32): HRESULT; stdcall;
    function GetArchivePropertyInfo(index: UInt32; out name: TBStr; out propID: UInt32;
      out varType: TVarType): HRESULT; stdcall;
  end;

  IOutArchive = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000600A00000}']
    function UpdateItems(outStream: ISequentialOutStream; numItems: UInt32;
      updateCallback: IArchiveUpdateCallback): HRESULT; stdcall;
    function GetFileTimeType(out fileTimeType: UInt32): HRESULT; stdcall;
  end;

  ISetProperties = interface(IUnknown)
    ['{23170F69-40C1-278A-0000-000600030000}']
    function SetProperties(names: PPWideCharArg; values: PPropVariantArg;
      numProps: Int32): HRESULT; stdcall;
  end;

  T7zFileStream = class(TInterfacedObject, ISequentialInStream, IInStream,
    ISequentialOutStream, IOutStream)
  private
    FStream: TFileStream;
  public
    constructor Create(const APath: string; AMode: Word);
    destructor Destroy; override;
    function Read(data: Pointer; size: UInt32; processedSize: PUInt32): HRESULT; stdcall;
    function Write(data: Pointer; size: UInt32; processedSize: PUInt32): HRESULT; stdcall;
    function Seek(offset: Int64; seekOrigin: UInt32; newPosition: PUInt64): HRESULT; stdcall;
    function SetSize(newSize: UInt64): HRESULT; stdcall;
  end;

  T7zMemOutStream = class(TInterfacedObject, ISequentialOutStream)
  private
    FData: TMemoryStream;
    FMaxBytes: Int64;
    FOverflow: Boolean;
  public
    constructor Create(AMaxBytes: Int64);
    destructor Destroy; override;
    function Write(data: Pointer; size: UInt32; processedSize: PUInt32): HRESULT; stdcall;
    function CopyBytes(out ABytes: TBytes): Boolean;
    property Overflow: Boolean read FOverflow;
  end;

  /// <summary>Open callback that answers 7z.dll's password request.
  /// Asked records the request: 7z.dll cannot tell a missing or wrong
  /// password from damaged data, so the request itself is what marks an
  /// archive with encrypted headers. Without a password the request aborts
  /// the open at once.</summary>
  T7zOpenCallback = class(TInterfacedObject, IArchiveOpenCallback,
    IArchiveOpenVolumeCallback, ICryptoGetTextPassword, ICryptoGetTextPassword2)
  private
    FArchivePath: string;
    FPassword: string;
    FHasPassword: Boolean;
    FAsked: Boolean;
  public
    constructor Create(const AArchivePath: string; AHasPassword: Boolean;
      const APassword: string);
    function SetTotal(files, bytes: PUInt64): HRESULT; stdcall;
    function SetCompleted(files, bytes: PUInt64): HRESULT; stdcall;
    function GetProperty(propID: UInt32; out value: TPropVariant): HRESULT; stdcall;
    function GetStream(name: PWideChar; out inStream: IInStream): HRESULT; stdcall;
    function CryptoGetTextPassword(out password: TBStr): HRESULT; stdcall;
    function CryptoGetTextPassword2(out passwordIsDefined: Int32;
      out password: TBStr): HRESULT; stdcall;
    property Asked: Boolean read FAsked;
  end;

  T7zExtractCallback = class(TInterfacedObject, IProgress, IArchiveExtractCallback,
    ICryptoGetTextPassword, ICryptoGetTextPassword2)
  private
    FOut: ISequentialOutStream;
    FOpRes: Int32;
    FPassword: string;
    FHasPassword: Boolean;
    FAsked: Boolean;
  public
    constructor Create(AOut: ISequentialOutStream; AHasPassword: Boolean;
      const APassword: string);
    function SetTotal(total: UInt64): HRESULT; stdcall;
    function SetCompleted(completeValue: PUInt64): HRESULT; stdcall;
    function GetStream(index: UInt32; out outStream: ISequentialOutStream;
      askExtractMode: Int32): HRESULT; stdcall;
    function PrepareOperation(askExtractMode: Int32): HRESULT; stdcall;
    function SetOperationResult(opRes: Int32): HRESULT; stdcall;
    function CryptoGetTextPassword(out password: TBStr): HRESULT; stdcall;
    function CryptoGetTextPassword2(out passwordIsDefined: Int32;
      out password: TBStr): HRESULT; stdcall;
    property OpRes: Int32 read FOpRes;
    /// <summary>7z.dll asked for the password: the item is encrypted.</summary>
    property Asked: Boolean read FAsked;
  end;

  /// <summary>Extract callback that writes each requested item to its own local
  /// file (AIndexToPath maps an archive index to the target path).</summary>
  T7zTreeExtractCallback = class(TInterfacedObject, IProgress, IArchiveExtractCallback,
    ICryptoGetTextPassword, ICryptoGetTextPassword2)
  private
    FTargets: TDictionary<UInt32, string>;
    FCurrent: ISequentialOutStream;
    FCurrentPath: string;
    FPartPath: string;
    FFilesWritten: Integer;
    FOpRes: Int32;
    FPassword: string;
    FHasPassword: Boolean;
    FAsked: Boolean;
    FCreateError: string;
  public
    destructor Destroy; override;
    /// <summary>How many files took their names.</summary>
    property FilesWritten: Integer read FFilesWritten;
    constructor Create(ATargets: TDictionary<UInt32, string>; AHasPassword: Boolean;
      const APassword: string);
    function SetTotal(total: UInt64): HRESULT; stdcall;
    function SetCompleted(completeValue: PUInt64): HRESULT; stdcall;
    function GetStream(index: UInt32; out outStream: ISequentialOutStream;
      askExtractMode: Int32): HRESULT; stdcall;
    function PrepareOperation(askExtractMode: Int32): HRESULT; stdcall;
    function SetOperationResult(opRes: Int32): HRESULT; stdcall;
    function CryptoGetTextPassword(out password: TBStr): HRESULT; stdcall;
    function CryptoGetTextPassword2(out passwordIsDefined: Int32;
      out password: TBStr): HRESULT; stdcall;
    /// <summary>First non-zero item result, 0 when every item unpacked.</summary>
    property OpRes: Int32 read FOpRes;
    property Asked: Boolean read FAsked;
    /// <summary>Message of the failure to create a target file, empty if none.</summary>
    property CreateError: string read FCreateError;
  end;

  T7zUpdateCallback = class(TInterfacedObject, IProgress, IArchiveUpdateCallback)
  private
    FPath: string;
    FName: string;
    FSize: Int64;
    FTime: TFileTime;
  public
    constructor Create(const ASourceFile: string);
    function SetTotal(total: UInt64): HRESULT; stdcall;
    function SetCompleted(completeValue: PUInt64): HRESULT; stdcall;
    function GetUpdateItemInfo(index: UInt32; newData, newProperties: PInt32;
      indexInArchive: PUInt32): HRESULT; stdcall;
    function GetProperty(index: UInt32; propID: UInt32; out value: TPropVariant): HRESULT; stdcall;
    function GetStream(index: UInt32; out inStream: ISequentialInStream): HRESULT; stdcall;
    function SetOperationResult(opRes: Int32): HRESULT; stdcall;
  end;

  T7zPackItem = record
    LocalPath: string;
    InnerPath: string;
    IsDir: Boolean;
    Size: Int64;
    Time: TFileTime;
  end;

  T7zPackCallback = class(TInterfacedObject, IProgress, IArchiveUpdateCallback,
    ICryptoGetTextPassword2)
  private
    FKeep: TArray<UInt32>;
    FNew: TArray<T7zPackItem>;
    FPassword: string;
    FHasPassword: Boolean;
    function NewIdx(AIndex: UInt32): Integer;
  public
    constructor Create(const AKeep: TArray<UInt32>; const ANew: TArray<T7zPackItem>;
      AHasPassword: Boolean = False; const APassword: string = '');
    function CryptoGetTextPassword2(out passwordIsDefined: Int32;
      out password: TBStr): HRESULT; stdcall;
    function SetTotal(total: UInt64): HRESULT; stdcall;
    function SetCompleted(completeValue: PUInt64): HRESULT; stdcall;
    function GetUpdateItemInfo(index: UInt32; newData, newProperties: PInt32;
      indexInArchive: PUInt32): HRESULT; stdcall;
    function GetProperty(index: UInt32; propID: UInt32; out value: TPropVariant): HRESULT; stdcall;
    function GetStream(index: UInt32; out inStream: ISequentialInStream): HRESULT; stdcall;
    function SetOperationResult(opRes: Int32): HRESULT; stdcall;
  end;

var
  GLock: TCriticalSection;
  GModule: HMODULE;
  GCreateObject: TCreateObjectFn;
  GGetNumberOfFormats: TGetNumberOfFormatsFn;
  GGetHandlerProperty2: TGetHandlerProperty2Fn;
  GFormats: TArray<T7zFormatInfo>;
  GPasswords: TDictionary<string, string>;
  GHeaderEncryption: TDictionary<string, Boolean>;
  GCompressionLevels: TDictionary<string, Integer>;
  // outer-archive|entry|outer-mtime -> extracted temp file, so repeat
  // listing/read calls while browsing a nested archive don't re-extract it.
  GNestedCache: TDictionary<string, string>;
  GNestedSeq: Integer;

procedure SevenZipClearNestedCache; forward;

function SevenZipNormInner(const APath: string): string;
begin
  Result := StringReplace(Trim(APath), '\', '/', [rfReplaceAll]);
  while (Length(Result) > 0) and (Result[1] = '/') do
    Delete(Result, 1, 1);
  while (Length(Result) > 0) and (Result[Length(Result)] = '/') do
    Delete(Result, Length(Result), 1);
end;

function HResOk(AHr: HRESULT): Boolean;
begin
  Result := AHr = S_OK;
end;

function PropStr(const P: TPropVariant): string;
begin
  if P.vt = VT_BSTR then
    Result := P.bstrVal
  else
    Result := '';
end;

function PropBool(const P: TPropVariant): Boolean;
begin
  case P.vt of
    VT_BOOL: Result := Boolean(P.boolVal);
    VT_UI1, VT_I1, VT_UI2, VT_I2, VT_UI4, VT_I4: Result := P.lVal <> 0;
  else
    Result := False;
  end;
end;

function PropUInt64(const P: TPropVariant): UInt64;
begin
  case P.vt of
    VT_UI8: Result := P.uhVal.QuadPart;
    VT_I8: Result := UInt64(P.hVal.QuadPart);
    VT_UI4, VT_I4: Result := Cardinal(P.lVal);
    VT_UI2, VT_I2: Result := Word(P.iVal);
  else
    Result := 0;
  end;
end;

function PropFileTime(const P: TPropVariant): TDateTime;
var
  Sys: TSystemTime;
  Local: TFileTime;
begin
  Result := 0;
  if P.vt <> VT_FILETIME then
    Exit;
  if (P.filetime.dwLowDateTime = 0) and (P.filetime.dwHighDateTime = 0) then
    Exit;
  if FileTimeToLocalFileTime(P.filetime, Local) and FileTimeToSystemTime(Local, Sys) then
    Result := SystemTimeToDateTime(Sys);
end;

const
  cPartExt = '.mtnpart';

// A name nothing else uses next to APath, for a file written before it takes
// the place of another.
function StagingName(const APath, AExt: string): string;
var
  Id: string;
begin
  Id := TGUID.NewGuid.ToString;
  Result := APath + '.' + Copy(Id, 2, 8) + AExt;
end;

// Win32 drops a space or dot at the end of a name, so a write under such a
// name would land on the neighbour without it.
function HasNameWindowsWouldCut(const APath: string): Boolean;
var
  Segment: string;
begin
  Result := False;
  for Segment in APath.Split(['/', '\']) do
    if (Segment <> '') and (Segment <> '.') and (Segment <> '..') and
       CharInSet(Segment[Length(Segment)], [' ', '.']) then
      Exit(True);
end;

// Gives the finished file its name, replacing a file that has it.
function PublishFile(const AFrom, ATo: string; out AError: string): Boolean;
begin
  Result := MoveFileEx(PChar(AFrom), PChar(ATo),
    MOVEFILE_REPLACE_EXISTING or MOVEFILE_COPY_ALLOWED);
  if Result then
    AError := ''
  else if GetLastError = ERROR_ACCESS_DENIED then
    AError := 'Access denied'
  else
    AError := SysErrorMessage(GetLastError);
end;

// A rebuilt archive has to be on the disk before it takes the place of its source.
function FlushFileByName(const APath: string): Boolean;
var
  H: THandle;
begin
  H := CreateFile(PChar(APath), GENERIC_WRITE, FILE_SHARE_READ, nil,
    OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if H = INVALID_HANDLE_VALUE then
    Exit(False);
  try
    Result := FlushFileBuffers(H);
  finally
    CloseHandle(H);
  end;
end;

constructor T7zFileStream.Create(const APath: string; AMode: Word);
begin
  inherited Create;
  FStream := TSourceStream.Create(APath, AMode);
end;

destructor T7zFileStream.Destroy;
begin
  FStream.Free;
  inherited;
end;

function T7zFileStream.Read(data: Pointer; size: UInt32; processedSize: PUInt32): HRESULT;
var
  N: Longint;
begin
  if Assigned(processedSize) then
    processedSize^ := 0;
  // No exception may cross into the engine.
  try
    N := FStream.Read(data^, size);
  except
    Exit(E_FAIL);
  end;
  if Assigned(processedSize) then
    processedSize^ := UInt32(N);
  Result := S_OK;
end;

function T7zFileStream.Write(data: Pointer; size: UInt32; processedSize: PUInt32): HRESULT;
var
  N: Longint;
begin
  N := FStream.Write(data^, size);
  if Assigned(processedSize) then
    processedSize^ := UInt32(N);
  if UInt32(N) <> size then
    Result := E_FAIL
  else
    Result := S_OK;
end;

function T7zFileStream.Seek(offset: Int64; seekOrigin: UInt32; newPosition: PUInt64): HRESULT;
var
  Origin: TSeekOrigin;
  Pos: Int64;
begin
  case seekOrigin of
    STREAM_SEEK_CUR: Origin := soCurrent;
    STREAM_SEEK_END: Origin := soEnd;
  else
    Origin := soBeginning;
  end;
  Pos := FStream.Seek(offset, Origin);
  if Assigned(newPosition) then
    newPosition^ := UInt64(Pos);
  Result := S_OK;
end;

function T7zFileStream.SetSize(newSize: UInt64): HRESULT;
begin
  FStream.Size := Int64(newSize);
  Result := S_OK;
end;

constructor T7zMemOutStream.Create(AMaxBytes: Int64);
begin
  inherited Create;
  FMaxBytes := AMaxBytes;
  FData := TMemoryStream.Create;
  FOverflow := False;
end;

destructor T7zMemOutStream.Destroy;
begin
  FData.Free;
  inherited;
end;

function T7zMemOutStream.Write(data: Pointer; size: UInt32; processedSize: PUInt32): HRESULT;
begin
  if FOverflow or ((FMaxBytes >= 0) and (FData.Size + size > FMaxBytes)) then
  begin
    FOverflow := True;
    if Assigned(processedSize) then
      processedSize^ := 0;
    Exit(E_FAIL);
  end;
  FData.WriteBuffer(data^, size);
  if Assigned(processedSize) then
    processedSize^ := size;
  Result := S_OK;
end;

function T7zMemOutStream.CopyBytes(out ABytes: TBytes): Boolean;
begin
  Result := not FOverflow;
  SetLength(ABytes, FData.Size);
  if FData.Size > 0 then
  begin
    FData.Position := 0;
    FData.ReadBuffer(ABytes[0], FData.Size);
  end;
end;

function PasswordKey(const APath: string): string;
begin
  Result := LowerCase(ExcludeTrailingPathDelimiter(
    StringReplace(Trim(APath), '/', PathDelim, [rfReplaceAll])));
end;

procedure SevenZipSetPassword(const AArchivePath, APassword: string);
begin
  GLock.Acquire;
  try
    GPasswords.AddOrSetValue(PasswordKey(AArchivePath), APassword);
  finally
    GLock.Release;
  end;
end;

procedure SevenZipClearPassword(const AArchivePath: string);
begin
  GLock.Acquire;
  try
    GPasswords.Remove(PasswordKey(AArchivePath));
  finally
    GLock.Release;
  end;
end;

procedure SevenZipClearAllPasswords;
begin
  GLock.Acquire;
  try
    GPasswords.Clear;
    GHeaderEncryption.Clear;
    GCompressionLevels.Clear;
  finally
    GLock.Release;
  end;
end;

procedure SevenZipSetHeaderEncryption(const AArchivePath: string; AEnabled: Boolean);
begin
  GLock.Acquire;
  try
    if AEnabled then
      GHeaderEncryption.AddOrSetValue(PasswordKey(AArchivePath), True)
    else
      GHeaderEncryption.Remove(PasswordKey(AArchivePath));
  finally
    GLock.Release;
  end;
end;

procedure SevenZipSetCompressionLevel(const AArchivePath: string; ALevel: Integer);
begin
  GLock.Acquire;
  try
    if ALevel > 9 then
      ALevel := 9;
    if ALevel >= 0 then
      GCompressionLevels.AddOrSetValue(PasswordKey(AArchivePath), ALevel)
    else
      GCompressionLevels.Remove(PasswordKey(AArchivePath));
  finally
    GLock.Release;
  end;
end;

function CompressionLevelWanted(const AArchivePath: string): Integer;
begin
  GLock.Acquire;
  try
    if not GCompressionLevels.TryGetValue(PasswordKey(AArchivePath), Result) then
      Result := -1;
  finally
    GLock.Release;
  end;
end;

function HeaderEncryptionWanted(const AArchivePath: string): Boolean;
begin
  GLock.Acquire;
  try
    Result := GHeaderEncryption.ContainsKey(PasswordKey(AArchivePath));
  finally
    GLock.Release;
  end;
end;

function SevenZipTryGetPassword(const AArchivePath: string; out APassword: string): Boolean;
begin
  GLock.Acquire;
  try
    Result := GPasswords.TryGetValue(PasswordKey(AArchivePath), APassword);
  finally
    GLock.Release;
  end;
end;

function AllocPassword(const APassword: string; out password: TBStr): HRESULT;
begin
  password := SysAllocString(PWideChar(APassword));
  Result := S_OK;
end;

constructor T7zOpenCallback.Create(const AArchivePath: string; AHasPassword: Boolean;
  const APassword: string);
begin
  inherited Create;
  FArchivePath := AArchivePath;
  FHasPassword := AHasPassword;
  FPassword := APassword;
end;

function T7zOpenCallback.SetTotal(files, bytes: PUInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zOpenCallback.SetCompleted(files, bytes: PUInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zOpenCallback.GetProperty(propID: UInt32; out value: TPropVariant): HRESULT;
begin
  FillChar(value, SizeOf(value), 0);
  if propID = kpidName then
  begin
    value.vt := VT_BSTR;
    value.bstrVal := SysAllocString(PWideChar(WideString(ExtractFileName(FArchivePath))));
  end;
  Result := S_OK;
end;

function T7zOpenCallback.GetStream(name: PWideChar; out inStream: IInStream): HRESULT;
var
  Path: string;
begin
  inStream := nil;
  // Only a sibling of the archive: a volume name never carries a folder.
  if (name = nil) or (ExtractFileName(string(name)) <> string(name)) then
    Exit(S_FALSE);
  Path := TPath.Combine(ExtractFilePath(FArchivePath), string(name));
  if not FileExists(Path) then
    Exit(S_FALSE);
  try
    inStream := T7zFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  except
    Exit(S_FALSE);
  end;
  Result := S_OK;
end;

function T7zOpenCallback.CryptoGetTextPassword(out password: TBStr): HRESULT;
begin
  FAsked := True;
  password := nil;
  if not FHasPassword then
    Exit(E_ABORT);
  Result := AllocPassword(FPassword, password);
end;

function T7zOpenCallback.CryptoGetTextPassword2(out passwordIsDefined: Int32;
  out password: TBStr): HRESULT;
begin
  passwordIsDefined := Ord(FHasPassword);
  Result := CryptoGetTextPassword(password);
end;

constructor T7zExtractCallback.Create(AOut: ISequentialOutStream; AHasPassword: Boolean;
  const APassword: string);
begin
  inherited Create;
  FOut := AOut;
  FOpRes := 0;
  FHasPassword := AHasPassword;
  FPassword := APassword;
end;

function T7zExtractCallback.SetTotal(total: UInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zExtractCallback.SetCompleted(completeValue: PUInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zExtractCallback.GetStream(index: UInt32; out outStream: ISequentialOutStream;
  askExtractMode: Int32): HRESULT;
begin
  if askExtractMode <> 0 then
  begin
    outStream := nil;
    Exit(S_OK);
  end;
  outStream := FOut;
  Result := S_OK;
end;

function T7zExtractCallback.PrepareOperation(askExtractMode: Int32): HRESULT;
begin
  Result := S_OK;
end;

function T7zExtractCallback.SetOperationResult(opRes: Int32): HRESULT;
begin
  FOpRes := opRes;
  Result := S_OK;
end;

function T7zExtractCallback.CryptoGetTextPassword(out password: TBStr): HRESULT;
begin
  // Without a password, decrypting would only produce a data error: stop.
  FAsked := True;
  password := nil;
  if not FHasPassword then
    Exit(E_ABORT);
  Result := AllocPassword(FPassword, password);
end;

function T7zExtractCallback.CryptoGetTextPassword2(out passwordIsDefined: Int32;
  out password: TBStr): HRESULT;
begin
  passwordIsDefined := Ord(FHasPassword);
  Result := CryptoGetTextPassword(password);
end;

constructor T7zTreeExtractCallback.Create(ATargets: TDictionary<UInt32, string>;
  AHasPassword: Boolean; const APassword: string);
begin
  inherited Create;
  FTargets := ATargets;
  FHasPassword := AHasPassword;
  FPassword := APassword;
end;

function T7zTreeExtractCallback.SetTotal(total: UInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zTreeExtractCallback.SetCompleted(completeValue: PUInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zTreeExtractCallback.GetStream(index: UInt32; out outStream: ISequentialOutStream;
  askExtractMode: Int32): HRESULT;
var
  Path: string;
begin
  outStream := nil;
  FCurrent := nil;
  FCurrentPath := '';
  FPartPath := '';
  if (askExtractMode <> 0) or not FTargets.TryGetValue(index, Path) then
    Exit(S_OK);
  try
    FPartPath := StagingName(Path, cPartExt);
    FCurrent := T7zFileStream.Create(FPartPath, fmCreate);
  except
    on E: Exception do
    begin
      FCreateError := E.Message;
      FPartPath := '';
      Exit(E_ABORT);
    end;
  end;
  FCurrentPath := Path;
  outStream := FCurrent;
  Result := S_OK;
end;

function T7zTreeExtractCallback.PrepareOperation(askExtractMode: Int32): HRESULT;
begin
  Result := S_OK;
end;

function T7zTreeExtractCallback.SetOperationResult(opRes: Int32): HRESULT;
var
  Error: string;
begin
  if (opRes <> 0) and (FOpRes = 0) then
    FOpRes := opRes;
  // Releasing the stream closes the file before it takes its name.
  FCurrent := nil;
  Result := S_OK;
  if opRes <> 0 then
    Result := E_ABORT
  else if FPartPath <> '' then
  begin
    if PublishFile(FPartPath, FCurrentPath, Error) then
    begin
      FPartPath := '';
      Inc(FFilesWritten);
    end
    else
    begin
      FCreateError := Error;
      Result := E_ABORT;
    end;
  end;
  if (Result <> S_OK) and (FPartPath <> '') then
  begin
    DeleteFile(PChar(FPartPath));
    FPartPath := '';
  end;
  FCurrentPath := '';
end;

destructor T7zTreeExtractCallback.Destroy;
begin
  // An extraction cut short leaves a file that never got its name.
  FCurrent := nil;
  if FPartPath <> '' then
    DeleteFile(PChar(FPartPath));
  inherited;
end;

function T7zTreeExtractCallback.CryptoGetTextPassword(out password: TBStr): HRESULT;
begin
  FAsked := True;
  password := nil;
  if not FHasPassword then
    Exit(E_ABORT);
  Result := AllocPassword(FPassword, password);
end;

function T7zTreeExtractCallback.CryptoGetTextPassword2(out passwordIsDefined: Int32;
  out password: TBStr): HRESULT;
begin
  passwordIsDefined := Ord(FHasPassword);
  Result := CryptoGetTextPassword(password);
end;

constructor T7zUpdateCallback.Create(const ASourceFile: string);
var
  FH: THandle;
  CT, AT, WT: TFileTime;
begin
  inherited Create;
  FPath := ASourceFile;
  FName := ExtractFileName(ASourceFile);
  FSize := 0;
  FillChar(FTime, SizeOf(FTime), 0);
  if FileExists(ASourceFile) then
  begin
    FSize := TFile.GetSize(ASourceFile);
    FH := CreateFile(PChar(ASourceFile), GENERIC_READ, FILE_SHARE_READ, nil,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
    if FH <> INVALID_HANDLE_VALUE then
    try
      if GetFileTime(FH, @CT, @AT, @WT) then
        FTime := WT;
    finally
      CloseHandle(FH);
    end;
  end;
end;

function T7zUpdateCallback.SetTotal(total: UInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zUpdateCallback.SetCompleted(completeValue: PUInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zUpdateCallback.GetUpdateItemInfo(index: UInt32; newData, newProperties: PInt32;
  indexInArchive: PUInt32): HRESULT;
begin
  if Assigned(newData) then
    newData^ := 1;
  if Assigned(newProperties) then
    newProperties^ := 1;
  if Assigned(indexInArchive) then
    indexInArchive^ := $FFFFFFFF;
  Result := S_OK;
end;

function T7zUpdateCallback.GetProperty(index: UInt32; propID: UInt32;
  out value: TPropVariant): HRESULT;
var
  W: WideString;
begin
  FillChar(value, SizeOf(value), 0);
  case propID of
    kpidPath:
      begin
        W := FName;
        value.vt := VT_BSTR;
        value.bstrVal := SysAllocString(PWideChar(W));
      end;
    kpidIsDir:
      begin
        value.vt := VT_BOOL;
        value.boolVal := False;
      end;
    kpidSize:
      begin
        value.vt := VT_UI8;
        value.uhVal.QuadPart := UInt64(FSize);
      end;
    kpidMTime:
      begin
        value.vt := VT_FILETIME;
        value.filetime := FTime;
      end;
  else
    value.vt := VT_EMPTY;
  end;
  Result := S_OK;
end;

function T7zUpdateCallback.GetStream(index: UInt32; out inStream: ISequentialInStream): HRESULT;
begin
  try
    inStream := T7zFileStream.Create(FPath, fmOpenRead or fmShareDenyWrite);
    Result := S_OK;
  except
    Result := E_FAIL;
  end;
end;

function T7zUpdateCallback.SetOperationResult(opRes: Int32): HRESULT;
begin
  Result := S_OK;
end;

constructor T7zPackCallback.Create(const AKeep: TArray<UInt32>;
  const ANew: TArray<T7zPackItem>; AHasPassword: Boolean; const APassword: string);
begin
  inherited Create;
  FKeep := Copy(AKeep);
  FNew := Copy(ANew);
  FHasPassword := AHasPassword;
  FPassword := APassword;
end;

function T7zPackCallback.CryptoGetTextPassword2(out passwordIsDefined: Int32;
  out password: TBStr): HRESULT;
begin
  passwordIsDefined := Ord(FHasPassword);
  password := nil;
  if FHasPassword then
    Result := AllocPassword(FPassword, password)
  else
    Result := S_OK;
end;

function T7zPackCallback.NewIdx(AIndex: UInt32): Integer;
begin
  Result := Integer(AIndex) - Length(FKeep);
end;

function T7zPackCallback.SetTotal(total: UInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zPackCallback.SetCompleted(completeValue: PUInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zPackCallback.GetUpdateItemInfo(index: UInt32; newData, newProperties: PInt32;
  indexInArchive: PUInt32): HRESULT;
begin
  if Integer(index) < Length(FKeep) then
  begin
    if Assigned(newData) then
      newData^ := 0;
    if Assigned(newProperties) then
      newProperties^ := 0;
    if Assigned(indexInArchive) then
      indexInArchive^ := FKeep[index];
  end
  else
  begin
    if Assigned(newData) then
      newData^ := 1;
    if Assigned(newProperties) then
      newProperties^ := 1;
    if Assigned(indexInArchive) then
      indexInArchive^ := $FFFFFFFF;
  end;
  Result := S_OK;
end;

function T7zPackCallback.GetProperty(index: UInt32; propID: UInt32;
  out value: TPropVariant): HRESULT;
var
  I: Integer;
  W: WideString;
  Item: T7zPackItem;
begin
  FillChar(value, SizeOf(value), 0);
  I := NewIdx(index);
  if (I < 0) or (I > High(FNew)) then
    Exit(S_OK);
  Item := FNew[I];
  case propID of
    kpidPath:
      begin
        W := StringReplace(Item.InnerPath, '/', '\', [rfReplaceAll]);
        value.vt := VT_BSTR;
        value.bstrVal := SysAllocString(PWideChar(W));
      end;
    kpidIsDir:
      begin
        value.vt := VT_BOOL;
        value.boolVal := Item.IsDir;
      end;
    kpidSize:
      begin
        value.vt := VT_UI8;
        value.uhVal.QuadPart := UInt64(Item.Size);
      end;
    kpidMTime:
      begin
        value.vt := VT_FILETIME;
        value.filetime := Item.Time;
      end;
  else
    value.vt := VT_EMPTY;
  end;
  Result := S_OK;
end;

function T7zPackCallback.GetStream(index: UInt32; out inStream: ISequentialInStream): HRESULT;
var
  I: Integer;
begin
  inStream := nil;
  I := NewIdx(index);
  if (I < 0) or (I > High(FNew)) then
    Exit(E_INVALIDARG);
  if FNew[I].IsDir then
    Exit(S_FALSE);
  try
    inStream := T7zFileStream.Create(FNew[I].LocalPath, fmOpenRead or fmShareDenyWrite);
    Result := S_OK;
  except
    Result := E_FAIL;
  end;
end;

function T7zPackCallback.SetOperationResult(opRes: Int32): HRESULT;
begin
  Result := S_OK;
end;

function GuidIsEmpty(const AId: TGUID): Boolean;
begin
  Result := (AId.D1 = 0) and (AId.D2 = 0) and (AId.D3 = 0) and
    (AId.D4[0] = 0) and (AId.D4[1] = 0) and (AId.D4[2] = 0) and (AId.D4[3] = 0) and
    (AId.D4[4] = 0) and (AId.D4[5] = 0) and (AId.D4[6] = 0) and (AId.D4[7] = 0);
end;

function BstrByteLen(B: TBStr): Cardinal;
begin
  if B = nil then
    Exit(0);
  Result := PCardinal(PByte(B) - 4)^;
end;

function PropGuid(const P: TPropVariant): TGUID;
begin
  FillChar(Result, SizeOf(Result), 0);
  if (P.vt = VT_BSTR) and Assigned(P.bstrVal) and
     (BstrByteLen(P.bstrVal) >= SizeOf(TGUID)) then
    Move(P.bstrVal^, Result, SizeOf(TGUID));
end;

procedure AddGuid(var AList: TArray<TGUID>; const AId: TGUID);
var
  I: Integer;
begin
  if GuidIsEmpty(AId) then
    Exit;
  for I := 0 to High(AList) do
    if CompareMem(@AList[I], @AId, SizeOf(TGUID)) then
      Exit;
  SetLength(AList, Length(AList) + 1);
  AList[High(AList)] := AId;
end;

procedure LoadFormatTable;
var
  N, I: UInt32;
  P: TPropVariant;
  Info: T7zFormatInfo;
begin
  SetLength(GFormats, 0);
  if not Assigned(GGetNumberOfFormats) or not Assigned(GGetHandlerProperty2) then
    Exit;
  N := 0;
  if GGetNumberOfFormats(@N) <> S_OK then
    Exit;
  for I := 0 to N - 1 do
  begin
    FillChar(P, SizeOf(P), 0);
    if GGetHandlerProperty2(I, kHandlerClassID, P) <> S_OK then
      Continue;
    Info.ClassID := PropGuid(P);
    PropVariantClear(P);
    if GuidIsEmpty(Info.ClassID) then
      Continue;
    FillChar(P, SizeOf(P), 0);
    if GGetHandlerProperty2(I, kHandlerExtension, P) = S_OK then
    begin
      Info.Extensions := LowerCase(Trim(PropStr(P)));
      PropVariantClear(P);
    end
    else
      Info.Extensions := '';
    SetLength(GFormats, Length(GFormats) + 1);
    GFormats[High(GFormats)] := Info;
  end;
end;

function ArchiveExt(const APath: string): string;
begin
  Result := LowerCase(TPath.GetExtension(APath));
  if (Result <> '') and (Result[1] = '.') then
    Delete(Result, 1, 1);
end;

function FormatMatchesExt(const AFmt: T7zFormatInfo; const AExt: string): Boolean;
var
  Parts: TArray<string>;
  Part: string;
begin
  Result := False;
  if AExt = '' then
    Exit;
  Parts := AFmt.Extensions.Split([' '], TStringSplitOptions.ExcludeEmpty);
  for Part in Parts do
    if SameText(Part, AExt) then
      Exit(True);
end;

function CollectClassIds(const AArchivePath: string): TArray<TGUID>;
var
  Ext: string;
  Fmt: T7zFormatInfo;
begin
  SetLength(Result, 0);
  Ext := ArchiveExt(AArchivePath);
  for Fmt in GFormats do
    if FormatMatchesExt(Fmt, Ext) then
      AddGuid(Result, Fmt.ClassID);
  // The formats of the extension come first; the rest follow, so an archive
  // saved under another extension (a RAR named .zip) still opens by content.
  if Ext = 'rar' then
  begin
    AddGuid(Result, CLSID_CFormatRar5);
    AddGuid(Result, CLSID_CFormatRar);
  end;
  AddGuid(Result, CLSID_CFormat7z);
  if Ext <> 'rar' then
  begin
    AddGuid(Result, CLSID_CFormatRar5);
    AddGuid(Result, CLSID_CFormatRar);
  end;
  // Every other format, each checking its own signature; this alone serves an
  // extension no format claims (a file opened as an archive with Ctrl+PgDn).
  for Fmt in GFormats do
    AddGuid(Result, Fmt.ClassID);
end;

function Create7zObject(const IID: TGUID; outObj: Pointer): HRESULT;
begin
  if not Assigned(GCreateObject) then
    Exit(E_FAIL);
  Result := GCreateObject(@CLSID_CFormat7z, @IID, outObj);
end;

function OpenArchiveEx(const AArchivePath: string; out AArc: IInArchive;
  out AError: string; out AHeadersEncrypted: Boolean): Boolean;
var
  St: IInStream;
  Ids: TArray<TGUID>;
  I: Integer;
  Hr: HRESULT;
  Dummy, MaxCheck: UInt64;
  Cb: T7zOpenCallback;
  OpenCb: IArchiveOpenCallback;
  SawEncrypted, HasPassword: Boolean;
  Password: string;
begin
  Result := False;
  AArc := nil;
  AError := '';
  AHeadersEncrypted := False;
  if not Assigned(GCreateObject) then
  begin
    AError := '7z.dll is not loaded';
    Exit;
  end;
  if not FileExists(AArchivePath) then
  begin
    AError := 'Archive not found';
    Exit;
  end;
  St := T7zFileStream.Create(AArchivePath, fmOpenRead or fmShareDenyWrite);
  Ids := CollectClassIds(AArchivePath);
  MaxCheck := 1 shl 22;
  HasPassword := SevenZipTryGetPassword(AArchivePath, Password);
  Cb := T7zOpenCallback.Create(AArchivePath, HasPassword, Password);
  OpenCb := Cb;
  SawEncrypted := False;
  for I := 0 to High(Ids) do
  begin
    AArc := nil;
    Hr := GCreateObject(@Ids[I], @IID_IInArchive, @AArc);
    if (Hr <> S_OK) or not Assigned(AArc) then
    begin
      AArc := nil;
      Continue;
    end;
    Dummy := 0;
    St.Seek(0, STREAM_SEEK_SET, @Dummy);
    Hr := AArc.Open(St, @MaxCheck, OpenCb);
    if Hr = S_OK then
    begin
      AHeadersEncrypted := Cb.Asked;
      Exit(True);
    end;
    AArc.Close;
    AArc := nil;
    // The handler that asked for the password is the archive's own format:
    // no other handler will open it either.
    if Cb.Asked or (Hr = E_NOTIMPL) then
    begin
      SawEncrypted := True;
      Break;
    end;
  end;
  if SawEncrypted then
    AError := 'Encrypted'
  else
    AError := 'Not a supported archive';
end;

function OpenArchive(const AArchivePath: string; out AArc: IInArchive;
  out AError: string): Boolean;
var
  HeadersEncrypted: Boolean;
begin
  Result := OpenArchiveEx(AArchivePath, AArc, AError, HeadersEncrypted);
end;

// Sets the password (when the archive has one) and header encryption for the
// archive about to be written, so entries added to or kept in an encrypted
// archive stay encrypted.
procedure PrepareOutArchive(const AArchivePath: string; const AArc: IOutArchive;
  AHeadersWereEncrypted: Boolean; out AHasPassword: Boolean; out APassword: string);
var
  Props: ISetProperties;
  Names: array[0..1] of PWideChar;
  Values: array[0..1] of TPropVariant;
  Count, Level: Integer;
begin
  AHasPassword := SevenZipTryGetPassword(AArchivePath, APassword) and (APassword <> '');
  Count := 0;
  FillChar(Values, SizeOf(Values), 0);
  if AHasPassword and (AHeadersWereEncrypted or HeaderEncryptionWanted(AArchivePath)) then
  begin
    Names[Count] := 'he';
    Values[Count].vt := VT_BOOL;
    Values[Count].boolVal := True;
    Inc(Count);
  end;
  Level := CompressionLevelWanted(AArchivePath);
  if Level >= 0 then
  begin
    Names[Count] := 'x';
    Values[Count].vt := VT_UI4;
    Values[Count].ulVal := Cardinal(Level);
    Inc(Count);
  end;
  if (Count > 0) and Supports(AArc, ISetProperties, Props) then
    Props.SetProperties(@Names[0], @Values[0], Count);
end;

function ReadItem(const AArc: IInArchive; AIndex: UInt32; out AItem: T7zItem): Boolean;
var
  P: TPropVariant;
begin
  FillChar(AItem, SizeOf(AItem), 0);
  AItem.Index := AIndex;
  FillChar(P, SizeOf(P), 0);
  if HResOk(AArc.GetProperty(AIndex, kpidPath, P)) then
  begin
    AItem.Path := SevenZipNormInner(PropStr(P));
    PropVariantClear(P);
  end;
  FillChar(P, SizeOf(P), 0);
  if HResOk(AArc.GetProperty(AIndex, kpidIsDir, P)) then
  begin
    AItem.IsDir := PropBool(P);
    PropVariantClear(P);
  end;
  FillChar(P, SizeOf(P), 0);
  if HResOk(AArc.GetProperty(AIndex, kpidSize, P)) then
  begin
    AItem.Size := Int64(PropUInt64(P));
    PropVariantClear(P);
  end;
  FillChar(P, SizeOf(P), 0);
  if HResOk(AArc.GetProperty(AIndex, kpidEncrypted, P)) then
  begin
    AItem.Encrypted := PropBool(P);
    PropVariantClear(P);
  end;
  FillChar(P, SizeOf(P), 0);
  if HResOk(AArc.GetProperty(AIndex, kpidMTime, P)) then
  begin
    AItem.MTime := PropFileTime(P);
    PropVariantClear(P);
  end;
  FillChar(P, SizeOf(P), 0);
  if HResOk(AArc.GetProperty(AIndex, kpidAttrib, P)) then
  begin
    AItem.Attrib := Cardinal(PropUInt64(P));
    PropVariantClear(P);
  end;
  Result := AItem.Path <> '';
end;

function SevenZipLoadEngine(const ADllPath: string): Boolean;
begin
  GLock.Acquire;
  try
    if (GModule <> 0) and Assigned(GCreateObject) then
      Exit(True);
    GModule := LoadLibrary(PChar(ADllPath));
    Result := GModule <> 0;
    if not Result then
      Exit;
    GCreateObject := TCreateObjectFn(GetProcAddress(GModule, 'CreateObject'));
    if not Assigned(GCreateObject) then
    begin
      FreeLibrary(GModule);
      GModule := 0;
      Result := False;
      Exit;
    end;
    GGetNumberOfFormats := TGetNumberOfFormatsFn(
      GetProcAddress(GModule, 'GetNumberOfFormats'));
    GGetHandlerProperty2 := TGetHandlerProperty2Fn(
      GetProcAddress(GModule, 'GetHandlerProperty2'));
    LoadFormatTable;
  finally
    GLock.Release;
  end;
end;

procedure SevenZipUnloadEngine;
begin
  GLock.Acquire;
  try
    GCreateObject := nil;
    GGetNumberOfFormats := nil;
    GGetHandlerProperty2 := nil;
    SetLength(GFormats, 0);
    if Assigned(GPasswords) then
      GPasswords.Clear;
    if GModule <> 0 then
    begin
      FreeLibrary(GModule);
      GModule := 0;
    end;
  finally
    GLock.Release;
  end;
  SevenZipClearNestedCache;
end;

function SevenZipEngineLoaded: Boolean;
begin
  Result := Assigned(GCreateObject);
end;

type
  T7zListCacheEntry = record
    Key: string;
    Password: string;
    FileSize: Int64;
    FileTime: Int64;
    Items: TArray<T7zItem>;
  end;

const
  c7zListCacheCap = 8;

var
  G7zListCache: array[0..c7zListCacheCap - 1] of T7zListCacheEntry;
  G7zListCacheNext: Integer = 0;

procedure Clear7zListCacheLocked;
var
  I: Integer;
begin
  for I := 0 to c7zListCacheCap - 1 do
  begin
    G7zListCache[I].Key := '';
    G7zListCache[I].Password := '';
    G7zListCache[I].FileSize := 0;
    G7zListCache[I].FileTime := 0;
    SetLength(G7zListCache[I].Items, 0);
  end;
  G7zListCacheNext := 0;
end;

function Query7zArchiveVersion(const APath: string; out ASize, ATime: Int64): Boolean;
var
  Info: TWin32FileAttributeData;
begin
  ASize := 0;
  ATime := 0;
  Result := GetFileAttributesExW(PChar(APath), GetFileExInfoStandard, @Info);
  if not Result then
    Exit;
  ASize := (Int64(Info.nFileSizeHigh) shl 32) or Int64(Info.nFileSizeLow);
  ATime := (Int64(Info.ftLastWriteTime.dwHighDateTime) shl 32) or
    Int64(Info.ftLastWriteTime.dwLowDateTime);
end;

function SevenZipListArchive(const AArchivePath: string; out AItems: TArray<T7zItem>;
  out AError: string): Boolean;
var
  Arc: IInArchive;
  N, I: UInt32;
  Item: T7zItem;
  CacheKey, Pass: string;
  FSize, FTime: Int64;
  HaveVer: Boolean;
  CIdx: Integer;
begin
  SetLength(AItems, 0);
  CacheKey := LowerCase(AArchivePath);
  HaveVer := Query7zArchiveVersion(AArchivePath, FSize, FTime);

  GLock.Acquire;
  try
    Pass := '';
    if Assigned(GPasswords) then
      GPasswords.TryGetValue(PasswordKey(AArchivePath), Pass);

    if HaveVer then
      for CIdx := 0 to c7zListCacheCap - 1 do
        if (G7zListCache[CIdx].Key = CacheKey) and
           (G7zListCache[CIdx].Password = Pass) and
           (G7zListCache[CIdx].FileSize = FSize) and
           (G7zListCache[CIdx].FileTime = FTime) then
        begin
          AItems := Copy(G7zListCache[CIdx].Items);
          Exit(True);
        end;

    Result := OpenArchive(AArchivePath, Arc, AError);
    if not Result then
      Exit;
    if not HResOk(Arc.GetNumberOfItems(N)) then
    begin
      AError := 'GetNumberOfItems failed';
      Result := False;
      Exit;
    end;
    SetLength(AItems, N);
    for I := 0 to N - 1 do
    begin
      ReadItem(Arc, I, Item);
      if (Item.Path = '') and (N = 1) then
        Item.Path := TPath.GetFileNameWithoutExtension(AArchivePath);
      AItems[I] := Item;
    end;
    Arc.Close;

    if HaveVer then
    begin
      CIdx := -1;
      for I := 0 to c7zListCacheCap - 1 do
        if G7zListCache[I].Key = CacheKey then
        begin
          CIdx := Integer(I);
          Break;
        end;
      if CIdx < 0 then
      begin
        CIdx := G7zListCacheNext;
        G7zListCacheNext := (G7zListCacheNext + 1) mod c7zListCacheCap;
      end;
      G7zListCache[CIdx].Key := CacheKey;
      G7zListCache[CIdx].Password := Pass;
      G7zListCache[CIdx].FileSize := FSize;
      G7zListCache[CIdx].FileTime := FTime;
      G7zListCache[CIdx].Items := Copy(AItems);
    end;
  finally
    GLock.Release;
  end;
end;

function SevenZipExtractFile(const AArchivePath, AInnerPath: string; AMaxBytes: Int64;
  out ABytes: TBytes; out AError: string): Boolean;
var
  Arc: IInArchive;
  Items: TArray<T7zItem>;
  Dummy: string;
  I: Integer;
  Idx: UInt32;
  Want: string;
    Mem: T7zMemOutStream;
    Hold: ISequentialOutStream;
    Cb: T7zExtractCallback;
    HoldCb: IArchiveExtractCallback;
    Hr: HRESULT;
    Password: string;
    HasPassword: Boolean;
begin
  Result := False;
  SetLength(ABytes, 0);
  AError := '';
  Want := SevenZipNormInner(AInnerPath);
  if Want = '' then
  begin
    AError := 'Empty inner path';
    Exit;
  end;
  if not SevenZipListArchive(AArchivePath, Items, Dummy) then
  begin
    AError := Dummy;
    Exit;
  end;
  Idx := $FFFFFFFF;
    for I := 0 to High(Items) do
    if (not Items[I].IsDir) and SameText(Items[I].Path, Want) then
    begin
      Idx := Items[I].Index;
      Break;
    end;
  if Idx = $FFFFFFFF then
  begin
    AError := 'Not found';
    Exit;
  end;

  GLock.Acquire;
  try
    if not OpenArchive(AArchivePath, Arc, AError) then
      Exit;
    Mem := T7zMemOutStream.Create(AMaxBytes);
    Hold := Mem;
    HasPassword := SevenZipTryGetPassword(AArchivePath, Password);
    Cb := T7zExtractCallback.Create(Mem, HasPassword, Password);
    HoldCb := Cb;
    Hr := Arc.Extract(@Idx, 1, 0, HoldCb);
    if Mem.Overflow then
    begin
      AError := 'Too large';
      Arc.Close;
      Exit;
    end;
    if (not HResOk(Hr)) or (Cb.OpRes <> 0) then
    begin
      if Cb.Asked or (Cb.OpRes = 9) then
        AError := 'Encrypted'
      else
        AError := 'Extract failed';
      Arc.Close;
      Exit;
    end;
    Result := Mem.CopyBytes(ABytes);
    Arc.Close;
  finally
    GLock.Release;
  end;
end;

function SevenZipExtractToFile(const AArchivePath, AInnerPath, ADestPath: string;
  out AError: string): Boolean;
var
  Arc: IInArchive;
  Items: TArray<T7zItem>;
  Dummy: string;
  I: Integer;
  Idx: UInt32;
  Want, ParentDir, Part: string;
  Dst: T7zFileStream;
  Hold: ISequentialOutStream;
  Cb: T7zExtractCallback;
  HoldCb: IArchiveExtractCallback;
  Hr: HRESULT;
  Password: string;
  HasPassword: Boolean;
begin
  Result := False;
  AError := '';
  if HasNameWindowsWouldCut(ADestPath) then
  begin
    AError := 'A name ending in a space or a dot cannot be written';
    Exit;
  end;
  Want := SevenZipNormInner(AInnerPath);
  if Want = '' then
  begin
    AError := 'Empty inner path';
    Exit;
  end;
  if not SevenZipListArchive(AArchivePath, Items, Dummy) then
  begin
    AError := Dummy;
    Exit;
  end;
  Idx := $FFFFFFFF;
  // The name in the same case first: an archive can hold both.
  for I := 0 to High(Items) do
    if (not Items[I].IsDir) and (Items[I].Path = Want) then
    begin
      Idx := Items[I].Index;
      Break;
    end;
  if Idx = $FFFFFFFF then
    for I := 0 to High(Items) do
      if (not Items[I].IsDir) and SameText(Items[I].Path, Want) then
      begin
        Idx := Items[I].Index;
        Break;
      end;
  if Idx = $FFFFFFFF then
  begin
    AError := 'Not found';
    Exit;
  end;

  ParentDir := ExtractFilePath(ADestPath);
  if (ParentDir <> '') and not ForceDirectories(ParentDir) then
  begin
    if GetLastError = ERROR_ACCESS_DENIED then
      AError := 'Access denied'
    else
      AError := SysErrorMessage(GetLastError);
    Exit;
  end;
  Part := StagingName(ADestPath, cPartExt);
  GLock.Acquire;
  try
    if not OpenArchive(AArchivePath, Arc, AError) then
      Exit;
    try
      Dst := T7zFileStream.Create(Part, fmCreate);
    except
      on E: Exception do
      begin
        if Pos(LowerCase(SysErrorMessage(ERROR_ACCESS_DENIED)), LowerCase(E.Message)) > 0 then
          AError := 'Access denied'
        else
          AError := E.Message;
        Arc.Close;
        Exit;
      end;
    end;
    Hold := Dst;
    HasPassword := SevenZipTryGetPassword(AArchivePath, Password);
    Cb := T7zExtractCallback.Create(Hold, HasPassword, Password);
    HoldCb := Cb;
    Hr := Arc.Extract(@Idx, 1, 0, HoldCb);
    Arc.Close;
    if (not HResOk(Hr)) or (Cb.OpRes <> 0) then
    begin
      if Cb.Asked or (Cb.OpRes = 9) then
        AError := 'Encrypted'
      else
        AError := 'Extract failed';
      Exit;
    end;
    // Both references have to go before the file can be renamed.
    HoldCb := nil;
    Hold := nil;
    Result := PublishFile(Part, ADestPath, AError);
  finally
    HoldCb := nil;
    Hold := nil;
    GLock.Release;
    if not Result and FileExists(Part) then
      DeleteFile(PChar(Part));
  end;
end;

function SevenZipExtractTree(const AArchivePath, AInnerDir, ADestDir: string;
  AOverwrite: Boolean; out AError: string): Boolean;
var
  Items: TArray<T7zItem>;
  Targets: TDictionary<UInt32, string>;
  Indices: TArray<UInt32>;
  Written: TList<string>;
  Arc: IInArchive;
  Cb: T7zTreeExtractCallback;
  HoldCb: IArchiveExtractCallback;
  Want, Prefix, Rel, Dest, Password, Dir: string;
  Taken: TDictionary<string, Boolean>;
  LeftOut: Integer;
  I: Integer;
  Key: UInt32;
  Found, HasPassword: Boolean;
  Hr: HRESULT;
begin
  Result := False;
  AError := '';
  Want := SevenZipNormInner(AInnerDir);
  if Want = '' then
    Prefix := ''
  else
    Prefix := Want + '/';
  if not SevenZipListArchive(AArchivePath, Items, AError) then
    Exit;

  Targets := TDictionary<UInt32, string>.Create;
  Written := TList<string>.Create;
  Taken := TDictionary<string, Boolean>.Create;
  LeftOut := 0;
  try
    Found := Want = '';
    for I := 0 to High(Items) do
    begin
      if SameText(Items[I].Path, Want) and Items[I].IsDir then
        Found := True;
      if (Prefix <> '') and not SameText(Copy(Items[I].Path, 1, Length(Prefix)), Prefix) then
        Continue;
      Rel := Copy(Items[I].Path, Length(Prefix) + 1, MaxInt);
      if Rel = '' then
        Continue;
      Found := True;
      // An entry that climbs out of the target folder, or whose name Windows
      // would change, is not unpacked.
      if (Rel = '..') or Rel.StartsWith('../') or Rel.EndsWith('/..') or
         (Pos('/../', Rel) > 0) or (Pos(':', Rel) > 0) or
         HasNameWindowsWouldCut(Rel) then
      begin
        Inc(LeftOut);
        Continue;
      end;
      Dest := TPath.Combine(ADestDir, Rel.Replace('/', PathDelim));
      if Items[I].IsDir then
      begin
        Written.Add(Dest);
        Continue;
      end;
      if (not AOverwrite) and FileExists(Dest) then
      begin
        AError := 'Already exists';
        Exit;
      end;
      // Names the archive keeps apart can be one file on disk: the first stays.
      if Taken.ContainsKey(AnsiLowerCase(Dest)) then
      begin
        Inc(LeftOut);
        Continue;
      end;
      Taken.Add(AnsiLowerCase(Dest), True);
      Targets.Add(Items[I].Index, Dest);
    end;
    if not Found then
    begin
      AError := 'Not found';
      Exit;
    end;

    Written.Add(ADestDir);
    for Dest in Targets.Values do
    begin
      Dir := ExcludeTrailingPathDelimiter(ExtractFilePath(Dest));
      if (Dir <> '') and not Written.Contains(Dir) then
        Written.Add(Dir);
    end;
    for Dir in Written do
      if not ForceDirectories(Dir) then
      begin
        AError := 'Cannot create the folder ' + Dir;
        Exit;
      end;
    if Targets.Count = 0 then
    begin
      Result := LeftOut = 0;
      if not Result then
        AError := Format('%d entries were not unpacked', [LeftOut]);
      Exit;
    end;

    SetLength(Indices, Targets.Count);
    I := 0;
    for Key in Targets.Keys do
    begin
      Indices[I] := Key;
      Inc(I);
    end;
    TArray.Sort<UInt32>(Indices);

    GLock.Acquire;
    try
      if not OpenArchive(AArchivePath, Arc, AError) then
        Exit;
      HasPassword := SevenZipTryGetPassword(AArchivePath, Password);
      Cb := T7zTreeExtractCallback.Create(Targets, HasPassword, Password);
      HoldCb := Cb;
      Hr := Arc.Extract(@Indices[0], Length(Indices), 0, HoldCb);
      Arc.Close;
      if (not HResOk(Hr)) or (Cb.OpRes <> 0) or (Cb.CreateError <> '') then
      begin
        if Cb.Asked or (Cb.OpRes = 9) then
          AError := 'Encrypted'
        else if Cb.CreateError <> '' then
        begin
          if Pos(LowerCase(SysErrorMessage(ERROR_ACCESS_DENIED)),
               LowerCase(Cb.CreateError)) > 0 then
            AError := 'Access denied'
          else
            AError := Cb.CreateError;
        end
        else
          AError := 'Extract failed';
        Exit;
      end;
      if Cb.FilesWritten <> Targets.Count then
        AError := 'Extract failed'
      else if LeftOut > 0 then
        AError := Format('%d entries were not unpacked', [LeftOut])
      else
        Result := True;
    finally
      HoldCb := nil;
      GLock.Release;
    end;
  finally
    Taken.Free;
    Written.Free;
    Targets.Free;
  end;
end;

type
  /// <summary>Extract callback of a test run: no stream is given, so 7z.dll only
  /// unpacks to check the CRCs; each item's result is recorded, and a failure
  /// does not stop the run.</summary>
  T7zTestCallback = class(TInterfacedObject, IProgress, IArchiveExtractCallback,
    ICryptoGetTextPassword, ICryptoGetTextPassword2)
  private
    FCancelled: TFunc<Boolean>;
    FCurrent: UInt32;
    FFailed: TDictionary<UInt32, Int32>;
    FPassword: string;
    FHasPassword: Boolean;
    FAsked: Boolean;
    FStopped: Boolean;
  public
    constructor Create(const ACancelled: TFunc<Boolean>; AHasPassword: Boolean;
      const APassword: string);
    destructor Destroy; override;
    function SetTotal(total: UInt64): HRESULT; stdcall;
    function SetCompleted(completeValue: PUInt64): HRESULT; stdcall;
    function GetStream(index: UInt32; out outStream: ISequentialOutStream;
      askExtractMode: Int32): HRESULT; stdcall;
    function PrepareOperation(askExtractMode: Int32): HRESULT; stdcall;
    function SetOperationResult(opRes: Int32): HRESULT; stdcall;
    function CryptoGetTextPassword(out password: TBStr): HRESULT; stdcall;
    function CryptoGetTextPassword2(out passwordIsDefined: Int32;
      out password: TBStr): HRESULT; stdcall;
    property Failed: TDictionary<UInt32, Int32> read FFailed;
    property Asked: Boolean read FAsked;
    property Stopped: Boolean read FStopped;
  end;

constructor T7zTestCallback.Create(const ACancelled: TFunc<Boolean>;
  AHasPassword: Boolean; const APassword: string);
begin
  inherited Create;
  FCancelled := ACancelled;
  FFailed := TDictionary<UInt32, Int32>.Create;
  FHasPassword := AHasPassword;
  FPassword := APassword;
end;

destructor T7zTestCallback.Destroy;
begin
  FFailed.Free;
  inherited;
end;

function T7zTestCallback.SetTotal(total: UInt64): HRESULT;
begin
  Result := S_OK;
end;

function T7zTestCallback.SetCompleted(completeValue: PUInt64): HRESULT;
begin
  if Assigned(FCancelled) and FCancelled() then
  begin
    FStopped := True;
    Exit(E_ABORT);
  end;
  Result := S_OK;
end;

function T7zTestCallback.GetStream(index: UInt32; out outStream: ISequentialOutStream;
  askExtractMode: Int32): HRESULT;
begin
  FCurrent := index;
  outStream := nil;
  Result := S_OK;
end;

function T7zTestCallback.PrepareOperation(askExtractMode: Int32): HRESULT;
begin
  Result := S_OK;
end;

function T7zTestCallback.SetOperationResult(opRes: Int32): HRESULT;
begin
  if opRes <> 0 then
    FFailed.AddOrSetValue(FCurrent, opRes);
  Result := S_OK;
end;

function T7zTestCallback.CryptoGetTextPassword(out password: TBStr): HRESULT;
begin
  FAsked := True;
  password := nil;
  if not FHasPassword then
    Exit(E_ABORT);
  Result := AllocPassword(FPassword, password);
end;

function T7zTestCallback.CryptoGetTextPassword2(out passwordIsDefined: Int32;
  out password: TBStr): HRESULT;
begin
  passwordIsDefined := Ord(FHasPassword);
  Result := CryptoGetTextPassword(password);
end;

function SevenZipTestArchive(const AArchivePath: string; const ACancelled: TFunc<Boolean>;
  out AResult: T7zTestResult; out AError: string): Boolean;
var
  Items: TArray<T7zItem>;
  Arc: IInArchive;
  Cb: T7zTestCallback;
  HoldCb: IArchiveExtractCallback;
  Password: string;
  HasPassword: Boolean;
  Hr: HRESULT;
  I: Integer;
  Code: Int32;
  Reason: string;
begin
  Result := False;
  AResult := Default(T7zTestResult);
  if not SevenZipListArchive(AArchivePath, Items, AError) then
    Exit;
  for I := 0 to High(Items) do
    if not Items[I].IsDir then
      Inc(AResult.Checked);
  if AResult.Checked = 0 then
    Exit(True);

  GLock.Acquire;
  try
    if not OpenArchive(AArchivePath, Arc, AError) then
      Exit;
    HasPassword := SevenZipTryGetPassword(AArchivePath, Password);
    Cb := T7zTestCallback.Create(ACancelled, HasPassword, Password);
    HoldCb := Cb;
    try
      Hr := Arc.Extract(nil, $FFFFFFFF, 1, HoldCb);
      Arc.Close;
      if Cb.Stopped then
      begin
        AResult.Cancelled := True;
        Exit(True);
      end;
      if Cb.Asked and (Cb.Failed.Count = 0) and not HResOk(Hr) then
      begin
        AError := 'Encrypted';
        Exit;
      end;
      for I := 0 to High(Items) do
        if (not Items[I].IsDir) and Cb.Failed.TryGetValue(Items[I].Index, Code) then
        begin
          case Code of
            1: Reason := 'unsupported method';
            2: Reason := 'data error';
            3: Reason := 'CRC error';
            4: Reason := 'unavailable data';
            5: Reason := 'unexpected end of data';
            6: Reason := 'data after the end';
            7: Reason := 'not an archive';
            8: Reason := 'headers error';
            9: Reason := 'wrong password';
          else
            Reason := 'error ' + IntToStr(Code);
          end;
          AResult.Errors := AResult.Errors + [Items[I].Path + ' (' + Reason + ')'];
          Inc(AResult.Failed);
        end;
      Result := True;
    finally
      HoldCb := nil;
    end;
  finally
    GLock.Release;
  end;
end;

function SevenZipCreateSimpleArchive(const AArchivePath, ASourceFile: string;
  out AError: string): Boolean;
begin
  Result := SevenZipAddLocalPath(AArchivePath, ASourceFile,
    ExtractFileName(ASourceFile), True, AError);
end;

function NestedCacheDir: string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'mtn2-7z-nested');
end;

function SevenZipResolveNestedArchive(const AOuterArchivePath, AEntryPath: string;
  out ATempFilePath: string; out AError: string): Boolean;
var
  Want, Key, Dir, FileName, Cached: string;
  OuterStamp: TDateTime;
  Items: TArray<T7zItem>;
  Dummy: string;
  I: Integer;
  Size: Int64;
  Data: TBytes;
begin
  Result := False;
  AError := '';
  ATempFilePath := '';
  Want := SevenZipNormInner(AEntryPath);
  if Want = '' then
  begin
    AError := 'Empty inner path';
    Exit;
  end;

  OuterStamp := 0;
  if TFile.Exists(AOuterArchivePath) then
    OuterStamp := TFile.GetLastWriteTime(AOuterArchivePath);
  Key := LowerCase(AOuterArchivePath) + '|' + LowerCase(Want) + '|' +
    FormatDateTime('yyyymmddhhnnsszzz', OuterStamp);

  GLock.Acquire;
  try
    if Assigned(GNestedCache) and GNestedCache.TryGetValue(Key, Cached) and
       TFile.Exists(Cached) then
    begin
      ATempFilePath := Cached;
      Exit(True);
    end;
  finally
    GLock.Release;
  end;

  if not SevenZipListArchive(AOuterArchivePath, Items, Dummy) then
  begin
    AError := Dummy;
    Exit;
  end;
  Size := -1;
  for I := 0 to High(Items) do
    if (not Items[I].IsDir) and SameText(Items[I].Path, Want) then
    begin
      Size := Items[I].Size;
      Break;
    end;
  if Size < 0 then
  begin
    AError := 'Not found';
    Exit;
  end;

  if not SevenZipExtractFile(AOuterArchivePath, Want, Size + 4096, Data, AError) then
    Exit;

  GLock.Acquire;
  try
    Dir := NestedCacheDir;
    TDirectory.CreateDirectory(Dir);
    Inc(GNestedSeq);
    FileName := Format('n%.6d_%s', [GNestedSeq, ExtractFileName(Want)]);
    if ExtractFileName(Want) = '' then
      FileName := Format('n%.6d.bin', [GNestedSeq]);
    Cached := TPath.Combine(Dir, FileName);
    TFile.WriteAllBytes(Cached, Data);
    if not Assigned(GNestedCache) then
      GNestedCache := TDictionary<string, string>.Create;
    GNestedCache.AddOrSetValue(Key, Cached);
  finally
    GLock.Release;
  end;
  ATempFilePath := Cached;
  Result := True;
end;

procedure SevenZipClearNestedCache;
var
  Dir: string;
begin
  GLock.Acquire;
  try
    if Assigned(GNestedCache) then
      GNestedCache.Clear;
  finally
    GLock.Release;
  end;
  Dir := NestedCacheDir;
  if TDirectory.Exists(Dir) then
    try
      TDirectory.Delete(Dir, True);
    except
      // Best effort -- a file still open (e.g. mid-read) just stays behind
      // in the OS temp dir; not worth failing shutdown over.
    end;
end;

procedure AppendPackItem(var AItems: TArray<T7zPackItem>; const AItem: T7zPackItem);
var
  N: Integer;
begin
  N := Length(AItems);
  SetLength(AItems, N + 1);
  AItems[N] := AItem;
end;

procedure FillPackTimes(const APath: string; var AItem: T7zPackItem);
var
  FH: THandle;
  CT, AT, WT: TFileTime;
begin
  FillChar(AItem.Time, SizeOf(AItem.Time), 0);
  FH := CreateFile(PChar(APath), GENERIC_READ, FILE_SHARE_READ, nil,
    OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL or FILE_FLAG_BACKUP_SEMANTICS, 0);
  if FH = INVALID_HANDLE_VALUE then
    Exit;
  try
    if GetFileTime(FH, @CT, @AT, @WT) then
      AItem.Time := WT;
  finally
    CloseHandle(FH);
  end;
end;

// Lists a folder into AItems. A folder that cannot be listed raises: packing
// the rest would report a copy that is not whole.
// True when an entry, or a folder some entry lies in, has this name in this case.
function ArchiveHasName(const AArc: IInArchive; ACount: UInt32; const AName: string): Boolean;
var
  I: UInt32;
  Item: T7zItem;
begin
  Result := False;
  if ACount = 0 then
    Exit;
  for I := 0 to ACount - 1 do
  begin
    ReadItem(AArc, I, Item);
    if (Item.Path = AName) or Item.Path.StartsWith(AName + '/') then
      Exit(True);
  end;
end;

procedure CollectPackFolder(const ADir, AInner: string; var AItems: TArray<T7zPackItem>);
var
  SR: TSearchRec;
  Code: Integer;
  Item: T7zPackItem;
  Local, Inner: string;
  Empty: Boolean;
begin
  Empty := True;
  Code := System.SysUtils.FindFirst(IncludeTrailingPathDelimiter(ADir) + '*',
    faAnyFile, SR);
  if Code = 0 then
  try
    repeat
      if (SR.Name <> '.') and (SR.Name <> '..') then
      begin
        Empty := False;
        Local := IncludeTrailingPathDelimiter(ADir) + SR.Name;
        if AInner = '' then
          Inner := SR.Name
        else
          Inner := AInner + '/' + SR.Name;
        if (SR.Attr and faDirectory) <> 0 then
          CollectPackFolder(Local, Inner, AItems)
        else
        begin
          FillChar(Item, SizeOf(Item), 0);
          Item.LocalPath := Local;
          Item.InnerPath := Inner;
          Item.Size := SR.Size;
          FillPackTimes(Local, Item);
          AppendPackItem(AItems, Item);
        end;
      end;
      Code := System.SysUtils.FindNext(SR);
    until Code <> 0;
  finally
    System.SysUtils.FindClose(SR);
  end;
  if (Code <> ERROR_NO_MORE_FILES) and (Code <> ERROR_FILE_NOT_FOUND) then
    raise EInOutError.CreateFmt('Cannot read %s: %s', [ADir, SysErrorMessage(Code)]);
  if Empty and (AInner <> '') then
  begin
    FillChar(Item, SizeOf(Item), 0);
    Item.LocalPath := ADir;
    Item.InnerPath := AInner;
    Item.IsDir := True;
    FillPackTimes(ADir, Item);
    AppendPackItem(AItems, Item);
  end;
end;

procedure CollectPackTree(const ALocalPath, AInnerPath: string;
  var AItems: TArray<T7zPackItem>);
var
  Item: T7zPackItem;
  Root, Inner: string;
begin
  Root := ExcludeTrailingPathDelimiter(ALocalPath);
  Inner := SevenZipNormInner(AInnerPath);
  if TFile.Exists(Root) and not TDirectory.Exists(Root) then
  begin
    FillChar(Item, SizeOf(Item), 0);
    Item.LocalPath := Root;
    if Inner = '' then
      Item.InnerPath := ExtractFileName(Root)
    else
      Item.InnerPath := Inner;
    Item.Size := TFile.GetSize(Root);
    FillPackTimes(Root, Item);
    AppendPackItem(AItems, Item);
  end
  else if TDirectory.Exists(Root) then
    CollectPackFolder(Root, Inner, AItems);
end;

function SevenZipAddLocalPath(const AArchivePath, ALocalPath, AInnerPath: string;
  AOverwrite: Boolean; out AError: string): Boolean;
var
  NewItems: TArray<T7zPackItem>;
  Keep: TArray<UInt32>;
  ArcIn: IInArchive;
  ArcOut: IOutArchive;
  OutSt: IOutStream;
  Cb: IArchiveUpdateCallback;
  Hr: HRESULT;
  N, I: UInt32;
  Old: T7zItem;
  Skip: Boolean;
  J, K: Integer;
  TmpPath, Want, Password: string;
  ExistsArc, HeadersEncrypted, HasPassword: Boolean;
begin
  Result := False;
  AError := '';
  SetLength(NewItems, 0);
  try
    CollectPackTree(ALocalPath, AInnerPath, NewItems);
  except
    on E: Exception do
    begin
      AError := E.Message;
      Exit;
    end;
  end;
  if Length(NewItems) = 0 then
  begin
    AError := 'Nothing to pack';
    Exit;
  end;
    ExistsArc := FileExists(AArchivePath);
  TmpPath := StagingName(AArchivePath, '.mtn2-pack.tmp');
  GLock.Acquire;
  try
    if not Assigned(GCreateObject) then
    begin
      AError := '7z.dll is not loaded';
      Exit;
    end;
    SetLength(Keep, 0);
    ArcIn := nil;
    ArcOut := nil;
    HeadersEncrypted := False;
    if ExistsArc then
    begin
      if not OpenArchiveEx(AArchivePath, ArcIn, AError, HeadersEncrypted) then
        Exit;
      if not HResOk(ArcIn.GetNumberOfItems(N)) then
      begin
        AError := 'GetNumberOfItems failed';
        Exit;
      end;
      for I := 0 to N - 1 do
      begin
        ReadItem(ArcIn, I, Old);
        Skip := False;
        for J := 0 to High(NewItems) do
        begin
          Want := SevenZipNormInner(NewItems[J].InnerPath);
          if (Old.Path = Want) or
             (SameText(Old.Path, Want) and not ArchiveHasName(ArcIn, N, Want)) then
          begin
            if not AOverwrite then
            begin
              AError := 'Already exists';
              Exit;
            end;
            Skip := True;
            Break;
          end;
        end;
        if not Skip then
        begin
          K := Length(Keep);
          SetLength(Keep, K + 1);
          Keep[K] := I;
        end;
      end;
      // Same handler object implements IInArchive + IOutArchive for .7z.
      if not Supports(ArcIn, IOutArchive, ArcOut) then
      begin
        AError := 'This archive format cannot be updated';
        Exit;
      end;
    end
    else
    begin
      Hr := Create7zObject(IID_IOutArchive, @ArcOut);
      if not HResOk(Hr) or not Assigned(ArcOut) then
      begin
        AError := Format('CreateObject(IOutArchive) failed: 0x%x', [Hr]);
        Exit;
      end;
    end;
    if FileExists(TmpPath) then
      TFile.Delete(TmpPath);
    PrepareOutArchive(AArchivePath, ArcOut, HeadersEncrypted, HasPassword, Password);
    OutSt := T7zFileStream.Create(TmpPath, fmCreate);
    Cb := T7zPackCallback.Create(Keep, NewItems, HasPassword, Password);
    Hr := ArcOut.UpdateItems(OutSt, UInt32(Length(Keep) + Length(NewItems)), Cb);
    OutSt := nil;
    Cb := nil;
    ArcOut := nil;
    if Assigned(ArcIn) then
    begin
      ArcIn.Close;
      ArcIn := nil;
    end;
    if not HResOk(Hr) then
    begin
      if FileExists(TmpPath) then
        TFile.Delete(TmpPath);
      AError := Format('UpdateItems failed: 0x%x', [Hr]);
      Exit;
    end;
    // One replacing rename: the archive keeps its name until the rebuilt one
    // takes over, so a failure never leaves the path empty.
    if not FlushFileByName(TmpPath) or not MoveFileEx(PChar(TmpPath),
      PChar(AArchivePath), MOVEFILE_REPLACE_EXISTING or MOVEFILE_COPY_ALLOWED) then
    begin
      if FileExists(TmpPath) then
        TFile.Delete(TmpPath);
      AError := 'Cannot replace archive: ' + SysErrorMessage(GetLastError);
      Exit;
    end;
    Result := True;
  finally
    GLock.Release;
  end;
end;

function SevenZipDeleteInner(const AArchivePath, AInnerPath: string;
  out AError: string): Boolean;
var
  Keep: TArray<UInt32>;
  NoNew: TArray<T7zPackItem>;
  ArcIn: IInArchive;
  ArcOut: IOutArchive;
  OutSt: IOutStream;
  Cb: IArchiveUpdateCallback;
  Hr: HRESULT;
  N, I: UInt32;
  Old: T7zItem;
  Want, TmpPath, Password: string;
  Removed, K: Integer;
  HeadersEncrypted, HasPassword, Exact: Boolean;
begin
  Result := False;
  AError := '';
  Want := SevenZipNormInner(AInnerPath);
  if (Want = '') or not FileExists(AArchivePath) then
  begin
    AError := 'Not found';
    Exit;
  end;
  TmpPath := StagingName(AArchivePath, '.mtn2-pack.tmp');
  GLock.Acquire;
  try
    if not Assigned(GCreateObject) then
    begin
      AError := '7z.dll is not loaded';
      Exit;
    end;
    SetLength(Keep, 0);
    SetLength(NoNew, 0);
    ArcIn := nil;
    ArcOut := nil;
    if not OpenArchiveEx(AArchivePath, ArcIn, AError, HeadersEncrypted) then
      Exit;
    if not HResOk(ArcIn.GetNumberOfItems(N)) then
    begin
      AError := 'GetNumberOfItems failed';
      Exit;
    end;
    Removed := 0;
    Exact := ArchiveHasName(ArcIn, N, Want);
    for I := 0 to N - 1 do
    begin
      ReadItem(ArcIn, I, Old);
      if (Exact and ((Old.Path = Want) or Old.Path.StartsWith(Want + '/'))) or
         (not Exact and (SameText(Old.Path, Want) or
         Old.Path.StartsWith(Want + '/', True))) then
        Inc(Removed)
      else
      begin
        K := Length(Keep);
        SetLength(Keep, K + 1);
        Keep[K] := I;
      end;
    end;
    if Removed = 0 then
    begin
      AError := 'Not found';
      Exit;
    end;
    if not Supports(ArcIn, IOutArchive, ArcOut) then
    begin
      AError := 'This archive format cannot be updated';
      Exit;
    end;
    if FileExists(TmpPath) then
      TFile.Delete(TmpPath);
    PrepareOutArchive(AArchivePath, ArcOut, HeadersEncrypted, HasPassword, Password);
    OutSt := T7zFileStream.Create(TmpPath, fmCreate);
    Cb := T7zPackCallback.Create(Keep, NoNew, HasPassword, Password);
    Hr := ArcOut.UpdateItems(OutSt, UInt32(Length(Keep)), Cb);
    OutSt := nil;
    Cb := nil;
    ArcOut := nil;
    ArcIn.Close;
    ArcIn := nil;
    if not HResOk(Hr) then
    begin
      if FileExists(TmpPath) then
        TFile.Delete(TmpPath);
      AError := Format('UpdateItems failed: 0x%x', [Hr]);
      Exit;
    end;
    if not FlushFileByName(TmpPath) or not MoveFileEx(PChar(TmpPath),
      PChar(AArchivePath), MOVEFILE_REPLACE_EXISTING or MOVEFILE_COPY_ALLOWED) then
    begin
      if FileExists(TmpPath) then
        TFile.Delete(TmpPath);
      AError := 'Cannot replace archive: ' + SysErrorMessage(GetLastError);
      Exit;
    end;
    Result := True;
  finally
    GLock.Release;
  end;
end;

initialization
  GLock := TCriticalSection.Create;
  GPasswords := TDictionary<string, string>.Create;
  GHeaderEncryption := TDictionary<string, Boolean>.Create;
  GCompressionLevels := TDictionary<string, Integer>.Create;
  GNestedCache := TDictionary<string, string>.Create;
  GNestedSeq := 0;
  GModule := 0;
  GCreateObject := nil;
  GGetNumberOfFormats := nil;
  GGetHandlerProperty2 := nil;

finalization
  SevenZipUnloadEngine;
  FreeAndNil(GPasswords);
  FreeAndNil(GHeaderEncryption);
  FreeAndNil(GCompressionLevels);
  FreeAndNil(GNestedCache);
  FreeAndNil(GLock);

end.

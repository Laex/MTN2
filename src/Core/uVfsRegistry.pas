unit uVfsRegistry;

{ Scheme / predicate -> IVirtualFileSystem registry (SDS §5 / Plugin prep).
  Host uses CreateDefaultVfs; extra backends register without Dual Panel edits. }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  uVfsTypes, uTextEncoding;

type
  TVfsUriPredicate = reference to function(const AURI: string): Boolean;

  /// <summary>Which URI shape Enter should build to navigate into a file
  /// registered via RegisterArchiveExtension. akZipChain appends "!/" to the
  /// file:// URI (built-in zip backend, priority 20 in GlobalVfsRegistry);
  /// akPluginScheme rewrites it to "&lt;scheme&gt;:///&lt;path&gt;!/" where the
  /// scheme belongs to a plugin (mtn.7z: "7z"; declared by the plugin's
  /// manifest, see uPluginManifest.pas).</summary>
  TArchiveExtensionKind = (akZipChain, akPluginScheme);

const
  /// <summary>Plugin entries never sort ahead of the built-in backends
  /// (find 10, sys/recycle/ws/sftp 15, archive 20, archive extensions 50)
  /// unless the plugin holds an override grant for that scheme or extension.</summary>
  cPluginMinPriority = 60;
  /// <summary>Priority ceiling of a granted override: ahead of every built-in.</summary>
  cOverridePriority = 5;

type
  /// <summary>How TVfsRegistryRoot should dispatch Copy/Move. Pure function
  /// of URIs + plugin-ownership flags so tests do not need a live VFS.</summary>
  TVfsTransferRoute = (vtrNotSupported, vtrFile, vtrZip, vtrSftp,
    vtrPluginBackend, vtrPluginDest, vtrPluginExtract,
    vtrCopyThenDelete, vtrViaTemp);

  IVfsRegistry = interface
    ['{A1B2C3D4-E5F6-4789-A012-3456789ABCDE}']
    procedure Register(const AId: string; APred: TVfsUriPredicate;
      const ABackend: IVirtualFileSystem; APriority: Integer = 100);
    procedure RegisterScheme(const AScheme: string;
      const ABackend: IVirtualFileSystem; APriority: Integer = 100);
    /// <summary>Like RegisterScheme, tagged with APluginId so UnloadAll can
    /// drop the entry before FreeLibrary. Built-in schemes must not use this.
    /// Reserved schemes (IsReservedVfsScheme) are ignored. Without an override
    /// grant the priority is raised to at least cPluginMinPriority, so the
    /// plugin cannot take over a scheme a built-in backend already serves;
    /// with a grant it is lowered to at most cOverridePriority.</summary>
    procedure RegisterPluginScheme(const APluginId, AScheme: string;
      const ABackend: IVirtualFileSystem; APriority: Integer = 100);
    /// <summary>Declares that a file name extension (".7z", ".zip", ...)
    /// should navigate as an archive on Enter. APluginId '' marks a built-in,
    /// permanent entry; a non-empty id is dropped by UnregisterPlugin, so a
    /// plugin that fails to load (or is unloaded) stops claiming its
    /// extensions instead of leaving a stale hardcoded association.
    /// AScheme is the plugin scheme Enter navigates to for akPluginScheme
    /// ('' = "7z"). Plugin priorities follow the same grant rule as
    /// RegisterPluginScheme.</summary>
    procedure RegisterArchiveExtension(const APluginId, AExtension: string;
      AKind: TArchiveExtensionKind; APriority: Integer = 100;
      const AScheme: string = '');
    /// <summary>Allows APluginId to replace the built-in handler of each entry
    /// in AKeys, a scheme ("sftp") or a file name extension (".zip"). Reserved schemes
    /// cannot be granted. Dropped by UnregisterPlugin. Grant before the
    /// plugin registers, since the priority is decided at registration.</summary>
    procedure GrantOverrides(const APluginId: string; const AKeys: TArray<string>);
    function IsOverrideGranted(const APluginId, AKey: string): Boolean;
    /// <summary>One line per thing the plugin registered, for the plugin's information
    /// dialog (already in the user's language).</summary>
    function DescribePlugin(const APluginId: string): TArray<string>;
    procedure UnregisterPlugin(const APluginId: string);
    /// <summary>Puts equal priorities in the order of the plugin list again.</summary>
    procedure ApplyPluginOrder;
    function IsPluginOwned(const AURI: string): Boolean;
    /// <summary>Id of the plugin whose backend serves AURI; '' for a built-in
    /// backend or when none matches.</summary>
    function PluginIdOf(const AURI: string): string;
    function Resolve(const AURI: string): IVirtualFileSystem;
    function TryResolve(const AURI: string; out ABackend: IVirtualFileSystem): Boolean;
    /// <summary>True when AFileName's extension was registered via
    /// RegisterArchiveExtension (built-in or a currently-loaded plugin).</summary>
    function TryResolveArchiveKind(const AFileName: string;
      out AKind: TArchiveExtensionKind): Boolean;
    /// <summary>Like TryResolveArchiveKind, also returning the plugin scheme
    /// for akPluginScheme ('' for akZipChain).</summary>
    function TryResolveArchive(const AFileName: string;
      out AKind: TArchiveExtensionKind; out AScheme: string): Boolean;
  end;

  TVfsRegistry = class(TInterfacedObject, IVfsRegistry)
  private
    type
      TEntry = record
        Id: string;
        PluginId: string;
        Pred: TVfsUriPredicate;
        Backend: IVirtualFileSystem;
        Priority: Integer;
      end;
      TArchiveExtEntry = record
        PluginId: string;
        Extension: string;
        Kind: TArchiveExtensionKind;
        Scheme: string;
        Priority: Integer;
      end;
      TOverrideGrant = record
        PluginId: string;
        Key: string;
      end;
    var
      FEntries: TList<TEntry>;
      FArchiveExts: TList<TArchiveExtEntry>;
      FGrants: TList<TOverrideGrant>;
    procedure SortByPriority;
    procedure SortArchiveExtsByPriority;
    /// <summary>Priority a plugin entry gets after the grant rule of RegisterPluginScheme.</summary>
    function EffectivePluginPriority(const APluginId, AKey: string;
      ARequested: Integer): Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Register(const AId: string; APred: TVfsUriPredicate;
      const ABackend: IVirtualFileSystem; APriority: Integer = 100);
    procedure RegisterScheme(const AScheme: string;
      const ABackend: IVirtualFileSystem; APriority: Integer = 100);
    procedure RegisterPluginScheme(const APluginId, AScheme: string;
      const ABackend: IVirtualFileSystem; APriority: Integer = 100);
    procedure RegisterArchiveExtension(const APluginId, AExtension: string;
      AKind: TArchiveExtensionKind; APriority: Integer = 100;
      const AScheme: string = '');
    procedure GrantOverrides(const APluginId: string; const AKeys: TArray<string>);
    function IsOverrideGranted(const APluginId, AKey: string): Boolean;
    function DescribePlugin(const APluginId: string): TArray<string>;
    procedure UnregisterPlugin(const APluginId: string);
    procedure ApplyPluginOrder;
    function IsPluginOwned(const AURI: string): Boolean;
    function PluginIdOf(const AURI: string): string;
    function Resolve(const AURI: string): IVirtualFileSystem;
    function TryResolve(const AURI: string; out ABackend: IVirtualFileSystem): Boolean;
    function TryResolveArchiveKind(const AFileName: string;
      out AKind: TArchiveExtensionKind): Boolean;
    function TryResolveArchive(const AFileName: string;
      out AKind: TArchiveExtensionKind; out AScheme: string): Boolean;
  end;

  /// <summary>Composite IVirtualFileSystem rooted on a registry (Copy/Move rules included).</summary>
  TVfsRegistryRoot = class(TInterfacedObject, IVirtualFileSystem)
  private
    FRegistry: IVfsRegistry;
    FFile: IVirtualFileSystem;
    FZip: IVirtualFileSystem;
    function BackendFor(const AURI: string): IVirtualFileSystem;
    function BackendForSftp(const AFromURI, AToURI: string): IVirtualFileSystem;
    function ResolveTransfer(const AFromURI, AToURI: string; AIsMove: Boolean;
      out AReason: string): TVfsTransferRoute;
    /// <summary>Plugin source, local file:// dest: the host walks the tree and
    /// has the plugin write each file itself (CopyItem), falling back to
    /// ReadBytes for a plugin without file extraction.</summary>
    procedure CopyPluginExtract(const AFromURI, AToURI: string;
      ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
      AOnDone: TVfsBoolCallback; AOverwrite: Boolean);
    /// <summary>Copy through a local temporary copy: the source is copied to a
    /// temp folder, then from there to the destination. AMove deletes the
    /// source afterwards. For pairs no backend serves on its own (plugin to
    /// plugin, plugin to sftp).</summary>
    procedure CopyViaTemp(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite, APreserveTimestamps, AMove: Boolean);
    /// <summary>Runs ATransfer, a copy of AFromURI, and removes the source
    /// when it succeeds with nothing skipped. A local source loses only what
    /// was there before the copy and has not changed since.</summary>
    procedure DispatchCopy(ARoute: TVfsTransferRoute;
      const AReason, AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite, APreserveTimestamps: Boolean);
    // Looks the transfer over off the main thread, then runs it there.
    procedure CheckThenRun(const AFromURI, AToURI: string; AOwnPlace: Boolean;
      const ACancel: IJobCancelToken; const AOnDone: TVfsBoolCallback;
      const ARun: TProc);
    procedure DispatchMove(ARoute: TVfsTransferRoute;
      const AReason, AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite, APreserveTimestamps: Boolean);
    procedure TransferThenDeleteSource(const AFromURI, AToURI: string;
      ACancel: IJobCancelToken; const ATransfer: TProc<TVfsBoolCallback>;
      AOnDone: TVfsBoolCallback);
    /// <summary>Move as copy, then delete the source (plugin to or from a
    /// local folder).</summary>
    procedure MoveByCopy(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite, APreserveTimestamps: Boolean);
  public
    constructor Create(const ARegistry: IVfsRegistry;
      const AFileBackend, AZipBackend: IVirtualFileSystem);
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback);
    procedure DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
      ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
      AOnDone: TVfsBoolCallback);
    procedure CreateDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsBoolCallback);
    procedure CopyAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure MoveAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure ReadTextAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
    procedure ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
    procedure WriteTextAsync(const AURI, AText: string; AEncoding: TTextFileEncoding;
      ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
    procedure ExistsAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsExistsCallback);
    procedure GetFreeSpaceAsync(const ARootURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsFreeSpaceCallback);
  end;

/// <summary>Default in-process stack: find://, archive !/, file://.</summary>
function CreateDefaultVfs: IVirtualFileSystem;
function CreateDefaultVfsRegistry: IVfsRegistry;
function UriSchemeOf(const AURI: string): string;

/// <summary>Schemes only the host may serve: file, sys, recycle, find, ws.
/// A plugin cannot register or override them.</summary>
function IsReservedVfsScheme(const AScheme: string): Boolean;

/// <summary>Lower-case, trimmed override key. A key starting with "." is a
/// file name extension (".zip"), anything else is a scheme ("sftp").</summary>
function NormalizeOverrideKey(const AKey: string): string;

function ClassifyVfsTransfer(const AFromURI, AToURI: string; AIsMove: Boolean;
  APluginOwnedFrom, APluginOwnedTo, ASamePluginBackend: Boolean;
  out AReason: string): TVfsTransferRoute;

/// <summary>Process-wide default registry (lazily built by
/// CreateDefaultVfsRegistry/CreateDefaultVfs on first use). uPluginLoader.pas
/// registers plugin-supplied VFS backends into this instance, so they show
/// up for every FVfs obtained via CreateDefaultVfs across the app.</summary>
function GlobalVfsRegistry: IVfsRegistry;

/// <summary>Optional hooks so a missing scheme or archive extension can load
/// its plugin before resolve fails. uPluginHost registers these; the registry
/// does not depend on the loader (that unit already uses this one).</summary>
type
  TVfsLazyLoadFunc = function(const AKey: string): Boolean;

procedure SetVfsLazyLoad(AEnsureScheme, AEnsureArchiveExt: TVfsLazyLoadFunc);

/// <summary>Makes Quick View read files of AScheme on a cursor move like local
/// ones (a plugin scheme whose reads are local and cheap).</summary>
procedure RegisterQuickViewScheme(const AScheme: string);
function IsQuickViewScheme(const AUri: string): Boolean;

implementation

uses
  uStrings,
  System.IOUtils, System.SyncObjs, System.Math, System.StrUtils,
  uFileVfs, uZipVfs, uFindVfs, uSysFoldersVfs, uRecycleBinVfs, uWorkspaceVfs,
  uSftpVfs, uCopiedSource, uPlatformPaths, uSharedPlace, uVfsUtils, uPlatformFileOps, uPluginOrder;

var
  GEnsureScheme: TVfsLazyLoadFunc;
  GEnsureArchiveExt: TVfsLazyLoadFunc;

procedure SetVfsLazyLoad(AEnsureScheme, AEnsureArchiveExt: TVfsLazyLoadFunc);
begin
  GEnsureScheme := AEnsureScheme;
  GEnsureArchiveExt := AEnsureArchiveExt;
end;

function UriSchemeOf(const AURI: string): string;
var
  S: string;
  P: Integer;
begin
  S := Trim(AURI);
  P := Pos('://', S);
  if P > 1 then
    Result := LowerCase(Copy(S, 1, P - 1))
  else
    Result := '';
end;

function IsReservedVfsScheme(const AScheme: string): Boolean;
var
  S: string;
begin
  S := LowerCase(Trim(AScheme));
  Result := (S = 'file') or (S = 'sys') or (S = 'recycle') or (S = 'find') or
    (S = 'ws');
end;

function NormalizeOverrideKey(const AKey: string): string;
begin
  Result := LowerCase(Trim(AKey));
end;

type
  /// <summary>Unknown named scheme (tmp:// without its plugin, etc.), so it
  /// does not fall through to the file VFS and its "Invalid path".</summary>
  TMissingSchemeVfs = class(TInterfacedObject, IVirtualFileSystem)
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback);
    procedure DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
      ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
      AOnDone: TVfsBoolCallback);
    procedure CreateDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsBoolCallback);
    procedure CopyAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure MoveAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure ReadTextAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
    procedure ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
    procedure WriteTextAsync(const AURI, AText: string; AEncoding: TTextFileEncoding;
      ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
    procedure ExistsAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsExistsCallback);
    procedure GetFreeSpaceAsync(const ARootURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsFreeSpaceCallback);
  end;

var
  GMissingSchemeVfs: IVirtualFileSystem;

function MissingSchemeError(const AURI: string): TVfsError;
begin
  Result := TVfsError.Make(vecNotFound, 'No VFS backend for this URI', AURI);
end;

procedure QueueVfsBool(AOnDone: TVfsBoolCallback; AOk: Boolean; const AError: TVfsError);
var
  Ok: Boolean;
  Err: TVfsError;
  Done: TVfsBoolCallback;
begin
  if not Assigned(AOnDone) then
    Exit;
  Ok := AOk;
  Err := AError;
  Done := AOnDone;
  TThread.Queue(nil,
    procedure
    begin
      Done(Ok, Err);
    end);
end;

procedure QueueVfsNotSupported(AOnDone: TVfsBoolCallback;
  const AFromURI, AReason: string);
begin
  QueueVfsBool(AOnDone, False, TVfsError.Make(vecNotSupported, AReason, AFromURI));
end;

procedure TMissingSchemeVfs.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
var
  URI: string;
  OnDone: TVfsListCallback;
begin
  URI := AURI;
  OnDone := AOnDone;
  if Assigned(OnDone) then
    TThread.Queue(nil,
      procedure
      begin
        OnDone(nil, MissingSchemeError(URI));
      end);
end;

procedure TMissingSchemeVfs.DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback);
begin
  QueueVfsBool(AOnDone, False, MissingSchemeError(AURI));
end;

procedure TMissingSchemeVfs.CreateDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
begin
  QueueVfsBool(AOnDone, False, MissingSchemeError(AURI));
end;

procedure TMissingSchemeVfs.CopyAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps: Boolean);
begin
  QueueVfsBool(AOnDone, False, MissingSchemeError(AFromURI));
end;

procedure TMissingSchemeVfs.MoveAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps: Boolean);
begin
  QueueVfsBool(AOnDone, False, MissingSchemeError(AFromURI));
end;

procedure TMissingSchemeVfs.ReadTextAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
var
  URI: string;
  OnDone: TVfsTextCallback;
begin
  URI := AURI;
  OnDone := AOnDone;
  if Assigned(OnDone) then
    TThread.Queue(nil,
      procedure
      begin
        OnDone('', tfeUtf8, MissingSchemeError(URI));
      end);
end;

procedure TMissingSchemeVfs.ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
var
  URI: string;
  OnDone: TVfsBytesCallback;
begin
  URI := AURI;
  OnDone := AOnDone;
  if Assigned(OnDone) then
    TThread.Queue(nil,
      procedure
      begin
        OnDone(nil, MissingSchemeError(URI));
      end);
end;

procedure TMissingSchemeVfs.WriteTextAsync(const AURI, AText: string;
  AEncoding: TTextFileEncoding; ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
begin
  QueueVfsBool(AOnDone, False, MissingSchemeError(AURI));
end;

procedure TMissingSchemeVfs.ExistsAsync(const AURI: string; ACancel: IJobCancelToken;
  AOnDone: TVfsExistsCallback);
var
  URI: string;
  OnDone: TVfsExistsCallback;
begin
  URI := AURI;
  OnDone := AOnDone;
  if Assigned(OnDone) then
    TThread.Queue(nil,
      procedure
      begin
        OnDone(False, False, MissingSchemeError(URI));
      end);
end;

procedure TMissingSchemeVfs.GetFreeSpaceAsync(const ARootURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsFreeSpaceCallback);
var
  URI: string;
  OnDone: TVfsFreeSpaceCallback;
begin
  URI := ARootURI;
  OnDone := AOnDone;
  if Assigned(OnDone) then
    TThread.Queue(nil,
      procedure
      begin
        OnDone(-1, -1, MissingSchemeError(URI));
      end);
end;

function MissingSchemeBackend: IVirtualFileSystem;
begin
  if GMissingSchemeVfs = nil then
    GMissingSchemeVfs := TMissingSchemeVfs.Create;
  Result := GMissingSchemeVfs;
end;

function TransferInvolvesArchive(const AFromURI, AToURI: string): Boolean;
begin
  Result := HasArchiveChain(AFromURI) or HasArchiveChain(AToURI) or
    IsZipArchiveUri(AFromURI) or IsZipArchiveUri(AToURI);
end;

// A plain local file or folder: no scheme or file://, not inside an archive.
function IsPlainLocalUri(const AURI: string): Boolean;
var
  Scheme: string;
begin
  Scheme := UriSchemeOf(AURI);
  Result := ((Scheme = '') or (Scheme = 'file')) and not HasArchiveChain(AURI);
end;

// Copy and move where a plugin backend serves one side or both. A plugin
// writes and reads only local files itself (or items of its own scheme), so
// anything else goes through a local temporary copy; a move is the copy
// followed by deleting the source.
function ClassifyPluginTransfer(AIsMove, APluginOwnedFrom, APluginOwnedTo,
  ASamePlugin, AOtherSideLocal: Boolean; out AReason: string): TVfsTransferRoute;
begin
  AReason := '';
  if ASamePlugin then
    Exit(vtrPluginBackend);
  if APluginOwnedFrom and APluginOwnedTo then
    Exit(vtrViaTemp);
  if not AOtherSideLocal then
    Exit(vtrViaTemp);
  if AIsMove then
    Exit(vtrCopyThenDelete);
  if APluginOwnedTo then
    Exit(vtrPluginDest);
  Result := vtrPluginExtract;
end;

function ClassifySftpTransfer(const AFromURI, AToURI: string;
  out AReason: string): TVfsTransferRoute;
begin
  if TransferInvolvesArchive(AFromURI, AToURI) then
  begin
    AReason := 'Cannot copy/move between archive and SFTP';
    Exit(vtrNotSupported);
  end;
  AReason := '';
  Result := vtrSftp;
end;

function EitherIsZip(const AFromURI, AToURI: string): Boolean;
begin
  Result := IsZipArchiveUri(AFromURI) or IsZipArchiveUri(AToURI);
end;

function EitherHasArchiveChain(const AFromURI, AToURI: string): Boolean;
begin
  Result := HasArchiveChain(AFromURI) or HasArchiveChain(AToURI);
end;

// True when the other side opens the files of a local source by name: the
// system cuts a final dot or space from it, which reads the neighbour. The 7z
// plugin handles such names.
function SendsByName(const AFromURI, AToURI: string): Boolean;
begin
  Result := not PlatformPosixPaths and IsPlainLocalUri(AFromURI) and
    not IsPlainLocalUri(AToURI) and not StartsText('7z://', AToURI);
end;

// The first such name at APath or below it; '' when there is none. A folder
// that cannot be listed is left for the transfer to report.
function FindBlankEndedName(const APath: string;
  const ACancel: IJobCancelToken): string;
var
  Items: TArray<TSearchRec>;
  SR: TSearchRec;
  Err: TVfsError;
begin
  Result := '';
  if PathHasBlankEndedName(APath) then
    Exit(APath);
  if JobCancelRequested(ACancel) or PlatformIsLinkNode(APath) or
     not LocalPathIsDirectory(APath) then
    Exit;
  Err := TVfsError.Ok;
  if TryListFolder(APath, Items, Err) then
    for SR in Items do
    begin
      Result := FindBlankEndedName(SafeCombinePath(APath, SR.Name), ACancel);
      if Result <> '' then
        Exit;
    end;
end;

function RejectTransfer(out AReason: string; const AMessage: string): TVfsTransferRoute;
begin
  AReason := AMessage;
  Result := vtrNotSupported;
end;

function ClassifyLocalTransfer(const AFromURI, AToURI: string; AIsMove: Boolean;
  out AReason: string): TVfsTransferRoute;
begin
  AReason := '';
  if AIsMove then
  begin
    if EitherIsZip(AFromURI, AToURI) then
      Exit(RejectTransfer(AReason, 'Cannot move involving archive/find'));
    if EitherHasArchiveChain(AFromURI, AToURI) then
      Exit(RejectTransfer(AReason, 'Cannot move involving archive'));
    Exit(vtrFile);
  end;
  if EitherIsZip(AFromURI, AToURI) then
    Exit(vtrZip);
  if EitherHasArchiveChain(AFromURI, AToURI) then
    Exit(RejectTransfer(AReason, 'Archive scheme has no core backend'));
  Result := vtrFile;
end;

function ClassifyVfsTransfer(const AFromURI, AToURI: string; AIsMove: Boolean;
  APluginOwnedFrom, APluginOwnedTo, ASamePluginBackend: Boolean;
  out AReason: string): TVfsTransferRoute;
begin
  AReason := '';
  if IsFindUri(AFromURI) or IsFindUri(AToURI) then
  begin
    Result := vtrNotSupported;
    AReason := 'Cannot copy/move find:// session';
    Exit;
  end;
  // The temporary panel keeps references, not content: a move would delete the
  // only copy, and a copy staged for it would be gone once added.
  if IsTmpPanelUri(AToURI) and not IsTmpPanelUri(AFromURI) and
     (AIsMove or not IsPlainLocalUri(AFromURI)) then
  begin
    AReason := 'Only copying files on disk adds them to the temporary panel';
    Exit(vtrNotSupported);
  end;
  if IsWorkspaceUri(AToURI) then
  begin
    if AIsMove then
    begin
      Result := vtrNotSupported;
      AReason := 'Cannot move onto workspace';
      Exit;
    end;
    Result := vtrPluginDest;
    Exit;
  end;
  // A plugin opens the file by a name the system cuts the final dot or space
  // from, and would send the neighbour. The 7z plugin handles such names.
  if APluginOwnedTo and not PlatformPosixPaths and IsPlainLocalUri(AFromURI) and
     not StartsText('7z://', AToURI) and
     PathHasBlankEndedName(FileUriToPath(AFromURI)) then
  begin
    AReason := 'A name ending in a dot or space cannot be sent here';
    Exit(vtrNotSupported);
  end;
  if APluginOwnedFrom or APluginOwnedTo then
    Exit(ClassifyPluginTransfer(AIsMove, APluginOwnedFrom, APluginOwnedTo,
      ASamePluginBackend,
      (APluginOwnedTo and IsPlainLocalUri(AFromURI)) or
      (APluginOwnedFrom and IsPlainLocalUri(AToURI)), AReason));
  if IsSftpUri(AFromURI) or IsSftpUri(AToURI) then
    Exit(ClassifySftpTransfer(AFromURI, AToURI, AReason));
  Result := ClassifyLocalTransfer(AFromURI, AToURI, AIsMove, AReason);
end;

constructor TVfsRegistry.Create;
begin
  inherited Create;
  FEntries := TList<TEntry>.Create;
  FArchiveExts := TList<TArchiveExtEntry>.Create;
  FGrants := TList<TOverrideGrant>.Create;
end;

destructor TVfsRegistry.Destroy;
begin
  FreeAndNil(FEntries);
  FreeAndNil(FArchiveExts);
  FreeAndNil(FGrants);
  inherited Destroy;
end;

procedure TVfsRegistry.GrantOverrides(const APluginId: string;
  const AKeys: TArray<string>);
var
  Key: string;
  G: TOverrideGrant;
begin
  G.PluginId := Trim(APluginId);
  if G.PluginId = '' then
    Exit;
  for Key in AKeys do
  begin
    G.Key := NormalizeOverrideKey(Key);
    if (G.Key = '') or IsReservedVfsScheme(G.Key) or
       IsOverrideGranted(G.PluginId, G.Key) then
      Continue;
    FGrants.Add(G);
  end;
end;

function TVfsRegistry.IsOverrideGranted(const APluginId, AKey: string): Boolean;
var
  I: Integer;
  Key: string;
begin
  Key := NormalizeOverrideKey(AKey);
  for I := 0 to FGrants.Count - 1 do
    if SameText(FGrants[I].PluginId, Trim(APluginId)) and (FGrants[I].Key = Key) then
      Exit(True);
  Result := False;
end;

function TVfsRegistry.EffectivePluginPriority(const APluginId, AKey: string;
  ARequested: Integer): Integer;
begin
  if IsOverrideGranted(APluginId, AKey) then
    Result := Min(ARequested, cOverridePriority)
  else
    Result := Max(ARequested, cPluginMinPriority);
end;

procedure TVfsRegistry.SortByPriority;
var
  I, J: Integer;
  Tmp: TEntry;
begin
  // Lower Priority number = earlier match, then the plugin list (stable
  // insertion sort).
  for I := 1 to FEntries.Count - 1 do
  begin
    Tmp := FEntries[I];
    J := I - 1;
    while (J >= 0) and PluginAskedAfter(FEntries[J].Priority, FEntries[J].PluginId,
      Tmp.Priority, Tmp.PluginId) do
    begin
      FEntries[J + 1] := FEntries[J];
      Dec(J);
    end;
    FEntries[J + 1] := Tmp;
  end;
end;

procedure TVfsRegistry.SortArchiveExtsByPriority;
var
  I, J: Integer;
  Tmp: TArchiveExtEntry;
begin
  // Lower Priority number = earlier match (stable insertion sort) -
  // mirrors SortByPriority above.
  for I := 1 to FArchiveExts.Count - 1 do
  begin
    Tmp := FArchiveExts[I];
    J := I - 1;
    while (J >= 0) and PluginAskedAfter(FArchiveExts[J].Priority, FArchiveExts[J].PluginId,
      Tmp.Priority, Tmp.PluginId) do
    begin
      FArchiveExts[J + 1] := FArchiveExts[J];
      Dec(J);
    end;
    FArchiveExts[J + 1] := Tmp;
  end;
end;

procedure TVfsRegistry.ApplyPluginOrder;
begin
  SortByPriority;
  SortArchiveExtsByPriority;
end;

procedure TVfsRegistry.Register(const AId: string; APred: TVfsUriPredicate;
  const ABackend: IVirtualFileSystem; APriority: Integer);
var
  E: TEntry;
begin
  if not Assigned(APred) or not Assigned(ABackend) then
    Exit;
  E.Id := AId;
  E.PluginId := '';
  E.Pred := APred;
  E.Backend := ABackend;
  E.Priority := APriority;
  FEntries.Add(E);
  SortByPriority;
end;

procedure TVfsRegistry.RegisterScheme(const AScheme: string;
  const ABackend: IVirtualFileSystem; APriority: Integer);
var
  Scheme: string;
begin
  Scheme := LowerCase(Trim(AScheme));
  if Scheme = '' then
    Exit;
  Register('scheme:' + Scheme,
    function(const AURI: string): Boolean
    begin
      Result := UriSchemeOf(AURI) = Scheme;
    end,
    ABackend, APriority);
end;

procedure TVfsRegistry.RegisterPluginScheme(const APluginId, AScheme: string;
  const ABackend: IVirtualFileSystem; APriority: Integer);
var
  Scheme, PluginId: string;
  E: TEntry;
begin
  PluginId := Trim(APluginId);
  Scheme := LowerCase(Trim(AScheme));
  if (PluginId = '') or (Scheme = '') or not Assigned(ABackend) or
     IsReservedVfsScheme(Scheme) then
    Exit;
  E.Id := 'plugin:' + PluginId + ':scheme:' + Scheme;
  E.PluginId := PluginId;
  E.Pred :=
    function(const AURI: string): Boolean
    begin
      Result := UriSchemeOf(AURI) = Scheme;
    end;
  E.Backend := ABackend;
  E.Priority := EffectivePluginPriority(PluginId, Scheme, APriority);
  FEntries.Add(E);
  SortByPriority;
end;

procedure TVfsRegistry.RegisterArchiveExtension(const APluginId, AExtension: string;
  AKind: TArchiveExtensionKind; APriority: Integer; const AScheme: string);
var
  Ext: string;
  E: TArchiveExtEntry;
begin
  Ext := LowerCase(Trim(AExtension));
  if (Ext <> '') and (Ext[1] <> '.') then
    Ext := '.' + Ext;
  if Ext = '' then
    Exit;
  E.PluginId := Trim(APluginId);
  E.Extension := Ext;
  E.Kind := AKind;
  E.Scheme := LowerCase(Trim(AScheme));
  if (E.Kind = akPluginScheme) and (E.Scheme = '') then
    E.Scheme := '7z';
  if E.PluginId <> '' then
    E.Priority := EffectivePluginPriority(E.PluginId, Ext, APriority)
  else
    E.Priority := APriority;
  FArchiveExts.Add(E);
  SortArchiveExtsByPriority;
end;

function TVfsRegistry.TryResolveArchive(const AFileName: string;
  out AKind: TArchiveExtensionKind; out AScheme: string): Boolean;

  function Match: Boolean;
  var
    Ext: string;
    I: Integer;
  begin
    AKind := akZipChain;
    AScheme := '';
    Ext := LowerCase(SafeExtension(AFileName));
    if Ext = '' then
      Exit(False);
    for I := 0 to FArchiveExts.Count - 1 do
      if FArchiveExts[I].Extension = Ext then
      begin
        AKind := FArchiveExts[I].Kind;
        AScheme := FArchiveExts[I].Scheme;
        Exit(True);
      end;
    Result := False;
  end;

begin
  if Match then
    Exit(True);
  // Extension is known from plugin.json before the DLL is loaded. Enter on
  // a .7z (etc.) loads that plugin, which then registers the extension.
  if Assigned(GEnsureArchiveExt) and GEnsureArchiveExt(AFileName) and Match then
    Exit(True);
  Result := False;
end;

function TVfsRegistry.TryResolveArchiveKind(const AFileName: string;
  out AKind: TArchiveExtensionKind): Boolean;
var
  Scheme: string;
begin
  Result := TryResolveArchive(AFileName, AKind, Scheme);
end;

function TVfsRegistry.DescribePlugin(const APluginId: string): TArray<string>;
var
  E: TEntry;
  A: TArchiveExtEntry;
  G: TOverrideGrant;
  Lines: TList<string>;
  Exts, Replaced: string;
begin
  Lines := TList<string>.Create;
  try
    for E in FEntries do
      if SameText(E.PluginId, APluginId) and E.Id.Contains(':scheme:') then
        Lines.Add(T('ui.plugininfo.scheme', 'Provides folders of the kind %s://',
          [Copy(E.Id, Pos(':scheme:', E.Id) + 8, MaxInt)]));
    Exts := '';
    for A in FArchiveExts do
      if SameText(A.PluginId, APluginId) then
      begin
        if Exts <> '' then
          Exts := Exts + ' ';
        Exts := Exts + A.Extension;
      end;
    if Exts <> '' then
      Lines.Add(T('ui.plugininfo.archives', 'Opens as archives: %s', [Exts]));
    Replaced := '';
    for G in FGrants do
      if SameText(G.PluginId, APluginId) then
      begin
        if Replaced <> '' then
          Replaced := Replaced + ' ';
        Replaced := Replaced + G.Key;
      end;
    if Replaced <> '' then
      Lines.Add(T('ui.plugininfo.replaces', 'Replaces built-in handling of: %s', [Replaced]));
    Result := Lines.ToArray;
  finally
    Lines.Free;
  end;
end;

procedure TVfsRegistry.UnregisterPlugin(const APluginId: string);
var
  I: Integer;
begin
  if Trim(APluginId) = '' then
    Exit;
  for I := FEntries.Count - 1 downto 0 do
    if SameText(FEntries[I].PluginId, APluginId) then
      FEntries.Delete(I);
  for I := FArchiveExts.Count - 1 downto 0 do
    if SameText(FArchiveExts[I].PluginId, APluginId) then
      FArchiveExts.Delete(I);
  for I := FGrants.Count - 1 downto 0 do
    if SameText(FGrants[I].PluginId, Trim(APluginId)) then
      FGrants.Delete(I);
end;

function TVfsRegistry.IsPluginOwned(const AURI: string): Boolean;
begin
  Result := PluginIdOf(AURI) <> '';
end;

function TVfsRegistry.PluginIdOf(const AURI: string): string;
var
  I: Integer;
  E: TEntry;
begin
  for I := 0 to FEntries.Count - 1 do
  begin
    E := FEntries[I];
    if E.Pred(AURI) then
      Exit(E.PluginId);
  end;
  Result := '';
end;

function TVfsRegistry.TryResolve(const AURI: string;
  out ABackend: IVirtualFileSystem): Boolean;

  function Match: Boolean;
  var
    I: Integer;
    E: TEntry;
  begin
    ABackend := nil;
    for I := 0 to FEntries.Count - 1 do
    begin
      E := FEntries[I];
      if E.Pred(AURI) then
      begin
        ABackend := E.Backend;
        Exit(True);
      end;
    end;
    Result := False;
  end;

var
  Scheme: string;
begin
  if Match then
    Exit(True);
  Scheme := UriSchemeOf(AURI);
  if (Scheme <> '') and Assigned(GEnsureScheme) and GEnsureScheme(Scheme) and Match then
    Exit(True);
  Result := False;
end;

function TVfsRegistry.Resolve(const AURI: string): IVirtualFileSystem;
begin
  if not TryResolve(AURI, Result) then
    raise EArgumentException.CreateFmt('No VFS backend for URI: %s', [AURI]);
end;

constructor TVfsRegistryRoot.Create(const ARegistry: IVfsRegistry;
  const AFileBackend, AZipBackend: IVirtualFileSystem);
begin
  inherited Create;
  FRegistry := ARegistry;
  FFile := AFileBackend;
  FZip := AZipBackend;
end;

function TVfsRegistryRoot.BackendFor(const AURI: string): IVirtualFileSystem;
var
  Scheme: string;
begin
  if FRegistry.TryResolve(AURI, Result) then
    Exit;
  Scheme := UriSchemeOf(AURI);
  if (Scheme <> '') and (Scheme <> 'file') then
    Result := MissingSchemeBackend
  else
    Result := FFile;
end;

function TVfsRegistryRoot.BackendForSftp(const AFromURI, AToURI: string): IVirtualFileSystem;
begin
  if IsSftpUri(AFromURI) then
    Result := BackendFor(AFromURI)
  else
    Result := BackendFor(AToURI);
end;

function TVfsRegistryRoot.ResolveTransfer(const AFromURI, AToURI: string;
  AIsMove: Boolean; out AReason: string): TVfsTransferRoute;
var
  FromPlug, ToPlug, SamePlug: Boolean;
begin
  FromPlug := FRegistry.IsPluginOwned(AFromURI);
  ToPlug := FRegistry.IsPluginOwned(AToURI);
  // One plugin serves both sides (its schemes may have separate backends):
  // it copies and moves between them itself.
  SamePlug := FromPlug and ToPlug and
    SameText(FRegistry.PluginIdOf(AFromURI), FRegistry.PluginIdOf(AToURI));
  Result := ClassifyVfsTransfer(AFromURI, AToURI, AIsMove, FromPlug, ToPlug,
    SamePlug, AReason);
end;

procedure TVfsRegistryRoot.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
begin
  BackendFor(AURI).ListDirectoryAsync(AURI, ACancel, AOnDone);
end;

procedure TVfsRegistryRoot.DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback);
begin
  BackendFor(AURI).DeleteAsync(AURI, AMode, ACancel, AOnProgress, AOnDone);
end;

procedure TVfsRegistryRoot.CreateDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
begin
  BackendFor(AURI).CreateDirectoryAsync(AURI, ACancel, AOnDone);
end;

type
  TPluginExtractOp = class
  private
    FBackend: IVirtualFileSystem;
    FFromURI, FToURI: string;
    FCancel: IJobCancelToken;
    FOverwrite: Boolean;
    FOnProgress: TVfsProgressCallback;
    FErr: TVfsError;
    function WaitExists(const AURI: string; out AExists, AIsDir: Boolean): Boolean;
    function WaitList(const AURI: string; out AItems: TArray<TVfsEntry>): Boolean;
    function WaitBytes(const AURI: string; out AData: TBytes): Boolean;
    function WaitCopyFile(const ASrcURI, ADestPath: string): Boolean;
    function NamesFitThisDisk(const AItems: TArray<TVfsEntry>;
      const AFolderURI: string): Boolean;
    function ExtractNode(const ASrcURI, ADestPath: string): Boolean;
  public
    constructor Create(const ABackend: IVirtualFileSystem;
      const AFromURI, AToURI: string; ACancel: IJobCancelToken; AOverwrite: Boolean;
      const AOnProgress: TVfsProgressCallback);
    function Run: TVfsError;
  end;

constructor TPluginExtractOp.Create(const ABackend: IVirtualFileSystem;
  const AFromURI, AToURI: string; ACancel: IJobCancelToken; AOverwrite: Boolean;
  const AOnProgress: TVfsProgressCallback);
begin
  inherited Create;
  FOnProgress := AOnProgress;
  FBackend := ABackend;
  FFromURI := AFromURI;
  FToURI := AToURI;
  FCancel := ACancel;
  FOverwrite := AOverwrite;
  FErr := TVfsError.Ok;
  FErr.URI := AFromURI;
end;

function TPluginExtractOp.WaitExists(const AURI: string;
  out AExists, AIsDir: Boolean): Boolean;
const
  cWaitMs = 30000;
var
  Ev: TEvent;
  Ok, IsDir: Boolean;
  WaitErr: TVfsError;
begin
  Result := False;
  AExists := False;
  AIsDir := False;
  Ev := TEvent.Create(nil, True, False, '');
  try
    FBackend.ExistsAsync(AURI, FCancel,
      procedure(const AEx, ADir: Boolean; const AErr: TVfsError)
      begin
        Ok := AEx;
        IsDir := ADir;
        WaitErr := AErr;
        Ev.SetEvent;
      end);
    if Ev.WaitFor(cWaitMs) <> wrSignaled then
    begin
      FErr := TVfsError.Make(vecIOError, 'Exists timed out', AURI);
      Exit;
    end;
    FErr := WaitErr;
    if FErr.Code <> vecOk then
      Exit;
    AExists := Ok;
    AIsDir := IsDir;
    Result := True;
  finally
    Ev.Free;
  end;
end;

function TPluginExtractOp.WaitList(const AURI: string;
  out AItems: TArray<TVfsEntry>): Boolean;
const
  cWaitMs = 30000;
var
  Ev: TEvent;
  Items: TArray<TVfsEntry>;
  WaitErr: TVfsError;
begin
  Result := False;
  SetLength(AItems, 0);
  Ev := TEvent.Create(nil, True, False, '');
  try
    FBackend.ListDirectoryAsync(AURI, FCancel,
      procedure(const AList: TArray<TVfsEntry>; const AErr: TVfsError)
      begin
        Items := AList;
        WaitErr := AErr;
        Ev.SetEvent;
      end);
    if Ev.WaitFor(cWaitMs) <> wrSignaled then
    begin
      FErr := TVfsError.Make(vecIOError, 'List timed out', AURI);
      Exit;
    end;
    FErr := WaitErr;
    if FErr.Code <> vecOk then
      Exit;
    AItems := Items;
    Result := True;
  finally
    Ev.Free;
  end;
end;

function TPluginExtractOp.WaitBytes(const AURI: string; out AData: TBytes): Boolean;
const
  cWaitMs = 30000;
var
  Ev: TEvent;
  Data: TBytes;
  WaitErr: TVfsError;
begin
  Result := False;
  SetLength(AData, 0);
  Ev := TEvent.Create(nil, True, False, '');
  try
    FBackend.ReadBytesAsync(AURI, 0, FCancel,
      procedure(const ARead: TBytes; const AErr: TVfsError)
      begin
        Data := ARead;
        WaitErr := AErr;
        Ev.SetEvent;
      end);
    if Ev.WaitFor(cWaitMs) <> wrSignaled then
    begin
      FErr := TVfsError.Make(vecIOError, 'Read timed out', AURI);
      Exit;
    end;
    FErr := WaitErr;
    if FErr.Code <> vecOk then
      Exit;
    AData := Data;
    Result := True;
  finally
    Ev.Free;
  end;
end;

function TPluginExtractOp.WaitCopyFile(const ASrcURI, ADestPath: string): Boolean;
var
  Ev: TEvent;
  Ok: Boolean;
  WaitErr: TVfsError;
begin
  Result := False;
  Ev := TEvent.Create(nil, True, False, '');
  try
    FBackend.CopyAsync(ASrcURI, PathToFileUri(ADestPath), FCancel, FOnProgress,
      procedure(const ASuccess: Boolean; const AError: TVfsError)
      begin
        Ok := ASuccess;
        WaitErr := AError;
        Ev.SetEvent;
      end, FOverwrite, False);
    // A large unpack takes as long as it takes; only cancel ends the wait.
    while Ev.WaitFor(200) <> wrSignaled do
      if JobCancelRequested(FCancel) then
      begin
        FErr := TVfsError.Make(vecCancelled, 'Cancelled', ASrcURI);
        Exit;
      end;
    Result := Ok;
    FErr := WaitErr;
  finally
    Ev.Free;
  end;
end;

// Checked before any item is written: a name the disk changes, or two it holds
// as one, would replace another file, and a separator would leave the folder.
function TPluginExtractOp.NamesFitThisDisk(const AItems: TArray<TVfsEntry>;
  const AFolderURI: string): Boolean;
var
  Problem: string;
begin
  Problem := LocalNamesProblem(AItems);
  Result := Problem = '';
  if not Result then
    FErr := TVfsError.Make(vecIOError, Problem, AFolderURI);
end;

function TPluginExtractOp.ExtractNode(const ASrcURI, ADestPath: string): Boolean;
var
  Exists, IsDir: Boolean;
  Items: TArray<TVfsEntry>;
  Data: TBytes;
  I: Integer;
  Name, ChildUri, ChildDest, ParentDir: string;
begin
  Result := False;
  if JobCancelRequested(FCancel) then
  begin
    FErr := TVfsError.Make(vecCancelled, 'Cancelled', ASrcURI);
    Exit;
  end;
  if not WaitExists(ASrcURI, Exists, IsDir) then
    Exit;
  if not Exists then
  begin
    FErr := TVfsError.Make(vecNotFound, 'Source not found', ASrcURI);
    Exit;
  end;
  if IsDir then
  begin
    // An archive folder unpacks in one pass: per-file unpacking re-reads a
    // solid archive from its start for every file.
    if StartsText('7z://', ASrcURI) then
    begin
      if WaitCopyFile(ASrcURI, ADestPath) then
        Exit(True);
      if FErr.Code in [vecOk, vecNotSupported] then
        FErr := TVfsError.Ok
      else
        Exit;
    end;
    try
      TDirectory.CreateDirectory(ADestPath);
    except
      on E: Exception do
      begin
        FErr := TVfsError.Make(vecIOError, E.Message, ASrcURI);
        Exit;
      end;
    end;
    if not WaitList(ASrcURI, Items) then
      Exit;
    if not NamesFitThisDisk(Items, ASrcURI) then
      Exit;
    for I := 0 to High(Items) do
    begin
      Name := Items[I].Name;
      if (Name = '') or (Name = '.') or (Name = '..') then
        Continue;
      ChildUri := JoinVfsUri(ASrcURI, Name);
      ChildDest := TPath.Combine(ADestPath, Name);
      if not ExtractNode(ChildUri, ChildDest) then
        Exit;
    end;
    Result := True;
    Exit;
  end;
  if (not FOverwrite) and TFile.Exists(ADestPath) then
  begin
    FErr := TVfsError.Make(vecAlreadyExists, 'Already exists', FToURI);
    Exit;
  end;
  // Let the plugin write the file itself first: its buffer caps what
  // ReadBytes can return. A plugin without file extraction falls back to bytes.
  if WaitCopyFile(ASrcURI, ADestPath) then
    Exit(True);
  if FErr.Code in [vecOk, vecNotSupported] then
    FErr := TVfsError.Ok
  else
    Exit;
  if not WaitBytes(ASrcURI, Data) then
    Exit;
  try
    ParentDir := ExtractFilePath(ADestPath);
    if ParentDir <> '' then
      TDirectory.CreateDirectory(ParentDir);
    RewriteFileSafely(ADestPath, Data);
  except
    on E: Exception do
    begin
      FErr := TVfsError.Make(vecIOError, E.Message, FToURI);
      Exit;
    end;
  end;
  Result := True;
end;

function TPluginExtractOp.Run: TVfsError;
var
  DestPath: string;
begin
  DestPath := FileUriToPath(FToURI);
  if not Assigned(FBackend) then
    FErr := TVfsError.Make(vecNotSupported, 'No plugin backend', FFromURI)
  else if HasArchiveChain(FToURI) or (DestPath = '') then
    FErr := TVfsError.Make(vecNotSupported,
      'Plugin extract destination must be a local file', FToURI)
  // The 7z plugin writes any name itself.
  else if not StartsText('7z://', FFromURI) and
     (LocalTargetProblem(DestPath) <> '') then
    FErr := TVfsError.Make(vecIOError, LocalTargetProblem(DestPath), FToURI)
  else
    ExtractNode(FFromURI, DestPath);
  Result := FErr;
end;

procedure TVfsRegistryRoot.CopyPluginExtract(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite: Boolean);
var
  FromURI, ToURI: string;
  Cancel: IJobCancelToken;
  OnDone: TVfsBoolCallback;
  Overwrite: Boolean;
  OnProgress: TVfsProgressCallback;
  Backend: IVirtualFileSystem;
begin
  FromURI := AFromURI;
  ToURI := AToURI;
  Cancel := ACancel;
  OnDone := AOnDone;
  OnProgress := AOnProgress;
  Overwrite := AOverwrite;
  Backend := BackendFor(FromURI);
  TThread.CreateAnonymousThread(
    procedure
    var
      Op: TPluginExtractOp;
      Err: TVfsError;
    begin
      Op := TPluginExtractOp.Create(Backend, FromURI, ToURI, Cancel, Overwrite, OnProgress);
      try
        Err := Op.Run;
      finally
        Op.Free;
      end;
      QueueVfsBool(OnDone, Err.Code = vecOk, Err);
    end).Start;
end;

// A name that is valid as one file name on every platform.
function TempItemName(const AURI: string): string;
var
  I: Integer;
begin
  Result := VfsUriTitle(AURI);
  for I := 1 to Length(Result) do
    if CharInSet(Result[I], ['\', '/', ':', '*', '?', '"', '<', '>', '|']) or
       (Result[I] < ' ') then
      Result[I] := '_';
  Result := Trim(Result);
  if (Result = '') or (Result = '.') or (Result = '..') then
    Result := 'item';
end;

// Progress of one of the two hops of CopyViaTemp, mapped to half of the whole.
function HalfProgress(const ASink: TVfsProgressCallback;
  AStage: Integer): TVfsProgressCallback;
begin
  if not Assigned(ASink) then
    Exit(nil);
  Result :=
    procedure(const ADone, ATotal: Int64; const ACurrentName: string;
      const AItemDone, AItemTotal: Int64; const AItemSrcPath, AItemDstPath: string)
    begin
      if ATotal > 0 then
        ASink(AStage * ATotal + ADone, 2 * ATotal, ACurrentName, AItemDone,
          AItemTotal, AItemSrcPath, AItemDstPath)
      else
        ASink(ADone, ATotal, ACurrentName, AItemDone, AItemTotal,
          AItemSrcPath, AItemDstPath);
    end;
end;

procedure TVfsRegistryRoot.CopyViaTemp(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps, AMove: Boolean);
var
  FromURI, ToURI, TempRoot, TempItem: string;
  Cancel: IJobCancelToken;
  OnProgress: TVfsProgressCallback;
  OnDone: TVfsBoolCallback;
  Overwrite, Preserve, Move: Boolean;
  Cleanup: TProc;
  Root: IVirtualFileSystem;
  Hops: TProc<TVfsBoolCallback>;
begin
  FromURI := AFromURI;
  ToURI := AToURI;
  Cancel := ACancel;
  OnProgress := AOnProgress;
  OnDone := AOnDone;
  Overwrite := AOverwrite;
  Preserve := APreserveTimestamps;
  Move := AMove;
  // The two hops of a move report skipped files on one token.
  if Move and (Cancel = nil) then
    Cancel := TJobCancelToken.Create;
  Root := Self;
  TempRoot := TPath.Combine(TPath.GetTempPath, 'mtn2-xfer-' + TGUID.NewGuid.ToString);
  TempItem := TPath.Combine(TempRoot, TempItemName(FromURI));
  try
    TDirectory.CreateDirectory(TempRoot);
  except
    on E: Exception do
    begin
      QueueVfsBool(OnDone, False, TVfsError.Make(vecIOError,
        'Cannot create a temporary folder: ' + E.Message, FromURI));
      Exit;
    end;
  end;
  Cleanup :=
    procedure
    begin
      TThread.CreateAnonymousThread(
        procedure
        begin
          try
            TDirectory.Delete(TempRoot, True);
          except
            // A leftover temp folder is harmless; the OS temp cleanup takes it.
          end;
        end).Start;
    end;
  Hops :=
    procedure(AOnCopied: TVfsBoolCallback)
    begin
      Root.CopyAsync(FromURI, PathToFileUri(TempItem), Cancel, HalfProgress(OnProgress, 0),
        procedure(const ASuccess: Boolean; const AError: TVfsError)
        begin
          if not ASuccess then
          begin
            Cleanup();
            if Assigned(AOnCopied) then
              AOnCopied(False, AError);
            Exit;
          end;
          Root.CopyAsync(PathToFileUri(TempItem), ToURI, Cancel, HalfProgress(OnProgress, 1),
            procedure(const ASuccess2: Boolean; const AError2: TVfsError)
            begin
              Cleanup();
              if Assigned(AOnCopied) then
                AOnCopied(ASuccess2, AError2);
            end, Overwrite, Preserve);
        end, True, Preserve);
    end;
  if Move then
    TransferThenDeleteSource(FromURI, ToURI, Cancel, Hops, OnDone)
  else
    Hops(OnDone);
end;

procedure TVfsRegistryRoot.TransferThenDeleteSource(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; const ATransfer: TProc<TVfsBoolCallback>;
  AOnDone: TVfsBoolCallback);
var
  FromURI, LocalPath: string;
  Cancel: IJobCancelToken;
  OnDone: TVfsBoolCallback;
  Transfer: TProc<TVfsBoolCallback>;
  Root: IVirtualFileSystem;
  Noted: ICopiedSource;
  SkippedBefore: Integer;
  Finish: TVfsBoolCallback;
begin
  FromURI := AFromURI;
  Cancel := ACancel;
  OnDone := AOnDone;
  Transfer := ATransfer;
  Root := Self;
  LocalPath := '';
  if IsPlainLocalUri(FromURI) then
    LocalPath := FileUriToPath(FromURI);
  Noted := nil;
  if LocalPath <> '' then
    Noted := TCopiedSource.Create(not StartsText('7z://', AToURI));
  SkippedBefore := JobSkippedCount(Cancel);
  JobRequireDurable(Cancel);
  Finish :=
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      // A skipped file exists only in the source.
      if not ASuccess or (JobSkippedCount(Cancel) <> SkippedBefore) then
      begin
        if Assigned(OnDone) then
          OnDone(ASuccess, AError);
      end
      else if Noted = nil then
        Root.DeleteAsync(FromURI, vdmPermanent, Cancel, nil, OnDone)
      else
        TThread.CreateAnonymousThread(
          procedure
          var
            Err: TVfsError;
          begin
            Err := TVfsError.Ok;
            try
              Noted.Remove(LocalPath, Err);
            except
              on E: Exception do
                Err := TVfsError.Make(vecIOError, E.Message, FromURI);
            end;
            QueueVfsBool(OnDone, Err.Code = vecOk, Err);
          end).Start;
    end;
  if Noted = nil then
  begin
    Transfer(Finish);
    Exit;
  end;
  // Noted off the calling thread: the walk of a large tree takes a while.
  TThread.CreateAnonymousThread(
    procedure
    begin
      try
        Noted.NoteTree(LocalPath);
      except
        // Whatever is left unnoted stays in the source.
      end;
      TThread.Queue(nil,
        procedure
        begin
          Transfer(Finish);
        end);
    end).Start;
end;

procedure TVfsRegistryRoot.MoveByCopy(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps: Boolean);
var
  FromURI, ToURI: string;
  Cancel: IJobCancelToken;
  OnProgress: TVfsProgressCallback;
  Overwrite, Preserve: Boolean;
begin
  FromURI := AFromURI;
  ToURI := AToURI;
  Cancel := ACancel;
  if Cancel = nil then
    Cancel := TJobCancelToken.Create;
  OnProgress := AOnProgress;
  Overwrite := AOverwrite;
  Preserve := APreserveTimestamps;
  TransferThenDeleteSource(FromURI, ToURI, Cancel,
    procedure(AOnCopied: TVfsBoolCallback)
    begin
      CopyAsync(FromURI, ToURI, Cancel, OnProgress, AOnCopied, Overwrite, Preserve);
    end, AOnDone);
end;

procedure TVfsRegistryRoot.CopyAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
  AOverwrite: Boolean; APreserveTimestamps: Boolean);
var
  Route: TVfsTransferRoute;
  Reason, FromURI, ToURI: string;
  Cancel: IJobCancelToken;
  OnProgress: TVfsProgressCallback;
  OnDone: TVfsBoolCallback;
  Overwrite, Preserve: Boolean;
begin
  Route := ResolveTransfer(AFromURI, AToURI, False, Reason);
  if (Route = vtrNotSupported) or not SendsByName(AFromURI, AToURI) then
  begin
    DispatchCopy(Route, Reason, AFromURI, AToURI, ACancel, AOnProgress, AOnDone,
      AOverwrite, APreserveTimestamps);
    Exit;
  end;
  FromURI := AFromURI;
  ToURI := AToURI;
  Cancel := ACancel;
  OnProgress := AOnProgress;
  OnDone := AOnDone;
  Overwrite := AOverwrite;
  Preserve := APreserveTimestamps;
  CheckThenRun(FromURI, ToURI, False, Cancel, OnDone,
    procedure
    begin
      DispatchCopy(Route, Reason, FromURI, ToURI, Cancel, OnProgress, OnDone,
        Overwrite, Preserve);
    end);
end;

procedure TVfsRegistryRoot.DispatchCopy(ARoute: TVfsTransferRoute;
  const AReason, AFromURI, AToURI: string; ACancel: IJobCancelToken;
  AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
  AOverwrite, APreserveTimestamps: Boolean);
begin
  case ARoute of
    vtrNotSupported:
      QueueVfsNotSupported(AOnDone, AFromURI, AReason);
    vtrZip:
      FZip.CopyAsync(AFromURI, AToURI, ACancel, AOnProgress, AOnDone,
        AOverwrite, APreserveTimestamps);
    vtrSftp:
      BackendForSftp(AFromURI, AToURI).CopyAsync(AFromURI, AToURI, ACancel,
        AOnProgress, AOnDone, AOverwrite, APreserveTimestamps);
    vtrFile:
      FFile.CopyAsync(AFromURI, AToURI, ACancel, AOnProgress, AOnDone,
        AOverwrite, APreserveTimestamps);
    vtrPluginBackend:
      BackendFor(AFromURI).CopyAsync(AFromURI, AToURI, ACancel, AOnProgress,
        AOnDone, AOverwrite, APreserveTimestamps);
    vtrPluginDest:
      BackendFor(AToURI).CopyAsync(AFromURI, AToURI, ACancel, AOnProgress,
        AOnDone, AOverwrite, APreserveTimestamps);
    vtrPluginExtract:
      CopyPluginExtract(AFromURI, AToURI, ACancel, AOnProgress, AOnDone,
        AOverwrite);
    vtrViaTemp:
      CopyViaTemp(AFromURI, AToURI, ACancel, AOnProgress, AOnDone,
        AOverwrite, APreserveTimestamps, False);
  else
    QueueVfsNotSupported(AOnDone, AFromURI, AReason);
  end;
end;

procedure TVfsRegistryRoot.CheckThenRun(const AFromURI, AToURI: string;
  AOwnPlace: Boolean; const ACancel: IJobCancelToken;
  const AOnDone: TVfsBoolCallback; const ARun: TProc);
var
  FromURI, ToURI: string;
  OwnPlace: Boolean;
  Cancel: IJobCancelToken;
  OnDone: TVfsBoolCallback;
  Run: TProc;
  Root: IVirtualFileSystem;
begin
  FromURI := AFromURI;
  ToURI := AToURI;
  OwnPlace := AOwnPlace;
  Cancel := ACancel;
  OnDone := AOnDone;
  Run := ARun;
  Root := Self;
  TThread.CreateAnonymousThread(
    procedure
    var
      Err: TVfsError;
      Found: string;
    begin
      Err := TVfsError.Ok;
      try
        if SendsByName(FromURI, ToURI) then
        begin
          Found := FindBlankEndedName(FileUriToPath(FromURI), Cancel);
          if Found <> '' then
            Err := TVfsError.Make(vecNotSupported,
              'A name ending in a dot or space cannot be sent here: ' + Found,
              FromURI);
        end;
        if (Err.Code = vecOk) and OwnPlace then
          CheckNotOwnPlace(Root, FromURI, ToURI, Cancel, Err);
      except
        on E: Exception do
          Err := TVfsError.Make(vecIOError, E.Message, FromURI);
      end;
      if Err.Code <> vecOk then
        QueueVfsBool(OnDone, False, Err)
      else
        TThread.Queue(nil,
          procedure
          begin
            // Root keeps this object alive until here.
            if Root <> nil then
              Run();
          end);
    end).Start;
end;

procedure TVfsRegistryRoot.MoveAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
  AOverwrite: Boolean; APreserveTimestamps: Boolean);
var
  Route: TVfsTransferRoute;
  Reason, FromURI, ToURI: string;
  Cancel: IJobCancelToken;
  OnProgress: TVfsProgressCallback;
  OnDone: TVfsBoolCallback;
  Overwrite, Preserve, OwnPlace: Boolean;
begin
  Route := ResolveTransfer(AFromURI, AToURI, True, Reason);
  OwnPlace := not (Route in [vtrNotSupported, vtrZip, vtrFile]) and
    MayShareItsPlace(AFromURI, AToURI);
  if not OwnPlace and
     ((Route = vtrNotSupported) or not SendsByName(AFromURI, AToURI)) then
  begin
    DispatchMove(Route, Reason, AFromURI, AToURI, ACancel, AOnProgress, AOnDone,
      AOverwrite, APreserveTimestamps);
    Exit;
  end;
  FromURI := AFromURI;
  ToURI := AToURI;
  Cancel := ACancel;
  OnProgress := AOnProgress;
  OnDone := AOnDone;
  Overwrite := AOverwrite;
  Preserve := APreserveTimestamps;
  CheckThenRun(FromURI, ToURI, OwnPlace, Cancel, OnDone,
    procedure
    begin
      DispatchMove(Route, Reason, FromURI, ToURI, Cancel, OnProgress, OnDone,
        Overwrite, Preserve);
    end);
end;

procedure TVfsRegistryRoot.DispatchMove(ARoute: TVfsTransferRoute;
  const AReason, AFromURI, AToURI: string; ACancel: IJobCancelToken;
  AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
  AOverwrite, APreserveTimestamps: Boolean);
begin
  case ARoute of
    vtrNotSupported, vtrZip:
      QueueVfsNotSupported(AOnDone, AFromURI, AReason);
    vtrFile:
      FFile.MoveAsync(AFromURI, AToURI, ACancel, AOnProgress, AOnDone,
        AOverwrite, APreserveTimestamps);
    vtrSftp:
      BackendForSftp(AFromURI, AToURI).MoveAsync(AFromURI, AToURI, ACancel,
        AOnProgress, AOnDone, AOverwrite, APreserveTimestamps);
    vtrPluginBackend:
      BackendFor(AFromURI).MoveAsync(AFromURI, AToURI, ACancel, AOnProgress,
        AOnDone, AOverwrite, APreserveTimestamps);
    vtrCopyThenDelete:
      MoveByCopy(AFromURI, AToURI, ACancel, AOnProgress, AOnDone,
        AOverwrite, APreserveTimestamps);
    vtrViaTemp:
      CopyViaTemp(AFromURI, AToURI, ACancel, AOnProgress, AOnDone,
        AOverwrite, APreserveTimestamps, True);
  else
    QueueVfsNotSupported(AOnDone, AFromURI, AReason);
  end;
end;

procedure TVfsRegistryRoot.ReadTextAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
begin
  BackendFor(AURI).ReadTextAsync(AURI, AMaxBytes, ACancel, AOnDone);
end;

procedure TVfsRegistryRoot.ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
begin
  BackendFor(AURI).ReadBytesAsync(AURI, AMaxBytes, ACancel, AOnDone);
end;

procedure TVfsRegistryRoot.WriteTextAsync(const AURI, AText: string;
  AEncoding: TTextFileEncoding; ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
begin
  BackendFor(AURI).WriteTextAsync(AURI, AText, AEncoding, ACancel, AOnDone);
end;

procedure TVfsRegistryRoot.ExistsAsync(const AURI: string; ACancel: IJobCancelToken;
  AOnDone: TVfsExistsCallback);
begin
  BackendFor(AURI).ExistsAsync(AURI, ACancel, AOnDone);
end;

procedure TVfsRegistryRoot.GetFreeSpaceAsync(const ARootURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsFreeSpaceCallback);
begin
  BackendFor(ARootURI).GetFreeSpaceAsync(ARootURI, ACancel, AOnDone);
end;

var
  GGlobalVfsRegistry: IVfsRegistry;
  GGlobalFileVfs: IVirtualFileSystem;
  GGlobalZipVfs: IVirtualFileSystem;

function GlobalVfsRegistry: IVfsRegistry;
var
  Reg: TVfsRegistry;
  FindVfs: IVirtualFileSystem;
begin
  if GGlobalVfsRegistry = nil then
  begin
    GGlobalFileVfs := TFileVirtualFileSystem.Create;
    GGlobalZipVfs := TZipVirtualFileSystem.Create;
    SetZipPluginBackendResolver(
      function(const ARootUri: string): IVirtualFileSystem
      var
        Backend: IVirtualFileSystem;
      begin
        Result := nil;
        if GlobalVfsRegistry.TryResolve(ARootUri, Backend) and
           GlobalVfsRegistry.IsPluginOwned(ARootUri) then
          Result := Backend;
      end);
    FindVfs := TFindVirtualFileSystem.Create;
    Reg := TVfsRegistry.Create;
    // Lower priority number wins.
    Reg.Register('find',
      function(const AURI: string): Boolean
      begin
        Result := IsFindUri(AURI);
      end,
      FindVfs, 10);
    Reg.RegisterScheme('sys', TSysFoldersVirtualFileSystem.Create, 15);
    Reg.RegisterScheme('recycle', TRecycleBinVirtualFileSystem.Create, 15);
    Reg.RegisterScheme('ws', TWorkspaceVirtualFileSystem.Create, 15);
    Reg.RegisterScheme('sftp', TSftpVirtualFileSystem.Create, 15);
    Reg.Register('archive',
      function(const AURI: string): Boolean
      begin
        Result := IsZipArchiveUri(AURI);
      end,
      GGlobalZipVfs, 20);
    Reg.RegisterScheme('file', GGlobalFileVfs, 100);
    // Built-in archive extensions (PluginId '' so UnregisterPlugin never
    // drops them). 7z/rar/tar/... are registered by uPluginLoader.pas when
    // mtn.7z's manifest declares them (see uPluginManifest.pas) - not here,
    // so a missing/failed plugin load stops those extensions from claiming
    // to be navigable instead of leaving a stale hardcoded association.
    Reg.RegisterArchiveExtension('', '.zip', akZipChain, 50);
    Reg.RegisterArchiveExtension('', '.jar', akZipChain, 50);
    Reg.RegisterArchiveExtension('', '.apk', akZipChain, 50);
    Reg.Register('default-file',
      function(const AURI: string): Boolean
      var
        Scheme: string;
      begin
        Scheme := UriSchemeOf(AURI);
        Result := (Scheme = '') or (Scheme = 'file');
      end,
      GGlobalFileVfs, 1000);
    GGlobalVfsRegistry := Reg;
  end;
  Result := GGlobalVfsRegistry;
end;

function CreateDefaultVfsRegistry: IVfsRegistry;
begin
  Result := GlobalVfsRegistry;
end;

function CreateDefaultVfs: IVirtualFileSystem;
begin
  GlobalVfsRegistry; // ensures GGlobalFileVfs/GGlobalZipVfs are populated
  Result := TVfsRegistryRoot.Create(GGlobalVfsRegistry, GGlobalFileVfs, GGlobalZipVfs);
end;

var
  GQuickSchemes: TStringList;

procedure RegisterQuickViewScheme(const AScheme: string);
begin
  if GQuickSchemes = nil then
    GQuickSchemes := TStringList.Create;
  if (AScheme <> '') and (GQuickSchemes.IndexOf(LowerCase(AScheme)) < 0) then
    GQuickSchemes.Add(LowerCase(AScheme));
end;

function IsQuickViewScheme(const AUri: string): Boolean;
var
  P: Integer;
begin
  P := Pos('://', AUri);
  Result := (GQuickSchemes <> nil) and (P > 1) and
    (GQuickSchemes.IndexOf(LowerCase(Copy(AUri, 1, P - 1))) >= 0);
end;

initialization

finalization
  FreeAndNil(GQuickSchemes);

end.

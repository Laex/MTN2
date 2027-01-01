unit uDualPanelTypes;

{ Dual Panel state structures (SDS §3.3) and panel row model for the Pull
  contract; rows are filled from IVirtualFileSystem list results. }

interface

uses
  System.SysUtils, System.Math, System.IOUtils, uVfsTypes, uColorCoding;

type
  /// <summary>Per-panel column layout (Ctrl+` opens mode menu).</summary>
  TPanelColumnMode = (
    pcmBrief,    // Name only
    pcmSize,     // Name | Size
    pcmDate,     // Name | Size | Modified
    pcmFull,     // Name | Size | Modified | Attr  (default)
    pcmCreated,  // Name | Size | Created | Attr
    pcmTypes,    // Name | Ext | Size | Type | Attr
    pcmCustom    // Name | user-picked subset (TPanelState.CustomColumns)
  );

  /// <summary>Which optional columns pcmCustom shows - one flag per existing
  /// sortable field, independent of each other (Modified/Created/Accessed
  /// can all be on at once, unlike the single-date-column preset modes).</summary>
  TCustomColumnsConfig = record
    ShowExt: Boolean;
    ShowSize: Boolean;
    ShowModified: Boolean;
    ShowCreated: Boolean;
    ShowAccessed: Boolean;
    ShowType: Boolean;
    ShowAttr: Boolean;
  end;

  /// <summary>Active list sort key (click column headers / Ctrl+F12 to change).
  /// Header cycle per column: ascending -> descending -> none.</summary>
  TPanelSortColumn = (
    pscNone,
    pscName,
    pscExt,
    pscSize,
    pscModified,
    pscCreated,
    pscAccessed,
    pscAttr,
    pscType,
    /// <summary>A column a plugin declared for the scheme; the column is named by
    /// TPanelState.SortPluginId.</summary>
    pscPlugin
  );

  TTabPair = record
    Number: Integer;
    PeerId: Cardinal;
    Root: string;
    Paused: Boolean;
  end;

  TTab = record
    TreePath: string;
    TreeBranches: TArray<string>;
    Pair: TTabPair;
    AliasName: string;
    ColorIndex: Integer;
    Id: Cardinal;
    Title: string;            // Panel Tab caption (e.g. 'home', 'documents')
    CurrentURI: string;       // e.g. 'file:///D:/Work'
    History: TArray<string>;
    HistoryIndex: Integer;
    CursorIndex: Integer;
    /// <summary>Ephemeral: name of the row under the cursor when the tab was
    /// left. The list is read again on return, and the cursor goes back to this
    /// row. Empty when nothing is waiting to be restored.</summary>
    CursorName: string;
    ScrollOffset: Integer;
    WheelScrolled: Boolean; // Keep an off-screen cursor until navigation resumes.
    SelectedURIs: TArray<string>; // multi-select by row URI
    /// <summary>The selection as it was before it was last cleared (Ctrl+M).</summary>
    PrevSelectedURIs: TArray<string>;
    /// <summary>Ephemeral: ws:// folder this tab left via a dir-link Enter.
    /// Empty unless this tab (not the other panel) entered from Workspace.</summary>
    WorkspaceBackUri: string;
    /// <summary>file:// of that dir-link target. `..` rewrites only here.</summary>
    WorkspaceBackTarget: string;
    /// <summary>Ephemeral: name of the junction/symlink this tab entered when
    /// WorkspaceBackUri is the folder containing it (the panel shows the
    /// resolved target, `..` returns to the link's own folder). Empty for a
    /// workspace back marker.</summary>
    JunctionBackName: string;
    /// <summary>Ephemeral: the folder this tab was in when it entered the top of
    /// Workspace; `..` there returns to it. Empty when the tab never came from
    /// a folder (then the history is used).</summary>
    WorkspaceOriginUri: string;
    /// <summary>A locked tab keeps its folder: going to another folder opens
    /// that folder in a new tab, and the tab cannot be closed until unlocked.</summary>
    Locked: Boolean;
  end;

  /// <summary>How the rows of a file panel are grouped: the rows are ordered by
  /// group first (the sort column orders them inside a group) and the panel marks
  /// where a group starts.</summary>
  TPanelGroupBy = (pgbNone, pgbType, pgbDate);

  TPanelSide = (psLeft, psRight);

  /// <summary>Panel content mode. Ctrl+L toggles Info on the adjacent panel.</summary>
  TPanelViewKind = (pvkFiles, pvkInfo, pvkQuickView);

  /// <summary>Last visited directory path per drive letter (A-Z) for one panel.</summary>
  TPanelDriveDirs = array['A'..'Z'] of string;

  TPanelState = record
    Tabs: TArray<TTab>;
    ActiveTabIndex: Integer;
    DriveDirs: TPanelDriveDirs;
    ColumnMode: TPanelColumnMode;
    /// <summary>The columns pcmCustom shows on this panel.</summary>
    CustomColumns: TCustomColumnsConfig;
    SortColumn: TPanelSortColumn;
    SortDescending: Boolean;
    /// <summary>Id of the plugin column SortColumn = pscPlugin sorts by.</summary>
    SortPluginId: string;
    /// <summary>Rows are ranked by the SortPriority of their color-coding
    /// group before the sort column applies.</summary>
    SortByPriority: Boolean;
    GroupBy: TPanelGroupBy;
    ViewKind: TPanelViewKind;
    ShowHiddenFiles: Boolean;  // Ctrl+H toggle - Hidden/System files in listing
  end;

  TClosedPanelTab = record
    Tab: TTab;
    Side: TPanelSide;
    Position: Integer;
  end;

  TDualPanelState = record
    ClosedTabs: TArray<TClosedPanelTab>;
    LeftPanel: TPanelState;
    RightPanel: TPanelState;
    ActiveSide: TPanelSide;
    LeftVisible: Boolean;   // FAR Ctrl+F1 - hide/show left
    RightVisible: Boolean;  // FAR Ctrl+F2 - hide/show right
    /// <summary>Thousandths of the width the border between the panels is
    /// moved right of the middle; 0 = equal widths.</summary>
    SplitShift: Integer;
  end;

  /// <summary>Dual Panel Tabs: panels snapshot, Viewer/Editor document, or a
  /// live Terminal Workspace session.</summary>
  TWorkspaceKind = (wkPanels, wkDocument, wkTerminal);

  TDualPanelWorkspaceTab = record
    Id: Cardinal;
    Title: string;
    /// <summary>User renamed the tab. Document tabs then keep Title instead
    /// of tracking the editor caption (filename and dirty mark).</summary>
    TitleCustom: Boolean;
    Kind: TWorkspaceKind;   // default wkPanels
    State: TDualPanelState; // used when Kind = wkPanels
    DocURI: string;         // used when Kind = wkDocument
    ViewOnly: Boolean;
    /// <summary>Workspace Id that opened this Viewer/Editor; 0 = unknown.</summary>
    OriginWorkspaceId: Cardinal;
    /// <summary>Shell profile id; used when Kind = wkTerminal (set at
    /// creation, ephemeral like the tab itself - not persisted).</summary>
    TermProfileId: string;
  end;

  TDualPanelWindowState = record
    WorkspaceTabs: TArray<TDualPanelWorkspaceTab>;
    ActiveWorkspaceIndex: Integer;
  end;

  // Logical row returned by panel Pull (no style fields - theme decides colour).
  // Stores full metadata so Host can switch column modes without re-listing.
  TPanelRow = record
    Id: string;
    Text: string;             // display name (dirs may end with '/')
    Extension: string;        // incl. leading '.', empty for dirs/parent
    Size: Int64;
    SizeText: string;
    DateText: string;         // modified
    CreatedText: string;
    AccessedText: string;
    AttrText: string;         // FAR-style 'RHSAL'
    IsDirectory: Boolean;
    IsParent: Boolean;
    IsHidden: Boolean;
    IsReadOnly: Boolean;
    IsSystem: Boolean;
    IsArchive: Boolean;
    IsCompressed: Boolean;
    IsEncrypted: Boolean;
    IsTemporary: Boolean;
    IsOffline: Boolean;
    IsLink: Boolean;
    FileType: string;
    URI: string;
    TargetURI: string;        // same as URI unless VFS set a redirect
    ModificationTime: TDateTime;
    CreationTime: TDateTime;
    AccessTime: TDateTime;
    /// <summary>Alt+F7 content-search hit (find:// rows only); 0/'' elsewhere.</summary>
    MatchLine: Integer;
    MatchSnippet: string;
    /// <summary>Folder of a file listed in a flat collection (the Temporary panel), as a
    /// local path; '' elsewhere. The list shows it next to the name.</summary>
    DirText: string;
    /// <summary>Filled by the panel model while it sorts by priority; 0 otherwise.</summary>
    SortPriority: Integer;
    /// <summary>Filled by the panel model while it groups the rows (see
    /// PanelRowGroupKey); 0 when the rows are not grouped.</summary>
    GroupKey: Integer;
    /// <summary>Values of the plugin columns of the row's scheme.</summary>
    Extra: TVfsExtraCells;
  end;

  TPanelRows = TArray<TPanelRow>;

function MakeTab(AId: Cardinal; const ATitle, AURI: string): TTab;
function MakePanelRow(const AText: string; AIsDir: Boolean;
  ASize: Int64 = -1; const ASizeText: string = ''; const ADateText: string = '';
  const AURI: string = ''; AIsParent: Boolean = False;
  AIsHidden: Boolean = False; const AAttrText: string = '';
  AIsLink: Boolean = False): TPanelRow;
function MakePanelRowFromEntry(const AEntry: TVfsEntry;
  const ADisplayName, ASizeText, AURI: string): TPanelRow;
/// <summary>Logical PANEL_PLUGIN file_type for theme coloring.</summary>
function ClassifyPanelFileType(const AName: string;
  AIsDirectory, AIsParent: Boolean): string;
/// <summary>Age class for pgbDate: 20 today .. 25 older, or 29 when AModTime
/// is missing.</summary>
function PanelDateGroupKey(AModTime, ANow: TDateTime): Integer;

/// <summary>True when AExt equals one of AExts (exact string match).</summary>
function ExtInList(const AExt: string; const AExts: array of string): Boolean;

/// <summary>True for common executable / script / shortcut extensions.</summary>
function IsExecutablePanelFileExt(const AExt: string): Boolean;

/// <summary>True for common image / audio / video / PDF extensions used by
/// ClassifyPanelFileType.</summary>
function IsMediaPanelFileExt(const AExt: string): Boolean;

/// <summary>File-kind class for pgbType from a lower-cased extension
/// (including the leading '.'): 2 image .. 8 code, else 9.</summary>
function PanelTypeExtGroupKey(const AExt: string): Integer;

/// <summary>The group a row belongs to for AGroupBy; 0 for no grouping and for the
/// parent row. 1 is the folders; 2..9 the file kinds of pgbType; 20..29 the age
/// classes of pgbDate (today, yesterday, last 7 days, last 30 days, last year,
/// older, no date). A smaller key comes first.</summary>
function PanelRowGroupKey(AGroupBy: TPanelGroupBy; const ARow: TPanelRow;
  ANow: TDateTime): Integer;
function FormatSizeShort(ABytes: Int64): string;
/// <summary>The whole number of bytes with the digit grouping of AFormat
/// (the system one for the overload without it); a negative size shows as 0.</summary>
function FormatSizeExact(ABytes: Int64): string; overload;
function FormatSizeExact(ABytes: Int64; const AFormat: TFormatSettings): string; overload;
procedure PanelTotals(const ARows: TPanelRows; out ABytes: Int64;
  out AFiles, AFolders: Integer);
procedure PanelSelectionTotals(const ATab: TTab; const ARows: TPanelRows;
  out ABytes: Int64; out AFiles, AFolders: Integer);
function ActiveTab(const APanel: TPanelState): TTab;
procedure SetActiveTab(var APanel: TPanelState; const ATab: TTab);
function PairDestination(const ARoot, ACurrent, AOtherRoot: string): string;
function PairFolderAvailable(AExists, AIsDir: Boolean; const AError: TVfsError): Boolean;
function ActivePair(const State: TDualPanelState): Boolean;
function LinkActiveTabs(var State: TDualPanelState): Boolean;
procedure UnlinkTab(var State: TDualPanelState; ANumber: Integer);
procedure PauseActivePair(var State: TDualPanelState; APaused: Boolean);
function SnapshotTab(const ATab: TTab): TTab;
procedure RememberClosedTab(var AState: TDualPanelState; ASide: TPanelSide;
  const APanel: TPanelState; AIndex: Integer);
procedure InsertTabCopy(var AState: TDualPanelState; const AItem: TClosedPanelTab;
  AId: Cardinal);
function PairReplyCurrent(const Ws: TDualPanelWorkspaceTab; AWorkspaceId,
  ALeftId, ARightId, ARequest, ACurrentRequest: Cardinal): Boolean;
/// <summary>What the color rules see of a row: name, kind, size, time, attributes.</summary>
function PanelRowColorItem(const ARow: TPanelRow; const AName: string): TColorCodingItem;
/// <summary>Deep-copy panel tabs + layout settings; assigns fresh tab Ids.</summary>
function ClonePanelState(const APanel: TPanelState; var ANextId: Cardinal): TPanelState;
/// <summary>Session tab caption from active left/right directories (e.g. "Work | Docs").</summary>
function MakePanelsWorkspaceTitle(const AState: TDualPanelState): string;
procedure ClearPanelDriveDirs(var ADirs: TPanelDriveDirs);
procedure RememberPanelDriveDir(var ADirs: TPanelDriveDirs; const APathOrUri: string);
function ResolvePanelDriveUri(const ADirs: TPanelDriveDirs; ALetter: Char;
  const ARootPath: string): string;
procedure SeedPanelDriveDirs(var APanel: TPanelState);
function FormatFileDate(const AValue: TDateTime): string;
/// <summary>Last segment of a path or URI ("C:\a\b\" -> "b", "a.zip!\d\f"
/// -> "f"); '' for a drive root.</summary>
function PathLastSegment(const APath: string): string;
/// <summary>Where ".." leads from the top folder of a plugin scheme (docker:///,
/// svc:///, ...) or of Workspace: the folder the panel was opened from. That is
/// the tab's back marker (Workspace: its origin folder) while it is set; a tab
/// that has none (a restored session, a history step) takes the nearest earlier
/// plain folder of its history. '' when the tab is not at such a top folder or
/// has no earlier folder.</summary>
function PluginRootReturnUri(const ATab: TTab): string;
function RowsFromVfsItems(const ADirURI: string;
  const AItems: TArray<TVfsEntry>;
  const AWorkspaceReturnUri: string = ''): TPanelRows;
function LoadingRows: TPanelRows;
function ErrorRows(const ADirURI, AMessage: string;
  const AWorkspaceReturnUri: string = ''): TPanelRows;
function TabIsSelected(const ATab: TTab; const AURI: string): Boolean;
/// <summary>Sorted VfsUriKey of every selected URI. Build once per loop over
/// rows and test with SelectionKeysHas: TabIsSelected per row is
/// O(rows * selected) SameVfsUri calls, which froze the UI on large
/// selections (every repaint runs several such loops).</summary>
function TabSelectionKeys(const ATab: TTab): TArray<string>;
function SelectionKeysHas(const AKeys: TArray<string>; const AURI: string): Boolean;
/// <summary>Toggle selection of every selectable row in ARows[ALo..AHi]
/// (same result as TabToggleSelected per row, without the quadratic cost).</summary>
procedure TabToggleSelectedRange(var ATab: TTab; const ARows: TPanelRows;
  ALo, AHi: Integer);
/// <summary>Select (or unselect) every selectable row in ARows[ALo..AHi].</summary>
procedure TabSetSelectedRange(var ATab: TTab; const ARows: TPanelRows;
  ALo, AHi: Integer; ASelected: Boolean);
procedure TabClearSelection(var ATab: TTab);
/// <summary>Swaps the selection with the one held before it was last cleared
/// (Ctrl+M); a second call brings the first back.</summary>
procedure TabRestoreSelection(var ATab: TTab);
procedure TabToggleSelected(var ATab: TTab; const AURI: string);
procedure TabSetSelected(var ATab: TTab; const AURI: string; ASelected: Boolean);
procedure TabSelectByMask(var ATab: TTab; const ARows: TPanelRows;
  const AMask: string; AIncludeFolders: Boolean = False);
procedure TabUnselectByMask(var ATab: TTab; const ARows: TPanelRows;
  const AMask: string; AIncludeFolders: Boolean = False);
/// <summary>FAR Alt+Gray+/-: same name stem (no last extension) as AStem.</summary>
procedure TabSelectByNameStem(var ATab: TTab; const ARows: TPanelRows;
  const AStem: string; AUnselect: Boolean; AIncludeFolders: Boolean = False);
function FileNameStem(const AName: string): string;
/// <summary>Fit AText into AMaxLen. When the name has a real extension,
/// keeps it visible: ``prefix...suffix.ext``. Otherwise mid-ellipsis.
/// Used in panel lists and the status line.</summary>
function EllipsizeKeepingExt(const AText: string; AMaxLen: Integer): string;
/// <summary>Fit AText into AMaxLen cells. A path keeps its last segment, the
/// file name, and shortens the directory from the left. A name with no parent
/// directory uses EllipsizeKeepingExt. A separator only at the end
/// (``folder/``) is still a bare name.</summary>
function EllipsizeKeepingFileName(const AText: string; AMaxLen: Integer): string;
function PanelRowMaskName(const ARow: TPanelRow): string;
function PanelRowIsDirectory(const ARow: TPanelRow): Boolean;
function PanelRowLinkMark(const ARow: TPanelRow): Char;
/// <summary>Omit the prefix when the icon gap holds the link marker.</summary>
function PanelRowDisplayText(const ARow: TPanelRow; AInlineMark: Boolean = True): string;
function TabHasSelectedDirectories(const ATab: TTab;
  const ARows: TPanelRows): Boolean;
function CollectSelectedDirectoryUris(const ATab: TTab;
  const ARows: TPanelRows): TArray<string>;
procedure TabInvertSelection(var ATab: TTab; const ARows: TPanelRows;
  AIncludeFolders: Boolean = False);
/// <summary>Inclusive index range to invert for Shift+nav. ADelta is the move
/// delta before clamp; AExcludeLanding omits ATo (Brief Left/Right).</summary>
function ShiftNavInvertRange(AFrom, ATo, ADelta: Integer; AExcludeLanding: Boolean;
  out ALo, AHi: Integer): Boolean;

const
  /// <summary>Largest TDualPanelState.SplitShift either way.</summary>
  cMaxSplitShift = 450;

type
  /// <summary>One Shift+navigation selection: the mark (select or deselect) is
  /// decided by the row the gesture starts on and stays the same for every
  /// following move, until the cursor is moved some other way or Shift is
  /// released.</summary>
  TShiftSelectGesture = record
    Active: Boolean;
    Mark: Boolean;
    LandIdx: Integer;
    Dir: string;
    /// <summary>True when a move from AFromIdx in folder ADir carries on the
    /// running gesture.</summary>
    function Continues(const ADir: string; AFromIdx: Integer): Boolean;
    procedure Start(const ADir: string; AMark: Boolean);
    procedure Land(AIdx: Integer);
    procedure Clear;
  end;

implementation

uses
  System.Generics.Collections, System.Generics.Defaults, uFindSession, uFileFind,
  uCharWidth, uPlatformPaths, uStrings, uDisplaySettings;

function MakeTab(AId: Cardinal; const ATitle, AURI: string): TTab;
begin
  Result := Default(TTab);
  Result.Id := AId;
  Result.Title := ATitle;
  Result.CurrentURI := AURI;
  SetLength(Result.History, 1);
  Result.History[0] := AURI;
  Result.HistoryIndex := 0;
  Result.CursorIndex := 0;
  Result.ScrollOffset := 0;
  SetLength(Result.SelectedURIs, 0);
  Result.WorkspaceBackUri := '';
  Result.WorkspaceBackTarget := '';
  Result.JunctionBackName := '';
  Result.WorkspaceOriginUri := '';
  Result.Locked := False;
end;

function ExtInList(const AExt: string; const AExts: array of string): Boolean;
var
  I: Integer;
begin
  for I := Low(AExts) to High(AExts) do
    if AExt = AExts[I] then
      Exit(True);
  Result := False;
end;

function IsExecutablePanelFileExt(const AExt: string): Boolean;
begin
  Result := ExtInList(AExt, ['.exe', '.com', '.bat', '.cmd', '.msi', '.ps1',
    '.vbs', '.lnk']) or
    (PlatformPosixPaths and ExtInList(AExt, ['.sh', '.run', '.appimage']));
end;

function IsMediaPanelFileExt(const AExt: string): Boolean;
begin
  Result := ExtInList(AExt, ['.png', '.jpg', '.jpeg', '.gif', '.bmp', '.ico',
    '.webp', '.svg', '.mp3', '.mp4', '.avi', '.mkv', '.wav', '.flac', '.pdf']);
end;

function PanelDateGroupKey(AModTime, ANow: TDateTime): Integer;
var
  Days: Integer;
begin
  if AModTime <= 0 then
    Exit(29);
  Days := Trunc(ANow) - Trunc(AModTime);
  if Days <= 0 then
    Result := 20
  else if Days = 1 then
    Result := 21
  else if Days < 7 then
    Result := 22
  else if Days < 30 then
    Result := 23
  else if Days < 365 then
    Result := 24
  else
    Result := 25;
end;

function PanelTypeExtGroupKey(const AExt: string): Integer;
begin
  if ExtInList(AExt, ['.png', '.jpg', '.jpeg', '.gif', '.bmp', '.ico', '.webp',
    '.svg', '.tif', '.tiff']) then
    Result := 2
  else if ExtInList(AExt, ['.mp3', '.wav', '.flac', '.ogg', '.m4a', '.aac',
    '.wma']) then
    Result := 3
  else if ExtInList(AExt, ['.mp4', '.avi', '.mkv', '.mov', '.wmv', '.webm']) then
    Result := 4
  else if ExtInList(AExt, ['.doc', '.docx', '.odt', '.rtf', '.pdf', '.txt',
    '.md', '.xls', '.xlsx', '.ods', '.ppt', '.pptx', '.csv']) then
    Result := 5
  else if ExtInList(AExt, ['.zip', '.7z', '.rar', '.tar', '.gz', '.tgz',
    '.bz2', '.xz', '.cab', '.iso']) then
    Result := 6
  else if IsExecutablePanelFileExt(AExt) then
    Result := 7
  else if ExtInList(AExt, ['.pas', '.dpr', '.dfm', '.c', '.h', '.cpp', '.cs',
    '.py', '.js', '.ts', '.go', '.rs', '.java', '.json', '.xml', '.yml',
    '.yaml', '.lua', '.sql']) then
    Result := 8
  else
    Result := 9;
end;

function PanelRowGroupKey(AGroupBy: TPanelGroupBy; const ARow: TPanelRow;
  ANow: TDateTime): Integer;
begin
  if (AGroupBy = pgbNone) or ARow.IsParent then
    Exit(0);
  if ARow.IsDirectory then
    Exit(1);
  if AGroupBy = pgbDate then
    Exit(PanelDateGroupKey(ARow.ModificationTime, ANow));
  Result := PanelTypeExtGroupKey(LowerCase(SafeExtension(ARow.Text)));
end;

function ClassifyPanelFileTypeExt(const ABase, AExt: string;
  AIsDirectory, AIsParent: Boolean): string;
begin
  if AIsParent or AIsDirectory then
    Exit('directory');
  if IsZipFileName(ABase) or IsSevenZipFileName(ABase) then
    Exit('archive');
  if IsExecutablePanelFileExt(AExt) then
    Exit('executable');
  if IsMediaPanelFileExt(AExt) then
    Exit('media');
  Result := 'document';
end;

function ClassifyPanelFileType(const AName: string;
  AIsDirectory, AIsParent: Boolean): string;
var
  Ext, Base: string;
begin
  if AIsParent or AIsDirectory then
    Exit('directory');
  Base := AName;
  // Display names may append '/' for directories - strip just in case.
  if (Base <> '') and (Base[Length(Base)] = '/') then
    Base := Copy(Base, 1, Length(Base) - 1);
  Ext := LowerCase(SafeExtension(Base));
  Result := ClassifyPanelFileTypeExt(Base, Ext, AIsDirectory, AIsParent);
end;

function MakePanelRow(const AText: string; AIsDir: Boolean;
  ASize: Int64; const ASizeText, ADateText, AURI: string; AIsParent: Boolean;
  AIsHidden: Boolean; const AAttrText: string; AIsLink: Boolean): TPanelRow;
var
  Base: string;
begin
  Result.Id := AURI;
  if Result.Id = '' then
    Result.Id := AText;
  Result.Text := AText;
  Result.Extension := '';
  Result.Size := ASize;
  Result.SizeText := ASizeText;
  Result.DateText := ADateText;
  Result.CreatedText := '';
  Result.AccessedText := '';
  if AAttrText <> '' then
    Result.AttrText := AAttrText
  else
    Result.AttrText := '-----';
  Result.IsDirectory := AIsDir;
  Result.IsParent := AIsParent;
  Result.IsHidden := AIsHidden and not AIsParent;
  Result.IsReadOnly := False;
  Result.IsSystem := False;
  Result.IsArchive := False;
  Result.IsCompressed := False;
  Result.IsEncrypted := False;
  Result.IsTemporary := False;
  Result.IsOffline := False;
  Result.IsLink := AIsLink and not AIsParent;
  Result.FileType := ClassifyPanelFileType(AText, AIsDir, AIsParent);
  Result.URI := AURI;
  Result.TargetURI := AURI;
  Result.ModificationTime := 0;
  Result.CreationTime := 0;
  Result.AccessTime := 0;
  Result.MatchLine := 0;
  Result.SortPriority := 0;
  Result.GroupKey := 0;
  Result.MatchSnippet := '';
  Base := AText;
  if (Base <> '') and (Base[Length(Base)] = '/') then
    Base := Copy(Base, 1, Length(Base) - 1);
  if AIsDir or AIsParent then
    Result.Extension := ''
  else if NameMarksNoExtension(Base) then
    Result.Extension := ''
  else
    Result.Extension := LowerCase(SafeExtension(Base));
end;

function MakePanelRowFromEntry(const AEntry: TVfsEntry;
  const ADisplayName, ASizeText, AURI: string): TPanelRow;
var
  AttrText, Ext: string;
begin
  Result := Default(TPanelRow);
  Result.Id := AURI;
  if Result.Id = '' then
    Result.Id := ADisplayName;
  Result.Text := ADisplayName;
  Result.Size := AEntry.Size;
  Result.SizeText := ASizeText;
  Result.DateText := FormatFileDate(AEntry.ModificationTime);
  if AEntry.CreationTime = AEntry.ModificationTime then
    Result.CreatedText := Result.DateText
  else
    Result.CreatedText := FormatFileDate(AEntry.CreationTime);
  if AEntry.AccessTime = AEntry.ModificationTime then
    Result.AccessedText := Result.DateText
  else if AEntry.AccessTime = AEntry.CreationTime then
    Result.AccessedText := Result.CreatedText
  else
    Result.AccessedText := FormatFileDate(AEntry.AccessTime);
  AttrText := FormatVfsAttrText(AEntry);
  if AttrText <> '' then
    Result.AttrText := AttrText
  else
    Result.AttrText := '-----';
  Result.IsDirectory := AEntry.IsDirectory;
  Result.IsHidden := AEntry.IsHidden;
  Result.IsReadOnly := AEntry.IsReadOnly;
  Result.IsSystem := AEntry.IsSystem;
  Result.IsArchive := AEntry.IsArchive;
  Result.IsCompressed := AEntry.IsCompressed;
  Result.IsEncrypted := AEntry.IsEncrypted;
  Result.IsTemporary := AEntry.IsTemporary;
  Result.IsOffline := AEntry.IsOffline;
  Result.IsLink := AEntry.IsLink;
  Result.URI := AURI;
  if AEntry.TargetURI <> '' then
    Result.TargetURI := AEntry.TargetURI
  else
    Result.TargetURI := AURI;
  Result.ModificationTime := AEntry.ModificationTime;
  Result.CreationTime := AEntry.CreationTime;
  Result.AccessTime := AEntry.AccessTime;
  Result.MatchSnippet := AEntry.MatchSnippet;
  Result.Extra := AEntry.Extra;
  if Result.MatchSnippet <> '' then
    Result.MatchLine := AEntry.MatchLine;
  // Directories never have an extension, even when the folder name contains a dot.
  if not AEntry.IsDirectory then
  begin
    Ext := AEntry.Extension;
    if Ext = '' then
      Ext := LowerCase(SafeExtension(AEntry.Name));
    if NameMarksNoExtension(AEntry.Name) then
      Result.Extension := ''
    else
      Result.Extension := Ext;
    Result.FileType := ClassifyPanelFileTypeExt(AEntry.Name, Ext, False, False);
  end
  else
    Result.FileType := 'directory';
end;

function FormatSizeShort(ABytes: Int64): string;
var
  Tenths: Int64;
begin
  if ABytes < 0 then
    Exit('0');
  if ABytes < 1024 then
    Result := IntToStr(ABytes)
  else if ABytes < 1024 * 1024 then
    Result := IntToStr(Round(ABytes / 1024)) + ' K'
  else if ABytes < Int64(1024) * 1024 * 1024 then
  begin
    Tenths := Round((ABytes / (1024 * 1024)) * 10);
    Result := IntToStr(Tenths div 10) + FormatSettings.DecimalSeparator +
      Char(Ord('0') + (Tenths mod 10)) + ' M';
  end
  else
  begin
    Tenths := Round((ABytes / (Int64(1024) * 1024 * 1024)) * 10);
    Result := IntToStr(Tenths div 10) + FormatSettings.DecimalSeparator +
      Char(Ord('0') + (Tenths mod 10)) + ' G';
  end;
end;

function FormatSizeExact(ABytes: Int64; const AFormat: TFormatSettings): string;
var
  Digits: string;
  I: Integer;
begin
  if ABytes < 0 then
    Exit('0');
  Digits := IntToStr(ABytes);
  if AFormat.ThousandSeparator = #0 then
    Exit(Digits);
  Result := '';
  for I := 1 to Length(Digits) do
  begin
    if (I > 1) and ((Length(Digits) - I + 1) mod 3 = 0) then
      Result := Result + AFormat.ThousandSeparator;
    Result := Result + Digits[I];
  end;
end;

function FormatSizeExact(ABytes: Int64): string;
begin
  Result := FormatSizeExact(ABytes, FormatSettings);
end;

procedure PanelTotals(const ARows: TPanelRows; out ABytes: Int64;
  out AFiles, AFolders: Integer);
var
  R: TPanelRow;
begin
  ABytes := 0;
  AFiles := 0;
  AFolders := 0;
  for R in ARows do
  begin
    if R.IsParent then
      Continue;
    if R.IsDirectory then
    begin
      Inc(AFolders);
      if R.Size > 0 then
        Inc(ABytes, R.Size);
    end
    else
    begin
      Inc(AFiles);
      if R.Size > 0 then
        Inc(ABytes, R.Size);
    end;
  end;
end;

procedure PanelSelectionTotals(const ATab: TTab; const ARows: TPanelRows;
  out ABytes: Int64; out AFiles, AFolders: Integer);
var
  R: TPanelRow;
  Keys: TArray<string>;
begin
  ABytes := 0;
  AFiles := 0;
  AFolders := 0;
  if Length(ATab.SelectedURIs) = 0 then
    Exit;
  Keys := TabSelectionKeys(ATab);
  for R in ARows do
  begin
    if R.IsParent or (R.URI = '') then
      Continue;
    if not SelectionKeysHas(Keys, R.URI) then
      Continue;
    if R.IsDirectory then
    begin
      Inc(AFolders);
      if R.Size > 0 then
        Inc(ABytes, R.Size);
    end
    else
    begin
      Inc(AFiles);
      if R.Size > 0 then
        Inc(ABytes, R.Size);
    end;
  end;
end;

// FileUriToPath is '' for every non-file scheme; an archive path still has a
// file: base, hence the explicit check.
function PairFolderAvailable(AExists, AIsDir: Boolean; const AError: TVfsError): Boolean;
begin
  Result := AExists and AIsDir and (AError.Code = vecOk);
end;

function ActivePair(const State: TDualPanelState): Boolean;
var
  L, R: TTab;
begin
  L := ActiveTab(State.LeftPanel);
  R := ActiveTab(State.RightPanel);
  Result := (L.Pair.Number > 0) and (L.Pair.Number = R.Pair.Number) and
    (L.Pair.PeerId = R.Id) and (R.Pair.PeerId = L.Id);
end;

procedure UnlinkTab(var State: TDualPanelState; ANumber: Integer);

  procedure Clear(var Panel: TPanelState);
  var
    I: Integer;
  begin
    for I := 0 to High(Panel.Tabs) do
      if Panel.Tabs[I].Pair.Number = ANumber then
        Panel.Tabs[I].Pair := Default(TTabPair);
  end;

begin
  if ANumber <= 0 then
    Exit;
  Clear(State.LeftPanel);
  Clear(State.RightPanel);
end;

function LinkActiveTabs(var State: TDualPanelState): Boolean;
var
  L, R, Tab: TTab;
  N: Integer;
begin
  L := ActiveTab(State.LeftPanel);
  R := ActiveTab(State.RightPanel);
  Result := False;
  if (Length(State.LeftPanel.Tabs) = 0) or (Length(State.RightPanel.Tabs) = 0) or
     (L.Pair.Number <> 0) or (R.Pair.Number <> 0) or
     (PairDestination(L.CurrentURI, L.CurrentURI, R.CurrentURI) = '') then
    Exit;
  N := 1;
  for Tab in State.LeftPanel.Tabs do
    N := Max(N, Tab.Pair.Number + 1);
  L.Pair.Number := N;
  R.Pair.Number := N;
  L.Pair.PeerId := R.Id;
  R.Pair.PeerId := L.Id;
  L.Pair.Root := L.CurrentURI;
  R.Pair.Root := R.CurrentURI;
  SetActiveTab(State.LeftPanel, L);
  SetActiveTab(State.RightPanel, R);
  Result := True;
end;

procedure PauseActivePair(var State: TDualPanelState; APaused: Boolean);
begin
  if not ActivePair(State) then
    Exit;
  State.LeftPanel.Tabs[State.LeftPanel.ActiveTabIndex].Pair.Paused := APaused;
  State.RightPanel.Tabs[State.RightPanel.ActiveTabIndex].Pair.Paused := APaused;
end;

function SnapshotTab(const ATab: TTab): TTab;
begin
  Result := ATab;
  Result.Pair := Default(TTabPair);
  Result.History := Copy(ATab.History);
  Result.SelectedURIs := Copy(ATab.SelectedURIs);
  Result.PrevSelectedURIs := Copy(ATab.PrevSelectedURIs);
end;

procedure RememberClosedTab(var AState: TDualPanelState; ASide: TPanelSide;
  const APanel: TPanelState; AIndex: Integer);
var
  Item: TClosedPanelTab;
begin
  if (Length(APanel.Tabs) <= 1) or (AIndex < 0) or
     (AIndex > High(APanel.Tabs)) or APanel.Tabs[AIndex].Locked then
    Exit;
  Item.Tab := SnapshotTab(APanel.Tabs[AIndex]);
  Item.Side := ASide;
  Item.Position := AIndex;
  AState.ClosedTabs := [Item] + Copy(AState.ClosedTabs, 0, 19);
end;

procedure InsertTabCopy(var AState: TDualPanelState; const AItem: TClosedPanelTab;
  AId: Cardinal);
var
  Panel: TPanelState;
  Tab: TTab;
begin
  if AItem.Side = psLeft then
    Panel := AState.LeftPanel
  else
    Panel := AState.RightPanel;
  Tab := SnapshotTab(AItem.Tab);
  Tab.Id := AId;
  Tab.Locked := False;
  Panel.ActiveTabIndex := EnsureRange(AItem.Position, 0, Length(Panel.Tabs));
  Insert(Tab, Panel.Tabs, Panel.ActiveTabIndex);
  AState.ActiveSide := AItem.Side;
  if AItem.Side = psLeft then
  begin
    AState.LeftPanel := Panel;
    AState.LeftVisible := True;
  end
  else
  begin
    AState.RightPanel := Panel;
    AState.RightVisible := True;
  end;
end;

function PairedLocalPath(const AUri: string): string;
begin
  if (AUri = '') or HasArchiveChain(AUri) then
    Exit('');
  Result := FileUriToPath(AUri);
end;

function PairDestination(const ARoot, ACurrent, AOtherRoot: string): string;
var
  Root, Path, Part: string;
begin
  Result := '';
  Root := PairedLocalPath(ARoot);
  Path := PairedLocalPath(ACurrent);
  if (Root = '') or (Path = '') or (PairedLocalPath(AOtherRoot) = '') then
    Exit;
  Root := IncludeTrailingPathDelimiter(Root);
  if SameLocalPath(IncludeTrailingPathDelimiter(Path), Root) then
    Exit(AOtherRoot);
  if not SameLocalPath(Copy(Path, 1, Length(Root)), Root) then
    Exit;
  Result := AOtherRoot;
  for Part in Copy(Path, Length(Root) + 1, MaxInt).Split([PathDelim], TStringSplitOptions.ExcludeEmpty) do
  begin
    if (Part = '.') or (Part = '..') then
      Exit('');
    Result := JoinFileUri(Result, Part);
  end;
end;

function PanelRowColorItem(const ARow: TPanelRow; const AName: string): TColorCodingItem;
begin
  Result := ColorCodingNameItem(AName, ARow.IsDirectory);
  if not ARow.IsDirectory then
    Result.Size := ARow.Size;
  Result.ModTime := ARow.ModificationTime;
  if ARow.IsHidden then Include(Result.Attrs, ccatHidden);
  if ARow.IsReadOnly then Include(Result.Attrs, ccatReadOnly);
  if ARow.IsSystem then Include(Result.Attrs, ccatSystem);
  if ARow.IsArchive then Include(Result.Attrs, ccatArchive);
  if ARow.IsCompressed then Include(Result.Attrs, ccatCompressed);
  if ARow.IsEncrypted then Include(Result.Attrs, ccatEncrypted);
  if ARow.IsLink then Include(Result.Attrs, ccatLink);
end;

function PairReplyCurrent(const Ws: TDualPanelWorkspaceTab; AWorkspaceId,
  ALeftId, ARightId, ARequest, ACurrentRequest: Cardinal): Boolean;
begin
  Result := (ARequest = ACurrentRequest) and (Ws.Id = AWorkspaceId) and
    ActivePair(Ws.State) and (ActiveTab(Ws.State.LeftPanel).Id = ALeftId) and
    (ActiveTab(Ws.State.RightPanel).Id = ARightId);
end;

function ActiveTab(const APanel: TPanelState): TTab;
begin
  if (Length(APanel.Tabs) = 0) or (APanel.ActiveTabIndex < 0) or
     (APanel.ActiveTabIndex > High(APanel.Tabs)) then
  begin
    Result := MakeTab(0, 'empty', 'file:///');
    Exit;
  end;
  Result := APanel.Tabs[APanel.ActiveTabIndex];
end;

function PanelSideCaption(const APanel: TPanelState): string;
var
  Tab: TTab;
begin
  Tab := ActiveTab(APanel);
  Result := Trim(Tab.Title);
  if Result = '' then
  begin
    if Tab.CurrentURI <> '' then
      Result := VfsUriTitle(Tab.CurrentURI)
    else
      Result := '?';
  end;
end;

function ClonePanelState(const APanel: TPanelState; var ANextId: Cardinal): TPanelState;
var
  I: Integer;
begin
  Result.ActiveTabIndex := APanel.ActiveTabIndex;
  Result.DriveDirs := APanel.DriveDirs;
  Result.ColumnMode := APanel.ColumnMode;
  Result.CustomColumns := APanel.CustomColumns;
  Result.SortColumn := APanel.SortColumn;
  Result.SortDescending := APanel.SortDescending;
  Result.SortPluginId := APanel.SortPluginId;
  Result.ViewKind := APanel.ViewKind;
  Result.ShowHiddenFiles := APanel.ShowHiddenFiles;
  SetLength(Result.Tabs, Length(APanel.Tabs));
  for I := 0 to High(APanel.Tabs) do
  begin
    Result.Tabs[I] := SnapshotTab(APanel.Tabs[I]);
    Result.Tabs[I].Id := ANextId;
    Inc(ANextId);
  end;
  if (Result.ActiveTabIndex < 0) or (Result.ActiveTabIndex > High(Result.Tabs)) then
    Result.ActiveTabIndex := 0;
end;

function MakePanelsWorkspaceTitle(const AState: TDualPanelState): string;
var
  LeftCap, RightCap: string;
begin
  LeftCap := PanelSideCaption(AState.LeftPanel);
  RightCap := PanelSideCaption(AState.RightPanel);
  if (not AState.LeftVisible) and AState.RightVisible then
    Exit(RightCap);
  if AState.LeftVisible and (not AState.RightVisible) then
    Exit(LeftCap);
  Result := LeftCap + ' | ' + RightCap;
end;

procedure SetActiveTab(var APanel: TPanelState; const ATab: TTab);
begin
  if (Length(APanel.Tabs) = 0) or (APanel.ActiveTabIndex < 0) or
     (APanel.ActiveTabIndex > High(APanel.Tabs)) then
    Exit;
  APanel.Tabs[APanel.ActiveTabIndex] := ATab;
end;

procedure ClearPanelDriveDirs(var ADirs: TPanelDriveDirs);
var
  L: Char;
begin
  for L := 'A' to 'Z' do
    ADirs[L] := '';
end;

procedure RememberPanelDriveDir(var ADirs: TPanelDriveDirs; const APathOrUri: string);
var
  Path: string;
  Letter: Char;
begin
  if APathOrUri = '' then
    Exit;
  if Pos('://', APathOrUri) > 0 then
    Path := FileUriToPath(APathOrUri)
  else
    Path := APathOrUri;
  Letter := DriveLetterOf(Path);
  if Letter = #0 then
    Exit;
  // Store directory path (not URI) so DirectoryExists checks stay simple.
  ADirs[Letter] := ExcludeTrailingPathDelimiter(Path);
  if ADirs[Letter] = '' then
    ADirs[Letter] := Path;
end;

function ResolvePanelDriveUri(const ADirs: TPanelDriveDirs; ALetter: Char;
  const ARootPath: string): string;
var
  Mem: string;
begin
  ALetter := UpCase(ALetter);
  if (ALetter < 'A') or (ALetter > 'Z') then
    Exit(PathToFileUri(ARootPath));
  Mem := ADirs[ALetter];
  if Mem <> '' then
  begin
    if (Length(Mem) = 2) and (Mem[2] = ':') then
      Mem := Mem + PathDelim;
    // No LocalPathIsDirectory pre-check here on purpose: GetFileAttributes
    // is a synchronous Win32 call that can block for a long time on an
    // unresponsive network drive, and this function runs on the UI thread
    // (NavigatePanelToDrive), before ListDirectoryAsync's own background
    // dispatch even starts (uPanelModel.pas.Open) -- selecting such a drive
    // in Change Drive / Ctrl+Left+Right would freeze the window right here,
    // never even reaching Open's own async handling or slow-navigation
    // watchdog. If the remembered folder is gone, the async
    // listing reports "Path not found" the same way any other missing-folder
    // navigation does -- no need to duplicate that check synchronously.
    Exit(PathToFileUri(Mem));
  end;
  Result := PathToFileUri(ARootPath);
end;

procedure SeedPanelDriveDirs(var APanel: TPanelState);
var
  I: Integer;
begin
  for I := 0 to High(APanel.Tabs) do
    RememberPanelDriveDir(APanel.DriveDirs, APanel.Tabs[I].CurrentURI);
end;

function FormatFileDate(const AValue: TDateTime): string;
var
  Y, M, D, H, N, S, MS: Word;
  Y2: Word;
begin
  if AValue <= 0 then
    Exit('');
  DecodeDate(AValue, Y, M, D);
  DecodeTime(AValue, H, N, S, MS);
  Y2 := Y mod 100;
  SetLength(Result, 14);
  Result[1]  := Char(Ord('0') + (D div 10));
  Result[2]  := Char(Ord('0') + (D mod 10));
  Result[3]  := '.';
  Result[4]  := Char(Ord('0') + (M div 10));
  Result[5]  := Char(Ord('0') + (M mod 10));
  Result[6]  := '.';
  Result[7]  := Char(Ord('0') + (Y2 div 10));
  Result[8]  := Char(Ord('0') + (Y2 mod 10));
  Result[9]  := ' ';
  Result[10] := Char(Ord('0') + (H div 10));
  Result[11] := Char(Ord('0') + (H mod 10));
  Result[12] := ':';
  Result[13] := Char(Ord('0') + (N div 10));
  Result[14] := Char(Ord('0') + (N mod 10));
end;

function PathLastSegment(const APath: string): string;
begin
  Result := APath;
  while (Result <> '') and CharInSet(Result[Length(Result)], ['\', '/']) do
    Delete(Result, Length(Result), 1);
  Result := Copy(Result, LastDelimiter('\/:', Result) + 1, MaxInt);
end;

function ParentRowUri(const ADirURI, AWorkspaceReturnUri: string): string;
begin
  if IsFindUri(ADirURI) then
    Exit(FindSessionParentFileUri(ADirURI));
  if AWorkspaceReturnUri <> '' then
    Exit(AWorkspaceReturnUri);
  Result := ParentFileUri(ADirURI);
end;

function PluginRootReturnUri(const ATab: TTab): string;
var
  I, Last: Integer;
begin
  Result := '';
  if not (IsGenericVfsUri(ATab.CurrentURI) or IsWorkspaceUri(ATab.CurrentURI)) or
     not IsVfsUriNavigationRoot(ATab.CurrentURI) then
    Exit;
  if IsWorkspaceUri(ATab.CurrentURI) then
  begin
    if ATab.WorkspaceOriginUri <> '' then
      Exit(ATab.WorkspaceOriginUri);
  end
  else if ATab.WorkspaceBackUri <> '' then
    Exit(ATab.WorkspaceBackUri);
  Last := Min(ATab.HistoryIndex, High(ATab.History));
  for I := Last downto 0 do
    if (ATab.History[I] <> '') and not IsGenericVfsUri(ATab.History[I]) and
       not IsFindUri(ATab.History[I]) and not IsWorkspaceUri(ATab.History[I]) and
       not IsTmpPanelUri(ATab.History[I]) then
      Exit(ATab.History[I]);
end;

function RowsFromVfsItems(const ADirURI: string;
  const AItems: TArray<TVfsEntry>;
  const AWorkspaceReturnUri: string): TPanelRows;
var
  I, Base: Integer;
  ParentURI, ChildURI, NameText, SizeText: string;
  Attr: TVfsEntry;
  ShowParent: Boolean;
begin
  // The Temporary panel is flat; it shows ".." only to return to the place it was opened from.
  ShowParent := (not IsFileUriDriveRoot(ADirURI) or (AWorkspaceReturnUri <> '')) and
    ((AWorkspaceReturnUri <> '') or not IsTmpPanelUri(ADirURI));
  if ShowParent then
  begin
    ParentURI := ParentRowUri(ADirURI, AWorkspaceReturnUri);
    if ParentURI = '' then
    begin
      SetLength(Result, Length(AItems));
      Base := 0;
    end
    else
    begin
      SetLength(Result, Length(AItems) + 1);
      Result[0] := MakePanelRow('..', True, -1, '<UP>', '', ParentURI, True);
      Base := 1;
    end;
  end
  else
  begin
    SetLength(Result, Length(AItems));
    Base := 0;
  end;
  for I := 0 to High(AItems) do
  begin
    Attr := AItems[I];
    if Attr.TargetURI <> '' then
      ChildURI := Attr.TargetURI
    else
      ChildURI := JoinFileUri(ADirURI, Attr.Name);
    if Attr.IsDirectory then
    begin
      NameText := Attr.Name + '/';
      if Attr.IsLink and PlatformPosixPaths then
        SizeText := '<LINK>'
      else if Attr.IsLink then
        SizeText := '<JUNC>'
      else
        SizeText := '<DIR>';
    end
    else
    begin
      if Attr.DisplayText <> '' then
        NameText := Attr.DisplayText
      else
        NameText := Attr.Name;
      if Attr.IsLink then
        SizeText := '<LINK>'
      else
        SizeText := FormatSizeShort(Attr.Size);
    end;
    Result[Base + I] := MakePanelRowFromEntry(Attr, NameText, SizeText, ChildURI);
    if IsTmpPanelUri(ADirURI) and SameText(Copy(ChildURI, 1, 5), 'file:') then
      Result[Base + I].DirText := ExcludeTrailingPathDelimiter(
        ExtractFilePath(ExcludeTrailingPathDelimiter(FileUriToPath(ChildURI))));
  end;
end;

function LoadingRows: TPanelRows;
begin
  SetLength(Result, 1);
  Result[0] := MakePanelRow(T('ui.panel.reading', 'Reading...'), False, -1, '', '', '', False);
end;

function ErrorRows(const ADirURI, AMessage: string;
  const AWorkspaceReturnUri: string): TPanelRows;
var
  Msg: string;
  ParentURI: string;
  ShowParent: Boolean;
begin
  Msg := AMessage;
  if Msg = '' then
    Msg := 'Error';
  // Always keep ".." so the user can leave Access denied / missing folders.
  ShowParent := ((ADirURI <> '') and not IsFileUriDriveRoot(ADirURI)) or
    (AWorkspaceReturnUri <> '');
  if ShowParent then
  begin
    ParentURI := ParentRowUri(ADirURI, AWorkspaceReturnUri);
    if ParentURI = '' then
    begin
      SetLength(Result, 1);
      Result[0] := MakePanelRow(Msg, False, -1, '', '', '', False);
    end
    else
    begin
      SetLength(Result, 2);
      Result[0] := MakePanelRow('..', True, -1, '<UP>', '', ParentURI, True);
      Result[1] := MakePanelRow(Msg, False, -1, '', '', '', False);
    end;
  end
  else
  begin
    SetLength(Result, 1);
    Result[0] := MakePanelRow(Msg, False, -1, '', '', '', False);
  end;
end;

function TabIsSelected(const ATab: TTab; const AURI: string): Boolean;
begin
  // Drawing already keeps these keys. Comparing the URI with every selected
  // one stalls the start of a Shift gesture once the selection is large.
  Result := SelectionKeysHas(TabSelectionKeys(ATab), AURI);
end;

function SortedKeysHas(const AKeys: TArray<string>; const AKey: string): Boolean;
var
  Lo, Hi, Mid, C: Integer;
begin
  Lo := 0;
  Hi := High(AKeys);
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) shr 1;
    C := CompareStr(AKeys[Mid], AKey);
    if C = 0 then
      Exit(True);
    if C < 0 then
      Lo := Mid + 1
    else
      Hi := Mid - 1;
  end;
  Result := False;
end;

function SortKeys(const AKeys: TArray<string>): TArray<string>;
begin
  Result := AKeys;
  TArray.Sort<string>(Result, TComparer<string>.Construct(
    function(const L, R: string): Integer
    begin
      Result := CompareStr(L, R);
    end));
end;

type
  TSelectionKeysCacheEntry = record
    // A private copy of the selection the keys were built from. Strings are
    // immutable, so equal string pointers mean equal contents; the copy keeps
    // them alive, so an address cannot be reused by another string.
    Source: TArray<string>;
    Keys: TArray<string>;
  end;

var
  GSelectionKeysCache: array[0..3] of TSelectionKeysCacheEntry;
  GSelectionKeysNext: Integer;
  GSelectionKeysLock: TObject;

function SameSelectionStrings(const A, B: TArray<string>): Boolean;
var
  I: Integer;
begin
  if Length(A) <> Length(B) then
    Exit(False);
  for I := 0 to High(A) do
    if Pointer(A[I]) <> Pointer(B[I]) then
      Exit(False);
  Result := True;
end;

procedure RememberSelectionKeys(const ASource, AKeys: TArray<string>);
begin
  if Length(ASource) = 0 then
    Exit;
  TMonitor.Enter(GSelectionKeysLock);
  try
    GSelectionKeysCache[GSelectionKeysNext].Source := Copy(ASource);
    GSelectionKeysCache[GSelectionKeysNext].Keys := AKeys;
    GSelectionKeysNext := (GSelectionKeysNext + 1) mod Length(GSelectionKeysCache);
  finally
    TMonitor.Exit(GSelectionKeysLock);
  end;
end;

// AKeys stays sorted by CompareStr. A second copy of the same key is ignored.
procedure InsertSortedKey(var AKeys: TArray<string>; const AKey: string);
var
  Lo, Hi, Mid, I, At: Integer;
begin
  Lo := 0;
  Hi := Length(AKeys);
  while Lo < Hi do
  begin
    Mid := (Lo + Hi) shr 1;
    if CompareStr(AKeys[Mid], AKey) < 0 then
      Lo := Mid + 1
    else
      Hi := Mid;
  end;
  At := Lo;
  if (At <= High(AKeys)) and (AKeys[At] = AKey) then
    Exit;
  SetLength(AKeys, Length(AKeys) + 1);
  for I := High(AKeys) downto At + 1 do
    AKeys[I] := AKeys[I - 1];
  AKeys[At] := AKey;
end;

procedure DeleteSortedKey(var AKeys: TArray<string>; const AKey: string);
var
  Lo, Hi, Mid, C, I, At: Integer;
begin
  Lo := 0;
  Hi := High(AKeys);
  At := -1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) shr 1;
    C := CompareStr(AKeys[Mid], AKey);
    if C = 0 then
    begin
      At := Mid;
      Break;
    end;
    if C < 0 then
      Lo := Mid + 1
    else
      Hi := Mid - 1;
  end;
  if At < 0 then
    Exit;
  for I := At to High(AKeys) - 1 do
    AKeys[I] := AKeys[I + 1];
  SetLength(AKeys, Length(AKeys) - 1);
end;

// Building the sorted keys of a large selection takes milliseconds and every
// repaint asks for them several times, so the last few results are kept.
function TabSelectionKeys(const ATab: TTab): TArray<string>;
var
  I: Integer;
begin
  if Length(ATab.SelectedURIs) = 0 then
    Exit(nil);
  TMonitor.Enter(GSelectionKeysLock);
  try
    for I := 0 to High(GSelectionKeysCache) do
      if SameSelectionStrings(GSelectionKeysCache[I].Source, ATab.SelectedURIs) then
        Exit(GSelectionKeysCache[I].Keys);
  finally
    TMonitor.Exit(GSelectionKeysLock);
  end;
  SetLength(Result, Length(ATab.SelectedURIs));
  for I := 0 to High(ATab.SelectedURIs) do
    Result[I] := VfsUriKey(ATab.SelectedURIs[I]);
  Result := SortKeys(Result);
  RememberSelectionKeys(ATab.SelectedURIs, Result);
end;

function SelectionKeysHas(const AKeys: TArray<string>; const AURI: string): Boolean;
begin
  Result := (AURI <> '') and (Length(AKeys) > 0) and
    SortedKeysHas(AKeys, VfsUriKey(AURI));
end;

procedure ApplySelectionChange(var ATab: TTab; ADrop, AAdd: TArray<string>);
var
  Kept: TArray<string>;
  I, N: Integer;
begin
  if Length(ADrop) > 0 then
  begin
    ADrop := SortKeys(ADrop);
    SetLength(Kept, Length(ATab.SelectedURIs));
    N := 0;
    for I := 0 to High(ATab.SelectedURIs) do
      if not SortedKeysHas(ADrop, VfsUriKey(ATab.SelectedURIs[I])) then
      begin
        Kept[N] := ATab.SelectedURIs[I];
        Inc(N);
      end;
    SetLength(Kept, N);
    ATab.SelectedURIs := Kept;
  end;
  ATab.SelectedURIs := ATab.SelectedURIs + AAdd;
end;

procedure TabToggleSelectedRange(var ATab: TTab; const ARows: TPanelRows;
  ALo, AHi: Integer);
var
  Keys, Drop, Add: TArray<string>;
  K: string;
  I, DropN, AddN: Integer;
begin
  ALo := Max(ALo, 0);
  AHi := Min(AHi, High(ARows));
  if ALo > AHi then
    Exit;
  Keys := TabSelectionKeys(ATab);
  // One allocation for the whole span. Growing the arrays per row stalls
  // Shift+End on a large folder.
  SetLength(Drop, AHi - ALo + 1);
  SetLength(Add, AHi - ALo + 1);
  DropN := 0;
  AddN := 0;
  for I := ALo to AHi do
  begin
    if ARows[I].IsParent or (ARows[I].URI = '') then
      Continue;
    K := VfsUriKey(ARows[I].URI);
    if SortedKeysHas(Keys, K) then
    begin
      Drop[DropN] := K;
      Inc(DropN);
    end
    else
    begin
      Add[AddN] := ARows[I].URI;
      Inc(AddN);
    end;
  end;
  SetLength(Drop, DropN);
  SetLength(Add, AddN);
  ApplySelectionChange(ATab, Drop, Add);
end;

procedure TabSetSelectedRange(var ATab: TTab; const ARows: TPanelRows;
  ALo, AHi: Integer; ASelected: Boolean);
var
  Keys, Drop, Add: TArray<string>;
  K: string;
  I, DropN, AddN: Integer;
begin
  ALo := Max(ALo, 0);
  AHi := Min(AHi, High(ARows));
  if ALo > AHi then
    Exit;
  Keys := TabSelectionKeys(ATab);
  SetLength(Drop, AHi - ALo + 1);
  SetLength(Add, AHi - ALo + 1);
  DropN := 0;
  AddN := 0;
  for I := ALo to AHi do
  begin
    if ARows[I].IsParent or (ARows[I].URI = '') then
      Continue;
    K := VfsUriKey(ARows[I].URI);
    if SortedKeysHas(Keys, K) then
    begin
      if not ASelected then
      begin
        Drop[DropN] := K;
        Inc(DropN);
      end;
    end
    else if ASelected then
    begin
      Add[AddN] := ARows[I].URI;
      Inc(AddN);
    end;
  end;
  SetLength(Drop, DropN);
  SetLength(Add, AddN);
  ApplySelectionChange(ATab, Drop, Add);
end;

procedure TabClearSelection(var ATab: TTab);
begin
  if Length(ATab.SelectedURIs) > 0 then
    ATab.PrevSelectedURIs := ATab.SelectedURIs;
  SetLength(ATab.SelectedURIs, 0);
end;

procedure TabRestoreSelection(var ATab: TTab);
var
  Current: TArray<string>;
begin
  Current := ATab.SelectedURIs;
  ATab.SelectedURIs := ATab.PrevSelectedURIs;
  ATab.PrevSelectedURIs := Current;
end;

procedure TabToggleSelected(var ATab: TTab; const AURI: string);
var
  Keys: TArray<string>;
  K: string;
  I, N: Integer;
begin
  if AURI = '' then
    Exit;
  // Membership is the sorted key: comparing the new URI with every selected
  // one, or rebuilding the keys on each repaint, stalls Insert held down a
  // large folder.
  K := VfsUriKey(AURI);
  Keys := TabSelectionKeys(ATab);
  if SortedKeysHas(Keys, K) then
  begin
    for I := 0 to High(ATab.SelectedURIs) do
      if SameVfsUri(ATab.SelectedURIs[I], AURI) then
      begin
        N := Length(ATab.SelectedURIs);
        if I < N - 1 then
          ATab.SelectedURIs[I] := ATab.SelectedURIs[N - 1];
        SetLength(ATab.SelectedURIs, N - 1);
        DeleteSortedKey(Keys, K);
        RememberSelectionKeys(ATab.SelectedURIs, Keys);
        Exit;
      end;
    Exit;
  end;
  N := Length(ATab.SelectedURIs);
  SetLength(ATab.SelectedURIs, N + 1);
  ATab.SelectedURIs[N] := AURI;
  InsertSortedKey(Keys, K);
  RememberSelectionKeys(ATab.SelectedURIs, Keys);
end;

procedure TabSetSelected(var ATab: TTab; const AURI: string; ASelected: Boolean);
begin
  if AURI = '' then
    Exit;
  if TabIsSelected(ATab, AURI) = ASelected then
    Exit;
  TabToggleSelected(ATab, AURI);
end;

function PanelRowMaskName(const ARow: TPanelRow): string;
begin
  Result := ARow.Text;
  while (Result <> '') and ((Result[Length(Result)] = '/') or
    (Result[Length(Result)] = '\')) do
    Delete(Result, Length(Result), 1);
end;

function FileNameStem(const AName: string): string;
var
  Ext: string;
begin
  Ext := ExtractFileExt(AName);
  if (Ext <> '') and not SameText(Ext, AName) then
    Result := Copy(AName, 1, Length(AName) - Length(Ext))
  else
    Result := AName;
end;

// Shortens by characters; EllipsizeKeepingExt then accounts for wide ones.
function EllipsizeKeepingExtChars(const AText: string; AMaxLen: Integer): string;
var
  Ext, Stem: string;
  Budget, PrefixLen, SuffixLen: Integer;
begin
  Result := AText;
  if AMaxLen < 1 then
    Exit('');
  if Length(Result) <= AMaxLen then
    Exit;
  if AMaxLen < 4 then
    Exit(Copy(Result, 1, AMaxLen));

  Ext := ExtractFileExt(Result);
  // Dotfiles (".gitignore") and whole-string "extensions" have no stem to keep.
  if (Ext = '') or SameText(Ext, Result) or (Length(Ext) + 4 > AMaxLen) then
  begin
    Budget := AMaxLen - 3;
    SuffixLen := Min(3, Budget div 4);
    PrefixLen := Budget - SuffixLen;
    Result := Copy(Result, 1, PrefixLen) + '...' +
      Copy(Result, Length(Result) - SuffixLen + 1, SuffixLen);
    Exit;
  end;

  Stem := Copy(Result, 1, Length(Result) - Length(Ext));
  Budget := AMaxLen - Length(Ext) - 3;
  if Budget < 1 then
  begin
    // Extension alone with ellipsis - prefer showing the extension.
    Result := Copy('...' + Ext, 1, AMaxLen);
    Exit;
  end;
  // Prefer the start of the stem; keep a short end so the join before the
  // extension stays recognizable (Total Commander / Explorer style).
  SuffixLen := Min(3, Budget div 4);
  if SuffixLen > Length(Stem) then
    SuffixLen := 0;
  PrefixLen := Budget - SuffixLen;
  if PrefixLen + SuffixLen > Length(Stem) then
  begin
    PrefixLen := Length(Stem) - SuffixLen;
    if PrefixLen < 0 then
    begin
      PrefixLen := 0;
      SuffixLen := Min(SuffixLen, Length(Stem));
    end;
  end;
  Result := Copy(Stem, 1, PrefixLen) + '...' +
    Copy(Stem, Length(Stem) - SuffixLen + 1, SuffixLen) + Ext;
end;

function EllipsizeKeepingExt(const AText: string; AMaxLen: Integer): string;
var
  N: Integer;
begin
  Result := EllipsizeKeepingExtChars(AText, AMaxLen);
  // Wide characters take two cells each: shrink the character budget until
  // the shortened text fits the cells.
  N := AMaxLen;
  while (N > 1) and (TextDisplayWidth(Result) > AMaxLen) do
  begin
    Dec(N);
    Result := EllipsizeKeepingExtChars(AText, N);
  end;
end;

// A separator on the last character marks a directory. Treating it as a parent
// would keep an empty name and drop the directory itself.
function LastParentSep(const AText: string): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 1 to Length(AText) - 1 do
    if (AText[I] = '\') or (AText[I] = '/') then
      Result := I;
end;

function TailDisplay(const AText: string; AMaxCols: Integer): string;
var
  I, Used, W: Integer;
begin
  if (AText = '') or (AMaxCols < 1) then
    Exit('');
  Used := 0;
  I := Length(AText);
  while I >= 1 do
  begin
    W := CharDisplayWidth(AText[I]);
    if Used + W > AMaxCols then
      Break;
    Inc(Used, W);
    Dec(I);
  end;
  Result := Copy(AText, I + 1, MaxInt);
end;

function EllipsizeKeepingFileName(const AText: string; AMaxLen: Integer): string;
var
  Sep, FileW, Room: Integer;
  Dir, FileName: string;
begin
  Sep := LastParentSep(AText);
  if Sep = 0 then
    Exit(EllipsizeKeepingExt(AText, AMaxLen));
  if AMaxLen < 1 then
    Exit('');
  if TextDisplayWidth(AText) <= AMaxLen then
    Exit(AText);
  Dir := Copy(AText, 1, Sep);
  FileName := Copy(AText, Sep + 1, MaxInt);
  FileW := TextDisplayWidth(FileName);
  // The name fills the column on its own: the directory cannot take a cell.
  if FileW >= AMaxLen then
    Exit(EllipsizeKeepingExt(FileName, AMaxLen));
  Room := AMaxLen - FileW;
  // '...' is three cells. Fewer than that, and the name is shown alone.
  if Room < 3 then
    Exit(FileName);
  Result := '...' + TailDisplay(Dir, Room - 3) + FileName;
end;

function PanelRowLinkMark(const ARow: TPanelRow): Char;
begin
  if not GMarkLinks or not ARow.IsLink or ARow.IsParent then
    Exit(#0);
  if ARow.IsDirectory then
    Result := '~'
  else
    Result := '@';
end;

function PanelRowDisplayText(const ARow: TPanelRow; AInlineMark: Boolean): string;
var
  Marker: Char;
begin
  Result := ARow.Text;
  if (not GDirSlash) and ARow.IsDirectory and not ARow.IsParent and
     (Result <> '') and (Result[Length(Result)] = '/') then
    SetLength(Result, Length(Result) - 1);
  if AInlineMark then
  begin
    Marker := PanelRowLinkMark(ARow);
    if Marker <> #0 then
      Result := Marker + Result;
  end;
end;

function PanelRowIsDirectory(const ARow: TPanelRow): Boolean;
begin
  if ARow.IsParent then
    Exit(False);
  if ARow.IsDirectory then
    Exit(True);
  if SameText(Trim(ARow.SizeText), '<DIR>') then
    Exit(True);
  Result := (ARow.Text <> '') and
    ((ARow.Text[Length(ARow.Text)] = '/') or (ARow.Text[Length(ARow.Text)] = '\'));
end;

function TabRowSelectable(const ARow: TPanelRow; AIncludeFolders: Boolean): Boolean;
begin
  Result := (not ARow.IsParent) and (ARow.URI <> '') and
    (AIncludeFolders or not PanelRowIsDirectory(ARow));
end;

type
  TSelectionOp = (soToggle, soSelect, soUnselect);
  TRowPick = reference to function(const ARow: TPanelRow): Boolean;

// One pass over ARows against the sorted keys of the current selection, then a
// single ApplySelectionChange: O(rows log selected) instead of a linear
// SameVfsUri scan of the selection per row.
procedure ChangeSelectionOfRows(var ATab: TTab; const ARows: TPanelRows;
  AOp: TSelectionOp; const APick: TRowPick);
var
  Keys, Drop, Add: TArray<string>;
  Key: string;
  I, DropN, AddN: Integer;
  Has: Boolean;
begin
  Keys := TabSelectionKeys(ATab);
  SetLength(Drop, Length(ARows));
  SetLength(Add, Length(ARows));
  DropN := 0;
  AddN := 0;
  for I := 0 to High(ARows) do
  begin
    if ARows[I].IsParent or (ARows[I].URI = '') or not APick(ARows[I]) then
      Continue;
    Key := VfsUriKey(ARows[I].URI);
    Has := SortedKeysHas(Keys, Key);
    if Has and (AOp <> soSelect) then
    begin
      Drop[DropN] := Key;
      Inc(DropN);
    end
    else if (not Has) and (AOp <> soUnselect) then
    begin
      Add[AddN] := ARows[I].URI;
      Inc(AddN);
    end;
  end;
  SetLength(Drop, DropN);
  SetLength(Add, AddN);
  ApplySelectionChange(ATab, Drop, Add);
end;

procedure TabSelectByMask(var ATab: TTab; const ARows: TPanelRows;
  const AMask: string; AIncludeFolders: Boolean);
var
  Masks: TNameMaskSet;
begin
  Masks := TNameMaskSet.Create(SplitMasks(AMask));
  try
    // FAR default: Gray+/Gray- do not select folders (Select folders = off).
    ChangeSelectionOfRows(ATab, ARows, soSelect,
      function(const ARow: TPanelRow): Boolean
      begin
        Result := TabRowSelectable(ARow, AIncludeFolders) and
          Masks.Matches(PanelRowMaskName(ARow));
      end);
  finally
    Masks.Free;
  end;
end;

procedure TabUnselectByMask(var ATab: TTab; const ARows: TPanelRows;
  const AMask: string; AIncludeFolders: Boolean);
var
  Masks: TNameMaskSet;
begin
  Masks := TNameMaskSet.Create(SplitMasks(AMask));
  try
    ChangeSelectionOfRows(ATab, ARows, soUnselect,
      function(const ARow: TPanelRow): Boolean
      begin
        Result := TabRowSelectable(ARow, AIncludeFolders) and
          Masks.Matches(PanelRowMaskName(ARow));
      end);
  finally
    Masks.Free;
  end;
end;

procedure TabSelectByNameStem(var ATab: TTab; const ARows: TPanelRows;
  const AStem: string; AUnselect: Boolean; AIncludeFolders: Boolean);
var
  Stem: string;
  Op: TSelectionOp;
begin
  Stem := Trim(AStem);
  if Stem = '' then
    Exit;
  if AUnselect then
    Op := soUnselect
  else
    Op := soSelect;
  ChangeSelectionOfRows(ATab, ARows, Op,
    function(const ARow: TPanelRow): Boolean
    begin
      Result := TabRowSelectable(ARow, AIncludeFolders) and
        SameText(FileNameStem(PanelRowMaskName(ARow)), Stem);
    end);
end;

function TabHasSelectedDirectories(const ATab: TTab;
  const ARows: TPanelRows): Boolean;
begin
  Result := Length(CollectSelectedDirectoryUris(ATab, ARows)) > 0;
end;

function CollectSelectedDirectoryUris(const ATab: TTab;
  const ARows: TPanelRows): TArray<string>;
var
  S, Path, Key, RowUri: string;
  R: TPanelRow;
  Dirs: TDictionary<string, string>;
  Seen: TDictionary<string, Byte>;
  N: Integer;
begin
  SetLength(Result, 0);
  if Length(ATab.SelectedURIs) = 0 then
    Exit;
  // The row key is known once. Matching every selected URI against every row
  // stalls F3 when the selection is large. A URI that is no longer in the
  // panel is still a directory when the path on disk is one.
  Dirs := TDictionary<string, string>.Create;
  Seen := TDictionary<string, Byte>.Create;
  try
    for R in ARows do
    begin
      if R.IsParent or (R.URI = '') then
        Continue;
      Key := VfsUriKey(R.URI);
      Seen.AddOrSetValue(Key, 0);
      if PanelRowIsDirectory(R) and not Dirs.ContainsKey(Key) then
        Dirs.Add(Key, R.URI);
    end;
    SetLength(Result, Length(ATab.SelectedURIs));
    N := 0;
    for S in ATab.SelectedURIs do
    begin
      if S = '' then
        Continue;
      Key := VfsUriKey(S);
      if Dirs.TryGetValue(Key, RowUri) then
      begin
        Result[N] := RowUri;
        Inc(N);
      end
      else if not Seen.ContainsKey(Key) then
      begin
        Path := FileUriToPath(S);
        if (Path <> '') and LocalPathIsDirectory(Path) then
        begin
          Result[N] := S;
          Inc(N);
        end;
      end;
    end;
    SetLength(Result, N);
  finally
    Seen.Free;
    Dirs.Free;
  end;
end;

procedure TabInvertSelection(var ATab: TTab; const ARows: TPanelRows;
  AIncludeFolders: Boolean);
begin
  ChangeSelectionOfRows(ATab, ARows, soToggle,
    function(const ARow: TPanelRow): Boolean
    begin
      Result := AIncludeFolders or not PanelRowIsDirectory(ARow);
    end);
end;

function TShiftSelectGesture.Continues(const ADir: string;
  AFromIdx: Integer): Boolean;
begin
  Result := Active and (LandIdx = AFromIdx) and (Dir = ADir);
end;

procedure TShiftSelectGesture.Start(const ADir: string; AMark: Boolean);
begin
  Active := True;
  Mark := AMark;
  Dir := ADir;
  LandIdx := -1;
end;

procedure TShiftSelectGesture.Land(AIdx: Integer);
begin
  LandIdx := AIdx;
end;

procedure TShiftSelectGesture.Clear;
begin
  Active := False;
  LandIdx := -1;
  Dir := '';
end;

function ShiftNavInvertRange(AFrom, ATo, ADelta: Integer; AExcludeLanding: Boolean;
  out ALo, AHi: Integer): Boolean;
begin
  ALo := AFrom;
  AHi := AFrom;
  // Unit step (Up/Down): invert leaving row only.
  if Abs(ADelta) <= 1 then
    Exit(True);
  if AExcludeLanding then
  begin
    // Brief Left/Right: [From..To) - include the row before landing.
    if ATo > AFrom then
    begin
      ALo := AFrom;
      AHi := ATo - 1;
    end
    else if ATo < AFrom then
    begin
      ALo := ATo + 1;
      AHi := AFrom;
    end;
  end
  else
  begin
    // Home/End/Pg*: inclusive span.
    if AFrom <= ATo then
    begin
      ALo := AFrom;
      AHi := ATo;
    end
    else
    begin
      ALo := ATo;
      AHi := AFrom;
    end;
  end;
  Result := ALo <= AHi;
end;

initialization
  GSelectionKeysLock := TObject.Create;

finalization
  FreeAndNil(GSelectionKeysLock);

end.

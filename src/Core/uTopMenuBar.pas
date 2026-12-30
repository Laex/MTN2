unit uTopMenuBar;

{***************************************************************************}
{ TUI Top Menu Bar and Dropdown Popup Controller for MTN2 (NDN / FAR style).}
{ Handles F9 / Alt menu bar activation, top-level item selection,           }
{ dropdown overlay rendering, keyboard navigation, and mouse interaction.   }
{***************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.UITypes, System.Math, System.JSON, System.IOUtils,
  System.Generics.Collections, System.TypInfo, System.Character, uResourceAccess,
  uTerminalTypes, uThemeTypes, uThemeDrawing, uDualPanelTypes, uDualPanelOverlays, uStrings,
  uKeymap;

const
  /// <summary>Parent path a plugin menu item uses to land in the Macros menu.</summary>
  cMacrosMenuPath = 'Macros';

type
  TTopMenuAction = (
    tmaNone,
    tmaLeftDrive,
    tmaLeftSort,
    tmaLeftColumnModes,
    tmaLeftInfo,
    tmaLeftShowHidden,
    tmaLeftNewTab,
    tmaLeftCloseTab,
    tmaLeftToggle,
    tmaRightDrive,
    tmaRightSort,
    tmaRightColumnModes,
    tmaRightInfo,
    tmaRightShowHidden,
    tmaRightNewTab,
    tmaRightCloseTab,
    tmaRightToggle,
    tmaFileView,
    tmaFileEdit,
    tmaFileExternalView,
    tmaFileExternalEdit,
    tmaFileCopy,
    tmaFileMove,
    tmaFileRename,
    tmaFileMkDir,
    tmaFileCreateLink,
    tmaFileEditLink,
    tmaFileLinksRelative,
    tmaFileLinksAbsolute,
    tmaFileSetAttributes,
    tmaFileProperties,
    tmaFileShellMenu,
    tmaFileCompare,
    tmaFileRestore,
    tmaFileDelete,
    tmaFileWipe,
    tmaFilePack,
    tmaFileUnpack,
    tmaFileJobList,
    tmaFileSelectMask,
    tmaFileUnselectMask,
    tmaFileSelectByExt,
    tmaFileUnselectByExt,
    tmaFileSelectAll,
    tmaFileUnselectAll,
    tmaFileInvertSelect,
    tmaFileRestoreSelection,
    tmaFileCalcSize,
    tmaFileCopyPath,
    tmaFileCopyName,
    tmaFileRunDetached,
    tmaFileRunInBackground,
    tmaFileRunInNewTab,
    tmaFileNew,
    tmaCmdQuickView,
    tmaCmdFind,
    tmaCmdHistoryBack,
    tmaCmdHistoryForward,
    tmaCmdDriveRoot,
    tmaCmdRefresh,
    tmaCmdSwapPanels,
    tmaCmdEqualPanelWidths,
    tmaCmdSplitLeft,
    tmaCmdSplitRight,
    tmaCmdEqualizeOther,
    tmaCmdEqualizeActive,
    tmaCmdReopenTab,
    tmaCmdClosedTabs,
    tmaCmdClearClosedTabs,
    tmaCmdDuplicateTab,
    tmaCmdNamePanelTab,
    tmaCmdResetPanelTabName,
    tmaCmdColorPanelTab,
    tmaCmdPairedFolders,
    tmaCmdGroupBy,
    tmaCmdUserMenu,
    tmaCmdInsertName,
    tmaCmdInsertPath,
    tmaCmdFocusCmdLine,
    tmaCmdConsoleToggle,
    tmaCmdDirSync,
    tmaCmdCompareFolders,
    tmaCmdJobList,
    tmaCmdNewTerminal,
    tmaCmdSyncConsoleDir,
    tmaCmdConsoleProfile,
    tmaCmdSaveConsoleOutput,
    tmaCmdClearConsole,
    tmaCmdFolderHistory,
    tmaCmdFolderFrecent,
    tmaCmdFileHistory,
    tmaCmdCmdHistory,
    tmaCmdFolderHotlist,
    tmaCmdFolderHotlistAdd,
    tmaCmdWorkspaceLibrary,
    tmaCmdWorkspaceSave,
    tmaCmdFindToWorkspace,
    tmaCmdSshConnections,
    tmaCmdAssociations,
    tmaCmdBranchView,
    tmaCmdLiveFilter,
    tmaCmdTogglePassivePanel,
    tmaCmdRecycleBin,
    tmaCmdNextTab,
    tmaEditCopy,
    tmaEditCut,
    tmaEditPaste,
    tmaEditGotoLine,
    tmaEditFind,
    tmaEditFindReplace,
    tmaEditEncoding,
    tmaEditUndo,
    tmaEditRedo,
    tmaEditToggleMarks,
    tmaEditHexToggle,
    tmaEditSortLines,
    tmaEditSortLinesDesc,
    tmaEditUniqueLines,
    tmaEditReflow,
    tmaEditShiftRight,
    tmaEditShiftLeft,
    tmaEditBookmarkToggle,
    tmaEditBookmarkNext,
    tmaEditBookmarkPrev,
    tmaEditBookmarkList,
    tmaEditAutoIndent,
    tmaEditChangeCase,
    tmaEditAlignLeft,
    tmaEditAlignCenter,
    tmaEditAlignRight,
    tmaEditSoftWrap,
    tmaEditAutoWrap,
    tmaEditIncSearch,
    tmaEditDrawLines,
    tmaOptReloadKeymap,
    tmaOptShowPlugins,
    tmaOptColorCoding,
    tmaOptKeymap,
    tmaOptTheme,
    tmaOptColumnsConfig,
    tmaOptMaskGroups,
    tmaOptDisplay,
    tmaOptInterface,
    tmaOptExternalTools,
    tmaOptConsoleOptions,
    tmaOptEnvironment,
    tmaOptToggleMouse,
    tmaOptSaveSettings,
    tmaOptExportSettings,
    tmaOptImportSettings,
    tmaOptNamedProfile,
    tmaOptConfigLocation,
    tmaOptMarkdownColors,
    tmaOptZoomIn,
    tmaOptZoomOut,
    tmaOptResetZoom,
    tmaOptRestoreHiddenDialogs,
    tmaCmdPalette,
    tmaHelpContents,
    tmaHelpFeatures,
    tmaHelpAbout,
    tmaHelpUpdates,
    tmaQuit
  );

  TSubmenuItem = record
    Children: TArray<TSubmenuItem>;
    Caption: string;
    HotChar: Char;
    HotPos: Integer; // 1-indexed position in Caption; 0 = not highlighted
    Shortcut: string;
    /// <summary>Extra words the command palette finds the item by (menu.json
    /// "aliases", comma separated, English).</summary>
    Aliases: string;
    /// <summary>One-line explanation of the command shown in the command
    /// palette (menu.json "hint", English); a language's string table can
    /// replace it with 'menu.hint.<action name>'.</summary>
    Hint: string;
    Action: TTopMenuAction;
    IsSeparator: Boolean;
    /// <summary>Plugin-supplied items dispatch through PluginOnClick instead
    /// of the closed TTopMenuAction enum (see uMenuRegistry.pas). Empty
    /// PluginId = not a plugin item (built-in, from menu.json/RCDATA).</summary>
    IsPluginItem: Boolean;
    PluginId: string;
    /// <summary>The id the plugin registered the item under; the command palette
    /// compares it with the plugin's command ids.</summary>
    PluginItemId: string;
    PluginOnClick: TProc;
    /// <summary>1-based number of the plugin's group in the Plugins menu; the
    /// submenu colors a column at the right edge of the rows by it. 0 = none.</summary>
    PluginGroup: Integer;
    /// <summary>Priority the plugin gave the item (orders it and splits the Macros menu).</summary>
    PluginPriority: Integer;
    /// <summary>A plugin item the plugin greyed out.</summary>
    PluginDisabled: Boolean;
    /// <summary>On a separator: the name drawn in the gap of the line (the
    /// plugin whose items follow); empty = a plain line.</summary>
    SeparatorTitle: string;
  end;

  TPluginMenuItemDesc = record
    PluginId: string;
    ItemId: string;
    /// <summary>Caption of the plugin's submenu.</summary>
    PluginTitle: string;
    ParentTitle: string;
    Caption: string;
    OnClick: TProc;
    Priority: Integer;
    /// <summary>Keys shown at the right of the item ('' = none).</summary>
    Shortcut: string;
    /// <summary>Greyed out: shown but cannot be chosen.</summary>
    Disabled: Boolean;
    Hidden: Boolean;
    /// <summary>Unavailable in this context. The Plugins menu keeps the
    /// command in place while other menus omit it.</summary>
    ContextBlocked: Boolean;
  end;

  TTopMenuCategory = record
    Title: string;
    /// <summary>Untranslated title; plugins name their parent menu by it.
    /// Empty means Title is already the key.</summary>
    Key: string;
    /// <summary>The Plugins menu the controller adds while plugins have items;
    /// it is not part of menu.json.</summary>
    IsPluginsMenu: Boolean;
    HotChar: Char;
    HotPos: Integer; // 1-indexed position in Title
    Items: TArray<TSubmenuItem>;
  end;

  TTopMenuExecuteEvent = reference to procedure(AAction: TTopMenuAction);
  TTopMenuEnabledFn = reference to function(AAction: TTopMenuAction): Boolean;

  TMenuLevel = record
    Index, Top, Visible: Integer;
    Bounds: TRectI;
  end;

  TTopMenuController = class
  private
    FTheme: IThemeRenderer;
    FOnInvalidate: TProc;
    FOnExecuteAction: TTopMenuExecuteEvent;
    FOnIsActionChecked: TTopMenuEnabledFn;
    FOnIsActionEnabled: TTopMenuEnabledFn;
    FActive: Boolean;
    FSubmenuOpen: Boolean;
    FCategoryIndex: Integer;
    FLevel: TMenuLevel;
    FParents: TArray<TMenuLevel>;
    FCategories: TArray<TTopMenuCategory>;
    /// <summary>The submenu is outlined with cell edges: the sides are lines on the
    /// item cells and the row under the last item is blank, like the title row.</summary>
    FSubmenuEdge: Boolean;
    FOnIsRightPanelActive: TFunc<Boolean>;
    /// <summary>The left button went down on a menu title or an item and is still held:
    /// letting go over an item runs it.</summary>
    FBarPressed: Boolean;
    FPluginItems: TArray<TPluginMenuItemDesc>;
    FOnBeforeOpen: TProc;
    /// <summary>The built-in menus as loaded; FCategories is built from them with
    /// the items OnIsActionVisible leaves out dropped and the plugin items added.</summary>
    FBuiltIn: TArray<TTopMenuCategory>;
    FOnIsActionVisible: TTopMenuEnabledFn;
    /// <summary>The plugin items (and the Plugins menu) were added to FCategories.</summary>
    FPluginsApplied: Boolean;
    /// <summary>Width of the bar as last drawn or laid out (0 = not known yet);
    /// clicks are matched against the titles as they were drawn.</summary>
    FBarWidth: Integer;
    function VisibleBuiltIn: TArray<TTopMenuCategory>;
    /// <summary>Columns around a title: a space on each side when every title
    /// fits in the bar, otherwise one space after it.</summary>
    function TitlePadding: Integer;
    /// <summary>Column of the cell of category AIndex and the cell width.</summary>
    function CategoryLeft(AIndex: Integer): Integer;
    function CategoryWidth(AIndex: Integer): Integer;
    function MenuAt(ADepth: Integer): TTopMenuCategory;
    function CurrentMenu: TTopMenuCategory;
    function OpenChild: Boolean;
    function CloseChild: Boolean;
    function SelectLevelAt(ACol, ARow: Integer; AHover: Boolean): Boolean;
    procedure LayoutSubmenu(AClientWidth, AClientHeight, ADepth: Integer;
      const Cat: TTopMenuCategory; var Level: TMenuLevel);
    procedure DrawLevel(const AGrid: TTerminalGrid; AClientWidth, ADepth: Integer;
      var Level: TMenuLevel);
    function FindHotCategory(AChar: Char): Integer;
    function FindHotSubItem(AChar: Char): Integer;
    procedure ApplyPluginItemsToCategories;
    function IsItemEnabled(const AItem: TSubmenuItem): Boolean;
    procedure ExecuteItem(const AItem: TSubmenuItem);
    procedure MoveSubmenuCursor(ADelta: Integer);
    function HandleNavigationKey(AKey: Word): Boolean;
    function HandleMnemonicKey(AKeyChar: Char): Boolean;
    procedure MoveSubmenuToEdge(AFirst: Boolean);
    function SubmenuItemAt(ACol, ARow: Integer): Integer;
    procedure SnapSubmenuToSelectable;
    function HandleTopBarClick(ACol: Integer): Boolean;
    function HandleSubmenuClick(ACol, ARow: Integer): Boolean;
  public
    constructor Create(const ATheme: IThemeRenderer; const AOnInvalidate: TProc;
      const AOnExecuteAction: TTopMenuExecuteEvent);
    procedure SetTheme(const ATheme: IThemeRenderer);

    function LoadMenuFromJson(const AJsonText: string): Boolean;
    function LoadMenuFromFile(const AFilePath: string): Boolean;
    function LoadMenuFromResource(const AResName: string): Boolean;
    /// <summary>Re-resolves the menu from scratch (RCDATA MENU_MAIN, then a
    /// config\menu.json fallback next to the exe, then a hardcoded default)
    /// and reapplies any registered plugin items. Called once from Create;
    /// call again after SetLocale to pick up a locale switch's translated
    /// captions -- the caller is responsible for redrawing afterwards, same
    /// as every other live setting change in this app.</summary>
    procedure BuildMenuStructure;
    /// <summary>'' when AIndex is out of range. For inspecting the parsed
    /// (and, once translated, localized) menu structure -- e.g. tests.</summary>
    function CategoryTitle(AIndex: Integer): string;
    /// <summary>'' when either index is out of range.</summary>
    function CategoryItemCaption(ACategoryIndex, AItemIndex: Integer): string;
    /// <summary>Name drawn in the gap of a separator row ('' = a plain line).</summary>
    function CategorySeparatorTitle(ACategoryIndex, AItemIndex: Integer): string;
    /// <summary>The whole menu as a flat list, for searching it: every item
    /// that is not a separator, with the title of its category.
    /// AAllBuiltIn selects the built-in menu before context filtering.</summary>
    procedure ListItems(const AOnItem: TProc<string, TSubmenuItem>;
      AAllBuiltIn: Boolean = False);
    /// <summary>The item under the cursor of the open submenu; False while no
    /// submenu is open.</summary>
    function CurrentItem(out AItem: TSubmenuItem): Boolean;
    /// <summary>Whether the item can run now (separators never).</summary>
    function CanRunItem(const AItem: TSubmenuItem): Boolean;
    /// <summary>Runs the item as if it was chosen in the open menu; False when
    /// it cannot run now.</summary>
    function RunItem(const AItem: TSubmenuItem): Boolean;

    /// <summary>Replaces all plugin-registered menu items with AItems (each
    /// inserted into the category matching ParentTitle, sorted by Priority)
    /// and reapplies them to the current menu structure. Called by
    /// uMenuRegistry whenever a plugin registers/unregisters an item.</summary>
    procedure SetPluginMenuItems(const AItems: TArray<TPluginMenuItemDesc>);

    procedure ActivateMenu(ACategoryIndex: Integer = 1; AOpenSubmenu: Boolean = True);
    procedure DeactivateMenu;
    procedure OpenPluginsMenu;
    procedure ToggleMenu;
    /// <summary>The category F9 opens: the menu of the active panel (Left or Right),
    /// as in Far.</summary>
    function PanelCategory: Integer;
    /// <summary>Mouse moved with the button held while the menu is open: the item
    /// under the pointer is selected. True when the selection changed.</summary>
    function HandleMouseMove(ACol, ARow: Integer): Boolean;
    /// <summary>The button went up: a press that began on a menu title or an item and
    /// ends over an item runs that item (also a drag through the menu). True when it
    /// ran something.</summary>
    function HandleMouseUp(ACol, ARow: Integer): Boolean;
    /// <summary>The wheel moves the selection three items (no wrap-around) in the open
    /// submenu; positive ADelta is up. True when a submenu is open.</summary>
    function HandleMouseWheel(ADelta: Integer): Boolean;
    /// <summary>Tells whether the right panel is the active one; read when the menu
    /// is opened from the keyboard.</summary>
    property OnIsRightPanelActive: TFunc<Boolean> read FOnIsRightPanelActive
      write FOnIsRightPanelActive;
    /// <summary>Called when the closed menu is about to open, before the items are
    /// shown: the plugin items can follow the panels there.</summary>
    property OnBeforeOpen: TProc read FOnBeforeOpen write FOnBeforeOpen;
    /// <summary>Whether a built-in item belongs in the menu where the user is now;
    /// read by PrepareForOpen. An item left out takes no room, unlike a greyed one.</summary>
    property OnIsActionVisible: TTopMenuEnabledFn read FOnIsActionVisible
      write FOnIsActionVisible;
    /// <summary>Rebuilds the items for the place the user is in: runs OnBeforeOpen and
    /// applies OnIsActionVisible. The menu and the command palette call it before
    /// they show the items.</summary>
    procedure PrepareForOpen;

    procedure DrawTopBar(const AGrid: TTerminalGrid; AWidth: Integer);
    procedure DrawSubmenu(const AGrid: TTerminalGrid; AClientWidth: Integer);

    function HandleInput(var AKey: Word; AShift: TShiftState; var AKeyChar: Char): Boolean;
    function HandleClick(ACol, ARow: Integer): Boolean;
    /// <summary>First column after the category titles on the menu bar.</summary>
    function LabelsEndCol: Integer;

    property Active: Boolean read FActive;
    property SubmenuOpen: Boolean read FSubmenuOpen;
    property CategoryIndex: Integer read FCategoryIndex;
    property SubmenuIndex: Integer read FLevel.Index;
    property OnIsActionChecked: TTopMenuEnabledFn read FOnIsActionChecked
      write FOnIsActionChecked;
    property OnIsActionEnabled: TTopMenuEnabledFn read FOnIsActionEnabled
      write FOnIsActionEnabled;
  end;

/// <summary>Parses a JSON menu action name (LoadMenuFromJson) back to its
/// TTopMenuAction, or tmaNone if AName is empty, unrecognized, or does not
/// match a member's exact case.</summary>
function StringToTopMenuAction(const AName: string): TTopMenuAction;

/// <summary>True for a lone Alt release (no key / char) that activates the
/// menu when it is closed. Alt+letter is left for quick search.</summary>
function TopMenuAltReleaseActivates(AKey: Word; AKeyChar: Char;
  AShift: TShiftState): Boolean;

/// <summary>True for Esc or a second Alt release that closes an open menu.</summary>
function TopMenuActiveDismisses(AKey: Word; AKeyChar: Char;
  AShift: TShiftState): Boolean;

/// <summary>Inner-width separator row text, optionally with a centered title
/// gap ("─ Name ─────").</summary>
function SubmenuSeparatorLine(const ATitle: string; AInnerW: Integer): string;

/// <summary>Padded caption plus optional shortcut filling AInnerW cells.</summary>
function SubmenuItemLine(const ACaption, AShortcut: string;
  AInnerW: Integer; AChecked: Boolean = False): string;

/// <summary>Left column and inner width for submenu rows: edge mode uses the
/// full frame width, character-frame mode insets by one cell.</summary>
procedure SubmenuContentLayout(AEdgeMode: Boolean; const ABounds: TRectI;
  out AItemX, AInnerW: Integer);

/// <summary>Idle / selected / disabled colors for one submenu row.</summary>
procedure ResolveSubmenuRowColors(AEnabled, ASelected: Boolean;
  AIdleFg, AIdleBg, ASelFg, ASelBg, ADisabledFg: TAlphaColor;
  out AFg, ABg: TAlphaColor);

/// <summary>True when the scroll-up mark on the top frame should be drawn.</summary>
function SubmenuScrollUpMarkNeeded(ATop: Integer): Boolean;

/// <summary>True when the scroll-down mark on the bottom frame should be drawn.</summary>
function SubmenuScrollDownMarkNeeded(ATop, AVisible, ACount: Integer): Boolean;

/// <summary>True when the mnemonic cell of an enabled item should be painted.</summary>
function SubmenuHotCharVisible(AHotChar: Char; AHotPos: Integer;
  const ACap: string; AEnabled: Boolean): Boolean;

/// <summary>Grid column of the mnemonic letter for a row starting at AItemX.</summary>
function SubmenuHotCharCol(AItemX: Integer; const ACaption: string;
  AHotPos: Integer): Integer;

/// <summary>True when a plugin menu item belongs under the Macros category.</summary>
function IsMacrosMenuParent(const AParentTitle: string): Boolean;

/// <summary>Index of the built-in category (Files, Go, Commands) a plugin item
/// with parent AParentTitle is placed in; -1 when the item goes to the Plugins
/// menu.</summary>
function PluginParentCategoryIndex(const ACategories: TArray<TTopMenuCategory>;
  const AParentTitle: string): Integer;

/// <summary>True when the Plugins category starts a new command group
/// before Desc of APluginId (AGroup is 0 before the first group).</summary>
function ShouldOpenPluginGroup(AGroup: Integer; const ALastPluginId,
  APluginId: string): Boolean;

/// <summary>True when a Macros item of priority >= 100 should be preceded by
/// a separator after lower-priority commands.</summary>
function ShouldInsertMacroPrioritySeparator(APriority: Integer;
  const AItems: TArray<TSubmenuItem>): Boolean;

/// <summary>Index at which to insert the Plugins category: the Options slot,
/// or after the last category when Options is missing.</summary>
function PluginsMenuInsertIndex(const ACategories: TArray<TTopMenuCategory>): Integer;

/// <summary>Plain or titled separator row (AGroup colors plugin bands).</summary>
function MakeSubmenuSeparatorItem(const ATitle: string = '';
  AGroup: Integer = 0): TSubmenuItem;

/// <summary>Plugin command row under the Plugins category.</summary>
function MakePluginActionItem(const ADesc: TPluginMenuItemDesc;
  AGroup: Integer): TSubmenuItem;

/// <summary>Plugin command row under Macros, with mnemonic resolved.</summary>
function MakeMacroActionItem(const ADesc: TPluginMenuItemDesc): TSubmenuItem;

/// <summary>menu.json separator item.</summary>
function ParseMenuJsonSeparatorItem: TSubmenuItem;

/// <summary>menu.json action item: caption translation, mnemonic, action id.</summary>
function ParseMenuJsonActionItem(AItemObj: TJSONObject): TSubmenuItem;

/// <summary>Shortcut text of a menu item: the keys of the keymap action it
/// runs, so a rebound key shows in the menu; menu.json's own "shortcut" text
/// for items with no keymap action (and plugin items).</summary>
function TopMenuItemShortcut(const AItem: TSubmenuItem): string;
/// <summary>The keymap action (built-in command) a menu item runs; kaNone for
/// items with no keymap action.</summary>
function TopMenuKeymapAction(AAction: TTopMenuAction): TKeymapAction;

implementation

uses
  uPlatformInfo, uDisplaySettings,
  uInputLine, uCharWidth;

/// <summary>The keymap action a menu item runs, whose keys it shows as its
/// shortcut; kaNone for items with no keymap action (their menu.json
/// "shortcut" text is shown as is).</summary>
function TopMenuKeymapAction(AAction: TTopMenuAction): TKeymapAction;
begin
  case AAction of
    tmaLeftDrive:
      Result := kaDriveLeft;
    tmaRightDrive:
      Result := kaDriveRight;
    tmaLeftSort, tmaRightSort:
      Result := kaSortMenu;
    tmaLeftColumnModes, tmaRightColumnModes:
      Result := kaColumnMode;
    tmaLeftInfo, tmaRightInfo:
      Result := kaInfoPanel;
    tmaLeftShowHidden, tmaRightShowHidden:
      Result := kaToggleHidden;
    tmaLeftNewTab, tmaRightNewTab:
      Result := kaNewTab;
    tmaLeftCloseTab, tmaRightCloseTab:
      Result := kaCloseTab;
    tmaLeftToggle:
      Result := kaTogglePanelLeft;
    tmaRightToggle:
      Result := kaTogglePanelRight;
    tmaFileView, tmaFileCalcSize:
      Result := kaView;
    tmaFileEdit:
      Result := kaEdit;
    tmaFileExternalView:
      Result := kaExternalView;
    tmaFileExternalEdit:
      Result := kaExternalEdit;
    tmaFileCopy:
      Result := kaCopy;
    tmaFileMove:
      Result := kaMove;
    tmaFileRename:
      Result := kaRename;
    tmaFileMkDir:
      Result := kaMkDir;
    tmaFileCreateLink:
      Result := kaCreateLink;
    tmaFileEditLink:
      Result := kaEditLink;
    tmaFileLinksRelative:
      Result := kaLinksRelative;
    tmaFileLinksAbsolute:
      Result := kaLinksAbsolute;
    tmaFileSetAttributes:
      Result := kaSetAttributes;
    tmaFileProperties:
      Result := kaProperties;
    tmaFileShellMenu:
      Result := kaShellContextMenu;
    tmaFileCompare:
      Result := kaCompareFiles;
    tmaFileRestore:
      Result := kaRestore;
    tmaFileDelete:
      Result := kaDelete;
    tmaFileWipe:
      Result := kaWipe;
    tmaFilePack:
      Result := kaPack;
    tmaFileUnpack:
      Result := kaUnpack;
    tmaFileJobList, tmaCmdJobList:
      Result := kaJobList;
    tmaFileSelectMask:
      Result := kaSelectByMask;
    tmaFileUnselectMask:
      Result := kaUnselectByMask;
    tmaFileSelectAll:
      Result := kaSelectAll;
    tmaFileUnselectAll:
      Result := kaUnselectAll;
    tmaFileRestoreSelection:
      Result := kaRestoreSelection;
    tmaCmdTogglePassivePanel:
      Result := kaTogglePassivePanel;
    tmaFileInvertSelect:
      Result := kaInvertSelection;
    tmaFileCopyPath:
      Result := kaCopyFullPath;
    tmaFileCopyName:
      Result := kaCopyItemName;
    tmaFileRunDetached:
      Result := kaRunDetached;
    tmaFileRunInBackground:
      Result := kaRunInBackground;
    tmaFileRunInNewTab:
      Result := kaRunInNewTab;
    tmaFileNew:
      Result := kaNewFile;
    tmaCmdQuickView:
      Result := kaQuickView;
    tmaCmdFind:
      Result := kaFind;
    tmaCmdHistoryBack:
      Result := kaHistoryBack;
    tmaCmdHistoryForward:
      Result := kaHistoryForward;
    tmaCmdDriveRoot:
      Result := kaDriveRoot;
    tmaCmdRefresh:
      Result := kaRefresh;
    tmaCmdSwapPanels:
      Result := kaSwapPanels;
    tmaCmdEqualPanelWidths:
      Result := kaEqualPanelWidths;
    tmaCmdSplitLeft:
      Result := kaSplitLeft;
    tmaCmdSplitRight:
      Result := kaSplitRight;
    tmaCmdEqualizeOther:
      Result := kaEqualizeOtherPanel;
    tmaCmdEqualizeActive:
      Result := kaEqualizeActivePanel;
    tmaCmdReopenTab: Result := kaReopenTab;
    tmaCmdClosedTabs: Result := kaClosedTabs;
    tmaCmdClearClosedTabs: Result := kaClearClosedTabs;
    tmaCmdDuplicateTab: Result := kaDuplicateTab;
    tmaOptNamedProfile: Result := kaNamedProfile;
    tmaCmdNamePanelTab: Result := kaNamePanelTab;
    tmaCmdResetPanelTabName: Result := kaResetPanelTabName;
    tmaCmdColorPanelTab: Result := kaColorPanelTab;
    tmaCmdPairedFolders:
      Result := kaPairedFolders;
    tmaCmdGroupBy:
      Result := kaGroupBy;
    tmaCmdUserMenu:
      Result := kaUserMenu;
    tmaCmdInsertName:
      Result := kaInsertItemName;
    tmaCmdInsertPath:
      Result := kaInsertItemPath;
    tmaCmdFocusCmdLine:
      Result := kaFocusCmdLine;
    tmaCmdConsoleToggle:
      Result := kaAppConsoleToggle;
    tmaCmdDirSync:
      Result := kaDirSync;
    tmaCmdCompareFolders:
      Result := kaCompareFolders;
    tmaCmdNewTerminal:
      Result := kaNewTerminal;
    tmaCmdSyncConsoleDir:
      Result := kaSyncConsoleDir;
    tmaCmdConsoleProfile:
      Result := kaSelectConsoleProfile;
    tmaCmdFolderHistory:
      Result := kaFolderHistory;
    tmaCmdFolderFrecent:
      Result := kaFolderFrecent;
    tmaCmdFileHistory:
      Result := kaFileHistory;
    tmaCmdCmdHistory:
      Result := kaCmdHistory;
    tmaCmdFolderHotlist:
      Result := kaFolderHotlist;
    tmaCmdFolderHotlistAdd:
      Result := kaFolderHotlistAdd;
    tmaCmdWorkspaceLibrary:
      Result := kaWorkspaceLibrary;
    tmaCmdWorkspaceSave:
      Result := kaWorkspaceSave;
    tmaCmdFindToWorkspace:
      Result := kaFindToWorkspace;
    tmaCmdSshConnections:
      Result := kaSshConnections;
    tmaCmdAssociations:
      Result := kaAssociations;
    tmaCmdBranchView:
      Result := kaBranchView;
    tmaCmdLiveFilter:
      Result := kaLiveFilter;
    tmaCmdRecycleBin:
      Result := kaRecycleBin;
    tmaCmdNextTab:
      Result := kaNextTab;
    tmaEditCopy:
      Result := kaEditCopy;
    tmaEditCut:
      Result := kaEditCut;
    tmaEditPaste:
      Result := kaEditPaste;
    tmaEditGotoLine:
      Result := kaDocGotoLine;
    tmaEditFind:
      Result := kaDocFind;
    tmaEditFindReplace:
      Result := kaEditorReplace;
    tmaEditEncoding:
      Result := kaDocEncoding;
    tmaEditUndo:
      Result := kaEditorUndo;
    tmaEditRedo:
      Result := kaEditorRedo;
    tmaEditToggleMarks:
      Result := kaEditorToggleMarks;
    tmaEditHexToggle:
      Result := kaDocHex;
    tmaEditSortLines:
      Result := kaEditorSortLines;
    tmaEditSortLinesDesc:
      Result := kaEditorSortLinesDesc;
    tmaEditUniqueLines:
      Result := kaEditorUniqueLines;
    tmaEditReflow:
      Result := kaEditorReflow;
    tmaEditShiftRight:
      Result := kaEditorShiftRight;
    tmaEditShiftLeft:
      Result := kaEditorShiftLeft;
    tmaEditBookmarkToggle:
      Result := kaEditorBookmarkToggle;
    tmaEditBookmarkNext:
      Result := kaEditorBookmarkNext;
    tmaEditBookmarkPrev:
      Result := kaEditorBookmarkPrev;
    tmaEditBookmarkList:
      Result := kaEditorBookmarkList;
    tmaEditAutoIndent:
      Result := kaEditorAutoIndent;
    tmaEditChangeCase:
      Result := kaEditorChangeCase;
    tmaEditAlignLeft:
      Result := kaEditorAlignLeft;
    tmaEditAlignCenter:
      Result := kaEditorAlignCenter;
    tmaEditAlignRight:
      Result := kaEditorAlignRight;
    tmaEditSoftWrap:
      Result := kaEditorSoftWrap;
    tmaEditAutoWrap:
      Result := kaEditorAutoWrap;
    tmaEditIncSearch:
      Result := kaEditorIncSearch;
    tmaEditDrawLines:
      Result := kaEditorDrawLines;
    tmaOptReloadKeymap:
      Result := kaReloadKeymap;
    tmaOptToggleMouse:
      Result := kaToggleMouse;
    tmaOptResetZoom:
      Result := kaZoomReset;
    tmaCmdPalette:
      Result := kaCommandPalette;
    tmaHelpContents:
      Result := kaHelp;
    tmaQuit:
      Result := kaQuit;
  else
    Result := kaNone;
  end;
end;

function TopMenuItemShortcut(const AItem: TSubmenuItem): string;
var
  Act: TKeymapAction;
begin
  if Length(AItem.Children) > 0 then
    Exit(#$25BA);
  Act := kaNone;
  if not AItem.IsPluginItem then
    Act := TopMenuKeymapAction(AItem.Action);
  if Act = kaNone then
    Result := AItem.Shortcut
  else
    Result := KeymapShortcutText(ActiveKeymap, Act);
end;

const
  // Submenu (F9 dropdown) idle-row hotkey - dark red on the theme's own
  // dialog body. Fixed, not theme-driven: FAR/NDN's dropdown always looked
  // like this. The selected row still uses
  // the theme's own accent (see DrawSubmenu) since that already matched the
  // historical yellow-on-blue look before themes existed.
  cSubmenuHotFg = cMenuHotKeyFg;
  cSubmenuDisabledFg = TAlphaColor($FF808080);

// Band colors of the plugin groups in the Plugins menu, mid-tone so they stand
// out on both light and dark menu bodies.
function PluginGroupColor(AGroup: Integer): TAlphaColor;
const
  cColors: array[0..5] of TAlphaColor = (
    TAlphaColor($FF2E86C1), TAlphaColor($FF28A745), TAlphaColor($FFD68910),
    TAlphaColor($FF8E44AD), TAlphaColor($FFCB4335), TAlphaColor($FF17A2B8));
begin
  Result := cColors[(AGroup - 1) mod Length(cColors)];
end;

// System.UpCase only folds a..z; a translated mnemonic can be any letter.
function HotUpper(AChar: Char): Char;
begin
  Result := AChar.ToUpper;
end;

// Mnemonic lookup order for a typed char: the exact letter first, then the
// same key on the other layout (#0 if none - callers skip it).
function HotCandidates(AChar: Char): TArray<Char>;
begin
  Result := [HotUpper(AChar), TextKeyLayoutAlternate(AChar)];
end;

constructor TTopMenuController.Create(const ATheme: IThemeRenderer;
  const AOnInvalidate: TProc; const AOnExecuteAction: TTopMenuExecuteEvent);
begin
  inherited Create;
  FTheme := ATheme;
  FOnInvalidate := AOnInvalidate;
  FOnExecuteAction := AOnExecuteAction;
  FActive := False;
  FSubmenuOpen := False;
  FCategoryIndex := 1;
  FLevel.Index := 0;
  BuildMenuStructure;
end;

procedure TTopMenuController.SetTheme(const ATheme: IThemeRenderer);
begin
  FTheme := ATheme;
end;

function TTopMenuController.CategoryTitle(AIndex: Integer): string;
begin
  Result := '';
  if (AIndex >= 0) and (AIndex <= High(FCategories)) then
    Result := FCategories[AIndex].Title;
end;

function TTopMenuController.CategorySeparatorTitle(ACategoryIndex, AItemIndex: Integer): string;
begin
  Result := '';
  if (ACategoryIndex < 0) or (ACategoryIndex > High(FCategories)) then
    Exit;
  if (AItemIndex < 0) or (AItemIndex > High(FCategories[ACategoryIndex].Items)) then
    Exit;
  Result := FCategories[ACategoryIndex].Items[AItemIndex].SeparatorTitle;
end;

function TTopMenuController.CategoryItemCaption(ACategoryIndex, AItemIndex: Integer): string;
begin
  Result := '';
  if (ACategoryIndex < 0) or (ACategoryIndex > High(FCategories)) then
    Exit;
  if (AItemIndex < 0) or (AItemIndex > High(FCategories[ACategoryIndex].Items)) then
    Exit;
  Result := FCategories[ACategoryIndex].Items[AItemIndex].Caption;
end;

procedure TTopMenuController.ListItems(const AOnItem: TProc<string, TSubmenuItem>;
  AAllBuiltIn: Boolean);
var
  Categories: TArray<TTopMenuCategory>;
  Cat: TTopMenuCategory;

  procedure Visit(const ATitle: string; const AItems: TArray<TSubmenuItem>);
  var
    Item: TSubmenuItem;
  begin
    for Item in AItems do
      if Length(Item.Children) > 0 then
        Visit(ATitle + ' / ' + Item.Caption, Item.Children)
      else if not Item.IsSeparator then
        AOnItem(ATitle, Item);
  end;

begin
  if AAllBuiltIn then
    Categories := FBuiltIn
  else
    Categories := FCategories;
  for Cat in Categories do
    Visit(Cat.Title, Cat.Items);
end;

function TTopMenuController.CurrentItem(out AItem: TSubmenuItem): Boolean;
begin
  Result := False;
  if not (FActive and FSubmenuOpen) or (FCategoryIndex < 0) or (FCategoryIndex > High(FCategories)) then
    Exit;
  if (FLevel.Index < 0) or (FLevel.Index > High(CurrentMenu.Items)) then
    Exit;
  AItem := CurrentMenu.Items[FLevel.Index];
  Result := not AItem.IsSeparator;
end;

function TTopMenuController.CanRunItem(const AItem: TSubmenuItem): Boolean;
begin
  Result := IsItemEnabled(AItem);
end;

function TTopMenuController.RunItem(const AItem: TSubmenuItem): Boolean;
begin
  Result := IsItemEnabled(AItem);
  if Result then
    ExecuteItem(AItem);
end;

// Every TTopMenuAction member's Delphi identifier is also its JSON menu
// action string (see the enum declaration above), so this is RTTI name
// lookup rather than 90-odd hand-maintained comparisons that could drift
// out of sync with the enum. GetEnumValue itself is case-insensitive; the
// GetEnumName round-trip requires the exact case, so an unrecognized or
// wrongly-cased name falls back to tmaNone.
function StringToTopMenuAction(const AName: string): TTopMenuAction;
var
  V: Integer;
begin
  V := GetEnumValue(TypeInfo(TTopMenuAction), AName);
  if (V < 0) or (GetEnumName(TypeInfo(TTopMenuAction), V) <> AName) then
    Exit(tmaNone);
  Result := TTopMenuAction(V);
end;

function TopMenuAltReleaseActivates(AKey: Word; AKeyChar: Char;
  AShift: TShiftState): Boolean;
begin
  Result := (ssAlt in AShift) and (AKey = 0) and (AKeyChar = #0);
end;

function TopMenuActiveDismisses(AKey: Word; AKeyChar: Char;
  AShift: TShiftState): Boolean;
begin
  Result := (AKey = vkEscape) or TopMenuAltReleaseActivates(AKey, AKeyChar, AShift);
end;

function SubmenuSeparatorLine(const ATitle: string; AInnerW: Integer): string;
var
  Cap: string;
begin
  if AInnerW <= 0 then
    Exit('');
  Result := StringOfChar(#$2500, AInnerW); // ─
  if ATitle = '' then
    Exit;
  Cap := ' ' + ATitle + ' ';
  if TextDisplayWidth(Cap) > AInnerW - 2 then
    Cap := Copy(Cap, 1, TextFitChars(Cap, AInnerW - 2));
  Result := #$2500 + Cap + StringOfChar(#$2500, AInnerW - 1 - TextDisplayWidth(Cap));
end;

function SubmenuItemLine(const ACaption, AShortcut: string;
  AInnerW: Integer; AChecked: Boolean): string;
var
  CapW: Integer;
  Text: string;
begin
  if AInnerW <= 0 then
    Exit('');
  CapW := AInnerW - 2;
  if AShortcut <> '' then
    CapW := Max(CapW - Length(AShortcut) - 1, 4);
  Text := ACaption;
  if TextDisplayWidth(Text) > CapW then
    Text := Copy(Text, 1, TextFitChars(Text, CapW));
  while TextDisplayWidth(Text) < CapW do
    Text := Text + ' ';
  Result := ' ' + Text;
  if AChecked then
    Result[1] := #$2713;
  if AShortcut <> '' then
    Result := Result + ' ' + AShortcut;
  while TextDisplayWidth(Result) < AInnerW do
    Result := Result + ' ';
end;

procedure SubmenuContentLayout(AEdgeMode: Boolean; const ABounds: TRectI;
  out AItemX, AInnerW: Integer);
begin
  if AEdgeMode then
  begin
    AItemX := ABounds.Left;
    AInnerW := ABounds.Width;
  end
  else
  begin
    AItemX := ABounds.Left + 1;
    AInnerW := ABounds.Width - 2;
  end;
end;

procedure ResolveSubmenuRowColors(AEnabled, ASelected: Boolean;
  AIdleFg, AIdleBg, ASelFg, ASelBg, ADisabledFg: TAlphaColor;
  out AFg, ABg: TAlphaColor);
begin
  if not AEnabled then
  begin
    AFg := ADisabledFg;
    ABg := AIdleBg;
  end
  else if ASelected then
  begin
    AFg := ASelFg;
    ABg := ASelBg;
  end
  else
  begin
    AFg := AIdleFg;
    ABg := AIdleBg;
  end;
end;

function SubmenuScrollUpMarkNeeded(ATop: Integer): Boolean;
begin
  Result := ATop > 0;
end;

function SubmenuScrollDownMarkNeeded(ATop, AVisible, ACount: Integer): Boolean;
begin
  Result := ATop + AVisible < ACount;
end;

function SubmenuHotCharVisible(AHotChar: Char; AHotPos: Integer;
  const ACap: string; AEnabled: Boolean): Boolean;
begin
  Result := AEnabled and (AHotChar <> #0) and (AHotPos > 0) and
    (AHotPos <= Length(ACap));
end;

function SubmenuHotCharCol(AItemX: Integer; const ACaption: string;
  AHotPos: Integer): Integer;
begin
  Result := AItemX + 1 + TextDisplayWidth(Copy(ACaption, 1, AHotPos - 1));
end;

function IsMacrosMenuParent(const AParentTitle: string): Boolean;
begin
  Result := SameText(AParentTitle, cMacrosMenuPath);
end;

function PluginParentCategoryIndex(const ACategories: TArray<TTopMenuCategory>;
  const AParentTitle: string): Integer;
var
  J: Integer;
begin
  Result := -1;
  if not (SameText(AParentTitle, 'Files') or SameText(AParentTitle, 'Go') or
          SameText(AParentTitle, 'Commands')) then
    Exit;
  for J := 0 to High(ACategories) do
    if not ACategories[J].IsPluginsMenu and
       (SameText(ACategories[J].Key, AParentTitle) or
        (ACategories[J].Key = '') and SameText(ACategories[J].Title, AParentTitle)) then
      Exit(J);
end;

function ShouldOpenPluginGroup(AGroup: Integer; const ALastPluginId,
  APluginId: string): Boolean;
begin
  Result := (AGroup = 0) or not SameText(APluginId, ALastPluginId);
end;

function ShouldInsertMacroPrioritySeparator(APriority: Integer;
  const AItems: TArray<TSubmenuItem>): Boolean;
begin
  Result := (APriority >= 100) and (Length(AItems) > 0) and
    not AItems[High(AItems)].IsSeparator and
    (AItems[High(AItems)].PluginPriority < 100);
end;

function PluginsMenuInsertIndex(const ACategories: TArray<TTopMenuCategory>): Integer;
var
  J: Integer;
begin
  Result := High(ACategories);
  for J := 0 to High(ACategories) do
    if SameText(ACategories[J].Key, 'Options') or
       SameText(ACategories[J].Title, 'Options') then
      Exit(J);
end;

function MakeSubmenuSeparatorItem(const ATitle: string;
  AGroup: Integer): TSubmenuItem;
begin
  Result := Default(TSubmenuItem);
  Result.Caption := '-';
  Result.IsSeparator := True;
  Result.SeparatorTitle := ATitle;
  Result.PluginGroup := AGroup;
end;

function MakePluginActionItem(const ADesc: TPluginMenuItemDesc;
  AGroup: Integer): TSubmenuItem;
begin
  Result := Default(TSubmenuItem);
  Result.Caption := ADesc.Caption;
  Result.Shortcut := ADesc.Shortcut;
  Result.PluginDisabled := ADesc.Disabled or ADesc.ContextBlocked;
  Result.Action := tmaNone;
  Result.IsPluginItem := True;
  Result.PluginId := ADesc.PluginId;
  Result.PluginItemId := ADesc.ItemId;
  Result.PluginOnClick := ADesc.OnClick;
  Result.PluginGroup := AGroup;
end;

function MakeMacroActionItem(const ADesc: TPluginMenuItemDesc): TSubmenuItem;
var
  HotC: Char;
  PosIdx: Integer;
  Cap: string;
begin
  Result := MakePluginActionItem(ADesc, 0);
  Result.PluginPriority := ADesc.Priority;
  Cap := Result.Caption;
  HotC := #0;
  MenuResolveMnemonic(Cap, HotC, PosIdx);
  Result.Caption := Cap;
  Result.HotChar := HotC;
  Result.HotPos := PosIdx;
end;

function ParseMenuJsonSeparatorItem: TSubmenuItem;
begin
  Result := Default(TSubmenuItem);
  Result.Caption := '-';
  Result.HotChar := #0;
  Result.HotPos := 0;
  Result.Shortcut := '';
  Result.Action := tmaNone;
  Result.IsSeparator := True;
end;

function ParseMenuJsonActionItem(AItemObj: TJSONObject): TSubmenuItem;
var
  CapStr, HotStr, ShortStr, ActStr: string;
  HotC: Char;
  PosIdx: Integer;
begin
  Result := Default(TSubmenuItem);
  CapStr := AItemObj.GetValue<string>('caption', '');
  HotStr := AItemObj.GetValue<string>('hotChar', '');
  ShortStr := AItemObj.GetValue<string>('shortcut', '');
  ActStr := AItemObj.GetValue<string>('action', '');
  HotC := #0;
  if HotStr <> '' then
    HotC := HotUpper(HotStr[1]);
  // Keyed by the action's own RTTI name, not by the English caption.
  if ActStr <> '' then
    CapStr := T('menu.' + ActStr, CapStr);
  MenuResolveMnemonic(CapStr, HotC, PosIdx);
  Result.Caption := CapStr;
  Result.HotChar := HotC;
  Result.HotPos := PosIdx;
  Result.Shortcut := ShortStr;
  Result.Aliases := AItemObj.GetValue<string>('aliases', '');
  Result.Hint := AItemObj.GetValue<string>('hint', '');
  Result.Action := StringToTopMenuAction(ActStr);
  Result.IsSeparator := False;
end;

function ParseMenuItems(AItems: TJSONValue): TArray<TSubmenuItem>;
var
  V: TJSONValue;
  Obj: TJSONObject;
  Item: TSubmenuItem;
begin
  Result := nil;
  if not (AItems is TJSONArray) then
    Exit;
  for V in TJSONArray(AItems) do
  begin
    if not (V is TJSONObject) then
      Continue;
    Obj := TJSONObject(V);
    if Obj.GetValue<Boolean>('isSeparator', False) then
      Item := ParseMenuJsonSeparatorItem
    else
    begin
      Item := ParseMenuJsonActionItem(Obj);
      if Obj.GetValue('items') <> nil then
      begin
        Item.Children := ParseMenuItems(Obj.GetValue('items'));
        if Length(Item.Children) = 0 then
          Continue;
        Item.Action := tmaNone;
      end;
    end;
    Result := Result + [Item];
  end;
end;

function TTopMenuController.LoadMenuFromJson(const AJsonText: string): Boolean;
var
  Val, CatsVal: TJSONValue;
  Obj, CatObj: TJSONObject;
  CatsArr: TJSONArray;
  I, PosIdx: Integer;
  CatTitle, HotStr: string;
  HotC: Char;
  NewCategories: TArray<TTopMenuCategory>;
begin
  Result := False;
  if Trim(AJsonText) = '' then Exit;

  Val := TJSONObject.ParseJSONValue(AJsonText);
  if not Assigned(Val) then Exit;
  try
    if not (Val is TJSONObject) then Exit;
    Obj := TJSONObject(Val);
    CatsVal := Obj.GetValue('categories');
    if not (CatsVal is TJSONArray) then Exit;

    CatsArr := TJSONArray(CatsVal);
    SetLength(NewCategories, CatsArr.Count);

    for I := 0 to CatsArr.Count - 1 do
    begin
      if not (CatsArr.Items[I] is TJSONObject) then Exit;
      CatObj := TJSONObject(CatsArr.Items[I]);

      CatTitle := CatObj.GetValue<string>('title', '');
      HotStr := CatObj.GetValue<string>('hotChar', '');
      // Categories have no stable id in menu.json (unlike items, which key
      // off their Action's own enum name) -- the untranslated title is the
      // best available key. Renaming a category's English text in menu.json
      // orphans any translation keyed to the previous text; give categories a
      // real id there first if that turns out to matter in practice.
      NewCategories[I].Key := CatTitle;
      CatTitle := T('menu.category.' + CatTitle, CatTitle);

      HotC := #0;
      if HotStr <> '' then
        HotC := HotUpper(HotStr[1]);
      MenuResolveMnemonic(CatTitle, HotC, PosIdx);

      NewCategories[I].Title := CatTitle;
      NewCategories[I].HotChar := HotC;
      NewCategories[I].HotPos := PosIdx;

      NewCategories[I].Items := ParseMenuItems(CatObj.GetValue('items'));
    end;

    FParents := nil;
    FCategories := NewCategories;
    FBuiltIn := NewCategories;
    FPluginsApplied := False;
    Result := True;
  finally
    Val.Free;
  end;
end;

function TTopMenuController.LoadMenuFromFile(const AFilePath: string): Boolean;
var
  Content: string;
begin
  Result := False;
  if not FileExists(AFilePath) then Exit;
  try
    Content := TFile.ReadAllText(AFilePath, TEncoding.UTF8);
    Result := LoadMenuFromJson(Content);
  except
    Result := False;
  end;
end;

function TTopMenuController.LoadMenuFromResource(const AResName: string): Boolean;
var
  RS: TStream;
  Bytes: TBytes;
  Json: string;
begin
  Result := False;
  RS := OpenRcData(UpperCase(Trim(AResName)));
  if RS = nil then
    Exit;
  try
    try
      SetLength(Bytes, RS.Size);
      if RS.Size > 0 then
        RS.ReadBuffer(Bytes[0], RS.Size);
      Json := TEncoding.UTF8.GetString(Bytes);
      if (Length(Json) > 0) and (Ord(Json[1]) = $FEFF) then
        Delete(Json, 1, 1);
      Result := (Trim(Json) <> '') and LoadMenuFromJson(Json);
    finally
      RS.Free;
    end;
  except
    Result := False;
  end;
end;

procedure TTopMenuController.BuildMenuStructure;
const
  cResMenuMain = 'MENU_MAIN';
var
  ConfigPath: string;

  function SubItem(const ACaption: string; AHot: Char; const AShortcut: string;
    AAct: TTopMenuAction): TSubmenuItem;
  begin
    Result.Caption := ACaption;
    Result.HotChar := AHot;
    Result.HotPos := MenuFindHotPos(ACaption, AHot);
    Result.Shortcut := AShortcut;
    Result.Action := AAct;
    Result.IsSeparator := False;
  end;

  function Separator: TSubmenuItem;
  begin
    Result.Caption := '-';
    Result.HotChar := #0;
    Result.HotPos := 0;
    Result.Shortcut := '';
    Result.Action := tmaNone;
    Result.IsSeparator := True;
  end;

begin
  // Primary source: MENU_MAIN RCDATA (MTN2.rc), embedded from config/menu.json.
  if LoadMenuFromResource(cResMenuMain) then
  begin
    ApplyPluginItemsToCategories;
    Exit;
  end;

  // Fallback for tools/dev runs without the compiled resource (e.g. running
  // straight from source before a full rebuild).
  ConfigPath := TPath.Combine(ExtractFilePath(PlatformExePath), 'config', 'menu.json');
  if not FileExists(ConfigPath) then
    ConfigPath := TPath.Combine('src', 'config', 'menu.json');

  if FileExists(ConfigPath) and LoadMenuFromFile(ConfigPath) then
  begin
    ApplyPluginItemsToCategories;
    Exit;
  end;
  SetLength(FCategories, 7);

  // 0: System ≡
  FCategories[0].Title := #$2261;
  FCategories[0].HotChar := #0;
  FCategories[0].HotPos := 0;
  SetLength(FCategories[0].Items, 6);
  FCategories[0].Items[0] := SubItem('About MTN2...', 'A', '', tmaHelpAbout);
  FCategories[0].Items[1] := SubItem('Check for updates...', 'U', '', tmaHelpUpdates);
  FCategories[0].Items[2] := SubItem('Help contents', 'H', 'F1', tmaHelpContents);
  FCategories[0].Items[3] := SubItem('What MTN2 can do', 'W', '', tmaHelpFeatures);
  FCategories[0].Items[4] := Separator;
  FCategories[0].Items[5] := SubItem('Quit', 'Q', 'F10', tmaQuit);

  // 1: Left
  FCategories[1].Title := 'Left';
  FCategories[1].HotChar := 'L';
  FCategories[1].HotPos := 1;
  SetLength(FCategories[1].Items, 9);
  FCategories[1].Items[0] := SubItem('Drive selection...', 'D', 'Alt+F1', tmaLeftDrive);
  FCategories[1].Items[1] := SubItem('Sort menu...', 'S', 'Ctrl+F12', tmaLeftSort);
  FCategories[1].Items[2] := SubItem('Column modes...', 'C', 'Ctrl+`', tmaLeftColumnModes);
  FCategories[1].Items[3] := SubItem('Info panel toggle', 'I', 'Ctrl+L', tmaLeftInfo);
  FCategories[1].Items[4] := SubItem('Show hidden/system files', 'H', 'Ctrl+H', tmaLeftShowHidden);
  FCategories[1].Items[5] := Separator;
  FCategories[1].Items[6] := SubItem('New panel tab', 'N', 'Ctrl+T', tmaLeftNewTab);
  FCategories[1].Items[7] := SubItem('Close panel tab', 'W', 'Ctrl+W', tmaLeftCloseTab);
  FCategories[1].Items[8] := SubItem('Toggle Left panel', 'T', 'Ctrl+F1', tmaLeftToggle);

  // 2: Files
  FCategories[2].Title := 'Files';
  FCategories[2].HotChar := 'F';
  FCategories[2].HotPos := 1;
  SetLength(FCategories[2].Items, 26);
  FCategories[2].Items[0] := SubItem('View', 'V', 'F3', tmaFileView);
  FCategories[2].Items[1] := SubItem('Edit', 'E', 'F4', tmaFileEdit);
  FCategories[2].Items[2] := SubItem('Copy', 'C', 'F5', tmaFileCopy);
  FCategories[2].Items[3] := SubItem('Move / Rename', 'M', 'F6', tmaFileMove);
  FCategories[2].Items[4] := SubItem('Make directory', 'K', 'F7', tmaFileMkDir);
  FCategories[2].Items[5] := SubItem('Set attributes...', 'B', 'Ctrl+A', tmaFileSetAttributes);
  FCategories[2].Items[6] := SubItem('Delete', 'D', 'F8', tmaFileDelete);
  FCategories[2].Items[7] := SubItem('Delete cursor item', 'E', 'Shift+F8', tmaFileWipe);
  FCategories[2].Items[8] := Separator;
  FCategories[2].Items[9] := SubItem('Pack archive', 'P', 'Shift+F1', tmaFilePack);
  FCategories[2].Items[10] := SubItem('Unpack archive', 'U', 'Shift+F2', tmaFileUnpack);
  FCategories[2].Items[11] := SubItem('Background jobs...', 'J', 'Ctrl+Shift+J', tmaFileJobList);
  FCategories[2].Items[12] := Separator;
  FCategories[2].Items[13] := SubItem('Select by mask...', 'S', 'Num+', tmaFileSelectMask);
  FCategories[2].Items[14] := SubItem('Unselect by mask...', 'N', 'Num-', tmaFileUnselectMask);
  FCategories[2].Items[15] := SubItem('Select by extension', #0, 'Ctrl++', tmaFileSelectByExt);
  FCategories[2].Items[16] := SubItem('Unselect by extension', #0, 'Ctrl+-', tmaFileUnselectByExt);
  FCategories[2].Items[17] := SubItem('Select all', 'A', 'Shift+Num+', tmaFileSelectAll);
  FCategories[2].Items[18] := SubItem('Invert selection', 'I', 'Num*', tmaFileInvertSelect);
  FCategories[2].Items[19] := SubItem('Unselect all', 'L', 'Shift+Num-', tmaFileUnselectAll);
  FCategories[2].Items[20] := SubItem('Restore selection', 'T', 'Ctrl+M', tmaFileRestoreSelection);
  FCategories[2].Items[21] := Separator;
  FCategories[2].Items[22] := SubItem('Calculate folder size', 'Z', 'F3', tmaFileCalcSize);
  FCategories[2].Items[23] := SubItem('Copy full path', 'Y', 'Alt+Shift+Ins', tmaFileCopyPath);
  FCategories[2].Items[24] := SubItem('Copy name', #0, 'Ctrl+Shift+Ins', tmaFileCopyName);
  FCategories[2].Items[25] := SubItem('Run detached (OS)', 'R', 'Shift+Enter', tmaFileRunDetached);

  // 3: Edit (clipboard + document ops - not Files -> Edit / F4)
  FCategories[3].Title := 'Edit';
  FCategories[3].HotChar := 'E';
  FCategories[3].HotPos := 1;
  SetLength(FCategories[3].Items, 34);
  FCategories[3].Items[0] := SubItem('Copy', 'C', 'Ctrl+C / Ctrl+Ins', tmaEditCopy);
  FCategories[3].Items[1] := SubItem('Cut', 'T', 'Ctrl+X / Ctrl+Del', tmaEditCut);
  FCategories[3].Items[2] := SubItem('Paste', 'P', 'Ctrl+V / Shift+Ins', tmaEditPaste);
  FCategories[3].Items[3] := Separator;
  FCategories[3].Items[4] := SubItem('Goto line...', 'G', 'Alt+F8', tmaEditGotoLine);
  FCategories[3].Items[5] := SubItem('Find...', 'F', 'F7', tmaEditFind);
  FCategories[3].Items[6] := SubItem('Find and replace...', 'R', 'Ctrl+F7', tmaEditFindReplace);
  FCategories[3].Items[7] := SubItem('Encoding...', 'N', 'Shift+F8', tmaEditEncoding);
  FCategories[3].Items[8] := SubItem('Undo', 'U', 'Ctrl+Z', tmaEditUndo);
  FCategories[3].Items[9] := SubItem('Redo', 'D', 'Ctrl+Shift+Z', tmaEditRedo);
  FCategories[3].Items[10] := SubItem('Hex'#$2194'Text', 'H', 'Ctrl+H', tmaEditHexToggle);
  FCategories[3].Items[11] := Separator;
  FCategories[3].Items[12] := SubItem('Sort lines ascending', 'A', 'Ctrl+Alt+S', tmaEditSortLines);
  FCategories[3].Items[13] := SubItem('Sort lines descending', 'O', 'Ctrl+Alt+Shift+S', tmaEditSortLinesDesc);
  FCategories[3].Items[14] := SubItem('Remove repeated lines', 'L', 'Ctrl+Alt+U', tmaEditUniqueLines);
  FCategories[3].Items[15] := SubItem('Format text to width...', 'W', 'Ctrl+Alt+F', tmaEditReflow);
  FCategories[3].Items[16] := SubItem('Shift lines right', 'I', 'Alt+Right', tmaEditShiftRight);
  FCategories[3].Items[17] := SubItem('Shift lines left', 'E', 'Alt+Left', tmaEditShiftLeft);
  FCategories[3].Items[18] := Separator;
  FCategories[3].Items[19] := SubItem('Toggle bookmark', 'B', 'Ctrl+F2', tmaEditBookmarkToggle);
  FCategories[3].Items[20] := SubItem('Next bookmark', 'X', 'Ctrl+Shift+F2', tmaEditBookmarkNext);
  FCategories[3].Items[21] := SubItem('Previous bookmark', 'V', 'Ctrl+Alt+F2', tmaEditBookmarkPrev);
  FCategories[3].Items[22] := SubItem('Bookmark list...', 'K', 'Ctrl+Alt+B', tmaEditBookmarkList);
  FCategories[3].Items[23] := SubItem('Auto-indent mode', 'M', 'Ctrl+Alt+I', tmaEditAutoIndent);
  FCategories[3].Items[24] := Separator;
  FCategories[3].Items[25] := SubItem('Change case', 'S', 'Ctrl+Alt+C', tmaEditChangeCase);
  FCategories[3].Items[26] := SubItem('Align left', #0, 'Ctrl+Alt+L', tmaEditAlignLeft);
  FCategories[3].Items[27] := SubItem('Align center', #0, 'Ctrl+Alt+E', tmaEditAlignCenter);
  FCategories[3].Items[28] := SubItem('Align right', #0, 'Ctrl+Alt+R', tmaEditAlignRight);
  FCategories[3].Items[29] := SubItem('Auto-wrap mode', #0, 'Ctrl+Alt+W', tmaEditAutoWrap);
  FCategories[3].Items[30] := SubItem('Incremental search', #0, 'Ctrl+Alt+T', tmaEditIncSearch);
  FCategories[3].Items[31] := SubItem('Draw lines mode', #0, 'Ctrl+Alt+D', tmaEditDrawLines);
  FCategories[3].Items[32] := SubItem('Show non-printing characters', #0, 'Ctrl+Shift+8', tmaEditToggleMarks);
  FCategories[3].Items[33] := SubItem('Soft wrap', #0, 'Alt+Z', tmaEditSoftWrap);

  // 4: Commands
  FCategories[4].Title := 'Commands';
  FCategories[4].HotChar := 'C';
  FCategories[4].HotPos := 1;
  SetLength(FCategories[4].Items, 29);
  FCategories[4].Items[0] := SubItem('Find file...', 'F', 'Alt+F7', tmaCmdFind);
  FCategories[4].Items[1] := SubItem('Synchronize dirs...', 'Y', 'Ctrl+Alt+S', tmaCmdDirSync);
  FCategories[4].Items[2] := SubItem('Background jobs...', 'J', 'Ctrl+Shift+J', tmaCmdJobList);
  FCategories[4].Items[3] := SubItem('User menu', 'U', 'F2', tmaCmdUserMenu);
  FCategories[4].Items[4] := SubItem('History back', 'B', 'Alt+Left', tmaCmdHistoryBack);
  FCategories[4].Items[5] := SubItem('History forward', 'G', 'Alt+Right', tmaCmdHistoryForward);
  FCategories[4].Items[6] := SubItem('Drive root', 'R', 'Ctrl+\', tmaCmdDriveRoot);
  FCategories[4].Items[7] := SubItem('Refresh panel', 'E', 'Ctrl+R', tmaCmdRefresh);
  FCategories[4].Items[8] := Separator;
  FCategories[4].Items[9] := SubItem('Swap panels', 'S', 'Ctrl+U', tmaCmdSwapPanels);
  FCategories[4].Items[10] := SubItem('Hide / show passive panel', 'H', 'Ctrl+P', tmaCmdTogglePassivePanel);
  FCategories[4].Items[11] := SubItem('Target := Active', 'T', 'Ctrl+]', tmaCmdEqualizeOther);
  FCategories[4].Items[12] := SubItem('Active := Target', 'A', 'Ctrl+[', tmaCmdEqualizeActive);
  FCategories[4].Items[13] := Separator;
  FCategories[4].Items[14] := SubItem('Insert item name', 'N', 'Ctrl+Enter', tmaCmdInsertName);
  FCategories[4].Items[15] := SubItem('Insert item path', 'P', 'Ctrl+Shift+Enter', tmaCmdInsertPath);
  FCategories[4].Items[16] := SubItem('Console toggle', 'O', 'Ctrl+O', tmaCmdConsoleToggle);
  FCategories[4].Items[17] := SubItem('Background console...', 'Q', 'Ctrl+Alt+O', tmaCmdConsoleProfile);
  FCategories[4].Items[18] := SubItem('Sync console dir', 'I', 'Ctrl+Shift+O', tmaCmdSyncConsoleDir);
  FCategories[4].Items[19] := SubItem('New terminal...', 'M', 'Ctrl+Shift+N', tmaCmdNewTerminal);
  FCategories[4].Items[20] := SubItem('Paired folders', 'D', 'Ctrl+Alt+P', tmaCmdPairedFolders);
  FCategories[4].Items[22] := SubItem('Reopen closed tab', #0, 'Ctrl+Shift+T', tmaCmdReopenTab);
  FCategories[4].Items[23] := SubItem('Recently closed tabs...', #0, '', tmaCmdClosedTabs);
  FCategories[4].Items[24] := SubItem('Clear closed tabs', #0, '', tmaCmdClearClosedTabs);
  FCategories[4].Items[25] := SubItem('Duplicate panel tab', #0, '', tmaCmdDuplicateTab);
  FCategories[4].Items[26] := SubItem('Rename panel tab...', #0, '', tmaCmdNamePanelTab);
  FCategories[4].Items[27] := SubItem('Reset panel tab name', #0, '', tmaCmdResetPanelTabName);
  FCategories[4].Items[28] := SubItem('Panel tab color...', #0, '', tmaCmdColorPanelTab);
  FCategories[4].Items[21] := SubItem('Group by type / date', 'O', 'Ctrl+Alt+G', tmaCmdGroupBy);

  // 5: Options
  FCategories[5].Title := 'Options';
  FCategories[5].HotChar := 'O';
  FCategories[5].HotPos := 1;
  SetLength(FCategories[5].Items, 13);
  FCategories[5].Items[0] := SubItem('Reload keymap', 'K', 'Ctrl+Alt+K', tmaOptReloadKeymap);
  FCategories[5].Items[1] := SubItem('Color coding...', 'C', '', tmaOptColorCoding);
  FCategories[5].Items[2] := SubItem('Keymap...', 'M', '', tmaOptKeymap);
  FCategories[5].Items[3] := SubItem('Theme...', 'T', '', tmaOptTheme);
  FCategories[5].Items[4] := SubItem('Font / Display...', 'F', '', tmaOptDisplay);
  FCategories[5].Items[5] := SubItem('User interface...', 'U', '', tmaOptInterface);
  FCategories[5].Items[6] := SubItem('Columns...', 'L', 'Ctrl+Shift+F7', tmaOptColumnsConfig);
  FCategories[5].Items[7] := Separator;
  FCategories[5].Items[8] := SubItem('Zoom In', 'I', 'Ctrl+Wheel', tmaOptZoomIn);
  FCategories[5].Items[9] := SubItem('Zoom Out', 'O', 'Ctrl+Wheel', tmaOptZoomOut);
  FCategories[5].Items[10] := SubItem('Reset Zoom', 'R', 'Ctrl+0', tmaOptResetZoom);
  FCategories[5].Items[12] := SubItem('Settings profile...', #0, '', tmaOptNamedProfile);
  FCategories[5].Items[11] := SubItem('Restore hidden dialogs', 'H', '', tmaOptRestoreHiddenDialogs);

  // 6: Right
  FCategories[6].Title := 'Right';
  FCategories[6].HotChar := 'R';
  FCategories[6].HotPos := 1;
  SetLength(FCategories[6].Items, 9);
  FCategories[6].Items[0] := SubItem('Drive selection...', 'D', 'Alt+F2', tmaRightDrive);
  FCategories[6].Items[1] := SubItem('Sort menu...', 'S', 'Ctrl+F12', tmaRightSort);
  FCategories[6].Items[2] := SubItem('Column modes...', 'C', 'Ctrl+`', tmaRightColumnModes);
  FCategories[6].Items[3] := SubItem('Info panel toggle', 'I', 'Ctrl+L', tmaRightInfo);
  FCategories[6].Items[4] := SubItem('Show hidden/system files', 'H', 'Ctrl+H', tmaRightShowHidden);
  FCategories[6].Items[5] := Separator;
  FCategories[6].Items[6] := SubItem('New panel tab', 'N', 'Ctrl+T', tmaRightNewTab);
  FCategories[6].Items[7] := SubItem('Close panel tab', 'W', 'Ctrl+W', tmaRightCloseTab);
  FCategories[6].Items[8] := SubItem('Toggle Right panel', 'T', 'Ctrl+F2', tmaRightToggle);
  FBuiltIn := FCategories;
  ApplyPluginItemsToCategories;
end;

function TTopMenuController.VisibleBuiltIn: TArray<TTopMenuCategory>;
var
  I: Integer;

  function VisibleItems(const AItems: TArray<TSubmenuItem>): TArray<TSubmenuItem>;
  var
    Item: TSubmenuItem;
    J, N: Integer;
  begin
    SetLength(Result, Length(AItems));
    N := 0;
    for J := 0 to High(AItems) do
    begin
      Item := AItems[J];
      if Item.IsSeparator then
      begin
        if (N = 0) or Result[N - 1].IsSeparator then
          Continue;
      end
      else if Length(Item.Children) > 0 then
      begin
        Item.Children := VisibleItems(Item.Children);
        if Length(Item.Children) = 0 then
          Continue;
      end
      else if (Item.Action <> tmaNone) and Assigned(FOnIsActionVisible) and
         not FOnIsActionVisible(Item.Action) then
        Continue;
      Result[N] := Item;
      Inc(N);
    end;
    if (N > 0) and Result[N - 1].IsSeparator then
      Dec(N);
    SetLength(Result, N);
  end;

begin
  Result := Copy(FBuiltIn);
  for I := 0 to High(Result) do
    Result[I].Items := VisibleItems(FBuiltIn[I].Items);
end;

procedure TTopMenuController.PrepareForOpen;
begin
  if Assigned(FOnBeforeOpen) then
    FOnBeforeOpen();
  if FPluginsApplied then
    ApplyPluginItemsToCategories
  else
    FCategories := VisibleBuiltIn;
end;

procedure TTopMenuController.ApplyPluginItemsToCategories;
var
  I, J, At, Group: Integer;
  Desc: TPluginMenuItemDesc;
  NewItem: TSubmenuItem;
  Cat, MacroCat: TTopMenuCategory;
  LastPlugin, Title: string;
  HotC: Char;
  PosIdx: Integer;
  Branch: TSubmenuItem;

  procedure AppendGroup;
  begin
    if Length(Branch.Children) = 0 then
      Exit;
    if Length(Cat.Items) = 1 then
      Cat.Items := Cat.Items + [MakeSubmenuSeparatorItem];
    if (Length(Branch.Children) = 1) and not Branch.Children[0].PluginDisabled then
      Cat.Items := Cat.Items + [Branch.Children[0]]
    else
      Cat.Items := Cat.Items + [Branch];
  end;

begin
  if Length(FParents) > 0 then
  begin
    FLevel := FParents[0];
    FParents := nil;
  end;
  // Start again from the built-in menus, so this is safe to call repeatedly
  // (after every SetPluginMenuItems / menu reload / PrepareForOpen).
  FCategories := VisibleBuiltIn;
  FPluginsApplied := True;
  // Items whose parent is a built-in menu go to the end of that menu, after a line.
  for Desc in FPluginItems do
  begin
    J := PluginParentCategoryIndex(FCategories, Desc.ParentTitle);
    if (J < 0) or Desc.Hidden or Desc.ContextBlocked then
      Continue;
    if (Length(FCategories[J].Items) > 0) and
       not FCategories[J].Items[High(FCategories[J].Items)].IsPluginItem and
       not FCategories[J].Items[High(FCategories[J].Items)].IsSeparator then
    begin
      SetLength(FCategories[J].Items, Length(FCategories[J].Items) + 1);
      FCategories[J].Items[High(FCategories[J].Items)] := MakeSubmenuSeparatorItem;
    end;
    SetLength(FCategories[J].Items, Length(FCategories[J].Items) + 1);
    FCategories[J].Items[High(FCategories[J].Items)] := MakeMacroActionItem(Desc);
  end;
  // Plugin commands arrive in plugin order, then by priority.
  Cat := Default(TTopMenuCategory);
  Cat.Key := 'Plugins';
  Cat.IsPluginsMenu := True;
  Title := T('menu.category.Plugins', 'Plugins');
  HotC := 'P';
  MenuResolveMnemonic(Title, HotC, PosIdx);
  Cat.Title := Title;
  Cat.HotChar := HotC;
  Cat.HotPos := PosIdx;

  NewItem := Default(TSubmenuItem);
  NewItem.Caption := T('menu.tmaOptShowPlugins', 'Manage plugins...');
  NewItem.Action := tmaOptShowPlugins;
  NewItem.Hint := 'Lists the installed plugins; Space turns one on or off.';
  HotC := 'M';
  MenuResolveMnemonic(NewItem.Caption, HotC, PosIdx);
  NewItem.HotChar := HotC;
  NewItem.HotPos := PosIdx;
  SetLength(Cat.Items, 1);
  Cat.Items[0] := NewItem;

  LastPlugin := '';
  Group := 0;
  Branch := Default(TSubmenuItem);
  for Desc in FPluginItems do
  begin
    if Desc.Hidden or IsMacrosMenuParent(Desc.ParentTitle) or
       (PluginParentCategoryIndex(FCategories, Desc.ParentTitle) >= 0) then
      Continue;
    if ShouldOpenPluginGroup(Group, LastPlugin, Desc.PluginId) then
    begin
      AppendGroup;
      Inc(Group);
      LastPlugin := Desc.PluginId;
      Branch := Default(TSubmenuItem);
      Branch.Caption := Desc.PluginTitle;
      if Branch.Caption = '' then
        Branch.Caption := Desc.PluginId;
    end;
    NewItem := MakeMacroActionItem(Desc);
    Branch.Children := Branch.Children + [NewItem];
  end;
  AppendGroup;

  // Between Commands and Options; before the last (Right) when there is no Options.
  At := PluginsMenuInsertIndex(FCategories);
  Insert(Cat, FCategories, At);

  // Items whose parent path is "Macros" get a menu of their own after Plugins,
  // without per-plugin group titles.
  MacroCat := Default(TTopMenuCategory);
  MacroCat.Key := 'Macros';
  MacroCat.IsPluginsMenu := True;
  for Desc in FPluginItems do
    if IsMacrosMenuParent(Desc.ParentTitle) and not Desc.Hidden and not Desc.ContextBlocked then
    begin
      // Commands of the menu (priority below 100) are set apart from the macros.
      if ShouldInsertMacroPrioritySeparator(Desc.Priority, MacroCat.Items) then
      begin
        SetLength(MacroCat.Items, Length(MacroCat.Items) + 1);
        MacroCat.Items[High(MacroCat.Items)] := MakeSubmenuSeparatorItem;
      end;
      SetLength(MacroCat.Items, Length(MacroCat.Items) + 1);
      MacroCat.Items[High(MacroCat.Items)] := MakeMacroActionItem(Desc);
    end;
  if Length(MacroCat.Items) > 0 then
  begin
    Title := T('menu.category.Macros', 'Macros');
    HotC := 'M';
    MenuResolveMnemonic(Title, HotC, PosIdx);
    MacroCat.Title := Title;
    MacroCat.HotChar := HotC;
    MacroCat.HotPos := PosIdx;
    Insert(MacroCat, FCategories, At + 1);
  end;
end;

procedure TTopMenuController.SetPluginMenuItems(const AItems: TArray<TPluginMenuItemDesc>);
var
  Sorted: TArray<TPluginMenuItemDesc>;
  Order: TArray<Integer>;
  I, J, K, OrderTmp: Integer;
  Tmp: TPluginMenuItemDesc;
begin
  // A plugin's group sits where its first item was registered (plugins
  // register in load order); inside a group the items go by Priority.
  Sorted := Copy(AItems);
  SetLength(Order, Length(Sorted));
  for I := 0 to High(Sorted) do
  begin
    Order[I] := I;
    for K := 0 to I - 1 do
      if SameText(Sorted[K].PluginId, Sorted[I].PluginId) then
      begin
        Order[I] := Order[K];
        Break;
      end;
  end;
  // Stable insertion sort by (group, Priority) - plugin item counts are
  // small, so O(n^2) is fine here.
  for I := 1 to High(Sorted) do
  begin
    Tmp := Sorted[I];
    OrderTmp := Order[I];
    J := I - 1;
    while (J >= 0) and
          ((Order[J] > OrderTmp) or
           ((Order[J] = OrderTmp) and (Sorted[J].Priority > Tmp.Priority))) do
    begin
      Sorted[J + 1] := Sorted[J];
      Order[J + 1] := Order[J];
      Dec(J);
    end;
    Sorted[J + 1] := Tmp;
    Order[J + 1] := OrderTmp;
  end;

  FPluginItems := Sorted;
  ApplyPluginItemsToCategories;
  if FActive then
  begin
    FCategoryIndex := EnsureRange(FCategoryIndex, 0, High(FCategories));
    SnapSubmenuToSelectable;
  end;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

function TTopMenuController.MenuAt(ADepth: Integer): TTopMenuCategory;
var
  I: Integer;
  Item: TSubmenuItem;
begin
  Result := FCategories[FCategoryIndex];
  for I := 0 to ADepth - 1 do
  begin
    Item := Result.Items[FParents[I].Index];
    Result.Title := Item.Caption;
    Result.Items := Item.Children;
  end;
end;

function TTopMenuController.CurrentMenu: TTopMenuCategory;
begin
  Result := MenuAt(Length(FParents));
end;

function TTopMenuController.OpenChild: Boolean;
var
  Item: TSubmenuItem;
begin
  Result := CurrentItem(Item) and (Length(Item.Children) > 0) and IsItemEnabled(Item);
  if not Result then
    Exit;
  FParents := FParents + [FLevel];
  FLevel := Default(TMenuLevel);
  SnapSubmenuToSelectable;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

function TTopMenuController.CloseChild: Boolean;
begin
  Result := Length(FParents) > 0;
  if not Result then
    Exit;
  FLevel := FParents[High(FParents)];
  SetLength(FParents, High(FParents));
end;

function TTopMenuController.IsItemEnabled(const AItem: TSubmenuItem): Boolean;
var
  Child: TSubmenuItem;
begin
  if Length(AItem.Children) > 0 then
  begin
    for Child in AItem.Children do
      if IsItemEnabled(Child) then
        Exit(True);
    Exit(False);
  end;
  if AItem.IsSeparator then
    Exit(False);
  if AItem.IsPluginItem then
    Exit(not AItem.PluginDisabled);
  if not Assigned(FOnIsActionEnabled) then
    Exit(True);
  Result := FOnIsActionEnabled(AItem.Action);
end;

procedure TTopMenuController.ExecuteItem(const AItem: TSubmenuItem);
begin
  if not IsItemEnabled(AItem) then
    Exit;
  if Length(AItem.Children) > 0 then
  begin
    OpenChild;
    Exit;
  end;
  DeactivateMenu;
  if (AItem.Action <> tmaNone) and Assigned(FOnExecuteAction) then
    FOnExecuteAction(AItem.Action)
  else if Assigned(AItem.PluginOnClick) then
    AItem.PluginOnClick();
end;

procedure TTopMenuController.SnapSubmenuToSelectable;
var
  Items: TArray<TSubmenuItem>;
  I: Integer;
begin
  if (FCategoryIndex < 0) or (FCategoryIndex > High(FCategories)) then
    Exit;
  Items := CurrentMenu.Items;
  if Length(Items) = 0 then
    Exit;
  FLevel.Index := EnsureRange(FLevel.Index, 0, High(Items));
  if IsItemEnabled(Items[FLevel.Index]) then
    Exit;
  for I := 0 to High(Items) do
    if IsItemEnabled(Items[I]) then
    begin
      FLevel.Index := I;
      Exit;
    end;
end;

procedure TTopMenuController.MoveSubmenuCursor(ADelta: Integer);
var
  Items: TArray<TSubmenuItem>;
  Start, N: Integer;
begin
  if (FCategoryIndex < 0) or (FCategoryIndex > High(FCategories)) then
    Exit;
  Items := CurrentMenu.Items;
  N := Length(Items);
  if N = 0 then
    Exit;
  Start := FLevel.Index;
  repeat
    FLevel.Index := (FLevel.Index + ADelta + N) mod N;
    if IsItemEnabled(Items[FLevel.Index]) then
      Exit;
  until FLevel.Index = Start;
end;

procedure TTopMenuController.ActivateMenu(ACategoryIndex: Integer; AOpenSubmenu: Boolean);
var
  Category: Integer;
begin
  Category := ACategoryIndex;
  if not FActive then
  begin
    // The Macros menu may come or go here; the Right menu stays the last one.
    if Category = High(FCategories) then
    begin
      PrepareForOpen;
      Category := High(FCategories);
    end
    else
      PrepareForOpen;
  end;
  FParents := nil;
  FLevel := Default(TMenuLevel);
  FActive := True;
  FCategoryIndex := EnsureRange(Category, 0, High(FCategories));
  FSubmenuOpen := AOpenSubmenu;
  FLevel.Index := 0;
  SnapSubmenuToSelectable;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

procedure TTopMenuController.DeactivateMenu;
begin
  if not FActive then
    Exit;
  FParents := nil;
  FBarPressed := False;
  FActive := False;
  FSubmenuOpen := False;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

function TTopMenuController.PanelCategory: Integer;
begin
  // Categories: the system menu, Left, ..., Right (always the last).
  if Assigned(FOnIsRightPanelActive) and FOnIsRightPanelActive() then
    Result := High(FCategories)
  else
    Result := 1;
end;

procedure TTopMenuController.OpenPluginsMenu;
var
  I: Integer;
begin
  if not FActive then
    ActivateMenu(PanelCategory, False);
  for I := 0 to High(FCategories) do
    if FCategories[I].Key = 'Plugins' then
    begin
      ActivateMenu(I, True);
      Exit;
    end;
end;

procedure TTopMenuController.ToggleMenu;
begin
  if FActive then
    DeactivateMenu
  else
    ActivateMenu(PanelCategory, False);
end;

procedure TTopMenuController.MoveSubmenuToEdge(AFirst: Boolean);
var
  Items: TArray<TSubmenuItem>;
  I: Integer;
begin
  if (FCategoryIndex < 0) or (FCategoryIndex > High(FCategories)) then
    Exit;
  Items := CurrentMenu.Items;
  if AFirst then
  begin
    for I := 0 to High(Items) do
      if IsItemEnabled(Items[I]) then
      begin
        FLevel.Index := I;
        Exit;
      end;
  end
  else
    for I := High(Items) downto 0 do
      if IsItemEnabled(Items[I]) then
      begin
        FLevel.Index := I;
        Exit;
      end;
end;

function TTopMenuController.SelectLevelAt(ACol, ARow: Integer; AHover: Boolean): Boolean;
var
  I: Integer;
begin
  if FLevel.Bounds.Contains(ACol, ARow) then
    Exit(True);
  for I := High(FParents) downto 0 do
    if FParents[I].Bounds.Contains(ACol, ARow) then
    begin
      // Crossing the parent row on the way to its child keeps the child open.
      if AHover and (ARow = FParents[I].Bounds.Top + 1 + FParents[I].Index - FParents[I].Top) then
        Exit(False);
      FLevel := FParents[I];
      SetLength(FParents, I);
      if Assigned(FOnInvalidate) then
        FOnInvalidate;
      Exit(True);
    end;
  Result := False;
end;

function TTopMenuController.SubmenuItemAt(ACol, ARow: Integer): Integer;
begin
  Result := -1;
  if not (FActive and FSubmenuOpen) or not FLevel.Bounds.Contains(ACol, ARow) then
    Exit;
  Result := ARow - (FLevel.Bounds.Top + 1) + FLevel.Top;
  if (ARow <= FLevel.Bounds.Top) or (ARow >= FLevel.Bounds.Bottom) or
     (Result < 0) or (Result > High(CurrentMenu.Items)) or
     CurrentMenu.Items[Result].IsSeparator then
    Result := -1;
end;

function TTopMenuController.HandleMouseMove(ACol, ARow: Integer): Boolean;
var
  Idx: Integer;
begin
  Result := False;
  if not (FActive and FSubmenuOpen) or not SelectLevelAt(ACol, ARow, True) then
    Exit;
  Idx := SubmenuItemAt(ACol, ARow);
  if (Idx >= 0) and IsItemEnabled(CurrentMenu.Items[Idx]) then
  begin
    if (Idx = FLevel.Index) and (Length(CurrentMenu.Items[Idx].Children) = 0) then
      Exit;
    FLevel.Index := Idx;
    if not FBarPressed and OpenChild then
      Exit(True);
    Result := True;
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
  end;
end;

function TTopMenuController.HandleMouseWheel(ADelta: Integer): Boolean;
var
  Items: TArray<TSubmenuItem>;
  Dir, I, Step, Moved: Integer;
begin
  Result := FActive and FSubmenuOpen and (ADelta <> 0) and
    (FCategoryIndex >= 0) and (FCategoryIndex <= High(FCategories));
  if not Result then
    Exit;
  Items := CurrentMenu.Items;
  Dir := -Sign(ADelta);
  Moved := 0;
  I := FLevel.Index;
  Step := I + Dir;
  while (Step >= 0) and (Step <= High(Items)) and (Moved < 3) do
  begin
    if IsItemEnabled(Items[Step]) then
    begin
      I := Step;
      Inc(Moved);
    end;
    Inc(Step, Dir);
  end;
  if I <> FLevel.Index then
  begin
    FLevel.Index := I;
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
  end;
end;

function TTopMenuController.HandleMouseUp(ACol, ARow: Integer): Boolean;
var
  Idx: Integer;
begin
  Result := False;
  if not FBarPressed then
    Exit;
  FBarPressed := False;
  if not SelectLevelAt(ACol, ARow, False) then
    Exit;
  Idx := SubmenuItemAt(ACol, ARow);
  if (Idx >= 0) and IsItemEnabled(CurrentMenu.Items[Idx]) then
  begin
    FLevel.Index := Idx;
    ExecuteItem(CurrentMenu.Items[Idx]);
    Result := True;
  end;
end;

procedure TTopMenuController.LayoutSubmenu(AClientWidth, AClientHeight, ADepth: Integer;
  const Cat: TTopMenuCategory; var Level: TMenuLevel);
var
  I, X, Y, W, H, MaxCapW, MaxShortW, ItemW, N: Integer;
  Parent: TMenuLevel;
begin
  X := CategoryLeft(FCategoryIndex);
  Y := 1;

  MaxCapW := Max(10, TextDisplayWidth(Cat.Title) + 2);
  MaxShortW := 0;
  for I := 0 to High(Cat.Items) do
  begin
    if Cat.Items[I].IsSeparator then
    begin
      if Cat.Items[I].SeparatorTitle <> '' then
        MaxCapW := Max(MaxCapW, TextDisplayWidth(Cat.Items[I].SeparatorTitle) + 2);
      Continue;
    end;
    MaxCapW := Max(MaxCapW, TextDisplayWidth(Cat.Items[I].Caption));
    MaxShortW := Max(MaxShortW, Length(TopMenuItemShortcut(Cat.Items[I])));
  end;

  ItemW := MaxCapW + 2;
  if MaxShortW > 0 then
    Inc(ItemW, MaxShortW + 2);
  // Thin side lines read poorly on light themes, so the sides are frame
  // characters. The edge-line layout below stays until it is dropped for good.
  // FSubmenuEdge := EdgeBordersActive;
  FSubmenuEdge := False;
  if FSubmenuEdge then
    W := ItemW
  else
    W := ItemW + 2;
  W := Min(W, Max(0, AClientWidth - 2));
  if ADepth > 0 then
  begin
    Parent := FParents[ADepth - 1];
    Y := Parent.Bounds.Top + Parent.Index - Parent.Top;
    X := Parent.Bounds.Right + 1;
    if (X + W > AClientWidth - 1) and
       (Parent.Bounds.Left > AClientWidth - X) then
      X := Max(1, Parent.Bounds.Left - W);
  end;
  if X + W > AClientWidth - 1 then
    X := Max(1, AClientWidth - W - 1);
  N := Length(Cat.Items);
  // The title row, the items and the bottom frame row.
  H := N + 2;
  // Rows 1 .. AClientHeight - 2: the bar is above and the function bar below.
  if (AClientHeight > 0) and (H > AClientHeight - 2) then
    H := Max(AClientHeight - 2, 2);
  Y := Max(1, Min(Y, AClientHeight - H - 1));
  Level.Visible := H - 2;
  if Level.Index < Level.Top then
    Level.Top := Level.Index;
  if Level.Index >= Level.Top + Level.Visible then
    Level.Top := Level.Index - Level.Visible + 1;
  Level.Top := EnsureRange(Level.Top, 0, Max(N - Level.Visible, 0));
  Level.Bounds := TRectI.Make(X, Y, X + W - 1, Y + H - 1);
end;

procedure TTopMenuController.DrawTopBar(const AGrid: TTerminalGrid; AWidth: Integer);
var
  I, X, Pad: Integer;
  Title, Clock: string;
  IsSel: Boolean;
  Fg, Bg: TAlphaColor;
  NormalFg, NormalBg, SelFg, SelBg: TAlphaColor;
  ClockX: Integer;
begin
  Clock := '[ ' + FormatDateTime('hh:nn:ss', Now) + ' ]';

  // Themed bar colours. First pass reused pcpWorkspaceTabIdle for the
  // resting bar, but that role is deliberately muted in most themes (an
  // idle tab shouldn't shout) - for a theme whose idle tone happens to be
  // close to another theme's (e.g. NDN and High Contrast both rest on
  // plain black), the always-visible top bar ended up looking unchanged
  // even though the colour value did change a few shades.
  // pcpPanelTabActive is every theme's vivid, unambiguous identity accent
  // (FAR/NDN's cyan bar, Dracula's purple, Nord's frost cyan, ...) and is
  // what this bar historically looked like before themes existed at all, so
  // the resting strip uses that instead. The open category then inverts
  // that same accent for a pressed/engaged look - there's no separate
  // "pressed" role on IThemeRenderer, and colour inversion is the classic
  // textmode convention for exactly this.
  FTheme.ResolvePanelChromeColors(pcpPanelTabActive, True, NormalFg, NormalBg);
  SelFg := NormalBg;
  SelBg := NormalFg;

  FillGridRect(AGrid, 0, 0, AWidth - 1, 0, ' ', NormalFg, NormalBg);

  FBarWidth := AWidth;
  Pad := TitlePadding;
  X := 1;
  for I := 0 to High(FCategories) do
  begin
    Title := StringOfChar(' ', Pad div 2) + FCategories[I].Title + ' ';
    IsSel := FActive and (I = FCategoryIndex);

    if IsSel then
    begin
      Fg := SelFg;
      Bg := SelBg;
    end
    else
    begin
      Fg := NormalFg;
      Bg := NormalBg;
    end;

    PutGridText(AGrid, X, 0, Title, Fg, Bg);

    // Highlight mnemonic char: same fixed red as the submenu's idle-row
    // hotkey (cSubmenuHotFg), background left untouched: one consistent
    // "this is a shortcut" colour across the whole menu instead of a
    // per-bar accent.
    if ((GMenuHighlight = mhAlways) or ((GMenuHighlight = mhActive) and FActive)) and
       (FCategories[I].HotPos > 0) and (FCategories[I].HotPos <= Length(FCategories[I].Title)) then
      PutGridText(AGrid, X + Pad div 2 + TextDisplayWidth(Copy(FCategories[I].Title, 1, FCategories[I].HotPos - 1)), 0,
        FCategories[I].Title[FCategories[I].HotPos], cSubmenuHotFg, Bg, [ccaBold]);

    Inc(X, TextDisplayWidth(Title));
  end;

  // Render live clock at right side
  ClockX := AWidth - Length(Clock) - 1;
  if ClockX < X + 2 then
    ClockX := X + 2;
  if ClockX + Length(Clock) <= AWidth then
    PutGridText(AGrid, ClockX, 0, Clock, NormalFg, NormalBg);
end;

procedure TTopMenuController.DrawSubmenu(const AGrid: TTerminalGrid; AClientWidth: Integer);
var
  I: Integer;
begin
  if not (FActive and FSubmenuOpen) or (FCategoryIndex < 0) or
     (FCategoryIndex > High(FCategories)) then
    Exit;
  for I := 0 to High(FParents) do
    DrawLevel(AGrid, AClientWidth, I, FParents[I]);
  DrawLevel(AGrid, AClientWidth, Length(FParents), FLevel);
end;

procedure TTopMenuController.DrawLevel(const AGrid: TTerminalGrid;
  AClientWidth, ADepth: Integer; var Level: TMenuLevel);
var
  Cat: TTopMenuCategory;
  R: TRectI;
  I, Y, InnerW: Integer;
  Item: TSubmenuItem;
  Cap, Line, ShortText: string;
  Fg, Bg: TAlphaColor;
  SubFg, SubBg, SubSelFg, SubSelBg: TAlphaColor;
  IsSel: Boolean;
  MarkX, ItemX: Integer;
  EdgeColor, TitleBg: TAlphaColor;
  Span: TCellEdgeSpan;

  procedure DrawBorderMark(const AGrid: TTerminalGrid; AX, AY: Integer; AMark: Char);
  var
    Cell: TCharCell;
  begin
    if (AY < 0) or (AY > High(AGrid)) or (AX < 0) or (AX > High(AGrid[AY])) then
      Exit;
    Cell := AGrid[AY][AX];
    DrawGridChar(AGrid, AX, AY, AMark, Cell.FgColor, Cell.BgColor);
  end;

begin
  Cat := MenuAt(ADepth);
  LayoutSubmenu(AClientWidth, Length(AGrid), ADepth, Cat, Level);
  R := Level.Bounds;
  if (R.Width < 8) or (R.Height < 3) then
    Exit;

  // Themed dropdown chrome: the submenu is just a small themed popup, so
  // reuse the same dialog frame/body every other Host dialog draws with
  // (keeps it visually consistent with the rest of the theme) instead of a
  // hand-rolled double-line box in fixed NDN colours.
  FTheme.ResolveDialogRowColors(False, SubFg, SubBg);
  FTheme.ResolveDialogRowColors(True, SubSelFg, SubSelBg);
  EdgeColor := 0;
  TitleBg := 0;
  FTheme.DrawDialogFrame(AGrid, R, Cat.Title, []);
  if FSubmenuEdge then
  begin
    // The top and bottom frame rows stay characters; their corner cells take the
    // neighbouring line character, and the sides are edge lines on the item
    // cells that meet those lines (half-height edges in the frame rows), so no
    // cell is spent on the side frame.
    EdgeColor := AGrid[R.Top][R.Left].FgColor;
    TitleBg := AGrid[R.Top][R.Left].BgColor;
    for Y := R.Top to R.Bottom do
      if (Y = R.Top) or (Y = R.Bottom) then
      begin
        AGrid[Y][R.Left].CharValue := FrameLineChar(AGrid[Y][R.Left].CharValue);
        AGrid[Y][R.Right].CharValue := FrameLineChar(AGrid[Y][R.Right].CharValue);
      end;
  end;
  SubmenuContentLayout(FSubmenuEdge, R, ItemX, InnerW);

  // Drop shadow
  DrawDialogShadow(AGrid, R);

  for I := Level.Top to High(Cat.Items) do
  begin
    Y := R.Top + 1 + I - Level.Top;
    if Y >= R.Bottom then
      Break;
    Item := Cat.Items[I];
    if Item.IsSeparator then
    begin
      // The name sits in a gap of the line: "─ Name ─────".
      Line := SubmenuSeparatorLine(Item.SeparatorTitle, InnerW);
      // The header row carries the group colour in its text and leaves the
      // right column empty, which cuts the colour bands apart.
      if Item.PluginGroup > 0 then
        PutGridText(AGrid, ItemX, Y, Line, PluginGroupColor(Item.PluginGroup), SubBg)
      else
        PutGridText(AGrid, ItemX, Y, Line, SubFg, SubBg);
      Continue;
    end;

    ShortText := TopMenuItemShortcut(Item);
    if Length(ShortText) + 7 > InnerW then
      ShortText := '';
    Line := SubmenuItemLine(Item.Caption, ShortText, InnerW,
      (Length(Item.Children) = 0) and not Item.IsPluginItem and Assigned(FOnIsActionChecked) and FOnIsActionChecked(Item.Action));
    Cap := Item.Caption;
    if TextDisplayWidth(Cap) > InnerW - 2 then
      Cap := Copy(Cap, 1, TextFitChars(Cap, Max(InnerW - 2, 1)));

    IsSel := I = Level.Index;
    ResolveSubmenuRowColors(IsItemEnabled(Item), IsSel, SubFg, SubBg,
      SubSelFg, SubSelBg, cSubmenuDisabledFg, Fg, Bg);

    PutGridText(AGrid, ItemX, Y, Line, Fg, Bg);
    // The plugin's color band: one cell at the right edge of its rows.
    if Item.PluginGroup > 0 then
      PutGridText(AGrid, ItemX + InnerW - 1, Y, ' ', Fg, PluginGroupColor(Item.PluginGroup));

    // Mnemonic char in submenu: fixed dark red on whichever background the
    // row already has (idle or selected) - no background inversion, as in
    // the FAR/NDN submenu; never clashes since none of the eight themes'
    // dialog/cursor colours are reddish. Disabled rows skip the accent so
    // they stay uniformly dim.
    // HotPos is resolved once at load time (an '&' marker in a translated
    // caption can point past an earlier occurrence of the same letter).
    if (GMenuHighlight <> mhNever) and
       SubmenuHotCharVisible(Item.HotChar, Item.HotPos, Cap, IsItemEnabled(Item)) then
      PutGridText(AGrid, SubmenuHotCharCol(ItemX, Item.Caption, Item.HotPos), Y,
        Item.Caption[Item.HotPos], cSubmenuHotFg, Bg, [ccaBold]);
  end;
  if Length(Cat.Items) > Level.Visible then
  begin
    DrawDialogScrollBar(AGrid, R.Right, R.Top + 1, R.Bottom - 1, Level.Top,
      Length(Cat.Items), Level.Visible);
    // Marks on the frame next to the left corner: items hidden above / below.
    // They reuse the frame's own colours so every theme keeps its border look.
    MarkX := R.Left + 2;
    if SubmenuScrollUpMarkNeeded(Level.Top) then
      DrawBorderMark(AGrid, MarkX, R.Top, #$25B2);
    if SubmenuScrollDownMarkNeeded(Level.Top, Level.Visible, Length(Cat.Items)) then
      DrawBorderMark(AGrid, MarkX, R.Bottom, #$25BC);
  end;
  if FSubmenuEdge then
  begin
    // Added last: writing text into a cell replaces the cell and its edges.
    for Y := R.Top to R.Bottom do
    begin
      if Y = R.Top then
        Span := esLower
      else if Y = R.Bottom then
        Span := esUpper
      else
        Span := esFull;
      AddGridEdges(AGrid, R.Left, Y, [ceLeft], EdgeColor, 0, Span);
      AddGridEdges(AGrid, R.Right, Y, [ceRight], EdgeColor, 0, Span);
    end;
  end;
end;

function TTopMenuController.FindHotCategory(AChar: Char): Integer;
var
  I: Integer;
  C: Char;
begin
  Result := -1;
  if AChar = #0 then
    Exit;
  // Exact char first, then the same key on the other keyboard layout.
  for C in HotCandidates(AChar) do
    if C <> #0 then
      for I := 0 to High(FCategories) do
        if (FCategories[I].HotChar <> #0) and (HotUpper(FCategories[I].HotChar) = C) then
          Exit(I);
end;

function TTopMenuController.FindHotSubItem(AChar: Char): Integer;
var
  I: Integer;
  C: Char;
  Cat: TTopMenuCategory;
begin
  Result := -1;
  if (AChar = #0) or (FCategoryIndex < 0) or (FCategoryIndex > High(FCategories)) then
    Exit;
  Cat := CurrentMenu;
  for C in HotCandidates(AChar) do
  begin
    if C = #0 then
      Continue;
    for I := 0 to High(Cat.Items) do
    begin
      if Cat.Items[I].IsSeparator then
        Continue;
      if not IsItemEnabled(Cat.Items[I]) then
        Continue;
      if (Cat.Items[I].HotChar <> #0) and (HotUpper(Cat.Items[I].HotChar) = C) then
        Exit(I);
    end;
  end;
end;

function TTopMenuController.HandleInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  Result := False;
  if not FActive then
  begin
    // A single Alt release (without character) activates the menu; the
    // keymap's TopMenu key (F9) is the host's (TDualPanelWindow.HandleInput).
    if TopMenuAltReleaseActivates(AKey, AKeyChar, AShift) then
    begin
      ActivateMenu(PanelCategory, False);
      AKey := 0;
      Result := True;
      Exit;
    end;
    // Pass all Alt+Character combinations to Panel Quick Search
    Exit;
  end;

  Result := True;

  // Esc or a second Alt press toggles the menu off (the TopMenu key too,
  // in the host).
  if TopMenuActiveDismisses(AKey, AKeyChar, AShift) then
  begin
    if (AKey = vkEscape) and CloseChild then
    begin
      if Assigned(FOnInvalidate) then
        FOnInvalidate;
    end
    else
      DeactivateMenu;
    AKey := 0;
    Exit;
  end;

  if HandleNavigationKey(AKey) then
  begin
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
    AKey := 0;
    Exit;
  end;

  // Enter executes selected submenu item
  if AKey = vkReturn then
  begin
    if FSubmenuOpen and (FCategoryIndex <= High(FCategories)) then
    begin
      if (FLevel.Index >= 0) and (FLevel.Index <= High(CurrentMenu.Items)) then
        ExecuteItem(CurrentMenu.Items[FLevel.Index]);
    end
    else
    begin
      FSubmenuOpen := True;
      SnapSubmenuToSelectable;
    end;
    AKey := 0;
    Exit;
  end;

  // Mnemonic hotkey: a category letter on the bar, or an item letter of the
  // open dropdown. With a dropdown open its own items win: the category
  // letters overlap item letters heavily (e.g. Files > Copy vs Commands), and
  // a letter that is lit up in the open dropdown must do what it shows. With
  // the dropdown closed only the bar's letters act, so an item that is not
  // on screen never runs.
  if AKeyChar <> #0 then
    HandleMnemonicKey(AKeyChar);

  AKey := 0;
  AKeyChar := #0;
end;

// Left/Right between categories, Home/End/PgUp/PgDn to the first or last
// item of an open dropdown (else the first or last category), Down/Up inside
// the dropdown. True when AKey was one of these; the caller redraws.
function TTopMenuController.HandleNavigationKey(AKey: Word): Boolean;
begin
  Result := True;
  case AKey of
    vkLeft:
      begin
        if CloseChild then
          Exit;
        if FCategoryIndex > 0 then
          Dec(FCategoryIndex)
        else
          FCategoryIndex := High(FCategories);
        FLevel.Index := 0;
        SnapSubmenuToSelectable;
      end;
    vkRight:
      begin
        if OpenChild or (Length(FParents) > 0) then
          Exit;
        if FCategoryIndex < High(FCategories) then
          Inc(FCategoryIndex)
        else
          FCategoryIndex := 0;
        FLevel.Index := 0;
        SnapSubmenuToSelectable;
      end;
    vkHome, vkEnd, vkPrior, vkNext:
      if FSubmenuOpen then
        MoveSubmenuToEdge((AKey = vkHome) or (AKey = vkPrior))
      else
      begin
        if (AKey = vkHome) or (AKey = vkPrior) then
          FCategoryIndex := 0
        else
          FCategoryIndex := High(FCategories);
        FLevel.Index := 0;
      end;
    vkDown:
      if not FSubmenuOpen then
      begin
        FSubmenuOpen := True;
        SnapSubmenuToSelectable;
      end
      else
        MoveSubmenuCursor(1);
    vkUp:
      if FSubmenuOpen then
        MoveSubmenuCursor(-1);
  else
    Result := False;
  end;
end;

function TTopMenuController.HandleMnemonicKey(AKeyChar: Char): Boolean;
var
  HotCat, HotSub: Integer;
begin
  Result := True;
  HotSub := -1;
  if FSubmenuOpen then
    HotSub := FindHotSubItem(AKeyChar);

  HotCat := -1;
  if (HotSub < 0) and (Length(FParents) = 0) then
    HotCat := FindHotCategory(AKeyChar);
  if HotCat >= 0 then
    ActivateMenu(HotCat, True)
  else if HotSub >= 0 then
  begin
    FLevel.Index := HotSub;
    ExecuteItem(CurrentMenu.Items[HotSub]);
  end
  else
    Result := False;
end;

function TTopMenuController.HandleTopBarClick(ACol: Integer): Boolean;
var
  I, X, ItemW: Integer;
begin
  Result := True;
  X := 1;
  for I := 0 to High(FCategories) do
  begin
    ItemW := CategoryWidth(I);
    if (ACol >= X) and (ACol < X + ItemW) then
    begin
      if FActive and (FCategoryIndex = I) and FSubmenuOpen then
        DeactivateMenu
      else
      begin
        ActivateMenu(I, True);
        FBarPressed := True;
      end;
      Exit;
    end;
    Inc(X, ItemW);
  end;
  DeactivateMenu;
end;

function TTopMenuController.HandleSubmenuClick(ACol, ARow: Integer): Boolean;
var
  Idx: Integer;
begin
  Result := True;
  if not SelectLevelAt(ACol, ARow, False) then
  begin
    // Click outside submenu closes it.
    DeactivateMenu;
    Exit;
  end;
  // An item runs when the button is released over it (HandleMouseUp), so the press
  // only selects it and a drag can still move to another item.
  Idx := ARow - (FLevel.Bounds.Top + 1) + FLevel.Top;
  if (ARow > FLevel.Bounds.Top) and (ARow < FLevel.Bounds.Bottom) and
     (Idx >= 0) and (Idx <= High(CurrentMenu.Items)) and
     IsItemEnabled(CurrentMenu.Items[Idx]) then
  begin
    FLevel.Index := Idx;
    FBarPressed := True;
  end;
end;

function TTopMenuController.TitlePadding: Integer;
var
  I, Full: Integer;
begin
  Result := 2;
  if FBarWidth <= 0 then
    Exit;
  Full := 1;
  for I := 0 to High(FCategories) do
    Inc(Full, TextDisplayWidth(FCategories[I].Title) + 2);
  if Full > FBarWidth then
    Result := 1;
end;

function TTopMenuController.CategoryWidth(AIndex: Integer): Integer;
begin
  Result := TextDisplayWidth(FCategories[AIndex].Title) + TitlePadding;
end;

function TTopMenuController.CategoryLeft(AIndex: Integer): Integer;
var
  I: Integer;
begin
  Result := 1;
  for I := 0 to AIndex - 1 do
    Inc(Result, CategoryWidth(I));
end;

function TTopMenuController.LabelsEndCol: Integer;
begin
  Result := CategoryLeft(Length(FCategories));
end;

function TTopMenuController.HandleClick(ACol, ARow: Integer): Boolean;
begin
  if ARow = 0 then
    Exit(HandleTopBarClick(ACol));
  if FActive and FSubmenuOpen then
    Exit(HandleSubmenuClick(ACol, ARow));
  Result := False;
end;

end.

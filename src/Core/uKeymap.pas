unit uKeymap;

{ Keymap configuration, profile definitions (NDN / FAR), and JSON file loader:
  customizable keybindings with multiple hot-keys per action. }

interface

uses
  System.SysUtils, System.Classes, System.UITypes, System.JSON, System.IOUtils,
  System.Generics.Collections, uResourceAccess;

type
  TKeymapAction = (
    kaNone,
    kaHelp,
    kaPack,
    kaUserMenu,
    kaUnpack,
    kaView,
    kaEdit,
    kaCopy,
    kaMove,
    kaRename,
    kaCopyInPlace,          // Shift+F5 - copy file into the same directory under a new name
    kaMkDir,
    kaCreateLink,
    kaEditLink,             // Alt+Shift+F6 - change the target of a link
    kaLinksRelative,        // marked links get targets relative to their folder
    kaLinksAbsolute,        // marked links get absolute targets
    kaCompareFiles,
    kaRecycleBin,
    kaRestore,
    kaDelete,
    kaWipe,
    kaDeletePermanent,      // Shift+Del - delete selected items bypassing the Recycle Bin
    kaQuit,
    kaFind,
    kaSwapPanels,
    kaEqualPanelWidths,     // Ctrl+Num5 - both panels the same width
    kaSplitLeft,            // Ctrl+Alt+Left - the border between the panels one column left
    kaSplitRight,           // Ctrl+Alt+Right - the border one column right
    kaEqualizeOtherPanel,   // Ctrl+] - other panel := active URI
    kaEqualizeActivePanel,  // Ctrl+[ - active panel := other URI
    kaCursorToSameName,     // Ctrl+Alt+M - other panel cursor := row named like the active cursor row
    kaReopenTab,
    kaClosedTabs,
    kaClearClosedTabs,
    kaDuplicateTab,
    kaNamedProfile,
    kaNamePanelTab,
    kaResetPanelTabName,
    kaColorPanelTab,
    kaPairedFolders,        // Ctrl+Alt+P - a step into a subfolder / up is repeated in the other panel
    kaGroupBy,              // Ctrl+Alt+G - group the rows by type / by date / not at all
    kaInfoPanel,
    kaColumnMode,
    kaSortMenu,
    kaConsoleToggle,
    kaDriveRoot,
    kaDriveLeft,
    kaDriveRight,
    kaRefresh,
    kaSelectAll,
    kaInvertSelection,
    kaHistoryBack,
    kaHistoryForward,
    kaFolderHistory,
    kaFolderFrecent,
    kaFileHistory, // Alt+F11 -- files opened with F3/F4
    kaCmdHistory,
    kaApplyCommand, // Ctrl+G -- ask for a command and run it on the selected files
    kaFolderHotlist,
    kaFolderHotlistAdd,
    kaBranchView,
    kaLiveFilter,
    kaTogglePanelLeft,
    kaTogglePanelRight,
    kaSortByName,
    kaSortByExt,
    kaSortByDate,
    kaSortBySize,
    kaSortUnsorted,
    kaSortByCreated,
    kaSortByAccessed,
    kaCopyFullPath,
    kaInsertItemName,
    kaInsertItemPath,
    kaInsertPanelPath,
    kaInsertOtherPanelPath,
    kaRunDetached,
    kaRunInBackground,
    kaRunInNewTab,
    kaFocusCmdLine,
    kaClearCmdLine,
    kaNewTab,
    kaCloseTab,
    kaNextTab,
    kaSelectByMask,
    kaUnselectByMask,
    kaDirSync,
    kaJobList,
    kaNewTerminal,
    kaNewFile,
    kaQuickView,
    kaSyncConsoleDir,      // Ctrl+Shift+O - push active panel's dir into the console
    kaFolderUp,            // Ctrl+PgUp - up one level, like Enter on ".."
    kaFolderDown,          // Ctrl+PgDn - enter the folder, or the file as an archive
    kaFolderTree,          // Alt+F10 - folder tree of the drive over the active panel
    kaSelectConsoleProfile, // Ctrl+Alt+O - pick shell for the Ctrl+O background console
    kaToggleHidden,        // Ctrl+H - show/hide Hidden & System files in panel listing
    // Ctrl+Shift+F1..F6 - jump straight to a column mode, no menu needed
    // (mirrors kaSortByName..kaSortBySize's Ctrl+F3..F6 direct-sort pattern).
    kaColumnBrief,
    kaColumnSize,
    kaColumnDate,
    kaColumnFull,
    kaColumnCreated,
    kaColumnTypes,
    // Ctrl+Shift+F7 - Options > Columns... dialog.
    kaColumnsConfig,
    // Edit menu clipboard (Ctrl+C/X/V): files on panels, text in cmdline.
    kaEditCopy,
    kaEditCut,
    kaEditPaste,
    kaWorkspaceLibrary,
    kaWorkspaceSave,
    kaNewWorkspace, // Ctrl+Shift+W -- new workspace tab
    kaNextPanelTab, // Alt+PgDn -- next tab of the active panel
    kaPrevPanelTab, // Alt+PgUp -- previous tab of the active panel
    kaRestoreSelection, // Ctrl+M -- selection as it was before it was last cleared
    kaTogglePassivePanel, // Ctrl+P -- hide / show the inactive panel
    kaUnselectAll, // Shift+Gray - -- deselect all files
    kaSetAttributes,
    kaProperties, // Alt+Enter -- OS Properties window
    kaSshConnections,
    kaAssociations,
    kaCompareFolders, // Ctrl+Shift+C -- select what differs between panels
    kaExternalView,   // Alt+F3 -- external viewer
    kaExternalEdit,   // Alt+F4 -- external editor
    kaCopyItemName,   // Ctrl+Shift+Ins -- copy item name(s) only (no path)
    kaQuickSearch,    // unbound by default -- open the quick search field without Alt
    kaShellContextMenu, // Shift+F10 / Menu -- Windows context menu for the selection
    kaFindToWorkspace,  // Ctrl+Alt+F7 -- link the found (or marked) items in the Workspace panel
    kaToggleTabLock,    // Ctrl+Alt+T -- lock or unlock the active panel tab
    // Viewer / editor (contexts kcDocument, kcViewer, kcMarkdown, kcEditor --
    // see KeymapActionContext).
    kaDocToggleEdit, // F6 -- viewer <-> editor
    kaDocHex, // F4 / Ctrl+H -- hex <-> text
    kaDocMarkdown, // Ctrl+M -- Markdown render <-> raw text
    kaDocEncodingNext, // F8 -- next encoding
    kaDocEncoding, // Shift+F8 -- encoding dialog
    kaDocGotoLine, // Alt+F8 -- go to line
    kaDocFind, // F7 / Ctrl+F -- find (Ctrl+F7 too: the Viewer has no replace)
    kaDocFindNext, // Shift+F7 / F3 -- find next
    kaDocFindPrev, // Alt+F7 / Shift+F3 -- find previous
    kaDocCopy, // Ctrl+C / Ctrl+Ins -- copy selection or line
    kaDocSelectAll, // Ctrl+A -- select all
    kaDocClearSelection, // Ctrl+U -- clear selection
    kaDocClose, // Esc / F10 -- close
    kaViewerWordWrap, // F2 -- word wrap (not in Markdown)
    kaViewerFollow, // Ctrl+Shift+F -- keep the view at the end of a growing file
    kaMarkdownSource, // F4 in Markdown -- rendered <-> source
    kaEditorSave, // F2 / Ctrl+S -- save
    kaEditorReplace, // Ctrl+F7 -- replace
    kaEditorPaste, // Ctrl+V / Shift+Ins -- paste
    kaEditorCut, // Ctrl+X / Ctrl+Del / Shift+Del -- cut selection or line
    kaEditorUndo, // Ctrl+Z -- undo
    kaEditorRedo, // Ctrl+Shift+Z -- redo
    kaEditorDeleteLine, // Ctrl+Y / Ctrl+D -- delete line (Far)
    kaEditorDeleteToEol, // Ctrl+K -- delete to end of line
    kaEditorInsertLine, // Ctrl+N -- insert a blank line below
    kaEditorSortLines, // Ctrl+Alt+S -- sort lines of the selection (or file) ascending
    kaEditorSortLinesDesc, // Ctrl+Alt+Shift+S -- sort descending
    kaEditorUniqueLines, // Ctrl+Alt+U -- remove repeated lines
    kaEditorReflow, // Ctrl+Alt+F -- fill paragraphs to a width
    kaEditorShiftRight, // Alt+Right -- indent the lines
    kaEditorShiftLeft, // Alt+Left -- outdent the lines
    kaEditorToggleMarks, // Ctrl+Shift+8
    kaEditorBookmarkToggle, // Ctrl+F2 -- set / clear the bookmark of the cursor line
    kaEditorBookmarkNext, // Ctrl+Shift+F2 -- go to the next bookmark
    kaEditorBookmarkPrev, // Ctrl+Alt+F2 -- go to the previous bookmark
    kaEditorBookmarkList, // Ctrl+Alt+B -- list of the bookmarks, jump to one
    kaEditorAutoIndent, // Ctrl+Alt+I -- auto-indent on Enter on / off
    kaEditorChangeCase, // Ctrl+Alt+C -- upper / lower / title case of the selection or word
    kaEditorAlignLeft, // Ctrl+Alt+L -- text of the selected lines flush left
    kaEditorAlignCenter, // Ctrl+Alt+E -- text of the selected lines centered
    kaEditorAlignRight, // Ctrl+Alt+R -- text of the selected lines flush right
    kaEditorSoftWrap,
    kaEditorAutoWrap, // Ctrl+Alt+W -- wrap lines being typed at the format width on / off
    kaEditorIncSearch, // Ctrl+Alt+T -- incremental search: the text found as it is typed
    kaEditorDrawLines, // Ctrl+Alt+D -- draw single / double box lines with the arrow keys
    // Global (context kcGlobal, with kaHelp, kaNextTab, kaNewTerminal and
    // kaSelectConsoleProfile): every window, unless its own context binds
    // the same keys.
    kaPrevTab, // Ctrl+Alt+PgUp -- previous workspace
    kaTopMenu, // F9 -- top menu
    kaCommandPalette, // Shift+F9 -- find a menu command by name
    kaAppQuit, // Alt+X -- quit (kaQuit is F10 on the panels only)
    kaAppConsoleToggle, // Ctrl+O -- panels <-> console (kaConsoleToggle is Esc on the panels)
    kaZoomReset, // Ctrl+0 -- zoom back to 100%
    kaReloadKeymap, // Ctrl+Alt+K -- reload keymap.json
    kaToggleFullscreen, // F11 -- the window to full screen and back
    kaToggleMouse, // Ctrl+Shift+M -- text terminal: mouse reporting off / on
    // Panel Console and terminal alike (kcShell).
    kaShellHistory, // Alt+F8 -- command history picker
    kaShellSelectAll, // Ctrl+A -- select all
    kaShellCopyOrInterrupt, // Ctrl+C -- copy the selection, else interrupt
    kaShellCopy, // Ctrl+Ins -- copy the selection
    kaShellPaste, // Ctrl+V / Shift+Ins -- paste
    kaShellFind, // Ctrl+Shift+F -- search the output
    kaShellFindNext, // F3 -- next match (while a search is set)
    kaShellFindPrev, // Shift+F3 -- previous match (while a search is set)
    // Panel Console (kcConsole).
    kaConsoleSyncDir, // Ctrl+Shift+O -- the panel follows the console's folder
    kaPluginsMenu
  );

  TKeyBinding = record
    Key: Word;
    Shift: Boolean;
    Alt: Boolean;
    Ctrl: Boolean;
  end;

  TKeymapProfile = record
    Name: string;
    Bindings: array[TKeymapAction] of TArray<TKeyBinding>;
  end;

  /// <summary>Where an action applies. A window looks a keystroke up along a
  /// chain of contexts, most specific first (the editor: Editor, Document,
  /// Global), so one chord can mean different actions in different windows
  /// (Ctrl+H: ToggleHidden on panels, DocHex in a document) and a specific
  /// context can override a general one (Markdown F4 over Document F4).</summary>
  TKeymapContext = (
    kcGlobal,    // everywhere
    kcPanels,    // file panels
    kcDocument,  // viewer and editor alike
    kcViewer,    // viewer only
    kcMarkdown,  // rendered Markdown view (above kcViewer)
    kcEditor,    // editor only
    kcConsole,   // Panel Console (Ctrl+O)
    kcTerminal,  // terminal workspace
    kcShell      // Panel Console and terminal alike (below kcConsole / kcTerminal)
  );

/// <summary>The one context AAction belongs to.</summary>
function KeymapActionContext(AAction: TKeymapAction): TKeymapContext;
/// <summary>First action bound to AKey + Shift/Ctrl/Alt of AShiftState,
/// looking through AChain's contexts in order (most specific first); kaNone
/// if none. Modifiers must match exactly; mouse flags are ignored.</summary>
function MatchActionIn(const AProfile: TKeymapProfile;
  const AChain: array of TKeymapContext; AKey: Word; AShiftState: TShiftState): TKeymapAction;
/// <summary>The key code to look AKey up by: FMX sometimes reports a letter
/// or digit only as the typed character (AKey = 0), which then stands for
/// its key. Ord('o') and the like are other keys (vkDivide) and stay.</summary>
function KeymapLookupKey(AKey: Word; AKeyChar: Char): Word;
/// <summary>Ctrl+Alt+K in the Global context: reload keymap.json. Checked
/// before a panel or the command line sees the letter.</summary>
function IsReloadKeymapShortcut(const AProfile: TKeymapProfile; AKey: Word;
  AKeyChar: Char; AShiftState: TShiftState): Boolean;
/// <summary>The Global action (kcGlobal) for this keystroke in a window whose
/// own contexts are AChain, or kaNone: the window's contexts come first, so
/// a key they bind stays theirs. AKey goes through KeymapLookupKey.</summary>
function MatchGlobalActionIn(const AProfile: TKeymapProfile;
  const AChain: TArray<TKeymapContext>; AKey: Word; AKeyChar: Char;
  AShiftState: TShiftState): TKeymapAction;
/// <summary>The Global actions that stay with the host window while a console
/// hands every other key to its program: leaving the console, full screen,
/// switching tabs and opening a new terminal.</summary>
function IsKeyboardCaptureExitAction(AAction: TKeymapAction): Boolean;
/// <summary>MatchActionIn against ActiveKeymap.</summary>
function MatchActiveActionIn(const AChain: array of TKeymapContext; AKey: Word;
  AShiftState: TShiftState): TKeymapAction;

function KeyBinding(AKey: Word; AShift: Boolean = False; AAlt: Boolean = False; ACtrl: Boolean = False): TKeyBinding;
procedure AddBinding(var AProfile: TKeymapProfile; AAction: TKeymapAction; const ABinding: TKeyBinding);
/// <summary>Parses a single key token ("F1", "Delete", "A", ...) into a VK code.
/// Returns 0 if unrecognized. Exposed for uKeymapRegistry's key-combo parser.</summary>
function StringToVK(const S: string): Word;
/// <summary>Resolves an action name (as used in keymap.json / KEYMAP_ACTION_NAMES,
/// e.g. "Copy", "Delete") to its TKeymapAction. Returns False for kaNone/unknown names.</summary>
function TryKeymapActionByName(const AName: string; out AAction: TKeymapAction): Boolean;
/// <summary>Display name for an action, e.g. kaCopy -> "Copy". See uKeymap.pas's
/// private KEYMAP_ACTION_NAMES for the full table.</summary>
function KeymapActionDisplayName(AAction: TKeymapAction): string;
/// <summary>Inverse of StringToVK - canonical display token for a VK code
/// (e.g. vkF5 -> "F5", Ord('C') -> "C"). Falls back to "Key<code>" for a code
/// StringToVK does not recognize, so round-tripping never silently drops it.</summary>
function VKToDisplayString(AKey: Word): string;
/// <summary>"Ctrl+Shift+F5" style label for one binding.</summary>
function KeyBindingToStr(const ABinding: TKeyBinding): string;
/// <summary>Bindings joined with "; ", e.g. "Ctrl+C; F5". '' for no bindings.</summary>
function BindingsToStr(const ABindings: TArray<TKeyBinding>): string;
function SameKeyBinding(const A, B: TKeyBinding): Boolean;
/// <summary>Independent deep copy. AProfile.Bindings are dynamic arrays, so a
/// plain := only copies the reference - code that builds a working copy to
/// edit (e.g. the Keymap settings dialog) must clone first, or in-place
/// mutation of the copy would corrupt the shared ActiveKeymap cache too.</summary>
function CloneKeymapProfile(const ASrc: TKeymapProfile): TKeymapProfile;

type
  TKeymapOverlayProc = reference to procedure(var AProfile: TKeymapProfile);
var
  /// <summary>Set by uKeymapRegistry at unit init so ReloadKeymap can apply
  /// plugin-registered overrides without a circular unit dependency.</summary>
  GKeymapOverlayHook: TKeymapOverlayProc;

function GetDefaultNDNProfile: TKeymapProfile;
function GetDefaultFARProfile: TKeymapProfile;

function ParseKeymapJson(const AJsonText: string; out AProfile: TKeymapProfile): Boolean;
/// <summary>Overrides hotkeys on top of an already-loaded AProfile - see
/// implementation for details.</summary>
function MergeKeymapJson(const AJsonText: string; var AProfile: TKeymapProfile): Boolean;
function LoadKeymapFromFile(const APath: string = ''): TKeymapProfile;
function GetDefaultKeymapPath: string;
/// <summary>Serializes AProfile's bindings to the same JSON shape ParseKeymapJson /
/// MergeKeymapJson read back (see ApplyBindingsFromRootObj) - the inverse of
/// LoadKeymapFromFile's merge direction.</summary>
function KeymapProfileToJson(const AProfile: TKeymapProfile): string;
/// <summary>Only the actions whose keys differ from the built-in profile, in
/// the shape MergeKeymapJson reads back. An action left without keys is written
/// as an empty list. Actions not listed keep whatever the built-in profile
/// binds, also after an update that changes those defaults.</summary>
function KeymapOverridesToJson(const AProfile: TKeymapProfile): string;
/// <summary>Writes KeymapOverridesToJson(AProfile) to APath (GetDefaultKeymapPath
/// when blank) as the user's keymap.json override; does not reload the cache
/// (call ReloadKeymap after, if the change should take effect immediately).</summary>
procedure SaveKeymapProfile(const AProfile: TKeymapProfile; const APath: string = '');
/// <summary>Loads the built-in default profile from the KEYMAP_DEFAULT RCDATA
/// resource (config/keymap.json, embedded via MTN2.rc); falls back to the
/// hardcoded GetDefaultNDNProfile if the resource is missing/unparsable.</summary>
function LoadDefaultKeymapProfile: TKeymapProfile;

/// <summary>Cached profile - load once; use ReloadKeymap to refresh.</summary>
function ActiveKeymap: TKeymapProfile;
/// <summary>Force reload: starts from the embedded default (LoadDefaultKeymapProfile),
/// then - if a user keymap.json exists at APath (or the config dir when APath
/// is blank) - overrides hotkeys from that file on top of it. Result = True
/// when such a user file was found and applied.</summary>
function ReloadKeymap(const APath: string = ''): Boolean;
/// <summary>True after at least one successful/failed load into the cache.</summary>
function KeymapCacheLoaded: Boolean;

function MatchAction(const AProfile: TKeymapProfile; AKey: Word; AShiftState: TShiftState): TKeymapAction;
/// <summary>Match against ActiveKeymap (cached).</summary>
function MatchActiveAction(AKey: Word; AShiftState: TShiftState): TKeymapAction;
/// <summary>Diagnostics: times LoadKeymapFromFile was invoked (tests).</summary>
function KeymapFileLoadCount: Integer;

/// <summary>Short F-bar label for an action (empty = not shown on F1-F10 bar).</summary>
function KeymapFBarShortLabel(AAction: TKeymapAction): string;
/// <summary>Compact key name for menus and the F-bar: "Ins", "Del", "Esc",
/// "PgUp", "Num+" where VKToDisplayString says "Insert", "Delete", ...</summary>
function VKToShortString(AKey: Word): string;
/// <summary>"Ctrl+Shift+Ins" style label for one binding, compact key names.</summary>
function KeyBindingToShortStr(const ABinding: TKeyBinding): string;
/// <summary>The first AMax bindings of AAction joined with " / " for a menu
/// ("Ctrl+C / Ctrl+Ins"); '' when it has none.</summary>
function KeymapShortcutText(const AProfile: TKeymapProfile; AAction: TKeymapAction;
  AMax: Integer = 2): string;

const
  // OEM bracket/grave keys (Winapi VK_OEM_4 / VK_OEM_6 / VK_OEM_3); not in System.UITypes.
  vkOemOpenBrackets  = 219; // [
  vkOemCloseBrackets = 221; // ]
  vkOemGrave         = 192; // `

  // Legacy constants retained for compatibility
  kmHelp        = vkF1;
  kmPack        = vkF1;
  kmUserMenu    = vkF2;
  kmUnpack      = vkF2;
  kmView        = vkF3;
  kmEdit        = vkF4;
  kmCopy        = vkF5;
  kmMove        = vkF6;
  kmRename      = vkF6;
  kmMkDir       = vkF7;
  kmDelete      = vkF8;
  kmQuit        = vkF10;
  kmFind        = vkF7;
  kmSwitchSide  = vkTab;
  kmColumnMode  = vkOemGrave;
  kmInfoPanel   = Ord('L');
  kmSwapPanels  = Ord('U');
  kmCmdFocus    = vkDown;
  kmConsole     = Ord('O');

implementation

uses
  System.Math, uConfigLocation, uVfsUtils;

function KeyBinding(AKey: Word; AShift: Boolean; AAlt: Boolean; ACtrl: Boolean): TKeyBinding;
begin
  Result.Key := AKey;
  Result.Shift := AShift;
  Result.Alt := AAlt;
  Result.Ctrl := ACtrl;
end;

procedure AddBinding(var AProfile: TKeymapProfile; AAction: TKeymapAction; const ABinding: TKeyBinding);
var
  Len: Integer;
begin
  Len := Length(AProfile.Bindings[AAction]);
  SetLength(AProfile.Bindings[AAction], Len + 1);
  AProfile.Bindings[AAction][Len] := ABinding;
end;

type
  TKeyAlias = record
    Name: string;
    VK: Word;
  end;

const
  KeyAliases: array[0..78] of TKeyAlias = (
    (Name: 'F1'; VK: vkF1), (Name: 'F2'; VK: vkF2), (Name: 'F3'; VK: vkF3),
    (Name: 'F4'; VK: vkF4), (Name: 'F5'; VK: vkF5), (Name: 'F6'; VK: vkF6),
    (Name: 'F7'; VK: vkF7), (Name: 'F8'; VK: vkF8), (Name: 'F9'; VK: vkF9),
    (Name: 'F10'; VK: vkF10), (Name: 'F11'; VK: vkF11), (Name: 'F12'; VK: vkF12),
    (Name: 'ESC'; VK: vkEscape), (Name: 'ESCAPE'; VK: vkEscape),
    (Name: 'LEFT'; VK: vkLeft), (Name: 'RIGHT'; VK: vkRight),
    (Name: 'UP'; VK: vkUp), (Name: 'DOWN'; VK: vkDown),
    (Name: 'BACKSLASH'; VK: vkBackSlash), (Name: '\'; VK: vkBackSlash),
    (Name: '['; VK: vkOemOpenBrackets), (Name: 'OEM4'; VK: vkOemOpenBrackets),
    (Name: 'OPENBRACKET'; VK: vkOemOpenBrackets),
    (Name: ']'; VK: vkOemCloseBrackets), (Name: 'OEM6'; VK: vkOemCloseBrackets),
    (Name: 'CLOSEBRACKET'; VK: vkOemCloseBrackets),
    (Name: '`'; VK: vkOemGrave), (Name: 'OEM3'; VK: vkOemGrave),
    (Name: 'GRAVE'; VK: vkOemGrave), (Name: 'TILDE'; VK: vkOemGrave),
    (Name: 'TAB'; VK: vkTab),
    (Name: 'INSERT'; VK: vkInsert), (Name: 'INS'; VK: vkInsert),
    (Name: 'DELETE'; VK: vkDelete), (Name: 'DEL'; VK: vkDelete),
    (Name: 'HOME'; VK: vkHome), (Name: 'END'; VK: vkEnd),
    (Name: 'PRIOR'; VK: vkPrior), (Name: 'PAGEUP'; VK: vkPrior), (Name: 'PGUP'; VK: vkPrior),
    (Name: 'NEXT'; VK: vkNext), (Name: 'PAGEDOWN'; VK: vkNext), (Name: 'PGDN'; VK: vkNext),
    (Name: 'ENTER'; VK: vkReturn), (Name: 'RETURN'; VK: vkReturn),
    (Name: 'NUMPAD+'; VK: vkAdd), (Name: 'NUM+'; VK: vkAdd),
    (Name: '+'; VK: vkAdd), (Name: 'ADD'; VK: vkAdd),
    (Name: 'NUMPAD-'; VK: vkSubtract), (Name: 'NUM-'; VK: vkSubtract),
    (Name: '-'; VK: vkSubtract), (Name: 'SUBTRACT'; VK: vkSubtract),
    (Name: 'NUMPAD*'; VK: vkMultiply), (Name: 'NUM*'; VK: vkMultiply),
    (Name: '*'; VK: vkMultiply), (Name: 'MULTIPLY'; VK: vkMultiply),
    (Name: '/'; VK: vkSlash), (Name: 'SLASH'; VK: vkSlash), (Name: 'OEM2'; VK: vkSlash),
    (Name: ','; VK: vkComma), (Name: 'COMMA'; VK: vkComma),
    (Name: '.'; VK: vkPeriod), (Name: 'PERIOD'; VK: vkPeriod), (Name: 'DOT'; VK: vkPeriod),
    (Name: 'SEMICOLON'; VK: vkSemicolon), (Name: 'OEM1'; VK: vkSemicolon),
    (Name: ''''; VK: vkQuote), (Name: 'QUOTE'; VK: vkQuote), (Name: 'OEM7'; VK: vkQuote),
    (Name: '='; VK: vkEqual), (Name: 'EQUAL'; VK: vkEqual), (Name: 'EQUALS'; VK: vkEqual),
    (Name: 'MINUS'; VK: vkMinus),
    (Name: 'BACKSPACE'; VK: vkBack), (Name: 'BKSP'; VK: vkBack),
    (Name: 'APPS'; VK: vkApps), (Name: 'MENU'; VK: vkApps), (Name: 'CONTEXTMENU'; VK: vkApps)
  );

function StringToVK(const S: string): Word;
var
  UpperS: string;
  I: Integer;
begin
  UpperS := UpperCase(Trim(S));
  for I := Low(KeyAliases) to High(KeyAliases) do
    if KeyAliases[I].Name = UpperS then
      Exit(KeyAliases[I].VK);
  if (Length(UpperS) = 4) and UpperS.StartsWith('NUM') and CharInSet(UpperS[4], ['0'..'9']) then
    Result := vkNumpad0 + Ord(UpperS[4]) - Ord('0')
  else if (Length(UpperS) = 7) and UpperS.StartsWith('NUMPAD') and CharInSet(UpperS[7], ['0'..'9']) then
    Result := vkNumpad0 + Ord(UpperS[7]) - Ord('0')
  else if Length(UpperS) = 1 then
    Result := Ord(UpperS[1])
  else
    Result := 0;
end;

function VKToDisplayString(AKey: Word): string;
begin
  case AKey of
    vkF1: Result := 'F1';
    vkF2: Result := 'F2';
    vkF3: Result := 'F3';
    vkF4: Result := 'F4';
    vkF5: Result := 'F5';
    vkF6: Result := 'F6';
    vkF7: Result := 'F7';
    vkF8: Result := 'F8';
    vkF9: Result := 'F9';
    vkF10: Result := 'F10';
    vkF11: Result := 'F11';
    vkF12: Result := 'F12';
    vkEscape: Result := 'Escape';
    vkLeft: Result := 'Left';
    vkRight: Result := 'Right';
    vkUp: Result := 'Up';
    vkDown: Result := 'Down';
    vkBackSlash: Result := 'Backslash';
    vkOemOpenBrackets: Result := '[';
    vkOemCloseBrackets: Result := ']';
    vkOemGrave: Result := '`';
    vkTab: Result := 'Tab';
    vkInsert: Result := 'Insert';
    vkDelete: Result := 'Delete';
    vkHome: Result := 'Home';
    vkEnd: Result := 'End';
    vkPrior: Result := 'PageUp';
    vkNext: Result := 'PageDown';
    vkReturn: Result := 'Enter';
    vkAdd: Result := '+';
    vkSubtract: Result := '-';
    vkMultiply: Result := '*';
    vkNumpad0..vkNumpad9: Result := 'Num' + Chr(Ord('0') + AKey - vkNumpad0);
    vkApps: Result := 'Menu';
    // '-' parses as the numpad key and ';' separates bindings in the key
    // field, so those two use names.
    vkSlash: Result := '/';
    vkComma: Result := ',';
    vkPeriod: Result := '.';
    vkSemicolon: Result := 'Semicolon';
    vkQuote: Result := '''';
    vkEqual: Result := '=';
    vkMinus: Result := 'Minus';
  else
    if (AKey >= Ord('0')) and (AKey <= Ord('9')) then
      Result := Chr(AKey)
    else if (AKey >= Ord('A')) and (AKey <= Ord('Z')) then
      Result := Chr(AKey)
    else
      Result := 'Key' + IntToStr(AKey);
  end;
end;

function KeyBindingToStr(const ABinding: TKeyBinding): string;
begin
  Result := '';
  if ABinding.Ctrl then
    Result := Result + 'Ctrl+';
  if ABinding.Alt then
    Result := Result + 'Alt+';
  if ABinding.Shift then
    Result := Result + 'Shift+';
  Result := Result + VKToDisplayString(ABinding.Key);
end;

function BindingsToStr(const ABindings: TArray<TKeyBinding>): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(ABindings) do
  begin
    if I > 0 then
      Result := Result + '; ';
    Result := Result + KeyBindingToStr(ABindings[I]);
  end;
end;

function SameKeyBinding(const A, B: TKeyBinding): Boolean;
begin
  Result := (A.Key = B.Key) and (A.Shift = B.Shift) and (A.Alt = B.Alt) and (A.Ctrl = B.Ctrl);
end;

function CloneKeymapProfile(const ASrc: TKeymapProfile): TKeymapProfile;
var
  Act: TKeymapAction;
begin
  Result.Name := ASrc.Name;
  for Act := Low(TKeymapAction) to High(TKeymapAction) do
    Result.Bindings[Act] := Copy(ASrc.Bindings[Act]);
end;

function GetDefaultNDNProfile: TKeymapProfile;
var
  Act: TKeymapAction;
begin
  Result.Name := 'NDN';
  for Act := Low(TKeymapAction) to High(TKeymapAction) do
    SetLength(Result.Bindings[Act], 0);

  AddBinding(Result, kaHelp, KeyBinding(vkF1, False, False, False));
  AddBinding(Result, kaPack, KeyBinding(vkF1, True, False, False));
  AddBinding(Result, kaUserMenu, KeyBinding(vkF2, False, False, False));
  AddBinding(Result, kaUnpack, KeyBinding(vkF2, True, False, False));
  AddBinding(Result, kaView, KeyBinding(vkF3, False, False, False));
  AddBinding(Result, kaEdit, KeyBinding(vkF4, False, False, False));
  AddBinding(Result, kaNewFile, KeyBinding(vkF4, True, False, False));
  AddBinding(Result, kaCopy, KeyBinding(vkF5, False, False, False));
  AddBinding(Result, kaMove, KeyBinding(vkF6, False, False, False));
  AddBinding(Result, kaRename, KeyBinding(vkF6, True, False, False));
  AddBinding(Result, kaCopyInPlace, KeyBinding(vkF5, True, False, False));
  AddBinding(Result, kaMkDir, KeyBinding(vkF7, False, False, False));
  AddBinding(Result, kaCreateLink, KeyBinding(vkF6, False, True, False));
  AddBinding(Result, kaEditLink, KeyBinding(vkF6, True, True, False));
  AddBinding(Result, kaCompareFiles, KeyBinding(Ord('C'), False, True, True));
  AddBinding(Result, kaCompareFolders, KeyBinding(Ord('C'), True, False, True));
  AddBinding(Result, kaExternalView, KeyBinding(vkF3, False, True, False));
  AddBinding(Result, kaExternalEdit, KeyBinding(vkF4, False, True, False));
  AddBinding(Result, kaRecycleBin, KeyBinding(vkF8, False, True, True));
  AddBinding(Result, kaRestore, KeyBinding(Ord('R'), False, True, True));
  AddBinding(Result, kaDelete, KeyBinding(vkF8, False, False, False));
  AddBinding(Result, kaDelete, KeyBinding(vkDelete, False, False, False));
  AddBinding(Result, kaWipe, KeyBinding(vkF8, True, False, False));
  AddBinding(Result, kaDeletePermanent, KeyBinding(vkDelete, True, False, False));
  
  // kaQuit: F10 on the panels (NDN/FAR habit); Alt+X is kaAppQuit, everywhere.
  AddBinding(Result, kaQuit, KeyBinding(vkF10, False, False, False));

  AddBinding(Result, kaFind, KeyBinding(vkF7, False, True, False));
  AddBinding(Result, kaColumnMode, KeyBinding(vkOemGrave, False, False, True));
  AddBinding(Result, kaInfoPanel, KeyBinding(Ord('L'), False, False, True));
  AddBinding(Result, kaSwapPanels, KeyBinding(Ord('U'), False, False, True));
  AddBinding(Result, kaEqualPanelWidths, KeyBinding(vkNumpad5, False, False, True));
  AddBinding(Result, kaSplitLeft, KeyBinding(vkLeft, False, True, True));
  AddBinding(Result, kaSplitRight, KeyBinding(vkRight, False, True, True));
  AddBinding(Result, kaEqualizeOtherPanel, KeyBinding(vkOemCloseBrackets, False, False, True));
  AddBinding(Result, kaEqualizeActivePanel, KeyBinding(vkOemOpenBrackets, False, False, True));
  AddBinding(Result, kaCursorToSameName, KeyBinding(Ord('M'), False, True, True));
  AddBinding(Result, kaPairedFolders, KeyBinding(Ord('P'), False, True, True));
  AddBinding(Result, kaGroupBy, KeyBinding(Ord('G'), False, True, True));
  AddBinding(Result, kaSortMenu, KeyBinding(vkF12, False, False, True));
  AddBinding(Result, kaConsoleToggle, KeyBinding(vkEscape, False, False, False));
  AddBinding(Result, kaDriveRoot, KeyBinding(vkBackSlash, False, False, True));
  AddBinding(Result, kaDriveLeft, KeyBinding(vkF1, False, True, False));
  AddBinding(Result, kaDriveRight, KeyBinding(vkF2, False, True, False));
  AddBinding(Result, kaRefresh, KeyBinding(Ord('R'), False, False, True));
  // Shift+Gray + / Shift+Gray - select and deselect all files (FAR); Gray + /
  // Gray - select and deselect by mask.
  AddBinding(Result, kaSelectAll, KeyBinding(vkAdd, True, False, False));
  AddBinding(Result, kaUnselectAll, KeyBinding(vkSubtract, True, False, False));
  AddBinding(Result, kaInvertSelection, KeyBinding(vkMultiply, False, False, False));
  AddBinding(Result, kaSetAttributes, KeyBinding(Ord('A'), False, False, True));
  AddBinding(Result, kaProperties, KeyBinding(vkReturn, False, True, False));
  AddBinding(Result, kaHistoryBack, KeyBinding(vkLeft, False, True, False));
  AddBinding(Result, kaHistoryForward, KeyBinding(vkRight, False, True, False));
  AddBinding(Result, kaFolderHistory, KeyBinding(vkF12, False, True, False));
  AddBinding(Result, kaFolderFrecent, KeyBinding(vkF12, True, False, True));
  AddBinding(Result, kaFileHistory, KeyBinding(vkF11, False, True, False));
  AddBinding(Result, kaCmdHistory, KeyBinding(vkF8, False, True, False));
  AddBinding(Result, kaApplyCommand, KeyBinding(Ord('G'), False, False, True));
  AddBinding(Result, kaFolderHotlist, KeyBinding(Ord('D'), False, False, True));
  AddBinding(Result, kaFolderHotlistAdd, KeyBinding(Ord('D'), False, True, True));
  AddBinding(Result, kaWorkspaceLibrary, KeyBinding(Ord('D'), True, False, True));
  AddBinding(Result, kaWorkspaceSave, KeyBinding(Ord('D'), True, True, True));
  AddBinding(Result, kaNewWorkspace, KeyBinding(Ord('W'), True, False, True));
  AddBinding(Result, kaRestoreSelection, KeyBinding(Ord('M'), False, False, True));
  AddBinding(Result, kaTogglePassivePanel, KeyBinding(Ord('P'), False, False, True));
  AddBinding(Result, kaNextPanelTab, KeyBinding(vkNext, False, True, False));
  AddBinding(Result, kaPrevPanelTab, KeyBinding(vkPrior, False, True, False));
  AddBinding(Result, kaSshConnections, KeyBinding(Ord('N'), True, True, True));
  AddBinding(Result, kaAssociations, KeyBinding(Ord('A'), True, True, True));
  AddBinding(Result, kaBranchView, KeyBinding(Ord('B'), False, False, True));
  AddBinding(Result, kaLiveFilter, KeyBinding(Ord('I'), False, False, True));
  AddBinding(Result, kaTogglePanelLeft, KeyBinding(vkF1, False, False, True));
  AddBinding(Result, kaTogglePanelRight, KeyBinding(vkF2, False, False, True));

  // Sort actions (Ctrl+F3 .. Ctrl+F9)
  AddBinding(Result, kaSortByName, KeyBinding(vkF3, False, False, True));
  AddBinding(Result, kaSortByExt, KeyBinding(vkF4, False, False, True));
  AddBinding(Result, kaSortByDate, KeyBinding(vkF5, False, False, True));
  AddBinding(Result, kaSortBySize, KeyBinding(vkF6, False, False, True));
  AddBinding(Result, kaSortUnsorted, KeyBinding(vkF7, False, False, True));
  AddBinding(Result, kaSortByCreated, KeyBinding(vkF8, False, False, True));
  AddBinding(Result, kaSortByAccessed, KeyBinding(vkF9, False, False, True));

  // Clipboard & item insertion
  // FAR: Alt+Shift+Ins copies the full paths, Ctrl+Shift+Ins the names.
  // Ctrl+Alt+Ins is kept free for network (UNC) paths.
  AddBinding(Result, kaCopyFullPath, KeyBinding(vkInsert, True, True, False));
  AddBinding(Result, kaCopyItemName, KeyBinding(vkInsert, True, False, True));
  AddBinding(Result, kaShellContextMenu, KeyBinding(vkF10, True, False, False));
  AddBinding(Result, kaShellContextMenu, KeyBinding(vkApps, False, False, False));
  AddBinding(Result, kaFindToWorkspace, KeyBinding(vkF7, False, True, True));
  AddBinding(Result, kaToggleTabLock, KeyBinding(Ord('T'), False, True, True));
  AddBinding(Result, kaInsertItemName, KeyBinding(vkReturn, False, False, True));
  AddBinding(Result, kaInsertItemPath, KeyBinding(vkReturn, True, False, True));
  AddBinding(Result, kaInsertItemPath, KeyBinding(Ord('F'), False, False, True));
  AddBinding(Result, kaRunDetached, KeyBinding(vkReturn, True, False, False));
  AddBinding(Result, kaRunInBackground, KeyBinding(vkReturn, True, True, False));
  AddBinding(Result, kaRunInNewTab, KeyBinding(vkReturn, False, True, True));
  AddBinding(Result, kaFocusCmdLine, KeyBinding(vkDown, False, False, True));

  // Tab management
  AddBinding(Result, kaReopenTab, KeyBinding(Ord('T'), True, False, True));
  AddBinding(Result, kaNewTab, KeyBinding(Ord('T'), False, False, True));
  AddBinding(Result, kaCloseTab, KeyBinding(Ord('W'), False, False, True));

  // Mask selection
  AddBinding(Result, kaSelectByMask, KeyBinding(vkAdd, False, False, False));
  AddBinding(Result, kaUnselectByMask, KeyBinding(vkSubtract, False, False, False));
  AddBinding(Result, kaDirSync, KeyBinding(Ord('S'), False, True, True));
  AddBinding(Result, kaJobList, KeyBinding(Ord('J'), True, False, True));
  AddBinding(Result, kaNewTerminal, KeyBinding(Ord('N'), True, False, True));

  // Ctrl+Q - Quick View (opposite panel; any file or directory).
  AddBinding(Result, kaQuickView, KeyBinding(Ord('Q'), False, False, True));

  // Ctrl+Shift+O - sync active panel dir <-> background console cwd
  // (direction depends on which side is active; console side is hardcoded
  // in TConsoleWindow.HandleInput, not routed through this keymap).
  AddBinding(Result, kaSyncConsoleDir, KeyBinding(Ord('O'), True, False, True));
  AddBinding(Result, kaSelectConsoleProfile, KeyBinding(Ord('O'), False, True, True));

  // Ctrl+PgDn - enter the folder under the cursor, or the file as an archive
  // whatever its extension (FAR).
  AddBinding(Result, kaFolderDown, KeyBinding(vkNext, False, False, True));
  // Ctrl+PgUp - up one level (FAR).
  AddBinding(Result, kaFolderUp, KeyBinding(vkPrior, False, False, True));
  // Alt+F10 - folder tree of the drive (FAR's folder tree key).
  AddBinding(Result, kaFolderTree, KeyBinding(vkF10, False, True, False));

  // Ctrl+H - show/hide Hidden & System files (Total Commander habit).
  AddBinding(Result, kaToggleHidden, KeyBinding(Ord('H'), False, False, True));

  // Ctrl+Shift+F1..F6 - direct column mode switch, no menu needed.
  AddBinding(Result, kaColumnBrief, KeyBinding(vkF1, True, False, True));
  AddBinding(Result, kaColumnSize, KeyBinding(vkF2, True, False, True));
  AddBinding(Result, kaColumnDate, KeyBinding(vkF3, True, False, True));
  AddBinding(Result, kaColumnFull, KeyBinding(vkF4, True, False, True));
  AddBinding(Result, kaColumnCreated, KeyBinding(vkF5, True, False, True));
  AddBinding(Result, kaColumnTypes, KeyBinding(vkF6, True, False, True));
  AddBinding(Result, kaColumnsConfig, KeyBinding(vkF7, True, False, True));

  AddBinding(Result, kaEditCopy, KeyBinding(Ord('C'), False, False, True));
  AddBinding(Result, kaEditCopy, KeyBinding(vkInsert, False, False, True));
  AddBinding(Result, kaEditCut, KeyBinding(Ord('X'), False, False, True));
  AddBinding(Result, kaEditCut, KeyBinding(vkDelete, False, False, True));
  AddBinding(Result, kaEditPaste, KeyBinding(Ord('V'), False, False, True));
  AddBinding(Result, kaEditPaste, KeyBinding(vkInsert, True, False, False));

  // Viewer / editor.
  AddBinding(Result, kaDocToggleEdit, KeyBinding(vkF6, False, False, False));
  AddBinding(Result, kaDocHex, KeyBinding(vkF4, False, False, False));
  AddBinding(Result, kaDocHex, KeyBinding(Ord('H'), False, False, True));
  AddBinding(Result, kaDocMarkdown, KeyBinding(Ord('M'), False, False, True));
  AddBinding(Result, kaDocEncodingNext, KeyBinding(vkF8, False, False, False));
  AddBinding(Result, kaDocEncoding, KeyBinding(vkF8, True, False, False));
  AddBinding(Result, kaDocGotoLine, KeyBinding(vkF8, False, True, False));
  AddBinding(Result, kaDocFind, KeyBinding(vkF7, False, False, False));
  AddBinding(Result, kaDocFind, KeyBinding(Ord('F'), False, False, True));
  AddBinding(Result, kaDocFind, KeyBinding(vkF7, False, False, True));
  AddBinding(Result, kaDocFindNext, KeyBinding(vkF7, True, False, False));
  AddBinding(Result, kaDocFindNext, KeyBinding(vkF3, False, False, False));
  AddBinding(Result, kaDocFindPrev, KeyBinding(vkF7, False, True, False));
  AddBinding(Result, kaDocFindPrev, KeyBinding(vkF3, True, False, False));
  AddBinding(Result, kaDocCopy, KeyBinding(Ord('C'), False, False, True));
  AddBinding(Result, kaDocCopy, KeyBinding(vkInsert, False, False, True));
  AddBinding(Result, kaDocSelectAll, KeyBinding(Ord('A'), False, False, True));
  AddBinding(Result, kaDocClearSelection, KeyBinding(Ord('U'), False, False, True));
  AddBinding(Result, kaDocClose, KeyBinding(vkEscape, False, False, False));
  AddBinding(Result, kaDocClose, KeyBinding(vkF10, False, False, False));
  AddBinding(Result, kaViewerWordWrap, KeyBinding(vkF2, False, False, False));
  AddBinding(Result, kaViewerFollow, KeyBinding(Ord('F'), True, False, True));
  AddBinding(Result, kaMarkdownSource, KeyBinding(vkF4, False, False, False));
  AddBinding(Result, kaEditorSave, KeyBinding(vkF2, False, False, False));
  AddBinding(Result, kaEditorSave, KeyBinding(Ord('S'), False, False, True));
  AddBinding(Result, kaEditorReplace, KeyBinding(vkF7, False, False, True));
  AddBinding(Result, kaEditorPaste, KeyBinding(Ord('V'), False, False, True));
  AddBinding(Result, kaEditorPaste, KeyBinding(vkInsert, True, False, False));
  AddBinding(Result, kaEditorCut, KeyBinding(Ord('X'), False, False, True));
  AddBinding(Result, kaEditorCut, KeyBinding(vkDelete, False, False, True));
  AddBinding(Result, kaEditorCut, KeyBinding(vkDelete, True, False, False));
  AddBinding(Result, kaEditorUndo, KeyBinding(Ord('Z'), False, False, True));
  AddBinding(Result, kaEditorRedo, KeyBinding(Ord('Z'), True, False, True));
  AddBinding(Result, kaEditorDeleteLine, KeyBinding(Ord('Y'), False, False, True));
  AddBinding(Result, kaEditorDeleteLine, KeyBinding(Ord('D'), False, False, True));
  AddBinding(Result, kaEditorDeleteToEol, KeyBinding(Ord('K'), False, False, True));
  AddBinding(Result, kaEditorInsertLine, KeyBinding(Ord('N'), False, False, True));
  AddBinding(Result, kaEditorSortLines, KeyBinding(Ord('S'), False, True, True));
  AddBinding(Result, kaEditorSortLinesDesc, KeyBinding(Ord('S'), True, True, True));
  AddBinding(Result, kaEditorUniqueLines, KeyBinding(Ord('U'), False, True, True));
  AddBinding(Result, kaEditorReflow, KeyBinding(Ord('F'), False, True, True));
  AddBinding(Result, kaEditorShiftRight, KeyBinding(vkRight, False, True, False));
  AddBinding(Result, kaEditorShiftLeft, KeyBinding(vkLeft, False, True, False));
  AddBinding(Result, kaEditorToggleMarks, KeyBinding(Ord('8'), True, False, True));
  AddBinding(Result, kaEditorBookmarkToggle, KeyBinding(vkF2, False, False, True));
  AddBinding(Result, kaEditorBookmarkNext, KeyBinding(vkF2, True, False, True));
  AddBinding(Result, kaEditorBookmarkPrev, KeyBinding(vkF2, False, True, True));
  AddBinding(Result, kaEditorBookmarkList, KeyBinding(Ord('B'), False, True, True));
  AddBinding(Result, kaEditorAutoIndent, KeyBinding(Ord('I'), False, True, True));
  AddBinding(Result, kaEditorChangeCase, KeyBinding(Ord('C'), False, True, True));
  AddBinding(Result, kaEditorAlignLeft, KeyBinding(Ord('L'), False, True, True));
  AddBinding(Result, kaEditorAlignCenter, KeyBinding(Ord('E'), False, True, True));
  AddBinding(Result, kaEditorAlignRight, KeyBinding(Ord('R'), False, True, True));
  AddBinding(Result, kaEditorSoftWrap, KeyBinding(Ord('Z'), False, True, False));
  AddBinding(Result, kaEditorAutoWrap, KeyBinding(Ord('W'), False, True, True));
  AddBinding(Result, kaEditorIncSearch, KeyBinding(Ord('T'), False, True, True));
  AddBinding(Result, kaEditorDrawLines, KeyBinding(Ord('D'), False, True, True));

  // Global. The workspaces, MTN2's own top-row tabs, take Ctrl+Alt+PgDn /
  // Ctrl+Alt+PgUp, and Ctrl+Tab / Ctrl+Shift+Tab (handled by the main form
  // before focus traversal) in every kind of workspace; the tabs of the
  // active panel take Alt+PgDn / Alt+PgUp.
  AddBinding(Result, kaNextTab, KeyBinding(vkNext, False, True, True));
  AddBinding(Result, kaPrevTab, KeyBinding(vkPrior, False, True, True));
  AddBinding(Result, kaTopMenu, KeyBinding(vkF9, False, False, False));
  AddBinding(Result, kaCommandPalette, KeyBinding(vkF9, True, False, False));
  AddBinding(Result, kaAppQuit, KeyBinding(Ord('X'), False, True, False));
  AddBinding(Result, kaAppConsoleToggle, KeyBinding(Ord('O'), False, False, True));
  AddBinding(Result, kaZoomReset, KeyBinding(Ord('0'), False, False, True));
  AddBinding(Result, kaZoomReset, KeyBinding(vkNumpad0, False, False, True));
  AddBinding(Result, kaReloadKeymap, KeyBinding(Ord('K'), False, True, True));
  AddBinding(Result, kaToggleFullscreen, KeyBinding(vkF11, False, False, False));
  AddBinding(Result, kaToggleMouse, KeyBinding(Ord('M'), True, False, True));

  // Panel Console and terminal. Ctrl+Shift+A / C / V as well: the usual
  // terminal copy / paste chords.
  AddBinding(Result, kaShellHistory, KeyBinding(vkF8, False, True, False));
  AddBinding(Result, kaShellSelectAll, KeyBinding(Ord('A'), False, False, True));
  AddBinding(Result, kaShellSelectAll, KeyBinding(Ord('A'), True, False, True));
  AddBinding(Result, kaShellCopyOrInterrupt, KeyBinding(Ord('C'), False, False, True));
  AddBinding(Result, kaShellCopyOrInterrupt, KeyBinding(Ord('C'), True, False, True));
  AddBinding(Result, kaShellCopy, KeyBinding(vkInsert, False, False, True));
  AddBinding(Result, kaShellPaste, KeyBinding(Ord('V'), False, False, True));
  AddBinding(Result, kaShellPaste, KeyBinding(Ord('V'), True, False, True));
  AddBinding(Result, kaShellPaste, KeyBinding(vkInsert, True, False, False));
  AddBinding(Result, kaShellFind, KeyBinding(Ord('F'), True, False, True));
  AddBinding(Result, kaShellFindNext, KeyBinding(vkF3, False, False, False));
  AddBinding(Result, kaShellFindPrev, KeyBinding(vkF3, True, False, False));
  AddBinding(Result, kaConsoleSyncDir, KeyBinding(Ord('O'), True, False, True));
end;

function GetDefaultFARProfile: TKeymapProfile;
begin
  Result := GetDefaultNDNProfile;
  Result.Name := 'FAR';
  SetLength(Result.Bindings[kaPack], 0);
  AddBinding(Result, kaPack, KeyBinding(vkF7, False, True, False)); // Alt+F7 Find in FAR
end;

function KeymapActionContext(AAction: TKeymapAction): TKeymapContext;
begin
  case AAction of
    kaDocToggleEdit, kaDocHex, kaDocMarkdown, kaDocEncodingNext, kaDocEncoding,
    kaDocGotoLine, kaDocFind, kaDocFindNext, kaDocFindPrev, kaDocCopy,
    kaDocSelectAll, kaDocClearSelection, kaDocClose:
      Result := kcDocument;
    kaViewerWordWrap, kaViewerFollow:
      Result := kcViewer;
    kaMarkdownSource:
      Result := kcMarkdown;
    kaEditorSave, kaEditorReplace, kaEditorPaste, kaEditorCut, kaEditorUndo,
    kaEditorRedo, kaEditorDeleteLine, kaEditorDeleteToEol, kaEditorInsertLine,
    kaEditorSortLines, kaEditorSortLinesDesc, kaEditorUniqueLines, kaEditorReflow,
    kaEditorShiftRight, kaEditorShiftLeft:
      Result := kcEditor;
    kaEditorBookmarkToggle, kaEditorBookmarkNext, kaEditorBookmarkPrev,
    kaEditorBookmarkList, kaEditorIncSearch, kaEditorToggleMarks:
      Result := kcDocument;
    kaEditorAutoIndent, kaEditorChangeCase, kaEditorAlignLeft, kaEditorAlignCenter,
    kaEditorAlignRight, kaEditorSoftWrap, kaEditorAutoWrap, kaEditorDrawLines:
      Result := kcEditor;
    kaHelp, kaNextTab, kaPrevTab, kaNewTerminal, kaSelectConsoleProfile,
    kaTopMenu, kaPluginsMenu, kaCommandPalette, kaAppQuit, kaAppConsoleToggle, kaZoomReset,
    kaReloadKeymap, kaToggleFullscreen, kaToggleMouse:
      Result := kcGlobal;
    kaShellHistory, kaShellSelectAll, kaShellCopyOrInterrupt, kaShellCopy,
    kaShellPaste, kaShellFind, kaShellFindNext, kaShellFindPrev:
      Result := kcShell;
    kaConsoleSyncDir:
      Result := kcConsole;
  else
    Result := kcPanels;
  end;
end;

function KeymapLookupKey(AKey: Word; AKeyChar: Char): Word;
begin
  Result := AKey;
  if (Result = 0) and CharInSet(AKeyChar, ['a'..'z', 'A'..'Z', '0'..'9']) then
    Result := Ord(UpCase(AKeyChar));
end;

function IsReloadKeymapShortcut(const AProfile: TKeymapProfile; AKey: Word;
  AKeyChar: Char; AShiftState: TShiftState): Boolean;
begin
  Result := MatchActionIn(AProfile, [kcGlobal], KeymapLookupKey(AKey, AKeyChar),
    AShiftState) = kaReloadKeymap;
end;

function MatchActionIn(const AProfile: TKeymapProfile;
  const AChain: array of TKeymapContext; AKey: Word; AShiftState: TShiftState): TKeymapAction;
var
  Ctx: TKeymapContext;
  Act: TKeymapAction;
  B: TKeyBinding;
  I: Integer;
  HasShift, HasAlt, HasCtrl: Boolean;
begin
  Result := kaNone;
  HasShift := ssShift in AShiftState;
  HasAlt := ssAlt in AShiftState;
  HasCtrl := ssCtrl in AShiftState;
  // Num5 with Num Lock off arrives as Clear; a Num5 binding answers both.
  if AKey = vkClear then
    AKey := vkNumpad5;

  for Ctx in AChain do
    for Act := Succ(Low(TKeymapAction)) to High(TKeymapAction) do
    begin
      if KeymapActionContext(Act) <> Ctx then
        Continue;
      for I := 0 to High(AProfile.Bindings[Act]) do
      begin
        B := AProfile.Bindings[Act][I];
        if (B.Key = AKey) and (B.Shift = HasShift) and (B.Alt = HasAlt) and (B.Ctrl = HasCtrl) then
          Exit(Act);
      end;
    end;
end;

function MatchGlobalActionIn(const AProfile: TKeymapProfile;
  const AChain: TArray<TKeymapContext>; AKey: Word; AKeyChar: Char;
  AShiftState: TShiftState): TKeymapAction;
begin
  Result := MatchActionIn(AProfile, AChain + [kcGlobal],
    KeymapLookupKey(AKey, AKeyChar), AShiftState);
  if (Result <> kaNone) and (KeymapActionContext(Result) <> kcGlobal) then
    Result := kaNone;
end;

function IsKeyboardCaptureExitAction(AAction: TKeymapAction): Boolean;
begin
  Result := AAction in [kaAppConsoleToggle, kaToggleFullscreen, kaNextTab, kaPrevTab,
    kaNewTerminal, kaSelectConsoleProfile];
end;

function MatchAction(const AProfile: TKeymapProfile; AKey: Word; AShiftState: TShiftState): TKeymapAction;
begin
  Result := MatchActionIn(AProfile, [kcPanels, kcGlobal], AKey, AShiftState);
end;

procedure ParseItemObject(const AItemObj: TJSONObject; AAct: TKeymapAction; var AProfile: TKeymapProfile);
var
  KeyStr: string;
  VK: Word;
  ShiftB, AltB, CtrlB: Boolean;
begin
  if (AItemObj <> nil) and (AItemObj.Values['key'] <> nil) then
  begin
    KeyStr := AItemObj.Values['key'].Value;
    VK := StringToVK(KeyStr);
    if VK <> 0 then
    begin
      ShiftB := False;
      AltB := False;
      CtrlB := False;
      if AItemObj.Values['shift'] is TJSONBool then
        ShiftB := TJSONBool(AItemObj.Values['shift']).AsBoolean;
      if AItemObj.Values['alt'] is TJSONBool then
        AltB := TJSONBool(AItemObj.Values['alt']).AsBoolean;
      if AItemObj.Values['ctrl'] is TJSONBool then
        CtrlB := TJSONBool(AItemObj.Values['ctrl']).AsBoolean;
      AddBinding(AProfile, AAct, KeyBinding(VK, ShiftB, AltB, CtrlB));
    end;
  end;
end;

const
  KEYMAP_ACTION_NAMES: array[TKeymapAction] of string = (
    '',                      // kaNone
    'Help',                  // kaHelp
    'Pack',                  // kaPack
    'UserMenu',              // kaUserMenu
    'Unpack',                // kaUnpack
    'View',                  // kaView
    'Edit',                  // kaEdit
    'Copy',                  // kaCopy
    'Move',                  // kaMove
    'Rename',                // kaRename
    'CopyInPlace',           // kaCopyInPlace
    'MkDir',                 // kaMkDir
    'CreateLink',            // kaCreateLink
    'EditLink',              // kaEditLink
    'LinksRelative',         // kaLinksRelative
    'LinksAbsolute',         // kaLinksAbsolute
    'CompareFiles',          // kaCompareFiles
    'RecycleBin',            // kaRecycleBin
    'Restore',               // kaRestore
    'Delete',                // kaDelete
    'Wipe',                  // kaWipe
    'DeletePermanent',       // kaDeletePermanent
    'Quit',                  // kaQuit
    'Find',                  // kaFind
    'SwapPanels',            // kaSwapPanels
    'EqualPanelWidths',      // kaEqualPanelWidths
    'SplitLeft',             // kaSplitLeft
    'SplitRight',            // kaSplitRight
    'EqualizeOtherPanel',    // kaEqualizeOtherPanel
    'EqualizeActivePanel',   // kaEqualizeActivePanel
    'CursorToSameName',      // kaCursorToSameName
    'ReopenTab',
    'ClosedTabs',
    'ClearClosedTabs',
    'DuplicateTab',
    'NamedProfile',
    'NamePanelTab',
    'ResetPanelTabName',
    'ColorPanelTab',
    'PairedFolders',         // kaPairedFolders
    'GroupBy',               // kaGroupBy
    'InfoPanel',             // kaInfoPanel
    'ColumnModes',           // kaColumnMode
    'SortMenu',              // kaSortMenu
    'ConsoleToggle',         // kaConsoleToggle
    'DriveRoot',             // kaDriveRoot
    'DriveLeft',             // kaDriveLeft
    'DriveRight',            // kaDriveRight
    'Refresh',               // kaRefresh
    'SelectAll',             // kaSelectAll
    'InvertSelection',       // kaInvertSelection
    'HistoryBack',           // kaHistoryBack
    'HistoryForward',        // kaHistoryForward
    'FolderHistory',         // kaFolderHistory
    'FolderFrecent',         // kaFolderFrecent
    'FileHistory',           // kaFileHistory
    'CmdHistory',            // kaCmdHistory
    'ApplyCommand',          // kaApplyCommand
    'FolderHotlist',         // kaFolderHotlist
    'FolderHotlistAdd',      // kaFolderHotlistAdd
    'BranchView',            // kaBranchView
    'LiveFilter',            // kaLiveFilter
    'TogglePanelLeft',       // kaTogglePanelLeft
    'TogglePanelRight',      // kaTogglePanelRight
    'SortByName',            // kaSortByName
    'SortByExt',             // kaSortByExt
    'SortByDate',            // kaSortByDate
    'SortBySize',            // kaSortBySize
    'SortUnsorted',          // kaSortUnsorted
    'SortByCreated',         // kaSortByCreated
    'SortByAccessed',        // kaSortByAccessed
    'CopyFullPath',          // kaCopyFullPath
    'InsertItemName',        // kaInsertItemName
    'InsertItemPath',        // kaInsertItemPath
    'InsertPanelPath',       // kaInsertPanelPath
    'InsertOtherPanelPath',  // kaInsertOtherPanelPath
    'RunDetached',           // kaRunDetached
    'RunInBackground',       // kaRunInBackground
    'RunInNewTab',           // kaRunInNewTab
    'FocusCmdLine',          // kaFocusCmdLine
    'ClearCmdLine',          // kaClearCmdLine
    'NewTab',                // kaNewTab
    'CloseTab',              // kaCloseTab
    'NextTab',               // kaNextTab
    'SelectByMask',          // kaSelectByMask
    'UnselectByMask',        // kaUnselectByMask
    'DirSync',               // kaDirSync
    'JobList',               // kaJobList
    'NewTerminal',           // kaNewTerminal
    'NewFile',               // kaNewFile
    'QuickView',             // kaQuickView
    'SyncConsoleDir',        // kaSyncConsoleDir
    'FolderUp',              // kaFolderUp
    'FolderDown',            // kaFolderDown
    'FolderTree',            // kaFolderTree
    'SelectConsoleProfile',  // kaSelectConsoleProfile
    'ToggleHidden',          // kaToggleHidden
    'ColumnBrief',           // kaColumnBrief
    'ColumnSize',            // kaColumnSize
    'ColumnDate',            // kaColumnDate
    'ColumnFull',            // kaColumnFull
    'ColumnCreated',         // kaColumnCreated
    'ColumnTypes',           // kaColumnTypes
    'ColumnsConfig',         // kaColumnsConfig
    'EditCopy',              // kaEditCopy
    'EditCut',               // kaEditCut
    'EditPaste',             // kaEditPaste
    'WorkspaceLibrary',      // kaWorkspaceLibrary
    'WorkspaceSave',         // kaWorkspaceSave
    'NewWorkspace',          // kaNewWorkspace
    'NextPanelTab',          // kaNextPanelTab
    'PrevPanelTab',          // kaPrevPanelTab
    'RestoreSelection',      // kaRestoreSelection
    'TogglePassivePanel',    // kaTogglePassivePanel
    'UnselectAll',           // kaUnselectAll
    'SetAttributes',         // kaSetAttributes
    'Properties',            // kaProperties
    'SshConnections',        // kaSshConnections
    'Associations',          // kaAssociations
    'CompareFolders',        // kaCompareFolders
    'ExternalView',          // kaExternalView
    'ExternalEdit',          // kaExternalEdit
    'CopyItemName',          // kaCopyItemName
    'QuickSearch',           // kaQuickSearch
    'ShellContextMenu',      // kaShellContextMenu
    'FindToWorkspace',       // kaFindToWorkspace
    'ToggleTabLock',         // kaToggleTabLock
    'DocViewEdit',           // kaDocToggleEdit
    'DocHex',                // kaDocHex
    'DocMarkdown',           // kaDocMarkdown
    'DocEncodingNext',       // kaDocEncodingNext
    'DocEncoding',           // kaDocEncoding
    'DocGotoLine',           // kaDocGotoLine
    'DocFind',               // kaDocFind
    'DocFindNext',           // kaDocFindNext
    'DocFindPrev',           // kaDocFindPrev
    'DocCopy',               // kaDocCopy
    'DocSelectAll',          // kaDocSelectAll
    'DocClearSelection',     // kaDocClearSelection
    'DocClose',              // kaDocClose
    'ViewerWrap',            // kaViewerWordWrap
    'ViewerFollow',          // kaViewerFollow
    'MarkdownSource',        // kaMarkdownSource
    'EditorSave',            // kaEditorSave
    'EditorReplace',         // kaEditorReplace
    'EditorPaste',           // kaEditorPaste
    'EditorCut',             // kaEditorCut
    'EditorUndo',            // kaEditorUndo
    'EditorRedo',            // kaEditorRedo
    'EditorDeleteLine',      // kaEditorDeleteLine
    'EditorDeleteToEol',     // kaEditorDeleteToEol
    'EditorInsertLine',      // kaEditorInsertLine
    'EditorSortLines',       // kaEditorSortLines
    'EditorSortLinesDesc',   // kaEditorSortLinesDesc
    'EditorUniqueLines',     // kaEditorUniqueLines
    'EditorReflow',          // kaEditorReflow
    'EditorShiftRight',      // kaEditorShiftRight
    'EditorShiftLeft',       // kaEditorShiftLeft
    'EditorToggleMarks',
    'EditorBookmarkToggle',  // kaEditorBookmarkToggle
    'EditorBookmarkNext',    // kaEditorBookmarkNext
    'EditorBookmarkPrev',    // kaEditorBookmarkPrev
    'EditorBookmarkList',    // kaEditorBookmarkList
    'EditorAutoIndent',      // kaEditorAutoIndent
    'EditorChangeCase',      // kaEditorChangeCase
    'EditorAlignLeft',       // kaEditorAlignLeft
    'EditorAlignCenter',     // kaEditorAlignCenter
    'EditorAlignRight',      // kaEditorAlignRight
    'EditorSoftWrap',
    'EditorAutoWrap',        // kaEditorAutoWrap
    'EditorIncSearch',       // kaEditorIncSearch
    'EditorDrawLines',       // kaEditorDrawLines
    'PrevTab',               // kaPrevTab
    'TopMenu',               // kaTopMenu
    'CommandPalette',        // kaCommandPalette
    'AppQuit',               // kaAppQuit
    'AppConsoleToggle',      // kaAppConsoleToggle
    'ZoomReset',             // kaZoomReset
    'ReloadKeymap',          // kaReloadKeymap
    'ToggleFullscreen',      // kaToggleFullscreen
    'ToggleMouse',           // kaToggleMouse
    'ShellHistory',          // kaShellHistory
    'ShellSelectAll',        // kaShellSelectAll
    'ShellCopyOrInterrupt',  // kaShellCopyOrInterrupt
    'ShellCopy',             // kaShellCopy
    'ShellPaste',            // kaShellPaste
    'ShellFind',             // kaShellFind
    'ShellFindNext',         // kaShellFindNext
    'ShellFindPrev',         // kaShellFindPrev
    'ConsoleSyncDir',        // kaConsoleSyncDir
    'PluginsMenu'            // kaPluginsMenu
  );

function TryKeymapActionByName(const AName: string; out AAction: TKeymapAction): Boolean;
var
  Act: TKeymapAction;
begin
  AAction := kaNone;
  Result := False;
  if AName = '' then
    Exit;
  for Act := Low(TKeymapAction) to High(TKeymapAction) do
    if SameText(KEYMAP_ACTION_NAMES[Act], AName) then
    begin
      AAction := Act;
      Exit(Act <> kaNone);
    end;
end;

function KeymapActionDisplayName(AAction: TKeymapAction): string;
begin
  Result := KEYMAP_ACTION_NAMES[AAction];
end;

function SameBindings(const A, B: TArray<TKeyBinding>): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if Result then
    for I := 0 to High(A) do
      if not SameKeyBinding(A[I], B[I]) then
        Exit(False);
end;

function BindingsToJsonText(const AProfile: TKeymapProfile;
  const ABaseline: TKeymapProfile; AOnlyChanged: Boolean): string;
var
  Root, BindObj: TJSONObject;
  Act: TKeymapAction;
  Arr: TJSONArray;
  I: Integer;
  ItemObj: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    BindObj := TJSONObject.Create;
    Root.AddPair('bindings', BindObj);
    for Act := Low(TKeymapAction) to High(TKeymapAction) do
    begin
      if (Act = kaNone) or (KEYMAP_ACTION_NAMES[Act] = '') then
        Continue;
      if AOnlyChanged and SameBindings(AProfile.Bindings[Act], ABaseline.Bindings[Act]) then
        Continue;
      Arr := TJSONArray.Create;
      for I := 0 to High(AProfile.Bindings[Act]) do
      begin
        ItemObj := TJSONObject.Create;
        ItemObj.AddPair('key', VKToDisplayString(AProfile.Bindings[Act][I].Key));
        if AProfile.Bindings[Act][I].Ctrl then
          ItemObj.AddPair('ctrl', TJSONBool.Create(True));
        if AProfile.Bindings[Act][I].Alt then
          ItemObj.AddPair('alt', TJSONBool.Create(True));
        if AProfile.Bindings[Act][I].Shift then
          ItemObj.AddPair('shift', TJSONBool.Create(True));
        Arr.AddElement(ItemObj);
      end;
      BindObj.AddPair(KEYMAP_ACTION_NAMES[Act], Arr);
    end;
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function KeymapProfileToJson(const AProfile: TKeymapProfile): string;
begin
  Result := BindingsToJsonText(AProfile, AProfile, False);
end;

function KeymapOverridesToJson(const AProfile: TKeymapProfile): string;
begin
  Result := BindingsToJsonText(AProfile, LoadDefaultKeymapProfile, True);
end;

/// <summary>Applies BindObj's entry for one action (a single binding object,
/// or an array of them) onto AProfile, replacing whatever that action had
/// before. No-op if the action has no JSON name or no entry in BindObj.</summary>
procedure ApplyBindingsForAction(BindObj: TJSONObject; AAct: TKeymapAction;
  var AProfile: TKeymapProfile);
var
  ActName: string;
  KeyVal: TJSONValue;
  ArrVal: TJSONArray;
  I: Integer;
begin
  ActName := KEYMAP_ACTION_NAMES[AAct];
  if ActName = '' then
    Exit;
  KeyVal := BindObj.Values[ActName];
  if KeyVal is TJSONArray then
  begin
    ArrVal := TJSONArray(KeyVal);
    SetLength(AProfile.Bindings[AAct], 0); // Clear default for this action
    for I := 0 to ArrVal.Count - 1 do
      if ArrVal.Items[I] is TJSONObject then
        ParseItemObject(TJSONObject(ArrVal.Items[I]), AAct, AProfile);
  end;
  if KeyVal is TJSONObject then
  begin
    SetLength(AProfile.Bindings[AAct], 0); // Clear default for this action
    ParseItemObject(TJSONObject(KeyVal), AAct, AProfile);
  end;
end;

/// <summary>Adds ABinding to AAction unless a binding with the same Key+Shift
/// is already present (Ctrl/Alt are not compared - matches the two call
/// sites' original hand-rolled checks below).</summary>
procedure EnsureBindingPresent(var AProfile: TKeymapProfile; AAction: TKeymapAction;
  const ABinding: TKeyBinding);
var
  I: Integer;
begin
  for I := 0 to High(AProfile.Bindings[AAction]) do
    if (AProfile.Bindings[AAction][I].Key = ABinding.Key) and
       (AProfile.Bindings[AAction][I].Shift = ABinding.Shift) then
      Exit;
  AddBinding(AProfile, AAction, ABinding);
end;

/// <summary>Applies the "bindings" object of ARootObj onto AProfile in place -
/// only actions present in the JSON are touched; everything else in AProfile
/// (e.g. a resource-loaded default) is left as-is. Shared by ParseKeymapJson
/// (fresh profile) and MergeKeymapJson (override on top of an existing one).</summary>
procedure ApplyBindingsFromRootObj(ARootObj: TJSONObject; var AProfile: TKeymapProfile);
var
  BindVal: TJSONValue;
  BindObj: TJSONObject;
  Act: TKeymapAction;
begin
  BindVal := ARootObj.Values['bindings'];
  if BindVal is TJSONObject then
  begin
    BindObj := TJSONObject(BindVal);
    for Act := Low(TKeymapAction) to High(TKeymapAction) do
      ApplyBindingsForAction(BindObj, Act, AProfile);
  end;

  // Ensure Del / Shift+Del are always available for Delete / permanent delete.
  EnsureBindingPresent(AProfile, kaDelete, KeyBinding(vkDelete, False, False, False));
  EnsureBindingPresent(AProfile, kaDeletePermanent, KeyBinding(vkDelete, True, False, False));
end;

function ParseKeymapJson(const AJsonText: string; out AProfile: TKeymapProfile): Boolean;
var
  RootVal: TJSONValue;
  RootObj: TJSONObject;
  ProfStr: string;
begin
  Result := False;
  AProfile := GetDefaultNDNProfile;
  if Trim(AJsonText) = '' then
    Exit;

  try
    RootVal := TJSONObject.ParseJSONValue(AJsonText);
    if not (RootVal is TJSONObject) then
    begin
      if Assigned(RootVal) then
        RootVal.Free;
      Exit;
    end;

    RootObj := TJSONObject(RootVal);
    try
      if RootObj.Values['profile'] <> nil then
      begin
        ProfStr := RootObj.Values['profile'].Value;
        if SameText(ProfStr, 'FAR') then
          AProfile := GetDefaultFARProfile;
      end;

      ApplyBindingsFromRootObj(RootObj, AProfile);
      Result := True;
    finally
      RootObj.Free;
    end;
  except
    Result := False;
    AProfile := GetDefaultNDNProfile;
  end;
end;

/// <summary>Overrides hotkeys on top of an already-loaded AProfile - only
/// actions present in AJsonText's "bindings" are replaced; the rest of
/// AProfile (typically the resource-loaded default) is untouched. For
/// applying a user's config-dir keymap.json over the embedded default.</summary>
function MergeKeymapJson(const AJsonText: string; var AProfile: TKeymapProfile): Boolean;
var
  RootVal: TJSONValue;
  RootObj: TJSONObject;
begin
  Result := False;
  if Trim(AJsonText) = '' then
    Exit;

  try
    RootVal := TJSONObject.ParseJSONValue(AJsonText);
    if not (RootVal is TJSONObject) then
    begin
      if Assigned(RootVal) then
        RootVal.Free;
      Exit;
    end;

    RootObj := TJSONObject(RootVal);
    try
      ApplyBindingsFromRootObj(RootObj, AProfile);
      Result := True;
    finally
      RootObj.Free;
    end;
  except
    Result := False;
  end;
end;

var
  GKeymapLoaded: Boolean = False;
  GKeymapOk: Boolean = False;
  GKeymapPath: string = '';
  GKeymapProfile: TKeymapProfile;
  GKeymapLoadCount: Integer = 0; // tests / diagnostics

function GetDefaultKeymapPath: string;
begin
  // Canonical location: config dir (AppData or portable exe folder).
  Result := GetConfigFilePath('keymap.json');
end;

procedure SaveKeymapProfile(const AProfile: TKeymapProfile; const APath: string);
var
  ActualPath: string;
begin
  ActualPath := APath;
  if ActualPath = '' then
    ActualPath := GetDefaultKeymapPath;
  WriteTextFileSafely(ActualPath, KeymapOverridesToJson(AProfile), TEncoding.UTF8);
end;

const
  cResKeymapDefault = 'KEYMAP_DEFAULT';

/// <summary>Reads KEYMAP_DEFAULT RCDATA (config/keymap.json, embedded via
/// MTN2.rc/MTN2Resource.rc). Mirrors uDialogResources.TryLoadDialogResourceJson.</summary>
function TryLoadKeymapResourceJson(out AJson: string): Boolean;
var
  RS: TStream;
  Bytes: TBytes;
begin
  AJson := '';
  Result := False;
  RS := OpenRcData(cResKeymapDefault);
  if RS = nil then
    Exit;
  try
    try
      SetLength(Bytes, RS.Size);
      if RS.Size > 0 then
        RS.ReadBuffer(Bytes[0], RS.Size);
      AJson := TEncoding.UTF8.GetString(Bytes);
      if (Length(AJson) > 0) and (Ord(AJson[1]) = $FEFF) then
        Delete(AJson, 1, 1);
      Result := Trim(AJson) <> '';
    finally
      RS.Free;
    end;
  except
    AJson := '';
    Result := False;
  end;
end;

function LoadDefaultKeymapProfile: TKeymapProfile;
var
  Json: string;
begin
  if not (TryLoadKeymapResourceJson(Json) and ParseKeymapJson(Json, Result)) then
    Result := GetDefaultNDNProfile;
end;

function LoadKeymapFromFile(const APath: string): TKeymapProfile;
var
  Content: string;
  ActualPath: string;
begin
  Inc(GKeymapLoadCount);
  Result := LoadDefaultKeymapProfile;
  ActualPath := APath;
  if ActualPath = '' then
    ActualPath := GetDefaultKeymapPath;

  // A user keymap.json in the config dir only overrides the hotkeys it
  // mentions - everything else stays on the embedded default above.
  if System.SysUtils.FileExists(ActualPath) then
  begin
    try
      Content := TFile.ReadAllText(ActualPath, TEncoding.UTF8);
      MergeKeymapJson(Content, Result);
    except
      // keep the embedded default profile already in Result
    end;
  end;
end;

function ReloadKeymap(const APath: string): Boolean;
var
  Path: string;
begin
  Path := APath;
  if Path = '' then
    Path := GetDefaultKeymapPath;
  GKeymapProfile := LoadKeymapFromFile(Path);
  GKeymapPath := Path;
  GKeymapLoaded := True;
  // Ok = a user override file was found and applied on top of the embedded default.
  Result := FileExists(Path);
  GKeymapOk := Result;
  if GKeymapProfile.Name = '' then
    GKeymapProfile := GetDefaultNDNProfile;
  if Assigned(GKeymapOverlayHook) then
    GKeymapOverlayHook(GKeymapProfile);
end;

function ActiveKeymap: TKeymapProfile;
begin
  if not GKeymapLoaded then
    ReloadKeymap('');
  Result := GKeymapProfile;
end;

function KeymapCacheLoaded: Boolean;
begin
  Result := GKeymapLoaded;
end;

function MatchActiveAction(AKey: Word; AShiftState: TShiftState): TKeymapAction;
begin
  Result := MatchAction(ActiveKeymap, AKey, AShiftState);
end;

function MatchActiveActionIn(const AChain: array of TKeymapContext; AKey: Word;
  AShiftState: TShiftState): TKeymapAction;
begin
  Result := MatchActionIn(ActiveKeymap, AChain, AKey, AShiftState);
end;

/// <summary>Test helper: how many times LoadKeymapFromFile ran.</summary>
function KeymapFileLoadCount: Integer;
begin
  Result := GKeymapLoadCount;
end;

function KeymapFBarShortLabel(AAction: TKeymapAction): string;
begin
  case AAction of
    kaHelp: Result := 'Help';
    kaPack: Result := 'Pack';
    kaUserMenu: Result := 'Menu';
    kaUnpack: Result := 'Unpk';
    kaView: Result := 'View';
    kaEdit: Result := 'Edit';
    kaCopy: Result := 'Copy';
    kaMove: Result := 'Move';
    kaRename: Result := 'Renam';
    kaCopyInPlace: Result := 'CopyH';
    kaMkDir: Result := 'MkDir';
    kaCreateLink: Result := 'Link';
    kaSetAttributes: Result := 'Attr';
    kaDelete: Result := 'Del';
    kaWipe: Result := 'Wipe';
    kaDeletePermanent: Result := 'DelPerm';
    kaQuit: Result := 'Quit';
    kaFind: Result := 'Find';
    kaTogglePanelLeft: Result := 'Left';
    kaTogglePanelRight: Result := 'Right';
    kaSortByName: Result := 'Name';
    kaSortByExt: Result := 'Ext';
    kaSortByDate: Result := 'Time';
    kaSortBySize: Result := 'Size';
    kaSortUnsorted: Result := 'Unsrt';
    kaSortByCreated: Result := 'Creat';
    kaSortByAccessed: Result := 'Acces';
    kaExternalView: Result := 'ExtVw';
    kaExternalEdit: Result := 'ExtEd';
    kaShellContextMenu: Result := 'Shell';
    kaDriveLeft: Result := 'Left';
    kaDriveRight: Result := 'Right';
    kaNewFile: Result := 'New';
    kaDocToggleEdit: Result := 'Edit';
    kaDocHex: Result := 'Hex';
    kaDocMarkdown, kaMarkdownSource: Result := 'Raw';
    kaDocEncodingNext, kaDocEncoding: Result := 'Code';
    kaDocGotoLine: Result := 'Goto';
    kaDocFind: Result := 'Find';
    kaDocFindNext: Result := 'Next';
    kaDocFindPrev: Result := 'Prev';
    kaDocClose: Result := 'Quit';
    kaViewerWordWrap: Result := 'Wrap';
    kaViewerFollow: Result := 'Follow';
    kaEditorSave: Result := 'Save';
    kaEditorReplace: Result := 'Repl';
    kaEditorToggleMarks: Result := 'Marks';
    kaEditorBookmarkToggle: Result := 'Mark';
    kaEditorBookmarkNext: Result := 'MarkNx';
    kaEditorBookmarkPrev: Result := 'MarkPv';
    kaShellFind: Result := 'Find';
    kaShellFindNext: Result := 'Next';
    kaShellFindPrev: Result := 'Prev';
    kaTopMenu: Result := 'TopMn';
    kaPluginsMenu: Result := 'PlgMn';
    kaCommandPalette: Result := 'Palet';
    kaCmdHistory: Result := 'CmdHs';
    kaFolderTree: Result := 'Tree';
    kaRecycleBin: Result := 'RecBn';
    kaColumnBrief: Result := 'Brief';
    kaColumnSize: Result := 'Size';
    kaColumnDate: Result := 'Date';
    kaColumnFull: Result := 'Full';
    kaColumnCreated: Result := 'Creat';
    kaColumnTypes: Result := 'Types';
    kaColumnsConfig: Result := 'Cols';
  else
    Result := '';
  end;
end;

function VKToShortString(AKey: Word): string;
begin
  case AKey of
    vkInsert: Result := 'Ins';
    vkDelete: Result := 'Del';
    vkEscape: Result := 'Esc';
    vkPrior: Result := 'PgUp';
    vkNext: Result := 'PgDn';
    vkBack: Result := 'BkSp';
    vkBackSlash: Result := '\';
    vkAdd: Result := 'Num+';
    vkSubtract: Result := 'Num-';
    vkMultiply: Result := 'Num*';
  else
    Result := VKToDisplayString(AKey);
  end;
end;

function KeyBindingToShortStr(const ABinding: TKeyBinding): string;
begin
  Result := '';
  if ABinding.Ctrl then
    Result := Result + 'Ctrl+';
  if ABinding.Alt then
    Result := Result + 'Alt+';
  if ABinding.Shift then
    Result := Result + 'Shift+';
  Result := Result + VKToShortString(ABinding.Key);
end;

function KeymapShortcutText(const AProfile: TKeymapProfile; AAction: TKeymapAction;
  AMax: Integer): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to Min(High(AProfile.Bindings[AAction]), AMax - 1) do
  begin
    if Result <> '' then
      Result := Result + ' / ';
    Result := Result + KeyBindingToShortStr(AProfile.Bindings[AAction][I]);
  end;
end;

end.

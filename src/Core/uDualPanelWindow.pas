unit uDualPanelWindow;

{ Dual Panel Host: menu + clock, Dual Panel Tabs, two panel frames
  (double-line = active), Panel Tabs, scrollbars, command line, F-bar, status.
  Default colours via Theme = classic FAR palette. }

interface

uses
  System.SysUtils, System.Classes, System.UITypes, System.Math, System.DateUtils,
  System.IOUtils, System.Generics.Collections, System.JSON,
  uTerminalTypes, uThemeTypes, uThemeSpec, uColorCoding, uMarkdownColors, uThemeDrawing, uTerminalWindow, uDualPanelTypes, uDualPanelUiTypes,
  uDualPanelCmd, uVfsTypes, uVfsRegistry, uDriveInfo, uAssociations, uUserAssociations,
  uKeymap, uFileFind, uFindArchive, uFindSession, uEditorWindow, uEditorLineOps, uHelpViewer, uHelpContext, uQuickTextView,
  uHistoryPopup, uStartupTargets, uScreenSaver,
  uInputLine, uFunctionBar, uPanelModel, uPanelColumns, uColumnSets, uPluginColumns, uDirWatch, uDialogTypes, uDialogBuilders, uDialogJson,
  uDialogHost, uShellAssoc, uShellIcons, uDualPanelOverlays,
  uDualPanelDrivePopup, uDualPanelFolderTree, uDualPanelHistoryPopup, uDualPanelJobs, uDualPanelJobList,
  uDualPanelJobRules, uDualPanelJobChips, uWindowChrome, uDescriptIon, uFolderDescriptionCache, uDualPanelSearch, uDualPanelMenus,
  uFolderSize, uDualPanelFolderSize, uDualPanelSelection, uDualPanelCmdLine,
  uDualPanelDrawUtils, uDualPanelInfoPanel, uDualPanelPanelDraw, uDualPanelOperations, uTopMenuBar, uMenuRegistry, uCommandRegistry, uDocumentProviders, uPanelPluginRegistry, uPluginHost, uPluginInstall, uPluginInfo, uPluginServices, uPluginInputChord, uPluginSurface,
  uFolderHistory, uFolderFrecent, uANSIParser,
  uLinkUtils, uFileAttrTypes, uWinFileAttr, uFileCompare, uRecycleBinVfs, uWorkspaceVfs,
  uDualPanelSync, uDualPanelTabs, uShellProfiles, uTerminalWorkspace, uBaseConsoleWindow, uOverlayRenderer, uTermInput,
  uColorCodingEditHelpers, uDualPanelColorCoding, uDualPanelKeymapDialog, uDualPanelFolderHotlist,
  uDualPanelWorkspaceLibrary, uWorkspaceLibrary,
  uDualPanelSshConnections, uSshConnections, uDualPanelUserAssociations,
  uOpenWith,
  uUserMenu, uUserMenuController, uDualPanelUserMenu,
  uDualPanelHistoryDialogs, uDualPanelPaletteDialog, uDualPanelSettingsDialogs, uSettingsPages, uDualPanelThemeDialogs, uDualPanelFileDialogs,
  uDualPanelJobDialogs, uDualPanelFindDialogs, uDiffViewer, uDualPanelStatus, uStatusSegments, uElevatedVfs, uElevation,
  uDualPanelInput, uDualPanelTopMenu, uDualPanelClick, uDualPanelDrag, uPanelUriLabels,
  uMessageBus, uRowDecorations, uDisplaySettings, uConPty, uNotice, uToast, uHiddenDialogs, uPlatformDrives,
  uKeyHints, uFeatureTips, uPanelCompare, uDualPanelCompare, uDualPanelPluginManager,
  uDualPanelCommandRun, uDualPanelQuickSearch, uEmbeddedWorkspaces;

type
  THandleInputMethod = function(var AKey: Word; AShift: TShiftState;
    var AKeyChar: Char): Boolean of object;

  /// <summary>One row of TDualPanelWindow.FInputOverlays: IsActive is
  /// re-evaluated on every keypress (no persisted push/pop state - see the
  /// FInputOverlays field comment for why), and the first row whose
  /// IsActive returns True gets to fully own that keypress via Handle.</summary>
  TInputOverlayEntry = record
    IsActive: TFunc<Boolean>;
    Handle: THandleInputMethod;
    class function Make(AIsActive: TFunc<Boolean>; AHandle: THandleInputMethod): TInputOverlayEntry; static;
  end;

  TDualPanelWindow = class(TTerminalWindow)
  private
    FTopMenu: TTopMenuController;
    FState: TDualPanelWindowState;
    FLeftModel: IPanelModel;
    FRightModel: IPanelModel;
    FLeftWatch: TDirectoryWatcher;
    FRightWatch: TDirectoryWatcher;
    FWatchPending: array[TPanelSide] of Boolean;
    /// <summary>The folder each panel last listed without error, or was sent
    /// to as a drive's remembered folder; a later "not found" for the same
    /// folder makes the panel climb to an existing parent.</summary>
    FListedOkUri: array[TPanelSide] of string;
    /// <summary>The masks behind the entries of the open filter dialog's list.</summary>
    FFilterPresets: TArray<string>;
    /// <summary>How many entries of FFilterPresets after the first come from
    /// the filter history (the ones Del and Shift+Del remove).</summary>
    FFilterHistoryCount: Integer;
    /// <summary>File descriptions and the folder preview path.</summary>
    FDescriptions: TFolderDescriptionCache;
    FDescriptionFiles, FFolderMasks: string;
    FInfoText: TQuickTextView;
    FCompare: TDualPanelCompare;
    FPluginMgr: TDualPanelPluginManager;
    FCommands: TDualPanelCommandRun;
    FSearch: TDualPanelQuickSearch;
    FNextTabId: Cardinal;
    FWork: TEmbeddedWorkspaces;
    FLeftBounds: TRectI;   // outer panel frame (local)
    FRightBounds: TRectI;
    FListTop: Integer;
    FListBottom: Integer;
    FVfs: IVirtualFileSystem;
    /// <summary>File operations through the administrator helper: the job
    /// error prompts, new folder and rename offer them after "access denied".</summary>
    FElevatedVfs: TElevatedFileVfs;
    FElevatedIntf: IVirtualFileSystem;
    FHelperActive: Boolean;
    FOnHelperActiveChanged: TNotifyEvent;
    FAlive: Boolean;
    FLife: ILifeFlag;
    // Plugin picture shown in the Quick View panel (0 = none).
    FSurfacePanelHandle: Integer;
    FSurfacePanelGen: Cardinal;
    FSurfaceWaitTries: Integer;
    // Folder and cursor row last reported to the plugins (panel.dir / panel.cursor).
    FPanelEventUri, FPanelEventCursor: array[TPanelSide] of string;
    FHostWindowId: Int64;
    FOnContentChanged: TNotifyEvent;
    FOnOpenViewer: TOpenViewerEvent;
    FOnOpenEditor: TOpenEditorEvent;
    FOnShowProperties: TShowPropertiesEvent;
    FOnShellContextMenu: TShellContextMenuEvent;
    FOnLaunchConsoleFile: TLaunchConsoleFileEvent;
    FOnQuitRequest: TQuitRequestEvent;
    FQuitUnasked: Boolean;
    FOnOpenUpdates: TQuitRequestEvent;
    /// <summary>Row of the Plugins list to come back to when the settings dialog of
    /// that plugin is closed; -1 = none.</summary>
    FPluginListReturnRow: Integer;
    /// <summary>The plugin information dialog: the list row it came from and the help
    /// page of that plugin ('' when it has none).</summary>
    FPluginInfoRow: Integer;
    FPluginInfoHelp: string;
    FPluginPermsRow: Integer;
    FPluginPermsCount: Integer;
    FPluginPermsHasOverride: Boolean;
    /// <summary>hdkHost: where ShowHostDialog's command (control id, values
    /// JSON) goes once the dialog has closed.</summary>
    FHostDialogCommand: TProc<string, string>;
    /// <summary>hdkHost of a live plugin dialog: values in, JSON of what to
    /// update out; and the values it last saw, so an update that changes no
    /// field does not ask again.</summary>
    FHostDialogChange: TFunc<string, string>;
    FHostDialogLastValues: string;
    FHostDialogInChange: Boolean;
    FHostDialogTopic: string;
    /// <summary>The declaration of the open hdkHost dialog, with the values typed so
    /// far: it is reopened after a color is picked for one of its fields.</summary>
    FHostDialogDecl: TDialogDeclaration;
    FHostPickField: string;
    FDrivePopupCtrl: TDrivePopupController;
    FFolderTreeCtrl: TFolderTreeController;
    FTreeTabId, FTreeWorkspaceId: Cardinal;
    FTreeSwitching: Boolean;
    FTreeJobPath: string;
    /// <summary>Ctrl+Left/Right preview: highlight only; navigate on Ctrl release.</summary>
    FDrivePreviewActive: Boolean;
    FDrivePreviewSide: TPanelSide;
    FDrivePreviewLetter: Char;
    /// <summary>Alt+Left/Right directory-history popup: shown on first press,
    /// updated on every further press while Alt is held, closed on release
    /// (see SetKeyModifiers).</summary>
    FHistoryPopupCtrl: THistoryPopupController;
    FCmdLineMgr: TDualPanelCmdLineManager;
    /// <summary>Fallback file clipboard when OLE SetClipboard fails; valid
    /// only while PlatformClipboardSequence equals FFileClipSeq.</summary>
    FFileClipUris: TArray<string>;
    FFileClipCut: Boolean;
    FFileClipOrigin: string;
    FFileClipSeq: Cardinal;
    FJobs: TPanelJobList;
    FJobAskDeferred: Boolean;
    FJobProgressRes: string;
    FStopAccept: TProc;
    FStopReject: TProc;
    FQueueConfirmSerial: Integer;
    FSyncingJobProgress: Boolean;
    FSearchUi: TSearchController;
    FMenus: TMenuStubController;
    FPendingSelectName: string;
    /// <summary>Temp folders holding archive entries opened with the shell;
    /// removed when the window goes away.</summary>
    FOpenTempDirs: TStringList;
    FPendingSelectSide: TPanelSide;
    /// <summary>The pending name is a file or folder just created in
    /// FPendingSelectFolder. A directory watch must not replace it with the
    /// row under the cursor, and a listing that does not contain it yet must
    /// not drop it: the file appears when it is saved, and the folder can be
    /// listed once before CreateDirectory returns.</summary>
    FPendingSelectPinned: Boolean;
    FPendingSelectFolder: string;
    FPendingSelectMisses: Integer;
    /// <summary>Pinned folder: listings still show the old contents until
    /// CreateDirectory reports success, so those listings must not drop the
    /// request.</summary>
    FPendingSelectUntilCreated: Boolean;
    /// <summary>True while a paired-folders step is being repeated in the other
    /// panel, so that the repeated step does not bounce back.</summary>
    FPairedBusy: Boolean;
    FPairRequest, FRestoreRequest: Cardinal;
    /// <summary>Screen position (cursor minus scroll) a folder had when it was
    /// entered, by lower-cased URI; leaving the folder restores it.</summary>
    FEnterViewPos: TDictionary<string, Integer>;
    FPendingViewPos: Integer;
    /// <summary>Helper for Gray+/Gray? select dialogs (FAR).</summary>
    FSelHelper: TDualPanelSelectionHelper;
    FOnRunCommand: TRunCommandEvent;
    FOnReturnWhenDone: TNotifyEvent;
    FOnRunInBackground: TNotifyEvent;
    FOnShellCwdSync: TShellCwdSyncEvent;
    FOnShellReleaseDirs: TShellReleaseDirsEvent;
    FOnSaveConsoleOutput: TSaveConsoleOutputEvent;
    FOnClearConsoleBuffer: TNotifyEvent;
    FOnSaveSettings: TSaveSettingsEvent;
    FOnExportSettings: TSettingsFileEvent;
    FOnImportSettings: TSettingsFileEvent;
    FOnSwitchConfigMode: TSwitchConfigModeEvent;
    FOnToggleFullscreen: TNotifyEvent;
    FOnToggleConsole: TQuitRequestEvent;
    FOnOpenTerminal: TOpenTerminalEvent;
    FOnQueryConsoleKeyCapture: TFunc<Boolean>;
    FOnSetConsoleProfile: TSetConsoleProfileEvent;
    FOnGetConsoleProfile: TGetConsoleProfileEvent;
    FOnGetConsoleStartOnLaunch: TGetConsoleStartOnLaunchEvent;
    FOnSetConsoleStartOnLaunch: TSetConsoleStartOnLaunchEvent;
    FOnGetConsoleCwdToPanels: TGetConsoleStartOnLaunchEvent;
    FOnSetConsoleCwdToPanels: TSetConsoleStartOnLaunchEvent;
    FOnThemeSelect: TThemeSelectEvent;
    FOnThemePreview: TThemePreviewEvent;
    FOnGetActiveThemeId: TGetThemeIdEvent;
    FOnApplyDisplaySettings: TDisplaySettingsEvent;
    FOnGetDisplaySettings: TGetDisplaySettingsEvent;
    FConsoleMode: Boolean;
    FWindowMaximized: Boolean;
    FWindowTitleParts: TWindowTitleParts;
    /// <summary>0 none, 1..3 a window button, 4 the [+] button.</summary>
    FChromeHover: Integer;
    /// <summary>Window button (1..3) the mouse went down on; it acts on release.</summary>
    FChromePressed: Integer;
    FTerminalCloseOnExit: Boolean;
    FProgramsInTerminal: Boolean;
    FAutoSyncConsoleCwd: Boolean;
    FPackInSamePanel: Boolean;
    FBackspaceDriveMenu: Boolean;
    FDriveToOtherFolder: Boolean;
    FSpaceSelects: Boolean;
    FVimKeys: Boolean;
    FShellOpenRegistered: Boolean;
    FKeepPanelFocus: Boolean;
    FEmptyClickToLast: Boolean;
    FWheelScrollsList: Boolean;
    FCtrlEnterKeepFocus: Boolean;
    /// <summary>Blinking cursor phase: True = cursor shown, False = cursor hidden.</summary>
    FCursorVisible: Boolean;
    FDialog: TDialogHost;
    FDialogKind: THostDialogKind;
    /// <summary>F1 Help window (created on first F1); modal over everything.</summary>
    FHelp: THelpViewer;
    /// <summary>Ctrl+Q text preview (created on first use).</summary>
    FQuickText: TQuickTextView;
    FQuickRedirectFrom: string;
    FQuickRedirectTo: string;
    /// <summary>The picture the last paint of Quick View showed; '' when it
    /// showed text, a placeholder or a plugin surface.</summary>
    FQuickImageUri: string;
    /// <summary>The plugin surface in the Quick View panel was opened by Tab for
    /// an interactive view of the file; it closes when the keyboard leaves it.</summary>
    FQuickSurfaceOwned: Boolean;
    /// <summary>The plugin surface in the Quick View panel shows the folder under
    /// the cursor (FQuickDirUri) and follows the cursor; Tab gives it the keyboard.</summary>
    FQuickDirAuto: Boolean;
    FQuickDirUri: string;
    /// <summary>The folder a plugin was last asked about, so a plugin that declines
    /// it is not asked again on every repaint.</summary>
    FQuickDirTried: string;
    /// <summary>Tab moved the keyboard to the Quick View text: navigation keys
    /// scroll it and the file panel keeps its cursor.</summary>
    FQuickViewFocused: Boolean;
    /// <summary>Transient bottom-right notice (clipboard copies etc.).</summary>
    FToast: TToast;
    FKeyHints: TKeyHintTracker;
    FFeatureTips: TFeatureTipTracker;
    /// <summary>The key-hint situations that held at the last look, and whether
    /// there was a last look (a restored session's tabs and workspaces are not news).</summary>
    FHintActive: THintSituations;
    FHintStarted: Boolean;
    FSaver: TScreenSaver;
    FSaverPixelsShown: Boolean;
    /// <summary>The click and the release that follow a mouse press which only
    /// stopped the screensaver are not input for the window.</summary>
    FSaverSwallowClick: Boolean;
    FSaverSwallowUp: Boolean;
    /// <summary>Workspace tab id while hdkWorkspaceTabRename is open.</summary>
    FRenameWorkspaceId: Cardinal;
    FSkipArchivePasswordUri: string;
    FArchivePasswordUri: string;
    FArchivePasswordSide: TPanelSide;
    FArchivePasswordRetry: Boolean;
    /// <summary>Archives (lower-case paths) whose password was checked in
    /// this session: F3 / F5 on their encrypted files asks no more.</summary>
    FArchivesUnlocked: TDictionary<string, Boolean>;
    /// <summary>What F3 / F4 / F5 / Enter do once the password of the
    /// archive they read from is checked; nil when the password dialog asks
    /// for a listing instead.</summary>
    FArchiveAction: TProc;
    FArchiveActionPath: string;
    FArchiveProbeUri: string;
    FNavigateSub: ISubscription;
    FReloadSub: ISubscription;
    FVisibilitySub: ISubscription;
    FColorCoding: TColorCodingDialogController;
    FKeymapDlg: TKeymapDialogController;
    /// <summary>The key list was opened from the command palette: closing it
    /// brings the palette back.</summary>
    FReturnToPalette: Boolean;
    FFolderHotlist: TFolderHotlistDialogController;
    FWorkspaceLibrary: TWorkspaceLibraryDialogController;
    FSshConnections: TSshConnectionsDialogController;
    FUserAssociations: TUserAssociationsDialogController;
    FUserMenuHost: TUserMenuDialogController;
    FFolderHistory: TFolderHistoryDialogController;
    FCmdHistory: TCmdHistoryDialogController;
    FFileHistory: TFileHistoryDialogController;
    FPalette: TCommandPaletteDialogController;
    FSettings: TSettingsDialogController;
    FThemeDlg: TThemeDialogController;
    FFileOps: TFileOpDialogController;
    FJobDialogs: TJobDialogController;
    FPackIntoOpenArchive: Boolean;
    FSearchDlg: TSearchDialogController;
    FDirSync: TDirSyncDialogController;
    FDiffView: TDiffViewer;
    FKeymapHost: TDualPanelKeymapHost;
    FShiftSelect: TShiftSelectGesture;
    FClickHost: TDualPanelClickHost;
    FDrawHost: TDualPanelDrawHost;
    FPanelHost: TDualPanelPanelHost;
    FDragHost: TDualPanelDragHost;
    FEmbeddedHost: TDualPanelEmbeddedHost;
    FCmdLineDrawHost: TDualPanelCmdLineDrawHost;
    FStatusHost: TDualPanelStatusHost;
    FStatusKinds: TArray<TStatusSegKind>;
    FFreeInputHost: TDualPanelFreeInputHost;
    /// <summary>True while a plugin feeds keys through PluginSendKey, so they are
    /// not published back as user keystrokes.</summary>
    FInjectingKeys: Boolean;
    FModalInputHost: TDualPanelModalInputHost;
    FFilesDrawHost: TDualPanelFilesDrawHost;
    /// <summary>Ordered "which overlay currently owns keyboard input" table
    /// consulted by HandleInput - see TInputOverlayEntry. Recomputed from
    /// live state on every keypress rather than push/pop: FDialog routinely
    /// opens on top of an already-active FJobs (e.g. hdkJobConfirm), and a
    /// persisted stack would need a Pop at every one of FDialog.Open's many
    /// call sites to avoid leaving a stale entry that swallows all future
    /// input - this table can't desync because it has no state to desync.
    /// Built once in Create, after the overlay objects it closes over exist.</summary>
    FInputOverlays: TArray<TInputOverlayEntry>;
    FStatusFree: TFreeSpaceCache;
    FSideFree: array[TPanelSide] of TFreeSpaceCache;
    FLastClickCol: Integer;
    FLastClickRow: Integer;
    FLastClickTick: Cardinal;
    /// <summary>Potential OLE / panel file drag after list MouseDown.</summary>
    FDragArmed: Boolean;
    FDragStartCol: Integer;
    FDragStartRow: Integer;
    FDragUris: TArray<string>;
    FFileScrollDragging: Boolean;
    FFileScrollSide: TPanelSide;
    FFileScrollWorkspaceId, FFileScrollTabId: Cardinal;
    FFileScrollStartRow, FFileScrollStartOffset: Integer;
    // A drag between the panels of this window (hosts without an OS drag): the pointer
    // has left the press cell and the panel under it is highlighted as the target.
    FPanelDragActive: Boolean;
    /// <summary>The border between the panels is being dragged with the mouse.</summary>
    FSplitDragActive: Boolean;
    /// <summary>Columns from the pressed cell to the first column of the right panel.</summary>
    FSplitGrabOffset: Integer;
    /// <summary>Width the panels were last laid out in.</summary>
    FPanelsWidth: Integer;
    FPanelDragSourceSide: TPanelSide;
    /// <summary>Mouse reorder for workspace / panel tabs.</summary>
    FTabDragKind: Integer; // 0=none, 1=workspace, 2=panel left, 3=panel right
    FTabDragFrom: Integer;
    FTabDragHover: Integer;
    FTabDragArmed: Boolean;
    FTabDragActive: Boolean;
    FTabDragStartCol: Integer;
    FTabDragStartRow: Integer;
    FDropHighlightActive: Boolean;
    FDropHighlightSide: TPanelSide;
    FDropHighlightURI: string;
    FDropHighlightRow: Integer;
    // Totals of the marked rows, valid while the marked set and the rows stay
    // the same (every repaint asks for them).
    FSelTotals: array[TPanelSide] of record
      Valid: Boolean;
      Source: TArray<string>;
      Bytes: Int64;
      Files, Folders: Integer;
    end;
    FPlainTotals: array[TPanelSide] of record
      Valid: Boolean;
      Bytes: Int64;
      Files, Folders: Integer;
    end;
    FFolderSizeMgr: TFolderSizeCalculationManager;
    function ActiveWorkspace: TDualPanelWorkspaceTab;
    procedure SaveActiveWorkspace(const AWs: TDualPanelWorkspaceTab);
    function ActivePanel(var AWs: TDualPanelWorkspaceTab): TPanelState;
    procedure SetActivePanel(var AWs: TDualPanelWorkspaceTab; const APanel: TPanelState);
    function ModelForSide(ASide: TPanelSide): IPanelModel;
    function RowsForSide(ASide: TPanelSide): TPanelRows;
    function RowCountForSide(ASide: TPanelSide): Integer;
    function TryRowAtSide(ASide: TPanelSide; AIndex: Integer;
      out ARow: TPanelRow): Boolean;
    /// <summary>Active workspace/panel/tab/rows for the active side. Returns False
    /// (nothing else populated meaningfully) when the active side has no rows.</summary>
    function GetActiveRowContext(out AWs: TDualPanelWorkspaceTab;
      out APanel: TPanelState; out ATab: TTab; out ARows: TPanelRows): Boolean;
    /// <summary>GetActiveRowContext plus the row under the cursor. Returns False
    /// when the active side has no rows.</summary>
    function GetActiveRow(out AWs: TDualPanelWorkspaceTab; out APanel: TPanelState;
      out ATab: TTab; out ARows: TPanelRows; out ARow: TPanelRow;
      out AIdx: Integer): Boolean;
    /// <summary>False while a modal dialog, search UI, foreground job, or
    /// ask-phase job owns the UI. Background running jobs do not block.</summary>
    function CanStartOperation: Boolean;
    /// <summary>Guard shared by SwapPanels / EqualizeOtherPanelToActive /
    /// EqualizeActivePanelFromOther: only a panels workspace, with no modal
    /// UI (menus, drive popup) in the way, can have its layout rearranged.
    /// Also cancels any in-flight drive preview, as all three callers do.</summary>
    function CanStartPanelLayoutChange(const Ws: TDualPanelWorkspaceTab): Boolean;
    procedure FlushPendingJobAsk;
    procedure SyncJobProgressDialog;
    function CloseJobProgressForReplacement: Boolean;
    procedure RequestStopConfirm(const AQuestion: string; const AOnAccept, AOnReject: TProc);
    procedure AnswerStopConfirm(AAccepted: Boolean);
    procedure RequestJobListCancel(AIndex: Integer; AAll: Boolean);
    function HandleJobListAction(const AControlId: string): Boolean;
    procedure HostRequestJobStop;
    procedure HostQueueAction(AAction: TQueueAction);
    procedure RunQueueAction(AAction: TQueueAction);
    procedure HostRequestSearchStop;
    procedure HostHideSearchResults;
    function HostCurrentFindSession: string;
    procedure HostSearchLimitReached;
    procedure HostSearchCloudOnly(ACount: Integer);
    procedure HostSearchBackgroundDone(AFound: Integer);
    function HostOpenFindSession(var ASessionId: string; const ARoot, AMask: string;
      const AHits: TArray<TFindHit>): Boolean;
    procedure HostUpdateFindSession(const ASessionId, ARoot, AMask: string;
      const AHits: TArray<TFindHit>);
    function HostFindSessionShown(const ASessionId: string): Boolean;
    procedure OpenJobList;
    function KeymapActiveSide: TPanelSide;
    procedure KeymapToggleConsole;
    procedure KeymapRequestQuit;
    procedure BindKeymapHost;
    procedure BindClickHost;
    procedure BindDrawHost;
    procedure BindPanelHost;
    procedure BindDragHost;
    procedure BindEmbeddedHost;
    procedure BindCmdLineDrawHost;
    procedure BindStatusHost;
    procedure BindFreeInputHost;
    procedure BindModalInputHost;
    procedure BindFilesDrawHost;
    procedure BindDialogControllers;
    procedure BindRuntimeControllers;
    procedure SeedDefaultWorkspaces;
    procedure HostSetDialogKind(AKind: THostDialogKind);
    procedure HostUnfocusCmd;
    procedure HostShowShellStub(const ATitle, ADetail: string);
    procedure ShowPathsInTmpPanel(APaths: TArray<string>);
    procedure HostWorkspaceEmptySave;
    function HostTryGetHotlistUri(out AUri: string): Boolean;
    function HostTryGetCmdHistory(out AItems: TArray<string>): Boolean;
    procedure HostApplyCmdHistory(const ACommand: string);
    function HostGetActiveThemeId: string;
    procedure HostSelectTheme(const AThemeId: string);
    procedure HostPreviewTheme(const ASpec: TThemeSpec);
    function HostGetDisplaySettings: TDisplaySettings;
    procedure HostApplyDisplaySettings(const ASettings: TDisplaySettings);
    procedure SetPreviewFont(const AHandler: TSettingsPreviewFont);
    procedure HostOpenTerminal(const AProfileId, ACwd: string);
    procedure HostSetConsoleProfile(const AProfileId: string);
    function HostGetConsoleProfile: string;
    function HostGetConsoleStartOnLaunch: Boolean;
    procedure HostSetConsoleStartOnLaunch(AValue: Boolean);
    function HostGetConsoleCwdToPanels: Boolean;
    procedure HostSetConsoleCwdToPanels(AValue: Boolean);
    function HostActivePanelUri: string;
    function LinkSide: TPanelSide;
    function LinkFolderUri: string;
    function HostInPanelsWorkspace: Boolean;
    function HostLastSelectMask: string;
    function HostSelectFolders: Boolean;
    function GetSelectFolders: Boolean;
    procedure SetSelectFolders(AValue: Boolean);
    function HostTryGetCursorItem(out AName, AUri, ATargetUri: string;
      out AIsParent: Boolean): Boolean;
    procedure HostRememberStubUri(const AUri: string);
    procedure HostCmdLineSubmit(const ACommand: string);
    function HostCmdLineNames: TArray<string>;
    procedure HostFolderSizeProgress(ASide: TPanelSide; ACompleted, APending: Integer;
      AFolderBytes: Int64; const AFolderURI: string);
    function HostPanelBounds(ASide: TPanelSide): TRectI;
    function HostPanelPath(ASide: TPanelSide): string;
    function HostPanelDriveDirs(ASide: TPanelSide): TPanelDriveDirs;
    procedure HostOpenJobConfirm(const ATitle, AMessage: string);
    function HostPackSecurity(const AArchivePath, APassword: string;
      AEncryptNames: Boolean; ALevel: Integer): Boolean;
    /// <summary>The password, encrypted-names and compression fields of the Pack
    /// dialog apply to 7z only (and not to an archive that is already open as a
    /// folder): they are greyed out otherwise.</summary>
    procedure UpdatePackDialogFields;
    procedure WarnCloudOnlySources;
    procedure HostDialogValueChanged(const AControlId: string);
    procedure HostRejectJob(const ATitle, AMessage: string);
    procedure HostWarnJob(const AMessage: string);
    function HostAssignPaletteKey(AAction: TKeymapAction;
      const APluginCommand: string): Boolean;
    procedure HostKeymapListClosed;
    procedure HostOpenOverwriteAsk(const APath, ANewLine, AExistingLine: string);
    procedure HostOpenDeleteError(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean);
    procedure HostOpenIOErrorAsk(const AHeadline, APath, AErrorLine: string);
    procedure HostJobFinished(ASuccess: Boolean);
    procedure HostClearJobSelection(const AOriginSrc: string;
      const AKeep: TArray<string>);
    procedure HostReloadJobPanels(const AOriginSrc, AOriginDst: string);
    function HostApplyFindResults(const ARoot, AMask: string;
      const AHits: TArray<TFindHit>; AUpdate: Boolean): Boolean;
    function HostSearchBlocked: Boolean;
    procedure HostPrepareSearchUi;
    function HostIsAlive: Boolean;
    procedure HostMenuSortSelect(AColumn: TPanelSortColumn);
    procedure HostMenuSortPluginSelect(AColumn: TPanelSortColumn; const APluginId: string);
    procedure HostMenuSortPriorityToggle;
    procedure HostMenuColumnModeSelect(AMode: TPanelColumnMode);
    procedure HostMenuColumnSetSelect(const AName: string);
    procedure ApplyColumnSet(ASide: TPanelSide; const ASet: TColumnSet);
    function OverlayDialogVisible: Boolean;
    function OverlaySearchActive: Boolean;
    function OverlayJobActive: Boolean;
    function OverlayStubVisible: Boolean;
    function OverlayUserMenuVisible: Boolean;
    function OverlaySortMenuVisible: Boolean;
    function OverlayColumnModeMenuVisible: Boolean;
    function OverlayDrivePopupVisible: Boolean;
    procedure HostLeftDirWatch;
    procedure HostRightDirWatch;
    procedure HostNavigateSide(ASide: TPanelSide; const AURI: string);
    /// <summary>Folder tree navigation: moves ASide without taking the focus
    /// from the side that has it.</summary>
    procedure HostTreeNavigate(ASide: TPanelSide; const AURI: string);
    procedure DrawHostFilesHeaders(const ABounds: TRectI; const APanel: TPanelState);
    procedure DrawHostFilesList(const AListBounds: TRectI; const ATab: TTab;
      AActive: Boolean; AMode: TPanelColumnMode;
      const ACustom: TCustomColumnsConfig; ASide: TPanelSide);
    procedure DrawHostFilesScroll(AX, ATop, ABottom, APos, ACount, AViewH: Integer);
    procedure PreviewCycleActiveDrive(ADelta: Integer);
    function TryPasteClipboardToCmdLine: Boolean;
    procedure HostRestoreGrayOpKey(var AKey: Word; var AKeyChar: Char);
    procedure CmdLineStripColors(out AFg, ABg: TAlphaColor);
    procedure CmdLineFocusAccent(out AFg, ABg: TAlphaColor);
    procedure CloseHostDocument(AIndex: Integer);
    procedure CloseHostTerminal(AIndex: Integer);
    procedure DrawHostDialog(AWidth, AHeight: Integer);
    procedure DrawHostSubmenu(AWidth: Integer);
    function ClickOverlaySnapshot: TClickOverlaySnapshot;
    function HandleFilePanelScroll(ASide: TPanelSide; ACol, ARow: Integer;
      ADragging: Boolean): Boolean;
    function ClickHandleTopMenu(ACol, ARow: Integer): Boolean;
    function ClickHandleDocument(ACol, ARow: Integer; AShift: TShiftState): Boolean;
    function ClickHandleTerminal(ACol, ARow: Integer; AShift: TShiftState): Boolean;
    function ClickHandleDialog(ACol, ARow: Integer; AShift: TShiftState): Boolean;
    procedure ClickLayoutSearch(AWidth, AHeight: Integer);
    function ClickSearchBounds: TRectI;
    procedure ClickLayoutJob(AWidth, AHeight: Integer);
    function ClickJobBounds: TRectI;
    procedure ClickCancelOverwrite;
    procedure ClickCancelDelete;
    procedure ClickCancelIOError;
    procedure ActivateSide(ASide: TPanelSide);
    procedure ClosePanelTabOnSide(ASide: TPanelSide);
    procedure TogglePanelConsoleMode;
    procedure ReloadKeymapProfile;
    procedure EditGotoLine;
    procedure EditFind;
    procedure EditFindReplace;
    procedure EditEncoding;
    procedure EditUndo;
    procedure EditRedo;
    procedure EditToggleMarks;
    procedure EditHexToggle;
    procedure EditSortLines;
    procedure EditSortLinesDesc;
    procedure EditUniqueLines;
    procedure EditReflow;
    procedure EditShiftRight;
    procedure EditShiftLeft;
    procedure EditBookmarkToggle;
    procedure EditBookmarkNext;
    procedure EditBookmarkPrev;
    procedure EditBookmarkList;
    procedure EditAutoIndent;
    procedure EditChangeCase;
    procedure EditAlignLeft;
    procedure EditAlignCenter;
    procedure EditAlignRight;
    procedure EditSoftWrap;
    procedure EditAutoWrap;
    procedure EditIncSearch;
    procedure EditDrawLines;
    procedure EditCopy;
    procedure EditCut;
    procedure EditPaste;
    procedure ClipboardCopyFiles(ACut: Boolean);
    procedure ClipboardPasteFiles;
    function FileClipStillOurs: Boolean;
    /// <summary>Where the user is, for the built-in menu rules.</summary>
    function TopMenuContext: TTopMenuEnableContext;
    function TopMenuActionIsEnabled(AAction: TTopMenuAction): Boolean;
    /// <summary>Builds a fresh single-tab-per-URI panel with this app's
    /// default view settings (full columns, unsorted, hidden files shown)
    /// - used by Create to seed the two initial workspaces.</summary>
    function MakePanelState(const AUris: array of string): TPanelState;
    procedure ModelInvalidated(AWindowId: Integer);
    procedure MaybeAskArchivePassword(ASide: TPanelSide);
    procedure HandlePluginNavigate(const ATopic: string; const APayload: TObject);
    procedure HandleRowVisibility(const ATopic: string; const APayload: TObject);
    procedure HandlePluginReload(const ATopic: string; const APayload: TObject);
    procedure ReloadSidesShowing(const AUri: string);
    procedure HandleArchivePasswordCommand(const AControlId, APassword: string);
    /// <summary>The smallest encrypted file among AURIs in the 7z archive the
    /// active panel shows, when that archive has no checked password yet.
    /// With AIncludeZip an encrypted entry of a local ZIP counts too; it is
    /// probed through the 7z backend, since the built-in ZIP layer cannot
    /// decrypt.</summary>
    function FindLockedArchiveFile(const AURIs: TArray<string>;
      out AArchivePath, AProbeUri: string; AIncludeZip: Boolean = False): Boolean;
    /// <summary>The URI to read ARow from: the 7z:// twin of an encrypted ZIP
    /// entry (when 7z.dll is there), otherwise the row's own URI.</summary>
    function ReadableRowUri(const ARow: TPanelRow): string;
    /// <summary>Runs AAction at once, or - when AURIs include an encrypted
    /// file of a 7z archive with no checked password - after the password is
    /// entered and checked on the smallest such file. Esc drops AAction.</summary>
    procedure RunWithArchivePassword(const AURIs: TArray<string>; const AAction: TProc;
      AIncludeZip: Boolean = False);
    procedure OpenArchiveActionPrompt(AWrong: Boolean);
    procedure CheckArchiveActionPassword;
    procedure LoadSide(ASide: TPanelSide);
    procedure ReloadActiveRows;
    /// <summary>Re-lists both panels, except a search-results panel none of
    /// whose files lies under APaths (an empty or unknown path reloads all).</summary>
    procedure ReloadPanelsTouching(const APaths: array of string);
    /// <summary>Drops the results that no longer exist from a search-results
    /// panel (existence is checked off the UI thread), then re-lists it.</summary>
    procedure PruneFindSide(ASide: TPanelSide; const AURI: string;
      const APaths: array of string);
    procedure SyncDirWatches;
    procedure PauseDirWatchesForJob;
    procedure HostJobUiClosed;
    procedure SoftReloadSide(ASide: TPanelSide; AForce: Boolean = False);
    procedure HandleDirWatch(ASide: TPanelSide);
    procedure FlushDirWatchPending;
    procedure NavigateSideTo(ASide: TPanelSide; const AURI: string;
      AAddToHistory: Boolean = True; const ASelectName: string = '';
      AFocus: TPanelNavigationFocus = pnfActivate);
    procedure NavigateActiveTo(const AURI: string);
    /// <summary>Apply a verified local destination without taking focus.</summary>
    procedure ApplyPairTarget(ASide: TPanelSide; const Target: string);
    procedure MirrorPairedStep(ASide: TPanelSide; const AOldUri, ANewUri: string);
    procedure NavigateActiveToDriveRoot;
    /// <summary>"Go to file": navigate the active panel to the folder holding
    /// APath and land the cursor on the item itself. Shared by the Alt+F7
    /// results dialog (its Goto button) and by Enter inside a find:// panel.</summary>
    procedure GotoFileLocation(const AFilePath: string);
    procedure HistoryBack;
    procedure GoHistoryBack(AShowPopup: Boolean);
    procedure HistoryForward;
    procedure ActivateCurrent;
    /// <summary>Enter on ARow of ATab's listing: open, enter, run, go back.</summary>
    procedure ActivateRow(const ATab: TTab; const ARow: TPanelRow);
    /// <summary>Up one level: activates the ".." row of the active panel.</summary>
    procedure GoToParent;
    function HostResolveDriveTarget(ASide: TPanelSide; ALetter: Char;
      const ADefaultUri: string): string;
    function DriveTargetUri(ASide: TPanelSide; ALetter: Char;
      const ADefaultUri: string): string;
    procedure RefreshActive;
    function HandleQuickSearchInput(var AKey: Word; AShift: TShiftState; var AKeyChar: Char): Boolean;
    procedure ClearQuickSearch;
    procedure StartQuickSearch;
    procedure DrawQuickSearchField(const ABounds: TRectI);
    function GetStickyQuickSearch: Boolean;
    procedure SetStickyQuickSearch(AValue: Boolean);
    function GetQuickSearchKeepEmpty: Boolean;
    procedure SetQuickSearchKeepEmpty(AValue: Boolean);
    function GetQuickSearchFilter: Boolean;
    procedure SetQuickSearchFilter(AValue: Boolean);
    function GetQuickSearchKeepFilter: Boolean;
    procedure SetQuickSearchKeepFilter(AValue: Boolean);
    function GetQuickSearchFuzzy: Boolean;
    procedure SetQuickSearchFuzzy(AValue: Boolean);
    procedure OpenPanelFilter;
    function HandlePanelFilterCommand(const AControlId: string): Boolean;
    /// <summary>Fills FFilterPresets and FFilterHistoryCount; returns the list rows.</summary>
    function LoadPanelFilterItems: TArray<string>;
    /// <summary>Del / Shift+Del in the filter list: drops the selected recent
    /// mask or the whole filter history and refills the open list.</summary>
    procedure RemovePanelFilterHistory(AAll: Boolean);
    procedure ApplyPanelFilter(const AMask: string);
    procedure ClearPanelFilter;
    procedure RestoreSelection;
    function DescriptionOf(const ADirUri, AName: string): string;
    procedure ToggleInsertSelect;
    /// <summary>Shift+Up/Down/Left/Right/Home/End/Pg*: mark the rows passed, then
    /// move. The first move picks select or deselect (the opposite of the mark
    /// on the row it starts from) and later moves keep it until Shift is
    /// released. Unit steps: leaving row only. AExcludeLanding (Brief
    /// Left/Right): [From..To) - includes the row before landing, not the
    /// landing.</summary>
    procedure MoveCursorWithSelect(ADelta: Integer;
      AExcludeLanding: Boolean = False);
    /// <summary>Selected items (or the cursor item) to the clipboard, one per
    /// line: full paths, or bare names when ANameOnly. '..' stands for the
    /// current folder.</summary>
    procedure CopyItemsToClipboard(ANameOnly: Boolean);
    procedure CopyFullPathToClipboard;
    procedure CopyItemNameToClipboard;
    procedure SelectAllActive;
    procedure UnselectAllActive;
    procedure InvertSelectionActive;
    procedure BeginSelectByMask(AUnselect: Boolean);
    procedure ApplySelectMask(const AMask: string; AUnselect: Boolean;
      ASelectFolders: Boolean);
    /// <summary>FAR Shift+Gray+/Gray?: select/deselect all files (no folders), instantly.</summary>
    procedure ApplySelectAllFiles(AUnselect: Boolean);
    /// <summary>FAR Ctrl+Gray+/Gray?: select/deselect files sharing the cursor
    /// file's extension, instantly (no dialog).</summary>
    procedure ApplySelectByExtension(AUnselect: Boolean);
    /// <summary>FAR Alt+Gray+/Gray?: select/deselect files sharing the cursor
    /// file's name stem (no extension).</summary>
    procedure ApplySelectByName(AUnselect: Boolean);
    /// <summary>Toast when a mask (de)selection left the selection as it
    /// was -- the only case where nothing on screen answers the key.</summary>
    procedure NoteSelectionUnchanged(ABefore: Integer; const ATab: TTab;
      const AMask: string);
    procedure SubmitCommandLine;
    procedure RunConsoleCommand(const ACommand: string);
    /// <summary>FAR Shift+Enter: cmdline or cursor file as a separate OS process.</summary>
    procedure RunDetached;
    /// <summary>The command line runs in the console, which shows it for a
    /// moment (OnRunInBackground, Options > Console...) and gives the panels back.
    /// An empty command line runs the console program under the cursor instead.</summary>
    procedure RunInBackground;
    /// <summary>The command line runs in a new terminal tab, in the shell of the
    /// background console. An empty command line runs the console program under
    /// the cursor in the terminal tab of the panels tab instead.</summary>
    procedure RunInNewTab;
    function PanelCommandCwd: string;
    procedure NotifyShellCwdSync;
    /// <summary>Lets the background shell leave a folder that is about to be
    /// deleted or moved: Windows refuses to remove a process's current folder.</summary>
    function ReleaseShellDirs(const ASources: TArray<string>): Boolean;
    /// <summary>Runs AAction at once, or a moment later when the shell had to
    /// leave one of ASources first.</summary>
    procedure RunAfterShellRelease(const ASources: TArray<string>; const AAction: TProc);
    /// <summary>kaSyncConsoleDir (Ctrl+Shift+O) while Dual Panel is active:
    /// force-push the active panel's dir into the console, ignoring
    /// AutoSyncConsoleCwd (that setting only gates the automatic push).</summary>
    procedure SyncConsoleDirNow;
    function TryResolveCommandPath(const AText: string; out AURI: string): Boolean;
    procedure NotifyChanged;
    /// <summary>A toast with the useful keys the first time a state is entered:
    /// a special folder, selected files, a second tab, the console, a terminal,
    /// the viewer, the editor, a typed command and so on (uKeyHints).</summary>
    procedure ShowSituationHint;
    /// <summary>The situations that hold in the active workspace now.</summary>
    function CurrentHintSituations: THintSituations;
    /// <summary>True when the hint of ASituation was due and is on screen.</summary>
    function ShowKeyHint(ASituation: THintSituation): Boolean;
    procedure CloseDrivePopup;
    procedure ToggleDrivePopup(ASide: TPanelSide);
    /// <summary>The tree is open over a panel of this workspace, focused or not.</summary>
    function HandleTreeNavigation(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    function TreeTab(ASide: TPanelSide): TTab;
    function TreeOwnerActive: Boolean;
    procedure TreeChanged;
    procedure OpenTabTree(ASide: TPanelSide);
    function FolderTreeShown: Boolean;
    /// <summary>The tree is open and its side is the active one.</summary>
    function OverlayFolderTreeVisible: Boolean;
    function HandleFolderTreeInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    function HandleFolderTreeClick(ALocalCol, ALocalRow: Integer): Boolean;
    procedure DrawFolderTree;
    /// <summary>Alt+F10: the folder tree of the active panel's drive, or
    /// closes it.</summary>
    procedure ToggleFolderTree;
    procedure CloseFolderTree;
    function HandleDrivePopupInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    function HandleDrivePopupClick(ALocalCol, ALocalRow: Integer): Boolean;
    procedure DrawDrivePopup;
    procedure ShowHistoryPopup(ASide: TPanelSide; const ATab: TTab);
    procedure CloseHistoryPopup;
    procedure DrawHistoryPopup;
    procedure CloseJobUi;
    function CanBeginAnotherJob: Boolean;
    procedure BeginJob(AKind: TPanelJobKind; ADeleteToRecycleBin: Boolean = True);
    procedure BeginDeleteCursor;
    procedure BeginTransferJob(const ASources: TArray<string>; const ADestDirURI: string;
      AKind: TPanelJobKind; const AOrigin: string = '');
    procedure BeginPackZip;
    procedure BeginUnpackZip;
    function CollectActiveSources: TArray<string>;
    function OppositeSide(ASide: TPanelSide): TPanelSide;
    procedure DrawJobPopup;
    function HandleJobInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    procedure OpenUserMenu;
    procedure CloseUserMenu;
    procedure OpenSortMenu;
    procedure CloseSortMenu;
    procedure OpenColumnModeMenu;
    procedure CloseColumnModeMenu;
    procedure OpenHelp;
    procedure OpenHelpAt(const ATopic: string);
    /// <summary>Context F1: THelpScreen from what is on screen now.</summary>
    function CurrentHelpScreen: THelpScreen;
    procedure HelpChanged(Sender: TObject);
    procedure QuickTextChanged(Sender: TObject);
    function HelpVisible: Boolean;
    function DiffViewVisible: Boolean;
    procedure HostUserMenuAction(AAction: TUserMenuAction; AParent: TUserMenuItem;
      AIndex: Integer);
    function HostUserMenuContext: TUserMenuContext;
    procedure HostRunUserMenuCommand(const ACommand: string; AReturnToPanels: Boolean);
    procedure DrawUserMenu;
    procedure DrawSortMenu;
    procedure DrawColumnModeMenu;
    function HandleUserMenuInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    function HandleSortMenuInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    function HandleColumnModeMenuInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    procedure OpenStub(AKind: TStubKind; const ATitle, ADetail: string);
    procedure CloseStub;
    /// <summary>Closes the drive popup and any open top-menu-bar overlay
    /// (user menu, sort menu, column-mode menu, stub) and unfocuses the
    /// command line - the shared "make way for a dialog" step run before
    /// most Open*Dialog handlers.</summary>
    procedure CloseTransientUiBeforeDialog;
    procedure DrawStub;
    function HandleStubInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    procedure BeginMkDir;
    procedure ConfirmMkDir(const AName: string);
    procedure BeginCreateLink;
    procedure BeginEditLink;
    procedure ConfirmCreateLink(const ALinkName, ATarget: string; AKind: TLinkKind;
      ARelative: Boolean);
    procedure ConfirmEditLink(const APath, ATarget: string);
    /// <summary>Rewrites the targets of the marked links (or the one under the
    /// cursor) relative to their folders, or as absolute paths.</summary>
    procedure ConvertLinks(ARelative: Boolean);
    procedure LinksRelative;
    procedure LinksAbsolute;
    procedure BeginSetAttributes;
    /// <summary>F4 in the drive list: attributes of the drive's root folder.</summary>
    procedure HostDriveAttributes(const APath: string);
    procedure HostDriveDisconnect(const AInfo: TDriveInfo);
    procedure DisconnectDriveNow(const AInfo: TDriveInfo);
    procedure HostSystemProperties(APaths: TArray<string>);
    procedure ShowProperties;
    /// <summary>Shift+F10 / Menu: the Windows context menu for the selection
    /// (else the cursor item, or the folder itself on ".."), at the cursor
    /// row; local files and folders only.</summary>
    procedure ShowShellContextMenu;
    procedure ShowOpenWithMenu(const APaths: TArray<string>);
    procedure ApplySetAttributes(const APaths: TArray<string>; const APlan: TFileAttrPlan);
    procedure BeginCompareFiles;
    procedure HandleCompareResultCommand(const AControlId: string);
    procedure DiffViewerClosed(Sender: TObject);
    function TryCompareOverwriteAsk: Boolean;
    /// <summary>Ctrl+Shift+C: select what differs between the two panels.</summary>
    procedure CompareFolders;
    procedure DispatchCompareOptionsCommand(const AControlId: string);
    procedure LeaveRemovedFolder(ASide: TPanelSide);
    procedure NavigateToRecycleBin;
    procedure RestoreCursorItemFromRecycleBin;
    function ActivePanelIsTmp: Boolean;
    function ActivePanelIsWorkspace: Boolean;
    procedure TmpRemoveSelected;
    procedure TmpRemoveSources(Sources: TArray<string>);
    procedure WorkspaceUnlinkSelected;
    procedure TmpGotoCursorFile;
    procedure TmpGotoOpposite;
    procedure WorkspaceGotoOpposite;
    procedure TmpSaveList;
    procedure ConfirmTmpSaveList(const AFileName: string);
    procedure BeginNewFile;
    procedure ConfirmNewFile(const AName: string);
    procedure BeginRename;
    procedure ConfirmRename(const AName: string);
    procedure BeginCopyInPlace;
    procedure ConfirmCopyInPlace(const AName: string);
    procedure DialogChanged(Sender: TObject);
    procedure HostDialogChanged;
    procedure ApplyHostDialogUpdates(const AJson: string);
    procedure DialogCommand(const AControlId, AValuesJson: string);
    /// <summary>DialogCommand's `case FDialogKind of` - one branch per
    /// THostDialogKind. Returns False from the (rare) branches that must
    /// skip DialogCommand's trailing NotifyChanged/FlushDirWatchPending
    /// (matches those branches' original bare `Exit;`).</summary>
    function DispatchDialogCommand(AKind: THostDialogKind;
      const AControlId, AValuesJson: string;
      const AFields: TDialogCommandFields): Boolean;
    procedure InvalidateFreeSpace;
    procedure RequestFreeSpace(const APath: string);
    /// <summary>Free-space line of the NDN panel footer for ASide, requested in the
    /// background after file operations or a drive change.
    /// AUsedPermille is the used share of the drive in thousandths (0 = unknown).</summary>
    function PanelFreeLine(ASide: TPanelSide; const AUri: string;
      out AUsedPermille: Integer): string;
    procedure ResolveRelativeCommandAsync(const AText, ABaseDir, ACommand: string);
    /// <summary>A path typed into the command line: an existing file runs
    /// (ShellOpenPath), anything else is navigated to.</summary>
    procedure OpenOrNavigateAsync(const AURI, ACommand: string);
    procedure ExecuteTopMenuAction(AAction: TTopMenuAction);
    procedure OpenAboutDialog;
    /// <summary>Help > Updates: forwarded to OnOpenUpdates (the updater lives
    /// in the form, not in the panel window).</summary>
    procedure OpenUpdates;
    /// <summary>Options > Restore hidden dialogs.</summary>
    procedure RestoreHiddenDialogsNow;
    procedure HelperActiveChanged(AActive: Boolean);
    procedure RunMkDir(const AVfs: IVirtualFileSystem; const AURI, ASelectName: string;
      AMayElevate: Boolean);
    procedure RunRename(const AVfs: IVirtualFileSystem; const AFromURI, AToURI,
      ANewName: string; AMayElevate: Boolean);
    function CanElevateLocal(const AURI: string): Boolean;
    /// <summary>Asks whether to repeat a failed operation with administrator
    /// rights; AAction runs after a yes (the UAC prompt follows).</summary>
    procedure OfferElevated(const AAction: TProc);
    /// <summary>Asks for the administrator password (POSIX sudo) and reports
    /// whether the system accepted it.</summary>
    procedure AskElevationPassword(const ADone: TProc<Boolean>);
    procedure OpenPluginListDialog;
    procedure ShowPluginList(ASelectedIndex: Integer);
    procedure BeginHostColorPick(const AFieldId: string);
    procedure FinishHostColorPick(const AControlId: string);
    function HandlePluginPermsCommand(const AControlId: string): Boolean;
    function HandlePluginInfoCommand(const AControlId: string): Boolean;
    function HandlePluginListCommand(const AControlId: string): Boolean;
    procedure OpenFolderHistoryDialog;
    procedure OpenFolderFrecentDialog;
    procedure OpenFileHistoryDialog;
    procedure OpenCommandPalette;
    procedure HostOpenHistoryFile(const AURI: string; AEdit: Boolean);
    procedure HostGotoHistoryFile(const AURI: string);
    procedure OpenCmdHistoryDialog;
    procedure BeginApplyCommand;
    procedure OpenFolderHotlistDialog;
    procedure BeginFolderHotlistAdd;
    procedure OpenWorkspaceLibraryDialog;
    procedure BeginWorkspaceLibrarySave;
    /// <summary>Links the marked rows of the active panel (all of them when none
    /// is marked) in ws:/// and shows it in the other panel.</summary>
    procedure FindToWorkspace;
    procedure ToggleTabLock;
    procedure ShowWorkspaceBeside;
    procedure OpenSshConnectionsDialog;
    procedure OpenSshTerminal(const AConnectionId: string);
    procedure OpenUserAssociationsDialog;
    procedure OpenThemeDialog;
    function ActiveColumnsScheme: string;
    procedure OpenColumnsConfigDialog;
    procedure OpenMaskGroupsDialog;
    procedure OpenDisplayDialog;
    procedure OpenInterfaceDialog;
    procedure OpenColorCodingDialog;
    procedure OpenKeymapDialog;
    procedure BeginBranchView;
    procedure OpenTerminalProfileDialog;
    procedure OpenConsoleProfileDialog;
    procedure OpenDirSync;
    procedure OpenSearchDialog;
    procedure CloseSearchUi;
    procedure ArmPendingSelect(ASide: TPanelSide; const AName, AFolderUri: string;
      APinned: Boolean);
    procedure ClearPendingSelect;
    function PendingCreateEditorOpen: Boolean;
    procedure ApplyPendingSelect(ASide: TPanelSide; const ARows: TPanelRows);
    /// <summary>Notes the row under the cursor of ASide's active tab, so the
    /// cursor can return to it once the list is read again.</summary>
    procedure RememberCursorName(ASide: TPanelSide);
    procedure RememberCursorNames;
    /// <summary>Puts the cursor of ASide's active tab on the row it remembers,
    /// when the list has been read.</summary>
    procedure RestoreTabCursorSide(ASide: TPanelSide);
    procedure ClampCursorSide(ASide: TPanelSide);
    procedure DrawSearchUi;
    function HandleSearchInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    procedure RequestOpenViewer(const AURI: string);
    procedure RequestOpenEditor(const AURI: string);
    procedure OpenViewOrEdit(AEdit: Boolean);
    /// <summary>Alt+F3 / Alt+F4: the cursor file in the external viewer /
    /// editor (uExternalTools).</summary>
    procedure LaunchExternal(AEdit: Boolean);
    procedure ExternalView;
    procedure ExternalEdit;
    procedure OpenExternalToolsDialog;
    procedure OpenConsoleOptionsDialog;
    procedure BeginSaveConsoleOutput;
    procedure ClearConsoleBuffer;
    procedure SaveSettings;
    procedure BeginExportSettings;
    procedure BeginImportSettings;
    procedure BeginConfigLocation;
    procedure OpenEnvironmentProfiles;
    function MenuBarWidth(AWidth: Integer): Integer;
    function SaverCornerHit(ALocalCol, ALocalRow: Integer): Boolean;
    function HandleConfigLocationCommand(const AControlId: string): Boolean;
    /// <summary>mtn2-settings.zip in the folder of the active panel (the
    /// documents folder when that is not a plain folder).</summary>
    function SettingsFileDefaultPath: string;
    function HandleSettingsFileCommand(AKind: THostDialogKind;
      const AControlId: string; const AFields: TDialogCommandFields): Boolean;
    function HandleConsoleSaveCommand(const AControlId: string;
      const AFields: TDialogCommandFields): Boolean;
    procedure OpenMarkdownColorsDialog;
    procedure StartRenameBatchJob(const ASources, ADests: TArray<string>);
    procedure HostUndoRenameBatch;
    procedure HostEditPluginText(const APluginId, AText: string; const AOnDone: TProc<string>);
    /// <summary>Ctrl+Q: NC/NDN/FAR/TC convention - puts the opposite panel
    /// into pvkQuickView for any cursor row (file or directory), same toggle
    /// shape as ToggleAdjacentInfoPanel/pvkInfo. Image overlay vs placeholder
    /// is decided later in DrawQuickViewContent as the cursor moves.</summary>
    procedure ToggleQuickView;
    /// <summary>Ctrl+PgDn (FAR): enters the folder under the cursor, like
    /// Enter; a local file it enters as an archive whatever its extension -
    /// a ZIP signature (docx, xlsx, odt) in the built-in ZIP, anything else
    /// through the 7z plugin, which finds the format by content.</summary>
    procedure FolderDown;
    procedure CloseQuickView;
    function QuickViewTextShown: Boolean;
    function QuickViewPictureShown: Boolean;
    function OpenQuickInteractive: Boolean;
    procedure CloseQuickInteractive;
    procedure SyncQuickDirectorySurface(AHasRow: Boolean; const ARow: TPanelRow;
      const APanelUri: string);
    procedure SurfacePointerUsed(AHandle: Integer);
    function HandleQuickViewKey(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    procedure CancelFolderSize;
    procedure CalculateFolderSizeUnderCursor;
    function FolderSizeStubTitle: string;
    procedure InsertPanelItemToCmdLine(AFullPath: Boolean);
    procedure InsertPanelPathToCmdLine(AOtherPanel: Boolean);
    procedure InsertTextToCmdLine(const AText: string; AKeepFocus: Boolean = False);
    /// <summary>A local file by the Windows shell, or as a console program
    /// (OnLaunchConsoleFile) when it is one.</summary>
    procedure ShellOpenPath(const APath: string);
    procedure ShellOpenArchiveEntry(const AURI, AName: string);
    procedure ShellOpenSevenZipEntry(const ASevenUri, ADst: string; ARetried: Boolean);
    procedure RunUserCommandCurrent(const AURI, ACommandTemplate: string);
    procedure SetCmdFocused(AValue: Boolean);
    function ClickCmdLine(ACol, ARow: Integer; AShift: TShiftState): Boolean;
    /// <summary>Ctrl+Down / Alt+Down in the command line: its history as a
    /// drop-down above the line.</summary>
    procedure OpenCmdHistoryPopup;
    procedure ShowCmdHistorySuggestions(const AItems: TArray<string>);
    /// <summary>A click while the command-line history list is open: True
    /// when it landed on the list.</summary>
    function ClickCmdHistoryPopup(ACol, ARow: Integer): Boolean;
    procedure SetPanelFilterMask(const AText: string);
    /// <summary>The panel filter of the active side (Ctrl+I); each panel keeps
    /// its own in its model, '' when there is none.</summary>
    function ActivePanelFilterMask: string;
    function TrySpaceSelect(AKeyChar: Char; AShift: TShiftState): Boolean;
    function TryVimKey(AKeyChar: Char; AShift: TShiftState): Boolean;
    function HandleCmdLineInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    procedure SetConsoleMode(AValue: Boolean);
    procedure EnsureCursorVisible(var ATab: TTab; ARowCount, AViewH: Integer;
      AColCount: Integer = 1; AStep: Boolean = False);
    function ListViewHeight: Integer;
    function ListWidthForSide(ASide: TPanelSide): Integer;
    function ListColCountForSide(ASide: TPanelSide): Integer;
    procedure SyncPanelScrollAfterLayout;
    procedure ScrollFilePanelByWheel(ASide: TPanelSide; ADelta: Integer);
    procedure MoveCursor(ADelta: Integer);
    procedure SwitchSide;
    procedure SwapPanels;
    /// <summary>Gives both panels the same width again.</summary>
    procedure EqualPanelWidths;
    /// <summary>Moves the border between the panels by ADelta columns.</summary>
    procedure MoveSplit(ADelta: Integer);
    procedure SplitLeft;
    procedure SplitRight;
    procedure SetSplitShift(AShift: Integer);
    procedure EqualizeSourceOfSide(ASide: TPanelSide; out AUri, ASelectName: string);
    procedure EqualizeOtherPanelToActive;
    /// <summary>The cursor of the other panel moves to the row named like the
    /// row under the cursor of the active panel; the other panel keeps its
    /// folder and selection, and focus stays on the active panel.</summary>
    procedure CursorToSameNameInOtherPanel;
    /// <summary>Switches paired folders on or off for the active window tab
    /// (the flag is part of the tab's state and is kept in the session).</summary>
    procedure TogglePairedFolders;
    procedure CycleGroupBy;
    procedure EqualizeActivePanelFromOther;
    procedure TogglePanelVisible(ASide: TPanelSide);
    function IsPanelVisible(ASide: TPanelSide): Boolean;
    procedure ToggleAdjacentInfoPanel;
    function PanelViewKind(ASide: TPanelSide): TPanelViewKind;
    procedure SetPanelViewKind(ASide: TPanelSide; AKind: TPanelViewKind);
    procedure NextWorkspace;
    procedure PrevWorkspace;
    procedure SelectWorkspace(AIndex: Integer);
    procedure NewWorkspace;
    procedure NextPanelTab;
    procedure PrevPanelTab;
    function TabDestinations: TArray<string>;
    procedure RestoreClosedTab(AIndex: Integer);
    procedure ReopenTab;
    procedure ClosedTabs;
    procedure ClearClosedTabs;
    procedure DuplicateTab;
    procedure SetTabAppearance(AId: Cardinal; const AName: string; AColor: Integer);
    procedure NamedProfile;
    procedure NamePanelTab;
    procedure ResetPanelTabName;
    procedure ColorPanelTab;
    procedure NewPanelTab;
    /// <summary>Ctrl+Shift+T for an explicitly named side - used by the
    /// double-click-on-empty-panel-tab-row path, where the panel that was
    /// clicked is not necessarily the active one yet.</summary>
    procedure NewPanelTabOnSide(ASide: TPanelSide);
    procedure CreatePanelTab(ASide: TPanelSide; AFocus: TPanelNavigationFocus);
    procedure SelectPanelTab(ASide: TPanelSide; AIndex: Integer);
    procedure ClosePanelTab(ASide: TPanelSide; AIndex: Integer);
    function SelectPanelTabAtCol(ASide: TPanelSide; const ABounds: TRectI;
      ACol: Integer): Boolean;
    function HitWorkspaceTabAtCol(ACol: Integer; out AIndex: Integer;
      out AIsClose: Boolean): Boolean;
    function HitPanelPlusAtCol(ASide: TPanelSide; const ABounds: TRectI;
      ACol: Integer): Boolean;
    function HitPanelTabAtCol(ASide: TPanelSide; const ABounds: TRectI;
      ACol: Integer; out AIndex: Integer; out AIsClose: Boolean): Boolean;
    procedure ArmTabDrag(AKind, AFrom, ACol, ARow: Integer);
    procedure CancelTabDrag;
    function UpdateTabDrag(ALocalCol, ALocalRow: Integer): Boolean;
    procedure CommitWorkspaceTabDrag(AFromIdx, AToIdx: Integer);
    procedure CommitPanelTabDrag(AFromIdx, AToIdx: Integer);
    procedure CommitTabDrag;
    procedure CloseWorkspace(AIndex: Integer);
    procedure RemoveWorkspaceTabAt(AIndex: Integer);
    function DocumentForWorkspace(AIndex: Integer): TEditorWindow;
    procedure ClearAllDocuments;
    function TerminalForWorkspace(AIndex: Integer): TTerminalWorkspaceWindow;
    procedure ClearAllTerminals;
    function EmbeddedAlive: Boolean;
    procedure SyncWindowTitle;
    procedure LayoutPanels(AWidth, AHeight: Integer);
    procedure DrawMenuBar(AWidth: Integer);
    procedure DrawWorkspaceTabBar(AWidth: Integer);
    function ButtonsInTabRow: Boolean;
    function ChromeDrawn: Boolean;
    function TabBarChrome(AWidth: Integer): TTabBarChrome;
    function WorkspaceTabMaxTitle(AWidth: Integer): Integer;
    procedure DrawTabBarChrome(AWidth: Integer);
    function ConsoleBarShown: Boolean;
    procedure DrawWindowButtons(const AGrid: TTerminalGrid; AWidth: Integer;
      AOnMenuBar: Boolean);
    function ChromeHoverAt(ALocalCol, ALocalRow: Integer): Integer;
    function ClickJobStrip(ACol: Integer): Boolean;
    /// <summary>Click on a plugin chip of the tab bar (shown while the status
    /// line is hidden): a toast with the segment's full text.</summary>
    function ClickPluginChip(ACol: Integer): Boolean;
    /// <summary>Runs the command a part of plugin status segment ASegment names
    /// (span key "c"); False when it has none.</summary>
    function ClickPluginStatusSegment(ASegment: Integer): Boolean;
    function ClickChrome(ALocalCol, ALocalRow: Integer): Boolean;
    function SelectWorkspaceAtCol(ACol: Integer): Boolean;
    function BeginRenameWorkspaceAtCol(ACol: Integer): Boolean;
    procedure ApplyWorkspaceTabTitle(const AName: string);
    procedure DrawPanel(const ABounds: TRectI; const APanel: TPanelState;
      ASide: TPanelSide; AActive: Boolean);
    procedure DrawPanelFiles(const ABounds: TRectI; const APanel: TPanelState;
      ASide: TPanelSide; AActive: Boolean; AFrame, ABodyBg: TAlphaColor);
    procedure DrawPanelInfoContent(const ABounds: TRectI; ASide: TPanelSide;
      AFrame, ABodyBg: TAlphaColor);
    /// <summary>Live preview of the active side's cursor row
    /// (NC/NDN/FAR/TC Ctrl+Q - opposite panel, follows the cursor without
    /// re-pressing Ctrl+Q). Only reissues the async decode when the row's
    /// URI changes; every redraw still refreshes the stored bounds so a
    /// resize doesn't leave the image scaled/positioned against stale
    /// geometry (see uOverlayRenderer.UpdateOverlayBounds).</summary>
    function QuickViewTarget(const AUri: string): string;
    procedure DrawQuickViewContent(const ABounds: TRectI; ASide: TPanelSide;
      AFrame, ABodyBg: TAlphaColor);
    procedure DrawPanelDriveLetters(const ABounds: TRectI; const ATab: TTab;
      ASide: TPanelSide; AFrame, ABodyBg: TAlphaColor);
    procedure NavigatePanelToDrive(ASide: TPanelSide; ALetter: Char);
    procedure PreviewCyclePanelDrive(ASide: TPanelSide; ADelta: Integer);
    procedure CommitDrivePreview;
    procedure CancelDrivePreview;
    procedure ApplyColumnMode(ASide: TPanelSide; AMode: TPanelColumnMode);
    procedure ApplyCustomColumns(ASide: TPanelSide; const AConfig: TCustomColumnsConfig);
    procedure SyncSideSort(ASide: TPanelSide);
    procedure ApplyHeaderSort(ASide: TPanelSide; ACol: TPanelSortColumn);
    procedure ApplyHeaderSortPlugin(ASide: TPanelSide; ACol: TPanelSortColumn;
      const APluginId: string);
    procedure ApplySortMode(ASide: TPanelSide; ACol: TPanelSortColumn);
    procedure ApplySortModePlugin(ASide: TPanelSide; ACol: TPanelSortColumn;
      const APluginId: string);
    procedure ToggleSortByPriority(ASide: TPanelSide);
    procedure ResortPanelsByPriority;
    procedure CommitSortAndRestoreCursor(ASide: TPanelSide;
      var AWs: TDualPanelWorkspaceTab; var APanel: TPanelState; var ATab: TTab;
      const ACurURI: string);
    procedure SyncSideShowHidden(ASide: TPanelSide);
    procedure ToggleShowHidden(ASide: TPanelSide);

    procedure ResolveChrome(APart: TPanelChromePart; AActive: Boolean;
      out AFg, ABg: TAlphaColor);
    procedure InvalidatePlainTotals;
    procedure SelectionTotalsOf(ASide: TPanelSide; const ATab: TTab;
      out ABytes: Int64; out AFiles, AFolders: Integer);
    procedure EnsurePlainTotals(ASide: TPanelSide; out ABytes: Int64;
      out AFiles, AFolders: Integer);
    function BuildTerminalStatusSegments: TArray<string>;
    procedure PopulatePanelStatusSnap(var Snap: TPanelStatusSnapshot;
      var Ws: TDualPanelWorkspaceTab);
    function BuildStatusOverlaySnap(const APath: string): TStatusOverlaySnapshot;
    function BuildPanelStatusSegments: TArray<string>;
    procedure DrawScrollBar(AX, ATop, ABottom, APos, ACount, AViewH: Integer;
      ADialogStyle: Boolean = False);
    procedure DrawCommandLine(AY, AWidth: Integer);
    function ChromeContext: TFunctionBarContext;
    function ActiveFolderUri: string;
    procedure DrawFunctionKeys(AY, AWidth: Integer);
    procedure DrawAppStatusLine(AY, AWidth: Integer);
    /// <summary>The F-key bar and the status line, those that are shown.</summary>
    procedure DrawBottomChrome(W, H: Integer);
    /// <summary>F9 toggles the top menu and an open bar takes the key before
    /// global actions. True when the key was consumed. An Alt+letter that
    /// matches nothing falls through, so Quick Search can still see it. The
    /// row-0 click reaches the menu through DispatchClickOverlays.</summary>
    function OfferTopMenuKey(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char; AProgramKeys, ADialogVisible: Boolean;
      AGlobalAct: TKeymapAction): Boolean;
    /// <summary>Temporary-panel chords and Alt+Shift+F3 before free input.
    /// True when the key was consumed.</summary>
    function OfferPanelLocalChord(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char; ACmdFocused: Boolean): Boolean;
    /// <summary>Document and terminal input before host dialogs, matching
    /// HandleClick so Enter reaches the editor. A host dialog already open
    /// wins. True when this key does not continue to the panels; AHandled is
    /// then the result, and False for a console that wants the key itself.</summary>
    function TryEmbeddedInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char; ADialogVisible: Boolean; out AHandled: Boolean): Boolean;
    /// <summary>The first active input overlay takes the key. Drive lists sit
    /// in this table ahead of Esc-to-console, so Esc closes the popup.</summary>
    function DispatchInputOverlays(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char; out AHandled: Boolean): Boolean;
    function FreeInputSnap: TPanelFreeInputSnap;
    /// <summary>A key that stops the screensaver does nothing else. True when
    /// the key was consumed.</summary>
    function ScreensaverTakesKey(var AKey: Word; var AKeyChar: Char): Boolean;
    /// <summary>Records modifiers, shows the cursor and canonicalises the key
    /// before any binding is matched.</summary>
    procedure PreparePanelKey(var AKey: Word; AShift: TShiftState; var AKeyChar: Char);
    /// <summary>Modal help takes every key. Otherwise context F1 (open menu,
    /// or a dialog with no F1 of its own) opens help. True when the key does
    /// not continue. ADialogVisible is the open host dialog once modal help
    /// has been ruled out.</summary>
    function OfferHelpKey(var AKey: Word; AShift: TShiftState; var AKeyChar: Char;
      out ADialogVisible: Boolean; out AHandled: Boolean): Boolean;
    /// <summary>The global action for this window's contexts, then program-key
    /// capture. An open top menu is not in that capture.</summary>
    procedure ResolveGlobalAction(ADialogVisible: Boolean; AKey: Word;
      AShift: TShiftState; AKeyChar: Char; out AGlobalAct: TKeymapAction;
      out AProgramKeys: Boolean);
    /// <summary>A plugin hook, then the global action, then Quick View when it
    /// has the keyboard. True when the key does not continue.</summary>
    function OfferGlobalAndQuickView(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char; AGlobalAct: TKeymapAction; ADialogVisible: Boolean): Boolean;
  protected
    procedure DrawDocumentContent(W, H: Integer);
    procedure DrawTerminalContent(W, H: Integer);
    procedure DrawPanelsContent(W, H: Integer);
    procedure DrawContent; override;
  public
    constructor Create(const ATheme: IThemeRenderer; AId: Cardinal);
    destructor Destroy; override;
    /// <summary>Re-sorts a panel sorted by a plugin column after the plugin
    /// delivered values for its folder.</summary>
    procedure ResortPluginColumns;
    /// <summary>Opens the built-in attributes dialog for the active selection;
    /// the fallback of hosts without a system Properties window.</summary>
    procedure ShowAttributesDialog;
    /// <summary>Ends the running Shift+navigation selection (Shift released).</summary>
    procedure EndShiftSelect;
    /// <summary>Opens ADecl for a caller outside the panel window. False (and
    /// nothing opens) while another dialog is up. AOnCommand runs after the
    /// dialog has closed, so it may open the next one.</summary>
    /// <summary>Shows an informational message box.</summary>
    procedure ShowInfo(const ATitle, ADetail: string);
    /// <summary>Opens a viewer tab for plugin picture AHandle (uPluginSurface).</summary>
    function OpenSurfaceTab(AHandle: Integer): Boolean;
    /// <summary>The cells a visible plugin surface covers (compositor-absolute, inclusive):
    /// False for one that is not on screen or is covered by a dialog or the menu.</summary>
    function SurfaceViewport(AHandle: Integer; out ABounds: TRectI): Boolean;
    /// <summary>The surface whose area is under the mouse, if the plugin wants the mouse.</summary>
    function VisibleSurfaces: TArray<Integer>;
    /// <summary>Closes the Quick View surface when Quick View has been switched off.</summary>
    procedure SyncSurfacePanel;
    /// <summary>The plugin API (uPluginServices): the text document on screen and
    /// the file panels. The document calls fail while no text document is the
    /// active tab.</summary>
    function PluginDocInfoJson: string;
    function PluginDocGetText(AWhat: Integer; out AText: string): Boolean;
    function PluginDocReplace(AWhat: Integer; const AText: string): Boolean;
    function PluginDocSetCursor(ARow, ACol: Integer): Boolean;
    function PluginPanelInfoJson: string;
    /// <summary>Plugin input: a key chord ("Ctrl+F5", "a") or text typed into the
    /// focused window, a keymap action run by name, and the state a macro checks
    /// before it starts.</summary>
    function PluginSendKey(const AChord: string): Boolean;
    function PluginSendText(const AText: string): Boolean;
    function PluginRunAction(const AName: string): Boolean;
    function PluginAppStateJson: string;
    function PluginPanelGoto(ASide: Integer; const AURI: string): Boolean;
    function PluginOpenDocument(const AURI: string; AEdit: Boolean): Boolean;
    /// <summary>A rename batch from a plugin: a move job of each item to its
    /// new name, journalled so that it can be undone.</summary>
    function PluginRenameBatch(const ASources, ADests: TArray<string>): Boolean;
    function PluginRenameUndo: Boolean;
    function PluginEditText(const APluginId, AText: string; const AOnDone: TProc<string>): Boolean;
    procedure PluginPanelRefresh;
    procedure PublishPanelEvents;
    procedure DrawSurfacePanel(const ABounds: TRectI; ABodyBg: TAlphaColor);
    procedure ShowSaverPixels(W, H: Integer);
    function PluginDocSetSelection(ARow1, ACol1, ARow2, ACol2: Integer): Boolean;
    function PluginDocLine(AIndex: Integer; out AText: string): Boolean;
    function PluginPanelListJson(ASide: Integer): string;
    function PluginPanelSetCursor(ASide: Integer; const AURI: string): Boolean;
    function PluginPanelSelect(ASide, AMode: Integer; const AArg: string): Boolean;
    /// <summary>Opens a dialog for a host or plugin; AHelpTopic is the help
    /// page F1 shows over it ('' = the contents page).</summary>
    function ShowHostDialog(const ADecl: TDialogDeclaration;
      const AOnCommand: TProc<string, string>; const AHelpTopic: string = '';
      const AOnChange: TFunc<string, string> = nil): Boolean;
    /// <summary>A copy/move/delete job is running or waiting on the user.</summary>
    function HasBusyJob: Boolean;
    /// <summary>Asks whether to exit, naming what the exit ends (running jobs,
    /// open terminals); AOnYes runs on a yes. False when another dialog is open
    /// and nothing was asked.</summary>
    function AskQuit(const AExtraBusy: TArray<string>; const AOnYes: TProc): Boolean;
    /// <summary>True while a queued "close when done" action quits: the exit
    /// question is skipped.</summary>
    property QuitUnasked: Boolean read FQuitUnasked;
    /// <summary>States of every job that is not idle, for the taskbar button.</summary>
    function JobStates: TArray<TPanelJobState>;
    procedure RebuildBuffer; override;
    function SetKeyModifiers(AShift: TShiftState): Boolean; override;
    /// <summary>True while a Ctrl+Left/Right drive choice waits for Ctrl to be
    /// released.</summary>
    function DrivePreviewActive: Boolean;
    /// <summary>Applies the pending drive choice without waiting for the Ctrl
    /// release (hosts that never see key releases).</summary>
    procedure ApplyDrivePreview;
    /// <summary>A command a plugin bound to a key runs even where text is typed
    /// (terminal, command line), for chords that are not text.</summary>
    function OfferPluginChordInTextFocus(AKey: Word; AShift: TShiftState;
      AKeyChar: Char; ADialogVisible: Boolean): Boolean;
    function HandleInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean; override;
    /// <summary>Free (non-modal) keymap bindings shared by most of the app -
    /// see HandleInput's first `case MatchActiveAction(...)` block. Returns
    /// True (and has already reset AKey/AKeyChar) if AAction was handled;
    /// False if the caller should keep looking.</summary>
    function HandleKeymapActionPrimary(AAction: TKeymapAction;
      var AKey: Word; var AKeyChar: Char): Boolean;
    /// <summary>Function-key/panel-operation keymap bindings - see
    /// HandleInput's second `case MatchActiveAction(...)` block. Same
    /// True/False contract as HandleKeymapActionPrimary.</summary>
    function HandleKeymapActionFunctionKeys(AAction: TKeymapAction;
      var AKey: Word; var AKeyChar: Char): Boolean;
    /// <summary>HandleInput's modal-dialog-open branch - in-place list
    /// shortcuts for the directory hotlist / color-coding dialogs, F9 color
    /// picker, Enter-activates-default-button, then falls through to
    /// FDialog.HandleInput. Caller must already know FDialog.Visible.</summary>
    function HandleModalDialogInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    function HandleStatusLineClick(ALocalCol: Integer; AShift: TShiftState): Boolean;
    function HandleFunctionBarClick(ALocalCol: Integer;
      AShift: TShiftState): Boolean;
    function HandleClick(ALocalCol, ALocalRow: Integer;
      ADoubleClick: Boolean = False; AShift: TShiftState = [];
      AAllowOpenOnDouble: Boolean = True): Boolean;
    function HandleEmbeddedMouseDown(ALocalCol, ALocalRow: Integer;
      AShift: TShiftState): Boolean;
    function HandleMouseDown(ALocalCol, ALocalRow: Integer;
      AShift: TShiftState): Boolean;
    function HandleMouseMove(ALocalCol, ALocalRow: Integer): Boolean;
    property FileScrollDragging: Boolean read FFileScrollDragging;
    /// <summary>Whether the window is maximized: picks the maximize button's glyph.</summary>
    property WindowMaximized: Boolean read FWindowMaximized write FWindowMaximized;
    /// <summary>Shown in the free part of the tab bar while the native title bar is hidden.</summary>
    property WindowTitleParts: TWindowTitleParts read FWindowTitleParts
      write FWindowTitleParts;
    /// <summary>True where dragging moves the window: the free part of the
    /// menu bar and tab bar rows while the native title bar is hidden.</summary>
    /// <summary>Ctrl+Tab / Ctrl+Shift+Tab, which the main form intercepts before
    /// FMX moves the focus.</summary>
    procedure CycleTab(AReverse: Boolean);
    function IsWindowDragZone(ALocalCol, ALocalRow: Integer): Boolean;
    /// <summary>Tracks the button under the mouse (-1, -1 when it left the
    /// window); True when the highlight changed and the screen needs a repaint.</summary>
    function UpdateChromeHover(ALocalCol, ALocalRow: Integer): Boolean;
    /// <summary>Right click on the free part of the tab or menu row while the
    /// native title bar is hidden: opens or closes the top menu like F9.
    /// False when the click is not for the menu (the system menu may follow).</summary>
    function ToggleTopMenuFromTitle: Boolean;
    /// <summary>A right click on the free part of the tab bar opens the top
    /// menu, with or without the window title bar.</summary>
    function RightClickOpensTopMenu(ALocalCol, ALocalRow: Integer): Boolean;
    /// <summary>Left mouse button released (-1, -1 when outside the window).
    /// True when a window button was pressed and the release is consumed;
    /// AActs says the mouse is still over that button, so its command is to be
    /// run (after the button has been drawn released).</summary>
    function ReleaseChromeButton(ALocalCol, ALocalRow: Integer;
      out AButton: TWindowButton; out AActs: Boolean): Boolean;
    /// <summary>With the native title bar hidden, paints the window buttons over
    /// the top border of the console frame into AGrid (the composed scene, after
    /// the console has been painted).</summary>
    procedure PaintConsoleWindowButtons(const AGrid: TTerminalGrid; AWidth: Integer);
    /// <summary>A click on those buttons; True when it hit one and acted.</summary>
    function HandleConsoleFrameClick(ALocalCol, ALocalRow: Integer): Boolean;
    /// <summary>The key a click on the function bar stands for (Esc for
    /// "Esc:Panels"), False when the click is not on a bar item. Lets the main
    /// form send it down the keyboard path while the console covers the panels.</summary>
    function FunctionBarClickKey(ALocalCol, ALocalRow: Integer; AShift: TShiftState;
      out AKey: Word; out AKeyChar: Char; out AKeyShift: TShiftState): Boolean;
    function HandleMouseUp: Boolean;
    /// <summary>Arm drag after a list click (call from form after HandleClick).</summary>
    procedure ArmFileDragFromCursor;
    /// <summary>If moved past threshold, returns local paths and clears arm.</summary>
    function TryStartFileDrag(ALocalCol, ALocalRow: Integer;
      out APaths: TArray<string>): Boolean;
    procedure CancelFileDrag;
    /// <summary>Arms a drag between the panels after a left press on a list row (hosts
    /// without an OS drag; the items may be on any file system). Call after HandleClick.</summary>
    procedure ArmPanelDrag(ALocalCol, ALocalRow: Integer);
    /// <summary>The pointer moved with the button held: once it has left the press cell the
    /// panel (or folder row) under it is highlighted. True while a drag is armed.</summary>
    function UpdatePanelDrag(ALocalCol, ALocalRow: Integer): Boolean;
    /// <summary>The button went up. A drag that was under way copies (or, with AMove,
    /// moves) the items into the folder under the pointer; True when there was one.</summary>
    function FinishPanelDrag(ALocalCol, ALocalRow: Integer; AMove: Boolean): Boolean;
    /// <summary>A left press on the border between the panels starts moving it;
    /// True when it did (call before HandleClick).</summary>
    function BeginSplitDrag(ALocalCol, ALocalRow: Integer): Boolean;
    /// <summary>The border follows the pointer while it is dragged; True then.</summary>
    function UpdateSplitDrag(ALocalCol: Integer): Boolean;
    /// <summary>The button went up; True when the border was being dragged.</summary>
    function FinishSplitDrag: Boolean;
    /// <summary>Shared first half of HitTestDropTarget/HitTestListItemLocalPath:
    /// resolves which panel a click landed in and its bounds/state, or
    /// returns False (info panels and misses excluded) for the caller to
    /// Exit on.</summary>
    function ResolvePanelHitContext(ALocalCol, ALocalRow: Integer;
      out ASide: TPanelSide; out ABounds: TRectI; out APanel: TPanelState): Boolean;
    /// <summary>Map cell > drop directory URI (panel list / folder under cursor).</summary>
    function HitTestDropTarget(ALocalCol, ALocalRow: Integer;
      out ADestURI: string; out ASide: TPanelSide; out AHighlightRow: Integer): Boolean;
    /// <summary>The F9 menu is open.</summary>
    function TopMenuOpen: Boolean;
    /// <summary>A dialog is on screen over the panels.</summary>
    function HasOpenDialog: Boolean;
    /// <summary>The left button went up (cell in this window's coordinates, -1 when
    /// outside): a press that began on a menu title and ends over an item runs it.</summary>
    function HandleMenuMouseUp(ALocalCol, ALocalRow: Integer): Boolean;
    /// <summary>Map cell > local filesystem path for a list row (file:// only).</summary>
    function HitTestListItemLocalPath(ALocalCol, ALocalRow: Integer;
      out ALocalPath: string): Boolean;
    procedure SetDropHighlight(AActive: Boolean; ASide: TPanelSide = psLeft;
      const ADestURI: string = ''; AHighlightRow: Integer = -1);
    /// <summary>Accept dropped local paths into DestURI (Copy or Move).</summary>
    /// <summary>Files dropped from another program (a host without its own
    /// drop): into the folder under the pointer, else the active folder.
    /// False when the panels cannot take a drop now.</summary>
    function AcceptExternalDrop(const APaths: TArray<string>; ALocalCol, ALocalRow: Integer;
      AMove: Boolean): Boolean;
    procedure AcceptDroppedFiles(const APaths: TArray<string>; const ADestDirURI: string;
      AMove: Boolean);
    /// <summary>After OleDragLocalFiles returns - reload if shell moved files out.</summary>
    procedure FinishOleFileDrag(AEffect: LongInt);
    /// <summary>Opens AURI in the viewer (AViewOnly) or the editor. A plugin
    /// provider registered for the file type (uDocumentProviders) is asked
    /// first: it may open the file itself or name another URI for the built-in
    /// window.</summary>
    procedure OpenDocument(const AURI: string; AViewOnly: Boolean);
    /// <summary>The built-in viewer / editor tab for AURI, without asking the
    /// document providers.</summary>
    procedure OpenBuiltInDocument(const AURI: string; AViewOnly: Boolean);
    /// <summary>New terminal tab with AProfileId's shell in ACwd; ACommand,
    /// when given, is typed into that shell.</summary>
    procedure OpenTerminal(const AProfileId, ACwd: string; const ACommand: string = '');
    /// <summary>Runs ACommand in the terminal tab that belongs to the active
    /// panels tab: an idle one with AProfileId's shell takes the command in
    /// ACwd and comes to the front; otherwise a new terminal tab opens.</summary>
    procedure RunInPanelTerminal(const AProfileId, ACwd, ACommand: string);
    /// <summary>Opens APath (file or directory) in a new tab on
    /// the active side - the single entry point single-instance IPC and the
    /// startup CLI-arg path both call. No-op for '' or a path that doesn't
    /// exist.</summary>
    procedure OpenPathAsNewTab(const APath: string);
    /// <summary>Opens what the command line (or a later start handing it over)
    /// names: folders and file locations in new tabs, --view files in the
    /// viewer, --edit files in the editor (a new name is created on save).</summary>
    procedure OpenStartupTargets(const ATargets: TStartupTargets);
    /// <summary>True while the screensaver sharks swim.</summary>
    function SaverActive: Boolean;
    /// <summary>Column of the menu bar cell that starts the screensaver; -1 while no menu bar is shown.</summary>
    function SaverCornerCol: Integer;
    function ExportSessionState: TDualPanelWindowState;
    procedure ApplySessionState(const AState: TDualPanelWindowState);
    /// <summary>Re-lists the sides that show a plugin scheme (not file://). A
    /// session restored before the plugins were loaded lists those sides with
    /// no backend and reports the path as missing.</summary>
    procedure ReloadPluginSides;
    /// <summary>Rebuilds the top menu bar's categories/captions from
    /// MENU_MAIN -- call after uStrings.SetLocale so an already-open window
    /// picks up a language switch without a restart.</summary>
    procedure ReloadMenuStructure;
    procedure RestoreWorkspaceLibrary(const AId: string);
    function WorkspaceLibraryId: string;
    property State: TDualPanelWindowState read FState;
    property OnContentChanged: TNotifyEvent read FOnContentChanged write FOnContentChanged;
    property OnOpenViewer: TOpenViewerEvent read FOnOpenViewer write FOnOpenViewer;
    property OnOpenEditor: TOpenEditorEvent read FOnOpenEditor write FOnOpenEditor;
    property OnShowProperties: TShowPropertiesEvent read FOnShowProperties write FOnShowProperties;
    property OnShellContextMenu: TShellContextMenuEvent read FOnShellContextMenu
      write FOnShellContextMenu;
    property OnLaunchConsoleFile: TLaunchConsoleFileEvent read FOnLaunchConsoleFile
      write FOnLaunchConsoleFile;
    property OnQuitRequest: TQuitRequestEvent read FOnQuitRequest write FOnQuitRequest;
    property OnOpenUpdates: TQuitRequestEvent read FOnOpenUpdates write FOnOpenUpdates;
    property OnRunCommand: TRunCommandEvent read FOnRunCommand write FOnRunCommand;
    /// <summary>Asks the host to go back to the panels once the command it
    /// was just given has finished.</summary>
    property OnReturnWhenDone: TNotifyEvent read FOnReturnWhenDone write FOnReturnWhenDone;
    property OnRunInBackground: TNotifyEvent read FOnRunInBackground write FOnRunInBackground;
    property OnShellCwdSync: TShellCwdSyncEvent read FOnShellCwdSync write FOnShellCwdSync;
    property OnShellReleaseDirs: TShellReleaseDirsEvent read FOnShellReleaseDirs
      write FOnShellReleaseDirs;
    /// <summary>Commands > Save console output: the form writes the console's scrollback.</summary>
    property OnSaveConsoleOutput: TSaveConsoleOutputEvent
      read FOnSaveConsoleOutput write FOnSaveConsoleOutput;
    /// <summary>Commands > Clear console buffer.</summary>
    property OnClearConsoleBuffer: TNotifyEvent
      read FOnClearConsoleBuffer write FOnClearConsoleBuffer;
    /// <summary>Options > Export / Import settings: the form saves its session
    /// first (export) and keeps it from overwriting an import at exit.</summary>
    /// <summary>True while the administrator helper runs; the title shows it.</summary>
    property HelperActive: Boolean read FHelperActive;
    property OnHelperActiveChanged: TNotifyEvent
      read FOnHelperActiveChanged write FOnHelperActiveChanged;
    /// <summary>Options > Save settings: the host writes the session file.</summary>
    property OnSaveSettings: TSaveSettingsEvent
      read FOnSaveSettings write FOnSaveSettings;
    property OnExportSettings: TSettingsFileEvent
      read FOnExportSettings write FOnExportSettings;
    property OnImportSettings: TSettingsFileEvent
      read FOnImportSettings write FOnImportSettings;
    /// <summary>Options > Settings location: the form saves its session
    /// first, then the settings move to the other place.</summary>
    property OnSwitchConfigMode: TSwitchConfigModeEvent
      read FOnSwitchConfigMode write FOnSwitchConfigMode;
    property OnToggleFullscreen: TNotifyEvent read FOnToggleFullscreen write FOnToggleFullscreen;
    property OnToggleConsole: TQuitRequestEvent read FOnToggleConsole write FOnToggleConsole;
    property OnOpenTerminal: TOpenTerminalEvent read FOnOpenTerminal write FOnOpenTerminal;
    /// <summary>True while the Ctrl+O console hands the keys to its program
    /// (see TBaseConsoleWindow.KeysToProgram).</summary>
    property OnQueryConsoleKeyCapture: TFunc<Boolean>
      read FOnQueryConsoleKeyCapture write FOnQueryConsoleKeyCapture;
    /// <summary>The active terminal tab or the console hands the keys the
    /// host also binds (F1, F9, Alt+letter, ...) to its program; the keys that
    /// leave the console (IsKeyboardCaptureExitAction) are not among them.</summary>
    function ProgramCapturesKeys: Boolean;
    property OnSetConsoleProfile: TSetConsoleProfileEvent
      read FOnSetConsoleProfile write FOnSetConsoleProfile;
    property OnGetConsoleProfile: TGetConsoleProfileEvent
      read FOnGetConsoleProfile write FOnGetConsoleProfile;
    property OnGetConsoleStartOnLaunch: TGetConsoleStartOnLaunchEvent
      read FOnGetConsoleStartOnLaunch write FOnGetConsoleStartOnLaunch;
    property OnSetConsoleStartOnLaunch: TSetConsoleStartOnLaunchEvent
      read FOnSetConsoleStartOnLaunch write FOnSetConsoleStartOnLaunch;
    property OnGetConsoleCwdToPanels: TGetConsoleStartOnLaunchEvent
      read FOnGetConsoleCwdToPanels write FOnGetConsoleCwdToPanels;
    property OnSetConsoleCwdToPanels: TSetConsoleStartOnLaunchEvent
      read FOnSetConsoleCwdToPanels write FOnSetConsoleCwdToPanels;
    property OnThemeSelect: TThemeSelectEvent read FOnThemeSelect write FOnThemeSelect;
    property OnThemePreview: TThemePreviewEvent read FOnThemePreview write FOnThemePreview;
    property OnGetActiveThemeId: TGetThemeIdEvent read FOnGetActiveThemeId write FOnGetActiveThemeId;
    property OnApplyDisplaySettings: TDisplaySettingsEvent read FOnApplyDisplaySettings write FOnApplyDisplaySettings;
    property OnPreviewFont: TSettingsPreviewFont write SetPreviewFont;
    property OnGetDisplaySettings: TGetDisplaySettingsEvent read FOnGetDisplaySettings write FOnGetDisplaySettings;
    function GetCmdFocused: Boolean;
    function GetKeyHintsEnabled: Boolean;
    procedure SetKeyHintsEnabled(AValue: Boolean);
    function GetKeyHintsSeen: Integer;
    procedure SetKeyHintsSeen(AValue: Integer);
    procedure ShowToastHint(const AText: string);
    function GetFeatureTipRuns: Integer;
    function GetFeatureTipUsed: Integer;
    function GetFeatureTipShown: Integer;
    property CmdFocused: Boolean read GetCmdFocused write SetCmdFocused;
    property ConsoleMode: Boolean read FConsoleMode write SetConsoleMode;
    /// <summary>When True (default), a Ctrl+Shift+N terminal tab's shell
    /// exiting closes the tab. Applied to each tab at OpenTerminal time.</summary>
    property TerminalCloseOnExit: Boolean read FTerminalCloseOnExit write FTerminalCloseOnExit;
    /// <summary>Enter on a console program in a panel runs it in a terminal
    /// tab instead of the background console.</summary>
    property ProgramsInTerminal: Boolean read FProgramsInTerminal write FProgramsInTerminal;
    /// <summary>Key hints on or off (Options > User interface).</summary>
    property KeyHintsEnabled: Boolean read GetKeyHintsEnabled write SetKeyHintsEnabled;
    /// <summary>The hints shown so far (bit set), kept in the session file.</summary>
    property KeyHintsSeen: Integer read GetKeyHintsSeen write SetKeyHintsSeen;
    /// <summary>Makes every key hint and feature tip due again.</summary>
    procedure ResetKeyHints;
    /// <summary>The feature tip state kept in the session file: runs counted,
    /// bit set of the features used, bit set of the tips shown.</summary>
    property FeatureTipRuns: Integer read GetFeatureTipRuns;
    property FeatureTipUsed: Integer read GetFeatureTipUsed;
    property FeatureTipShown: Integer read GetFeatureTipShown;
    /// <summary>Help > What MTN2 can do: the help window at the features page.</summary>
    procedure OpenFeatures;
    /// <summary>Loads the state saved by the last run and counts this run; call
    /// once after the session is read.</summary>
    procedure StartFeatureTips(ARuns, AUsed, AShown: Integer);
    /// <summary>When True, the active panel navigating automatically pushes
    /// its directory into the background console (Ctrl+O). Off by default:
    /// the console and the active panel then keep independent directories,
    /// synced only on demand via Ctrl+Shift+O (SyncConsoleDirNow).</summary>
    property AutoSyncConsoleCwd: Boolean read FAutoSyncConsoleCwd write FAutoSyncConsoleCwd;
    /// <summary>Select all / Deselect all and select by extension also take folders.</summary>
    property SelectFolders: Boolean read GetSelectFolders write SetSelectFolders;
    /// <summary>Shift+F1 packs into the active panel's folder, not the other one's.</summary>
    property PackInSamePanel: Boolean read FPackInSamePanel write FPackInSamePanel;
    property BackspaceDriveMenu: Boolean read FBackspaceDriveMenu write FBackspaceDriveMenu;
    property DriveToOtherFolder: Boolean read FDriveToOtherFolder write FDriveToOtherFolder;
    property SpaceSelects: Boolean read FSpaceSelects write FSpaceSelects;
    /// <summary>h/j/k/l, g/G, / and : move around the panel while the command line is empty.</summary>
    property VimKeys: Boolean read FVimKeys write FVimKeys;
    /// <summary>See TDisplaySettings.ShellOpenRegistered.</summary>
    property ShellOpenRegistered: Boolean read FShellOpenRegistered write FShellOpenRegistered;
    /// <summary>Typing on a file panel goes into the command line but leaves
    /// the focus on the panel; the line takes it only on Ctrl+Down or a click.</summary>
    property KeepPanelFocus: Boolean read FKeepPanelFocus write FKeepPanelFocus;
    property DescriptionFiles: string read FDescriptionFiles write FDescriptionFiles;
    property FolderMasks: string read FFolderMasks write FFolderMasks;
    property EmptyClickToLast: Boolean read FEmptyClickToLast write FEmptyClickToLast;
    property WheelScrollsList: Boolean read FWheelScrollsList write FWheelScrollsList;
    /// <summary>See TDisplaySettings.CtrlEnterKeepFocus.</summary>
    property CtrlEnterKeepFocus: Boolean read FCtrlEnterKeepFocus write FCtrlEnterKeepFocus;
    property StickyQuickSearch: Boolean read GetStickyQuickSearch write SetStickyQuickSearch;
    property QuickSearchKeepEmpty: Boolean read GetQuickSearchKeepEmpty write SetQuickSearchKeepEmpty;
    /// <summary>Quick search hides the files that do not match, besides moving
    /// the cursor.</summary>
    property QuickSearchFilter: Boolean read GetQuickSearchFilter write SetQuickSearchFilter;
    /// <summary>The quick-search filter stays in the folder entered with Enter
    /// or a click; only Esc ends it.</summary>
    property QuickSearchKeepFilter: Boolean read GetQuickSearchKeepFilter write SetQuickSearchKeepFilter;
    property QuickSearchFuzzy: Boolean read GetQuickSearchFuzzy write SetQuickSearchFuzzy;
    /// <summary>Active panel's local filesystem path ('' for archive/find/non-panel
    /// workspaces). Used by the host to seed the background console's cwd.</summary>
    function ActiveLocalPath: string;
    /// <summary>Console-side Ctrl+Shift+O (reverse of SyncConsoleDirNow):
    /// navigate the active panel to a plain local filesystem path.</summary>
    procedure SetActivePanelDir(const APath: string);
    /// <summary>Shared command history (Alt+F8), newest first -- same store
    /// as the cmdline's own history. Used by the background console (via the
    /// host) and by terminal tabs (wired directly at OpenTerminal time).</summary>
    function GetCommandHistoryItems: TArray<string>;
    /// <summary>Forgets ACommand in the shared command history.</summary>
    procedure RemoveCommandHistoryItem(const ACommand: string);
    /// <summary>Empties the shared command history.</summary>
    procedure ClearCommandHistory;
    /// <summary>Records a command run directly at a console/terminal shell
    /// prompt into the shared history.</summary>
    procedure RecordConsoleCommand(const ACommand: string);
    function DialogVisible: Boolean;
    property Dialog: TDialogHost read FDialog;
    function ActiveDocument: TEditorWindow;
    function ActiveTerminal: TTerminalWorkspaceWindow;
    /// <summary>Sends a mouse event at a screen cell to the program that asked
    /// for mouse reports: in the active console window AActive, or in the
    /// terminal tab shown here when AActive is this window. Nothing laid over
    /// the text (menu, dialog, help, diff, screen saver, tab drag) may take
    /// the mouse. False: the window handles the event.</summary>
    function ProgramMouse(AActive: TTerminalWindow; ACol, ARow: Integer;
      AAction: TTermMouseAction; AButton: TMouseButton; AShift: TShiftState): Boolean;
    procedure FocusCommandLine;
    procedure ClearCommandLine;
    /// <summary>Called by the blink timer to toggle cursor visibility and redraw.</summary>
    procedure SetCursorVisible(AVisible: Boolean);
    property CursorVisible: Boolean read FCursorVisible;
    /// <summary>Dismiss overlays/jobs so Windows shutdown is not blocked.</summary>
    procedure PrepareForSystemShutdown;
    /// <summary>False while Console is shown over the panels, or the active
    /// Dual Panel Tab is a Viewer/Editor/Terminal (wkDocument/wkTerminal) -
    /// the overlay's stored bounds are only meaningful for the wkPanels
    /// list layout that requested them, and it's a plain Canvas pass drawn
    /// unconditionally from FormPaint, so Host must gate it here rather
    /// than the overlay renderer guessing what's currently on screen.</summary>
    function QuickViewVisible: Boolean;
    /// <summary>Route the wheel to the document or overlay before the host
    /// translates unhandled wheel events into arrow keys.</summary>
    function HandleMouseWheelAt(ALocalCol, ALocalRow, AWheelDelta: Integer): Boolean;
    /// <summary>True while the active Dual Panel document tab is a Markdown
    /// Viewer with an image Overlay in the viewport. Host FormPaint uses
    /// this because FMdi.Active is DualPanel, not the nested TEditorWindow.</summary>
    function MarkdownImageOverlayVisible: Boolean;
    /// <summary>True while a pixel picture of the screensaver is published as
    /// the overlay bitmap; the host paints that bitmap in its Canvas pass.</summary>
    function SaverPixelsVisible: Boolean;
    /// <summary>The cells the notice covers, in the grid of the whole window;
    /// empty (Width 0) when none is on screen. A picture painted over the grid
    /// leaves them free.</summary>
    function ToastArea: TRectI;
    /// <summary>True while a plugin picture covers the whole window; ABackground is the color
    /// to paint around it.</summary>
    function SurfaceFullscreenBackground(out ABackground: TAlphaColor): Boolean;
    /// <summary>Body color of an idle panel in the current theme.</summary>
    function ThemeBodyBg: TAlphaColor;
  end;

implementation

uses
  uCommandPalette, uFindRouter, uPluginLoader, uDialogResources,
  uPlatformInfo, uPlatformProcess, uPlatformFolders, uPlatformPaths, uImageInfo, uFileClip, uWinFileDragDrop, uStrings, uFileHistory, uChromeRows,
  uExternalTools, uEnvProfiles, uDialogHistory, uCloudFiles, uKeyChord, uConsoleSettings, uZipVfs,
  uCharWidth, uConfigMode, uPluginChrome, uColorPickerControl, uRenameJournal, uConfigLocation,
  uDialogLiveUpdate, uDualPanelPluginJson, uPlatformFileOps, uVfsUtils, uPluginContext;

const
  cLiveFilterHistory = 'livefilter';

type
  TCompareWindowHost = class(TInterfacedObject, IDualPanelCompareHost)
  private
    FWindow: TDualPanelWindow;
  public
    constructor Create(AWindow: TDualPanelWindow);
    function CanStartOperation: Boolean;
    function ActiveWorkspace: TDualPanelWorkspaceTab;
    procedure SaveActiveWorkspace(const AWs: TDualPanelWorkspaceTab);
    function CompareDialogVisible: Boolean;
    procedure OpenCompareDialog(AKind: THostDialogKind; const ADecl: TDialogDeclaration);
    procedure CloseCompareDialog;
    procedure ClearCompareDialog;
    function CompareCheckbox(const AId: string): Boolean;
    function CompareListIndex(const AId: string): Integer;
    procedure SetCmdFocused(AValue: Boolean);
    procedure NotifyChanged;
    procedure Invalidate;
    function PanelViewKind(ASide: TPanelSide): TPanelViewKind;
    function RowsForSide(ASide: TPanelSide): TPanelRows;
    procedure ShowInfo(const ATitle, ADetail: string);
    procedure OpenStub(AKind: TStubKind; const ATitle, ADetail: string);
    procedure CloseStub;
    procedure CloseTransientUiBeforeDialog;
    function CompareLife: ILifeFlag;
    function CompareVfs: IVirtualFileSystem;
    function CompareDiffView: TDiffViewer;
    procedure CompareToast(const AText: string; AKind: TToastKind);
    function CompareJobState: TPanelJobState;
    procedure CompareReplayAsk;
  end;

  TPluginManagerHost = class(TInterfacedObject, IDualPanelPluginManagerHost)
  private
    FWindow: TDualPanelWindow;
  public
    constructor Create(AWindow: TDualPanelWindow);
    procedure OpenKindDialog(AKind: THostDialogKind; const ADecl: TDialogDeclaration);
    procedure CloseDialog;
    procedure NotifyChanged;
    function ListIndex(const AId: string): Integer;
    function ListScrollTop: Integer;
    procedure SetListScrollTop(ATop: Integer);
    function Checkbox(const AId: string): Boolean;
    function ShowHostDialog(const ADecl: TDialogDeclaration;
      const AOnCommand: TProc<string, string>; const AHelpTopic: string;
      const AOnChange: TFunc<string, string>): Boolean;
    procedure RequestOpenViewer(const AUri: string);
    function DialogVisible: Boolean;
    function PluginListReturnRow: Integer;
    procedure SetPluginListReturnRow(AValue: Integer);
    function PluginInfoRow: Integer;
    procedure SetPluginInfoRow(AValue: Integer);
    function PluginInfoHelp: string;
    procedure SetPluginInfoHelp(const AValue: string);
    function PluginPermsRow: Integer;
    procedure SetPluginPermsRow(AValue: Integer);
    function PluginPermsCount: Integer;
    procedure SetPluginPermsCount(AValue: Integer);
    function PluginPermsHasOverride: Boolean;
    procedure SetPluginPermsHasOverride(AValue: Boolean);
  end;

  TCommandWindowHost = class(TInterfacedObject, IDualPanelCommandHost)
  private
    FWindow: TDualPanelWindow;
  public
    constructor Create(AWindow: TDualPanelWindow);
    function ActiveWorkspace: TDualPanelWorkspaceTab;
    function ActivePanel(var AWs: TDualPanelWorkspaceTab): TPanelState;
    function GetActiveRow(out AWs: TDualPanelWorkspaceTab; out APanel: TPanelState;
      out ATab: TTab; out ARows: TPanelRows; out ARow: TPanelRow;
      out AIdx: Integer): Boolean;
    function AutoSync: Boolean;
    function ShellCwdAssigned: Boolean;
    procedure ShellCwdSync(const APath: string);
    function ShellReleaseAssigned: Boolean;
    function ShellRelease(const APaths: TArray<string>): Boolean;
    function LaunchAssigned: Boolean;
    function LaunchFile(const APath: string; AWhere: TLaunchPlacement): Boolean;
    function RunCommandAssigned: Boolean;
    procedure RunCommand(const ACommand, AWorkingDir: string);
    procedure ReturnWhenDone;
    procedure RunInBackground;
    function CmdReady: Boolean;
    function CmdText: string;
    procedure CmdRemember(const AText: string);
    procedure CmdClear;
    function Life: ILifeFlag;
    procedure ShowInfo(const AText, AArg: string);
    procedure ShowWarning(const AText, AArg: string);
    function ConsoleProfile: string;
    function ReturnsToPanels: Boolean;
    procedure OpenTerminal(const AProfileId, ACwd, ACommand: string);
    procedure SetCmdFocused(AValue: Boolean);
    procedure NotifyChanged;
    procedure OpenStub(AKind: TStubKind; const ATitle, ADetail: string);
  end;

  TQuickSearchHost = class(TInterfacedObject, IDualPanelQuickSearchHost)
  private
    FWindow: TDualPanelWindow;
  public
    constructor Create(AWindow: TDualPanelWindow);
    function ActiveWorkspace: TDualPanelWorkspaceTab;
    function ActivePanel(var AWs: TDualPanelWorkspaceTab): TPanelState;
    procedure SetActivePanel(var AWs: TDualPanelWorkspaceTab; const APanel: TPanelState);
    function RowCountForSide(ASide: TPanelSide): Integer;
    function TryRowAtSide(ASide: TPanelSide; AIndex: Integer; out ARow: TPanelRow): Boolean;
    procedure SetNeedle(ASide: TPanelSide; const ANeedle: string; AFuzzy: Boolean);
    procedure SaveActiveWorkspace(const AWs: TDualPanelWorkspaceTab);
    function ListViewHeight: Integer;
    function ListColCount(ASide: TPanelSide): Integer;
    procedure ClampCursor(ASide: TPanelSide);
    procedure NotifyChanged;
  end;

class function TInputOverlayEntry.Make(AIsActive: TFunc<Boolean>;
  AHandle: THandleInputMethod): TInputOverlayEntry;
begin
  Result.IsActive := AIsActive;
  Result.Handle := AHandle;
end;

function TDualPanelWindow.GetKeyHintsEnabled: Boolean;
begin
  Result := Assigned(FKeyHints) and FKeyHints.Enabled;
end;

procedure TDualPanelWindow.SetKeyHintsEnabled(AValue: Boolean);
begin
  if Assigned(FKeyHints) then
    FKeyHints.Enabled := AValue;
  if Assigned(FFeatureTips) then
    FFeatureTips.Enabled := AValue;
end;

function TDualPanelWindow.GetKeyHintsSeen: Integer;
begin
  if Assigned(FKeyHints) then
    Result := FKeyHints.Seen
  else
    Result := 0;
end;

procedure TDualPanelWindow.SetKeyHintsSeen(AValue: Integer);
begin
  if Assigned(FKeyHints) then
    FKeyHints.Seen := AValue;
end;

function TDualPanelWindow.GetFeatureTipRuns: Integer;
begin
  if Assigned(FFeatureTips) then
    Result := FFeatureTips.State.Launches
  else
    Result := 0;
end;

function TDualPanelWindow.GetFeatureTipUsed: Integer;
begin
  if Assigned(FFeatureTips) then
    Result := FFeatureTips.State.Used
  else
    Result := 0;
end;

function TDualPanelWindow.GetFeatureTipShown: Integer;
begin
  if Assigned(FFeatureTips) then
    Result := FFeatureTips.State.Shown
  else
    Result := 0;
end;

procedure TDualPanelWindow.StartFeatureTips(ARuns, AUsed, AShown: Integer);
var
  State: TFeatureTipState;
begin
  if not Assigned(FFeatureTips) then
    Exit;
  State.Launches := ARuns;
  State.Used := AUsed;
  State.Shown := AShown;
  FFeatureTips.State := State;
  FFeatureTips.BeginSession;
end;

procedure TDualPanelWindow.ResetKeyHints;
begin
  if Assigned(FKeyHints) then
    FKeyHints.Seen := 0;
  if Assigned(FFeatureTips) then
    FFeatureTips.ResetShown;
  // The state the program is in now shows its hint again.
  FHintActive := [];
  NotifyChanged;
end;

function TDualPanelWindow.GetCmdFocused: Boolean;
begin
  Result := Assigned(FCmdLineMgr) and FCmdLineMgr.Focused;
end;

const
  { Fallback FAR VGA palette when Theme is nil. With Theme assigned, chrome
    goes through IThemeRenderer - do not add new c* uses on Theme paths. }
  cCursorFg = TAlphaColor($FF000000);
  cCursorBg = TAlphaColor($FF00AAAA);
  cDirFg    = TAlphaColor($FFFFFFFF);
  cFileFg   = TAlphaColor($FFAAAAAA);
  cInactiveCursorBg = TAlphaColor($FF1A3A6A);
  cFrameActive = TAlphaColor($FF55FFFF);
  cFrameIdle   = TAlphaColor($FFAAAAAA);
  cPanelBg     = TAlphaColor($FF0000AA);
  cDesktopBg   = TAlphaColor($FF000000);
  cMenuFg      = TAlphaColor($FF000000);
  cMenuBg      = TAlphaColor($FF00AAAA);
  cMenuHot     = TAlphaColor($FFFFFF55);
  cJobErrorFg  = TAlphaColor($FFFFFFFF);
  cJobErrorBg  = TAlphaColor($FFCC0000);
  cJobAskFg    = TAlphaColor($FF000000);
  cJobAskBg    = TAlphaColor($FFFFFF55);
  cScrollFg    = TAlphaColor($FFAAAAAA);
  cScrollThumb = TAlphaColor($FF00AAAA);
  cCmdFg       = TAlphaColor($FFAAAAAA);
  cCmdBg       = TAlphaColor($FF000000);
  cRuleFg      = TAlphaColor($FF00AAAA);
  cSelectedFg  = TAlphaColor($FFFFFF55); // FAR marked: yellow on blue
  cSelectedBg  = TAlphaColor($FF0000AA);
  cHeaderFg    = TAlphaColor($FF55FFFF);

constructor TDualPanelWindow.Create(const ATheme: IThemeRenderer; AId: Cardinal);
var
  Life: ILifeFlag;
  Host: TEmbeddedWorkspaceHost;
begin
  inherited Create(ATheme, AId);
  FEmptyClickToLast := True;
  FWheelScrollsList := False;
  FDescriptionFiles := cDescriptionFiles;
  FFolderMasks := cFolderMasks;
  FEnterViewPos := TDictionary<string, Integer>.Create;
  FPendingViewPos := -1;
  FLife := NewLifeFlag;
  // The flag, not the window field: a folder-description refresh can land
  // after the window is freed, and reading the field then is a dead object.
  Life := FLife;
  FDescriptions := TFolderDescriptionCache.Create(
    function: Boolean
    begin
      Result := Life.Alive;
    end,
    procedure
    begin
      if Life.Alive then
        Invalidate;
    end);
  FAlive := True;
  FArchivesUnlocked := TDictionary<string, Boolean>.Create;
  ShellIconsSetOnReady(
    procedure
    begin
      if Life.Alive then
        NotifyChanged;
    end);
  FHostWindowId := BindHostInvalidate(
    procedure
    begin
      if Life.Alive then
        Invalidate;
    end);
  // NotifyChanged, not Invalidate: the hide comes from a timer, outside any
  // input/paint pass, so the host must be told to repaint.
  FToast := TToast.Create(
    procedure
    begin
      if Life.Alive then
        NotifyChanged;
    end);
  FKeyHints := TKeyHintTracker.Create(True);
  FFeatureTips := TFeatureTipTracker.Create(True);
  SetKeymapActionObserver(
    procedure(AAction: TKeymapAction)
    begin
      if Life.Alive and Assigned(FFeatureTips) then
        FFeatureTips.NoteAction(AAction);
    end);
  FSaver := TScreenSaver.Create(
    procedure
    begin
      if Life.Alive then
        NotifyChanged;
    end);
  // Notices from anywhere (editor, command line, terminal, dialogs). Not
  // over the Ctrl+O console: the toast is not painted there and would pop
  // up stale on return to the panels.
  SetNoticeHandler(
    procedure(const ARequest: TNoticeRequest)
    begin
      if Life.Alive and not FConsoleMode and Assigned(FToast) then
        FToast.ShowRequest(ARequest);
    end,
    procedure(const ATag: string)
    begin
      if Life.Alive and Assigned(FToast) then
        FToast.HideTag(ATag);
    end);
  FVfs := CreateDefaultVfs;
  FElevatedVfs := TElevatedFileVfs.Create(FVfs);
  FElevatedIntf := FElevatedVfs;
  FElevatedVfs.OnActiveChanged := HelperActiveChanged;
  FElevatedVfs.OnAuthenticate := AskElevationPassword;
  FLeftModel := TFilePanelModel.Create(FVfs, cPanelWindowIdLeft);
  FRightModel := TFilePanelModel.Create(FVfs, cPanelWindowIdRight);
  FLeftModel.SetOnInvalidate(ModelInvalidated);
  FRightModel.SetOnInvalidate(ModelInvalidated);
  FNavigateSub := MessageBus.Subscribe(cTopicPanelNavigate, HandlePluginNavigate);
  FVisibilitySub := MessageBus.Subscribe(cTopicRowVisibility, HandleRowVisibility);
  FReloadSub := MessageBus.Subscribe(cTopicPanelReload, HandlePluginReload);
  FLeftWatch := TDirectoryWatcher.Create;
  FRightWatch := TDirectoryWatcher.Create;
  FLeftWatch.OnChanged := HostLeftDirWatch;
  FRightWatch.OnChanged := HostRightDirWatch;
  FWatchPending[psLeft] := False;
  FWatchPending[psRight] := False;
  Host := Default(TEmbeddedWorkspaceHost);
  Host.SelectWorkspace := SelectWorkspace;
  Host.RemoveWorkspace := RemoveWorkspaceTabAt;
  Host.NotifyChanged := NotifyChanged;
  Host.SyncWindowTitle := SyncWindowTitle;
  Host.SyncDirWatches := SyncDirWatches;
  Host.SetCmdFocused := SetCmdFocused;
  Host.Alive := EmbeddedAlive;
  Host.ActiveWorkspace := ActiveWorkspace;
  Host.OnCommandExecuted := RecordConsoleCommand;
  Host.OnGetCmdHistory := GetCommandHistoryItems;
  Host.OnRemoveCmdHistory := RemoveCommandHistoryItem;
  Host.OnClearCmdHistory := ClearCommandHistory;
  FWork := TEmbeddedWorkspaces.Create(FState, FNextTabId, Host);
  FDialog := TDialogHost.Create(ATheme);
  FDialog.OnChanged := DialogChanged;
  FDialog.OnMaskGroupsAvailable :=
    function: Boolean
    begin
      Result := FDialogKind <> hdkMaskGroups;
    end;
  FDialog.OnDestinations := TabDestinations;
  FDialog.OnEditMaskGroups :=
    procedure
    begin
      FDialog.PushDialog(Ord(FDialogKind));
      FSettings.OpenMaskGroupsOver;
    end;
  FDialog.OnHelp := OpenHelp;
  FDialog.OnHelpAvailable :=
    function: Boolean
    var
      Screen: THelpScreen;
    begin
      Screen := CurrentHelpScreen;
      Result := (Screen.DialogKind <> hdkNone) and
        ((Screen.DialogTopic <> '') or (HelpTopicForDialog(Screen.DialogKind) <> ''));
    end;
  FDialogKind := hdkNone;
  FPluginListReturnRow := -1;
  FPluginInfoRow := -1;
  BindDialogControllers;
  FLastClickCol := -1;
  FLastClickRow := -1;
  FLastClickTick := 0;
  FDragArmed := False;
  FDragStartCol := -1;
  FDragStartRow := -1;
  SetLength(FDragUris, 0);
  FTabDragKind := 0;
  FTabDragFrom := -1;
  FTabDragHover := -1;
  FTabDragArmed := False;
  FTabDragActive := False;
  FTabDragStartCol := -1;
  FTabDragStartRow := -1;
  FDropHighlightActive := False;
  FDropHighlightRow := -1;
  FNextTabId := 1;
  FDrivePreviewActive := False;
  FDrivePreviewSide := psLeft;
  FDrivePreviewLetter := #0;
  BindRuntimeControllers;
  SeedDefaultWorkspaces;
  SyncWindowTitle;
  ReloadActiveRows;
  BindKeymapHost;
  BindClickHost;
  BindDrawHost;
  BindPanelHost;
  BindDragHost;
  BindEmbeddedHost;
  BindCmdLineDrawHost;
  BindStatusHost;
  BindFreeInputHost;
  BindModalInputHost;
  BindFilesDrawHost;
end;

function TDualPanelWindow.ExportSessionState: TDualPanelWindowState;
begin
  Result := TDualPanelTabManager.ExportPanelsSession(FState);
end;

procedure TDualPanelWindow.ApplySessionState(const AState: TDualPanelWindowState);
var
  W: Integer;
  Panel: TPanelState;
  Filtered: TDualPanelWindowState;
begin
  if Length(AState.WorkspaceTabs) = 0 then
    Exit;
  ClearAllDocuments;
  ClearAllTerminals;
  Filtered := TDualPanelTabManager.FilterImportedSession(AState);
  if Length(Filtered.WorkspaceTabs) = 0 then
    Exit;
  TDualPanelTabManager.ReplaceUnavailableFolders(Filtered,
    function(Scheme: string): Boolean
    begin
      Result := PluginLoader.IsSchemeDisabled(Scheme);
    end);

  CloseSearchUi;
  CloseJobUi;
  CloseDrivePopup;
  CloseUserMenu;
  CloseSortMenu;
  CloseColumnModeMenu;
  CloseStub;
  if Assigned(FLeftModel) then
    FLeftModel.Close;
  if Assigned(FRightModel) then
    FRightModel.Close;
  FState := Filtered;
  if (FState.ActiveWorkspaceIndex < 0) or
     (FState.ActiveWorkspaceIndex > High(FState.WorkspaceTabs)) then
    FState.ActiveWorkspaceIndex := 0;
  for W := 0 to High(FState.WorkspaceTabs) do
  begin
    TDualPanelTabManager.RestoreBothVisibleIfHidden(FState.WorkspaceTabs[W]);
    Panel := FState.WorkspaceTabs[W].State.LeftPanel;
    SeedPanelDriveDirs(Panel);
    FState.WorkspaceTabs[W].State.LeftPanel := Panel;
    Panel := FState.WorkspaceTabs[W].State.RightPanel;
    SeedPanelDriveDirs(Panel);
    FState.WorkspaceTabs[W].State.RightPanel := Panel;
  end;
  FNextTabId := TDualPanelTabManager.NextIdAfterSession(FState);
  SetCmdFocused(False);
  ClearPendingSelect;
  SyncWindowTitle;
  ReloadActiveRows;
  NotifyChanged;
end;

destructor TDualPanelWindow.Destroy;
var
  Dir: string;
begin
  FAlive := False;
  FLife.Alive := False;
  SetPluginContextProvider(nil);
  if Assigned(FOpenTempDirs) then
  begin
    for Dir in FOpenTempDirs do
      try
        if TDirectory.Exists(Dir) then
          TDirectory.Delete(Dir, True);
      except
        // a copy still open in another program stays; the age purge gets it
      end;
    FreeAndNil(FOpenTempDirs);
  end;
  FreeAndNil(FInfoText);
  FreeAndNil(FDescriptions);
  FreeAndNil(FArchivesUnlocked);
  ShellIconsSetOnReady(nil);
  if Assigned(FNavigateSub) then
  begin
    FNavigateSub.Unsubscribe;
    FNavigateSub := nil;
  end;
  if Assigned(FVisibilitySub) then
  begin
    FVisibilitySub.Unsubscribe;
    FVisibilitySub := nil;
  end;
  if Assigned(FReloadSub) then
  begin
    FReloadSub.Unsubscribe;
    FReloadSub := nil;
  end;
  UnbindHostInvalidate(FHostWindowId);
  FHostWindowId := 0;
  CancelFolderSize;
  ClearAllDocuments;
  ClearAllTerminals;
  FreeAndNil(FWork);
  if Assigned(FLeftWatch) then
  begin
    FLeftWatch.OnChanged := nil;
    FLeftWatch.Close;
    FreeAndNil(FLeftWatch);
  end;
  if Assigned(FRightWatch) then
  begin
    FRightWatch.OnChanged := nil;
    FRightWatch.Close;
    FreeAndNil(FRightWatch);
  end;
  CloseSearchUi;
  CloseJobUi;
  CloseDrivePopup;
  FreeAndNil(FFolderSizeMgr);
  FreeAndNil(FSelHelper);
  FreeAndNil(FCmdLineMgr);
  FreeAndNil(FDrivePopupCtrl);
  FreeAndNil(FFolderTreeCtrl);
  FreeAndNil(FHistoryPopupCtrl);
  FreeAndNil(FDirSync);
  if Assigned(FDiffView) then
  begin
    FDiffView.OnChanged := nil;
    FDiffView.OnClosed := nil;
    FreeAndNil(FDiffView);
  end;
  FreeAndNil(FSearchDlg);
  FreeAndNil(FJobDialogs);
  FreeAndNil(FJobs);
  FreeAndNil(FSearchUi);
  FreeAndNil(FFileOps);
  FreeAndNil(FCommands);
  FreeAndNil(FSearch);
  FreeAndNil(FSettings);
  FreeAndNil(FThemeDlg);
  FreeAndNil(FCmdHistory);
  FreeAndNil(FFileHistory);
  FreeAndNil(FPalette);
  FreeAndNil(FFolderHistory);
  FreeAndNil(FFolderHotlist);
  FreeAndNil(FWorkspaceLibrary);
  FreeAndNil(FSshConnections);
  FreeAndNil(FUserAssociations);
  FreeAndNil(FColorCoding);
  FreeAndNil(FKeymapDlg);
  FreeAndNil(FMenus);
  // After FMenus: the popup only points into this tree.
  FreeAndNil(FUserMenuHost);
  FreeAndNil(FTopMenu);
  if Assigned(FLeftModel) then
  begin
    FLeftModel.SetOnInvalidate(nil);
    FLeftModel.Close;
  end;
  if Assigned(FRightModel) then
  begin
    FRightModel.SetOnInvalidate(nil);
    FRightModel.Close;
  end;
  if Assigned(FDialog) then
  begin
    FDialog.OnChanged := nil;
    FDialog.Close;
    FreeAndNil(FDialog);
  end;
  FHostDialogCommand := nil;
  FHostDialogChange := nil;
  FreeAndNil(FPluginMgr);
  if Assigned(FHelp) then
  begin
    FHelp.OnChanged := nil;
    FreeAndNil(FHelp);
  end;
  SetNoticeHandler(nil);
  FreeAndNil(FToast);
  SetKeymapActionObserver(nil);
  FreeAndNil(FKeyHints);
  FreeAndNil(FFeatureTips);
  FreeAndNil(FSaver);
  if Assigned(FCompare) then
    FCompare.Cancel;
  FreeAndNil(FCompare);
  if Assigned(FQuickText) then
  begin
    FQuickText.OnChanged := nil;
    FreeAndNil(FQuickText);
  end;
  FLeftModel := nil;
  FRightModel := nil;
  if Assigned(FElevatedVfs) then
  begin
    FElevatedVfs.OnActiveChanged := nil;
    FElevatedVfs.Shutdown;
  end;
  FElevatedVfs := nil;
  FElevatedIntf := nil;
  FreeAndNil(FEnterViewPos);
  FVfs := nil;
  inherited Destroy;
end;

procedure TDualPanelWindow.RebuildBuffer;
var
  Desk: TAlphaColor;
begin
  if (Area.Width < 2) or (Area.Height < 2) then
  begin
    FNeedRebuild := False;
    Exit;
  end;
  if Assigned(Theme) then
    Desk := Theme.DesktopColor
  else
    Desk := cDesktopBg;
  // No outer MDI frame - Host fills desktop; Theme owns Dual Panel chrome.
  FillGridRect(Buffer, 0, 0, Area.Width - 1, Area.Height - 1, ' ', cFileFg, Desk);
  DrawContent;
  FNeedRebuild := False;
end;

function TDualPanelWindow.ActiveWorkspace: TDualPanelWorkspaceTab;
begin
  if (Length(FState.WorkspaceTabs) = 0) or
     (FState.ActiveWorkspaceIndex < 0) or
     (FState.ActiveWorkspaceIndex > High(FState.WorkspaceTabs)) then
  begin
    Result.Id := 0;
    Result.Title := '';
    Result.State.ActiveSide := psLeft;
    Result.State.LeftVisible := True;
    Result.State.RightVisible := True;
    Result.State.LeftPanel.ActiveTabIndex := 0;
    SetLength(Result.State.LeftPanel.Tabs, 0);
    Result.State.RightPanel.ActiveTabIndex := 0;
    SetLength(Result.State.RightPanel.Tabs, 0);
    Exit;
  end;
  Result := FState.WorkspaceTabs[FState.ActiveWorkspaceIndex];
end;

procedure TDualPanelWindow.SaveActiveWorkspace(const AWs: TDualPanelWorkspaceTab);
begin
  if (FState.ActiveWorkspaceIndex < 0) or
     (FState.ActiveWorkspaceIndex > High(FState.WorkspaceTabs)) then
    Exit;
  FState.WorkspaceTabs[FState.ActiveWorkspaceIndex] := AWs;
end;

function TDualPanelWindow.ActivePanel(var AWs: TDualPanelWorkspaceTab): TPanelState;
begin
  if AWs.State.ActiveSide = psLeft then
    Result := AWs.State.LeftPanel
  else
    Result := AWs.State.RightPanel;
end;

procedure TDualPanelWindow.SetActivePanel(var AWs: TDualPanelWorkspaceTab;
  const APanel: TPanelState);
begin
  if AWs.State.ActiveSide = psLeft then
    AWs.State.LeftPanel := APanel
  else
    AWs.State.RightPanel := APanel;
end;

function TDualPanelWindow.ModelForSide(ASide: TPanelSide): IPanelModel;
begin
  if ASide = psLeft then
    Result := FLeftModel
  else
    Result := FRightModel;
end;

function TDualPanelWindow.RowsForSide(ASide: TPanelSide): TPanelRows;
var
  M: IPanelModel;
  I, N: Integer;
begin
  M := ModelForSide(ASide);
  if not Assigned(M) then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  N := M.ItemCount;
  SetLength(Result, N);
  for I := 0 to N - 1 do
    Result[I] := M.GetRow(I);
end;

// RowsForSide copies every row; a caller that needs the length or one row
// must not pay that on each click or key (a find panel holds up to
// cFindMaxResults rows).
function TDualPanelWindow.RowCountForSide(ASide: TPanelSide): Integer;
var
  M: IPanelModel;
begin
  M := ModelForSide(ASide);
  if Assigned(M) then
    Result := M.ItemCount
  else
    Result := 0;
end;

function TDualPanelWindow.TryRowAtSide(ASide: TPanelSide; AIndex: Integer;
  out ARow: TPanelRow): Boolean;
var
  M: IPanelModel;
begin
  ARow := Default(TPanelRow);
  M := ModelForSide(ASide);
  Result := Assigned(M) and (AIndex >= 0) and (AIndex < M.ItemCount);
  if Result then
    ARow := M.GetRow(AIndex);
end;

function TDualPanelWindow.GetActiveRowContext(out AWs: TDualPanelWorkspaceTab;
  out APanel: TPanelState; out ATab: TTab; out ARows: TPanelRows): Boolean;
begin
  AWs := ActiveWorkspace;
  APanel := ActivePanel(AWs);
  ATab := ActiveTab(APanel);
  ARows := RowsForSide(AWs.State.ActiveSide);
  Result := Length(ARows) > 0;
end;

function TDualPanelWindow.GetActiveRow(out AWs: TDualPanelWorkspaceTab;
  out APanel: TPanelState; out ATab: TTab; out ARows: TPanelRows;
  out ARow: TPanelRow; out AIdx: Integer): Boolean;
begin
  Result := GetActiveRowContext(AWs, APanel, ATab, ARows);
  if not Result then
    Exit;
  AIdx := EnsureRange(ATab.CursorIndex, 0, High(ARows));
  ARow := ARows[AIdx];
end;

function TDualPanelWindow.CanStartOperation: Boolean;
begin
  Result := not (Assigned(FDialog) and FDialog.Visible)
    and not (Assigned(FSearchUi) and (FSearchUi.Phase <> spNone))
    and not (Assigned(FJobs) and FJobs.BlocksNewOperation);
end;

function TDualPanelWindow.KeymapActiveSide: TPanelSide;
begin
  Result := ActiveWorkspace.State.ActiveSide;
end;

procedure TDualPanelWindow.KeymapToggleConsole;
begin
  if Assigned(FOnToggleConsole) then
    FOnToggleConsole(Self);
end;

procedure TDualPanelWindow.KeymapRequestQuit;
begin
  if Assigned(FOnQuitRequest) then
    FOnQuitRequest(Self);
end;

procedure TDualPanelWindow.BindKeymapHost;
begin
  FKeymapHost.ActiveSide := KeymapActiveSide;
  FKeymapHost.CopyFullPathToClipboard := CopyFullPathToClipboard;
  FKeymapHost.CopyItemNameToClipboard := CopyItemNameToClipboard;
  FKeymapHost.ToggleConsole := KeymapToggleConsole;
  FKeymapHost.RequestQuit := KeymapRequestQuit;
  FKeymapHost.TogglePanelVisible := TogglePanelVisible;
  FKeymapHost.ApplySortMode := ApplySortMode;
  FKeymapHost.OpenSortMenu := OpenSortMenu;
  FKeymapHost.ToggleDrivePopup := ToggleDrivePopup;
  FKeymapHost.HistoryBack := HistoryBack;
  FKeymapHost.HistoryForward := HistoryForward;
  FKeymapHost.OpenFolderHistoryDialog := OpenFolderHistoryDialog;
  FKeymapHost.OpenFolderFrecentDialog := OpenFolderFrecentDialog;
  FKeymapHost.OpenFileHistoryDialog := OpenFileHistoryDialog;
  FKeymapHost.OpenCommandPalette := OpenCommandPalette;
  FKeymapHost.OpenCmdHistoryDialog := OpenCmdHistoryDialog;
  FKeymapHost.BeginApplyCommand := BeginApplyCommand;
  FKeymapHost.OpenFolderHotlistDialog := OpenFolderHotlistDialog;
  FKeymapHost.BeginFolderHotlistAdd := BeginFolderHotlistAdd;
  FKeymapHost.OpenWorkspaceLibraryDialog := OpenWorkspaceLibraryDialog;
  FKeymapHost.BeginWorkspaceLibrarySave := BeginWorkspaceLibrarySave;
  FKeymapHost.FindToWorkspace := FindToWorkspace;
  FKeymapHost.ToggleTabLock := ToggleTabLock;
  FKeymapHost.OpenSshConnectionsDialog := OpenSshConnectionsDialog;
  FKeymapHost.OpenUserAssociationsDialog := OpenUserAssociationsDialog;
  FKeymapHost.BeginBranchView := BeginBranchView;
  FKeymapHost.OpenPanelFilter := OpenPanelFilter;
  FKeymapHost.OpenSearchDialog := OpenSearchDialog;
  FKeymapHost.OpenDirSync := OpenDirSync;
  FKeymapHost.OpenJobList := OpenJobList;
  FKeymapHost.OpenTerminalProfileDialog := OpenTerminalProfileDialog;
  FKeymapHost.OpenConsoleProfileDialog := OpenConsoleProfileDialog;
  FKeymapHost.SyncConsoleDirNow := SyncConsoleDirNow;
  FKeymapHost.ToggleShowHidden := ToggleShowHidden;
  FKeymapHost.OpenColumnModeMenu := OpenColumnModeMenu;
  FKeymapHost.ApplyColumnMode := ApplyColumnMode;
  FKeymapHost.ToggleAdjacentInfoPanel := ToggleAdjacentInfoPanel;
  FKeymapHost.ToggleQuickView := ToggleQuickView;
  FKeymapHost.FolderDown := FolderDown;
  FKeymapHost.GoToParent := GoToParent;
  FKeymapHost.ToggleFolderTree := ToggleFolderTree;
  FKeymapHost.SwapPanels := SwapPanels;
  FKeymapHost.EqualPanelWidths := EqualPanelWidths;
  FKeymapHost.SplitLeft := SplitLeft;
  FKeymapHost.SplitRight := SplitRight;
  FKeymapHost.EqualizeOtherPanelToActive := EqualizeOtherPanelToActive;
  FKeymapHost.CursorToSameNameInOtherPanel := CursorToSameNameInOtherPanel;
  FKeymapHost.TogglePairedFolders := TogglePairedFolders;
  FKeymapHost.CycleGroupBy := CycleGroupBy;
  FKeymapHost.StartQuickSearch := StartQuickSearch;
  FKeymapHost.EqualizeActivePanelFromOther := EqualizeActivePanelFromOther;
  FKeymapHost.FocusCommandLine := FocusCommandLine;
  FKeymapHost.ClearCommandLine := ClearCommandLine;
  FKeymapHost.RunDetached := RunDetached;
  FKeymapHost.RunInBackground := RunInBackground;
  FKeymapHost.RunInNewTab := RunInNewTab;
  FKeymapHost.InsertPanelItemToCmdLine := InsertPanelItemToCmdLine;
  FKeymapHost.InsertPanelPathToCmdLine := InsertPanelPathToCmdLine;
  FKeymapHost.BeginSelectByMask := BeginSelectByMask;
  FKeymapHost.ApplySelectByExtension := ApplySelectByExtension;
  FKeymapHost.OpenHelp := OpenHelp;
  FKeymapHost.OpenFeatures := OpenFeatures;
  FKeymapHost.OpenUserMenu := OpenUserMenu;
  FKeymapHost.BeginPackZip := BeginPackZip;
  FKeymapHost.BeginUnpackZip := BeginUnpackZip;
  FKeymapHost.OpenViewOrEdit := OpenViewOrEdit;
  FKeymapHost.BeginNewFile := BeginNewFile;
  FKeymapHost.BeginJob := BeginJob;
  FKeymapHost.BeginDeleteCursor := BeginDeleteCursor;
  FKeymapHost.BeginRename := BeginRename;
  FKeymapHost.BeginCopyInPlace := BeginCopyInPlace;
  FKeymapHost.BeginMkDir := BeginMkDir;
  FKeymapHost.BeginCreateLink := BeginCreateLink;
  FKeymapHost.BeginEditLink := BeginEditLink;
  FKeymapHost.LinksRelative := LinksRelative;
  FKeymapHost.LinksAbsolute := LinksAbsolute;
  FKeymapHost.BeginSetAttributes := BeginSetAttributes;
  FKeymapHost.ShowProperties := ShowProperties;
  FKeymapHost.ShellContextMenu := ShowShellContextMenu;
  FKeymapHost.ExternalView := ExternalView;
  FKeymapHost.ExternalEdit := ExternalEdit;
  FKeymapHost.BeginCompareFiles := BeginCompareFiles;
  FKeymapHost.CompareFolders := CompareFolders;
  FKeymapHost.OpenExternalToolsDialog := OpenExternalToolsDialog;
  FKeymapHost.OpenConsoleOptionsDialog := OpenConsoleOptionsDialog;
  FKeymapHost.BeginSaveConsoleOutput := BeginSaveConsoleOutput;
  FKeymapHost.SaveSettings := SaveSettings;
  FKeymapHost.BeginExportSettings := BeginExportSettings;
  FKeymapHost.BeginImportSettings := BeginImportSettings;
  FKeymapHost.BeginConfigLocation := BeginConfigLocation;
  FKeymapHost.OpenEnvironmentProfiles := OpenEnvironmentProfiles;
  FKeymapHost.ClearConsoleBuffer := ClearConsoleBuffer;
  FKeymapHost.OpenMarkdownColorsDialog := OpenMarkdownColorsDialog;
  FKeymapHost.NavigateToRecycleBin := NavigateToRecycleBin;
  FKeymapHost.RestoreCursorItemFromRecycleBin := RestoreCursorItemFromRecycleBin;
  FKeymapHost.ActivateSide := ActivateSide;
  FKeymapHost.ReopenTab := ReopenTab;
  FKeymapHost.ClosedTabs := ClosedTabs;
  FKeymapHost.ClearClosedTabs := ClearClosedTabs;
  FKeymapHost.DuplicateTab := DuplicateTab;
  FKeymapHost.NamedProfile := NamedProfile;
  FKeymapHost.NamePanelTab := NamePanelTab;
  FKeymapHost.ResetPanelTabName := ResetPanelTabName;
  FKeymapHost.ColorPanelTab := ColorPanelTab;
  FKeymapHost.NewPanelTab := NewPanelTab;
  FKeymapHost.NextPanelTab := NextPanelTab;
  FKeymapHost.PrevPanelTab := PrevPanelTab;
  FKeymapHost.RestoreSelection := RestoreSelection;
  FKeymapHost.NewWorkspace := NewWorkspace;
  FKeymapHost.ClosePanelTabOnSide := ClosePanelTabOnSide;
  FKeymapHost.CalculateFolderSize := CalculateFolderSizeUnderCursor;
  FKeymapHost.TogglePanelConsoleMode := TogglePanelConsoleMode;
  FKeymapHost.NextWorkspace := NextWorkspace;
  FKeymapHost.PrevWorkspace := PrevWorkspace;
  FKeymapHost.ReloadKeymapProfile := ReloadKeymapProfile;
  FKeymapHost.OpenPluginListDialog := OpenPluginListDialog;
  FKeymapHost.OpenColorCodingDialog := OpenColorCodingDialog;
  FKeymapHost.OpenKeymapDialog := OpenKeymapDialog;
  FKeymapHost.OpenThemeDialog := OpenThemeDialog;
  FKeymapHost.OpenColumnsConfigDialog := OpenColumnsConfigDialog;
  FKeymapHost.OpenMaskGroupsDialog := OpenMaskGroupsDialog;
  FKeymapHost.OpenDisplayDialog := OpenDisplayDialog;
  FKeymapHost.OpenInterfaceDialog := OpenInterfaceDialog;
  FKeymapHost.OpenAboutDialog := OpenAboutDialog;
  FKeymapHost.OpenUpdates := OpenUpdates;
  FKeymapHost.RestoreHiddenDialogs := RestoreHiddenDialogsNow;
  FKeymapHost.EditGotoLine := EditGotoLine;
  FKeymapHost.EditFind := EditFind;
  FKeymapHost.EditFindReplace := EditFindReplace;
  FKeymapHost.EditEncoding := EditEncoding;
  FKeymapHost.EditUndo := EditUndo;
  FKeymapHost.EditRedo := EditRedo;
  FKeymapHost.EditToggleMarks := EditToggleMarks;
  FKeymapHost.EditHexToggle := EditHexToggle;
  FKeymapHost.EditSortLines := EditSortLines;
  FKeymapHost.EditSortLinesDesc := EditSortLinesDesc;
  FKeymapHost.EditUniqueLines := EditUniqueLines;
  FKeymapHost.EditReflow := EditReflow;
  FKeymapHost.EditShiftRight := EditShiftRight;
  FKeymapHost.EditShiftLeft := EditShiftLeft;
  FKeymapHost.EditBookmarkToggle := EditBookmarkToggle;
  FKeymapHost.EditBookmarkNext := EditBookmarkNext;
  FKeymapHost.EditBookmarkPrev := EditBookmarkPrev;
  FKeymapHost.EditBookmarkList := EditBookmarkList;
  FKeymapHost.EditAutoIndent := EditAutoIndent;
  FKeymapHost.EditChangeCase := EditChangeCase;
  FKeymapHost.EditAlignLeft := EditAlignLeft;
  FKeymapHost.EditAlignCenter := EditAlignCenter;
  FKeymapHost.EditAlignRight := EditAlignRight;
  FKeymapHost.EditSoftWrap := EditSoftWrap;
  FKeymapHost.EditAutoWrap := EditAutoWrap;
  FKeymapHost.EditIncSearch := EditIncSearch;
  FKeymapHost.EditDrawLines := EditDrawLines;
  FKeymapHost.EditCopy := EditCopy;
  FKeymapHost.EditCut := EditCut;
  FKeymapHost.EditPaste := EditPaste;
  FKeymapHost.NavigateActiveToDriveRoot := NavigateActiveToDriveRoot;
  FKeymapHost.RefreshActive := RefreshActive;
  FKeymapHost.SelectAllActive := SelectAllActive;
  FKeymapHost.UnselectAllActive := UnselectAllActive;
  FKeymapHost.InvertSelectionActive := InvertSelectionActive;
  FKeymapHost.MoveCursor := MoveCursor;
  FKeymapHost.MoveCursorWithSelect := MoveCursorWithSelect;
  FKeymapHost.ToggleInsertSelect := ToggleInsertSelect;
  FKeymapHost.SubmitCommandLine := SubmitCommandLine;
  FKeymapHost.TrySpaceSelect := TrySpaceSelect;
  FKeymapHost.TryVimKey := TryVimKey;
  FKeymapHost.KeepPanelFocus :=
    function: Boolean
    begin
      Result := FKeepPanelFocus;
    end;
  FKeymapHost.HandleCmdLineInput := HandleCmdLineInput;
end;

procedure TDualPanelWindow.BindClickHost;
begin
  FClickHost.Invalidate := Invalidate;
  FClickHost.NotifyChanged := NotifyChanged;
  FClickHost.HandleTopMenuClick := ClickHandleTopMenu;
  FClickHost.SelectWorkspaceAtCol := SelectWorkspaceAtCol;
  FClickHost.BeginRenameWorkspaceAtCol := BeginRenameWorkspaceAtCol;
  FClickHost.JobStripClick := ClickJobStrip;
  FClickHost.HandleDocumentClick := ClickHandleDocument;
  FClickHost.HandleTerminalClick := ClickHandleTerminal;
  FClickHost.HandleFunctionBarClick := HandleFunctionBarClick;
  FClickHost.HandleStatusLineClick := HandleStatusLineClick;
  FClickHost.HandleDialogClick := ClickHandleDialog;
  FClickHost.LayoutSearchUi := ClickLayoutSearch;
  FClickHost.SearchBounds := ClickSearchBounds;
  FClickHost.CloseSearchUi := CloseSearchUi;
  FClickHost.RequestSearchStop := HostRequestSearchStop;
  FClickHost.CloseStub := CloseStub;
  FClickHost.HandleUserMenuClick := FMenus.HandleUserMenuClick;
  FClickHost.HandleSortMenuClick := FMenus.HandleSortMenuClick;
  FClickHost.HandleColumnModeMenuClick := FMenus.HandleColumnModeMenuClick;
  FClickHost.HandleDrivePopupClick := HandleDrivePopupClick;
  FClickHost.HandleFolderTreeClick := HandleFolderTreeClick;
  FClickHost.LayoutJobPopup := ClickLayoutJob;
  FClickHost.JobBounds := ClickJobBounds;
  FClickHost.RequestJobCancel := FJobs.RequestCancel;
  FClickHost.BackgroundJob := FJobs.BackgroundJob;
  FClickHost.CloseJobUi := CloseJobUi;
  FClickHost.CancelOverwriteAsk := ClickCancelOverwrite;
  FClickHost.CancelDeleteAsk := ClickCancelDelete;
  FClickHost.CancelIOErrorAsk := ClickCancelIOError;
  FClickHost.ReloadActiveRows := ReloadActiveRows;
  FClickHost.SetCmdFocused := SetCmdFocused;
  FClickHost.ClickCmdLine := ClickCmdLine;
  FClickHost.ChromeClick := ClickChrome;
  FClickHost.ActivateSide := ActivateSide;
  FClickHost.SelectPanelTabAtCol := SelectPanelTabAtCol;
  FClickHost.NewPanelTabOnSide := NewPanelTabOnSide;
  FClickHost.NavigatePanelToDrive := NavigatePanelToDrive;
  FClickHost.ApplyHeaderSort := ApplyHeaderSort;
  FClickHost.ApplyHeaderSortPlugin := ApplyHeaderSortPlugin;
end;

procedure TDualPanelWindow.BindDrawHost;
begin
  FDrawHost.DrawDrivePopup := DrawDrivePopup;
  FDrawHost.DrawFolderTree := DrawFolderTree;
  FDrawHost.DrawHistoryPopup := DrawHistoryPopup;
  FDrawHost.DrawJobPopup := DrawJobPopup;
  FDrawHost.DrawUserMenu := DrawUserMenu;
  FDrawHost.DrawSortMenu := DrawSortMenu;
  FDrawHost.DrawColumnModeMenu := DrawColumnModeMenu;
  FDrawHost.DrawStub := DrawStub;
  FDrawHost.DrawSearchUi := DrawSearchUi;
  FDrawHost.DrawDialog := DrawHostDialog;
  FDrawHost.DrawSubmenu := DrawHostSubmenu;
end;

procedure TDualPanelWindow.BindPanelHost;
begin
  FPanelHost.DrawInfo := DrawPanelInfoContent;
  FPanelHost.DrawQuickView := DrawQuickViewContent;
  FPanelHost.DrawDriveLetters := DrawPanelDriveLetters;
  FPanelHost.DrawFiles := DrawPanelFiles;
end;

procedure TDualPanelWindow.BindDragHost;
begin
  FDragHost.HitWorkspaceTab := HitWorkspaceTabAtCol;
  FDragHost.HitPanelTab := HitPanelTabAtCol;
  FDragHost.NotifyChanged := NotifyChanged;
  FDragHost.CancelFileDrag := CancelFileDrag;
end;

procedure TDualPanelWindow.BindEmbeddedHost;
begin
  FEmbeddedHost.CloseDocument := CloseHostDocument;
  FEmbeddedHost.CloseTerminal := CloseHostTerminal;
  FEmbeddedHost.RemoveWorkspace := RemoveWorkspaceTabAt;
end;

procedure TDualPanelWindow.BindCmdLineDrawHost;
begin
  FCmdLineDrawHost.ResolveStripColors := CmdLineStripColors;
  FCmdLineDrawHost.ResolveFocusAccent := CmdLineFocusAccent;
end;

procedure TDualPanelWindow.BindStatusHost;
begin
  FStatusHost.ChromeContext := ChromeContext;
end;

procedure TDualPanelWindow.PreviewCycleActiveDrive(ADelta: Integer);
begin
  PreviewCyclePanelDrive(ActiveWorkspace.State.ActiveSide, ADelta);
end;

function TDualPanelWindow.TryPasteClipboardToCmdLine: Boolean;
begin
  Result := Assigned(FCmdLineMgr);
  if Result then
  begin
    FCmdLineMgr.InsertText(ClipboardGet);
    NotifyChanged;
  end;
end;

procedure TDualPanelWindow.HostRestoreGrayOpKey(var AKey: Word; var AKeyChar: Char);
begin
  RestoreGrayOpKey(AKey, AKeyChar);
end;

procedure TDualPanelWindow.BindFreeInputHost;
begin
  FFreeInputHost.CancelDrivePreview := CancelDrivePreview;
  FFreeInputHost.CloseQuickView := CloseQuickView;
  FFreeInputHost.DispatchKeymapPrimary := HandleKeymapActionPrimary;
  FFreeInputHost.PreviewCycleDrive := PreviewCycleActiveDrive;
  FFreeInputHost.NavigateActiveToDriveRoot := NavigateActiveToDriveRoot;
  FFreeInputHost.TryPasteClipboard := TryPasteClipboardToCmdLine;
  FFreeInputHost.RestoreGrayOpKey := HostRestoreGrayOpKey;
  FFreeInputHost.BeginSelectByMask := BeginSelectByMask;
  FFreeInputHost.ApplySelectByExtension := ApplySelectByExtension;
  FFreeInputHost.ApplySelectByName := ApplySelectByName;
  FFreeInputHost.HandleQuickSearchInput := HandleQuickSearchInput;
  FFreeInputHost.HandleCmdLineInput := HandleCmdLineInput;
  FFreeInputHost.FocusCommandLine := FocusCommandLine;
  FFreeInputHost.ClearCommandLine := ClearCommandLine;
  FFreeInputHost.SwitchSide := SwitchSide;
  FFreeInputHost.GoToParent := GoToParent;
  FFreeInputHost.TryHotlistJump := FFolderHotlist.TryHandleHotkeyJump;
  FFreeInputHost.DispatchKeymapFunctionKeys := HandleKeymapActionFunctionKeys;
  FFreeInputHost.OpenViewOrEdit := OpenViewOrEdit;
end;

procedure TDualPanelWindow.BindModalInputHost;
begin
  FModalInputHost.FocusedOrDefaultButtonId := FDialog.FocusedOrDefaultButtonId;
  FModalInputHost.DialogCommand := DialogCommand;
  FModalInputHost.HandleHotlistList := FFolderHotlist.HandleListInput;
  FModalInputHost.HandleWorkspaceList := FWorkspaceLibrary.HandleListInput;
  FModalInputHost.HandleSshConnectionsList := FSshConnections.HandleListInput;
  FModalInputHost.HandleTerminalProfileList := FSettings.HandleTerminalProfileInput;
  FModalInputHost.HandleAssociationsList := FUserAssociations.HandleListInput;
  FModalInputHost.HandleColorList := FColorCoding.HandleListInput;
  FModalInputHost.HandleColorEdit := FColorCoding.HandleEditInput;
  FModalInputHost.HandleKeymapList := FKeymapDlg.HandleListInput;
  FModalInputHost.HandleCmdHistoryFilter := FCmdHistory.HandleFilterInput;
  FModalInputHost.HandleFileHistoryList := FFileHistory.HandleListInput;
  FModalInputHost.HandleFolderHistoryList := FFolderHistory.HandleListInput;
  FModalInputHost.HandleCommandPaletteFilter := FPalette.HandleFilterInput;
  FModalInputHost.HandleSettingsFilter := FSettings.HandleSettingsFilter;
  FModalInputHost.HandleDialogWidget := FDialog.HandleInput;
  FModalInputHost.DialogDropDownOpen := FDialog.DropDownOpen;
  FModalInputHost.RecordDialogHistory := FDialog.RecordInputHistory;
  FModalInputHost.PressDialogButton := FDialog.PressButtonThen;
  FModalInputHost.HandleMarkdownColors := FSettings.HandleMarkdownColorsInput;
  FModalInputHost.HandleThemeColor := FThemeDlg.HandleColorInput;
end;

procedure TDualPanelWindow.DrawHostFilesHeaders(const ABounds: TRectI;
  const APanel: TPanelState);
begin
  uDualPanelDrawUtils.DrawPanelColumnHeaders(
    Buffer, ABounds, APanel.ColumnMode, APanel.CustomColumns, APanel.SortColumn, APanel.SortDescending,
    Theme, PluginColumnSchemeOf(ActiveTab(APanel).CurrentURI), APanel.SortPluginId);
end;

procedure TDualPanelWindow.DrawHostFilesList(const AListBounds: TRectI;
  const ATab: TTab; AActive: Boolean; AMode: TPanelColumnMode;
  const ACustom: TCustomColumnsConfig; ASide: TPanelSide);
begin
  // While the command line has the focus neither panel is being driven, so
  // both draw the cursor row like an inactive panel.
  uDualPanelDrawUtils.DrawPanelList(
    Buffer, AListBounds, ATab, AActive and not CmdFocused, AMode, ACustom,
    ModelForSide(ASide), Theme, FJobs.SourceMark);
end;

procedure TDualPanelWindow.DrawHostFilesScroll(AX, ATop, ABottom, APos, ACount,
  AViewH: Integer);
begin
  DrawScrollBar(AX, ATop, ABottom, APos, ACount, AViewH, False);
end;

procedure TDualPanelWindow.BindFilesDrawHost;
begin
  FFilesDrawHost.ResolveChrome := ResolveChrome;
  FFilesDrawHost.DrawDriveLetters := DrawPanelDriveLetters;
  FFilesDrawHost.DrawHeaders := DrawHostFilesHeaders;
  FFilesDrawHost.DrawList := DrawHostFilesList;
  FFilesDrawHost.DrawScrollBar := DrawHostFilesScroll;
  FFilesDrawHost.DrawQuickSearch := DrawQuickSearchField;
end;

procedure TDualPanelWindow.HostSetDialogKind(AKind: THostDialogKind);
begin
  FDialogKind := AKind;
end;

procedure TDualPanelWindow.HostUnfocusCmd;
begin
  SetCmdFocused(False);
end;

procedure TDualPanelWindow.HostShowShellStub(const ATitle, ADetail: string);
begin
  OpenStub(skShellInfo, ATitle, ADetail);
end;

procedure TDualPanelWindow.ShowInfo(const ATitle, ADetail: string);
begin
  OpenStub(skShellInfo, ATitle, ADetail);
end;

procedure TDualPanelWindow.HostWorkspaceEmptySave;
begin
  OpenStub(skShellInfo, 'Workspace', 'Nothing to save');
end;

function TDualPanelWindow.HostTryGetHotlistUri(out AUri: string): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
begin
  AUri := '';
  Ws := ActiveWorkspace;
  Result := Ws.Kind = wkPanels;
  if Result then
    AUri := ActiveTab(ActivePanel(Ws)).CurrentURI;
end;

function TDualPanelWindow.HostTryGetCmdHistory(out AItems: TArray<string>): Boolean;
begin
  Result := Assigned(FCmdLineMgr);
  if Result then
    AItems := FCmdLineMgr.GetHistoryItems
  else
    SetLength(AItems, 0);
end;

procedure TDualPanelWindow.HostApplyCmdHistory(const ACommand: string);
begin
  if Assigned(FCmdLineMgr) then
    FCmdLineMgr.SetText(ACommand);
end;

function TDualPanelWindow.HostGetActiveThemeId: string;
begin
  if Assigned(FOnGetActiveThemeId) then
    Result := FOnGetActiveThemeId
  else
    Result := '';
end;

procedure TDualPanelWindow.HostSelectTheme(const AThemeId: string);
begin
  if Assigned(FOnThemeSelect) then
    FOnThemeSelect(AThemeId);
end;

procedure TDualPanelWindow.HostPreviewTheme(const ASpec: TThemeSpec);
begin
  if Assigned(FOnThemePreview) then
    FOnThemePreview(ASpec);
end;

function TDualPanelWindow.HostGetDisplaySettings: TDisplaySettings;
begin
  if Assigned(FOnGetDisplaySettings) then
    Result := FOnGetDisplaySettings
  else
    Result := DefaultDisplaySettings;
end;

procedure TDualPanelWindow.SetPreviewFont(const AHandler: TSettingsPreviewFont);
begin
  FSettings.OnPreviewFont := AHandler;
end;

procedure TDualPanelWindow.HostApplyDisplaySettings(const ASettings: TDisplaySettings);
begin
  if Assigned(FOnApplyDisplaySettings) then
    FOnApplyDisplaySettings(ASettings);
end;

procedure TDualPanelWindow.HostOpenTerminal(const AProfileId, ACwd: string);
begin
  if Assigned(FOnOpenTerminal) then
    FOnOpenTerminal(AProfileId, ACwd);
end;

procedure TDualPanelWindow.HostSetConsoleProfile(const AProfileId: string);
begin
  if Assigned(FOnSetConsoleProfile) then
    FOnSetConsoleProfile(AProfileId);
end;

function TDualPanelWindow.HostGetConsoleProfile: string;
begin
  if Assigned(FOnGetConsoleProfile) then
    Result := FOnGetConsoleProfile()
  else
    Result := '';
end;

function TDualPanelWindow.HostGetConsoleStartOnLaunch: Boolean;
begin
  if Assigned(FOnGetConsoleStartOnLaunch) then
    Result := FOnGetConsoleStartOnLaunch()
  else
    Result := False;
end;

procedure TDualPanelWindow.HostSetConsoleStartOnLaunch(AValue: Boolean);
begin
  if Assigned(FOnSetConsoleStartOnLaunch) then
    FOnSetConsoleStartOnLaunch(AValue);
end;

function TDualPanelWindow.HostGetConsoleCwdToPanels: Boolean;
begin
  if Assigned(FOnGetConsoleCwdToPanels) then
    Result := FOnGetConsoleCwdToPanels()
  else
    Result := True;
end;

procedure TDualPanelWindow.HostSetConsoleCwdToPanels(AValue: Boolean);
begin
  if Assigned(FOnSetConsoleCwdToPanels) then
    FOnSetConsoleCwdToPanels(AValue);
end;

function TDualPanelWindow.HostActivePanelUri: string;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Result := ActiveTab(ActivePanel(Ws)).CurrentURI;
end;

// Side whose folder receives a new link: the opposite panel when it shows a
// plain local folder (as for copy), otherwise the active one.
function TDualPanelWindow.LinkSide: TPanelSide;
var
  Ws: TDualPanelWorkspaceTab;
  OppUri: string;
begin
  Ws := ActiveWorkspace;
  Result := Ws.State.ActiveSide;
  if Ws.Kind <> wkPanels then
    Exit;
  if Result = psLeft then
    OppUri := ActiveTab(Ws.State.RightPanel).CurrentURI
  else
    OppUri := ActiveTab(Ws.State.LeftPanel).CurrentURI;
  if (FileUriToPath(OppUri) <> '') and not HasArchiveChain(OppUri) and
     not IsFindUri(OppUri) then
    Result := OppositeSide(Result);
end;

function TDualPanelWindow.LinkFolderUri: string;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  if LinkSide = psLeft then
    Result := ActiveTab(Ws.State.LeftPanel).CurrentURI
  else
    Result := ActiveTab(Ws.State.RightPanel).CurrentURI;
end;

function TDualPanelWindow.HostInPanelsWorkspace: Boolean;
begin
  Result := ActiveWorkspace.Kind = wkPanels;
end;

function TDualPanelWindow.HostLastSelectMask: string;
begin
  Result := '*.*';
  if Assigned(FSelHelper) then
    Result := FSelHelper.LastSelectMask;
end;

function TDualPanelWindow.GetSelectFolders: Boolean;
begin
  Result := Assigned(FSelHelper) and FSelHelper.SelectFolders;
end;

procedure TDualPanelWindow.SetSelectFolders(AValue: Boolean);
begin
  if Assigned(FSelHelper) then
    FSelHelper.SelectFolders := AValue;
end;

function TDualPanelWindow.HostSelectFolders: Boolean;
begin
  Result := False;
  if Assigned(FSelHelper) then
    Result := FSelHelper.SelectFolders;
end;

function TDualPanelWindow.HostTryGetCursorItem(out AName, AUri, ATargetUri: string;
  out AIsParent: Boolean): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Tab: TTab;
  Row: TPanelRow;
begin
  AName := '';
  AUri := '';
  ATargetUri := '';
  AIsParent := False;
  Result := False;
  Ws := ActiveWorkspace;
  Tab := ActiveTab(ActivePanel(Ws));
  if not TryRowAtSide(Ws.State.ActiveSide, Tab.CursorIndex, Row) then
    Exit;
  AName := Row.Text;
  AUri := Row.URI;
  ATargetUri := Row.TargetURI;
  AIsParent := Row.IsParent;
  Result := True;
end;

procedure TDualPanelWindow.HostRememberStubUri(const AUri: string);
begin
  if Assigned(FMenus) then
    FMenus.StubDetail := AUri;
end;

procedure TDualPanelWindow.HostCmdLineSubmit(const ACommand: string);
begin
  SubmitCommandLine;
end;

function TDualPanelWindow.HostCmdLineNames: TArray<string>;
begin
  if not HostInPanelsWorkspace then
    Exit(nil);
  Result := CollectVisibleRowNames(RowsForSide(ActiveWorkspace.State.ActiveSide));
end;

procedure TDualPanelWindow.HostFolderSizeProgress(ASide: TPanelSide;
  ACompleted, APending: Integer; AFolderBytes: Int64; const AFolderURI: string);
var
  M: IPanelModel;
begin
  M := ModelForSide(ASide);
  if Assigned(M) and (AFolderURI <> '') and (AFolderBytes >= 0) then
    M.SetRowSize(AFolderURI, AFolderBytes, FormatSizeShort(AFolderBytes));
  if Assigned(FMenus) and FMenus.StubVisible then
  begin
    FMenus.StubText := FolderSizeStubTitle;
    if FFolderSizeMgr.ScanDir <> '' then
      FMenus.StubDetail := FormatSizeShort(FFolderSizeMgr.SumBytes +
        FFolderSizeMgr.ScanBytes) + #10 +
        FFolderSizeMgr.ScanDir
    else
      FMenus.StubDetail := Format('Selected folders: %s',
        [FormatSizeShort(FFolderSizeMgr.SumBytes)]);
    NotifyChanged;
  end;
  if (APending <= 0) and Assigned(FMenus) then
    FMenus.CloseStub;
end;

function TDualPanelWindow.HostPanelBounds(ASide: TPanelSide): TRectI;
var
  Other: TPanelSide;
begin
  // The overlays of a hidden panel (the drive list of Alt+F1 / Alt+F2) open
  // over the panel that is on screen.
  if ASide = psLeft then
    Other := psRight
  else
    Other := psLeft;
  if not IsPanelVisible(ASide) and IsPanelVisible(Other) then
    ASide := Other;
  if ASide = psLeft then
    Result := FLeftBounds
  else
    Result := FRightBounds;
end;

function TDualPanelWindow.HostPanelPath(ASide: TPanelSide): string;
var
  Ws: TDualPanelWorkspaceTab;
  P: TPanelState;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    P := Ws.State.LeftPanel
  else
    P := Ws.State.RightPanel;
  Result := ActiveTab(P).CurrentURI;
end;

function TDualPanelWindow.HostPanelDriveDirs(ASide: TPanelSide): TPanelDriveDirs;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Result := Ws.State.LeftPanel.DriveDirs
  else
    Result := Ws.State.RightPanel.DriveDirs;
end;

// An archive being created must not inherit the password of an older archive
// that had the same path, so an empty password drops the stored one unless the
// file exists (an existing encrypted archive keeps the password it was opened
// with).
procedure TDualPanelWindow.UpdatePackDialogFields;
var
  Apply7z: Boolean;
begin
  Apply7z := (FDialog.GetListSelectedIndex('pack_type') = cPackType7z) and
    not FPackIntoOpenArchive;
  FDialog.SetControlDisabled('pack_type', FPackIntoOpenArchive);
  FDialog.SetControlDisabled('pack_level', not Apply7z);
  FDialog.SetControlDisabled('password', not Apply7z);
  FDialog.SetControlDisabled('pack_encrypt_names', not Apply7z);
end;

procedure TDualPanelWindow.HostDialogValueChanged(const AControlId: string);
begin
  if FDialogKind = hdkDisplay then
    FSettings.PreviewFont(AControlId);
  if (FDialogKind = hdkColumnsConfig) and SameText(AControlId, 'brief_mode') then
    FSettings.UpdateBriefWidthField;
  if (FDialogKind = hdkJobConfirm) and SameText(AControlId, 'pack_type') then
  begin
    if not FPackIntoOpenArchive then
      FDialog.SetInputValue('job_dest', JobPackPathForType(
        FDialog.GetInputValue('job_dest'), FDialog.GetListSelectedIndex('pack_type')));
    UpdatePackDialogFields;
  end;
  if (FDialogKind = hdkJobList) and SameText(AControlId, 'after_queue') and
     Assigned(FJobs) then
    FJobs.AfterQueue := QueueActionFromIndex(FDialog.GetListSelectedIndex(AControlId));
end;

function TDualPanelWindow.HostPackSecurity(const AArchivePath, APassword: string;
  AEncryptNames: Boolean; ALevel: Integer): Boolean;
begin
  Result := True;
  HostEnsureArchiveExtension(AArchivePath);
  HostSetPluginSecret('mtn.7z', cSevenZipLevelKeyPrefix + AArchivePath, IntToStr(ALevel));
  if APassword <> '' then
    Result := HostSetPluginSecret('mtn.7z', AArchivePath, APassword)
  else if not FileExists(AArchivePath) then
    HostClearPluginSecret('mtn.7z', AArchivePath);
  if Result and AEncryptNames and (APassword <> '') then
    Result := HostSetPluginSecret('mtn.7z', cSevenZipHeaderKeyPrefix + AArchivePath, '1')
  else
    HostClearPluginSecret('mtn.7z', cSevenZipHeaderKeyPrefix + AArchivePath);
end;

procedure TDualPanelWindow.HostRejectJob(const ATitle, AMessage: string);
begin
  OpenStub(skShellInfo, ATitle, AMessage);
end;

procedure TDualPanelWindow.HostWarnJob(const AMessage: string);
begin
  FToast.Show(AMessage, '', tkWarning);
end;

function TDualPanelWindow.HostAssignPaletteKey(AAction: TKeymapAction;
  const APluginCommand: string): Boolean;
begin
  if (AAction = kaNone) and (APluginCommand = '') then
  begin
    FToast.Show(T('ui.toast.noKeyForCommand',
      'This command has no key to assign'), '', tkInfo);
    Exit(False);
  end;
  FReturnToPalette := True;
  if APluginCommand <> '' then
  begin
    FKeymapDlg.OpenPluginKeyEdit(APluginCommand);
    Result := FDialogKind = hdkKeymapEdit;
  end
  else
  begin
    FKeymapDlg.OpenList(AAction);
    Result := FDialogKind = hdkKeymap;
  end;
  if not Result then
    FReturnToPalette := False;
end;

procedure TDualPanelWindow.HostKeymapListClosed;
begin
  if not FReturnToPalette then
    Exit;
  FReturnToPalette := False;
  FPalette.Resume;
end;

procedure TDualPanelWindow.WarnCloudOnlySources;
var
  Count: Integer;
begin
  if not Assigned(FJobs) then
    Exit;
  Count := CountCloudOnlyFiles(FileUrisToLocalPaths(FJobs.State.Sources));
  if Count > 0 then
    HostWarnJob(T('ui.job.cloudOnly',
      '%d cloud-only file(s): they are downloaded first', [Count]));
end;

procedure TDualPanelWindow.HostOpenJobConfirm(const ATitle, AMessage: string);
var
  DestPath, OkText, Prefix, ItemName, Suffix: string;
  Recycle: Boolean;
begin
  FDialogKind := hdkJobConfirm;
  if Assigned(FJobs) and (FJobs.Kind = pjkPack) then
  begin
    DestPath := JobConfirmDestText(FJobs.Kind, FJobs.State.DestDirURI);
    FPackIntoOpenArchive := HasArchiveChain(FJobs.State.DestDirURI);
    if FPackIntoOpenArchive then
      FJobDialogs.PackInitialType := cPackType7z
    else
      FJobDialogs.PackInitialType := Max(0, JobPackTypeFromPath(DestPath));
    FDialog.Open(BuildPackDialog(ATitle, AMessage, DestPath,
      FJobDialogs.PackInitialType), DialogCommand);
    UpdatePackDialogFields;
    WarnCloudOnlySources;
  end
  else if Assigned(FJobs) and (FJobs.Kind in [pjkCopy, pjkMove, pjkUnpack]) then
  begin
    DestPath := JobConfirmDestText(FJobs.Kind, FJobs.State.DestDirURI);
    if FTreeJobPath <> '' then
      FDialog.Open(BuildCopyMoveDialog(ATitle, FTreeJobPath, DestPath), DialogCommand)
    else FDialog.Open(BuildCopyMoveDialog(ATitle, AMessage, DestPath), DialogCommand);
    // Both panels on one folder: say so as the dialog opens, not only when it
    // is confirmed.
    if (FJobs.Kind in [pjkCopy, pjkMove]) and
       PanelFoldersAreSame(FJobs.State.DestDirURI, FJobs.State.OriginSrcDirURI) then
      HostWarnJob(JobSameFolderWarning)
    else if FJobs.Kind in [pjkCopy, pjkMove] then
      WarnCloudOnlySources;
  end
  else if Assigned(FJobs) and (FJobs.Kind = pjkDelete) then
  begin
    Recycle := FJobs.State.DeleteToRecycleBin;
    if Recycle then
      OkText := T('ui.delete.okRecycle', 'Recycle')
    else
      OkText := T('ui.delete.okWipe', 'Delete');
    if (Length(FJobs.State.Sources) = 1) and
       JobDeleteOneParts(FJobs.State.Sources[0], Recycle, Prefix, ItemName, Suffix) then
    begin
      if FTreeJobPath <> '' then ItemName := FTreeJobPath;
      FDialog.Open(BuildDeleteNameDialog(ATitle, Prefix, ItemName, Suffix, OkText, not Recycle),
        DialogCommand);
    end
    else
      FDialog.Open(BuildDeleteDialog(ATitle, AMessage, OkText, not Recycle), DialogCommand);
  end
  else
    FDialog.Open(BuildConfirmDialog(ATitle, AMessage), DialogCommand);
end;

procedure TDualPanelWindow.HostOpenOverwriteAsk(const APath, ANewLine,
  AExistingLine: string);
begin
  if Assigned(FCompare) and FCompare.AskActive then
    Exit;
  if not JobUiPrepareAsk(FDialog, FDialogKind, FJobProgressRes, FJobAskDeferred) then
    Exit;
  FDialogKind := hdkOverwriteAsk;
  if IsTmpPanelUri(FJobs.State.PendingDstURI) then
    FDialog.Open(BuildTmpDuplicateDialog(APath, Area.Width, Area.Height), DialogCommand)
  else
    FDialog.Open(BuildOverwriteAskDialog(APath, ANewLine, AExistingLine,
      Area.Width, Area.Height), DialogCommand);
end;

procedure TDualPanelWindow.HostOpenDeleteError(const APath, AHeadline, AQuestion,
  AErrorLine: string; AOfferPermanent: Boolean);
begin
  if not JobUiPrepareAsk(FDialog, FDialogKind, FJobProgressRes, FJobAskDeferred) then
    Exit;
  FDialogKind := hdkDeleteError;
  FDialog.Open(BuildDeleteErrorDialog(AHeadline, APath, AQuestion, AErrorLine,
    AOfferPermanent, FJobs.State.AskOfferElevate), DialogCommand);
end;

procedure TDualPanelWindow.HostOpenIOErrorAsk(const AHeadline, APath,
  AErrorLine: string);
var
  Decl: TDialogDeclaration;
  I: Integer;
begin
  if not JobUiPrepareAsk(FDialog, FDialogKind, FJobProgressRes, FJobAskDeferred) then
    Exit;
  FDialogKind := hdkIOError;
  Decl := BuildIOErrorDialog(AHeadline, APath, AErrorLine, FJobs.State.AskOfferElevate);
  if FJobs.State.AskFindChange then
  begin
    Decl.Title := T('ui.find.check', 'Search result');
    DialogSetButtonText(Decl, cDlgCmdRetry, T('ui.find.refresh', 'Refresh'));
    DialogSetButtonText(Decl, cDlgCmdSkipAll, T('ui.find.proceed', 'Proceed'));
    for I := 0 to High(Decl.Controls) do
      if SameText(Decl.Controls[I].Id, cDlgCmdSkipAll) then
        Decl.Controls[I].Id := 'proceed';
  end;
  FDialog.Open(Decl, DialogCommand);
end;

procedure TDualPanelWindow.HostJobFinished(ASuccess: Boolean);
begin
  if FDialogKind = hdkJobProgress then
    CloseJobProgressForReplacement;
  // A stop question left open after the job ended has nothing left to stop.
  if (FDialogKind = hdkStopConfirm) and Assigned(FDialog) and FDialog.Visible then
  begin
    FDialog.Close;
    FDialogKind := hdkNone;
    FStopAccept := nil;
    FStopReject := nil;
  end;
  if (FDialogKind in [hdkJobConfirm, hdkOverwriteAsk, hdkOverwriteRename,
      hdkDeleteError, hdkIOError]) and
     not (Assigned(FDialog) and FDialog.Visible) then
    FDialogKind := hdkNone;
  if Assigned(FDirSync) then
    FDirSync.NotifyJobFinished(ASuccess);
  // Both panels are re-listed, except a search-results panel the job did not
  // touch.
  ReloadPanelsTouching([FileUriToPath(FJobs.State.OriginSrcDirURI),
    FileUriToPath(FJobs.State.OriginDstDirURI)]);
  if ASuccess then
    NotifyChanged;
end;

procedure TDualPanelWindow.HostClearJobSelection(const AOriginSrc: string;
  const AKeep: TArray<string>);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Name, Kept: string;
  Remaining: TArray<string>;
  Side: TPanelSide;
  Keep: TDictionary<string, Byte>;
  N: Integer;
begin
  Ws := ActiveWorkspace;
  Side := Ws.State.ActiveSide;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  if (AOriginSrc <> '') and (not SameVfsUri(Tab.CurrentURI, AOriginSrc)) then
    Exit;
  if Length(AKeep) > 0 then
  begin
    // Only the items the job did not copy stay selected; Ctrl+M brings the
    // whole selection back. One lookup per selected URI: comparing each of
    // them with every kept URI stalls the end of a large copy.
    Keep := TDictionary<string, Byte>.Create;
    try
      for Kept in AKeep do
        if Kept <> '' then
          Keep.AddOrSetValue(VfsUriKey(Kept), 0);
      SetLength(Remaining, Length(Tab.SelectedURIs));
      N := 0;
      for Name in Tab.SelectedURIs do
        if (Name <> '') and Keep.ContainsKey(VfsUriKey(Name)) then
        begin
          Remaining[N] := Name;
          Inc(N);
        end;
      SetLength(Remaining, N);
    finally
      Keep.Free;
    end;
    if Length(Remaining) = Length(Tab.SelectedURIs) then
      Exit;
    Tab.PrevSelectedURIs := Tab.SelectedURIs;
    Tab.SelectedURIs := Remaining;
  end
  else
  begin
    Rows := RowsForSide(Side);
    Name := PendingSelectNameAtCursor(Rows, Tab.CursorIndex);
    if Name <> '' then
    begin
      ArmPendingSelect(Side, Name, '', False);
    end;
    TabClearSelection(Tab);
  end;
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
end;

procedure TDualPanelWindow.HostReloadJobPanels(const AOriginSrc, AOriginDst: string);
begin
  ReloadPanelsTouching([FileUriToPath(AOriginSrc), FileUriToPath(AOriginDst)]);
end;

function TDualPanelWindow.CloseJobProgressForReplacement: Boolean;
begin
  Result := JobUiCloseProgressForReplacement(FDialog, FDialogKind, FJobProgressRes);
end;

procedure TDualPanelWindow.RequestStopConfirm(const AQuestion: string;
  const AOnAccept, AOnReject: TProc);
begin
  if not Assigned(FDialog) then
    Exit;
  // The question replaces whatever dialog is open rather than stacking on it.
  // The progress dialog is closed here; the worker's updates are ignored while
  // FDialogKind is hdkStopConfirm, and the accept/reject callbacks bring it back.
  CloseJobProgressForReplacement;
  if FDialog.Visible then
    FDialog.Close;
  FStopAccept := AOnAccept;
  FStopReject := AOnReject;
  FDialogKind := hdkStopConfirm;
  FDialog.Open(BuildStopConfirmDialog(AQuestion), DialogCommand);
end;

procedure TDualPanelWindow.AnswerStopConfirm(AAccepted: Boolean);
var
  OnAccept, OnReject: TProc;
begin
  OnAccept := FStopAccept;
  OnReject := FStopReject;
  FStopAccept := nil;
  FStopReject := nil;
  FDialogKind := hdkNone;
  if FDialog.Visible then
    FDialog.Close;
  if AAccepted then
  begin
    if Assigned(OnAccept) then
      OnAccept();
  end
  else if Assigned(OnReject) then
    OnReject();
end;

// Pause / resume, order and speed of the selected job; the list stays open.
function TDualPanelWindow.HandleJobListAction(const AControlId: string): Boolean;
var
  Sel: Integer;
  Lines: TArray<string>;
begin
  Result := True;
  Sel := FDialog.GetListSelectedIndex('jobs');
  if DialogCmdIs(AControlId, cDlgCmdPauseJob) then
    FJobs.TogglePauseByIndex(Sel)
  else if DialogCmdIs(AControlId, cDlgCmdJobUp) then
    Sel := FJobs.MoveJobByIndex(Sel, -1)
  else if DialogCmdIs(AControlId, cDlgCmdJobDown) then
    Sel := FJobs.MoveJobByIndex(Sel, 1)
  else if DialogCmdIs(AControlId, cDlgCmdJobSpeed) then
    FJobs.CycleSpeedByIndex(Sel)
  else
    Exit(False);
  Lines := FJobs.ListLines;
  if Length(Lines) = 0 then
    Lines := TArray<string>.Create('(no jobs)');
  FDialog.SetListItems('jobs', Lines, Sel);
end;

procedure TDualPanelWindow.RequestJobListCancel(AIndex: Integer; AAll: Boolean);
begin
  // The job list closes while the question is up; "Continue" reopens it.
  if AAll then
    RequestStopConfirm(T('ui.stop.all', 'Cancel all operations?'),
      procedure begin FJobs.CancelAll; end,
      procedure begin OpenJobList; end)
  else
    RequestStopConfirm(T('ui.stop.selected', 'Cancel the selected operation?'),
      procedure begin FJobs.CancelJobByIndex(AIndex); end,
      procedure begin OpenJobList; end);
end;

procedure TDualPanelWindow.HostRequestJobStop;
var
  Job: TPanelJobState;
begin
  // Already told to stop and waiting for the worker: nothing left to ask.
  if Assigned(FJobs) and FJobs.TryProgressDialogState(Job) and
     Assigned(Job.Cancel) and Job.Cancel.IsCancellationRequested then
    Exit;
  RequestStopConfirm(T('ui.stop.progress', 'Cancel the current operation?'),
    procedure
    begin
      // The worker stops at its next cancellation check; the progress dialog
      // does not wait for it. The job finishes out of sight, as a background job.
      FJobs.RequestCancel;
      FJobs.BackgroundJob;
    end,
    procedure begin SyncJobProgressDialog; end);
end;

procedure TDualPanelWindow.HostQueueAction(AAction: TQueueAction);
var
  Serial: Integer;
  Question: string;
begin
  case AAction of
    qaSleep:
      Question := T('ui.queue.sleep',
        'All jobs are done. The computer goes to sleep in 30 seconds. Do it now?');
    qaShutdown:
      Question := T('ui.queue.shutdown',
        'All jobs are done. The computer shuts down in 30 seconds. Do it now?');
    qaClose:
      Question := T('ui.queue.close',
        'All jobs are done. The program closes in 30 seconds. Do it now?');
  else
    Exit;
  end;
  Inc(FQueueConfirmSerial);
  Serial := FQueueConfirmSerial;
  RequestStopConfirm(Question,
    procedure
    begin
      FQueueConfirmSerial := 0;
      RunQueueAction(AAction);
    end,
    procedure
    begin
      FQueueConfirmSerial := 0;
    end);
  // No answer within the grace period counts as "yes".
  TThread.ForceQueue(nil,
    procedure
    begin
      if FAlive and (FQueueConfirmSerial = Serial) and (FDialogKind = hdkStopConfirm) and
         Assigned(FDialog) and FDialog.Visible then
        AnswerStopConfirm(True);
    end, 30000);
end;

procedure TDualPanelWindow.RunQueueAction(AAction: TQueueAction);
var
  Ok: Boolean;
begin
  Ok := True;
  case AAction of
    qaSleep: Ok := PlatformSuspendSystem;
    qaShutdown: Ok := PlatformShutdownSystem;
    qaClose:
      if Assigned(FOnQuitRequest) then
      begin
        FQuitUnasked := True;
        try
          FOnQuitRequest(Self);
        finally
          FQuitUnasked := False;
        end;
      end;
  end;
  if not Ok then
    FToast.Show(T('ui.queue.failed', 'The system did not accept the request.'), '', tkWarning);
end;

procedure TDualPanelWindow.HostSearchLimitReached;
begin
  ShowInfo(T('ui.search.title', 'Find'),
    T('ui.search.limit', 'Search stopped: the limit of %d results is reached. ' +
      'Narrow the mask or the folder.', [cFindMaxResults]));
end;

procedure TDualPanelWindow.HostSearchCloudOnly(ACount: Integer);
begin
  HostWarnJob(T('ui.search.cloudOnly',
    '%d cloud-only file(s): reading them for the text downloads them', [ACount]));
end;

procedure TDualPanelWindow.HostSearchBackgroundDone(AFound: Integer);
var
  Request: TNoticeRequest;
begin
  if not Assigned(FToast) then
    Exit;
  if AFound > 0 then
    Request := TNoticeRequest.Make(T('ui.toast.searchDone',
      'Search finished: %s found. Pick its job to open them'), IntToStr(AFound))
  else
    Request := TNoticeRequest.Make(T('ui.toast.searchNone',
      'Search finished: no files found'));
  // The end of a search nobody watches is shown even with toasts turned off.
  Request.Always := True;
  FToast.ShowRequest(Request);
end;

function TDualPanelWindow.HostOpenFindSession(var ASessionId: string;
  const ARoot, AMask: string; const AHits: TArray<TFindHit>): Boolean;
begin
  if (ASessionId = '') or not UpdateFindSession(ASessionId, ARoot, AMask, AHits) then
    ASessionId := RegisterFindSession(ARoot, AMask, AHits);
  NavigateActiveTo(MakeFindSessionUri(ASessionId));
  Result := True;
end;

procedure TDualPanelWindow.HostUpdateFindSession(const ASessionId, ARoot,
  AMask: string; const AHits: TArray<TFindHit>);
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Panel: TPanelState;
  Uri: string;
begin
  if not UpdateFindSession(ASessionId, ARoot, AMask, AHits) then
    Exit;
  Ws := ActiveWorkspace;
  for Side := Low(TPanelSide) to High(TPanelSide) do
  begin
    if Side = psLeft then
      Panel := Ws.State.LeftPanel
    else
      Panel := Ws.State.RightPanel;
    Uri := ActiveTab(Panel).CurrentURI;
    if IsFindUri(Uri) and (FindSessionIdFromUri(Uri) = ASessionId) then
      LoadSide(Side);
  end;
end;

function TDualPanelWindow.HostFindSessionShown(const ASessionId: string): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  I: Integer;
begin
  for I := 0 to High(FState.WorkspaceTabs) do
  begin
    Ws := FState.WorkspaceTabs[I];
    if Ws.Kind <> wkPanels then
      Continue;
    for Panel in [Ws.State.LeftPanel, Ws.State.RightPanel] do
      for Tab in Panel.Tabs do
        if IsFindUri(Tab.CurrentURI) and
           (FindSessionIdFromUri(Tab.CurrentURI) = ASessionId) then
          Exit(True);
  end;
  Result := False;
end;

procedure TDualPanelWindow.HostRequestSearchStop;
begin
  RequestStopConfirm(T('ui.stop.search', 'Stop the search?'),
    procedure begin FSearchUi.CancelSearch; end, nil);
end;

function TDualPanelWindow.HostCurrentFindSession: string;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Uri: string;
begin
  Ws := ActiveWorkspace;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  Uri := Tab.CurrentURI;
  if IsFindUri(Uri) then
    Result := FindSessionIdFromUri(Uri)
  else
    Result := '';
end;

// A search sent to the background takes its live results out of the panel:
// the tab goes back to the folder it was in before the results appeared.
procedure TDualPanelWindow.HostHideSearchResults;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Side: TPanelSide;
begin
  Ws := ActiveWorkspace;
  Side := Ws.State.ActiveSide;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  if not IsFindUri(Tab.CurrentURI) or (Tab.HistoryIndex <= 0) then
    Exit;
  Dec(Tab.HistoryIndex);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  NavigateSideTo(Side, Tab.History[Tab.HistoryIndex], False);
end;

procedure TDualPanelWindow.SyncJobProgressDialog;
begin
  JobUiSyncProgress(FDialog, FJobs, FDialogKind, FJobProgressRes,
    FSyncingJobProgress, DialogCommand);
end;

procedure TDualPanelWindow.FlushPendingJobAsk;
begin
  JobUiFlushPendingAsk(FDialog, FJobs, FJobAskDeferred);
end;

procedure TDualPanelWindow.OpenJobList;
var
  Lines: TArray<string>;
begin
  if Assigned(FDialog) and FDialog.Visible then
  begin
    if not CloseJobProgressForReplacement then
      Exit;
  end;
  if not Assigned(FJobs) then
    Exit;
  FDialogKind := hdkJobList;
  Lines := FJobs.ListLines;
  FDialog.Open(BuildJobListDialog(Lines, 0, Ord(FJobs.AfterQueue)), DialogCommand);
end;

function TDualPanelWindow.HostApplyFindResults(const ARoot, AMask: string;
  const AHits: TArray<TFindHit>; AUpdate: Boolean): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Panel: TPanelState;
  Tab: TTab;
  ActiveURI, Sid: string;
begin
  Ws := ActiveWorkspace;
  Side := Ws.State.ActiveSide;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  ActiveURI := Tab.CurrentURI;
  if IsFindUri(ActiveURI) and
     UpdateFindSession(FindSessionIdFromUri(ActiveURI), ARoot, AMask, AHits) then
  begin
    // A search still running only appends: the panel stays where it is.
    if AUpdate then
    begin
      LoadSide(Side);
      Exit(True);
    end;
    Tab.Title := FindSessionTitle(ActiveURI);
    Tab.CursorIndex := 0;
    Tab.ScrollOffset := 0;
    TabClearSelection(Tab);
    SetActiveTab(Panel, Tab);
    SetActivePanel(Ws, Panel);
    SaveActiveWorkspace(Ws);
    LoadSide(Side);
    Exit(True);
  end;
  Sid := RegisterFindSession(ARoot, AMask, AHits);
  NavigateActiveTo(MakeFindSessionUri(Sid));
  Result := True;
end;

function TDualPanelWindow.HostSearchBlocked: Boolean;
begin
  Result := (Assigned(FJobs) and FJobs.BlocksNewOperation) or
    (Assigned(FDialog) and FDialog.Visible);
end;

procedure TDualPanelWindow.HostPrepareSearchUi;
begin
  CloseFolderTree;
  if Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible then
    CloseDrivePopup;
  if Assigned(FMenus) and FMenus.UserMenuVisible then
    CloseUserMenu;
  if Assigned(FMenus) and FMenus.StubVisible then
    CloseStub;
  SetCmdFocused(False);
end;

function TDualPanelWindow.HostIsAlive: Boolean;
begin
  Result := FAlive;
end;

procedure TDualPanelWindow.HostMenuSortSelect(AColumn: TPanelSortColumn);
begin
  ApplySortMode(ActiveWorkspace.State.ActiveSide, AColumn);
end;

procedure TDualPanelWindow.HostMenuSortPluginSelect(AColumn: TPanelSortColumn;
  const APluginId: string);
begin
  ApplySortModePlugin(ActiveWorkspace.State.ActiveSide, AColumn, APluginId);
end;

procedure TDualPanelWindow.HostMenuSortPriorityToggle;
begin
  ToggleSortByPriority(ActiveWorkspace.State.ActiveSide);
end;

procedure TDualPanelWindow.HostMenuColumnModeSelect(AMode: TPanelColumnMode);
begin
  ApplyColumnMode(ActiveWorkspace.State.ActiveSide, AMode);
end;

procedure TDualPanelWindow.HostMenuColumnSetSelect(const AName: string);
var
  S: TColumnSet;
begin
  if not ColumnSetFind(AName, S) then
    Exit;
  ApplyColumnSet(ActiveWorkspace.State.ActiveSide, S);
end;

procedure TDualPanelWindow.ApplyColumnSet(ASide: TPanelSide; const ASet: TColumnSet);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Scheme: string;
  Ids, Known: TArray<string>;
  Col: TPluginColumn;
  Id: string;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  // The plugin columns of the set apply to the folder scheme it was saved for.
  Scheme := PluginColumnSchemeOf(ActiveTab(Panel).CurrentURI);
  if ColumnSetPluginIds(ASet, Scheme, Ids) then
  begin
    Known := nil;
    for Id in Ids do
      if TryFindPluginColumn(Scheme, Id, Col) then
      begin
        SetLength(Known, Length(Known) + 1);
        Known[High(Known)] := Id;
      end;
    SetSchemeColumnSelection(Scheme, Known);
  end;
  ApplyCustomColumns(ASide, ASet.Config);
  NotifyChanged;
end;

function TDualPanelWindow.OverlayDialogVisible: Boolean;
begin
  Result := Assigned(FDialog) and FDialog.Visible;
end;

function TDualPanelWindow.OverlaySearchActive: Boolean;
begin
  Result := Assigned(FSearchUi) and (FSearchUi.Phase <> spNone);
end;

function TDualPanelWindow.OverlayJobActive: Boolean;
begin
  Result := Assigned(FJobs) and FJobs.ShowsOverlay;
end;

function TDualPanelWindow.OverlayStubVisible: Boolean;
begin
  Result := Assigned(FMenus) and FMenus.StubVisible;
end;

function TDualPanelWindow.OverlayUserMenuVisible: Boolean;
begin
  Result := Assigned(FMenus) and FMenus.UserMenuVisible;
end;

function TDualPanelWindow.OverlaySortMenuVisible: Boolean;
begin
  Result := Assigned(FMenus) and FMenus.SortMenuVisible;
end;

function TDualPanelWindow.OverlayColumnModeMenuVisible: Boolean;
begin
  Result := Assigned(FMenus) and FMenus.ColumnModeMenuVisible;
end;

function TDualPanelWindow.OverlayDrivePopupVisible: Boolean;
begin
  Result := Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible;
end;

procedure TDualPanelWindow.HostLeftDirWatch;
begin
  HandleDirWatch(psLeft);
end;

procedure TDualPanelWindow.HostRightDirWatch;
begin
  HandleDirWatch(psRight);
end;

procedure TDualPanelWindow.HostNavigateSide(ASide: TPanelSide; const AURI: string);
begin
  NavigateSideTo(ASide, AURI, True, '', pnfPreserve);
end;

procedure TDualPanelWindow.HostTreeNavigate(ASide: TPanelSide; const AURI: string);
var
  Ws: TDualPanelWorkspaceTab;
  Active: TPanelSide;
begin
  // NavigateSideTo activates the side it moves; the other panel following
  // the tree cursor must leave the focus where it is.
  if FFolderTreeCtrl.Visible and not TreeOwnerActive then Exit;
  Active := ActiveWorkspace.State.ActiveSide;
  NavigateSideTo(ASide, AURI);
  Ws := ActiveWorkspace;
  if Ws.State.ActiveSide <> Active then
  begin
    Ws.State.ActiveSide := Active;
    SaveActiveWorkspace(Ws);
  end;
  NotifyChanged;
end;

procedure TDualPanelWindow.BindDialogControllers;
begin
  FColorCoding := TColorCodingDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog);
  FKeymapDlg := TKeymapDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog);
  FKeymapDlg.OnListClosed := HostKeymapListClosed;
  FFolderHotlist := TFolderHotlistDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog, HostTryGetHotlistUri, NavigateActiveTo,
    HostUnfocusCmd);
  FWorkspaceLibrary := TWorkspaceLibraryDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog, NavigateActiveTo, HostUnfocusCmd,
    HostWorkspaceEmptySave);
  FWorkspaceLibrary.OnFindAdded := ShowWorkspaceBeside;
  FSshConnections :=TSshConnectionsDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog, NavigateActiveTo, OpenSshTerminal,
    HostUnfocusCmd);
  FUserAssociations := TUserAssociationsDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog, HostUnfocusCmd);
  FUserMenuHost := TUserMenuDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, HostUserMenuContext,
    HostRunUserMenuCommand,
    procedure(ARoot: TUserMenuItem; const ATitle: string)
    begin
      if Assigned(FMenus) then
        FMenus.OpenUserMenu(ARoot, ATitle);
    end,
    procedure(ASelectIndex: Integer)
    begin
      if Assigned(FMenus) then
        FMenus.UserMenuItemsChanged(ASelectIndex);
    end,
    ActiveLocalPath);
  FFolderHistory := TFolderHistoryDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog, NavigateActiveTo);
  FCmdHistory := TCmdHistoryDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog, HostTryGetCmdHistory, HostApplyCmdHistory);
  FCmdHistory.OnRemove := RemoveCommandHistoryItem;
  FCmdHistory.OnClear := ClearCommandHistory;
  FFileHistory := TFileHistoryDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog, HostOpenHistoryFile, HostGotoHistoryFile);
  FPalette := TCommandPaletteDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog,
    function: TTopMenuController
    begin
      Result := FTopMenu;
    end);
  FPalette.OnAssignKey := HostAssignPaletteKey;
  FPalette.OnRunAction :=
    procedure(AAction: TKeymapAction)
    var
      Key: Word;
      KeyChar: Char;
    begin
      Key := 0;
      KeyChar := #0;
      case AAction of
        kaTopMenu: FTopMenu.ActivateMenu(FTopMenu.PanelCategory, False);
        kaPluginsMenu: FTopMenu.OpenPluginsMenu;
        kaToggleFullscreen:
          if Assigned(FOnToggleFullscreen) then
            FOnToggleFullscreen(Self);
        kaCommandPalette: OpenCommandPalette;
        kaReloadKeymap: ExecuteTopMenuAction(tmaOptReloadKeymap);
        kaZoomReset: ExecuteTopMenuAction(tmaOptResetZoom);
      else
        if not HandleKeymapActionPrimary(AAction, Key, KeyChar) then
          HandleKeymapActionFunctionKeys(AAction, Key, KeyChar);
      end;
    end;
  FPalette.OnOpenDrive :=
    procedure(const AUri: string)
    begin
      NavigateSideTo(ActiveWorkspace.State.ActiveSide, AUri);
    end;
  FPalette.OnSettingFields :=
    function: TArray<TSettingField>
    begin
      Result := FSettings.SettingFields(ActiveColumnsScheme, Assigned(FOnOpenUpdates));
    end;
  FPalette.OnOpenSetting :=
    procedure(const AFieldId: string)
    begin
      FSettings.OpenSettingField(AFieldId, OpenColumnsConfigDialog, OpenUpdates);
    end;
  FSettings := TSettingsDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog,
    ActiveLocalPath, HostOpenTerminal, HostSetConsoleProfile, HostGetConsoleProfile,
    HostShowShellStub,
    HostGetDisplaySettings, HostApplyDisplaySettings);
  FSettings.OnGetConsoleStartOnLaunch := HostGetConsoleStartOnLaunch;
  FSettings.OnSetConsoleStartOnLaunch := HostSetConsoleStartOnLaunch;
  FSettings.OnGetConsoleCwdToPanels := HostGetConsoleCwdToPanels;
  FSettings.OnSetConsoleCwdToPanels := HostSetConsoleCwdToPanels;
  FSettings.OnColumnsAccepted :=
    procedure(AConfig: TCustomColumnsConfig)
    var
      Ws: TDualPanelWorkspaceTab;
    begin
      Ws := ActiveWorkspace;
      if Ws.Kind = wkPanels then
        ApplyCustomColumns(Ws.State.ActiveSide, AConfig);
    end;
  FSettings.OnResetKeyHints :=
    procedure
    begin
      ResetKeyHints;
      FToast.Show(T('ui.toast.keyHintsReset', 'Key hints will be shown again'));
    end;
  FSettings.OnGetProgramsInTerminal :=
    function: Boolean
    begin
      Result := FProgramsInTerminal;
    end;
  FSettings.OnSetProgramsInTerminal :=
    procedure(AValue: Boolean)
    begin
      FProgramsInTerminal := AValue;
    end;
  FThemeDlg := TThemeDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    CloseTransientUiBeforeDialog, HostGetActiveThemeId, HostSelectTheme,
    HostPreviewTheme, HostShowShellStub);
  FSettings.OnGetMarkdown :=
    function: TMdColorSet
    begin
      Result := FThemeDlg.ActiveMarkdownSet;
    end;
  FSettings.OnSaveMarkdown :=
    procedure(AInitial, AEdited: TMdColorSet)
    begin
      FThemeDlg.SaveMarkdown(AInitial, AEdited);
    end;
  FColorCoding.OnSave :=
    procedure(AGroups: TArray<TColorCodingGroup>)
    begin
      FThemeDlg.SaveColoring(AGroups);
      ResortPanelsByPriority;
    end;
  FFileOps := TFileOpDialogController.Create(FDialog,
    DialogCommand, HostSetDialogKind, NotifyChanged, CanStartOperation,
    HostUnfocusCmd, HostActivePanelUri, HostInPanelsWorkspace,
    HostShowShellStub, HostLastSelectMask, HostSelectFolders, HostTryGetCursorItem,
    HostRememberStubUri, ConfirmMkDir, ConfirmNewFile, ConfirmRename,
    ConfirmCopyInPlace, ApplySelectMask, ConfirmCreateLink, ApplySetAttributes);
  FFileOps.OnSystemProperties := HostSystemProperties;
  FFileOps.OnGetLinkFolderUri := LinkFolderUri;
  FFileOps.OnConfirmEditLink := ConfirmEditLink;
end;

procedure TDualPanelWindow.BindRuntimeControllers;
begin
  FCmdLineMgr := TDualPanelCmdLineManager.Create(HostCmdLineSubmit, NotifyChanged);
  FCmdLineMgr.OnGetNames := HostCmdLineNames;
  FCompare := TDualPanelCompare.Create(TCompareWindowHost.Create(Self));
  FPluginMgr := TDualPanelPluginManager.Create(TPluginManagerHost.Create(Self));
  FCommands := TDualPanelCommandRun.Create(TCommandWindowHost.Create(Self));
  FSearch := TDualPanelQuickSearch.Create(TQuickSearchHost.Create(Self));
  FCmdLineMgr.OnGetBaseDir := ActiveLocalPath;
  FCmdLineMgr.OnOpenHistoryPopup := OpenCmdHistoryPopup;
  FCmdLineMgr.OnSuggestHistory := ShowCmdHistorySuggestions;
  ClearPendingSelect;
  FPendingSelectSide := psLeft;
  FSelHelper := TDualPanelSelectionHelper.Create;
  FConsoleMode := False;
  FTerminalCloseOnExit := True;
  FAutoSyncConsoleCwd := False;
  FCursorVisible := True;
  FFolderSizeMgr := TFolderSizeCalculationManager.Create(
    HostFolderSizeProgress, NotifyChanged);
  FDrivePopupCtrl := TDrivePopupController.Create(Theme, Invalidate,
    HostPanelBounds, HostPanelPath, HostPanelDriveDirs, HostNavigateSide);
  FDrivePopupCtrl.OnAttributes := HostDriveAttributes;
  FDrivePopupCtrl.OnResolveDrive := HostResolveDriveTarget;
  FDrivePopupCtrl.OnDisconnect := HostDriveDisconnect;
  FHistoryPopupCtrl := THistoryPopupController.Create(Theme, Invalidate,
    HostPanelBounds);
  // NotifyChanged, not Invalidate: listings land from a background thread
  // with no key press to repaint the screen after them.
  FFolderTreeCtrl := TFolderTreeController.Create(Theme, TreeChanged,
    HostPanelBounds, HostPanelPath, HostTreeNavigate);
  FJobs := TPanelJobList.Create(Theme, FVfs, NotifyChanged,
    HostOpenJobConfirm, HostOpenOverwriteAsk, HostOpenDeleteError,
    HostOpenIOErrorAsk, HostJobFinished, HostReloadJobPanels, HostClearJobSelection,
    HostJobUiClosed, PauseDirWatchesForJob);
  FJobs.SetElevatedVfs(FElevatedIntf);
  FJobAskDeferred := False;
  FJobs.OnStopRequest := HostRequestJobStop;
  FJobs.OnQueueAction := HostQueueAction;
  FJobs.OnSourceRefresh :=
    procedure(AOrigin: string)
    var
      Side: TPanelSide;
      M: IPanelModel;
    begin
      for Side := Low(TPanelSide) to High(TPanelSide) do
      begin
        M := ModelForSide(Side);
        if Assigned(M) and PanelFoldersAreSame(M.GetURI, AOrigin) then
          HandleDirWatch(Side);
      end;
    end;
  FJobDialogs := TJobDialogController.Create(FDialog, FJobs, DialogCommand,
    HostSetDialogKind);
  FJobDialogs.OnPackSecurity := HostPackSecurity;
  FDialog.OnValueChanged := HostDialogValueChanged;
  FJobDialogs.OnReject := HostRejectJob;
  FJobDialogs.OnWarn := HostWarnJob;
  FSearchUi := TSearchController.Create(Theme, NotifyChanged, GotoFileLocation,
    HostApplyFindResults, FlushDirWatchPending);
  FSearchUi.OnStopRequest := HostRequestSearchStop;
  FSearchUi.OnLimitReached := HostSearchLimitReached;
  FSearchUi.OnCloudOnly := HostSearchCloudOnly;
  FSearchUi.OnBackgroundDone := HostSearchBackgroundDone;
  FSearchUi.OnHideResults := HostHideSearchResults;
  FSearchUi.OnOpenSession := HostOpenFindSession;
  FSearchUi.OnUpdateSession := HostUpdateFindSession;
  FSearchUi.OnSessionShown := HostFindSessionShown;
  FSearchUi.OnCurrentSession := HostCurrentFindSession;
  FSearchDlg := TSearchDialogController.Create(FDialog, FSearchUi, DialogCommand,
    HostSetDialogKind, HostSearchBlocked, HostPrepareSearchUi,
    HostActivePanelUri, NotifyChanged);
  FModalInputHost.HandleSearchEdit := FSearchDlg.HandleEditInput;
  FDirSync := TDirSyncDialogController.Create(FDialog, FJobs, DialogCommand,
    HostSetDialogKind, CloseTransientUiBeforeDialog, HostShowShellStub,
    CloseStub, NotifyChanged, HostIsAlive);
  FDirSync.OnShowExtras := ShowPathsInTmpPanel;
  FModalInputHost.HandleDirSyncList := FDirSync.HandleListInput;
  FMenus := TMenuStubController.Create(Theme, NotifyChanged,
    HostUserMenuAction, HostPanelBounds, KeymapActiveSide);
  FMenus.SetOnSortSelect(HostMenuSortSelect);
  FMenus.SetOnSortPluginSelect(HostMenuSortPluginSelect);
  FMenus.SetOnSortPriorityToggle(HostMenuSortPriorityToggle);
  FMenus.SetOnColumnModeSelect(HostMenuColumnModeSelect);
  FMenus.SetOnColumnSetSelect(HostMenuColumnSetSelect);
  FMenus.SetOnSettings(OpenColumnsConfigDialog);
  FInputOverlays := [
    TInputOverlayEntry.Make(OverlayStubVisible, HandleStubInput),
    TInputOverlayEntry.Make(OverlayDialogVisible, HandleModalDialogInput),
    TInputOverlayEntry.Make(OverlaySearchActive, HandleSearchInput),
    TInputOverlayEntry.Make(OverlayJobActive, HandleJobInput),
    TInputOverlayEntry.Make(OverlayUserMenuVisible, HandleUserMenuInput),
    TInputOverlayEntry.Make(OverlaySortMenuVisible, HandleSortMenuInput),
    TInputOverlayEntry.Make(OverlayColumnModeMenuVisible, HandleColumnModeMenuInput),
    TInputOverlayEntry.Make(OverlayDrivePopupVisible, HandleDrivePopupInput),
    TInputOverlayEntry.Make(OverlayFolderTreeVisible, HandleFolderTreeInput)
  ];
  FTopMenu := TTopMenuController.Create(Theme, Invalidate, ExecuteTopMenuAction);
  FTopMenu.OnIsRightPanelActive :=
    function: Boolean
    begin
      Result := ActiveWorkspace.State.ActiveSide = psRight;
    end;
  FTopMenu.OnIsActionChecked :=
    function(AAction: TTopMenuAction): Boolean
    begin
      Result := (AAction = tmaEditToggleMarks) and TopMenuActionIsEnabled(AAction) and
        ActiveDocument.ShowMarks;
    end;
  FTopMenu.OnIsActionEnabled :=
    function(AAction: TTopMenuAction): Boolean
    begin
      Result := TopMenuActionIsEnabled(AAction);
    end;
  FTopMenu.OnIsActionVisible :=
    function(AAction: TTopMenuAction): Boolean
    begin
      Result := TopMenuActionVisible(AAction, TopMenuContext);
    end;
  SetPluginContextProvider(
    function: TPluginContext
    begin
      Result := Default(TPluginContext);
      case ActiveWorkspace.Kind of
        wkDocument:
          Result.Panel := cPluginPanelEditor;
        wkTerminal:
          Result.Panel := cPluginPanelTerminal;
      else
        Result.Uri := ActiveFolderUri;
        Result.Panel := PluginPanelOfUri(Result.Uri);
      end;
    end);
  MenuRegistry.AttachController(FTopMenu);
end;

procedure TDualPanelWindow.SeedDefaultWorkspaces;
var
  Ws: TDualPanelWorkspaceTab;
  Home, Docs, Proj: string;
begin
  Home := HomeUri;
  Docs := DocumentsUri;
  Proj := ProjectsUri;

  Ws.Id := 1;
  Ws.Title := T('ui.workspace.home', 'Home');
  Ws.Kind := wkPanels;
  Ws.DocURI := '';
  Ws.ViewOnly := False;
  Ws.OriginWorkspaceId := 0;
  Ws.State.LeftPanel := MakePanelState([Home, Docs]);
  Ws.State.RightPanel := MakePanelState([Proj, Home]);
  Ws.State.ActiveSide := psLeft;
  Ws.State.LeftVisible := True;
  Ws.State.RightVisible := True;

  SetLength(FState.WorkspaceTabs, 2);
  FState.WorkspaceTabs[0] := Ws;
  FState.ActiveWorkspaceIndex := 0;

  Ws.Id := 2;
  Ws.Title := T('ui.workspace.work', 'Work');
  Ws.Kind := wkPanels;
  Ws.DocURI := '';
  Ws.ViewOnly := False;
  Ws.OriginWorkspaceId := 0;
  Ws.State.LeftPanel := MakePanelState([Proj]);
  Ws.State.RightPanel := MakePanelState([Docs]);
  Ws.State.ActiveSide := psRight;
  Ws.State.LeftVisible := True;
  Ws.State.RightVisible := True;
  FState.WorkspaceTabs[1] := Ws;
end;

procedure TDualPanelWindow.CmdLineStripColors(out AFg, ABg: TAlphaColor);
begin
  // FAR-style prompt: always light text on black, independent of the
  // panel palette (pcpInfoStrip follows WindowBg, which is blue/grey/etc.).
  AFg := cCmdFg;
  ABg := cCmdBg;
end;

procedure TDualPanelWindow.CmdLineFocusAccent(out AFg, ABg: TAlphaColor);
begin
  if Assigned(Theme) then
    Theme.ResolveDialogRowColors(True, AFg, ABg)
  else
  begin
    AFg := cCursorFg;
    ABg := cCursorBg;
  end;
end;

procedure TDualPanelWindow.DrawHostDialog(AWidth, AHeight: Integer);
begin
  FDialog.Draw(Buffer, AWidth, AHeight);
end;

procedure TDualPanelWindow.DrawHostSubmenu(AWidth: Integer);
begin
  FTopMenu.DrawSubmenu(Buffer, AWidth);
end;

function TDualPanelWindow.ClickOverlaySnapshot: TClickOverlaySnapshot;
begin
  Result := Default(TClickOverlaySnapshot);
  Result.WorkspaceKind := ActiveWorkspace.Kind;
  Result.DialogVisible := Assigned(FDialog) and FDialog.Visible;
  Result.DialogKind := FDialogKind;
  Result.AreaWidth := Area.Width;
  Result.AreaHeight := Area.Height;
  Result.ConsoleMode := FConsoleMode;
  Result.CmdFocused := CmdFocused;
  Result.TopMenuAssigned := Assigned(FTopMenu);
  Result.TopMenuActive := Assigned(FTopMenu) and FTopMenu.Active;
  if Assigned(FSearchUi) then
    Result.SearchPhase := FSearchUi.Phase
  else
    Result.SearchPhase := spNone;
  Result.StubVisible := Assigned(FMenus) and FMenus.StubVisible;
  Result.UserMenuVisible := Assigned(FMenus) and FMenus.UserMenuVisible;
  Result.SortMenuVisible := Assigned(FMenus) and FMenus.SortMenuVisible;
  Result.ColumnModeMenuVisible := Assigned(FMenus) and FMenus.ColumnModeMenuVisible;
  Result.DrivePopupVisible := Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible;
  Result.FolderTreeVisible := FolderTreeShown;
  if Assigned(FJobs) then
  begin
    Result.JobsPhase := FJobs.Phase;
    Result.JobsKind := FJobs.Kind;
    Result.JobsShowsOverlay := FJobs.ShowsOverlay;
  end
  else
  begin
    Result.JobsPhase := pjpNone;
    Result.JobsKind := pjkNone;
    Result.JobsShowsOverlay := False;
  end;
end;

function TDualPanelWindow.ClickHandleTopMenu(ACol, ARow: Integer): Boolean;
begin
  // First open of the menu is when plugin menu items have to exist.
  if Assigned(FTopMenu) and not FTopMenu.Active then
    HostEnsureAllPlugins;
  Result := FTopMenu.HandleClick(ACol, ARow);
end;

function TDualPanelWindow.ClickHandleDocument(ACol, ARow: Integer;
  AShift: TShiftState): Boolean;
var
  Doc: TEditorWindow;
begin
  Doc := ActiveDocument;
  if Assigned(Doc) then
    Result := Doc.HandleClick(ACol, ARow, AShift)
  else
    Result := True;
end;

function TDualPanelWindow.ClickHandleTerminal(ACol, ARow: Integer;
  AShift: TShiftState): Boolean;
var
  Term: TTerminalWorkspaceWindow;
begin
  Term := ActiveTerminal;
  if Assigned(Term) then
    Result := Term.HandleClick(ACol, ARow, AShift)
  else
    Result := True;
end;

function TDualPanelWindow.ClickHandleDialog(ACol, ARow: Integer; AShift: TShiftState): Boolean;
begin
  Result := FDialog.HandleClick(ACol, ARow, AShift);
end;

procedure TDualPanelWindow.ClickLayoutSearch(AWidth, AHeight: Integer);
begin
  FSearchUi.LayoutSearchUi(AWidth, AHeight);
end;

function TDualPanelWindow.ClickSearchBounds: TRectI;
begin
  Result := FSearchUi.Bounds;
end;

procedure TDualPanelWindow.ClickLayoutJob(AWidth, AHeight: Integer);
begin
  FJobs.LayoutJobPopup(AWidth, AHeight);
end;

function TDualPanelWindow.ClickJobBounds: TRectI;
begin
  Result := FJobs.Bounds;
end;

procedure TDualPanelWindow.ClickCancelOverwrite;
begin
  FJobs.ResolveOverwriteAsk(jcaCancel, False);
end;

procedure TDualPanelWindow.ClickCancelDelete;
begin
  FJobs.ResolveDeleteAsk(jdaCancel);
end;

procedure TDualPanelWindow.ClickCancelIOError;
begin
  FJobs.ResolveIOErrorAsk(jioCancel);
end;

procedure TDualPanelWindow.ActivateSide(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Ws.State.ActiveSide := ASide;
  SaveActiveWorkspace(Ws);
end;

procedure TDualPanelWindow.ClosePanelTabOnSide(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  ClosePanelTab(ASide, Panel.ActiveTabIndex);
end;

procedure TDualPanelWindow.TogglePanelConsoleMode;
begin
  // Same FAR Ctrl+O path as the keymap: MainForm.ShowConsoleMode paints
  // TConsoleWindow over Dual Panel. Flipping FConsoleMode alone only
  // blanks DrawContent (dckConsole = F-keys + status) - a black screen.
  KeymapToggleConsole;
end;

procedure TDualPanelWindow.ReloadKeymapProfile;
begin
  ReloadKeymap('');
  NotifyChanged;
end;

procedure TDualPanelWindow.ReloadMenuStructure;
begin
  if Assigned(FTopMenu) then
    FTopMenu.BuildMenuStructure;
  NotifyChanged;
end;

procedure TDualPanelWindow.EditGotoLine;
begin
  if ActiveDocument <> nil then
    ActiveDocument.OpenGotoDialog;
end;

procedure TDualPanelWindow.EditFind;
begin
  if ActiveDocument <> nil then
    ActiveDocument.OpenFindDialog;
end;

procedure TDualPanelWindow.EditFindReplace;
begin
  if ActiveDocument <> nil then
    ActiveDocument.OpenReplaceDialog;
end;

procedure TDualPanelWindow.EditEncoding;
begin
  if ActiveDocument <> nil then
    ActiveDocument.OpenEncodingDialog;
end;

procedure TDualPanelWindow.EditUndo;
begin
  if ActiveDocument <> nil then
    ActiveDocument.UndoEdit;
end;

procedure TDualPanelWindow.EditRedo;
begin
  if ActiveDocument <> nil then
    ActiveDocument.RedoEdit;
end;

procedure TDualPanelWindow.EditSortLines;
begin
  if ActiveDocument <> nil then
    ActiveDocument.SortLines(True);
end;

procedure TDualPanelWindow.EditSortLinesDesc;
begin
  if ActiveDocument <> nil then
    ActiveDocument.SortLines(False);
end;

procedure TDualPanelWindow.EditUniqueLines;
begin
  if ActiveDocument <> nil then
    ActiveDocument.UniqueLines;
end;

procedure TDualPanelWindow.EditReflow;
begin
  if ActiveDocument <> nil then
    ActiveDocument.OpenReflowDialog;
end;

procedure TDualPanelWindow.EditShiftRight;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ShiftLines(True);
end;

procedure TDualPanelWindow.EditShiftLeft;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ShiftLines(False);
end;

procedure TDualPanelWindow.EditBookmarkToggle;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ToggleBookmark;
end;

procedure TDualPanelWindow.EditBookmarkNext;
begin
  if ActiveDocument <> nil then
    ActiveDocument.GotoBookmark(True);
end;

procedure TDualPanelWindow.EditBookmarkPrev;
begin
  if ActiveDocument <> nil then
    ActiveDocument.GotoBookmark(False);
end;

procedure TDualPanelWindow.EditBookmarkList;
begin
  if ActiveDocument <> nil then
    ActiveDocument.OpenBookmarkList;
end;

procedure TDualPanelWindow.EditAutoIndent;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ToggleAutoIndent;
end;

procedure TDualPanelWindow.EditChangeCase;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ChangeCase;
end;

procedure TDualPanelWindow.EditAlignLeft;
begin
  if ActiveDocument <> nil then
    ActiveDocument.AlignLines(amLeft);
end;

procedure TDualPanelWindow.EditAlignCenter;
begin
  if ActiveDocument <> nil then
    ActiveDocument.AlignLines(amCenter);
end;

procedure TDualPanelWindow.EditAlignRight;
begin
  if ActiveDocument <> nil then
    ActiveDocument.AlignLines(amRight);
end;

procedure TDualPanelWindow.EditSoftWrap;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ToggleSoftWrap;
end;

procedure TDualPanelWindow.EditAutoWrap;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ToggleAutoWrap;
end;

procedure TDualPanelWindow.EditIncSearch;
begin
  if ActiveDocument <> nil then
    ActiveDocument.StartIncSearch;
end;

procedure TDualPanelWindow.EditDrawLines;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ToggleDrawLines;
end;

procedure TDualPanelWindow.EditToggleMarks;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ToggleMarks;
end;

procedure TDualPanelWindow.EditHexToggle;
begin
  if ActiveDocument <> nil then
    ActiveDocument.ToggleHexMode;
end;

procedure TDualPanelWindow.ClipboardCopyFiles(ACut: Boolean);
var
  Uris, Paths: TArray<string>;
  Name: string;
begin
  Uris := CollectActiveSources;
  if Length(Uris) = 0 then
  begin
    FToast.Show(T('ui.toast.nothingToCopy', 'Nothing to copy'), '', tkWarning);
    Exit;
  end;
  Paths := FileUrisToLocalPaths(Uris);
  FFileClipUris := Uris;
  FFileClipOrigin := HostActivePanelUri;
  FFileClipCut := ACut;
  ClipboardSetPanelItems(Paths, Uris, ACut);
  FFileClipSeq := PlatformClipboardSequence;
  if Length(Uris) > 1 then
  begin
    if ACut then
      FToast.Show(T('ui.toast.cutItems',
        'Cut to the clipboard: %d items (Ctrl+V moves them)', [Length(Uris)]))
    else
      FToast.Show(T('ui.toast.copiedItems',
        'Copied to the clipboard: %d items', [Length(Uris)]));
    Exit;
  end;
  Name := '';
  if (Length(Paths) > 0) and (Paths[0] <> '') then
    Name := PathLastSegment(Paths[0]);
  if Name = '' then
    Name := PathLastSegment(Uris[0]);
  if ACut then
    FToast.Show(T('ui.toast.cutItem', '"%s" cut to the clipboard (Ctrl+V moves it)'), Name)
  else
    FToast.Show(T('ui.toast.copiedItem', '"%s" copied to the clipboard'), Name);
end;

function TDualPanelWindow.FileClipStillOurs: Boolean;
begin
  Result := (Length(FFileClipUris) > 0) and
    (PlatformClipboardSequence = FFileClipSeq);
end;

procedure TDualPanelWindow.ClipboardPasteFiles;
var
  Ws: TDualPanelWorkspaceTab;
  DestURI, Reason, Name: string;
  Paths, Uris: TArray<string>;
  Cut: Boolean;
  Kind: TPanelJobKind;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  DestURI := ActiveTab(ActivePanel(Ws)).CurrentURI;
  Cut := False;
  if not ClipboardGetPanelItems(Paths, Uris, Cut) then
  begin
    if not FileClipStillOurs then
      Exit;
    Uris := FFileClipUris;
    Cut := FFileClipCut;
  end
  else if Length(Uris) = 0 then
    Uris := LocalPathsToFileUris(Paths);
  if Length(Uris) = 0 then
    Exit;
  if Cut then
    Kind := pjkMove
  else
    Kind := pjkCopy;
  Reason := JobDestRejectedReason(Kind, DestURI);
  if Reason <> '' then
  begin
    OpenStub(skShellInfo, JobDestFailTitle(Kind),
      'Current panel must be a local folder');
    Exit;
  end;
  // One item pasted into its own folder is a copy under a new name. The
  // folder dialog refuses that folder; the name dialog is the one Shift+F5 uses.
  if (not Cut) and (Length(Uris) = 1) and PasteWantsCopyInPlace(Uris[0], DestURI) and
     Assigned(FFileOps) then
  begin
    Name := PathLastSegment(FileUriToPath(Uris[0]));
    if Name = '' then
      Name := PathLastSegment(Uris[0]);
    FFileOps.BeginCopyInPlaceOf(Name, Uris[0]);
    Exit;
  end;
  if FileClipStillOurs then
    BeginTransferJob(Uris, DestURI, Kind, FFileClipOrigin)
  else
    BeginTransferJob(Uris, DestURI, Kind);
  if Cut then
  begin
    ClipboardClearPanelItems;
    SetLength(FFileClipUris, 0);
    FFileClipCut := False;
    FFileClipSeq := PlatformClipboardSequence;
  end;
end;

procedure TDualPanelWindow.EditCopy;
var
  Kind: TWorkspaceKind;
begin
  if CmdFocused then
  begin
    if Assigned(FCmdLineMgr) then
      FCmdLineMgr.CopyToClipboard;
    Exit;
  end;
  Kind := ActiveWorkspace.Kind;
  case Kind of
    wkPanels:
      ClipboardCopyFiles(False);
    wkDocument:
      if ActiveDocument <> nil then
        ActiveDocument.CopySelectionOrLine;
    wkTerminal:
      ;
  end;
end;

procedure TDualPanelWindow.EditCut;
var
  Kind: TWorkspaceKind;
begin
  if CmdFocused then
  begin
    if Assigned(FCmdLineMgr) then
      FCmdLineMgr.CutToClipboard;
    Exit;
  end;
  Kind := ActiveWorkspace.Kind;
  case Kind of
    wkPanels:
      ClipboardCopyFiles(True);
    wkDocument:
      if ActiveDocument <> nil then
        ActiveDocument.CutSelectionOrLine;
    wkTerminal:
      ;
  end;
end;

procedure TDualPanelWindow.EditPaste;
var
  Kind: TWorkspaceKind;
begin
  if CmdFocused then
  begin
    if Assigned(FCmdLineMgr) then
      FCmdLineMgr.PasteFromClipboard;
    Exit;
  end;
  Kind := ActiveWorkspace.Kind;
  case Kind of
    wkPanels:
      if ClipboardHasPanelItems or FileClipStillOurs then
        ClipboardPasteFiles
      else
        TryPasteClipboardToCmdLine;
    wkDocument:
      if ActiveDocument <> nil then
        ActiveDocument.PasteText;
    wkTerminal:
      ;
  end;
end;

function TDualPanelWindow.TopMenuContext: TTopMenuEnableContext;
var
  Ctx: TTopMenuEnableContext;
  Doc: TEditorWindow;
  Uri: string;
begin
  Ctx := Default(TTopMenuEnableContext);
  Doc := ActiveDocument;
  Ctx.Kind := ActiveWorkspace.Kind;
  Ctx.DocReady := Assigned(Doc) and Doc.MenuDocReady;
  Ctx.CanEdit := Assigned(Doc) and Doc.MenuCanEdit;
  Ctx.TextMode := Assigned(Doc) and not Doc.HexMode and not Doc.MarkdownMode;
  Ctx.HexBinaryLocked := Assigned(Doc) and Doc.MenuHexBinaryLocked;
  Ctx.CanUndo := Assigned(Doc) and Doc.MenuCanUndo;
  Ctx.CanRedo := Assigned(Doc) and Doc.MenuCanRedo;
  Ctx.CmdFocused := CmdFocused;
  if Ctx.Kind = wkPanels then
  begin
    Uri := ActiveFolderUri;
    Ctx.Panel := PluginPanelOfUri(Uri);
    Ctx.InRecycleBin := IsRecycleBinUri(Uri);
    Ctx.SlotBlanked :=
      function(AKey: Word; AShift: TShiftState): Boolean
      begin
        Result := PluginChrome.IsSchemeKeyDisabled(Uri, AKey, AShift);
      end;
  end;
  Result := Ctx;
end;

function TDualPanelWindow.TopMenuActionIsEnabled(AAction: TTopMenuAction): Boolean;
begin
  Result := TopMenuActionEnabled(AAction, TopMenuContext);
end;

function TDualPanelWindow.MakePanelState(const AUris: array of string): TPanelState;
var
  I: Integer;
begin
  Result.ActiveTabIndex := 0;
  SetLength(Result.Tabs, Length(AUris));
  ClearPanelDriveDirs(Result.DriveDirs);
  Result.ColumnMode := pcmFull;
  Result.CustomColumns := DefaultCustomColumnsConfig;
  Result.SortColumn := pscNone;
  Result.SortDescending := False;
  Result.SortByPriority := False;
  Result.GroupBy := pgbNone;
  Result.ViewKind := pvkFiles;
  Result.ShowHiddenFiles := True;
  for I := 0 to High(AUris) do
  begin
    Result.Tabs[I] := MakeTab(FNextTabId, FileUriTitle(AUris[I]), AUris[I]);
    Inc(FNextTabId);
  end;
  SeedPanelDriveDirs(Result);
end;

procedure TDualPanelWindow.NotifyChanged;
begin
  // A background search lives only while its results are on a panel.
  if Assigned(FSearchUi) then
    FSearchUi.SweepBackgrounds;
  SyncJobProgressDialog;
  Invalidate;
  if Assigned(FOnContentChanged) then
    FOnContentChanged(Self);
  SyncSurfacePanel;
  PublishPanelEvents;
  ShowSituationHint;
end;

function TDualPanelWindow.ShowKeyHint(ASituation: THintSituation): Boolean;
var
  Text: string;
begin
  Result := False;
  if not Assigned(FKeyHints) then
    Exit;
  Text := FKeyHints.Take(ASituation, ActiveKeymap);
  if Text = '' then
    Exit;
  ShowToastHint(Text);
  Result := True;
end;

procedure TDualPanelWindow.ShowToastHint(const AText: string);
var
  Request: TNoticeRequest;
  Line1, Line2: string;
begin
  // A hint longer than the window is wide goes onto two lines, not off the edge.
  WrapKeyHint(AText, ToastMaxTextLen(Area.Width), Line1, Line2);
  Request := TNoticeRequest.Make(Line1);
  Request.Hint := Line2;
  Request.DurationMs := 6000;
  FToast.ShowRequest(Request);
end;

function TDualPanelWindow.CurrentHintSituations: THintSituations;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Doc: TEditorWindow;
  I, PanelWorkspaces, RowCount: Integer;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  ArchiveFile: Boolean;
  CmdLineFocused: Boolean;
begin
  Result := [];
  if Assigned(FTopMenu) and FTopMenu.Active then
    Include(Result, hsMenu);
  // A viewer or terminal tab has its own hint; this one is for a second
  // workspace of panels.
  PanelWorkspaces := 0;
  for I := 0 to High(FState.WorkspaceTabs) do
    if FState.WorkspaceTabs[I].Kind = wkPanels then
      Inc(PanelWorkspaces);
  if PanelWorkspaces > 1 then
    Include(Result, hsWorkspaces);
  if Assigned(FJobs) and FJobs.HasBusyJob then
    Include(Result, hsJobs);
  Ws := ActiveWorkspace;
  case Ws.Kind of
    wkDocument:
      begin
        Doc := ActiveDocument;
        Result := Result + DocumentHintSituations(
          Assigned(Doc) and Doc.MenuDocReady,
          Assigned(Doc) and Doc.HexMode,
          Assigned(Doc) and Doc.MarkdownMode,
          Assigned(Doc) and Doc.ViewOnly,
          Assigned(Doc) and Doc.HasSelection);
      end;
    wkTerminal:
      Include(Result, hsTerminal);
    wkPanels:
      if FConsoleMode then
        Include(Result, hsConsole)
      else
      begin
        Panel := ActivePanel(Ws);
        CmdLineFocused := Assigned(FCmdLineMgr) and FCmdLineMgr.Focused and
          (Trim(FCmdLineMgr.Text) <> '');
        RowCount := 0;
        ArchiveFile := False;
        if GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
        begin
          RowCount := Length(Rows);
          ArchiveFile := Row.IsArchive and (not Row.IsDirectory) and
            (not Row.IsParent);
        end;
        Result := Result + PanelSurfaceHintSituations(
          HintSituationOfUri(ActiveTab(Panel).CurrentURI),
          CmdLineFocused,
          Length(ActiveTab(Panel).SelectedURIs),
          Length(ActiveTab(Panel).History),
          RowCount,
          ArchiveFile,
          (Ws.State.LeftPanel.ViewKind = pvkQuickView) or
            (Ws.State.RightPanel.ViewKind = pvkQuickView),
          (Ws.State.LeftPanel.ViewKind = pvkInfo) or
            (Ws.State.RightPanel.ViewKind = pvkInfo),
          Length(Panel.Tabs) > 1,
          ActiveTab(Ws.State.LeftPanel).CurrentURI,
          ActiveTab(Ws.State.RightPanel).CurrentURI);
      end;
  end;
end;

procedure TDualPanelWindow.ShowSituationHint;
var
  Active, Fresh: THintSituations;
  Starting, Shown: Boolean;
  Tip: string;
begin
  if not Assigned(FKeyHints) or not Assigned(FToast) then
    Exit;
  Active := CurrentHintSituations;
  Starting := not FHintStarted;
  if not FHintStarted then
  begin
    FHintStarted := True;
    FHintActive := SessionRestoredHintSituations(Active);
  end;
  Fresh := Active - FHintActive;
  FHintActive := Active;
  Shown := OfferFreshHint(Fresh, ShowKeyHint);
  // The run's feature tip comes with the first look, unless a hint for the
  // state the program starts in took the toast.
  if Starting and not Shown and Assigned(FFeatureTips) then
  begin
    Tip := FFeatureTips.NextTip(ActiveKeymap);
    if Tip <> '' then
      ShowToastHint(Tip);
  end;
end;

procedure TDualPanelWindow.ModelInvalidated(AWindowId: Integer);
var
  M: IPanelModel;
  BothModelsIdle, ApplyNow: Boolean;
  Sides: TArray<TPanelSide>;
  Side: TPanelSide;
begin
  if not FAlive then
    Exit;
  // Side-scoped invalidate (PANEL_PLUGIN WindowId): left=1, right=2.
  Sides := PanelSidesForWindowId(AWindowId);
  if Length(Sides) = 1 then
  begin
    FPlainTotals[Sides[0]].Valid := False;
    FSelTotals[Sides[0]].Valid := False;
  end
  else
    InvalidatePlainTotals;
  for Side in Sides do
    RestoreTabCursorSide(Side);
  // Wait for the target side's list to finish - Open() first notifies with
  // LoadingRows, and applying then would clear FPendingSelectName too early.
  // The other panel finishing its list is not evidence this name is missing.
  // If the name is already on screen, land on it now.
  M := ModelForSide(FPendingSelectSide);
  ApplyNow := False;
  for Side in Sides do
    if Side = FPendingSelectSide then
      ApplyNow := True;
  if ModelInvalidatedShouldApplyPending(FPendingSelectName, Assigned(M),
    Assigned(M) and M.IsLoading) then
  begin
    if not ApplyNow then
      ApplyNow := PendingSelectMatchIndex(RowsForSide(FPendingSelectSide),
        FPendingSelectName) >= 0;
    if ApplyNow then
      ApplyPendingSelect(FPendingSelectSide, RowsForSide(FPendingSelectSide));
  end
  else if FPendingSelectName = '' then
  begin
    // After delete/move CursorIndex may be past EOF - without clamp the
    // cursor highlight disappears (no row matches Idx = CursorIndex).
    for Side in Sides do
    begin
      M := ModelForSide(Side);
      if Assigned(M) and not M.IsLoading then
        ClampCursorSide(Side);
    end;
  end;
  // A deferred watch may have arrived while a list load was in flight.
  BothModelsIdle := Assigned(FLeftModel) and not FLeftModel.IsLoading and
    Assigned(FRightModel) and not FRightModel.IsLoading;
  if ModelInvalidatedShouldFlushWatch(FWatchPending[psLeft],
    FWatchPending[psRight], BothModelsIdle) then
    FlushDirWatchPending;
  for Side in Sides do
    MaybeAskArchivePassword(Side);
  LeaveRemovedFolder(psLeft);
  LeaveRemovedFolder(psRight);
  NotifyChanged;
end;

procedure TDualPanelWindow.LeaveRemovedFolder(ASide: TPanelSide);
var
  M: IPanelModel;
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Cur: string;
  Life: ILifeFlag;
begin
  M := ModelForSide(ASide);
  if not Assigned(M) or M.IsLoading then
    Exit;
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Cur := ActiveTab(Panel).CurrentURI;
  if M.GetLastError.Code = vecOk then
  begin
    FListedOkUri[ASide] := Cur;
    Exit;
  end;
  // Only a local folder that listed fine before and is now gone: a path typed
  // by the user that never existed keeps its error line.
  if not ShouldLeaveRemovedFolder(M.GetLastError.Code, Cur, FListedOkUri[ASide]) then
    Exit;
  FListedOkUri[ASide] := '';
  // The existence probes run off the UI thread: DirectoryExists blocks for a
  // long time on an unreachable network drive.
  Life := FLife;
  TThread.CreateAnonymousThread(
    procedure
    var
      Probe: string;
    begin
      Probe := FindExistingParentFileUri(Cur,
        function(const APath: string): Boolean
        begin
          Result := DirectoryExists(APath);
        end);
      if Probe = '' then
        Exit;
      TThread.Queue(nil,
        procedure
        var
          W: TDualPanelWorkspaceTab;
          P: TPanelState;
          PrevActive: TPanelSide;
        begin
          if not Life.Alive then
            Exit;
          W := ActiveWorkspace;
          if ASide = psLeft then
            P := W.State.LeftPanel
          else
            P := W.State.RightPanel;
          // The panel moved on while the probe ran.
          if not SameVfsUri(ActiveTab(P).CurrentURI, Cur) then
            Exit;
          PrevActive := W.State.ActiveSide;
          NavigateSideTo(ASide, Probe, False);
          W := ActiveWorkspace;
          if W.State.ActiveSide <> PrevActive then
          begin
            W.State.ActiveSide := PrevActive;
            SaveActiveWorkspace(W);
          end;
        end);
    end).Start;
end;

procedure TDualPanelWindow.HandlePluginNavigate(const ATopic: string;
  const APayload: TObject);
var
  Uri: string;
  Clear: Boolean;
begin
  if not FAlive then
    Exit;
  if not TryHostNavigatePayload(APayload, Uri, Clear) then
    Exit;
  if Clear and IsWorkspaceUri(Uri) then
    ClearWorkspaceLinks;
  NavigateActiveTo(Uri);
end;

procedure TDualPanelWindow.HandleRowVisibility(const ATopic: string;
  const APayload: TObject);
var
  Side: TPanelSide;
  M: IPanelModel;
begin
  if not FAlive or not (APayload is TRowVisibilityChange) then
    Exit;
  for Side := psLeft to psRight do
  begin
    M := ModelForSide(Side);
    if Assigned(M) and not M.IsLoading and
       (RowDecorationFolderKey(M.URI) = TRowVisibilityChange(APayload).Key) then
    begin
      RememberCursorName(Side);
      M.Refilter;
    end;
  end;
end;

procedure TDualPanelWindow.HandlePluginReload(const ATopic: string;
  const APayload: TObject);
var
  Uri: string;
begin
  if not FAlive then
    Exit;
  if TryHostNavigateUri(APayload, Uri) then
    ReloadSidesShowing(Uri);
end;

procedure TDualPanelWindow.ReloadSidesShowing(const AUri: string);
var
  Ws: TDualPanelWorkspaceTab;
begin
  if AUri = '' then
    Exit;
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if SameVfsUri(ActiveTab(Ws.State.LeftPanel).CurrentURI, AUri) then
    LoadSide(psLeft);
  if SameVfsUri(ActiveTab(Ws.State.RightPanel).CurrentURI, AUri) then
    LoadSide(psRight);
end;

procedure TDualPanelWindow.MaybeAskArchivePassword(ASide: TPanelSide);
var
  M: IPanelModel;
  URI, Prompt, ArchName: string;
begin
  if DialogVisible then
    Exit;
  M := ModelForSide(ASide);
  if not Assigned(M) or M.IsLoading then
    Exit;
  URI := M.GetURI;
  if not IsSevenZipUri(URI) then
    Exit;
  if SameVfsUri(URI, FSkipArchivePasswordUri) then
    Exit;
  if M.GetLastError.Code <> vecAccessDenied then
  begin
    if SameVfsUri(URI, FArchivePasswordUri) then
    begin
      // Listed with the password just entered: its files open without asking.
      if FArchivePasswordRetry and (M.GetLastError.Code = vecOk) then
        FArchivesUnlocked.AddOrSetValue(LocalPathKey(ArchiveBasePath(URI)), True);
      FArchivePasswordRetry := False;
    end;
    Exit;
  end;
  CloseTransientUiBeforeDialog;
  FArchivePasswordUri := URI;
  FArchivePasswordSide := ASide;
  if FArchivePasswordRetry then
    Prompt := 'Wrong password:'
  else
    Prompt := 'Password:';
  ArchName := SafeFileName(ArchiveBasePath(URI));
  if ArchName = '' then
    ArchName := ArchiveBasePath(URI);
  FDialogKind := hdkArchivePassword;
  FDialog.Open(BuildArchivePasswordDialog(ArchName, Prompt), DialogCommand);
end;

procedure TDualPanelWindow.HandleArchivePasswordCommand(const AControlId,
  APassword: string);
var
  Parent, ArchPath: string;
  M: IPanelModel;
begin
  FDialog.Close;
  if Assigned(FArchiveAction) then
  begin
    if not DialogCmdIsAccept(AControlId) then
    begin
      FArchiveAction := nil;
      Exit;
    end;
    if not HostSetPluginSecret('mtn.7z', FArchiveActionPath, APassword) then
    begin
      FArchiveAction := nil;
      OpenStub(skShellInfo, 'Archive password', 'Cannot pass password to plugin');
      Exit;
    end;
    CheckArchiveActionPassword;
    Exit;
  end;
  ArchPath := ArchiveBasePath(FArchivePasswordUri);
  if DialogCmdIsReject(AControlId) then
  begin
    FSkipArchivePasswordUri := FArchivePasswordUri;
    FArchivePasswordRetry := False;
    if ArchPath <> '' then
    begin
      ArmPendingSelect(FArchivePasswordSide, SafeFileName(ArchPath), '', False);
    end;
    Parent := ArchiveBaseDirUri(FArchivePasswordUri);
    if Parent <> '' then
      NavigateSideTo(FArchivePasswordSide, Parent, True);
    Exit;
  end;
  if not DialogCmdIsAccept(AControlId) then
    Exit;
  if not HostSetPluginSecret('mtn.7z', ArchPath, APassword) then
  begin
    OpenStub(skShellInfo, 'Archive password', 'Cannot pass password to plugin');
    Exit;
  end;
  FArchivePasswordRetry := True;
  M := ModelForSide(FArchivePasswordSide);
  if Assigned(M) then
    M.Refresh;
end;

function TDualPanelWindow.ReadableRowUri(const ARow: TPanelRow): string;
begin
  Result := ReadableArchiveRowUri(ARow);
end;

function TDualPanelWindow.FindLockedArchiveFile(const AURIs: TArray<string>;
  out AArchivePath, AProbeUri: string; AIncludeZip: Boolean): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  S: string;
  R: TPanelRow;
  Best: Int64;
begin
  Result := False;
  AArchivePath := '';
  AProbeUri := '';
  if not GetActiveRowContext(Ws, Panel, Tab, Rows) then
    Exit;
  if AIncludeZip and IsZipArchiveUri(Tab.CurrentURI) then
  begin
    Result := ZipEncryptedProbe(Tab.CurrentURI, AURIs, AArchivePath, AProbeUri) and
      not FArchivesUnlocked.ContainsKey(LocalPathKey(AArchivePath));
    Exit;
  end;
  if not IsSevenZipUri(Tab.CurrentURI) then
    Exit;
  AArchivePath := ArchiveBasePath(Tab.CurrentURI);
  if (AArchivePath = '') or FArchivesUnlocked.ContainsKey(LocalPathKey(AArchivePath)) then
    Exit;
  Best := -1;
  for S in AURIs do
    for R in Rows do
      if R.IsEncrypted and not R.IsDirectory and not R.IsParent and
         SameVfsUri(R.URI, S) and ((Best < 0) or (R.Size < Best)) then
      begin
        Best := R.Size;
        AProbeUri := R.URI;
      end;
  Result := Best >= 0;
end;

procedure TDualPanelWindow.RunWithArchivePassword(const AURIs: TArray<string>;
  const AAction: TProc; AIncludeZip: Boolean);
var
  ArchPath, Probe: string;
begin
  if not FindLockedArchiveFile(AURIs, ArchPath, Probe, AIncludeZip) then
  begin
    AAction();
    Exit;
  end;
  FArchiveAction := AAction;
  FArchiveActionPath := ArchPath;
  FArchiveProbeUri := Probe;
  OpenArchiveActionPrompt(False);
end;

procedure TDualPanelWindow.OpenArchiveActionPrompt(AWrong: Boolean);
var
  Prompt, ArchName: string;
begin
  CloseTransientUiBeforeDialog;
  if AWrong then
    Prompt := 'Wrong password:'
  else
    Prompt := 'Password:';
  ArchName := SafeFileName(FArchiveActionPath);
  FDialogKind := hdkArchivePassword;
  FDialog.Open(BuildArchivePasswordDialog(ArchName, Prompt), DialogCommand);
  NotifyChanged;
end;

procedure TDualPanelWindow.CheckArchiveActionPassword;
const
  // A wrong key breaks decoding within the first bytes, so the start of the
  // smallest encrypted file is enough to check the password.
  cProbeBytes = 64 * 1024;
var
  Life: ILifeFlag;
  Backend: IVirtualFileSystem;
begin
  Life := FLife;
  if not GlobalVfsRegistry.TryResolve(FArchiveProbeUri, Backend) then
  begin
    FArchiveAction := nil;
    Exit;
  end;
  Backend.ReadBytesAsync(FArchiveProbeUri, cProbeBytes, nil,
    procedure(const ABytes: TBytes; const AError: TVfsError)
    var
      Action: TProc;
    begin
      if not Life.Alive or not Assigned(FArchiveAction) then
        Exit;
      if AError.Code = vecAccessDenied then
      begin
        OpenArchiveActionPrompt(True);
        Exit;
      end;
      FArchivesUnlocked.AddOrSetValue(LocalPathKey(FArchiveActionPath), True);
      Action := FArchiveAction;
      FArchiveAction := nil;
      Action();
      NotifyChanged;
    end);
end;

procedure TDualPanelWindow.InvalidatePlainTotals;
begin
  FSelTotals[psLeft].Valid := False;
  FSelTotals[psRight].Valid := False;
  FPlainTotals[psLeft].Valid := False;
  FPlainTotals[psRight].Valid := False;
end;

procedure TDualPanelWindow.SelectionTotalsOf(ASide: TPanelSide; const ATab: TTab;
  out ABytes: Int64; out AFiles, AFolders: Integer);
var
  I, Count: Integer;
  Same: Boolean;
  M: IPanelModel;
  SelKeys: TArray<string>;
  Row: TPanelRow;
begin
  Same := FSelTotals[ASide].Valid and
    (Length(FSelTotals[ASide].Source) = Length(ATab.SelectedURIs));
  if Same then
    for I := 0 to High(ATab.SelectedURIs) do
      if Pointer(FSelTotals[ASide].Source[I]) <> Pointer(ATab.SelectedURIs[I]) then
      begin
        Same := False;
        Break;
      end;
  if not Same then
  begin
    ABytes := 0;
    AFiles := 0;
    AFolders := 0;
    if Length(ATab.SelectedURIs) > 0 then
    begin
      M := ModelForSide(ASide);
      if Assigned(M) then
      begin
        SelKeys := TabSelectionKeys(ATab);
        Count := M.ItemCount;
        for I := 0 to Count - 1 do
        begin
          Row := M.GetRow(I);
          if Row.IsParent or not SelectionKeysHas(SelKeys, Row.URI) then
            Continue;
          if Row.IsDirectory then
          begin
            Inc(AFolders);
            if Row.Size > 0 then
              Inc(ABytes, Row.Size);
          end
          else
          begin
            Inc(AFiles);
            if Row.Size > 0 then
              Inc(ABytes, Row.Size);
          end;
        end;
      end;
    end;
    FSelTotals[ASide].Source := Copy(ATab.SelectedURIs);
    FSelTotals[ASide].Bytes := ABytes;
    FSelTotals[ASide].Files := AFiles;
    FSelTotals[ASide].Folders := AFolders;
    FSelTotals[ASide].Valid := True;
    Exit;
  end;
  ABytes := FSelTotals[ASide].Bytes;
  AFiles := FSelTotals[ASide].Files;
  AFolders := FSelTotals[ASide].Folders;
end;

procedure TDualPanelWindow.EnsurePlainTotals(ASide: TPanelSide; out ABytes: Int64;
  out AFiles, AFolders: Integer);
var
  M: IPanelModel;
  I, Count: Integer;
  Row: TPanelRow;
begin
  if FPlainTotals[ASide].Valid then
  begin
    ABytes := FPlainTotals[ASide].Bytes;
    AFiles := FPlainTotals[ASide].Files;
    AFolders := FPlainTotals[ASide].Folders;
    Exit;
  end;
  ABytes := 0;
  AFiles := 0;
  AFolders := 0;
  M := ModelForSide(ASide);
  if Assigned(M) then
    Count := M.ItemCount
  else
    Count := 0;
  for I := 0 to Count - 1 do
  begin
    Row := M.GetRow(I);
    if Row.IsParent then
      Continue;
    if Row.IsDirectory then
    begin
      Inc(AFolders);
      if Row.Size > 0 then
        Inc(ABytes, Row.Size);
    end
    else
    begin
      Inc(AFiles);
      if Row.Size > 0 then
        Inc(ABytes, Row.Size);
    end;
  end;
  FPlainTotals[ASide].Bytes := ABytes;
  FPlainTotals[ASide].Files := AFiles;
  FPlainTotals[ASide].Folders := AFolders;
  FPlainTotals[ASide].Valid := True;
end;

procedure TDualPanelWindow.ResolveChrome(APart: TPanelChromePart; AActive: Boolean;
  out AFg, ABg: TAlphaColor);
var
  FallbackPal: TPanelChromePalette;
begin
  if Assigned(Theme) then
  begin
    Theme.ResolvePanelChromeColors(APart, AActive, AFg, ABg);
    Exit;
  end;
  FallbackPal.TextFg := cFileFg;
  FallbackPal.WindowBg := cPanelBg;
  FallbackPal.HeaderFg := cHeaderFg;
  FallbackPal.HeaderBg := cPanelBg;
  FallbackPal.PanelTabActiveFg := cCursorFg;
  FallbackPal.PanelTabActiveBg := cCursorBg;
  FallbackPal.BorderFocusFg := cFrameActive;
  FallbackPal.BorderNormalFg := cFrameIdle;
  FallbackPal.WorkspaceTabActiveFg := cCursorFg;
  FallbackPal.WorkspaceTabActiveBg := cCursorBg;
  FallbackPal.WorkspaceTabIdleFg := cFileFg;
  FallbackPal.WorkspaceTabIdleBg := cInactiveCursorBg;
  FallbackPal.HotMarkFg := cMenuHot;
  FallbackPal.CloseMarkFg := TAlphaColor($FFFF55FF);
  FallbackPal.DriveCurFg := cCursorFg;
  FallbackPal.DriveCurBg := cCursorBg;
  ResolveStandardPanelChromeColors(APart, AActive, FallbackPal, AFg, ABg);
end;

procedure TDualPanelWindow.LoadSide(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  M: IPanelModel;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Inc(FPairRequest);
  Inc(FRestoreRequest);
  Tab := ActiveTab(Panel);
  M := ModelForSide(ASide);
  if not Assigned(M) or (Tab.CurrentURI = '') then
    Exit;
  if (Tab.WorkspaceBackUri <> '') and
     SameVfsUri(Tab.CurrentURI, Tab.WorkspaceBackTarget) then
    M.SetWorkspaceReturnUri(Tab.WorkspaceBackUri)
  else
    M.SetWorkspaceReturnUri(PluginRootReturnUri(Tab));
  RememberPanelDriveDir(Panel.DriveDirs, Tab.CurrentURI);
  // Must write back to ASide - SetActivePanel follows ActiveSide and would
  // corrupt the other panel when reloading the inactive side (dir-watch).
  if ASide = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  SyncSideSort(ASide);
  SyncSideShowHidden(ASide);
  M.Open(Tab.CurrentURI);
  FWatchPending[ASide] := False;
  SyncDirWatches;
end;

procedure TDualPanelWindow.ReloadPluginSides;
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Scheme: string;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  for Side := Low(TPanelSide) to High(TPanelSide) do
  begin
    if Side = psLeft then
      Scheme := UriSchemeOf(ActiveTab(Ws.State.LeftPanel).CurrentURI)
    else
      Scheme := UriSchemeOf(ActiveTab(Ws.State.RightPanel).CurrentURI);
    if (Scheme <> '') and not SameText(Scheme, 'file') then
      LoadSide(Side);
  end;
end;

procedure TDualPanelWindow.ReloadActiveRows;
begin
  LoadSide(psLeft);
  LoadSide(psRight);
end;

procedure TDualPanelWindow.ReloadPanelsTouching(const APaths: array of string);
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  URI, P: string;
  Touched: Boolean;
  Paths: TJSONArray;
begin
  InvalidateFreeSpace;
  if PluginHasTopicSubscriber('fs.changed') then
  begin
    Paths := TJSONArray.Create;
    try
      for P in APaths do
        if P <> '' then
          Paths.Add(P);
      if Paths.Count > 0 then
        PluginPublishEvent('fs.changed', Paths.ToJSON);
    finally
      Paths.Free;
    end;
  end;
  Ws := ActiveWorkspace;
  for Side := Low(TPanelSide) to High(TPanelSide) do
  begin
    if Side = psLeft then
      URI := ActiveTab(Ws.State.LeftPanel).CurrentURI
    else
      URI := ActiveTab(Ws.State.RightPanel).CurrentURI;
    Touched := True;
    if IsFindUri(URI) and (Length(APaths) > 0) then
    begin
      Touched := False;
      for P in APaths do
        if (P = '') or FindSessionTouchesPath(FindSessionIdFromUri(URI), P) then
          Touched := True;
      if Touched then
      begin
        PruneFindSide(Side, URI, APaths);
        Continue;
      end;
    end;
    if Touched then
      LoadSide(Side);
  end;
end;

procedure TDualPanelWindow.PruneFindSide(ASide: TPanelSide; const AURI: string;
  const APaths: array of string);
var
  Life: ILifeFlag;
  Sid: string;
  Candidates: TArray<string>;
begin
  Sid := FindSessionIdFromUri(AURI);
  Candidates := FindSessionHitsUnder(Sid, APaths);
  // A running search owns the session's hit list.
  if (Length(Candidates) = 0) or
     (Assigned(FSearchUi) and (FSearchUi.Phase = spRunning)) then
  begin
    LoadSide(ASide);
    Exit;
  end;
  Life := FLife;
  TThread.CreateAnonymousThread(
    procedure
    var
      Gone: TArray<string>;
      I, N: Integer;
    begin
      SetLength(Gone, Length(Candidates));
      N := 0;
      for I := 0 to High(Candidates) do
        if not (FileExists(Candidates[I]) or DirectoryExists(Candidates[I])) then
        begin
          Gone[N] := Candidates[I];
          Inc(N);
        end;
      SetLength(Gone, N);
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Exit;
          RemoveFindSessionHits(Sid, Gone);
          if ASide = psLeft then
          begin
            if FindSessionIdFromUri(ActiveTab(ActiveWorkspace.State.LeftPanel).CurrentURI) = Sid then
              LoadSide(ASide);
          end
          else if FindSessionIdFromUri(ActiveTab(ActiveWorkspace.State.RightPanel).CurrentURI) = Sid then
            LoadSide(ASide);
        end);
    end).Start;
end;

procedure TDualPanelWindow.SyncDirWatches;
var
  Ws: TDualPanelWorkspaceTab;
  URI, Path: string;
begin
  if not FAlive then
    Exit;
  Ws := ActiveWorkspace;
  if Assigned(FLeftWatch) then
  begin
    if Ws.State.LeftVisible then
    begin
      URI := ActiveTab(Ws.State.LeftPanel).CurrentURI;
      if IsVirtualDirWatchUri(URI) then
        Path := '' // virtual views: no dir-watch
      else
        Path := FileUriToPath(URI);
      FLeftWatch.SetPath(Path);
    end
    else
      FLeftWatch.SetPath('');
  end;
  if Assigned(FRightWatch) then
  begin
    if Ws.State.RightVisible then
    begin
      URI := ActiveTab(Ws.State.RightPanel).CurrentURI;
      if IsVirtualDirWatchUri(URI) then
        Path := ''
      else
        Path := FileUriToPath(URI);
      FRightWatch.SetPath(Path);
    end
    else
      FRightWatch.SetPath('');
  end;
end;

procedure TDualPanelWindow.PauseDirWatchesForJob;
begin
  if Assigned(FLeftWatch) then
    FLeftWatch.SetPath('');
  if Assigned(FRightWatch) then
    FRightWatch.SetPath('');
end;

procedure TDualPanelWindow.HostJobUiClosed;
begin
  FlushDirWatchPending;
  SyncDirWatches;
  FlushPendingJobAsk;
end;

procedure TDualPanelWindow.SoftReloadSide(ASide: TPanelSide; AForce: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  M: IPanelModel;
  Name: string;
begin
  if not FAlive then
    Exit;
  M := ModelForSide(ASide);
  if (not AForce) and Assigned(M) and M.IsLoading then
  begin
    FWatchPending[ASide] := True;
    Exit;
  end;

  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  // find:// is an in-memory snapshot - disk-watch SoftReload races with a
  // second Alt+F7 (CloseSearchUi flush > Open(old) > Navigate(new)).
  if IsFindUri(Tab.CurrentURI) then
  begin
    FWatchPending[ASide] := False;
    Exit;
  end;
  Rows := RowsForSide(ASide);
  if (Tab.CursorIndex >= 0) and (Tab.CursorIndex <= High(Rows)) and
     (not Rows[Tab.CursorIndex].IsParent) and
     DirWatchMayReplacePendingSelect(FPendingSelectPinned, FPendingSelectName,
       FPendingSelectSide, ASide) then
  begin
    // A request to land on a file or folder just created is left alone.
    // An ordinary pending select for this panel follows the cursor; one for
    // the other panel (active side after delete, inactive side reloaded by
    // the watch) is left alone too.
    Name := Rows[Tab.CursorIndex].Text;
    if (Name <> '') and (Name[Length(Name)] = '/') then
      Delete(Name, Length(Name), 1);
    ArmPendingSelect(ASide, Name, '', False);
  end;

  FWatchPending[ASide] := False;
  LoadSide(ASide);
end;

procedure TDualPanelWindow.HandleDirWatch(ASide: TPanelSide);
var
  UiOwnedByModalWork: Boolean;
begin
  if not FAlive then
    Exit;
  // Defer while modal job/dialog/search owns the UI; flush later.
  UiOwnedByModalWork := (Assigned(FDialog) and FDialog.Visible) or
    (Assigned(FJobs) and FJobs.OwnsInput) or
    (Assigned(FSearchUi) and (FSearchUi.Phase in [spDialog, spRunning]));
  if UiOwnedByModalWork then
  begin
    FWatchPending[ASide] := True;
    Exit;
  end;
  SoftReloadSide(ASide);
end;

procedure TDualPanelWindow.FlushDirWatchPending;
var
  Side: TPanelSide;
begin
  if not FAlive then
    Exit;
  for Side := Low(TPanelSide) to High(TPanelSide) do
    if FWatchPending[Side] then
      HandleDirWatch(Side);
end;

procedure TDualPanelWindow.NavigateSideTo(ASide: TPanelSide; const AURI: string;
  AAddToHistory: Boolean; const ASelectName: string; AFocus: TPanelNavigationFocus);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Canon, FindParent, LinkName, OriginUri: string;
  NewIsArch, EitherSideIsVirtualView: Boolean;
  StoredViewPos: Integer;
  HasStoredViewPos: Boolean;
  Pending: TNavigatePendingSelect;
begin
  if AURI = '' then
    Exit;
  Canon := ResolveVfsUri(AURI);
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  if Tab.Locked and not SameVfsUri(Tab.CurrentURI, Canon) then
  begin
    // The locked tab keeps its folder; the new place opens in a tab of its own.
    CreatePanelTab(ASide, AFocus);
    NavigateSideTo(ASide, Canon, AAddToHistory, ASelectName, AFocus);
    Exit;
  end;
  NewIsArch := HasArchiveChain(Canon);
  EitherSideIsVirtualView :=
    NavigationEitherSideIsVirtualView(Tab.CurrentURI, Canon);
  if SameVfsUri(Tab.CurrentURI, Canon) then
  begin
    if ASelectName <> '' then
      ArmPendingSelect(ASide, ASelectName, '', False);
    if (not NewIsArch) and (not IsFindUri(Canon)) then
      RememberPanelDriveDir(Panel.DriveDirs, FileUriToPath(Canon));
    StoreNavigatedPanel(Ws.State, ASide, Panel, AFocus);
    SaveActiveWorkspace(Ws);
    LoadSide(ASide);
    Exit;
  end;

  // Leaving the folder drops a request to stand on an item created there.
  if FPendingSelectPinned and (ASide = FPendingSelectSide) then
    ClearPendingSelect;

  FindParent := '';
  if IsFindUri(Tab.CurrentURI) then
    FindParent := FindSessionParentFileUri(Tab.CurrentURI);
  LinkName := '';
  if (Tab.WorkspaceBackUri <> '') and
     SameVfsUri(Tab.CurrentURI, Tab.WorkspaceBackTarget) and
     SameVfsUri(Canon, Tab.WorkspaceBackUri) and
     (Tab.JunctionBackName = '') then
    LinkName := WorkspaceLinkNameForTarget(Tab.CurrentURI);
  HasStoredViewPos := FEnterViewPos.TryGetValue(LowerCase(Canon), StoredViewPos);
  Pending := DecideNavigatePendingSelect(Tab.CurrentURI, Canon,
    Tab.WorkspaceBackUri, Tab.WorkspaceBackTarget, Tab.JunctionBackName,
    LinkName, FindParent, EitherSideIsVirtualView, HasStoredViewPos,
    StoredViewPos, Tab.CursorIndex, Tab.ScrollOffset, ASelectName);
  if Pending.RememberDriveDir then
    RememberPanelDriveDir(Panel.DriveDirs, FileUriToPath(Tab.CurrentURI));
  case Pending.Kind of
    npskSelect:
      begin
        ArmPendingSelect(ASide, Pending.Name, '', False);
        if Pending.ApplyViewPos then
          FPendingViewPos := Pending.ViewPos;
      end;
    npskRememberEnterView:
      FEnterViewPos.AddOrSetValue(Pending.EnterViewKey, Pending.EnterViewValue);
  else
    { npskNone }
  end;

  // Entering the top of Workspace from a folder (not by `..` out of a link
  // target, whose back marker points into Workspace) remembers that folder.
  if ShouldRememberWorkspaceOrigin(Canon, Tab.CurrentURI, Tab.WorkspaceBackUri) then
  begin
    OriginUri := CarriedPanelOrigin(Tab, Tab.CurrentURI);
    if OriginUri = '' then
      OriginUri := Tab.CurrentURI;
    Tab.WorkspaceOriginUri := OriginUri;
  end;
  ApplyNavigateTabBackMarkers(Tab, AURI, Canon, Tab.CurrentURI,
    EitherSideIsVirtualView);
  Tab.CurrentURI := Canon;
  if IsFindUri(Canon) then
    Tab.Title := FindSessionTitle(Canon)
  else
    Tab.Title := VfsUriTitle(Canon);
  Tab.CursorIndex := 0;
  Tab.CursorName := '';
  Tab.ScrollOffset := 0;
  TabClearSelection(Tab);
  FolderHistoryPush(Canon);
  FolderFrecentVisit(Canon);
  AppendTabHistoryNavigate(Tab, Canon, AAddToHistory);
  if (not NewIsArch) and (not IsFindUri(Canon)) then
    RememberPanelDriveDir(Panel.DriveDirs, FileUriToPath(Canon));
  SetActiveTab(Panel, Tab);
  StoreNavigatedPanel(Ws.State, ASide, Panel, AFocus);
  SaveActiveWorkspace(Ws);
  LoadSide(ASide);
  if Ws.State.ActiveSide = ASide then
    NotifyShellCwdSync;
end;

procedure TDualPanelWindow.MirrorPairedStep(ASide: TPanelSide;
  const AOldUri, ANewUri: string);
var
  Ws: TDualPanelWorkspaceTab;
  Opp: TPanelSide;
  OppPanel: TPanelState;
  Target: string;
  Life: ILifeFlag;
  Request, WorkspaceId, LeftId, RightId: Cardinal;
begin
  if FPairedBusy or SameVfsUri(AOldUri, ANewUri) then
    Exit;
  Ws := ActiveWorkspace;
  if (Ws.Kind <> wkPanels) or not ActivePair(Ws.State) then
    Exit;
  Opp := OppositeSide(ASide);
  if not IsPanelVisible(Opp) then
    Exit;
  if Opp = psLeft then
    OppPanel := Ws.State.LeftPanel
  else
    OppPanel := Ws.State.RightPanel;
  Inc(FPairRequest);
  Target := PairDestination(ActiveTab(ActivePanel(Ws)).Pair.Root, ANewUri,
    ActiveTab(OppPanel).Pair.Root);
  if (Target = '') or SameVfsUri(Target, ActiveTab(OppPanel).CurrentURI) then
  begin
    PauseActivePair(Ws.State, Target = '');
    SaveActiveWorkspace(Ws);
    if Target = '' then
      FToast.Show(T('ui.toast.pairOutside', 'Pair paused: outside the linked folders'));
    NotifyChanged;
    Exit;
  end;
  Request := FPairRequest;
  WorkspaceId := Ws.Id;
  LeftId := ActiveTab(Ws.State.LeftPanel).Id;
  RightId := ActiveTab(Ws.State.RightPanel).Id;
  Life := FLife;
  FVfs.ExistsAsync(Target, nil,
    procedure(const Exists, IsDir: Boolean; const Err: TVfsError)
    var
      Current: TDualPanelWorkspaceTab;
    begin
      if not Life.Alive then
        Exit;
      Current := ActiveWorkspace;
      if not PairReplyCurrent(Current, WorkspaceId, LeftId, RightId, Request, FPairRequest) or
         not IsPanelVisible(Opp) then
        Exit;
      PauseActivePair(Current.State, not PairFolderAvailable(Exists, IsDir, Err));
      SaveActiveWorkspace(Current);
      if ActiveTab(Current.State.LeftPanel).Pair.Paused then
      begin
        FToast.Show(T('ui.toast.pairMissing', 'Pair paused: folder unavailable') + ' ' + FileUriToPath(Target));
        NotifyChanged;
      end
      else
        ApplyPairTarget(Opp, Target);
    end);
end;

procedure TDualPanelWindow.ApplyPairTarget(ASide: TPanelSide; const Target: string);
var
  Ws: TDualPanelWorkspaceTab;
  SavedName, SavedFolder: string;
  SavedSide, FocusSide: TPanelSide;
  SavedPinned, SavedUntilCreated: Boolean;
  SavedMisses: Integer;
begin
  FocusSide := ActiveWorkspace.State.ActiveSide;
  SavedName := FPendingSelectName;
  SavedSide := FPendingSelectSide;
  SavedPinned := FPendingSelectPinned;
  SavedFolder := FPendingSelectFolder;
  SavedMisses := FPendingSelectMisses;
  SavedUntilCreated := FPendingSelectUntilCreated;
  FPairedBusy := True;
  try
    NavigateSideTo(ASide, Target, True);
  finally
    FPairedBusy := False;
  end;
  // The cursor request of the panel that was navigated by hand wins.
  if SavedName <> '' then
  begin
    FPendingSelectName := SavedName;
    FPendingSelectSide := SavedSide;
    FPendingSelectPinned := SavedPinned;
    FPendingSelectFolder := SavedFolder;
    FPendingSelectMisses := SavedMisses;
    FPendingSelectUntilCreated := SavedUntilCreated;
  end;
  // NavigateSideTo focuses the destination side - focus stays where it was.
  Ws := ActiveWorkspace;
  Ws.State.ActiveSide := FocusSide;
  SaveActiveWorkspace(Ws);
  NotifyShellCwdSync;
end;

procedure TDualPanelWindow.TogglePairedFolders;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Inc(FPairRequest);
  if ActiveTab(ActivePanel(Ws)).Pair.Number > 0 then
    UnlinkTab(Ws.State, ActiveTab(ActivePanel(Ws)).Pair.Number)
  else if (ActiveTab(Ws.State.LeftPanel).Pair.Number > 0) or
          (ActiveTab(Ws.State.RightPanel).Pair.Number > 0) then
  begin
    FToast.Show(T('ui.toast.pairBusy', 'The opposite tab is already linked'));
    Exit;
  end
  else if not LinkActiveTabs(Ws.State) then
  begin
    FToast.Show(T('ui.toast.pairLocal', 'Pairing requires two local folders'));
    Exit;
  end;
  SaveActiveWorkspace(Ws);
  if ActivePair(Ws.State) then
    FToast.Show(T('ui.toast.pairedFoldersOn', 'Paired folders: on'))
  else
    FToast.Show(T('ui.toast.pairedFoldersOff', 'Paired folders: off'));
  NotifyChanged;
end;

procedure TDualPanelWindow.NavigateActiveTo(const AURI: string);
begin
  NavigateSideTo(ActiveWorkspace.State.ActiveSide, AURI, True);
end;

procedure TDualPanelWindow.SetActivePanelDir(const APath: string);
var
  Path: string;
begin
  Path := Trim(APath);
  if (Path = '') or not TDirectory.Exists(Path) then
    Exit;
  if ActiveWorkspace.Kind <> wkPanels then
    Exit;
  NavigateActiveTo(PathToFileUri(Path));
  NotifyChanged;
end;

function TDualPanelWindow.GetCommandHistoryItems: TArray<string>;
begin
  if Assigned(FCmdLineMgr) then
    Result := FCmdLineMgr.GetHistoryItems
  else
    SetLength(Result, 0);
end;

procedure TDualPanelWindow.RemoveCommandHistoryItem(const ACommand: string);
begin
  if Assigned(FCmdLineMgr) then
    FCmdLineMgr.RemoveHistory(ACommand);
end;

procedure TDualPanelWindow.ClearCommandHistory;
begin
  if Assigned(FCmdLineMgr) then
    FCmdLineMgr.ClearHistory;
end;

procedure TDualPanelWindow.RecordConsoleCommand(const ACommand: string);
begin
  if Assigned(FCmdLineMgr) then
    FCmdLineMgr.RecordExternalCommand(ACommand);
end;

procedure TDualPanelWindow.NavigateActiveToDriveRoot;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Path, Root, ArchPath, ArchDirURI: string;
  Letter: Char;
  FindData: TFindSessionData;
  Side: TPanelSide;
begin
  Ws := ActiveWorkspace;
  Side := Ws.State.ActiveSide;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);

  // Inside an archive: leave it completely > folder that contains the archive.
  if HasArchiveChain(Tab.CurrentURI) then
  begin
    ArchPath := ArchiveBasePath(Tab.CurrentURI);
    ArchDirURI := ArchiveBaseDirUri(Tab.CurrentURI);
    if ArchDirURI = '' then
      Exit;
    if ArchPath <> '' then
    begin
      ArmPendingSelect(Side, SafeFileName(ArchPath), '', False);
    end;
    NavigateActiveTo(ArchDirURI);
    Exit;
  end;

  if IsFindUri(Tab.CurrentURI) then
  begin
    if TryGetFindSessionFromUri(Tab.CurrentURI, FindData) then
      Path := FindData.RootPath
    else
      Exit;
  end
  else
    Path := FileUriToPath(Tab.CurrentURI);
  if Path = '' then
    Exit;
  Root := LocalPathRootOf(Path);
  if Root = '' then
    Exit;
  // "D:" > "D:\"; UNC share root already usable with trailing delim.
  if (Length(Root) = 2) and (Root[2] = ':') then
  begin
    Letter := Root[1];
    Root := UpCase(Letter) + ':' + PathDelim;
  end
  else
    Root := IncludeTrailingPathDelimiter(Root);
  NavigateActiveTo(PathToFileUri(Root));
end;

procedure TDualPanelWindow.HistoryBack;
begin
  GoHistoryBack(True);
end;

procedure TDualPanelWindow.GoHistoryBack(AShowPopup: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Side: TPanelSide;
begin
  Ws := ActiveWorkspace;
  Side := Ws.State.ActiveSide;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  if Tab.HistoryIndex <= 0 then
  begin
    if AShowPopup then
      ShowHistoryPopup(Side, Tab)
    else
      // ".." out of a virtual folder with nothing to go back to: the home folder.
      NavigateActiveTo(PathToFileUri(TPath.GetHomePath));
    Exit;
  end;
  Dec(Tab.HistoryIndex);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  NavigateSideTo(Side, Tab.History[Tab.HistoryIndex], False);
  if AShowPopup then
    ShowHistoryPopup(Side, Tab);
end;

procedure TDualPanelWindow.HistoryForward;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Side: TPanelSide;
begin
  Ws := ActiveWorkspace;
  Side := Ws.State.ActiveSide;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  if Tab.HistoryIndex >= High(Tab.History) then
  begin
    ShowHistoryPopup(Side, Tab);
    Exit;
  end;
  Inc(Tab.HistoryIndex);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  NavigateSideTo(Side, Tab.History[Tab.HistoryIndex], False);
  ShowHistoryPopup(Side, Tab);
end;

procedure TDualPanelWindow.ToggleInsertSelect;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
begin
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  if (not Row.IsParent) and (Row.URI <> '') then
    TabToggleSelected(Tab, Row.URI);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  MoveCursor(1);
  ShowSituationHint;
end;

procedure TDualPanelWindow.MoveCursorWithSelect(ADelta: Integer;
  AExcludeLanding: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Side: TPanelSide;
  FromIdx, ToIdx, Lo, Hi, ViewH, Cols, StartIdx: Integer;
begin
  if not GetActiveRowContext(Ws, Panel, Tab, Rows) then
    Exit;
  Side := Ws.State.ActiveSide;
  FromIdx := EnsureRange(Tab.CursorIndex, 0, High(Rows));
  ToIdx := EnsureRange(FromIdx + ADelta, 0, High(Rows));
  // The whole span takes one mark for the entire gesture: the opposite of the
  // mark on the row the gesture starts from. Moving back and forth therefore
  // marks everything between the stops instead of toggling it.
  if Length(Rows) > 0 then
  begin
    if not FShiftSelect.Continues(Tab.CurrentURI, FromIdx) then
    begin
      // The parent row is never marked, so a gesture started on it takes its
      // state from the row below.
      StartIdx := FromIdx;
      if Rows[FromIdx].IsParent and (FromIdx < High(Rows)) then
        Inc(StartIdx);
      FShiftSelect.Start(Tab.CurrentURI, not TabIsSelected(Tab, Rows[StartIdx].URI));
    end;
    if ShiftNavInvertRange(FromIdx, ToIdx, ADelta, AExcludeLanding, Lo, Hi) then
      TabSetSelectedRange(Tab, Rows, Lo, Hi, FShiftSelect.Mark);
    FShiftSelect.Land(ToIdx);
  end;
  Tab.CursorIndex := ToIdx;
  ViewH := ListViewHeight;
  if ViewH < 1 then
    ViewH := 1;
  Cols := ListColCountForSide(Side);
  EnsureCursorVisible(Tab, Length(Rows), ViewH, Cols, Abs(ADelta) = 1);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  Invalidate;
  ShowSituationHint;
end;

procedure TDualPanelWindow.EndShiftSelect;
begin
  FShiftSelect.Clear;
end;

procedure TDualPanelWindow.CopyFullPathToClipboard;
begin
  CopyItemsToClipboard(False);
end;

procedure TDualPanelWindow.CopyItemNameToClipboard;
begin
  CopyItemsToClipboard(True);
end;

procedure TDualPanelWindow.CopyItemsToClipboard(ANameOnly: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Paths: TArray<string>;
  Text: string;
  I: Integer;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  Paths := CollectClipboardItemTexts(Tab, RowsForSide(Ws.State.ActiveSide), ANameOnly);

  if Length(Paths) = 0 then
  begin
    FToast.Show(T('ui.toast.nothingToCopy', 'Nothing to copy'), '', tkWarning);
    Exit;
  end;
  Text := Paths[0];
  for I := 1 to High(Paths) do
    Text := Text + sLineBreak + Paths[I];
  ClipboardSet(Text);
  if Length(Paths) > 1 then
  begin
    if ANameOnly then
      FToast.Show(T('ui.toast.copiedNames', 'Names copied to the clipboard: %d',
        [Length(Paths)]))
    else
      FToast.Show(T('ui.toast.copiedPaths', 'Full paths copied to the clipboard: %d',
        [Length(Paths)]));
  end
  else if ANameOnly then
    FToast.Show(T('ui.toast.copiedName', 'Name "%s" copied to the clipboard'), Paths[0])
  else
    FToast.Show(T('ui.toast.copiedPath', 'Full path "%s" copied to the clipboard'), Paths[0]);
end;

procedure TDualPanelWindow.SelectAllActive;
begin
  ApplySelectAllFiles(False);
end;

procedure TDualPanelWindow.UnselectAllActive;
begin
  ApplySelectAllFiles(True);
end;

procedure TDualPanelWindow.InvertSelectionActive;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  TabInvertSelection(Tab, RowsForSide(Ws.State.ActiveSide), SelectFolders);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  Invalidate;
  ShowSituationHint;
end;

procedure TDualPanelWindow.BeginSelectByMask(AUnselect: Boolean);
begin
  FFileOps.BeginSelectByMask(AUnselect);
end;

procedure TDualPanelWindow.ApplySelectMask(const AMask: string; AUnselect: Boolean;
  ASelectFolders: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Mask: string;
  Before: Integer;
begin
  Mask := Trim(AMask);
  if Mask = '' then
    Mask := '*.*';
  if Assigned(FSelHelper) then
  begin
    FSelHelper.LastSelectMask := Mask;
    FSelHelper.SelectFolders := ASelectFolders;
  end;
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  Before := Length(Tab.SelectedURIs);
  if AUnselect then
    TabUnselectByMask(Tab, RowsForSide(Ws.State.ActiveSide), Mask, ASelectFolders)
  else
    TabSelectByMask(Tab, RowsForSide(Ws.State.ActiveSide), Mask, ASelectFolders);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  Invalidate;
  NoteSelectionUnchanged(Before, Tab, Mask);
  ShowSituationHint;
end;

procedure TDualPanelWindow.ApplySelectAllFiles(AUnselect: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Folders: Boolean;
  Before: Integer;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  Folders := Assigned(FSelHelper) and FSelHelper.SelectFolders;
  Before := Length(Tab.SelectedURIs);
  if AUnselect then
    TabUnselectByMask(Tab, RowsForSide(Ws.State.ActiveSide), '*', Folders)
  else
    TabSelectByMask(Tab, RowsForSide(Ws.State.ActiveSide), '*', Folders);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  Invalidate;
  NoteSelectionUnchanged(Before, Tab, '*');
  ShowSituationHint;
end;

procedure TDualPanelWindow.ApplySelectByExtension(AUnselect: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Name, Ext, Mask: string;
  Folders: Boolean;
  Before: Integer;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  Rows := RowsForSide(Ws.State.ActiveSide);
  if (Tab.CursorIndex < 0) or (Tab.CursorIndex > High(Rows)) then
    Exit;
  Row := Rows[Tab.CursorIndex];
  if Row.IsParent or Row.IsDirectory or (Row.URI = '') then
    Exit;
  Name := Row.Text;
  if (Name <> '') and (Name[Length(Name)] = '/') then
    Delete(Name, Length(Name), 1);
  Ext := ExtractFileExt(Name);
  if Ext = '' then
    Mask := '*.'
  else
    Mask := '*' + Ext;
  Folders := Assigned(FSelHelper) and FSelHelper.SelectFolders;
  Before := Length(Tab.SelectedURIs);
  if AUnselect then
    TabUnselectByMask(Tab, Rows, Mask, Folders)
  else
    TabSelectByMask(Tab, Rows, Mask, Folders);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  Invalidate;
  NoteSelectionUnchanged(Before, Tab, Mask);
  ShowSituationHint;
end;

procedure TDualPanelWindow.ApplySelectByName(AUnselect: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Name: string;
  Folders: Boolean;
  Before: Integer;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  Rows := RowsForSide(Ws.State.ActiveSide);
  if (Tab.CursorIndex < 0) or (Tab.CursorIndex > High(Rows)) then
    Exit;
  Row := Rows[Tab.CursorIndex];
  if Row.IsParent or (Row.URI = '') then
    Exit;
  Name := PanelRowMaskName(Row);
  if Name = '' then
    Exit;
  Folders := Assigned(FSelHelper) and FSelHelper.SelectFolders;
  Before := Length(Tab.SelectedURIs);
  TabSelectByNameStem(Tab, Rows, FileNameStem(Name), AUnselect, Folders);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  Invalidate;
  NoteSelectionUnchanged(Before, Tab, FileNameStem(Name) + '.*');
  ShowSituationHint;
end;

procedure TDualPanelWindow.NoteSelectionUnchanged(ABefore: Integer;
  const ATab: TTab; const AMask: string);
begin
  if Length(ATab.SelectedURIs) = ABefore then
    FToast.Show(T('ui.toast.selectionUnchanged', 'Selection unchanged (mask "%s")'),
      AMask, tkWarning);
end;

function TDualPanelWindow.TryResolveCommandPath(const AText: string;
  out AURI: string): Boolean;
var
  Base: string;
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Base := FileUriToPath(ActiveTab(ActivePanel(Ws)).CurrentURI);
  Result := TryResolvePanelCommandPath(AText, Base, AURI);
end;

procedure TDualPanelWindow.SubmitCommandLine;
var
  URI, Text, Token, Base, LowerText: string;
  Ws: TDualPanelWorkspaceTab;
begin
  if not Assigned(FCmdLineMgr) then
    Exit;
  Text := Trim(FCmdLineMgr.Text);
  if Text = '' then
  begin
    ActivateCurrent;
    Exit;
  end;

  LowerText := LowerCase(Text);
  if IsWslSessionLine(LowerText) then
  begin
    FCmdLineMgr.Clear;
    SetCmdFocused(False);
    NotifyChanged;
    if Assigned(FOnOpenTerminal) then
      FOnOpenTerminal(Text, ActiveLocalPath);
    Exit;
  end;

  // A whole-line quoted name ("my file.txt", as Ctrl+Enter inserts one with
  // spaces) is a path like an unquoted one.
  Token := UnquoteSingleToken(Text);
  if TryResolveCommandPath(Token, URI) then
    OpenOrNavigateAsync(URI, Text)
  else if ((Pos(' ', Token) = 0) and (Pos(#9, Token) = 0)) or (Token <> Text) then
  begin
    // Bare token - async Exists, then open / navigate or shell (no UI-thread
    // disk I/O).
    Ws := ActiveWorkspace;
    Base := FileUriToPath(ActiveTab(ActivePanel(Ws)).CurrentURI);
    ResolveRelativeCommandAsync(Token, Base, Text);
  end
  else
    RunConsoleCommand(Text);
end;

procedure TDualPanelWindow.OpenOrNavigateAsync(const AURI, ACommand: string);
var
  Life: ILifeFlag;
begin
  Life := FLife;
  if not AURI.StartsWith('file:', True) then
  begin
    FCmdLineMgr.Clear;
    NavigateActiveTo(AURI);
    Exit;
  end;
  FVfs.ExistsAsync(AURI, nil,
    procedure(const AExists: Boolean; const AIsDirectory: Boolean;
      const AError: TVfsError)
    begin
      if not Life.Alive then
        Exit;
      // A line naming nothing on disk goes to the shell, which reports the
      // error itself or runs a compound "cd x && ...". Navigating there would
      // leave the panel, and a console started from it, in a missing folder.
      if not AExists or (AError.Code <> vecOk) then
      begin
        RunConsoleCommand(ACommand);
        Exit;
      end;
      if Assigned(FCmdLineMgr) then
        FCmdLineMgr.Clear;
      if AIsDirectory then
        NavigateActiveTo(AURI)
      else
        ShellOpenPath(FileUriToPath(AURI));
    end);
end;

constructor TCommandWindowHost.Create(AWindow: TDualPanelWindow);
begin
  inherited Create;
  FWindow := AWindow;
end;

function TCommandWindowHost.ActiveWorkspace: TDualPanelWorkspaceTab;
begin
  Result := FWindow.ActiveWorkspace;
end;

function TCommandWindowHost.ActivePanel(var AWs: TDualPanelWorkspaceTab): TPanelState;
begin
  Result := FWindow.ActivePanel(AWs);
end;

function TCommandWindowHost.GetActiveRow(out AWs: TDualPanelWorkspaceTab;
  out APanel: TPanelState; out ATab: TTab; out ARows: TPanelRows;
  out ARow: TPanelRow; out AIdx: Integer): Boolean;
begin
  Result := FWindow.GetActiveRow(AWs, APanel, ATab, ARows, ARow, AIdx);
end;

function TCommandWindowHost.AutoSync: Boolean;
begin
  Result := FWindow.FAutoSyncConsoleCwd;
end;

function TCommandWindowHost.ShellCwdAssigned: Boolean;
begin
  Result := Assigned(FWindow.FOnShellCwdSync);
end;

procedure TCommandWindowHost.ShellCwdSync(const APath: string);
begin
  FWindow.FOnShellCwdSync(APath);
end;

function TCommandWindowHost.ShellReleaseAssigned: Boolean;
begin
  Result := Assigned(FWindow.FOnShellReleaseDirs);
end;

function TCommandWindowHost.ShellRelease(const APaths: TArray<string>): Boolean;
begin
  Result := FWindow.FOnShellReleaseDirs(APaths);
end;

function TCommandWindowHost.LaunchAssigned: Boolean;
begin
  Result := Assigned(FWindow.FOnLaunchConsoleFile);
end;

function TCommandWindowHost.LaunchFile(const APath: string;
  AWhere: TLaunchPlacement): Boolean;
begin
  Result := FWindow.FOnLaunchConsoleFile(APath, AWhere);
end;

function TCommandWindowHost.RunCommandAssigned: Boolean;
begin
  Result := Assigned(FWindow.FOnRunCommand);
end;

procedure TCommandWindowHost.RunCommand(const ACommand, AWorkingDir: string);
begin
  FWindow.FOnRunCommand(ACommand, AWorkingDir);
end;

procedure TCommandWindowHost.ReturnWhenDone;
begin
  if Assigned(FWindow.FOnReturnWhenDone) then
    FWindow.FOnReturnWhenDone(FWindow);
end;

procedure TCommandWindowHost.RunInBackground;
begin
  if Assigned(FWindow.FOnRunInBackground) then
    FWindow.FOnRunInBackground(FWindow);
end;

function TCommandWindowHost.CmdReady: Boolean;
begin
  Result := Assigned(FWindow.FCmdLineMgr);
end;

function TCommandWindowHost.CmdText: string;
begin
  Result := FWindow.FCmdLineMgr.Text;
end;

procedure TCommandWindowHost.CmdRemember(const AText: string);
begin
  FWindow.FCmdLineMgr.RememberCommand(AText);
end;

procedure TCommandWindowHost.CmdClear;
begin
  FWindow.FCmdLineMgr.Clear;
end;

function TCommandWindowHost.Life: ILifeFlag;
begin
  Result := FWindow.FLife;
end;

procedure TCommandWindowHost.ShowInfo(const AText, AArg: string);
begin
  FWindow.FToast.Show(AText, AArg, tkInfo);
end;

procedure TCommandWindowHost.ShowWarning(const AText, AArg: string);
begin
  FWindow.FToast.Show(AText, AArg, tkWarning);
end;

function TCommandWindowHost.ConsoleProfile: string;
begin
  Result := FWindow.HostGetConsoleProfile;
end;

function TCommandWindowHost.ReturnsToPanels: Boolean;
begin
  Result := GConsoleSettings.ReturnToPanels;
end;

procedure TCommandWindowHost.OpenTerminal(const AProfileId, ACwd, ACommand: string);
begin
  FWindow.OpenTerminal(AProfileId, ACwd, ACommand);
end;

procedure TCommandWindowHost.SetCmdFocused(AValue: Boolean);
begin
  FWindow.SetCmdFocused(AValue);
end;

procedure TCommandWindowHost.NotifyChanged;
begin
  FWindow.NotifyChanged;
end;

procedure TCommandWindowHost.OpenStub(AKind: TStubKind; const ATitle, ADetail: string);
begin
  FWindow.OpenStub(AKind, ATitle, ADetail);
end;

function TDualPanelWindow.PanelCommandCwd: string;
begin
  Result := FCommands.PanelCommandCwd;
end;

procedure TDualPanelWindow.NotifyShellCwdSync;
begin
  FCommands.NotifyShellCwdSync;
end;

function TDualPanelWindow.ReleaseShellDirs(const ASources: TArray<string>): Boolean;
begin
  Result := FCommands.ReleaseShellDirs(ASources);
end;

procedure TDualPanelWindow.RunAfterShellRelease(const ASources: TArray<string>;
  const AAction: TProc);
begin
  FCommands.RunAfterShellRelease(ASources, AAction);
end;

procedure TDualPanelWindow.SyncConsoleDirNow;
begin
  FCommands.SyncConsoleDirNow;
end;

procedure TDualPanelWindow.RunConsoleCommand(const ACommand: string);
begin
  FCommands.RunConsoleCommand(ACommand);
end;

procedure TDualPanelWindow.RunInNewTab;
begin
  FCommands.RunInNewTab;
end;

procedure TDualPanelWindow.RunInBackground;
begin
  FCommands.RunInBackground;
end;

procedure TDualPanelWindow.RunDetached;
begin
  FCommands.RunDetached;
end;

procedure TDualPanelWindow.CloseDrivePopup;
begin
  if Assigned(FDrivePopupCtrl) then
    FDrivePopupCtrl.Close;
end;

procedure TDualPanelWindow.ToggleDrivePopup(ASide: TPanelSide);
begin
  if Assigned(FDrivePopupCtrl) then
    FDrivePopupCtrl.Toggle(ASide);
end;

procedure TDualPanelWindow.DrawDrivePopup;
begin
  if Assigned(FDrivePopupCtrl) then
    FDrivePopupCtrl.Draw(Buffer);
end;

function TDualPanelWindow.HandleDrivePopupInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  if Assigned(FDrivePopupCtrl) then
    Result := FDrivePopupCtrl.HandleInput(AKey, AShift, AKeyChar)
  else
    Result := False;
end;

function TDualPanelWindow.TreeTab(ASide: TPanelSide): TTab;
begin
  if ASide = psLeft then Result := ActiveTab(ActiveWorkspace.State.LeftPanel)
  else Result := ActiveTab(ActiveWorkspace.State.RightPanel);
end;

function TDualPanelWindow.TreeOwnerActive: Boolean;
begin
  Result := (ActiveWorkspace.Id = FTreeWorkspaceId) and
    (TreeTab(FFolderTreeCtrl.Side).Id = FTreeTabId);
end;

procedure TDualPanelWindow.TreeChanged;
var
  Tab: TTab;
  Panel: TPanelState;
  Ws: TDualPanelWorkspaceTab;
begin
  if FTreeSwitching or not TreeOwnerActive then Exit;
  Ws := ActiveWorkspace;
  if FFolderTreeCtrl.Side = psLeft then Panel := Ws.State.LeftPanel
  else Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  if not FFolderTreeCtrl.Visible then
  begin
    Tab.TreePath := '';
    Tab.TreeBranches := nil;
  end
  else if FFolderTreeCtrl.Loading then
  begin
    if Tab.TreePath = '' then Tab.TreePath := FileUriToPath(Tab.CurrentURI);
  end
  else
  begin
    Tab.TreePath := FFolderTreeCtrl.Tree.CursorPath;
    Tab.TreeBranches := FFolderTreeCtrl.Tree.ExpandedPaths;
  end;
  SetActiveTab(Panel, Tab);
  if FFolderTreeCtrl.Side = psLeft then Ws.State.LeftPanel := Panel
  else Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

procedure TDualPanelWindow.OpenTabTree(ASide: TPanelSide);
var
  Tab: TTab;
begin
  Tab := TreeTab(ASide);
  FTreeWorkspaceId := ActiveWorkspace.Id;
  FTreeTabId := Tab.Id;
  FFolderTreeCtrl.Open(ASide, Tab.TreePath, Tab.TreeBranches);
end;

function TDualPanelWindow.FolderTreeShown: Boolean;
begin
  // Only over panels: another workspace or the console leaves it closed.
  Result := Assigned(FFolderTreeCtrl) and FFolderTreeCtrl.Visible and
    not FConsoleMode and (ActiveWorkspace.Kind = wkPanels) and TreeOwnerActive;
end;

function TDualPanelWindow.OverlayFolderTreeVisible: Boolean;
begin
  // The tree owns the keys only while its side is the active one.
  Result := FolderTreeShown and
    (ActiveWorkspace.State.ActiveSide = FFolderTreeCtrl.Side);
end;

function TDualPanelWindow.HandleFolderTreeInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  case MatchActiveAction(AKey, AShift) of
    kaNextPanelTab: NextPanelTab;
    kaPrevPanelTab: PrevPanelTab;
    kaNewTab: NewPanelTab;
    kaCloseTab: ClosePanelTabOnSide(FFolderTreeCtrl.Side);
    kaFolderTree: CloseFolderTree;
    kaCopy: BeginJob(pjkCopy);
    kaMove: BeginJob(pjkMove);
    kaDelete: BeginJob(pjkDelete, True);
  else
    Exit(HandleTreeNavigation(AKey, AShift, AKeyChar));
  end;
  AKey := 0;
  AKeyChar := #0;
  Result := True;
end;

function TDualPanelWindow.HandleTreeNavigation(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  // Tab hands the focus to the other panel; the tree stays.
  if (AKey = vkTab) and (AShift * [ssCtrl, ssAlt, ssShift] = []) then
  begin
    FFolderTreeCtrl.StopFollow;
    SwitchSide;
    AKey := 0;
    AKeyChar := #0;
    NotifyChanged;
    Exit(True);
  end;
  // Ctrl+U swaps the panels with the tree too.
  if MatchActiveAction(AKey, AShift) = kaSwapPanels then
  begin
    SwapPanels;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  Result := FFolderTreeCtrl.HandleInput(AKey, AShift, AKeyChar);
end;

function TDualPanelWindow.HandleFolderTreeClick(ALocalCol, ALocalRow: Integer): Boolean;
begin
  if not FolderTreeShown then
    Exit(False);
  case FFolderTreeCtrl.HandleClick(ALocalCol, ALocalRow) of
    ftcOutside:
      Exit(False);
    ftcFocusTree:
      ActivateSide(FFolderTreeCtrl.Side);
    ftcFocusFiles:
      ActivateSide(OppositeSide(FFolderTreeCtrl.Side));
  end;
  NotifyChanged;
  Result := True;
end;

procedure TDualPanelWindow.DrawFolderTree;
var
  Side: TPanelSide;
begin
  if not Assigned(FFolderTreeCtrl) or FTreeSwitching then Exit;
  FTreeSwitching := True;
  try
    if FFolderTreeCtrl.Visible and not FolderTreeShown then
      FFolderTreeCtrl.Close;
    if FConsoleMode or (ActiveWorkspace.Kind <> wkPanels) then Exit;
    if not FFolderTreeCtrl.Visible then
    begin
      Side := ActiveWorkspace.State.ActiveSide;
      if TreeTab(Side).TreePath = '' then Side := OppositeSide(Side);
      if TreeTab(Side).TreePath <> '' then OpenTabTree(Side);
    end;
  finally
    FTreeSwitching := False;
  end;
  if FFolderTreeCtrl.Visible then
  begin
    FFolderTreeCtrl.CheckOwner;
    if FFolderTreeCtrl.Visible then FFolderTreeCtrl.Draw(Buffer, OverlayFolderTreeVisible);
  end;
end;

procedure TDualPanelWindow.ToggleFolderTree;
begin
  if not Assigned(FFolderTreeCtrl) or (ActiveWorkspace.Kind <> wkPanels) then
    Exit;
  if not FFolderTreeCtrl.Visible then
  begin
    CloseDrivePopup;
    SetCmdFocused(False);
  end;
  if FFolderTreeCtrl.Visible then CloseFolderTree
  else OpenTabTree(ActiveWorkspace.State.ActiveSide);
  NotifyChanged;
end;

procedure TDualPanelWindow.CloseFolderTree;
begin
  if Assigned(FFolderTreeCtrl) then
    FFolderTreeCtrl.Close;
end;

function TDualPanelWindow.HandleDrivePopupClick(ALocalCol, ALocalRow: Integer): Boolean;
begin
  if Assigned(FDrivePopupCtrl) then
    Result := FDrivePopupCtrl.HandleClick(ALocalCol, ALocalRow)
  else
    Result := False;
end;

procedure TDualPanelWindow.ShowHistoryPopup(ASide: TPanelSide; const ATab: TTab);
var
  Labels: TArray<string>;
  I: Integer;
begin
  if not Assigned(FHistoryPopupCtrl) then
    Exit;
  SetLength(Labels, Length(ATab.History));
  for I := 0 to High(ATab.History) do
    Labels[I] := FolderHistoryDisplayLabel(ATab.History[I]);
  FHistoryPopupCtrl.Show(ASide, Labels, ATab.HistoryIndex);
end;

procedure TDualPanelWindow.CloseHistoryPopup;
begin
  if Assigned(FHistoryPopupCtrl) then
    FHistoryPopupCtrl.Close;
end;

procedure TDualPanelWindow.DrawHistoryPopup;
begin
  if Assigned(FHistoryPopupCtrl) then
    FHistoryPopupCtrl.Draw(Buffer);
end;

procedure TDualPanelWindow.GotoFileLocation(const AFilePath: string);
var
  Path, Dir, Name, ArchivePath, ArchiveInner: string;
begin
  // A hit inside an archive is an entry URI: open the folder of the archive
  // that holds it and put the cursor on the entry.
  if SplitArchiveHit(AFilePath, ArchivePath, ArchiveInner) then
  begin
    Name := Trim(AFilePath);
    while Name.EndsWith('/') do
      Delete(Name, Length(Name), 1);
    Name := Copy(Name, LastDelimiter('/', Name) + 1, MaxInt);
    if Name = '' then
      Exit;
    NavigateSideTo(ActiveWorkspace.State.ActiveSide, ParentVfsUri(Trim(AFilePath)),
      True, Name);
    Exit;
  end;
  // A found directory arrives with no trailing separator from uFindVfs, but
  // strip it anyway so ExtractFilePath yields the parent either way rather
  // than the directory itself.
  Path := ExcludeTrailingPathDelimiter(Trim(AFilePath));
  if Path = '' then
    Exit;
  Dir := ExcludeTrailingPathDelimiter(ExtractFilePath(Path));
  Name := ExtractFileName(Path);
  if (Dir = '') or (Name = '') then
    Exit;
  NavigateSideTo(ActiveWorkspace.State.ActiveSide, PathToFileUri(Dir), True, Name);
end;

procedure TDualPanelWindow.ActivateCurrent;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
begin
  if GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    ActivateRow(Tab, Row);
end;

procedure TDualPanelWindow.GoToParent;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  I: Integer;
begin
  // Whatever Enter on ".." does here (a folder up, out of an archive, back
  // from search results / the Recycle Bin); at a drive root nothing, or the
  // drive menu when that option is on.
  if not GetActiveRowContext(Ws, Panel, Tab, Rows) then
    Exit;
  for I := 0 to High(Rows) do
    if Rows[I].IsParent then
    begin
      ActivateRow(Tab, Rows[I]);
      Exit;
    end;
  if FBackspaceDriveMenu and IsFileUriDriveRoot(Tab.CurrentURI) then
    ToggleDrivePopup(Ws.State.ActiveSide);
end;

procedure TDualPanelWindow.ActivateRow(const ATab: TTab; const ARow: TPanelRow);
var
  ArchiveKind: TArchiveExtensionKind;
  IsArchiveFile: Boolean;
  UserCommand, Uri, ArchiveScheme, ArchivePath, ArchiveInner: string;
  FromUri: string;
  Side: TPanelSide;
  Ws: TDualPanelWorkspaceTab;

  // A row without a URI (an error or info line) is not a file name.
  function AssocOf(const ARow: TPanelRow; out ACommand: string): TAssocAction;
  begin
    ACommand := '';
    if ARow.URI = '' then
      Exit(aaNone);
    Result := ResolveAssociationWithUserRules(ARow.Text, False, ACommand,
      FShellOpenRegistered);
  end;

begin
  Uri := ARow.URI;
  // A plugin that serves this panel's scheme may take the activation itself.
  if (not ARow.IsParent) and (ARow.URI <> '') and
     PanelPluginRegistry.TryActivate(ATab.CurrentURI, ARow.URI, ARow.IsDirectory) then
    Exit;
  // Ask the registry which extensions currently navigate as an archive
  // (built-in zip/jar/apk plus whatever a loaded plugin's manifest declared
  // - see uVfsRegistry.RegisterArchiveExtension) instead of hardcoding the
  // extension list here.
  IsArchiveFile := (ARow.URI <> '') and
    GlobalVfsRegistry.TryResolveArchive(ARow.Text, ArchiveKind, ArchiveScheme);
  case ClassifyActivateCurrent(
    IsFindUri(ATab.CurrentURI) and (not ARow.IsParent) and (ARow.URI <> ''),
    ARow.IsParent and (IsSystemFoldersUri(ATab.CurrentURI) or
      IsRecycleBinUri(ATab.CurrentURI)),
    ARow.IsDirectory or ARow.IsParent,
    IsArchiveFile,
    AssocOf(ARow, UserCommand)) of
    ackFindGoto:
      if SplitArchiveHit(ARow.URI, ArchivePath, ArchiveInner) then
        GotoFileLocation(ARow.URI)
      else
        GotoFileLocation(FileUriToPath(ARow.URI));
    ackHistoryBack:
      GoHistoryBack(False);
    ackNavigate:
      if ARow.URI <> '' then
      begin
        Side := ActiveWorkspace.State.ActiveSide;
        FromUri := ATab.CurrentURI;
        NavigateActiveTo(ARow.URI);
        Ws := ActiveWorkspace;
        MirrorPairedStep(Side, FromUri, ActiveTab(ActivePanel(Ws)).CurrentURI);
      end;
    ackZipNavigate:
      if (ArchiveKind = akPluginScheme) and (not HasArchiveChain(ARow.URI)) then
      begin
        FSkipArchivePasswordUri := '';
        FArchivePasswordRetry := False;
        NavigateActiveTo(PathToArchiveRootUri(ArchiveScheme, FileUriToPath(ARow.URI)))
      end
      else if ZipNamedFileIsOtherArchive(ARow.URI) then
        NavigateActiveTo(PathToSevenZipRootUri(FileUriToPath(ARow.URI)))
      else
        NavigateActiveTo(EnsureArchiveRootUri(ARow.URI));
    ackView:
      RunWithArchivePassword([Uri],
        procedure
        begin
          RequestOpenViewer(ReadableRowUri(ARow));
        end, True);
    ackEdit:
      RunWithArchivePassword([Uri],
        procedure
        begin
          RequestOpenEditor(ReadableRowUri(ARow));
        end, True);
    ackShell:
      if HasArchiveChain(Uri) or IsSevenZipUri(Uri) then
        RunWithArchivePassword([Uri],
          procedure
          begin
            ShellOpenArchiveEntry(Uri, ARow.Text);
          end)
      else
        ShellOpenPath(FileUriToPath(ARow.URI));
    ackCommand:
      RunUserCommandCurrent(ARow.URI, UserCommand);
  end;
end;

procedure TDualPanelWindow.SetCmdFocused(AValue: Boolean);
begin
  if Assigned(FCmdLineMgr) then
    FCmdLineMgr.Focused := AValue;
end;

function TDualPanelWindow.ClickCmdLine(ACol, ARow: Integer; AShift: TShiftState): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  EditX: Integer;
begin
  Result := False;
  if not Assigned(FCmdLineMgr) then
    Exit;
  // Same prompt width DrawCommandLine lays out (full window width).
  Ws := ActiveWorkspace;
  EditX := DualPanelCmdLineEditX(ActiveTab(ActivePanel(Ws)).CurrentURI, Area.Width);
  if ACol < EditX then
    Exit;
  FCmdLineMgr.HandleClick(ACol - EditX, ssShift in AShift);
  Result := True;
end;

procedure TDualPanelWindow.OpenCmdHistoryPopup;
var
  Ws: TDualPanelWorkspaceTab;
  EditX: Integer;
begin
  if not Assigned(FCmdLineMgr) or FConsoleMode then
    Exit;
  // The list opens above the command line (CmdLineRow).
  Ws := ActiveWorkspace;
  EditX := DualPanelCmdLineEditX(ActiveTab(ActivePanel(Ws)).CurrentURI, Area.Width);
  FCmdLineMgr.HistoryPopup.Open(FCmdLineMgr.GetHistoryItems, FCmdLineMgr.Text,
    CmdLineRow(Area.Height), EditX, Area.Width - 1, Area.Width, Area.Height);
  NotifyChanged;
end;

procedure TDualPanelWindow.ShowCmdHistorySuggestions(const AItems: TArray<string>);
var
  Ws: TDualPanelWorkspaceTab;
  EditX: Integer;
begin
  if not Assigned(FCmdLineMgr) or FConsoleMode then
    Exit;
  Ws := ActiveWorkspace;
  EditX := DualPanelCmdLineEditX(ActiveTab(ActivePanel(Ws)).CurrentURI, Area.Width);
  FCmdLineMgr.HistoryPopup.OpenSuggestions(AItems, CmdLineRow(Area.Height), EditX,
    Area.Width - 1, Area.Width, Area.Height);
  NotifyChanged;
end;

function TDualPanelWindow.ClickCmdHistoryPopup(ACol, ARow: Integer): Boolean;
var
  Picked: string;
  Valid: Boolean;
begin
  Result := False;
  if not Assigned(FCmdLineMgr) or not FCmdLineMgr.HistoryPopup.Visible then
    Exit;
  Result := FCmdLineMgr.HistoryPopup.HandleClick(ACol, ARow, Picked, Valid);
  if Valid then
    FCmdLineMgr.PickFromHistory(Picked);
  NotifyChanged;
end;

// Space on an empty command line selects like Insert; with text in the
// command line it stays a space.
function TDualPanelWindow.TrySpaceSelect(AKeyChar: Char; AShift: TShiftState): Boolean;
begin
  Result := FSpaceSelects and (AKeyChar = ' ') and (AShift = []) and
    Assigned(FCmdLineMgr) and (FCmdLineMgr.Text = '');
  if Result then
    ToggleInsertSelect;
end;

// Vim-style panel navigation on an empty command line: j/k move, h goes to
// the parent folder, l opens, g/G jump to the ends, / starts the quick search
// and : puts the focus on the command line.
function TDualPanelWindow.TryVimKey(AKeyChar: Char; AShift: TShiftState): Boolean;
begin
  Result := FVimKeys and (AShift - [ssShift] = []) and
    Assigned(FCmdLineMgr) and (FCmdLineMgr.Text = '') and
    CharInSet(AKeyChar, ['j', 'k', 'h', 'l', 'g', 'G', '/', ':']);
  if not Result then
    Exit;
  case AKeyChar of
    'j': MoveCursor(1);
    'k': MoveCursor(-1);
    'h': GoToParent;
    'l': ActivateCurrent;
    'g': MoveCursor(-100000);
    'G': MoveCursor(100000);
    '/':
      StartQuickSearch;
    ':':
      FocusCommandLine;
  end;
end;

function TDualPanelWindow.HandleCmdLineInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  if TrySpaceSelect(AKeyChar, AShift) then
  begin
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  if Assigned(FCmdLineMgr) then
    Result := FCmdLineMgr.HandleInput(AKey, AShift, AKeyChar)
  else
    Result := False;
end;

procedure TDualPanelWindow.FocusCommandLine;
begin
  if FConsoleMode then
    Exit;
  if Assigned(FCmdLineMgr) then
    FCmdLineMgr.Focus;
end;

procedure TDualPanelWindow.ClearCommandLine;
begin
  if FConsoleMode then
    Exit;
  if Assigned(FCmdLineMgr) then
    FCmdLineMgr.Clear;
end;

procedure TDualPanelWindow.SetCursorVisible(AVisible: Boolean);
begin
  if FCursorVisible = AVisible then
    Exit;
  FCursorVisible := AVisible;
  Invalidate;
  if Assigned(FOnContentChanged) then
    FOnContentChanged(Self);
end;

procedure TDualPanelWindow.SetConsoleMode(AValue: Boolean);
begin
  if FConsoleMode = AValue then
    Exit;
  FConsoleMode := AValue;
  if Assigned(FCmdLineMgr) then
    FCmdLineMgr.ConsoleMode := AValue;
  if AValue then
    SetCmdFocused(False);
  NotifyChanged;
end;

procedure TDualPanelWindow.OpenStub(AKind: TStubKind; const ATitle, ADetail: string);
begin
  if Assigned(FMenus) then
    FMenus.OpenStub(AKind, ATitle, ADetail);
end;

procedure TDualPanelWindow.CloseStub;
begin
  // Only cancel an in-flight folder-size job; other stubs must not bump Gen.
  if Assigned(FFolderSizeMgr) and FFolderSizeMgr.IsActive then
    CancelFolderSize;
  if Assigned(FCompare) then
    FCompare.Cancel;
  if Assigned(FMenus) then
    FMenus.CloseStub;
end;

procedure TDualPanelWindow.CloseTransientUiBeforeDialog;
begin
  CloseFolderTree;
  if Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible then
    CloseDrivePopup;
  if Assigned(FMenus) and FMenus.UserMenuVisible then
    CloseUserMenu;
  if Assigned(FMenus) and FMenus.SortMenuVisible then
    CloseSortMenu;
  if Assigned(FMenus) and FMenus.ColumnModeMenuVisible then
    CloseColumnModeMenu;
  if Assigned(FMenus) and FMenus.StubVisible then
    CloseStub;
  SetCmdFocused(False);
end;

procedure TDualPanelWindow.DrawStub;
begin
  if Assigned(FMenus) then
    FMenus.DrawStub(Buffer, Area.Width, Area.Height);
end;

function TDualPanelWindow.HandleStubInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  if not Assigned(FMenus) or not FMenus.StubVisible then
    Exit(False);
  // Esc/Enter must go through CloseStub (CancelFolderSize), same as click-away.
  if (AKey = vkEscape) or (AKey = vkReturn) then
  begin
    CloseStub;
    NotifyChanged;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  Result := FMenus.HandleStubInput(AKey, AShift, AKeyChar);
end;

procedure TDualPanelWindow.DialogChanged(Sender: TObject);
begin
  if (FDialogKind = hdkDirSync) and Assigned(FDirSync) then
    FDirSync.NotifyDialogChanged;
  if FDialogKind = hdkHost then
    HostDialogChanged;
  if (FDialogKind = hdkSearch) and Assigned(FSearchDlg) then
    FSearchDlg.NotifyDialogChanged;
  NotifyChanged;
end;

// A live plugin dialog: the plugin sees the values after every change and
// answers with what to show (see PluginShowDialogLive).
procedure TDualPanelWindow.HostDialogChanged;
var
  Values: string;
begin
  if FHostDialogInChange or not Assigned(FHostDialogChange) or not FDialog.Visible then
    Exit;
  Values := FDialog.GetValuesJson;
  if Values = FHostDialogLastValues then
    Exit;
  FHostDialogInChange := True;
  try
    ApplyHostDialogUpdates(FHostDialogChange(Values));
    if FDialog.Visible then
      FHostDialogLastValues := FDialog.GetValuesJson;
  finally
    FHostDialogInChange := False;
  end;
end;

procedure TDualPanelWindow.ApplyHostDialogUpdates(const AJson: string);
var
  Update: TDialogLiveUpdate;
  I: Integer;
begin
  if not TryParseDialogLiveUpdate(AJson, Update) then
    Exit;
  FDialog.BeginUpdate;
  try
    for I := 0 to High(Update.Labels) do
      FDialog.SetLabelText(Update.Labels[I].Id, Update.Labels[I].Text);
    for I := 0 to High(Update.Lists) do
    begin
      FDialog.SetListItems(Update.Lists[I].Id, Update.Lists[I].Items,
        Update.Lists[I].Selected);
      FDialog.SetListAccents(Update.Lists[I].Id, Update.Lists[I].Accents);
    end;
  finally
    FDialog.EndUpdate;
  end;
end;

procedure TDualPanelWindow.DialogCommand(const AControlId, AValuesJson: string);
var
  Kind: THostDialogKind;
  Fields: TDialogCommandFields;
  Ops: TJobUiDialogCmdOps;
begin
  Kind := FDialogKind;
  Fields := ReadDialogCommandFields(FDialog);
  Ops := Default(TJobUiDialogCmdOps);
  if Assigned(FJobDialogs) then
    Ops.TryOverwriteRename :=
      function(const AId: string): Boolean
      begin
        Result := FJobDialogs.TryHandleOverwriteRename(AId);
      end;
  Ops.RequestStop :=
    procedure
    begin
      HostRequestJobStop;
    end;
  Ops.HandleJobListAction :=
    function(const AId: string): Boolean
    begin
      Result := HandleJobListAction(AId);
    end;
  Ops.JobListSelectedIndex :=
    function: Integer
    begin
      Result := FDialog.GetListSelectedIndex('jobs');
    end;
  Ops.RequestJobListCancel :=
    procedure(AIndex: Integer; AAll: Boolean)
    begin
      RequestJobListCancel(AIndex, AAll);
    end;
  Ops.AnswerStopConfirm :=
    procedure(AAccepted: Boolean)
    begin
      AnswerStopConfirm(AAccepted);
    end;
  Ops.AfterEarly :=
    procedure
    begin
      NotifyChanged;
    end;
  if (Kind = hdkOverwriteAsk) and Assigned(FJobs) and
     DialogCmdIs(AControlId, cDlgCmdCompare) then
  begin
    if TryCompareOverwriteAsk then
      NotifyChanged;
    Exit;
  end;
  Ops.AfterStopConfirm :=
    procedure
    begin
      NotifyChanged;
      FlushDirWatchPending;
      FlushPendingJobAsk;
    end;
  if JobUiTryConsumeDialogCommand(Kind, AControlId, Assigned(FJobs),
     Assigned(FJobs) and (FJobs.Phase = pjpRunning), Ops) then
    Exit;
  // Close after reading fields, but run job confirm before Close's Notify
  // re-enters paint with Phase still at pjpConfirm and dialog gone.
  FDialogKind := hdkNone;
  if not DispatchDialogCommand(Kind, AControlId, AValuesJson, Fields) then
    Exit;
  // The Copy / Move dialog stays up when the destination is refused; it keeps
  // its kind so it is still drawn and its buttons still work.
  JobUiKeepConfirmIfDialogStayed(Kind, FDialogKind, FDialog);
  NotifyChanged;
  FlushDirWatchPending;
  FlushPendingJobAsk;
end;

function TDualPanelWindow.DispatchDialogCommand(AKind: THostDialogKind;
  const AControlId, AValuesJson: string; const AFields: TDialogCommandFields): Boolean;
var
  HostCmd: TProc<string, string>;
  ReturnRow: Integer;
  PickField, Values: string;
begin
  Result := True;
  case AKind of
    hdkMkDir, hdkNewFile, hdkRename, hdkCopyInPlace, hdkSelectMask,
    hdkUnselectMask, hdkCreateLink, hdkEditLink, hdkSetAttributes:
      Result := FFileOps.DispatchCommand(AKind, AControlId);
    hdkOverwriteRename, hdkOverwriteAsk, hdkDeleteError, hdkIOError, hdkJobConfirm,
    hdkJobList, hdkJobProgress:
      Result := FJobDialogs.DispatchCommand(AKind, AControlId, AFields);
    hdkSearch:
      Result := FSearchDlg.DispatchCommand(AControlId, AFields);
    hdkDatePicker:
      Result := FSearchDlg.DispatchDatePickerCommand(AControlId);
    hdkFindPipeline:
      Result := FSearchDlg.DispatchPipelineCommand(AControlId);
    hdkHelp:
      FDialog.Close;
    hdkPluginList:
      Result := HandlePluginListCommand(AControlId);
    hdkPluginInfo:
      Result := HandlePluginInfoCommand(AControlId);
    hdkPluginPerms:
      Result := HandlePluginPermsCommand(AControlId);
    hdkFolderHistory:
      Result := FFolderHistory.DispatchCommand(AControlId);
    hdkPanelFilter:
      Result := HandlePanelFilterCommand(AControlId);
    hdkConsoleSave:
      Result := HandleConsoleSaveCommand(AControlId, AFields);
    hdkSettingsExport, hdkSettingsImport:
      Result := HandleSettingsFileCommand(AKind, AControlId, AFields);
    hdkConfigLocation:
      Result := HandleConfigLocationCommand(AControlId);
    hdkTheme, hdkThemeNew, hdkThemeName, hdkThemeDelete, hdkThemeEditor,
    hdkThemeItems, hdkThemeColors, hdkThemeText, hdkThemeChoice, hdkThemePicker:
      Result := FThemeDlg.DispatchCommand(AKind, AControlId);
    hdkColumnsConfig, hdkMaskGroups, hdkDisplay, hdkInterface, hdkTerminalProfile, hdkConsoleProfile,
    hdkTerminalEnv,
    hdkExternalTools, hdkMarkdownColors, hdkMarkdownImport, hdkMarkdownPicker:
      begin
        Result := FSettings.DispatchCommand(AKind, AControlId);
        if (AKind = hdkColumnsConfig) and DialogCmdIsAccept(AControlId) then
          SyncPanelScrollAfterLayout;
      end;
    hdkCmdHistory:
      Result := FCmdHistory.DispatchCommand(AControlId);
    hdkFileHistory:
      Result := FFileHistory.DispatchCommand(AControlId);
    hdkCommandPalette:
      Result := FPalette.DispatchCommand(AControlId);
    hdkFolderHotlist, hdkFolderHotlistAdd, hdkFolderHotlistRename:
      Result := FFolderHotlist.DispatchCommand(AKind, AControlId);
    hdkWorkspaceLibrary, hdkWorkspaceSave, hdkWorkspaceRename, hdkWorkspaceConfirm:
      Result := FWorkspaceLibrary.DispatchCommand(AKind, AControlId);
    hdkSshConnections, hdkSshConnectionEdit, hdkSshConnectionConfirm:
      Result := FSshConnections.DispatchCommand(AKind, AControlId);
    hdkAssociations, hdkAssociationEdit, hdkAssociationConfirm:
      Result := FUserAssociations.DispatchCommand(AKind, AControlId);
    hdkUserMenuEdit, hdkUserMenuConfirm, hdkUserMenuPrompt:
      Result := FUserMenuHost.DispatchCommand(AKind, AControlId);
    hdkColorCoding, hdkColorCodingEdit, hdkColorPicker:
      Result := FColorCoding.DispatchCommand(AKind, AControlId);
    hdkKeymap, hdkKeymapEdit:
      Result := FKeymapDlg.DispatchCommand(AKind, AControlId);
    hdkCompareResult:
      HandleCompareResultCommand(AControlId);
    hdkHostColorPicker:
      FinishHostColorPick(AControlId);
    hdkHost:
      if DialogCmdIsPick(AControlId, PickField) then
        // The button of a color field: the picker comes up and the dialog returns
        // with the chosen color; the plugin sees only the final answer.
        BeginHostColorPick(PickField)
      else
      begin
        // Enter on the default button reaches here without the values; read them
        // before Close drops the controls.
        Values := AValuesJson;
        if Values = '' then
          Values := FDialog.GetValuesJson;
        FDialog.Close;
        HostCmd := FHostDialogCommand;
        FHostDialogCommand := nil;
        FHostDialogChange := nil;
        if Assigned(HostCmd) then
          HostCmd(AControlId, Values);
        // A plugin's settings dialog is over: back to the Plugins list, unless the
        // plugin chained another dialog (the list waits for that one).
        if (FPluginListReturnRow >= 0) and not FDialog.Visible then
        begin
          ReturnRow := FPluginListReturnRow;
          FPluginListReturnRow := -1;
          ShowPluginList(ReturnRow);
        end;
      end;
    hdkDirSync:
      Result := FDirSync.DispatchCommand(AControlId, AFields);
    hdkArchivePassword:
      begin
        HandleArchivePasswordCommand(AControlId, AFields.Password);
        Result := True;
      end;
    hdkTmpSaveList:
      begin
        FDialog.Close;
        if not DialogCmdIsReject(AControlId) then
          ConfirmTmpSaveList(AFields.Name);
      end;
    hdkWorkspaceTabRename:
      begin
        FDialog.Close;
        if not DialogCmdIsReject(AControlId) then
          ApplyWorkspaceTabTitle(AFields.Name);
      end;
    hdkCompareOptions:
      DispatchCompareOptionsCommand(AControlId);
  else
    FDialog.Close;
  end;
end;

procedure TDualPanelWindow.BeginMkDir;
begin
  if ActivePanelIsTmp then
    TmpRemoveSelected
  else
    FFileOps.BeginMkDir(HostGetDisplaySettings.CreateNameMode);
end;

procedure TDualPanelWindow.BeginNewFile;
begin
  FFileOps.BeginNewFile(HostGetDisplaySettings.CreateNameMode);
end;

procedure TDualPanelWindow.ConfirmNewFile(const AName: string);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  URI, Folder, CleanName, SelectName, ErrorMsg, Path, Select: string;
begin
  if not TDualPanelOperationsController.ValidateFolderSegments(AName, CleanName, SelectName, ErrorMsg) then
  begin
    OpenStub(skShellInfo, 'New file failed', ErrorMsg);
    Exit;
  end;

  Ws := ActiveWorkspace;
  Panel := ActivePanel(Ws);
  Folder := ActiveTab(Panel).CurrentURI;
  if HasArchiveChain(Folder) or IsFindUri(Folder) then
  begin
    OpenStub(skShellInfo, 'New file failed', 'Cannot create file here');
    Exit;
  end;
  URI := JoinFileUri(Folder, CleanName);
  Path := FileUriToPath(URI);
  // Do not touch the disk here. Writing an empty file (and TEncoding.UTF8's
  // BOM) made Discard from AskSave leave the file behind. The editor opens
  // a not-yet-created path as an empty buffer; SaveAsync creates it.
  // Quotes are not part of the disk name, so a quoted name that matches a
  // file already there opens that file.
  if (Path <> '') and TFile.Exists(WinApiPath(Path)) then
    OpenStub(skShellInfo, T('ui.newFile.existsTitle', 'New file'),
      T('ui.newFile.existsMsg', 'File already exists'));
  // A name with a separator is not a row of this folder.
  if Pos(PathDelim, CleanName) = 0 then
  begin
    if Path <> '' then
      Select := ExtractFileName(Path)
    else
      Select := SelectName;
    ArmPendingSelect(Ws.State.ActiveSide, Select, Folder, True);
  end;
  RequestOpenEditor(URI);
  NotifyChanged;
end;

function TDualPanelWindow.DialogVisible: Boolean;
begin
  Result := Assigned(FDialog) and FDialog.Visible;
end;

procedure TDualPanelWindow.ConfirmMkDir(const AName: string);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  URI, Folder, CleanName, SelectName, ErrorMsg: string;
begin
  if not TDualPanelOperationsController.ValidateFolderSegments(AName, CleanName, SelectName, ErrorMsg) then
  begin
    OpenStub(skShellInfo, 'MkDir failed', ErrorMsg);
    Exit;
  end;

  Ws := ActiveWorkspace;
  Panel := ActivePanel(Ws);
  Folder := ActiveTab(Panel).CurrentURI;
  if HasArchiveChain(Folder) or IsFindUri(Folder) then
  begin
    OpenStub(skShellInfo, 'MkDir failed', 'Cannot create folder here');
    Exit;
  end;
  URI := JoinFileUri(Folder, CleanName);
  if FJobs.RestoreCoveringJob([URI]) then
    Exit;
  // SelectName is the first segment: that is the new row of this folder,
  // including when the name creates folders under it.
  ArmPendingSelect(Ws.State.ActiveSide, SelectName, Folder, True);
  FPendingSelectUntilCreated := True;
  RunMkDir(FVfs, URI, SelectName, True);
end;

procedure TDualPanelWindow.RunMkDir(const AVfs: IVirtualFileSystem;
  const AURI, ASelectName: string; AMayElevate: Boolean);
var
  Life: ILifeFlag;
  Folder: string;
  Side: TPanelSide;
begin
  Life := FLife;
  Folder := FPendingSelectFolder;
  Side := FPendingSelectSide;
  AVfs.CreateDirectoryAsync(AURI, nil,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      if not Life.Alive then
        Exit;
      if ASuccess then
      begin
        // The next listing is the one that can show the folder. Misses from
        // the listings started before this return do not count.
        if FPendingSelectPinned and (FPendingSelectSide = Side) and
           SameText(FPendingSelectName, ASelectName) then
        begin
          FPendingSelectUntilCreated := False;
          FPendingSelectMisses := 0;
        end;
        ReloadPanelsTouching([FileUriToPath(AURI)]);
        NotifyChanged;
        Exit;
      end;
      ClearPendingSelect;
      if AMayElevate and (AError.Code = vecAccessDenied) and CanElevateLocal(AURI) then
        OfferElevated(
          procedure
          begin
            ArmPendingSelect(Side, ASelectName, Folder, True);
            FPendingSelectUntilCreated := True;
            RunMkDir(FElevatedIntf, AURI, ASelectName, False);
          end)
      else if AError.Message <> '' then
        OpenStub(skShellInfo, 'MkDir failed', AError.Message)
      else
        OpenStub(skShellInfo, 'MkDir failed', 'Unknown error');
    end);
end;

procedure TDualPanelWindow.BeginCreateLink;
begin
  FFileOps.BeginCreateLink;
end;

procedure TDualPanelWindow.BeginEditLink;
begin
  if HostInPanelsWorkspace then
    FFileOps.BeginEditLink;
end;

procedure TDualPanelWindow.LinksRelative;
begin
  ConvertLinks(True);
end;

procedure TDualPanelWindow.LinksAbsolute;
begin
  ConvertLinks(False);
end;

procedure TDualPanelWindow.ConfirmEditLink(const APath, ATarget: string);
var
  Life: ILifeFlag;
  Ws: TDualPanelWorkspaceTab;
  FolderUri: string;
begin
  Life := FLife;
  Ws := ActiveWorkspace;
  FolderUri := ActiveTab(ActivePanel(Ws)).CurrentURI;
  TThread.CreateAnonymousThread(
    procedure
    var
      Err: TVfsError;
      Ok: Boolean;
    begin
      Ok := SetLinkTarget(APath, ATarget, Err);
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Exit;
          if not Ok then
            OpenStub(skShellInfo, T('ui.editLink.failedTitle', 'Edit link failed'), Err.Message);
          ReloadSidesShowing(FolderUri);
          NotifyChanged;
        end);
    end).Start;
end;

procedure TDualPanelWindow.ConvertLinks(ARelative: Boolean);
var
  Life: ILifeFlag;
  Ws: TDualPanelWorkspaceTab;
  Uri, Path, FolderUri: string;
  Paths: TArray<string>;
begin
  if not CanStartOperation or not HostInPanelsWorkspace then
    Exit;
  SetLength(Paths, 0);
  for Uri in CollectActiveSources do
  begin
    if HasArchiveChain(Uri) then
      Continue;
    Path := FileUriToPath(Uri);
    if Path <> '' then
      Paths := Paths + [Path];
  end;
  if Length(Paths) = 0 then
    Exit;
  Life := FLife;
  Ws := ActiveWorkspace;
  FolderUri := ActiveTab(ActivePanel(Ws)).CurrentURI;
  TThread.CreateAnonymousThread(
    procedure
    var
      Err: TVfsError;
      P, Target, NewTarget, FirstError, Title, Summary: string;
      Kind: TLinkKind;
      Changed, Kept, Failed: Integer;
      Convertible: Boolean;
    begin
      Changed := 0;
      Kept := 0;
      Failed := 0;
      FirstError := '';
      for P in Paths do
      begin
        if not ReadLinkInfo(P, Target, Kind) then
        begin
          Inc(Kept);
          Continue;
        end;
        if ARelative then
          Convertible := (Kind <> lkJunction) and RelativeLinkTarget(P, Target, NewTarget)
        else
        begin
          NewTarget := AbsoluteLinkTarget(P, Target);
          Convertible := NewTarget <> '';
        end;
        if not Convertible or (NewTarget = Target) then
          Inc(Kept)
        else if SetLinkTarget(P, NewTarget, Err) then
          Inc(Changed)
        else
        begin
          Inc(Failed);
          if FirstError = '' then
            FirstError := Err.Message;
        end;
      end;
      if ARelative then
        Title := T('ui.convertLinks.relativeTitle', 'Make links relative')
      else
        Title := T('ui.convertLinks.absoluteTitle', 'Make links absolute');
      Summary := T('ui.convertLinks.summary', 'Changed: %d. Left as they are: %d. Failed: %d.',
        [Changed, Kept, Failed]);
      if FirstError <> '' then
        Summary := Summary + sLineBreak + FirstError;
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Exit;
          ReloadSidesShowing(FolderUri);
          // A clean run is seen in the panel; a stub reports anything else.
          if (Failed > 0) or (Kept > 0) or (Changed = 0) then
            OpenStub(skShellInfo, Title, Summary);
          NotifyChanged;
        end);
    end).Start;
end;

procedure TDualPanelWindow.BeginSetAttributes;
var
  Uris, Paths: TArray<string>;
  URI, Path: string;
  N: Integer;
begin
  if not CanStartOperation then
    Exit;
  if not HostInPanelsWorkspace then
    Exit;
  Uris := CollectActiveSources;
  SetLength(Paths, 0);
  for URI in Uris do
  begin
    if IsVirtualDirWatchUri(URI) or IsRecycleBinUri(URI) or IsSystemFoldersUri(URI) then
      Continue;
    Path := FileUriToPath(URI);
    if Path = '' then
      Continue;
    N := Length(Paths);
    SetLength(Paths, N + 1);
    Paths[N] := Path;
  end;
  if Length(Paths) = 0 then
  begin
    OpenStub(skShellInfo, 'Set attributes', 'Not available here');
    Exit;
  end;
  FFileOps.BeginSetAttributes(Paths);
end;

procedure TDualPanelWindow.ShowAttributesDialog;
begin
  BeginSetAttributes;
end;

procedure TDualPanelWindow.HostSystemProperties(APaths: TArray<string>);
begin
  if Assigned(FOnShowProperties) then
    FOnShowProperties(APaths);
end;

// A volume the platform can describe (device, file system, mount options)
// gets its information dialog; the others open the attributes of the root.
procedure TDualPanelWindow.HostDriveAttributes(const APath: string);
var
  Drive: TDriveInfo;
begin
  if (APath = '') or not CanStartOperation or not HostInPanelsWorkspace then
    Exit;
  for Drive in CachedDriveInfo(nil) do
    if SameText(Drive.RootPath, APath) and (Drive.Device <> '') then
    begin
      FPluginInfoRow := -1;
      FPluginInfoHelp := '';
      FDialogKind := hdkPluginInfo;
      FDialog.Open(BuildPluginInfoDialog(Drive.RootPath, DriveInfoLines(Drive), False),
        DialogCommand);
      NotifyChanged;
      Exit;
    end;
  FFileOps.BeginSetAttributes([APath]);
end;

// Always asks first: taking a drive offline in the middle of a copy, or by a
// stray Del, would cost the user data.
procedure TDualPanelWindow.HostDriveDisconnect(const AInfo: TDriveInfo);
var
  Info: TDriveInfo;
begin
  if not HostInPanelsWorkspace then
    Exit;
  Info := AInfo;
  if not ShowHostDialog(BuildConfirmDialog(
       T('ui.drivePopup.disconnectTitle', 'Disconnect drive'),
       T('ui.drivePopup.disconnectQuestion', 'Disconnect %s?', [DriveCaption(Info)])),
     procedure(AControlId, AValuesJson: string)
     begin
       if DialogCmdIsAccept(AControlId) then
         DisconnectDriveNow(Info);
     end, 'drives.md') then
    Notice(T('ui.drivePopup.disconnectBusy', 'Close the open dialog first'), '', tkWarning);
end;

procedure TDualPanelWindow.DisconnectDriveNow(const AInfo: TDriveInfo);
var
  Info: TDriveInfo;
  Side: TPanelSide;
  Life: ILifeFlag;
begin
  Info := AInfo;
  Life := FLife;
  // A panel standing on the drive leaves it first: its listing and folder
  // watch would keep the volume busy.
  for Side := Low(TPanelSide) to High(TPanelSide) do
    if (Info.Letter <> #0) and
       (DriveLetterFromPath(FileUriToPath(HostPanelPath(Side))) = Info.Letter) then
      NavigateSideTo(Side, PathToFileUri(TPath.GetHomePath));
  Notice(T('ui.drivePopup.disconnecting', 'Disconnecting %s...'), DriveCaption(Info));
  TThread.CreateAnonymousThread(
    procedure
    var
      Error: string;
      Done: Boolean;
    begin
      Sleep(300);
      Done := PlatformDisconnectDrive(Info, Error);
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Exit;
          ForceRefreshDriveInfo(nil);
          if Done then
            Notice(T('ui.drivePopup.disconnected', '%s disconnected'), DriveCaption(Info))
          else
            Notice(T('ui.drivePopup.disconnectFailed', 'Could not disconnect %s: %s',
              [DriveCaption(Info), Error]), '', tkWarning);
          NotifyChanged;
        end);
    end).Start;
end;

procedure TDualPanelWindow.ShowProperties;
var
  Uris, Paths: TArray<string>;
begin
  if not HostInPanelsWorkspace then
    Exit;
  Uris := CollectActiveSources;
  if Length(Uris) = 0 then
    Exit; // ".." with nothing selected
  // Selection, else the cursor item; only real local / network paths --
  // archives, SFTP, Recycle Bin, System folders and find results have no
  // shell item to show.
  Paths := FileUrisToLocalPaths(Uris);
  if Length(Paths) = 0 then
  begin
    OpenStub(skShellInfo, T('ui.properties.title', 'Properties'),
      T('ui.properties.unavailable', 'Only for files and folders on disk'));
    Exit;
  end;
  if Assigned(FOnShowProperties) then
    FOnShowProperties(Paths);
end;

procedure TDualPanelWindow.ShowShellContextMenu;
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Tab: TTab;
  Uris, Paths: TArray<string>;
  Col, Row: Integer;
begin
  if not HostInPanelsWorkspace then
    Exit;
  Ws := ActiveWorkspace;
  Side := Ws.State.ActiveSide;
  Tab := ActiveTab(ActivePanel(Ws));
  Uris := CollectActiveSources;
  // ".." with nothing selected: the menu of the folder being shown.
  if Length(Uris) = 0 then
    Uris := [Tab.CurrentURI];
  Paths := FileUrisToLocalPaths(Uris);
  if Length(Paths) = 0 then
  begin
    OpenStub(skShellInfo, T('ui.shellMenu.title', 'Context menu'),
      T('ui.properties.unavailable', 'Only for files and folders on disk'));
    Exit;
  end;
  // Anchor: the start of the cursor row; the panel's top-left corner when
  // the cursor is scrolled out of view.
  if not PanelListIndexCell(PanelListBounds(HostPanelBounds(Side)),
    ActivePanel(Ws).ColumnMode, Tab.ScrollOffset, Tab.CursorIndex, Col, Row, ListColCountForSide(Side)) then
  begin
    Col := HostPanelBounds(Side).Left + 1;
    Row := HostPanelBounds(Side).Top + 1;
  end;
  if Assigned(FOnShellContextMenu) then
    FOnShellContextMenu(Paths, Col, Row)
  else
    ShowOpenWithMenu(Paths);
end;

// Without a system context menu the applications registered for the type of
// the first file are offered in a popup.
procedure TDualPanelWindow.ShowOpenWithMenu(const APaths: TArray<string>);
var
  Apps: TArray<TOpenWithApp>;
  Root, Item: TUserMenuItem;
  I: Integer;
begin
  Apps := ShellOpenWithApps(APaths);
  if Length(Apps) = 0 then
  begin
    OpenStub(skShellInfo, T('ui.openWith.title', 'Open with'),
      T('ui.openWith.none', 'No application found for this file'));
    Exit;
  end;
  Root := TUserMenuItem.Create(umkSubmenu);
  for I := 0 to High(Apps) do
  begin
    Item := TUserMenuItem.Create(umkCommand);
    Item.Caption := Apps[I].Name;
    Item.Command := Apps[I].Command;
    if I < 9 then
      Item.HotKey := IntToStr(I + 1);
    Root.Items.Add(Item);
  end;
  CloseTransientUiBeforeDialog;
  FUserMenuHost.ShowTransient(Root, T('ui.openWith.title', 'Open with'));
end;

procedure TDualPanelWindow.ApplySetAttributes(const APaths: TArray<string>;
  const APlan: TFileAttrPlan);
var
  Life: ILifeFlag;
  CapturedPaths: TArray<string>;
  CapturedPlan: TFileAttrPlan;
begin
  Life := FLife;
  CapturedPaths := Copy(APaths);
  CapturedPlan := APlan;
  TThread.CreateAnonymousThread(
    procedure
    var
      Ok, Fail: Integer;
      FirstPath, FirstErr, Stub: string;
    begin
      ApplyFileAttrRoots(CapturedPaths, CapturedPlan, Ok, Fail, FirstPath, FirstErr);
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Exit;
          ReloadPanelsTouching(CapturedPaths);
          NotifyChanged;
          if Fail > 0 then
          begin
            Stub := Format('%d ok, %d failed. %s: %s',
              [Ok, Fail, ExtractFileName(FirstPath), FirstErr]);
            OpenStub(skShellInfo, 'Set attributes', Stub);
          end;
        end);
    end).Start;
end;

function LinkFailedTitle: string;
begin
  Result := T('ui.createLink.failedTitle', 'Create link failed');
end;

procedure TDualPanelWindow.ConfirmCreateLink(const ALinkName, ATarget: string;
  AKind: TLinkKind; ARelative: Boolean);
var
  Life: ILifeFlag;
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  URI, LinkPath, TargetPath, CleanName, SelectName, ErrorMsg, Relative: string;
begin
  Life := FLife;
  if not TDualPanelOperationsController.ValidateFolderSegments(ALinkName, CleanName,
     SelectName, ErrorMsg) then
  begin
    OpenStub(skShellInfo, LinkFailedTitle, ErrorMsg);
    Exit;
  end;
  Ws := ActiveWorkspace;
  Side := LinkSide;
  URI := LinkFolderUri;
  if HasArchiveChain(URI) or IsFindUri(URI) then
  begin
    OpenStub(skShellInfo, LinkFailedTitle, T('ui.createLink.notHere', 'Cannot create a link here'));
    Exit;
  end;
  LinkPath := FileUriToPath(JoinFileUri(URI, CleanName));
  TargetPath := Trim(ATarget);
  if (LinkPath = '') or (TargetPath = '') then
  begin
    OpenStub(skShellInfo, LinkFailedTitle, T('ui.createLink.nameAndTarget', 'Name and target are required'));
    Exit;
  end;
  if ARelative then
  begin
    // Hard links and junctions store no path text to keep relative.
    if not (AKind in [lkSymlinkFile, lkSymlinkDir]) then
    begin
      OpenStub(skShellInfo, LinkFailedTitle,
        T('ui.createLink.relativeSymlinkOnly', 'Only a symbolic link can have a relative target'));
      Exit;
    end;
    if not RelativeLinkTarget(LinkPath, TargetPath, Relative) then
    begin
      OpenStub(skShellInfo, LinkFailedTitle,
        T('ui.editLink.noRelative', 'No relative path: the target is on another drive'));
      Exit;
    end;
    TargetPath := Relative;
  end;
  ArmPendingSelect(Side, SelectName, '', False);
  // Link creation is a single fast filesystem-metadata call - not routed
  // through IVirtualFileSystem (local-disk only, no VFS scheme needs it) -
  // but still off the UI thread per the "no blocking I/O on the UI thread"
  // invariant, same as CreateDirectoryAsync above.
  TThread.CreateAnonymousThread(
    procedure
    var
      Err: TVfsError;
      Ok: Boolean;
    begin
      Ok := CreateFileLink(LinkPath, TargetPath, AKind, Err);
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Exit;
          if not Ok then
          begin
            ClearPendingSelect;
            if Err.Message <> '' then
              OpenStub(skShellInfo, LinkFailedTitle, Err.Message)
            else
              OpenStub(skShellInfo, LinkFailedTitle, T('ui.createLink.unknownError', 'Unknown error'));
          end
          else
          begin
            ReloadSidesShowing(URI);
            NotifyChanged;
          end;
        end);
    end).Start;
end;

procedure TDualPanelWindow.CompareFolders;
begin
  FCompare.CompareFolders;
end;

procedure TDualPanelWindow.DispatchCompareOptionsCommand(const AControlId: string);
begin
  FCompare.DispatchOptionsCommand(AControlId);
end;

procedure TDualPanelWindow.BeginCompareFiles;
begin
  FCompare.BeginFiles;
end;

procedure TDualPanelWindow.HandleCompareResultCommand(const AControlId: string);
begin
  FCompare.HandleResultCommand(AControlId);
end;

procedure TDualPanelWindow.DiffViewerClosed(Sender: TObject);
begin
  FCompare.ViewerClosed;
end;

function TDualPanelWindow.TryCompareOverwriteAsk: Boolean;
begin
  Result := FCompare.TryOverwriteAsk;
end;

constructor TCompareWindowHost.Create(AWindow: TDualPanelWindow);
begin
  inherited Create;
  FWindow := AWindow;
end;

function TCompareWindowHost.CanStartOperation: Boolean;
begin
  Result := FWindow.CanStartOperation;
end;

function TCompareWindowHost.ActiveWorkspace: TDualPanelWorkspaceTab;
begin
  Result := FWindow.ActiveWorkspace;
end;

procedure TCompareWindowHost.SaveActiveWorkspace(const AWs: TDualPanelWorkspaceTab);
begin
  FWindow.SaveActiveWorkspace(AWs);
end;

function TCompareWindowHost.CompareDialogVisible: Boolean;
begin
  Result := Assigned(FWindow.FDialog) and FWindow.FDialog.Visible;
end;

procedure TCompareWindowHost.OpenCompareDialog(AKind: THostDialogKind;
  const ADecl: TDialogDeclaration);
begin
  FWindow.FDialogKind := AKind;
  FWindow.FDialog.Open(ADecl, FWindow.DialogCommand);
end;

procedure TCompareWindowHost.CloseCompareDialog;
begin
  FWindow.FDialog.Close;
end;

procedure TCompareWindowHost.ClearCompareDialog;
begin
  FWindow.FDialogKind := hdkNone;
  FWindow.FDialog.Close;
end;

function TCompareWindowHost.CompareCheckbox(const AId: string): Boolean;
begin
  Result := FWindow.FDialog.GetCheckbox(AId);
end;

function TCompareWindowHost.CompareListIndex(const AId: string): Integer;
begin
  Result := FWindow.FDialog.GetListSelectedIndex(AId);
end;

procedure TCompareWindowHost.SetCmdFocused(AValue: Boolean);
begin
  FWindow.SetCmdFocused(AValue);
end;

procedure TCompareWindowHost.NotifyChanged;
begin
  FWindow.NotifyChanged;
end;

procedure TCompareWindowHost.Invalidate;
begin
  FWindow.Invalidate;
end;

function TCompareWindowHost.PanelViewKind(ASide: TPanelSide): TPanelViewKind;
begin
  Result := FWindow.PanelViewKind(ASide);
end;

function TCompareWindowHost.RowsForSide(ASide: TPanelSide): TPanelRows;
begin
  Result := FWindow.RowsForSide(ASide);
end;

procedure TCompareWindowHost.ShowInfo(const ATitle, ADetail: string);
begin
  FWindow.ShowInfo(ATitle, ADetail);
end;

procedure TCompareWindowHost.OpenStub(AKind: TStubKind; const ATitle, ADetail: string);
begin
  FWindow.OpenStub(AKind, ATitle, ADetail);
end;

procedure TCompareWindowHost.CloseStub;
begin
  FWindow.CloseStub;
end;

procedure TCompareWindowHost.CloseTransientUiBeforeDialog;
begin
  FWindow.CloseTransientUiBeforeDialog;
end;

function TCompareWindowHost.CompareLife: ILifeFlag;
begin
  Result := FWindow.FLife;
end;

function TCompareWindowHost.CompareVfs: IVirtualFileSystem;
begin
  Result := FWindow.FVfs;
end;

function TCompareWindowHost.CompareDiffView: TDiffViewer;
begin
  if not Assigned(FWindow.FDiffView) then
  begin
    FWindow.FDiffView := TDiffViewer.Create(FWindow.Theme);
    FWindow.FDiffView.OnChanged := FWindow.HelpChanged;
    FWindow.FDiffView.OnClosed := FWindow.DiffViewerClosed;
  end;
  Result := FWindow.FDiffView;
end;

procedure TCompareWindowHost.CompareToast(const AText: string; AKind: TToastKind);
begin
  FWindow.FToast.Show(AText, '', AKind);
end;

function TCompareWindowHost.CompareJobState: TPanelJobState;
begin
  Result := FWindow.FJobs.State;
end;

procedure TCompareWindowHost.CompareReplayAsk;
begin
  if Assigned(FWindow.FJobs) then
    FWindow.FJobs.ReplayCurrentAsk;
end;

constructor TPluginManagerHost.Create(AWindow: TDualPanelWindow);
begin
  inherited Create;
  FWindow := AWindow;
end;

procedure TPluginManagerHost.OpenKindDialog(AKind: THostDialogKind;
  const ADecl: TDialogDeclaration);
begin
  FWindow.FDialogKind := AKind;
  FWindow.FDialog.Open(ADecl, FWindow.DialogCommand);
  FWindow.NotifyChanged;
end;

procedure TPluginManagerHost.CloseDialog;
begin
  FWindow.FDialog.Close;
end;

procedure TPluginManagerHost.NotifyChanged;
begin
  FWindow.NotifyChanged;
end;

function TPluginManagerHost.ListIndex(const AId: string): Integer;
begin
  Result := FWindow.FDialog.GetListSelectedIndex(AId);
end;

function TPluginManagerHost.ListScrollTop: Integer;
begin
  Result := FWindow.FDialog.GetListScrollTop;
end;

procedure TPluginManagerHost.SetListScrollTop(ATop: Integer);
begin
  FWindow.FDialog.SetListScrollTop(ATop);
end;

function TPluginManagerHost.Checkbox(const AId: string): Boolean;
begin
  Result := FWindow.FDialog.GetCheckbox(AId);
end;

function TPluginManagerHost.ShowHostDialog(const ADecl: TDialogDeclaration;
  const AOnCommand: TProc<string, string>; const AHelpTopic: string;
  const AOnChange: TFunc<string, string>): Boolean;
begin
  Result := FWindow.ShowHostDialog(ADecl, AOnCommand, AHelpTopic, AOnChange);
end;

procedure TPluginManagerHost.RequestOpenViewer(const AUri: string);
begin
  FWindow.RequestOpenViewer(AUri);
end;

function TPluginManagerHost.DialogVisible: Boolean;
begin
  Result := Assigned(FWindow.FDialog) and FWindow.FDialog.Visible;
end;

function TPluginManagerHost.PluginListReturnRow: Integer;
begin
  Result := FWindow.FPluginListReturnRow;
end;

procedure TPluginManagerHost.SetPluginListReturnRow(AValue: Integer);
begin
  FWindow.FPluginListReturnRow := AValue;
end;

function TPluginManagerHost.PluginInfoRow: Integer;
begin
  Result := FWindow.FPluginInfoRow;
end;

procedure TPluginManagerHost.SetPluginInfoRow(AValue: Integer);
begin
  FWindow.FPluginInfoRow := AValue;
end;

function TPluginManagerHost.PluginInfoHelp: string;
begin
  Result := FWindow.FPluginInfoHelp;
end;

procedure TPluginManagerHost.SetPluginInfoHelp(const AValue: string);
begin
  FWindow.FPluginInfoHelp := AValue;
end;

function TPluginManagerHost.PluginPermsRow: Integer;
begin
  Result := FWindow.FPluginPermsRow;
end;

procedure TPluginManagerHost.SetPluginPermsRow(AValue: Integer);
begin
  FWindow.FPluginPermsRow := AValue;
end;

function TPluginManagerHost.PluginPermsCount: Integer;
begin
  Result := FWindow.FPluginPermsCount;
end;

procedure TPluginManagerHost.SetPluginPermsCount(AValue: Integer);
begin
  FWindow.FPluginPermsCount := AValue;
end;

function TPluginManagerHost.PluginPermsHasOverride: Boolean;
begin
  Result := FWindow.FPluginPermsHasOverride;
end;

procedure TPluginManagerHost.SetPluginPermsHasOverride(AValue: Boolean);
begin
  FWindow.FPluginPermsHasOverride := AValue;
end;

procedure TDualPanelWindow.NavigateToRecycleBin;
begin
  if not CanStartOperation then
    Exit;
  NavigateActiveTo(cRecycleBinRootUri);
end;

procedure TDualPanelWindow.RestoreCursorItemFromRecycleBin;
var
  Life: ILifeFlag;
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  URI, Name: string;
begin
  Life := FLife;
  if Assigned(FDialog) and FDialog.Visible then
    Exit;
  if Assigned(FJobs) and FJobs.BlocksNewOperation then
    Exit;
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  if Row.IsParent or not IsRecycleBinUri(Row.URI) then
    Exit;
  URI := Row.URI;
  Name := PathLastSegment(Row.Text);
  TThread.CreateAnonymousThread(
    procedure
    var
      Err: TVfsError;
      Ok: Boolean;
    begin
      Ok := RestoreRecycleBinItem(URI, Err);
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Exit;
          if not Ok then
            OpenStub(skShellInfo, 'Restore failed', Err.Message)
          else
          begin
            ReloadActiveRows;
            NotifyChanged;
            FToast.Show(T('ui.toast.restored', '"%s" restored from the Recycle Bin'), Name);
          end;
        end);
    end).Start;
end;

function TDualPanelWindow.ActivePanelIsTmp: Boolean;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Result := (Ws.Kind = wkPanels) and
    IsTmpPanelUri(ActiveTab(ActivePanel(Ws)).CurrentURI);
end;

function TDualPanelWindow.ActivePanelIsWorkspace: Boolean;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Result := (Ws.Kind = wkPanels) and
    IsWorkspaceUri(ActiveTab(ActivePanel(Ws)).CurrentURI);
end;

// Replaces the Temporary panel contents with the given local paths and shows
// the panel on the active side.
procedure TDualPanelWindow.ShowPathsInTmpPanel(APaths: TArray<string>);
var
  Life: ILifeFlag;
  Backend: IVirtualFileSystem;
  Paths: TArray<string>;
  Remaining: Integer;
begin
  if Length(APaths) = 0 then
    Exit;
  if not GlobalVfsRegistry.TryResolve('tmp:///', Backend) then
  begin
    HostShowShellStub(T('ui.dirSync.title', 'Synchronize'),
      T('ui.dirSync.noTmpPanel', 'The Temporary panel plugin is not available'));
    Exit;
  end;
  Life := FLife;
  Paths := Copy(APaths);
  Backend.DeleteAsync('tmp:///', vdmPermanent, nil, nil,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      if not Life.Alive then
        Exit;
      Remaining := Length(Paths);
      for var Path in Paths do
        Backend.CopyAsync(PathToFileUri(Path), 'tmp:///', nil, nil,
          procedure(const AOk: Boolean; const AErr: TVfsError)
          begin
            Dec(Remaining);
            if Remaining <> 0 then
              Exit;
            if not Life.Alive then
              Exit;
            NavigateActiveTo('tmp:///');
            NotifyChanged;
          end, True);
    end);
end;

procedure TDualPanelWindow.TmpRemoveSelected;
var
  Sources: TArray<string>;
  Question, Name: string;
begin
  Sources := CollectActiveSources;
  if Length(Sources) = 0 then
    Exit;
  if Length(Sources) = 1 then
  begin
    Name := ExtractFileName(ExcludeTrailingPathDelimiter(FileUriToPath(Sources[0])));
    Question := T('ui.tmpRemove.one', 'Remove "%s" from the Temporary panel?',
      [TruncateStatusItem(Name, 48)]);
  end
  else
    Question := T('ui.tmpRemove.many', 'Remove %d items from the Temporary panel?',
      [Length(Sources)]);
  ShowHostDialog(BuildConfirmDialog(T('ui.tmpRemove.title', 'Remove from list'), Question),
    TmpRemoveCommand(Sources, TmpRemoveSources), 'search.md');
end;

procedure TDualPanelWindow.TmpRemoveSources(Sources: TArray<string>);
var
  Life: ILifeFlag;
  Backend: IVirtualFileSystem;
  Remaining: Integer;
  I: Integer;
begin
  Life := FLife;
  if not GlobalVfsRegistry.TryResolve('tmp:///', Backend) then
    Exit;
  Remaining := Length(Sources);
  for I := 0 to High(Sources) do
    Backend.DeleteAsync(Sources[I], vdmPermanent, nil, nil,
      procedure(const ASuccess: Boolean; const AError: TVfsError)
      begin
        Dec(Remaining);
        if Remaining <> 0 then
          Exit;
        if not Life.Alive then
          Exit;
        ReloadSidesShowing('tmp:///');
        NotifyChanged;
      end);
end;

procedure TDualPanelWindow.WorkspaceUnlinkSelected;
var
  Life: ILifeFlag;
  Sources: TArray<string>;
  Backend: IVirtualFileSystem;
  Remaining: Integer;
  I: Integer;
  CurrentURI: string;
  Ws: TDualPanelWorkspaceTab;
begin
  Life := FLife;
  Sources := CollectActiveSources;
  if Length(Sources) = 0 then
    Exit;
  Ws := ActiveWorkspace;
  CurrentURI := ActiveTab(ActivePanel(Ws)).CurrentURI;
  if not GlobalVfsRegistry.TryResolve('ws:///', Backend) then
    Exit;
  Remaining := Length(Sources);
  for I := 0 to High(Sources) do
    Backend.DeleteAsync(Sources[I], vdmPermanent, nil, nil,
      procedure(const ASuccess: Boolean; const AError: TVfsError)
      begin
        Dec(Remaining);
        if Remaining <> 0 then
          Exit;
        if not Life.Alive then
          Exit;
        ReloadSidesShowing(CurrentURI);
        NotifyChanged;
      end);
end;

procedure TDualPanelWindow.TmpGotoCursorFile;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  Path: string;
begin
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  if Row.IsParent then
    Exit;
  Path := FileUriToPath(Row.URI);
  if Path = '' then
    Path := FileUriToPath(Row.TargetURI);
  if Path <> '' then
    GotoFileLocation(Path);
end;

procedure TDualPanelWindow.TmpGotoOpposite;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  Path, Dir: string;
  Saved, Opp: TPanelSide;
begin
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  if Row.IsParent then
    Exit;
  Path := FileUriToPath(Row.URI);
  if Path = '' then
    Path := FileUriToPath(Row.TargetURI);
  Path := ExcludeTrailingPathDelimiter(Trim(Path));
  if Path = '' then
    Exit;
  Saved := Ws.State.ActiveSide;
  Opp := OppositeSide(Saved);
  if TDirectory.Exists(Path) then
    NavigateSideTo(Opp, PathToFileUri(Path))
  else
  begin
    Dir := ExcludeTrailingPathDelimiter(ExtractFilePath(Path));
    if Dir = '' then
      Exit;
    ArmPendingSelect(Opp, ExtractFileName(Path), '', False);
    NavigateSideTo(Opp, PathToFileUri(Dir));
  end;
  Ws := ActiveWorkspace;
  Ws.State.ActiveSide := Saved;
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

procedure TDualPanelWindow.WorkspaceGotoOpposite;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  Path, Dir, SelectName: string;
  Saved, Opp: TPanelSide;
begin
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  if Row.IsParent then
    Exit;
  Path := FileUriToPath(Row.URI);
  if Path = '' then
    Path := FileUriToPath(Row.TargetURI);
  Path := ExcludeTrailingPathDelimiter(Trim(Path));
  if Path = '' then
    Exit;
  Saved := Ws.State.ActiveSide;
  Opp := OppositeSide(Saved);
  if TDirectory.Exists(Path) then
  begin
    Dir := ExcludeTrailingPathDelimiter(ExtractFilePath(Path));
    SelectName := ExtractFileName(Path);
    if (Dir = '') or (SelectName = '') then
    begin
      NavigateSideTo(Opp, PathToFileUri(Path));
      Ws := ActiveWorkspace;
      Ws.State.ActiveSide := Saved;
      SaveActiveWorkspace(Ws);
      NotifyChanged;
      Exit;
    end;
  end
  else
  begin
    Dir := ExcludeTrailingPathDelimiter(ExtractFilePath(Path));
    SelectName := ExtractFileName(Path);
    if Dir = '' then
      Exit;
  end;
  ArmPendingSelect(Opp, SelectName, '', False);
  NavigateSideTo(Opp, PathToFileUri(Dir));
  Ws := ActiveWorkspace;
  Ws.State.ActiveSide := Saved;
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

procedure TDualPanelWindow.TmpSaveList;
var
  Ws: TDualPanelWorkspaceTab;
  OppURI, Suggest, Dir: string;
begin
  Ws := ActiveWorkspace;
  OppURI := ActiveTab(Ws.State.LeftPanel).CurrentURI;
  if Ws.State.ActiveSide = psLeft then
    OppURI := ActiveTab(Ws.State.RightPanel).CurrentURI;
  Dir := FileUriToPath(OppURI);
  if Dir = '' then
    Dir := PlatformDocumentsDir;
  Suggest := TPath.Combine(Dir, 'tmppanel.temp');
  CloseTransientUiBeforeDialog;
  FDialogKind := hdkTmpSaveList;
  FDialog.Open(BuildInputDialog(T('ui.tmpSaveList.title', 'Save file list as'),
    T('ui.tmpSaveList.prompt', 'File name:'), Suggest),
    DialogCommand);
end;

procedure TDualPanelWindow.ConfirmTmpSaveList(const AFileName: string);
var
  Path, Line: string;
  Rows: TPanelRows;
  R: TPanelRow;
  Lines: TStringList;
  Ws: TDualPanelWorkspaceTab;
begin
  Path := Trim(AFileName);
  if Path = '' then
    Exit;
  if LocalPathRootOf(Path) = '' then
  begin
    Ws := ActiveWorkspace;
    Line := FileUriToPath(ActiveTab(ActivePanel(Ws)).CurrentURI);
    if Line = '' then
      Line := PlatformDocumentsDir;
    Path := TPath.Combine(Line, Path);
  end;
  Lines := TStringList.Create;
  try
    Rows := RowsForSide(ActiveWorkspace.State.ActiveSide);
    for R in Rows do
    begin
      if R.IsParent then
        Continue;
      Line := FileUriToPath(R.URI);
      if Line = '' then
        Line := FileUriToPath(R.TargetURI);
      if Line <> '' then
        Lines.Add(Line);
    end;
    try
      WriteTextFileSafely(Path, Lines.Text, TEncoding.UTF8);
    except
      on E: Exception do
        OpenStub(skShellInfo, 'Save list failed', E.Message);
    end;
  finally
    Lines.Free;
  end;
end;

procedure TDualPanelWindow.BeginRename;
begin
  FFileOps.BeginRename;
end;

procedure TDualPanelWindow.ConfirmRename(const AName: string);
var
  Life: ILifeFlag;
  FromURI, ToURI, CleanName, DirURI, ErrorMsg: string;
  Side: TPanelSide;
begin
  Life := FLife;
  FromURI := FMenus.StubDetail;
  if FromURI = '' then
    Exit;
  if not TDualPanelOperationsController.PrepareRename(AName,
    SafeFileName(FileUriToPath(FromURI)), CleanName, ErrorMsg) then
  begin
    OpenStub(skShellInfo, T('ui.rename.failedTitle', 'Rename failed'), ErrorMsg);
    Exit;
  end;
  DirURI := ParentFileUri(FromURI);
  ToURI := JoinFileUri(DirURI, CleanName);
  if FromURI = ToURI then
  begin
    NotifyChanged;
    Exit;
  end;
  if FJobs.RestoreCoveringJob([FromURI], [ToURI]) then
    Exit;
  Side := ActiveWorkspace.State.ActiveSide;
  ArmPendingSelect(Side, CleanName, '', False);
  // Only the letter case changes: the target "exists" because it is the
  // item itself, so there is no overwrite question.
  // The decoded paths are compared as well: a URI spells non-ASCII letters as
  // escaped bytes, which differ between the two cases.
  if PlatformIsCaseOnlyRename(FromURI, ToURI) or
    PlatformIsCaseOnlyRename(FileUriToPath(FromURI), FileUriToPath(ToURI)) then
  begin
    RunAfterShellRelease([FromURI],
      procedure
      begin
        RunRename(FVfs, FromURI, ToURI, CleanName, True);
      end);
    Exit;
  end;
  // An existing target goes through a move job so the usual overwrite
  // question is asked instead of replacing it silently.
  FVfs.ExistsAsync(ToURI, nil,
    procedure(const AExists: Boolean; const AIsDirectory: Boolean;
      const AError: TVfsError)
    begin
      if not Life.Alive then
        Exit;
      if AExists and (AError.Code = vecOk) and CanBeginAnotherJob then
      begin
        FJobs.BeginJobPairs([FromURI], [ToURI], pjkMove, jomAsk);
        NotifyChanged;
      end
      else
        RunAfterShellRelease([FromURI],
          procedure
          begin
            RunRename(FVfs, FromURI, ToURI, CleanName, True);
          end);
    end);
end;

procedure TDualPanelWindow.RunRename(const AVfs: IVirtualFileSystem;
  const AFromURI, AToURI, ANewName: string; AMayElevate: Boolean);
var
  Life: ILifeFlag;
begin
  Life := FLife;
  AVfs.MoveAsync(AFromURI, AToURI, nil, nil,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      if not Life.Alive then
        Exit;
      if ASuccess then
      begin
        ReloadPanelsTouching([FileUriToPath(AFromURI), FileUriToPath(AToURI)]);
        NotifyChanged;
        Exit;
      end;
      ClearPendingSelect;
      if AMayElevate and (AError.Code = vecAccessDenied) and
         CanElevateLocal(AFromURI) and CanElevateLocal(AToURI) then
        OfferElevated(
          procedure
          begin
            ArmPendingSelect(FPendingSelectSide, ANewName, '', False);
            RunRename(FElevatedIntf, AFromURI, AToURI, ANewName, False);
          end)
      else
        OpenStub(skShellInfo, T('ui.rename.failedTitle', 'Rename failed'), AError.Message);
    end);
end;

procedure TDualPanelWindow.BeginCopyInPlace;
begin
  FFileOps.BeginCopyInPlace;
end;

procedure TDualPanelWindow.ConfirmCopyInPlace(const AName: string);
var
  FromURI, ToURI, CleanName, DirURI, ErrorMsg: string;
  Side: TPanelSide;
begin
  FromURI := FMenus.StubDetail;
  if FromURI = '' then
    Exit;
  if not TDualPanelOperationsController.ValidateRenameName(AName, ErrorMsg) then
  begin
    OpenStub(skShellInfo, 'Copy failed', ErrorMsg);
    Exit;
  end;
  CleanName := DiskNameFromDialogName(AName, SafeFileName(FileUriToPath(FromURI)));
  if CleanName = '' then
    Exit;
  DirURI := ParentFileUri(FromURI);
  ToURI := JoinFileUri(DirURI, CleanName);
  if SameText(FromURI, ToURI) then
  begin
    OpenStub(skShellInfo, 'Copy failed', 'Choose a different name to copy into the same folder');
    Exit;
  end;
  if not CanBeginAnotherJob then
    Exit;
  Side := ActiveWorkspace.State.ActiveSide;
  ArmPendingSelect(Side, CleanName, '', False);
  // A job like F5: progress, the job list, Esc to cancel, and the usual
  // question when a file inside fails.
  FJobs.BeginJobPairs([FromURI], [ToURI], pjkCopy, jomAsk);
  NotifyChanged;
end;

procedure TDualPanelWindow.InvalidateFreeSpace;
var
  Side: TPanelSide;
begin
  FStatusFree.Invalidate;
  for Side := Low(TPanelSide) to High(TPanelSide) do
    FSideFree[Side].Invalidate;
end;

procedure TDualPanelWindow.RequestFreeSpace(const APath: string);
var
  Life: ILifeFlag;
  Root, RootURI: string;
  Gen: Cardinal;
begin
  Life := FLife;
  Root := LocalPathRootOf(APath);
  if Root <> '' then
    Root := IncludeTrailingPathDelimiter(Root);
  if not FStatusFree.BeginQuery(Root, Gen) then
    Exit;
  RootURI := PathToFileUri(Root);
  FVfs.GetFreeSpaceAsync(RootURI, nil,
    procedure(const AFree, ATotal: Int64; const AError: TVfsError)
    begin
      if not Life.Alive or (Gen <> FStatusFree.Generation) then
        Exit;
      if (AError.Code = vecOk) and (ATotal > 0) then
        FStatusFree.Line := T('status.free', 'Free %s', [FormatSizeShort(AFree)])
      else
        FStatusFree.Line := '';
      NotifyChanged;
    end);
end;

function TDualPanelWindow.PanelFreeLine(ASide: TPanelSide;
  const AUri: string; out AUsedPermille: Integer): string;
var
  Life: ILifeFlag;
  Root, RootURI, Drive: string;
  Gen: Cardinal;
  Side: TPanelSide;
begin
  Root := LocalPathRootOf(StatusPathLabel(AUri));
  if Root <> '' then
    Root := IncludeTrailingPathDelimiter(Root);
  if FSideFree[ASide].BeginQuery(Root, Gen) then
  begin
    Life := FLife;
    Side := ASide;
    RootURI := PathToFileUri(Root);
    Drive := ExcludeTrailingPathDelimiter(Root);
    FVfs.GetFreeSpaceAsync(RootURI, nil,
      procedure(const AFree, ATotal: Int64; const AError: TVfsError)
      var
        Size: string;
      begin
        if not Life.Alive or (Gen <> FSideFree[Side].Generation) then
          Exit;
        if (AError.Code = vecOk) and (ATotal > 0) then
        begin
          if GExactSelectionSize then
            Size := FormatSizeExact(AFree)
          else
            Size := FormatSizeShort(AFree);
          Size := Size + Format(' (%d%%)', [Round(Min(Max(AFree, 0), ATotal) / ATotal * 100)]);
          FSideFree[Side].Line := T('status.free_on_drive','%s free on drive %s',
            [Size, Drive]);
          FSideFree[Side].UsedPermille := Round(Min(Max(ATotal - AFree, 0), ATotal) / ATotal * 1000);
        end
        else
        begin
          FSideFree[Side].Line := '';
          FSideFree[Side].UsedPermille := 0;
        end;
        NotifyChanged;
      end);
  end;
  AUsedPermille := FSideFree[ASide].UsedPermille;
  Result := FSideFree[ASide].Line;
end;

procedure TDualPanelWindow.ResolveRelativeCommandAsync(const AText, ABaseDir,
  ACommand: string);
var
  Life: ILifeFlag;
  Combined, URI, Cmd: string;
begin
  Life := FLife;
  Cmd := Trim(ACommand);
  if (Trim(AText) = '') or (ABaseDir = '') then
    Exit;
  Combined := TPath.Combine(ABaseDir, Trim(AText));
  URI := PathToFileUri(Combined);
  FVfs.ExistsAsync(URI, nil,
    procedure(const AExists: Boolean; const AIsDirectory: Boolean;
      const AError: TVfsError)
    begin
      if not Life.Alive then
        Exit;
      if AExists and (AError.Code = vecOk) then
      begin
        if Assigned(FCmdLineMgr) then
          FCmdLineMgr.Clear;
        // A folder is entered; a file runs as a command would: a console
        // program in the built-in console, anything else with its Windows
        // program. The panel's own associations (viewer, editor) are F3 / F4
        // and Enter on the file itself.
        if AIsDirectory then
          NavigateActiveTo(URI)
        else
          ShellOpenPath(Combined);
      end
      else
        RunConsoleCommand(Cmd);
    end);
end;

constructor TQuickSearchHost.Create(AWindow: TDualPanelWindow);
begin
  inherited Create;
  FWindow := AWindow;
end;

function TQuickSearchHost.ActiveWorkspace: TDualPanelWorkspaceTab;
begin
  Result := FWindow.ActiveWorkspace;
end;

function TQuickSearchHost.ActivePanel(var AWs: TDualPanelWorkspaceTab): TPanelState;
begin
  Result := FWindow.ActivePanel(AWs);
end;

procedure TQuickSearchHost.SetActivePanel(var AWs: TDualPanelWorkspaceTab;
  const APanel: TPanelState);
begin
  FWindow.SetActivePanel(AWs, APanel);
end;

function TQuickSearchHost.RowCountForSide(ASide: TPanelSide): Integer;
begin
  Result := FWindow.RowCountForSide(ASide);
end;

function TQuickSearchHost.TryRowAtSide(ASide: TPanelSide; AIndex: Integer;
  out ARow: TPanelRow): Boolean;
begin
  Result := FWindow.TryRowAtSide(ASide, AIndex, ARow);
end;

procedure TQuickSearchHost.SetNeedle(ASide: TPanelSide; const ANeedle: string;
  AFuzzy: Boolean);
var
  M: IPanelModel;
begin
  M := FWindow.ModelForSide(ASide);
  if Assigned(M) then
    M.SetNeedleFilter(ANeedle, AFuzzy);
end;

procedure TQuickSearchHost.SaveActiveWorkspace(const AWs: TDualPanelWorkspaceTab);
begin
  FWindow.SaveActiveWorkspace(AWs);
end;

function TQuickSearchHost.ListViewHeight: Integer;
begin
  Result := FWindow.ListViewHeight;
end;

function TQuickSearchHost.ListColCount(ASide: TPanelSide): Integer;
begin
  Result := FWindow.ListColCountForSide(ASide);
end;

procedure TQuickSearchHost.ClampCursor(ASide: TPanelSide);
begin
  FWindow.ClampCursorSide(ASide);
end;

procedure TQuickSearchHost.NotifyChanged;
begin
  FWindow.NotifyChanged;
end;

function TDualPanelWindow.GetStickyQuickSearch: Boolean;
begin
  Result := FSearch.Sticky;
end;

procedure TDualPanelWindow.SetStickyQuickSearch(AValue: Boolean);
begin
  FSearch.Sticky := AValue;
end;

function TDualPanelWindow.GetQuickSearchKeepEmpty: Boolean;
begin
  Result := FSearch.KeepEmpty;
end;

procedure TDualPanelWindow.SetQuickSearchKeepEmpty(AValue: Boolean);
begin
  FSearch.KeepEmpty := AValue;
end;

function TDualPanelWindow.GetQuickSearchFilter: Boolean;
begin
  Result := FSearch.Filter;
end;

procedure TDualPanelWindow.SetQuickSearchFilter(AValue: Boolean);
begin
  FSearch.Filter := AValue;
end;

function TDualPanelWindow.GetQuickSearchKeepFilter: Boolean;
begin
  Result := FSearch.KeepFilter;
end;

procedure TDualPanelWindow.SetQuickSearchKeepFilter(AValue: Boolean);
begin
  FSearch.KeepFilter := AValue;
end;

function TDualPanelWindow.GetQuickSearchFuzzy: Boolean;
begin
  Result := FSearch.Fuzzy;
end;

procedure TDualPanelWindow.SetQuickSearchFuzzy(AValue: Boolean);
begin
  FSearch.Fuzzy := AValue;
end;

procedure TDualPanelWindow.ClearQuickSearch;
begin
  FSearch.Clear;
end;

procedure TDualPanelWindow.StartQuickSearch;
begin
  FSearch.Start;
end;

procedure TDualPanelWindow.DrawQuickSearchField(const ABounds: TRectI);
begin
  // FAR-style Alt search box inside the panel that owns the search.
  DrawSearchInfoBox(Buffer, ABounds, ' Search: ', FSearch.Text, FCursorVisible);
end;

function TDualPanelWindow.HandleQuickSearchInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  Result := FSearch.HandleInput(AKey, AShift, AKeyChar);
end;
function TDualPanelWindow.LoadPanelFilterItems: TArray<string>;
const
  cPresets: TArray<string> = [
    '*.txt;*.md;*.log',
    '*.exe;*.dll;*.bat;*.cmd',
    '*.jpg;*.jpeg;*.png;*.gif;*.bmp',
    '*.zip;*.7z;*.rar;*.tar;*.gz'];
begin
  // Entry 0 clears the filter; then the masks used before, then the stock ones.
  FFilterPresets := PanelFilterMasks(DialogHistoryItems(cLiveFilterHistory), cPresets,
    FFilterHistoryCount);
  Result := Copy(FFilterPresets);
  Result[0] := T('ui.panelFilter.none', '(no filter)');
end;

procedure TDualPanelWindow.OpenPanelFilter;
begin
  if ActiveWorkspace.Kind <> wkPanels then
    Exit;
  if Assigned(FDialog) and FDialog.Visible then
    Exit;
  CloseTransientUiBeforeDialog;
  FDialogKind := hdkPanelFilter;
  FDialog.Open(BuildPanelFilterDialog(LoadPanelFilterItems, ActivePanelFilterMask),
    DialogCommand);
end;

procedure TDualPanelWindow.RemovePanelFilterHistory(AAll: Boolean);
var
  Idx: Integer;
  Mask: string;
begin
  Idx := FDialog.GetListSelectedIndex('presets');
  if AAll then
  begin
    // The whole history, also the masks beyond the eight the list shows.
    for Mask in DialogHistoryItems(cLiveFilterHistory) do
      DialogHistoryRemove(cLiveFilterHistory, Mask);
    Idx := 0;
  end
  else if (Idx >= 1) and (Idx <= FFilterHistoryCount) then
    DialogHistoryRemove(cLiveFilterHistory, FFilterPresets[Idx])
  else
    Exit;
  FDialog.SetListItems('presets', LoadPanelFilterItems,
    EnsureRange(Idx, 0, High(FFilterPresets)));
  NotifyChanged;
end;

procedure TDualPanelWindow.ApplyPanelFilter(const AMask: string);
begin
  if AMask = '' then
    ClearPanelFilter
  else
  begin
    SetPanelFilterMask(AMask);
    DialogHistoryAdd(cLiveFilterHistory, AMask);
  end;
end;

function TDualPanelWindow.HandlePanelFilterCommand(const AControlId: string): Boolean;
var
  Idx: Integer;
  Mask: string;
  Apply: Boolean;
begin
  Result := True;
  Apply := False;
  Mask := '';
  // Keys of the list: Del and Shift+Del edit it, the others do nothing here
  // and must not close the dialog. The dialog stays open, so it gets its kind
  // back: DialogCommand clears it before the dispatch, and without it the next
  // key would close the dialog and Shift+Del would reach the panel.
  if PanelFilterListKeyStaysOpen(AControlId) then
  begin
    FDialogKind := hdkPanelFilter;
    if DialogCmdIs(AControlId, cDlgCmdDelete) or DialogCmdIs(AControlId, cDlgCmdClearList) then
      RemovePanelFilterHistory(DialogCmdIs(AControlId, cDlgCmdClearList));
    Exit;
  end;
  if DialogCmdIsListAccept(AControlId, 'presets') and not DialogCmdIsAccept(AControlId) then
  begin
    // Enter or a double click on the list picks that entry as it is.
    Idx := FDialog.GetListSelectedIndex('presets');
    if (Idx >= 0) and (Idx <= High(FFilterPresets)) then
    begin
      Mask := FFilterPresets[Idx];
      Apply := True;
    end;
  end
  else if DialogCmdIsAccept(AControlId) then
  begin
    Mask := Trim(FDialog.GetInputValue('mask'));
    Apply := True;
  end
  else if DialogCmdIs(AControlId, cDlgCmdClearFilter) then
    Apply := True;
  FDialog.Close;
  SetLength(FFilterPresets, 0);
  if Apply then
    ApplyPanelFilter(Mask);
end;

procedure TDualPanelWindow.RestoreSelection;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  TabRestoreSelection(Tab);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  Invalidate;
end;

function TDualPanelWindow.DescriptionOf(const ADirUri, AName: string): string;
begin
  if Assigned(FDescriptions) then
    Result := FDescriptions.TextOf(ADirUri, AName, FDescriptionFiles)
  else
    Result := '';
end;

function TDualPanelWindow.ActivePanelFilterMask: string;
var
  M: IPanelModel;
begin
  M := ModelForSide(ActiveWorkspace.State.ActiveSide);
  if Assigned(M) then
    Result := M.FilterMask
  else
    Result := '';
end;

procedure TDualPanelWindow.ClearPanelFilter;
begin
  if ActivePanelFilterMask <> '' then
    SetPanelFilterMask('');
end;

procedure TDualPanelWindow.SetPanelFilterMask(const AText: string);
var
  M: IPanelModel;
begin
  M := ModelForSide(ActiveWorkspace.State.ActiveSide);
  if Assigned(M) then
    M.SetFilterMask(AText);
  NotifyChanged;
end;

procedure TDualPanelWindow.ArmPendingSelect(ASide: TPanelSide;
  const AName, AFolderUri: string; APinned: Boolean);
begin
  FPendingSelectName := AName;
  FPendingSelectSide := ASide;
  FPendingSelectPinned := APinned and (AName <> '');
  FPendingSelectMisses := 0;
  FPendingSelectUntilCreated := False;
  if FPendingSelectPinned then
    FPendingSelectFolder := AFolderUri
  else
    FPendingSelectFolder := '';
end;

procedure TDualPanelWindow.ClearPendingSelect;
begin
  FPendingSelectName := '';
  FPendingSelectPinned := False;
  FPendingSelectFolder := '';
  FPendingSelectMisses := 0;
  FPendingSelectUntilCreated := False;
end;

function TDualPanelWindow.PendingCreateEditorOpen: Boolean;
var
  URI: string;
  I: Integer;
begin
  Result := False;
  if (FPendingSelectFolder = '') or (FPendingSelectName = '') then
    Exit;
  URI := JoinFileUri(FPendingSelectFolder, FPendingSelectName);
  for I := 0 to High(FState.WorkspaceTabs) do
    if (FState.WorkspaceTabs[I].Kind = wkDocument) and
       SameVfsUri(FState.WorkspaceTabs[I].DocURI, URI) then
      Exit(True);
end;

procedure TDualPanelWindow.ApplyPendingSelect(ASide: TPanelSide;
  const ARows: TPanelRows);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  I, ViewH: Integer;
begin
  if (FPendingSelectName = '') or (ASide <> FPendingSelectSide) then
    Exit;
  // The editor workspace shares the panel models. Applying here would write
  // the cursor into that workspace and drop the request before the file exists.
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  if (FPendingSelectFolder <> '') and
     not SameVfsUri(Tab.CurrentURI, FPendingSelectFolder) then
  begin
    ClearPendingSelect;
    Exit;
  end;
  I := PendingSelectMatchIndex(ARows, FPendingSelectName);
  if I < 0 then
  begin
    if PendingSelectSurvivesMiss(FPendingSelectPinned, PendingCreateEditorOpen,
      FPendingSelectUntilCreated, FPendingSelectMisses) then
      Inc(FPendingSelectMisses)
    else
      ClearPendingSelect;
    ClampCursorSide(ASide);
    Exit;
  end;
  ClearPendingSelect;
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  Tab.CursorIndex := I;
  // Back in the parent: the folder we left appears where it was when entered.
  if FPendingViewPos >= 0 then
    Tab.ScrollOffset := Max(I - FPendingViewPos, 0);
  FPendingViewPos := -1;
  ViewH := ListViewHeight;
  if ViewH > 0 then
    EnsureCursorVisible(Tab, Length(ARows), ViewH, ListColCountForSide(ASide));
  SetActiveTab(Panel, Tab);
  if ASide = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  // Do not change ActiveSide: SoftReload of the inactive panel (dir-watch /
  // post-delete flush) must restore its cursor without stealing focus.
  SaveActiveWorkspace(Ws);
end;

procedure TDualPanelWindow.RememberCursorName(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  M: IPanelModel;
  Row: TPanelRow;
  Name: string;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  M := ModelForSide(ASide);
  if not Assigned(M) or M.IsLoading then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  if (Tab.CursorIndex < 0) or (Tab.CursorIndex >= M.ItemCount) then
    Exit;
  Row := M.GetRow(Tab.CursorIndex);
  if Row.IsParent then
    Exit;
  Name := Row.Text;
  if (Name <> '') and (Name[Length(Name)] = '/') then
    Delete(Name, Length(Name), 1);
  if Name = '' then
    Exit;
  Tab.CursorName := Name;
  SetActiveTab(Panel, Tab);
  if ASide = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
end;

procedure TDualPanelWindow.RememberCursorNames;
begin
  RememberCursorName(psLeft);
  RememberCursorName(psRight);
end;

procedure TDualPanelWindow.RestoreTabCursorSide(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  M: IPanelModel;
  Row: TPanelRow;
  Want, RowName, HideKey: string;
  I, J, Count, ViewH: Integer;
  SelectionChanged: Boolean;

  procedure PruneSelection(var AItems: TArray<string>);
  var
    Kept: TArray<string>;
    K, N: Integer;
  begin
    N := 0;
    for K := 0 to High(AItems) do
      if RowHiddenByKey(HideKey, FileUriTitle(AItems[K])) then
      begin
        if N = K then
          Kept := Copy(AItems);
      end
      else
      begin
        if N < K then
          Kept[N] := AItems[K];
        Inc(N);
      end;
    if N < Length(AItems) then
    begin
      SetLength(Kept, N);
      AItems := Kept;
      SelectionChanged := True;
    end;
  end;

begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  M := ModelForSide(ASide);
  if not Assigned(M) or M.IsLoading then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  SelectionChanged := False;
  HideKey := RowHidingKey(M.URI);
  if HideKey <> '' then
  begin
    PruneSelection(Tab.SelectedURIs);
    PruneSelection(Tab.PrevSelectedURIs);
  end;
  if (Tab.CursorName = '') and not SelectionChanged then
    Exit;
  Want := Tab.CursorName;
  if (Want <> '') and (Want[Length(Want)] = '/') then
    Delete(Want, Length(Want), 1);
  Tab.CursorName := '';
  I := -1;
  Count := M.ItemCount;
  if Want <> '' then
    for J := 0 to Count - 1 do
    begin
      Row := M.GetRow(J);
      if Row.IsParent then
        Continue;
      RowName := Row.Text;
      if (RowName <> '') and (RowName[Length(RowName)] = '/') then
        Delete(RowName, Length(RowName), 1);
      if SameText(RowName, Want) then
      begin
        I := J;
        Break;
      end;
    end;
  if I >= 0 then
  begin
    Tab.CursorIndex := I;
    ViewH := ListViewHeight;
    if ViewH > 0 then
      EnsureCursorVisible(Tab, Count, ViewH, ListColCountForSide(ASide));
  end;
  SetActiveTab(Panel, Tab);
  if ASide = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
end;

procedure TDualPanelWindow.ClampCursorSide(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  M: IPanelModel;
  ViewH, MaxOff, RowCount: Integer;
begin
  M := ModelForSide(ASide);
  if Assigned(M) and M.IsLoading then
    Exit;
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  RowCount := RowCountForSide(ASide);
  ViewH := ListViewHeight;
  if ViewH < 1 then
  begin
    // Layout not ready yet (startup / session restore before first paint).
    // Only clamp indices - do not pull ScrollOffset to CursorIndex with ViewH=1.
    if RowCount <= 0 then
    begin
      Tab.CursorIndex := 0;
      Tab.ScrollOffset := 0;
    end
    else
    begin
      Tab.CursorIndex := EnsureRange(Tab.CursorIndex, 0, RowCount - 1);
      MaxOff := RowCount - 1;
      if Tab.ScrollOffset < 0 then
        Tab.ScrollOffset := 0;
      if Tab.ScrollOffset > MaxOff then
        Tab.ScrollOffset := MaxOff;
    end;
  end
  else
    EnsureCursorVisible(Tab, RowCount, ViewH, ListColCountForSide(ASide));
  SetActiveTab(Panel, Tab);
  if ASide = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
end;

procedure TDualPanelWindow.CloseSearchUi;
begin
  if Assigned(FSearchUi) then
    FSearchUi.CloseSearchUi;
end;

procedure TDualPanelWindow.OpenSearchDialog;
var
  Ws: TDualPanelWorkspaceTab;
  Uri: string;
begin
  // A listing that has no folder on disk to walk (a plugin's process or
  // service list, say) is searched by filtering the rows already shown.
  Ws := ActiveWorkspace;
  if Ws.Kind = wkPanels then
  begin
    Uri := ActiveTab(ActivePanel(Ws)).CurrentURI;
    if (Uri <> '') and (ResolveSearchRootPath(Uri) = '') and not IsFindUri(Uri) then
    begin
      OpenPanelFilter;
      Exit;
    end;
  end;
  if Assigned(FSearchDlg) then
  begin
    var Names: TArray<string> := nil;
    if (Ws.Kind = wkPanels) and (FileUriToPath(Uri) <> '') and
       not HasArchiveChain(Uri) and not IsFindUri(Uri) then
    begin
      var Selected := ActiveTab(ActivePanel(Ws)).SelectedURIs;
      SetLength(Names, Length(Selected));
      for var I := 0 to High(Selected) do
        Names[I] := PathLastSegment(FileUriToPath(Selected[I]));
    end;
    var OtherUri := '';
    if Ws.Kind = wkPanels then
      if Ws.State.ActiveSide = psLeft then
        OtherUri := ActiveTab(Ws.State.RightPanel).CurrentURI
      else
        OtherUri := ActiveTab(Ws.State.LeftPanel).CurrentURI;
    if HasArchiveChain(OtherUri) or IsFindUri(OtherUri) then
      OtherUri := '';
    FSearchDlg.OpenForSelection(Names, FileUriToPath(OtherUri));
  end;
end;

procedure TDualPanelWindow.DrawSearchUi;
begin
  if Assigned(FSearchUi) then
    FSearchUi.DrawSearchUi(Buffer, Area.Width, Area.Height);
end;

function TDualPanelWindow.HandleSearchInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  if Assigned(FSearchUi) then
    Result := FSearchUi.HandleSearchInput(AKey, AShift, AKeyChar)
  else
    Result := False;
end;

procedure TDualPanelWindow.RequestOpenViewer(const AURI: string);
begin
  if AURI = '' then
    Exit;
  OpenDocument(AURI, True);
end;

procedure TDualPanelWindow.RequestOpenEditor(const AURI: string);
begin
  if AURI = '' then
    Exit;
  OpenDocument(AURI, False);
end;

procedure TDualPanelWindow.CancelFolderSize;
begin
  if Assigned(FFolderSizeMgr) then
    FFolderSizeMgr.Cancel;
end;

function TDualPanelWindow.FolderSizeStubTitle: string;
var
  Total: Integer;
begin
  if Assigned(FFolderSizeMgr) then
  begin
    Total := FFolderSizeMgr.PendingCount + FFolderSizeMgr.CompletedCount;
    if Total > 1 then
      Exit(Format(T('ui.folderSize.titleN', 'Folder size (%d/%d)'),
        [FFolderSizeMgr.CompletedCount, Total]));
  end;
  Result := T('ui.folderSize.title', 'Folder size');
end;

procedure TDualPanelWindow.CalculateFolderSizeUnderCursor;
var
  Ws: TDualPanelWorkspaceTab;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  Panel: TPanelState;
  Side: TPanelSide;
  Targets: TArray<string>;
  I, N: Integer;
begin
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  Side := Ws.State.ActiveSide;

  Targets := CollectSelectedDirectoryUris(Tab, Rows);
  if Length(Targets) = 0 then
  begin
    Row := Rows[Idx];
    if Row.IsParent then
    begin
      // On the ".." row: every folder of the panel.
      SetLength(Targets, Length(Rows));
      N := 0;
      for I := 0 to High(Rows) do
        if PanelRowIsDirectory(Rows[I]) and not Rows[I].IsParent and (Rows[I].URI <> '') then
        begin
          Targets[N] := Rows[I].URI;
          Inc(N);
        end;
      SetLength(Targets, N);
      if Length(Targets) = 0 then
        Exit;
    end
    else
    begin
      if (not PanelRowIsDirectory(Row)) or (Row.URI = '') then
        Exit;
      SetLength(Targets, 1);
      Targets[0] := Row.URI;
    end;
  end;

  if Assigned(FFolderSizeMgr) then
  begin
    OpenStub(skShellInfo, FolderSizeStubTitle,
      T('ui.folderSize.working', 'Calculating... Esc=Cancel'));
    FFolderSizeMgr.StartCalculation(Side, Targets[0], Targets);
  end;
end;

procedure TDualPanelWindow.InsertPanelItemToCmdLine(AFullPath: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  Piece, Name: string;
begin
  if FConsoleMode then
    Exit;
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  if Ws.Kind <> wkPanels then
    Exit;
  // The "Reading..." and error rows have no URI; they are messages, not items.
  if Row.IsParent or (Row.URI = '') then
    Exit;
  if AFullPath then
  begin
    Piece := PanelItemFullPath(Row.URI, Tab.CurrentURI, Row.IsParent);
    if Piece = '' then
      Exit;
  end
  else
  begin
    Name := Row.Text;
    while (Name <> '') and ((Name[Length(Name)] = '/') or
      (Name[Length(Name)] = '\')) do
      Delete(Name, Length(Name), 1);
    if Name = '' then
      Exit;
    Piece := Name;
  end;
  InsertTextToCmdLine(Piece, FCtrlEnterKeepFocus);
end;

procedure TDualPanelWindow.InsertPanelPathToCmdLine(AOtherPanel: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Uri, Piece: string;
begin
  if FConsoleMode then
    Exit;
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Side := Ws.State.ActiveSide;
  if AOtherPanel then
    Side := OppositeSide(Side);
  if Side = psLeft then
    Uri := ActiveTab(Ws.State.LeftPanel).CurrentURI
  else
    Uri := ActiveTab(Ws.State.RightPanel).CurrentURI;
  Piece := PanelItemFullPath(Uri, Uri, True);
  if Piece <> '' then
    InsertTextToCmdLine(Piece);
end;

procedure TDualPanelWindow.InsertTextToCmdLine(const AText: string; AKeepFocus: Boolean);
var
  Piece: string;
begin
  Piece := CmdLineQuoteIfNeeded(AText);
  if Assigned(FCmdLineMgr) then
  begin
    if (FCmdLineMgr.Text <> '') and (FCmdLineMgr.Cmd.Cursor > 0) and
       (FCmdLineMgr.Text[FCmdLineMgr.Cmd.Cursor] <> ' ') then
      Piece := ' ' + Piece;
    FCmdLineMgr.InsertText(Piece, AKeepFocus);
  end;
end;

procedure TDualPanelWindow.OpenViewOrEdit(AEdit: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  Panel: TPanelState;
begin
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  if Row.IsParent and not AEdit then
  begin
    CalculateFolderSizeUnderCursor;
    Exit;
  end;
  if Row.IsParent or (Row.URI = '') then
    Exit;
  if (not AEdit) and TabHasSelectedDirectories(Tab, Rows) then
  begin
    CalculateFolderSizeUnderCursor;
    Exit;
  end;
  if PanelRowIsDirectory(Row) then
  begin
    if not AEdit then
      CalculateFolderSizeUnderCursor;
    Exit;
  end;
  if AEdit then
    RunWithArchivePassword([Row.URI],
      procedure
      begin
        RequestOpenEditor(ReadableRowUri(Row));
      end, True)
  else
    RunWithArchivePassword([Row.URI],
      procedure
      begin
        RequestOpenViewer(ReadableRowUri(Row));
      end, True);
end;

procedure TDualPanelWindow.FolderDown;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  FileUri, ArcUri: string;
  Backend: IVirtualFileSystem;
begin
  // A file that is not an archive gets no reaction at all (FAR).
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  if Row.IsParent or (Row.URI = '') then
    Exit;
  if Row.IsDirectory then
  begin
    ActivateRow(Tab, Row);
    Exit;
  end;
  if not Row.URI.StartsWith('file:', True) or HasArchiveChain(Row.URI) then
    Exit;
  if FileHasZipSignature(FileUriToPath(Row.URI)) then
  begin
    NavigateActiveTo(EnsureArchiveRootUri(Row.URI));
    Exit;
  end;
  // The 7z plugin finds the format by content; enter only once it lists
  // the file (or asks for its password).
  FileUri := Row.URI;
  ArcUri := PathToSevenZipRootUri(FileUriToPath(FileUri));
  if not GlobalVfsRegistry.TryResolve(ArcUri, Backend) then
    Exit;
  Backend.ListDirectoryAsync(ArcUri, nil,
    procedure(const AItems: TArray<TVfsEntry>; const AError: TVfsError)
    var
      W: TDualPanelWorkspaceTab;
      P: TPanelState;
      Tb: TTab;
      Rs: TPanelRows;
      Cur: TPanelRow;
      I: Integer;
    begin
      if not (AError.Code in [vecOk, vecAccessDenied]) then
        Exit;
      // The cursor moved on while the plugin was reading: stay put.
      if not GetActiveRow(W, P, Tb, Rs, Cur, I) or not SameVfsUri(Cur.URI, FileUri) then
        Exit;
      FSkipArchivePasswordUri := '';
      FArchivePasswordRetry := False;
      NavigateActiveTo(ArcUri);
    end);
end;

procedure TDualPanelWindow.ToggleQuickView;
var
  Ws: TDualPanelWorkspaceTab;
  Other: TPanelSide;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Other := OppositeSide(Ws.State.ActiveSide);

  if PanelViewKind(Other) = pvkQuickView then
  begin
    CloseQuickView;
    Exit;
  end;
  FQuickViewFocused := False;

  if not IsPanelVisible(Other) then
  begin
    if Other = psLeft then
      Ws.State.LeftVisible := True
    else
      Ws.State.RightVisible := True;
    SaveActiveWorkspace(Ws);
    SyncDirWatches;
  end;
  // One "special" adjacent panel at a time (mirrors ToggleAdjacentInfoPanel).
  if PanelViewKind(Other) = pvkInfo then
    SetPanelViewKind(Other, pvkFiles);
  SetPanelViewKind(Other, pvkQuickView);
  NotifyChanged;
end;

function TDualPanelWindow.QuickViewTextShown: Boolean;
begin
  Result := QuickViewVisible and Assigned(FQuickText) and (FQuickText.Uri <> '') and
    (PanelViewKind(OppositeSide(ActiveWorkspace.State.ActiveSide)) = pvkQuickView) and
    not ((FSurfacePanelHandle <> 0) and SurfaceExists(FSurfacePanelHandle));
end;

function TDualPanelWindow.QuickViewPictureShown: Boolean;
begin
  Result := QuickViewVisible and (FQuickImageUri <> '') and
    (PanelViewKind(OppositeSide(ActiveWorkspace.State.ActiveSide)) = pvkQuickView) and
    not ((FSurfacePanelHandle <> 0) and SurfaceExists(FSurfacePanelHandle));
end;

{ Tab on the previewed file: a document plugin may open its own interactive
  view (pages, zoom) in the Quick View panel. }
function TDualPanelWindow.OpenQuickInteractive: Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  Panel: TPanelState;
begin
  Result := False;
  // The folder surface is already open: Tab only hands it the keyboard.
  if FQuickDirAuto and (FSurfacePanelHandle <> 0) and SurfaceExists(FSurfacePanelHandle) then
  begin
    FQuickSurfaceOwned := True;
    Exit(True);
  end;
  if (FSurfacePanelHandle <> 0) or not QuickViewVisible then
    Exit;
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) or Row.IsDirectory or Row.IsParent or
     (Row.URI = '') or IsOverlayImageExtension(Row.Extension) then
    Exit;
  if not DocumentProviders.TryQuickInteractive(Row.URI) then
    Exit;
  Result := (FSurfacePanelHandle <> 0) and SurfaceExists(FSurfacePanelHandle);
  FQuickSurfaceOwned := Result;
end;

procedure TDualPanelWindow.CloseQuickInteractive;
var
  H: Integer;
begin
  FQuickSurfaceOwned := False;
  FQuickDirAuto := False;
  // The folder under the cursor gets a new surface on the next paint.
  FQuickDirTried := '';
  if FSurfacePanelHandle = 0 then
    Exit;
  H := FSurfacePanelHandle;
  FSurfacePanelHandle := 0;
  SurfaceTabClosed(H);
  ClearOverlayPreview;
end;

function TDualPanelWindow.HandleQuickViewKey(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
var
  Plain: Boolean;
  Action: TQuickViewKeyAction;
begin
  Result := False;
  Plain := AShift * [ssCtrl, ssAlt, ssShift] = [];
  Action := ClassifyQuickViewFocusKey(FQuickViewFocused,
    QuickViewTextShown or QuickViewPictureShown or FQuickSurfaceOwned,
    FQuickSurfaceOwned,
    (FSurfacePanelHandle <> 0) and SurfaceExists(FSurfacePanelHandle),
    QuickViewTextShown, AKey, Plain);
  case Action of
    qvkaIgnore:
      Exit;
    qvkaDefocusLostContent:
      begin
        FQuickViewFocused := False;
        Exit;
      end;
    qvkaCloseSurfaceDead:
      begin
        CloseQuickInteractive;
        FQuickViewFocused := False;
        Exit;
      end;
    qvkaCloseSurfaceUnfocus:
      begin
        if FQuickDirAuto then
        begin
          // A folder map keeps its view; the cursor drives it again.
          FQuickSurfaceOwned := False;
          FQuickViewFocused := False;
        end
        else
        begin
          CloseQuickInteractive;
          FQuickViewFocused := False;
        end;
      end;
    qvkaSurfaceDeliver:
      begin
        if not SurfaceDeliverKey(FSurfacePanelHandle, AKey, AShift, AKeyChar) then
        begin
          // Backspace the folder map cannot use is at the top of a whole disk:
          // it stays in the map, as the file panel would move up (and the map
          // with it) or open its drive menu while it is not the active one.
          if not (FQuickDirAuto and (AKey = vkBack) and Plain) then
            Exit;
        end;
      end;
    qvkaUnfocus:
      FQuickViewFocused := False;
    qvkaScrollText:
      if not FQuickText.ScrollKey(AKey, AShift) then
        Exit;
  end;
  AKey := 0;
  AKeyChar := #0;
  Invalidate;
  Result := True;
end;

procedure TDualPanelWindow.CloseQuickView;
begin
  FQuickViewFocused := False;
  FQuickDirAuto := False;
  FQuickDirTried := '';
  if FQuickSurfaceOwned or (FSurfacePanelHandle <> 0) then
    CloseQuickInteractive;
  if PanelViewKind(psLeft) = pvkQuickView then
    SetPanelViewKind(psLeft, pvkFiles);
  if PanelViewKind(psRight) = pvkQuickView then
    SetPanelViewKind(psRight, pvkFiles);
  ClearOverlayPreview;
  if Assigned(FQuickText) then
    FQuickText.Clear;
  NotifyChanged;
end;

procedure TDualPanelWindow.QuickTextChanged(Sender: TObject);
begin
  if FAlive then
    NotifyChanged;
end;

procedure TDualPanelWindow.ScrollFilePanelByWheel(ASide: TPanelSide; ADelta: Integer);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  RowCount, PageSize: Integer;
  Model: IPanelModel;
begin
  Model := ModelForSide(ASide);
  if not Assigned(Model) or Model.IsLoading then
    Exit;
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  RowCount := Model.ItemCount;
  PageSize := BriefPageSize(Max(ListViewHeight, 1), ListColCountForSide(ASide));
  ScrollPanelByWheel(Tab, RowCount, PageSize, ADelta);
  if (RowCount <= PageSize) and (ASide = Ws.State.ActiveSide) then
    FShiftSelect.Clear;
  if ASide = psLeft then
    SetActiveTab(Ws.State.LeftPanel, Tab)
  else
    SetActiveTab(Ws.State.RightPanel, Tab);
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

function TDualPanelWindow.HandleMouseWheelAt(ALocalCol, ALocalRow,
  AWheelDelta: Integer): Boolean;
var
  Doc: TEditorWindow;
  Side: TPanelSide;
  Bounds: TRectI;
begin
  if Assigned(FSaver) and FSaver.Wake then
    Exit(True);
  if DiffViewVisible then
    Exit(FDiffView.HandleMouseWheel(AWheelDelta));
  if Assigned(FTopMenu) and FTopMenu.HandleMouseWheel(AWheelDelta) then
    Exit(True);
  if ActiveWorkspace.Kind = wkDocument then
  begin
    if HasOpenDialog or TopMenuOpen or HelpVisible then
      Exit(False);
    Doc := ActiveDocument;
    Exit(Assigned(Doc) and Doc.HandleMouseWheel(AWheelDelta));
  end;
  if Assigned(FInfoText) and (FInfoText.Uri <> '') and not FConsoleMode and
     not (HasOpenDialog or TopMenuOpen or HelpVisible or FolderTreeShown) and
     HitPanelSide(IsPanelVisible(psLeft), FLeftBounds, IsPanelVisible(psRight),
       FRightBounds, ALocalCol, ALocalRow, Side) and (PanelViewKind(Side) = pvkInfo) then
  begin
    FInfoText.ScrollBy(MouseWheelScrollDelta(AWheelDelta));
    Exit(True);
  end;
  // Quick View is always the side opposite the active one.
  Side := OppositeSide(ActiveWorkspace.State.ActiveSide);
  if Side = psLeft then
    Bounds := FLeftBounds
  else
    Bounds := FRightBounds;
  case ClassifyPanelMouseWheelHit(
    FolderTreeShown, Assigned(FDialog) and FDialog.Visible,
    FolderTreeShown and FFolderTreeCtrl.Bounds.Contains(ALocalCol, ALocalRow),
    QuickViewVisible and (PanelViewKind(Side) = pvkQuickView),
    Assigned(FQuickText) and (FQuickText.Uri <> ''),
    Bounds.Contains(ALocalCol, ALocalRow)) of
    pmwhFolderTree:
      begin
        // Over the folder tree the wheel scrolls it; the cursor and the focus stay.
        FFolderTreeCtrl.ScrollBy(MouseWheelScrollDelta(AWheelDelta));
        Exit(True);
      end;
    pmwhQuickView:
      begin
        FQuickText.ScrollBy(MouseWheelScrollDelta(AWheelDelta));
        Exit(True);
      end;
  end;
  Result := FWheelScrollsList and (ActiveWorkspace.Kind = wkPanels) and
    not (FConsoleMode or HasOpenDialog or TopMenuOpen or HelpVisible or FolderTreeShown) and
    HitPanelSide(IsPanelVisible(psLeft), FLeftBounds, IsPanelVisible(psRight),
      FRightBounds, ALocalCol, ALocalRow, Side) and (PanelViewKind(Side) = pvkFiles);
  if Result then
    ScrollFilePanelByWheel(Side, MouseWheelScrollDelta(AWheelDelta));
end;

function TDualPanelWindow.QuickViewVisible: Boolean;
begin
  // The Help window covers the panels; the image Overlay would paint over it.
  Result := (not FConsoleMode) and (not HelpVisible) and (ActiveWorkspace.Kind = wkPanels) and
    ((PanelViewKind(psLeft) = pvkQuickView) or (PanelViewKind(psRight) = pvkQuickView));
end;

function TDualPanelWindow.ThemeBodyBg: TAlphaColor;
var
  Fg: TAlphaColor;
begin
  ResolveChrome(pcpFrameIdle, False, Fg, Result);
end;

function TDualPanelWindow.SurfaceFullscreenBackground(out ABackground: TAlphaColor): Boolean;
var
  Doc: TEditorWindow;
begin
  ABackground := 0;
  Doc := ActiveDocument;
  Result := FAlive and not FConsoleMode and not HelpVisible and Assigned(Doc) and
    (ActiveWorkspace.Kind = wkDocument) and Doc.IsSurfaceFullscreen and
    not (Assigned(FDialog) and FDialog.Visible);
  if Result then
    ABackground := Doc.SurfaceBackground;
end;

function TDualPanelWindow.ToastArea: TRectI;
begin
  Result := TRectI.Make(0, 0, -1, -1);
  if (not Assigned(FToast)) or (FToast.DrawnBounds.Width <= 0) then
    Exit;
  Result := FToast.DrawnBounds;
  Result := TRectI.Make(Result.Left + Area.Left, Result.Top + Area.Top,
    Result.Right + Area.Left, Result.Bottom + Area.Top);
end;

function TDualPanelWindow.SaverPixelsVisible: Boolean;
begin
  Result := FSaverPixelsShown;
end;

function TDualPanelWindow.MarkdownImageOverlayVisible: Boolean;
var
  Doc: TEditorWindow;
begin
  Doc := ActiveDocument;
  // Host dialogs and the top menu drop-down are cells too; the image Overlay
  // would paint over them.
  Result := (not FConsoleMode) and (not HelpVisible) and Assigned(Doc) and
    not (Assigned(FDialog) and FDialog.Visible) and
    not (Assigned(FTopMenu) and FTopMenu.Active) and
    Doc.MarkdownImageOverlayVisible;
end;

procedure TDualPanelWindow.ShellOpenPath(const APath: string);
begin
  if APath = '' then
    Exit;
  // A console program runs in the built-in console or a terminal tab, so
  // its output stays on screen; anything else is the Windows shell's.
  if Assigned(FOnLaunchConsoleFile) and FOnLaunchConsoleFile(APath, lpDefault) then
  begin
    ShowKeyHint(hsConsoleProgram);
    NotifyChanged;
    Exit;
  end;
  // The platform's own opener (ShellExecute, xdg-open).
  if ShellOpenFile(APath) then
  begin
    NotifyChanged;
    Exit;
  end;
  // Without a desktop to open it, a file opens in the built-in viewer.
  if PlatformPosixPaths and LocalPathIsFile(APath) then
    OpenDocument(PathToFileUri(APath), True)
  else
    OpenStub(skShellInfo, 'Shell open failed', APath);
end;


// A file inside an archive has no path the Windows shell can open: unpack it
// into a fresh temp folder and open the copy. The folders are removed when the
// window is destroyed; any left over (a copy still open elsewhere, a crash)
// are purged after a day.
procedure TDualPanelWindow.ShellOpenArchiveEntry(const AURI, AName: string);
var
  Life: ILifeFlag;
  Root, Dir, Dst, LeafName: string;
  Old: string;
begin
  Life := FLife;
  Root := TPath.Combine(TPath.GetTempPath, 'mtn2-open');
  try
    if TDirectory.Exists(Root) then
      for Old in TDirectory.GetDirectories(Root) do
        if TDirectory.GetCreationTime(Old) < Now - 1 then
          TDirectory.Delete(Old, True);
  except
    // a folder still in use by the program it was opened in stays
  end;
  LeafName := SafeFileName(StringReplace(AName, '/', PathDelim, [rfReplaceAll]));
  if LeafName = '' then
    Exit;
  Dir := TPath.Combine(Root, TGUID.NewGuid.ToString.Trim(['{', '}']));
  Dst := TPath.Combine(Dir, LeafName);
  try
    ForceDirectories(Dir);
  except
    OpenStub(skShellInfo, 'Shell open failed', Dir);
    Exit;
  end;
  if not Assigned(FOpenTempDirs) then
    FOpenTempDirs := TStringList.Create;
  FOpenTempDirs.Add(Dir);
  FVfs.CopyAsync(AURI, PathToFileUri(Dst), nil, nil,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      if not Life.Alive then
        Exit;
      if ASuccess then
        ShellOpenPath(Dst)
      else if IsZipArchiveUri(AURI) and (ZipEntryToSevenZipUri(AURI) <> '') then
      begin
        // The built-in ZIP layer cannot decrypt AES or unpack every method;
        // 7z.dll can.
        if HostSevenZipDllMissing then
          OpenStub(skShellInfo, 'Shell open failed',
            AError.Message + '. ' + PlatformSevenZipEngineHint)
        else
          ShellOpenSevenZipEntry(ZipEntryToSevenZipUri(AURI), Dst, False);
      end
      else
        OpenStub(skShellInfo, 'Shell open failed', AError.Message);
    end, True);
end;

// Unpacks an entry through the 7z:// backend and opens the copy. A password
// request is answered through the archive password dialog, then the unpack
// is repeated once.
procedure TDualPanelWindow.ShellOpenSevenZipEntry(const ASevenUri, ADst: string;
  ARetried: Boolean);
var
  Life: ILifeFlag;
begin
  Life := FLife;
  FVfs.CopyAsync(ASevenUri, PathToFileUri(ADst), nil, nil,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      if not Life.Alive then
        Exit;
      if ASuccess then
      begin
        ShellOpenPath(ADst);
        Exit;
      end;
      if (AError.Code = vecAccessDenied) and not ARetried then
      begin
        FArchiveActionPath := ArchiveBasePath(ASevenUri);
        FArchiveProbeUri := ASevenUri;
        FArchiveAction :=
          procedure
          begin
            ShellOpenSevenZipEntry(ASevenUri, ADst, True);
          end;
        OpenArchiveActionPrompt(False);
        NotifyChanged;
      end
      else
        OpenStub(skShellInfo, 'Shell open failed', AError.Message);
    end, True);
end;

procedure TDualPanelWindow.LaunchExternal(AEdit: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  Uri, Path, Title: string;
  Paths: TArray<string>;
  Launch: TExternalLaunch;
  Ok: Boolean;
begin
  if not CanStartOperation then
    Exit;
  if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
    Exit;
  if Row.IsDirectory or Row.IsParent or (Row.URI = '') then
    Exit;
  if AEdit then
    Title := T('ui.externalTools.editTitle', 'External editor')
  else
    Title := T('ui.externalTools.viewTitle', 'External viewer');
  // Search results point at the real file through TargetURI.
  Uri := Row.TargetURI;
  if Uri = '' then
    Uri := Row.URI;
  Paths := FileUrisToLocalPaths([Uri]);
  if Length(Paths) = 0 then
  begin
    OpenStub(skShellInfo, Title,
      T('ui.externalTools.localOnly', 'Only for files on disk'));
    Exit;
  end;
  Path := Paths[0];
  Launch := ResolveExternalLaunch(GlobalExternalTools, AEdit, Path);
  case Launch.Kind of
    elkShellOpen:
      Ok := ShellOpenFile(Path);
    elkShellEdit:
      Ok := ShellEditFile(Path);
  else
    Ok := ShellRunDetached(Launch.CommandLine, ExtractFilePath(Path));
  end;
  if not Ok then
  begin
    if Launch.Kind = elkCommand then
      OpenStub(skShellInfo, Title, Launch.CommandLine)
    else
      OpenStub(skShellInfo, Title, Path);
  end
  else
    NotifyChanged;
end;

// Conflicts are ruled out by the dialog, so the batch is a plain move of
// each item to its new name in the same folder.
procedure TDualPanelWindow.StartRenameBatchJob(const ASources, ADests: TArray<string>);
var
  OldPaths, NewPaths: TArray<string>;
  I: Integer;
begin
  if not CanBeginAnotherJob then
    Exit;
  // Only batches on local disks can be undone later.
  OldPaths := FileUrisToLocalPaths(ASources);
  if Length(OldPaths) = Length(ASources) then
  begin
    SetLength(NewPaths, Length(ADests));
    for I := 0 to High(ADests) do
      NewPaths[I] := FileUriToPath(ADests[I]);
    try
      SaveRenameJournal(GetConfigFilePath(cRenameJournalFile), OldPaths, NewPaths);
    except
      // A journal that cannot be written only costs the undo.
    end;
  end
  else
    ClearRenameJournal(GetConfigFilePath(cRenameJournalFile));
  RunAfterShellRelease(ASources,
    procedure
    begin
      if not CanBeginAnotherJob then
        Exit;
      FJobs.BeginJobPairs(ASources, ADests, pjkMove, jomAsk);
      NotifyChanged;
    end);
end;

// The text goes to a temporary file opened in the editor; closing the editor
// hands the file's text back, so saving first is what makes edits count.
// The subscription is keyed to the plugin, so unloading the plugin drops it
// and a new request from the same plugin replaces a pending one.
procedure TDualPanelWindow.HostEditPluginText(const APluginId, AText: string;
  const AOnDone: TProc<string>);
var
  Path, Uri, Subscriber: string;
begin
  Subscriber := APluginId + cPluginEditSubscriberSuffix;
  Path := TPath.Combine(TPath.GetTempPath, 'mtn2-plugin-edit.txt');
  try
    WriteTextFileSafely(Path, AText, TUTF8Encoding.Create(False));
  except
    AOnDone(AText);
    Exit;
  end;
  Uri := PathToFileUri(Path);
  PluginSubscribe(Subscriber, 'doc.closed',
    procedure(const ATopic, APayloadJson: string)
    var
      Text: string;
    begin
      if not SameText(APayloadJson, PluginUriPayload(Uri)) then
        Exit;
      PluginEventsUnregister(Subscriber);
      Text := AText;
      try
        Text := TFile.ReadAllText(Path, TEncoding.UTF8);
        TFile.Delete(Path);
      except
      end;
      AOnDone(Text);
    end);
  RequestOpenEditor(Uri);
  NotifyChanged;
end;

procedure TDualPanelWindow.HostUndoRenameBatch;
var
  Olds, News, From, Back, FromUris, BackUris: TArray<string>;
  Skipped, I: Integer;
  JournalFile: string;
begin
  if not CanBeginAnotherJob then
    Exit;
  JournalFile := GetConfigFilePath(cRenameJournalFile);
  if not LoadRenameJournal(JournalFile, Olds, News) then
  begin
    FToast.Show(T('ui.multiRename.nothingToUndo', 'Nothing to undo'), '', tkInfo);
    Exit;
  end;
  Skipped := PlanRenameUndo(Olds, News,
    function(APath: string): Boolean
    begin
      Result := TFile.Exists(APath) or TDirectory.Exists(APath);
    end, From, Back);
  ClearRenameJournal(JournalFile);
  if Length(From) = 0 then
  begin
    FToast.Show(T('ui.multiRename.nothingToUndo', 'Nothing to undo'), '', tkInfo);
    Exit;
  end;
  SetLength(FromUris, Length(From));
  SetLength(BackUris, Length(From));
  for I := 0 to High(From) do
  begin
    FromUris[I] := PathToFileUri(From[I]);
    BackUris[I] := PathToFileUri(Back[I]);
  end;
  FToast.Show(Format(T('ui.multiRename.undone', 'Undone: %d, left as is: %d'),
    [Length(From), Skipped]), '', tkInfo);
  RunAfterShellRelease(FromUris,
    procedure
    begin
      if not CanBeginAnotherJob then
        Exit;
      FJobs.BeginJobPairs(FromUris, BackUris, pjkMove, jomAsk);
      NotifyChanged;
    end);
end;

procedure TDualPanelWindow.ExternalView;
begin
  LaunchExternal(False);
end;

procedure TDualPanelWindow.ExternalEdit;
begin
  LaunchExternal(True);
end;

procedure TDualPanelWindow.RunUserCommandCurrent(const AURI, ACommandTemplate: string);
var
  Path, CmdLine, WorkDir: string;
begin
  if (AURI = '') or (Trim(ACommandTemplate) = '') then
    Exit;
  Path := FileUriToPath(AURI);
  if Path = '' then
    Exit;
  CmdLine := BuildAssocCommandLine(ACommandTemplate, Path);
  WorkDir := ExtractFilePath(Path);
  if not ShellRunDetached(CmdLine, WorkDir) then
    OpenStub(skShellInfo, 'Command failed', CmdLine)
  else
    NotifyChanged;
end;

procedure TDualPanelWindow.OpenUserMenu;
begin
  if (ActiveWorkspace.Kind <> wkPanels) or not CanStartOperation then
    Exit;
  CloseTransientUiBeforeDialog;
  if Assigned(FUserMenuHost) then
    FUserMenuHost.OpenMenu;
end;

procedure TDualPanelWindow.OpenSortMenu;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
begin
  if ActiveWorkspace.Kind <> wkPanels then
    Exit;
  if not CanStartOperation then
    Exit;
  CloseTransientUiBeforeDialog;
  Ws := ActiveWorkspace;
  Panel := ActivePanel(Ws);
  if Assigned(FMenus) then
    FMenus.OpenSortMenu(Panel.SortColumn, Panel.SortDescending, Panel.SortByPriority,
      PluginColumnSchemeOf(ActiveTab(Panel).CurrentURI), Panel.SortPluginId);
end;

procedure TDualPanelWindow.OpenColumnModeMenu;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
begin
  if ActiveWorkspace.Kind <> wkPanels then
    Exit;
  if not CanStartOperation then
    Exit;
  CloseTransientUiBeforeDialog;
  Ws := ActiveWorkspace;
  Panel := ActivePanel(Ws);
  if Assigned(FMenus) then
    FMenus.OpenColumnModeMenu(Panel.ColumnMode, Panel.CustomColumns);
end;

procedure TDualPanelWindow.OpenAboutDialog;
begin
  if Assigned(FDialog) and FDialog.Visible then
    Exit;
  CloseTransientUiBeforeDialog;
  FDialogKind := hdkHelp;
  FDialog.Open(BuildAboutDialog, DialogCommand);
  NotifyChanged;
end;

procedure TDualPanelWindow.OpenUpdates;
begin
  if Assigned(FOnOpenUpdates) then
    FOnOpenUpdates(Self);
end;

procedure TDualPanelWindow.RestoreHiddenDialogsNow;
var
  Count: Integer;
begin
  Count := uHiddenDialogs.RestoreHiddenDialogs;
  if Count = 0 then
    Notice(T('ui.toast.noHiddenDialogs', 'No dialogs are hidden'))
  else
    Notice(T('ui.toast.hiddenDialogsRestored', 'Hidden dialogs will be shown again: %s'),
      IntToStr(Count));
end;

procedure TDualPanelWindow.HelperActiveChanged(AActive: Boolean);
begin
  if not FAlive then
    Exit;
  FHelperActive := AActive;
  if AActive then
    FToast.Show(T('ui.toast.adminHelperOn',
      'Administrator helper started: file operations run with administrator rights'),
      '', tkWarning)
  else
    FToast.Show(T('ui.toast.adminHelperOff', 'Administrator helper stopped'));
  if Assigned(FOnHelperActiveChanged) then
    FOnHelperActiveChanged(Self);
  NotifyChanged;
end;

function TDualPanelWindow.CanElevateLocal(const AURI: string): Boolean;
begin
  Result := Assigned(FElevatedIntf) and ElevationAvailable and
    not IsProcessElevated and
    not HasArchiveChain(AURI) and (FileUriToPath(AURI) <> '');
end;

procedure TDualPanelWindow.OfferElevated(const AAction: TProc);
var
  Life: ILifeFlag;
begin
  Life := FLife;
  if not ShowHostDialog(BuildConfirmDialog(
       T('ui.admin.title', 'Administrator rights'),
       T('ui.admin.confirm', 'Access denied. Repeat as administrator?')),
     procedure(ACmd, AValues: string)
     begin
       if Life.Alive and DialogCmdIsAccept(ACmd) then
         AAction();
     end, 'fileops.md') then
    Exit;
  NotifyChanged;
end;

procedure TDualPanelWindow.AskElevationPassword(const ADone: TProc<Boolean>);
var
  Life: ILifeFlag;
  Decl: TDialogDeclaration;
begin
  Life := FLife;
  Decl := BuildArchivePasswordDialog(T('ui.admin.passwordFor', 'Administrator rights (sudo)'),
    T('ui.admin.passwordPrompt', 'Password:'));
  Decl.Title := T('ui.admin.passwordTitle', 'Administrator password');
  if ShowHostDialog(Decl,
       procedure(ACmd, AValues: string)
       var
         Json: TJSONValue;
         Password: string;
       begin
         if not Life.Alive or not DialogCmdIsAccept(ACmd) then
         begin
           ADone(False);
           Exit;
         end;
         Password := '';
         Json := TJSONObject.ParseJSONValue(AValues);
         try
           if Json is TJSONObject then
             TJSONObject(Json).TryGetValue<string>('password', Password);
         finally
           Json.Free;
         end;
         TThread.CreateAnonymousThread(
           procedure
           var
             Accepted: Boolean;
             Msg: string;
           begin
             Accepted := ElevatedAuthenticate(Password, Msg);
             TThread.Queue(nil,
               procedure
               begin
                 if Life.Alive and not Accepted and Assigned(FToast) then
                   FToast.Show(T('ui.admin.passwordRejected', 'Password was not accepted'),
                     '', tkWarning);
                 ADone(Accepted);
               end);
           end).Start;
       end, 'fileops.md') then
    Exit;
  ADone(False);
end;

function TDualPanelWindow.ShowHostDialog(const ADecl: TDialogDeclaration;
  const AOnCommand: TProc<string, string>; const AHelpTopic: string;
  const AOnChange: TFunc<string, string>): Boolean;
begin
  Result := Assigned(FDialog) and not FDialog.Visible;
  if not Result then
    Exit;
  CloseTransientUiBeforeDialog;
  FDialogKind := hdkHost;
  FHostDialogCommand := AOnCommand;
  FHostDialogChange := AOnChange;
  FHostDialogLastValues := '';
  FHostDialogTopic := AHelpTopic;
  if ADecl.HelpTopic <> '' then
    FHostDialogTopic := ADecl.HelpTopic;
  FHostDialogDecl := ADecl;
  FDialog.Open(ADecl, DialogCommand);
  HostDialogChanged;
  NotifyChanged;
end;

function TDualPanelWindow.AskQuit(const AExtraBusy: TArray<string>;
  const AOnYes: TProc): Boolean;
var
  Lines: TArray<string>;
  Job: TPanelJobState;
  Info: TPluginJobInfo;
  Caption: string;
  Copies: Integer;
begin
  Lines := nil;
  Copies := 0;
  for Job in JobStates do
    if Job.Kind <> pjkPlugin then
      Inc(Copies);
  if Copies > 0 then
    Lines := Lines + [T('ui.exit.fileJobs', 'File operations: %d', [Copies])];
  for Info in PluginJobSnapshot do
    Lines := Lines + [T('ui.exit.pluginJob', 'Plugin job: %s', [Info.Title])];
  if Assigned(FWork) then
    for Caption in FWork.BusyTerminalCaptions do
      Lines := Lines + [T('ui.exit.terminal', 'Terminal with a running program: %s', [Caption])];
  for Caption in AExtraBusy do
    Lines := Lines + [Caption];
  Result := ShowHostDialog(
    BuildExitDialog(T('ui.exit.title', 'Exit'),
      T('ui.exit.question', 'Exit the program?'), Lines),
    procedure(AControlId, AValuesJson: string)
    begin
      if DialogCmdIsAccept(AControlId) then
        AOnYes();
    end);
end;

function TDualPanelWindow.HasBusyJob: Boolean;
begin
  Result := Assigned(FJobs) and FJobs.HasBusyJob;
end;

function TDualPanelWindow.JobStates: TArray<TPanelJobState>;
begin
  if Assigned(FJobs) then
    Result := FJobs.States
  else
    Result := nil;
end;

procedure TDualPanelWindow.OpenPluginListDialog;
begin
  if Assigned(FDialog) and FDialog.Visible then
    Exit;
  CloseTransientUiBeforeDialog;
  HostEnsureEveryPlugin;
  HostPluginsBegin;
  ShowPluginList(0);
end;

procedure TDualPanelWindow.BeginHostColorPick(const AFieldId: string);
var
  I: Integer;
  Start: TAlphaColor;
  Title: string;
begin
  // Keep what the user typed: the dialog is rebuilt from the declaration.
  for I := 0 to High(FHostDialogDecl.Controls) do
    case FHostDialogDecl.Controls[I].Kind of
      dckInput:
        if FHostDialogDecl.Controls[I].Id <> '' then
          InputLineSetText(FHostDialogDecl.Controls[I].Edit,
            FDialog.GetInputValue(FHostDialogDecl.Controls[I].Id));
      dckCheckbox:
        FHostDialogDecl.Controls[I].Checked := FDialog.GetCheckbox(FHostDialogDecl.Controls[I].Id);
      dckList, dckDropDown:
        FHostDialogDecl.Controls[I].SelectedIndex :=
          FDialog.GetListSelectedIndex(FHostDialogDecl.Controls[I].Id);
    end;
  FHostPickField := AFieldId;
  if not HexToColor(FDialog.GetInputValue(AFieldId), Start) then
    Start := cPickerNoColor;
  Title := T('ui.themeEditor.pickColor', 'Pick color');
  FDialogKind := hdkHostColorPicker;
  FDialog.Open(BuildColorPickerDialog(Title, Start), DialogCommand);
  NotifyChanged;
end;

procedure TDualPanelWindow.FinishHostColorPick(const AControlId: string);
var
  I: Integer;
  Hex: string;
  Picked: Boolean;
begin
  Picked := DialogCmdIsAccept(AControlId);
  Hex := '';
  if Picked then
    Hex := FDialog.GetColorPickerHex('picker');
  if Picked or DialogCmdIs(AControlId, 'clear') then
    for I := 0 to High(FHostDialogDecl.Controls) do
      if (FHostDialogDecl.Controls[I].Kind = dckInput) and
         SameText(FHostDialogDecl.Controls[I].Id, FHostPickField) then
        InputLineSetText(FHostDialogDecl.Controls[I].Edit, Hex);
  FDialog.Close;
  FDialogKind := hdkHost;
  FDialog.Open(FHostDialogDecl, DialogCommand);
  NotifyChanged;
end;

procedure TDualPanelWindow.ShowPluginList(ASelectedIndex: Integer);
begin
  FPluginMgr.ShowList(ASelectedIndex);
end;

function TDualPanelWindow.HandlePluginPermsCommand(const AControlId: string): Boolean;
begin
  Result := FPluginMgr.HandlePerms(AControlId);
end;

function TDualPanelWindow.HandlePluginInfoCommand(const AControlId: string): Boolean;
begin
  Result := FPluginMgr.HandleInfo(AControlId);
end;

function TDualPanelWindow.HandlePluginListCommand(const AControlId: string): Boolean;
begin
  // A list key the manager ignores leaves the dialog open: it gets its kind
  // back (DialogCommand clears it), or the next key would close the manager.
  if ClassifyPluginListCommand(AControlId) = uDualPanelOperations.plcNone then
  begin
    FDialogKind := hdkPluginList;
    Exit(True);
  end;
  Result := FPluginMgr.HandleList(AControlId);
end;

function TDualPanelWindow.CurrentHelpScreen: THelpScreen;
var
  Ws: TDualPanelWorkspaceTab;
  Doc: TEditorWindow;
begin
  Result := Default(THelpScreen);
  Result.ConsoleMode := FConsoleMode;
  Result.TopMenuActive := Assigned(FTopMenu) and FTopMenu.Active;
  if OverlayDialogVisible then
    Result.DialogKind := FDialogKind
  else
    Result.DialogKind := hdkNone;
  if Result.DialogKind = hdkCommandPalette then
    Result.DialogTopic := FPalette.SelectedHelpTopic
  else if Result.DialogKind = hdkHost then
    Result.DialogTopic := FHostDialogTopic;
  Result.SearchActive := OverlaySearchActive;
  Result.JobOverlay := OverlayJobActive;
  Result.UserMenu := OverlayUserMenuVisible;
  Result.SortMenu := OverlaySortMenuVisible;
  Result.ColumnModeMenu := OverlayColumnModeMenuVisible;
  Result.DrivePopup := OverlayDrivePopupVisible;
  Ws := ActiveWorkspace;
  Result.WorkspaceKind := Ws.Kind;
  Result.CmdFocused := CmdFocused;
  if Ws.Kind = wkPanels then
  begin
    Result.PanelURI := ActiveTab(ActivePanel(Ws)).CurrentURI;
    Result.PanelPluginHelp := HostPluginHelpForScheme(UriSchemeOf(Result.PanelURI));
  end
  else if Ws.Kind = wkDocument then
  begin
    Doc := ActiveDocument;
    if Assigned(Doc) then
      Result.DocumentTopic := Doc.DialogHelpTopic;
  end;
end;

procedure TDualPanelWindow.OpenHelp;
begin
  OpenHelpAt('');
end;

procedure TDualPanelWindow.OpenFeatures;
begin
  OpenHelpAt(cFeaturesTopic);
end;

procedure TDualPanelWindow.OpenHelpAt(const ATopic: string);
var
  Screen: THelpScreen;
  Topic: string;
begin
  if HelpVisible then
    Exit;
  Screen := CurrentHelpScreen;
  // Console mode shows no panels to paint the help over: go back to them.
  if FConsoleMode then
  begin
    KeymapToggleConsole;
    if FConsoleMode then
      Exit;
  end;
  if not Assigned(FHelp) then
  begin
    FHelp := THelpViewer.Create(Theme);
    FHelp.OnChanged := HelpChanged;
  end;
  // The help window is modal over menus and dialogs alike, so they stay
  // open underneath: Esc returns to where F1 was pressed.
  Topic := ATopic;
  if Topic = '' then
    Topic := HelpTopicForScreen(Screen);
  if FHelp.Open(Topic) then
  begin
    NotifyChanged;
    Exit;
  end;
  // No resource\<language>\help\index.md next to the exe: the built-in key summary.
  if not CanStartOperation then
    Exit;
  CloseTransientUiBeforeDialog;
  FDialogKind := hdkHelp;
  FDialog.Open(BuildHelpDialog, DialogCommand);
  NotifyChanged;
end;

procedure TDualPanelWindow.HelpChanged(Sender: TObject);
begin
  if FAlive then
    NotifyChanged;
end;

function TDualPanelWindow.HelpVisible: Boolean;
begin
  Result := (Assigned(FHelp) and FHelp.Visible) or DiffViewVisible;
end;

function TDualPanelWindow.DiffViewVisible: Boolean;
begin
  Result := Assigned(FDiffView) and FDiffView.Visible;
end;

procedure TDualPanelWindow.OpenFolderHistoryDialog;
begin
  FFolderHistory.OpenList;
end;

procedure TDualPanelWindow.OpenFolderFrecentDialog;
begin
  FFolderHistory.OpenFrecent;
end;

procedure TDualPanelWindow.OpenCmdHistoryDialog;
begin
  FCmdHistory.OpenList;
end;

procedure TDualPanelWindow.BeginApplyCommand;
begin
  if Assigned(FUserMenuHost) then
    FUserMenuHost.BeginApply;
end;

procedure TDualPanelWindow.OpenFileHistoryDialog;
begin
  FFileHistory.OpenList;
end;

procedure TDualPanelWindow.OpenCommandPalette;
begin
  HostEnsureAllPlugins;
  FPalette.HasFullscreen := Assigned(FOnToggleFullscreen);
  FPalette.OpenList;
end;

procedure TDualPanelWindow.HostOpenHistoryFile(const AURI: string; AEdit: Boolean);
var
  Path: string;
begin
  // A local file that is gone would open as a new empty buffer in F4 (the
  // editor creates files on save) -- say so instead; Del removes the entry.
  Path := FileUriToPath(AURI);
  if (Path <> '') and not TFile.Exists(Path) then
  begin
    OpenStub(skShellInfo, T('ui.fileHistory.missingTitle', 'File not found'), Path);
    Exit;
  end;
  if AEdit then
    RequestOpenEditor(AURI)
  else
    RequestOpenViewer(AURI);
end;

procedure TDualPanelWindow.HostGotoHistoryFile(const AURI: string);
var
  Path, Parent: string;
begin
  Path := FileUriToPath(AURI);
  if Path <> '' then
  begin
    if not TDirectory.Exists(ExtractFileDir(Path)) then
    begin
      OpenStub(skShellInfo, T('ui.fileHistory.missingTitle', 'File not found'), Path);
      Exit;
    end;
    GotoFileLocation(Path);
    Exit;
  end;
  // Archive / SFTP: parent in the same VFS, cursor on the name.
  Parent := ParentVfsUri(AURI);
  if Parent = '' then
    Exit;
  ArmPendingSelect(ActiveWorkspace.State.ActiveSide, VfsUriTitle(AURI), '', False);
  NavigateActiveTo(Parent);
end;

procedure TDualPanelWindow.OpenFolderHotlistDialog;
begin
  FFolderHotlist.OpenList;
end;

procedure TDualPanelWindow.BeginFolderHotlistAdd;
begin
  FFolderHotlist.BeginAdd;
end;

procedure TDualPanelWindow.OpenWorkspaceLibraryDialog;
begin
  FWorkspaceLibrary.OpenList;
end;

procedure TDualPanelWindow.BeginWorkspaceLibrarySave;
begin
  FWorkspaceLibrary.BeginSave;
end;

procedure TDualPanelWindow.FindToWorkspace;
var
  Ws: TDualPanelWorkspaceTab;
  Tab: TTab;
  Rows: TPanelRows;
  Keys: TArray<string>;
  Targets: TArray<TWorkspaceLinkNode>;
  R: TPanelRow;
  N: Integer;
  Marked: Boolean;
  Uri: string;
  Side: TPanelSide;
begin
  if not CanStartOperation then
    Exit;
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Side := Ws.State.ActiveSide;
  Tab := ActiveTab(ActivePanel(Ws));
  Rows := RowsForSide(Side);
  Marked := Length(Tab.SelectedURIs) > 0;
  Keys := TabSelectionKeys(Tab);
  for R in Rows do
  begin
    if R.IsParent or (R.URI = '') then
      Continue;
    if Marked and not SelectionKeysHas(Keys, R.URI) then
      Continue;
    Uri := R.TargetURI;
    if Uri = '' then
      Uri := R.URI;
    // Links to a place inside an archive or a plugin scheme cannot be opened
    // from the Workspace panel, so only paths of the file system are linked.
    if FileUriToPath(Uri) = '' then
      Continue;
    N := Length(Targets);
    SetLength(Targets, N + 1);
    Targets[N].TargetURI := Uri;
    Targets[N].IsDir := R.IsDirectory;
  end;
  if Length(Targets) = 0 then
  begin
    OpenStub(skShellInfo, T('ui.workspace.addTitle', 'Workspace'),
      T('ui.workspace.addNone', 'There is nothing to link: only the items that are files or folders of the disk can be added'));
    Exit;
  end;
  FWorkspaceLibrary.BeginFindToWorkspace(Targets);
end;

procedure TDualPanelWindow.ShowWorkspaceBeside;
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Cur: string;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Side := Ws.State.ActiveSide;
  Cur := ActiveTab(ActivePanel(Ws)).CurrentURI;
  if IsWorkspaceUri(Cur) then
    ReloadSidesShowing(Cur)
  else
  begin
    NavigateSideTo(OppositeSide(Side), MakeWorkspaceUri(''));
    Ws := ActiveWorkspace;
    Ws.State.ActiveSide := Side;
    SaveActiveWorkspace(Ws);
  end;
  NotifyChanged;
end;

procedure TDualPanelWindow.OpenSshConnectionsDialog;
begin
  FSshConnections.OpenList;
end;

procedure TDualPanelWindow.OpenUserAssociationsDialog;
begin
  FUserAssociations.OpenList;
end;

procedure TDualPanelWindow.OpenSshTerminal(const AConnectionId: string);
begin
  OpenTerminal(cShellProfileSshPrefix + AConnectionId, ActiveLocalPath);
end;

function TDualPanelWindow.WorkspaceLibraryId: string;
begin
  Result := WorkspaceLiveId;
end;

procedure TDualPanelWindow.RestoreWorkspaceLibrary(const AId: string);
var
  Ws: TDualPanelWorkspaceTab;
begin
  if AId = '' then
    Exit;
  if not WorkspaceLibraryRestore(AId) then
    Exit;
  if not FAlive then
    Exit;
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if IsWorkspaceUri(ActiveTab(Ws.State.LeftPanel).CurrentURI) then
    LoadSide(psLeft);
  if IsWorkspaceUri(ActiveTab(Ws.State.RightPanel).CurrentURI) then
    LoadSide(psRight);
end;

procedure TDualPanelWindow.OpenThemeDialog;
begin
  FThemeDlg.OpenPicker;
end;

function TDualPanelWindow.ActiveColumnsScheme: string;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Result := '';
  Ws := ActiveWorkspace;
  if Ws.Kind = wkPanels then
    Result := PluginColumnSchemeOf(ActiveTab(ActivePanel(Ws)).CurrentURI);
end;

procedure TDualPanelWindow.OpenColumnsConfigDialog;
var
  Config: TCustomColumnsConfig;
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Config := DefaultCustomColumnsConfig;
  if Ws.Kind = wkPanels then
    Config := ActivePanel(Ws).CustomColumns;
  FSettings.OpenColumns(Config, ActiveColumnsScheme);
end;

procedure TDualPanelWindow.OpenMaskGroupsDialog;
begin
  FSettings.OpenMaskGroups;
end;

procedure TDualPanelWindow.OpenDisplayDialog;
begin
  FSettings.OpenDisplay;
end;

procedure TDualPanelWindow.OpenInterfaceDialog;
begin
  FSettings.OpenInterface;
end;

procedure TDualPanelWindow.OpenExternalToolsDialog;
begin
  FSettings.OpenExternalTools;
end;

procedure TDualPanelWindow.OpenConsoleOptionsDialog;
begin
  FSettings.OpenConsoleOptions;
end;

procedure TDualPanelWindow.BeginSaveConsoleOutput;
begin
  if not Assigned(FOnSaveConsoleOutput) or not CanStartOperation then
    Exit;
  CloseTransientUiBeforeDialog;
  FDialogKind := hdkConsoleSave;
  FDialog.Open(BuildInputDialog(T('ui.console.saveTitle', 'Save console output'),
    T('ui.console.savePrompt', 'File:'),
    TPath.Combine(PlatformDocumentsDir, 'console-output.txt')), DialogCommand);
  NotifyChanged;
end;

function TDualPanelWindow.HandleConsoleSaveCommand(const AControlId: string;
  const AFields: TDialogCommandFields): Boolean;
var
  Path, Err: string;
begin
  Result := True;
  Path := Trim(AFields.Name);
  if DialogCmdIsAccept(AControlId) and (Path <> '') and Assigned(FOnSaveConsoleOutput) then
  begin
    FDialog.Close;
    if FOnSaveConsoleOutput(Path, Err) then
      FToast.Show(T('ui.toast.consoleSaved', 'Console output saved: %s'), Path)
    else
      FToast.Show(T('ui.toast.consoleSaveFailed', 'Could not save the console output') +
        ': ' + Err, '', tkWarning);
    Exit;
  end;
  FDialog.Close;
end;

function TDualPanelWindow.SettingsFileDefaultPath: string;
var
  Dir: string;
begin
  Dir := PanelCommandCwd;
  if (Dir = '') or not TDirectory.Exists(Dir) then
    Dir := PlatformDocumentsDir;
  Result := TPath.Combine(Dir, 'mtn2-settings.zip');
end;

procedure TDualPanelWindow.SaveSettings;
var
  Err: string;
begin
  if not Assigned(FOnSaveSettings) then
    Exit;
  if FOnSaveSettings(Err) then
    FToast.Show(T('ui.toast.settingsSaved', 'Settings saved'), '', tkInfo)
  else
    FToast.Show(T('ui.toast.settingsSaveFailed', 'Could not save the settings: %s'),
      Err, tkWarning);
end;

procedure TDualPanelWindow.BeginExportSettings;
begin
  if not Assigned(FOnExportSettings) or not CanStartOperation then
    Exit;
  CloseTransientUiBeforeDialog;
  FDialogKind := hdkSettingsExport;
  FDialog.Open(BuildSettingsFileDialog(T('ui.settings.exportTitle', 'Export settings'),
    T('ui.settings.exportPrompt', 'Write the settings to the file:'),
    SettingsFileDefaultPath), DialogCommand);
  NotifyChanged;
end;

procedure TDualPanelWindow.BeginImportSettings;
begin
  if not Assigned(FOnImportSettings) or not CanStartOperation then
    Exit;
  CloseTransientUiBeforeDialog;
  FDialogKind := hdkSettingsImport;
  FDialog.Open(BuildSettingsFileDialog(T('ui.settings.importTitle', 'Import settings'),
    T('ui.settings.importPrompt', 'Read the settings from the file:'),
    SettingsFileDefaultPath), DialogCommand);
  NotifyChanged;
end;

procedure TDualPanelWindow.OpenEnvironmentProfiles;
var
  Path: string;
begin
  if not CanStartOperation then
    Exit;
  Path := DefaultEnvProfilesPath;
  if not EnsureEnvProfilesFile(Path) then
  begin
    HostWarnJob(T('ui.environment.createFailed', 'Could not create') + ' ' + Path);
    Exit;
  end;
  OpenDocument(PathToFileUri(Path), False);
end;

procedure TDualPanelWindow.BeginConfigLocation;
var
  Plan: TConfigModePlan;
  OkText: string;
begin
  if not Assigned(FOnSwitchConfigMode) or not CanStartOperation then
    Exit;
  CloseTransientUiBeforeDialog;
  Plan := PlanConfigModeSwitch;
  if Plan.CanSwitch then
    OkText := T('ui.configMode.switch', 'Switch')
  else
    OkText := T('ui.configMode.close', 'Close');
  FDialogKind := hdkConfigLocation;
  FDialog.Open(BuildConfigLocationDialog(T('ui.configMode.title', 'Settings location'),
    ConfigModeSummaryLines(Plan), OkText), DialogCommand);
  NotifyChanged;
end;

function TDualPanelWindow.HandleConfigLocationCommand(const AControlId: string): Boolean;
var
  Plan: TConfigModePlan;
  Leftover: Integer;
  Err, Msg: string;
begin
  Result := True;
  FDialog.Close;
  if not DialogCmdIsAccept(AControlId) or not Assigned(FOnSwitchConfigMode) then
    Exit;
  // The files may have changed while the dialog was open.
  Plan := PlanConfigModeSwitch;
  if not Plan.CanSwitch then
    Exit;
  if FOnSwitchConfigMode(Leftover, Err) then
  begin
    if Plan.ToMode = cmPortable then
      Msg := T('ui.toast.configModePortable', 'Portable mode is on: the settings are next to the program.')
    else
      Msg := T('ui.toast.configModeStandard', 'Standard mode is on: the settings are in the user folder.');
    if Leftover > 0 then
      Msg := Msg + ' ' + Format(T('ui.toast.configModeLeftover',
        '%d old files could not be deleted.'), [Leftover]);
    FToast.Show('%s', Msg);
  end
  else
    FToast.Show(T('ui.toast.configModeFailed',
      'Could not switch the mode; the settings stay where they were') + ': ' + Err, '', tkWarning);
end;

function TDualPanelWindow.HandleSettingsFileCommand(AKind: THostDialogKind;
  const AControlId: string; const AFields: TDialogCommandFields): Boolean;
var
  Path, Err: string;
  Done: Boolean;
begin
  Result := True;
  Path := Trim(AFields.Name);
  if not (DialogCmdIsAccept(AControlId) and (Path <> '')) then
  begin
    FDialog.Close;
    Exit;
  end;
  FDialog.Close;
  if AKind = hdkSettingsExport then
  begin
    if not Assigned(FOnExportSettings) then
      Exit;
    Done := FOnExportSettings(Path, Err);
    if Done then
      FToast.Show(T('ui.toast.settingsExported', 'Settings written: %s'), Path)
    else
      FToast.Show(T('ui.toast.settingsExportFailed', 'Could not export the settings') +
        ': ' + Err, '', tkWarning);
  end
  else
  begin
    if not Assigned(FOnImportSettings) then
      Exit;
    Done := FOnImportSettings(Path, Err);
    if Done then
      FToast.Show(T('ui.toast.settingsImported',
        'Settings imported. Restart MTN2 to apply them.'))
    else
      FToast.Show(T('ui.toast.settingsImportFailed', 'Could not import the settings') +
        ': ' + Err, '', tkWarning);
  end;
end;

procedure TDualPanelWindow.ClearConsoleBuffer;
begin
  if Assigned(FOnClearConsoleBuffer) then
    FOnClearConsoleBuffer(Self);
end;

procedure TDualPanelWindow.OpenMarkdownColorsDialog;
begin
  FSettings.OpenMarkdownColors;
end;

procedure TDualPanelWindow.OpenColorCodingDialog;
begin
  FColorCoding.OpenList;
end;

procedure TDualPanelWindow.OpenKeymapDialog;
begin
  FKeymapDlg.OpenList;
end;

function TDualPanelWindow.ActiveLocalPath: string;
var
  Ws: TDualPanelWorkspaceTab;
  URI: string;
begin
  Result := '';
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  URI := ActiveTab(ActivePanel(Ws)).CurrentURI;
  Result := FileUriToPath(URI);
end;

procedure TDualPanelWindow.BeginBranchView;
var
  Life: ILifeFlag;
  RootPath, OriginName: string;
  OriginViewPos: Integer;
  Opts: TFindOptions;
  Token: IJobCancelToken;
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;

  // A branch session leaves on the second Ctrl+B. An Alt+F7 session is the
  // same find:// panel and is left for the "not available" stub below.
  function LeaveBranch: Boolean;
  var
    Ws: TDualPanelWorkspaceTab;
    Panel: TPanelState;
    Tab: TTab;
    Rows: TPanelRows;
    Row: TPanelRow;
    Idx: Integer;
    Data: TFindSessionData;
    Target: TBranchExit;
  begin
    Result := False;
    if not GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx) then
      Exit;
    if not IsFindUri(Tab.CurrentURI) then
      Exit;
    if not TryGetFindSessionFromUri(Tab.CurrentURI, Data) or not Data.Branch then
      Exit;
    Result := True;
    if Row.IsParent then
      Target := DecideBranchExit(True, '', FindSessionParentFileUri(Tab.CurrentURI),
        Data.BranchOriginName, Data.BranchOriginViewPos)
    else
      Target := DecideBranchExit(False, Row.URI, '', '', -1);
    if Target.URI = '' then
      Exit;
    NavigateActiveTo(Target.URI);
    // Leaving find:// for its root selects an empty name. The row to stand
    // on is written after that, or the cursor stays on the first line.
    ArmPendingSelect(Ws.State.ActiveSide, Target.SelectName, '', False);
    if Target.ApplyViewPos then
      FPendingViewPos := Target.ViewPos
    else
      FPendingViewPos := -1;
  end;

begin
  Life := FLife;
  if not CanStartOperation then
    Exit;
  if LeaveBranch then
    Exit;
  RootPath := ActiveLocalPath;
  if RootPath = '' then
  begin
    OpenStub(skShellInfo, 'Branch view', 'Not available for this location');
    Exit;
  end;

  OriginName := '';
  OriginViewPos := -1;
  if GetActiveRowContext(Ws, Panel, Tab, Rows) then
  begin
    // Captured before the walk: the cursor can move while the list is built.
    OriginName := PendingSelectNameAtCursor(Rows, Tab.CursorIndex);
    OriginViewPos := Tab.CursorIndex - Tab.ScrollOffset;
  end;

  Opts := DefaultFindOptions(RootPath, '*.*', True);
  Token := TJobCancelToken.Create;
  // No live progress UI for v1 - the walk is off-thread and the panel just
  // navigates to the flat result list once it finishes, same as Find without
  // its dialog/overlay (see FSearchUi's AOnNavigateFindResults callback,
  // which this mirrors: RegisterFindSession + NavigateActiveTo the session
  // URI, reusing the exact same find:// panel plumbing).
  FindFilesRouted(Opts, Token,
    procedure(AFoundCount: Integer; const ACurrentDir: string)
    begin
    end,
    procedure(const AHits: TArray<TFindHit>; const AError: TVfsError;
      ATruncated: Boolean)
    var
      Sid: string;
    begin
      if not Life.Alive then
        Exit;
      Sid := RegisterFindSession(RootPath, '*.*', AHits);
      SetFindSessionBranch(Sid, OriginName, OriginViewPos);
      NavigateActiveTo(MakeFindSessionUri(Sid));
    end);
end;

procedure TDualPanelWindow.OpenTerminalProfileDialog;
begin
  FSettings.OpenTerminalProfiles;
end;

procedure TDualPanelWindow.OpenConsoleProfileDialog;
begin
  FSettings.OpenConsoleProfiles;
end;

procedure TDualPanelWindow.OpenDirSync;
var
  Ws: TDualPanelWorkspaceTab;
  SrcURI, DstURI: string;
  DestSide: TPanelSide;
begin
  if not Assigned(FDirSync) then
    Exit;
  Ws := ActiveWorkspace;
  SrcURI := ActiveTab(ActivePanel(Ws)).CurrentURI;
  DestSide := OppositeSide(Ws.State.ActiveSide);
  if DestSide = psLeft then
    DstURI := ActiveTab(Ws.State.LeftPanel).CurrentURI
  else
    DstURI := ActiveTab(Ws.State.RightPanel).CurrentURI;
  FDirSync.Open(SrcURI, DstURI);
end;

procedure TDualPanelWindow.CloseUserMenu;
begin
  if Assigned(FMenus) then
    FMenus.CloseUserMenu;
end;

procedure TDualPanelWindow.CloseSortMenu;
begin
  if Assigned(FMenus) then
    FMenus.CloseSortMenu;
end;

procedure TDualPanelWindow.CloseColumnModeMenu;
begin
  if Assigned(FMenus) then
    FMenus.CloseColumnModeMenu;
end;

procedure TDualPanelWindow.HostUserMenuAction(AAction: TUserMenuAction;
  AParent: TUserMenuItem; AIndex: Integer);
begin
  if Assigned(FUserMenuHost) then
    FUserMenuHost.HandleMenuAction(AAction, AParent, AIndex);
end;

function TDualPanelWindow.HostUserMenuContext: TUserMenuContext;

  function PanelInfo(ASide: TPanelSide): TUserMenuPanelInfo;
  var
    Ws: TDualPanelWorkspaceTab;
    Tab: TTab;
    Rows: TPanelRows;
    Row: TPanelRow;
    Names, Keys: TArray<string>;
    N: Integer;

    function RowName(const ARow: TPanelRow): string;
    begin
      Result := ARow.Text;
      // Folders are listed as "name/".
      while (Result <> '') and CharInSet(Result[Length(Result)], ['/', '\']) do
        Delete(Result, Length(Result), 1);
    end;

  begin
    Result := Default(TUserMenuPanelInfo);
    Ws := ActiveWorkspace;
    if ASide = psLeft then
      Tab := ActiveTab(Ws.State.LeftPanel)
    else
      Tab := ActiveTab(Ws.State.RightPanel);
    Result.Path := FileUriToPath(Tab.CurrentURI);
    // Rows of a listing that is not a disk folder (plugin lists, archives, find
    // results) are not files: a macro must not hand their names to a program.
    if Result.Path = '' then
      Exit;
    Rows := RowsForSide(ASide);
    if Length(Rows) > 0 then
    begin
      Row := Rows[EnsureRange(Tab.CursorIndex, 0, High(Rows))];
      if not Row.IsParent then
        Result.CurrentName := RowName(Row);
    end;
    Keys := TabSelectionKeys(Tab);
    // One allocation for the selection. Growing the list per row stalls the
    // user menu when many files are selected.
    SetLength(Names, Length(Rows));
    N := 0;
    for Row in Rows do
      if not Row.IsParent and SelectionKeysHas(Keys, Row.URI) then
      begin
        Names[N] := RowName(Row);
        Inc(N);
      end;
    SetLength(Names, N);
    if (Length(Names) = 0) and (Result.CurrentName <> '') then
      Names := [Result.CurrentName];
    Result.SelectedNames := Names;
  end;

var
  Active: TPanelSide;
begin
  Active := ActiveWorkspace.State.ActiveSide;
  Result.Active := PanelInfo(Active);
  if Active = psLeft then
    Result.Passive := PanelInfo(psRight)
  else
    Result.Passive := PanelInfo(psLeft);
end;

procedure TDualPanelWindow.HostRunUserMenuCommand(const ACommand: string;
  AReturnToPanels: Boolean);
begin
  // Like a typed command, minus clearing the command line: whatever the
  // user was typing there stays.
  SetCmdFocused(False);
  NotifyChanged;
  if Assigned(FOnRunCommand) then
    FOnRunCommand(ACommand, PanelCommandCwd);
  if AReturnToPanels and Assigned(FOnReturnWhenDone) then
    FOnReturnWhenDone(Self);
end;

procedure TDualPanelWindow.DrawUserMenu;
begin
  if Assigned(FMenus) then
    FMenus.DrawUserMenu(Buffer);
end;

procedure TDualPanelWindow.DrawSortMenu;
begin
  if Assigned(FMenus) then
    FMenus.DrawSortMenu(Buffer);
end;

procedure TDualPanelWindow.DrawColumnModeMenu;
begin
  if Assigned(FMenus) then
    FMenus.DrawColumnModeMenu(Buffer);
end;

function TDualPanelWindow.HandleUserMenuInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  if Assigned(FMenus) then
    Result := FMenus.HandleUserMenuInput(AKey, AShift, AKeyChar)
  else
    Result := False;
end;

function TDualPanelWindow.HandleSortMenuInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  if Assigned(FMenus) then
    Result := FMenus.HandleSortMenuInput(AKey, AShift, AKeyChar)
  else
    Result := False;
end;

function TDualPanelWindow.HandleColumnModeMenuInput(var AKey: Word;
  AShift: TShiftState; var AKeyChar: Char): Boolean;
begin
  if Assigned(FMenus) then
    Result := FMenus.HandleColumnModeMenuInput(AKey, AShift, AKeyChar)
  else
    Result := False;
end;

procedure TDualPanelWindow.RefreshActive;
var
  Ws: TDualPanelWorkspaceTab;
begin
  InvalidateFreeSpace;
  Ws := ActiveWorkspace;
  LoadSide(Ws.State.ActiveSide);
  if Ws.Kind = wkPanels then
    FToast.Show(T('ui.toast.refreshed', 'Panel refreshed'));
end;

function TDualPanelWindow.ListViewHeight: Integer;
begin
  // FListTop/Bottom stay 0,0 until LayoutPanels - treating that as ViewH=1 would
  // force ScrollOffset := CursorIndex on async list load and hide all rows above.
  if (Area.Height < 6) or (FListBottom <= FListTop) then
    Exit(0);
  Result := FListBottom - FListTop + 1;
  if Result < 1 then
    Result := 0;
end;

function TDualPanelWindow.ListWidthForSide(ASide: TPanelSide): Integer;
var
  B: TRectI;
begin
  if ASide = psLeft then
    B := FLeftBounds
  else
    B := FRightBounds;
  // List area: inner width minus scrollbar column.
  Result := B.Width - 3;
  if Result < 1 then
    Result := 0;
end;

function TDualPanelWindow.ListColCountForSide(ASide: TPanelSide): Integer;
var
  Ws: TDualPanelWorkspaceTab;
  Mode: TPanelColumnMode;
  W: Integer;
begin
  W := ListWidthForSide(ASide);
  if W < 1 then
    Exit(1);
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Mode := Ws.State.LeftPanel.ColumnMode
  else
    Mode := Ws.State.RightPanel.ColumnMode;
  Result := ModelColumnCount(Mode, W, ModelForSide(ASide));
end;

procedure TDualPanelWindow.SyncPanelScrollAfterLayout;
var
  Ws: TDualPanelWorkspaceTab;
  ViewH, Cols: Integer;
  Side: TPanelSide;
  Panel: TPanelState;
  Tab: TTab;
  RowCount: Integer;
  OldScroll, OldCursor: Integer;
  OldWheelScrolled: Boolean;
  Changed: Boolean;
  M: IPanelModel;
begin
  ViewH := ListViewHeight;
  if ViewH < 1 then
    Exit;
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Changed := False;
  for Side := Low(TPanelSide) to High(TPanelSide) do
  begin
    if Side = psLeft then
      Panel := Ws.State.LeftPanel
    else
      Panel := Ws.State.RightPanel;
    // While the list is read, the model holds a one-row placeholder: fitting
    // the cursor to it would drop the saved position to the first row.
    M := ModelForSide(Side);
    if Assigned(M) and M.IsLoading then
      Continue;
    Tab := ActiveTab(Panel);
    OldScroll := Tab.ScrollOffset;
    OldCursor := Tab.CursorIndex;
    Cols := ListColCountForSide(Side);
    if Assigned(M) then
      RowCount := M.ItemCount
    else
      RowCount := 0;
    OldWheelScrolled := Tab.WheelScrolled;
    SyncPanelViewport(Tab, RowCount, ViewH, Cols, FWheelScrollsList);
    if (Tab.ScrollOffset <> OldScroll) or (Tab.CursorIndex <> OldCursor) or
       (Tab.WheelScrolled <> OldWheelScrolled) then
    begin
      SetActiveTab(Panel, Tab);
      if Side = psLeft then
        Ws.State.LeftPanel := Panel
      else
        Ws.State.RightPanel := Panel;
      Changed := True;
    end;
  end;
  if Changed then
    SaveActiveWorkspace(Ws);
end;

procedure TDualPanelWindow.EnsureCursorVisible(var ATab: TTab;
  ARowCount, AViewH: Integer; AColCount: Integer; AStep: Boolean);
begin
  EnsurePanelCursorVisible(ATab, ARowCount, AViewH, AColCount, AStep);
end;

procedure TDualPanelWindow.MoveCursor(ADelta: Integer);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  ViewH, Cols: Integer;
  Side: TPanelSide;
begin
  if not GetActiveRowContext(Ws, Panel, Tab, Rows) then
    Exit;
  FShiftSelect.Clear;
  Side := Ws.State.ActiveSide;
  Inc(Tab.CursorIndex, ADelta);
  ViewH := ListViewHeight;
  if ViewH < 1 then
    ViewH := 1;
  Cols := ListColCountForSide(Side);
  EnsureCursorVisible(Tab, Length(Rows), ViewH, Cols, Abs(ADelta) = 1);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  Invalidate;
  ShowSituationHint;
end;

procedure TDualPanelWindow.SwitchSide;
var
  Ws: TDualPanelWorkspaceTab;
  Other: TPanelSide;
begin
  // Tab toggles the keyboard between the file panel and a text Quick View;
  // the active side stays, so the previewed file does not change.
  if FQuickViewFocused then
  begin
    FQuickViewFocused := False;
    Invalidate;
    Exit;
  end;
  if OpenQuickInteractive then
  begin
    FQuickViewFocused := True;
    Invalidate;
    Exit;
  end;
  if QuickViewTextShown or QuickViewPictureShown then
  begin
    FQuickViewFocused := True;
    Invalidate;
    Exit;
  end;
  Ws := ActiveWorkspace;
  Other := OppositeSide(Ws.State.ActiveSide);
  if not IsPanelVisible(Other) then
    Exit;
  Ws.State.ActiveSide := Other;
  SaveActiveWorkspace(Ws);
  // Tabbing into a Quick View that shows no text (a picture, a folder) exits
  // it - that panel becomes the one you navigate. DrawPanel's
  // IsQuickViewTarget guard would also self-heal this visually next frame,
  // but closing it explicitly here also releases the decoded bitmap/cancels
  // any in-flight decode right away.
  if PanelViewKind(Other) = pvkQuickView then
    CloseQuickView;
  NotifyShellCwdSync;
  Invalidate;
end;

function TDualPanelWindow.CanStartPanelLayoutChange(
  const Ws: TDualPanelWorkspaceTab): Boolean;
begin
  Result := False;
  if Ws.Kind <> wkPanels then
    Exit;
  if not CanStartOperation then
    Exit;
  if Assigned(FMenus) and (FMenus.UserMenuVisible or FMenus.SortMenuVisible or
     FMenus.ColumnModeMenuVisible or FMenus.StubVisible) then
    Exit;
  if Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible then
    Exit;
  if FDrivePreviewActive then
    CancelDrivePreview;
  CancelFolderSize;
  Result := True;
end;

procedure TDualPanelWindow.SwapPanels;
var
  Ws: TDualPanelWorkspaceTab;
  TmpPanel: TPanelState;
  TmpPending, TreeFocused: Boolean;
begin
  Ws := ActiveWorkspace;
  if not CanStartPanelLayoutChange(Ws) then
    Exit;

  TreeFocused := OverlayFolderTreeVisible;
  TmpPanel := Ws.State.LeftPanel;
  Ws.State.LeftPanel := Ws.State.RightPanel;
  Ws.State.RightPanel := TmpPanel;
  // ActiveSide stays on the same physical panel (FAR Ctrl+U); a focused
  // folder tree keeps the focus on its new side.
  if TreeFocused then
    Ws.State.ActiveSide := OppositeSide(Ws.State.ActiveSide);

  TmpPending := FWatchPending[psLeft];
  FWatchPending[psLeft] := FWatchPending[psRight];
  FWatchPending[psRight] := TmpPending;
  if FPendingSelectSide = psLeft then
    FPendingSelectSide := psRight
  else if FPendingSelectSide = psRight then
    FPendingSelectSide := psLeft;

  InvalidatePlainTotals;
  SaveActiveWorkspace(Ws);
  // The tree moves with its panel once the swap is saved.
  if Assigned(FFolderTreeCtrl) then
    FFolderTreeCtrl.SwapSide;
  LoadSide(psLeft);
  LoadSide(psRight);
  NotifyShellCwdSync;
  NotifyChanged;
end;

procedure TDualPanelWindow.EqualizeSourceOfSide(ASide: TPanelSide;
  out AUri, ASelectName: string);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Rows: TPanelRows;
  Idx: Integer;
  Path: string;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  AUri := ActiveTab(Panel).CurrentURI;
  ASelectName := '';
  // A find panel is a flat list: the other panel gets the folder of the item
  // under the cursor, with the cursor on that item.
  if not IsFindUri(AUri) then
    Exit;
  Rows := RowsForSide(ASide);
  Idx := ActiveTab(Panel).CursorIndex;
  if (Idx < 0) or (Idx > High(Rows)) or Rows[Idx].IsParent then
    Exit;
  Path := ExcludeTrailingPathDelimiter(FileUriToPath(Rows[Idx].URI));
  if (Path <> '') and (ExtractFilePath(Path) <> '') then
  begin
    AUri := PathToFileUri(ExcludeTrailingPathDelimiter(ExtractFilePath(Path)));
    ASelectName := ExtractFileName(Path);
  end;
end;

procedure TDualPanelWindow.EqualizeOtherPanelToActive;
var
  Ws: TDualPanelWorkspaceTab;
  Active, Other: TPanelSide;
  URI, SelectName: string;
  OtherPanel: TPanelState;
begin
  Ws := ActiveWorkspace;
  if not CanStartPanelLayoutChange(Ws) then
    Exit;

  Active := Ws.State.ActiveSide;
  Other := OppositeSide(Active);
  if not IsPanelVisible(Other) then
    Exit;
  EqualizeSourceOfSide(Active, URI, SelectName);
  if URI = '' then
    Exit;
  if Other = psLeft then
    OtherPanel := Ws.State.LeftPanel
  else
    OtherPanel := Ws.State.RightPanel;
  if SameVfsUri(URI, ActiveTab(OtherPanel).CurrentURI) and (SelectName = '') then
    Exit;

  if SelectName <> '' then
  begin
    ArmPendingSelect(Other, SelectName, '', False);
  end;
  NavigateSideTo(Other, URI, True);
  // NavigateSideTo focuses the destination side - keep focus on the active panel.
  Ws := ActiveWorkspace;
  Ws.State.ActiveSide := Active;
  SaveActiveWorkspace(Ws);
  NotifyShellCwdSync;
  NotifyChanged;
end;

procedure TDualPanelWindow.CursorToSameNameInOtherPanel;
var
  Ws: TDualPanelWorkspaceTab;
  Active, Other: TPanelSide;
  Panel: TPanelState;
  Tab: TTab;
  ActiveRow, OtherRow: TPanelRow;
  OtherModel: IPanelModel;
  Name: string;
  I, J, OtherCount, ViewH: Integer;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Active := Ws.State.ActiveSide;
  Other := OppositeSide(Active);
  if not IsPanelVisible(Other) then
    Exit;
  I := ActiveTab(ActivePanel(Ws)).CursorIndex;
  if not TryRowAtSide(Active, I, ActiveRow) or ActiveRow.IsParent then
    Exit;
  Name := PanelRowMaskName(ActiveRow);
  if Name = '' then
    Exit;
  OtherModel := ModelForSide(Other);
  if not Assigned(OtherModel) then
    Exit;
  OtherCount := OtherModel.ItemCount;
  I := -1;
  for J := 0 to OtherCount - 1 do
  begin
    OtherRow := OtherModel.GetRow(J);
    if not OtherRow.IsParent and SameText(PanelRowMaskName(OtherRow), Name) then
    begin
      I := J;
      Break;
    end;
  end;
  if I < 0 then
  begin
    FToast.Show(T('ui.toast.sameNameNotFound', 'No "%s" in the other panel'),
      Name, tkWarning);
    Exit;
  end;

  if Other = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  Tab.CursorIndex := I;
  ViewH := ListViewHeight;
  if ViewH > 0 then
    EnsureCursorVisible(Tab, OtherCount, ViewH, ListColCountForSide(Other));
  SetActiveTab(Panel, Tab);
  if Other = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

procedure TDualPanelWindow.EqualizeActivePanelFromOther;
var
  Ws: TDualPanelWorkspaceTab;
  Active, Other: TPanelSide;
  URI, SelectName: string;
begin
  Ws := ActiveWorkspace;
  if not CanStartPanelLayoutChange(Ws) then
    Exit;

  Active := Ws.State.ActiveSide;
  Other := OppositeSide(Active);
  EqualizeSourceOfSide(Other, URI, SelectName);
  if URI = '' then
    Exit;
  if SameVfsUri(URI, ActiveTab(ActivePanel(Ws)).CurrentURI) and (SelectName = '') then
    Exit;

  if SelectName <> '' then
  begin
    ArmPendingSelect(Active, SelectName, '', False);
  end;
  NavigateSideTo(Active, URI, True);
  NotifyChanged;
end;

function TDualPanelWindow.IsPanelVisible(ASide: TPanelSide): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Result := Ws.State.LeftVisible
  else
    Result := Ws.State.RightVisible;
end;

procedure TDualPanelWindow.TogglePanelVisible(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  WillHide: Boolean;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    WillHide := Ws.State.LeftVisible
  else
    WillHide := Ws.State.RightVisible;

  // FAR: at least one panel stays visible.
  if WillHide then
  begin
    if ASide = psLeft then
    begin
      if not Ws.State.RightVisible then
        Exit;
      Ws.State.LeftVisible := False;
      if Ws.State.ActiveSide = psLeft then
        Ws.State.ActiveSide := psRight;
    end
    else
    begin
      if not Ws.State.LeftVisible then
        Exit;
      Ws.State.RightVisible := False;
      if Ws.State.ActiveSide = psRight then
        Ws.State.ActiveSide := psLeft;
    end;
  end
  else if ASide = psLeft then
    Ws.State.LeftVisible := True
  else
    Ws.State.RightVisible := True;

  SaveActiveWorkspace(Ws);
  SyncDirWatches;
  NotifyChanged;
end;

function TDualPanelWindow.PanelViewKind(ASide: TPanelSide): TPanelViewKind;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Result := Ws.State.LeftPanel.ViewKind
  else
    Result := Ws.State.RightPanel.ViewKind;
end;

procedure TDualPanelWindow.SetPanelViewKind(ASide: TPanelSide; AKind: TPanelViewKind);
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Ws.State.LeftPanel.ViewKind := AKind
  else
    Ws.State.RightPanel.ViewKind := AKind;
  SaveActiveWorkspace(Ws);
end;

procedure TDualPanelWindow.ToggleAdjacentInfoPanel;
var
  Ws: TDualPanelWorkspaceTab;
  Other: TPanelSide;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Other := OppositeSide(Ws.State.ActiveSide);
  if not IsPanelVisible(Other) then
  begin
    if Other = psLeft then
      Ws.State.LeftVisible := True
    else
      Ws.State.RightVisible := True;
    SaveActiveWorkspace(Ws);
    SyncDirWatches;
  end;
  if PanelViewKind(Other) = pvkInfo then
    SetPanelViewKind(Other, pvkFiles)
  else
  begin
    // One info panel at a time.
    if PanelViewKind(Ws.State.ActiveSide) = pvkInfo then
      SetPanelViewKind(Ws.State.ActiveSide, pvkFiles);
    SetPanelViewKind(Other, pvkInfo);
  end;
  NotifyChanged;
end;

procedure TDualPanelWindow.SyncWindowTitle;
begin
  Title := ActiveWorkspace.Title;
end;

procedure TDualPanelWindow.SelectWorkspace(AIndex: Integer);
var
  Ws: TDualPanelWorkspaceTab;
begin
  if (AIndex < 0) or (AIndex > High(FState.WorkspaceTabs)) then
    Exit;
  if AIndex = FState.ActiveWorkspaceIndex then
    Exit;
  RememberCursorNames;
  FState.ActiveWorkspaceIndex := AIndex;
  SyncWindowTitle;
  Ws := ActiveWorkspace;
  if Ws.Kind = wkPanels then
    ReloadActiveRows
  else
    SyncDirWatches;
  Invalidate;
end;

procedure TDualPanelWindow.RemoveWorkspaceTabAt(AIndex: Integer);
var
  ReturnIdx: Integer;
  Id, OriginId: Cardinal;
  WasDocument, WasTerminal: Boolean;
begin
  if (AIndex < 0) or (AIndex > High(FState.WorkspaceTabs)) then
    Exit;
  Id := FState.WorkspaceTabs[AIndex].Id;
  OriginId := FState.WorkspaceTabs[AIndex].OriginWorkspaceId;
  WasDocument := FState.WorkspaceTabs[AIndex].Kind = wkDocument;
  WasTerminal := FState.WorkspaceTabs[AIndex].Kind = wkTerminal;
  if WasDocument then
    FWork.DetachDocument(Id);
  if WasTerminal then
    FWork.DetachTerminal(Id);
  TDualPanelTabManager.RemoveWorkspaceAt(FState.WorkspaceTabs, AIndex);
  ReturnIdx := -1;
  if (WasDocument or WasTerminal) and (OriginId <> 0) then
    ReturnIdx := TDualPanelTabManager.FindWorkspaceIndexById(
      FState.WorkspaceTabs, OriginId);
  FState.ActiveWorkspaceIndex := TDualPanelTabManager.ActiveIndexAfterRemove(
    FState.ActiveWorkspaceIndex, AIndex, Length(FState.WorkspaceTabs), ReturnIdx);
  SyncWindowTitle;
  if ActiveWorkspace.Kind = wkPanels then
    ReloadActiveRows
  else
    SyncDirWatches;
  Invalidate;
end;

procedure TDualPanelWindow.CloseHostDocument(AIndex: Integer);
begin
  FWork.CloseDocument(AIndex);
end;

procedure TDualPanelWindow.CloseHostTerminal(AIndex: Integer);
begin
  FWork.CloseTerminal(AIndex);
end;

procedure TDualPanelWindow.CloseWorkspace(AIndex: Integer);
begin
  TDualPanelTabManager.DispatchCloseWorkspace(FEmbeddedHost,
    TDualPanelTabManager.ClassifyCloseWorkspace(AIndex, FState.WorkspaceTabs),
    AIndex);
end;

function TDualPanelWindow.DocumentForWorkspace(AIndex: Integer): TEditorWindow;
begin
  if Assigned(FWork) then
    Result := FWork.DocumentAt(AIndex)
  else
    Result := nil;
end;

function TDualPanelWindow.EmbeddedAlive: Boolean;
begin
  Result := FAlive;
end;

function TDualPanelWindow.ActiveDocument: TEditorWindow;
begin
  Result := DocumentForWorkspace(FState.ActiveWorkspaceIndex);
end;

procedure TDualPanelWindow.ClearAllDocuments;
begin
  if Assigned(FWork) then
    FWork.ClearDocuments;
end;

procedure TDualPanelWindow.OpenDocument(const AURI: string; AViewOnly: Boolean);
var
  Redirect: string;
begin
  if AURI = '' then
    Exit;
  case DocumentProviders.TryOpen(AURI, AViewOnly, Redirect) of
    dokHandled:
      begin
        FileHistoryPush(AURI, not AViewOnly);
        Exit;
      end;
    // The redirect target is not offered to the providers again.
    dokRedirect:
      begin
        FileHistoryPush(AURI, not AViewOnly);
        OpenBuiltInDocument(Redirect, AViewOnly);
        Exit;
      end;
  end;
  OpenBuiltInDocument(AURI, AViewOnly);
end;

procedure TDualPanelWindow.OpenBuiltInDocument(const AURI: string; AViewOnly: Boolean);
begin
  FWork.OpenBuiltIn(AURI, AViewOnly, Theme);
end;

function TDualPanelWindow.VisibleSurfaces: TArray<Integer>;
var
  H: Integer;
  B: TRectI;
begin
  Result := [];
  for H in SurfaceHandles do
    if SurfaceViewport(H, B) then
      Result := Result + [H];
end;

function TDualPanelWindow.SurfaceViewport(AHandle: Integer; out ABounds: TRectI): Boolean;
var
  Doc: TEditorWindow;
  Side: TPanelSide;
  PanelBounds: TRectI;
begin
  Result := False;
  ABounds := TRectI.Make(0, 0, -1, -1);
  if not SurfaceHostShowsViewport(FAlive, FConsoleMode, HelpVisible,
    HasOpenDialog, TopMenuOpen) then
    Exit;
  if SurfaceMode(AHandle) = cSurfaceModePanel then
  begin
    if (AHandle <> FSurfacePanelHandle) or not QuickViewVisible then
      Exit;
    Side := OppositeSide(ActiveWorkspace.State.ActiveSide);
    if PanelViewKind(Side) <> pvkQuickView then
      Exit;
    if Side = psLeft then
      PanelBounds := FLeftBounds
    else
      PanelBounds := FRightBounds;
    ABounds := QuickViewInteriorAbsBounds(PanelBounds, Area);
    Exit(ABounds.Right >= ABounds.Left);
  end;
  if ActiveWorkspace.Kind <> wkDocument then
    Exit;
  Doc := ActiveDocument;
  Result := Assigned(Doc) and (Doc.SurfaceHandle = AHandle) and Doc.SurfaceBounds(ABounds);
end;

procedure TDualPanelWindow.SyncSurfacePanel;
var
  H: Integer;
begin
  if FSurfacePanelHandle = 0 then
    Exit;
  if (PanelViewKind(psLeft) = pvkQuickView) or (PanelViewKind(psRight) = pvkQuickView) then
    Exit;
  // Quick View was switched off: the plugin hears it like a closed tab.
  H := FSurfacePanelHandle;
  FSurfacePanelHandle := 0;
  FQuickSurfaceOwned := False;
  FQuickDirAuto := False;
  FQuickDirTried := '';
  SurfaceTabClosed(H);
end;

function TDualPanelWindow.OpenSurfaceTab(AHandle: Integer): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Other: TPanelSide;
begin
  Result := False;
  if not FAlive then
    Exit;
  if SurfaceMode(AHandle) = cSurfaceModePanel then
  begin
    // Shown where Quick View shows a file: the panel opposite the active one.
    Ws := ActiveWorkspace;
    if (Ws.Kind <> wkPanels) or (FSurfacePanelHandle <> 0) then
      Exit;
    Other := OppositeSide(Ws.State.ActiveSide);
    if PanelViewKind(Other) <> pvkQuickView then
      ToggleQuickView;
    if PanelViewKind(Other) <> pvkQuickView then
      Exit;
    FSurfacePanelHandle := AHandle;
    SurfaceAttach(AHandle,
      procedure
      begin
        // The panels rebuild, or the new frame waits for the next key press.
        Invalidate;
        if Assigned(FOnContentChanged) then
          FOnContentChanged(Self);
      end,
      procedure
      begin
        if FSurfacePanelHandle = AHandle then
        begin
          FSurfacePanelHandle := 0;
          SurfaceTabClosed(AHandle);
          if FQuickDirAuto then
          begin
            // A folder map that closes itself (it sent the panel to a tile):
            // Quick View stays and follows the cursor, which may ask for a new map.
            FQuickSurfaceOwned := False;
            FQuickDirAuto := False;
            FQuickDirTried := '';
            FQuickViewFocused := False;
            ClearOverlayPreview;
            NotifyChanged;
          end
          else
            CloseQuickView;
        end;
      end);
    SurfaceOnPointer(AHandle,
      procedure
      begin
        SurfacePointerUsed(AHandle);
      end);
    NotifyChanged;
    Exit(True);
  end;
  Result := FWork.OpenSurface(AHandle, Theme);
end;

function TDualPanelWindow.PluginDocInfoJson: string;
var
  Doc: TEditorWindow;
begin
  Doc := ActiveDocument;
  if (ActiveWorkspace.Kind = wkDocument) and Assigned(Doc) then
    Result := Doc.PluginDocInfoJson
  else
    Result := '';
end;

function TDualPanelWindow.PluginDocGetText(AWhat: Integer; out AText: string): Boolean;
var
  Doc: TEditorWindow;
begin
  AText := '';
  Doc := ActiveDocument;
  Result := (ActiveWorkspace.Kind = wkDocument) and Assigned(Doc) and
    Doc.PluginDocGetText(AWhat, AText);
end;

function TDualPanelWindow.PluginDocReplace(AWhat: Integer; const AText: string): Boolean;
var
  Doc: TEditorWindow;
begin
  Doc := ActiveDocument;
  Result := (ActiveWorkspace.Kind = wkDocument) and Assigned(Doc) and
    Doc.PluginDocReplace(AWhat, AText);
end;

function TDualPanelWindow.PluginDocSetCursor(ARow, ACol: Integer): Boolean;
var
  Doc: TEditorWindow;
begin
  Doc := ActiveDocument;
  Result := (ActiveWorkspace.Kind = wkDocument) and Assigned(Doc) and
    Doc.PluginDocSetCursor(ARow, ACol);
end;

function TDualPanelWindow.PluginPanelInfoJson: string;
var
  Ws: TDualPanelWorkspaceTab;
  Left, Right: TPluginPanelSideInfo;
  Tab: TTab;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit('');
  Tab := ActiveTab(Ws.State.LeftPanel);
  Left.Uri := Tab.CurrentURI;
  Left.Rows := RowsForSide(psLeft);
  Left.CursorIndex := Tab.CursorIndex;
  Left.Selected := Tab.SelectedURIs;
  Tab := ActiveTab(Ws.State.RightPanel);
  Right.Uri := Tab.CurrentURI;
  Right.Rows := RowsForSide(psRight);
  Right.CursorIndex := Tab.CursorIndex;
  Right.Selected := Tab.SelectedURIs;
  Result := BuildPluginPanelInfoJson(Ws.State.ActiveSide = psLeft, Left, Right, FDescriptionFiles);
end;

function TDualPanelWindow.PluginSendKey(const AChord: string): Boolean;
var
  Key: Word;
  KeyChar: Char;
  Shift: TShiftState;
  Was: Boolean;
begin
  Result := False;
  if not FAlive or not TryParseInputChord(AChord, Key, KeyChar, Shift) then
    Exit;
  Was := FInjectingKeys;
  FInjectingKeys := True;
  try
    HandleInput(Key, Shift, KeyChar);
    // A dialog button pressed by this key runs its command now, not when the
    // press timer fires, so the macro's next call sees its effect.
    FlushDialogButtonPress;
  finally
    FInjectingKeys := Was;
  end;
  Result := True;
end;

function TDualPanelWindow.PluginSendText(const AText: string): Boolean;
var
  I: Integer;
  Key: Word;
  KeyChar: Char;
  Was: Boolean;
begin
  Result := False;
  if not FAlive then
    Exit;
  Was := FInjectingKeys;
  FInjectingKeys := True;
  try
    for I := 1 to Length(AText) do
    begin
      KeyChar := AText[I];
      Key := 0;
      if KeyChar = #13 then
      begin
        Key := vkReturn;
        KeyChar := #0;
      end
      else if KeyChar = #10 then
        Continue
      else if KeyChar = #9 then
      begin
        Key := vkTab;
        KeyChar := #0;
      end;
      HandleInput(Key, [], KeyChar);
    end;
    FlushDialogButtonPress;
  finally
    FInjectingKeys := Was;
  end;
  Result := True;
end;

function TDualPanelWindow.PluginRunAction(const AName: string): Boolean;
var
  Chord: string;
begin
  Chord := ActionChordText(AName);
  Result := (Chord <> '') and PluginSendKey(Chord);
end;

function TDualPanelWindow.PluginAppStateJson: string;
var
  Ws: TDualPanelWorkspaceTab;
  Root: TJSONObject;
  Part: TJSONValue;
  Info: string;
  Doc: TEditorWindow;
begin
  Ws := ActiveWorkspace;
  Root := TJSONObject.Create;
  try
    case Ws.Kind of
      wkDocument:
        begin
          Info := PluginDocInfoJson;
          Part := nil;
          if Info <> '' then
            Part := TJSONObject.ParseJSONValue(Info);
          if (Part is TJSONObject) and (TJSONObject(Part).GetValue('viewOnly') is TJSONBool) and
            TJSONBool(TJSONObject(Part).GetValue('viewOnly')).AsBoolean then
            Root.AddPair('area', 'viewer')
          else
            Root.AddPair('area', 'editor');
          if Part is TJSONObject then
            Root.AddPair('doc', TJSONObject(Part))
          else
            Part.Free;
          // A macro waits until the document is read or saved before it goes on.
          Doc := ActiveDocument;
          if (Doc <> nil) and Doc.PluginDocBusy then
            Root.AddPair('busy', TJSONBool.Create(True));
        end;
      wkTerminal:
        Root.AddPair('area', 'terminal');
    else
      begin
        Root.AddPair('area', 'panels');
        // A folder that is still being listed: a macro waits for its rows.
        if (Assigned(FLeftModel) and FLeftModel.IsLoading) or
           (Assigned(FRightModel) and FRightModel.IsLoading) then
          Root.AddPair('busy', TJSONBool.Create(True));
        Info := PluginPanelInfoJson;
        if Info <> '' then
        begin
          Part := TJSONObject.ParseJSONValue(Info);
          if Part is TJSONObject then
            Root.AddPair('panels', TJSONObject(Part))
          else
            Part.Free;
        end;
      end;
    end;
    // Running and waiting file jobs and plugin jobs, for a macro's wait_jobs.
    if Assigned(FJobs) then
      Root.AddPair('jobs', TJSONNumber.Create(Length(FJobs.States)));
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function TDualPanelWindow.PluginDocSetSelection(ARow1, ACol1, ARow2, ACol2: Integer): Boolean;
var
  Doc: TEditorWindow;
begin
  Doc := ActiveDocument;
  Result := (ActiveWorkspace.Kind = wkDocument) and Assigned(Doc) and
    Doc.PluginDocSetSelection(ARow1, ACol1, ARow2, ACol2);
end;

function TDualPanelWindow.PluginDocLine(AIndex: Integer; out AText: string): Boolean;
var
  Doc: TEditorWindow;
begin
  AText := '';
  Doc := ActiveDocument;
  Result := (ActiveWorkspace.Kind = wkDocument) and Assigned(Doc) and
    Doc.PluginDocLine(AIndex, AText);
end;

function TDualPanelWindow.PluginPanelListJson(ASide: Integer): string;
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Panel: TPanelState;
  Tab: TTab;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit('');
  Side := PluginPanelSide(ASide, Ws.State.ActiveSide);
  if Side = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  Result := BuildPluginPanelListJson(Tab.CurrentURI, RowsForSide(Side),
    Tab.CursorIndex);
end;

function TDualPanelWindow.PluginPanelSetCursor(ASide: Integer; const AURI: string): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  I, Found: Integer;
  Parent: string;
begin
  Result := False;
  Ws := ActiveWorkspace;
  if (Ws.Kind <> wkPanels) or (Assigned(FDialog) and FDialog.Visible) then
    Exit;
  Side := PluginPanelSide(ASide, Ws.State.ActiveSide);
  Rows := RowsForSide(Side);
  Found := -1;
  for I := 0 to High(Rows) do
    if not Rows[I].IsParent and SameVfsUri(Rows[I].URI, AURI) then
    begin
      Found := I;
      Break;
    end;
  if Found < 0 then
  begin
    // A row of another folder: go there, the cursor follows when it is listed.
    Parent := ParentVfsUri(AURI);
    if Parent = '' then
      Exit;
    ArmPendingSelect(Side, VfsUriTitle(AURI), '', False);
    NavigateSideTo(Side, Parent, True);
    Exit(True);
  end;
  if Side = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  Tab.CursorIndex := Found;
  SetActiveTab(Panel, Tab);
  if Side = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  ClampCursorSide(Side);
  NotifyChanged;
  Result := True;
end;

function TDualPanelWindow.PluginPanelSelect(ASide, AMode: Integer; const AArg: string): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
begin
  Ws := ActiveWorkspace;
  Result := (Ws.Kind = wkPanels) and not (Assigned(FDialog) and FDialog.Visible);
  if not Result then
    Exit;
  Side := PluginPanelSide(ASide, Ws.State.ActiveSide);
  if Side = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  Rows := RowsForSide(Side);
  case AMode of
    0: TabSelectByMask(Tab, Rows, AArg, False);
    1: TabUnselectByMask(Tab, Rows, AArg, False);
    2: TabClearSelection(Tab);
    3: TabSetSelected(Tab, AArg, True);
    4: TabSetSelected(Tab, AArg, False);
  else
    Exit(False);
  end;
  SetActiveTab(Panel, Tab);
  if Side = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

procedure TDualPanelWindow.PublishPanelEvents;
var
  Ws: TDualPanelWorkspaceTab;
  Side: TPanelSide;
  Panel: TPanelState;
  Tab: TTab;
  M: IPanelModel;
  Obj: TJSONObject;
  Cur: string;
  DirChanged: Boolean;
begin
  if not PluginHasSubscribers then
    Exit;
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  for Side := psLeft to psRight do
  begin
    if Side = psLeft then
      Panel := Ws.State.LeftPanel
    else
      Panel := Ws.State.RightPanel;
    Tab := ActiveTab(Panel);
    M := ModelForSide(Side);
    // A folder that is still being listed has no cursor row to report yet.
    if not Assigned(M) or (M.ItemCount = 0) then
      Continue;
    Cur := '';
    if (Tab.CursorIndex >= 0) and (Tab.CursorIndex < M.ItemCount) and
       not M.GetRow(Tab.CursorIndex).IsParent then
      Cur := M.GetRow(Tab.CursorIndex).URI;
    DirChanged := Tab.CurrentURI <> FPanelEventUri[Side];
    if not DirChanged and (Cur = FPanelEventCursor[Side]) then
      Continue;
    FPanelEventUri[Side] := Tab.CurrentURI;
    FPanelEventCursor[Side] := Cur;
    Obj := TJSONObject.Create;
    try
      if Side = psLeft then
        Obj.AddPair('side', 'left')
      else
        Obj.AddPair('side', 'right');
      Obj.AddPair('uri', Tab.CurrentURI);
      Obj.AddPair('cursor', Cur);
      if DirChanged then
        PluginPublishEvent('panel.dir', Obj.ToJSON)
      else
        PluginPublishEvent('panel.cursor', Obj.ToJSON);
    finally
      Obj.Free;
    end;
  end;
end;

function TDualPanelWindow.PluginPanelGoto(ASide: Integer; const AURI: string): Boolean;
var
  Side, Previous: TPanelSide;
begin
  Result := (ActiveWorkspace.Kind = wkPanels) and not (Assigned(FDialog) and FDialog.Visible);
  if not Result then
    Exit;
  Previous := ActiveWorkspace.State.ActiveSide;
  Side := PluginPanelSide(ASide, Previous);
  NavigateSideTo(Side, AURI, True);
  // Showing a folder in the other panel does not move the focus there.
  if Side <> Previous then
    ActivateSide(Previous);
  NotifyChanged;
end;

function TDualPanelWindow.PluginRenameBatch(const ASources, ADests: TArray<string>): Boolean;
begin
  Result := CanBeginAnotherJob;
  if Result then
    StartRenameBatchJob(ASources, ADests);
end;

function TDualPanelWindow.PluginRenameUndo: Boolean;
begin
  Result := CanBeginAnotherJob;
  if Result then
    HostUndoRenameBatch;
end;

function TDualPanelWindow.PluginEditText(const APluginId, AText: string;
  const AOnDone: TProc<string>): Boolean;
begin
  Result := (ActiveWorkspace.Kind in [wkPanels, wkDocument]) and
    not (Assigned(FDialog) and FDialog.Visible);
  if Result then
    HostEditPluginText(APluginId, AText, AOnDone);
end;

function TDualPanelWindow.PluginOpenDocument(const AURI: string; AEdit: Boolean): Boolean;
begin
  // A plugin surface lives in a document tab, so its keys open files from there too.
  Result := (ActiveWorkspace.Kind in [wkPanels, wkDocument]) and
    not (Assigned(FDialog) and FDialog.Visible);
  if not Result then
    Exit;
  if AEdit then
    RequestOpenEditor(AURI)
  else
    RequestOpenViewer(AURI);
end;

procedure TDualPanelWindow.PluginPanelRefresh;
begin
  // A plugin may have changed a description: read it again on the next repaint.
  if Assigned(FDescriptions) then
    FDescriptions.Forget;
  // A plugin job can write into either panel's folder, so both are read again.
  if ActiveWorkspace.Kind = wkPanels then
  begin
    LoadSide(psLeft);
    LoadSide(psRight);
  end;
end;

function TDualPanelWindow.TerminalForWorkspace(AIndex: Integer): TTerminalWorkspaceWindow;
begin
  if Assigned(FWork) then
    Result := FWork.TerminalAt(AIndex)
  else
    Result := nil;
end;

function TDualPanelWindow.ActiveTerminal: TTerminalWorkspaceWindow;
begin
  Result := TerminalForWorkspace(FState.ActiveWorkspaceIndex);
end;

function TDualPanelWindow.ProgramMouse(AActive: TTerminalWindow; ACol, ARow: Integer;
  AAction: TTermMouseAction; AButton: TMouseButton; AShift: TShiftState): Boolean;
var
  Win: TBaseConsoleWindow;
  LocalCol, LocalRow: Integer;
begin
  Result := False;
  if not Assigned(AActive) then
    Exit;
  if Visible and (HasOpenDialog or TopMenuOpen) then
    Exit;
  if AActive = Self then
  begin
    if not Visible or DiffViewVisible or HelpVisible or SaverActive or
       TabDragBusy(FTabDragArmed, FTabDragActive) or
       (ActiveWorkspace.Kind <> wkTerminal) then
      Exit;
    Win := ActiveTerminal;
    LocalCol := ACol - Area.Left;
    LocalRow := ARow - Area.Top - ContentTopRow;
    if (Win = nil) or
       ((ARow - Area.Top < ContentTopRow) and not (AAction in [tmaRelease, tmaMove])) then
      Exit;
  end
  else if AActive is TBaseConsoleWindow then
  begin
    // A press or wheel over another window belongs to that one.
    if not (AAction in [tmaRelease, tmaMove]) and not AActive.HitTest(ACol, ARow) then
      Exit;
    Win := TBaseConsoleWindow(AActive);
    LocalCol := ACol - AActive.Area.Left;
    LocalRow := ARow - AActive.Area.Top;
  end
  else
    Exit;
  Result := Win.HandleProgramMouse(AAction, AButton, AShift, LocalCol, LocalRow);
end;

procedure TDualPanelWindow.ClearAllTerminals;
begin
  if Assigned(FWork) then
    FWork.ClearTerminals;
end;

procedure TDualPanelWindow.OpenTerminal(const AProfileId, ACwd: string;
  const ACommand: string);
begin
  FWork.OpenTerminal(AProfileId, ACwd, ACommand, Theme, FTerminalCloseOnExit);
end;

procedure TDualPanelWindow.RunInPanelTerminal(const AProfileId, ACwd,
  ACommand: string);
begin
  FWork.RunInPanel(AProfileId, ACwd, ACommand, Theme, FTerminalCloseOnExit);
end;

procedure TDualPanelWindow.NextWorkspace;
var
  Next: Integer;
begin
  Next := TDualPanelTabManager.NextWorkspaceIndex(
    FState.ActiveWorkspaceIndex, Length(FState.WorkspaceTabs));
  if Next <> FState.ActiveWorkspaceIndex then
    SelectWorkspace(Next);
end;

procedure TDualPanelWindow.PrevWorkspace;
var
  Prev: Integer;
begin
  Prev := TDualPanelTabManager.PrevWorkspaceIndex(
    FState.ActiveWorkspaceIndex, Length(FState.WorkspaceTabs));
  if Prev <> FState.ActiveWorkspaceIndex then
    SelectWorkspace(Prev);
end;

procedure TDualPanelWindow.NewWorkspace;
var
  Src, Dst: TDualPanelWorkspaceTab;
  N, I: Integer;
begin
  RememberCursorNames;
  Src := ActiveWorkspace;
  if Src.Kind <> wkPanels then
  begin
    I := TDualPanelTabManager.FindFirstPanelsWorkspaceIndex(FState.WorkspaceTabs);
    if I < 0 then
      Exit;
    Src := FState.WorkspaceTabs[I];
  end;
  N := Length(FState.WorkspaceTabs);
  Dst := TDualPanelTabManager.ClonePanelsWorkspaceFrom(Src, FNextTabId, N);
  SetLength(FState.WorkspaceTabs, N + 1);
  FState.WorkspaceTabs[N] := Dst;
  FState.ActiveWorkspaceIndex := N;
  SyncWindowTitle;
  ReloadActiveRows;
  Invalidate;
end;

procedure TDualPanelWindow.CycleTab(AReverse: Boolean);
begin
  // Ctrl+Tab walks the workspaces from every kind of workspace, so the key
  // that leaves a viewer, editor or terminal also leads back to it.
  if AReverse then
    PrevWorkspace
  else
    NextWorkspace;
end;

procedure TDualPanelWindow.NextPanelTab;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Panel := ActivePanel(Ws);
  if Length(Panel.Tabs) = 0 then
    Exit;
  SelectPanelTab(Ws.State.ActiveSide,
    (Panel.ActiveTabIndex + 1) mod Length(Panel.Tabs));
end;

procedure TDualPanelWindow.PrevPanelTab;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  N, Idx: Integer;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Panel := ActivePanel(Ws);
  N := Length(Panel.Tabs);
  if N = 0 then
    Exit;
  Idx := Panel.ActiveTabIndex - 1;
  if Idx < 0 then
    Idx := N - 1;
  SelectPanelTab(Ws.State.ActiveSide, Idx);
end;

function TDualPanelWindow.TabDestinations: TArray<string>;
var
  Ws: TDualPanelWorkspaceTab;
  I: Integer;

  procedure AddPanel(const Panel: TPanelState);
  var
    Tab: TTab;
    Uri: string;
  begin
    for Tab in Panel.Tabs do
    begin
      Uri := Tab.CurrentURI;
      if not CanSuggestDestination(FJobs.Kind, Uri) then
        Continue;
      Result := Result + [JobConfirmDestText(FJobs.Kind, Uri)];
    end;
  end;

begin
  Result := nil;
  if not Assigned(FJobs) or not (FJobs.Kind in [pjkCopy, pjkMove]) then
    Exit;
  Ws := ActiveWorkspace;
  if Ws.State.ActiveSide = psLeft then
    AddPanel(Ws.State.RightPanel)
  else
    AddPanel(Ws.State.LeftPanel);
  for I := 0 to High(FState.WorkspaceTabs) do
  begin
    Ws := FState.WorkspaceTabs[I];
    if (I = FState.ActiveWorkspaceIndex) or (Ws.Kind <> wkPanels) then
      Continue;
    AddPanel(Ws.State.LeftPanel);
    AddPanel(Ws.State.RightPanel);
  end;
end;

procedure TDualPanelWindow.SetTabAppearance(AId: Cardinal; const AName: string; AColor: Integer);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
begin
  Ws := ActiveWorkspace;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  if (Ws.Kind <> wkPanels) or (Tab.Id <> AId) then
    Exit;
  Tab.AliasName := Trim(AName);
  Tab.ColorIndex := EnsureRange(AColor, 0, 6);
  SetActiveTab(Panel, Tab);
  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

procedure TDualPanelWindow.NamedProfile;
var
  D: TDialogDeclaration;
begin
  if not CanStartOperation then Exit;
  D := Default(TDialogDeclaration);
  D.Version := cDialogProtocolV2;
  D.Width := 68;
  D.Height := 12;
  D.Title := T('ui.keymap.action.NamedProfile', 'Settings profile...');
  D.Controls := [
    WithControlBox(MakeLabel(T('ui.profile.next',
      'Next launch: profile name (blank for default)')), 2, 1, 62, 1),
    WithControlBox(MakeInput('profile', ActiveProfileName), 2, 2, 62, 1),
    WithControlBox(MakeLabel(T('ui.profile.source',
      'Copy keys and Markdown colors from profile (optional)')), 2, 4, 62, 1),
    WithControlBox(MakeInput('source', ''), 2, 5, 62, 1),
    WithControlBox(MakeButton(cDlgCmdOk, TDialog('DIALOG_INPUT', 'ok', 'OK'), True),
      19, 8, 12, 1),
    WithControlBox(MakeButton(cDlgCmdCancel, TDialog('DIALOG_INPUT', 'cancel', 'Cancel'),
      False, True), 35, 8, 12, 1)];
  FDialog.Open(D,
    procedure(const Cmd, Values: string)
    var
      Name, Source: string;
    begin
      Name := FDialog.GetInputValue('profile');
      Source := FDialog.GetInputValue('source');
      if DialogCmdIsAccept(Cmd) then
      begin
        try
          SaveNextProfile(Name, Source);
        except
          on E: Exception do
          begin
            FToast.Show(T('ui.profile.failed', 'Cannot save profile') + ': %s', E.Message, tkWarning);
            Exit;
          end;
        end;
        FToast.Show('%s', T('ui.profile.saved', 'Profile selection saved for the next launch.'));
      end;
      FDialog.Close;
      NotifyChanged;
    end);
  NotifyChanged;
end;

procedure TDualPanelWindow.NamePanelTab;
var
  Ws: TDualPanelWorkspaceTab;
  Tab: TTab;
  Options: TInputDialogOptions;
begin
  Ws := ActiveWorkspace;
  Tab := ActiveTab(ActivePanel(Ws));
  Options := Default(TInputDialogOptions);
  Options.FieldId := 'alias';
  FDialog.Open(BuildInputDialog(T('ui.keymap.action.NamePanelTab', 'Rename panel tab...'),
    Tab.AliasName, [T('ui.workspace.namePrompt', 'Name:')], Options),
    procedure(const Cmd, Values: string)
    var
      Name: string;
    begin
      Name := FDialog.GetInputValue('alias');
      FDialog.Close;
      if DialogCmdIsAccept(Cmd) then
        SetTabAppearance(Tab.Id, Name, Tab.ColorIndex);
      NotifyChanged;
    end);
  NotifyChanged;
end;

procedure TDualPanelWindow.ResetPanelTabName;
var
  Ws: TDualPanelWorkspaceTab;
  Tab: TTab;
begin
  Ws := ActiveWorkspace;
  Tab := ActiveTab(ActivePanel(Ws));
  SetTabAppearance(Tab.Id, '', Tab.ColorIndex);
end;

procedure TDualPanelWindow.ColorPanelTab;
var
  Ws: TDualPanelWorkspaceTab;
  Tab: TTab;
begin
  Ws := ActiveWorkspace;
  Tab := ActiveTab(ActivePanel(Ws));
  FDialog.Open(BuildDropDownChoiceDialog(dclStacked,
    T('ui.keymap.action.ColorPanelTab', 'Panel tab color...'), '', 'choice',
    T('ui.tab.colors', 'Theme|Red|Amber|Green|Cyan|Blue|Purple').Split(['|']),
    Tab.ColorIndex, 'OK', 'Cancel', ''),
    procedure(const Cmd, Values: string)
    var
      Index: Integer;
    begin
      Index := FDialog.GetListSelectedIndex('choice');
      FDialog.Close;
      if DialogCmdIsAccept(Cmd) then
        SetTabAppearance(Tab.Id, Tab.AliasName, Index);
      NotifyChanged;
    end);
  NotifyChanged;
end;

procedure TDualPanelWindow.DuplicateTab;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Item: TClosedPanelTab;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Item.Side := Ws.State.ActiveSide;
  RememberCursorName(Item.Side);
  Ws := ActiveWorkspace;
  Panel := ActivePanel(Ws);
  Item.Tab := ActiveTab(Panel);
  Item.Position := Panel.ActiveTabIndex + 1;
  InsertTabCopy(Ws.State, Item, FNextTabId);
  Inc(FNextTabId);
  SaveActiveWorkspace(Ws);
  LoadSide(Item.Side);
  Invalidate;
end;

procedure TDualPanelWindow.RestoreClosedTab(AIndex: Integer);
var
  Ws: TDualPanelWorkspaceTab;
  Item: TClosedPanelTab;
  Life: ILifeFlag;
  Request, WorkspaceId: Cardinal;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if (AIndex < 0) or (AIndex > High(Ws.State.ClosedTabs)) then
  begin
    FToast.Show(T('ui.toast.noClosedTabs', 'No recently closed tabs'));
    Exit;
  end;
  Item := Ws.State.ClosedTabs[AIndex];
  Inc(FRestoreRequest);
  Request := FRestoreRequest;
  WorkspaceId := Ws.Id;
  Life := FLife;
  FVfs.ExistsAsync(Item.Tab.CurrentURI, nil,
    procedure(const Exists, IsDir: Boolean; const Err: TVfsError)
    var
      Current: TDualPanelWorkspaceTab;
      Reason: string;
    begin
      if not Life.Alive or (Request <> FRestoreRequest) then
        Exit;
      Current := ActiveWorkspace;
      if (Current.Id <> WorkspaceId) or (AIndex > High(Current.State.ClosedTabs)) or
         (Current.State.ClosedTabs[AIndex].Tab.Id <> Item.Tab.Id) then
        Exit;
      if not PairFolderAvailable(Exists, IsDir, Err) then
      begin
        Reason := Err.Message;
        if Reason = '' then
          Reason := T('ui.toast.tabMissing', 'Folder unavailable');
        FToast.Show(Reason + ' ' + Item.Tab.CurrentURI);
        NotifyChanged;
        Exit;
      end;
      RememberCursorName(Item.Side);
      Current := ActiveWorkspace;
      Delete(Current.State.ClosedTabs, AIndex, 1);
      InsertTabCopy(Current.State, Item, FNextTabId);
      Inc(FNextTabId);
      SaveActiveWorkspace(Current);
      LoadSide(Item.Side);
      Invalidate;
    end);
end;

procedure TDualPanelWindow.ReopenTab;
begin
  RestoreClosedTab(0);
end;

procedure TDualPanelWindow.ClearClosedTabs;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Inc(FRestoreRequest);
  Ws.State.ClosedTabs := nil;
  SaveActiveWorkspace(Ws);
  FToast.Show(T('ui.toast.noClosedTabs', 'No recently closed tabs'));
  NotifyChanged;
end;

procedure TDualPanelWindow.ClosedTabs;
var
  Ws: TDualPanelWorkspaceTab;
  Items: TArray<string>;
  I: Integer;
begin
  Ws := ActiveWorkspace;
  if Length(Ws.State.ClosedTabs) = 0 then
  begin
    ReopenTab;
    Exit;
  end;
  SetLength(Items, Length(Ws.State.ClosedTabs));
  for I := 0 to High(Items) do
  begin
    if Ws.State.ClosedTabs[I].Side = psLeft then
      Items[I] := '< '
    else
      Items[I] := '> ';
    Items[I] := Items[I] + Ws.State.ClosedTabs[I].Tab.CurrentURI;
  end;
  FDialog.Open(BuildDropDownChoiceDialog(dclStacked,
    T('ui.keymap.action.ClosedTabs', 'Recently closed tabs...'),
    T('ui.keymap.action.ReopenTab', 'Reopen closed tab'), 'choice', Items, 0,
    'OK', 'Cancel', ''),
    procedure(const Cmd, Values: string)
    var
      Index: Integer;
    begin
      Index := FDialog.GetListSelectedIndex('choice');
      FDialog.Close;
      if DialogCmdIsAccept(Cmd) then
        RestoreClosedTab(Index);
      NotifyChanged;
    end);
  NotifyChanged;
end;

procedure TDualPanelWindow.NewPanelTab;
begin
  NewPanelTabOnSide(ActiveWorkspace.State.ActiveSide);
end;

procedure TDualPanelWindow.NewPanelTabOnSide(ASide: TPanelSide);
begin
  CreatePanelTab(ASide, pnfActivate);
end;

procedure TDualPanelWindow.CreatePanelTab(ASide: TPanelSide; AFocus: TPanelNavigationFocus);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  URI: string;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  URI := ActiveTab(Panel).CurrentURI;
  if URI = '' then
    URI := HomeUri;
  SetLength(Panel.Tabs, Length(Panel.Tabs) + 1);
  Panel.Tabs[High(Panel.Tabs)] :=
    MakeTab(FNextTabId, FileUriTitle(URI), URI);
  Inc(FNextTabId);
  Panel.ActiveTabIndex := High(Panel.Tabs);
  StoreNavigatedPanel(Ws.State, ASide, Panel, AFocus);
  SaveActiveWorkspace(Ws);
  LoadSide(ASide);
  Invalidate;
end;

procedure TDualPanelWindow.OpenPathAsNewTab(const APath: string);
var
  Side: TPanelSide;
begin
  if APath = '' then
    Exit;
  if not (TDirectory.Exists(APath) or TFile.Exists(APath)) then
    Exit;
  Side := ActiveWorkspace.State.ActiveSide;
  NewPanelTabOnSide(Side);
  if TDirectory.Exists(APath) then
    NavigateActiveTo(PathToFileUri(APath))
  else
    GotoFileLocation(APath);
end;

procedure TDualPanelWindow.OpenStartupTargets(const ATargets: TStartupTargets);
var
  Target: TStartupTarget;
begin
  for Target in ATargets do
    case Target.Mode of
      smOpen:
        OpenPathAsNewTab(Target.Path);
      smView:
        if TFile.Exists(Target.Path) then
          OpenDocument(PathToFileUri(Target.Path), True);
      smEdit:
        if TFile.Exists(Target.Path) or
           TDirectory.Exists(ExtractFileDir(Target.Path)) then
          OpenDocument(PathToFileUri(Target.Path), False);
    end;
end;

procedure TDualPanelWindow.SelectPanelTab(ASide: TPanelSide; AIndex: Integer);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  if (AIndex < 0) or (AIndex > High(Panel.Tabs)) then
    Exit;
  Ws.State.ActiveSide := ASide;
  if Panel.ActiveTabIndex <> AIndex then
  begin
    RememberCursorName(ASide);
    // The note is stored in the workspace; take it into the local copy.
    Ws := ActiveWorkspace;
    Ws.State.ActiveSide := ASide;
    if ASide = psLeft then
      Panel := Ws.State.LeftPanel
    else
      Panel := Ws.State.RightPanel;
    Panel.ActiveTabIndex := AIndex;
    if ASide = psLeft then
      Ws.State.LeftPanel := Panel
    else
      Ws.State.RightPanel := Panel;
    SaveActiveWorkspace(Ws);
    LoadSide(ASide);
  end
  else
    SaveActiveWorkspace(Ws);
  Invalidate;
end;

procedure TDualPanelWindow.ToggleTabLock;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Side: TPanelSide;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Side := Ws.State.ActiveSide;
  if Side = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Panel.Tabs[Panel.ActiveTabIndex].Locked := not Panel.Tabs[Panel.ActiveTabIndex].Locked;
  if Side = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  Invalidate;
end;

procedure TDualPanelWindow.ClosePanelTab(ASide: TPanelSide; AIndex: Integer);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  I: Integer;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  if Length(Panel.Tabs) <= 1 then
    Exit;
  if (AIndex < 0) or (AIndex > High(Panel.Tabs)) then
    Exit;
  if Panel.Tabs[AIndex].Locked then
    Exit;
  RememberCursorName(ASide);
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  UnlinkTab(Ws.State, Panel.Tabs[AIndex].Pair.Number);
  RememberClosedTab(Ws.State, ASide, Panel, AIndex);
  for I := AIndex to High(Panel.Tabs) - 1 do
    Panel.Tabs[I] := Panel.Tabs[I + 1];
  SetLength(Panel.Tabs, Length(Panel.Tabs) - 1);
  if Panel.ActiveTabIndex > AIndex then
    Dec(Panel.ActiveTabIndex)
  else if Panel.ActiveTabIndex >= Length(Panel.Tabs) then
    Panel.ActiveTabIndex := High(Panel.Tabs);
  Ws.State.ActiveSide := ASide;
  if ASide = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  LoadSide(ASide);
  Invalidate;
end;

function TDualPanelWindow.HitPanelPlusAtCol(ASide: TPanelSide;
  const ABounds: TRectI; ACol: Integer): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Result := uDualPanelTabs.HitPanelPlusAtCol(Ws.State.LeftPanel, ABounds, ACol)
  else
    Result := uDualPanelTabs.HitPanelPlusAtCol(Ws.State.RightPanel, ABounds, ACol);
end;

function TDualPanelWindow.HitPanelTabAtCol(ASide: TPanelSide;
  const ABounds: TRectI; ACol: Integer; out AIndex: Integer;
  out AIsClose: Boolean): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Result := uDualPanelTabs.HitPanelTabAtCol(Panel, ABounds, ACol, AIndex, AIsClose);
end;

function TDualPanelWindow.SelectPanelTabAtCol(ASide: TPanelSide;
  const ABounds: TRectI; ACol: Integer): Boolean;
var
  Idx: Integer;
  IsClose: Boolean;
  Ws: TDualPanelWorkspaceTab;
  TabCount: Integer;
begin
  if HitPanelPlusAtCol(ASide, ABounds, ACol) then
  begin
    NewPanelTabOnSide(ASide);
    Exit(True);
  end;
  Result := HitPanelTabAtCol(ASide, ABounds, ACol, Idx, IsClose);
  if not Result then
    Exit;
  if IsClose then
    ClosePanelTab(ASide, Idx)
  else
  begin
    SelectPanelTab(ASide, Idx);
    Ws := ActiveWorkspace;
    if ASide = psLeft then
      TabCount := Length(Ws.State.LeftPanel.Tabs)
    else
      TabCount := Length(Ws.State.RightPanel.Tabs);
    if TabCount > 1 then
    begin
      if ASide = psLeft then
        ArmTabDrag(cTabDragPanelLeft, Idx, ACol, ABounds.Top)
      else
        ArmTabDrag(cTabDragPanelRight, Idx, ACol, ABounds.Top);
    end;
  end;
end;

function TDualPanelWindow.HitWorkspaceTabAtCol(ACol: Integer; out AIndex: Integer;
  out AIsClose: Boolean): Boolean;
begin
  Result := uDualPanelTabs.HitWorkspaceTabAtCol(FState.WorkspaceTabs,
    ACol, AIndex, AIsClose, WorkspaceTabMaxTitle(Area.Width));
end;

procedure TDualPanelWindow.ArmTabDrag(AKind, AFrom, ACol, ARow: Integer);
begin
  CancelFileDrag;
  CancelTabDrag;
  if not CanArmTabDrag(AKind, AFrom, Length(FState.WorkspaceTabs)) then
    Exit;
  FTabDragKind := AKind;
  FTabDragFrom := AFrom;
  FTabDragHover := AFrom;
  FTabDragArmed := True;
  FTabDragActive := False;
  FTabDragStartCol := ACol;
  FTabDragStartRow := ARow;
end;

procedure TDualPanelWindow.CancelTabDrag;
begin
  if ResetTabDrag(FTabDragKind, FTabDragFrom, FTabDragHover,
     FTabDragArmed, FTabDragActive) then
    NotifyChanged;
end;

function TDualPanelWindow.UpdateTabDrag(ALocalCol, ALocalRow: Integer): Boolean;
begin
  Result := StepTabDrag(FDragHost, FTabDragArmed, FTabDragActive, FTabDragKind,
    FTabDragHover, FTabDragStartCol, FTabDragStartRow, ALocalCol, ALocalRow,
    FLeftBounds, FRightBounds);
end;

procedure TDualPanelWindow.CommitWorkspaceTabDrag(AFromIdx, AToIdx: Integer);
begin
  if TDualPanelTabManager.ReorderWorkspace(FState.WorkspaceTabs,
    FState.ActiveWorkspaceIndex, AFromIdx, AToIdx) then
  begin
    SyncWindowTitle;
    if ActiveWorkspace.Kind = wkPanels then
      ReloadActiveRows
    else
      SyncDirWatches;
  end;
end;

procedure TDualPanelWindow.CommitPanelTabDrag(AFromIdx, AToIdx: Integer);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Side: TPanelSide;
begin
  if not TabDragPanelSide(FTabDragKind, Side) then
    Exit;
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if Side = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  if not TDualPanelTabManager.ReorderTab(Panel.Tabs, Panel.ActiveTabIndex,
    AFromIdx, AToIdx) then
    Exit;
  if Side = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  LoadSide(Side);
end;

procedure TDualPanelWindow.CommitTabDrag;
begin
  case ClassifyTabDragCommit(FTabDragActive, FTabDragKind) of
    tdcCancel:
      begin
        CancelTabDrag;
        Exit;
      end;
    tdcWorkspace:
      CommitWorkspaceTabDrag(FTabDragFrom, FTabDragHover);
  else
    CommitPanelTabDrag(FTabDragFrom, FTabDragHover);
  end;
  ResetTabDrag(FTabDragKind, FTabDragFrom, FTabDragHover,
    FTabDragArmed, FTabDragActive);
  NotifyChanged;
end;

function TDualPanelWindow.SelectWorkspaceAtCol(ACol: Integer): Boolean;
var
  Idx: Integer;
  IsClose: Boolean;
begin
  Result := HitWorkspaceTabAtCol(ACol, Idx, IsClose);
  if not Result then
    Exit;
  if IsClose then
    CloseWorkspace(Idx)
  else
  begin
    SelectWorkspace(Idx);
    ArmTabDrag(cTabDragWorkspace, Idx, ACol, 1);
  end;
end;

function TDualPanelWindow.BeginRenameWorkspaceAtCol(ACol: Integer): Boolean;
var
  Idx: Integer;
  IsClose: Boolean;
begin
  Result := False;
  if DialogVisible or not HitWorkspaceTabAtCol(ACol, Idx, IsClose) or IsClose then
    Exit;
  Result := True;
  CancelTabDrag;
  SelectWorkspace(Idx);
  FRenameWorkspaceId := FState.WorkspaceTabs[Idx].Id;
  CloseTransientUiBeforeDialog;
  FDialogKind := hdkWorkspaceTabRename;
  FDialog.Open(BuildInputDialog(
    T('ui.workspace.tabRenameTitle', 'Rename tab'),
    T('ui.workspace.namePrompt', 'Name:'),
    FState.WorkspaceTabs[Idx].Title), DialogCommand);
end;

procedure TDualPanelWindow.ApplyWorkspaceTabTitle(const AName: string);
var
  Idx: Integer;
  Name: string;
begin
  Name := Trim(AName);
  if Name = '' then
    Exit;
  Idx := TDualPanelTabManager.FindWorkspaceIndexById(
    FState.WorkspaceTabs, FRenameWorkspaceId);
  if Idx < 0 then
    Exit;
  FState.WorkspaceTabs[Idx].Title := Name;
  FState.WorkspaceTabs[Idx].TitleCustom := True;
  if Idx = FState.ActiveWorkspaceIndex then
    SyncWindowTitle;
end;

procedure TDualPanelWindow.DrawWorkspaceTabBar(AWidth: Integer);
var
  Names: TArray<string>;
  I, X, CloseCol, MaxTitle: Integer;
  ShowClose: Boolean;
  Cap: string;
  TabFg, TabBg, CloseFg, Discard: TAlphaColor;
  DragHover: Boolean;
begin
  if not Assigned(Theme) then
    Exit;
  ShowClose := Length(FState.WorkspaceTabs) > 1;
  MaxTitle := WorkspaceTabMaxTitle(AWidth);
  SetLength(Names, Length(FState.WorkspaceTabs));
  for I := 0 to High(FState.WorkspaceTabs) do
  begin
    Names[I] := WorkspaceTabTitleFit(FState.WorkspaceTabs[I].Title, MaxTitle);
    if ShowClose then
      Names[I] := Names[I] + ' ' + cTabCloseChar;
  end;
  // Dual Panel Tabs directly under the menu (the top row without it).
  Theme.DrawTabBar(Buffer, TRectI.Make(0, TabBarRow, AWidth - 1, TabBarRow), Names,
    FState.ActiveWorkspaceIndex, WidgetState, tbkWorkspace);
  if ShowClose then
    ResolveChrome(pcpCloseMark, True, CloseFg, Discard);
  // Repaint close marks + drag hover highlight.
  X := 0;
  for I := 0 to High(FState.WorkspaceTabs) do
  begin
    Cap := WorkspaceTabCaption(
      WorkspaceTabTitleFit(FState.WorkspaceTabs[I].Title, MaxTitle), ShowClose);
    DragHover := FTabDragActive and (FTabDragKind = cTabDragWorkspace) and
      (I = FTabDragHover) and (I <> FState.ActiveWorkspaceIndex);
    if I = FState.ActiveWorkspaceIndex then
      ResolveChrome(pcpWorkspaceTabActive, True, TabFg, TabBg)
    else if DragHover then
      ResolveChrome(pcpWorkspaceTabActive, True, TabFg, TabBg)
    else
      ResolveChrome(pcpWorkspaceTabIdle, False, TabFg, TabBg);
    if DragHover then
      PutGridText(Buffer, X, TabBarRow, Cap, TabFg, TabBg);
    if ShowClose then
    begin
      CloseCol := TabCaptionCloseCol(X, Cap, True, False);
      PaintTabCloseMark(Buffer, CloseCol, TabBarRow,
        ContrastingGlyphFg(TabBg, CloseFg, TabFg), TabBg);
    end;
    Inc(X, TextDisplayWidth(Cap) + 1);
  end;
  DrawTabBarChrome(AWidth);
end;

function TDualPanelWindow.ButtonsInTabRow: Boolean;
begin
  Result := (not GShowTitleBar) and (not GShowMenuBar);
end;

function TDualPanelWindow.ChromeDrawn: Boolean;
begin
  Result := ClassifyDrawContent(Area.Width, Area.Height, FConsoleMode,
    ActiveWorkspace.Kind) in [dckPanels, dckDocument, dckTerminal];
end;

function TDualPanelWindow.WorkspaceTabMaxTitle(AWidth: Integer): Integer;
var
  Jobs: TArray<TPanelJobState>;
begin
  Jobs := nil;
  if Assigned(FJobs) then
    Jobs := FJobs.States;
  Result := WorkspaceTabsMaxTitle(FState.WorkspaceTabs,
    TabBarTabsRoom(AWidth, ButtonsInTabRow, Jobs));
end;

function TDualPanelWindow.TabBarChrome(AWidth: Integer): TTabBarChrome;
var
  Jobs: TArray<TPanelJobState>;
begin
  Jobs := nil;
  if Assigned(FJobs) then
    Jobs := FJobs.States;
  Result := LayoutTabBarChrome(
    WorkspaceTabsEndCol(FState.WorkspaceTabs, WorkspaceTabMaxTitle(AWidth)),
    AWidth, ButtonsInTabRow, Jobs);
end;

procedure TDualPanelWindow.DrawTabBarChrome(AWidth: Integer);
var
  Chrome: TTabBarChrome;
  Chip: TJobChip;
  Fg, Bg, ChipFg, ChipBg, ActFg, ActBg: TAlphaColor;
  TitleW: Integer;
  X: Integer;
  Plugins: TCompactPluginLayout;
  Run: TStatusSpan;
  RunFg, RunBg: TAlphaColor;
  RunAttr: TCharCellAttributes;
begin
  Chrome := TabBarChrome(AWidth);
  ResolveChrome(pcpWorkspaceTabIdle, False, Fg, Bg);
  ResolveChrome(pcpWorkspaceTabActive, True, ActFg, ActBg);

  if Chrome.PlusLeft >= 0 then
  begin
    // A filled block, like the chips: the active-tab colours, swapped under the mouse.
    if FChromeHover = 4 then
      PutGridText(Buffer, Chrome.PlusLeft, TabBarRow, cPlusCaption, ActBg, ActFg)
    else
      PutGridText(Buffer, Chrome.PlusLeft, TabBarRow, cPlusCaption, ActFg, ActBg);
  end;

  // With the status line hidden the plugins' status segments (git branch, a
  // macro recording) show in compact form, coloured like the status line and
  // right-aligned against the job chips (the free part ends where they begin).
  Plugins := LayoutCompactPluginChips(Chrome, GShowStatusLine);
  X := Plugins.StartCol;
  for Run in Plugins.Runs do
  begin
    RunFg := ActFg;
    RunBg := ActBg;
    RunAttr := [];
    if Run.HasFg then
      RunFg := Run.Fg;
    if Run.HasBg then
      RunBg := Run.Bg;
    if Run.Bold then
      Include(RunAttr, ccaBold);
    PutGridTextClipped(Buffer, X, TabBarRow, Chrome.FreeRight - 1, Run.Text,
      RunFg, RunBg, RunAttr);
    Inc(X, TextDisplayWidth(Run.Text));
  end;
  TitleW := Plugins.StartCol - Chrome.FreeLeft - Ord(Length(Plugins.Runs) > 0);
  if (not GShowTitleBar) and (TitleW >= cMinTitleWidth) then
    PutGridText(Buffer, Chrome.FreeLeft, TabBarRow,
      ComposeTitle(FWindowTitleParts, TitleW),
      Fg, Bg);

  if Chrome.Strip.ListWidth = 0 then
    Exit;
  // Chips are filled blocks against the idle bar: the active-tab colours, or
  // black on yellow for a question and white on red for a failure.
  for Chip in Chrome.Strip.Chips do
  begin
    case Chip.Tone of
      jctError:
        begin
          ChipFg := cJobErrorFg;
          ChipBg := cJobErrorBg;
        end;
      jctAsk:
        begin
          ChipFg := cJobAskFg;
          ChipBg := cJobAskBg;
        end;
    else
      ChipFg := ActFg;
      ChipBg := ActBg;
    end;
    PutGridText(Buffer, Chip.Left, TabBarRow, Chip.Caption, ChipFg, ChipBg);
  end;
  PutGridText(Buffer, Chrome.Strip.ListLeft, TabBarRow, Chrome.Strip.ListCaption,
    Fg, Bg);
end;

function TDualPanelWindow.ConsoleBarShown: Boolean;
begin
  Result := (not GShowTitleBar) and (ClassifyDrawContent(Area.Width, Area.Height,
    FConsoleMode, ActiveWorkspace.Kind) = dckConsole);
end;

procedure TDualPanelWindow.DrawWindowButtons(const AGrid: TTerminalGrid;
  AWidth: Integer; AOnMenuBar: Boolean);
var
  Left: Integer;
  Button: TWindowButton;
  Fg, Bg, BtnFg, BtnBg: TAlphaColor;
begin
  Left := WindowButtonsLeft(AWidth);
  if GShowTitleBar or (Left < 0) then
    Exit;
  // Filled blocks against the bar they sit on: the menu bar's colours
  // inverted (also while a hidden menu is open), or the active-tab colours
  // on the tab bar. Under the mouse they swap, and the close button turns red.
  if AOnMenuBar then
    ResolveChrome(pcpPanelTabActive, True, Bg, Fg)
  else
    ResolveChrome(pcpWorkspaceTabActive, True, Fg, Bg);
  FillGridRect(AGrid, Left, 0, AWidth - 1, 0, ' ', Fg, Bg);
  for Button := Low(TWindowButton) to High(TWindowButton) do
  begin
    BtnFg := Fg;
    BtnBg := Bg;
    if FChromeHover = Ord(Button) + 1 then
      if Button = wbClose then
      begin
        BtnFg := cJobErrorFg;
        BtnBg := cJobErrorBg;
      end
      else
      begin
        BtnFg := Bg;
        BtnBg := Fg;
      end;
    PutGridText(AGrid, Left + Ord(Button) * 3, 0,
      WindowButtonCaption(Button, FWindowMaximized), BtnFg, BtnBg);
  end;
end;

procedure TDualPanelWindow.PaintConsoleWindowButtons(const AGrid: TTerminalGrid;
  AWidth: Integer);
begin
  if ConsoleBarShown then
    DrawWindowButtons(AGrid, AWidth, False);
end;

function TDualPanelWindow.HandleConsoleFrameClick(ALocalCol, ALocalRow: Integer): Boolean;
begin
  Result := ConsoleBarShown and ClickChrome(ALocalCol, ALocalRow);
end;

function TDualPanelWindow.FunctionBarClickKey(ALocalCol, ALocalRow: Integer;
  AShift: TShiftState; out AKey: Word; out AKeyChar: Char;
  out AKeyShift: TShiftState): Boolean;
var
  Items, Letters: TArray<string>;
  Hit: TFunctionBarHit;
begin
  AKey := 0;
  AKeyChar := #0;
  AKeyShift := [];
  Result := False;
  if ALocalRow <> KeyBarRow(Area.Height) then
    Exit;
  FunctionBarGetItems(ChromeContext, AShift, Items, Letters, ActiveFolderUri,
    Area.Width);
  Hit := FunctionBarHitTest(ALocalCol, Area.Width, Items, Letters, AShift,
    Assigned(Theme));
  Result := FunctionBarHitToInput(Hit, AShift, AKey, AKeyChar, AKeyShift);
end;

function TDualPanelWindow.ReleaseChromeButton(ALocalCol, ALocalRow: Integer;
  out AButton: TWindowButton; out AActs: Boolean): Boolean;
var
  Pressed: Integer;
begin
  Pressed := FChromePressed;
  FChromePressed := 0;
  AButton := wbMinimize;
  AActs := False;
  Result := Pressed <> 0;
  if not Result then
    Exit;
  AButton := TWindowButton(Pressed - 1);
  AActs := ChromeHoverAt(ALocalCol, ALocalRow) = Pressed;
  // Drawn released until the mouse moves again.
  FChromeHover := 0;
end;

function TDualPanelWindow.ToggleTopMenuFromTitle: Boolean;
begin
  Result := False;
  if GShowTitleBar or not ChromeDrawn or not Assigned(FTopMenu) then
    Exit;
  if Assigned(FDialog) and FDialog.Visible then
    Exit;
  FTopMenu.ToggleMenu;
  NotifyChanged;
  Result := True;
end;

function TDualPanelWindow.RightClickOpensTopMenu(ALocalCol, ALocalRow: Integer): Boolean;
begin
  Result := False;
  if not ChromeDrawn or not Assigned(FTopMenu) or (Assigned(FDialog) and FDialog.Visible) then
    Exit;
  if IsWindowDragZone(ALocalCol, ALocalRow) then
    Exit(ToggleTopMenuFromTitle);
  if (ALocalRow <> TabBarRow) or FTopMenu.Active or
     not InTabBarFreeZone(TabBarChrome(Area.Width), ALocalCol) then
    Exit;
  FTopMenu.ToggleMenu;
  NotifyChanged;
  Result := True;
end;

function TDualPanelWindow.ChromeHoverAt(ALocalCol, ALocalRow: Integer): Integer;
var
  Button: TWindowButton;
begin
  Result := 0;
  if (not GShowTitleBar) and (ALocalRow = 0) and (ChromeDrawn or ConsoleBarShown) and
     HitWindowButton(Area.Width, ALocalCol, Button) then
    Exit(Ord(Button) + 1);
  if ChromeDrawn and (ALocalRow = TabBarRow) and
     HitPlusButton(TabBarChrome(Area.Width), ALocalCol) then
    Result := 4;
end;

function TDualPanelWindow.UpdateChromeHover(ALocalCol, ALocalRow: Integer): Boolean;
var
  Hover: Integer;
begin
  Hover := ChromeHoverAt(ALocalCol, ALocalRow);
  Result := Hover <> FChromeHover;
  FChromeHover := Hover;
  if DialogVisible and FDialog.HoverAt(ALocalCol, ALocalRow) then
    Result := True;
end;

function TDualPanelWindow.IsWindowDragZone(ALocalCol, ALocalRow: Integer): Boolean;
var
  MenuEnd: Integer;
begin
  Result := False;
  if GShowTitleBar then
    Exit;
  // The screensaver cell is a button, not part of the title area.
  if SaverCornerHit(ALocalCol, ALocalRow) then
    Exit;
  if ConsoleBarShown then
    Exit((ALocalRow = 0) and InMenuBarFreeZone(0, Area.Width, ALocalCol));
  if not ChromeDrawn then
    Exit;
  // A hidden menu bar opened with F9 covers the top row, which is the tab
  // bar row then: the menu titles must get the clicks there.
  if (ALocalRow = 0) and (GShowMenuBar or (Assigned(FTopMenu) and FTopMenu.Active)) then
  begin
    MenuEnd := 0;
    if Assigned(FTopMenu) then
      MenuEnd := FTopMenu.LabelsEndCol;
    Exit(InMenuBarFreeZone(MenuEnd, Area.Width, ALocalCol));
  end;
  if ALocalRow = TabBarRow then
    Result := HitTabBarDragZone(TabBarChrome(Area.Width), GShowStatusLine, ALocalCol);
end;

function TDualPanelWindow.ClickJobStrip(ACol: Integer): Boolean;
var
  JobId: Integer;
begin
  Result := True;
  case HitJobStrip(TabBarChrome(Area.Width).Strip, ACol, JobId) of
    jshChip:
      begin
        FJobs.RestoreJobById(JobId);
        NotifyChanged;
      end;
    jshList:
      OpenJobList;
  else
    Result := ClickPluginChip(ACol);
  end;
end;

function TDualPanelWindow.ClickPluginChip(ACol: Integer): Boolean;
var
  Plugins: TCompactPluginLayout;
  Segs: TArray<string>;
  Request: TNoticeRequest;
  I, SegmentIndex: Integer;
  Detail: string;
begin
  Result := False;
  Plugins := LayoutCompactPluginChips(TabBarChrome(Area.Width), GShowStatusLine);
  I := Plugins.RunAt(ACol);
  if I < 0 then
    Exit;
  if Plugins.Runs[I].Command <> '' then
  begin
    CommandRegistry.TryExecute(Plugins.Runs[I].Command);
    NotifyChanged;
    Exit(True);
  end;
  if not Assigned(FToast) then
    Exit;
  Segs := PluginChrome.StatusSegments;
  SegmentIndex := Plugins.SegmentIndexes[I];
  if SegmentIndex > High(Segs) then
    Exit;
  // The segment's full text, blank runs collapsed.
  Detail := Trim(Segs[SegmentIndex]);
  while Pos('  ', Detail) > 0 do
    Detail := StringReplace(Detail, '  ', ' ', [rfReplaceAll]);
  Request := TNoticeRequest.Make('%s', Detail);
  Request.Always := True;
  Request.DurationMs := 6000;
  FToast.ShowRequest(Request);
  NotifyChanged;
  Result := True;
end;

function TDualPanelWindow.ClickChrome(ALocalCol, ALocalRow: Integer): Boolean;
var
  Button: TWindowButton;
begin
  Result := False;
  if (not GShowTitleBar) and (ALocalRow = 0) and (ChromeDrawn or ConsoleBarShown) and
     HitWindowButton(Area.Width, ALocalCol, Button) then
  begin
    // A button counts as pressed only when the mouse is released over it.
    FChromePressed := Ord(Button) + 1;
    Exit(True);
  end;
  if ChromeDrawn and (ALocalRow = TabBarRow) and
     HitPlusButton(TabBarChrome(Area.Width), ALocalCol) then
  begin
    NewWorkspace;
    Result := True;
  end;
end;

procedure TDualPanelWindow.LayoutPanels(AWidth, AHeight: Integer);
begin
  FPanelsWidth := AWidth;
  ComputePanelLayout(AWidth, AHeight, IsPanelVisible(psLeft),
    IsPanelVisible(psRight), FLeftBounds, FRightBounds, FListTop, FListBottom,
    ActiveWorkspace.State.SplitShift);
end;

procedure TDualPanelWindow.SetSplitShift(AShift: Integer);
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  AShift := EnsureRange(AShift, -cMaxSplitShift, cMaxSplitShift);
  if Ws.State.SplitShift = AShift then
    Exit;
  Ws.State.SplitShift := AShift;
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

procedure TDualPanelWindow.EqualPanelWidths;
begin
  SetSplitShift(0);
end;

procedure TDualPanelWindow.MoveSplit(ADelta: Integer);
begin
  // With one panel hidden there is no border to move.
  if (ActiveWorkspace.Kind = wkPanels) and IsPanelVisible(psLeft) and IsPanelVisible(psRight) then
    SetSplitShift(SplitShiftMovedBy(FPanelsWidth, ActiveWorkspace.State.SplitShift, ADelta));
end;

procedure TDualPanelWindow.SplitLeft;
begin
  MoveSplit(-1);
end;

procedure TDualPanelWindow.SplitRight;
begin
  MoveSplit(1);
end;

function TDualPanelWindow.BeginSplitDrag(ALocalCol, ALocalRow: Integer): Boolean;
begin
  Result := (ActiveWorkspace.Kind = wkPanels) and not HelpVisible and not TopMenuOpen and
    not HasOpenDialog and not (Assigned(FJobs) and FJobs.OwnsInput) and
    HitSplitBorder(FLeftBounds, FRightBounds, ALocalCol, ALocalRow);
  FSplitDragActive := Result;
  if Result then
    FSplitGrabOffset := FRightBounds.Left - ALocalCol;
end;

function TDualPanelWindow.UpdateSplitDrag(ALocalCol: Integer): Boolean;
begin
  Result := FSplitDragActive;
  if Result then
    SetSplitShift(SplitShiftForColumn(FPanelsWidth, ALocalCol + FSplitGrabOffset));
end;

function TDualPanelWindow.FinishSplitDrag: Boolean;
begin
  Result := FSplitDragActive;
  FSplitDragActive := False;
end;

procedure TDualPanelWindow.ExecuteTopMenuAction(AAction: TTopMenuAction);
begin
  DispatchTopMenuAction(FKeymapHost, AAction);
end;

function TDualPanelWindow.MenuBarWidth(AWidth: Integer): Integer;
begin
  // The window buttons own the right end of the row.
  Result := AWidth;
  if (not GShowTitleBar) and (WindowButtonsLeft(AWidth) >= 0) then
    Result := WindowButtonsLeft(AWidth);
end;

function TDualPanelWindow.SaverActive: Boolean;
begin
  Result := Assigned(FSaver) and FSaver.Active;
end;

function TDualPanelWindow.SaverCornerCol: Integer;
begin
  if GShowMenuBar and ChromeDrawn then
    Result := MenuBarWidth(Area.Width) - 1
  else
    Result := -1;
end;

function TDualPanelWindow.SaverCornerHit(ALocalCol, ALocalRow: Integer): Boolean;
begin
  // The last cell of a shown menu bar starts the screensaver.
  Result := (ALocalRow = 0) and GShowMenuBar and ChromeDrawn and
    not (Assigned(FTopMenu) and FTopMenu.Active) and
    (ALocalCol = MenuBarWidth(Area.Width) - 1);
end;

procedure TDualPanelWindow.DrawMenuBar(AWidth: Integer);
var
  BarWidth: Integer;
begin
  // A hidden menu bar shows over the top row while the menu is open (F9).
  if not GShowMenuBar and not (Assigned(FTopMenu) and FTopMenu.Active) then
    Exit;
  BarWidth := MenuBarWidth(AWidth);
  if Assigned(FTopMenu) then
    FTopMenu.DrawTopBar(Buffer, BarWidth)
  else
    FillGridRect(Buffer, 0, 0, BarWidth - 1, 0, ' ', cMenuFg, cMenuBg);
end;

procedure TDualPanelWindow.DrawScrollBar(AX, ATop, ABottom, APos, ACount,
  AViewH: Integer; ADialogStyle: Boolean);
begin
  uDualPanelDrawUtils.DrawPanelScrollBar(
    Buffer, AX, ATop, ABottom, APos, ACount, AViewH, Theme, ADialogStyle);
end;

procedure TDualPanelWindow.ApplyColumnMode(ASide: TPanelSide; AMode: TPanelColumnMode);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  if Panel.ColumnMode = AMode then
    Exit;
  Panel.ColumnMode := AMode;
  if ASide = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

procedure TDualPanelWindow.ApplyCustomColumns(ASide: TPanelSide;
  const AConfig: TCustomColumnsConfig);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  if (Panel.ColumnMode = pcmCustom) and SameColumnsConfig(Panel.CustomColumns, AConfig) then
    Exit;
  Panel.ColumnMode := pcmCustom;
  Panel.CustomColumns := AConfig;
  if ASide = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  NotifyChanged;
end;

procedure TDualPanelWindow.SyncSideSort(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  M: IPanelModel;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  M := ModelForSide(ASide);
  if Assigned(M) then
  begin
    M.SetSortByPriority(Panel.SortByPriority);
    M.SetGroupBy(Panel.GroupBy);
    M.SetSort(Panel.SortColumn, Panel.SortDescending, Panel.SortPluginId);
  end;
end;

procedure TDualPanelWindow.SyncSideShowHidden(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  M: IPanelModel;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  M := ModelForSide(ASide);
  if Assigned(M) then
    M.SetShowHidden(Panel.ShowHiddenFiles);
end;

procedure TDualPanelWindow.ToggleShowHidden(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Panel.ShowHiddenFiles := not Panel.ShowHiddenFiles;
  if ASide = psLeft then
    Ws.State.LeftPanel := Panel
  else
    Ws.State.RightPanel := Panel;
  SaveActiveWorkspace(Ws);
  SyncSideShowHidden(ASide);
  NotifyChanged;
end;

procedure TDualPanelWindow.CommitSortAndRestoreCursor(ASide: TPanelSide;
  var AWs: TDualPanelWorkspaceTab; var APanel: TPanelState; var ATab: TTab;
  const ACurURI: string);
var
  Rows: TPanelRows;
  I: Integer;
  M: IPanelModel;
begin
  if ASide = psLeft then
    AWs.State.LeftPanel := APanel
  else
    AWs.State.RightPanel := APanel;
  AWs.State.ActiveSide := ASide;
  SaveActiveWorkspace(AWs);

  M := ModelForSide(ASide);
  if Assigned(M) then
  begin
    M.SetSortByPriority(APanel.SortByPriority);
    M.SetGroupBy(APanel.GroupBy);
    M.SetSort(APanel.SortColumn, APanel.SortDescending, APanel.SortPluginId);
  end;

  Rows := RowsForSide(ASide);
  if ACurURI <> '' then
    for I := 0 to High(Rows) do
      if Rows[I].URI = ACurURI then
      begin
        ATab.CursorIndex := I;
        Break;
      end;
  EnsureCursorVisible(ATab, Length(Rows), Max(ListViewHeight, 1),
    ListColCountForSide(ASide));
  SetActiveTab(APanel, ATab);
  if ASide = psLeft then
    AWs.State.LeftPanel := APanel
  else
    AWs.State.RightPanel := APanel;
  SaveActiveWorkspace(AWs);
  Invalidate;
end;

procedure TDualPanelWindow.ApplyHeaderSort(ASide: TPanelSide; ACol: TPanelSortColumn);
begin
  ApplyHeaderSortPlugin(ASide, ACol, '');
end;

procedure TDualPanelWindow.ApplyHeaderSortPlugin(ASide: TPanelSide;
  ACol: TPanelSortColumn; const APluginId: string);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  CurURI: string;
begin
  Ws := ActiveWorkspace;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  Rows := RowsForSide(ASide);
  CurURI := '';
  if (Tab.CursorIndex >= 0) and (Tab.CursorIndex <= High(Rows)) then
    CurURI := Rows[Tab.CursorIndex].URI;

  CycleHeaderSort(Panel.SortColumn, Panel.SortPluginId, Panel.SortDescending, ACol,
    APluginId);
  CommitSortAndRestoreCursor(ASide, Ws, Panel, Tab, CurURI);
end;

procedure TDualPanelWindow.ResortPluginColumns;
begin
  ResortPanelsByPriority;
end;

procedure TDualPanelWindow.ResortPanelsByPriority;
var
  M: IPanelModel;
begin
  M := ModelForSide(psLeft);
  if Assigned(M) then
    M.Resort;
  M := ModelForSide(psRight);
  if Assigned(M) then
    M.Resort;
end;

procedure TDualPanelWindow.ToggleSortByPriority(ASide: TPanelSide);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  CurURI: string;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  Rows := RowsForSide(ASide);
  CurURI := '';
  if (Tab.CursorIndex >= 0) and (Tab.CursorIndex <= High(Rows)) then
    CurURI := Rows[Tab.CursorIndex].URI;

  Panel.SortByPriority := not Panel.SortByPriority;
  CommitSortAndRestoreCursor(ASide, Ws, Panel, Tab, CurURI);
end;

procedure TDualPanelWindow.CycleGroupBy;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  CurURI: string;
  Side: TPanelSide;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  Side := Ws.State.ActiveSide;
  if Side = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  Rows := RowsForSide(Side);
  CurURI := '';
  if (Tab.CursorIndex >= 0) and (Tab.CursorIndex <= High(Rows)) then
    CurURI := Rows[Tab.CursorIndex].URI;

  case Panel.GroupBy of
    pgbNone: Panel.GroupBy := pgbType;
    pgbType: Panel.GroupBy := pgbDate;
  else
    Panel.GroupBy := pgbNone;
  end;
  CommitSortAndRestoreCursor(Side, Ws, Panel, Tab, CurURI);
  case Panel.GroupBy of
    pgbType: FToast.Show(T('ui.toast.groupByType', 'Grouped by type'));
    pgbDate: FToast.Show(T('ui.toast.groupByDate', 'Grouped by date'));
  else
    FToast.Show(T('ui.toast.groupByNone', 'Not grouped'));
  end;
end;

procedure TDualPanelWindow.ApplySortMode(ASide: TPanelSide; ACol: TPanelSortColumn);
begin
  ApplySortModePlugin(ASide, ACol, '');
end;

procedure TDualPanelWindow.ApplySortModePlugin(ASide: TPanelSide;
  ACol: TPanelSortColumn; const APluginId: string);
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  CurURI: string;
begin
  Ws := ActiveWorkspace;
  if Ws.Kind <> wkPanels then
    Exit;
  if ASide = psLeft then
    Panel := Ws.State.LeftPanel
  else
    Panel := Ws.State.RightPanel;
  Tab := ActiveTab(Panel);
  Rows := RowsForSide(ASide);
  CurURI := '';
  if (Tab.CursorIndex >= 0) and (Tab.CursorIndex <= High(Rows)) then
    CurURI := Rows[Tab.CursorIndex].URI;

  CycleMenuSort(Panel.SortColumn, Panel.SortPluginId, Panel.SortDescending, ACol,
    APluginId);
  CommitSortAndRestoreCursor(ASide, Ws, Panel, Tab, CurURI);
end;



procedure TDualPanelWindow.DrawPanelDriveLetters(const ABounds: TRectI;
  const ATab: TTab; ASide: TPanelSide; AFrame, ABodyBg: TAlphaColor);
var
  CurFg, CurBg: TAlphaColor;
begin
  ResolveChrome(pcpDriveCurrent, True, CurFg, CurBg);
  uDualPanelDrawUtils.DrawPanelDriveLetterBar(
    Buffer, ABounds, ATab, ASide, AFrame, ABodyBg, CurFg, CurBg,
    FDrivePreviewActive, FDrivePreviewSide, FDrivePreviewLetter);
end;

function TDualPanelWindow.HostResolveDriveTarget(ASide: TPanelSide;
  ALetter: Char; const ADefaultUri: string): string;
begin
  Result := DriveTargetUri(ASide, ALetter, ADefaultUri);
  // The remembered folder of the target drive may be gone; the panel then
  // climbs to the nearest existing parent instead of showing an error.
  FListedOkUri[ASide] := Result;
end;

function TDualPanelWindow.DriveTargetUri(ASide: TPanelSide;
  ALetter: Char; const ADefaultUri: string): string;
var
  OtherPanel: TPanelState;
  OtherUri, OtherPath: string;
begin
  Result := ADefaultUri;
  if not FDriveToOtherFolder then
    Exit;
  if ASide = psLeft then
    OtherPanel := ActiveWorkspace.State.RightPanel
  else
    OtherPanel := ActiveWorkspace.State.LeftPanel;
  OtherUri := ActiveTab(OtherPanel).CurrentURI;
  if (Pos('file://', OtherUri) <> 1) or HasArchiveChain(OtherUri) then
    Exit;
  OtherPath := FileUriToPath(OtherUri);
  if (Length(OtherPath) >= 2) and (OtherPath[2] = ':') and
     (UpCase(OtherPath[1]) = UpCase(ALetter)) then
    Result := OtherUri;
end;

procedure TDualPanelWindow.NavigatePanelToDrive(ASide: TPanelSide; ALetter: Char);
var
  Drives: TDriveInfoArray;
  I: Integer;
  Panel: TPanelState;
  SpecialUri: string;
begin
  if FDrivePreviewActive then
  begin
    FDrivePreviewActive := False;
    FDrivePreviewLetter := #0;
  end;
  ALetter := UpCase(ALetter);
  if TryChangeDriveSpecialUri(ALetter, SpecialUri) then
  begin
    NavigateSideTo(ASide, SpecialUri);
    Exit;
  end;
  if (ALetter < 'A') or (ALetter > 'Z') then
    Exit;
  // Only RootPath is needed here -- fast (letters-only) avoids the
  // GetVolumeInformation/GetDiskFreeSpaceEx hang risk on every drive letter.
  Drives := EnumLogicalDrivesFast;
  I := IndexOfDriveLetter(Drives, ALetter);
  if I < 0 then
    Exit;
  if ASide = psLeft then
    Panel := ActiveWorkspace.State.LeftPanel
  else
    Panel := ActiveWorkspace.State.RightPanel;
  NavigateSideTo(ASide, HostResolveDriveTarget(ASide, ALetter,
    ResolvePanelDriveUri(Panel.DriveDirs, ALetter, Drives[I].RootPath)));
end;

procedure TDualPanelWindow.CancelDrivePreview;
begin
  if not FDrivePreviewActive then
    Exit;
  FDrivePreviewActive := False;
  FDrivePreviewLetter := #0;
  NotifyChanged;
end;

procedure TDualPanelWindow.CommitDrivePreview;
var
  Side: TPanelSide;
  Letter: Char;
  CurGlyph: Char;
  Panel: TPanelState;
begin
  if not FDrivePreviewActive then
    Exit;
  Side := FDrivePreviewSide;
  Letter := FDrivePreviewLetter;
  FDrivePreviewActive := False;
  FDrivePreviewLetter := #0;

  if Letter = #0 then
  begin
    NotifyChanged;
    Exit;
  end;

  if Side = psLeft then
    Panel := ActiveWorkspace.State.LeftPanel
  else
    Panel := ActiveWorkspace.State.RightPanel;
  CurGlyph := DriveBarGlyphFromUri(ActiveTab(Panel).CurrentURI);

  if Letter = CurGlyph then
  begin
    NotifyChanged; // clear preview highlight
    Exit;
  end;
  NavigatePanelToDrive(Side, Letter);
end;

procedure TDualPanelWindow.PreviewCyclePanelDrive(ASide: TPanelSide; ADelta: Integer);
var
  Glyphs: TArray<Char>;
  Idx, N: Integer;
  CurGlyph: Char;
  Panel: TPanelState;
begin
  if ADelta = 0 then
    Exit;
  Glyphs := EnumDriveBarGlyphs;
  N := Length(Glyphs);
  if N = 0 then
    Exit;

  if ASide = psLeft then
    Panel := ActiveWorkspace.State.LeftPanel
  else
    Panel := ActiveWorkspace.State.RightPanel;

  CurGlyph := HighlightDriveLetter(FDrivePreviewActive, FDrivePreviewSide, ASide,
    FDrivePreviewLetter, DriveBarGlyphFromUri(ActiveTab(Panel).CurrentURI));
  Idx := CycleDriveIndex(N, IndexOfDriveBarGlyph(Glyphs, CurGlyph), ADelta);

  FDrivePreviewActive := True;
  FDrivePreviewSide := ASide;
  FDrivePreviewLetter := Glyphs[Idx];
  NotifyChanged;
end;

procedure TDualPanelWindow.DrawPanelInfoContent(const ABounds: TRectI;
  ASide: TPanelSide; AFrame, ABodyBg: TAlphaColor);
var
  Ws: TDualPanelWorkspaceTab;
  SrcSide: TPanelSide;
  SrcPanel: TPanelState;
  SrcTab: TTab;
  Preview: TRectI;
  Path, Description: string;
  Bytes: Int64;
  Files, Folders: Integer;
begin
  Ws := ActiveWorkspace;
  SrcSide := OppositeSide(ASide);
  if SrcSide = psLeft then
    SrcPanel := Ws.State.LeftPanel
  else
    SrcPanel := Ws.State.RightPanel;
  SrcTab := ActiveTab(SrcPanel);
  Path := FileUriToPath(SrcTab.CurrentURI);
  Description := FDescriptions.PreviewPath(Path, FFolderMasks);
  if Path = '' then
    Path := SrcTab.CurrentURI;
  EnsurePlainTotals(SrcSide, Bytes, Files, Folders);
  Preview := ABounds;
  Preview.Top := uDualPanelInfoPanel.DrawPanelInfoContent(Buffer, Theme, ABounds,
    AFrame, ABodyBg, Path, Bytes, Files, Folders, ExtractFileName(Description));
  if Description <> '' then
  begin
    if not Assigned(FInfoText) then
    begin
      FInfoText := TQuickTextView.Create(Theme);
      FInfoText.OnChanged := QuickTextChanged;
    end;
    FInfoText.ShowFile(PathToFileUri(Description));
    FInfoText.Paint(Buffer, Preview, Area.Left, Area.Top);
  end
  else if Assigned(FInfoText) then
    FInfoText.Clear;
end;

procedure TDualPanelWindow.DrawSurfacePanel(const ABounds: TRectI; ABodyBg: TAlphaColor);
var
  W, H: Integer;
  Gen: Cardinal;
  Pixels: PByte;
  AbsBounds: TRectI;
  Uri: string;
begin
  SurfaceSeen(FSurfacePanelHandle);
  if SurfaceIsNative(FSurfacePanelHandle) then
    Exit;
  if not SurfaceFrame(FSurfacePanelHandle, W, H, Gen, Pixels) then
  begin
    // The plugin draws its first frame in answer to the size this paint
    // reports; a repaint requested from inside the paint can be dropped, so
    // ask again once the paint is over (a few times at most).
    if FSurfaceWaitTries < 40 then
    begin
      Inc(FSurfaceWaitTries);
      TThread.ForceQueue(nil,
        procedure
        begin
          if FAlive and Assigned(FOnContentChanged) then
            FOnContentChanged(Self);
        end, 25);
    end;
    Exit;
  end;
  FSurfaceWaitTries := 0;
  AbsBounds := QuickViewInteriorAbsBounds(ABounds, Area);
  Uri := 'plugin-surface:' + IntToStr(FSurfacePanelHandle);
  if (OverlayCurrentURI <> Uri) or (Gen <> FSurfacePanelGen) then
  begin
    SetOverlayPixels(Uri, W, H, Pixels, AbsBounds, AbsBounds);
    FSurfacePanelGen := Gen;
  end
  else
    UpdateOverlayBounds(AbsBounds);
end;

{ The file Quick View shows for AUri: the text a document plugin made of it,
  or AUri itself. The plugin is asked once per file, not on every repaint. }
function TDualPanelWindow.QuickViewTarget(const AUri: string): string;
var
  Redirect: string;
begin
  if AUri <> FQuickRedirectFrom then
  begin
    FQuickRedirectFrom := AUri;
    if DocumentProviders.TryQuickRedirect(AUri, Redirect) then
      FQuickRedirectTo := Redirect
    else
      FQuickRedirectTo := AUri;
  end;
  Result := FQuickRedirectTo;
end;

{ Keeps the plugin surface in the Quick View panel in step with the folder under
  the cursor: closes it when the cursor left that folder and asks the plugins
  for a surface when the cursor stands on a folder, or on ".." (then the
  panel's own folder is shown). Not while the keyboard is in the surface (the
  cursor cannot move then). }
procedure TDualPanelWindow.SyncQuickDirectorySurface(AHasRow: Boolean; const ARow: TPanelRow;
  const APanelUri: string);
var
  Target: string;
begin
  Target := QuickDirectoryTarget(AHasRow, ARow, APanelUri);
  if FQuickSurfaceOwned then
  begin
    // The cursor moved by mouse while the keyboard was in the map: it follows the cursor.
    if not FQuickDirAuto or (Target = FQuickDirUri) then
      Exit;
    FQuickSurfaceOwned := False;
    FQuickViewFocused := False;
  end;
  if FQuickDirAuto and ((Target = '') or (Target <> FQuickDirUri)) then
    CloseQuickInteractive;
  if Target = '' then
  begin
    FQuickDirTried := '';
    Exit;
  end;
  if (FSurfacePanelHandle <> 0) or (Target = FQuickDirTried) then
    Exit;
  FQuickDirTried := Target;
  if DocumentProviders.TryQuickDirectory(Target) and (FSurfacePanelHandle <> 0) and
     SurfaceExists(FSurfacePanelHandle) then
  begin
    FQuickDirAuto := True;
    FQuickDirUri := Target;
  end;
end;

{ A click the map used gives it the keyboard, as Tab does. }
procedure TDualPanelWindow.SurfacePointerUsed(AHandle: Integer);
begin
  if (AHandle <> FSurfacePanelHandle) or not FQuickDirAuto or FQuickSurfaceOwned or
     not SurfaceExists(AHandle) then
    Exit;
  FQuickSurfaceOwned := True;
  FQuickViewFocused := True;
  Invalidate;
end;

procedure TDualPanelWindow.DrawQuickViewContent(const ABounds: TRectI;
  ASide: TPanelSide; AFrame, ABodyBg: TAlphaColor);
var
  Ws: TDualPanelWorkspaceTab;
  Tab: TTab;
  Rows: TPanelRows;
  Row: TPanelRow;
  Idx: Integer;
  Panel: TPanelState;
  AbsBounds: TRectI;
  HasRow, Previewable: Boolean;
  ImageUri: string;
begin
  FillGridRect(Buffer, ABounds.Left + 1, ABounds.Top + 1,
    ABounds.Right - 1, ABounds.Bottom - 1, ' ', cFileFg, ABodyBg);

  // A plugin shows its own picture here instead of the file under the cursor.
  FQuickImageUri := '';
  // The keyboard left the interactive view (a mouse click on a panel): the
  // preview follows the cursor again.
  if FQuickSurfaceOwned and not FQuickViewFocused then
    CloseQuickInteractive;

  // The active side always drives what's previewed, regardless of which
  // side is physically drawing this panel - only reached when ASide isn't
  // the active side (IsQuickViewTarget guards that in DrawPanel).
  HasRow := GetActiveRow(Ws, Panel, Tab, Rows, Row, Idx);
  SyncQuickDirectorySurface(HasRow, Row, Tab.CurrentURI);
  // A picture is the file itself or, for a file a plugin renders for Quick
  // View, the picture the plugin redirects to.
  if HasRow then
    ImageUri := ResolveQuickViewImageUri(True, Row, QuickViewTarget(Row.URI))
  else
    ImageUri := '';
  Previewable := IsQuickViewPreviewable(HasRow, ImageUri <> '', Row);

  case ClassifyQuickViewPaint(
    (FSurfacePanelHandle <> 0) and SurfaceExists(FSurfacePanelHandle),
    Previewable,
    TQuickTextView.PreviewKind(HasRow, Row) = qtpText,
    TQuickTextView.PreviewKind(HasRow, Row) = qtpAskF3) of
    qvkSurface:
      begin
        DrawSurfacePanel(ABounds, ABodyBg);
        Exit;
      end;
    qvkText:
      begin
        ClearOverlayPreview;
        if not Assigned(FQuickText) then
        begin
          FQuickText := TQuickTextView.Create(Theme);
          FQuickText.OnChanged := QuickTextChanged;
        end;
        FQuickText.ShowFile(QuickViewTarget(Row.URI));
        FQuickText.Paint(Buffer, ABounds, Area.Left, Area.Top);
        Exit;
      end;
    qvkAskF3:
      begin
        ClearOverlayPreview;
        if Assigned(FQuickText) then
          FQuickText.Clear;
        DrawCenteredPlaceholder(Buffer, ABounds,
          T('ui.quickView.pressF3', '(press F3 to view)'), AFrame, ABodyBg);
        Exit;
      end;
    qvkPlaceholder:
      begin
        ClearOverlayPreview;
        if Assigned(FQuickText) then
          FQuickText.Clear;
        DrawCenteredPlaceholder(Buffer, ABounds,
          FormatQuickViewPlaceholder(HasRow, Row), AFrame, ABodyBg);
        Exit;
      end;
    qvkImage:
      begin
        if Assigned(FQuickText) then
          FQuickText.Clear;
        FQuickImageUri := ImageUri;
        // Interior only (Left+1/Right-1/Top+1/Bottom-1) - same inset as the
        // FillGridRect above - so the image doesn't paint over the frame
        // characters at ABounds.Left/Right/Top/Bottom. Cell bounds here are
        // window-local (like all DrawPanel geometry); the overlay Canvas pass in
        // uMainForm.FormPaint works in absolute grid cells, so offset by this
        // window's own placement before handing off.
        AbsBounds := QuickViewInteriorAbsBounds(ABounds, Area);
        if OverlayCurrentURI <> ImageUri then
          RequestOverlayPreview(ImageUri, AbsBounds)
        else
          UpdateOverlayBounds(AbsBounds);
      end;
  end;
end;

procedure TDualPanelWindow.DrawPanel(const ABounds: TRectI; const APanel: TPanelState;
  ASide: TPanelSide; AActive: Boolean);
var
  Frame, BodyBg: TAlphaColor;
  Snap: TDrawPanelSnapshot;
  IsQV: Boolean;
begin
  // Quick View (NC/NDN/FAR/TC convention): only the
  // currently non-active side may show it. If ASide is somehow also the
  // active side (e.g. a menu action force-focused it - see SwitchSide's
  // comment for the common path), self-heal by drawing it as a normal file
  // panel instead of a broken/self-referential preview.
  IsQV := uDualPanelPanelDraw.IsQuickViewTarget(APanel.ViewKind,
    ASide, ActiveWorkspace.State.ActiveSide);
  if AActive then
    ResolveChrome(pcpFrameActive, True, Frame, BodyBg)
  else
    ResolveChrome(pcpFrameIdle, False, Frame, BodyBg);
  DrawPanelShell(Buffer, Theme, ABounds, APanel, AActive, IsQV,
    Frame, BodyBg, cFileFg,
    PanelTabDragHoverIndex(ASide, FTabDragActive, FTabDragKind,
      cTabDragPanelLeft, cTabDragPanelRight, FTabDragHover),
    ResolveChrome);
  Snap := Default(TDrawPanelSnapshot);
  Snap.Bounds := ABounds;
  Snap.Panel := APanel;
  Snap.Tab := ActiveTab(APanel);
  Snap.Side := ASide;
  Snap.Active := AActive;
  Snap.Frame := Frame;
  Snap.BodyBg := BodyBg;
  Snap.ViewKind := APanel.ViewKind;
  Snap.IsQuickViewTarget := IsQV;
  DispatchDrawPanelBody(FPanelHost, Snap);
end;

procedure TDualPanelWindow.DrawPanelFiles(const ABounds: TRectI;
  const APanel: TPanelState; ASide: TPanelSide; AActive: Boolean;
  AFrame, ABodyBg: TAlphaColor);
var
  Files, Folders, Count, ViewH: Integer;
  Bytes: Int64;
  Tab: TTab;
  M: IPanelModel;
  Snap: TDrawFilesSnapshot;
  SelFg, SelBg: TAlphaColor;
begin
  Tab := ActiveTab(APanel);
  M := ModelForSide(ASide);
  if Assigned(M) then
    Count := M.ItemCount
  else
    Count := 0;

  Snap := Default(TDrawFilesSnapshot);
  Snap.Bounds := ABounds;
  Snap.ListBounds := PanelListBounds(ABounds);
  Snap.Panel := APanel;
  Snap.Tab := Tab;
  Snap.Side := ASide;
  Snap.ActiveSide := ActiveWorkspace.State.ActiveSide;
  Snap.Active := AActive;
  Snap.Frame := AFrame;
  Snap.BodyBg := ABodyBg;
  Snap.DropFg := cCursorFg;
  Snap.DropBg := cMenuHot;
  Snap.Count := Count;
  Snap.FooterFg := AFrame;
  if GNdnFooter then
    Snap.FreeLine := PanelFreeLine(ASide, Tab.CurrentURI, Snap.FreeUsedPermille);
  if Length(Tab.SelectedURIs) > 0 then
  begin
    SelectionTotalsOf(ASide, Tab, Bytes, Files, Folders);
    Snap.Footer := FormatPanelTotalsFooter(True, Bytes, Files, Folders,
      ABounds.Width - 2);
    // "Selected: ..." takes the marked-file foreground so the totals read
    // as belonging to the highlighted rows; the background stays the rule's.
    if Assigned(Theme) then
      Theme.ResolveFileRowColors(False, False, False, '', True, False, AActive,
        SelFg, SelBg)
    else
      SelFg := cSelectedFg;
    Snap.FooterFg := SelFg;
  end
  else
  begin
    EnsurePlainTotals(ASide, Bytes, Files, Folders);
    Snap.Footer := FormatPanelTotalsFooter(False, Bytes, Files, Folders,
      ABounds.Width - 2);
  end;
  if (Tab.CursorIndex >= 0) and (Tab.CursorIndex < Count) then
    Snap.InfoLine := FormatPanelCursorInfoLine(M.GetRow(Tab.CursorIndex),
      PanelInfoStripBounds(ABounds).Width)
  else
    Snap.InfoLine := '';
  Snap.HasTheme := Assigned(Theme);
  Snap.ThemeDouble := Assigned(Theme) and Theme.UsesDoubleLineForActivePanel;
  Snap.DropHighlight := FDropHighlightActive and (FDropHighlightSide = ASide);
  Snap.QuickSearch := FSearch.Active;
  ViewH := Snap.ListBounds.Height;
  Snap.PageSize := BriefPageSize(Max(ViewH, 1),
    ModelColumnCount(APanel.ColumnMode, Snap.ListBounds.Width, M));
  DispatchDrawPanelFiles(Buffer, Theme, FFilesDrawHost, Snap);
end;

procedure TDualPanelWindow.DrawCommandLine(AY, AWidth: Integer);
var
  Ws: TDualPanelWorkspaceTab;
  CmdCopy: TInputLine;
begin
  if not Assigned(FCmdLineMgr) then
    Exit;
  Ws := ActiveWorkspace;
  CmdCopy := FCmdLineMgr.Cmd;
  DrawDualPanelCommandLine(FCmdLineDrawHost, Buffer, AY, AWidth,
    ActiveTab(ActivePanel(Ws)).CurrentURI, CmdCopy,
    FCmdLineMgr.Focused, FCursorVisible);
  FCmdLineMgr.Cmd := CmdCopy;
end;

function TDualPanelWindow.ActiveFolderUri: string;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Result := ActiveTab(ActivePanel(Ws)).CurrentURI;
end;

function TDualPanelWindow.ChromeContext: TFunctionBarContext;
var
  S: TChromeOverlayState;
  Ws: TDualPanelWorkspaceTab;
begin
  S := Default(TChromeOverlayState);
  S.DialogVisible := Assigned(FDialog) and FDialog.Visible;
  S.DialogKind := FDialogKind;
  if S.DialogVisible then
    S.DialogChrome := FDialog.ChromeContext;
  S.DrivePopupVisible := Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible;
  S.FolderTreeVisible := OverlayFolderTreeVisible;
  S.UserMenuVisible := Assigned(FMenus) and FMenus.UserMenuVisible;
  S.SortMenuVisible := Assigned(FMenus) and FMenus.SortMenuVisible;
  S.ColumnModeMenuVisible := Assigned(FMenus) and FMenus.ColumnModeMenuVisible;
  if Assigned(FJobs) then
  begin
    S.JobPhase := FJobs.Phase;
    S.JobPresentation := FJobs.State.Presentation;
    S.JobShowsOverlay := FJobs.ShowsOverlay;
  end
  else
  begin
    S.JobPhase := pjpNone;
    S.JobPresentation := jpForeground;
    S.JobShowsOverlay := False;
  end;
  if Assigned(FSearchUi) then
    S.SearchPhase := FSearchUi.Phase
  else
    S.SearchPhase := spNone;
  S.StubVisible := Assigned(FMenus) and FMenus.StubVisible;
  S.ConsoleMode := FConsoleMode;
  Ws := ActiveWorkspace;
  S.WorkspaceKind := Ws.Kind;
  S.CurrentURI := ActiveTab(ActivePanel(Ws)).CurrentURI;
  Result := ResolveChromeContext(S);
end;

procedure TDualPanelWindow.DrawFunctionKeys(AY, AWidth: Integer);
var
  Items, Letters: TArray<string>;
  Colors: TFunctionBarColors;
  Discard: TAlphaColor;
begin
  FunctionBarGetItems(ChromeContext, KeyModifiers, Items, Letters, ActiveFolderUri,
    AWidth);
  // Themed F-key bar colours - DrawFunctionBar already forwards to
  // Theme.DrawToolBar for the numbered tool-item segment on the right; these
  // cover the mnemonic-hint segment on the left and the base row fill (there
  // is no bare "toolbar colour" getter on IThemeRenderer, only the full
  // DrawToolBar call, so pcpListBody/pcpHotMark/pcpColumnHeader are reused
  // as the closest existing roles).
  ResolveChrome(pcpListBody, True, Colors.Fg, Colors.Bg);
  ResolveChrome(pcpHotMark, True, Colors.HotFg, Discard);
  ResolveChrome(pcpColumnHeader, True, Colors.RuleFg, Discard);
  DrawFunctionBar(Buffer, AY, AWidth, Items, Letters, KeyModifiers, Colors, Theme);
end;

function TDualPanelWindow.BuildTerminalStatusSegments: TArray<string>;
var
  Term: TTerminalWorkspaceWindow;
  Snap: TPanelStatusSnapshot;
begin
  Snap := Default(TPanelStatusSnapshot);
  Snap.Kind := wkTerminal;
  Snap.CmdFocused := CmdFocused;
  Term := ActiveTerminal;
  Snap.TermAssigned := Assigned(Term);
  if Assigned(Term) then
  begin
    Snap.TermRunning := Term.Running;
    Snap.TermTitle := ShellProfileTitle(Term.ProfileId);
  end;
  Result := AssembleStatusSegments(FStatusHost, Snap);
end;

procedure TDualPanelWindow.PopulatePanelStatusSnap(var Snap: TPanelStatusSnapshot;
  var Ws: TDualPanelWorkspaceTab);
var
  Panel: TPanelState;
  Tab: TTab;
  Count: Integer;
  Path, SelText, CursorText, Desc: string;
  Bytes: Int64;
  Files, Folders: Integer;
  M: IPanelModel;
  HasSel, HasCursor: Boolean;
begin
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  M := ModelForSide(Ws.State.ActiveSide);
  if Assigned(M) then
    Count := M.ItemCount
  else
    Count := 0;

  Snap.SideLabel := PanelSideStatusLabel(Ws.State.ActiveSide);
  Path := StatusPathLabel(Tab.CurrentURI);
  Snap.PosText := FormatPanelPosText(Count, Tab.CursorIndex);

  HasSel := Length(Tab.SelectedURIs) > 0;
  HasCursor := (Count > 0) and Assigned(M) and (Tab.CursorIndex >= 0) and
    (Tab.CursorIndex < Count);
  if HasSel then
  begin
    SelectionTotalsOf(Ws.State.ActiveSide, Tab, Bytes, Files, Folders);
    SelText := FormatStatusSelText(Bytes, Files, Folders);
  end
  else
    SelText := '';
  if (not HasSel) and HasCursor then
    CursorText := M.GetRow(Tab.CursorIndex).Text
  else
    CursorText := '';
  Snap.ItemText := StatusItemText(HasSel, SelText, HasCursor, CursorText);
  if (not HasSel) and HasCursor and (CursorText <> '') then
  begin
    Desc := DescriptionOf(Tab.CurrentURI, ExcludeTrailingPathDelimiter(CursorText));
    if Desc <> '' then
      Snap.ItemText := Snap.ItemText + ' - ' + TruncateStatusItem(Desc, 40);
  end;
  RequestFreeSpace(Path);
  Snap.FreeText := FStatusFree.Line;
  Snap.Path := TruncateStatusPath(Path);

  Snap.PairNumber := Tab.Pair.Number;
  if Snap.PairNumber = 0 then
    if Ws.State.ActiveSide = psLeft then
      Snap.PairNumber := ActiveTab(Ws.State.RightPanel).Pair.Number
    else
      Snap.PairNumber := ActiveTab(Ws.State.LeftPanel).Pair.Number;
  Snap.PairedFolders := (Ws.Kind = wkPanels) and (Snap.PairNumber > 0);
  Snap.PairPaused := Tab.Pair.Paused or not ActivePair(Ws.State);
  if Ws.Kind = wkPanels then
  begin
    if Ws.State.ActiveSide = psLeft then
      Snap.ColMode := PanelColumnModeTitle(Ws.State.LeftPanel.ColumnMode)
    else
      Snap.ColMode := PanelColumnModeTitle(Ws.State.RightPanel.ColumnMode);
  end;
end;

function TDualPanelWindow.BuildStatusOverlaySnap(
  const APath: string): TStatusOverlaySnapshot;
begin
  Result := Default(TStatusOverlaySnapshot);
  Result.DialogKind := FDialogKind;
  if Assigned(FJobs) then
  begin
    Result.JobTitle := FJobs.Title;
    Result.JobMessage := FJobs.State.Message;
    Result.JobCurrent := FJobs.State.CurrentName;
  end;
  if Assigned(FSearchUi) then
  begin
    Result.SearchMask := FSearchUi.Mask;
    Result.SearchDir := FSearchUi.CurrentDir;
    Result.SearchFound := FSearchUi.FoundCount;
    Result.SearchResultCount := Length(FSearchUi.State.Results);
  end;
  if Assigned(FMenus) then
  begin
    Result.StubText := FMenus.StubText;
    Result.StubDetail := FMenus.StubDetail;
  end;
end;

function TDualPanelWindow.BuildPanelStatusSegments: TArray<string>;
var
  Ws: TDualPanelWorkspaceTab;
  Snap: TPanelStatusSnapshot;
  Overlay: TStatusOverlaySnapshot;
begin
  Ws := ActiveWorkspace;
  FStatusKinds := nil;
  if Ws.Kind = wkTerminal then
    Exit(BuildTerminalStatusSegments);

  Snap := Default(TPanelStatusSnapshot);
  Snap.Kind := Ws.Kind;
  Snap.CmdFocused := CmdFocused;
  PopulatePanelStatusSnap(Snap, Ws);
  Overlay := BuildStatusOverlaySnap(Snap.Path);
  Snap.Chrome := MakeChromeStatus(Snap.Path, Overlay);
  Result := AssembleStatusLine(FStatusHost, Snap, FStatusKinds);
end;

function TDualPanelWindow.ClickPluginStatusSegment(ASegment: Integer): Boolean;
var
  Spans: TArray<TStatusSpans>;
  Span: TStatusSpan;
begin
  Result := False;
  Spans := PluginChrome.StatusSegmentSpans;
  if (ASegment < 0) or (ASegment > High(Spans)) or (ActiveWorkspace.Kind <> wkPanels) then
    Exit;
  for Span in Spans[ASegment] do
    if Span.Command <> '' then
    begin
      Result := CommandRegistry.TryExecute(Span.Command);
      NotifyChanged;
      Exit;
    end;
end;

function TDualPanelWindow.HandleStatusLineClick(ALocalCol: Integer;
  AShift: TShiftState): Boolean;
var
  Segs: TArray<string>;
  Idx, PluginCount, PluginStart: Integer;
begin
  Result := False;
  Segs := BuildPanelStatusSegments;
  Idx := StatusSegmentAt(Segs, ALocalCol, Assigned(Theme));
  if Idx < 0 then
    Exit;
  PluginCount := Length(PluginChrome.StatusSegments);
  PluginStart := Length(Segs) - PluginCount;
  if (Length(FStatusKinds) > 0) and (PluginCount > 0) and
     (PluginStart = Length(FStatusKinds)) and (Idx >= PluginStart) then
  begin
    Result := ClickPluginStatusSegment(Idx - PluginStart);
    Exit;
  end;
  if Idx > High(FStatusKinds) then
    Exit;
  case FStatusKinds[Idx] of
    sskSide, sskFree: ToggleDrivePopup(ActiveWorkspace.State.ActiveSide);
    sskPath: OpenFolderHistoryDialog;
    sskColumnMode: OpenColumnModeMenu;
    sskItem: ShowProperties;
    sskPaired: TogglePairedFolders;
  else
    Exit;
  end;
  Invalidate;
  Result := True;
end;

procedure TDualPanelWindow.DrawAppStatusLine(AY, AWidth: Integer);
var
  Item: TSubmenuItem;
  Segs: TArray<string>;
  Spans: TArray<TStatusSpans>;
  Span: TStatusSpan;
  I: Integer;
begin
  // An open menu explains the item under its cursor instead of the usual segments.
  if Assigned(FTopMenu) and FTopMenu.CurrentItem(Item) and (MenuItemHint(Item) <> '') then
  begin
    DrawAppStatusLineRow(Buffer, Theme, AY, AWidth, [MenuItemHint(Item)], cMenuFg, cMenuBg, nil);
    Exit;
  end;
  Segs := BuildPanelStatusSegments;
  if ActiveWorkspace.Kind = wkPanels then
    Spans := PluginStatusSpans(Length(Segs), FStatusKinds)
  else
    Spans := nil;
  // The paired folders marker stands out so the mode is not forgotten.
  for I := 0 to Min(High(Segs), High(FStatusKinds)) do
    if FStatusKinds[I] = sskPaired then
    begin
      if Length(Spans) <> Length(Segs) then
        SetLength(Spans, Length(Segs));
      Span := Default(TStatusSpan);
      Span.Text := Segs[I];
      Span.HasFg := True;
      Span.Fg := TAlphaColors.Black;
      Span.HasBg := True;
      Span.Bg := TAlphaColors.Gold;
      Span.Bold := True;
      Spans[I] := [Span];
    end;
  DrawAppStatusLineRow(Buffer, Theme, AY, AWidth, Segs, cMenuFg, cMenuBg, Spans);
end;

function TDualPanelWindow.OppositeSide(ASide: TPanelSide): TPanelSide;
begin
  if ASide = psLeft then
    Result := psRight
  else
    Result := psLeft;
end;

function TDualPanelWindow.CollectActiveSources: TArray<string>;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Result := CollectPanelJobSources(ActiveTab(ActivePanel(Ws)),
    RowsForSide(Ws.State.ActiveSide));
end;

procedure TDualPanelWindow.CloseJobUi;
begin
  if Assigned(FJobs) then
    FJobs.CloseJobUi;
end;

procedure TDualPanelWindow.PrepareForSystemShutdown;
begin
  if not FAlive then
    Exit;
  if Assigned(FWork) then
    FWork.ShutdownTerminals;
  CloseSearchUi;
  if Assigned(FJobs) and FJobs.HasBusyJob then
  begin
    FJobs.CancelAll;
    FJobs.CloseAll;
  end;
  CloseDrivePopup;
  CloseUserMenu;
  CloseSortMenu;
  CloseColumnModeMenu;
  CloseStub;
  if Assigned(FDialog) then
  begin
    FDialog.OnChanged := nil;
    FDialog.Close;
  end;
  if Assigned(FLeftWatch) then
    FLeftWatch.Close;
  if Assigned(FRightWatch) then
    FRightWatch.Close;
end;

procedure TDualPanelWindow.DrawJobPopup;
begin
  if Assigned(FJobs) then
    FJobs.DrawJobPopup(Buffer, Area.Width, Area.Height);
end;

function TDualPanelWindow.CanBeginAnotherJob: Boolean;
begin
  Result := Assigned(FJobs) and FJobs.CanStartAnother;
  if Assigned(FJobs) and not FJobs.CanStartAnother then
    OpenStub(skShellInfo, 'Jobs',
      Format('At most %d jobs can run at once', [cMaxPanelJobs]));
end;

procedure TDualPanelWindow.BeginJob(AKind: TPanelJobKind; ADeleteToRecycleBin: Boolean);
var
  Ws: TDualPanelWorkspaceTab;
  DestSide: TPanelSide;
  Sources: TArray<string>;
  DestURI, Reason, ArchPath, Probe: string;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
  I: Integer;
begin
  if not CanBeginAnotherJob then
    Exit;
  if Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible then
    CloseDrivePopup;

  if OverlayFolderTreeVisible then
  begin
    FFolderTreeCtrl.StopFollow;
    if FFolderTreeCtrl.Loading then Exit;
    Probe := FFolderTreeCtrl.Tree.CursorPath;
    if (Probe = '') or (FFolderTreeCtrl.Tree.Cursor = 0) then Exit;
    Sources := [PathToFileUri(Probe)];
  end
  else Sources := CollectActiveSources;
  if Length(Sources) = 0 then
    Exit;

  // Copying out of an archive reads its encrypted files: password first.
  if (AKind in [pjkCopy, pjkMove]) and
     FindLockedArchiveFile(Sources, ArchPath, Probe, True) then
  begin
    RunWithArchivePassword(Sources,
      procedure
      begin
        BeginJob(AKind, ADeleteToRecycleBin);
      end, True);
    Exit;
  end;
  // Encrypted ZIP entries are read through the 7z backend, which decrypts.
  if (AKind in [pjkCopy, pjkMove]) and GetActiveRowContext(Ws, Panel, Tab, Rows) and
     ZipEncryptedProbe(Tab.CurrentURI, Sources, ArchPath, Probe) then
    for I := 0 to High(Sources) do
      if ZipEntryToSevenZipUri(Sources[I]) <> '' then
        Sources[I] := ZipEntryToSevenZipUri(Sources[I]);

  if (AKind = pjkDelete) and ActivePanelIsWorkspace then
  begin
    WorkspaceUnlinkSelected;
    Exit;
  end;

  Ws := ActiveWorkspace;
  if AKind = pjkDelete then
    DestURI := ''
  else
  begin
    DestSide := OppositeSide(Ws.State.ActiveSide);
    if DestSide = psLeft then
      DestURI := ActiveTab(Ws.State.LeftPanel).CurrentURI
    else
      DestURI := ActiveTab(Ws.State.RightPanel).CurrentURI;
    Reason := JobDestRejectedReason(AKind, DestURI);
    if Reason <> '' then
    begin
      OpenStub(skShellInfo, JobDestFailTitle(AKind), Reason);
      Exit;
    end;
  end;

  if AKind in [pjkDelete, pjkMove] then
    ReleaseShellDirs(Sources);
  if OverlayFolderTreeVisible then FTreeJobPath := FileUriToPath(Sources[0]);
  try
    FJobs.BeginJob(Sources, DestURI, AKind, ADeleteToRecycleBin, HostActivePanelUri);
  finally
    FTreeJobPath := '';
  end;
end;

procedure TDualPanelWindow.BeginDeleteCursor;
var
  Name, Uri, TargetUri: string;
  IsParent: Boolean;
begin
  if not CanBeginAnotherJob then
    Exit;
  if Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible then
    CloseDrivePopup;
  // Workspace panels keep their own "unlink selected" semantics.
  if ActivePanelIsWorkspace then
  begin
    BeginJob(pjkDelete, True);
    Exit;
  end;
  if (not HostTryGetCursorItem(Name, Uri, TargetUri, IsParent)) or IsParent or (Uri = '') then
    Exit;
  ReleaseShellDirs([Uri]);
  FJobs.BeginJob([Uri], '', pjkDelete, True, HostActivePanelUri);
end;

procedure TDualPanelWindow.BeginTransferJob(const ASources: TArray<string>;
  const ADestDirURI: string; AKind: TPanelJobKind; const AOrigin: string);
begin
  if not CanBeginAnotherJob then
    Exit;
  if Length(ASources) = 0 then
    Exit;
  if (AKind <> pjkDelete) and (ADestDirURI = '') then
    Exit;
  if Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible then
    CloseDrivePopup;
  if AKind in [pjkDelete, pjkMove] then
    ReleaseShellDirs(ASources);
  FJobs.BeginJob(ASources, ADestDirURI, AKind, True, AOrigin);
end;

procedure TDualPanelWindow.BeginPackZip;
var
  Ws: TDualPanelWorkspaceTab;
  Row: TPanelRow;
  SingleDirectory: Boolean;
  DestSide: TPanelSide;
  Sources: TArray<string>;
  DestURI, DestDir, DestZip: string;
begin
  if not CanBeginAnotherJob then
    Exit;
  if Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible then
    CloseDrivePopup;

  Sources := CollectActiveSources;
  if Length(Sources) = 0 then
    Exit;
  if SourcesContainArchive(Sources) then
  begin
    OpenStub(skShellInfo, 'Pack failed', 'Cannot pack items from inside an archive');
    Exit;
  end;

  Ws := ActiveWorkspace;
  DestSide := Ws.State.ActiveSide;
  if not FPackInSamePanel then
    DestSide := OppositeSide(DestSide);
  if DestSide = psLeft then
    DestURI := ActiveTab(Ws.State.LeftPanel).CurrentURI
  else
    DestURI := ActiveTab(Ws.State.RightPanel).CurrentURI;
  if JobDestRejectedReason(pjkPack, DestURI) <> '' then
  begin
    OpenStub(skShellInfo, JobDestFailTitle(pjkPack), JobDestRejectedReason(pjkPack, DestURI));
    Exit;
  end;
  if IsSevenZipUri(DestURI) then
    FJobs.BeginJob(Sources, DestURI, pjkPack, True)
  else
  begin
    DestDir := FileUriToPath(DestURI);
    SingleDirectory := False;
    if Length(Sources) = 1 then
      for Row in RowsForSide(Ws.State.ActiveSide) do
        if Row.URI = Sources[0] then
        begin
          SingleDirectory := Row.IsDirectory;
          Break;
        end;
    DestZip := TPath.Combine(DestDir,
      SuggestPackArchiveName(Sources, FJobDialogs.LastPackType, SingleDirectory));
    FJobs.BeginJob(Sources, PathToFileUri(DestZip), pjkPack, True);
  end;
end;

procedure TDualPanelWindow.BeginUnpackZip;
var
  Ws: TDualPanelWorkspaceTab;
  DestSide: TPanelSide;
  Sources: TArray<string>;
  DestURI, UnpackErr: string;
begin
  if not CanBeginAnotherJob then
    Exit;
  if Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible then
    CloseDrivePopup;

  Sources := CollectActiveSources;
  if Length(Sources) = 0 then
    Exit;
  if not UnpackSourcesAreValid(Sources, UnpackErr) then
  begin
    if UnpackErr <> '' then
      OpenStub(skShellInfo, 'Unpack failed', UnpackErr);
    Exit;
  end;

  Ws := ActiveWorkspace;
  DestSide := OppositeSide(Ws.State.ActiveSide);
  if DestSide = psLeft then
    DestURI := ActiveTab(Ws.State.LeftPanel).CurrentURI
  else
    DestURI := ActiveTab(Ws.State.RightPanel).CurrentURI;
  if JobDestRejectedReason(pjkUnpack, DestURI) <> '' then
  begin
    OpenStub(skShellInfo, JobDestFailTitle(pjkUnpack),
      JobDestRejectedReason(pjkUnpack, DestURI));
    Exit;
  end;

  FJobs.BeginJob(Sources, DestURI, pjkUnpack, True);
end;

function TDualPanelWindow.HandleJobInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  if Assigned(FJobs) then
    Result := FJobs.HandleJobInput(AKey, AShift, AKeyChar)
  else
    Result := False;
end;

procedure TDualPanelWindow.DrawDocumentContent(W, H: Integer);
var
  Doc: TEditorWindow;
  DocH: Integer;
begin
  LayoutPanels(W, H);
  SyncPanelScrollAfterLayout;
  Doc := ActiveDocument;
  // A plugin picture in full screen covers the menu, the tabs and the key bar too.
  if Assigned(Doc) and Doc.IsSurfaceFullscreen then
  begin
    Doc.PaintEmbedded(Buffer, 0, 0, W, H, Area.Left, Area.Top);
    Exit;
  end;
  DrawWorkspaceTabBar(W);
  if Assigned(Doc) then
  begin
    DocH := EmbeddedDocumentPaintHeight(H);
    if CanPaintEmbeddedContent(DocH) then
      Doc.PaintEmbedded(Buffer, 0, ContentTopRow, W, DocH, Area.Left,
        Area.Top + ContentTopRow);
  end;
  DrawMenuBar(W);
end;

procedure TDualPanelWindow.DrawTerminalContent(W, H: Integer);
var
  Term: TTerminalWorkspaceWindow;
  DocH: Integer;
begin
  LayoutPanels(W, H);
  SyncPanelScrollAfterLayout;
  DrawWorkspaceTabBar(W);
  Term := ActiveTerminal;
  if Assigned(Term) then
  begin
    DocH := EmbeddedTerminalPaintHeight(H);
    if CanPaintEmbeddedContent(DocH) then
    begin
      Term.Area := TRectI.Make(0, ContentTopRow, W - 1, ContentTopRow + DocH - 1);
      Term.IsFocused := True;
      Term.Paint(Buffer);
    end;
  end;
  DrawBottomChrome(W, H);
  DrawMenuBar(W);
end;

procedure TDualPanelWindow.DrawPanelsContent(W, H: Integer);
var
  Ws: TDualPanelWorkspaceTab;
begin
  LayoutPanels(W, H);
  SyncPanelScrollAfterLayout;
  DrawWorkspaceTabBar(W);
  Ws := ActiveWorkspace;
  if Ws.State.LeftVisible then
    DrawPanel(FLeftBounds, Ws.State.LeftPanel, psLeft,
      (Ws.State.ActiveSide = psLeft) <> (FQuickViewFocused and
        (QuickViewTextShown or QuickViewPictureShown or FQuickSurfaceOwned)));
  if Ws.State.RightVisible then
    DrawPanel(FRightBounds, Ws.State.RightPanel, psRight,
      (Ws.State.ActiveSide = psRight) <> (FQuickViewFocused and
        (QuickViewTextShown or QuickViewPictureShown or FQuickSurfaceOwned)));
  DrawCommandLine(CmdLineRow(H), W);
  DrawBottomChrome(W, H);
  DrawMenuBar(W);
end;

procedure TDualPanelWindow.DrawBottomChrome(W, H: Integer);
begin
  if GShowKeyBar then
    DrawFunctionKeys(KeyBarRow(H), W);
  if GShowStatusLine then
    DrawAppStatusLine(StatusLineRow(H), W);
end;

procedure TDualPanelWindow.DrawContent;
var
  W, H: Integer;
  Kind: TDrawContentKind;
  Snap: TDrawOverlaySnapshot;
begin
  W := Area.Width;
  H := Area.Height;
  Kind := ClassifyDrawContent(W, H, FConsoleMode, ActiveWorkspace.Kind);
  // Quick View off screen (another workspace, console, closed): stop reading
  // and watching the previewed file.
  if Assigned(FInfoText) and (FConsoleMode or (ActiveWorkspace.Kind <> wkPanels) or
     not ((IsPanelVisible(psLeft) and (PanelViewKind(psLeft) = pvkInfo)) or
          (IsPanelVisible(psRight) and (PanelViewKind(psRight) = pvkInfo)))) then
    FInfoText.Clear;
  if Assigned(FQuickText) and not QuickViewVisible then
    FQuickText.Clear;
  case Kind of
    dckTooSmall:
      Exit;
    dckConsole:
      DrawBottomChrome(W, H);
    dckDocument:
      DrawDocumentContent(W, H);
    dckTerminal:
      DrawTerminalContent(W, H);
  else
    DrawPanelsContent(W, H);
  end;
  if Kind in [dckDocument, dckTerminal, dckPanels] then
    DrawWindowButtons(Buffer, W, GShowMenuBar or (Assigned(FTopMenu) and FTopMenu.Active));
  // Submenu / dialogs sit on top of panels, Viewer/Editor, and Terminal:
  // painted after PaintEmbedded / Term.Paint, or F9 dropdowns (including
  // Edit) would open in state but be painted over.
  if Kind in [dckDocument, dckTerminal, dckPanels] then
  begin
    Snap := Default(TDrawOverlaySnapshot);
    Snap.DialogVisible := Assigned(FDialog) and FDialog.Visible;
    Snap.SubmenuOpen := Assigned(FTopMenu) and FTopMenu.SubmenuOpen;
    Snap.AreaWidth := W;
    Snap.AreaHeight := H;
    DispatchDrawOverlays(FDrawHost, Snap);
    if (Kind = dckPanels) and Assigned(FCmdLineMgr) then
      FCmdLineMgr.HistoryPopup.Draw(Buffer, Theme);
    if DiffViewVisible then
      FDiffView.Paint(Buffer, W, H)
    else if HelpVisible then
      FHelp.Paint(Buffer, W, H, Area.Left, Area.Top);
    // Last. Over a dialog a notice is drawn only where it leaves the dialog
    // uncovered, so it never hides the buttons of whatever the user is
    // answering; Help takes the whole screen.
    if Assigned(FToast) and not HelpVisible then
      if Snap.DialogVisible then
        FToast.Draw(Buffer, Theme, W, H, FDialog.Bounds)
      else
        FToast.Draw(Buffer, Theme, W, H);
  end;
  if Assigned(FSaver) then
  begin
    FSaver.Draw(Buffer, W, H);
    ShowSaverPixels(W, H);
  end;
end;

{ A pixel picture of the screensaver covers the whole window with one bitmap
  over the grid; when the saver stops or draws characters again the bitmap goes. }
procedure TDualPanelWindow.ShowSaverPixels(W, H: Integer);
const
  cSaverOverlayUri = 'saver-pixels:frame';
var
  PW, PH: Integer;
  Gen: Cardinal;
  Pixels: PByte;
  Bounds: TRectI;
begin
  if FSaver.PixelFrame(PW, PH, Pixels, Gen) then
  begin
    Bounds := TRectI.Make(Area.Left, Area.Top, Area.Left + W - 1, Area.Top + H - 1);
    SetOverlayPixels(cSaverOverlayUri, PW, PH, Pixels, Bounds, Bounds);
    FSaverPixelsShown := True;
  end
  else if FSaverPixelsShown then
  begin
    FSaverPixelsShown := False;
    if OverlayCurrentURI = cSaverOverlayUri then
      ClearOverlayPreview;
  end;
end;

function TDualPanelWindow.DrivePreviewActive: Boolean;
begin
  Result := FDrivePreviewActive;
end;

procedure TDualPanelWindow.ApplyDrivePreview;
begin
  CommitDrivePreview;
end;

function TDualPanelWindow.SetKeyModifiers(AShift: TShiftState): Boolean;
var
  Doc: TEditorWindow;
  WasCtrl, WasAlt, CtrlJustReleased, AltJustReleased: Boolean;
begin
  // Embedded Viewer/Editor draws its own F-bar from Doc.KeyModifiers.
  WasCtrl := ssCtrl in KeyModifiers;
  WasAlt := ssAlt in KeyModifiers;
  Result := inherited SetKeyModifiers(AShift);
  // Help draws its own F-bar from the modifiers, like an embedded document.
  if Assigned(FHelp) and FHelp.Visible and FHelp.SetKeyModifiers(AShift) then
  begin
    Result := True;
    Invalidate;
  end;
  if Assigned(FDiffView) and FDiffView.SetKeyModifiers(AShift) then
  begin
    Result := True;
    Invalidate;
  end;
  Doc := ActiveDocument;
  if Assigned(Doc) and Doc.SetKeyModifiers(AShift) then
  begin
    Result := True;
    Invalidate; // Doc.Invalidate alone does not rebuild Dual Panel chrome
  end;
  CtrlJustReleased := WasCtrl and not (ssCtrl in KeyModifiers);
  AltJustReleased := WasAlt and not (ssAlt in KeyModifiers);
  // FAR: commit Ctrl+Left/Right drive preview when Ctrl is released.
  if CtrlJustReleased then
    CommitDrivePreview;
  // Alt Quick Search lives only while Alt is held, unless it is sticky.
  if AltJustReleased and FSearch.TakeAltRelease then
  begin
    Result := True;
    Invalidate;
  end;
  // Alt+Left/Right directory-history popup lives only while Alt is held.
  if AltJustReleased and Assigned(FHistoryPopupCtrl) and FHistoryPopupCtrl.Visible then
  begin
    CloseHistoryPopup;
    Result := True;
  end;
end;

function TDualPanelWindow.HandleKeymapActionPrimary(AAction: TKeymapAction;
  var AKey: Word; var AKeyChar: Char): Boolean;
begin
  Result := DispatchKeymapActionPrimary(FKeymapHost, AAction, AKey, AKeyChar);
end;

function TDualPanelWindow.HandleKeymapActionFunctionKeys(AAction: TKeymapAction;
  var AKey: Word; var AKeyChar: Char): Boolean;
begin
  Result := DispatchKeymapActionFunctionKeys(FKeymapHost, AAction, AKey, AKeyChar);
end;

function TDualPanelWindow.HandleModalDialogInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  // Enter activates FocusedOrDefaultButtonId (not a bare 'ok'). Hotlist /
  // color-coding list keys stay in-place; color-picker hex syncs after the
  // widget sees Up/Down. Dispatch lives in uDualPanelInput.
  Result := DispatchModalDialogInput(FModalInputHost, FDialogKind, AKey, AShift,
    AKeyChar);
end;

function TDualPanelWindow.ProgramCapturesKeys: Boolean;
var
  Term: TTerminalWorkspaceWindow;
begin
  Result := False;
  if (Assigned(FDialog) and FDialog.Visible) or HelpVisible then
    Exit;
  if ActiveWorkspace.Kind = wkTerminal then
  begin
    Term := TerminalForWorkspace(FState.ActiveWorkspaceIndex);
    Result := Assigned(Term) and Term.KeysToProgram;
  end
  else if FConsoleMode then
    Result := Assigned(FOnQueryConsoleKeyCapture) and FOnQueryConsoleKeyCapture();
end;

function TDualPanelWindow.OfferTopMenuKey(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char; AProgramKeys, ADialogVisible: Boolean;
  AGlobalAct: TKeymapAction): Boolean;
var
  MenuActive, Offered: Boolean;
  Chord: TKeymapAction;
  Offer: TTopMenuKeyOffer;
begin
  Result := False;
  Offered := ShouldOfferTopMenu(ActiveWorkspace.Kind, ADialogVisible);
  MenuActive := Assigned(FTopMenu) and FTopMenu.Active;
  // The close chord is read only while the bar is open and offered, so a
  // closed bar or a dialog does not pay for the lookup.
  if Assigned(FTopMenu) and not AProgramKeys and Offered and MenuActive then
    Chord := MatchActiveActionIn([kcGlobal], KeymapLookupKey(AKey, AKeyChar), AShift)
  else
    Chord := kaNone;
  Offer := ClassifyTopMenuKey(Assigned(FTopMenu), AProgramKeys, Offered, MenuActive,
    Chord, AGlobalAct, AShift, AKey, AKeyChar);
  case Offer.Kind of
    tmkClose:
      begin
        FTopMenu.DeactivateMenu;
        AKey := 0;
        AKeyChar := #0;
        Invalidate;
        Result := True;
      end;
    tmkOpen, tmkPlugins:
      begin
        // Opening loads plugins first so their items are already in the menu.
        // Any other key must not pay that cost.
        HostEnsureAllPlugins;
        if Offer.Kind = tmkPlugins then
          FTopMenu.OpenPluginsMenu
        else
          FTopMenu.ActivateMenu(FTopMenu.PanelCategory, False);
        AKey := 0;
        AKeyChar := #0;
        Invalidate;
        Result := True;
      end;
    tmkPalette:
      begin
        OpenCommandPalette;
        AKey := 0;
        AKeyChar := #0;
        Invalidate;
        Result := True;
      end;
    tmkForward:
      begin
        if Offer.PreloadPlugins then
          HostEnsureAllPlugins;
        if FTopMenu.HandleInput(AKey, AShift, AKeyChar) then
        begin
          Invalidate;
          Result := True;
        end;
      end;
  end;
end;

function TDualPanelWindow.OfferPanelLocalChord(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char; ACmdFocused: Boolean): Boolean;
begin
  Result := True;
  case ClassifyPanelLocalChord(ActivePanelIsTmp, ACmdFocused, AKey, AKeyChar, AShift) of
    plcTmpGotoFile:
      TmpGotoCursorFile;
    plcTmpSave:
      TmpSaveList;
    plcTmpOpposite:
      TmpGotoOpposite;
    plcWorkspaceOpposite:
      WorkspaceGotoOpposite;
  else
    Exit(False);
  end;
  AKey := 0;
  AKeyChar := #0;
end;

function TDualPanelWindow.TryEmbeddedInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char; ADialogVisible: Boolean; out AHandled: Boolean): Boolean;
var
  Doc: TEditorWindow;
  Term: TTerminalWorkspaceWindow;
begin
  Result := True;
  AHandled := False;
  case ClassifyEmbeddedInputOwner(ActiveWorkspace.Kind, ADialogVisible, FConsoleMode) of
    eioDocument:
      begin
        Doc := DocumentForWorkspace(FState.ActiveWorkspaceIndex);
        if Doc <> nil then
          AHandled := Doc.HandleInput(AKey, AShift, AKeyChar)
        else
          AHandled := True;
      end;
    eioTerminal:
      begin
        Term := TerminalForWorkspace(FState.ActiveWorkspaceIndex);
        if Term <> nil then
          AHandled := Term.HandleInput(AKey, AShift, AKeyChar)
        else
          AHandled := True;
      end;
    eioConsoleYield:
      AHandled := False;
  else
    Result := False;
  end;
end;

function TDualPanelWindow.DispatchInputOverlays(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char; out AHandled: Boolean): Boolean;
var
  I: Integer;
begin
  Result := False;
  AHandled := False;
  for I := 0 to High(FInputOverlays) do
    if FInputOverlays[I].IsActive() then
    begin
      AHandled := FInputOverlays[I].Handle(AKey, AShift, AKeyChar);
      Exit(True);
    end;
end;

function TDualPanelWindow.FreeInputSnap: TPanelFreeInputSnap;
var
  ViewH, Cols: Integer;
begin
  ViewH := ListViewHeight;
  if ViewH < 1 then
    ViewH := 1;
  Cols := ListColCountForSide(ActiveWorkspace.State.ActiveSide);
  Result := Default(TPanelFreeInputSnap);
  Result.DrivePreviewActive := FDrivePreviewActive;
  Result.QuickViewVisible := QuickViewVisible;
  Result.CmdLineHasText := Assigned(FCmdLineMgr) and (FCmdLineMgr.Text <> '');
  Result.CmdFocused := CmdFocused;
  Result.QuickSearchSticky := FSearch.Lingers and FSearch.Active;
  Result.ViewH := ViewH;
  Result.Cols := Cols;
  Result.PageSize := BriefPageSize(ViewH, Cols);
  if ActiveWorkspace.State.ActiveSide = psLeft then
    Result.Brief := ActiveWorkspace.State.LeftPanel.ColumnMode = pcmBrief
  else
    Result.Brief := ActiveWorkspace.State.RightPanel.ColumnMode = pcmBrief;
end;

function TDualPanelWindow.ScreensaverTakesKey(var AKey: Word; var AKeyChar: Char): Boolean;
begin
  Result := Assigned(FSaver) and FSaver.Wake;
  if Result then
  begin
    AKey := 0;
    AKeyChar := #0;
  end;
end;

procedure TDualPanelWindow.PreparePanelKey(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char);
begin
  SetKeyModifiers(AShift);
  // Any key press resets blink phase so the cursor is immediately visible.
  if not FCursorVisible then
  begin
    FCursorVisible := True;
    Invalidate;
  end;
  NormalizePanelInputKey(AKey, AKeyChar);
  RestoreGrayOpKey(AKey, AKeyChar);
end;

function TDualPanelWindow.OfferHelpKey(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char; out ADialogVisible: Boolean; out AHandled: Boolean): Boolean;
begin
  ADialogVisible := False;
  AHandled := False;
  // F1 Help is modal over the menu, workspaces and dialogs alike.
  if DiffViewVisible then
  begin
    AHandled := FDiffView.HandleInput(AKey, AShift, AKeyChar);
    Exit(True);
  end;
  if HelpVisible then
  begin
    AHandled := FHelp.HandleInput(AKey, AShift, AKeyChar);
    Exit(True);
  end;
  ADialogVisible := Assigned(FDialog) and FDialog.Visible;
  // Context F1 first: the open top menu takes every key, and a dialog would
  // get it next. The keymap editor's key field records F1 as a key.
  if IsContextHelpChord(AKey, AShift, Assigned(FTopMenu) and FTopMenu.Active,
    ADialogVisible and not DialogKindTakesF1(FDialogKind)) then
  begin
    OpenHelp;
    AKey := 0;
    AKeyChar := #0;
    AHandled := True;
    Exit(True);
  end;
  Result := False;
end;

procedure TDualPanelWindow.ResolveGlobalAction(ADialogVisible: Boolean; AKey: Word;
  AShift: TShiftState; AKeyChar: Char; out AGlobalAct: TKeymapAction;
  out AProgramKeys: Boolean);
var
  Doc: TEditorWindow;
  Chain: TArray<TKeymapContext>;
begin
  // Looked up before the document / terminal early-exit, along this window's
  // own contexts first: a key the document binds (F10, Esc) stays its own.
  if ActiveWorkspace.Kind = wkDocument then
    Doc := DocumentForWorkspace(FState.ActiveWorkspaceIndex)
  else
    Doc := nil;
  if Assigned(Doc) then
    Chain := GlobalLookupChain(wkDocument, FConsoleMode, True, Doc.KeymapChain)
  else
    Chain := GlobalLookupChain(ActiveWorkspace.Kind, FConsoleMode, False, nil);
  AGlobalAct := GlobalKeymapAction(ActiveKeymap, Chain, AKey, AKeyChar, AShift,
    ADialogVisible);
  // An open top menu still takes its keys, so program-keys mode does not apply.
  AProgramKeys := ProgramCapturesKeys and not (Assigned(FTopMenu) and FTopMenu.Active);
  AGlobalAct := ApplyProgramKeyCapture(AGlobalAct, AProgramKeys);
end;

function TDualPanelWindow.OfferGlobalAndQuickView(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char; AGlobalAct: TKeymapAction; ADialogVisible: Boolean): Boolean;
begin
  if InterceptKeymapAction(AGlobalAct, 'key') then
  begin
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  if DispatchGlobalAction(FKeymapHost, AGlobalAct, AKey, AKeyChar) then
    Exit(True);
  Result := FQuickViewFocused and not ADialogVisible and
    HandleQuickViewKey(AKey, AShift, AKeyChar);
end;

function TDualPanelWindow.OfferPluginChordInTextFocus(AKey: Word; AShift: TShiftState;
  AKeyChar: Char; ADialogVisible: Boolean): Boolean;
var
  Vk: Word;
begin
  Result := False;
  if ADialogVisible then
    Exit;
  if not ((ActiveWorkspace.Kind = wkTerminal) or FreeInputSnap.CmdFocused) then
    Exit;
  // Only chords that cannot be typed text: with Ctrl or Alt, or a function key.
  Vk := KeymapLookupKey(AKey, AKeyChar);
  if not ((AShift * [ssCtrl, ssAlt] <> []) or ((Vk >= vkF1) and (Vk <= vkF24))) then
    Exit;
  Result := TryRunBoundCommand(Vk, AShift);
end;

function TDualPanelWindow.HandleInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
var
  DialogVis: Boolean;
  GlobalAct: TKeymapAction;
  ProgramKeys: Boolean;
  Handled: Boolean;
  Snap: TPanelFreeInputSnap;
  Chord: string;
  KeyObj: TJSONObject;
begin
  if ScreensaverTakesKey(AKey, AKeyChar) then
    Exit(True);
  if not FInjectingKeys and PluginHasTopicSubscriber(cKeyEventTopic) then
  begin
    Chord := InputChordText(AKey, AKeyChar, AShift);
    if Chord <> '' then
    begin
      KeyObj := TJSONObject.Create;
      try
        KeyObj.AddPair('key', Chord);
        PluginPublishEvent(cKeyEventTopic, KeyObj.ToJSON);
      finally
        KeyObj.Free;
      end;
    end;
  end;
  PreparePanelKey(AKey, AShift, AKeyChar);
  if OfferHelpKey(AKey, AShift, AKeyChar, DialogVis, Handled) then
    Exit(Handled);
  ResolveGlobalAction(DialogVis, AKey, AShift, AKeyChar, GlobalAct, ProgramKeys);
  if OfferTopMenuKey(AKey, AShift, AKeyChar, ProgramKeys, DialogVis, GlobalAct) then
    Exit(True);
  if OfferGlobalAndQuickView(AKey, AShift, AKeyChar, GlobalAct, DialogVis) then
    Exit(True);
  if OfferPluginChordInTextFocus(AKey, AShift, AKeyChar, DialogVis) then
    Exit(True);
  if TryEmbeddedInput(AKey, AShift, AKeyChar, DialogVis, Handled) then
    Exit(Handled);
  if DispatchInputOverlays(AKey, AShift, AKeyChar, Handled) then
    Exit(Handled);
  Snap := FreeInputSnap;
  if not Snap.CmdFocused and not FConsoleMode and (ActiveWorkspace.Kind = wkPanels) and
     (PanelViewKind(ActiveWorkspace.State.ActiveSide) = pvkInfo) and
     (AShift * [ssCtrl, ssAlt, ssShift] = []) and
     (AKey in [vkF3, vkF4, vkUp, vkDown, vkLeft, vkRight, vkPrior, vkNext, vkHome, vkEnd]) then
  begin
    if Assigned(FInfoText) and (FInfoText.Uri <> '') then
      case AKey of
        vkF3: RequestOpenViewer(FInfoText.Uri);
        vkF4: RequestOpenEditor(FInfoText.Uri);
      else
        FInfoText.ScrollKey(AKey, AShift);
      end;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  if OfferPanelLocalChord(AKey, AShift, AKeyChar, Snap.CmdFocused) then
    Exit(True);
  // A plugin blanked this F-key slot for the folder: the key does nothing there.
  // Delete is the F8 slot: where the plugin blanked F8 (a service list), the
  // Delete key does not start a delete job either.
  if ((AKey >= vkF1) and (AKey <= vkF10) and
      PluginChrome.IsSchemeKeyDisabled(ActiveFolderUri, AKey, AShift * [ssShift, ssCtrl, ssAlt])) or
     ((AKey = vkDelete) and not Snap.CmdFocused and
      PluginChrome.IsSchemeKeyDisabled(ActiveFolderUri, vkF8, AShift * [ssShift, ssCtrl, ssAlt])) then
  begin
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  Result := DispatchPanelFreeInput(FFreeInputHost, FKeymapHost, Snap, AKey, AShift,
    AKeyChar);
end;

function TDualPanelWindow.HandleFunctionBarClick(ALocalCol: Integer;
  AShift: TShiftState): Boolean;
var
  Items, Letters: TArray<string>;
  Hit: TFunctionBarHit;
  Key: Word;
  KeyChar: Char;
  Shift: TShiftState;
begin
  Result := False;
  FunctionBarGetItems(ChromeContext, AShift, Items, Letters, ActiveFolderUri,
    Area.Width);
  Hit := FunctionBarHitTest(ALocalCol, Area.Width, Items, Letters, AShift,
    Assigned(Theme));
  if not FunctionBarHitToInput(Hit, AShift, Key, KeyChar, Shift) then
    Exit;
  Result := HandleInput(Key, Shift, KeyChar);
end;

function TDualPanelWindow.HandleFilePanelScroll(ASide: TPanelSide; ACol, ARow: Integer;
  ADragging: Boolean): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Bounds, ListBounds, Bar: TRectI;
  RowCount, PageSize, MaxOffset, Offset: Integer;
  Hit: TScrollBarHit;
begin
  Result := False;
  Ws := ActiveWorkspace;
  if (Ws.Kind <> wkPanels) or FConsoleMode or not IsPanelVisible(ASide) then
    Exit;
  if ASide = psLeft then
  begin
    Bounds := FLeftBounds;
    Panel := Ws.State.LeftPanel;
  end
  else
  begin
    Bounds := FRightBounds;
    Panel := Ws.State.RightPanel;
  end;
  if Panel.ViewKind <> pvkFiles then
    Exit;

  Tab := ActiveTab(Panel);
  ListBounds := PanelListBounds(Bounds);
  Bar := PanelScrollBarBounds(Bounds, ListBounds);
  RowCount := RowCountForSide(ASide);
  PageSize := BriefPageSize(Max(ListBounds.Height, 1),
    ListColCountForSide(ASide));
  MaxOffset := Max(RowCount - PageSize, 0);
  if ADragging then
  begin
    if (Ws.Id <> FFileScrollWorkspaceId) or (Tab.Id <> FFileScrollTabId) or
       (MaxOffset = 0) or (Bar.Height < 4) then
      Exit;
    Offset := ScrollOffsetFromBarRow(Bar, ARow, FFileScrollStartRow,
      FFileScrollStartOffset, MaxOffset);
  end
  else
  begin
    Hit := HitVerticalScrollBar(Bar, ACol, ARow, Tab.ScrollOffset, MaxOffset);
    if Hit = sbhOutside then
      Exit;
    FLastClickCol := -1;
    CancelFileDrag;
    if Hit = sbhIdle then
      Exit(True);
    if Hit = sbhThumb then
    begin
      FFileScrollDragging := True;
      FFileScrollSide := ASide;
      FFileScrollWorkspaceId := Ws.Id;
      FFileScrollTabId := Tab.Id;
      FFileScrollStartRow := ARow;
      FFileScrollStartOffset := Tab.ScrollOffset;
      Exit(True);
    end;
    Offset := ScrollOffsetAfterBarClick(Hit, Tab.ScrollOffset, PageSize, MaxOffset);
  end;

  if ScrollPanelTab(Tab, Offset, RowCount, PageSize) then
  begin
    if ASide = Ws.State.ActiveSide then
      FShiftSelect.Clear;
    if ASide = psLeft then
      SetActiveTab(Ws.State.LeftPanel, Tab)
    else
      SetActiveTab(Ws.State.RightPanel, Tab);
    SaveActiveWorkspace(Ws);
    NotifyChanged;
  end;
  Result := True;
end;

function TDualPanelWindow.HandleClick(ALocalCol, ALocalRow: Integer;
  ADoubleClick: Boolean; AShift: TShiftState; AAllowOpenOnDouble: Boolean): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
  Panel: TPanelState;
  Tab: TTab;
  Side: TPanelSide;
  RowCount: Integer;
  Bounds, ListBounds: TRectI;
  Idx, ViewH, Cols: Integer;
  HitList: Boolean;
  ColMode: TPanelColumnMode;
  ColCustom: TCustomColumnsConfig;
  ColScheme: string;
begin
  Result := False;
  if FFileScrollDragging then
    Exit(True);
  if FSaverSwallowClick then
  begin
    FSaverSwallowClick := False;
    Exit(True);
  end;
  if HelpVisible then
    Exit(True); // Help got it in HandleMouseDown (right button lands here)
  if Assigned(FSaver) and not (Assigned(FDialog) and FDialog.Visible) and
     SaverCornerHit(ALocalCol, ALocalRow) then
  begin
    FSaver.Toggle;
    Exit(True);
  end;
  // Open command-line history list: a click on it picks; elsewhere it
  // closes and the click goes on as usual.
  if ClickCmdHistoryPopup(ALocalCol, ALocalRow) then
    Exit(True);

  if DispatchClickOverlays(FClickHost, ClickOverlaySnapshot, ALocalCol, ALocalRow,
     AShift, ADoubleClick, Result) then
    Exit;

  Ws := ActiveWorkspace;

  if not HitPanelSide(IsPanelVisible(psLeft), FLeftBounds,
     IsPanelVisible(psRight), FRightBounds, ALocalCol, ALocalRow, Side) then
    Exit;

  if Side = psLeft then
  begin
    Bounds := FLeftBounds;
    ColMode := Ws.State.LeftPanel.ColumnMode;
    ColCustom := Ws.State.LeftPanel.CustomColumns;
    ColScheme := PluginColumnSchemeOf(ActiveTab(Ws.State.LeftPanel).CurrentURI);
  end
  else
  begin
    Bounds := FRightBounds;
    ColMode := Ws.State.RightPanel.ColumnMode;
    ColCustom := Ws.State.RightPanel.CustomColumns;
    ColScheme := PluginColumnSchemeOf(ActiveTab(Ws.State.RightPanel).CurrentURI);
  end;

  if DispatchPanelChromeClick(FClickHost, Side, Bounds, PanelViewKind(Side),
     ColMode, ColCustom, ALocalCol, ALocalRow, ADoubleClick, ColScheme) then
    Exit(True);

  if (ssLeft in AShift) and not (ssRight in AShift) and not (ssMiddle in AShift) and
     HandleFilePanelScroll(Side, ALocalCol, ALocalRow, False) then
    Exit(True);

  // A click in a Quick View that shows text hands it the keyboard, like Tab; the
  // active side stays, so the previewed item does not change.
  if (Side = OppositeSide(Ws.State.ActiveSide)) and (PanelViewKind(Side) = pvkQuickView) and
     QuickViewTextShown then
  begin
    FQuickViewFocused := True;
    Invalidate;
    Exit(True);
  end;

  Ws.State.ActiveSide := Side;
  Panel := ActivePanel(Ws);
  Tab := ActiveTab(Panel);
  RowCount := RowCountForSide(Side);
  ListBounds := PanelListBounds(Bounds);
  ViewH := ListBounds.Height;
  Cols := ListColCountForSide(Side);

  HitList := ResolvePanelListClick(ListBounds, Panel.ColumnMode, Tab.ScrollOffset,
    ALocalCol, ALocalRow, RowCount, FEmptyClickToLast, Idx, Cols);
  if Idx >= 0 then
  begin
    Tab.CursorIndex := Idx;
    EnsureCursorVisible(Tab, RowCount, ViewH, Cols);
    SetActiveTab(Panel, Tab);
  end;

  SetActivePanel(Ws, Panel);
  SaveActiveWorkspace(Ws);

  if UpdateListClickPair(HitList, AAllowOpenOnDouble, ADoubleClick,
     ALocalCol, ALocalRow, FLastClickCol, FLastClickRow, FLastClickTick,
     Cardinal(PlatformTickCount64), PlatformDoubleClickMs) then
    ActivateCurrent;

  Invalidate;
  Result := True;
end;

function TDualPanelWindow.HandleEmbeddedMouseDown(ALocalCol, ALocalRow: Integer;
  AShift: TShiftState): Boolean;
var
  Doc: TEditorWindow;
  Term: TTerminalWorkspaceWindow;
begin
  if ActiveWorkspace.Kind = wkTerminal then
  begin
    Term := ActiveTerminal;
    if not Assigned(Term) or (ALocalRow < 2) then
      Exit(True);
    Exit(Term.HandleMouseDown(ALocalCol, ALocalRow - ContentTopRow, AShift));
  end;
  Doc := ActiveDocument;
  if not Assigned(Doc) or (ALocalRow < 2) then
    Exit(True);
  Result := Doc.HandleMouseDown(ALocalCol, ALocalRow - ContentTopRow, AShift);
end;

function TDualPanelWindow.HandleMouseDown(ALocalCol, ALocalRow: Integer;
  AShift: TShiftState): Boolean;
begin
  Result := False;
  FQuickViewFocused := False;
  if FSearch.ClearsOnClick then
    ClearQuickSearch;
  FSaverSwallowClick := False;
  FSaverSwallowUp := False;
  if Assigned(FSaver) and FSaver.Wake then
  begin
    FSaverSwallowClick := True;
    FSaverSwallowUp := True;
    Exit(True);
  end;
  // A click on a notice closes it and goes no further.
  if Assigned(FToast) and FToast.Contains(ALocalCol, ALocalRow) then
  begin
    FToast.Hide;
    FSaverSwallowClick := True;
    FSaverSwallowUp := True;
    Exit(True);
  end;
  if DiffViewVisible then
    Exit(FDiffView.HandleMouseDown(ALocalCol, ALocalRow, AShift));
  if HelpVisible then
    Exit(FHelp.HandleMouseDown(ALocalCol, ALocalRow, AShift));
  // An open F9 submenu is drawn over the Viewer/Editor/Terminal body. If
  // mouse-down is swallowed as embedded content, HandleClick never runs and
  // the dropdown cannot be used. Same fall-through as row 0.
  if Assigned(FTopMenu) and FTopMenu.Active then
    Exit;
  // Row 0 (menu) and row 1 (workspace tabs) fall through so HandleClick sees
  // the double-click: a tab caption opens the rename dialog, empty space
  // still creates a workspace.
  case ClassifyMouseDown(ALocalRow, ActiveWorkspace.Kind) of
    mdtTopMenu, mdtWorkspaceTab:
      Exit;
    mdtEmbedded:
      Result := HandleEmbeddedMouseDown(ALocalCol, ALocalRow, AShift);
  end;
end;

procedure TDualPanelWindow.ArmFileDragFromCursor;
var
  Sources: TArray<string>;
  Paths: TArray<string>;
begin
  if TabDragBusy(FTabDragArmed, FTabDragActive) then
    Exit;
  CancelFileDrag;
  if not CanArmFileDragSources(ActiveWorkspace.Kind = wkPanels,
    Assigned(FDialog) and FDialog.Visible,
    Assigned(FJobs) and FJobs.OwnsInput) then
    Exit;
  Sources := CollectActiveSources;
  Paths := FileUrisToLocalPaths(Sources);
  if Length(Paths) = 0 then
    Exit;
  FDragUris := Sources;
  FDragArmed := True;
  FDragStartCol := FLastClickCol;
  FDragStartRow := FLastClickRow;
end;

function TDualPanelWindow.TryStartFileDrag(ALocalCol, ALocalRow: Integer;
  out APaths: TArray<string>): Boolean;
begin
  Result := False;
  SetLength(APaths, 0);
  if not ShouldStartFileDrag(TabDragBusy(FTabDragArmed, FTabDragActive),
    FDragArmed, ALocalCol, ALocalRow, FDragStartCol, FDragStartRow) then
    Exit;
  APaths := FileUrisToLocalPaths(FDragUris);
  FDragArmed := False;
  Result := Length(APaths) > 0;
end;

procedure TDualPanelWindow.CancelFileDrag;
begin
  FDragArmed := False;
  FPanelDragActive := False;
  SetLength(FDragUris, 0);
  if FDropHighlightActive then
  begin
    FDropHighlightActive := False;
    NotifyChanged;
  end;
end;

function TDualPanelWindow.ResolvePanelHitContext(ALocalCol, ALocalRow: Integer;
  out ASide: TPanelSide; out ABounds: TRectI; out APanel: TPanelState): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := ActiveWorkspace;
  Result := ResolvePanelHitBounds(
    IsPanelVisible(psLeft), FLeftBounds, Ws.State.LeftPanel.ViewKind,
    IsPanelVisible(psRight), FRightBounds, Ws.State.RightPanel.ViewKind,
    ALocalCol, ALocalRow, ASide, ABounds);
  if not Result then
    Exit;
  if ASide = psLeft then
    APanel := Ws.State.LeftPanel
  else
    APanel := Ws.State.RightPanel;
end;

function TDualPanelWindow.HitTestDropTarget(ALocalCol, ALocalRow: Integer;
  out ADestURI: string; out ASide: TPanelSide; out AHighlightRow: Integer): Boolean;
var
  Bounds: TRectI;
  Panel: TPanelState;
  Tab: TTab;
  Rows: TPanelRows;
begin
  Result := False;
  ADestURI := '';
  AHighlightRow := -1;
  ASide := psLeft;
  if not CanHitTestPanelDrag(ActiveWorkspace.Kind,
    Assigned(FDialog) and FDialog.Visible,
    Assigned(FJobs) and FJobs.OwnsInput) then
    Exit;
  if not ResolvePanelHitContext(ALocalCol, ALocalRow, ASide, Bounds, Panel) then
    Exit;
  Tab := ActiveTab(Panel);
  // A find panel is never a drop target: skip copying its rows on each move.
  if IsFindUri(Tab.CurrentURI) then
    Rows := nil
  else
    Rows := RowsForSide(ASide);
  Result := ResolveDropDest(Tab.CurrentURI, Bounds, Panel.ColumnMode,
    Tab.ScrollOffset, ALocalCol, ALocalRow, Rows, ADestURI, AHighlightRow,
    ListColCountForSide(ASide));
end;

function TDualPanelWindow.HitTestListItemLocalPath(ALocalCol, ALocalRow: Integer;
  out ALocalPath: string): Boolean;
var
  Bounds: TRectI;
  Panel: TPanelState;
  Tab: TTab;
  Row: TPanelRow;
  Idx: Integer;
  Side: TPanelSide;
  DialogVisible, JobsOwnInput, AnyMenuVisible, DrivePopupVisible,
    SearchActive: Boolean;
begin
  Result := False;
  ALocalPath := '';
  if HelpVisible then
    Exit;
  DialogVisible := Assigned(FDialog) and FDialog.Visible;
  JobsOwnInput := Assigned(FJobs) and FJobs.OwnsInput;
  AnyMenuVisible := Assigned(FMenus) and (FMenus.StubVisible or FMenus.UserMenuVisible or
    FMenus.SortMenuVisible or FMenus.ColumnModeMenuVisible);
  DrivePopupVisible := Assigned(FDrivePopupCtrl) and FDrivePopupCtrl.Visible;
  SearchActive := Assigned(FSearchUi) and (FSearchUi.Phase <> spNone);
  if not CanHitTestListItem(ActiveWorkspace.Kind, DialogVisible, JobsOwnInput,
    AnyMenuVisible, DrivePopupVisible, SearchActive) then
    Exit;
  if not ResolvePanelHitContext(ALocalCol, ALocalRow, Side, Bounds, Panel) then
    Exit;
  Tab := ActiveTab(Panel);
  if not HitPanelListIndex(PanelListBounds(Bounds), Panel.ColumnMode,
    Tab.ScrollOffset, ALocalCol, ALocalRow, RowCountForSide(Side), Idx, ListColCountForSide(Side)) or
    not TryRowAtSide(Side, Idx, Row) then
    Exit;
  ALocalPath := ListItemLocalPath(Row);
  Result := ALocalPath <> '';
end;

procedure TDualPanelWindow.SetDropHighlight(AActive: Boolean; ASide: TPanelSide;
  const ADestURI: string; AHighlightRow: Integer);
var
  Changed: Boolean;
begin
  Changed := (FDropHighlightActive <> AActive) or
    (AActive and ((FDropHighlightSide <> ASide) or
      (FDropHighlightURI <> ADestURI) or (FDropHighlightRow <> AHighlightRow)));
  FDropHighlightActive := AActive;
  FDropHighlightSide := ASide;
  FDropHighlightURI := ADestURI;
  FDropHighlightRow := AHighlightRow;
  if Changed then
    NotifyChanged;
end;

procedure TDualPanelWindow.ArmPanelDrag(ALocalCol, ALocalRow: Integer);
var
  Side: TPanelSide;
  Bounds: TRectI;
  Panel: TPanelState;
  Tab: TTab;
  Row: TPanelRow;
  Idx: Integer;
  Sources: TArray<string>;
begin
  CancelFileDrag;
  if not CanArmPanelDrag(ActiveWorkspace.Kind, HelpVisible, TopMenuOpen, HasOpenDialog,
    Assigned(FJobs) and FJobs.OwnsInput, TabDragBusy(FTabDragArmed, FTabDragActive)) then
    Exit;
  if not ResolvePanelHitContext(ALocalCol, ALocalRow, Side, Bounds, Panel) then
    Exit;
  Tab := ActiveTab(Panel);
  if not HitPanelListIndex(PanelListBounds(Bounds), Panel.ColumnMode, Tab.ScrollOffset,
       ALocalCol, ALocalRow, RowCountForSide(Side), Idx, ListColCountForSide(Side)) or
     not TryRowAtSide(Side, Idx, Row) or Row.IsParent then
    Exit;
  Sources := CollectActiveSources;
  if Length(Sources) = 0 then
    Exit;
  FDragUris := Sources;
  FDragArmed := True;
  FPanelDragSourceSide := Side;
  FDragStartCol := ALocalCol;
  FDragStartRow := ALocalRow;
end;

function TDualPanelWindow.UpdatePanelDrag(ALocalCol, ALocalRow: Integer): Boolean;
var
  Dest: string;
  Side: TPanelSide;
  HighlightRow: Integer;
begin
  Result := FDragArmed or FPanelDragActive;
  if not Result then
    Exit;
  if not FPanelDragActive then
  begin
    if not FileDragPastThreshold(ALocalCol, ALocalRow, FDragStartCol, FDragStartRow) then
      Exit;
    FPanelDragActive := True;
  end;
  if HitTestDropTarget(ALocalCol, ALocalRow, Dest, Side, HighlightRow) then
    SetDropHighlight(True, Side, Dest, HighlightRow)
  else
    SetDropHighlight(False);
end;

function TDualPanelWindow.FinishPanelDrag(ALocalCol, ALocalRow: Integer;
  AMove: Boolean): Boolean;
var
  Dest: string;
  Side: TPanelSide;
  HighlightRow: Integer;
  Uris: TArray<string>;
  SourceUri: string;
  Kind: TPanelJobKind;
begin
  Result := FPanelDragActive;
  if not Result then
    Exit;
  Uris := Copy(FDragUris);
  CancelFileDrag;
  SetDropHighlight(False);
  if not HitTestDropTarget(ALocalCol, ALocalRow, Dest, Side, HighlightRow) then
    Exit;
  // Dropping on the folder the items came from changes nothing.
  if FPanelDragSourceSide = psLeft then
    SourceUri := ActiveTab(ActiveWorkspace.State.LeftPanel).CurrentURI
  else
    SourceUri := ActiveTab(ActiveWorkspace.State.RightPanel).CurrentURI;
  if (Side = FPanelDragSourceSide) and (HighlightRow < 0) and SameVfsUri(Dest, SourceUri) then
    Exit;
  if AMove then
    Kind := pjkMove
  else
    Kind := pjkCopy;
  BeginTransferJob(Uris, Dest, Kind, SourceUri);
  NotifyChanged;
end;

procedure TDualPanelWindow.AcceptDroppedFiles(const APaths: TArray<string>;
  const ADestDirURI: string; AMove: Boolean);
var
  Uris: TArray<string>;
  Kind: TPanelJobKind;
begin
  Uris := LocalPathsToFileUris(APaths);
  if Length(Uris) = 0 then
    Exit;
  if AMove then
    Kind := pjkMove
  else
    Kind := pjkCopy;
  BeginTransferJob(Uris, ADestDirURI, Kind);
end;

function TDualPanelWindow.AcceptExternalDrop(const APaths: TArray<string>;
  ALocalCol, ALocalRow: Integer; AMove: Boolean): Boolean;
var
  Dest: string;
  Side: TPanelSide;
  Row: Integer;
begin
  Result := False;
  if (Length(APaths) = 0) or not Visible or not HostInPanelsWorkspace or
     not CanStartOperation then
    Exit;
  if not HitTestDropTarget(ALocalCol, ALocalRow, Dest, Side, Row) then
    Dest := ActiveFolderUri;
  if (Dest = '') or (FileUriToPath(Dest) = '') then
    Exit;
  AcceptDroppedFiles(APaths, Dest, AMove);
  Result := True;
end;

procedure TDualPanelWindow.FinishOleFileDrag(AEffect: LongInt);
begin
  CancelFileDrag;
  SetDropHighlight(False);
  // Shell consumed files (move to Explorer / another app).
  if FileDragEffectIsMove(AEffect) then
    ReloadActiveRows;
  NotifyChanged;
end;

function TDualPanelWindow.HasOpenDialog: Boolean;
begin
  Result := Assigned(FDialog) and FDialog.Visible;
end;

function TDualPanelWindow.TopMenuOpen: Boolean;
begin
  Result := Assigned(FTopMenu) and FTopMenu.Active;
end;

function TDualPanelWindow.HandleMenuMouseUp(ALocalCol, ALocalRow: Integer): Boolean;
begin
  Result := Assigned(FTopMenu) and FTopMenu.HandleMouseUp(ALocalCol, ALocalRow);
  if Result then
    NotifyChanged;
end;

function TDualPanelWindow.HandleMouseMove(ALocalCol, ALocalRow: Integer): Boolean;
var
  Doc: TEditorWindow;
  Term: TTerminalWorkspaceWindow;
begin
  if FFileScrollDragging then
  begin
    FFileScrollDragging := not (HasOpenDialog or TopMenuOpen or HelpVisible or DiffViewVisible) and
      HandleFilePanelScroll(FFileScrollSide, ALocalCol, ALocalRow, True);
    Exit(True);
  end;
  if Assigned(FSaver) and FSaver.WakeByMove then
    Exit(True);
  // The countdown of a notice waits while the mouse is over it.
  if Assigned(FToast) then
    FToast.SetHovered(FToast.Contains(ALocalCol, ALocalRow));
  if DiffViewVisible then
    Exit(True);
  if HelpVisible then
    Exit(FHelp.HandleMouseMove(ALocalCol, ALocalRow));
  // Dragging through an open menu only moves its selection.
  if Assigned(FTopMenu) and FTopMenu.Active then
    Exit(FTopMenu.HandleMouseMove(ALocalCol, ALocalRow));
  if TabDragBusy(FTabDragArmed, FTabDragActive) then
    Exit(UpdateTabDrag(ALocalCol, ALocalRow));
  Result := False;
  if ActiveWorkspace.Kind = wkTerminal then
  begin
    Term := ActiveTerminal;
    if not Assigned(Term) or (ALocalRow < 2) then
      Exit;
    Exit(Term.HandleMouseMove(ALocalCol, ALocalRow - ContentTopRow));
  end;
  if ActiveWorkspace.Kind <> wkDocument then
    Exit;
  Doc := ActiveDocument;
  if not Assigned(Doc) or (ALocalRow < 2) then
    Exit;
  Result := Doc.HandleMouseMove(ALocalCol, ALocalRow - ContentTopRow);
end;

function TDualPanelWindow.HandleMouseUp: Boolean;
var
  Doc: TEditorWindow;
  Term: TTerminalWorkspaceWindow;
begin
  Result := False;
  if FFileScrollDragging then
  begin
    FFileScrollDragging := False;
    Exit(True);
  end;
  if FSaverSwallowUp then
  begin
    FSaverSwallowUp := False;
    Exit(True);
  end;
  if DiffViewVisible then
    Exit(True);
  if HelpVisible then
    Exit(FHelp.HandleMouseUp);
  if TabDragBusy(FTabDragArmed, FTabDragActive) then
  begin
    CommitTabDrag;
    Result := True;
  end;
  if FDragArmed then
  begin
    CancelFileDrag;
    Result := True;
  end;
  if ActiveWorkspace.Kind = wkTerminal then
  begin
    Term := ActiveTerminal;
    if not Assigned(Term) then
      Exit;
    Exit(Term.HandleMouseUp or Result);
  end;
  if ActiveWorkspace.Kind <> wkDocument then
    Exit;
  Doc := ActiveDocument;
  if not Assigned(Doc) then
    Exit;
  Result := Doc.HandleMouseUp or Result;
end;

end.

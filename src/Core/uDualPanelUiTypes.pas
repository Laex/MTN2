unit uDualPanelUiTypes;

{ Overlay / dialog state records used by TDualPanelWindow.
  Extracted so the main window unit can shrink without changing behaviour. }

interface

uses
  System.Classes,
  uThemeTypes, uThemeSpec, uDualPanelTypes, uVfsTypes, uDriveInfo, uFileFind,
  uDisplaySettings, uDialogHost;

type
  TDrivePopupState = record
    Visible: Boolean;
    Side: TPanelSide;
    Drives: TDriveInfoArray;
    CursorIndex: Integer;
    ScrollOffset: Integer;
    Bounds: TRectI;
  end;

  TPanelJobKind = (pjkNone, pjkCopy, pjkMove, pjkDelete, pjkPack, pjkUnpack, pjkPlugin);
  TPanelJobPhase = (pjpNone, pjpConfirm, pjpQueued, pjpRunning, pjpOverwriteAsk,
    pjpDeleteAsk, pjpIOErrorAsk, pjpError);
  TJobPresentation = (jpForeground, jpBackground);
  /// <summary>What the program does once the job queue has run dry without
  /// errors or cancels.</summary>
  TQueueAction = (qaNone, qaSleep, qaShutdown, qaClose);
  TJobOverwriteMode = (jomAsk, jomOverwrite, jomSkip);
  /// <summary>Per-file conflict answer when OverwriteMode=jomAsk. The last three
  /// before jcaCancel are rules: each conflict is decided from the two files
  /// (see ConflictRuleDecision), so they only make sense as a remembered
  /// answer.</summary>
  TJobConflictAction = (jcaOverwrite, jcaSkip, jcaRename, jcaAppend,
    jcaOverwriteNewer, jcaOverwriteDiffSize, jcaAutoRename, jcaCancel);
  /// <summary>Answer when a delete item fails (Recycle Bin / permanent).</summary>
  TJobDeleteFailAction = (jdaPermanent, jdaRetry, jdaSkip, jdaSkipAll, jdaCancel,
    jdaElevate);
  /// <summary>Answer when a copy/move transfer fails with an I/O error (not a
  /// name conflict - those go through TJobConflictAction) after the job's
  /// automatic retry budget (RetryLimit/RetryLeft) is exhausted.</summary>
  TJobIOErrorAction = (jioRetry, jioSkip, jioSkipAll, jioCancel, jioElevate, jioProceed);

  TPanelJobState = record
    AskFindChange: Boolean;
    Phase: TPanelJobPhase;
    Kind: TPanelJobKind;
    Id: Integer;
    Presentation: TJobPresentation;
    OriginSrcDirURI: string;
    OriginDstDirURI: string;
    /// <summary>When Kind=pjkDelete: True = Recycle Bin (F8), False = permanent (Shift+F8).</summary>
    DeleteToRecycleBin: Boolean;
    /// <summary>Skip remaining delete errors without prompting.</summary>
    SkipAllDeleteErrors: Boolean;
    /// <summary>The delete / I/O error prompt offers to repeat the rest of the
    /// job with administrator rights (access denied on a local path).</summary>
    AskOfferElevate: Boolean;
    /// <summary>Skip remaining copy/move I/O errors without prompting, for
    /// the rest of this job only (reset on the next BeginJob).</summary>
    SkipAllIOErrors: Boolean;
    Sources: TArray<string>;
    /// <summary>When Length=Sources, exact per-item destinations; else DestDirURI+name.</summary>
    DestURIs: TArray<string>;
    DestDirURI: string;
    OverwriteMode: TJobOverwriteMode;
    PreserveTimestamps: Boolean;
    OnlyNewer: Boolean;
    /// <summary>Copies are compared with their sources before being kept.</summary>
    VerifyCopy: Boolean;
    FollowSymlinks: Boolean;
    ExcludeMask: string;
    RetryLimit: Integer;
    RetryLeft: Integer;
    /// <summary>Sticky Ask answer for the rest of the job (None = keep asking).</summary>
    RememberedAction: TJobConflictAction;
    HasRememberedAction: Boolean;
    PendingSrcURI: string;
    PendingDstURI: string;
    PendingIndex: Integer;
    /// <summary>True when the pjpOverwriteAsk prompt is for a folder that
    /// already exists at the destination (not a real conflict - the actual
    /// per-file decisions happen inside CopyTree). Skip on this kind of
    /// prompt means "merge, don't overwrite conflicting files", not
    /// "abandon the whole subtree" - see ResolveOverwriteAsk.</summary>
    PendingBothDirs: Boolean;
    /// <summary>True when the current Copy/Move item is a symbolic link or
    /// junction that is recreated at the destination instead of copied.</summary>
    CurrentIsLink: Boolean;
    /// <summary>Error text for pjpDeleteAsk / pjpIOErrorAsk / pjpError.</summary>
    PendingErrorMessage: string;
    /// <summary>Overwrite/Append flags the failed transfer was run with, so
    /// pjpIOErrorAsk's Retry can re-run ExecuteTransfer identically.</summary>
    PendingTransferOverwrite: Boolean;
    PendingTransferAppend: Boolean;
    Index: Integer;
    /// <summary>Cumulative byte progress for the current top-level item
    /// (base + this: a recursive tree copy reports running totals across
    /// the whole tree here) - feeds the "Total" bar / Bytes counter.</summary>
    ProgressDone: Int64;
    ProgressTotal: Int64;
    /// <summary>Byte progress of just the single file currently being
    /// transferred - feeds the per-file bar. Equal to ProgressDone/Total for
    /// a plain single-file item; distinct inside a recursive tree copy.</summary>
    FileProgressDone: Int64;
    FileProgressTotal: Int64;
    /// <summary>Bytes already finished in prior items (Total = Base+ProgressDone).</summary>
    BytesDoneBase: Int64;
    /// <summary>Estimated total bytes for the job (grows as sizes are learned).</summary>
    BytesTotal: Int64;
    FilesTotal: Integer;
    /// <summary>Files finished transferring so far - counted per
    /// real file (including ones inside a recursive tree copy), not per
    /// top-level selected source. See TPanelJobController.NoteItemProgress /
    /// AdvanceJobAfterItem.</summary>
    FilesDone: Integer;
    /// <summary>Files a copy or move left out: already at the destination in
    /// Skip mode, or skipped by the user after an error.</summary>
    FilesSkipped: Integer;
    CurrentName: string;
    CurrentSrcPath: string;
    /// <summary>The VFS is reading the tree (CurrentSrcPath = the folder)
    /// before the real work reports anything.</summary>
    Scanning: Boolean;
    /// <summary>Seconds since Scanning began; ticks while nothing else
    /// reports, so the dialog shows the job is alive.</summary>
    ScanElapsedSec: Integer;
    ElapsedMs: Int64;
    TotalsReady: Boolean;
    DeletedItemsBase: Int64;
    DeletedBytesBase: Int64;
    Recycling: Boolean;
    CurrentDstPath: string;
    Message: string;
    Bounds: TRectI;
    Cancel: IJobCancelToken;
    /// <summary>On hold: a running copy waits, a queued job is not started.</summary>
    Paused: Boolean;
    /// <summary>Copy speed limit in KB per second; 0 = none.</summary>
    SpeedLimitKB: Integer;
    /// <summary>Last ask-dialog copy so a deferred / FIFO ask can reopen
    /// the same overwrite / delete / I/O prompt.</summary>
    AskPath: string;
    AskNewLine: string;
    AskExistingLine: string;
    AskHeadline: string;
    AskQuestion: string;
    AskErrorLine: string;
    AskOfferPermanent: Boolean;
    /// <summary>pjkPlugin: the user asked the job to stop and the plugin has not ended it yet.</summary>
    Stopping: Boolean;
    /// <summary>pjkPlugin: text the chip shows in place of the percentage.</summary>
    Badge: string;
    /// <summary>pjkPlugin: the job can keep its results in the panel (its dialog has a Panel button).</summary>
    CanAttach: Boolean;
  end;

  TSortMenuItem = record
    Caption: string;
    HotChar: Char;
    HotPos: Integer; // 1-based in Caption, 0 = none (MenuResolveMnemonic)
    Shortcut: string;
    Column: TPanelSortColumn;
    /// <summary>The plugin column of an item with Column = pscPlugin.</summary>
    PluginId: string;
    /// <summary>The "use sort priority" switch instead of a column.</summary>
    Toggle: Boolean;
    /// <summary>A horizontal rule: drawn, never selected.</summary>
    Separator: Boolean;
  end;

  /// <summary>What a row of the Column modes menu does.</summary>
  TColumnModeMenuAction = (cmaMode, cmaSettings);

  TColumnModeMenuItem = record
    Action: TColumnModeMenuAction;
    Caption: string;
    HotChar: Char;
    HotPos: Integer; // 1-based in Caption, 0 = none (MenuResolveMnemonic)
    Shortcut: string;
    Mode: TPanelColumnMode;
    /// <summary>Not empty: this row applies the saved column set of that name.</summary>
    SetName: string;
  end;

  TStubKind = (skNone, skShellInfo);
  THostDialogKind = (hdkNone, hdkMkDir, hdkNewFile, hdkRename, hdkCopyInPlace, hdkJobConfirm,
    hdkSearch,
    hdkHelp, hdkSelectMask, hdkUnselectMask, hdkOverwriteAsk, hdkOverwriteRename,
    hdkDeleteError, hdkFolderHistory, hdkDirSync, hdkTerminalProfile,
    hdkConsoleProfile, hdkTerminalEnv, hdkCmdHistory, hdkFileHistory, hdkCommandPalette,
    hdkFolderHotlist, hdkFolderHotlistAdd, hdkFolderHotlistRename, hdkCreateLink, hdkEditLink,
    hdkCompareResult, hdkColorCoding, hdkColorCodingEdit, hdkColorPicker, hdkHostColorPicker, hdkTheme,
    hdkThemeNew, hdkThemeName, hdkThemeDelete, hdkThemeEditor, hdkThemeItems,
    hdkThemeColors, hdkThemeText, hdkThemeChoice, hdkThemePicker,
    hdkColumnsConfig, hdkMaskGroups, hdkDisplay, hdkInterface, hdkArchivePassword, hdkTmpSaveList,
    hdkWorkspaceLibrary, hdkWorkspaceSave, hdkWorkspaceRename, hdkWorkspaceConfirm,
    hdkSetAttributes,
    hdkSshConnections, hdkSshConnectionEdit, hdkSshConnectionConfirm,
    hdkAssociations, hdkAssociationEdit, hdkAssociationConfirm,
    hdkUserMenuEdit, hdkUserMenuConfirm, hdkUserMenuPrompt,
    hdkKeymap, hdkKeymapEdit, hdkIOError, hdkJobList, hdkJobProgress, hdkStopConfirm,
    hdkWorkspaceTabRename, hdkExternalTools, hdkMarkdownColors, hdkMarkdownImport, hdkMarkdownPicker,
    hdkCompareOptions, hdkDatePicker,
    hdkFindPipeline, hdkPanelFilter, hdkConsoleSave,
    hdkSettingsExport, hdkSettingsImport, hdkConfigLocation,
    // The Plugins list (Options > Plugins): switch plugins on and off.
    hdkPluginList, hdkPluginInfo, hdkPluginPerms,
    // Opened by the form (updater) via TDualPanelWindow.ShowHostDialog; the
    // command goes back to the opener's callback.
    hdkHost);

  /// <summary>Dialog-field values DialogCommand reads unconditionally before
  /// dispatching on FDialogKind - see DispatchDialogCommand. Each field is
  /// only meaningful to the branches that use it.</summary>
  TDialogCommandFields = record
    Name, Mask, Containing, HexText, DestPath, ExcludeMask, Password: string;
    ExistingIdx, RetryIdx, PackTypeIdx, PackLevelIdx: Integer;
    PreserveTs, OnlyNewer, VerifyCopy, FollowSymlinks, UseExclude, DryRun, Remember,
      Subdirs, CaseSens, WholeWords, SearchFolders, UseRegex, SyncTwoWay,
      SyncByContent, EncryptNames, SearchArchives, SearchSelected: Boolean;
    /// <summary>Code page of the Find dialog: 0 detects it per file, n is
    /// item n - 1 of TextEncodingListItems.</summary>
    SearchEncodingIdx: Integer;
    Area: TFindArea;
    Filters: TFindFilterText;
  end;

  TSearchPhase = (spNone, spDialog, spRunning, spResults);

  TSearchState = record
    Phase: TSearchPhase;
    Mask: string;
    ContainingText: string;
    SelectedNames: TArray<string>;
    Subdirs: Boolean;
    CaseSensitive: Boolean;
    WholeWords: Boolean;
    SearchFolders: Boolean;
    UseRegex: Boolean;
    SearchArchives: Boolean;
    /// <summary>Let search plugins (Everything, ripgrep) serve the search; False
    /// always uses the built-in walk.</summary>
    UsePlugins: Boolean;
    /// <summary>Plugin id of the provider the user chose for listing the files; '' = the
    /// best one.</summary>
    Engine: string;
    /// <summary>Let search plugins look for the text; False always uses the built-in code.</summary>
    ContentUsePlugins: Boolean;
    /// <summary>Plugin id of the provider the user chose for looking for the text; '' =
    /// the best one.</summary>
    ContentEngine: string;
    /// <summary>0 = detect the code page of each file, n = item n - 1 of
    /// TextEncodingListItems.</summary>
    EncodingIdx: Integer;
    HexText: string;
    /// <summary>The bytes were typed in the hex field: they are searched
    /// instead of the text.</summary>
    HexMode: Boolean;
    Area: TFindArea;
    Filters: TFindFilterText;
    FocusField: Integer; // legacy
    RootPath: string;
    Results: TArray<TFindHit>;
    Cursor: Integer;
    Scroll: Integer;
    FoundCount: Integer;
    CurrentDir: string;
    Message: string;
    Bounds: TRectI;
    Cancel: IJobCancelToken;
  end;

  TOpenViewerEvent = procedure(const AURI: string) of object;
  TOpenEditorEvent = procedure(const AURI: string) of object;
  /// <summary>Alt+Enter: TMainForm shows the OS Properties window (it owns
  /// the native window handle the shell call needs).</summary>
  TShowPropertiesEvent = procedure(const APaths: TArray<string>) of object;
  /// <summary>Windows context menu for APaths, anchored at a Dual Panel
  /// local cell (the cursor row).</summary>
  /// <summary>Enter on a local file: True when the host ran it as a console
  /// program (uConsoleLaunch); False leaves it to the Windows shell. AWhere
  /// overrides the place the program runs in.</summary>
  TLaunchPlacement = (lpDefault, lpBackground, lpPanelTerminal);
  TLaunchConsoleFileEvent = function(const APath: string;
    AWhere: TLaunchPlacement): Boolean of object;
  TShellContextMenuEvent = procedure(const APaths: TArray<string>;
    ALocalCol, ALocalRow: Integer) of object;
  TRunCommandEvent = procedure(const ACommand, AWorkingDir: string) of object;
  TShellCwdSyncEvent = procedure(const APath: string) of object;
  /// <summary>Local folders about to be deleted or moved: a shell standing in
  /// one of them (or below it) has to step out first. True = the shell was
  /// sent out and needs a moment to get there.</summary>
  TShellReleaseDirsEvent = function(const APaths: TArray<string>): Boolean of object;
  /// <summary>Writes the background console's scrollback to APath; AError says
  /// why not (or that there is no console yet).</summary>
  TSaveConsoleOutputEvent = function(const APath: string;
    out AError: string): Boolean of object;
  /// <summary>Writes (export) or reads (import) the settings zip at APath.</summary>
  TSettingsFileEvent = function(const APath: string;
    out AError: string): Boolean of object;
  /// <summary>Writes the current settings and session to their files; AError
  /// says why not.</summary>
  TSaveSettingsEvent = function(out AError: string): Boolean of object;
  /// <summary>Moves the settings to the other place (standard folder or the
  /// program's own); ALeftover counts the originals that could not be deleted.</summary>
  TSwitchConfigModeEvent = function(out ALeftover: Integer;
    out AError: string): Boolean of object;
  TOpenTerminalEvent = procedure(const AProfileId, ACwd: string) of object;
  /// <summary>Background console dialog: TMainForm switches the persistent
  /// Ctrl+O console to this profile.</summary>
  TSetConsoleProfileEvent = procedure(const AProfileId: string) of object;
  TGetConsoleProfileEvent = function: string of object;
  /// <summary>Background console dialog: start the shell in FormCreate
  /// (True) or on the first Ctrl+O / command-line command (False).</summary>
  TGetConsoleStartOnLaunchEvent = function: Boolean of object;
  TSetConsoleStartOnLaunchEvent = procedure(AValue: Boolean) of object;
  TQuitRequestEvent = TNotifyEvent;
  /// <summary>Theme dialog reports the uThemeRegistry id the user
  /// picked / TMainForm reports which one is currently active.</summary>
  TThemeSelectEvent = procedure(const AThemeId: string) of object;
  /// <summary>The theme editor shows a theme being edited without selecting it.</summary>
  TThemePreviewEvent = procedure(const ASpec: TThemeSpec) of object;
  TGetThemeIdEvent = function: string of object;
  TDisplaySettingsEvent = procedure(const ASettings: TDisplaySettings) of object;
  TGetDisplaySettingsEvent = function: TDisplaySettings of object;

/// <summary>Snapshot of the dual-panel dialog fields DialogCommand reads
/// before dispatch. Missing controls yield empty / false / -1 defaults from
/// TDialogHost getters.</summary>
function ReadDialogCommandFields(ADialog: TDialogHost): TDialogCommandFields;

implementation

uses
  System.SysUtils;

function ReadDialogCommandFields(ADialog: TDialogHost): TDialogCommandFields;
begin
  Result := Default(TDialogCommandFields);
  if not Assigned(ADialog) then
    Exit;
  Result.Name := ADialog.GetInputValue('name');
  Result.Password := ADialog.GetInputValue('password');
  Result.Mask := ADialog.GetInputValue('search_mask');
  Result.Containing := ADialog.GetInputValue('search_text');
  Result.DestPath := ADialog.GetInputValue('job_dest');
  Result.ExistingIdx := ADialog.GetListSelectedIndex('job_existing');
  Result.RetryIdx := ADialog.GetListSelectedIndex('job_retry');
  Result.PackTypeIdx := ADialog.GetListSelectedIndex('pack_type');
  Result.PackLevelIdx := ADialog.GetListSelectedIndex('pack_level');
  Result.EncryptNames := ADialog.GetCheckbox('pack_encrypt_names');
  Result.PreserveTs := ADialog.GetCheckbox('job_timestamps');
  Result.OnlyNewer := ADialog.GetCheckbox('job_only_newer');
  Result.VerifyCopy := ADialog.GetCheckbox('job_verify');
  Result.FollowSymlinks := ADialog.GetCheckbox('job_symlinks');
  Result.UseExclude := ADialog.GetCheckbox('job_filter');
  Result.ExcludeMask := ADialog.GetInputValue('job_exclude');
  Result.DryRun := ADialog.GetCheckbox('dry_run');
  Result.Remember := ADialog.GetCheckbox('remember');
  Result.SearchSelected := ADialog.GetCheckbox('search_selected');
  var Scope := ADialog.GetListSelectedIndex('search_scope');
  if (Scope >= 0) and (Scope <= Ord(High(TFindScope))) then
    Result.Area.Scope := TFindScope(Scope);
  Result.Area.Paths := ADialog.GetInputValue('search_paths');
  Result.Area.ExcludeDirs := ADialog.GetInputValue('exclude_dirs');
  Result.Area.Depth := ADialog.GetInputValue('max_depth');
  Result.Area.Inverse := ADialog.GetCheckbox('search_inverse');
  Result.Subdirs := ADialog.GetCheckbox('search_subdirs');
  Result.CaseSens := ADialog.GetCheckbox('search_case');
  Result.WholeWords := ADialog.GetCheckbox('search_words');
  Result.SearchFolders := ADialog.GetCheckbox('search_folders');
  Result.UseRegex := ADialog.GetCheckbox('search_regex');
  Result.SearchArchives := ADialog.GetCheckbox('search_archives');
  Result.SearchEncodingIdx := ADialog.GetListSelectedIndex('search_encoding');
  Result.HexText := ADialog.GetInputValue('search_hex');
  Result.Filters.SizeMin := ADialog.GetInputValue('filter_size_min');
  Result.Filters.SizeMax := ADialog.GetInputValue('filter_size_max');
  Result.Filters.DateFrom := ADialog.GetInputValue('filter_date_from');
  Result.Filters.DateTo := ADialog.GetInputValue('filter_date_to');
  Result.Filters.AttrReadOnly := TFindAttrState(ADialog.GetCheckboxState('filter_attr_ro'));
  Result.Filters.AttrHidden := TFindAttrState(ADialog.GetCheckboxState('filter_attr_hidden'));
  Result.Filters.AttrSystem := TFindAttrState(ADialog.GetCheckboxState('filter_attr_system'));
  Result.Filters.AttrArchive := TFindAttrState(ADialog.GetCheckboxState('filter_attr_archive'));
  Result.SyncTwoWay := SameText(ADialog.GetRadio('sync_mode'), 'twoway');
  Result.SyncByContent := SameText(ADialog.GetRadio('compare_by'), 'bycontent');
end;

end.

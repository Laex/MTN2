unit uDualPanelTopMenu;

{ TUI top-menu action table extracted from TDualPanelWindow.ExecuteTopMenuAction.
  Reuses TDualPanelKeymapHost so BindKeymapHost stays the single sink. }

interface

uses
  System.SysUtils, System.Classes,
  uDualPanelInput, uTopMenuBar, uDualPanelTypes, uDualPanelUiTypes;

type
  TTopMenuEnableContext = record
    Kind: TWorkspaceKind;
    DocReady: Boolean;
    CanEdit: Boolean;
    TextMode: Boolean;
    HexBinaryLocked: Boolean;
    CanUndo: Boolean;
    CanRedo: Boolean;
    CmdFocused: Boolean;
    /// <summary>"files" or "plugin" (uPluginContext) for the active panel.</summary>
    Panel: string;
    /// <summary>The active panel shows the Recycle Bin.</summary>
    InRecycleBin: Boolean;
    /// <summary>True for an F-key slot the plugin of the panel folder blanked
    /// (PluginChrome.IsSchemeKeyDisabled); nil = none blanked.</summary>
    SlotBlanked: TFunc<Word, TShiftState, Boolean>;
  end;

function DispatchTopMenuAction(const AHost: TDualPanelKeymapHost;
  AAction: TTopMenuAction): Boolean;
function TopMenuActionEnabled(AAction: TTopMenuAction;
  const ACtx: TTopMenuEnableContext): Boolean;

/// <summary>Whether the item belongs in the menu for the kind of panel: actions on
/// files of a disk are left out of plugin lists, Restore is shown only in the
/// Recycle Bin. A state that comes and goes greys an item instead
/// (TopMenuActionEnabled), so the menu keeps its shape for one kind of panel.</summary>
function TopMenuActionVisible(AAction: TTopMenuAction;
  const ACtx: TTopMenuEnableContext): Boolean;

/// <summary>The F-key slot of a Files item (View F3 ... Delete F8, with their Shift
/// forms); False for an item without one.</summary>
function TopMenuActionSlot(AAction: TTopMenuAction; out AKey: Word;
  out AShift: TShiftState): Boolean;

implementation

uses
  System.UITypes,
  uCommandRegistry, uPluginContext;

procedure CallProc(const AProc: TKeymapProc);
begin
  if Assigned(AProc) then
    AProc();
end;

procedure CallSide(const AProc: TKeymapSideProc; ASide: TPanelSide);
begin
  if Assigned(AProc) then
    AProc(ASide);
end;

procedure CallBool(const AProc: TKeymapBoolProc; AValue: Boolean);
begin
  if Assigned(AProc) then
    AProc(AValue);
end;

procedure CallJob(const AProc: TKeymapJobProc; AKind: TPanelJobKind;
  ADeleteToRecycleBin: Boolean);
begin
  if Assigned(AProc) then
    AProc(AKind, ADeleteToRecycleBin);
end;

procedure ActivateThen(const AHost: TDualPanelKeymapHost; ASide: TPanelSide;
  const AThen: TKeymapProc);
begin
  CallSide(AHost.ActivateSide, ASide);
  CallProc(AThen);
end;

function DispatchTopMenuAction(const AHost: TDualPanelKeymapHost;
  AAction: TTopMenuAction): Boolean;
begin
  Result := True;
  // Plugin hooks on built-in commands run before the menu runs the command.
  // Calculate size shares View's keymap action only for the shortcut it shows,
  // so a View hook must not swallow it.
  if (AAction <> tmaNone) and (AAction <> tmaFileCalcSize) and
     InterceptKeymapAction(TopMenuKeymapAction(AAction), 'menu') then
    Exit;
  case AAction of
    tmaNone:
      Result := False;

    tmaLeftDrive: CallSide(AHost.ToggleDrivePopup, psLeft);
    tmaLeftSort: ActivateThen(AHost, psLeft, AHost.OpenSortMenu);
    tmaLeftColumnModes: ActivateThen(AHost, psLeft, AHost.OpenColumnModeMenu);
    tmaLeftInfo: ActivateThen(AHost, psLeft, AHost.ToggleAdjacentInfoPanel);
    tmaLeftNewTab: ActivateThen(AHost, psLeft, AHost.NewPanelTab);
    tmaLeftCloseTab: CallSide(AHost.ClosePanelTabOnSide, psLeft);
    tmaLeftShowHidden: CallSide(AHost.ToggleShowHidden, psLeft);
    tmaLeftToggle: CallSide(AHost.TogglePanelVisible, psLeft);

    tmaRightDrive: CallSide(AHost.ToggleDrivePopup, psRight);
    tmaRightSort: ActivateThen(AHost, psRight, AHost.OpenSortMenu);
    tmaRightColumnModes: ActivateThen(AHost, psRight, AHost.OpenColumnModeMenu);
    tmaRightInfo: ActivateThen(AHost, psRight, AHost.ToggleAdjacentInfoPanel);
    tmaRightNewTab: ActivateThen(AHost, psRight, AHost.NewPanelTab);
    tmaRightCloseTab: CallSide(AHost.ClosePanelTabOnSide, psRight);
    tmaRightShowHidden: CallSide(AHost.ToggleShowHidden, psRight);
    tmaRightToggle: CallSide(AHost.TogglePanelVisible, psRight);

    tmaFileView: CallBool(AHost.OpenViewOrEdit, False);
    tmaFileEdit: CallBool(AHost.OpenViewOrEdit, True);
    tmaFileExternalView: CallProc(AHost.ExternalView);
    tmaFileExternalEdit: CallProc(AHost.ExternalEdit);
    tmaFileCopy: CallJob(AHost.BeginJob, pjkCopy, True);
    tmaFileMove: CallJob(AHost.BeginJob, pjkMove, True);
    tmaFileRename: CallProc(AHost.BeginRename);
    tmaFileMkDir: CallProc(AHost.BeginMkDir);
    tmaFileCreateLink: CallProc(AHost.BeginCreateLink);
    tmaFileEditLink: CallProc(AHost.BeginEditLink);
    tmaFileLinksRelative: CallProc(AHost.LinksRelative);
    tmaFileLinksAbsolute: CallProc(AHost.LinksAbsolute);
    tmaFileSetAttributes: CallProc(AHost.BeginSetAttributes);
    tmaFileProperties: CallProc(AHost.ShowProperties);
    tmaFileShellMenu: CallProc(AHost.ShellContextMenu);
    tmaFileCompare: CallProc(AHost.BeginCompareFiles);
    tmaFileRestore: CallProc(AHost.RestoreCursorItemFromRecycleBin);
    tmaFileDelete: CallJob(AHost.BeginJob, pjkDelete, True);
    tmaFileWipe: CallProc(AHost.BeginDeleteCursor);
    tmaFilePack: CallProc(AHost.BeginPackZip);
    tmaFileUnpack: CallProc(AHost.BeginUnpackZip);
    tmaFileJobList: CallProc(AHost.OpenJobList);
    tmaFileSelectMask: CallBool(AHost.BeginSelectByMask, False);
    tmaFileUnselectMask: CallBool(AHost.BeginSelectByMask, True);
    tmaFileSelectByExt: CallBool(AHost.ApplySelectByExtension, False);
    tmaFileUnselectByExt: CallBool(AHost.ApplySelectByExtension, True);
    tmaFileSelectAll: CallProc(AHost.SelectAllActive);
    tmaFileUnselectAll: CallProc(AHost.UnselectAllActive);
    tmaFileRestoreSelection: CallProc(AHost.RestoreSelection);
    tmaCmdTogglePassivePanel:
      if AHost.ActiveSide() = psLeft then
        AHost.TogglePanelVisible(psRight)
      else
        AHost.TogglePanelVisible(psLeft);
    tmaFileInvertSelect: CallProc(AHost.InvertSelectionActive);
    tmaFileCalcSize: CallProc(AHost.CalculateFolderSize);
    tmaFileCopyPath: CallProc(AHost.CopyFullPathToClipboard);
    tmaFileCopyName: CallProc(AHost.CopyItemNameToClipboard);
    tmaFileRunDetached: CallProc(AHost.RunDetached);
    tmaFileRunInBackground: CallProc(AHost.RunInBackground);
    tmaFileRunInNewTab: CallProc(AHost.RunInNewTab);
    tmaFileNew: CallProc(AHost.BeginNewFile);
    tmaCmdQuickView: CallProc(AHost.ToggleQuickView);

    tmaCmdFind: CallProc(AHost.OpenSearchDialog);
    tmaCmdDirSync: CallProc(AHost.OpenDirSync);
    tmaCmdCompareFolders: CallProc(AHost.CompareFolders);
    tmaCmdJobList: CallProc(AHost.OpenJobList);
    tmaCmdUserMenu: CallProc(AHost.OpenUserMenu);
    tmaCmdHistoryBack: CallProc(AHost.HistoryBack);
    tmaCmdHistoryForward: CallProc(AHost.HistoryForward);
    tmaCmdDriveRoot: CallProc(AHost.NavigateActiveToDriveRoot);
    tmaCmdRefresh: CallProc(AHost.RefreshActive);
    tmaCmdSwapPanels: CallProc(AHost.SwapPanels);
    tmaCmdEqualPanelWidths: CallProc(AHost.EqualPanelWidths);
    tmaCmdSplitLeft: CallProc(AHost.SplitLeft);
    tmaCmdSplitRight: CallProc(AHost.SplitRight);
    tmaCmdEqualizeOther: CallProc(AHost.EqualizeOtherPanelToActive);
    tmaCmdEqualizeActive: CallProc(AHost.EqualizeActivePanelFromOther);
    tmaCmdReopenTab: CallProc(AHost.ReopenTab);
    tmaCmdClosedTabs: CallProc(AHost.ClosedTabs);
    tmaCmdClearClosedTabs: CallProc(AHost.ClearClosedTabs);
    tmaCmdDuplicateTab: CallProc(AHost.DuplicateTab);
    tmaCmdNamePanelTab: CallProc(AHost.NamePanelTab);
    tmaCmdResetPanelTabName: CallProc(AHost.ResetPanelTabName);
    tmaCmdColorPanelTab: CallProc(AHost.ColorPanelTab);
    tmaCmdPairedFolders: CallProc(AHost.TogglePairedFolders);
    tmaCmdGroupBy: CallProc(AHost.CycleGroupBy);
    tmaCmdInsertName: CallBool(AHost.InsertPanelItemToCmdLine, False);
    tmaCmdInsertPath: CallBool(AHost.InsertPanelItemToCmdLine, True);
    tmaCmdFocusCmdLine: CallProc(AHost.FocusCommandLine);
    tmaCmdConsoleToggle: CallProc(AHost.ToggleConsole);
    tmaCmdNewTerminal: CallProc(AHost.OpenTerminalProfileDialog);
    tmaCmdConsoleProfile: CallProc(AHost.OpenConsoleProfileDialog);
    tmaCmdSyncConsoleDir: CallProc(AHost.SyncConsoleDirNow);
    tmaCmdFolderHistory: CallProc(AHost.OpenFolderHistoryDialog);
    tmaCmdFolderFrecent: CallProc(AHost.OpenFolderFrecentDialog);
    tmaCmdFileHistory: CallProc(AHost.OpenFileHistoryDialog);
    tmaCmdCmdHistory: CallProc(AHost.OpenCmdHistoryDialog);
    tmaCmdFolderHotlist: CallProc(AHost.OpenFolderHotlistDialog);
    tmaCmdFolderHotlistAdd: CallProc(AHost.BeginFolderHotlistAdd);
    tmaCmdWorkspaceLibrary: CallProc(AHost.OpenWorkspaceLibraryDialog);
    tmaCmdWorkspaceSave: CallProc(AHost.BeginWorkspaceLibrarySave);
    tmaCmdFindToWorkspace: CallProc(AHost.FindToWorkspace);
    tmaCmdSshConnections: CallProc(AHost.OpenSshConnectionsDialog);
    tmaCmdAssociations: CallProc(AHost.OpenUserAssociationsDialog);
    tmaCmdBranchView: CallProc(AHost.BeginBranchView);
    tmaCmdLiveFilter: CallProc(AHost.OpenPanelFilter);
    tmaCmdRecycleBin: CallProc(AHost.NavigateToRecycleBin);
    tmaCmdNextTab: CallProc(AHost.NextWorkspace);

    tmaEditCopy: CallProc(AHost.EditCopy);
    tmaEditCut: CallProc(AHost.EditCut);
    tmaEditPaste: CallProc(AHost.EditPaste);
    tmaEditGotoLine: CallProc(AHost.EditGotoLine);
    tmaEditFind: CallProc(AHost.EditFind);
    tmaEditFindReplace: CallProc(AHost.EditFindReplace);
    tmaEditEncoding: CallProc(AHost.EditEncoding);
    tmaEditUndo: CallProc(AHost.EditUndo);
    tmaEditRedo: CallProc(AHost.EditRedo);
    tmaEditToggleMarks: CallProc(AHost.EditToggleMarks);
    tmaEditHexToggle: CallProc(AHost.EditHexToggle);
    tmaEditSortLines: CallProc(AHost.EditSortLines);
    tmaEditSortLinesDesc: CallProc(AHost.EditSortLinesDesc);
    tmaEditUniqueLines: CallProc(AHost.EditUniqueLines);
    tmaEditReflow: CallProc(AHost.EditReflow);
    tmaEditShiftRight: CallProc(AHost.EditShiftRight);
    tmaEditShiftLeft: CallProc(AHost.EditShiftLeft);
    tmaEditBookmarkToggle: CallProc(AHost.EditBookmarkToggle);
    tmaEditBookmarkNext: CallProc(AHost.EditBookmarkNext);
    tmaEditBookmarkPrev: CallProc(AHost.EditBookmarkPrev);
    tmaEditBookmarkList: CallProc(AHost.EditBookmarkList);
    tmaEditAutoIndent: CallProc(AHost.EditAutoIndent);
    tmaEditChangeCase: CallProc(AHost.EditChangeCase);
    tmaEditAlignLeft: CallProc(AHost.EditAlignLeft);
    tmaEditAlignCenter: CallProc(AHost.EditAlignCenter);
    tmaEditAlignRight: CallProc(AHost.EditAlignRight);
    tmaEditSoftWrap: CallProc(AHost.EditSoftWrap);
    tmaEditAutoWrap: CallProc(AHost.EditAutoWrap);
    tmaEditIncSearch: CallProc(AHost.EditIncSearch);
    tmaEditDrawLines: CallProc(AHost.EditDrawLines);

    tmaOptReloadKeymap: CallProc(AHost.ReloadKeymapProfile);
    tmaOptShowPlugins: CallProc(AHost.OpenPluginListDialog);
    tmaOptColorCoding: CallProc(AHost.OpenColorCodingDialog);
    tmaOptKeymap: CallProc(AHost.OpenKeymapDialog);
    tmaOptTheme: CallProc(AHost.OpenThemeDialog);
    tmaOptColumnsConfig: CallProc(AHost.OpenColumnsConfigDialog);
    tmaOptMaskGroups: CallProc(AHost.OpenMaskGroupsDialog);
    tmaOptDisplay: CallProc(AHost.OpenDisplayDialog);
    tmaOptInterface: CallProc(AHost.OpenInterfaceDialog);
    tmaOptExternalTools: CallProc(AHost.OpenExternalToolsDialog);
    tmaOptConsoleOptions: CallProc(AHost.OpenConsoleOptionsDialog);
    tmaOptEnvironment: CallProc(AHost.OpenEnvironmentProfiles);
    tmaOptSaveSettings: CallProc(AHost.SaveSettings);
    tmaOptExportSettings: CallProc(AHost.BeginExportSettings);
    tmaOptImportSettings: CallProc(AHost.BeginImportSettings);
    tmaOptNamedProfile: CallProc(AHost.NamedProfile);
    tmaOptConfigLocation: CallProc(AHost.BeginConfigLocation);
    tmaCmdSaveConsoleOutput: CallProc(AHost.BeginSaveConsoleOutput);
    tmaCmdClearConsole: CallProc(AHost.ClearConsoleBuffer);
    tmaOptMarkdownColors: CallProc(AHost.OpenMarkdownColorsDialog);
    tmaOptZoomIn, tmaOptZoomOut, tmaOptResetZoom: ;
    tmaOptRestoreHiddenDialogs: CallProc(AHost.RestoreHiddenDialogs);
    tmaOptToggleMouse:
      if Assigned(GToggleMouseCapture) then
        GToggleMouseCapture();

    tmaCmdPalette: CallProc(AHost.OpenCommandPalette);
    tmaHelpContents: CallProc(AHost.OpenHelp);
    tmaHelpFeatures: CallProc(AHost.OpenFeatures);
    tmaHelpAbout: CallProc(AHost.OpenAboutDialog);
    tmaHelpUpdates: CallProc(AHost.OpenUpdates);
    tmaQuit: CallProc(AHost.RequestQuit);
  else
    Result := False;
  end;
end;

function TopMenuActionEnabled(AAction: TTopMenuAction;
  const ACtx: TTopMenuEnableContext): Boolean;
var
  Key: Word;
  Shift: TShiftState;
begin
  // An open editor or viewer leaves only the Edit menu usable.
  if (ACtx.Kind = wkDocument) and not (AAction in [tmaEditCopy..tmaEditDrawLines]) then
    Exit(False);

  case AAction of
    tmaNone:
      Exit(False);

    tmaHelpContents, tmaHelpFeatures, tmaHelpAbout, tmaHelpUpdates, tmaQuit, tmaCmdPalette,
    tmaOptReloadKeymap, tmaOptShowPlugins, tmaOptColorCoding, tmaOptKeymap,
    tmaOptTheme,
    tmaOptColumnsConfig, tmaOptMaskGroups, tmaOptDisplay, tmaOptInterface, tmaOptExternalTools, tmaOptConsoleOptions, tmaOptEnvironment, tmaOptMarkdownColors, tmaOptZoomIn, tmaOptZoomOut, tmaOptResetZoom,
    tmaOptRestoreHiddenDialogs,
    tmaCmdNextTab, tmaCmdNewTerminal, tmaCmdConsoleToggle, tmaCmdConsoleProfile,
    tmaCmdSaveConsoleOutput, tmaCmdClearConsole,
    tmaOptSaveSettings, tmaOptExportSettings, tmaOptImportSettings, tmaOptNamedProfile, tmaOptConfigLocation:
      Exit(True);

    tmaOptToggleMouse:
      Exit(Assigned(GToggleMouseCapture));

    tmaEditCopy:
      Exit(ACtx.CmdFocused or
        ((ACtx.Kind = wkDocument) and ACtx.DocReady) or
        (ACtx.Kind = wkPanels));
    tmaEditCut, tmaEditPaste:
      Exit(ACtx.CmdFocused or
        ((ACtx.Kind = wkDocument) and ACtx.DocReady and ACtx.CanEdit) or
        (ACtx.Kind = wkPanels));
    tmaEditGotoLine, tmaEditFind, tmaEditEncoding:
      Exit((ACtx.Kind = wkDocument) and ACtx.DocReady);
    tmaEditFindReplace:
      Exit((ACtx.Kind = wkDocument) and ACtx.DocReady and ACtx.CanEdit);
    tmaEditUndo:
      Exit((ACtx.Kind = wkDocument) and ACtx.DocReady and ACtx.CanUndo);
    tmaEditRedo:
      Exit((ACtx.Kind = wkDocument) and ACtx.DocReady and ACtx.CanRedo);
    tmaEditSoftWrap:
      Exit((ACtx.Kind = wkDocument) and ACtx.DocReady and ACtx.TextMode and ACtx.CanEdit);
    tmaEditToggleMarks:
      Exit((ACtx.Kind = wkDocument) and ACtx.DocReady and ACtx.TextMode);
    tmaEditHexToggle, tmaEditBookmarkToggle, tmaEditBookmarkNext,
    tmaEditBookmarkPrev, tmaEditBookmarkList, tmaEditAutoIndent, tmaEditIncSearch:
      Exit((ACtx.Kind = wkDocument) and ACtx.DocReady);
    // The line commands change the text: only an editor can take them.
    tmaEditSortLines, tmaEditSortLinesDesc, tmaEditUniqueLines, tmaEditReflow,
    tmaEditShiftRight, tmaEditShiftLeft, tmaEditChangeCase, tmaEditAlignLeft,
    tmaEditAlignCenter, tmaEditAlignRight, tmaEditAutoWrap, tmaEditDrawLines:
      Exit((ACtx.Kind = wkDocument) and ACtx.DocReady and ACtx.CanEdit);
  else
    // Left / Right / Files / remaining Commands need a file list.
    Result := ACtx.Kind = wkPanels;
  end;
  // A Files item stays where it is but greys out where the plugin of the panel
  // blanked its F-key, so the menu agrees with the F-key bar.
  if Result and Assigned(ACtx.SlotBlanked) and TopMenuActionSlot(AAction, Key, Shift) and
     ACtx.SlotBlanked(Key, Shift) then
    Result := False;
end;

function TopMenuActionSlot(AAction: TTopMenuAction; out AKey: Word;
  out AShift: TShiftState): Boolean;
begin
  AShift := [];
  case AAction of
    tmaFileView: AKey := vkF3;
    tmaFileEdit: AKey := vkF4;
    tmaFileNew: begin AKey := vkF4; AShift := [ssShift]; end;
    tmaFileCopy: AKey := vkF5;
    tmaFileMove: AKey := vkF6;
    tmaFileRename: begin AKey := vkF6; AShift := [ssShift]; end;
    tmaFileMkDir: AKey := vkF7;
    tmaFileDelete: AKey := vkF8;
    tmaFileWipe: begin AKey := vkF8; AShift := [ssShift]; end;
  else
    AKey := 0;
    Exit(False);
  end;
  Result := True;
end;

function TopMenuActionVisible(AAction: TTopMenuAction;
  const ACtx: TTopMenuEnableContext): Boolean;
begin
  if ACtx.Kind <> wkPanels then
    Exit(True);
  if AAction = tmaFileRestore then
    Exit(ACtx.InRecycleBin);
  if ACtx.Panel <> cPluginPanelPlugin then
    Exit(True);
  // These work on files of a disk; a plugin list has nothing for them.
  Result := not (AAction in [tmaFileExternalView, tmaFileExternalEdit, tmaFileCreateLink,
    tmaFileEditLink, tmaFileLinksRelative, tmaFileLinksAbsolute,
    tmaFileSetAttributes, tmaFileProperties, tmaFileShellMenu, tmaFileCompare,
    tmaFilePack, tmaFileUnpack, tmaFileRunDetached, tmaFileRunInBackground,
    tmaFileRunInNewTab]);
end;

end.

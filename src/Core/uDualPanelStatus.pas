unit uDualPanelStatus;

{ Status-line segment formatters and status-row paint extracted from
  TDualPanelWindow so chrome strings can be tested without the host. }

interface

uses
  System.SysUtils, System.UITypes,
  uFunctionBar, uDualPanelUiTypes, uDualPanelTypes, uThemeTypes, uTerminalTypes,
  uStatusSegments, uPluginChrome, uWindowChrome;

type
  TFreeSpaceCache = record
  private
    FRoot: string;
    FDirty: Boolean;
    FGeneration: Cardinal;
  public
    Line: string;
    UsedPermille: Integer;
    procedure Invalidate;
    function BeginQuery(const ARoot: string; out AGeneration: Cardinal): Boolean;
    property Generation: Cardinal read FGeneration;
  end;

  TCompactPluginLayout = record
    StartCol: Integer;
    Runs: TStatusSpans;
    SegmentIndexes: TArray<Integer>;
    function RunAt(ACol: Integer): Integer;
  end;

  TPanelChromeStatus = record
    Path: string;
    JobTitle: string;
    JobMessage: string;
    JobCurrent: string;
    SearchMask: string;
    SearchDir: string;
    SearchFound: Integer;
    SearchResultCount: Integer;
    StubText: string;
    StubDetail: string;
    DialogKind: THostDialogKind;
  end;

  TChromeOverlayState = record
    DialogVisible: Boolean;
    DialogKind: THostDialogKind;
    DialogChrome: TFunctionBarContext;
    DrivePopupVisible: Boolean;
    FolderTreeVisible: Boolean;
    UserMenuVisible: Boolean;
    SortMenuVisible: Boolean;
    ColumnModeMenuVisible: Boolean;
    JobPhase: TPanelJobPhase;
    JobPresentation: TJobPresentation;
    JobShowsOverlay: Boolean;
    SearchPhase: TSearchPhase;
    StubVisible: Boolean;
    ConsoleMode: Boolean;
    WorkspaceKind: TWorkspaceKind;
    CurrentURI: string;
  end;

function ResolveChromeContext(const AState: TChromeOverlayState): TFunctionBarContext;
function FormatPanelPosText(ACount, ACursorIndex: Integer): string;
function TruncateStatusPath(const APath: string; AMaxLen: Integer = 40): string;
function TruncateStatusItem(const AText: string; AMaxLen: Integer = 28): string;
function FormatStatusSelText(ABytes: Int64; AFiles, AFolders: Integer): string;
function FormatTerminalStatus(AAssigned, ARunning: Boolean;
  const AProfileTitle: string): TArray<string>;
function TryFormatChromeStatus(ACtx: TFunctionBarContext;
  const AInfo: TPanelChromeStatus; out ASegs: TArray<string>): Boolean;
function FormatDefaultPanelStatus(const ASideLabel, APath, APosText,
  AColumnMode, AItemText, AFreeText: string; AIsPanels, ACmdFocused: Boolean): TArray<string>;

type
  TStatusChromeFn = function: TFunctionBarContext of object;

  TStatusOverlaySnapshot = record
    DialogKind: THostDialogKind;
    JobTitle, JobMessage, JobCurrent: string;
    SearchMask, SearchDir: string;
    SearchFound, SearchResultCount: Integer;
    StubText, StubDetail: string;
  end;

  TPanelStatusSnapshot = record
    Kind: TWorkspaceKind;
    TermAssigned, TermRunning: Boolean;
    TermTitle: string;
    SideLabel, Path, PosText, ColMode, ItemText, FreeText: string;
    CmdFocused: Boolean;
    PairedFolders, PairPaused: Boolean;
    PairNumber: Integer;
    Chrome: TPanelChromeStatus;
  end;

  TDualPanelStatusHost = record
    ChromeContext: TStatusChromeFn;
  end;

function StatusPathLabel(const AURI: string): string;
function PanelSideStatusLabel(ASide: TPanelSide): string;
function StatusItemText(AHasSelection: Boolean; const ASelText: string;
  AHasCursorItem: Boolean; const ACursorText: string): string;
function MakeChromeStatus(const APath: string;
  const ASnap: TStatusOverlaySnapshot): TPanelChromeStatus;
function AssembleStatusSegments(const AHost: TDualPanelStatusHost;
  const ASnap: TPanelStatusSnapshot): TArray<string>;
/// <summary>The same, with what each section stands for (AKinds is empty
/// when the line is a dialog's or the terminal's: nothing to click).</summary>
function AssembleStatusLine(const AHost: TDualPanelStatusHost;
  const ASnap: TPanelStatusSnapshot; out AKinds: TArray<TStatusSegKind>): TArray<string>;
/// <summary>Colored parts for ASegs of a panel status line: plugin segments are the
/// last ones, the host's own sections have none. ASegCount = Length(ASegs);
/// AKinds is what AssembleStatusLine returned: empty means a line without
/// plugin segments, which gets no parts.</summary>
function PluginStatusSpans(ASegCount: Integer;
  const AKinds: TArray<TStatusSegKind>): TArray<TStatusSpans>;
/// <summary>The plugins' status segments in compact form (each span's short
/// text when it has one), as consecutive runs with blank runs between segments,
/// fitting AWidth columns; later segments are dropped first. ASegOfRun[i] is the
/// index (in PluginChrome.StatusSegments) of the segment run i belongs to, -1 for a blank run.</summary>
function CompactPluginRuns(AWidth: Integer; out ASegOfRun: TArray<Integer>): TStatusSpans;
function LayoutCompactPluginChips(const AChrome: TTabBarChrome;
  AShowStatusLine: Boolean): TCompactPluginLayout;
function HitTabBarDragZone(const AChrome: TTabBarChrome; AShowStatusLine: Boolean;
  ACol: Integer): Boolean;
/// <summary>Draws the status line; ASpans (nil = none) holds the colored parts of
/// each segment of ASegs, painted over the segment's text.</summary>
procedure DrawAppStatusLineRow(const ABuffer: TTerminalGrid;
  const ATheme: IThemeRenderer; AY, AWidth: Integer;
  const ASegs: TArray<string>; AFallbackFg, AFallbackBg: TAlphaColor;
  const ASpans: TArray<TStatusSpans> = nil);

implementation

uses
  uVfsTypes, uStrings, uDisplaySettings, uCharWidth;

procedure TFreeSpaceCache.Invalidate;
begin
  Inc(FGeneration);
  FDirty := True;
end;

function TFreeSpaceCache.BeginQuery(const ARoot: string; out AGeneration: Cardinal): Boolean;
begin
  if not SameLocalPath(FRoot, ARoot) then
  begin
    FRoot := ARoot;
    Line := '';
    UsedPermille := 0;
    Invalidate;
  end;
  // Keep the last reading visible while refreshing the same drive.
  Result := FDirty and (ARoot <> '');
  FDirty := False;
  AGeneration := FGeneration;
end;

// Status line captions are translated where they are built, never as whole
// segments: a segment can also be a path or a file name, and a file called
// "Copy" must not come out translated. Keys: status.<English text>.
function S(const AText: string): string;
begin
  Result := T('status.' + AText, AText);
end;

// "Enter=OK": the key name stays as is, only the action is translated.
function H(const AKey, AAction, ASep: string): string;
begin
  Result := AKey + ASep + S(AAction);
end;

function ResolveChromeContext(const AState: TChromeOverlayState): TFunctionBarContext;
begin
  if AState.StubVisible then
    Exit(fbcStub);
  if AState.DialogVisible then
  begin
    case AState.DialogKind of
      hdkSearch:
        Exit(fbcSearchDialog);
      hdkJobProgress:
        Exit(fbcJobRunning);
      hdkJobConfirm, hdkOverwriteAsk, hdkOverwriteRename, hdkDeleteError,
      hdkStopConfirm, hdkTerminalProfile, hdkConsoleProfile, hdkTerminalEnv:
        Exit(fbcJob);
      hdkWorkspaceLibrary:
        Exit(fbcWorkspaceLibrary);
      hdkFolderHotlist:
        Exit(fbcFolderHotlist);
      hdkFileHistory:
        Exit(fbcFileHistory);
      hdkColorCoding:
        Exit(fbcColorCoding);
      hdkColorCodingEdit:
        Exit(fbcColorCodingEdit);
      hdkFolderHistory, hdkCmdHistory, hdkCommandPalette, hdkTheme,
      hdkColumnsConfig, hdkMaskGroups, hdkDisplay,
      hdkColorPicker, hdkHostColorPicker, hdkMarkdownPicker, hdkTmpSaveList, hdkKeymap, hdkJobList,
      hdkPanelFilter,
      hdkCompareOptions, hdkDatePicker, hdkFindPipeline,
      hdkThemeEditor, hdkThemeItems, hdkThemePicker:
        Exit(fbcDialogList);
      hdkMkDir, hdkNewFile, hdkRename, hdkCopyInPlace, hdkHelp,
      hdkSelectMask, hdkUnselectMask, hdkDirSync, hdkCreateLink, hdkEditLink,
      hdkSetAttributes,
      hdkCompareResult, hdkArchivePassword, hdkFolderHotlistAdd,
      hdkFolderHotlistRename, hdkWorkspaceSave, hdkWorkspaceRename,
      hdkWorkspaceTabRename, hdkWorkspaceConfirm, hdkKeymapEdit,
      hdkExternalTools, hdkMarkdownColors, hdkMarkdownImport, hdkInterface, hdkConsoleSave, hdkSettingsExport, hdkSettingsImport, hdkConfigLocation,
      hdkThemeNew, hdkThemeName, hdkThemeDelete, hdkThemeColors, hdkThemeText,
      hdkThemeChoice:
        Exit(fbcStubEdit);
    else
      Exit(AState.DialogChrome);
    end;
  end;
  if AState.DrivePopupVisible then
    Exit(fbcDrive);
  if AState.FolderTreeVisible then
    Exit(fbcFolderTree);
  if AState.UserMenuVisible then
    Exit(fbcUserMenuEdit);
  if AState.SortMenuVisible or AState.ColumnModeMenuVisible then
    Exit(fbcUserMenu);
  if AState.JobShowsOverlay or
     ((AState.JobPhase in [pjpRunning, pjpError]) and
      (AState.JobPresentation = jpForeground)) then
    Exit(fbcJobRunning);
  if AState.SearchPhase = spRunning then
    Exit(fbcSearchRunning);
  if AState.SearchPhase = spResults then
    Exit(fbcSearchResults);
  if AState.ConsoleMode then
    Exit(fbcConsole);
  if AState.WorkspaceKind = wkTerminal then
    Exit(fbcTerminal);
  if IsSystemFoldersUri(AState.CurrentURI) then
    Exit(fbcSysFolders);
  if IsRecycleBinUri(AState.CurrentURI) then
    Exit(fbcRecycleBin);
  if IsTmpPanelUri(AState.CurrentURI) then
    Exit(fbcTmpPanel);
  if IsFindUri(AState.CurrentURI) then
    Exit(fbcFindResults);
  if IsWorkspaceUri(AState.CurrentURI) then
    Exit(fbcWorkspace);
  Result := fbcPanels;
end;

function FormatPanelPosText(ACount, ACursorIndex: Integer): string;
var
  Idx: Integer;
begin
  if ACount = 0 then
    Exit('0/0');
  Idx := ACursorIndex;
  if Idx < 0 then
    Idx := 0;
  if Idx > ACount - 1 then
    Idx := ACount - 1;
  Result := Format('%d/%d', [Idx + 1, ACount]);
end;

function TruncateStatusPath(const APath: string; AMaxLen: Integer): string;
begin
  Result := APath;
  if AMaxLen < 2 then
    Exit;
  if Length(Result) <= AMaxLen then
    Exit;
  // Three dots, the same cut mark as file names. One '?' reads as a missing character.
  if AMaxLen < 4 then
    Exit(Copy(Result, Length(Result) - AMaxLen + 1, AMaxLen));
  Result := '...' + Copy(Result, Length(Result) - (AMaxLen - 4), MaxInt);
end;

function TruncateStatusItem(const AText: string; AMaxLen: Integer): string;
begin
  Result := EllipsizeKeepingExt(AText, AMaxLen);
end;

function FormatStatusSelText(ABytes: Int64; AFiles, AFolders: Integer): string;
const
  // Longer than this the exact size would push the segments after it out of the line.
  cExactSelMaxLen = 32;
begin
  Result := '';
  if GExactSelectionSize then
  begin
    Result := T('status.selection', 'Sel %s (%d)', [FormatSizeExact(ABytes), AFiles + AFolders]);
    if Length(Result) > cExactSelMaxLen then
      Result := '';
  end;
  if Result = '' then
    Result := T('status.selection', 'Sel %s (%d)', [FormatSizeShort(ABytes), AFiles + AFolders]);
end;

function FormatTerminalStatus(AAssigned, ARunning: Boolean;
  const AProfileTitle: string): TArray<string>;
begin
  if not AAssigned then
    Exit(TArray<string>.Create(S('Terminal')));
  if ARunning then
    Result := TArray<string>.Create(AProfileTitle, S('Running'), H('Esc', 'Close', ':'))
  else
    Result := TArray<string>.Create(AProfileTitle, S('Not running'), H('Esc', 'Close', ':'));
end;

function StubEditStatus(AKind: THostDialogKind): TArray<string>;
begin
  case AKind of
    hdkMkDir:
      Result := TArray<string>.Create(S('MkDir'), H('Enter', 'Create', '='), H('Esc', 'Cancel', '='));
    hdkNewFile:
      Result := TArray<string>.Create(S('New file'), H('Enter', 'Create', '='), H('Esc', 'Cancel', '='));
    hdkArchivePassword:
      Result := TArray<string>.Create(S('Password'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkRename, hdkFolderHotlistRename, hdkWorkspaceRename, hdkWorkspaceTabRename:
      Result := TArray<string>.Create(S('Rename'), H('Enter', 'Rename', '='), H('Esc', 'Cancel', '='));
    hdkCopyInPlace:
      Result := TArray<string>.Create(S('Copy'), H('Enter', 'Copy', '='), H('Esc', 'Cancel', '='));
    hdkHelp:
      Result := TArray<string>.Create(S('Help'), H('Enter/Esc', 'Close', '='));
    hdkSelectMask:
      Result := TArray<string>.Create(S('Select'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkUnselectMask:
      Result := TArray<string>.Create(S('Unselect'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkDirSync:
      Result := TArray<string>.Create(S('Dir sync'), H('Enter', 'Sync', '='), H('Esc', 'Cancel', '='));
    hdkCreateLink:
      Result := TArray<string>.Create(S('Link'), H('Enter', 'Create', '='), H('Esc', 'Cancel', '='));
    hdkEditLink:
      Result := TArray<string>.Create(S('Link'), H('Enter', 'Save', '='), H('Esc', 'Cancel', '='));
    hdkSetAttributes:
      Result := TArray<string>.Create(S('Attr'), H('Enter', 'Set', '='), H('Esc', 'Cancel', '='));
    hdkCompareResult:
      Result := TArray<string>.Create(S('Compare'), H('Enter/Esc', 'Close', '='));
    hdkFolderHotlistAdd:
      Result := TArray<string>.Create(S('Hotlist'), H('Enter', 'Add', '='), H('Esc', 'Cancel', '='));
    hdkWorkspaceSave:
      Result := TArray<string>.Create(S('Save workspace'), H('Enter', 'Save', '='), H('Esc', 'Cancel', '='));
    hdkWorkspaceConfirm:
      Result := TArray<string>.Create(S('Workspaces'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
  else
    Result := TArray<string>.Create(S('Dialog'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
  end;
end;

function DialogListStatus(AKind: THostDialogKind): TArray<string>;
begin
  case AKind of
    hdkPanelFilter:
      Result := TArray<string>.Create(S('Filter'), S('^v select'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkFolderHistory:
      Result := TArray<string>.Create(S('Folders'), S('^v select'), H('Enter', 'Go', '='), H('Esc', 'Cancel', '='));
    hdkCmdHistory:
      Result := TArray<string>.Create(S('Commands'), S('^v select'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkCommandPalette:
      Result := TArray<string>.Create(S('Palette'), S('^v select'), H('Enter', 'Run', '='), H('Esc', 'Cancel', '='));
    hdkTheme:
      Result := TArray<string>.Create(S('Theme'), S('^v select'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkThemeEditor, hdkThemeItems:
      Result := TArray<string>.Create(S('Theme'), S('^v select'), H('Enter', 'Edit', '='), H('Esc', 'Back', '='));
    hdkDisplay:
      Result := TArray<string>.Create(S('Display'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkInterface:
      Result := TArray<string>.Create(S('Interface'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkColumnsConfig:
      Result := TArray<string>.Create(S('Columns'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkMaskGroups:
      Result := TArray<string>.Create(S('Mask groups'), H('Enter', 'Edit', '='), H('Esc', 'Close', '='));
    hdkColorPicker, hdkHostColorPicker, hdkMarkdownPicker, hdkThemePicker:
      Result := TArray<string>.Create(S('Color'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkTmpSaveList:
      Result := TArray<string>.Create(S('Save list'), H('Enter', 'Save', '='), H('Esc', 'Cancel', '='));
    hdkDatePicker:
      Result := TArray<string>.Create(S('Date'), S('^v select'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkFindPipeline:
      Result := TArray<string>.Create(S('Search pipeline'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    hdkCompareOptions:
      Result := TArray<string>.Create(S('Compare folders'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
  else
    // Plugin dialogs and the rest: the dialog's own title says what it is.
    Result := TArray<string>.Create(S('Dialog'), S('^v select'), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
  end;
end;

function TryFormatChromeStatus(ACtx: TFunctionBarContext;
  const AInfo: TPanelChromeStatus; out ASegs: TArray<string>): Boolean;
begin
  Result := True;
  case ACtx of
    fbcConsole:
      ASegs := TArray<string>.Create(S('Console'), AInfo.Path, H('Ctrl+C', 'Stop', '='), H('Esc', 'Panels', '='));
    fbcDrive:
      ASegs := TArray<string>.Create(S('Drive'), S('^v select'), H('Enter', 'Go', '='), H('Esc', 'Cancel', '='));
    fbcFolderTree:
      ASegs := TArray<string>.Create(S('Tree'), S('^v select'), S(#$2190#$2192' open/close'),
        H('Enter', 'Go', '='), H('Esc', 'Close', '='));
    fbcUserMenu:
      ASegs := TArray<string>.Create(S('User menu'), H('Enter', 'Run', '='), H('Esc', 'Close', '='));
    fbcUserMenuEdit:
      ASegs := TArray<string>.Create(S('User menu'), H('Enter', 'Run', '='), H('Ins', 'Add', '='),
        H('F4', 'Edit', '='), H('Del', 'Delete', '='), H('Shift+F2', 'Main/Folder', '='), H('Esc', 'Close', '='));
    fbcJob:
      ASegs := TArray<string>.Create(AInfo.JobTitle, AInfo.JobMessage, AInfo.JobCurrent);
    fbcJobRunning:
      ASegs := TArray<string>.Create(AInfo.JobTitle, AInfo.JobMessage, AInfo.JobCurrent,
        H('B', 'Background', '='));
    fbcSearchDialog:
      ASegs := TArray<string>.Create(S('Find file'), AInfo.SearchMask, H('Enter', 'Find', '='), H('Esc', 'Cancel', '='));
    fbcSearchRunning:
      ASegs := TArray<string>.Create(
        T('status.findCount', 'Find %d', [AInfo.SearchFound]), AInfo.SearchDir,
        H('Esc', 'Cancel', '='));
    fbcSearchResults:
      ASegs := TArray<string>.Create(
        T('status.resultCount', 'Results %d', [AInfo.SearchResultCount]), AInfo.SearchMask,
        H('Enter', 'Goto', '='), H('Esc', 'Close', '='));
    fbcStubEdit:
      ASegs := StubEditStatus(AInfo.DialogKind);
    fbcDialogList:
      ASegs := DialogListStatus(AInfo.DialogKind);
    fbcWorkspaceLibrary:
      ASegs := TArray<string>.Create(S('Workspaces'), H('Enter', 'Go', '='), H('Ins', 'Save', '='), H('F2', 'Ren', '='),
        H('Del', 'Del', '='));
    fbcFolderHotlist:
      ASegs := TArray<string>.Create(S('Hotlist'), H('Enter', 'Go', '='), H('F2', 'Ren', '='), H('F4', 'Grp', '='), H('Del', 'Del', '='));
    fbcFileHistory:
      ASegs := TArray<string>.Create(S('File history'), H('Enter', 'Open', '='),
        H('F3', 'View', '='), H('F4', 'Edit', '='), H('Ctrl+Enter', 'Go', '='),
        H('Del', 'Del', '='));
    fbcColorCoding:
      ASegs := TArray<string>.Create(S('Color groups'), H('Ins', 'Add', '='), H('F4', 'Edit', '='), H('Del', 'Del', '='));
    fbcColorCodingEdit:
      ASegs := TArray<string>.Create(S('Color group'), H('F9', 'Pick', '='), H('Enter', 'OK', '='), H('Esc', 'Cancel', '='));
    fbcStub:
      ASegs := TArray<string>.Create(AInfo.StubText, AInfo.StubDetail, H('Esc', 'Close', '='));
  else
    Result := False;
  end;
end;

function FormatDefaultPanelStatus(const ASideLabel, APath, APosText,
  AColumnMode, AItemText, AFreeText: string; AIsPanels, ACmdFocused: Boolean): TArray<string>;
var
  N: Integer;
begin
  SetLength(Result, 6);
  Result[0] := ASideLabel;
  Result[1] := APath;
  Result[2] := APosText;
  N := 3;
  if AIsPanels and (AColumnMode <> '') then
  begin
    Result[N] := AColumnMode;
    Inc(N);
  end;
  if ACmdFocused then
  begin
    Result[N] := S('Cmdline');
    Inc(N);
  end
  else if AItemText <> '' then
  begin
    Result[N] := AItemText;
    Inc(N);
  end;
  if AFreeText <> '' then
  begin
    Result[N] := AFreeText;
    Inc(N);
  end;
  SetLength(Result, N);
end;

function StatusPathLabel(const AURI: string): string;
begin
  if IsRecycleBinUri(AURI) then
    Result := VfsUriTitle(AURI)
  else if IsTmpPanelUri(AURI) then
    Result := VfsUriTitle(AURI)
  else if IsWorkspaceUri(AURI) then
  begin
    Result := VfsUriTitle('ws:///');
    if WorkspaceInnerPath(AURI) <> '' then
      Result := Result + '\' + StringReplace(WorkspaceInnerPath(AURI), '/', '\',
        [rfReplaceAll]);
  end
  else
  begin
    Result := FileUriToPath(AURI);
    if Result = '' then
      Result := AURI;
  end;
end;

function PanelSideStatusLabel(ASide: TPanelSide): string;
begin
  if ASide = psLeft then
    Result := S('Left')
  else
    Result := S('Right');
end;

function StatusItemText(AHasSelection: Boolean; const ASelText: string;
  AHasCursorItem: Boolean; const ACursorText: string): string;
begin
  if AHasSelection then
    Result := ASelText
  else if AHasCursorItem then
    Result := TruncateStatusItem(ACursorText)
  else
    Result := '';
end;

function MakeChromeStatus(const APath: string;
  const ASnap: TStatusOverlaySnapshot): TPanelChromeStatus;
begin
  Result := Default(TPanelChromeStatus);
  Result.Path := APath;
  Result.DialogKind := ASnap.DialogKind;
  Result.JobTitle := ASnap.JobTitle;
  Result.JobMessage := ASnap.JobMessage;
  Result.JobCurrent := ASnap.JobCurrent;
  Result.SearchMask := ASnap.SearchMask;
  Result.SearchDir := ASnap.SearchDir;
  Result.SearchFound := ASnap.SearchFound;
  Result.SearchResultCount := ASnap.SearchResultCount;
  Result.StubText := ASnap.StubText;
  Result.StubDetail := ASnap.StubDetail;
end;

function AssembleStatusSegments(const AHost: TDualPanelStatusHost;
  const ASnap: TPanelStatusSnapshot): TArray<string>;
var
  Kinds: TArray<TStatusSegKind>;
begin
  Result := AssembleStatusLine(AHost, ASnap, Kinds);
end;

function AssembleStatusLine(const AHost: TDualPanelStatusHost;
  const ASnap: TPanelStatusSnapshot; out AKinds: TArray<TStatusSegKind>): TArray<string>;
begin
  AKinds := nil;
  if ASnap.Kind = wkTerminal then
    Exit(FormatTerminalStatus(ASnap.TermAssigned, ASnap.TermRunning, ASnap.TermTitle));
  if TryFormatChromeStatus(AHost.ChromeContext(), ASnap.Chrome, Result) then
    Exit;
  Result := FormatDefaultPanelStatus(ASnap.SideLabel, ASnap.Path, ASnap.PosText,
    ASnap.ColMode, ASnap.ItemText, ASnap.FreeText, ASnap.Kind = wkPanels,
    ASnap.CmdFocused);
  AKinds := PanelStatusKinds(ASnap.Kind = wkPanels, ASnap.ColMode <> '',
    ASnap.CmdFocused, ASnap.ItemText <> '', ASnap.FreeText <> '');
  // The mode marker sits right after the position, so it is always visible.
  if (ASnap.Kind = wkPanels) and ASnap.PairedFolders then
  begin
    if ASnap.PairPaused then
      Insert(S('Paused') + ' #' + IntToStr(ASnap.PairNumber), Result, 3)
    else if ASnap.PairNumber > 0 then
      Insert(S('Paired') + ' #' + IntToStr(ASnap.PairNumber), Result, 3)
    else
      Insert(S('Paired'), Result, 3);
    Insert(sskPaired, AKinds, 3);
  end;
  // Text segments plugins set (SetStatusSegment) follow the host's own.
  if ASnap.Kind = wkPanels then
    Result := Result + PluginChrome.StatusSegments;
end;

function PluginStatusSpans(ASegCount: Integer;
  const AKinds: TArray<TStatusSegKind>): TArray<TStatusSpans>;
var
  Own: TArray<TStatusSpans>;
  I, First: Integer;
begin
  Own := PluginChrome.StatusSegmentSpans;
  First := ASegCount - Length(Own);
  // A dialog's line carries no plugin segments: their parts would cover its hints.
  if (Length(AKinds) = 0) or (First < 0) then
    Exit(nil);
  SetLength(Result, ASegCount);
  for I := 0 to High(Own) do
    Result[First + I] := Own[I];
end;

function CompactPluginRuns(AWidth: Integer; out ASegOfRun: TArray<Integer>): TStatusSpans;
var
  Segs: TArray<string>;
  Spans: TArray<TStatusSpans>;
  I, J, Used, SegW, Room: Integer;
  Runs: TStatusSpans;
  Run: TStatusSpan;
  Text: string;
begin
  Result := nil;
  ASegOfRun := nil;
  Segs := PluginChrome.StatusSegments;
  Spans := PluginChrome.StatusSegmentSpans;
  Used := 0;
  for I := 0 to High(Segs) do
  begin
    Runs := nil;
    if (I <= High(Spans)) and (Length(Spans[I]) > 0) then
      for J := 0 to High(Spans[I]) do
      begin
        Run := Spans[I][J];
        if Run.HasShort then
          Run.Text := Run.Short;
        if Run.Text <> '' then
          Runs := Runs + [Run];
      end
    else if Trim(Segs[I]) <> '' then
    begin
      Run := Default(TStatusSpan);
      Run.Text := ' ' + Trim(Segs[I]) + ' ';
      Runs := [Run];
    end;
    if Length(Runs) = 0 then
      Continue;
    SegW := 0;
    for Run in Runs do
      Inc(SegW, TextDisplayWidth(Run.Text));
    // One blank column between segments; later segments are dropped first.
    Room := AWidth - Used - Ord(Used > 0);
    if SegW > Room then
    begin
      if Used > 0 then
        Break;
      // The first segment alone is wider than the room: keep its head.
      for J := 0 to High(Runs) do
      begin
        if Room <= 0 then
          Break;
        Text := Runs[J].Text;
        if TextDisplayWidth(Text) > Room then
          Text := Copy(Text, 1, TextFitChars(Text, Room));
        if Text = '' then
          Break;
        Dec(Room, TextDisplayWidth(Text));
        Run := Runs[J];
        Runs[J].Text := Text;
        Result := Result + [Runs[J]];
        ASegOfRun := ASegOfRun + [I];
        if Text <> Run.Text then
          Break;
      end;
      Break;
    end;
    if Used > 0 then
    begin
      Run := Default(TStatusSpan);
      Run.Text := ' ';
      Result := Result + [Run];
      ASegOfRun := ASegOfRun + [-1];
      Inc(Used);
    end;
    Result := Result + Runs;
    for J := 1 to Length(Runs) do
      ASegOfRun := ASegOfRun + [I];
    Inc(Used, SegW);
  end;
end;

function TCompactPluginLayout.RunAt(ACol: Integer): Integer;
var
  I, EndCol: Integer;
begin
  Result := -1;
  if ACol < StartCol then
    Exit;
  EndCol := StartCol;
  for I := 0 to High(Runs) do
  begin
    Inc(EndCol, TextDisplayWidth(Runs[I].Text));
    if ACol < EndCol then
    begin
      if SegmentIndexes[I] >= 0 then
        Result := I;
      Exit;
    end;
  end;
end;

function LayoutCompactPluginChips(const AChrome: TTabBarChrome;
  AShowStatusLine: Boolean): TCompactPluginLayout;
var
  FreeWidth: Integer;
  Run: TStatusSpan;
begin
  Result := Default(TCompactPluginLayout);
  Result.StartCol := AChrome.FreeRight;
  FreeWidth := AChrome.FreeRight - AChrome.FreeLeft;
  if AShowStatusLine or (FreeWidth < cMinTitleWidth) then
    Exit;
  Result.Runs := CompactPluginRuns(FreeWidth, Result.SegmentIndexes);
  for Run in Result.Runs do
    Dec(Result.StartCol, TextDisplayWidth(Run.Text));
end;

function HitTabBarDragZone(const AChrome: TTabBarChrome; AShowStatusLine: Boolean;
  ACol: Integer): Boolean;
var
  Chips: TCompactPluginLayout;
begin
  if not InTabBarFreeZone(AChrome, ACol) then
    Exit(False);
  Chips := LayoutCompactPluginChips(AChrome, AShowStatusLine);
  Result := Chips.RunAt(ACol) < 0;
end;

procedure PaintSegmentSpans(const ABuffer: TTerminalGrid; AY, AWidth: Integer;
  const ASegs: TArray<string>; const ASpans: TArray<TStatusSpans>; AGap: Integer);
var
  I, J, X: Integer;
  Span: TStatusSpan;
  BaseFg, BaseBg, Fg, Bg: TAlphaColor;
  Attr: TCharCellAttributes;
begin
  if (AY < 0) or (AY > High(ABuffer)) then
    Exit;
  X := 1;
  for I := 0 to High(ASegs) do
  begin
    if (X >= AWidth) or (X > High(ABuffer[AY])) then
      Break;
    if (I <= High(ASpans)) and (Length(ASpans[I]) > 0) then
    begin
      // A part without its own colors keeps what the theme drew under it.
      BaseFg := ABuffer[AY][X].FgColor;
      BaseBg := ABuffer[AY][X].BgColor;
      for J := 0 to High(ASpans[I]) do
      begin
        Span := ASpans[I][J];
        Attr := [];
        if Span.Bold then
          Include(Attr, ccaBold);
        Fg := BaseFg;
        Bg := BaseBg;
        if Span.HasFg then
          Fg := Span.Fg;
        if Span.HasBg then
          Bg := Span.Bg;
        PutGridTextClipped(ABuffer, X, AY, AWidth - 1, Span.Text, Fg, Bg, Attr);
        Inc(X, TextDisplayWidth(Span.Text));
      end;
      Inc(X, AGap);
    end
    else
      Inc(X, TextDisplayWidth(ASegs[I]) + AGap);
  end;
end;

procedure DrawAppStatusLineRow(const ABuffer: TTerminalGrid;
  const ATheme: IThemeRenderer; AY, AWidth: Integer;
  const ASegs: TArray<string>; AFallbackFg, AFallbackBg: TAlphaColor;
  const ASpans: TArray<TStatusSpans>);
begin
  if Assigned(ATheme) then
  begin
    ATheme.DrawStatusLine(ABuffer, TRectI.Make(0, AY, AWidth - 1, AY), ASegs, []);
    PaintSegmentSpans(ABuffer, AY, AWidth, ASegs, ASpans, 3);
  end
  else
  begin
    FillGridRect(ABuffer, 0, AY, AWidth - 1, AY, ' ', AFallbackFg, AFallbackBg);
    if Length(ASegs) > 0 then
      PutGridText(ABuffer, 1, AY, string.Join('  ', ASegs), AFallbackFg, AFallbackBg);
    PaintSegmentSpans(ABuffer, AY, AWidth, ASegs, ASpans, 2);
  end;
end;

end.

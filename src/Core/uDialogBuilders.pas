unit uDialogBuilders;

{ Factories that load a dialog resource and fill its fields. Types and Make*
  helpers stay in uDialogTypes. }

interface

uses
  System.SysUtils, System.UITypes,
  uDialogTypes, uFileFind;

function BuildConfirmDialog(const ATitle, AMessage: string): TDialogDeclaration;
function BuildCompactMessageDialog(const ATitle: string; const ALines: TArray<string>;
  AWidth, ATextWidth: Integer; const AOkText: string): TDialogDeclaration;
function BuildCompactConfirmationDialog(const ATitle: string; const ALines: TArray<string>;
  const AOkText, ACancelText: string): TDialogDeclaration;
type
  TDropDownChoiceLayout = (dclInline, dclStacked);

function BuildDropDownChoiceDialog(ALayout: TDropDownChoiceLayout;
  const ATitle, APrompt, AId: string; const AItems: TArray<string>; ASelected: Integer;
  const AOkText, ACancelText, ADetail: string): TDialogDeclaration;
function BuildTrustDialog(const ATitle, AMessage: string; const ADetails: TArray<string>;
  const ATrustText, ACancelText: string; const AFingerprintLabel: string = '';
  const AFingerprint: string = ''): TDialogDeclaration;
/// <summary>The exit question: AQuestion, then one line per thing the exit ends
/// (ALines). With lines the dialog takes the warning color.</summary>
function BuildExitDialog(const ATitle, AQuestion: string;
  const ALines: TArray<string>): TDialogDeclaration;
function BuildDeleteDialog(const ATitle, AMessage, AOkText: string;
  AWarning: Boolean = False): TDialogDeclaration;
/// <summary>The delete confirmation for one item: APrefix, AName (accent
/// color) and ASuffix on three lines; the dialog is as wide as the longest.</summary>
function BuildDeleteNameDialog(const ATitle, APrefix, AName, ASuffix, AOkText: string;
  AWarning: Boolean = False): TDialogDeclaration;
function BuildHelpDialog: TDialogDeclaration;
type
  TInputDialogLayout = (idlStandard, idlGotoLine, idlThemeName, idlSettingsFile, idlCompact,
    idlArchivePassword, idlSecret, idlKeymap, idlHotkey);

  TInputDialogOptions = record
    Layout: TInputDialogLayout;
    FieldId: string;
    Detail: string;
    Status: string;
    MinFieldWidth: Integer;
    OverrideButtonCaptions: Boolean;
    OkText, CancelText: string;
    SaveSecretText: string;
  end;

function BuildInputDialog(const ATitle, APrompt, AValue: string): TDialogDeclaration; overload;
function BuildInputDialog(const ATitle, AValue: string; const APromptLines: array of string;
  const AOptions: TInputDialogOptions): TDialogDeclaration; overload;
/// <summary>Panel filter: AItems are the ready-made filters (the first one
/// is "no filter"), ACurrentMask goes into the custom mask line.</summary>
function BuildPanelFilterDialog(const AItems: TArray<string>;
  const ACurrentMask: string): TDialogDeclaration;
/// <summary>The masks behind the rows of the panel filter list: '' (no filter)
/// first, then up to eight non-blank masks of ARecent, then the masks of AStock
/// not listed yet (case is ignored). AHistoryCount is how many rows after the
/// first come from ARecent - the ones Del and Shift+Del may remove.</summary>
function PanelFilterMasks(const ARecent, AStock: TArray<string>;
  out AHistoryCount: Integer): TArray<string>;
/// <summary>True for a key command of the panel filter list after which the
/// dialog stays open: Del, Shift+Del and the list keys it has no use for.</summary>
function PanelFilterListKeyStaysOpen(const AControlId: string): Boolean;
function BuildSelectMaskDialog(const ATitle, APrompt, AValue: string;
  ASelectFolders: Boolean): TDialogDeclaration;
/// <summary>Mask groups: AItems are the list rows, ASelected the row to select,
/// AName and AMasks fill the two edit lines.</summary>
function BuildMaskGroupsDialog(const AItems: TArray<string>; ASelected: Integer;
  const AName, AMasks: string): TDialogDeclaration;
function BuildArchivePasswordDialog(const AArchiveName, APrompt: string): TDialogDeclaration;
function BuildAskSaveDialog(const AFileName: string): TDialogDeclaration;
/// <summary>APipelineCaption is the text of the pipeline button; empty keeps the default.</summary>
function BuildSearchDialog(const AMask, AContaining: string;
  ACaseSensitive, AWholeWords, ASearchFolders, AUseRegex: Boolean;
  const AHex: string; ASubdirs, ASearchArchives: Boolean; const APipelineCaption: string;
  AEncodingIdx: Integer; const AFilters: TFindFilterText;
  AHexMode: Boolean = False): TDialogDeclaration;
/// <summary>The pipeline dialog of the Find dialog: one list per stage (items from
/// uSearchEngines), each with the selected item.</summary>
function BuildPipelineDialog(const ANameItems, ATextItems: TArray<string>;
  ANameIdx, ATextIdx: Integer): TDialogDeclaration;
function BuildCopyMoveDialog(const ATitle, APrompt, ADestPath: string;
  AOverwriteIndex: Integer = 0; APreserveTimestamps: Boolean = True;
  AOnlyNewer: Boolean = False; AFollowSymlinks: Boolean = False;
  ARetryIndex: Integer = 1; AFilterEnabled: Boolean = False;
  const AExcludeMask: string = '*.tmp;*.bak;~*'): TDialogDeclaration;
/// <summary>The Pack job's confirm dialog: the Copy / Move one plus the archive
/// type (ATypeIndex: 0 zip, 1 7z), a password and the encrypted-names choice.</summary>
function BuildPackDialog(const ATitle, APrompt, ADestPath: string;
  ATypeIndex: Integer): TDialogDeclaration;
function BuildGotoLineDialog(ALine: Integer): TDialogDeclaration;
function BuildThemeNameDialog(const AName, AStatus: string): TDialogDeclaration;
function BuildEncodingDialog(ACurrent: string): TDialogDeclaration;
/// <summary>F7 in the editor and viewer: the text to find, its search options
/// (case, whole words, regular expression, reverse direction) and the Word /
/// Selection buttons that fill the field from the text under the cursor.</summary>
function BuildEditFindDialog(const AFind: string; AMatchCase: Boolean = False;
  AWholeWord: Boolean = False; ARegex: Boolean = False;
  AReverse: Boolean = False): TDialogDeclaration;
/// <summary>The question of a step-by-step replace: the text looked for, what
/// it is replaced with (both in the accent style) and the line that holds the
/// match, with the match itself in the accent style (APre + AHit + APost),
/// buttons Replace / All / Skip / Cancel.</summary>
/// <summary>Shown while a search or replace over a document goes on.</summary>
function BuildSearchProgressDialog(AReplacing: Boolean;
  const ASubject: string): TDialogDeclaration;
function BuildReplaceAskDialog(const AFind, AReplacement: string; ALineNo: Integer;
  const APre, AHit, APost: string): TDialogDeclaration;
function BuildReplaceDialog(const AFind, AReplace: string; AMatchCase: Boolean = False;
  AWholeWord: Boolean = False; ARegex: Boolean = False;
  AReverse: Boolean = False): TDialogDeclaration;
function BuildTmpDuplicateDialog(const APath: string; AAreaW, AAreaH: Integer): TDialogDeclaration;
function BuildOverwriteAskDialog(const APath, ANewLine, AExistingLine: string;
  AAreaW: Integer = 80; AAreaH: Integer = 25): TDialogDeclaration;
function BuildDeleteErrorDialog(const AHeadline, APath, AQuestion, AErrorLine: string;
  AOfferPermanent: Boolean; AOfferElevate: Boolean = False): TDialogDeclaration;
function BuildIOErrorDialog(const AHeadline, APath, AErrorLine: string;
  AOfferElevate: Boolean = False): TDialogDeclaration;
function BuildFolderHistoryDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0): TDialogDeclaration;
function BuildJobListDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0; AAfterQueueIndex: Integer = 0): TDialogDeclaration;
function BuildCmdHistoryDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0): TDialogDeclaration;
/// <summary>Alt+F11: AItems are "mode mark + path" labels, newest first.</summary>
function BuildFileHistoryDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0): TDialogDeclaration;
/// <summary>Shift+F9: AItems are the rows of the matching menu commands, AQuery
/// the search text shown in the field above them.</summary>
/// <summary>ADimmed: the rows of commands that cannot run now, drawn grey.</summary>
function BuildCommandPaletteDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0; const AQuery: string = '';
  const ADimmed: TArray<Boolean> = nil): TDialogDeclaration;
/// <summary>AItems are pre-formatted rows (on/off mark, id, name, version),
/// see HostPluginRows in uPluginHost.pas.</summary>
function BuildPluginListDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0): TDialogDeclaration;
/// <summary>The information dialog of one plugin: ATitle (its name), ALines are the
/// rows of the read-only text; without AHasHelp the Help button is dropped.</summary>
function BuildPluginInfoDialog(const ATitle: string; const ALines: TArray<string>;
  AHasHelp: Boolean): TDialogDeclaration;
/// <summary>What the user may allow a plugin: AOverrideText is the checkbox of replacing
/// built-in handlers (dropped when AHasOverride is False), APermTexts the checkboxes of
/// its permissions (ids perm_0, perm_1, ...; at most two). The checkboxes that stay are
/// packed from the top.</summary>
function BuildPluginPermissionsDialog(const ATitle, AIntro, AOverrideText: string;
  AHasOverride, AOverrideOn: Boolean; const APermTexts: TArray<string>;
  const AGranted: TArray<Boolean>): TDialogDeclaration;
/// <summary>AItems are pre-formatted display labels ("Name  -  path" or
/// bare path when unnamed) - see FolderHotlistDisplayLabel.</summary>
function BuildFolderHotlistDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0;
  const AAccents: TArray<TListAccent> = nil): TDialogDeclaration;
function BuildWorkspaceLibraryDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer; const ALiveCaption: string;
  const ATitle: string = ''): TDialogDeclaration;
function BuildCreateLinkDialog(const ALinkName, ATarget: string;
  ALinkTypeIndex: Integer = 0): TDialogDeclaration;
/// <summary>The Edit link dialog: the link, its kind and its target text.</summary>
function BuildEditLinkDialog(const ALinkPath, ATarget, AKindText: string): TDialogDeclaration;
/// <summary>ACreated / AModified / AAccessed: date text for the three time
/// fields ('' = differs between the items / unknown).</summary>
function BuildSetAttributesDialog(const ASummary, AOwnerNow, AOwnerEdit: string;
  const ACreated, AModified, AAccessed: string): TDialogDeclaration;
/// <summary>The permissions dialog (octal mode, owner and group) of POSIX
/// builds; AMode holds the permission bits of the first item and the flags are
/// the chattr flags every item has.</summary>
function BuildSetModeDialog(const ASummary, AOwner, AGroup: string;
  AMode: Integer; AImmutable, AAppendOnly, ANoDump: Boolean): TDialogDeclaration;
/// <summary>AItems are pre-formatted display labels, see SshConnectionDisplayLabel.</summary>
function BuildSshConnectionsDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0): TDialogDeclaration;
function BuildSshConnectionEditDialog(const AName, AHost: string; APort: Integer;
  const AUser, AIdentityFile: string): TDialogDeclaration;
/// <summary>AItems are pre-formatted display labels, see
/// uUserAssociations.pas / uDualPanelUserAssociations.pas.</summary>
function BuildAssociationsDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0): TDialogDeclaration;
function BuildAssociationEditDialog(const AExtension: string; AActionIndex: Integer;
  const ACommand: string): TDialogDeclaration;
/// <summary>User menu (F2) item editor, uDualPanelUserMenu.pas. AKindIndex:
/// 0 command, 1 submenu, 2 separator.</summary>
function BuildUserMenuEditDialog(const AHotKey, ACaption, ACommand: string;
  AKindIndex: Integer; AReturnModeIndex: Integer = 0): TDialogDeclaration;
function BuildDirSyncDialog(const ASrcPath, ADstPath, AStatus: string;
  const APreview: TArray<string>; ADryRun: Boolean = False;
  ATwoWay: Boolean = False; AByContent: Boolean = False): TDialogDeclaration;
/// <summary>Folders and exclusion sources asked before a folder comparison.</summary>
function BuildDirSyncOptionsDialog(const ASrcPath, ADstPath: string;
  ATwoWay, AByContent, ASkipJunctions, AUseIgnore, AUseRcj, AUseObsidian: Boolean;
  const AOnly, AExtra: string): TDialogDeclaration;
function BuildFileDiffDialog(const ALeftName, ARightName, AStatus: string;
  const ASummary: TArray<string>; const ASwatches: TArray<TListSwatch>;
  const ALines: TArray<string>): TDialogDeclaration;
/// <summary>Group compare result: one row per same-named pair, colored by the
/// swatches; Enter on a row accepts (the list id is "pairs").</summary>
function BuildCompareGroupDialog(const AStatus: string;
  const AItems: TArray<string>; const ASwatches: TArray<TListSwatch>;
  ASelected: Integer): TDialogDeclaration;
/// <summary>Options > Columns... - which fields pcmCustom shows. One
/// checkbox per flag; caller (uDualPanelWindow.OpenColumnsConfigDialog)
/// passes the active panel's current values.</summary>
/// <summary>AScheme is the scheme of the current folder: the built-in columns its
/// plugin excluded (BuiltinColumnAvailable) get no checkbox, and the columns it
/// declared get one each, ids "pcol_0", "pcol_1", ... in declaration order,
/// checked by IsPluginColumnShown. ASetItems are the rows of the column sets
/// list (list id "sets").</summary>
function BuildColumnsConfigDialog(AShowExt, AShowSize, AShowModified,
  AShowCreated, AShowAccessed, AShowType, AShowAttr: Boolean;
  const AScheme: string = '';
  const ASetItems: TArray<string> = nil): TDialogDeclaration;
function BuildDisplayDialog(const AFontNames: TArray<string>;
  AFontIndex, ASizeIndex, AZoomIndex, ABlinkMsIndex: Integer;
  ABlink, AShowIcons: Boolean; const ANote: string;
  AShadowIndex: Integer = 0;
  ALineSpacing: Boolean = False; AMarkedRowIndex: Integer = 0;
  ASnapFontSize: Boolean = False; ATextContrastIndex: Integer = 0;
  ACellWidthExtra: Integer = 0; ACellHeightExtra: Integer = 0): TDialogDeclaration;
/// <summary>Options > User interface...: language, notifications and the
/// check boxes for the bars, menu, mouse and editor behavior. The check boxes
/// are filled by the caller (DialogSetCheckbox).</summary>
function BuildInterfaceDialog(const ALanguageNames: TArray<string>;
  ALanguageIndex: Integer; AShowNotifications: Boolean = True): TDialogDeclaration;
/// <summary>Options > External viewer/editor...: the Alt+F3 / Alt+F4 command
/// templates (uExternalTools).</summary>
function BuildExternalToolsDialog(const AViewer, AEditor: string): TDialogDeclaration;
/// <summary>Export / import of the settings: a path field with a drop-down list
/// of the files used before (input history "settingsfile").</summary>
function BuildSettingsFileDialog(const ATitle, APrompt, APath: string): TDialogDeclaration;
const
  /// <summary>Text lines of the settings location dialog, and the cells each holds.</summary>
  cConfigLocationLines = 8;
  cConfigLocationTextWidth = 72;

/// <summary>Options > Settings location...: up to cConfigLocationLines
/// ready-made text lines (the dialog does not wrap them) and the caption of
/// the default button.</summary>
function BuildConfigLocationDialog(const ATitle: string;
  const ALines: TArray<string>; const AOkText: string): TDialogDeclaration;
/// <summary>Options > Markdown colors...: a foreground / background hex
/// input per Markdown span kind (ids md_<key>_fg / md_<key>_bg, see
/// uMarkdownColors.MdSpanKindKey); the caller fills them in.</summary>
function BuildMarkdownColorsDialog: TDialogDeclaration;
/// <summary>Import of an Obsidian theme into the Markdown colors: path of
/// theme.css and the palette (0 = dark, 1 = light).</summary>
function BuildMarkdownImportDialog(const APath: string; APaletteIndex: Integer): TDialogDeclaration;
/// <summary>Commands > Compare folders: what counts as a difference.</summary>
function BuildCompareOptionsDialog(AByTime, ABySize, AByContent: Boolean): TDialogDeclaration;
/// <summary>AAccents: the quick-launch key cells of the rows.</summary>
/// <summary>The list that picks the environment profile (uEnvProfiles) of a
/// shell profile: AItems with the "none" row first, ASelectedIndex the current
/// one.</summary>
function BuildTerminalEnvDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer): TDialogDeclaration;
function BuildTerminalProfileDialog(const ATitles: TArray<string>;
  ASelectedIndex: Integer = 0;
  const AAccents: TArray<TListAccent> = nil): TDialogDeclaration;
function BuildConsoleProfileDialog(const ATitles: TArray<string>;
  ASelectedIndex: Integer = 0; AStartOnLaunch: Boolean = False;
  ACwdToPanels: Boolean = True;
  AProgramsInTerminal: Boolean = False): TDialogDeclaration;
function BuildAboutDialog: TDialogDeclaration;
/// <summary>Update offer: buttons update / later (Esc) / skip.</summary>
function BuildUpdateOfferDialog(const ANewVersion, ACurrentVersion: string): TDialogDeclaration;
/// <summary>Two-line updater message; buttons ok / cancel (Esc). '' keeps a
/// button's translated resource caption; AShowCancel = False leaves a single
/// OK that Esc also triggers.</summary>
function BuildUpdateMessageDialog(const AMessage, ADetails, AOkText: string;
  AShowCancel: Boolean; const ACancelText: string = ''): TDialogDeclaration;
/// <summary>A notice with three text lines and a "Don't show this again"
/// checkbox (id hide); one OK button that Esc also triggers.</summary>
function BuildHideableMessageDialog(const AMessage, ADetails, AHint: string): TDialogDeclaration;
/// <summary>Help > Updates: installed version, the check_on_start,
/// show_check_notice and dev_channel checkboxes, buttons check / close (Esc).</summary>
function BuildUpdatesDialog(const ACurrentVersion: string;
  ACheckOnStart, AShowCheckNotice, ADevChannel: Boolean): TDialogDeclaration;
/// <summary>AItems are pre-formatted display labels - see
/// ColorCodingDisplayLabel in uColorCodingEditHelpers.pas.</summary>
function BuildColorCodingDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0;
  const ASwatches: TArray<TListSwatch> = nil): TDialogDeclaration;
function BuildColorCodingEditDialog(const AName, AMask: string;
  AApplyToIndex: Integer; AEnabled: Boolean; const APriority, AWhen: string;
  const ANormalFg, ANormalBg, ASelectedFg, ASelectedBg,
  ACurrentFg, ACurrentBg: string): TDialogDeclaration;
/// <summary>The color picker dialog, starting on AColor (which is also what
/// its "was" swatch shows).</summary>
function BuildColorPickerDialog(const ATitle: string; AColor: TAlphaColor): TDialogDeclaration;
/// <summary>The date picker: a calendar on ADate (0 = today) and a time field
/// holding ATime ('' = no time).</summary>
function BuildDatePickerDialog(const ATitle: string; ADate: TDateTime;
  const ATime: string): TDialogDeclaration;
/// <summary>AItems are pre-formatted "Action  Hotkeys" rows - see
/// TKeymapDialogController.ActionRowLabel in uDualPanelKeymapDialog.pas.</summary>
function BuildKeymapDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer = 0): TDialogDeclaration;
function BuildKeymapEditDialog(const AActionName, AKeysText,
  AStatus: string): TDialogDeclaration;

implementation

uses
  System.Math, System.StrUtils,
  uDialogResources, uFileAttrTypes, uDialogLocaleLayout, uDisplaySettings,
  uConsoleSettings, uStrings, uUpdater, uThemeDrawing, uPluginColumns,
  uTextEncoding, uSearchEngines, uInputLine, uColorPickerControl, uDatePickerControl,
  uTerminalTypes, uPanelColumns, uCharWidth;

// A list resource always draws a row, so an empty source becomes one
// placeholder row. DialogSetListItems then clamps the index onto the last
// row. AResetOutOfRange first sends an index outside 0..High to row 0,
// which is how the plugin list behaves.
procedure DialogFillList(var ADecl: TDialogDeclaration; const AListId: string;
  const AItems: TArray<string>; ASelectedIndex: Integer; const AEmptyText: string;
  AResetOutOfRange: Boolean = False);
var
  Items: TArray<string>;
  Sel: Integer;
begin
  if Length(AItems) = 0 then
  begin
    SetLength(Items, 1);
    Items[0] := AEmptyText;
    Sel := 0;
  end
  else
  begin
    Items := AItems;
    Sel := ASelectedIndex;
    if AResetOutOfRange and ((Sel < 0) or (Sel > High(Items))) then
      Sel := 0;
  end;
  DialogSetListItems(ADecl, AListId, Items, Sel);
end;

function BuildConfirmDialog(const ATitle, AMessage: string): TDialogDeclaration;
var
  I, Delta: Integer;
begin
  RequireDialogResource(cResDialogConfirm, Result);
  DialogSetTitle(Result, ATitle);
  DialogSetLabelText(Result, 'message', AMessage);
  // The frame is as wide as the message needs (a translation is longer than
  // the template text); the buttons keep their place relative to the center.
  Delta := Min(Max(0, Length(AMessage) + 4 - Result.Width), 100 - Result.Width);
  if Delta > 0 then
  begin
    Result.Width := Result.Width + Delta;
    for I := 0 to High(Result.Controls) do
      case Result.Controls[I].Kind of
        dckLabel:
          Result.Controls[I].BoxW := Result.Width - 4;
        dckButton:
          Inc(Result.Controls[I].Col, Delta div 2);
      end;
  end;
end;

function CompactTextDialog(const ATitle: string; const ALines: TArray<string>;
  AWidth, ATextWidth, AHeight, AButtonCount: Integer): TDialogDeclaration;
var
  I: Integer;
begin
  Result := Default(TDialogDeclaration);
  Result.Version := cDialogProtocolV2;
  Result.Title := ATitle;
  Result.Width := AWidth;
  Result.Height := AHeight;
  SetLength(Result.Controls, Length(ALines) + AButtonCount);
  for I := 0 to High(ALines) do
    Result.Controls[I] := WithControlBox(MakeLabel(ALines[I]), 2, I + 1, ATextWidth, 1);
end;

function BuildCompactMessageDialog(const ATitle: string; const ALines: TArray<string>;
  AWidth, ATextWidth: Integer; const AOkText: string): TDialogDeclaration;
var
  ButtonRow: Integer;
begin
  ButtonRow := Length(ALines) + 3;
  Result := CompactTextDialog(ATitle, ALines, AWidth, ATextWidth, ButtonRow + 4, 1);
  Result.Controls[High(Result.Controls)] := WithControlBox(MakeButton(cDlgCmdOk, AOkText, True, True),
    (AWidth - 12) div 2, ButtonRow, 10, 1);
end;

function BuildCompactConfirmationDialog(const ATitle: string; const ALines: TArray<string>;
  const AOkText, ACancelText: string): TDialogDeclaration;
var
  ButtonRow: Integer;
begin
  ButtonRow := Length(ALines) + 2;
  Result := CompactTextDialog(ATitle, ALines, 64, 58, ButtonRow + 4, 2);
  Result.Controls[High(Result.Controls) - 1] :=
    WithControlBox(MakeButton(cDlgCmdOk, AOkText, True), 18, ButtonRow, 12, 1);
  Result.Controls[High(Result.Controls)] :=
    WithControlBox(MakeButton(cDlgCmdCancel, ACancelText, False, True), 33, ButtonRow, 12, 1);
end;

function BuildDropDownChoiceDialog(ALayout: TDropDownChoiceLayout;
  const ATitle, APrompt, AId: string; const AItems: TArray<string>; ASelected: Integer;
  const AOkText, ACancelText, ADetail: string): TDialogDeclaration;
var
  PromptId, FieldId: string;
begin
  FieldId := AId;
  case ALayout of
    dclInline:
      begin
        Result := Default(TDialogDeclaration);
        Result.Version := cDialogProtocolV2;
        Result.Title := ATitle;
        Result.Width := 44;
        Result.Height := 9;
        PromptId := 'lbl_' + AId;
        Result.Controls := [
          WithControlBox(MakeLabel('', PromptId), 1, 1, 12, 1),
          WithControlBox(MakeDropDown(FieldId, nil), 14, 1, 27, 1),
          WithControlBox(MakeHRule(42), 0, 3, 42, 1),
          WithControlBox(MakeButton(cDlgCmdOk, AOkText, True), 8, 5, 12, 1),
          WithControlBox(MakeButton(cDlgCmdCancel, ACancelText, False, True), 22, 5, 12, 1)];
      end;
    dclStacked:
      begin
        RequireDialogResource(cResDialogThemeChoice, Result);
        PromptId := 'lbl_item';
        FieldId := 'choice';
        DialogSetLabelText(Result, 'lbl_inherited', ADetail);
      end;
  end;
  DialogSetLabelText(Result, PromptId, APrompt);
  DialogSetListItems(Result, FieldId, AItems, ASelected);
end;

function BuildTrustDialog(const ATitle, AMessage: string; const ADetails: TArray<string>;
  const ATrustText, ACancelText, AFingerprintLabel, AFingerprint: string): TDialogDeclaration;
var
  I, ButtonRow, DetailStep: Integer;
  HasFingerprint: Boolean;
  DetailControls: TArray<TDialogControl>;

  function TextLine(const AText: string; ARow: Integer): TDialogControl;
  var
    Width: Integer;
  begin
    Width := Length(AText) + 1;
    if HasFingerprint then
      Width := 66;
    Result := WithControlBox(MakeLabel(AText), 2, ARow, Width, 1);
  end;

begin
  HasFingerprint := AFingerprint <> '';
  ButtonRow := 8;
  DetailStep := 2;
  if HasFingerprint then
  begin
    ButtonRow := 10;
    DetailStep := 1;
  end;

  Result := Default(TDialogDeclaration);
  Result.Version := cDialogProtocolV2;
  Result.Title := ATitle;
  Result.Width := 72;
  Result.Height := ButtonRow + 4;
  Result.Controls := [TextLine(AMessage, 1)];
  SetLength(DetailControls, Length(ADetails));
  for I := 0 to High(ADetails) do
    DetailControls[I] := TextLine(ADetails[I], 3 + I * DetailStep);
  if HasFingerprint then
    Result.Controls := Result.Controls + [TextLine(AFingerprintLabel, 6),
      WithControlBox(MakeInput('fp', AFingerprint), 2, 7, 66, 1)]
  else
    Result.Controls := Result.Controls + DetailControls;
  Result.Controls := Result.Controls + [
    WithControlBox(MakeButton('trust', ATrustText), 14, ButtonRow, 28, 1),
    WithControlBox(MakeButton(cDlgCmdCancel, ACancelText, True, True), 44, ButtonRow, 12, 1)];
  if HasFingerprint then
    Result.Controls := Result.Controls + DetailControls;
end;

function BuildExitDialog(const ATitle, AQuestion: string;
  const ALines: TArray<string>): TDialogDeclaration;
var
  I, N, Shift, Delta, TextW: Integer;
begin
  Result := BuildConfirmDialog(ATitle, AQuestion);
  N := Length(ALines);
  if N = 0 then
    Exit;
  TextW := 0;
  for I := 0 to N - 1 do
    TextW := Max(TextW, Length(ALines[I]));
  Delta := Min(Max(0, TextW + 4 - Result.Width), 100 - Result.Width);
  Shift := N + 1;
  Result.IsWarning := True;
  Result.Width := Result.Width + Delta;
  Result.Height := Result.Height + Shift;
  for I := 0 to High(Result.Controls) do
    case Result.Controls[I].Kind of
      dckLabel:
        Result.Controls[I].BoxW := Result.Width - 4;
      dckButton:
        begin
          Inc(Result.Controls[I].Row, Shift);
          Inc(Result.Controls[I].Col, Delta div 2);
        end;
    end;
  SetLength(Result.Controls, Length(Result.Controls) + N);
  for I := 0 to N - 1 do
    Result.Controls[Length(Result.Controls) - N + I] :=
      WithControlBox(MakeLabel(ALines[I], 'exit_line' + IntToStr(I)), 1, 3 + I,
        Result.Width - 4, 1);
end;

procedure SetDeleteDialogText(var ADecl: TDialogDeclaration;
  const ATitle, AMessage, AOkText: string; AWarning: Boolean);
var
  OkCaption: string;
begin
  if AOkText <> '' then
    OkCaption := AOkText
  else
    OkCaption := T('ui.delete.okDefault', 'Delete');
  DialogSetTitle(ADecl, ATitle);
  DialogSetLabelText(ADecl, 'message', AMessage);
  DialogSetButtonText(ADecl, cDlgCmdOk, OkCaption);
  ADecl.IsWarning := AWarning;
end;

function BuildDeleteDialog(const ATitle, AMessage, AOkText: string;
  AWarning: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogDelete, Result);
  SetDeleteDialogText(Result, ATitle, AMessage, AOkText, AWarning);
end;

function BuildDeleteNameDialog(const ATitle, APrefix, AName, ASuffix, AOkText: string;
  AWarning: Boolean): TDialogDeclaration;
const
  cMaxName = 90;
var
  I, Delta, TextW: Integer;
  Name: string;
begin
  RequireDialogResource(cResDialogDeleteName, Result);
  SetDeleteDialogText(Result, ATitle, APrefix, AOkText, AWarning);
  DialogSetLabelText(Result, 'suffix', ASuffix);
  Name := AName;
  if Length(Name) > cMaxName then
    Name := Copy(Name, 1, (cMaxName - 3) div 2) + '...' +
      Copy(Name, Length(Name) - (cMaxName - 3) div 2 + 1, MaxInt);
  DialogSetLabelText(Result, 'name', Name);
  TextW := Max(Length(APrefix), Max(Length(Name), Length(ASuffix)));
  Delta := Max(0, TextW + 4 - Result.Width);
  Inc(Result.Width, Delta);
  for I := 0 to High(Result.Controls) do
    case Result.Controls[I].Kind of
      dckLabel:
        if Result.Controls[I].Id = 'name' then
        begin
          Result.Controls[I].Col := Max(1, (Result.Width - 2 - Length(Name)) div 2);
          Result.Controls[I].BoxW := Min(Length(Name), Result.Width - 4);
        end
        else
          Inc(Result.Controls[I].BoxW, Delta);
      dckButton:
        Inc(Result.Controls[I].Col, Delta div 2);
    end;
end;

function BuildHelpDialog: TDialogDeclaration;
begin
  RequireDialogResource(cResDialogHelp, Result);
end;

function BuildInputDialog(const ATitle, APrompt, AValue: string): TDialogDeclaration;
begin
  Result := BuildInputDialog(ATitle, AValue, [APrompt], Default(TInputDialogOptions));
end;

function SecretInputTemplate(const ASaveText: string): TDialogDeclaration;
var
  Input: TDialogControl;
begin
  Result := Default(TDialogDeclaration);
  Result.Version := cDialogProtocolV2;
  Result.Width := 66;
  Result.Height := 10;
  Input := MakeInput('secret', '');
  Input.Password := True;
  Result.Controls := [
    WithControlBox(MakeLabel('', 'prompt'), 2, 1, 60, 1),
    WithControlBox(Input, 2, 2, 60, 1)];
  if ASaveText <> '' then
    Result.Controls := Result.Controls +
      [WithControlBox(MakeCheckbox('save', ASaveText, False), 2, 4, 40, 1)];
  Result.Controls := Result.Controls + [
    WithControlBox(MakeButton(cDlgCmdOk, '', True), 18, 6, 12, 1),
    WithControlBox(MakeButton(cDlgCmdCancel, '', False, True), 34, 6, 12, 1)];
end;

function HotkeyInputTemplate: TDialogDeclaration;
var
  Input: TDialogControl;
begin
  Result := Default(TDialogDeclaration);
  Result.Version := cDialogProtocolV2;
  Result.Width := 60;
  Result.Height := 11;
  Input := MakeInput('key', '');
  Input.HotKey := True;
  Result.Controls := [
    WithControlBox(MakeLabel('', 'prompt'), 2, 1, 54, 1),
    WithControlBox(Input, 2, 2, 54, 1),
    WithControlBox(MakeLabel('', 'status'), 2, 4, 54, 1),
    WithControlBox(MakeButton(cDlgCmdOk, '', True), 16, 7, 12, 1),
    WithControlBox(MakeButton(cDlgCmdCancel, '', False, True), 31, 7, 12, 1)];
end;

function InputDialogTemplate(const AOptions: TInputDialogOptions;
  const APromptLines: array of string): TDialogDeclaration;
var
  PromptWidth: Integer;
begin
  case AOptions.Layout of
    idlGotoLine: RequireDialogResource(cResDialogGotoLine, Result);
    idlThemeName: RequireDialogResource(cResDialogThemeName, Result);
    idlSettingsFile: RequireDialogResource(cResDialogSettingsFile, Result);
    idlArchivePassword: RequireDialogResource(cResDialogArchivePassword, Result);
    idlSecret: Result := SecretInputTemplate(AOptions.SaveSecretText);
    idlKeymap: RequireDialogResource(cResDialogKeymapEdit, Result);
    idlHotkey: Result := HotkeyInputTemplate;
    idlCompact:
      begin
        Result := Default(TDialogDeclaration);
        Result.Version := cDialogProtocolV2;
        Result.Width := 56;
        Result.Height := 9;
        PromptWidth := 1;
        if Length(APromptLines) > 0 then
          PromptWidth := Length(APromptLines[0]) + 1;
        Result.Controls := [
          WithControlBox(MakeLabel('', 'prompt'), 2, 1, PromptWidth, 1),
          WithControlBox(MakeInput('name', ''), 2, 2, 12, 1),
          WithControlBox(MakeButton(cDlgCmdOk, 'OK', True), 12, 5, 12, 1),
          WithControlBox(MakeButton(cDlgCmdCancel, 'Cancel', False, True), 28, 5, 12, 1)];
      end;
  else
    RequireDialogResource(cResDialogInput, Result);
  end;
end;

function BuildInputDialog(const ATitle, AValue: string; const APromptLines: array of string;
  const AOptions: TInputDialogOptions): TDialogDeclaration;
var
  I, ExtraRows, PromptCol, PromptWidth, ControlCount: Integer;
  DetailRow, DetailRows, WidthDelta: Integer;
begin
  Result := InputDialogTemplate(AOptions, APromptLines);
  if not (AOptions.Layout in [idlGotoLine, idlThemeName, idlArchivePassword, idlKeymap]) then
    DialogSetTitle(Result, ATitle);
  if Length(APromptLines) > 0 then
    DialogSetLabelText(Result, 'prompt', APromptLines[0]);
  if AOptions.Status <> '' then
    DialogSetLabelText(Result, 'status', AOptions.Status);
  ExtraRows := Max(0, High(APromptLines));
  DetailRows := 2 * Ord(AOptions.Detail <> '');
  DetailRow := 0;
  WidthDelta := 0;
  PromptCol := 1;
  PromptWidth := Result.Width - 4;
  for I := 0 to High(Result.Controls) do
    if Result.Controls[I].Id = 'prompt' then
    begin
      PromptCol := Result.Controls[I].Col;
      PromptWidth := Result.Controls[I].BoxW;
    end
    else
    begin
      Inc(Result.Controls[I].Row, ExtraRows);
      if Result.Controls[I].Kind = dckInput then
      begin
        DialogSetInputValue(Result, Result.Controls[I].Id, AValue);
        if AOptions.FieldId <> '' then
          Result.Controls[I].Id := AOptions.FieldId;
        DetailRow := Result.Controls[I].Row + 2;
        if Result.Controls[I].BoxW < AOptions.MinFieldWidth then
        begin
          WidthDelta := AOptions.MinFieldWidth - Result.Controls[I].BoxW;
          Result.Controls[I].BoxW := AOptions.MinFieldWidth;
        end;
      end
      else if Result.Controls[I].Kind = dckButton then
        Inc(Result.Controls[I].Row, DetailRows);
    end;
  // Keep the template's right inset when widening the input.
  Inc(Result.Width, WidthDelta);
  Inc(PromptWidth, WidthDelta);
  for I := 0 to High(Result.Controls) do
    if Result.Controls[I].Kind = dckLabel then
      Inc(Result.Controls[I].BoxW, WidthDelta);
  Inc(Result.Height, ExtraRows + DetailRows);
  ControlCount := Length(Result.Controls);
  SetLength(Result.Controls, ControlCount + ExtraRows + Ord(AOptions.Detail <> ''));
  for I := 1 to ExtraRows do
    Result.Controls[ControlCount + I - 1] :=
      WithControlBox(MakeLabel(APromptLines[I]), PromptCol, I, PromptWidth, 1);
  if AOptions.Detail <> '' then
    Result.Controls[High(Result.Controls)] :=
      WithControlBox(MakeLabel(AOptions.Detail), PromptCol, DetailRow, PromptWidth, 1);
  if AOptions.OverrideButtonCaptions then
  begin
    DialogSetButtonText(Result, cDlgCmdOk, AOptions.OkText);
    DialogSetButtonText(Result, cDlgCmdCancel, AOptions.CancelText);
  end;
end;

function BuildSelectMaskDialog(const ATitle, APrompt, AValue: string;
  ASelectFolders: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogSelectMask, Result);
  DialogSetTitle(Result, ATitle);
  DialogSetLabelText(Result, 'prompt', APrompt);
  DialogSetInputValue(Result, 'name', AValue);
  DialogSetCheckbox(Result, 'select_folders', ASelectFolders);
end;

function BuildMaskGroupsDialog(const AItems: TArray<string>; ASelected: Integer;
  const AName, AMasks: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogMaskGroups, Result);
  DialogSetListItems(Result, 'groups', AItems, ASelected);
  DialogSetInputValue(Result, 'gname', AName);
  DialogSetInputValue(Result, 'gmasks', AMasks);
end;

function BuildPanelFilterDialog(const AItems: TArray<string>;
  const ACurrentMask: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogPanelFilter, Result);
  DialogSetListItems(Result, 'presets', AItems, 0);
  DialogSetInputValue(Result, 'mask', ACurrentMask);
end;

function PanelFilterMasks(const ARecent, AStock: TArray<string>;
  out AHistoryCount: Integer): TArray<string>;
const
  cMaxRecent = 8;

  function Add(var AMasks: TArray<string>; const AMask: string): Boolean;
  var
    J: Integer;
  begin
    Result := False;
    if Trim(AMask) = '' then
      Exit;
    for J := 1 to High(AMasks) do
      if SameText(AMasks[J], AMask) then
        Exit;
    AMasks := AMasks + [AMask];
    Result := True;
  end;

var
  Mask: string;
begin
  Result := [''];
  AHistoryCount := 0;
  for Mask in ARecent do
  begin
    if AHistoryCount >= cMaxRecent then
      Break;
    if Add(Result, Mask) then
      Inc(AHistoryCount);
  end;
  for Mask in AStock do
    Add(Result, Mask);
end;

function PanelFilterListKeyStaysOpen(const AControlId: string): Boolean;
begin
  Result := DialogCmdIs(AControlId, cDlgCmdDelete) or
    DialogCmdIs(AControlId, cDlgCmdClearList) or
    MatchText(Trim(AControlId), ['toggle', 'up', 'down', 'f2', 'f4', 'f5']);
end;

function BuildArchivePasswordDialog(const AArchiveName, APrompt: string): TDialogDeclaration;
var
  Options: TInputDialogOptions;
begin
  Options := Default(TInputDialogOptions);
  Options.Layout := idlArchivePassword;
  Result := BuildInputDialog('', '', [APrompt], Options);
  DialogSetLabelText(Result, 'archive', AArchiveName);
end;

function BuildAskSaveDialog(const AFileName: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogAskSave, Result);
  DialogSetLabelText(Result, 'filename', AFileName);
end;

function BuildSearchDialog(const AMask, AContaining: string;
  ACaseSensitive, AWholeWords, ASearchFolders, AUseRegex: Boolean;
  const AHex: string; ASubdirs, ASearchArchives: Boolean; const APipelineCaption: string;
  AEncodingIdx: Integer; const AFilters: TFindFilterText;
  AHexMode: Boolean): TDialogDeclaration;
var
  Items: TArray<string>;
  I: Integer;
begin
  RequireDialogResource(cResDialogSearch, Result);
  for I := 0 to High(Result.Controls) do
    if Result.Controls[I].Kind = dckTab then
    begin
      Result.Controls[I].SelectedIndex := Ord(AHexMode);
      Break;
    end;
  DialogSetInputValue(Result, 'search_mask', AMask);
  DialogSetInputValue(Result, 'search_text', AContaining);
  DialogSetLabelText(Result, 'lbl_hex_text', TDialog(cResDialogSearch, 'lbl_text', 'Containing text:'));
  DialogSetInputValue(Result, 'search_hex_text', AContaining);
  DialogSetCheckbox(Result, 'search_case', ACaseSensitive);
  DialogSetCheckbox(Result, 'search_words', AWholeWords);
  DialogSetCheckbox(Result, 'search_folders', ASearchFolders);
  DialogSetCheckbox(Result, 'search_regex', AUseRegex);
  DialogSetInputValue(Result, 'search_hex', AHex);
  DialogSetCheckbox(Result, 'search_subdirs', ASubdirs);
  DialogSetCheckbox(Result, 'search_archives', ASearchArchives);
  if APipelineCaption <> '' then
    DialogSetButtonText(Result, 'pipeline', APipelineCaption);
  // Item 0 lets the search detect the encoding of every file; the others are
  // the encodings of the editor, in the same order.
  Items := TextEncodingListItems;
  SetLength(Items, Length(Items) + 1);
  for I := High(Items) downto 1 do
    Items[I] := Items[I - 1];
  Items[0] := T('ui.search.encodingAuto', 'Auto-detect');
  DialogSetListItems(Result, 'search_encoding', Items, AEncodingIdx);
  DialogSetInputValue(Result, 'filter_size_min', AFilters.SizeMin);
  DialogSetInputValue(Result, 'filter_size_max', AFilters.SizeMax);
  DialogSetInputValue(Result, 'filter_date_from', AFilters.DateFrom);
  DialogSetInputValue(Result, 'filter_date_to', AFilters.DateTo);
  DialogSetTriState(Result, 'filter_attr_ro', Ord(AFilters.AttrReadOnly));
  DialogSetTriState(Result, 'filter_attr_hidden', Ord(AFilters.AttrHidden));
  DialogSetTriState(Result, 'filter_attr_system', Ord(AFilters.AttrSystem));
  DialogSetTriState(Result, 'filter_attr_archive', Ord(AFilters.AttrArchive));
  DialogSetLabelText(Result, 'lbl_format', Format(T('ui.search.filterFormat',
    '10K, 1.5M  %s'), [DateToStr(EncodeDate(2026, 10, 27)) + ' [12:00]']));
end;

function BuildPipelineDialog(const ANameItems, ATextItems: TArray<string>;
  ANameIdx, ATextIdx: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogPipeline, Result);
  DialogSetListItems(Result, 'pipe_names', ANameItems, ANameIdx);
  DialogSetListItems(Result, 'pipe_text', ATextItems, ATextIdx);
end;

function BuildCopyMoveDialog(const ATitle, APrompt, ADestPath: string;
  AOverwriteIndex: Integer; APreserveTimestamps: Boolean;
  AOnlyNewer, AFollowSymlinks: Boolean; ARetryIndex: Integer;
  AFilterEnabled: Boolean; const AExcludeMask: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogCopyMove, Result);
  DialogSetTitle(Result, ATitle);
  DialogSetLabelText(Result, 'prompt', APrompt);
  DialogSetInputValue(Result, 'job_dest', ADestPath);
  DialogSetDropDownSelected(Result, 'job_existing', AOverwriteIndex);
  DialogSetDropDownSelected(Result, 'job_retry', ARetryIndex);
  DialogSetCheckbox(Result, 'job_timestamps', APreserveTimestamps);
  DialogSetCheckbox(Result, 'job_only_newer', AOnlyNewer);
  DialogSetCheckbox(Result, 'job_symlinks', AFollowSymlinks);
  DialogSetCheckbox(Result, 'job_filter', AFilterEnabled);
  DialogSetInputValue(Result, 'job_exclude', AExcludeMask);
  DialogSetButtonText(Result, cDlgCmdOk, ATitle);
end;

function BuildPackDialog(const ATitle, APrompt, ADestPath: string;
  ATypeIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogPack, Result);
  DialogSetTitle(Result, ATitle);
  DialogSetLabelText(Result, 'prompt', APrompt);
  DialogSetInputValue(Result, 'job_dest', ADestPath);
  DialogSetDropDownSelected(Result, 'pack_type', ATypeIndex);
  DialogSetButtonText(Result, cDlgCmdOk, ATitle);
end;

function BuildGotoLineDialog(ALine: Integer): TDialogDeclaration;
var
  Options: TInputDialogOptions;
begin
  Options := Default(TInputDialogOptions);
  Options.Layout := idlGotoLine;
  Result := BuildInputDialog('', IntToStr(ALine), [], Options);
end;

function BuildThemeNameDialog(const AName, AStatus: string): TDialogDeclaration;
var
  Options: TInputDialogOptions;
begin
  Options := Default(TInputDialogOptions);
  Options.Layout := idlThemeName;
  Options.Status := AStatus;
  Result := BuildInputDialog('', AName, [], Options);
end;

function BuildEncodingDialog(ACurrent: string): TDialogDeclaration;
var
  Items: TArray<string>;
  Sel, I: Integer;
begin
  RequireDialogResource(cResDialogEncoding, Result);
  Items := TextEncodingListItems;
  Sel := 0;
  for I := 0 to High(Items) do
    if SameText(Items[I], ACurrent) then
    begin
      Sel := I;
      Break;
    end;
  DialogSetListItems(Result, 'encoding', Items, Sel);
end;

function BuildEditFindDialog(const AFind: string; AMatchCase, AWholeWord, ARegex,
  AReverse: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogEditFind, Result);
  DialogSetInputValue(Result, 'find', AFind);
  DialogSetCheckbox(Result, 'opt_case', AMatchCase);
  DialogSetCheckbox(Result, 'opt_words', AWholeWord);
  DialogSetCheckbox(Result, 'opt_regex', ARegex);
  DialogSetCheckbox(Result, 'opt_reverse', AReverse);
end;

function BuildSearchProgressDialog(AReplacing: Boolean;
  const ASubject: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogSearchProgress, Result);
  if AReplacing then
  begin
    DialogSetTitle(Result, T('ui.editor.replaceAskReplace', 'Replace'));
    DialogSetLabelText(Result, 'what', T('ui.editor.replacing', 'Replacing:'));
  end
  else
    DialogSetLabelText(Result, 'what', T('ui.editor.searchingFor', 'Searching for:'));
  DialogSetLabelText(Result, 'subject', '"' + ASubject + '"');
end;

function BuildReplaceAskDialog(const AFind, AReplacement: string; ALineNo: Integer;
  const APre, AHit, APost: string): TDialogDeclaration;
const
  cContextCol = 16;

  procedure Place(const AId, AText: string; ACol: Integer);
  var
    I: Integer;
  begin
    for I := 0 to High(Result.Controls) do
      if SameText(Result.Controls[I].Id, AId) then
      begin
        Result.Controls[I].Text := AText;
        Result.Controls[I].Col := ACol;
        Result.Controls[I].BoxW := Max(Length(AText), 1);
        Break;
      end;
  end;

begin
  RequireDialogResource(cResDialogReplaceAsk, Result);
  DialogSetLabelText(Result, 'cap_find', T('ui.editor.replaceAskFind', 'Find:'));
  DialogSetLabelText(Result, 'val_find', '"' + AFind + '"');
  DialogSetLabelText(Result, 'cap_repl', T('ui.editor.replaceAskWith', 'Replace with:'));
  DialogSetLabelText(Result, 'val_repl', '"' + AReplacement + '"');
  DialogSetLabelText(Result, 'cap_line', T('ui.editor.replaceAskLine', 'Line %d:', [ALineNo]));
  Place('ctx_pre', APre, cContextCol);
  Place('ctx_hit', AHit, cContextCol + Length(APre));
  Place('ctx_post', APost, cContextCol + Length(APre) + Length(AHit));
end;

function BuildReplaceDialog(const AFind, AReplace: string; AMatchCase, AWholeWord,
  ARegex, AReverse: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogReplace, Result);
  DialogSetInputValue(Result, 'find', AFind);
  DialogSetInputValue(Result, 'replace', AReplace);
  DialogSetCheckbox(Result, 'opt_case', AMatchCase);
  DialogSetCheckbox(Result, 'opt_words', AWholeWord);
  DialogSetCheckbox(Result, 'opt_regex', ARegex);
  DialogSetCheckbox(Result, 'opt_reverse', AReverse);
end;

// Keep a component intact if it can fit on a fresh line.
function PathRowEnd(const S: string; AStart, AWidth: Integer): Integer;
var
  Chunk: string;
  Sep, Next, Limit: Integer;
begin
  Chunk := Copy(S, AStart, AWidth + 1);
  Result := AStart + TextFitChars(Chunk, AWidth) - 1;
  if (Result >= Length(S)) or CharInSet(S[Result + 1], ['\', '/']) then
    Exit;
  Sep := LastDelimiter('\/', Copy(S, AStart, Result - AStart + 1));
  if Sep = 0 then
    Exit;
  Next := AStart + Sep;
  Limit := Next;
  while (Limit <= Length(S)) and not CharInSet(S[Limit], ['\', '/']) do
  begin
    Dec(AWidth, CharDisplayWidth(S[Limit]));
    if AWidth < 0 then
      Exit;
    Inc(Limit);
  end;
  Result := Next - 1;
end;

// Reserve the end of the path when the dialog cannot grow any taller.
function PathRowStart(const S: string; AEnd, AWidth: Integer): Integer;
begin
  Result := AEnd + 1;
  while Result > 1 do
  begin
    Dec(AWidth, CharDisplayWidth(S[Result - 1]));
    if AWidth < 0 then
      Break;
    Dec(Result);
  end;
  if InsideUtf16Pair(S, Result - 1) then
    Inc(Result);
end;

procedure LayoutOverwritePath(var D: TDialogDeclaration; const Path: string;
  AreaW, AreaH: Integer);
var
  P, W, I, N, Last, First, FileAt, Col, Row, Head: Integer;
  Starts: TArray<Integer>;
  Box: TDialogControl;
  Prefix: string;
  CompactRow: Integer;

  procedure AddPart(const Text: string; Marked: Boolean);
  var
    C: TDialogControl;
  begin
    if Text = '' then
      Exit;
    C := WithControlBox(MakeLabel(Text), Col, Row, TextDisplayWidth(Text), 1);
    C.Marked := Marked;
    if (Row = Box.Row) and (Col = Box.Col) then
    begin
      C.Id := Box.Id;
      D.Controls[P] := C;
    end
    else
    begin
      SetLength(D.Controls, Length(D.Controls) + 1);
      D.Controls[High(D.Controls)] := C;
    end;
    Inc(Col, C.BoxW);
  end;

begin
  P := 0;
  while (P < Length(D.Controls)) and (D.Controls[P].Id <> 'path') do
    Inc(P);
  if P = Length(D.Controls) then
    Exit;
  Box := D.Controls[P];
  W := Max(4, Box.BoxW - Max(0, D.Width + 2 - AreaW));
  SetLength(Starts, 1 + Max(0, AreaH - 2 - D.Height));
  N := 0;
  FileAt := LastDelimiter('\/', Path) + 1;
  Last := 0;
  repeat
    Starts[N] := Last + 1;
    Last := PathRowEnd(Path, Starts[N], W);
    Inc(N);
  until (Last = Length(Path)) or (N = Length(Starts));

  CompactRow := -1;
  if Last < Length(Path) then
  begin
    CompactRow := N - 1;
    Last := Length(Path);
    while CompactRow > 0 do
    begin
      First := PathRowStart(Path, Last, W);
      if First <= FileAt then
        Break;
      Starts[CompactRow] := First;
      Last := Starts[CompactRow] - 1;
      Dec(CompactRow);
    end;
  end;

  Inc(D.Height, N - 1);
  for I := 0 to High(D.Controls) do
    if D.Controls[I].Row > Box.Row then
      Inc(D.Controls[I].Row, N - 1);
  for I := 0 to N - 1 do
  begin
    First := Starts[I];
    if I < N - 1 then
      Last := Starts[I + 1] - 1
    else
      Last := Length(Path);
    Row := Box.Row + I;
    Col := Box.Col;
    Prefix := '';
    if I = CompactRow then
    begin
      // Keep the name in full before allocating space to the directory prefix.
      Head := W - 1 - TextDisplayWidth(Copy(Path, FileAt, Last - FileAt + 1));
      if Head < 0 then
        First := PathRowStart(Path, Last, W)
      else
      begin
        Prefix := Copy(Path, First, W);
        Prefix := Copy(Prefix, 1, TextFitChars(Prefix, Min(W div 3, Head))) + #$2026;
        First := PathRowStart(Path, Last, W - TextDisplayWidth(Prefix));
      end;
    end;
    AddPart(Prefix + Copy(Path, First, Min(Last + 1, FileAt) - First), False);
    AddPart(Copy(Path, Max(First, FileAt), Last - Max(First, FileAt) + 1), True);
  end;
end;

function BuildTmpDuplicateDialog(const APath: string; AAreaW, AAreaH: Integer): TDialogDeclaration;
begin
  Result := Default(TDialogDeclaration);
  Result.Version := cDialogProtocolV2;
  Result.IsWarning := True;
  Result.Title := T('ui.tmpDuplicate.title', 'Already on the Temporary panel');
  Result.Width := 70;
  Result.Height := 11;
  Result.Controls := [
    WithControlBox(MakeLabel(APath, 'path'), 2, 1, 64, 1),
    WithControlBox(MakeLabel(T('ui.tmpDuplicate.question',
      'Replace the list entry? The item on disk will not change.')), 2, 3, 64, 1),
    WithControlBox(MakeCheckbox('remember',
      TDialog(cResDialogOverwriteAsk, 'remember', 'Remember &choice'), False), 2, 5, 64, 1),
    WithControlBox(MakeButton(cDlgCmdOverwrite,
      TDialog(cResDialogOverwriteAsk, 'overwrite', 'Overwrite'), True), 6, 7, 17, 1),
    WithControlBox(MakeButton(cDlgCmdSkip,
      TDialog(cResDialogOverwriteAsk, 'skip', '&Skip')), 26, 7, 17, 1),
    WithControlBox(MakeButton(cDlgCmdCancel,
      TDialog(cResDialogOverwriteAsk, 'cancel', 'Cancel'), False, True), 46, 7, 16, 1)];
  LayoutOverwritePath(Result, APath, AAreaW, AAreaH);
end;

function BuildOverwriteAskDialog(const APath, ANewLine, AExistingLine: string;
  AAreaW, AAreaH: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogOverwriteAsk, Result);
  Result.IsWarning := True;
  DialogSetLabelText(Result, 'path', APath);
  LayoutOverwritePath(Result, APath, AAreaW, AAreaH);
  DialogSetLabelText(Result, 'new_line', ANewLine);
  DialogSetLabelText(Result, 'existing_line', AExistingLine);
  DialogSetCheckbox(Result, 'remember', False);
end;

// Adds the "Elevate" button after the first button of the dialog's button row
// and spreads the row evenly (the JSON layout has no room for it).
procedure DialogAddElevateButton(var ADecl: TDialogDeclaration);
const
  cGap = 3;
var
  Row, First, I, J, Count, Total, Left: Integer;
  Btn: TDialogControl;
begin
  Row := -1;
  First := -1;
  for I := 0 to High(ADecl.Controls) do
    if ADecl.Controls[I].Kind = dckButton then
    begin
      Row := ADecl.Controls[I].Row;
      First := I;
      Break;
    end;
  if First < 0 then
    Exit;
  Btn := Default(TDialogControl);
  Btn.Kind := dckButton;
  Btn.Id := cDlgCmdElevate;
  Btn.Text := T('ui.job.elevate', '&Elevate');
  Btn.Row := Row;
  Btn.Col := 0;
  Btn.BoxW := Length(Btn.Text) + 4;
  Btn.BoxH := 1;
  SetLength(ADecl.Controls, Length(ADecl.Controls) + 1);
  for J := High(ADecl.Controls) downto First + 2 do
    ADecl.Controls[J] := ADecl.Controls[J - 1];
  ADecl.Controls[First + 1] := Btn;
  Count := 0;
  Total := 0;
  for I := 0 to High(ADecl.Controls) do
    if (ADecl.Controls[I].Kind = dckButton) and (ADecl.Controls[I].Row = Row) then
    begin
      Inc(Count);
      Inc(Total, ADecl.Controls[I].BoxW);
    end;
  Inc(Total, cGap * (Count - 1));
  Left := Max((ADecl.Width - 2 - Total) div 2, 1);
  for I := 0 to High(ADecl.Controls) do
    if (ADecl.Controls[I].Kind = dckButton) and (ADecl.Controls[I].Row = Row) then
    begin
      ADecl.Controls[I].Col := Left;
      Inc(Left, ADecl.Controls[I].BoxW + cGap);
    end;
  // The row grew by a button: widen the frame and center the row again.
  FitDialogToTranslatedText(ADecl);
end;

function BuildDeleteErrorDialog(const AHeadline, APath, AQuestion, AErrorLine: string;
  AOfferPermanent: Boolean; AOfferElevate: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogDeleteError, Result);
  Result.IsWarning := True;
  DialogSetLabelText(Result, 'headline', AHeadline);
  DialogSetLabelText(Result, 'path', APath);
  DialogSetLabelText(Result, 'question', AQuestion);
  DialogSetLabelText(Result, 'error_line', AErrorLine);
  if AOfferPermanent then
    DialogSetButtonText(Result, cDlgCmdDelete, T('ui.deleteError.delete', 'Delete'))
  else
  begin
    DialogSetButtonText(Result, cDlgCmdDelete, T('ui.deleteError.retry', 'Retry'));
    if AQuestion = '' then
      DialogSetLabelText(Result, 'question',
        T('ui.deleteError.retryQuestion', 'Retry permanent delete?'));
  end;
  if AOfferElevate then
    DialogAddElevateButton(Result);
end;

function BuildIOErrorDialog(const AHeadline, APath, AErrorLine: string;
  AOfferElevate: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogIOError, Result);
  Result.IsWarning := True;
  DialogSetLabelText(Result, 'headline', AHeadline);
  DialogSetLabelText(Result, 'path', APath);
  DialogSetLabelText(Result, 'error_line', AErrorLine);
  if AOfferElevate then
    DialogAddElevateButton(Result);
end;

function BuildFolderHistoryDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogFolderHistory, Result);
  DialogFillList(Result, 'folders', AItems, ASelectedIndex, '(empty)');
end;

function BuildJobListDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer; AAfterQueueIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogJobList, Result);
  DialogFillList(Result, 'jobs', AItems, ASelectedIndex, '(no jobs)');
  DialogSetDropDownSelected(Result, 'after_queue', AAfterQueueIndex);
end;

function BuildCommandPaletteDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer; const AQuery: string;
  const ADimmed: TArray<Boolean>): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogCommandPalette, Result);
  DialogFillList(Result, 'commands', AItems, ASelectedIndex,
    T('ui.palette.empty', '(no matches)'));
  DialogSetListDimmed(Result, 'commands', ADimmed);
  DialogSetInputValue(Result, 'query', AQuery);
end;

function BuildFileHistoryDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogFileHistory, Result);
  DialogFillList(Result, 'files', AItems, ASelectedIndex,
    T('ui.fileHistory.empty', '(empty)'));
end;

function BuildCmdHistoryDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogCmdHistory, Result);
  DialogFillList(Result, 'commands', AItems, ASelectedIndex, '(empty)');
end;

function BuildFolderHotlistDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer; const AAccents: TArray<TListAccent>): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogFolderHotlist, Result);
  DialogFillList(Result, 'hotlist', AItems, ASelectedIndex,
    '(empty - Ctrl+Alt+D adds the current directory)');
  DialogSetListAccents(Result, 'hotlist', AAccents);
end;

function BuildWorkspaceLibraryDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer; const ALiveCaption: string;
  const ATitle: string): TDialogDeclaration;
var
  Title: string;
begin
  RequireDialogResource(cResDialogWorkspaces, Result);
  Title := ATitle;
  if Title = '' then
    Title := T('ui.workspaces.dialogTitle', 'Workspaces');
  if ALiveCaption <> '' then
    Title := Title + ' ' + #$2014 + ' ' + ALiveCaption;
  DialogSetTitle(Result, Title);
  // The keys belong to the library list; the pick list (own title) has none.
  if ATitle <> '' then
    DialogSetLabelText(Result, 'wsHint', '');
  DialogFillList(Result, 'workspaces', AItems, ASelectedIndex,
    '(empty - Ins saves the current workspace)');
end;

function BuildSshConnectionsDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogSshConnections, Result);
  DialogFillList(Result, 'connections', AItems, ASelectedIndex,
    '(empty - Ins adds a connection)');
end;

function BuildSshConnectionEditDialog(const AName, AHost: string; APort: Integer;
  const AUser, AIdentityFile: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogSshConnectionEdit, Result);
  DialogSetInputValue(Result, 'name', AName);
  DialogSetInputValue(Result, 'host', AHost);
  DialogSetInputValue(Result, 'port', IntToStr(APort));
  DialogSetInputValue(Result, 'user', AUser);
  DialogSetInputValue(Result, 'identityfile', AIdentityFile);
end;

function BuildAssociationsDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogAssociations, Result);
  DialogFillList(Result, 'associations', AItems, ASelectedIndex,
    '(empty - Ins adds an association)');
end;

function BuildAssociationEditDialog(const AExtension: string; AActionIndex: Integer;
  const ACommand: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogAssociationEdit, Result);
  DialogSetInputValue(Result, 'extension', AExtension);
  DialogSetDropDownSelected(Result, 'action', AActionIndex);
  DialogSetInputValue(Result, 'command', ACommand);
end;

function BuildUserMenuEditDialog(const AHotKey, ACaption, ACommand: string;
  AKindIndex: Integer; AReturnModeIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogUserMenuEdit, Result);
  DialogSetInputValue(Result, 'hotkey', AHotKey);
  DialogSetInputValue(Result, 'caption', ACaption);
  DialogSetInputValue(Result, 'command', ACommand);
  // Dropdown items are user-facing choices, not static captions, so the
  // translation pass skips them; translate here.
  DialogSetListItems(Result, 'kind', [
    T('ui.userMenu.kindCommand', 'Command'),
    T('ui.userMenu.kindSubmenu', 'Submenu'),
    T('ui.userMenu.kindSeparator', 'Separator')], AKindIndex);
  DialogSetListItems(Result, 'return_mode', [
    T('ui.userMenu.returnDefault', 'As in the console options'),
    T('ui.userMenu.returnPanels', 'Return to the panels'),
    T('ui.userMenu.returnStay', 'Stay in the console')], AReturnModeIndex);
end;

function BuildEditLinkDialog(const ALinkPath, ATarget, AKindText: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogEditLink, Result);
  DialogSetLabelText(Result, 'link_path', ALinkPath);
  DialogSetLabelText(Result, 'link_kind', AKindText);
  DialogSetInputValue(Result, 'target', ATarget);
  DialogSetLabelText(Result, 'error', '');
end;

function BuildCreateLinkDialog(const ALinkName, ATarget: string;
  ALinkTypeIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogCreateLink, Result);
  DialogSetInputValue(Result, 'link_name', ALinkName);
  DialogSetInputValue(Result, 'target', ATarget);
  DialogSetDropDownSelected(Result, 'link_type', ALinkTypeIndex);
end;

function BuildSetAttributesDialog(const ASummary, AOwnerNow, AOwnerEdit: string;
  const ACreated, AModified, AAccessed: string): TDialogDeclaration;
var
  I: Integer;
begin
  RequireDialogResource(cResDialogSetAttr, Result);
  DialogSetLabelText(Result, 'summary', ASummary);
  for I := 0 to High(Result.Controls) do
    if Result.Controls[I].Id = 'summary' then
      Result.Controls[I].Accent := True;
  DialogSetLabelText(Result, 'owner_now', AOwnerNow);
  DialogSetInputValue(Result, 'owner', AOwnerEdit);
  DialogSetCheckbox(Result, 'change_owner', False);
  DialogSetCheckbox(Result, 'recurse', False);
  DialogSetInputValue(Result, 'date_created', ACreated);
  DialogSetInputValue(Result, 'date_modified', AModified);
  DialogSetInputValue(Result, 'date_accessed', AAccessed);
  DialogSetLabelText(Result, 'date_error', '');
end;

function BuildSetModeDialog(const ASummary, AOwner, AGroup: string;
  AMode: Integer; AImmutable, AAppendOnly, ANoDump: Boolean): TDialogDeclaration;
var
  I: Integer;
begin
  RequireDialogResource(cResDialogSetMode, Result);
  DialogSetLabelText(Result, 'summary', ASummary);
  for I := 0 to High(Result.Controls) do
    if Result.Controls[I].Id = 'summary' then
      Result.Controls[I].Accent := True;
  DialogSetInputValue(Result, 'mode', FileModeToOctal(AMode));
  DialogSetLabelText(Result, 'mode_now', FileModeToSymbolic(AMode));
  DialogSetLabelText(Result, 'mode_error', '');
  DialogSetInputValue(Result, 'owner', AOwner);
  DialogSetInputValue(Result, 'group', AGroup);
  DialogSetCheckbox(Result, 'flag_immutable', AImmutable);
  DialogSetCheckbox(Result, 'flag_append', AAppendOnly);
  DialogSetCheckbox(Result, 'flag_nodump', ANoDump);
  DialogSetCheckbox(Result, 'recurse', False);
end;

function BuildDirSyncDialog(const ASrcPath, ADstPath, AStatus: string;
  const APreview: TArray<string>; ADryRun: Boolean;
  ATwoWay: Boolean; AByContent: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogDirSync, Result);
  DialogSetLabelText(Result, 'src_path', ASrcPath);
  DialogSetLabelText(Result, 'dst_path', ADstPath);
  DialogSetLabelText(Result, 'status', AStatus);
  DialogFillList(Result, 'preview', APreview, 0, '(none)');
  DialogSetCheckbox(Result, 'dry_run', ADryRun);
  if ATwoWay then
    DialogSetRadio(Result, 'sync_mode', 'twoway')
  else
    DialogSetRadio(Result, 'sync_mode', 'oneway');
  if AByContent then
    DialogSetRadio(Result, 'compare_by', 'bycontent')
  else
    DialogSetRadio(Result, 'compare_by', 'bydate');
end;

function BuildDirSyncOptionsDialog(const ASrcPath, ADstPath: string;
  ATwoWay, AByContent, ASkipJunctions, AUseIgnore, AUseRcj, AUseObsidian: Boolean;
  const AOnly, AExtra: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogDirSyncOpts, Result);
  DialogSetLabelText(Result, 'src_path', ASrcPath);
  DialogSetLabelText(Result, 'dst_path', ADstPath);
  DialogSetRadio(Result, 'sync_mode', IfThen(ATwoWay, 'twoway', 'oneway'));
  DialogSetRadio(Result, 'compare_by', IfThen(AByContent, 'bycontent', 'bydate'));
  DialogSetCheckbox(Result, 'skip_junctions', ASkipJunctions);
  DialogSetCheckbox(Result, 'use_ignore', AUseIgnore);
  DialogSetCheckbox(Result, 'use_rcj', AUseRcj);
  DialogSetCheckbox(Result, 'use_obsidian', AUseObsidian);
  DialogSetInputValue(Result, 'only', AOnly);
  DialogSetInputValue(Result, 'extra', AExtra);
end;

function BuildFileDiffDialog(const ALeftName, ARightName, AStatus: string;
  const ASummary: TArray<string>; const ASwatches: TArray<TListSwatch>;
  const ALines: TArray<string>): TDialogDeclaration;
var
  I, DiffRow, Gap: Integer;
begin
  RequireDialogResource(cResDialogFileDiff, Result);
  DialogSetLabelText(Result, 'left_name', ALeftName);
  DialogSetLabelText(Result, 'right_name', ARightName);
  DialogSetLabelText(Result, 'status', AStatus);
  DialogSetListItems(Result, 'summary', ASummary, 0);
  DialogSetListSwatches(Result, 'summary', ASwatches);
  if Length(ALines) > 0 then
  begin
    DialogSetListItems(Result, 'diff', ALines, 0);
    Exit;
  end;
  // Nothing to list: drop the diff block and pull the footer up.
  I := 0;
  while (I <= High(Result.Controls)) and (Result.Controls[I].Id <> 'diff') do
    Inc(I);
  if I > High(Result.Controls) then
    Exit;
  DiffRow := Result.Controls[I].Row;
  Gap := Result.Controls[I].BoxH;
  Delete(Result.Controls, I, 1);
  for I := 0 to High(Result.Controls) do
    if Result.Controls[I].Row > DiffRow then
      Dec(Result.Controls[I].Row, Gap);
  Dec(Result.Height, Gap);
end;

function BuildCompareGroupDialog(const AStatus: string;
  const AItems: TArray<string>; const ASwatches: TArray<TListSwatch>;
  ASelected: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogCompareGroup, Result);
  DialogSetLabelText(Result, 'status', AStatus);
  DialogSetListItems(Result, 'pairs', AItems, ASelected);
  DialogSetListSwatches(Result, 'pairs', ASwatches);
end;

function BuildColumnsConfigDialog(AShowExt, AShowSize, AShowModified,
  AShowCreated, AShowAccessed, AShowType, AShowAttr: Boolean;
  const AScheme: string; const ASetItems: TArray<string>): TDialogDeclaration;
const
  // Rows the column sets block and the Brief view row on the right use; the
  // footer starts below them.
  cFooterRow = 11;
var
  Cols: TPluginColumns;
  I, Row, Delta: Integer;
  Box, Tmpl: TDialogControl;
begin
  RequireDialogResource(cResDialogColumnsConfig, Result);
  DialogSetCheckbox(Result, 'col_ext', AShowExt);
  DialogSetCheckbox(Result, 'col_size', AShowSize);
  DialogSetCheckbox(Result, 'col_modified', AShowModified);
  DialogSetCheckbox(Result, 'col_created', AShowCreated);
  DialogSetCheckbox(Result, 'col_accessed', AShowAccessed);
  DialogSetCheckbox(Result, 'col_type', AShowType);
  DialogSetCheckbox(Result, 'col_attr', AShowAttr);
  DialogSetListItems(Result, 'sets', ASetItems, 0);
  DialogSetInputValue(Result, 'brief_width', IntToStr(GBriefColumnWidth));
  DialogSetDropDownSelected(Result, 'brief_mode', Ord(GBriefWidthMode));
  Cols := SchemePluginColumns(AScheme);
  Tmpl := Default(TDialogControl);
  for I := 0 to High(Result.Controls) do
    if Result.Controls[I].Id = 'col_attr' then
      Tmpl := Result.Controls[I];
  // Built-in columns the scheme's plugin excluded are dropped; the checkboxes
  // that remain are numbered from the top again, and the plugin ones follow.
  for I := High(Result.Controls) downto 0 do
    if (Copy(Result.Controls[I].Id, 1, 4) = 'col_') and
       not BuiltinColumnAvailable(AScheme, Copy(Result.Controls[I].Id, 5, MaxInt)) then
      Delete(Result.Controls, I, 1);
  Row := 0;
  for I := 0 to High(Result.Controls) do
    if Copy(Result.Controls[I].Id, 1, 4) = 'col_' then
    begin
      Result.Controls[I].Row := Row;
      Inc(Row);
    end;
  for I := 0 to High(Cols) do
  begin
    // The columns of one plugin follow each other under its own heading, so
    // they are told apart from the built-in ones.
    if (I = 0) or (Cols[I].PluginId <> Cols[I - 1].PluginId) then
    begin
      Box := Tmpl;
      Box.Kind := dckLabel;
      Box.Id := 'pcol_hdr_' + IntToStr(I);
      Box.Text := '- ' + Cols[I].PluginId + ' -';
      Box.Accent := True;
      Box.Checked := False;
      Box.Row := Row;
      Inc(Row);
      SetLength(Result.Controls, Length(Result.Controls) + 1);
      Result.Controls[High(Result.Controls)] := Box;
    end;
    Box := Tmpl;
    Box.Id := 'pcol_' + IntToStr(I);
    Box.Text := StringReplace(PluginColumnTitle(Cols[I]), '&', '', [rfReplaceAll]);
    Box.Checked := IsPluginColumnShown(AScheme, Cols[I]);
    Box.Row := Row;
    Inc(Row);
    SetLength(Result.Controls, Length(Result.Controls) + 1);
    Result.Controls[High(Result.Controls)] := Box;
  end;
  // A checkbox column longer than the sets block pushes the footer down; the
  // sets list grows with it and its buttons stay on the last row of the column.
  Delta := Row - cFooterRow;
  if Delta > 0 then
  begin
    for I := 0 to High(Result.Controls) do
      if Result.Controls[I].Row >= cFooterRow then
      begin
        if Copy(Result.Controls[I].Id, 1, 4) <> 'pcol' then
          Inc(Result.Controls[I].Row, Delta);
      end
      else if (Result.Controls[I].Id = 'brief_mode') or
              (Result.Controls[I].Id = 'lbl_brief_mode') or
              (Result.Controls[I].Id = 'brief_width') or
              (Result.Controls[I].Id = 'lbl_brief_width') then
        Inc(Result.Controls[I].Row, Delta)
      else if Result.Controls[I].Id = 'sets' then
        Inc(Result.Controls[I].BoxH, Delta)
      else if Copy(Result.Controls[I].Id, 1, 4) = 'set_' then
        if Result.Controls[I].Kind = dckButton then
          Inc(Result.Controls[I].Row, Delta);
    Inc(Result.Height, Delta);
  end;
end;

function BuildMarkdownColorsDialog: TDialogDeclaration;
begin
  RequireDialogResource(cResDialogMarkdownColors, Result);
end;

function BuildMarkdownImportDialog(const APath: string; APaletteIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogMarkdownImport, Result);
  DialogSetInputValue(Result, 'obs_path', APath);
  DialogSetDropDownSelected(Result, 'obs_palette', APaletteIndex);
end;

function BuildCompareOptionsDialog(AByTime, ABySize, AByContent: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogCompareOpts, Result);
  DialogSetCheckbox(Result, 'by_time', AByTime);
  DialogSetCheckbox(Result, 'by_size', ABySize);
  DialogSetCheckbox(Result, 'by_content', AByContent);
end;

function BuildConfigLocationDialog(const ATitle: string;
  const ALines: TArray<string>; const AOkText: string): TDialogDeclaration;
var
  I, J, Used, Delta, LastRow: Integer;
  Kept: TArray<TDialogControl>;
begin
  RequireDialogResource(cResDialogConfigLocation, Result);
  DialogSetTitle(Result, ATitle);
  Used := Min(Length(ALines), cConfigLocationLines);
  for I := 0 to Used - 1 do
    DialogSetLabelText(Result, 'line' + IntToStr(I + 1), ALines[I]);
  DialogSetButtonText(Result, cDlgCmdOk, AOkText);

  // The text lines that are not needed disappear with their rows: the rule
  // and the buttons move up and the dialog gets shorter.
  Delta := cConfigLocationLines - Used;
  if Delta = 0 then
    Exit;
  LastRow := 0;
  for I := 0 to High(Result.Controls) do
    if Result.Controls[I].Id = 'line' + IntToStr(cConfigLocationLines) then
      LastRow := Result.Controls[I].Row;
  SetLength(Kept, 0);
  for I := 0 to High(Result.Controls) do
  begin
    J := 0;
    if (Result.Controls[I].Kind = dckLabel) and
       (Copy(Result.Controls[I].Id, 1, 4) = 'line') then
      J := StrToIntDef(Copy(Result.Controls[I].Id, 5, MaxInt), 0);
    if J > Used then
      Continue;
    if Result.Controls[I].Row > LastRow then
      Dec(Result.Controls[I].Row, Delta);
    Kept := Kept + [Result.Controls[I]];
  end;
  Result.Controls := Kept;
  Dec(Result.Height, Delta);
end;

function BuildSettingsFileDialog(const ATitle, APrompt, APath: string): TDialogDeclaration;
var
  Options: TInputDialogOptions;
begin
  Options := Default(TInputDialogOptions);
  Options.Layout := idlSettingsFile;
  Result := BuildInputDialog(ATitle, APath, [APrompt], Options);
end;

function BuildExternalToolsDialog(const AViewer, AEditor: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogExternalTools, Result);
  DialogSetInputValue(Result, 'viewer', AViewer);
  DialogSetInputValue(Result, 'editor', AEditor);
end;

function BuildDisplayDialog(const AFontNames: TArray<string>;
  AFontIndex, ASizeIndex, AZoomIndex, ABlinkMsIndex: Integer;
  ABlink, AShowIcons: Boolean; const ANote: string;
  AShadowIndex: Integer;
  ALineSpacing: Boolean; AMarkedRowIndex: Integer;
  ASnapFontSize: Boolean; ATextContrastIndex: Integer;
  ACellWidthExtra, ACellHeightExtra: Integer): TDialogDeclaration;
var
  Fonts: TArray<string>;
  Sel: Integer;
begin
  RequireDialogResource(cResDialogDisplay, Result);
  if Length(AFontNames) = 0 then
  begin
    SetLength(Fonts, 1);
    Fonts[0] := 'Consolas';
    Sel := 0;
  end
  else
  begin
    Fonts := AFontNames;
    Sel := AFontIndex;
    if Sel < 0 then
      Sel := 0;
    if Sel > High(Fonts) then
      Sel := High(Fonts);
  end;
  DialogSetListItems(Result, 'fonts', Fonts, Sel);
  DialogSetListItems(Result, 'font_size', DisplayFontSizeItems, ASizeIndex);
  DialogSetListItems(Result, 'zoom', DisplayZoomItems, AZoomIndex);
  DialogSetListItems(Result, 'blink_ms', DisplayBlinkMsItems, ABlinkMsIndex);
  DialogSetCheckbox(Result, 'blink', ABlink);
  DialogSetCheckbox(Result, 'panel_icons', AShowIcons);
  DialogSetListItems(Result, 'shadows', DisplayShadowItems, AShadowIndex);
  DialogSetListItems(Result, 'marked_rows', DisplayMarkedRowItems, AMarkedRowIndex);
  DialogSetCheckbox(Result, 'line_spacing', ALineSpacing);
  DialogSetCheckbox(Result, 'snap_font_size', ASnapFontSize);
  DialogSetListItems(Result, 'text_contrast', DisplayTextContrastItems, ATextContrastIndex);
  DialogSetListItems(Result, 'cell_w', DisplayCellExtraItems, ACellWidthExtra);
  DialogSetListItems(Result, 'cell_h', DisplayCellExtraItems, ACellHeightExtra);
  DialogSetLabelText(Result, 'font_note', ANote);
end;

function BuildInterfaceDialog(const ALanguageNames: TArray<string>;
  ALanguageIndex: Integer; AShowNotifications: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogInterface, Result);
  DialogSetCheckbox(Result, 'notifications', AShowNotifications);
  DialogFillList(Result, 'language', ALanguageNames, ALanguageIndex, 'English');
end;

function BuildTerminalEnvDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogTerminalEnv, Result);
  DialogFillList(Result, 'profiles', AItems, ASelectedIndex, '(none)');
end;

function BuildTerminalProfileDialog(const ATitles: TArray<string>;
  ASelectedIndex: Integer; const AAccents: TArray<TListAccent>): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogTerminalProfile, Result);
  DialogFillList(Result, 'profiles', ATitles, ASelectedIndex, '(none)');
  DialogSetListAccents(Result, 'profiles', AAccents);
end;

function BuildConsoleProfileDialog(const ATitles: TArray<string>;
  ASelectedIndex: Integer; AStartOnLaunch, ACwdToPanels,
  AProgramsInTerminal: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogConsoleProfile, Result);
  DialogFillList(Result, 'profiles', ATitles, ASelectedIndex, '(none)');
  DialogSetCheckbox(Result, 'start_on_launch', AStartOnLaunch);
  DialogSetCheckbox(Result, 'cwd_to_panels', ACwdToPanels);
  DialogSetCheckbox(Result, 'programs_in_terminal', AProgramsInTerminal);
end;

function BuildPluginListDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogPluginList, Result);
  // An index outside 0..High selects row 0. DialogSetListItems would
  // otherwise clamp it onto the last row.
  DialogFillList(Result, 'plugins', AItems, ASelectedIndex, '(no plugins)', True);
end;

function BuildPluginPermissionsDialog(const ATitle, AIntro, AOverrideText: string;
  AHasOverride, AOverrideOn: Boolean; const APermTexts: TArray<string>;
  const AGranted: TArray<Boolean>): TDialogDeclaration;
const
  cSlots: array[0..2] of string = ('perm_override', 'perm_0', 'perm_1');
  cFirstRuleRow = 5;
  cSecondRuleRow = 7;
var
  Slot, I, J, Row, Shift: Integer;
  Keep: Boolean;
  Text: string;
  On_: Boolean;
begin
  RequireDialogResource(cResDialogPluginPerms, Result);
  if ATitle <> '' then
    DialogSetTitle(Result, ATitle);
  DialogSetLabelText(Result, 'intro', AIntro);
  Row := 3;
  for Slot := 0 to High(cSlots) do
  begin
    Keep := False;
    Text := '';
    On_ := False;
    if Slot = 0 then
    begin
      Keep := AHasOverride;
      Text := AOverrideText;
      On_ := AOverrideOn;
    end
    else if Slot - 1 <= High(APermTexts) then
    begin
      Keep := True;
      Text := APermTexts[Slot - 1];
      if Slot - 1 <= High(AGranted) then
        On_ := AGranted[Slot - 1];
    end;
    for I := High(Result.Controls) downto 0 do
      if SameText(Result.Controls[I].Id, cSlots[Slot]) then
      begin
        if Keep then
        begin
          Result.Controls[I].Text := Text;
          Result.Controls[I].Checked := On_;
          Result.Controls[I].Row := Row;
        end
        else
        begin
          for J := I to High(Result.Controls) - 1 do
            Result.Controls[J] := Result.Controls[J + 1];
          SetLength(Result.Controls, Length(Result.Controls) - 1);
        end;
        Break;
      end;
    if Keep then
      Inc(Row);
  end;
  // The block under the checkboxes (rule, note, rule, buttons) follows the
  // last checkbox row. Without the replacement note it shrinks to one rule,
  // a blank row and the buttons.
  Shift := cFirstRuleRow - Row;
  // Without checkboxes the intro is the only text: a blank row separates it
  // from the top border.
  if Row = 3 then
    for I := 0 to High(Result.Controls) do
      if SameText(Result.Controls[I].Id, 'intro') then
        Result.Controls[I].Row := 1;
  if not AHasOverride then
  begin
    for I := High(Result.Controls) downto 0 do
      if SameText(Result.Controls[I].Id, 'hint') or
         ((Result.Controls[I].Kind = dckLabel) and (Result.Controls[I].Row = cSecondRuleRow)) then
      begin
        for J := I to High(Result.Controls) - 1 do
          Result.Controls[J] := Result.Controls[J + 1];
        SetLength(Result.Controls, Length(Result.Controls) - 1);
      end;
    for I := 0 to High(Result.Controls) do
      if (Result.Controls[I].Kind <> dckCheckbox) and (Result.Controls[I].Row > cSecondRuleRow) then
        Dec(Result.Controls[I].Row, 2);
    Dec(Result.Height, 2);
  end;
  for I := 0 to High(Result.Controls) do
    if (Result.Controls[I].Kind <> dckCheckbox) and (Result.Controls[I].Row >= cFirstRuleRow) then
      Dec(Result.Controls[I].Row, Shift);
  Dec(Result.Height, Shift);
end;

function BuildPluginInfoDialog(const ATitle: string; const ALines: TArray<string>;
  AHasHelp: Boolean): TDialogDeclaration;
var
  I, J: Integer;
begin
  RequireDialogResource(cResDialogPluginInfo, Result);
  if ATitle <> '' then
    DialogSetTitle(Result, ATitle);
  DialogSetListItems(Result, 'info', ALines, 0);
  if AHasHelp then
    Exit;
  // No help page: drop the Help button and centre OK.
  for I := High(Result.Controls) downto 0 do
    if SameText(Result.Controls[I].Id, 'help') then
    begin
      for J := I to High(Result.Controls) - 1 do
        Result.Controls[J] := Result.Controls[J + 1];
      SetLength(Result.Controls, Length(Result.Controls) - 1);
    end
    else if SameText(Result.Controls[I].Id, 'ok') then
      Result.Controls[I].Col := (Result.Width - 2 - Result.Controls[I].BoxW) div 2;
end;

function BuildColorCodingDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer; const ASwatches: TArray<TListSwatch>): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogColorCoding, Result);
  DialogFillList(Result, 'groups', AItems, ASelectedIndex,
    '(no groups - press Ins to add one)');
  DialogSetListSwatches(Result, 'groups', ASwatches);
end;

function BuildColorCodingEditDialog(const AName, AMask: string;
  AApplyToIndex: Integer; AEnabled: Boolean; const APriority, AWhen: string;
  const ANormalFg, ANormalBg, ASelectedFg, ASelectedBg,
  ACurrentFg, ACurrentBg: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogColorCodingEdit, Result);
  DialogSetInputValue(Result, 'cc_name', AName);
  DialogSetInputValue(Result, 'cc_mask', AMask);
  DialogSetDropDownSelected(Result, 'cc_applyto', AApplyToIndex);
  DialogSetCheckbox(Result, 'cc_enabled', AEnabled);
  DialogSetInputValue(Result, 'cc_priority', APriority);
  DialogSetInputValue(Result, 'cc_when', AWhen);
  DialogSetInputValue(Result, 'cc_normal_fg', ANormalFg);
  DialogSetInputValue(Result, 'cc_normal_bg', ANormalBg);
  DialogSetInputValue(Result, 'cc_selected_fg', ASelectedFg);
  DialogSetInputValue(Result, 'cc_selected_bg', ASelectedBg);
  DialogSetInputValue(Result, 'cc_current_fg', ACurrentFg);
  DialogSetInputValue(Result, 'cc_current_bg', ACurrentBg);
end;

function BuildColorPickerDialog(const ATitle: string; AColor: TAlphaColor): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogColorPicker, Result);
  DialogSetTitle(Result, ATitle);
  DialogSetColorPicker(Result, 'picker', AColor);
end;

function BuildDatePickerDialog(const ATitle: string; ADate: TDateTime;
  const ATime: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogDatePicker, Result);
  DialogSetTitle(Result, ATitle);
  DialogSetDatePicker(Result, 'date', ADate);
  DialogSetInputValue(Result, 'time', ATime);
end;

function BuildUpdateOfferDialog(const ANewVersion, ACurrentVersion: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogUpdate, Result);
  DialogSetLabelText(Result, 'message', T('ui.update.offer',
    'Version %s is available (installed: %s).', [ANewVersion, ACurrentVersion]));
  DialogSetLabelText(Result, 'details', T('ui.update.offerDetails', 'Download and install it?'));
end;

function BuildUpdateMessageDialog(const AMessage, ADetails, AOkText: string;
  AShowCancel: Boolean; const ACancelText: string): TDialogDeclaration;
var
  I, J: Integer;
begin
  RequireDialogResource(cResDialogUpdateMsg, Result);
  DialogSetLabelText(Result, 'message', AMessage);
  DialogSetLabelText(Result, 'details', ADetails);
  if AOkText <> '' then
    DialogSetButtonText(Result, cDlgCmdOk, AOkText);
  if AShowCancel then
  begin
    if ACancelText <> '' then
      DialogSetButtonText(Result, cDlgCmdCancel, ACancelText);
    Exit;
  end;
  // Single-button message: drop cancel, centre OK and let Esc close via OK.
  for I := High(Result.Controls) downto 0 do
    if SameText(Result.Controls[I].Id, cDlgCmdCancel) then
    begin
      for J := I to High(Result.Controls) - 1 do
        Result.Controls[J] := Result.Controls[J + 1];
      SetLength(Result.Controls, Length(Result.Controls) - 1);
    end
    else if SameText(Result.Controls[I].Id, cDlgCmdOk) then
    begin
      Result.Controls[I].Col := (Result.Width - 2 - Result.Controls[I].BoxW) div 2;
      Result.Controls[I].IsCancel := True;
    end;
end;

function BuildHideableMessageDialog(const AMessage, ADetails, AHint: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogHideableMsg, Result);
  DialogSetLabelText(Result, 'message', AMessage);
  DialogSetLabelText(Result, 'details', ADetails);
  DialogSetLabelText(Result, 'hint', AHint);
end;

function BuildUpdatesDialog(const ACurrentVersion: string;
  ACheckOnStart, AShowCheckNotice, ADevChannel: Boolean): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogUpdates, Result);
  DialogSetLabelText(Result, 'version', T('ui.update.current', 'Installed version: %s.',
    [ACurrentVersion]));
  DialogSetCheckbox(Result, 'check_on_start', ACheckOnStart);
  DialogSetCheckbox(Result, 'show_check_notice', AShowCheckNotice);
  DialogSetCheckbox(Result, 'dev_channel', ADevChannel);
end;

function BuildAboutDialog: TDialogDeclaration;
var
  Engine, Ver: string;
begin
  RequireDialogResource(cResDialogAbout, Result);

  if Assigned(GGraphicsEngineLabel) then
    Engine := GGraphicsEngineLabel()
  else
    Engine := '';
  DialogSetLabelText(Result, 'lbl_skia', Engine);
{$IFNDEF MSWINDOWS}
  DialogSetLabelText(Result, 'lbl_pty',
    T('ui.about.platformLinux', 'Platform: Linux x64 | PTY Persistent Shell'));
{$ENDIF}

  Ver := AppVersionString;
  if Ver = '' then
    Ver := '?';
  DialogSetLabelText(Result, 'lbl_version', T('ui.about.version', 'Version %s', [Ver]));
  // RequireDialogResource already fitted the English JSON captions. These two
  // lines are longer in translation, so measure them again or the single-row
  // label clips (DrawLabel keeps only the first wrapped line).
  if not SameText(CurrentLocale, 'en') then
    FitDialogToTranslatedText(Result);
end;

function BuildKeymapDialog(const AItems: TArray<string>;
  ASelectedIndex: Integer): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogKeymap, Result);
  DialogFillList(Result, 'actions', AItems, ASelectedIndex, '(no actions)');
end;

function BuildKeymapEditDialog(const AActionName, AKeysText,
  AStatus: string): TDialogDeclaration;
var
  Options: TInputDialogOptions;
begin
  Options := Default(TInputDialogOptions);
  Options.Layout := idlKeymap;
  Result := BuildInputDialog('', AKeysText, [], Options);
  DialogSetLabelText(Result, 'km_action', T('ui.keymap.editAction', 'Action: %s', [AActionName]));
  DialogSetLabelText(Result, 'km_status', AStatus);
end;

end.

unit uSession;

{ Persist Dual Panel session + zoom as JSON. Corrupt/missing files
  fall back to the built-in default session without blocking startup. }

interface

uses
  System.SysUtils,
  uDualPanelTypes, uPanelColumns, uDisplaySettings;

const
  cSessionVersion = 1;

type
  TMtnWindowBounds = record
    Left: Single;
    Top: Single;
    Width: Single;
    Height: Single;
    Maximized: Boolean;
    Valid: Boolean; // False = omit / ignore (old sessions)
    /// <summary>Windows monitor device name (e.g. '\\.\DISPLAY1') the window
    /// was on when saved; '' = unknown (old sessions) - falls back to the
    /// primary-monitor clamp in TMainForm.ApplySessionWindow.</summary>
    Display: string;
  end;

  TMtnSession = record
    Version: Integer;
    Zoom: Single;
    Window: TMtnWindowBounds;
    Panels: TDualPanelWindowState;
    BackgroundConsoleProfile: string; // profile for Ctrl+O background console
    ConsoleRestartOnExit: Boolean; // auto-restart the Ctrl+O background console's shell when it exits
    TerminalCloseOnExit: Boolean;  // close a Ctrl+Shift+N terminal tab when its shell exits
    ProgramsInTerminal: Boolean;   // Enter on a console program in a panel runs it in a terminal tab
    AutoSyncConsoleCwd: Boolean;   // auto-cd the background console whenever the active panel navigates
    ConsoleCwdToPanels: Boolean;   // the active panel follows a folder change made by commands in the background console
    /// <summary>When True, FormCreate starts the Ctrl+O shell immediately.
    /// When False (default), the shell starts on the first Ctrl+O or the
    /// first command submitted from the Dual Panel command line.</summary>
    ConsoleStartOnLaunch: Boolean;
    /// <summary>Id of the theme (uThemeRegistry): a built-in id such as 'NDN',
    /// or the file name of a user theme. '' = unspecified - caller falls back
    /// to the default theme.</summary>
    ThemeName: string;
    /// <summary>Per-file coloring file of earlier versions (in the config dir,
    /// 'NDNtheme.json' when blank). Only read, so the file can be imported as
    /// a user theme (uThemeRegistry.ImportLegacyFiles); never written.</summary>
    ThemeFile: string;
    /// <summary>Which plugin columns each scheme shows, as the JSON object of
    /// uPluginColumns.SchemeColumnSelectionsToJson; '' = none chosen.</summary>
    PluginColumns: string;
    /// <summary>Id of the last saved/restored ws:/// snapshot. '' = none.</summary>
    LastWorkspaceId: string;
    /// <summary>On startup, load LastWorkspaceId into the live ws:/// store.</summary>
    RestoreWorkspaceOnStart: Boolean;
    /// <summary>Display font family. '' = PreferMonoFontFamily.</summary>
    FontName: string;
    /// <summary>Second family for the characters FontName lacks. '' = system choice.</summary>
    FallbackFont: string;
    FontSize: Single;
    CursorBlink: Boolean;
    CursorBlinkMs: Integer;
    ShowPanelIcons: Boolean;
    ShowNotifications: Boolean;
    ShowKeyHints: Boolean;         // short key hints for the state the program is in (uKeyHints)
    KeyHintsSeen: Integer;         // bit set of the hints already shown (TKeyHintTracker.Seen)
    FeatureTipRuns: Integer;       // runs counted for the feature tips (uFeatureTips)
    FeatureTipUsed: Integer;       // bit set of the features already used
    FeatureTipShown: Integer;      // bit set of the feature tips already shown
    ShowTitleBar: Boolean;
    ShowMenuBar: Boolean;
    FileDrag: Boolean;
    CreateNameMode: TCreateNameMode;
    AltOpensMenu: Boolean;
    MenuHighlight: TMenuHighlight;
    ConfirmExit: Boolean;
    EditorAutoIndent: Boolean;
    EditorAutoWrap: Boolean;
    EditorTabSpaces: Boolean;
    EditorReflowWidth: Integer;
    EditorTabWidth: Integer;
    ToastMs: Integer;
    HintsOnFocus: Boolean;
    HintsOnHover: Boolean;
    ExactSelectionSize: Boolean;
    /// <summary>uDisplaySettings.GDirSlash.</summary>
    DirSlash: Boolean;
    /// <summary>uDisplaySettings.GMarkLinks.</summary>
    MarkLinks: Boolean;
    /// <summary>uDisplaySettings.NdnFooter.</summary>
    NdnFooter: Boolean;
    /// <summary>Idle minutes before the screensaver (uScreenSaver.GSaverMinutes); 0 = off.</summary>
    SaverMinutes: Integer;
    /// <summary>Id of the chosen screensaver picture (uScreenSaver.GSaverId).</summary>
    SaverId: string;
    /// <summary>A random picture at every start (uScreenSaver.GSaverRandom).</summary>
    SaverRandom: Boolean;
    CaretUnderline: Boolean;
    /// <summary>uTerminalTypes.GEdgeBorders.</summary>
    EdgeBorders: Boolean;
    /// <summary>uDisplaySettings.PassiveCursor.</summary>
    PassiveCursor: Boolean;
    /// <summary>uDisplaySettings.ColumnSeparators.</summary>
    ColumnSeparators: Boolean;
    ShowColumnHeaders: Boolean;
    ShowSortLetter: Boolean;
    /// <summary>uPanelColumns.GBriefColumnWidth.</summary>
    BriefColumnWidth: Integer;
    BriefWidthMode: TBriefWidthMode;
    ShowKeyBar: Boolean;
    ShowStatusLine: Boolean;
    /// <summary>uDisplaySettings.ShadowStyleId: 'classic' / 'soft' / 'none'.</summary>
    ShadowStyle: string;
    /// <summary>uDisplaySettings.MarkedRowStyleId: 'text' / 'band'.</summary>
    MarkedRows: string;
    LineSpacing: Boolean;
    /// <summary>Display "snap font size to device pixels".</summary>
    SnapFontSize: Boolean;
    /// <summary>Display "text contrast" level, 0..3.</summary>
    TextContrast: Integer;
    /// <summary>Display "cell width / height": extra device pixels, 0..4.</summary>
    CellWidthExtra: Integer;
    CellHeightExtra: Integer;
    /// <summary>Options > Console: uConsoleSettings values.</summary>
    ConsoleScrollback: Integer;
    ConsoleConfirmPaste: Boolean;
    ConsoleTrimCopy: Boolean;
    ConsoleTrimPaste: Boolean;
    ConsoleReturnToPanels: Boolean;
    ConsoleBackgroundShowMs: Integer;
    /// <summary>Editor / viewer Find and Replace options (uEditorSearch).</summary>
    EditorSearchCase: Boolean;
    EditorSearchWords: Boolean;
    EditorSearchRegex: Boolean;
    SelectFolders: Boolean;
    PackInSamePanel: Boolean;
    /// <summary>Backspace on an empty command line in a drive root opens the drive menu.</summary>
    BackspaceDriveMenu: Boolean;
    /// <summary>Picking a drive opens the other panel's folder when it is on that drive.</summary>
    DriveToOtherFolder: Boolean;
    /// <summary>Space on an empty command line toggles the selection and moves down, like Insert.</summary>
    SpaceSelects: Boolean;
    VimKeys: Boolean;
    /// <summary>Enter opens a registered file type with the OS program
    /// (see TDisplaySettings.ShellOpenRegistered).</summary>
    ShellOpenRegistered: Boolean;
    /// <summary>Typing on a file panel keeps the focus there (see TDisplaySettings).</summary>
    KeepPanelFocus: Boolean;
    EmptyClickToLast: Boolean;
    WheelScrollsList: Boolean;
    DescriptionFiles, FolderMasks: string;
    /// <summary>Ctrl+Enter keeps the focus on the panel (see TDisplaySettings).</summary>
    CtrlEnterKeepFocus: Boolean;
    /// <summary>Alt quick search stays open after Alt is released (see TDisplaySettings).</summary>
    StickyQuickSearch: Boolean;
    /// <summary>An emptied quick search stays open (see TDisplaySettings).</summary>
    QuickSearchKeepEmpty: Boolean;
    /// <summary>Quick search filters the panel (see TDisplaySettings).</summary>
    QuickSearchFilter: Boolean;
    /// <summary>The filter survives entering a folder (see TDisplaySettings).</summary>
    QuickSearchKeepFilter: Boolean;
    QuickSearchFuzzy: Boolean;
    /// <summary>uStrings.pas locale code. '' = English.</summary>
    Language: string;
  end;

function DefaultSessionFilePath: string;
function TryLoadSession(const APath: string; out ASession: TMtnSession): Boolean;
function SaveSession(const APath: string; const ASession: TMtnSession): Boolean;
function SessionIsUsable(const ASession: TMtnSession): Boolean;

implementation

uses
  uDescriptIon,
  System.Classes, System.Generics.Collections, System.IOUtils, System.JSON,
  System.Math, uFeatureTips, uConfigLocation, uConsoleSettings, uScreenSaver, uVfsUtils;

const
  cCreateNameIds: array[TCreateNameMode] of string = ('history', 'empty', 'cursor', 'standard');
  cBriefWidthIds: array[TBriefWidthMode] of string = ('manual', 'auto', 'autoMin');
  cMenuHighlightIds: array[TMenuHighlight] of string = ('always', 'active', 'never');

function BriefWidthModeFromId(const AId: string; AAutoWidth: Boolean): TBriefWidthMode;
var
  Mode: TBriefWidthMode;
begin
  for Mode := Low(TBriefWidthMode) to High(TBriefWidthMode) do
    if SameText(AId, cBriefWidthIds[Mode]) then
      Exit(Mode);
  if AAutoWidth then
    Exit(bwmAutoMin);
  Result := bwmManual;
end;

function MenuHighlightFromId(const AId: string): TMenuHighlight;
var
  Mode: TMenuHighlight;
begin
  for Mode := Low(TMenuHighlight) to High(TMenuHighlight) do
    if SameText(AId, cMenuHighlightIds[Mode]) then
      Exit(Mode);
  Result := mhActive;
end;

function CreateNameModeFromId(const AId: string): TCreateNameMode;
var
  Mode: TCreateNameMode;
begin
  for Mode := Low(TCreateNameMode) to High(TCreateNameMode) do
    if SameText(AId, cCreateNameIds[Mode]) then
      Exit(Mode);
  Result := cnHistory;
end;

function DefaultSessionFilePath: string;
begin
  Result := GetConfigFilePath('session.json');
end;

function JsonStr(O: TJSONObject; const AName, ADefault: string): string;
var
  V: TJSONValue;
begin
  Result := ADefault;
  if O = nil then
    Exit;
  V := O.GetValue(AName);
  if V is TJSONString then
    Result := TJSONString(V).Value;
end;

function JsonInt(O: TJSONObject; const AName: string; ADefault: Integer): Integer;
var
  V: TJSONValue;
begin
  Result := ADefault;
  if O = nil then
    Exit;
  V := O.GetValue(AName);
  if V is TJSONNumber then
    Result := TJSONNumber(V).AsInt
  else if V is TJSONString then
    Result := StrToIntDef(TJSONString(V).Value, ADefault);
end;

function JsonFloat(O: TJSONObject; const AName: string; ADefault: Single): Single;
var
  V: TJSONValue;
begin
  Result := ADefault;
  if O = nil then
    Exit;
  V := O.GetValue(AName);
  if V is TJSONNumber then
    Result := TJSONNumber(V).AsDouble
  else if V is TJSONString then
    Result := StrToFloatDef(TJSONString(V).Value, ADefault);
end;

function JsonBool(O: TJSONObject; const AName: string; ADefault: Boolean): Boolean;
var
  V: TJSONValue;
  S: string;
begin
  Result := ADefault;
  if O = nil then
    Exit;
  V := O.GetValue(AName);
  if V is TJSONTrue then
    Result := True
  else if V is TJSONFalse then
    Result := False
  else if V is TJSONString then
  begin
    S := LowerCase(TJSONString(V).Value);
    if (S = '1') or (S = 'true') or (S = 'yes') then
      Result := True
    else if (S = '0') or (S = 'false') or (S = 'no') then
      Result := False;
  end
  else if V is TJSONNumber then
    Result := TJSONNumber(V).AsInt <> 0;
end;

function TabToJson(const ATab: TTab): TJSONObject;
var
  Hist, Sel: TJSONArray;
  S: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', TJSONNumber.Create(ATab.Id));
  Result.AddPair('title', ATab.Title);
  if ATab.AliasName <> '' then
    Result.AddPair('alias', ATab.AliasName);
  if ATab.ColorIndex in [1..6] then
    Result.AddPair('tabColor', TJSONNumber.Create(ATab.ColorIndex));
  if ATab.TreePath <> '' then
  begin
    Result.AddPair('treePath', ATab.TreePath);
    Hist := TJSONArray.Create;
    for S in ATab.TreeBranches do Hist.Add(S);
    Result.AddPair('treeBranches', Hist);
  end;
  Result.AddPair('uri', ATab.CurrentURI);
  Result.AddPair('cursor', TJSONNumber.Create(ATab.CursorIndex));
  Result.AddPair('scroll', TJSONNumber.Create(ATab.ScrollOffset));
  Result.AddPair('historyIndex', TJSONNumber.Create(ATab.HistoryIndex));
  if ATab.Locked then
    Result.AddPair('locked', TJSONBool.Create(True));
  Hist := TJSONArray.Create;
  for S in ATab.History do
    Hist.Add(S);
  Result.AddPair('history', Hist);
  Sel := TJSONArray.Create;
  for S in ATab.SelectedURIs do
    Sel.Add(S);
  Result.AddPair('selected', Sel);
end;

function CustomColumnsToJson(const AConfig: TCustomColumnsConfig): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('ext', TJSONBool.Create(AConfig.ShowExt));
  Result.AddPair('size', TJSONBool.Create(AConfig.ShowSize));
  Result.AddPair('modified', TJSONBool.Create(AConfig.ShowModified));
  Result.AddPair('created', TJSONBool.Create(AConfig.ShowCreated));
  Result.AddPair('accessed', TJSONBool.Create(AConfig.ShowAccessed));
  Result.AddPair('type', TJSONBool.Create(AConfig.ShowType));
  Result.AddPair('attr', TJSONBool.Create(AConfig.ShowAttr));
end;

function CustomColumnsFromJson(O: TJSONObject;
  const ABase: TCustomColumnsConfig): TCustomColumnsConfig;
begin
  Result := ABase;
  if O = nil then
    Exit;
  Result.ShowExt := JsonBool(O, 'ext', Result.ShowExt);
  Result.ShowSize := JsonBool(O, 'size', Result.ShowSize);
  Result.ShowModified := JsonBool(O, 'modified', Result.ShowModified);
  Result.ShowCreated := JsonBool(O, 'created', Result.ShowCreated);
  Result.ShowAccessed := JsonBool(O, 'accessed', Result.ShowAccessed);
  Result.ShowType := JsonBool(O, 'type', Result.ShowType);
  Result.ShowAttr := JsonBool(O, 'attr', Result.ShowAttr);
end;

function PanelToJson(const APanel: TPanelState): TJSONObject;
var
  Tabs: TJSONArray;
  Dirs: TJSONObject;
  I: Integer;
  L: Char;
begin
  Result := TJSONObject.Create;
  Result.AddPair('activeTab', TJSONNumber.Create(APanel.ActiveTabIndex));
  Result.AddPair('columnMode', PanelColumnModeName(APanel.ColumnMode));
  Result.AddPair('customColumns', CustomColumnsToJson(APanel.CustomColumns));
  Result.AddPair('sortColumn', PanelSortColumnName(APanel.SortColumn));
  Result.AddPair('sortDescending', TJSONBool.Create(APanel.SortDescending));
  if (APanel.SortColumn = pscPlugin) and (APanel.SortPluginId <> '') then
    Result.AddPair('sortPluginColumn', APanel.SortPluginId);
  if APanel.SortByPriority then
    Result.AddPair('sortByPriority', TJSONBool.Create(True));
  case APanel.GroupBy of
    pgbType: Result.AddPair('groupBy', 'type');
    pgbDate: Result.AddPair('groupBy', 'date');
  end;
  Result.AddPair('showHidden', TJSONBool.Create(APanel.ShowHiddenFiles));
  if APanel.ViewKind = pvkInfo then
    Result.AddPair('viewKind', 'info')
  else
    Result.AddPair('viewKind', 'files');
  Tabs := TJSONArray.Create;
  for I := 0 to High(APanel.Tabs) do
    Tabs.Add(TabToJson(APanel.Tabs[I]));
  Result.AddPair('tabs', Tabs);
  Dirs := TJSONObject.Create;
  for L := 'A' to 'Z' do
    if APanel.DriveDirs[L] <> '' then
      Dirs.AddPair(string(L), APanel.DriveDirs[L]);
  Result.AddPair('driveDirs', Dirs);
end;

function WorkspaceToJson(const AWs: TDualPanelWorkspaceTab): TJSONObject;
var
  Side: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', TJSONNumber.Create(AWs.Id));
  Result.AddPair('title', AWs.Title);
  if AWs.State.ActiveSide = psRight then
    Side := 'right'
  else
    Side := 'left';
  Result.AddPair('activeSide', Side);
  Result.AddPair('leftVisible', TJSONBool.Create(AWs.State.LeftVisible));
  Result.AddPair('rightVisible', TJSONBool.Create(AWs.State.RightVisible));
  if AWs.State.SplitShift <> 0 then
    Result.AddPair('splitShift', TJSONNumber.Create(AWs.State.SplitShift));
  Result.AddPair('left', PanelToJson(AWs.State.LeftPanel));
  Result.AddPair('right', PanelToJson(AWs.State.RightPanel));
end;

function TabFromJson(O: TJSONObject): TTab;
var
  Arr: TJSONArray;
  I: Integer;
  V: TJSONValue;
begin
  Result := MakeTab(
    Cardinal(Max(JsonInt(O, 'id', 0), 0)),
    JsonStr(O, 'title', 'tab'),
    JsonStr(O, 'uri', ''));
  Result.CursorIndex := Max(JsonInt(O, 'cursor', 0), 0);
  Result.ScrollOffset := Max(JsonInt(O, 'scroll', 0), 0);
  Result.HistoryIndex := Max(JsonInt(O, 'historyIndex', 0), 0);
  Result.AliasName := Trim(JsonStr(O, 'alias', ''));
  Result.TreePath := JsonStr(O, 'treePath', '');
  V := O.GetValue('treeBranches');
  if (Result.TreePath <> '') and (V is TJSONArray) then
  begin
    Arr := TJSONArray(V);
    SetLength(Result.TreeBranches, Min(Arr.Count, 256));
    for I := 0 to High(Result.TreeBranches) do
      if Arr.Items[I] is TJSONString then
        Result.TreeBranches[I] := Arr.Items[I].Value;
  end;
  Result.ColorIndex := JsonInt(O, 'tabColor', 0);
  if not (Result.ColorIndex in [1..6]) then
    Result.ColorIndex := 0;
  Result.Locked := (O.GetValue('locked') is TJSONBool) and TJSONBool(O.GetValue('locked')).AsBoolean;

  SetLength(Result.History, 0);
  V := O.GetValue('history');
  if V is TJSONArray then
  begin
    Arr := TJSONArray(V);
    SetLength(Result.History, Arr.Count);
    for I := 0 to Arr.Count - 1 do
      if Arr.Items[I] is TJSONString then
        Result.History[I] := TJSONString(Arr.Items[I]).Value
      else
        Result.History[I] := '';
  end;
  if Length(Result.History) = 0 then
  begin
    SetLength(Result.History, 1);
    Result.History[0] := Result.CurrentURI;
    Result.HistoryIndex := 0;
  end
  else if Result.HistoryIndex > High(Result.History) then
    Result.HistoryIndex := High(Result.History);

  if Result.CurrentURI = '' then
    Result.CurrentURI := Result.History[Result.HistoryIndex];

  SetLength(Result.SelectedURIs, 0);
  V := O.GetValue('selected');
  if V is TJSONArray then
  begin
    Arr := TJSONArray(V);
    SetLength(Result.SelectedURIs, Arr.Count);
    for I := 0 to Arr.Count - 1 do
      if Arr.Items[I] is TJSONString then
        Result.SelectedURIs[I] := TJSONString(Arr.Items[I]).Value
      else
        Result.SelectedURIs[I] := '';
  end;
end;

function PanelFromJson(O: TJSONObject;
  const ADefaultColumns: TCustomColumnsConfig): TPanelState;
var
  V: TJSONValue;
  Arr: TJSONArray;
  Dirs: TJSONObject;
  I: Integer;
  L: Char;
  Key, Val: string;
begin
  Result.ActiveTabIndex := 0;
  Result.ColumnMode := pcmFull;
  Result.CustomColumns := ADefaultColumns;
  Result.SortColumn := pscNone;
  Result.SortDescending := False;
  Result.SortByPriority := False;
  Result.GroupBy := pgbNone;
  Result.ViewKind := pvkFiles;
  Result.ShowHiddenFiles := True;
  SetLength(Result.Tabs, 0);
  ClearPanelDriveDirs(Result.DriveDirs);
  if O = nil then
    Exit;
  Result.ActiveTabIndex := Max(JsonInt(O, 'activeTab', 0), 0);
  if not TryPanelColumnModeFromName(JsonStr(O, 'columnMode', 'Full'), Result.ColumnMode) then
    Result.ColumnMode := pcmFull;
  V := O.GetValue('customColumns');
  if V is TJSONObject then
    Result.CustomColumns := CustomColumnsFromJson(TJSONObject(V), ADefaultColumns);
  if not TryPanelSortColumnFromName(JsonStr(O, 'sortColumn', 'None'), Result.SortColumn) then
    Result.SortColumn := pscNone;
  Result.SortDescending := JsonBool(O, 'sortDescending', False);
  Result.SortByPriority := JsonBool(O, 'sortByPriority', False);
  if SameText(JsonStr(O, 'groupBy', ''), 'type') then
    Result.GroupBy := pgbType
  else if SameText(JsonStr(O, 'groupBy', ''), 'date') then
    Result.GroupBy := pgbDate;
  Result.SortPluginId := JsonStr(O, 'sortPluginColumn', '');
  if (Result.SortColumn = pscPlugin) and (Result.SortPluginId = '') then
    Result.SortColumn := pscNone;
  if Result.SortColumn <> pscPlugin then
    Result.SortPluginId := '';
  if Result.SortColumn = pscNone then
    Result.SortDescending := False;
  if SameText(JsonStr(O, 'viewKind', 'files'), 'info') then
    Result.ViewKind := pvkInfo
  else
    Result.ViewKind := pvkFiles;
  Result.ShowHiddenFiles := JsonBool(O, 'showHidden', True);
  V := O.GetValue('tabs');
  if not (V is TJSONArray) then
    Exit;
  Arr := TJSONArray(V);
  SetLength(Result.Tabs, Arr.Count);
  for I := 0 to Arr.Count - 1 do
    if Arr.Items[I] is TJSONObject then
      Result.Tabs[I] := TabFromJson(TJSONObject(Arr.Items[I]))
    else
      Result.Tabs[I] := MakeTab(0, 'tab', '');
  if Length(Result.Tabs) = 0 then
    Exit;
  if Result.ActiveTabIndex > High(Result.Tabs) then
    Result.ActiveTabIndex := 0;
  V := O.GetValue('driveDirs');
  if V is TJSONObject then
  begin
    Dirs := TJSONObject(V);
    for I := 0 to Dirs.Count - 1 do
    begin
      Key := Dirs.Pairs[I].JsonString.Value;
      if (Length(Key) = 1) and (UpCase(Key[1]) >= 'A') and (UpCase(Key[1]) <= 'Z') then
      begin
        L := UpCase(Key[1]);
        if Dirs.Pairs[I].JsonValue is TJSONString then
          Val := TJSONString(Dirs.Pairs[I].JsonValue).Value
        else
          Val := '';
        if Val <> '' then
          Result.DriveDirs[L] := Val;
      end;
    end;
  end;
  SeedPanelDriveDirs(Result);
end;

function WorkspaceFromJson(O: TJSONObject;
  const ADefaultColumns: TCustomColumnsConfig): TDualPanelWorkspaceTab;
var
  Side: string;
  V: TJSONValue;
begin
  Result.Id := Cardinal(Max(JsonInt(O, 'id', 0), 0));
  Result.Title := JsonStr(O, 'title', 'Workspace');
  Result.Kind := wkPanels;
  Result.DocURI := '';
  Result.ViewOnly := False;
  Result.OriginWorkspaceId := Cardinal(Max(JsonInt(O, 'originWorkspaceId', 0), 0));
  Side := LowerCase(JsonStr(O, 'activeSide', 'left'));
  if Side = 'right' then
    Result.State.ActiveSide := psRight
  else
    Result.State.ActiveSide := psLeft;
  Result.State.LeftVisible := JsonBool(O, 'leftVisible', True);
  Result.State.RightVisible := JsonBool(O, 'rightVisible', True);
  Result.State.SplitShift := EnsureRange(JsonInt(O, 'splitShift', 0), -cMaxSplitShift, cMaxSplitShift);
  if not Result.State.LeftVisible and not Result.State.RightVisible then
  begin
    Result.State.LeftVisible := True;
    Result.State.RightVisible := True;
  end;
  V := O.GetValue('left');
  if V is TJSONObject then
    Result.State.LeftPanel := PanelFromJson(TJSONObject(V), ADefaultColumns)
  else
  begin
    Result.State.LeftPanel.ActiveTabIndex := 0;
    SetLength(Result.State.LeftPanel.Tabs, 0);
  end;
  V := O.GetValue('right');
  if V is TJSONObject then
    Result.State.RightPanel := PanelFromJson(TJSONObject(V), ADefaultColumns)
  else
  begin
    Result.State.RightPanel.ActiveTabIndex := 0;
    SetLength(Result.State.RightPanel.Tabs, 0);
  end;
end;

function SessionIsUsable(const ASession: TMtnSession): Boolean;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Result := False;
  if ASession.Version < 1 then
    Exit;
  if Length(ASession.Panels.WorkspaceTabs) = 0 then
    Exit;
  if (ASession.Panels.ActiveWorkspaceIndex < 0) or
     (ASession.Panels.ActiveWorkspaceIndex > High(ASession.Panels.WorkspaceTabs)) then
    Exit;
  for Ws in ASession.Panels.WorkspaceTabs do
  begin
    if Length(Ws.State.LeftPanel.Tabs) = 0 then
      Exit;
    if Length(Ws.State.RightPanel.Tabs) = 0 then
      Exit;
    if ActiveTab(Ws.State.LeftPanel).CurrentURI = '' then
      Exit;
    if ActiveTab(Ws.State.RightPanel).CurrentURI = '' then
      Exit;
  end;
  Result := True;
end;

function WindowToJson(const AWindow: TMtnWindowBounds): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('left', TJSONNumber.Create(AWindow.Left));
  Result.AddPair('top', TJSONNumber.Create(AWindow.Top));
  Result.AddPair('width', TJSONNumber.Create(AWindow.Width));
  Result.AddPair('height', TJSONNumber.Create(AWindow.Height));
  Result.AddPair('maximized', TJSONBool.Create(AWindow.Maximized));
  if AWindow.Display <> '' then
    Result.AddPair('display', AWindow.Display);
end;

function WindowFromJson(O: TJSONObject): TMtnWindowBounds;
var
  V: TJSONValue;
begin
  Result.Valid := False;
  Result.Left := 0;
  Result.Top := 0;
  Result.Width := 0;
  Result.Height := 0;
  Result.Maximized := False;
  Result.Display := '';
  if O = nil then
    Exit;
  Result.Left := JsonFloat(O, 'left', 0);
  Result.Top := JsonFloat(O, 'top', 0);
  Result.Width := JsonFloat(O, 'width', 0);
  Result.Height := JsonFloat(O, 'height', 0);
  Result.Display := JsonStr(O, 'display', '');
  V := O.GetValue('maximized');
  if V is TJSONBool then
    Result.Maximized := TJSONBool(V).AsBoolean
  else
    Result.Maximized := JsonInt(O, 'maximized', 0) <> 0;
  Result.Valid := (Result.Width >= 200) and (Result.Height >= 160);
end;

function SaveSession(const APath: string; const ASession: TMtnSession): Boolean;
var
  Root: TJSONObject;
  Workspaces: TJSONArray;
  V: TJSONValue;
  I: Integer;
  Dir, Text: string;
begin
  Result := False;
  Root := TJSONObject.Create;
  try
    try
      Root.AddPair('version', TJSONNumber.Create(cSessionVersion));
      Root.AddPair('zoom', TJSONNumber.Create(ASession.Zoom));
      if ASession.Window.Valid then
        Root.AddPair('window', WindowToJson(ASession.Window));
      Root.AddPair('activeWorkspace',
        TJSONNumber.Create(ASession.Panels.ActiveWorkspaceIndex));
      Workspaces := TJSONArray.Create;
      for I := 0 to High(ASession.Panels.WorkspaceTabs) do
        Workspaces.Add(WorkspaceToJson(ASession.Panels.WorkspaceTabs[I]));
      Root.AddPair('workspaces', Workspaces);
      if ASession.BackgroundConsoleProfile <> '' then
        Root.AddPair('backgroundConsoleProfile', ASession.BackgroundConsoleProfile);
      Root.AddPair('consoleRestartOnExit', TJSONBool.Create(ASession.ConsoleRestartOnExit));
      Root.AddPair('terminalCloseOnExit', TJSONBool.Create(ASession.TerminalCloseOnExit));
      Root.AddPair('programsInTerminal', TJSONBool.Create(ASession.ProgramsInTerminal));
      Root.AddPair('autoSyncConsoleCwd', TJSONBool.Create(ASession.AutoSyncConsoleCwd));
      Root.AddPair('consoleCwdToPanels', TJSONBool.Create(ASession.ConsoleCwdToPanels));
      Root.AddPair('consoleStartOnLaunch', TJSONBool.Create(ASession.ConsoleStartOnLaunch));
      if ASession.ThemeName <> '' then
        Root.AddPair('theme', ASession.ThemeName);
      if ASession.ThemeFile <> '' then
        Root.AddPair('themeFile', ASession.ThemeFile);
      if ASession.PluginColumns <> '' then
      begin
        V := TJSONObject.ParseJSONValue(ASession.PluginColumns);
        if V is TJSONObject then
          Root.AddPair('pluginColumns', V)
        else
          V.Free;
      end;
      if ASession.LastWorkspaceId <> '' then
        Root.AddPair('lastWorkspaceId', ASession.LastWorkspaceId);
      Root.AddPair('restoreWorkspaceOnStart', TJSONBool.Create(ASession.RestoreWorkspaceOnStart));
      if ASession.FontName <> '' then
        Root.AddPair('fontName', ASession.FontName);
      if ASession.FallbackFont <> '' then
        Root.AddPair('fontFallback', ASession.FallbackFont);
      Root.AddPair('fontSize', TJSONNumber.Create(ASession.FontSize));
      Root.AddPair('cursorBlink', TJSONBool.Create(ASession.CursorBlink));
      Root.AddPair('cursorBlinkMs', TJSONNumber.Create(ASession.CursorBlinkMs));
      Root.AddPair('showPanelIcons', TJSONBool.Create(ASession.ShowPanelIcons));
      Root.AddPair('showNotifications', TJSONBool.Create(ASession.ShowNotifications));
      Root.AddPair('showKeyHints', TJSONBool.Create(ASession.ShowKeyHints));
      Root.AddPair('keyHintsSeen', TJSONNumber.Create(ASession.KeyHintsSeen));
      Root.AddPair('featureTipRuns', TJSONNumber.Create(ASession.FeatureTipRuns));
      Root.AddPair('featureTipUsed', TJSONNumber.Create(ASession.FeatureTipUsed));
      Root.AddPair('featureTipShown', TJSONNumber.Create(ASession.FeatureTipShown));
      Root.AddPair('showTitleBar', TJSONBool.Create(ASession.ShowTitleBar));
      Root.AddPair('showMenuBar', TJSONBool.Create(ASession.ShowMenuBar));
      Root.AddPair('fileDrag', TJSONBool.Create(ASession.FileDrag));
      Root.AddPair('createNameMode', cCreateNameIds[ASession.CreateNameMode]);
      Root.AddPair('altOpensMenu', TJSONBool.Create(ASession.AltOpensMenu));
      Root.AddPair('menuHighlight', cMenuHighlightIds[ASession.MenuHighlight]);
      Root.AddPair('confirmExit', TJSONBool.Create(ASession.ConfirmExit));
      Root.AddPair('editorAutoIndent', TJSONBool.Create(ASession.EditorAutoIndent));
      Root.AddPair('editorAutoWrap', TJSONBool.Create(ASession.EditorAutoWrap));
      Root.AddPair('editorTabSpaces', TJSONBool.Create(ASession.EditorTabSpaces));
      Root.AddPair('editorTabWidth', TJSONNumber.Create(ASession.EditorTabWidth));
      Root.AddPair('editorReflowWidth', TJSONNumber.Create(ASession.EditorReflowWidth));
      Root.AddPair('toastMs', TJSONNumber.Create(ASession.ToastMs));
      Root.AddPair('hintsOnFocus', TJSONBool.Create(ASession.HintsOnFocus));
      Root.AddPair('hintsOnHover', TJSONBool.Create(ASession.HintsOnHover));
      Root.AddPair('exactSelectionSize', TJSONBool.Create(ASession.ExactSelectionSize));
      Root.AddPair('dirSlash', TJSONBool.Create(ASession.DirSlash));
      Root.AddPair('markLinks', TJSONBool.Create(ASession.MarkLinks));
      Root.AddPair('ndnFooter', TJSONBool.Create(ASession.NdnFooter));
      Root.AddPair('saverMinutes', TJSONNumber.Create(ASession.SaverMinutes));
      Root.AddPair('saverId', ASession.SaverId);
      Root.AddPair('saverRandom', TJSONBool.Create(ASession.SaverRandom));
      Root.AddPair('caretUnderline', TJSONBool.Create(ASession.CaretUnderline));
      Root.AddPair('edgeBorders', TJSONBool.Create(ASession.EdgeBorders));
      Root.AddPair('passiveCursor', TJSONBool.Create(ASession.PassiveCursor));
      Root.AddPair('columnSeparators', TJSONBool.Create(ASession.ColumnSeparators));
      Root.AddPair('showColumnHeaders', TJSONBool.Create(ASession.ShowColumnHeaders));
      Root.AddPair('showSortLetter', TJSONBool.Create(ASession.ShowSortLetter));
      Root.AddPair('briefColumnWidth', TJSONNumber.Create(ASession.BriefColumnWidth));
      Root.AddPair('briefWidthMode', cBriefWidthIds[ASession.BriefWidthMode]);
      Root.AddPair('showKeyBar', TJSONBool.Create(ASession.ShowKeyBar));
      Root.AddPair('showStatusLine', TJSONBool.Create(ASession.ShowStatusLine));
      Root.AddPair('shadowStyle', ShadowStyleId(ShadowStyleFromId(ASession.ShadowStyle)));
      Root.AddPair('markedRows', MarkedRowStyleId(MarkedRowStyleFromId(ASession.MarkedRows)));
  Root.AddPair('lineSpacing', TJSONBool.Create(ASession.LineSpacing));
      Root.AddPair('snapFontSize', TJSONBool.Create(ASession.SnapFontSize));
      Root.AddPair('textContrast', TJSONNumber.Create(ClampTextContrast(ASession.TextContrast)));
      Root.AddPair('cellWidthExtra', TJSONNumber.Create(ClampCellExtra(ASession.CellWidthExtra)));
      Root.AddPair('cellHeightExtra', TJSONNumber.Create(ClampCellExtra(ASession.CellHeightExtra)));
      Root.AddPair('consoleScrollback', TJSONNumber.Create(ClampScrollbackLines(ASession.ConsoleScrollback)));
      Root.AddPair('consoleConfirmPaste', TJSONBool.Create(ASession.ConsoleConfirmPaste));
      Root.AddPair('consoleTrimCopy', TJSONBool.Create(ASession.ConsoleTrimCopy));
      Root.AddPair('consoleTrimPaste', TJSONBool.Create(ASession.ConsoleTrimPaste));
      Root.AddPair('consoleReturnToPanels', TJSONBool.Create(ASession.ConsoleReturnToPanels));
      Root.AddPair('consoleBackgroundShowMs', TJSONNumber.Create(ClampBackgroundShowMs(ASession.ConsoleBackgroundShowMs)));
      Root.AddPair('editorSearchCase', TJSONBool.Create(ASession.EditorSearchCase));
      Root.AddPair('editorSearchWords', TJSONBool.Create(ASession.EditorSearchWords));
      Root.AddPair('editorSearchRegex', TJSONBool.Create(ASession.EditorSearchRegex));
      Root.AddPair('selectFolders', TJSONBool.Create(ASession.SelectFolders));
      Root.AddPair('packInSamePanel', TJSONBool.Create(ASession.PackInSamePanel));
      Root.AddPair('backspaceDriveMenu', TJSONBool.Create(ASession.BackspaceDriveMenu));
      Root.AddPair('driveToOtherFolder', TJSONBool.Create(ASession.DriveToOtherFolder));
      Root.AddPair('spaceSelects', TJSONBool.Create(ASession.SpaceSelects));
      Root.AddPair('vimKeys', TJSONBool.Create(ASession.VimKeys));
      Root.AddPair('shellOpenRegistered', TJSONBool.Create(ASession.ShellOpenRegistered));
      Root.AddPair('keepPanelFocus', TJSONBool.Create(ASession.KeepPanelFocus));
      Root.AddPair('emptyClickToLast', TJSONBool.Create(ASession.EmptyClickToLast));
      Root.AddPair('wheelScrollsList', TJSONBool.Create(ASession.WheelScrollsList));
      Root.AddPair('descriptionFiles', ASession.DescriptionFiles);
      Root.AddPair('folderMasks', ASession.FolderMasks);
      Root.AddPair('ctrlEnterKeepFocus', TJSONBool.Create(ASession.CtrlEnterKeepFocus));
      Root.AddPair('stickyQuickSearch', TJSONBool.Create(ASession.StickyQuickSearch));
      Root.AddPair('quickSearchKeepEmpty', TJSONBool.Create(ASession.QuickSearchKeepEmpty));
      Root.AddPair('quickSearchFilter', TJSONBool.Create(ASession.QuickSearchFilter));
      Root.AddPair('quickSearchKeepFilter', TJSONBool.Create(ASession.QuickSearchKeepFilter));
      Root.AddPair('quickSearchFuzzy', TJSONBool.Create(ASession.QuickSearchFuzzy));
      if ASession.Language <> '' then
        Root.AddPair('language', ASession.Language);
      Dir := ExtractFilePath(APath);
      if Dir <> '' then
        ForceDirectories(Dir);
      Text := Root.ToJSON;
      WriteTextFileSafely(APath, Text, TEncoding.UTF8);
      Result := True;
    except
      { leave Result = False }
    end;
  finally
    Root.Free;
  end;
end;

function TryLoadSession(const APath: string; out ASession: TMtnSession): Boolean;
var
  Text: string;
  RootVal: TJSONValue;
  Root: TJSONObject;
  Arr: TJSONArray;
  SharedColumns: TCustomColumnsConfig;
  I: Integer;
  V: TJSONValue;
begin
  Result := False;
  ASession.Version := 0;
  ASession.Zoom := 1.0;
  ASession.Window.Valid := False;
  ASession.Panels.ActiveWorkspaceIndex := 0;
  SetLength(ASession.Panels.WorkspaceTabs, 0);
  ASession.BackgroundConsoleProfile := '';
  ASession.ConsoleRestartOnExit := True;
  ASession.TerminalCloseOnExit := True;
  ASession.ProgramsInTerminal := False;
  ASession.AutoSyncConsoleCwd := False;
  ASession.ConsoleCwdToPanels := True;
  ASession.ConsoleStartOnLaunch := False;
  ASession.ThemeName := '';
  ASession.ThemeFile := '';
  ASession.PluginColumns := '';
  ASession.LastWorkspaceId := '';
  ASession.RestoreWorkspaceOnStart := True;
  ASession.FontName := '';
  ASession.FallbackFont := '';
  ASession.FontSize := cDisplayDefaultFontSize;
  ASession.CursorBlink := True;
  ASession.CursorBlinkMs := cDisplayDefaultBlinkMs;
  ASession.ShowPanelIcons := True;
  ASession.ShowNotifications := True;
  ASession.ShowKeyHints := True;
  ASession.KeyHintsSeen := 0;
  ASession.FeatureTipRuns := 0;
  ASession.FeatureTipUsed := 0;
  ASession.FeatureTipShown := 0;
  ASession.ShowTitleBar := True;
  ASession.ShowMenuBar := True;
  ASession.FileDrag := True;
  ASession.CreateNameMode := cnHistory;
  ASession.AltOpensMenu := True;
  ASession.MenuHighlight := mhActive;
  ASession.ConfirmExit := False;
  ASession.EditorAutoIndent := True;
  ASession.EditorAutoWrap := False;
  ASession.EditorTabSpaces := False;
  ASession.EditorReflowWidth := 72;
  ASession.EditorTabWidth := cEditorTabDefault;
  ASession.ToastMs := 2500;
  ASession.HintsOnFocus := True;
  ASession.HintsOnHover := True;
  ASession.ExactSelectionSize := False;
  ASession.DirSlash := True;
  ASession.MarkLinks := True;
  ASession.NdnFooter := True;
  ASession.SaverMinutes := 5;
  ASession.SaverId := cDefaultSaverId;
  ASession.SaverRandom := False;
  ASession.CaretUnderline := False;
  ASession.EdgeBorders := True;
  ASession.PassiveCursor := True;
  ASession.ColumnSeparators := False;
  ASession.ShowColumnHeaders := True;
  ASession.ShowSortLetter := True;
  ASession.BriefColumnWidth := cBriefColumnWidthDefault;
  ASession.BriefWidthMode := bwmManual;
  ASession.ShowKeyBar := True;
  ASession.ShowStatusLine := True;
  ASession.ShadowStyle := ShadowStyleId(ssClassic);
  ASession.MarkedRows := MarkedRowStyleId(mrsText);
  ASession.LineSpacing := False;
  ASession.SnapFontSize := False;
  ASession.TextContrast := 0;
  ASession.CellWidthExtra := 0;
  ASession.CellHeightExtra := 0;
  ASession.ConsoleScrollback := cDefaultScrollbackLines;
  ASession.ConsoleConfirmPaste := False;
  ASession.ConsoleTrimCopy := False;
  ASession.ConsoleTrimPaste := False;
  ASession.ConsoleReturnToPanels := False;
  ASession.ConsoleBackgroundShowMs := cDefaultBackgroundShowMs;
  ASession.EditorSearchCase := False;
  ASession.EditorSearchWords := False;
  ASession.EditorSearchRegex := False;
  ASession.SelectFolders := False;
  ASession.PackInSamePanel := False;
  ASession.BackspaceDriveMenu := False;
  ASession.DriveToOtherFolder := False;
  ASession.SpaceSelects := False;
  ASession.VimKeys := False;
  ASession.ShellOpenRegistered := False;
  ASession.KeepPanelFocus := False;
  ASession.EmptyClickToLast := True;
  ASession.WheelScrollsList := False;
  ASession.DescriptionFiles := cDescriptionFiles;
  ASession.FolderMasks := cFolderMasks;
  ASession.CtrlEnterKeepFocus := False;
  ASession.StickyQuickSearch := False;
  ASession.QuickSearchKeepEmpty := False;
  ASession.QuickSearchFilter := False;
  ASession.QuickSearchKeepFilter := False;
  ASession.QuickSearchFuzzy := False;
  ASession.Language := '';

  if not TFile.Exists(APath) then
    Exit;
  try
    Text := TFile.ReadAllText(APath, TEncoding.UTF8);
    RootVal := TJSONObject.ParseJSONValue(Text);
    if not (RootVal is TJSONObject) then
    begin
      RootVal.Free;
      Exit;
    end;
    Root := TJSONObject(RootVal);
    try
      ASession.Version := JsonInt(Root, 'version', 0);
      ASession.Zoom := EnsureRange(JsonFloat(Root, 'zoom', 1.0), 0.5, 3.0);
      V := Root.GetValue('window');
      if V is TJSONObject then
        ASession.Window := WindowFromJson(TJSONObject(V));
      ASession.Panels.ActiveWorkspaceIndex :=
        Max(JsonInt(Root, 'activeWorkspace', 0), 0);
      V := Root.GetValue('workspaces');
      if not (V is TJSONArray) then
        Exit;
      Arr := TJSONArray(V);
      // Sessions written before columns were per panel hold one shared choice.
      SharedColumns := DefaultCustomColumnsConfig;
      V := Root.GetValue('customColumns');
      if V is TJSONObject then
        SharedColumns := CustomColumnsFromJson(TJSONObject(V), SharedColumns);
      SetLength(ASession.Panels.WorkspaceTabs, Arr.Count);
      for I := 0 to Arr.Count - 1 do
        if Arr.Items[I] is TJSONObject then
          ASession.Panels.WorkspaceTabs[I] :=
            WorkspaceFromJson(TJSONObject(Arr.Items[I]), SharedColumns)
        else
          Exit;
      if ASession.Panels.ActiveWorkspaceIndex >
         High(ASession.Panels.WorkspaceTabs) then
        ASession.Panels.ActiveWorkspaceIndex := 0;
      ASession.BackgroundConsoleProfile :=
        JsonStr(Root, 'backgroundConsoleProfile', '');
      ASession.ConsoleRestartOnExit :=
        JsonBool(Root, 'consoleRestartOnExit', True);
      ASession.TerminalCloseOnExit :=
        JsonBool(Root, 'terminalCloseOnExit', True);
      ASession.ProgramsInTerminal :=
        JsonBool(Root, 'programsInTerminal', False);
      ASession.AutoSyncConsoleCwd :=
        JsonBool(Root, 'autoSyncConsoleCwd', False);
      ASession.ConsoleCwdToPanels :=
        JsonBool(Root, 'consoleCwdToPanels', True);
      ASession.ConsoleStartOnLaunch :=
        JsonBool(Root, 'consoleStartOnLaunch', False);
      ASession.ThemeName := JsonStr(Root, 'theme', '');
      ASession.ThemeFile := JsonStr(Root, 'themeFile', '');
      V := Root.GetValue('pluginColumns');
      if V is TJSONObject then
        ASession.PluginColumns := V.ToJSON;
      ASession.LastWorkspaceId := JsonStr(Root, 'lastWorkspaceId', '');
      ASession.RestoreWorkspaceOnStart :=
        JsonBool(Root, 'restoreWorkspaceOnStart', True);
      ASession.FontName := JsonStr(Root, 'fontName', '');
      ASession.FallbackFont := JsonStr(Root, 'fontFallback', '');
      ASession.FontSize :=
        ClampDisplayFontSize(JsonFloat(Root, 'fontSize', cDisplayDefaultFontSize));
      ASession.CursorBlink := JsonBool(Root, 'cursorBlink', True);
      ASession.CursorBlinkMs :=
        ClampDisplayBlinkMs(JsonInt(Root, 'cursorBlinkMs', cDisplayDefaultBlinkMs));
      ASession.ShowPanelIcons := JsonBool(Root, 'showPanelIcons', True);
      ASession.ShowNotifications := JsonBool(Root, 'showNotifications', True);
      ASession.ShowKeyHints := JsonBool(Root, 'showKeyHints', True);
      ASession.KeyHintsSeen := JsonInt(Root, 'keyHintsSeen', 0);
      ASession.FeatureTipRuns := JsonInt(Root, 'featureTipRuns', 0);
      ASession.FeatureTipUsed := JsonInt(Root, 'featureTipUsed', 0);
      ASession.FeatureTipShown := JsonInt(Root, 'featureTipShown', 0);
      // A session written before the tips existed belongs to a user who
      // already knows the program: no tip is offered to them.
      if Root.GetValue('featureTipRuns') = nil then
        ASession.FeatureTipShown := AllFeatureTipsMask;
      ASession.ShowTitleBar := JsonBool(Root, 'showTitleBar', True);
      ASession.ShowMenuBar := JsonBool(Root, 'showMenuBar', True);
      ASession.FileDrag := JsonBool(Root, 'fileDrag', True);
      ASession.CreateNameMode := CreateNameModeFromId(JsonStr(Root, 'createNameMode', ''));
      ASession.AltOpensMenu := JsonBool(Root, 'altOpensMenu', True);
      ASession.MenuHighlight := MenuHighlightFromId(JsonStr(Root, 'menuHighlight', ''));
      ASession.ConfirmExit := JsonBool(Root, 'confirmExit', False);
      ASession.EditorAutoIndent := JsonBool(Root, 'editorAutoIndent', True);
      ASession.EditorAutoWrap := JsonBool(Root, 'editorAutoWrap', False);
      ASession.EditorTabSpaces := JsonBool(Root, 'editorTabSpaces', False);
      ASession.EditorTabWidth := EnsureRange(JsonInt(Root, 'editorTabWidth', cEditorTabDefault), 1, cEditorTabMax);
      ASession.EditorReflowWidth := JsonInt(Root, 'editorReflowWidth', 72);
      ASession.ToastMs := JsonInt(Root, 'toastMs', 2500);
      ASession.HintsOnFocus := JsonBool(Root, 'hintsOnFocus', True);
      ASession.HintsOnHover := JsonBool(Root, 'hintsOnHover', True);
      ASession.ExactSelectionSize := JsonBool(Root, 'exactSelectionSize', False);
      ASession.DirSlash := JsonBool(Root, 'dirSlash', True);
      ASession.MarkLinks := JsonBool(Root, 'markLinks', True);
      ASession.NdnFooter := JsonBool(Root, 'ndnFooter', True);
      ASession.SaverMinutes := JsonInt(Root, 'saverMinutes', 5);
      ASession.SaverId := JsonStr(Root, 'saverId', cDefaultSaverId);
      ASession.SaverRandom := JsonBool(Root, 'saverRandom', False);
      ASession.CaretUnderline := JsonBool(Root, 'caretUnderline', False);
      ASession.EdgeBorders := JsonBool(Root, 'edgeBorders', True);
      ASession.PassiveCursor := JsonBool(Root, 'passiveCursor', True);
      ASession.ColumnSeparators := JsonBool(Root, 'columnSeparators', False);
      ASession.ShowColumnHeaders := JsonBool(Root, 'showColumnHeaders', True);
      ASession.ShowSortLetter := JsonBool(Root, 'showSortLetter', True);
      ASession.BriefColumnWidth := ClampBriefColumnWidth(JsonInt(Root, 'briefColumnWidth', cBriefColumnWidthDefault));
      ASession.BriefWidthMode := BriefWidthModeFromId(JsonStr(Root, 'briefWidthMode', ''),
        JsonBool(Root, 'briefAutoWidth', False));
      ASession.ShowKeyBar := JsonBool(Root, 'showKeyBar', True);
      ASession.ShowStatusLine := JsonBool(Root, 'showStatusLine', True);
      ASession.ShadowStyle := ShadowStyleId(ShadowStyleFromId(JsonStr(Root, 'shadowStyle', '')));
      ASession.MarkedRows := MarkedRowStyleId(MarkedRowStyleFromId(JsonStr(Root, 'markedRows', '')));
  ASession.LineSpacing := JsonBool(Root, 'lineSpacing', False);
      ASession.SnapFontSize := JsonBool(Root, 'snapFontSize', False);
      ASession.TextContrast := ClampTextContrast(JsonInt(Root, 'textContrast', 0));
      ASession.CellWidthExtra := ClampCellExtra(JsonInt(Root, 'cellWidthExtra', 0));
      ASession.CellHeightExtra := ClampCellExtra(JsonInt(Root, 'cellHeightExtra', 0));
      ASession.ConsoleScrollback := ClampScrollbackLines(JsonInt(Root, 'consoleScrollback', cDefaultScrollbackLines));
      ASession.ConsoleConfirmPaste := JsonBool(Root, 'consoleConfirmPaste', False);
      ASession.ConsoleTrimCopy := JsonBool(Root, 'consoleTrimCopy', False);
      ASession.ConsoleTrimPaste := JsonBool(Root, 'consoleTrimPaste', False);
      ASession.ConsoleReturnToPanels := JsonBool(Root, 'consoleReturnToPanels', False);
      ASession.ConsoleBackgroundShowMs := ClampBackgroundShowMs(JsonInt(Root, 'consoleBackgroundShowMs', cDefaultBackgroundShowMs));
      ASession.EditorSearchCase := JsonBool(Root, 'editorSearchCase', False);
      ASession.EditorSearchWords := JsonBool(Root, 'editorSearchWords', False);
      ASession.EditorSearchRegex := JsonBool(Root, 'editorSearchRegex', False);
      ASession.SelectFolders := JsonBool(Root, 'selectFolders', False);
      ASession.PackInSamePanel := JsonBool(Root, 'packInSamePanel', False);
      ASession.BackspaceDriveMenu := JsonBool(Root, 'backspaceDriveMenu', False);
      ASession.DriveToOtherFolder := JsonBool(Root, 'driveToOtherFolder', False);
      ASession.SpaceSelects := JsonBool(Root, 'spaceSelects', False);
      ASession.VimKeys := JsonBool(Root, 'vimKeys', False);
      ASession.ShellOpenRegistered := JsonBool(Root, 'shellOpenRegistered', False);
      ASession.KeepPanelFocus := JsonBool(Root, 'keepPanelFocus', False);
      ASession.EmptyClickToLast := JsonBool(Root, 'emptyClickToLast', True);
      ASession.WheelScrollsList := JsonBool(Root, 'wheelScrollsList', False);
      ASession.DescriptionFiles := DescriptionList(JsonStr(Root, 'descriptionFiles', ''), False);
      ASession.FolderMasks := DescriptionList(JsonStr(Root, 'folderMasks', ''), True);
      ASession.CtrlEnterKeepFocus := JsonBool(Root, 'ctrlEnterKeepFocus', False);
      ASession.StickyQuickSearch := JsonBool(Root, 'stickyQuickSearch', False);
      ASession.QuickSearchKeepEmpty := JsonBool(Root, 'quickSearchKeepEmpty', False);
      ASession.QuickSearchFilter := JsonBool(Root, 'quickSearchFilter', False);
      ASession.QuickSearchKeepFilter := JsonBool(Root, 'quickSearchKeepFilter', False);
      ASession.QuickSearchFuzzy := JsonBool(Root, 'quickSearchFuzzy', False);
      ASession.Language := JsonStr(Root, 'language', '');
      Result := SessionIsUsable(ASession);
      if not Result then
      begin
        SetLength(ASession.Panels.WorkspaceTabs, 0);
        ASession.Version := 0;
        ASession.Window.Valid := False;
      end;
    finally
      Root.Free;
    end;
  except
    Result := False;
    SetLength(ASession.Panels.WorkspaceTabs, 0);
    ASession.Version := 0;
    ASession.Window.Valid := False;
  end;
end;

end.

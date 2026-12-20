unit TestDualPanelStatus;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDualPanelStatus = class
  public
    [Test] procedure TestPosAndTruncate;
    [Test] procedure FreeSpaceRefreshesOnceOnTheSameDrive;
    [Test] procedure LeavingDriveDiscardsPendingFreeSpace;
    [Test] procedure TestExactSelectionSizeInStatus;
    [Test] procedure TestChromeAndDefault;
    [Test] procedure TestChromeContext;
    [Test] procedure TestPathSideAndItem;
    [Test] procedure TestAssembleAndPaint;
    [Test] procedure TestReplaceHintMapsToF7;
    [Test] procedure TestFBarFollowsKeymap;
    [Test] procedure TestPluginChromeInPanelsBars;
    [Test] procedure TestColoredPartsArePaintedOverPluginSegment;
    [Test] procedure TestCompactRunsUseShortTextsAndFitTheWidth;
    [Test] procedure CompactPluginChipsLeaveTheWindowDragZone;
    [Test] procedure CompactPluginChipsClipAtCellBoundaries;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.UITypes,
  uTerminalTypes, uStatusSegments,
  uThemeTypes,
  uKeymap,
  uFunctionBar,
  uVfsTypes,
  uDualPanelTypes,
  uDualPanelUiTypes,
  uDualPanelStatus,
  uDisplaySettings,
  uTopMenuBar,
  uCommandRegistry,
  uPluginChrome,
  uWindowChrome,
  uDualPanelKeymapDialog,
  System.IOUtils;

type
  TChromeSpy = class
  public
    Calls: Integer;
    Ctx: TFunctionBarContext;
    function Get: TFunctionBarContext;
  end;

procedure TTestDualPanelStatus.FreeSpaceRefreshesOnceOnTheSameDrive;
var
  Cache: TFreeSpaceCache;
  First, Next: Cardinal;
begin
  Cache := Default(TFreeSpaceCache);
  Assert.IsTrue(Cache.BeginQuery('C:\', First));
  Cache.Line := '10 GB';
  Cache.UsedPermille := 750;
  Assert.IsFalse(Cache.BeginQuery('C:\', Next));
  Cache.Invalidate;
  Assert.IsTrue(First <> Cache.Generation);
  Assert.IsTrue(Cache.BeginQuery('C:\', Next));
  Assert.IsTrue(Next = Cache.Generation);
  Assert.AreEqual('10 GB', Cache.Line);
  Assert.AreEqual(750, Cache.UsedPermille);
  Assert.IsFalse(Cache.BeginQuery('C:\', Next));
end;

procedure TTestDualPanelStatus.LeavingDriveDiscardsPendingFreeSpace;
var
  Cache: TFreeSpaceCache;
  First, Next: Cardinal;
begin
  Cache := Default(TFreeSpaceCache);
  Assert.IsTrue(Cache.BeginQuery('C:\', First));
  Cache.Line := '10 GB';
  Cache.UsedPermille := 750;
  Assert.IsFalse(Cache.BeginQuery('', Next));
  Assert.IsTrue(First <> Cache.Generation);
  Assert.AreEqual('', Cache.Line);
  Assert.AreEqual(0, Cache.UsedPermille);
  Assert.IsTrue(Cache.BeginQuery('C:\', Next));
end;

function TChromeSpy.Get: TFunctionBarContext;
begin
  Inc(Calls);
  Result := Ctx;
end;

procedure TestPosAndTruncate;
begin
  Assert.IsTrue(FormatPanelPosText(0, 5) = '0/0', 'empty list');
  Assert.IsTrue(FormatPanelPosText(10, 0) = '1/10', 'first is 1-based');
  Assert.IsTrue(FormatPanelPosText(10, 9) = '10/10', 'last');
  Assert.IsTrue(FormatPanelPosText(10, 99) = '10/10', 'clamp high');
  Assert.IsTrue(TruncateStatusPath('abcdefghij', 8) = '...fghij', 'path ellipsis');
  Assert.IsTrue(TruncateStatusPath('short', 40) = 'short', 'short path kept');
  Assert.IsTrue(TruncateStatusItem('abcdefghijklmnopqrstuvwxyz12', 28) =
    'abcdefghijklmnopqrstuvwxyz12', 'item at limit kept');
  Assert.IsTrue(TruncateStatusItem('abcdefghijklmnopqrstuvwxyz123', 28) =
    'abcdefghijklmnopqrstuv...123', 'item mid-ellipsis');
  Assert.IsTrue(Copy(TruncateStatusItem('LongDocumentNameHere.docx', 20), 16, 5) =
    '.docx', 'item keeps extension');
  Assert.IsTrue(Pos('...', TruncateStatusItem('LongDocumentNameHere.docx', 20)) > 0,
    'item uses ellipsis');
  Assert.IsTrue(Length(TruncateStatusItem('LongDocumentNameHere.docx', 20)) = 20,
    'item fits width');
  Assert.IsTrue(FormatStatusSelText(1024, 2, 1) = 'Sel 1 K (3)', 'sel totals');
end;

procedure TestExactSelectionSizeInStatus;
var
  Saved: Boolean;
begin
  Saved := GExactSelectionSize;
  try
    GExactSelectionSize := False;
    Assert.AreEqual('Sel 1 K (3)', FormatStatusSelText(1024, 2, 1), 'short size by default');
    GExactSelectionSize := True;
    Assert.AreEqual('Sel ' + FormatSizeExact(1048576) + ' (3)', FormatStatusSelText(1048576, 2, 1),
      'exact size when enabled');
    // A size too long for the status line falls back to the short form.
    Assert.AreEqual('Sel ' + FormatSizeShort(Int64(1234567890123456789)) + ' (123456)',
      FormatStatusSelText(Int64(1234567890123456789), 100000, 23456), 'short size when too long');
  finally
    GExactSelectionSize := Saved;
  end;
end;

procedure TestChromeAndDefault;
var
  Info: TPanelChromeStatus;
  Segs: TArray<string>;
begin
  Info.Path := 'C:\Work';
  Info.DialogKind := hdkMkDir;
  Info.JobTitle := 'Copy';
  Info.JobMessage := '50%';
  Info.JobCurrent := 'a.txt';
  Info.SearchMask := '*.pas';
  Info.SearchDir := 'D:\';
  Info.SearchFound := 4;
  Info.SearchResultCount := 12;
  Info.StubText := 'Stub';
  Info.StubDetail := 'Detail';

  Assert.IsTrue(TryFormatChromeStatus(fbcFolderTree, Info, Segs) and (Segs[0] = 'Tree'),
    'folder tree status names the tree');
  Assert.IsTrue(TryFormatChromeStatus(fbcDrive, Info, Segs) and (Segs[0] = 'Drive'),
    'drive chrome');
  Assert.IsTrue(TryFormatChromeStatus(fbcJob, Info, Segs) and (Segs[0] = 'Copy') and
    (Segs[2] = 'a.txt'), 'job chrome');
  Assert.IsTrue(TryFormatChromeStatus(fbcSearchRunning, Info, Segs) and
    (Segs[0] = 'Find 4'), 'search running');
  Assert.IsTrue(TryFormatChromeStatus(fbcStubEdit, Info, Segs) and (Segs[0] = 'MkDir'),
    'mkdir stub edit');
  Info.DialogKind := hdkWorkspaceLibrary;
  Assert.IsTrue(TryFormatChromeStatus(fbcWorkspaceLibrary, Info, Segs) and
    (Segs[0] = 'Workspaces') and (Pos('Ins=Save', string.Join(' ', Segs)) > 0),
    'workspace library status');
  Info.DialogKind := hdkTheme;
  Assert.IsTrue(TryFormatChromeStatus(fbcDialogList, Info, Segs) and (Segs[0] = 'Theme'),
    'theme list status');
  Info.DialogKind := hdkDisplay;
  Assert.IsTrue(TryFormatChromeStatus(fbcDialogList, Info, Segs) and (Segs[0] = 'Display'),
    'display list status');
  // A plugin's dialog with a list, and any other list the line has no name for.
  Info.DialogKind := hdkHost;
  Assert.IsTrue(TryFormatChromeStatus(fbcDialogList, Info, Segs), 'plugin list status');
  Assert.AreEqual('Dialog|^v select|Enter=OK|Esc=Cancel', string.Join('|', Segs));
  Assert.IsTrue(not TryFormatChromeStatus(fbcPanels, Info, Segs), 'panels uses default');

  Segs := FormatDefaultPanelStatus('Left', 'C:\', '1/2', 'Full', 'readme.md',
    '1.2G', True, False);
  Assert.IsTrue((Length(Segs) = 6) and (Segs[0] = 'Left') and (Segs[3] = 'Full') and
    (Segs[4] = 'readme.md'), 'default panel segs');
  Segs := FormatDefaultPanelStatus('Right', 'C:\', '1/2', 'Full', 'x', '', True, True);
  Assert.IsTrue(Segs[4] = 'Cmdline', 'cmdline wins over item');
  Segs := FormatTerminalStatus(False, False, '');
  Assert.IsTrue((Length(Segs) = 1) and (Segs[0] = 'Terminal'), 'no terminal');
  Segs := FormatTerminalStatus(True, True, 'PowerShell');
  Assert.IsTrue((Segs[0] = 'PowerShell') and (Segs[1] = 'Running'), 'running terminal');
end;

procedure TestChromeContext;
var
  S: TChromeOverlayState;
begin
  S := Default(TChromeOverlayState);
  S.WorkspaceKind := wkPanels;
  Assert.IsTrue(ResolveChromeContext(S) = fbcPanels, 'plain panels');

  S.DialogVisible := True;
  S.DialogKind := hdkSearch;
  Assert.IsTrue(ResolveChromeContext(S) = fbcSearchDialog, 'search dialog');
  S.DialogKind := hdkJobConfirm;
  Assert.IsTrue(ResolveChromeContext(S) = fbcJob, 'job confirm dialog');
  S.DialogKind := hdkJobProgress;
  Assert.IsTrue(ResolveChromeContext(S) = fbcJobRunning, 'job progress dialog');
  S.DialogKind := hdkMkDir;
  S.DialogChrome := fbcStubEdit;
  Assert.IsTrue(ResolveChromeContext(S) = fbcStubEdit, 'mkdir uses stub-edit chrome');
  S.DialogKind := hdkWorkspaceLibrary;
  S.DialogChrome := fbcStubEdit;
  Assert.IsTrue(ResolveChromeContext(S) = fbcWorkspaceLibrary, 'workspaces list chrome');
  S.DialogKind := hdkFolderHotlist;
  Assert.IsTrue(ResolveChromeContext(S) = fbcFolderHotlist, 'hotlist chrome');
  S.DialogKind := hdkColorCoding;
  Assert.IsTrue(ResolveChromeContext(S) = fbcColorCoding, 'color coding chrome');
  S.DialogKind := hdkColorCodingEdit;
  Assert.IsTrue(ResolveChromeContext(S) = fbcColorCodingEdit, 'color edit chrome');
  S.DialogKind := hdkTheme;
  Assert.IsTrue(ResolveChromeContext(S) = fbcDialogList, 'theme list chrome');
  S.DialogKind := hdkDisplay;
  Assert.IsTrue(ResolveChromeContext(S) = fbcDialogList, 'display list chrome');
  S.DialogKind := hdkWorkspaceSave;
  Assert.IsTrue(ResolveChromeContext(S) = fbcStubEdit, 'workspace save chrome');
  S.StubVisible := True;
  Assert.IsTrue(ResolveChromeContext(S) = fbcStub, 'stub sits above dialog chrome');
  S.StubVisible := False;

  S := Default(TChromeOverlayState);
  S.DrivePopupVisible := True;
  Assert.IsTrue(ResolveChromeContext(S) = fbcDrive, 'drive popup');
  S.DrivePopupVisible := False;
  S.FolderTreeVisible := True;
  Assert.IsTrue(ResolveChromeContext(S) = fbcFolderTree, 'folder tree');
  S.FolderTreeVisible := False;
  S.DrivePopupVisible := False;
  S.SortMenuVisible := True;
  Assert.IsTrue(ResolveChromeContext(S) = fbcUserMenu, 'sort menu');
  S.SortMenuVisible := False;
  S.JobPhase := pjpRunning;
  S.JobPresentation := jpForeground;
  S.JobShowsOverlay := True;
  Assert.IsTrue(ResolveChromeContext(S) = fbcJobRunning, 'foreground running job');
  S.JobPresentation := jpBackground;
  S.JobShowsOverlay := False;
  Assert.IsTrue(ResolveChromeContext(S) = fbcPanels, 'background running uses panel keys');
  S.JobPhase := pjpNone;
  S.SearchPhase := spResults;
  Assert.IsTrue(ResolveChromeContext(S) = fbcSearchResults, 'search results');
  S.SearchPhase := spNone;
  S.ConsoleMode := True;
  Assert.IsTrue(ResolveChromeContext(S) = fbcConsole, 'console');
  S.ConsoleMode := False;
  S.WorkspaceKind := wkTerminal;
  Assert.IsTrue(ResolveChromeContext(S) = fbcTerminal, 'terminal workspace');
  S.WorkspaceKind := wkPanels;
  S.CurrentURI := 'sys://folders';
  Assert.IsTrue(ResolveChromeContext(S) = fbcSysFolders, 'sys folders');
  S.CurrentURI := 'recycle:///';
  Assert.IsTrue(ResolveChromeContext(S) = fbcRecycleBin, 'recycle bin');
  S.CurrentURI := 'tmp:///';
  Assert.IsTrue(ResolveChromeContext(S) = fbcTmpPanel, 'tmp panel');
  S.CurrentURI := 'ws:///';
  Assert.IsTrue(ResolveChromeContext(S) = fbcWorkspace, 'workspace root');
  S.CurrentURI := 'ws:///group';
  Assert.IsTrue(ResolveChromeContext(S) = fbcWorkspace, 'workspace nested');
end;

procedure TestPathSideAndItem;
begin
  Assert.IsTrue(StatusPathLabel('recycle://C:/') = 'Recycle Bin', 'recycle title');
  Assert.IsTrue(StatusPathLabel('tmp:///') = 'Temporary', 'tmp title');
  Assert.IsTrue(StatusPathLabel('ws:///') = 'Workspace', 'ws title');
  Assert.IsTrue(StatusPathLabel('ws:///group') = 'Workspace\group', 'ws nested title');
  Assert.IsTrue(StatusPathLabel('file:///C:/Work') = FileUriToPath('file:///C:/Work'),
    'file URI becomes path');
  Assert.IsTrue(StatusPathLabel('file://localhost') = 'file://localhost',
    'empty path falls back to URI');
  Assert.IsTrue(PanelSideStatusLabel(psLeft) = 'Left', 'left side');
  Assert.IsTrue(PanelSideStatusLabel(psRight) = 'Right', 'right side');
  Assert.IsTrue(StatusItemText(True, 'Sel 1 K (3)', True, 'readme.md') = 'Sel 1 K (3)',
    'selection wins over cursor');
  Assert.IsTrue(StatusItemText(False, '', True, 'abcdefghijklmnopqrstuvwxyz123') =
    TruncateStatusItem('abcdefghijklmnopqrstuvwxyz123'), 'cursor truncated');
  Assert.IsTrue(StatusItemText(False, '', False, 'x') = '', 'empty when neither');
end;

procedure TestAssembleAndPaint;
var
  Spy: TChromeSpy;
  Host: TDualPanelStatusHost;
  Snap: TPanelStatusSnapshot;
  Overlay: TStatusOverlaySnapshot;
  Segs: TArray<string>;
  Kinds: TArray<TStatusSegKind>;
  Grid: TTerminalGrid;
  Joined: string;
begin
  Overlay := Default(TStatusOverlaySnapshot);
  Overlay.JobTitle := 'Copy';
  Overlay.JobMessage := '50%';
  Overlay.JobCurrent := 'a.txt';
  Assert.IsTrue(MakeChromeStatus('C:\Work', Overlay).Path = 'C:\Work', 'chrome path');
  Assert.IsTrue(MakeChromeStatus('C:\Work', Overlay).JobTitle = 'Copy', 'chrome job');

  Spy := TChromeSpy.Create;
  try
    Host := Default(TDualPanelStatusHost);
    Host.ChromeContext := Spy.Get;
    Snap := Default(TPanelStatusSnapshot);
    Snap.Kind := wkTerminal;
    Snap.TermAssigned := False;
    Segs := AssembleStatusSegments(Host, Snap);
    Assert.IsTrue((Length(Segs) = 1) and (Segs[0] = 'Terminal'), 'terminal without chrome');
    Assert.IsTrue(Spy.Calls = 0, 'terminal skips ChromeContext');

    Snap := Default(TPanelStatusSnapshot);
    Snap.Kind := wkPanels;
    Snap.Chrome := MakeChromeStatus('C:\', Overlay);
    Spy.Ctx := fbcJob;
    Segs := AssembleStatusSegments(Host, Snap);
    Assert.IsTrue((Segs[0] = 'Copy') and (Segs[2] = 'a.txt'), 'job chrome via host');
    Assert.IsTrue(Spy.Calls = 1, 'chrome asks ChromeContext once');

    Spy.Calls := 0;
    Spy.Ctx := fbcPanels;
    Snap.SideLabel := 'Left';
    Snap.Path := 'C:\';
    Snap.PosText := '1/2';
    Snap.ColMode := 'Full';
    Snap.ItemText := 'readme.md';
    Snap.FreeText := '1.2G';
    Segs := AssembleStatusSegments(Host, Snap);
    Assert.IsTrue((Length(Segs) = 6) and (Segs[0] = 'Left') and (Segs[3] = 'Full') and
      (Segs[4] = 'readme.md'), 'default when chrome declines');
    Assert.IsTrue(Spy.Calls = 1, 'default still asks ChromeContext');

    Snap.PairedFolders := True;
    Segs := AssembleStatusLine(Host, Snap, Kinds);
    Assert.IsTrue(Length(Segs) = 7, 'the paired marker adds a section');
    Assert.IsTrue(Segs[3] = 'Paired', 'the marker follows the position');
    Assert.IsTrue(Kinds[3] = sskPaired, 'the marker is clickable');
    Assert.IsTrue(Kinds[4] = sskColumnMode, 'the other sections keep their kinds');
  finally
    Spy.Free;
  end;

  AllocTerminalGrid(Grid, 20, 3);
  ClearTerminalGrid(Grid, TAlphaColors.White, TAlphaColors.Black, '#');
  Segs := TArray<string>.Create('Left', 'C:\');
  DrawAppStatusLineRow(Grid, nil, 1, 20, Segs, $FF000000, $FF00AAAA);
  Assert.IsTrue(Grid[1][0].CharValue = ' ', 'fallback fills col 0');
  Assert.IsTrue(Grid[1][1].CharValue = 'L', 'text starts at col 1');
  Joined := string.Join('  ', Segs);
  Assert.IsTrue(Grid[1][Length(Joined)].CharValue = '\', 'joined path last char');
  Assert.IsTrue((Grid[1][1].FgColor = $FF000000) and (Grid[1][1].BgColor = $FF00AAAA),
    'fallback colors');
end;

procedure TestReplaceHintMapsToF7;
var
  Hit: TFunctionBarHit;
  Key: Word;
  KeyChar: Char;
  Shift: TShiftState;
  Items, Letters: TArray<string>;
begin
  Hit.Kind := fbhHint;
  Hit.FKeyNum := 0;
  Hit.HintKey := 'F7';
  Assert.IsTrue(FunctionBarHitToInput(Hit, [ssCtrl], Key, KeyChar, Shift),
    'F7 hint maps');
  Assert.IsTrue(Key = vkF7, 'F7 hint is vkF7');
  Assert.IsTrue(ssCtrl in Shift, 'F7 hint keeps Ctrl');

  FunctionBarGetItems(fbcTmpPanel, [], Items, Letters);
  Assert.IsTrue(Pos('Remove', Items[6]) > 0, 'tmp F7 is Remove not MkDir');
  Assert.IsTrue((Length(Letters) > 0) and (Pos('CPgUp', Letters[0]) > 0),
    'tmp F-bar shows Ctrl+PgUp');
  FunctionBarGetItems(fbcTmpPanel, [ssAlt, ssShift], Items, Letters);
  Assert.IsTrue(Pos('SavLst', Items[1]) > 0, 'tmp Alt+Shift+F2 SavLst');
  Assert.IsTrue(Pos('GoTo', Items[2]) > 0, 'tmp Alt+Shift+F3 GoTo');
  FunctionBarGetItems(fbcPanels, [], Items, Letters);
  Assert.IsTrue(Pos('MkDir', Items[6]) > 0, 'file panel F7 stays MkDir');
  FunctionBarGetItems(fbcWorkspace, [], Items, Letters);
  Assert.IsTrue(Pos('MkDir', Items[6]) > 0, 'workspace F7 stays MkDir');
  Assert.IsTrue(Pos('Unlink', Items[7]) > 0, 'workspace F8 is Unlink not Del');
  Assert.IsTrue((Length(Letters) > 0) and (Pos('Alt+Shift+F3', Letters[0]) > 0),
    'workspace F-bar shows Alt+Shift+F3');
  FunctionBarGetItems(fbcWorkspace, [ssAlt, ssShift], Items, Letters);
  Assert.IsTrue(Pos('GoTo', Items[2]) > 0, 'workspace Alt+Shift F-bar shows F3 GoTo');

  FunctionBarGetItems(fbcWorkspaceLibrary, [], Items, Letters);
  Assert.IsTrue(Pos('Ren', Items[1]) > 0, 'workspace library F2 is Ren');
  Assert.IsTrue((Length(Letters) >= 4) and (Pos('Ins:Save', Letters[1]) > 0) and
    (Pos('Del:Del', Letters[2]) > 0), 'workspace library Ins/Del hints');
  FunctionBarGetItems(fbcFolderHotlist, [], Items, Letters);
  Assert.IsTrue(Pos('Ren', Items[1]) > 0, 'hotlist F2 is Ren');
  Assert.IsTrue((Length(Letters) >= 2) and (Pos('Del:Del', Letters[1]) > 0),
    'hotlist Del hint');
  FunctionBarGetItems(fbcColorCoding, [], Items, Letters);
  Assert.IsTrue(Pos('Edit', Items[3]) > 0, 'color coding F4 is Edit');
  Assert.IsTrue((Length(Letters) >= 1) and (Pos('Ins:Add', Letters[0]) > 0),
    'color coding Ins hint');
  FunctionBarGetItems(fbcColorCodingEdit, [], Items, Letters);
  Assert.IsTrue((Length(Letters) >= 1) and (Pos('F9:Pick', Letters[0]) > 0),
    'color edit F9 hint');
  FunctionBarGetItems(fbcStubEdit, [], Items, Letters);
  Assert.IsTrue((Length(Letters) >= 2) and (Pos('Enter:OK', Letters[0]) > 0),
    'input dialog Enter/Esc');

  Hit.HintKey := 'Ins';
  Assert.IsTrue(FunctionBarHitToInput(Hit, [], Key, KeyChar, Shift) and (Key = vkInsert),
    'Ins hint maps to vkInsert');
  Hit.HintKey := 'Del';
  Assert.IsTrue(FunctionBarHitToInput(Hit, [], Key, KeyChar, Shift) and (Key = vkDelete),
    'Del hint maps to vkDelete');
end;

procedure TestPluginChromeInPanelsBars;
var
  Spy: TChromeSpy;
  Host: TDualPanelStatusHost;
  Snap: TPanelStatusSnapshot;
  Segs, Items, Letters: TArray<string>;
  Kinds: TArray<TStatusSegKind>;
  Base: Integer;
begin
  Spy := TChromeSpy.Create;
  Spy.Ctx := fbcPanels;
  Host := Default(TDualPanelStatusHost);
  Host.ChromeContext := Spy.Get;
  Snap := Default(TPanelStatusSnapshot);
  Snap.Kind := wkPanels;
  Snap.SideLabel := 'Left';
  Snap.Path := 'C:\';
  Snap.PosText := '1/2';
  Snap.ColMode := 'Full';
  try
    Base := Length(AssembleStatusSegments(Host, Snap));
    PluginChrome.SetStatusSegment('t.bars', 'mode', 'REC');
    Segs := AssembleStatusSegments(Host, Snap);
    Assert.IsTrue((Length(Segs) = Base + 1) and (Segs[High(Segs)] = 'REC'),
      'the plugin segment follows the host''s own');
    Segs := AssembleStatusLine(Host, Snap, Kinds);
    Assert.AreEqual(Integer(Length(Segs)), Integer(Length(PluginStatusSpans(Length(Segs), Kinds))),
      'the colored parts go with the panel line');
    // A dialog's line has no plugin segments, so nothing is painted over its hints.
    Spy.Ctx := fbcDialogList;
    Segs := AssembleStatusLine(Host, Snap, Kinds);
    Assert.AreEqual(0, Integer(Length(PluginStatusSpans(Length(Segs), Kinds))),
      'no colored parts on a dialog line');
    Spy.Ctx := fbcPanels;
    Snap.Kind := wkTerminal;
    Assert.IsTrue(Length(AssembleStatusSegments(Host, Snap)) = 1,
      'a terminal status line stays the host''s');

    CommandRegistry.RegisterCommand('t.bars', 't.bars.run', procedure begin end);
    CommandRegistry.SetCommandCaption('t.bars', 't.bars.run', 'PlugCmd');
    CommandRegistry.RegisterCommandBinding('t.bars', 't.bars.run', 'Ctrl+Alt+F10');
    FunctionBarGetItems(fbcPanels, [ssCtrl, ssAlt], Items, Letters);
    Assert.IsTrue(Items[9] = '10PlugCmd', 'a plugin command shows on its free F-key: ' + Items[9]);
    FunctionBarGetItems(fbcPanels, [], Items, Letters);
    Assert.IsTrue(Pos('PlugCmd', Items[9]) = 0, 'it does not show without its modifiers');
    CommandRegistry.RegisterCommandBinding('t.bars', 't.bars.run', 'F5');
    FunctionBarGetItems(fbcPanels, [], Items, Letters);
    Assert.IsTrue(Pos('Copy', Items[4]) > 0, 'F5 keeps the built-in Copy label');
  finally
    PluginChrome.UnregisterPlugin('t.bars');
    CommandRegistry.UnregisterPlugin('t.bars');
    Spy.Free;
  end;
end;

{ TTestDualPanelStatus }

procedure TTestDualPanelStatus.TestPluginChromeInPanelsBars;
begin
  TestDualPanelStatus.TestPluginChromeInPanelsBars;
end;


// The F-bar and the menu show the keys the keymap has now.
procedure TestFBarFollowsKeymap;
var
  Items, Letters: TArray<string>;
  Hit: TFunctionBarHit;
  Key: Word;
  KeyChar: Char;
  Shift: TShiftState;
  Item: TSubmenuItem;
  Path: string;
  Act: TKeymapAction;
  Ctx: TKeymapContext;
begin
  // Keymap dialog: every action has a readable caption that fits its column.
  for Act := Succ(Low(TKeymapAction)) to High(TKeymapAction) do
    Assert.IsTrue((KeymapActionCaption(Act) <> '') and (Length(KeymapActionCaption(Act)) <= 38),
      'caption of ' + KeymapActionDisplayName(Act));
  for Ctx := Low(TKeymapContext) to High(TKeymapContext) do
    Assert.IsTrue(KeymapContextCaption(Ctx) <> '', 'context caption');

  // Defaults.
  FunctionBarGetItems(fbcViewer, [], Items, Letters);
  Assert.IsTrue(Items[3] = '4Hex', 'viewer F4 Hex');
  FunctionBarGetItems(fbcEditor, [ssCtrl], Items, Letters);
  Assert.IsTrue(Items[6] = '7Repl', 'editor Ctrl+F7 Replace in its slot');
  Assert.IsTrue((Length(Letters) > 0) and (Letters[0] = 'A:All'), 'editor Ctrl+A hint');
  FunctionBarGetItems(fbcPanels, [ssCtrl], Items, Letters);
  Assert.IsTrue((Length(Letters) = 10) and (Letters[9] = 'F:Path'),
    'Ctrl+F (the first key of Path) shown under Ctrl');
  FunctionBarGetItems(fbcViewer, [ssCtrl, ssShift], Items, Letters);
  Assert.IsTrue((Length(Letters) = 1) and (Letters[0] = 'F:Follow'),
    'Ctrl+Shift+A is not select all; Follow is the only hint');
  Item := Default(TSubmenuItem);
  Item.Action := tmaEditCopy;
  Item.Shortcut := 'json text';
  Assert.IsTrue(TopMenuItemShortcut(Item) = 'Ctrl+C / Ctrl+Ins', 'menu shows keymap keys');
  Item.Action := tmaFileSelectByExt;
  Assert.IsTrue(TopMenuItemShortcut(Item) = 'json text', 'no keymap action: menu.json text');

  // Hint keys resolve back to their keys.
  Hit := Default(TFunctionBarHit);
  Hit.Kind := fbhHint;
  Hit.HintKey := 'SEnt';
  Assert.IsTrue(FunctionBarHitToInput(Hit, [ssCtrl], Key, KeyChar, Shift) and
    (Key = vkReturn) and (Shift = [ssCtrl, ssShift]), 'SEnt = Shift+Enter');
  Hit.HintKey := '`';
  Assert.IsTrue(FunctionBarHitToInput(Hit, [ssCtrl], Key, KeyChar, Shift) and
    (Key = vkOemGrave), '` is the grave key, not Num0');

  // Rebound: DocHex on F9, DocSelectAll on Ctrl+E.
  Path := TPath.Combine(TPath.GetTempPath, 'mtn2-fbar-keymap.json');
  TFile.WriteAllText(Path, '{"profile":"NDN","bindings":{' +
    '"DocHex":{"key":"F9"},"DocSelectAll":{"key":"E","ctrl":true}}}');
  try
    ReloadKeymap(Path);
    FunctionBarGetItems(fbcViewer, [], Items, Letters);
    Assert.IsTrue(Items[8] = '9Hex', 'viewer Hex moved to F9');
    Assert.IsTrue(Items[3] = '4', 'F4 slot empty after the move');
    FunctionBarGetItems(fbcViewer, [ssCtrl], Items, Letters);
    Assert.IsTrue((Length(Letters) > 0) and (Letters[0] = 'E:All'), 'hint follows Ctrl+E');
    Item.Action := tmaEditHexToggle;
    Assert.IsTrue(TopMenuItemShortcut(Item) = 'F9', 'menu follows the rebinding');
  finally
    TFile.Delete(Path);
    ReloadKeymap('');
  end;
end;

procedure TTestDualPanelStatus.TestFBarFollowsKeymap;
begin
  TestDualPanelStatus.TestFBarFollowsKeymap;
end;

procedure TTestDualPanelStatus.TestExactSelectionSizeInStatus;
begin
  TestDualPanelStatus.TestExactSelectionSizeInStatus;
end;

procedure TTestDualPanelStatus.TestPosAndTruncate;
begin
  TestDualPanelStatus.TestPosAndTruncate;
end;

procedure TTestDualPanelStatus.TestChromeAndDefault;
begin
  TestDualPanelStatus.TestChromeAndDefault;
end;

procedure TTestDualPanelStatus.TestChromeContext;
begin
  TestDualPanelStatus.TestChromeContext;
end;

procedure TTestDualPanelStatus.TestPathSideAndItem;
begin
  TestDualPanelStatus.TestPathSideAndItem;
end;

procedure TTestDualPanelStatus.TestAssembleAndPaint;
begin
  TestDualPanelStatus.TestAssembleAndPaint;
end;

procedure TTestDualPanelStatus.TestReplaceHintMapsToF7;
begin
  TestDualPanelStatus.TestReplaceHintMapsToF7;
end;

procedure TTestDualPanelStatus.TestColoredPartsArePaintedOverPluginSegment;
const
  cFg: TAlphaColor = $FFFFFFFF;
  cBg: TAlphaColor = $FF202020;
  cRed: TAlphaColor = $FFC62828;
var
  Grid: TTerminalGrid;
  Segs: TArray<string>;
  Spans: TArray<TStatusSpans>;
  Part: TStatusSpan;
begin
  AllocTerminalGrid(Grid, 30, 1);
  Segs := ['host', 'ab'];
  SetLength(Spans, 2);
  Part := Default(TStatusSpan);
  Part.Text := 'a';
  Part.HasBg := True;
  Part.Bg := cRed;
  Part.Bold := True;
  Spans[1] := [Part];
  Part := Default(TStatusSpan);
  Part.Text := 'b';
  Spans[1] := Spans[1] + [Part];
  // No theme: the sections are joined with two spaces from column 1.
  DrawAppStatusLineRow(Grid, nil, 0, 30, Segs, cFg, cBg, Spans);
  Assert.AreEqual('a', string(Grid[0][7].CharValue), 'plugin segment starts after the host one');
  Assert.IsTrue(Grid[0][7].BgColor = cRed, 'colored part has its background');
  Assert.IsTrue(ccaBold in Grid[0][7].Attributes, 'bold part');
  Assert.IsTrue(Grid[0][7].FgColor = cFg, 'a part without text color keeps the line''s');
  Assert.IsTrue(Grid[0][8].BgColor = cBg, 'plain part keeps the line''s colors');
  Assert.IsTrue(Grid[0][1].BgColor = cBg, 'host section is not painted');
  Assert.IsTrue(Length(PluginStatusSpans(0, nil)) = 0, 'no segments, no parts');
end;

procedure TTestDualPanelStatus.TestCompactRunsUseShortTextsAndFitTheWidth;
var
  Runs: TStatusSpans;
  Run: TStatusSpan;
  Joined: string;
  SegOf: TArray<Integer>;
begin
  try
    PluginChrome.SetStatusSegmentStyled('t.cmp', 'git',
      '[{"t":" branch main ","role":"accent","s":" main "},{"t":" ","s":" "},' +
      '{"t":" modified 2 ","role":"warn","s":" ~2 "}]');
    PluginChrome.SetStatusSegmentStyled('t.cmp', 'rec', '[{"t":" REC now ","s":""},{"t":"x"}]');
    PluginChrome.SetStatusSegment('t.cmp', 'plain', '  text  ');
    Runs := CompactPluginRuns(80, SegOf);
    Joined := '';
    for Run in Runs do
      Joined := Joined + Run.Text;
    Assert.AreEqual(' main   ~2  x  text ', Joined, 'short texts, empty short dropped, plain trimmed');
    Assert.IsTrue(Runs[0].HasBg, 'role colors survive the compact form');
    Assert.AreEqual('0,0,0,-1,1,-1,2', string.Join(',', [SegOf[0].ToString, SegOf[1].ToString, SegOf[2].ToString, SegOf[3].ToString, SegOf[4].ToString, SegOf[5].ToString, SegOf[6].ToString]), 'runs map to their segments');
    Runs := CompactPluginRuns(12, SegOf);
    Joined := '';
    for Run in Runs do
      Joined := Joined + Run.Text;
    Assert.AreEqual(' main   ~2 ', Joined, 'later segments are dropped first');
    Runs := CompactPluginRuns(3, SegOf);
    Joined := '';
    for Run in Runs do
      Joined := Joined + Run.Text;
    Assert.AreEqual(' ma', Joined, 'a lone first segment is clipped');
  finally
    PluginChrome.UnregisterPlugin('t.cmp');
  end;
end;

procedure TTestDualPanelStatus.CompactPluginChipsLeaveTheWindowDragZone;
var
  Chrome: TTabBarChrome;
  Plugins: TCompactPluginLayout;
  HelpCol, GapCol, Hit: Integer;
begin
  try
    PluginChrome.SetStatusSegmentStyled('t.chips', 'help',
      '[{"t":" ? ","s":" ? ","c":"git.help"}]');
    PluginChrome.SetStatusSegment('t.chips', 'branch', 'main');
    Chrome := LayoutTabBarChrome(7, 80, True, nil);
    Plugins := LayoutCompactPluginChips(Chrome, False);
    HelpCol := Chrome.FreeRight - 9;
    Hit := Plugins.RunAt(HelpCol);
    Assert.IsTrue(Hit >= 0);
    Assert.AreEqual('git.help', Plugins.Runs[Hit].Command);
    Assert.IsFalse(HitTabBarDragZone(Chrome, False, HelpCol), 'help is a client hit');
    Assert.IsFalse(HitTabBarDragZone(Chrome, False, Chrome.FreeRight - 1), 'branch is a client hit');
    GapCol := HelpCol + 2;
    Assert.IsTrue(HitTabBarDragZone(Chrome, False, GapCol), 'separator can drag the window');
    Assert.IsTrue(HitTabBarDragZone(Chrome, False, Chrome.FreeLeft), 'space before the chips can drag the window');
    Assert.IsTrue(HitTabBarDragZone(Chrome, True, HelpCol), 'no compact chips with a visible status line');
    Assert.IsFalse(HitTabBarDragZone(Chrome, False, Chrome.FreeRight), 'outside the free area');
  finally
    PluginChrome.UnregisterPlugin('t.chips');
  end;
end;

procedure TTestDualPanelStatus.CompactPluginChipsClipAtCellBoundaries;
var
  Chrome: TTabBarChrome;
  Plugins: TCompactPluginLayout;
begin
  try
    PluginChrome.SetStatusSegmentStyled('t.wide', 'label',
      '[{"t":"' + #$4E00#$4E8C#$4E09 + '"},{"t":"!"}]');
    Chrome := LayoutTabBarChrome(7, 80, False, nil);
    Chrome.FreeLeft := Chrome.FreeRight - 5;
    Plugins := LayoutCompactPluginChips(Chrome, False);
    Assert.AreEqual(Chrome.FreeLeft + 1, Plugins.StartCol);
    Assert.AreEqual<Integer>(1, Length(Plugins.Runs));
    Assert.AreEqual(string(#$4E00#$4E8C), Plugins.Runs[0].Text);
    Assert.IsTrue(HitTabBarDragZone(Chrome, False, Chrome.FreeLeft));
    Assert.IsFalse(HitTabBarDragZone(Chrome, False, Chrome.FreeRight - 1));
  finally
    PluginChrome.UnregisterPlugin('t.wide');
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDualPanelStatus);

end.

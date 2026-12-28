unit TestCommandPalette;

{ The command palette (Shift+F9): the list of menu commands, the search over
  their captions and aliases, and the dialog that runs the chosen one. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestCommandPalette = class
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure TestCommandsThatCannotRunAreMarkedUnavailable;
    [Test] procedure TestUnavailableCommandsComeLastAndOnlyForAQuery;
    [Test] procedure TestContextLineSaysAnUnavailableCommandCannotRun;
    [Test] procedure TestEnterOnAnUnavailableCommandKeepsThePalette;
    [Test] procedure TestDimmedRowIsDrawnInAnotherColor;
    [Test] procedure TestShellFindsBackgroundConsoleInEveryLanguage;
    [Test] procedure TestEveryWordOfTheQueryMustMatch;
    [Test] procedure TestCaptionStartRanksBeforeInnerMatch;
    [Test] procedure TestInitialsFindACommand;
    [Test] procedure TestWildcardsStandForCharacters;
    [Test] procedure TestMenuJsonAliasesAreSearchWords;
    [Test] procedure TestUserAliasesFileAddsWords;
    [Test] procedure TestContextLineShowsHintOrNeighbours;
    [Test] procedure TestEveryMenuCommandHasADescription;
    [Test] procedure TestEveryDescriptionFitsTheContextLabel;
    [Test] procedure TestContextLineFollowsTheSelectedItem;
    [Test] procedure TestRecentCommandsComeFirstWithEmptyQuery;
    [Test] procedure TestRowTextFillsTheWidth;
    [Test] procedure TestRunItemRunsOnlyEnabledCommands;
    [Test] procedure TestShiftF9IsBoundToThePalette;
    [Test] procedure TestTypingNarrowsTheListAndEnterRuns;
    [Test] procedure TestEnterOnEmptyResultRunsNothing;
    [Test] procedure TestCtrlKOpensTheKeyListOnTheCommand;
    [Test] procedure TestCtrlKOnACommandWithoutKeyKeepsThePalette;
    [Test] procedure TestCtrlKOnAPluginCommandAsksForItsKeyEditor;
    [Test] procedure TestResumeKeepsTheSelectedCommand;
    [Test] procedure TestKeysWithoutMenuItemAreListedWithTheirShortcut;
    [Test] procedure TestKeyOnlyCommandRunsItsAction;
    [Test] procedure TestShortcutColumnIsSearched;
    [Test] procedure TestSettingsAreListedAndFoundByCaptionSectionAndWord;
    [Test] procedure TestPluginCommandWithoutMenuItemIsListedAndRuns;
    [Test] procedure TestDriveListItemsAreFoundByCaptionAndScheme;
    [Test] procedure TestDriveEntryOpensItsAddress;
    [Test] procedure TestSettingsAreFoundByTheLocalizedWord;
    [Test] procedure TestEveryMenuCommandAndBoundPanelOrGlobalKeyIsListed;
    [Test] procedure TestHiddenMenuCommandStaysOutOfKeyEntries;
    [Test] procedure TestFullscreenRequiresWindowSupport;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.UITypes, System.TypInfo,
  uStrings, uKeymap, uCharWidth, uTopMenuBar, uCommandPalette,
  uDialogHost, uDialogTypes, uDialogBuilders, uDialogRenderer, uDualPanelUiTypes, uDualPanelPaletteDialog,
  uDualPanelKeymapDialog, uCommandRegistry, uSettingsPages, uDriveInfo, uDriveItems,
  uTerminalTypes;

const
  cMenuJson =
    '{"categories":[{"title":"Files","hotChar":"F","items":[' +
    '{"caption":"Copy","hotChar":"C","shortcut":"F5","action":"tmaFileCopy"},' +
    '{"isSeparator":true},' +
    '{"caption":"Copy full path","hotChar":"P","shortcut":"","action":"tmaFileCopyPath"},' +
    '{"caption":"Move","hotChar":"M","shortcut":"F6","action":"tmaFileMove","aliases":"transfer, relocate"},' +
    '{"caption":"Delete","hotChar":"D","shortcut":"F8","action":"tmaFileDelete"}' +
    ']}]}';

var
  GExecuted: TTopMenuAction;
  GExecutedCount: Integer;
  GDisabled: TTopMenuAction;

function MakeMenu(const AJson: string = ''): TTopMenuController;
begin
  GExecuted := tmaNone;
  GExecutedCount := 0;
  GDisabled := tmaNone;
  Result := TTopMenuController.Create(nil, nil,
    procedure(AAction: TTopMenuAction)
    begin
      GExecuted := AAction;
      Inc(GExecutedCount);
    end);
  Result.OnIsActionEnabled :=
    function(AAction: TTopMenuAction): Boolean
    begin
      Result := AAction <> GDisabled;
    end;
  if AJson <> '' then
    Assert.IsTrue(Result.LoadMenuFromJson(AJson), 'test menu parses');
end;

function ItemKeyOf(const AItem: TSubmenuItem): string;
begin
  if AItem.IsPluginItem then
    Result := 'plugin:' + AItem.PluginId + ':' + AItem.Caption
  else
    Result := GetEnumName(TypeInfo(TTopMenuAction), Ord(AItem.Action));
end;

function IndexOfKey(const AEntries: TArray<TPaletteEntry>; const AKey: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(AEntries) do
    if AEntries[I].Key = AKey then
      Exit(I);
  Result := -1;
end;

function RankedKeys(const AEntries: TArray<TPaletteEntry>; const AQuery: string): TArray<string>;
var
  Ranked: TArray<Integer>;
  I: Integer;
begin
  Ranked := PaletteRank(AEntries, AQuery);
  SetLength(Result, Length(Ranked));
  for I := 0 to High(Ranked) do
    Result[I] := AEntries[Ranked[I]].Key;
end;

function Contains(const AKeys: TArray<string>; const AKey: string): Boolean;
var
  K: string;
begin
  for K in AKeys do
    if K = AKey then
      Exit(True);
  Result := False;
end;

procedure TTestCommandPalette.Setup;
begin
  SetLocale('en');
  PaletteForgetRecent;
end;

procedure TTestCommandPalette.TearDown;
begin
  SetLocale('en');
  PaletteForgetRecent;
end;

procedure TTestCommandPalette.TestCommandsThatCannotRunAreMarkedUnavailable;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
begin
  M := MakeMenu(cMenuJson);
  try
    E := BuildPaletteEntries(M);
    Assert.AreEqual<Integer>(4, Length(E), 'the separator is not a command');
    Assert.AreEqual('Copy', E[0].Title);
    Assert.AreEqual('Files', E[0].Category);
    Assert.AreEqual('F5', E[0].Shortcut);
    Assert.IsFalse(E[0].Unavailable);
    GDisabled := tmaFileMove;
    E := BuildPaletteEntries(M);
    Assert.AreEqual<Integer>(4, Length(E), 'a command that cannot run now is kept');
    Assert.IsTrue(E[IndexOfKey(E, 'tmaFileMove')].Unavailable);
    Assert.IsFalse(E[IndexOfKey(E, 'tmaFileDelete')].Unavailable);
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestUnavailableCommandsComeLastAndOnlyForAQuery;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Keys: TArray<string>;
begin
  M := MakeMenu(cMenuJson);
  try
    GDisabled := tmaFileCopy;
    E := BuildPaletteEntries(M);
    Keys := RankedKeys(E, '');
    Assert.AreEqual<Integer>(3, Length(Keys), 'the empty query lists only what can run');
    Assert.IsFalse(Contains(Keys, 'tmaFileCopy'));
    PaletteNoteRun('tmaFileCopy');
    Assert.IsFalse(Contains(RankedKeys(E, ''), 'tmaFileCopy'),
      'a recent command that cannot run is not listed either');
    Keys := RankedKeys(E, 'copy');
    Assert.AreEqual<Integer>(2, Length(Keys));
    Assert.AreEqual('tmaFileCopyPath', Keys[0],
      'a command that can run goes first, though Copy matches better');
    Assert.AreEqual('tmaFileCopy', Keys[1]);
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestContextLineSaysAnUnavailableCommandCannotRun;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
begin
  M := MakeMenu(cMenuJson);
  try
    GDisabled := tmaFileMove;
    E := BuildPaletteEntries(M);
    Assert.AreEqual('Not available now', PaletteContextText(E, IndexOfKey(E, 'tmaFileMove')));
    Assert.AreNotEqual('Not available now', PaletteContextText(E, IndexOfKey(E, 'tmaFileCopy')));
  finally
    M.Free;
  end;
end;

function MakePalette(ADialog: TDialogHost; AMenu: TTopMenuController): TCommandPaletteDialogController; forward;

function LabelText(ADialog: TDialogHost; const AId: string): string;
var
  I: Integer;
begin
  Result := '<none>';
  for I := 0 to ADialog.ControlCount - 1 do
    if ADialog.GetControl(I).Id = AId then
      Exit(ADialog.GetControl(I).Text);
end;

procedure TTestCommandPalette.TestEnterOnAnUnavailableCommandKeepsThePalette;
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  Key: Word;
  Ch: Char;
  I: Integer;
begin
  M := MakeMenu(cMenuJson);
  D := TDialogHost.Create(nil);
  try
    C := MakePalette(D, M);
    try
      GDisabled := tmaFileMove;
      C.OpenList;
      Assert.AreEqual<Integer>(3, C.RowCount);
      for I := 1 to 4 do
      begin
        Key := 0;
        Ch := 'move'[I];
        C.HandleFilterInput(Key, [], Ch);
      end;
      Assert.AreEqual<Integer>(1, C.RowCount, 'the grey command is found by a query');
      C.DispatchCommand('commands');
      Assert.AreEqual<Integer>(0, GExecutedCount, 'Enter does not run it');
      Assert.IsTrue(D.Visible, 'the palette stays open');
      Assert.AreEqual<Integer>(1, C.RowCount);
      Assert.AreEqual('Not available now', LabelText(D, 'context'));
      C.DispatchCommand('cancel');
      Assert.IsFalse(D.Visible, 'Esc still closes it');
    finally
      C.Free;
    end;
  finally
    D.Free;
    M.Free;
  end;
end;

function GridRowText(const AGrid: TTerminalGrid; AY: Integer): string;
var
  X: Integer;
begin
  Result := '';
  for X := 0 to High(AGrid[AY]) do
    Result := Result + AGrid[AY][X].CharValue;
end;

function FindGridText(const AGrid: TTerminalGrid; const AText: string): TCharCell;
var
  Y, X: Integer;
begin
  for Y := 0 to High(AGrid) do
  begin
    X := Pos(AText, GridRowText(AGrid, Y));
    if X > 0 then
      Exit(AGrid[Y][X - 1]);
  end;
  Assert.Fail(AText + ' is drawn');
  Result := Default(TCharCell);
end;

procedure TTestCommandPalette.TestDimmedRowIsDrawnInAnotherColor;
const
  W = 100;
  H = 30;
var
  Grid: TTerminalGrid;
  D: TDialogHost;
  Y, X: Integer;
  Normal, Dimmed: TCharCell;
begin
  SetLength(Grid, H);
  for Y := 0 to H - 1 do
  begin
    SetLength(Grid[Y], W);
    for X := 0 to W - 1 do
      Grid[Y][X] := TCharCell.Make(' ', TAlphaColor($FFAAAAAA), TAlphaColor($FF000000));
  end;
  D := TDialogHost.Create(nil);
  try
    D.Open(BuildCommandPaletteDialog(['Alpha', 'Gamma', 'Beta'], 0, '',
      [False, False, True]),
      procedure(const AControlId, AValuesJson: string)
      begin
      end);
    D.Draw(Grid, W, H);
    Normal := FindGridText(Grid, 'Gamma');
    Dimmed := FindGridText(Grid, 'Beta');
    Assert.AreEqual(Normal.BgColor, Dimmed.BgColor, 'the background is the list''s own');
    Assert.AreNotEqual(Normal.FgColor, Dimmed.FgColor, 'the text of a dimmed row is grey');
  finally
    D.Free;
  end;
end;

procedure TTestCommandPalette.TestShellFindsBackgroundConsoleInEveryLanguage;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
begin
  M := MakeMenu;
  try
    E := BuildPaletteEntries(M);
    Assert.IsTrue(Contains(RankedKeys(E, 'shell'), 'tmaCmdConsoleProfile'),
      'the English alias finds the command in an English menu');
    Assert.IsFalse(Contains(RankedKeys(E, 'оболочка'), 'tmaCmdConsoleProfile'),
      'the Russian words belong to the Russian locale');
    SetLocale('ru');
    M.BuildMenuStructure;
    E := BuildPaletteEntries(M);
    Assert.IsTrue(Contains(RankedKeys(E, 'shell'), 'tmaCmdConsoleProfile'),
      'the English alias finds the command in a Russian menu');
    Assert.IsTrue(Contains(RankedKeys(E, 'оболочка'), 'tmaCmdConsoleProfile'),
      'the Russian alias finds it in a Russian menu');
    Assert.IsTrue(Contains(RankedKeys(E, 'фонов'), 'tmaCmdConsoleProfile'),
      'the translated caption finds it');
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestEveryWordOfTheQueryMustMatch;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Keys: TArray<string>;
begin
  M := MakeMenu(cMenuJson);
  try
    E := BuildPaletteEntries(M);
    Keys := RankedKeys(E, 'copy path');
    Assert.AreEqual<Integer>(1, Length(Keys));
    Assert.AreEqual('tmaFileCopyPath', Keys[0]);
    Assert.AreEqual<Integer>(0, Length(RankedKeys(E, 'copy zzz')), 'one unmatched word rejects the entry');
    Assert.AreEqual<Integer>(Length(E), Length(RankedKeys(E, '  ')), 'blank text lists everything');
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestCaptionStartRanksBeforeInnerMatch;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Keys: TArray<string>;
begin
  M := MakeMenu(cMenuJson);
  try
    E := BuildPaletteEntries(M);
    Keys := RankedKeys(E, 'p');
    Assert.AreEqual('tmaFileCopyPath', Keys[0], 'a word that starts with p');
    Keys := RankedKeys(E, 'co');
    Assert.AreEqual('tmaFileCopy', Keys[0], 'ties keep the menu order');
    Assert.AreEqual('tmaFileCopyPath', Keys[1]);
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestInitialsFindACommand;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
begin
  M := MakeMenu;
  try
    E := BuildPaletteEntries(M);
    Assert.IsTrue(Contains(RankedKeys(E, 'bc'), 'tmaCmdConsoleProfile'),
      'the initials of "Background console" find it');
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestWildcardsStandForCharacters;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Keys: TArray<string>;
begin
  M := MakeMenu(cMenuJson);
  try
    E := BuildPaletteEntries(M);
    Keys := RankedKeys(E, 'c?py');
    Assert.IsTrue(Contains(Keys, 'tmaFileCopy') and Contains(Keys, 'tmaFileCopyPath'),
      '? stands for one character');
    Assert.AreEqual<Integer>(0, Length(RankedKeys(E, 'c?y')), '? is exactly one character');
    Keys := RankedKeys(E, 'mo*e');
    Assert.AreEqual('tmaFileMove', Keys[0], '* stands for a run of characters');
    Keys := RankedKeys(E, 'co*path');
    Assert.AreEqual<Integer>(1, Length(Keys));
    Assert.AreEqual('tmaFileCopyPath', Keys[0], '* crosses the words of a caption');
    Assert.AreEqual<Integer>(Length(E), Length(RankedKeys(E, '*')), 'a lone * matches all');
    Assert.AreEqual<Integer>(0, Length(RankedKeys(E, 'z*')));
    Assert.AreEqual<Integer>(0, Length(RankedKeys(E, 'mo*e copy')),
      'every word still has to match');
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestMenuJsonAliasesAreSearchWords;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
begin
  M := MakeMenu(cMenuJson);
  try
    E := BuildPaletteEntries(M, 'no-such-aliases.json');
    Assert.AreEqual('tmaFileMove', RankedKeys(E, 'transfer')[0]);
    Assert.AreEqual<Integer>(0, Length(RankedKeys(E, 'clone')), 'a word nobody lists finds nothing');
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestEveryMenuCommandHasADescription;
const
  cLocales: array[0..3] of string = ('en', 'ru', 'de', 'zh');
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Loc: string;
  I: Integer;
begin
  for Loc in cLocales do
  begin
    SetLocale(Loc);
    M := MakeMenu;
    try
      E := BuildPaletteEntries(M);
      Assert.IsTrue(Length(E) > 100, 'the menu lists its commands');
      for I := 0 to High(E) do
        Assert.IsTrue(E[I].Description <> '',
          'no description for ' + E[I].Key + ' in ' + Loc);
    finally
      M.Free;
    end;
  end;
end;

procedure TTestCommandPalette.TestEveryDescriptionFitsTheContextLabel;
const
  cLocales: array[0..3] of string = ('en', 'ru', 'de', 'zh');
var
  Decl: TDialogDeclaration;
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Loc: string;
  I, W, H: Integer;
begin
  Decl := BuildCommandPaletteDialog([], 0, '');
  W := 0;
  H := 0;
  for I := 0 to High(Decl.Controls) do
    if Decl.Controls[I].Id = 'context' then
    begin
      W := Decl.Controls[I].BoxW;
      H := Decl.Controls[I].BoxH;
    end;
  Assert.IsTrue((W > 0) and (H >= 2), 'the context label has room for two lines');
  for Loc in cLocales do
  begin
    SetLocale(Loc);
    M := MakeMenu;
    try
      E := BuildPaletteEntries(M);
      for I := 0 to High(E) do
        Assert.IsTrue(Length(TDialogRenderer.WrapLabelLines(E[I].Description, W)) <= H,
          'description of ' + E[I].Key + ' fits the label in ' + Loc);
    finally
      M.Free;
    end;
  end;
end;

procedure TTestCommandPalette.TestContextLineShowsHintOrNeighbours;
const
  cJson =
    '{"categories":[{"title":"Files","hotChar":"F","items":[' +
    '{"caption":"Copy","hotChar":"C","shortcut":"F5","action":"tmaFileCopy"},' +
    '{"caption":"Move","hotChar":"M","shortcut":"F6","action":"tmaFileMove","hint":"Moves the files."},' +
    '{"caption":"Delete","hotChar":"D","shortcut":"F8","action":"tmaFileDelete"}' +
    ']}]}';
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
begin
  M := MakeMenu(cJson);
  try
    E := BuildPaletteEntries(M);
    Assert.AreEqual('Moves the files.', PaletteContextText(E, IndexOfKey(E, 'tmaFileMove')),
      'a command with a hint shows it');
    Assert.AreEqual('Files: [Copy] | Move',
      PaletteContextText(E, IndexOfKey(E, 'tmaFileCopy')),
      'the first command has no previous neighbour');
    Assert.AreEqual('Files: Move | [Delete]',
      PaletteContextText(E, IndexOfKey(E, 'tmaFileDelete')),
      'the last command has no next neighbour');
    Assert.AreEqual('', PaletteContextText(E, -1), 'no selection, no line');
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestUserAliasesFileAddsWords;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Path: string;
begin
  Path := TPath.Combine(TPath.GetTempPath, 'mtn2-test-aliases.json');
  M := MakeMenu(cMenuJson);
  try
    TFile.WriteAllText(Path,
      '{"//": "note", "tmaFileCopy": ["clone", "dup"], "tmaFileDelete": "shred, zap"}',
      TEncoding.UTF8);
    E := BuildPaletteEntries(M, Path);
    Assert.AreEqual('tmaFileCopy', RankedKeys(E, 'clone')[0], 'a list of words');
    Assert.AreEqual('tmaFileDelete', RankedKeys(E, 'zap')[0], 'a comma separated string');
    Assert.AreEqual('tmaFileMove', RankedKeys(E, 'transfer')[0], 'the built-in words stay');
    Assert.AreEqual<Integer>(0, Length(RankedKeys(E, 'note')), 'a "//" key is a comment');

    TFile.WriteAllText(Path, 'not json', TEncoding.UTF8);
    E := BuildPaletteEntries(M, Path);
    Assert.AreEqual<Integer>(4, Length(E), 'a malformed file adds nothing and breaks nothing');
    Assert.AreEqual('tmaFileMove', RankedKeys(E, 'transfer')[0]);
  finally
    TFile.Delete(Path);
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestRecentCommandsComeFirstWithEmptyQuery;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Keys: TArray<string>;
begin
  M := MakeMenu(cMenuJson);
  try
    E := BuildPaletteEntries(M);
    Assert.AreEqual('tmaFileCopy', RankedKeys(E, '')[0], 'menu order when nothing was run');
    PaletteNoteRun('tmaFileDelete');
    PaletteNoteRun('tmaFileMove');
    Keys := RankedKeys(E, '');
    Assert.AreEqual('tmaFileMove', Keys[0], 'the newest first');
    Assert.AreEqual('tmaFileDelete', Keys[1]);
    Assert.AreEqual('tmaFileCopy', Keys[2]);
    Assert.AreEqual<Integer>(Length(E), Length(Keys));
    Assert.AreEqual('tmaFileMove', RankedKeys(E, 'm')[0]);
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestRowTextFillsTheWidth;
var
  E: TPaletteEntry;
begin
  E.Title := 'A caption that is much longer than the column it is drawn in, so it is cut';
  E.Category := 'Commands';
  E.Shortcut := 'Ctrl+Alt+O';
  Assert.AreEqual<Integer>(76, TextDisplayWidth(PaletteRowText(E, 76)));
  E.Title := 'Short';
  Assert.AreEqual<Integer>(76, TextDisplayWidth(PaletteRowText(E, 76)));
  E.Title := #$547D#$4EE4#$9762#$677F;
  Assert.AreEqual<Integer>(76, TextDisplayWidth(PaletteRowText(E, 76)), 'wide characters count two cells');
end;

procedure TTestCommandPalette.TestRunItemRunsOnlyEnabledCommands;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
begin
  M := MakeMenu(cMenuJson);
  try
    E := BuildPaletteEntries(M);
    Assert.IsTrue(M.RunItem(E[IndexOfKey(E, 'tmaFileMove')].Item));
    Assert.AreEqual(Ord(tmaFileMove), Ord(GExecuted));
    GDisabled := tmaFileMove;
    GExecuted := tmaNone;
    Assert.IsFalse(M.RunItem(E[IndexOfKey(E, 'tmaFileMove')].Item), 'it became unavailable');
    Assert.AreEqual(Ord(tmaNone), Ord(GExecuted));
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestShiftF9IsBoundToThePalette;
var
  Profile: TKeymapProfile;
begin
  Profile := GetDefaultNDNProfile;
  Assert.AreEqual(Ord(kaCommandPalette),
    Ord(MatchActionIn(Profile, [kcGlobal], vkF9, [ssShift])));
  Assert.AreEqual(Ord(kaTopMenu), Ord(MatchActionIn(Profile, [kcGlobal], vkF9, [])),
    'F9 still opens the menu');
  Assert.AreEqual(Ord(kcGlobal), Ord(KeymapActionContext(kaCommandPalette)));
  Profile := GetDefaultFARProfile;
  Assert.AreEqual(Ord(kaCommandPalette),
    Ord(MatchActionIn(Profile, [kcGlobal], vkF9, [ssShift])));
end;

var
  GKind: THostDialogKind;

function MakePalette(ADialog: TDialogHost; AMenu: TTopMenuController): TCommandPaletteDialogController;
begin
  GKind := hdkNone;
  Result := TCommandPaletteDialogController.Create(ADialog,
    procedure(const AControlId, AValuesJson: string)
    begin
    end,
    procedure(AKind: THostDialogKind)
    begin
      GKind := AKind;
    end,
    procedure
    begin
    end,
    function: Boolean
    begin
      Result := True;
    end,
    procedure
    begin
    end,
    function: TTopMenuController
    begin
      Result := AMenu;
    end);
end;

procedure TTestCommandPalette.TestCtrlKOpensTheKeyListOnTheCommand;
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  K: TKeymapDialogController;
  Key: Word;
  Ch: Char;
  Asked: TKeymapAction;
  Sel: Integer;
  I: Integer;
begin
  M := MakeMenu(cMenuJson);
  D := TDialogHost.Create(nil);
  K := nil;
  try
    C := MakePalette(D, M);
    K := TKeymapDialogController.Create(D,
      procedure(const AControlId, AValuesJson: string) begin end,
      procedure(AKind: THostDialogKind) begin end,
      procedure begin end,
      function: Boolean begin Result := True; end,
      procedure begin end);
    try
      Asked := kaNone;
      C.OnAssignKey :=
        function(AAction: TKeymapAction; const APluginCommand: string): Boolean
        begin
          Asked := AAction;
          K.OpenList(AAction);
          Result := True;
        end;
      C.OpenList;
      for I := 1 to 4 do
      begin
        Key := 0;
        Ch := 'move'[I];
        C.HandleFilterInput(Key, [], Ch);
      end;
      Key := Ord('K');
      Ch := #0;
      Assert.IsTrue(C.HandleFilterInput(Key, [ssCtrl], Ch), 'Ctrl+K is taken by the palette');
      Assert.AreEqual(Ord(TopMenuKeymapAction(tmaFileMove)), Ord(Asked),
        'the key list is asked for the action of the selected command');
      Assert.AreNotEqual(Ord(kaNone), Ord(Asked));
      Assert.AreEqual<Integer>(0, C.RowCount, 'the palette is closed');
      Sel := D.GetListSelectedIndex('actions');
      Assert.IsTrue(Sel > 1, 'the list is scrolled to the command, not left at the top');
      for I := 0 to D.ControlCount - 1 do
        if D.GetControl(I).Id = 'actions' then
          Assert.IsTrue(Pos(KeymapActionCaption(Asked), D.GetControl(I).Items[Sel]) > 0,
            'the selected row is the command');

      // Closing the key list brings the palette back as it was left.
      K.OnListClosed :=
        procedure
        begin
          C.Resume;
        end;
      GKind := hdkNone;
      K.DispatchCommand(hdkKeymap, 'cancel');
      Assert.AreEqual(Ord(hdkCommandPalette), Ord(GKind), 'the palette is the open dialog again');
      Assert.AreEqual('move', D.GetInputValue('query'), 'the search text is kept');
      Assert.AreEqual<Integer>(1, C.RowCount, 'the same narrowed list');
      Assert.AreEqual<Integer>(0, D.GetListSelectedIndex('commands'), 'the same command is selected');
    finally
      K.Free;
      C.Free;
    end;
  finally
    D.Free;
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestResumeKeepsTheSelectedCommand;
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  Key: Word;
  Ch: Char;
  Before: Integer;
begin
  M := MakeMenu(cMenuJson);
  D := TDialogHost.Create(nil);
  try
    C := MakePalette(D, M);
    try
      C.OnAssignKey :=
        function(AAction: TKeymapAction; const APluginCommand: string): Boolean
        begin
          Result := True;
        end;
      C.OpenList;
      Key := vkDown;
      Ch := #0;
      D.HandleInput(Key, [], Ch);
      Key := vkDown;
      D.HandleInput(Key, [], Ch);
      Before := D.GetListSelectedIndex('commands');
      Assert.IsTrue(Before > 0, 'a command below the first is selected');
      Key := Ord('K');
      Ch := #0;
      C.HandleFilterInput(Key, [ssCtrl], Ch);
      Assert.AreEqual<Integer>(0, C.RowCount, 'the palette is left');
      C.Resume;
      Assert.AreEqual<Integer>(Before, D.GetListSelectedIndex('commands'),
        'the same command is selected on return');
    finally
      C.Free;
    end;
  finally
    D.Free;
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestCtrlKOnAPluginCommandAsksForItsKeyEditor;
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  Key: Word;
  Ch: Char;
  Asked: TKeymapAction;
  AskedCommand: string;
  I: Integer;
begin
  M := MakeMenu(cMenuJson);
  D := TDialogHost.Create(nil);
  try
    CommandRegistry.RegisterCommand('t.pal', 't.pal.zqxrun', procedure begin end);
    C := MakePalette(D, M);
    try
      Asked := kaCopy;
      AskedCommand := '';
      C.OnAssignKey :=
        function(AAction: TKeymapAction; const APluginCommand: string): Boolean
        begin
          Asked := AAction;
          AskedCommand := APluginCommand;
          Result := False;
        end;
      C.OpenList;
      for I := 1 to Length('zqxrun') do
      begin
        Key := 0;
        Ch := 'zqxrun'[I];
        C.HandleFilterInput(Key, [], Ch);
      end;
      Assert.AreEqual<Integer>(1, C.RowCount, 'the plugin command is found');
      Key := Ord('K');
      Ch := #0;
      Assert.IsTrue(C.HandleFilterInput(Key, [ssCtrl], Ch));
      Assert.AreEqual('t.pal.zqxrun', AskedCommand, 'the editor is asked for the plugin command');
      Assert.AreEqual(Ord(kaNone), Ord(Asked), 'and not for a keymap action');
    finally
      C.Free;
    end;
  finally
    CommandRegistry.UnregisterPlugin('t.pal');
    D.Free;
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestCtrlKOnACommandWithoutKeyKeepsThePalette;
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  Key: Word;
  Ch: Char;
  Asked: TKeymapAction;
  Calls: Integer;
begin
  M := MakeMenu(
    '{"categories":[{"title":"Files","hotChar":"F","items":[' +
    '{"caption":"Without key","hotChar":"W","shortcut":"","action":"tmaFileSelectByExt"}]}]}');
  D := TDialogHost.Create(nil);
  try
    C := MakePalette(D, M);
    try
      Assert.AreEqual(Ord(kaNone), Ord(TopMenuKeymapAction(tmaFileSelectByExt)),
        'the test command has no key of its own');
      Asked := kaCopy;
      Calls := 0;
      C.OnAssignKey :=
        function(AAction: TKeymapAction; const APluginCommand: string): Boolean
        begin
          Inc(Calls);
          Asked := AAction;
          Result := False;
        end;
      C.OpenList;
      Assert.IsTrue(C.RowCount > 0, 'the command is listed');
      Key := Ord('K');
      Ch := #0;
      Assert.IsTrue(C.HandleFilterInput(Key, [ssCtrl], Ch));
      Assert.AreEqual<Integer>(1, Calls);
      Assert.AreEqual(Ord(kaNone), Ord(Asked), 'a command with no key is reported as such');
      Assert.IsTrue(C.RowCount > 0, 'the palette stays open');
    finally
      C.Free;
    end;
  finally
    D.Free;
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestContextLineFollowsTheSelectedItem;
const
  cJson =
    '{"categories":[{"title":"Files","hotChar":"F","items":[' +
    '{"caption":"Copy","hotChar":"C","shortcut":"F5","action":"tmaFileCopy"},' +
    '{"caption":"Move","hotChar":"M","shortcut":"F6","action":"tmaFileMove","hint":"Moves the files."}' +
    ']}]}';
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  Key: Word;
  Ch: Char;

  function ContextText: string;
  var
    I: Integer;
  begin
    Result := '<none>';
    for I := 0 to D.ControlCount - 1 do
      if D.GetControl(I).Id = 'context' then
        Exit(D.GetControl(I).Text);
  end;

begin
  M := MakeMenu(cJson);
  D := TDialogHost.Create(nil);
  try
    C := MakePalette(D, M);
    try
      C.OpenList;
      Assert.AreEqual('Files: [Copy] | Move', ContextText, 'the first item is selected');
      Key := vkDown;
      Ch := #0;
      D.HandleInput(Key, [], Ch);
      Assert.AreEqual<Integer>(1, D.GetListSelectedIndex('commands'), 'Down moves the list selection');
      Assert.AreEqual('Moves the files.', ContextText, 'moving the selection changes the line');
    finally
      C.Free;
    end;
  finally
    D.Free;
  end;
end;

procedure TTestCommandPalette.TestTypingNarrowsTheListAndEnterRuns;
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  Key: Word;
  Ch: Char;
  I: Integer;
begin
  M := MakeMenu(cMenuJson);
  D := TDialogHost.Create(nil);
  try
    C := MakePalette(D, M);
    try
      C.OpenList;
      Assert.AreEqual(Ord(hdkCommandPalette), Ord(GKind));
      Assert.AreEqual<Integer>(4, C.RowCount);
      Key := 0;
      Ch := 'd';
      Assert.IsTrue(C.HandleFilterInput(Key, [], Ch), 'a letter is consumed');
      Ch := 'e';
      C.HandleFilterInput(Key, [], Ch);
      Ch := 'l';
      C.HandleFilterInput(Key, [], Ch);
      Assert.AreEqual<Integer>(1, C.RowCount, 'only Delete contains del');
      Assert.AreEqual('del', D.GetInputValue('query'), 'the search text is shown in the field');
      Key := vkBack;
      Ch := #0;
      Assert.IsTrue(C.HandleFilterInput(Key, [], Ch));
      Key := vkBack;
      C.HandleFilterInput(Key, [], Ch);
      Key := vkBack;
      C.HandleFilterInput(Key, [], Ch);
      Assert.AreEqual<Integer>(4, C.RowCount, 'Backspace widens the list again');
      Key := 0;
      for I := 1 to 4 do
      begin
        Key := 0;
        Ch := 'move'[I];
        C.HandleFilterInput(Key, [], Ch);
      end;
      C.DispatchCommand('commands');
      Assert.AreEqual(Ord(tmaFileMove), Ord(GExecuted), 'Enter runs the listed command');
      Assert.AreEqual<Integer>(1, GExecutedCount);
      Assert.AreEqual('tmaFileMove', RankedKeys(BuildPaletteEntries(M), '')[0],
        'the command that ran is on top next time');
    finally
      C.Free;
    end;
  finally
    D.Free;
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestEnterOnEmptyResultRunsNothing;
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  Key: Word;
  Ch: Char;
begin
  M := MakeMenu(cMenuJson);
  D := TDialogHost.Create(nil);
  try
    C := MakePalette(D, M);
    try
      C.OpenList;
      Key := 0;
      Ch := 'z';
      C.HandleFilterInput(Key, [], Ch);
      Assert.AreEqual<Integer>(0, C.RowCount);
      C.DispatchCommand('commands');
      Assert.AreEqual<Integer>(0, GExecutedCount);
    finally
      C.Free;
    end;
  finally
    D.Free;
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestKeysWithoutMenuItemAreListedWithTheirShortcut;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  I: Integer;
begin
  M := MakeMenu(cMenuJson);
  try
    E := BuildPaletteEntries(M);
    AppendKeymapOnlyEntries(M, KeymapActionCaption, E);
    I := IndexOfKey(E, 'key:RunInBackground');
    Assert.IsTrue(I >= 0, 'an action no menu item runs is listed');
    Assert.AreEqual(Ord(kaRunInBackground), Ord(E[I].Action));
    Assert.IsTrue(Pos('Enter', E[I].Shortcut) > 0, 'its keys are shown');
    Assert.AreEqual('Keys', E[I].Category);
    Assert.IsTrue(IndexOfKey(E, 'tmaFileCopy') >= 0, 'menu commands stay');
    Assert.IsTrue(IndexOfKey(E, 'key:Copy') < 0, 'an action with a menu item is not listed twice');
    Assert.IsTrue(Contains(RankedKeys(E, 'background'), 'key:RunInBackground'),
      'found by its caption');
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestKeyOnlyCommandRunsItsAction;
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  Ran: TKeymapAction;
  Key: Word;
  Ch: Char;
  S: string;
  I: Integer;
begin
  Ran := kaNone;
  M := MakeMenu(cMenuJson);
  D := TDialogHost.Create(nil);
  try
    C := MakePalette(D, M);
    try
      C.OnRunAction :=
        procedure(AAction: TKeymapAction)
        begin
          Ran := AAction;
        end;
      C.OpenList;
      S := 'in a new tab';
      for I := 1 to Length(S) do
      begin
        Key := 0;
        Ch := S[I];
        C.HandleFilterInput(Key, [], Ch);
      end;
      Assert.IsTrue(C.RowCount >= 1, 'the query finds the action');
      C.DispatchCommand('commands');
      Assert.AreEqual(Ord(kaRunInNewTab), Ord(Ran), 'Enter runs the action of the key');
      Assert.AreEqual<Integer>(0, GExecutedCount, 'no menu command ran');
    finally
      C.Free;
    end;
  finally
    D.Free;
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestSettingsAreListedAndFoundByCaptionSectionAndWord;
var
  Fields: TArray<TSettingField>;
  Entries: TArray<TPaletteEntry>;
  Rank: TArray<Integer>;
begin
  SetLength(Fields, 2);
  Fields[0].Id := 'editor_autowrap';
  Fields[0].Caption := 'Auto-wrap long lines while typing';
  Fields[0].Hint := 'Breaks the line at the last space.';
  Fields[0].Section := 'Editor';
  Fields[1].Id := 'vim_keys';
  Fields[1].Caption := 'Vim keys on the panel';
  Fields[1].Hint := 'Vim-style keys.';
  Fields[1].Section := 'Keyboard';
  AppendSettingEntries(Fields, Entries);
  Assert.AreEqual<Integer>(2, Length(Entries), 'one entry per field');
  Assert.AreEqual('setting:editor_autowrap', Entries[0].Key, 'stable key');
  Assert.AreEqual('editor_autowrap', Entries[0].SettingId, 'field to open');
  Assert.AreEqual('Editor', Entries[0].Category, 'the section is the category');
  Assert.AreEqual('Breaks the line at the last space.', PaletteContextText(Entries, 0), 'hint under the list');
  Rank := PaletteRank(Entries, 'wrap');
  Assert.AreEqual<Integer>(1, Length(Rank), 'found by caption');
  Assert.AreEqual<Integer>(0, Rank[0], 'the right entry');
  Rank := PaletteRank(Entries, 'keyboard');
  Assert.AreEqual<Integer>(1, Length(Rank), 'found by section');
  Rank := PaletteRank(Entries, 'settings vim');
  Assert.AreEqual<Integer>(1, Length(Rank), 'found by the word settings');
  Assert.AreEqual<Integer>(1, Rank[0], 'the right entry for the word');
end;

procedure TTestCommandPalette.TestDriveListItemsAreFoundByCaptionAndScheme;
var
  E: TArray<TPaletteEntry>;
  I: Integer;
begin
  Assert.IsTrue(DriveItems.RegisterItem('mtn.test', 'phone', 'Phone files', 'phonetest:///', 125));
  try
    AppendDriveEntries(E);
    Assert.AreEqual<Integer>(ChangeDriveItemCount, Length(E), 'one entry per numbered item');
    I := IndexOfKey(E, 'drive:phonetest:///');
    Assert.IsTrue(I >= 0, 'the plugin item is listed');
    Assert.AreEqual('Phone files', E[I].Title);
    Assert.AreEqual('phonetest:///', E[I].DriveUri);
    Assert.AreEqual('Change Drive', E[I].Category);
    Assert.IsTrue(IndexOfKey(E, 'drive:recycle:///') >= 0, 'a built-in item is listed');
    Assert.IsTrue(Contains(RankedKeys(E, 'phone files'), 'drive:phonetest:///'), 'found by caption');
    Assert.IsTrue(Contains(RankedKeys(E, 'phonetest'), 'drive:phonetest:///'), 'found by scheme');
    Assert.IsTrue(Contains(RankedKeys(E, 'drive phone'), 'drive:phonetest:///'),
      'found by the word drive');
  finally
    DriveItems.UnregisterPlugin('mtn.test');
  end;
end;

procedure TTestCommandPalette.TestDriveEntryOpensItsAddress;
var
  M: TTopMenuController;
  D: TDialogHost;
  C: TCommandPaletteDialogController;
  Opened: string;
  Key: Word;
  Ch: Char;
  S: string;
  I: Integer;
begin
  Opened := '';
  Assert.IsTrue(DriveItems.RegisterItem('mtn.test', 'phone', 'Phone files', 'phonetest:///', 125));
  M := MakeMenu(cMenuJson);
  D := TDialogHost.Create(nil);
  try
    C := MakePalette(D, M);
    try
      C.OnOpenDrive :=
        procedure(const AUri: string)
        begin
          Opened := AUri;
        end;
      C.OpenList;
      S := 'phone files';
      for I := 1 to Length(S) do
      begin
        Key := 0;
        Ch := S[I];
        C.HandleFilterInput(Key, [], Ch);
      end;
      Assert.AreEqual<Integer>(1, C.RowCount, 'the query leaves the drive entry');
      C.DispatchCommand('commands');
      Assert.AreEqual('phonetest:///', Opened, 'Enter opens the address');
      Assert.AreEqual<Integer>(0, GExecutedCount, 'no menu command ran');
    finally
      C.Free;
    end;
  finally
    D.Free;
    M.Free;
    DriveItems.UnregisterPlugin('mtn.test');
  end;
end;

procedure TTestCommandPalette.TestSettingsAreFoundByTheLocalizedWord;
var
  Fields: TArray<TSettingField>;
  Entries: TArray<TPaletteEntry>;
begin
  SetLocale('ru');
  SetLength(Fields, 1);
  Fields[0].Id := 'vim_keys';
  Fields[0].Caption := 'Vim keys';
  Fields[0].Section := 'Keyboard';
  AppendSettingEntries(Fields, Entries);
  Assert.IsTrue(Contains(RankedKeys(Entries, #$043D#$0430#$0441#$0442#$0440#$043E#$0439#$043A#$0438),
    'setting:vim_keys'));
end;

procedure TTestCommandPalette.TestShortcutColumnIsSearched;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Keys: TArray<string>;
begin
  M := MakeMenu(cMenuJson);
  try
    E := BuildPaletteEntries(M);
    AppendKeymapOnlyEntries(M, KeymapActionCaption, E);
    Keys := RankedKeys(E, 'f5');
    Assert.IsTrue(Contains(Keys, 'tmaFileCopy'), 'F5 finds the command bound to F5');
    Assert.IsTrue(not Contains(Keys, 'tmaFileMove'), 'F5 does not find the command bound to F6');
    Assert.AreEqual('tmaFileCopy', Keys[0], 'a command bound to the key comes first');
    Assert.IsTrue(Contains(RankedKeys(E, 'F5'), 'tmaFileCopy'), 'the case of the key does not matter');
    Keys := RankedKeys(E, 'shift');
    Assert.IsTrue(Contains(Keys, 'key:RunInBackground'), 'a modifier finds the chords that use it');
    Keys := RankedKeys(E, 'alt+shift+enter');
    Assert.IsTrue(Contains(Keys, 'key:RunInBackground'), 'a whole chord finds its command');
    Assert.IsTrue(not Contains(Keys, 'key:RunInNewTab'), 'another chord is not found');
    Assert.IsTrue(not Contains(RankedKeys(E, 'f'), 'key:RunInBackground'),
      'a letter does not match inside a key name such as Shift');
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestHiddenMenuCommandStaysOutOfKeyEntries;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
begin
  M := MakeMenu(cMenuJson);
  try
    M.OnIsActionVisible :=
      function(AAction: TTopMenuAction): Boolean
      begin
        Result := AAction <> tmaFileCopy;
      end;
    E := BuildPaletteEntries(M);
    AppendKeymapOnlyEntries(M, KeymapActionCaption, E);
    Assert.IsTrue(IndexOfKey(E, 'tmaFileCopy') < 0);
    Assert.IsTrue(IndexOfKey(E, 'key:Copy') < 0);
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestFullscreenRequiresWindowSupport;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
begin
  M := MakeMenu;
  try
    E := BuildPaletteEntries(M);
    AppendKeymapOnlyEntries(M, KeymapActionCaption, E);
    Assert.IsTrue(IndexOfKey(E, 'key:ToggleFullscreen') < 0);
    E := BuildPaletteEntries(M);
    AppendKeymapOnlyEntries(M, KeymapActionCaption, E, True);
    Assert.IsTrue(IndexOfKey(E, 'key:ToggleFullscreen') >= 0);
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestEveryMenuCommandAndBoundPanelOrGlobalKeyIsListed;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Listed: array[TKeymapAction] of Boolean;
  A: TKeymapAction;
  Missing: string;
begin
  FillChar(Listed, SizeOf(Listed), 0);
  M := MakeMenu;
  try
    E := BuildPaletteEntries(M);
    AppendKeymapOnlyEntries(M, KeymapActionCaption, E);
    Missing := '';
    M.ListItems(
      procedure(ACategory: string; AItem: TSubmenuItem)
      begin
        if (AItem.Action <> tmaNone) and (IndexOfKey(E, ItemKeyOf(AItem)) < 0) then
          Missing := Missing + ' ' + ItemKeyOf(AItem);
        if not AItem.IsPluginItem then
          Listed[TopMenuKeymapAction(AItem.Action)] := True;
      end);
    Assert.AreEqual('', Missing, 'every menu command is listed');
    for A := Succ(Low(TKeymapAction)) to High(TKeymapAction) do
      if IndexOfKey(E, 'key:' + KeymapActionDisplayName(A)) >= 0 then
        Listed[A] := True;
    Missing := '';
    for A := Succ(Low(TKeymapAction)) to High(TKeymapAction) do
      if not Listed[A] and (A <> kaToggleFullscreen) and
         (KeymapActionContext(A) in [kcPanels, kcGlobal]) then
        Missing := Missing + ' ' + KeymapActionDisplayName(A);
    Assert.AreEqual('', Missing, 'every panel or global action is listed');
    Assert.IsTrue(IndexOfKey(E, 'key:' + KeymapActionDisplayName(kaPrevTab)) >= 0,
      'a global action no menu item runs is listed');
  finally
    M.Free;
  end;
end;

procedure TTestCommandPalette.TestPluginCommandWithoutMenuItemIsListedAndRuns;
var
  M: TTopMenuController;
  E: TArray<TPaletteEntry>;
  Items: TArray<TPluginMenuItemDesc>;
  Ran: Integer;
  I, Count: Integer;
begin
  Ran := 0;
  M := MakeMenu(cMenuJson);
  try
    CommandRegistry.RegisterCommand('t.pal', 't.pal.only', procedure begin Inc(Ran); end);
    CommandRegistry.RegisterCommandBinding('t.pal', 't.pal.only', 'Ctrl+Alt+F12');
    CommandRegistry.RegisterCommand('t.pal', 't.pal.other', procedure begin Inc(Ran, 10); end);
    CommandRegistry.RegisterCommand('t.pal', 't.pal.menu', procedure begin Inc(Ran, 100); end);
    SetLength(Items, 1);
    Items[0] := Default(TPluginMenuItemDesc);
    Items[0].PluginId := 't.pal';
    Items[0].ItemId := 't.pal.menu';
    Items[0].Caption := 'Palette menu command';
    Items[0].OnClick := procedure begin Inc(Ran, 100); end;
    M.SetPluginMenuItems(Items);

    E := BuildPaletteEntries(M);
    I := IndexOfKey(E, 'plugin:t.pal:t.pal.only');
    Assert.IsTrue(I >= 0, 'a command no menu item runs is listed');
    Assert.AreEqual('Ctrl+Alt+F12', E[I].Shortcut, 'its key is shown');
    Assert.IsTrue(Contains(RankedKeys(E, 'pal only'), 'plugin:t.pal:t.pal.only'), 'found by its id');
    Assert.IsTrue(M.RunItem(E[I].Item), 'the entry runs');
    Assert.AreEqual(1, Ran, 'it runs the registered handler');
    I := IndexOfKey(E, 'plugin:t.pal:t.pal.other');
    Assert.IsTrue(I >= 0);
    Assert.IsTrue(M.RunItem(E[I].Item));
    Assert.AreEqual(11, Ran, 'each entry runs its own handler');

    Count := 0;
    for I := 0 to High(E) do
      if E[I].Item.IsPluginItem and (E[I].Item.PluginItemId = 't.pal.menu') then
        Inc(Count);
    Assert.AreEqual(1, Count, 'a command with a menu item is listed once');
  finally
    CommandRegistry.UnregisterPlugin('t.pal');
    M.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestCommandPalette);

end.

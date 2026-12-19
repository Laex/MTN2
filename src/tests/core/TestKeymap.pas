unit TestKeymap;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestKeymap = class
  public
    [Test] procedure Run;
    [Test] procedure TestContexts;
    [Test] procedure PluginsMenuBindingSurvivesReload;
    [Test] procedure NoChordIsBoundTwiceInOneContext;
    [Test] procedure OverridesHoldOnlyWhatChanged;
    [Test] procedure ReservedChordsStayFree;
    [Test] procedure FarPresetFreesEscape;
    [Test] procedure McPresetMovesItsKeys;
    [Test] procedure TcPresetMovesItsKeys;
    [Test] procedure ReloadShortcutIsCtrlAltK;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.UITypes, System.IOUtils,
  uKeymap;

// The app's default profile is the KEYMAP_DEFAULT resource (src\keymap.json),
// not GetDefaultNDNProfile (only its fallback). An action bound in code but
// with no key at all in the resource does nothing in the running app --
// Alt+Enter (Properties) and Alt+F11 (FileHistory) were lost exactly that
// way. Individual extra chords may differ on purpose (code Alt+X = Quit is
// not in the resource: Alt+letter is panel quick search there).
procedure TestResourceMatchesCodeDefaults;
var
  Code, Res: TKeymapProfile;
  A: TKeymapAction;
  K: Word;
begin
  Code := GetDefaultNDNProfile;
  Res := LoadDefaultKeymapProfile;
  for A := Succ(Low(TKeymapAction)) to High(TKeymapAction) do
    if Length(Code.Bindings[A]) > 0 then
      Assert.IsTrue(Length(Res.Bindings[A]) > 0, 'resource keymap.json has no key for ' +
        KeymapActionDisplayName(A) + ' (code default: ' + BindingsToStr(Code.Bindings[A]) + ')');
  Assert.IsTrue(MatchAction(Res, vkReturn, [ssAlt]) = kaProperties, 'resource: Alt+Enter = Properties');
  Assert.IsTrue(MatchAction(Res, vkF10, [ssShift]) = kaShellContextMenu,
    'resource: Shift+F10 = ShellContextMenu');
  Assert.IsTrue(MatchAction(Res, vkApps, []) = kaShellContextMenu,
    'resource: Menu key = ShellContextMenu');
  Assert.IsTrue(MatchAction(Res, vkF10, []) = kaQuit, 'resource: plain F10 is still Quit');
  Assert.IsTrue(MatchAction(Res, vkNumpad5, [ssCtrl]) = kaEqualPanelWidths,
    'resource: Ctrl+Num5 = EqualPanelWidths');
  Assert.IsTrue(MatchAction(Code, vkNumpad5, [ssCtrl]) = kaEqualPanelWidths,
    'code: Ctrl+Num5 = EqualPanelWidths');
  Assert.IsTrue(MatchAction(Res, vkClear, [ssCtrl]) = kaEqualPanelWidths,
    'resource: Ctrl+Num5 with Num Lock off (Clear) = EqualPanelWidths');
  Assert.IsTrue(MatchAction(Res, vkLeft, [ssCtrl, ssAlt]) = kaSplitLeft, 'resource: Ctrl+Alt+Left = SplitLeft');
  Assert.IsTrue(MatchAction(Res, vkRight, [ssCtrl, ssAlt]) = kaSplitRight, 'resource: Ctrl+Alt+Right = SplitRight');
  Assert.IsTrue(StringToVK('Apps') = vkApps, 'key name Apps');
  Assert.IsTrue(StringToVK('menu') = vkApps, 'key name Menu, any case');
  Assert.IsTrue(VKToDisplayString(vkApps) = 'Menu', 'Menu key shown as Menu');
  Assert.IsTrue(StringToVK(VKToDisplayString(vkApps)) = vkApps, 'Menu key round-trips');
  Assert.IsTrue(StringToVK('/') = vkSlash, 'slash key name');
  Assert.IsTrue(StringToVK('Slash') = vkSlash, 'slash key word');
  for K in [vkSlash, vkComma, vkPeriod, vkSemicolon, vkQuote, vkEqual, vkMinus] do
    Assert.IsTrue(StringToVK(VKToDisplayString(K)) = K, 'punctuation key round-trips: ' + VKToDisplayString(K));
  Assert.IsTrue(StringToVK('-') = vkSubtract, 'bare minus stays the numpad key');
  Assert.IsTrue(MatchAction(Res, vkF11, [ssAlt]) = kaFileHistory, 'resource: Alt+F11 = FileHistory');
  Assert.IsTrue(MatchAction(Res, vkF3, [ssAlt]) = kaExternalView, 'resource: Alt+F3 = ExternalView');
  Assert.IsTrue(MatchAction(Res, vkF4, [ssAlt]) = kaExternalEdit, 'resource: Alt+F4 = ExternalEdit');
  Assert.IsTrue(MatchAction(Res, Ord('C'), [ssCtrl, ssShift]) = kaCompareFolders,
    'resource: Ctrl+Shift+C = CompareFolders');
  Assert.IsTrue(MatchAction(Res, Ord('C'), [ssCtrl]) <> kaCompareFolders,
    'resource: Ctrl+C stays copy');
  Writeln('Resource default keymap binds every action the code default binds');
end;

procedure RunTests;
var
  Profile: TKeymapProfile;
  Act: TKeymapAction;
  JsonText: string;
  LoadsBefore, LoadsAfter: Integer;
begin

  Profile := GetDefaultNDNProfile;
  Assert.IsTrue(Profile.Name = 'NDN', 'Default profile should be NDN');

  Act := MatchAction(Profile, vkF10, []);
  Assert.IsTrue(Act = kaQuit, 'F10 should match kaQuit');

  Act := MatchAction(Profile, Ord('X'), [ssAlt]);
  Assert.IsTrue(Act = kaAppQuit, 'Alt+X should match kaAppQuit (Global)');

  Act := MatchAction(Profile, Ord('D'), [ssCtrl]);
  Assert.IsTrue(Act = kaFolderHotlist, 'Ctrl+D should match kaFolderHotlist');
  Act := MatchAction(Profile, vkF11, [ssAlt]);
  Assert.IsTrue(Act = kaFileHistory, 'Alt+F11 should match kaFileHistory');
  Act := MatchAction(Profile, vkReturn, [ssAlt]);
  Assert.IsTrue(Act = kaProperties, 'Alt+Enter should match kaProperties');
  Act := MatchAction(Profile, vkReturn, [ssCtrl, ssAlt]);
  Assert.IsTrue(Act = kaRunInNewTab, 'Ctrl+Alt+Enter should match kaRunInNewTab');
  Act := MatchAction(Profile, vkReturn, [ssAlt, ssShift]);
  Assert.IsTrue(Act = kaRunInBackground, 'Alt+Shift+Enter should match kaRunInBackground');
  Assert.IsTrue(TryKeymapActionByName('Properties', Act) and (Act = kaProperties),
    'keymap.json name "Properties"');
  Assert.IsTrue(TryKeymapActionByName('FileHistory', Act) and (Act = kaFileHistory),
    'keymap.json name "FileHistory"');
  Assert.IsTrue(TryKeymapActionByName('CompareFolders', Act) and (Act = kaCompareFolders),
    'keymap.json name "CompareFolders"');
  Assert.IsTrue(TryKeymapActionByName('ExternalView', Act) and (Act = kaExternalView),
    'keymap.json name "ExternalView"');
  Assert.IsTrue(TryKeymapActionByName('ExternalEdit', Act) and (Act = kaExternalEdit),
    'keymap.json name "ExternalEdit"');
  Assert.IsTrue(TryKeymapActionByName('ApplyCommand', Act) and (Act = kaApplyCommand),
    'keymap.json name "ApplyCommand"');
  Assert.IsTrue(MatchAction(Profile, Ord('G'), [ssCtrl]) = kaApplyCommand,
    'Ctrl+G should match kaApplyCommand');
  Assert.IsTrue(MatchAction(LoadDefaultKeymapProfile, Ord('G'), [ssCtrl]) = kaApplyCommand,
    'resource: Ctrl+G = ApplyCommand');
  TestResourceMatchesCodeDefaults;
  Act := MatchAction(Profile, Ord('D'), [ssCtrl, ssShift]);
  Assert.IsTrue(Act = kaWorkspaceLibrary, 'Ctrl+Shift+D should match kaWorkspaceLibrary');
  Act := MatchAction(Profile, Ord('D'), [ssCtrl, ssAlt, ssShift]);
  Assert.IsTrue(Act = kaWorkspaceSave, 'Ctrl+Alt+Shift+D should match kaWorkspaceSave');
  Act := MatchAction(Profile, vkF7, [ssCtrl, ssAlt]);
  Assert.IsTrue(Act = kaFindToWorkspace, 'Ctrl+Alt+F7 should match kaFindToWorkspace');
  Act := MatchAction(Profile, Ord('T'), [ssCtrl, ssAlt]);
  Assert.IsTrue(Act = kaToggleTabLock, 'Ctrl+Alt+T should match kaToggleTabLock');
  Act := MatchAction(Profile, vkNext, [ssAlt]);
  Assert.IsTrue(Act = kaNextPanelTab, 'Alt+PgDn should match kaNextPanelTab');
  Act := MatchAction(Profile, vkPrior, [ssAlt]);
  Assert.IsTrue(Act = kaPrevPanelTab, 'Alt+PgUp should match kaPrevPanelTab');
  Act := MatchAction(Profile, Ord('T'), [ssCtrl]);
  Assert.IsTrue(Act = kaNewTab, 'Ctrl+T should match kaNewTab');
  Act := MatchAction(Profile, vkNext, [ssCtrl, ssAlt]);
  Assert.IsTrue(Act = kaNextTab, 'Ctrl+Alt+PgDn should match kaNextTab');
  Act := MatchAction(Profile, vkPrior, [ssCtrl, ssAlt]);
  Assert.IsTrue(Act = kaPrevTab, 'Ctrl+Alt+PgUp should match kaPrevTab');
  Act := MatchAction(Profile, Ord('W'), [ssCtrl]);
  Assert.IsTrue(Act = kaCloseTab, 'Ctrl+W should match kaCloseTab');
  Act := MatchAction(Profile, Ord('W'), [ssCtrl, ssShift]);
  Assert.IsTrue(Act = kaNewWorkspace, 'Ctrl+Shift+W should match kaNewWorkspace');
  Assert.IsTrue(TryKeymapActionByName('NewWorkspace', Act) and (Act = kaNewWorkspace),
    'keymap.json name "NewWorkspace"');

  Act := MatchAction(Profile, Ord('C'), [ssCtrl]);
  Assert.IsTrue(Act = kaEditCopy, 'Ctrl+C should match kaEditCopy');
  Act := MatchAction(Profile, vkInsert, [ssCtrl]);
  Assert.IsTrue(Act = kaEditCopy, 'Ctrl+Ins should match kaEditCopy');
  Act := MatchAction(Profile, Ord('X'), [ssCtrl]);
  Assert.IsTrue(Act = kaEditCut, 'Ctrl+X should match kaEditCut');
  Act := MatchAction(Profile, vkDelete, [ssCtrl]);
  Assert.IsTrue(Act = kaEditCut, 'Ctrl+Del should match kaEditCut');
  Act := MatchAction(Profile, Ord('V'), [ssCtrl]);
  Assert.IsTrue(Act = kaEditPaste, 'Ctrl+V should match kaEditPaste');
  Act := MatchAction(Profile, vkInsert, [ssShift]);
  Assert.IsTrue(Act = kaEditPaste, 'Shift+Ins should match kaEditPaste');

  // FAR: Alt+Shift+Ins copies the full paths, Ctrl+Shift+Ins the names.
  Act := MatchAction(Profile, vkInsert, [ssAlt, ssShift]);
  Assert.IsTrue(Act = kaCopyFullPath, 'Alt+Shift+Ins should match kaCopyFullPath');
  Act := MatchAction(Profile, vkInsert, [ssCtrl, ssShift]);
  Assert.IsTrue(Act = kaCopyItemName, 'Ctrl+Shift+Ins should match kaCopyItemName');
  Act := MatchAction(Profile, Ord('F'), [ssCtrl]);
  Assert.IsTrue(Act = kaInsertItemPath, 'Ctrl+F should match kaInsertItemPath');
  Act := MatchAction(Profile, vkReturn, [ssCtrl, ssShift]);
  Assert.IsTrue(Act = kaInsertItemPath, 'Ctrl+Shift+Enter still inserts the path');
  Act := MatchAction(Profile, Ord('M'), [ssCtrl]);
  Assert.IsTrue(Act = kaRestoreSelection, 'Ctrl+M should match kaRestoreSelection');
  Act := MatchAction(Profile, Ord('P'), [ssCtrl]);
  Assert.IsTrue(Act = kaTogglePassivePanel, 'Ctrl+P should match kaTogglePassivePanel');
  // FAR: Ctrl+A is the file attributes, Shift+Gray + selects all files,
  // Alt+F6 creates a link, Ctrl+I is the panel filter; Gray * inverts.
  Act := MatchAction(Profile, Ord('A'), [ssCtrl]);
  Assert.IsTrue(Act = kaSetAttributes, 'Ctrl+A should match kaSetAttributes');
  Act := MatchAction(Profile, vkAdd, [ssShift]);
  Assert.IsTrue(Act = kaSelectAll, 'Shift+Gray + should match kaSelectAll');
  Act := MatchAction(Profile, vkSubtract, [ssShift]);
  Assert.IsTrue(Act = kaUnselectAll, 'Shift+Gray - should match kaUnselectAll');
  Act := MatchAction(Profile, vkMultiply, []);
  Assert.IsTrue(Act = kaInvertSelection, 'Gray * should match kaInvertSelection');
  Act := MatchAction(Profile, vkAdd, []);
  Assert.IsTrue(Act = kaSelectByMask, 'Gray + still selects by mask');
  Act := MatchAction(Profile, vkF6, [ssAlt]);
  Assert.IsTrue(Act = kaCreateLink, 'Alt+F6 should match kaCreateLink');
  Act := MatchAction(Profile, Ord('I'), [ssCtrl]);
  Assert.IsTrue(Act = kaLiveFilter, 'Ctrl+I should match kaLiveFilter');

  Act := MatchAction(Profile, 221 {vkOemCloseBrackets}, [ssCtrl]);
  Assert.IsTrue(Act = kaEqualizeOtherPanel, 'Ctrl+] should match kaEqualizeOtherPanel');

  Act := MatchAction(Profile, 219 {vkOemOpenBrackets}, [ssCtrl]);
  Assert.IsTrue(Act = kaEqualizeActivePanel, 'Ctrl+[ should match kaEqualizeActivePanel');

  Act := MatchAction(Profile, Ord('M'), [ssCtrl, ssAlt]);
  Assert.IsTrue(Act = kaCursorToSameName, 'Ctrl+Alt+M should match kaCursorToSameName');

  Act := MatchAction(Profile, Ord('P'), [ssCtrl, ssAlt]);
  Assert.IsTrue(Act = kaPairedFolders, 'Ctrl+Alt+P should match kaPairedFolders');

  Act := MatchAction(Profile, Ord('N'), [ssCtrl, ssShift]);
  Assert.IsTrue(Act = kaNewTerminal, 'Ctrl+Shift+N should match kaNewTerminal');
  Act := MatchAction(Profile, Ord('O'), [ssCtrl, ssAlt]);
  Assert.IsTrue(Act = kaSelectConsoleProfile, 'Ctrl+Alt+O should match kaSelectConsoleProfile');
  Act := MatchAction(Profile, Ord('O'), [ssCtrl, ssShift]);
  Assert.IsTrue(Act = kaSyncConsoleDir, 'Ctrl+Shift+O should match kaSyncConsoleDir');
  Act := MatchAction(Profile, vkNext, [ssCtrl]);
  Assert.IsTrue(Act = kaFolderDown, 'Ctrl+PgDn should match kaFolderDown');
  Act := MatchAction(Profile, vkPrior, [ssCtrl]);
  Assert.IsTrue(Act = kaFolderUp, 'Ctrl+PgUp should match kaFolderUp');
  Act := MatchAction(Profile, vkNext, []);
  Assert.IsTrue(Act = kaNone, 'plain PgDn stays page down');
  Act := MatchAction(Profile, Ord('O'), [ssCtrl]);
  Assert.IsTrue(Act = kaAppConsoleToggle, 'Ctrl+O should match kaAppConsoleToggle (Global)');
  Act := MatchAction(Profile, vkEscape, []);
  Assert.IsTrue(Act = kaConsoleToggle, 'Esc on the panels should match kaConsoleToggle');

  JsonText :=
    '{"profile":"NDN","bindings":{' +
    '"EqualizeOtherPanel":{"key":"]","ctrl":true},' +
    '"EqualizeActivePanel":{"key":"[","ctrl":true}' +
    '}}';
  Assert.IsTrue(ParseKeymapJson(JsonText, Profile), 'Parse Equalize bindings from JSON');
  Act := MatchAction(Profile, 221, [ssCtrl]);
  Assert.IsTrue(Act = kaEqualizeOtherPanel, 'JSON Ctrl+] EqualizeOther');
  Act := MatchAction(Profile, 219, [ssCtrl]);
  Assert.IsTrue(Act = kaEqualizeActivePanel, 'JSON Ctrl+[ EqualizeActive');

  JsonText := '{"profile": "NDN", "bindings": {"Quit": [{"key": "F10"}, {"key": "X", "alt": true}]}}';
  Assert.IsTrue(ParseKeymapJson(JsonText, Profile), 'Parsing JSON array of hotkeys should succeed');

  Act := MatchAction(Profile, vkF10, []);
  Assert.IsTrue(Act = kaQuit, 'F10 from JSON array should match kaQuit');

  Act := MatchAction(Profile, Ord('X'), [ssAlt]);
  Assert.IsTrue(Act = kaQuit, 'Alt+X from JSON array should match kaQuit');

  // Cache: ActiveKeymap / MatchActiveAction must not re-read the file each time.
  ReloadKeymap('');
  LoadsBefore := KeymapFileLoadCount;
  Assert.IsTrue(MatchActiveAction(vkF5, []) = kaCopy, 'Cached F5 = Copy');
  Assert.IsTrue(MatchActiveAction(vkF10, []) = kaQuit, 'Cached F10 = Quit');
  LoadsAfter := KeymapFileLoadCount;
  Assert.IsTrue(LoadsAfter = LoadsBefore,
    Format('ActiveKeymap must not reload file (before=%d after=%d)',
      [LoadsBefore, LoadsAfter]));

  Writeln('TestKeymap passed successfully.');
end;

// One chord, different actions by context; a specific context wins over a
// general one along the chain; the panels never see document actions.
procedure TTestKeymap.TestContexts;
var
  P: TKeymapProfile;
  Act: TKeymapAction;
  K: Word;
  M: Integer;
  S: TShiftState;
begin
  P := GetDefaultNDNProfile;
  Assert.IsTrue(MatchActionIn(P, [kcPanels, kcGlobal], Ord('H'), [ssCtrl]) = kaToggleHidden,
    'Ctrl+H on panels: show hidden files');
  Assert.IsTrue(MatchActionIn(P, [kcViewer, kcDocument], Ord('H'), [ssCtrl]) = kaDocHex,
    'Ctrl+H in a document: hex');
  Assert.IsTrue(MatchActionIn(P, [kcViewer, kcDocument], vkF4, []) = kaDocHex, 'F4 in the viewer: hex');
  Assert.IsTrue(MatchActionIn(P, [kcMarkdown, kcViewer, kcDocument], vkF4, []) = kaMarkdownSource,
    'F4 over rendered Markdown: source (Markdown over Document)');
  Assert.IsTrue(MatchActionIn(P, [kcEditor, kcDocument], vkF7, [ssCtrl]) = kaEditorReplace,
    'Ctrl+F7 in the editor: replace (Editor over Document)');
  Assert.IsTrue(MatchActionIn(P, [kcViewer, kcDocument], vkF7, [ssCtrl]) = kaDocFind,
    'Ctrl+F7 in the viewer: find');
  Assert.IsTrue(MatchActionIn(P, [kcViewer, kcDocument], Ord('8'), [ssCtrl, ssShift]) = kaEditorToggleMarks);
  Assert.IsTrue(MatchActionIn(P, [kcEditor, kcDocument], Ord('8'), [ssCtrl, ssShift]) = kaEditorToggleMarks);
  Assert.IsTrue(MatchActionIn(P, [kcViewer, kcDocument], vkF2, []) = kaViewerWordWrap, 'F2 in the viewer: wrap');
  Assert.IsTrue(MatchActionIn(P, [kcEditor, kcDocument], vkF2, []) = kaEditorSave, 'F2 in the editor: save');
  Assert.IsTrue(MatchActionIn(P, [kcEditor, kcDocument], vkF10, []) = kaDocClose, 'F10 in a document: close');
  Assert.IsTrue(MatchAction(P, vkF10, []) = kaQuit, 'F10 on panels: quit');
  Assert.IsTrue(MatchActionIn(P, [kcEditor, kcDocument], Ord('Z'), [ssCtrl, ssShift]) = kaEditorRedo,
    'Ctrl+Shift+Z: redo');
  Assert.IsTrue(MatchActionIn(P, [kcEditor, kcDocument], Ord('A'), [ssCtrl, ssShift]) = kaNone,
    'modifiers match exactly');

  for K := 1 to 255 do
    for M := 0 to 7 do
    begin
      S := [];
      if M and 1 <> 0 then Include(S, ssShift);
      if M and 2 <> 0 then Include(S, ssCtrl);
      if M and 4 <> 0 then Include(S, ssAlt);
      Act := MatchAction(P, K, S);
      Assert.IsTrue(KeymapActionContext(Act) in [kcPanels, kcGlobal],
        Format('panels matched %s (key %d)', [KeymapActionDisplayName(Act), K]));
    end;

  Assert.IsTrue(MatchActionIn(P, [kcConsole, kcShell], Ord('C'), [ssCtrl, ssShift]) =
    kaShellCopyOrInterrupt, 'Ctrl+Shift+C in the console: copy');
  Assert.IsTrue(MatchActionIn(P, [kcTerminal, kcShell], vkF8, [ssAlt]) = kaShellHistory,
    'Alt+F8 in the terminal: its history');
  Assert.IsTrue(MatchActionIn(P, [kcConsole, kcShell], Ord('O'), [ssCtrl, ssShift]) =
    kaConsoleSyncDir, 'Ctrl+Shift+O in the console: panel follows it');
  Assert.IsTrue(MatchActionIn(P, [kcTerminal, kcShell], Ord('O'), [ssCtrl, ssShift]) = kaNone,
    'no console sync in the terminal');
  Assert.IsTrue(MatchGlobalActionIn(P, [kcTerminal, kcShell], 0, 'x', [ssAlt]) = kaAppQuit,
    'Alt+X from the terminal, typed character only');
  Assert.IsTrue(MatchGlobalActionIn(P, [kcConsole, kcShell], Ord('C'), #0, [ssCtrl]) = kaNone,
    'Ctrl+C is the console''s own');

  Assert.IsTrue(TryKeymapActionByName('DocHex', Act) and (Act = kaDocHex), 'names resolve');
end;

function ChordClashes(const Profile: TKeymapProfile): string;
var
  A, B: TKeymapAction;
  I, J: Integer;
  X, Y: TKeyBinding;
  Clash: string;
begin
  // Two actions on one chord in the same window context: the first one in
  // the action list would take the key and the other could never be pressed.
  // A Global action sits above every window context, so it counts against all.
  Clash := '';
  for A := Succ(Low(TKeymapAction)) to High(TKeymapAction) do
    for B := Succ(A) to High(TKeymapAction) do
      if (KeymapActionContext(A) = KeymapActionContext(B)) or
         (KeymapActionContext(A) = kcGlobal) or (KeymapActionContext(B) = kcGlobal) then
        for I := 0 to High(Profile.Bindings[A]) do
          for J := 0 to High(Profile.Bindings[B]) do
          begin
            X := Profile.Bindings[A][I];
            Y := Profile.Bindings[B][J];
            if SameKeyBinding(X, Y) and
               ((KeymapActionContext(A) = KeymapActionContext(B)) or
                (KeymapActionContext(A) = kcGlobal) or (KeymapActionContext(B) = kcGlobal)) then
              Clash := Clash + KeymapActionDisplayName(A) + ' / ' +
                KeymapActionDisplayName(B) + ' on ' + KeyBindingToStr(X) + '; ';
          end;
  Result := Clash;
end;

procedure TestNoChordIsBoundTwiceInOneContext;
begin
  Assert.AreEqual('', ChordClashes(LoadDefaultKeymapProfile), 'default keys bound twice');
end;

function LoadPreset(const AName: string): TKeymapProfile;
var
  Path: string;
begin
  Path := TPath.Combine(ExtractFilePath(ParamStr(0)), '../../../docs/keymap-presets/' + AName);
  Assert.IsTrue(TFile.Exists(Path), 'preset file exists: ' + AName);
  Result := LoadDefaultKeymapProfile;
  Assert.IsTrue(MergeKeymapJson(TFile.ReadAllText(Path, TEncoding.UTF8), Result),
    'preset parses: ' + AName);
end;

procedure TestFarPresetFreesEscape;
var
  Def, Far: TKeymapProfile;
begin
  Def := LoadDefaultKeymapProfile;
  Far := LoadPreset('keymap.far.json');
  Assert.IsTrue(MatchActionIn(Def, [kcPanels, kcGlobal], vkEscape, []) = kaConsoleToggle,
    'built-in: Esc opens the console');
  Assert.IsTrue(MatchActionIn(Far, [kcPanels, kcGlobal], vkEscape, []) = kaClearCmdLine,
    'Far preset: Esc clears the command line');
  Assert.IsTrue(MatchActionIn(Def, [kcPanels, kcGlobal], vkEscape, []) <> kaClearCmdLine,
    'built-in: Esc does not clear the command line');
  Assert.IsTrue(MatchAction(Far, Ord('O'), [ssCtrl]) = kaAppConsoleToggle, 'Far preset: Ctrl+O still opens it');
  Assert.IsTrue(MatchAction(Far, vkF5, []) = kaCopy, 'Far preset: the rest is the built-in keymap');
  Assert.AreEqual('', ChordClashes(Far), 'Far preset binds no chord twice');
end;

procedure TestMcPresetMovesItsKeys;
var
  Mc: TKeymapProfile;
begin
  Mc := LoadPreset('keymap.mc.json');
  Assert.IsTrue(MatchActionIn(Mc, [kcPanels, kcGlobal], vkPeriod, [ssAlt]) = kaToggleHidden,
    'MC preset: Alt+. toggles hidden files');
  Assert.IsTrue(MatchActionIn(Mc, [kcPanels, kcGlobal], Ord('H'), [ssCtrl]) = kaToggleHidden,
    'MC preset: Ctrl+H still does');
  Assert.IsTrue(MatchActionIn(Mc, [kcPanels, kcGlobal], vkBackSlash, [ssCtrl]) = kaFolderHotlist,
    'MC preset: Ctrl+\ is the hotlist');
  Assert.IsTrue(MatchActionIn(Mc, [kcPanels, kcGlobal], vkReturn, [ssAlt]) = kaInsertItemName,
    'MC preset: Alt+Enter inserts the name');
  Assert.IsTrue(MatchActionIn(Mc, [kcPanels, kcGlobal], Ord('A'), [ssAlt]) = kaInsertPanelPath,
    'MC preset: Alt+A inserts the active panel folder');
  Assert.IsTrue(MatchActionIn(Mc, [kcPanels, kcGlobal], Ord('A'), [ssAlt, ssShift]) = kaInsertOtherPanelPath,
    'MC preset: Alt+Shift+A inserts the other panel folder');
  Assert.IsTrue(MatchActionIn(Mc, [kcPanels, kcGlobal], Ord('P'), [ssCtrl, ssShift]) = kaProperties,
    'MC preset: Properties moved');
  Assert.IsTrue(Length(Mc.Bindings[kaDriveRoot]) = 0, 'MC preset: drive root gave up Ctrl+\');
  Assert.AreEqual('', ChordClashes(Mc), 'MC preset binds no chord twice');
end;

procedure TestTcPresetMovesItsKeys;
var
  Tc: TKeymapProfile;
begin
  Tc := LoadPreset('keymap.tc.json');
  Assert.IsTrue(MatchActionIn(Tc, [kcPanels, kcGlobal], vkF5, [ssAlt]) = kaPack,
    'TC preset: Alt+F5 packs');
  Assert.IsTrue(MatchActionIn(Tc, [kcPanels, kcGlobal], vkF9, [ssAlt]) = kaUnpack,
    'TC preset: Alt+F9 unpacks');
  Assert.IsTrue(MatchActionIn(Tc, [kcPanels, kcGlobal], Ord('A'), [ssCtrl]) = kaSelectAll,
    'TC preset: Ctrl+A selects all');
  Assert.IsTrue(MatchActionIn(Tc, [kcPanels, kcGlobal], Ord('P'), [ssCtrl]) = kaInsertPanelPath,
    'TC preset: Ctrl+P inserts the folder path');
  Assert.IsTrue(MatchActionIn(Tc, [kcPanels, kcGlobal], vkTab, [ssCtrl]) = kaNextTab,
    'TC preset: Ctrl+Tab is the next tab');
  Assert.IsTrue(MatchActionIn(Tc, [kcPanels, kcGlobal], vkF5, []) = kaCopy,
    'TC preset: the rest is the built-in keymap');
  Assert.AreEqual('', ChordClashes(Tc), 'TC preset binds no chord twice');
end;

procedure TestOverridesHoldOnlyWhatChanged;
var
  Profile, Merged: TKeymapProfile;
  Json: string;
begin
  Profile := LoadDefaultKeymapProfile;
  Assert.AreEqual('{"bindings":{}}', KeymapOverridesToJson(Profile),
    'the built-in keymap has nothing to override');

  // One action moved, one left without a key.
  Profile.Bindings[kaMkDir] := [KeyBinding(vkF9, False, True, False)];
  SetLength(Profile.Bindings[kaWipe], 0);
  Json := KeymapOverridesToJson(Profile);
  Assert.IsTrue(Pos('"MkDir"', Json) > 0, 'the moved action is listed');
  Assert.IsTrue(Pos('"Wipe"', Json) > 0, 'the unbound action is listed, with an empty list');
  Assert.IsTrue(Pos('"Copy"', Json) = 0, 'an action left as it was is not');

  // Read back on top of the built-in keymap it gives the same keys.
  Merged := LoadDefaultKeymapProfile;
  Assert.IsTrue(MergeKeymapJson(Json, Merged), 'the overrides parse');
  Assert.IsTrue(MatchAction(Merged, vkF9, [ssAlt]) = kaMkDir, 'the moved key is in force');
  Assert.IsTrue(MatchAction(Merged, vkF5, []) = kaCopy, 'the rest is the built-in keymap');
end;

procedure TestReservedChordsStayFree;
var
  Profile: TKeymapProfile;
begin
  // Kept for what is planned: archive commands, network
  // (UNC) paths and macro recording. No panel or global action takes them.
  Profile := LoadDefaultKeymapProfile;
  Assert.IsTrue(MatchActionIn(Profile, [kcPanels, kcGlobal], vkF3, [ssShift]) = kaNone,
    'Shift+F3 is reserved');
  Assert.IsTrue(MatchActionIn(Profile, [kcPanels, kcGlobal], vkInsert, [ssCtrl, ssAlt]) = kaNone,
    'Ctrl+Alt+Ins is reserved');
  Assert.IsTrue(MatchActionIn(Profile, [kcPanels, kcGlobal], 190 {vkOemPeriod}, [ssCtrl]) = kaNone,
    'Ctrl+. is reserved');
end;

procedure TTestKeymap.PluginsMenuBindingSurvivesReload;
var
  Profile, Loaded: TKeymapProfile;
  Overrides: string;
begin
  Profile := LoadDefaultKeymapProfile;
  Assert.AreEqual<Integer>(0, Length(Profile.Bindings[kaPluginsMenu]));
  AddBinding(Profile, kaPluginsMenu, KeyBinding(vkF6, True, True, True));
  Overrides := KeymapOverridesToJson(Profile);
  Assert.IsTrue(Overrides.Contains('"PluginsMenu"'));
  Loaded := LoadDefaultKeymapProfile;
  Assert.IsTrue(MergeKeymapJson(Overrides, Loaded));
  Assert.IsTrue(MatchActionIn(Loaded, [kcGlobal], vkF6, [ssShift, ssCtrl, ssAlt]) = kaPluginsMenu);
  Assert.IsTrue(MatchActionIn(Loaded, [kcGlobal], vkF11, []) = kaToggleFullscreen);
end;

{ TTestKeymap }

procedure TTestKeymap.OverridesHoldOnlyWhatChanged;
begin
  TestOverridesHoldOnlyWhatChanged;
end;

procedure TTestKeymap.FarPresetFreesEscape;
begin
  TestFarPresetFreesEscape;
end;

procedure TTestKeymap.McPresetMovesItsKeys;
begin
  TestMcPresetMovesItsKeys;
end;

procedure TTestKeymap.TcPresetMovesItsKeys;
begin
  TestTcPresetMovesItsKeys;
end;

procedure TTestKeymap.ReservedChordsStayFree;
begin
  TestReservedChordsStayFree;
end;

procedure TTestKeymap.NoChordIsBoundTwiceInOneContext;
begin
  TestNoChordIsBoundTwiceInOneContext;
end;

procedure TTestKeymap.ReloadShortcutIsCtrlAltK;
var
  P: TKeymapProfile;
begin
  P := GetDefaultNDNProfile;
  Assert.IsTrue(IsReloadKeymapShortcut(P, Ord('K'), #0, [ssCtrl, ssAlt]),
    'Ctrl+Alt+K reloads the keymap');
  Assert.IsFalse(IsReloadKeymapShortcut(P, Ord('K'), #0, [ssCtrl]),
    'Ctrl+K does not reload the keymap');
  Assert.IsTrue(IsReloadKeymapShortcut(P, 0, 'k', [ssCtrl, ssAlt]),
    'a typed k with no key code still reloads the keymap');
end;

procedure TTestKeymap.Run;
begin
  RunTests;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestKeymap);

end.

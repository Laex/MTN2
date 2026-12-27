unit TestDisplaySettings;

{ Clamp/index helpers, monospace fallback, session round-trip,
  GShowPanelIcons / PanelIconReserve. Also covers the Language field/picker
  (uStrings.pas) added on top -- needs the shipped resource\ru pack, which the
  test runner points uStrings at (uDisplaySettings.DisplayLanguageItems reads
  it through uStrings.AvailableLocales). }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDisplaySettings = class
  public
    [Test] procedure TestClampAndIndex;
    [Test] procedure TestFontEnum;
    [Test] procedure TestSessionRoundTrip;
    [Test] procedure TestSessionMissingKeys;
    [Test] procedure BriefWidthModePreservesConfiguredMinimum;
    [Test] procedure PanelSplitIsSavedWithTheWorkspace;
    [Test] procedure TestLanguagePicker;
    [Test] procedure TestPanelIconFlag;
    [Test] procedure TestPassiveCursorSwitch;
    [Test] procedure TestShadowStyle;
    [Test] procedure TestDialogShowsMarkedFiles;
    [Test] procedure TestFontQualitySettings;
    [Test] procedure TestInterfaceDialogDrawn;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, System.JSON, System.Math,
  uVfsTypes, uScreenSaver, uDialogTabs,
  uDualPanelTypes,
  uPanelColumns,
  uConfigLocation,
  uDisplaySettings,
  uSession,
  System.UITypes, uTerminalTypes, uThemeTypes, uThemeDrawing,
  uStrings, uDialogTypes, uDialogBuilders, uDialogResources, uDialogHost, uThemeRegistry;

procedure TestClampAndIndex;
begin
  Assert.IsTrue(SameValue(ClampDisplayFontSize(4), cDisplayMinFontSize), 'font size min');
  Assert.IsTrue(SameValue(ClampDisplayFontSize(99), cDisplayMaxFontSize), 'font size max');
  Assert.IsTrue(SameValue(ClampDisplayFontSize(14), 14), 'font size 14');
  Assert.IsTrue(SameValue(ClampDisplayZoom(0.1), cDisplayMinZoom), 'zoom min');
  Assert.IsTrue(SameValue(ClampDisplayZoom(9), cDisplayMaxZoom), 'zoom max');
  Assert.IsTrue(SameValue(ClampDisplayZoom(1), 1.0), 'zoom 100%');
  Assert.IsTrue(ClampDisplayBlinkMs(530) = cDisplayDefaultBlinkMs, 'blink 530');
  Assert.IsTrue(ClampDisplayBlinkMs(400) = 300, 'blink 400 -> 300');
  Assert.IsTrue(ClampDisplayBlinkMs(800) = 1000, 'blink 800 -> 1000');
  // The list is in points; sizes are pixels (1 pt = 4/3 px).
  Assert.IsTrue(IndexOfDisplayFontSize(14) = 9, '14 px = 10.5 pt, index 9');
  Assert.IsTrue(SameValue(DisplayFontSizeAt(9), 14, 0.001), 'index 9 = 10.5 pt = 14 px');
  Assert.IsTrue(SameValue(DisplayFontSizeAt(10), 11 * 96 / 72, 0.001), 'index 10 = 11 pt = 14.67 px');
  Assert.IsTrue(IndexOfDisplayFontSize(11 * 96 / 72) = 10, '14.67 px back to 11 pt');
  Assert.IsTrue(IndexOfDisplayFontSize(16) = 12, '16 px = 12 pt');
  Assert.IsTrue(SameValue(DisplayFontSizeAt(0), cDisplayMinFontSize, 0.001), 'first item = min size');
  Assert.IsTrue(SameValue(DisplayFontSizeAt(High(DisplayFontSizeItems)), cDisplayMaxFontSize, 0.001),
    'last item = max size');
  Assert.IsTrue(DisplayFontSizeItems[9].StartsWith('10') and DisplayFontSizeItems[9].Contains('5'),
    'half points shown: ' + DisplayFontSizeItems[9]);
  Assert.IsTrue(IndexOfDisplayZoom(1.0) = 2, '100% zoom index');
  Assert.IsTrue(SameValue(DisplayZoomAt(2), 1.0), 'index 2 is 100%');
  Assert.IsTrue(IndexOfDisplayBlinkMs(530) = 1, '530 ms index');
  Assert.IsTrue(DisplayBlinkMsAt(1) = 530, 'index 1 is 530 ms');
end;

procedure TestFontEnum;
var
  Names: TArray<string>;
  Fallback: string;
begin
  Names := EnumerateMonospaceFontFamilies;
  Assert.IsTrue(Length(Names) >= 1, 'at least one monospace family');
  Fallback := PreferMonoFontFamily;
  Assert.IsTrue(Fallback <> '', 'prefer-mono is non-empty');
  Assert.IsTrue(ResolveMonospaceFontFamily('') = Fallback, 'blank name -> prefer-mono');
  Assert.IsTrue(ResolveMonospaceFontFamily('NoSuchFont_MTN2_Stage55') = Fallback,
    'unknown name -> prefer-mono');
  Assert.IsTrue(ResolveMonospaceFontFamily(Fallback) = Fallback, 'prefer-mono resolves to itself');
end;

function MakeUsableSession: TMtnSession;
var
  Tab: TTab;
begin
  Result := Default(TMtnSession);
  Result.Version := cSessionVersion;
  Result.Zoom := 1.25;
  Result.ConsoleRestartOnExit := True;
  Result.TerminalCloseOnExit := True;
  Result.ProgramsInTerminal := True;
  Result.RestoreWorkspaceOnStart := True;
  Result.FontName := 'Consolas';
  Result.FallbackFont := 'SimSun';
  Result.FontSize := 16;
  Result.CursorBlink := False;
  Result.CursorBlinkMs := 300;
  Result.ShowPanelIcons := False;
  Result.ShowNotifications := False;
  Result.ShowKeyHints := False;
  Result.KeyHintsSeen := 5;
  Result.ShowTitleBar := False;
  Result.ShowMenuBar := False;
  Result.ShowKeyBar := False;
  Result.ShowStatusLine := True;
  Result.ShadowStyle := 'soft';
  Result.CreateNameMode := cnCursor;
  Result.LineSpacing := True;
  Result.MarkedRows := 'band';
  Result.EmptyClickToLast := False;
  Result.WheelScrollsList := True;
  Result.DescriptionFiles := 'notes.lst, files.bbs';
  Result.FolderMasks := 'info.*, read.me';
  Result.PassiveCursor := False;
  Result.BriefWidthMode := bwmAuto;
  Result.BriefColumnWidth := 37;
  Result.ColumnSeparators := True;
  Result.AltOpensMenu := False;
  Result.MenuHighlight := mhNever;
  Result.ConfirmExit := True;
  Result.CtrlEnterKeepFocus := True;
  Result.ShellOpenRegistered := True;
  Result.EditorAutoIndent := False;
  Result.EditorAutoWrap := True;
  Result.EditorReflowWidth := 66;
  Result.EditorTabWidth := 4;
  Result.EditorTabSpaces := True;
  Result.ExactSelectionSize := True;
  Result.ToastMs := 6000;
  Result.HintsOnFocus := False;
  Result.HintsOnHover := False;
  Result.DirSlash := False;
  Result.MarkLinks := False;
  Result.NdnFooter := False;
  Result.SaverMinutes := 15;
  Result.SelectFolders := True;
  Result.Language := 'ru';
  Tab := MakeTab(1, 'C:', 'file:///C:/');
  SetLength(Result.Panels.WorkspaceTabs, 1);
  Result.Panels.WorkspaceTabs[0].Id := 1;
  Result.Panels.WorkspaceTabs[0].Title := 'Workspace';
  Result.Panels.WorkspaceTabs[0].Kind := wkPanels;
  Result.Panels.WorkspaceTabs[0].State.LeftVisible := True;
  Result.Panels.WorkspaceTabs[0].State.RightVisible := True;
  SetLength(Result.Panels.WorkspaceTabs[0].State.LeftPanel.Tabs, 1);
  Result.Panels.WorkspaceTabs[0].State.LeftPanel.Tabs[0] := Tab;
  SetLength(Result.Panels.WorkspaceTabs[0].State.RightPanel.Tabs, 1);
  Result.Panels.WorkspaceTabs[0].State.RightPanel.Tabs[0] := Tab;
end;

procedure TestSessionRoundTrip;
var
  Path: string;
  Saved, Loaded: TMtnSession;
begin
  Path := TPath.Combine(TPath.GetTempPath, 'mtn2-display-session-test.json');
  Saved := MakeUsableSession;
  Assert.IsTrue(SaveSession(Path, Saved), 'save session');
  try
    Assert.IsTrue(TryLoadSession(Path, Loaded), 'load session');
    Assert.IsTrue(Loaded.FontName = 'Consolas', 'fontName saved');
    Assert.AreEqual('SimSun', Loaded.FallbackFont, 'fontFallback saved');
    Assert.IsTrue(SameValue(Loaded.FontSize, 16), 'fontSize saved');
    Assert.IsTrue(not Loaded.CursorBlink, 'cursorBlink saved');
    Assert.IsTrue(Loaded.CursorBlinkMs = 300, 'cursorBlinkMs saved');
    Assert.IsTrue(not Loaded.ShowPanelIcons, 'showPanelIcons saved');
    Assert.IsTrue(not Loaded.ShowNotifications, 'showNotifications saved');
    Assert.IsTrue(not Loaded.ShowKeyHints, 'showKeyHints saved');
    Assert.AreEqual<Integer>(5, Loaded.KeyHintsSeen, 'keyHintsSeen saved');
    Assert.IsTrue(not Loaded.ShowTitleBar, 'showTitleBar saved');
    Assert.IsTrue(not Loaded.ShowMenuBar, 'showMenuBar saved');
    Assert.IsTrue(not Loaded.ShowKeyBar, 'showKeyBar saved');
    Assert.IsTrue(Loaded.ShowStatusLine, 'showStatusLine saved');
    Assert.IsTrue(SameValue(Loaded.Zoom, 1.25), 'zoom still saved');
    Assert.IsTrue(Loaded.Language = 'ru', 'language saved');
    Assert.IsTrue(Loaded.ShadowStyle = 'soft', 'shadowStyle saved');
    Assert.IsTrue(Loaded.CreateNameMode = cnCursor, 'create name mode saved');
    Assert.IsTrue(Loaded.LineSpacing, 'lineSpacing saved');
    Assert.IsTrue(Loaded.MarkedRows = 'band', 'markedRows saved');
    Assert.AreEqual('notes.lst, files.bbs', Loaded.DescriptionFiles);
    Assert.AreEqual('info.*, read.me', Loaded.FolderMasks);
    Assert.IsFalse(Loaded.EmptyClickToLast, 'emptyClickToLast saved');
    Assert.IsTrue(Loaded.WheelScrollsList, 'wheelScrollsList saved');
    Assert.IsTrue(not Loaded.PassiveCursor, 'passiveCursor saved');
    Assert.IsTrue(Loaded.BriefWidthMode = bwmAuto);
    Assert.AreEqual(37, Loaded.BriefColumnWidth, 'manual width survives automatic mode');
    Assert.IsTrue(Loaded.ColumnSeparators, 'columnSeparators saved');
    Assert.IsTrue(Loaded.MenuHighlight = mhNever, 'menu highlight mode saved');
    Assert.IsTrue(not Loaded.AltOpensMenu, 'altOpensMenu saved');
    Assert.IsTrue(Loaded.ConfirmExit, 'confirmExit saved');
    Assert.IsTrue(Loaded.CtrlEnterKeepFocus, 'ctrlEnterKeepFocus saved');
    Assert.IsTrue(Loaded.ShellOpenRegistered, 'shellOpenRegistered saved');
    Assert.IsTrue(not Loaded.EditorAutoIndent, 'editorAutoIndent saved');
    Assert.IsTrue(Loaded.EditorAutoWrap, 'editorAutoWrap saved');
    Assert.AreEqual(4, Loaded.EditorTabWidth);
    Assert.IsTrue(Loaded.EditorTabSpaces);
    Assert.AreEqual(66, Loaded.EditorReflowWidth, 'editorReflowWidth saved');
    Assert.IsTrue(Loaded.ExactSelectionSize, 'exactSelectionSize saved');
    Assert.AreEqual(6000, Loaded.ToastMs, 'toastMs saved');
    Assert.IsFalse(Loaded.HintsOnFocus, 'hintsOnFocus saved');
    Assert.IsFalse(Loaded.HintsOnHover, 'hintsOnHover saved');
    Assert.IsTrue(not Loaded.DirSlash, 'dirSlash saved');
    Assert.IsTrue(not Loaded.MarkLinks, 'markLinks saved');
    Assert.IsTrue(not Loaded.NdnFooter, 'ndnFooter saved');
    Assert.AreEqual(15, Loaded.SaverMinutes, 'saverMinutes saved');
    Assert.IsTrue(Loaded.SelectFolders, 'selectFolders saved');
    Assert.IsTrue(Loaded.ProgramsInTerminal, 'programsInTerminal saved');
  finally
    if TFile.Exists(Path) then
      TFile.Delete(Path);
  end;
end;

procedure TestSessionMissingKeys;
var
  Path: string;
  Root: TJSONObject;
  Pair: TJSONPair;
  Sess: TMtnSession;
begin
  Path := TPath.Combine(TPath.GetTempPath, 'mtn2-display-session-missing.json');
  Sess := MakeUsableSession;
  Assert.IsTrue(SaveSession(Path, Sess), 'save before stripping keys');
  Root := TJSONObject.ParseJSONValue(TFile.ReadAllText(Path, TEncoding.UTF8)) as TJSONObject;
  try
    Pair := Root.RemovePair('fontName');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('fontSize');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('cursorBlink');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('cursorBlinkMs');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('showPanelIcons');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('showNotifications');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('language');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('showTitleBar');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('showMenuBar');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('showKeyBar');
    if Assigned(Pair) then
      Pair.Free;
    Root.RemovePair('createNameMode').Free;
    Pair := Root.RemovePair('shadowStyle');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('lineSpacing');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('markedRows');
    if Assigned(Pair) then
      Pair.Free;
    Root.RemovePair('emptyClickToLast').Free;
    Root.RemovePair('wheelScrollsList').Free;
    Root.RemovePair('descriptionFiles').Free;
    Root.RemovePair('folderMasks').Free;
    Pair := Root.RemovePair('passiveCursor');
    if Assigned(Pair) then
      Pair.Free;
    Root.RemovePair('briefWidthMode').Free;
    Pair := Root.RemovePair('columnSeparators');
    if Assigned(Pair) then
      Pair.Free;
    Root.RemovePair('menuHighlight').Free;
    Pair := Root.RemovePair('altOpensMenu');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('editorAutoIndent');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('editorAutoWrap');
    if Assigned(Pair) then
      Pair.Free;
    Root.RemovePair('editorTabWidth').Free;
    Root.RemovePair('editorTabSpaces').Free;
    Pair := Root.RemovePair('editorReflowWidth');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('ndnFooter');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('dirSlash');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('markLinks');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('exactSelectionSize');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('saverMinutes');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('programsInTerminal');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('showKeyHints');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('keyHintsSeen');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('selectFolders');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('toastMs');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('hintsOnFocus');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('hintsOnHover');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('ctrlEnterKeepFocus');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('shellOpenRegistered');
    if Assigned(Pair) then
      Pair.Free;
    Pair := Root.RemovePair('confirmExit');
    if Assigned(Pair) then
      Pair.Free;
    TFile.WriteAllText(Path, Root.ToJSON, TEncoding.UTF8);
  finally
    Root.Free;
  end;
  try
    Assert.IsTrue(TryLoadSession(Path, Sess), 'load old session.json');
    Assert.IsTrue(Sess.FontName = '', 'missing fontName defaults empty');
    Assert.IsTrue(SameValue(Sess.FontSize, cDisplayDefaultFontSize), 'missing fontSize -> 14');
    Assert.IsTrue(Sess.CursorBlink, 'missing cursorBlink -> on');
    Assert.IsTrue(Sess.CursorBlinkMs = cDisplayDefaultBlinkMs, 'missing blink ms -> 530');
    Assert.IsTrue(Sess.ShowPanelIcons, 'missing showPanelIcons -> on');
    Assert.IsTrue(Sess.ShowNotifications, 'missing showNotifications -> on');
    Assert.IsTrue(Sess.ShowKeyHints, 'missing showKeyHints -> on');
    Assert.AreEqual<Integer>(0, Sess.KeyHintsSeen, 'missing keyHintsSeen -> none seen');
    Assert.IsTrue(Sess.ShowTitleBar, 'missing showTitleBar -> shown');
    Assert.IsTrue(Sess.ShowMenuBar, 'missing showMenuBar -> shown');
    Assert.IsTrue(Sess.ShowKeyBar, 'missing showKeyBar -> shown');
    Assert.IsTrue(Sess.Language = '', 'missing language -> empty (English)');
    Assert.IsTrue(Sess.ShadowStyle = 'classic', 'missing shadowStyle -> classic');
    Assert.IsTrue(Sess.CreateNameMode = cnHistory, 'missing createNameMode uses history');
    Assert.IsTrue(not Sess.LineSpacing, 'missing lineSpacing -> off');
    Assert.IsTrue(Sess.MarkedRows = 'text', 'missing markedRows -> text');
    Assert.AreEqual(DefaultDisplaySettings.DescriptionFiles, Sess.DescriptionFiles);
    Assert.AreEqual(DefaultDisplaySettings.FolderMasks, Sess.FolderMasks);
    Assert.IsTrue(DefaultDisplaySettings.EmptyClickToLast, 'empty click default');
    Assert.IsFalse(DefaultDisplaySettings.WheelScrollsList, 'wheel default');
    Assert.IsTrue(Sess.EmptyClickToLast, 'missing emptyClickToLast defaults to enabled');
    Assert.IsFalse(Sess.WheelScrollsList, 'missing wheelScrollsList defaults to disabled');
    Assert.IsTrue(Sess.PassiveCursor, 'missing passiveCursor -> shown');
    Assert.IsTrue(Sess.BriefWidthMode = bwmManual, 'missing mode keeps manual width');
    Assert.IsTrue(not Sess.ColumnSeparators, 'missing columnSeparators -> no rules');
    Assert.IsTrue(DefaultDisplaySettings.MenuHighlight = mhActive);
    Assert.IsTrue(Sess.MenuHighlight = mhActive, 'missing mode highlights the active menu');
    Assert.IsTrue(Sess.AltOpensMenu, 'missing altOpensMenu -> a bare Alt opens the menu');
    Assert.IsFalse(Sess.ConfirmExit, 'missing confirmExit -> exit without a question');
    Assert.IsFalse(Sess.CtrlEnterKeepFocus,
      'missing ctrlEnterKeepFocus -> Ctrl+Enter focuses the command line');
    Assert.IsFalse(Sess.ShellOpenRegistered,
      'missing shellOpenRegistered -> built-in view and edit');
    Assert.IsTrue(Sess.EditorAutoIndent, 'missing editorAutoIndent -> auto-indent on');
    Assert.IsFalse(Sess.EditorAutoWrap, 'missing editorAutoWrap -> no auto-wrap');
    Assert.AreEqual(8, Sess.EditorTabWidth);
    Assert.IsFalse(Sess.EditorTabSpaces);
    Assert.AreEqual(72, Sess.EditorReflowWidth, 'missing editorReflowWidth -> 72');
    Assert.IsTrue(not Sess.ExactSelectionSize, 'missing exactSelectionSize -> short sizes');
    Assert.AreEqual(2500, Sess.ToastMs, 'missing toastMs -> 2.5 s');
    Assert.IsTrue(Sess.HintsOnFocus and Sess.HintsOnHover, 'missing hint switches -> both on');
    Assert.IsTrue(Sess.DirSlash, 'missing dirSlash -> slash shown');
    Assert.IsTrue(Sess.MarkLinks, 'missing markLinks -> links marked');
    Assert.IsTrue(Sess.NdnFooter, 'missing ndnFooter -> NDN footer');
    Assert.AreEqual(5, Sess.SaverMinutes, 'missing saverMinutes -> 5 minutes');
    Assert.IsTrue(not Sess.SelectFolders, 'missing selectFolders -> files only');
    Assert.IsTrue(not Sess.ProgramsInTerminal, 'missing programsInTerminal -> console');
  finally
    if TFile.Exists(Path) then
      TFile.Delete(Path);
  end;
end;

procedure TestShadowStyle;
const
  cBg = TAlphaColor($FF0000AA);
var
  Grid: TTerminalGrid;
  Box: TRectI;
  Saved: TShadowStyle;

  // Background of the cell right of the box after DrawDialogShadow.
  function ShadowBg(AStyle: TShadowStyle): TAlphaColor;
  begin
    ClearTerminalGrid(Grid, TAlphaColorRec.White, cBg, ' ');
    GShadowStyle := AStyle;
    DrawDialogShadow(Grid, Box);
    Result := Grid[3][Box.Right + 1].BgColor;
  end;

  function Luma(C: TAlphaColor): Integer;
  begin
    Result := TAlphaColorRec(C).R + TAlphaColorRec(C).G + TAlphaColorRec(C).B;
  end;

begin
  Assert.IsTrue(ShadowStyleFromId('soft') = ssSoft, 'id soft');
  Assert.IsTrue(ShadowStyleFromId('NONE') = ssNone, 'ids ignore case');
  Assert.IsTrue(ShadowStyleFromId('bogus') = ssClassic, 'unknown id -> classic');
  Assert.IsTrue(ShadowStyleFromId(ShadowStyleId(ssSoft)) = ssSoft, 'id round-trip');
  Assert.IsTrue(Length(DisplayShadowItems) = Ord(High(TShadowStyle)) + 1, 'one item per style');
  Assert.IsTrue(MarkedRowStyleFromId('BAND') = mrsBand, 'marked id band, any case');
  Assert.IsTrue(MarkedRowStyleFromId('') = mrsText, 'missing marked id -> text');
  Assert.IsTrue(MarkedRowStyleFromId(MarkedRowStyleId(mrsBand)) = mrsBand, 'marked id round-trip');
  Assert.IsTrue(Length(DisplayMarkedRowItems) = Ord(High(TMarkedRowStyle)) + 1,
    'one marked-files item per style');

  AllocTerminalGrid(Grid, 20, 10);
  Box := TRectI.Make(2, 2, 10, 6);
  Saved := GShadowStyle;
  try
    Assert.IsTrue(ShadowBg(ssNone) = cBg, 'none: nothing darkened');
    Assert.IsTrue(Luma(ShadowBg(ssClassic)) < Luma(ShadowBg(ssSoft)), 'soft lighter than classic');
    Assert.IsTrue(Luma(ShadowBg(ssSoft)) < Luma(cBg), 'soft still darkens');
    Assert.IsTrue(DimCoverFor(ssNone, 96) = 0, 'none: no modal dim');
    Assert.IsTrue(DimCoverFor(ssSoft, 96) = 48, 'soft: half the modal dim');
    Assert.IsTrue(DimCoverFor(ssClassic, 96) = 96, 'classic: modal dim unchanged');
  finally
    GShadowStyle := Saved;
  end;
end;

// The real Font / Display dialog, drawn: the "Marked files" row is on
// screen with the saved choice, in English and in Russian.
procedure TestDialogShowsMarkedFiles;

  function DrawnText: string;
  var
    Host: TDialogHost;
    Decl: TDialogDeclaration;
    Grid: TTerminalGrid;
    X, Y: Integer;
  begin
    Host := TDialogHost.Create(CreateThemeByName('NDN'));
    try
      Decl := BuildDisplayDialog(['Consolas'], 0, 0, 0, 0, True, True, '',
        0, False, Ord(mrsBand));
      Decl.Controls[DialogTabStripIndex(Decl.Controls)].SelectedIndex := 2;
      Host.Open(Decl, nil);
      AllocTerminalGrid(Grid, 100, 40);
      ClearTerminalGrid(Grid, TAlphaColorRec.White, TAlphaColorRec.Navy, ' ');
      Host.Draw(Grid, 100, 40);
      Result := '';
      for Y := 0 to High(Grid) do
      begin
        for X := 0 to High(Grid[Y]) do
          Result := Result + Grid[Y][X].CharValue;
        Result := Result + #10;
      end;
    finally
      Host.Free;
    end;
  end;

var
  Text: string;
begin
  try
    SetLocale('');
    Text := DrawnText;
    Assert.IsTrue(Pos('Marked files', Text) > 0, 'label drawn');
    Assert.IsTrue(Pos('Row background', Text) > 0, 'saved style shown');
    SetLocale('ru');
    Text := DrawnText;
    Assert.IsTrue(Pos('Отмеченные файлы', Text) > 0, 'Russian label drawn in full');
    Assert.IsTrue(Pos('Фон строки', Text) > 0, 'Russian style name');
  finally
    SetLocale('');
  end;
end;

// Font quality options: defaults, clamping, session round-trip, and the
// two-column Font / Display dialog showing them next to the cursor options.
procedure TestFontQualitySettings;
var
  Path, Text, Line: string;
  Saved, Loaded: TMtnSession;
  Host: TDialogHost;
  Decl: TDialogDeclaration;
  Grid: TTerminalGrid;
  X, Y: Integer;
begin
  Assert.IsFalse(DefaultDisplaySettings.SnapFontSize, 'snapping is off by default');
  Assert.AreEqual(0, DefaultDisplaySettings.TextContrast, 'contrast is off by default');
  Assert.AreEqual(0, ClampTextContrast(-3), 'contrast min');
  Assert.AreEqual(cDisplayMaxTextContrast, ClampTextContrast(9), 'contrast max');
  Assert.AreEqual(Integer(cDisplayMaxTextContrast + 1), Integer(Length(DisplayTextContrastItems)),
    'one dropdown item per level');
  Assert.AreEqual(0, DefaultDisplaySettings.CellWidthExtra, 'no extra cell width by default');
  Assert.AreEqual(0, DefaultDisplaySettings.CellHeightExtra, 'no extra cell height by default');
  Assert.AreEqual(0, ClampCellExtra(-1), 'cell extra min');
  Assert.AreEqual(cDisplayMaxCellExtra, ClampCellExtra(50), 'cell extra max');
  Assert.AreEqual(Integer(cDisplayMaxCellExtra + 1), Integer(Length(DisplayCellExtraItems)), 'one item per pixel count');

  Path := TPath.Combine(TPath.GetTempPath, 'mtn2-fontquality-session-test.json');
  Saved := MakeUsableSession;
  Saved.SnapFontSize := True;
  Saved.TextContrast := 2;
  Saved.CellWidthExtra := 1;
  Saved.CellHeightExtra := 3;
  Saved.ConsoleScrollback := 25000;
  Saved.ConsoleConfirmPaste := True;
  Saved.ConsoleTrimCopy := True;
  Saved.ConsoleTrimPaste := True;
  Saved.ConsoleReturnToPanels := True;
  Saved.ConsoleBackgroundShowMs := 5000;
  Saved.EditorSearchCase := True;
  Saved.EditorSearchWords := True;
  Saved.EditorSearchRegex := True;
  Assert.IsTrue(SaveSession(Path, Saved), 'save session');
  try
    Assert.IsTrue(TryLoadSession(Path, Loaded), 'load session');
    Assert.IsTrue(Loaded.SnapFontSize, 'snapFontSize saved');
    Assert.AreEqual(2, Loaded.TextContrast, 'textContrast saved');
    Assert.AreEqual(1, Loaded.CellWidthExtra, 'cellWidthExtra saved');
    Assert.AreEqual(3, Loaded.CellHeightExtra, 'cellHeightExtra saved');
    Assert.AreEqual(25000, Loaded.ConsoleScrollback, 'consoleScrollback saved');
    Assert.IsTrue(Loaded.ConsoleConfirmPaste, 'consoleConfirmPaste saved');
    Assert.IsTrue(Loaded.ConsoleTrimCopy, 'consoleTrimCopy saved');
    Assert.IsTrue(Loaded.ConsoleTrimPaste, 'consoleTrimPaste saved');
    Assert.IsTrue(Loaded.ConsoleReturnToPanels, 'consoleReturnToPanels saved');
    Assert.AreEqual(5000, Loaded.ConsoleBackgroundShowMs, 'consoleBackgroundShowMs saved');
    Assert.IsTrue(Loaded.EditorSearchCase and Loaded.EditorSearchWords and
      Loaded.EditorSearchRegex, 'editor search options saved');
  finally
    if TFile.Exists(Path) then
      TFile.Delete(Path);
  end;

  SetLocale('');
  Host := TDialogHost.Create(CreateThemeByName('NDN'));
  try
    Decl := BuildDisplayDialog(['Consolas'], 0, 0, 0, 0, True, True, '',
      0, False, 0, True, 2, 1, 3);
    Decl.Controls[DialogTabStripIndex(Decl.Controls)].SelectedIndex := 1;
    Host.Open(Decl, nil);
    AllocTerminalGrid(Grid, 120, 40);
    ClearTerminalGrid(Grid, TAlphaColorRec.White, TAlphaColorRec.Navy, ' ');
    Host.Draw(Grid, 120, 40);
    Text := '';
    for Y := 0 to High(Grid) do
    begin
      Line := '';
      for X := 0 to High(Grid[Y]) do
        Line := Line + Grid[Y][X].CharValue;
      Text := Text + Line + #10;
    end;
    Assert.IsTrue(Pos('Blink cursor', Text) = 0, 'cursor options are on the other page');
    Assert.IsTrue(Pos(chBoxBR, Text) > 0, 'the groups have a frame');
    Assert.IsTrue(Pos('Text contrast', Text) > 0, 'contrast label drawn');
    Assert.IsTrue(Pos('Medium', Text) > 0, 'saved contrast level shown');
    Assert.IsTrue(Pos('Snap font size', Text) > 0, 'snap checkbox drawn');
    Assert.IsTrue(Pos('Cell width', Text) > 0, 'cell width row drawn');
    Assert.IsTrue(Pos('3 px', Text) > 0, 'saved cell height shown');
    Assert.IsTrue(Pos('Language', Text) = 0, 'language row belongs to the interface dialog');
    Assert.IsTrue(Pos('OK', Text) > 0, 'buttons drawn');
  finally
    Host.Free;
  end;
end;

// The real User interface dialog, drawn: the language row, the saved
// check box states and the buttons, in English and in Russian.
procedure TestInterfaceDialogDrawn;

  function DrawnText(APage: Integer): string;
  var
    Host: TDialogHost;
    Decl: TDialogDeclaration;
    Grid: TTerminalGrid;
    X, Y: Integer;
  begin
    Host := TDialogHost.Create(CreateThemeByName('NDN'));
    try
      Decl := BuildInterfaceDialog(['English', 'Russian'], 1, True);
      DialogSetCheckbox(Decl, 'alt_menu', True);
      Decl.Controls[DialogTabStripIndex(Decl.Controls)].SelectedIndex := APage;
      Host.Open(Decl, nil);
      AllocTerminalGrid(Grid, 100, 40);
      ClearTerminalGrid(Grid, TAlphaColorRec.White, TAlphaColorRec.Navy, ' ');
      Host.Draw(Grid, 100, 40);
      Result := '';
      for Y := 0 to High(Grid) do
      begin
        for X := 0 to High(Grid[Y]) do
          Result := Result + Grid[Y][X].CharValue;
        Result := Result + #10;
      end;
    finally
      Host.Free;
    end;
  end;

var
  Text: string;
begin
  try
    SetLocale('');
    Text := DrawnText(0);
    Assert.IsTrue(Pos('Language', Text) > 0, 'language row drawn');
    Assert.IsTrue(Pos('Russian', Text) > 0, 'saved language shown');
    Assert.IsTrue(Pos('Open menu on a single Alt press', Text) = 0, 'Alt menu is on another page');
    Assert.IsTrue(Pos('OK', Text) > 0, 'buttons drawn');
    Assert.IsTrue(Pos('Font', Text) = 0, 'no font controls');
    Text := DrawnText(6);
    Assert.IsTrue(Pos('Show pop-up notifications', Text) > 0, 'notifications checkbox drawn');
    Text := DrawnText(2);
    Assert.IsTrue(Pos('Open menu on a single Alt press', Text) > 0, 'Alt menu checkbox drawn');
    Assert.IsTrue(Text.Contains('Last name from history'), 'initial name default');
    Text := DrawnText(4);
    Assert.IsTrue(Pos('Editor auto-indent on Enter', Text) > 0, 'auto-indent checkbox drawn');
    Assert.IsTrue(Pos('Wrap width', Text) > 0, 'wrap width row drawn');
    SetLocale('ru');
    Text := DrawnText(2);
    Assert.IsTrue(Text.Contains('Последнее из истории'), 'localized initial name');
    Assert.IsTrue(Pos('Открывать меню по одиночному Alt', Text) > 0, 'Russian caption drawn in full');
  finally
    SetLocale('');
  end;
end;

procedure TestLanguagePicker;
var
  Codes: TArray<string>;
  I: Integer;
  HasEn, HasRu: Boolean;
begin
  Assert.IsTrue(DefaultDisplaySettings.Language = '', 'default settings: no language pinned (English passthrough)');

  Codes := DisplayLanguageItems;
  HasEn := False;
  HasRu := False;
  for I := 0 to High(Codes) do
  begin
    if SameText(Codes[I], 'en') then HasEn := True;
    if SameText(Codes[I], 'ru') then HasRu := True;
  end;
  Assert.IsTrue(HasEn, 'en is always offered');
  Assert.IsTrue(HasRu, 'ru is offered (shipped resource\ru pack)');

  Assert.IsTrue(DisplayLanguageName('en') = 'English', 'en -> English');
  Assert.IsTrue(DisplayLanguageName('') = 'English', 'blank -> English');
  Assert.IsTrue(DisplayLanguageName('ru') <> 'RU', 'ru has a curated name, not just the uppercased code');
  Assert.IsTrue(DisplayLanguageName('zz') = 'ZZ', 'an unknown code falls back to its own uppercased form');

  // IndexOfFontName is reused (unchanged) as a generic case-insensitive
  // lookup for the language-code array too -- see
  // TSettingsDialogController.OpenDisplay/DispatchDisplayCommand.
  Assert.IsTrue(IndexOfFontName(Codes, 'RU') = IndexOfFontName(Codes, 'ru'),
    'language lookup is case-insensitive, like the font lookup it reuses');
  Assert.IsTrue(IndexOfFontName(Codes, 'no-such-locale') = 0,
    'an unrecognized locale falls back to index 0 (en)');
end;

procedure TestPanelIconFlag;
begin
  GShowPanelIcons := True;
  Assert.IsTrue(PanelIconReserve = 3, 'icons on reserve');
  GShowPanelIcons := False;
  try
    Assert.IsTrue(PanelIconColumnWidth = 0, 'icons off width');
    Assert.IsTrue(PanelIconReserve = 0, 'icons off reserve');
  finally
    GShowPanelIcons := True;
  end;
end;

{ TTestDisplaySettings }

procedure TTestDisplaySettings.TestClampAndIndex;
begin
  TestDisplaySettings.TestClampAndIndex;
end;

procedure TTestDisplaySettings.TestFontEnum;
begin
  TestDisplaySettings.TestFontEnum;
end;

procedure TestPassiveCursorSwitch;
var
  Theme: IThemeRenderer;
  Saved: Boolean;
  PlainFg, PlainBg, CurFg, CurBg, Fg, Bg: TAlphaColor;
begin
  Assert.IsTrue(DefaultDisplaySettings.PassiveCursor, 'the cursor shows in the passive panel by default');
  Theme := CreateThemeByName('NDN');
  Saved := GShowPassiveCursor;
  try
    ResolvePanelRowColors(Theme, False, False, False, '', False, False, True,
      GMarkedRowStyle, PlainFg, PlainBg);
    ResolvePanelRowColors(Theme, False, False, False, '', False, True, True,
      GMarkedRowStyle, CurFg, CurBg);
    Assert.IsTrue((PlainBg <> CurBg) or (PlainFg <> CurFg), 'the cursor row differs from a plain row');

    GShowPassiveCursor := True;
    ResolvePanelRowColors(Theme, False, False, False, '', False, True, False,
      GMarkedRowStyle, Fg, Bg);
    Assert.IsTrue((Fg <> PlainFg) or (Bg <> PlainBg), 'passive cursor shown when the option is on');

    GShowPassiveCursor := False;
    ResolvePanelRowColors(Theme, False, False, False, '', False, True, False,
      GMarkedRowStyle, Fg, Bg);
    ResolvePanelRowColors(Theme, False, False, False, '', False, False, False,
      GMarkedRowStyle, PlainFg, PlainBg);
    Assert.IsTrue((Fg = PlainFg) and (Bg = PlainBg), 'passive cursor row is a plain row when the option is off');
    ResolvePanelRowColors(Theme, False, False, False, '', False, True, True,
      GMarkedRowStyle, Fg, Bg);
    Assert.IsTrue((Fg = CurFg) and (Bg = CurBg), 'the active panel keeps its cursor');
  finally
    GShowPassiveCursor := Saved;
  end;
end;

procedure TTestDisplaySettings.TestSessionRoundTrip;
begin
  TestDisplaySettings.TestSessionRoundTrip;
end;

procedure TTestDisplaySettings.BriefWidthModePreservesConfiguredMinimum;
var
  Path: string;
  Root: TJSONObject;
  Sess: TMtnSession;
begin
  Path := TPath.Combine(TPath.GetTempPath, 'mtn2-brief-' + TGUID.NewGuid.ToString + '.json');
  Sess := MakeUsableSession;
  Sess.BriefWidthMode := bwmAutoMin;
  try
    Assert.IsTrue(SaveSession(Path, Sess));
    Assert.IsTrue(TryLoadSession(Path, Sess));
    Assert.IsTrue(Sess.BriefWidthMode = bwmAutoMin);
    Root := TJSONObject.ParseJSONValue(TFile.ReadAllText(Path, TEncoding.UTF8)) as TJSONObject;
    try
      Root.RemovePair('briefWidthMode').Free;
      Root.AddPair('briefAutoWidth', TJSONBool.Create(True));
      TFile.WriteAllText(Path, Root.ToJSON, TEncoding.UTF8);
    finally
      Root.Free;
    end;
    Assert.IsTrue(TryLoadSession(Path, Sess));
    Assert.IsTrue(Sess.BriefWidthMode = bwmAutoMin);
    Assert.AreEqual(37, Sess.BriefColumnWidth);
  finally
    if TFile.Exists(Path) then
      TFile.Delete(Path);
  end;
end;

procedure TTestDisplaySettings.TestSessionMissingKeys;
begin
  TestDisplaySettings.TestSessionMissingKeys;
end;

procedure TTestDisplaySettings.TestLanguagePicker;
begin
  TestDisplaySettings.TestLanguagePicker;
end;

procedure TTestDisplaySettings.TestShadowStyle;
begin
  TestDisplaySettings.TestShadowStyle;
end;

procedure TTestDisplaySettings.TestDialogShowsMarkedFiles;
begin
  TestDisplaySettings.TestDialogShowsMarkedFiles;
end;

procedure TTestDisplaySettings.TestFontQualitySettings;
begin
  TestDisplaySettings.TestFontQualitySettings;
end;

procedure TTestDisplaySettings.TestInterfaceDialogDrawn;
begin
  TestDisplaySettings.TestInterfaceDialogDrawn;
end;

procedure TTestDisplaySettings.TestPanelIconFlag;
begin
  TestDisplaySettings.TestPanelIconFlag;
end;

procedure TTestDisplaySettings.TestPassiveCursorSwitch;
begin
  TestDisplaySettings.TestPassiveCursorSwitch;
end;

procedure TTestDisplaySettings.PanelSplitIsSavedWithTheWorkspace;

  function RoundTrip(AShift: Integer): Integer;
  var
    Path: string;
    Saved, Loaded: TMtnSession;
  begin
    Path := TPath.Combine(TPath.GetTempPath, 'mtn2-split-session-test.json');
    Saved := MakeUsableSession;
    Saved.Panels.WorkspaceTabs[0].State.SplitShift := AShift;
    Assert.IsTrue(SaveSession(Path, Saved), 'save session');
    try
      Assert.IsTrue(TryLoadSession(Path, Loaded), 'load session');
      Result := Loaded.Panels.WorkspaceTabs[0].State.SplitShift;
    finally
      TFile.Delete(Path);
    end;
  end;

begin
  Assert.AreEqual(120, RoundTrip(120));
  Assert.AreEqual(-80, RoundTrip(-80));
  Assert.AreEqual(0, RoundTrip(0), 'equal widths');
  Assert.AreEqual(cMaxSplitShift, RoundTrip(900), 'held to the largest shift');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDisplaySettings);

end.

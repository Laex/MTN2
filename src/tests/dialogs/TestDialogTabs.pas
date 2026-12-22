unit TestDialogTabs;

{ A dialog with a tab strip shows the controls of one page at a time: the other
  pages have no box and no focus, Ctrl+PgUp / Ctrl+PgDn / Ctrl+Tab and a click
  turn the pages, and the Interface and Markdown colors dialogs fit an 80x24 screen. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDialogTabs = class
  private
    procedure CheckFitsEightyByTwentyFour(const AResource: string);
  public
    [Test] procedure TestControlsOfOtherPagesHaveNoBox;
    [Test] procedure TestHiddenPagesDoNotCountForScrolling;
    [Test] procedure TestJsonRoundTripKeepsPages;
    [Test] procedure TestTabKeyStaysOnTheShownPage;
    [Test] procedure TestCtrlPageKeysTurnPagesAndWrap;
    [Test] procedure TestCtrlTabTurnsPages;
    [Test] procedure TestArrowsOnFocusedStripTurnPages;
    [Test] procedure TestFocusLeavesAPageThatGoesAway;
    [Test] procedure TestClickOnCaptionSelectsPage;
    [Test] procedure TestMnemonicOfAnotherPageOpensIt;
    [Test] procedure TestFocusByIdOpensItsPage;
    [Test] procedure TestStripDrawsMarkedCaption;
    [Test] procedure TestRuleOpensUnderTheShownTab;
    [Test] procedure TestVerticalStripRoundTripsAndTakesOneRowPerPage;
    [Test] procedure TestUpDownOnVerticalStripTurnPages;
    [Test] procedure TestClickOnVerticalStripRowSelectsPage;
    [Test] procedure TestNarrowedStripShowsTheMappedPage;
    [Test] procedure TestStripWithoutCaptionsShowsNoPage;
    [Test] procedure TestEveryDialogFitsEightyColumns;
    [Test] procedure TestInterfaceDialogFitsEightyByTwentyFour;
    [Test] procedure TestMarkdownColorsDialogFitsEightyByTwentyFour;
    [Test] procedure TestSearchDialogFitsEightyByTwentyFour;
    [Test] procedure TestSearchScopeGridOnEveryTab;
    [Test] procedure TestSearchPresetButtonStates;
    [Test] procedure TestSearchPipelineShadowClearsPresetName;
    [Test] procedure TestSetAttributesDialogFitsEightyByTwentyFour;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.UITypes, uTerminalTypes, uThemeTypes, uDialogTypes,
  uDialogJson, uDialogJsonSerialize, uDialogTabs, uDialogV2Layout, uDialogHost,
  uDialogResources, uStrings, System.IOUtils, uDialogBuilders, uFileFind, uThemeRegistry;

const
  cTabsJson =
    '{"type":"dialog","version":"2.0","title":"t","width":50,"height":14,"children":[' +
    '{"type":"tabs","id":"tabs","items":["One","Two","Three"],"col":1,"row":0,"width":40,"height":1},' +
    '{"type":"checkbox","id":"a1","text":"&Alpha","col":1,"row":2,"width":20,"height":1,"tab":0},' +
    '{"type":"checkbox","id":"a2","text":"A&nother","col":1,"row":3,"width":20,"height":1,"tab":0},' +
    '{"type":"checkbox","id":"b1","text":"&Beta","col":1,"row":2,"width":20,"height":1,"tab":1},' +
    '{"type":"checkbox","id":"c1","text":"&Gamma","col":1,"row":2,"width":20,"height":1,"tab":2},' +
    '{"type":"button","id":"ok","text":"OK","default":true,"col":10,"row":11,"width":8,"height":1}]}';

const
  cVerticalJson =
    '{"type":"dialog","version":"2.0","title":"t","width":50,"height":14,"children":[' +
    '{"type":"tabs","id":"tabs","items":["One","Longer","Three"],"vertical":true,"col":1,"row":0},' +
    '{"type":"checkbox","id":"a1","text":"&Alpha","col":14,"row":0,"width":20,"height":1,"tab":0},' +
    '{"type":"checkbox","id":"b1","text":"&Beta","col":14,"row":0,"width":20,"height":1,"tab":1},' +
    '{"type":"button","id":"ok","text":"OK","default":true,"col":10,"row":11,"width":8,"height":1}]}';

function OpenVertical: TDialogHost;
begin
  Result := TDialogHost.Create(nil);
  Assert.IsTrue(Result.OpenJson(cVerticalJson, nil), 'dialog opens');
end;

function OpenHost: TDialogHost;
begin
  Result := TDialogHost.Create(nil);
  Assert.IsTrue(Result.OpenJson(cTabsJson, nil), 'dialog opens');
end;

procedure DrawIn(AHost: TDialogHost; var AGrid: TTerminalGrid);
var
  Y, X: Integer;
begin
  SetLength(AGrid, 24);
  for Y := 0 to 23 do
  begin
    SetLength(AGrid[Y], 80);
    for X := 0 to 79 do
      AGrid[Y][X] := TCharCell.Make(' ', 0, 0);
  end;
  AHost.Draw(AGrid, 80, 24);
end;

function IndexOf(AHost: TDialogHost; const AId: string): Integer;
begin
  for Result := 0 to AHost.ControlCount - 1 do
    if AHost.GetControl(Result).Id = AId then
      Exit;
  Result := -1;
  Assert.Fail('control ' + AId + ' exists');
end;

function IsShown(AHost: TDialogHost; const AId: string): Boolean;
var
  R: TRectI;
begin
  R := AHost.ControlBoundsAt(IndexOf(AHost, AId));
  Result := (R.Right >= R.Left) and (R.Left >= 0);
end;

function ActivePage(AHost: TDialogHost): Integer;
var
  I: Integer;
  Controls: TArray<TDialogControl>;
begin
  SetLength(Controls, AHost.ControlCount);
  for I := 0 to High(Controls) do
    Controls[I] := AHost.GetControl(I);
  Result := DialogActiveTabPage(Controls) - 1;
end;

procedure Press(AHost: TDialogHost; AKey: Word; AShift: TShiftState);
var
  Ch: Char;
begin
  Ch := #0;
  Assert.IsTrue(AHost.HandleInput(AKey, AShift, Ch), 'key is taken');
end;

procedure TTestDialogTabs.TestControlsOfOtherPagesHaveNoBox;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    Assert.IsTrue(IsShown(Host, 'tabs'), 'strip');
    Assert.IsTrue(IsShown(Host, 'a1'), 'first page control');
    Assert.IsTrue(IsShown(Host, 'ok'), 'control on every page');
    Assert.IsFalse(IsShown(Host, 'b1'), 'second page control');
    Assert.IsFalse(IsShown(Host, 'c1'), 'third page control');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestHiddenPagesDoNotCountForScrolling;
var
  Decl: TDialogDeclaration;
  L: TDialogV2Layout;
  Frame: TRectI;
begin
  Assert.IsTrue(TryParseDialogJson(
    '{"type":"dialog","version":"2.0","title":"t","width":30,"height":8,"children":[' +
    '{"type":"tabs","id":"t","items":["A","B"],"col":0,"row":0,"width":20,"height":1},' +
    '{"type":"checkbox","id":"x","text":"x","col":0,"row":1,"width":10,"height":1,"tab":0},' +
    '{"type":"checkbox","id":"y","text":"y","col":0,"row":40,"width":10,"height":1,"tab":1}]}',
    Decl), 'parses');
  Frame := TRectI.Make(0, 0, 29, 7);
  L := LayoutDialogV2(Decl.Controls, Frame, 0, 0, -1);
  Assert.AreEqual(2, L.ContentH, 'only the shown page and the strip count');
  Decl.Controls[0].SelectedIndex := 1;
  L := LayoutDialogV2(Decl.Controls, Frame, 0, 0, -1);
  Assert.AreEqual(41, L.ContentH, 'the second page is tall');
  Assert.IsTrue(L.Bounds[1].Right < L.Bounds[1].Left, 'first page control has no box');
end;

procedure TTestDialogTabs.TestJsonRoundTripKeepsPages;
var
  Decl, Back: TDialogDeclaration;
begin
  Assert.IsTrue(TryParseDialogJson(cTabsJson, Decl), 'parses');
  Assert.AreEqual<Integer>(Ord(dckTab), Ord(Decl.Controls[0].Kind), 'strip kind');
  Assert.AreEqual<Integer>(3, Length(Decl.Controls[0].Items), 'captions');
  Assert.AreEqual(1, Decl.Controls[1].TabPage, 'first page is 1');
  Assert.AreEqual(3, Decl.Controls[4].TabPage, 'third page is 3');
  Assert.AreEqual(0, Decl.Controls[5].TabPage, 'no tab = every page');
  Assert.IsTrue(TryParseDialogJson(DeclarationToJson(Decl), Back), 'reparses');
  Assert.AreEqual<Integer>(Length(Decl.Controls), Length(Back.Controls), 'same count');
  Assert.AreEqual(Decl.Controls[3].TabPage, Back.Controls[3].TabPage, 'page kept');
  Assert.AreEqual(Decl.Controls[0].Items[2], Back.Controls[0].Items[2], 'caption kept');
end;

procedure TTestDialogTabs.TestTabKeyStaysOnTheShownPage;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  I: Integer;
  Seen: string;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    Seen := '';
    for I := 1 to 8 do
    begin
      Press(Host, vkTab, []);
      DrawIn(Host, Grid);
      Seen := Seen + '|' + Host.FocusedControlId;
    end;
    Assert.IsTrue(Pos('|a1', Seen) > 0, 'visits a1: ' + Seen);
    Assert.IsTrue(Pos('|tabs', Seen) > 0, 'visits the strip: ' + Seen);
    Assert.IsTrue(Pos('|ok', Seen) > 0, 'visits ok: ' + Seen);
    Assert.AreEqual(0, Pos('b1', Seen), 'never b1: ' + Seen);
    Assert.AreEqual(0, Pos('c1', Seen), 'never c1: ' + Seen);
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestCtrlPageKeysTurnPagesAndWrap;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    Press(Host, vkNext, [ssCtrl]);
    Assert.AreEqual(1, ActivePage(Host), 'Ctrl+PgDn: second page');
    DrawIn(Host, Grid);
    Assert.IsTrue(IsShown(Host, 'b1'), 'second page shown');
    Assert.IsFalse(IsShown(Host, 'a1'), 'first page gone');
    Press(Host, vkNext, [ssCtrl]);
    Press(Host, vkNext, [ssCtrl]);
    Assert.AreEqual(0, ActivePage(Host), 'wraps past the last page');
    Press(Host, vkPrior, [ssCtrl]);
    Assert.AreEqual(2, ActivePage(Host), 'Ctrl+PgUp wraps to the last page');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestCtrlTabTurnsPages;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    Press(Host, vkTab, [ssCtrl]);
    Assert.AreEqual(1, ActivePage(Host), 'Ctrl+Tab forward');
    Press(Host, vkTab, [ssCtrl, ssShift]);
    Assert.AreEqual(0, ActivePage(Host), 'Ctrl+Shift+Tab back');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestArrowsOnFocusedStripTurnPages;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    Host.FocusControlById('tabs');
    Press(Host, vkRight, []);
    Assert.AreEqual(1, ActivePage(Host), 'Right');
    Press(Host, vkLeft, []);
    Assert.AreEqual(0, ActivePage(Host), 'Left');
    Assert.AreEqual('tabs', Host.FocusedControlId, 'focus stays on the strip');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestVerticalStripRoundTripsAndTakesOneRowPerPage;
var
  Decl, Again: TDialogDeclaration;
  L: TDialogV2Layout;
  Strip: Integer;
begin
  Assert.IsTrue(TryParseDialogJson(cVerticalJson, Decl), 'parses');
  Strip := DialogTabStripIndex(Decl.Controls);
  Assert.IsTrue(Decl.Controls[Strip].Vertical, 'vertical flag');
  Assert.IsTrue(TryParseDialogJson(DeclarationToJson(Decl), Again), 'round trip parses');
  Assert.IsTrue(Again.Controls[DialogTabStripIndex(Again.Controls)].Vertical, 'flag survives');
  L := LayoutDialogV2(Decl.Controls, TRectI.Make(0, 0, Decl.Width - 1, Decl.Height - 1), 0, 0, -1);
  Assert.AreEqual(3, L.Bounds[Strip].Bottom - L.Bounds[Strip].Top + 1, 'one row per page');
  Assert.AreEqual(DialogTabColumnWidth(Decl.Controls[Strip]),
    L.Bounds[Strip].Right - L.Bounds[Strip].Left + 1, 'width of the longest caption');
end;

procedure TTestDialogTabs.TestUpDownOnVerticalStripTurnPages;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
begin
  Host := OpenVertical;
  try
    DrawIn(Host, Grid);
    Host.FocusControlById('tabs');
    Press(Host, vkDown, []);
    Assert.AreEqual(1, ActivePage(Host), 'Down');
    Press(Host, vkRight, []);
    Assert.AreEqual(1, ActivePage(Host), 'Right does not turn a vertical strip');
    Assert.AreEqual('b1', Host.FocusedControlId, 'Right enters the shown page');
    Press(Host, vkLeft, []);
    Assert.AreEqual('tabs', Host.FocusedControlId, 'Left goes back to the strip');
    Press(Host, vkUp, []);
    Assert.AreEqual(0, ActivePage(Host), 'Up');
    Assert.AreEqual('tabs', Host.FocusedControlId, 'focus stays on the strip');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestClickOnVerticalStripRowSelectsPage;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  R: TRectI;
begin
  Host := OpenVertical;
  try
    DrawIn(Host, Grid);
    R := Host.ControlBoundsAt(IndexOf(Host, 'tabs'));
    Assert.IsTrue(Host.HandleClick(R.Left + 1, R.Top + 1, []), 'click taken');
    Assert.AreEqual(1, ActivePage(Host), 'second row shows the second page');
    DrawIn(Host, Grid);
    Host.HandleClick(R.Left + 1, R.Top + 5, []);
    Assert.AreEqual(1, ActivePage(Host), 'a click below the rows keeps the page');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestNarrowedStripShowsTheMappedPage;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
begin
  Host := OpenVertical;
  try
    DrawIn(Host, Grid);
    // Only "Longer" (page 2) is left after a search.
    Host.SetTabItems('tabs', ['Longer'], [2], 0);
    DrawIn(Host, Grid);
    Assert.IsTrue(IsShown(Host, 'b1'), 'control of the mapped page is shown');
    Assert.IsFalse(IsShown(Host, 'a1'), 'control of a filtered-out page is not');
    Host.FocusControlById('a1');
    Assert.AreNotEqual('a1', Host.FocusedControlId, 'a filtered-out page cannot take focus');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestStripWithoutCaptionsShowsNoPage;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
begin
  Host := OpenVertical;
  try
    Host.SetTabItems('tabs', [], [], 0);
    DrawIn(Host, Grid);
    Assert.IsFalse(IsShown(Host, 'a1'), 'first page hidden');
    Assert.IsFalse(IsShown(Host, 'b1'), 'second page hidden');
    Assert.IsTrue(IsShown(Host, 'ok'), 'a control of every page stays');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestFocusLeavesAPageThatGoesAway;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    Host.FocusControlById('a2');
    Press(Host, vkNext, [ssCtrl]);
    Assert.AreEqual('tabs', Host.FocusedControlId, 'focus moves to the strip');
    Host.FocusControlById('ok');
    Press(Host, vkNext, [ssCtrl]);
    Assert.AreEqual('ok', Host.FocusedControlId, 'a control of every page keeps focus');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestClickOnCaptionSelectsPage;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  R: TRectI;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    R := Host.ControlBoundsAt(IndexOf(Host, 'tabs'));
    // "[ One ]" is 7 cells, "  Two  " follows.
    Assert.IsTrue(Host.HandleClick(R.Left + 9, R.Top, []), 'click taken');
    Assert.AreEqual(1, ActivePage(Host), 'second caption');
    Assert.AreEqual('tabs', Host.FocusedControlId, 'strip focused');
    DrawIn(Host, Grid);
    Host.HandleClick(R.Left + 39, R.Top, []);
    Assert.AreEqual(1, ActivePage(Host), 'a click past the captions keeps the page');
    R := Host.ControlBoundsAt(IndexOf(Host, 'b1'));
    Host.HandleClick(R.Left + 1, R.Top, []);
    Assert.IsTrue(Host.GetControl(IndexOf(Host, 'b1')).Checked, 'control of the new page works');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestMnemonicOfAnotherPageOpensIt;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  Key: Word;
  Ch: Char;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    Key := Ord('G');
    Ch := 'g';
    Host.HandleInput(Key, [ssAlt], Ch);
    Assert.AreEqual(2, ActivePage(Host), 'its page opens');
    Assert.IsTrue(Host.GetControl(IndexOf(Host, 'c1')).Checked, 'it is toggled');
    Assert.AreEqual('c1', Host.FocusedControlId, 'it is focused');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestFocusByIdOpensItsPage;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    Host.FocusControlById('b1');
    Assert.AreEqual(1, ActivePage(Host), 'page of the control');
    DrawIn(Host, Grid);
    Assert.IsTrue(IsShown(Host, 'b1'), 'control shown');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestStripDrawsMarkedCaption;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  R: TRectI;
  S: string;
  X: Integer;
begin
  Host := OpenHost;
  try
    DrawIn(Host, Grid);
    R := Host.ControlBoundsAt(IndexOf(Host, 'tabs'));
    S := '';
    for X := R.Left to R.Right do
      S := S + Grid[R.Top][X].CharValue;
    Assert.AreEqual(1, Pos('[ One ]', S), 'shown page in brackets: ' + S);
    Assert.IsTrue(Pos('Two', S) > 0, 'other captions: ' + S);
    Assert.AreEqual(0, Pos('[ Two ]', S), 'only the shown page is bracketed');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestRuleOpensUnderTheShownTab;
const
  cJson =
    '{"type":"dialog","version":"2.0","title":"t","width":50,"height":10,"children":[' +
    '{"type":"tabs","id":"tabs","items":["One","Two"],"col":1,"row":1,"width":40,"height":1},' +
    '{"type":"separator","col":0,"row":2,"width":48,"height":1},' +
    '{"type":"checkbox","id":"a1","text":"&Alpha","col":1,"row":3,"width":20,"height":1,"tab":0},' +
    '{"type":"button","id":"ok","text":"OK","default":true,"col":10,"row":7,"width":8,"height":1}]}';
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  R: TRectI;
  S: string;
  X: Integer;
begin
  Host := TDialogHost.Create(nil);
  try
    Assert.IsTrue(Host.OpenJson(cJson, nil), 'dialog opens');
    DrawIn(Host, Grid);
    R := Host.ControlBoundsAt(IndexOf(Host, 'tabs'));
    S := '';
    for X := R.Left - 1 to R.Left + 10 do
      S := S + Grid[R.Top + 1][X].CharValue;
    // The caption "[ One ]" is 7 cells wide: corner, 7 blanks, corner.
    Assert.AreEqual(chBoxBR + '       ' + chBoxBL, Copy(S, 1, 9), 'rule opens under the shown tab: ' + S);
    Assert.AreEqual(chBoxH, S[10], 'and goes on after it');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestEveryDialogFitsEightyColumns;
var
  F, Loc, ResName, Bad: string;
  Decl: TDialogDeclaration;
  Host: TDialogHost;
  Grid: TTerminalGrid;
  I, N: Integer;
  R: TRectI;
begin
  Bad := '';
  N := 0;
  // Runner working dir is src	ests\dialogs.
  for F in TDirectory.GetFiles(TPath.GetFullPath('../../dialogs'), '*.json') do
  begin
    ResName := 'DIALOG_' + UpperCase(TPath.GetFileNameWithoutExtension(F));
    for Loc in ['', 'ru', 'de', 'zh'] do
    begin
      SetLocale(Loc);
      try
        if not TryLoadDialogResource(ResName, Decl) then
          Continue;
      finally
        SetLocale('');
      end;
      Inc(N);
      Host := TDialogHost.Create(nil);
      try
        Host.Open(Decl, nil);
        DrawIn(Host, Grid);
        if (Host.Bounds.Width > 78) or (Host.Bounds.Right > 79) then
          Bad := Bad + ' ' + ResName + '/' + Loc + ':frame=' + IntToStr(Host.Bounds.Width);
        for I := 0 to Host.ControlCount - 1 do
        begin
          R := Host.ControlBoundsAt(I);
          if (R.Right >= R.Left) and (R.Left >= 0) and (R.Right >= Host.Bounds.Right) then
            Bad := Bad + ' ' + ResName + '/' + Loc + ':' + Host.GetControl(I).Id;
        end;
      finally
        Host.Free;
      end;
    end;
  end;
  Assert.IsTrue(N > 100, 'dialogs checked: ' + IntToStr(N));
  Assert.AreEqual('', Bad, 'dialogs wider than 78 columns or with a control past the frame');
end;

procedure TTestDialogTabs.TestInterfaceDialogFitsEightyByTwentyFour;
begin
  CheckFitsEightyByTwentyFour(cResDialogInterface);
end;

procedure TTestDialogTabs.TestSearchDialogFitsEightyByTwentyFour;
begin
  CheckFitsEightyByTwentyFour(cResDialogSearch);
end;

procedure TTestDialogTabs.TestSearchScopeGridOnEveryTab;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  Scope, Options, Item: TRectI;
  LastRow: Integer;

  function Box(const AId: string): TRectI;
  begin
    Result := Host.ControlBoundsAt(IndexOf(Host, AId));
    Assert.IsTrue(Result.Width > 0, AId);
  end;

begin
  Host := TDialogHost.Create(nil);
  try
    SetLocale('ru');
    Assert.IsTrue(Host.OpenJson(DeclarationToJson(BuildSearchDialog('*.*', '', False, False, False, False, '',
      True, False, '', 0, Default(TFindFilterText))), nil));
    for var Page := 0 to 3 do
    begin
      if Page > 0 then
        Press(Host, vkTab, [ssCtrl]);
      DrawIn(Host, Grid);
      Assert.AreEqual<Integer>(Page, ActivePage(Host));
      Scope := Box('lbl_scope');
      Options := Box('lbl_options');
      Assert.IsTrue(Options.Right < Scope.Left);
      Assert.AreEqual(Options.Top, Scope.Top);
      Assert.AreEqual(Options.Bottom, Scope.Bottom);
      Assert.IsTrue(Box('pipeline').Right + 1 < Options.Right);
      Assert.AreEqual(Options.Bottom, Box('pipeline').Bottom + 1);
      Assert.AreEqual(chBoxH, Grid[Options.Bottom][Box('pipeline').Left + 1].CharValue);
      LastRow := Box('search_scope').Bottom;
      for var Id in TArray<string>.Create('search_folders', 'search_subdirs',
        'search_archives', 'search_selected') do
      begin
        Item := Box(Id);
        Assert.IsTrue((Item.Left > Scope.Left) and (Item.Right < Scope.Right), Id);
        Assert.IsTrue((Item.Top > LastRow) and (Item.Bottom < Scope.Bottom), Id);
        LastRow := Item.Bottom;
      end;
      Assert.IsTrue(Box('preset').Top > Scope.Bottom);
      Assert.AreEqual(Box('preset').Top, Box('preset_name').Top);
      Item := Box('search_selected');
      Assert.IsTrue(Host.HandleClick(Item.Left + 1, Item.Top, []));
      Assert.AreEqual(Page mod 2 = 0, Host.GetCheckbox('search_selected'));
    end;
  finally
    SetLocale('');
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestSearchPresetButtonStates;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  Del, Check, Button: TRectI;
  Caption: string;
  EnabledCell, DisabledCell: TCharCell;

  function ButtonText: string;
  begin
    Result := '';
    for var X := Del.Left to Del.Right do
      Result := Result + Grid[Del.Top][X].CharValue;
  end;

begin
  Host := TDialogHost.Create(CreateThemeByName('NDN'));
  try
    SetLocale('ru');
    Host.Open(BuildSearchDialog('*.*', '', False, False, False, False, '',
      True, False, '', 0, Default(TFindFilterText)), nil);
    Host.SetControlDisabled('search_selected', True);
    DrawIn(Host, Grid);
    Del := Host.ControlBoundsAt(IndexOf(Host, 'preset_del'));
    Check := Host.ControlBoundsAt(IndexOf(Host, 'search_selected'));
    Caption := ButtonText;
    Assert.IsTrue(Caption.Contains(StripHotKeyMarker(
      Host.GetControl(IndexOf(Host, 'preset_del')).Text)), Caption);
    Assert.IsTrue(Abs(Length(Caption.TrimLeft) - Length(Caption.TrimRight)) <= 1);
    EnabledCell := Grid[Del.Top][Del.Left + Del.Width div 2];
    for var Id in TArray<string>.Create('preset_load', 'preset_save', 'preset_del') do
    begin
      Button := Host.ControlBoundsAt(IndexOf(Host, Id));
      Assert.AreEqual(Host.ControlBoundsAt(IndexOf(Host, 'preset')).Bottom + 2, Button.Top);
      for var X := Button.Left to Button.Right + 1 do
        Assert.AreEqual(chBoxH, Grid[Button.Bottom + 1][X].CharValue);
    end;
    Host.SetControlDisabled('preset_del', True);
    DrawIn(Host, Grid);
    Assert.AreEqual(Caption, ButtonText);
    DisabledCell := Grid[Del.Top][Del.Left + Del.Width div 2];
    Assert.AreEqual(Grid[Check.Top][Check.Left].FgColor, DisabledCell.FgColor);
    Assert.AreEqual(Grid[Check.Top][Check.Left].BgColor, DisabledCell.BgColor);
    Assert.IsTrue((EnabledCell.FgColor <> DisabledCell.FgColor) or
      (EnabledCell.BgColor <> DisabledCell.BgColor));
  finally
    SetLocale('');
    Host.Free;
  end;
end;

procedure TTestDialogTabs.TestSearchPipelineShadowClearsPresetName;
var
  Decl: TDialogDeclaration;
  L: TDialogV2Layout;
  I, PipelineIndex, NameIndex: Integer;
  Button, Input: TRectI;
begin
  RequireDialogResource(cResDialogSearch, Decl);
  PipelineIndex := -1;
  NameIndex := -1;
  for I := 0 to High(Decl.Controls) do
  begin
    if Decl.Controls[I].Id = 'pipeline' then
      PipelineIndex := I;
    if Decl.Controls[I].Id = 'preset_name' then
      NameIndex := I;
  end;
  Assert.IsTrue((PipelineIndex >= 0) and (NameIndex >= 0));
  L := LayoutDialogV2(Decl.Controls,
    TRectI.Make(0, 0, Decl.Width - 1, Decl.Height - 1), 0, 0, -1);
  Button := L.Bounds[PipelineIndex];
  Input := L.Bounds[NameIndex];
  Assert.IsFalse((Input.Top <= Button.Bottom + 1) and (Input.Bottom >= Button.Bottom + 1) and
    (Input.Left <= Button.Right + 1) and (Input.Right >= Button.Left + 1));
end;

procedure TTestDialogTabs.TestSetAttributesDialogFitsEightyByTwentyFour;
begin
  CheckFitsEightyByTwentyFour(cResDialogSetAttr);
end;

procedure TTestDialogTabs.TestMarkdownColorsDialogFitsEightyByTwentyFour;
begin
  CheckFitsEightyByTwentyFour(cResDialogMarkdownColors);
end;

procedure TTestDialogTabs.CheckFitsEightyByTwentyFour(const AResource: string);
var
  Decl: TDialogDeclaration;
  Loc: string;
  I, Page, Strip: Integer;
  L: TDialogV2Layout;
  Frame: TRectI;
begin
  for Loc in ['', 'ru', 'de', 'zh'] do
  begin
    SetLocale(Loc);
    try
      Assert.IsTrue(TryLoadDialogResource(AResource, Decl), 'loads ' + Loc);
    finally
      SetLocale('');
    end;
    Assert.IsTrue(Decl.Width <= 78, 'width fits 80 columns: ' + Loc + ' ' + IntToStr(Decl.Width));
    Assert.IsTrue(Decl.Height <= 22, 'height fits 24 rows: ' + Loc + ' ' + IntToStr(Decl.Height));
    Frame := TRectI.Make(0, 0, Decl.Width - 1, Decl.Height - 1);
    Strip := DialogTabStripIndex(Decl.Controls);
    Assert.IsTrue(Strip >= 0, 'has a tab strip');
    for Page := 0 to High(Decl.Controls[Strip].Items) do
    begin
      Decl.Controls[Strip].SelectedIndex := Page;
      L := LayoutDialogV2(Decl.Controls, Frame, 0, 0, -1);
      Assert.IsTrue(L.ContentH <= Decl.Height - 2,
        'no scrolling on page ' + IntToStr(Page) + ' ' + Loc);
      for I := 0 to High(Decl.Controls) do
        if not DialogControlHiddenByTab(Decl.Controls, I) then
          Assert.IsTrue(L.Bounds[I].Right >= L.Bounds[I].Left,
            Decl.Controls[I].Id + ' has a box on page ' + IntToStr(Page) + ' ' + Loc);
    end;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDialogTabs);
end.

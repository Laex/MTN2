unit TestPluginMenu;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestPluginMenu = class
  public
    [Test] procedure PluginsMenuHoldsTheManagerWithoutPluginItems;
    [Test] procedure PluginsMenuSitsBeforeOptions;
    [Test] procedure MacrosParentGetsItsOwnMenuAfterPlugins;
    [Test] procedure DisabledPluginItemCannotBeRun;
    [Test] procedure DisabledGroupIsSkippedAndSingleCommandRunsDirectly;
    [Test] procedure OnlyTheGreyedRegistryItemIsDisabled;
    [Test] procedure PluginGroupsFollowThePluginListOrder;
    [Test] procedure MultipleCommandsOpenInPriorityOrder;
    [Test] procedure PluginWithoutNameIsShownById;
    [Test] procedure UnknownParentNameLandsInThePluginsMenu;
    [Test] procedure FilesParentAddsItemsToTheBuiltInMenu;
    [Test] procedure GoParentAddsItemsToTheGoMenu;
    [Test] procedure PluginsMenuIsTranslated;
    [Test] procedure HiddenItemsLeaveNoEmptyGroups;
    [Test] procedure ItemsFollowThePanelsWhenTheMenuOpens;
    [Test] procedure BuiltInItemsLeftOutTakeTheirEmptyGroupLine;
  end;

implementation

uses
  System.SysUtils, System.UITypes,
  uStrings, uTopMenuBar, uMenuRegistry, uPluginContext;

const
  cFilesMenuJson =
    '{"categories":[' +
    '{"title":"Files","hotChar":"F","items":[{"caption":"Copy","action":"tmaFileCopy"}]},' +
    '{"title":"Options","hotChar":"O","items":[]},' +
    '{"title":"Right","hotChar":"R","items":[]}]}';

  cMenuJson =
    '{"categories":[' +
    '{"title":"Commands","hotChar":"C","items":[]},' +
    '{"title":"Options","hotChar":"O","items":[]},' +
    '{"title":"Right","hotChar":"R","items":[]}]}';

function Desc(const APlugin, AParent, ACaption: string; APriority: Integer): TPluginMenuItemDesc;
begin
  Result := Default(TPluginMenuItemDesc);
  Result.PluginId := APlugin;
  Result.PluginTitle := 'Plugin ' + APlugin;
  Result.ParentTitle := AParent;
  Result.Caption := ACaption;
  Result.OnClick := nil;
  Result.Priority := APriority;
  Result.Disabled := False;
end;

function Titles(AMenu: TTopMenuController): string;
var
  I: Integer;
begin
  Result := '';
  I := 0;
  while AMenu.CategoryTitle(I) <> '' do
  begin
    Result := Result + AMenu.CategoryTitle(I) + '|';
    Inc(I);
  end;
end;

function Items(AMenu: TTopMenuController; ACategory: Integer): string;
var
  J: Integer;
begin
  Result := '';
  J := 0;
  while AMenu.CategoryItemCaption(ACategory, J) <> '' do
  begin
    Result := Result + AMenu.CategoryItemCaption(ACategory, J) + '|';
    Inc(J);
  end;
end;

procedure TTestPluginMenu.PluginsMenuHoldsTheManagerWithoutPluginItems;
var
  C: TTopMenuController;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    C.SetPluginMenuItems(nil);
    Assert.AreEqual('Commands|Plugins|Options|Right|', Titles(C));
    Assert.AreEqual('Manage plugins...|', Items(C, 1), 'the plugin manager stays reachable');
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.PluginsMenuSitsBeforeOptions;
var
  C: TTopMenuController;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    C.SetPluginMenuItems([Desc('a', 'Plugins', 'A1', 10)]);
    Assert.AreEqual('Commands|Plugins|Options|Right|', Titles(C));
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.MacrosParentGetsItsOwnMenuAfterPlugins;
var
  C: TTopMenuController;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    C.SetPluginMenuItems([Desc('a', 'Plugins', 'A1', 10), Desc('m', 'Macros', 'M2', 20),
      Desc('m', 'Macros', 'M1', 10)]);
    Assert.AreEqual('Commands|Plugins|Macros|Options|Right|', Titles(C));
    Assert.AreEqual('Manage plugins...|-|A1|', Items(C, 1), 'macro items stay out of the Plugins menu');
    Assert.AreEqual('M1|M2|', Items(C, 2), 'the Macros menu has no plugin group lines');
    C.SetPluginMenuItems([Desc('m', 'Macros', 'M1', 10), Desc('m', 'Macros', 'X', 100)]);
    Assert.AreEqual('M1|-|X|', Items(C, 2), 'a line sets the menu commands apart from the macros');
    C.SetPluginMenuItems([Desc('a', 'Plugins', 'A1', 10)]);
    Assert.AreEqual('Commands|Plugins|Options|Right|', Titles(C), 'no macro items, no Macros menu');
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.DisabledPluginItemCannotBeRun;
var
  C: TTopMenuController;
  D: TPluginMenuItemDesc;
  Ran, Runnable: Integer;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    Ran := 0;
    D := Desc('m', 'Macros', 'Pause', 10);
    D.OnClick := procedure begin Inc(Ran); end;
    D.Disabled := True;
    C.SetPluginMenuItems([D]);
    Runnable := 0;
    C.ListItems(procedure(ATitle: string; AItem: TSubmenuItem)
      begin
        if AItem.IsPluginItem then
        begin
          Assert.IsFalse(C.CanRunItem(AItem), 'a greyed item cannot be chosen');
          Assert.IsFalse(C.RunItem(AItem));
          Inc(Runnable);
        end;
      end);
    Assert.AreEqual(1, Runnable, 'the greyed item is still listed');
    Assert.AreEqual(0, Ran);
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.PluginGroupsFollowThePluginListOrder;
var
  C: TTopMenuController;
  Seen: string;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    MenuRegistry.AttachController(C);
    try
      MenuRegistry.SetOrderResolver(
        function(APluginId: string): Integer
        begin
          if APluginId = 't.first' then
            Result := 0
          else if APluginId = 't.second' then
            Result := 1
          else
            Result := -1;
        end);
      // Registered in the opposite order to the plugin list.
      MenuRegistry.RegisterMenuItem('t.second', 'Plugins', 'b', 'B1', procedure begin end);
      MenuRegistry.RegisterMenuItem('t.first', 'Plugins', 'a', 'A1', procedure begin end);
      Seen := '';
      C.ListItems(procedure(ATitle: string; AItem: TSubmenuItem)
        begin
          if (AItem.PluginId = 't.first') or (AItem.PluginId = 't.second') then
            Seen := Seen + AItem.PluginId + '|';
        end);
      Assert.AreEqual('t.first|t.second|', Seen);
    finally
      MenuRegistry.SetOrderResolver(nil);
      MenuRegistry.UnregisterPlugin('t.first');
      MenuRegistry.UnregisterPlugin('t.second');
      MenuRegistry.AttachController(nil);
    end;
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.OnlyTheGreyedRegistryItemIsDisabled;
var
  C: TTopMenuController;
  Off, On_: Integer;
  I: Integer;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    MenuRegistry.AttachController(C);
    try
      for I := 1 to 3 do
        MenuRegistry.RegisterMenuItem('t.reg', 'Macros', 'item' + IntToStr(I), 'Item' + IntToStr(I),
          procedure begin end, I * 10);
      Assert.IsTrue(MenuRegistry.SetMenuItemEnabled('t.reg', 'item2', False));
      Off := 0;
      On_ := 0;
      C.ListItems(procedure(ATitle: string; AItem: TSubmenuItem)
        begin
          if AItem.PluginId <> 't.reg' then
            Exit;
          if C.CanRunItem(AItem) then
            Inc(On_)
          else
            Inc(Off);
        end);
      Assert.AreEqual(1, Off, 'only the greyed item is disabled');
      Assert.AreEqual(2, On_);
    finally
      MenuRegistry.UnregisterPlugin('t.reg');
      MenuRegistry.AttachController(nil);
    end;
  finally
    C.Free;
  end;
end;

procedure Press(C: TTopMenuController; Key: Word);
var
  Ch: Char;
begin
  Ch := #0;
  Assert.IsTrue(C.HandleInput(Key, [], Ch));
end;

procedure CheckCurrent(C: TTopMenuController; const Caption: string);
var
  Item: TSubmenuItem;
begin
  Assert.IsTrue(C.CurrentItem(Item), 'a menu item is selected');
  Assert.AreEqual(Caption, Item.Caption);
end;

procedure TTestPluginMenu.DisabledGroupIsSkippedAndSingleCommandRunsDirectly;
var
  C: TTopMenuController;
  A, B, Single: TPluginMenuItemDesc;
  Ran: Integer;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    A := Desc('a', 'Plugins', 'First', 1);
    A.Disabled := True;
    B := Desc('a', 'Plugins', 'Second', 2);
    B.ContextBlocked := True;
    Single := Desc('b', 'Plugins', 'Run', 1);
    Ran := 0;
    Single.OnClick := procedure begin Inc(Ran); end;
    C.SetPluginMenuItems([A, B, Single]);
    C.OpenPluginsMenu;
    Assert.AreEqual('Manage plugins...|-|Plugin a|Run|', Items(C, 1));
    Press(C, vkDown);
    CheckCurrent(C, 'Run');
    Press(C, vkReturn);
    Assert.AreEqual(1, Ran);
    Assert.IsFalse(C.Active);
    Single.ContextBlocked := True;
    C.SetPluginMenuItems([Single]);
    C.OpenPluginsMenu;
    Assert.AreEqual('Manage plugins...|-|Plugin b|', Items(C, 1));
    Press(C, vkDown);
    CheckCurrent(C, 'Manage plugins...');
    Assert.AreEqual(1, Ran);
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.MultipleCommandsOpenInPriorityOrder;
var
  C: TTopMenuController;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    C.SetPluginMenuItems([
      Desc('a', 'Plugins', 'A2', 20), Desc('b', 'Plugins', 'B1', 5),
      Desc('a', 'Plugins', 'A1', 10), Desc('c', 'Plugins', 'C1', 1)]);
    Assert.AreEqual('Manage plugins...|-|Plugin a|B1|C1|', Items(C, 1));
    C.OpenPluginsMenu;
    Assert.AreEqual(1, C.CategoryIndex);
    Press(C, vkDown);
    CheckCurrent(C, 'Plugin a');
    Press(C, vkRight);
    CheckCurrent(C, 'A1');
    Press(C, vkDown);
    CheckCurrent(C, 'A2');
    Press(C, vkLeft);
    CheckCurrent(C, 'Plugin a');
    Press(C, vkReturn);
    CheckCurrent(C, 'A1');
    Press(C, vkEscape);
    CheckCurrent(C, 'Plugin a');
    Press(C, vkDown);
    CheckCurrent(C, 'B1');
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.PluginWithoutNameIsShownById;
var
  C: TTopMenuController;
  D: TPluginMenuItemDesc;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    D := Desc('some.id', 'Plugins', 'X', 1);
    D.PluginTitle := '';
    C.SetPluginMenuItems([D, Desc('some.id', 'Plugins', 'Y', 2)]);
    Assert.AreEqual('some.id', C.CategoryItemCaption(1, 2));
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.UnknownParentNameLandsInThePluginsMenu;
var
  C: TTopMenuController;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    C.SetPluginMenuItems([Desc('a', 'Elsewhere', 'A1', 10)]);
    Assert.AreEqual('', Items(C, 0), 'nothing lands in a category that is not a parent');
    Assert.AreEqual('Manage plugins...|-|A1|', Items(C, 1));
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.FilesParentAddsItemsToTheBuiltInMenu;
var
  C: TTopMenuController;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cFilesMenuJson));
    C.SetPluginMenuItems([Desc('a', 'Files', 'A1', 10), Desc('b', 'Plugins', 'B1', 10)]);
    Assert.AreEqual('Copy|-|A1|', Items(C, 0), 'set apart by a line, after the built-in items');
    Assert.AreEqual('Manage plugins...|-|B1|', Items(C, 1), 'the other plugin item stays in Plugins');
    C.SetPluginMenuItems([Desc('a', 'Files', 'A1', 10)]);
    Assert.AreEqual('Copy|-|A1|', Items(C, 0), 'repeated registration does not add rows');
    C.SetPluginMenuItems(nil);
    Assert.AreEqual('Copy|', Items(C, 0), 'the rows go with the plugin');
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.GoParentAddsItemsToTheGoMenu;
const
  cGoMenuJson =
    '{"categories":[' +
    '{"title":"Go","hotChar":"G","items":[{"caption":"Back","action":"tmaCmdHistoryBack"}]},' +
    '{"title":"Commands","hotChar":"C","items":[]},' +
    '{"title":"Options","hotChar":"O","items":[]}]}';
var
  C: TTopMenuController;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cGoMenuJson));
    C.SetPluginMenuItems([Desc('a', 'Go', 'A1', 10)]);
    Assert.AreEqual('Back|-|A1|', Items(C, 0));
    Assert.AreEqual('', Items(C, 1), 'nothing in Commands');
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.PluginsMenuIsTranslated;
var
  C: TTopMenuController;
begin
  C := TTopMenuController.Create(nil, nil, nil);
  try
    SetLocale('ru');
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    C.SetPluginMenuItems([Desc('a', 'Plugins', 'A1', 10)]);
    Assert.AreEqual('Плагины', C.CategoryTitle(1));
    Assert.AreEqual('Управление плагинами...', C.CategoryItemCaption(1, 0));
  finally
    C.Free;
    SetLocale('en');
  end;
end;

procedure TTestPluginMenu.HiddenItemsLeaveNoEmptyGroups;
var
  C: TTopMenuController;
  D: TPluginMenuItemDesc;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cFilesMenuJson));
    D := Desc('a', 'Plugins', 'A1', 10);
    D.Hidden := True;
    C.SetPluginMenuItems([D, Desc('a', 'Plugins', 'A2', 20), Desc('b', 'Plugins', 'B1', 10)]);
    Assert.AreEqual('Manage plugins...|-|A2|B1|', Items(C, 1), 'a hidden item is left out');
    D := Desc('b', 'Plugins', 'B1', 10);
    D.Hidden := True;
    C.SetPluginMenuItems([Desc('a', 'Plugins', 'A1', 10), D]);
    Assert.AreEqual('Manage plugins...|-|A1|', Items(C, 1));
    D := Desc('a', 'Files', 'F1', 10);
    D.Hidden := True;
    C.SetPluginMenuItems([D]);
    Assert.AreEqual('Copy|', Items(C, 0), 'no line and no item in a built-in menu');
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.ItemsFollowThePanelsWhenTheMenuOpens;
var
  C: TTopMenuController;
  Ctx: TPluginContext;
  Cond: TPluginContextCondition;
begin
  SetLocale('en');
  Ctx := Default(TPluginContext);
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cMenuJson));
    MenuRegistry.AttachController(C);
    SetPluginContextProvider(
      function: TPluginContext
      begin
        Result := Ctx;
      end);
    try
      Cond := Default(TPluginContextCondition);
      Cond.Schemes := ['svc'];
      SetPluginEntryCondition('t.ctx', pekMenuItem, 'svc_start', Cond);
      Ctx.Uri := 'svc:///';
      MenuRegistry.RegisterMenuItem('t.ctx', 'Plugins', 'svc_start', 'Start', procedure begin end);
      MenuRegistry.RegisterMenuItem('t.ctx', 'Plugins', 'always', 'Always', procedure begin end, 200);
      Assert.AreEqual('Manage plugins...|-|t.ctx|', Items(C, 1));

      Ctx.Uri := 'file:///C:/';
      C.OpenPluginsMenu;
      Press(C, vkDown);
      Press(C, vkReturn);
      CheckCurrent(C, 'Always');
      Assert.AreEqual(1, C.SubmenuIndex, 'unavailable Start keeps its position');
      Press(C, vkUp);
      CheckCurrent(C, 'Always');
      C.DeactivateMenu;

      Ctx.Uri := 'svc:///';
      C.OpenPluginsMenu;
      Press(C, vkDown);
      Press(C, vkReturn);
      CheckCurrent(C, 'Start');
      C.DeactivateMenu;
    finally
      SetPluginContextProvider(nil);
      ForgetPluginEntryConditions('t.ctx');
      MenuRegistry.UnregisterPlugin('t.ctx');
      MenuRegistry.AttachController(nil);
    end;
  finally
    C.Free;
  end;
end;

procedure TTestPluginMenu.BuiltInItemsLeftOutTakeTheirEmptyGroupLine;
const
  cJson =
    '{"categories":[' +
    '{"title":"Files","hotChar":"F","items":[' +
    '{"caption":"Copy","action":"tmaFileCopy"},{"isSeparator":true},' +
    '{"caption":"Pack","action":"tmaFilePack"},{"caption":"Unpack","action":"tmaFileUnpack"},' +
    '{"isSeparator":true},{"caption":"Size","action":"tmaFileCalcSize"},' +
    '{"caption":"Run","action":"tmaFileRunDetached"}]},' +
    '{"title":"Right","hotChar":"R","items":[]}]}';
var
  C: TTopMenuController;
  InPlugin: Boolean;
begin
  SetLocale('en');
  C := TTopMenuController.Create(nil, nil, nil);
  try
    Assert.IsTrue(C.LoadMenuFromJson(cJson));
    InPlugin := False;
    C.OnIsActionVisible :=
      function(AAction: TTopMenuAction): Boolean
      begin
        Result := not InPlugin or not (AAction in [tmaFilePack, tmaFileUnpack, tmaFileRunDetached]);
      end;
    C.PrepareForOpen;
    Assert.AreEqual('Copy|-|Pack|Unpack|-|Size|Run|', Items(C, 0));
    InPlugin := True;
    C.ActivateMenu(0, True);
    Assert.AreEqual('Copy|-|Size|', Items(C, 0), 'an empty group goes with its line');
    C.DeactivateMenu;
    InPlugin := False;
    C.ActivateMenu(0, True);
    Assert.AreEqual('Copy|-|Pack|Unpack|-|Size|Run|', Items(C, 0), 'and comes back');
    C.DeactivateMenu;
  finally
    C.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPluginMenu);

end.

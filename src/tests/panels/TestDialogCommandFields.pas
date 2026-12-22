unit TestDialogCommandFields;

{ Characterization of ReadDialogCommandFields: the snapshot DialogCommand takes
  of dual-panel dialog controls before dispatch. }

interface

uses
  DUnitX.TestFramework, uDualPanelFindDialogs;

type
  [TestFixture]
  TTestDialogCommandFields = class
  private
    FSearchDialog: TSearchDialogController;
    procedure SearchDialogChanged(Sender: TObject);
  public
    [Test] procedure NilDialogYieldsDefaults;
    [Test] procedure SearchDialogFields;
    [Test] procedure ScopeAndAdvancedFieldsFollowTheActiveSelection;
    [Test] procedure SelectionCaptionSurvivesButtonShadow;
    [Test] procedure SearchDialogOpensOnTheActiveContentMode;
    [Test] procedure HexInputUpdatesBothTextFieldsWhenBytesDecode;
    [Test] procedure CopyMoveDialogFields;
    [Test] procedure CopyMoveTimestampsEnabledByDefault;
    [Test] procedure PackDialogFields;
  end;

implementation

uses
  System.SysUtils,
  uTerminalTypes, uDialogHost, uDialogBuilders, uDualPanelUiTypes, uFileFind, uDualPanelSearch;

procedure TTestDialogCommandFields.NilDialogYieldsDefaults;
var
  Fields: TDialogCommandFields;
begin
  Fields := ReadDialogCommandFields(nil);
  Assert.AreEqual('', Fields.Name, 'name');
  Assert.AreEqual('', Fields.DestPath, 'dest');
  Assert.AreEqual(0, Fields.ExistingIdx, 'existing default is 0 from Default record');
  Assert.IsFalse(Fields.PreserveTs, 'timestamps');
  Assert.IsFalse(Fields.SyncTwoWay, 'sync');
end;

procedure TTestDialogCommandFields.SelectionCaptionSurvivesButtonShadow;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  Line, Caption: string;
begin
  Host := TDialogHost.Create(nil);
  try
    Host.Open(BuildSearchDialog('*.*', '', False, False, False, False,
      '', True, False, '', 0, Default(TFindFilterText)), nil);
    AllocTerminalGrid(Grid, 100, 30);
    Host.Draw(Grid, 100, 30);
    for var I := 0 to Host.ControlCount - 1 do
      if Host.GetControl(I).Id = 'search_selected' then
      begin
        var R := Host.ControlBoundsAt(I);
        Caption := Host.GetControl(I).Text.Replace('&', '');
        for var X := R.Left to R.Right do
          Line := Line + Grid[R.Top][X].CharValue;
        Assert.IsTrue((Caption <> '') and Line.Contains(Caption), Line);
        Exit;
      end;
    Assert.Fail('Missing selection checkbox');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogCommandFields.ScopeAndAdvancedFieldsFollowTheActiveSelection;
var
  Host: TDialogHost;
  Search: TSearchController;
  Fields: TDialogCommandFields;
  Scopes: TArray<string>;
begin
  Host := TDialogHost.Create(nil);
  Search := TSearchController.Create(nil, nil, nil, nil);
  FSearchDialog := TSearchDialogController.Create(Host, Search, nil, nil, nil, nil, nil, nil);
  try
    Host.OnChanged := SearchDialogChanged;
    FSearchDialog.OpenForSelection(['sample.txt'], '');
    for var I := 0 to Host.ControlCount - 1 do
      if Host.GetControl(I).Id = 'search_scope' then
        Scopes := Host.GetControl(I).Items;
    Assert.AreEqual<Integer>(Ord(High(TFindScope)) + 1, Length(Scopes));
    Host.SetDropDownItems('search_scope', Scopes, Ord(fscDrives));
    Assert.AreEqual(4, Host.ActiveTabPage);
    Assert.AreEqual('search_paths', Host.FocusedControlId);
    Host.SetInputValue('search_paths', 'C;D');
    Host.SetDropDownItems('search_scope', Scopes, Ord(fscPath));
    Assert.IsFalse(Host.GetCheckbox('search_subdirs'));
    Host.SetDropDownItems('search_scope', Scopes, Ord(fscSelection));
    Assert.IsTrue(Host.GetCheckbox('search_subdirs'));
    Assert.IsTrue(Host.GetCheckbox('search_selected'));
    Host.SetCheckbox('search_selected', False);
    FSearchDialog.NotifyDialogChanged;
    Assert.AreEqual<Integer>(Ord(fscCurrent), Host.GetListSelectedIndex('search_scope'));
    Host.SetCheckbox('search_selected', True);
    FSearchDialog.NotifyDialogChanged;
    Host.SetInputValue('exclude_dirs', '.git;build*');
    Host.SetInputValue('max_depth', '2');
    Host.SetInputValue('search_text', 'needle');
    FSearchDialog.NotifyDialogChanged;
    Host.SetCheckbox('search_inverse', True);
    Fields := ReadDialogCommandFields(Host);
    Assert.IsTrue(Fields.Area.Scope = fscSelection);
    Assert.AreEqual('.git;build*', Fields.Area.ExcludeDirs);
    Assert.AreEqual('2', Fields.Area.Depth);
    Assert.AreEqual('C;D', Fields.Area.Paths);
    Assert.IsTrue(Fields.Area.Inverse);
    Host.Close;
    FSearchDialog.OpenForSelection(nil, '');
    Assert.IsFalse(Host.GetCheckbox('search_selected'));
    for var I := 0 to Host.ControlCount - 1 do
      if Host.GetControl(I).Id = 'search_scope' then
        Assert.AreEqual<Integer>(Ord(fscSelection), Length(Host.GetControl(I).Items));
  finally
    Host.OnChanged := nil;
    FreeAndNil(FSearchDialog);
    Search.Free;
    Host.Free;
  end;
end;

procedure TTestDialogCommandFields.SearchDialogFields;
var
  Host: TDialogHost;
  Filters: TFindFilterText;
  Fields: TDialogCommandFields;
begin
  Host := TDialogHost.Create(nil);
  try
    Filters := Default(TFindFilterText);
    Filters.SizeMin := '10K';
    Filters.SizeMax := '1M';
    Filters.DateFrom := '2024-01-01';
    Filters.DateTo := '2024-12-31';
    Filters.AttrReadOnly := fasSet;
    Filters.AttrHidden := fasClear;
    Filters.AttrSystem := fasAny;
    Filters.AttrArchive := fasSet;
    Host.Open(BuildSearchDialog('*.pas', 'todo', True, False, True, False,
      '74 6F 64 6F', True, False, '', 2, Filters), nil);
    Assert.IsFalse(Host.GetCheckbox('search_selected'));
    Host.SetCheckbox('search_selected', True);
    Fields := ReadDialogCommandFields(Host);
    Assert.AreEqual('*.pas', Fields.Mask, 'mask');
    Assert.AreEqual('todo', Fields.Containing, 'text');
    Assert.IsTrue(Fields.CaseSens, 'case');
    Assert.IsFalse(Fields.WholeWords, 'words');
    Assert.IsTrue(Fields.SearchFolders, 'folders');
    Assert.IsTrue(Fields.SearchSelected, 'selection');
    Assert.IsFalse(Fields.UseRegex, 'regex');
    Assert.AreEqual('74 6F 64 6F', Fields.HexText, 'hex');
    Assert.IsTrue(Fields.Subdirs, 'subdirs');
    Assert.IsFalse(Fields.SearchArchives, 'archives');
    Assert.AreEqual(2, Fields.SearchEncodingIdx, 'encoding');
    Assert.AreEqual('10K', Fields.Filters.SizeMin, 'size min');
    Assert.AreEqual('1M', Fields.Filters.SizeMax, 'size max');
    Assert.AreEqual('2024-01-01', Fields.Filters.DateFrom, 'date from');
    Assert.AreEqual('2024-12-31', Fields.Filters.DateTo, 'date to');
    Assert.AreEqual(fasSet, Fields.Filters.AttrReadOnly, 'attr ro');
    Assert.AreEqual(fasClear, Fields.Filters.AttrHidden, 'attr hidden');
    Assert.AreEqual(fasAny, Fields.Filters.AttrSystem, 'attr system');
    Assert.AreEqual(fasSet, Fields.Filters.AttrArchive, 'attr archive');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogCommandFields.SearchDialogOpensOnTheActiveContentMode;
var
  Host: TDialogHost;
begin
  Host := TDialogHost.Create(nil);
  try
    Host.Open(BuildSearchDialog('*.*', 'MZ', False, False, False, False,
      '4D 5A', True, False, '', 0, Default(TFindFilterText), True), nil);
    Assert.AreEqual(2, Host.ActiveTabPage);
    Host.FocusControlById('search_hex_text');
    Assert.AreEqual(2, Host.ActiveTabPage);
    Assert.AreEqual('MZ', Host.GetInputValue('search_hex_text'));
    Host.FocusControlById('search_text');
    Assert.AreEqual(1, Host.ActiveTabPage);
    Assert.AreEqual('MZ', Host.GetInputValue('search_text'));
    Host.FocusControlById('filter_size_min');
    Assert.AreEqual(3, Host.ActiveTabPage);
    Assert.AreEqual('4D 5A', Host.GetInputValue('search_hex'));
  finally
    Host.Free;
  end;
end;

procedure TTestDialogCommandFields.SearchDialogChanged(Sender: TObject);
begin
  FSearchDialog.NotifyDialogChanged;
end;

procedure TTestDialogCommandFields.HexInputUpdatesBothTextFieldsWhenBytesDecode;
var
  Host: TDialogHost;
  Key: Word;
  Ch, Digit: Char;
begin
  Host := TDialogHost.Create(nil);
  FSearchDialog := TSearchDialogController.Create(Host, nil,
    nil, nil, nil, nil, nil, nil);
  try
    Host.OnChanged := SearchDialogChanged;
    Host.Open(BuildSearchDialog('*.*', '', False, False, False, False,
      '', True, False, '', 0, Default(TFindFilterText), True), nil);
    Host.FocusControlById('search_hex');
    for Digit in '4DC3' do
    begin
      Key := 0;
      Ch := Digit;
      Host.HandleInput(Key, [], Ch);
    end;
    Assert.AreEqual('4D C3', Host.GetInputValue('search_hex'));
    Assert.AreEqual('M', Host.GetInputValue('search_hex_text'));
    for Digit in 'A9' do
    begin
      Key := 0;
      Ch := Digit;
      Host.HandleInput(Key, [], Ch);
    end;
    Assert.AreEqual('4D C3 A9', Host.GetInputValue('search_hex'));
    Assert.AreEqual('M' + #$00E9, Host.GetInputValue('search_hex_text'));
    Assert.AreEqual('M' + #$00E9, Host.GetInputValue('search_text'));
    Host.SetInputValue('search_hex', '');
    FSearchDialog.NotifyDialogChanged;
    Assert.AreEqual('', Host.GetInputValue('search_hex_text'));
    Assert.AreEqual('', Host.GetInputValue('search_text'));
  finally
    FreeAndNil(FSearchDialog);
    Host.Free;
  end;
end;

procedure TTestDialogCommandFields.CopyMoveDialogFields;
var
  Host: TDialogHost;
  Fields: TDialogCommandFields;
begin
  Host := TDialogHost.Create(nil);
  try
    Host.Open(BuildCopyMoveDialog('Copy', 'prompt', 'D:\out', 1, True, True,
      False, 2, True, '*.bak'), nil);
    Fields := ReadDialogCommandFields(Host);
    Assert.AreEqual('D:\out', Fields.DestPath, 'dest');
    Assert.AreEqual(1, Fields.ExistingIdx, 'existing');
    Assert.AreEqual(2, Fields.RetryIdx, 'retry');
    Assert.IsTrue(Fields.PreserveTs, 'timestamps');
    Assert.IsTrue(Fields.OnlyNewer, 'only newer');
    Assert.IsFalse(Fields.FollowSymlinks, 'symlinks');
    Assert.IsTrue(Fields.UseExclude, 'filter');
    Assert.AreEqual('*.bak', Fields.ExcludeMask, 'exclude');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogCommandFields.CopyMoveTimestampsEnabledByDefault;
var
  Host: TDialogHost;
  Fields: TDialogCommandFields;
begin
  Host := TDialogHost.Create(nil);
  try
    Host.Open(BuildCopyMoveDialog('Copy', 'prompt', 'D:\out'), nil);
    Fields := ReadDialogCommandFields(Host);
    Assert.IsTrue(Fields.PreserveTs, 'timestamps');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogCommandFields.PackDialogFields;
var
  Host: TDialogHost;
  Fields: TDialogCommandFields;
begin
  Host := TDialogHost.Create(nil);
  try
    Host.Open(BuildPackDialog('Pack', 'prompt', 'D:\a.7z', 1), nil);
    Fields := ReadDialogCommandFields(Host);
    Assert.AreEqual('D:\a.7z', Fields.DestPath, 'dest');
    Assert.AreEqual(1, Fields.PackTypeIdx, 'pack type');
  finally
    Host.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDialogCommandFields);

end.

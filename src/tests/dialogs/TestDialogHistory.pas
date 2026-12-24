unit TestDialogHistory;

{ Dialog input history: the uDialogHistory store (newest first, no
  duplicates, limit, file round trip, corrupt file) and a history input in
  TDialogHost -- ↓ in the last cell, Ctrl+Down / Alt+Down / click on ↓ drop
  the list down, Enter puts the entry into the field, Del forgets it, OK
  records the field and Cancel does not. Uses the real select-mask dialog
  resource. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDialogHistory = class
  public
    [SetupFixture] procedure SetupFixture;
    [TearDownFixture] procedure TearDownFixture;
    [Test] procedure TabSuggestionsLeaveDefaultAndHistoryIntact;
    [Test] procedure CopyTargetsKeepPathCaseAndTabOrder;
    [Test] procedure TestStore;
    [Test] procedure CreationDialogsChooseInitialNames;
    [Test] procedure RenameOffersPreviousNames;
    [Test] procedure RenameHistoryKeepsNewestSpellingOnLoad;
    [Test] procedure TestHost;
    [Test] procedure TestMaskFieldListOffersGroupsAndEditor;
    [Test] procedure TestPushedDialogComesBack;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.UITypes, System.IOUtils,
  uTerminalTypes, uThemeTypes, uInputLine, uDialogTypes, uDialogBuilders, uDialogJson, uDialogHost,
  uDialogHistory, uDisplaySettings, uDualPanelFileDialogs;

const
  W = 100;
  H = 30;

var
  GLastCmd: string;

function FindControlById(const ADecl: TDialogDeclaration; const AId: string): Integer;
begin
  for Result := 0 to High(ADecl.Controls) do
    if ADecl.Controls[Result].Id = AId then
      Exit;
  Result := -1;
end;

function Joined(const A: TArray<string>): string;
begin
  Result := string.Join('|', A);
end;

procedure TestStore(const APath: string);
var
  I: Integer;
begin
  DialogHistoryUseFile(APath);
  Assert.IsTrue(Length(DialogHistoryItems('masks')) = 0, 'empty without a file');
  DialogHistoryAdd('masks', '*.txt');
  DialogHistoryAdd('masks', '*.pas');
  DialogHistoryAdd('masks', '*.TXT');
  Assert.IsTrue(Joined(DialogHistoryItems('masks')) = '*.TXT|*.pas',
    'newest first, case-insensitive duplicate moves up: ' + Joined(DialogHistoryItems('masks')));
  DialogHistoryAdd('masks', '   ');
  Assert.IsTrue(Length(DialogHistoryItems('masks')) = 2, 'blank value ignored');
  Assert.IsTrue(Length(DialogHistoryItems('MASKS')) = 2, 'key is case-insensitive');
  Assert.IsTrue(Length(DialogHistoryItems('other')) = 0, 'keys are separate');
  for I := 1 to cDialogHistoryMax + 5 do
    DialogHistoryAdd('many', 'v' + IntToStr(I));
  Assert.IsTrue(Length(DialogHistoryItems('many')) = cDialogHistoryMax, 'limit per key');
  Assert.IsTrue(DialogHistoryItems('many')[0] = 'v' + IntToStr(cDialogHistoryMax + 5), 'limit drops the oldest');

  DialogHistoryAdd('path', 'C:\Программы\a b');
  DialogHistoryUseFile(APath); // reload from disk
  Assert.IsTrue(Joined(DialogHistoryItems('masks')) = '*.TXT|*.pas', 'file round trip');
  Assert.IsTrue(DialogHistoryItems('path')[0] = 'C:\Программы\a b', 'Cyrillic and backslash survive');

  DialogHistoryRemove('masks', '*.txt');
  Assert.IsTrue(Joined(DialogHistoryItems('masks')) = '*.pas', 'remove (case-insensitive)');

  TFile.WriteAllText(APath, '{ broken', TEncoding.UTF8);
  DialogHistoryUseFile(APath);
  Assert.IsTrue(Length(DialogHistoryItems('masks')) = 0, 'corrupt file -> empty');
end;

function OpenSelectMask(AHost: TDialogHost; const AValue: string): Integer;
var
  Decl: TDialogDeclaration;
begin
  Decl := BuildSelectMaskDialog('Select', 'Mask:', AValue, False);
  AHost.Open(Decl,
    procedure(const AId, AValues: string)
    begin
      GLastCmd := AId;
      AHost.Close;
    end);
  Result := -1;
  for var I := 0 to AHost.ControlCount - 1 do
    if AHost.GetControl(I).Id = 'name' then
      Exit(I);
end;

procedure Key(AHost: TDialogHost; AKey: Word; AShift: TShiftState = [];
  AChar: Char = #0);
begin
  AHost.HandleInput(AKey, AShift, AChar);
end;

procedure TestHost(const APath: string);
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  Idx, X, Y: Integer;
  R: TRectI;
  Json: string;
  Decl: TDialogDeclaration;
begin
  if TFile.Exists(APath) then
    TFile.Delete(APath);
  DialogHistoryUseFile(APath);
  DialogHistoryAdd('masks', '*.log');
  DialogHistoryAdd('masks', '*.pas');

  SetLength(Grid, H);
  for Y := 0 to H - 1 do
  begin
    SetLength(Grid[Y], W);
    for X := 0 to W - 1 do
      Grid[Y][X] := TCharCell.Make(' ', TAlphaColor($FFAAAAAA), TAlphaColor($FF000000));
  end;

  Host := TDialogHost.Create(nil);
  try
    Idx := OpenSelectMask(Host, '*.*');
    Assert.IsTrue(Idx >= 0, 'select-mask dialog has the name field');
    Assert.IsTrue(Host.GetControl(Idx).History = 'masks', 'name field carries the masks history key');
    Assert.IsTrue(Joined(Host.GetControl(Idx).Items) = '*.pas|*.log', 'history loaded on Open');

    Host.Draw(Grid, W, H);
    R := Host.ControlBoundsAt(Idx);
    Assert.IsTrue(Grid[R.Top][R.Left + R.Width - 1].CharValue = WideChar($2193),
      'arrow in the last cell of the field');

    // Ctrl+Down drops the list down on the newest entry; Down + Enter picks.
    Key(Host, vkDown, [ssCtrl]);
    Key(Host, vkDown);
    Key(Host, vkReturn);
    Assert.IsTrue(Host.Visible, 'Enter in the open list does not close the dialog');
    Assert.IsTrue(Host.GetInputValue('name') = '*.log', 'Enter puts the entry into the field: ' +
      Host.GetInputValue('name'));

    // The list opens on the newest entry even when the field holds an older one.
    Key(Host, vkDown, [ssAlt]);
    Key(Host, vkReturn);
    Assert.IsTrue(Host.GetInputValue('name') = '*.pas',
      'list opens on the newest entry: ' + Host.GetInputValue('name'));
    Key(Host, vkDown, [ssAlt]);
    Key(Host, vkDown);
    Key(Host, vkReturn);
    Assert.IsTrue(Host.GetInputValue('name') = '*.log', 'older entry picked again');

    // Alt+Down works too; Esc closes only the list.
    Key(Host, vkDown, [ssAlt]);
    Key(Host, vkEscape);
    Assert.IsTrue(Host.Visible and (Host.GetInputValue('name') = '*.log'),
      'Esc closes the list, keeps the dialog and the text');

    // Click on the arrow opens; Del forgets the highlighted entry.
    Host.Draw(Grid, W, H);
    Host.HandleClick(R.Left + R.Width - 1, R.Top);
    Key(Host, vkDown);
    Key(Host, vkDelete);
    Assert.IsTrue(Joined(DialogHistoryItems('masks')) = '*.pas',
      'Del removes the highlighted entry from the store: ' + Joined(DialogHistoryItems('masks')));
    Key(Host, vkEscape);

    // Typing still edits the field; OK records it on top.
    Host.SetInputValue('name', '*.dpr');
    Key(Host, vkReturn);
    Assert.IsTrue(not Host.Visible and (GLastCmd = 'ok'), 'Enter in the field accepts');
    Assert.IsTrue(Joined(DialogHistoryItems('masks')) = '*.dpr|*.pas', 'OK records the field on top');

    // Cancel records nothing.
    OpenSelectMask(Host, '*.zzz');
    Key(Host, vkEscape);
    Assert.IsTrue(not Host.Visible, 'Esc cancels the dialog');
    Assert.IsTrue(Joined(DialogHistoryItems('masks')) = '*.dpr|*.pas', 'Cancel records nothing');

    // With no history the list holds only the mask groups; Esc closes it and
    // Enter in the field still accepts.
    if TFile.Exists(APath) then
      TFile.Delete(APath);
    DialogHistoryUseFile(APath);
    OpenSelectMask(Host, 'x');
    Key(Host, vkDown, [ssCtrl]);
    Key(Host, vkEscape);
    Assert.IsTrue(Host.Visible and (Host.GetInputValue('name') = 'x'),
      'Esc closes the list and keeps the text');
    Key(Host, vkReturn);
    Assert.IsTrue(not Host.Visible and (GLastCmd = 'ok'),
      'empty history: Enter still accepts');
  finally
    Host.Free;
  end;

  // The key survives the JSON round trip (dialogs opened via OpenJson).
  Decl := BuildSelectMaskDialog('Select', 'Mask:', '*.*', False);
  Json := DeclarationToJson(Decl);
  Assert.IsTrue(Pos('"history":"masks"', Json) > 0, 'DeclarationToJson writes history');
  Assert.IsTrue(TryParseDialogJson(Json, Decl) and
    (Decl.Controls[FindControlById(Decl, 'name')].History = 'masks'), 'and parses it back');
end;

var
  Path: string;

{ TTestDialogHistory }

procedure TTestDialogHistory.SetupFixture;
begin
  Path := TPath.Combine(TPath.GetTempPath, 'mtn2-dialoghistory-test.json');
  if TFile.Exists(Path) then
    TFile.Delete(Path);
end;

procedure TTestDialogHistory.TearDownFixture;
begin
  if TFile.Exists(Path) then
    TFile.Delete(Path);
end;

procedure TTestDialogHistory.RenameHistoryKeepsNewestSpellingOnLoad;
var
  TempFile, Data: string;
  I: Integer;
begin
  TempFile := TPath.GetTempFileName;
  try
    Data := '{"Rename":["  Report.txt  ","","  ",';
{$IFDEF MSWINDOWS}
    Data := Data + '" . . ","report.txt. . ","  Notes A.B... ",';
{$ELSE}
    Data := Data + '"  Notes A.B  ",';
{$ENDIF}
    for I := 1 to cDialogHistoryMax do
      Data := Data + '"REPORT.TXT",';
    Data := Data + '".config"],"masks":["*.","*."]}';
    TFile.WriteAllText(TempFile, Data, TEncoding.UTF8);
    DialogHistoryUseFile(TempFile);
    Assert.AreEqual('Report.txt|Notes A.B|.config', Joined(DialogHistoryItems('rename')));
    Assert.AreEqual('*.|*.', Joined(DialogHistoryItems('masks')));
  finally
    DialogHistoryUseFile(Path);
    TFile.Delete(TempFile);
  end;
end;

procedure TTestDialogHistory.RenameOffersPreviousNames;
var
  Host: TDialogHost;
  Ops: TFileOpDialogController;
  GetItem: TFileOpTryGetItem;
begin
  DialogHistoryUseFile(Path);
  GetItem := function(out AName, AUri, ATargetUri: string; out AIsParent: Boolean): Boolean
    begin
      AName := 'report.txt';
      AUri := 'file:///report.txt';
      ATargetUri := '';
      AIsParent := False;
      Result := True;
    end;
  Host := TDialogHost.Create(nil);
  try
    Ops := TFileOpDialogController.Create(Host, nil, nil, nil, nil, nil,
      nil, nil, nil, nil, nil, GetItem, nil, nil, nil, nil, nil, nil, nil, nil);
    try
      Ops.BeginRename;
{$IFDEF MSWINDOWS}
      Host.SetInputValue('name', '  summary.txt. .  ');
{$ELSE}
      Host.SetInputValue('name', '  summary.txt  ');
{$ENDIF}
      Key(Host, vkReturn);
      Host.Close;
{$IFDEF MSWINDOWS}
      DialogHistoryAdd('rename', ' . . ');
      Assert.AreEqual('summary.txt', Joined(DialogHistoryItems('rename')));
      DialogHistoryAdd('rename', 'summary.txt...');
      DialogHistoryUseFile(Path);
{$ENDIF}
      Assert.AreEqual('summary.txt', Joined(DialogHistoryItems('rename')));
      Ops.BeginRename;
      Assert.AreEqual('report.txt', Host.GetInputValue('name'));
      Key(Host, vkDown, [ssCtrl]);
      Assert.IsTrue(Host.DropDownOpen);
      Key(Host, vkReturn);
      Assert.IsTrue(Host.Visible);
      Assert.AreEqual('summary.txt', Host.GetInputValue('name'));
      Host.SetInputValue('name', 'draft.txt');
      Key(Host, vkEscape);
      Assert.AreEqual('summary.txt', Joined(DialogHistoryItems('rename')));
    finally
      Ops.Free;
    end;
  finally
    Host.Free;
  end;
end;

procedure TTestDialogHistory.CreationDialogsChooseInitialNames;
var
  Host: TDialogHost;
  Ops: TFileOpDialogController;
  Cursor: string;
  GetItem: TFileOpTryGetItem;

  procedure CheckNames(Mode: TCreateNameMode; const FolderName, FileName: string);
  begin
    Ops.BeginMkDir(Mode);
    Assert.AreEqual(FolderName, Host.GetInputValue('name'), 'F7');
    Host.Close;
    Ops.BeginNewFile(Mode);
    Assert.AreEqual(FileName, Host.GetInputValue('name'), 'Shift+F4');
    Host.Close;
  end;

begin
  DialogHistoryUseFile(Path);
  Cursor := 'report.txt';
  GetItem := function(out AName, AUri, ATargetUri: string; out AIsParent: Boolean): Boolean
    begin
      AName := Cursor;
      AIsParent := Cursor = '..';
      Result := Cursor <> '';
    end;
  Host := TDialogHost.Create(nil);
  try
    Ops := TFileOpDialogController.Create(Host, nil, nil, nil, nil, nil,
      nil, nil, nil, nil, nil, GetItem, nil, nil, nil, nil, nil, nil, nil, nil);
    try
      CheckNames(cnHistory, '', '');
      DialogHistoryAdd('mkdir', 'older');
      DialogHistoryAdd('mkdir', 'reports');
      DialogHistoryAdd('newfile', 'notes.txt');
      CheckNames(cnHistory, 'reports', 'notes.txt');
      CheckNames(cnEmpty, '', '');
      CheckNames(cnStandard, 'New folder', 'new.txt');
      CheckNames(cnCursor, Cursor, Cursor);
      Cursor := '..';
      CheckNames(cnCursor, '', '');
      Cursor := '';
      CheckNames(cnCursor, '', '');
    finally
      Ops.Free;
    end;
  finally
    Host.Free;
  end;
end;

procedure TTestDialogHistory.TabSuggestionsLeaveDefaultAndHistoryIntact;
var
  Host: TDialogHost;
begin
  DialogHistoryUseFile(Path);
  DialogHistoryAdd('copydest', 'recent');
  Host := TDialogHost.Create(nil);
  try
    Host.OnDestinations :=
      function: TArray<string>
      begin
        Result := ['opposite', 'workspace'];
      end;
    Host.Open(BuildCopyMoveDialog('Copy', 'To', 'default'), nil);
    Assert.AreEqual('default', Host.GetInputValue('job_dest'));
    Key(Host, vkDown, [ssCtrl]);
    Assert.IsTrue(Host.DropDownOpen);
    Key(Host, vkDelete);
    Key(Host, vkDown);
    Key(Host, vkReturn);
    Assert.AreEqual('workspace', Host.GetInputValue('job_dest'));
    Assert.AreEqual('recent', Joined(DialogHistoryItems('copydest')));
  finally
    Host.Free;
    DialogHistoryRemove('copydest', 'recent');
  end;
end;

procedure TTestDialogHistory.CopyTargetsKeepPathCaseAndTabOrder;
var
  Items: TArray<string>;
  Count: Integer;
begin
  Items := MergeDestinations(['a', 'a' + PathDelim, 'sftp://server/Docs'],
    ['a', 'sftp://server/docs', 'b'], Count);
  Assert.AreEqual(2, Count);
  Assert.AreEqual(4, Integer(Length(Items)));
  Assert.AreEqual('a', Items[0]);
  Assert.AreEqual('sftp://server/docs', Items[2]);
  Assert.AreEqual('b', Items[3]);
  Items := MergeDestinations(['Docs', 'docs'], nil, Count);
  {$IFDEF MSWINDOWS}
  Assert.AreEqual(1, Integer(Length(Items)));
  {$ELSE}
  Assert.AreEqual(2, Integer(Length(Items)));
  {$ENDIF}
end;

procedure TTestDialogHistory.TestStore;
begin
  TestDialogHistory.TestStore(Path);
end;

procedure TTestDialogHistory.TestHost;
begin
  TestDialogHistory.TestHost(Path);
end;

procedure TTestDialogHistory.TestMaskFieldListOffersGroupsAndEditor;
var
  Host: TDialogHost;
  Idx: Integer;
  Items: TArray<string>;
  Fired: Boolean;
begin
  if TFile.Exists(Path) then
    TFile.Delete(Path);
  DialogHistoryUseFile(Path);
  DialogHistoryAdd('masks', '*.log');
  Host := TDialogHost.Create(nil);
  try
    Idx := OpenSelectMask(Host, 'x');
    // No editor wired: history, then the groups, no editor row.
    Key(Host, vkDown, [ssCtrl]);
    Items := Host.GetControl(Idx).Items;
    Assert.AreEqual('*.log', Items[0], 'history comes first');
    Assert.IsTrue(Joined(Items).Contains('@Video'), 'groups are listed as @Name');
    Assert.IsFalse(Items[High(Items)].EndsWith('...'), 'no editor row without a handler');
    Key(Host, vkDown);
    Key(Host, vkReturn);
    Assert.IsTrue(Host.GetInputValue('name').StartsWith('@'), 'a group row puts @Name in the field');
    // Del on a group row leaves the history alone.
    Key(Host, vkDown, [ssCtrl]);
    Key(Host, vkDown);
    Key(Host, vkDelete);
    Key(Host, vkEscape);
    Assert.AreEqual('*.log', Joined(DialogHistoryItems('masks')), 'a group row is not history');

    Fired := False;
    Host.OnEditMaskGroups :=
      procedure
      begin
        Fired := True;
      end;
    Host.Close;
    Idx := OpenSelectMask(Host, 'x');
    Key(Host, vkDown, [ssCtrl]);
    Items := Host.GetControl(Idx).Items;
    Assert.IsTrue(Items[High(Items)].EndsWith('...'), 'last row opens the groups editor');
    Key(Host, vkEnd);
    Key(Host, vkReturn);
    Assert.IsTrue(Fired, 'picking the editor row calls the handler');
    Assert.AreEqual('x', Host.GetInputValue('name'), 'the field keeps its text');
    Assert.AreEqual('*.log', Joined(DialogHistoryItems('masks')), 'the editor row is not history');

    // The owner can hide the row.
    Host.OnMaskGroupsAvailable :=
      function: Boolean
      begin
        Result := False;
      end;
    Key(Host, vkDown, [ssCtrl]);
    Items := Host.GetControl(Idx).Items;
    Assert.IsFalse(Items[High(Items)].EndsWith('...'), 'row hidden when unavailable');
    Key(Host, vkEscape);
  finally
    Host.Free;
  end;
end;

procedure TTestDialogHistory.TestPushedDialogComesBack;
var
  Host: TDialogHost;
  Tag: Integer;
begin
  Host := TDialogHost.Create(nil);
  try
    OpenSelectMask(Host, 'abc');
    Host.PushDialog(7);
    OpenSelectMask(Host, 'zzz');
    Assert.AreEqual('zzz', Host.GetInputValue('name'));
    Assert.IsTrue(Host.PopDialog(Tag), 'the pushed dialog returns');
    Assert.AreEqual(7, Tag);
    Assert.IsTrue(Host.Visible);
    Assert.AreEqual('abc', Host.GetInputValue('name'), 'with its field text');
    Assert.IsFalse(Host.PopDialog(Tag), 'nothing more to bring back');
    // Close forgets what was pushed.
    Host.PushDialog(1);
    Host.Close;
    OpenSelectMask(Host, 'q');
    Assert.IsFalse(Host.PopDialog(Tag), 'Close drops the pushed dialog');
  finally
    Host.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDialogHistory);

end.

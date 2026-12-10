unit TestDialogCaptionFit;

{ FitDialogCaptions / TDialogHost.Open: a caption set after the dialog was
  loaded (Build* naming a button after the operation) grows its control,
  pushes only the controls after it in the same row (a field keeps its right
  edge), widens the dialog only when a row still overflows, and leaves a
  dialog whose captions fit untouched. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDialogCaptionFit = class
  public
    [Test] procedure TestCopyButton;
    [Test] procedure TestCheckboxPushesField;
    [Test] procedure TestPushedFieldsKeepOneColumn;
    [Test] procedure TestFittingDialogUnchanged;
    [Test] procedure TestSingleFieldDialogsKeepResourceLayouts;
    [Test] procedure TestHotkeyFieldKeepsOneCellBeforeFrame;
    [Test] procedure TestNoResourceOverflows;
    [Test] procedure TestConsoleProfileCheckboxesFit;
    [Test] procedure TestConsoleProfileBindsSettings;
    [Test] procedure TestTerminalProfileKeepsSelectionAndAccents;
    [Test] procedure TestEnvironmentPickerHasItsOwnLayout;
    [Test] procedure TestDeleteNameFitsLongFilename;
    [Test] procedure TestLongDropDownItemEndsInEllipsis;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils,
  uDialogTypes, uDialogBuilders, uDialogJson, uDialogResources, uDialogLocaleLayout, uDialogHost, uStrings,
  System.UITypes, uTerminalTypes;

procedure TTestDialogCaptionFit.TestSingleFieldDialogsKeepResourceLayouts;
var
  Expected: TDialogDeclaration;
begin
  RequireDialogResource(cResDialogGotoLine, Expected);
  DialogSetInputValue(Expected, 'line', '37');
  Assert.AreEqual(DeclarationToJson(Expected), DeclarationToJson(BuildGotoLineDialog(37)));

  RequireDialogResource(cResDialogThemeName, Expected);
  DialogSetInputValue(Expected, 'name', 'Night');
  DialogSetLabelText(Expected, 'status', 'A theme with this name already exists.');
  Assert.AreEqual(DeclarationToJson(Expected),
    DeclarationToJson(BuildThemeNameDialog('Night', 'A theme with this name already exists.')));

  RequireDialogResource(cResDialogSettingsFile, Expected);
  DialogSetTitle(Expected, 'Import settings');
  DialogSetLabelText(Expected, 'prompt', 'Read settings from:');
  DialogSetInputValue(Expected, 'name', 'settings.json');
  Assert.AreEqual(DeclarationToJson(Expected),
    DeclarationToJson(BuildSettingsFileDialog('Import settings', 'Read settings from:', 'settings.json')));
end;

function Ctl(const AKind: TDialogControlKind; const AId, AText: string;
  ACol, ARow, AW: Integer): TDialogControl;
begin
  Result := Default(TDialogControl);
  Result.Kind := AKind;
  Result.Id := AId;
  Result.Text := AText;
  Result.Col := ACol;
  Result.Row := ARow;
  Result.BoxW := AW;
  Result.BoxH := 1;
end;

function FindControl(const D: TDialogDeclaration; const AId: string): Integer;
begin
  for Result := 0 to High(D.Controls) do
    if SameText(D.Controls[Result].Id, AId) then
      Exit;
  Result := -1;
end;

procedure TTestDialogCaptionFit.TestHotkeyFieldKeepsOneCellBeforeFrame;
var
  D: TDialogDeclaration;
  I: Integer;
  Locale, SavedLocale: string;
begin
  SavedLocale := CurrentLocale;
  try
    for Locale in TArray<string>.Create('en', 'ru') do
    begin
      SetLocale(Locale);
      D := BuildKeymapEditDialog('Open a document', 'F3', '');
      FitDialogCaptions(D);
      I := FindControl(D, 'km_keys');
      Assert.IsTrue(I >= 0);
      Assert.AreEqual(1, D.Width - 2 - D.Controls[I].Col - D.Controls[I].BoxW, Locale);
    end;
  finally
    SetLocale(SavedLocale);
  end;
end;

procedure AssertButtonsApart(const D: TDialogDeclaration);
var
  I, J: Integer;
  A, B: TDialogControl;
begin
  for I := 0 to High(D.Controls) do
    for J := 0 to High(D.Controls) do
    begin
      A := D.Controls[I];
      B := D.Controls[J];
      if (I = J) or (A.Kind <> dckButton) or (B.Kind <> dckButton) or
         (A.Row <> B.Row) or (B.Col < A.Col) then
        Continue;
      // B starts after A's face and its shadow cell.
      Assert.IsTrue(B.Col >= A.Col + A.BoxW + 1,
        Format('%s (col %d, w %d) runs into %s (col %d)', [A.Id, A.Col, A.BoxW, B.Id, B.Col]));
    end;
end;

procedure TTestDialogCaptionFit.TestCopyButton;
var
  D: TDialogDeclaration;
  Host: TDialogHost;
  Ok: Integer;
begin
  // The copy dialog names its OK button after the operation.
  D := BuildCopyMoveDialog('Копирование', 'Копирование «README.md» в:', 'D:\x\');
  Ok := FindControl(D, cDlgCmdOk);
  Assert.IsTrue(Ok >= 0, 'ok button');
  Assert.IsTrue(D.Controls[Ok].BoxW < Length('Копирование') + 4,
    'precondition: the resource box is narrower than the caption');

  Host := TDialogHost.Create(nil);
  try
    Host.Open(D, nil);
    Assert.IsTrue(Host.GetControl(Ok).BoxW >= Length('Копирование') + 4,
      'Open fits the caption: ' + IntToStr(Host.GetControl(Ok).BoxW));
  finally
    Host.Free;
  end;

  FitDialogCaptions(D);
  Assert.IsTrue(D.Controls[Ok].BoxW = Length('Копирование') + 4, 'button is caption + brackets');
  AssertButtonsApart(D);
  Assert.IsTrue(D.Width = 76, 'the row still fits: dialog width unchanged, got ' + IntToStr(D.Width));
end;

procedure TTestDialogCaptionFit.TestPushedFieldsKeepOneColumn;
var
  D: TDialogDeclaration;
begin
  // The checkbox of row 0 grows and pushes its mask; the field of row 2
  // started in the mask's column and must follow it.
  D := Default(TDialogDeclaration);
  D.Version := '2.0';
  D.Width := 76;
  D.Height := 6;
  D.Controls := [
    Ctl(dckCheckbox, 'filter', 'Mask to exclude from the list:', 1, 0, 16),
    Ctl(dckInput, 'mask', '', 18, 0, 55),
    Ctl(dckLabel, 'other', 'Label', 1, 2, 10),
    Ctl(dckInput, 'other_in', '', 18, 2, 30),
    Ctl(dckButton, 'ok', 'OK', 18, 4, 8)];
  FitDialogCaptions(D);
  Assert.IsTrue(D.Controls[1].Col > 18, 'the mask was pushed');
  Assert.AreEqual(D.Controls[1].Col, D.Controls[3].Col, 'the field of another row follows it');
  Assert.AreEqual(D.Controls[1].Col, D.Controls[4].Col, 'and so does a button that started there');
end;

procedure TTestDialogCaptionFit.TestCheckboxPushesField;
var
  D: TDialogDeclaration;
begin
  D := Default(TDialogDeclaration);
  D.Version := '2.0';
  D.Width := 76;
  D.Height := 6;
  D.Controls := [
    Ctl(dckCheckbox, 'filter', 'Маска исключения:', 1, 0, 16),
    Ctl(dckInput, 'mask', '', 18, 0, 55),
    Ctl(dckLabel, 'rule', StringOfChar(#$2500, 74), 0, 1, 74),
    Ctl(dckLabel, 'other', 'Label', 1, 2, 10),
    Ctl(dckInput, 'other_in', '', 12, 2, 20)];
  FitDialogCaptions(D);
  Assert.IsTrue(D.Controls[0].BoxW = Length('Маска исключения:') + 4, 'checkbox grows to its caption');
  Assert.IsTrue(D.Controls[1].Col = 1 + D.Controls[0].BoxW + 1, 'field starts one cell after it');
  Assert.IsTrue(D.Controls[1].Col + D.Controls[1].BoxW = 18 + 55, 'field keeps its right edge');
  Assert.IsTrue((D.Controls[3].Col = 1) and (D.Controls[4].Col = 12) and (D.Controls[4].BoxW = 20),
    'other rows keep their columns');
  Assert.IsTrue(D.Width = 76, 'full-width rule does not widen the dialog');
end;

procedure TTestDialogCaptionFit.TestFittingDialogUnchanged;
var
  D, Before: TDialogDeclaration;
  I: Integer;
begin
  D := BuildCopyMoveDialog('Copy', 'Copy "README.md" to:', 'D:\x\');
  Before := D;
  Before.Controls := Copy(D.Controls);
  Assert.IsFalse(DialogCaptionsOverflow(D), 'English copy dialog fits');
  FitDialogCaptions(D);
  Assert.IsTrue(D.Width = Before.Width, 'width unchanged');
  for I := 0 to High(D.Controls) do
    Assert.IsTrue((D.Controls[I].Col = Before.Controls[I].Col) and
      (D.Controls[I].BoxW = Before.Controls[I].BoxW), 'control unchanged: ' + D.Controls[I].Id);
end;

// The English dialogs\*.json must fit their own captions; Open fixes an
// overflow at run time, but the authored layout should not need it.
procedure TTestDialogCaptionFit.TestConsoleProfileCheckboxesFit;
var
  D: TDialogDeclaration;
  I: Integer;
begin
  SetLocale('ru');
  try
    D := BuildConsoleProfileDialog(['cmd'], 0, False, True);
    Assert.IsFalse(DialogCaptionsOverflow(D), 'the translated checkbox captions fit their boxes');
    Assert.AreEqual('Фоновая консоль', D.Title, 'the title is translated');
    for I := 0 to High(D.Controls) do
      case D.Controls[I].Kind of
        dckCheckbox:
          Assert.IsTrue(D.Controls[I].Col + D.Controls[I].BoxW <= D.Width - 3,
            'a clear cell before the frame: ' + D.Controls[I].Id);
        dckList:
          Assert.AreEqual(D.Width - 3, D.Controls[I].Col + D.Controls[I].BoxW,
            'the list stretches with the dialog');
      end;
  finally
    SetLocale('');
  end;
end;

procedure TTestDialogCaptionFit.TestConsoleProfileBindsSettings;
var
  D: TDialogDeclaration;
  Profiles: TDialogControl;
begin
  D := BuildConsoleProfileDialog(['Command Prompt', 'PowerShell'], 1, True, False, True);
  Profiles := D.Controls[FindControl(D, 'profiles')];
  Assert.AreEqual('PowerShell', Profiles.Items[Profiles.SelectedIndex]);
  Assert.IsTrue(D.Controls[FindControl(D, 'start_on_launch')].Checked);
  Assert.IsFalse(D.Controls[FindControl(D, 'cwd_to_panels')].Checked);
  Assert.IsTrue(D.Controls[FindControl(D, 'programs_in_terminal')].Checked);
end;

procedure TTestDialogCaptionFit.TestTerminalProfileKeepsSelectionAndAccents;
var
  D: TDialogDeclaration;
  Profiles: TDialogControl;
  Accent: TListAccent;
begin
  Accent.Item := 1;
  Accent.Col := 4;
  Accent.Len := 2;
  D := BuildTerminalProfileDialog(['Command Prompt', 'PowerShell'], 1, [Accent]);
  Profiles := D.Controls[FindControl(D, 'profiles')];
  Assert.AreEqual('PowerShell', Profiles.Items[Profiles.SelectedIndex]);
  Assert.AreEqual<NativeInt>(1, Length(Profiles.ItemAccents));
  Assert.AreEqual(Accent.Item, Profiles.ItemAccents[0].Item);
  Assert.AreEqual(Accent.Col, Profiles.ItemAccents[0].Col);
  Assert.AreEqual(Accent.Len, Profiles.ItemAccents[0].Len);
  Assert.IsTrue(FindControl(D, 'hint_copy') >= 0);
  Assert.IsTrue(FindControl(D, 'hint_keys') >= 0);
end;

procedure TTestDialogCaptionFit.TestEnvironmentPickerHasItsOwnLayout;
var
  D: TDialogDeclaration;
  Profiles: TDialogControl;
begin
  D := BuildTerminalEnvDialog(['(none)', 'Development'], 1);
  Profiles := D.Controls[FindControl(D, 'profiles')];
  Assert.AreEqual('Development', Profiles.Items[Profiles.SelectedIndex]);
  Assert.AreEqual<Integer>(18, D.Height);
  Assert.AreEqual(-1, FindControl(D, 'hint_copy'));
  Assert.AreEqual(-1, FindControl(D, 'start_on_launch'));
end;

procedure TTestDialogCaptionFit.TestDeleteNameFitsLongFilename;
var
  ShortDecl, LongDecl: TDialogDeclaration;
  NameLabel, Button, ShortButton: TDialogControl;
  First, Last, Expected: string;
begin
  First := StringOfChar('a', 43);
  Last := StringOfChar('z', 39) + '.txt';
  Expected := First + '...' + Last;
  ShortDecl := BuildDeleteNameDialog('Delete', 'Delete file', 'report.txt',
    'This operation cannot be undone.', 'Delete');
  LongDecl := BuildDeleteNameDialog('Delete', 'Delete file',
    First + StringOfChar('b', 10) + Last, 'This operation cannot be undone.',
    'Delete permanently', True);

  NameLabel := LongDecl.Controls[FindControl(LongDecl, 'name')];
  Assert.AreEqual(Expected, NameLabel.Text);
  Assert.IsTrue(NameLabel.Accent);
  Assert.AreEqual<Integer>(Length(Expected) + 4, LongDecl.Width);
  Assert.AreEqual<Integer>(Length(Expected), NameLabel.BoxW);
  Assert.AreEqual(1, NameLabel.Col);
  Assert.AreEqual<Integer>(ShortDecl.Height, LongDecl.Height);
  Assert.IsTrue(LongDecl.IsWarning);
  Assert.IsFalse(ShortDecl.IsWarning);

  Button := LongDecl.Controls[FindControl(LongDecl, 'ok')];
  ShortButton := ShortDecl.Controls[FindControl(ShortDecl, 'ok')];
  Assert.AreEqual('Delete permanently', Button.Text);
  Assert.IsTrue(Button.IsDefault);
  Assert.AreEqual(ShortButton.Row, Button.Row);
  Assert.AreEqual(ShortButton.Col + (LongDecl.Width - ShortDecl.Width) div 2,
    Button.Col);
  Assert.IsTrue(LongDecl.Controls[FindControl(LongDecl, 'cancel')].IsCancel);
end;

procedure TTestDialogCaptionFit.TestLongDropDownItemEndsInEllipsis;
const
  cDecl = '{"type":"dialog","version":"2.0","title":"t","width":30,"height":6,"children":[' +
    '{"type":"dropdown","id":"d","selected":0,"items":["abcdefghijklmnopqrstuvwxyz","ab"],"col":1,"row":1,"width":12,"height":1}]}';
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  X, Y: Integer;
  Text: string;
begin
  Host := TDialogHost.Create(nil);
  try
    Assert.IsTrue(Host.OpenJson(cDecl, nil), 'opens');
    AllocTerminalGrid(Grid, 60, 12);
    ClearTerminalGrid(Grid, TAlphaColorRec.White, TAlphaColorRec.Navy, ' ');
    Host.Draw(Grid, 60, 12);
    Text := '';
    for Y := 0 to High(Grid) do
    begin
      for X := 0 to High(Grid[Y]) do
        Text := Text + Grid[Y][X].CharValue;
      Text := Text + #10;
    end;
    Assert.IsTrue(Pos('abcdefghij' + WideChar($2026), Text) > 0, 'cut text ends in an ellipsis before the arrow');
    Assert.IsTrue(Pos('abcdefghijk', Text) = 0, 'no more than fits');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogCaptionFit.TestNoResourceOverflows;
var
  F, Bad: string;
  D: TDialogDeclaration;
  N: Integer;
begin
  Bad := '';
  N := 0;
  // Runner working dir is src\tests\dialogs.
  for F in TDirectory.GetFiles(TPath.GetFullPath('../../dialogs'), '*.json',
    TSearchOption.soAllDirectories) do
    if TryParseDialogJson(TFile.ReadAllText(F, TEncoding.UTF8), D) then
    begin
      Inc(N);
      if DialogCaptionsOverflow(D) then
        Bad := Bad + ' ' + TPath.GetFileName(F);
    end;
  Assert.IsTrue(N > 20, 'dialog resources found: ' + IntToStr(N));
  Assert.IsTrue(Bad = '', 'captions overflow their box in:' + Bad);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDialogCaptionFit);
end.

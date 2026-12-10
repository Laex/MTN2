unit TestPluginUi;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestPluginUi = class
  public
    [Test] procedure TestNoHostShowsNothing;
    [Test] procedure TestInvalidDeclarationIsRefused;
    [Test] procedure TestCheckboxSettingsBuildsOptionsAndButtons;
    [Test] procedure TestInvalidCheckboxSettingsAreRefused;
    [Test] procedure TestStandardConfirmationKeepsDetailsAndCancellation;
    [Test] procedure TestStandardConfirmationCanDefaultToCancel;
    [Test] procedure TestStandardConfirmationKeepsBlankLeadingLine;
    [Test] procedure TestStandardConfirmationAcceptsAnEmptyLineArray;
    [Test] procedure TestStandardTextInputPreservesFieldAndPromptRows;
    [Test] procedure TestStandardTextInputRejectsReservedFieldId;
    [Test] procedure TestStandardTextInputPlacesDetailBelowField;
    [Test] procedure TestCompactTextInputKeepsNarrowField;
    [Test] procedure TestStandardResultListPreservesRowsAndActions;
    [Test] procedure TestStandardResultListRejectsInvalidItems;
    [Test] procedure TestStandardMessageHasOneDismissButton;
    [Test] procedure TestStandardMessageKeepsCompactRowsAndDismissal;
    [Test] procedure TestStandardListChoiceKeepsSelectionAndCommands;
    [Test] procedure TestStandardListChoiceSizesItsList;
    [Test] procedure TestStandardSecretInputMasksAndStartsEmpty;
    [Test] procedure TestStandardSecretInputOffersUncheckedSaveOnRequest;
    [Test] procedure TestStandardFingerprintConfirmationDefaultsToCancel;
    [Test] procedure TestStandardCertificateConfirmationPreservesLayoutAndDefault;
    [Test] procedure TestStandardHotkeyInputCapturesOneChord;
    [Test] procedure TestStandardDropDownChoiceUsesInitialSelection;
    [Test] procedure TestStandardInputFormKeepsHistoryAndStatus;
    [Test] procedure TestStandardInputFormRejectsDuplicateFields;
    [Test] procedure TestAnswerReachesThePluginOnce;
    [Test] procedure TestHostThatCannotShowReportsFailure;
    [Test] procedure TestUnloadedPluginGetsNoAnswer;
    [Test] procedure TestFaultyCallbackIsContained;
    [Test] procedure TestDialogLoadsFromPluginFolderByName;
    [Test] procedure TestLongLabelWidensAndAlignsPluginDialog;
    [Test] procedure TestProtocolOneDialogKeepsAuthoredLayout;
    [Test] procedure TestDialogCarriesThePluginHelpPage;
  end;

implementation

uses
  System.SysUtils, System.IOUtils,
  uDialogTypes, uDialogJson,
  uPluginUi;

const
  cDialogJson =
    '{"type":"dialog","title":"Ask","children":[' +
    '{"type":"input","id":"name","value":"x"},' +
    '{"type":"button","id":"ok","text":"OK","default":true}]}';

  cWideJson =
    '{"version":"2.0","type":"dialog","title":"Ask","width":40,"height":8,"children":[' +
    '{"type":"label","id":"lbl_a","text":"A rather long caption:","col":1,"row":0,"width":8},' +
    '{"type":"input","id":"a","value":"","col":10,"row":0,"width":27},' +
    '{"type":"label","id":"lbl_b","text":"Size:","col":1,"row":1,"width":8},' +
    '{"type":"input","id":"b","value":"","col":10,"row":1,"width":27}]}';
  cV1Json =
    '{"type":"dialog","title":"Ask","width":40,"height":8,"children":[' +
    '{"type":"label","id":"lbl_a","text":"A rather long caption:","col":1,"row":0,"width":8},' +
    '{"type":"input","id":"a","value":"","col":10,"row":0,"width":27}]}';

var
  GPending: TProc<string, string>;
  GShown: Integer;
  GTitle: string;
  GShownDecl: TDialogDeclaration;

function ColOf(const ADecl: TDialogDeclaration; const AId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(ADecl.Controls) do
    if ADecl.Controls[I].Id = AId then
      Exit(ADecl.Controls[I].Col);
  Result := -1;
end;

procedure InstallHost(ACanShow: Boolean);
begin
  GPending := nil;
  GShown := 0;
  GTitle := '';
  SetPluginDialogHost(
    function(const ADecl: TDialogDeclaration; const AOnCommand: TProc<string, string>): Boolean
    begin
      Result := ACanShow;
      if Result then
      begin
        Inc(GShown);
        GTitle := ADecl.Title;
        GShownDecl := ADecl;
        GPending := AOnCommand;
      end;
    end);
end;

procedure TestNoHostShowsNothing;
begin
  SetPluginDialogHost(nil);
  Assert.IsTrue(not PluginShowDialog('t.ui', cDialogJson,
    procedure(const AControlId, AValuesJson: string) begin end), 'no host window');
end;

procedure TestInvalidDeclarationIsRefused;
var
  Cb: TPluginDialogCallback;
begin
  InstallHost(True);
  try
    Cb := procedure(const AControlId, AValuesJson: string) begin end;
    Assert.IsTrue(not PluginShowDialog('t.ui', '', Cb), 'empty JSON');
    Assert.IsTrue(not PluginShowDialog('t.ui', 'not json', Cb), 'invalid JSON');
    Assert.IsTrue(not PluginShowDialog('', cDialogJson, Cb), 'no plugin id');
    Assert.IsTrue(not PluginShowDialog('t.ui', cDialogJson, nil), 'no callback');
    Assert.IsTrue(not PluginShowDialog('t.ui', StringOfChar(' ', 300000) + cDialogJson, Cb),
      'oversized declaration');
    Assert.IsTrue(GShown = 0, 'the host was never asked');
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TestAnswerReachesThePluginOnce;
var
  Calls: Integer;
  Id, Values: string;
begin
  Calls := 0;
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', cDialogJson,
      procedure(const AControlId, AValuesJson: string)
      begin
        Inc(Calls);
        Id := AControlId;
        Values := AValuesJson;
      end), 'dialog shown');
    Assert.IsTrue(GTitle = 'Ask', 'the host got the parsed declaration');
    Assert.IsTrue(Calls = 0, 'no answer before the user acts');
    GPending('ok', '{"name":"x"}');
    Assert.IsTrue((Calls = 1) and (Id = 'ok') and (Values = '{"name":"x"}'),
      'control id and values come back');
    GPending('ok', '{"name":"y"}');
    Assert.IsTrue(Calls = 1, 'one dialog, one answer');
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TestHostThatCannotShowReportsFailure;
begin
  InstallHost(False);
  try
    Assert.IsTrue(not PluginShowDialog('t.ui', cDialogJson,
      procedure(const AControlId, AValuesJson: string) begin end),
      'another dialog is open / not over the panels');
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TestUnloadedPluginGetsNoAnswer;
var
  Calls: Integer;
begin
  Calls := 0;
  InstallHost(True);
  try
    PluginShowDialog('t.gone', cDialogJson,
      procedure(const AControlId, AValuesJson: string) begin Inc(Calls); end);
    PluginShowDialog('t.stays', cDialogJson,
      procedure(const AControlId, AValuesJson: string) begin Inc(Calls, 10); end);
    PluginUiUnregister('T.GONE');
    GPending('ok', '{}');
    Assert.IsTrue(Calls = 10, 'only the plugin that is still loaded is called');
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TestFaultyCallbackIsContained;
begin
  InstallHost(True);
  try
    PluginShowDialog('t.ui', cDialogJson,
      procedure(const AControlId, AValuesJson: string)
      begin
        raise Exception.Create('plugin failure');
      end);
    GPending('ok', '{}');
    Assert.IsTrue(True, 'the host flow survives a callback that raises');
  finally
    SetPluginDialogHost(nil);
  end;
end;

{ TTestPluginUi }

procedure TTestPluginUi.TestNoHostShowsNothing;
begin
  TestPluginUi.TestNoHostShowsNothing;
end;

procedure TestDialogLoadsFromPluginFolderByName;
var
  Dir: string;
  Noop: TPluginDialogCallback;
begin
  Noop := procedure(const AControlId, AValuesJson: string) begin end;
  Dir := TPath.Combine(TPath.Combine(TPath.Combine(
    ExtractFilePath(ParamStr(0)), 'plugins'), 't.ui.file'), 'dialogs');
  TDirectory.CreateDirectory(Dir);
  InstallHost(True);
  try
    TFile.WriteAllText(TPath.Combine(Dir, 'ask.json'), cDialogJson, TEncoding.UTF8);
    Assert.IsTrue(PluginShowDialog('t.ui.file', 'ask', Noop), 'named file shown');
    Assert.AreEqual('Ask', GTitle);
    Assert.IsTrue(not PluginShowDialog('t.ui.file', 'missing', Noop), 'missing file');
    Assert.IsTrue(not PluginShowDialog('t.ui.file', '..sk', Noop), 'path escape refused');
    Assert.IsTrue(not PluginShowDialog('t.ui.other', 'ask', Noop),
      'another plugin cannot read the file');
  finally
    SetPluginDialogHost(nil);
    TDirectory.Delete(TPath.GetDirectoryName(Dir), True);
  end;
end;

procedure TestLongLabelWidensAndAlignsPluginDialog;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', cWideJson,
      procedure(const AControlId, AValuesJson: string) begin end), 'dialog shown');
    Assert.AreEqual(1 + Length('A rather long caption:') + 1, ColOf(GShownDecl, 'a'),
      'the field moved past the longer caption');
    Assert.AreEqual(ColOf(GShownDecl, 'a'), ColOf(GShownDecl, 'b'),
      'fields of one label column stay aligned');
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TestProtocolOneDialogKeepsAuthoredLayout;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', cV1Json,
      procedure(const AControlId, AValuesJson: string) begin end), 'dialog shown');
    Assert.AreEqual(10, ColOf(GShownDecl, 'a'), 'protocol 1 is shown as authored');
    Assert.AreEqual(40, GShownDecl.Width, 'width untouched');
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestLongLabelWidensAndAlignsPluginDialog;
begin
  TestPluginUi.TestLongLabelWidensAndAlignsPluginDialog;
end;

procedure TTestPluginUi.TestProtocolOneDialogKeepsAuthoredLayout;
begin
  TestPluginUi.TestProtocolOneDialogKeepsAuthoredLayout;
end;

procedure TestDialogCarriesThePluginHelpPage;
begin
  InstallHost(True);
  try
    SetPluginHelpResolver(
      function(APluginId: string): string
      begin
        if APluginId = 't.ui' then
          Result := 'C:\Plugins\t.ui\resource\en\help\help.md'
        else
          Result := '';
      end);
    Assert.IsTrue(PluginShowDialog('t.ui', cDialogJson,
      procedure(const AControlId, AValuesJson: string) begin end), 'dialog shown');
    Assert.AreEqual('C:\Plugins\t.ui\resource\en\help\help.md', GShownDecl.HelpTopic,
      'F1 opens the page of the plugin that owns the dialog');
    Assert.IsTrue(PluginShowDialog('other', cDialogJson,
      procedure(const AControlId, AValuesJson: string) begin end), 'dialog shown');
    Assert.AreEqual('', GShownDecl.HelpTopic, 'a plugin without a page has no topic');
  finally
    SetPluginHelpResolver(nil);
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestDialogCarriesThePluginHelpPage;
begin
  TestPluginUi.TestDialogCarriesThePluginHelpPage;
end;

procedure TTestPluginUi.TestCheckboxSettingsBuildsOptionsAndButtons;
const
  Request = '{"type":"standard-dialog","kind":"checkbox-settings","title":"Choices",' +
    '"description":"Select options","okText":"Apply","options":[' +
    '{"id":"first","text":"&First","checked":true},' +
    '{"id":"second","text":"&Second","checked":false},' +
    '{"id":"third","text":"&Third","checked":true}]}';
var
  Answer, Values: string;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string)
      begin
        Answer := AControlId;
        Values := AValuesJson;
      end));
    Assert.AreEqual('Choices', GShownDecl.Title);
    Assert.AreEqual<Integer>(12, GShownDecl.Height);
    Assert.AreEqual<Integer>(6, Length(GShownDecl.Controls));
    Assert.AreEqual('Select options', GShownDecl.Controls[0].Text);
    Assert.AreEqual('first', GShownDecl.Controls[1].Id);
    Assert.IsTrue(GShownDecl.Controls[1].Checked);
    Assert.AreEqual('second', GShownDecl.Controls[2].Id);
    Assert.IsFalse(GShownDecl.Controls[2].Checked);
    Assert.AreEqual('third', GShownDecl.Controls[3].Id);
    Assert.AreEqual(GShownDecl.Controls[1].Row + 2, GShownDecl.Controls[3].Row);
    Assert.AreEqual(8, GShownDecl.Controls[4].Row);
    Assert.AreEqual('Apply', GShownDecl.Controls[4].Text);
    Assert.IsTrue(GShownDecl.Controls[4].IsDefault);
    Assert.IsTrue(GShownDecl.Controls[5].IsCancel);
    GPending('ok', '{"first":false,"second":true,"third":true}');
    Assert.AreEqual('ok', Answer);
    Assert.AreEqual('{"first":false,"second":true,"third":true}', Values);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestInvalidCheckboxSettingsAreRefused;
const
  Prefix = '{"type":"standard-dialog","kind":"checkbox-settings","options":';
var
  Callback: TPluginDialogCallback;
begin
  InstallHost(True);
  try
    Callback := procedure(const AControlId, AValuesJson: string) begin end;
    Assert.IsFalse(PluginShowDialog('t.ui', Prefix + '[]}', Callback));
    Assert.IsFalse(PluginShowDialog('t.ui', Prefix +
      '[{"id":"flag","text":"One","checked":false},{"id":"FLAG","text":"Two","checked":true}]}',
      Callback), 'option identifiers are unique regardless of case');
    Assert.IsFalse(PluginShowDialog('t.ui', Prefix +
      '[{"id":"ok","text":"Conflicting option","checked":false}]}', Callback));
    Assert.IsFalse(PluginShowDialog('t.ui', Prefix +
      '[{"id":"value","text":"Option","checked":"true"}]}', Callback));
    Assert.IsFalse(PluginShowDialog('t.ui',
      '{"type":"standard-dialog","kind":"unknown","children":[{"type":"label","text":"x"}]}',
      Callback));
    Assert.AreEqual(0, GShown);
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardConfirmationKeepsDetailsAndCancellation;
const
  Request = '{"type":"standard-dialog","kind":"confirmation","title":"Delete macro",' +
    '"message":"Delete the macro?","detail":"The file will be removed.",' +
    '"okText":"Delete","cancelText":"Keep"}';
var
  Control: TDialogControl;
  Answer: string;
  HasDetail: Boolean;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin Answer := AControlId end));
    Assert.AreEqual('Delete macro', GShownDecl.Title);
    HasDetail := False;
    for Control in GShownDecl.Controls do
    begin
      if Control.Id = 'ok' then
      begin
        Assert.AreEqual('Delete', Control.Text);
        Assert.IsTrue(Control.IsDefault);
      end;
      if Control.Id = 'cancel' then
      begin
        Assert.AreEqual('Keep', Control.Text);
        Assert.IsTrue(Control.IsCancel);
      end;
      if (Control.Kind = dckLabel) and (Control.Text = 'The file will be removed.') then
        HasDetail := True;
    end;
    Assert.IsTrue(HasDetail);
    GPending('cancel', '{}');
    Assert.AreEqual('cancel', Answer);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardConfirmationKeepsBlankLeadingLine;
const
  Raw = '{"type":"dialog","version":"2.0","title":"Confirm","width":64,"height":8,"children":[' +
    '{"type":"label","col":2,"row":1,"width":58,"height":1},' +
    '{"type":"label","text":"Continue?","col":2,"row":2,"width":58,"height":1},' +
    '{"type":"button","id":"ok","text":"OK","default":true,"col":18,"row":4,"width":12,"height":1},' +
    '{"type":"button","id":"cancel","text":"Cancel","cancel":true,"col":33,"row":4,"width":12,"height":1}]}';
  Request = '{"type":"standard-dialog","kind":"confirmation","title":"Confirm",' +
    '"lines":["","Continue?"],"okText":"OK","cancelText":"Cancel"}';
var
  Expected, Answer: string;
  Callback: TPluginDialogCallback;
begin
  InstallHost(True);
  try
    Callback := procedure(const AControlId, AValuesJson: string) begin Answer := AControlId end;
    Assert.IsTrue(PluginShowDialog('t.ui', Raw, Callback));
    Expected := DeclarationToJson(GShownDecl);
    GPending('cancel', '{}');
    Assert.IsTrue(PluginShowDialog('t.ui', Request, Callback));
    Assert.AreEqual(Expected, DeclarationToJson(GShownDecl));
    GPending('ok', '{}');
    Assert.AreEqual('ok', Answer);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardConfirmationAcceptsAnEmptyLineArray;
const
  Request = '{"type":"standard-dialog","kind":"confirmation","lines":[]}';
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Assert.AreEqual(6, GShownDecl.Height);
    Assert.AreEqual<Integer>(2, Length(GShownDecl.Controls));
    Assert.AreEqual(2, GShownDecl.Controls[0].Row);
    Assert.IsTrue(GShownDecl.Controls[0].IsDefault);
    Assert.IsTrue(GShownDecl.Controls[1].IsCancel);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardConfirmationCanDefaultToCancel;
const
  Request = '{"type":"standard-dialog","kind":"confirmation","message":"Run this program?",' +
    '"detail":"Unused","details":["Program","Argument"],"cancelDefault":true}';
var
  Control: TDialogControl;
  Labels: string;
  FirstButton, DefaultButton: string;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Labels := '';
    FirstButton := '';
    DefaultButton := '';
    for Control in GShownDecl.Controls do
    begin
      if (Control.Kind = dckLabel) and (Control.Id <> 'message') then
        Labels := Labels + Control.Text + '|';
      if Control.Kind = dckButton then
      begin
        if FirstButton = '' then
          FirstButton := Control.Id;
        if Control.IsDefault then
          DefaultButton := DefaultButton + Control.Id;
      end;
    end;
    Assert.AreEqual('Program|Argument|', Labels);
    Assert.AreEqual('cancel', FirstButton);
    Assert.AreEqual('cancel', DefaultButton);
    GPending('cancel', '{}');
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardTextInputPreservesFieldAndPromptRows;
const
  Request = '{"type":"standard-dialog","kind":"text-input","title":"Open address",' +
    '"prompt":"Enter an address:\nUse a supported scheme.","id":"address","value":"ftp://",' +
    '"minFieldWidth":64,' +
    '"okText":"Open","cancelText":"Back"}';
var
  Control: TDialogControl;
  InputRow, DetailRow: Integer;
  Answer: string;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin Answer := AControlId end));
    Assert.AreEqual('Open address', GShownDecl.Title);
    InputRow := -1;
    DetailRow := -1;
    for Control in GShownDecl.Controls do
      case Control.Kind of
        dckLabel:
          if Control.Text = 'Use a supported scheme.' then
            DetailRow := Control.Row;
        dckInput:
          begin
            Assert.AreEqual('address', Control.Id);
            Assert.AreEqual('ftp://', Control.Edit.Text);
            Assert.IsTrue(Control.BoxW >= 64);
            Assert.IsTrue(Control.Col + Control.BoxW < GShownDecl.Width - 2);
            InputRow := Control.Row;
          end;
        dckButton:
          if Control.IsDefault then
            Assert.AreEqual('Open', Control.Text)
          else if Control.IsCancel then
            Assert.AreEqual('Back', Control.Text);
      end;
    Assert.AreEqual(1, DetailRow);
    Assert.AreEqual(DetailRow + 1, InputRow);
    GPending('cancel', '{}');
    Assert.AreEqual('cancel', Answer);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardTextInputRejectsReservedFieldId;
const
  Request = '{"type":"standard-dialog","kind":"text-input","id":"Cancel"}';
begin
  InstallHost(True);
  try
    Assert.IsFalse(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Assert.AreEqual(0, GShown);
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardResultListPreservesRowsAndActions;
const
  Request = '{"type":"standard-dialog","kind":"result-list","title":"Results",' +
    '"status":"Done","items":["a.zip","","b.zip"],"closeText":"Dismiss"';
var
  Answer: string;

  procedure CheckVariant(const AFields, AButtons, ACommand: string);
  var
    Control: TDialogControl;
    Buttons: string;
  begin
    Assert.IsTrue(PluginShowDialog('t.ui', Request + AFields + '}',
      procedure(const AControlId, AValuesJson: string) begin Answer := AControlId end));
    Assert.AreEqual('Results', GShownDecl.Title);
    Assert.AreEqual('Done', GShownDecl.Controls[0].Text);
    Control := GShownDecl.Controls[1];
    Assert.IsTrue(Control.Kind = dckList);
    Assert.AreEqual('lines', Control.Id);
    Assert.AreEqual(0, Control.SelectedIndex);
    Assert.AreEqual(14, Control.BoxH);
    Assert.AreEqual(3, Integer(Length(Control.Items)));
    Assert.AreEqual('a.zip', Control.Items[0]);
    Assert.AreEqual('', Control.Items[1]);
    Assert.AreEqual('b.zip', Control.Items[2]);
    Buttons := '';
    for Control in GShownDecl.Controls do
      if Control.Kind = dckButton then
      begin
        Buttons := Buttons + Control.Id + ' ';
        Assert.IsTrue(Control.IsDefault = (Control.Id = 'close'));
        Assert.IsTrue(Control.IsCancel = (Control.Id = 'close'));
        if Control.Id = 'close' then
          Assert.AreEqual('Dismiss', Control.Text);
      end;
    Assert.AreEqual(AButtons, Buttons);
    GPending(ACommand, '{}');
    Assert.AreEqual(ACommand, Answer);
  end;

begin
  InstallHost(True);
  try
    CheckVariant('', 'close ', 'close');
    CheckVariant(',"copyText":"&Copy"', 'copy close ', 'copy');
    CheckVariant(',"copyText":"&Copy","saveText":"&Save"', 'copy save close ', 'save');
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardResultListRejectsInvalidItems;
const
  Request = '{"type":"standard-dialog","kind":"result-list","items":[1]}';
begin
  InstallHost(True);
  try
    Assert.IsFalse(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Assert.AreEqual(0, GShown);
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardMessageKeepsCompactRowsAndDismissal;
const
  Request = '{"type":"standard-dialog","kind":"message","title":"Operations",' +
    '"width":40,"textWidth":30,"lines":["Copy: 1","Move: 2","Delete: 3"],"okText":"  OK  "}';
var
  Button: TDialogControl;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Assert.AreEqual('Operations', GShownDecl.Title);
    Assert.AreEqual(40, GShownDecl.Width);
    Assert.AreEqual(10, GShownDecl.Height);
    Assert.AreEqual<Integer>(4, Length(GShownDecl.Controls));
    Assert.AreEqual('Delete: 3', GShownDecl.Controls[2].Text);
    Assert.AreEqual(3, GShownDecl.Controls[2].Row);
    Assert.AreEqual(30, GShownDecl.Controls[2].BoxW);
    Button := GShownDecl.Controls[3];
    Assert.AreEqual('ok', Button.Id);
    Assert.AreEqual('  OK  ', Button.Text);
    Assert.AreEqual(6, Button.Row);
    Assert.IsTrue(Button.IsDefault);
    Assert.IsTrue(Button.IsCancel);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardMessageHasOneDismissButton;
const
  Request = '{"type":"standard-dialog","kind":"message","title":"Plugin notice",' +
    '"message":"A long first line of text must fit in the dialog without losing any words.",' +
    '"detail":"Second line","okText":"Dismiss"}';
var
  Control: TDialogControl;
  Buttons: Integer;
  Answer: string;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin Answer := AControlId end));
    Assert.AreEqual('Plugin notice', GShownDecl.Title);
    Buttons := 0;
    for Control in GShownDecl.Controls do
      case Control.Kind of
        dckLabel:
          if Control.Id = 'message' then
            Assert.IsTrue(Control.BoxW >= Length(Control.Text))
          else if Control.Id = 'details' then
            Assert.AreEqual('Second line', Control.Text);
        dckButton:
          begin
            Inc(Buttons);
            Assert.AreEqual('ok', Control.Id);
            Assert.AreEqual('Dismiss', Control.Text);
            Assert.IsTrue(Control.IsDefault);
            Assert.IsTrue(Control.IsCancel);
          end;
      end;
    Assert.AreEqual(1, Buttons);
    GPending('ok', '{}');
    Assert.AreEqual('ok', Answer);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardListChoiceKeepsSelectionAndCommands;
const
  Request = '{"type":"standard-dialog","kind":"list-choice","title":"Git switch branch",' +
    '"prompt":"Current: topic","id":"branch","items":["main","topic"],"selected":1,' +
    '"rows":10,"okText":"Switch","cancelText":"Cancel"}';
var
  Choice: TDialogControl;
  Answer, Values: string;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string)
      begin
        Answer := AControlId;
        Values := AValuesJson;
      end));
    Assert.AreEqual('Git switch branch', GShownDecl.Title);
    Choice := GShownDecl.Controls[0];
    Assert.IsTrue(Choice.Kind = dckList);
    Assert.AreEqual('branch', Choice.Id);
    Assert.AreEqual(1, Choice.SelectedIndex);
    Assert.AreEqual('topic', Choice.Items[Choice.SelectedIndex]);
    Assert.AreEqual(10, Choice.BoxH);
    Assert.AreEqual('Switch', GShownDecl.Controls[1].Text);
    Assert.IsTrue(GShownDecl.Controls[1].IsDefault);
    Assert.AreEqual('cancel', GShownDecl.Controls[2].Id);
    Assert.IsTrue(GShownDecl.Controls[2].IsCancel);
    Assert.AreEqual('Current: topic', GShownDecl.Controls[3].Text);
    GPending('ok', '{"branch":"topic"}');
    Assert.AreEqual('ok', Answer);
    Assert.AreEqual('{"branch":"topic"}', Values);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardListChoiceSizesItsList;
const
  Request = '{"type":"standard-dialog","kind":"list-choice","id":"list","items":';
  Many = '["0","1","2","3","4","5","6","7","8","9","10","11","12"]';
var
  Callback: TPluginDialogCallback;
begin
  InstallHost(True);
  try
    Callback := procedure(const AControlId, AValuesJson: string) begin end;
    Assert.IsTrue(PluginShowDialog('t.ui', Request + '[]}', Callback));
    Assert.AreEqual(1, GShownDecl.Controls[0].BoxH);
    GPending('cancel', '{}');
    Assert.IsTrue(PluginShowDialog('t.ui', Request + Many + '}', Callback));
    Assert.AreEqual(12, GShownDecl.Controls[0].BoxH);
    Assert.AreEqual('12', GShownDecl.Controls[0].Items[12]);
    GPending('cancel', '{}');
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardSecretInputMasksAndStartsEmpty;
const
  Request = '{"type":"standard-dialog","kind":"secret-input","title":"Login",' +
    '"prompt":"Enter the passphrase","value":"unused","password":false}';
var
  Control: TDialogControl;
  Fields: Integer;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Assert.AreEqual('Login', GShownDecl.Title);
    Assert.AreEqual('Enter the passphrase', GShownDecl.Controls[0].Text);
    Fields := 0;
    for Control in GShownDecl.Controls do
    begin
      Assert.IsFalse(Control.Kind = dckCheckbox);
      if Control.Kind = dckInput then
      begin
        Inc(Fields);
        Assert.AreEqual('secret', Control.Id);
        Assert.AreEqual('', Control.Edit.Text);
        Assert.AreEqual('', Control.History);
        Assert.IsTrue(Control.Password);
      end;
    end;
    Assert.AreEqual(1, Fields);
    GPending('cancel', '{}');
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardSecretInputOffersUncheckedSaveOnRequest;
const
  Request = '{"type":"standard-dialog","kind":"secret-input","saveText":"Remember",' +
    '"okText":"Log in","cancelText":"Back"}';
var
  Answer: string;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin Answer := AControlId end));
    Assert.IsTrue(GShownDecl.Controls[1].Password);
    Assert.IsTrue(GShownDecl.Controls[2].Kind = dckCheckbox);
    Assert.AreEqual('save', GShownDecl.Controls[2].Id);
    Assert.AreEqual('Remember', GShownDecl.Controls[2].Text);
    Assert.IsFalse(GShownDecl.Controls[2].Checked);
    Assert.AreEqual('Log in', GShownDecl.Controls[3].Text);
    Assert.IsTrue(GShownDecl.Controls[3].IsDefault);
    Assert.AreEqual('Back', GShownDecl.Controls[4].Text);
    Assert.IsTrue(GShownDecl.Controls[4].IsCancel);
    GPending('cancel', '{}');
    Assert.AreEqual('cancel', Answer);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardTextInputPlacesDetailBelowField;
const
  Request = '{"type":"standard-dialog","kind":"text-input","id":"command",' +
    '"value":"dir /b","minFieldWidth":66,"detail":"Run in the current folder"}';
var
  Control: TDialogControl;
  InputRow, DetailRow, ButtonRow: Integer;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    InputRow := -1;
    DetailRow := -1;
    ButtonRow := -1;
    for Control in GShownDecl.Controls do
      case Control.Kind of
        dckLabel:
          if Control.Text = 'Run in the current folder' then
            DetailRow := Control.Row;
        dckInput:
          begin
            Assert.AreEqual('command', Control.Id);
            Assert.AreEqual('dir /b', Control.Edit.Text);
            Assert.IsTrue(Control.BoxW >= 66);
            Assert.IsTrue(Control.Col + Control.BoxW < GShownDecl.Width - 2);
            InputRow := Control.Row;
          end;
        dckButton:
          if Control.IsDefault then
            ButtonRow := Control.Row;
      end;
    Assert.IsTrue(InputRow >= 0);
    Assert.IsTrue(DetailRow > InputRow);
    Assert.IsTrue(ButtonRow > DetailRow);
    GPending('cancel', '{}');
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardFingerprintConfirmationDefaultsToCancel;
const
  Request = '{"type":"standard-dialog","kind":"fingerprint-confirmation","title":"Server key",' +
    '"message":"Server: example.org","details":["The key changed.","Check the new key."],' +
    '"fingerprintLabel":"Fingerprint","fingerprint":"SHA256:Example","trustText":"Continue"}';
var
  Answer: string;
  Input, Trust, Cancel: TDialogControl;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin Answer := AControlId end));
    Assert.AreEqual('Server key', GShownDecl.Title);
    Input := GShownDecl.Controls[2];
    Assert.IsTrue(Input.Kind = dckInput);
    Assert.AreEqual('fp', Input.Id);
    Assert.AreEqual('SHA256:Example', Input.Edit.Text);
    Assert.IsTrue(Input.Col + Input.BoxW < GShownDecl.Width - 2);
    Trust := GShownDecl.Controls[3];
    Assert.AreEqual('trust', Trust.Id);
    Assert.AreEqual('Continue', Trust.Text);
    Assert.IsFalse(Trust.IsDefault);
    Cancel := GShownDecl.Controls[4];
    Assert.AreEqual('cancel', Cancel.Id);
    Assert.IsTrue(Cancel.IsDefault);
    Assert.IsTrue(Cancel.IsCancel);
    Assert.AreEqual('The key changed.', GShownDecl.Controls[5].Text);
    Assert.AreEqual('Check the new key.', GShownDecl.Controls[6].Text);
    Assert.IsTrue(GShownDecl.Controls[6].Row < Input.Row);
    GPending('cancel', '{}');
    Assert.AreEqual('cancel', Answer);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardCertificateConfirmationPreservesLayoutAndDefault;
const
  Request = '{"type":"standard-dialog","kind":"certificate-confirmation","title":"Certificate",' +
    '"message":"Untrusted certificate","details":["Unknown issuer","Check the server."],' +
    '"trustText":"Continue anyway","cancelText":"Cancel"}';
var
  Answer: string;
  Trust, Cancel: TDialogControl;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin Answer := AControlId end));
    Assert.AreEqual('Certificate', GShownDecl.Title);
    Assert.AreEqual(12, GShownDecl.Height);
    Assert.AreEqual<Integer>(5, Length(GShownDecl.Controls));
    Assert.AreEqual('Unknown issuer', GShownDecl.Controls[1].Text);
    Assert.AreEqual(3, GShownDecl.Controls[1].Row);
    Assert.AreEqual('Check the server.', GShownDecl.Controls[2].Text);
    Assert.AreEqual(5, GShownDecl.Controls[2].Row);
    Trust := GShownDecl.Controls[3];
    Assert.AreEqual('trust', Trust.Id);
    Assert.AreEqual('Continue anyway', Trust.Text);
    Assert.AreEqual(8, Trust.Row);
    Assert.IsFalse(Trust.IsDefault);
    Cancel := GShownDecl.Controls[4];
    Assert.AreEqual('cancel', Cancel.Id);
    Assert.IsTrue(Cancel.IsDefault);
    Assert.IsTrue(Cancel.IsCancel);
    GPending('cancel', '{}');
    Assert.AreEqual('cancel', Answer);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardHotkeyInputCapturesOneChord;
const
  Request = '{"type":"standard-dialog","kind":"hotkey-input","title":"Macro key",' +
    '"prompt":"Key for macro:","value":"Ctrl+F6","hint":"Press a key combination.",' +
    '"okText":"Apply","cancelText":"Back"}';
var
  Field: TDialogControl;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Assert.AreEqual('Macro key', GShownDecl.Title);
    Assert.AreEqual(11, GShownDecl.Height);
    Assert.AreEqual('Key for macro:', GShownDecl.Controls[0].Text);
    Field := GShownDecl.Controls[1];
    Assert.AreEqual('key', Field.Id);
    Assert.AreEqual('Ctrl+F6', Field.Edit.Text);
    Assert.IsTrue(Field.HotKey);
    Assert.IsFalse(Field.HotKeyMulti);
    Assert.AreEqual('Press a key combination.', GShownDecl.Controls[2].Text);
    Assert.AreEqual(4, GShownDecl.Controls[2].Row);
    Assert.AreEqual('Apply', GShownDecl.Controls[3].Text);
    Assert.IsTrue(GShownDecl.Controls[3].IsDefault);
    Assert.AreEqual('Back', GShownDecl.Controls[4].Text);
    Assert.IsTrue(GShownDecl.Controls[4].IsCancel);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardDropDownChoiceUsesInitialSelection;
const
  Request = '{"type":"standard-dialog","kind":"dropdown-choice","title":"Checksums",' +
    '"prompt":"Algorithm:","id":"algo","items":["MD5","SHA-256"],"selected":1}';
var
  Field: TDialogControl;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Assert.AreEqual('Checksums', GShownDecl.Title);
    Assert.AreEqual(9, GShownDecl.Height);
    Assert.AreEqual('Algorithm:', GShownDecl.Controls[0].Text);
    Field := GShownDecl.Controls[1];
    Assert.IsTrue(Field.Kind = dckDropDown);
    Assert.AreEqual('algo', Field.Id);
    Assert.AreEqual(1, Field.SelectedIndex);
    Assert.AreEqual('SHA-256', Field.Items[Field.SelectedIndex]);
    Assert.IsTrue(GShownDecl.Controls[3].IsDefault);
    Assert.IsTrue(GShownDecl.Controls[4].IsCancel);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardInputFormKeepsHistoryAndStatus;
const
  Request = '{"type":"standard-dialog","kind":"input-form","title":"Split / combine",';
  Combine = '"okText":"Combine","fields":[{"id":"dest","prompt":"Result file:",' +
    '"value":"joined.txt","history":"combinedest"}]}';
  Split = '"okText":"Split","status":"Enter a valid part size","fields":[' +
    '{"id":"dest","prompt":"Parts go to folder:","value":"parts","history":"splitdest"},' +
    '{"id":"size","prompt":"Part size:","value":"bad","history":"splitsize"}]}';
var
  Callback: TPluginDialogCallback;
  Answer: string;
begin
  InstallHost(True);
  try
    Callback := procedure(const AControlId, AValuesJson: string) begin Answer := AControlId end;
    Assert.IsTrue(PluginShowDialog('t.ui', Request + Combine, Callback));
    Assert.AreEqual('Split / combine', GShownDecl.Title);
    Assert.AreEqual(10, GShownDecl.Height);
    Assert.AreEqual('dest', GShownDecl.Controls[1].Id);
    Assert.AreEqual('joined.txt', GShownDecl.Controls[1].Edit.Text);
    Assert.AreEqual('combinedest', GShownDecl.Controls[1].History);
    Assert.AreEqual('Combine', GShownDecl.Controls[4].Text);
    Assert.IsTrue(GShownDecl.Controls[4].IsDefault);
    GPending('ok', '{"dest":"joined.txt"}');
    Assert.AreEqual('ok', Answer);

    Assert.IsTrue(PluginShowDialog('t.ui', Request + Split, Callback));
    Assert.AreEqual(13, GShownDecl.Height);
    Assert.AreEqual('parts', GShownDecl.Controls[1].Edit.Text);
    Assert.AreEqual('splitdest', GShownDecl.Controls[1].History);
    Assert.AreEqual('size', GShownDecl.Controls[3].Id);
    Assert.AreEqual('bad', GShownDecl.Controls[3].Edit.Text);
    Assert.AreEqual('splitsize', GShownDecl.Controls[3].History);
    Assert.AreEqual('Enter a valid part size', GShownDecl.Controls[4].Text);
    Assert.AreEqual('Split', GShownDecl.Controls[6].Text);
    Assert.IsTrue(GShownDecl.Controls[7].IsCancel);
    GPending('cancel', '{}');
    Assert.AreEqual('cancel', Answer);
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestStandardInputFormRejectsDuplicateFields;
const
  Request = '{"type":"standard-dialog","kind":"input-form","fields":[{"id":"dest"},{"id":"Dest"}]}';
begin
  InstallHost(True);
  try
    Assert.IsFalse(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Assert.AreEqual(0, GShown);
  finally
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestCompactTextInputKeepsNarrowField;
const
  Request = '{"type":"standard-dialog","kind":"text-input","layout":"compact",' +
    '"title":"Permissions","prompt":"Permissions (octal, for example 644):",' +
    '"id":"mode","value":"644"}';
var
  Input: TDialogControl;
begin
  InstallHost(True);
  try
    Assert.IsTrue(PluginShowDialog('t.ui', Request,
      procedure(const AControlId, AValuesJson: string) begin end));
    Assert.AreEqual(56, GShownDecl.Width);
    Assert.AreEqual(9, GShownDecl.Height);
    Input := GShownDecl.Controls[1];
    Assert.IsTrue(Input.Kind = dckInput);
    Assert.AreEqual('mode', Input.Id);
    Assert.AreEqual('644', Input.Edit.Text);
    Assert.AreEqual(12, Input.BoxW);
    Assert.IsTrue(GShownDecl.Controls[2].IsDefault);
    Assert.IsTrue(GShownDecl.Controls[3].IsCancel);
    GPending('cancel', '{}');
  finally
    GPending := nil;
    SetPluginDialogHost(nil);
  end;
end;

procedure TTestPluginUi.TestInvalidDeclarationIsRefused;
begin
  TestPluginUi.TestInvalidDeclarationIsRefused;
end;

procedure TTestPluginUi.TestAnswerReachesThePluginOnce;
begin
  TestPluginUi.TestAnswerReachesThePluginOnce;
end;

procedure TTestPluginUi.TestHostThatCannotShowReportsFailure;
begin
  TestPluginUi.TestHostThatCannotShowReportsFailure;
end;

procedure TTestPluginUi.TestUnloadedPluginGetsNoAnswer;
begin
  TestPluginUi.TestUnloadedPluginGetsNoAnswer;
end;

procedure TTestPluginUi.TestFaultyCallbackIsContained;
begin
  TestPluginUi.TestFaultyCallbackIsContained;
end;

procedure TTestPluginUi.TestDialogLoadsFromPluginFolderByName;
begin
  TestPluginUi.TestDialogLoadsFromPluginFolderByName;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPluginUi);

end.

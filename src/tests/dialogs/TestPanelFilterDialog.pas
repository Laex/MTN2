unit TestPanelFilterDialog;

{ Panel filter dialog: a list of ready-made filters, a line for a custom mask
  and the OK / Clear / Cancel buttons. Del in the list removes a recent mask,
  Shift+Del all of them. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestPanelFilterDialog = class
  public
    [Test] procedure ListAndMaskLineAreFilled;
    [Test] procedure ButtonsAreThere;
    [Test] procedure ListSendsKeyCommands;
    [Test] procedure RecentMasksComeFirstWithoutRepeats;
    [Test] procedure HistoryShowsAtMostEightMasks;
    [Test] procedure ListKeysKeepDialogOpen;
  end;

implementation

uses
  System.SysUtils,
  uDialogTypes, uDialogBuilders,
  uDialogHost;

function ControlIndex(AHost: TDialogHost; const AId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to AHost.ControlCount - 1 do
    if AHost.GetControl(I).Id = AId then
      Exit(I);
  Result := -1;
end;

procedure TTestPanelFilterDialog.ListAndMaskLineAreFilled;
var
  Host: TDialogHost;
  Idx: Integer;
begin
  Host := TDialogHost.Create(nil);
  try
    Host.Open(BuildPanelFilterDialog(['(no filter)', '*.txt', '*.pas;*.dpr'], '*.log'),
      procedure(const AId, AValues: string)
      begin
      end);
    Idx := ControlIndex(Host, 'presets');
    Assert.IsTrue(Idx >= 0, 'the list of filters');
    Assert.AreEqual(3, Integer(Length(Host.GetControl(Idx).Items)), 'every entry is listed');
    Assert.AreEqual('*.pas;*.dpr', Host.GetControl(Idx).Items[2], 'entries keep their masks');
    Assert.AreEqual('*.log', Host.GetInputValue('mask'), 'the current mask is in the custom line');
    Assert.AreEqual(0, Host.GetListSelectedIndex('presets'), 'the first entry is selected');
  finally
    Host.Free;
  end;
end;

procedure TTestPanelFilterDialog.ListSendsKeyCommands;
var
  Host: TDialogHost;
begin
  Host := TDialogHost.Create(nil);
  try
    Host.Open(BuildPanelFilterDialog(['(no filter)'], ''),
      procedure(const AId, AValues: string)
      begin
      end);
    Assert.IsTrue(Host.GetControl(ControlIndex(Host, 'presets')).KeyCommands,
      'Del and Shift+Del in the list reach the window as commands');
  finally
    Host.Free;
  end;
end;

procedure TTestPanelFilterDialog.RecentMasksComeFirstWithoutRepeats;
var
  Masks: TArray<string>;
  HistoryCount: Integer;
begin
  Masks := PanelFilterMasks(['*.log', '', '*.TXT', '*.log'], ['*.txt', '*.exe'], HistoryCount);
  Assert.AreEqual(4, Integer(Length(Masks)), 'no filter, two recent masks, one stock mask');
  Assert.AreEqual('', Masks[0], 'the first row clears the filter');
  Assert.AreEqual('*.log', Masks[1]);
  Assert.AreEqual('*.TXT', Masks[2]);
  Assert.AreEqual('*.exe', Masks[3], 'a stock mask already in the history is not repeated');
  Assert.AreEqual(2, HistoryCount, 'only the recent masks can be deleted');
end;

procedure TTestPanelFilterDialog.HistoryShowsAtMostEightMasks;
var
  Masks: TArray<string>;
  HistoryCount: Integer;
begin
  Masks := PanelFilterMasks(['1', '2', '3', '4', '5', '6', '7', '8', '9'], [], HistoryCount);
  Assert.AreEqual(8, HistoryCount);
  Assert.AreEqual('8', Masks[High(Masks)]);
end;

procedure TTestPanelFilterDialog.ListKeysKeepDialogOpen;
begin
  Assert.IsTrue(PanelFilterListKeyStaysOpen(cDlgCmdDelete), 'Del');
  Assert.IsTrue(PanelFilterListKeyStaysOpen(cDlgCmdClearList), 'Shift+Del');
  Assert.IsTrue(PanelFilterListKeyStaysOpen('toggle'), 'Space');
  Assert.IsTrue(PanelFilterListKeyStaysOpen('f4'), 'F4');
  Assert.IsFalse(PanelFilterListKeyStaysOpen('ok'), 'OK closes the dialog');
  Assert.IsFalse(PanelFilterListKeyStaysOpen(cDlgCmdClearFilter), 'Clear closes the dialog');
  Assert.IsFalse(PanelFilterListKeyStaysOpen('cancel'), 'Cancel closes the dialog');
end;

procedure TTestPanelFilterDialog.ButtonsAreThere;
var
  Host: TDialogHost;
begin
  Host := TDialogHost.Create(nil);
  try
    Host.Open(BuildPanelFilterDialog(['(no filter)'], ''),
      procedure(const AId, AValues: string)
      begin
      end);
    Assert.IsTrue(ControlIndex(Host, 'ok') >= 0, 'OK');
    Assert.IsTrue(ControlIndex(Host, cDlgCmdClearFilter) >= 0, 'Clear');
    Assert.IsTrue(ControlIndex(Host, 'cancel') >= 0, 'Cancel');
    Assert.IsTrue(ControlIndex(Host, 'mask') >= 0, 'the custom mask line');
  finally
    Host.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPanelFilterDialog);

end.

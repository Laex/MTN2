unit TestDialogClickRouting;

{ Characterization of TDialogHost.HandleClickCore order: frame cancel,
  open dropdown popup, then per-control hits. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDialogClickRouting = class
  public
    [Test] procedure OutsideClickCancels;
    [Test] procedure CheckboxClickToggles;
    [Test] procedure ButtonClickFiresWithoutPressTimer;
    [Test] procedure DropDownFieldOpensAndCloses;
    [Test] procedure OpenDropDownClickOutsideClosesThenHitsControl;
    [Test] procedure ListClickSelectsRow;
    [Test] procedure ListScrollBarMovesByRowAndPageAndDrags;
    [Test] procedure DropDownScrollBarDragsWithoutCommitting;
    [Test] procedure InputHistoryScrollBarDragsWithoutChangingText;
    [Test] procedure HelpMarkClickOpensHelp;
    [Test] procedure HelpMarkHiddenWhenNoHelpAvailable;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.UITypes, System.IOUtils,
  uDialogHost, uDialogTypes, uDialogJson, uTerminalTypes, uThemeTypes,
  uThemeDrawing, uDialogHistory;

const
  cClick =
    '{"type":"dialog","version":"2.0","title":"Click","width":44,"height":12,' +
    '"children":[' +
    '{"type":"checkbox","id":"opt","text":"&Option","checked":false,' +
    '"col":1,"row":0,"width":20,"height":1},' +
    '{"type":"list","id":"files","items":["one","two","three"],"selected":0,' +
    '"col":1,"row":1,"width":20,"height":3},' +
    '{"type":"dropdown","id":"mode","items":["a","b","c"],"selected":0,' +
    '"col":1,"row":5,"width":12,"height":1},' +
    '{"type":"button","id":"ok","text":"OK","default":true,' +
    '"col":1,"row":7,"width":10,"height":1},' +
    '{"type":"button","id":"cancel","text":"Cancel","cancel":true,' +
    '"col":14,"row":7,"width":12,"height":1}' +
    ']}';

var
  Fired: string;

procedure Layout(AHost: TDialogHost);
var
  Grid: TTerminalGrid;
begin
  AllocTerminalGrid(Grid, 60, 20);
  ClearTerminalGrid(Grid, TAlphaColorRec.White, TAlphaColorRec.Navy, ' ');
  AHost.Draw(Grid, 60, 20);
end;

function OpenClick(AOnCommand: TDialogCommandEvent = nil): TDialogHost;
begin
  Result := TDialogHost.Create(nil);
  Assert.IsTrue(Result.OpenJson(cClick, AOnCommand), 'click dialog opens');
  Layout(Result);
end;

function NumberedItems(ACount: Integer): TArray<string>;
begin
  SetLength(Result, ACount);
  for var I := 0 to High(Result) do
    Result[I] := 'item ' + IntToStr(I);
end;

procedure PressDialogCell(AHost: TDialogHost; ACol, ARow: Integer);
begin
  DialogButtonMouseDown(ACol, ARow);
  Assert.IsTrue(AHost.HandleClick(ACol, ARow, [ssLeft]));
end;

function PaintedScrollBar(AHost: TDialogHost; ACol: Integer): TRectI;
var
  Grid: TTerminalGrid;
begin
  AllocTerminalGrid(Grid, 60, 20);
  ClearTerminalGrid(Grid, TAlphaColorRec.White, TAlphaColorRec.Navy, ' ');
  AHost.Draw(Grid, 60, 20);
  Result := TRectI.Make(ACol, -1, ACol, -1);
  for var Row := 0 to High(Grid) do
    case Grid[Row][ACol].CharValue of
      #$25B2: Result.Top := Row;
      #$25BC: Result.Bottom := Row;
    end;
  Assert.IsTrue((Result.Top >= 0) and (Result.Height >= 4), 'a draggable bar is drawn');
end;

procedure DragDialogThumbToEnd(AHost: TDialogHost; const ABar: TRectI);
begin
  PressDialogCell(AHost, ABar.Left, ABar.Top + 1);
  Assert.IsTrue(DialogScrollBarCaptured, 'the thumb holds the mouse');
  Assert.IsTrue(DialogButtonCaptureMove(ABar.Left - 3, ABar.Bottom + 1),
    'dragging beyond the track scrolls to the end');
  DialogButtonCaptureRelease(ABar.Left - 3, ABar.Bottom + 1);
  Assert.IsFalse(DialogButtonCaptured);
end;

procedure TTestDialogClickRouting.ListScrollBarMovesByRowAndPageAndDrags;
const
  Json = '{"type":"dialog","version":"2.0","title":"Lists","width":46,"height":14,"children":[' +
    '{"type":"list","id":"first","items":["a"],"col":1,"row":0,"width":18,"height":7},' +
    '{"type":"list","id":"second","items":["a"],"col":23,"row":0,"width":18,"height":7}]}';
var
  Host: TDialogHost;
  Bar, Other: TRectI;
begin
  Host := TDialogHost.Create(nil);
  try
    Assert.IsTrue(Host.OpenJson(Json, nil));
    Host.SetListItems('second', NumberedItems(30), 0);
    Host.SetListItems('first', NumberedItems(30), 0);
    Layout(Host);
    Bar := PaintedScrollBar(Host, Host.ControlBoundsAt(0).Right);
    DragDialogThumbToEnd(Host, Bar);
    Layout(Host);
    Assert.AreEqual(30 - Bar.Height, Host.GetListScrollTop);
    PressDialogCell(Host, Bar.Left, Bar.Top);
    Assert.AreEqual(29 - Bar.Height, Host.GetListScrollTop);
    PressDialogCell(Host, Bar.Left, Bar.Top + 1);
    Assert.AreEqual(29 - 2 * Bar.Height, Host.GetListScrollTop);
    PressDialogCell(Host, Bar.Left, Bar.Bottom);
    Assert.AreEqual(30 - 2 * Bar.Height, Host.GetListScrollTop);
    Other := Host.ControlBoundsAt(1);
    PressDialogCell(Host, Other.Left, Other.Top);
    Assert.AreEqual('item 0', Host.GetListSelectedText('second'));
    Assert.AreEqual(0, Host.GetListScrollTop, 'the other list keeps its own offset');
    PressDialogCell(Host, Bar.Left - 2, Bar.Top);
    Assert.AreEqual(30 - 2 * Bar.Height, Host.GetListSelectedIndex('first'));
  finally
    Host.Free;
  end;
end;

procedure TTestDialogClickRouting.DropDownScrollBarDragsWithoutCommitting;
var
  Host: TDialogHost;
  Field, Bar: TRectI;
begin
  Host := OpenClick;
  try
    Host.SetDropDownItems('mode', NumberedItems(30), 0);
    Field := Host.ControlBoundsAt(2);
    PressDialogCell(Host, Field.Right, Field.Top);
    Bar := PaintedScrollBar(Host, Field.Right);
    PressDialogCell(Host, Bar.Left, Bar.Top + 2);
    Assert.IsTrue(Host.DropDownOpen);
    Assert.AreEqual(0, Host.GetListSelectedIndex('mode'), 'paging does not commit');
    PressDialogCell(Host, Bar.Left - 1, Bar.Top);
    Assert.AreEqual(Bar.Height, Host.GetListSelectedIndex('mode'), 'the track scrolls one page');
    Assert.IsTrue(Host.OpenJson(cClick, nil));
    Host.SetDropDownItems('mode', NumberedItems(30), 0);
    Layout(Host);
    PressDialogCell(Host, Field.Right, Field.Top);
    DragDialogThumbToEnd(Host, Bar);
    Assert.IsTrue(Host.DropDownOpen);
    Assert.AreEqual(0, Host.GetListSelectedIndex('mode'));
    PressDialogCell(Host, Bar.Left - 1, Bar.Bottom);
    Assert.IsFalse(Host.DropDownOpen);
    Assert.AreEqual(29, Host.GetListSelectedIndex('mode'));
  finally
    Host.Free;
  end;
end;

procedure TTestDialogClickRouting.InputHistoryScrollBarDragsWithoutChangingText;
const
  HistoryKey = 'dialog-scrollbar-test';
  Json = '{"type":"dialog","version":"2.0","title":"History","width":40,"height":12,"children":[' +
    '{"type":"input","id":"query","value":"current","history":"' + HistoryKey +
    '","col":1,"row":1,"width":20,"height":1}]}';
var
  Host: TDialogHost;
  Field, Bar: TRectI;
  Items: TArray<string>;
  HistoryFile: string;
begin
  HistoryFile := TPath.GetTempFileName;
  DialogHistoryUseFile(HistoryFile);
  Host := TDialogHost.Create(nil);
  try
    for var I := 0 to 29 do
      DialogHistoryAdd(HistoryKey, 'item ' + IntToStr(I));
    Items := DialogHistoryItems(HistoryKey);
    Assert.IsTrue(Host.OpenJson(Json, nil));
    Layout(Host);
    Field := Host.ControlBoundsAt(0);
    PressDialogCell(Host, Field.Right, Field.Top);
    Bar := PaintedScrollBar(Host, Field.Right);
    DragDialogThumbToEnd(Host, Bar);
    Assert.IsTrue(Host.DropDownOpen);
    Assert.AreEqual('current', Host.GetInputValue('query'));
    PressDialogCell(Host, Bar.Left - 1, Bar.Bottom);
    Assert.IsFalse(Host.DropDownOpen);
    Assert.AreEqual(Items[High(Items)], Host.GetInputValue('query'));
  finally
    Host.Free;
    DialogHistoryUseFile('');
    TFile.Delete(HistoryFile);
  end;
end;

procedure TTestDialogClickRouting.OutsideClickCancels;
var
  Host: TDialogHost;
begin
  Fired := '';
  Host := OpenClick(
    procedure(const AControlId, AValuesJson: string)
    begin
      Fired := Fired + AControlId + ';';
    end);
  try
    Assert.IsTrue(Host.HandleClick(0, 0), 'outside click is handled');
    Assert.IsTrue(Pos('cancel;', Fired) > 0, 'outside click cancels');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogClickRouting.CheckboxClickToggles;
var
  Host: TDialogHost;
  R: TRectI;
  Idx: Integer;
begin
  Host := OpenClick(nil);
  try
    Assert.IsFalse(Host.GetCheckbox('opt'));
    Idx := -1;
    for var I := 0 to Host.ControlCount - 1 do
      if Host.GetControl(I).Id = 'opt' then
      begin
        Idx := I;
        Break;
      end;
    Assert.IsTrue(Idx >= 0, 'checkbox present');
    R := Host.ControlBoundsAt(Idx);
    Assert.IsTrue(Host.HandleClick(R.Left, R.Top), 'checkbox click handled');
    Assert.IsTrue(Host.GetCheckbox('opt'), 'checkbox toggles on');
    Assert.AreEqual('opt', Host.FocusedControlId);
  finally
    Host.Free;
  end;
end;

procedure TTestDialogClickRouting.ButtonClickFiresWithoutPressTimer;
var
  Host: TDialogHost;
  R: TRectI;
  Idx: Integer;
begin
  GDialogButtonPressStart := nil;
  Fired := '';
  Host := OpenClick(
    procedure(const AControlId, AValuesJson: string)
    begin
      Fired := Fired + AControlId + ';';
    end);
  try
    for Idx := 0 to Host.ControlCount - 1 do
      if Host.GetControl(Idx).Id = 'ok' then
        Break;
    R := Host.ControlBoundsAt(Idx);
    Assert.IsTrue(Host.HandleClick(R.Left + 1, R.Top), 'button click handled');
    Assert.AreEqual('ok;', Fired, 'button fires at once without a press timer');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogClickRouting.DropDownFieldOpensAndCloses;
var
  Host: TDialogHost;
  R: TRectI;
  Idx: Integer;
begin
  Host := OpenClick(nil);
  try
    for Idx := 0 to Host.ControlCount - 1 do
      if Host.GetControl(Idx).Id = 'mode' then
        Break;
    R := Host.ControlBoundsAt(Idx);
    Assert.IsTrue(Host.HandleClick(R.Left, R.Top), 'dropdown click opens');
    Assert.IsTrue(Host.DropDownOpen, 'dropdown is open');
    Assert.IsTrue(Host.HandleClick(R.Left, R.Top), 'second click closes');
    Assert.IsFalse(Host.DropDownOpen, 'dropdown is closed');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogClickRouting.OpenDropDownClickOutsideClosesThenHitsControl;
var
  Host: TDialogHost;
  DropR, CheckR: TRectI;
  DropIdx, CheckIdx: Integer;
begin
  Host := OpenClick(nil);
  try
    for DropIdx := 0 to Host.ControlCount - 1 do
      if Host.GetControl(DropIdx).Id = 'mode' then
        Break;
    for CheckIdx := 0 to Host.ControlCount - 1 do
      if Host.GetControl(CheckIdx).Id = 'opt' then
        Break;
    DropR := Host.ControlBoundsAt(DropIdx);
    CheckR := Host.ControlBoundsAt(CheckIdx);
    Assert.IsTrue(Host.HandleClick(DropR.Left, DropR.Top));
    Assert.IsTrue(Host.DropDownOpen);
    Assert.IsFalse(Host.GetCheckbox('opt'));
    // Click the checkbox while the popup is open: popup closes, checkbox toggles.
    Assert.IsTrue(Host.HandleClick(CheckR.Left, CheckR.Top));
    Assert.IsFalse(Host.DropDownOpen, 'popup closed by the outside click');
    Assert.IsTrue(Host.GetCheckbox('opt'), 'checkbox still received the click');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogClickRouting.ListClickSelectsRow;
var
  Host: TDialogHost;
  R: TRectI;
  Idx: Integer;
begin
  Host := OpenClick(nil);
  try
    for Idx := 0 to Host.ControlCount - 1 do
      if Host.GetControl(Idx).Id = 'files' then
        Break;
    R := Host.ControlBoundsAt(Idx);
    Assert.AreEqual(0, Host.GetListSelectedIndex('files'));
    Assert.IsTrue(Host.HandleClick(R.Left, R.Top + 1), 'second row click');
    Assert.AreEqual(1, Host.GetListSelectedIndex('files'));
    Assert.AreEqual('files', Host.FocusedControlId);
  finally
    Host.Free;
  end;
end;

procedure TTestDialogClickRouting.HelpMarkClickOpensHelp;
var
  Host: TDialogHost;
  Opened: Integer;
  B: TRectI;
  Grid: TTerminalGrid;
begin
  Opened := 0;
  Host := TDialogHost.Create(nil);
  try
    Assert.IsTrue(Host.OpenJson(cClick, nil));
    Host.OnHelp := procedure begin Inc(Opened); end;
    AllocTerminalGrid(Grid, 60, 20);
    ClearTerminalGrid(Grid, TAlphaColorRec.White, TAlphaColorRec.Navy, ' ');
    Host.Draw(Grid, 60, 20);
    B := Host.Bounds;
    Assert.AreEqual('[', string(Grid[B.Top][B.Right - cHelpMarkOffset].CharValue));
    Assert.AreEqual('?', string(Grid[B.Top][B.Right - cHelpMarkOffset + 1].CharValue));
    Assert.AreEqual(']', string(Grid[B.Top][B.Right - cHelpMarkOffset + 2].CharValue));
    Assert.IsTrue(Host.HandleClick(B.Right - cHelpMarkOffset + 1, B.Top), 'mark click is handled');
    Assert.AreEqual(1, Opened, 'the click opens the help');
    Assert.IsTrue(Host.Visible, 'the dialog stays open');
  finally
    Host.Free;
  end;
end;

procedure TTestDialogClickRouting.HelpMarkHiddenWhenNoHelpAvailable;
var
  Host: TDialogHost;
  Opened: Integer;
  B: TRectI;
  Grid: TTerminalGrid;
begin
  Opened := 0;
  Host := TDialogHost.Create(nil);
  try
    Assert.IsTrue(Host.OpenJson(cClick, nil));
    Host.OnHelp := procedure begin Inc(Opened); end;
    Host.OnHelpAvailable := function: Boolean begin Result := False; end;
    AllocTerminalGrid(Grid, 60, 20);
    ClearTerminalGrid(Grid, TAlphaColorRec.White, TAlphaColorRec.Navy, ' ');
    Host.Draw(Grid, 60, 20);
    B := Host.Bounds;
    Assert.AreNotEqual('?', string(Grid[B.Top][B.Right - cHelpMarkOffset + 1].CharValue));
    Host.HandleClick(B.Right - cHelpMarkOffset + 1, B.Top);
    Assert.AreEqual(0, Opened, 'no help without a topic');
  finally
    Host.Free;
  end;
end;

end.

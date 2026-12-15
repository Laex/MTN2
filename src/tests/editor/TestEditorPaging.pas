unit TestEditorPaging;

{ PgUp and PgDn move the view and the cursor one page together, so the cursor
  stays on the same screen row. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestEditorPaging = class
  public
    [Test] procedure TestViewerThumbDrag;
    [Test] procedure TestEditorThumbDrag;
    [Test] procedure ViewerWheelContinuesFromThumb;
    [Test] procedure EditorWheelContinuesFromThumb;
    [Test] procedure TestViewerArrowRepeat;
    [Test] procedure TestEditorArrowRepeat;
    [Test] procedure TestPageDownKeepsTheCursorOnItsScreenRow;
    [Test] procedure TestPageUpKeepsTheCursorOnItsScreenRow;
    [Test] procedure TestPageDownNearTheEndStopsOnTheLastLine;
    [Test] procedure TestPageDownKeepsTheScreenRowInHex;
    [Test] procedure TestPageDownKeepsTheScreenRowInWrappedView;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.UITypes,
  uVfsTypes, uThemeTypes, uThemeRegistry, uEditorWindow, uChromeRows, uCoreTimer;

procedure Pump(AMs: Integer = 600);
var
  T: UInt64;
begin
  T := TThread.GetTickCount64 + UInt64(AMs);
  while TThread.GetTickCount64 < T do
  begin
    CheckSynchronize(10);
    Sleep(5);
  end;
end;

function OpenLines(ACount: Integer; out ADir: string; AViewOnly: Boolean = False;
  const ALine: string = 'line '): TEditorWindow;
var
  Path: string;
  Text: TStringBuilder;
  I: Integer;
begin
  ADir := TPath.Combine(TPath.GetTempPath, 'mtn2-paging-' + TPath.GetGUIDFileName(False));
  ForceDirectories(ADir);
  Path := TPath.Combine(ADir, 'a.txt');
  Text := TStringBuilder.Create;
  try
    for I := 1 to ACount do
      Text.Append(ALine).Append(I).Append(sLineBreak);
    TFile.WriteAllText(Path, Text.ToString, TEncoding.UTF8);
  finally
    Text.Free;
  end;
  Result := TEditorWindow.Create(CreateThemeByName('NDN'), 1);
  Result.Area := TRectI.Make(0, 0, 80, 30);
  Result.Open(PathToFileUri(Path), AViewOnly);
  Pump;
  Assert.IsTrue(Result.DocReady, 'document loaded');
end;

function TopLine(AView: TEditorWindow): Integer;
var
  Row, Col: Integer;
begin
  AView.GetViewPos(Result, Row, Col);
end;

procedure CheckArrowRepeat(AViewOnly: Boolean);
var
  Dir: string;
  View: TEditorWindow;
  X: Integer;

  procedure CheckArrow(ARow, AStep: Integer);
  var
    Start: Integer;
  begin
    Start := TopLine(View);
    Assert.IsTrue(View.HandleMouseDown(X, ARow, []));
    Assert.AreEqual(Start + AStep, TopLine(View), 'single step on press');
    Sleep(450);
    ProcessCoreTimers;
    Assert.AreEqual(Start + 2 * AStep, TopLine(View), 'held arrow repeats');
    Sleep(100);
    ProcessCoreTimers;
    Assert.AreEqual(Start + 3 * AStep, TopLine(View), 'repeat continues');
    Assert.IsTrue(View.HandleMouseUp);
    Sleep(100);
    ProcessCoreTimers;
    Assert.AreEqual(Start + 3 * AStep, TopLine(View), 'release stops repeat');
  end;

begin
  View := OpenLines(500, Dir, AViewOnly);
  try
    X := View.Area.Width - 2;
    CheckArrow(View.Area.Height - 2 - ChromeBottomRows, 1);
    CheckArrow(1, -1);
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure CheckThumbDrag(AViewOnly: Boolean);
var
  Dir: string;
  View: TEditorWindow;
  X, Bottom, LastTop: Integer;
begin
  View := OpenLines(500, Dir, AViewOnly);
  try
    X := View.Area.Width - 2;
    Bottom := View.Area.Height - 2 - ChromeBottomRows;
    View.SetViewPos(1, 1, 0);
    Assert.IsTrue(View.HandleMouseDown(X, 2, []));
    Assert.AreEqual(1, TopLine(View), 'grabbing the thumb preserves the precise offset');
    Assert.IsTrue(View.HandleMouseMove(X - 1, Bottom + 1));
    LastTop := TopLine(View);
    Assert.IsTrue(LastTop >= 500 - Bottom, 'drag past the track reaches the end');
    Assert.IsTrue(View.HandleMouseMove(X, 2));
    Assert.AreEqual(1, TopLine(View), 'return to the starting cell');
    Assert.IsTrue(View.HandleMouseMove(X, 8));
    LastTop := TopLine(View);
    Assert.IsTrue((LastTop > 1) and (LastTop < 500 - Bottom));
    Assert.IsTrue(View.HandleMouseUp);
    Assert.IsFalse(View.HandleMouseMove(X, 2));
    Assert.AreEqual(LastTop, TopLine(View), 'release ends drag');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorPaging.TestViewerThumbDrag;
begin
  CheckThumbDrag(True);
end;

procedure TTestEditorPaging.TestEditorThumbDrag;
begin
  CheckThumbDrag(False);
end;

procedure TTestEditorPaging.TestViewerArrowRepeat;
begin
  CheckArrowRepeat(True);
end;

procedure TTestEditorPaging.TestEditorArrowRepeat;
begin
  CheckArrowRepeat(False);
end;

procedure PressPage(AView: TEditorWindow; AKey: Word);
var
  K: Word;
  Ch: Char;
begin
  K := AKey;
  Ch := #0;
  AView.HandleInput(K, [], Ch);
end;

procedure CheckWheelAfterDrag(AViewOnly: Boolean);
var
  Dir: string;
  View: TEditorWindow;
  X, LastTop, Top, Row, Col: Integer;
begin
  View := OpenLines(500, Dir, AViewOnly);
  try
    View.SetViewPos(0, 0, 0);
    X := View.Area.Width - 2;
    Assert.IsTrue(View.HandleMouseDown(X, 2, []));
    Assert.IsTrue(View.HandleMouseMove(X, 8));
    Assert.IsTrue(View.HandleMouseUp);
    LastTop := TopLine(View);
    Assert.IsTrue(LastTop > View.Area.Height, 'cursor is above the viewport');
    Assert.IsTrue(View.HandleMouseWheel(-120));
    View.GetViewPos(Top, Row, Col);
    Assert.AreEqual(LastTop + 1, Top);
    Assert.AreEqual(0, Row);
    Assert.AreEqual(0, Col);
    Assert.IsTrue(View.HandleMouseWheel(120));
    View.GetViewPos(Top, Row, Col);
    Assert.AreEqual(LastTop, Top);
    Assert.AreEqual(0, Row);
    PressPage(View, vkDown);
    View.GetViewPos(Top, Row, Col);
    Assert.AreEqual(1, Row, 'keyboard moves the cursor');
    Assert.IsTrue(Top <= Row, 'keyboard brings the cursor into view');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorPaging.ViewerWheelContinuesFromThumb;
begin
  CheckWheelAfterDrag(True);
end;

procedure TTestEditorPaging.EditorWheelContinuesFromThumb;
begin
  CheckWheelAfterDrag(False);
end;

procedure TTestEditorPaging.TestPageDownKeepsTheCursorOnItsScreenRow;
var
  Dir: string;
  View: TEditorWindow;
  Top, Row, Col, ScreenRow: Integer;
begin
  View := OpenLines(500, Dir);
  try
    View.SetViewPos(100, 105, 0);
    ScreenRow := 5;
    PressPage(View, vkNext);
    View.GetViewPos(Top, Row, Col);
    Assert.IsTrue(Row > 105 + 5, 'the cursor went down by a page');
    Assert.AreEqual(ScreenRow, Row - Top, 'same screen row after PgDn');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorPaging.TestPageUpKeepsTheCursorOnItsScreenRow;
var
  Dir: string;
  View: TEditorWindow;
  Top, Row, Col, ScreenRow: Integer;
begin
  View := OpenLines(500, Dir);
  try
    View.SetViewPos(300, 310, 0);
    ScreenRow := 10;
    PressPage(View, vkPrior);
    View.GetViewPos(Top, Row, Col);
    Assert.IsTrue(Row < 310 - 5, 'the cursor went up by a page');
    Assert.AreEqual(ScreenRow, Row - Top, 'same screen row after PgUp');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorPaging.TestPageDownNearTheEndStopsOnTheLastLine;
var
  Dir: string;
  View: TEditorWindow;
  Top, Row, Col: Integer;
begin
  View := OpenLines(60, Dir);
  try
    View.SetViewPos(40, 50, 0);
    PressPage(View, vkNext);
    PressPage(View, vkNext);
    View.GetViewPos(Top, Row, Col);
    Assert.IsTrue(Row >= 59, 'the cursor reached the end of the file');
    Assert.IsTrue((Row >= Top) and (Row - Top < 30), 'the cursor stays in the view');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorPaging.TestPageDownKeepsTheScreenRowInHex;
var
  Dir: string;
  View: TEditorWindow;
  Top, Row, Col, ScreenRow: Integer;
begin
  View := OpenLines(2000, Dir, True);
  try
    View.ToggleHexMode;
    Assert.IsTrue(View.HexMode, 'hex mode on');
    View.SetViewPos(50, 55, 0);
    View.GetViewPos(Top, Row, Col);
    ScreenRow := Row - Top;
    PressPage(View, vkNext);
    View.GetViewPos(Top, Row, Col);
    Assert.IsTrue(Row > 55 + 5, 'the cursor went down by a page');
    Assert.AreEqual(ScreenRow, Row - Top, 'same screen row after PgDn in hex');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorPaging.TestPageDownKeepsTheScreenRowInWrappedView;
var
  Dir: string;
  View: TEditorWindow;
  Top, Row, Col, Top2, Row2: Integer;
begin
  // Every line wraps into several screen rows, so the view's top (a screen
  // row) runs ahead of the cursor's line number.
  View := OpenLines(500, Dir, True, StringOfChar('w', 200) + ' ');
  try
    PressPage(View, vkF2);
    View.SetViewPos(0, 0, 0);
    PressPage(View, vkNext);
    View.GetViewPos(Top, Row, Col);
    Assert.IsTrue(Top >= 20, 'the view went down by a page, the cursor stays on the top row');
    Assert.IsTrue(Row > 0, 'the cursor moved');
    Assert.IsTrue(Top > Row, 'the top is counted in screen rows');
    PressPage(View, vkNext);
    View.GetViewPos(Top2, Row2, Col);
    Assert.IsTrue(Top2 >= Top + 20, 'the view went down by another page');
    Assert.IsTrue(Row2 > Row, 'the cursor moved again');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

end.

unit TestEditorWideChars;

{ Chinese text in the Editor and Viewer: the caret, horizontal scrolling,
  mouse clicks and word wrap count a wide character as two cells, and a file
  in a legacy Chinese code page opens decoded. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestEditorWideChars = class
  public
    [Test] procedure TestCaretCountsWideCharactersAsTwoCells;
    [Test] procedure TestViewerPreservesUtf8EmojiWithoutBom;
    [Test] procedure TestSurrogatePairEditing;
    [Test] procedure TestSurrogatePairWrapping;
    [Test] procedure TestLongWideLineScrollsByCells;
    [Test] procedure TestClickLandsOnTheCharacterUnderTheCell;
    [Test] procedure TestWordWrapKeepsEveryWideCharacter;
    [Test] procedure TestTabSelectionKeepsTheSourceCharacter;
    [Test] procedure TestViewerWrapUsesConfiguredTabStops;
    [Test] procedure TestHorizontalScrollPreservesTabStops;
    [Test] procedure TestGbkFileOpensDecoded;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.UITypes,
  uTerminalTypes, uVfsTypes, uThemeRegistry, uEditorWindow, uCharWidth, uDisplaySettings, uEditorLayout;

const
  W = 60;
  H = 12;
  cZhong = #$4E2D;
  cWen = #$6587;
  cSimplified = #$4E2D#$6587#$6D4B#$8BD5#$7F16#$7801;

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

procedure Send(AView: TEditorWindow; AKey: Word; AChar: Char);
var
  K: Word;
  Ch: Char;
begin
  K := AKey;
  Ch := AChar;
  AView.HandleInput(K, [], Ch);
end;

function Paint(AView: TEditorWindow): TTerminalGrid;
var
  Y: Integer;
begin
  SetLength(Result, H);
  for Y := 0 to High(Result) do
    SetLength(Result[Y], W);
  AView.PaintEmbedded(Result, 0, 0, W, H, 0, 0);
end;

function RowText(const AGrid: TTerminalGrid; ARow: Integer): string;
var
  X: Integer;
begin
  Result := '';
  for X := 0 to High(AGrid[ARow]) do
    Result := Result + AGrid[ARow][X].CharValue;
end;

function CaretCol(const AGrid: TTerminalGrid; ARow: Integer): Integer;
var
  X: Integer;
begin
  for X := 0 to High(AGrid[ARow]) do
    if ccaInsertCaret in AGrid[ARow][X].Attributes then
      Exit(X);
  Result := -1;
end;

function RowWith(const AGrid: TTerminalGrid; const AText: string): Integer;
var
  Y: Integer;
begin
  for Y := 0 to High(AGrid) do
    if Pos(AText, RowText(AGrid, Y)) > 0 then
      Exit(Y);
  Result := -1;
end;

function CountChar(const AGrid: TTerminalGrid; ACh: Char): Integer;
var
  Y, X: Integer;
begin
  Result := 0;
  for Y := 0 to High(AGrid) do
    for X := 0 to High(AGrid[Y]) do
      if AGrid[Y][X].CharValue = ACh then
        Inc(Result);
end;

function NewDir: string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'mtn2-wide-' + TPath.GetGUIDFileName(False));
  ForceDirectories(Result);
end;

function OpenFile(const APath: string; AViewOnly: Boolean): TEditorWindow;
begin
  Result := TEditorWindow.Create(CreateThemeByName('NDN'), 1);
  Result.Open(PathToFileUri(APath), AViewOnly);
  Pump;
end;

procedure TTestEditorWideChars.TestCaretCountsWideCharactersAsTwoCells;
var
  Dir, Path: string;
  View: TEditorWindow;
  Grid: TTerminalGrid;
  Row, TextStart: Integer;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'a.txt');
  TFile.WriteAllText(Path, cZhong + cWen + 'abc' + sLineBreak, TEncoding.UTF8);
  View := OpenFile(Path, False);
  try
    Assert.IsTrue(View.DocReady, 'document loaded');
    Grid := Paint(View);
    Row := RowWith(Grid, cZhong);
    Assert.IsTrue(Row >= 0, 'line drawn');
    TextStart := Pos(cZhong, RowText(Grid, Row)) - 1;

    Send(View, vkEnd, #0);
    Grid := Paint(View);
    Assert.AreEqual(TextStart + 4 + 3, CaretCol(Grid, Row), 'End: after two wide and three narrow characters');

    Send(View, vkHome, #0);
    Send(View, vkRight, #0);
    Grid := Paint(View);
    Assert.AreEqual(TextStart + 2, CaretCol(Grid, Row), 'Right over one wide character');
    Send(View, vkRight, #0);
    Grid := Paint(View);
    Assert.AreEqual(TextStart + 4, CaretCol(Grid, Row), 'Right over the second one');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorWideChars.TestSurrogatePairWrapping;
const
  Face = #$D83D#$DE00;
begin
  Assert.AreEqual(1, WrapChunkLen('a' + Face, 0, 2));
  Assert.AreEqual(2, WrapChunkLen(Face, 0, 1));
  Assert.AreEqual(3, WrappedLineRows('a' + Face + 'b', 2));
  Assert.AreEqual(1, EditorCharAtCell('a' + Face, 0, 2));
  Assert.AreEqual(1, TextFitChars('a' + Face, 2));
end;

procedure TTestEditorWideChars.TestViewerPreservesUtf8EmojiWithoutBom;
const
  Faces = #$D83D#$DE00#$D83D#$DE03#$D83D#$DE04#$D83D#$DE01#$D83D#$DE06#$D83D#$DE05#$D83E#$DD23;
var
  Dir, Path: string;
  View: TEditorWindow;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'smileys.txt');
  TFile.WriteAllBytes(Path, TEncoding.UTF8.GetBytes(Faces + #13#10));
  View := OpenFile(Path, True);
  try
    Assert.AreEqual(string(Faces), View.LineText(0));
    Assert.IsTrue(RowWith(Paint(View), Faces) >= 0);
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorWideChars.TestSurrogatePairEditing;
const
  Face = #$D83D#$DE00;
  Laugh = #$D83E#$DD23;
var
  Dir, Path: string;
  View: TEditorWindow;
  Grid: TTerminalGrid;
  Row, Col: Integer;
  K: Word;
  Ch: Char;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'faces.txt');
  TFile.WriteAllText(Path, 'a' + Face + Laugh + 'b', TEncoding.UTF8);
  View := OpenFile(Path, False);
  try
    Grid := Paint(View);
    Row := RowWith(Grid, 'a' + Face + Laugh + 'b');
    Assert.IsTrue(Row >= 0);
    Col := CaretCol(Grid, Row);
    Send(View, vkRight, #0);
    K := vkRight;
    Ch := #0;
    View.HandleInput(K, [ssShift], Ch);
    Assert.AreEqual(string(Face), View.SelectionText);
    Assert.AreEqual(Col + 3, CaretCol(Paint(View), Row));
    Send(View, vkLeft, #0);
    Assert.AreEqual(Col + 1, CaretCol(Paint(View), Row));
    Send(View, vkDelete, #0);
    Assert.IsTrue(RowWith(Paint(View), 'a' + Laugh + 'b') >= 0);
    Send(View, vkRight, #0);
    Send(View, vkBack, #0);
    Assert.IsTrue(Pos('ab', RowText(Paint(View), Row)) > 0);
    Assert.AreEqual(Col + 1, CaretCol(Paint(View), Row));
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorWideChars.TestLongWideLineScrollsByCells;
var
  Dir, Path: string;
  View: TEditorWindow;
  Grid: TTerminalGrid;
  Row: Integer;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'b.txt');
  TFile.WriteAllText(Path, StringOfChar(cZhong, 100) + sLineBreak, TEncoding.UTF8);
  View := OpenFile(Path, False);
  try
    Assert.IsTrue(View.DocReady, 'document loaded');
    Grid := Paint(View);
    Row := RowWith(Grid, cZhong);
    Assert.IsTrue(Row >= 0, 'line drawn');
    // 57 text cells hold 28 wide characters (56 cells); the 29th would be cut.
    Assert.AreEqual(28, CountChar(Grid, cZhong), 'start of the line');

    Send(View, vkEnd, #0);
    Grid := Paint(View);
    Assert.AreEqual(1 + 56, CaretCol(Grid, Row), 'caret after the last character, inside the text area');
    Assert.AreEqual(28, CountChar(Grid, cZhong), 'the line end is scrolled into view');

    Send(View, vkHome, #0);
    Grid := Paint(View);
    Assert.AreEqual(1, CaretCol(Grid, Row), 'Home scrolls back');
    Assert.AreEqual(28, CountChar(Grid, cZhong));
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorWideChars.TestClickLandsOnTheCharacterUnderTheCell;
var
  Dir, Path: string;
  View: TEditorWindow;
  Grid: TTerminalGrid;
  Row, TextStart: Integer;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'c.txt');
  TFile.WriteAllText(Path, cZhong + cWen + 'abc' + sLineBreak, TEncoding.UTF8);
  View := OpenFile(Path, False);
  try
    Assert.IsTrue(View.DocReady, 'document loaded');
    Grid := Paint(View);
    Row := RowWith(Grid, cZhong);
    Assert.IsTrue(Row >= 0, 'line drawn');
    TextStart := Pos(cZhong, RowText(Grid, Row)) - 1;

    View.HandleMouseDown(TextStart + 4, Row, []);
    View.HandleMouseUp;
    Grid := Paint(View);
    Assert.AreEqual(TextStart + 4, CaretCol(Grid, Row), 'first narrow character');

    View.HandleMouseDown(TextStart + 3, Row, []);
    View.HandleMouseUp;
    Grid := Paint(View);
    Assert.AreEqual(TextStart + 2, CaretCol(Grid, Row), 'second half of the second wide character');

    View.HandleMouseDown(TextStart + 20, Row, []);
    View.HandleMouseUp;
    Grid := Paint(View);
    Assert.AreEqual(TextStart + 4 + 3, CaretCol(Grid, Row), 'past the end of the line');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorWideChars.TestWordWrapKeepsEveryWideCharacter;
var
  Dir, Path: string;
  View: TEditorWindow;
  Grid: TTerminalGrid;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'd.txt');
  TFile.WriteAllText(Path, StringOfChar(cWen, 70) + sLineBreak + 'tail' + sLineBreak, TEncoding.UTF8);
  View := OpenFile(Path, True);
  try
    Assert.IsTrue(View.DocReady, 'document loaded');
    Send(View, vkF2, #0);
    Grid := Paint(View);
    Assert.AreEqual(70, CountChar(Grid, cWen), 'every character of the long line is on some row');
    Assert.IsTrue(RowWith(Grid, 'tail') >= 0, 'the next line follows the wrapped rows');
    // 57 cells hold 28 characters per row: 28 + 28 + 14.
    Assert.AreEqual(RowWith(Grid, cWen) + 3, RowWith(Grid, 'tail'), 'three rows for the long line');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorWideChars.TestTabSelectionKeepsTheSourceCharacter;
var
  Dir, Path: string;
  View: TEditorWindow;
  Grid: TTerminalGrid;
  Row, X: Integer;
  Key: Word;
  Ch: Char;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'tabs.txt');
  TFile.WriteAllText(Path, cZhong + #9 + 'X'#9'Y' + sLineBreak +
    '0123456789' + sLineBreak, TEncoding.UTF8);
  View := OpenFile(Path, False);
  try
    Grid := Paint(View);
    Row := RowWith(Grid, cZhong);
    Assert.IsTrue(Row >= 0);
    Assert.IsTrue(Grid[Row][9].CharValue = 'X');
    Assert.IsTrue(Grid[Row][17].CharValue = 'Y');
    View.HandleMouseDown(7, Row, []);
    View.HandleMouseUp;
    Assert.AreEqual(3, CaretCol(Paint(View), Row));
    Key := vkRight;
    Ch := #0;
    View.HandleInput(Key, [ssShift], Ch);
    Grid := Paint(View);
    Assert.AreEqual(9, CaretCol(Grid, Row));
    Assert.AreEqual(string(#9), View.SelectionText);
    for X := 3 to 8 do
    begin
      Assert.IsTrue(Grid[Row][X].CharValue = ' ');
      Assert.IsTrue(Grid[Row][X].BgColor <> Grid[Row][9].BgColor);
    end;
    Send(View, vkDown, #0);
    Assert.AreEqual(9, CaretCol(Paint(View), Row + 1));
    Send(View, vkUp, #0);
    Assert.AreEqual(9, CaretCol(Paint(View), Row));
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorWideChars.TestViewerWrapUsesConfiguredTabStops;
var
  Dir, Path: string;
  View: TEditorWindow;
  Grid: TTerminalGrid;
  Row, Saved: Integer;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'wrap.txt');
  TFile.WriteAllText(Path, 'a'#9'b' + StringOfChar('x', 51) + #9'z' + sLineBreak, TEncoding.UTF8);
  View := OpenFile(Path, True);
  Saved := GEditorTabWidth;
  try
    GEditorTabWidth := 4;
    Send(View, vkF2, #0);
    Grid := Paint(View);
    Row := RowWith(Grid, 'a   b');
    Assert.IsTrue(Row >= 0);
    Assert.IsTrue(Grid[Row + 1][5].CharValue = 'z');
    View.HandleMouseDown(5, Row + 1, []);
    View.HandleMouseUp;
    Assert.AreEqual(5, CaretCol(Paint(View), Row + 1));
    Send(View, vkUp, #0);
    Assert.AreEqual(5, CaretCol(Paint(View), Row));
  finally
    GEditorTabWidth := Saved;
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorWideChars.TestHorizontalScrollPreservesTabStops;
var
  Dir, Path: string;
  View: TEditorWindow;
  Grid: TTerminalGrid;
  Row: Integer;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'scroll.txt');
  TFile.WriteAllText(Path, StringOfChar('x', 60) + #9'Z' + sLineBreak, TEncoding.UTF8);
  View := OpenFile(Path, False);
  try
    Paint(View);
    Send(View, vkEnd, #0);
    Grid := Paint(View);
    Row := RowWith(Grid, 'x    Z');
    Assert.IsTrue(Row >= 0);
    Assert.AreEqual(57, CaretCol(Grid, Row));
    View.HandleMouseDown(56, Row, []);
    View.HandleMouseUp;
    Assert.AreEqual(56, CaretCol(Paint(View), Row));
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestEditorWideChars.TestGbkFileOpensDecoded;
var
  Dir, Path: string;
  View: TEditorWindow;
  Grid: TTerminalGrid;
  Enc: TEncoding;
  Row: Integer;
begin
  Dir := NewDir;
  Path := TPath.Combine(Dir, 'e.txt');
  Enc := TEncoding.GetEncoding(936);
  try
    TFile.WriteAllBytes(Path, Enc.GetBytes(cSimplified + ' ok'));
  finally
    Enc.Free;
  end;
  View := OpenFile(Path, True);
  try
    Assert.IsTrue(View.DocReady, 'document loaded');
    Grid := Paint(View);
    Row := RowWith(Grid, cZhong);
    Assert.IsTrue(Row >= 0, 'decoded text drawn');
    Assert.IsTrue(Pos(cSimplified + ' ok', StripWideFillers(RowText(Grid, Row))) > 0,
      'all characters decoded');
  finally
    View.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestEditorWideChars);

end.

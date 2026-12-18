unit TestEditorPainter;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestEditorPainter = class
  public
    [Test] procedure TextMarks;
    [Test] procedure Run;
  end;

implementation

uses
  System.SysUtils, System.UITypes,
  uTerminalTypes, uEditorPainter, uDisplaySettings;

procedure RunTests;
var
  Row: TTerminalRow;
begin
  SetLength(Row, 40);

  TEditorPainter.DrawTextLine(Row, 0, 20, 'Hello World', 1, TAlphaColors.White, TAlphaColors.Black);
  Assert.IsTrue(Row[0].CharValue = 'H', 'Char[0] should be H');
  Assert.IsTrue(Row[1].CharValue = 'e', 'Char[1] should be e');
  Assert.IsTrue(Row[10].CharValue = 'd', 'Char[10] should be d');
  Assert.IsTrue(Row[11].CharValue = ' ', 'Char[11] should be space');

  Writeln('TestEditorPainter passed successfully.');
end;

{ TTestEditorPainter }

procedure TTestEditorPainter.TextMarks;
var
  Row: TTerminalRow;
begin
  SetLength(Row, 10);
  TEditorPainter.DrawTextLine(Row, 1, 8, ' '#9'X'#$00A0#1, 1, 0, 0, GEditorTabWidth - 4, True, True);
  Assert.IsTrue(Row[1].CharValue = #$00B7);
  Assert.IsTrue(Row[2].CharValue = #$2192);
  Assert.IsTrue(Row[3].CharValue = ' ');
  Assert.IsTrue(Row[5].CharValue = 'X');
  Assert.IsTrue(Row[6].CharValue = #$00B0);
  Assert.IsTrue(Row[7].CharValue = #$25A1);
  Assert.IsTrue(Row[8].CharValue = #$00B6);

  TEditorPainter.DrawTextLine(Row, 1, 8, #9' ', 1, 0, 0, GEditorTabWidth - 1, True);
  Assert.IsTrue(Row[2].CharValue = #$00B7);
  Assert.IsTrue(Row[3].CharValue = ' ');
  TEditorPainter.DrawTextLine(Row, 1, 8, #9' ', 1, 0, 0, GEditorTabWidth - 1);
  Assert.IsTrue(Row[1].CharValue = ' ');
  Assert.IsTrue(Row[2].CharValue = ' ');
end;

procedure TTestEditorPainter.Run;
begin
  RunTests;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestEditorPainter);

end.

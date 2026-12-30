unit TestFilePositions;

{ Per-file Viewer/Editor positions (uFilePositions): the Viewer's line
  wrapping (F2) is kept with the position, written to fileposition.json,
  and a save from the Editor (fwwKeep) leaves it as the Viewer set it. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestFilePositions = class
  public
    [Test] procedure TestWordWrapKept;
    [Test] procedure TestShortenedFileStartsAtTop;
    [Test] procedure TestMissingSelectionAnchorKeepsView;
  end;

implementation

uses
  System.SysUtils, System.IOUtils,
  uConfigLocation, uFilePositions;

const
  cUri = 'file:///Z:/mtn2-test/wrapped-notes.txt';
  cOther = 'file:///Z:/mtn2-test/never-opened.txt';

procedure TTestFilePositions.TestShortenedFileStartsAtTop;
var
  Pos: TFilePosition;
begin
  Pos := Default(TFilePosition);
  Pos.TopLine := 5;
  Pos.LeftCol := 12;
  Pos.CursorRow := 2;
  Pos.CursorCol := 15;
  Pos.HasSelection := True;
  Pos.WordWrap := fwwOn;
  Pos.CheckRows(5);
  Assert.IsTrue((Pos.TopLine = 0) and (Pos.LeftCol = 0));
  Assert.IsTrue((Pos.CursorRow = 0) and (Pos.CursorCol = 0));
  Assert.IsFalse(Pos.HasSelection);
  Assert.IsTrue(Pos.WordWrap = fwwOn);

  Pos.TopLine := 1;
  Pos.CursorRow := 5;
  Pos.CheckRows(5);
  Assert.IsTrue((Pos.TopLine = 0) and (Pos.CursorRow = 0));
end;

procedure TTestFilePositions.TestMissingSelectionAnchorKeepsView;
var
  Pos: TFilePosition;
begin
  Pos := Default(TFilePosition);
  Pos.TopLine := 2;
  Pos.CursorRow := 4;
  Pos.HasSelection := True;
  Pos.SelAnchorRow := 5;
  Pos.CheckRows(6);
  Assert.IsTrue(Pos.HasSelection);
  Pos.CheckRows(5);
  Assert.IsFalse(Pos.HasSelection);
  Assert.IsTrue((Pos.TopLine = 2) and (Pos.CursorRow = 4));
end;

procedure TTestFilePositions.TestWordWrapKept;
var
  Path, Original: string;
  HadOriginal: Boolean;
  Pos: TFilePosition;
begin
  Path := GetConfigFilePath('fileposition.json');
  HadOriginal := TFile.Exists(Path);
  if HadOriginal then
    Original := TFile.ReadAllText(Path, TEncoding.UTF8);
  try
    SaveFilePosition(cUri, 10, 0, 12, 3, False, 0, 0, fwwOn);
    Assert.IsTrue(TryGetFilePosition(cUri, Pos), 'saved');
    Assert.IsTrue(Pos.WordWrap = fwwOn, 'Viewer: wrapping on');
    Assert.IsTrue(TFile.ReadAllText(Path, TEncoding.UTF8).Contains('"wordWrap":true'),
      'written to fileposition.json');

    SaveFilePosition(cUri, 40, 0, 45, 1, False, 0, 0);
    Assert.IsTrue(TryGetFilePosition(cUri, Pos), 'saved again');
    Assert.AreEqual(45, Pos.CursorRow, 'Editor: the position moves');
    Assert.IsTrue(Pos.WordWrap = fwwOn, 'Editor: the Viewer''s wrapping stays');

    SaveFilePosition(cUri, 40, 0, 45, 1, False, 0, 0, fwwKeep, fwwOn);
    Assert.IsTrue(TFile.ReadAllText(Path, TEncoding.UTF8).Contains('"editorWrap":true'));
    SaveFilePosition(cUri, 40, 0, 45, 1, False, 0, 0, fwwOff);
    Assert.IsTrue(TryGetFilePosition(cUri, Pos) and (Pos.WordWrap = fwwOff),
      'Viewer: wrapping off');
    Assert.IsTrue(Pos.EditorWrap = fwwOn, 'Editor wrap is independent of viewer wrap');
    Assert.IsTrue(TFile.ReadAllText(Path, TEncoding.UTF8).Contains('"wordWrap":false'),
      'off is written too');

    Assert.IsFalse(TryGetFilePosition(cOther, Pos), 'no entry');
    Assert.IsTrue(Pos.WordWrap = fwwKeep, 'no entry: no saved wrapping');
  finally
    if HadOriginal then
      TFile.WriteAllText(Path, Original, TEncoding.UTF8)
    else if TFile.Exists(Path) then
      TFile.Delete(Path);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestFilePositions);

end.

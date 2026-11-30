unit TestEditorSaveSafety;

{ Saving never drops edits and never replaces what the user did not touch
  without saying so. }

interface

uses
  System.SysUtils, DUnitX.TestFramework, uEditorDoc;

type
  [TestFixture]
  TTestEditorSaveSafety = class
  private
    FPath: string;
    FDoc: TEditorDoc;
    procedure Open(const ABytes: TBytes);
    procedure Save(ARawBytes: Boolean);
    function OnDisk: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure LineEditsSurviveSavingFromTheHexView;
    [Test] procedure ByteEditsSurviveSavingFromTheTextView;
    [Test] procedure CharactersTheEncodingCannotHoldAreNotSaved;
    [Test] procedure UnreadableBytesAreReportedBeforeTheyChange;
    [Test] procedure FileChangedOnDiskIsNotOverwrittenAtOnce;
    [Test] procedure CompareWindowDoesNotOverwriteAChangedFile;
  end;

implementation

uses
  System.Classes, System.IOUtils, System.UITypes,
  uVfsTypes, uTextEncoding, uFileVfs, uDiffViewer;

procedure Pump(const ADone: TFunc<Boolean>; const AWhat: string);
var
  Limit: UInt64;
begin
  Limit := TThread.GetTickCount64 + 10000;
  while not ADone() do
  begin
    CheckSynchronize(20);
    if TThread.GetTickCount64 > Limit then
      Assert.Fail('timeout: ' + AWhat);
  end;
end;

// Lets queued work finish when there is no state to wait for.
procedure Settle;
var
  Limit: UInt64;
begin
  Limit := TThread.GetTickCount64 + 500;
  while TThread.GetTickCount64 < Limit do
    CheckSynchronize(20);
end;

procedure TTestEditorSaveSafety.Setup;
begin
  FPath := TPath.Combine(TPath.GetTempPath, 'mtn2-save-' + TPath.GetGUIDFileName(False));
end;

procedure TTestEditorSaveSafety.TearDown;
begin
  FreeAndNil(FDoc);
  if TFile.Exists(FPath) then
    TFile.Delete(FPath);
end;

procedure TTestEditorSaveSafety.Open(const ABytes: TBytes);
begin
  TFile.WriteAllBytes(FPath, ABytes);
  FDoc := TEditorDoc.Create;
  FDoc.OpenAsync(PathToFileUri(FPath), True);
  Pump(function: Boolean begin Result := FDoc.Ready and not FDoc.Loading end, 'open');
end;

procedure TTestEditorSaveSafety.Save(ARawBytes: Boolean);
begin
  FDoc.SaveAsync(ARawBytes);
  Pump(function: Boolean begin Result := not FDoc.Saving end, 'save');
end;

function TTestEditorSaveSafety.OnDisk: string;
begin
  Result := TEncoding.ANSI.GetString(TFile.ReadAllBytes(FPath));
end;

procedure TTestEditorSaveSafety.LineEditsSurviveSavingFromTheHexView;
var
  Err: string;
begin
  Open(TEncoding.ASCII.GetBytes('old'));
  FDoc.SetLine(0, 'new text');
  Assert.IsTrue(FDoc.SwitchRepresentation(True, Err), Err);
  Assert.AreEqual(8, FDoc.ByteCount);
  Save(True);
  Assert.AreEqual('new text', OnDisk);
  Assert.IsFalse(FDoc.Dirty);
end;

procedure TTestEditorSaveSafety.ByteEditsSurviveSavingFromTheTextView;
var
  Err: string;
begin
  Open(TEncoding.ASCII.GetBytes('abc'));
  FDoc.SetByte(0, Ord('X'));
  Assert.IsTrue(FDoc.SwitchRepresentation(False, Err), Err);
  Assert.AreEqual('Xbc', FDoc.GetLine(0));
  Save(False);
  Assert.AreEqual('Xbc', OnDisk);
end;

procedure TTestEditorSaveSafety.CharactersTheEncodingCannotHoldAreNotSaved;
begin
  Open(TEncoding.ASCII.GetBytes('abc'));
  Assert.IsTrue(FDoc.ApplyEncoding(tfeAnsi, False));
  // A surrogate pair, which no ANSI code page holds.
  FDoc.SetLine(0, 'a' + #$D83D#$DE00);
  Save(False);
  // ANSI files are written with the default encoding, UTF-8 on Linux.
  if TEncoding.Default.CodePage = 65001 then
  begin
    Assert.AreEqual('', FDoc.Error);
    Assert.AreEqual('a' + #$D83D#$DE00,
      TEncoding.UTF8.GetString(TFile.ReadAllBytes(FPath)));
    Exit;
  end;
  Assert.AreNotEqual('', FDoc.Error);
  Assert.IsTrue(FDoc.Dirty);
  Assert.AreEqual('abc', OnDisk);
  Save(False);
  Assert.AreEqual('abc', OnDisk, 'repeating the save does not force it');
end;

procedure TTestEditorSaveSafety.UnreadableBytesAreReportedBeforeTheyChange;
var
  Original: TBytes;
begin
  // A UTF-8 byte order mark followed by a byte that is not UTF-8.
  Original := TBytes.Create($EF, $BB, $BF, Ord('a'), $FF, Ord('b'));
  Open(Original);
  Save(False);
  Assert.AreNotEqual('', FDoc.Error);
  Assert.AreEqual(Length(Original), Length(TFile.ReadAllBytes(FPath)));
  Save(False);
  Assert.AreEqual('', FDoc.Error, 'the second save goes through');
end;

procedure TTestEditorSaveSafety.FileChangedOnDiskIsNotOverwrittenAtOnce;
begin
  Open(TEncoding.ASCII.GetBytes('abc'));
  Settle;
  FDoc.SetLine(0, 'mine');
  TFile.WriteAllText(FPath, 'written elsewhere');
  Save(False);
  Assert.AreNotEqual('', FDoc.Error);
  Assert.IsTrue(FDoc.Dirty);
  Assert.AreEqual('written elsewhere', OnDisk);
  Save(False);
  Assert.AreEqual('mine', OnDisk);
end;

procedure TTestEditorSaveSafety.CompareWindowDoesNotOverwriteAChangedFile;
var
  Viewer: TDiffViewer;
  Other: string;

  procedure Press(AKey: Word);
  var
    Key: Word;
    Ch: Char;
  begin
    Key := AKey;
    Ch := #0;
    Viewer.HandleInput(Key, [], Ch);
    Settle;
  end;

begin
  Other := FPath + '.right';
  TFile.WriteAllText(FPath, 'left');
  TFile.WriteAllText(Other, 'right');
  Viewer := TDiffViewer.Create(nil);
  try
    Viewer.Open(PathToFileUri(FPath), PathToFileUri(Other), 'a', 'b',
      TFileVirtualFileSystem.Create, nil);
    Pump(function: Boolean begin Result := Viewer.Visible end, 'compare');
    Press(vkRight);
    TFile.WriteAllText(Other, 'written elsewhere');
    Press(vkF2);
    Assert.AreEqual('written elsewhere', TFile.ReadAllText(Other));
    Press(vkF2);
    Assert.AreEqual('left', TFile.ReadAllText(Other));
  finally
    Viewer.Free;
    TFile.Delete(Other);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestEditorSaveSafety);

end.

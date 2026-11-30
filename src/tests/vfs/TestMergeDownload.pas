unit TestMergeDownload;

{ A downloaded folder is merged into the one that has its name: what only the
  existing folder holds exists nowhere else. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestMergeDownload = class
  private
    FRoot, FStaged, FDest: string;
    procedure Put(const AFolder, AName, AText: string);
    function Text(const AName: string): string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure MergeKeepsWhatOnlyTheDestinationHolds;
    [Test] procedure MergeRefusesAFileOverAFolder;
    [Test] procedure SftpNamesAreTakenLiterally;
    [Test] procedure SftpNameThatCannotBeQuotedIsRejected;
    [Test] procedure SftpSkippedItemsAreRecognised;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, uVfsUtils, uSftpVfs;

procedure TTestMergeDownload.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, 'MTN2_TestMergeDownload_' +
    TGUID.NewGuid.ToString);
  FStaged := TPath.Combine(FRoot, 'staged');
  FDest := TPath.Combine(FRoot, 'dest');
  TDirectory.CreateDirectory(FStaged);
  TDirectory.CreateDirectory(FDest);
end;

procedure TTestMergeDownload.TearDown;
begin
  DeletePathTree(FRoot);
end;

procedure TTestMergeDownload.Put(const AFolder, AName, AText: string);
var
  Path: string;
begin
  Path := TPath.Combine(AFolder, AName);
  TDirectory.CreateDirectory(ExtractFileDir(Path));
  TFile.WriteAllText(Path, AText);
end;

function TTestMergeDownload.Text(const AName: string): string;
begin
  Result := TFile.ReadAllText(TPath.Combine(FDest, AName));
end;

procedure TTestMergeDownload.MergeKeepsWhatOnlyTheDestinationHolds;
var
  Err: string;
begin
  Put(FDest, 'mine.txt', 'mine');
  Put(FDest, TPath.Combine('sub', 'deep.txt'), 'deep');
  Put(FDest, 'both.txt', 'old');
  Put(FStaged, 'both.txt', 'new');
  Put(FStaged, TPath.Combine('sub', 'added.txt'), 'added');

  Assert.IsTrue(MergeTreeInto(FStaged, FDest, Err), Err);

  Assert.AreEqual('mine', Text('mine.txt'));
  Assert.AreEqual('deep', Text(TPath.Combine('sub', 'deep.txt')));
  Assert.AreEqual('new', Text('both.txt'));
  Assert.AreEqual('added', Text(TPath.Combine('sub', 'added.txt')));
  Assert.IsFalse(TDirectory.Exists(FStaged), 'the staged folder is consumed');
end;

procedure TTestMergeDownload.MergeRefusesAFileOverAFolder;
var
  Err: string;
begin
  Put(FDest, TPath.Combine('item', 'inside.txt'), 'inside');
  Put(FStaged, 'item', 'a file');

  Assert.IsFalse(MergeTreeInto(FStaged, FDest, Err));

  Assert.AreNotEqual('', Err);
  Assert.AreEqual('inside', Text(TPath.Combine('item', 'inside.txt')));
end;

procedure TTestMergeDownload.SftpNamesAreTakenLiterally;
begin
  // Unquoted, 'f[1]' also names 'f1'.
  Assert.AreEqual('"/tmp/f[1].txt"', QuoteRemotePath('/tmp/f[1].txt'));
  Assert.AreEqual('"/tmp/a*b?"', QuoteRemotePath('/tmp/a*b?'));
  Assert.AreEqual('''/tmp/say "hi".txt''', QuoteRemotePath('/tmp/say "hi".txt'));
  Assert.AreEqual('"/tmp/o''k"', QuoteRemotePath('/tmp/o''k'));
end;

procedure TTestMergeDownload.SftpNameThatCannotBeQuotedIsRejected;
begin
  // A lone quote makes sftp refuse the line.
  Assert.AreEqual('"', QuoteRemotePath('/tmp/a\b'));
  Assert.AreEqual('"', QuoteRemotePath('/tmp/o''k "x"'));
  Assert.AreEqual('"', QuoteRemotePath('/tmp/a'#10'rm b'));
end;

procedure TTestMergeDownload.SftpSkippedItemsAreRecognised;
begin
  Assert.IsTrue(SftpOutputSkippedItems(
    'sftp> get -r "/a"'#10'download "/a/link": not a regular file'#10));
  Assert.IsFalse(SftpOutputSkippedItems('sftp> get -r "/a"'#10));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestMergeDownload);

end.

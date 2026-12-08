unit TestSafePath;

{ Name helpers that accept the control characters a Linux file name may
  carry (SafeFileName, SafeExtension, SafeDirectoryName in uVfsTypes). }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestSafePath = class
  public
    [Test] procedure TestPlainPathsFollowTPath;
    [Test] procedure TestEmptyPathHasNoDirectory;
    [Test] procedure TestControlCharsInTheName;
    [Test] procedure TestControlCharsWithoutExtensionOrFolder;
    [Test] procedure TestCombineWithControlChars;
    [Test] procedure TestJoinedUriWithControlChars;
    [Test] procedure NoExtensionMarkHelpers;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, uPlatformPaths, uVfsTypes;

const
  cOdd = 'a' + #11 + 'b' + #31 + 'c';

procedure TTestSafePath.TestPlainPathsFollowTPath;
const
  Paths: array[0..3] of string = ('/home/user/doc.txt', 'name.tar.gz', '/etc', 'dir/.hidden');
var
  P: string;
begin
  for P in Paths do
  begin
    Assert.AreEqual(TPath.GetFileName(P), SafeFileName(P), P);
    Assert.AreEqual(TPath.GetExtension(P), SafeExtension(P), P);
    Assert.AreEqual(TPath.GetDirectoryName(P), SafeDirectoryName(P), P);
  end;
end;

procedure TTestSafePath.TestEmptyPathHasNoDirectory;
begin
  // A virtual URI such as sys://folders has no local path; TPath.GetDirectoryName raises on it.
  Assert.AreEqual('', SafeDirectoryName(''));
  Assert.AreEqual('', SafeDirectoryName('   '));
end;

procedure TTestSafePath.TestControlCharsInTheName;
var
  Path: string;
begin
  Path := '/data/work/' + cOdd + '.txt';
  Assert.AreEqual(cOdd + '.txt', SafeFileName(Path));
  Assert.AreEqual('.txt', SafeExtension(Path));
  Assert.AreEqual('/data/work', SafeDirectoryName(Path));
end;

procedure TTestSafePath.TestControlCharsWithoutExtensionOrFolder;
begin
  Assert.AreEqual(cOdd, SafeFileName('/' + cOdd));
  Assert.AreEqual('', SafeExtension('/dir/' + cOdd));
  Assert.AreEqual('/', SafeDirectoryName('/' + cOdd));
  Assert.AreEqual('', SafeDirectoryName(cOdd));
end;

procedure TTestSafePath.TestCombineWithControlChars;
begin
  Assert.AreEqual(TPath.Combine('/data', 'x.txt'), SafeCombinePath('/data', 'x.txt'));
  Assert.AreEqual('/data' + PathDelim + cOdd, SafeCombinePath('/data', cOdd));
  Assert.AreEqual('/data/' + cOdd, SafeCombinePath('/data/', cOdd));
  Assert.AreEqual('/abs/' + cOdd, SafeCombinePath('/data', '/abs/' + cOdd));
end;

procedure TTestSafePath.NoExtensionMarkHelpers;
begin
  Assert.IsTrue(NameMarksNoExtension('AquaSnap Pro 1.24.1 Portable.'),
    'a trailing dot marks no extension');
  Assert.IsFalse(NameMarksNoExtension('AquaSnap Pro 1.24.1 Portable'),
    'without the mark the last dot is an extension');
  Assert.IsFalse(NameMarksNoExtension('.'), 'dot alone is not a mark');
  Assert.IsFalse(NameMarksNoExtension('..'), 'parent is not a mark');
  Assert.AreEqual('AquaSnap Pro 1.24.1 Portable',
    StripNoExtensionMark('AquaSnap Pro 1.24.1 Portable.'),
    'the mark is removed for display');
  Assert.AreEqual('AquaSnap Pro 1.24.1 Portable',
    DialogNameFromDiskName('AquaSnap Pro 1.24.1 Portable.'),
    'the dialog does not show the mark');
  Assert.AreEqual('report.pdf', DialogNameFromDiskName('report.pdf'),
    'a normal name is unchanged');
  Assert.AreEqual('AquaSnap Pro 1.24.1 Portable.',
    DiskNameFromDialogName('AquaSnap Pro 1.24.1 Portable',
      'AquaSnap Pro 1.24.1 Portable.'),
    'confirm puts the mark back when the source had it');
  Assert.AreEqual('plain',
    DiskNameFromDialogName('plain', 'AquaSnap Pro 1.24.1 Portable.'),
    'a typed name without dots needs no mark');
  Assert.AreEqual('report.pdf',
    DiskNameFromDialogName('report.pdf', 'report.pdf'),
    'a source without the mark stays as typed');
  Assert.AreEqual('.1 Portable', SafeExtension('AquaSnap Pro 1.24.1 Portable'),
    'a space in the extension is still an extension');
end;

procedure TTestSafePath.TestJoinedUriWithControlChars;
var
  Uri: string;
begin
  // Windows rejects control characters in a path; only Posix keeps them.
  if not PlatformPosixPaths then
  begin
    Assert.Pass;
    Exit;
  end;
  Uri := JoinFileUri(PathToFileUri('/data/work'), cOdd + '.txt');
  Assert.AreEqual(cOdd + '.txt', SafeFileName(FileUriToPath(Uri)));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSafePath);

end.

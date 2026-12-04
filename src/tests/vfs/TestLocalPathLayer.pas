unit TestLocalPathLayer;

{ Local path rules that differ between Windows and Posix systems: roots,
  absolute paths, case sensitivity of keys. The
  expectations follow PlatformPosixPaths, so the same fixture runs on both. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestLocalPathLayer = class
  public
    [Test] procedure RootOfAbsolutePath;
    [Test] procedure RelativePathHasNoRoot;
    [Test] procedure AbsolutePathDetection;
    [Test] procedure PathKeyFollowsFileSystemCase;
    [Test] procedure SamePathFollowsFileSystemCase;
    [Test] procedure PosixLinkTargetTurnsRelativeAndBack;
    [Test] procedure WindowsLinkTargetTurnsRelativeAndBack;
    [Test] procedure LinkTargetOnAnotherDriveHasNoRelativeForm;
  end;

implementation

uses
  System.SysUtils, System.IOUtils,
  uPlatformPaths, uVfsTypes;

procedure TTestLocalPathLayer.RootOfAbsolutePath;
begin
  if PlatformPosixPaths then
  begin
    Assert.AreEqual('/', LocalPathRootOf('/home/user/doc'));
    Assert.AreEqual('/', LocalPathRootOf('/'));
  end
  else
  begin
    Assert.AreEqual('C:', LocalPathRootOf('C:\Work\doc'));
    Assert.AreEqual('\\host\share', LocalPathRootOf('\\host\share\dir'));
  end;
end;

procedure TTestLocalPathLayer.RelativePathHasNoRoot;
begin
  Assert.AreEqual('', LocalPathRootOf('sub' + PathDelim + 'file.txt'));
  Assert.AreEqual('', LocalPathRootOf(''));
end;

procedure TTestLocalPathLayer.AbsolutePathDetection;
begin
  Assert.IsFalse(IsLocalAbsolutePath(''));
  Assert.IsFalse(IsLocalAbsolutePath('sub' + PathDelim + 'file.txt'));
  if PlatformPosixPaths then
  begin
    Assert.IsTrue(IsLocalAbsolutePath('/usr/bin'));
    Assert.IsFalse(IsLocalAbsolutePath('C:\Work'));
  end
  else
  begin
    Assert.IsTrue(IsLocalAbsolutePath('C:\Work'));
    Assert.IsTrue(IsLocalAbsolutePath('\\host\share\dir'));
    Assert.IsFalse(IsLocalAbsolutePath('/usr/bin'));
  end;
end;

procedure TTestLocalPathLayer.PathKeyFollowsFileSystemCase;
begin
  if PlatformPosixPaths then
    Assert.IsFalse(LocalPathKey('/tmp/A.zip') = LocalPathKey('/tmp/a.zip'))
  else
    Assert.AreEqual(LocalPathKey('C:\Tmp\A.zip'), LocalPathKey('c:\tmp\a.zip'));
end;

procedure TTestLocalPathLayer.SamePathFollowsFileSystemCase;
begin
  if PlatformPosixPaths then
  begin
    Assert.IsFalse(SameLocalPath('/tmp/Dir', '/tmp/dir'));
    Assert.IsTrue(SameLocalPath('/tmp/dir', '/tmp/dir'));
  end
  else
  begin
    Assert.IsTrue(SameLocalPath('C:\Tmp\Dir', 'c:\tmp\dir'));
    Assert.IsFalse(SameLocalPath('C:\Tmp\Dir', 'C:\Tmp\Other'));
  end;
end;

procedure TTestLocalPathLayer.PosixLinkTargetTurnsRelativeAndBack;
var
  Rel: string;
begin
  Assert.IsTrue(RelativeLinkTargetFor('/srv/jail/bin/sh', '/srv/jail/lib/libc.so', True, Rel));
  Assert.AreEqual('../lib/libc.so', Rel, 'up to the common folder, then down');
  Assert.IsTrue(RelativeLinkTargetFor('/srv/jail/bin/sh', '/srv/jail/bin/busybox', True, Rel));
  Assert.AreEqual('busybox', Rel, 'a neighbour is its name');
  Assert.IsTrue(RelativeLinkTargetFor('/srv/jail/bin/sh', '/srv/jail/bin', True, Rel));
  Assert.AreEqual('.', Rel, 'the link folder itself');
  Assert.IsTrue(RelativeLinkTargetFor('/a/b/c/link', '/x', True, Rel));
  Assert.AreEqual('../../../x', Rel);
  Assert.IsTrue(RelativeLinkTargetFor('/srv/jail/bin/sh', '../lib/./x/../libc.so', True, Rel));
  Assert.AreEqual('../lib/libc.so', Rel, 'a relative target is folded');
  Assert.IsTrue(RelativeLinkTargetFor('/srv/Jail/bin/sh', '/srv/jail/lib', True, Rel));
  Assert.AreEqual('../../jail/lib', Rel, 'Posix names differ by case');
  Assert.AreEqual('/srv/jail/lib/libc.so',
    AbsoluteLinkTargetFor('/srv/jail/bin/sh', '../lib/libc.so', True));
  Assert.AreEqual('/etc/passwd', AbsoluteLinkTargetFor('/srv/jail/bin/sh', '/etc//./passwd', True));
  Assert.AreEqual('/', AbsoluteLinkTargetFor('/bin/sh', '../../..', True), '.. stops at the root');
  Assert.AreEqual('', AbsoluteLinkTargetFor('bin/sh', 'x', True), 'the link path must be absolute');
end;

procedure TTestLocalPathLayer.WindowsLinkTargetTurnsRelativeAndBack;
var
  Rel: string;
begin
  Assert.IsTrue(RelativeLinkTargetFor('D:\Work\project\bin\app.exe', 'd:\work\Project\lib\x.dll', False, Rel));
  Assert.AreEqual('..\lib\x.dll', Rel, 'Windows names match in any case');
  Assert.IsTrue(RelativeLinkTargetFor('D:\Work\project\link', 'D:/Work/project/sub/file', False, Rel));
  Assert.AreEqual('sub\file', Rel, 'forward slashes are delimiters too');
  Assert.IsTrue(RelativeLinkTargetFor('\\host\share\a\link', '\\host\share\b\c', False, Rel));
  Assert.AreEqual('..\b\c', Rel, 'within one share');
  Assert.IsTrue(RelativeLinkTargetFor('D:\Work\link', '\Tools\app.exe', False, Rel));
  Assert.AreEqual('..\Tools\app.exe', Rel, 'a rooted target takes the drive of the link');
  Assert.AreEqual('D:\Work\lib\x.dll', AbsoluteLinkTargetFor('D:\Work\bin\link', '..\lib\x.dll', False));
  Assert.AreEqual('D:\', AbsoluteLinkTargetFor('D:\Work\link', '..\..', False));
  Assert.AreEqual('', AbsoluteLinkTargetFor('D:\Work\link', 'C:name', False),
    'a drive-relative target has no place');
end;

procedure TTestLocalPathLayer.LinkTargetOnAnotherDriveHasNoRelativeForm;
var
  Rel: string;
begin
  Assert.IsFalse(RelativeLinkTargetFor('D:\Work\link', 'C:\Tools\app.exe', False, Rel));
  Assert.IsFalse(RelativeLinkTargetFor('D:\Work\link', '\\host\share\x', False, Rel));
  Assert.IsFalse(RelativeLinkTargetFor('\\host\share\link', '\\host\other\x', False, Rel));
  Assert.IsFalse(RelativeLinkTargetFor('D:\Work\link', '', False, Rel), 'an empty target');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestLocalPathLayer);

end.

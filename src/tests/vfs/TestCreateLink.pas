unit TestCreateLink;

{ Spike/regression for uLinkUtils: exercises symlink (file + dir), hardlink,
  and junction creation against real Win32 APIs in a scratch temp directory.
  Symlink creation without Developer Mode/elevation is expected to fail with
  a clean error (not a crash) - that path is reported, not treated as a
  hard failure of the run. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestCreateLink = class
  public
    [SetupFixture] procedure SetupFixture;
    [TearDownFixture] procedure TearDownFixture;
    [Test] procedure TestHardlink;
    [Test] procedure TestSymlinkFile;
    [Test] procedure TestSymlinkDir;
    [Test] procedure TestJunction;
    [Test] procedure TestSuggestedLinkType;
    [Test] procedure TestCopyLinkNode;
    [Test] procedure LinkTargetIsChangedInPlace;
    [Test] procedure TestOverwriteKeepsTheFile;
    [Test] procedure TestOverwriteReplacesAnEmptyDirectory;
  end;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  uTextEncoding,
  uVfsTypes,
  uPlatformPaths,
  uLinkUtils;

var
  GRoot: string;

procedure ReportOptional(ASucceeded: Boolean; const AWhat: string; const AError: TVfsError);
begin
  if ASucceeded then
    Writeln('  [PASS] ', AWhat)
  else
    Writeln('  [SKIP] ', AWhat, ' — ', AError.Message,
      ' (expected without Developer Mode/elevation on some systems)');
end;

procedure TestHardlink;
var
  SrcFile, LinkFile: string;
  Err: TVfsError;
  Ok: Boolean;
begin
  SrcFile := TPath.Combine(GRoot, 'source.txt');
  LinkFile := TPath.Combine(GRoot, 'hardlink.txt');
  TFile.WriteAllText(SrcFile, 'hello');
  Ok := CreateFileLink(LinkFile, SrcFile, lkHardlink, Err);
  Assert.IsTrue(Ok, 'CreateFileLink(lkHardlink) succeeds');
  if Ok then
  begin
    Assert.IsTrue(TFile.Exists(LinkFile), 'hardlink target file exists');
    Assert.IsTrue(TFile.ReadAllText(LinkFile) = 'hello', 'hardlink content matches source');
  end
  else
    Writeln('    error: ', Err.Message);
end;

procedure TestSymlinkFile;
var
  SrcFile, LinkFile: string;
  Err: TVfsError;
  Ok: Boolean;
begin
  SrcFile := TPath.Combine(GRoot, 'source.txt');
  LinkFile := TPath.Combine(GRoot, 'symlink.txt');
  Ok := CreateFileLink(LinkFile, SrcFile, lkSymlinkFile, Err);
  ReportOptional(Ok, 'CreateFileLink(lkSymlinkFile)', Err);
  if Ok then
    Assert.IsTrue(TFile.Exists(LinkFile), 'symlink target resolves');
end;

procedure TestSymlinkDir;
var
  SrcDir, LinkDir: string;
  Err: TVfsError;
  Ok: Boolean;
begin
  SrcDir := TPath.Combine(GRoot, 'srcdir');
  LinkDir := TPath.Combine(GRoot, 'symlinkdir');
  TDirectory.CreateDirectory(SrcDir);
  TFile.WriteAllText(TPath.Combine(SrcDir, 'inside.txt'), 'x');
  Ok := CreateFileLink(LinkDir, SrcDir, lkSymlinkDir, Err);
  ReportOptional(Ok, 'CreateFileLink(lkSymlinkDir)', Err);
  if Ok then
    Assert.IsTrue(TFile.Exists(TPath.Combine(LinkDir, 'inside.txt')), 'symlink dir resolves to contents');
end;

procedure TestJunction;
var
  SrcDir, LinkDir: string;
  Err: TVfsError;
  Ok: Boolean;
begin
  SrcDir := TPath.Combine(GRoot, 'srcdir');
  LinkDir := TPath.Combine(GRoot, 'junctiondir');
  Ok := CreateFileLink(LinkDir, SrcDir, lkJunction, Err);
  if PlatformPosixPaths then
  begin
    // Junctions exist only on Windows.
    Assert.IsFalse(Ok, 'a junction is refused');
    Assert.AreEqual(Ord(vecNotSupported), Ord(Err.Code), 'as not supported');
    Exit;
  end;
  Assert.IsTrue(Ok, 'CreateFileLink(lkJunction) succeeds');
  if Ok then
    Assert.IsTrue(TFile.Exists(TPath.Combine(LinkDir, 'inside.txt')), 'junction resolves to contents')
  else
    Writeln('    error: ', Err.Message);
end;

procedure TestCopyLinkNode;
var
  SrcDir, LinkDir, CopyDir, NotLink: string;
  Err: TVfsError;
  Kind: TLinkKind;
begin
  if PlatformPosixPaths then
    Kind := lkSymlinkDir
  else
    Kind := lkJunction;
  SrcDir := TPath.Combine(GRoot, 'copylink_target');
  LinkDir := TPath.Combine(GRoot, 'copylink_src');
  CopyDir := TPath.Combine(GRoot, 'copylink_dst');
  TDirectory.CreateDirectory(SrcDir);
  TFile.WriteAllText(TPath.Combine(SrcDir, 'inside.txt'), 'x');
  Assert.IsTrue(CreateFileLink(LinkDir, SrcDir, Kind, Err), 'link is created');
  Assert.IsTrue(IsRecreatableLink(LinkDir), 'a link is recognised');
  Assert.IsFalse(IsRecreatableLink(SrcDir), 'a plain folder is not a link');

  Assert.IsTrue(CopyLinkNode(LinkDir, CopyDir, False, Err), 'link is recreated');
  Assert.IsTrue(IsRecreatableLink(CopyDir), 'the copy is a link, not a folder copy');
  Assert.IsTrue(TFile.Exists(TPath.Combine(CopyDir, 'inside.txt')), 'the copy points at the same target');

  Assert.IsFalse(CopyLinkNode(LinkDir, CopyDir, False, Err), 'an existing destination is refused');
  Assert.AreEqual(Ord(vecAlreadyExists), Ord(Err.Code), 'as already exists');
  Assert.IsTrue(CopyLinkNode(LinkDir, CopyDir, True, Err), 'an existing destination is replaced');
  Assert.IsTrue(IsRecreatableLink(CopyDir), 'the replacement is a link');

  Assert.IsTrue(DeleteLinkNode(CopyDir, Err), 'the link is removed');
  Assert.IsFalse(IsRecreatableLink(CopyDir) or TDirectory.Exists(CopyDir), 'the link is gone');
  Assert.IsTrue(TFile.Exists(TPath.Combine(SrcDir, 'inside.txt')), 'removing the link keeps its target');

  NotLink := TPath.Combine(GRoot, 'copylink_plain.txt');
  TFile.WriteAllText(NotLink, 'x');
  Assert.IsFalse(CopyLinkNode(NotLink, TPath.Combine(GRoot, 'copylink_none'), False, Err),
    'a plain file is not copied as a link');
  Assert.IsTrue(TFile.Exists(TPath.Combine(SrcDir, 'inside.txt')), 'the target is untouched');

  TFile.WriteAllText(NotLink, 'old');
  Assert.IsTrue(CopyLinkNode(LinkDir, NotLink, True, Err), 'a file is replaced by the link');
  Assert.IsTrue(IsRecreatableLink(NotLink), 'the file name is now a link');
  Assert.IsFalse(TFile.Exists(NotLink + '.mtnhold') or TDirectory.Exists(NotLink + '.mtnhold'),
    'the previous file is not left beside it');
  Assert.IsTrue(DeleteLinkNode(NotLink, Err), 'the link is removed');
end;

procedure TestLinkTargetIsChangedInPlace;
var
  OldDir, NewDir, Link, Target, Rel: string;
  Err: TVfsError;
  Kind, ReadKind: TLinkKind;
begin
  if PlatformPosixPaths then
    Kind := lkSymlinkDir
  else
    Kind := lkJunction;
  OldDir := TPath.Combine(GRoot, 'retarget_old');
  NewDir := TPath.Combine(GRoot, 'retarget_new');
  Link := TPath.Combine(GRoot, 'retarget_link');
  TDirectory.CreateDirectory(OldDir);
  TDirectory.CreateDirectory(NewDir);
  TFile.WriteAllText(TPath.Combine(NewDir, 'new.txt'), 'x');
  Assert.IsTrue(CreateFileLink(Link, OldDir, Kind, Err), 'link is created');

  Assert.IsTrue(SetLinkTarget(Link, NewDir, Err), 'the target is changed: ' + Err.Message);
  Assert.IsTrue(ReadLinkInfo(Link, Target, ReadKind), 'still a link');
  Assert.IsTrue(SameLocalPath(NewDir, Target), 'it points at the new folder');
  Assert.AreEqual(Ord(Kind), Ord(ReadKind), 'and keeps its kind');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Link, 'new.txt')), 'the new folder shows through it');
  Assert.IsFalse(TDirectory.Exists(Link + '.mtnhold'), 'nothing is left beside it');

  Assert.IsFalse(SetLinkTarget(Link, '', Err), 'an empty target is refused');
  Assert.IsFalse(SetLinkTarget(OldDir, NewDir, Err), 'a plain folder is not a link');
  Assert.IsTrue(TDirectory.Exists(OldDir), 'and stays as it is');

  Assert.IsTrue(RelativeLinkTarget(Link, NewDir, Rel), 'a relative form exists');
  if Kind = lkJunction then
  begin
    Assert.IsFalse(SetLinkTarget(Link, Rel, Err), 'a junction takes no relative target');
    Assert.IsTrue(ReadLinkInfo(Link, Target, ReadKind) and SameLocalPath(NewDir, Target),
      'the junction keeps its target');
  end
  else
  begin
    Assert.IsTrue(SetLinkTarget(Link, Rel, Err), 'a symlink takes a relative target');
    Assert.IsTrue(ReadLinkInfo(Link, Target, ReadKind), 'still a link');
    Assert.AreEqual(Rel, Target, 'the relative text is stored as it is');
    Assert.IsTrue(TFile.Exists(TPath.Combine(Link, 'new.txt')), 'and resolves from the link folder');
  end;
  Assert.IsTrue(DeleteLinkNode(Link, Err), 'the link is removed');
end;

procedure TestRelativeSymlinkResolvesFromItsFolder;
var
  Dir, Link, Target, Rel: string;
  Err: TVfsError;
  Kind: TLinkKind;
begin
  // Windows creates symbolic links only in Developer Mode or elevated.
  if not CanCreateSymlinks then
    Exit;
  Dir := TPath.Combine(GRoot, 'relsym');
  TDirectory.CreateDirectory(TPath.Combine(Dir, 'lib'));
  TDirectory.CreateDirectory(TPath.Combine(Dir, 'bin'));
  TFile.WriteAllText(TPath.Combine(TPath.Combine(Dir, 'lib'), 'x.txt'), 'x');
  Link := TPath.Combine(TPath.Combine(Dir, 'bin'), 'x.txt');
  Assert.IsTrue(CreateFileLink(Link, TPath.Combine(TPath.Combine(Dir, 'lib'), 'x.txt'),
    lkSymlinkFile, Err), 'an absolute file symlink is created: ' + Err.Message);
  Assert.IsTrue(ReadLinkInfo(Link, Target, Kind), 'it is a link');
  Assert.IsTrue(RelativeLinkTarget(Link, Target, Rel), 'its target has a relative form');
  Assert.IsTrue(SetLinkTarget(Link, Rel, Err), 'made relative: ' + Err.Message);
  Assert.IsTrue(ReadLinkInfo(Link, Target, Kind), 'still a link');
  Assert.AreEqual('..' + PathDelim + 'lib' + PathDelim + 'x.txt', Target, 'relative text');
  Assert.AreEqual(Ord(lkSymlinkFile), Ord(Kind), 'a file link stays one');
  Assert.AreEqual('x', TFile.ReadAllText(Link), 'read through the relative link');
  Assert.IsTrue(DeleteLinkNode(Link, Err), 'the link is removed');
end;

procedure PrepareLink(const ALink, ATarget: string; out AErr: TVfsError);
var
  Kind: TLinkKind;
begin
  if PlatformPosixPaths then
    Kind := lkSymlinkDir
  else
    Kind := lkJunction;
  TDirectory.CreateDirectory(ATarget);
  TFile.WriteAllText(TPath.Combine(ATarget, 'inside.txt'), 'x');
  Assert.IsTrue(CreateFileLink(ALink, ATarget, Kind, AErr), 'link is created');
end;

procedure TestOverwriteKeepsTheFile;
var
  Target, Link, Dest, FullDir: string;
  Err: TVfsError;
  I: Integer;
begin
  Target := TPath.Combine(GRoot, 'keep_target');
  Link := TPath.Combine(GRoot, 'keep_src');
  PrepareLink(Link, Target, Err);
  Dest := TPath.Combine(GRoot, 'keep_dest.txt');
  TFile.WriteAllText(Dest, 'keep');
  TFile.WriteAllText(Dest + '.mtnhold', 'taken');
  for I := 1 to 99 do
    TFile.WriteAllText(Dest + '.mtnhold' + IntToStr(I), 'taken');
  Assert.IsFalse(CopyLinkNode(Link, Dest, True, Err), 'no free place to set the file aside');
  Assert.AreEqual('keep', TFile.ReadAllText(Dest), 'the file is still the previous one');

  FullDir := TPath.Combine(GRoot, 'keep_full_dir');
  TDirectory.CreateDirectory(FullDir);
  TFile.WriteAllText(TPath.Combine(FullDir, 'kept.txt'), 'keep');
  Assert.IsFalse(CopyLinkNode(Link, FullDir, True, Err), 'a directory with entries is refused');
  Assert.AreEqual('keep', TFile.ReadAllText(TPath.Combine(FullDir, 'kept.txt')),
    'the directory still has its file');
  Assert.IsFalse(TFile.Exists(FullDir + '.mtnhold') or TDirectory.Exists(FullDir + '.mtnhold'),
    'the directory was not moved aside');
end;

procedure TestOverwriteReplacesAnEmptyDirectory;
var
  Target, Link, Dir: string;
  Err: TVfsError;
begin
  Target := TPath.Combine(GRoot, 'empty_target');
  Link := TPath.Combine(GRoot, 'empty_src');
  PrepareLink(Link, Target, Err);
  Dir := TPath.Combine(GRoot, 'empty_dir');
  TDirectory.CreateDirectory(Dir);
  Assert.IsTrue(CopyLinkNode(Link, Dir, True, Err), Err.Message);
  Assert.IsTrue(IsRecreatableLink(Dir), 'the empty directory is now a link');
  Assert.IsFalse(TFile.Exists(Dir + '.mtnhold') or TDirectory.Exists(Dir + '.mtnhold'),
    'the previous directory is not left beside it');
  Assert.IsTrue(DeleteLinkNode(Dir, Err), 'the link is removed');
end;

procedure TestSuggestedLinkType;
var
  Dir, Src: string;
  Can: Boolean;
begin
  Dir := TPath.Combine(GRoot, 'suggestdir');
  Src := TPath.Combine(GRoot, 'suggest.txt');
  TDirectory.CreateDirectory(Dir);
  TFile.WriteAllText(Src, 'x');
  Can := CanCreateSymlinks;
  if Can then
  begin
    Assert.AreEqual(Ord(lkSymlinkDir), SuggestLinkTypeIndex(Dir, GRoot), 'folder -> directory symlink');
    Assert.AreEqual(Ord(lkSymlinkFile), SuggestLinkTypeIndex(Src, GRoot), 'file -> file symlink');
  end
  else
  begin
    Assert.AreEqual(Ord(lkJunction), SuggestLinkTypeIndex(Dir, GRoot), 'folder -> junction');
    Assert.AreEqual(Ord(lkHardlink), SuggestLinkTypeIndex(Src, GRoot), 'file on same drive -> hard link');
  end;
end;

{ TTestCreateLink }

procedure TTestCreateLink.SetupFixture;
begin
  Randomize;
  GRoot := TPath.Combine(TPath.GetTempPath, 'mtn2_testcreatelink_' + IntToStr(Random(100000)));
  TDirectory.CreateDirectory(GRoot);
end;

procedure TTestCreateLink.TearDownFixture;
begin
  try
    TDirectory.Delete(GRoot, True);
  except
  end;
end;

procedure TTestCreateLink.TestHardlink;
begin
  TestCreateLink.TestHardlink;
end;

procedure TTestCreateLink.TestSymlinkFile;
begin
  TestCreateLink.TestSymlinkFile;
end;

procedure TTestCreateLink.TestSymlinkDir;
begin
  TestCreateLink.TestSymlinkDir;
end;

procedure TTestCreateLink.TestJunction;
begin
  TestCreateLink.TestJunction;
end;

procedure TTestCreateLink.TestSuggestedLinkType;
begin
  TestCreateLink.TestSuggestedLinkType;
end;

procedure TTestCreateLink.LinkTargetIsChangedInPlace;
begin
  TestLinkTargetIsChangedInPlace;
  TestRelativeSymlinkResolvesFromItsFolder;
end;

procedure TTestCreateLink.TestCopyLinkNode;
begin
  TestCreateLink.TestCopyLinkNode;
end;

procedure TTestCreateLink.TestOverwriteKeepsTheFile;
begin
  TestCreateLink.TestOverwriteKeepsTheFile;
end;

procedure TTestCreateLink.TestOverwriteReplacesAnEmptyDirectory;
begin
  TestCreateLink.TestOverwriteReplacesAnEmptyDirectory;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestCreateLink);

end.

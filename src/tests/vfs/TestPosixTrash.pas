unit TestPosixTrash;

{ The home trash (POSIX build): an item moved there takes a free name and does
  not replace what the trash holds already. On Windows, where the Shell does
  this work, the fixture is a no-op. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestPosixTrash = class
  public
    [Test] procedure TrashedItemsDoNotReplaceEachOther;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, uVfsTypes, uFileRecycleBin,
  uPlatformFileOps, uPlatformPaths, uPlatformProcess, uVfsUtils;

{$IFDEF POSIX}
procedure TTestPosixTrash.TrashedItemsDoNotReplaceEachOther;
var
  Dir, Doc, Files, Taken, OldData: string;
  Err: TVfsError;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-trash-' + IntToStr(Random(MaxInt)));
  OldData := GetEnvironmentVariable('XDG_DATA_HOME');
  PlatformSetEnvironment('XDG_DATA_HOME', Dir);
  try
    Files := TPath.Combine(TrashDirectory, 'files');
    ForceDirectories(Files);
    // A link to nowhere holds the name although no file is found under it.
    Taken := TPath.Combine(Files, 'doc.txt');
    Assert.IsTrue(FileCreateSymLink(Taken, TPath.Combine(Dir, 'nowhere')));
    Doc := TPath.Combine(Dir, 'doc.txt');

    TFile.WriteAllText(Doc, 'first');
    Err := TVfsError.Ok;
    DeleteToRecycleBin(Doc, Err);
    Assert.IsTrue(Err.Code = vecOk, Err.Message);
    TFile.WriteAllText(Doc, 'second');
    DeleteToRecycleBin(Doc, Err);
    Assert.IsTrue(Err.Code = vecOk, Err.Message);

    Assert.IsTrue(PlatformIsLinkNode(Taken), 'what held the name stays');
    Assert.AreEqual('first', TFile.ReadAllText(Taken + '.2'));
    Assert.AreEqual('second', TFile.ReadAllText(Taken + '.3'));
    Assert.IsFalse(TFile.Exists(Doc));
  finally
    PlatformSetEnvironment('XDG_DATA_HOME', OldData);
    if TDirectory.Exists(Dir) then
      DeletePathTree(Dir);
  end;
end;
{$ELSE}
procedure TTestPosixTrash.TrashedItemsDoNotReplaceEachOther;
begin
  Assert.Pass('SKIP: the POSIX trash only');
end;
{$ENDIF}

initialization
  TDUnitX.RegisterTestFixture(TTestPosixTrash);

end.

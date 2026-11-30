unit TestSameFileTransfer;

{ Copy and move must recognise that two different paths lead to one file or
  folder (a junction, a substituted drive, a name that differs only in the
  case of non-Latin letters). Treating them as two items makes a move write the
  item over itself and then delete it as the "source". }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestSameFileTransfer = class
  private
    FRoot: string;
    function Run(const ASrc, ADst: string; AMove, AOverwrite: Boolean): Boolean;
    function MakeDir(const AName: string): string;
    function MakeFile(const ADir, AName: string): string;
    procedure Junction(const ALink, ATarget: string);
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure MoveFolderOntoItselfThroughJunctionKeepsFiles;
    [Test] procedure MoveFileOntoItselfThroughSubstitutedDriveKeepsFile;
    [Test] procedure MergeMoveKeepsFileThatTheDestinationLinksBackTo;
    [Test] procedure CopyIntoOwnSubfolderThroughJunctionIsRefused;
    [Test] procedure RenameChangingCyrillicCaseKeepsFolderContent;
    [Test] procedure MoveToAnotherFolderStillOverwrites;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs,
  Winapi.Windows, uVfsTypes, uVfsUtils, uFileVfs, uLinkUtils;

const
  cContent = 'payload';

procedure TTestSameFileTransfer.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, 'MTN2_TestSameFile_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(FRoot);
end;

procedure TTestSameFileTransfer.TearDown;
begin
  // DeletePathTree removes a junction as a node and never walks into it.
  DeletePathTree(FRoot);
end;

function TTestSameFileTransfer.Run(const ASrc, ADst: string;
  AMove, AOverwrite: Boolean): Boolean;
var
  Vfs: IVirtualFileSystem;
  Done: TEvent;
  Ok: Boolean;
  OnDone: TVfsBoolCallback;
  Tick: UInt64;
begin
  Vfs := TFileVirtualFileSystem.Create;
  Done := TEvent.Create(nil, True, False, '');
  try
    Ok := False;
    OnDone :=
      procedure(const ASuccess: Boolean; const AError: TVfsError)
      begin
        Ok := ASuccess;
        Done.SetEvent;
      end;
    if AMove then
      Vfs.MoveAsync(PathToFileUri(ASrc), PathToFileUri(ADst), nil, nil, OnDone,
        AOverwrite, False)
    else
      Vfs.CopyAsync(PathToFileUri(ASrc), PathToFileUri(ADst), nil, nil, OnDone,
        AOverwrite, False);
    Tick := GetTickCount64;
    while Done.WaitFor(20) <> wrSignaled do
    begin
      CheckSynchronize;
      Assert.IsTrue(GetTickCount64 - Tick < 30000, 'operation timed out');
    end;
    CheckSynchronize;
    Result := Ok;
  finally
    Done.Free;
  end;
end;

function TTestSameFileTransfer.MakeDir(const AName: string): string;
begin
  Result := TPath.Combine(FRoot, AName);
  TDirectory.CreateDirectory(Result);
end;

function TTestSameFileTransfer.MakeFile(const ADir, AName: string): string;
begin
  Result := TPath.Combine(ADir, AName);
  TFile.WriteAllText(Result, cContent);
end;

procedure TTestSameFileTransfer.Junction(const ALink, ATarget: string);
var
  Err: TVfsError;
begin
  Assert.IsTrue(CreateFileLink(ALink, ATarget, lkJunction, Err),
    'junction: ' + Err.Message);
end;

procedure TTestSameFileTransfer.MoveFolderOntoItselfThroughJunctionKeepsFiles;
var
  Real, Alias, Kept: string;
  Ok: Boolean;
begin
  Real := MakeDir('real');
  TDirectory.CreateDirectory(TPath.Combine(Real, 'data'));
  Kept := MakeFile(TPath.Combine(Real, 'data'), 'a.txt');
  Alias := TPath.Combine(FRoot, 'alias');
  Junction(Alias, Real);

  Ok := Run(TPath.Combine(Real, 'data'), TPath.Combine(Alias, 'data'), True, True);
  Assert.IsTrue(TFile.Exists(Kept), 'the only copy is still there');
  Assert.AreEqual(cContent, TFile.ReadAllText(Kept));
  Assert.IsFalse(Ok, 'the move is refused');
end;

procedure TTestSameFileTransfer.MoveFileOntoItselfThroughSubstitutedDriveKeepsFile;
var
  Dir, Kept, Drive: string;
  Letter: Char;
  Mask: DWORD;
  Ok: Boolean;
begin
  Dir := MakeDir('subst');
  Kept := MakeFile(Dir, 'a.txt');
  Mask := GetLogicalDrives;
  Letter := 'Z';
  while (Letter > 'D') and (Mask and (1 shl (Ord(Letter) - Ord('A'))) <> 0) do
    Dec(Letter);
  Drive := Letter + ':';
  Assert.IsTrue(DefineDosDevice(0, PChar(Drive), PChar(Dir)), 'subst failed');
  try
    Ok := Run(Kept, Drive + '\a.txt', True, True);
    Assert.IsTrue(TFile.Exists(Kept), 'the only copy is still there');
    Assert.AreEqual(cContent, TFile.ReadAllText(Kept));
    Assert.IsFalse(Ok, 'the move is refused');
  finally
    DefineDosDevice(DDD_REMOVE_DEFINITION, PChar(Drive), nil);
  end;
end;

procedure TTestSameFileTransfer.MergeMoveKeepsFileThatTheDestinationLinksBackTo;
var
  Src, Dst, Kept: string;
  Ok: Boolean;
begin
  Src := MakeDir('src');
  TDirectory.CreateDirectory(TPath.Combine(Src, 'sub'));
  Kept := MakeFile(TPath.Combine(Src, 'sub'), 'a.txt');
  Dst := MakeDir('dst');
  Junction(TPath.Combine(Dst, 'sub'), TPath.Combine(Src, 'sub'));

  Ok := Run(Src, Dst, True, True);
  Assert.IsTrue(TFile.Exists(Kept), 'the only copy is still there');
  Assert.IsFalse(Ok, 'the move reports the clash');
end;

procedure TTestSameFileTransfer.CopyIntoOwnSubfolderThroughJunctionIsRefused;
var
  Src, Alias: string;
begin
  Src := MakeDir('tree');
  MakeFile(Src, 'a.txt');
  Alias := TPath.Combine(FRoot, 'way_in');
  Junction(Alias, Src);

  Assert.IsFalse(Run(Src, TPath.Combine(Alias, 'inner'), False, False));
  Assert.IsFalse(TDirectory.Exists(TPath.Combine(Src, 'inner')),
    'nothing was created inside the source');
end;

procedure TTestSameFileTransfer.RenameChangingCyrillicCaseKeepsFolderContent;
const
  // The same five Cyrillic letters, the first one lower and upper case.
  cLower = #$043F#$0430#$043F#$043A#$0430;
  cUpper = #$041F#$0430#$043F#$043A#$0430;
var
  Dir, Renamed: string;
  Names: TArray<string>;
begin
  Dir := MakeDir(cLower);
  MakeFile(Dir, 'a.txt');
  Renamed := TPath.Combine(FRoot, cUpper);

  Assert.IsTrue(Run(Dir, Renamed, True, True), 'a case-only rename succeeds');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Renamed, 'a.txt')), 'content is kept');
  Names := TDirectory.GetDirectories(FRoot);
  Assert.AreEqual(1, Integer(Length(Names)));
  // Ordinal comparison: the new letter case is on disk.
  Assert.IsTrue(ExtractFileName(Names[0]) = cUpper, 'the name took the new case');
end;

procedure TTestSameFileTransfer.MoveToAnotherFolderStillOverwrites;
var
  Src, Dst: string;
begin
  Src := MakeFile(MakeDir('from'), 'a.txt');
  Dst := MakeFile(MakeDir('to'), 'a.txt');
  TFile.WriteAllText(Dst, 'stale');

  Assert.IsTrue(Run(Src, Dst, True, True));
  Assert.IsFalse(TFile.Exists(Src));
  Assert.AreEqual(cContent, TFile.ReadAllText(Dst));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSameFileTransfer);

end.

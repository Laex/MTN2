unit TestSpacedNames;

{ Names that start or end with a space survive URI joining and splitting, so such a
  folder can be opened and listed. A name ending with a space or a dot is not
  taken for its neighbour without it. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestSpacedNames = class
  public
    [Test] procedure JoinKeepsLeadingSpace;
    [Test] procedure SpacedFolderIsListedFromJoinedUri;
    [Test] procedure FolderWithTrailingSpaceIsReachable;
    [Test] procedure FolderWithTrailingSpaceCanBeRenamed;
    [Test] procedure NameEndingWithADotIsNotTakenForItsNeighbour;
    [Test] procedure StagedFileTakesADottedNameNotItsNeighbours;
  end;

implementation

uses
  System.SysUtils, System.IOUtils,
{$IFDEF MSWINDOWS}
  Winapi.Windows,
{$ENDIF}
  System.Classes, uVfsTypes, uFileVfs, uPlatformPaths, uVfsUtils;

// Win32 drops a space at the end of a folder name unless the path starts with
// \\?\, so the folder is made and removed with that prefix.
function ExactPath(const APath: string): string;
begin
{$IFDEF MSWINDOWS}
  Result := '\\?\' + APath;
{$ELSE}
  Result := APath;
{$ENDIF}
end;

procedure MakeDirExact(const APath: string);
begin
{$IFDEF MSWINDOWS}
  Assert.IsTrue(CreateDirectoryW(PChar(ExactPath(APath)), nil), 'folder created');
{$ELSE}
  TDirectory.CreateDirectory(APath);
{$ENDIF}
end;

procedure AwaitDone(const AStart: TProc<TVfsBoolCallback>; out AOk: Boolean;
  out AError: TVfsError);
var
  Done, Ok: Boolean;
  Error: TVfsError;
  Deadline: UInt64;
begin
  Done := False;
  Ok := False;
  AStart(
    procedure(const ASuccess: Boolean; const AResult: TVfsError)
    begin
      Ok := ASuccess;
      Error := AResult;
      Done := True;
    end);
  Deadline := TThread.GetTickCount64 + 30000;
  while not Done and (TThread.GetTickCount64 < Deadline) do
    CheckSynchronize(10);
  Assert.IsTrue(Done, 'the operation ends');
  AOk := Ok;
  AError := Error;
end;

procedure TTestSpacedNames.NameEndingWithADotIsNotTakenForItsNeighbour;
var
  Dir, Plain, Dotted, Copied: string;
  Vfs: IVirtualFileSystem;
  Ok: Boolean;
  Error: TVfsError;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-dotted-' + IntToStr(Random(MaxInt)));
  Plain := Dir + PathDelim + 'name';
  Dotted := Dir + PathDelim + 'name.';
  Copied := Dir + PathDelim + 'copied.txt';
  TDirectory.CreateDirectory(Dir);
  TFile.WriteAllText(Plain, 'neighbour');
  TFile.WriteAllText(ExactPath(Dotted), 'dotted');
  try
    Vfs := TFileVirtualFileSystem.Create;
    AwaitDone(
      procedure(AOnDone: TVfsBoolCallback)
      begin
        Vfs.CopyAsync(PathToFileUri(Dotted), PathToFileUri(Copied), nil, nil,
          AOnDone, False, False);
      end, Ok, Error);
    Assert.IsTrue(Ok, 'copy: ' + Error.Message);
    Assert.AreEqual('dotted', TFile.ReadAllText(Copied), 'the named file is read');

    AwaitDone(
      procedure(AOnDone: TVfsBoolCallback)
      begin
        Vfs.DeleteAsync(PathToFileUri(Dotted), vdmRecycleBin, nil, nil, AOnDone);
      end, Ok, Error);
    if not PlatformPosixPaths then
      Assert.IsFalse(Ok, 'the Recycle Bin cannot take such a name');
    Assert.IsTrue(TFile.Exists(Plain), 'the neighbour is not recycled');

    if not PlatformPosixPaths then
    begin
      AwaitDone(
        procedure(AOnDone: TVfsBoolCallback)
        begin
          Vfs.DeleteAsync(PathToFileUri(Dotted), vdmPermanent, nil, nil, AOnDone);
        end, Ok, Error);
      Assert.IsTrue(Ok, 'delete: ' + Error.Message);
      Assert.IsFalse(FileExists(ExactPath(Dotted)), 'the named file is gone');
      Assert.AreEqual('neighbour', TFile.ReadAllText(Plain));
    end;
  finally
    if FileExists(ExactPath(Dotted)) then
      System.SysUtils.DeleteFile(ExactPath(Dotted));
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestSpacedNames.StagedFileTakesADottedNameNotItsNeighbours;
var
  Dir, Plain, Dotted, Staged, Message_: string;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-staged-' + IntToStr(Random(MaxInt)));
  Plain := Dir + PathDelim + 'name';
  Dotted := Dir + PathDelim + 'name.';
  Staged := Dir + PathDelim + 'staged';
  TDirectory.CreateDirectory(Dir);
  TFile.WriteAllText(Plain, 'neighbour');
  try
    TFile.WriteAllText(Staged, 'arrived');
    Assert.IsTrue(MergeTreeInto(Staged, Dotted, Message_), Message_);
    Assert.AreEqual('neighbour', TFile.ReadAllText(Plain), 'the neighbour stays');
    Assert.AreEqual('arrived', TFile.ReadAllText(WinApiPath(Dotted)));

    TFile.WriteAllText(Staged, 'again');
    Assert.IsTrue(MergeTreeInto(Staged, Dotted, Message_), Message_);
    Assert.AreEqual('neighbour', TFile.ReadAllText(Plain), 'the neighbour stays');
    Assert.AreEqual('again', TFile.ReadAllText(WinApiPath(Dotted)));
  finally
    System.SysUtils.DeleteFile(ExactPath(Dotted));
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestSpacedNames.JoinKeepsLeadingSpace;
var
  Root, Sub: string;
begin
  Root := PathToFileUri(TPath.Combine(TPath.GetTempPath, 'mtn2-spaced'));
  Sub := JoinVfsUri(Root, ' lead');
  Assert.AreEqual(TPath.Combine(TPath.GetTempPath, 'mtn2-spaced') + PathDelim + ' lead',
    FileUriToPath(Sub), 'leading space kept in the joined path');
  Assert.IsTrue(SameVfsUri(ParentVfsUri(Sub), Root), 'parent of the joined URI is the root');
  Assert.AreEqual(Root, JoinVfsUri(Root, ''), 'empty name joins nothing');
end;

procedure TTestSpacedNames.SpacedFolderIsListedFromJoinedUri;
var
  Dir, Sub, SubPath: string;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-spaced-' + IntToStr(Random(MaxInt)));
  SubPath := WinApiPath(Dir + PathDelim + ' lead');
  TDirectory.CreateDirectory(SubPath);
  try
    TFile.WriteAllText(SubPath + PathDelim + 'a.txt', 'a');
    Sub := FileUriToPath(JoinVfsUri(PathToFileUri(Dir), ' lead'));
    Assert.IsTrue(LocalPathIsDirectory(Sub), 'the joined path is the existing folder');
    Assert.IsTrue(LocalPathIsFile(Sub + PathDelim + 'a.txt'), 'its content is reachable');
  finally
    TDirectory.Delete(WinApiPath(Dir), True);
  end;
end;

procedure TTestSpacedNames.FolderWithTrailingSpaceIsReachable;
var
  Dir, Sub, SubPath: string;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-spaced-' + IntToStr(Random(MaxInt)));
  SubPath := Dir + PathDelim + 'trail ';
  TDirectory.CreateDirectory(Dir);
  MakeDirExact(SubPath);
  try
    TFile.WriteAllText(ExactPath(SubPath) + PathDelim + 'a.txt', 'a');
    Sub := NormalizeLocalPath(FileUriToPath(JoinVfsUri(PathToFileUri(Dir), 'trail ')));
    Assert.AreEqual(Dir + PathDelim + 'trail ', Sub, 'the space at the end of the name stays');
    Assert.IsTrue(LocalPathIsDirectory(Sub), 'the folder is found');
    Assert.IsTrue(LocalPathIsFile(Sub + PathDelim + 'a.txt'), 'its content is reachable');
  finally
    TFile.Delete(ExactPath(SubPath) + PathDelim + 'a.txt');
{$IFDEF MSWINDOWS}
    RemoveDirectoryW(PChar(ExactPath(SubPath)));
{$ELSE}
    TDirectory.Delete(SubPath);
{$ENDIF}
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestSpacedNames.FolderWithTrailingSpaceCanBeRenamed;
var
  Dir, SubPath: string;
  Vfs: IVirtualFileSystem;
  Done, Ok: Boolean;
  Msg: string;
  Deadline: UInt64;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-spaced-' + IntToStr(Random(MaxInt)));
  SubPath := Dir + PathDelim + 'trail ';
  TDirectory.CreateDirectory(Dir);
  MakeDirExact(SubPath);
  try
    Vfs := TFileVirtualFileSystem.Create;
    Done := False;
    Ok := False;
    Vfs.MoveAsync(PathToFileUri(SubPath), PathToFileUri(Dir + PathDelim + 'trail'), nil, nil,
      procedure(const ASuccess: Boolean; const AError: TVfsError)
      begin
        Ok := ASuccess;
        Msg := AError.Message;
        Done := True;
      end);
    Deadline := TThread.GetTickCount64 + 30000;
    while not Done and (TThread.GetTickCount64 < Deadline) do
      CheckSynchronize(10);
    Assert.IsTrue(Ok, 'renamed: ' + Msg);
    Assert.IsTrue(TDirectory.Exists(Dir + PathDelim + 'trail'), 'the folder has the new name');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

end.

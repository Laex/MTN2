unit TestMoveSourceChanges;

{ A move that copies and then deletes must delete only what it copied: a file
  changed or created in the source meanwhile exists nowhere else. }

interface

uses
  DUnitX.TestFramework, System.SysUtils, uVfsTypes;

type
  [TestFixture]
  TTestMoveSourceChanges = class
  private
    FRoot, FSource, FDest: string;
    FFirstAsked: string;
    FError: TVfsError;
    // Moves the source, calling AOnLastConflict while the last of the three
    // files is still waiting to be copied.
    function MoveSource(const AOnLastConflict: TProc): Boolean;
    function SourceFile(const AName: string): string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure UnchangedSourceIsRemoved;
    [Test] procedure FileChangedAfterItsCopyStaysInSource;
    [Test] procedure FileCreatedDuringTheMoveStaysInSource;
    [Test] procedure RemovalTakesOnlyWhatWasNoted;
  end;

implementation

uses
  System.Classes, System.IOUtils, System.SyncObjs, uVfsUtils, uFileVfs,
  uCopiedSource;

// Three files, each already present in the destination: the move merges, so it
// copies and deletes, and it asks about every file. By the third question the
// first file asked about is copied, whatever order the folder is read in.
procedure TTestMoveSourceChanges.Setup;
var
  Name: string;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, 'MTN2_TestMoveChanges_' +
    TGUID.NewGuid.ToString);
  FSource := TPath.Combine(FRoot, 'src');
  FDest := TPath.Combine(FRoot, 'dst');
  TDirectory.CreateDirectory(TPath.Combine(FSource, 'sub'));
  TDirectory.CreateDirectory(TPath.Combine(FDest, 'sub'));
  for Name in TArray<string>.Create('a.txt', TPath.Combine('sub', 'b.txt'),
    'z.txt') do
  begin
    TFile.WriteAllText(SourceFile(Name), 'source');
    TFile.WriteAllText(TPath.Combine(FDest, Name), 'old');
  end;
  FError := TVfsError.Ok;
  FFirstAsked := '';
end;

procedure TTestMoveSourceChanges.TearDown;
begin
  DeletePathTree(FRoot);
end;

function TTestMoveSourceChanges.SourceFile(const AName: string): string;
begin
  Result := TPath.Combine(FSource, AName);
end;

function TTestMoveSourceChanges.MoveSource(const AOnLastConflict: TProc): Boolean;
var
  Vfs: IVirtualFileSystem;
  Token: TJobCancelToken;
  Cancel: IJobCancelToken;
  Done: TEvent;
  Ok: Boolean;
  Err: TVfsError;
  OnDone: TVfsBoolCallback;
  Started: TDateTime;
  Asked: Integer;
begin
  Vfs := TFileVirtualFileSystem.Create;
  Token := TJobCancelToken.Create;
  Cancel := Token;
  Asked := 0;
  Token.ConflictResolver :=
    function(const ASrc, ADst: string; out ANewDst: string): TVfsConflictAction
    begin
      Inc(Asked);
      if Asked = 1 then
        FFirstAsked := ASrc
      else if (Asked = 3) and Assigned(AOnLastConflict) then
        AOnLastConflict();
      Result := vcaOverwrite;
    end;
  Done := TEvent.Create(nil, True, False, '');
  try
    Ok := False;
    Err := TVfsError.Ok;
    OnDone :=
      procedure(const ASuccess: Boolean; const AError: TVfsError)
      begin
        Ok := ASuccess;
        Err := AError;
        Done.SetEvent;
      end;
    Vfs.MoveAsync(PathToFileUri(FSource), PathToFileUri(FDest), Cancel, nil,
      OnDone, False, False);
    Started := Now;
    while Done.WaitFor(20) <> wrSignaled do
    begin
      CheckSynchronize;
      Assert.IsTrue(Now - Started < 30 / SecsPerDay, 'operation timed out');
    end;
    CheckSynchronize;
    FError := Err;
    Result := Ok;
  finally
    Done.Free;
  end;
  Assert.AreEqual(3, Asked, 'every file is asked about: ' + FError.Message);
end;

procedure TTestMoveSourceChanges.UnchangedSourceIsRemoved;
begin
  Assert.IsTrue(MoveSource(nil), FError.Message);
  Assert.IsFalse(TDirectory.Exists(FSource), 'the source is gone');
  Assert.AreEqual('source', TFile.ReadAllText(TPath.Combine(FDest, 'z.txt')));
end;

procedure TTestMoveSourceChanges.FileChangedAfterItsCopyStaysInSource;
begin
  Assert.IsFalse(MoveSource(
    procedure
    begin
      TFile.AppendAllText(FFirstAsked, ' and more');
    end), 'the move is not reported as complete');
  Assert.AreEqual('source and more', TFile.ReadAllText(FFirstAsked));
  Assert.Contains(FError.Message, ExtractFileName(FFirstAsked),
    'the kept file is named');
  Assert.AreEqual(1, Integer(Length(TDirectory.GetFiles(FSource, '*',
    TSearchOption.soAllDirectories))), 'the other files are removed');
end;

procedure TTestMoveSourceChanges.FileCreatedDuringTheMoveStaysInSource;
var
  Created: string;
begin
  Created := TPath.Combine(SourceFile('sub'), 'late.txt');
  Assert.IsFalse(MoveSource(
    procedure
    begin
      TFile.WriteAllText(Created, 'late');
    end), 'the move is not reported as complete');
  Assert.AreEqual('late', TFile.ReadAllText(Created));
end;

// Covers a file created after the copy is verified, while the source is being
// removed.
procedure TTestMoveSourceChanges.RemovalTakesOnlyWhatWasNoted;
var
  Noted: TCopiedSource;
  Err: TVfsError;
begin
  Noted := TCopiedSource.Create;
  try
    Noted.NoteFolder(FSource);
    Noted.NoteFile(SourceFile('a.txt'));
    Noted.NoteFile(SourceFile('z.txt'));
    TFile.AppendAllText(SourceFile('z.txt'), ' and more');
    TFile.WriteAllText(SourceFile('late.txt'), 'late');
    Err := TVfsError.Ok;
    Noted.Remove(FSource, Err);
  finally
    Noted.Free;
  end;

  Assert.IsTrue(Err.Code = vecIOError, 'the kept items are reported');
  Assert.Contains(Err.Message, ': 3,', 'late.txt, z.txt and sub');
  Assert.IsFalse(TFile.Exists(SourceFile('a.txt')));
  Assert.IsTrue(TFile.Exists(SourceFile('z.txt')), 'changed');
  Assert.IsTrue(TFile.Exists(SourceFile('late.txt')), 'created later');
  Assert.IsTrue(TDirectory.Exists(SourceFile('sub')), 'never noted');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestMoveSourceChanges);

end.

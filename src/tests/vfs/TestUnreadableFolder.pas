unit TestUnreadableFolder;

{ A folder whose listing cannot be read must not pass for an empty one: a copy,
  a move or a pack would report success without the files inside. }

interface

uses
  DUnitX.TestFramework, uVfsTypes;

type
  [TestFixture]
  TTestUnreadableFolder = class
  private
    FRoot, FSource, FLocked: string;
    FError: TVfsError;
    function Transfer(const AVfs: IVirtualFileSystem; const AToURI: string;
      AMove: Boolean; const ACancel: IJobCancelToken): Boolean;
    function MakeNonEmptyDestination: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure CopyReportsFolderItCannotRead;
    [Test] procedure MergeMoveKeepsSourceWhenAFolderCannotBeRead;
    [Test] procedure SkippingUnreadableFolderKeepsTheMoveSource;
    [Test] procedure PackReportsFolderItCannotRead;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs, System.Zip,
  Winapi.Windows, uVfsUtils, uFileVfs, uZipVfs, uTestFolderLock;

// src\a.txt next to src\locked, which holds a file and cannot be listed.
procedure TTestUnreadableFolder.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, 'MTN2_TestUnreadable_' +
    TGUID.NewGuid.ToString);
  FSource := TPath.Combine(FRoot, 'src');
  FLocked := TPath.Combine(FSource, 'locked');
  TDirectory.CreateDirectory(FLocked);
  TFile.WriteAllText(TPath.Combine(FSource, 'a.txt'), 'payload');
  TFile.WriteAllText(TPath.Combine(FLocked, 'inside.txt'), 'payload');
  LockFolderListing(FLocked);
  FError := TVfsError.Ok;
end;

procedure TTestUnreadableFolder.TearDown;
begin
  if TDirectory.Exists(FLocked) then
    UnlockFolderListing(FLocked);
  DeletePathTree(FRoot);
end;

function TTestUnreadableFolder.Transfer(const AVfs: IVirtualFileSystem;
  const AToURI: string; AMove: Boolean; const ACancel: IJobCancelToken): Boolean;
var
  Done: TEvent;
  Ok: Boolean;
  Err: TVfsError;
  OnDone: TVfsBoolCallback;
  Tick: UInt64;
begin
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
    if AMove then
      AVfs.MoveAsync(PathToFileUri(FSource), AToURI, ACancel, nil, OnDone,
        True, False)
    else
      AVfs.CopyAsync(PathToFileUri(FSource), AToURI, ACancel, nil, OnDone,
        True, False);
    Tick := GetTickCount64;
    while Done.WaitFor(20) <> wrSignaled do
    begin
      CheckSynchronize;
      Assert.IsTrue(GetTickCount64 - Tick < 30000, 'operation timed out');
    end;
    CheckSynchronize;
    FError := Err;
    Result := Ok;
  finally
    Done.Free;
  end;
end;

// A move into a folder with content copies and then deletes; into an empty one
// it renames and reads nothing.
function TTestUnreadableFolder.MakeNonEmptyDestination: string;
begin
  Result := TPath.Combine(FRoot, 'dst');
  TDirectory.CreateDirectory(Result);
  TFile.WriteAllText(TPath.Combine(Result, 'other.txt'), 'x');
end;

procedure TTestUnreadableFolder.CopyReportsFolderItCannotRead;
begin
  Assert.IsFalse(Transfer(TFileVirtualFileSystem.Create,
    PathToFileUri(TPath.Combine(FRoot, 'dst')), False, nil));
  Assert.Contains(FError.Message, 'locked', 'the folder is named');
end;

procedure TTestUnreadableFolder.MergeMoveKeepsSourceWhenAFolderCannotBeRead;
begin
  Assert.IsFalse(Transfer(TFileVirtualFileSystem.Create,
    PathToFileUri(MakeNonEmptyDestination), True, nil));
  Assert.IsTrue(TFile.Exists(TPath.Combine(FSource, 'a.txt')),
    'the source is kept');
end;

procedure TTestUnreadableFolder.SkippingUnreadableFolderKeepsTheMoveSource;
var
  Dst: string;
  Token: TJobCancelToken;
  Cancel: IJobCancelToken;
  Asked: Integer;
begin
  Dst := MakeNonEmptyDestination;
  Token := TJobCancelToken.Create;
  Cancel := Token;
  Asked := 0;
  Token.ErrorResolver :=
    function(const AError: TVfsError): TVfsConflictAction
    begin
      Inc(Asked);
      Result := vcaSkip;
    end;

  Assert.IsTrue(Transfer(TFileVirtualFileSystem.Create, PathToFileUri(Dst),
    True, Cancel), FError.Message);
  Assert.AreEqual(1, Asked, 'the user is asked about the folder');
  Assert.AreEqual(1, JobSkippedCount(Cancel), 'the skip is counted');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'a.txt')), 'the rest is copied');
  Assert.IsTrue(TFile.Exists(TPath.Combine(FSource, 'a.txt')),
    'the source is kept');
end;

procedure TTestUnreadableFolder.PackReportsFolderItCannotRead;
var
  ZipPath: string;
  Zip: TZipFile;
begin
  ZipPath := TPath.Combine(FRoot, 'out.zip');
  Zip := TZipFile.Create;
  try
    Zip.Open(ZipPath, zmWrite);
    Zip.Add(TEncoding.ASCII.GetBytes('x'), 'seed.txt');
    Zip.Close;
  finally
    Zip.Free;
  end;

  Assert.IsFalse(Transfer(TZipVirtualFileSystem.Create,
    PathToFileUri(ZipPath) + '!/src', False, nil));
  Assert.Contains(FError.Message, 'locked', 'the folder is named');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestUnreadableFolder);

end.

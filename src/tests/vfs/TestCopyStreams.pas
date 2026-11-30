unit TestCopyStreams;

{ The extra data streams of an NTFS file belong to its content: a copy that
  leaves them out is incomplete, and a move that does so destroys them. }

interface

uses
  DUnitX.TestFramework, uVfsTypes;

type
  [TestFixture]
  TTestCopyStreams = class
  private
    FRoot, FSource, FDest: string;
    function Copy(const ACancel: IJobCancelToken): Boolean;
    function HasStreams: Boolean;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure CopyKeepsExtraStreams;
    [Test] procedure CopyForAMoveKeepsContentAndStreams;
    [Test] procedure CopyKeepsTheStreamsOfAFolder;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs, uVfsUtils,
  uFileVfs, uPlatformFileOps;

procedure TTestCopyStreams.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, 'MTN2_TestCopyStreams_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(FRoot);
  FSource := TPath.Combine(FRoot, 'a.txt');
  FDest := TPath.Combine(FRoot, 'b.txt');
  TFile.WriteAllText(FSource, 'content');
end;

procedure TTestCopyStreams.TearDown;
begin
  DeletePathTree(FRoot);
end;

// False on a temp folder whose file system has no extra streams.
function TTestCopyStreams.HasStreams: Boolean;
var
  Stream: TFileStream;
  Names: TArray<string>;
begin
  try
    Stream := TFileStream.Create(FSource + ':note', fmCreate);
  except
    on EFCreateError do
      Exit(False);
  end;
  try
    Stream.WriteData(Byte(42));
  finally
    Stream.Free;
  end;
  Assert.IsTrue(PlatformFileStreams(FSource, Names));
  Assert.AreEqual(1, Integer(Length(Names)));
  Result := True;
end;

function TTestCopyStreams.Copy(const ACancel: IJobCancelToken): Boolean;
var
  Vfs: IVirtualFileSystem;
  Done: TEvent;
  Ok: Boolean;
  OnDone: TVfsBoolCallback;
  Started: TDateTime;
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
    Vfs.CopyAsync(PathToFileUri(FSource), PathToFileUri(FDest), ACancel, nil, OnDone);
    Started := Now;
    while Done.WaitFor(10) <> wrSignaled do
    begin
      CheckSynchronize;
      Assert.IsTrue((Now - Started) * SecsPerDay < 20, 'the copy did not finish');
    end;
    Result := Ok;
  finally
    Done.Free;
  end;
end;

procedure TTestCopyStreams.CopyKeepsExtraStreams;
begin
  if not HasStreams then
    Assert.Pass('the temp folder keeps no extra streams');
  Assert.IsTrue(Copy(nil));
  Assert.AreEqual('content', TFile.ReadAllText(FDest));
  Assert.IsTrue(TFile.Exists(FDest + ':note'), 'the stream is in the copy');
end;

procedure TTestCopyStreams.CopyForAMoveKeepsContentAndStreams;
var
  Token: IJobCancelToken;
begin
  if not HasStreams then
    Assert.Pass('the temp folder keeps no extra streams');
  Token := TJobCancelToken.Create;
  JobRequireDurable(Token);
  Assert.IsTrue(JobDurableCopy(Token));
  Assert.IsTrue(Copy(Token));
  Assert.AreEqual('content', TFile.ReadAllText(FDest));
  Assert.IsTrue(TFile.Exists(FDest + ':note'), 'the stream is in the copy');
end;

procedure TTestCopyStreams.CopyKeepsTheStreamsOfAFolder;
var
  Dir: string;
  Stream: TFileStream;
  Value: Byte;
begin
  if not HasStreams then
    Assert.Pass('the temp folder keeps no extra streams');
  Dir := TPath.Combine(FRoot, 'folder');
  TDirectory.CreateDirectory(Dir);
  Stream := TFileStream.Create(Dir + ':note', fmCreate);
  try
    Stream.WriteData(Byte(42));
  finally
    Stream.Free;
  end;
  FSource := Dir;
  FDest := TPath.Combine(FRoot, 'folder-copy');
  Assert.IsTrue(Copy(nil));
  Stream := TFileStream.Create(FDest + ':note', fmOpenRead);
  try
    Assert.AreEqual(Int64(1), Stream.Size);
    Stream.ReadData(Value);
    Assert.AreEqual(42, Integer(Value));
  finally
    Stream.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestCopyStreams);

end.

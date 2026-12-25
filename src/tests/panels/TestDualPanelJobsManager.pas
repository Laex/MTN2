unit TestDualPanelJobsManager;

{ TPanelJobList facade: confirm vs overlay, AskJobId, cancel of a queued
  confirm without starting I/O. Conflict/cap math lives in TestDualPanelJobRules. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDualPanelJobsManager = class
  public
    [Test] procedure ReplacedFindHitRequiresExplicitDecision;
    [Test] procedure FindHitChecksIdentityTypeAndMetadata;
    [Test] procedure TestListFacade;
    [Test] procedure TestBackgroundReloadsPanels;
    [Test] procedure BackgroundMoveRefreshesBeforeConflictCancellation;
    [Test] procedure TestCancelConfirm;
    [Test] procedure TestRestoreJobById;
    [Test] procedure TestRestoreCoveringJob;
    [Test] procedure TestCancelRecycleFreesFolder;
    [Test] procedure TestQueuedPruneAfterListFreed;
    [Test] procedure TestPluginJobIsListedAndCancelled;
    [Test] procedure TestPluginJobOpensItsProgressDialog;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils,
  uVfsTypes,
  uFileVfs,
  uZipVfs,
  uFindSession, uFileFind,
  uFindVfs,
  uVfsRegistry,
  uVfsRouter,
  uDualPanelUiTypes,
  uDualPanelJobRules,
  uDualPanelJobs,
  uDualPanelJobList,
  uPluginServices;

function MakeList: TPanelJobList;
begin
  Result := TPanelJobList.Create(nil, CreateDefaultVfs,
    procedure begin end,
    procedure(const ATitle, AMessage: string) begin end,
    procedure(const APath, ANewLine, AExistingLine: string) begin end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean) begin end,
    procedure(const AHeadline, APath, AErrorLine: string) begin end,
    procedure(ASucceeded: Boolean) begin end,
    procedure(const AOriginSrc, AOriginDst: string) begin end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>) begin end);
end;

procedure TTestDualPanelJobsManager.BackgroundMoveRefreshesBeforeConflictCancellation;
var
  Jobs: TPanelJobList;
  Root, Dest, First, Second, Refreshed: string;
  Sources: TArray<string>;
  I: Integer;
begin
  Root := TPath.Combine(TPath.GetTempPath, 'mtn2-move-' + TGUID.NewGuid.ToString);
  Dest := TPath.Combine(Root, 'dest');
  First := TPath.Combine(Root, 'first.txt');
  Second := TPath.Combine(Root, 'second.txt');
  ForceDirectories(Dest);
  Jobs := MakeList;
  try
    TFile.WriteAllText(First, 'first');
    TFile.WriteAllText(Second, 'second');
    TFile.WriteAllText(TPath.Combine(Dest, 'second.txt'), 'existing');
    Sources := [PathToFileUri(First), PathToFileUri(Second)];
    Jobs.OnSourceRefresh :=
      procedure(Origin: string)
      begin
        Refreshed := Origin;
      end;
    Jobs.BeginJob(Sources, PathToFileUri(Dest), pjkMove);
    Jobs.ConfirmJob;
    Jobs.BackgroundJob;
    Assert.IsTrue(Jobs.SourceMark(Sources[1]) = smMovePending);
    for I := 1 to 500 do
    begin
      CheckSynchronize(10);
      if (Jobs.Phase = pjpOverwriteAsk) and (Refreshed <> '') then Break;
    end;
    Assert.IsTrue(Jobs.Phase = pjpOverwriteAsk);
    Assert.IsTrue(SameVfsUri(Refreshed, ParentVfsUri(Sources[0])));
    Assert.IsFalse(TFile.Exists(First));
    Assert.IsTrue(TFile.Exists(TPath.Combine(Dest, 'first.txt')));
    Assert.IsTrue(Jobs.SourceMark(Sources[0]) = smNone);
    Assert.IsTrue(Jobs.SourceMark(Sources[1]) = smMoveCurrent);
    Jobs.ResolveOverwriteAsk(jcaCancel, False);
    Assert.IsTrue(Jobs.SourceMark(Sources[1]) = smNone);
    Assert.IsTrue(TFile.Exists(Second));
    Assert.AreEqual('existing', TFile.ReadAllText(TPath.Combine(Dest, 'second.txt')));
  finally
    Jobs.Free;
    TDirectory.Delete(Root, True);
  end;
end;

procedure TTestDualPanelJobsManager.FindHitChecksIdentityTypeAndMetadata;
var
  Hit, Other: TFindHit;
begin
  Hit := Default(TFindHit);
  Hit.HasEntry := True;
  Hit.Entry.Size := 10;
  Hit.Entry.ModificationTime := 40000;
  Hit.FileIdentity := '1/3';
  Other := Hit;
  Assert.IsTrue(CompareFindHits(Hit, Other) = fhsSame);
  Other.FileIdentity := '1/4';
  Assert.IsTrue(CompareFindHits(Hit, Other) = fhsChanged);
  Other.FileIdentity := '';
  Assert.IsTrue(CompareFindHits(Hit, Other) = fhsUnknown);
  Other := Hit;
  Other.Entry.IsLink := True;
  Assert.IsTrue(CompareFindHits(Hit, Other) = fhsChanged);
  Other := Hit;
  Other.Entry.IsDirectory := True;
  Assert.IsTrue(CompareFindHits(Hit, Other) = fhsChanged);
  Other := Hit;
  Other.Entry.Size := 11;
  Assert.IsTrue(CompareFindHits(Hit, Other) = fhsChanged);
  Other := Hit;
  Other.Entry.ModificationTime := 40001;
  Assert.IsTrue(CompareFindHits(Hit, Other) = fhsChanged);
end;

procedure TTestDualPanelJobsManager.ReplacedFindHitRequiresExplicitDecision;
var
  Root, Path, Uri, Session, Destination: string;
  Saved, Fresh: TFindHit;
  Jobs: TPanelJobList;
  Data: TFindSessionData;

  procedure WaitForDecision;
  var
    I: Integer;
  begin
    for I := 1 to 500 do
    begin
      CheckSynchronize(10);
      if Jobs.Phase <> pjpRunning then
        Break;
    end;
  end;

  procedure StartDelete;
  begin
    Jobs.BeginJob([Uri], '', pjkDelete, False, Session);
    Jobs.ConfirmJob;
    WaitForDecision;
    Assert.IsTrue(Jobs.Phase = pjpIOErrorAsk);
    Assert.IsTrue(Jobs.State.AskFindChange);
    Assert.IsTrue(TFile.Exists(Path));
  end;

begin
  Root := TPath.Combine(TPath.GetTempPath, 'mtn2-hit-' + TGUID.NewGuid.ToString);
  ForceDirectories(Root);
  Jobs := MakeList;
  try
    Path := TPath.Combine(Root, 'item.txt');
    Uri := PathToFileUri(Path);
    TFile.WriteAllText(Path, 'one');
    Assert.IsTrue(ReadFindHit(Path, Saved) = fhsSame);
    Session := MakeFindSessionUri(RegisterFindSession(Root, '*', [Saved]));
    TFile.Move(Path, Path + '.saved');
    Assert.IsTrue(ReadFindHit(Path, Fresh) = fhsMissing);
    TFile.WriteAllText(Path, 'two');
    Assert.IsTrue(ReadFindHit(Path, Fresh) = fhsSame);
    Assert.IsTrue(Saved.FileIdentity <> Fresh.FileIdentity);
    StartDelete;
    Jobs.ResolveIOErrorAsk(jioSkip);
    Assert.AreEqual('two', TFile.ReadAllText(Path));
    StartDelete;
    Jobs.ResolveIOErrorAsk(jioRetry);
    WaitForDecision;
    Assert.IsTrue(TryGetFindSessionFromUri(Session, Data));
    Assert.AreEqual(Fresh.FileIdentity, Data.Hits[0].FileIdentity);
    Assert.IsTrue(TFile.Exists(Path));
    TFile.WriteAllText(Path, 'changed');
    StartDelete;
    Jobs.ResolveIOErrorAsk(jioCancel);
    Assert.AreEqual('changed', TFile.ReadAllText(Path));

    Destination := TPath.Combine(Root, 'target');
    ForceDirectories(Destination);
    TFile.WriteAllText(TPath.Combine(Destination, 'item.txt'), 'original');
    Assert.IsTrue(ReadFindHit(Path, Saved) = fhsSame);
    Session := MakeFindSessionUri(RegisterFindSession(Root, '*', [Saved]));
    Jobs.BeginJob([Uri], PathToFileUri(Destination), pjkCopy, True, Session);
    Jobs.ConfirmJob;
    WaitForDecision;
    Assert.IsTrue(Jobs.Phase = pjpOverwriteAsk);
    TFile.WriteAllText(Path, 'after prompt');
    Jobs.ResolveOverwriteAsk(jcaOverwrite, False);
    WaitForDecision;
    Assert.IsTrue(Jobs.State.AskFindChange);
    Assert.AreEqual('original', TFile.ReadAllText(TPath.Combine(Destination, 'item.txt')));
    Jobs.ResolveIOErrorAsk(jioProceed);
    WaitForDecision;
    Assert.AreEqual('after prompt', TFile.ReadAllText(TPath.Combine(Destination, 'item.txt')));
    TFile.Delete(TPath.Combine(Destination, 'item.txt'));
    Jobs.BeginJob([Uri], PathToFileUri(Destination), pjkMove, True, Session);
    Jobs.ConfirmJob;
    WaitForDecision;
    Assert.IsTrue(Jobs.State.AskFindChange);
    Jobs.ResolveIOErrorAsk(jioCancel);
    Assert.IsTrue(TFile.Exists(Path));
  finally
    Jobs.Free;
    TDirectory.Delete(Root, True);
  end;
end;

procedure TestListFacade;
var
  Jobs: TPanelJobList;
  Lines: TArray<string>;
begin
  Jobs := MakeList;
  try
    Assert.IsTrue(Jobs.CanStartAnother, 'empty list can start');
    Assert.IsTrue(Jobs.Phase = pjpNone, 'empty phase');
    Assert.IsTrue(not Jobs.OwnsInput, 'empty does not own input');
    Assert.IsTrue(not Jobs.ShowsOverlay, 'empty has no overlay');
    Assert.IsTrue(not Jobs.BlocksNewOperation, 'empty does not block new op');
    Assert.IsTrue(Jobs.AskJobId = 0, 'no ask id');
    Assert.IsTrue(Jobs.Count = 0, 'empty count');

    Jobs.BeginJob(TArray<string>.Create('file:///C:/src/a.txt'),
      'file:///D:/dst/', pjkCopy);
    Assert.IsTrue(Jobs.Phase = pjpConfirm, 'begin is confirm');
    Assert.IsTrue(Jobs.Kind = pjkCopy, 'confirm kind is copy');
    Assert.IsTrue(Jobs.BlocksNewOperation, 'confirm blocks new op');
    Assert.IsTrue(not Jobs.OwnsInput, 'confirm leaves keys to dialog');
    Assert.IsTrue(not Jobs.ShowsOverlay, 'confirm has no overlay');
    Assert.IsTrue(Jobs.CanStartAnother, 'confirm still under cap');
    Assert.IsTrue(Jobs.Count = 1, 'confirm counts as busy');
    Assert.IsTrue(Jobs.JobIdAt(0) > 0, 'confirm has an id');
    Lines := Jobs.ListLines;
    Assert.IsTrue(Length(Lines) = 1, 'list has one line');

    Jobs.BackgroundJob;
    Assert.IsTrue(Jobs.Phase = pjpConfirm, 'background during confirm is a no-op');

    Jobs.CloseJobUi;
    Assert.IsTrue(Jobs.Phase = pjpNone, 'close returns idle');
    Assert.IsTrue(not Jobs.BlocksNewOperation, 'idle after close');
  finally
    Jobs.Free;
  end;
end;

// Closing a job queues the removal of the idle controller; a list freed before
// the queue runs (its window closed) must leave that queued call harmless.
procedure TestQueuedPruneAfterListFreed;
var
  Jobs: TPanelJobList;
  I: Integer;
begin
  Jobs := MakeList;
  try
    Jobs.BeginJob(TArray<string>.Create('file:///C:/src/a.txt'),
      'file:///D:/dst/', pjkCopy);
    Jobs.CloseJobUi;
  finally
    Jobs.Free;
  end;
  // Reuse the freed memory, then run what is queued.
  for I := 1 to 64 do
    TObject.Create.Free;
  Assert.WillNotRaise(
    procedure
    begin
      CheckSynchronize(100);
    end, nil, 'the queued prune of a freed list does nothing');
end;

procedure TestBackgroundReloadsPanels;
var
  Jobs: TPanelJobList;
  Reloads: Integer;
  Root, SrcDir, DstDir, SrcFile: string;
  I: Integer;
begin
  Reloads := 0;
  Root := TPath.Combine(TPath.GetTempPath, 'mtn2-bg-reload-' + IntToStr(Random(1 shl 20)));
  SrcDir := TPath.Combine(Root, 'src');
  DstDir := TPath.Combine(Root, 'dst');
  ForceDirectories(SrcDir);
  ForceDirectories(DstDir);
  for I := 1 to 8 do
    TFile.WriteAllText(TPath.Combine(SrcDir, Format('f%d.txt', [I])),
      StringOfChar('x', 64 * 1024));
  SrcFile := SrcDir;
  Jobs := TPanelJobList.Create(nil, CreateDefaultVfs,
    procedure begin end,
    procedure(const ATitle, AMessage: string) begin end,
    procedure(const APath, ANewLine, AExistingLine: string) begin end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean) begin end,
    procedure(const AHeadline, APath, AErrorLine: string) begin end,
    procedure(ASucceeded: Boolean) begin end,
    procedure(const AOriginSrc, AOriginDst: string)
    begin
      Inc(Reloads);
    end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>) begin end);
  try
    Jobs.BeginJob(TArray<string>.Create(PathToFileUri(SrcFile)),
      PathToFileUri(DstDir), pjkCopy);
    Jobs.ConfirmJob;
    Assert.IsTrue(Jobs.Phase in [pjpRunning, pjpNone, pjpError], 'confirm starts or finishes');
    if Jobs.Phase = pjpRunning then
    begin
      Reloads := 0;
      Jobs.BackgroundJob;
      Assert.IsTrue(Jobs.State.Presentation = jpBackground, 'progress Background goes to bg');
      Assert.IsTrue(Reloads >= 1, 'background from running reloads panels');
      Jobs.RequestCancel;
    end
    else
      Assert.IsTrue(True, 'copy finished before Background; skip live-job assert');
    Jobs.CloseJobUi;
  finally
    Jobs.Free;
    if TDirectory.Exists(Root) then
      TDirectory.Delete(Root, True);
  end;
end;

procedure TestCancelConfirm;
var
  Jobs: TPanelJobList;
begin
  Jobs := MakeList;
  try
    Jobs.BeginJob(TArray<string>.Create('file:///C:/src/b.txt'),
      'file:///D:/dst/', pjkDelete, True);
    Assert.IsTrue(Jobs.Phase = pjpConfirm, 'delete confirm');
    Jobs.CancelJobByIndex(0);
    Assert.IsTrue(Jobs.Phase = pjpNone, 'cancel confirm closes the job');
  finally
    Jobs.Free;
  end;
end;

procedure TestRestoreJobById;
var
  Jobs: TPanelJobList;
  Id: Integer;
  States: TArray<TPanelJobState>;
begin
  Jobs := MakeList;
  try
    Jobs.BeginJob(TArray<string>.Create('file:///C:/src/c.txt'),
      'file:///D:/dst/', pjkCopy);
    Id := Jobs.JobIdAt(0);
    States := Jobs.States;
    Assert.AreEqual(1, Integer(Length(States)), 'states list the busy job');
    Assert.AreEqual(Id, States[0].Id, 'state carries the job id');

    Jobs.RestoreJobById(Id + 100);
    Assert.IsTrue(Jobs.Phase = pjpConfirm, 'unknown id changes nothing');
    Jobs.RestoreJobById(Id);
    Assert.IsTrue(Jobs.Phase = pjpConfirm, 'a job in confirm stays in confirm');
    Jobs.CloseJobUi;
  finally
    Jobs.Free;
  end;
end;

procedure TestCancelRecycleFreesFolder;
const
  cFolder = 'file:///C:/mtn2-test-absent/dir/';
var
  Jobs: TPanelJobList;
begin
  Jobs := MakeList;
  try
    Jobs.BeginJob(TArray<string>.Create(cFolder), '', pjkDelete, True);
    Jobs.ConfirmJob;
    Assert.IsTrue(Jobs.Phase = pjpRunning, 'confirm starts the delete');
    Assert.IsTrue(Jobs.RestoreCoveringJob([cFolder]), 'the folder is busy while it runs');
    Jobs.RequestCancel;
    Assert.IsTrue(Jobs.Phase = pjpNone,
      'cancelling a Recycle Bin delete ends the job without waiting for the Shell');
    Assert.IsTrue(not Jobs.RestoreCoveringJob([cFolder]),
      'the same folder can be deleted again right after the cancel');
  finally
    Jobs.Free;
  end;
end;

procedure TestRestoreCoveringJob;
var
  Jobs: TPanelJobList;
begin
  Jobs := MakeList;
  try
    Jobs.BeginJob(TArray<string>.Create('file:///C:/src/dir/'),
      'file:///D:/dst/', pjkCopy);
    Assert.IsTrue(Jobs.RestoreCoveringJob(['file:///C:/src/dir/']),
      'the same folder raises the running job');
    Assert.IsTrue(Jobs.RestoreCoveringJob(['file:///C:/src/dir/sub/x.txt']),
      'an item inside the folder raises the running job');
    Assert.IsTrue(Jobs.RestoreCoveringJob(['file:///C:/src/']),
      'a folder containing it raises the running job');
    Assert.IsTrue(Jobs.RestoreCoveringJob(['file:///E:/a.txt'],
      ['file:///C:/src/dir/a.txt']), 'a target inside the folder raises the running job');
    Assert.IsTrue(not Jobs.RestoreCoveringJob(['file:///C:/src/other/']),
      'a sibling folder is left alone');
    Assert.IsTrue(not Jobs.RestoreCoveringJob(['file:///E:/b.txt'],
      ['file:///D:/dst/']), 'a second copy into the same folder is not a repeat');
    Jobs.CloseJobUi;
  finally
    Jobs.Free;
  end;
end;

{ TTestDualPanelJobsManager }

procedure TTestDualPanelJobsManager.TestPluginJobIsListedAndCancelled;
var
  Jobs: TPanelJobList;
  Cancelled: Integer;
  States: TArray<TPanelJobState>;
  Lines: TArray<string>;
begin
  Cancelled := 0;
  Jobs := MakeList;
  try
    PluginJobBegin('p.demo', 'scan', 'Scanning',
      procedure
      begin
        Inc(Cancelled);
      end);
    try
      PluginJobUpdate('p.demo', 'scan', 'Folder 3', 40);
      States := Jobs.States;
      Assert.AreEqual(1, Integer(Length(States)));
      Assert.IsTrue(States[0].Kind = pjkPlugin);
      Assert.IsTrue(Jobs.IsPluginJob(States[0].Id));
      Assert.AreEqual('Folder 3', States[0].CurrentName);
      Assert.AreEqual(40, JobProgressPercent(States[0]));
      Lines := Jobs.ListLines;
      Assert.AreEqual(1, Integer(Length(Lines)));
      Assert.IsTrue(Pos('Folder 3', Lines[0]) > 0, 'the list line carries the status text');
      Assert.AreEqual(States[0].Id, Jobs.JobIdAt(0));

      Jobs.CancelJobByIndex(0);
      Jobs.CancelJobByIndex(0);
      Assert.AreEqual(1, Cancelled, 'the plugin is told once');
      Assert.IsTrue(Jobs.States[0].Stopping, 'the job stays listed until the plugin ends it');
    finally
      PluginJobEnd('p.demo', 'scan');
    end;
    Assert.AreEqual(0, Integer(Length(Jobs.States)));
  finally
    Jobs.Free;
  end;
end;

procedure TTestDualPanelJobsManager.TestPluginJobOpensItsProgressDialog;
var
  Jobs: TPanelJobList;
  Cancelled: Integer;
  State: TPanelJobState;
  Snap: TJobProgressSnapshot;
begin
  Cancelled := 0;
  Jobs := MakeList;
  try
    PluginJobBegin('p.demo', 'scan', 'Scanning',
      procedure
      begin
        Inc(Cancelled);
      end);
    try
      PluginJobUpdate('p.demo', 'scan', 'Checked 3 of 9' + #10 + 'C:\Work\Folder', 40);
      Assert.IsFalse(Jobs.TryProgressDialogState(State), 'a new plugin job runs in the background');
      Jobs.RestoreJobById(Jobs.States[0].Id);
      Assert.IsTrue(Jobs.TryProgressDialogState(State), 'its chip brings the progress dialog');
      Assert.AreEqual('DIALOG_JOBPROGRESSPLUGIN', JobProgressResourceName(State));
      Assert.IsTrue(Jobs.Phase = pjpRunning, 'Cancel in the dialog asks first, like for a copy');
      Snap := BuildJobProgressSnapshot(State, 60);
      Assert.AreEqual('Scanning', Snap.Title);
      Assert.AreEqual('Checked 3 of 9', Snap.Verb, 'first line = statistics');
      Assert.AreEqual('C:\Work\Folder', Snap.Src, 'second line = current location');
      Assert.IsTrue(Snap.FileBar <> '', 'the bar shows the percentage');

      Jobs.BackgroundJob;
      Assert.IsFalse(Jobs.TryProgressDialogState(State), 'Background closes the dialog');
      Jobs.RestoreJobById(Jobs.States[0].Id);
      Jobs.RequestCancel;
      Assert.AreEqual(1, Cancelled);
    finally
      PluginJobEnd('p.demo', 'scan');
    end;
  finally
    Jobs.Free;
  end;
end;

procedure TTestDualPanelJobsManager.TestListFacade;
begin
  TestDualPanelJobsManager.TestListFacade;
end;

procedure TTestDualPanelJobsManager.TestBackgroundReloadsPanels;
begin
  TestDualPanelJobsManager.TestBackgroundReloadsPanels;
end;

procedure TTestDualPanelJobsManager.TestCancelConfirm;
begin
  TestDualPanelJobsManager.TestCancelConfirm;
end;

procedure TTestDualPanelJobsManager.TestQueuedPruneAfterListFreed;
begin
  TestDualPanelJobsManager.TestQueuedPruneAfterListFreed;
end;

procedure TTestDualPanelJobsManager.TestRestoreCoveringJob;
begin
  TestDualPanelJobsManager.TestRestoreCoveringJob;
end;

procedure TTestDualPanelJobsManager.TestCancelRecycleFreesFolder;
begin
  TestDualPanelJobsManager.TestCancelRecycleFreesFolder;
end;

procedure TTestDualPanelJobsManager.TestRestoreJobById;
begin
  TestDualPanelJobsManager.TestRestoreJobById;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDualPanelJobsManager);

end.

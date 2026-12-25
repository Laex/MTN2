unit TestDualPanelJobRules;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDualPanelJobRules = class
  public
    [Test] procedure TestPredicates;
    [Test] procedure BackgroundMarksFollowSourceIndex;
    [Test] procedure InactiveJobsLeaveSourcesUnmarked;
    [Test] procedure TestConfirmCommand;
    [Test] procedure TestProgressFields;
    [Test] procedure TransferTimingUsesWholeJob;
    [Test] procedure TimingColumnsStayFixed;
    [Test] procedure RenameTimingCountsSelectedItems;
    [Test] procedure TimingWaitsForProgressAndTotals;
    [Test] procedure InvalidDurationsLeaveClockColumnsBlank;
    [Test] procedure DeleteTimingUsesItemsAndShellFractions;
    [Test] procedure TestParallel;
    [Test] procedure TestItemUrisIgnorePanelDirs;
    [Test] procedure TestDeletePreparing;
    [Test] procedure TestProgressTextIsTranslated;
    [Test] procedure TestStatusAndOrigin;
    [Test] procedure TestDeleteOneParts;
    [Test] procedure TestOnlyDiskFilesGoToRecycleBin;
    [Test] procedure TestTaskbarProgress;
    [Test] procedure TestJobsOnOneDriveRunInTurn;
    [Test] procedure TestJobsOnOneVolumeRunInTurnWithoutDriveLetters;
    [Test] procedure TestHeldJobShowsInListAndChip;
    [Test] procedure TestSpeedPresetsCycle;
    [Test] procedure TestThrottleLimitsSpeed;
    [Test] procedure TestPausedThrottleEndsOnCancel;
    [Test] procedure TestConflictRuleNewer;
    [Test] procedure TestCompareFileTimesUsesSharedTolerance;
    [Test] procedure TestConflictRuleDifferentSize;
    [Test] procedure TestConflictRuleRenameAndPlainActions;
    [Test] procedure TestUniqueConflictPathSkipsTakenNames;
    [Test] procedure TestCopyInPlaceNameSkipsTakenNames;
    [Test] procedure TestQueueActionFiresOnlyWhenIdleAndClean;
    [Test] procedure TestQueueActionFromIndex;
    [TearDown] procedure TearDown;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils,
  uStrings,
  uDialogTypes,
  uVfsTypes, uPlatformPaths,
  uDualPanelTypes,
  uDualPanelUiTypes,
  uDualPanelJobRules, uDualPanelJobChips;

function FileJob(const ASrc, ADst: string): TPanelJobState;
begin
  Result := Default(TPanelJobState);
  Result.Phase := pjpRunning;
  Result.Kind := pjkCopy;
  Result.Presentation := jpBackground;
  Result.Sources := TArray<string>.Create(ASrc);
  Result.DestDirURI := ADst;
  Result.OriginSrcDirURI := JobOriginSrcDir(Result.Sources);
  Result.OriginDstDirURI := ADst;
  Result.FilesDone := 2;
  Result.FilesTotal := 5;
  Result.BytesDoneBase := 34;
  Result.BytesTotal := 100;
end;

procedure TestPredicates;
var
  S: TPanelJobState;
begin
  S := Default(TPanelJobState);
  Assert.IsTrue(not JobOwnsInput(S), 'idle does not own input');
  Assert.IsTrue(not JobBlocksNewOperation(S), 'idle does not block new op');
  Assert.IsTrue(not JobShowsOverlay(S), 'idle has no overlay');

  S.Phase := pjpRunning;
  S.Presentation := jpForeground;
  Assert.IsTrue(JobOwnsInput(S), 'fg running owns input');
  Assert.IsTrue(JobBlocksNewOperation(S), 'fg running blocks new op');
  Assert.IsTrue(not JobShowsOverlay(S), 'fg running uses JSON dialog not overlay');
  Assert.IsTrue(JobWantsProgressDialog(S), 'fg running wants progress dialog');
  Assert.IsTrue(JobBlocksPanelInput(S), 'fg running blocks panel clicks');

  S.Presentation := jpBackground;
  Assert.IsTrue(not JobOwnsInput(S), 'bg running does not own input');
  Assert.IsTrue(not JobBlocksNewOperation(S), 'bg running allows new op');
  Assert.IsTrue(not JobShowsOverlay(S), 'bg running hides overlay');
  Assert.IsTrue(not JobWantsProgressDialog(S), 'bg running has no progress dialog');

  S.Phase := pjpOverwriteAsk;
  S.Presentation := jpBackground;
  Assert.IsTrue(JobOwnsInput(S), 'ask owns input even if bg');
  Assert.IsTrue(JobBlocksNewOperation(S), 'ask blocks new op');
  Assert.IsTrue(not JobShowsOverlay(S), 'ask uses dialog not overlay');

  S.Phase := pjpQueued;
  Assert.IsTrue(not JobBlocksNewOperation(S), 'queued does not block new op');
  Assert.IsTrue(not JobOwnsInput(S), 'queued does not own input');

  S.Phase := pjpConfirm;
  Assert.IsTrue(JobBlocksNewOperation(S), 'confirm blocks new op');
  Assert.IsTrue(not JobOwnsInput(S), 'confirm leaves keys to dialog');

  Assert.IsTrue(CanStartAnotherJob(0), 'empty list can start');
  Assert.IsTrue(CanStartAnotherJob(7), '7 jobs can start');
  Assert.IsTrue(not CanStartAnotherJob(8), '8 jobs is the cap');
end;

procedure TestConfirmCommand;
begin
  Assert.IsTrue(JobConfirmWantsBackground(cDlgCmdBackground), 'background id');
  Assert.IsTrue(not JobConfirmWantsBackground(cDlgCmdOk), 'ok is not background');
  Assert.IsTrue(not JobConfirmWantsBackground(cDlgCmdCancel), 'cancel is not background');
end;

procedure TestItemUrisIgnorePanelDirs;
var
  Del: TPanelJobState;
  Items: TArray<string>;
begin
  Del := FileJob('file:///O:/Old/', '');
  Del.Kind := pjkDelete;
  Assert.IsTrue(Del.OriginSrcDirURI <> '', 'origin dir recorded');
  Items := CollectJobItemUris(Del);
  Assert.AreEqual(1, Integer(Length(Items)), 'only the source is an item');
  Assert.IsTrue(not JobUrisOverlap('file:///O:/Other/', Items[0]),
    'sibling of a deleted folder is not covered by the delete job');
  Assert.IsTrue(JobUrisOverlap('file:///O:/Old/sub/', Items[0]),
    'content of a deleted folder is covered');
end;

procedure TestProgressTextIsTranslated;
var
  S: TPanelJobState;
  Snap: TJobProgressSnapshot;
begin
  SetLocale('ru');
  try
    S := FileJob('file:///C:/src/a.txt', 'file:///D:/dst/');
    S.Presentation := jpForeground;
    S.ElapsedMs := 2000;
    S.BytesDoneBase := 0;
    S.ProgressDone := 2048;
    S.BytesTotal := 8192;
    Snap := BuildJobProgressSnapshot(S, 72);
    Assert.AreNotEqual('KB/s', T('ui.job.rateKB', 'KB/s'));
    Assert.AreEqual(T('ui.job.timing', '', [('       1 ' + T('ui.job.rateKB', 'KB/s')).PadRight(19),
      '00:00:02  ', '00:00:06  ']), Snap.Timing);
    Assert.IsTrue(Length(Snap.Timing) <= 72);
    Assert.AreNotEqual('Copy', Snap.Title, 'copy title follows the language');
    Assert.AreEqual(T('ui.job.titleCopy', 'Copy'), Snap.Title, 'copy title is the pack text');
    Assert.AreNotEqual('Copying the file', Snap.Verb, 'copy verb follows the language');
    Assert.AreEqual(T('ui.job.verbCopy', 'Copying the file'), Snap.Verb,
      'copy verb is the pack text');
    Assert.IsTrue(Pos('Files:', Snap.Files) = 0, 'files label follows the language');
    Assert.IsTrue(Pos('Bytes:', Snap.Bytes) = 0, 'bytes label follows the language');
    S.Kind := pjkDelete;
    Assert.AreNotEqual('Recycle', BuildJobProgressSnapshot(S, 72).Title,
      'recycle title follows the language');
    S.Scanning := True;
    Assert.IsTrue(Pos('Preparing', BuildJobProgressSnapshot(S, 72).Verb) = 0,
      'preparing text follows the language');
  finally
    SetLocale('en');
  end;
end;

procedure TestDeletePreparing;
var
  S: TPanelJobState;
  Snap: TJobProgressSnapshot;
begin
  S := FileJob('file:///O:/Old/', '');
  S.Kind := pjkDelete;
  S.Presentation := jpForeground;
  S.FilesTotal := 1;
  S.Index := 0;
  Assert.AreEqual(0, JobDeletePercent(S), 'the only item is not done before it ends');
  S.FilesTotal := 4;
  S.Index := 2;
  Assert.AreEqual(50, JobDeletePercent(S), 'finished items drive the delete bar');
  S.Scanning := True;
  S.CurrentSrcPath := 'O:\Old';
  S.ProgressTotal := 100;
  S.ProgressDone := 100;
  Assert.AreEqual(50, JobDeletePercent(S),
    'while the next item is read the finished items show, not the last item');
  S.Index := 0;
  Assert.AreEqual(0, JobDeletePercent(S), 'nothing finished yet');
  S.ProgressTotal := 0;
  S.ProgressDone := 0;
  S.DeleteToRecycleBin := False;
  Snap := BuildJobProgressSnapshot(S, 72);
  Assert.IsTrue(Pos('Preparing', Snap.Verb) = 0,
    'a permanent delete only counts items, it does not wait for the Shell');
  Assert.IsTrue(Pos(T('ui.job.scanning', 'Scanning the folder'), Snap.Verb) = 1,
    'a permanent delete reads the tree');
  S.DeleteToRecycleBin := True;
  Snap := BuildJobProgressSnapshot(S, 72);
  Assert.IsTrue(Snap.Verb <> JobProgressVerb(pjkDelete), 'preparing replaces the verb');
  Assert.IsTrue(Pos('O:\Old', Snap.Src) > 0, 'the item being prepared is shown');
  Assert.IsTrue(Pos('0:', Snap.Verb) = 0, 'no clock before a second has passed');
  S.ScanElapsedSec := 83;
  Assert.IsTrue(Pos('1:23', BuildJobProgressSnapshot(S, 72).Verb) > 0,
    'the elapsed time shows while preparing');
  S.Scanning := False;
  Assert.AreEqual(JobProgressVerb(pjkDelete), BuildJobProgressSnapshot(S, 72).Verb,
    'the verb returns once progress is reported');
end;

procedure TestParallel;
var
  A, B: TPanelJobState;
begin
  JobSerializePerVolume := False;
  A := FileJob('file:///C:/src/a.txt', 'file:///D:/dst/');
  B := FileJob('file:///E:/other/b.txt', 'file:///F:/out/');
  Assert.IsTrue(CanRunParallel(A, B), 'two disjoint file:// jobs parallel');

  B := FileJob('file:///C:/src/a.txt', 'file:///F:/out/');
  Assert.IsTrue(not CanRunParallel(A, B), 'same source URI queues');

  B := FileJob('file:///C:/src/sub/x.txt', 'file:///F:/out/');
  Assert.IsTrue(CanRunParallel(A, B), 'the directory a job was started from is not locked');

  A := FileJob('file:///C:/src/dir/', 'file:///D:/dst/');
  B := FileJob('file:///C:/src/dir/x.txt', 'file:///F:/out/');
  Assert.IsTrue(not CanRunParallel(A, B), 'source inside the folder of a running job queues');
  B := FileJob('file:///C:/src/', 'file:///F:/out/');
  Assert.IsTrue(not CanRunParallel(A, B), 'folder containing the folder of a running job queues');
  B := FileJob('file:///C:/src/other/', 'file:///F:/out/');
  Assert.IsTrue(CanRunParallel(A, B), 'sibling folder runs in parallel');
  A := FileJob('file:///C:/src/a.txt', 'file:///D:/dst/');

  B := FileJob('file:///E:/other/b.txt', 'file:///D:/dst/');
  Assert.IsTrue(not CanRunParallel(A, B), 'same dest dir queues');

  A := FileJob('file:///C:/pack.zip!/inner/a.txt', 'file:///D:/dst/');
  B := FileJob('file:///C:/pack.zip!/inner/b.txt', 'file:///E:/out/');
  Assert.IsTrue(not CanRunParallel(A, B), 'same zip archive queues');

  A := FileJob('7z:///C:/a.7z!/x', 'file:///D:/dst/');
  B := FileJob('7z:///C:/a.7z!/y', 'file:///E:/out/');
  Assert.IsTrue(not CanRunParallel(A, B), 'same 7z archive queues');

  A := FileJob('sftp://u@h/a', 'file:///D:/dst/');
  B := FileJob('sftp://u@h/b', 'file:///E:/out/');
  Assert.IsTrue(not CanRunParallel(A, B), 'same sftp authority queues');

  B := FileJob('sftp://u@other/b', 'file:///E:/out/');
  Assert.IsTrue(CanRunParallel(A, B), 'different sftp hosts parallel');
end;

procedure TestProgressFields;
var
  S: TPanelJobState;
  Bar: string;
  Snap: TJobProgressSnapshot;
begin
  S := FileJob('file:///C:/src/a.txt', 'file:///D:/dst/');
  S.Presentation := jpForeground;
  S.CurrentSrcPath := 'C:\src\a.txt';
  S.CurrentDstPath := 'D:\dst\a.txt';
  S.FileProgressDone := 50;
  S.FileProgressTotal := 100;
  Assert.IsTrue(JobProgressVerb(pjkCopy) = 'Copying the file', 'copy verb');
  Assert.IsTrue(JobProgressVerb(pjkMove) = 'Moving the file', 'move verb');
  Assert.IsTrue(JobFilePercent(S) = 50, 'file percent');
  Assert.IsTrue(JobProgressPercent(S) = 34, 'total percent from bytes');
  Assert.IsTrue(JobProgressResourceName(S) = 'DIALOG_JOBPROGRESS', 'copy resource');
  Snap := BuildJobProgressSnapshot(S, 72);
  Assert.IsTrue((not Snap.IsError) and (Snap.Verb = 'Copying the file'), 'copy snapshot verb');
  Assert.IsTrue(Pos('50%', Snap.FileBar) > 0, 'snapshot file bar');
  Assert.IsTrue((Pos('Skipped:', Snap.Skipped) = 1) and (Snap.Skipped[Length(Snap.Skipped)] = '0'),
    'a copy shows its skipped counter, zero to begin with');
  S.FilesSkipped := 1234;
  Snap := BuildJobProgressSnapshot(S, 72);
  Assert.AreEqual(72, Length(Snap.Skipped), 'skipped line fills the dialog width');
  Assert.IsTrue(Pos('1', Copy(Snap.Skipped, Length(Snap.Skipped) - 4, 5)) > 0,
    'skipped count is on the right of the line');
  S.FilesSkipped := 0;
  S.Cancel := TJobCancelToken.Create;
  Assert.IsTrue(BuildJobProgressSnapshot(S, 72).Verb = 'Copying the file',
    'a job nobody asked to stop keeps its verb');
  S.Cancel.Cancel;
  Snap := BuildJobProgressSnapshot(S, 72);
  Assert.IsTrue((Snap.Verb <> '') and (Snap.Verb <> 'Copying the file'),
    'a stop request replaces the verb until the worker finishes');
  S.Cancel := nil;
  S.Kind := pjkDelete;
  Assert.IsTrue(JobProgressResourceName(S) = 'DIALOG_JOBPROGRESSDELETE', 'delete resource');
  S.Kind := pjkPlugin;
  Assert.IsTrue(JobProgressResourceName(S) = 'DIALOG_JOBPROGRESSPLUGIN', 'plugin resource');
  S.CanAttach := True;
  Assert.IsTrue(JobProgressResourceName(S) = 'DIALOG_JOBPROGRESSSEARCH',
    'a job that can keep its results in the panel gets the Panel button');
  S.CanAttach := False;
  S.Phase := pjpError;
  S.Message := '';
  Assert.IsTrue(JobProgressResourceName(S) = 'DIALOG_JOBPROGRESSERROR', 'error resource');
  Snap := BuildJobProgressSnapshot(S, 72);
  Assert.IsTrue(Snap.IsError and (Snap.Message = 'Error'), 'empty error snapshot');
  Bar := FormatJobProgressBar(20, 50);
  Assert.IsTrue(Pos('50%', Bar) > 0, 'bar shows percent');
  Assert.IsTrue(Length(Bar) = 20, 'bar fills requested width');
  Assert.IsTrue(Pos('1 234 567', JobProgressCountLine('Files:', 1234567, 10000000, 40)) > 0,
    'thousands grouped');
  Assert.IsTrue(Pos('10 000 000', JobProgressCountLine('Files:', 1234567, 10000000, 40)) > 0,
    'ten million grouped');
  Assert.IsTrue(Pos('12 / 34', JobProgressCountLine('Files:', 12, 34, 40)) > 0,
    'small counts ungrouped');
end;

procedure TestStatusAndOrigin;
var
  S: TPanelJobState;
  Line: string;
begin
  S := FileJob('file:///C:/src/a.txt', 'file:///D:/dst/');
  Assert.IsTrue(Pos('Copy 2/5', FormatJobProgressLine(S)) > 0, 'progress line has counts');
  Assert.IsTrue(Pos('34%', FormatJobProgressLine(S)) > 0, 'progress line has percent');
  Assert.IsTrue(Pos(' '#$00B7' ', FormatJobProgressLine(S)) > 0,
    'the separator is a middle dot, not a mis-decoded byte pair');
  Assert.IsTrue(Pos(JobKindGlyph(pjkCopy, False) + ' Copy ', FormatJobListLine(S)) = 1,
    'list line starts with the operation glyph');
  Line := FormatJobListLine(S);
  Assert.AreEqual(cJobListTaskW + cJobListItemW + cJobListFilesW + cJobListPctW +
    cJobListStateW + 4, Length(Line), 'every list line is as wide as its columns');
  Assert.AreEqual('2/5', Trim(Copy(Line, cJobListTaskW + cJobListItemW + 3,
    cJobListFilesW)), 'files column');
  Assert.AreEqual('34%', Trim(Copy(Line, cJobListTaskW + cJobListItemW +
    cJobListFilesW + 4, cJobListPctW)), 'percent column');
  Assert.AreEqual('a.txt', Trim(Copy(Line, cJobListTaskW + 2, cJobListItemW)),
    'item column shows the source name until a file reports');
  S.CurrentName := StringOfChar('x', 60);
  Assert.AreEqual(Length(Line), Length(FormatJobListLine(S)),
    'a long name is cut to its column');

  // Delete before the background count lands: five removed inside one
  // selected folder never reads "5/1"; the percent counts removed items.
  S := Default(TPanelJobState);
  S.Kind := pjkDelete;
  S.Sources := ['file:///C:/big'];
  S.FilesTotal := 1;
  S.FilesDone := 5;
  S.BytesTotal := 1000;
  Assert.IsTrue(Pos('Delete 5/5', FormatJobProgressLine(S)) > 0,
    'done never above the total: ' + FormatJobProgressLine(S));
  S.FilesTotal := 20;
  Assert.AreEqual(25, JobProgressPercent(S), 'delete percent from items, not bytes');
  Assert.IsTrue(JobOriginSrcDir(TArray<string>.Create('file:///C:/src/a.txt')) <> '',
    'origin src from parent');
  Assert.IsTrue(JobReloadTouchesUri('file:///C:/src', 'file:///C:/src'),
    'same URI reloads');
  Assert.IsTrue(JobReloadTouchesUri('file:///C:/src/', 'file:///C:/src'),
    'trailing slash still reloads');
  Assert.IsTrue(JobReloadTouchesUri('file:///C:/src', 'file:///C:/src/file.txt'),
    'panel is parent of origin file');
  Assert.IsTrue(JobReloadTouchesUri('file:///C:/src/sub', 'file:///C:/src'),
    'child of origin reloads');
  Assert.IsTrue(not JobReloadTouchesUri('file:///E:/elsewhere', 'file:///C:/src'),
    'unrelated URI does not reload');
  Assert.IsTrue(not JobReloadTouchesUri('file:///C:/src', ''),
    'empty origin does not match');
end;

{ TTestDualPanelJobRules }

procedure TTestDualPanelJobRules.BackgroundMarksFollowSourceIndex;
var
  Job: TPanelJobState;
  Index: TJobSourceIndex;
begin
  Job := Default(TPanelJobState);
  Job.Sources := ['file:///C:/src/a.txt', 'file:///C:/src/folder/'];
  Job.Kind := pjkDelete;
  Job.Presentation := jpBackground;
  Job.Phase := pjpQueued;
  Index := TJobSourceIndex.Create(Job.Sources);
  try
    Assert.IsTrue(Index.Mark(Job, Job.Sources[0]) = smDeletePending);
    Job.Phase := pjpRunning;
    Assert.IsTrue(Index.Mark(Job, Job.Sources[0]) = smDeleteCurrent);
    Assert.IsTrue(Index.Mark(Job, Job.Sources[1]) = smDeletePending);
    Assert.IsTrue(Index.Mark(Job, 'file:///C:/other/a.txt') = smNone);
    Job.Kind := pjkMove;
    Assert.IsTrue(Index.Mark(Job, Job.Sources[1]) = smMovePending);
    Job.Index := 1;
    Assert.IsTrue(Index.Mark(Job, Job.Sources[0]) = smNone);
    Assert.IsTrue(Index.Mark(Job, Job.Sources[1]) = smMoveCurrent);
  finally
    Index.Free;
  end;
end;

procedure TTestDualPanelJobRules.InactiveJobsLeaveSourcesUnmarked;
var
  Job: TPanelJobState;
  Index: TJobSourceIndex;
begin
  Job := Default(TPanelJobState);
  Job.Sources := ['file:///C:/src/a.txt'];
  Job.Kind := pjkMove;
  Job.Phase := pjpRunning;
  Index := TJobSourceIndex.Create(Job.Sources);
  try
    Assert.IsTrue(Index.Mark(Job, Job.Sources[0]) = smNone);
    Job.Presentation := jpBackground;
    Job.Kind := pjkCopy;
    Assert.IsTrue(Index.Mark(Job, Job.Sources[0]) = smNone);
    Job.Kind := pjkDelete;
    Job.Phase := pjpError;
    Assert.IsTrue(Index.Mark(Job, Job.Sources[0]) = smNone);
    Job.Phase := pjpNone;
    Assert.IsTrue(Index.Mark(Job, Job.Sources[0]) = smNone);
  finally
    Index.Free;
  end;
end;

procedure TTestDualPanelJobRules.TestPredicates;
begin
  TestDualPanelJobRules.TestPredicates;
end;

procedure TTestDualPanelJobRules.TestConfirmCommand;
begin
  TestDualPanelJobRules.TestConfirmCommand;
end;

procedure TTestDualPanelJobRules.TestProgressFields;
begin
  TestDualPanelJobRules.TestProgressFields;
end;

procedure TTestDualPanelJobRules.TestParallel;
begin
  TestDualPanelJobRules.TestParallel;
end;

procedure TTestDualPanelJobRules.TestItemUrisIgnorePanelDirs;
begin
  TestDualPanelJobRules.TestItemUrisIgnorePanelDirs;
end;

procedure TTestDualPanelJobRules.TestDeletePreparing;
begin
  TestDualPanelJobRules.TestDeletePreparing;
end;

procedure TTestDualPanelJobRules.TestProgressTextIsTranslated;
begin
  TestDualPanelJobRules.TestProgressTextIsTranslated;
end;

procedure TTestDualPanelJobRules.TestStatusAndOrigin;
begin
  TestDualPanelJobRules.TestStatusAndOrigin;
end;

procedure TTestDualPanelJobRules.TestDeleteOneParts;
var
  Prefix, Name, Suffix: string;
begin
  Assert.IsTrue(JobDeleteOneParts('file:///C:/NoSuchDir/a b.zip', True, Prefix, Name, Suffix));
  Assert.IsTrue(Pos('a b.zip', Name) > 0, 'name line holds the name');
  Assert.IsTrue(Pos('%s', Prefix + Name + Suffix) = 0, 'no placeholder left');
  Assert.IsTrue((Prefix <> '') and (Suffix <> ''), 'words around the name');
  Assert.IsTrue(Pos('a b.zip', Prefix + Suffix) = 0, 'name only on its own line');
  Assert.IsFalse(JobDeleteOneParts('', False, Prefix, Name, Suffix), 'no name');
end;

procedure TTestDualPanelJobRules.TestOnlyDiskFilesGoToRecycleBin;
begin
  Assert.IsTrue(JobCanRecycle(['file:///C:/a.txt', 'file:///C:/dir/']), 'files on disk');
  Assert.IsFalse(JobCanRecycle(['proc:///System%20(4)']), 'a process list row');
  Assert.IsFalse(JobCanRecycle(['svc:///Spooler']), 'a service list row');
  Assert.IsFalse(JobCanRecycle(['file:///C:/a.zip!/b.txt']), 'an entry inside an archive');
  Assert.IsFalse(JobCanRecycle(['file:///C:/a.txt', 'sftp://host/b.txt']),
    'one item without a Recycle Bin makes the whole delete permanent');
  Assert.IsFalse(JobCanRecycle([]), 'nothing to delete');
end;

procedure TTestDualPanelJobRules.TestTaskbarProgress;
var
  Jobs: TArray<TPanelJobState>;
  A, B: TPanelJobState;
  Pct: Integer;
begin
  Assert.IsTrue(JobTaskbarProgress(nil, Pct) = jtsNone, 'no jobs');

  A := FileJob('file:///C:/src/a.txt', 'file:///C:/dst');
  Jobs := [A];
  Assert.IsTrue(JobTaskbarProgress(Jobs, Pct) = jtsNormal, 'running job');
  Assert.AreEqual(34, Pct, 'percent of the job');

  B := A;
  B.Id := 2;
  B.BytesDoneBase := 66;
  Jobs := [A, B];
  Assert.IsTrue(JobTaskbarProgress(Jobs, Pct) = jtsNormal, 'two running jobs');
  Assert.AreEqual(50, Pct, 'mean percent of running jobs');

  B.Phase := pjpQueued;
  Jobs := [B];
  Assert.IsTrue(JobTaskbarProgress(Jobs, Pct) = jtsIndeterminate, 'only queued');

  B.Phase := pjpConfirm;
  Jobs := [B];
  Assert.IsTrue(JobTaskbarProgress(Jobs, Pct) = jtsNone, 'confirm dialog only');

  B.Phase := pjpError;
  Jobs := [A, B];
  Assert.IsTrue(JobTaskbarProgress(Jobs, Pct) = jtsError, 'failed job');

  B.Phase := pjpOverwriteAsk;
  Jobs := [A, B];
  Assert.IsTrue(JobTaskbarProgress(Jobs, Pct) = jtsPaused, 'waiting for an answer');
end;

procedure TTestDualPanelJobRules.TearDown;
begin
  JobSerializePerVolume := True;
end;

procedure TTestDualPanelJobRules.TestJobsOnOneVolumeRunInTurnWithoutDriveLetters;
var
  A, B: TPanelJobState;
begin
  if not PlatformPosixPaths then
    Exit;
  A := FileJob('file:///etc/a.txt', 'file:///tmp/dst/');
  B := FileJob('file:///usr/b.txt', 'file:///var/out/');
  Assert.AreEqual(PlatformVolumeId('/etc'), PlatformVolumeId('/etc/missing/dir'),
    'a path that does not exist yet is on the volume of its nearest parent');
  if PlatformVolumeId('/etc') = PlatformVolumeId('/usr') then
    Assert.IsFalse(CanRunParallel(B, A), 'two transfers on one volume queue');
  B := FileJob('file:///proc/b.txt', 'file:///proc/out/');
  Assert.IsTrue(CanRunParallel(B, A), 'transfers on different volumes run together');
end;

procedure TTestDualPanelJobRules.TestJobsOnOneDriveRunInTurn;
var
  A, B: TPanelJobState;
begin
  if PlatformPosixPaths then
    Exit;
  A := FileJob('file:///C:/src/a.txt', 'file:///D:/dst/');
  B := FileJob('file:///C:/other/b.txt', 'file:///F:/out/');
  Assert.IsFalse(CanRunParallel(B, A), 'two transfers reading drive C: queue');
  B := FileJob('file:///E:/other/b.txt', 'file:///D:/more/');
  Assert.IsFalse(CanRunParallel(B, A), 'two transfers writing drive D: queue');
  B := FileJob('file:///E:/other/b.txt', 'file:///F:/out/');
  Assert.IsTrue(CanRunParallel(B, A), 'transfers on different drives run together');
  B := FileJob('file:///C:/other/b.txt', 'file:///F:/out/');
  B.Kind := pjkDelete;
  Assert.IsTrue(CanRunParallel(B, A), 'a delete is not held back by a copy on its drive');
  JobSerializePerVolume := False;
  B := FileJob('file:///C:/other/b.txt', 'file:///F:/out/');
  Assert.IsTrue(CanRunParallel(B, A), 'the rule can be switched off');
end;

procedure TTestDualPanelJobRules.TestHeldJobShowsInListAndChip;
var
  S: TPanelJobState;
begin
  S := FileJob('file:///C:/src/a.txt', 'file:///D:/dst/');
  Assert.IsFalse(JobIsHeld(S));
  S.Paused := True;
  Assert.IsTrue(JobIsHeld(S), 'a paused running job is held');
  Assert.IsTrue(Pos('||', JobChipCaption(S)) > 0, 'the chip shows the pause mark');
  Assert.IsTrue(Pos(T('ui.job.statePaused', 'paused'), FormatJobListLine(S)) > 0,
    'the state column says paused');
  S.Phase := pjpNone;
  Assert.IsFalse(JobIsHeld(S), 'a finished job is not held');
  S := FileJob('file:///C:/src/a.txt', 'file:///D:/dst/');
  S.SpeedLimitKB := 5120;
  Assert.IsTrue(Pos('5 MB/s', FormatJobListLine(S)) > 0, 'the limit shows in the state column');
end;

procedure TTestDualPanelJobRules.TestSpeedPresetsCycle;
var
  Kb, I: Integer;
begin
  Kb := 0;
  for I := 1 to 4 do
  begin
    Kb := NextJobSpeedKB(Kb);
    Assert.IsTrue(Kb > 0, 'each step up is a limit');
  end;
  Assert.AreEqual(0, NextJobSpeedKB(Kb), 'after the last preset the limit is off');
  Assert.AreEqual('512 KB/s', JobSpeedText(512));
  Assert.AreEqual('5 MB/s', JobSpeedText(5120));
end;

procedure TTestDualPanelJobRules.TestThrottleLimitsSpeed;
var
  Token: TJobCancelToken;
  Ref: IJobCancelToken;
  Start, Elapsed: UInt64;
begin
  Token := TJobCancelToken.Create;
  Ref := Token;
  Token.SetLimitKBps(200);
  Start := TThread.GetTickCount64;
  JobThrottle(Ref, 51200);
  JobThrottle(Ref, 51200);
  Elapsed := TThread.GetTickCount64 - Start;
  Assert.IsTrue(Elapsed >= 400, 'one hundred KB at 200 KB/s takes about half a second');
  Assert.IsTrue(Elapsed < 3000, 'the wait is not much longer than asked');
  Token.SetLimitKBps(0);
  Start := TThread.GetTickCount64;
  JobThrottle(Ref, 100 * 1024 * 1024);
  Assert.IsTrue(TThread.GetTickCount64 - Start < 200, 'no limit, no wait');
end;

procedure TTestDualPanelJobRules.TestPausedThrottleEndsOnCancel;
var
  Token: TJobCancelToken;
  Ref: IJobCancelToken;
begin
  Token := TJobCancelToken.Create;
  Ref := Token;
  Token.SetPaused(True);
  Token.Cancel;
  JobThrottle(Ref, 1);
  Assert.IsTrue(Ref.IsCancellationRequested, 'a paused worker is released by a cancel');
end;

function FileInfo(ASize: Int64; AWriteUtc: TDateTime): TConflictFileInfo;
begin
  Result.Size := ASize;
  Result.WriteUtc := AWriteUtc;
end;

procedure TTestDualPanelJobRules.TestConflictRuleNewer;
const
  Day = 1;
begin
  Assert.IsTrue(ConflictRuleDecision(jcaOverwriteNewer, FileInfo(1, 10 + Day),
    FileInfo(1, 10)) = vcaOverwrite, 'a newer source overwrites');
  Assert.IsTrue(ConflictRuleDecision(jcaOverwriteNewer, FileInfo(1, 10),
    FileInfo(1, 10 + Day)) = vcaSkip, 'an older source is skipped');
  Assert.IsTrue(ConflictRuleDecision(jcaOverwriteNewer, FileInfo(1, 10),
    FileInfo(1, 10)) = vcaSkip, 'the same time is skipped');
  Assert.IsTrue(ConflictRuleDecision(jcaOverwriteNewer,
    FileInfo(1, 10 + 1 / SecsPerDay), FileInfo(1, 10)) = vcaSkip,
    'a one second difference is a FAT rounding, not a newer file');
end;

procedure TTestDualPanelJobRules.TestCompareFileTimesUsesSharedTolerance;
begin
  Assert.AreEqual(0, CompareFileTimes(10, 10), 'equal');
  Assert.AreEqual(0, CompareFileTimes(10 + 2 / SecsPerDay, 10),
    'two seconds is within the tolerance');
  Assert.AreEqual(1, CompareFileTimes(10 + 3 / SecsPerDay, 10), 'A newer');
  Assert.AreEqual(-1, CompareFileTimes(10, 10 + 3 / SecsPerDay), 'B newer');
  Assert.AreEqual(1, CompareFileTimes(10 + 1.5 / SecsPerDay, 10 + 1.3 / SecsPerDay),
    'both times have fractions: compared almost exactly');
  Assert.AreEqual(0, CompareFileTimes(10 + 1.505 / SecsPerDay, 10 + 1.5 / SecsPerDay),
    'exFAT 10 ms rounding is not a newer file');
  Assert.AreEqual(0, CompareFileTimes(10 + 1.5 / SecsPerDay, 10 + 2 / SecsPerDay),
    'a whole-second time on one side keeps the two-second tolerance');
  Assert.AreEqual(0, CompareFileTimes(0, 10), 'unknown time never decides');
  Assert.AreEqual(0, CompareFileTimes(10, 0), 'unknown time never decides');
end;

procedure TTestDualPanelJobRules.TestConflictRuleDifferentSize;
begin
  Assert.IsTrue(ConflictRuleDecision(jcaOverwriteDiffSize, FileInfo(5, 10),
    FileInfo(6, 10)) = vcaOverwrite, 'a different size overwrites');
  Assert.IsTrue(ConflictRuleDecision(jcaOverwriteDiffSize, FileInfo(6, 99),
    FileInfo(5, 10)) = vcaOverwrite, 'a larger newer source overwrites too');
  Assert.IsTrue(ConflictRuleDecision(jcaOverwriteDiffSize, FileInfo(5, 99),
    FileInfo(5, 10)) = vcaSkip, 'the same size is skipped whatever the time');
end;

procedure TTestDualPanelJobRules.TestConflictRuleRenameAndPlainActions;
var
  Any: TConflictFileInfo;
begin
  Any := FileInfo(1, 1);
  Assert.IsTrue(ConflictRuleDecision(jcaAutoRename, Any, Any) = vcaRename, 'auto-rename');
  Assert.IsTrue(ConflictRuleDecision(jcaOverwrite, Any, Any) = vcaOverwrite, 'overwrite');
  Assert.IsTrue(ConflictRuleDecision(jcaSkip, Any, Any) = vcaSkip, 'skip');
  Assert.IsTrue(ConflictRuleDecision(jcaAppend, Any, Any) = vcaAppend, 'append');
  Assert.IsTrue(ConflictRuleDecision(jcaCancel, Any, Any) = vcaCancel, 'cancel');
  Assert.IsTrue(ConflictActionIsRule(jcaOverwriteNewer), 'newer is a rule');
  Assert.IsTrue(ConflictActionIsRule(jcaOverwriteDiffSize), 'size is a rule');
  Assert.IsTrue(ConflictActionIsRule(jcaAutoRename), 'auto-rename is a rule');
  Assert.IsFalse(ConflictActionIsRule(jcaOverwrite), 'overwrite is a plain answer');
  Assert.IsFalse(ConflictActionIsRule(jcaCancel), 'cancel is a plain answer');
end;

procedure TTestDualPanelJobRules.TestUniqueConflictPathSkipsTakenNames;
var
  Taken: TArray<string>;
  Exists: TFunc<string, Boolean>;
begin
  Taken := ['C:\D\a (2).txt', 'C:\D\a (3).txt'];
  Exists :=
    function(APath: string): Boolean
    var
      T: string;
    begin
      for T in Taken do
        if SameText(T, APath) then
          Exit(True);
      Result := False;
    end;
  Assert.AreEqual('C:\D\a (4).txt', UniqueConflictPath('C:\D\a.txt', Exists),
    'the first free number');
  Assert.AreEqual('C:\D\b (2)', UniqueConflictPath('C:\D\b', Exists),
    'a name without an extension');
  Assert.AreEqual('C:\D\a.tar (2).gz', UniqueConflictPath('C:\D\a.tar.gz', Exists),
    'only the last extension is kept apart');
  Assert.AreEqual('C:\D\AquaSnap Pro 1.24 (2).1 Portable',
    UniqueConflictPath('C:\D\AquaSnap Pro 1.24.1 Portable', Exists),
    'a last-dot extension stays after the counter');
  Assert.AreEqual('C:\D\name only (2).',
    UniqueConflictPath('C:\D\name only.', Exists),
    'a no-extension mark stays on the free name');
end;

procedure TTestDualPanelJobRules.TestCopyInPlaceNameSkipsTakenNames;
var
  Dir, Source, Folder: string;
  Taken: TArray<string>;
  Exists: TFunc<string, Boolean>;
begin
  Dir := TPath.Combine('folder', 'sub');
  Source := TPath.Combine(Dir, 'report.pdf');
  Exists :=
    function(APath: string): Boolean
    begin
      Result := False;
    end;
  Assert.AreEqual('report (2).pdf', SuggestCopyInPlaceName(Source, Exists),
    'a file keeps its extension');
  Assert.AreEqual('report.pdf (2).txt',
    SuggestCopyInPlaceName(TPath.Combine(Dir, 'report.pdf.txt'), Exists),
    'only the file extension is set aside');
  Assert.AreEqual('a.tar (2).gz',
    SuggestCopyInPlaceName(TPath.Combine(Dir, 'a.tar.gz'), Exists),
    'the last extension of a file is kept');
  Assert.AreEqual('notes (2)', SuggestCopyInPlaceName(TPath.Combine(Dir, 'notes'), Exists),
    'a name without an extension');
  Assert.AreEqual('notes (2)', SuggestCopyInPlaceName(
    IncludeTrailingPathDelimiter(TPath.Combine(Dir, 'notes')), Exists),
    'a trailing separator is not part of the name');
  Assert.AreEqual('name only (2)',
    SuggestCopyInPlaceName(TPath.Combine(Dir, 'name only.'), Exists),
    'a no-extension mark is not shown in the suggested name');
  Assert.AreEqual('', SuggestCopyInPlaceName('', Exists), 'an empty path has no name');
  Assert.AreEqual('', SuggestCopyInPlaceName(Source, nil), 'no checker means no name');
  Taken := [TPath.Combine(Dir, 'report (2).pdf'), TPath.Combine(Dir, 'report (3).pdf')];
  Exists :=
    function(APath: string): Boolean
    var
      T: string;
    begin
      for T in Taken do
        if SameText(T, APath) then
          Exit(True);
      Result := False;
    end;
  Assert.AreEqual('report (4).pdf', SuggestCopyInPlaceName(Source, Exists),
    'taken numbers are skipped');
  Folder := TPath.Combine(TPath.GetTempPath, 'mtn2-copy-name-' +
    TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(TPath.Combine(Folder, 'AquaSnap Pro 1.24.1 Portable'));
  TDirectory.CreateDirectory(TPath.Combine(Folder, 'report.pdf.txt'));
  try
    Assert.AreEqual('AquaSnap Pro 1.24.1 Portable (2)',
      SuggestCopyInPlaceName(
        TPath.Combine(Folder, 'AquaSnap Pro 1.24.1 Portable'), Exists),
      'a folder keeps the counter at the end');
    Assert.AreEqual('report.pdf.txt (2)',
      SuggestCopyInPlaceName(TPath.Combine(Folder, 'report.pdf.txt'), Exists),
      'a folder is not split at a dot');
  finally
    TDirectory.Delete(Folder, True);
  end;
end;

procedure TTestDualPanelJobRules.TestQueueActionFiresOnlyWhenIdleAndClean;
begin
  Assert.IsTrue(QueueActionShouldFire(qaShutdown, 0, False), 'idle and clean fires');
  Assert.IsFalse(QueueActionShouldFire(qaNone, 0, False), 'nothing armed');
  Assert.IsFalse(QueueActionShouldFire(qaSleep, 1, False), 'a job is still busy');
  Assert.IsFalse(QueueActionShouldFire(qaClose, 0, True), 'a failure holds it back');
end;

procedure TTestDualPanelJobRules.TestQueueActionFromIndex;
begin
  Assert.IsTrue(QueueActionFromIndex(0) = qaNone, '0 -> none');
  Assert.IsTrue(QueueActionFromIndex(1) = qaSleep, '1 -> sleep');
  Assert.IsTrue(QueueActionFromIndex(2) = qaShutdown, '2 -> shut down');
  Assert.IsTrue(QueueActionFromIndex(3) = qaClose, '3 -> close');
  Assert.IsTrue(QueueActionFromIndex(-1) = qaNone, 'negative -> none');
  Assert.IsTrue(QueueActionFromIndex(9) = qaNone, 'out of range -> none');
end;

procedure TTestDualPanelJobRules.TimingColumnsStayFixed;
var
  S: TPanelJobState;
  Initial, Slow, Fast, LongRun: string;
begin
  SetLocale('en');
  S := Default(TPanelJobState);
  S.Kind := pjkCopy;
  S.Sources := ['a'];
  S.BytesTotal := Int64(1) shl 40;
  Initial := BuildJobProgressSnapshot(S, 72).Timing;
  S.ElapsedMs := 1000;
  S.ProgressDone := 1;
  Slow := BuildJobProgressSnapshot(S, 72).Timing;
  S.ProgressDone := 123456789;
  Fast := BuildJobProgressSnapshot(S, 72).Timing;
  S.ElapsedMs := 360000000;
  LongRun := BuildJobProgressSnapshot(S, 72).Timing;
  Assert.IsTrue(Pos('Elapsed', Initial) > 0);
  Assert.IsTrue(Pos('Remaining', Initial) > 0);
  Assert.AreEqual(Pos('Elapsed', Initial), Pos('Elapsed', Slow));
  Assert.AreEqual(Pos('Elapsed', Slow), Pos('Elapsed', Fast));
  Assert.AreEqual(Pos('Remaining', Initial), Pos('Remaining', Fast));
  Assert.AreEqual(Pos('Remaining', Fast), Pos('Remaining', LongRun));
  Assert.IsTrue(Pos('B/s', Slow) > 0);
  Assert.AreEqual(Pos('B/s', Slow), Pos('MB/s', Fast));
  Assert.IsTrue(Length(LongRun) <= 72);
end;

procedure TTestDualPanelJobRules.TransferTimingUsesWholeJob;
var
  S: TPanelJobState;
  Line: string;
begin
  SetLocale('en');
  S := FileJob('file:///C:/a', 'file:///D:/');
  S.ElapsedMs := 2000;
  S.BytesDoneBase := 1024;
  S.ProgressDone := 1024;
  S.BytesTotal := 8192;
  Line := BuildJobProgressSnapshot(S, 72).Timing;
  Assert.IsTrue(Pos('1 KB/s', Line) > 0, Line);
  Assert.IsTrue(Pos('00:00:02', Line) > 0, Line);
  Assert.IsTrue(Pos('00:00:06', Line) > 0, Line);
  S.Kind := pjkMove;
  S.BytesDoneBase := 0;
  S.ProgressDone := 2048 * 1024;
  Assert.IsTrue(Pos('1 MB/s', BuildJobProgressSnapshot(S, 72).Timing) > 0);
  S.ProgressDone := Int64(2) shl 30;
  Assert.IsTrue(Pos('1 GB/s', BuildJobProgressSnapshot(S, 72).Timing) > 0);
  S.ElapsedMs := 90061000;
  S.ProgressDone := 90061;
  Line := BuildJobProgressSnapshot(S, 72).Timing;
  Assert.IsTrue(Pos('25:01:01', Line) > 0, Line);
  Assert.IsTrue(Pos('1 B/s', Line) > 0, Line);
end;

procedure TTestDualPanelJobRules.RenameTimingCountsSelectedItems;
var
  S: TPanelJobState;
  Line: string;
begin
  SetLocale('en');
  S := Default(TPanelJobState);
  S.Kind := pjkMove;
  S.Sources := ['a', 'b', 'c', 'd'];
  S.Index := 2;
  S.BytesDoneBase := 2;
  S.BytesTotal := 1000000;
  S.ProgressTotal := 1;
  S.TotalsReady := True;
  S.ElapsedMs := 2000;
  Line := BuildJobProgressSnapshot(S, 72).Timing;
  Assert.IsTrue(Pos('1 items/s', Line) > 0, Line);
  Assert.IsTrue(Pos('00:00:02', Line) > 0, Line);
  Assert.IsTrue(Line.TrimRight.EndsWith('00:00:02'), Line);
end;

procedure TTestDualPanelJobRules.TimingWaitsForProgressAndTotals;
var
  S: TPanelJobState;

  procedure CheckBlankEstimate;
  var
    Line: string;
  begin
    Line := BuildJobProgressSnapshot(S, 72).Timing;
    Assert.IsTrue(Line.TrimRight.EndsWith('Remaining'), Line);
    Assert.IsTrue(Pos('00:00:03', Line) > 0, Line);
  end;

begin
  SetLocale('en');
  S := Default(TPanelJobState);
  S.Kind := pjkCopy;
  S.Sources := ['a', 'b'];
  S.ElapsedMs := 3000;
  S.BytesTotal := 100;
  CheckBlankEstimate;
  S.ProgressDone := 40;
  CheckBlankEstimate;
  S.TotalsReady := True;
  Assert.IsTrue(Pos('00:00:05', BuildJobProgressSnapshot(S, 72).Timing) > 0);
  S.Paused := True;
  CheckBlankEstimate;
  S.Paused := False;
  S.Scanning := True;
  CheckBlankEstimate;
  S.Scanning := False;
  S.ProgressTotal := 30;
  CheckBlankEstimate;
  S.ProgressTotal := 100;
  S.Stopping := True;
  CheckBlankEstimate;
end;

procedure TTestDualPanelJobRules.InvalidDurationsLeaveClockColumnsBlank;
var
  S: TPanelJobState;
  Line: string;
  Ms: Int64;
begin
  SetLocale('en');
  S := Default(TPanelJobState);
  S.Kind := pjkCopy;
  S.Sources := ['a'];
  S.ProgressDone := 1;
  S.BytesTotal := 2;
  for Ms in TArray<Int64>.Create(-1, 0, 999, Int64(36000000) * 1000, High(Int64)) do
  begin
    S.ElapsedMs := Ms;
    Line := BuildJobProgressSnapshot(S, 72).Timing;
    Assert.IsTrue(Pos(':', Line) = 0, Line);
    Assert.IsTrue(Length(Line) <= 72);
  end;
  S.ElapsedMs := 1000;
  S.BytesTotal := 36000000;
  Line := BuildJobProgressSnapshot(S, 72).Timing;
  Assert.IsTrue(Line.EndsWith('9999:59:59'), Line);
  Inc(S.BytesTotal);
  Line := BuildJobProgressSnapshot(S, 72).Timing;
  Assert.IsTrue(Line.TrimRight.EndsWith('Remaining'), Line);
  Assert.IsTrue(Pos('00:00:01', Line) > 0, Line);
end;

procedure TTestDualPanelJobRules.DeleteTimingUsesItemsAndShellFractions;
var
  S: TPanelJobState;
  Line: string;
begin
  SetLocale('en');
  S := Default(TPanelJobState);
  S.Kind := pjkDelete;
  S.Sources := ['a', 'b'];
  S.ElapsedMs := 5000;
  S.DeletedItemsBase := 7;
  S.ProgressDone := 3;
  S.ProgressTotal := 23;
  S.TotalsReady := True;
  Line := BuildJobProgressSnapshot(S, 72).Timing;
  Assert.IsTrue(Pos('2 items/s', Line) > 0, Line);
  Assert.IsTrue(Pos('00:00:10', Line) > 0, Line);
  S.DeletedBytesBase := 4096;
  S.FileProgressDone := 1024;
  Assert.IsTrue(Pos('1 KB/s', BuildJobProgressSnapshot(S, 72).Timing) > 0);
  S.Recycling := True;
  S.ProgressDone := 50;
  S.ProgressTotal := 100;
  Line := BuildJobProgressSnapshot(S, 72).Timing;
  Assert.IsTrue(Pos('00:00:15', Line) > 0, Line);
  Assert.IsTrue(Length(Line) <= 72);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDualPanelJobRules);

end.

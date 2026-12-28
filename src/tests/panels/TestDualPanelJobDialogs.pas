unit TestDualPanelJobDialogs;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDualPanelJobDialogs = class
  public
    [Test] procedure TestJobOptionMaps;
    [Test] procedure TestCopyAndMovePreserveTimestampsByDefault;
    [Test] [Category('WindowsOnly')] procedure TestDestAndPack;
    [Test] procedure TestCollectSources;
    [Test] procedure TestPanelFoldersAreSame;
    [Test] procedure TestPasteIntoSourceFolderWantsAName;
    [Test] procedure TestConfirmIntoSameFolderStaysOpen;
    [Test] procedure TestUnpackRegisteredSevenZipArchives;
    [Test] procedure TestPackIntoRenamedSevenZip;
    [Test] procedure TestTypedNameMakesANewItem;
    [Test] procedure TestCopyToMissingExtensionlessPathCreatesFile;
    [Test] procedure TestMoveToMissingExtensionlessPathCreatesFile;
    [Test] procedure TestNewNameRules;
    [Test] procedure TestSingleTargetReplacesTheFolder;
    [Test] [Category('WindowsOnly')] procedure TestSearchRootAndSync;
    [Test] procedure TestCloseProgressOnlyWhenProgress;
    [Test] procedure TestPrepareAskDefersNonProgress;
    [Test] procedure TestPrepareAskClosesProgress;
    [Test] procedure TestFlushSkipsWhileDialogVisible;
    [Test] procedure TestFlushClearsDeferredAsk;
    [Test] procedure TestSyncClosesProgressWithoutJob;
    [Test] procedure TestSyncLeavesOtherDialogAlone;
    [Test] procedure TestSyncReentryGuard;
    [Test] procedure TestConsumeOverwriteRename;
    [Test] procedure TestConsumeProgressStopWhenRunning;
    [Test] procedure TestConsumeProgressRejectWhenIdleFallsThrough;
    [Test] procedure TestConsumeJobListCancelAll;
    [Test] procedure TestConsumeStopConfirm;
    [Test] procedure TestKeepConfirmIfDialogStayed;
    [Test] procedure TemporaryPanelDuplicateOffersReferenceActions;
    [Test] procedure TestOverwriteAskOffersCompare;
    [Test] procedure TestOverwritePathFitsAvailableRows;
    [Test] procedure TestOverwritePathWrapsAtDirectoryBoundaries;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils,
  uDialogTypes, uDialogBuilders, uCharWidth,
  uDialogHost,
  uVfsTypes, uVfsRegistry,
  uDualPanelTypes,
  uDualPanelUiTypes,
  uDualPanelSelection,
  uDualPanelSync,
  uFindSession,
  uDualPanelJobDialogs,
  uDualPanelOperations,
  uDualPanelJobList,
  uDualPanelJobs,
  uDualPanelJobRules,
  uDualPanelFindDialogs;

procedure TestConfirmIntoSameFolderStaysOpen;
var
  Host: TDialogHost;
  Jobs: TPanelJobList;
  Controller: TJobDialogController;
  Fields: TDialogCommandFields;
  Warning, Dir: string;
begin
  Warning := '';
  Dir := TPath.Combine(TPath.GetTempPath, 'MTN2_SameFolderConfirm');
  Host := TDialogHost.Create(nil);
  Jobs := TPanelJobList.Create(nil, nil,
    procedure begin end,
    procedure(const ATitle, AMessage: string)
    begin
      Host.Open(BuildCopyMoveDialog(ATitle, AMessage,
        JobConfirmDestText(pjkCopy, PathToFileUri(Dir))), nil);
    end,
    procedure(const APath, ANewLine, AExistingLine: string) begin end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean) begin end,
    procedure(const AHeadline, APath, AErrorLine: string) begin end,
    procedure(ASucceeded: Boolean) begin end,
    procedure(const AOriginSrc, AOriginDst: string) begin end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>) begin end);
  Controller := TJobDialogController.Create(Host, Jobs, nil, nil);
  Controller.OnWarn :=
    procedure(const AMessage: string)
    begin
      Warning := AMessage;
    end;
  try
    Jobs.BeginJob(TArray<string>.Create(PathToFileUri(TPath.Combine(Dir, 'a.txt'))),
      PathToFileUri(Dir), pjkCopy);
    Assert.IsTrue(Jobs.Phase = pjpConfirm, 'the confirm dialog is up');
    Fields := Default(TDialogCommandFields);
    Fields.DestPath := Host.GetInputValue('job_dest');
    Fields.ExistingIdx := 0;
    Controller.DispatchCommand(hdkJobConfirm, 'ok', Fields);
    Assert.IsTrue(Jobs.Phase = pjpConfirm, 'confirming into the source folder starts nothing');
    Assert.IsTrue(Host.Visible, 'the dialog stays open');
    Assert.AreEqual(JobSameFolderWarning, Warning, 'a warning says why');
  finally
    Controller.Free;
    Jobs.Free;
    Host.Free;
  end;
end;

procedure CheckExtensionlessFileTarget(AKind: TPanelJobKind);
var
  Root, Source, Target: string;
  Host: TDialogHost;
  Jobs: TPanelJobList;
  Controller: TJobDialogController;
  Done, Success: Boolean;
  Started: UInt64;
begin
  Root := TPath.Combine(TPath.GetTempPath, TPath.GetGUIDFileName(False));
  Source := TPath.Combine(TPath.Combine(Root, 'source'), 'original.txt');
  Target := TPath.Combine(Root, 'Backup');
  Done := False;
  Success := False;
  Host := TDialogHost.Create(nil);
  Jobs := TPanelJobList.Create(nil, CreateDefaultVfs,
    procedure begin end,
    procedure(const ATitle, AMessage: string)
    begin
      Host.Open(BuildCopyMoveDialog(ATitle, AMessage,
        JobConfirmDestText(AKind, PathToFileUri(Root))), nil);
    end,
    nil, nil, nil,
    procedure(ASucceeded: Boolean)
    begin
      Success := ASucceeded;
      Done := True;
    end,
    nil, nil);
  Controller := TJobDialogController.Create(Host, Jobs, nil, nil);
  try
    TDirectory.CreateDirectory(ExtractFileDir(Source));
    TFile.WriteAllText(Source, 'contents');
    Jobs.BeginJob([PathToFileUri(Source)], PathToFileUri(Root), AKind);
    Host.SetInputValue('job_dest', Target);
    Controller.DispatchCommand(hdkJobConfirm, 'ok', ReadDialogCommandFields(Host));
    Started := TThread.GetTickCount64;
    while not Done and (TThread.GetTickCount64 - Started < 15000) do
      CheckSynchronize(20);
    Assert.IsTrue(Done, 'transfer timed out');
    Assert.IsTrue(Success);
    Assert.IsTrue(TFile.Exists(Target), 'Backup must be a file');
    Assert.AreEqual('contents', TFile.ReadAllText(Target));
    Assert.IsTrue(TFile.Exists(Source) = (AKind = pjkCopy));
  finally
    Controller.Free;
    Jobs.Free;
    Host.Free;
    TDirectory.Delete(Root, True);
  end;
end;

procedure TTestDualPanelJobDialogs.TestCopyToMissingExtensionlessPathCreatesFile;
begin
  CheckExtensionlessFileTarget(pjkCopy);
end;

procedure TTestDualPanelJobDialogs.TestMoveToMissingExtensionlessPathCreatesFile;
begin
  CheckExtensionlessFileTarget(pjkMove);
end;

procedure TestTypedNameMakesANewItem;
var
  Dir, Source, Err, Folder, Target: string;
begin
  Dir := TPath.Combine(TPath.GetTempPath, TPath.GetGUIDFileName(False));
  Source := PathToFileUri(TPath.Combine(Dir, 'a.txt'));
  Folder := TPath.Combine(Dir, 'sub');
  Target := TPath.Combine(Folder, 'copy.txt');
  ForceDirectories(Folder);
  try
    Assert.AreEqual(PathToFileUri(TPath.Combine(Dir, 'copy.txt')),
      JobNewNameTarget('copy.txt', Source, 1, Err), 'a bare name goes next to the item');
    Assert.AreEqual('', Err, 'a good name has no problem');
    Assert.AreEqual(PathToFileUri(TPath.Combine(Dir, 'copy.txt')),
      JobNewNameTarget('  copy.txt ', Source, 1, Err), 'spaces around the name are dropped');
    Assert.AreEqual(PathToFileUri(Target),
      JobNewNameTarget('sub' + PathDelim + 'copy.txt', Source, 1, Err));
    Assert.AreEqual('', Err);
    TFile.WriteAllText(Target, 'existing');
    Assert.AreEqual(PathToFileUri(Target), JobNewNameTarget(Target, Source, 1, Err),
      'an existing file is an explicit target for conflict handling');
    Assert.AreEqual(PathToFileUri(TPath.Combine(Dir, 'renamed')),
      JobNewNameTarget(TPath.Combine(Dir, 'renamed'), PathToFileUri(Folder), 1, Err),
      'a folder can be given a new name without an extension');
    Assert.AreEqual('', JobNewNameTarget(Folder, Source, 1, Err));
    Assert.AreEqual('', JobNewNameTarget(Target, Source, 2, Err));
    Assert.AreEqual('', JobNewNameTarget(Target + PathDelim, Source, 1, Err));
    Assert.AreEqual('', JobNewNameTarget('new/', Source, 1, Err));
    Assert.AreEqual('', JobNewNameTarget('.' + PathDelim + 'a.txt', Source, 1, Err));
    Assert.AreNotEqual('', Err);
    Assert.AreEqual('', JobNewNameTarget('D:copy.txt', Source, 1, Err), 'a colon makes it a path');
    Assert.AreEqual('', JobNewNameTarget('tmp:///', Source, 1, Err), 'a URI is a folder');
    Assert.AreEqual('', JobNewNameTarget('copy.txt', Source, 2, Err), 'several items go into a folder');
    Assert.AreEqual('', JobNewNameTarget('', Source, 1, Err), 'an empty field is no name');
    Assert.AreEqual('', JobNewNameTarget('a.txt', Source, 1, Err), 'the item''s own name is refused');
    Assert.AreNotEqual('', Err, 'the reason is given');
    Assert.AreEqual('', JobNewNameTarget('..', Source, 1, Err), 'two dots stay the parent folder');
    Assert.AreEqual('', Err, 'two dots are not an error');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TestNewNameRules;
begin
  Assert.AreEqual('', FileNameProblem('report 2024.final.txt'), 'an ordinary name');
  Assert.AreNotEqual('', FileNameProblem(''), 'empty');
  Assert.AreNotEqual('', FileNameProblem('.'), 'a dot');
  Assert.AreNotEqual('', FileNameProblem('..'), 'two dots');
  Assert.AreNotEqual('', FileNameProblem('a' + #1 + 'b'), 'a control character');
  Assert.AreNotEqual('', FileNameProblem('a/b'), 'a slash');
  Assert.AreNotEqual('', FileNameProblem(StringOfChar('x', 256)), 'longer than 255');
  Assert.AreEqual('', FileNameProblem(StringOfChar('x', 255)), 'exactly 255');
{$IFDEF MSWINDOWS}
  Assert.AreNotEqual('', FileNameProblem('a?b'), 'a question mark');
  Assert.AreNotEqual('', FileNameProblem('a<b'), 'an angle bracket');
  Assert.AreNotEqual('', FileNameProblem('trailing '), 'a trailing space');
  Assert.AreNotEqual('', FileNameProblem('trailing.'), 'a trailing dot');
  Assert.AreNotEqual('', FileNameProblem('con'), 'a reserved name');
  Assert.AreNotEqual('', FileNameProblem('NUL.txt'), 'a reserved name with an extension');
  Assert.AreEqual('', FileNameProblem('console.txt'), 'a name that only starts like a reserved one');
{$ELSE}
  Assert.AreEqual('', FileNameProblem('a?b'), 'a question mark is fine on Linux');
  Assert.AreEqual('', FileNameProblem('con'), 'a device name is fine on Linux');
  Assert.AreEqual('', FileNameProblem('trailing '), 'a trailing space is fine on Linux');
{$ENDIF}
end;

procedure TestSingleTargetReplacesTheFolder;
var
  Jobs: TPanelJobList;
  Dir, Target: string;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'MTN2_SingleTarget');
  Target := PathToFileUri(TPath.Combine(Dir, 'b.txt'));
  Jobs := TPanelJobList.Create(nil, nil,
    procedure begin end,
    procedure(const ATitle, AMessage: string) begin end,
    procedure(const APath, ANewLine, AExistingLine: string) begin end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean) begin end,
    procedure(const AHeadline, APath, AErrorLine: string) begin end,
    procedure(ASucceeded: Boolean) begin end,
    procedure(const AOriginSrc, AOriginDst: string) begin end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>) begin end);
  try
    Jobs.BeginJob(TArray<string>.Create(PathToFileUri(TPath.Combine(Dir, 'a.txt'))),
      PathToFileUri(TPath.Combine(Dir, 'other')), pjkCopy);
    Assert.IsTrue(Jobs.Phase = pjpConfirm, 'the confirm dialog is up');
    Jobs.SetSingleTarget(Target);
    Assert.IsTrue(Length(Jobs.State.DestURIs) = 1, 'the item has an exact target');
    Assert.AreEqual(Target, Jobs.State.DestURIs[0], 'the target is the typed name');
    Assert.AreEqual(Dir, FileUriToPath(Jobs.State.DestDirURI), 'the folder is the target''s parent');
    Jobs.SetSingleTarget('');
    Assert.IsTrue(Length(Jobs.State.DestURIs) = 0, 'an empty target goes back to the folder');
  finally
    Jobs.Free;
  end;
end;

procedure TestPanelFoldersAreSame;
begin
  Assert.IsTrue(PanelFoldersAreSame('file:///C:/Work', 'file:///C:/Work'), 'identical folders');
  Assert.IsTrue(PanelFoldersAreSame('file:///C:/Work/', 'file:///C:/Work'), 'a trailing slash does not matter');
  Assert.IsFalse(PanelFoldersAreSame('file:///C:/Work', 'file:///C:/Other'), 'different folders');
  Assert.IsFalse(PanelFoldersAreSame('file:///C:/Work', 'file:///C:/Work/sub'), 'a subfolder is another folder');
  Assert.IsTrue(PanelFoldersAreSame('sftp://u@h/path/', 'sftp://u@h/path'), 'the same remote folder');
  Assert.IsFalse(PanelFoldersAreSame('sftp://u@h/a', 'sftp://u@h/b'), 'different remote folders');
end;

procedure TestPasteIntoSourceFolderWantsAName;
var
  Dir, Source, Sub, Root: string;
begin
  Dir := PathToFileUri(TPath.Combine(TPath.GetTempPath, 'MTN2_PasteHere'));
  Source := JoinFileUri(Dir, 'a.txt');
  Sub := JoinFileUri(Dir, 'sub');
  Assert.IsTrue(PasteWantsCopyInPlace(Source, Dir), 'the item''s own folder');
  Assert.IsTrue(PasteWantsCopyInPlace(Source, Dir + '/'), 'a trailing slash is the same folder');
  Assert.IsFalse(PasteWantsCopyInPlace(Source, Sub), 'another folder stays the copy dialog');
  Assert.IsFalse(PasteWantsCopyInPlace(Source + '!/inner', Dir), 'an archive entry stays the copy dialog');
  Assert.IsFalse(PasteWantsCopyInPlace('find://q/a.txt', Dir), 'a search result stays the copy dialog');
  Assert.IsFalse(PasteWantsCopyInPlace('sftp://u@h/path/a.txt', 'sftp://u@h/path'),
    'a remote item stays the copy dialog');
  Assert.IsFalse(PasteWantsCopyInPlace('', Dir), 'no source');
  Assert.IsFalse(PasteWantsCopyInPlace(Source, ''), 'no destination');
  Root := PathToFileUri(TPath.GetPathRoot(TPath.GetTempPath));
  Assert.IsFalse(PasteWantsCopyInPlace(Root, Root), 'a disk root has no parent folder');
end;

procedure TestJobOptionMaps;
var
  Rule: TJobConflictAction;
begin
  Assert.IsTrue(JobOverwriteModeFromIndex(-1) = jomAsk, 'negative index -> ask');
  Assert.IsTrue(JobOverwriteModeFromIndex(0) = jomAsk, '0 -> ask');
  Assert.IsTrue(JobOverwriteModeFromIndex(1) = jomOverwrite, '1 -> overwrite');
  Assert.IsTrue(JobOverwriteModeFromIndex(2) = jomSkip, '2 -> skip');
  Assert.IsTrue(JobRetryLimitFromIndex(0) = 0, 'retry 0 -> 0');
  Assert.IsTrue(JobRetryLimitFromIndex(1) = 1, 'retry 1 -> 1');
  Assert.IsTrue(JobRetryLimitFromIndex(2) = 3, 'retry 2 -> 3');
  Assert.IsTrue(JobRetryLimitFromIndex(-1) = 1, 'retry other -> 1');
  Assert.IsTrue(JobConflictActionFromCommand(cDlgCmdOverwrite) = jcaOverwrite, 'overwrite cmd');
  Assert.IsTrue(JobConflictActionFromCommand(cDlgCmdSkip) = jcaSkip, 'skip cmd');
  Assert.IsTrue(JobConflictActionFromCommand(cDlgCmdAppend) = jcaAppend, 'append cmd');
  Assert.IsTrue(JobConflictActionFromCommand(cDlgCmdCancel) = jcaCancel, 'cancel cmd');
  Assert.IsTrue(JobConflictActionFromCommand(cDlgCmdOverwriteNewer) = jcaOverwriteNewer, 'newer cmd');
  Assert.IsTrue(JobConflictActionFromCommand(cDlgCmdOverwriteDiffSize) = jcaOverwriteDiffSize, 'diff size cmd');
  Assert.IsTrue(JobConflictActionFromCommand(cDlgCmdAutoRename) = jcaAutoRename, 'auto-rename cmd');
  Assert.IsTrue(JobConflictRuleFromIndex(3, Rule) and (Rule = jcaOverwriteNewer), 'index 3 -> newer');
  Assert.IsTrue(JobConflictRuleFromIndex(4, Rule) and (Rule = jcaOverwriteDiffSize), 'index 4 -> diff size');
  Assert.IsTrue(JobConflictRuleFromIndex(5, Rule) and (Rule = jcaAutoRename), 'index 5 -> auto-rename');
  Assert.IsFalse(JobConflictRuleFromIndex(2, Rule), 'index 2 is a plain mode');
  Assert.IsTrue(JobConfirmWantsBackground(cDlgCmdBackground), 'background confirm cmd');
  Assert.IsTrue(not JobConfirmWantsBackground(cDlgCmdOk), 'ok stays foreground');
  Assert.IsTrue(JobDeleteFailActionFromCommand(cDlgCmdOk, True) = jdaPermanent, 'recycle ok -> permanent');
  Assert.IsTrue(JobDeleteFailActionFromCommand(cDlgCmdRetry, False) = jdaRetry, 'wipe retry');
  Assert.IsTrue(JobDeleteFailActionFromCommand(cDlgCmdSkip, True) = jdaSkip, 'skip');
  Assert.IsTrue(JobDeleteFailActionFromCommand(cDlgCmdSkipAll, False) = jdaSkipAll, 'skip all');
  Assert.IsTrue(JobDeleteFailActionFromCommand(cDlgCmdCancel, True) = jdaCancel, 'cancel delete');
end;

procedure TestDestAndPack;
var
  Err: string;
  Src: TArray<string>;
begin
  Assert.IsTrue(JobConfirmDestUri(pjkCopy, '', 'file:///C:/dst/') = 'file:///C:/dst/',
    'empty dest keeps fallback');
  Assert.IsTrue(FileUriToPath('tmp:///') = '', 'tmp URI is not a local path');
  Assert.AreEqual('C:\Folder1\misc',
    FileUriToPath(PathToFileUri(JobResolveRelativeDest('misc', 'file:///C:/Folder1/'))),
    'relative dest is anchored at the folder of the sources');
  Assert.AreEqual('C:\Folder1\sub\misc',
    FileUriToPath(PathToFileUri(JobResolveRelativeDest('sub\misc', 'file:///C:/Folder1/'))),
    'relative dest with a subfolder');
  Assert.AreEqual('D:\out', JobResolveRelativeDest('D:\out', 'file:///C:/Folder1/'),
    'absolute dest is kept');
  Assert.AreEqual('tmp:///', JobResolveRelativeDest('tmp:///', 'file:///C:/Folder1/'),
    'URI dest is kept');
  Assert.AreEqual('misc', JobResolveRelativeDest('misc', 'file:///C:/a.zip!/'),
    'base inside an archive is not a local folder');
  Assert.IsTrue(JobConfirmDestUri(pjkCopy, '', 'tmp:///') = 'tmp:///',
    'empty dest keeps tmp fallback');
  Assert.IsTrue(JobConfirmDestUri(pjkCopy, 'tmp:///', 'tmp:///') = 'tmp:///',
    'typed tmp URI is not converted to file://');
  Assert.IsTrue(JobDestRejectedReason(pjkCopy, 'tmp:///') = '',
    'copy onto tmp panel is allowed');
  Assert.IsTrue(FileUriToPath('ws:///') = '', 'ws URI is not a local path');
  Assert.IsTrue(IsWorkspaceUri('ws:///'), 'ws:/// is workspace');
  Assert.IsTrue(not IsWorkspaceUri('wasmdemo:///'), 'wasmdemo is not workspace');
  Assert.IsTrue(JoinVfsUri('ws:///', 'x.txt') = 'ws:///x.txt', 'ws join is hierarchical');
  Assert.IsTrue(JoinVfsUri('ws:///group', 'a.txt') = 'ws:///group/a.txt', 'ws nested join');
  Assert.IsTrue(ParentVfsUri('ws:///group/a.txt') = 'ws:///group', 'ws parent');
  Assert.IsTrue(ParentVfsUri('ws:///group') = 'ws:///', 'ws parent of child is root');
  Assert.IsTrue(ParentVfsUri('ws:///') = 'ws:///', 'ws root parent stays');
  Assert.IsTrue(VfsUriTitle('ws:///') = 'Workspace', 'ws root title');
  Assert.IsTrue(VfsUriTitle('ws:///group') = 'group', 'ws folder title');
  Assert.IsTrue(SameVfsUri('ws:///', 'ws://foo') = False, 'ws root is not a nested folder');
  Assert.IsTrue(SameVfsUri('ws:///a', 'ws:///A'), 'ws path compare is case-insensitive');
  Assert.IsTrue(JobConfirmDestUri(pjkCopy, 'ws:///', 'ws:///') = 'ws:///',
    'typed ws URI is not converted to file://');
  Assert.IsTrue(JobDestRejectedReason(pjkCopy, 'ws:///') = '',
    'copy onto workspace panel is allowed');
  Assert.IsTrue(SameVfsUri('tmp:///', 'tmp://foo'), 'tmp URIs compare as one root');
  Assert.IsTrue(not SameVfsUri('tmp:///', 'sys://folders'), 'tmp is not sys');
  Assert.AreEqual('file:///C:/a.zip!/', JobConfirmDestText(pjkCopy, 'file:///C:/a.zip!/'),
    'an archive destination is shown as its URI');
  Assert.AreEqual('file:///C:/a.zip!/', JobConfirmDestUri(pjkCopy,
    JobConfirmDestText(pjkCopy, 'file:///C:/a.zip!/'), ''),
    'the shown archive URI is read back unchanged');
  Assert.AreEqual('tmp:///', JobConfirmDestText(pjkCopy, 'tmp:///'));
  Assert.AreEqual(IncludeTrailingPathDelimiter('C:\dst'),
    JobConfirmDestText(pjkCopy, PathToFileUri('C:\dst')), 'a folder keeps the trailing slash');
  Assert.AreEqual('C:\out\pack.zip', JobConfirmDestText(pjkPack, PathToFileUri('C:\out\pack.zip')),
    'a pack target has no trailing slash');
  Assert.IsTrue(JobConfirmDestUri(pjkPack, 'C:\out\pack', 'file:///C:/dst/') =
    PathToFileUri('C:\out\pack.zip'), 'pack dest gains .zip');
  Assert.AreEqual(PathToFileUri('C:\out\pack.7z'),
    JobConfirmDestUri(pjkPack, 'C:\out\pack', 'file:///C:/dst/', cPackType7z, cPackTypeZip),
    'a name without extension gets the picked type');
  Assert.AreEqual(PathToFileUri('C:\out\pack.7z'),
    JobConfirmDestUri(pjkPack, 'C:\out\pack.zip', 'file:///C:/dst/', cPackType7z, cPackTypeZip),
    'a changed type replaces the typed extension');
  Assert.AreEqual(PathToFileUri('C:\out\pack.zip'),
    JobConfirmDestUri(pjkPack, 'C:\out\pack.7z', 'file:///C:/dst/', cPackTypeZip, cPackType7z),
    'a changed type replaces .7z too');
  Assert.AreEqual(PathToFileUri('C:\out\pack.7z'),
    JobConfirmDestUri(pjkPack, 'C:\out\pack.7z', 'file:///C:/dst/', cPackTypeZip, cPackTypeZip),
    'an unchanged type keeps the extension typed in the name');
  Assert.AreEqual(PathToFileUri('C:\out\pack.tar.7z'),
    JobConfirmDestUri(pjkPack, 'C:\out\pack.tar', 'file:///C:/dst/', cPackType7z, cPackType7z),
    'an unknown extension is kept and the type is appended');
  Assert.AreEqual(0, JobPackLevelFromIndex(0), 'Store');
  Assert.AreEqual(5, JobPackLevelFromIndex(3), 'Normal');
  Assert.AreEqual(9, JobPackLevelFromIndex(5), 'Ultra');
  Assert.AreEqual(5, JobPackLevelFromIndex(-1), 'no pick -> Normal');
  Assert.AreEqual('.zip', JobPackArchiveExt(cPackTypeZip));
  Assert.AreEqual('.7z', JobPackArchiveExt(cPackType7z));
  Assert.AreEqual('D:\out\custom.v2.7z',
    JobPackPathForType('D:\out\custom.v2.ZIP', cPackType7z));
  Assert.AreEqual('custom.v2.zip', JobPackPathForType('custom.v2.7z', cPackTypeZip));
  Assert.AreEqual('custom.v2.7z', JobPackPathForType('custom.v2', cPackType7z));
  Assert.AreEqual('', JobPackPathForType('', cPackTypeZip));
  Assert.AreEqual(cPackType7z, JobPackTypeFromPath('C:\x\A.7Z'));
  Assert.AreEqual(-1, JobPackTypeFromPath('C:\x\a.rar'));
  Assert.IsTrue(JobConfirmDestUri(pjkPack, 'C:\out\a.7z', 'file:///C:/dst/') =
    PathToFileUri('C:\out\a.7z'), 'pack dest already 7z');
  Assert.IsTrue(CanSuggestDestination(pjkCopy, 'ws:///'));
  Assert.IsTrue(CanSuggestDestination(pjkCopy, 'sftp://host/Docs'));
  Assert.IsTrue(CanSuggestDestination(pjkCopy, 'mtp://phone/storage'));
  Assert.IsTrue(CanSuggestDestination(pjkCopy, '7z:///a.7z!/'));
  Assert.IsFalse(CanSuggestDestination(pjkCopy, '7z:///a.rar!/'));
  Assert.IsFalse(CanSuggestDestination(pjkCopy, 'jtree:///a.json'));
  Assert.IsFalse(CanSuggestDestination(pjkMove, 'find://7'));
  Assert.IsTrue(JobDestRejectedReason(pjkPack, '7z:///C:/a.7z!/') = '',
    'pack into 7z:// allowed');
  Assert.IsTrue(JobDestRejectedReason(pjkCopy, '7z:///C:/a.7z!/') = '',
    'copy into 7z:// allowed');
  Assert.IsTrue(JobDestRejectedReason(pjkDelete, 'zip://x') = '', 'delete ignores dest');
  Assert.IsTrue(JobDestRejectedReason(pjkCopy, 'file:///C:/a.zip!/inner') = '',
    'copy into a zip is written by the built-in ZIP layer');
  Assert.IsTrue(JobDestRejectedReason(pjkMove, 'file:///C:/a.zip!/') = '',
    'move into a zip allowed');
  Assert.IsTrue(JobDestRejectedReason(pjkCopy, 'file:///C:/a.zip!/b.zip!/x') <> '',
    'copy into a nested archive rejected');
  Assert.IsTrue(JobDestRejectedReason(pjkCopy, 'sys://folders') <> '', 'copy into sys folders rejected');
  Assert.IsTrue(JobDestRejectedReason(pjkCopy, 'sftp://u@h/path') = '',
    'copy onto sftp:// is allowed');
  Assert.IsTrue(JobDestRejectedReason(pjkMove, 'sftp://u@h/path') = '',
    'move onto sftp:// is allowed');
  Assert.IsTrue(JobDestFailTitle(pjkMove) = 'Move failed', 'move title');
  Assert.IsTrue(JobDestFailTitle(pjkPack) = 'Pack failed', 'pack title');
  Assert.IsTrue(JobDestFailTitle(pjkCopy) = 'Copy failed', 'copy title');

  SetLength(Src, 2);
  Src[0] := PathToFileUri('C:\work\proj\a.txt');
  Src[1] := PathToFileUri('C:\work\proj\b.txt');
  Assert.AreEqual('proj.zip', SuggestPackArchiveName(Src), 'name of the source folder');
  Assert.AreEqual('proj.7z', SuggestPackArchiveName(Src, cPackType7z), '7z extension');
  Src[0] := PathToFileUri('C:\a.txt');
  Src[1] := PathToFileUri('C:\b.txt');
  Assert.AreEqual('C.zip', SuggestPackArchiveName(Src), 'drive root -> drive letter');
  SetLength(Src, 1);
  Src[0] := PathToFileUri('C:\work\proj\sub');
  Assert.AreEqual('sub.zip', SuggestPackArchiveName(Src, cPackTypeZip, True));
  Src[0] := PathToFileUri('C:\work\Project.v2');
  Assert.AreEqual('Project.v2.7z', SuggestPackArchiveName(Src, cPackType7z, True));
  Src[0] := PathToFileUri('C:\work\report.v2.docx');
  Assert.AreEqual('report.v2.zip', SuggestPackArchiveName(Src));
  Src[0] := PathToFileUri('C:\work\.gitignore');
  Assert.AreEqual('.gitignore.zip', SuggestPackArchiveName(Src));
  Src[0] := PathToFileUri('C:\a.txt');
  Assert.AreEqual('a.zip', SuggestPackArchiveName(Src));
  Src[0] := 'sys://folders';
  Assert.AreEqual('archive.zip', SuggestPackArchiveName(Src), 'no local folder -> archive');
  SetLength(Src, 0);
  Assert.AreEqual('archive.7z', SuggestPackArchiveName(Src, cPackType7z), 'no sources');
  SetLength(Src, 1);
  Src[0] := 'file:///C:/docs/folder/';
  Assert.IsTrue(not SourcesContainArchive(Src), 'plain file is not archive');
  Src[0] := 'file:///C:/a.zip!/x';
  Assert.IsTrue(SourcesContainArchive(Src), 'zip inner path is archive');

  Src[0] := 'file:///C:/a.txt';
  Assert.IsTrue(not UnpackSourcesAreValid(Src, Err), 'plain file not unpackable');
  Assert.IsTrue(Err <> '', 'unpack error message');
  Src[0] := 'file:///C:/a.zip';
  Assert.IsTrue(UnpackSourcesAreValid(Src, Err), 'zip file unpackable');
  Assert.IsTrue(Err = '', 'no error on zip');
  Src[0] := 'file:///C:/a.zip!/inner';
  Assert.IsTrue(UnpackSourcesAreValid(Src, Err), 'archive chain unpackable');
  SetLength(Src, 0);
  Assert.IsTrue(not UnpackSourcesAreValid(Src, Err), 'empty sources not unpackable');
  Assert.IsTrue(Err = '', 'empty sources silent');
end;

procedure TestPackIntoRenamedSevenZip;
var
  Dir, Archive, Plain: string;
  Sig: TBytes;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-pack-' + TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  try
    Archive := TPath.Combine(Dir, 'data.8z');
    Plain := TPath.Combine(Dir, 'notes.8z');
    Sig := TBytes.Create($37, $7A, $BC, $AF, $27, $1C, 0, 4, 0, 0, 0, 0);
    TFile.WriteAllBytes(Archive, Sig);
    TFile.WriteAllText(Plain, 'just text, not an archive');
    Assert.IsTrue(IsSevenZipArchivePath(Archive), 'a renamed 7z file is recognised by its signature');
    Assert.IsFalse(IsSevenZipArchivePath(Plain), 'a text file with the same extension is not');
    Assert.IsFalse(IsSevenZipArchivePath(TPath.Combine(Dir, 'missing.8z')), 'a name that does not exist is not');
    Assert.IsTrue(IsSevenZipArchivePath(TPath.Combine(Dir, 'new.7z')), 'a .7z name needs no file');
    Assert.AreEqual(cPackType7z, JobPackTypeFromPath(Archive), 'the renamed archive packs as 7z');
    Assert.AreEqual(-1, JobPackTypeFromPath(Plain), 'a text file is no archive type');
    Assert.AreEqual(PathToFileUri(Archive),
      JobConfirmDestUri(pjkPack, Archive, 'file:///C:/dst/', cPackTypeZip, cPackTypeZip),
      'files are added to the renamed archive, no extension is appended');
    Assert.AreEqual(PathToFileUri(Plain + '.zip'),
      JobConfirmDestUri(pjkPack, Plain, 'file:///C:/dst/', cPackTypeZip, cPackTypeZip),
      'an unknown name still gets the picked extension');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TestCollectSources;
var
  Tab: TTab;
  Rows: TPanelRows;
  Src: TArray<string>;
begin
  Tab := MakeTab(1, 't', 'file:///C:/');
  SetLength(Rows, 3);
  Rows[0] := MakePanelRow('..', True, -1, '', '', 'file:///C:/parent', True);
  Rows[1] := MakePanelRow('a.txt', False, 1, '1', '', 'file:///C:/a.txt');
  Rows[2] := MakePanelRow('b.txt', False, 1, '1', '', 'file:///C:/b.txt');
  Tab.CursorIndex := 0;
  Src := CollectPanelJobSources(Tab, Rows);
  Assert.IsTrue(Length(Src) = 0, 'parent cursor is not a source');
  Tab.CursorIndex := 1;
  Src := CollectPanelJobSources(Tab, Rows);
  Assert.IsTrue((Length(Src) = 1) and (Src[0] = 'file:///C:/a.txt'), 'cursor file is source');
  TabSetSelected(Tab, Rows[1].URI, True);
  TabSetSelected(Tab, Rows[2].URI, True);
  Src := CollectPanelJobSources(Tab, Rows);
  Assert.IsTrue(Length(Src) = 2, 'selection collects both files');
  Assert.IsTrue(Src[0] = 'file:///C:/a.txt', 'selection order follows rows');
end;

procedure TestSearchRootAndSync;
var
  Items: TArray<TSyncItem>;
  Sources, Dests: TArray<string>;
  Root: string;
begin
  Root := ResolveSearchRootPath('file:///C:/');
  Assert.IsTrue((Root <> '') and (Root[Length(Root)] = PathDelim),
    'drive-root search path has delimiter');
  Assert.IsTrue(ResolveSearchRootPath('find://missing') = '', 'unknown find uri -> empty');
  Assert.IsTrue(Pos('zip', LowerCase(ResolveSearchRootPath('file:///C:/temp/a.zip!/inner'))) = 0,
    'archive search root is the zip parent dir');
  Assert.IsTrue(DirSyncUrisAreLocalFolders('file:///C:/a', 'file:///D:/b'), 'two file uris ok');
  Assert.IsTrue(not DirSyncUrisAreLocalFolders('file:///C:/a.zip!/x', 'file:///D:/b'),
    'archive src rejected');
  Assert.IsTrue(not DirSyncUrisAreLocalFolders('file:///C:/a', 'find://1'), 'find dst rejected');

  SetLength(Items, 3);
  Items[0].RelPath := 'a.txt';
  Items[0].SrcURI := 'file:///C:/src/a.txt';
  Items[0].DstURI := 'file:///D:/dst/a.txt';
  Items[0].Reason := srMissing;
  Items[1].RelPath := 'b.txt';
  Items[1].SrcURI := 'file:///C:/src/b.txt';
  Items[1].DstURI := 'file:///D:/dst/b.txt';
  Items[1].Reason := srNewer;
  Items[2].RelPath := 'c.txt';
  Items[2].SrcURI := 'file:///C:/src/c.txt';
  Items[2].DstURI := 'file:///D:/dst/c.txt';
  Items[2].Reason := srMissing;
  Assert.IsTrue(FormatDirSyncStatus(Items) = '3 to copy (2 missing, 1 newer)', 'status text');
  CollectDirSyncJobPairs(Items, Sources, Dests);
  Assert.IsTrue((Length(Sources) = 3) and (Sources[1] = Items[1].SrcURI), 'sync sources');
  Assert.IsTrue(Dests[2] = Items[2].DstURI, 'sync dests');
  Items[2].Reason := srNewerOnDst;
  SetLength(Items, 4);
  Items[3].RelPath := 'd.txt';
  Items[3].SrcURI := 'file:///D:/dst/d.txt';
  Items[3].DstURI := 'file:///C:/src/d.txt';
  Items[3].Reason := srConflict;
  Assert.IsTrue(Pos('conflict', FormatDirSyncStatus(Items)) > 0, 'two-way status names conflicts');
  CollectDirSyncJobPairs(Items, Sources, Dests, True);
  Assert.IsTrue(Length(Sources) = 3, 'two-way job skips the conflict');
  CollectDirSyncJobPairs(Items, Sources, Dests, False);
  Assert.IsTrue(Length(Sources) = 2, 'one-way job skips reverse and conflict');
end;

function MakeIdleJobs: TPanelJobList;
begin
  Result := TPanelJobList.Create(nil, nil,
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

procedure TestCopyAndMovePreserveTimestampsByDefault;
var
  Kind: TPanelJobKind;
  Kinds: TArray<TPanelJobKind>;
  Jobs: TPanelJobList;
begin
  Kinds := [pjkCopy, pjkMove];
  for Kind in Kinds do
  begin
    Jobs := MakeIdleJobs;
    try
      Jobs.BeginJob(TArray<string>.Create('file:///source'), 'file:///dest', Kind);
      Assert.IsTrue(Jobs.State.PreserveTimestamps,
        'copy and move preserve timestamps by default');
    finally
      Jobs.Free;
    end;
  end;
end;

procedure TestCloseProgressOnlyWhenProgress;
var
  Host: TDialogHost;
  Kind: THostDialogKind;
  Res: string;
begin
  Host := TDialogHost.Create(nil);
  try
    Kind := hdkOverwriteAsk;
    Res := 'keep';
    Host.Open(BuildConfirmDialog('t', 'm'), nil);
    Assert.IsFalse(JobUiCloseProgressForReplacement(Host, Kind, Res),
      'a non-progress dialog is not closed for replacement');
    Assert.IsTrue(Host.Visible, 'the dialog stays');
    Assert.AreEqual(hdkOverwriteAsk, Kind, 'kind is unchanged');
    Assert.AreEqual('keep', Res, 'progress resource is unchanged');

    Kind := hdkJobProgress;
    Res := 'progress';
    Assert.IsTrue(JobUiCloseProgressForReplacement(Host, Kind, Res),
      'progress may be replaced');
    Assert.IsFalse(Host.Visible, 'progress is closed');
    Assert.AreEqual(hdkNone, Kind, 'kind is cleared');
    Assert.AreEqual('', Res, 'progress resource is cleared');
  finally
    Host.Free;
  end;
end;

procedure TestPrepareAskDefersNonProgress;
var
  Host: TDialogHost;
  Kind: THostDialogKind;
  Res: string;
  Deferred: Boolean;
begin
  Host := TDialogHost.Create(nil);
  try
    Kind := hdkJobConfirm;
    Res := '';
    Deferred := False;
    Host.Open(BuildConfirmDialog('t', 'm'), nil);
    Assert.IsFalse(JobUiPrepareAsk(Host, Kind, Res, Deferred),
      'a confirm dialog blocks the ask');
    Assert.IsTrue(Deferred, 'the ask is deferred');
    Assert.IsTrue(Host.Visible, 'confirm stays open');
    Assert.AreEqual(hdkJobConfirm, Kind, 'kind is unchanged');
  finally
    Host.Free;
  end;
end;

procedure TestPrepareAskClosesProgress;
var
  Host: TDialogHost;
  Kind: THostDialogKind;
  Res: string;
  Deferred: Boolean;
  Job: TPanelJobState;
begin
  Host := TDialogHost.Create(nil);
  try
    Job := Default(TPanelJobState);
    Job.Phase := pjpRunning;
    Job.Presentation := jpForeground;
    Job.Kind := pjkCopy;
    Kind := hdkNone;
    Res := '';
    Deferred := True;
    JobUiOpenProgress(Host, Job, Kind, Res, nil);
    Assert.IsTrue(Host.Visible, 'progress is open');
    Assert.AreEqual(hdkJobProgress, Kind, 'kind is progress');
    Assert.AreNotEqual('', Res, 'progress resource is set');
    Assert.IsTrue(JobUiPrepareAsk(Host, Kind, Res, Deferred),
      'progress yields to the ask');
    Assert.IsFalse(Deferred, 'deferred flag is cleared');
    Assert.IsFalse(Host.Visible, 'progress is closed');
    Assert.AreEqual(hdkNone, Kind, 'kind is cleared for the ask opener');
    Assert.AreEqual('', Res, 'progress resource is cleared');
  finally
    Host.Free;
  end;
end;

procedure TestFlushSkipsWhileDialogVisible;
var
  Host: TDialogHost;
  Jobs: TPanelJobList;
  Deferred: Boolean;
begin
  Host := TDialogHost.Create(nil);
  Jobs := MakeIdleJobs;
  try
    Deferred := True;
    Host.Open(BuildConfirmDialog('t', 'm'), nil);
    JobUiFlushPendingAsk(Host, Jobs, Deferred);
    Assert.IsTrue(Deferred, 'flush waits while a dialog is up');
  finally
    Jobs.Free;
    Host.Free;
  end;
end;

procedure TestFlushClearsDeferredAsk;
var
  Host: TDialogHost;
  Jobs: TPanelJobList;
  Deferred: Boolean;
begin
  Host := TDialogHost.Create(nil);
  Jobs := MakeIdleJobs;
  try
    Deferred := True;
    JobUiFlushPendingAsk(Host, Jobs, Deferred);
    Assert.IsFalse(Deferred, 'a deferred ask is consumed when nothing is up');
  finally
    Jobs.Free;
    Host.Free;
  end;
end;

procedure TestSyncClosesProgressWithoutJob;
var
  Host: TDialogHost;
  Jobs: TPanelJobList;
  Kind: THostDialogKind;
  Res: string;
  Syncing: Boolean;
  Job: TPanelJobState;
begin
  Host := TDialogHost.Create(nil);
  Jobs := MakeIdleJobs;
  try
    Job := Default(TPanelJobState);
    Job.Phase := pjpRunning;
    Job.Presentation := jpForeground;
    Job.Kind := pjkCopy;
    Kind := hdkNone;
    Res := '';
    Syncing := False;
    JobUiOpenProgress(Host, Job, Kind, Res, nil);
    JobUiSyncProgress(Host, Jobs, Kind, Res, Syncing, nil);
    Assert.IsFalse(Host.Visible, 'progress closes when no job wants it');
    Assert.AreEqual(hdkNone, Kind, 'kind is cleared');
    Assert.AreEqual('', Res, 'progress resource is cleared');
    Assert.IsFalse(Syncing, 'syncing flag is left clear');
  finally
    Jobs.Free;
    Host.Free;
  end;
end;

procedure TestSyncLeavesOtherDialogAlone;
var
  Host: TDialogHost;
  Jobs: TPanelJobList;
  Kind: THostDialogKind;
  Res: string;
  Syncing: Boolean;
begin
  Host := TDialogHost.Create(nil);
  Jobs := MakeIdleJobs;
  try
    Kind := hdkJobConfirm;
    Res := 'x';
    Syncing := False;
    Host.Open(BuildConfirmDialog('t', 'm'), nil);
    JobUiSyncProgress(Host, Jobs, Kind, Res, Syncing, nil);
    Assert.IsTrue(Host.Visible, 'confirm stays');
    Assert.AreEqual(hdkJobConfirm, Kind, 'kind is unchanged');
    Assert.AreEqual('x', Res, 'progress resource is unchanged');
  finally
    Jobs.Free;
    Host.Free;
  end;
end;

procedure TestSyncReentryGuard;
var
  Host: TDialogHost;
  Jobs: TPanelJobList;
  Kind: THostDialogKind;
  Res: string;
  Syncing: Boolean;
begin
  Host := TDialogHost.Create(nil);
  Jobs := MakeIdleJobs;
  try
    Kind := hdkJobProgress;
    Res := 'held';
    Syncing := True;
    JobUiSyncProgress(Host, Jobs, Kind, Res, Syncing, nil);
    Assert.IsTrue(Syncing, 'reentry leaves the guard set');
    Assert.AreEqual(hdkJobProgress, Kind, 'kind is untouched while syncing');
    Assert.AreEqual('held', Res, 'progress resource is untouched while syncing');
  finally
    Jobs.Free;
    Host.Free;
  end;
end;

procedure TestConsumeOverwriteRename;
var
  Ops: TJobUiDialogCmdOps;
  Seen: string;
  Stopped: Boolean;
begin
  Seen := '';
  Stopped := False;
  Ops := Default(TJobUiDialogCmdOps);
  Ops.TryOverwriteRename :=
    function(const AId: string): Boolean
    begin
      Seen := AId;
      Result := True;
    end;
  Ops.RequestStop :=
    procedure
    begin
      Stopped := True;
    end;
  Assert.IsTrue(JobUiTryConsumeDialogCommand(hdkOverwriteAsk, 'rename', False, False, Ops),
    'rename is consumed');
  Assert.AreEqual('rename', Seen, 'rename handler sees the id');
  Assert.IsFalse(Stopped, 'stop is not requested');
end;

procedure TestConsumeProgressStopWhenRunning;
var
  Ops: TJobUiDialogCmdOps;
  Stopped, Early: Boolean;
begin
  Stopped := False;
  Early := False;
  Ops := Default(TJobUiDialogCmdOps);
  Ops.RequestStop :=
    procedure
    begin
      Stopped := True;
    end;
  Ops.AfterEarly :=
    procedure
    begin
      Early := True;
    end;
  Assert.IsTrue(JobUiTryConsumeDialogCommand(hdkJobProgress, cDlgCmdCancel, True, True, Ops),
    'running progress reject is consumed');
  Assert.IsTrue(Stopped, 'stop is requested');
  Assert.IsTrue(Early, 'early notify runs');
end;

procedure TestConsumeProgressRejectWhenIdleFallsThrough;
var
  Ops: TJobUiDialogCmdOps;
  Stopped: Boolean;
begin
  Stopped := False;
  Ops := Default(TJobUiDialogCmdOps);
  Ops.RequestStop :=
    procedure
    begin
      Stopped := True;
    end;
  Assert.IsFalse(JobUiTryConsumeDialogCommand(hdkJobProgress, cDlgCmdCancel, True, False, Ops),
    'idle progress reject falls through to dispatch');
  Assert.IsFalse(Stopped, 'stop is not requested when idle');
end;

procedure TestConsumeJobListCancelAll;
var
  Ops: TJobUiDialogCmdOps;
  Idx: Integer;
  All, Early: Boolean;
begin
  Idx := -2;
  All := False;
  Early := False;
  Ops := Default(TJobUiDialogCmdOps);
  Ops.JobListSelectedIndex :=
    function: Integer
    begin
      Result := 3;
    end;
  Ops.RequestJobListCancel :=
    procedure(AIndex: Integer; AAll: Boolean)
    begin
      Idx := AIndex;
      All := AAll;
    end;
  Ops.AfterEarly :=
    procedure
    begin
      Early := True;
    end;
  Assert.IsTrue(JobUiTryConsumeDialogCommand(hdkJobList, cDlgCmdCancelAll, True, False, Ops),
    'cancel-all is consumed');
  Assert.AreEqual(3, Idx, 'selected job index is passed');
  Assert.IsTrue(All, 'all flag is set');
  Assert.IsTrue(Early, 'early notify runs');
end;

procedure TestConsumeStopConfirm;
var
  Ops: TJobUiDialogCmdOps;
  Accepted, AfterStop: Boolean;
begin
  Accepted := False;
  AfterStop := False;
  Ops := Default(TJobUiDialogCmdOps);
  Ops.AnswerStopConfirm :=
    procedure(AAccepted: Boolean)
    begin
      Accepted := AAccepted;
    end;
  Ops.AfterStopConfirm :=
    procedure
    begin
      AfterStop := True;
    end;
  Assert.IsTrue(JobUiTryConsumeDialogCommand(hdkStopConfirm, cDlgCmdOk, False, False, Ops),
    'stop confirm is consumed');
  Assert.IsTrue(Accepted, 'accept is passed');
  Assert.IsTrue(AfterStop, 'stop-confirm flush runs');
end;

procedure TestKeepConfirmIfDialogStayed;
var
  Host: TDialogHost;
  Kind: THostDialogKind;
begin
  Host := TDialogHost.Create(nil);
  try
    Kind := hdkNone;
    Host.Open(BuildConfirmDialog('t', 'm'), nil);
    JobUiKeepConfirmIfDialogStayed(hdkJobConfirm, Kind, Host);
    Assert.AreEqual(hdkJobConfirm, Kind, 'kind is restored while dialog stays');

    Kind := hdkNone;
    Host.Close;
    JobUiKeepConfirmIfDialogStayed(hdkJobConfirm, Kind, Host);
    Assert.AreEqual(hdkNone, Kind, 'kind stays none when dialog closed');

    Kind := hdkNone;
    Host.Open(BuildConfirmDialog('t', 'm'), nil);
    JobUiKeepConfirmIfDialogStayed(hdkOverwriteAsk, Kind, Host);
    Assert.AreEqual(hdkNone, Kind, 'other prior kinds are not restored');
  finally
    Host.Free;
  end;
end;

{ TTestDualPanelJobDialogs }

procedure TTestDualPanelJobDialogs.TestCloseProgressOnlyWhenProgress;
begin
  TestDualPanelJobDialogs.TestCloseProgressOnlyWhenProgress;
end;

procedure TTestDualPanelJobDialogs.TestPrepareAskDefersNonProgress;
begin
  TestDualPanelJobDialogs.TestPrepareAskDefersNonProgress;
end;

procedure TTestDualPanelJobDialogs.TestPrepareAskClosesProgress;
begin
  TestDualPanelJobDialogs.TestPrepareAskClosesProgress;
end;

procedure TTestDualPanelJobDialogs.TestFlushSkipsWhileDialogVisible;
begin
  TestDualPanelJobDialogs.TestFlushSkipsWhileDialogVisible;
end;

procedure TTestDualPanelJobDialogs.TestFlushClearsDeferredAsk;
begin
  TestDualPanelJobDialogs.TestFlushClearsDeferredAsk;
end;

procedure TTestDualPanelJobDialogs.TestSyncClosesProgressWithoutJob;
begin
  TestDualPanelJobDialogs.TestSyncClosesProgressWithoutJob;
end;

procedure TTestDualPanelJobDialogs.TestSyncLeavesOtherDialogAlone;
begin
  TestDualPanelJobDialogs.TestSyncLeavesOtherDialogAlone;
end;

procedure TTestDualPanelJobDialogs.TestSyncReentryGuard;
begin
  TestDualPanelJobDialogs.TestSyncReentryGuard;
end;

procedure TTestDualPanelJobDialogs.TestConsumeOverwriteRename;
begin
  TestDualPanelJobDialogs.TestConsumeOverwriteRename;
end;

procedure TTestDualPanelJobDialogs.TestConsumeProgressStopWhenRunning;
begin
  TestDualPanelJobDialogs.TestConsumeProgressStopWhenRunning;
end;

procedure TTestDualPanelJobDialogs.TestConsumeProgressRejectWhenIdleFallsThrough;
begin
  TestDualPanelJobDialogs.TestConsumeProgressRejectWhenIdleFallsThrough;
end;

procedure TTestDualPanelJobDialogs.TestConsumeJobListCancelAll;
begin
  TestDualPanelJobDialogs.TestConsumeJobListCancelAll;
end;

procedure TTestDualPanelJobDialogs.TestConsumeStopConfirm;
begin
  TestDualPanelJobDialogs.TestConsumeStopConfirm;
end;

procedure TestOverwriteAskOffersCompare;
var
  Decl: TDialogDeclaration;
  I: Integer;
  Found: Boolean;
begin
  Decl := BuildOverwriteAskDialog('p', 'n', 'e');
  Found := False;
  for I := 0 to High(Decl.Controls) do
    if (Decl.Controls[I].Kind = dckButton) and
       (Decl.Controls[I].Id = cDlgCmdCompare) then
    begin
      Found := True;
      Assert.IsTrue(Decl.Controls[I].Row < Decl.Height, 'compare is inside the frame');
      Assert.IsTrue(Decl.Controls[I].Col + Decl.Controls[I].BoxW < Decl.Width,
        'compare fits the width');
    end;
  Assert.IsTrue(Found, 'the overwrite prompt has a compare button');
end;

procedure TTestDualPanelJobDialogs.TemporaryPanelDuplicateOffersReferenceActions;
var
  D: TDialogDeclaration;
  C: TDialogControl;
  Highlight: string;
  Replace, Skip, Cancel, Remember: Boolean;
begin
  D := BuildTmpDuplicateDialog('C:\Docs\file.txt', 80, 25);
  Replace := False;
  Skip := False;
  Cancel := False;
  Remember := False;
  for C in D.Controls do
    if C.Kind = dckButton then
    begin
      if C.Id = cDlgCmdOverwrite then Replace := True
      else if C.Id = cDlgCmdSkip then Skip := True
      else if C.Id = cDlgCmdCancel then Cancel := True
      else Assert.Fail('unexpected file operation: ' + C.Id);
    end
    else if C.Id = 'remember' then
      Remember := True
    else if C.Marked then
      Highlight := Highlight + C.Text;
  Assert.IsTrue(Replace and Skip and Cancel and Remember);
  Assert.AreEqual('file.txt', Highlight);
end;

procedure TTestDualPanelJobDialogs.TestOverwritePathWrapsAtDirectoryBoundaries;
  procedure CheckRows(const First, Second: string);
  var
    D: TDialogDeclaration;
    C: TDialogControl;
    Lines: array[1..2] of string;
  begin
    D := BuildOverwriteAskDialog(First + Second, 'new', 'existing', 80, 25);
    Assert.AreEqual(16, D.Height);
    for C in D.Controls do
      if (C.Kind = dckLabel) and (C.Row in [1, 2]) then
        Lines[C.Row] := Lines[C.Row] + C.Text;
    Assert.AreEqual(First, Lines[1]);
    Assert.AreEqual(Second, Lines[2]);
  end;
begin
  CheckRows('C:\' + StringOfChar('a', 42) + '\Project files\', 'report final.txt');
  CheckRows('sftp://host/' + StringOfChar('b', 42) + '/', 'monthly reports/data.csv');
  CheckRows('C:\' + StringOfChar('c', 61), 'cccc\report.txt');
  CheckRows('C:\' + StringOfChar('d', 59) + '\', #$D83D#$DE00 + 'report.txt');
end;

procedure TTestDualPanelJobDialogs.TestOverwritePathFitsAvailableRows;
  procedure CheckPath(const Path, Name: string; Width, Height, Rows: Integer;
    Shortened: Boolean);
  var
    D: TDialogDeclaration;
    C: TDialogControl;
    R, X: Integer;
    Shown, Highlight: string;
  begin
    D := BuildOverwriteAskDialog(Path, 'new', 'existing', Width, Height);
    Assert.AreEqual(14 + Rows, D.Height);
    Shown := '';
    Highlight := '';
    for R := 1 to Rows do
    begin
      X := 1;
      for C in D.Controls do
        if (C.Row = R) and (C.Kind = dckLabel) then
        begin
          Assert.AreEqual(X, C.Col);
          Inc(X, TextDisplayWidth(C.Text));
          Assert.IsTrue((X <= 65) and (X <= Width - 7));
          Shown := Shown + C.Text;
          if C.Marked then
            Highlight := Highlight + C.Text;
        end;
    end;
    Assert.AreEqual(Name, Highlight);
    if Shortened then
    begin
      Assert.IsTrue((Shown = Name) or (Pos(#$2026, Shown) > 0));
      Assert.IsTrue(Shown.EndsWith(Name));
    end
    else
      Assert.AreEqual(Path, Shown);
    for C in D.Controls do
      if C.Id = 'new_line' then
        Assert.AreEqual(Rows + 2, C.Row);
  end;
var
  Dir, Name: string;
begin
  Dir := 'C:\' + StringOfChar('a', 60) + '\';
  Name := 'file name.txt';
  CheckPath(Dir, '', 80, 25, 1, False);
  CheckPath(Dir + Name, Name, 80, 25, 2, False);
  CheckPath(Dir + Name, Name, 80, 17, 1, True);
  CheckPath('sftp://host/' + StringOfChar('b', 200) + '/' + Name, Name, 80, 18, 2, True);
  Name := StringOfChar('x', 84) + '.txt';
  CheckPath(Dir + Name, Name, 80, 18, 2, True);
  Name := StringOfChar('x', 60) + '.txt';
  CheckPath(Dir + Name, Name, 80, 17, 1, True);
  Name := StringOfChar(#$4E2D, 33) + '.txt';
  CheckPath('C:\' + Name, Name, 60, 25, 2, False);
end;

procedure TTestDualPanelJobDialogs.TestOverwriteAskOffersCompare;
begin
  TestDualPanelJobDialogs.TestOverwriteAskOffersCompare;
end;

procedure TTestDualPanelJobDialogs.TestKeepConfirmIfDialogStayed;
begin
  TestDualPanelJobDialogs.TestKeepConfirmIfDialogStayed;
end;

procedure TTestDualPanelJobDialogs.TestPanelFoldersAreSame;
begin
  TestDualPanelJobDialogs.TestPanelFoldersAreSame;
end;

procedure TTestDualPanelJobDialogs.TestPasteIntoSourceFolderWantsAName;
begin
  TestDualPanelJobDialogs.TestPasteIntoSourceFolderWantsAName;
end;

procedure TTestDualPanelJobDialogs.TestTypedNameMakesANewItem;
begin
  TestDualPanelJobDialogs.TestTypedNameMakesANewItem;
end;

procedure TTestDualPanelJobDialogs.TestNewNameRules;
begin
  TestDualPanelJobDialogs.TestNewNameRules;
end;

procedure TTestDualPanelJobDialogs.TestSingleTargetReplacesTheFolder;
begin
  TestDualPanelJobDialogs.TestSingleTargetReplacesTheFolder;
end;

procedure TTestDualPanelJobDialogs.TestConfirmIntoSameFolderStaysOpen;
begin
  TestDualPanelJobDialogs.TestConfirmIntoSameFolderStaysOpen;
end;

procedure TTestDualPanelJobDialogs.TestJobOptionMaps;
begin
  TestDualPanelJobDialogs.TestJobOptionMaps;
end;

procedure TTestDualPanelJobDialogs.TestCopyAndMovePreserveTimestampsByDefault;
begin
  TestDualPanelJobDialogs.TestCopyAndMovePreserveTimestampsByDefault;
end;

procedure TTestDualPanelJobDialogs.TestDestAndPack;
begin
  TestDualPanelJobDialogs.TestDestAndPack;
end;

procedure TTestDualPanelJobDialogs.TestUnpackRegisteredSevenZipArchives;
const
  PluginId = 'test.unpack';
var
  Src, Name, Err, Archive, Zip: string;
begin
  Archive := PathToFileUri(TPath.Combine(TPath.GetTempPath, 'backup.part.RAR'));
  Zip := PathToFileUri(TPath.Combine(TPath.GetTempPath, 'data.zip'));
  GlobalVfsRegistry.RegisterPluginScheme(PluginId, '7z', GlobalVfsRegistry.Resolve(Zip));
  try
    Assert.IsTrue(UnpackSourcesAreValid([Zip, Archive], Err), Err);
    Assert.IsTrue(ResolveUnpackSource(Archive, Src, Name));
    Assert.AreEqual(PathToSevenZipRootUri(FileUriToPath(Archive)), Src);
    Assert.AreEqual('backup.part', Name);
    Assert.IsTrue(ResolveUnpackSource(Zip, Src, Name));
    Assert.AreEqual(EnsureArchiveRootUri(Zip), Src);
    Assert.AreEqual('data', Name);
    Assert.IsTrue(ResolveUnpackSource(Archive + '.unknown', Src, Name));
    Assert.AreEqual('backup.part.RAR', Name);
    Assert.IsFalse(UnpackSourcesAreValid([Archive, 'sftp://host/data.rar'], Err));
  finally
    GlobalVfsRegistry.UnregisterPlugin(PluginId);
  end;
  Assert.IsFalse(UnpackSourcesAreValid([Zip, Archive], Err));
end;

procedure TTestDualPanelJobDialogs.TestPackIntoRenamedSevenZip;
begin
  TestDualPanelJobDialogs.TestPackIntoRenamedSevenZip;
end;

procedure TTestDualPanelJobDialogs.TestCollectSources;
begin
  TestDualPanelJobDialogs.TestCollectSources;
end;

procedure TTestDualPanelJobDialogs.TestSearchRootAndSync;
begin
  TestDualPanelJobDialogs.TestSearchRootAndSync;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDualPanelJobDialogs);

end.

unit TestCopySkipMerge;

{ Regression: recursive copy/move into an already-existing destination folder
  with OverwriteMode=Skip must merge - copy every source file missing at the
  destination and leave existing destination files untouched - instead of
  bailing out at the first "already exists" the way TDualPanelWindow's
  ExecuteTransfer(..., FJob.OverwriteMode <> jomSkip, ...) drives CopyAsync.

  uFileVfs.pas's CopyTree must not treat "destination directory already
  exists" as a hard conflict (like a colliding file): then the very first
  recursive call - the top-level destination folder itself - would abort
  the whole tree copy before touching a single file. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestCopySkipMerge = class
  public
    [SetupFixture] procedure SetupFixture;
    [TearDownFixture] procedure TearDownFixture;
    [Test] procedure TestSkipMergesMissingFiles;
    [Test] procedure TestOverwriteReplacesExisting;
    [Test] procedure TestMoveOntoEmptyFolder;
    [Test] procedure TestMoveMergesIntoExistingFolder;
    [Test] procedure TestCopyPreservesFolderTimes;
    [Test] procedure TestMergeMovePreservesFolderTimes;
    [Test] procedure TestSameVolumeMovePreservesFolderTimes;
    [Test] procedure TestRenameOnlyChangingCase;
    [Test] procedure TestFolderExtractSkipsEntriesLeavingTheDestination;
    [Test] procedure TestFolderExtractCreatesEmptyFolders;
    [Test] procedure TestSkipNestedDirAlreadyExists;
    [Test] procedure TestJobLevelSkipMergesNested;
    [Test] procedure TestAskModeSkipOnFolderMerges;
    [Test] procedure TestAskModeNoFolderPrompt;
    [Test] procedure TestAskModeOverwriteAnswer;
    [Test] procedure TestAskModeRenameAnswer;
    [Test] procedure TestAskModeAppendAnswer;
    [Test] procedure TestAskModeCancelAnswer;
    [Test] procedure TestPresetRuleNewerOverwritesOnlyNewer;
    [Test] procedure TestPresetRuleDifferentSize;
    [Test] procedure TestPresetRuleAutoRenameKeepsBoth;
    [Test] procedure TestPromptRuleAnswerDecidesThatConflict;
    [Test] procedure TestRuleOnFolderFileMismatchAsks;
    [Test] procedure TestFileOntoDirectoryKeepsTheFolder;
    [Test] procedure TestVerifyAcceptsIdenticalCopy;
    [Test] procedure TestVerifyRejectsChangedByte;
    [Test] procedure TestVerifyJobCopiesTree;
    [Test] procedure TestDirectoryOntoFileKeepsTheFile;
    [Test] procedure TestOverwriteOfLockedFileKeepsIt;
    [Test] procedure TestFailedZipReplaceKeepsEntries;
    [Test] procedure TestSkippedFileIsNotOpenedAtTheSource;
    [Test] procedure TestOnlyUncopiedSourcesStaySelected;
    [Test] procedure TestSkipModeCountsSkippedTopLevelFiles;
    [Test] procedure TestAskPromptsBeforeReplacingExistingPluginFile;
    [Test] procedure TestAskCopiesMissingPluginFileWithoutAPrompt;
    [Test] procedure TemporaryPanelRootDoesNotTriggerOverwrite;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.Zip,
  Winapi.Windows,
  uVfsTypes,
  uFileVfs,
  uZipVfs,
  uFindSession,
  uFindVfs,
  uVfsRegistry,
  uVfsRouter,
  uDualPanelUiTypes,
  uDualPanelJobs,
  uDualPanelJobRules,
  uPlatformPaths,
  uTextEncoding;

var
  GRoot: string;

procedure WriteTextFile(const APath, AContent: string);
begin
  TFile.WriteAllText(APath, AContent, TEncoding.ASCII);
end;

function ReadTextFile(const APath: string): string;
begin
  Result := TFile.ReadAllText(APath, TEncoding.ASCII);
end;

{ ---- async plumbing -------------------------------------------------------- }

function WaitEvent(AEv: TEvent; ATimeoutMs: Cardinal = 20000): Boolean;
var
  Tick: Cardinal;
begin
  Tick := GetTickCount;
  while AEv.WaitFor(20) <> wrSignaled do
  begin
    CheckSynchronize;
    if GetTickCount - Tick > ATimeoutMs then
      Exit(False);
  end;
  CheckSynchronize;
  Result := True;
end;

function RunCopy(const ASrc, ADst: string; AOverwrite: Boolean;
  out AError: TVfsError; APreserveTimestamps: Boolean = False): Boolean;
var
  Vfs: IVirtualFileSystem;
  Ev: TEvent;
  Ok: Boolean;
  Err: TVfsError;
begin
  Vfs := CreateDefaultVfs;
  Ev := TEvent.Create(nil, True, False, '');
  try
    Ok := False;
    Err := TVfsError.Ok;
    Vfs.CopyAsync(PathToFileUri(ASrc), PathToFileUri(ADst), nil,
      procedure(const ADone, ATotal: Int64; const AName: string;
        const AItemDone, AItemTotal: Int64; const AItemSrcPath, AItemDstPath: string) begin end,
      procedure(const ASuccess: Boolean; const AErr: TVfsError)
      begin
        Ok := ASuccess;
        Err := AErr;
        Ev.SetEvent;
      end, AOverwrite, APreserveTimestamps);
    if not WaitEvent(Ev) then
    begin
      Assert.Fail('copy timed out');
      Exit(False);
    end;
    AError := Err;
    Result := Ok;
  finally
    Ev.Free;
  end;
end;

function RunMove(const ASrc, ADst: string; AOverwrite: Boolean;
  out AError: TVfsError; APreserveTimestamps: Boolean = False): Boolean;
var
  Vfs: IVirtualFileSystem;
  Ev: TEvent;
  Ok: Boolean;
  Err: TVfsError;
begin
  Vfs := CreateDefaultVfs;
  Ev := TEvent.Create(nil, True, False, '');
  try
    Ok := False;
    Err := TVfsError.Ok;
    Vfs.MoveAsync(PathToFileUri(ASrc), PathToFileUri(ADst), nil,
      procedure(const ADone, ATotal: Int64; const AName: string;
        const AItemDone, AItemTotal: Int64; const AItemSrcPath, AItemDstPath: string) begin end,
      procedure(const ASuccess: Boolean; const AErr: TVfsError)
      begin
        Ok := ASuccess;
        Err := AErr;
        Ev.SetEvent;
      end, AOverwrite, APreserveTimestamps);
    if not WaitEvent(Ev) then
    begin
      Assert.Fail('move timed out');
      Exit(False);
    end;
    AError := Err;
    Result := Ok;
  finally
    Ev.Free;
  end;
end;

{ ---- fixtures --------------------------------------------------------------- }

/// <summary>Source tree with 3 files, destination tree
/// that already exists and already has 1 of the 3 (with different content,
/// so an accidental overwrite would be detectable) plus one extra file the
/// merge must not touch.</summary>
procedure MakeMergeFixture(out ASrc, ADst: string);
begin
  ASrc := TPath.Combine(GRoot, 'src_tree');
  ADst := TPath.Combine(GRoot, 'dst_tree');
  TDirectory.CreateDirectory(ASrc);
  TDirectory.CreateDirectory(TPath.Combine(ASrc, 'sub'));
  WriteTextFile(TPath.Combine(ASrc, 'a.txt'), 'src-a');
  WriteTextFile(TPath.Combine(ASrc, 'b.txt'), 'src-b');
  WriteTextFile(TPath.Combine(ASrc, 'sub', 'c.txt'), 'src-c');

  // Destination already exists (CopyTree must not stop at an existing
  // destination) and already has 'a.txt' with DIFFERENT
  // content than the source - Skip mode must leave it as it is.
  TDirectory.CreateDirectory(ADst);
  WriteTextFile(TPath.Combine(ADst, 'a.txt'), 'dst-a-preexisting');
  WriteTextFile(TPath.Combine(ADst, 'unrelated.txt'), 'dst-only');
end;

{ ---- tests ------------------------------------------------------------------ }

procedure TestSkipMergesMissingFiles;
var
  Src, Dst: string;
  Err: TVfsError;
  Ok: Boolean;
begin
  MakeMergeFixture(Src, Dst);

  Ok := RunCopy(Src, Dst, False, Err);
  Assert.IsTrue(Ok, 'copy reports success (not aborted at "already exists")');
  if not Ok then
    Writeln('    error: ', Err.Message);

  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'b.txt')),
    'b.txt (missing at destination) was copied');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'sub', 'c.txt')),
    'sub\c.txt (missing, nested) was copied');
  Assert.IsTrue(ReadTextFile(TPath.Combine(Dst, 'b.txt')) = 'src-b',
    'b.txt content matches source');
  Assert.IsTrue(ReadTextFile(TPath.Combine(Dst, 'sub', 'c.txt')) = 'src-c',
    'sub\c.txt content matches source');

  Assert.IsTrue(ReadTextFile(TPath.Combine(Dst, 'a.txt')) = 'dst-a-preexisting',
    'a.txt (pre-existing, conflicting) was left untouched by Skip');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'unrelated.txt')),
    'unrelated pre-existing destination file survives the merge');
end;

procedure TestOverwriteReplacesExisting;
var
  Src, Dst: string;
  Err: TVfsError;
  Ok: Boolean;
begin
  MakeMergeFixture(Src, Dst);

  Ok := RunCopy(Src, Dst, True, Err);
  Assert.IsTrue(Ok, 'copy reports success');

  Assert.IsTrue(ReadTextFile(TPath.Combine(Dst, 'a.txt')) = 'src-a',
    'a.txt was overwritten with source content under Overwrite=True');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'b.txt')) and
        (ReadTextFile(TPath.Combine(Dst, 'b.txt')) = 'src-b'),
    'b.txt copied too');
end;

procedure TestMoveOntoEmptyFolder;
var
  Src, Dst: string;
  Err: TVfsError;
begin
  Src := TPath.Combine(GRoot, 'mv_empty_src');
  Dst := TPath.Combine(GRoot, 'mv_empty_dst');
  TDirectory.CreateDirectory(TPath.Combine(Src, 'sub'));
  WriteTextFile(TPath.Combine(Src, 'a.txt'), 'src-a');
  WriteTextFile(TPath.Combine(Src, 'sub', 'c.txt'), 'src-c');
  TDirectory.CreateDirectory(Dst);

  Assert.IsTrue(RunMove(Src, Dst, False, Err), 'move onto an empty folder succeeds');
  Assert.AreEqual('src-a', ReadTextFile(TPath.Combine(Dst, 'a.txt')));
  Assert.AreEqual('src-c', ReadTextFile(TPath.Combine(Dst, 'sub', 'c.txt')));
  Assert.IsFalse(TDirectory.Exists(Src), 'source folder is gone after the move');
end;

procedure TestRenameOnlyChangingCase;
var
  Src, Dst, SrcDir, DstDir: string;
  Err: TVfsError;
  Names: TArray<string>;
begin
  Src := TPath.Combine(GRoot, 'case_file.txt');
  Dst := TPath.Combine(GRoot, 'CASE_FILE.txt');
  WriteTextFile(Src, 'content');
  Assert.IsTrue(RunMove(Src, Dst, False, Err), 'case-only file rename succeeds');
  Names := TDirectory.GetFiles(GRoot, 'case_file.txt');
  Assert.AreEqual(1, Integer(Length(Names)));
  Assert.AreEqual('CASE_FILE.txt', ExtractFileName(Names[0]), 'file shows the new case');
  Assert.AreEqual('content', ReadTextFile(Dst));

  SrcDir := TPath.Combine(GRoot, 'case_folder');
  DstDir := TPath.Combine(GRoot, 'CASE_FOLDER');
  TDirectory.CreateDirectory(SrcDir);
  Assert.IsTrue(RunMove(SrcDir, DstDir, False, Err), 'case-only rename of an empty folder succeeds');
  Names := TDirectory.GetDirectories(GRoot, 'case_folder');
  Assert.AreEqual(1, Integer(Length(Names)), 'the folder is not deleted');
  Assert.AreEqual('CASE_FOLDER', ExtractFileName(Names[0]), 'folder shows the new case');
end;

procedure TestFolderExtractSkipsEntriesLeavingTheDestination;
var
  ZipPath, Dst, Escaped: string;
  Zip: TZipFile;
  Bytes: TBytes;
  Vfs: IVirtualFileSystem;
  Ev: TEvent;
  Ok: Boolean;
begin
  ZipPath := TPath.Combine(GRoot, 'slip.zip');
  Dst := TPath.Combine(GRoot, 'slip_out');
  Escaped := TPath.Combine(GRoot, 'slip_escaped.txt');
  TDirectory.CreateDirectory(Dst);
  Zip := TZipFile.Create;
  try
    Zip.Open(ZipPath, zmWrite);
    Bytes := TEncoding.ASCII.GetBytes('fine');
    Zip.Add(Bytes, 'dir/ok.txt');
    Bytes := TEncoding.ASCII.GetBytes('evil');
    Zip.Add(Bytes, 'dir/../slip_escaped.txt');
  finally
    Zip.Free;
  end;
  Vfs := CreateDefaultVfs;
  Ev := TEvent.Create(nil, True, False, '');
  try
    Ok := False;
    Vfs.CopyAsync(PathToFileUri(ZipPath) + '!/dir', PathToFileUri(Dst), nil, nil,
      procedure(const ASuccess: Boolean; const AErr: TVfsError)
      begin
        Ok := ASuccess;
        Ev.SetEvent;
      end, True, False);
    Assert.IsTrue(WaitEvent(Ev), 'extract timed out');
  finally
    Ev.Free;
  end;
  Assert.IsFalse(Ok, 'the entry left out is reported');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'ok.txt')), 'safe entry extracted');
  Assert.IsFalse(TFile.Exists(Escaped), 'entry with .. segments is not written outside');
end;

procedure TestFolderExtractCreatesEmptyFolders;
var
  ZipPath, Dst: string;
  Zip: TZipFile;
  Bytes: TBytes;
  Vfs: IVirtualFileSystem;
  Ev: TEvent;
  Ok: Boolean;

  procedure Extract(const AInner, ADest: string);
  begin
    Ok := False;
    Ev.ResetEvent;
    Vfs.CopyAsync(PathToFileUri(ZipPath) + '!/' + AInner, PathToFileUri(ADest), nil, nil,
      procedure(const ASuccess: Boolean; const AErr: TVfsError)
      begin
        Ok := ASuccess;
        Ev.SetEvent;
      end, True, False);
    Assert.IsTrue(WaitEvent(Ev), 'extract timed out');
  end;

begin
  ZipPath := TPath.Combine(GRoot, 'emptydirs.zip');
  Zip := TZipFile.Create;
  try
    Zip.Open(ZipPath, zmWrite);
    Bytes := TEncoding.ASCII.GetBytes('data');
    Zip.Add(Bytes, 'top/sub/file.txt');
    SetLength(Bytes, 0);
    Zip.Add(Bytes, 'top/empty/');
    Zip.Add(Bytes, 'top/sub/deeper/');
  finally
    Zip.Free;
  end;
  Vfs := CreateDefaultVfs;
  Ev := TEvent.Create(nil, True, False, '');
  try
    Dst := TPath.Combine(GRoot, 'empty_only');
    Extract('top/empty', Dst);
    Assert.IsTrue(Ok, 'an empty folder extracts without error');
    Assert.IsTrue(TDirectory.Exists(Dst), 'the empty folder is created');

    Dst := TPath.Combine(GRoot, 'empty_tree');
    Extract('top', Dst);
    Assert.IsTrue(Ok, 'a folder with empty subfolders extracts');
    Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'sub', 'file.txt')), 'file extracted');
    Assert.IsTrue(TDirectory.Exists(TPath.Combine(Dst, 'empty')), 'empty subfolder kept');
    Assert.IsTrue(TDirectory.Exists(TPath.Combine(Dst, 'sub', 'deeper')),
      'empty nested subfolder kept');
  finally
    Ev.Free;
  end;
end;

procedure TestMoveMergesIntoExistingFolder;
var
  Src, Dst: string;
  Err: TVfsError;
begin
  MakeMergeFixture(Src, Dst);

  Assert.IsTrue(RunMove(Src, Dst, True, Err), 'move onto a non-empty folder merges');
  Assert.AreEqual('src-a', ReadTextFile(TPath.Combine(Dst, 'a.txt')),
    'conflicting file is replaced when overwrite is on');
  Assert.AreEqual('src-b', ReadTextFile(TPath.Combine(Dst, 'b.txt')));
  Assert.AreEqual('src-c', ReadTextFile(TPath.Combine(Dst, 'sub', 'c.txt')));
  Assert.AreEqual('dst-only', ReadTextFile(TPath.Combine(Dst, 'unrelated.txt')),
    'files that exist only at the destination survive');
  Assert.IsFalse(TDirectory.Exists(Src), 'source folder is gone after the merge');
end;

procedure TestSkipNestedDirAlreadyExists;
var
  Src, Dst: string;
  Err: TVfsError;
  Ok: Boolean;
begin
  Src := TPath.Combine(GRoot, 'src_nested');
  Dst := TPath.Combine(GRoot, 'dst_nested');
  TDirectory.CreateDirectory(TPath.Combine(Src, 'sub'));
  WriteTextFile(TPath.Combine(Src, 'sub', 'new.txt'), 'fresh');
  WriteTextFile(TPath.Combine(Src, 'sub', 'old.txt'), 'src-old');
  // Dst does NOT exist yet, but its 'sub' equivalent will be created fresh by
  // the copy itself down one level - instead pre-seed a second copy run
  // into the same destination to prove re-running Skip against an already-
  // merged tree keeps working (the realistic "re-sync" workflow).
  Ok := RunCopy(Src, Dst, False, Err);
  Assert.IsTrue(Ok, 'first pass copies the whole (new) tree');

  // Simulate the destination's copy of old.txt having been edited locally
  // after the first sync, then re-run the same Skip copy - a second pass
  // must still merge in anything new without touching the edited file.
  WriteTextFile(TPath.Combine(Dst, 'sub', 'old.txt'), 'locally-edited');
  WriteTextFile(TPath.Combine(Src, 'sub', 'second.txt'), 'second-pass-new');

  Ok := RunCopy(Src, Dst, False, Err);
  Assert.IsTrue(Ok, 'second pass (re-sync into an existing, already-merged tree) succeeds');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'sub', 'second.txt')),
    'file added to source between passes gets picked up on re-sync');
  Assert.IsTrue(ReadTextFile(TPath.Combine(Dst, 'sub', 'old.txt')) = 'locally-edited',
    'locally-edited destination file survives the re-sync untouched');
end;

{ ---- job-controller level (what F5 drives) -------------------------- }

/// <summary>Run a real TPanelJobController copy the way the panel does:
/// BeginJob -> ApplyCopyMoveOptions(Skip) -> ConfirmJob, pumping the UI queue
/// until the finish callback fires. The controller is where a folder-level
/// Skip would drop the whole item before CopyAsync ever saw it.</summary>
function RunJobCopy(const ASrcDir, ADestParentDir: string;
  AMode: TJobOverwriteMode; out ASuccess: Boolean; AVerify: Boolean = False): Boolean;
var
  Jobs: TPanelJobController;
  Vfs: IVirtualFileSystem;
  Done: Boolean;
  Ok: Boolean;
  Tick: Cardinal;
begin
  Vfs := CreateDefaultVfs;
  Done := False;
  Ok := False;
  Jobs := TPanelJobController.Create(nil, Vfs,
    procedure begin end,
    procedure(const ATitle, AMessage: string) begin end,
    procedure(const APath, ANewLine, AExistingLine: string) begin end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean) begin end,
    procedure(const AHeadline, APath, AErrorLine: string) begin end,
    procedure(ASucceeded: Boolean)
    begin
      Ok := ASucceeded;
      Done := True;
    end,
    procedure(const AOriginSrc, AOriginDst: string) begin end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>) begin end,
    nil);
  try
    Jobs.BeginJob(TArray<string>.Create(PathToFileUri(ASrcDir)),
      PathToFileUri(ADestParentDir), pjkCopy);
    Jobs.ApplyCopyMoveOptions(PathToFileUri(ADestParentDir), AMode, False);
    Jobs.SetVerifyCopy(AVerify);
    Jobs.ConfirmJob;

    Tick := GetTickCount;
    while not Done do
    begin
      CheckSynchronize(20);
      if GetTickCount - Tick > 30000 then
      begin
        Assert.Fail('job timed out');
        Exit(False);
      end;
    end;
    ASuccess := Ok;
    Result := True;
  finally
    Jobs.Free;
  end;
end;

procedure TestJobLevelSkipMergesNested;
var
  Src, DestParent, Dst: string;
  Ok, Ran: Boolean;
begin

  // Several levels deep, every level already present at the destination,
  // with files missing only in the deepest one.
  Src := TPath.Combine(GRoot, 'job_src');
  DestParent := TPath.Combine(GRoot, 'job_dest');
  Dst := TPath.Combine(DestParent, 'job_src');

  TDirectory.CreateDirectory(TPath.Combine(Src, TPath.Combine('lvl2', 'lvl3')));
  WriteTextFile(TPath.Combine(Src, 'top.txt'), 'src-top');
  WriteTextFile(TPath.Combine(Src, 'lvl2', 'mid.txt'), 'src-mid');
  WriteTextFile(TPath.Combine(Src, 'lvl2', 'lvl3', 'deep-new.txt'), 'src-deep-new');
  WriteTextFile(TPath.Combine(Src, 'lvl2', 'lvl3', 'deep-existing.txt'), 'src-deep');

  // Destination mirrors the folder structure and has ONE of the deep files
  // with different content; everything else is missing and must be copied.
  TDirectory.CreateDirectory(TPath.Combine(Dst, TPath.Combine('lvl2', 'lvl3')));
  WriteTextFile(TPath.Combine(Dst, 'lvl2', 'lvl3', 'deep-existing.txt'), 'dst-deep-preexisting');

  Ran := RunJobCopy(Src, DestParent, jomSkip, Ok);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');

  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'top.txt')),
    'top-level file copied into the existing destination folder');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'lvl2', 'mid.txt')),
    'file in existing nested folder copied');
  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, 'lvl2', 'lvl3', 'deep-new.txt')),
    'file in deepest existing folder copied (the reported symptom)');
  Assert.IsTrue(ReadTextFile(TPath.Combine(Dst, 'lvl2', 'lvl3', 'deep-existing.txt'))
    = 'dst-deep-preexisting',
    'pre-existing deep file left untouched by Skip');
end;

/// <summary>Ask-mode job, auto-answering every overwrite prompt with AAnswer
/// (ARemember=False, like a user clicking a button on each popup rather than
/// checking "remember"). Sources are every direct child of ASrcDir, as when
/// everything inside the source folder is selected and copied onto an
/// existing destination folder, rather than the single top folder as one
/// item. APrompted lists the destination paths that were asked about.</summary>
function RunJobCopyAsk(const ASrcDir, ADestDir: string; AAnswer: TJobConflictAction;
  const ARenameTo: string; out ASuccess: Boolean; out APromptCount: Integer;
  out APrompted: string; ARule: TJobConflictAction = jcaCancel): Boolean;
var
  Jobs: TPanelJobController;
  Vfs: IVirtualFileSystem;
  Done: Boolean;
  Ok: Boolean;
  Tick: Cardinal;
  Sources: TArray<string>;
  SR: TSearchRec;
  Code: Integer;
  N: Integer;
  PromptCount: Integer;
  Prompted: string;
begin
  Prompted := '';
  SetLength(Sources, 0);
  N := 0;
  Code := FindFirst(TPath.Combine(ASrcDir, '*'), faAnyFile, SR);
  try
    while Code = 0 do
    begin
      if (SR.Name <> '.') and (SR.Name <> '..') then
      begin
        SetLength(Sources, N + 1);
        Sources[N] := PathToFileUri(TPath.Combine(ASrcDir, SR.Name));
        Inc(N);
      end;
      Code := FindNext(SR);
    end;
  finally
    System.SysUtils.FindClose(SR);
  end;

  Vfs := CreateDefaultVfs;
  Done := False;
  Ok := False;
  PromptCount := 0;
  Jobs := TPanelJobController.Create(nil, Vfs,
    procedure begin end,
    procedure(const ATitle, AMessage: string) begin end,
    procedure(const APath, ANewLine, AExistingLine: string)
    begin
      // The real popup; simulate the user clicking a button without "remember".
      Inc(PromptCount);
      Prompted := Prompted + APath + '|';
      Jobs.ResolveOverwriteAsk(AAnswer, False, ARenameTo);
    end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean) begin end,
    procedure(const AHeadline, APath, AErrorLine: string) begin end,
    procedure(ASucceeded: Boolean)
    begin
      Ok := ASucceeded;
      Done := True;
    end,
    procedure(const AOriginSrc, AOriginDst: string) begin end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>) begin end,
    nil);
  try
    Jobs.BeginJob(Sources, PathToFileUri(ADestDir), pjkCopy);
    Jobs.ApplyCopyMoveOptions(PathToFileUri(ADestDir), jomAsk, False);
    if ConflictActionIsRule(ARule) then
      Jobs.SetConflictRule(ARule);
    Jobs.ConfirmJob;

    Tick := GetTickCount;
    while not Done do
    begin
      CheckSynchronize(20);
      if GetTickCount - Tick > 30000 then
      begin
        Assert.Fail('job timed out');
        Exit(False);
      end;
    end;
    ASuccess := Ok;
    APromptCount := PromptCount;
    APrompted := Prompted;
    Result := True;
  finally
    Jobs.Free;
  end;
end;

procedure TestAskModeSkipOnFolderMerges;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  // Mirrors "select all files/folders inside P:\_.. and copy to D:\_.." -
  // Src's children become FJob.Sources, not Src itself.
  Src := TPath.Combine(GRoot, 'ask_src');
  Dst := TPath.Combine(GRoot, 'ask_dst');
  TDirectory.CreateDirectory(TPath.Combine(Src, TPath.Combine('__2026', 'ZNRM')));
  WriteTextFile(TPath.Combine(Src, '__2026', 'ZNRM', '2024.txt'), 'src-2024');
  WriteTextFile(TPath.Combine(Src, '__2026', 'ZNRM', '2025.txt'), 'src-2025');
  WriteTextFile(TPath.Combine(Src, '__2026', 'ZNRM', '2026_new.txt'), 'src-2026-new');

  // Destination already has the folder tree (from an earlier sync) with the
  // 2024/2025 files but not the newly added 2026 one.
  TDirectory.CreateDirectory(TPath.Combine(Dst, TPath.Combine('__2026', 'ZNRM')));
  WriteTextFile(TPath.Combine(Dst, '__2026', 'ZNRM', '2024.txt'), 'src-2024');
  WriteTextFile(TPath.Combine(Dst, '__2026', 'ZNRM', '2025.txt'), 'src-2025');

  Ran := RunJobCopyAsk(Src, Dst, jcaSkip, '', Ok, Prompts, Prompted);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual(2, Prompts, 'only the two files that exist at the destination are asked about');
  Assert.IsFalse(Prompted.Contains('2026_new'), 'a file missing at the destination is not asked about');

  Assert.IsTrue(TFile.Exists(TPath.Combine(Dst, '__2026', 'ZNRM', '2026_new.txt')),
    'new nested file copied after clicking Skip on the file prompts');
  Assert.IsTrue(ReadTextFile(TPath.Combine(Dst, '__2026', 'ZNRM', '2024.txt')) = 'src-2024',
    'pre-existing file untouched');
end;

/// <summary>Source folder with one file that also exists at the destination
/// (different content) and one that does not.</summary>
procedure MakeAskFixture(const AName: string; out ASrc, ADst: string);
begin
  ASrc := TPath.Combine(GRoot, AName + '_src');
  ADst := TPath.Combine(GRoot, AName + '_dst');
  TDirectory.CreateDirectory(TPath.Combine(ASrc, 'dir'));
  WriteTextFile(TPath.Combine(ASrc, 'dir', 'same.txt'), 'src-same');
  WriteTextFile(TPath.Combine(ASrc, 'dir', 'fresh.txt'), 'src-fresh');
  TDirectory.CreateDirectory(TPath.Combine(ADst, 'dir'));
  WriteTextFile(TPath.Combine(ADst, 'dir', 'same.txt'), 'dst-same');
end;

procedure TestAskModeNoFolderPrompt;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  Src := TPath.Combine(GRoot, 'nofolder_src');
  Dst := TPath.Combine(GRoot, 'nofolder_dst');
  TDirectory.CreateDirectory(TPath.Combine(Src, 'dir'));
  WriteTextFile(TPath.Combine(Src, 'dir', 'fresh.txt'), 'src-fresh');
  TDirectory.CreateDirectory(TPath.Combine(Dst, 'dir'));

  Ran := RunJobCopyAsk(Src, Dst, jcaCancel, '', Ok, Prompts, Prompted);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual(0, Prompts, 'merging into an existing folder asks nothing when no file collides');
  Assert.AreEqual('src-fresh', ReadTextFile(TPath.Combine(Dst, 'dir', 'fresh.txt')));
end;

procedure TestAskModeOverwriteAnswer;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  MakeAskFixture('ow', Src, Dst);
  Ran := RunJobCopyAsk(Src, Dst, jcaOverwrite, '', Ok, Prompts, Prompted);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual(1, Prompts, 'one prompt for the colliding file');
  Assert.AreEqual('src-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same.txt')));
  Assert.AreEqual('src-fresh', ReadTextFile(TPath.Combine(Dst, 'dir', 'fresh.txt')));
end;

procedure TestAskModeRenameAnswer;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  MakeAskFixture('rn', Src, Dst);
  Ran := RunJobCopyAsk(Src, Dst, jcaRename, 'same_copy.txt', Ok, Prompts, Prompted);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual('dst-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same.txt')),
    'the existing file is kept');
  Assert.AreEqual('src-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same_copy.txt')),
    'the source is copied under the new name');
end;

procedure TestAskModeAppendAnswer;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  MakeAskFixture('ap', Src, Dst);
  Ran := RunJobCopyAsk(Src, Dst, jcaAppend, '', Ok, Prompts, Prompted);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual('dst-samesrc-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same.txt')));
end;

procedure TestAskModeCancelAnswer;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  MakeAskFixture('cn', Src, Dst);
  Ran := RunJobCopyAsk(Src, Dst, jcaCancel, '', Ok, Prompts, Prompted);
  Assert.IsTrue(Ran, 'job ended');
  Assert.IsFalse(Ok, 'cancelling the prompt fails the job');
  Assert.AreEqual('dst-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same.txt')),
    'the existing file is untouched');
end;

/// <summary>Source and destination each hold the nested file same.txt and the
/// top-level file top.txt with different contents; ASrcNewer says which side
/// has the later modification time.</summary>
procedure MakeRuleFixture(const AName: string; ASrcNewer: Boolean; out ASrc, ADst: string);
var
  Old, New: TDateTime;
begin
  MakeAskFixture(AName, ASrc, ADst);
  WriteTextFile(TPath.Combine(ASrc, 'top.txt'), 'src-top');
  WriteTextFile(TPath.Combine(ADst, 'top.txt'), 'dst-top');
  Old := EncodeDate(2020, 1, 1);
  New := EncodeDate(2024, 1, 1);
  if not ASrcNewer then
  begin
    Old := EncodeDate(2024, 1, 1);
    New := EncodeDate(2020, 1, 1);
  end;
  TFile.SetLastWriteTime(TPath.Combine(ASrc, 'dir', 'same.txt'), New);
  TFile.SetLastWriteTime(TPath.Combine(ASrc, 'top.txt'), New);
  TFile.SetLastWriteTime(TPath.Combine(ADst, 'dir', 'same.txt'), Old);
  TFile.SetLastWriteTime(TPath.Combine(ADst, 'top.txt'), Old);
end;

procedure TestPresetRuleNewerOverwritesOnlyNewer;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  MakeRuleFixture('rn1', True, Src, Dst);
  Ran := RunJobCopyAsk(Src, Dst, jcaCancel, '', Ok, Prompts, Prompted, jcaOverwriteNewer);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual(0, Prompts, 'a preset rule asks nothing');
  Assert.AreEqual('src-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same.txt')),
    'a newer nested file is overwritten');
  Assert.AreEqual('src-top', ReadTextFile(TPath.Combine(Dst, 'top.txt')),
    'a newer top-level file is overwritten');

  MakeRuleFixture('rn2', False, Src, Dst);
  Ran := RunJobCopyAsk(Src, Dst, jcaCancel, '', Ok, Prompts, Prompted, jcaOverwriteNewer);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual('dst-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same.txt')),
    'an older nested file is kept out');
  Assert.AreEqual('dst-top', ReadTextFile(TPath.Combine(Dst, 'top.txt')),
    'an older top-level file is kept out');
  Assert.AreEqual('src-fresh', ReadTextFile(TPath.Combine(Dst, 'dir', 'fresh.txt')),
    'a file missing at the destination is still copied');
end;

procedure TestPresetRuleDifferentSize;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  MakeRuleFixture('rd', False, Src, Dst);
  // Same size, different bytes: kept. Different size: overwritten.
  WriteTextFile(TPath.Combine(Src, 'dir', 'same.txt'), 'abcd');
  WriteTextFile(TPath.Combine(Dst, 'dir', 'same.txt'), 'wxyz');
  WriteTextFile(TPath.Combine(Src, 'top.txt'), 'longer-source');
  Ran := RunJobCopyAsk(Src, Dst, jcaCancel, '', Ok, Prompts, Prompted, jcaOverwriteDiffSize);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual(0, Prompts, 'a preset rule asks nothing');
  Assert.AreEqual('wxyz', ReadTextFile(TPath.Combine(Dst, 'dir', 'same.txt')),
    'the same size is kept');
  Assert.AreEqual('longer-source', ReadTextFile(TPath.Combine(Dst, 'top.txt')),
    'another size is overwritten');
end;

procedure TestPresetRuleAutoRenameKeepsBoth;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  MakeRuleFixture('ra', True, Src, Dst);
  WriteTextFile(TPath.Combine(Dst, 'dir', 'same (2).txt'), 'taken');
  Ran := RunJobCopyAsk(Src, Dst, jcaCancel, '', Ok, Prompts, Prompted, jcaAutoRename);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual(0, Prompts, 'a preset rule asks nothing');
  Assert.AreEqual('dst-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same.txt')),
    'the existing nested file is kept');
  Assert.AreEqual('taken', ReadTextFile(TPath.Combine(Dst, 'dir', 'same (2).txt')),
    'a name already taken is not reused');
  Assert.AreEqual('src-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same (3).txt')),
    'the new file gets the next free number');
  Assert.AreEqual('dst-top', ReadTextFile(TPath.Combine(Dst, 'top.txt')),
    'the existing top-level file is kept');
  Assert.AreEqual('src-top', ReadTextFile(TPath.Combine(Dst, 'top (2).txt')),
    'the new top-level file gets a numbered name');
end;

procedure TestPromptRuleAnswerDecidesThatConflict;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  MakeRuleFixture('rp', False, Src, Dst);
  Ran := RunJobCopyAsk(Src, Dst, jcaOverwriteNewer, '', Ok, Prompts, Prompted);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual(2, Prompts, 'without Remember every conflict is asked');
  Assert.AreEqual('dst-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same.txt')),
    'the rule keeps the newer destination');

  MakeRuleFixture('rp2', True, Src, Dst);
  Ran := RunJobCopyAsk(Src, Dst, jcaAutoRename, '', Ok, Prompts, Prompted);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual('src-same', ReadTextFile(TPath.Combine(Dst, 'dir', 'same (2).txt')),
    'the picked auto-rename names the copy');
end;

procedure TestRuleOnFolderFileMismatchAsks;
var
  Src, Dst, Prompted: string;
  Ok, Ran: Boolean;
  Prompts: Integer;
begin
  Src := TPath.Combine(GRoot, 'rm_src');
  Dst := TPath.Combine(GRoot, 'rm_dst');
  TDirectory.CreateDirectory(Src);
  TDirectory.CreateDirectory(TPath.Combine(Dst, 'clash'));
  WriteTextFile(TPath.Combine(Src, 'clash'), 'src-file');
  // A file meeting a folder is not two readable files: the rule cannot decide.
  Ran := RunJobCopyAsk(Src, Dst, jcaSkip, '', Ok, Prompts, Prompted, jcaOverwriteNewer);
  Assert.IsTrue(Ran and Ok, 'job finished successfully');
  Assert.AreEqual(1, Prompts, 'an undecidable pair is asked about');
  Assert.IsTrue(TDirectory.Exists(TPath.Combine(Dst, 'clash')), 'the folder stays');
end;

procedure TestVerifyAcceptsIdenticalCopy;
var
  A, B: string;
  Err: TVfsError;
begin
  A := TPath.Combine(GRoot, 'vf_a.txt');
  B := TPath.Combine(GRoot, 'vf_b.txt');
  WriteTextFile(A, 'same bytes');
  WriteTextFile(B, 'same bytes');
  Err := TVfsError.Ok;
  VerifyCopiedContent(A, B, TFile.GetSize(A), nil, Err);
  Assert.AreEqual(Ord(vecOk), Ord(Err.Code), 'identical files pass');
end;

procedure TestVerifyRejectsChangedByte;
var
  A, B: string;
  Err: TVfsError;
begin
  A := TPath.Combine(GRoot, 'vf_c.txt');
  B := TPath.Combine(GRoot, 'vf_d.txt');
  WriteTextFile(A, 'same bytes');
  WriteTextFile(B, 'same bytez');
  Err := TVfsError.Ok;
  VerifyCopiedContent(A, B, TFile.GetSize(A), nil, Err);
  Assert.AreEqual(Ord(vecIOError), Ord(Err.Code), 'a changed byte fails');

  WriteTextFile(B, 'same');
  Err := TVfsError.Ok;
  VerifyCopiedContent(A, B, TFile.GetSize(A), nil, Err);
  Assert.AreEqual(Ord(vecIOError), Ord(Err.Code), 'a short copy fails');
end;

procedure TestVerifyJobCopiesTree;
var
  Src, Dst: string;
  Ok, Ran: Boolean;
begin
  Src := TPath.Combine(GRoot, 'vj_src');
  Dst := TPath.Combine(GRoot, 'vj_dst');
  TDirectory.CreateDirectory(TPath.Combine(Src, 'sub'));
  TDirectory.CreateDirectory(Dst);
  WriteTextFile(TPath.Combine(Src, 'a.txt'), 'alpha');
  WriteTextFile(TPath.Combine(Src, 'sub', 'b.txt'), 'beta');
  Ran := RunJobCopy(Src, Dst, jomAsk, Ok, True);
  Assert.IsTrue(Ran and Ok, 'a verified copy finishes successfully');
  Assert.AreEqual('alpha', ReadTextFile(TPath.Combine(Dst, 'vj_src', 'a.txt')));
  Assert.AreEqual('beta', ReadTextFile(TPath.Combine(Dst, 'vj_src', 'sub', 'b.txt')));
end;

procedure TestFileOntoDirectoryKeepsTheFolder;
var
  SrcDir, DstDir: string;
  Err: TVfsError;
begin
  SrcDir := TPath.Combine(GRoot, 'type_src');
  DstDir := TPath.Combine(GRoot, 'type_dst');
  TDirectory.CreateDirectory(SrcDir);
  TDirectory.CreateDirectory(TPath.Combine(DstDir, 'readme'));
  WriteTextFile(TPath.Combine(SrcDir, 'readme'), 'src-file');
  WriteTextFile(TPath.Combine(DstDir, 'keep.txt'), 'keep');
  WriteTextFile(TPath.Combine(DstDir, 'readme', 'note.txt'), 'note');
  Assert.IsFalse(RunCopy(SrcDir, DstDir, False, Err),
    'a file cannot take the place of a directory');
  Assert.AreEqual('keep', ReadTextFile(TPath.Combine(DstDir, 'keep.txt')),
    'a file beside the clash is still there');
  Assert.IsTrue(TDirectory.Exists(TPath.Combine(DstDir, 'readme')),
    'the destination directory was not deleted');
  Assert.AreEqual('note', ReadTextFile(TPath.Combine(DstDir, 'readme', 'note.txt')));
end;

procedure TestDirectoryOntoFileKeepsTheFile;
var
  SrcDir, DstDir: string;
  Err: TVfsError;
begin
  SrcDir := TPath.Combine(GRoot, 'dirfile_src');
  DstDir := TPath.Combine(GRoot, 'dirfile_dst');
  TDirectory.CreateDirectory(TPath.Combine(SrcDir, 'docs'));
  WriteTextFile(TPath.Combine(SrcDir, 'docs', 'a.txt'), 'src');
  TDirectory.CreateDirectory(DstDir);
  WriteTextFile(TPath.Combine(DstDir, 'docs'), 'dst-file');
  WriteTextFile(TPath.Combine(DstDir, 'keep.txt'), 'keep');
  Assert.IsFalse(RunCopy(SrcDir, DstDir, False, Err),
    'a directory cannot take the place of a file');
  Assert.AreEqual('dst-file', ReadTextFile(TPath.Combine(DstDir, 'docs')),
    'the destination file is unchanged');
  Assert.AreEqual('keep', ReadTextFile(TPath.Combine(DstDir, 'keep.txt')));
end;

procedure TestOverwriteOfLockedFileKeepsIt;
var
  Src, Dst: string;
  Err: TVfsError;
  Lock: TFileStream;
begin
  if PlatformPosixPaths then
  begin
    Assert.Pass('An open file does not block a rename on this platform');
    Exit;
  end;
  Src := TPath.Combine(GRoot, 'lock_src.txt');
  Dst := TPath.Combine(GRoot, 'lock_dst.txt');
  WriteTextFile(Src, 'new');
  WriteTextFile(Dst, 'old');
  Lock := TFileStream.Create(Dst, fmOpenRead or fmShareDenyWrite);
  try
    Assert.IsFalse(RunCopy(Src, Dst, True, Err), 'a locked destination is not replaced');
  finally
    Lock.Free;
  end;
  Assert.AreEqual('old', ReadTextFile(Dst), 'the previous file is still there');
end;

procedure TestSkippedFileIsNotOpenedAtTheSource;
var
  Src, Dst: string;
  Err: TVfsError;
  Lock: TFileStream;
begin
  if PlatformPosixPaths then
  begin
    Assert.Pass('An open file does not block a read on this platform');
    Exit;
  end;
  Src := TPath.Combine(GRoot, 'skip_locked_src.txt');
  Dst := TPath.Combine(GRoot, 'skip_locked_dst.txt');
  WriteTextFile(Src, 'new');
  WriteTextFile(Dst, 'old');
  Lock := TFileStream.Create(Src, fmOpenRead or fmShareExclusive);
  try
    RunCopy(Src, Dst, False, Err);
  finally
    Lock.Free;
  end;
  Assert.IsTrue(Err.Code = vecAlreadyExists, 'an existing destination is skipped before the source is opened');
  Assert.AreEqual('old', ReadTextFile(Dst), 'the destination is untouched');
end;

procedure TestFailedZipReplaceKeepsEntries;
var
  ZipPath, Src, Uri: string;
  Zip: TZipFile;
  Bytes, Kept: TBytes;
  Vfs: IVirtualFileSystem;
  Ev: TEvent;
  Ok: Boolean;
  Err: TVfsError;
  Lock: TFileStream;
begin
  if PlatformPosixPaths then
  begin
    Assert.Pass('An open file does not block the archive writer on this platform');
    Exit;
  end;
  ZipPath := TPath.Combine(GRoot, 'keep.zip');
  Src := TPath.Combine(GRoot, 'zip-src.txt');
  WriteTextFile(Src, 'new-bytes');
  Zip := TZipFile.Create;
  try
    Zip.Open(ZipPath, zmWrite);
    Bytes := TEncoding.ASCII.GetBytes('keep-me');
    Zip.Add(Bytes, 'keep.txt');
    Bytes := TEncoding.ASCII.GetBytes('old-entry');
    Zip.Add(Bytes, 'old.txt');
  finally
    Zip.Free;
  end;
  Uri := PathToFileUri(ZipPath) + '!/old.txt';
  Lock := TFileStream.Create(Src, fmOpenRead or fmShareExclusive);
  try
    Vfs := CreateDefaultVfs;
    Ev := TEvent.Create(nil, True, False, '');
    try
      Ok := True;
      Vfs.CopyAsync(PathToFileUri(Src), Uri, nil, nil,
        procedure(const ASuccess: Boolean; const AErr: TVfsError)
        begin
          Ok := ASuccess;
          Err := AErr;
          Ev.SetEvent;
        end, True, False);
      Assert.IsTrue(WaitEvent(Ev), 'zip copy timed out');
      Assert.IsFalse(Ok, 'reading a locked source fails the pack');
    finally
      Ev.Free;
    end;
  finally
    Lock.Free;
  end;
  Zip := TZipFile.Create;
  try
    Zip.Open(ZipPath, zmRead);
    Zip.Read('keep.txt', Kept);
    Assert.AreEqual('keep-me', TEncoding.ASCII.GetString(Kept), 'other entry stays');
    Zip.Read('old.txt', Kept);
    Assert.AreEqual('old-entry', TEncoding.ASCII.GetString(Kept),
      'the replaced entry stays when the new bytes cannot be read');
  finally
    Zip.Free;
  end;
end;

type
  // Stands in for a plugin folder. Existence is a name suffix; a copy is only
  // counted, so the test can see whether the job asked before replacing.
  TRemoteDestVfs = class(TInterfacedObject, IVirtualFileSystem)
  public
    ExistingSuffix: string;
    CopyCount: Integer;
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback);
    procedure DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
      ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
      AOnDone: TVfsBoolCallback);
    procedure CreateDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsBoolCallback);
    procedure CopyAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure MoveAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure ReadTextAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
    procedure ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
    procedure WriteTextAsync(const AURI, AText: string; AEncoding: TTextFileEncoding;
      ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
    procedure ExistsAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsExistsCallback);
    procedure GetFreeSpaceAsync(const ARootURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsFreeSpaceCallback);
  end;

procedure TRemoteDestVfs.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
begin
  if Assigned(AOnDone) then
    AOnDone(nil, TVfsError.Ok);
end;

procedure TRemoteDestVfs.DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback);
begin
  if Assigned(AOnDone) then
    AOnDone(False, TVfsError.Make(vecNotSupported, 'not used', AURI));
end;

procedure TRemoteDestVfs.CreateDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
begin
  if Assigned(AOnDone) then
    AOnDone(True, TVfsError.Ok);
end;

procedure TRemoteDestVfs.CopyAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps: Boolean);
begin
  Inc(CopyCount);
  if Assigned(AOnDone) then
    AOnDone(True, TVfsError.Ok);
end;

procedure TRemoteDestVfs.MoveAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps: Boolean);
begin
  Inc(CopyCount);
  if Assigned(AOnDone) then
    AOnDone(True, TVfsError.Ok);
end;

procedure TRemoteDestVfs.ReadTextAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
begin
  if Assigned(AOnDone) then
    AOnDone('', tfeUtf8, TVfsError.Make(vecNotSupported, 'not used', AURI));
end;

procedure TRemoteDestVfs.ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
begin
  if Assigned(AOnDone) then
    AOnDone(nil, TVfsError.Make(vecNotSupported, 'not used', AURI));
end;

procedure TRemoteDestVfs.WriteTextAsync(const AURI, AText: string;
  AEncoding: TTextFileEncoding; ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
begin
  if Assigned(AOnDone) then
    AOnDone(False, TVfsError.Make(vecNotSupported, 'not used', AURI));
end;

procedure TRemoteDestVfs.ExistsAsync(const AURI: string; ACancel: IJobCancelToken;
  AOnDone: TVfsExistsCallback);
begin
  if Assigned(AOnDone) then
    AOnDone((ExistingSuffix <> '') and AURI.EndsWith(ExistingSuffix), False,
      TVfsError.Ok);
end;

procedure TRemoteDestVfs.GetFreeSpaceAsync(const ARootURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsFreeSpaceCallback);
begin
  if Assigned(AOnDone) then
    AOnDone(0, 0, TVfsError.Ok);
end;

// Copies one local file into a plugin panel. AExistingSuffix makes that
// destination name look taken (the job should ask). The answer is applied
// inside the question, the way a click on the dialog is.
procedure RunRemoteDestAsk(const ALeaf, AExistingSuffix: string;
  AAnswer: TJobConflictAction; out ASuccess: Boolean;
  out APromptCount, ACopyCount: Integer; out APrompted: string;
  const ADest: string = 'rclone:///remote');
var
  Jobs: TPanelJobController;
  Vfs: TRemoteDestVfs;
  SrcDir: string;
  Done, Ok: Boolean;
  Tick: Cardinal;
  PromptCount: Integer;
  Prompted: string;
  Sources: TArray<string>;
begin
  SrcDir := TPath.Combine(GRoot, 'remote_' + ALeaf);
  TDirectory.CreateDirectory(SrcDir);
  WriteTextFile(TPath.Combine(SrcDir, ALeaf), 'body');
  Vfs := TRemoteDestVfs.Create;
  Vfs.ExistingSuffix := AExistingSuffix;
  Done := False;
  Ok := False;
  PromptCount := 0;
  Prompted := '';
  SetLength(Sources, 1);
  Sources[0] := PathToFileUri(TPath.Combine(SrcDir, ALeaf));
  Jobs := nil;
  Jobs := TPanelJobController.Create(nil, Vfs,
    procedure begin end,
    procedure(const ATitle, AMessage: string) begin end,
    procedure(const APath, ANewLine, AExistingLine: string)
    begin
      Inc(PromptCount);
      Prompted := Prompted + APath + '|';
      Jobs.ResolveOverwriteAsk(AAnswer, False, '');
    end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean) begin end,
    procedure(const AHeadline, APath, AErrorLine: string)
    begin
      Assert.Fail(AErrorLine);
    end,
    procedure(ASucceeded: Boolean)
    begin
      Ok := ASucceeded;
      Done := True;
    end,
    procedure(const AOriginSrc, AOriginDst: string) begin end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>) begin end,
    nil);
  try
    Jobs.BeginJob(Sources, ADest, pjkCopy);
    Jobs.ApplyCopyMoveOptions(ADest, jomAsk, False);
    Jobs.ConfirmJob;
    Tick := GetTickCount;
    while not Done do
    begin
      CheckSynchronize(20);
      if GetTickCount - Tick > 30000 then
        Assert.Fail('job timed out');
    end;
    ASuccess := Ok;
    APromptCount := PromptCount;
    ACopyCount := Vfs.CopyCount;
    APrompted := Prompted;
  finally
    Jobs.Free;
  end;
end;

{ TTestCopySkipMerge }

procedure TTestCopySkipMerge.SetupFixture;
begin
  GRoot := TPath.Combine(TPath.GetTempPath, 'MTN2_TestCopySkipMerge');
  if TDirectory.Exists(GRoot) then
    TDirectory.Delete(GRoot, True);
  TDirectory.CreateDirectory(GRoot);
end;

procedure TTestCopySkipMerge.TearDownFixture;
begin
  if TDirectory.Exists(GRoot) then
    TDirectory.Delete(GRoot, True);
end;

procedure TTestCopySkipMerge.TestSkipMergesMissingFiles;
begin
  TestCopySkipMerge.TestSkipMergesMissingFiles;
end;

procedure TTestCopySkipMerge.TestOverwriteReplacesExisting;
begin
  TestCopySkipMerge.TestOverwriteReplacesExisting;
end;

type
  TFolderTransfer = (ftCopy, ftMergeMove, ftSameVolumeMove);

procedure CheckFolderTimes(const AName: string; ATransfer: TFolderTransfer);
var
  Src, Dst: string;
  Err: TVfsError;
  Ok: Boolean;

  procedure SetTimes(const APath: string; AYear: Word);
  begin
    TDirectory.SetCreationTimeUtc(APath, EncodeDate(AYear, 2, 3));
    TDirectory.SetLastWriteTimeUtc(APath, EncodeDate(AYear, 4, 5));
  end;

  procedure CheckTimes(const APath: string; AYear: Word);
  begin
    Assert.IsTrue(TDirectory.GetCreationTimeUtc(APath) = EncodeDate(AYear, 2, 3),
      'Creation time: ' + APath);
    Assert.IsTrue(TDirectory.GetLastWriteTimeUtc(APath) = EncodeDate(AYear, 4, 5),
      'Last write time: ' + APath);
  end;

begin
  Src := TPath.Combine(GRoot, AName + '_src');
  Dst := TPath.Combine(GRoot, AName + '_dst', 'tree');
  TDirectory.CreateDirectory(TPath.GetDirectoryName(Dst));
  TDirectory.CreateDirectory(TPath.Combine(Src, 'sub'));
  WriteTextFile(TPath.Combine(Src, 'sub', 'item.txt'), 'data');
  SetTimes(TPath.Combine(Src, 'sub'), 2002);
  SetTimes(Src, 2001);
  if ATransfer = ftMergeMove then
  begin
    // A nonempty target forces copy-and-delete even on one volume.
    TDirectory.CreateDirectory(Dst);
    WriteTextFile(TPath.Combine(Dst, 'keep.txt'), 'keep');
  end;
  if ATransfer = ftCopy then
    Ok := RunCopy(Src, Dst, True, Err, True)
  else
    Ok := RunMove(Src, Dst, True, Err, True);
  Assert.IsTrue(Ok, Err.Message);
  if ATransfer <> ftCopy then
    Assert.IsFalse(TDirectory.Exists(Src), 'Source folder remains after move');
  CheckTimes(Dst, 2001);
  CheckTimes(TPath.Combine(Dst, 'sub'), 2002);
end;

procedure TTestCopySkipMerge.TestCopyPreservesFolderTimes;
begin
  CheckFolderTimes('copy_times', ftCopy);
end;

procedure TTestCopySkipMerge.TestMergeMovePreservesFolderTimes;
begin
  CheckFolderTimes('move_times', ftMergeMove);
end;

procedure TTestCopySkipMerge.TestSameVolumeMovePreservesFolderTimes;
begin
  CheckFolderTimes('same_volume_times', ftSameVolumeMove);
end;

procedure TTestCopySkipMerge.TestMoveOntoEmptyFolder;
begin
  TestCopySkipMerge.TestMoveOntoEmptyFolder;
end;

procedure TTestCopySkipMerge.TestMoveMergesIntoExistingFolder;
begin
  TestCopySkipMerge.TestMoveMergesIntoExistingFolder;
end;

procedure TTestCopySkipMerge.TestRenameOnlyChangingCase;
begin
  TestCopySkipMerge.TestRenameOnlyChangingCase;
end;

procedure TTestCopySkipMerge.TestFolderExtractSkipsEntriesLeavingTheDestination;
begin
  TestCopySkipMerge.TestFolderExtractSkipsEntriesLeavingTheDestination;
end;

procedure TTestCopySkipMerge.TestFolderExtractCreatesEmptyFolders;
begin
  TestCopySkipMerge.TestFolderExtractCreatesEmptyFolders;
end;

procedure TTestCopySkipMerge.TestSkipNestedDirAlreadyExists;
begin
  TestCopySkipMerge.TestSkipNestedDirAlreadyExists;
end;

procedure TTestCopySkipMerge.TestJobLevelSkipMergesNested;
begin
  TestCopySkipMerge.TestJobLevelSkipMergesNested;
end;

procedure TTestCopySkipMerge.TestAskModeSkipOnFolderMerges;
begin
  TestCopySkipMerge.TestAskModeSkipOnFolderMerges;
end;

procedure TTestCopySkipMerge.TestAskModeNoFolderPrompt;
begin
  TestCopySkipMerge.TestAskModeNoFolderPrompt;
end;

procedure TTestCopySkipMerge.TestAskModeOverwriteAnswer;
begin
  TestCopySkipMerge.TestAskModeOverwriteAnswer;
end;

procedure TTestCopySkipMerge.TestAskModeRenameAnswer;
begin
  TestCopySkipMerge.TestAskModeRenameAnswer;
end;

procedure TTestCopySkipMerge.TestAskModeAppendAnswer;
begin
  TestCopySkipMerge.TestAskModeAppendAnswer;
end;

procedure TTestCopySkipMerge.TestPresetRuleNewerOverwritesOnlyNewer;
begin
  TestCopySkipMerge.TestPresetRuleNewerOverwritesOnlyNewer;
end;

procedure TTestCopySkipMerge.TestPresetRuleDifferentSize;
begin
  TestCopySkipMerge.TestPresetRuleDifferentSize;
end;

procedure TTestCopySkipMerge.TestPresetRuleAutoRenameKeepsBoth;
begin
  TestCopySkipMerge.TestPresetRuleAutoRenameKeepsBoth;
end;

procedure TTestCopySkipMerge.TestPromptRuleAnswerDecidesThatConflict;
begin
  TestCopySkipMerge.TestPromptRuleAnswerDecidesThatConflict;
end;

procedure TTestCopySkipMerge.TestRuleOnFolderFileMismatchAsks;
begin
  TestCopySkipMerge.TestRuleOnFolderFileMismatchAsks;
end;

procedure TTestCopySkipMerge.TestVerifyAcceptsIdenticalCopy;
begin
  TestCopySkipMerge.TestVerifyAcceptsIdenticalCopy;
end;

procedure TTestCopySkipMerge.TestVerifyRejectsChangedByte;
begin
  TestCopySkipMerge.TestVerifyRejectsChangedByte;
end;

procedure TTestCopySkipMerge.TestVerifyJobCopiesTree;
begin
  TestCopySkipMerge.TestVerifyJobCopiesTree;
end;

procedure TTestCopySkipMerge.TestAskModeCancelAnswer;
begin
  TestCopySkipMerge.TestAskModeCancelAnswer;
end;

procedure TTestCopySkipMerge.TestFileOntoDirectoryKeepsTheFolder;
begin
  TestCopySkipMerge.TestFileOntoDirectoryKeepsTheFolder;
end;

procedure TTestCopySkipMerge.TestDirectoryOntoFileKeepsTheFile;
begin
  TestCopySkipMerge.TestDirectoryOntoFileKeepsTheFile;
end;

procedure TTestCopySkipMerge.TestOverwriteOfLockedFileKeepsIt;
begin
  TestCopySkipMerge.TestOverwriteOfLockedFileKeepsIt;
end;

procedure TTestCopySkipMerge.TestFailedZipReplaceKeepsEntries;
begin
  TestCopySkipMerge.TestFailedZipReplaceKeepsEntries;
end;

procedure TTestCopySkipMerge.TestSkippedFileIsNotOpenedAtTheSource;
begin
  TestCopySkipMerge.TestSkippedFileIsNotOpenedAtTheSource;
end;

procedure TTestCopySkipMerge.TestOnlyUncopiedSourcesStaySelected;
var
  Jobs: TPanelJobController;
  Done: Boolean;
  Keep: TArray<string>;
  Calls: Integer;
  Src, Dst, Copied, Skipped: string;
  Tick: Cardinal;
begin
  Src := TPath.Combine(GRoot, 'keep_src');
  Dst := TPath.Combine(GRoot, 'keep_dst');
  TDirectory.CreateDirectory(Src);
  TDirectory.CreateDirectory(Dst);
  Copied := TPath.Combine(Src, 'new.txt');
  Skipped := TPath.Combine(Src, 'old.txt');
  WriteTextFile(Copied, 'new');
  WriteTextFile(Skipped, 'src-old');
  WriteTextFile(TPath.Combine(Dst, 'old.txt'), 'dst-old');

  Done := False;
  Calls := 0;
  Jobs := TPanelJobController.Create(nil, CreateDefaultVfs,
    procedure begin end,
    procedure(const ATitle, AMessage: string) begin end,
    procedure(const APath, ANewLine, AExistingLine: string) begin end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean) begin end,
    procedure(const AHeadline, APath, AErrorLine: string) begin end,
    procedure(ASucceeded: Boolean)
    begin
      Done := True;
    end,
    procedure(const AOriginSrc, AOriginDst: string) begin end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>)
    begin
      Inc(Calls);
      Keep := AKeep;
    end,
    nil);
  try
    Jobs.BeginJob(TArray<string>.Create(PathToFileUri(Copied), PathToFileUri(Skipped)),
      PathToFileUri(Dst), pjkCopy);
    Jobs.ApplyCopyMoveOptions(PathToFileUri(Dst), jomSkip, False);
    Jobs.ConfirmJob;
    Tick := GetTickCount;
    while not Done do
    begin
      CheckSynchronize(20);
      if GetTickCount - Tick > 30000 then
        Assert.Fail('job timed out');
    end;
  finally
    Jobs.Free;
  end;
  Assert.AreEqual(1, Calls, 'selection callback runs once');
  Assert.AreEqual(1, Integer(Length(Keep)), 'one source stays selected');
  Assert.AreEqual(PathToFileUri(Skipped), Keep[0], 'the skipped source stays selected');
end;

procedure TTestCopySkipMerge.TestAskPromptsBeforeReplacingExistingPluginFile;
var
  Ok: Boolean;
  Prompts, Copies: Integer;
  Prompted: string;
begin
  RunRemoteDestAsk('kept.txt', '/kept.txt', jcaSkip, Ok, Prompts, Copies, Prompted);
  Assert.IsTrue(Ok, 'skipping an existing remote file finishes the job');
  Assert.AreEqual(1, Prompts, 'ask mode asks before replacing a remote file');
  Assert.IsTrue(Pos('kept.txt', Prompted) > 0, 'the question names the remote file');
  Assert.AreEqual(0, Copies, 'skip does not copy over the existing remote file');
end;

procedure TTestCopySkipMerge.TemporaryPanelRootDoesNotTriggerOverwrite;
var
  Ok: Boolean;
  Prompts, Copies: Integer;
  Prompted: string;
begin
  RunRemoteDestAsk('temp.txt', 'tmp:///', jcaSkip, Ok, Prompts, Copies, Prompted, 'tmp:///');
  Assert.AreEqual(0, Prompts, 'the panel root is not a file conflict');
  Assert.AreEqual(1, Copies, 'the plugin receives the reference');
  Assert.IsTrue(Ok);
end;

procedure TTestCopySkipMerge.TestAskCopiesMissingPluginFileWithoutAPrompt;
var
  Ok: Boolean;
  Prompts, Copies: Integer;
  Prompted: string;
begin
  RunRemoteDestAsk('new.txt', '', jcaOverwrite, Ok, Prompts, Copies, Prompted);
  Assert.IsTrue(Ok, 'a missing remote file is copied');
  Assert.AreEqual(0, Prompts, 'a free remote name is not a conflict');
  Assert.AreEqual(1, Copies, 'the file is handed to the plugin once');
end;

procedure TTestCopySkipMerge.TestSkipModeCountsSkippedTopLevelFiles;
var
  Jobs: TPanelJobController;
  Done: Boolean;
  Skipped: Integer;
  Src, Dst, NewFile, Old1, Old2: string;
  Tick: Cardinal;
begin
  Src := TPath.Combine(GRoot, 'cnt_src');
  Dst := TPath.Combine(GRoot, 'cnt_dst');
  TDirectory.CreateDirectory(Src);
  TDirectory.CreateDirectory(Dst);
  NewFile := TPath.Combine(Src, 'new.txt');
  Old1 := TPath.Combine(Src, 'old1.txt');
  Old2 := TPath.Combine(Src, 'old2.txt');
  WriteTextFile(NewFile, 'new');
  WriteTextFile(Old1, 'src');
  WriteTextFile(Old2, 'src');
  WriteTextFile(TPath.Combine(Dst, 'old1.txt'), 'dst');
  WriteTextFile(TPath.Combine(Dst, 'old2.txt'), 'dst');

  Done := False;
  Skipped := 0;
  Jobs := nil;
  // The job state is cleared before the finished callback runs, so the count
  // is read from the redraw requests made while the job runs.
  Jobs := TPanelJobController.Create(nil, CreateDefaultVfs,
    procedure
    begin
      if Assigned(Jobs) and (Jobs.State.FilesSkipped > Skipped) then
        Skipped := Jobs.State.FilesSkipped;
    end,
    procedure(const ATitle, AMessage: string) begin end,
    procedure(const APath, ANewLine, AExistingLine: string) begin end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean) begin end,
    procedure(const AHeadline, APath, AErrorLine: string) begin end,
    procedure(ASucceeded: Boolean)
    begin
      Done := True;
    end,
    procedure(const AOriginSrc, AOriginDst: string) begin end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>) begin end,
    nil);
  try
    Jobs.BeginJob(TArray<string>.Create(PathToFileUri(NewFile),
      PathToFileUri(Old1), PathToFileUri(Old2)), PathToFileUri(Dst), pjkCopy);
    Jobs.ApplyCopyMoveOptions(PathToFileUri(Dst), jomSkip, False);
    Jobs.ConfirmJob;
    Tick := GetTickCount;
    while not Done do
    begin
      CheckSynchronize(20);
      if GetTickCount - Tick > 30000 then
        Assert.Fail('job timed out');
    end;
  finally
    Jobs.Free;
  end;
  Assert.AreEqual(2, Skipped, 'files left alone because they exist are counted');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestCopySkipMerge);

end.

unit uDualPanelJobDialogs;

{ Job confirm / overwrite / delete-error dialog dispatch. Extracted from
  TDualPanelWindow so ConfirmJob / VFS transfer stay on TPanelJobController. }

interface

uses
  System.SysUtils,
  uDialogHost, uDialogTypes, uDialogBuilders, uDualPanelUiTypes, uDualPanelJobs,
  uDualPanelJobList, uDualPanelJobRules, uDualPanelOperations, uVfsTypes;

const
  /// <summary>Prefix of the plugin secret key that asks for encrypted file names
  /// in a 7z archive about to be created (the rest of the key is its path).</summary>
  cSevenZipHeaderKeyPrefix = 'header-encryption:';
  /// <summary>Prefix of the plugin secret key whose value is the compression
  /// level (0..9) of a 7z archive about to be written (the rest of the key is
  /// its path).</summary>
  cSevenZipLevelKeyPrefix = 'compression-level:';
  cPackTypeZip = 0;
  cPackType7z = 1;

type
  TJobKindSetter = reference to procedure(AKind: THostDialogKind);
  /// <summary>Hands the password, the encrypted-names choice and the compression
  /// level (7-Zip -mx, 0..9) of a 7z archive that a Pack job is about to write
  /// to the plugin that writes it; False when the plugin did not take them, so
  /// the archive must not be written.</summary>
  TPackSecurityEvent = reference to function(const AArchivePath, APassword: string;
    AEncryptNames: Boolean; ALevel: Integer): Boolean;
  TJobRejectEvent = reference to procedure(const ATitle, AMessage: string);
  TJobWarnEvent = reference to procedure(const AMessage: string);

  TJobDialogController = class
  private
    FDialog: TDialogHost;
    FJobs: TPanelJobList;
    FOnCommand: TDialogCommandEvent;
    FOnSetKind: TJobKindSetter;
    FOnPackSecurity: TPackSecurityEvent;
    FOnReject: TJobRejectEvent;
    FOnWarn: TJobWarnEvent;
    FPackInitialType: Integer;
    FLastPackType: Integer;
    function ApplyJobConfirmOptions(const AFields: TDialogCommandFields): Boolean;
    procedure RejectJob(const ATitle, AMessage: string);
    procedure HandleOverwriteRenameCmd(const AControlId: string;
      const AFields: TDialogCommandFields);
    procedure HandleOverwriteAskCmd(const AControlId: string;
      const AFields: TDialogCommandFields);
    procedure HandleDeleteErrorCmd(const AControlId: string);
    procedure HandleIOErrorCmd(const AControlId: string);
    procedure HandleJobConfirmCmd(const AControlId: string;
      const AFields: TDialogCommandFields);
    procedure HandleJobListCmd(const AControlId: string);
    procedure HandleJobProgressCmd(const AControlId: string);
  public
    constructor Create(ADialog: TDialogHost; AJobs: TPanelJobList;
      const AOnCommand: TDialogCommandEvent; const AOnSetKind: TJobKindSetter);
    function TryHandleOverwriteRename(const AControlId: string): Boolean;
    /// <summary>The archive type the Pack dialog was opened with. The dialog
    /// has no change notification, so a differing selection on confirm means
    /// the user picked a type, and it then overrides the extension typed in the
    /// name field.</summary>
    property PackInitialType: Integer read FPackInitialType write FPackInitialType;
    /// <summary>The archive type chosen in the last confirmed Pack dialog; the
    /// next Pack dialog starts with it.</summary>
    property LastPackType: Integer read FLastPackType;
    property OnPackSecurity: TPackSecurityEvent read FOnPackSecurity write FOnPackSecurity;
    property OnReject: TJobRejectEvent read FOnReject write FOnReject;
    /// <summary>Shows a short warning (a toast) while the dialog stays open.</summary>
    property OnWarn: TJobWarnEvent read FOnWarn write FOnWarn;
    function DispatchCommand(AKind: THostDialogKind; const AControlId: string;
      const AFields: TDialogCommandFields): Boolean;
  end;

  TJobUiTryOverwriteRename = reference to function(const AControlId: string): Boolean;
  TJobUiHandleJobListAction = reference to function(const AControlId: string): Boolean;
  TJobUiJobListSelectedIndex = reference to function: Integer;
  TJobUiRequestJobListCancel = reference to procedure(AIndex: Integer; AAll: Boolean);
  TJobUiAnswerStopConfirm = reference to procedure(AAccepted: Boolean);
  TJobUiDialogCmdOps = record
    /// <summary>Overwrite-ask "Rename": opens the name dialog and keeps the
    /// conflict; True when that branch handled the command.</summary>
    TryOverwriteRename: TJobUiTryOverwriteRename;
    RequestStop: TProc;
    HandleJobListAction: TJobUiHandleJobListAction;
    JobListSelectedIndex: TJobUiJobListSelectedIndex;
    RequestJobListCancel: TJobUiRequestJobListCancel;
    AnswerStopConfirm: TJobUiAnswerStopConfirm;
    /// <summary>NotifyChanged after progress-stop and job-list early exits.</summary>
    AfterEarly: TProc;
    /// <summary>NotifyChanged + FlushDirWatchPending + FlushPendingJobAsk after
    /// the stop-confirm answer.</summary>
    AfterStopConfirm: TProc;
  end;

function JobOverwriteModeFromIndex(AIdx: Integer): TJobOverwriteMode;
/// <summary>The rule an item of the "Existing files" list stands for (overwrite
/// if newer, overwrite if the size differs, rename automatically); False for
/// the items that are a plain mode.</summary>
function JobConflictRuleFromIndex(AIdx: Integer; out ARule: TJobConflictAction): Boolean;
function JobRetryLimitFromIndex(AIdx: Integer): Integer;
/// <summary>For Pack, ATypeIdx is the archive type picked in the dialog and
/// AInitialTypeIdx the one it was opened with: a changed pick replaces the
/// extension of the typed name, otherwise a typed .zip or .7z decides and a
/// name without one gets the picked type's extension. A negative ATypeIdx
/// leaves the type to the typed extension (.zip when there is none).</summary>
function JobConfirmDestUri(AKind: TPanelJobKind; const ADestPath,
  AFallbackUri: string; ATypeIdx: Integer = -1;
  AInitialTypeIdx: Integer = -1): string;
/// <summary>The destination typed in the Copy / Move / Pack dialog with a
/// relative local path anchored at the folder the sources come from (ABaseDirUri,
/// a plain local folder); anything else - an absolute path, a URI, a base that
/// is not a local folder - comes back unchanged.</summary>
function JobResolveRelativeDest(const ADestPath, ABaseDirUri: string): string;
/// <summary>The target of a one-item Copy / Move whose destination field holds
/// a bare name (no \ / :): that name in the folder the item is in. Empty when
/// the field is a folder instead (a path, a URI, an existing folder of that
/// name, several items, an item inside an archive); AError is then empty too.
/// An unusable name returns empty with the reason in AError.</summary>
function JobNewNameTarget(const ADestText, ASourceUri: string; ASourceCount: Integer;
  out AError: string): string;
/// <summary>The extension (with the dot) of an archive type of the Pack dialog.</summary>
function JobPackArchiveExt(ATypeIdx: Integer): string;
function JobPackPathForType(const APath: string; ATypeIdx: Integer): string;
/// <summary>The 7-Zip level (-mx) of an item of the Pack dialog's compression
/// list: Store, Fastest, Fast, Normal, Maximum, Ultra.</summary>
function JobPackLevelFromIndex(AIdx: Integer): Integer;
/// <summary>The archive type of a name by its extension, or of an existing
/// local file by its 7z signature; -1 when it is neither.</summary>
function JobPackTypeFromPath(const APath: string): Integer;
/// <summary>The destination as the Copy / Move / Pack dialog shows it: a
/// local path for a folder on disk, the URI itself for anything else (an
/// archive, tmp:///), so that JobConfirmDestUri reads it back unchanged.</summary>
function JobConfirmDestText(AKind: TPanelJobKind; const ADestDirURI: string): string;
function JobConflictActionFromCommand(const AControlId: string): TJobConflictAction;
function JobDeleteFailActionFromCommand(const AControlId: string;
  AToRecycleBin: Boolean): TJobDeleteFailAction;
function JobIOErrorActionFromCommand(const AControlId: string): TJobIOErrorAction;
function JobDestRejectedReason(AKind: TPanelJobKind; const ADestURI: string): string;
function CanSuggestDestination(AKind: TPanelJobKind; const AUri: string): Boolean;
function JobDestFailTitle(AKind: TPanelJobKind): string;
/// <summary>True when both panel folders are the same place: the same local
/// folder (case and a trailing separator aside) or the same location URI.</summary>
function PanelFoldersAreSame(const AFirstURI, ASecondURI: string): Boolean;
/// <summary>True when pasting one disk item into ADestDirUri is a copy into
/// the folder it is already in. That opens the copy-in-place name dialog.
/// Archives, search results and anything without a disk path stay on the
/// Copy dialog.</summary>
function PasteWantsCopyInPlace(const ASourceUri, ADestDirUri: string): Boolean;
/// <summary>The warning shown when the Copy / Move destination is the folder
/// the sources are in.</summary>
function JobSameFolderWarning: string;
/// <summary>Use the file stem or folder name for one item and the parent
/// folder name for a selection of several items.</summary>
function SuggestPackArchiveName(const ASources: TArray<string>;
  ATypeIdx: Integer = cPackTypeZip; ASingleDirectory: Boolean = False): string;
function SourcesContainArchive(const ASources: TArray<string>): Boolean;
function UnpackSourcesAreValid(const ASources: TArray<string>;
  out AError: string): Boolean;
function BuildJobProgressDialog(const AJob: TPanelJobState): TDialogDeclaration;
/// <summary>Stop question for a running operation. "Continue" is the default
/// and the Esc target, so Esc and Enter keep the operation running.</summary>
function BuildStopConfirmDialog(const AQuestion: string): TDialogDeclaration;
procedure ApplyJobProgressToDecl(var ADecl: TDialogDeclaration;
  const AJob: TPanelJobState);
procedure ApplyJobProgressToDialog(ADialog: TDialogHost;
  const AJob: TPanelJobState);
/// <summary>Closes the progress dialog so another job dialog can take its
/// place. True only when the open dialog was progress; otherwise the caller
/// must not replace it (defer the ask instead).</summary>
function JobUiCloseProgressForReplacement(ADialog: TDialogHost;
  var AKind: THostDialogKind; var AProgressRes: string): Boolean;
/// <summary>True when an ask dialog may open now. When another non-progress
/// dialog is visible, sets AAskDeferred and returns False so Flush can replay
/// later.</summary>
function JobUiPrepareAsk(ADialog: TDialogHost; var AKind: THostDialogKind;
  var AProgressRes: string; var AAskDeferred: Boolean): Boolean;
procedure JobUiOpenProgress(ADialog: TDialogHost; const AJob: TPanelJobState;
  var AKind: THostDialogKind; var AProgressRes: string;
  const AOnCommand: TDialogCommandEvent);
/// <summary>Keeps the progress dialog (or the job list) in step with AJobs.
/// ASyncing blocks re-entry from the same tick.</summary>
procedure JobUiSyncProgress(ADialog: TDialogHost; AJobs: TPanelJobList;
  var AKind: THostDialogKind; var AProgressRes: string;
  var ASyncing: Boolean; const AOnCommand: TDialogCommandEvent);
/// <summary>When no dialog is up, replays a deferred ask or opens the next
/// waiting one from AJobs.</summary>
procedure JobUiFlushPendingAsk(ADialog: TDialogHost; AJobs: TPanelJobList;
  var AAskDeferred: Boolean);
/// <summary>True when DialogCommand must return without the generic kind
/// dispatch: overwrite-rename, progress Esc/Cancel while running, job-list
/// actions / cancel, or the stop-confirm answer.</summary>
function JobUiTryConsumeDialogCommand(AKind: THostDialogKind;
  const AControlId: string; AJobsAssigned, AJobsRunning: Boolean;
  const AOps: TJobUiDialogCmdOps): Boolean;
/// <summary>Copy / Move confirm stays open when the destination is refused:
/// restore hdkJobConfirm so the dialog keeps drawing and accepting buttons.</summary>
procedure JobUiKeepConfirmIfDialogStayed(APriorKind: THostDialogKind;
  var AKind: THostDialogKind; ADialog: TDialogHost);

implementation

uses
  System.IOUtils, uDialogResources, uStrings;

const
  cJobProgressInnerW = 72;
  cPackSecurityFailed = 'The 7z plugin did not accept the password';

procedure ApplyJobProgressSnapshotToDecl(var ADecl: TDialogDeclaration;
  const ASnap: TJobProgressSnapshot);
begin
  DialogSetTitle(ADecl, ASnap.Title);
  if ASnap.IsError then
  begin
    DialogSetLabelText(ADecl, 'message', ASnap.Message);
    Exit;
  end;
  DialogSetLabelText(ADecl, 'verb', ASnap.Verb);
  DialogSetLabelText(ADecl, 'src', ASnap.Src);
  DialogSetLabelText(ADecl, 'dst', ASnap.Dst);
  DialogSetLabelText(ADecl, 'file_bar', ASnap.FileBar);
  DialogSetLabelText(ADecl, 'files', ASnap.Files);
  DialogSetLabelText(ADecl, 'skipped', ASnap.Skipped);
  DialogSetLabelText(ADecl, 'bytes', ASnap.Bytes);
  DialogSetLabelText(ADecl, 'total_bar', ASnap.TotalBar);
end;

procedure ApplyJobProgressToDecl(var ADecl: TDialogDeclaration;
  const AJob: TPanelJobState);
begin
  ApplyJobProgressSnapshotToDecl(ADecl, BuildJobProgressSnapshot(AJob, cJobProgressInnerW));
end;

procedure ApplyJobProgressToDialog(ADialog: TDialogHost;
  const AJob: TPanelJobState);
var
  Snap: TJobProgressSnapshot;
begin
  if not Assigned(ADialog) then
    Exit;
  Snap := BuildJobProgressSnapshot(AJob, cJobProgressInnerW);
  ADialog.BeginUpdate;
  try
    if Snap.IsError then
      ADialog.SetLabelText('message', Snap.Message)
    else
    begin
      ADialog.SetLabelText('verb', Snap.Verb);
      ADialog.SetLabelText('src', Snap.Src);
      ADialog.SetLabelText('dst', Snap.Dst);
      ADialog.SetLabelText('file_bar', Snap.FileBar);
      ADialog.SetLabelText('files', Snap.Files);
      ADialog.SetLabelText('skipped', Snap.Skipped);
      ADialog.SetLabelText('bytes', Snap.Bytes);
      ADialog.SetLabelText('total_bar', Snap.TotalBar);
    end;
  finally
    ADialog.EndUpdate;
  end;
end;

function BuildJobProgressDialog(const AJob: TPanelJobState): TDialogDeclaration;
begin
  RequireDialogResource(JobProgressResourceName(AJob), Result);
  ApplyJobProgressToDecl(Result, AJob);
end;

function JobUiCloseProgressForReplacement(ADialog: TDialogHost;
  var AKind: THostDialogKind; var AProgressRes: string): Boolean;
begin
  Result := AKind = hdkJobProgress;
  if not Result then
    Exit;
  if Assigned(ADialog) and ADialog.Visible then
    ADialog.Close;
  AKind := hdkNone;
  AProgressRes := '';
end;

function JobUiPrepareAsk(ADialog: TDialogHost; var AKind: THostDialogKind;
  var AProgressRes: string; var AAskDeferred: Boolean): Boolean;
begin
  if Assigned(ADialog) and ADialog.Visible then
  begin
    if not JobUiCloseProgressForReplacement(ADialog, AKind, AProgressRes) then
    begin
      AAskDeferred := True;
      Exit(False);
    end;
  end;
  AAskDeferred := False;
  Result := True;
end;

procedure JobUiOpenProgress(ADialog: TDialogHost; const AJob: TPanelJobState;
  var AKind: THostDialogKind; var AProgressRes: string;
  const AOnCommand: TDialogCommandEvent);
begin
  if not Assigned(ADialog) then
    Exit;
  AKind := hdkJobProgress;
  AProgressRes := JobProgressResourceName(AJob);
  ADialog.Open(BuildJobProgressDialog(AJob), AOnCommand);
end;

procedure JobUiSyncProgress(ADialog: TDialogHost; AJobs: TPanelJobList;
  var AKind: THostDialogKind; var AProgressRes: string;
  var ASyncing: Boolean; const AOnCommand: TDialogCommandEvent);
var
  Lines: TArray<string>;
  Job: TPanelJobState;
  ResName: string;
  DialogOpen: Boolean;
begin
  if ASyncing then
    Exit;
  ASyncing := True;
  try
    // The job list is a snapshot taken when it opened; keep its lines (and the
    // percent in them) current while it stays on screen.
    if (AKind = hdkJobList) and Assigned(AJobs) and Assigned(ADialog) and
       ADialog.Visible then
    begin
      Lines := AJobs.ListLines;
      if Length(Lines) = 0 then
        Lines := TArray<string>.Create('(no jobs)');
      ADialog.SetListItems('jobs', Lines, ADialog.GetListSelectedIndex('jobs'));
      Exit;
    end;
    if not Assigned(AJobs) or not AJobs.TryProgressDialogState(Job) then
    begin
      if AKind = hdkJobProgress then
        JobUiCloseProgressForReplacement(ADialog, AKind, AProgressRes);
      Exit;
    end;
    DialogOpen := Assigned(ADialog) and ADialog.Visible;
    if DialogOpen and (AKind <> hdkJobProgress) then
      Exit;
    ResName := JobProgressResourceName(Job);
    if DialogOpen and (AProgressRes = ResName) then
      ApplyJobProgressToDialog(ADialog, Job)
    else
      JobUiOpenProgress(ADialog, Job, AKind, AProgressRes, AOnCommand);
  finally
    ASyncing := False;
  end;
end;

procedure JobUiFlushPendingAsk(ADialog: TDialogHost; AJobs: TPanelJobList;
  var AAskDeferred: Boolean);
begin
  if Assigned(ADialog) and ADialog.Visible then
    Exit;
  if not Assigned(AJobs) then
    Exit;
  if AAskDeferred then
  begin
    AAskDeferred := False;
    AJobs.ReplayCurrentAsk;
    Exit;
  end;
  AJobs.TryOpenNextAsk;
end;

function JobUiTryConsumeDialogCommand(AKind: THostDialogKind;
  const AControlId: string; AJobsAssigned, AJobsRunning: Boolean;
  const AOps: TJobUiDialogCmdOps): Boolean;
var
  ListIdx: Integer;
begin
  Result := True;
  // Rename from overwrite-ask: keep pending conflict; open name dialog.
  if (AKind = hdkOverwriteAsk) and Assigned(AOps.TryOverwriteRename) and
     AOps.TryOverwriteRename(AControlId) then
    Exit;
  // Every user-initiated stop asks first; the operation is interrupted only
  // from the question's Stop button.
  if (AKind = hdkJobProgress) and DialogCmdIsReject(AControlId) and
     AJobsAssigned and AJobsRunning then
  begin
    if Assigned(AOps.RequestStop) then
      AOps.RequestStop();
    if Assigned(AOps.AfterEarly) then
      AOps.AfterEarly();
    Exit;
  end;
  if (AKind = hdkJobList) and AJobsAssigned and Assigned(AOps.HandleJobListAction) and
     AOps.HandleJobListAction(AControlId) then
  begin
    if Assigned(AOps.AfterEarly) then
      AOps.AfterEarly();
    Exit;
  end;
  if (AKind = hdkJobList) and AJobsAssigned and
     (DialogCmdIs(AControlId, cDlgCmdCancelJob) or
      DialogCmdIs(AControlId, cDlgCmdCancelAll)) then
  begin
    ListIdx := -1;
    if Assigned(AOps.JobListSelectedIndex) then
      ListIdx := AOps.JobListSelectedIndex();
    if Assigned(AOps.RequestJobListCancel) then
      AOps.RequestJobListCancel(ListIdx,
        DialogCmdIs(AControlId, cDlgCmdCancelAll));
    if Assigned(AOps.AfterEarly) then
      AOps.AfterEarly();
    Exit;
  end;
  if AKind = hdkStopConfirm then
  begin
    if Assigned(AOps.AnswerStopConfirm) then
      AOps.AnswerStopConfirm(DialogCmdIsAccept(AControlId));
    if Assigned(AOps.AfterStopConfirm) then
      AOps.AfterStopConfirm();
    Exit;
  end;
  Result := False;
end;

procedure JobUiKeepConfirmIfDialogStayed(APriorKind: THostDialogKind;
  var AKind: THostDialogKind; ADialog: TDialogHost);
begin
  if (APriorKind = hdkJobConfirm) and (AKind = hdkNone) and
     Assigned(ADialog) and ADialog.Visible then
    AKind := hdkJobConfirm;
end;

function BuildStopConfirmDialog(const AQuestion: string): TDialogDeclaration;
begin
  RequireDialogResource(cResDialogStopConfirm, Result);
  Result.IsWarning := True;
  DialogSetLabelText(Result, 'question', AQuestion);
end;

function JobOverwriteModeFromIndex(AIdx: Integer): TJobOverwriteMode;
begin
  case AIdx of
    1: Result := jomOverwrite;
    2: Result := jomSkip;
  else
    Result := jomAsk;
  end;
end;

function JobConflictRuleFromIndex(AIdx: Integer; out ARule: TJobConflictAction): Boolean;
begin
  Result := True;
  case AIdx of
    3: ARule := jcaOverwriteNewer;
    4: ARule := jcaOverwriteDiffSize;
    5: ARule := jcaAutoRename;
  else
    ARule := jcaCancel;
    Result := False;
  end;
end;

function JobRetryLimitFromIndex(AIdx: Integer): Integer;
begin
  case AIdx of
    0: Result := 0;
    2: Result := 3;
  else
    Result := 1;
  end;
end;

function JobPackArchiveExt(ATypeIdx: Integer): string;
begin
  if ATypeIdx = cPackType7z then
    Result := '.7z'
  else
    Result := '.zip';
end;

function JobPackPathForType(const APath: string; ATypeIdx: Integer): string;
var
  Ext: string;
begin
  Result := Trim(APath);
  if Result = '' then
    Exit;
  Ext := ExtractFileExt(Result);
  if SameText(Ext, '.zip') or SameText(Ext, '.7z') then
    Result := ChangeFileExt(Result, '');
  Result := Result + JobPackArchiveExt(ATypeIdx);
end;

function JobPackLevelFromIndex(AIdx: Integer): Integer;
const
  Levels: array[0..5] of Integer = (0, 1, 3, 5, 7, 9);
begin
  if (AIdx < 0) or (AIdx > High(Levels)) then
    Result := 5
  else
    Result := Levels[AIdx];
end;

function JobPackTypeFromPath(const APath: string): Integer;
var
  Ext: string;
begin
  Ext := ExtractFileExt(APath);
  if SameText(Ext, '.zip') then
    Result := cPackTypeZip
  else if IsSevenZipArchivePath(APath) then
    Result := cPackType7z
  else
    Result := -1;
end;

function JobConfirmDestUri(AKind: TPanelJobKind; const ADestPath,
  AFallbackUri: string; ATypeIdx: Integer; AInitialTypeIdx: Integer): string;
var
  DestPath: string;
  NameType: Integer;
begin
  DestPath := Trim(ADestPath);
  if DestPath = '' then
    Exit(AFallbackUri);
  // Copy onto tmp:/// (and other VFS dests) shows the URI in the dest field.
  // PathToFileUri would turn that into a bogus file:// path on disk.
  if Pos('://', DestPath) > 1 then
    Exit(DestPath);
  if (AKind = pjkPack) then
  begin
    NameType := JobPackTypeFromPath(DestPath);
    if ATypeIdx < 0 then
    begin
      if NameType < 0 then
        DestPath := DestPath + JobPackArchiveExt(cPackTypeZip);
    end
    else if (NameType < 0) or (ATypeIdx <> AInitialTypeIdx) then
    begin
      if NameType >= 0 then
        DestPath := ChangeFileExt(DestPath, '');
      DestPath := DestPath + JobPackArchiveExt(ATypeIdx);
    end;
  end;
  Result := PathToFileUri(ExcludeTrailingPathDelimiter(DestPath));
end;

function JobResolveRelativeDest(const ADestPath, ABaseDirUri: string): string;
var
  Dest, Base: string;
begin
  Result := ADestPath;
  Dest := Trim(ADestPath);
  if (Dest = '') or (Pos('://', Dest) > 0) or not TPath.IsRelativePath(Dest) then
    Exit;
  if (ABaseDirUri = '') or HasArchiveChain(ABaseDirUri) or
     (Pos('file://', ABaseDirUri) <> 1) then
    Exit;
  Base := FileUriToPath(ABaseDirUri);
  if Base = '' then
    Exit;
  Result := TPath.Combine(Base, Dest);
end;

function JobNewNameTarget(const ADestText, ASourceUri: string; ASourceCount: Integer;
  out AError: string): string;
var
  Name, SourcePath, Dir: string;
begin
  Result := '';
  AError := '';
  Name := Trim(ADestText);
  if (ASourceCount <> 1) or (Name = '') or (Pos('\', Name) > 0) or
     (Pos('/', Name) > 0) or (Pos(':', Name) > 0) then
    Exit;
  SourcePath := FileUriToPath(ASourceUri);
  if (SourcePath = '') or HasArchiveChain(ASourceUri) then
    Exit;
  Dir := ExtractFileDir(ExcludeTrailingPathDelimiter(SourcePath));
  if Dir = '' then
    Exit;
  // A folder of that name is a place to copy into, as before.
  if TDirectory.Exists(TPath.Combine(Dir, Name)) then
    Exit;
  AError := FileNameProblem(Name);
  if AError <> '' then
    Exit;
  Result := PathToFileUri(TPath.Combine(Dir, Name));
  if SameText(Result, ASourceUri) then
  begin
    AError := 'the name is the same as the item''s';
    Result := '';
  end;
end;

function JobConfirmDestText(AKind: TPanelJobKind; const ADestDirURI: string): string;
begin
  // file:///C:/a.zip!/ maps to a path on disk only by dropping the archive
  // marker, which would turn the archive into a folder.
  if HasArchiveChain(ADestDirURI) then
    Exit(ADestDirURI);
  Result := FileUriToPath(ADestDirURI);
  if Result = '' then
    Exit(ADestDirURI);
  if AKind <> pjkPack then
    Result := IncludeTrailingPathDelimiter(Result);
end;

function JobConflictActionFromCommand(const AControlId: string): TJobConflictAction;
begin
  if DialogCmdIs(AControlId, cDlgCmdOverwrite) then
    Result := jcaOverwrite
  else if DialogCmdIs(AControlId, cDlgCmdSkip) then
    Result := jcaSkip
  else if DialogCmdIs(AControlId, cDlgCmdAppend) then
    Result := jcaAppend
  else if DialogCmdIs(AControlId, cDlgCmdOverwriteNewer) then
    Result := jcaOverwriteNewer
  else if DialogCmdIs(AControlId, cDlgCmdOverwriteDiffSize) then
    Result := jcaOverwriteDiffSize
  else if DialogCmdIs(AControlId, cDlgCmdAutoRename) then
    Result := jcaAutoRename
  else
    Result := jcaCancel;
end;

function JobDeleteFailActionFromCommand(const AControlId: string;
  AToRecycleBin: Boolean): TJobDeleteFailAction;
begin
  if DialogCmdIs(AControlId, cDlgCmdDelete) or
     DialogCmdIs(AControlId, cDlgCmdRetry) or
     DialogCmdIsOk(AControlId) then
  begin
    if AToRecycleBin then
      Result := jdaPermanent
    else
      Result := jdaRetry;
  end
  else if DialogCmdIs(AControlId, cDlgCmdElevate) then
    Result := jdaElevate
  else if DialogCmdIs(AControlId, cDlgCmdSkip) then
    Result := jdaSkip
  else if DialogCmdIs(AControlId, cDlgCmdSkipAll) then
    Result := jdaSkipAll
  else
    Result := jdaCancel;
end;

function JobIOErrorActionFromCommand(const AControlId: string): TJobIOErrorAction;
begin
  if DialogCmdIs(AControlId, 'proceed') then
    Result := jioProceed
  else if DialogCmdIs(AControlId, cDlgCmdRetry) or DialogCmdIsOk(AControlId) then
    Result := jioRetry
  else if DialogCmdIs(AControlId, cDlgCmdElevate) then
    Result := jioElevate
  else if DialogCmdIs(AControlId, cDlgCmdSkip) then
    Result := jioSkip
  else if DialogCmdIs(AControlId, cDlgCmdSkipAll) then
    Result := jioSkipAll
  else
    Result := jioCancel;
end;

function DestIsArchiveOrVirtual(const ADestURI: string): Boolean;
begin
  Result := HasArchiveChain(ADestURI) or IsFindUri(ADestURI) or
    IsSystemFoldersUri(ADestURI);
end;

// A .zip file on disk opened one level deep: the built-in ZIP layer adds and
// removes entries there (not inside a nested archive).
function DestIsOuterZip(const ADestURI: string): Boolean;
var
  Base: string;
  Segs: TArray<string>;
begin
  Result := False;
  if not HasArchiveChain(ADestURI) then
    Exit;
  if Length(ADestURI.Split(['!/'])) <> 2 then
    Exit;
  if not SplitArchiveUri(ADestURI, Base, Segs) then
    Exit;
  Result := Base.StartsWith('file:', True) and
    IsZipFileName(SafeFileName(FileUriToPath(Base)));
end;

function JobSameFolderWarning: string;
begin
  Result := T('ui.job.sameFolder',
    'The destination is the folder the items are in: choose another one');
end;

function PanelFoldersAreSame(const AFirstURI, ASecondURI: string): Boolean;
var
  PathA, PathB: string;
begin
  PathA := FileUriToPath(AFirstURI);
  PathB := FileUriToPath(ASecondURI);
  if (PathA <> '') and (PathB <> '') then
    Exit(SameLocalPath(ExcludeTrailingPathDelimiter(PathA),
      ExcludeTrailingPathDelimiter(PathB)));
  Result := SameText(AFirstURI.TrimRight(['/']), ASecondURI.TrimRight(['/']));
end;

function PasteWantsCopyInPlace(const ASourceUri, ADestDirUri: string): Boolean;
var
  Parent: string;
begin
  Result := False;
  if (ASourceUri = '') or (ADestDirUri = '') then
    Exit;
  if HasArchiveChain(ASourceUri) or HasArchiveChain(ADestDirUri) or
     IsFindUri(ASourceUri) or IsFindUri(ADestDirUri) then
    Exit;
  if FileUriToPath(ASourceUri) = '' then
    Exit;
  Parent := ParentFileUri(ASourceUri);
  // A disk root reports itself as its parent: there is no folder to copy it into.
  if (Parent = '') or PanelFoldersAreSame(Parent, ASourceUri) then
    Exit;
  Result := PanelFoldersAreSame(Parent, ADestDirUri);
end;

function JobDestRejectedReason(AKind: TPanelJobKind; const ADestURI: string): string;
begin
  Result := '';
  case AKind of
    pjkDelete: ;
    pjkCopy:
      if (not IsSevenZipUri(ADestURI)) and (not DestIsOuterZip(ADestURI)) and
         DestIsArchiveOrVirtual(ADestURI) then
        Result := 'Opposite panel must be a local folder';
    pjkMove:
      if (not DestIsOuterZip(ADestURI)) and DestIsArchiveOrVirtual(ADestURI) then
        Result := 'Opposite panel must be a local folder';
    pjkPack:
      if (not IsSevenZipUri(ADestURI)) and
         (HasArchiveChain(ADestURI) or IsFindUri(ADestURI) or
          (FileUriToPath(ADestURI) = '')) then
        Result := 'Opposite panel must be a local folder';
    pjkUnpack:
      if HasArchiveChain(ADestURI) or IsFindUri(ADestURI) or
         (FileUriToPath(ADestURI) = '') then
        Result := 'Opposite panel must be a local folder';
  end;
end;

function CanSuggestDestination(AKind: TPanelJobKind; const AUri: string): Boolean;
var
  Scheme, Archive: string;
  Mark: Integer;
begin
  Result := False;
  if (AUri = '') or IsRecycleBinUri(AUri) or
     (JobDestRejectedReason(AKind, AUri) <> '') then
    Exit;
  if IsSevenZipUri(AUri) then
  begin
    Mark := Pos('!/', AUri);
    Archive := Copy(AUri, 1, Mark - 1);
    Exit((AKind = pjkCopy) and (Mark > 0) and
      SameText(ExtractFileExt(Archive), '.7z') and (Pos('!/', AUri, Mark + 2) = 0));
  end;
  Scheme := GenericVfsSchemeOf(AUri);
  Result := (Scheme <> 'jtree') and (Scheme <> 'reg') and (Scheme <> 'proc') and
    (Scheme <> 'svc') and (Scheme <> 'net');
end;

function JobDestFailTitle(AKind: TPanelJobKind): string;
begin
  case AKind of
    pjkMove: Result := 'Move failed';
    pjkPack: Result := 'Pack failed';
    pjkUnpack: Result := 'Unpack failed';
  else
    Result := 'Copy failed';
  end;
end;

function SuggestPackArchiveName(const ASources: TArray<string>;
  ATypeIdx: Integer; ASingleDirectory: Boolean): string;
var
  Path, Dir, Name: string;
begin
  Name := '';
  if Length(ASources) > 0 then
  begin
    Path := FileUriToPath(ASources[0]);
    if Path <> '' then
    begin
      Path := ExcludeTrailingPathDelimiter(Path);
      if Length(ASources) = 1 then
      begin
        Name := ExtractFileName(Path);
        if not ASingleDirectory and (Length(ExtractFileExt(Name)) < Length(Name)) then
          Name := ChangeFileExt(Name, '');
      end
      else
      begin
        Dir := ExtractFileDir(Path);
        Name := ExtractFileName(Dir);
        if Name = '' then
          // A drive root has no folder name: use the drive letter.
          Name := StringReplace(StringReplace(Dir, ':', '', [rfReplaceAll]),
            PathDelim, '', [rfReplaceAll]);
      end;
    end;
  end;
  if Name = '' then
    Name := 'archive';
  Result := Name + JobPackArchiveExt(ATypeIdx);
end;

function SourcesContainArchive(const ASources: TArray<string>): Boolean;
var
  S: string;
begin
  for S in ASources do
    if HasArchiveChain(S) then
      Exit(True);
  Result := False;
end;

function UnpackSourcesAreValid(const ASources: TArray<string>;
  out AError: string): Boolean;
var
  URI, SourceURI, Name: string;
begin
  AError := '';
  for URI in ASources do
    if not ResolveUnpackSource(URI, SourceURI, Name) then
    begin
      AError := cUnpackSourceError;
      Exit(False);
    end;
  Result := Length(ASources) > 0;
end;

constructor TJobDialogController.Create(ADialog: TDialogHost;
  AJobs: TPanelJobList; const AOnCommand: TDialogCommandEvent;
  const AOnSetKind: TJobKindSetter);
begin
  inherited Create;
  FDialog := ADialog;
  FJobs := AJobs;
  FOnCommand := AOnCommand;
  FOnSetKind := AOnSetKind;
end;

function TJobDialogController.ApplyJobConfirmOptions(
  const AFields: TDialogCommandFields): Boolean;
var
  DestURI, DestPath, ExcludeMask, ArchivePath, NewNameUri, NameError: string;
  ExistingIdx: Integer;
  Rule: TJobConflictAction;
begin
  Result := True;
  if not Assigned(FJobs) then
    Exit;
  if not (FJobs.Kind in [pjkCopy, pjkMove, pjkPack, pjkUnpack]) then
    Exit;
  DestPath := JobResolveRelativeDest(AFields.DestPath, FJobs.State.OriginSrcDirURI);
  if FJobs.Kind = pjkPack then
    DestURI := JobConfirmDestUri(FJobs.Kind, DestPath, FJobs.State.DestDirURI,
      AFields.PackTypeIdx, FPackInitialType)
  else
    DestURI := JobConfirmDestUri(FJobs.Kind, DestPath, FJobs.State.DestDirURI);
  ExistingIdx := AFields.ExistingIdx;
  if ExistingIdx < 0 then
    ExistingIdx := 0;
  ExcludeMask := AFields.ExcludeMask;
  if not AFields.UseExclude then
    ExcludeMask := '';
  FJobs.ApplyCopyMoveOptions(DestURI, JobOverwriteModeFromIndex(ExistingIdx),
    AFields.PreserveTs, AFields.OnlyNewer, AFields.FollowSymlinks,
    JobRetryLimitFromIndex(AFields.RetryIdx), ExcludeMask);
  if JobConflictRuleFromIndex(ExistingIdx, Rule) then
    FJobs.SetConflictRule(Rule);
  FJobs.SetVerifyCopy(AFields.VerifyCopy);
  // One item and a bare name in the field: the copy or move is made in the
  // item's folder under that name.
  NewNameUri := '';
  if (FJobs.Kind in [pjkCopy, pjkMove]) and (Length(FJobs.State.Sources) > 0) then
    NewNameUri := JobNewNameTarget(AFields.DestPath, FJobs.State.Sources[0],
      Length(FJobs.State.Sources), NameError);
  FJobs.SetSingleTarget(NewNameUri);
  if FJobs.Kind <> pjkPack then
    Exit;
  ArchivePath := FileUriToPath(DestURI);
  if ArchivePath = '' then
    Exit;
  FLastPackType := JobPackTypeFromPath(ArchivePath);
  if (FLastPackType = cPackType7z) and Assigned(FOnPackSecurity) then
    Result := FOnPackSecurity(ArchivePath, AFields.Password, AFields.EncryptNames,
      JobPackLevelFromIndex(AFields.PackLevelIdx));
end;

// The confirm dialog is closed and the job dropped before the message opens, so
// the message does not land on a dialog that is about to close.
procedure TJobDialogController.RejectJob(const ATitle, AMessage: string);
begin
  FDialog.Close;
  if Assigned(FJobs) then
    FJobs.CloseJobUi;
  if Assigned(FOnReject) then
    FOnReject(ATitle, AMessage);
end;

function TJobDialogController.TryHandleOverwriteRename(
  const AControlId: string): Boolean;
begin
  Result := False;
  if not DialogCmdIs(AControlId, cDlgCmdRename) then
    Exit;
  if not Assigned(FDialog) or not Assigned(FJobs) then
    Exit;
  Result := True;
  FDialog.Close;
  if Assigned(FOnSetKind) then
    FOnSetKind(hdkOverwriteRename);
  FDialog.Open(BuildInputDialog(T('ui.job.renameTitle', 'Rename'),
    T('ui.job.renameNewName', 'New name:'),
    ExtractFileName(FileUriToPath(FJobs.State.PendingDstURI))), FOnCommand);
end;

procedure TJobDialogController.HandleOverwriteRenameCmd(const AControlId: string;
  const AFields: TDialogCommandFields);
var
  Accepted: Boolean;
begin
  Accepted := not DialogCmdIsReject(AControlId);
  FDialog.Close;
  if not Assigned(FJobs) then
    Exit;
  if Accepted then
    FJobs.ResolveOverwriteAsk(jcaRename, False, AFields.Name)
  else
    FJobs.ResolveOverwriteAsk(jcaCancel, False);
end;

procedure TJobDialogController.HandleOverwriteAskCmd(const AControlId: string;
  const AFields: TDialogCommandFields);
begin
  FDialog.Close;
  if Assigned(FJobs) then
    FJobs.ResolveOverwriteAsk(JobConflictActionFromCommand(AControlId),
      AFields.Remember);
end;

procedure TJobDialogController.HandleDeleteErrorCmd(const AControlId: string);
begin
  // Resolve before Close so Close>Notify never sees orphaned pjpDeleteAsk
  // (outside-click path would Cancel the whole multi-file job).
  if Assigned(FJobs) then
    FJobs.ResolveDeleteAsk(JobDeleteFailActionFromCommand(AControlId,
      FJobs.State.DeleteToRecycleBin));
  FDialog.Close;
end;

procedure TJobDialogController.HandleIOErrorCmd(const AControlId: string);
begin
  // Same ordering reason as hdkDeleteError above.
  if Assigned(FJobs) then
    FJobs.ResolveIOErrorAsk(JobIOErrorActionFromCommand(AControlId));
  FDialog.Close;
end;

procedure TJobDialogController.HandleJobConfirmCmd(const AControlId: string;
  const AFields: TDialogCommandFields);
var
  BadName: string;
begin
  // Copy or Move onto the folder the items are in does nothing: the dialog
  // stays open and a toast gives the reason.
  if (DialogCmdIsAccept(AControlId) or JobConfirmWantsBackground(AControlId)) and
     Assigned(FJobs) and (FJobs.Kind in [pjkCopy, pjkMove]) and
     PanelFoldersAreSame(JobConfirmDestUri(FJobs.Kind,
       JobResolveRelativeDest(AFields.DestPath, FJobs.State.OriginSrcDirURI),
       FJobs.State.DestDirURI), FJobs.State.OriginSrcDirURI) then
  begin
    if Assigned(FOnWarn) then
      FOnWarn(JobSameFolderWarning);
    Exit;
  end;
  // A bare name that cannot name a file here: the dialog stays open with the
  // reason.
  if (DialogCmdIsAccept(AControlId) or JobConfirmWantsBackground(AControlId)) and
     Assigned(FJobs) and (FJobs.Kind in [pjkCopy, pjkMove]) and
     (Length(FJobs.State.Sources) = 1) then
  begin
    JobNewNameTarget(AFields.DestPath, FJobs.State.Sources[0], 1, BadName);
    if BadName <> '' then
    begin
      if Assigned(FOnWarn) then
        FOnWarn(T('ui.job.badName', 'Invalid name: %s', [BadName]));
      Exit;
    end;
  end;
  if JobConfirmWantsBackground(AControlId) then
  begin
    if not ApplyJobConfirmOptions(AFields) then
    begin
      RejectJob(JobDestFailTitle(pjkPack), cPackSecurityFailed);
      Exit;
    end;
    if Assigned(FJobs) then
    begin
      FJobs.ConfirmJob;
      FJobs.BackgroundJob;
    end;
    FDialog.Close;
  end
  else if DialogCmdIsAccept(AControlId) then
  begin
    if not ApplyJobConfirmOptions(AFields) then
    begin
      RejectJob(JobDestFailTitle(pjkPack), cPackSecurityFailed);
      Exit;
    end;
    // Arm Running before Close so Close>Notify never sees unprotected
    // pjpConfirm (outside-click cancel). Item work is ForceQueued inside
    // ConfirmJob; overwrite Ask opens later on that tick if needed.
    if Assigned(FJobs) then
      FJobs.ConfirmJob;
    FDialog.Close;
  end
  else
  begin
    FDialog.Close;
    if Assigned(FJobs) then
      FJobs.CloseJobUi;
  end;
end;

procedure TJobDialogController.HandleJobListCmd(const AControlId: string);
begin
  if DialogCmdIs(AControlId, cDlgCmdForeground) or DialogCmdIsOk(AControlId) then
  begin
    if Assigned(FJobs) and Assigned(FDialog) then
      FJobs.ForegroundJobByIndex(FDialog.GetListSelectedIndex('jobs'));
  end;
  FDialog.Close;
end;

procedure TJobDialogController.HandleJobProgressCmd(const AControlId: string);
begin
  if JobConfirmWantsBackground(AControlId) then
  begin
    if Assigned(FJobs) then
      FJobs.BackgroundJob;
    FDialog.Close;
  end
  else if DialogCmdIs(AControlId, cDlgCmdPanel) then
  begin
    if Assigned(FJobs) then
      FJobs.PanelJob;
    FDialog.Close;
  end
  else if Assigned(FJobs) and (FJobs.Phase = pjpError) then
  begin
    FJobs.CloseJobUi;
    FDialog.Close;
  end
  else
  begin
    if Assigned(FJobs) then
      FJobs.RequestCancel;
    if DialogCmdIsAccept(AControlId) then
      FDialog.Close;
  end;
end;

function TJobDialogController.DispatchCommand(AKind: THostDialogKind;
  const AControlId: string; const AFields: TDialogCommandFields): Boolean;
begin
  Result := True;
  case AKind of
    hdkOverwriteRename:
      HandleOverwriteRenameCmd(AControlId, AFields);
    hdkOverwriteAsk:
      begin
        if not Assigned(FJobs) then
        begin
          FDialog.Close;
          Exit(False);
        end;
        HandleOverwriteAskCmd(AControlId, AFields);
      end;
    hdkDeleteError:
      HandleDeleteErrorCmd(AControlId);
    hdkIOError:
      HandleIOErrorCmd(AControlId);
    hdkJobConfirm:
      HandleJobConfirmCmd(AControlId, AFields);
    hdkJobList:
      HandleJobListCmd(AControlId);
    hdkJobProgress:
      HandleJobProgressCmd(AControlId);
  else
    Result := False;
  end;
end;

end.

unit uDualPanelJobs;

{ Copy / Move / Delete job overlay. Extracted from TDualPanelWindow. }

interface

uses
  System.SysUtils, System.Classes, System.UITypes, System.Math, System.IOUtils,
  uPlatformInfo, uPlatformFileOps,
  uTerminalTypes, uThemeTypes, uDualPanelTypes, uDualPanelUiTypes,
  uDualPanelOverlays, uDualPanelJobRules, uVfsTypes, uFileFind, uJobPopupRenderer,
  uStrings, uElevation, uFileRecycleBin;

type
  /// <summary>Liveness flag shared by the controller and the closures it
  /// queues or hands to worker threads. Those closures can run after the
  /// controller is freed, so they test this flag (kept alive by the closure)
  /// before touching any controller field.</summary>
  IJobLife = interface
    ['{6B1F4C0E-3D52-4B7A-9E8A-2C5D7A41F0B3}']
    function GetAlive: Boolean;
    procedure SetAlive(AValue: Boolean);
    property Alive: Boolean read GetAlive write SetAlive;
  end;

  /// <summary>Rendezvous between a copy worker waiting for the answer to a
  /// per-file conflict and the UI thread that shows the question.</summary>
  IConflictWait = interface
    ['{A2D94B7E-1C35-4F08-8E6B-90D3F7C1B254}']
    procedure Signal(AAction: TVfsConflictAction; const ANewDstPath: string);
    function WaitForAnswer(const ALife: IJobLife;
      out ANewDstPath: string): TVfsConflictAction;
  end;

  TJobConfirmDialogEvent = reference to procedure(const ATitle, AMessage: string);
  TJobOverwriteAskEvent = reference to procedure(const APath, ANewLine, AExistingLine: string);
  TJobDeleteAskEvent = reference to procedure(const APath, AHeadline, AQuestion,
    AErrorLine: string; AOfferPermanent: Boolean);
  TJobIOErrorAskEvent = reference to procedure(const AHeadline, APath,
    AErrorLine: string);
  TJobFinishedEvent = reference to procedure(ASuccess: Boolean);
  TQueueActionEvent = reference to procedure(AAction: TQueueAction);
  TJobReloadPanelsEvent = reference to procedure(const AOriginSrc,
    AOriginDst: string);
  /// <summary>Called when a job ends. AKeep are the sources the job did not copy:
  /// they stay selected and the rest is deselected. Empty AKeep: the whole
  /// selection goes.</summary>
  TJobClearSelectionEvent = reference to procedure(const AOriginSrc: string;
    const AKeep: TArray<string>);

var
  /// <summary>A job that ends in the background sooner than this after it
  /// started or went there finishes without a toast.</summary>
  JobBackgroundToastMinMs: Integer = 2000;

type

  TPanelJobController = class
  private
    FTheme: IThemeRenderer;
    FVfs: IVirtualFileSystem;
    FElevatedVfs: IVirtualFileSystem;
    /// <summary>The rest of the job runs through FElevatedVfs (the user picked
    /// "Admin"); reset when the job starts.</summary>
    FUseElevated: Boolean;
    FOnInvalidate: TProc;
    FOnStopRequest: TProc;
    FOnOpenConfirmDialog: TJobConfirmDialogEvent;
    FOnOverwriteAsk: TJobOverwriteAskEvent;
    FOnDeleteAsk: TJobDeleteAskEvent;
    FOnIOErrorAsk: TJobIOErrorAskEvent;
    FOnJobFinished: TJobFinishedEvent;
    FOnReloadPanels: TJobReloadPanelsEvent;
    FOnClearSelection: TJobClearSelectionEvent;
    FOnAfterClose: TProc;
    FOnBeforeExecute: TProc;
    FJob: TPanelJobState;
    FFindUri: string;
    FFindContinue: TProc;
    FFindSources: TArray<TFindHit>;
    FLife: IJobLife;
    FLastProgressInvalidateTick: UInt64;
    FProgressInvalidateQueued: Boolean;
    FScanStartTick: UInt64;
    FJobStartTick: UInt64;
    FScanTickQueued: Boolean;
    FProgressInvalidateDirty: Boolean;
    /// <summary>Full source path of the file the last progress report was
    /// about - for detecting "file finished, next one started" transitions
    /// inside a recursive tree copy so FJob.FilesDone can count real files
    /// instead of top-level selected items.</summary>
    FLastItemSrcPath: string;
    /// <summary>The sources of a copy or move that went through.
    /// FCopiedCount of the slots are filled; the array grows by doubling.</summary>
    FCopiedSources: TArray<string>;
    FCopiedCount: Integer;
    /// <summary>When the job started or last went to the background; a
    /// background job that ends soon after is not worth a toast.</summary>
    FWatchTick: UInt64;
    FSourceIndex: TJobSourceIndex;
    FRefreshQueued: Boolean;
    FOnSourceRefresh: TProc<string>;
    FExcludeSet: TNameMaskSet;
    FExcludeMasksReady: Boolean;
    /// <summary>Set while a copy worker waits for the answer to a per-file
    /// conflict inside a folder merge.</summary>
    FConflictWait: IConflictWait;
    /// <summary>Ord of the remembered conflict answer, or -1; the copy worker
    /// reads it to answer without a round trip to the UI thread.</summary>
    FWorkerRemembered: Integer;
    FWorkerErrSkipAll: Boolean;
    /// <summary>Set when the administrator button answered a question asked
    /// during a folder walk; the item is redone through the helper when
    /// the worker reports back.</summary>
    FWorkerElevate: Boolean;
    function MakeConflictResolver: TVfsConflictResolver;
    function MakeErrorResolver: TVfsErrorResolver;
    procedure NoteSkippedItem(const ASrcURI: string);
    procedure NoteSkippedFile;
    procedure AskWorkerIOError(const AWait: IConflictWait; const AError: TVfsError);
    procedure ResolveWorkerIOError(AAction: TJobIOErrorAction);
    procedure AskWorkerDeleteError(const AWait: IConflictWait; const AError: TVfsError);
    procedure ResolveWorkerDeleteError(AAction: TJobDeleteFailAction);
    procedure AskWorkerConflict(const AWait: IConflictWait;
      const ASrcPath, ADstPath, ANewLine, AExistingLine: string);
    procedure ResolveWorkerConflict(AAction: TJobConflictAction;
      const ARenameName: string);
    procedure AbortConflictWait;
    function DecideConflictRule(AAction: TJobConflictAction; const ASrcPath,
      ADstPath: string; out ANewDstPath: string): TVfsConflictAction;
    function PendingRuleAsPlain(var AAction: TJobConflictAction;
      var ARenameName: string): Boolean;
    function TryApplyRememberedRule(const ASrcURI, ADstURI: string;
      AIndex: Integer): Boolean;
    function JobTitle: string;
    procedure ResetExcludeMasks;
    procedure HandleConfirmKeys(var AKey: Word; var AKeyChar: Char);
    procedure HandleRunningKeys(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char);
    procedure HandleAskEscapeKeys(var AKey: Word; var AKeyChar: Char;
      AOnEscape: TProc);
    procedure HandleErrorKeys(var AKey: Word; var AKeyChar: Char);
    procedure StartJobExecution;
    procedure ApplyThrottle;
    procedure RunJobItem;
    procedure CheckFindSource(AIndex: Integer; ARefresh: Boolean);
    procedure ContinueFindAction;
    procedure DeleteVerified(const ASrcURI: string; AIndex: Integer; APermanent: Boolean);
    procedure TransferVerified(const ASrcURI, ADstURI: string; AIndex: Integer;
      AOverwrite, AAppend: Boolean);
    function CanOfferElevate(const AError: TVfsError; AFromIndex: Integer): Boolean;
    function ActiveVfs: IVirtualFileSystem;
    procedure RunElevatedRemainder(AFromIndex: Integer);
    procedure ExecuteElevatedUnpack(const ASrcURI, ADstURI: string; AIndex: Integer;
      AOverwrite: Boolean);
    procedure ProbeJobItemAsync(const ASrcURI, ADstURI: string; AIndex: Integer;
      AKind: TPanelJobKind; AFollowSymlinks, AOnlyNewer, AOverwriteAsk: Boolean;
      const ALife: IJobLife);
    function ProbeLinkSource(AKind: TPanelJobKind; AFollowSymlinks: Boolean;
      const ASrcURI, ADstURI, ASrcPath, ADstPath: string): Boolean;
    function ProbeSkipNewer(AOnlyNewer, ASrcIsLink: Boolean;
      const ASrcURI, ADstURI, ASrcPath, ADstPath: string): Boolean;
    procedure ProbeDestOverlap(ASrcIsLink, ASkipNewer: Boolean;
      const ASrcURI, ADstURI, ASrcPath, ADstPath: string;
      out ADestExists, ABothDirs: Boolean);
    procedure ContinueJobItemAfterProbe(const ASrcURI, ADstURI: string;
      AIndex: Integer; AKind: TPanelJobKind; ASrcIsLink, ASkipNewer,
      ADestExists: Boolean; ABothDirs: Boolean; ADestUnconfirmed: Boolean;
      const ANewLine: string = ''; const AExistingLine: string = '');
    procedure StartTransferInvalidate(const ASrcURI, ADstURI: string;
      AIndex: Integer; AOverwrite, AAppend: Boolean);
    function TryContinueDirMerge(const ASrcURI, ADstURI: string; AIndex: Integer;
      AIsDirMerge: Boolean): Boolean;
    function TryContinueExistingDest(const ASrcURI, ADstURI: string;
      AIndex: Integer; AIsDirMerge: Boolean; const ANewLine,
      AExistingLine: string): Boolean;
    procedure NotifyProgressUi;
    procedure ScanTick;
    procedure QueueSourceRefresh;
    procedure NoteItemProgress(ADone, ATotal: Int64; const ACurrentName: string;
      AItemDone: Int64 = 0; AItemTotal: Int64 = 0; const AItemSrcPath: string = '';
      const AItemDstPath: string = '');
    procedure BeginItemTotals(const ASrcURI, ADstURI: string);
    procedure CommitItemBytes;
    procedure ExecuteTransfer(const ASrcURI, ADstURI: string; AIndex: Integer;
      AOverwrite, AAppend: Boolean);
    procedure RunAppendCopyThread(const ASrcURI, ADstURI, ASrcPath, ADstPath: string;
      AIndex: Integer; const ACancel: IJobCancelToken);
    procedure RunLinkTransferThread(const ASrcURI, ADstURI: string; AIndex: Integer;
      AMove, AOverwrite: Boolean);
    procedure AdvanceJobAfterItem(AIndex: Integer; ACopied: Boolean = False);
    function SourcesNotCopied: TArray<string>;
    procedure DeselectCopied(const AOriginSrc: string);
    procedure HandleTransferFailure(const ASrcURI, ADstURI: string; AIndex: Integer;
      AOverwrite, AAppend: Boolean; const AError: TVfsError);
    procedure FinishJob(ASuccess: Boolean; const AError: TVfsError);
    procedure NoteBackgroundFinish(ASuccess: Boolean);
    function JobItemExcluded(const AName: string): Boolean;
    function FormatConflictFileLine(const ALabel, APath: string): string;
    procedure PromptOverwriteAsk(const ASrcURI, ADstURI: string; AIndex: Integer;
      const ANewLine: string = ''; const AExistingLine: string = '');
    procedure PromptDeleteAsk(const ASrcURI: string; const AError: TVfsError;
      AOfferPermanent: Boolean);
    function FormatJobErrorLine(const AError: TVfsError): string;
    procedure ExecuteDeleteItem(const ASrcURI: string; AIndex: Integer;
      APermanent: Boolean);
    procedure PromptIOErrorAsk(const ASrcURI, ADstURI: string; AIndex: Integer;
      AOverwrite, AAppend: Boolean; const AError: TVfsError);
  public
    constructor Create(const ATheme: IThemeRenderer; const AVfs: IVirtualFileSystem;
      const AOnInvalidate: TProc; const AOnOpenConfirmDialog: TJobConfirmDialogEvent;
      const AOnOverwriteAsk: TJobOverwriteAskEvent;
      const AOnDeleteAsk: TJobDeleteAskEvent;
      const AOnIOErrorAsk: TJobIOErrorAskEvent;
      const AOnJobFinished: TJobFinishedEvent;
      const AOnReloadPanels: TJobReloadPanelsEvent;
      const AOnClearSelection: TJobClearSelectionEvent;
      const AOnAfterClose: TProc = nil;
      const AOnBeforeExecute: TProc = nil);
    destructor Destroy; override;
    procedure SetTheme(const ATheme: IThemeRenderer);
    procedure SetVfs(const AVfs: IVirtualFileSystem);
    procedure SetElevatedVfs(const AVfs: IVirtualFileSystem);
    procedure CloseJobUi;
    procedure LayoutJobPopup(const AClientWidth, AClientHeight: Integer);
    procedure DrawJobPopup(const AGrid: TTerminalGrid;
      AClientWidth, AClientHeight: Integer);
    procedure BeginJob(const ASources: TArray<string>; const ADestDirURI: string;
      AKind: TPanelJobKind; ADeleteToRecycleBin: Boolean = True;
      const AFindUri: string = '');
    /// <summary>Copy/move with explicit per-source destinations (Sync).</summary>
    procedure BeginJobPairs(const ASources, ADestURIs: TArray<string>;
      AKind: TPanelJobKind; AAutoStart: Boolean = True;
      AOverwriteMode: TJobOverwriteMode = jomOverwrite);
    procedure ApplyCopyMoveOptions(const ADestDirURI: string;
      AOverwriteMode: TJobOverwriteMode; APreserveTimestamps: Boolean;
      AOnlyNewer: Boolean = False; AFollowSymlinks: Boolean = False;
      ARetryLimit: Integer = 0; const AExcludeMask: string = '');
    /// <summary>In the confirm phase of a one-item job: the item goes to
    /// exactly ATargetUri (a new name) instead of into the destination folder.
    /// An empty URI goes back to the folder.</summary>
    procedure SetSingleTarget(const ATargetUri: string);
    /// <summary>In the confirm phase: every name conflict of the job is decided
    /// by ARule, as if it had been picked in the prompt with "Remember".</summary>
    procedure SetConflictRule(ARule: TJobConflictAction);
    /// <summary>In the confirm phase: copied files are compared with their sources.</summary>
    procedure SetVerifyCopy(AValue: Boolean);
    procedure ConfirmJob;
    procedure QueueAfterConfirm;
    procedure StartIfQueued;
    /// <summary>Puts the job on hold or releases it; a running copy stops at
    /// its next chunk and a queued job is not started while held.</summary>
    procedure SetPaused(AValue: Boolean);
    /// <summary>Limits the copy speed (KB per second, 0 = none).</summary>
    procedure SetSpeedLimit(AKBps: Integer);
    procedure BindIdentity(AId: Integer);
    procedure BackgroundJob;
    procedure ForegroundJob;
    function IsForegroundRunning: Boolean;
    /// <summary>Answer for pjpOverwriteAsk. ARenameName used when Action=jcaRename.</summary>
    procedure ResolveOverwriteAsk(AAction: TJobConflictAction; ARemember: Boolean;
      const ARenameName: string = '');
    procedure ResolveDeleteAsk(AAction: TJobDeleteFailAction);
    procedure ResolveIOErrorAsk(AAction: TJobIOErrorAction);
    procedure RequestCancel;
    function HandleJobInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    function GetActive: Boolean;
    function Title: string;
    property Phase: TPanelJobPhase read FJob.Phase;
    property Kind: TPanelJobKind read FJob.Kind;
    function SourceMark(const AURI: string): TSourceMark;
    property OnSourceRefresh: TProc<string> write FOnSourceRefresh;
    property State: TPanelJobState read FJob;
    /// <summary>Called on Esc while the job runs in the foreground. When
    /// assigned, the owner decides whether to call RequestCancel.</summary>
    property OnStopRequest: TProc read FOnStopRequest write FOnStopRequest;
    property Bounds: TRectI read FJob.Bounds;
    property Active: Boolean read GetActive;
  end;

implementation

uses
  System.SyncObjs, System.Generics.Collections, uLinkUtils, uNotice,
  uSourceStream, uFindSession;

// False when either side is not a readable file (a folder, a missing path, an
// unreachable share): a conflict rule cannot decide those.
function ReadConflictFileInfo(const APath: string;
  out AInfo: TConflictFileInfo): Boolean;
var
  Api: string;
begin
  AInfo := Default(TConflictFileInfo);
  Result := False;
  if APath = '' then
    Exit;
  try
    Api := WinApiPath(APath);
    if TDirectory.Exists(Api) or not TFile.Exists(Api) then
      Exit;
    AInfo.Size := TFile.GetSize(Api);
    AInfo.WriteUtc := TFile.GetLastWriteTimeUtc(Api);
    Result := True;
  except
    Result := False;
  end;
end;

type
  TConflictWait = class(TInterfacedObject, IConflictWait)
  private
    FEvent: TEvent;
    FAction: TVfsConflictAction;
    FNewDstPath: string;
    FAnswered: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Signal(AAction: TVfsConflictAction; const ANewDstPath: string);
    function WaitForAnswer(const ALife: IJobLife;
      out ANewDstPath: string): TVfsConflictAction;
  end;

  TJobLife = class(TInterfacedObject, IJobLife)
  private
    FAlive: Boolean;
    function GetAlive: Boolean;
    procedure SetAlive(AValue: Boolean);
  end;

function TJobLife.GetAlive: Boolean;
begin
  Result := FAlive;
end;

procedure TJobLife.SetAlive(AValue: Boolean);
begin
  FAlive := AValue;
end;

constructor TConflictWait.Create;
begin
  inherited Create;
  FEvent := TEvent.Create(nil, True, False, '');
  FAction := vcaCancel;
end;

destructor TConflictWait.Destroy;
begin
  FEvent.Free;
  inherited;
end;

// UI thread only; the first answer wins.
procedure TConflictWait.Signal(AAction: TVfsConflictAction;
  const ANewDstPath: string);
begin
  if FAnswered then
    Exit;
  FAnswered := True;
  FAction := AAction;
  FNewDstPath := ANewDstPath;
  FEvent.SetEvent;
end;

function TConflictWait.WaitForAnswer(const ALife: IJobLife;
  out ANewDstPath: string): TVfsConflictAction;
begin
  while FEvent.WaitFor(250) = wrTimeout do
    if not ALife.Alive then
    begin
      ANewDstPath := '';
      Exit(vcaCancel);
    end;
  ANewDstPath := FNewDstPath;
  Result := FAction;
end;

function JobErrorDisplayPath(const AError: TVfsError; const AFallbackURI: string): string;
var
  FailedURI: string;
begin
  FailedURI := AError.URI;
  if FailedURI = '' then
    FailedURI := AFallbackURI;
  Result := FileUriToPath(FailedURI);
  if Result <> '' then
    Exit;
  if FailedURI <> '' then
    Result := FailedURI
  else
    Result := FileUriToPath(AFallbackURI);
end;

constructor TPanelJobController.Create(const ATheme: IThemeRenderer;
  const AVfs: IVirtualFileSystem; const AOnInvalidate: TProc;
  const AOnOpenConfirmDialog: TJobConfirmDialogEvent;
  const AOnOverwriteAsk: TJobOverwriteAskEvent;
  const AOnDeleteAsk: TJobDeleteAskEvent;
  const AOnIOErrorAsk: TJobIOErrorAskEvent;
  const AOnJobFinished: TJobFinishedEvent;
  const AOnReloadPanels: TJobReloadPanelsEvent;
  const AOnClearSelection: TJobClearSelectionEvent;
  const AOnAfterClose: TProc;
  const AOnBeforeExecute: TProc);
begin
  inherited Create;
  FTheme := ATheme;
  FVfs := AVfs;
  FOnInvalidate := AOnInvalidate;
  FOnOpenConfirmDialog := AOnOpenConfirmDialog;
  FOnOverwriteAsk := AOnOverwriteAsk;
  FOnDeleteAsk := AOnDeleteAsk;
  FOnIOErrorAsk := AOnIOErrorAsk;
  FOnJobFinished := AOnJobFinished;
  FOnReloadPanels := AOnReloadPanels;
  FOnClearSelection := AOnClearSelection;
  FOnAfterClose := AOnAfterClose;
  FOnBeforeExecute := AOnBeforeExecute;
  FLife := TJobLife.Create;
  FLife.Alive := True;
  FLastProgressInvalidateTick := 0;
  FProgressInvalidateQueued := False;
  FProgressInvalidateDirty := False;
  FJob.Phase := pjpNone;
  FJob.Kind := pjkNone;
  FJob.DeleteToRecycleBin := True;
  FJob.SkipAllDeleteErrors := False;
  FJob.SkipAllIOErrors := False;
  FJob.HasRememberedAction := False;
  FJob.RememberedAction := jcaOverwrite;
  FWorkerRemembered := -1;
  FWorkerErrSkipAll := False;
  ResetExcludeMasks;
end;

procedure TPanelJobController.ResetExcludeMasks;
begin
  FreeAndNil(FExcludeSet);
  FExcludeMasksReady := False;
end;

destructor TPanelJobController.Destroy;
begin
  FSourceIndex.Free;
  ResetExcludeMasks;
  FLife.Alive := False;
  if Assigned(FJob.Cancel) then
    FJob.Cancel.Cancel;
  AbortConflictWait;
  inherited;
end;

{ ---- Per-file conflicts inside a folder merge -------------------------------- }

// Runs on the copy worker, which blocks until the question is answered on the
// UI thread. File details are read here, off the UI thread, because the source
// may sit on a slow network share.
function TPanelJobController.MakeConflictResolver: TVfsConflictResolver;
var
  Life: IJobLife;
begin
  Life := FLife;
  Result :=
    function(const ASrcPath, ADstPath: string; out ANewDstPath: string): TVfsConflictAction
    var
      Wait: IConflictWait;
      SrcPath, DstPath, NewLine, ExistingLine: string;
    begin
      ANewDstPath := '';
      if not Life.Alive then
        Exit(vcaCancel);
      // A remembered answer needs neither file details nor the UI thread.
      if FWorkerRemembered = Ord(jcaSkip) then
        Exit(vcaSkip);
      if FWorkerRemembered = Ord(jcaOverwrite) then
        Exit(vcaOverwrite);
      if FWorkerRemembered = Ord(jcaAppend) then
        Exit(vcaAppend);
      if (FWorkerRemembered >= 0) and
         ConflictActionIsRule(TJobConflictAction(FWorkerRemembered)) then
      begin
        Result := DecideConflictRule(TJobConflictAction(FWorkerRemembered),
          ASrcPath, ADstPath, ANewDstPath);
        if Result <> vcaCancel then
          Exit;
        ANewDstPath := '';
      end;
      SrcPath := ASrcPath;
      DstPath := ADstPath;
      NewLine := FormatConflictFileLine('New', SrcPath);
      ExistingLine := FormatConflictFileLine('Existing', DstPath);
      Wait := TConflictWait.Create;
      TThread.Queue(nil,
        procedure
        begin
          if Life.Alive then
            AskWorkerConflict(Wait, SrcPath, DstPath, NewLine, ExistingLine)
          else
            Wait.Signal(vcaCancel, '');
        end);
      Result := Wait.WaitForAnswer(Life, ANewDstPath);
    end;
end;

// Runs on the copy worker when one file of a folder copy failed and its
// automatic retries are spent. Blocks until the user answers on the UI thread.
function TPanelJobController.MakeErrorResolver: TVfsErrorResolver;
var
  Life: IJobLife;
begin
  Life := FLife;
  Result :=
    function(const AError: TVfsError): TVfsConflictAction
    var
      Wait: IConflictWait;
      Err: TVfsError;
      NewPath: string;
    begin
      if not Life.Alive then
        Exit(vcaCancel);
      if FWorkerErrSkipAll then
        Exit(vcaSkip);
      Err := AError;
      Wait := TConflictWait.Create;
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Wait.Signal(vcaCancel, '')
          else if FJob.Kind = pjkDelete then
            AskWorkerDeleteError(Wait, Err)
          else
            AskWorkerIOError(Wait, Err);
        end);
      Result := Wait.WaitForAnswer(Life, NewPath);
    end;
end;

procedure TPanelJobController.AskWorkerDeleteError(const AWait: IConflictWait;
  const AError: TVfsError);
begin
  if (FJob.Phase <> pjpRunning) or
     (Assigned(FJob.Cancel) and FJob.Cancel.IsCancellationRequested) then
  begin
    AWait.Signal(vcaCancel, '');
    Exit;
  end;
  if FWorkerErrSkipAll then
  begin
    AWait.Signal(vcaSkip, '');
    Exit;
  end;
  FConflictWait := AWait;
  PromptDeleteAsk(AError.URI, AError, False);
  if FJob.Phase <> pjpDeleteAsk then
  begin
    // No dialog to answer the question: stop instead of waiting forever.
    FConflictWait := nil;
    AWait.Signal(vcaCancel, '');
  end;
end;

procedure TPanelJobController.ResolveWorkerDeleteError(AAction: TJobDeleteFailAction);
var
  Wait: IConflictWait;
begin
  Wait := FConflictWait;
  FConflictWait := nil;
  FJob.Phase := pjpRunning;
  case AAction of
    jdaPermanent, jdaRetry: Wait.Signal(vcaRetry, '');
    jdaSkip: Wait.Signal(vcaSkip, '');
    jdaSkipAll:
      begin
        FWorkerErrSkipAll := True;
        FJob.SkipAllDeleteErrors := True;
        Wait.Signal(vcaSkip, '');
      end;
    jdaElevate:
      begin
        // The helper redoes the whole item: the walk ends here and the item is
        // started again through the helper once the worker reports back.
        FWorkerElevate := True;
        Wait.Signal(vcaCancel, '');
      end;
  else
    begin
      RequestCancel;
      Wait.Signal(vcaCancel, '');
    end;
  end;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

// A source the user skipped as a whole counts as one skipped file; a skipped
// folder is not counted, as how many files it held is unknown.
procedure TPanelJobController.NoteSkippedItem(const ASrcURI: string);
var
  Path: string;
begin
  Path := FileUriToPath(ASrcURI);
  if (Path <> '') and TDirectory.Exists(WinApiPath(Path)) then
    Exit;
  NoteSkippedFile;
end;

// For a skip decided from probe results, where the source is known to be a
// file and no further disk access is wanted on the UI thread.
procedure TPanelJobController.NoteSkippedFile;
begin
  JobNoteSkipped(FJob.Cancel);
  FJob.FilesSkipped := JobSkippedCount(FJob.Cancel);
end;

procedure TPanelJobController.AskWorkerIOError(const AWait: IConflictWait;
  const AError: TVfsError);
begin
  if (FJob.Phase <> pjpRunning) or
     (Assigned(FJob.Cancel) and FJob.Cancel.IsCancellationRequested) then
  begin
    AWait.Signal(vcaCancel, '');
    Exit;
  end;
  if FWorkerErrSkipAll then
  begin
    AWait.Signal(vcaSkip, '');
    Exit;
  end;
  FConflictWait := AWait;
  PromptIOErrorAsk(AError.URI, '', FJob.Index, False, False, AError);
  if FJob.Phase <> pjpIOErrorAsk then
  begin
    // No dialog to answer the question: stop instead of waiting forever.
    FConflictWait := nil;
    AWait.Signal(vcaCancel, '');
  end;
end;

procedure TPanelJobController.ResolveWorkerIOError(AAction: TJobIOErrorAction);
var
  Wait: IConflictWait;
begin
  Wait := FConflictWait;
  FConflictWait := nil;
  FJob.Phase := pjpRunning;
  case AAction of
    jioRetry: Wait.Signal(vcaRetry, '');
    jioElevate:
      begin
        // Stop the walk without cancelling the job token shared with the helper.
        FWorkerElevate := True;
        Wait.Signal(vcaCancel, '');
      end;
    jioSkip: Wait.Signal(vcaSkip, '');
    jioSkipAll:
      begin
        FWorkerErrSkipAll := True;
        Wait.Signal(vcaSkip, '');
      end;
  else
    begin
      RequestCancel;
      Wait.Signal(vcaCancel, '');
    end;
  end;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

procedure TPanelJobController.AskWorkerConflict(const AWait: IConflictWait;
  const ASrcPath, ADstPath, ANewLine, AExistingLine: string);
begin
  if (FJob.Phase <> pjpRunning) or
     (Assigned(FJob.Cancel) and FJob.Cancel.IsCancellationRequested) then
  begin
    AWait.Signal(vcaCancel, '');
    Exit;
  end;
  if FJob.HasRememberedAction and not ConflictActionIsRule(FJob.RememberedAction) then
  begin
    case FJob.RememberedAction of
      jcaSkip: AWait.Signal(vcaSkip, '');
      jcaAppend: AWait.Signal(vcaAppend, '');
    else
      AWait.Signal(vcaOverwrite, '');
    end;
    Exit;
  end;
  FConflictWait := AWait;
  FJob.PendingBothDirs := False;
  PromptOverwriteAsk(PathToFileUri(ASrcPath), PathToFileUri(ADstPath), FJob.Index,
    ANewLine, AExistingLine);
end;

procedure TPanelJobController.ResolveWorkerConflict(AAction: TJobConflictAction;
  const ARenameName: string);
var
  Wait: IConflictWait;
  NewName: string;
begin
  Wait := FConflictWait;
  if AAction = jcaRename then
  begin
    NewName := Trim(ARenameName);
    if NewName = '' then
    begin
      PromptOverwriteAsk(FJob.PendingSrcURI, FJob.PendingDstURI, FJob.PendingIndex);
      Exit;
    end;
    FConflictWait := nil;
    FJob.Phase := pjpRunning;
    Wait.Signal(vcaRename, SafeCombinePath(
      ExtractFilePath(FileUriToPath(FJob.PendingDstURI)), NewName));
    Exit;
  end;
  FConflictWait := nil;
  FJob.Phase := pjpRunning;
  case AAction of
    jcaOverwrite: Wait.Signal(vcaOverwrite, '');
    jcaSkip: Wait.Signal(vcaSkip, '');
    jcaAppend: Wait.Signal(vcaAppend, '');
  else
    begin
      RequestCancel;
      Wait.Signal(vcaCancel, '');
    end;
  end;
end;

// vcaCancel means "undecided": the pair is not two readable files, so the
// caller asks instead.
function TPanelJobController.DecideConflictRule(AAction: TJobConflictAction;
  const ASrcPath, ADstPath: string; out ANewDstPath: string): TVfsConflictAction;
var
  Src, Dst: TConflictFileInfo;
begin
  ANewDstPath := '';
  if not (ReadConflictFileInfo(ASrcPath, Src) and ReadConflictFileInfo(ADstPath, Dst)) then
    Exit(vcaCancel);
  Result := ConflictRuleDecision(AAction, Src, Dst);
  if Result = vcaRename then
    ANewDstPath := UniqueConflictPath(ADstPath,
      function(APath: string): Boolean
      begin
        Result := TFile.Exists(WinApiPath(APath)) or
          TDirectory.Exists(WinApiPath(APath));
      end);
end;

// Turns a rule picked in the Ask prompt into the plain answer for the pending
// pair. False when the rule cannot decide that pair.
function TPanelJobController.PendingRuleAsPlain(var AAction: TJobConflictAction;
  var ARenameName: string): Boolean;
var
  NewPath: string;
begin
  Result := True;
  case DecideConflictRule(AAction, FileUriToPath(FJob.PendingSrcURI),
    FileUriToPath(FJob.PendingDstURI), NewPath) of
    vcaOverwrite: AAction := jcaOverwrite;
    vcaSkip: AAction := jcaSkip;
    vcaRename:
      begin
        AAction := jcaRename;
        ARenameName := ExtractFileName(NewPath);
      end;
  else
    Result := False;
  end;
end;

// A remembered rule for a top-level item that already exists at the
// destination. False when no rule is remembered or it cannot decide the pair
// (the prompt follows).
function TPanelJobController.TryApplyRememberedRule(const ASrcURI, ADstURI: string;
  AIndex: Integer): Boolean;
var
  NewPath: string;
begin
  Result := False;
  if not (FJob.HasRememberedAction and ConflictActionIsRule(FJob.RememberedAction)) then
    Exit;
  case DecideConflictRule(FJob.RememberedAction, FileUriToPath(ASrcURI),
    FileUriToPath(ADstURI), NewPath) of
    vcaOverwrite: StartTransferInvalidate(ASrcURI, ADstURI, AIndex, True, False);
    vcaSkip: AdvanceJobAfterItem(AIndex);
    vcaRename: StartTransferInvalidate(ASrcURI, PathToFileUri(NewPath), AIndex,
      False, False);
  else
    Exit;
  end;
  Result := True;
end;

procedure TPanelJobController.AbortConflictWait;
var
  Wait: IConflictWait;
begin
  if not Assigned(FConflictWait) then
    Exit;
  Wait := FConflictWait;
  FConflictWait := nil;
  Wait.Signal(vcaCancel, '');
end;

procedure TPanelJobController.SetTheme(const ATheme: IThemeRenderer);
begin
  FTheme := ATheme;
end;

procedure TPanelJobController.SetVfs(const AVfs: IVirtualFileSystem);
begin
  FVfs := AVfs;
end;

procedure TPanelJobController.SetElevatedVfs(const AVfs: IVirtualFileSystem);
begin
  FElevatedVfs := AVfs;
end;

function TPanelJobController.ActiveVfs: IVirtualFileSystem;
begin
  if FUseElevated and Assigned(FElevatedVfs) then
    Result := FElevatedVfs
  else
    Result := FVfs;
end;

function TPanelJobController.GetActive: Boolean;
begin
  Result := FJob.Phase <> pjpNone;
end;

function TPanelJobController.Title: string;
begin
  Result := JobTitle;
end;

function TPanelJobController.JobTitle: string;
begin
  case FJob.Kind of
    pjkCopy: Result := T('ui.job.titleCopy', 'Copy');
    pjkMove: Result := T('ui.job.titleMove', 'Move');
    pjkPack: Result := T('ui.job.titlePack', 'Pack');
    pjkUnpack: Result := T('ui.job.titleUnpack', 'Unpack');
    pjkDelete:
      if FJob.DeleteToRecycleBin then
        Result := T('ui.job.titleRecycle', 'Recycle')
      else
        Result := T('ui.job.titleDelete', 'Delete');
  else
    Result := T('ui.job.titleGeneric', 'Job');
  end;
end;

procedure TPanelJobController.CloseJobUi;
begin
  if Assigned(FJob.Cancel) then
    FJob.Cancel.Cancel;
  AbortConflictWait;
  FJob.Phase := pjpNone;
  FJob.Kind := pjkNone;
  FJob.Id := 0;
  FJob.Presentation := jpForeground;
  FFindContinue := nil;
  FFindSources := nil;
  FFindUri := '';
  FJob.AskFindChange := False;
  FJob.OriginSrcDirURI := '';
  FJob.OriginDstDirURI := '';
  FJob.DeleteToRecycleBin := True;
  FJob.SkipAllDeleteErrors := False;
  FJob.SkipAllIOErrors := False;
  SetLength(FJob.Sources, 0);
  SetLength(FJob.DestURIs, 0);
  FJob.Cancel := nil;
  FJob.Message := '';
  FJob.PendingErrorMessage := '';
  FJob.CurrentName := '';
  FJob.CurrentSrcPath := '';
  FJob.CurrentDstPath := '';
  FJob.AskPath := '';
  FJob.AskNewLine := '';
  FJob.AskExistingLine := '';
  FJob.AskHeadline := '';
  FJob.AskQuestion := '';
  FJob.AskErrorLine := '';
  FJob.AskOfferPermanent := False;
  FJob.ProgressDone := 0;
  FJob.ProgressTotal := 0;
  FJob.BytesDoneBase := 0;
  FJob.BytesTotal := 0;
  FJob.FilesTotal := 0;
  FJob.FilesDone := 0;
  FJob.FilesSkipped := 0;
  FLastItemSrcPath := '';
  SetLength(FCopiedSources, 0);
  FCopiedCount := 0;
  ResetExcludeMasks;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
  if Assigned(FOnAfterClose) then
    FOnAfterClose;
end;

function EstimateLocalUriBytes(const AURI: string; out AFileCount: Integer;
  ACountFolders: Boolean = False; ALinkAsItem: Boolean = False): Int64;
var
  Path: string;

  function Walk(const APath: string): Int64;
  var
    SR: TSearchRec;
    Code: Integer;
  begin
    Result := 0;
    if TFile.Exists(WinApiPath(APath)) then
    begin
      Inc(AFileCount);
      try
        Result := TFile.GetSize(WinApiPath(APath));
      except
        Result := 0;
      end;
      Exit;
    end;
    if not TDirectory.Exists(WinApiPath(APath)) then
      Exit;
    Code := FindFirst(SafeCombinePath(APath, '*'), faAnyFile, SR);
    try
      while Code = 0 do
      begin
        if (SR.Name <> '.') and (SR.Name <> '..') then
        begin
          if (SR.Attr and faDirectory) <> 0 then
          begin
            if ACountFolders then
              Inc(AFileCount);
            Inc(Result, Walk(SafeCombinePath(APath, SR.Name)));
          end
          else
          begin
            Inc(AFileCount);
            if SR.Size > 0 then
              Inc(Result, SR.Size);
          end;
        end;
        Code := FindNext(SR);
      end;
    finally
      System.SysUtils.FindClose(SR);
    end;
  end;

begin
  Result := 0;
  AFileCount := 0;
  if HasArchiveChain(AURI) then
    Exit;
  Path := FileUriToPath(AURI);
  if Path = '' then
    Exit;
  if ALinkAsItem and IsRecreatableLink(Path) then
  begin
    AFileCount := 1;
    Exit;
  end;
  Result := Walk(Path);
end;

procedure TPanelJobController.LayoutJobPopup(const AClientWidth,
  AClientHeight: Integer);
begin
  FJob.Bounds := TJobPopupRenderer.ComputeLayout(FJob, AClientWidth, AClientHeight);
end;

procedure TPanelJobController.DrawJobPopup(const AGrid: TTerminalGrid;
  AClientWidth, AClientHeight: Integer);
begin
  if not JobShowsOverlay(FJob) then
    Exit;
  LayoutJobPopup(AClientWidth, AClientHeight);
  TJobPopupRenderer.Draw(AGrid, FTheme, FJob, JobTitle);
end;

procedure TPanelJobController.BeginJob(const ASources: TArray<string>;
  const ADestDirURI: string; AKind: TPanelJobKind;
  ADeleteToRecycleBin: Boolean; const AFindUri: string);
var
  ConfirmMsg: string;
  SrcName, Prefix, Suffix: string;
begin
  if FJob.Phase <> pjpNone then
    Exit;
  if Length(ASources) = 0 then
    Exit;

  FFindContinue := nil;
  FFindSources := nil;
  FFindUri := '';
  if IsFindUri(AFindUri) and (AKind in [pjkCopy, pjkMove, pjkDelete]) then
  begin
    FFindUri := AFindUri;
    FFindSources := FindSourceSnapshots(AFindUri, ASources);
  end;
  FJob.Kind := AKind;
  // The question and the job title must say what happens: outside the disk
  // there is no Recycle Bin, the items go for good.
  FJob.DeleteToRecycleBin := ADeleteToRecycleBin and
    ((AKind <> pjkDelete) or JobCanRecycle(ASources));
  FJob.SkipAllDeleteErrors := False;
  FJob.SkipAllIOErrors := False;
  FreeAndNil(FSourceIndex);
  FJob.Sources := ASources;
  SetLength(FJob.DestURIs, 0);
  FJob.DestDirURI := ADestDirURI;
  FJob.OverwriteMode := jomAsk;
  FJob.PreserveTimestamps := AKind in [pjkCopy, pjkMove];
  FJob.OnlyNewer := False;
  FJob.VerifyCopy := False;
  FJob.FollowSymlinks := False;
  FJob.ExcludeMask := '';
  ResetExcludeMasks;
  FJob.RetryLimit := 0;
  FJob.RetryLeft := 0;
  FJob.HasRememberedAction := False;
  FJob.RememberedAction := jcaOverwrite;
  FWorkerRemembered := -1;
  FWorkerErrSkipAll := False;
  FJob.PendingSrcURI := '';
  FJob.PendingDstURI := '';
  FJob.PendingIndex := 0;
  FJob.PendingBothDirs := False;
  FJob.PendingErrorMessage := '';
  FJob.Index := 0;
  FJob.ProgressDone := 0;
  FJob.ProgressTotal := 0;
  FJob.BytesDoneBase := 0;
  FJob.BytesTotal := 0;
  FJob.FilesTotal := Length(ASources);
  FJob.CurrentName := '';
  FJob.CurrentSrcPath := '';
  FJob.CurrentDstPath := '';
  FJob.Scanning := False;
  FJob.Message := '';
  FJob.Cancel := nil;
  FJob.Presentation := jpForeground;
  FJob.OriginSrcDirURI := JobOriginSrcDir(ASources);
  FJob.OriginDstDirURI := JobOriginDstDir(ADestDirURI, nil);

  if AKind = pjkDelete then
  begin
    if (Length(ASources) = 1) and
       JobDeleteOneParts(ASources[0], FJob.DeleteToRecycleBin, Prefix, SrcName, Suffix) then
      ConfirmMsg := Prefix + ' ' + SrcName + ' ' + Suffix
    else if FJob.DeleteToRecycleBin then
      ConfirmMsg := T('ui.job.confirmRecycle', 'Move %d item(s) to Recycle Bin?', [Length(ASources)])
    else
      ConfirmMsg := T('ui.job.confirmDeletePermanent', 'Permanently delete %d item(s)?', [Length(ASources)]);
  end
  else if AKind = pjkPack then
  begin
    if Length(ASources) = 1 then
    begin
      SrcName := FileUriTitle(ASources[0]);
      ConfirmMsg := T('ui.job.confirmPackOne', 'Pack `%s` to archive:', [SrcName]);
    end
    else
      ConfirmMsg := T('ui.job.confirmPackMany', 'Pack %d item(s) to archive:', [Length(ASources)]);
  end
  else if AKind = pjkUnpack then
  begin
    if Length(ASources) = 1 then
    begin
      SrcName := FileUriTitle(ASources[0]);
      ConfirmMsg := T('ui.job.confirmUnpackOne', 'Unpack `%s` to:', [SrcName]);
    end
    else
      ConfirmMsg := T('ui.job.confirmUnpackMany', 'Unpack %d item(s) to:', [Length(ASources)]);
  end
  else if Length(ASources) = 1 then
  begin
    SrcName := FileUriTitle(ASources[0]);
    ConfirmMsg := T('ui.job.confirmCopyMoveOne', '%s `%s` to:', [JobTitle, SrcName]);
  end
  else
    ConfirmMsg := T('ui.job.confirmCopyMoveMany', '%s %d item(s) to:', [JobTitle, Length(ASources)]);

  FJob.Phase := pjpConfirm;
  if Assigned(FOnOpenConfirmDialog) then
    FOnOpenConfirmDialog(JobTitle, ConfirmMsg);
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

procedure TPanelJobController.ApplyCopyMoveOptions(const ADestDirURI: string;
  AOverwriteMode: TJobOverwriteMode; APreserveTimestamps: Boolean;
  AOnlyNewer: Boolean; AFollowSymlinks: Boolean; ARetryLimit: Integer;
  const AExcludeMask: string);
begin
  if FJob.Phase <> pjpConfirm then
    Exit;
  if ADestDirURI <> '' then
  begin
    FJob.DestDirURI := ADestDirURI;
    FJob.OriginDstDirURI := JobOriginDstDir(ADestDirURI, FJob.DestURIs);
  end;
  FJob.OverwriteMode := AOverwriteMode;
  FJob.PreserveTimestamps := APreserveTimestamps;
  FJob.OnlyNewer := AOnlyNewer;
  FJob.FollowSymlinks := AFollowSymlinks;
  if ARetryLimit < 0 then
    FJob.RetryLimit := 0
  else
    FJob.RetryLimit := ARetryLimit;
  FJob.RetryLeft := FJob.RetryLimit;
  FJob.ExcludeMask := Trim(AExcludeMask);
  ResetExcludeMasks;
end;

procedure TPanelJobController.SetConflictRule(ARule: TJobConflictAction);
begin
  if (FJob.Phase <> pjpConfirm) or not ConflictActionIsRule(ARule) then
    Exit;
  FJob.OverwriteMode := jomAsk;
  FJob.HasRememberedAction := True;
  FJob.RememberedAction := ARule;
  FWorkerRemembered := Ord(ARule);
end;

procedure TPanelJobController.SetVerifyCopy(AValue: Boolean);
begin
  if FJob.Phase <> pjpConfirm then
    Exit;
  FJob.VerifyCopy := AValue and (FJob.Kind in [pjkCopy, pjkMove]);
end;

procedure TPanelJobController.SetSingleTarget(const ATargetUri: string);
begin
  if (FJob.Phase <> pjpConfirm) or (Length(FJob.Sources) <> 1) then
    Exit;
  if ATargetUri = '' then
  begin
    SetLength(FJob.DestURIs, 0);
    FJob.OriginDstDirURI := JobOriginDstDir(FJob.DestDirURI, nil);
    Exit;
  end;
  FJob.DestURIs := [ATargetUri];
  FJob.DestDirURI := ParentFileUri(ATargetUri);
  FJob.OriginDstDirURI := JobOriginDstDir('', FJob.DestURIs);
end;

procedure TPanelJobController.BeginJobPairs(const ASources, ADestURIs: TArray<string>;
  AKind: TPanelJobKind; AAutoStart: Boolean; AOverwriteMode: TJobOverwriteMode);
begin
  if FJob.Phase <> pjpNone then
    Exit;
  if Length(ASources) = 0 then
    Exit;
  if Length(ADestURIs) <> Length(ASources) then
    Exit;
  if not (AKind in [pjkCopy, pjkMove]) then
    Exit;

  FJob.Kind := AKind;
  FJob.DeleteToRecycleBin := True;
  FJob.SkipAllDeleteErrors := False;
  FJob.SkipAllIOErrors := False;
  FreeAndNil(FSourceIndex);
  FJob.Sources := ASources;
  FJob.DestURIs := ADestURIs;
  FJob.DestDirURI := '';
  FJob.OverwriteMode := AOverwriteMode;
  FJob.PreserveTimestamps := True;
  FJob.OnlyNewer := False;
  FJob.VerifyCopy := False;
  FJob.FollowSymlinks := False;
  FJob.ExcludeMask := '';
  ResetExcludeMasks;
  FJob.RetryLimit := 1;
  FJob.RetryLeft := 1;
  FJob.HasRememberedAction := False;
  FJob.RememberedAction := jcaOverwrite;
  FWorkerRemembered := -1;
  FWorkerErrSkipAll := False;
  FJob.PendingSrcURI := '';
  FJob.PendingDstURI := '';
  FJob.PendingIndex := 0;
  FJob.PendingBothDirs := False;
  FJob.PendingErrorMessage := '';
  FJob.Index := 0;
  FJob.ProgressDone := 0;
  FJob.ProgressTotal := 0;
  FJob.BytesDoneBase := 0;
  FJob.BytesTotal := 0;
  FJob.FilesTotal := Length(ASources);
  FJob.CurrentName := '';
  FJob.CurrentSrcPath := '';
  FJob.CurrentDstPath := '';
  FJob.Scanning := False;
  FJob.Message := '';
  FJob.Cancel := nil;
  FJob.Presentation := jpForeground;
  FJob.OriginSrcDirURI := JobOriginSrcDir(ASources);
  FJob.OriginDstDirURI := JobOriginDstDir('', ADestURIs);
  if AAutoStart then
    StartJobExecution
  else
  begin
    FJob.Phase := pjpQueued;
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
  end;
end;

function TPanelJobController.JobItemExcluded(const AName: string): Boolean;
begin
  Result := False;
  if FJob.ExcludeMask = '' then
    Exit;
  if not FExcludeMasksReady then
  begin
    FExcludeSet := TNameMaskSet.Create(SplitMasks(FJob.ExcludeMask));
    FExcludeMasksReady := True;
  end;
  Result := FExcludeSet.Matches(AName);
end;

procedure TPanelJobController.AdvanceJobAfterItem(AIndex: Integer; ACopied: Boolean);
begin
  if ACopied and (AIndex >= 0) and (AIndex <= High(FJob.Sources)) then
  begin
    // Doubling keeps a large copy from copying this list once per file.
    if FCopiedCount = Length(FCopiedSources) then
    begin
      if FCopiedCount < 8 then
        SetLength(FCopiedSources, 8)
      else
        SetLength(FCopiedSources, FCopiedCount * 2);
    end;
    FCopiedSources[FCopiedCount] := FJob.Sources[AIndex];
    Inc(FCopiedCount);
  end;
  CommitItemBytes;
  // Flush the last file of this item into FilesDone - NoteItemProgress only
  // counts on a path *transition*, so the final file of a tree (or the only
  // file of a plain-file item) never gets counted from inside a transition
  // and must be flushed here instead. A skipped item (no transfer ever
  // happened, FLastItemSrcPath still points at whatever finished earlier)
  // must not be double-counted.
  if FLastItemSrcPath <> '' then
  begin
    Inc(FJob.FilesDone);
    FLastItemSrcPath := '';
  end;
  FJob.Index := AIndex + 1;
  FJob.ProgressDone := 0;
  FJob.ProgressTotal := 0;
  FJob.FileProgressDone := 0;
  FJob.FileProgressTotal := 0;
  FJob.RetryLeft := FJob.RetryLimit;
  // Keep the progress dialog live while a run of items is being skipped
  // (excluded mask, reparse/newer skip, Skip overwrite mode) - without this,
  // the bars only redraw once an item starts transferring bytes,
  // so they look frozen during a skip streak.
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
  RunJobItem;
end;

procedure TPanelJobController.BeginItemTotals(const ASrcURI, ADstURI: string);
var
  SrcPath, DstPath: string;
begin
  SrcPath := FileUriToPath(ASrcURI);
  DstPath := FileUriToPath(ADstURI);
  if SrcPath <> '' then
    FJob.CurrentSrcPath := SrcPath
  else
    FJob.CurrentSrcPath := ASrcURI;
  if DstPath <> '' then
    FJob.CurrentDstPath := DstPath
  else
    FJob.CurrentDstPath := ADstURI;
  FJob.ProgressDone := 0;
  FJob.ProgressTotal := 0;
  FJob.FileProgressDone := 0;
  FJob.FileProgressTotal := 0;
end;

procedure TPanelJobController.CommitItemBytes;
var
  ItemBytes: Int64;
begin
  ItemBytes := FJob.ProgressTotal;
  if ItemBytes < FJob.ProgressDone then
    ItemBytes := FJob.ProgressDone;
  if ItemBytes > 0 then
  begin
    Inc(FJob.BytesDoneBase, ItemBytes);
    if FJob.BytesTotal < FJob.BytesDoneBase then
      FJob.BytesTotal := FJob.BytesDoneBase;
  end;
end;

procedure TPanelJobController.NoteItemProgress(ADone, ATotal: Int64;
  const ACurrentName: string; AItemDone: Int64 = 0; AItemTotal: Int64 = 0;
  const AItemSrcPath: string = ''; const AItemDstPath: string = '');
var
  Need: Int64;
begin
  // ATotal = -1: the VFS is still reading the tree and ACurrentName is the
  // folder it is in.
  if ATotal < 0 then
  begin
    if not FJob.Scanning then
    begin
      FJob.Scanning := True;
      FScanStartTick := PlatformTickCount64;
      FJob.ScanElapsedSec := 0;
      ScanTick;
    end;
    FJob.CurrentSrcPath := ACurrentName;
    Exit;
  end;
  FJob.Scanning := False;
  FJob.ScanElapsedSec := 0;
  // ADone/ATotal keep their original meaning unchanged: cumulative bytes for
  // the whole current top-level item (a recursive tree copy reports running
  // totals across all its files here) - this still drives the "Total" bar
  // and the Bytes counter exactly like before.
  FJob.ProgressDone := ADone;
  if ATotal > 0 then
    FJob.ProgressTotal := ATotal;
  if ACurrentName <> '' then
    FJob.CurrentName := ACurrentName;

  // AItemDone/AItemTotal/AItemSrcPath, when the VFS callback knows which
  // file it's on, describe just that one file - used for the per-file bar
  // and the live path display instead of reusing ADone/ATotal (which, for a
  // recursive folder copy, are tree-wide and made the "file" and "total"
  // bars move in lockstep when both read from the same numbers).
  if AItemSrcPath <> '' then
  begin
    FJob.FileProgressDone := AItemDone;
    FJob.FileProgressTotal := AItemTotal;
    FJob.CurrentSrcPath := AItemSrcPath;
    FJob.CurrentDstPath := AItemDstPath;
    // A different source path than the last report means the previous file
    // is done (this one's first report already carries AItemDone=AItemTotal
    // for CopyTree's post-file summary, but chunked in-flight reports for a
    // multi-buffer file keep repeating the same path, so only count on the
    // transition, plus the final flush in AdvanceJobAfterItem for the very
    // last file of an item).
    if (FLastItemSrcPath <> '') and (FLastItemSrcPath <> AItemSrcPath) then
      Inc(FJob.FilesDone);
    FLastItemSrcPath := AItemSrcPath;
  end
  else
  begin
    if FJob.Kind = pjkDelete then
    begin
      FJob.FileProgressDone := AItemDone;
      FJob.FileProgressTotal := AItemTotal;
    end
    else
    begin
      FJob.FileProgressDone := ADone;
      FJob.FileProgressTotal := ATotal;
    end;
  end;

  Need := FJob.BytesDoneBase + FJob.ProgressTotal;
  if Need > FJob.BytesTotal then
    FJob.BytesTotal := Need;
  NotifyProgressUi;
end;

procedure TPanelJobController.HandleTransferFailure(const ASrcURI, ADstURI: string;
  AIndex: Integer; AOverwrite, AAppend: Boolean; const AError: TVfsError);
begin
  if Assigned(FJob.Cancel) and FJob.Cancel.IsCancellationRequested then
  begin
    FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled', ASrcURI));
    Exit;
  end;
  if FWorkerElevate then
  begin
    // The dialog names the failed child. Retry the enclosing transfer.
    FWorkerElevate := False;
    FUseElevated := True;
    ExecuteTransfer(ASrcURI, ADstURI, AIndex, AOverwrite, AAppend);
    Exit;
  end;
  if (AError.Code = vecCancelled) then
  begin
    FinishJob(False, AError);
    Exit;
  end;
  // Only the Temporary panel knows whether it already holds this source path.
  if (AError.Code = vecAlreadyExists) and not AOverwrite and IsTmpPanelUri(ADstURI) then
    if TryContinueExistingDest(ASrcURI, ADstURI, AIndex, False, '', '') then
      Exit;
  // The remote probe could not see the name, and the copy refused to replace
  // it. That is the overwrite question, not a failed transfer.
  if (AError.Code = vecAlreadyExists) and (not AOverwrite) and
     (FJob.OverwriteMode = jomAsk) then
  begin
    PromptOverwriteAsk(ASrcURI, ADstURI, AIndex);
    Exit;
  end;
  if FJob.RetryLeft > 0 then
  begin
    Dec(FJob.RetryLeft);
    ExecuteTransfer(ASrcURI, ADstURI, AIndex, AOverwrite, AAppend);
    Exit;
  end;
  if FJob.SkipAllIOErrors then
  begin
    NoteSkippedItem(ASrcURI);
    FJob.Index := AIndex + 1;
    RunJobItem;
    Exit;
  end;
  PromptIOErrorAsk(ASrcURI, ADstURI, AIndex, AOverwrite, AAppend, AError);
end;

procedure TPanelJobController.ConfirmJob;
begin
  if FJob.Phase <> pjpConfirm then
    Exit;
  StartJobExecution;
end;

procedure TPanelJobController.QueueAfterConfirm;
begin
  if FJob.Phase <> pjpConfirm then
    Exit;
  FJob.Phase := pjpQueued;
  FJob.Cancel := nil;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

procedure TPanelJobController.ApplyThrottle;
var
  Throttle: IJobThrottle;
begin
  if Assigned(FJob.Cancel) and Supports(FJob.Cancel, IJobThrottle, Throttle) then
  begin
    Throttle.SetPaused(FJob.Paused);
    Throttle.SetLimitKBps(FJob.SpeedLimitKB);
  end;
end;

procedure TPanelJobController.SetPaused(AValue: Boolean);
begin
  if FJob.Paused = AValue then
    Exit;
  FJob.Paused := AValue;
  ApplyThrottle;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

procedure TPanelJobController.SetSpeedLimit(AKBps: Integer);
begin
  if AKBps < 0 then
    AKBps := 0;
  FJob.SpeedLimitKB := AKBps;
  ApplyThrottle;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

procedure TPanelJobController.StartIfQueued;
begin
  if FJob.Phase <> pjpQueued then
    Exit;
  StartJobExecution;
end;

procedure TPanelJobController.BindIdentity(AId: Integer);
begin
  FJob.Id := AId;
end;

procedure TPanelJobController.BackgroundJob;
var
  WasForeground: Boolean;
begin
  if not (FJob.Phase in [pjpRunning, pjpError, pjpQueued]) then
    Exit;
  if FJob.Presentation = jpBackground then
    Exit;
  WasForeground := FJob.Presentation = jpForeground;
  FJob.Presentation := jpBackground;
  FWatchTick := PlatformTickCount64;
  // Foreground execution pauses dir-watches. Leaving the progress dialog
  // must re-list both panels so the user sees files already copied and
  // LoadSide -> SyncDirWatches arms watches again for the rest of the job.
  if WasForeground and Assigned(FOnReloadPanels) then
    FOnReloadPanels(FJob.OriginSrcDirURI, FJob.OriginDstDirURI);
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

procedure TPanelJobController.ForegroundJob;
begin
  if not (FJob.Phase in [pjpRunning, pjpError, pjpQueued]) then
    Exit;
  if FJob.Presentation = jpForeground then
    Exit;
  FJob.Presentation := jpForeground;
  if Assigned(FOnBeforeExecute) then
    FOnBeforeExecute;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

function TPanelJobController.IsForegroundRunning: Boolean;
begin
  Result := (FJob.Phase = pjpRunning) and (FJob.Presentation = jpForeground);
end;

procedure TPanelJobController.RequestCancel;
begin
  if Assigned(FJob.Cancel) then
    FJob.Cancel.Cancel;
  AbortConflictWait;
  // The Shell cannot be interrupted while it prepares a big tree, so waiting
  // for it would keep the job (and its dialog) alive for minutes and block a
  // new delete of the same folder. The job ends now; the Shell is told to leave
  // the item in place as soon as it reports back (see uFileRecycleBin).
  if (FJob.Phase = pjpRunning) and (FJob.Kind = pjkDelete) and
     FJob.DeleteToRecycleBin and not FUseElevated then
    FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled',
      FJob.CurrentSrcPath));
end;

procedure TPanelJobController.StartJobExecution;
var
  CapSources: TArray<string>;
  CountFolders, LinkAsItem: Boolean;
  Life: IJobLife;
  Token: TJobCancelToken;
  EstimateToken: IJobCancelToken;
begin
  Life := FLife;
  if Assigned(FOnBeforeExecute) then
    FOnBeforeExecute;
  Token := TJobCancelToken.Create;
  Token.VerifyCopy := FJob.VerifyCopy;
  // Skip mode must leave existing files alone without asking.
  if FJob.OverwriteMode = jomAsk then
    Token.ConflictResolver := MakeConflictResolver();
  FWorkerElevate := False;
  if FJob.Kind in [pjkCopy, pjkMove, pjkDelete] then
    Token.ErrorResolver := MakeErrorResolver();
  FJob.Cancel := Token;
  ApplyThrottle;
  FUseElevated := False;
  FJob.Phase := pjpRunning;
  FWatchTick := PlatformTickCount64;
  FJobStartTick := FWatchTick;
  FJob.ElapsedMs := 0;
  FJob.TotalsReady := False;
  FJob.DeletedItemsBase := 0;
  FJob.DeletedBytesBase := 0;
  FJob.Scanning := False;
  if FJob.Kind in [pjkCopy, pjkMove, pjkDelete] then
    ScanTick;
  FJob.Index := 0;
  FJob.BytesDoneBase := 0;
  FJob.FilesDone := 0;
  FJob.FilesSkipped := 0;
  FLastItemSrcPath := '';
  SetLength(FCopiedSources, 0);
  FCopiedCount := 0;
  if FJob.FilesTotal < 1 then
    FJob.FilesTotal := Length(FJob.Sources);
  if Assigned(FOnInvalidate) then
    FOnInvalidate;

  // Async size estimate for Total bytes (copy/move/pack/unpack of file://).
  // Also counts real files recursively so "Files: N / Total" reflects files
  // inside a folder being copied, not just the number of selected top-level
  // items (which would stay e.g. "1/1" for the whole duration of a single
  // folder copy). Delete reports every removed file and folder, so it counts
  // folders too and leaves the bytes alone.
  if FJob.Kind in [pjkCopy, pjkMove, pjkPack, pjkUnpack, pjkDelete] then
  begin
    CapSources := Copy(FJob.Sources);
    EstimateToken := FJob.Cancel;
    CountFolders := FJob.Kind = pjkDelete;
    LinkAsItem := (FJob.Kind in [pjkCopy, pjkMove]) and not FJob.FollowSymlinks;
    TThread.CreateAnonymousThread(
      procedure
      var
        I, FileCount, SubCount: Integer;
        Total: Int64;
      begin
        Total := 0;
        FileCount := 0;
        for I := 0 to High(CapSources) do
        begin
          if JobCancelRequested(EstimateToken) then
            Exit;
          Inc(Total, EstimateLocalUriBytes(CapSources[I], SubCount, CountFolders,
            LinkAsItem));
          Inc(FileCount, SubCount);
          // The selected folder itself is deleted too.
          if CountFolders and DirectoryExists(FileUriToPath(CapSources[I])) then
            Inc(FileCount);
        end;
        TThread.Queue(nil,
          procedure
          begin
            if not Life.Alive or (FJob.Cancel <> EstimateToken) or
               (FJob.Phase in [pjpNone, pjpError]) then
              Exit;
            FJob.TotalsReady := FileCount > 0;
            if not CountFolders and (Total > FJob.BytesTotal) then
              FJob.BytesTotal := Total;
            if FileCount > FJob.FilesTotal then
              FJob.FilesTotal := FileCount;
            NotifyProgressUi;
          end);
      end).Start;
  end;

  // Defer item work so F5/Enter can close the confirm dialog and repaint
  // before sync FS probes (Exists/GetFileAttributes) or a skip-storm run.
  TThread.ForceQueue(nil,
    procedure
    begin
      if not Life.Alive then
        Exit;
      if FJob.Phase <> pjpRunning then
        Exit;
      RunJobItem;
    end);
end;

// Refresh the clock even when the worker is waiting for I/O.
function TPanelJobController.SourceMark(const AURI: string): TSourceMark;
begin
  if (FJob.Presentation <> jpBackground) or not (FJob.Kind in [pjkMove, pjkDelete]) then
    Exit(smNone);
  if FSourceIndex = nil then
    FSourceIndex := TJobSourceIndex.Create(FJob.Sources);
  Result := FSourceIndex.Mark(FJob, AURI);
end;

procedure TPanelJobController.QueueSourceRefresh;
var
  Life: IJobLife;
  Token: IJobCancelToken;
begin
  if FRefreshQueued or not Assigned(FOnSourceRefresh) or (FJob.Index = 0) or
     (FJob.Presentation <> jpBackground) or not (FJob.Kind in [pjkDelete, pjkMove]) then
    Exit;
  FRefreshQueued := True;
  Life := FLife;
  Token := FJob.Cancel;
  TThread.ForceQueue(nil,
    procedure
    begin
      if not Life.Alive then Exit;
      FRefreshQueued := False;
      if (FJob.Cancel = Token) and (FJob.Presentation = jpBackground) and
         ((FJob.Phase = pjpRunning) or JobIsAskPhase(FJob.Phase)) then
        FOnSourceRefresh(FJob.OriginSrcDirURI);
    end, 400);
end;

procedure TPanelJobController.ScanTick;
var
  Life: IJobLife;
begin
  if FScanTickQueued then
    Exit;
  FScanTickQueued := True;
  Life := FLife;
  TThread.ForceQueue(nil,
    procedure
    begin
      if not Life.Alive then
        Exit;
      FScanTickQueued := False;
      if not Assigned(FJob.Cancel) or
         not (FJob.Scanning or (FJob.Kind in [pjkCopy, pjkMove, pjkDelete])) then
        Exit;
      if FJob.Scanning then
        FJob.ScanElapsedSec := Integer((PlatformTickCount64 - FScanStartTick) div 1000);
      if FJob.Phase = pjpRunning then
        NotifyProgressUi;
      ScanTick;
    end, 1000);
end;

procedure TPanelJobController.NotifyProgressUi;
const
  cMinInvalidateMs = 50; // ~20 Hz full Recompose while a transfer runs
var
  Life: IJobLife;
begin
  Life := FLife;
  FJob.ElapsedMs := PlatformTickCount64 - FJobStartTick;
  FJob.FilesSkipped := JobSkippedCount(FJob.Cancel);
  FProgressInvalidateDirty := True;
  if (PlatformTickCount64 - FLastProgressInvalidateTick) >= cMinInvalidateMs then
  begin
    FProgressInvalidateDirty := False;
    FLastProgressInvalidateTick := PlatformTickCount64;
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
    Exit;
  end;
  if FProgressInvalidateQueued then
    Exit;
  FProgressInvalidateQueued := True;
  TThread.ForceQueue(nil,
    procedure
    begin
      if not Life.Alive then
        Exit;
      FProgressInvalidateQueued := False;
      if not FProgressInvalidateDirty then
        Exit;
      if FJob.Phase <> pjpRunning then
        Exit;
      FProgressInvalidateDirty := False;
      FLastProgressInvalidateTick := PlatformTickCount64;
      if Assigned(FOnInvalidate) then
        FOnInvalidate;
    end, cMinInvalidateMs);
end;

procedure TPanelJobController.StartTransferInvalidate(const ASrcURI, ADstURI: string;
  AIndex: Integer; AOverwrite, AAppend: Boolean);
begin
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
  ExecuteTransfer(ASrcURI, ADstURI, AIndex, AOverwrite, AAppend);
end;

function TPanelJobController.TryContinueDirMerge(const ASrcURI, ADstURI: string;
  AIndex: Integer; AIsDirMerge: Boolean): Boolean;
begin
  // Folder onto an existing folder is a merge, never a real conflict - the
  // actual overwrite/skip decisions happen one level down, per file, inside
  // CopyTree. Skip/Overwrite mode is handled unconditionally right here. Ask
  // mode starts the merge without a folder-level question: the job's conflict
  // resolver asks for each file that really exists at the destination, so a
  // folder copied again over itself prompts only about files, never about the
  // folder. Treating a pre-existing folder as an ordinary conflict would
  // silently drop everything missing at the destination under a folder-level
  // "Skip". The elevated helper has no resolver and keeps the folder prompt.
  Result := False;
  if not AIsDirMerge then
    Exit;
  if FJob.OverwriteMode <> jomAsk then
  begin
    StartTransferInvalidate(ASrcURI, ADstURI, AIndex,
      FJob.OverwriteMode = jomOverwrite, False);
    Exit(True);
  end;
  // A remembered rule is applied per file by the conflict resolver, like Ask.
  if FJob.HasRememberedAction and not ConflictActionIsRule(FJob.RememberedAction) then
  begin
    StartTransferInvalidate(ASrcURI, ADstURI, AIndex,
      FJob.RememberedAction <> jcaSkip, FJob.RememberedAction = jcaAppend);
    Exit(True);
  end;
  if not FUseElevated then
  begin
    StartTransferInvalidate(ASrcURI, ADstURI, AIndex, False, False);
    Exit(True);
  end;
end;

function TPanelJobController.TryContinueExistingDest(const ASrcURI, ADstURI: string;
  AIndex: Integer; AIsDirMerge: Boolean; const ANewLine,
  AExistingLine: string): Boolean;
begin
  Result := False;
  if FJob.OverwriteMode = jomSkip then
  begin
    if not AIsDirMerge then
      NoteSkippedFile;
    AdvanceJobAfterItem(AIndex);
    Exit(True);
  end;
  if FJob.OverwriteMode <> jomAsk then
    Exit;
  Result := True;
  if TryApplyRememberedRule(ASrcURI, ADstURI, AIndex) then
    Exit;
  if FJob.HasRememberedAction and not ConflictActionIsRule(FJob.RememberedAction) then
  begin
    case FJob.RememberedAction of
      jcaSkip:
        begin
          if not AIsDirMerge then
            NoteSkippedFile;
          AdvanceJobAfterItem(AIndex);
        end;
      jcaAppend:
        StartTransferInvalidate(ASrcURI, ADstURI, AIndex, True, True);
    else
      StartTransferInvalidate(ASrcURI, ADstURI, AIndex, True, False);
    end;
    Exit;
  end;
  // Fresh Ask prompt: IsDirMerge means "folder conflict, no remembered
  // answer yet" - tell ResolveOverwriteAsk so its Skip branch merges
  // instead of abandoning.
  FJob.PendingBothDirs := AIsDirMerge;
  PromptOverwriteAsk(ASrcURI, ADstURI, AIndex, ANewLine, AExistingLine);
end;

procedure TPanelJobController.ContinueJobItemAfterProbe(const ASrcURI, ADstURI: string;
  AIndex: Integer; AKind: TPanelJobKind; ASrcIsLink, ASkipNewer,
  ADestExists: Boolean; ABothDirs: Boolean; ADestUnconfirmed: Boolean;
  const ANewLine, AExistingLine: string);
var
  IsDirMerge: Boolean;
  AllowOverwrite: Boolean;
begin
  if not FLife.Alive then
    Exit;
  if FJob.Phase <> pjpRunning then
    Exit;
  if FJob.Index <> AIndex then
    Exit;
  // Esc during the remote exists probe: that wait only noticed the cancel.
  // Starting the copy here would replace the file or ask about it anyway.
  if JobCancelRequested(FJob.Cancel) then
  begin
    FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled', ASrcURI));
    Exit;
  end;

  FJob.CurrentIsLink := ASrcIsLink;
  if ASkipNewer then
  begin
    NoteSkippedFile;
    AdvanceJobAfterItem(AIndex);
    Exit;
  end;

  IsDirMerge := ADestExists and ABothDirs;
  if TryContinueDirMerge(ASrcURI, ADstURI, AIndex, IsDirMerge) then
    Exit;
  if ADestExists and
     TryContinueExistingDest(ASrcURI, ADstURI, AIndex, IsDirMerge, ANewLine,
       AExistingLine) then
    Exit;

  // Ask mode replaces only after the question. A remote name that could not
  // be checked is copied without that permission, so an existing file comes
  // back as "already exists" and the question is shown then.
  AllowOverwrite := FJob.OverwriteMode <> jomSkip;
  if (ADestUnconfirmed or IsTmpPanelUri(ADstURI)) and (FJob.OverwriteMode = jomAsk) then
    AllowOverwrite := False;
  StartTransferInvalidate(ASrcURI, ADstURI, AIndex, AllowOverwrite, False);
end;

procedure TPanelJobController.ContinueFindAction;
var
  Action: TProc;
begin
  Action := FFindContinue;
  FFindContinue := nil;
  if Assigned(Action) then
    Action();
end;

procedure TPanelJobController.CheckFindSource(AIndex: Integer; ARefresh: Boolean);
var
  Life: IJobLife;
  Token: IJobCancelToken;
  Saved: TFindHit;
  Source: string;
begin
  Life := FLife;
  Token := FJob.Cancel;
  Saved := FFindSources[AIndex];
  Source := FJob.Sources[AIndex];
  TThread.CreateAnonymousThread(
    procedure
    var
      Fresh: TFindHit;
      Status: TFindHitState;
    begin
      try
        Status := ReadFindHit(Saved.Path, Fresh);
        if Status = fhsSame then
          Status := CompareFindHits(Saved, Fresh);
      except
        Fresh := Default(TFindHit);
        Status := fhsUnknown;
      end;
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive or (FJob.Phase <> pjpRunning) or
             (FJob.Index <> AIndex) or (FJob.Cancel <> Token) then
            Exit;
          if JobCancelRequested(Token) then
          begin
            FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled', Source));
            Exit;
          end;
          if ARefresh then
          begin
            RefreshFindSnapshot(FFindUri, Saved, Fresh);
            if Assigned(FOnReloadPanels) then
              FOnReloadPanels(Saved.Path, '');
            NoteSkippedItem(Source);
            AdvanceJobAfterItem(AIndex);
            Exit;
          end;
          if Status = fhsSame then
          begin
            ContinueFindAction;
            Exit;
          end;
          FJob.Phase := pjpIOErrorAsk;
          FJob.AskFindChange := True;
          FJob.AskOfferElevate := False;
          FJob.AskPath := Saved.Path;
          if FJob.AskPath = '' then
            FJob.AskPath := Source;
          case Status of
            fhsChanged: FJob.AskHeadline := T('ui.find.changed', 'The item has changed since the search');
            fhsMissing: FJob.AskHeadline := T('ui.find.missing', 'The item is missing or inaccessible');
          else
            FJob.AskHeadline := T('ui.find.unknown', 'Cannot verify the search result');
          end;
          FJob.AskErrorLine := T('ui.find.decision', 'Refresh skips this item. Proceed uses the current item at this path.');
          if Assigned(FOnIOErrorAsk) then
            FOnIOErrorAsk(FJob.AskHeadline, FJob.AskPath, FJob.AskErrorLine)
          else
            FinishJob(False, TVfsError.Make(vecCancelled, FJob.AskHeadline, Source));
          if Assigned(FOnInvalidate) then
            FOnInvalidate;
        end);
    end).Start;
end;

procedure TPanelJobController.RunJobItem;
var
  SrcURI, DstURI, Name: string;
  Kind: TPanelJobKind;
  Idx: Integer;
  CapSrc, CapDst: string;
  CapIdx: Integer;
  CapKind: TPanelJobKind;
  CapFollow, CapOnlyNewer, CapOverwriteAsk: Boolean;
  Life: IJobLife;
begin
  if not FLife.Alive then
    Exit;
  if FJob.Phase <> pjpRunning then
    Exit;
  if (FJob.Index < 0) or (FJob.Index > High(FJob.Sources)) then
  begin
    FinishJob(True, TVfsError.Ok);
    Exit;
  end;

  QueueSourceRefresh;
  SrcURI := FJob.Sources[FJob.Index];
  Name := FileUriTitle(SrcURI);
  if (Name <> '') and (Name[Length(Name)] = '/') then
    Delete(Name, Length(Name), 1);
  FJob.CurrentName := Name;
  Kind := FJob.Kind;
  Idx := FJob.Index;
  FJob.RetryLeft := FJob.RetryLimit;

  if Kind = pjkDelete then
  begin
    BeginItemTotals(SrcURI, '');
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
    ExecuteDeleteItem(SrcURI, Idx,
      (not FJob.DeleteToRecycleBin) or HasArchiveChain(SrcURI));
    Exit;
  end;

  if JobItemExcluded(Name) then
  begin
    AdvanceJobAfterItem(Idx);
    Exit;
  end;

  if Kind = pjkPack then
  begin
    if IsSevenZipUri(FJob.DestDirURI) then
      DstURI := JoinVfsUri(FJob.DestDirURI, Name)
    else if IsSevenZipArchivePath(FileUriToPath(FJob.DestDirURI)) then
      DstURI := JoinVfsUri(PathToSevenZipRootUri(FileUriToPath(FJob.DestDirURI)), Name)
    else
      DstURI := JoinVfsUri(EnsureArchiveRootUri(FJob.DestDirURI), Name);
  end
  else if Kind = pjkUnpack then
  begin
    if not ResolveUnpackSource(FJob.Sources[Idx], SrcURI, Name) then
    begin
      FinishJob(False, TVfsError.Make(vecInvalidURI, cUnpackSourceError, FJob.Sources[Idx]));
      Exit;
    end;
    DstURI := JoinFileUri(FJob.DestDirURI, Name);
  end
  else if (Length(FJob.DestURIs) = Length(FJob.Sources)) and
    (Idx >= 0) and (Idx <= High(FJob.DestURIs)) then
    DstURI := FJob.DestURIs[Idx]
  else
    DstURI := JoinFileUri(FJob.DestDirURI, Name);

  // Pack/Unpack: no local FS probes - start transfer on UI thread.
  if not (Kind in [pjkCopy, pjkMove]) then
  begin
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
    ExecuteTransfer(SrcURI, DstURI, Idx, FJob.OverwriteMode <> jomSkip, False);
    Exit;
  end;

  // Copy/Move: Exists/GetFileAttributes/mtime can block on network/OneDrive -
  // keep the progress popup responsive by probing off the UI thread.
  CapSrc := SrcURI;
  CapDst := DstURI;
  CapIdx := Idx;
  CapKind := Kind;
  CapFollow := FJob.FollowSymlinks;
  CapOnlyNewer := FJob.OnlyNewer;
  CapOverwriteAsk := (FJob.OverwriteMode = jomAsk) and not FJob.HasRememberedAction;
  Life := FLife;
  TThread.CreateAnonymousThread(
    procedure
    begin
      if not Life.Alive then
        Exit;
      ProbeJobItemAsync(CapSrc, CapDst, CapIdx, CapKind, CapFollow, CapOnlyNewer,
        CapOverwriteAsk, Life);
    end).Start;
end;

// Runs off the UI thread (called from the anonymous thread started by
// RunJobItem): Exists/GetFileAttributes/mtime can block on network/OneDrive
// sources, so all pre-transfer probing happens here before hopping back.
// A symbolic link or junction is transferred as a link (recreated at the
// destination) unless the job copies link contents. Only local sources and
// destinations qualify, and not in elevated mode: the helper process copies
// contents.
function TPanelJobController.ProbeLinkSource(AKind: TPanelJobKind;
  AFollowSymlinks: Boolean; const ASrcURI, ADstURI, ASrcPath, ADstPath: string): Boolean;
begin
  Result := (AKind in [pjkCopy, pjkMove]) and (not AFollowSymlinks) and
    (not FUseElevated) and (ASrcPath <> '') and (ADstPath <> '') and
    (not HasArchiveChain(ASrcURI)) and (not HasArchiveChain(ADstURI)) and
    IsRecreatableLink(ASrcPath);
end;

function TPanelJobController.ProbeSkipNewer(AOnlyNewer, ASrcIsLink: Boolean;
  const ASrcURI, ADstURI, ASrcPath, ADstPath: string): Boolean;
begin
  Result := False;
  if (not AOnlyNewer) or ASrcIsLink or HasArchiveChain(ASrcURI) or
     HasArchiveChain(ADstURI) then
    Exit;
  if (ASrcPath <> '') and (ADstPath <> '') and TFile.Exists(WinApiPath(ASrcPath)) and
     (not TDirectory.Exists(WinApiPath(ASrcPath))) and TFile.Exists(WinApiPath(ADstPath)) then
    Result := CompareFileTimes(TFile.GetLastWriteTimeUtc(ASrcPath),
      TFile.GetLastWriteTimeUtc(ADstPath)) <= 0;
end;

// A destination that is not a local path (a plugin folder, SFTP). The local
// probe cannot see it, so without this the copy starts as if the name were
// free and the program replaces whatever is already there.
type
  TRemoteDest = (rdAbsent, rdPresent, rdUnknown);

  IRemoteDestWait = interface
    procedure Finish(AExists, AIsDir: Boolean; const AErr: TVfsError);
    function WaitFor(AMs: Cardinal): Boolean;
    function Exists: Boolean;
    function IsDir: Boolean;
    function Error: TVfsError;
    function Signaled: Boolean;
  end;

  TRemoteDestWait = class(TInterfacedObject, IRemoteDestWait)
  private
    FEvent: TEvent;
    FExists: Boolean;
    FIsDir: Boolean;
    FErr: TVfsError;
    FSignaled: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Finish(AExists, AIsDir: Boolean; const AErr: TVfsError);
    function WaitFor(AMs: Cardinal): Boolean;
    function Exists: Boolean;
    function IsDir: Boolean;
    function Error: TVfsError;
    function Signaled: Boolean;
  end;

constructor TRemoteDestWait.Create;
begin
  inherited Create;
  FEvent := TEvent.Create(nil, True, False, '');
  FErr := TVfsError.Ok;
end;

destructor TRemoteDestWait.Destroy;
begin
  FEvent.Free;
  inherited;
end;

procedure TRemoteDestWait.Finish(AExists, AIsDir: Boolean; const AErr: TVfsError);
begin
  if FSignaled then
    Exit;
  FExists := AExists;
  FIsDir := AIsDir;
  FErr := AErr;
  FSignaled := True;
  FEvent.SetEvent;
end;

function TRemoteDestWait.WaitFor(AMs: Cardinal): Boolean;
begin
  Result := FEvent.WaitFor(AMs) = wrSignaled;
end;

function TRemoteDestWait.Exists: Boolean;
begin
  Result := FExists;
end;

function TRemoteDestWait.IsDir: Boolean;
begin
  Result := FIsDir;
end;

function TRemoteDestWait.Error: TVfsError;
begin
  Result := FErr;
end;

function TRemoteDestWait.Signaled: Boolean;
begin
  Result := FSignaled;
end;

// rdUnknown when the probe did not answer: the copy must not assume the name
// is free. A late answer is harmless; the wait object stays alive with the
// callback.
function ProbeRemoteDest(const AVfs: IVirtualFileSystem; const AURI: string;
  const ACancel: IJobCancelToken): TRemoteDest;
const
  cSliceMs = 500;
  cSlices = 60;
var
  Wait: IRemoteDestWait;
  Slice: Integer;
begin
  Result := rdUnknown;
  if not Assigned(AVfs) or (AURI = '') then
    Exit;
  Wait := TRemoteDestWait.Create;
  AVfs.ExistsAsync(AURI, ACancel,
    procedure(const AExists, AIsDir: Boolean; const AErr: TVfsError)
    begin
      Wait.Finish(AExists, AIsDir, AErr);
    end);
  for Slice := 1 to cSlices do
  begin
    if JobCancelRequested(ACancel) then
      Exit;
    if Wait.WaitFor(cSliceMs) then
      Break;
  end;
  if not Wait.Signaled or (Wait.Error.Code <> vecOk) then
    Exit;
  if Wait.Exists then
    Result := rdPresent
  else
    Result := rdAbsent;
end;

// Probed here, off the UI thread: TDirectory.Exists on a network source
// (P:\) can block for a while.
procedure TPanelJobController.ProbeDestOverlap(ASrcIsLink, ASkipNewer: Boolean;
  const ASrcURI, ADstURI, ASrcPath, ADstPath: string;
  out ADestExists, ABothDirs: Boolean);
begin
  ADestExists := False;
  ABothDirs := False;
  if ASkipNewer or HasArchiveChain(ADstURI) or (ADstPath = '') then
    Exit;
  ADestExists := TFile.Exists(WinApiPath(ADstPath)) or TDirectory.Exists(WinApiPath(ADstPath));
  // A link replaces whatever sits at the destination; it never merges.
  ABothDirs := ADestExists and (not ASrcIsLink) and (ASrcPath <> '') and
    TDirectory.Exists(WinApiPath(ASrcPath)) and TDirectory.Exists(WinApiPath(ADstPath)) and
    (not HasArchiveChain(ASrcURI));
end;

procedure TPanelJobController.ProbeJobItemAsync(const ASrcURI, ADstURI: string;
  AIndex: Integer; AKind: TPanelJobKind; AFollowSymlinks, AOnlyNewer,
  AOverwriteAsk: Boolean; const ALife: IJobLife);
var
  SrcIsLink, SkipNewer, DestExists, BothDirs, DestUnconfirmed: Boolean;
  SrcPath, DstPath, NewLine, ExistingLine: string;
  Remote: TRemoteDest;
begin
  SrcIsLink := False;
  SkipNewer := False;
  DestExists := False;
  BothDirs := False;
  DestUnconfirmed := False;
  NewLine := '';
  ExistingLine := '';
  try
    SrcPath := FileUriToPath(ASrcURI);
    DstPath := FileUriToPath(ADstURI);
    SrcIsLink := ProbeLinkSource(AKind, AFollowSymlinks, ASrcURI, ADstURI, SrcPath, DstPath);
    SkipNewer := ProbeSkipNewer(AOnlyNewer, SrcIsLink, ASrcURI, ADstURI, SrcPath, DstPath);
    ProbeDestOverlap(SrcIsLink, SkipNewer, ASrcURI, ADstURI, SrcPath, DstPath,
      DestExists, BothDirs);
    // A plugin or SFTP destination has no local path, so the probe above
    // reports it as absent and the copy would replace an existing name.
    // The Temporary panel adds references. Its destination is always the panel root.
    if (not DestExists) and (DstPath = '') and (not HasArchiveChain(ADstURI)) and
       not IsTmpPanelUri(ADstURI) then
    begin
      Remote := ProbeRemoteDest(FVfs, ADstURI, FJob.Cancel);
      if Remote = rdPresent then
        DestExists := True
      else if Remote = rdUnknown then
        DestUnconfirmed := True;
    end;
    if DestExists and AOverwriteAsk and (DstPath <> '') then
    begin
      NewLine := FormatConflictFileLine('New', SrcPath);
      ExistingLine := FormatConflictFileLine('Existing', DstPath);
    end;
  except
    // Treat probe failures as "no skip / dest unknown" - transfer will report.
    DestUnconfirmed := (DstPath = '') and (not HasArchiveChain(ADstURI));
  end;
  TThread.Queue(nil,
    procedure
    begin
      if not ALife.Alive then
        Exit;
      ContinueJobItemAfterProbe(ASrcURI, ADstURI, AIndex, AKind,
        SrcIsLink, SkipNewer, DestExists, BothDirs, DestUnconfirmed,
        NewLine, ExistingLine);
    end);
end;

function TPanelJobController.FormatConflictFileLine(const ALabel, APath: string): string;
var
  Sz: Int64;
  Dt: TDateTime;
begin
  Sz := 0;
  Dt := 0;
  try
    if TFile.Exists(WinApiPath(APath)) then
    begin
      Sz := TFile.GetSize(WinApiPath(APath));
      Dt := TFile.GetLastWriteTime(WinApiPath(APath));
    end
    else if TDirectory.Exists(WinApiPath(APath)) then
      Dt := TDirectory.GetLastWriteTime(WinApiPath(APath));
  except
  end;
  if Dt > 0 then
    Result := Format('%-9s %10d  %s', [ALabel, Sz, FormatDateTime('dd.mm.yyyy hh:nn:ss', Dt)])
  else
    Result := Format('%-9s %10d', [ALabel, Sz]);
end;

procedure TPanelJobController.PromptOverwriteAsk(const ASrcURI, ADstURI: string;
  AIndex: Integer; const ANewLine, AExistingLine: string);
var
  SrcPath, DstPath, NewLine, ExistingLine: string;
begin
  FJob.Phase := pjpOverwriteAsk;
  FJob.PendingSrcURI := ASrcURI;
  FJob.PendingDstURI := ADstURI;
  FJob.PendingIndex := AIndex;
  SrcPath := FileUriToPath(ASrcURI);
  DstPath := FileUriToPath(ADstURI);
  NewLine := ANewLine;
  ExistingLine := AExistingLine;
  if IsTmpPanelUri(ADstURI) then
    DstPath := SrcPath
  else if NewLine = '' then
  begin
    if SrcPath <> '' then
      NewLine := FormatConflictFileLine('New', SrcPath)
    else
      NewLine := 'New      ' + VfsUriTitle(ASrcURI);
  end;
  if (ExistingLine = '') and not IsTmpPanelUri(ADstURI) then
  begin
    if DstPath <> '' then
      ExistingLine := FormatConflictFileLine('Existing', DstPath)
    else
      ExistingLine := 'Existing ' + VfsUriTitle(ADstURI);
  end;
  // The dialog names the destination. A remote URI has no local path.
  if DstPath = '' then
    DstPath := ADstURI;
  FJob.AskPath := DstPath;
  FJob.AskNewLine := NewLine;
  FJob.AskExistingLine := ExistingLine;
  FJob.AskHeadline := '';
  FJob.AskQuestion := '';
  FJob.AskErrorLine := '';
  FJob.AskOfferPermanent := False;
  if Assigned(FOnOverwriteAsk) then
    FOnOverwriteAsk(DstPath, NewLine, ExistingLine);
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

function TPanelJobController.FormatJobErrorLine(const AError: TVfsError): string;
begin
  Result := Trim(AError.Message);
  if Result = '' then
    case AError.Code of
      vecAccessDenied:
        Result := PlatformAccessDeniedText;
      vecNotFound:
        Result := 'Path not found';
      vecCancelled:
        Result := 'Cancelled';
    else
      Result := 'Operation failed';
    end
  else if AError.Code = vecAccessDenied then
  begin
    if Pos('Access denied', Result) = 1 then
      Result := PlatformAccessDeniedText;
  end;
end;

procedure TPanelJobController.PromptDeleteAsk(const ASrcURI: string;
  const AError: TVfsError; AOfferPermanent: Boolean);
var
  Path, Headline, Question, ErrLine: string;
  IsDir: Boolean;
begin
  FJob.Phase := pjpDeleteAsk;
  FJob.PendingSrcURI := ASrcURI;
  FJob.PendingIndex := FJob.Index;
  FJob.PendingErrorMessage := AError.Message;
  Path := JobErrorDisplayPath(AError, ASrcURI);
  IsDir := (Path <> '') and TDirectory.Exists(WinApiPath(Path));
  if AOfferPermanent then
  begin
    if IsDir then
      Headline := T('ui.deleteError.recycleFolder', 'Cannot move folder to the Recycle Bin')
    else
      Headline := T('ui.deleteError.recycleFile', 'Cannot move file to the Recycle Bin');
    Question := T('ui.deleteError.permanentQuestion', 'Try to delete it permanently?');
  end
  else
  begin
    if IsDir then
      Headline := T('ui.deleteError.folder', 'Cannot delete folder')
    else
      Headline := T('ui.deleteError.file', 'Cannot delete file');
    Question := T('ui.deleteError.retryQuestion', 'Retry permanent delete?');
  end;
  ErrLine := FormatJobErrorLine(AError);
  FJob.AskPath := Path;
  FJob.AskHeadline := Headline;
  FJob.AskQuestion := Question;
  FJob.AskErrorLine := ErrLine;
  FJob.AskOfferPermanent := AOfferPermanent;
  FJob.AskOfferElevate := CanOfferElevate(AError, FJob.Index);
  FJob.AskNewLine := '';
  FJob.AskExistingLine := '';
  if Assigned(FOnDeleteAsk) then
    FOnDeleteAsk(Path, Headline, Question, ErrLine, AOfferPermanent)
  else
  begin
    FinishJob(False, AError);
    Exit;
  end;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

procedure TPanelJobController.PromptIOErrorAsk(const ASrcURI, ADstURI: string;
  AIndex: Integer; AOverwrite, AAppend: Boolean; const AError: TVfsError);
var
  Path, Headline, ErrLine: string;
begin
  FJob.Phase := pjpIOErrorAsk;
  FJob.PendingSrcURI := ASrcURI;
  FJob.PendingDstURI := ADstURI;
  FJob.PendingIndex := AIndex;
  FJob.PendingTransferOverwrite := AOverwrite;
  FJob.PendingTransferAppend := AAppend;
  FJob.PendingErrorMessage := AError.Message;
  // AError.URI names the file that failed (a recursive tree copy
  // means this is rarely the top-level ASrcURI) - show that one, falling
  // back to ASrcURI only if the VFS layer left it blank.
  Path := JobErrorDisplayPath(AError, ASrcURI);
  case FJob.Kind of
    pjkMove: Headline := 'Move failed';
    pjkPack: Headline := 'Pack failed';
    pjkUnpack: Headline := 'Unpack failed';
  else
    Headline := 'Copy failed';
  end;
  ErrLine := FormatJobErrorLine(AError);
  FJob.AskPath := Path;
  FJob.AskHeadline := Headline;
  FJob.AskErrorLine := ErrLine;
  FJob.AskQuestion := '';
  FJob.AskNewLine := '';
  FJob.AskExistingLine := '';
  FJob.AskOfferPermanent := False;
  FJob.AskOfferElevate := CanOfferElevate(AError, AIndex);
  if Assigned(FOnIOErrorAsk) then
    FOnIOErrorAsk(Headline, Path, ErrLine)
  else
  begin
    FinishJob(False, AError);
    Exit;
  end;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

procedure TPanelJobController.ExecuteDeleteItem(const ASrcURI: string;
  AIndex: Integer; APermanent: Boolean);
var
  Source: string;
begin
  if (AIndex < 0) or (AIndex >= Length(FFindSources)) then
  begin
    DeleteVerified(ASrcURI, AIndex, APermanent);
    Exit;
  end;
  Source := ASrcURI;
  FJob.Phase := pjpRunning;
  FFindContinue :=
    procedure
    begin
      DeleteVerified(Source, AIndex, APermanent);
    end;
  CheckFindSource(AIndex, False);
end;

procedure TPanelJobController.DeleteVerified(const ASrcURI: string;
  AIndex: Integer; APermanent: Boolean);
var
  DelMode: TVfsDeleteMode;
  Cancel: IJobCancelToken;
  SrcURI: string;
  Idx: Integer;
  Life: IJobLife;
begin
  Life := FLife;
  SrcURI := ASrcURI;
  Idx := AIndex;
  Cancel := FJob.Cancel;
  FJob.Recycling := not APermanent;
  if APermanent then
    DelMode := vdmPermanent
  else
    DelMode := vdmRecycleBin;

  ActiveVfs.DeleteAsync(SrcURI, DelMode, Cancel,
    procedure(const ADone, ATotal: Int64; const ACurrentName: string;
      const AItemDone, AItemTotal: Int64; const AItemSrcPath, AItemDstPath: string)
    begin
      if not Life.Alive or (FJob.Phase <> pjpRunning) then
        Exit;
      NoteItemProgress(ADone, ATotal, ACurrentName, AItemDone, AItemTotal,
        AItemSrcPath, AItemDstPath);
    end,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      if not Life.Alive then
        Exit;
      if FJob.Phase <> pjpRunning then
      begin
        if ASuccess and Assigned(FOnReloadPanels) then
          FOnReloadPanels(FJob.OriginSrcDirURI, FJob.OriginDstDirURI);
        if ASuccess and Assigned(FOnInvalidate) then
          FOnInvalidate;
        Exit;
      end;
      if Assigned(FJob.Cancel) and FJob.Cancel.IsCancellationRequested then
      begin
        FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled', SrcURI));
        Exit;
      end;
      if FWorkerElevate then
      begin
        FWorkerElevate := False;
        RunElevatedRemainder(Idx);
        Exit;
      end;
      if not ASuccess then
      begin
        if Assigned(FJob.Cancel) and FJob.Cancel.IsCancellationRequested then
        begin
          FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled', SrcURI));
          Exit;
        end;
        if (AError.Code = vecNotFound) or FJob.SkipAllDeleteErrors then
        begin
          FJob.Index := Idx + 1;
          RunJobItem;
          Exit;
        end;
        PromptDeleteAsk(SrcURI, AError, not APermanent);
        Exit;
      end;
      if not FJob.Recycling then
      begin
        Inc(FJob.DeletedItemsBase, Max(Int64(1), FJob.ProgressDone));
        Inc(FJob.DeletedBytesBase, FJob.FileProgressDone);
      end;
      FJob.Index := Idx + 1;
      RunJobItem;
    end);
end;

// Access denied on a local path: the administrator helper can redo the rest of
// the job, so the error prompt offers that. Not for archives and virtual
// folders, and not when MTN2 already runs elevated. Unpacking is offered when
// the destination is a local folder: the archive is read by this process and
// only the write to the destination goes through the helper.
function TPanelJobController.CanOfferElevate(const AError: TVfsError;
  AFromIndex: Integer): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (AError.Code <> vecAccessDenied) or
     not (FJob.Kind in [pjkCopy, pjkMove, pjkDelete, pjkUnpack]) then
    Exit;
  if (AFromIndex < 0) or (AFromIndex > High(FJob.Sources)) or IsProcessElevated or
     FUseElevated or not Assigned(FElevatedVfs) then
    Exit;
  if FJob.Kind = pjkUnpack then
  begin
    // An encrypted archive reports access denied too; that is a password
    // problem, not a rights problem.
    Result := not HasArchiveChain(FJob.DestDirURI) and
      (FileUriToPath(FJob.DestDirURI) <> '') and
      (Pos('ncrypted', AError.Message) = 0);
    Exit;
  end;
  for I := AFromIndex to High(FJob.Sources) do
    if HasArchiveChain(FJob.Sources[I]) or (FileUriToPath(FJob.Sources[I]) = '') then
      Exit;
  if FJob.Kind <> pjkDelete then
  begin
    if Length(FJob.DestURIs) = Length(FJob.Sources) then
    begin
      for I := AFromIndex to High(FJob.DestURIs) do
        if HasArchiveChain(FJob.DestURIs[I]) or (FileUriToPath(FJob.DestURIs[I]) = '') then
          Exit;
    end
    else if HasArchiveChain(FJob.DestDirURI) or (FileUriToPath(FJob.DestDirURI) = '') then
      Exit;
  end;
  Result := True;
end;

// Repeats the failed item through the administrator helper; the rest of the job
// then runs there too. The UAC prompt appears when the helper starts.
procedure TPanelJobController.RunElevatedRemainder(AFromIndex: Integer);
begin
  FUseElevated := True;
  FJob.Phase := pjpRunning;
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
  if FJob.Kind = pjkDelete then
    ExecuteDeleteItem(FJob.Sources[AFromIndex], AFromIndex, not FJob.AskOfferPermanent)
  else
    ExecuteTransfer(FJob.PendingSrcURI, FJob.PendingDstURI, AFromIndex,
      FJob.PendingTransferOverwrite, FJob.PendingTransferAppend);
end;

// Unpack with administrator rights: the entry is extracted to a temporary
// folder by this process (the helper cannot read archives), then the helper
// copies the result to the destination and the temporary folder is removed.
procedure TPanelJobController.ExecuteElevatedUnpack(const ASrcURI, ADstURI: string;
  AIndex: Integer; AOverwrite: Boolean);
var
  Life: IJobLife;
  Cancel: IJobCancelToken;
  SrcURI, DstURI, TmpRoot, TmpURI: string;
  Idx: Integer;
  Overwrite: Boolean;
  Cleanup: TProc;
begin
  Life := FLife;
  Cancel := FJob.Cancel;
  SrcURI := ASrcURI;
  DstURI := ADstURI;
  Idx := AIndex;
  Overwrite := AOverwrite;
  TmpRoot := TPath.Combine(TPath.GetTempPath, 'mtn2-unpack-' + TGUID.NewGuid.ToString);
  try
    TDirectory.CreateDirectory(TmpRoot);
  except
    on E: Exception do
    begin
      HandleTransferFailure(SrcURI, DstURI, Idx, Overwrite, False,
        TVfsError.Make(vecIOError, E.Message, SrcURI));
      Exit;
    end;
  end;
  TmpURI := JoinFileUri(PathToFileUri(TmpRoot),
    ExtractFileName(ExcludeTrailingPathDelimiter(FileUriToPath(DstURI))));
  Cleanup :=
    procedure
    var
      Dir: string;
    begin
      Dir := TmpRoot;
      TThread.CreateAnonymousThread(
        procedure
        begin
          try
            TDirectory.Delete(Dir, True);
          except
            // The system temp cleanup removes what is left.
          end;
        end).Start;
    end;
  FVfs.CopyAsync(SrcURI, TmpURI, Cancel,
    procedure(const ADone, ATotal: Int64; const ACurrentName: string;
      const AItemDone, AItemTotal: Int64; const AItemSrcPath, AItemDstPath: string)
    begin
      if not Life.Alive or (FJob.Phase <> pjpRunning) then
        Exit;
      NoteItemProgress(ADone, ATotal, ACurrentName, AItemDone, AItemTotal,
        AItemSrcPath, AItemDstPath);
    end,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      if not Life.Alive then
      begin
        Cleanup();
        Exit;
      end;
      if FJob.Phase <> pjpRunning then
      begin
        Cleanup();
        Exit;
      end;
      if not ASuccess then
      begin
        Cleanup();
        HandleTransferFailure(SrcURI, DstURI, Idx, Overwrite, False, AError);
        Exit;
      end;
      FElevatedVfs.CopyAsync(TmpURI, DstURI, Cancel, nil,
        procedure(const ACopyOk: Boolean; const ACopyError: TVfsError)
        begin
          Cleanup();
          if not Life.Alive then
            Exit;
          if FJob.Phase <> pjpRunning then
            Exit;
          if not ACopyOk then
          begin
            HandleTransferFailure(SrcURI, DstURI, Idx, Overwrite, False, ACopyError);
            Exit;
          end;
          AdvanceJobAfterItem(Idx, True);
        end, Overwrite, FJob.PreserveTimestamps);
    end, Overwrite, FJob.PreserveTimestamps);
end;

procedure TPanelJobController.ResolveDeleteAsk(AAction: TJobDeleteFailAction);
var
  SrcURI, RootSrcURI: string;
  Idx: Integer;
begin
  if FJob.Phase <> pjpDeleteAsk then
    Exit;
  if Assigned(FConflictWait) then
  begin
    FJob.PendingErrorMessage := '';
    ResolveWorkerDeleteError(AAction);
    Exit;
  end;
  SrcURI := FJob.PendingSrcURI;
  Idx := FJob.PendingIndex;
  FJob.PendingErrorMessage := '';

  if (Idx >= 0) and (Idx <= High(FJob.Sources)) then
    RootSrcURI := FJob.Sources[Idx]
  else
    RootSrcURI := SrcURI;

  case AAction of
    jdaPermanent, jdaRetry:
      begin
        FJob.Phase := pjpRunning;
        if Assigned(FOnInvalidate) then
          FOnInvalidate;
        ExecuteDeleteItem(RootSrcURI, Idx, True);
      end;
    jdaElevate:
      RunElevatedRemainder(Idx);
    jdaSkip:
      begin
        FJob.Phase := pjpRunning;
        FJob.Index := Idx + 1;
        if Assigned(FOnInvalidate) then
          FOnInvalidate;
        RunJobItem;
      end;
    jdaSkipAll:
      begin
        FJob.SkipAllDeleteErrors := True;
        FJob.Phase := pjpRunning;
        FJob.Index := Idx + 1;
        if Assigned(FOnInvalidate) then
          FOnInvalidate;
        RunJobItem;
      end;
  else
    FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled', SrcURI));
  end;
end;

procedure TPanelJobController.ResolveIOErrorAsk(AAction: TJobIOErrorAction);
var
  SrcURI, DstURI: string;
  Idx: Integer;
  Overwrite, Append: Boolean;
begin
  if FJob.Phase <> pjpIOErrorAsk then
    Exit;
  if FJob.AskFindChange then
  begin
    FJob.AskFindChange := False;
    FJob.Phase := pjpRunning;
    Idx := FJob.Index;
    SrcURI := FJob.Sources[Idx];
    if JobCancelRequested(FJob.Cancel) then
      AAction := jioCancel;
    if AAction <> jioProceed then
      FFindContinue := nil;
    case AAction of
      jioRetry: CheckFindSource(Idx, True);
      jioProceed: ContinueFindAction;
      jioSkip:
        begin
          NoteSkippedItem(SrcURI);
          AdvanceJobAfterItem(Idx);
        end;
    else
      FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled', SrcURI));
    end;
    Exit;
  end;
  if Assigned(FConflictWait) then
  begin
    FJob.PendingErrorMessage := '';
    ResolveWorkerIOError(AAction);
    Exit;
  end;
  SrcURI := FJob.PendingSrcURI;
  DstURI := FJob.PendingDstURI;
  Idx := FJob.PendingIndex;
  Overwrite := FJob.PendingTransferOverwrite;
  Append := FJob.PendingTransferAppend;
  FJob.PendingErrorMessage := '';

  case AAction of
    jioRetry:
      begin
        FJob.Phase := pjpRunning;
        if Assigned(FOnInvalidate) then
          FOnInvalidate;
        ExecuteTransfer(SrcURI, DstURI, Idx, Overwrite, Append);
      end;
    jioElevate:
      RunElevatedRemainder(Idx);
    jioSkip:
      begin
        NoteSkippedItem(SrcURI);
        FJob.Phase := pjpRunning;
        FJob.Index := Idx + 1;
        if Assigned(FOnInvalidate) then
          FOnInvalidate;
        RunJobItem;
      end;
    jioSkipAll:
      begin
        FJob.SkipAllIOErrors := True;
        NoteSkippedItem(SrcURI);
        FJob.Phase := pjpRunning;
        FJob.Index := Idx + 1;
        if Assigned(FOnInvalidate) then
          FOnInvalidate;
        RunJobItem;
      end;
  else
    FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled', SrcURI));
  end;
end;

procedure TPanelJobController.ResolveOverwriteAsk(AAction: TJobConflictAction;
  ARemember: Boolean; const ARenameName: string);
var
  SrcURI, DstURI, NewName, Dir, RenameName: string;
  Idx: Integer;
begin
  if FJob.Phase <> pjpOverwriteAsk then
    Exit;
  if ARemember and (AAction in [jcaOverwrite, jcaSkip, jcaAppend, jcaOverwriteNewer,
       jcaOverwriteDiffSize, jcaAutoRename]) then
  begin
    FJob.HasRememberedAction := True;
    FJob.RememberedAction := AAction;
    FWorkerRemembered := Ord(AAction);
  end;
  RenameName := ARenameName;
  if ConflictActionIsRule(AAction) and not PendingRuleAsPlain(AAction, RenameName) then
  begin
    // Not two readable files (a folder, an unreachable path): ask again.
    PromptOverwriteAsk(FJob.PendingSrcURI, FJob.PendingDstURI, FJob.PendingIndex);
    Exit;
  end;
  if Assigned(FConflictWait) then
  begin
    ResolveWorkerConflict(AAction, RenameName);
    Exit;
  end;

  SrcURI := FJob.PendingSrcURI;
  DstURI := FJob.PendingDstURI;
  Idx := FJob.PendingIndex;
  FJob.Phase := pjpRunning;

  case AAction of
    jcaCancel:
      begin
        FinishJob(False, TVfsError.Make(vecCancelled, 'Cancelled', SrcURI));
        Exit;
      end;
    jcaSkip:
      begin
        if FJob.PendingBothDirs then
        begin
          // Folder-vs-folder prompt: "Skip" means "don't overwrite files
          // that conflict inside it", not "abandon the folder" (see
          // ContinueJobItemAfterProbe). Route through
          // ExecuteTransfer/CopyTree exactly like the Skip-mode fast path.
          ExecuteTransfer(SrcURI, DstURI, Idx, False, False);
          Exit;
        end;
        NoteSkippedFile;
        AdvanceJobAfterItem(Idx);
        Exit;
      end;
    jcaRename:
      begin
        NewName := Trim(RenameName);
        if NewName = '' then
        begin
          PromptOverwriteAsk(SrcURI, DstURI, Idx);
          Exit;
        end;
        if FileUriToPath(DstURI) = '' then
          DstURI := JoinVfsUri(ParentVfsUri(DstURI), NewName)
        else
        begin
          Dir := ExtractFilePath(FileUriToPath(DstURI));
          DstURI := PathToFileUri(SafeCombinePath(Dir, NewName));
          if TFile.Exists(WinApiPath(FileUriToPath(DstURI))) or
             TDirectory.Exists(WinApiPath(FileUriToPath(DstURI))) then
          begin
            PromptOverwriteAsk(SrcURI, DstURI, Idx);
            Exit;
          end;
        end;
        ExecuteTransfer(SrcURI, DstURI, Idx, False, False);
      end;
    jcaAppend:
      ExecuteTransfer(SrcURI, DstURI, Idx, True, True);
    jcaOverwrite:
      ExecuteTransfer(SrcURI, DstURI, Idx, True, False);
  end;
end;

procedure TPanelJobController.ExecuteTransfer(const ASrcURI, ADstURI: string;
  AIndex: Integer; AOverwrite, AAppend: Boolean);
var
  Source, Dest: string;
begin
  if (AIndex < 0) or (AIndex >= Length(FFindSources)) then
  begin
    TransferVerified(ASrcURI, ADstURI, AIndex, AOverwrite, AAppend);
    Exit;
  end;
  Source := ASrcURI;
  Dest := ADstURI;
  FJob.Phase := pjpRunning;
  FFindContinue :=
    procedure
    begin
      TransferVerified(Source, Dest, AIndex, AOverwrite, AAppend);
    end;
  CheckFindSource(AIndex, False);
end;

procedure TPanelJobController.TransferVerified(const ASrcURI, ADstURI: string;
  AIndex: Integer; AOverwrite, AAppend: Boolean);
var
  Kind: TPanelJobKind;
  Cancel: IJobCancelToken;
  SrcURI, DstURI, SrcPath, DstPath: string;
  Idx: Integer;
  DoOverwrite: Boolean;
  Life: IJobLife;
begin
  Life := FLife;
  Kind := FJob.Kind;
  Cancel := FJob.Cancel;
  SrcURI := ASrcURI;
  DstURI := ADstURI;
  Idx := AIndex;
  DoOverwrite := AOverwrite;
  FJob.Phase := pjpRunning;
  BeginItemTotals(SrcURI, DstURI);
  // Parent-directory creation for nested DestURIs runs inside the VFS worker
  // (CopyAsync/MoveAsync), not on the UI thread.

  if (Kind = pjkUnpack) and FUseElevated and Assigned(FElevatedVfs) then
  begin
    ExecuteElevatedUnpack(SrcURI, DstURI, Idx, DoOverwrite);
    Exit;
  end;

  if FJob.CurrentIsLink and (Kind in [pjkCopy, pjkMove]) and not FUseElevated then
  begin
    RunLinkTransferThread(SrcURI, DstURI, Idx, Kind = pjkMove, DoOverwrite);
    Exit;
  end;

  if AAppend and (Kind = pjkCopy) and not HasArchiveChain(SrcURI) and
     not HasArchiveChain(DstURI) and FUseElevated then
  begin
    // The append path streams the file in this process; the helper has no
    // append, and overwriting would destroy what the user asked to keep.
    HandleTransferFailure(SrcURI, DstURI, Idx, DoOverwrite, False,
      TVfsError.Make(vecNotSupported,
        'Append is not available with administrator rights', SrcURI));
    Exit;
  end;

  if AAppend and (Kind = pjkCopy) and not HasArchiveChain(SrcURI) and
     not HasArchiveChain(DstURI) then
  begin
    SrcPath := FileUriToPath(SrcURI);
    DstPath := FileUriToPath(DstURI);
    if TFile.Exists(WinApiPath(SrcPath)) and TFile.Exists(WinApiPath(DstPath)) then
    begin
      RunAppendCopyThread(SrcURI, DstURI, SrcPath, DstPath, Idx, Cancel);
      Exit;
    end;
    DoOverwrite := True;
  end;

  if (Kind = pjkCopy) or (Kind = pjkPack) or (Kind = pjkUnpack) then
    ActiveVfs.CopyAsync(SrcURI, DstURI, Cancel,
      procedure(const ADone, ATotal: Int64; const ACurrentName: string;
        const AItemDone, AItemTotal: Int64; const AItemSrcPath, AItemDstPath: string)
      begin
        if not Life.Alive or (FJob.Phase <> pjpRunning) then
          Exit;
        NoteItemProgress(ADone, ATotal, ACurrentName, AItemDone, AItemTotal,
          AItemSrcPath, AItemDstPath);
      end,
      procedure(const ASuccess: Boolean; const AError: TVfsError)
      begin
        if not Life.Alive then
          Exit;
        if FJob.Phase <> pjpRunning then
          Exit;
        if not ASuccess then
        begin
          HandleTransferFailure(SrcURI, DstURI, Idx, DoOverwrite, False, AError);
          Exit;
        end;
        AdvanceJobAfterItem(Idx, True);
      end, DoOverwrite, FJob.PreserveTimestamps)
  else if Kind = pjkMove then
    ActiveVfs.MoveAsync(SrcURI, DstURI, Cancel,
      procedure(const ADone, ATotal: Int64; const ACurrentName: string;
        const AItemDone, AItemTotal: Int64; const AItemSrcPath, AItemDstPath: string)
      begin
        if not Life.Alive or (FJob.Phase <> pjpRunning) then
          Exit;
        NoteItemProgress(ADone, ATotal, ACurrentName, AItemDone, AItemTotal,
          AItemSrcPath, AItemDstPath);
      end,
      procedure(const ASuccess: Boolean; const AError: TVfsError)
      begin
        if not Life.Alive then
          Exit;
        if FJob.Phase <> pjpRunning then
          Exit;
        if not ASuccess then
        begin
          HandleTransferFailure(SrcURI, DstURI, Idx, DoOverwrite, False, AError);
          Exit;
        end;
        AdvanceJobAfterItem(Idx, True);
      end, DoOverwrite, FJob.PreserveTimestamps);
end;

// Recreates a symbolic link or junction at the destination (Move also removes
// the source link); the link target is never opened or copied.
procedure TPanelJobController.RunLinkTransferThread(const ASrcURI, ADstURI: string;
  AIndex: Integer; AMove, AOverwrite: Boolean);
var
  Life: IJobLife;
begin
  Life := FLife;
  TThread.CreateAnonymousThread(
    procedure
    var
      SrcPath, DstPath, Parent: string;
      Err, DelErr: TVfsError;
    begin
      Err := TVfsError.Ok;
      try
        SrcPath := FileUriToPath(ASrcURI);
        DstPath := FileUriToPath(ADstURI);
        if (SrcPath = '') or (DstPath = '') then
          Err := TVfsError.Make(vecInvalidURI, 'Invalid file URI', ASrcURI)
        else
        begin
          Parent := ExtractFilePath(DstPath);
          if (Parent <> '') and not TDirectory.Exists(WinApiPath(Parent)) then
            ForceDirectories(WinApiPath(Parent));
          if CopyLinkNode(SrcPath, DstPath, AOverwrite, Err) and AMove then
            if not DeleteLinkNode(SrcPath, DelErr) then
              Err := DelErr;
        end;
      except
        on E: Exception do
          Err := TVfsError.Make(vecIOError, E.Message, ASrcURI);
      end;
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Exit;
          if FJob.Phase <> pjpRunning then
            Exit;
          if Err.Code <> vecOk then
          begin
            HandleTransferFailure(ASrcURI, ADstURI, AIndex, AOverwrite, False, Err);
            Exit;
          end;
          AdvanceJobAfterItem(AIndex, True);
        end);
    end).Start;
end;

// Fast path for "append to an existing plain file" (Copy only, no archives):
// a single background thread streams bytes instead of going through the VFS.
procedure TPanelJobController.RunAppendCopyThread(const ASrcURI, ADstURI, ASrcPath,
  ADstPath: string; AIndex: Integer; const ACancel: IJobCancelToken);
var
  Life: IJobLife;
begin
  Life := FLife;
  TThread.CreateAnonymousThread(
    procedure
    var
      Src, Dst: TFileStream;
      Buf: TBytes;
      N: Integer;
      Copied, Total, CapDone, CapTotal: Int64;
      Err, CapErr: TVfsError;
      LastProgTick: UInt64;
    begin
      Err := TVfsError.Ok;
      CapErr := TVfsError.Ok;
      Src := nil;
      Dst := nil;
      Copied := 0;
      CapDone := 0;
      CapTotal := 0;
      LastProgTick := 0;
      try
        Src := TSourceStream.Create(WinApiPath(ASrcPath), fmOpenRead or fmShareDenyWrite);
        Dst := TFileStream.Create(WinApiPath(ADstPath), fmOpenWrite or fmShareDenyWrite);
        Dst.Seek(0, soEnd);
        Total := Src.Size;
        SetLength(Buf, 64 * 1024);
        while True do
        begin
          if Assigned(ACancel) and ACancel.IsCancellationRequested then
          begin
            Err := TVfsError.Make(vecCancelled, 'Cancelled', ASrcURI);
            Break;
          end;
          N := Src.Read(Buf[0], Length(Buf));
          if N <= 0 then
            Break;
          Dst.WriteBuffer(Buf[0], N);
          Inc(Copied, N);
          CapDone := Copied;
          CapTotal := Total;
          if ((Copied >= Total) or (PlatformTickCount64 - LastProgTick >= 50)) then
          begin
            LastProgTick := PlatformTickCount64;
            TThread.Queue(nil,
              procedure
              begin
                if not Life.Alive or (FJob.Phase <> pjpRunning) then
                  Exit;
                NoteItemProgress(CapDone, CapTotal, '', CapDone, CapTotal, ASrcPath, ADstPath);
              end);
          end;
        end;
      except
        on E: Exception do
          Err := TVfsError.Make(vecIOError, E.Message, ASrcURI);
      end;
      Src.Free;
      Dst.Free;
      CapErr := Err;
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive then
            Exit;
          if FJob.Phase <> pjpRunning then
            Exit;
          if CapErr.Code <> vecOk then
          begin
            HandleTransferFailure(ASrcURI, ADstURI, AIndex, True, True, CapErr);
            Exit;
          end;
          AdvanceJobAfterItem(AIndex, True);
        end);
    end).Start;
end;

procedure TPanelJobController.FinishJob(ASuccess: Boolean; const AError: TVfsError);
var
  OriginSrc, OriginDst: string;
  Finished: TJobFinishedEvent;
  Invalidate: TProc;
begin
  OriginSrc := FJob.OriginSrcDirURI;
  OriginDst := FJob.OriginDstDirURI;
  // CloseJobUi can drop this controller (idle prune). Keep the callbacks
  // alive on the stack so the calls below do not go through a freed Self.
  Finished := FOnJobFinished;
  Invalidate := FOnInvalidate;
  if ASuccess then
  begin
    NoteBackgroundFinish(True);
    if Assigned(FOnClearSelection) then
      if FJob.Kind in [pjkCopy, pjkMove, pjkPack, pjkUnpack] then
        FOnClearSelection(OriginSrc, SourcesNotCopied)
      else
        FOnClearSelection(OriginSrc, nil);
    if Assigned(FOnReloadPanels) then
      FOnReloadPanels(OriginSrc, OriginDst);
    CloseJobUi;
    if Assigned(Finished) then
      Finished(True);
    if Assigned(Invalidate) then
      Invalidate;
    Exit;
  end;

  if AError.Code = vecCancelled then
  begin
    DeselectCopied(OriginSrc);
    if Assigned(FOnReloadPanels) then
      FOnReloadPanels(OriginSrc, OriginDst);
    CloseJobUi;
    if Assigned(Finished) then
      Finished(False);
    if Assigned(Invalidate) then
      Invalidate;
    Exit;
  end;

  FJob.Phase := pjpError;
  FJob.Message := AError.Message;
  if FJob.Message = '' then
    case AError.Code of
      vecAlreadyExists: FJob.Message := T('ui.job.alreadyExists', 'Already exists');
      vecAccessDenied: FJob.Message := T('ui.job.accessDenied', 'Access denied');
      vecNotFound: FJob.Message := T('ui.job.notFound', 'Not found');
    else
      FJob.Message := T('ui.job.operationFailed', 'Operation failed');
    end;
  FJob.Cancel := nil;
  NoteBackgroundFinish(False);
  DeselectCopied(OriginSrc);
  if Assigned(FOnSourceRefresh) and (FJob.Presentation = jpBackground) and
     (FJob.Kind in [pjkMove, pjkDelete]) then
    FOnSourceRefresh(OriginSrc);
  if Assigned(FOnInvalidate) then
    FOnInvalidate;
end;

function TPanelJobController.SourcesNotCopied: TArray<string>;
var
  Src: string;
  Done: TDictionary<string, Byte>;
  I, N: Integer;
begin
  // One lookup per source. Matching each source against every copied URI
  // stalls the end of a large copy, move or pack.
  Done := TDictionary<string, Byte>.Create;
  try
    for I := 0 to FCopiedCount - 1 do
      Done.AddOrSetValue(VfsUriKey(FCopiedSources[I]), 0);
    SetLength(Result, Length(FJob.Sources));
    N := 0;
    for Src in FJob.Sources do
      if not Done.ContainsKey(VfsUriKey(Src)) then
      begin
        Result[N] := Src;
        Inc(N);
      end;
    SetLength(Result, N);
  finally
    Done.Free;
  end;
end;

// A copy or move that ended early leaves the items it did not reach selected
// and deselects the ones that went through.
procedure TPanelJobController.DeselectCopied(const AOriginSrc: string);
begin
  if Assigned(FOnClearSelection) and
     (FJob.Kind in [pjkCopy, pjkMove, pjkPack, pjkUnpack]) and
     (FCopiedCount > 0) then
    FOnClearSelection(AOriginSrc, SourcesNotCopied);
end;

procedure TPanelJobController.NoteBackgroundFinish(ASuccess: Boolean);
var
  Request: TNoticeRequest;
begin
  if (FJob.Presentation <> jpBackground) or
     ((PlatformTickCount64 - FWatchTick) < UInt64(JobBackgroundToastMinMs)) then
    Exit;
  // The user sees nothing of a background job: without a toast a finished
  // job only drops out of the tab bar, and a failed one waits behind its chip.
  // The single %s left in each template is the argument the toast shortens to
  // fit the window.
  if ASuccess then
  begin
    if Length(FJob.Sources) = 1 then
      Request := TNoticeRequest.Make(
        T('ui.job.doneOne', '%s finished: %s', [JobTitle, '%s']),
        FileUriTitle(FJob.Sources[0]))
    else
      Request := TNoticeRequest.Make(
        T('ui.job.doneMany', '%s finished: %d items', [JobTitle, Length(FJob.Sources)]));
  end
  else
  begin
    Request := TNoticeRequest.Make(
      T('ui.job.failed', '%s failed: %s', [JobTitle, '%s']), FJob.Message,
      tkWarning);
    Request.Hint := T('ui.job.failedHint', 'Click the job in the tab bar for details');
    Request.Always := True;
  end;
  NoticeRequest(Request);
end;

procedure TPanelJobController.HandleConfirmKeys(var AKey: Word; var AKeyChar: Char);
begin
  if AKey = vkReturn then
  begin
    ConfirmJob;
    AKey := 0;
  end
  else if AKey = vkEscape then
  begin
    CloseJobUi;
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
    AKey := 0;
  end
  else if (AKeyChar = 'y') or (AKeyChar = 'Y') then
  begin
    ConfirmJob;
    AKey := 0;
    AKeyChar := #0;
  end
  else if (AKeyChar = 'n') or (AKeyChar = 'N') then
  begin
    CloseJobUi;
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
    AKey := 0;
    AKeyChar := #0;
  end
  else
  begin
    AKey := 0;
    AKeyChar := #0;
  end;
end;

procedure TPanelJobController.HandleRunningKeys(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char);
begin
  if (AShift = []) and ((AKeyChar = 'b') or (AKeyChar = 'B')) then
  begin
    BackgroundJob;
    AKey := 0;
    AKeyChar := #0;
  end
  else if AKey = vkEscape then
  begin
    if Assigned(FOnStopRequest) then
      FOnStopRequest
    else if Assigned(FJob.Cancel) then
      FJob.Cancel.Cancel;
    AKey := 0;
  end
  else
  begin
    AKey := 0;
    AKeyChar := #0;
  end;
end;

procedure TPanelJobController.HandleAskEscapeKeys(var AKey: Word; var AKeyChar: Char;
  AOnEscape: TProc);
begin
  if AKey = vkEscape then
  begin
    if Assigned(AOnEscape) then
      AOnEscape;
    AKey := 0;
  end
  else
  begin
    AKey := 0;
    AKeyChar := #0;
  end;
end;

procedure TPanelJobController.HandleErrorKeys(var AKey: Word; var AKeyChar: Char);
var
  OriginSrc, OriginDst: string;
begin
  if (AKey = vkReturn) or (AKey = vkEscape) then
  begin
    OriginSrc := FJob.OriginSrcDirURI;
    OriginDst := FJob.OriginDstDirURI;
    CloseJobUi;
    if Assigned(FOnReloadPanels) then
      FOnReloadPanels(OriginSrc, OriginDst);
    if Assigned(FOnInvalidate) then
      FOnInvalidate;
    AKey := 0;
  end
  else
  begin
    AKey := 0;
    AKeyChar := #0;
  end;
end;

function TPanelJobController.HandleJobInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  Result := True;
  case FJob.Phase of
    pjpConfirm:
      HandleConfirmKeys(AKey, AKeyChar);
    pjpQueued:
      Result := False;
    pjpRunning:
      begin
        if FJob.Presentation = jpBackground then
          Exit(False);
        HandleRunningKeys(AKey, AShift, AKeyChar);
      end;
    pjpOverwriteAsk:
      // Dialog owns input; Esc cancels the whole job.
      HandleAskEscapeKeys(AKey, AKeyChar,
        procedure
        begin
          ResolveOverwriteAsk(jcaCancel, False);
        end);
    pjpDeleteAsk:
      HandleAskEscapeKeys(AKey, AKeyChar,
        procedure
        begin
          ResolveDeleteAsk(jdaCancel);
        end);
    pjpIOErrorAsk:
      HandleAskEscapeKeys(AKey, AKeyChar,
        procedure
        begin
          ResolveIOErrorAsk(jioCancel);
        end);
    pjpError:
      begin
        if FJob.Presentation = jpBackground then
          Exit(False);
        HandleErrorKeys(AKey, AKeyChar);
      end;
  else
    Result := False;
  end;
end;

end.

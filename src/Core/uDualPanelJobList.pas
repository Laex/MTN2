unit uDualPanelJobList;

{ Multi-job facade: file:// can run in parallel; zip/7z/sftp-authority and
  overlapping URIs queue. Dual Panel talks to this with the same calls as
  to a single TPanelJobController. }

interface

uses
  System.SysUtils, System.Classes, System.UITypes, System.Generics.Collections,
  uTerminalTypes, uThemeTypes, uDualPanelTypes, uDualPanelUiTypes,
  uDualPanelJobs, uDualPanelJobRules, uVfsTypes, uPluginServices;

type
  /// <summary>Tells a closure queued on the main thread whether the list that
  /// queued it still exists: the closure holds this, not the list.</summary>
  IJobListLife = interface
    ['{5B0F6C2E-3D41-4E8A-9A7C-1E2D4F6A8B90}']
    function IsAlive: Boolean;
    procedure Die;
  end;

  TPanelJobList = class
  private
    FLife: IJobListLife;
    FItems: TObjectList<TPanelJobController>;
    FTheme: IThemeRenderer;
    FVfs: IVirtualFileSystem;
    FElevatedVfs: IVirtualFileSystem;
    FOnInvalidate: TProc;
    FOnSourceRefresh: TProc<string>;
    FOnStopRequest: TProc;
    FOnOpenConfirmDialog: TJobConfirmDialogEvent;
    FOnOverwriteAsk: TJobOverwriteAskEvent;
    FOnDeleteAsk: TJobDeleteAskEvent;
    FOnIOErrorAsk: TJobIOErrorAskEvent;
    FOnJobFinished: TJobFinishedEvent;
    FOnReloadPanels: TJobReloadPanelsEvent;
    FOnClearSelection: TJobClearSelectionEvent;
    FOnAfterClose: TProc;
    FAfterQueue: TQueueAction;
    FQueueFailed: Boolean;
    FOnQueueAction: TQueueActionEvent;
    FOnBeforeExecute: TProc;
    FNextId: Integer;
    FAskJobId: Integer;
    FPruneQueued: Boolean;
    function BusyCount: Integer;
    function JobById(AId: Integer): TPanelJobController;
    function ActiveJob: TPanelJobController;
    function OverlayJob: TPanelJobController;
    function ConfirmingJob: TPanelJobController;
    function AskJob: TPanelJobController;
    function FirstWaitingAsk: TPanelJobController;
    function SpawnJob: TPanelJobController;
    procedure HookJob(AJob: TPanelJobController);
    procedure OnJobOverwriteAsk(AJob: TPanelJobController; const APath, ANewLine,
      AExistingLine: string);
    procedure OnJobDeleteAsk(AJob: TPanelJobController; const APath, AHeadline,
      AQuestion, AErrorLine: string; AOfferPermanent: Boolean);
    procedure OnJobIOErrorAsk(AJob: TPanelJobController; const AHeadline, APath,
      AErrorLine: string);
    procedure OnJobFinished(AJob: TPanelJobController; ASuccess: Boolean);
    procedure NoteQueueProgress(ASuccess: Boolean);
    procedure OnJobReload(AJob: TPanelJobController; const AOriginSrc,
      AOriginDst: string);
    procedure OnJobClearSel(AJob: TPanelJobController; const AOriginSrc: string;
      const AKeep: TArray<string>);
    procedure OnJobAfterClose(AJob: TPanelJobController);
    procedure ReplayAsk(AJob: TPanelJobController);
    procedure QueuePruneIdle;
    procedure PruneIdleJobs;
    function ConflictsWithRunning(AJob: TPanelJobController): Boolean;
    function FindJobCoveringUris(const ASources,
      ATargets: TArray<string>): TPanelJobController;
    procedure TryStartQueued;
    function GetPhase: TPanelJobPhase;
    function GetKind: TPanelJobKind;
    function GetState: TPanelJobState;
    function GetBounds: TRectI;
    function GetActive: Boolean;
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
    /// <summary>Provider that runs the file operations with administrator
    /// rights; a job uses it after the user picks "Admin" in an error prompt.</summary>
    procedure SetElevatedVfs(const AVfs: IVirtualFileSystem);
    function CanStartAnother: Boolean;
    function BlocksNewOperation: Boolean;
    function OwnsInput: Boolean;
    function ShowsOverlay: Boolean;
    function HasBusyJob: Boolean;
    function HasAsk: Boolean;
    function Count: Integer;
    function ListLines: TArray<string>;
    function JobIdAt(AIndex: Integer): Integer;
    /// <summary>States of every job that is not idle, in list order.</summary>
    function States: TArray<TPanelJobState>;
    function SourceMark(const AURI: string): TSourceMark;
    property OnSourceRefresh: TProc<string> write FOnSourceRefresh;
    /// <summary>True for the id of a job a plugin reports (shown in the list and as a
    /// chip, cancelled through the plugin; it has no dialog of its own).</summary>
    function IsPluginJob(AId: Integer): Boolean;
    procedure TryOpenNextAsk;
    procedure ReplayCurrentAsk;
    procedure CloseJobUi;
    procedure CloseAll;
    procedure LayoutJobPopup(const AClientWidth, AClientHeight: Integer);
    procedure DrawJobPopup(const AGrid: TTerminalGrid;
      AClientWidth, AClientHeight: Integer);
    procedure BeginJob(const ASources: TArray<string>; const ADestDirURI: string;
      AKind: TPanelJobKind; ADeleteToRecycleBin: Boolean = True;
      const AFindUri: string = '');
    procedure BeginJobPairs(const ASources, ADestURIs: TArray<string>;
      AKind: TPanelJobKind; AOverwriteMode: TJobOverwriteMode = jomOverwrite);
    procedure ApplyCopyMoveOptions(const ADestDirURI: string;
      AOverwriteMode: TJobOverwriteMode; APreserveTimestamps: Boolean;
      AOnlyNewer: Boolean = False; AFollowSymlinks: Boolean = False;
      ARetryLimit: Integer = 0; const AExcludeMask: string = '');
    procedure SetSingleTarget(const ATargetUri: string);
    /// <summary>In the confirm phase: every name conflict of the job is decided by ARule.</summary>
    procedure SetConflictRule(ARule: TJobConflictAction);
    /// <summary>In the confirm phase: copied files are compared with their sources.</summary>
    procedure SetVerifyCopy(AValue: Boolean);
    procedure ConfirmJob;
    procedure BackgroundJob;
    /// <summary>The Panel button of a plugin job's progress dialog: the job goes on
    /// in the background and keeps showing its results in the panel.</summary>
    procedure PanelJob;
    procedure ForegroundJob;
    procedure ForegroundJobByIndex(AIndex: Integer);
    /// <summary>Brings job AId back: its progress or error dialog, or its
    /// pending question when it is waiting for an answer.</summary>
    procedure RestoreJobById(AId: Integer);
    /// <summary>When a running job already works with one of ASources (the
    /// same item, something inside it or a folder containing it) or with one of
    /// the items ATargets name, brings that job back as RestoreJobById does and
    /// returns True: the caller must not start its operation. Unrelated paths
    /// return False and run alongside.</summary>
    function RestoreCoveringJob(const ASources: TArray<string>;
      const ATargets: TArray<string> = nil): Boolean;
    function IsForegroundRunning: Boolean;
    function TryProgressDialogState(out AJob: TPanelJobState): Boolean;
    procedure ResolveOverwriteAsk(AAction: TJobConflictAction; ARemember: Boolean;
      const ARenameName: string = '');
    procedure ResolveDeleteAsk(AAction: TJobDeleteFailAction);
    procedure ResolveIOErrorAsk(AAction: TJobIOErrorAction);
    procedure RequestCancel;
    /// <summary>Set before jobs are spawned; passed to every job so that Esc
    /// on a foreground job goes through the owner's stop confirmation.</summary>
    property OnStopRequest: TProc read FOnStopRequest write FOnStopRequest;
    /// <summary>Armed action: runs once, when the queue next runs dry without a
    /// failure or cancel; it disarms itself.</summary>
    property AfterQueue: TQueueAction read FAfterQueue write FAfterQueue;
    /// <summary>Called on the UI thread when the armed action is due.</summary>
    property OnQueueAction: TQueueActionEvent read FOnQueueAction write FOnQueueAction;
    procedure CancelJobByIndex(AIndex: Integer);
    /// <summary>Holds the job at AIndex of the job list, or releases it.</summary>
    procedure TogglePauseByIndex(AIndex: Integer);
    /// <summary>Moves a queued job ADelta places in the start order; returns its
    /// new index in the job list.</summary>
    function MoveJobByIndex(AIndex, ADelta: Integer): Integer;
    /// <summary>Steps the copy speed limit of the job through the presets.</summary>
    procedure CycleSpeedByIndex(AIndex: Integer);
    procedure CancelAll;
    function HandleJobInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    function Title: string;
    property Phase: TPanelJobPhase read GetPhase;
    property Kind: TPanelJobKind read GetKind;
    property State: TPanelJobState read GetState;
    property Bounds: TRectI read GetBounds;
    property Active: Boolean read GetActive;
    property AskJobId: Integer read FAskJobId;
  end;

implementation

const
  /// <summary>Ids of plugin jobs start here, above any id the list hands to its own jobs.</summary>
  cPluginJobIdBase = 1000000000;

function PluginJobToState(const AInfo: TPluginJobInfo): TPanelJobState;
begin
  Result := Default(TPanelJobState);
  Result.Kind := pjkPlugin;
  Result.Phase := pjpRunning;
  if AInfo.Foreground then
    Result.Presentation := jpForeground
  else
    Result.Presentation := jpBackground;
  Result.Id := cPluginJobIdBase + AInfo.Id;
  Result.Message := AInfo.Title;
  Result.CurrentName := AInfo.Title;
  if AInfo.Text <> '' then
    Result.CurrentName := AInfo.Text;
  Result.Stopping := AInfo.CancelRequested;
  Result.Badge := AInfo.Badge;
  Result.CanAttach := AInfo.CanAttach;
  if AInfo.Percent >= 0 then
  begin
    Result.BytesTotal := 100;
    Result.ProgressDone := AInfo.Percent;
  end;
end;

// The plugin job whose progress dialog is up, if any.
function ForegroundPluginJob(out AInfo: TPluginJobInfo): Boolean;
var
  Info: TPluginJobInfo;
begin
  for Info in PluginJobSnapshot do
    if Info.Foreground then
    begin
      AInfo := Info;
      Exit(True);
    end;
  AInfo := Default(TPluginJobInfo);
  Result := False;
end;

function PluginJobStates: TArray<TPanelJobState>;
var
  Infos: TArray<TPluginJobInfo>;
  I: Integer;
begin
  Infos := PluginJobSnapshot;
  SetLength(Result, Length(Infos));
  for I := 0 to High(Infos) do
    Result[I] := PluginJobToState(Infos[I]);
end;

type
  TJobListLife = class(TInterfacedObject, IJobListLife)
  private
    FAlive: Boolean;
  public
    constructor Create;
    function IsAlive: Boolean;
    procedure Die;
  end;

constructor TJobListLife.Create;
begin
  inherited Create;
  FAlive := True;
end;

function TJobListLife.IsAlive: Boolean;
begin
  Result := FAlive;
end;

procedure TJobListLife.Die;
begin
  FAlive := False;
end;

constructor TPanelJobList.Create(const ATheme: IThemeRenderer;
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
  FLife := TJobListLife.Create;
  FItems := TObjectList<TPanelJobController>.Create(True);
  FNextId := 0;
  FAskJobId := 0;
  SetPluginJobsChangedHandler(
    procedure
    begin
      if FLife.IsAlive and Assigned(FOnInvalidate) then
        FOnInvalidate();
    end);
end;

destructor TPanelJobList.Destroy;
begin
  SetPluginJobsChangedHandler(nil);
  FLife.Die;
  FItems.Free;
  inherited;
end;

procedure TPanelJobList.SetTheme(const ATheme: IThemeRenderer);
var
  Job: TPanelJobController;
begin
  FTheme := ATheme;
  for Job in FItems do
    Job.SetTheme(ATheme);
end;

procedure TPanelJobList.SetVfs(const AVfs: IVirtualFileSystem);
var
  Job: TPanelJobController;
begin
  FVfs := AVfs;
  for Job in FItems do
    Job.SetVfs(AVfs);
end;

procedure TPanelJobList.SetElevatedVfs(const AVfs: IVirtualFileSystem);
var
  Job: TPanelJobController;
begin
  FElevatedVfs := AVfs;
  for Job in FItems do
    Job.SetElevatedVfs(AVfs);
end;

function TPanelJobList.BusyCount: Integer;
var
  Job: TPanelJobController;
begin
  Result := 0;
  for Job in FItems do
    if JobIsBusy(Job.State) then
      Inc(Result);
end;

function TPanelJobList.CanStartAnother: Boolean;
begin
  Result := CanStartAnotherJob(BusyCount);
end;

function TPanelJobList.BlocksNewOperation: Boolean;
var
  Job: TPanelJobController;
begin
  for Job in FItems do
    if JobBlocksNewOperation(Job.State) then
      Exit(True);
  Result := False;
end;

function TPanelJobList.OwnsInput: Boolean;
var
  Job: TPanelJobController;
begin
  for Job in FItems do
    if JobOwnsInput(Job.State) then
      Exit(True);
  Result := False;
end;

function TPanelJobList.ShowsOverlay: Boolean;
begin
  Result := OverlayJob <> nil;
end;

function TPanelJobList.HasBusyJob: Boolean;
begin
  Result := BusyCount > 0;
end;

function TPanelJobList.HasAsk: Boolean;
begin
  Result := FirstWaitingAsk <> nil;
end;

function TPanelJobList.Count: Integer;
begin
  Result := BusyCount;
end;

function TPanelJobList.JobById(AId: Integer): TPanelJobController;
var
  Job: TPanelJobController;
begin
  if AId = 0 then
    Exit(nil);
  for Job in FItems do
    if Job.State.Id = AId then
      Exit(Job);
  Result := nil;
end;

function TPanelJobList.ConfirmingJob: TPanelJobController;
var
  Job: TPanelJobController;
begin
  for Job in FItems do
    if Job.Phase = pjpConfirm then
      Exit(Job);
  Result := nil;
end;

function TPanelJobList.AskJob: TPanelJobController;
begin
  Result := JobById(FAskJobId);
  if (Result <> nil) and not JobIsAskPhase(Result.Phase) then
    Result := nil;
end;

function TPanelJobList.FirstWaitingAsk: TPanelJobController;
var
  Job: TPanelJobController;
begin
  for Job in FItems do
    if JobIsAskPhase(Job.Phase) then
      Exit(Job);
  Result := nil;
end;

function TPanelJobList.OverlayJob: TPanelJobController;
var
  Job: TPanelJobController;
begin
  for Job in FItems do
    if JobShowsOverlay(Job.State) then
      Exit(Job);
  Result := nil;
end;

function TPanelJobList.ActiveJob: TPanelJobController;
var
  Job: TPanelJobController;
begin
  Result := AskJob;
  if Result <> nil then
    Exit;
  Result := ConfirmingJob;
  if Result <> nil then
    Exit;
  Result := OverlayJob;
  if Result <> nil then
    Exit;
  for Job in FItems do
    if Job.Phase = pjpRunning then
      Exit(Job);
  for Job in FItems do
    if Job.Phase = pjpQueued then
      Exit(Job);
  for Job in FItems do
    if JobIsBusy(Job.State) then
      Exit(Job);
  Result := nil;
end;

function TPanelJobList.GetPhase: TPanelJobPhase;
var
  Job: TPanelJobController;
  Info: TPluginJobInfo;
begin
  Job := ActiveJob;
  if Job = nil then
  begin
    // A plugin job in its progress dialog counts as a running job: Cancel there asks first.
    if ForegroundPluginJob(Info) then
      Result := pjpRunning
    else
      Result := pjpNone;
  end
  else
    Result := Job.Phase;
end;

function TPanelJobList.GetKind: TPanelJobKind;
var
  Job: TPanelJobController;
begin
  Job := ActiveJob;
  if Job = nil then
    Result := pjkNone
  else
    Result := Job.Kind;
end;

function TPanelJobList.GetState: TPanelJobState;
var
  Job: TPanelJobController;
begin
  Job := ActiveJob;
  if Job = nil then
    Result := Default(TPanelJobState)
  else
    Result := Job.State;
end;

function TPanelJobList.GetBounds: TRectI;
var
  Job: TPanelJobController;
begin
  Job := OverlayJob;
  if Job = nil then
    Result := Default(TRectI)
  else
    Result := Job.Bounds;
end;

function TPanelJobList.GetActive: Boolean;
begin
  Result := HasBusyJob;
end;

function TPanelJobList.Title: string;
var
  Job: TPanelJobController;
begin
  Job := ActiveJob;
  if Job = nil then
    Result := 'Job'
  else
    Result := Job.Title;
end;

function TPanelJobList.ListLines: TArray<string>;
var
  Job: TPanelJobController;
  State: TPanelJobState;
  N: Integer;
begin
  SetLength(Result, FItems.Count);
  N := 0;
  for Job in FItems do
    if JobIsBusy(Job.State) then
    begin
      Result[N] := FormatJobListLine(Job.State);
      Inc(N);
    end;
  SetLength(Result, N);
  for State in PluginJobStates do
    Result := Result + [FormatJobListLine(State)];
end;

function TPanelJobList.JobIdAt(AIndex: Integer): Integer;
var
  Job: TPanelJobController;
  Plugins: TArray<TPanelJobState>;
  N: Integer;
begin
  Result := 0;
  N := 0;
  for Job in FItems do
    if JobIsBusy(Job.State) then
    begin
      if N = AIndex then
        Exit(Job.State.Id);
      Inc(N);
    end;
  Plugins := PluginJobStates;
  if (AIndex >= N) and (AIndex - N <= High(Plugins)) then
    Result := Plugins[AIndex - N].Id;
end;

function TPanelJobList.SourceMark(const AURI: string): TSourceMark;
var
  Job: TPanelJobController;
begin
  for Job in FItems do
  begin
    Result := Job.SourceMark(AURI);
    if Result <> smNone then Exit;
  end;
  Result := smNone;
end;

function TPanelJobList.States: TArray<TPanelJobState>;
var
  Job: TPanelJobController;
begin
  Result := nil;
  for Job in FItems do
    if JobIsBusy(Job.State) then
      Result := Result + [Job.State];
  Result := Result + PluginJobStates;
end;

function TPanelJobList.IsPluginJob(AId: Integer): Boolean;
begin
  Result := AId >= cPluginJobIdBase;
end;

function TPanelJobList.SpawnJob: TPanelJobController;
var
  Job: TPanelJobController;
begin
  Job := nil;
  Job := TPanelJobController.Create(FTheme, FVfs, FOnInvalidate,
    FOnOpenConfirmDialog,
    procedure(const APath, ANewLine, AExistingLine: string)
    begin
      OnJobOverwriteAsk(Job, APath, ANewLine, AExistingLine);
    end,
    procedure(const APath, AHeadline, AQuestion, AErrorLine: string;
      AOfferPermanent: Boolean)
    begin
      OnJobDeleteAsk(Job, APath, AHeadline, AQuestion, AErrorLine,
        AOfferPermanent);
    end,
    procedure(const AHeadline, APath, AErrorLine: string)
    begin
      OnJobIOErrorAsk(Job, AHeadline, APath, AErrorLine);
    end,
    procedure(ASuccess: Boolean)
    begin
      OnJobFinished(Job, ASuccess);
    end,
    procedure(const AOriginSrc, AOriginDst: string)
    begin
      OnJobReload(Job, AOriginSrc, AOriginDst);
    end,
    procedure(const AOriginSrc: string; const AKeep: TArray<string>)
    begin
      OnJobClearSel(Job, AOriginSrc, AKeep);
    end,
    procedure
    begin
      OnJobAfterClose(Job);
    end,
    FOnBeforeExecute);
  Job.SetElevatedVfs(FElevatedVfs);
  Job.OnStopRequest := FOnStopRequest;
  Job.OnSourceRefresh := FOnSourceRefresh;
  Result := Job;
end;

procedure TPanelJobList.HookJob(AJob: TPanelJobController);
begin
  Inc(FNextId);
  AJob.BindIdentity(FNextId);
  FItems.Add(AJob);
end;

function TPanelJobList.ConflictsWithRunning(AJob: TPanelJobController): Boolean;
var
  Other: TPanelJobController;
begin
  Result := False;
  if AJob = nil then
    Exit;
  for Other in FItems do
    if (Other <> AJob) and (Other.Phase in [pjpRunning, pjpOverwriteAsk,
      pjpDeleteAsk, pjpIOErrorAsk, pjpError]) then
      if not CanRunParallel(AJob.State, Other.State) then
        Exit(True);
end;

function TPanelJobList.FindJobCoveringUris(const ASources,
  ATargets: TArray<string>): TPanelJobController;

  function Overlaps(const ANew, AExisting: TArray<string>): Boolean;
  var
    I, J: Integer;
  begin
    Result := False;
    for I := 0 to High(ANew) do
      for J := 0 to High(AExisting) do
        if JobUrisOverlap(ANew[I], AExisting[J]) then
          Exit(True);
  end;

var
  Job: TPanelJobController;
begin
  Result := nil;
  for Job in FItems do
  begin
    if Job.Phase = pjpNone then
      Continue;
    // New sources against everything the job touches; new targets only
    // against the job's sources, so two copies into one folder still queue
    // rather than raising the first one's dialog.
    if Overlaps(ASources, CollectJobTouchUris(Job.State)) or
       Overlaps(ATargets, Job.State.Sources) then
      Exit(Job);
  end;
end;

function TPanelJobList.RestoreCoveringJob(const ASources,
  ATargets: TArray<string>): Boolean;
var
  Job: TPanelJobController;
begin
  Job := FindJobCoveringUris(ASources, ATargets);
  Result := Job <> nil;
  if Result then
    RestoreJobById(Job.State.Id);
end;

procedure TPanelJobList.TryStartQueued;
var
  Job: TPanelJobController;
begin
  for Job in FItems do
    if (Job.Phase = pjpQueued) and not Job.State.Paused then
      if not ConflictsWithRunning(Job) then
      begin
        Job.StartIfQueued;
        Exit;
      end;
end;

procedure TPanelJobList.TogglePauseByIndex(AIndex: Integer);
var
  Job: TPanelJobController;
  Id: Integer;
begin
  Id := JobIdAt(AIndex);
  if (Id = 0) or IsPluginJob(Id) then
    Exit;
  Job := JobById(Id);
  if (Job = nil) or not (Job.Phase in [pjpQueued, pjpRunning]) then
    Exit;
  Job.SetPaused(not Job.State.Paused);
  if not Job.State.Paused then
    TryStartQueued;
end;

function TPanelJobList.MoveJobByIndex(AIndex, ADelta: Integer): Integer;
var
  Job: TPanelJobController;
  Id, From, Step, Target, I: Integer;
begin
  Result := AIndex;
  Id := JobIdAt(AIndex);
  if (Id = 0) or IsPluginJob(Id) or (ADelta = 0) then
    Exit;
  Job := JobById(Id);
  if (Job = nil) or (Job.Phase <> pjpQueued) then
    Exit;
  From := FItems.IndexOf(Job);
  if ADelta < 0 then
    Step := -1
  else
    Step := 1;
  Target := From + Step;
  while (Target >= 0) and (Target < FItems.Count) and
        not JobIsBusy(FItems[Target].State) do
    Inc(Target, Step);
  if (Target < 0) or (Target >= FItems.Count) then
    Exit;
  FItems.Exchange(From, Target);
  Result := 0;
  for I := 0 to FItems.Count - 1 do
  begin
    if FItems[I] = Job then
      Break;
    if JobIsBusy(FItems[I].State) then
      Inc(Result);
  end;
  TryStartQueued;
end;

procedure TPanelJobList.CycleSpeedByIndex(AIndex: Integer);
var
  Job: TPanelJobController;
  Id: Integer;
begin
  Id := JobIdAt(AIndex);
  if (Id = 0) or IsPluginJob(Id) then
    Exit;
  Job := JobById(Id);
  if (Job = nil) or not (Job.Phase in [pjpQueued, pjpRunning]) then
    Exit;
  Job.SetSpeedLimit(NextJobSpeedKB(Job.State.SpeedLimitKB));
end;

procedure TPanelJobList.OnJobOverwriteAsk(AJob: TPanelJobController;
  const APath, ANewLine, AExistingLine: string);
begin
  if (FAskJobId <> 0) and (FAskJobId <> AJob.State.Id) then
    Exit;
  FAskJobId := AJob.State.Id;
  if Assigned(FOnOverwriteAsk) then
    FOnOverwriteAsk(APath, ANewLine, AExistingLine);
end;

procedure TPanelJobList.OnJobDeleteAsk(AJob: TPanelJobController;
  const APath, AHeadline, AQuestion, AErrorLine: string;
  AOfferPermanent: Boolean);
begin
  if (FAskJobId <> 0) and (FAskJobId <> AJob.State.Id) then
    Exit;
  FAskJobId := AJob.State.Id;
  if Assigned(FOnDeleteAsk) then
    FOnDeleteAsk(APath, AHeadline, AQuestion, AErrorLine, AOfferPermanent);
end;

procedure TPanelJobList.OnJobIOErrorAsk(AJob: TPanelJobController;
  const AHeadline, APath, AErrorLine: string);
begin
  if (FAskJobId <> 0) and (FAskJobId <> AJob.State.Id) then
    Exit;
  FAskJobId := AJob.State.Id;
  if Assigned(FOnIOErrorAsk) then
    FOnIOErrorAsk(AHeadline, APath, AErrorLine);
end;

procedure TPanelJobList.OnJobFinished(AJob: TPanelJobController;
  ASuccess: Boolean);
begin
  if Assigned(AJob) and (FAskJobId = AJob.State.Id) then
    FAskJobId := 0;
  if Assigned(FOnJobFinished) then
    FOnJobFinished(ASuccess);
  TryStartQueued;
  TryOpenNextAsk;
  NoteQueueProgress(ASuccess);
end;

procedure TPanelJobList.NoteQueueProgress(ASuccess: Boolean);
var
  Action: TQueueAction;
  Due: Boolean;
begin
  if not ASuccess then
    FQueueFailed := True;
  if BusyCount > 0 then
    Exit;
  Action := FAfterQueue;
  Due := QueueActionShouldFire(Action, 0, FQueueFailed);
  FQueueFailed := False;
  if not Due then
    Exit;
  FAfterQueue := qaNone;
  if Assigned(FOnQueueAction) then
    FOnQueueAction(Action);
end;

procedure TPanelJobList.OnJobReload(AJob: TPanelJobController;
  const AOriginSrc, AOriginDst: string);
begin
  if Assigned(FOnReloadPanels) then
    FOnReloadPanels(AOriginSrc, AOriginDst);
end;

procedure TPanelJobList.OnJobClearSel(AJob: TPanelJobController;
  const AOriginSrc: string; const AKeep: TArray<string>);
begin
  if Assigned(FOnClearSelection) then
    FOnClearSelection(AOriginSrc, AKeep);
end;

procedure TPanelJobList.OnJobAfterClose(AJob: TPanelJobController);
begin
  if Assigned(AJob) and (FAskJobId = AJob.State.Id) then
    FAskJobId := 0;
  QueuePruneIdle;
  if Assigned(FOnAfterClose) then
    FOnAfterClose;
  TryStartQueued;
  TryOpenNextAsk;
end;

procedure TPanelJobList.QueuePruneIdle;
var
  Life: IJobListLife;
begin
  if FPruneQueued then
    Exit;
  FPruneQueued := True;
  Life := FLife;
  // Queue on the main thread runs the proc before it returns (ForceQueue is
  // what defers). Prune frees controllers whose phase is already
  // pjpNone, and CloseJobUi reaches this from inside FinishJob - an immediate
  // free leaves FinishJob calling FOnJobFinished on a dead object
  // (read of FFFFFFFFFFFFFFFF).
  TThread.ForceQueue(nil,
    procedure
    begin
      // The list may be gone by the time the queue runs (a window closed).
      if not Life.IsAlive then
        Exit;
      FPruneQueued := False;
      PruneIdleJobs;
    end);
end;

procedure TPanelJobList.PruneIdleJobs;
var
  I: Integer;
begin
  if FItems = nil then
    Exit;
  for I := FItems.Count - 1 downto 0 do
    if FItems[I].Phase = pjpNone then
      FItems.Delete(I);
end;

procedure TPanelJobList.ReplayAsk(AJob: TPanelJobController);
var
  St: TPanelJobState;
begin
  FAskJobId := AJob.State.Id;
  St := AJob.State;
  case St.Phase of
    pjpOverwriteAsk:
      if Assigned(FOnOverwriteAsk) then
        FOnOverwriteAsk(St.AskPath, St.AskNewLine, St.AskExistingLine);
    pjpDeleteAsk:
      if Assigned(FOnDeleteAsk) then
        FOnDeleteAsk(St.AskPath, St.AskHeadline, St.AskQuestion,
          St.AskErrorLine, St.AskOfferPermanent);
    pjpIOErrorAsk:
      if Assigned(FOnIOErrorAsk) then
        FOnIOErrorAsk(St.AskHeadline, St.AskPath, St.AskErrorLine);
  end;
end;

procedure TPanelJobList.ReplayCurrentAsk;
var
  Job: TPanelJobController;
begin
  Job := AskJob;
  if Job = nil then
    Job := FirstWaitingAsk;
  if Job <> nil then
    ReplayAsk(Job);
end;

procedure TPanelJobList.TryOpenNextAsk;
var
  Job: TPanelJobController;
begin
  if FAskJobId <> 0 then
  begin
    Job := JobById(FAskJobId);
    if (Job <> nil) and JobIsAskPhase(Job.Phase) then
      Exit;
    FAskJobId := 0;
  end;
  Job := FirstWaitingAsk;
  if Job <> nil then
    ReplayAsk(Job);
end;

procedure TPanelJobList.BeginJob(const ASources: TArray<string>;
  const ADestDirURI: string; AKind: TPanelJobKind;
  ADeleteToRecycleBin: Boolean; const AFindUri: string);
var
  Job: TPanelJobController;
begin
  if RestoreCoveringJob(ASources, [ADestDirURI]) then
    Exit;
  if not CanStartAnother then
    Exit;
  Job := SpawnJob;
  HookJob(Job);
  Job.BeginJob(ASources, ADestDirURI, AKind, ADeleteToRecycleBin, AFindUri);
  if Job.Phase = pjpNone then
    QueuePruneIdle;
end;

procedure TPanelJobList.BeginJobPairs(const ASources, ADestURIs: TArray<string>;
  AKind: TPanelJobKind; AOverwriteMode: TJobOverwriteMode);
var
  Job: TPanelJobController;
begin
  if RestoreCoveringJob(ASources, ADestURIs) then
    Exit;
  if not CanStartAnother then
    Exit;
  Job := SpawnJob;
  HookJob(Job);
  Job.BeginJobPairs(ASources, ADestURIs, AKind, False, AOverwriteMode);
  if Job.Phase = pjpNone then
    QueuePruneIdle
  else if ConflictsWithRunning(Job) then
    { stay queued }
  else
    Job.StartIfQueued;
end;

procedure TPanelJobList.ApplyCopyMoveOptions(const ADestDirURI: string;
  AOverwriteMode: TJobOverwriteMode; APreserveTimestamps: Boolean;
  AOnlyNewer: Boolean; AFollowSymlinks: Boolean; ARetryLimit: Integer;
  const AExcludeMask: string);
var
  Job: TPanelJobController;
begin
  Job := ConfirmingJob;
  if Job = nil then
    Job := ActiveJob;
  if Job <> nil then
    Job.ApplyCopyMoveOptions(ADestDirURI, AOverwriteMode, APreserveTimestamps,
      AOnlyNewer, AFollowSymlinks, ARetryLimit, AExcludeMask);
end;

procedure TPanelJobList.SetConflictRule(ARule: TJobConflictAction);
var
  Job: TPanelJobController;
begin
  Job := ConfirmingJob;
  if Job = nil then
    Job := ActiveJob;
  if Job <> nil then
    Job.SetConflictRule(ARule);
end;

procedure TPanelJobList.SetVerifyCopy(AValue: Boolean);
var
  Job: TPanelJobController;
begin
  Job := ConfirmingJob;
  if Job = nil then
    Job := ActiveJob;
  if Job <> nil then
    Job.SetVerifyCopy(AValue);
end;

procedure TPanelJobList.SetSingleTarget(const ATargetUri: string);
var
  Job: TPanelJobController;
begin
  Job := ConfirmingJob;
  if Job = nil then
    Job := ActiveJob;
  if Job <> nil then
    Job.SetSingleTarget(ATargetUri);
end;

procedure TPanelJobList.ConfirmJob;
var
  Job: TPanelJobController;
begin
  Job := ConfirmingJob;
  if Job = nil then
    Exit;
  if ConflictsWithRunning(Job) then
    Job.QueueAfterConfirm
  else
    Job.ConfirmJob;
end;

procedure TPanelJobList.BackgroundJob;
var
  Job: TPanelJobController;
  Info: TPluginJobInfo;
begin
  for Job in FItems do
    if JobWantsProgressDialog(Job.State) then
    begin
      Job.BackgroundJob;
      Exit;
    end;
  if ForegroundPluginJob(Info) then
  begin
    PluginJobSetForeground(Info.Id, False);
    Exit;
  end;
  Job := ActiveJob;
  if Job <> nil then
    Job.BackgroundJob;
end;

procedure TPanelJobList.PanelJob;
var
  Info: TPluginJobInfo;
begin
  if ForegroundPluginJob(Info) and Info.CanAttach then
    PluginJobAttach(Info.Id);
end;

procedure TPanelJobList.ForegroundJob;
var
  Job: TPanelJobController;
begin
  Job := ActiveJob;
  if Job <> nil then
    Job.ForegroundJob;
end;

procedure TPanelJobList.ForegroundJobByIndex(AIndex: Integer);
var
  Job: TPanelJobController;
  Id: Integer;
begin
  Id := JobIdAt(AIndex);
  if IsPluginJob(Id) then
  begin
    if not PluginJobOpen(Id - cPluginJobIdBase) then
      PluginJobSetForeground(Id - cPluginJobIdBase, True);
    Exit;
  end;
  Job := JobById(Id);
  if Job <> nil then
    Job.ForegroundJob;
end;

procedure TPanelJobList.RestoreJobById(AId: Integer);
var
  Job: TPanelJobController;
begin
  if IsPluginJob(AId) then
  begin
    if not PluginJobOpen(AId - cPluginJobIdBase) then
      PluginJobSetForeground(AId - cPluginJobIdBase, True);
    Exit;
  end;
  Job := JobById(AId);
  if Job = nil then
    Exit;
  if JobIsAskPhase(Job.Phase) then
    ReplayAsk(Job)
  else
    Job.ForegroundJob;
end;

function TPanelJobList.IsForegroundRunning: Boolean;
var
  Job: TPanelJobState;
begin
  Result := TryProgressDialogState(Job);
end;

function TPanelJobList.TryProgressDialogState(out AJob: TPanelJobState): Boolean;
var
  Job: TPanelJobController;
  Info: TPluginJobInfo;
begin
  for Job in FItems do
    if JobWantsProgressDialog(Job.State) then
    begin
      AJob := Job.State;
      Exit(True);
    end;
  if ForegroundPluginJob(Info) then
  begin
    AJob := PluginJobToState(Info);
    Exit(True);
  end;
  AJob := Default(TPanelJobState);
  Result := False;
end;

procedure TPanelJobList.ResolveOverwriteAsk(AAction: TJobConflictAction;
  ARemember: Boolean; const ARenameName: string);
var
  Job: TPanelJobController;
begin
  Job := AskJob;
  if Job = nil then
    Job := ActiveJob;
  FAskJobId := 0;
  if Job <> nil then
    Job.ResolveOverwriteAsk(AAction, ARemember, ARenameName);
  TryOpenNextAsk;
end;

procedure TPanelJobList.ResolveDeleteAsk(AAction: TJobDeleteFailAction);
var
  Job: TPanelJobController;
begin
  Job := AskJob;
  if Job = nil then
    Job := ActiveJob;
  FAskJobId := 0;
  if Job <> nil then
    Job.ResolveDeleteAsk(AAction);
  TryOpenNextAsk;
end;

procedure TPanelJobList.ResolveIOErrorAsk(AAction: TJobIOErrorAction);
var
  Job: TPanelJobController;
begin
  Job := AskJob;
  if Job = nil then
    Job := ActiveJob;
  FAskJobId := 0;
  if Job <> nil then
    Job.ResolveIOErrorAsk(AAction);
  TryOpenNextAsk;
end;

procedure TPanelJobList.RequestCancel;
var
  Job: TPanelJobController;
  Info: TPluginJobInfo;
begin
  Job := OverlayJob;
  if Job = nil then
    Job := AskJob;
  if (Job = nil) and ForegroundPluginJob(Info) then
  begin
    PluginJobCancel(Info.Id);
    Exit;
  end;
  if Job = nil then
    Job := ActiveJob;
  if Job <> nil then
    Job.RequestCancel;
end;

procedure TPanelJobList.CancelJobByIndex(AIndex: Integer);
var
  Job: TPanelJobController;
  Id: Integer;
begin
  Id := JobIdAt(AIndex);
  if IsPluginJob(Id) then
  begin
    PluginJobCancel(Id - cPluginJobIdBase);
    Exit;
  end;
  Job := JobById(Id);
  if Job = nil then
    Exit;
  Job.RequestCancel;
  if Job.Phase in [pjpConfirm, pjpQueued, pjpError] then
    Job.CloseJobUi;
end;

procedure TPanelJobList.CancelAll;
var
  Job: TPanelJobController;
  State: TPanelJobState;
begin
  for State in PluginJobStates do
    PluginJobCancel(State.Id - cPluginJobIdBase);
  for Job in FItems do
  begin
    Job.RequestCancel;
    if Job.Phase in [pjpConfirm, pjpQueued, pjpError] then
      Job.CloseJobUi;
  end;
end;

procedure TPanelJobList.CloseJobUi;
var
  Job: TPanelJobController;
begin
  Job := ConfirmingJob;
  if Job = nil then
    Job := OverlayJob;
  if Job = nil then
    Job := AskJob;
  if Job = nil then
    Job := ActiveJob;
  if Job <> nil then
    Job.CloseJobUi;
end;

procedure TPanelJobList.CloseAll;
var
  I: Integer;
begin
  for I := FItems.Count - 1 downto 0 do
    FItems[I].CloseJobUi;
  PruneIdleJobs;
end;

procedure TPanelJobList.LayoutJobPopup(const AClientWidth,
  AClientHeight: Integer);
var
  Job: TPanelJobController;
begin
  Job := OverlayJob;
  if Job <> nil then
    Job.LayoutJobPopup(AClientWidth, AClientHeight);
end;

procedure TPanelJobList.DrawJobPopup(const AGrid: TTerminalGrid;
  AClientWidth, AClientHeight: Integer);
var
  Job: TPanelJobController;
begin
  Job := OverlayJob;
  if Job <> nil then
    Job.DrawJobPopup(AGrid, AClientWidth, AClientHeight);
end;

function TPanelJobList.HandleJobInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
var
  Job: TPanelJobController;
begin
  Job := OverlayJob;
  if Job = nil then
    Job := AskJob;
  if Job = nil then
    Exit(False);
  Result := Job.HandleJobInput(AKey, AShift, AKeyChar);
end;

end.

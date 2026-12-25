unit uDualPanelJobRules;

{ Pure job-UI predicates and conflict rules. No FMX - used by Dual Panel
  and by console tests. }

interface

uses
  System.SysUtils, System.Math, System.Generics.Collections,
  uDualPanelUiTypes, uTerminalTypes, uVfsTypes, uPlatformPaths;

type
  TSourceMark = (smNone, smDeletePending, smDeleteCurrent, smMovePending, smMoveCurrent);
  TSourceMarkLookup = function(const AURI: string): TSourceMark of object;

  TJobSourceIndex = class(TDictionary<string, Integer>)
  public
    constructor Create(const ASources: TArray<string>);
    function Mark(const AJob: TPanelJobState; const AURI: string): TSourceMark;
  end;

const
  cMaxPanelJobs = 8;
  cUnpackSourceError = 'Select a supported archive or items inside an archive';

var
  /// <summary>Copy and move jobs that touch the same drive run one after
  /// another, so two transfers do not fight for one disk.</summary>
  JobSerializePerVolume: Boolean = True;

type
  /// <summary>What a conflict rule needs to know about one of the two files.</summary>
  TConflictFileInfo = record
    Size: Int64;
    WriteUtc: TDateTime;
  end;

/// <summary>True for the actions that decide each conflict from the two files
/// instead of answering it once: overwrite if newer, overwrite if the size
/// differs, rename automatically.</summary>
function ConflictActionIsRule(AAction: TJobConflictAction): Boolean;
/// <summary>The answer a conflict rule gives for one pair of files. A rule that
/// does not overwrite answers vcaSkip; vcaRename means "use a free name", the
/// caller picks it with UniqueConflictPath. Other actions map to their plain
/// answer.</summary>
function ConflictRuleDecision(AAction: TJobConflictAction; const ASrc,
  ADst: TConflictFileInfo): TVfsConflictAction;
/// <summary>The first name of the form "base (2).ext", "base (3).ext", ... for
/// which AExists is False, next to APath.</summary>
function UniqueConflictPath(const APath: string;
  const AExists: TFunc<string, Boolean>): string;
/// <summary>File name of the first free copy next to ASourcePath. A file
/// keeps the extension of that file ("report.pdf (2).txt"). A directory has
/// no extension, so the counter follows the whole name ("My.Folder (2)").
/// AExists reports whether a candidate path is taken. Empty when
/// ASourcePath is empty.</summary>
function SuggestCopyInPlaceName(const ASourcePath: string;
  const AExists: TFunc<string, Boolean>): string;

function JobKindTitle(AKind: TPanelJobKind; ADeleteToRecycleBin: Boolean): string;
/// <summary>One cell that tells the operations apart: copy, move, recycle,
/// permanent delete, pack, unpack. Used by the tab bar chips and the job list.</summary>
function JobKindGlyph(AKind: TPanelJobKind; ADeleteToRecycleBin: Boolean): Char;
function JobOwnsInput(const AJob: TPanelJobState): Boolean;
function JobBlocksPanelInput(const AJob: TPanelJobState): Boolean;
function JobBlocksNewOperation(const AJob: TPanelJobState): Boolean;
function JobShowsOverlay(const AJob: TPanelJobState): Boolean;
function JobWantsProgressDialog(const AJob: TPanelJobState): Boolean;
function JobProgressResourceName(const AJob: TPanelJobState): string;
/// <summary>How a progress bar of AWidth cells with its percentage is laid
/// out: the cells of the bar itself, how many of them are filled, and the
/// percentage text that follows after one space.</summary>
procedure JobProgressBarParts(AWidth, APct: Integer; out ABarW, AFillW: Integer;
  out APctStr: string);
function FormatJobProgressBar(AWidth, APct: Integer): string;
function JobProgressSrcLine(const AJob: TPanelJobState; AMaxLen: Integer): string;
function JobProgressDstLine(const AJob: TPanelJobState; AMaxLen: Integer): string;
/// <summary>The question for deleting one item split in three: the words
/// before the name, the quoted name, the words after it ("Move file", "name" in
/// quotes, "to Recycle Bin?"). False when ASource has no name.</summary>
function JobDeleteOneParts(const ASource: string; ARecycle: Boolean;
  out APrefix, AName, ASuffix: string): Boolean;
/// <summary>True when every source is a file or folder on disk (file:// outside
/// an archive). Only those have a Recycle Bin: archives and plugin lists
/// (processes, services, remote folders) delete for good whatever the mode.</summary>
function JobCanRecycle(const ASources: TArray<string>): Boolean;
function JobProgressVerb(AKind: TPanelJobKind): string;
function JobProgressCountLine(const ALabel: string; ADone, ATotal: Int64;
  AInnerW: Integer): string;
function JobFilePercent(const AJob: TPanelJobState): Integer;
function JobDeletePercent(const AJob: TPanelJobState): Integer;
function JobIsAskPhase(APhase: TPanelJobPhase): Boolean;
function JobIsBusy(const AJob: TPanelJobState): Boolean;
/// <summary>True when the armed action is due: the queue is empty and nothing
/// failed or was cancelled since it last ran dry.</summary>
function QueueActionShouldFire(AAction: TQueueAction; ABusyJobs: Integer;
  AAnyFailed: Boolean): Boolean;
/// <summary>The action for a drop-down index (0 none, 1 sleep, 2 shut down,
/// 3 close the program); anything else is none.</summary>
function QueueActionFromIndex(AIndex: Integer): TQueueAction;
function JobProgressPercent(const AJob: TPanelJobState): Integer;
function FormatJobProgressLine(const AJob: TPanelJobState): string;

const
  /// <summary>Widths of the job list columns (task, item, files, percent,
  /// state); the dialog's header text in each language pads its titles to the
  /// same widths.</summary>
  cJobListTaskW = 13;
  cJobListItemW = 23;
  cJobListFilesW = 11;
  cJobListPctW = 4;
  cJobListStateW = 12;

/// <summary>One row of the background jobs list: the columns above, one space apart.</summary>
function FormatJobListLine(const AJob: TPanelJobState): string;

/// <summary>A speed limit as shown in the job list: "5 MB/s", "512 KB/s".</summary>
function JobSpeedText(AKBps: Integer): string;
/// <summary>The limit that follows ACurrentKBps in the preset cycle
/// (none, 1, 5, 20, 100 MB/s, none).</summary>
function NextJobSpeedKB(ACurrentKBps: Integer): Integer;
/// <summary>True when the job is on hold (paused and not finished).</summary>
function JobIsHeld(const AJob: TPanelJobState): Boolean;

type
  TJobTaskbarState = (jtsNone, jtsIndeterminate, jtsNormal, jtsPaused, jtsError);

/// <summary>What the application's taskbar button shows for the jobs in AJobs:
/// a job waiting for an answer is "paused", a failed one "error", running ones
/// "normal" with their mean percent in APercent, queued ones only "indeterminate".
/// Jobs still on their confirm dialog count for nothing.</summary>
function JobTaskbarProgress(const AJobs: TArray<TPanelJobState>;
  out APercent: Integer): TJobTaskbarState;

function JobOriginSrcDir(const ASources: TArray<string>): string;
function JobOriginDstDir(const ADestDirURI: string;
  const ADestURIs: TArray<string>): string;
function JobReloadTouchesUri(const APanelUri, AOriginUri: string): Boolean;
function UriIsSameOrAncestor(const AMaybeAncestor, AUri: string): Boolean;

function JobArchiveKey(const AURI: string): string;
function JobSftpAuthority(const AURI: string): string;
function JobUrisOverlap(const A, B: string): Boolean;
function CollectJobTouchUris(const AJob: TPanelJobState): TArray<string>;
/// <summary>Items the job itself processes (sources and explicit targets),
/// without the panel directories it was started from.</summary>
function CollectJobItemUris(const AJob: TPanelJobState): TArray<string>;
function CanRunParallel(const ANew, AExisting: TPanelJobState): Boolean;

function CanStartAnotherJob(ABusyCount: Integer): Boolean;
function JobConfirmWantsBackground(const AControlId: string): Boolean;

type
  TJobProgressSnapshot = record
    Title: string;
    IsError: Boolean;
    Message: string;
    Verb: string;
    Src: string;
    Dst: string;
    FileBar: string;
    Files: string;
    /// <summary>"Skipped: N" for a copy or move, empty for other jobs.</summary>
    Skipped: string;
    Bytes: string;
    TotalBar: string;
    Timing: string;
  end;

function BuildJobProgressSnapshot(const AJob: TPanelJobState;
  AInnerW: Integer): TJobProgressSnapshot;

/// <summary>Line AIndex (0-based) of a plugin job's status text; '' past the last line.</summary>
function PluginStatusLine(const AText: string; AIndex: Integer): string;

function ResolveUnpackSource(const AURI: string; out ASourceURI, AName: string): Boolean;

implementation

uses
  System.IOUtils, uDialogTypes, uDialogResources, uStrings, uVfsRegistry, uCharWidth;

function ResolveUnpackSource(const AURI: string; out ASourceURI, AName: string): Boolean;
var
  Backend: IVirtualFileSystem;
begin
  ASourceURI := AURI;
  AName := FileUriTitle(AURI);
  if AName.EndsWith('/') then
    Delete(AName, Length(AName), 1);
  if HasArchiveChain(AURI) then
    Exit(True);

  if IsZipFileName(AName) then
    ASourceURI := EnsureArchiveRootUri(AURI)
  else
  begin
    if not AURI.StartsWith('file://', True) then
      Exit(False);
    // The plugin detects formats by content, including unlisted extensions.
    ASourceURI := PathToSevenZipRootUri(FileUriToPath(AURI));
    if not GlobalVfsRegistry.TryResolve(ASourceURI, Backend) then
      Exit(False);
  end;

  AName := ChangeFileExt(AName, '');
  Result := (ASourceURI <> '') and (AName <> '') and (AName <> '.') and (AName <> '..');
end;

function JobCanRecycle(const ASources: TArray<string>): Boolean;
var
  S: string;
begin
  Result := Length(ASources) > 0;
  for S in ASources do
    if not S.StartsWith('file://', True) or HasArchiveChain(S) then
      Exit(False);
end;

function JobDeleteOneParts(const ASource: string; ARecycle: Boolean;
  out APrefix, AName, ASuffix: string): Boolean;
var
  Path, Kind, Text, Open, Close: string;
  P: Integer;
begin
  AName := FileUriTitle(ASource);
  if (AName <> '') and (AName[Length(AName)] = '/') then
    Delete(AName, Length(AName), 1);
  APrefix := '';
  ASuffix := '';
  Result := AName <> '';
  if not Result then
    Exit;
  Path := FileUriToPath(ASource);
  if HasArchiveChain(ASource) or (Path = '') then
    Kind := T('ui.job.kindItem', 'item')
  else if TDirectory.Exists(WinApiPath(Path)) then
    Kind := T('ui.job.kindFolder', 'folder')
  else
    Kind := T('ui.job.kindFile', 'file');
  if ARecycle then
    Text := T('ui.job.confirmRecycleOne', 'Move %s "%s" to Recycle Bin?', [Kind, '%s'])
  else
    Text := T('ui.job.confirmDeletePermanentOne', 'Permanently delete %s "%s"?', [Kind, '%s']);
  P := Pos('%s', Text);
  if P = 0 then
  begin
    APrefix := Text;
    Exit;
  end;
  APrefix := Copy(Text, 1, P - 1);
  ASuffix := Copy(Text, P + 2, MaxInt);
  Open := '';
  Close := '';
  if (APrefix <> '') and CharInSet(APrefix[Length(APrefix)], ['"', '`', #$00AB]) then
  begin
    Open := APrefix[Length(APrefix)];
    Delete(APrefix, Length(APrefix), 1);
  end;
  if (ASuffix <> '') and CharInSet(ASuffix[1], ['"', '`', #$00BB]) then
  begin
    Close := ASuffix[1];
    Delete(ASuffix, 1, 1);
  end;
  APrefix := Trim(APrefix);
  ASuffix := Trim(ASuffix);
  AName := Open + AName + Close;
end;

function ConflictActionIsRule(AAction: TJobConflictAction): Boolean;
begin
  Result := AAction in [jcaOverwriteNewer, jcaOverwriteDiffSize, jcaAutoRename];
end;

function ConflictRuleDecision(AAction: TJobConflictAction; const ASrc,
  ADst: TConflictFileInfo): TVfsConflictAction;
begin
  case AAction of
    jcaOverwriteNewer:
      if CompareFileTimes(ASrc.WriteUtc, ADst.WriteUtc) > 0 then
        Result := vcaOverwrite
      else
        Result := vcaSkip;
    jcaOverwriteDiffSize:
      if ASrc.Size <> ADst.Size then
        Result := vcaOverwrite
      else
        Result := vcaSkip;
    jcaAutoRename: Result := vcaRename;
    jcaSkip: Result := vcaSkip;
    jcaAppend: Result := vcaAppend;
    jcaCancel: Result := vcaCancel;
  else
    Result := vcaOverwrite;
  end;
end;

function UniqueConflictPath(const APath: string;
  const AExists: TFunc<string, Boolean>): string;
var
  Dir, Name, Base, Ext: string;
  N: Integer;
begin
  Dir := ExtractFilePath(APath);
  Name := ExtractFileName(APath);
  // A trailing-dot mark means "no extension"; keep it on the free name.
  if NameMarksNoExtension(Name) then
  begin
    Base := StripNoExtensionMark(Name);
    Ext := '.';
  end
  else
  begin
    Ext := ExtractFileExt(Name);
    Base := ChangeFileExt(Name, '');
  end;
  N := 2;
  repeat
    Result := Dir + Base + ' (' + IntToStr(N) + ')' + Ext;
    Inc(N);
  until not AExists(Result);
end;

function SuggestCopyInPlaceName(const ASourcePath: string;
  const AExists: TFunc<string, Boolean>): string;
var
  Path, Dir, Name, Mark, Candidate: string;
  N: Integer;
begin
  Result := '';
  Path := ExcludeTrailingPathDelimiter(ASourcePath);
  if (Path = '') or not Assigned(AExists) then
    Exit;
  // The extension belongs to the file on disk. A directory has none, so
  // "My.Folder" is not split. A file "report.pdf.txt" keeps ".txt".
  // A no-extension mark stays on the disk name for the free-name probe and is
  // stripped from what the dialog shows.
  if not TDirectory.Exists(WinApiPath(Path)) then
  begin
    Result := DialogNameFromDiskName(ExtractFileName(UniqueConflictPath(Path, AExists)));
    Exit;
  end;
  Dir := ExtractFilePath(Path);
  Name := ExtractFileName(Path);
  Mark := '';
  if NameMarksNoExtension(Name) then
  begin
    Name := StripNoExtensionMark(Name);
    Mark := '.';
  end;
  N := 2;
  repeat
    Candidate := Name + ' (' + IntToStr(N) + ')';
    Inc(N);
  until not AExists(Dir + Candidate + Mark);
  Result := Candidate;
end;

function JobKindTitle(AKind: TPanelJobKind; ADeleteToRecycleBin: Boolean): string;
begin
  case AKind of
    pjkCopy: Result := T('ui.job.titleCopy', 'Copy');
    pjkMove: Result := T('ui.job.titleMove', 'Move');
    pjkPack: Result := T('ui.job.titlePack', 'Pack');
    pjkUnpack: Result := T('ui.job.titleUnpack', 'Unpack');
    pjkPlugin: Result := T('ui.job.titlePlugin', 'Plugin');
    pjkDelete:
      if ADeleteToRecycleBin then
        Result := T('ui.job.titleRecycle', 'Recycle')
      else
        Result := T('ui.job.titleDelete', 'Delete');
  else
    Result := T('ui.job.titleGeneric', 'Job');
  end;
end;

function JobKindGlyph(AKind: TPanelJobKind; ADeleteToRecycleBin: Boolean): Char;
begin
  case AKind of
    pjkCopy: Result := #$00BB;
    pjkMove: Result := #$25BA;
    pjkPack: Result := #$25A0;
    pjkUnpack: Result := #$25A1;
    pjkPlugin: Result := #$25C6;
    pjkDelete:
      if ADeleteToRecycleBin then
        Result := #$25BC
      else
        Result := #$203C;
  else
    Result := '?';
  end;
end;

function JobIsAskPhase(APhase: TPanelJobPhase): Boolean;
begin
  Result := APhase in [pjpOverwriteAsk, pjpDeleteAsk, pjpIOErrorAsk];
end;

constructor TJobSourceIndex.Create(const ASources: TArray<string>);
var
  I: Integer;
begin
  inherited Create(Length(ASources));
  for I := 0 to High(ASources) do
    AddOrSetValue(VfsUriKey(ASources[I]), I);
end;

function TJobSourceIndex.Mark(const AJob: TPanelJobState; const AURI: string): TSourceMark;
var
  I: Integer;
  Current: Boolean;
begin
  Result := smNone;
  if (AJob.Presentation <> jpBackground) or
     not (AJob.Phase in [pjpQueued, pjpRunning, pjpOverwriteAsk, pjpDeleteAsk, pjpIOErrorAsk]) or
     not (AJob.Kind in [pjkMove, pjkDelete]) then
    Exit;
  if not TryGetValue(VfsUriKey(AURI), I) or (I < AJob.Index) then
    Exit;
  Current := (I = AJob.Index) and (AJob.Phase <> pjpQueued);
  if AJob.Kind = pjkDelete then
  begin
    if Current then Exit(smDeleteCurrent);
    Result := smDeletePending;
  end
  else
  begin
    if Current then Exit(smMoveCurrent);
    Result := smMovePending;
  end;
end;

function JobIsBusy(const AJob: TPanelJobState): Boolean;
begin
  Result := AJob.Phase <> pjpNone;
end;

function QueueActionShouldFire(AAction: TQueueAction; ABusyJobs: Integer;
  AAnyFailed: Boolean): Boolean;
begin
  Result := (AAction <> qaNone) and (ABusyJobs = 0) and not AAnyFailed;
end;

function QueueActionFromIndex(AIndex: Integer): TQueueAction;
begin
  if (AIndex >= Ord(Low(TQueueAction))) and (AIndex <= Ord(High(TQueueAction))) then
    Result := TQueueAction(AIndex)
  else
    Result := qaNone;
end;

function JobOwnsInput(const AJob: TPanelJobState): Boolean;
begin
  if JobIsAskPhase(AJob.Phase) then
    Exit(True);
  if AJob.Phase in [pjpRunning, pjpError] then
    Exit(AJob.Presentation = jpForeground);
  Result := False;
end;

function JobBlocksPanelInput(const AJob: TPanelJobState): Boolean;
begin
  Result := JobOwnsInput(AJob);
end;

function JobBlocksNewOperation(const AJob: TPanelJobState): Boolean;
begin
  case AJob.Phase of
    pjpNone, pjpQueued:
      Result := False;
    pjpConfirm:
      Result := True;
    pjpOverwriteAsk, pjpDeleteAsk, pjpIOErrorAsk:
      Result := True;
    pjpRunning, pjpError:
      Result := AJob.Presentation = jpForeground;
  else
    Result := True;
  end;
end;

function JobShowsOverlay(const AJob: TPanelJobState): Boolean;
begin
  { Overlay retired: F5/F6/F8 progress is hdkJobProgress (JSON). }
  Result := False;
end;

function JobWantsProgressDialog(const AJob: TPanelJobState): Boolean;
begin
  Result := (AJob.Phase in [pjpRunning, pjpError]) and
    (AJob.Presentation = jpForeground);
end;

function JobProgressResourceName(const AJob: TPanelJobState): string;
begin
  if AJob.Phase = pjpError then
    Result := cResDialogJobProgressError
  else if AJob.Kind = pjkDelete then
    Result := cResDialogJobProgressDelete
  else if (AJob.Kind = pjkPlugin) and AJob.CanAttach then
    Result := cResDialogJobProgressSearch
  else if AJob.Kind = pjkPlugin then
    Result := cResDialogJobProgressPlugin
  else
    Result := cResDialogJobProgress;
end;

function FormatJobGroupedInt64(AValue: Int64): string;
var
  S: string;
  I, Digits, OutLen, J: Integer;
begin
  if AValue < 0 then
    AValue := 0;
  S := IntToStr(AValue);
  Digits := Length(S);
  OutLen := Digits + (Digits - 1) div 3;
  SetLength(Result, OutLen);
  J := OutLen;
  for I := Digits downto 1 do
  begin
    Result[J] := S[I];
    Dec(J);
    if ((Digits - I + 1) mod 3 = 0) and (I > 1) then
    begin
      Result[J] := ' ';
      Dec(J);
    end;
  end;
end;

// "Preparing to delete... 1:23": the text plus the time spent, once it is
// long enough to matter.
function JobScanVerb(const AText: string; AElapsedSec: Integer): string;
begin
  if AElapsedSec < 1 then
    Result := AText
  else
    Result := Format('%s %d:%.2d', [AText, AElapsedSec div 60, AElapsedSec mod 60]);
end;

function PluginStatusLine(const AText: string; AIndex: Integer): string;
var
  Lines: TArray<string>;
begin
  Lines := AText.Split([#10]);
  if (AIndex >= 0) and (AIndex < Length(Lines)) then
    Result := Trim(Lines[AIndex])
  else
    Result := '';
end;

const
  // Four hour digits and two pairs of minutes and seconds fit ten cells.
  MaxJobSeconds = 10000 * 3600 - 1;

function JobDuration(ASeconds: Int64): string;
begin
  if (ASeconds <= 0) or (ASeconds > MaxJobSeconds) then
    Exit('');
  Result := Format('%.2d:%.2d:%.2d', [ASeconds div 3600,
    ASeconds div 60 mod 60, ASeconds mod 60]);
end;

function JobByteRate(ARate: Double): string;
var
  UnitText: string;
begin
  if ARate < 1024 then
    Exit(FormatFloat('0.##', ARate) + ' ' + T('ui.job.rateB', 'B/s'));
  ARate := ARate / 1024;
  if ARate < 1024 then
    UnitText := T('ui.job.rateKB', 'KB/s')
  else
  begin
    ARate := ARate / 1024;
    if ARate < 1024 then
      UnitText := T('ui.job.rateMB', 'MB/s')
    else
    begin
      ARate := ARate / 1024;
      UnitText := T('ui.job.rateGB', 'GB/s');
    end;
  end;
  Result := FormatFloat('0.##', ARate) + ' ' + UnitText;
end;

function JobTiming(const AJob: TPanelJobState): string;
const
  RateWidth = 19;
  ClockWidth = 10;
var
  Rate, Elapsed, Remaining: string;
  Sep: Integer;
  Done, Total, Seconds, LeftSec: Double;
  Known, CountMoves: Boolean;
begin
  if not (AJob.Kind in [pjkCopy, pjkMove, pjkDelete]) then
    Exit('');
  Rate := '-';
  Elapsed := JobDuration(AJob.ElapsedMs div 1000);
  Remaining := '';
  Seconds := AJob.ElapsedMs / 1000;
  if (Seconds >= 1) and not AJob.Scanning and not AJob.Paused then
  begin
    Known := AJob.TotalsReady or (Length(AJob.Sources) = 1);
    // A rename reports one step per source, regardless of its byte size.
    CountMoves := (AJob.Kind = pjkMove) and (AJob.ProgressTotal <= 1) and
      (AJob.ProgressDone <= 1) and (AJob.BytesDoneBase <= AJob.Index) and
      (not AJob.TotalsReady or (AJob.BytesTotal > Length(AJob.Sources)));
    if CountMoves or (AJob.Kind = pjkDelete) then
    begin
      if CountMoves or AJob.Recycling then
      begin
        // Shell work units describe a fraction of one selected item.
        Done := AJob.Index;
        Total := Length(AJob.Sources);
        if AJob.ProgressTotal > 0 then
          Done := Done + EnsureRange(AJob.ProgressDone / AJob.ProgressTotal, 0.0, 1.0);
        Known := True;
      end
      else
      begin
        Done := AJob.DeletedItemsBase + AJob.ProgressDone;
        Total := Max(Int64(AJob.FilesTotal), AJob.DeletedItemsBase + AJob.ProgressTotal);
      end;
      if not CountMoves and not AJob.Recycling and
         (AJob.DeletedBytesBase + AJob.FileProgressDone > 0) then
        Rate := JobByteRate((AJob.DeletedBytesBase + AJob.FileProgressDone) / Seconds)
      else if Done > 0 then
        Rate := FormatFloat('0.##', Done / Seconds) + ' ' + T('ui.job.rateItems', 'items/s');
    end
    else
    begin
      Done := AJob.BytesDoneBase + AJob.ProgressDone;
      Total := AJob.BytesTotal;
      if Done > 0 then
        Rate := JobByteRate(Done / Seconds);
    end;
    if Known and (Elapsed <> '') and (Done > 0) and (Total > Done) and
       (AJob.ProgressDone >= 0) and (AJob.ProgressTotal >= 0) and
       ((AJob.ProgressTotal = 0) or (AJob.ProgressDone <= AJob.ProgressTotal)) and
       not AJob.Stopping and not JobCancelRequested(AJob.Cancel) then
    begin
      LeftSec := (Total - Done) / Done * Seconds;
      if (LeftSec > 0) and (LeftSec <= MaxJobSeconds) then
        Remaining := JobDuration(Ceil(LeftSec));
    end;
  end;
  // Align the unit and reserve display cells for translated labels.
  Sep := Pos(' ', Rate);
  if Sep = 0 then
    Sep := Length(Rate) + 1;
  Rate := StringOfChar(' ', Max(0, 9 - Sep)) + Rate;
  Rate := Rate + StringOfChar(' ', Max(0, RateWidth - TextDisplayWidth(Rate)));
  Result := T('ui.job.timing', 'Speed %s    Elapsed %s    Remaining %s',
    [Rate, Elapsed.PadRight(ClockWidth),
     Remaining.PadRight(ClockWidth)]);
end;

function BuildJobProgressSnapshot(const AJob: TPanelJobState;
  AInnerW: Integer): TJobProgressSnapshot;
var
  FilesDone, FilesTotal: Integer;
  BytesNow, BytesTot: Int64;
  InnerW: Integer;
  SkippedLabel, SkippedValue: string;
begin
  InnerW := Max(AInnerW, 8);
  Result := Default(TJobProgressSnapshot);
  Result.Title := JobKindTitle(AJob.Kind, AJob.DeleteToRecycleBin);
  if AJob.Phase = pjpError then
  begin
    Result.IsError := True;
    Result.Message := AJob.Message;
    if Result.Message = '' then
      Result.Message := T('ui.job.error', 'Error');
    Exit;
  end;
  if AJob.Kind = pjkPlugin then
  begin
    // Message holds the job's title, CurrentName its status text.
    if AJob.Message <> '' then
      Result.Title := AJob.Message;
    // The status text is "statistics" or "statistics<LF>current location".
    if AJob.Stopping then
      Result.Verb := T('ui.job.cancelling', 'Cancelling...')
    else
      Result.Verb := PluginStatusLine(AJob.CurrentName, 0);
    Result.Src := PluginStatusLine(AJob.CurrentName, 1);
    if Length(Result.Src) > InnerW then
      Result.Src := '...' + Copy(Result.Src, Length(Result.Src) - InnerW + 4, InnerW - 3);
    if AJob.BytesTotal > 0 then
      Result.FileBar := FormatJobProgressBar(InnerW, JobProgressPercent(AJob));
    Exit;
  end;
  // The worker stops at its next cancellation check, which can take a while
  // on a large file; the dialog says so instead of looking like it still works.
  if Assigned(AJob.Cancel) and AJob.Cancel.IsCancellationRequested then
    Result.Verb := T('ui.job.cancelling', 'Cancelling...')
  else if AJob.Scanning and (AJob.Kind = pjkDelete) and AJob.DeleteToRecycleBin then
    Result.Verb := JobScanVerb(T('ui.job.preparingDelete', 'Preparing to delete...'),
      AJob.ScanElapsedSec)
  else if AJob.Scanning then
    Result.Verb := JobScanVerb(T('ui.job.scanning', 'Scanning the folder'),
      AJob.ScanElapsedSec)
  else
    Result.Verb := JobProgressVerb(AJob.Kind);
  Result.Src := JobProgressSrcLine(AJob, InnerW);
  Result.Dst := JobProgressDstLine(AJob, InnerW);
  if AJob.Kind = pjkDelete then
    Result.FileBar := FormatJobProgressBar(InnerW, JobDeletePercent(AJob))
  else
    Result.FileBar := FormatJobProgressBar(InnerW, JobFilePercent(AJob));
  FilesTotal := AJob.FilesTotal;
  if FilesTotal < 1 then
    FilesTotal := Length(AJob.Sources);
  FilesDone := EnsureRange(AJob.FilesDone, 0, FilesTotal);
  Result.Files := JobProgressCountLine(T('ui.job.filesLabel', 'Files:'), FilesDone, FilesTotal, InnerW);
  if AJob.Kind in [pjkCopy, pjkMove] then
  begin
    SkippedLabel := T('ui.job.skippedLabel', 'Skipped:');
    SkippedValue := FormatJobGroupedInt64(Max(AJob.FilesSkipped, 0));
    Result.Skipped := SkippedLabel + StringOfChar(' ',
      Max(InnerW - Length(SkippedLabel) - Length(SkippedValue), 1)) + SkippedValue;
  end;
  BytesNow := AJob.BytesDoneBase + AJob.ProgressDone;
  BytesTot := AJob.BytesTotal;
  if BytesTot < BytesNow then
    BytesTot := BytesNow;
  Result.Bytes := JobProgressCountLine(T('ui.job.bytesLabel', 'Bytes:'), BytesNow, BytesTot, InnerW);
  Result.TotalBar := FormatJobProgressBar(InnerW, JobProgressPercent(AJob));
  Result.Timing := JobTiming(AJob);
end;

function JobEllipsizeLeft(const AText: string; AMaxLen: Integer): string;
begin
  if AMaxLen < 1 then
    Exit('');
  if Length(AText) <= AMaxLen then
    Exit(AText);
  if AMaxLen <= 2 then
    Exit(Copy(AText, 1, AMaxLen));
  Result := '..' + Copy(AText, Length(AText) - (AMaxLen - 2) + 1, AMaxLen - 2);
end;

procedure JobProgressBarParts(AWidth, APct: Integer; out ABarW, AFillW: Integer;
  out APctStr: string);
var
  Pct: Integer;
begin
  Pct := EnsureRange(APct, 0, 100);
  APctStr := Format('%3d%%', [Pct]);
  ABarW := Max(AWidth - Length(APctStr) - 1, 4);
  AFillW := EnsureRange(Round(ABarW * Pct / 100), 0, ABarW);
end;

function FormatJobProgressBar(AWidth, APct: Integer): string;
var
  PctStr: string;
  BarW, FillW: Integer;
begin
  JobProgressBarParts(AWidth, APct, BarW, FillW, PctStr);
  Result := StringOfChar(chBlock, FillW) + StringOfChar(chShadeLight, BarW - FillW) +
    ' ' + PctStr;
end;

function JobProgressVerb(AKind: TPanelJobKind): string;
begin
  case AKind of
    pjkMove: Result := T('ui.job.verbMove', 'Moving the file');
    pjkPack: Result := T('ui.job.verbPack', 'Packing');
    pjkUnpack: Result := T('ui.job.verbUnpack', 'Unpacking');
    pjkDelete: Result := T('ui.job.verbDelete', 'Deleting');
  else
    Result := T('ui.job.verbCopy', 'Copying the file');
  end;
end;

function JobProgressSrcLine(const AJob: TPanelJobState; AMaxLen: Integer): string;
begin
  Result := AJob.CurrentSrcPath;
  if Result = '' then
    Result := AJob.CurrentName;
  if Result = '' then
    Result := Format(T('ui.job.itemOf', 'Item %d/%d'),
      [AJob.Index + 1, Length(AJob.Sources)]);
  Result := JobEllipsizeLeft(Result, AMaxLen);
end;

function JobProgressDstLine(const AJob: TPanelJobState; AMaxLen: Integer): string;
begin
  Result := AJob.CurrentDstPath;
  if Result = '' then
  begin
    Result := FileUriToPath(AJob.DestDirURI);
    if Result = '' then
      Result := VfsUriTitle(AJob.DestDirURI);
  end;
  Result := JobEllipsizeLeft(Result, AMaxLen);
end;

function JobProgressCountLine(const ALabel: string; ADone, ATotal: Int64;
  AInnerW: Integer): string;
var
  Right: string;
begin
  Right := Format('%s / %s', [FormatJobGroupedInt64(ADone), FormatJobGroupedInt64(ATotal)]);
  Result := ALabel + StringOfChar(' ', Max(AInnerW - Length(ALabel) - Length(Right), 1)) +
    Right;
  if Length(Result) > AInnerW then
    Result := Copy(Result, 1, AInnerW);
end;

function JobFilePercent(const AJob: TPanelJobState): Integer;
begin
  if AJob.FileProgressTotal > 0 then
    Result := EnsureRange(Round(100 * AJob.FileProgressDone / AJob.FileProgressTotal), 0, 100)
  else
    Result := 0;
end;

function JobDeletePercent(const AJob: TPanelJobState): Integer;
begin
  // While the next item is being read the item counters still hold the
  // previous item's values; the finished items are all there is to show.
  if (AJob.ProgressTotal > 0) and not AJob.Scanning then
    Result := EnsureRange(Round(100 * AJob.ProgressDone / AJob.ProgressTotal), 0, 100)
  else if AJob.FilesTotal > 0 then
    // Items finished so far: the one being deleted is not done yet.
    Result := EnsureRange(Round(100 * AJob.Index / AJob.FilesTotal), 0, 100)
  else
    Result := 0;
end;

function JobProgressPercent(const AJob: TPanelJobState): Integer;
var
  Done, Total: Int64;
begin
  Result := 0;
  // Delete reports each removed file and folder, not bytes: count those.
  if AJob.Kind = pjkDelete then
  begin
    if AJob.FilesTotal > 0 then
      Result := EnsureRange(Integer(Int64(AJob.FilesDone) * 100 div AJob.FilesTotal), 0, 100);
    Exit;
  end;
  Total := AJob.BytesTotal;
  Done := AJob.BytesDoneBase + AJob.ProgressDone;
  if Total > 0 then
  begin
    if Done < 0 then
      Done := 0;
    if Done > Total then
      Done := Total;
    Result := Integer((Done * 100) div Total);
    Exit;
  end;
  if AJob.FilesTotal > 0 then
  begin
    Done := AJob.FilesDone;
    if Done < 0 then
      Done := 0;
    if Done > AJob.FilesTotal then
      Done := AJob.FilesTotal;
    Result := Integer((Done * 100) div AJob.FilesTotal);
  end;
end;

function JobTaskbarProgress(const AJobs: TArray<TPanelJobState>;
  out APercent: Integer): TJobTaskbarState;
var
  Job: TPanelJobState;
  Running, Sum: Integer;
  HasAsk, HasError, HasQueued: Boolean;
begin
  Running := 0;
  Sum := 0;
  HasAsk := False;
  HasError := False;
  HasQueued := False;
  for Job in AJobs do
    case Job.Phase of
      pjpRunning:
        begin
          Inc(Running);
          Inc(Sum, JobProgressPercent(Job));
        end;
      pjpQueued:
        HasQueued := True;
      pjpError:
        HasError := True;
      pjpOverwriteAsk, pjpDeleteAsk, pjpIOErrorAsk:
        HasAsk := True;
    end;
  if Running > 0 then
    APercent := Sum div Running
  else
    APercent := 0;
  if HasAsk then
    Result := jtsPaused
  else if HasError then
    Result := jtsError
  else if Running > 0 then
    Result := jtsNormal
  else if HasQueued then
    Result := jtsIndeterminate
  else
    Result := jtsNone;
end;

procedure JobFileCounts(const AJob: TPanelJobState; out ADone, ATotal: Integer);
begin
  ADone := AJob.FilesDone;
  ATotal := AJob.FilesTotal;
  if ATotal < 1 then
    ATotal := Length(AJob.Sources);
  if ATotal < 1 then
    ATotal := 1;
  if ADone < 0 then
    ADone := 0;
  // Until the background count lands the total is only the selected items;
  // never show more done than there is in all.
  if ADone > ATotal then
    ATotal := ADone;
end;

function FormatJobProgressLine(const AJob: TPanelJobState): string;
var
  FilesDone, FilesTotal: Integer;
begin
  JobFileCounts(AJob, FilesDone, FilesTotal);
  Result := Format('%s %d/%d '#$00B7' %d%%',
    [JobKindTitle(AJob.Kind, AJob.DeleteToRecycleBin), FilesDone, FilesTotal,
     JobProgressPercent(AJob)]);
end;

function JobListCell(const AText: string; AWidth: Integer; ARightAlign: Boolean): string;
var
  Text: string;
begin
  Text := AText;
  if Length(Text) > AWidth then
    Text := Copy(Text, 1, Max(AWidth - 2, 0)) + Copy('..', 1, Min(AWidth, 2));
  if ARightAlign then
    Result := StringOfChar(' ', AWidth - Length(Text)) + Text
  else
    Result := Text + StringOfChar(' ', AWidth - Length(Text));
end;

function JobSpeedText(AKBps: Integer): string;
begin
  if AKBps >= 1024 then
    Result := Format('%d MB/s', [AKBps div 1024])
  else
    Result := Format('%d KB/s', [AKBps]);
end;

function NextJobSpeedKB(ACurrentKBps: Integer): Integer;
const
  cPresets: array[0..3] of Integer = (1024, 5120, 20480, 102400);
var
  I: Integer;
begin
  for I := 0 to High(cPresets) do
    if cPresets[I] > ACurrentKBps then
      Exit(cPresets[I]);
  Result := 0;
end;

function JobIsHeld(const AJob: TPanelJobState): Boolean;
begin
  Result := AJob.Paused and (AJob.Phase in [pjpQueued, pjpRunning]);
end;

function JobListStateText(const AJob: TPanelJobState): string;
begin
  if JobIsHeld(AJob) then
    Exit(T('ui.job.statePaused', 'paused'));
  if (AJob.Phase = pjpRunning) and (AJob.SpeedLimitKB > 0) and not AJob.Stopping then
    Exit(JobSpeedText(AJob.SpeedLimitKB));
  case AJob.Phase of
    pjpQueued: Result := T('ui.job.stateQueued', 'queued');
    pjpConfirm: Result := T('ui.job.stateConfirm', 'confirm');
    pjpOverwriteAsk, pjpDeleteAsk, pjpIOErrorAsk:
      Result := T('ui.job.stateAsk', 'question');
    pjpError: Result := T('ui.job.stateError', 'error');
    pjpRunning:
      if AJob.Stopping then
        Result := T('ui.job.stateStopping', 'stopping')
      else if AJob.Presentation = jpBackground then
        Result := T('ui.job.stateBackground', 'background')
      else
        Result := T('ui.job.stateForeground', 'foreground');
  else
    Result := '';
  end;
end;

function FormatJobListLine(const AJob: TPanelJobState): string;
var
  Item, FilesText, PctText: string;
  FilesDone, FilesTotal: Integer;
begin
  Item := AJob.CurrentName;
  if (Item = '') and (AJob.Index >= 0) and (AJob.Index <= High(AJob.Sources)) then
    Item := FileUriTitle(AJob.Sources[AJob.Index]);
  if AJob.Kind = pjkPlugin then
    Item := PluginStatusLine(Item, 0);
  JobFileCounts(AJob, FilesDone, FilesTotal);
  FilesText := Format('%d/%d', [FilesDone, FilesTotal]);
  PctText := Format('%d%%', [JobProgressPercent(AJob)]);
  // A plugin job counts no files, and shows a percentage only when the plugin gives one.
  if AJob.Kind = pjkPlugin then
  begin
    FilesText := '';
    if AJob.BytesTotal <= 0 then
      PctText := '';
  end;
  Result :=
    JobListCell(JobKindGlyph(AJob.Kind, AJob.DeleteToRecycleBin) + ' ' +
      JobKindTitle(AJob.Kind, AJob.DeleteToRecycleBin), cJobListTaskW, False) + ' ' +
    JobListCell(Item, cJobListItemW, False) + ' ' +
    JobListCell(FilesText, cJobListFilesW, True) + ' ' +
    JobListCell(PctText, cJobListPctW, True) + ' ' +
    JobListCell(JobListStateText(AJob), cJobListStateW, False);
end;

function JobOriginSrcDir(const ASources: TArray<string>): string;
begin
  Result := '';
  if Length(ASources) = 0 then
    Exit;
  Result := ParentVfsUri(ASources[0]);
  if Result = '' then
    Result := ASources[0];
end;

function JobOriginDstDir(const ADestDirURI: string;
  const ADestURIs: TArray<string>): string;
begin
  Result := Trim(ADestDirURI);
  if Result <> '' then
    Exit;
  if Length(ADestURIs) = 0 then
    Exit('');
  Result := ParentVfsUri(ADestURIs[0]);
  if Result = '' then
    Result := ADestURIs[0];
end;

function UriIsSameOrAncestor(const AMaybeAncestor, AUri: string): Boolean;
var
  Cur, Prev: string;
begin
  Result := False;
  if (AMaybeAncestor = '') or (AUri = '') then
    Exit;
  if SameVfsUri(AMaybeAncestor, AUri) then
    Exit(True);
  Cur := AUri;
  while True do
  begin
    Prev := Cur;
    Cur := ParentVfsUri(Cur);
    if (Cur = '') or SameVfsUri(Cur, Prev) then
      Exit(False);
    if SameVfsUri(Cur, AMaybeAncestor) then
      Exit(True);
  end;
end;

function JobReloadTouchesUri(const APanelUri, AOriginUri: string): Boolean;
var
  Panel, Origin: string;
begin
  Result := False;
  if (APanelUri = '') or (AOriginUri = '') then
    Exit;
  Panel := ResolveVfsUri(APanelUri);
  Origin := ResolveVfsUri(AOriginUri);
  Result := SameVfsUri(Panel, Origin) or
    UriIsSameOrAncestor(Panel, Origin) or
    UriIsSameOrAncestor(Origin, Panel);
end;

function JobArchiveKey(const AURI: string): string;
var
  Base: string;
  Segs: TArray<string>;
begin
  Result := '';
  if AURI = '' then
    Exit;
  if IsSevenZipUri(AURI) then
  begin
    // Entries of one archive are told apart only after the first '!', so the
    // part before it identifies the archive.
    Base := AURI;
    if Pos('!', Base) > 0 then
      Base := Copy(Base, 1, Pos('!', Base) - 1);
    Exit('7z:' + LowerCase(ArchiveBaseLocalPath(Base)));
  end;
  if HasArchiveChain(AURI) then
  begin
    if SplitArchiveUri(AURI, Base, Segs) and (Base <> '') then
      Exit('zip:' + LowerCase(Base));
    Base := ArchiveBasePath(AURI);
    if Base <> '' then
      Exit('zip:' + LowerCase(Base));
  end;
end;

function JobSftpAuthority(const AURI: string): string;
begin
  if IsSftpUri(AURI) then
    Result := LowerCase(SftpAuthorityOf(AURI))
  else
    Result := '';
end;

function JobUrisOverlap(const A, B: string): Boolean;
begin
  Result := False;
  if (A = '') or (B = '') then
    Exit;
  Result := SameVfsUri(A, B) or UriIsSameOrAncestor(A, B) or
    UriIsSameOrAncestor(B, A);
end;

function CollectJobItemUris(const AJob: TPanelJobState): TArray<string>;
var
  Uri: string;
  N: Integer;
begin
  SetLength(Result, Length(AJob.Sources) + Length(AJob.DestURIs));
  N := 0;
  for Uri in AJob.Sources do
    if Uri <> '' then
    begin
      Result[N] := Uri;
      Inc(N);
    end;
  for Uri in AJob.DestURIs do
    if Uri <> '' then
    begin
      Result[N] := Uri;
      Inc(N);
    end;
  SetLength(Result, N);
end;

function CollectJobTouchUris(const AJob: TPanelJobState): TArray<string>;
begin
  Result := CollectJobItemUris(AJob);
  if AJob.DestDirURI <> '' then
    Result := Result + [AJob.DestDirURI];
end;

function FirstArchiveKey(const AUris: TArray<string>): string;
var
  I: Integer;
begin
  for I := 0 to High(AUris) do
  begin
    Result := JobArchiveKey(AUris[I]);
    if Result <> '' then
      Exit;
  end;
  Result := '';
end;

function FirstSftpAuthority(const AUris: TArray<string>): string;
var
  I: Integer;
begin
  for I := 0 to High(AUris) do
  begin
    Result := JobSftpAuthority(AUris[I]);
    if Result <> '' then
      Exit;
  end;
  Result := '';
end;

// The drive of a local URI (its letter on Windows, the device number elsewhere), '' for
// anything else.
function UriVolumeKey(const AUri: string): string;
var
  Path: string;
  Letter: Char;
begin
  Result := '';
  if not SameText(Copy(AUri, 1, 5), 'file:') then
    Exit;
  Path := FileUriToPath(AUri);
  Letter := DriveLetterOf(Path);
  if Letter <> #0 then
    Result := Letter
  else if Path <> '' then
    Result := PlatformVolumeId(Path);
end;

function SharesDriveLetter(const AUrisA, AUrisB: TArray<string>): Boolean;
var
  A, B, KeyA: string;
begin
  Result := False;
  for A in AUrisA do
  begin
    KeyA := UriVolumeKey(A);
    if KeyA = '' then
      Continue;
    for B in AUrisB do
      if UriVolumeKey(B) = KeyA then
        Exit(True);
  end;
end;

function CanRunParallel(const ANew, AExisting: TPanelJobState): Boolean;
var
  NewUris, OldUris: TArray<string>;
  I, J: Integer;
  NewKey, OldKey, NewAuth, OldAuth: string;
begin
  if not JobIsBusy(AExisting) then
    Exit(True);
  if AExisting.Phase in [pjpNone, pjpConfirm] then
    Exit(True);

  NewUris := CollectJobTouchUris(ANew);
  OldUris := CollectJobTouchUris(AExisting);
  for I := 0 to High(NewUris) do
    for J := 0 to High(OldUris) do
      if JobUrisOverlap(NewUris[I], OldUris[J]) then
        Exit(False);

  NewKey := FirstArchiveKey(NewUris);
  OldKey := FirstArchiveKey(OldUris);
  if (NewKey <> '') and (NewKey = OldKey) then
    Exit(False);

  NewAuth := FirstSftpAuthority(NewUris);
  OldAuth := FirstSftpAuthority(OldUris);
  if (NewAuth <> '') and (NewAuth = OldAuth) then
    Exit(False);

  if JobSerializePerVolume and (ANew.Kind in [pjkCopy, pjkMove]) and
     (AExisting.Kind in [pjkCopy, pjkMove]) and SharesDriveLetter(NewUris, OldUris) then
    Exit(False);

  Result := True;
end;

function CanStartAnotherJob(ABusyCount: Integer): Boolean;
begin
  Result := ABusyCount < cMaxPanelJobs;
end;

function JobConfirmWantsBackground(const AControlId: string): Boolean;
begin
  Result := DialogCmdIs(AControlId, cDlgCmdBackground);
end;

end.

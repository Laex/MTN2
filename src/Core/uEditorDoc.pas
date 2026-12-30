unit uEditorDoc;

{ In-memory text document for Editor. Loads/saves small files via
  async VFS. Dirty flag tracks unsaved edits. Raw bytes kept for F8 re-decode.

  Live reload: a local (non-streaming) file is watched via TDirectoryWatcher
  (uDirWatch) - its containing directory, since Windows has no lightweight
  single-file change notification - and silently re-read whenever the file's
  on-disk size/write-time no longer match what was last loaded or saved.
  A load records the stat taken just before its read (ReadWithStatAsync), and
  arming the watcher triggers one check (OnArmed), so a write landing right
  after the open is not lost
  (FKnownSize/FKnownWriteTime double as the guard against reacting to our
  own SaveAsync writing the file: right after a save they're updated to
  match, and a check arriving before that update waits for it, so the
  watcher notification that follows sees no difference and is a no-op). Only fires when there are no unsaved edits (FDirty) - an
  edit in progress is never silently discarded. ContentGen (FGen, already
  used to guard stale async completions) doubles as a change counter the
  Viewer/Editor can compare against to know when its own per-line caches
  (markdown fence index, wrapped-row cache) need invalidating. }

interface

uses
  System.SysUtils, System.Classes, System.Math, System.Generics.Collections,
  uVfsTypes, uTextEncoding, uDirWatch;

const
  cEditorMaxBytes = 16 * 1024 * 1024; // 16 MB - F3 View whole-buffer limit
  cEditorEditMaxBytes = 256 * 1024 * 1024; // 256 MB - F4 in-RAM edit cap
  cStreamSampleBytes = 65536;        // sample read for encoding/binary sniff before indexing
  cStreamScanChunk = 1024 * 1024;    // read buffer while scanning for line offsets
  cStreamCacheCap = 4000;            // decoded-line cache size (FIFO eviction)
  cStreamBlockBytes = 512 * 1024;    // one read serves the lines around it

type
  TFileStatCallback = reference to procedure(AExists: Boolean; ASize: Int64; AWriteTime: TDateTime);

  TEditorDoc = class
  private
    FVfs: IVirtualFileSystem;
    FURI: string;
    FPath: string;
    FLines: TList<string>;
    // Bookmarked line indexes, ascending; InsertLine / DeleteLine move them
    // with the text.
    FBookmarks: TList<Integer>;
    FRawBytes: TBytes;
    // One flag per byte of FRawBytes edited since load or save; empty when none was.
    FByteChanged: TBytes;
    FReady: Boolean;
    FLoading: Boolean;
    FSaving: Boolean;
    FDirty: Boolean;
    FReadOnly: Boolean;
    FCrlf: Boolean;
    FEncoding: TTextFileEncoding;
    FBinary: Boolean;
    FError: string;
    FStatus: string;
    FGen: Cardinal;
    FLife: ILifeFlag;
    FSaveGen: Cardinal;
    FCancel: IJobCancelToken;
    // Bytes of the load in flight read so far and its size; FLoadTotal is 0
    // while the size is unknown.
    FLoadDone: Int64;
    FLoadTotal: Int64;
    // Average rate of the load in bytes per second, measured from its first
    // report (FLoadStartTick, FLoadStartDone); 0 until it can be told.
    FLoadSpeed: Int64;
    FLoadStartTick: UInt64;
    FLoadBeganTick: UInt64;
    // The whole-file limit of the load in flight.
    FLoadMaxBytes: Int64;
    // A remote file over that limit is copied to a temporary file to be viewed.
    // With FAskBeforeDownload the load stops before the copy (FDownloadPending)
    // until AnswerDownload.
    FAskBeforeDownload: Boolean;
    FDownloadPending: Boolean;
    FLoadStartDone: Int64;
    FOnChanged: TNotifyEvent;
    // Streaming Viewer for local text files too big for whole-buffer
    // load (cEditorMaxBytes). View-only - FReadOnly is forced True. FLines
    // stays empty in this mode; lines are seeked/decoded on demand from
    // FStreamPath using FLineOffsets and cached in FLineCache.
    FStreaming: Boolean;
    /// <summary>The first line changed since the highlighter last looked (MaxInt: none).</summary>
    FHlDirtyFrom: Integer;
    FWidthDirty: Integer;
    FWrapDirty: Integer; // MaxInt = clean, -1 = multiple rows or structural change
    FStreamPath: string;
    // True when FStreamPath is a temp file extracted from an archive entry
    // for streaming (Stage: archive streaming) - Close must delete it. False
    // for a plain local file, where FStreamPath is the user's own file.
    FStreamPathIsTemp: Boolean;
    FStreamEncoding: TTextFileEncoding;
    // A text document has two forms, FLines and FRawBytes; edits made to one
    // reach the other in SwitchRepresentation.
    FLinesAhead: Boolean;
    FBytesAhead: Boolean;
    // FRawBytes holds edits that are not on the disk.
    FBytesEdited: Boolean;
    // The encoding FRawBytes is in.
    FDecodedEncoding: TTextFileEncoding;
    // The warning that saving changes bytes the encoding cannot read was shown.
    FLossAccepted: Boolean;
    FStreamFileSize: Int64;
    // Byte offset of each line start; capacity may exceed FIndexCount. Line I
    // is known once entry I + 1 exists, so the last entry is either the open
    // line (indexing) or the file-size sentinel (done).
    FLineOffsets: TArray<Int64>;
    FIndexCount: Integer;
    FIndexing: Boolean;
    FIndexPercent: Integer;
    FLineCache: TDictionary<Integer, string>;
    FLineCacheOrder: TQueue<Integer>;
    // The part of FStreamPath read last, starting at FBlockStart.
    FBlock: TBytes;
    FBlockStart: Int64;
    FUpdateCount: Integer;
    FUpdatePending: Boolean;
    FWantEdit: Boolean;
    // Follow mode: the view keeps up with a file that grows (see SetFollow).
    FFollow: Boolean;
    FGrowing: Boolean;
    FRecheckGrowth: Boolean;
    // Live reload (see file header comment).
    FWatcher: TDirectoryWatcher;
    FKnownSize: Int64;
    FKnownWriteTime: TDateTime;
    // Stat taken just before the read in flight started (see ReadWithStatAsync).
    FReadStatValid: Boolean;
    FReadStatSize: Int64;
    FReadStatWriteTime: TDateTime;
    // Known-stat refresh after a save (RecordKnownFileStat): in flight for
    // generation FKnownStatGen; a check arriving meanwhile sets
    // FRecheckAfterKnownStat and runs when it lands. FKnownStatSeq counts
    // known-stat updates, so a check's own stat taken before one is redone.
    FKnownStatPending: Boolean;
    FKnownStatGen: Cardinal;
    FRecheckAfterKnownStat: Boolean;
    FKnownStatSeq: Cardinal;
    function KnownStatPending: Boolean;
    /// <summary>A cancel token for the load of generation AGen whose read
    /// progress lands in FLoadDone / FLoadTotal.</summary>
    function NewLoadToken(AGen: Cardinal): IJobCancelToken;
    procedure SetLoadProgress(AGen: Cardinal; ADone, ATotal: Int64);
    /// <summary>A new stage of the load starts counting from nothing.</summary>
    procedure ResetLoadProgress;
    procedure NotifyChanged;
    procedure ApplyLoadedText(const AText: string);
    function BuildSaveText: string;
    procedure SaveFailed(const AMessage: string);
    function UnencodableMessage: string;
    function LossyBytesMessage: string;
    procedure WriteDocument(ASaveGen: Cardinal; ARaw: Boolean; const AText: string;
      const ABytes: TBytes; AEncoding: TTextFileEncoding);
    procedure RefreshReadOnly;
    procedure WriteArchiveEntryAsync(const AURI: string; const ABytes: TBytes;
      const AOnDone: TVfsBoolCallback);
    procedure ScanFileForStreaming(const APath: string; const ACancel: IJobCancelToken;
      out AErr: string; out AHexMode: Boolean; out AHexBuf: TBytes;
      out ADetEnc: TTextFileEncoding; out ASize: Int64);
    procedure IndexStreamingLines(const APath: string; ASize: Int64;
      ADetEnc: TTextFileEncoding; const ACancel: IJobCancelToken;
      AGen: Cardinal; const ALife: ILifeFlag);
    procedure AppendIndexBatch(const ABatch: TArray<Int64>; ACount: Integer;
      ADonePos, ASize: Int64; AFinal: Boolean);
    procedure StartStreamingOpen(const APath: string; AGen: Cardinal);
    procedure StartStreamingOpenFromArchive(const AURI: string; AGen: Cardinal);
    function StreamingGetLine(AIndex: Integer): string;
    procedure TouchHighlight(ALine: Integer; ASingleLine: Boolean = False);
    procedure CacheLine(AIndex: Integer; const AValue: string);
    /// <summary>Forgets the decoded lines and the block read from the file.</summary>
    procedure ResetLineCache;
    function EnsureStreamBlock(AStart, AEnd: Int64; out AOffset, ALen: Integer): Boolean;
    // Stats APath (Exists/GetSize/GetLastWriteTime) on a background thread
    // and delivers the result back via AOnDone on the main thread - never
    // call TFile.Exists/GetSize/GetLastWriteTime directly here (see
    // RefreshReadOnly's note on why). Silently reports AExists=False on any
    // stat failure (e.g. a momentarily-locked/unreachable path) rather than
    // raising, and drops the result entirely if AGen differs from
    // FGen (a newer Open/Close/reload started while the stat was in flight).
    procedure StatFileAsync(const APath: string; AGen: Cardinal; const AOnDone: TFileStatCallback);
    procedure RecordKnownFileStat;
    /// <summary>ReadBytesAsync, preceded for a local file by a stat whose
    /// result AcceptReadStat later makes the known stat. Stat-then-read, not
    /// read-then-stat: a write landing after the stat makes the known stat
    /// stale, so CheckExternalChange reloads; a stat taken after the read
    /// would already describe that write and hide it.</summary>
    procedure ReadWithStatAsync(AGen: Cardinal; const AURI: string; AMaxBytes: Int64;
      const ACancel: IJobCancelToken; const AOnDone: TVfsBytesCallback);
    procedure AcceptReadStat;
    procedure StartWatchingCurrentFile;
    function CanReloadFromDisk: Boolean;
    procedure CheckExternalChange;
    procedure SetFollow(AValue: Boolean);
    /// <summary>Follow mode on a streaming document: indexes the lines
    /// that were appended since the last look.</summary>
    procedure CheckStreamGrowth;
    procedure ApplyStreamGrowth(AOldSize, ANewSize, AResume: Int64;
      const AOffsets: TArray<Int64>; ACount: Integer);
    procedure ReloadFromDisk;
    /// <summary>Shift+F4 / edit of a path that does not exist yet: empty
    /// UTF-8 buffer, not dirty. SaveAsync creates the file; discard leaves
    /// nothing on disk.</summary>
    procedure BeginEmptyNewFile;
  public
    /// <summary>AVfs: the file systems to read from; the default ones when nil.</summary>
    constructor Create(const AVfs: IVirtualFileSystem = nil);
    destructor Destroy; override;
    procedure OpenAsync(const AURI: string; AWantEdit: Boolean = False);
    procedure Close;
    /// <summary>Saves the lines, or the bytes when ARawBytes. A first call is
    /// refused, with the reason in Error, when the file changed on disk or when
    /// writing the text would change bytes that cannot be read; the next call
    /// goes through. Characters the encoding cannot hold always refuse.</summary>
    procedure SaveAsync(ARawBytes: Boolean = False);
    /// <summary>Carries the edits of one form of a text document to the other,
    /// before the hex view (AToBytes) or the text view takes over. False, with
    /// the reason in AError, when the edits cannot be carried over.</summary>
    function SwitchRepresentation(AToBytes: Boolean; out AError: string): Boolean;
    function TryPromoteStreaming: Boolean;
    function TryClearOsReadOnly(out AError: string): Boolean;
    /// <summary>Set encoding; when ARedecode, rebuild lines from FRawBytes.</summary>
    function ApplyEncoding(AEncoding: TTextFileEncoding; ARedecode: Boolean): Boolean;
    function LineCount: Integer;
    function GetLine(AIndex: Integer): string;
    procedure SetLine(AIndex: Integer; const AValue: string);
    procedure EnsureLine(AIndex: Integer);
    procedure InsertLine(AIndex: Integer; const AValue: string);
    procedure DeleteLine(AIndex: Integer);
    procedure MarkDirty;
    /// <summary>Between BeginUpdate and EndUpdate changes are reported once, at
    /// the end.</summary>
    procedure BeginUpdate;
    procedure EndUpdate;
    procedure ClearDirty;
    function SnapshotLines: TArray<string>;
    function HasBookmark(ALine: Integer): Boolean;
    /// <summary>Sets or clears the bookmark of ALine; True when it is set now.</summary>
    function ToggleBookmark(ALine: Integer): Boolean;
    /// <summary>The bookmarked line after (or before) ALine, wrapping around
    /// the document; -1 when there is none.</summary>
    function NextBookmark(ALine: Integer; AForward: Boolean): Integer;
    procedure ClearBookmarks;
    function BookmarkCount: Integer;
    /// <summary>The line (0-based) of the AIndex-th bookmark, in ascending order.</summary>
    function BookmarkLine(AIndex: Integer): Integer;
    procedure RestoreLines(const ALines: TArray<string>; AMarkDirty: Boolean);
    function ByteCount: Integer;
    function GetByte(AIndex: Integer): Byte;
    procedure SetByte(AIndex: Integer; AValue: Byte);
    procedure InsertByte(AIndex: Integer; AValue: Byte);
    procedure DeleteByte(AIndex: Integer);
    function SnapshotBytes: TBytes;
    /// <summary>True when the byte was edited (typed, inserted) since the document
    /// was loaded or saved.</summary>
    function ByteChanged(AIndex: Integer): Boolean;
    /// <summary>The edited-byte flags, to be given back to RestoreBytes.</summary>
    function SnapshotChanged: TBytes;
    procedure RestoreBytes(const ABytes: TBytes; AMarkDirty: Boolean;
      const AChanged: TBytes = nil);
    property URI: string read FURI;
    property Path: string read FPath;
    /// <summary>Byte edits the lines do not show yet.</summary>
    property BytesAhead: Boolean read FBytesAhead;
    property Ready: Boolean read FReady;
    property Loading: Boolean read FLoading;
    /// <summary>Bytes read so far while Loading.</summary>
    property LoadDone: Int64 read FLoadDone;
    /// <summary>Size of what is being loaded; 0 while it is not known.</summary>
    property LoadTotal: Int64 read FLoadTotal;
    /// <summary>Average rate of the load, bytes per second; 0 while unknown.</summary>
    property LoadSpeed: Int64 read FLoadSpeed;
    /// <summary>Milliseconds since the load in flight was started.</summary>
    function LoadElapsedMs: UInt64;
    /// <summary>The largest file the load in flight reads whole.</summary>
    property LoadLimitBytes: Int64 read FLoadMaxBytes;
    /// <summary>When set, a remote file too large to be read whole is not
    /// copied to a temporary file at once: the load waits (DownloadPending)
    /// for AnswerDownload.</summary>
    property AskBeforeDownload: Boolean read FAskBeforeDownload write FAskBeforeDownload;
    property DownloadPending: Boolean read FDownloadPending;
    /// <summary>Ends the wait: the copy starts, or the load stops with an error.</summary>
    procedure AnswerDownload(AAccept: Boolean);
    property Saving: Boolean read FSaving;
    property Dirty: Boolean read FDirty;
    property ReadOnly: Boolean read FReadOnly;
    property Binary: Boolean read FBinary;
    /// <summary>Line-indexed view of a file too big for the
    /// whole-buffer load. Read-only until TryPromoteStreaming.</summary>
    property Streaming: Boolean read FStreaming;
    /// <summary>True while the line index of a streaming document is still
    /// growing: the first lines are shown, LineCount only covers what is indexed.</summary>
    property Indexing: Boolean read FIndexing;
    /// <summary>Share of the file indexed so far, 0..100; meaningful while Indexing.</summary>
    property IndexPercent: Integer read FIndexPercent;
    /// <summary>The first line changed since the last call (the lines from it on need new syntax
    /// colors), or MaxInt when none did. Resets the mark.</summary>
    function TakeHighlightDirty: Integer;
    function TakeWrapDirty: Integer;
    function TakeWidthDirty: Integer;
    property StreamFileSize: Int64 read FStreamFileSize;
    /// <summary>True for a document that can be followed: a local text file,
    /// whole or streamed (8-bit encodings only).</summary>
    function CanFollow: Boolean;
    /// <summary>While on, the document picks up what is appended to its file
    /// (a log): a whole document is re-read, a streamed one indexes only the
    /// new tail. A shrunk file is opened again. Turns itself off when the
    /// document cannot be followed.</summary>
    property Follow: Boolean read FFollow write SetFollow;
    property Encoding: TTextFileEncoding read FEncoding;
    property Error: string read FError;
    property Status: string read FStatus;
    /// <summary>Bumps every time the in-memory content is (re)loaded from
    /// disk - a fresh Open, a re-decode, or a live-reload triggered by an
    /// external change. A caller with its own per-line cache derived from
    /// this document's content (e.g. the Markdown Viewer's fence index and
    /// wrapped-row cache) can compare this against what it last saw to know
    /// when to invalidate, without reacting to every unrelated OnChanged
    /// tick (dirty-flag toggling, saving, ...).</summary>
    property ContentGen: Cardinal read FGen;
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;
  end;

implementation

uses
  System.IOUtils, System.Threading, uPlatformFileOps,
  uVfsRegistry, uVfsUtils, uStrings,
  uSourceStream;

// A denied open or read would otherwise show the RTL's own English text
// ("Cannot create file ..."), which names the wrong operation.
function DocFileErrorText(E: Exception): string;
begin
  if PlatformIsAccessDenied(E) then
    Result := T('editor.accessDenied', 'No access to the file: %s',
      [PlatformAccessDeniedText])
  else
    Result := E.Message;
end;

constructor TEditorDoc.Create(const AVfs: IVirtualFileSystem);
begin
  inherited Create;
  FLife := NewLifeFlag;
  FVfs := AVfs;
  if FVfs = nil then
    FVfs := CreateDefaultVfs;
  FLines := TList<string>.Create;
  FBookmarks := TList<Integer>.Create;
  FHlDirtyFrom := MaxInt;
  FLineCache := TDictionary<Integer, string>.Create;
  FLineCacheOrder := TQueue<Integer>.Create;
  FEncoding := tfeUtf8;
  FBinary := False;
  SetLength(FRawBytes, 0);
  FWatcher := TDirectoryWatcher.Create;
  FWatcher.OnChanged := CheckExternalChange;
  // A write between the load and the watcher arming raises no OnChanged.
  FWatcher.OnArmed := CheckExternalChange;
end;

destructor TEditorDoc.Destroy;
begin
  FLife.Alive := False;
  Close;
  if Assigned(FWatcher) then
  begin
    FWatcher.OnChanged := nil;
    FWatcher.OnArmed := nil;
    FreeAndNil(FWatcher);
  end;
  FreeAndNil(FLines);
  FreeAndNil(FBookmarks);
  FreeAndNil(FLineCache);
  FreeAndNil(FLineCacheOrder);
  FVfs := nil;
  inherited Destroy;
end;

function TEditorDoc.TakeWrapDirty: Integer;
begin
  Result := FWrapDirty;
  FWrapDirty := MaxInt;
end;

function TEditorDoc.TakeWidthDirty: Integer;
begin
  Result := FWidthDirty;
  FWidthDirty := MaxInt;
end;

procedure TEditorDoc.TouchHighlight(ALine: Integer; ASingleLine: Boolean);

  procedure Mark(var ADirty: Integer);
  begin
    if ASingleLine and ((ADirty = MaxInt) or (ADirty = ALine)) then
      ADirty := ALine
    else
      ADirty := -1;
  end;

begin
  Mark(FWrapDirty);
  Mark(FWidthDirty);
  if ALine < FHlDirtyFrom then
    FHlDirtyFrom := ALine;
end;

function TEditorDoc.TakeHighlightDirty: Integer;
begin
  Result := FHlDirtyFrom;
  FHlDirtyFrom := MaxInt;
end;

procedure TEditorDoc.NotifyChanged;
begin
  if FUpdateCount > 0 then
    FUpdatePending := True
  else if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

procedure TEditorDoc.Close;
begin
  if Assigned(FCancel) then
    FCancel.Cancel;
  FCancel := nil;
  Inc(FGen);
  Inc(FSaveGen);
  FURI := '';
  FPath := '';
  FLines.Clear;
  TouchHighlight(0);
  FBookmarks.Clear;
  SetLength(FRawBytes, 0);
  FReady := False;
  FLoading := False;
  FSaving := False;
  ClearDirty;
  FReadOnly := False;
  FWantEdit := False;
  FFollow := False;
  FGrowing := False;
  FRecheckGrowth := False;
  FCrlf := True;
  FEncoding := tfeUtf8;
  FBinary := False;
  FError := '';
  FStatus := '';
  FStreaming := False;
  if FStreamPathIsTemp and (FStreamPath <> '') then
    try
      TFile.Delete(WinApiPath(FStreamPath));
    except
      // best-effort cleanup
    end;
  FStreamPath := '';
  FStreamPathIsTemp := False;
  FStreamFileSize := 0;
  FDownloadPending := False;
  SetLength(FLineOffsets, 0);
  FIndexCount := 0;
  FIndexing := False;
  ResetLineCache;
  FWatcher.SetPath('');
  FKnownSize := 0;
  FKnownWriteTime := 0;
  FReadStatValid := False;
  FLinesAhead := False;
  FBytesAhead := False;
  FBytesEdited := False;
  FLossAccepted := False;
end;

function TEditorDoc.LineCount: Integer;
begin
  if FStreaming then
    Result := FIndexCount - 1
  else
    Result := FLines.Count;
end;

function TEditorDoc.GetLine(AIndex: Integer): string;
begin
  if FStreaming then
    Result := StreamingGetLine(AIndex)
  else if (AIndex < 0) or (AIndex >= FLines.Count) then
    Result := ''
  else
    Result := FLines[AIndex];
end;

procedure TEditorDoc.CacheLine(AIndex: Integer; const AValue: string);
begin
  if FLineCache.ContainsKey(AIndex) then
    Exit;
  while (FLineCacheOrder.Count > 0) and (FLineCache.Count >= cStreamCacheCap) do
    FLineCache.Remove(FLineCacheOrder.Dequeue);
  FLineCache.Add(AIndex, AValue);
  FLineCacheOrder.Enqueue(AIndex);
end;

procedure TEditorDoc.ResetLineCache;
begin
  FLineCache.Clear;
  FLineCacheOrder.Clear;
  FBlock := nil;
  FBlockStart := 0;
end;

// Ensures AStart..AEnd is loaded inside FBlock (reading forward when going
// down and backward when going up) and returns the slice offset and length
// so callers can decode directly without copying per line.
function TEditorDoc.EnsureStreamBlock(AStart, AEnd: Int64;
  out AOffset, ALen: Integer): Boolean;
var
  FS: TFileStream;
  From: Int64;
  WantLen, Got: Integer;
begin
  AOffset := 0;
  ALen := 0;
  WantLen := AEnd - AStart;
  if WantLen <= 0 then
    Exit(False);
  if (AStart < FBlockStart) or (AEnd > FBlockStart + Length(FBlock)) then
  begin
    From := AStart;
    if (Length(FBlock) > 0) and (AStart < FBlockStart) then
      From := Max(Int64(0), Min(AStart, AEnd - cStreamBlockBytes));
    // Local read, synchronous: the paint path calls GetLine per visible row.
    // Close the handle right after reading so a previewed file can still be
    // deleted or renamed from the panel.
    FS := TSourceStream.Create(WinApiPath(FStreamPath), fmOpenRead or fmShareDenyNone);
    try
      FS.Position := From;
      SetLength(FBlock, Max(Int64(cStreamBlockBytes), AEnd - From));
      Got := FS.Read(FBlock[0], Length(FBlock));
      SetLength(FBlock, Max(Got, 0));
      FBlockStart := From;
    finally
      FS.Free;
    end;
  end;
  AOffset := Integer(AStart - FBlockStart);
  if (AOffset < 0) or (AOffset >= Length(FBlock)) then
    Exit(False);
  ALen := Min(WantLen, Length(FBlock) - AOffset);
  Result := ALen > 0;
end;

function TEditorDoc.StreamingGetLine(AIndex: Integer): string;
var
  Off, Len: Integer;
  S: string;
begin
  if (AIndex < 0) or (AIndex >= FIndexCount - 1) then
    Exit('');
  if FLineCache.TryGetValue(AIndex, Result) then
    Exit;

  if EnsureStreamBlock(FLineOffsets[AIndex], FLineOffsets[AIndex + 1], Off, Len) then
  begin
    // Offsets mark spans including the trailing line terminator; strip it.
    // UTF-16 lines carry a 2-byte code unit per terminator.
    if FStreamEncoding = tfeUtf16LE then
      while (Len >= 2) and
            ((FBlock[Off + Len - 2] = 10) or (FBlock[Off + Len - 2] = 13)) and
            (FBlock[Off + Len - 1] = 0) do
        Dec(Len, 2)
    else if FStreamEncoding = tfeUtf16BE then
      while (Len >= 2) and (FBlock[Off + Len - 2] = 0) and
            ((FBlock[Off + Len - 1] = 10) or (FBlock[Off + Len - 1] = 13)) do
        Dec(Len, 2)
    else
      while (Len > 0) and ((FBlock[Off + Len - 1] = 10) or (FBlock[Off + Len - 1] = 13)) do
        Dec(Len);
    S := DecodeTextSpanWithEncoding(FBlock, Off, Len, FStreamEncoding);
  end
  else
    S := '';
  CacheLine(AIndex, S);
  Result := S;
end;

procedure TEditorDoc.SetLine(AIndex: Integer; const AValue: string);
begin
  if FStreaming then
    Exit; // streaming docs are always read-only; caller must not reach here
  EnsureLine(AIndex);
  if FLines[AIndex] <> AValue then
  begin
    FLines[AIndex] := AValue;
    TouchHighlight(AIndex, True);
    FLinesAhead := True;
    MarkDirty;
  end;
end;

procedure TEditorDoc.EnsureLine(AIndex: Integer);
begin
  while FLines.Count <= AIndex do
    FLines.Add('');
end;

procedure TEditorDoc.InsertLine(AIndex: Integer; const AValue: string);
var
  I: Integer;
begin
  if FStreaming then
    Exit;
  if AIndex < 0 then
    AIndex := 0;
  if AIndex > FLines.Count then
    AIndex := FLines.Count;
  FLines.Insert(AIndex, AValue);
  TouchHighlight(AIndex);
  for I := 0 to FBookmarks.Count - 1 do
    if FBookmarks[I] >= AIndex then
      FBookmarks[I] := FBookmarks[I] + 1;
  FLinesAhead := True;
  MarkDirty;
end;

procedure TEditorDoc.DeleteLine(AIndex: Integer);
var
  I: Integer;
begin
  if FStreaming then
    Exit;
  if (AIndex < 0) or (AIndex >= FLines.Count) then
    Exit;
  FLines.Delete(AIndex);
  TouchHighlight(AIndex);
  for I := FBookmarks.Count - 1 downto 0 do
    if FBookmarks[I] = AIndex then
      FBookmarks.Delete(I)
    else if FBookmarks[I] > AIndex then
      FBookmarks[I] := FBookmarks[I] - 1;
  if FLines.Count = 0 then
    FLines.Add('');
  FLinesAhead := True;
  MarkDirty;
end;

procedure TEditorDoc.BeginUpdate;
begin
  Inc(FUpdateCount);
end;

procedure TEditorDoc.EndUpdate;
begin
  Dec(FUpdateCount);
  if (FUpdateCount = 0) and FUpdatePending then
  begin
    FUpdatePending := False;
    NotifyChanged;
  end;
end;

procedure TEditorDoc.ClearDirty;
begin
  FDirty := False;
  FBytesEdited := False;
  SetLength(FByteChanged, 0);
end;

procedure TEditorDoc.MarkDirty;
begin
  if not FDirty then
  begin
    FDirty := True;
    NotifyChanged;
  end
  else
    NotifyChanged;
end;

function TEditorDoc.SnapshotLines: TArray<string>;
var
  I: Integer;
begin
  SetLength(Result, FLines.Count);
  for I := 0 to FLines.Count - 1 do
    Result[I] := FLines[I];
end;

function TEditorDoc.HasBookmark(ALine: Integer): Boolean;
begin
  Result := FBookmarks.IndexOf(ALine) >= 0;
end;

function TEditorDoc.ToggleBookmark(ALine: Integer): Boolean;
var
  Idx, I: Integer;
begin
  Idx := FBookmarks.IndexOf(ALine);
  if Idx >= 0 then
  begin
    FBookmarks.Delete(Idx);
    Exit(False);
  end;
  I := 0;
  while (I < FBookmarks.Count) and (FBookmarks[I] < ALine) do
    Inc(I);
  FBookmarks.Insert(I, ALine);
  Result := True;
end;

function TEditorDoc.NextBookmark(ALine: Integer; AForward: Boolean): Integer;
var
  I: Integer;
begin
  Result := -1;
  if FBookmarks.Count = 0 then
    Exit;
  if AForward then
  begin
    for I := 0 to FBookmarks.Count - 1 do
      if FBookmarks[I] > ALine then
        Exit(FBookmarks[I]);
    Result := FBookmarks[0];
  end
  else
  begin
    for I := FBookmarks.Count - 1 downto 0 do
      if FBookmarks[I] < ALine then
        Exit(FBookmarks[I]);
    Result := FBookmarks[FBookmarks.Count - 1];
  end;
end;

procedure TEditorDoc.ClearBookmarks;
begin
  FBookmarks.Clear;
end;

function TEditorDoc.BookmarkCount: Integer;
begin
  Result := FBookmarks.Count;
end;

function TEditorDoc.BookmarkLine(AIndex: Integer): Integer;
begin
  Result := FBookmarks[AIndex];
end;

procedure TEditorDoc.RestoreLines(const ALines: TArray<string>; AMarkDirty: Boolean);
var
  I: Integer;
begin
  FLines.Clear;
  TouchHighlight(0);
  if Length(ALines) = 0 then
    FLines.Add('')
  else
    for I := 0 to High(ALines) do
      FLines.Add(ALines[I]);
  for I := FBookmarks.Count - 1 downto 0 do
    if FBookmarks[I] >= FLines.Count then
      FBookmarks.Delete(I);
  FLinesAhead := True;
  if AMarkDirty then
    FDirty := True;
  NotifyChanged;
end;

function IsNestedArchiveUri(const AURI: string): Boolean;
var
  P: Integer;
begin
  P := Pos('!/', AURI);
  Result := (P > 0) and (Pos('!/', Copy(AURI, P + 2, MaxInt)) > 0);
end;

procedure TEditorDoc.RefreshReadOnly;
var
  Life: ILifeFlag;
  Path: string;
  Gen: Cardinal;
begin
  Life := FLife;
  // Streaming docs are always view-only; StartStreamingOpen
  // already forces FReadOnly := True and never calls this method, but keep
  // the guard for any future caller.
  if FStreaming then
  begin
    FReadOnly := True;
    Exit;
  end;
  // An entry of an archive is saved back through the archive's backend; an
  // entry of an archive inside an archive cannot be.
  if HasArchiveChain(FURI) then
  begin
    FReadOnly := IsNestedArchiveUri(FURI);
    Exit;
  end;
  // Never call sync Exists/GetAttributes on the UI thread.
  Path := FPath;
  Gen := FGen;
  if Path = '' then
  begin
    FReadOnly := False;
    Exit;
  end;
  TTask.Run(
    procedure
    var
      Ro: Boolean;
      Entry: TVfsEntry;
    begin
      Ro := False;
      try
        Entry := Default(TVfsEntry);
        if PlatformStatPath(Path, Entry) and not Entry.IsDirectory then
          Ro := Entry.IsReadOnly;
      except
        Ro := False;
      end;
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive or (Gen <> FGen) then
            Exit;
          FReadOnly := Ro;
          if FReady then
          begin
            if Ro then
              FStatus := 'Read-only'
            else if FStatus = 'Read-only' then
              FStatus := '';
            NotifyChanged;
          end;
        end);
    end);
end;

procedure TEditorDoc.StatFileAsync(const APath: string; AGen: Cardinal;
  const AOnDone: TFileStatCallback);
var
  Life: ILifeFlag;
begin
  Life := FLife;
  TTask.Run(
    procedure
    var
      Entry: TVfsEntry;
      Sz: Int64;
      Wt: TDateTime;
      Ex: Boolean;
    begin
      Sz := 0;
      Wt := 0;
      Ex := False;
      try
        Entry := Default(TVfsEntry);
        Ex := PlatformStatPath(APath, Entry) and not Entry.IsDirectory;
        if Ex then
        begin
          Sz := Entry.Size;
          Wt := Entry.ModificationTime;
        end;
      except
        Ex := False;
      end;
      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive or (AGen <> FGen) then
            Exit;
          AOnDone(Ex, Sz, Wt);
        end);
    end);
end;

procedure TEditorDoc.RecordKnownFileStat;
begin
  if FPath = '' then
    Exit;
  // Until this stat lands the known stat still describes the file before
  // the save, while FSaving/FDirty already say "clean": a check in that
  // window would reload what we just wrote. CheckExternalChange waits for
  // it instead (KnownStatPending) and runs once it is here.
  Inc(FKnownStatSeq);
  FKnownStatPending := True;
  FKnownStatGen := FGen;
  StatFileAsync(FPath, FGen,
    procedure(AExists: Boolean; ASize: Int64; AWriteTime: TDateTime)
    begin
      FKnownStatPending := False;
      if AExists then
      begin
        FKnownSize := ASize;
        FKnownWriteTime := AWriteTime;
      end;
      if FRecheckAfterKnownStat then
      begin
        FRecheckAfterKnownStat := False;
        CheckExternalChange;
      end;
    end);
end;

function TEditorDoc.KnownStatPending: Boolean;
begin
  // A newer Open/Close/reload (FGen) drops the stat's callback, so a flag
  // left from an older generation means nothing any more.
  Result := FKnownStatPending and (FKnownStatGen = FGen);
end;

function TEditorDoc.NewLoadToken(AGen: Cardinal): IJobCancelToken;
var
  Life: ILifeFlag;
  Token: TJobCancelToken;
begin
  Life := FLife;
  Token := TJobCancelToken.Create;
  Token.OnReadProgress :=
    procedure(ADone, ATotal: Int64)
    begin
      if Life.Alive then
        SetLoadProgress(AGen, ADone, ATotal);
    end;
  Result := Token;
end;

procedure TEditorDoc.SetLoadProgress(AGen: Cardinal; ADone, ATotal: Int64);
const
  cMinRateMs = 1000;
var
  Tick: UInt64;
begin
  // A report can arrive after its load ended or was replaced.
  if (AGen <> FGen) or not FLoading then
    Exit;
  if (ADone = FLoadDone) and (ATotal = FLoadTotal) then
    Exit;
  FLoadDone := ADone;
  FLoadTotal := ATotal;
  Tick := TThread.GetTickCount64;
  if FLoadStartTick = 0 then
  begin
    FLoadStartTick := Tick;
    FLoadStartDone := ADone;
  end
  // A rate over less than a second jumps too much to be shown.
  else if (Tick - FLoadStartTick >= cMinRateMs) and (ADone > FLoadStartDone) then
    FLoadSpeed := (ADone - FLoadStartDone) * 1000 div Int64(Tick - FLoadStartTick);
  NotifyChanged;
end;

procedure TEditorDoc.AnswerDownload(AAccept: Boolean);
begin
  if not FDownloadPending then
    Exit;
  FDownloadPending := False;
  if AAccept then
  begin
    StartStreamingOpenFromArchive(FURI, FGen);
    Exit;
  end;
  FLoading := False;
  FCancel := nil;
  FError := T('ui.editor.tooLargeForText', 'File too large to preview as text.');
  FStatus := '';
  FReady := False;
  NotifyChanged;
end;

function TEditorDoc.LoadElapsedMs: UInt64;
begin
  Result := TThread.GetTickCount64 - FLoadBeganTick;
end;

procedure TEditorDoc.ResetLoadProgress;
begin
  FLoadDone := 0;
  FLoadTotal := 0;
  FLoadSpeed := 0;
  FLoadStartTick := 0;
  FLoadStartDone := 0;
end;

procedure TEditorDoc.ReadWithStatAsync(AGen: Cardinal; const AURI: string;
  AMaxBytes: Int64; const ACancel: IJobCancelToken; const AOnDone: TVfsBytesCallback);
begin
  FReadStatValid := False;
  // Archive entries are never watched (see StartWatchingCurrentFile).
  if HasArchiveChain(AURI) or (FPath = '') then
  begin
    FVfs.ReadBytesAsync(AURI, AMaxBytes, ACancel, AOnDone);
    Exit;
  end;
  StatFileAsync(FPath, AGen,
    procedure(AExists: Boolean; ASize: Int64; AWriteTime: TDateTime)
    begin
      FReadStatValid := AExists;
      FReadStatSize := ASize;
      FReadStatWriteTime := AWriteTime;
      // The size shows at once, before the read reports its first chunk.
      if AExists and (ASize > 0) then
        SetLoadProgress(AGen, 0, ASize);
      FVfs.ReadBytesAsync(AURI, AMaxBytes, ACancel, AOnDone);
    end);
end;

procedure TEditorDoc.AcceptReadStat;
begin
  // No stat (the file appeared between stat and read): leave the known
  // stat mismatched, so the next check reloads once more.
  if FReadStatValid then
  begin
    FKnownSize := FReadStatSize;
    FKnownWriteTime := FReadStatWriteTime;
    Inc(FKnownStatSeq);
  end;
  FReadStatValid := False;
end;

// Only a genuine local file backs a real directory to watch - archive
// entries and streamed-from-archive temp copies aren't worth following.
// Streaming docs are excluded too: reacting to an external
// change there means rescanning the whole file for FLineOffsets, a much
// bigger job than a plain reload - out of scope for now.
procedure TEditorDoc.StartWatchingCurrentFile;
begin
  // A streamed file is watched only in follow mode, for its growth.
  if FStreaming then
  begin
    if FFollow and (FStreamPath <> '') and not FStreamPathIsTemp then
      FWatcher.SetPath(ExtractFileDir(FStreamPath))
    else
      FWatcher.SetPath('');
    Exit;
  end;
  if FBinary or HasArchiveChain(FURI) or (FPath = '') then
  begin
    FWatcher.SetPath('');
    Exit;
  end;
  FWatcher.SetPath(ExtractFileDir(FPath));
end;

// True when it's safe to (re-)read the current file from disk in place:
// fully loaded, no load/save in flight, no unsaved edits, not a
// streaming/binary doc, and there's a local path to read.
function TEditorDoc.CanReloadFromDisk: Boolean;
begin
  Result := FReady and not FLoading and not FSaving and not FDirty and
    not FStreaming and not FBinary and (FPath <> '');
end;

// TDirectoryWatcher.OnChanged - already marshaled to the main thread (see
// uDirWatch). Fires on ANY change in the file's directory, not just this
// file, so this always re-stats before deciding anything.
procedure TEditorDoc.CheckExternalChange;
var
  Seq: Cardinal;
begin
  if FStreaming then
  begin
    CheckStreamGrowth;
    Exit;
  end;
  if not CanReloadFromDisk then
    Exit;
  if KnownStatPending then
  begin
    FRecheckAfterKnownStat := True;
    Exit;
  end;
  Seq := FKnownStatSeq;
  StatFileAsync(FPath, FGen,
    procedure(AExists: Boolean; ASize: Int64; AWriteTime: TDateTime)
    begin
      // The known stat moved on (a save) while this stat was out: it may
      // describe the file from before that write, so judge afresh.
      if Seq <> FKnownStatSeq then
      begin
        CheckExternalChange;
        Exit;
      end;
      // FKnownSize/FKnownWriteTime were set to match what we last loaded OR
      // saved - if the file on disk is still exactly that, there's nothing
      // to do (this is what makes SaveAsync's own write a no-op here too,
      // not just an external one).
      if AExists and ((ASize <> FKnownSize) or (AWriteTime <> FKnownWriteTime)) then
        ReloadFromDisk;
    end);
end;

// Silently re-reads the current file and replaces the in-memory content -
// only ever called with no unsaved edits (FDirty), so there's nothing to
// lose. Deliberately does NOT go through Close/the FReady:=False "Loading"
// state OpenAsync uses for a fresh open: staying FReady=True throughout
// means TEditorWindow.DocChanged's cursor-clamp never sees a not-ready
// document and never resets the cursor to (0,0) - the existing
// ClampCursor/EnsureCursorVisible calls it already makes on every
// OnChanged tick are exactly what re-clamps the view to content that may
// now be shorter/longer, so no separate scroll-position bookkeeping is
// needed here.
procedure TEditorDoc.ReloadFromDisk;
var
  Life: ILifeFlag;
  Gen: Cardinal;
  URI: string;
  Cancel: IJobCancelToken;
  MaxBytes: Int64;
begin
  Life := FLife;
  if not CanReloadFromDisk then
    Exit;
  Inc(FGen);
  Gen := FGen;
  URI := FURI;
  Cancel := TJobCancelToken.Create;
  FCancel := Cancel;
  if FWantEdit then
    MaxBytes := cEditorEditMaxBytes
  else
    MaxBytes := cEditorMaxBytes;
  ReadWithStatAsync(Gen, URI, MaxBytes, Cancel,
    procedure(const ABytes: TBytes; const AError: TVfsError)
    var
      Text: string;
      Enc: TTextFileEncoding;
      IsBin: Boolean;
    begin
      if not Life.Alive or (Gen <> FGen) then
        Exit;
      FCancel := nil;
      // A failed read, a decode failure, or content that now looks binary
      // is left alone rather than surfaced as an error or flipped into Hex
      // mid-view - most likely a transient race with the writer still
      // mid-save; the next change notification gets another try.
      if (AError.Code <> vecOk) or (not DetectAndDecodeText(ABytes, Text, Enc, IsBin)) or IsBin then
        Exit;
      FRawBytes := Copy(ABytes);
      FEncoding := Enc;
      ApplyLoadedText(Text);
      RefreshReadOnly;
      AcceptReadStat;
      NotifyChanged;
    end);
end;

function TEditorDoc.CanFollow: Boolean;
begin
  if (not FReady) or FBinary or FLoading or HasArchiveChain(FURI) then
    Exit(False);
  if FStreaming then
    Result := (FStreamPath <> '') and (not FStreamPathIsTemp) and
      (FStreamEncoding <> tfeUtf16LE) and (FStreamEncoding <> tfeUtf16BE)
  else
    Result := FPath <> '';
end;

procedure TEditorDoc.SetFollow(AValue: Boolean);
begin
  AValue := AValue and CanFollow;
  if AValue = FFollow then
    Exit;
  FFollow := AValue;
  StartWatchingCurrentFile;
  if FFollow then
    CheckExternalChange;
end;

// The streamed index keeps one entry per line start and, last, either the
// start of the open line (the file ended with LF) or the file size closing a
// partial last line. The scan starts at the end of the indexed part of the
// file, or at the start of a partial last line, so only the appended bytes
// are read.
procedure TEditorDoc.CheckStreamGrowth;
var
  Life: ILifeFlag;
  Gen: Cardinal;
  Path: string;
  OldSize, PrevStart: Int64;
begin
  if not (FFollow and FStreaming and FReady and (not FIndexing) and (not FLoading) and
    (FStreamPath <> '') and (not FStreamPathIsTemp)) then
    Exit;
  if FGrowing then
  begin
    FRecheckGrowth := True;
    Exit;
  end;
  FGrowing := True;
  Life := FLife;
  Gen := FGen;
  Path := FStreamPath;
  OldSize := FStreamFileSize;
  if FIndexCount >= 2 then
    PrevStart := FLineOffsets[FIndexCount - 2]
  else
    PrevStart := 0;
  TThread.CreateAnonymousThread(
    procedure
    var
      FS: TFileStream;
      Buf: TBytes;
      Offsets: TArray<Int64>;
      Count, I, Got: Integer;
      Pos, NewSize, Resume: Int64;
      Last: Byte;
      Failed: Boolean;
    begin
      Failed := False;
      Count := 0;
      NewSize := OldSize;
      Resume := OldSize;
      SetLength(Offsets, 256);
      try
        FS := TSourceStream.Create(WinApiPath(Path), fmOpenRead or fmShareDenyNone);
        try
          NewSize := FS.Size;
          if NewSize > OldSize then
          begin
            if OldSize > 0 then
            begin
              FS.Position := OldSize - 1;
              FS.ReadBuffer(Last, 1);
              if Last <> 10 then
                Resume := PrevStart;
            end;
            FS.Position := Resume;
            Pos := Resume;
            SetLength(Buf, cStreamScanChunk);
            repeat
              Got := FS.Read(Buf[0], Length(Buf));
              for I := 0 to Got - 1 do
                if Buf[I] = 10 then
                begin
                  if Count >= Length(Offsets) then
                    SetLength(Offsets, Length(Offsets) * 2);
                  Offsets[Count] := Pos + I + 1;
                  Inc(Count);
                end;
              Inc(Pos, Got);
            until Got <= 0;
            NewSize := Pos;
          end;
        finally
          FS.Free;
        end;
      except
        Failed := True;
      end;
      TThread.Queue(nil,
        procedure
        begin
          if (not Life.Alive) or (Gen <> FGen) then
            Exit;
          FGrowing := False;
          if not Failed then
            ApplyStreamGrowth(OldSize, NewSize, Resume, Offsets, Count);
          if FRecheckGrowth then
          begin
            FRecheckGrowth := False;
            CheckStreamGrowth;
          end;
        end);
    end).Start;
end;

procedure TEditorDoc.ApplyStreamGrowth(AOldSize, ANewSize, AResume: Int64;
  const AOffsets: TArray<Int64>; ACount: Integer);
var
  I, FirstChanged: Integer;
  URI: string;
  WantEdit: Boolean;
begin
  if not (FFollow and FStreaming and FReady and (not FIndexing)) then
    Exit;
  if ANewSize < AOldSize then
  begin
    // Truncated or rotated: start again from the top of the new file.
    URI := FURI;
    WantEdit := FWantEdit;
    Close;
    OpenAsync(URI, WantEdit);
    Exit;
  end;
  if ANewSize = AOldSize then
    Exit;
  if FIndexCount > 2 then
    FirstChanged := FIndexCount - 2
  else
    FirstChanged := 0;
  // The sentinel of a partial last line goes; its line is indexed again.
  if AResume < AOldSize then
    Dec(FIndexCount);
  if FIndexCount + ACount + 1 > Length(FLineOffsets) then
    SetLength(FLineOffsets, FIndexCount + ACount + 1);
  for I := 0 to ACount - 1 do
    FLineOffsets[FIndexCount + I] := AOffsets[I];
  Inc(FIndexCount, ACount);
  if (FIndexCount = 0) or (FLineOffsets[FIndexCount - 1] < ANewSize) then
  begin
    FLineOffsets[FIndexCount] := ANewSize;
    Inc(FIndexCount);
  end;
  SetLength(FLineOffsets, FIndexCount);
  FStreamFileSize := ANewSize;
  ResetLineCache;
  TouchHighlight(FirstChanged);
  FStatus := Format('Streaming  %d lines', [FIndexCount - 1]);
  NotifyChanged;
end;

procedure TEditorDoc.ApplyLoadedText(const AText: string);
var
  I, Len, Start: Integer;
  Ch: Char;
  EndedWithBreak: Boolean;
begin
  FDecodedEncoding := FEncoding;
  FLinesAhead := False;
  FBytesAhead := False;
  FLossAccepted := False;
  FLines.Clear;
  TouchHighlight(0);
  FCrlf := False;
  Len := Length(AText);
  if Len = 0 then
  begin
    FLines.Add('');
    Exit;
  end;
  Start := 1;
  I := 1;
  EndedWithBreak := False;
  while I <= Len do
  begin
    Ch := AText[I];
    if Ch = #13 then
    begin
      FLines.Add(Copy(AText, Start, I - Start));
      if (I < Len) and (AText[I + 1] = #10) then
      begin
        FCrlf := True;
        Inc(I, 2);
      end
      else
        Inc(I);
      Start := I;
      EndedWithBreak := True;
    end
    else if Ch = #10 then
    begin
      FLines.Add(Copy(AText, Start, I - Start));
      Inc(I);
      Start := I;
      EndedWithBreak := True;
    end
    else
    begin
      Inc(I);
      EndedWithBreak := False;
    end;
  end;
  if Start <= Len then
    FLines.Add(Copy(AText, Start, Len - Start + 1))
  else if EndedWithBreak then
    FLines.Add('');
  if FLines.Count = 0 then
    FLines.Add('');
end;

function TEditorDoc.ApplyEncoding(AEncoding: TTextFileEncoding; ARedecode: Boolean): Boolean;
var
  Text: string;
begin
  Result := False;
  if not FReady then
    Exit;
  if FStreaming then
  begin
    // The line index built by StartStreamingOpen is aligned to whatever
    // code-unit width it was scanned with - 1 byte for UTF-8/ANSI/OEM, 2
    // bytes for UTF-16 (see Utf16PairIsLF). Redecoding within the same
    // width only changes how each line's bytes are decoded, not where
    // lines start, so the index stays valid (this is also how UTF-16
    // LE <-> BE re-decoding is allowed here - same 2-byte width, index
    // unaffected). Crossing widths would silently reinterpret the index at
    // the wrong granularity, so refuse instead of corrupting line
    // boundaries.
    if ((FStreamEncoding = tfeUtf16LE) or (FStreamEncoding = tfeUtf16BE)) <>
       ((AEncoding = tfeUtf16LE) or (AEncoding = tfeUtf16BE)) then
      Exit;
    FEncoding := AEncoding;
    if ARedecode then
    begin
      FStreamEncoding := AEncoding;
      ResetLineCache;
    end;
    NotifyChanged;
    Result := True;
    Exit;
  end;
  if Length(FRawBytes) = 0 then
    Exit;
  FEncoding := AEncoding;
  if ARedecode then
  begin
    Text := DecodeTextWithEncoding(FRawBytes, AEncoding);
    ApplyLoadedText(Text);
    FBinary := False;
    // Edits held by the bytes survive the new reading of them.
    if FBytesEdited then
      FDirty := True
    else
      ClearDirty;
    FError := '';
    if FReadOnly then
      FStatus := 'Read-only'
    else
      FStatus := '';
  end;
  NotifyChanged;
  Result := True;
end;

function TEditorDoc.ByteCount: Integer;
begin
  Result := Length(FRawBytes);
end;

function TEditorDoc.GetByte(AIndex: Integer): Byte;
begin
  if (AIndex < 0) or (AIndex >= Length(FRawBytes)) then
    Result := 0
  else
    Result := FRawBytes[AIndex];
end;

procedure TEditorDoc.SetByte(AIndex: Integer; AValue: Byte);
begin
  if FStreaming or FReadOnly or (not FReady) then
    Exit;
  if (AIndex < 0) or (AIndex >= Length(FRawBytes)) then
    Exit;
  FRawBytes[AIndex] := AValue;
  if Length(FByteChanged) <> Length(FRawBytes) then
    SetLength(FByteChanged, Length(FRawBytes));
  FByteChanged[AIndex] := 1;
  FBytesAhead := True;
  FBytesEdited := True;
  FDirty := True;
  NotifyChanged;
end;

procedure TEditorDoc.InsertByte(AIndex: Integer; AValue: Byte);
var
  N: Integer;
  Tmp, Flags: TBytes;
begin
  if FStreaming or FReadOnly or (not FReady) then
    Exit;
  N := Length(FRawBytes);
  if AIndex < 0 then
    AIndex := 0;
  if AIndex > N then
    AIndex := N;
  SetLength(Tmp, N + 1);
  if AIndex > 0 then
    Move(FRawBytes[0], Tmp[0], AIndex);
  Tmp[AIndex] := AValue;
  if AIndex < N then
    Move(FRawBytes[AIndex], Tmp[AIndex + 1], N - AIndex);
  FRawBytes := Tmp;
  Flags := FByteChanged;
  SetLength(FByteChanged, N + 1);
  if Length(Flags) = N then
  begin
    if AIndex > 0 then
      Move(Flags[0], FByteChanged[0], AIndex);
    if AIndex < N then
      Move(Flags[AIndex], FByteChanged[AIndex + 1], N - AIndex);
  end
  else
    FillChar(FByteChanged[0], N + 1, 0);
  FByteChanged[AIndex] := 1;
  FBytesAhead := True;
  FBytesEdited := True;
  FDirty := True;
  NotifyChanged;
end;

procedure TEditorDoc.DeleteByte(AIndex: Integer);
var
  N: Integer;
  Tmp: TBytes;
begin
  if FStreaming or FReadOnly or (not FReady) then
    Exit;
  N := Length(FRawBytes);
  if (AIndex < 0) or (AIndex >= N) then
    Exit;
  if Length(FByteChanged) = N then
    Delete(FByteChanged, AIndex, 1)
  else
    SetLength(FByteChanged, 0);
  if N = 1 then
    SetLength(FRawBytes, 0)
  else
  begin
    SetLength(Tmp, N - 1);
    if AIndex > 0 then
      Move(FRawBytes[0], Tmp[0], AIndex);
    if AIndex < N - 1 then
      Move(FRawBytes[AIndex + 1], Tmp[AIndex], N - AIndex - 1);
    FRawBytes := Tmp;
  end;
  FBytesAhead := True;
  FBytesEdited := True;
  FDirty := True;
  NotifyChanged;
end;

function TEditorDoc.SnapshotBytes: TBytes;
begin
  Result := Copy(FRawBytes);
end;

function TEditorDoc.ByteChanged(AIndex: Integer): Boolean;
begin
  Result := (AIndex >= 0) and (AIndex < Length(FByteChanged)) and
    (Length(FByteChanged) = Length(FRawBytes)) and (FByteChanged[AIndex] <> 0);
end;

function TEditorDoc.SnapshotChanged: TBytes;
begin
  Result := Copy(FByteChanged);
end;

procedure TEditorDoc.RestoreBytes(const ABytes: TBytes; AMarkDirty: Boolean;
  const AChanged: TBytes);
begin
  FRawBytes := Copy(ABytes);
  if Length(AChanged) = Length(FRawBytes) then
    FByteChanged := Copy(AChanged)
  else
    SetLength(FByteChanged, 0);
  FBytesAhead := True;
  if AMarkDirty then
  begin
    FBytesEdited := True;
    FDirty := True;
  end;
  NotifyChanged;
end;

function TEditorDoc.BuildSaveText: string;
var
  I, N: Integer;
  EOL: string;
  Text: TStringBuilder;
begin
  if FCrlf then
    EOL := #13#10
  else
    EOL := #10;
  // One buffer for the whole file. Appending each line to a growing string
  // stalls saving a long document.
  N := 0;
  for I := 0 to FLines.Count - 1 do
    Inc(N, Length(FLines[I]));
  if FLines.Count > 1 then
    Inc(N, Length(EOL) * (FLines.Count - 1));
  Text := TStringBuilder.Create(N);
  try
    for I := 0 to FLines.Count - 1 do
    begin
      Text.Append(FLines[I]);
      if I < FLines.Count - 1 then
        Text.Append(EOL);
    end;
    Result := Text.ToString;
  finally
    Text.Free;
  end;
end;

procedure TEditorDoc.OpenAsync(const AURI: string; AWantEdit: Boolean);
var
  Life: ILifeFlag;
  Gen: Cardinal;
  URI: string;
  MaxBytes: Int64;
begin
  Life := FLife;
  Close;
  URI := AURI;
  FURI := URI;
  FWantEdit := AWantEdit;
  if HasArchiveChain(URI) then
    FPath := VfsUriTitle(URI)
  else
    FPath := FileUriToPath(URI);
  Inc(FGen);
  Gen := FGen;
  FLoading := True;
  FReady := False;
  FError := '';
  FStatus := T('ui.editor.loading', 'Loading...');
  ResetLoadProgress;
  FLoadBeganTick := TThread.GetTickCount64;
  FCancel := NewLoadToken(Gen);
  NotifyChanged;

  if AWantEdit then
    MaxBytes := cEditorEditMaxBytes
  else
    MaxBytes := cEditorMaxBytes;
  FLoadMaxBytes := MaxBytes;
  ReadWithStatAsync(Gen, URI, MaxBytes, FCancel,
    procedure(const ABytes: TBytes; const AError: TVfsError)
    var
      Text: string;
      Enc: TTextFileEncoding;
      IsBin: Boolean;
    begin
      if not Life.Alive or (Gen <> FGen) then
        Exit;
      // A plain local file that's too big for the whole-buffer
      // read gets a second chance as a streaming (line-indexed) doc instead
      // of surfacing "File too large". vecNotSupported from
      // TFileVirtualFileSystem.ReadBytesAsync means exactly "too large for
      // MaxBytes" (see uFileVfs.pas); it isn't reused there for any other
      // reason.
      if (AError.Code = vecNotSupported) and (not HasArchiveChain(URI)) and (FPath <> '') then
      begin
        StartStreamingOpen(FPath, Gen);
        Exit;
      end;
      // An oversized archive entry (or a file a plugin serves, such as a
      // remote server's) gets the same second chance, but there's no local
      // file to seek/line-index directly - copy it to a temp file first
      // (reusing the same CopyAsync path F5/Copy uses to pull a file out of a
      // ZIP), then stream from that temp copy.
      if (AError.Code = vecNotSupported) and (HasArchiveChain(URI) or IsGenericVfsUri(URI)) then
      begin
        // Unpacking an archive entry is local work; a remote file is a download.
        if FAskBeforeDownload and not HasArchiveChain(URI) then
        begin
          FDownloadPending := True;
          NotifyChanged;
          Exit;
        end;
        StartStreamingOpenFromArchive(URI, Gen);
        Exit;
      end;
      FLoading := False;
      FCancel := nil;
      if AError.Code <> vecOk then
      begin
        if AWantEdit and (AError.Code = vecNotFound) and (FPath <> '') and
          (not HasArchiveChain(URI)) then
        begin
          BeginEmptyNewFile;
          Exit;
        end;
        SetLength(FRawBytes, 0);
        FError := AError.Message;
        FStatus := '';
        FReady := False;
      end
      else if not DetectAndDecodeText(ABytes, Text, Enc, IsBin) then
      begin
        // Binary (NUL bytes, etc.): keep raw dump for Hex Viewer.
        if IsBin then
        begin
          FRawBytes := Copy(ABytes);
          FBinary := True;
          FEncoding := tfeUtf8;
          FLines.Clear;
          TouchHighlight(0);
          FLines.Add('');
          RefreshReadOnly;
          ClearDirty;
          FError := '';
          FReady := True;
          FStatus := T('ui.editor.hexBytes', 'Hex  %d bytes', [Length(FRawBytes)]);
          StartWatchingCurrentFile; // no-op for binary (see StartWatchingCurrentFile)
        end
        else
        begin
          SetLength(FRawBytes, 0);
          FBinary := False;
          FError := T('ui.editor.cannotDecode', 'Cannot decode text');
          FStatus := '';
          FReady := False;
        end;
      end
      else
      begin
        FRawBytes := Copy(ABytes);
        FBinary := False;
        FEncoding := Enc;
        ApplyLoadedText(Text);
        RefreshReadOnly;
        ClearDirty;
        FError := '';
        FReady := True;
        if Length(FRawBytes) > cEditorMaxBytes then
          FStatus := Format('Loaded  %d MB', [Length(FRawBytes) div (1024 * 1024)])
        else if FReadOnly then
          FStatus := 'Read-only'
        else
          FStatus := '';
        AcceptReadStat;
        StartWatchingCurrentFile;
      end;
      NotifyChanged;
    end);
end;

procedure TEditorDoc.BeginEmptyNewFile;
begin
  SetLength(FRawBytes, 0);
  FBinary := False;
  FEncoding := tfeUtf8;
  ApplyLoadedText('');
  FCrlf := True;
  RefreshReadOnly;
  ClearDirty;
  FError := '';
  FReady := True;
  FStatus := '';
  StartWatchingCurrentFile;
  NotifyChanged;
end;

{ Line-indexed streaming open for a local file that ReadBytesAsync
  refused as too large. Two phases, both off the UI thread:
    1. Sample the first cStreamSampleBytes to detect encoding/binary - reuses
       the exact same DetectAndDecodeText used for the whole-buffer path, so
       detection behavior matches for the part of the file that overlaps.
    2. Scan the whole file once (cStreamScanChunk-sized reads) to build
       FLineOffsets. Byte-level LF scanning (one byte at a time) is safe for
       UTF-8/ANSI/OEM - a raw 0x0A byte is never part of a multi-byte UTF-8
       sequence, and single-byte code pages have no multi-byte sequences at
       all - but NOT safe for UTF-16, where a lone 0x0A byte can be the
       non-LF half of an unrelated code unit, so UTF-16 gets its own 2-byte-
       code-unit-aligned scan instead (see Utf16PairIsLF below); this is
       possible only because UTF-16 is BOM-only detected in this codebase
       (DetectAndDecodeText), which guarantees content starts 2-byte-aligned
       right after the 2-byte BOM. Binary samples open in Hex (up to
       cEditorEditMaxBytes) rather than failing with "File too large". }

/// <summary>True when (AByte0, AByte1), read in AIsLE's byte order, is the
/// UTF-16 code unit 0x000A (LF). LE stores it as [0x0A, 0x00]; BE as
/// [0x00, 0x0A].</summary>
function Utf16PairIsLF(AByte0, AByte1: Byte; AIsLE: Boolean): Boolean;
begin
  if AIsLE then
    Result := (AByte0 = 10) and (AByte1 = 0)
  else
    Result := (AByte0 = 0) and (AByte1 = 10);
end;

// Off the UI thread: sniffs APath's first chunk to tell text from binary,
// then either loads it whole as hex (binary) or leaves text to
// IndexStreamingLines. AErr is set on any failure; the other out params are
// meaningful only when AErr = ''.
procedure TEditorDoc.ScanFileForStreaming(const APath: string;
  const ACancel: IJobCancelToken; out AErr: string; out AHexMode: Boolean;
  out AHexBuf: TBytes; out ADetEnc: TTextFileEncoding; out ASize: Int64);
var
  FS: TFileStream;
  Sample: TBytes;
  SampleLen: Int64;
  DetIsBin: Boolean;
  DetText: string;
  HexLen: Int64;
begin
  AErr := '';
  AHexMode := False;
  ADetEnc := tfeUtf8;
  ASize := 0;
  SetLength(AHexBuf, 0);
  try
    if not TFile.Exists(WinApiPath(APath)) then
    begin
      AErr := 'File not found';
      Exit;
    end;
    ASize := TFile.GetSize(WinApiPath(APath));
    FS := TSourceStream.Create(WinApiPath(APath), fmOpenRead or fmShareDenyNone);
    try
      if ASize < cStreamSampleBytes then
        SampleLen := ASize
      else
        SampleLen := cStreamSampleBytes;
      SetLength(Sample, SampleLen);
      if SampleLen > 0 then
        FS.Read(Sample[0], SampleLen);
      // The cut at SampleLen is arbitrary, not an encoding boundary, unless
      // the sample is the whole file (real EOF) - drop a trailing incomplete
      // UTF-8 sequence so it doesn't make a UTF-8 file look invalid
      // (see TrimUtf8SampleTail).
      if SampleLen < ASize then
        TrimUtf8SampleTail(Sample);
      if not DetectAndDecodeText(Sample, DetText, ADetEnc, DetIsBin) then
        DetIsBin := True;

      if DetIsBin then
      begin
        AHexMode := True;
        if ASize > cEditorEditMaxBytes then
          HexLen := cEditorEditMaxBytes
        else
          HexLen := ASize;
        FS.Position := 0;
        // A cancelled read is dropped by the caller along with its generation.
        if JobReadStream(FS, HexLen, ACancel, AHexBuf) and (Length(AHexBuf) <> HexLen) then
          AErr := T('ui.editor.cannotRead', 'Cannot read file');
      end;
    finally
      FS.Free;
    end;
  except
    on E: Exception do
      AErr := DocFileErrorText(E);
  end;
end;

// Appends a batch of line-start offsets to the table on the UI thread. The
// first batch makes the document ready; the final one also closes the table
// with the file-size sentinel and ends indexing.
procedure TEditorDoc.AppendIndexBatch(const ABatch: TArray<Int64>; ACount: Integer;
  ADonePos, ASize: Int64; AFinal: Boolean);
var
  I: Integer;
begin
  if FIndexCount + ACount + 1 > Length(FLineOffsets) then
    SetLength(FLineOffsets, (FIndexCount + ACount + 1) * 2);
  for I := 0 to ACount - 1 do
    FLineOffsets[FIndexCount + I] := ABatch[I];
  Inc(FIndexCount, ACount);
  if AFinal then
  begin
    // The last line runs to EOF when the file does not end with LF.
    if (FIndexCount = 0) or (FLineOffsets[FIndexCount - 1] < ASize) then
    begin
      FLineOffsets[FIndexCount] := ASize;
      Inc(FIndexCount);
    end;
    SetLength(FLineOffsets, FIndexCount);
    FIndexing := False;
    FIndexPercent := 100;
    FCancel := nil;
    StartWatchingCurrentFile;
    if FWantEdit then
      FStatus := Format('Too large to edit  %d MB', [ASize div (1024 * 1024)])
    else
      FStatus := Format('Streaming  %d lines', [FIndexCount - 1]);
  end
  else if ASize > 0 then
  begin
    FIndexPercent := Integer(ADonePos * 100 div ASize);
    FStatus := Format('Indexing  %d%%  %d lines', [FIndexPercent, FIndexCount - 1]);
  end;
  FLoading := False;
  FReady := True;
  NotifyChanged;
end;

// Worker thread: walks the file once collecting line-start byte offsets (LF
// for 8-bit encodings, matching UTF-16 code-unit pairs for UTF-16) and hands
// them to the UI thread in batches, so the start of a huge file can be shown
// while the rest is still being indexed. The first entry is the first line's
// start, past any BOM. Batches are published at most every cIndexPublishMs.
procedure TEditorDoc.IndexStreamingLines(const APath: string; ASize: Int64;
  ADetEnc: TTextFileEncoding; const ACancel: IJobCancelToken;
  AGen: Cardinal; const ALife: ILifeFlag);
const
  cIndexPublishMs = 100;
var
  FS: TFileStream;
  ChunkBuf: TBytes;
  Batch: TArray<Int64>;
  BatchCount: Integer;
  Pos, Read: Int64;
  LastPublish: UInt64;
  I: Integer;
  IsUtf16, IsLE, HasPending, Failed: Boolean;
  PendingByte: Byte;

  procedure Add(AOffset: Int64);
  begin
    if BatchCount >= Length(Batch) then
      SetLength(Batch, Length(Batch) * 2);
    Batch[BatchCount] := AOffset;
    Inc(BatchCount);
  end;

  procedure Publish(AFinal: Boolean; const AErr: string);
  var
    Copy_: TArray<Int64>;
    N: Integer;
    DonePos: Int64;
  begin
    N := BatchCount;
    DonePos := Pos;
    Copy_ := Copy(Batch, 0, N);
    BatchCount := 0;
    LastPublish := TThread.GetTickCount64;
    TThread.Queue(nil,
      procedure
      begin
        if not ALife.Alive or (AGen <> FGen) then
          Exit;
        if AErr <> '' then
        begin
          FLoading := False;
          FIndexing := False;
          FCancel := nil;
          FError := AErr;
          FStatus := '';
          FReady := False;
          NotifyChanged;
          Exit;
        end;
        AppendIndexBatch(Copy_, N, DonePos, ASize, AFinal);
      end);
  end;

begin
  Failed := False;
  IsUtf16 := (ADetEnc = tfeUtf16LE) or (ADetEnc = tfeUtf16BE);
  IsLE := ADetEnc = tfeUtf16LE;
  SetLength(Batch, 4096);
  BatchCount := 0;
  SetLength(ChunkBuf, cStreamScanChunk);
  HasPending := False;
  PendingByte := 0;
  try
    FS := TSourceStream.Create(WinApiPath(APath), fmOpenRead or fmShareDenyNone);
    try
      if IsUtf16 then
        Pos := 2
      else
        Pos := 0;
      Add(Pos);
      FS.Position := Pos;
      LastPublish := 0;
      while True do
      begin
        if JobCancelRequested(ACancel) then
          Exit;
        Read := FS.Read(ChunkBuf[0], Length(ChunkBuf));
        if Read <= 0 then
          Break;
        if not IsUtf16 then
        begin
          for I := 0 to Read - 1 do
            if ChunkBuf[I] = 10 then
              Add(Pos + I + 1);
        end
        else
        begin
          I := 0;
          // A leftover byte from the previous chunk pairs with this chunk's
          // first byte, keeping pairs on the code-unit grid even if a read
          // returns an odd byte count.
          if HasPending then
          begin
            if Utf16PairIsLF(PendingByte, ChunkBuf[0], IsLE) then
              Add(Pos + 1);
            HasPending := False;
            I := 1;
          end;
          while I + 1 < Read do
          begin
            if Utf16PairIsLF(ChunkBuf[I], ChunkBuf[I + 1], IsLE) then
              Add(Pos + I + 2);
            Inc(I, 2);
          end;
          if I < Read then
          begin
            PendingByte := ChunkBuf[Read - 1];
            HasPending := True;
          end;
        end;
        Inc(Pos, Read);
        if (LastPublish = 0) or (TThread.GetTickCount64 - LastPublish >= cIndexPublishMs) then
          Publish(False, '');
      end;
    finally
      FS.Free;
    end;
  except
    on E: Exception do
    begin
      Failed := True;
      Publish(True, DocFileErrorText(E));
    end;
  end;
  if not Failed then
    Publish(True, '');
end;

procedure TEditorDoc.StartStreamingOpen(const APath: string; AGen: Cardinal);
var
  Life: ILifeFlag;
  Cancel: IJobCancelToken;
begin
  Life := FLife;
  FStatus := T('ui.editor.stageIndexing', 'Indexing...');
  ResetLoadProgress;
  NotifyChanged;
  FCancel := NewLoadToken(AGen);
  Cancel := FCancel;
  TThread.CreateAnonymousThread(
    procedure
    var
      DetEnc: TTextFileEncoding;
      Size: Int64;
      HexBuf: TBytes;
      HexMode: Boolean;
      Err: string;
    begin
      ScanFileForStreaming(APath, Cancel, Err, HexMode, HexBuf, DetEnc, Size);

      TThread.Queue(nil,
        procedure
        begin
          if not Life.Alive or (AGen <> FGen) then
            Exit;
          if Err <> '' then
          begin
            FLoading := False;
            FCancel := nil;
            FError := Err;
            FStatus := '';
            FReady := False;
          end
          else if HexMode then
          begin
            FLoading := False;
            FCancel := nil;
            FStreaming := False;
            FStreamPath := '';
            FBinary := True;
            FEncoding := tfeUtf8;
            FRawBytes := HexBuf;
            FLines.Clear;
            TouchHighlight(0);
            FLines.Add('');
            FReadOnly := True;
            ClearDirty;
            FError := '';
            FReady := True;
            if Size > Length(FRawBytes) then
              FStatus := T('ui.editor.hexFirstBytes', 'Hex  first %d of %d bytes',
                [Length(FRawBytes), Size])
            else
              FStatus := T('ui.editor.hexBytes', 'Hex  %d bytes', [Length(FRawBytes)]);
          end
          else
          begin
            // The document turns ready with the first index batch.
            FStreaming := True;
            FStreamPath := APath;
            FStreamEncoding := DetEnc;
            FEncoding := DetEnc;
            FStreamFileSize := Size;
            SetLength(FLineOffsets, 0);
            FIndexCount := 0;
            FIndexing := True;
            ResetLineCache;
            FBinary := False;
            FReadOnly := True; // streaming docs start view-only until promote
            ClearDirty;
            FError := '';
          end;
          NotifyChanged;
        end);
      if (Err = '') and (not HexMode) and (not JobCancelRequested(Cancel)) then
        IndexStreamingLines(APath, Size, DetEnc, Cancel, AGen, Life);
    end).Start;
end;

{ An oversized archive entry has no local file to seek/line-index directly.
  Extract it to a temp file first - reusing the same CopyAsync path F5/Copy
  already uses to pull a single file out of a ZIP
  (TZipVirtualFileSystem.CopyAsync, "archive -> disk" branch) - then hand
  that temp path to StartStreamingOpen unchanged. }
procedure TEditorDoc.StartStreamingOpenFromArchive(const AURI: string; AGen: Cardinal);
var
  Life: ILifeFlag;
  TempPath: string;
  Cancel: IJobCancelToken;
begin
  Life := FLife;
  FStatus := T('ui.editor.stageExtracting', 'Extracting...');
  NotifyChanged;
  TempPath := TPath.GetTempFileName;
  ResetLoadProgress;
  FCancel := TJobCancelToken.Create;
  Cancel := FCancel;
  FVfs.CopyAsync(AURI, PathToFileUri(TempPath), Cancel,
    procedure(const ADone, ATotal: Int64; const AName: string;
      const AItemDone, AItemTotal: Int64; const AItemSrcPath, AItemDstPath: string)
    begin
      if Life.Alive then
        SetLoadProgress(AGen, ADone, ATotal);
    end,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      if not Life.Alive or (AGen <> FGen) then
        Exit;
      if not ASuccess then
      begin
        try
          if TFile.Exists(WinApiPath(TempPath)) then
            TFile.Delete(WinApiPath(TempPath));
        except
          // best-effort cleanup
        end;
        FLoading := False;
        FCancel := nil;
        FError := T('ui.editor.tooLargeForText', 'File too large to preview as text.');
        FStatus := '';
        FReady := False;
        NotifyChanged;
        Exit;
      end;
      // StartStreamingOpen takes over FCancel/FLoading/FGen bookkeeping from
      // here - same contract as the plain-local-file call site.
      FStreamPathIsTemp := True;
      StartStreamingOpen(TempPath, AGen);
    end, True, False);
end;

function TEditorDoc.TryPromoteStreaming: Boolean;
var
  Bytes: TBytes;
  Text: string;
  Enc: TTextFileEncoding;
  IsBin: Boolean;
  Path: string;
begin
  Result := False;
  if (not FStreaming) or (not FReady) or FLoading or FSaving or FIndexing then
    Exit;
  if FStreamFileSize > cEditorEditMaxBytes then
  begin
    FError := 'Too large to edit';
    FStatus := FError;
    NotifyChanged;
    Exit;
  end;
  Path := FStreamPath;
  if Path = '' then
    Exit;
  try
    // Stat before the read, so a write in between is seen when saving.
    FKnownSize := TFile.GetSize(WinApiPath(Path));
    FKnownWriteTime := TFile.GetLastWriteTime(WinApiPath(Path));
    Bytes := TFile.ReadAllBytes(WinApiPath(Path));
  except
    on E: Exception do
    begin
      FError := DocFileErrorText(E);
      FStatus := FError;
      NotifyChanged;
      Exit;
    end;
  end;
  FStreaming := False;
  SetLength(FLineOffsets, 0);
  FIndexCount := 0;
  ResetLineCache;
  FRawBytes := Bytes;
  if not DetectAndDecodeText(Bytes, Text, Enc, IsBin) then
  begin
    FBinary := True;
    FEncoding := tfeUtf8;
    FLines.Clear;
    TouchHighlight(0);
    FLines.Add('');
    FStatus := T('ui.editor.hexBytes', 'Hex  %d bytes', [Length(FRawBytes)]);
  end
  else
  begin
    FBinary := False;
    FEncoding := Enc;
    ApplyLoadedText(Text);
    FStatus := Format('Loaded  %d MB', [Length(FRawBytes) div (1024 * 1024)]);
  end;
  FReadOnly := False;
  ClearDirty;
  FError := '';
  RefreshReadOnly;
  NotifyChanged;
  Result := True;
end;

function TEditorDoc.TryClearOsReadOnly(out AError: string): Boolean;
var
  Path: string;
begin
  Result := False;
  AError := '';
  Path := FPath;
  if (Path = '') or HasArchiveChain(FURI) then
  begin
    AError := 'Cannot clear read-only here';
    Exit;
  end;
  try
    PlatformClearReadOnly(Path);
  except
    on E: Exception do
    begin
      AError := DocFileErrorText(E);
      Exit;
    end;
  end;
  FReadOnly := False;
  FError := '';
  FStatus := '';
  RefreshReadOnly;
  NotifyChanged;
  Result := True;
end;

procedure TEditorDoc.SaveFailed(const AMessage: string);
begin
  FError := AMessage;
  FStatus := AMessage;
  NotifyChanged;
end;

function TEditorDoc.UnencodableMessage: string;
var
  I: Integer;
begin
  I := 0;
  while (I < FLines.Count - 1) and TextFitsEncoding(FLines[I], FEncoding) do
    Inc(I);
  Result := T('ui.editor.cannotEncode',
    'Not saved: %s cannot hold some characters (line %d); choose another encoding',
    [TextEncodingName(FEncoding), I + 1]);
end;

function TEditorDoc.LossyBytesMessage: string;
begin
  Result := T('ui.editor.lossyBytes',
    'Not saved: parts of the file are not valid %s and would change; repeat to proceed',
    [TextEncodingName(FDecodedEncoding)]);
end;

function TEditorDoc.SwitchRepresentation(AToBytes: Boolean; out AError: string): Boolean;
var
  Text: string;
  Decoded: TTextFileEncoding;
begin
  AError := '';
  Result := True;
  if FBinary or FStreaming then
    Exit;
  if AToBytes and FLinesAhead then
  begin
    Text := BuildSaveText;
    if not TextFitsEncoding(Text, FEncoding) then
    begin
      AError := UnencodableMessage;
      Exit(False);
    end;
    if not FLossAccepted and not BytesSurviveDecoding(FRawBytes, FDecodedEncoding) then
    begin
      FLossAccepted := True;
      AError := LossyBytesMessage;
      Exit(False);
    end;
    FRawBytes := EncodeTextBytes(Text, FEncoding);
    SetLength(FByteChanged, 0);
    FDecodedEncoding := FEncoding;
    FLinesAhead := False;
    FBytesEdited := True;
  end
  else if (not AToBytes) and FBytesAhead then
  begin
    Decoded := FDecodedEncoding;
    ApplyLoadedText(DecodeTextWithEncoding(FRawBytes, Decoded));
    FDecodedEncoding := Decoded;
    NotifyChanged;
  end;
end;

procedure TEditorDoc.SaveAsync(ARawBytes: Boolean);
var
  SaveGen: Cardinal;
  Raw: Boolean;
  Text, Err: string;
  Enc: TTextFileEncoding;
  Bytes: TBytes;
begin
  if (not FReady) or FSaving or FLoading then
    Exit;
  if FStreaming then
  begin
    SaveFailed('Streaming view is read-only');
    Exit;
  end;
  if FReadOnly then
  begin
    SaveFailed('File is read-only');
    Exit;
  end;
  Raw := ARawBytes or FBinary;
  if Raw and HasArchiveChain(FURI) then
  begin
    SaveFailed('Cannot save binary into an archive');
    Exit;
  end;
  if Raw and (FPath = '') then
  begin
    SaveFailed('Cannot save');
    Exit;
  end;
  if not SwitchRepresentation(Raw, Err) then
  begin
    SaveFailed(Err);
    Exit;
  end;
  Text := '';
  Bytes := nil;
  Enc := FEncoding;
  if Raw then
    Bytes := Copy(FRawBytes)
  else
  begin
    Text := BuildSaveText;
    if not TextFitsEncoding(Text, Enc) then
    begin
      SaveFailed(UnencodableMessage);
      Exit;
    end;
    if not FLossAccepted and not BytesSurviveDecoding(FRawBytes, FDecodedEncoding) then
    begin
      FLossAccepted := True;
      SaveFailed(LossyBytesMessage);
      Exit;
    end;
  end;
  Inc(FSaveGen);
  SaveGen := FSaveGen;
  FSaving := True;
  FError := '';
  FStatus := 'Saving...';
  NotifyChanged;
  if (FPath = '') or HasArchiveChain(FURI) then
  begin
    WriteDocument(SaveGen, Raw, Text, Bytes, Enc);
    Exit;
  end;
  // The watcher does not reload a document with edits, and may miss a change
  // on a network drive: compare the file with what was read before writing.
  StatFileAsync(FPath, FGen,
    procedure(AExists: Boolean; ASize: Int64; AWriteTime: TDateTime)
    begin
      if SaveGen <> FSaveGen then
        Exit;
      if AExists and (not KnownStatPending) and
        ((ASize <> FKnownSize) or (AWriteTime <> FKnownWriteTime)) then
      begin
        // Seen once: the next save overwrites unless the file changes again.
        FKnownSize := ASize;
        FKnownWriteTime := AWriteTime;
        Inc(FKnownStatSeq);
        FSaving := False;
        SaveFailed(T('ui.editor.changedOnDisk',
          'Not saved: the file changed on disk; save again to overwrite it'));
        Exit;
      end;
      WriteDocument(SaveGen, Raw, Text, Bytes, Enc);
    end);
end;

procedure TEditorDoc.WriteDocument(ASaveGen: Cardinal; ARaw: Boolean;
  const AText: string; const ABytes: TBytes; AEncoding: TTextFileEncoding);
var
  Life: ILifeFlag;
  URI, Path, Text: string;
  Raw: TBytes;
  OnDone: TVfsBoolCallback;
begin
  Life := FLife;
  URI := FURI;
  Path := FPath;
  Text := AText;
  Raw := ABytes;
  OnDone :=
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      if not Life.Alive or (ASaveGen <> FSaveGen) then
        Exit;
      FSaving := False;
      FCancel := nil;
      if not ASuccess then
      begin
        FError := AError.Message;
        FStatus := FError;
        if AError.Code = vecAccessDenied then
          FReadOnly := True;
      end
      else
      begin
        if not ARaw then
        begin
          FRawBytes := EncodeTextBytes(Text, AEncoding);
          FDecodedEncoding := AEncoding;
          FLinesAhead := False;
          FBytesAhead := False;
          FLossAccepted := False;
        end;
        ClearDirty;
        FError := '';
        FStatus := 'Saved';
        RefreshReadOnly;
        StartWatchingCurrentFile;
        if not HasArchiveChain(FURI) then
          RecordKnownFileStat; // so the watcher notification our own write triggers is a no-op
      end;
      NotifyChanged;
    end;

  if ARaw then
  begin
    TThread.CreateAnonymousThread(
      procedure
      var
        Ok: Boolean;
        Failure: TVfsError;
      begin
        Ok := False;
        Failure := TVfsError.Ok;
        try
          RewriteFileSafely(Path, Raw);
          Ok := True;
        except
          on E: Exception do
            Failure := TVfsError.Make(vecIOError, DocFileErrorText(E), URI);
        end;
        TThread.Queue(nil,
          procedure
          begin
            OnDone(Ok, Failure);
          end);
      end).Start;
    Exit;
  end;

  FCancel := TJobCancelToken.Create;
  if HasArchiveChain(URI) then
    WriteArchiveEntryAsync(URI, EncodeTextBytes(Text, AEncoding), OnDone)
  else
    FVfs.WriteTextAsync(URI, Text, AEncoding, FCancel, OnDone);
end;

// Archive backends take a file to copy in, not text: the entry is staged in a
// temp file and copied in with overwrite.
procedure TEditorDoc.WriteArchiveEntryAsync(const AURI: string;
  const ABytes: TBytes; const AOnDone: TVfsBoolCallback);
var
  Tmp: string;
begin
  Tmp := TPath.Combine(TPath.GetTempPath, 'mtn2-edit-' + TPath.GetGUIDFileName(False));
  try
    TFile.WriteAllBytes(Tmp, ABytes);
  except
    on E: Exception do
    begin
      AOnDone(False, TVfsError.Make(vecIOError, E.Message, AURI));
      Exit;
    end;
  end;
  FVfs.CopyAsync(PathToFileUri(Tmp), AURI, FCancel, nil,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      try
        TFile.Delete(Tmp);
      except
      end;
      AOnDone(ASuccess, AError);
    end, True);
end;

end.

unit uConsoleBuffer;

{ Line-oriented console history with ANSI VT100 parser and TrueColor cell support.
  Accepts raw process output (CR/LF/CRLF, CSI/OSC/SGR) and stores a styled cell
  scrollback (TConsoleRow = TArray<TCharCell>) up to 10 000+ lines. }

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Math, System.UITypes,
  System.Generics.Collections, uTerminalTypes, uANSIParser, uAltScreenGrid,
  uPrimaryScreenGrid, uCharWidth;

type
  TConsoleRow = TArray<TCharCell>;
  TConsoleLineGetter = reference to function(AIndex: Integer): string;

  /// <summary>Circular buffer with O(1) append and O(1) head eviction.</summary>
  TRingList<T> = class
  private
    FItems: TArray<T>;
    FHead: Integer;
    FCount: Integer;
    procedure Grow;
    function GetItem(AIndex: Integer): T; inline;
    procedure SetItem(AIndex: Integer; const AValue: T); inline;
  public
    procedure Add(const AValue: T);
    procedure Clear;
    procedure DropHead(ACount: Integer);
    property Count: Integer read FCount;
    property Items[AIndex: Integer]: T read GetItem write SetItem; default;
  end;

  TConsoleBuffer = class
  private
    FLock: TCriticalSection;
    FPlainLines: TRingList<string>;
    FCellLines: TRingList<TConsoleRow>;
    FMaxLines: Integer;
    FParseLocalInput: Boolean;
    FParseCols: Integer;
    FParseRows: Integer;
    FFollowTail: Boolean;
    FScroll: Integer;
    FPendingCR: Boolean;
    FPendingEraseToEOL: Boolean;
    FCursorCol: Integer;
    /// <summary>Index of the line CommitInputLine most recently started. Lines
    /// before this are submitted history - GetInputAfterPrompt's upward scan
    /// must never cross it, or it can find an old already-run command (e.g.
    /// "PS ...> ls" still sitting in scrollback) and mistake it for input the
    /// user is currently typing.</summary>
    FInputLineStart: Integer;
    FAnsiParser: TANSIParser;
    FAltGrid: TAltScreenGrid;
    FAltActive: Boolean;
    FAppCursorKeys: Boolean;
    FMouseTracking: Integer;
    FMouseSgr: Boolean;
    /// <summary>Set right after a local backspace erase (NotePendingLocalBackspace),
    /// cleared once the matching real-echo suppression window opens or a
    /// newline arrives without one ever starting (stale-guard). See
    /// FSuppressingBackspaceEcho.</summary>
    FPendingLocalBackspace: Boolean;
    /// <summary>True while swallowing the real shell's own CUP-based erase
    /// echo (hide-cursor / CUP / overwrite-with-spaces / CUP / show-cursor)
    /// for a backspace we already applied locally via AppendLocalInput(#8) -
    /// see NotePendingLocalBackspace. Real Windows conhost line-editing
    /// erases via absolute cursor addressing that does not map onto this
    /// buffer's unbounded scrollback coordinates (confirmed empirically),
    /// so the echo is discarded wholesale rather than misapplied.</summary>
    FSuppressingBackspaceEcho: Boolean;
    /// <summary>Latches True on the first real PTY-geometry AppendOutputEx
    /// call (see EnableGridModeLocked) and never reverts, except via a full
    /// Clear(). While True, FActiveGrid (not FPlainLines' bottom line) is
    /// the live, cursor-addressable "active screen"; FPlainLines/FCellLines
    /// become an archive of rows scrolled off its top -- see the unit's
    /// grid design (TPrimaryScreenGrid).</summary>
    FGridEnabled: Boolean;
    FActiveGrid: TPrimaryScreenGrid;
    procedure EnsureCurrentLineLocked;
    procedure StartNewLineLocked;
    procedure PutCellAtCursorLocked(AChar: Char; AFg, ABg: TAlphaColor; AAttrs: TCharCellAttributes);
    procedure PutTabAtCursorLocked(AFg, ABg: TAlphaColor; AAttrs: TCharCellAttributes);
    procedure TruncateLineToCursorLocked;
    procedure DeleteCharBeforeCursorLocked;
    procedure EraseFromCursorLocked(AElMode: Integer);
    procedure EraseCurrentLineLocked;
    /// <summary>Resets scrollback content and cursor bookkeeping only --
    /// unlike ClearAllLinesLocked, does NOT touch FGridEnabled/FActiveGrid.
    /// Used by EraseDisplayLocked so an in-session ESC[2J (which conhost
    /// sends routinely, not just at session start) resets visible content
    /// without dropping out of grid mode on every clear.</summary>
    procedure ClearContentLocked;
    procedure ClearAllLinesLocked;
    /// <summary>ED (ESC[2J) callback target: always a full reset (matches
    /// legacy; the ED mode argument is intentionally ignored: ED keeps its
    /// full-history-reset behavior in grid mode too), but keeps grid
    /// mode latched if it was already active instead of tearing it down.</summary>
    procedure EraseDisplayLocked(AEdMode: Integer);
    procedure TrimLocked(out ADeleted: Integer);
    function IsBlankLine(AIndex: Integer): Boolean;
    function LineCountLocked: Integer;
    function GetLineLocked(AIndex: Integer): string;
    function IsRowWrappedLocked(AIndex: Integer): Boolean;
    function LogicalStartLocked(AIndex: Integer): Integer;
    function LogicalLineLocked(AIndex: Integer): string;
    function GetRowLocked(AIndex: Integer): TConsoleRow;
    /// <summary>One-time grid-mode activation, latched by FGridEnabled. See
    /// AppendOutputEx's "(not FGridEnabled) and (ACols>0) and (ARows>0)" gate.</summary>
    procedure EnableGridModeLocked(ACols, ARows: Integer);
    /// <summary>FActiveGrid.OnArchiveRow target: files a row scrolled off
    /// the grid's top into the permanent FPlainLines/FCellLines archive.</summary>
    procedure ArchiveRowLocked(const ARow: TTerminalRow);
    /// <summary>Single entry point for write operations: each dispatches
    /// FGridEnabled ? FActiveGrid.<op> : <untouched legacy Xxx*Locked call>,
    /// called from AppendOutputEx's ANSI-parser callbacks in place of the
    /// direct legacy call, with the callbacks' existing FAltActive /
    /// FSuppressingBackspaceEcho guards left exactly where they are.</summary>
    procedure PutCharLocked(AChar: Char; AFg, ABg: TAlphaColor; AAttrs: TCharCellAttributes);
    procedure TabLocked(AFg, ABg: TAlphaColor; AAttrs: TCharCellAttributes);
    procedure NewLineLocked2(AFg, ABg: TAlphaColor);
    procedure CarriageReturnLocked;
    /// <summary>AIsLocalInput distinguishes a single synthetic #8 from
    /// NotePendingLocalBackspace (must delete-and-shift, matching legacy
    /// DeleteCharBeforeCursorLocked exactly) from a real PTY-echoed BS byte
    /// (always half of the standard "\b <space> \b" erase idiom -- WSL/bash;
    /// real conhost's own CUP-based idiom is suppressed before reaching
    /// here -- so it must be a non-destructive cursor-only move, or the
    /// idiom's trailing space-overwrite would land on the wrong, already-
    /// shifted cell and corrupt everything right of the cursor).</summary>
    procedure BackspaceEraseLocked(AIsLocalInput: Boolean);
    procedure EraseLineLocked(AElMode: Integer; AFg, ABg: TAlphaColor);
    /// <summary>ECH target: blanks ACount cells at the cursor (cursor stays).</summary>
    procedure EraseCharsLocked(ACount: Integer; AFg, ABg: TAlphaColor);
    /// <summary>CUP callback target. Grid-mode-only in effect (legacy has no
    /// row-cursor to address, so the else-branch is a no-op, matching
    /// today's outside-alt-screen behavior).</summary>
    procedure CursorPosLocked(ARow, ACol: Integer);
    /// <summary>CUF/CUB/CUU/CUD callback target. Grid-mode-only in effect,
    /// same as CursorPosLocked (legacy has no row/col cursor to move
    /// relative to).</summary>
    procedure MoveRelLocked(ADir: Char; ACount: Integer);
    procedure SyncGridSizeLocked(ACols, ARows: Integer);
    procedure BreakLineBeforeChunkLocked(const AChunk: string; AIsLocalInput: Boolean);
    // Parser callbacks of AppendOutputEx. Each one goes to the alternate
    // screen while it is active, otherwise to the primary buffer.
    procedure ParsedCellLocked(AChar: Char; AFg, ABg: TAlphaColor; AAttrs: TCharCellAttributes);
    procedure ParsedAsciiRunLocked(const AText: string; AStart, ALen: Integer;
      AFg, ABg: TAlphaColor; AAttrs: TCharCellAttributes);
    procedure ParsedNewLineLocked;
    procedure ParsedCarriageReturnLocked;
    procedure ParsedBackspaceLocked(AIsLocalInput: Boolean);
    procedure ParsedBackspaceCurrentLocked;
    procedure ParsedEraseLineLocked(AElMode: Integer);
    procedure ParsedEraseDisplayLocked(AEdMode: Integer);
    procedure ParsedCursorPosLocked(ARow, ACol: Integer);
    procedure ParsedCursorMoveLocked(ADir: Char; ACount: Integer);
    procedure ParsedCursorSaveRestoreLocked(ASave: Boolean);
    procedure ParsedSetModeLocked(AMode: Integer; ASet: Boolean; ACols, ARows: Integer);
    procedure ParsedSetModeCurrentLocked(AMode: Integer; ASet: Boolean);
    procedure SetAltScreenLocked(ASet: Boolean; ACols, ARows: Integer);
    procedure NoteCursorVisibilityLocked(AVisible: Boolean);
  public
    constructor Create(AMaxLines: Integer = 10000);
    destructor Destroy; override;
    procedure Clear;
    /// <summary>Lines kept above the screen (at least 100); lowering it drops the
    /// oldest lines with the next output.</summary>
    procedure SetMaxLines(AValue: Integer);
    property MaxLines: Integer read FMaxLines write SetMaxLines;
    procedure AppendOutput(const AText: string);
    /// <summary>Local keyboard/paste echo onto the current input line. Unlike
    /// AppendOutput, never reinterprets the text as an incoming shell prompt
    /// (the "looks like a drive path" heuristic is PTY-output-only; a pasted
    /// path starting with "X:\" is not a new prompt).</summary>
    function AppendLocalInput(const AText: string): Integer;
    /// <summary>Call right after locally erasing a character via
    /// AppendLocalInput(#8) (real Windows conhost line-editing profiles
    /// only -- not WSL/bash, which erases via a simple, non-CUP echo that
    /// already works correctly). Primes AppendOutputEx to swallow the real
    /// shell's own CUP-based erase echo when it arrives asynchronously,
    /// instead of double-applying it.</summary>
    procedure NotePendingLocalBackspace;
    procedure AppendCommand(const APrompt: string);
    procedure AppendStatus(const AText: string);
    procedure GetScrollMetrics(AViewH: Integer; out ATotal, ATop: Integer);
    function GetVisibleLines(AViewH: Integer; out ATotal, ATop: Integer): TArray<string>;
    function GetVisibleRows(AViewH: Integer; out ATotal, ATop: Integer): TArray<TConsoleRow>;
    function LineCount: Integer;
    function GetLine(AIndex: Integer): string;
    function GetRow(AIndex: Integer): TConsoleRow;
    /// <summary>Text typed after the shell prompt on a line (for line-buffered cmd input).</summary>
    function GetInputAfterPrompt(AIndex: Integer = -1): string;
    /// <summary>The whole line that starts at row AIndex, rows it wrapped
    /// onto included; '' for such a continuation row.</summary>
    function GetLogicalLine(AIndex: Integer): string;
    /// <summary>After Enter: close the input line so PTY output starts below.</summary>
    procedure CommitInputLine;
    /// <summary>Write cursor on the active input line. Independent of FollowTail:
    /// a click/scroll that unpins the tail must not hide the PTY caret while
    /// that line is still on screen.</summary>
    function GetInputCursor(out ALineIndex, ACol: Integer): Boolean;
    /// <summary>Number of leading columns of a line taken by the shell prompt
    /// (0 when no prompt is recognised).</summary>
    function GetPromptCols(ALineIndex: Integer): Integer;
    /// <summary>Append and return how many leading lines were trimmed.
    /// AIsLocalInput suppresses the PTY "incoming prompt" line-split heuristics
    /// (see AppendLocalInput).</summary>
    function AppendOutputEx(const AText: string; ACols: Integer = 0; ARows: Integer = 0;
      AIsLocalInput: Boolean = False): Integer;
    /// <summary>Reflow the alternate screen (if active) to new PTY dimensions.</summary>
    procedure ResizeAltScreen(ACols, ARows: Integer);
    /// <summary>Reflow the primary buffer's active grid (if grid mode is
    /// latched) to new PTY dimensions -- mirrors ResizeAltScreen. A no-op
    /// before grid mode has ever activated (FActiveGrid nil).</summary>
    procedure ResizePrimaryScreen(ACols, ARows: Integer);
    procedure ScrollBy(ADelta, AViewH: Integer);
    procedure ScrollTo(ATop, AViewH: Integer);
    procedure ScrollToStart;
    procedure DetachTail(AViewH: Integer);
    procedure ScrollToEnd;
    property FollowTail: Boolean read FFollowTail write FFollowTail;
    property AnsiParser: TANSIParser read FAnsiParser;
    property AltScreenActive: Boolean read FAltActive;
    property AltScreen: TAltScreenGrid read FAltGrid;
    /// <summary>DECCKM (ESC[?1h): the program wants arrows and Home/End as
    /// ESC O x instead of ESC [ x.</summary>
    property AppCursorKeys: Boolean read FAppCursorKeys;
    /// <summary>The mouse reporting mode the program asked for: 0 none, 1000
    /// buttons, 1002 buttons and drags, 1003 all motion.</summary>
    property MouseTracking: Integer read FMouseTracking;
    /// <summary>The program asked for SGR mouse reports (mode 1006).</summary>
    property MouseSgr: Boolean read FMouseSgr;
  end;

/// <summary>Finds the next (AForward) or previous match of ALowerNeedle (already
/// lower-case; case is ignored) in lines 0..ATotal-1, wrapping around. The scan
/// starts on row AStartRow: forward, after column AStartCol (-1 = from column 0);
/// backward, only matches that begin before column AStartCol. Returns the row
/// and the 0-based column of the match.</summary>
function ConsoleFindMatch(ATotal: Integer; const AGetLine: TConsoleLineGetter;
  const ALowerNeedle: string; AForward: Boolean; AStartRow, AStartCol: Integer;
  out ARow, ACol: Integer): Boolean;
/// <summary>Per column of ALine (AWidth columns): True where a match of
/// ALowerNeedle lies. Empty when the line has none.</summary>
function ConsoleMatchColumns(const ALine, ALowerNeedle: string;
  AWidth: Integer): TArray<Boolean>;

implementation

uses
  System.StrUtils, uConsolePtyPlainPrep;

const
  cInputScanRows = 1;

function ConsoleFindMatch(ATotal: Integer; const AGetLine: TConsoleLineGetter;
  const ALowerNeedle: string; AForward: Boolean; AStartRow, AStartCol: Integer;
  out ARow, ACol: Integer): Boolean;
var
  I, P, Last: Integer;
  Line: string;
begin
  Result := False;
  ARow := -1;
  ACol := -1;
  if (ATotal <= 0) or (ALowerNeedle = '') then
    Exit;
  AStartRow := EnsureRange(AStartRow, 0, ATotal - 1);
  // One extra visit returns to the start row, for the matches the first visit
  // skipped.
  for I := 0 to ATotal do
  begin
    if AForward then
      ARow := (AStartRow + I) mod ATotal
    else
      ARow := ((AStartRow - I) mod ATotal + ATotal) mod ATotal;
    Line := LowerCase(AGetLine(ARow));
    if AForward then
    begin
      if I = 0 then
        P := PosEx(ALowerNeedle, Line, Max(AStartCol + 2, 1))
      else
        P := PosEx(ALowerNeedle, Line, 1);
      if P > 0 then
      begin
        ACol := P - 1;
        Exit(True);
      end;
    end
    else
    begin
      if I = 0 then
        Last := AStartCol
      else
        Last := MaxInt;
      ACol := -1;
      P := PosEx(ALowerNeedle, Line, 1);
      while (P > 0) and (P - 1 < Last) do
      begin
        ACol := P - 1;
        P := PosEx(ALowerNeedle, Line, P + 1);
      end;
      if ACol >= 0 then
        Exit(True);
    end;
  end;
  ARow := -1;
end;

function ConsoleMatchColumns(const ALine, ALowerNeedle: string;
  AWidth: Integer): TArray<Boolean>;
var
  Line: string;
  P, N, I: Integer;
begin
  SetLength(Result, 0);
  if (ALowerNeedle = '') or (AWidth <= 0) then
    Exit;
  Line := LowerCase(ALine);
  P := PosEx(ALowerNeedle, Line, 1);
  if P = 0 then
    Exit;
  SetLength(Result, AWidth);
  N := Length(ALowerNeedle);
  while P > 0 do
  begin
    for I := P - 1 to Min(P + N - 2, AWidth - 1) do
      Result[I] := True;
    P := PosEx(ALowerNeedle, Line, P + N);
  end;
end;

/// <summary>Converts one active-grid row to its plain-text representation
/// (TrimRight'd, matching how the archive already stores completed lines --
/// see StartNewLineLocked). Grid cells are never #0 (Alloc/ClearAll/Reflow
/// always fill with ' '), so a straight CharValue read is safe.</summary>
function GridRowToString(const ARow: TTerminalRow): string;
var
  I: Integer;
begin
  SetLength(Result, Length(ARow));
  for I := 0 to High(ARow) do
    Result[I + 1] := ARow[I].CharValue;
  Result := TrimRight(Result);
end;

{ TRingList<T> }

procedure TRingList<T>.Grow;
var
  NewCap, I, Cap: Integer;
  NewItems: TArray<T>;
begin
  Cap := Length(FItems);
  if Cap < 64 then
    NewCap := 64
  else
    NewCap := Cap * 2;
  SetLength(NewItems, NewCap);
  for I := 0 to FCount - 1 do
    NewItems[I] := FItems[(FHead + I) mod Cap];
  FItems := NewItems;
  FHead := 0;
end;

function TRingList<T>.GetItem(AIndex: Integer): T;
begin
  Result := FItems[(FHead + AIndex) mod Length(FItems)];
end;

procedure TRingList<T>.SetItem(AIndex: Integer; const AValue: T);
begin
  FItems[(FHead + AIndex) mod Length(FItems)] := AValue;
end;

procedure TRingList<T>.Add(const AValue: T);
var
  Cap: Integer;
begin
  Cap := Length(FItems);
  if FCount >= Cap then
  begin
    Grow;
    Cap := Length(FItems);
  end;
  FItems[(FHead + FCount) mod Cap] := AValue;
  Inc(FCount);
end;

procedure TRingList<T>.Clear;
var
  I, Cap: Integer;
begin
  Cap := Length(FItems);
  if Cap > 0 then
    for I := 0 to FCount - 1 do
      FItems[(FHead + I) mod Cap] := Default(T);
  FHead := 0;
  FCount := 0;
end;

procedure TRingList<T>.DropHead(ACount: Integer);
var
  I, Cap: Integer;
begin
  if (ACount <= 0) or (FCount = 0) then
    Exit;
  if ACount >= FCount then
  begin
    Clear;
    Exit;
  end;
  Cap := Length(FItems);
  for I := 0 to ACount - 1 do
  begin
    FItems[FHead] := Default(T);
    Inc(FHead);
    if FHead >= Cap then
      FHead := 0;
  end;
  Dec(FCount, ACount);
end;

constructor TConsoleBuffer.Create(AMaxLines: Integer);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FPlainLines := TRingList<string>.Create;
  FCellLines := TRingList<TConsoleRow>.Create;
  FAnsiParser := TANSIParser.Create;
  FAnsiParser.OnTextRun := ParsedAsciiRunLocked;
  FAnsiParser.OnEraseChars :=
    procedure(ACount: Integer)
    begin
      if FAltActive then
      begin
        FAltGrid.EraseChars(ACount, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
        Exit;
      end;
      if FSuppressingBackspaceEcho then
        Exit;
      FPendingCR := False;
      EraseCharsLocked(ACount, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
    end;
  FAnsiParser.OnEdit :=
    procedure(ACmd: Char; AP1, AP2: Integer)
    var
      Fg, Bg: TAlphaColor;
      N: Integer;
    begin
      Fg := FAnsiParser.CurrentFg;
      Bg := FAnsiParser.CurrentBg;
      N := Max(AP1, 1);
      if FAltActive then
      begin
        case ACmd of
          'G': FAltGrid.MoveCol(N - 1);
          'd': FAltGrid.MoveRow(N - 1);
          'E': begin FAltGrid.MoveRel('B', N); FAltGrid.CarriageReturn; end;
          'F': begin FAltGrid.MoveRel('A', N); FAltGrid.CarriageReturn; end;
          '@': FAltGrid.InsertChars(N, Fg, Bg);
          'P': FAltGrid.DeleteChars(N, Fg, Bg);
          'L': FAltGrid.InsertLines(N, Fg, Bg);
          'M': FAltGrid.DeleteLines(N, Fg, Bg);
          'S': FAltGrid.ScrollLines(N, Fg, Bg);
          'T': FAltGrid.ScrollLines(-N, Fg, Bg);
          'r': FAltGrid.SetScrollRegion(AP1, AP2);
          'R': FAltGrid.ReverseIndex(Fg, Bg);
        end;
        Exit;
      end;
      // Column / row addressing is all the primary screen needs.
      if FGridEnabled and not FSuppressingBackspaceEcho then
        case ACmd of
          'G': begin FPendingCR := False; FActiveGrid.MoveAbs(FActiveGrid.CursorRow, N - 1); end;
          'd': begin FPendingCR := False; FActiveGrid.MoveAbs(N - 1, FActiveGrid.CursorCol); end;
        end;
    end;
  FAltGrid := TAltScreenGrid.Create;
  FAltActive := False;
  FGridEnabled := False;
  FActiveGrid := nil;
  FMaxLines := Max(AMaxLines, 100);
  FFollowTail := True;
  FScroll := 0;
  FPendingCR := False;
  FPendingEraseToEOL := False;
  FCursorCol := 0;
  FInputLineStart := 0;
  FPlainLines.Add('');
  FCellLines.Add(nil);
end;

procedure TConsoleBuffer.SetMaxLines(AValue: Integer);
begin
  FMaxLines := Max(AValue, 100);
end;

destructor TConsoleBuffer.Destroy;
begin
  FCellLines.Free;
  FPlainLines.Free;
  FAnsiParser.Free;
  FAltGrid.Free;
  FActiveGrid.Free;
  FLock.Free;
  inherited Destroy;
end;

function TConsoleBuffer.LineCountLocked: Integer;
begin
  Result := FPlainLines.Count;
  if FGridEnabled then
    Inc(Result, FActiveGrid.Rows);
end;

function TConsoleBuffer.GetLineLocked(AIndex: Integer): string;
begin
  if (AIndex >= 0) and (AIndex < FPlainLines.Count) then
    Result := FPlainLines[AIndex]
  else if FGridEnabled and (AIndex >= FPlainLines.Count) and
          (AIndex < FPlainLines.Count + FActiveGrid.Rows) then
    Result := GridRowToString(FActiveGrid.Grid[AIndex - FPlainLines.Count])
  else
    Result := '';
end;

function TConsoleBuffer.GetRowLocked(AIndex: Integer): TConsoleRow;
var
  I: Integer;
  GridRow: TTerminalRow;
begin
  if (AIndex >= 0) and (AIndex < FPlainLines.Count) then
    Result := FCellLines[AIndex]
  else if FGridEnabled and (AIndex >= FPlainLines.Count) and
          (AIndex < FPlainLines.Count + FActiveGrid.Rows) then
  begin
    GridRow := FActiveGrid.Grid[AIndex - FPlainLines.Count];
    SetLength(Result, Length(GridRow));
    for I := 0 to High(GridRow) do
      Result[I] := GridRow[I];
  end
  else
    Result := nil;
end;

// True when the text of row AIndex goes on in the row after it.
function TConsoleBuffer.IsRowWrappedLocked(AIndex: Integer): Boolean;
var
  Row: TConsoleRow;
  GridRow: Integer;
begin
  Result := False;
  if (AIndex < 0) or (AIndex >= LineCountLocked - 1) then
    Exit;
  if AIndex < FPlainLines.Count then
  begin
    Row := FCellLines[AIndex];
    Result := (Length(Row) > 0) and (ccaWrapped in Row[High(Row)].Attributes);
  end
  else
  begin
    GridRow := AIndex - FPlainLines.Count;
    Result := ccaWrapped in
      FActiveGrid.Grid[GridRow][FActiveGrid.Cols - 1].Attributes;
  end;
end;

// The first row of the line that row AIndex belongs to.
function TConsoleBuffer.LogicalStartLocked(AIndex: Integer): Integer;
begin
  Result := AIndex;
  while IsRowWrappedLocked(Result - 1) do
    Dec(Result);
end;

// The line starting at row AIndex with its wrapped rows joined; '' for a
// continuation row, so a scan over all rows sees every line once.
function TConsoleBuffer.LogicalLineLocked(AIndex: Integer): string;
var
  Row, Next: TConsoleRow;
  I, Len: Integer;
  Part: string;
begin
  if IsRowWrappedLocked(AIndex - 1) then
    Exit('');
  Result := '';
  while IsRowWrappedLocked(AIndex) do
  begin
    // Every cell counts here: blanks at the end of a wrapped row are text.
    Row := GetRowLocked(AIndex);
    Next := GetRowLocked(AIndex + 1);
    Len := Length(Row);
    // Except the one left empty because a wide character did not fit.
    if (Row[Len - 1].CharValue = ' ') and (Length(Next) > 0) and
       (ccaWide in Next[0].Attributes) then
      Dec(Len);
    SetLength(Part, Len);
    for I := 0 to Len - 1 do
      Part[I + 1] := Row[I].CharValue;
    Result := Result + Part;
    Inc(AIndex);
  end;
  Result := TrimRight(Result + GetLineLocked(AIndex));
end;

function TConsoleBuffer.GetLogicalLine(AIndex: Integer): string;
begin
  FLock.Enter;
  try
    Result := LogicalLineLocked(AIndex);
  finally
    FLock.Leave;
  end;
end;

function TConsoleBuffer.IsBlankLine(AIndex: Integer): Boolean;
begin
  if (AIndex < 0) or (AIndex >= LineCountLocked) then
    Exit(True);
  Result := TrimRight(GetLineLocked(AIndex)) = '';
end;

procedure TConsoleBuffer.TrimLocked(out ADeleted: Integer);
var
  Excess: Integer;
begin
  ADeleted := 0;
  Excess := FPlainLines.Count - FMaxLines;
  if Excess <= 0 then
    Exit;
  FPlainLines.DropHead(Excess);
  FCellLines.DropHead(Excess);
  ADeleted := Excess;
  if not FFollowTail then
    FScroll := Max(0, FScroll - Excess);
  FInputLineStart := Max(0, FInputLineStart - Excess);
end;

procedure TConsoleBuffer.EnsureCurrentLineLocked;
begin
  // Grid mode owns "the current line" itself (the grid's own cursor row);
  // FPlainLines legitimately starts and can stay empty until the first row
  // scrolls off the grid's top (see EnableGridModeLocked / ArchiveRowLocked).
  // Every other caller of this method is itself legacy-only (only reached
  // from the FGridEnabled=False branch of its own call site), except
  // AppendOutputEx's unconditional call right after grid activation --
  // without this guard that call immediately re-adds the single blank
  // placeholder EnableGridModeLocked had just stripped out.
  if FGridEnabled then
    Exit;
  if FPlainLines.Count = 0 then
  begin
    FPlainLines.Add('');
    FCellLines.Add(nil);
  end;
end;

procedure TConsoleBuffer.StartNewLineLocked;
var
  N: Integer;
begin
  EnsureCurrentLineLocked;
  N := FPlainLines.Count;
  FPlainLines[N - 1] := TrimRight(FPlainLines[N - 1]);

  if (N >= 2) and IsBlankLine(N - 1) and IsBlankLine(N - 2) then
  begin
    // Collapsing into the existing blank line still means "start fresh at
    // column 0" - that line is blank by definition. Skipping this left
    // FCursorCol stale at whatever it held before the call, so the next
    // character wrote mid-string (silently overwriting real content - e.g.
    // corrupting a freshly-printed prompt) instead of appending.
    FCursorCol := 0;
    FPendingEraseToEOL := False;
    Exit;
  end;

  FPlainLines.Add('');
  FCellLines.Add(nil);
  FCursorCol := 0;
  FPendingEraseToEOL := False;
end;

procedure TConsoleBuffer.EraseCurrentLineLocked;
var
  N: Integer;
begin
  EnsureCurrentLineLocked;
  N := FPlainLines.Count - 1;
  FPlainLines[N] := '';
  FCellLines[N] := nil;
  FCursorCol := 0;
end;

procedure TConsoleBuffer.ClearContentLocked;
begin
  FPlainLines.Clear;
  FCellLines.Clear;
  FPlainLines.Add('');
  FCellLines.Add(nil);
  FScroll := 0;
  FFollowTail := True;
  FPendingCR := False;
  FPendingEraseToEOL := False;
  FCursorCol := 0;
  FInputLineStart := 0;
  FPendingLocalBackspace := False;
  FSuppressingBackspaceEcho := False;
  FAnsiParser.Reset;
end;

procedure TConsoleBuffer.ClearAllLinesLocked;
begin
  ClearContentLocked;
  FGridEnabled := False;
  FreeAndNil(FActiveGrid);
end;

procedure TConsoleBuffer.EraseDisplayLocked(AEdMode: Integer);
begin
  if FGridEnabled then
  begin
    ClearContentLocked;
    // ClearContentLocked leaves its usual single blank placeholder line in
    // FPlainLines (needed for legacy mode's "always >= 1 entry" invariant),
    // but grid mode's own invariant allows an empty archive -- drop it, or
    // every ESC[2J leaves a phantom blank archive line permanently ahead of
    // the freshly-cleared grid (same issue EnableGridModeLocked avoids on
    // first activation, just guaranteed-blank here so no IsBlankLine check
    // is needed).
    FPlainLines.Clear;
    FCellLines.Clear;
    FActiveGrid.Alloc(FActiveGrid.Cols, FActiveGrid.Rows, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
    // FGridEnabled stays True: the session continues with a blank screen
    // instead of dropping back to legacy mode on every routine ESC[2J.
  end
  else
    ClearAllLinesLocked;
end;

procedure TConsoleBuffer.EnableGridModeLocked(ACols, ARows: Integer);
begin
  FActiveGrid := TPrimaryScreenGrid.Create;
  FActiveGrid.OnArchiveRow := ArchiveRowLocked;
  FActiveGrid.Alloc(ACols, ARows, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
  FGridEnabled := True;
  // Discard the single untouched placeholder line from Create/
  // ClearContentLocked -- otherwise every grid-mode session starts with one
  // permanent phantom blank archive line ahead of any real output.
  if (FPlainLines.Count = 1) and IsBlankLine(0) then
  begin
    FPlainLines.Clear;
    FCellLines.Clear;
  end;
end;

procedure TConsoleBuffer.ArchiveRowLocked(const ARow: TTerminalRow);
var
  I: Integer;
  Row: TConsoleRow;
begin
  SetLength(Row, Length(ARow));
  for I := 0 to High(ARow) do
    Row[I] := ARow[I];
  FPlainLines.Add(GridRowToString(ARow));
  FCellLines.Add(Row);
end;

procedure TConsoleBuffer.PutCharLocked(AChar: Char; AFg, ABg: TAlphaColor; AAttrs: TCharCellAttributes);
begin
  if FGridEnabled then
    FActiveGrid.PutCell(AChar, AFg, ABg, AAttrs)
  else if CharDisplayWidth(AChar) = 2 then
  begin
    PutCellAtCursorLocked(AChar, AFg, ABg, AAttrs + [ccaWide]);
    PutCellAtCursorLocked(' ', AFg, ABg, AAttrs + [ccaWideTail]);
  end
  else
    PutCellAtCursorLocked(AChar, AFg, ABg, AAttrs);
end;

procedure TConsoleBuffer.TabLocked(AFg, ABg: TAlphaColor; AAttrs: TCharCellAttributes);
const
  cTabWidth = 8;
var
  Target, Count, I: Integer;
begin
  if FGridEnabled then
  begin
    // Mirrors PutTabAtCursorLocked's own tab-stop math, against the grid's
    // real cursor column; looping PutCell (rather than jumping the cursor
    // directly) reuses its normal auto-wrap/scroll handling for free.
    Target := ((FActiveGrid.CursorCol div cTabWidth) + 1) * cTabWidth;
    Count := Target - FActiveGrid.CursorCol;
    if Count <= 0 then
      Count := 1;
    for I := 1 to Count do
      FActiveGrid.PutCell(' ', AFg, ABg, AAttrs);
  end
  else
    PutTabAtCursorLocked(AFg, ABg, AAttrs);
end;

procedure TConsoleBuffer.NewLineLocked2(AFg, ABg: TAlphaColor);
begin
  if FGridEnabled then
    FActiveGrid.NewLine(AFg, ABg)
  else
    StartNewLineLocked;
end;

procedure TConsoleBuffer.CarriageReturnLocked;
begin
  if FGridEnabled then
    FActiveGrid.CarriageReturn
  else
  begin
    FCursorCol := 0;
    FPendingCR := True;
    FPendingEraseToEOL := False;
  end;
end;

procedure TConsoleBuffer.BackspaceEraseLocked(AIsLocalInput: Boolean);
var
  GuardCol, RowIdx: Integer;
begin
  if FGridEnabled then
  begin
    if AIsLocalInput then
    begin
      RowIdx := FPlainLines.Count + FActiveGrid.CursorRow;
      GuardCol := FindPromptProtectedEnd(GetLineLocked(RowIdx));
      FActiveGrid.DeleteCharBeforeCursor(GuardCol, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
    end
    else
      FActiveGrid.Backspace;
  end
  else
    DeleteCharBeforeCursorLocked;
end;

procedure TConsoleBuffer.EraseLineLocked(AElMode: Integer; AFg, ABg: TAlphaColor);
begin
  if FGridEnabled then
    FActiveGrid.EraseLine(AElMode, AFg, ABg)
  else
    EraseFromCursorLocked(AElMode);
end;

procedure TConsoleBuffer.EraseCharsLocked(ACount: Integer; AFg, ABg: TAlphaColor);
var
  N, I: Integer;
  Row: TConsoleRow;
  LineStr: string;
begin
  if FGridEnabled then
  begin
    FActiveGrid.EraseChars(ACount, AFg, ABg);
    Exit;
  end;
  EnsureCurrentLineLocked;
  N := FPlainLines.Count - 1;
  LineStr := FPlainLines[N];
  if FCursorCol + ACount >= Length(LineStr) then
  begin
    // Blanking through the end of the line is the same as erasing to it.
    EraseFromCursorLocked(0);
    Exit;
  end;
  Row := FCellLines[N];
  for I := FCursorCol + 1 to FCursorCol + ACount do
    LineStr[I] := ' ';
  FPlainLines[N] := LineStr;
  for I := FCursorCol to Min(FCursorCol + ACount, Length(Row)) - 1 do
    Row[I].CharValue := ' ';
  FCellLines[N] := Row;
end;

procedure TConsoleBuffer.CursorPosLocked(ARow, ACol: Integer);
begin
  if FGridEnabled then
    FActiveGrid.MoveAbs(ARow, ACol);
  // else: no-op, matches today's outside-alt-screen behavior (legacy has no
  // row-cursor to address).
end;

procedure TConsoleBuffer.MoveRelLocked(ADir: Char; ACount: Integer);
begin
  if FGridEnabled then
    FActiveGrid.MoveRel(ADir, ACount);
  // else: no-op, matches CursorPosLocked's outside-alt-screen behavior.
end;

procedure TConsoleBuffer.TruncateLineToCursorLocked;
var
  N: Integer;
  Row: TConsoleRow;
  LineStr: string;
begin
  EnsureCurrentLineLocked;
  N := FPlainLines.Count - 1;
  LineStr := FPlainLines[N];
  if FCursorCol < Length(LineStr) then
  begin
    LineStr := Copy(LineStr, 1, FCursorCol);
    FPlainLines[N] := LineStr;
    Row := FCellLines[N];
    if FCursorCol < Length(Row) then
    begin
      SetLength(Row, FCursorCol);
      FCellLines[N] := Row;
    end;
  end;
end;

procedure TConsoleBuffer.PutCellAtCursorLocked(AChar: Char; AFg, ABg: TAlphaColor;
  AAttrs: TCharCellAttributes);
var
  N, Len: Integer;
  Row: TConsoleRow;
  Cell: TCharCell;
  LineStr: string;
begin
  EnsureCurrentLineLocked;
  N := FPlainLines.Count - 1;

  if FPendingEraseToEOL then
  begin
    TruncateLineToCursorLocked;
    FPendingEraseToEOL := False;
  end;

  LineStr := FPlainLines[N];
  Len := Length(LineStr);
  if FCursorCol > Len then
    FCursorCol := Len;

  if FCursorCol < Len then
  begin
    LineStr[FCursorCol + 1] := AChar;
    FPlainLines[N] := LineStr;
    Row := FCellLines[N];
    if FCursorCol < Length(Row) then
    begin
      Cell := Row[FCursorCol];
      Cell.CharValue := AChar;
      Cell.FgColor := AFg;
      Cell.BgColor := ABg;
      Cell.Attributes := AAttrs;
      Row[FCursorCol] := Cell;
      FCellLines[N] := Row;
    end;
  end
  else
  begin
    Len := Length(LineStr);
    SetLength(LineStr, Len + 1);
    LineStr[Len + 1] := AChar;
    FPlainLines[N] := LineStr;
    Row := FCellLines[N];
    Len := Length(Row);
    SetLength(Row, Len + 1);
    Cell.CharValue := AChar;
    Cell.FgColor := AFg;
    Cell.BgColor := ABg;
    Cell.Attributes := AAttrs;
    Row[Len] := Cell;
    FCellLines[N] := Row;
  end;
  Inc(FCursorCol);
end;

procedure TConsoleBuffer.PutTabAtCursorLocked(AFg, ABg: TAlphaColor;
  AAttrs: TCharCellAttributes);
const
  cTabWidth = 8;
var
  Target, Count, I: Integer;
begin
  // Advance to the next 8-cell tab stop with space-filled cells so aligned
  // output (dir, ls -la, source code) renders correctly. Treats the cursor
  // column modulo the tab width, matching the conventional terminal behaviour.
  Target := ((FCursorCol div cTabWidth) + 1) * cTabWidth;
  Count := Target - FCursorCol;
  if Count <= 0 then
    Count := 1;            // defensive: always advance at least one cell
  for I := 1 to Count do
    PutCellAtCursorLocked(' ', AFg, ABg, AAttrs);
end;

procedure TConsoleBuffer.DeleteCharBeforeCursorLocked;
var
  N, Len, PromptEnd: Integer;
  Row: TConsoleRow;
  LineStr: string;
begin
  EnsureCurrentLineLocked;
  N := FPlainLines.Count - 1;
  LineStr := FPlainLines[N];
  Len := Length(LineStr);
  if FCursorCol > Len then
    FCursorCol := Len;
  if FCursorCol <= 0 then
    Exit;

  PromptEnd := FindPromptProtectedEnd(LineStr);
  // PromptEnd is 1-based (index of the last prompt char: '>' / '$' / '#');
  // FCursorCol is 0-based and points one past the last typed char. When the
  // cursor sits right at the prompt boundary (FCursorCol = PromptEnd) there is
  // no input to delete, so block; once the user has typed past it the cursor
  // is strictly greater and deletion proceeds. Verified: for "C:\>" the prompt
  // edge is 4, the first typed char lives at FCursorCol=5, and BS is allowed.
  if (PromptEnd > 0) and (FCursorCol <= PromptEnd) then
    Exit;

  Delete(LineStr, FCursorCol, 1);
  FPlainLines[N] := LineStr;
  Row := FCellLines[N];
  Len := Length(Row);
  if (FCursorCol > 0) and (FCursorCol <= Len) then
  begin
    Delete(Row, FCursorCol - 1, 1);
    FCellLines[N] := Row;
  end;
  Dec(FCursorCol);
end;

procedure TConsoleBuffer.EraseFromCursorLocked(AElMode: Integer);
var
  N, Len: Integer;
  Row: TConsoleRow;
  LineStr: string;
begin
  EnsureCurrentLineLocked;
  N := FPlainLines.Count - 1;
  LineStr := FPlainLines[N];
  Len := Length(LineStr);
  if FCursorCol > Len then
    FCursorCol := Len;

  case AElMode of
    1:
      begin
        if FCursorCol > 0 then
        begin
          LineStr := Copy(LineStr, FCursorCol + 1, MaxInt);
          FPlainLines[N] := LineStr;
          Row := FCellLines[N];
          if FCursorCol <= Length(Row) then
          begin
            Delete(Row, 0, FCursorCol);
            FCellLines[N] := Row;
          end;
          FCursorCol := 0;
        end;
      end;
    2:
      EraseCurrentLineLocked;
  else
    if FCursorCol = 0 then
      FPendingEraseToEOL := True
    else if FCursorCol < Len then
    begin
      LineStr := Copy(LineStr, 1, FCursorCol);
      FPlainLines[N] := LineStr;
      Row := FCellLines[N];
      if FCursorCol < Length(Row) then
      begin
        SetLength(Row, FCursorCol);
        FCellLines[N] := Row;
      end;
    end;
  end;
end;

procedure TConsoleBuffer.Clear;
begin
  FLock.Enter;
  try
    ClearAllLinesLocked;
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.CommitInputLine;
begin
  FLock.Enter;
  try
    NewLineLocked2(FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
    if FGridEnabled then
      // NewLineLocked2's grid branch is a pure LF (row-advance only, no
      // implicit column reset -- matching real terminal LF semantics, which
      // the ANSI-parser's own separate CR callback relies on for real \r\n
      // PTY bytes). CommitInputLine isn't part of that parser pipeline --
      // it's called directly after Enter -- so unlike a real \r\n it has no
      // paired CR event, and must apply one itself to match legacy's
      // StartNewLineLocked, which always starts a fresh line at column 0.
      FActiveGrid.CarriageReturn;
    // Everything at or above the fresh line is now submitted history;
    // GetInputAfterPrompt must never scan back past it looking for "pending"
    // input (see FInputLineStart). Logical indices survive archiving
    // unchanged (an archived row's own index shrinks by exactly the amount
    // FPlainLines.Count grows), so this stays valid even after later scrolls.
    FInputLineStart := LineCountLocked - 1;
    FFollowTail := True;
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.AppendCommand(const APrompt: string);
var
  Deleted: Integer;
  I: Integer;
  PromptFg, PromptBg: TAlphaColor;
begin
  FLock.Enter;
  try
    FPendingCR := False;
    EnsureCurrentLineLocked;
    if not IsBlankLine(FPlainLines.Count - 1) then
      StartNewLineLocked;

    PromptFg := TAlphaColor($FFF0F000); // Yellow prompt
    PromptBg := TAlphaColor($FF000000);
    EraseCurrentLineLocked;
    for I := 1 to Length(APrompt) do
      PutCellAtCursorLocked(APrompt[I], PromptFg, PromptBg, [ccaBold]);

    StartNewLineLocked;
    TrimLocked(Deleted);
    FFollowTail := True;
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.AppendStatus(const AText: string);
var
  Deleted: Integer;
  I: Integer;
  StatusFg, StatusBg: TAlphaColor;
begin
  FLock.Enter;
  try
    FPendingCR := False;
    StatusFg := TAlphaColor($FF00FFFF); // Cyan status
    StatusBg := TAlphaColor($FF000000);

    if FGridEnabled then
    begin
      // Grid mode has no single "current open line" the way the legacy
      // scrollback does -- check the grid's real cursor row/col instead of
      // blindly assuming the buffer's bottom line, which need not be where
      // the cursor is (e.g. after a mid-screen CUP redraw). This
      // matters here specifically because status messages (process exit,
      // interrupt, cwd-sync failure) can land mid-session, while a real PTY
      // session -- and therefore grid mode -- is active.
      if (FActiveGrid.CursorCol > 0) or
         not IsBlankLine(FPlainLines.Count + FActiveGrid.CursorRow) then
        NewLineLocked2(FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
      FActiveGrid.CarriageReturn;
      for I := 1 to Length(AText) do
        PutCharLocked(AText[I], StatusFg, StatusBg, []);
      NewLineLocked2(StatusFg, StatusBg);
      FActiveGrid.CarriageReturn; // see CommitInputLine: NewLineLocked2 alone doesn't reset column
    end
    else
    begin
      EnsureCurrentLineLocked;
      if not IsBlankLine(FPlainLines.Count - 1) then
        StartNewLineLocked;
      EraseCurrentLineLocked;
      for I := 1 to Length(AText) do
        PutCellAtCursorLocked(AText[I], StatusFg, StatusBg, []);
      StartNewLineLocked;
    end;

    TrimLocked(Deleted);
    FFollowTail := True;
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.AppendOutput(const AText: string);
begin
  AppendOutputEx(AText, 0, 0);
end;

function TConsoleBuffer.AppendLocalInput(const AText: string): Integer;
begin
  Result := AppendOutputEx(AText, 0, 0, True);
end;

procedure TConsoleBuffer.NotePendingLocalBackspace;
begin
  FLock.Enter;
  try
    FPendingLocalBackspace := True;
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.ResizeAltScreen(ACols, ARows: Integer);
begin
  FLock.Enter;
  try
    if FAltActive then
      FAltGrid.Reflow(ACols, ARows);
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.ResizePrimaryScreen(ACols, ARows: Integer);
begin
  FLock.Enter;
  try
    if FGridEnabled then
      FActiveGrid.Reflow(ACols, ARows, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.SyncGridSizeLocked(ACols, ARows: Integer);
begin
  if (ACols <= 0) or (ARows <= 0) then
    Exit;
  // Grid mode latches on the first call that carries real PTY geometry and
  // stays on until a full Clear (see EnableGridModeLocked).
  if not FGridEnabled then
    EnableGridModeLocked(ACols, ARows)
  else if (ACols <> FActiveGrid.Cols) or (ARows <> FActiveGrid.Rows) then
    // Output arrives on the reader thread while ResizePrimaryScreen runs on
    // the UI thread. A chunk drawn for the new size can get here first; with
    // the grid still at the previous width a prompt would wrap mid-string.
    // Reflowing to the size the chunk claims keeps the grid in sync whichever
    // thread wins.
    FActiveGrid.Reflow(ACols, ARows, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
end;

{ Starts a new line when PTY output would otherwise be glued onto a finished
  prompt line. Only the cursorless plain buffer needs this guess: grid mode
  follows the stream's own CR/LF/CUP, and local echo extends the line being
  typed. }
procedure TConsoleBuffer.BreakLineBeforeChunkLocked(const AChunk: string;
  AIsLocalInput: Boolean);
var
  CurrLine: string;
  Breaks: TPlainChunkBreaks;
begin
  if FPlainLines.Count = 0 then
    Exit;
  CurrLine := TrimRight(FPlainLines[FPlainLines.Count - 1]);
  Breaks := ClassifyPlainChunkLineBreaks(CurrLine, AChunk, FGridEnabled,
    AIsLocalInput);
  if pcbGluedPrompt in Breaks then
    StartNewLineLocked;
  if pcbOutputAfterInput in Breaks then
    StartNewLineLocked;
end;

procedure TConsoleBuffer.ParsedCellLocked(AChar: Char; AFg, ABg: TAlphaColor;
  AAttrs: TCharCellAttributes);
begin
  if FAltActive then
  begin
    FAltGrid.PutCell(AChar, AFg, ABg, AAttrs);
    Exit;
  end;
  if FSuppressingBackspaceEcho then
    Exit;
  FPendingCR := False;
  if AChar = #9 then
    // Expand tabs to the next 8-cell stop; a literal #9 cell renders as a
    // blank and collapses all column-aligned output (dir, ls -la, source).
    TabLocked(AFg, ABg, AAttrs)
  else
    PutCharLocked(AChar, AFg, ABg, AAttrs);
end;

procedure TConsoleBuffer.ParsedAsciiRunLocked(const AText: string; AStart, ALen: Integer;
  AFg, ABg: TAlphaColor; AAttrs: TCharCellAttributes);
var
  I: Integer;
begin
  if FGridEnabled and not FAltActive and not FSuppressingBackspaceEcho then
  begin
    FPendingCR := False;
    FActiveGrid.PutAsciiRun(AText, AStart, ALen, AFg, ABg, AAttrs);
    Exit;
  end;
  if FAltActive then
  begin
    FAltGrid.PutAsciiRun(AText, AStart, ALen, AFg, ABg, AAttrs);
    Exit;
  end;
  if FSuppressingBackspaceEcho then
    Exit;
  for I := AStart to AStart + ALen - 1 do
    ParsedCellLocked(AText[I], AFg, ABg, AAttrs);
end;

procedure TConsoleBuffer.ParsedNewLineLocked;
begin
  if FAltActive then
  begin
    FAltGrid.NewLine(FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
    Exit;
  end;
  // A newline never occurs inside an erase echo: if the show-cursor that ends
  // the echo did not arrive, stop suppressing rather than swallow later output.
  FSuppressingBackspaceEcho := False;
  NewLineLocked2(FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
  FPendingCR := False;
end;

procedure TConsoleBuffer.ParsedCarriageReturnLocked;
begin
  if FAltActive then
    FAltGrid.CarriageReturn
  else if not FSuppressingBackspaceEcho then
    CarriageReturnLocked;
end;

procedure TConsoleBuffer.ParsedBackspaceLocked(AIsLocalInput: Boolean);
begin
  if FAltActive then
  begin
    FAltGrid.Backspace;
    Exit;
  end;
  if FSuppressingBackspaceEcho then
    Exit;
  FPendingCR := False;
  BackspaceEraseLocked(AIsLocalInput);
end;

procedure TConsoleBuffer.ParsedEraseLineLocked(AElMode: Integer);
begin
  if FAltActive then
  begin
    FAltGrid.EraseLine(AElMode, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
    Exit;
  end;
  if FSuppressingBackspaceEcho then
    Exit;
  FPendingCR := False;
  EraseLineLocked(AElMode, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
end;

procedure TConsoleBuffer.ParsedEraseDisplayLocked(AEdMode: Integer);
begin
  if FAltActive then
  begin
    FAltGrid.EraseDisplay(AEdMode, FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
    Exit;
  end;
  if FSuppressingBackspaceEcho then
    Exit;
  FPendingCR := False;
  // Outside the alternate screen ED is a full reset whatever its mode.
  EraseDisplayLocked(AEdMode);
end;

procedure TConsoleBuffer.ParsedCursorPosLocked(ARow, ACol: Integer);
begin
  if FAltActive then
  begin
    FAltGrid.MoveAbs(ARow, ACol);
    Exit;
  end;
  // cmd erases a char with CUP, spaces and CUP back. While that echo is being
  // swallowed it must not move the grid cursor either (see
  // NotePendingLocalBackspace).
  if FSuppressingBackspaceEcho then
    Exit;
  FPendingCR := False;
  CursorPosLocked(ARow, ACol);
end;

procedure TConsoleBuffer.ParsedCursorMoveLocked(ADir: Char; ACount: Integer);
begin
  if FAltActive then
  begin
    FAltGrid.MoveRel(ADir, ACount);
    Exit;
  end;
  FPendingCR := False;
  MoveRelLocked(ADir, ACount);
end;

procedure TConsoleBuffer.ParsedCursorSaveRestoreLocked(ASave: Boolean);
begin
  if not FAltActive then
    Exit;
  if ASave then
    FAltGrid.SaveCursor
  else
    FAltGrid.RestoreCursor;
end;

{ Modes 1049 and 47 enter and leave the same grid; 1049 gets no cursor
  save/restore of its own. }
procedure TConsoleBuffer.SetAltScreenLocked(ASet: Boolean; ACols, ARows: Integer);
begin
  if ASet and not FAltActive then
  begin
    // Without real geometry (the one-argument AppendOutput / AppendLocalInput
    // pass 0,0) there is nothing to allocate: stay on the primary screen.
    if (ACols > 0) and (ARows > 0) then
    begin
      FAltGrid.Alloc(ACols, ARows);
      FAltGrid.ClearAll(FAnsiParser.CurrentFg, FAnsiParser.CurrentBg);
      FAltActive := True;
    end;
  end
  else if (not ASet) and FAltActive then
  begin
    FAltActive := False;
    FAppCursorKeys := False;
  end;
end;

{ conhost brackets its CUP-based erase echo in hide/show-cursor (ESC[?25l ...
  ESC[?25h). For a backspace already applied locally that bracket marks the
  echo to swallow (see NotePendingLocalBackspace). }
procedure TConsoleBuffer.NoteCursorVisibilityLocked(AVisible: Boolean);
begin
  if (not AVisible) and FPendingLocalBackspace then
  begin
    FSuppressingBackspaceEcho := True;
    FPendingLocalBackspace := False;
  end
  else if AVisible and FSuppressingBackspaceEcho then
    FSuppressingBackspaceEcho := False;
end;

procedure TConsoleBuffer.ParsedSetModeLocked(AMode: Integer; ASet: Boolean;
  ACols, ARows: Integer);
begin
  case AMode of
    1:
      FAppCursorKeys := ASet;
    47, 1049:
      SetAltScreenLocked(ASet, ACols, ARows);
    1000, 1002, 1003:
      if ASet then
        FMouseTracking := AMode
      else if FMouseTracking = AMode then
        FMouseTracking := 0;
    1006:
      FMouseSgr := ASet;
    25:
      if not FAltActive then
        NoteCursorVisibilityLocked(ASet);
  end;
end;

function TConsoleBuffer.AppendOutputEx(const AText: string; ACols, ARows: Integer;
  AIsLocalInput: Boolean): Integer;
var
  Chunk: string;
begin
  Result := 0;
  if AText = '' then
    Exit;

  FLock.Enter;
  try
    SyncGridSizeLocked(ACols, ARows);

    // FixPromptNewlines rewrites the stream, inserting a CRLF where content
    // looks glued onto a prompt. Local echo is never an incoming prompt (a
    // pasted "D:\some\path" must stay on its line), and grid mode has to see
    // the real bytes: conhost follows a prompt with an OSC title sequence,
    // which would be taken for glued-on text and push the cursor a row down.
    // FPendingEraseToEOL is read here, before parsing clears it.
    if AIsLocalInput or FGridEnabled then
      Chunk := AText
    else
      Chunk := FixPromptNewlines(AText, FPendingEraseToEOL);

    EnsureCurrentLineLocked;
    BreakLineBeforeChunkLocked(Chunk, AIsLocalInput);

    FParseLocalInput := AIsLocalInput;
    FParseCols := ACols;
    FParseRows := ARows;
    FAnsiParser.ParseText(Chunk,
      ParsedCellLocked,
      ParsedNewLineLocked,
      ParsedCarriageReturnLocked,
      ParsedBackspaceCurrentLocked,
      ParsedEraseLineLocked,
      ParsedEraseDisplayLocked,
      ParsedCursorPosLocked,
      ParsedCursorMoveLocked,
      ParsedCursorSaveRestoreLocked,
      ParsedSetModeCurrentLocked);
    TrimLocked(Result);
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.ParsedBackspaceCurrentLocked;
begin
  ParsedBackspaceLocked(FParseLocalInput);
end;

procedure TConsoleBuffer.ParsedSetModeCurrentLocked(AMode: Integer; ASet: Boolean);
begin
  ParsedSetModeLocked(AMode, ASet, FParseCols, FParseRows);
end;

procedure TConsoleBuffer.GetScrollMetrics(AViewH: Integer; out ATotal, ATop: Integer);
begin
  FLock.Enter;
  try
    ATotal := LineCountLocked;
    if (ATotal > 0) and IsBlankLine(ATotal - 1) then
      Dec(ATotal);
    if AViewH < 1 then
      AViewH := 1;
    if FFollowTail then
      ATop := Max(ATotal - AViewH, 0)
    else
      ATop := EnsureRange(FScroll, 0, Max(ATotal - AViewH, 0));
  finally
    FLock.Leave;
  end;
end;

function TConsoleBuffer.GetVisibleLines(AViewH: Integer; out ATotal, ATop: Integer): TArray<string>;
var
  I, Count: Integer;
begin
  FLock.Enter;
  try
    ATotal := LineCountLocked;
    if (ATotal > 0) and IsBlankLine(ATotal - 1) then
      Dec(ATotal);
    if AViewH < 1 then
      AViewH := 1;
    if FFollowTail then
      ATop := Max(ATotal - AViewH, 0)
    else
      ATop := EnsureRange(FScroll, 0, Max(ATotal - AViewH, 0));
    Count := Min(AViewH, Max(ATotal - ATop, 0));
    SetLength(Result, Count);
    for I := 0 to Count - 1 do
      Result[I] := TrimRight(GetLineLocked(ATop + I));
  finally
    FLock.Leave;
  end;
end;

function TConsoleBuffer.GetVisibleRows(AViewH: Integer; out ATotal, ATop: Integer): TArray<TConsoleRow>;
var
  I, Count: Integer;
begin
  FLock.Enter;
  try
    ATotal := LineCountLocked;
    if (ATotal > 0) and IsBlankLine(ATotal - 1) then
      Dec(ATotal);
    if AViewH < 1 then
      AViewH := 1;
    if FFollowTail then
      ATop := Max(ATotal - AViewH, 0)
    else
      ATop := EnsureRange(FScroll, 0, Max(ATotal - AViewH, 0));
    Count := Min(AViewH, Max(ATotal - ATop, 0));
    SetLength(Result, Count);
    for I := 0 to Count - 1 do
      Result[I] := GetRowLocked(ATop + I);
  finally
    FLock.Leave;
  end;
end;

function TConsoleBuffer.LineCount: Integer;
begin
  FLock.Enter;
  try
    Result := LineCountLocked;
  finally
    FLock.Leave;
  end;
end;

function TConsoleBuffer.GetLine(AIndex: Integer): string;
begin
  FLock.Enter;
  try
    Result := GetLineLocked(AIndex);
  finally
    FLock.Leave;
  end;
end;

function TConsoleBuffer.GetRow(AIndex: Integer): TConsoleRow;
begin
  FLock.Enter;
  try
    Result := GetRowLocked(AIndex);
  finally
    FLock.Leave;
  end;
end;

function TConsoleBuffer.GetPromptCols(ALineIndex: Integer): Integer;
begin
  Result := FindPromptProtectedEnd(GetLine(ALineIndex));
end;

function TConsoleBuffer.GetInputCursor(out ALineIndex, ACol: Integer): Boolean;
begin
  Result := False;
  ALineIndex := 0;
  ACol := 0;
  FLock.Enter;
  try
    if LineCountLocked = 0 then
      Exit;
    if FGridEnabled then
    begin
      ALineIndex := FPlainLines.Count + FActiveGrid.CursorRow;
      ACol := FActiveGrid.CursorCol;
    end
    else
    begin
      ALineIndex := FPlainLines.Count - 1;
      ACol := FCursorCol;
    end;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

function TConsoleBuffer.GetInputAfterPrompt(AIndex: Integer): string;
var
  I, PromptEnd, LineIdx, PrevIdx, Total, ScanFloor: Integer;
  Line, Prev: string;
begin
  Result := '';
  FLock.Enter;
  try
    Total := LineCountLocked;
    // With a screen grid the input line is the cursor row; blank rows may
    // follow it. Output further up must not be read as typed input, so the
    // upward scan covers only the line holding the cursor and the one above it.
    ScanFloor := 0;
    if FGridEnabled then
      ScanFloor := LogicalStartLocked(
        FPlainLines.Count + FActiveGrid.CursorRow - cInputScanRows);
    if AIndex < 0 then
      LineIdx := Total - 1
    else
      LineIdx := AIndex;
    if (LineIdx < 0) or (LineIdx >= Total) then
      Exit;

    // Text typed on the same line as the prompt (D:\path>dir).
    LineIdx := LogicalStartLocked(LineIdx);
    Line := LogicalLineLocked(LineIdx);
    PromptEnd := FindPromptProtectedEnd(Line);
    if PromptEnd > 0 then
    begin
      Result := Copy(Line, PromptEnd + 1, MaxInt);
      if Trim(Result) <> '' then
        Exit;
    end;

    // Local echo on the line after a bare prompt (shell emitted "D:\path>" + CRLF).
    if (LineIdx >= 1) and (LineIdx - 1 >= FInputLineStart) then
    begin
      PrevIdx := LogicalStartLocked(LineIdx - 1);
      Prev := LogicalLineLocked(PrevIdx);
      PromptEnd := FindPromptProtectedEnd(Prev);
      // A line that is itself a prompt is the next prompt, not echoed input.
      if (PromptEnd > 0) and (Trim(Copy(Prev, PromptEnd + 1, MaxInt)) = '') and
         (FindPromptProtectedEnd(Line) = 0) then
      begin
        Result := Line;
        Exit;
      end;
    end;

    // Scan upward for any in-progress input after a prompt - never past the
    // last CommitInputLine boundary. Lines before it are submitted history;
    // an old "PS ...> ls" still sitting in scrollback must never be mistaken
    // for input the user is currently typing (see FInputLineStart).
    if AIndex < 0 then
      for I := Total - 1 downto Max(Max(0, FInputLineStart), ScanFloor) do
      begin
        if IsRowWrappedLocked(I - 1) then
          Continue;
        Line := LogicalLineLocked(I);
        PromptEnd := FindPromptProtectedEnd(Line);
        if PromptEnd > 0 then
        begin
          Result := Copy(Line, PromptEnd + 1, MaxInt);
          if Trim(Result) <> '' then
            Exit;
        end;
        if (I >= 1) then
        begin
          Prev := LogicalLineLocked(LogicalStartLocked(I - 1));
          PromptEnd := FindPromptProtectedEnd(Prev);
          if (PromptEnd > 0) and (Trim(Copy(Prev, PromptEnd + 1, MaxInt)) = '') and
             (Trim(Line) <> '') and (FindPromptProtectedEnd(Line) = 0) then
          begin
            Result := Line;
            Exit;
          end;
        end;
      end;
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.ScrollBy(ADelta, AViewH: Integer);
var
  Total, Top: Integer;
begin
  if ADelta = 0 then
    Exit;
  FLock.Enter;
  try
    GetScrollMetrics(AViewH, Total, Top);
    Top := EnsureRange(Top + ADelta, 0, Max(Total - AViewH, 0));
    FScroll := Top;
    FFollowTail := (Top >= Max(Total - AViewH, 0));
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.ScrollTo(ATop, AViewH: Integer);
var
  Total, DummyTop: Integer;
begin
  FLock.Enter;
  try
    GetScrollMetrics(AViewH, Total, DummyTop);
    FScroll := EnsureRange(ATop, 0, Max(Total - AViewH, 0));
    FFollowTail := (FScroll >= Max(Total - AViewH, 0));
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.ScrollToStart;
begin
  FLock.Enter;
  try
    FScroll := 0;
    FFollowTail := False;
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.DetachTail(AViewH: Integer);
var
  Total, Top: Integer;
begin
  FLock.Enter;
  try
    if FFollowTail then
    begin
      GetScrollMetrics(AViewH, Total, Top);
      FScroll := Top;
      FFollowTail := False;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TConsoleBuffer.ScrollToEnd;
begin
  FLock.Enter;
  try
    FFollowTail := True;
  finally
    FLock.Leave;
  end;
end;

end.

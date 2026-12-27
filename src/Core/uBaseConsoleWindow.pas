unit uBaseConsoleWindow;

{ Base class for all console/terminal windows (TConsoleWindow, TTerminalWorkspaceWindow).
  Holds the shared PTY session, scroll-back buffer, text selection, mouse handling,
  scrollbar drawing, and clipboard utilities so neither subclass duplicates them.
  Subclasses override:
    DrawContent  - window-specific chrome (frame, status bar, hints)
    HandleInput  - keyboard dispatch (raw PTY vs. scroll-only vs. host shortcuts)
    SyncTitle    - title format specific to window type }

interface

uses
  System.SysUtils, System.Classes, System.UITypes, System.Math, System.Rtti,
  uClipboardService,
  uPlatformInfo,
  uTerminalTypes, uThemeTypes, uThemeDrawing, uTerminalWindow, uConsoleBuffer, uConPty,
  uVfsTypes, uShellProfiles, uShellProfileOptions, uTerminalKeys, uDialogTypes, uDialogBuilders, uDialogHost,
  uInputLine, uKeyChord, uConsoleSettings, uTermInput, uCoreTimer;

type
  TConsoleCommandEvent = reference to procedure(const ACommand: string);
  TConsoleGetHistoryEvent = reference to function: TArray<string>;

const
  /// <summary>Colors of the output-search matches (the current match is drawn as a selection).</summary>
  cFindFg = TAlphaColor($FF000000);
  cFindBg = TAlphaColor($FFD7A32A);

type

  TBaseConsoleWindow = class(TTerminalWindow)
  private
    FWorkingDir:        string;
    FLastNotifyTick:    UInt64;
    FNotifyDirty:       Boolean;
    FNotifyFlushQueued: Boolean;
    FNotifyTimer:       TCoreTimer;
    FNotifyGen:         Integer;
    FPendingClose:      Boolean;
    FOnCloseRequest:    TNotifyEvent;
    FOnContentChanged:  TNotifyEvent;
    FOnCommandExecuted: TConsoleCommandEvent;
    FOnGetCmdHistory:   TConsoleGetHistoryEvent;
    FOnRemoveCmdHistory: TConsoleCommandEvent;
    FOnClearCmdHistory: TProc;
    FCmdHistItems:      TArray<string>;
    /// <summary>Unfiltered Alt+F8 command history, captured when the dialog
    /// opens; FCmdHistItems is re-derived from this as FCmdHistFilter grows.</summary>
    FCmdHistAllItems:   TArray<string>;
    /// <summary>Reverse-search substring typed into the open Alt+F8 dialog;
    /// '' = unfiltered.</summary>
    FCmdHistFilter:     string;
    /// <summary>True while the Alt+F8 command history dialog (specifically)
    /// is the one open in FDialog - distinguishes it from e.g. the
    /// TTerminalWorkspaceWindow close-confirm dialog, which also uses FDialog.</summary>
    FCmdHistDialogOpen: Boolean;
    /// <summary>Multi-line text waiting for the paste confirmation.</summary>
    FPendingPaste: string;
    /// <summary>Text of the output search (Ctrl+Shift+F) and its lower-case form; '' = no search.</summary>
    FFindText: string;
    FFindLower: string;
    /// <summary>Own Up/Down command recall at a cmd prompt: position in the shared
    /// history (newest first; -1 = the line being typed), that line as it was typed,
    /// and the text now on the input line.</summary>
    FNavIndex: Integer;
    FNavDraft: string;
    FNavLine: string;
    FNavSending: Boolean;
    procedure FindDialogCommand(const AControlId, AValuesJson: string);
    procedure PasteConfirmCommand(const AControlId, AValuesJson: string);
    procedure WritePasteText(const AText: string);
    procedure CmdHistoryDialogCommand(const AControlId, AValuesJson: string);
    procedure RefreshCmdHistoryDialog(ASelected: Integer);
    { Private helpers. }
    procedure DialogChanged(Sender: TObject);
    procedure NotifyTimerTick(Sender: TObject);
    procedure ClampPos(var ARow, ACol: Integer);
  protected
    FHistory:       TConsoleBuffer;
    FPty:           IPtySession;
    FDialog:        TDialogHost;
    { Subclass-accessible state. }
    FAlive:         Boolean;
    FLife:          ILifeFlag;
    FRunning:       Boolean;
    FProfileId:     string;
    FCallbackGen:   Integer;
    FSelFromLiveTail: Boolean;
    /// <summary>Last answer of ConsoleProgramRunning and the tick it was taken;
    /// asking the system for the process list on every key would be slow.</summary>
    FConsoleChild:  Boolean;
    FConsoleChildTick: UInt64;
    FHasChild:      Boolean;
    FHasChildTick:  UInt64;
    /// <summary>Report base code of the button whose press went to the program
    /// (-1 = none) and the cell of the last report, so the release and the
    /// drag follow the press and a motion report is sent once per cell.</summary>
    FReportedButton: Integer;
    FReportedCol:   Integer;
    FReportedRow:   Integer;
    FCursorRow:     Integer;
    FCursorCol:     Integer;
    FCursorVisible: Boolean;
    FSelAnchorRow:  Integer;
    FSelAnchorCol:  Integer;
    FMouseSelecting: Boolean;
    FClicks: TMouseClickCounter; // double = word, triple = line
    { Selection trim helper - protected so AppendOutput overrides can call it. }
    procedure AdjustSelectionForTrim(ADeleted: Integer);
    { Lifecycle. }
    procedure DoClose; virtual;

    { PTY / output. }
    procedure NotifyHost; virtual;
    procedure NotifyHostThrottled;
    procedure AppendOutput(const AText: string); virtual;
    /// <summary>Local keyboard/paste echo - see TConsoleBuffer.AppendLocalInput.</summary>
    procedure AppendLocalInput(const AText: string); virtual;
    procedure ProcessExited(AExitCode: Cardinal); virtual; abstract;
    procedure SyncTitle; virtual; abstract;

    { PTY sizing - called on resize and after start. }
    function  ViewHeight: Integer; virtual; abstract;
    function  TextWidth:  Integer; virtual; abstract;
    function  PtyCols: Word;
    function  PtyRows: Word;
    procedure SyncPtySize;

    { Alternate screen: TUI apps like vim/htop draw via a fixed
      cursor-addressable grid instead of scrollback; DrawContent/HandleInput
      in each subclass branch on this. }
    function AltScreenActive: Boolean;
    /// <summary>Esc belongs to the program in the PTY rather than to the
    /// window: a full-screen app is up or the shell has a running child
    /// process. At a bare shell prompt it is False.</summary>
    function EscGoesToProgram: Boolean;
    /// <summary>The shell has a running child that is a console program (not a
    /// GUI one it merely launched). Re-read at most every 250 ms.</summary>
    function ConsoleProgramRunning: Boolean;
    /// <summary>What Enter sends. A program that owns the keyboard (Far, vim)
    /// reads the LF of a CR+LF pair as a second key (Shift+Enter in Far), so
    /// while one is up a lone CR goes out instead of the profile's line end.</summary>
    function EnterSeq: string;
    /// <summary>KeysToProgram, and AKey is not one of those exit keys.</summary>
    function ProgramOwnsKey(AKey: Word; AKeyChar: Char; AShift: TShiftState): Boolean;
    /// <summary>Arrow/Home/End sequence for AFinal: ESC O x when the program
    /// set DECCKM, otherwise ESC [ x.</summary>
    function CursorKeySeq(AFinal: Char): string;
    /// <summary>While alt-screen is active, forward arrows/PgUp/PgDn/Home/
    /// End/Delete to the PTY instead of scrolling local history. Returns
    /// True (and consumes AKey) only when it forwarded a key.</summary>
    function HandleAltScreenNav(var AKey: Word; AShift: TShiftState): Boolean;
    /// <summary>Sends a key that has an xterm sequence (F-keys, Alt/Ctrl
    /// combinations, modified arrows) to the program when KeysToProgram.</summary>
    function HandleProgramKey(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    /// <summary>Arrow keys and Delete go to the shell while the view is at the
    /// live bottom of the output, so its line editing and command history
    /// work; False when scrolled back or in a full-screen app.</summary>
    function HandleShellNav(var AKey: Word; AShift: TShiftState): Boolean;
    /// <summary>Up/Down at a cmd prompt recall the commands of the shared history
    /// (Alt+F8) and Down past the newest brings back the line that was being
    /// typed, which cmd.exe's own recall does not. Other shells keep their own.</summary>
    function HandleOwnHistoryNav(var AKey: Word; AShift: TShiftState): Boolean;
    /// <summary>Replaces the text of the input line by AText (End, Backspace per
    /// character, then the text).</summary>
    procedure ReplaceInputLine(const AText: string);
    /// <summary>Blit the alt-screen grid directly into Buffer (no scroll
    /// windowing). Shared by both subclasses' DrawContent.</summary>
    procedure DrawAltScreenGrid(ATextW, AViewH: Integer);

    { Scrollback selection helpers. }
    procedure ClearSelection;
    function  HasSelection: Boolean;
    procedure GetSelRange(out ARow1, ACol1, ARow2, ACol2: Integer);
    function  IsCellSelected(ARow, ACol: Integer): Boolean;
    function  SelectedText: string;
    procedure SelectAll;
    procedure EnsureCursorVisible;
    procedure SetCursorPos(ARow, ACol: Integer; AExtendSel: Boolean);
    procedure MoveSelCursor(ARowDelta, AColDelta: Integer; AExtendSel: Boolean);
    function  HitTextCell(ALocalCol, ALocalRow: Integer;
                out ARow, ACol: Integer): Boolean;

    { Output search: the matches are marked in the scrollback and the current one is selected. }
    procedure OpenFindDialog;
    /// <summary>Selects the next (or previous) match, wrapping around; without a
    /// selection a backward step starts at the end of the output. False when
    /// there is no match.</summary>
    function FindStep(AForward: Boolean): Boolean;
    /// <summary>Per column of line ALineIdx (AWidth columns): True where a match lies.
    /// Empty when the line has none.</summary>
    function FoundColumns(ALineIdx, AWidth: Integer): TArray<Boolean>;

    { Clipboard. }
    procedure ClipboardSetText(const AText: string);
    function  ClipboardGetText: string;
    procedure CopySelection;
    /// <summary>Sends clipboard text as input: appended to the local line
    /// buffer for cmd-piped profiles, written straight to the PTY otherwise.</summary>
    procedure PasteClipboard;

    { Raw PTY write (used by TTerminalWorkspaceWindow). }
    procedure SendRaw(const AText: string); virtual;
    /// <summary>Sends a profile's silent post-startup setup command (see
    /// ProfileInitCommand) one character at a time, matching how genuine
    /// keystrokes already arrive. Writing the whole string (incl. its own
    /// trailing CRLF) in a single WriteInput call reads to PowerShell's
    /// PSReadLine as a bulk paste; PSReadLine defers treating an embedded
    /// CRLF as "submit" during a detected paste (so a multi-line pasted
    /// script isn't submitted line-by-line), leaving a "&gt;&gt;" line-
    /// continuation prompt sitting in front of the user's real first
    /// command instead of a fresh, ready prompt.</summary>
    procedure SendInitCommand(const AText: string);
    /// <summary>Starts a fresh FProfileId shell in WorkingDir, terminating
    /// whatever FPty was still running. Bumps FCallbackGen so output/exit
    /// callbacks of the previous shell are dropped, then sends the profile's
    /// init command. On failure logs the PTY error to the scrollback, clears
    /// FRunning and returns False.</summary>
    function StartShellSession: Boolean;
    /// <summary>cmd pipe mode: local line editing; whole line sent on Enter only.</summary>
    function HandleLineBufferedPtyInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;

    { Shared command history (Alt+F8): records commands submitted at the shell
      prompt into the host's shared history and lets the user re-run one. }
    /// <summary>Reports ACommand (already trimmed by the caller) to the host
    /// via OnCommandExecuted, unless empty or an alt-screen TUI app (vim/htop)
    /// is running -- an Enter there isn't a shell command.</summary>
    procedure NoteCommandSubmitted(const ACommand: string); virtual;
    /// <summary>Called after each chunk of shell output reached the buffer.</summary>
    procedure OutputAppended; virtual;
    /// <summary>Writes ACommand + the profile's return sequence straight to
    /// the PTY, as if the user had typed and submitted it, and records it via
    /// NoteCommandSubmitted. Used by the Alt+F8 history picker.</summary>
    procedure ExecuteCommandNow(const ACommand: string);
    /// <summary>Alt+F8: open the shared command-history picker in this
    /// console's own dialog host. Selecting an entry runs it immediately
    /// (there is no editable cmdline here to stage it in first).</summary>
    procedure OpenCmdHistoryDialog;
    /// <summary>Consumes a filter keystroke (printable char / Backspace)
    /// while the Alt+F8 command history dialog is open (reverse search).
    /// Returns False (key not consumed) for anything else, so the
    /// subclass's own dialog-visible branch falls through to
    /// FDialog.HandleInput as usual. Call this before that fallthrough.</summary>
    function HandleCmdHistoryFilterInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;

    { Scrollbar drawing - delegates to subclass for row bounds. }
    procedure DrawScrollBar(ATotal, ATop, AViewH, ATopY, ABottomY: Integer);

    { Keymap actions the Panel Console and the terminal share (uKeymap
      kcShell): ShellHistory (Alt+F8), ShellSelectAll (Ctrl+A),
      ShellCopyOrInterrupt (Ctrl+C: copy, or interrupt without a selection),
      ShellCopy (Ctrl+Insert), ShellPaste (Ctrl+V / Shift+Insert).
      Returns True if the key was consumed. }
    function HandleSharedKeys(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    /// <summary>Shift+arrows / PgUp / PgDn / Home / End extend the scrollback
    /// selection.</summary>
    function HandleSelectionKeys(var AKey: Word; AShift: TShiftState): Boolean;
    /// <summary>Any key other than a Shift+navigation key ends the current
    /// selection, so the next Shift+navigation starts at the input cursor.</summary>
    procedure DropSelectionOnKey(AKey: Word; AShift: TShiftState);
    /// <summary>Lowest column a keyboard selection that started in the input
    /// line may reach on the input row: the end of the prompt.</summary>
    function InputSelFloor(out ARow, ACol: Integer): Boolean;
    /// <summary>Last row a selection may reach (see ClampPos).</summary>
    function LastSelectableRow: Integer;
    /// <summary>One column step of the selection cursor, wrapping across rows.</summary>
    procedure StepSelCol(var ARow, ACol: Integer; ADelta: Integer);
    /// <summary>Selection columns when it lies wholly in the input line
    /// after the prompt; AInCol is the shell cursor column.</summary>
    function InputSelectionSpan(out AC1, AC2, AInCol: Integer): Boolean;
    /// <summary>Deletes columns [AC1, AC2) of the input line through the
    /// shell; False when this profile cannot do it.</summary>
    function EraseInputSpan(AC1, AC2, AInCol: Integer): Boolean;
    /// <summary>Moves the selection cursor to the input cursor when no
    /// selection exists yet.</summary>
    procedure BeginKeyboardSelection;
    /// <summary>A selection inside the input line is replaced by the next
    /// printable key and removed by Del / Backspace. True when the key was
    /// consumed.</summary>
    function HandleInputSelectionEdit(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    /// <summary>Bare arrows / PgUp / PgDn / Home / End scroll the scrollback
    /// (Panel Console; the terminal sends them to the shell instead).</summary>
    function HandleScrollKeys(var AKey: Word; AShift: TShiftState): Boolean;

    { Common mouse-down skeleton: scrollbar hit, text-cell hit, frame close.
      AScrollTopY / AScrollBottomY: scrollbar track rows inside the window.
      AOnFrameClose: called when the window [x] is clicked. }
    function HandleCommonMouseDown(ALocalCol, ALocalRow: Integer;
      AShift: TShiftState; AScrollTopY, AScrollBottomY: Integer;
      AOnFrameClose: TProc): Boolean;
    function HandleCommonMouseMove(ALocalCol, ALocalRow: Integer): Boolean;
    procedure SelectClickRange(ARow, ACol: Integer; AWholeLine: Boolean);
    function HandleCommonMouseUp: Boolean;

    { Alive / pending-close guards. }
    property Alive:       Boolean read FAlive;
    property PendingClose: Boolean read FPendingClose write FPendingClose;

    { Current selection / cursor - used by subclass DrawContent. }
    property CursorRow: Integer read FCursorRow;
    property CursorCol: Integer read FCursorCol;
    property CursorVisible: Boolean read FCursorVisible;
  public
    constructor Create(const ATheme: IThemeRenderer; AId: Cardinal;
      const AProfileId: string = '');
    destructor Destroy; override;
    procedure Resize(AWidth, AHeight: Integer); override;
    /// <summary>Ctrl+C for the running command; the shell itself keeps running.</summary>
    procedure SendCtrlC;
    procedure Interrupt; virtual;
    /// <summary>Windows logoff/shutdown: stop PTY without close-request UI.</summary>
    procedure ShutdownForSessionEnd;
    function  IsRunning: Boolean;
    /// <summary>Writes the whole scrollback (without trailing blank lines) to a
    /// UTF-8 text file; AError carries the reason when it cannot.</summary>
    function SaveOutputToFile(const APath: string; out AError: string): Boolean;
    /// <summary>Empties the scrollback and the selection; the shell keeps running.</summary>
    procedure ClearOutputBuffer;

    /// <summary>Mouse wheel scrolls local scrollback (never CSI to the shell).</summary>
    function HandleMouseWheel(WheelDelta: Integer): Boolean; virtual;

    /// <summary>True while a program asked for mouse reports (and is still
    /// running, so a mode left behind by a killed program does not swallow
    /// the mouse).</summary>
    function ProgramWantsMouse: Boolean;
    /// <summary>Sends a mouse event to the program that asked for mouse
    /// reports. ALocalCol/ALocalRow are window-local (the text area starts at
    /// column 1, row 1). Shift keeps the mouse for the window (selection), as
    /// in xterm, except for the release of a button already reported.
    /// False: the window handles the event.</summary>
    function HandleProgramMouse(AAction: TTermMouseAction; AButton: TMouseButton;
      AShift: TShiftState; ALocalCol, ALocalRow: Integer): Boolean;

    procedure SetCursorVisible(AVisible: Boolean);

    /// <summary>The program gets the keys the host window also binds: the
    /// profile's key mode is Program, or Auto with a full-screen program up.
    /// The keys that leave the console (IsKeyboardCaptureExitAction) stay
    /// with the host.</summary>
    function KeysToProgram: Boolean;
    property ProfileId:  string read FProfileId;
    property WorkingDir: string read FWorkingDir write FWorkingDir;
    property Running:    Boolean read FRunning;
    property OnCloseRequest:   TNotifyEvent read FOnCloseRequest  write FOnCloseRequest;
    property OnContentChanged: TNotifyEvent read FOnContentChanged write FOnContentChanged;
    /// <summary>Fired for every command submitted at this console's shell
    /// prompt (Enter with non-empty input) or run via the Alt+F8 history
    /// picker -- the host records it into the shared command history.</summary>
    property OnCommandExecuted: TConsoleCommandEvent read FOnCommandExecuted write FOnCommandExecuted;
    /// <summary>Alt+F8: queried for the shared command history (newest
    /// first) when this console opens its own history picker dialog.</summary>
    property OnGetCmdHistory: TConsoleGetHistoryEvent read FOnGetCmdHistory write FOnGetCmdHistory;
    /// <summary>Del in the Alt+F8 picker: the host drops the command from the
    /// shared history. Without a handler Del does nothing there.</summary>
    property OnRemoveCmdHistory: TConsoleCommandEvent read FOnRemoveCmdHistory write FOnRemoveCmdHistory;
    /// <summary>Ctrl+Del in the Alt+F8 picker: the host empties the shared
    /// history. Without a handler Ctrl+Del does nothing there.</summary>
    property OnClearCmdHistory: TProc read FOnClearCmdHistory write FOnClearCmdHistory;
  end;

implementation

uses
  uStrings, uNotice, uKeymap, uCharWidth, uVfsUtils;

{ ---- helpers --------------------------------------------------------------- }

const
  cMinNotifyMs = 50; // ~20 Hz full UI recompose while output streams

{ ---- TBaseConsoleWindow ---------------------------------------------------- }

constructor TBaseConsoleWindow.Create(const ATheme: IThemeRenderer;
  AId: Cardinal; const AProfileId: string);
begin
  inherited Create(ATheme, AId);
  FAlive              := True;
  FLife               := NewLifeFlag;
  FHistory            := TConsoleBuffer.Create;
  FPty                := CreatePtySession;
  FRunning            := False;
  FProfileId          := CanonicalShellProfileId(
                           AProfileId);
  if FProfileId = '' then
    FProfileId        := cShellProfileCmd;
  FWorkingDir         := '';
  FReportedButton     := -1;
  FPendingClose       := False;
  FNavIndex           := -1;
  FSelAnchorRow       := -1;
  FSelAnchorCol       := 0;
  FCursorRow          := 0;
  FCursorCol          := 0;
  FCursorVisible      := True;
  FMouseSelecting     := False;
  FNotifyFlushQueued  := False;
  FNotifyTimer        := TCoreTimer.Create;
  FNotifyTimer.Interval := cMinNotifyMs;
  FNotifyTimer.OnTimer  := NotifyTimerTick;
  FDialog             := TDialogHost.Create(ATheme);
  FDialog.OnChanged   := DialogChanged;
end;

destructor TBaseConsoleWindow.Destroy;
begin
  FAlive := False;
  FLife.Alive := False;
  Inc(FCallbackGen);
  if Assigned(FPty) then
  begin
    FPty.OnOutput := nil;
    FPty.OnExit := nil;
    FPty.Terminate;
    FPty := nil;
  end;
  FreeAndNil(FNotifyTimer);
  FreeAndNil(FHistory);
  FreeAndNil(FDialog);
  inherited Destroy;
end;

procedure TBaseConsoleWindow.Resize(AWidth, AHeight: Integer);
begin
  inherited Resize(AWidth, AHeight);
  SyncPtySize;
end;

{ ---- PTY sizing ------------------------------------------------------------- }

function TBaseConsoleWindow.PtyCols: Word;
begin
  Result := Word(Max(Area.Width - 2, 80));
end;

function TBaseConsoleWindow.PtyRows: Word;
begin
  Result := Word(Max(ViewHeight, 5));
end;

procedure TBaseConsoleWindow.SyncPtySize;
begin
  if Assigned(FPty) and FPty.IsRunning then
    FPty.Resize(PtyCols, PtyRows);
  if Assigned(FHistory) and FHistory.AltScreenActive then
    FHistory.ResizeAltScreen(PtyCols, PtyRows);
  if Assigned(FHistory) then
    FHistory.ResizePrimaryScreen(PtyCols, PtyRows);
end;

function TBaseConsoleWindow.AltScreenActive: Boolean;
begin
  Result := Assigned(FHistory) and FHistory.AltScreenActive;
end;

function TBaseConsoleWindow.EscGoesToProgram: Boolean;
const
  cRecheckMs = 250;
var
  Now: UInt64;
begin
  if AltScreenActive then
    Exit(True);
  if not (Assigned(FPty) and FPty.IsRunning) then
    Exit(False);
  Now := PlatformTickCount64;
  if (FHasChildTick = 0) or (Now - FHasChildTick >= cRecheckMs) then
  begin
    FHasChild := FPty.HasChildProcess;
    FHasChildTick := Now;
  end;
  Result := FHasChild;
end;

function TBaseConsoleWindow.ConsoleProgramRunning: Boolean;
const
  cRecheckMs = 250;
var
  Now: UInt64;
begin
  if not (Assigned(FPty) and FPty.IsRunning) then
    Exit(False);
  Now := TThread.GetTickCount64;
  if (FConsoleChildTick = 0) or (Now - FConsoleChildTick >= cRecheckMs) then
  begin
    FConsoleChild := FPty.HasConsoleChildProcess;
    FConsoleChildTick := Now;
  end;
  Result := FConsoleChild;
end;

function TBaseConsoleWindow.EnterSeq: string;
begin
  Result := ProfileReturnSeq(ProfileId);
  if (Result = #13#10) and (AltScreenActive or ConsoleProgramRunning) then
    Result := #13;
end;

function TBaseConsoleWindow.CursorKeySeq(AFinal: Char): string;
begin
  if Assigned(FHistory) and FHistory.AppCursorKeys then
    Result := #27'O' + AFinal
  else
    Result := #27'[' + AFinal;
end;

function TBaseConsoleWindow.KeysToProgram: Boolean;
begin
  if not Assigned(FPty) or not FPty.IsRunning then
    Exit(False);
  if Assigned(FDialog) and FDialog.Visible then
    Exit(False);
  case ProfileKeyMode(FProfileId) of
    pkmProgram: Result := True;
    pkmHost: Result := False;
    pkmRunning: Result := AltScreenActive or ConsoleProgramRunning;
  else
    Result := AltScreenActive;
  end;
end;

function TBaseConsoleWindow.ProgramOwnsKey(AKey: Word; AKeyChar: Char;
  AShift: TShiftState): Boolean;
begin
  Result := KeysToProgram and not IsKeyboardCaptureExitAction(
    MatchGlobalActionIn(ActiveKeymap, [kcShell], AKey, AKeyChar, AShift));
end;

function TBaseConsoleWindow.HandleProgramKey(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
var
  Seq: string;
begin
  Result := False;
  if not KeysToProgram then
    Exit;
  // At a shell prompt a bare navigation key still scrolls or edits through
  // the handlers below; a running program takes those too.
  if WindowKeepsNavKey(AKey, AShift, AltScreenActive or ConsoleProgramRunning) then
    Exit;
  if not EncodeTerminalKey(AKey, AShift, AKeyChar, FHistory.AppCursorKeys, Seq) then
    Exit;
  SendRaw(Seq);
  AKey := 0;
  AKeyChar := #0;
  Result := True;
end;

function TBaseConsoleWindow.HandleAltScreenNav(var AKey: Word; AShift: TShiftState): Boolean;
begin
  Result := False;
  if not AltScreenActive then
    Exit;
  if AShift * cKeyMods <> [] then
    Exit;
  case AKey of
    vkLeft:   SendRaw(CursorKeySeq('D'));
    vkRight:  SendRaw(CursorKeySeq('C'));
    vkUp:     SendRaw(CursorKeySeq('A'));
    vkDown:   SendRaw(CursorKeySeq('B'));
    vkPrior:  SendRaw(#27'[5~');
    vkNext:   SendRaw(#27'[6~');
    vkHome:   SendRaw(CursorKeySeq('H'));
    vkEnd:    SendRaw(CursorKeySeq('F'));
    vkDelete: SendRaw(#27'[3~');
  else
    Exit;
  end;
  AKey := 0;
  Result := True;
end;

function TBaseConsoleWindow.HandleOwnHistoryNav(var AKey: Word;
  AShift: TShiftState): Boolean;
var
  Items: TArray<string>;
begin
  Result := False;
  if (AKey <> vkUp) and (AKey <> vkDown) then
    Exit;
  if (FProfileId <> cShellProfileCmd) or AltScreenActive or EscGoesToProgram or
     not FHistory.FollowTail or (AShift * cKeyMods <> []) or
     not Assigned(FOnGetCmdHistory) or not Assigned(FPty) then
    Exit;
  Items := FOnGetCmdHistory();
  if AKey = vkUp then
  begin
    if (Length(Items) > 0) and (FNavIndex < High(Items)) then
    begin
      if FNavIndex < 0 then
      begin
        FNavDraft := FHistory.GetInputAfterPrompt;
        FNavLine := FNavDraft;
      end;
      Inc(FNavIndex);
      ReplaceInputLine(Items[FNavIndex]);
    end;
  end
  else if FNavIndex >= 0 then
  begin
    Dec(FNavIndex);
    if (FNavIndex >= 0) and (FNavIndex <= High(Items)) then
      ReplaceInputLine(Items[FNavIndex])
    else
    begin
      FNavIndex := -1;
      ReplaceInputLine(FNavDraft);
    end;
  end;
  AKey := 0;
  Result := True;
end;

procedure TBaseConsoleWindow.ReplaceInputLine(const AText: string);
begin
  FNavSending := True;
  try
    SendRaw(#27'[F');
    if FNavLine <> '' then
      SendRaw(StringOfChar(ProfileBackspaceChar(FProfileId), Length(FNavLine)));
    SendRaw(AText);
  finally
    FNavSending := False;
  end;
  FNavLine := AText;
end;

function TBaseConsoleWindow.HandleShellNav(var AKey: Word; AShift: TShiftState): Boolean;
begin
  Result := False;
  // Scrolled back into the output: the arrows scroll it (HandleScrollKeys).
  if AltScreenActive or not FHistory.FollowTail then
    Exit;
  if AShift * cKeyMods <> [] then
    Exit;
  if HandleOwnHistoryNav(AKey, AShift) then
    Exit(True);
  // At the prompt the shell owns line editing and its own command history
  // (Up/Down) and Home/End move within the input line; PageUp/PageDown and
  // the mouse wheel scroll, and once scrolled back Home/End scroll too.
  case AKey of
    vkLeft:   SendRaw(#27'[D');
    vkRight:  SendRaw(#27'[C');
    vkUp:     SendRaw(#27'[A');
    vkDown:   SendRaw(#27'[B');
    vkHome:   SendRaw(#27'[H');
    vkEnd:    SendRaw(#27'[F');
    vkDelete: SendRaw(#27'[3~');
  else
    Exit;
  end;
  AKey := 0;
  Result := True;
end;

procedure TBaseConsoleWindow.DrawAltScreenGrid(ATextW, AViewH: Integer);
var
  X, Y, Cols, Rows: Integer;
  Cell: TCharCell;
  Ch: Char;
  Fg, Bg, Tmp: TAlphaColor;
begin
  if not AltScreenActive then
    Exit;
  Cols := Min(FHistory.AltScreen.Cols, ATextW);
  Rows := Min(FHistory.AltScreen.Rows, AViewH);
  for Y := 0 to Rows - 1 do
    for X := 0 to Cols - 1 do
    begin
      Cell := FHistory.AltScreen.Grid[Y][X];
      if ccaWideTail in Cell.Attributes then
        Continue;
      Ch := Cell.CharValue;
      Fg := Cell.FgColor;
      Bg := Cell.BgColor;
      if ccaReverse in Cell.Attributes then
      begin
        Tmp := Fg; Fg := Bg; Bg := Tmp;
      end;
      DrawGridChar(Buffer, 1 + X, 1 + Y, Ch, Fg, Bg);
      if FCursorVisible and (Y = FHistory.AltScreen.CursorRow) and
         (X = FHistory.AltScreen.CursorCol) then
        MarkGridInsertCaret(Buffer, 1 + X, 1 + Y);
    end;
end;

{ ---- Notify ----------------------------------------------------------------- }

procedure TBaseConsoleWindow.DialogChanged(Sender: TObject);
begin
  NotifyHost;
end;

procedure TBaseConsoleWindow.NotifyHost;
begin
  FNotifyDirty     := False;
  FLastNotifyTick  := PlatformTickCount64;
  Invalidate;
  if Assigned(FOnContentChanged) then
    FOnContentChanged(Self);
end;

procedure TBaseConsoleWindow.NotifyTimerTick(Sender: TObject);
begin
  if Assigned(FNotifyTimer) then
    FNotifyTimer.Enabled := False;
  FNotifyFlushQueued := False;
  if FAlive and (FNotifyGen = FCallbackGen) and FNotifyDirty then
    NotifyHost;
end;

procedure TBaseConsoleWindow.NotifyHostThrottled;
begin
  FNotifyDirty := True;
  if (PlatformTickCount64 - FLastNotifyTick) >= cMinNotifyMs then
  begin
    if Assigned(FNotifyTimer) then
      FNotifyTimer.Enabled := False;
    FNotifyFlushQueued := False;
    NotifyHost;
    Exit;
  end;
  if FNotifyFlushQueued then
    Exit;
  FNotifyFlushQueued := True;
  FNotifyGen := FCallbackGen;
  if Assigned(FNotifyTimer) then
    FNotifyTimer.Enabled := True;
end;

{ ---- Output ----------------------------------------------------------------- }

procedure TBaseConsoleWindow.AppendOutput(const AText: string);
var
  Deleted: Integer;
begin
  if not FAlive or not Assigned(FHistory) then
    Exit;
  // The Console options dialog changes the size for consoles that are open.
  FHistory.MaxLines := GConsoleSettings.ScrollbackLines;
  Deleted := FHistory.AppendOutputEx(AText, PtyCols, PtyRows);
  AdjustSelectionForTrim(Deleted);
  NotifyHostThrottled;
  OutputAppended;
end;

procedure TBaseConsoleWindow.OutputAppended;
begin
end;

procedure TBaseConsoleWindow.AppendLocalInput(const AText: string);
var
  Deleted: Integer;
begin
  if not FAlive or not Assigned(FHistory) then
    Exit;
  Deleted := FHistory.AppendLocalInput(AText);
  AdjustSelectionForTrim(Deleted);
  NotifyHostThrottled;
end;

{ ---- Lifecycle -------------------------------------------------------------- }

procedure TBaseConsoleWindow.DoClose;
var
  Evt: TNotifyEvent;
begin
  if not FAlive then
    Exit;
  FAlive := False;
  // Invalidate every PTY callback captured against the previous generation:
  // pending FlushPendingToUi / QueueExit lambdas guard on Gen = FCallbackGen,
  // so bumping the generation here (not only in Destroy) drops stragglers that
  // would otherwise fire ProcessExited/AppendOutput between DoClose and Free.
  Inc(FCallbackGen);
  Interrupt;
  if Assigned(FPty) then
  begin
    FPty.OnOutput := nil;
    FPty.OnExit := nil;
    FPty.Terminate;
  end;
  FRunning := False;
  Evt := FOnCloseRequest;
  FOnCloseRequest := nil;
  // Drop the content-changed sink too: NotifyHost could still be reached via a
  // queued throttled flush and would otherwise recompose a half-closed window.
  FOnContentChanged := nil;
  if Assigned(Evt) then
    Evt(Self);
end;

procedure TBaseConsoleWindow.SendCtrlC;
begin
  if Assigned(FPty) and FPty.IsRunning then
    FPty.WriteInput(#3);
end;

procedure TBaseConsoleWindow.Interrupt;
begin
  SendCtrlC;
end;

procedure TBaseConsoleWindow.ShutdownForSessionEnd;
begin
  if not FAlive then
    Exit;
  FAlive := False;
  Inc(FCallbackGen);
  FPendingClose := True;
  FOnCloseRequest := nil;
  FOnContentChanged := nil;
  if Assigned(FPty) then
  begin
    FPty.OnOutput := nil;
    FPty.OnExit := nil;
    if FPty.IsRunning then
      FPty.Terminate;
  end;
  FRunning := False;
end;

function TBaseConsoleWindow.IsRunning: Boolean;
begin
  Result := FRunning or (Assigned(FPty) and FPty.IsRunning);
end;

{ ---- Selection helpers ------------------------------------------------------ }

procedure TBaseConsoleWindow.SetCursorVisible(AVisible: Boolean);
begin
  if FCursorVisible = AVisible then
    Exit;
  FCursorVisible := AVisible;
  NotifyHost;
end;

procedure TBaseConsoleWindow.ClearSelection;
begin
  FSelAnchorRow := -1;
  FSelAnchorCol := 0;
  // A keyboard selection begun at the live prompt turned off tail-following;
  // give the arrows back to the shell (HandleShellNav needs FollowTail).
  if FSelFromLiveTail then
  begin
    FSelFromLiveTail := False;
    FHistory.FollowTail := True;
  end;
end;

function TBaseConsoleWindow.HasSelection: Boolean;
begin
  Result := (FSelAnchorRow >= 0) and
    ((FSelAnchorRow <> FCursorRow) or (FSelAnchorCol <> FCursorCol));
end;

procedure TBaseConsoleWindow.GetSelRange(out ARow1, ACol1, ARow2, ACol2: Integer);
begin
  if (FSelAnchorRow < FCursorRow) or
     ((FSelAnchorRow = FCursorRow) and (FSelAnchorCol <= FCursorCol)) then
  begin
    ARow1 := FSelAnchorRow; ACol1 := FSelAnchorCol;
    ARow2 := FCursorRow;    ACol2 := FCursorCol;
  end
  else
  begin
    ARow1 := FCursorRow;    ACol1 := FCursorCol;
    ARow2 := FSelAnchorRow; ACol2 := FSelAnchorCol;
  end;
end;

function TBaseConsoleWindow.IsCellSelected(ARow, ACol: Integer): Boolean;
var
  R1, C1, R2, C2: Integer;
begin
  Result := False;
  if not HasSelection then
    Exit;
  GetSelRange(R1, C1, R2, C2);
  if (ARow < R1) or (ARow > R2) then
    Exit;
  if R1 = R2 then
    Result := (ACol >= C1) and (ACol < C2)
  else if ARow = R1 then
    Result := ACol >= C1
  else if ARow = R2 then
    Result := ACol < C2
  else
    Result := True;
end;

function TBaseConsoleWindow.SelectedText: string;
var
  R1, C1, R2, C2, R: Integer;
  Line: string;
  Parts: TArray<string>;
begin
  Result := '';
  if not HasSelection then
    Exit;
  GetSelRange(R1, C1, R2, C2);
  if R1 = R2 then
  begin
    Line   := FHistory.GetLine(R1);
    Result := StripWideFillers(Copy(Line, C1 + 1, C2 - C1));
    Exit;
  end;
  SetLength(Parts, R2 - R1 + 1);
  Line    := FHistory.GetLine(R1);
  Parts[0] := StripWideFillers(Copy(Line, C1 + 1, MaxInt));
  for R := R1 + 1 to R2 - 1 do
    Parts[R - R1] := StripWideFillers(FHistory.GetLine(R));
  Line              := FHistory.GetLine(R2);
  Parts[R2 - R1]    := StripWideFillers(Copy(Line, 1, C2));
  Result := string.Join(#10, Parts);
end;

procedure TBaseConsoleWindow.SelectAll;
var
  Last: Integer;
  Line: string;
begin
  Last := Max(FHistory.LineCount - 1, 0);
  Line := FHistory.GetLine(Last);
  FSelAnchorRow := 0;
  FSelAnchorCol := 0;
  FCursorRow    := Last;
  FCursorCol    := Length(Line);
  FHistory.DetachTail(ViewHeight);
  NotifyHost;
end;

procedure TBaseConsoleWindow.AdjustSelectionForTrim(ADeleted: Integer);
begin
  if ADeleted <= 0 then
    Exit;
  if FSelAnchorRow >= 0 then
  begin
    Dec(FSelAnchorRow, ADeleted);
    if FSelAnchorRow < 0 then
      ClearSelection;
  end;
  Dec(FCursorRow, ADeleted);
  if FCursorRow < 0 then
  begin
    FCursorRow := 0;
    FCursorCol := 0;
    ClearSelection;
  end;
end;

function TBaseConsoleWindow.LastSelectableRow: Integer;
var
  InRow, InCol: Integer;
begin
  Result := Max(FHistory.LineCount - 1, 0);
  // Empty rows of the screen grid below the last output are not selectable;
  // the input cursor's row always is.
  if not FHistory.GetInputCursor(InRow, InCol) then
    InRow := 0;
  while (Result > InRow) and (FHistory.GetLine(Result) = '') do
    Dec(Result);
end;

procedure TBaseConsoleWindow.ClampPos(var ARow, ACol: Integer);
var
  Line: string;
begin
  ARow := EnsureRange(ARow, 0, LastSelectableRow);
  Line := FHistory.GetLine(ARow);
  if ACol < 0 then            ACol := 0;
  if ACol > Length(Line) then ACol := Length(Line);
end;

procedure TBaseConsoleWindow.EnsureCursorVisible;
var
  ViewH, Total, Top: Integer;
begin
  ViewH := ViewHeight;
  FHistory.GetScrollMetrics(ViewH, Total, Top);
  if FCursorRow < Top then
  begin
    FHistory.DetachTail(ViewHeight);
    FHistory.ScrollTo(FCursorRow, ViewH);
  end
  else if FCursorRow >= Top + ViewH then
  begin
    FHistory.DetachTail(ViewHeight);
    FHistory.ScrollTo(FCursorRow - ViewH + 1, ViewH);
  end;
end;

procedure TBaseConsoleWindow.SetCursorPos(ARow, ACol: Integer; AExtendSel: Boolean);
begin
  ClampPos(ARow, ACol);
  if AExtendSel then
  begin
    if FSelAnchorRow < 0 then
    begin
      FSelAnchorRow := FCursorRow;
      FSelAnchorCol := FCursorCol;
    end;
  end
  else
    ClearSelection;
  FCursorRow := ARow;
  FCursorCol := ACol;
  FHistory.DetachTail(ViewHeight);
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TBaseConsoleWindow.StepSelCol(var ARow, ACol: Integer; ADelta: Integer);
var
  Line: string;
  NextRow, NextCol: Integer;
begin
  ACol := ACol + ADelta;
  Line := FHistory.GetLine(ARow);
  if ACol < 0 then
  begin
    if ARow > 0 then
    begin
      Dec(ARow);
      ACol := Length(FHistory.GetLine(ARow));
    end
    else
      ACol := 0;
  end
  else if ACol > Length(Line) then
  begin
    // Wrap to the next row only when ClampPos keeps it selectable.
    NextRow := ARow + 1;
    NextCol := 0;
    ClampPos(NextRow, NextCol);
    if NextRow > ARow then
    begin
      ARow := NextRow;
      ACol := 0;
    end
    else
      ACol := Length(Line);
  end;
end;

procedure TBaseConsoleWindow.MoveSelCursor(ARowDelta, AColDelta: Integer;
  AExtendSel: Boolean);
var
  Row, Col, FloorRow, FloorCol: Integer;
begin
  Row := FCursorRow;
  Col := FCursorCol;
  if AColDelta <> 0 then
    StepSelCol(Row, Col, AColDelta);
  // Selecting leftwards in the input line stops at the end of the prompt.
  if AExtendSel and (AColDelta < 0) and InputSelFloor(FloorRow, FloorCol) and
     (((Row < FloorRow) and (FCursorRow = FloorRow)) or
      ((Row = FloorRow) and (Col < FloorCol))) then
  begin
    Row := FloorRow;
    Col := FloorCol;
  end;
  if ARowDelta <> 0 then
  begin
    Row := Row + ARowDelta;
    ClampPos(Row, Col);
  end;
  SetCursorPos(Row, Col, AExtendSel);
end;

function TBaseConsoleWindow.HitTextCell(ALocalCol, ALocalRow: Integer;
  out ARow, ACol: Integer): Boolean;
var
  ViewH, Total, Top, TextW: Integer;
begin
  Result := False;
  ARow := 0;
  ACol := 0;
  ViewH := ViewHeight;
  TextW := TextWidth;
  if (ALocalRow < 1) or (ALocalRow > ViewH) then
    Exit;
  if (ALocalCol < 1) or (ALocalCol > TextW) then
    Exit;
  FHistory.GetScrollMetrics(ViewH, Total, Top);
  ARow := Top + (ALocalRow - 1);
  if (ARow < 0) or (ARow >= Total) then
    Exit;
  ACol := ALocalCol - 1;
  ClampPos(ARow, ACol);
  Result := True;
end;

{ ---- Output search --------------------------------------------------------- }

procedure TBaseConsoleWindow.OpenFindDialog;
begin
  if not Assigned(FDialog) or FDialog.Visible or AltScreenActive then
    Exit;
  FDialog.Open(BuildInputDialog(T('ui.consoleFind.title', 'Find in output'),
    T('ui.consoleFind.prompt', 'Find:'), FFindText), FindDialogCommand);
  NotifyHost;
end;

procedure TBaseConsoleWindow.FindDialogCommand(const AControlId, AValuesJson: string);
var
  Accepted: Boolean;
  Text: string;
begin
  Accepted := not DialogCmdIsReject(AControlId);
  Text := FDialog.GetInputValue('name');
  FDialog.Close;
  if Accepted then
  begin
    FFindText := Text;
    FFindLower := LowerCase(Text);
    ClearSelection;
    if (FFindText <> '') and not FindStep(False) then
      Notice(T('ui.consoleFind.notFound', 'Not found: %s', [FFindText]));
  end;
  NotifyHost;
end;

function TBaseConsoleWindow.FindStep(AForward: Boolean): Boolean;
var
  Total, StartRow, StartCol, Row, Col, TopLine, ViewTotal: Integer;
  R1, C1, R2, C2: Integer;
begin
  Result := False;
  if (FFindLower = '') or AltScreenActive then
    Exit;
  Total := FHistory.LineCount;
  if Total = 0 then
    Exit;
  // Start beside the selected match, else at the top of the view going
  // forward or at the end of the output going back.
  if HasSelection then
  begin
    GetSelRange(R1, C1, R2, C2);
    StartRow := R1;
    StartCol := C1;
  end
  else if AForward then
  begin
    FHistory.GetScrollMetrics(ViewHeight, ViewTotal, TopLine);
    StartRow := TopLine;
    StartCol := -1;
  end
  else
  begin
    StartRow := Total - 1;
    StartCol := MaxInt;
  end;
  if not ConsoleFindMatch(Total,
    function(AIndex: Integer): string
    begin
      Result := FHistory.GetLine(AIndex);
    end, FFindLower, AForward, StartRow, StartCol, Row, Col) then
    Exit;
  FSelAnchorRow := Row;
  FSelAnchorCol := Col;
  FCursorRow := Row;
  FCursorCol := Col + Length(FFindLower);
  FHistory.DetachTail(ViewHeight);
  EnsureCursorVisible;
  NotifyHost;
  Result := True;
end;

function TBaseConsoleWindow.FoundColumns(ALineIdx, AWidth: Integer): TArray<Boolean>;
begin
  if FFindLower = '' then
    Exit(nil);
  Result := ConsoleMatchColumns(FHistory.GetLine(ALineIdx), FFindLower, AWidth);
end;

{ ---- Clipboard ------------------------------------------------------------- }

procedure TBaseConsoleWindow.ClipboardSetText(const AText: string);
begin
  if AText = '' then
    Exit;
  uClipboardService.SetClipboardText(AText);
end;

function TBaseConsoleWindow.ClipboardGetText: string;
begin
  Result := uClipboardService.GetClipboardText;
end;

procedure TBaseConsoleWindow.CopySelection;
var
  Text: string;
begin
  if HasSelection then
  begin
    Text := SelectedText;
    if GConsoleSettings.TrimCopiedSpaces then
      Text := TrimTrailingSpaces(Text);
    ClipboardSetText(Text);
    Notice(T('ui.toast.copiedSelection', 'Selected text copied to the clipboard'));
  end;
end;

procedure TBaseConsoleWindow.WritePasteText(const AText: string);
begin
  if AText = '' then
    Exit;
  if ProfileUsesLineBufferedInput(ProfileId) then
    AppendLocalInput(AText)
  else
    SendRaw(LineBreaksToEnter(AText));
end;

procedure TBaseConsoleWindow.PasteConfirmCommand(const AControlId, AValuesJson: string);
var
  Confirmed: Boolean;
  Text: string;
begin
  // Read the id before Close: it points into the declaration Close releases.
  Confirmed := DialogCmdIsOk(AControlId);
  Text := FPendingPaste;
  FPendingPaste := '';
  if Assigned(FDialog) then
    FDialog.Close;
  if Confirmed then
    WritePasteText(Text);
  NotifyHost;
end;

procedure TBaseConsoleWindow.PasteClipboard;
var
  Text: string;
begin
  Text := ClipboardGetText;
  if Text = '' then
    Exit;
  if GConsoleSettings.TrimPastedSpaces then
    Text := TrimTrailingSpaces(Text);
  // A full-screen program (vim, htop) takes pasted text as typing; only the
  // shell prompt, where every line runs, asks first.
  if GConsoleSettings.ConfirmMultiLinePaste and IsMultiLineText(Text) and
     not AltScreenActive and Assigned(FDialog) and not FDialog.Visible then
  begin
    FPendingPaste := Text;
    FDialog.Open(BuildConfirmDialog(T('ui.console.pasteTitle', 'Paste'),
      T('ui.console.pasteConfirm', 'Paste %d lines into the console?',
        [CountTextLines(Text)])), PasteConfirmCommand);
    NotifyHost;
    Exit;
  end;
  WritePasteText(Text);
end;

function TBaseConsoleWindow.SaveOutputToFile(const APath: string;
  out AError: string): Boolean;
var
  I, Last: Integer;
  Lines: TStringList;
  Enc: TEncoding;
begin
  Result := False;
  AError := '';
  Lines := TStringList.Create;
  try
    Last := FHistory.LineCount - 1;
    while (Last >= 0) and (TrimRight(FHistory.GetLine(Last)) = '') do
      Dec(Last);
    for I := 0 to Last do
      Lines.Add(TrimRight(FHistory.GetLine(I)));
    Enc := TUTF8Encoding.Create(False);
    try
      try
        WriteTextFileSafely(APath, Lines.Text, Enc);
        Result := True;
      except
        on E: Exception do
          AError := E.Message;
      end;
    finally
      Enc.Free;
    end;
  finally
    Lines.Free;
  end;
end;

procedure TBaseConsoleWindow.ClearOutputBuffer;
begin
  ClearSelection;
  FHistory.Clear;
  FCursorRow := 0;
  FCursorCol := 0;
  NotifyHost;
end;

{ ---- Raw PTY write --------------------------------------------------------- }

procedure TBaseConsoleWindow.SendRaw(const AText: string);
begin
  if (AText = '') or not Assigned(FPty) then
    Exit;
  // Any key that is not the recall itself ends the recall.
  if not FNavSending then
    FNavIndex := -1;
  FPty.WriteInput(AText);
end;

procedure TBaseConsoleWindow.SendInitCommand(const AText: string);
var
  I: Integer;
begin
  if (AText = '') or not Assigned(FPty) then
    Exit;
  for I := 1 to Length(AText) do
    FPty.WriteInput(AText[I]);
end;

function TBaseConsoleWindow.StartShellSession: Boolean;
var
  Gen: Integer;
  OnOut: TConPtyOutputEvent;
  OnExitEvt: TConPtyExitEvent;
begin
  if not Assigned(FPty) then
    FPty := CreatePtySession;
  // Drop a leftover (one-shot or previous) shell before starting a new one.
  if FPty.IsRunning then
    FPty.Terminate;

  Inc(FCallbackGen);
  Gen      := FCallbackGen;
  FRunning := True;
  SyncTitle;
  NotifyHost;

  OnOut :=
    procedure(const AChunk: string)
    begin
      if not Alive or (Gen <> FCallbackGen) then
        Exit;
      AppendOutput(AChunk);
    end;
  OnExitEvt :=
    procedure(AExitCode: Cardinal)
    begin
      if not Alive or (Gen <> FCallbackGen) then
        Exit;
      ProcessExited(AExitCode);
    end;

  // Set callbacks before starting the shell.
  FPty.OnOutput := OnOut;
  FPty.OnExit   := OnExitEvt;
  // Profile selects UTF-8 (ps/pwsh/wsl) vs OEM (cmd) decode + input encoding.
  FPty.ProfileId := FProfileId;
  if not FPty.StartShell(FProfileId, FWorkingDir, PtyCols, PtyRows) then
  begin
    FRunning := False;
    if FPty.LastError <> '' then
      FHistory.AppendStatus('[MTN2] ' + FPty.LastError)
    else
      FHistory.AppendStatus('[MTN2] Failed to start shell');
    SyncTitle;
    NotifyHost;
    Exit(False);
  end;

  SendInitCommand(ProfileInitCommand(FProfileId));
  Result := True;
end;

function TBaseConsoleWindow.HandleLineBufferedPtyInput(var AKey: Word;
  AShift: TShiftState; var AKeyChar: Char): Boolean;
var
  Cmd: string;
begin
  Result := False;
  if not ProfileUsesLineBufferedInput(ProfileId) then
    Exit;

  case AKey of
    vkReturn:
      begin
        Cmd := Trim(FHistory.GetInputAfterPrompt);
        if Cmd <> '' then
        begin
          // Record the original typed text, not the pipe-safe-transformed
          // variant sent below.
          NoteCommandSubmitted(Cmd);
          if (ProfileId = cShellProfilePowerShell) or (ProfileId = cShellProfilePwsh) then
            Cmd := PsPipeSafeCommand(Cmd);
          SendRaw(Cmd + ProfileReturnSeq(ProfileId));
        end
        else
          SendRaw(ProfileReturnSeq(ProfileId));
        FHistory.CommitInputLine;
        NotifyHostThrottled;
        AKey := 0;
        AKeyChar := #0;
        Result := True;
      end;
    vkBack:
      begin
        AppendLocalInput(ProfileBackspaceChar(ProfileId));
        AKey := 0;
        AKeyChar := #0;
        Result := True;
      end;
  else
    if TKeyChord.Make(AKey, AKeyChar, AShift).IsPrintable and
       (AShift * [ssCtrl, ssAlt] = []) then
    begin
      AppendLocalInput(AKeyChar);
      AKey := 0;
      AKeyChar := #0;
      Result := True;
    end;
  end;
end;

{ ---- Shared command history (Alt+F8) ---------------------------------------- }

procedure TBaseConsoleWindow.NoteCommandSubmitted(const ACommand: string);
var
  Cmd: string;
begin
  Cmd := Trim(ACommand);
  if (Cmd = '') or AltScreenActive then
    Exit;
  if Assigned(FOnCommandExecuted) then
    FOnCommandExecuted(Cmd);
end;

procedure TBaseConsoleWindow.ExecuteCommandNow(const ACommand: string);
var
  Cmd: string;
begin
  Cmd := Trim(ACommand);
  if Cmd = '' then
    Exit;
  SendRaw(Cmd + ProfileReturnSeq(ProfileId));
  NoteCommandSubmitted(Cmd);
end;

procedure TBaseConsoleWindow.OpenCmdHistoryDialog;
begin
  if not Assigned(FDialog) or (FDialog.Visible) then
    Exit;
  if not Assigned(FOnGetCmdHistory) then
    Exit;
  FCmdHistAllItems := FOnGetCmdHistory();
  FCmdHistItems := FCmdHistAllItems;
  FCmdHistFilter := '';
  FCmdHistDialogOpen := True;
  FDialog.Open(BuildCmdHistoryDialog(FCmdHistItems, 0), CmdHistoryDialogCommand);
  NotifyHost;
end;

procedure TBaseConsoleWindow.RefreshCmdHistoryDialog(ASelected: Integer);
var
  Filtered: TArray<string>;
  I, N: Integer;
  Decl: TDialogDeclaration;
begin
  SetLength(Filtered, Length(FCmdHistAllItems));
  N := 0;
  for I := 0 to High(FCmdHistAllItems) do
    if (FCmdHistFilter = '') or
       (Pos(LowerCase(FCmdHistFilter), LowerCase(FCmdHistAllItems[I])) > 0) then
    begin
      Filtered[N] := FCmdHistAllItems[I];
      Inc(N);
    end;
  SetLength(Filtered, N);
  FCmdHistItems := Filtered;
  Decl := BuildCmdHistoryDialog(Filtered, ASelected);
  if FCmdHistFilter <> '' then
    Decl.Title := T('ui.cmdHistory.filterTitle', 'Command history: %s', [FCmdHistFilter]);
  FDialog.Open(Decl, CmdHistoryDialogCommand);
  NotifyHost;
end;

function TBaseConsoleWindow.HandleCmdHistoryFilterInput(var AKey: Word;
  AShift: TShiftState; var AKeyChar: Char): Boolean;
var
  Idx, I, N: Integer;
  Removed: string;
begin
  Result := False;
  if not FCmdHistDialogOpen then
    Exit;
  if (AKey = vkDelete) and (AShift * [ssShift, ssAlt, ssCtrl] = [ssCtrl]) and
     Assigned(FOnClearCmdHistory) then
  begin
    FOnClearCmdHistory();
    SetLength(FCmdHistAllItems, 0);
    RefreshCmdHistoryDialog(0);
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  if (AKey = vkDelete) and (AShift * [ssShift, ssAlt, ssCtrl] = []) and
     Assigned(FOnRemoveCmdHistory) then
  begin
    Idx := FDialog.GetListSelectedIndex('commands');
    if (Idx >= 0) and (Idx <= High(FCmdHistItems)) then
    begin
      Removed := FCmdHistItems[Idx];
      FOnRemoveCmdHistory(Removed);
      N := 0;
      for I := 0 to High(FCmdHistAllItems) do
        if not SameText(FCmdHistAllItems[I], Removed) then
        begin
          FCmdHistAllItems[N] := FCmdHistAllItems[I];
          Inc(N);
        end;
      SetLength(FCmdHistAllItems, N);
      RefreshCmdHistoryDialog(Idx);
    end;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  if TKeyChord.Make(AKey, AKeyChar, AShift).IsPrintable and
     (AShift * [ssCtrl, ssAlt] = []) then
  begin
    FCmdHistFilter := FCmdHistFilter + AKeyChar;
    RefreshCmdHistoryDialog(0);
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  if AKey = vkBack then
  begin
    if FCmdHistFilter <> '' then
    begin
      Delete(FCmdHistFilter, Length(FCmdHistFilter), 1);
      RefreshCmdHistoryDialog(0);
    end;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
end;

procedure TBaseConsoleWindow.CmdHistoryDialogCommand(const AControlId,
  AValuesJson: string);
var
  Idx: Integer;
  Accepted: Boolean;
  Cmd: string;
begin
  FCmdHistDialogOpen := False;
  // Snapshot before Close: it releases the declaration AControlId points into.
  Idx := FDialog.GetListSelectedIndex('commands');
  Accepted := DialogCmdIsListAccept(AControlId, 'commands');
  Cmd := '';
  if Accepted and (Idx >= 0) and (Idx <= High(FCmdHistItems)) then
    Cmd := FCmdHistItems[Idx];
  FDialog.Close;
  SetLength(FCmdHistItems, 0);
  SetLength(FCmdHistAllItems, 0);
  FCmdHistFilter := '';
  if Cmd <> '' then
    ExecuteCommandNow(Cmd);
  NotifyHost;
end;

{ ---- Scrollbar drawing ----------------------------------------------------- }

procedure TBaseConsoleWindow.DrawScrollBar(ATotal, ATop, AViewH,
  ATopY, ABottomY: Integer);
var
  Span, ThumbAt, I, MaxTop: Integer;
  AX: Integer;
begin
  AX   := Area.Width - 2;
  Span := ABottomY - ATopY + 1;
  if Span < 2 then
    Exit;
  DrawGridChar(Buffer, AX, ATopY,    #$25B2, TAlphaColor($FFE0E0E0), TAlphaColor($FF000000));
  DrawGridChar(Buffer, AX, ABottomY, #$25BC, TAlphaColor($FFE0E0E0), TAlphaColor($FF000000));
  for I := ATopY + 1 to ABottomY - 1 do
    DrawGridChar(Buffer, AX, I, chShadeLight, TAlphaColor($FFE0E0E0), TAlphaColor($FF000000));
  MaxTop  := Max(ATotal - AViewH, 0);
  ThumbAt := ATopY + 1;
  if (MaxTop > 0) and (Span > 3) then
    Inc(ThumbAt, EnsureRange(Round(ATop * (Span - 3) / MaxTop), 0, Span - 3));
  DrawGridChar(Buffer, AX, ThumbAt, chBlock, TAlphaColor($FF30F0F0), TAlphaColor($FF000000));
end;

{ ---- Common keyboard ------------------------------------------------------- }

function TBaseConsoleWindow.HandleSharedKeys(var AKey: Word;
  AShift: TShiftState; var AKeyChar: Char): Boolean;
begin
  Result := True;
  case MatchActiveActionIn([kcShell], KeymapLookupKey(AKey, AKeyChar), AShift) of
    // History picker (like the panels' CmdHistory); an entry picked runs
    // at once in this console.
    kaShellHistory:
      if KeysToProgram then
        Exit(False)
      else
        OpenCmdHistoryDialog;
    kaShellSelectAll:
      if KeysToProgram then
        Exit(False)
      else
        SelectAll;
    kaShellCopyOrInterrupt:
      if HasSelection then
        CopySelection
      else if Running then
        SendCtrlC;
    kaShellCopy:
      CopySelection;
    kaShellPaste:
      PasteClipboard;
    kaShellFind:
      if KeysToProgram then
        Exit(False)
      else
        OpenFindDialog;
    kaShellFindNext, kaShellFindPrev:
      if KeysToProgram or (FFindLower = '') then
        Exit(False)
      else if not FindStep(MatchActiveActionIn([kcShell], KeymapLookupKey(AKey, AKeyChar), AShift) = kaShellFindNext) then
        Notice(T('ui.consoleFind.notFound', 'Not found: %s', [FFindText]));
  else
    Exit(False);
  end;
  AKey := 0;
  AKeyChar := #0;
end;

const
  /// <summary>Keys that, with Shift, move the selection cursor.</summary>
  cSelNavKeys = [vkLeft, vkRight, vkUp, vkDown, vkPrior, vkNext, vkHome, vkEnd];

function TBaseConsoleWindow.InputSelFloor(out ARow, ACol: Integer): Boolean;
var
  InCol, RefRow, RefCol, P: Integer;
begin
  Result := False;
  ARow := 0;
  ACol := 0;
  if AltScreenActive or not FHistory.GetInputCursor(ARow, InCol) then
    Exit;
  if FSelAnchorRow >= 0 then
  begin
    RefRow := FSelAnchorRow;
    RefCol := FSelAnchorCol;
  end
  else
  begin
    RefRow := FCursorRow;
    RefCol := FCursorCol;
  end;
  if RefRow <> ARow then
    Exit;
  P := FHistory.GetPromptCols(ARow);
  if RefCol < P then
    Exit;
  ACol := P;
  Result := True;
end;

function TBaseConsoleWindow.InputSelectionSpan(out AC1, AC2, AInCol: Integer): Boolean;
var
  R1, R2, C1, C2, InRow: Integer;
begin
  Result := False;
  if (FSelAnchorRow < 0) or not HasSelection or AltScreenActive then
    Exit;
  GetSelRange(R1, C1, R2, C2);
  if not FHistory.GetInputCursor(InRow, AInCol) or (R1 <> InRow) or
     (R2 <> InRow) or (C1 < FHistory.GetPromptCols(InRow)) then
    Exit;
  AC1 := C1;
  AC2 := C2;
  Result := True;
end;

function TBaseConsoleWindow.EraseInputSpan(AC1, AC2, AInCol: Integer): Boolean;
var
  Seq: string;
  K: Integer;
begin
  if ProfileUsesLineBufferedInput(ProfileId) then
  begin
    // The local edit buffer only changes at its end.
    Result := AC2 >= Length(FHistory.GetLine(FCursorRow));
    if Result then
      AppendLocalInput(StringOfChar(ProfileBackspaceChar(ProfileId), AC2 - AC1));
    Exit;
  end;
  // The shell owns line editing: move its cursor to the end of the span, then
  // backspace over it.
  Seq := '';
  for K := 1 to Abs(AC2 - AInCol) do
    if AC2 > AInCol then
      Seq := Seq + #27'[C'
    else
      Seq := Seq + #27'[D';
  SendRaw(Seq + StringOfChar(ProfileBackspaceChar(ProfileId), AC2 - AC1));
  Result := True;
end;

function TBaseConsoleWindow.HandleInputSelectionEdit(var AKey: Word;
  AShift: TShiftState; var AKeyChar: Char): Boolean;
var
  IsDel, IsChar: Boolean;
  C1, C2, InCol: Integer;
begin
  Result := False;
  IsDel := ((AKey = vkDelete) or (AKey = vkBack)) and (AShift * cKeyMods = []);
  IsChar := TKeyChord.Make(AKey, AKeyChar, AShift).IsPrintable and
    (AShift * [ssCtrl, ssAlt] = []);
  if not (IsDel or IsChar) or not InputSelectionSpan(C1, C2, InCol) or
     not EraseInputSpan(C1, C2, InCol) then
    Exit;
  ClearSelection;
  NotifyHost;
  if IsDel then
  begin
    AKey := 0;
    AKeyChar := #0;
    Result := True;
  end;
end;

procedure TBaseConsoleWindow.DropSelectionOnKey(AKey: Word; AShift: TShiftState);
begin
  if FSelAnchorRow < 0 then
    Exit;
  if AKey in [vkShift, vkControl, vkMenu, vkLWin, vkRWin, vkEscape] then
    Exit;
  if (AShift * cKeyMods = [ssShift]) and (AKey in cSelNavKeys) then
    Exit;
  ClearSelection;
  NotifyHost;
end;

procedure TBaseConsoleWindow.BeginKeyboardSelection;
var
  InRow, InCol: Integer;
begin
  // A new selection starts at the terminal's input cursor, not at the stale
  // selection cursor left from an earlier selection or search.
  if (FSelAnchorRow >= 0) or not FHistory.GetInputCursor(InRow, InCol) then
    Exit;
  FSelFromLiveTail := FHistory.FollowTail;
  ClampPos(InRow, InCol);
  FCursorRow := InRow;
  FCursorCol := InCol;
end;

function TBaseConsoleWindow.HandleSelectionKeys(var AKey: Word;
  AShift: TShiftState): Boolean;
var
  ViewH, InRow, InCol: Integer;
begin
  Result := False;
  ViewH := ViewHeight;
  if AShift * cKeyMods = [ssShift] then
  begin
    if AKey in cSelNavKeys then
      BeginKeyboardSelection;
    case AKey of
      vkLeft:  begin MoveSelCursor(0, -1, True);     AKey := 0; Exit(True); end;
      vkRight: begin MoveSelCursor(0,  1, True);     AKey := 0; Exit(True); end;
      vkUp:    begin MoveSelCursor(-1, 0, True);     AKey := 0; Exit(True); end;
      vkDown:  begin MoveSelCursor( 1, 0, True);     AKey := 0; Exit(True); end;
      vkPrior: begin MoveSelCursor(-ViewH, 0, True); AKey := 0; Exit(True); end;
      vkNext:  begin MoveSelCursor( ViewH, 0, True); AKey := 0; Exit(True); end;
      vkHome:
        begin
          if InputSelFloor(InRow, InCol) and (FCursorRow = InRow) then
            SetCursorPos(InRow, InCol, True)
          else
            SetCursorPos(FCursorRow, 0, True);
          AKey := 0; Exit(True);
        end;
      vkEnd:
        begin
          SetCursorPos(FCursorRow, Length(FHistory.GetLine(FCursorRow)), True);
          AKey := 0; Exit(True);
        end;
    end;
  end;
end;

function TBaseConsoleWindow.HandleScrollKeys(var AKey: Word;
  AShift: TShiftState): Boolean;
var
  ViewH: Integer;
begin
  Result := False;
  ViewH := ViewHeight;
  // Ctrl+Home / Ctrl+End jump to the start of the scrollback and back to the
  // live prompt, whether or not the shell is at the tail.
  if (AShift * cKeyMods = [ssCtrl]) and ((AKey = vkHome) or (AKey = vkEnd)) then
  begin
    if AKey = vkHome then
      FHistory.ScrollToStart
    else
      FHistory.ScrollToEnd;
    NotifyHost;
    AKey := 0;
    Exit(True);
  end;
  if AShift * cKeyMods = [] then
  begin
    case AKey of
      vkUp:
        begin
          FHistory.DetachTail(ViewHeight);
          FHistory.ScrollBy(-1, ViewH);
          NotifyHost;
          AKey := 0; Exit(True);
        end;
      vkDown:
        begin
          FHistory.DetachTail(ViewHeight);
          FHistory.ScrollBy(1, ViewH);
          NotifyHost;
          AKey := 0; Exit(True);
        end;
      vkPrior:
        begin
          FHistory.DetachTail(ViewHeight);
          FHistory.ScrollBy(-ViewH, ViewH);
          NotifyHost;
          AKey := 0; Exit(True);
        end;
      vkNext:
        begin
          FHistory.DetachTail(ViewHeight);
          FHistory.ScrollBy(ViewH, ViewH);
          NotifyHost;
          AKey := 0; Exit(True);
        end;
      vkHome:
        begin
          // ScrollTo keeps following the tail when there is nothing to scroll
          // back to, so the arrows keep reaching the shell.
          FHistory.ScrollTo(0, ViewH);
          NotifyHost;
          AKey := 0; Exit(True);
        end;
      vkEnd:
        begin
          FHistory.ScrollToEnd;
          NotifyHost;
          AKey := 0; Exit(True);
        end;
    end;
  end;
end;

function TBaseConsoleWindow.HandleMouseWheel(WheelDelta: Integer): Boolean;
var
  ViewH, Steps, I: Integer;
begin
  ViewH := ViewHeight;
  Steps := Max(Abs(WheelDelta) div 120, 1);
  FHistory.DetachTail(ViewHeight);
  if WheelDelta > 0 then
    for I := 1 to Steps do
      FHistory.ScrollBy(-1, ViewH)
  else
    for I := 1 to Steps do
      FHistory.ScrollBy(1, ViewH);
  NotifyHost;
  Result := True;
end;

{ ---- Mouse reports for a program -------------------------------------------- }

function TBaseConsoleWindow.ProgramWantsMouse: Boolean;
begin
  Result := (FHistory.MouseTracking <> 0) and Assigned(FPty) and FPty.IsRunning and
    not (Assigned(FDialog) and FDialog.Visible) and
    (AltScreenActive or ConsoleProgramRunning);
end;

function TBaseConsoleWindow.HandleProgramMouse(AAction: TTermMouseAction;
  AButton: TMouseButton; AShift: TShiftState; ALocalCol, ALocalRow: Integer): Boolean;
var
  Base, Col, Row: Integer;
  Inside, Release, Motion: Boolean;
  Report: string;

  function Send(ABase: Integer): Boolean;
  begin
    Result := EncodeMouseReport(ABase, AShift, Motion, Release, FHistory.MouseSgr,
      Col, Row, Report);
    if Result then
      SendRaw(Report);
  end;

begin
  Result := False;
  Release := False;
  Motion := False;
  Inside := (ALocalCol >= 1) and (ALocalCol <= TextWidth) and
    (ALocalRow >= 1) and (ALocalRow <= ViewHeight);
  Col := EnsureRange(ALocalCol, 1, Max(TextWidth, 1));
  Row := EnsureRange(ALocalRow, 1, Max(ViewHeight, 1));
  case AAction of
    tmaPress:
      begin
        if not Inside or (ssShift in AShift) or not ProgramWantsMouse then
          Exit;
        case AButton of
          TMouseButton.mbLeft: Base := 0;
          TMouseButton.mbMiddle: Base := 1;
        else
          Base := 2;
        end;
        FReportedButton := Base;
        FReportedCol := Col;
        FReportedRow := Row;
        Send(Base);
        Result := True;
      end;
    tmaRelease:
      begin
        if FReportedButton < 0 then
          Exit;
        Release := True;
        Send(FReportedButton);
        FReportedButton := -1;
        Result := True;
      end;
    tmaMove:
      begin
        if not ProgramWantsMouse then
        begin
          // The program quit while a button was held: the release has no
          // target any more.
          FReportedButton := -1;
          Exit;
        end;
        Motion := True;
        if FReportedButton >= 0 then
        begin
          // A drag; mode 1000 reports only presses and releases.
          Result := True;
          if (FHistory.MouseTracking >= 1002) and
             ((Col <> FReportedCol) or (Row <> FReportedRow)) then
          begin
            FReportedCol := Col;
            FReportedRow := Row;
            Send(FReportedButton);
          end;
        end
        else if (FHistory.MouseTracking = 1003) and Inside and not (ssShift in AShift) then
        begin
          Result := True;
          if (Col <> FReportedCol) or (Row <> FReportedRow) then
          begin
            FReportedCol := Col;
            FReportedRow := Row;
            Send(3);
          end;
        end;
      end;
    tmaWheelUp, tmaWheelDown, tmaWheelLeft, tmaWheelRight:
      begin
        if not Inside or (ssShift in AShift) or not ProgramWantsMouse then
          Exit;
        Send(64 + Ord(AAction) - Ord(tmaWheelUp));
        Result := True;
      end;
  end;
end;

{ ---- Common mouse ---------------------------------------------------------- }

function TBaseConsoleWindow.HandleCommonMouseDown(ALocalCol, ALocalRow: Integer;
  AShift: TShiftState; AScrollTopY, AScrollBottomY: Integer;
  AOnFrameClose: TProc): Boolean;
var
  W, H, ViewH, Total, Top, MaxTop, TrackH, Row, Col: Integer;
  Frame: TRectI;
begin
  Result := False;
  FMouseSelecting := False;
  W := Area.Width;
  H := Area.Height;
  if (W < 8) or (H < 4) then
    Exit;

  // Window close [x].
  if Assigned(AOnFrameClose) then
  begin
    Frame := TRectI.Make(0, 0, W - 1, H - 1);
    if WindowFrameCloseHit(Frame, ALocalCol, ALocalRow) then
    begin
      AOnFrameClose();
      Exit(True);
    end;
  end;

  // Scrollbar column.
  if ALocalCol = W - 2 then
  begin
    if (ALocalRow < AScrollTopY) or (ALocalRow > AScrollBottomY) then
      Exit;
    ViewH := ViewHeight;
    FHistory.GetScrollMetrics(ViewH, Total, Top);
    MaxTop := Max(Total - ViewH, 0);
    Result := True;
    FHistory.DetachTail(ViewHeight);
    if ALocalRow = AScrollTopY then
      FHistory.ScrollBy(-1, ViewH)
    else if ALocalRow = AScrollBottomY then
      FHistory.ScrollBy(1, ViewH)
    else if MaxTop > 0 then
    begin
      TrackH := Max(AScrollBottomY - AScrollTopY - 1, 1);
      FHistory.ScrollTo(
        Round((ALocalRow - AScrollTopY - 1) * MaxTop / Max(TrackH - 1, 1)), ViewH);
    end;
    NotifyHost;
    Exit;
  end;

  // Text cell hit.
  if not HitTextCell(ALocalCol, ALocalRow, Row, Col) then
    Exit;
  Result := True;
  if ssShift in AShift then
  begin
    FClicks.Reset;
    SetCursorPos(Row, Col, True);
  end
  else if FClicks.Hit(ALocalCol, ALocalRow) > 1 then
  begin
    // Double click = word, the next quick click = whole line; the range is
    // final, so no drag selection follows.
    SelectClickRange(Row, Col, FClicks.Count = 3);
    if not FCursorVisible then
      SetCursorVisible(True);
    Exit;
  end
  else
  begin
    FSelAnchorRow := Row;
    FSelAnchorCol := Col;
    FCursorRow    := Row;
    FCursorCol    := Col;
    if FHistory.FollowTail then
      FSelFromLiveTail := True;
    FHistory.DetachTail(ViewHeight);
    EnsureCursorVisible;
    NotifyHost;
  end;
  FMouseSelecting := True;
  if not FCursorVisible then
    SetCursorVisible(True);
end;

procedure TBaseConsoleWindow.SelectClickRange(ARow, ACol: Integer; AWholeLine: Boolean);
var
  Line: string;
  WStart, WEnd: Integer;
begin
  ClampPos(ARow, ACol);
  Line := FHistory.GetLine(ARow);
  if AWholeLine then
  begin
    WStart := 0;
    WEnd := Length(Line);
  end
  else
    TextWordRangeAt(Line, ACol, WStart, WEnd);
  FSelAnchorRow := ARow;
  FSelAnchorCol := WStart;
  FCursorRow := ARow;
  FCursorCol := WEnd;
  if FHistory.FollowTail then
    FSelFromLiveTail := True;
  FHistory.DetachTail(ViewHeight);
  EnsureCursorVisible;
  NotifyHost;
end;

function TBaseConsoleWindow.HandleCommonMouseMove(ALocalCol, ALocalRow: Integer): Boolean;
var
  Row, Col, ViewH: Integer;
begin
  Result := False;
  if not FMouseSelecting then
    Exit;
  Result := True;
  ViewH  := ViewHeight;

  if HitTextCell(ALocalCol, ALocalRow, Row, Col) then
  begin
    if (Row <> FCursorRow) or (Col <> FCursorCol) then
    begin
      if FSelAnchorRow < 0 then
      begin
        FSelAnchorRow := FCursorRow;
        FSelAnchorCol := FCursorCol;
      end;
      FCursorRow := Row;
      FCursorCol := Col;
      EnsureCursorVisible;
      NotifyHost;
    end;
    Exit;
  end;

  // Drag above/below -> auto-scroll.
  if ALocalRow < 1 then
  begin
    FHistory.DetachTail(ViewHeight);
    FHistory.ScrollBy(-1, ViewH);
    if HitTextCell(Max(ALocalCol, 1), 1, Row, Col) then
    begin
      if FSelAnchorRow < 0 then
      begin
        FSelAnchorRow := FCursorRow;
        FSelAnchorCol := FCursorCol;
      end;
      FCursorRow := Row;
      FCursorCol := Col;
    end;
    NotifyHost;
  end
  else if ALocalRow > ViewH then
  begin
    FHistory.DetachTail(ViewHeight);
    FHistory.ScrollBy(1, ViewH);
    if HitTextCell(Max(ALocalCol, 1), ViewH, Row, Col) then
    begin
      if FSelAnchorRow < 0 then
      begin
        FSelAnchorRow := FCursorRow;
        FSelAnchorCol := FCursorCol;
      end;
      FCursorRow := Row;
      FCursorCol := Col;
    end;
    NotifyHost;
  end;
end;

function TBaseConsoleWindow.HandleCommonMouseUp: Boolean;
begin
  Result          := FMouseSelecting;
  FMouseSelecting := False;
end;

end.

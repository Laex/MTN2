unit uEditorWindow;

{ MDI Editor/Viewer window: edit small text files in memory, save via async VFS.
  F4 = editable Editor; F3 = same window in ViewOnly (no mutations).
  Binary / Hex: F3 opens Hex dump when file has NULs; F4 / Ctrl+H toggles Hex<->Text.
  Far-core keys: F6 View<->Edit, F8/Shift+F8 encoding, Alt+F8 goto, Shift/Alt+F7 find,
  Ctrl+F7 replace, Ctrl+D/Y line delete, Ctrl+K to EOL, Ctrl+N blank line,
  Ctrl+Left/Right words, Ctrl+Home/End file ends, Ctrl+U clear sel.
  Clipboard Ctrl+C/X/V; Undo Ctrl+Z; Redo Ctrl+Shift+Z (Ctrl+Y = Far delete line).
  Find: F7 or / - prompt; Enter/F3 - next; Shift+F3 - previous. }

interface

uses
  System.SysUtils, System.Classes, System.UITypes, System.Math, System.Rtti,
  System.Generics.Collections,
  uTerminalTypes, uThemeTypes, uThemeDrawing, uTerminalWindow, uEditorDoc, uVfsTypes,
  uTextEncoding, uFunctionBar, uDialogHost, uDialogTypes, uDialogBuilders, uInputLine,
  uEditorUndo, uEditorSearch, uEditorHexView, uEditorPainter, uEditorLayout, uEditorDialogs,
  uEditorInput, uFilePositions, uMarkdownParser, uMarkdownIndex, uMarkdownPainter,
  uHistoryPopup, uKeymap, uStatusSegments, uPluginHighlight, uEditorLineOps, uCoreTimer, uEditorScan, uDualPanelJobRules;


const
  /// <summary>TNoticeRequest.Tag of the toast with the indexing progress.</summary>
  cIndexNoticeTag = 'editor-index';

type
  TEditorConfirm = (ecNone, ecAskSave, ecDiscardEncoding, ecClearReadOnly,
    ecOpenLink, ecNotFound, ecReplaceAsk, ecReplaceWrap, ecDownload);

  /// <summary>A step-by-step replace in progress (the Replace button of the
  /// Replace dialog): one match is shown at a time and answered with Replace,
  /// All, Skip or Cancel.</summary>
  TReplaceSession = record
    Active: Boolean;
    /// <summary>All was answered: the rest is replaced without asking.</summary>
    AllMode: Boolean;
    Forward: Boolean;
    /// <summary>The pass that went on from the other end of the text.</summary>
    Wrapped: Boolean;
    /// <summary>The undo entry of the whole session was made.</summary>
    UndoPushed: Boolean;
    /// <summary>A match was shown at least once.</summary>
    AnyMatch: Boolean;
    Find, Repl: string;
    Opts: TSearchOptions;
    Count: Integer;
    /// <summary>Where the search began (after the wrap it stops there) and
    /// where the cursor was, which is put back at the end.</summary>
    StartRow, StartCol, SavedRow, SavedCol: Integer;
    /// <summary>Where the next match is looked for from.</summary>
    PosRow, PosCol: Integer;
    MatchRow, MatchCol, MatchLen: Integer;
  end;

  TMdImageSize = record
    W, H: Integer; // pixels; 0 = unknown
  end;

  /// <summary>A viewer position: document and scroll / cursor place.</summary>
  TLinkPlace = record
    URI: string;
    TopLine, Row, Col: Integer;
  end;

  TEditorWindow = class(TTerminalWindow)
  private
    FDoc: TEditorDoc;
    /// <summary>Syntax colors of a language whose lines depend on the lines before them: the
    /// state at the start of every line, and whether lines were left plain for now.</summary>
    FHlTracker: THighlightTracker;
    FHlPending: Boolean;
    FHlRepaintQueued: Boolean;
    FHlFrameStart: UInt64;
    FHlFrameComputed: Integer;
    FURI: string;
    FViewOnly: Boolean;
    FHexMode: Boolean;
    FHexHighNibble: Boolean;
    // Body colors come from the theme, so a theme switch recolors the
    // content, not only the frame. Refreshed from Theme.ResolveEditorColors
    // at the top of every DrawContent call (cheap; mirrors how every other
    // window re-reads Theme fresh each frame rather than caching across a
    // live theme switch - see uThemeProxy.pas), so every Draw*Content /
    // DrawScrollBar / DrawFunctionKeys / DrawAppStatusLine call reached from
    // within that same DrawContent sees the current theme's colors.
    FThemeColors: TEditorThemeColors;
    // Cell-aware Markdown render mode (F3 on .md, view-only).
    // Mutually exclusive with FHexMode by construction - never both True.
    FMarkdownMode: Boolean;
    FMdFenceIdx: TMarkdownFenceIndex;
    FMdLineCache: TDictionary<Integer, TMdLine>;
    FMdLineCacheOrder: TQueue<Integer>;
    // Resolving an image ref probes the filesystem (uMarkdownParser.
    // MarkdownResolveImageFile) -- memoized by ImagePath since the same
    // image line is re-resolved on every scroll/cursor-move/redraw
    // (MapMarkdownViewToPos, EnsureMarkdownCursorVisible, DrawMarkdownContent
    // all funnel through MarkdownLineScreenRows). Cleared alongside
    // FMdLineCache wherever the document's content changes underneath it;
    // unlike FMdLineCache it does not depend on TextWidth.
    FMdImageUriCache: TDictionary<string, string>;
    // Image pixel size by resolved URI (header read, see
    // ReadImagePixelSize); (0,0) = unknown format. Cleared with the URI cache.
    FMdImageSizeCache: TDictionary<string, TMdImageSize>;
    // Table rows now bake the viewport's TextWidth into their wrapped
    // DisplayText (see FormatPipeTableLine), so a cached TMdLine is only
    // valid for the width it was built at - a resize must invalidate it.
    FMdLineCacheWidth: Integer;
    // Layout (columns, alignment, fitted widths) of the pipe-table block
    // rows were last formatted from, keyed by the block's first/last line
    // and the width it was fitted to. Measuring every cell of the block is
    // what made each new table row cost the whole block (a 256-row table:
    // ~0.6 s to show all of it); with this each row costs itself. Reset with
    // FMdLineCache (FMdTableLayoutStart := -1).
    FMdTableLayoutStart, FMdTableLayoutEnd, FMdTableLayoutWidth: Integer;
    FMdTableLayout: TMdTableLayout;
    // Last FDoc.ContentGen this window's markdown caches were built against
    // - a live reload (FDoc's own file-watcher) bumps ContentGen without
    // going through Open, so DocChanged compares against this to know when
    // the fence index / line cache now point at stale content.
    FLastMdContentGen: Cardinal;
    // True only while DrawMarkdownContent has an active Overlay request for
    // an image line in the current viewport - read by uMainForm.FormPaint
    // (MarkdownImageOverlayVisible) to decide whether to run the Overlay
    // Canvas pass for this window, mirroring TDualPanelWindow.QuickViewVisible.
    FMdOverlayShowing: Boolean;
    // Handle of the plugin picture this window shows (uPluginSurface); 0 = a
    // text document. FSurfaceGen is the frame last given to the Overlay.
    FSurfaceHandle: Integer;
    FSurfaceGen: Cardinal;
    FSurfaceOverlayShown: Boolean;
    // The document was being saved at the last DocChanged (to see a save finish).
    FWasSaving: Boolean;
    // A "doc.changed" event is queued (edits of one command are sent as one).
    FChangedEventQueued: Boolean;
    FEmbedded: Boolean;
    // F1 Help window (uHelpViewer): fbcHelp chrome, "Help" title, no saved
    // file position (the host positions the topic itself).
    FHelpMode: Boolean;
    // Ctrl+Q text Quick View (uQuickTextView): content only -- no frame,
    // F-keys or status line (the panel keeps its own frame), no caret, no
    // saved file position, Markdown images as text placeholders (the image
    // Overlay belongs to the picture Quick View).
    FChromeless: Boolean;
    // A toast with the indexing progress is up (the status line is hidden).
    FIndexNoticeShown: Boolean;
    FTopLine: Integer;
    /// <summary>Markdown view only: screen row inside FTopLine's wrapped
    /// rows where the view starts, so scrolling goes by rows, not paragraphs.</summary>
    FTopSubRow: Integer;
    FLeftCol: Integer; // Horizontal offset in display cells.
    FMaxCells, FWidestLine, FWidthNext, FWidthTabSize: Integer;
    FWidthTimer: TCoreTimer;
    FScrollHorizontal: Boolean;
    FCursorRow: Integer;
    FCursorCol: Integer;
    FSelAnchorRow: Integer; // -1 = no selection
    FSelAnchorCol: Integer;
    // A rectangular block: rows between the anchor row and the cursor row,
    // character columns between the anchor column and FBlockCol. FBlockCol
    // may lie past the end of a short line; FCursorCol never does.
    FColumnMode: Boolean;
    FBlockCol: Integer;
    FCursorVisible: Boolean;
    FAlive: Boolean;
    FLife: ILifeFlag;
    FConfirm: TEditorConfirm;
    // Repaints a loading window, so the bar of a load of unknown size moves
    // and the rate stays current between progress reports.
    FLoadAnim: TCoreTimer;
    FScan: TEditorScan;
    FLoadAnimPhase: Integer;
    FPendingEncoding: TTextFileEncoding;
    FDialog: TDialogHost;
    // The open dialog is the progress window of the running pass.
    FScanDialog: Boolean;
    FCloseAfterSave: Boolean;
    FUndoBuffer: TEditorUndoBuffer;
    FCoalesceInsert: Boolean;
    // Incremental search: the text typed so far, where Esc returns to, and
    // where the next search starts.
    FIncActive: Boolean;
    FIncText: string;
    FIncHomeRow, FIncHomeCol: Integer;
    FIncFromRow, FIncFromCol: Integer;
    // Line drawing: 0 off, 1 single lines, 2 double lines.
    FDrawStyle: Integer;
    /// <summary>Text of the last search, which F3 / Shift+F3 look for again.
    /// The Find and Replace dialogs fill it; when nothing was searched in this
    /// editor yet it starts from the latest saved search (uDialogHistory
    /// 'editfind').</summary>
    FFindText: string;
    FFindStatus: string;
    FStatusSegs: TArray<string>;
    FStatusKinds: TArray<TStatusSegKind>;
    FRepl: TReplaceSession;
    FMouseSelecting: Boolean;
    FScrollHit: TScrollBarHit;
    FScrollStartRow, FScrollStartTop: Integer;
    FScrollTimer: TCoreTimer;
    // Markdown link under a plain mouse press; the release on the same link
    // (no drag selection in between) follows it.
    FPressLink: string;
    // Local Markdown links followed in the Viewer: where Back returns to, and
    // the anchor / place to apply once the target document is ready.
    FLinkHistory: TList<TLinkPlace>;
    FPendingAnchor: string;
    FPendingPlace: TLinkPlace;
    FHasPendingPlace: Boolean;
    FClicks: TMouseClickCounter; // double = word, triple = line
    FWordWrap, FOtherWrap: Boolean;
    FViewerWrapChange, FEditorWrapChange: TFileWordWrap;
    FWrapEndRow, FWrapEndCol: Integer;
    FWrapTabWidth, FWrapViewWidth, FWrapViewHeight: Integer;
    FShowMarks: Boolean;
    // Prefix sums of wrapped screen rows per logical line (length = LineCount + 1)
    // for O(1) total row count and O(log N) display-row mapping.
    FWrapPrefix: TArray<Integer>;
    FWrapCacheW: Integer;
    FWrapCacheGen: Cardinal;
    FWrapCacheLines: Integer;
    FWrapCacheStreaming: Boolean;
    /// <summary>Follow mode (viewer only): the cursor stays on the last line
    /// of a file that grows; FFollowLines is the line count it last saw.</summary>
    FFollow: Boolean;
    FFollowLines: Integer;
    FPositionRestored: Boolean;
    FPositionPendingIndex: Boolean;
    FOnCloseRequest: TNotifyEvent;
    FOnContentChanged: TNotifyEvent;
    FDialogs: TEditorDialogController;
    FKeymapHost: TEditorKeymapHost;
    function WrapActive: Boolean;
    function WrapCaretOffset: Integer;
    function SoftRowStart(const ALine: string): Integer;
    function WrapHit(ARow, AStart, ACell: Integer): Integer;
    procedure EnsureWrapPrefix(ATextW: Integer);
    procedure BindKeymapHost;
    procedure SaveDoc;
    function FindNeedleEmpty: Boolean;
    function EditorIsViewOnly: Boolean;
    function EditorIsMarkdownMode: Boolean;
    procedure FindNextOrPrev(AForward: Boolean);
    procedure GotoFileHome(AExtendSel: Boolean);
    procedure GotoFileEnd(AExtendSel: Boolean);
    procedure GotoLineHome(AExtendSel: Boolean);
    procedure GotoLineEnd(AExtendSel: Boolean);
    procedure RestoreSavedPosition;
    procedure ApplyPendingLinkPlace;
    procedure SaveCurrentPosition;
    procedure DocChanged(Sender: TObject);
    procedure UpdateIndexNotice;
    procedure NotifyHost;
    function ModeTitle: string;
    function CanEdit: Boolean;
    function TryUnlockEdit: Boolean;
    procedure OfferClearReadOnly;
    procedure OfferDownload;
    procedure LoadAnimTick(Sender: TObject);
    procedure HexTypeChar(ACh: Char);
    procedure HexDeleteAtCursor(ABackspace: Boolean);
    procedure HexInsertZero;
    function ChromeContext: TFunctionBarContext;
    function ViewHeight: Integer;
    function TextWidth: Integer;
    function ContentRowCount: Integer;
    function GetWrappedRowCount(ATextW: Integer): Integer;
    function MapDisplayRowToLine(ADisplayRow, ATextW: Integer; out ALineIdx, ACharOffset: Integer): Boolean;
    function MapLineToDisplayRow(ALineIdx, ACharOffset, ATextW: Integer): Integer;
    function MarkdownLineScreenRows(ALineIdx, ATextW, ARemainRows: Integer): Integer;
    function MarkdownTopSubRow: Integer;
    function MarkdownCursorChunk(ALineIdx, ACol, ATextW: Integer): Integer;
    function MarkdownChunkCount(ALineIdx, ATextW: Integer): Integer;
    procedure ScrollMarkdownRows(ADelta: Integer);
    procedure MoveMarkdownCursorRows(ARowDelta, ATextW: Integer);
    function MapMarkdownViewToPos(AViewRow, AViewCol: Integer;
      out ALineIdx, ACol: Integer): Boolean;
    procedure ToggleWordWrap;
    procedure ToggleFollow;
    procedure StopFollow;
    procedure LeaveFollowIfMoved(ARow: Integer);
    procedure UpdateFollow;
    function HexBytesPerRow: Integer;
    function HexRowCount: Integer;
    function FormatHexLine(ARow: Integer): string;
    procedure DrawHexContent;
    function IsMarkdownFile: Boolean;
    function GetMdLine(ALineIdx: Integer): TMdLine;
    procedure CacheMdLine(AIndex: Integer; const AValue: TMdLine);
    function MarkdownWrapStarts(const ALine: TMdLine; ATextW: Integer): TArray<Integer>;
    function ResolveMarkdownImageUri(const AImagePath: string): string;
    /// <summary>Screen block for a standalone image. The image is shown at
    /// its own pixel size, or at the size the line requests (ReqW/ReqH,
    /// pixels); when that is wider than the text area (ATextW) it shrinks
    /// proportionally to it. Rows follow from the result and are capped to
    /// AViewH (the width then shrinks to keep the proportions). AScale is
    /// the device-pixel scale to draw at (0 when the image size is unknown).</summary>
    function MarkdownImageBlock(const AImageUri: string; AReqW, AReqH, ATextW, AViewH: Integer;
      out ACols: Integer; out AScale: Single): Integer;
    procedure DrawMarkdownContent;
    procedure LeaveMarkdownOverlay;
    /// <summary>Plugin picture tab (uPluginSurface): the frame, drawn through
    /// the Media Overlay, in place of a document.</summary>
    procedure DrawSurfaceContent;
    procedure DrawLoadingProgress;
    function SurfaceInput(AKey: Word; AShift: TShiftState; AKeyChar: Char): Boolean;
    procedure EnsureMarkdownCursorVisible(AViewH, ATextW: Integer);
    procedure EnsureCursorVisible;
    procedure ClampCursor;
    procedure ClampDocPos(var ARow, ACol: Integer);
    function HitTextCell(ALocalCol, ALocalRow: Integer;
      out ARow, ACol: Integer): Boolean;
    procedure SetCursorPos(ARow, ACol: Integer; AExtendSel: Boolean);
    procedure SelectClickRange(ARow, ACol: Integer; AWholeLine: Boolean);
    procedure RequestClose;
    procedure ForceClose;
    procedure SaveAndMaybeClose;
    procedure DialogChanged(Sender: TObject);
    function FrameBorderColor: TAlphaColor;
    procedure DrawWindowBottomBorder(AY, AWidth: Integer);
    procedure DrawFunctionKeys(AY, AWidth: Integer);
    procedure DrawAppStatusLine(AY, AWidth: Integer);
    function PlainTextScroll: Boolean;
    function MaxLeft: Integer;
    procedure MeasureLine(AIndex: Integer; const ALine: string);
    procedure ScanWidths(Sender: TObject);
    procedure DrawHorizontalBar(AY: Integer);
    procedure ScrollArrow;
    procedure DrawScrollBar;
    function ContentBottomRow: Integer;
    procedure ScrollBy(ADelta: Integer);
    procedure StopScrollBar;
    procedure ScrollArrowTick(Sender: TObject);
    procedure ScrollToBarRow(ARow: Integer);
    procedure ScrollTo(ATop: Integer);
    procedure ClearSelection;
    procedure EnsureSelAnchor;
    procedure GetSelRange(out ARow1, ACol1, ARow2, ACol2: Integer);
    procedure GetBlockRect(out ARow1, ACol1, ARow2, ACol2: Integer);
    /// <summary>Removes the block's text. AKeepCaret leaves an empty block over
    /// the same rows so that typing goes on in every row.</summary>
    function DeleteBlock(AKeepCaret: Boolean): Boolean;
    procedure TypeIntoBlock(const AText: string);
    procedure EraseInBlock(ABackspace: Boolean);
    procedure InsertBlockText(const AText: string);
    procedure SetBlockCaret(ACol: Integer);
    /// <summary>Keeps the block text so that pasting it again goes in as a block.</summary>
    procedure RememberBlockClip;
    function VirtualColAt(ALocalCol, ARow: Integer): Integer;
    function BlockAllowed: Boolean;
    procedure MoveBlockCursor(ARowDelta, AColDelta: Integer);
    function SelectedText: string;
    /// <summary>The text cursor columns count in: the displayed text in the
    /// Markdown view (marks hidden, table rows padded), the source line otherwise.</summary>
    function CursorLineText(ALineIdx: Integer): string;
    /// <summary>The text of line ALineIdx, empty when there is no such line.</summary>
    function DocLineOrEmpty(ALineIdx: Integer): string;
    function DeleteSelection: Boolean;
    procedure SelectAll;
    function IsCellSelected(ARow, ACol: Integer): Boolean;
    procedure PaintVisibleSelection(AY, ALineIdx, AAbsBase: Integer; const AVis: string);
    /// <summary>Selection colors for a plain-text row in which a wide character
    /// takes two cells; AVis starts at character AAbsBase of line ALineIdx.</summary>
    procedure PaintTextSelection(AY, ALineIdx, AAbsBase: Integer; const AVis: string;
      ATextW, AOrigin, APad: Integer);
    procedure MoveCursor(ARowDelta, AColDelta: Integer; AExtendSel: Boolean = False);
    procedure PageCursor(ADown, AExtendSel: Boolean);
    procedure MoveWord(AForward: Boolean; AExtendSel: Boolean);
    procedure GotoLine(ALine1Based: Integer);
    procedure ToggleViewMode;
    procedure RequestEncoding(AEncoding: TTextFileEncoding; ARedecode: Boolean);
    procedure CycleEncoding;
    /// <summary>Clears the line if it's the only one, else deletes it and
    /// clamps the cursor row/col - the shared tail of DeleteCurrentLine and
    /// CutSelectionOrLine's no-selection path. Caller must PushUndo (and
    /// copy to clipboard, for Cut) first.</summary>
    procedure RemoveCurrentLine;
    procedure DeleteCurrentLine;
    procedure DeleteToEndOfLine;
    procedure InsertBlankLineBelow;
    /// <summary>The lines a whole-line command works on: those the selection
    /// touches (not a last line it only enters at column 0), or the whole
    /// file without a selection. False when the document cannot take it.</summary>
    function LineCommandRange(out AFrom, ATo: Integer): Boolean;
    /// <summary>Replaces lines AFrom..ATo with ANew as one undo step; a
    /// selection stays on the resulting lines.</summary>
    procedure ApplyLineCommand(AFrom, ATo: Integer; const ANew: TArray<string>);
    procedure ReflowLines(AWidth: Integer);
    procedure ReplaceInDocument(const AFind, AReplace: string; AAll: Boolean);
    procedure BeginReplaceSession(const AFind, AReplace: string);
    /// <summary>Looks for the next match from FRepl.Pos and asks about it (or
    /// replaces it when All was answered); at the end of the text asks to go
    /// on from the other end, then finishes.</summary>
    procedure ReplaceNextMatch;
    function ReplaceCanWrap: Boolean;
    procedure ReplaceAsk;
    procedure ReplaceAskCommand(const AControlId: string);
    procedure ReplaceWrapAsk;
    procedure ReplaceCurrentMatch;
    procedure ReplaceSkipMatch;
    procedure EndReplaceSession;
    /// <summary>The line of the match cut to the room of the question: the text
    /// before the match, the match and the text after it.</summary>
    procedure ReplaceContext(ARow, ACol, ALen: Integer; out APre, AHit, APost: string);
    procedure SearchMessage(const AMessage, ADetails: string);
    procedure InsertChar(ACh: Char);
    /// <summary>Puts AText (LF or CRLF line breaks) at the cursor, replacing the
    /// selection, as one undo step. The caller has checked CanEdit.</summary>
    procedure InsertText(const AText: string);
    /// <summary>Recolors the cells of row ARow with the spans a plugin highlighter gives for
    /// ALine; AFirstChar is the 1-based index in ALine of the first visible character.</summary>
    procedure ApplyHighlight(ARow: Integer; const ALine: string; AFirstChar, AWidth: Integer;
      AHighlightId, ALineIdx, AOrigin, APad: Integer);
    procedure SyncHighlightTracker(AHighlightId: Integer);
    function LineHighlight(AHighlightId, ALineIdx: Integer; const ALine: string;
      out ASpans: THighlightSpans): Boolean;
    procedure QueueHighlightRepaint;
    procedure DoBackspace;
    procedure DoDelete;
    procedure DoEnter;
    procedure ClearHistory;
    /// <summary>Fills an empty Find field with the latest saved search.</summary>
    procedure SeedFindFromHistory;
    procedure PushUndo;
    procedure ApplySnapshot(const AEntry: TEditorUndoEntry);
    procedure BreakInsertCoalesce;
    function ClipboardGetText: string;
    procedure ClipboardSetText(const AText: string);
    procedure FindMatch(AForward: Boolean);
    procedure HexFindMatch(AForward: Boolean);
    /// <summary>Selects what a search found.</summary>
    procedure SelectHit(const AHit: TSearchResult);
    procedure StartReplaceAll(const AFind, AReplace: string);
    procedure ApplyReplaceAll(const ARows: TArray<Integer>;
      const ALines: TArray<string>; AChanged, ACount: Integer; const AFind: string);
    /// <summary>The walk from FRepl.Pos on to the next match.</summary>
    function ReplaceWalk: TSearchWalk;
    /// <summary>False for a match the wrapped pass has already looked at.</summary>
    function ReplaceHitCounts(const AHit: TSearchResult): Boolean;
    procedure ReplaceFound(const AHit: TSearchResult);
    procedure ReplaceCancelled;
    /// <summary>Drops a search or replace in progress without a word: the text
    /// it walks is going away.</summary>
    procedure AbortScan;
    procedure SyncScanDialog;
    /// <summary>The word under the cursor (Word button of the Find dialogs).</summary>
    function WordAtCursor: string;
    /// <summary>First line of the selection, or the current line when nothing
    /// is selected (Selection button of the Find dialogs).</summary>
    function SelectionForSearch: string;
    /// <summary>Says why a regular expression cannot be searched.</summary>
    procedure BadPatternMessage(const AError: string);
  protected
    procedure DrawContent; override;
  public
    constructor Create(const ATheme: IThemeRenderer; AId: Cardinal);
    destructor Destroy; override;
    procedure RebuildBuffer; override;
    procedure Open(const AURI: string; AViewOnly: Boolean = False);
    /// <summary>Shows plugin picture AHandle (uPluginSurface) instead of a document.</summary>
    procedure OpenSurface(AHandle: Integer);
    /// <summary>The plugin API of the document (uPluginServices): a JSON
    /// description, text by kind (0 selection, 1 all, 2 cursor line), replacing
    /// it as one undo step, moving the cursor. False for a document that has no
    /// such text (loading, hex view, plugin picture) or cannot be edited.</summary>
    /// <summary>True while the document is being read or written, so it does not
    /// take input yet.</summary>
    function PluginDocBusy: Boolean;
    function PluginDocInfoJson: string;
    function PluginDocGetText(AWhat: Integer; out AText: string): Boolean;
    function PluginDocReplace(AWhat: Integer; const AText: string): Boolean;
    function PluginDocSetCursor(ARow, ACol: Integer): Boolean;
    function PluginDocSetSelection(ARow1, ACol1, ARow2, ACol2: Integer): Boolean;
    function PluginDocLine(AIndex: Integer; out AText: string): Boolean;
    property SurfaceHandle: Integer read FSurfaceHandle;
    /// <summary>The plugin picture fills the whole window (no frame, key bar or status line).</summary>
    function IsSurfaceFullscreen: Boolean;
    /// <summary>The background of the area around a plugin picture.</summary>
    function SurfaceBackground: TAlphaColor;
    /// <summary>The cells (compositor-absolute, inclusive) the plugin picture is shown in.</summary>
    function SurfaceBounds(out ABounds: TRectI): Boolean;
    procedure BeginClose;
    /// <summary>Blit this editor into a Dual Panel workspace. ADestLeft/Top
    /// are window-local cells in ADest; AAbsLeft/Top are the same origin in
    /// compositor (absolute) cells so Markdown Overlay bounds match the
    /// pixels FormPaint uses.</summary>
    procedure PaintEmbedded(const ADest: TTerminalGrid;
      ADestLeft, ADestTop, AWidth, AHeight, AAbsLeft, AAbsTop: Integer);
    function TabCaption: string;
    function IsDirty: Boolean;
    function HandleStatusLineClick(ALocalCol: Integer; AShift: TShiftState): Boolean;
    function HandleFunctionBarClick(ALocalCol: Integer;
      AShift: TShiftState): Boolean;
    function HandleClick(ALocalCol, ALocalRow: Integer;
      AShift: TShiftState = []): Boolean;
    function HandleMouseDown(ALocalCol, ALocalRow: Integer;
      AShift: TShiftState): Boolean;
    function HandleMouseMove(ALocalCol, ALocalRow: Integer): Boolean;
    function HandleMouseUp: Boolean;
    function HandleInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean; override;
    /// <summary>Keymap contexts this document looks keys up in (Markdown /
    /// Viewer or Editor / Document), most specific first.</summary>
    function KeymapChain: TArray<TKeymapContext>;
    procedure ToggleHexMode;
    procedure ToggleMarkdownMode;
    function MarkdownImageOverlayVisible: Boolean;
    procedure OpenGotoDialog;
    procedure OpenFindDialog;
    procedure OpenReplaceDialog;
    procedure OpenEncodingDialog;
    procedure UndoEdit;
    procedure RedoEdit;
    /// <summary>Whole-line commands on the selected lines (the whole file
    /// without a selection); no-ops while the document cannot be edited.</summary>
    procedure SortLines(AAscending: Boolean);
    procedure UniqueLines;
    procedure ShiftLines(AToRight: Boolean);
    procedure OpenReflowDialog;
    /// <summary>Sets or clears the bookmark of the cursor line.</summary>
    procedure ToggleBookmark;
    /// <summary>Moves the cursor to the next / previous bookmark, wrapping around.</summary>
    procedure GotoBookmark(AForward: Boolean);
    /// <summary>Dialog with the bookmarks (line number and text); Enter goes to one.</summary>
    procedure OpenBookmarkList;
    /// <summary>Auto-indent on Enter on / off (GEditorAutoIndent, kept in the session).</summary>
    procedure ToggleAutoIndent;
    /// <summary>Upper case, lower case and title case in turn for the
    /// selection (a block too) or the word under the cursor.</summary>
    procedure ChangeCase;
    /// <summary>Aligns the selected lines (the paragraph around the cursor
    /// without a selection) within the width of the widest one.</summary>
    procedure AlignLines(AMode: TAlignMode);
    /// <summary>Typing past the Format text width breaks the line at the last
    /// space (GEditorAutoWrap, kept in the session).</summary>
    procedure ToggleAutoWrap;
    procedure ToggleSoftWrap;
    procedure StartIncSearch;
    procedure ToggleDrawLines;
    procedure WrapLongLine;
    procedure IncSearchFind(AForward: Boolean; AFromCursor: Boolean);
    procedure EndIncSearch(AAccept: Boolean);
    function IncSearchInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    procedure DrawMark(ARow, ACol, ASide: Integer);
    procedure DrawStep(ASide: Integer);
    function DrawInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    procedure CopySelectionOrLine;
    procedure CutSelectionOrLine;
    procedure PasteText;
    procedure ToggleMarks;
    property ShowMarks: Boolean read FShowMarks;
    function MenuDocReady: Boolean;
    function MenuCanEdit: Boolean;
    function MenuHexBinaryLocked: Boolean;
    function MenuCanUndo: Boolean;
    function MenuCanRedo: Boolean;
    function HasSelection: Boolean;
    /// <summary>True while the selection is a rectangular block.</summary>
    function ColumnBlockActive: Boolean;
    /// <summary>The selected text; in the Markdown view it is the displayed text.</summary>
    function SelectionText: string;
    // Help viewer API (uHelpViewer). Positions are line index / display
    // column in Markdown mode.
    function DocReady: Boolean;
    function LineCount: Integer;
    function LineText(AIndex: Integer): string;
    /// <summary>Nothing searched for yet (the Find dialog never took text).</summary>
    function SearchEmpty: Boolean;
    procedure GetViewPos(out ATopLine, ARow, ACol: Integer);
    procedure SetViewPos(ATopLine, ARow, ACol: Integer);
    /// <summary>Target of the Markdown link under the cursor.</summary>
    function LinkAtCursor(out ATarget: string): Boolean;
    /// <summary>Target of the Markdown link at a document position.</summary>
    function LinkAtPos(ARow, ACol: Integer; out ATarget: string): Boolean;
    /// <summary>True when the mouse press and release made no selection, or
    /// only a one-cell jitter on one row: still a click, not a drag.</summary>
    function IsClickNotDrag: Boolean;
    /// <summary>Selects the next/previous Markdown link (wrapping around the
    /// document) and puts the cursor on its first character.</summary>
    function SelectMarkdownLink(AForward: Boolean): Boolean;
    /// <summary>ATarget carries a URI scheme ("https:", "mailto:", ...) --
    /// not a local topic / file / "#anchor".</summary>
    class function IsExternalLink(const ATarget: string): Boolean; static;
    /// <summary>GitHub-style heading anchor: lower case, spaces to '-',
    /// punctuation dropped.</summary>
    class function HeadingSlug(const AHeading: string): string; static;
    /// <summary>Line of the "# heading" or "<!--id-->" marker named AAnchor;
    /// -1 if none.</summary>
    function FindAnchorLine(const AAnchor: string): Integer;
    /// <summary>Follows a local Markdown link ("file.md", "file.md#anchor",
    /// "#anchor") in this window, remembering the place for Back.</summary>
    procedure FollowLocalLink(const ATarget: string);
    /// <summary>Returns to the document / place before the last followed
    /// local link; False if there is none.</summary>
    function LinkGoBack: Boolean;
    /// <summary>Asks whether to open AUrl and, on OK, hands it to the OS
    /// default handler (the browser for http/https).</summary>
    procedure OpenExternalLink(const AUrl: string);
    /// <summary>A modal dialog (e.g. the open-link question) owns the input.</summary>
    function DialogOpen: Boolean;
    /// <summary>Help topic of the editor's open dialog ('' = none).</summary>
    function DialogHelpTopic: string;
    procedure NotFoundMessage(const ANeedle: string);
    property HelpMode: Boolean read FHelpMode write FHelpMode;
    property Chromeless: Boolean read FChromeless write FChromeless;
    /// <summary>Drops the document (cancels a load in flight, stops the file
    /// watcher) without firing OnCloseRequest. Open starts a new one.</summary>
    procedure CloseDocument;
    procedure ScrollLines(ADelta: Integer);
    function HandleMouseWheel(AWheelDelta: Integer): Boolean;
    /// <summary>Scrolls by a navigation key (arrows, PgUp/PgDn, Home/End) without
    /// moving a cursor; False for any other key.</summary>
    function ScrollKey(AKey: Word; AShift: TShiftState): Boolean;
    property URI: string read FURI;
    property ViewOnly: Boolean read FViewOnly;
    property HexMode: Boolean read FHexMode;
    /// <summary>A search or replace is going on; Esc stops it and the text
    /// takes no edits meanwhile.</summary>
    function Searching: Boolean;
    /// <summary>The view follows the end of a growing file.</summary>
    property Following: Boolean read FFollow;
    property MarkdownMode: Boolean read FMarkdownMode;
    /// <summary>Turns soft wrapping on or off.</summary>
    procedure SetWordWrap(AOn: Boolean);
    property Embedded: Boolean read FEmbedded write FEmbedded;
    property OnCloseRequest: TNotifyEvent read FOnCloseRequest write FOnCloseRequest;
    property OnContentChanged: TNotifyEvent read FOnContentChanged write FOnContentChanged;
    procedure SetCursorVisible(AVisible: Boolean);
    property CursorVisible: Boolean read FCursorVisible;
  end;

implementation

uses
  System.IOUtils, System.StrUtils, uClipboardService,
  System.JSON, uOverlayRenderer, uImageInfo, uPluginSurface, uPluginServices, uStrings, uDialogHistory, uDialogResources, uNotice,
  uShellAssoc, uKeyChord, uChromeRows, uCharWidth, uDisplaySettings,
  uFileFind, System.Character;

const
  /// <summary>How often a loading window repaints itself.</summary>
  cLoadAnimMs = 100;

const
  /// <summary>uDialogHistory key of the Find dialog; replace.json's Find field
  /// uses the same one.</summary>
  cEditFindHistory = 'editfind';

const
  cMaxUndo     = 100;
  // Rows reserved for a standalone "![alt](path)" image line when
  // its extension/path resolve to something the Overlay can preview - the
  // one deliberate break from "one source line = one screen line" (see
  // uMarkdownParser header), because a 1-cell-tall image isn't useful.
  cMdImageRows = 8;
  cMdLineCacheCap = 4000; // mirrors TEditorDoc.cStreamCacheCap
  cMdTableMaxRows = 256;

constructor TEditorWindow.Create(const ATheme: IThemeRenderer; AId: Cardinal);
begin
  inherited Create(ATheme, AId);
  FAlive := True;
  FLife := NewLifeFlag;
  FDoc := TEditorDoc.Create;
  FDoc.AskBeforeDownload := True;
  FDoc.OnChanged := DocChanged;
  FLoadAnim := TCoreTimer.Create(nil);
  FLoadAnim.Enabled := False;
  FLoadAnim.Interval := cLoadAnimMs;
  FLoadAnim.OnTimer := LoadAnimTick;
  FWidthTimer := TCoreTimer.Create;
  FWidthTimer.Enabled := False;
  FWidthTimer.Interval := 30;
  FWidthTimer.OnTimer := ScanWidths;
  FScrollTimer := TCoreTimer.Create;
  FScrollTimer.OnTimer := ScrollArrowTick;
  FScan := TEditorScan.Create(
    procedure begin SyncScanDialog; end);
  FDialog := TDialogHost.Create(ATheme);
  FDialog.OnChanged := DialogChanged;
  FUndoBuffer := TEditorUndoBuffer.Create;
  FSelAnchorRow := -1;
  FSelAnchorCol := 0;
  FViewOnly := False;
  FHexMode := False;
  FMarkdownMode := False;
  FMdFenceIdx := TMarkdownFenceIndex.Create;
  FMdLineCache := TDictionary<Integer, TMdLine>.Create;
  FMdTableLayoutStart := -1;
  FMdLineCacheOrder := TQueue<Integer>.Create;
  FMdImageUriCache := TDictionary<string, string>.Create;
  FMdImageSizeCache := TDictionary<string, TMdImageSize>.Create;
  FLinkHistory := TList<TLinkPlace>.Create;
  FMdLineCacheWidth := -1;
  FLastMdContentGen := 0;
  FMdOverlayShowing := False;
  FFindText := '';
  FFindStatus := '';
  FRepl := Default(TReplaceSession);
  FMouseSelecting := False;
  FEmbedded := False;
  Title := T('ui.window.editor', 'Editor');
  FConfirm := ecNone;
  FDialogs := TEditorDialogController.Create(FDialog,
    procedure begin NotifyHost; end,
    procedure begin FConfirm := ecNone; end,
    procedure begin SaveAndMaybeClose; end,
    procedure begin ForceClose; end,
    procedure(ALine: Integer) begin GotoLine(ALine); end,
    procedure(AWidth: Integer) begin ReflowLines(AWidth); end,
    procedure
    begin
      FDoc.ApplyEncoding(FPendingEncoding, True);
      FHexMode := False;
      ClampCursor;
      EnsureCursorVisible;
      Title := ModeTitle + ' - ' + ExtractFileName(FDoc.Path);
    end,
    procedure(AEnc: TTextFileEncoding) begin RequestEncoding(AEnc, True); end,
    procedure(const AFind, ARepl: string; AAll: Boolean)
    begin
      ReplaceInDocument(AFind, ARepl, AAll);
    end,
    procedure(const AFind: string)
    begin
      FFindText := AFind;
      FindMatch(True);
    end,
    function: string
    begin
      Result := WordAtCursor;
    end,
    function: string
    begin
      Result := SelectionForSearch;
    end);
  BindKeymapHost;
end;

procedure TEditorWindow.RebuildBuffer;
var
  Local: TRectI;
begin
  if not FEmbedded then
  begin
    inherited;
    Exit;
  end;
  // Embedded under Dual Panel menu/tabs: still draw a full double-line frame
  // (top + left/right). Bottom of the frame is overwritten by F-keys/status;
  // DrawWindowBottomBorder closes the text area above chrome.
  if (Area.Width < 2) or (Area.Height < 2) then
  begin
    FNeedRebuild := False;
    Exit;
  end;
  Local := TRectI.Make(0, 0, Area.Width - 1, Area.Height - 1);
  ClearBodyBuffer;
  if Assigned(Theme) and not FChromeless and not IsSurfaceFullscreen then
    Theme.DrawWindowFrame(Buffer, Local, Title, WidgetState);
  DrawContent;
  FNeedRebuild := False;
end;

procedure TEditorWindow.PaintEmbedded(const ADest: TTerminalGrid;
  ADestLeft, ADestTop, AWidth, AHeight, AAbsLeft, AAbsTop: Integer);
var
  X, Y, DstX, DstY: Integer;
begin
  FEmbedded := True;
  if (AWidth < 2) or (AHeight < 2) then
    Exit;
  // Overlay Request uses Area as compositor cells (same as Quick View's
  // DualPanel.Area + panel inset). Dest blit stays window-local.
  Area := TRectI.Make(AAbsLeft, AAbsTop, AAbsLeft + AWidth - 1, AAbsTop + AHeight - 1);
  IsFocused := True;
  if FNeedRebuild then
    RebuildBuffer;
  for Y := 0 to High(FBuffer) do
  begin
    // Chromeless: the outer ring is the host panel's own frame -- leave it.
    if FChromeless and ((Y = 0) or (Y = High(FBuffer))) then
      Continue;
    DstY := ADestTop + Y;
    if (DstY < 0) or (DstY > High(ADest)) then
      Continue;
    for X := 0 to High(FBuffer[Y]) do
    begin
      if FChromeless and ((X = 0) or (X = High(FBuffer[Y]))) then
        Continue;
      DstX := ADestLeft + X;
      if (DstX < 0) or (DstX > High(ADest[DstY])) then
        Continue;
      ADest[DstY][DstX] := FBuffer[Y][X];
    end;
  end;
end;

function TEditorWindow.TabCaption: string;
var
  Name: string;
begin
  if FSurfaceHandle <> 0 then
    Exit(SurfaceTitle(FSurfaceHandle));
  Name := ExtractFileName(FDoc.Path);
  if Name = '' then
    Name := FileUriTitle(FURI);
  if Name = '' then
    Name := ModeTitle;
  if (not FViewOnly) and FDoc.Dirty then
    Result := '*' + Name
  else
    Result := Name;
end;

function TEditorWindow.IsDirty: Boolean;
begin
  Result := (not FViewOnly) and FDoc.Dirty;
end;

procedure TEditorWindow.BeginClose;
begin
  RequestClose;
end;

function TEditorWindow.ModeTitle: string;
begin
  if FHelpMode then
    Result := T('ui.window.help', 'Help')
  else
    Result := EditorModeTitle(FHexMode, FMarkdownMode, FViewOnly);
end;

function TEditorWindow.CanEdit: Boolean;
begin
  if Searching then
    Result := False
  else if FHexMode then
    Result := EditorCanHexEdit(FViewOnly, FDoc.Ready, FDoc.ReadOnly,
      FDoc.Saving, FDoc.Loading)
  else
    Result := EditorCanEdit(FViewOnly, FHexMode, FMarkdownMode, FDoc.Binary,
      FDoc.Ready, FDoc.ReadOnly, FDoc.Saving, FDoc.Loading);
end;

function TEditorWindow.TryUnlockEdit: Boolean;
begin
  Result := CanEdit;
  if Result or FViewOnly or Searching or (not FDoc.Ready) then
    Exit;
  if FDoc.Streaming then
  begin
    Result := FDoc.TryPromoteStreaming;
    if Result and FDoc.Binary then
      FHexMode := True;
    NotifyHost;
    Exit;
  end;
  if FDoc.ReadOnly and (not HasArchiveChain(FDoc.URI)) then
  begin
    OfferClearReadOnly;
    Exit;
  end;
end;

procedure TEditorWindow.OfferClearReadOnly;
begin
  if FConfirm <> ecNone then
    Exit;
  FConfirm := ecClearReadOnly;
  FDialog.Open(BuildConfirmDialog(T('ui.editor.readOnlyTitle', 'Read-only file'),
    T('ui.editor.readOnlyMsg', 'Clear the OS read-only attribute and edit?')),
    procedure(const AControlId, AValuesJson: string)
    var
      Err: string;
    begin
      FDialog.Close;
      FConfirm := ecNone;
      if DialogCmdIsOk(AControlId) then
        FDoc.TryClearOsReadOnly(Err);
      NotifyHost;
    end);
  NotifyHost;
end;

procedure TEditorWindow.OfferDownload;
var
  Decl: TDialogDeclaration;
begin
  if (FConfirm <> ecNone) or FDialog.Visible then
    Exit;
  Decl := BuildUpdateMessageDialog(
    T('ui.editor.downloadMsg', 'Download the whole file to view it?'),
    T('ui.editor.downloadDetails', 'Larger than %d MB; it goes to a temporary folder.',
      [FDoc.LoadLimitBytes div (1024 * 1024)]),
    T('ui.editor.downloadOk', 'Download'), True);
  DialogSetTitle(Decl, T('ui.editor.downloadTitle', 'Large file'));
  FConfirm := ecDownload;
  FDialog.Open(Decl,
    procedure(const AControlId, AValuesJson: string)
    var
      Accept: Boolean;
    begin
      Accept := DialogCmdIsOk(AControlId);
      FDialog.Close;
      FConfirm := ecNone;
      FDoc.AnswerDownload(Accept);
      NotifyHost;
      // A refused download leaves nothing to show in the tab.
      if not Accept then
        RequestClose;
    end);
  NotifyHost;
end;

procedure TEditorWindow.LoadAnimTick(Sender: TObject);
begin
  if not FAlive then
    Exit;
  if not FDoc.Loading then
  begin
    FLoadAnim.Enabled := False;
    Exit;
  end;
  Inc(FLoadAnimPhase);
  NotifyHost;
end;

procedure TEditorWindow.HexTypeChar(ACh: Char);
var
  Digit, Per, AbsIdx: Integer;
  Value: Byte;
begin
  Digit := TEditorHexFormatter.HexDigitValue(ACh);
  if Digit < 0 then
    Exit;
  if not CanEdit then
    Exit;
  Per := HexBytesPerRow;
  AbsIdx := TEditorHexFormatter.AbsoluteByteIndex(FCursorRow, FCursorCol, Per);
  if (AbsIdx < 0) or (AbsIdx >= FDoc.ByteCount) then
    Exit;
  if not FCoalesceInsert then
  begin
    PushUndo;
    FCoalesceInsert := True;
  end;
  Value := TEditorHexFormatter.ApplyNibble(FDoc.GetByte(AbsIdx), Digit, FHexHighNibble);
  FDoc.SetByte(AbsIdx, Value);
  if FHexHighNibble then
    FHexHighNibble := False
  else
  begin
    FHexHighNibble := True;
    if AbsIdx < FDoc.ByteCount - 1 then
    begin
      Inc(AbsIdx);
      FCursorRow := AbsIdx div Per;
      FCursorCol := AbsIdx mod Per;
    end;
  end;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.HexInsertZero;
var
  Per, AbsIdx: Integer;
begin
  if not CanEdit then
    Exit;
  Per := HexBytesPerRow;
  AbsIdx := TEditorHexFormatter.AbsoluteByteIndex(FCursorRow, FCursorCol, Per);
  if AbsIdx < 0 then
    AbsIdx := FDoc.ByteCount;
  PushUndo;
  FDoc.InsertByte(AbsIdx, 0);
  FHexHighNibble := True;
  FCursorRow := AbsIdx div Per;
  FCursorCol := AbsIdx mod Per;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.HexDeleteAtCursor(ABackspace: Boolean);
var
  Per, AbsIdx: Integer;
begin
  if not CanEdit then
    Exit;
  Per := HexBytesPerRow;
  AbsIdx := TEditorHexFormatter.AbsoluteByteIndex(FCursorRow, FCursorCol, Per);
  if ABackspace then
  begin
    if AbsIdx <= 0 then
      Exit;
    Dec(AbsIdx);
  end;
  if (AbsIdx < 0) or (AbsIdx >= FDoc.ByteCount) then
    Exit;
  PushUndo;
  FDoc.DeleteByte(AbsIdx);
  if AbsIdx >= FDoc.ByteCount then
    AbsIdx := FDoc.ByteCount - 1;
  if AbsIdx < 0 then
    AbsIdx := 0;
  FHexHighNibble := True;
  if Per > 0 then
  begin
    FCursorRow := AbsIdx div Per;
    FCursorCol := AbsIdx mod Per;
  end;
  EnsureCursorVisible;
  NotifyHost;
end;

function TEditorWindow.MenuDocReady: Boolean;
begin
  Result := Assigned(FDoc) and FDoc.Ready;
end;

function TEditorWindow.MenuCanEdit: Boolean;
begin
  Result := CanEdit;
end;

function TEditorWindow.MenuHexBinaryLocked: Boolean;
begin
  Result := FHexMode and Assigned(FDoc) and FDoc.Binary;
end;

function TEditorWindow.MenuCanUndo: Boolean;
begin
  Result := CanEdit and Assigned(FUndoBuffer) and FUndoBuffer.CanUndo;
end;

function TEditorWindow.MenuCanRedo: Boolean;
begin
  Result := CanEdit and Assigned(FUndoBuffer) and FUndoBuffer.CanRedo;
end;

function TEditorWindow.ChromeContext: TFunctionBarContext;
begin
  if Assigned(FDialog) and FDialog.Visible then
  begin
    if FConfirm = ecAskSave then
      Exit(fbcEditorAskSave);
    if FConfirm = ecDiscardEncoding then
      Exit(fbcStubEdit);
    Exit(FDialog.ChromeContext);
  end;
  if FSurfaceHandle <> 0 then
    Exit(fbcSurface);
  if FHelpMode then
  begin
    if FindNeedleEmpty then
      Exit(fbcHelp);
    Exit(fbcHelpSearch);
  end;
  if FHexMode and FViewOnly then
    Result := fbcViewerHex
  else if FHexMode then
    Result := fbcEditor
  else if FMarkdownMode then
    Result := fbcViewerMarkdown
  else if FViewOnly then
    Result := fbcViewer
  else
    Result := fbcEditor;
end;

destructor TEditorWindow.Destroy;
begin
  FAlive := False;
  FLife.Alive := False;
  FreeAndNil(FScan);
  FreeAndNil(FLoadAnim);
  FreeAndNil(FWidthTimer);
  FreeAndNil(FScrollTimer);
  FHlTracker.Free;
  if FSurfaceHandle <> 0 then
  begin
    SurfaceTabClosed(FSurfaceHandle);
    FSurfaceHandle := 0;
  end;
  if FMdOverlayShowing or FSurfaceOverlayShown then
    ClearOverlayPreview;
  FreeAndNil(FDialogs);
  if Assigned(FDialog) then
  begin
    FDialog.OnChanged := nil;
    FDialog.Close;
    FreeAndNil(FDialog);
  end;
  FDoc.OnChanged := nil;
  if FIndexNoticeShown then
    NoticeDismiss(cIndexNoticeTag);
  FreeAndNil(FUndoBuffer);
  FreeAndNil(FDoc);
  FreeAndNil(FMdFenceIdx);
  FreeAndNil(FMdLineCache);
  FreeAndNil(FMdLineCacheOrder);
  FreeAndNil(FMdImageUriCache);
  FreeAndNil(FMdImageSizeCache);
  FreeAndNil(FLinkHistory);
  inherited Destroy;
end;

procedure TEditorWindow.NotifyHost;
begin
  Invalidate;
  if Assigned(FOnContentChanged) then
    FOnContentChanged(Self);
end;

// With the status line hidden nothing else shows that a big file is still
// being indexed (End then stops at the indexed part), so a toast does.
procedure TEditorWindow.UpdateIndexNotice;
var
  Req: TNoticeRequest;
begin
  if FDoc.Indexing and not GShowStatusLine and not FChromeless then
  begin
    Req := TNoticeRequest.Make(T('ui.editor.indexingNotice', 'Indexing the file: %s'),
      IntToStr(FDoc.IndexPercent) + '%');
    Req.Always := True;
    Req.Tag := cIndexNoticeTag;
    // Every batch of the index renews it; it ends soon after they stop.
    Req.DurationMs := 1500;
    NoticeRequest(Req);
    FIndexNoticeShown := True;
  end
  else if FIndexNoticeShown then
  begin
    NoticeDismiss(cIndexNoticeTag);
    FIndexNoticeShown := False;
  end;
end;

procedure TEditorWindow.DocChanged(Sender: TObject);
var
  Star: string;
  JustRestored, Replaced: Boolean;
  Life: ILifeFlag;
begin
  if not FAlive then
    Exit;
  UpdateIndexNotice;
  FLoadAnim.Enabled := FDoc.Loading and not FDoc.DownloadPending;
  if FDoc.DownloadPending then
  begin
    // Chromeless (Quick View) draws no dialogs.
    if FChromeless then
      FDoc.AnswerDownload(True)
    else
      OfferDownload;
  end;
  Life := FLife;
  // A live reload (FDoc's own file-watcher) replaces the document's content
  // without going through Open, so the markdown fence index / line cache -
  // keyed by line index into content that just changed underneath - would
  // otherwise keep serving stale parses for lines whose text didn't shift
  // but whose meaning did (or worse, serve a cached table block that no
  // longer matches its (now different) source rows).
  Replaced := FDoc.Ready and (FDoc.ContentGen <> FLastMdContentGen);
  if Replaced then
  begin
    AbortScan;
    FLastMdContentGen := FDoc.ContentGen;
    FWidthNext := 0;
    FMaxCells := 0;
    FMdFenceIdx.Reset;
    FMdLineCache.Clear;
    FMdTableLayoutStart := -1;
    FMdLineCacheOrder.Clear;
    FMdImageUriCache.Clear;
    FMdImageSizeCache.Clear;
    FWrapCacheW := 0;
    FWrapCacheLines := 0;
  end;
  // Auto Hex for binary payloads. F3 stays view-only; F4 keeps hex editable.
  if FDoc.Ready and FDoc.Binary then
    FHexMode := True;
  JustRestored := False;
  if FDoc.Ready and not FPositionRestored then
  begin
    FPositionRestored := True;
    RestoreSavedPosition;
    JustRestored := True;
    if not (FHelpMode or FChromeless) then
      PluginPublishEvent('doc.opened', PluginUriPayload(FURI));
    // Default F3 on a .md file to the rendered view - only on this
    // one-time "doc just became ready" tick, so a later Ctrl+M (raw text)
    // isn't silently undone by an unrelated DocChanged (dirty/saving state
    // changes fire this same event). Never for F4/Editor - raw source only.
    if (not FDoc.Binary) and FViewOnly and IsMarkdownFile then
      FMarkdownMode := True;
    ApplyPendingLinkPlace;
  end
  else if FDoc.Ready and FPositionPendingIndex and not FDoc.Indexing then
  begin
    FPositionPendingIndex := False;
    // Keep any navigation made while the index was being built.
    if (FTopLine = 0) and (FTopSubRow = 0) and (FLeftCol = 0) and
       (FCursorRow = 0) and (FCursorCol = 0) and not HasSelection then
    begin
      RestoreSavedPosition;
      JustRestored := True;
    end;
  end;
  // The editor's own edits (SetLine / InsertLine / DeleteLine inside a
  // command) fire this too, halfway through: the line is already changed but
  // the command has not moved the cursor yet. Clamping then would move the
  // cursor a second time (Backspace at the end of a line would land one column
  // short). Each command places the cursor itself; only content replaced
  // underneath it (load, reload) needs clamping here.
  if Replaced or JustRestored or not FDoc.Ready then
  begin
    ClampCursor;
    // EnsureCursorVisible re-anchors FTopLine/FLeftCol to keep the cursor in
    // view - exactly the opposite of what a just-restored position wants:
    // the saved top-left corner is authoritative, the cursor is drawn
    // wherever it falls relative to it (it was saved from the same session,
    // so normally it's already inside that view). Skip it for this one tick
    // only.
    if not JustRestored or (WrapActive and not FViewOnly) then
      EnsureCursorVisible;
  end;
  UpdateFollow;
  if (not FViewOnly) and FDoc.Dirty then
    Star := '* '
  else
    Star := '';
  if FDoc.Ready and FHelpMode and (FDoc.LineCount > 0) and
     StartsText('#', TrimLeft(FDoc.GetLine(0))) then
    // Help topic: its "# Heading" names the window, not the file name.
    Title := ModeTitle + ' - ' + Trim(TrimLeft(FDoc.GetLine(0)).TrimLeft(['#']))
  else if FDoc.Ready then
    Title := ModeTitle + ' - ' + Star + ExtractFileName(FDoc.Path)
  else if FDoc.Loading then
    Title := ModeTitle + ' - ' + EditorLoadingTitle(VfsUriTitle(FDoc.URI),
      EditorLoadingPercent(FDoc.LoadDone, FDoc.LoadTotal))
  else if FDoc.Error <> '' then
    Title := ModeTitle + ' - error'
  else
    Title := ModeTitle;

  if FWasSaving and (not FDoc.Saving) and (FDoc.Error = '') and not (FHelpMode or FChromeless) then
    PluginPublishEvent('doc.saved', PluginUriPayload(FURI));
  if FDoc.Ready and FDoc.Dirty and not FChangedEventQueued and PluginHasSubscribers and
     not (FHelpMode or FChromeless) then
  begin
    // One event for the edits of a command (a command changes lines one by one).
    FChangedEventQueued := True;
    TThread.ForceQueue(nil,
      procedure
      begin
        if not Life.Alive then
          Exit;
        FChangedEventQueued := False;
        PluginPublishEvent('doc.changed', PluginUriPayload(FURI));
      end);
  end;
  FWasSaving := FDoc.Saving;
  if FCloseAfterSave and (not FDoc.Saving) then
  begin
    if (not FDoc.Dirty) and (FDoc.Error = '') then
    begin
      FCloseAfterSave := False;
      ForceClose;
      Exit;
    end;
    FCloseAfterSave := False;
  end;
  NotifyHost;
end;

procedure TEditorWindow.Open(const AURI: string; AViewOnly: Boolean);
begin
  AbortScan;
  FFollow := False;
  FURI := AURI;
  FViewOnly := AViewOnly;
  FWordWrap := False;
  FOtherWrap := False;
  FViewerWrapChange := fwwKeep;
  FEditorWrapChange := fwwKeep;
  FWrapEndCol := 0;
  FHexMode := False;
  FHexHighNibble := True;
  FMarkdownMode := False;
  FMdFenceIdx.Reset;
  FMdLineCache.Clear;
  FMdTableLayoutStart := -1;
  FMdLineCacheOrder.Clear;
  FMdImageUriCache.Clear;
  FMdImageSizeCache.Clear;
  LeaveMarkdownOverlay;
  FTopLine := 0;
  FTopSubRow := 0;
  FLeftCol := 0;
  FCursorRow := 0;
  FCursorCol := 0;
  // Applied once the async load reaches Ready (DocChanged) - the document
  // has no lines/bytes to clamp against before then.
  FPositionRestored := False;
  FPositionPendingIndex := False;
  ClearSelection;
  FConfirm := ecNone;
  if Assigned(FDialog) then
    FDialog.Close;
  FCloseAfterSave := False;
  FCoalesceInsert := False;
  FCursorVisible := not FChromeless;
  FFindStatus := '';
  FFindText := '';
  FRepl.Active := False;
  FMouseSelecting := False;
  StopScrollBar;
  ClearHistory;
  Title := ModeTitle + ' - ' + FileUriTitle(AURI);
  FDoc.OpenAsync(AURI, not AViewOnly);
  NotifyHost;
end;

function TEditorWindow.IsSurfaceFullscreen: Boolean;
begin
  Result := (FSurfaceHandle <> 0) and SurfaceFullscreen(FSurfaceHandle);
end;

function TEditorWindow.SurfaceBackground: TAlphaColor;
begin
  Result := FThemeColors.BodyBg;
end;

function TEditorWindow.SurfaceBounds(out ABounds: TRectI): Boolean;
begin
  Result := (FSurfaceHandle <> 0) and (Area.Width >= 2) and (Area.Height >= 2);
  if not Result then
    Exit;
  if IsSurfaceFullscreen then
    ABounds := TRectI.Make(Area.Left, Area.Top, Area.Left + Area.Width - 1, Area.Top + Area.Height - 1)
  else
    // Area is compositor-absolute (PaintEmbedded), like the Markdown image bounds.
    ABounds := TRectI.Make(1 + Area.Left, 1 + Area.Top, TextWidth + Area.Left, ViewHeight + Area.Top);
end;

function TEditorWindow.PluginDocBusy: Boolean;
begin
  Result := Searching or FDoc.Loading or FDoc.Saving;
end;

function TEditorWindow.PluginDocInfoJson: string;
var
  Obj: TJSONObject;
begin
  if (FSurfaceHandle <> 0) or FHelpMode or FChromeless or not FDoc.Ready then
    Exit('');
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('uri', FURI);
    Obj.AddPair('path', FDoc.Path);
    Obj.AddPair('viewOnly', TJSONBool.Create(FViewOnly));
    Obj.AddPair('canEdit', TJSONBool.Create(CanEdit and not FHexMode));
    Obj.AddPair('hex', TJSONBool.Create(FHexMode));
    Obj.AddPair('markdown', TJSONBool.Create(FMarkdownMode));
    Obj.AddPair('dirty', TJSONBool.Create(IsDirty));
    Obj.AddPair('lines', TJSONNumber.Create(FDoc.LineCount));
    Obj.AddPair('row', TJSONNumber.Create(FCursorRow));
    Obj.AddPair('col', TJSONNumber.Create(FCursorCol));
    Obj.AddPair('hasSelection', TJSONBool.Create(HasSelection));
    Result := Obj.ToJSON;
  finally
    Obj.Free;
  end;
end;

function TEditorWindow.PluginDocGetText(AWhat: Integer; out AText: string): Boolean;
var
  I: Integer;
  Lines: TArray<string>;
begin
  AText := '';
  if (FSurfaceHandle <> 0) or FHelpMode or FChromeless or not FDoc.Ready or FHexMode then
    Exit(False);
  case AWhat of
    0:
      if HasSelection then
        AText := SelectedText;
    1:
      begin
        SetLength(Lines, FDoc.LineCount);
        for I := 0 to High(Lines) do
          Lines[I] := FDoc.GetLine(I);
        AText := string.Join(#10, Lines);
      end;
    2:
      if (FCursorRow >= 0) and (FCursorRow < FDoc.LineCount) then
        AText := FDoc.GetLine(FCursorRow);
  else
    Exit(False);
  end;
  Result := True;
end;

function TEditorWindow.PluginDocReplace(AWhat: Integer; const AText: string): Boolean;
var
  Text: string;
  Parts: TArray<string>;
  I: Integer;
begin
  Result := False;
  if (FSurfaceHandle <> 0) or FHelpMode or FChromeless or not FDoc.Ready or FHexMode or
     not CanEdit then
    Exit;
  Text := StringReplace(AText, #13#10, #10, [rfReplaceAll]);
  Text := StringReplace(Text, #13, #10, [rfReplaceAll]);
  case AWhat of
    0:
      InsertText(Text);
    1:
      begin
        BreakInsertCoalesce;
        PushUndo;
        Parts := Text.Split([#10]);
        FDoc.RestoreLines(Parts, True);
        ClearSelection;
        ClampCursor;
        EnsureCursorVisible;
        NotifyHost;
      end;
    2:
      begin
        ClampCursor;
        BreakInsertCoalesce;
        PushUndo;
        Parts := Text.Split([#10]);
        FDoc.SetLine(FCursorRow, Parts[0]);
        for I := 1 to High(Parts) do
          FDoc.InsertLine(FCursorRow + I, Parts[I]);
        Inc(FCursorRow, High(Parts));
        FCursorCol := Length(Parts[High(Parts)]);
        ClearSelection;
        EnsureCursorVisible;
        NotifyHost;
      end;
  else
    Exit;
  end;
  Result := True;
end;

function TEditorWindow.PluginDocSetSelection(ARow1, ACol1, ARow2, ACol2: Integer): Boolean;
begin
  Result := (FSurfaceHandle = 0) and not (FHelpMode or FChromeless) and FDoc.Ready and
    not FHexMode;
  if not Result then
    Exit;
  ClampDocPos(ARow1, ACol1);
  ClampDocPos(ARow2, ACol2);
  FColumnMode := False;
  FSelAnchorRow := ARow1;
  FSelAnchorCol := ACol1;
  FCursorRow := ARow2;
  FCursorCol := ACol2;
  EnsureCursorVisible;
  NotifyHost;
end;

function TEditorWindow.PluginDocLine(AIndex: Integer; out AText: string): Boolean;
begin
  AText := '';
  Result := (FSurfaceHandle = 0) and not (FHelpMode or FChromeless) and FDoc.Ready and
    not FHexMode and (AIndex >= 0) and (AIndex < FDoc.LineCount);
  if Result then
    AText := FDoc.GetLine(AIndex);
end;

function TEditorWindow.PluginDocSetCursor(ARow, ACol: Integer): Boolean;
begin
  Result := (FSurfaceHandle = 0) and not (FHelpMode or FChromeless) and FDoc.Ready and
    not FHexMode;
  if not Result then
    Exit;
  SetCursorPos(ARow, ACol, False);
  ClearSelection;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.OpenSurface(AHandle: Integer);
begin
  AbortScan;
  FSurfaceHandle := AHandle;
  FSurfaceGen := 0;
  FURI := 'plugin-surface:' + IntToStr(AHandle);
  FViewOnly := True;
  FCursorVisible := False;
  Title := SurfaceTitle(AHandle);
  SurfaceAttach(AHandle,
    procedure
    begin
      Title := SurfaceTitle(FSurfaceHandle);
      NotifyHost;
    end,
    procedure
    begin
      ForceClose;
    end);
  NotifyHost;
end;

/// <summary>Called from DocChanged once the async load reaches Ready.
/// Applies the saved top-left scroll corner, cursor, and (if any)
/// selection alike in Viewer and Editor.</summary>
procedure TEditorWindow.RestoreSavedPosition;
var
  Pos: TFilePosition;
begin
  if FHelpMode or FChromeless or not TryGetFilePosition(FURI, Pos) then
    Exit;
  if FViewOnly then
  begin
    FWordWrap := Pos.WordWrap = fwwOn;
    FOtherWrap := Pos.EditorWrap = fwwOn;
  end
  else
  begin
    FWordWrap := Pos.EditorWrap = fwwOn;
    FOtherWrap := Pos.WordWrap = fwwOn;
  end;
  if FDoc.Indexing and ((Pos.TopLine >= FDoc.LineCount) or
     (Pos.CursorRow >= FDoc.LineCount)) then
  begin
    FPositionPendingIndex := True;
    Exit;
  end;
  // Saved text positions use source lines even when wrapping is enabled.
  if FHexMode then
    Pos.CheckRows(HexRowCount)
  else
    Pos.CheckRows(FDoc.LineCount);
  FTopLine := Pos.TopLine;
  FTopSubRow := 0;
  FLeftCol := Pos.LeftCol;
  if WrapActive then
  begin
    FTopLine := MapLineToDisplayRow(Pos.TopLine, 0, TextWidth);
    FLeftCol := 0;
  end;
  FCursorRow := Pos.CursorRow;
  FCursorCol := Pos.CursorCol;
  if Pos.HasSelection then
  begin
    FColumnMode := False;
    FSelAnchorRow := Pos.SelAnchorRow;
    FSelAnchorCol := Pos.SelAnchorCol;
  end
  else
    ClearSelection;
end;

/// <summary>Called right before the window closes (ForceClose).</summary>
procedure TEditorWindow.SaveCurrentPosition;
var
  Top, Offset: Integer;
begin
  if FHelpMode or FChromeless or (Trim(FURI) = '') or not FDoc.Ready then
    Exit;
  Top := FTopLine;
  if WrapActive and not MapDisplayRowToLine(FTopLine, TextWidth, Top, Offset) then
    Top := FCursorRow;
  // A second tab may have changed the other mode since this one opened.
  SaveFilePosition(FURI, Top, FLeftCol, FCursorRow, FCursorCol,
    HasSelection, FSelAnchorRow, FSelAnchorCol, FViewerWrapChange, FEditorWrapChange);
end;

function TEditorWindow.ViewHeight: Integer;
begin
  // Row 0 = title; ...; bottom frame; F-keys; status line (uChromeRows,
  // each can be hidden). Chromeless: rows 1..H-2 inside the host's frame.
  if FChromeless then
    Exit(Max(Area.Height - 2, 1));
  Result := Max(Area.Height - 2 - ChromeBottomRows, 1);
end;

function TEditorWindow.ContentBottomRow: Integer;
begin
  // Last content row above the bottom window border (= ViewHeight).
  Result := ViewHeight;
end;

function TEditorWindow.FrameBorderColor: TAlphaColor;
begin
  if IsFocused then
    Result := FThemeColors.FrameFocus
  else
    Result := FThemeColors.FrameIdle;
end;

procedure TEditorWindow.DrawWindowBottomBorder(AY, AWidth: Integer);
var
  X: Integer;
  Border: TAlphaColor;
  UseDouble: Boolean;
  GlyphBL, GlyphBR, GlyphH: Char;
begin
  Border := FrameBorderColor;
  // This bottom edge is Host-drawn (the F-key bar/status line occupy the
  // window's own bottom border, so Theme.DrawWindowFrame - which already
  // correctly picks single vs double line per theme for the top/sides -
  // never reaches this row). Always closing it with double-line glyphs
  // would only match NDN/TotalCommander/HighContrast. Same as the
  // panel divider: ask the theme, and only use
  // double-line while this window is the focused one (idle stays single
  // even on themes that support double, matching the rest of the app).
  UseDouble := Assigned(Theme) and Theme.UsesDoubleLineForActivePanel and IsFocused;
  if UseDouble then
  begin
    GlyphBL := chDblBL;
    GlyphBR := chDblBR;
    GlyphH := chDblH;
  end
  else
  begin
    GlyphBL := chBoxBL;
    GlyphBR := chBoxBR;
    GlyphH := chBoxH;
  end;
  DrawGridChar(Buffer, 0, AY, GlyphBL, Border, FThemeColors.BodyBg);
  DrawGridChar(Buffer, AWidth - 1, AY, GlyphBR, Border, FThemeColors.BodyBg);
  for X := 1 to AWidth - 2 do
    DrawGridChar(Buffer, X, AY, GlyphH, Border, FThemeColors.BodyBg);
end;

function TEditorWindow.TextWidth: Integer;
begin
  // Leave right column inside the frame for the scrollbar.
  Result := Max(Area.Width - 3, 4);
end;

function TEditorWindow.HexBytesPerRow: Integer;
begin
  Result := TEditorHexFormatter.BytesPerRow(TextWidth);
end;

function TEditorWindow.HexRowCount: Integer;
begin
  Result := TEditorHexFormatter.HexRowCount(FDoc.ByteCount, TextWidth);
end;

procedure TEditorWindow.EnsureWrapPrefix(ATextW: Integer);
var
  LineCount, StartIdx, I, Accum, Dirty, Delta: Integer;
begin
  LineCount := FDoc.LineCount;
  Dirty := FDoc.TakeWrapDirty;
  if FWrapTabWidth <> GEditorTabWidth then
  begin
    FWrapCacheW := 0;
    FWrapTabWidth := GEditorTabWidth;
  end;
  if (ATextW <= 0) or (LineCount <= 0) then
  begin
    SetLength(FWrapPrefix, 1);
    FWrapPrefix[0] := 0;
    FWrapCacheW := ATextW;
    FWrapCacheGen := FDoc.ContentGen;
    FWrapCacheLines := 0;
    FWrapCacheStreaming := FDoc.Streaming;
    Exit;
  end;
  if (FWrapCacheW = ATextW) and (FWrapCacheGen = FDoc.ContentGen) and
     (FWrapCacheStreaming = FDoc.Streaming) and (Length(FWrapPrefix) = LineCount + 1) and
     (FWrapCacheLines = LineCount) then
  begin
    if Dirty = MaxInt then
      Exit;
    // Typing normally changes just one line and leaves the row count intact.
    if (Dirty >= 0) and (Dirty < LineCount) then
    begin
      Delta := WrappedLineRows(FDoc.GetLine(Dirty), ATextW, not FViewOnly) -
        (FWrapPrefix[Dirty + 1] - FWrapPrefix[Dirty]);
      if Delta <> 0 then
        for I := Dirty + 1 to LineCount do
          Inc(FWrapPrefix[I], Delta);
      Exit;
    end;
  end;
  // Incremental extension when a streaming file grows or finishes indexing.
  if (FWrapCacheW = ATextW) and (FWrapCacheGen = FDoc.ContentGen) and
     (FWrapCacheStreaming = FDoc.Streaming) and (FWrapCacheLines > 0) and
     FDoc.Streaming and (FWrapCacheLines < LineCount) and (Length(FWrapPrefix) >= FWrapCacheLines + 1) then
  begin
    StartIdx := FWrapCacheLines;
    SetLength(FWrapPrefix, LineCount + 1);
    Accum := FWrapPrefix[StartIdx];
  end
  else
  begin
    StartIdx := 0;
    SetLength(FWrapPrefix, LineCount + 1);
    FWrapPrefix[0] := 0;
    Accum := 0;
  end;
  for I := StartIdx to LineCount - 1 do
  begin
    Inc(Accum, WrappedLineRows(FDoc.GetLine(I), ATextW, not FViewOnly));
    FWrapPrefix[I + 1] := Accum;
  end;
  FWrapCacheW := ATextW;
  FWrapCacheGen := FDoc.ContentGen;
  FWrapCacheLines := LineCount;
  FWrapCacheStreaming := FDoc.Streaming;
end;

function TEditorWindow.GetWrappedRowCount(ATextW: Integer): Integer;
var
  LineCount: Integer;
begin
  LineCount := FDoc.LineCount;
  if (ATextW <= 0) or (LineCount <= 0) then
    Exit(0);
  EnsureWrapPrefix(ATextW);
  Result := FWrapPrefix[LineCount];
end;

function TEditorWindow.MapDisplayRowToLine(ADisplayRow, ATextW: Integer; out ALineIdx, ACharOffset: Integer): Boolean;
var
  LineCount, Lo, Hi, Mid: Integer;
  Line: string;
begin
  Result := False;
  ALineIdx := -1;
  ACharOffset := 0;
  LineCount := FDoc.LineCount;
  if (ATextW <= 0) or (ADisplayRow < 0) or (LineCount <= 0) then
    Exit;
  EnsureWrapPrefix(ATextW);
  if ADisplayRow >= FWrapPrefix[LineCount] then
    Exit;
  // Binary search for largest Lo where FWrapPrefix[Lo] <= ADisplayRow.
  Lo := 0;
  Hi := LineCount - 1;
  while Lo < Hi do
  begin
    Mid := (Lo + Hi + 1) div 2;
    if FWrapPrefix[Mid] <= ADisplayRow then
      Lo := Mid
    else
      Hi := Mid - 1;
  end;
  ALineIdx := Lo;
  Line := FDoc.GetLine(ALineIdx);
  ACharOffset := WrappedChunkStart(Line, ADisplayRow - FWrapPrefix[ALineIdx], ATextW, not FViewOnly);
  Result := True;
end;

function TEditorWindow.MapLineToDisplayRow(ALineIdx, ACharOffset, ATextW: Integer): Integer;
var
  LineCount: Integer;
begin
  if not FDoc.Ready then
    Exit(0);
  LineCount := FDoc.LineCount;
  if (ATextW <= 0) or (LineCount <= 0) then
    Exit(0);
  EnsureWrapPrefix(ATextW);
  if ALineIdx <= 0 then
    Result := 0
  else if ALineIdx >= LineCount then
    Exit(FWrapPrefix[LineCount])
  else
    Result := FWrapPrefix[ALineIdx];
  if (ALineIdx >= 0) and (ALineIdx < LineCount) then
    Inc(Result, WrappedChunkOf(FDoc.GetLine(ALineIdx), ACharOffset, ATextW, not FViewOnly));
end;

function TEditorWindow.MarkdownLineScreenRows(ALineIdx, ATextW, ARemainRows: Integer): Integer;
var
  MdLine: TMdLine;
  ImgUri: string;
  ImgCols: Integer;
  ImgScale: Single;
begin
  MdLine := GetMdLine(ALineIdx);
  if MdLine.IsImage and not FChromeless then
  begin
    ImgUri := ResolveMarkdownImageUri(MdLine.ImagePath);
    if (ImgUri <> '') and IsOverlayImageExtension(ExtractFileExt(MdLine.ImagePath)) then
      Exit(Min(MarkdownImageBlock(ImgUri, MdLine.ImageWidth, MdLine.ImageHeight,
        ATextW, ViewHeight, ImgCols, ImgScale),
        Max(ARemainRows, 1)));
  end;
  Result := Length(MarkdownWrapStarts(MdLine, ATextW));
  if Result < 1 then
    Result := 1;
end;

// Rows a line is scrolled and walked by: the wrapped rows of its text; a
// picture is one step.
function TEditorWindow.MarkdownChunkCount(ALineIdx, ATextW: Integer): Integer;
var
  MdLine: TMdLine;
begin
  MdLine := GetMdLine(ALineIdx);
  if MdLine.IsImage and not FChromeless then
    Exit(1);
  Result := Max(Length(MarkdownWrapStarts(MdLine, ATextW)), 1);
end;

// FTopSubRow kept inside the top line's rows (the width may have changed).
function TEditorWindow.MarkdownTopSubRow: Integer;
begin
  if (FTopLine < 0) or (FTopLine >= FDoc.LineCount) then
    Exit(0);
  Result := EnsureRange(FTopSubRow, 0, MarkdownChunkCount(FTopLine, TextWidth) - 1);
end;

// Index of the wrapped row of a line that holds column ACol.
function TEditorWindow.MarkdownCursorChunk(ALineIdx, ACol, ATextW: Integer): Integer;
var
  MdLine: TMdLine;
  Starts: TArray<Integer>;
  I: Integer;
begin
  Result := 0;
  MdLine := GetMdLine(ALineIdx);
  if MdLine.IsImage and not FChromeless then
    Exit;
  Starts := MarkdownWrapStarts(MdLine, ATextW);
  for I := High(Starts) downto 0 do
    if Starts[I] <= ACol + 1 then
      Exit(I);
end;

// Up/Down/PgUp/PgDn in the Markdown view walk screen rows, keeping the
// column inside the wrapped row, so a long paragraph is read to its end.
procedure TEditorWindow.MoveMarkdownCursorRows(ARowDelta, ATextW: Integer);
var
  Line, Pos, Rows, SegCol, ChunkEnd, Remaining: Integer;
  MdLine: TMdLine;
  Starts: TArray<Integer>;
begin
  Line := EnsureRange(FCursorRow, 0, Max(FDoc.LineCount - 1, 0));
  Pos := MarkdownCursorChunk(Line, FCursorCol, ATextW);
  MdLine := GetMdLine(Line);
  Starts := MarkdownWrapStarts(MdLine, ATextW);
  if Pos <= High(Starts) then
    SegCol := FCursorCol - (Starts[Pos] - 1)
  else
    SegCol := FCursorCol;
  Remaining := ARowDelta;
  while Remaining > 0 do
  begin
    Rows := MarkdownChunkCount(Line, ATextW);
    if Pos + Remaining < Rows then
    begin
      Inc(Pos, Remaining);
      Remaining := 0;
    end
    else if Line >= FDoc.LineCount - 1 then
    begin
      Pos := Rows - 1;
      Remaining := 0;
    end
    else
    begin
      Dec(Remaining, Rows - Pos);
      Inc(Line);
      Pos := 0;
    end;
  end;
  while Remaining < 0 do
  begin
    if Pos + Remaining >= 0 then
    begin
      Inc(Pos, Remaining);
      Remaining := 0;
    end
    else if Line = 0 then
    begin
      Pos := 0;
      Remaining := 0;
    end
    else
    begin
      Inc(Remaining, Pos + 1);
      Dec(Line);
      Pos := MarkdownChunkCount(Line, ATextW) - 1;
    end;
  end;
  MdLine := GetMdLine(Line);
  FCursorRow := Line;
  if MdLine.IsImage and not FChromeless then
  begin
    FCursorCol := 0;
    Exit;
  end;
  Starts := MarkdownWrapStarts(MdLine, ATextW);
  if (Pos > High(Starts)) or (Length(Starts) = 0) then
  begin
    FCursorCol := 0;
    Exit;
  end;
  if Pos < High(Starts) then
    ChunkEnd := Starts[Pos + 1] - 2
  else
    ChunkEnd := Length(MdLine.DisplayText);
  FCursorCol := Min(Starts[Pos] - 1 + Max(SegCol, 0), ChunkEnd);
end;

function TEditorWindow.MapMarkdownViewToPos(AViewRow, AViewCol: Integer;
  out ALineIdx, ACol: Integer): Boolean;
var
  TextW, ViewH, Y, LineIdx, Rows, RowInLine, ChunkStart, DisplayLen: Integer;
  MdLine: TMdLine;
  WrapStarts: TArray<Integer>;
begin
  Result := False;
  ALineIdx := 0;
  ACol := 0;
  if not FDoc.Ready or (AViewRow < 0) then
    Exit;
  TextW := TextWidth;
  ViewH := ViewHeight;
  Y := -MarkdownTopSubRow;
  LineIdx := FTopLine;
  while (Y < ViewH) and (LineIdx < FDoc.LineCount) do
  begin
    Rows := MarkdownLineScreenRows(LineIdx, TextW, ViewH - Y);
    if AViewRow < Y + Rows then
    begin
      ALineIdx := LineIdx;
      MdLine := GetMdLine(LineIdx);
      WrapStarts := MarkdownWrapStarts(MdLine, TextW);
      DisplayLen := Length(MdLine.DisplayText);
      RowInLine := AViewRow - Y;
      if Length(WrapStarts) = 0 then
        ACol := 0
      else
      begin
        if RowInLine > High(WrapStarts) then
          RowInLine := High(WrapStarts);
        ChunkStart := WrapStarts[RowInLine];
        ACol := ChunkStart - 1 + Max(AViewCol, 0);
      end;
      if ACol > DisplayLen then
        ACol := DisplayLen;
      if ACol < 0 then
        ACol := 0;
      Exit(True);
    end;
    Inc(Y, Rows);
    Inc(LineIdx);
  end;
end;

procedure TEditorWindow.ToggleFollow;
begin
  if FFollow then
  begin
    StopFollow;
    NotifyHost;
    Exit;
  end;
  if (not FViewOnly) or FHexMode or FMarkdownMode or (not FDoc.CanFollow) then
    Exit;
  FFollow := True;
  FFollowLines := -1;
  UpdateFollow;
  NotifyHost;
end;

procedure TEditorWindow.StopFollow;
begin
  FFollow := False;
  FDoc.Follow := False;
end;

// A click or drag onto an earlier line leaves follow mode. The next append
// would otherwise put the cursor back on the tail and drop the selection.
procedure TEditorWindow.LeaveFollowIfMoved(ARow: Integer);
begin
  if FFollow and FDoc.Ready and (ARow < Max(FDoc.LineCount - 1, 0)) then
    StopFollow;
end;

// Follow mode: the document watches its file; whenever it has more or fewer
// lines the cursor goes to the last one and the view scrolls with it. Another
// mode, an edit, a scroll up or a move onto an earlier line ends it.
procedure TEditorWindow.UpdateFollow;
begin
  if not FFollow then
    Exit;
  if (not FViewOnly) or FHexMode or FMarkdownMode then
  begin
    StopFollow;
    Exit;
  end;
  if not FDoc.Ready then
    Exit;
  // A file opened again after a rotation is followed again.
  if (not FDoc.Follow) and FDoc.CanFollow then
    FDoc.Follow := True;
  if FDoc.LineCount = FFollowLines then
    Exit;
  FFollowLines := FDoc.LineCount;
  ClearSelection;
  FCursorRow := Max(FDoc.LineCount - 1, 0);
  FCursorCol := 0;
  ClampCursor;
  EnsureCursorVisible;
end;

procedure TEditorWindow.SetWordWrap(AOn: Boolean);
begin
  if FWordWrap <> AOn then
    ToggleWordWrap;
end;

procedure TEditorWindow.ToggleMarks;
begin
  if FHexMode or FMarkdownMode then
    Exit;
  FShowMarks := not FShowMarks;
  Invalidate;
end;

function TEditorWindow.WrapActive: Boolean;
begin
  Result := FWordWrap and not FHexMode and not FMarkdownMode;
end;

// A soft break has one source offset but two possible caret positions.
function TEditorWindow.WrapCaretOffset: Integer;
begin
  Result := FCursorCol;
  if (FWrapEndCol > 0) and (FCursorRow = FWrapEndRow) and (FCursorCol = FWrapEndCol) then
    Dec(Result);
end;

function TEditorWindow.SoftRowStart(const ALine: string): Integer;
begin
  Result := WrappedChunkStart(ALine, WrappedChunkOf(ALine, WrapCaretOffset, TextWidth, True),
    TextWidth, True);
end;

function TEditorWindow.WrapHit(ARow, AStart, ACell: Integer): Integer;
var
  Line: string;
  Stop: Integer;
begin
  Line := DocLineOrEmpty(ARow);
  Result := EditorCharAtCell(Line, AStart, ACell, 0);
  FWrapEndCol := 0;
  if FViewOnly then
    Exit;
  Stop := AStart + WrapChunkLen(Line, AStart, TextWidth, 0, True);
  if Result >= Stop then
  begin
    Result := Stop;
    FWrapEndRow := ARow;
    FWrapEndCol := Stop;
  end;
end;

procedure TEditorWindow.ToggleSoftWrap;
begin
  if not FViewOnly and not FHexMode and FDoc.Ready then
    ToggleWordWrap;
end;

procedure TEditorWindow.ToggleWordWrap;
const
  Mode: array[Boolean] of TFileWordWrap = (fwwOff, fwwOn);
begin
  if not FViewOnly and (FHexMode or not FDoc.Ready) then
    Exit;
  if FColumnMode then
    ClearSelection;
  BreakInsertCoalesce;
  FWrapEndCol := 0;
  FWordWrap := not FWordWrap;
  if FViewOnly then
    FViewerWrapChange := Mode[FWordWrap]
  else
    FEditorWrapChange := Mode[FWordWrap];
  FLeftCol := 0;
  FTopLine := 0;
  FTopSubRow := 0;
  EnsureCursorVisible;
  NotifyHost;
end;

function TEditorWindow.ContentRowCount: Integer;
begin
  if FHexMode and FDoc.Ready then
    Result := HexRowCount
  else if WrapActive and FDoc.Ready then
    Result := GetWrappedRowCount(TextWidth)
  else if FDoc.Ready then
    Result := Max(FDoc.LineCount, 1)
  else
    Result := 1;
end;

function TEditorWindow.FormatHexLine(ARow: Integer): string;
begin
  Result := TEditorHexFormatter.FormatHexLine(ARow, TextWidth, FDoc.ByteCount,
    function(AIdx: Integer): Byte
    begin
      Result := FDoc.GetByte(AIdx);
    end);
end;

procedure TEditorWindow.ScrollTo(ATop: Integer);
var
  MaxTop: Integer;
begin
  MaxTop := Max(ContentRowCount - ViewHeight, 0);
  if ATop < 0 then
    ATop := 0;
  if ATop > MaxTop then
    ATop := MaxTop;
  if (ATop = FTopLine) and (FTopSubRow = 0) then
    Exit;
  FTopLine := ATop;
  FTopSubRow := 0;
  NotifyHost;
end;

procedure TEditorWindow.ScrollBy(ADelta: Integer);
begin
  if FFollow and (ADelta < 0) then
    StopFollow;
  if FMarkdownMode and FDoc.Ready and not FHexMode then
    ScrollMarkdownRows(ADelta)
  else
    ScrollTo(FTopLine + ADelta);
end;

// A Markdown paragraph wraps into several screen rows; the wheel and the
// cursor keys move the view one row at a time instead of one paragraph.
procedure TEditorWindow.ScrollMarkdownRows(ADelta: Integer);
var
  TextW, Rows, OldTop, OldSub: Integer;
begin
  OldTop := FTopLine;
  OldSub := FTopSubRow;
  TextW := TextWidth;
  FTopSubRow := MarkdownTopSubRow;
  while ADelta > 0 do
  begin
    Rows := MarkdownChunkCount(FTopLine, TextW);
    if FTopSubRow + ADelta < Rows then
    begin
      Inc(FTopSubRow, ADelta);
      ADelta := 0;
    end
    else if FTopLine >= FDoc.LineCount - 1 then
    begin
      FTopSubRow := Rows - 1;
      ADelta := 0;
    end
    else
    begin
      Dec(ADelta, Rows - FTopSubRow);
      Inc(FTopLine);
      FTopSubRow := 0;
    end;
  end;
  while ADelta < 0 do
  begin
    if FTopSubRow + ADelta >= 0 then
    begin
      Inc(FTopSubRow, ADelta);
      ADelta := 0;
    end
    else if FTopLine = 0 then
    begin
      FTopSubRow := 0;
      ADelta := 0;
    end
    else
    begin
      Inc(ADelta, FTopSubRow + 1);
      Dec(FTopLine);
      FTopSubRow := MarkdownChunkCount(FTopLine, TextW) - 1;
    end;
  end;
  if (FTopLine <> OldTop) or (FTopSubRow <> OldSub) then
    NotifyHost;
end;

procedure TEditorWindow.ClampCursor;
begin
  if not FDoc.Ready then
  begin
    FCursorRow := 0;
    FCursorCol := 0;
    Exit;
  end;
  ClampDocPos(FCursorRow, FCursorCol);
  if FHexMode then
    FLeftCol := 0;
end;

// A Markdown line can take several screen rows (wrapped table cells), so
// "cursor line vs. FTopLine + ViewHeight" (the plain-text rule: 1 line =
// 1 row) cannot tell whether the cursor's line is visible. FTopLine stays a
// line index (DrawMarkdownContent starts each frame at a line boundary);
// this decides how far FTopLine moves to show the cursor. Both walks below
// take at most AViewH steps (every line is at least 1 row), whatever the
// document size or how far the cursor jumped.
procedure TEditorWindow.EnsureMarkdownCursorVisible(AViewH, ATextW: Integer);
var
  Line, RowsFromTop, Rows, Sub, Remaining, CursorChunk, Below: Integer;
begin
  CursorChunk := MarkdownCursorChunk(FCursorRow, FCursorCol, ATextW);
  // A picture is one step for the cursor but several rows on the screen: with
  // the cursor on it, its rows below the first one must be in view too.
  Below := Min(Max(MarkdownLineScreenRows(FCursorRow, ATextW, AViewH) -
    MarkdownChunkCount(FCursorRow, ATextW), 0), Max(AViewH - 1, 0));
  Sub := MarkdownTopSubRow;
  if (FCursorRow < FTopLine) or ((FCursorRow = FTopLine) and (CursorChunk < Sub)) then
  begin
    FTopLine := FCursorRow;
    FTopSubRow := CursorChunk;
    Exit;
  end;
  RowsFromTop := -Sub;
  Line := FTopLine;
  while Line < FCursorRow do
  begin
    if RowsFromTop >= AViewH then
      Break;
    Inc(RowsFromTop, MarkdownLineScreenRows(Line, ATextW, MaxInt));
    Inc(Line);
  end;
  if (Line = FCursorRow) and (RowsFromTop + CursorChunk + Below < AViewH) then
  begin
    FTopSubRow := Sub;
    Exit; // the cursor's row is already inside the visible window
  end;

  // Not visible: walk back from the cursor's own row until it is the last
  // row of the window.
  Line := FCursorRow;
  Sub := CursorChunk;
  Remaining := AViewH - 1 - Below;
  while Remaining > 0 do
  begin
    if Sub >= Remaining then
    begin
      Dec(Sub, Remaining);
      Break;
    end;
    Dec(Remaining, Sub);
    Sub := 0;
    if (Remaining = 0) or (Line = 0) then
      Break;
    Dec(Line);
    Rows := MarkdownLineScreenRows(Line, ATextW, MaxInt);
    if Rows > MarkdownChunkCount(Line, ATextW) then
    begin
      // A picture is shown whole or not at all: when it does not fit above
      // the cursor the window starts just below it.
      if Rows > Remaining then
      begin
        Inc(Line);
        Break;
      end;
      Dec(Remaining, Rows);
      Continue;
    end;
    Dec(Remaining);
    Sub := MarkdownChunkCount(Line, ATextW) - 1;
  end;
  FTopLine := Line;
  FTopSubRow := Sub;
end;

procedure TEditorWindow.EnsureCursorVisible;
var
  ViewH, TextW, TargetRow, Used, CursorCell: Integer;
  Line: string;
begin
  ViewH := ViewHeight;
  TextW := TextWidth;
  if FMarkdownMode then
  begin
    EnsureMarkdownCursorVisible(ViewH, TextW);
    Exit;
  end;
  if WrapActive then
  begin
    FLeftCol := 0;
    if (FCursorRow <> FWrapEndRow) or (FCursorCol <> FWrapEndCol) then
      FWrapEndCol := 0;
    TargetRow := MapLineToDisplayRow(FCursorRow, WrapCaretOffset, TextW);
    if TargetRow < FTopLine then
      FTopLine := TargetRow;
    if TargetRow >= FTopLine + ViewH then
      FTopLine := TargetRow - ViewH + 1;
    if FTopLine < 0 then
      FTopLine := 0;
    Exit;
  end;

  if FCursorRow < FTopLine then
    FTopLine := FCursorRow;
  if FCursorRow >= FTopLine + ViewH then
    FTopLine := FCursorRow - ViewH + 1;
  if FTopLine < 0 then
    FTopLine := 0;
  if FHexMode then
  begin
    FLeftCol := 0;
    Exit;
  end;
  Line := DocLineOrEmpty(FCursorRow);
  CursorCell := EditorCells(Line, 0, FCursorCol);
  Used := 1;
  if FCursorCol < Length(Line) then
    Used := Min(TextW, EditorCharWidth(Line[FCursorCol + 1], CursorCell) +
      Ord(InsideUtf16Pair(Line, FCursorCol + 1)));
  FLeftCol := EnsureRange(FLeftCol, Max(0, CursorCell + Used - TextW), CursorCell);
end;

procedure TEditorWindow.ClampDocPos(var ARow, ACol: Integer);
var
  LineLen, Per, Off, MaxOff, Rows: Integer;
  Line: string;
begin
  if not FDoc.Ready then
  begin
    ARow := 0;
    ACol := 0;
    Exit;
  end;
  if FHexMode then
  begin
    Per := HexBytesPerRow;
    if Per < 1 then
      Per := 16;
    Off := ARow * Per + ACol;
    if Off < 0 then
      Off := 0;
    MaxOff := Max(FDoc.ByteCount - 1, 0);
    if FDoc.ByteCount = 0 then
      Off := 0
    else if Off > MaxOff then
      Off := MaxOff;
    ARow := Off div Per;
    ACol := Off mod Per;
    Rows := HexRowCount;
    if ARow >= Rows then
      ARow := Max(Rows - 1, 0);
    Exit;
  end;
  if FDoc.LineCount = 0 then
    FDoc.EnsureLine(0);
  if ARow < 0 then
    ARow := 0;
  if ARow >= FDoc.LineCount then
    ARow := FDoc.LineCount - 1;
  // The Markdown view walks columns of the displayed text, which can be
  // longer than the source line (a wrapped table row).
  Line := CursorLineText(ARow);
  LineLen := Length(Line);
  if ACol < 0 then
    ACol := 0;
  if ACol > LineLen then
    ACol := LineLen;
  if InsideUtf16Pair(Line, ACol) then
    Dec(ACol);
end;

function TEditorWindow.HitTextCell(ALocalCol, ALocalRow: Integer;
  out ARow, ACol: Integer): Boolean;
var
  Bottom, TextW, Per, AscStart, SIdx, CharOffset: Integer;
begin
  Result := False;
  ARow := 0;
  ACol := 0;
  if not FDoc.Ready or (FConfirm <> ecNone) then
    Exit;
  if Assigned(FDialog) and FDialog.Visible then
    Exit;
  Bottom := ContentBottomRow;
  TextW := TextWidth;
  // Content cells: cols 1..TextW, rows 1..Bottom (scrollbar is Width-2).
  if (ALocalRow < 1) or (ALocalRow > Bottom) then
    Exit;
  if (ALocalCol < 1) or (ALocalCol > TextW) then
    Exit;

  if FHexMode then
  begin
    ARow := FTopLine + (ALocalRow - 1);
    Per := HexBytesPerRow;
    AscStart := TEditorHexFormatter.AsciiColStart(Per);
    SIdx := ALocalCol; // 1-based index into drawn line
    if SIdx >= AscStart + 1 then
      ACol := SIdx - (AscStart + 1)
    else if SIdx >= TEditorHexFormatter.HexColStart + 1 then
      ACol := (SIdx - (TEditorHexFormatter.HexColStart + 1)) div 3
    else
      ACol := 0;
    if ACol >= Per then
      ACol := Per - 1;
    if ACol < 0 then
      ACol := 0;
    ClampDocPos(ARow, ACol);
    Result := True;
    Exit;
  end;

  if FMarkdownMode then
  begin
    if MapMarkdownViewToPos(ALocalRow - 1, ALocalCol - 1, ARow, ACol) then
    begin
      ClampDocPos(ARow, ACol);
      Result := True;
    end;
    Exit;
  end;

  if WrapActive then
  begin
    if MapDisplayRowToLine(FTopLine + (ALocalRow - 1), TextW, ARow, CharOffset) then
    begin
      ACol := WrapHit(ARow, CharOffset, ALocalCol - 1);
      ClampDocPos(ARow, ACol);
      Exit(True);
    end;
    ARow := Max(FDoc.LineCount - 1, 0);
    ACol := Length(DocLineOrEmpty(ARow));
    Exit(True);
  end;

  ARow := FTopLine + (ALocalRow - 1);
  ACol := EditorCharAtCell(DocLineOrEmpty(ARow), 0, FLeftCol + ALocalCol - 1);
  ClampDocPos(ARow, ACol);
  Result := True;
end;

procedure TEditorWindow.SetCursorPos(ARow, ACol: Integer; AExtendSel: Boolean);
begin
  ClampDocPos(ARow, ACol);
  LeaveFollowIfMoved(ARow);
  BreakInsertCoalesce;
  if AExtendSel then
    EnsureSelAnchor
  else
  begin
    FColumnMode := False;
    FSelAnchorRow := ARow;
    FSelAnchorCol := ACol;
  end;
  FCursorRow := ARow;
  FCursorCol := ACol;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.SelectClickRange(ARow, ACol: Integer; AWholeLine: Boolean);
var
  Line: string;
  WStart, WEnd: Integer;
begin
  ClampDocPos(ARow, ACol);
  BreakInsertCoalesce;
  Line := CursorLineText(ARow);
  if AWholeLine then
  begin
    FColumnMode := False;
    FSelAnchorRow := ARow;
    FSelAnchorCol := 0;
    // Include the line break when there is a next line, so copy/delete of a
    // triple-clicked line behaves like a whole-line block.
    if ARow < FDoc.LineCount - 1 then
    begin
      FCursorRow := ARow + 1;
      FCursorCol := 0;
    end
    else
    begin
      FCursorRow := ARow;
      FCursorCol := Length(Line);
    end;
  end
  else
  begin
    TextWordRangeAt(Line, ACol, WStart, WEnd);
    FColumnMode := False;
    FSelAnchorRow := ARow;
    FSelAnchorCol := WStart;
    FCursorRow := ARow;
    FCursorCol := WEnd;
  end;
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.ForceClose;
begin
  StopScrollBar;
  AbortScan;
  SaveCurrentPosition;
  FConfirm := ecNone;
  FMouseSelecting := False;
  LeaveMarkdownOverlay;
  if FDoc.Ready and (FSurfaceHandle = 0) and not (FHelpMode or FChromeless) then
    PluginPublishEvent('doc.closed', PluginUriPayload(FURI));
  if FSurfaceHandle <> 0 then
  begin
    SurfaceTabClosed(FSurfaceHandle);
    FSurfaceHandle := 0;
  end;
  if Assigned(FDialog) then
    FDialog.Close;
  FDoc.Close;
  if Assigned(FOnCloseRequest) then
    FOnCloseRequest(Self);
end;

procedure TEditorWindow.RequestClose;
var
  Name: string;
begin
  AbortScan;
  if FDoc.Saving then
    Exit;
  // A load still running is cancelled (FDoc.Close) and the tab goes away.
  if (not FViewOnly) and FDoc.Dirty and not FDoc.Loading then
  begin
    FConfirm := ecAskSave;
    Name := ExtractFileName(FDoc.Path);
    if Name = '' then
      Name := FileUriTitle(FURI);
    FDialogs.OpenAskSave(Name);
  end
  else
    ForceClose;
end;

procedure TEditorWindow.SaveAndMaybeClose;
begin
  FCloseAfterSave := True;
  FDoc.SaveAsync(FHexMode);
  NotifyHost;
end;

procedure TEditorWindow.SaveDoc;
begin
  FDoc.SaveAsync(FHexMode);
end;

function TEditorWindow.FindNeedleEmpty: Boolean;
begin
  SeedFindFromHistory;
  Result := Trim(FFindText) = '';
end;

procedure TEditorWindow.SeedFindFromHistory;
var
  Items: TArray<string>;
begin
  if Trim(FFindText) <> '' then
    Exit;
  // Nothing searched in this editor yet: start from the latest search, which
  // includes the "Containing text" of a file search (Alt+F7).
  Items := DialogHistoryItems(cEditFindHistory);
  if Length(Items) > 0 then
    FFindText := Items[0];
end;

function TEditorWindow.EditorIsViewOnly: Boolean;
begin
  Result := FViewOnly;
end;

function TEditorWindow.EditorIsMarkdownMode: Boolean;
begin
  Result := FMarkdownMode;
end;

procedure TEditorWindow.FindNextOrPrev(AForward: Boolean);
begin
  FindMatch(AForward);
end;

procedure TEditorWindow.GotoFileHome(AExtendSel: Boolean);
begin
  BreakInsertCoalesce;
  if AExtendSel then
    EnsureSelAnchor
  else
    ClearSelection;
  FCursorRow := 0;
  FCursorCol := 0;
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.GotoFileEnd(AExtendSel: Boolean);
begin
  BreakInsertCoalesce;
  if AExtendSel then
    EnsureSelAnchor
  else
    ClearSelection;
  if FHexMode then
  begin
    FCursorRow := Max(HexRowCount - 1, 0);
    FCursorCol := HexBytesPerRow - 1;
  end
  else
  begin
    FCursorRow := Max(FDoc.LineCount - 1, 0);
    FCursorCol := Length(CursorLineText(FCursorRow));
  end;
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.GotoLineHome(AExtendSel: Boolean);
begin
  BreakInsertCoalesce;
  if AExtendSel then
    EnsureSelAnchor
  else
    ClearSelection;
  if WrapActive and not FViewOnly then
    FCursorCol := SoftRowStart(DocLineOrEmpty(FCursorRow))
  else
    FCursorCol := 0;
  FWrapEndCol := 0;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.GotoLineEnd(AExtendSel: Boolean);
var
  Line: string;
  Start: Integer;
begin
  BreakInsertCoalesce;
  ClampCursor;
  if AExtendSel then
    EnsureSelAnchor
  else
    ClearSelection;
  Line := CursorLineText(FCursorRow);
  if WrapActive and not FViewOnly then
  begin
    Start := SoftRowStart(Line);
    FCursorCol := Start + WrapChunkLen(Line, Start, TextWidth, 0, True);
    FWrapEndRow := FCursorRow;
    FWrapEndCol := FCursorCol;
  end
  else
    FCursorCol := Length(Line);
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.BindKeymapHost;
begin
  FKeymapHost.CanEdit := CanEdit;
  FKeymapHost.ViewOnly := EditorIsViewOnly;
  FKeymapHost.MarkdownMode := EditorIsMarkdownMode;
  FKeymapHost.FindNeedleEmpty := FindNeedleEmpty;
  FKeymapHost.ToggleViewMode := ToggleViewMode;
  FKeymapHost.ToggleHexMode := ToggleHexMode;
  FKeymapHost.ToggleMarkdownMode := ToggleMarkdownMode;
  FKeymapHost.OpenEncodingDialog := OpenEncodingDialog;
  FKeymapHost.CycleEncoding := CycleEncoding;
  FKeymapHost.OpenGotoDialog := OpenGotoDialog;
  FKeymapHost.OpenReplaceDialog := OpenReplaceDialog;
  FKeymapHost.OpenFindDialog := OpenFindDialog;
  FKeymapHost.FindNextOrPrev := FindNextOrPrev;
  FKeymapHost.SaveDoc := SaveDoc;
  FKeymapHost.ToggleMarks := ToggleMarks;
  FKeymapHost.ToggleWordWrap := ToggleWordWrap;
  FKeymapHost.ToggleFollow := ToggleFollow;
  FKeymapHost.CopySelectionOrLine := CopySelectionOrLine;
  FKeymapHost.PasteText := PasteText;
  FKeymapHost.CutSelectionOrLine := CutSelectionOrLine;
  FKeymapHost.SelectAll := SelectAll;
  FKeymapHost.ClearSelection := ClearSelection;
  FKeymapHost.NotifyHost := NotifyHost;
  FKeymapHost.UndoEdit := UndoEdit;
  FKeymapHost.RedoEdit := RedoEdit;
  FKeymapHost.DeleteCurrentLine := DeleteCurrentLine;
  FKeymapHost.DeleteToEndOfLine := DeleteToEndOfLine;
  FKeymapHost.InsertBlankLineBelow := InsertBlankLineBelow;
  FKeymapHost.SortLines := SortLines;
  FKeymapHost.UniqueLines := UniqueLines;
  FKeymapHost.OpenReflowDialog := OpenReflowDialog;
  FKeymapHost.ShiftLines := ShiftLines;
  FKeymapHost.ToggleBookmark := ToggleBookmark;
  FKeymapHost.GotoBookmark := GotoBookmark;
  FKeymapHost.OpenBookmarkList := OpenBookmarkList;
  FKeymapHost.ToggleAutoIndent := ToggleAutoIndent;
  FKeymapHost.ChangeCase := ChangeCase;
  FKeymapHost.AlignLines := AlignLines;
  FKeymapHost.ToggleAutoWrap := ToggleAutoWrap;
  FKeymapHost.StartIncSearch := StartIncSearch;
  FKeymapHost.ToggleDrawLines := ToggleDrawLines;
  FKeymapHost.MoveWord := MoveWord;
  FKeymapHost.MoveCursor := MoveCursor;
  FKeymapHost.PageCursor := PageCursor;
  FKeymapHost.MoveBlockCursor := MoveBlockCursor;
  FKeymapHost.BreakInsertCoalesce := BreakInsertCoalesce;
  FKeymapHost.GotoFileHome := GotoFileHome;
  FKeymapHost.GotoFileEnd := GotoFileEnd;
  FKeymapHost.GotoLineHome := GotoLineHome;
  FKeymapHost.GotoLineEnd := GotoLineEnd;
  FKeymapHost.RequestClose := RequestClose;
  FKeymapHost.DoBackspace := DoBackspace;
  FKeymapHost.DoDelete := DoDelete;
  FKeymapHost.DoEnter := DoEnter;
  FKeymapHost.InsertChar := InsertChar;
end;

procedure TEditorWindow.GotoLine(ALine1Based: Integer);
var
  Row, Per, Off: Integer;
begin
  if not FDoc.Ready then
    Exit;
  if FHexMode then
  begin
    // Treat input as byte offset (1-based UI still ok: use as 0-based offset).
    Off := ALine1Based;
    if Off < 0 then
      Off := 0;
    if Off >= FDoc.ByteCount then
      Off := Max(FDoc.ByteCount - 1, 0);
    Per := HexBytesPerRow;
    if Per < 1 then
      Per := 16;
    FCursorRow := Off div Per;
    FCursorCol := Off mod Per;
    BreakInsertCoalesce;
    ClearSelection;
    EnsureCursorVisible;
    NotifyHost;
    Exit;
  end;
  Row := ALine1Based - 1;
  if Row < 0 then
    Row := 0;
  if Row >= FDoc.LineCount then
    Row := FDoc.LineCount - 1;
  BreakInsertCoalesce;
  ClearSelection;
  FCursorRow := Row;
  FCursorCol := 0;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.ToggleBookmark;
begin
  if (not FDoc.Ready) or FHexMode or FMarkdownMode or (FSurfaceHandle <> 0) then
    Exit;
  ClampCursor;
  FDoc.ToggleBookmark(FCursorRow);
  NotifyHost;
end;

procedure TEditorWindow.GotoBookmark(AForward: Boolean);
var
  Row: Integer;
begin
  if (not FDoc.Ready) or FHexMode or FMarkdownMode or (FSurfaceHandle <> 0) then
    Exit;
  Row := FDoc.NextBookmark(FCursorRow, AForward);
  if Row >= 0 then
    GotoLine(Row + 1);
end;

procedure TEditorWindow.OpenBookmarkList;
var
  Lines: TArray<Integer>;
  Texts: TArray<string>;
  I, Sel: Integer;
begin
  AbortScan;
  if (not FDoc.Ready) or FHexMode or FMarkdownMode or (FSurfaceHandle <> 0) then
    Exit;
  if FDoc.BookmarkCount = 0 then
  begin
    Notice(T('ui.editor.noBookmarks', 'No bookmarks'));
    Exit;
  end;
  SetLength(Lines, FDoc.BookmarkCount);
  SetLength(Texts, FDoc.BookmarkCount);
  Sel := 0;
  for I := 0 to High(Lines) do
  begin
    Lines[I] := FDoc.BookmarkLine(I);
    Texts[I] := FDoc.GetLine(Lines[I]);
    if (Lines[I] < FCursorRow) and (I < High(Lines)) then
      Sel := I + 1;
  end;
  FDialogs.OpenBookmarks(Lines, Texts, Sel);
end;

procedure TEditorWindow.ToggleAutoIndent;
begin
  GEditorAutoIndent := not GEditorAutoIndent;
  if GEditorAutoIndent then
    Notice(T('ui.editor.autoIndentOn', 'Auto-indent: on'))
  else
    Notice(T('ui.editor.autoIndentOff', 'Auto-indent: off'));
end;

function IsCaseWordChar(ACh: Char): Boolean;
begin
  Result := (ACh = '_') or ACh.IsLetterOrDigit;
end;

procedure TEditorWindow.ChangeCase;
var
  R1, C1, R2, C2, R, SC, EC: Integer;
  Line, Part: string;
  Mode: TCaseMode;
begin
  if FViewOnly or FHexMode then
    Exit;
  if not CanEdit then
  begin
    TryUnlockEdit;
    Exit;
  end;
  ClampCursor;
  BreakInsertCoalesce;
  if HasSelection then
  begin
    GetSelRange(R1, C1, R2, C2);
    Mode := NextCaseMode(SelectedText);
  end
  else
  begin
    Line := FDoc.GetLine(FCursorRow);
    C1 := FCursorCol;
    C2 := FCursorCol;
    while (C1 > 0) and IsCaseWordChar(Line[C1]) do
      Dec(C1);
    while (C2 < Length(Line)) and IsCaseWordChar(Line[C2 + 1]) do
      Inc(C2);
    if C2 = C1 then
      Exit;
    R1 := FCursorRow;
    R2 := FCursorRow;
    Mode := NextCaseMode(Copy(Line, C1 + 1, C2 - C1));
  end;
  PushUndo;
  for R := R1 to R2 do
  begin
    Line := FDoc.GetLine(R);
    if FColumnMode then
    begin
      SC := C1;
      EC := Min(C2, Length(Line));
    end
    else
    begin
      SC := IfThen(R = R1, C1, 0);
      EC := IfThen(R = R2, C2, Length(Line));
    end;
    if EC <= SC then
      Continue;
    Part := Copy(Line, SC + 1, EC - SC);
    FDoc.SetLine(R, Copy(Line, 1, SC) + ChangedCase(Part, Mode) +
      Copy(Line, EC + 1, MaxInt));
  end;
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.AlignLines(AMode: TAlignMode);
var
  First, Last: Integer;
begin
  if not LineCommandRange(First, Last) then
    Exit;
  if not HasSelection then
  begin
    First := FCursorRow;
    Last := FCursorRow;
    while (First > 0) and (Trim(FDoc.GetLine(First - 1)) <> '') do
      Dec(First);
    while (Last < FDoc.LineCount - 1) and (Trim(FDoc.GetLine(Last + 1)) <> '') do
      Inc(Last);
  end;
  ApplyLineCommand(First, Last,
    AlignedLines(FDoc.SnapshotLines, First, Last, AMode));
end;

procedure TEditorWindow.ToggleAutoWrap;
begin
  GEditorAutoWrap := not GEditorAutoWrap;
  if GEditorAutoWrap then
    Notice(Format(T('ui.editor.autoWrapOn', 'Auto-wrap at column %d: on'),
      [GEditorReflowWidth]))
  else
    Notice(T('ui.editor.autoWrapOff', 'Auto-wrap: off'));
end;

procedure TEditorWindow.WrapLongLine;
var
  Line, Head, Tail, Indent: string;
  P, N: Integer;
begin
  Line := FDoc.GetLine(FCursorRow);
  if (Length(Line) <= GEditorReflowWidth) or (FCursorCol <> Length(Line)) then
    Exit;
  N := 1;
  while (N <= Length(Line)) and ((Line[N] = ' ') or (Line[N] = #9)) do
    Inc(N);
  P := 0;
  while N <= Min(GEditorReflowWidth + 1, Length(Line)) do
  begin
    if Line[N] = ' ' then
      P := N;
    Inc(N);
  end;
  if P = 0 then
    Exit;
  Head := TrimRight(Copy(Line, 1, P - 1));
  Tail := Copy(Line, P + 1, MaxInt);
  if (Head = '') or (Tail = '') then
    Exit;
  Indent := '';
  if GEditorAutoIndent then
  begin
    N := 1;
    while (N <= Length(Line)) and ((Line[N] = ' ') or (Line[N] = #9)) do
      Inc(N);
    Indent := Copy(Line, 1, N - 1);
  end;
  FDoc.SetLine(FCursorRow, Head);
  FDoc.InsertLine(FCursorRow + 1, Indent + Tail);
  Inc(FCursorRow);
  FCursorCol := Length(Indent) + Length(Tail);
end;

procedure TEditorWindow.StartIncSearch;
var
  R2, C2: Integer;
begin
  AbortScan;
  if FHexMode or not FDoc.Ready or (FDoc.LineCount = 0) then
    Exit;
  ClampCursor;
  BreakInsertCoalesce;
  FIncHomeRow := FCursorRow;
  FIncHomeCol := FCursorCol;
  FIncFromRow := FCursorRow;
  FIncFromCol := FCursorCol;
  if HasSelection then
  begin
    GetSelRange(FIncFromRow, FIncFromCol, R2, C2);
    ClearSelection;
  end;
  FIncText := '';
  FIncActive := True;
  NotifyHost;
end;

procedure TEditorWindow.IncSearchFind(AForward: Boolean; AFromCursor: Boolean);
var
  Row, Col, R2, C2: Integer;
  Opts: TSearchOptions;
  Walk: TSearchWalk;
  Job: TEditorScanJob;
begin
  AbortScan;
  if FIncText = '' then
  begin
    ClearSelection;
    FCursorRow := FIncHomeRow;
    FCursorCol := FIncHomeCol;
    EnsureCursorVisible;
    NotifyHost;
    Exit;
  end;
  Opts := GEditorSearchOptions;
  Opts.SearchBackwards := False;
  Opts.UseRegex := False;
  if AFromCursor then
  begin
    Row := FCursorRow;
    Col := FCursorCol;
    if HasSelection then
      GetSelRange(Row, Col, R2, C2);
  end
  else
  begin
    Row := FIncFromRow;
    Col := FIncFromCol;
  end;
  if AForward and AFromCursor then
  begin
    Row := FCursorRow;
    Col := FCursorCol;
  end;
  Walk := TSearchWalk.Create(FIncText, Opts, Row, Col, AForward, True);
  Job := Default(TEditorScanJob);
  Job.Subject := FIncText;
  Job.Step :=
    function: Boolean
    begin
      Result := Walk.Step(FDoc.LineCount, CursorLineText);
    end;
  Job.Percent :=
    function: Integer
    begin
      Result := Walk.Percent(FDoc.LineCount);
    end;
  Job.Finish :=
    procedure
    begin
      if Walk.Hit.Found then
      begin
        SelectHit(Walk.Hit);
        FIncFromRow := Walk.Hit.LineIndex;
        FIncFromCol := Walk.Hit.ColIndex;
        FFindStatus := '';
      end
      else
        FFindStatus := T('ui.editor.incNotFound', 'not found');
      EnsureCursorVisible;
      NotifyHost;
    end;
  FScan.Start(Job);
end;

function TEditorWindow.Searching: Boolean;
begin
  Result := Assigned(FScan) and FScan.Active;
end;

procedure TEditorWindow.AbortScan;
begin
  if not Searching then
    Exit;
  FScan.Abort;
  FRepl.Active := False;
end;

function ClipForDialog(const AText: string; AWidth: Integer): string;
begin
  Result := StringReplace(AText, #9, ' ', [rfReplaceAll]);
  if Length(Result) > AWidth then
    Result := Copy(Result, 1, AWidth - 3) + '...';
end;

// A pass that outlives its first portion gets a progress window, closed as
// soon as the pass ends. A chromeless view (Quick View) draws no dialogs.
procedure TEditorWindow.SyncScanDialog;
const
  cTextW = 54;
begin
  if Searching and not FChromeless then
  begin
    if not (FScanDialog and FDialog.Visible) and not FDialog.Visible then
    begin
      FScanDialog := True;
      FDialog.Open(BuildSearchProgressDialog(FScan.Replacing,
        ClipForDialog(FScan.Subject, cTextW)),
        procedure(const AControlId, AValuesJson: string)
        begin
          FScan.Cancel;
        end);
    end;
    if FScanDialog then
    begin
      FDialog.SetLabelText('bar',
        FormatJobProgressBar(cTextW + 2, EnsureRange(FScan.Percent, 0, 100)));
      FDialog.SetLabelText('note', FScan.Note);
    end;
  end
  else if FScanDialog then
  begin
    FScanDialog := False;
    FDialog.Close;
  end;
  NotifyHost;
end;

procedure TEditorWindow.SelectHit(const AHit: TSearchResult);
begin
  FColumnMode := False;
  FSelAnchorRow := AHit.LineIndex;
  FSelAnchorCol := AHit.ColIndex;
  FCursorRow := AHit.LineIndex;
  FCursorCol := AHit.ColIndex + AHit.Length;
end;

procedure TEditorWindow.EndIncSearch(AAccept: Boolean);
begin
  AbortScan;
  FIncActive := False;
  FFindStatus := '';
  if AAccept then
  begin
    if FIncText <> '' then
      FFindText := FIncText;
  end
  else
  begin
    ClearSelection;
    FCursorRow := FIncHomeRow;
    FCursorCol := FIncHomeCol;
    ClampCursor;
    EnsureCursorVisible;
  end;
  NotifyHost;
end;

function TEditorWindow.IncSearchInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
var
  K: TKeyChord;
begin
  Result := True;
  K := TKeyChord.Make(AKey, AKeyChar, AShift);
  if (AKey = vkEscape) and (AShift = []) then
    EndIncSearch(False)
  else if (AKey = vkReturn) and (AShift = []) then
    EndIncSearch(True)
  else if (AKey = vkBack) and (AShift = []) then
  begin
    if FIncText <> '' then
      Delete(FIncText, Length(FIncText), 1);
    IncSearchFind(True, False);
  end
  else if ((AKey = vkDown) or (AKey = vkF3)) and (AShift = []) then
    IncSearchFind(True, True)
  else if ((AKey = vkUp) or ((AKey = vkF3) and (AShift = [ssShift]))) and
    ((AShift = []) or (AShift = [ssShift])) then
    IncSearchFind(False, True)
  else if K.IsPrintable and K.HasMods([], [ssShift]) then
  begin
    FIncText := FIncText + K.Ch;
    IncSearchFind(True, False);
  end
  else
  begin
    EndIncSearch(True);
    Exit(False);
  end;
  AKey := 0;
  AKeyChar := #0;
end;

procedure TEditorWindow.ToggleDrawLines;
begin
  if FViewOnly or FHexMode then
    Exit;
  if not CanEdit then
  begin
    TryUnlockEdit;
    Exit;
  end;
  BreakInsertCoalesce;
  FDrawStyle := (FDrawStyle + 1) mod 3;
  case FDrawStyle of
    1: Notice(T('ui.editor.drawSingle', 'Line drawing: single lines (arrows draw, Esc ends)'));
    2: Notice(T('ui.editor.drawDouble', 'Line drawing: double lines (arrows draw, Esc ends)'));
  else
    Notice(T('ui.editor.drawOff', 'Line drawing: off'));
  end;
  NotifyHost;
end;

procedure TEditorWindow.DrawMark(ARow, ACol, ASide: Integer);
var
  Line: string;
  Mask: Integer;
  Style: TBoxStyle;
begin
  while FDoc.LineCount <= ARow do
    FDoc.InsertLine(FDoc.LineCount, '');
  Line := FDoc.GetLine(ARow);
  if Length(Line) < ACol then
    Line := Line + StringOfChar(' ', ACol - Length(Line));
  Mask := ASide;
  if ACol < Length(Line) then
    Mask := Mask or BoxMask(Line[ACol + 1]);
  if FDrawStyle = 2 then
    Style := bsDouble
  else
    Style := bsSingle;
  if ACol < Length(Line) then
    Line[ACol + 1] := BoxChar(Mask, Style)
  else
    Line := Line + BoxChar(Mask, Style);
  FDoc.SetLine(ARow, Line);
end;

procedure TEditorWindow.DrawStep(ASide: Integer);
var
  Row, Col, Opposite: Integer;
begin
  ClampCursor;
  Row := FCursorRow;
  Col := FCursorCol;
  Opposite := 0;
  case ASide of
    cBoxUp:
      begin
        Dec(Row);
        Opposite := cBoxDown;
      end;
    cBoxDown:
      begin
        Inc(Row);
        Opposite := cBoxUp;
      end;
    cBoxLeft:
      begin
        Dec(Col);
        Opposite := cBoxRight;
      end;
    cBoxRight:
      begin
        Inc(Col);
        Opposite := cBoxLeft;
      end;
  end;
  if (Row < 0) or (Col < 0) then
    Exit;
  if not FCoalesceInsert then
  begin
    PushUndo;
    FCoalesceInsert := True;
  end;
  ClearSelection;
  DrawMark(FCursorRow, FCursorCol, ASide);
  DrawMark(Row, Col, Opposite);
  FCursorRow := Row;
  FCursorCol := Col;
  EnsureCursorVisible;
  NotifyHost;
end;

function TEditorWindow.DrawInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  Result := True;
  if (AKey = vkEscape) and (AShift = []) then
  begin
    FDrawStyle := 0;
    BreakInsertCoalesce;
    NotifyHost;
  end
  else if AShift <> [] then
    Exit(False)
  else if not CanEdit then
  begin
    FDrawStyle := 0;
    Exit(False);
  end
  else
    case AKey of
      vkUp:    DrawStep(cBoxUp);
      vkDown:  DrawStep(cBoxDown);
      vkLeft:  DrawStep(cBoxLeft);
      vkRight: DrawStep(cBoxRight);
    else
      Exit(False);
    end;
  AKey := 0;
  AKeyChar := #0;
end;

procedure TEditorWindow.LeaveMarkdownOverlay;
begin
  if FMdOverlayShowing then
  begin
    ClearOverlayPreview;
    FMdOverlayShowing := False;
  end;
end;

procedure TEditorWindow.ToggleViewMode;
var
  Wrap: Boolean;
begin
  AbortScan;
  if not FDoc.Ready then
    Exit;
  Wrap := FWordWrap;
  FWordWrap := FOtherWrap;
  FOtherWrap := Wrap;
  FWrapCacheW := 0;
  FWrapEndCol := 0;
  if FViewOnly then
  begin
    FViewOnly := False;
    FMarkdownMode := False;
    LeaveMarkdownOverlay;
    TryUnlockEdit;
  end
  else
  begin
    FViewOnly := True;
    if (not FDoc.Binary) and (not FHexMode) and IsMarkdownFile then
      FMarkdownMode := True;
  end;
  if FWordWrap or FOtherWrap then
    EnsureCursorVisible;
  Title := ModeTitle + ' - ' + ExtractFileName(FDoc.Path);
  NotifyHost;
end;

procedure TEditorWindow.ToggleMarkdownMode;
begin
  AbortScan;
  if not FDoc.Ready then
    Exit;
  if not FViewOnly then
    Exit;
  if FDoc.Binary or FHexMode then
    Exit;
  if not IsMarkdownFile then
    Exit;
  FMarkdownMode := not FMarkdownMode;
  FTopSubRow := 0;
  if not FMarkdownMode then
    LeaveMarkdownOverlay;
  Title := ModeTitle + ' - ' + ExtractFileName(FDoc.Path);
  NotifyHost;
end;

function TEditorWindow.MarkdownImageOverlayVisible: Boolean;
begin
  // The Overlay is a Canvas pass on top of the whole grid: it would cover a
  // dialog (open-link question, Go to line, ...) drawn into the cells.
  Result := ((FMarkdownMode and FMdOverlayShowing) or (FSurfaceHandle <> 0)) and not DialogOpen;
end;

procedure TEditorWindow.ToggleHexMode;
var
  Err: string;
begin
  AbortScan;
  if not FDoc.Ready then
    Exit;
  if FHexMode then
  begin
    // F-bar Hex viewer: F4 = Text. Binary files have no line buffer until
    // we force-decode raw bytes (same path as F8, without cycling encoding).
    if FDoc.Binary then
    begin
      if FDoc.ByteCount = 0 then
        Exit;
      RequestEncoding(FDoc.Encoding, True);
      Title := ModeTitle + ' - ' + ExtractFileName(FDoc.Path);
      NotifyHost;
      Exit;
    end;
    // Byte snapshots do not apply to the lines decoded from the bytes.
    if FDoc.BytesAhead then
      ClearHistory;
    if not FDoc.SwitchRepresentation(False, Err) then
    begin
      Notice(Err);
      Exit;
    end;
    FHexMode := False;
  end
  else
  begin
    if FDoc.ByteCount = 0 then
      Exit;
    if not FDoc.SwitchRepresentation(True, Err) then
    begin
      Notice(Err);
      Exit;
    end;
    FHexMode := True;
    FMarkdownMode := False;
    LeaveMarkdownOverlay;
    ClearSelection;
    FLeftCol := 0;
  end;
  ClampCursor;
  EnsureCursorVisible;
  Title := ModeTitle + ' - ' + ExtractFileName(FDoc.Path);
  NotifyHost;
end;

procedure TEditorWindow.RequestEncoding(AEncoding: TTextFileEncoding; ARedecode: Boolean);
begin
  AbortScan;
  if not FDoc.Ready then
    Exit;
  if ARedecode and FDoc.Dirty then
  begin
    // Re-decode from raw bytes would drop unsaved edits - ask first.
    FPendingEncoding := AEncoding;
    FConfirm := ecDiscardEncoding;
    FDialogs.OpenDiscardEncoding;
    Exit;
  end;
  FConfirm := ecNone;
  FDoc.ApplyEncoding(AEncoding, ARedecode);
  if ARedecode then
  begin
    FHexMode := False;
    // Re-decoded line text invalidates every cached TMdLine (spans point
    // into the previous decode) and the fence-state checkpoints (built by
    // scanning that old text) alike.
    FMdFenceIdx.Reset;
    FMdLineCache.Clear;
    FMdTableLayoutStart := -1;
    FMdLineCacheOrder.Clear;
    FMdImageUriCache.Clear;
    FMdImageSizeCache.Clear;
  end;
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.CycleEncoding;
begin
  if not FDoc.Ready then
    Exit;
  // Re-decode leaves Hex and shows text (also how to exit binary Hex).
  if FHexMode then
    FHexMode := False;
  RequestEncoding(NextTextEncoding(FDoc.Encoding), True);
end;

procedure TEditorWindow.OpenEncodingDialog;
begin
  AbortScan;
  if not FDoc.Ready then
    Exit;
  FDialogs.OpenEncoding(TextEncodingName(FDoc.Encoding));
end;

procedure TEditorWindow.OpenGotoDialog;
begin
  AbortScan;
  if not FDoc.Ready then
    Exit;
  FDialogs.OpenGoto(FCursorRow + 1);
end;

procedure TEditorWindow.OpenReplaceDialog;
begin
  AbortScan;
  if not CanEdit then
    Exit;
  SeedFindFromHistory;
  FDialogs.OpenReplace(FFindText);
end;

// Ctrl+Left/Right (Shift grows/shrinks the selection from its anchor): one
// step goes to the next delimiter within the line (TextWordStepRight/Left);
// at a line edge the step is just the line break itself.
procedure TEditorWindow.MoveWord(AForward: Boolean; AExtendSel: Boolean);
var
  Line: string;
  Col, Row: Integer;
begin
  if not FDoc.Ready then
    Exit;
  BreakInsertCoalesce;
  if AExtendSel then
    EnsureSelAnchor
  else
    ClearSelection;
  ClampCursor;
  Row := FCursorRow;
  Col := FCursorCol;
  Line := CursorLineText(Row);
  if AForward then
  begin
    if Col >= Length(Line) then
    begin
      if Row < FDoc.LineCount - 1 then
      begin
        Inc(Row);
        Col := 0;
      end;
    end
    else
      Col := TextWordStepRight(Line, Col);
  end
  else
  begin
    if Col = 0 then
    begin
      if Row > 0 then
      begin
        Dec(Row);
        Col := Length(CursorLineText(Row));
      end;
    end
    else
      Col := TextWordStepLeft(Line, Col);
  end;
  FCursorRow := Row;
  FCursorCol := Col;
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.RemoveCurrentLine;
begin
  if FDoc.LineCount <= 1 then
  begin
    FDoc.SetLine(0, '');
    FCursorCol := 0;
  end
  else
  begin
    FDoc.DeleteLine(FCursorRow);
    if FCursorRow >= FDoc.LineCount then
      FCursorRow := FDoc.LineCount - 1;
    FCursorCol := 0;
  end;
  ClearSelection;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.DeleteCurrentLine;
begin
  if not CanEdit then
    Exit;
  ClampCursor;
  BreakInsertCoalesce;
  PushUndo;
  RemoveCurrentLine;
end;

procedure TEditorWindow.DeleteToEndOfLine;
var
  Line: string;
begin
  if not CanEdit then
    Exit;
  ClampCursor;
  BreakInsertCoalesce;
  Line := FDoc.GetLine(FCursorRow);
  if FCursorCol >= Length(Line) then
    Exit;
  PushUndo;
  FDoc.SetLine(FCursorRow, Copy(Line, 1, FCursorCol));
  ClearSelection;
  NotifyHost;
end;

procedure TEditorWindow.InsertBlankLineBelow;
begin
  if not CanEdit then
    Exit;
  ClampCursor;
  BreakInsertCoalesce;
  PushUndo;
  FDoc.InsertLine(FCursorRow + 1, '');
  Inc(FCursorRow);
  FCursorCol := 0;
  ClearSelection;
  EnsureCursorVisible;
  NotifyHost;
end;

function TEditorWindow.LineCommandRange(out AFrom, ATo: Integer): Boolean;
var
  R1, C1, R2, C2: Integer;
begin
  AFrom := 0;
  ATo := -1;
  Result := CanEdit and not FHexMode and (FDoc.LineCount > 0);
  if not Result then
    Exit;
  if HasSelection then
  begin
    GetSelRange(R1, C1, R2, C2);
    AFrom := R1;
    ATo := R2;
    if (C2 = 0) and (R2 > R1) then
      Dec(ATo);
  end
  else
    ATo := FDoc.LineCount - 1;
  if ATo > FDoc.LineCount - 1 then
    ATo := FDoc.LineCount - 1;
  Result := ATo >= AFrom;
end;

procedure TEditorWindow.ApplyLineCommand(AFrom, ATo: Integer;
  const ANew: TArray<string>);
var
  Lines: TArray<string>;
  Last: Integer;
  Keep: Boolean;
begin
  Keep := HasSelection;
  BreakInsertCoalesce;
  PushUndo;
  Lines := FDoc.SnapshotLines;
  Lines := Copy(Lines, 0, AFrom) + ANew + Copy(Lines, ATo + 1, MaxInt);
  if Length(Lines) = 0 then
    Lines := [''];
  FDoc.RestoreLines(Lines, True);
  ClearSelection;
  FCursorRow := AFrom;
  FCursorCol := 0;
  if Keep and (Length(ANew) > 0) then
  begin
    Last := AFrom + Length(ANew) - 1;
    FColumnMode := False;
    FSelAnchorRow := AFrom;
    FSelAnchorCol := 0;
    if Last + 1 < FDoc.LineCount then
    begin
      FCursorRow := Last + 1;
      FCursorCol := 0;
    end
    else
    begin
      FCursorRow := Last;
      FCursorCol := Length(FDoc.GetLine(Last));
    end;
  end;
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.SortLines(AAscending: Boolean);
var
  First, Last: Integer;
begin
  if not LineCommandRange(First, Last) then
    Exit;
  ApplyLineCommand(First, Last,
    SortedLines(FDoc.SnapshotLines, First, Last, not AAscending));
end;

procedure TEditorWindow.UniqueLines;
var
  First, Last: Integer;
begin
  if not LineCommandRange(First, Last) then
    Exit;
  ApplyLineCommand(First, Last,
    uEditorLineOps.UniqueLines(FDoc.SnapshotLines, First, Last));
end;

// Without a selection only the cursor line moves, not the whole file.
procedure TEditorWindow.ShiftLines(AToRight: Boolean);
var
  First, Last: Integer;
begin
  if not LineCommandRange(First, Last) then
    Exit;
  if not HasSelection then
  begin
    First := FCursorRow;
    Last := FCursorRow;
  end;
  ApplyLineCommand(First, Last,
    ShiftedLines(FDoc.SnapshotLines, First, Last, AToRight));
end;

procedure TEditorWindow.OpenReflowDialog;
var
  First, Last: Integer;
begin
  AbortScan;
  if not LineCommandRange(First, Last) then
    Exit;
  FDialogs.OpenReflow(GEditorReflowWidth);
end;

procedure TEditorWindow.ReflowLines(AWidth: Integer);
var
  First, Last: Integer;
begin
  if (AWidth < 1) or not LineCommandRange(First, Last) then
    Exit;
  GEditorReflowWidth := AWidth;
  ApplyLineCommand(First, Last,
    ReflowedLines(FDoc.SnapshotLines, First, Last, AWidth));
end;

procedure TEditorWindow.ReplaceInDocument(const AFind, AReplace: string; AAll: Boolean);
var
  Err: string;
  Opts: TSearchOptions;
begin
  AbortScan;
  if not CanEdit then
    Exit;
  if AFind = '' then
    Exit;
  Opts := GEditorSearchOptions;
  Err := TEditorSearchEngine.QueryError(AFind, Opts);
  if Err <> '' then
  begin
    BadPatternMessage(Err);
    Exit;
  end;
  FFindText := AFind;
  if not AAll then
  begin
    BeginReplaceSession(AFind, AReplace);
    Exit;
  end;

  StartReplaceAll(AFind, AReplace);
end;

// Every match of the text at once; the cursor stays where it was. The text is
// changed after the whole of it was looked at, so stopping changes nothing.
procedure TEditorWindow.StartReplaceAll(const AFind, AReplace: string);
var
  Rows: TArray<Integer>;
  Lines: TArray<string>;
  Row, Changed, Count: Integer;
  Opts: TSearchOptions;
  Job: TEditorScanJob;
begin
  BreakInsertCoalesce;
  Opts := GEditorSearchOptions;
  Row := 0;
  Changed := 0;
  Count := 0;
  Job := Default(TEditorScanJob);
  Job.Subject := AFind;
  Job.Replacing := True;
  Job.Step :=
    function: Boolean
    var
      NewLine, OldLine: string;
      N: Integer;
    begin
      if Row >= FDoc.LineCount then
        Exit(True);
      OldLine := FDoc.GetLine(Row);
      NewLine := TEditorSearchEngine.ReplaceAllInLine(OldLine, AFind, AReplace, Opts, N);
      if N > 0 then
      begin
        Inc(Count, N);
        if NewLine <> OldLine then
        begin
          if Changed = Length(Rows) then
          begin
            SetLength(Rows, Changed * 2 + 16);
            SetLength(Lines, Length(Rows));
          end;
          Rows[Changed] := Row;
          Lines[Changed] := NewLine;
          Inc(Changed);
        end;
      end;
      Inc(Row);
      Result := False;
    end;
  Job.Percent :=
    function: Integer
    begin
      Result := Int64(Row) * 100 div Max(FDoc.LineCount, 1);
    end;
  Job.Note :=
    function: string
    begin
      Result := T('ui.editor.searchMatches', 'matches: %d', [Count]);
    end;
  Job.Finish :=
    procedure
    begin
      ApplyReplaceAll(Rows, Lines, Changed, Count, AFind);
    end;
  Job.Cancel :=
    procedure
    begin
      FFindStatus := 'cancelled';
    end;
  FScan.Start(Job);
end;

procedure TEditorWindow.ApplyReplaceAll(const ARows: TArray<Integer>;
  const ALines: TArray<string>; AChanged, ACount: Integer; const AFind: string);
var
  I: Integer;
begin
  if ACount > 0 then
  begin
    PushUndo;
    FDoc.BeginUpdate;
    try
      for I := 0 to AChanged - 1 do
        FDoc.SetLine(ARows[I], ALines[I]);
    finally
      FDoc.EndUpdate;
    end;
    FFindStatus := Format('replaced %d', [ACount]);
    ClearSelection;
    ClampCursor;
    EnsureCursorVisible;
  end
  else
    FFindStatus := 'not found';
  NotifyHost;
  if ACount > 0 then
    SearchMessage(T('ui.editor.replacedCount', 'Replaced: %d', [ACount]), '')
  else
    NotFoundMessage(AFind);
end;

procedure TEditorWindow.BeginReplaceSession(const AFind, AReplace: string);
var
  R1, C1, R2, C2: Integer;
begin
  ClampCursor;
  FRepl := Default(TReplaceSession);
  FRepl.Active := True;
  FRepl.Find := AFind;
  FRepl.Repl := AReplace;
  FRepl.Opts := GEditorSearchOptions;
  FRepl.Forward := not FRepl.Opts.SearchBackwards;
  FRepl.SavedRow := FCursorRow;
  FRepl.SavedCol := FCursorCol;
  FRepl.StartRow := FCursorRow;
  FRepl.StartCol := FCursorCol;
  // A found match is selected with the cursor at its end; backwards the
  // search goes on from the start of the selection.
  if (not FRepl.Forward) and HasSelection then
  begin
    GetSelRange(R1, C1, R2, C2);
    FRepl.StartRow := R1;
    FRepl.StartCol := C1;
  end;
  FRepl.PosRow := FRepl.StartRow;
  FRepl.PosCol := FRepl.StartCol;
  ReplaceNextMatch;
end;

function TEditorWindow.ReplaceWalk: TSearchWalk;
begin
  Result := TSearchWalk.Create(FRepl.Find, FRepl.Opts, FRepl.PosRow, FRepl.PosCol,
    FRepl.Forward, False);
end;

// After the wrap only the part not looked at yet counts.
function TEditorWindow.ReplaceHitCounts(const AHit: TSearchResult): Boolean;
begin
  Result := AHit.Found;
  if not (Result and FRepl.Wrapped) then
    Exit;
  if FRepl.Forward then
    Result := (AHit.LineIndex < FRepl.StartRow) or
      ((AHit.LineIndex = FRepl.StartRow) and (AHit.ColIndex < FRepl.StartCol))
  else
    Result := (AHit.LineIndex > FRepl.StartRow) or
      ((AHit.LineIndex = FRepl.StartRow) and (AHit.ColIndex >= FRepl.StartCol));
end;

function TEditorWindow.ReplaceCanWrap: Boolean;
begin
  if FRepl.Wrapped then
    Exit(False);
  if FRepl.Forward then
    Result := (FRepl.StartRow > 0) or (FRepl.StartCol > 0)
  else
    Result := (FRepl.StartRow < FDoc.LineCount - 1) or
      (FRepl.StartCol < Length(FDoc.GetLine(FRepl.StartRow)));
end;

procedure TEditorWindow.ReplaceNextMatch;
var
  Walk: TSearchWalk;
  Job: TEditorScanJob;
begin
  if not FRepl.Active then
    Exit;
  Walk := ReplaceWalk;
  Job := Default(TEditorScanJob);
  Job.Subject := FRepl.Find;
  Job.Replacing := True;
  // With All answered the matches are replaced as the walk meets them.
  Job.Step :=
    function: Boolean
    begin
      if not Walk.Step(FDoc.LineCount, DocLineOrEmpty) then
        Exit(False);
      if not (FRepl.AllMode and ReplaceHitCounts(Walk.Hit)) then
        Exit(True);
      FRepl.AnyMatch := True;
      FRepl.MatchRow := Walk.Hit.LineIndex;
      FRepl.MatchCol := Walk.Hit.ColIndex;
      FRepl.MatchLen := Walk.Hit.Length;
      ReplaceCurrentMatch;
      Walk := ReplaceWalk;
      Result := False;
    end;
  Job.Percent :=
    function: Integer
    var
      Count, Rest: Integer;
    begin
      Count := Max(FDoc.LineCount, 1);
      if not FRepl.Forward then
        Exit(Walk.Percent(Count));
      // Where the walk began plus its share of the lines after that.
      Rest := Max(Count - FRepl.PosRow, 0);
      Result := (Int64(FRepl.PosRow) * 100 + Int64(Walk.Percent(Count)) * Rest) div Count;
    end;
  Job.Note :=
    function: string
    begin
      Result := T('ui.editor.searchMatches', 'matches: %d', [FRepl.Count]);
    end;
  Job.Finish :=
    procedure
    begin
      ReplaceFound(Walk.Hit);
    end;
  Job.Cancel :=
    procedure
    begin
      ReplaceCancelled;
    end;
  FScan.Start(Job);
end;

procedure TEditorWindow.ReplaceFound(const AHit: TSearchResult);
begin
  if not ReplaceHitCounts(AHit) then
  begin
    if ReplaceCanWrap then
      ReplaceWrapAsk
    else
      EndReplaceSession;
    Exit;
  end;
  FRepl.AnyMatch := True;
  FRepl.MatchRow := AHit.LineIndex;
  FRepl.MatchCol := AHit.ColIndex;
  FRepl.MatchLen := AHit.Length;
  // The match is shown selected, behind the question.
  SelectHit(AHit);
  EnsureCursorVisible;
  ReplaceAsk;
end;

// What was replaced stays (one undo step); no summary and no "not found".
procedure TEditorWindow.ReplaceCancelled;
var
  Count: Integer;
begin
  Count := FRepl.Count;
  FRepl.AnyMatch := True;
  FRepl.AllMode := False;
  EndReplaceSession;
  if Count = 0 then
    FFindStatus := 'cancelled';
end;

procedure TEditorWindow.ReplaceContext(ARow, ACol, ALen: Integer;
  out APre, AHit, APost: string);
const
  cRoom = 42;
  cPreMax = 14;
  cHitMax = 24;
var
  Line: string;
  PreLen, PostRoom: Integer;
begin
  Line := StringReplace(FDoc.GetLine(ARow), #9, ' ', [rfReplaceAll]);
  AHit := Copy(Line, ACol + 1, ALen);
  if Length(AHit) > cHitMax then
    AHit := Copy(AHit, 1, cHitMax - 3) + '...';
  PreLen := Min(ACol, Min(cPreMax, cRoom - Length(AHit)));
  if ACol > PreLen then
    APre := '...' + Copy(Line, ACol - PreLen + 4, PreLen - 3)
  else
    APre := Copy(Line, ACol - PreLen + 1, PreLen);
  PostRoom := cRoom - Length(APre) - Length(AHit);
  APost := Copy(Line, ACol + ALen + 1, PostRoom);
  if ACol + ALen + PostRoom < Length(Line) then
    APost := Copy(APost, 1, Max(Length(APost) - 3, 0)) + '...';
end;

procedure TEditorWindow.ReplaceAsk;
var
  Line, NewLine, Pre, Hit, Post: string;
  NewLen: Integer;
begin
  Line := FDoc.GetLine(FRepl.MatchRow);
  NewLine := TEditorSearchEngine.ReplaceMatch(Line, FRepl.Find, FRepl.Repl,
    FRepl.MatchCol, FRepl.MatchLen, FRepl.Opts, NewLen);
  ReplaceContext(FRepl.MatchRow, FRepl.MatchCol, FRepl.MatchLen, Pre, Hit, Post);
  FConfirm := ecReplaceAsk;
  FDialog.Open(BuildReplaceAskDialog(ClipForDialog(FRepl.Find, 40),
    ClipForDialog(Copy(NewLine, FRepl.MatchCol + 1, NewLen), 40),
    FRepl.MatchRow + 1, Pre, Hit, Post),
    procedure(const AControlId, AValuesJson: string)
    begin
      ReplaceAskCommand(AControlId);
    end);
  NotifyHost;
end;

procedure TEditorWindow.ReplaceAskCommand(const AControlId: string);
begin
  FDialog.Close;
  FConfirm := ecNone;
  if not FRepl.Active then
  begin
    NotifyHost;
    Exit;
  end;
  if DialogCmdIs(AControlId, 'replace') then
  begin
    ReplaceCurrentMatch;
    ReplaceNextMatch;
  end
  else if DialogCmdIs(AControlId, 'skip') then
  begin
    ReplaceSkipMatch;
    ReplaceNextMatch;
  end
  else if DialogCmdIs(AControlId, 'all') then
  begin
    FRepl.AllMode := True;
    ReplaceCurrentMatch;
    ReplaceNextMatch;
  end
  else
    EndReplaceSession;
end;

procedure TEditorWindow.ReplaceWrapAsk;
var
  Msg: string;
begin
  if FRepl.Forward then
    Msg := T('ui.editor.replaceWrapForward', 'Continue from the beginning?')
  else
    Msg := T('ui.editor.replaceWrapBackward', 'Continue from the end?');
  FConfirm := ecReplaceWrap;
  FDialog.Open(BuildConfirmDialog(T('ui.editor.replaceAskReplace', 'Replace'), Msg),
    procedure(const AControlId, AValuesJson: string)
    begin
      FDialog.Close;
      FConfirm := ecNone;
      if not FRepl.Active then
      begin
        NotifyHost;
        Exit;
      end;
      if not DialogCmdIsAccept(AControlId) then
      begin
        EndReplaceSession;
        Exit;
      end;
      FRepl.Wrapped := True;
      if FRepl.Forward then
      begin
        FRepl.PosRow := 0;
        FRepl.PosCol := 0;
      end
      else
      begin
        FRepl.PosRow := FDoc.LineCount - 1;
        FRepl.PosCol := Length(FDoc.GetLine(FRepl.PosRow));
      end;
      ReplaceNextMatch;
    end);
  NotifyHost;
end;

procedure TEditorWindow.ReplaceCurrentMatch;
var
  Line, NewLine: string;
  NewLen, Delta: Integer;
begin
  Line := FDoc.GetLine(FRepl.MatchRow);
  NewLine := TEditorSearchEngine.ReplaceMatch(Line, FRepl.Find, FRepl.Repl,
    FRepl.MatchCol, FRepl.MatchLen, FRepl.Opts, NewLen);
  if not FRepl.UndoPushed then
  begin
    BreakInsertCoalesce;
    PushUndo;
    FRepl.UndoPushed := True;
  end;
  FDoc.SetLine(FRepl.MatchRow, NewLine);
  Inc(FRepl.Count);
  Delta := NewLen - FRepl.MatchLen;
  // A replacement before the start of the search or the saved cursor on the
  // same line moves them along.
  if (FRepl.MatchRow = FRepl.StartRow) and (FRepl.MatchCol < FRepl.StartCol) then
    Inc(FRepl.StartCol, Delta);
  if (FRepl.MatchRow = FRepl.SavedRow) and (FRepl.MatchCol < FRepl.SavedCol) then
    Inc(FRepl.SavedCol, Delta);
  FRepl.PosRow := FRepl.MatchRow;
  if FRepl.Forward then
    FRepl.PosCol := FRepl.MatchCol + NewLen
  else
    FRepl.PosCol := FRepl.MatchCol;
end;

procedure TEditorWindow.ReplaceSkipMatch;
begin
  FRepl.PosRow := FRepl.MatchRow;
  if FRepl.Forward then
    FRepl.PosCol := FRepl.MatchCol + FRepl.MatchLen
  else
    FRepl.PosCol := FRepl.MatchCol;
end;

procedure TEditorWindow.EndReplaceSession;
var
  Count: Integer;
  AllMode, AnyMatch: Boolean;
  Find: string;
begin
  if not FRepl.Active then
    Exit;
  Count := FRepl.Count;
  AllMode := FRepl.AllMode;
  AnyMatch := FRepl.AnyMatch;
  Find := FRepl.Find;
  FRepl.Active := False;
  FFindText := Find;
  // The cursor goes back to where it was before the replace.
  FCursorRow := FRepl.SavedRow;
  FCursorCol := FRepl.SavedCol;
  ClearSelection;
  ClampCursor;
  EnsureCursorVisible;
  if Count > 0 then
    FFindStatus := Format('replaced %d', [Count])
  else
    FFindStatus := 'not found';
  NotifyHost;
  if not AnyMatch then
    NotFoundMessage(Find)
  else if AllMode and (Count > 0) then
    SearchMessage(T('ui.editor.replacedCount', 'Replaced: %d', [Count]), '');
end;

procedure TEditorWindow.DialogChanged(Sender: TObject);
begin
  NotifyHost;
end;

const
  MaxBlockCol = 4096;

var
  // The text of the last block copied or cut, to paste it back as a block.
  GBlockClip: string;

procedure TEditorWindow.ClearSelection;
begin
  FSelAnchorRow := -1;
  FSelAnchorCol := 0;
  FColumnMode := False;
end;

function TEditorWindow.HasSelection: Boolean;
begin
  if FColumnMode then
    Result := (FSelAnchorRow >= 0) and
      ((FSelAnchorRow <> FCursorRow) or (FSelAnchorCol <> FBlockCol))
  else
    Result := (FSelAnchorRow >= 0) and
      ((FSelAnchorRow <> FCursorRow) or (FSelAnchorCol <> FCursorCol));
end;

function TEditorWindow.ColumnBlockActive: Boolean;
begin
  Result := FColumnMode and HasSelection;
end;

procedure TEditorWindow.CloseDocument;
begin
  AbortScan;
  LeaveMarkdownOverlay;
  FDoc.Close;
  UpdateIndexNotice;
  FURI := '';
  FTopLine := 0;
  FTopSubRow := 0;
  FLeftCol := 0;
  FCursorRow := 0;
  FCursorCol := 0;
  ClearSelection;
  NotifyHost;
end;

procedure TEditorWindow.ScrollLines(ADelta: Integer);
begin
  ScrollBy(ADelta);
end;

function TEditorWindow.HandleMouseWheel(AWheelDelta: Integer): Boolean;
begin
  Result := not DialogOpen and (FSurfaceHandle = 0);
  if Result and FDoc.Ready and not Searching and (AWheelDelta <> 0) then
    ScrollLines(IfThen(AWheelDelta > 0, -1, 1));
end;

function TEditorWindow.ScrollKey(AKey: Word; AShift: TShiftState): Boolean;
const
  cColumnStep = 4;
begin
  Result := True;
  if (not FDoc.Ready) or (AShift * [ssAlt, ssShift] <> []) then
    Exit(False);
  case AKey of
    vkUp: ScrollBy(-1);
    vkDown: ScrollBy(1);
    vkPrior: ScrollBy(-Max(ViewHeight - 1, 1));
    vkNext: ScrollBy(Max(ViewHeight - 1, 1));
    vkHome:
      begin
        ScrollTo(0);
        if FLeftCol <> 0 then
        begin
          FLeftCol := 0;
          NotifyHost;
        end;
      end;
    vkEnd: ScrollTo(MaxInt div 2);
    vkLeft, vkRight:
      begin
        if FWordWrap or FMarkdownMode or FHexMode then
          Exit(False);
        if AKey = vkLeft then
          FLeftCol := Max(FLeftCol - cColumnStep, 0)
        else if PlainTextScroll then
          FLeftCol := Min(MaxLeft, FLeftCol + cColumnStep)
        else
          Inc(FLeftCol, cColumnStep);
        NotifyHost;
      end;
  else
    Result := False;
  end;
end;

function TEditorWindow.DocReady: Boolean;
begin
  Result := FDoc.Ready;
end;

function TEditorWindow.LineCount: Integer;
begin
  if FDoc.Ready then
    Result := FDoc.LineCount
  else
    Result := 0;
end;

function TEditorWindow.LineText(AIndex: Integer): string;
begin
  if FDoc.Ready and (AIndex >= 0) and (AIndex < FDoc.LineCount) then
    Result := FDoc.GetLine(AIndex)
  else
    Result := '';
end;

function TEditorWindow.SearchEmpty: Boolean;
begin
  Result := FindNeedleEmpty;
end;

procedure TEditorWindow.GetViewPos(out ATopLine, ARow, ACol: Integer);
begin
  ATopLine := FTopLine;
  ARow := FCursorRow;
  ACol := FCursorCol;
end;

procedure TEditorWindow.SetViewPos(ATopLine, ARow, ACol: Integer);
begin
  if not FDoc.Ready then
    Exit;
  ClearSelection;
  FCursorRow := ARow;
  FCursorCol := ACol;
  ClampCursor;
  FTopLine := EnsureRange(ATopLine, 0, Max(FDoc.LineCount - 1, 0));
  FTopSubRow := 0;
  EnsureCursorVisible;
  NotifyHost;
end;

class function TEditorWindow.HeadingSlug(const AHeading: string): string;
var
  Ch: Char;
begin
  Result := '';
  for Ch in Trim(AHeading).ToLower do
    if Ch.IsLetterOrDigit or (Ch = '_') or (Ch = '-') then
      Result := Result + Ch
    else if Ch = ' ' then
      Result := Result + '-';
end;

function TEditorWindow.FindAnchorLine(const AAnchor: string): Integer;
var
  I: Integer;
  Line, Want, Id, Rest: string;
begin
  Want := AAnchor.ToLower;
  for I := 0 to LineCount - 1 do
  begin
    Line := TrimLeft(LineText(I));
    // A "<!--id-->" marker names a line in every language of a help topic.
    if TMarkdownParser.SplitLeadingMarker(Line, Id, Rest) and SameText(Id, Want) then
      Exit(I);
    if StartsStr('#', Line) and (HeadingSlug(Line.TrimLeft(['#'])) = Want) then
      Exit(I);
  end;
  Result := -1;
end;

procedure TEditorWindow.ApplyPendingLinkPlace;
var
  Line: Integer;
begin
  if FHasPendingPlace then
  begin
    FHasPendingPlace := False;
    SetViewPos(FPendingPlace.TopLine, FPendingPlace.Row, FPendingPlace.Col);
  end
  else if FPendingAnchor <> '' then
  begin
    Line := FindAnchorLine(FPendingAnchor);
    if Line >= 0 then
      SetViewPos(Line, Line, 0);
  end;
  FPendingAnchor := '';
end;

procedure TEditorWindow.FollowLocalLink(const ATarget: string);
var
  Topic, Anchor, Path: string;
  P, Line: Integer;
  Place: TLinkPlace;
begin
  if (ATarget = '') or FChromeless or FHelpMode or not FDoc.Ready then
    Exit;
  Topic := ATarget;
  Anchor := '';
  P := Pos('#', Topic);
  if P > 0 then
  begin
    Anchor := Copy(Topic, P + 1, MaxInt);
    Topic := Copy(Topic, 1, P - 1);
  end;
  Place.URI := FURI;
  GetViewPos(Place.TopLine, Place.Row, Place.Col);
  if Topic = '' then
  begin
    Line := FindAnchorLine(Anchor);
    if Line < 0 then
      Exit;
    FLinkHistory.Add(Place);
    SetViewPos(Line, Line, 0);
    Exit;
  end;
  Path := TPath.GetFullPath(TPath.Combine(ExtractFilePath(FileUriToPath(FURI)),
    StringReplace(Topic, '/', PathDelim, [rfReplaceAll])));
  // A wiki link names a note without its extension.
  if not FileExists(Path) and (ExtractFileExt(Path) = '') and
     FileExists(Path + '.md') then
    Path := Path + '.md';
  if not FileExists(Path) then
  begin
    Notice(T('ui.editor.linkMissing', 'File not found: %s'), Path, tkWarning);
    Exit;
  end;
  FLinkHistory.Add(Place);
  Open(PathToFileUri(Path), FViewOnly);
  FPendingAnchor := Anchor;
end;

function TEditorWindow.LinkGoBack: Boolean;
var
  Place: TLinkPlace;
begin
  Result := FLinkHistory.Count > 0;
  if not Result then
    Exit;
  Place := FLinkHistory.Last;
  FLinkHistory.Delete(FLinkHistory.Count - 1);
  if SameText(Place.URI, FURI) then
    SetViewPos(Place.TopLine, Place.Row, Place.Col)
  else
  begin
    Open(Place.URI, FViewOnly);
    FPendingPlace := Place;
    FHasPendingPlace := True;
  end;
end;

function TEditorWindow.LinkAtPos(ARow, ACol: Integer; out ATarget: string): Boolean;
var
  MdLine: TMdLine;
  Span: TMdSpan;
begin
  Result := False;
  ATarget := '';
  if not (FMarkdownMode and FDoc.Ready) or (ARow < 0) or
     (ARow >= FDoc.LineCount) then
    Exit;
  MdLine := GetMdLine(ARow);
  for Span in MdLine.Spans do
    if (Span.Kind = mskLink) and (Span.Target <> '') and
       (ACol + 1 >= Span.StartCol) and
       (ACol + 1 < Span.StartCol + Span.Len) then
    begin
      ATarget := Span.Target;
      Exit(True);
    end;
end;

function TEditorWindow.LinkAtCursor(out ATarget: string): Boolean;
begin
  Result := LinkAtPos(FCursorRow, FCursorCol, ATarget);
end;

function TEditorWindow.IsClickNotDrag: Boolean;
begin
  Result := not HasSelection or
    ((FSelAnchorRow = FCursorRow) and (Abs(FSelAnchorCol - FCursorCol) <= 1));
end;

function TEditorWindow.SelectMarkdownLink(AForward: Boolean): Boolean;
var
  Count, Line, Step, I, SpanCol, BestIdx, BestCol: Integer;
  MdLine: TMdLine;
  Better: Boolean;
begin
  Result := False;
  if not (FMarkdownMode and FDoc.Ready) or (FDoc.LineCount = 0) then
    Exit;
  Count := FDoc.LineCount;
  Line := EnsureRange(FCursorRow, 0, Count - 1);
  // Step 0 looks only past the cursor on its own line; Step = Count comes
  // back to that line from the other side (wrap-around).
  for Step := 0 to Count do
  begin
    MdLine := GetMdLine(Line);
    BestIdx := -1;
    BestCol := 0;
    for I := 0 to High(MdLine.Spans) do
    begin
      if (MdLine.Spans[I].Kind <> mskLink) or (MdLine.Spans[I].Target = '') then
        Continue;
      SpanCol := MdLine.Spans[I].StartCol - 1;
      if AForward then
        Better := ((Step > 0) or (SpanCol > FCursorCol)) and
          ((BestIdx < 0) or (SpanCol < BestCol))
      else
        Better := ((Step > 0) or (SpanCol < FCursorCol)) and
          ((BestIdx < 0) or (SpanCol > BestCol));
      if Better then
      begin
        BestIdx := I;
        BestCol := SpanCol;
      end;
    end;
    if BestIdx >= 0 then
    begin
      // Anchor at the end, cursor on the first char: the link is shown
      // selected and LinkAtCursor still finds it.
      FColumnMode := False;
      FSelAnchorRow := Line;
      FSelAnchorCol := BestCol + MdLine.Spans[BestIdx].Len;
      FCursorRow := Line;
      FCursorCol := BestCol;
      EnsureCursorVisible;
      NotifyHost;
      Exit(True);
    end;
    if AForward then
      Line := (Line + 1) mod Count
    else
      Line := (Line - 1 + Count) mod Count;
  end;
end;

class function TEditorWindow.IsExternalLink(const ATarget: string): Boolean;
var
  P, I: Integer;
begin
  // RFC 3986 scheme: a letter, then letters / digits / "+-.". Two chars at
  // least, so "C:\docs\a.md" stays a local path.
  P := Pos(':', ATarget);
  if (P < 3) or not CharInSet(ATarget[1], ['A'..'Z', 'a'..'z']) then
    Exit(False);
  for I := 2 to P - 1 do
    if not CharInSet(ATarget[I], ['A'..'Z', 'a'..'z', '0'..'9', '+', '-', '.']) then
      Exit(False);
  Result := True;
end;

procedure TEditorWindow.OpenExternalLink(const AUrl: string);
const
  cShownUrl = 54; // the "details" label of updatemsg.json
var
  Url, Shown: string;
  Decl: TDialogDeclaration;
begin
  Url := Trim(AUrl);
  // Chromeless (Quick View) draws no dialogs.
  if (Url = '') or FChromeless or (FConfirm <> ecNone) or FDialog.Visible then
    Exit;
  // A document can carry any scheme; only web and mail links are handed to the
  // shell, since other handlers (search-ms:, ms-msdt:, file:) can run programs.
  Shown := LowerCase(Copy(Url, 1, Pos(':', Url)));
  if (Shown <> 'http:') and (Shown <> 'https:') and (Shown <> 'mailto:') and
     (Shown <> 'ftp:') and (Shown <> 'ftps:') then
  begin
    Notice(T('ui.editor.openLinkFailed', 'Cannot open %s'), Url, tkWarning);
    Exit;
  end;
  // The whole address matters when deciding: keep both ends of a long one.
  Shown := Url;
  if Length(Shown) > cShownUrl then
    Shown := Copy(Shown, 1, cShownUrl - 16) + '...' +
      Copy(Shown, Length(Shown) - 12, 13);
  Decl := BuildUpdateMessageDialog(
    T('ui.editor.openLinkMsg', 'Open the link in the default application?'),
    Shown, T('ui.editor.openLinkOk', 'Open'), True);
  DialogSetTitle(Decl, T('ui.editor.openLinkTitle', 'Open link'));
  FConfirm := ecOpenLink;
  FDialog.Open(Decl,
    procedure(const AControlId, AValuesJson: string)
    begin
      FDialog.Close;
      FConfirm := ecNone;
      if DialogCmdIsOk(AControlId) and not ShellOpenUrl(Url) then
        Notice(T('ui.editor.openLinkFailed', 'Cannot open %s'), Url, tkWarning);
      NotifyHost;
    end);
  NotifyHost;
end;

function TEditorWindow.DialogOpen: Boolean;
begin
  Result := Assigned(FDialog) and FDialog.Visible;
end;

function TEditorWindow.DialogHelpTopic: string;
begin
  if Assigned(FDialog) then
    Result := FDialog.HelpTopic
  else
    Result := '';
end;

procedure TEditorWindow.EnsureSelAnchor;
begin
  // Extending with Shift alone turns a block back into a stream selection.
  FColumnMode := False;
  if FSelAnchorRow < 0 then
  begin
    FSelAnchorRow := FCursorRow;
    FSelAnchorCol := FCursorCol;
  end;
end;

procedure TEditorWindow.GetSelRange(out ARow1, ACol1, ARow2, ACol2: Integer);
begin
  if FColumnMode then
  begin
    GetBlockRect(ARow1, ACol1, ARow2, ACol2);
    Exit;
  end;
  if (FSelAnchorRow < FCursorRow) or
     ((FSelAnchorRow = FCursorRow) and (FSelAnchorCol <= FCursorCol)) then
  begin
    ARow1 := FSelAnchorRow;
    ACol1 := FSelAnchorCol;
    ARow2 := FCursorRow;
    ACol2 := FCursorCol;
  end
  else
  begin
    ARow1 := FCursorRow;
    ACol1 := FCursorCol;
    ARow2 := FSelAnchorRow;
    ACol2 := FSelAnchorCol;
  end;
end;

procedure TEditorWindow.GetBlockRect(out ARow1, ACol1, ARow2, ACol2: Integer);
begin
  ARow1 := Min(FSelAnchorRow, FCursorRow);
  ARow2 := Max(FSelAnchorRow, FCursorRow);
  ACol1 := Min(FSelAnchorCol, FBlockCol);
  ACol2 := Max(FSelAnchorCol, FBlockCol);
end;

function TEditorWindow.BlockAllowed: Boolean;
begin
  Result := FDoc.Ready and not FHexMode and not FMarkdownMode and not FWordWrap;
end;

function TEditorWindow.VirtualColAt(ALocalCol, ARow: Integer): Integer;
begin
  Result := Min(EditorCharAtCell(DocLineOrEmpty(ARow), 0, FLeftCol + Max(ALocalCol - 1, 0)),
    MaxBlockCol);
end;

// A rectangle can intersect different halves of a pair on different rows.
procedure BlockLineRange(const Line: string; C1, C2: Integer; out L, R: Integer);
begin
  L := C1 - Ord(InsideUtf16Pair(Line, C1));
  if C1 = C2 then
    R := L
  else
    R := C2 + Ord(InsideUtf16Pair(Line, C2));
end;

procedure TEditorWindow.SetBlockCaret(ACol: Integer);
begin
  FSelAnchorCol := ACol;
  FBlockCol := ACol;
  FCursorCol := Min(ACol, Length(FDoc.GetLine(FCursorRow)));
  ClampCursor;
end;

procedure TEditorWindow.MoveBlockCursor(ARowDelta, AColDelta: Integer);
var
  LineLen: Integer;
begin
  if not FDoc.Ready then
    Exit;
  if not BlockAllowed then
  begin
    // Hex, Markdown and wrapped views have no columns to cut: a stream
    // selection is the closest thing.
    if AColDelta = BlockColHome then
      GotoLineHome(True)
    else if AColDelta = BlockColEnd then
      GotoLineEnd(True)
    else
      MoveCursor(ARowDelta, AColDelta, True);
    Exit;
  end;
  BreakInsertCoalesce;
  ClampCursor;
  if not FColumnMode then
  begin
    if FSelAnchorRow < 0 then
    begin
      FSelAnchorRow := FCursorRow;
      FSelAnchorCol := FCursorCol;
    end;
    FBlockCol := FCursorCol;
    FColumnMode := True;
  end;
  FCursorRow := EnsureRange(FCursorRow + ARowDelta, 0, Max(FDoc.LineCount - 1, 0));
  LineLen := Length(FDoc.GetLine(FCursorRow));
  if AColDelta = BlockColHome then
    FBlockCol := 0
  else if AColDelta = BlockColEnd then
    FBlockCol := LineLen
  else
    FBlockCol := EnsureRange(FBlockCol + AColDelta, 0, MaxBlockCol);
  if (AColDelta <> 0) and InsideUtf16Pair(FDoc.GetLine(FCursorRow), FBlockCol) then
    Inc(FBlockCol, Sign(AColDelta));
  FCursorCol := Min(FBlockCol, LineLen);
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

function TEditorWindow.DeleteBlock(AKeepCaret: Boolean): Boolean;
var
  R1, C1, R2, C2, R, L, Stop: Integer;
  Line: string;
begin
  Result := False;
  if not HasSelection then
    Exit;
  GetBlockRect(R1, C1, R2, C2);
  if C2 > C1 then
    for R := R1 to R2 do
    begin
      Line := FDoc.GetLine(R);
      BlockLineRange(Line, C1, C2, L, Stop);
      Delete(Line, L + 1, Stop - L);
      FDoc.SetLine(R, Line);
    end;
  if AKeepCaret and (R2 > R1) then
    SetBlockCaret(C1)
  else
  begin
    FCursorRow := R1;
    FCursorCol := C1;
    ClearSelection;
  end;
  ClampCursor;
  Result := True;
end;

function EditorTabSpaces(const ALine: string; ACol: Integer): string;
begin
  Result := StringOfChar(' ', EditorCharWidth(#9, EditorCells(ALine, 0, ACol)));
end;

procedure TEditorWindow.TypeIntoBlock(const AText: string);
var
  R1, C1, R2, C2, R, CaretCol, L, Stop: Integer;
  Line, Piece: string;
begin
  GetBlockRect(R1, C1, R2, C2);
  CaretCol := C1;
  for R := R1 to R2 do
  begin
    Line := FDoc.GetLine(R);
    BlockLineRange(Line, C1, C2, L, Stop);
    Delete(Line, L + 1, Stop - L);
    if Length(Line) < L then
      Line := Line + StringOfChar(' ', L - Length(Line));
    Piece := AText;
    if GEditorTabSpaces and (AText = #9) then
      Piece := EditorTabSpaces(Line, L);
    Insert(Piece, Line, L + 1);
    FDoc.SetLine(R, Line);
    if R = FCursorRow then
      CaretCol := L + Length(Piece);
  end;
  if R2 > R1 then
    SetBlockCaret(CaretCol)
  else
  begin
    FCursorRow := R1;
    FCursorCol := CaretCol;
    ClearSelection;
  end;
end;

procedure TEditorWindow.EraseInBlock(ABackspace: Boolean);
var
  R1, C1, R2, C2, R, L, Stop, CaretCol: Integer;
  Line: string;
begin
  CaretCol := FCursorCol;
  GetBlockRect(R1, C1, R2, C2);
  if C2 > C1 then
  begin
    DeleteBlock(True);
    Exit;
  end;
  // An empty block over several rows: one character per row, left of the
  // caret column for Backspace and at it for Delete.
  for R := R1 to R2 do
  begin
    Line := FDoc.GetLine(R);
    if ABackspace then
      BlockLineRange(Line, Max(0, C1 - 1), C1, L, Stop)
    else
      BlockLineRange(Line, C1, C1 + 1, L, Stop);
    Delete(Line, L + 1, Stop - L);
    if R = FCursorRow then
      CaretCol := L;
    FDoc.SetLine(R, Line);
  end;
  SetBlockCaret(CaretCol);
end;

procedure TEditorWindow.InsertBlockText(const AText: string);
var
  Parts: TArray<string>;
  Text, Line: string;
  I, Row, Col, InsertCol: Integer;
begin
  InsertCol := FCursorCol;
  Text := StringReplace(AText, #13#10, #10, [rfReplaceAll]);
  Text := StringReplace(Text, #13, #10, [rfReplaceAll]);
  Parts := Text.Split([#10]);
  Row := FCursorRow;
  Col := FCursorCol;
  for I := 0 to High(Parts) do
  begin
    Line := FDoc.GetLine(Row + I);
    if Length(Line) < Col then
      Line := Line + StringOfChar(' ', Col - Length(Line));
    InsertCol := Col - Ord(InsideUtf16Pair(Line, Col));
    Insert(Parts[I], Line, InsertCol + 1);
    FDoc.SetLine(Row + I, Line);
  end;
  FCursorRow := Row + High(Parts);
  FCursorCol := InsertCol + Length(Parts[High(Parts)]);
  ClearSelection;
end;

function TEditorWindow.IsCellSelected(ARow, ACol: Integer): Boolean;
var
  R1, C1, R2, C2: Integer;
begin
  Result := False;
  if not HasSelection then
    Exit;
  GetSelRange(R1, C1, R2, C2);
  if (ARow < R1) or (ARow > R2) then
    Exit;
  if FColumnMode then
    Exit((ACol >= C1) and (ACol < C2));
  if R1 = R2 then
    Result := (ACol >= C1) and (ACol < C2)
  else if ARow = R1 then
    Result := ACol >= C1
  else if ARow = R2 then
    Result := ACol < C2
  else
    Result := True;
end;

procedure TEditorWindow.PaintVisibleSelection(AY, ALineIdx, AAbsBase: Integer;
  const AVis: string);
var
  I: Integer;
begin
  // Panel file-mark cSelected* often shares BodyBg. Text selection uses
  // SelFg/SelBg, which themes fill with a pair that contrasts the body.
  for I := 1 to Length(AVis) do
    if IsCellSelected(ALineIdx, AAbsBase + I - 1) then
      PutGridText(Buffer, I, AY, AVis[I], FThemeColors.SelFg, FThemeColors.SelBg);
end;

procedure TEditorWindow.PaintTextSelection(AY, ALineIdx, AAbsBase: Integer;
  const AVis: string; ATextW, AOrigin, APad: Integer);
var
  Cell, Idx, W, K: Integer;
  Ch: Char;
  Pair: Boolean;
begin
  if (AY < 0) or (AY > High(Buffer)) or not HasSelection then
    Exit;
  Cell := 0;
  Idx := 0;
  while Cell < ATextW do
  begin
    // Cells past the end of the text stand for the line break and the blank
    // area, one cell per position.
    if Idx < Length(AVis) then
      Ch := AVis[Idx + 1]
    else
      Ch := ' ';
    W := Min(ATextW - Cell, EditorCharWidth(Ch, AOrigin + Cell));
    Pair := InsideUtf16Pair(AVis, Idx + 1);
    if Pair then
      W := Min(2, ATextW - Cell);
    if IsCellSelected(ALineIdx, AAbsBase + Idx) or
       (Pair and IsCellSelected(ALineIdx, AAbsBase + Idx + 1)) then
      for K := 0 to W - 1 do
        if 1 + APad + Cell + K <= High(Buffer[AY]) then
        begin
          Buffer[AY][1 + APad + Cell + K].FgColor := FThemeColors.SelFg;
          Buffer[AY][1 + APad + Cell + K].BgColor := FThemeColors.SelBg;
        end;
    Inc(Cell, W);
    Inc(Idx, 1 + Ord(Pair));
  end;
end;

function TEditorWindow.SelectionText: string;
begin
  Result := SelectedText;
end;

function TEditorWindow.DocLineOrEmpty(ALineIdx: Integer): string;
begin
  if FDoc.Ready and (ALineIdx >= 0) and (ALineIdx < FDoc.LineCount) then
    Result := FDoc.GetLine(ALineIdx)
  else
    Result := '';
end;

function TEditorWindow.CursorLineText(ALineIdx: Integer): string;
begin
  if FMarkdownMode and not FHexMode then
    Result := GetMdLine(ALineIdx).DisplayText
  else
    Result := FDoc.GetLine(ALineIdx);
end;

function TEditorWindow.SelectedText: string;
var
  R1, C1, R2, C2, R, L, Stop: Integer;
  Line: string;
  Parts: TArray<string>;
begin
  Result := '';
  if not HasSelection then
    Exit;
  GetSelRange(R1, C1, R2, C2);
  if FColumnMode then
  begin
    SetLength(Parts, R2 - R1 + 1);
    for R := R1 to R2 do
    begin
      Line := CursorLineText(R);
      BlockLineRange(Line, C1, C2, L, Stop);
      Parts[R - R1] := Copy(Line, L + 1, Stop - L);
    end;
    Result := string.Join(#10, Parts);
    Exit;
  end;
  if R1 = R2 then
  begin
    Line := CursorLineText(R1);
    Result := Copy(Line, C1 + 1, C2 - C1);
    Exit;
  end;
  SetLength(Parts, R2 - R1 + 1);
  Line := CursorLineText(R1);
  Parts[0] := Copy(Line, C1 + 1, MaxInt);
  for R := R1 + 1 to R2 - 1 do
    Parts[R - R1] := CursorLineText(R);
  Line := CursorLineText(R2);
  Parts[R2 - R1] := Copy(Line, 1, C2);
  Result := string.Join(#10, Parts);
end;

function TEditorWindow.DeleteSelection: Boolean;
var
  R1, C1, R2, C2, R: Integer;
  First, Last, Merged: string;
begin
  Result := False;
  if not HasSelection then
    Exit;
  if FColumnMode then
    Exit(DeleteBlock(False));
  GetSelRange(R1, C1, R2, C2);
  First := FDoc.GetLine(R1);
  Last := FDoc.GetLine(R2);
  if R1 = R2 then
  begin
    Delete(First, C1 + 1, C2 - C1);
    FDoc.SetLine(R1, First);
  end
  else
  begin
    Merged := Copy(First, 1, C1) + Copy(Last, C2 + 1, MaxInt);
    FDoc.SetLine(R1, Merged);
    for R := R2 downto R1 + 1 do
      FDoc.DeleteLine(R);
  end;
  FCursorRow := R1;
  FCursorCol := C1;
  ClearSelection;
  ClampCursor;
  Result := True;
end;

procedure TEditorWindow.SelectAll;
begin
  if not FDoc.Ready then
    Exit;
  FColumnMode := False;
  FSelAnchorRow := 0;
  FSelAnchorCol := 0;
  if FHexMode then
    TEditorHexFormatter.SelectAllEnd(FDoc.ByteCount, TextWidth, FCursorRow, FCursorCol)
  else
  begin
    FCursorRow := Max(FDoc.LineCount - 1, 0);
    FCursorCol := Length(CursorLineText(FCursorRow));
  end;
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.MoveCursor(ARowDelta, AColDelta: Integer; AExtendSel: Boolean);
var
  TextW, CurDisp, TargetDisp, NewRow, CharOffset, SegCol, MaxDisp, ChunkEnd: Integer;
  Line: string;
begin
  BreakInsertCoalesce;
  if AExtendSel then
    EnsureSelAnchor
  else
    ClearSelection;

  TextW := TextWidth;
  if FMarkdownMode and FDoc.Ready and (TextW > 0) and (ARowDelta <> 0) then
  begin
    MoveMarkdownCursorRows(ARowDelta, TextW);
    Inc(FCursorCol, AColDelta);
  end
  else if WrapActive and (ARowDelta <> 0) then
  begin
    CurDisp := MapLineToDisplayRow(FCursorRow, WrapCaretOffset, TextW);
    TargetDisp := CurDisp + ARowDelta;
    if TargetDisp < 0 then
      TargetDisp := 0;
    MaxDisp := Max(GetWrappedRowCount(TextW) - 1, 0);
    if TargetDisp > MaxDisp then
      TargetDisp := MaxDisp;

    if MapDisplayRowToLine(CurDisp, TextW, NewRow, CharOffset) then
      SegCol := EditorCells(DocLineOrEmpty(FCursorRow), CharOffset, FCursorCol, 0)
    else
      SegCol := 0;
    if MapDisplayRowToLine(TargetDisp, TextW, NewRow, CharOffset) then
    begin
      FCursorRow := NewRow;
      if FViewOnly then
      begin
        Line := DocLineOrEmpty(NewRow);
        ChunkEnd := CharOffset + WrapChunkLen(Line, CharOffset, TextW);
        if ChunkEnd < Length(Line) then
          Dec(ChunkEnd);
        FCursorCol := Min(ChunkEnd, EditorCharAtCell(Line, CharOffset, SegCol, 0));
      end
      else
        FCursorCol := WrapHit(NewRow, CharOffset, SegCol);
    end;
  end
  else if (ARowDelta <> 0) and not FHexMode and (FDoc.LineCount > 0) then
  begin
    SegCol := EditorCells(DocLineOrEmpty(FCursorRow), 0, FCursorCol);
    FCursorRow := EnsureRange(FCursorRow + ARowDelta, 0, FDoc.LineCount - 1);
    FCursorCol := EditorCharAtCell(DocLineOrEmpty(FCursorRow), 0, SegCol) + AColDelta;
  end
  else
  begin
    Inc(FCursorRow, ARowDelta);
    Inc(FCursorCol, AColDelta);
    if (AColDelta > 0) and not FHexMode and FDoc.Ready and
       InsideUtf16Pair(CursorLineText(FCursorRow), FCursorCol) then
      Inc(FCursorCol);
  end;

  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

// PgUp/PgDn move the view and the cursor one page together, so the cursor
// stays on the same screen row. A wrapped view counts screen rows instead of
// lines; the Markdown view keeps the plain cursor move.
procedure TEditorWindow.PageCursor(ADown, AExtendSel: Boolean);
var
  Page, ScreenRow: Integer;
  Wrapped: Boolean;
begin
  Page := Max(ViewHeight, 1);
  if not ADown then
    Page := -Page;
  if FMarkdownMode then
  begin
    MoveCursor(Page, 0, AExtendSel);
    Exit;
  end;
  Wrapped := WrapActive;
  if Wrapped then
  begin
    ScreenRow := MapLineToDisplayRow(FCursorRow, WrapCaretOffset, TextWidth) - FTopLine;
    MoveCursor(Page, 0, AExtendSel);
    ScrollTo(MapLineToDisplayRow(FCursorRow, WrapCaretOffset, TextWidth) - ScreenRow);
  end
  else
  begin
    ScreenRow := FCursorRow - FTopLine;
    MoveCursor(Page, 0, AExtendSel);
    ScrollTo(FCursorRow - ScreenRow);
  end;
  EnsureCursorVisible;
end;

procedure TEditorWindow.ClearHistory;
begin
  if Assigned(FUndoBuffer) then
    FUndoBuffer.Clear;
  FCoalesceInsert := False;
end;

procedure TEditorWindow.BreakInsertCoalesce;
begin
  FCoalesceInsert := False;
end;

procedure TEditorWindow.PushUndo;
var
  E: TEditorUndoEntry;
begin
  if not Assigned(FUndoBuffer) then
    Exit;
  if FHexMode then
    begin
      E.Bytes := FDoc.SnapshotBytes;
      E.Changed := FDoc.SnapshotChanged;
    end
  else
    E.Lines := FDoc.SnapshotLines;
  E.HexMode := FHexMode;
  E.CursorRow := FCursorRow;
  E.CursorCol := FCursorCol;
  FUndoBuffer.PushState(E);
end;

procedure TEditorWindow.ApplySnapshot(const AEntry: TEditorUndoEntry);
begin
  if AEntry.HexMode then
    FDoc.RestoreBytes(AEntry.Bytes, True, AEntry.Changed)
  else
    FDoc.RestoreLines(AEntry.Lines, True);
  FCursorRow := AEntry.CursorRow;
  FCursorCol := AEntry.CursorCol;
  ClearSelection;
  ClampCursor;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.UndoEdit;
var
  Cur, Prev: TEditorUndoEntry;
begin
  if not CanEdit or not Assigned(FUndoBuffer) or not FUndoBuffer.CanUndo then
    Exit;
  BreakInsertCoalesce;
  Cur.Lines := FDoc.SnapshotLines;
  Cur.Bytes := FDoc.SnapshotBytes;
  Cur.Changed := FDoc.SnapshotChanged;
  Cur.HexMode := FHexMode;
  Cur.CursorRow := FCursorRow;
  Cur.CursorCol := FCursorCol;
  FUndoBuffer.PushRedo(Cur);
  Prev := FUndoBuffer.PopUndoState;
  ApplySnapshot(Prev);
end;

procedure TEditorWindow.RedoEdit;
var
  Cur, Next: TEditorUndoEntry;
begin
  if not CanEdit or not Assigned(FUndoBuffer) or not FUndoBuffer.CanRedo then
    Exit;
  BreakInsertCoalesce;
  Cur.Lines := FDoc.SnapshotLines;
  Cur.Bytes := FDoc.SnapshotBytes;
  Cur.Changed := FDoc.SnapshotChanged;
  Cur.HexMode := FHexMode;
  Cur.CursorRow := FCursorRow;
  Cur.CursorCol := FCursorCol;
  FUndoBuffer.PushState(Cur);
  Next := FUndoBuffer.PopRedoState;
  ApplySnapshot(Next);
end;

function TEditorWindow.ClipboardGetText: string;
begin
  Result := uClipboardService.GetClipboardText;
end;

procedure TEditorWindow.ClipboardSetText(const AText: string);
begin
  uClipboardService.SetClipboardText(AText);
end;

procedure TEditorWindow.RememberBlockClip;
begin
  if FColumnMode and (FSelAnchorRow <> FCursorRow) then
    GBlockClip := SelectedText
  else
    GBlockClip := '';
end;

procedure TEditorWindow.CopySelectionOrLine;
begin
  if not FDoc.Ready then
    Exit;
  ClampCursor;
  if HasSelection then
  begin
    ClipboardSetText(SelectedText);
    RememberBlockClip;
    Notice(T('ui.toast.copiedSelection', 'Selected text copied to the clipboard'));
  end
  else
  begin
    ClipboardSetText(FDoc.GetLine(FCursorRow));
    Notice(T('ui.toast.copiedLine', 'Line %s copied to the clipboard'),
      IntToStr(FCursorRow + 1));
  end;
end;

procedure TEditorWindow.CutSelectionOrLine;
begin
  if not CanEdit then
    Exit;
  ClampCursor;
  BreakInsertCoalesce;
  if HasSelection then
  begin
    PushUndo;
    ClipboardSetText(SelectedText);
    RememberBlockClip;
    DeleteSelection;
    EnsureCursorVisible;
    NotifyHost;
    Exit;
  end;
  PushUndo;
  ClipboardSetText(FDoc.GetLine(FCursorRow));
  RemoveCurrentLine;
end;

procedure TEditorWindow.PasteText;
var
  Text: string;
begin
  if not CanEdit then
    Exit;
  Text := ClipboardGetText;
  if Text = '' then
    Exit;
  InsertText(Text);
end;

procedure TEditorWindow.InsertText(const AText: string);
var
  Text, Line, Left, Right, Piece: string;
  Parts: TArray<string>;
  I: Integer;
begin
  Text := AText;
  ClampCursor;
  BreakInsertCoalesce;
  PushUndo;
  if HasSelection then
    DeleteSelection;
  Text := StringReplace(Text, #13#10, #10, [rfReplaceAll]);
  Text := StringReplace(Text, #13, #10, [rfReplaceAll]);
  if (GBlockClip <> '') and (Text = GBlockClip) and BlockAllowed then
  begin
    InsertBlockText(Text);
    EnsureCursorVisible;
    NotifyHost;
    Exit;
  end;
  Parts := Text.Split([#10]);
  if Length(Parts) = 0 then
    Exit;
  Line := FDoc.GetLine(FCursorRow);
  Left := Copy(Line, 1, FCursorCol);
  Right := Copy(Line, FCursorCol + 1, MaxInt);
  if Length(Parts) = 1 then
  begin
    Piece := Left + Parts[0] + Right;
    FDoc.SetLine(FCursorRow, Piece);
    FCursorCol := Length(Left) + Length(Parts[0]);
  end
  else
  begin
    FDoc.SetLine(FCursorRow, Left + Parts[0]);
    for I := 1 to High(Parts) - 1 do
      FDoc.InsertLine(FCursorRow + I, Parts[I]);
    FDoc.InsertLine(FCursorRow + High(Parts), Parts[High(Parts)] + Right);
    Inc(FCursorRow, High(Parts));
    FCursorCol := Length(Parts[High(Parts)]);
  end;
  ClearSelection;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.InsertChar(ACh: Char);
var
  Line, Piece: string;
  ExpandTab: Boolean;
begin
  if FViewOnly then
    Exit;
  if not CanEdit then
  begin
    TryUnlockEdit;
    Exit;
  end;
  if FHexMode then
  begin
    HexTypeChar(ACh);
    Exit;
  end;
  ClampCursor;
  ExpandTab := (ACh = #9) and GEditorTabSpaces;
  if FColumnMode and HasSelection then
  begin
    if ExpandTab or not FCoalesceInsert then
      PushUndo;
    FCoalesceInsert := not ExpandTab;
    TypeIntoBlock(ACh);
    EnsureCursorVisible;
    NotifyHost;
    Exit;
  end;
  if HasSelection then
  begin
    BreakInsertCoalesce;
    PushUndo;
    DeleteSelection;
  end
  else if ExpandTab or not FCoalesceInsert then
    PushUndo;
  FCoalesceInsert := not ExpandTab;
  Line := FDoc.GetLine(FCursorRow);
  if ExpandTab then
    Piece := EditorTabSpaces(Line, FCursorCol)
  else
    Piece := ACh;
  Insert(Piece, Line, FCursorCol + 1);
  FDoc.SetLine(FCursorRow, Line);
  Inc(FCursorCol, Length(Piece));
  ClearSelection;
  if GEditorAutoWrap and not ExpandTab and (ACh <> ' ') then
    WrapLongLine;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.DoBackspace;
var
  Line, Prev: string;
begin
  if FViewOnly then
    Exit;
  if not CanEdit then
  begin
    TryUnlockEdit;
    Exit;
  end;
  if FHexMode then
  begin
    HexDeleteAtCursor(True);
    Exit;
  end;
  ClampCursor;
  BreakInsertCoalesce;
  if HasSelection then
  begin
    PushUndo;
    if FColumnMode then
      EraseInBlock(True)
    else
      DeleteSelection;
    EnsureCursorVisible;
    NotifyHost;
    Exit;
  end;
  PushUndo;
  if FCursorCol > 0 then
  begin
    Line := FDoc.GetLine(FCursorRow);
    Dec(FCursorCol);
    if InsideUtf16Pair(Line, FCursorCol) then
      Dec(FCursorCol);
    Delete(Line, FCursorCol + 1, 1 + Ord(InsideUtf16Pair(Line, FCursorCol + 1)));
    FDoc.SetLine(FCursorRow, Line);
  end
  else if FCursorRow > 0 then
  begin
    Prev := FDoc.GetLine(FCursorRow - 1);
    Line := FDoc.GetLine(FCursorRow);
    FCursorCol := Length(Prev);
    FDoc.SetLine(FCursorRow - 1, Prev + Line);
    FDoc.DeleteLine(FCursorRow);
    Dec(FCursorRow);
  end;
  ClearSelection;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.DoDelete;
var
  Line, Next: string;
begin
  if FViewOnly then
    Exit;
  if not CanEdit then
  begin
    TryUnlockEdit;
    Exit;
  end;
  if FHexMode then
  begin
    HexDeleteAtCursor(False);
    Exit;
  end;
  ClampCursor;
  BreakInsertCoalesce;
  if HasSelection then
  begin
    PushUndo;
    if FColumnMode then
      EraseInBlock(False)
    else
      DeleteSelection;
    EnsureCursorVisible;
    NotifyHost;
    Exit;
  end;
  PushUndo;
  Line := FDoc.GetLine(FCursorRow);
  if FCursorCol < Length(Line) then
  begin
    Delete(Line, FCursorCol + 1, 1 + Ord(InsideUtf16Pair(Line, FCursorCol + 1)));
    FDoc.SetLine(FCursorRow, Line);
  end
  else if FCursorRow < FDoc.LineCount - 1 then
  begin
    Next := FDoc.GetLine(FCursorRow + 1);
    FDoc.SetLine(FCursorRow, Line + Next);
    FDoc.DeleteLine(FCursorRow + 1);
  end;
  ClearSelection;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.DoEnter;
var
  Line, Left, Right, Indent: string;
  N: Integer;
begin
  // Markdown Viewer: Enter on an external link offers to open it (the Help
  // window follows its own topic links before the key gets here).
  if FMarkdownMode and not FHelpMode and LinkAtCursor(Line) then
  begin
    if IsExternalLink(Line) then
      OpenExternalLink(Line)
    else
      FollowLocalLink(Line);
    Exit;
  end;
  if FHexMode or (not CanEdit) then
    Exit;
  ClampCursor;
  BreakInsertCoalesce;
  PushUndo;
  if HasSelection then
    DeleteSelection;
  Line := FDoc.GetLine(FCursorRow);
  Left := Copy(Line, 1, FCursorCol);
  Right := Copy(Line, FCursorCol + 1, MaxInt);
  // With auto-indent the new line starts with the leading blanks of the line it
  // was split from (only those left of the cursor).
  N := 0;
  if GEditorAutoIndent then
    while (N < Length(Left)) and ((Left[N + 1] = ' ') or (Left[N + 1] = #9)) do
      Inc(N);
  Indent := Copy(Left, 1, N);
  FDoc.SetLine(FCursorRow, Left);
  FDoc.InsertLine(FCursorRow + 1, Indent + Right);
  Inc(FCursorRow);
  FCursorCol := Length(Indent);
  ClearSelection;
  EnsureCursorVisible;
  NotifyHost;
end;

procedure TEditorWindow.OpenFindDialog;
begin
  AbortScan;
  if not FDoc.Ready then
    Exit;
  FFindStatus := '';
  SeedFindFromHistory;
  FDialogs.OpenFind(FFindText);
  NotifyHost;
end;

function TEditorWindow.WordAtCursor: string;
var
  Line: string;
  WStart, WEnd: Integer;
begin
  Result := '';
  if not FDoc.Ready then
    Exit;
  ClampCursor;
  Line := CursorLineText(FCursorRow);
  TextWordRangeAt(Line, FCursorCol, WStart, WEnd);
  Result := Copy(Line, WStart + 1, WEnd - WStart);
end;

function TEditorWindow.SelectionForSearch: string;
var
  P: Integer;
begin
  if HasSelection then
    Result := SelectedText
  else if FDoc.Ready then
  begin
    ClampCursor;
    Result := CursorLineText(FCursorRow);
  end
  else
    Result := '';
  // A search never spans a line break: the first line of a multi-line
  // selection is what can be found.
  P := Pos(#10, Result);
  if P > 0 then
    Result := Copy(Result, 1, P - 1);
end;

procedure TEditorWindow.BadPatternMessage(const AError: string);
begin
  FFindStatus := 'bad pattern';
  SearchMessage(T('ui.editor.badPatternMsg', 'Invalid regular expression'), AError);
  NotifyHost;
end;

procedure TEditorWindow.SearchMessage(const AMessage, ADetails: string);
var
  Decl: TDialogDeclaration;
begin
  if FChromeless or (FConfirm <> ecNone) or FDialog.Visible then
    Exit;
  Decl := BuildUpdateMessageDialog(AMessage, ADetails, '', False);
  DialogSetTitle(Decl, T('ui.editor.notFoundTitle', 'Search'));
  FConfirm := ecNotFound;
  FDialog.Open(Decl,
    procedure(const AControlId, AValuesJson: string)
    begin
      FDialog.Close;
      FConfirm := ecNone;
      NotifyHost;
    end);
end;

// In the hex dump the cursor and selection are (dump row, byte in row), so the
// text engine cannot be used: the query is matched against the raw bytes, first
// as UTF-8 text, then as a hex pattern ("4D 5A ?? 90").
procedure TEditorWindow.HexFindMatch(AForward: Boolean);
var
  Needle, Err: string;
  Per, Start, Hit, Len, I, Candidate, Skip: Integer;
  Opts: TSearchOptions;
  Forward: Boolean;
  Candidates: TArray<TArray<Integer>>;
  Pattern: TArray<Integer>;
  Bytes: TBytes;
  GetB: TGetByteFunc;
  Job: TEditorScanJob;
  R1, C1, R2, C2: Integer;
begin
  AbortScan;
  Needle := FFindText;
  if (Trim(Needle) = '') or (FDoc.ByteCount = 0) then
  begin
    FFindStatus := 'not found';
    NotifyHost;
    Exit;
  end;
  Opts := GEditorSearchOptions;
  Per := HexBytesPerRow;
  ClampCursor;
  Forward := AForward <> Opts.SearchBackwards;

  Bytes := TEncoding.UTF8.GetBytes(Needle);
  SetLength(Pattern, Length(Bytes));
  for I := 0 to High(Bytes) do
    Pattern[I] := Bytes[I];
  Candidates := [Pattern];
  if TryParseHexPattern(Needle, Pattern, Err) then
    Candidates := Candidates + [Pattern];

  if Forward then
    Start := TEditorHexFormatter.AbsoluteByteIndex(FCursorRow, FCursorCol, Per)
  else
  begin
    R1 := FCursorRow;
    C1 := FCursorCol;
    if HasSelection then
      GetSelRange(R1, C1, R2, C2);
    Start := TEditorHexFormatter.AbsoluteByteIndex(R1, C1, Per);
  end;
  Start := Max(Start, 0);

  GetB :=
    function(AIndex: Integer): Byte
    begin
      Result := FDoc.GetByte(AIndex);
    end;
  Hit := -1;
  Len := 0;
  Candidate := 0;
  Skip := 0;
  Job := Default(TEditorScanJob);
  Job.Subject := Needle;
  // One candidate after another, a block of start positions at a time.
  Job.Step :=
    function: Boolean
    const
      cBlock = 64 * 1024;
    begin
      Hit := TEditorHexFormatter.FindBytes(FDoc.ByteCount, GetB, Candidates[Candidate],
        Start, Forward, not Opts.MatchCase, Skip, cBlock);
      if Hit >= 0 then
      begin
        Len := Length(Candidates[Candidate]);
        Exit(True);
      end;
      Inc(Skip, cBlock);
      if Skip > FDoc.ByteCount - Length(Candidates[Candidate]) then
      begin
        Skip := 0;
        Inc(Candidate);
      end;
      Result := Candidate > High(Candidates);
    end;
  Job.Percent :=
    function: Integer
    begin
      Result := (Int64(Candidate) * FDoc.ByteCount + Skip) * 100 div
        Max(Int64(Length(Candidates)) * FDoc.ByteCount, 1);
    end;
  Job.Finish :=
    procedure
    begin
      if Hit >= 0 then
      begin
        FColumnMode := False;
        FHexHighNibble := True;
        FSelAnchorRow := Hit div Per;
        FSelAnchorCol := Hit mod Per;
        // The cursor sits on the byte after the match (clamped to the last byte
        // at the end of the file), as in the text editor.
        FCursorRow := (Hit + Len) div Per;
        FCursorCol := (Hit + Len) mod Per;
        ClampCursor;
        EnsureCursorVisible;
        FFindStatus := Format('found %.8x', [Hit]);
      end
      else
      begin
        FFindStatus := 'not found';
        NotFoundMessage(Needle);
      end;
      NotifyHost;
    end;
  Job.Cancel :=
    procedure
    begin
      FFindStatus := 'cancelled';
    end;
  FScan.Start(Job);
end;

procedure TEditorWindow.FindMatch(AForward: Boolean);
var
  Needle, Err: string;
  Row, Col, R2, C2: Integer;
  Opts: TSearchOptions;
  Forward: Boolean;
  Walk: TSearchWalk;
  Job: TEditorScanJob;
begin
  AbortScan;
  if FHexMode then
  begin
    HexFindMatch(AForward);
    Exit;
  end;
  Needle := FFindText;
  if (Trim(Needle) = '') or not FDoc.Ready or (FDoc.LineCount = 0) then
  begin
    FFindStatus := 'not found';
    NotifyHost;
    Exit;
  end;
  Opts := GEditorSearchOptions;
  Err := TEditorSearchEngine.QueryError(Needle, Opts);
  if Err <> '' then
  begin
    BadPatternMessage(Err);
    Exit;
  end;

  ClampCursor;
  // The key (F3 or Shift+F3) against the Reverse box of the Find dialog.
  Forward := AForward <> Opts.SearchBackwards;
  Row := FCursorRow;
  Col := FCursorCol;
  // A found match is selected with the cursor at its end, so the next search
  // starts after it; backwards it goes on from the start of the selection.
  if not Forward and HasSelection then
    GetSelRange(Row, Col, R2, C2);
  Walk := TSearchWalk.Create(Needle, Opts, Row, Col, Forward, False);
  Job := Default(TEditorScanJob);
  Job.Subject := Needle;
  Job.Step :=
    function: Boolean
    begin
      Result := Walk.Step(FDoc.LineCount, CursorLineText);
    end;
  Job.Percent :=
    function: Integer
    begin
      Result := Walk.Percent(FDoc.LineCount);
    end;
  Job.Finish :=
    procedure
    begin
      if Walk.Hit.Found then
      begin
        SelectHit(Walk.Hit);
        EnsureCursorVisible;
        FFindStatus := Format('found %d/%d', [Walk.Hit.LineIndex + 1, FDoc.LineCount]);
      end
      else
      begin
        FFindStatus := 'not found';
        NotFoundMessage(Needle);
      end;
      NotifyHost;
    end;
  Job.Cancel :=
    procedure
    begin
      FFindStatus := 'cancelled';
    end;
  FScan.Start(Job);
end;

procedure TEditorWindow.NotFoundMessage(const ANeedle: string);
begin
  SearchMessage(T('ui.editor.notFoundMsg', 'Could not find the string'),
    '"' + ANeedle + '"');
end;

procedure TEditorWindow.DrawFunctionKeys(AY, AWidth: Integer);
var
  Items, Letters: TArray<string>;
  Colors: TFunctionBarColors;
begin
  FunctionBarGetItems(ChromeContext, KeyModifiers, Items, Letters);
  if FSurfaceHandle <> 0 then
    SurfaceApplyKeyBar(FSurfaceHandle, KeyModifiers, Items, Letters);
  Colors := FunctionBarDefaultColors;
  Colors.Bg := FThemeColors.BodyBg;
  DrawFunctionBar(Buffer, AY, AWidth, Items, Letters, KeyModifiers, Colors, Theme);
end;

procedure TEditorWindow.DrawAppStatusLine(AY, AWidth: Integer);
var
  Segs: TArray<string>;
  Name, PosText, LinesText, Flag, Mode: string;
  Kinds: TArray<TStatusSegKind>;
begin
  if FSurfaceHandle <> 0 then
  begin
    Segs := TArray<string>.Create(SurfaceTitle(FSurfaceHandle));
    if SurfaceStatus(FSurfaceHandle) <> '' then
      Segs := Segs + [SurfaceStatus(FSurfaceHandle)];
    if Assigned(Theme) then
      Theme.DrawStatusLine(Buffer, TRectI.Make(0, AY, AWidth - 1, AY), Segs, [])
    else
      PutGridText(Buffer, 1, AY, string.Join('  ', Segs), FThemeColors.StatusFg,
        FThemeColors.StatusBg);
    Exit;
  end;
  Mode := ModeTitle;
  Name := ExtractFileName(FDoc.Path);
  if Name = '' then
    Name := FileUriTitle(FURI);
  Name := EditorDirtyName(Name, (not FViewOnly) and FDoc.Dirty);

  EditorPosAndLinesText(FDoc.Ready, FDoc.Loading, FHexMode, FCursorRow, FCursorCol,
    HexBytesPerRow, FDoc.ByteCount, FDoc.LineCount, FDoc.Error, PosText, LinesText);

  Flag := EditorStatusFlag(FHexMode, FViewOnly, FWordWrap, FDoc.ReadOnly,
    FDoc.Saving, FDoc.Status);

  if FConfirm = ecAskSave then
    Segs := TArray<string>.Create(Mode, Name, 'Y=Save', 'N=Discard', 'Esc=Cancel')
  else if FConfirm = ecDiscardEncoding then
    Segs := TArray<string>.Create(Mode, Name, 'Enter=Discard', 'Esc=Cancel')
  else
  begin
    Segs := TArray<string>.Create(Mode);
    Kinds := [sskNone];
    if Name <> '' then
    begin
      Segs := Segs + [Name];
      Kinds := Kinds + [sskNone];
    end;
    if PosText <> '' then
    begin
      Segs := Segs + [PosText];
      Kinds := Kinds + [sskPosition];
    end;
    if HasSelection then
    begin
      Segs := Segs + [IfThen(FColumnMode, 'Blk', 'Sel')];
      Kinds := Kinds + [sskNone];
    end
    else if LinesText <> '' then
    begin
      Segs := Segs + [LinesText];
      Kinds := Kinds + [sskNone];
    end;
    if Flag <> '' then
    begin
      Segs := Segs + [Flag];
      Kinds := Kinds + [sskNone];
    end;
    if FFollow then
    begin
      Segs := Segs + [T('ui.editor.follow', 'Follow')];
      Kinds := Kinds + [sskNone];
    end;
    if FDoc.Ready and not FHexMode then
    begin
      Segs := Segs + [TextEncodingName(FDoc.Encoding)];
      Kinds := Kinds + [sskEncoding];
    end;
    if FIncActive then
    begin
      Segs := Segs + [T('ui.editor.incSearch', 'Search') + ': ' + FIncText];
      Kinds := Kinds + [sskNone];
    end;
    if FDrawStyle <> 0 then
    begin
      Segs := Segs + [IfThen(FDrawStyle = 2, T('ui.editor.drawDoubleTag', 'Draw ='),
        T('ui.editor.drawSingleTag', 'Draw -'))];
      Kinds := Kinds + [sskNone];
    end;
    if FFindStatus <> '' then
    begin
      Segs := Segs + [FFindStatus];
      Kinds := Kinds + [sskFind];
    end;
  end;
  FStatusSegs := Segs;
  FStatusKinds := Kinds;

  if Assigned(Theme) then
    Theme.DrawStatusLine(Buffer, TRectI.Make(0, AY, AWidth - 1, AY), Segs, [])
  else
  begin
    FillGridRect(Buffer, 0, AY, AWidth - 1, AY, ' ', FThemeColors.StatusFg, FThemeColors.StatusBg);
    PutGridText(Buffer, 1, AY, Mode + '  ' + Name + '  ' + PosText,
      FThemeColors.StatusFg, FThemeColors.StatusBg);
  end;
end;

function TEditorWindow.PlainTextScroll: Boolean;
begin
  Result := FDoc.Ready and not FHexMode and not FMarkdownMode and not FWordWrap and
    not FChromeless and not FHelpMode and (FSurfaceHandle = 0);
end;

function TEditorWindow.MaxLeft: Integer;
begin
  if not PlainTextScroll or (FMaxCells <= TextWidth) then
    Exit(0);
  // Leave one cell for the insertion caret at the end of the longest line.
  Result := FMaxCells - TextWidth + 1;
end;

procedure TEditorWindow.MeasureLine(AIndex: Integer; const ALine: string);
var
  Cells: Integer;
begin
  Cells := EditorCells(ALine, 0, Length(ALine));
  if Cells > FMaxCells then
  begin
    FMaxCells := Cells;
    FWidestLine := AIndex;
  end;
end;

procedure TEditorWindow.ScanWidths(Sender: TObject);
var
  Start: UInt64;
  Dirty, Prev, Count, I: Integer;
  Line: string;
begin
  if not PlainTextScroll then
  begin
    if FWidthTimer.Enabled then
      FWidthTimer.Enabled := False;
    Exit;
  end;
  Count := FDoc.LineCount;
  Prev := FMaxCells;
  Dirty := FDoc.TakeWidthDirty;
  if (Dirty >= 0) and (Dirty < Count) then
  begin
    Line := FDoc.GetLine(Dirty);
    if (Dirty = FWidestLine) and (EditorCells(Line, 0, Length(Line)) < FMaxCells) then
      Dirty := -1
    else
      MeasureLine(Dirty, Line);
  end;
  if (Dirty = -1) or (FWidthTabSize <> GEditorTabWidth) or (FWidthNext > Count) then
  begin
    FWidthTabSize := GEditorTabWidth;
    FMaxCells := 0;
    FWidthNext := 0;
  end;
  if FWidthNext < Count then
  begin
    // Show overflow in the viewport immediately while the rest is measured.
    if Sender = nil then
      for I := Max(FTopLine, FWidthNext) to Min(FTopLine + ViewHeight, Count) - 1 do
      begin
        MeasureLine(I, FDoc.GetLine(I));
        if I = FWidthNext then
          Inc(FWidthNext);
      end;
    Start := TThread.GetTickCount64;
    while FWidthNext < Count do
    begin
      MeasureLine(FWidthNext, FDoc.GetLine(FWidthNext));
      Inc(FWidthNext);
      if (FDoc.Streaming or ((FWidthNext and 31) = 0)) and (TThread.GetTickCount64 - Start >= 4) then
        Break;
    end;
  end;
  if FWidthTimer.Enabled <> (FWidthNext < Count) then
    FWidthTimer.Enabled := FWidthNext < Count;
  if FWidthNext >= Count then
    FLeftCol := EnsureRange(FLeftCol, 0, MaxLeft);
  if (Sender <> nil) and ((FMaxCells <> Prev) or (FWidthNext >= Count)) then
    NotifyHost;
end;

procedure TEditorWindow.DrawHorizontalBar(AY: Integer);
var
  I, Limit: Integer;
begin
  Limit := MaxLeft;
  if Limit <= 0 then
    Exit;
  if Assigned(Theme) then
    Theme.DrawScrollBar(Buffer, TRectI.Make(1, AY, TextWidth, AY),
      FLeftCol, Limit, False, WidgetState)
  else
  begin
    DrawGridChar(Buffer, 1, AY, #$25C4, FThemeColors.ScrollFg, FThemeColors.BodyBg);
    DrawGridChar(Buffer, TextWidth, AY, #$25BA, FThemeColors.ScrollFg, FThemeColors.BodyBg);
    for I := 2 to TextWidth - 1 do
      DrawGridChar(Buffer, I, AY, chShadeLight, FThemeColors.ScrollFg, FThemeColors.BodyBg);
    DrawGridChar(Buffer, 1 + ScrollBarThumbOffset(TextWidth, FLeftCol, Limit), AY,
      chBlock, FThemeColors.ScrollThumb, FThemeColors.BodyBg);
  end;
end;

procedure TEditorWindow.DrawScrollBar;
var
  W, Bottom, Span, ThumbAt, I, MaxTop, Total: Integer;
begin
  W := Area.Width;
  Bottom := ContentBottomRow;
  Span := Bottom; // rows 1..Bottom
  if Span < 2 then
    Exit;

  if Assigned(Theme) then
  begin
    if FDoc.Ready then
      Total := ContentRowCount
    else
      Total := 0;
    MaxTop := Max(Total - ViewHeight, 0);
    Theme.DrawScrollBar(Buffer, TRectI.Make(W - 2, 1, W - 2, Bottom),
      FTopLine, MaxTop, True, WidgetState);
    Exit;
  end;

  DrawGridChar(Buffer, W - 2, 1, #$25B2, FThemeColors.ScrollFg, FThemeColors.BodyBg); // в-І
  DrawGridChar(Buffer, W - 2, Bottom, #$25BC, FThemeColors.ScrollFg, FThemeColors.BodyBg); // в-ј
  for I := 2 to Bottom - 1 do
    DrawGridChar(Buffer, W - 2, I, chShadeLight, FThemeColors.ScrollFg, FThemeColors.BodyBg);
  if FDoc.Ready then
    Total := ContentRowCount
  else
    Total := 0;
  MaxTop := Max(Total - ViewHeight, 0);
  ThumbAt := 1 + ScrollBarThumbOffset(Span, FTopLine, MaxTop);
  DrawGridChar(Buffer, W - 2, ThumbAt, chBlock, FThemeColors.ScrollThumb, FThemeColors.BodyBg);
end;

procedure TEditorWindow.DrawHexContent;
var
  W, ViewH, TextW, Y, LineIdx, Per, ByteIdx, AscStart: Integer;
  Line: string;
  HexX, AscX: Integer;
begin
  W := Area.Width;
  ViewH := ViewHeight;
  TextW := TextWidth;
  Per := HexBytesPerRow;
  AscStart := TEditorHexFormatter.AsciiColStart(Per);

  for Y := 0 to ViewH - 1 do
  begin
    LineIdx := FTopLine + Y;
    if LineIdx < HexRowCount then
      Line := FormatHexLine(LineIdx)
    else
      Line := '';
    if Length(Line) > TextW then
      Line := Copy(Line, 1, TextW)
    else
      while Length(Line) < TextW do
        Line := Line + ' ';
    FillGridRect(Buffer, 1, 1 + Y, W - 3, 1 + Y, ' ', FThemeColors.BodyFg, FThemeColors.BodyBg);
    if (1 + Y >= 0) and (1 + Y <= High(Buffer)) then
      TEditorPainter.DrawHexLine(Buffer[1 + Y], TextW, Line, FThemeColors.BodyFg, FThemeColors.BodyBg);
    for ByteIdx := 0 to Per - 1 do
      if FDoc.ByteChanged(LineIdx * Per + ByteIdx) and not IsCellSelected(LineIdx, ByteIdx) then
      begin
        HexX := TEditorHexFormatter.HexGlyphCol(ByteIdx);
        if (HexX >= 0) and (HexX + 1 < TextW) then
          PutGridText(Buffer, 1 + HexX, 1 + Y, Copy(Line, 1 + HexX, 2),
            FThemeColors.MatchFg, FThemeColors.MatchBg);
        AscX := AscStart + ByteIdx;
        if (AscX >= 0) and (AscX < TextW) then
          PutGridText(Buffer, 1 + AscX, 1 + Y, Line[1 + AscX],
            FThemeColors.MatchFg, FThemeColors.MatchBg);
      end
      else if IsCellSelected(LineIdx, ByteIdx) then
      begin
        HexX := TEditorHexFormatter.HexGlyphCol(ByteIdx);
        if (HexX >= 0) and (HexX + 1 < TextW) then
          PutGridText(Buffer, 1 + HexX, 1 + Y, Copy(Line, 1 + HexX, 2),
            FThemeColors.SelFg, FThemeColors.SelBg);
        AscX := AscStart + ByteIdx;
        if (AscX >= 0) and (AscX < TextW) then
          PutGridText(Buffer, 1 + AscX, 1 + Y, Line[1 + AscX],
            FThemeColors.SelFg, FThemeColors.SelBg);
      end;
    if (LineIdx = FCursorRow) and (FConfirm = ecNone) and FCursorVisible then
    begin
      ByteIdx := FCursorCol;
      if (ByteIdx >= 0) and (ByteIdx < Per) then
      begin
        HexX := TEditorHexFormatter.HexGlyphCol(ByteIdx);
        if (HexX >= 0) and (HexX < TextW) then
          MarkGridInsertCaret(Buffer, 1 + HexX, 1 + Y);
      end;
    end;
  end;
end;

function TEditorWindow.IsMarkdownFile: Boolean;
begin
  Result := SameText(ExtractFileExt(FDoc.Path), '.md');
end;

function TEditorWindow.GetMdLine(ALineIdx: Integer): TMdLine;
var
  State: TMdFenceState;
  EnteredInFence: Boolean;
  Raw: string;
  StartIdx, EndIdx, I: Integer;
  Block: TArray<string>;

  function RowIsPipeTable(AIdx: Integer): Boolean;
  var
    St: TMdFenceState;
  begin
    Result := False;
    if (AIdx < 0) or (AIdx >= FDoc.LineCount) then
      Exit;
    St := FMdFenceIdx.FenceStateBefore(FDoc, AIdx);
    if St.InFence or St.InMath then
      Exit;
    Result := TMarkdownParser.LooksLikePipeTableRow(FDoc.GetLine(AIdx));
  end;

begin
  if TextWidth <> FMdLineCacheWidth then
  begin
    FMdLineCache.Clear;
    FMdTableLayoutStart := -1;
    FMdLineCacheOrder.Clear;
    FMdLineCacheWidth := TextWidth;
  end;
  if FMdLineCache.TryGetValue(ALineIdx, Result) then
    Exit;
  State := FMdFenceIdx.FenceStateBefore(FDoc, ALineIdx);
  EnteredInFence := State.InFence or State.InMath;
  Raw := FDoc.GetLine(ALineIdx);
  Result := TMarkdownParser.ParseLine(Raw, State);
  if (not EnteredInFence) and TMarkdownParser.LooksLikePipeTableRow(Raw) then
  begin
    StartIdx := ALineIdx;
    while (StartIdx > 0) and (ALineIdx - StartIdx < cMdTableMaxRows) and
      RowIsPipeTable(StartIdx - 1) do
      Dec(StartIdx);
    EndIdx := ALineIdx;
    while (EndIdx + 1 < FDoc.LineCount) and (EndIdx - StartIdx < cMdTableMaxRows) and
      RowIsPipeTable(EndIdx + 1) do
      Inc(EndIdx);
    if (EndIdx >= StartIdx + 1) and
       TMarkdownParser.IsPipeTableSeparator(FDoc.GetLine(StartIdx + 1)) and
       (not TMarkdownParser.IsPipeTableSeparator(FDoc.GetLine(StartIdx))) then
    begin
      if (FMdTableLayoutStart <> StartIdx) or (FMdTableLayoutEnd <> EndIdx) or
         (FMdTableLayoutWidth <> TextWidth) then
      begin
        SetLength(Block, EndIdx - StartIdx + 1);
        for I := 0 to High(Block) do
          Block[I] := FDoc.GetLine(StartIdx + I);
        FMdTableLayout := TMarkdownParser.ComputeTableLayout(Block, TextWidth);
        FMdTableLayoutStart := StartIdx;
        FMdTableLayoutEnd := EndIdx;
        FMdTableLayoutWidth := TextWidth;
      end;
      Result := TMarkdownParser.FormatPipeTableRow(Raw, ALineIdx - StartIdx, FMdTableLayout);
    end;
  end;
  CacheMdLine(ALineIdx, Result);
end;

function TEditorWindow.MarkdownWrapStarts(const ALine: TMdLine; ATextW: Integer): TArray<Integer>;
var
  RowW: Integer;
begin
  if ALine.IsTable then
  begin
    // The rows of a table line are cut where they were joined; a table that
    // is wider than the window has no such seam and is cut at the window width.
    RowW := ALine.TableRowWidth;
    if (RowW <= 0) or (RowW > ATextW) then
      RowW := ATextW;
    Result := TMarkdownParser.ComputeHardWrapStarts(ALine.DisplayText, RowW);
  end
  else
    Result := TMarkdownParser.ComputeWrapStarts(ALine.DisplayText, ATextW);
end;

procedure TEditorWindow.CacheMdLine(AIndex: Integer; const AValue: TMdLine);
begin
  if FMdLineCache.ContainsKey(AIndex) then
    Exit;
  while (FMdLineCacheOrder.Count > 0) and (FMdLineCache.Count >= cMdLineCacheCap) do
    FMdLineCache.Remove(FMdLineCacheOrder.Dequeue);
  FMdLineCache.Add(AIndex, AValue);
  FMdLineCacheOrder.Enqueue(AIndex);
end;

// Resolves a Markdown/Obsidian image ref to a local file:// URI.
// HTTP(S) has no VFS here and always falls back to text. Existence is
// probed (same folder as the document, then attachments\<filename>).
function TEditorWindow.ResolveMarkdownImageUri(const AImagePath: string): string;
var
  Combined: string;
begin
  Result := '';
  if Trim(AImagePath) = '' then
    Exit;
  if Pos('://', AImagePath) > 0 then
  begin
    if StartsText('file:', AImagePath) then
      Result := AImagePath;
    Exit;
  end;
  if FMdImageUriCache.TryGetValue(AImagePath, Result) then
    Exit;
  Combined := MarkdownResolveImageFile(FDoc.Path, AImagePath);
  if Combined = '' then
    Exit; // Not found yet -- keep re-probing so a file created later still shows up.
  Result := PathToFileUri(Combined);
  FMdImageUriCache.Add(AImagePath, Result);
end;

function TEditorWindow.MarkdownImageBlock(const AImageUri: string; AReqW, AReqH, ATextW, AViewH: Integer;
  out ACols: Integer; out AScale: Single): Integer;
var
  Sz: TMdImageSize;
  Aspect: Single;
  NatCols, NatRows: Integer;
begin
  ACols := Max(ATextW, 1);
  AScale := 0;
  if not FMdImageSizeCache.TryGetValue(AImageUri, Sz) then
  begin
    if not ReadImagePixelSize(FileUriToPath(AImageUri), Sz.W, Sz.H) then
    begin
      Sz.W := 0;
      Sz.H := 0;
    end;
    FMdImageSizeCache.Add(AImageUri, Sz);
  end;
  if (Sz.W <= 0) or (Sz.H <= 0) then
    Exit(Min(cMdImageRows, Max(AViewH, 1))); // unknown format: a fixed-height block
  Aspect := OverlayCellAspect;
  AScale := 1;
  if (AReqW > 0) and (AReqH > 0) then
    AScale := Min(AReqW / Sz.W, AReqH / Sz.H)
  else if AReqW > 0 then
    AScale := AReqW / Sz.W
  else if AReqH > 0 then
    AScale := AReqH / Sz.H;
  if OverlayNativeCellSize(Ceil(Sz.W * AScale), Ceil(Sz.H * AScale), NatCols, NatRows) and
     (NatCols <= ACols) then
  begin
    // Fits the width: shown at the requested (or its own) pixel size.
    ACols := NatCols;
    Result := NatRows;
  end
  else
    // Wider than the viewer: scaled down proportionally to the full width.
    Result := Max(1, Ceil(ACols * (Sz.H / Sz.W) / Aspect));
  if Result > Max(AViewH, 1) then
  begin
    // Taller than the viewport: fit the height, narrow the block to match so
    // the image still starts at the left edge.
    Result := Max(AViewH, 1);
    ACols := EnsureRange(Ceil(Result * Aspect * Sz.W / Sz.H), 1, ACols);
  end;
end;

procedure TEditorWindow.DrawMarkdownContent;
var
  W, ViewH, TextW, Y, LineIdx, Reserved, ImgCols, ImgRows: Integer;
  ImgScale: Single;
  BodyFg, BodyBg: TAlphaColor;
  TextAttr: TCharCellAttributes;
  MdLine: TMdLine;
  ImgUri: string;
  AbsBounds, AbsClip: TRectI;
  ShowingOverlay: Boolean;
  DisplayLen, RowsForLine, RowInLine, ChunkStart, ChunkEnd, DrawCol, SkipRows: Integer;
  WrapStarts: TArray<Integer>;
  Vis: string;
begin
  W := Area.Width;
  ViewH := ViewHeight;
  TextW := TextWidth;
  ShowingOverlay := False;
  // The Markdown view's body colors are the theme's colors of plain Markdown text.
  BodyFg := FThemeColors.BodyFg;
  BodyBg := FThemeColors.BodyBg;
  if Assigned(Theme) then
    Theme.ResolveMarkdownStyleColors(mskText, BodyFg, BodyBg, TextAttr);

  Y := 0;
  LineIdx := FTopLine;
  SkipRows := MarkdownTopSubRow;
  while Y < ViewH do
  begin
    if LineIdx >= FDoc.LineCount then
    begin
      FillGridRect(Buffer, 1, 1 + Y, W - 3, 1 + Y, ' ', BodyFg, BodyBg);
      Inc(Y);
      Inc(LineIdx);
      Continue;
    end;

    MdLine := GetMdLine(LineIdx);

    if MdLine.IsImage and not FChromeless then
    begin
      ImgUri := ResolveMarkdownImageUri(MdLine.ImagePath);
      if (ImgUri <> '') and IsOverlayImageExtension(ExtractFileExt(MdLine.ImagePath)) then
      begin
        ImgRows := MarkdownImageBlock(ImgUri, MdLine.ImageWidth, MdLine.ImageHeight,
          TextW, ViewH, ImgCols, ImgScale);
        Reserved := Min(ImgRows, ViewH - Y);
        FillGridRect(Buffer, 1, 1 + Y, W - 3, 1 + Y + Reserved - 1, ' ', BodyFg, BodyBg);
        // Area is compositor-absolute (PaintEmbedded sets DualPanel.Area +
        // dest inset; a standalone editor's Area is the MDI window). Overlay
        // FormPaint uses the same absolute cells as Quick View.
        // The image is laid out at its full block size and cut off at the
        // viewport's bottom edge (AbsClip) rather than shrunk to fit.
        AbsBounds := TRectI.Make(1 + Area.Left, 1 + Y + Area.Top,
          ImgCols + Area.Left, 1 + Y + ImgRows - 1 + Area.Top);
        AbsClip := TRectI.Make(1 + Area.Left, 1 + Y + Area.Top,
          ImgCols + Area.Left, 1 + Y + Reserved - 1 + Area.Top);
        if OverlayCurrentURI <> ImgUri then
          RequestOverlayPreview(ImgUri, AbsBounds, AbsClip, ImgScale)
        else
          UpdateOverlayBounds(AbsBounds, AbsClip, ImgScale);
        ShowingOverlay := True;
        Inc(Y, Reserved);
        Inc(LineIdx);
        SkipRows := 0;
        Continue;
      end;
    end;

    // Word wrap: a long line is sliced into word-boundary chunks (breaks
    // after the rightmost space/punctuation that still fits - see
    // TMarkdownParser.ComputeWrapStarts; falls back to a hard cut only for
    // an unbroken run longer than the width, e.g. a URL), one
    // TMarkdownPainter.DrawLine call per chunk. Deliberately computed per
    // line during this same forward walk instead of a global "display row"
    // index over the whole document (as the plain Viewer's
    // MapDisplayRowToLine does): that scans every line on every call, which
    // would reintroduce exactly the "large file blocks the UI" problem
    // the lazy fence index (uMarkdownIndex) exists to avoid.
    DisplayLen := Length(MdLine.DisplayText);
    WrapStarts := MarkdownWrapStarts(MdLine, TextW);
    RowsForLine := Length(WrapStarts);

    for RowInLine := Min(SkipRows, RowsForLine - 1) to RowsForLine - 1 do
    begin
      if Y >= ViewH then
        Break;
      ChunkStart := WrapStarts[RowInLine];
      if RowInLine + 1 < RowsForLine then
        ChunkEnd := WrapStarts[RowInLine + 1] - 1
      else
        ChunkEnd := DisplayLen;
      FillGridRect(Buffer, 1, 1 + Y, W - 3, 1 + Y, ' ', BodyFg, BodyBg);
      if (1 + Y >= 0) and (1 + Y <= High(Buffer)) then
      begin
        TMarkdownPainter.DrawLine(Buffer[1 + Y], 1, TextW, MdLine, Theme, ChunkStart, ChunkEnd);
        Vis := Copy(MdLine.DisplayText, ChunkStart, Max(ChunkEnd - ChunkStart + 1, 0));
        if Length(Vis) < TextW then
          Vis := Vis + StringOfChar(' ', TextW - Length(Vis));
        PaintVisibleSelection(1 + Y, LineIdx, ChunkStart - 1, Vis);
        if (LineIdx = FCursorRow) and (FConfirm = ecNone) and FCursorVisible and
           EditorCaretDrawCol(FCursorCol, ChunkStart, ChunkEnd, DisplayLen, TextW,
             RowInLine = RowsForLine - 1, DrawCol) then
          MarkGridInsertCaret(Buffer, 1 + DrawCol, 1 + Y);
      end;
      Inc(Y);
    end;
    SkipRows := 0;
    Inc(LineIdx);
  end;

  // LeaveMarkdownOverlay reads the previous FMdOverlayShowing to decide
  // whether a ClearOverlayPreview is even needed - set the new flag only
  // in the branch that doesn't call it.
  if ShowingOverlay then
    FMdOverlayShowing := True
  else
    LeaveMarkdownOverlay;
end;

procedure TEditorWindow.SyncHighlightTracker(AHighlightId: Integer);
var
  Dirty: Integer;
begin
  Dirty := FDoc.TakeHighlightDirty;
  // A streamed (big) file is colored line by line without the state of the lines above.
  if (AHighlightId = 0) or FDoc.Streaming or not HighlighterIsStateful(AHighlightId) then
  begin
    FreeAndNil(FHlTracker);
    Exit;
  end;
  if (FHlTracker = nil) or (FHlTracker.Id <> AHighlightId) then
  begin
    FHlTracker.Free;
    FHlTracker := THighlightTracker.Create(AHighlightId);
  end
  else if Dirty <> MaxInt then
    FHlTracker.InvalidateFrom(Dirty);
end;

function TEditorWindow.LineHighlight(AHighlightId, ALineIdx: Integer; const ALine: string;
  out ASpans: THighlightSpans): Boolean;
const
  cFrameBudgetMs = 20;
var
  StateIn, StateOut, Left: Integer;
  HasSpans: Boolean;
begin
  ASpans := nil;
  if not HighlighterIsStateful(AHighlightId) then
    Exit(HighlightLine(AHighlightId, ALine, ASpans));
  if FHlTracker = nil then
  begin
    if HighlightLineStateCached(AHighlightId, ALine, 0, ASpans, StateOut, HasSpans) then
      Exit(HasSpans);
    if (FHlFrameComputed > 0) and (Integer(TThread.GetTickCount64 - FHlFrameStart) >= cFrameBudgetMs) then
    begin
      FHlPending := True;
      Exit(False);
    end;
    Inc(FHlFrameComputed);
    Exit(HighlightLineState(AHighlightId, ALine, 0, ASpans, StateOut));
  end;
  if ALineIdx < 0 then
    Exit(False);
  if not FHlPending then
  begin
    Left := cFrameBudgetMs - Integer(TThread.GetTickCount64 - FHlFrameStart);
    if not FHlTracker.Reach(ALineIdx,
         function(AIndex: Integer): string
         begin
           Result := FDoc.GetLine(AIndex);
         end, Left) then
    begin
      // The states above this line are still being worked out; it is colored on a later repaint.
      FHlPending := True;
      Exit(False);
    end;
  end
  else if not FHlTracker.Reach(ALineIdx,
            function(AIndex: Integer): string
            begin
              Result := FDoc.GetLine(AIndex);
            end, 0) then
    Exit(False);

  StateIn := FHlTracker.StateAt(ALineIdx);
  if HighlightLineStateCached(AHighlightId, ALine, StateIn, ASpans, StateOut, HasSpans) then
  begin
    FHlTracker.AcceptNext(ALineIdx, StateOut);
    Exit(HasSpans);
  end;
  if (FHlFrameComputed > 0) and (Integer(TThread.GetTickCount64 - FHlFrameStart) >= cFrameBudgetMs) then
  begin
    FHlPending := True;
    Exit(False);
  end;
  Inc(FHlFrameComputed);
  Result := HighlightLineState(AHighlightId, ALine, StateIn, ASpans, StateOut);
  FHlTracker.AcceptNext(ALineIdx, StateOut);
end;

procedure TEditorWindow.QueueHighlightRepaint;
var
  Life: ILifeFlag;
begin
  if FHlRepaintQueued then
    Exit;
  FHlRepaintQueued := True;
  Life := FLife;
  TThread.ForceQueue(nil,
    procedure
    begin
      if not Life.Alive then
        Exit;
      FHlRepaintQueued := False;
      Invalidate;
    end);
end;

procedure TEditorWindow.ApplyHighlight(ARow: Integer; const ALine: string; AFirstChar,
  AWidth, AHighlightId, ALineIdx, AOrigin, APad: Integer);
var
  Spans: THighlightSpans;
  Span: THighlightSpan;
  First, Last, I, K, Col, W, Fit: Integer;
  Color: TAlphaColor;
begin
  if (ARow < 0) or (ARow > High(Buffer)) or
     not LineHighlight(AHighlightId, ALineIdx, ALine, Spans) then
    Exit;
  Fit := WrapChunkLen(ALine, AFirstChar - 1, AWidth, AOrigin, WrapActive and not FViewOnly);
  for Span in Spans do
  begin
    if Span.Kind = cHighlightPlain then
      Continue;
    // Both ends as 1-based indexes in the line, clipped to the visible part.
    First := Max(Span.Start + 1, AFirstChar);
    Last := Min(Min(Span.Start + Span.Len, AFirstChar + Fit - 1), Length(ALine));
    Color := HighlightColor(Span.Kind, FThemeColors.BodyBg);
    Col := 1 + EditorCells(ALine, AFirstChar - 1, First - 1, AOrigin);
    for I := First to Last do
    begin
      W := Min(AWidth - Col + 1, EditorCharWidth(ALine[I], AOrigin + Col - 1));
      for K := 0 to W - 1 do
        if (Col + K >= 0) and (APad + Col + K <= High(Buffer[ARow])) then
          Buffer[ARow][APad + Col + K].FgColor := Color;
      Inc(Col, W);
    end;
  end;
end;

procedure TEditorWindow.DrawSurfaceContent;
var
  W, Y, FrameW, FrameH: Integer;
  Gen: Cardinal;
  Pixels: PByte;
  Bounds: TRectI;
  Uri: string;
begin
  W := Area.Width;
  SurfaceSeen(FSurfaceHandle);
  if IsSurfaceFullscreen then
    for Y := 0 to Area.Height - 1 do
      FillGridRect(Buffer, 0, Y, W - 1, Y, ' ', FThemeColors.BodyFg, FThemeColors.BodyBg)
  else
    for Y := 0 to ViewHeight - 1 do
      FillGridRect(Buffer, 1, 1 + Y, W - 3, 1 + Y, ' ', FThemeColors.BodyFg, FThemeColors.BodyBg);
  // A native surface is a window of the plugin over the cells: nothing to draw here.
  if SurfaceIsNative(FSurfaceHandle) then
    Exit;
  Uri := FURI;
  if not SurfaceFrame(FSurfaceHandle, FrameW, FrameH, Gen, Pixels) then
  begin
    PutGridText(Buffer, 1, 1, T('ui.surface.waiting', 'Loading...'), FThemeColors.HintFg,
      FThemeColors.BodyBg);
    Exit;
  end;
  if not SurfaceBounds(Bounds) then
    Exit;
  if (OverlayCurrentURI <> Uri) or (Gen <> FSurfaceGen) then
  begin
    SetOverlayPixels(Uri, FrameW, FrameH, Pixels, Bounds, Bounds);
    FSurfaceOverlayShown := True;
    FSurfaceGen := Gen;
  end
  else
    UpdateOverlayBounds(Bounds);
end;

function TEditorWindow.SurfaceInput(AKey: Word; AShift: TShiftState; AKeyChar: Char): Boolean;
begin
  Result := True;
  // The plugin sees every key first; Esc, F10 and numpad 5 (the key that opened the view
  // from the panel) it does not use close the tab (Esc leaves full screen first).
  if SurfaceDeliverKey(FSurfaceHandle, AKey, AShift, AKeyChar) then
    Exit;
  if (AKey = vkEscape) and IsSurfaceFullscreen then
  begin
    PluginSurfaceSetFullscreen(FSurfaceHandle, False);
    Exit;
  end;
  if (AKey = vkEscape) or (AKey = vkF10) or
     ((AShift = []) and ((AKey = vkNumpad5) or (AKey = vkClear))) then
    ForceClose;
end;

// Two rows under the loading note: a bar and the percentage with the sizes;
// a moving segment alone while the size is unknown. Nothing is drawn in a
// window that is too small.
procedure TEditorWindow.DrawLoadingProgress;
const
  cBarMaxW = 50;
  cBarRow = 3;
  // A load that ends sooner shows no bar: it would only flash.
  cBarDelayMs = 250;
var
  BarW, Fill, Start: Integer;
  Text: string;
begin
  Text := EditorLoadingProgressText(FDoc.LoadDone, FDoc.LoadTotal, FDoc.LoadSpeed);
  BarW := Min(cBarMaxW, Area.Width - 4);
  if (BarW < 4) or (Area.Height < cBarRow + 3) or (FDoc.LoadElapsedMs < cBarDelayMs) then
    Exit;
  if Text = '' then
  begin
    // Size unknown: a segment that keeps moving shows the load is alive.
    EditorLoadingMarquee(FLoadAnimPhase, BarW, Start, Fill);
    PutGridText(Buffer, 1, cBarRow, StringOfChar(chShadeLight, BarW), FThemeColors.ScrollFg,
      FThemeColors.BodyBg);
    PutGridText(Buffer, 1 + Start, cBarRow, StringOfChar(chBlock, Fill),
      FThemeColors.ScrollThumb, FThemeColors.BodyBg);
    Exit;
  end;
  Fill := EditorLoadingBarFill(FDoc.LoadDone, FDoc.LoadTotal, BarW);
  PutGridText(Buffer, 1, cBarRow, StringOfChar(chBlock, Fill), FThemeColors.ScrollThumb,
    FThemeColors.BodyBg);
  PutGridText(Buffer, 1 + Fill, cBarRow, StringOfChar(chShadeLight, BarW - Fill),
    FThemeColors.ScrollFg, FThemeColors.BodyBg);
  PutGridText(Buffer, 1, cBarRow + 1, Copy(Text, 1, Area.Width - 3), FThemeColors.HintFg,
    FThemeColors.BodyBg);
end;

procedure TEditorWindow.DrawContent;
var
  W, H, ViewH, TextW, Y, X, LineIdx, CharOffset, DrawCol, HighlightId, Origin, Pad: Integer;
  Line, Vis: string;
  CaretHere: Boolean;
begin
  if Assigned(Theme) then
    Theme.ResolveEditorColors(FThemeColors);
  W := Area.Width;
  H := Area.Height;
  if (W < 8) or (H < 6) then
    Exit;

  ViewH := ViewHeight;
  TextW := TextWidth;
  ScanWidths(nil);
  if WrapActive and not FViewOnly and FDoc.Ready and
     ((FWrapViewWidth <> TextW) or (FWrapViewHeight <> ViewH) or (FWrapTabWidth <> GEditorTabWidth)) then
  begin
    FWrapViewWidth := TextW;
    FWrapViewHeight := ViewH;
    FWrapEndCol := 0;
    EnsureCursorVisible;
  end;
  HighlightId := 0;
  if (FSurfaceHandle = 0) and FDoc.Ready and not FHelpMode and
     not FHexMode and not FMarkdownMode then
    HighlightId := HighlighterForFile(FDoc.Path);
  SyncHighlightTracker(HighlightId);
  FHlFrameStart := TThread.GetTickCount64;
  FHlFrameComputed := 0;
  FHlPending := False;

  if FSurfaceHandle <> 0 then
    DrawSurfaceContent
  else if FDoc.Loading then
  begin
    FillGridRect(Buffer, 1, 1, W - 2, H - 2, ' ', FThemeColors.BodyFg, FThemeColors.BodyBg);
    PutGridText(Buffer, 1, 1, EditorLoadingText(FDoc.Status, FDoc.LoadDone, FDoc.LoadTotal) + '  ' +
      T('ui.editor.loadingHint', 'Esc cancels'), FThemeColors.HintFg, FThemeColors.BodyBg);
    DrawLoadingProgress;
  end
  else if (not FDoc.Ready) and (FDoc.Error <> '') then
  begin
    // The buffer is cleared with the window's default color, not the theme's.
    FillGridRect(Buffer, 1, 1, W - 2, H - 2, ' ', FThemeColors.BodyFg, FThemeColors.BodyBg);
    PutGridText(Buffer, 1, 1, FDoc.Error, FThemeColors.HintFg, FThemeColors.BodyBg);
  end
  else if FDoc.Ready and FHexMode then
    DrawHexContent
  else if FDoc.Ready and FMarkdownMode then
    DrawMarkdownContent
  else if FDoc.Ready then
  begin
    if WrapActive then
      MapDisplayRowToLine(FTopLine, TextW, LineIdx, CharOffset)
    else
    begin
      LineIdx := FTopLine;
      CharOffset := 0;
    end;
    for Y := 0 to ViewH - 1 do
    begin
      Pad := 0;
      if WrapActive then
      begin
        Line := DocLineOrEmpty(LineIdx);
        Origin := 0;
      end
      else
      begin
        LineIdx := FTopLine + Y;
        Line := DocLineOrEmpty(LineIdx);
        Origin := FLeftCol;
        CharOffset := EditorCharAtCell(Line, 0, Origin, 0);
        // A partially visible tab uses the remaining cells to its tab stop.
        // Leave the trailing half of a clipped wide character blank.
        if (Origin > 0) and (CharOffset < Length(Line)) and (Line[CharOffset + 1] <> #9) and
           (EditorCells(Line, 0, CharOffset) < Origin) then
        begin
          Inc(CharOffset, 1 + Ord(InsideUtf16Pair(Line, CharOffset + 1)));
          Pad := 1;
          Inc(Origin);
        end;
      end;
      Vis := Copy(Line, CharOffset + 1, WrapChunkLen(Line, CharOffset, TextW - Pad, Origin, WrapActive and not FViewOnly));
      if InsideUtf16Pair(Line, CharOffset) and (Vis <> '') then
        Vis[1] := ' ';
      FillGridRect(Buffer, 1, 1 + Y, W - 3, 1 + Y, ' ', FThemeColors.BodyFg, FThemeColors.BodyBg);
      if (1 + Y >= 0) and (1 + Y <= High(Buffer)) then
        TEditorPainter.DrawTextLine(Buffer[1 + Y], 1 + Pad, TextW - Pad, Vis, 1, FThemeColors.BodyFg, FThemeColors.BodyBg,
          Origin, FShowMarks, (LineIdx >= 0) and (LineIdx < FDoc.LineCount - 1) and
          (CharOffset + Length(Vis) = Length(Line)));
      // A bookmarked line is marked in the frame column beside its first row.
      if (LineIdx >= 0) and FDoc.HasBookmark(LineIdx) and
         (not WrapActive or (CharOffset = 0)) then
        PutGridText(Buffer, 0, 1 + Y, #$25A0, FThemeColors.SelBg, FThemeColors.BodyBg);
      if (HighlightId <> 0) and (Line <> '') then
        ApplyHighlight(1 + Y, Line, CharOffset + 1, TextW - Pad, HighlightId, LineIdx, Origin, Pad);
      if WrapActive and not FViewOnly and (CharOffset + Length(Vis) < Length(Line)) then
        PaintTextSelection(1 + Y, LineIdx, CharOffset, Vis, EditorCells(Vis, 0, Length(Vis)), Origin, Pad)
      else
        PaintTextSelection(1 + Y, LineIdx, CharOffset, Vis, TextW - Pad, Origin, Pad);

      // The cursor line takes the theme's line color wherever the cell still
      // has the plain body background (selection and matches stay as drawn).
      if (LineIdx = FCursorRow) and (LineIdx >= 0) and (FConfirm = ecNone) and
         (not FViewOnly) and (not FChromeless) and
         (FThemeColors.LineBg <> FThemeColors.BodyBg) and
         (1 + Y >= 0) and (1 + Y <= High(Buffer)) then
        for X := 1 to Min(W - 3, High(Buffer[1 + Y])) do
          if Buffer[1 + Y][X].BgColor = FThemeColors.BodyBg then
            Buffer[1 + Y][X].BgColor := FThemeColors.LineBg;

      // Cursor on this line (drawn over selection).
      if (LineIdx = FCursorRow) and (FConfirm = ecNone) and FCursorVisible then
      begin
        if WrapActive then
        begin
          // The caret belongs to this row when its character is in the chunk;
          // a caret at the end of the line stays on the last chunk.
          CaretHere := (WrapCaretOffset >= CharOffset) and
            ((WrapCaretOffset < CharOffset + Length(Vis)) or
             ((FCursorCol = CharOffset + Length(Vis)) and
              (CharOffset + Length(Vis) >= Length(Line))));
        end
        else
          CaretHere := FCursorCol >= CharOffset;
        if not CaretHere then
          DrawCol := -1
        else
        begin
          if WrapActive then
            DrawCol := EditorCells(Line, CharOffset, FCursorCol, Origin)
          else
            DrawCol := EditorCells(Line, 0, FCursorCol) - FLeftCol;
          if (WrapActive and not FViewOnly) or
             ((DrawCol = TextW) and (FCursorCol = Length(Line)) and (MaxLeft = 0)) then
            DrawCol := Min(DrawCol, TextW - 1);
        end;

        if CaretHere and (DrawCol >= 0) and (DrawCol < TextW) then
          MarkGridInsertCaret(Buffer, 1 + DrawCol, 1 + Y);
      end;

      if WrapActive then
      begin
        if (LineIdx >= 0) and (CharOffset + Length(Vis) < Length(Line)) and (Length(Vis) > 0) then
          Inc(CharOffset, Length(Vis))
        else
        begin
          Inc(LineIdx);
          CharOffset := 0;
        end;
      end;
    end;
  end;

  if FHlPending then
    QueueHighlightRepaint;
  if FSurfaceHandle = 0 then
    DrawScrollBar;
  if FChromeless or IsSurfaceFullscreen then
    Exit;

  // Frame closes above chrome: bottom border, then F-keys, then status.
  // A hidden status line still shows over the last row while it holds the
  // Find prompt or a Y/N question.
  DrawWindowBottomBorder(H - 1 - ChromeBottomRows, W);
  DrawHorizontalBar(H - 1 - ChromeBottomRows);
  if GShowKeyBar then
    DrawFunctionKeys(KeyBarRow(H), W);
  if GShowStatusLine then
    DrawAppStatusLine(StatusLineRow(H), W)
  else if FConfirm <> ecNone then
    DrawAppStatusLine(H - 1, W);

  if Assigned(FDialog) and FDialog.Visible then
    FDialog.Draw(Buffer, W, H);
end;

function TEditorWindow.HandleFunctionBarClick(ALocalCol: Integer;
  AShift: TShiftState): Boolean;
var
  Items, Letters: TArray<string>;
  Hit: TFunctionBarHit;
  Key: Word;
  KeyChar: Char;
  Shift: TShiftState;
begin
  Result := False;
  FunctionBarGetItems(ChromeContext, AShift, Items, Letters);
  if FSurfaceHandle <> 0 then
    SurfaceApplyKeyBar(FSurfaceHandle, AShift, Items, Letters);
  Hit := FunctionBarHitTest(ALocalCol, Area.Width, Items, Letters, AShift,
    Assigned(Theme));
  if not FunctionBarHitToInput(Hit, AShift, Key, KeyChar, Shift) then
    Exit;
  Result := HandleInput(Key, Shift, KeyChar);
end;

function TEditorWindow.HandleStatusLineClick(ALocalCol: Integer;
  AShift: TShiftState): Boolean;
var
  Idx: Integer;
begin
  Result := False;
  if (FConfirm <> ecNone) or (FSurfaceHandle <> 0) then
    Exit;
  Idx := StatusSegmentAt(FStatusSegs, ALocalCol, Assigned(Theme));
  if (Idx < 0) or (Idx > High(FStatusKinds)) then
    Exit;
  case FStatusKinds[Idx] of
    sskPosition: OpenGotoDialog;
    sskEncoding: OpenEncodingDialog;
    sskFind: OpenFindDialog;
  else
    Exit;
  end;
  Result := True;
end;

function TEditorWindow.HandleClick(ALocalCol, ALocalRow: Integer;
  AShift: TShiftState): Boolean;
begin
  // Kept for call sites; mouse selection uses Down/Move/Up.
  Result := HandleMouseDown(ALocalCol, ALocalRow, AShift);
end;

procedure TEditorWindow.StopScrollBar;
begin
  FScrollTimer.Enabled := False;
  FScrollHit := sbhOutside;
  FScrollHorizontal := False;
end;

procedure TEditorWindow.ScrollArrow;
var
  Target: Integer;
begin
  if not FScrollHorizontal then
  begin
    ScrollBy(IfThen(FScrollHit = sbhUp, -1, 1));
    Exit;
  end;
  Target := ScrollOffsetAfterBarClick(FScrollHit, FLeftCol, TextWidth, MaxLeft);
  if Target <> FLeftCol then
  begin
    FLeftCol := Target;
    NotifyHost;
  end;
end;

procedure TEditorWindow.ScrollArrowTick(Sender: TObject);
begin
  if not (FScrollHit in [sbhUp, sbhDown]) or not Visible or not IsFocused or
     (FScrollHorizontal and (MaxLeft = 0)) or Searching or FDialog.Visible then
  begin
    StopScrollBar;
    Exit;
  end;
  FScrollTimer.Interval := 60;
  ScrollArrow;
end;

procedure TEditorWindow.ScrollToBarRow(ARow: Integer);
var
  Bar: TRectI;
  Target: Integer;
begin
  if FScrollHorizontal then
  begin
    Bar := TRectI.Make(0, 1, 0, TextWidth);
    FLeftCol := ScrollOffsetFromBarRow(Bar, ARow, FScrollStartRow, FScrollStartTop, MaxLeft);
    NotifyHost;
    Exit;
  end;
  Bar := TRectI.Make(Area.Width - 2, 1, Area.Width - 2, ContentBottomRow);
  Target := ScrollOffsetFromBarRow(Bar, ARow, FScrollStartRow, FScrollStartTop,
    Max(ContentRowCount - ViewHeight, 0));
  if FFollow and (Target < FTopLine) then
    StopFollow;
  ScrollTo(Target);
end;

function TEditorWindow.HandleMouseDown(ALocalCol, ALocalRow: Integer;
  AShift: TShiftState): Boolean;
var
  W, Bottom, Row, Col: Integer;
  Frame: TRectI;
  ClickLink: string;
begin
  Result := False;
  StopScrollBar;
  FMouseSelecting := False;
  FPressLink := '';
  // While searching only the progress window takes clicks: one beside it must
  // not stop the pass, nor move the cursor under it.
  if Searching then
  begin
    if FDialog.Visible and FDialog.ContainsLocal(ALocalCol, ALocalRow) then
      FDialog.HandleClick(ALocalCol, ALocalRow, AShift);
    Exit(True);
  end;
  // Dialog frame first (may overlap F-bar on short windows); F-bar hints next
  // (Y/N/Esc for AskSave); only then treat outside click as Cancel.
  if Assigned(FDialog) and FDialog.Visible and
     FDialog.ContainsLocal(ALocalCol, ALocalRow) then
    Exit(FDialog.HandleClick(ALocalCol, ALocalRow, AShift));
  if ALocalRow = KeyBarRow(Area.Height) then
    Exit(HandleFunctionBarClick(ALocalCol, AShift));
  if (ALocalRow = StatusLineRow(Area.Height)) and ((FDialog = nil) or not FDialog.Visible) then
    Exit(HandleStatusLineClick(ALocalCol, AShift));
  if Assigned(FDialog) and FDialog.Visible then
    Exit(FDialog.HandleClick(ALocalCol, ALocalRow));
  if FConfirm <> ecNone then
    Exit;
  // Frame [x] (DrawWindowFrame) - embedded Viewer/Editor and standalone.
  Frame := TRectI.Make(0, 0, Area.Width - 1, Area.Height - 1);
  if WindowFrameCloseHit(Frame, ALocalCol, ALocalRow) then
  begin
    RequestClose;
    Exit(True);
  end;
  W := Area.Width;
  Bottom := ContentBottomRow;
  if (W < 8) or (Bottom < 1) then
    Exit;

  FScrollHorizontal := (ALocalRow = Bottom + 1) and (ALocalCol >= 1) and
    (ALocalCol <= TextWidth) and (MaxLeft > 0);
  if FScrollHorizontal or (ALocalCol = W - 2) then
  begin
    if FScrollHorizontal then
    begin
      // Transpose the horizontal track to reuse the vertical hit geometry.
      FScrollHit := HitVerticalScrollBar(TRectI.Make(0, 1, 0, TextWidth),
        0, ALocalCol, FLeftCol, MaxLeft);
      FScrollStartRow := ALocalCol;
      FScrollStartTop := FLeftCol;
    end
    else
    begin
      if (ALocalRow < 1) or (ALocalRow > Bottom) then
        Exit;
      // Wrapped Markdown can scroll within a paragraph even when all lines fit.
      if ALocalRow = 1 then
        FScrollHit := sbhUp
      else if ALocalRow = Bottom then
        FScrollHit := sbhDown
      else
        FScrollHit := HitVerticalScrollBar(TRectI.Make(W - 2, 1, W - 2, Bottom),
          ALocalCol, ALocalRow, FTopLine, Max(ContentRowCount - ViewHeight, 0));
      FScrollStartRow := ALocalRow;
      FScrollStartTop := FTopLine;
    end;
    case FScrollHit of
      sbhUp, sbhDown:
        begin
          FScrollTimer.Interval := 350;
          FScrollTimer.Enabled := True;
          ScrollArrow;
        end;
      sbhPageUp, sbhPageDown:
        begin
          FScrollStartRow := -1;
          ScrollToBarRow(IfThen(FScrollHorizontal, ALocalCol, ALocalRow));
          FScrollHit := sbhOutside;
        end;
    end;
    Exit(True);
  end;

  if not HitTextCell(ALocalCol, ALocalRow, Row, Col) then
    Exit;

  Result := True;
  LeaveFollowIfMoved(Row);
  if (ssAlt in AShift) and BlockAllowed then
  begin
    FClicks.Reset;
    BreakInsertCoalesce;
    FSelAnchorRow := Row;
    FSelAnchorCol := VirtualColAt(ALocalCol, Row);
    FBlockCol := FSelAnchorCol;
    FColumnMode := True;
    FCursorRow := Row;
    FCursorCol := Col;
    EnsureCursorVisible;
    NotifyHost;
  end
  else if ssShift in AShift then
  begin
    FClicks.Reset;
    SetCursorPos(Row, Col, True);
  end
  else if not FHexMode and (FClicks.Hit(ALocalCol, ALocalRow) > 1) and
          not LinkAtPos(Row, Col, ClickLink) then
  begin
    // Double click = word, the next quick click = whole line. No drag
    // selection afterwards: the range is already final.
    SelectClickRange(Row, Col, FClicks.Count = 3);
    Exit;
  end
  else
  begin
    // Anchor at click; selection appears when the cursor moves on drag.
    BreakInsertCoalesce;
    FColumnMode := False;
    FSelAnchorRow := Row;
    FSelAnchorCol := Col;
    FCursorRow := Row;
    FCursorCol := Col;
    EnsureCursorVisible;
    NotifyHost;
    // The Help window tracks its own link presses.
    if FMarkdownMode and not FHelpMode then
      LinkAtCursor(FPressLink);
  end;
  FMouseSelecting := True;
end;

function TEditorWindow.HandleMouseMove(ALocalCol, ALocalRow: Integer): Boolean;
var
  Row, Col, Bottom, CharOffset: Integer;
begin
  if FScrollHit = sbhThumb then
  begin
    ScrollToBarRow(IfThen(FScrollHorizontal, ALocalCol, ALocalRow));
    Exit(True);
  end;
  if (FScrollHit in [sbhUp, sbhDown]) and
     ((FScrollHorizontal and ((ALocalRow <> ContentBottomRow + 1) or (ALocalCol <> FScrollStartRow))) or
      (not FScrollHorizontal and ((ALocalCol <> Area.Width - 2) or (ALocalRow <> FScrollStartRow)))) then
    StopScrollBar;
  Result := False;
  if not FMouseSelecting then
    Exit;
  Result := True;

  if HitTextCell(ALocalCol, ALocalRow, Row, Col) then
  begin
    LeaveFollowIfMoved(Row);
    if FColumnMode then
    begin
      if (Row <> FCursorRow) or (VirtualColAt(ALocalCol, Row) <> FBlockCol) then
      begin
        FCursorRow := Row;
        FBlockCol := VirtualColAt(ALocalCol, Row);
        FCursorCol := Col;
        EnsureCursorVisible;
        NotifyHost;
      end;
    end
    else if (Row <> FCursorRow) or (Col <> FCursorCol) then
    begin
      FCursorRow := Row;
      FCursorCol := Col;
      EnsureCursorVisible;
      NotifyHost;
    end;
    Exit;
  end;

  // Drag above/below the text pane -> scroll and keep selecting.
  Bottom := ContentBottomRow;
  if (ALocalRow < 1) and (FTopLine > 0) then
  begin
    ScrollBy(-1);
    if WrapActive then
    begin
      if MapDisplayRowToLine(FTopLine, TextWidth, Row, CharOffset) then
        Col := WrapHit(Row, CharOffset, Max(ALocalCol - 1, 0))
      else
      begin
        Row := 0;
        Col := 0;
      end;
    end
    else
    begin
      Row := FTopLine;
      Col := EditorCharAtCell(DocLineOrEmpty(Row), 0, FLeftCol + Max(ALocalCol - 1, 0));
    end;
    ClampDocPos(Row, Col);
    FCursorRow := Row;
    FCursorCol := Col;
    NotifyHost;
  end
  else if ALocalRow > Bottom then
  begin
    ScrollBy(1);
    if WrapActive then
    begin
      if MapDisplayRowToLine(FTopLine + ViewHeight - 1, TextWidth, Row, CharOffset) then
        Col := WrapHit(Row, CharOffset, Max(ALocalCol - 1, 0))
      else
      begin
        Row := Max(FDoc.LineCount - 1, 0);
        Col := 0;
      end;
    end
    else
    begin
      Row := Min(FTopLine + ViewHeight - 1, Max(FDoc.LineCount - 1, 0));
      Col := EditorCharAtCell(DocLineOrEmpty(Row), 0, FLeftCol + Max(ALocalCol - 1, 0));
    end;
    ClampDocPos(Row, Col);
    FCursorRow := Row;
    FCursorCol := Col;
    NotifyHost;
  end;
end;

function TEditorWindow.HandleMouseUp: Boolean;
var
  Link: string;
begin
  Result := FMouseSelecting or (FScrollHit in [sbhThumb, sbhUp, sbhDown]);
  StopScrollBar;
  FMouseSelecting := False;
  // A plain click (no drag selection) on a link follows it: an external one
  // offers to open it, a local one opens in this window.
  if (FPressLink <> '') and IsClickNotDrag and LinkAtCursor(Link) and
     (Link = FPressLink) then
  begin
    FPressLink := '';
    if IsExternalLink(Link) then
      OpenExternalLink(Link)
    else
      FollowLocalLink(Link);
    Exit(True);
  end;
  FPressLink := '';
end;

procedure TEditorWindow.SetCursorVisible(AVisible: Boolean);
begin
  if FCursorVisible = AVisible then
    Exit;
  FCursorVisible := AVisible;
  Invalidate;
  NotifyHost;
end;

function TEditorWindow.KeymapChain: TArray<TKeymapContext>;
begin
  Result := EditorKeymapChain(EditorIsViewOnly, EditorIsMarkdownMode);
end;

function TEditorWindow.HandleInput(var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char): Boolean;
begin
  Result := True;
  if not FCursorVisible then
  begin
    FCursorVisible := True;
    Invalidate;
  end;
  // Normalize Enter before dialog (FMX may deliver raw 13/10 or KeyChar only).
  if (AKey = 0) and ((AKeyChar = #13) or (AKeyChar = #10)) then
    AKey := vkReturn;
  if (AKey = 10) or (AKey = 13) then
    AKey := vkReturn;
  // AskSave: resolve Yes/No/Cancel here so F-bar letter hints and dialog buttons
  // cannot desync (a dialog-only path would swallow the outcome on Esc/outside).
  if FConfirm = ecAskSave then
    Exit(FDialogs.HandleAskSaveInput(AKey, AShift, AKeyChar));
  // While searching Esc stops the pass and the progress window takes the other
  // keys; typing into the incremental search starts it over.
  if Searching then
    if (AKey = vkEscape) and (AShift = []) then
    begin
      FScan.Cancel;
      AKey := 0;
      AKeyChar := #0;
      Exit(True);
    end
    else if FIncActive then
      AbortScan
    else
    begin
      if FDialog.Visible then
        FDialog.HandleInput(AKey, AShift, AKeyChar);
      AKey := 0;
      AKeyChar := #0;
      Exit(True);
    end;
  if Assigned(FDialog) and FDialog.Visible then
    Exit(FDialog.HandleInput(AKey, AShift, AKeyChar));
  if FSurfaceHandle <> 0 then
    Exit(SurfaceInput(AKey, AShift, AKeyChar));
  if FDoc.Loading and (AKey = vkEscape) and (AShift = []) then
  begin
    RequestClose;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;

  if FHexMode and (AKey = vkInsert) and (AShift = []) then
  begin
    HexInsertZero;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;

  // Markdown Viewer: Backspace / Alt+Left return from a followed local link.
  if FMarkdownMode and not FHelpMode and (FLinkHistory.Count > 0) and
     (((AKey = vkBack) and (AShift = [])) or ((AKey = vkLeft) and (AShift = [ssAlt]))) then
  begin
    LinkGoBack;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;

  // Markdown Viewer: Tab / Shift+Tab select the next / previous link.
  if FMarkdownMode and ((AKey = vkTab) or ((AKey = 0) and (AKeyChar = #9))) and
     TKeyChord.Make(AKey, AKeyChar, AShift).HasMods([], [ssShift]) then
  begin
    SelectMarkdownLink(not (ssShift in AShift));
    AKey := 0;
    AKeyChar := #0;
    Exit;
  end;

  if FIncActive and IncSearchInput(AKey, AShift, AKeyChar) then
    Exit(True);
  if (FDrawStyle <> 0) and DrawInput(AKey, AShift, AKeyChar) then
    Exit(True);

  // Moving up or to the top leaves follow mode.
  if FFollow and ((AKey = vkUp) or (AKey = vkPrior) or (AKey = vkHome)) and
     (AShift * [ssShift, ssAlt] = []) then
    StopFollow;

  Result := DispatchEditorKeys(FKeymapHost, AKey, AShift, AKeyChar, ViewHeight);
end;
end.

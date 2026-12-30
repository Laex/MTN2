unit uEditorInput;

{ Editor/Viewer key dispatch extracted from TEditorWindow.HandleInput.
  Host stays a thin facade: dialog/find-prompt routing stays on the window;
  this unit maps keymap actions (uKeymap: contexts Document, Viewer, Editor,
  Markdown) onto the host and owns the keys that are not commands. }

interface

uses
  System.SysUtils, System.Classes, System.UITypes, uKeymap, uEditorLineOps;

const
  /// <summary>AColDelta of a block move that goes to the start / end of the line.</summary>
  BlockColHome = -$40000000;
  BlockColEnd = $40000000;

type
  TEditorProc = procedure of object;
  TEditorBoolFn = function: Boolean of object;
  TEditorExtendProc = procedure(AExtendSel: Boolean) of object;
  TEditorFindProc = procedure(AForward: Boolean) of object;
  TEditorLineDirProc = procedure(AAscendingOrRight: Boolean) of object;
  TEditorMoveProc = procedure(ARowDelta, AColDelta: Integer;
    AExtendSel: Boolean) of object;
  TEditorWordProc = procedure(AForward, AExtendSel: Boolean) of object;
  TEditorPageProc = procedure(ADown, AExtendSel: Boolean) of object;
  TEditorBlockMoveProc = procedure(ARowDelta, AColDelta: Integer) of object;
  TEditorCharProc = procedure(ACh: Char) of object;
  TEditorAlignProc = procedure(AMode: TAlignMode) of object;

  TEditorKeymapHost = record
    CanEdit: TEditorBoolFn;
    ViewOnly: TEditorBoolFn;
    MarkdownMode: TEditorBoolFn;
    FindNeedleEmpty: TEditorBoolFn;
    ToggleViewMode: TEditorProc;
    ToggleHexMode: TEditorProc;
    ToggleMarkdownMode: TEditorProc;
    OpenEncodingDialog: TEditorProc;
    CycleEncoding: TEditorProc;
    OpenGotoDialog: TEditorProc;
    OpenReplaceDialog: TEditorProc;
    OpenFindDialog: TEditorProc;
    FindNextOrPrev: TEditorFindProc;
    SaveDoc: TEditorProc;
    ToggleMarks: TEditorProc;
    ToggleWordWrap: TEditorProc;
    ToggleFollow: TEditorProc;
    CopySelectionOrLine: TEditorProc;
    PasteText: TEditorProc;
    CutSelectionOrLine: TEditorProc;
    SelectAll: TEditorProc;
    ClearSelection: TEditorProc;
    NotifyHost: TEditorProc;
    UndoEdit: TEditorProc;
    RedoEdit: TEditorProc;
    DeleteCurrentLine: TEditorProc;
    DeleteToEndOfLine: TEditorProc;
    InsertBlankLineBelow: TEditorProc;
    SortLines: TEditorLineDirProc;
    UniqueLines: TEditorProc;
    OpenReflowDialog: TEditorProc;
    ShiftLines: TEditorLineDirProc;
    ToggleBookmark: TEditorProc;
    GotoBookmark: TEditorFindProc;
    OpenBookmarkList: TEditorProc;
    ToggleAutoIndent: TEditorProc;
    ChangeCase: TEditorProc;
    AlignLines: TEditorAlignProc;
    ToggleAutoWrap: TEditorProc;
    StartIncSearch: TEditorProc;
    ToggleDrawLines: TEditorProc;
    MoveWord: TEditorWordProc;
    MoveCursor: TEditorMoveProc;
    PageCursor: TEditorPageProc;
    MoveBlockCursor: TEditorBlockMoveProc;
    BreakInsertCoalesce: TEditorProc;
    GotoFileHome: TEditorExtendProc;
    GotoFileEnd: TEditorExtendProc;
    GotoLineHome: TEditorExtendProc;
    GotoLineEnd: TEditorExtendProc;
    RequestClose: TEditorProc;
    DoBackspace: TEditorProc;
    DoDelete: TEditorProc;
    DoEnter: TEditorProc;
    InsertChar: TEditorCharProc;
  end;

/// <summary>Keymap commands (ActiveKeymap) first, then cursor keys and
/// typing. True when the key was used; AKey/AKeyChar are then consumed.</summary>
function DispatchEditorKeys(const AHost: TEditorKeymapHost; var AKey: Word;
  AShift: TShiftState; var AKeyChar: Char; AViewH: Integer): Boolean;
/// <summary>The keymap contexts a document looks keys up in, most specific
/// first (Global not included).</summary>
function EditorKeymapChain(AViewOnly, AMarkdown: Boolean): TArray<TKeymapContext>;
/// <summary>DispatchEditorKeys against AProfile instead of ActiveKeymap.</summary>
function DispatchEditorKeysWith(const AProfile: TKeymapProfile;
  const AHost: TEditorKeymapHost; var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char; AViewH: Integer): Boolean;

implementation

uses
  uKeyChord, uCommandRegistry;

procedure ConsumeKey(var AKey: Word; var AKeyChar: Char; AClearChar: Boolean);
begin
  AKey := 0;
  if AClearChar then
    AKeyChar := #0;
end;

function HostCanEdit(const AHost: TEditorKeymapHost): Boolean;
begin
  Result := Assigned(AHost.CanEdit) and AHost.CanEdit();
end;

function HostViewOnly(const AHost: TEditorKeymapHost): Boolean;
begin
  Result := Assigned(AHost.ViewOnly) and AHost.ViewOnly();
end;

function HostMarkdownMode(const AHost: TEditorKeymapHost): Boolean;
begin
  Result := Assigned(AHost.MarkdownMode) and AHost.MarkdownMode();
end;

function HostFindEmpty(const AHost: TEditorKeymapHost): Boolean;
begin
  Result := Assigned(AHost.FindNeedleEmpty) and AHost.FindNeedleEmpty();
end;

{ ---- Dispatch ---------------------------------------------------------------

  Commands come from the keymap (uKeymap): the keystroke is looked up along
  the document's context chain -- Markdown (while rendering it), then Viewer
  or Editor, then Document -- and the action found is run (see TActionRun
  for one that does not apply right now). What is not a command stays here: '/' and numpad 5 in the viewer, Ctrl+arrows /
  Home / End, cursor movement and typing. }

function EditorKeymapChain(AViewOnly, AMarkdown: Boolean): TArray<TKeymapContext>;
begin
  if AViewOnly then
    Result := [kcViewer, kcDocument]
  else
    Result := [kcEditor, kcDocument];
  if AMarkdown then
    Result := [kcMarkdown] + Result;
end;

function DocumentChain(const AHost: TEditorKeymapHost): TArray<TKeymapContext>;
begin
  Result := EditorKeymapChain(HostViewOnly(AHost), HostMarkdownMode(AHost));
end;

/// <summary>F7-family "find again": opens the prompt while there is no needle.</summary>
procedure FindAgain(const AHost: TEditorKeymapHost; AForward: Boolean);
begin
  if HostFindEmpty(AHost) then
    AHost.OpenFindDialog()
  else
    AHost.FindNextOrPrev(AForward);
end;

type
  TActionRun = (
    arDone,    // ran: the key is used
    arPass,    // an editor command on a read-only document: the key goes on
               // to the cursor / editing keys (Del still offers to unlock)
    arReject   // does not apply here (word wrap over rendered Markdown): unused
  );

function RunAction(const AHost: TEditorKeymapHost; AAction: TKeymapAction): TActionRun;
begin
  Result := arDone;
  case AAction of
    kaDocToggleEdit:
      AHost.ToggleViewMode();
    kaDocHex:
      AHost.ToggleHexMode();
    kaDocMarkdown, kaMarkdownSource:
      AHost.ToggleMarkdownMode();
    kaDocEncodingNext:
      AHost.CycleEncoding();
    kaDocEncoding:
      AHost.OpenEncodingDialog();
    kaDocGotoLine:
      AHost.OpenGotoDialog();
    kaDocFind:
      AHost.OpenFindDialog();
    kaDocFindNext:
      FindAgain(AHost, True);
    kaDocFindPrev:
      FindAgain(AHost, False);
    kaDocCopy:
      AHost.CopySelectionOrLine();
    kaDocSelectAll:
      AHost.SelectAll();
    kaDocClearSelection:
      begin
        AHost.ClearSelection();
        AHost.NotifyHost();
      end;
    kaDocClose:
      AHost.RequestClose();
    kaEditorToggleMarks:
      AHost.ToggleMarks();
    kaEditorBookmarkToggle:
      AHost.ToggleBookmark();
    kaEditorBookmarkNext:
      AHost.GotoBookmark(True);
    kaEditorBookmarkPrev:
      AHost.GotoBookmark(False);
    kaEditorBookmarkList:
      AHost.OpenBookmarkList();
    kaEditorAutoIndent:
      AHost.ToggleAutoIndent();
    kaEditorIncSearch:
      AHost.StartIncSearch();
    kaEditorSoftWrap:
      if not HostViewOnly(AHost) then
        AHost.ToggleWordWrap()
      else
        Result := arReject;
    kaViewerWordWrap:
      if HostViewOnly(AHost) and not HostMarkdownMode(AHost) then
        AHost.ToggleWordWrap()
      else
        Result := arReject;
    kaViewerFollow:
      if HostViewOnly(AHost) and not HostMarkdownMode(AHost) then
        AHost.ToggleFollow()
      else
        Result := arReject;
  else
    // Editor commands change the text: only while it can be edited.
    if not HostCanEdit(AHost) then
      Exit(arPass);
    case AAction of
      kaEditorSave:
        AHost.SaveDoc();
      kaEditorReplace:
        AHost.OpenReplaceDialog();
      kaEditorPaste:
        AHost.PasteText();
      kaEditorCut:
        AHost.CutSelectionOrLine();
      kaEditorUndo:
        AHost.UndoEdit();
      kaEditorRedo:
        AHost.RedoEdit();
      kaEditorDeleteLine:
        AHost.DeleteCurrentLine();
      kaEditorDeleteToEol:
        AHost.DeleteToEndOfLine();
      kaEditorInsertLine:
        AHost.InsertBlankLineBelow();
      kaEditorSortLines:
        AHost.SortLines(True);
      kaEditorSortLinesDesc:
        AHost.SortLines(False);
      kaEditorUniqueLines:
        AHost.UniqueLines();
      kaEditorReflow:
        AHost.OpenReflowDialog();
      kaEditorShiftRight:
        AHost.ShiftLines(True);
      kaEditorShiftLeft:
        AHost.ShiftLines(False);
      kaEditorChangeCase:
        AHost.ChangeCase();
      kaEditorAlignLeft:
        AHost.AlignLines(amLeft);
      kaEditorAlignCenter:
        AHost.AlignLines(amCenter);
      kaEditorAlignRight:
        AHost.AlignLines(amRight);
      kaEditorAutoWrap:
        AHost.ToggleAutoWrap();
      kaEditorDrawLines:
        AHost.ToggleDrawLines();
    else
      Result := arPass;
    end;
  end;
end;

{ Keys that are not keymap commands. }
function DispatchBuiltInKeys(const AHost: TEditorKeymapHost; const K: TKeyChord;
  var AKey: Word; var AKeyChar: Char; AViewH: Integer): Boolean;
var
  Extend: Boolean;
begin
  Result := True;
  Extend := ssShift in K.Mods;

  // Viewer: '/' opens find (a typed character, not a key: not in the keymap);
  // numpad 5 closes like F10.
  if HostViewOnly(AHost) and (K.Ch = '/') and K.HasMods([], [ssShift]) then
  begin
    AHost.OpenFindDialog();
    ConsumeKey(AKey, AKeyChar, True);
    Exit;
  end;
  if HostViewOnly(AHost) and (K.Matches(vkNumpad5) or K.Matches(vkClear)) then
  begin
    AHost.RequestClose();
    ConsumeKey(AKey, AKeyChar, True);
    Exit;
  end;

  // Alt+Shift+cursor keys grow a rectangular block.
  if Assigned(AHost.MoveBlockCursor) and K.HasMods([ssAlt, ssShift], []) then
  begin
    case K.Key of
      vkUp:    AHost.MoveBlockCursor(-1, 0);
      vkDown:  AHost.MoveBlockCursor(1, 0);
      vkLeft:  AHost.MoveBlockCursor(0, -1);
      vkRight: AHost.MoveBlockCursor(0, 1);
      vkPrior: AHost.MoveBlockCursor(-AViewH, 0);
      vkNext:  AHost.MoveBlockCursor(AViewH, 0);
      vkHome:  AHost.MoveBlockCursor(0, BlockColHome);
      vkEnd:   AHost.MoveBlockCursor(0, BlockColEnd);
    else
      Result := False;
    end;
    if Result then
    begin
      ConsumeKey(AKey, AKeyChar, False);
      Exit;
    end;
    Result := True;
  end;

  // Ctrl+Left/Right word, Ctrl+Home/End file start / end (Shift extends).
  if K.HasMods([ssCtrl], [ssShift]) then
    case K.Key of
      vkLeft, vkRight:
        begin
          AHost.MoveWord(K.Key = vkRight, Extend);
          ConsumeKey(AKey, AKeyChar, False);
          Exit;
        end;
      vkHome:
        begin
          AHost.GotoFileHome(Extend);
          ConsumeKey(AKey, AKeyChar, False);
          Exit;
        end;
      vkEnd:
        begin
          AHost.GotoFileEnd(Extend);
          ConsumeKey(AKey, AKeyChar, False);
          Exit;
        end;
    end;

  // A tab can arrive as a virtual key or as a control character.
  if (K.Matches(vkTab) or (K.Matches(0) and (K.Ch = #9))) and
     not HostViewOnly(AHost) and not HostMarkdownMode(AHost) then
  begin
    AHost.InsertChar(#9);
    ConsumeKey(AKey, AKeyChar, True);
    Exit;
  end;

  // Cursor movement and editing keys, then typed characters.
  case K.Key of
    vkUp:            AHost.MoveCursor(-1, 0, Extend);
    vkDown:          AHost.MoveCursor(1, 0, Extend);
    vkLeft:          AHost.MoveCursor(0, -1, Extend);
    vkRight:         AHost.MoveCursor(0, 1, Extend);
    vkPrior, vkNext:
      begin
        AHost.BreakInsertCoalesce();
        if Assigned(AHost.PageCursor) then
          AHost.PageCursor(K.Key = vkNext, Extend)
        else if K.Key = vkNext then
          AHost.MoveCursor(AViewH, 0, Extend)
        else
          AHost.MoveCursor(-AViewH, 0, Extend);
      end;
    vkHome:          AHost.GotoLineHome(Extend);
    vkEnd:           AHost.GotoLineEnd(Extend);
    vkBack:          AHost.DoBackspace();
    vkDelete:        AHost.DoDelete();
    vkReturn:        AHost.DoEnter();
  else
    if K.IsPrintable and K.HasMods([], [ssShift]) then
    begin
      AHost.InsertChar(K.Ch);
      ConsumeKey(AKey, AKeyChar, True);
    end
    else
      Result := False;
    Exit;
  end;
  ConsumeKey(AKey, AKeyChar, False);
end;

function DispatchEditorKeysWith(const AProfile: TKeymapProfile;
  const AHost: TEditorKeymapHost; var AKey: Word; AShift: TShiftState;
  var AKeyChar: Char; AViewH: Integer): Boolean;
var
  K: TKeyChord;
  Act: TKeymapAction;
begin
  K := TKeyChord.Make(AKey, AKeyChar, AShift);
  Act := MatchActionIn(AProfile, DocumentChain(AHost),
    KeymapLookupKey(AKey, AKeyChar), AShift);
  // Plugin hooks on the viewer / editor commands, and plugin commands bound to a
  // chord no document action owns, come before the built-in handlers.
  if (Act <> kaNone) and InterceptKeymapAction(Act, 'key') then
  begin
    ConsumeKey(AKey, AKeyChar, True);
    Exit(True);
  end;
  if (Act = kaNone) and TryRunBoundCommand(KeymapLookupKey(AKey, AKeyChar), AShift) then
  begin
    ConsumeKey(AKey, AKeyChar, True);
    Exit(True);
  end;
  if Act <> kaNone then
    case RunAction(AHost, Act) of
      arReject:
        Exit(False);
      arDone:
        begin
          // The F-key commands and Esc / F10 leave AKeyChar as it was; the
          // rest (Ctrl+letter chords among them) clear it so no character is
          // typed.
          ConsumeKey(AKey, AKeyChar, not (Act in [kaDocToggleEdit, kaDocEncodingNext,
            kaDocEncoding, kaDocGotoLine, kaDocFindNext, kaDocFindPrev, kaDocClose]));
          Exit(True);
        end;
    end;
  Result := DispatchBuiltInKeys(AHost, K, AKey, AKeyChar, AViewH);
end;

function DispatchEditorKeys(const AHost: TEditorKeymapHost; var AKey: Word;
  AShift: TShiftState; var AKeyChar: Char; AViewH: Integer): Boolean;
begin
  Result := DispatchEditorKeysWith(ActiveKeymap, AHost, AKey, AShift, AKeyChar, AViewH);
end;

end.

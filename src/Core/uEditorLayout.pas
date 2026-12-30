unit uEditorLayout;

{ Pure layout / chrome helpers extracted from TEditorWindow: word-wrap
  mapping, mode title, CanEdit, status-line fragments, word-char class. }

interface

uses
  System.SysUtils, System.Math;

type
  TEditorLineTextFn = reference to function(AIndex: Integer): string;

function EditorIsWordChar(ACh: Char): Boolean;
function EditorModeTitle(AHexMode, AMarkdownMode, AViewOnly: Boolean): string;
function EditorCanEdit(AViewOnly, AHexMode, AMarkdownMode, ABinary, AReady,
  AReadOnly, ASaving, ALoading: Boolean): Boolean;
function EditorCanHexEdit(AViewOnly, AReady, AReadOnly, ASaving,
  ALoading: Boolean): Boolean;
function EditorDirtyName(const AName: string; AShowDirty: Boolean): string;
function EditorCharWidth(ACh: Char; ACell: Integer): Integer;
function EditorCells(const ALine: string; AStart, AStop: Integer; AOrigin: Integer = 0): Integer;
function EditorCharAtCell(const ALine: string; AStart, ACell: Integer; AOrigin: Integer = -1): Integer;
/// <summary>Rows a line of ALineLen single-cell characters takes at width ATextW.</summary>
function WrappedSegCount(ALineLen, ATextW: Integer): Integer;
/// <summary>Characters of the wrapped chunk that starts at character AStart (0-based):
/// as many as fit ATextW cells, at least one while any are left.</summary>
function WrapChunkLen(const ALine: string; AStart, ATextW: Integer; AOrigin: Integer = 0;
  AByWord: Boolean = False): Integer;
/// <summary>Rows ALine takes at width ATextW cells (wide characters take two).</summary>
function WrappedLineRows(const ALine: string; ATextW: Integer; AByWord: Boolean = False): Integer;
/// <summary>Character offset (0-based) where chunk AChunk of ALine starts.</summary>
function WrappedChunkStart(const ALine: string; AChunk, ATextW: Integer; AByWord: Boolean = False): Integer;
/// <summary>Chunk index of ALine that holds character offset AOffset.</summary>
function WrappedChunkOf(const ALine: string; AOffset, ATextW: Integer; AByWord: Boolean = False): Integer;
function CountWrappedRows(ALineCount, ATextW: Integer;
  const AGetLine: TEditorLineTextFn): Integer;
function MapWrappedDisplayToLine(ALineCount, ADisplayRow, ATextW: Integer;
  const AGetLine: TEditorLineTextFn; out ALineIdx, ACharOffset: Integer): Boolean;
function MapWrappedLineToDisplay(ALineCount, ALineIdx, ACharOffset,
  ATextW: Integer; const AGetLine: TEditorLineTextFn): Integer;
procedure EditorPosAndLinesText(AReady, ALoading, AHexMode: Boolean;
  ACursorRow, ACursorCol, AHexBytesPerRow, AByteCount, ALineCount: Integer;
  const AError: string; out APosText, ALinesText: string);
/// <summary>0-based draw column of an insert caret in a 1-based wrapped chunk,
/// or False if the caret is not on this chunk.</summary>
function EditorCaretDrawCol(ACursorCol, AChunkStart1, AChunkEnd1, ADisplayLen,
  ATextW: Integer; ALastChunk: Boolean; out ADrawCol: Integer): Boolean;
function EditorStatusFlag(AHexMode, AViewOnly, AWordWrap, AReadOnly,
  ASaving: Boolean; const ADocStatus: string): string;
/// <summary>The note shown while a document loads: ANote names the stage (the
/// loading note when empty), followed by the bytes read when the size is not
/// known (the progress line shows them otherwise).</summary>
function EditorLoadingText(const ANote: string; ADone, ATotal: Int64): string;
/// <summary>Share of the load done, 0..100; -1 while the size is not known.</summary>
function EditorLoadingPercent(ADone, ATotal: Int64): Integer;
/// <summary>The percentage and sizes next to the progress bar, followed by the
/// rate and the time left when ASpeed (bytes per second) is known; '' while the
/// size is not known.</summary>
function EditorLoadingProgressText(ADone, ATotal: Int64; ASpeed: Int64 = 0): string;
/// <summary>What the window title says after the mode while a document loads:
/// the file name with the percentage (APercent < 0 = not known), or the bare
/// loading note for a document without a name.</summary>
function EditorLoadingTitle(const AName: string; APercent: Integer): string;
/// <summary>A span of seconds as m:ss, or h:mm:ss from an hour on.</summary>
function EditorDurationText(ASeconds: Int64): string;
/// <summary>Where the moving segment of a bar of ABarWidth cells stands at
/// step APhase of a load of unknown size: it runs to the right end and back.</summary>
procedure EditorLoadingMarquee(APhase, ABarWidth: Integer; out AStart, ALength: Integer);
/// <summary>How many of ABarWidth cells of the progress bar are filled.</summary>
function EditorLoadingBarFill(ADone, ATotal: Int64; ABarWidth: Integer): Integer;

implementation

uses
  uInputLine, uStrings, uCharWidth, uVfsUtils, uDisplaySettings;

function EditorLoadingText(const ANote: string; ADone, ATotal: Int64): string;
begin
  Result := ANote;
  if Result = '' then
    Result := T('ui.editor.loading', 'Loading...');
  if (ATotal <= 0) and (ADone > 0) then
    Result := Result + ' ' + TVfsUtils.FormatFileSize(ADone);
end;

// The file can grow while it is read, so ADone may pass ATotal.
function ClampLoadDone(ADone, ATotal: Int64): Int64;
begin
  Result := EnsureRange(ADone, 0, ATotal);
end;

function EditorLoadingPercent(ADone, ATotal: Int64): Integer;
begin
  if ATotal <= 0 then
    Exit(-1);
  Result := Integer(ClampLoadDone(ADone, ATotal) * 100 div ATotal);
end;

function EditorLoadingTitle(const AName: string; APercent: Integer): string;
begin
  if AName = '' then
    Result := T('ui.editor.loading', 'Loading...')
  else if APercent < 0 then
    Result := AName + ' - ' + T('ui.editor.loading', 'Loading...')
  else
    Result := Format('%s - %d%%', [AName, APercent]);
end;

function EditorDurationText(ASeconds: Int64): string;
begin
  if ASeconds < 0 then
    ASeconds := 0;
  if ASeconds < 3600 then
    Result := Format('%d:%.2d', [ASeconds div 60, ASeconds mod 60])
  else
    Result := Format('%d:%.2d:%.2d', [ASeconds div 3600, ASeconds mod 3600 div 60,
      ASeconds mod 60]);
end;

function EditorLoadingProgressText(ADone, ATotal: Int64; ASpeed: Int64): string;
begin
  if ATotal <= 0 then
    Exit('');
  ADone := ClampLoadDone(ADone, ATotal);
  Result := T('ui.editor.loadingProgress', '%d%%  %s of %s',
    [EditorLoadingPercent(ADone, ATotal), TVfsUtils.FormatFileSize(ADone),
     TVfsUtils.FormatFileSize(ATotal)]);
  if ASpeed <= 0 then
    Exit;
  Result := Result + '  ' + T('ui.editor.loadingSpeed', '%s/s', [TVfsUtils.FormatFileSize(ASpeed)]);
  // Rounded up, so the last second does not show as 0:00.
  if ADone < ATotal then
    Result := Result + '  ' + T('ui.editor.loadingEta', '%s left',
      [EditorDurationText((ATotal - ADone + ASpeed - 1) div ASpeed)]);
end;

procedure EditorLoadingMarquee(APhase, ABarWidth: Integer; out AStart, ALength: Integer);
var
  Travel, Step: Integer;
begin
  AStart := 0;
  ALength := EnsureRange(ABarWidth div 5, 1, Max(ABarWidth, 1));
  Travel := ABarWidth - ALength;
  if Travel <= 0 then
    Exit;
  Step := Abs(APhase) mod (2 * Travel);
  if Step <= Travel then
    AStart := Step
  else
    AStart := 2 * Travel - Step;
end;

function EditorLoadingBarFill(ADone, ATotal: Int64; ABarWidth: Integer): Integer;
begin
  if (ATotal <= 0) or (ABarWidth <= 0) then
    Exit(0);
  Result := Integer(ClampLoadDone(ADone, ATotal) * ABarWidth div ATotal);
end;

// Same alphabet as the input lines (Ctrl+arrows, double-click word).
function EditorIsWordChar(ACh: Char): Boolean;
begin
  Result := TextIsWordChar(ACh);
end;

function EditorModeTitle(AHexMode, AMarkdownMode, AViewOnly: Boolean): string;
begin
  if AHexMode then
    Result := T('ui.window.hex', 'Hex')
  else if AMarkdownMode then
    Result := T('ui.window.markdown', 'Markdown')
  else if AViewOnly then
    Result := T('ui.window.viewer', 'Viewer')
  else
    Result := T('ui.window.editor', 'Editor');
end;

function EditorCanEdit(AViewOnly, AHexMode, AMarkdownMode, ABinary, AReady,
  AReadOnly, ASaving, ALoading: Boolean): Boolean;
begin
  Result := (not AViewOnly) and (not AHexMode) and (not AMarkdownMode) and
    (not ABinary) and AReady and (not AReadOnly) and (not ASaving) and
    (not ALoading);
end;

function EditorCanHexEdit(AViewOnly, AReady, AReadOnly, ASaving,
  ALoading: Boolean): Boolean;
begin
  Result := (not AViewOnly) and AReady and (not AReadOnly) and (not ASaving) and
    (not ALoading);
end;

function EditorDirtyName(const AName: string; AShowDirty: Boolean): string;
begin
  if AShowDirty then
    Result := '* ' + AName
  else
    Result := AName;
end;

function WrappedSegCount(ALineLen, ATextW: Integer): Integer;
begin
  if ATextW <= 0 then
    Exit(0);
  if ALineLen = 0 then
    Result := 1
  else
    Result := (ALineLen + ATextW - 1) div ATextW;
end;

function EditorCharWidth(ACh: Char; ACell: Integer): Integer;
begin
  if ACh = #9 then
    Result := GEditorTabWidth - ACell mod GEditorTabWidth
  else
    Result := CharDisplayWidth(ACh);
end;

function EditorCells(const ALine: string; AStart, AStop, AOrigin: Integer): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := AStart + 1 to Min(AStop, Length(ALine)) do
    Inc(Result, EditorCharWidth(ALine[I], AOrigin + Result));
end;

function EditorCharAtCell(const ALine: string; AStart, ACell, AOrigin: Integer): Integer;
var
  I, Used, W: Integer;
begin
  if AOrigin < 0 then
    AOrigin := EditorCells(ALine, 0, AStart);
  Used := 0;
  for I := AStart + 1 to Length(ALine) do
  begin
    W := EditorCharWidth(ALine[I], AOrigin + Used);
    if ACell < Used + W then
      Exit(I - 1 - Ord(InsideUtf16Pair(ALine, I - 1)));
    Inc(Used, W);
  end;
  Result := Max(AStart, Length(ALine)) + ACell - Used;
end;

function WrapChunkLen(const ALine: string; AStart, ATextW, AOrigin: Integer;
  AByWord: Boolean): Integer;
var
  I, Used, W: Integer;
begin
  Result := 0;
  if (ATextW <= 0) or (AStart < 0) or (AStart >= Length(ALine)) then
    Exit;
  Used := 0;
  for I := AStart + 1 to Length(ALine) do
  begin
    W := EditorCharWidth(ALine[I], AOrigin + Used);
    if Used + W > ATextW then
      Break;
    Inc(Used, W);
    Inc(Result);
  end;
  if InsideUtf16Pair(ALine, AStart + Result) then
    Dec(Result);
  if Result <= 0 then
    Result := 1 + Ord(InsideUtf16Pair(ALine, AStart + 1))
  else if AByWord and (AStart + Result < Length(ALine)) and
          not CharInSet(ALine[AStart + Result + 1], [' ', #9]) then
  begin
    // Keep indentation with the first word, even if the word must split.
    I := Result;
    while (I > 0) and not CharInSet(ALine[AStart + I], [' ', #9]) do
      Dec(I);
    W := I;
    while (I > 0) and CharInSet(ALine[AStart + I], [' ', #9]) do
      Dec(I);
    if I > 0 then
      Result := W;
  end;
end;

function WrappedLineRows(const ALine: string; ATextW: Integer; AByWord: Boolean = False): Integer;
var
  Pos, Len: Integer;
begin
  if ATextW <= 0 then
    Exit(0);
  if not AByWord and (ALine.IndexOf(#9) < 0) and not TextHasWide(ALine) then
    Exit(WrappedSegCount(Length(ALine), ATextW));
  Result := 0;
  Pos := 0;
  repeat
    Len := WrapChunkLen(ALine, Pos, ATextW, 0, AByWord);
    Inc(Pos, Len);
    Inc(Result);
  until Pos >= Length(ALine);
end;

// Character offset (0-based) where chunk AChunk of ALine starts.
function WrappedChunkStart(const ALine: string; AChunk, ATextW: Integer; AByWord: Boolean = False): Integer;
var
  I: Integer;
begin
  if not AByWord and (ALine.IndexOf(#9) < 0) and not TextHasWide(ALine) then
    Exit(AChunk * ATextW);
  Result := 0;
  for I := 1 to AChunk do
    Inc(Result, WrapChunkLen(ALine, Result, ATextW, 0, AByWord));
end;

// Chunk of ALine that holds character offset AOffset.
function WrappedChunkOf(const ALine: string; AOffset, ATextW: Integer; AByWord: Boolean = False): Integer;
var
  Pos, Len: Integer;
begin
  AOffset := Min(AOffset, Max(0, Length(ALine) - 1));
  if not AByWord and (ALine.IndexOf(#9) < 0) and not TextHasWide(ALine) then
    Exit(AOffset div ATextW);
  Result := 0;
  Pos := 0;
  repeat
    Len := WrapChunkLen(ALine, Pos, ATextW, 0, AByWord);
    if (Len = 0) or (Pos + Len > AOffset) then
      Exit;
    Inc(Pos, Len);
    Inc(Result);
  until False;
end;

function CountWrappedRows(ALineCount, ATextW: Integer;
  const AGetLine: TEditorLineTextFn): Integer;
var
  I: Integer;
begin
  Result := 0;
  if (ATextW <= 0) or (ALineCount <= 0) or not Assigned(AGetLine) then
    Exit;
  for I := 0 to ALineCount - 1 do
    Inc(Result, WrappedLineRows(AGetLine(I), ATextW));
end;

function MapWrappedDisplayToLine(ALineCount, ADisplayRow, ATextW: Integer;
  const AGetLine: TEditorLineTextFn; out ALineIdx, ACharOffset: Integer): Boolean;
var
  I, Segs, Accum: Integer;
  Line: string;
begin
  Result := False;
  ALineIdx := -1;
  ACharOffset := 0;
  if (ATextW <= 0) or (ADisplayRow < 0) or (ALineCount <= 0) or
     not Assigned(AGetLine) then
    Exit;
  Accum := 0;
  for I := 0 to ALineCount - 1 do
  begin
    Line := AGetLine(I);
    Segs := WrappedLineRows(Line, ATextW);
    if ADisplayRow < Accum + Segs then
    begin
      ALineIdx := I;
      ACharOffset := WrappedChunkStart(Line, ADisplayRow - Accum, ATextW);
      Exit(True);
    end;
    Inc(Accum, Segs);
  end;
end;

function MapWrappedLineToDisplay(ALineCount, ALineIdx, ACharOffset,
  ATextW: Integer; const AGetLine: TEditorLineTextFn): Integer;
var
  I: Integer;
begin
  Result := 0;
  if (ATextW <= 0) or (ALineCount <= 0) or not Assigned(AGetLine) then
    Exit;
  for I := 0 to Min(ALineIdx - 1, ALineCount - 1) do
    Inc(Result, WrappedLineRows(AGetLine(I), ATextW));
  if ALineIdx < ALineCount then
    Inc(Result, WrappedChunkOf(AGetLine(ALineIdx), ACharOffset, ATextW));
end;

procedure EditorPosAndLinesText(AReady, ALoading, AHexMode: Boolean;
  ACursorRow, ACursorCol, AHexBytesPerRow, AByteCount, ALineCount: Integer;
  const AError: string; out APosText, ALinesText: string);
begin
  APosText := '';
  ALinesText := '';
  if AReady then
  begin
    if AHexMode then
    begin
      APosText := Format('%.8x', [ACursorRow * AHexBytesPerRow + ACursorCol]);
      ALinesText := Format('%d bytes', [AByteCount]);
    end
    else
    begin
      APosText := Format('%d:%d', [ACursorRow + 1, ACursorCol + 1]);
      ALinesText := Format('%d lines', [ALineCount]);
    end;
  end
  else if ALoading then
    APosText := 'loading...'
  else if AError <> '' then
  begin
    APosText := 'error';
    ALinesText := AError;
  end;
end;

function EditorCaretDrawCol(ACursorCol, AChunkStart1, AChunkEnd1, ADisplayLen,
  ATextW: Integer; ALastChunk: Boolean; out ADrawCol: Integer): Boolean;
var
  Caret1: Integer;
begin
  Result := False;
  ADrawCol := 0;
  if (ATextW < 1) or (AChunkStart1 < 1) then
    Exit;
  if ACursorCol < 0 then
    ACursorCol := 0;
  if ACursorCol > ADisplayLen then
    ACursorCol := ADisplayLen;
  if ACursorCol >= ADisplayLen then
  begin
    if not ALastChunk then
      Exit;
    ADrawCol := ADisplayLen - (AChunkStart1 - 1);
  end
  else
  begin
    Caret1 := ACursorCol + 1;
    if (Caret1 < AChunkStart1) or (Caret1 > AChunkEnd1) then
      Exit;
    ADrawCol := Caret1 - AChunkStart1;
  end;
  if (ADrawCol < 0) or (ADrawCol >= ATextW) then
    Exit;
  Result := True;
end;

function EditorStatusFlag(AHexMode, AViewOnly, AWordWrap, AReadOnly,
  ASaving: Boolean; const ADocStatus: string): string;
begin
  if AHexMode then
    Result := 'Hex'
  else if AViewOnly then
  begin
    if AWordWrap then
      Result := 'View [Wrap]'
    else
      Result := 'View';
  end
  else if AReadOnly then
    Result := 'RO'
  else if ASaving then
    Result := 'Saving...'
  else
    Result := ADocStatus;
  if AWordWrap and not AHexMode and not AViewOnly then
    Result := Trim(Result + ' [Wrap]');
end;

end.

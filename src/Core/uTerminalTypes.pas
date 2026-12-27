unit uTerminalTypes;

interface

uses
  System.Types, System.UITypes, uCharWidth;

type
  TCharCellAttribute = (ccaBold, ccaItalic, ccaUnderline, ccaBlink, ccaReverse,
    ccaInsertCaret, ccaStrike,
    // A wide (two-cell) character sits in the first cell; the second cell is
    // its filler (a blank that the renderer skips).
    ccaWide, ccaWideTail,
    // Set on the last cell of a row whose text goes on in the next row
    // (auto-wrap). Overwriting or erasing that cell drops it.
    ccaWrapped);
  TCharCellAttributes = set of TCharCellAttribute;

  /// <summary>Sides of a cell that carry a thin line along the cell's outer edge.</summary>
  TCellEdge = (ceLeft, ceRight, ceTop, ceBottom);
  TCellEdges = set of TCellEdge;
  /// <summary>How much of the cell height its left and right edge lines cover: all
  /// of it, or only the half that meets a horizontal frame character on the
  /// middle line of the cell (the upper half in a bottom frame row, the lower
  /// half in a top one).</summary>
  TCellEdgeSpan = (esFull, esUpper, esLower);

  TCharCell = record
    FgColor: TAlphaColor;
    BgColor: TAlphaColor;
    /// <summary>Shell icon cache id (0 = none). Drawn by TTerminalRenderer.</summary>
    IconId: Integer;
    EdgeColor: TAlphaColor;
    CharValue: Char;
    Attributes: TCharCellAttributes;
    /// <summary>Lines drawn along the edges of the cell, over its text, by hosts that
    /// paint pixels (the others ignore them). Empty for a cell that has none.</summary>
    Edges: TCellEdges;
    /// <summary>Thickness of the edge lines in underline widths (1 = as thick as an
    /// underline), or 0 for as thick as the host draws box-drawing lines, so the
    /// edges join frame characters; meaningful only while Edges is not empty.</summary>
    EdgeThick: Byte;
    EdgeSpan: TCellEdgeSpan;
    class function Make(const AChar: Char; AFg, ABg: TAlphaColor;
      AAttributes: TCharCellAttributes = []): TCharCell; static;
  end;

  TCellEdgeRectBuf = array[0..3] of TRect;

  TTerminalRow = TArray<TCharCell>;
  TTerminalGrid = TArray<TTerminalRow>;

const
  // Box-drawing glyphs (rendered as vector strokes by the terminal renderer,
  // see TTerminalRenderer.DrawBoxGlyph). #$XXXX is a WideChar constant.
  chBoxH  = #$2500; // ─
  chBoxV  = #$2502; // │
  chBoxTL = #$250C; // ┌
  chBoxTR = #$2510; // ┐
  chBoxBL = #$2514; // └
  chBoxBR = #$2518; // ┘
  chBoxVR = #$251C; // ├
  chBoxVL = #$2524; // ┤
  chBoxHD = #$252C; // ┬
  chBoxHU = #$2534; // ┴
  chBoxX  = #$253C; // ┼

  chDblH  = #$2550; // ═
  chDblV  = #$2551; // ║
  chDblTL = #$2554; // ╔
  chDblTR = #$2557; // ╗
  chDblBL = #$255A; // ╚
  chDblBR = #$255D; // ╝
  chDblVR = #$2560; // ╠
  chDblVL = #$2563; // ╣
  chDblHD = #$2566; // ╦
  chDblHU = #$2569; // ╩
  chDblX  = #$256C; // ╬
  // Mixed: double vertical + single horizontal (T-junction into ─)
  chDblVSingleHR = #$255F; // ╟
  chDblVSingleHL = #$2562; // ╢
  // Double horizontal + single vertical down (T-junction of a divider into ═)
  chDblHSingleHD = #$2564; // ╤

  chShadeLight = #$2591; // ░
  chBlock      = #$2588; // █
  chLowerHalf  = #$2584; // ▄  (button shadow, right of face)
  chUpperHalf  = #$2580; // ▀  (button shadow, below face)

  /// Insert-caret bar on dark cells. White on dark body sits on light glyphs.
  cInsertCaretCyan = TAlphaColor($FF3CE0E0);

procedure AllocTerminalGrid(var AGrid: TTerminalGrid; ACols, ARows: Integer);
procedure ClearTerminalGrid(var AGrid: TTerminalGrid; AFg, ABg: TAlphaColor;
  AFillChar: Char = ' ');
procedure PutTerminalText(var AGrid: TTerminalGrid; AX, AY: Integer;
  const AText: string; AFg, ABg: TAlphaColor;
  AAttributes: TCharCellAttributes = []);

// Element-level helpers that accept a `const` grid: dynamic arrays are
// references, so cell assignment is allowed while the array itself stays fixed.
// These are used by IThemeRenderer implementations and TTerminalWindow.
/// <summary>Writes one character. A wide character also fills the cell to its
/// right with a filler; overwriting either half of an existing wide character
/// blanks the other half. A wide character in the last column becomes a blank.</summary>
procedure DrawGridChar(const AGrid: TTerminalGrid; AX, AY: Integer;
  const ACh: Char; AFg, ABg: TAlphaColor; AAttr: TCharCellAttributes = []);
/// <summary>Place a shell-icon cell (fallback glyph if renderer has no bitmap).</summary>
procedure DrawGridIcon(const AGrid: TTerminalGrid; AX, AY, AIconId: Integer;
  const AFallback: Char; AFg, ABg: TAlphaColor);
procedure FillGridRect(const AGrid: TTerminalGrid;
  ALeft, ATop, ARight, ABottom: Integer; const ACh: Char; AFg, ABg: TAlphaColor);
procedure PutGridText(const AGrid: TTerminalGrid; AX, AY: Integer;
  const AText: string; AFg, ABg: TAlphaColor; AAttr: TCharCellAttributes = []);
/// <summary>Like PutGridText, but stops at AMaxX (inclusive) instead of writing
/// past it -- for fixed-width widgets (e.g. a button box) whose caption may
/// run longer than the box in a locale other than the one the box was sized
/// for, so the overflow can't bleed into whatever sits to the right of it.</summary>
procedure PutGridTextClipped(const AGrid: TTerminalGrid; AX, AY, AMaxX: Integer;
  const AText: string; AFg, ABg: TAlphaColor; AAttr: TCharCellAttributes = []);
var
  /// <summary>Draw the insert caret as a bar along the bottom of its cell, as
  /// in Far, instead of a thin vertical bar at the cell's left edge.</summary>
  GCaretUnderline: Boolean = False;
  /// <summary>The user's choice (Options > Display): thin outline lines for the lists of
  /// dropdown fields instead of frame cells. Off restores the framed look.</summary>
  GEdgeBorders: Boolean = True;
  /// <summary>Set by a renderer that paints TCharCell.Edges; a text-mode host leaves
  /// it off, so the callers keep drawing frame characters there.</summary>
  GEdgeBordersDrawn: Boolean = False;

/// <summary>True when a window should outline itself with cell edges: the user wants
/// it and the host can draw them.</summary>
function EdgeBordersActive: Boolean;
/// <summary>Adds edge lines to a cell of the grid (outside the grid: nothing). The
/// lines belong to the cell until a later draw into it replaces the cell.</summary>
procedure AddGridEdges(const AGrid: TTerminalGrid; AX, AY: Integer; AEdges: TCellEdges;
  AColor: TAlphaColor; AThick: Byte = 1; ASpan: TCellEdgeSpan = esFull);
/// <summary>The horizontal line character that continues a frame corner: a double
/// line for the double-line corners, a single one otherwise.</summary>
function FrameLineChar(ACorner: Char): Char;
/// <summary>The rectangles of the edge lines of a cell occupying [ALeft, ARight) x
/// [ATop, ABottom) pixels, each AThickPx thick and kept inside the cell; ASpan
/// shortens the left and right lines to the half that meets the horizontal line
/// of a frame character centred on AMidPx (the middle of the cell when negative).</summary>
function CellEdgeRects(AEdges: TCellEdges; ALeft, ATop, ARight, ABottom,
  AThickPx: Integer; ASpan: TCellEdgeSpan = esFull; AMidPx: Integer = -1): TArray<TRect>;
/// <summary>Stack-allocated variant of CellEdgeRects: fills ARects[0..Result-1]
/// without heap allocation.</summary>
function FillCellEdgeRects(AEdges: TCellEdges; ALeft, ATop, ARight, ABottom,
  AThickPx: Integer; out ARects: TCellEdgeRectBuf; ASpan: TCellEdgeSpan = esFull;
  AMidPx: Integer = -1): Integer;

/// <summary>Mark a cell for an insert caret (drawn after glyphs): a 2-px bar at
/// its left edge, or a bottom bar when GCaretUnderline is on.</summary>
procedure MarkGridInsertCaret(const AGrid: TTerminalGrid; AX, AY: Integer);
/// <summary>Bar color that stays visible on ACellBg (cyan on dark, black on light).</summary>
function InsertCaretColor(ACellBg: TAlphaColor): TAlphaColor;
function SameCharCell(const C1, C2: TCharCell): Boolean; inline;

implementation

function SameCharCell(const C1, C2: TCharCell): Boolean;
begin
  Result := (C1.CharValue = C2.CharValue) and
            (C1.FgColor = C2.FgColor) and
            (C1.BgColor = C2.BgColor) and
            (C1.Attributes = C2.Attributes) and
            (C1.IconId = C2.IconId) and
            (C1.Edges = C2.Edges) and
            ((C1.Edges = []) or
             ((C1.EdgeColor = C2.EdgeColor) and (C1.EdgeThick = C2.EdgeThick) and
              (C1.EdgeSpan = C2.EdgeSpan)));
end;

function EdgeBordersActive: Boolean;
begin
  Result := GEdgeBorders and GEdgeBordersDrawn;
end;

procedure AddGridEdges(const AGrid: TTerminalGrid; AX, AY: Integer; AEdges: TCellEdges;
  AColor: TAlphaColor; AThick: Byte; ASpan: TCellEdgeSpan);
begin
  if (AY < 0) or (AY > High(AGrid)) or (AX < 0) or (AX > High(AGrid[AY])) then
    Exit;
  AGrid[AY][AX].Edges := AGrid[AY][AX].Edges + AEdges;
  AGrid[AY][AX].EdgeColor := AColor;
  AGrid[AY][AX].EdgeThick := AThick;
  AGrid[AY][AX].EdgeSpan := ASpan;
end;

function FrameLineChar(ACorner: Char): Char;
begin
  case ACorner of
    #$2554, #$2557, #$255A, #$255D, #$2552, #$2555, #$2558, #$255B:
      Result := #$2550;
  else
    Result := #$2500;
  end;
end;

function FillCellEdgeRects(AEdges: TCellEdges; ALeft, ATop, ARight, ABottom,
  AThickPx: Integer; out ARects: TCellEdgeRectBuf; ASpan: TCellEdgeSpan;
  AMidPx: Integer): Integer;
var
  T, SideTop, SideBottom, Mid: Integer;
begin
  Result := 0;
  if (AEdges = []) or (ARight <= ALeft) or (ABottom <= ATop) then
    Exit;
  T := AThickPx;
  if T < 1 then
    T := 1;
  if T > ARight - ALeft then
    T := ARight - ALeft;
  if T > ABottom - ATop then
    T := ABottom - ATop;
  SideTop := ATop;
  SideBottom := ABottom;
  Mid := AMidPx;
  if Mid < 0 then
    Mid := (ATop + ABottom) div 2;
  case ASpan of
    esUpper: SideBottom := Mid - T div 2 + T;
    esLower: SideTop := Mid - T div 2;
  end;
  if ceLeft in AEdges then
  begin
    ARects[Result] := TRect.Create(ALeft, SideTop, ALeft + T, SideBottom);
    Inc(Result);
  end;
  if ceRight in AEdges then
  begin
    ARects[Result] := TRect.Create(ARight - T, SideTop, ARight, SideBottom);
    Inc(Result);
  end;
  if ceTop in AEdges then
  begin
    ARects[Result] := TRect.Create(ALeft, ATop, ARight, ATop + T);
    Inc(Result);
  end;
  if ceBottom in AEdges then
  begin
    ARects[Result] := TRect.Create(ALeft, ABottom - T, ARight, ABottom);
    Inc(Result);
  end;
end;

function CellEdgeRects(AEdges: TCellEdges; ALeft, ATop, ARight, ABottom,
  AThickPx: Integer; ASpan: TCellEdgeSpan; AMidPx: Integer): TArray<TRect>;
var
  Buf: TCellEdgeRectBuf;
  Count, I: Integer;
begin
  Count := FillCellEdgeRects(AEdges, ALeft, ATop, ARight, ABottom, AThickPx,
    Buf, ASpan, AMidPx);
  SetLength(Result, Count);
  for I := 0 to Count - 1 do
    Result[I] := Buf[I];
end;

class function TCharCell.Make(const AChar: Char; AFg, ABg: TAlphaColor;
  AAttributes: TCharCellAttributes): TCharCell;
begin
  Result.CharValue := AChar;
  Result.FgColor := AFg;
  Result.BgColor := ABg;
  Result.Attributes := AAttributes;
  Result.IconId := 0;
  Result.Edges := [];
  Result.EdgeThick := 0;
  Result.EdgeSpan := esFull;
  Result.EdgeColor := 0;
end;

procedure AllocTerminalGrid(var AGrid: TTerminalGrid; ACols, ARows: Integer);
var
  Y: Integer;
begin
  if ACols < 1 then
    ACols := 1;
  if ARows < 1 then
    ARows := 1;
  SetLength(AGrid, ARows);
  for Y := 0 to ARows - 1 do
    SetLength(AGrid[Y], ACols);
end;

procedure ClearTerminalGrid(var AGrid: TTerminalGrid; AFg, ABg: TAlphaColor;
  AFillChar: Char);
var
  X, Y, Cols: Integer;
  BlankCell: TCharCell;
begin
  BlankCell := TCharCell.Make(AFillChar, AFg, ABg);
  for Y := 0 to High(AGrid) do
  begin
    Cols := Length(AGrid[Y]);
    if Cols > 0 then
    begin
      AGrid[Y][0] := BlankCell;
      for X := 1 to Cols - 1 do
        AGrid[Y][X] := BlankCell;
    end;
  end;
end;

procedure DrawGridCharWithWidth(const AGrid: TTerminalGrid; AX, AY: Integer;
  const ACh: Char; AWidth: Integer; AFg, ABg: TAlphaColor;
  AAttr: TCharCellAttributes); inline;
var
  OldAttr: TCharCellAttributes;
begin
  if (AY < 0) or (AY > High(AGrid)) then
    Exit;
  if (AX < 0) or (AX > High(AGrid[AY])) then
    Exit;
  OldAttr := AGrid[AY][AX].Attributes;
  if (ccaWide in OldAttr) and (AX < High(AGrid[AY])) then
    AGrid[AY][AX + 1] := TCharCell.Make(' ', AGrid[AY][AX + 1].FgColor,
      AGrid[AY][AX + 1].BgColor)
  else if (ccaWideTail in OldAttr) and (AX > 0) then
    AGrid[AY][AX - 1] := TCharCell.Make(' ', AGrid[AY][AX - 1].FgColor,
      AGrid[AY][AX - 1].BgColor);
  AAttr := AAttr - [ccaWide, ccaWideTail];
  if AWidth = 2 then
  begin
    if AX < High(AGrid[AY]) then
    begin
      // The right half may itself be half of another wide character.
      if ccaWide in AGrid[AY][AX + 1].Attributes then
      begin
        if AX + 2 <= High(AGrid[AY]) then
          AGrid[AY][AX + 2] := TCharCell.Make(' ', AGrid[AY][AX + 2].FgColor,
            AGrid[AY][AX + 2].BgColor);
      end;
      AGrid[AY][AX] := TCharCell.Make(ACh, AFg, ABg, AAttr + [ccaWide]);
      AGrid[AY][AX + 1] := TCharCell.Make(' ', AFg, ABg, AAttr + [ccaWideTail]);
    end
    else
      AGrid[AY][AX] := TCharCell.Make(' ', AFg, ABg, AAttr);
    Exit;
  end;
  AGrid[AY][AX] := TCharCell.Make(ACh, AFg, ABg, AAttr);
end;

procedure PutTerminalText(var AGrid: TTerminalGrid; AX, AY: Integer;
  const AText: string; AFg, ABg: TAlphaColor;
  AAttributes: TCharCellAttributes);
var
  I, X, W, Rows: Integer;
begin
  Rows := Length(AGrid);
  if (Rows = 0) or (AY < 0) or (AY >= Rows) then
    Exit;
  X := AX;
  for I := 1 to Length(AText) do
  begin
    W := CharDisplayWidth(AText[I]);
    DrawGridCharWithWidth(AGrid, X, AY, AText[I], W, AFg, ABg, AAttributes);
    Inc(X, W);
  end;
end;

procedure DrawGridChar(const AGrid: TTerminalGrid; AX, AY: Integer;
  const ACh: Char; AFg, ABg: TAlphaColor; AAttr: TCharCellAttributes);
begin
  DrawGridCharWithWidth(AGrid, AX, AY, ACh, CharDisplayWidth(ACh), AFg, ABg, AAttr);
end;

procedure DrawGridIcon(const AGrid: TTerminalGrid; AX, AY, AIconId: Integer;
  const AFallback: Char; AFg, ABg: TAlphaColor);
var
  Cell: TCharCell;
begin
  if (AY < 0) or (AY > High(AGrid)) then
    Exit;
  if (AX < 0) or (AX > High(AGrid[AY])) then
    Exit;
  Cell := TCharCell.Make(AFallback, AFg, ABg);
  Cell.IconId := AIconId;
  AGrid[AY][AX] := Cell;
end;

procedure FillGridRect(const AGrid: TTerminalGrid;
  ALeft, ATop, ARight, ABottom: Integer; const ACh: Char; AFg, ABg: TAlphaColor);
var
  X, Y, W: Integer;
begin
  W := CharDisplayWidth(ACh);
  for Y := ATop to ABottom do
    for X := ALeft to ARight do
      DrawGridCharWithWidth(AGrid, X, Y, ACh, W, AFg, ABg, []);
end;

procedure PutGridText(const AGrid: TTerminalGrid; AX, AY: Integer;
  const AText: string; AFg, ABg: TAlphaColor; AAttr: TCharCellAttributes);
var
  I, X, W: Integer;
begin
  X := AX;
  for I := 1 to Length(AText) do
  begin
    W := CharDisplayWidth(AText[I]);
    DrawGridCharWithWidth(AGrid, X, AY, AText[I], W, AFg, ABg, AAttr);
    Inc(X, W);
  end;
end;

procedure PutGridTextClipped(const AGrid: TTerminalGrid; AX, AY, AMaxX: Integer;
  const AText: string; AFg, ABg: TAlphaColor; AAttr: TCharCellAttributes);
var
  I, X, W: Integer;
begin
  X := AX;
  for I := 1 to Length(AText) do
  begin
    W := CharDisplayWidth(AText[I]);
    if X + W - 1 > AMaxX then
      Break;
    DrawGridCharWithWidth(AGrid, X, AY, AText[I], W, AFg, ABg, AAttr);
    Inc(X, W);
  end;
end;

procedure MarkGridInsertCaret(const AGrid: TTerminalGrid; AX, AY: Integer);
begin
  if (AY < 0) or (AY > High(AGrid)) then
    Exit;
  if (AX < 0) or (AX > High(AGrid[AY])) then
    Exit;
  Include(AGrid[AY][AX].Attributes, ccaInsertCaret);
end;

function InsertCaretColor(ACellBg: TAlphaColor): TAlphaColor;
var
  Rec: TAlphaColorRec;
  Lum: Integer;
begin
  Rec.Color := ACellBg;
  Lum := (Integer(Rec.R) * 299 + Integer(Rec.G) * 587 + Integer(Rec.B) * 114) div 1000;
  if Lum < 140 then
    Result := cInsertCaretCyan
  else
    Result := TAlphaColors.Black;
end;

end.

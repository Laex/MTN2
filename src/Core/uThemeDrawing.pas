unit uThemeDrawing;

{ Concrete Host-side drawing helpers shared across dialogs/overlays/windows:
  FAR-style warning frame, drop shadows, backdrop dimming, and the frame
  close-hit test. Not part of IThemeRenderer - themes decide colors, this
  unit paints fixed FAR/NDN chrome that every theme shares. See uThemeTypes
  for the type/interface contracts these operate on. }

interface

uses
  System.SysUtils, System.UITypes, System.Math,
  uTerminalTypes, uThemeTypes, uDisplaySettings, uCharWidth;

var
  /// <summary>Display dialog "Shadows"; persisted in session.json
  /// (shadowStyle). Read by DrawDialogShadow, DrawButtonShadow and
  /// DimGridExcept, so every dialog, button, toast and modal backdrop
  /// follows it.</summary>
  GShadowStyle: TShadowStyle = ssClassic;
  /// <summary>Display dialog "Marked files"; persisted in session.json
  /// (markedRows). Read by ResolvePanelRowColors.</summary>
  GMarkedRowStyle: TMarkedRowStyle = mrsText;
  /// <summary>Display dialog "cursor in the passive panel"; persisted in
  /// session.json (passiveCursor). Off: the cursor row of the panel that does
  /// not have the focus is drawn as an ordinary row.</summary>
  GShowPassiveCursor: Boolean = True;
  /// <summary>Display dialog "column separators"; persisted in session.json
  /// (columnSeparators). On: vertical rules between the columns of the Full
  /// and custom panel modes (the Brief mode always has them).</summary>
  GColumnSeparators: Boolean = False;
  /// <summary>How much the modal backdrop darkens the scene, in percent. The
  /// host sets it for its renderer: smooth glyph edges read well under a
  /// stronger dim than blocky ones.</summary>
  GModalDimPercent: Byte = 72;
  /// <summary>Darkness of a drop shadow strip (0..255) in the classic style;
  /// the host sets it for its renderer.</summary>
  GShadowCover: Byte = 200;
  /// <summary>Gives the text of the "Graphics engine" line of the About
  /// dialog; set by the host. Not set: the line is left out of the text.</summary>
  GGraphicsEngineLabel: TFunc<string> = nil;

/// <summary>IThemeRenderer.ResolveFileRowColors, with a marked row away
/// from the cursor taking the theme's band under mrsBand.</summary>
procedure ResolvePanelRowColors(const ATheme: IThemeRenderer;
  AIsDirectory, AIsParent, AIsHidden: Boolean; const AFileType: string;
  ASelected, ACursor, ASideActive: Boolean; AStyle: TMarkedRowStyle;
  out AFg, ABg: TAlphaColor);

/// <summary>How much black a shadow mixes in under AStyle (0 = none).</summary>
function ShadowCoverFor(AStyle: TShadowStyle): Byte;
/// <summary>Modal backdrop strength ACover under AStyle: halved for soft
/// shadows, 0 for none.</summary>
function DimCoverFor(AStyle: TShadowStyle; ACover: Byte): Byte;

/// <summary>
/// FAR Warning dialog chrome: red body, white double frame, cyan title bar.
/// </summary>
procedure DrawWarningDialogFrame(const AGrid: TTerminalGrid; const ABounds: TRectI;
  const ATitle: string);
/// <summary>
/// FAR/NDN-style dialog drop shadow (1 cell right + below). Darkens cells
/// already painted under the dialog - does not clear them to blank spaces.
/// </summary>
procedure DrawDialogShadow(const AGrid: TTerminalGrid; const ABounds: TRectI);
/// <summary>
/// Dim everything except AExcept (modal backdrop). Call before painting the
/// dialog frame so chrome stays crisp on top of a darkened scene.
/// </summary>
procedure DimGridExcept(const AGrid: TTerminalGrid; const AExcept: TRectI;
  ACover: Byte = 96);
/// <summary>
/// Button drop shadow: black ▄ to the right of the face, black ▀ below
/// (FAR/NDN half-block cast). Host paints this after button faces.
/// </summary>
procedure DrawButtonShadow(const AGrid: TTerminalGrid; const ABounds: TRectI);

/// <summary>
/// True if (AX,AY) hits the frame close mark '[x]' drawn by DrawWindowFrame
/// (top row, three cells ending just before the top-right corner).
/// </summary>
function WindowFrameCloseHit(const ABounds: TRectI; AX, AY: Integer): Boolean;

const
  /// <summary>Cells of the '[?]' help mark in a dialog's top frame row.</summary>
  cHelpMarkW = 3;
  /// <summary>Distance of its first cell from the right corner: '[x]' takes the
  /// three cells before the corner and the help mark sits right against it.</summary>
  cHelpMarkOffset = 6;

/// <summary>
/// True if (AX,AY) hits the '[?]' help mark of a dialog frame: top row, three
/// cells directly left of the '[x]' close mark.
/// </summary>
function DialogHelpMarkHit(const ABounds: TRectI; AX, AY: Integer): Boolean;

/// <summary>Blends AColor toward black; ACover = how much black to mix in
/// (0 = unchanged, 255 = pure black).</summary>
function BlendTowardBlack(AColor: TAlphaColor; ACover: Byte): TAlphaColor;
/// <summary>Mixes AColor 22% into ABase: a pale tint that keeps text drawn on
/// top readable (the used-space bars of the drive list and the panel footer).</summary>
function PaleTint(AColor, ABase: TAlphaColor): TAlphaColor;
/// <summary>Moves each channel toward ATint, preserving the base alpha.</summary>
function BlendRowColor(ABase, ATint: TAlphaColor; APercent: Integer): TAlphaColor;
/// <summary>Mixes AColor into ABase, APercent (0..100) of it.</summary>
function MixTint(AColor, ABase: TAlphaColor; APercent: Integer): TAlphaColor;
/// <summary>Pick a glyph foreground that stays readable on ABg. Uses
/// APreferred when its luma is far enough from the background (window/dialog
/// close accent, tab close), otherwise AFallback (usually the tab's own text
/// colour), otherwise white or black.</summary>
function ContrastingGlyphFg(ABg, APreferred, AFallback: TAlphaColor): TAlphaColor;

type
  TScrollBarHit = (sbhOutside, sbhIdle, sbhUp, sbhDown, sbhPageUp, sbhPageDown, sbhThumb);

function ScrollBarThumbOffset(ASpan, APosition, AMax: Integer): Integer;
function HitVerticalScrollBar(const ABar: TRectI; ACol, ARow, AOffset,
  AMaxOffset: Integer): TScrollBarHit;
function ScrollOffsetAfterBarClick(AHit: TScrollBarHit; AOffset, APageSize,
  AMaxOffset: Integer): Integer;
function ScrollOffsetFromBarRow(const ABar: TRectI; ARow, AStartRow, AStartOffset,
  AMaxOffset: Integer): Integer;

/// <summary>
/// Vertical "dialog-style" scrollbar: black ▲/▼ arrows, track and thumb on
/// a fixed white/black/cyan palette (not theme-dependent) - every plain
/// declarative dialog list (TDialogHost.DrawListScrollBar) and the
/// ADialogStyle overlays in uDualPanelDrawUtils.DrawPanelScrollBar (Change
/// Drive / Sort / Column popups) share this exact chrome.
/// </summary>
procedure DrawDialogScrollBar(const AGrid: TTerminalGrid; AX, ATop, ABottom, APos,
  ACount, AViewH: Integer);

implementation

function ScrollBarThumbOffset(ASpan, APosition, AMax: Integer): Integer;
var
  Travel: Integer;
begin
  Travel := ASpan - 3;
  if (Travel <= 0) or (AMax <= 0) then
    Exit(1);
  Result := 1 + Round(Int64(EnsureRange(APosition, 0, AMax)) * Travel / AMax);
end;

function HitVerticalScrollBar(const ABar: TRectI; ACol, ARow, AOffset,
  AMaxOffset: Integer): TScrollBarHit;
var
  ThumbRow: Integer;
begin
  if (ABar.Height < 2) or not ABar.Contains(ACol, ARow) then
    Exit(sbhOutside);
  if AMaxOffset <= 0 then
    Exit(sbhIdle);
  if ARow = ABar.Top then
    Exit(sbhUp);
  if ARow = ABar.Bottom then
    Exit(sbhDown);
  ThumbRow := ABar.Top + ScrollBarThumbOffset(ABar.Height, AOffset, AMaxOffset);
  if ARow < ThumbRow then
    Exit(sbhPageUp);
  if ARow > ThumbRow then
    Exit(sbhPageDown);
  if ABar.Height > 3 then
    Exit(sbhThumb);
  Result := sbhIdle;
end;

function ScrollOffsetAfterBarClick(AHit: TScrollBarHit; AOffset, APageSize,
  AMaxOffset: Integer): Integer;
begin
  Result := EnsureRange(AOffset, 0, AMaxOffset);
  case AHit of
    sbhUp: Result := Max(Result - 1, 0);
    sbhDown: Inc(Result, Min(1, AMaxOffset - Result));
    sbhPageUp: Result := Max(Result - APageSize, 0);
    sbhPageDown: Inc(Result, Min(APageSize, AMaxOffset - Result));
  end;
end;

function ScrollOffsetFromBarRow(const ABar: TRectI; ARow, AStartRow, AStartOffset,
  AMaxOffset: Integer): Integer;
var
  Travel, RowOffset: Integer;
begin
  Travel := ABar.Height - 3;
  // Several offsets can paint the thumb on the same cell.
  if (Travel <= 0) or (ARow = AStartRow) then
    Exit(EnsureRange(AStartOffset, 0, AMaxOffset));
  RowOffset := EnsureRange(ARow, ABar.Top + 1, ABar.Bottom - 1) - ABar.Top - 1;
  Result := Round(Int64(RowOffset) * AMaxOffset / Travel);
end;

procedure DrawWarningDialogFrame(const AGrid: TTerminalGrid; const ABounds: TRectI;
  const ATitle: string);
var
  X, Y, W: Integer;
  Cap: string;
  StartX, BtnX: Integer;
const
  cWarnFg     = TAlphaColor($FFFFFFFF);
  cWarnBg     = TAlphaColor($FFAA0000);
  cWarnBorder = TAlphaColor($FFFFFFFF);
  cTitleFg    = TAlphaColor($FF000000);
  cTitleBg    = TAlphaColor($FF00AAAA);
  cCloseHot   = TAlphaColor($FFFF55FF);
begin
  W := ABounds.Width;
  if (W < 2) or (ABounds.Height < 2) then
    Exit;
  FillGridRect(AGrid, ABounds.Left + 1, ABounds.Top + 1,
    ABounds.Right - 1, ABounds.Bottom - 1, ' ', cWarnFg, cWarnBg);
  DrawGridChar(AGrid, ABounds.Left,  ABounds.Top,    chDblTL, cWarnBorder, cWarnBg);
  DrawGridChar(AGrid, ABounds.Right, ABounds.Top,    chDblTR, cWarnBorder, cWarnBg);
  DrawGridChar(AGrid, ABounds.Left,  ABounds.Bottom, chDblBL, cWarnBorder, cWarnBg);
  DrawGridChar(AGrid, ABounds.Right, ABounds.Bottom, chDblBR, cWarnBorder, cWarnBg);
  for X := ABounds.Left + 1 to ABounds.Right - 1 do
  begin
    DrawGridChar(AGrid, X, ABounds.Top,    chDblH, cWarnBorder, cWarnBg);
    DrawGridChar(AGrid, X, ABounds.Bottom, chDblH, cWarnBorder, cWarnBg);
  end;
  for Y := ABounds.Top + 1 to ABounds.Bottom - 1 do
  begin
    DrawGridChar(AGrid, ABounds.Left,  Y, chDblV, cWarnBorder, cWarnBg);
    DrawGridChar(AGrid, ABounds.Right, Y, chDblV, cWarnBorder, cWarnBg);
  end;
  BtnX := ABounds.Right - 3;
  if BtnX > ABounds.Left + 2 then
  begin
    PutGridText(AGrid, BtnX, ABounds.Top, '[x]', cWarnBorder, cWarnBg);
    DrawGridChar(AGrid, BtnX + 1, ABounds.Top, 'x', cCloseHot, cWarnBg);
  end;
  if ATitle <> '' then
  begin
    Cap := ' ' + ATitle + ' ';
    if TextDisplayWidth(Cap) > W - 5 then
      Cap := Copy(Cap, 1, Max(TextFitChars(Cap, W - 5), 1));
    StartX := ABounds.Left + (W - TextDisplayWidth(Cap)) div 2;
    if StartX < ABounds.Left + 1 then
      StartX := ABounds.Left + 1;
    PutGridText(AGrid, StartX, ABounds.Top, Cap, cTitleFg, cTitleBg);
  end;
end;

function BlendTowardBlack(AColor: TAlphaColor; ACover: Byte): TAlphaColor;
var
  Src: TAlphaColorRec absolute AColor;
  Dst: TAlphaColorRec absolute Result;
  Keep: Integer;
begin
  // ACover = how much black to mix in (0 = unchanged, 255 = pure black).
  Keep := 255 - Integer(ACover);
  Dst.A := Src.A;
  Dst.R := Byte((Integer(Src.R) * Keep) div 255);
  Dst.G := Byte((Integer(Src.G) * Keep) div 255);
  Dst.B := Byte((Integer(Src.B) * Keep) div 255);
end;

function BlendRowColor(ABase, ATint: TAlphaColor; APercent: Integer): TAlphaColor;
var
  B, F, R: TAlphaColorRec;
begin
  B := TAlphaColorRec(ABase);
  F := TAlphaColorRec(ATint);
  R := B;
  R.R := B.R + (Integer(F.R) - Integer(B.R)) * APercent div 100;
  R.G := B.G + (Integer(F.G) - Integer(B.G)) * APercent div 100;
  R.B := B.B + (Integer(F.B) - Integer(B.B)) * APercent div 100;
  Result := R.Color;
end;

function MixTint(AColor, ABase: TAlphaColor; APercent: Integer): TAlphaColor;
var
  Shift: Integer;
  Ch: Cardinal;
begin
  Result := $FF000000;
  for Shift := 0 to 2 do
  begin
    Ch := (((ABase shr (Shift * 8)) and $FF) * Cardinal(100 - APercent) +
      ((AColor shr (Shift * 8)) and $FF) * Cardinal(APercent)) div 100;
    Result := Result or (Ch shl (Shift * 8));
  end;
end;

function PaleTint(AColor, ABase: TAlphaColor): TAlphaColor;
begin
  Result := MixTint(AColor, ABase, 22);
end;

function GlyphLuma(AColor: TAlphaColor): Integer;
var
  C: TAlphaColorRec absolute AColor;
begin
  Result := (299 * Integer(C.R) + 587 * Integer(C.G) + 114 * Integer(C.B)) div 1000;
end;

function ContrastingGlyphFg(ABg, APreferred, AFallback: TAlphaColor): TAlphaColor;
const
  cMinDelta = 80;
  cWhite = TAlphaColor($FFFFFFFF);
  cBlack = TAlphaColor($FF000000);
var
  BgL: Integer;

  function Delta(AFg: TAlphaColor): Integer;
  var
    D: Integer;
  begin
    D := GlyphLuma(AFg) - BgL;
    if D < 0 then
      D := -D;
    Result := D;
  end;

begin
  BgL := GlyphLuma(ABg);
  if Delta(APreferred) >= cMinDelta then
    Exit(APreferred);
  if Delta(AFallback) >= cMinDelta then
    Exit(AFallback);
  if BgL < 140 then
    Result := cWhite
  else
    Result := cBlack;
end;

procedure DrawDialogScrollBar(const AGrid: TTerminalGrid; AX, ATop, ABottom, APos,
  ACount, AViewH: Integer);
var
  Span, ThumbAt, I: Integer;
  TrackFg, TrackBg, ThumbFg: TAlphaColor;
begin
  Span := ABottom - ATop + 1;
  if Span < 2 then
    Exit;
  TrackFg := TAlphaColor($FF000000);
  TrackBg := TAlphaColor($FFFFFFFF);
  ThumbFg := TAlphaColor($FF00AAAA);
  DrawGridChar(AGrid, AX, ATop, #$25B2, TrackFg, TrackBg); // ▲
  DrawGridChar(AGrid, AX, ABottom, #$25BC, TrackFg, TrackBg); // ▼
  for I := ATop + 1 to ABottom - 1 do
    DrawGridChar(AGrid, AX, I, chShadeLight, TrackFg, TrackBg);
  if Span >= 3 then
  begin
    ThumbAt := ATop + ScrollBarThumbOffset(Span, APos, ACount - AViewH);
    DrawGridChar(AGrid, AX, ThumbAt, chBlock, ThumbFg, TrackBg);
  end;
end;

const
  // "Soft": still reads as depth on light and dark palettes, without the
  // 1992 slab.
  cSoftShadowCover = 80;

procedure ResolvePanelRowColors(const ATheme: IThemeRenderer;
  AIsDirectory, AIsParent, AIsHidden: Boolean; const AFileType: string;
  ASelected, ACursor, ASideActive: Boolean; AStyle: TMarkedRowStyle;
  out AFg, ABg: TAlphaColor);
begin
  ACursor := ACursor and (ASideActive or GShowPassiveCursor);
  if ASelected and not ACursor and (AStyle = mrsBand) then
    ATheme.ResolveMarkedRowBand(AFg, ABg)
  else
    ATheme.ResolveFileRowColors(AIsDirectory, AIsParent, AIsHidden, AFileType,
      ASelected, ACursor, ASideActive, AFg, ABg);
end;

function ShadowCoverFor(AStyle: TShadowStyle): Byte;
begin
  case AStyle of
    ssSoft: Result := cSoftShadowCover;
    ssNone: Result := 0;
  else
    Result := GShadowCover;
  end;
end;

function DimCoverFor(AStyle: TShadowStyle; ACover: Byte): Byte;
begin
  case AStyle of
    ssSoft: Result := ACover div 2;
    ssNone: Result := 0;
  else
    Result := ACover;
  end;
end;

procedure DrawDialogShadow(const AGrid: TTerminalGrid; const ABounds: TRectI);
var
  X, Y: Integer;
  Cell: TCharCell;
  Cover: Byte;

  procedure ShadeCell(AX, AY: Integer);
  var
    Next: TCharCell;
  begin
    if (AY < 0) or (AY > High(AGrid)) then
      Exit;
    if (AX < 0) or (AX > High(AGrid[AY])) then
      Exit;
    Cell := AGrid[AY][AX];
    Next := TCharCell.Make(Cell.CharValue,
      BlendTowardBlack(Cell.FgColor, Cover),
      BlendTowardBlack(Cell.BgColor, Cover),
      Cell.Attributes);
    Next.IconId := Cell.IconId;
    Next.Edges := Cell.Edges;
    Next.EdgeThick := Cell.EdgeThick;
    Next.EdgeSpan := Cell.EdgeSpan;
    Next.EdgeColor := BlendTowardBlack(Cell.EdgeColor, Cover);
    AGrid[AY][AX] := Next;
  end;

begin
  Cover := ShadowCoverFor(GShadowStyle);
  if (Cover = 0) or (ABounds.Width < 2) or (ABounds.Height < 2) then
    Exit;
  // Right strip (starts one row below the top corner - classic FAR look).
  for Y := ABounds.Top + 1 to ABounds.Bottom + 1 do
    ShadeCell(ABounds.Right + 1, Y);
  // Bottom strip (Left+1 .. Right inclusive; corner already shaded above).
  for X := ABounds.Left + 1 to ABounds.Right do
    ShadeCell(X, ABounds.Bottom + 1);
end;

procedure DimGridExcept(const AGrid: TTerminalGrid; const AExcept: TRectI;
  ACover: Byte);
var
  X, Y: Integer;
  Cell, Next: TCharCell;
begin
  ACover := DimCoverFor(GShadowStyle, ACover);
  if ACover = 0 then
    Exit;
  for Y := 0 to High(AGrid) do
    for X := 0 to High(AGrid[Y]) do
    begin
      if AExcept.Contains(X, Y) then
        Continue;
      Cell := AGrid[Y][X];
      Next := TCharCell.Make(Cell.CharValue,
        BlendTowardBlack(Cell.FgColor, ACover),
        BlendTowardBlack(Cell.BgColor, ACover),
        Cell.Attributes);
      Next.IconId := Cell.IconId;
      Next.Edges := Cell.Edges;
      Next.EdgeThick := Cell.EdgeThick;
      Next.EdgeSpan := Cell.EdgeSpan;
      Next.EdgeColor := BlendTowardBlack(Cell.EdgeColor, ACover);
      AGrid[Y][X] := Next;
    end;
end;

procedure DrawButtonShadow(const AGrid: TTerminalGrid; const ABounds: TRectI);
var
  X, Y: Integer;
  Bg: TAlphaColor;
  Cover: Byte;

  function CellBg(AX, AY: Integer): TAlphaColor;
  begin
    if (AY >= 0) and (AY <= High(AGrid)) and
       (AX >= 0) and (AX <= High(AGrid[AY])) then
      Result := AGrid[AY][AX].BgColor
    else
      Result := TAlphaColor($FFFFFFFF);
  end;

begin
  Cover := ShadowCoverFor(GShadowStyle);
  if (Cover = 0) or (ABounds.Width < 1) or (ABounds.Height < 1) then
    Exit;
  // Half-block glyph (▄/▀), single darkened tone (GShadowCover, same one
  // DrawDialogShadow uses) - the glyph's own half of the cell is the shadow;
  // the other half keeps the panel color under it exactly as-is (not a
  // second, lighter darken pass), so there's one shadow edge, not two.
  // Right of face: ▄ (lower half block).
  for Y := ABounds.Top to ABounds.Bottom do
  begin
    Bg := CellBg(ABounds.Right + 1, Y);
    DrawGridChar(AGrid, ABounds.Right + 1, Y, chLowerHalf, BlendTowardBlack(Bg, Cover), Bg);
  end;
  // Below face: ▀ (upper half block), Left+1 .. Right+1 (corner included).
  for X := ABounds.Left + 1 to ABounds.Right + 1 do
  begin
    Bg := CellBg(X, ABounds.Bottom + 1);
    DrawGridChar(AGrid, X, ABounds.Bottom + 1, chUpperHalf, BlendTowardBlack(Bg, Cover), Bg);
  end;
end;

function WindowFrameCloseHit(const ABounds: TRectI; AX, AY: Integer): Boolean;
var
  BtnX: Integer;
const
  cCloseW = 3; // '[x]'
begin
  Result := False;
  if AY <> ABounds.Top then
    Exit;
  // Same placement as TDataTheme.DrawTitledFrame: BtnX := Right - 3.
  BtnX := ABounds.Right - cCloseW;
  if BtnX <= ABounds.Left + 2 then
    Exit; // no room - theme skips the mark
  Result := (AX >= BtnX) and (AX < BtnX + cCloseW);
end;

function DialogHelpMarkHit(const ABounds: TRectI; AX, AY: Integer): Boolean;
begin
  Result := (AY = ABounds.Top) and (AX >= ABounds.Right - cHelpMarkOffset) and
    (AX < ABounds.Right - cHelpMarkOffset + cHelpMarkW);
end;

end.

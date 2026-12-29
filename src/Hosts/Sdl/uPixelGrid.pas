unit uPixelGrid;

{ Draws a character grid into a memory bitmap of 32-bit pixels (blue, green,
  red, alpha in memory order). Only the cells that differ from the previous
  frame are painted, and the union of what changed is kept so a host can
  upload just that part. Glyphs come from an IGlyphSource; box-drawing and
  block characters are drawn as rectangles (uBoxGlyphs). The renderer knows
  nothing about windows: a graphical host copies Pixels to its window, a test
  reads them. }

interface

uses
  System.Types, System.SysUtils, System.UITypes, uTerminalTypes, uGlyphSource;

type
  /// <summary>The pixels (blue, green, red, alpha in memory order) of the icon
  /// a cell names by its IconId; False when there is none.</summary>
  TPixelIconSource = reference to function(AId: Integer; out AWidth, AHeight: Integer;
    out APixels: TBytes): Boolean;

  TPixelGridRenderer = class
  strict private
    FIcons: TPixelIconSource;
    FGlyphs: IGlyphSource;
    FCellW, FCellH: Integer;
    FCols, FRows: Integer;
    FWidth, FHeight: Integer;
    FPixels: TArray<Cardinal>;
    FPrev: TTerminalGrid;
    FDirty: TRect;
    FBlinkOn: Boolean;
    FBlinkWas: Boolean;
    FHasBlinkCells: Boolean;
    FForceAll: Boolean;
    procedure Reallocate(ACols, ARows: Integer);
    procedure MarkDirty(const ARect: TRect);
    procedure FillRect(const ARect: TRect; AColor: Cardinal);
    procedure BlendRect(const ARect: TRect; AColor: Cardinal; APercent: Integer);
    procedure DrawGlyph(const AGlyph: TGlyphBitmap; AOriginX, AOriginY: Integer;
      const AClip: TRect; AColor: Cardinal);
    procedure DrawShape(AX, AY, AW, AH: Integer; const AChar: Integer;
      AColor: Cardinal);
    procedure PaintCell(const AGrid: TTerminalGrid; AX, AY: Integer);
    function IconSpan(const AGrid: TTerminalGrid; AX, AY: Integer): Integer;
    function IconSpanData(const AGrid: TTerminalGrid; AX, AY: Integer;
      out AIconW, AIconH: Integer; out AIconPixels: TBytes): Integer;
    function CellUnitDiffers(const AGrid: TTerminalGrid; AX, AY: Integer): Boolean;
    function GetPixels: PByte;
  public
    constructor Create(const AGlyphs: IGlyphSource);
    /// <summary>Swaps the font: the cell size follows it and the whole grid is
    /// painted again by the next Render.</summary>
    procedure SetGlyphSource(const AGlyphs: IGlyphSource);
    /// <summary>Where the pictures of icon cells come from; nil draws the glyph
    /// of such a cell. The whole grid is painted again by the next Render.</summary>
    procedure SetIconSource(const AIcons: TPixelIconSource);
    /// <summary>Paints the cells that changed; True when any pixel changed.</summary>
    function Render(const AGrid: TTerminalGrid; ABlinkOn: Boolean = True): Boolean;
    /// <summary>Paints everything again by the next Render.</summary>
    procedure Invalidate;
    /// <summary>The pixels changed since the last ClearDirty, empty when none.</summary>
    function DirtyRect: TRect;
    procedure ClearDirty;
    /// <summary>The cell under a pixel position, clamped to the grid.</summary>
    procedure CellAt(AX, AY: Integer; out ACol, ARow: Integer);
    /// <summary>Bitmap size that holds a grid of the given size.</summary>
    function PixelSizeOf(ACols, ARows: Integer): TSize;
    /// <summary>Grid size that fits in a bitmap of the given size, at least 1x1.</summary>
    function GridSizeOf(AWidth, AHeight: Integer): TSize;
    /// <summary>Color of the pixel (top left is 0, 0) as $AARRGGBB.</summary>
    function PixelAt(AX, AY: Integer): Cardinal;
    property Pixels: PByte read GetPixels;
    property Width: Integer read FWidth;
    property Height: Integer read FHeight;
    /// <summary>Bytes per row.</summary>
    function Stride: Integer;
    property CellWidth: Integer read FCellW;
    property CellHeight: Integer read FCellH;
    property Cols: Integer read FCols;
    property Rows: Integer read FRows;
    property HasBlinkCells: Boolean read FHasBlinkCells;
  end;

implementation

uses
  System.Math, uBoxGlyphs, uPixelBlit;

function Opaque(AColor: TAlphaColor): Cardinal; inline;
begin
  Result := Cardinal(AColor) or $FF000000;
end;

constructor TPixelGridRenderer.Create(const AGlyphs: IGlyphSource);
begin
  inherited Create;
  GEdgeBordersDrawn := True;
  FBlinkOn := True;
  SetGlyphSource(AGlyphs);
end;

procedure TPixelGridRenderer.SetGlyphSource(const AGlyphs: IGlyphSource);
begin
  FGlyphs := AGlyphs;
  FCellW := Max(1, AGlyphs.CellWidth);
  FCellH := Max(1, AGlyphs.CellHeight);
  FPrev := nil;
  FForceAll := True;
  Reallocate(0, 0);
end;

procedure TPixelGridRenderer.SetIconSource(const AIcons: TPixelIconSource);
begin
  FIcons := AIcons;
  FForceAll := True;
end;

procedure TPixelGridRenderer.Reallocate(ACols, ARows: Integer);
begin
  FCols := ACols;
  FRows := ARows;
  FWidth := ACols * FCellW;
  FHeight := ARows * FCellH;
  SetLength(FPixels, FWidth * FHeight);
  FDirty := TRect.Create(0, 0, FWidth, FHeight);
end;

function TPixelGridRenderer.GetPixels: PByte;
begin
  if Length(FPixels) = 0 then
    Exit(nil);
  Result := PByte(@FPixels[0]);
end;

function TPixelGridRenderer.Stride: Integer;
begin
  Result := FWidth * 4;
end;

function TPixelGridRenderer.PixelAt(AX, AY: Integer): Cardinal;
begin
  Result := FPixels[AY * FWidth + AX];
end;

function TPixelGridRenderer.PixelSizeOf(ACols, ARows: Integer): TSize;
begin
  Result.cx := ACols * FCellW;
  Result.cy := ARows * FCellH;
end;

function TPixelGridRenderer.GridSizeOf(AWidth, AHeight: Integer): TSize;
begin
  Result.cx := Max(1, AWidth div FCellW);
  Result.cy := Max(1, AHeight div FCellH);
end;

procedure TPixelGridRenderer.CellAt(AX, AY: Integer; out ACol, ARow: Integer);
begin
  ACol := EnsureRange(AX div FCellW, 0, Max(0, FCols - 1));
  ARow := EnsureRange(AY div FCellH, 0, Max(0, FRows - 1));
  if AX < 0 then
    ACol := 0;
  if AY < 0 then
    ARow := 0;
end;

procedure TPixelGridRenderer.Invalidate;
begin
  FForceAll := True;
end;

function TPixelGridRenderer.DirtyRect: TRect;
begin
  Result := FDirty;
end;

procedure TPixelGridRenderer.ClearDirty;
begin
  FDirty := TRect.Empty;
end;

procedure TPixelGridRenderer.MarkDirty(const ARect: TRect);
begin
  if FDirty.IsEmpty then
    FDirty := ARect
  else
    FDirty.Union(ARect);
end;

procedure TPixelGridRenderer.FillRect(const ARect: TRect; AColor: Cardinal);
var
  Y, X, Span, RowBytes: Integer;
  R: TRect;
  FirstRow, DstRow: PCardinal;
begin
  R := TRect.Intersect(ARect, TRect.Create(0, 0, FWidth, FHeight));
  Span := R.Right - R.Left;
  if (Span <= 0) or (R.Bottom <= R.Top) then
    Exit;
  FirstRow := @FPixels[R.Top * FWidth + R.Left];
  DstRow := FirstRow;
  for X := 0 to Span - 1 do
  begin
    DstRow^ := AColor;
    Inc(DstRow);
  end;
  RowBytes := Span * SizeOf(Cardinal);
  for Y := R.Top + 1 to R.Bottom - 1 do
    Move(FirstRow^, FPixels[Y * FWidth + R.Left], RowBytes);
end;

// Mixes the color over what is there: APercent of AColor, the rest of the pixel that is there.
procedure TPixelGridRenderer.BlendRect(const ARect: TRect; AColor: Cardinal;
  APercent: Integer);
var
  Y, X: Integer;
  R: TRect;
  Old, W, InvW, Nr, Ng, Nb, Or_, Og, Ob: Cardinal;
  P: PCardinal;
begin
  R := TRect.Intersect(ARect, TRect.Create(0, 0, FWidth, FHeight));
  if (R.Right <= R.Left) or (R.Bottom <= R.Top) then
    Exit;
  W := Cardinal(APercent);
  InvW := Cardinal(100 - APercent);
  Nr := ((AColor shr 16) and $FF) * W;
  Ng := ((AColor shr 8) and $FF) * W;
  Nb := (AColor and $FF) * W;
  for Y := R.Top to R.Bottom - 1 do
  begin
    P := @FPixels[Y * FWidth + R.Left];
    for X := R.Left to R.Right - 1 do
    begin
      Old := P^;
      Or_ := (((Old shr 16) and $FF) * InvW + Nr) div 100;
      Og := (((Old shr 8) and $FF) * InvW + Ng) div 100;
      Ob := ((Old and $FF) * InvW + Nb) div 100;
      P^ := $FF000000 or (Or_ shl 16) or (Og shl 8) or Ob;
      Inc(P);
    end;
  end;
end;

procedure TPixelGridRenderer.DrawGlyph(const AGlyph: TGlyphBitmap; AOriginX,
  AOriginY: Integer; const AClip: TRect; AColor: Cardinal);
var
  GX, GY, GX0, GX1, GY0, GY1, GW: Integer;
  A, Inv, Old, Fr, Fg, Fb, Tr, Tg, Tb: Cardinal;
  AlphaRow: PByte;
  DstRow: PCardinal;
begin
  GW := AGlyph.Width;
  if (GW <= 0) or (AGlyph.Height <= 0) then
    Exit;
  GY0 := Max(0, AClip.Top - AOriginY);
  GY1 := Min(AGlyph.Height, AClip.Bottom - AOriginY) - 1;
  GX0 := Max(0, AClip.Left - AOriginX);
  GX1 := Min(GW, AClip.Right - AOriginX) - 1;
  if (GY0 > GY1) or (GX0 > GX1) then
    Exit;

  Fr := (AColor shr 16) and $FF;
  Fg := (AColor shr 8) and $FF;
  Fb := AColor and $FF;
  for GY := GY0 to GY1 do
  begin
    AlphaRow := @AGlyph.Alpha[GY * GW + GX0];
    DstRow := @FPixels[(AOriginY + GY) * FWidth + AOriginX + GX0];
    for GX := GX0 to GX1 do
    begin
      A := AlphaRow^;
      if A <> 0 then
      begin
        if A = 255 then
          DstRow^ := AColor
        else
        begin
          Inv := 255 - A;
          Old := DstRow^;
          // Exact division by 255 for 0 <= T <= 65025 without integer division.
          Tr := ((Old shr 16) and $FF) * Inv + Fr * A + 128;
          Tg := ((Old shr 8) and $FF) * Inv + Fg * A + 128;
          Tb := (Old and $FF) * Inv + Fb * A + 128;
          DstRow^ := $FF000000 or
            (((Tr + (Tr shr 8)) shr 8) shl 16) or
            (((Tg + (Tg shr 8)) shr 8) shl 8) or
            ((Tb + (Tb shr 8)) shr 8);
        end;
      end;
      Inc(AlphaRow);
      Inc(DstRow);
    end;
  end;
end;

procedure TPixelGridRenderer.DrawShape(AX, AY, AW, AH: Integer; const AChar: Integer;
  AColor: Cardinal);
var
  Shape: TCellShape;
  I: Integer;
  R: TRect;
begin
  Shape := BuildCellShape(AChar, AW, AH);
  for I := 0 to Shape.Count - 1 do
  begin
    R := TRect.Create(AX + Shape.Rects[I].X0, AY + Shape.Rects[I].Y0,
      AX + Shape.Rects[I].X1, AY + Shape.Rects[I].Y1);
    if Shape.Shade > 0 then
      BlendRect(R, AColor, Shape.Shade)
    else
      FillRect(R, AColor);
  end;
end;

// How many cells the icon of a cell covers: 0 when the cell has no icon that
// can be drawn, 2 when the blank cell to its right is its filler.
function TPixelGridRenderer.IconSpanData(const AGrid: TTerminalGrid; AX, AY: Integer;
  out AIconW, AIconH: Integer; out AIconPixels: TBytes): Integer;
var
  Cell, Next: TCharCell;
begin
  Result := 0;
  AIconW := 0;
  AIconH := 0;
  AIconPixels := nil;
  Cell := AGrid[AY][AX];
  if not Assigned(FIcons) or (Cell.IconId <= 0) or (ccaWide in Cell.Attributes) then
    Exit;
  if not FIcons(Cell.IconId, AIconW, AIconH, AIconPixels) then
    Exit;
  Result := 1;
  if AX + 1 < FCols then
  begin
    Next := AGrid[AY][AX + 1];
    if (Next.IconId = 0) and (Next.CharValue = ' ') and (Next.BgColor = Cell.BgColor) and
       (Next.Attributes = []) then
      Result := 2;
  end;
end;

function TPixelGridRenderer.IconSpan(const AGrid: TTerminalGrid; AX, AY: Integer): Integer;
var
  W, H: Integer;
  Pixels: TBytes;
begin
  Result := IconSpanData(AGrid, AX, AY, W, H, Pixels);
end;

procedure TPixelGridRenderer.PaintCell(const AGrid: TTerminalGrid; AX, AY: Integer);
var
  Cell: TCharCell;
  Fg, Bg: Cardinal;
  Cells, PX, PY, W, Code, Bar, Span, IconW, IconH, Side: Integer;
  Cl: TRect;
  Glyph: TGlyphBitmap;
  IconPixels: TBytes;
  EdgeBuf: TCellEdgeRectBuf;
  EdgeCount, EIdx: Integer;
begin
  Cell := AGrid[AY][AX];
  Cells := 1;
  if (ccaWide in Cell.Attributes) and (AX + 1 < FCols) then
    Cells := 2;
  Span := IconSpanData(AGrid, AX, AY, IconW, IconH, IconPixels);
  if Span > 0 then
    Cells := Span;
  PX := AX * FCellW;
  PY := AY * FCellH;
  W := Cells * FCellW;
  Cl := TRect.Create(PX, PY, PX + W, PY + FCellH);
  Fg := Opaque(Cell.FgColor);
  Bg := Opaque(Cell.BgColor);
  if ccaReverse in Cell.Attributes then
  begin
    Fg := Opaque(Cell.BgColor);
    Bg := Opaque(Cell.FgColor);
  end;
  if (ccaBlink in Cell.Attributes) and not FBlinkOn then
    Fg := Bg;
  FillRect(Cl, Bg);
  if Span > 0 then
  begin
    // As large as the row allows and centered in the cells it covers.
    Side := Min(W - 1, FCellH - 2);
    if Side < 4 then
      Side := FCellH;
    BlitScaled(IconPixels, IconW, IconH, PByte(FPixels), FWidth * 4, FWidth, FHeight,
      TRect.Create(PX + (W - Side) div 2, PY + (FCellH - Side) div 2,
        PX + (W - Side) div 2 + Side, PY + (FCellH - Side) div 2 + Side), Cl);
    MarkDirty(Cl);
    Exit;
  end;
  Code := Ord(Cell.CharValue);
  if (Code > 32) and (Fg <> Bg) and not ((Code >= $D800) and (Code <= $DFFF)) then
  begin
    if IsShapeChar(Code) then
      DrawShape(PX, PY, W, FCellH, Code, Fg)
    else if FGlyphs.TryGetGlyph(Code, ccaBold in Cell.Attributes,
         ccaItalic in Cell.Attributes, Glyph) then
      DrawGlyph(Glyph, PX + Glyph.Left, PY + FGlyphs.Baseline - Glyph.Top, Cl, Fg);
  end;
  Bar := Max(1, FCellH div 16);
  if ccaUnderline in Cell.Attributes then
    FillRect(TRect.Create(PX, Min(PY + FGlyphs.Baseline + 1, PY + FCellH - Bar),
      PX + W, Min(PY + FGlyphs.Baseline + 1, PY + FCellH - Bar) + Bar), Fg);
  if ccaStrike in Cell.Attributes then
    FillRect(TRect.Create(PX, PY + (FGlyphs.Baseline * 2) div 3,
      PX + W, PY + (FGlyphs.Baseline * 2) div 3 + Bar), Fg);
  if ccaInsertCaret in Cell.Attributes then
    if GCaretUnderline then
      FillRect(TRect.Create(PX, PY + FCellH - Max(2, FCellH * 18 div 100),
        PX + W, PY + FCellH), Opaque(InsertCaretColor(Cell.BgColor)))
    else
      FillRect(TRect.Create(PX, PY, PX + Min(2, FCellW), PY + FCellH),
        Opaque(InsertCaretColor(Cell.BgColor)));
  if Cell.Edges <> [] then
  begin
    EdgeCount := FillCellEdgeRects(Cell.Edges, PX, PY, PX + W, PY + FCellH,
      IfThen(Cell.EdgeThick > 0, Cell.EdgeThick * Bar, Max(1, (W * 2 + 9) div 18)),
      EdgeBuf, Cell.EdgeSpan, PY + FCellH div 2);
    for EIdx := 0 to EdgeCount - 1 do
      FillRect(EdgeBuf[EIdx], Opaque(Cell.EdgeColor));
  end;
  MarkDirty(Cl);
end;

// A wide character and its filler cell are repainted together.
function TPixelGridRenderer.CellUnitDiffers(const AGrid: TTerminalGrid;
  AX, AY: Integer): Boolean;
var
  Cell: TCharCell;
begin
  Cell := AGrid[AY][AX];
  Result := not SameCharCell(Cell, FPrev[AY][AX]);
  if Result then
    Exit;
  if (ccaBlink in Cell.Attributes) and (FBlinkOn <> FBlinkWas) then
    Exit(True);
  if (ccaWide in Cell.Attributes) and (AX + 1 < FCols) then
    Result := not SameCharCell(AGrid[AY][AX + 1], FPrev[AY][AX + 1])
  else if (ccaWideTail in Cell.Attributes) and (AX > 0) then
    Result := not SameCharCell(AGrid[AY][AX - 1], FPrev[AY][AX - 1]);
  if Result then
    Exit;
  // An icon covers the filler cell to its right: both are repainted together,
  // and a filler stays dirty when the icon in front of it went away.
  if IconSpan(AGrid, AX, AY) = 2 then
    Result := not SameCharCell(AGrid[AY][AX + 1], FPrev[AY][AX + 1])
  else if (AX > 0) and (FPrev[AY][AX - 1].IconId > 0) then
    Result := not SameCharCell(AGrid[AY][AX - 1], FPrev[AY][AX - 1]);
end;

function TPixelGridRenderer.Render(const AGrid: TTerminalGrid; ABlinkOn: Boolean): Boolean;
var
  Rows, Cols, X, Y: Integer;
  Full, RowDirty: Boolean;
begin
  Rows := Length(AGrid);
  if Rows = 0 then
    Exit(False);
  Cols := Length(AGrid[0]);
  Full := FForceAll or (Cols <> FCols) or (Rows <> FRows) or (Length(FPrev) <> Rows);
  FBlinkWas := FBlinkOn;
  FBlinkOn := ABlinkOn;
  if Full then
  begin
    if (Cols <> FCols) or (Rows <> FRows) then
      Reallocate(Cols, Rows);
    SetLength(FPrev, Rows);
    for Y := 0 to Rows - 1 do
      SetLength(FPrev[Y], Cols);
    FillRect(TRect.Create(0, 0, FWidth, FHeight), $FF000000);
    MarkDirty(TRect.Create(0, 0, FWidth, FHeight));
  end;
  Result := Full;
  FHasBlinkCells := False;
  for Y := 0 to Rows - 1 do
  begin
    if Full then
    begin
      for X := 0 to Cols - 1 do
      begin
        if ccaBlink in AGrid[Y][X].Attributes then
          FHasBlinkCells := True;
        if (X > 0) and (AGrid[Y][X - 1].IconId > 0) and (IconSpan(AGrid, X - 1, Y) = 2) then
          Continue;
        if not (ccaWideTail in AGrid[Y][X].Attributes) or (X = 0) then
          PaintCell(AGrid, X, Y);
      end;
      Move(AGrid[Y][0], FPrev[Y][0], Cols * SizeOf(TCharCell));
    end
    else
    begin
      RowDirty := False;
      for X := 0 to Cols - 1 do
      begin
        if ccaBlink in AGrid[Y][X].Attributes then
          FHasBlinkCells := True;
        if not CellUnitDiffers(AGrid, X, Y) then
          Continue;
        RowDirty := True;
        Result := True;
        // The filler cell of a wide character or of an icon is painted with its first cell.
        if (X > 0) and (AGrid[Y][X - 1].IconId > 0) and (IconSpan(AGrid, X - 1, Y) = 2) then
          Continue;
        if not (ccaWideTail in AGrid[Y][X].Attributes) or (X = 0) then
          PaintCell(AGrid, X, Y);
      end;
      if RowDirty then
        Move(AGrid[Y][0], FPrev[Y][0], Cols * SizeOf(TCharCell));
    end;
  end;
  FForceAll := False;
end;

end.

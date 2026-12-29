unit uTerminalRenderer;

interface

uses
  System.Types, System.UITypes, System.SysUtils, System.Classes, System.Math.Vectors,
  System.Generics.Collections,
  FMX.Graphics, FMX.Types,
  uTerminalTypes;

type
  TComposeEvent = reference to procedure(const AGrid: TTerminalGrid;
    ACols, ARows: Integer);
  /// <summary>Time one grid-to-bitmap pass took, in TStopwatch ticks.</summary>
  TRasterizedEvent = reference to procedure(AElapsedTicks: Int64);

type
  TGlyphKey = record
    Ch: Cardinal;
    FgColor: TAlphaColor;
    Style: TFontStyles;
    Wide: Boolean;
  end;

  TGlyphAsciiSlot = record
    Used: Boolean;
    FgColor: TAlphaColor;
    Style: TFontStyles;
    Glyphs: array[33..126] of TBitmap;
  end;
  PGlyphAsciiSlot = ^TGlyphAsciiSlot;

  TGlyphAtlasSlot = record
    Bitmap: TBitmap;
    SrcRect: TRectF;
  end;

  TGlyphAtlasPage = record
    Bitmap: TBitmap;
    NextX: Integer;
    NextY: Integer;
    RowH: Integer;
  end;

  TGlyphAsciiAtlasSlot = record
    Used: Boolean;
    FgColor: TAlphaColor;
    Style: TFontStyles;
    Entries: array[33..126] of TGlyphAtlasSlot;
  end;
  PGlyphAsciiAtlasSlot = ^TGlyphAsciiAtlasSlot;

  /// <summary>One bitmap per (char, colour, style), rasterized at the scene
  /// scale in device pixels so it is blitted 1:1 onto the frame (a logical-size
  /// bitmap stretched to 125% came out blurry and uneven). The text line's top
  /// sits AGlyphTop below the cell top: the renderer picks it from the font's
  /// measured ink so descenders and accents stay inside the cell.</summary>
  TGlyphCache = class
  private
    const
      cAsciiSlots = 16;
      cAtlasSize = 1024;
      cAtlasPad = 1;
      cAtlasMaxPages = 4;
  private
    FMap: TDictionary<TGlyphKey, TBitmap>;
    FOrder: TQueue<TGlyphKey>;
    FAscii: array[0..cAsciiSlots - 1] of TGlyphAsciiSlot;
    FAsciiNext: Integer;
    FAtlasMap: TDictionary<TGlyphKey, TGlyphAtlasSlot>;
    FAtlasPages: TArray<TGlyphAtlasPage>;
    FRetiredPages: TList<TBitmap>;
    FAsciiAtlas: array[0..cAsciiSlots - 1] of TGlyphAsciiAtlasSlot;
    FAsciiAtlasNext: Integer;
    FFontName: string;
    FFontSize: Single;
    FCellW: Single;
    FCellH: Single;
    FScale: Single;
    FGlyphTop: Single;
    FContrast: Integer;
    FEmojiFontInstalled: Integer;
    procedure SetContrast(ALevel: Integer);
    function EmojiFontAvailable: Boolean;
    procedure InvalidateAsciiSlotForKey(const AKey: TGlyphKey);
    procedure ClearAtlas(ADeferFree: Boolean);
    function AllocAtlasRect(AW, AH: Integer; out APageIdx: Integer;
      out AX, AY: Integer): Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    procedure FlushRetired;
    procedure EnsureSettings(ACellW, ACellH, AScale, AGlyphTop: Single;
      const AFontName: string; AFontSize: Single);
    /// <summary>Returns a direct O(1) ASCII glyph table for (AFgColor, AStyle).</summary>
    function AcquireAsciiSlot(AFgColor: TAlphaColor; AStyle: TFontStyles): PGlyphAsciiSlot;
    /// <summary>Returns a direct O(1) ASCII atlas table for (AFgColor, AStyle).</summary>
    function AcquireAsciiAtlasSlot(AFgColor: TAlphaColor; AStyle: TFontStyles): PGlyphAsciiAtlasSlot;
    /// <summary>0 = off; 1..3 draw the glyph a second time with growing
    /// opacity, which fills in the faint anti-aliased fringe: thin light text
    /// on a dark background reads firmer. Changing it clears the cache.</summary>
    property Contrast: Integer read FContrast write SetContrast;
    /// <summary>AWide: the bitmap spans two cells (a CJK character); ACellW is
    /// still the width of one cell.</summary>
    function GetGlyph(const ACh: Char; AFgColor: TAlphaColor; AStyle: TFontStyles;
      ACellW, ACellH, AScale, AGlyphTop: Single; const AFontName: string;
      AFontSize: Single; AWide: Boolean = False; ALow: Char = #0): TBitmap;
    /// <summary>Fast lookup using the parameters already established by EnsureSettings.</summary>
    function GetGlyphFast(const ACh: Char; AFgColor: TAlphaColor; AStyle: TFontStyles;
      AWide: Boolean = False; ALow: Char = #0): TBitmap;
    /// <summary>Returns an atlas bitmap and device-pixel source rect for
    /// single-texture batched drawing. Emoji fall back to GetGlyphFast.</summary>
    function GetAtlasGlyph(const ACh: Char; AFgColor: TAlphaColor; AStyle: TFontStyles;
      AWide: Boolean = False; ALow: Char = #0): TGlyphAtlasSlot;
  end;

  /// <summary>Device pixels an italic glyph's bitmap extends past the cell on each
  /// side: the slanted strokes overhang the advance width and a cell-wide bitmap
  /// would cut them off. The renderer draws such a glyph over the neighbours.</summary>
  function ItalicGlyphPadDev(ACellW, AScale: Single): Integer;

  /// <summary>Vertical placement of the text line inside a cell.
  /// ALineH: the font's line height; AInkTop / AInkBottom: extent of the
  /// probe glyphs' ink relative to the line top (bottom exclusive); all in
  /// logical px. Returns the cell height (whole device pixels: the rounded
  /// line height, or more if the ink needs it) and, in AGlyphTop, where the line top
  /// goes: centred like before, then shifted so the ink fits, on a whole
  /// device pixel so the baseline is crisp. AExtraH (line spacing) is added
  /// to the line height; the text stays centred, so it splits top/bottom.</summary>
  function FitGlyphLine(ALineH, AInkTop, AInkBottom, AScale: Single;
    out AGlyphTop: Single; AExtraH: Single = 0): Single;

const
  /// <summary>Line spacing option: extra row height as a fraction of the font
  /// size. 0.15 is what Windows Terminal adds (Cascadia Mono 11 pt: 17 px of
  /// ascent + descent, 19 px rows); fonts themselves report a zero line gap.</summary>
  cLineSpacingEm = 0.15;

type
  TTerminalRenderer = class
  private
    // Ping-pong GPU frames: compose into the back page, then flip so OnPaint
    // always blits a complete front frame (no partial-grid flash).
    FFrames: array[0..1] of TBitmap;
    FFrontIndex: Integer;
    FGrid: TTerminalGrid;
    FCols: Integer;
    FRows: Integer;
    FFontName: string;
    FFallbackFont: string;
    FFontFamily: string;
    FBaseFontSize: Single;
    FZoom: Single;
    FCellWidth: Single;
    FCellHeight: Single;
    FGlyphAdvW: Single;   // natural glyph advance width (logical, pre-snap)
    FGlyphAdvH: Single;   // natural glyph/line height (logical, pre-snap)
    FGlyphTop: Single;    // text line top inside the cell (logical, see FitGlyphLine)
    FLineSpacing: Boolean; // Display "Line spacing": cLineSpacingEm of extra row height
    FSnapFontSize: Boolean; // Display "snap font size": whole device pixels
    FTextContrast: Integer; // Display "text contrast" level, see TGlyphCache.Contrast
    FCellWidthExtra: Integer;  // Display "cell width": device pixels added to every cell
    FCellHeightExtra: Integer; // Display "cell height": same for the row height
    // MeasureInk result for this font/size/scale: Resize re-runs the metrics
    // on every window resize, the ink probe only has to run when these change.
    FInkKey: string;
    FMetricsKey: string;
    FInkTop, FInkBottom: Single;
    FInkOk: Boolean;
    FSceneScale: Single;
    FNeedRebuildBuffer: Boolean;
    FFullRedrawNeeded: Boolean;
    FPrevGrid: TTerminalGrid;
    FPrevDefaultBg: TAlphaColor;
    FDefaultFg: TAlphaColor;
    FDefaultBg: TAlphaColor;
    FOnCompose: TComposeEvent;
    FOnRasterized: TRasterizedEvent;
    FXLeft: TArray<Single>;
    FYTop: TArray<Single>;
    FGlyphCache: TGlyphCache;
    procedure CalculateCellMetrics(ACanvas: TCanvas);
    function MeasureInk(ALineH: Single; out AInkTop, AInkBottom: Single): Boolean;
    procedure RecalcGridDimensions(AClientWidth, AClientHeight: Single);
    procedure EnsureFrameSize(AWidth, AHeight: Integer);
    function FrontFrame: TBitmap; inline;
    function BackFrame: TBitmap; inline;
    procedure FlipFrames; inline;
    function RowDiffersFromPrev(AY: Integer): Boolean;
    procedure SyncPrevRow(AY: Integer);
    procedure RenderGridToBitmap;
    procedure RasterizeGrid;
    procedure PaintRowBackground(ACanvas: TCanvas; AY: Integer; AFillDefault: Boolean);
    procedure PaintWideGlyph(ACanvas: TCanvas;
      X, Y: Integer; const ACell: TCharCell; ALow: Char);
    function PaintShellIcon(ACanvas: TCanvas;
      const ARow: TTerminalRow; X, Y, ALastX: Integer): Integer;
    procedure PaintHalfBlock(ACanvas: TCanvas;
      X, Y: Integer; const ACell: TCharCell);
    function PaintTextRun(ACanvas: TCanvas; const ARow: TTerminalRow;
      X, Y, ALastX: Integer): Integer;
    function PaintBoxHRun(ACanvas: TCanvas; const ARow: TTerminalRow;
      X, Y, ALastX: Integer): Integer;
    procedure PaintRowGlyphs(ACanvas: TCanvas; AY: Integer);
    procedure PaintRowDecorations(ACanvas: TCanvas; AY: Integer;
      ASc: Single; AUlDev, ACaretDev: Integer);
    procedure DrawBoxGlyph(ACanvas: TCanvas; ACol, ARow, N, S, E, W: Integer;
      AColor: TAlphaColor);
    function EffectiveFontSize: Single;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Resize(AWidth, AHeight: Single; ACanvas: TCanvas);
    procedure SetSceneScale(AScale: Single; AClientWidth, AClientHeight: Single; ACanvas: TCanvas);
    procedure SetZoom(AZoom: Single; AClientWidth, AClientHeight: Single; ACanvas: TCanvas);
    /// <summary>Display "Line spacing": rows cLineSpacingEm of the font size
    /// taller, text centred, like a terminal window. Off = rows as tall as
    /// the font's line (more rows on screen).</summary>
    procedure SetLineSpacing(AOn: Boolean; AClientWidth, AClientHeight: Single;
      ACanvas: TCanvas);
    /// <summary>Display "snap font size": the glyph size is rounded to whole
    /// device pixels (strokes of equal weight on a scaled display). The cell
    /// size can change with it.</summary>
    procedure SetSnapFontSize(AOn: Boolean; AClientWidth, AClientHeight: Single;
      ACanvas: TCanvas);
    /// <summary>Display "cell width / height": device pixels added to the cell
    /// (0..cDisplayMaxCellExtra). Glyphs stay centred, frames fill the cell.</summary>
    procedure SetCellExtra(AWidth, AHeight: Integer; AClientWidth, AClientHeight: Single;
      ACanvas: TCanvas);
    /// <summary>Display "text contrast", 0..3 (TGlyphCache.Contrast).</summary>
    procedure SetTextContrast(ALevel: Integer; AClientWidth, AClientHeight: Single;
      ACanvas: TCanvas);
    /// <summary>AFallbackFont names a second family for the characters the
    /// main font lacks (CJK, symbols); '' or a family that is not installed
    /// leaves the choice to the system.</summary>
    procedure SetFont(const AFontName: string; ABaseSize: Single;
      AClientWidth, AClientHeight: Single; ACanvas: TCanvas;
      const AFallbackFont: string = '');
    procedure AdjustZoom(ADelta: Single; AClientWidth, AClientHeight: Single; ACanvas: TCanvas);
    procedure Invalidate;
    /// <summary>Compose grid into the back frame and flip if dirty.</summary>
    procedure Present;
    procedure Recompose;
    procedure Draw(ACanvas: TCanvas; const ADestRect: TRectF);
    procedure FillDemoContent;
    property Grid: TTerminalGrid read FGrid write FGrid;
    /// <summary>Color of the area no cell covers and of a cleared frame.</summary>
    property DefaultBg: TAlphaColor read FDefaultBg write FDefaultBg;
    property Cols: Integer read FCols;
    property Rows: Integer read FRows;
    property Zoom: Single read FZoom;
    property CellWidth: Single read FCellWidth;
    property CellHeight: Single read FCellHeight;
    property GlyphTop: Single read FGlyphTop;
    property LineSpacing: Boolean read FLineSpacing;
    property SnapFontSize: Boolean read FSnapFontSize;
    property CellWidthExtra: Integer read FCellWidthExtra;
    property CellHeightExtra: Integer read FCellHeightExtra;
    /// <summary>The logical size the glyphs are drawn at: base size x zoom, and
    /// with SnapFontSize rounded to whole device pixels.</summary>
    property GlyphFontSize: Single read EffectiveFontSize;
    property TextContrast: Integer read FTextContrast;
    property SceneScale: Single read FSceneScale;
    property FontName: string read FFontName;
    property FallbackFont: string read FFallbackFont;
    /// <summary>The family list the glyphs are drawn with: the main font, then
    /// the fallback.</summary>
    property FontFamily: string read FFontFamily;
    property BaseFontSize: Single read FBaseFontSize;
    // Fired whenever the grid is (re)allocated (resize / zoom / DPI change).
    // The host composes desktop + windows into AGrid. When unset, a built-in
    // demo screen is drawn instead.
    property OnCompose: TComposeEvent read FOnCompose write FOnCompose;
    /// <summary>--fps: after each grid-to-bitmap pass (it runs from
    /// Recompose / Resize, not from Draw's paint, so the host cannot time it
    /// around either).</summary>
    property OnRasterized: TRasterizedEvent read FOnRasterized write FOnRasterized;
  end;

implementation

uses
  System.Math, System.Diagnostics, System.Generics.Defaults, FMX.TextLayout, uShellIcons, uPanelColumns,
  uDisplaySettings, uCharWidth;

{ TGlyphCache }

function GlyphKeyEquals(const ALeft, ARight: TGlyphKey): Boolean;
begin
  Result := (ALeft.Ch = ARight.Ch) and (ALeft.FgColor = ARight.FgColor) and
    (ALeft.Style = ARight.Style) and (ALeft.Wide = ARight.Wide);
end;

// The default record hasher walks the bytes of the key; every painted
// character looks its glyph up, so a few multiplications are cheaper.
function GlyphKeyHash(const AKey: TGlyphKey): Integer;
var
  H: UInt64;
begin
  // 32-bit FNV-style mixing in 64-bit arithmetic: the products stay below 2^56.
  H := (UInt64(Ord(AKey.Ch)) * 16777619) and $FFFFFFFF;
  H := ((H xor UInt64(AKey.FgColor)) * 16777619) and $FFFFFFFF;
  H := ((H xor (UInt64(PByte(@AKey.Style)^) shl 1) xor UInt64(Ord(AKey.Wide))) * 16777619) and $FFFFFFFF;
  Result := Integer(Cardinal(H xor (H shr 15)));
end;

constructor TGlyphCache.Create;
begin
  inherited Create;
  FMap := TDictionary<TGlyphKey, TBitmap>.Create(TEqualityComparer<TGlyphKey>.Construct(GlyphKeyEquals, GlyphKeyHash));
  FOrder := TQueue<TGlyphKey>.Create;
  FAtlasMap := TDictionary<TGlyphKey, TGlyphAtlasSlot>.Create(TEqualityComparer<TGlyphKey>.Construct(GlyphKeyEquals, GlyphKeyHash));
  FRetiredPages := TList<TBitmap>.Create;
  FFontName := '';
  FFontSize := 0;
  FCellW := 0;
  FCellH := 0;
  FEmojiFontInstalled := -1;
end;

destructor TGlyphCache.Destroy;
begin
  Clear;
  FlushRetired;
  FRetiredPages.Free;
  FAtlasMap.Free;
  FOrder.Free;
  FMap.Free;
  inherited Destroy;
end;

function TGlyphCache.EmojiFontAvailable: Boolean;
begin
  if FEmojiFontInstalled < 0 then
    FEmojiFontInstalled := Ord(FontFamilyInstalled('Segoe UI Emoji'));
  Result := FEmojiFontInstalled <> 0;
end;

procedure TGlyphCache.SetContrast(ALevel: Integer);
begin
  ALevel := EnsureRange(ALevel, 0, 3);
  if ALevel = FContrast then
    Exit;
  FContrast := ALevel;
  Clear;
end;

procedure TGlyphCache.ClearAtlas(ADeferFree: Boolean);
var
  I: Integer;
begin
  for I := 0 to High(FAtlasPages) do
    if Assigned(FAtlasPages[I].Bitmap) then
    begin
      if ADeferFree then
        FRetiredPages.Add(FAtlasPages[I].Bitmap)
      else
        FAtlasPages[I].Bitmap.Free;
    end;
  SetLength(FAtlasPages, 0);
  FAtlasMap.Clear;
  FillChar(FAsciiAtlas, SizeOf(FAsciiAtlas), 0);
  FAsciiAtlasNext := 0;
end;

procedure TGlyphCache.FlushRetired;
var
  I: Integer;
begin
  for I := 0 to FRetiredPages.Count - 1 do
    FRetiredPages[I].Free;
  FRetiredPages.Clear;
end;

procedure TGlyphCache.Clear;
var
  Pair: TPair<TGlyphKey, TBitmap>;
begin
  for Pair in FMap do
    Pair.Value.Free;
  FMap.Clear;
  FOrder.Clear;
  FillChar(FAscii, SizeOf(FAscii), 0);
  FAsciiNext := 0;
  ClearAtlas(False);
end;

procedure TGlyphCache.InvalidateAsciiSlotForKey(const AKey: TGlyphKey);
var
  I: Integer;
begin
  if (AKey.Ch < 33) or (AKey.Ch > 126) or AKey.Wide then
    Exit;
  for I := 0 to cAsciiSlots - 1 do
    if FAscii[I].Used and (FAscii[I].FgColor = AKey.FgColor) and
       (FAscii[I].Style = AKey.Style) then
    begin
      FAscii[I].Glyphs[AKey.Ch] := nil;
      Exit;
    end;
end;

function TGlyphCache.AcquireAsciiSlot(AFgColor: TAlphaColor;
  AStyle: TFontStyles): PGlyphAsciiSlot;
var
  I: Integer;
begin
  for I := 0 to cAsciiSlots - 1 do
    if FAscii[I].Used and (FAscii[I].FgColor = AFgColor) and
       (FAscii[I].Style = AStyle) then
      Exit(@FAscii[I]);
  I := FAsciiNext;
  FAsciiNext := (FAsciiNext + 1) mod cAsciiSlots;
  FillChar(FAscii[I], SizeOf(FAscii[I]), 0);
  FAscii[I].Used := True;
  FAscii[I].FgColor := AFgColor;
  FAscii[I].Style := AStyle;
  Result := @FAscii[I];
end;

function TGlyphCache.AcquireAsciiAtlasSlot(AFgColor: TAlphaColor;
  AStyle: TFontStyles): PGlyphAsciiAtlasSlot;
var
  I: Integer;
begin
  for I := 0 to cAsciiSlots - 1 do
    if FAsciiAtlas[I].Used and (FAsciiAtlas[I].FgColor = AFgColor) and
       (FAsciiAtlas[I].Style = AStyle) then
      Exit(@FAsciiAtlas[I]);
  I := FAsciiAtlasNext;
  FAsciiAtlasNext := (FAsciiAtlasNext + 1) mod cAsciiSlots;
  FillChar(FAsciiAtlas[I], SizeOf(FAsciiAtlas[I]), 0);
  FAsciiAtlas[I].Used := True;
  FAsciiAtlas[I].FgColor := AFgColor;
  FAsciiAtlas[I].Style := AStyle;
  Result := @FAsciiAtlas[I];
end;

function TGlyphCache.AllocAtlasRect(AW, AH: Integer; out APageIdx: Integer;
  out AX, AY: Integer): Boolean;
var
  Idx: Integer;
  Bmp: TBitmap;
begin
  Result := False;
  if (AW <= 0) or (AH <= 0) or (AW + 2 * cAtlasPad > cAtlasSize) or
     (AH + 2 * cAtlasPad > cAtlasSize) then
    Exit;

  Idx := High(FAtlasPages);
  if Idx >= 0 then
  begin
    if FAtlasPages[Idx].NextX + AW + cAtlasPad <= cAtlasSize then
    begin
      if FAtlasPages[Idx].NextY + AH + cAtlasPad <= cAtlasSize then
      begin
        AX := FAtlasPages[Idx].NextX;
        AY := FAtlasPages[Idx].NextY;
        Inc(FAtlasPages[Idx].NextX, AW + cAtlasPad);
        if AH > FAtlasPages[Idx].RowH then
          FAtlasPages[Idx].RowH := AH;
        APageIdx := Idx;
        Exit(True);
      end;
    end
    else
    begin
      // Move to the next shelf on the current page.
      if FAtlasPages[Idx].NextY + FAtlasPages[Idx].RowH + cAtlasPad + AH + cAtlasPad <= cAtlasSize then
      begin
        FAtlasPages[Idx].NextX := cAtlasPad;
        Inc(FAtlasPages[Idx].NextY, FAtlasPages[Idx].RowH + cAtlasPad);
        FAtlasPages[Idx].RowH := AH;
        AX := FAtlasPages[Idx].NextX;
        AY := FAtlasPages[Idx].NextY;
        Inc(FAtlasPages[Idx].NextX, AW + cAtlasPad);
        APageIdx := Idx;
        Exit(True);
      end;
    end;
  end;

  if Length(FAtlasPages) >= cAtlasMaxPages then
    ClearAtlas(True);

  Idx := Length(FAtlasPages);
  SetLength(FAtlasPages, Idx + 1);
  Bmp := TBitmap.Create;
  Bmp.SetSize(cAtlasSize, cAtlasSize);
  Bmp.BitmapScale := FScale;
  if Bmp.Canvas.BeginScene then
  try
    Bmp.Canvas.Clear($00000000);
  finally
    Bmp.Canvas.EndScene;
  end;
  FAtlasPages[Idx].Bitmap := Bmp;
  FAtlasPages[Idx].NextX := cAtlasPad + AW + cAtlasPad;
  FAtlasPages[Idx].NextY := cAtlasPad;
  FAtlasPages[Idx].RowH := AH;
  APageIdx := Idx;
  AX := cAtlasPad;
  AY := cAtlasPad;
  Result := True;
end;

procedure TGlyphCache.EnsureSettings(ACellW, ACellH, AScale, AGlyphTop: Single;
  const AFontName: string; AFontSize: Single);
begin
  if AScale <= 0 then
    AScale := 1.0;
  if (FFontName <> AFontName) or (FFontSize <> AFontSize) or
     (FCellW <> ACellW) or (FCellH <> ACellH) or
     (FScale <> AScale) or (FGlyphTop <> AGlyphTop) then
  begin
    Clear;
    FFontName := AFontName;
    FFontSize := AFontSize;
    FCellW := ACellW;
    FCellH := ACellH;
    FScale := AScale;
    FGlyphTop := AGlyphTop;
  end;
end;

function FitGlyphLine(ALineH, AInkTop, AInkBottom, AScale: Single;
  out AGlyphTop: Single; AExtraH: Single): Single;
const
  // Metrics that land on a device pixel within float noise must not grow a
  // whole row (16.0000019 * 1.25 is 20, not 21).
  cEps = 0.05;
var
  Top: Single;
  DevH: Integer;
begin
  if AScale <= 0 then
    AScale := 1.0;
  // The line height rounds as it always has (Consolas 16.4 stays 16 rows of
  // pixels: its leading is blank); only ink that does not fit grows the cell.
  DevH := Max(Max(Round((ALineH + Max(AExtraH, 0)) * AScale),
    Ceil((AInkBottom - AInkTop) * AScale - cEps)), 1);
  Result := DevH / AScale;
  // Centre the line (what TTextAlign.Center did), then pull the ink inside.
  Top := (Result - ALineH) / 2;
  if Top + AInkBottom > Result then
    Top := Result - AInkBottom;
  if Top + AInkTop < 0 then
    Top := -AInkTop;
  // Whole device pixel, rounding towards whichever edge the ink is closer to.
  Top := Round(Top * AScale) / AScale;
  if Top + AInkBottom > Result + cEps / AScale then
    Top := Floor((Result - AInkBottom) * AScale + cEps) / AScale;
  if Top + AInkTop < -cEps / AScale then
    Top := Ceil(-AInkTop * AScale - cEps) / AScale;
  AGlyphTop := Top;
end;

function ItalicGlyphPadDev(ACellW, AScale: Single): Integer;
begin
  if AScale <= 0 then
    AScale := 1.0;
  Result := Max(2, Round(ACellW * AScale * 0.25));
end;

const
  // Opacity of the second glyph pass per TGlyphCache.Contrast level.
  cContrastPassOpacity: array[1..3] of Single = (0.4, 0.7, 1.0);

// Measure the rendered image, including color layers and antialiased edges.
// Both rectangles are in device pixels. Keep a 1:1 copy whenever it fits.
function FitEmoji(ASource: TBitmap; W, H: Integer): TBitmap;
var
  Data: TBitmapData;
  Ink: TRect;
  X, Y, DW, DH: Integer;
  Factor: Double;
begin
  Ink := Rect(ASource.Width, ASource.Height, 0, 0);
  if ASource.Map(TMapAccess.Read, Data) then
  try
    for Y := 0 to ASource.Height - 1 do
      for X := 0 to ASource.Width - 1 do
        if TAlphaColorRec(Data.GetPixel(X, Y)).A <> 0 then
        begin
          Ink.Left := Min(Ink.Left, X);
          Ink.Top := Min(Ink.Top, Y);
          Ink.Right := Max(Ink.Right, X + 1);
          Ink.Bottom := Max(Ink.Bottom, Y + 1);
        end;
  finally
    ASource.Unmap(Data);
  end
  else
    Ink := Rect(0, 0, ASource.Width, ASource.Height);

  Result := TBitmap.Create(W, H);
  try
    if Result.Canvas.BeginScene then
    try
      Result.Canvas.Clear($00000000);
      if (Ink.Width > 0) and (Ink.Height > 0) then
      begin
        Factor := Min(1.0, Min(W / Ink.Width, H / Ink.Height));
        DW := Max(1, Round(Ink.Width * Factor));
        DH := Max(1, Round(Ink.Height * Factor));
        X := (W - DW) div 2;
        Y := (H - DH) div 2;
        Result.Canvas.DrawBitmap(ASource, RectF(Ink.Left, Ink.Top, Ink.Right, Ink.Bottom),
          RectF(X, Y, X + DW, Y + DH), 1, (DW = Ink.Width) and (DH = Ink.Height));
      end;
    finally
      Result.Canvas.EndScene;
    end;
    Result.BitmapScale := ASource.BitmapScale;
  except
    Result.Free;
    raise;
  end;
end;

function TGlyphCache.GetGlyph(const ACh: Char; AFgColor: TAlphaColor; AStyle: TFontStyles;
  ACellW, ACellH, AScale, AGlyphTop: Single; const AFontName: string;
  AFontSize: Single; AWide: Boolean; ALow: Char): TBitmap;
begin
  EnsureSettings(ACellW, ACellH, AScale, AGlyphTop, AFontName, AFontSize);
  Result := GetGlyphFast(ACh, AFgColor, AStyle, AWide, ALow);
end;

function TGlyphCache.GetGlyphFast(const ACh: Char; AFgColor: TAlphaColor;
  AStyle: TFontStyles; AWide: Boolean; ALow: Char): TBitmap;
var
  Key, OldKey: TGlyphKey;
  GlyphText: string;
  Bmp, OldBmp: TBitmap;
  W, H, PadDev, Margin: Integer;
  Emoji: Boolean;
  Source: TBitmap;
  R: TRectF;
begin
  Key.Ch := Ord(ACh);
  if IsUtf16Pair(ACh, ALow) then
    Key.Ch := $10000 + ((Ord(ACh) - $D800) shl 10) + Ord(ALow) - $DC00;
  Key.FgColor := AFgColor;
  Key.Style := AStyle;
  Key.Wide := AWide;

  if FMap.TryGetValue(Key, Result) then
    Exit;

  // Bounded FIFO eviction avoids full-cache stutter on CJK-heavy screens.
  while (FMap.Count >= 4096) and (FOrder.Count > 0) do
  begin
    OldKey := FOrder.Dequeue;
    if FMap.TryGetValue(OldKey, OldBmp) then
    begin
      InvalidateAsciiSlotForKey(OldKey);
      FMap.Remove(OldKey);
      OldBmp.Free;
    end;
  end;

  // Device pixels: the cell is snapped to them, so this is the size
  // of the glyph's DestRect on the frame.
  W := Max(Round(FCellW * FScale), 1);
  if AWide then
    W := W * 2;
  H := Max(Round(FCellH * FScale), 1);
  PadDev := 0;
  if TFontStyle.fsItalic in AStyle then
    PadDev := ItalicGlyphPadDev(FCellW, FScale);
  W := W + 2 * PadDev;

  GlyphText := ACh;
  if Key.Ch > $FFFF then
    GlyphText := GlyphText + ALow;
  Emoji := (Key.Ch >= $1F300) and (Key.Ch <= $1FAFF);
  Bmp := TBitmap.Create;
  if Emoji then
  begin
    // Emoji fonts have their own baseline. Leave room on all sides for the ink.
    Margin := Max(1, Ceil(FFontSize * FScale));
    Bmp.SetSize(4 * Margin, 4 * Margin);
    R := RectF(0, Margin / FScale, Bmp.Width / FScale, Bmp.Height / FScale);
  end
  else
  begin
    Bmp.SetSize(W, H);
    // A tall layout rect keeps FillText from dropping a line at the cell edge.
    R := RectF(0, FGlyphTop, W / FScale, FGlyphTop + 3 * FCellH);
  end;
  Bmp.BitmapScale := FScale;
  if Bmp.Canvas.BeginScene then
  begin
    try
      Bmp.Canvas.Clear($00000000);
      if Emoji and EmojiFontAvailable then
        Bmp.Canvas.Font.Family := 'Segoe UI Emoji'
      else
        Bmp.Canvas.Font.Family := FFontName;
      Bmp.Canvas.Font.Size := FFontSize;
      Bmp.Canvas.Font.Style := AStyle;
      Bmp.Canvas.Fill.Kind := TBrushKind.Solid;
      Bmp.Canvas.Fill.Color := AFgColor;
      Bmp.Canvas.FillText(R, GlyphText, False, 1, [], TTextAlign.Center, TTextAlign.Leading);
      // Second pass over the same ink: a' = a + (1 - a) * a * opacity.
      if FContrast > 0 then
        Bmp.Canvas.FillText(R, GlyphText, False, cContrastPassOpacity[FContrast], [],
          TTextAlign.Center, TTextAlign.Leading);
    finally
      Bmp.Canvas.EndScene;
    end;
  end;

  if Emoji then
  begin
    Source := Bmp;
    try
      Bmp := FitEmoji(Source, W, H);
    finally
      Source.Free;
    end;
  end;
  FMap.Add(Key, Bmp);
  FOrder.Enqueue(Key);
  Result := Bmp;
end;

function TGlyphCache.GetAtlasGlyph(const ACh: Char; AFgColor: TAlphaColor;
  AStyle: TFontStyles; AWide: Boolean; ALow: Char): TGlyphAtlasSlot;
var
  Key: TGlyphKey;
  GlyphText: string;
  Bmp: TBitmap;
  W, H, PadDev, PageIdx, PX, PY: Integer;
  LX, LY: Single;
  R, ClipR: TRectF;
  SaveState: TCanvasSaveState;
begin
  Key.Ch := Ord(ACh);
  if IsUtf16Pair(ACh, ALow) then
    Key.Ch := $10000 + ((Ord(ACh) - $D800) shl 10) + Ord(ALow) - $DC00;
  Key.FgColor := AFgColor;
  Key.Style := AStyle;
  Key.Wide := AWide;

  // Color emoji need ink-measured fitting into their own bitmap.
  if (Key.Ch >= $1F300) and (Key.Ch <= $1FAFF) then
  begin
    Bmp := GetGlyphFast(ACh, AFgColor, AStyle, AWide, ALow);
    Result.Bitmap := Bmp;
    if Assigned(Bmp) then
      Result.SrcRect := RectF(0, 0, Bmp.Width, Bmp.Height)
    else
      Result.SrcRect := RectF(0, 0, 0, 0);
    Exit;
  end;

  if FAtlasMap.TryGetValue(Key, Result) then
    Exit;

  W := Max(Round(FCellW * FScale), 1);
  if AWide then
    W := W * 2;
  H := Max(Round(FCellH * FScale), 1);
  PadDev := 0;
  if TFontStyle.fsItalic in AStyle then
    PadDev := ItalicGlyphPadDev(FCellW, FScale);
  W := W + 2 * PadDev;

  if not AllocAtlasRect(W, H, PageIdx, PX, PY) then
  begin
    Bmp := GetGlyphFast(ACh, AFgColor, AStyle, AWide, ALow);
    Result.Bitmap := Bmp;
    if Assigned(Bmp) then
      Result.SrcRect := RectF(0, 0, Bmp.Width, Bmp.Height)
    else
      Result.SrcRect := RectF(0, 0, 0, 0);
    Exit;
  end;

  GlyphText := ACh;
  if Key.Ch > $FFFF then
    GlyphText := GlyphText + ALow;

  Bmp := FAtlasPages[PageIdx].Bitmap;
  LX := PX / FScale;
  LY := PY / FScale;
  ClipR := RectF(LX, LY, (PX + W) / FScale, (PY + H) / FScale);
  R := RectF(LX, LY + FGlyphTop, (PX + W) / FScale, LY + FGlyphTop + 3 * FCellH);
  if Bmp.Canvas.BeginScene then
  begin
    try
      SaveState := Bmp.Canvas.SaveState;
      try
        Bmp.Canvas.IntersectClipRect(ClipR);
        Bmp.Canvas.Font.Family := FFontName;
        Bmp.Canvas.Font.Size := FFontSize;
        Bmp.Canvas.Font.Style := AStyle;
        Bmp.Canvas.Fill.Kind := TBrushKind.Solid;
        Bmp.Canvas.Fill.Color := AFgColor;
        Bmp.Canvas.FillText(R, GlyphText, False, 1, [], TTextAlign.Center, TTextAlign.Leading);
        if FContrast > 0 then
          Bmp.Canvas.FillText(R, GlyphText, False, cContrastPassOpacity[FContrast], [],
            TTextAlign.Center, TTextAlign.Leading);
      finally
        Bmp.Canvas.RestoreState(SaveState);
      end;
    finally
      Bmp.Canvas.EndScene;
    end;
  end;

  Result.Bitmap := Bmp;
  Result.SrcRect := RectF(PX, PY, PX + W, PY + H);
  FAtlasMap.Add(Key, Result);
end;

function CyrillicPangram: string;
{ Съешь же ещё этих мягких французских булок }
begin
  Result :=
    WideChar($0421) + WideChar($044A) + WideChar($0435) + WideChar($0448) + WideChar($044C) + ' ' +
    WideChar($0436) + WideChar($0435) + ' ' +
    WideChar($0435) + WideChar($0449) + WideChar($0451) + ' ' +
    WideChar($044D) + WideChar($0442) + WideChar($0438) + WideChar($0445) + ' ' +
    WideChar($043C) + WideChar($044F) + WideChar($0433) + WideChar($043A) + WideChar($0438) + WideChar($0445) + ' ' +
    WideChar($0444) + WideChar($0440) + WideChar($0430) + WideChar($043D) + WideChar($0446) +
    WideChar($0443) + WideChar($0437) + WideChar($0441) + WideChar($043A) + WideChar($0438) + WideChar($0445) + ' ' +
    WideChar($0431) + WideChar($0443) + WideChar($043B) + WideChar($043E) + WideChar($043A);
end;

constructor TTerminalRenderer.Create;
begin
  inherited Create;
  GEdgeBordersDrawn := True;
  FFrames[0] := TBitmap.Create;
  FFrames[1] := TBitmap.Create;
  FFrontIndex := 0;
  FFontName := PreferMonoFontFamily;
  FFontFamily := FFontName;
  FBaseFontSize := 14;
  FZoom := 1.0;
  FCols := 0;
  FRows := 0;
  FCellWidth := 8;
  FCellHeight := 16;
  FSceneScale := 1.0;
  FDefaultFg := TAlphaColorRec.Lightgray;
  FDefaultBg := $FF000080;
  FGlyphCache := TGlyphCache.Create;
  FNeedRebuildBuffer := True;
  FFullRedrawNeeded := True;
end;

destructor TTerminalRenderer.Destroy;
begin
  FGlyphCache.Free;
  FFrames[0].Free;
  FFrames[1].Free;
  inherited Destroy;
end;

function TTerminalRenderer.FrontFrame: TBitmap;
begin
  Result := FFrames[FFrontIndex];
end;

function TTerminalRenderer.BackFrame: TBitmap;
begin
  Result := FFrames[1 - FFrontIndex];
end;

procedure TTerminalRenderer.FlipFrames;
begin
  FFrontIndex := 1 - FFrontIndex;
end;

procedure TTerminalRenderer.EnsureFrameSize(AWidth, AHeight: Integer);
var
  I: Integer;
  Frame: TBitmap;
begin
  for I := 0 to 1 do
  begin
    Frame := FFrames[I];
    if (Frame.Width <> AWidth) or (Frame.Height <> AHeight) then
    begin
      Frame.SetSize(AWidth, AHeight);
      FNeedRebuildBuffer := True;
      FFullRedrawNeeded := True;
    end;
    if Frame.BitmapScale <> FSceneScale then
    begin
      Frame.BitmapScale := FSceneScale;
      FNeedRebuildBuffer := True;
      FFullRedrawNeeded := True;
    end;
  end;
end;

function TTerminalRenderer.EffectiveFontSize: Single;
begin
  Result := EnsureRange(FBaseFontSize * FZoom, 8.0, 48.0);
  // Whole device pixels: a fractional size (11 pt = 14.67 px, or any size at
  // 125% / 150% scaling) gives strokes of uneven weight.
  if FSnapFontSize and (FSceneScale > 0) then
    Result := Max(Round(Result * FSceneScale), 1) / FSceneScale;
end;

procedure TTerminalRenderer.CalculateCellMetrics(ACanvas: TCanvas);
var
  Layout: TTextLayout;
  R: TRectF;
  InkTop, InkBottom, Extra, EffSize: Single;
  InkKey, MetricsKey: string;
begin
  if FSceneScale <= 0 then
    FSceneScale := 1.0;
  EffSize := EffectiveFontSize;
  MetricsKey := Format('%s|%g|%g|%d|%d|%d|%d', [FFontName, EffSize, FSceneScale,
    Ord(FLineSpacing), FCellWidthExtra, FCellHeightExtra, Ord(Assigned(ACanvas))]);
  if MetricsKey = FMetricsKey then
    Exit;

  Layout := TTextLayoutManager.DefaultTextLayout.Create;
  try
    Layout.BeginUpdate;
    try
      Layout.Font.Family := FFontName;
      Layout.Font.Size := EffSize;
      Layout.WordWrap := False;
      Layout.HorizontalAlign := TTextAlign.Leading;
      Layout.VerticalAlign := TTextAlign.Leading;
      Layout.Text := 'W';
    finally
      Layout.EndUpdate;
    end;
    R := Layout.TextRect;
    FCellWidth := Max(R.Width, 1);
    FCellHeight := Max(R.Height, 1);
    // Prefer canvas metrics when available (more accurate on some backends)
    if Assigned(ACanvas) then
    begin
      ACanvas.Font.Family := FFontName;
      ACanvas.Font.Size := EffSize;
      FCellWidth := Max(ACanvas.TextWidth('M'), FCellWidth);
      FCellHeight := Max(ACanvas.TextHeight('Wyg'), FCellHeight);
    end;
  finally
    Layout.Free;
  end;
  // Natural glyph advance (before snapping). Box-drawing glyphs fill
  // this advance, which is usually fractional (e.g. 7.7 px).
  FGlyphAdvW := Max(FCellWidth, 1);
  FGlyphAdvH := Max(FCellHeight, 1);

  // Snap cell size to whole DEVICE pixels. The height also has to hold the
  // font's real ink: some fonts (Ubuntu Mono) draw descenders below the
  // reported line height, which would cut 1 px off g/j/p/q/y/[/]/_.
  FCellWidth := (Max(Round(FCellWidth * FSceneScale), 1) + FCellWidthExtra) / FSceneScale;
  InkKey := Format('%s|%g|%g|%g|%g', [FFontName, EffSize, FSceneScale,
    FGlyphAdvW, FGlyphAdvH]);
  if InkKey <> FInkKey then
  begin
    FInkOk := MeasureInk(FGlyphAdvH, FInkTop, FInkBottom);
    FInkKey := InkKey;
  end;
  InkTop := FInkTop;
  InkBottom := FInkBottom;
  if not FInkOk then
  begin
    InkTop := 0;
    InkBottom := FGlyphAdvH;
  end;
  if FLineSpacing then
    Extra := EffSize * cLineSpacingEm
  else
    Extra := 0;
  Extra := Extra + FCellHeightExtra / FSceneScale;
  FCellHeight := FitGlyphLine(FGlyphAdvH, InkTop, InkBottom, FSceneScale, FGlyphTop, Extra);
  FMetricsKey := MetricsKey;
  FFullRedrawNeeded := True;
end;

function TTerminalRenderer.MeasureInk(ALineH: Single; out AInkTop, AInkBottom: Single): Boolean;
const
  // Tallest ascenders/accents and deepest descenders, Latin and Cyrillic:
  // W A-ring E-acute g j p q y [ ] | _ ( ) { } Yo Short-I De Tse Shcha ef u.
  cInkProbe = 'W'#$00C5#$00C9'gjpqy[]|_(){}'#$0401#$0419#$0414#$0426#$0429#$0444#$0443;
  cAlphaMin = 24; // ~10% coverage: fainter AA fringe may be cut, unnoticed
var
  Bmp: TBitmap;
  Data: TBitmapData;
  Pad, Slot: Single;
  X, Y, I, TopRow, BottomRow: Integer;
begin
  Result := False;
  AInkTop := 0;
  AInkBottom := 0;
  // Same scale, font and FillText call as the glyph cache, one char per slot:
  // a whole-string line can sit on a different baseline (mixed-script runs),
  // which misjudged Ubuntu Mono's descenders by a pixel. The line top sits
  // Pad below the bitmap top so ink above the line is caught too; Pad is a
  // whole device pixel like the glyph top (FitGlyphLine), since the baseline
  // snaps to the pixel grid and a fractional Pad shifted the ink by a pixel.
  Pad := Max(Ceil(ALineH * FSceneScale), 1) / FSceneScale;
  Slot := Max(FGlyphAdvW, 1) * 2;
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(Max(Ceil(Length(cInkProbe) * Slot * FSceneScale), 1),
      Max(Ceil(4 * Pad * FSceneScale), 1));
    Bmp.BitmapScale := FSceneScale;
    if not Bmp.Canvas.BeginScene then
      Exit;
    try
      Bmp.Canvas.Clear($00000000);
      Bmp.Canvas.Font.Family := FFontName;
      Bmp.Canvas.Font.Size := EffectiveFontSize;
      Bmp.Canvas.Fill.Kind := TBrushKind.Solid;
      Bmp.Canvas.Fill.Color := TAlphaColorRec.White;
      for I := 1 to Length(cInkProbe) do
        Bmp.Canvas.FillText(RectF((I - 1) * Slot, Pad, I * Slot, 4 * Pad),
          string(cInkProbe[I]), False, 1, [], TTextAlign.Center, TTextAlign.Leading);
    finally
      Bmp.Canvas.EndScene;
    end;
    TopRow := MaxInt;
    BottomRow := -1;
    if not Bmp.Map(TMapAccess.Read, Data) then
      Exit;
    try
      for Y := 0 to Bmp.Height - 1 do
        for X := 0 to Bmp.Width - 1 do
          if TAlphaColorRec(Data.GetPixel(X, Y)).A >= cAlphaMin then
          begin
            if Y < TopRow then
              TopRow := Y;
            BottomRow := Y;
            Break; // the rest of this row adds nothing
          end;
    finally
      Bmp.Unmap(Data);
    end;
    if BottomRow < 0 then
      Exit;
    AInkTop := TopRow / FSceneScale - Pad;
    AInkBottom := (BottomRow + 1) / FSceneScale - Pad;
    Result := True;
  finally
    Bmp.Free;
  end;
end;

procedure TTerminalRenderer.RecalcGridDimensions(AClientWidth, AClientHeight: Single);
var
  NewCols, NewRows, I: Integer;
begin
  NewCols := Max(Trunc(AClientWidth / FCellWidth), 1);
  NewRows := Max(Trunc(AClientHeight / FCellHeight), 1);
  if (NewCols <> FCols) or (NewRows <> FRows) or (Length(FGrid) <> NewRows) then
  begin
    FCols := NewCols;
    FRows := NewRows;
    AllocTerminalGrid(FGrid, FCols, FRows);
    ClearTerminalGrid(FGrid, FDefaultFg, FDefaultBg);
    SetLength(FXLeft, FCols + 1);
    for I := 0 to FCols do
      FXLeft[I] := I * FCellWidth;
    SetLength(FYTop, FRows + 1);
    for I := 0 to FRows do
      FYTop[I] := I * FCellHeight;
    if Assigned(FOnCompose) then
      FOnCompose(FGrid, FCols, FRows)
    else
      FillDemoContent;
    FNeedRebuildBuffer := True;
    FFullRedrawNeeded := True;
  end;
end;

procedure TTerminalRenderer.Recompose;
begin
  if (FCols < 1) or (FRows < 1) then
    Exit;
  ClearTerminalGrid(FGrid, FDefaultFg, FDefaultBg);
  if Assigned(FOnCompose) then
    FOnCompose(FGrid, FCols, FRows)
  else
    FillDemoContent;
  // Rasterized by the next Draw, once per painted frame: a held key's
  // repeats between two frames cost one raster, not one each. Rasterizing
  // here would keep the message queue busy and starve WM_PAINT.
  FNeedRebuildBuffer := True;
end;

procedure TTerminalRenderer.Resize(AWidth, AHeight: Single; ACanvas: TCanvas);
var
  BufW, BufH: Integer;
begin
  CalculateCellMetrics(ACanvas);
  RecalcGridDimensions(AWidth, AHeight);
  BufW := Max(Round(AWidth * FSceneScale), 1);
  BufH := Max(Round(AHeight * FSceneScale), 1);
  EnsureFrameSize(BufW, BufH);
  Present;
end;

procedure TTerminalRenderer.SetSceneScale(AScale: Single; AClientWidth, AClientHeight: Single;
  ACanvas: TCanvas);
begin
  if AScale <= 0 then
    AScale := 1.0;
  if SameValue(AScale, FSceneScale) then
    Exit;
  FSceneScale := AScale;
  FCols := 0;
  FRows := 0;
  Resize(AClientWidth, AClientHeight, ACanvas);
end;

procedure TTerminalRenderer.SetLineSpacing(AOn: Boolean; AClientWidth,
  AClientHeight: Single; ACanvas: TCanvas);
begin
  if AOn = FLineSpacing then
    Exit;
  FLineSpacing := AOn;
  FCols := 0;
  FRows := 0;
  Resize(AClientWidth, AClientHeight, ACanvas);
end;

procedure TTerminalRenderer.SetSnapFontSize(AOn: Boolean; AClientWidth,
  AClientHeight: Single; ACanvas: TCanvas);
begin
  if AOn = FSnapFontSize then
    Exit;
  FSnapFontSize := AOn;
  FGlyphCache.Clear;
  FCols := 0;
  FRows := 0;
  Resize(AClientWidth, AClientHeight, ACanvas);
end;

procedure TTerminalRenderer.SetCellExtra(AWidth, AHeight: Integer; AClientWidth,
  AClientHeight: Single; ACanvas: TCanvas);
begin
  AWidth := ClampCellExtra(AWidth);
  AHeight := ClampCellExtra(AHeight);
  if (AWidth = FCellWidthExtra) and (AHeight = FCellHeightExtra) then
    Exit;
  FCellWidthExtra := AWidth;
  FCellHeightExtra := AHeight;
  FGlyphCache.Clear;
  FCols := 0;
  FRows := 0;
  Resize(AClientWidth, AClientHeight, ACanvas);
end;

procedure TTerminalRenderer.SetTextContrast(ALevel: Integer; AClientWidth,
  AClientHeight: Single; ACanvas: TCanvas);
begin
  ALevel := ClampTextContrast(ALevel);
  if ALevel = FTextContrast then
    Exit;
  FTextContrast := ALevel;
  FGlyphCache.Contrast := ALevel;
  FCols := 0;
  FRows := 0;
  Resize(AClientWidth, AClientHeight, ACanvas);
end;

procedure TTerminalRenderer.SetZoom(AZoom: Single; AClientWidth, AClientHeight: Single;
  ACanvas: TCanvas);
begin
  FZoom := ClampDisplayZoom(AZoom);
  FCols := 0;
  FRows := 0;
  Resize(AClientWidth, AClientHeight, ACanvas);
end;

procedure TTerminalRenderer.SetFont(const AFontName: string; ABaseSize: Single;
  AClientWidth, AClientHeight: Single; ACanvas: TCanvas;
  const AFallbackFont: string);
var
  Name, Fallback: string;
  Size: Single;
begin
  Name := ResolveMonospaceFontFamily(AFontName);
  Size := ClampDisplayFontSize(ABaseSize);
  Fallback := Trim(AFallbackFont);
  if (Fallback <> '') and (SameText(Fallback, Name) or not FontFamilyInstalled(Fallback)) then
    Fallback := '';
  if SameText(Name, FFontName) and SameText(Fallback, FFallbackFont) and
     SameValue(Size, FBaseFontSize) then
    Exit;
  FFontName := Name;
  FFallbackFont := Fallback;
  if Fallback = '' then
    FFontFamily := Name
  else
    FFontFamily := Name + ',' + Fallback;
  FBaseFontSize := Size;
  FGlyphCache.Clear;
  FCols := 0;
  FRows := 0;
  Resize(AClientWidth, AClientHeight, ACanvas);
end;

procedure TTerminalRenderer.AdjustZoom(ADelta: Single; AClientWidth, AClientHeight: Single;
  ACanvas: TCanvas);
begin
  SetZoom(FZoom + ADelta, AClientWidth, AClientHeight, ACanvas);
end;

procedure TTerminalRenderer.Invalidate;
begin
  FNeedRebuildBuffer := True;
  FFullRedrawNeeded := True;
end;

procedure TTerminalRenderer.Present;
begin
  if FNeedRebuildBuffer then
    RenderGridToBitmap;
end;

procedure TTerminalRenderer.FillDemoContent;
var
  X, Y: Integer;
  Line: string;
  Fg, Bg, Accent, Border: TAlphaColor;
begin
  if (FCols < 2) or (FRows < 2) then
    Exit;

  Fg := FDefaultFg;
  Bg := FDefaultBg;
  Accent := TAlphaColorRec.Yellow;
  Border := TAlphaColorRec.White;
  ClearTerminalGrid(FGrid, Fg, Bg);

  // Unicode double-line box (code points - UTF-8 char literals are string in DCC)
  FGrid[0][0] := TCharCell.Make(WideChar($2554), Border, Bg);
  FGrid[0][FCols - 1] := TCharCell.Make(WideChar($2557), Border, Bg);
  FGrid[FRows - 1][0] := TCharCell.Make(WideChar($255A), Border, Bg);
  FGrid[FRows - 1][FCols - 1] := TCharCell.Make(WideChar($255D), Border, Bg);
  for X := 1 to FCols - 2 do
  begin
    FGrid[0][X] := TCharCell.Make(WideChar($2550), Border, Bg);
    FGrid[FRows - 1][X] := TCharCell.Make(WideChar($2550), Border, Bg);
  end;
  for Y := 1 to FRows - 2 do
  begin
    FGrid[Y][0] := TCharCell.Make(WideChar($2551), Border, Bg);
    FGrid[Y][FCols - 1] := TCharCell.Make(WideChar($2551), Border, Bg);
  end;

  PutTerminalText(FGrid, 2, 1, 'MTN2 Terminal Renderer  v0.1.1', Accent, Bg, [ccaBold]);
  PutTerminalText(FGrid, 2, 3, 'Latin:  The quick brown fox jumps over the lazy dog', Fg, Bg);
  // Built from code points so display does not depend on source ANSI codepage
  PutTerminalText(FGrid, 2, 4, 'Cyrillic: ' + CyrillicPangram, Fg, Bg);
  PutTerminalText(FGrid, 2, 5,
    'ASCII box: +---+---+    Unicode: ' +
    WideChar($250C) + WideChar($2500) + WideChar($252C) + WideChar($2500) + WideChar($2510) + '  ' +
    WideChar($251C) + WideChar($2500) + WideChar($253C) + WideChar($2500) + WideChar($2524) + '  ' +
    WideChar($2514) + WideChar($2500) + WideChar($2534) + WideChar($2500) + WideChar($2518),
    Fg, Bg);
  PutTerminalText(FGrid, 2, 7, Format('Grid: %d x %d cells | Zoom: %.0f%% | Font: %s %.1f',
    [FCols, FRows, FZoom * 100, FFontName, EffectiveFontSize]), Accent, Bg);
  PutTerminalText(FGrid, 2, 9, 'Zoom: Ctrl + MouseWheel   Reset: Ctrl+0', Fg, Bg);
  PutTerminalText(FGrid, 2, 10, 'Resize the window to change Cols x Rows (dynamic grid).', Fg, Bg);

  if FRows > 14 then
  begin
    Line := '';
    for X := 0 to Min(FCols - 5, 62) do
      Line := Line + Char(Ord(' ') + (X mod 95));
    PutTerminalText(FGrid, 2, 12, 'Charset: ' + Line, Fg, Bg);
  end;
end;

// Classify a Unicode box-drawing char into stroke weights per direction.
function ClassifyBoxChar(Ch: Char; out N, S, E, W: Integer): Boolean;
begin
  N := 0; S := 0; E := 0; W := 0;
  case Word(Ch) of
    $2500: begin E := 1; W := 1; end;                     // ─
    $2502: begin N := 1; S := 1; end;                     // │
    $250C: begin S := 1; E := 1; end;                     // ┌
    $2510: begin S := 1; W := 1; end;                     // ┐
    $2514: begin N := 1; E := 1; end;                     // └
    $2518: begin N := 1; W := 1; end;                     // ┘
    $251C: begin N := 1; S := 1; E := 1; end;             // ├
    $2524: begin N := 1; S := 1; W := 1; end;             // ┤
    $252C: begin S := 1; E := 1; W := 1; end;             // ┬
    $2534: begin N := 1; E := 1; W := 1; end;             // ┴
    $253C: begin N := 1; S := 1; E := 1; W := 1; end;     // ┼
    $2550: begin E := 2; W := 2; end;                     // ═
    $2551: begin N := 2; S := 2; end;                     // ║
    $2554: begin S := 2; E := 2; end;                     // ╔
    $2557: begin S := 2; W := 2; end;                     // ╗
    $255A: begin N := 2; E := 2; end;                     // ╚
    $255D: begin N := 2; W := 2; end;                     // ╝
    $255F: begin N := 2; S := 2; E := 1; end;             // ╟
    $2562: begin N := 2; S := 2; W := 1; end;             // ╢
    $2564: begin S := 1; E := 2; W := 2; end;             // dbl-h tee, single down
    $2560: begin N := 2; S := 2; E := 2; end;             // ╠
    $2563: begin N := 2; S := 2; W := 2; end;             // ╣
    $2566: begin S := 2; E := 2; W := 2; end;             // ╦
    $2569: begin N := 2; E := 2; W := 2; end;             // ╩
    $256C: begin N := 2; S := 2; E := 2; W := 2; end;     // ╬
  else
    Exit(False);
  end;
  Result := True;
end;

procedure TTerminalRenderer.DrawBoxGlyph(ACanvas: TCanvas; ACol, ARow,
  N, S, E, W: Integer; AColor: TAlphaColor);
var
  Sc: Single;
  L, T, R, B, CXd, CYd: Integer;
  tDev, offDev, half: Integer;
  minCellDev: Single;

  procedure FillDev(l1, t1, r1, b1: Integer);
  begin
    if r1 <= l1 then r1 := l1 + 1;
    if b1 <= t1 then b1 := t1 + 1;
    ACanvas.FillRect(RectF(l1 / Sc, t1 / Sc, r1 / Sc, b1 / Sc), 0, 0, [], 1);
  end;

  procedure StrokeH(x0, x1, cy, weight: Integer);
  begin
    if weight = 1 then
      FillDev(x0, cy - half, x1, cy - half + tDev)
    else if weight = 2 then
    begin
      FillDev(x0, cy - offDev - half, x1, cy - offDev - half + tDev);
      FillDev(x0, cy + offDev - half, x1, cy + offDev - half + tDev);
    end;
  end;

  procedure StrokeV(y0, y1, cx, weight: Integer);
  begin
    if weight = 1 then
      FillDev(cx - half, y0, cx - half + tDev, y1)
    else if weight = 2 then
    begin
      FillDev(cx - offDev - half, y0, cx - offDev - half + tDev, y1);
      FillDev(cx + offDev - half, y0, cx + offDev - half + tDev, y1);
    end;
  end;

begin
  Sc := FSceneScale;
  if Sc <= 0 then
    Sc := 1.0;
  ACanvas.Fill.Kind := TBrushKind.Solid;
  ACanvas.Fill.Color := AColor;

  L := Round(ACol * FCellWidth * Sc);
  T := Round(ARow * FCellHeight * Sc);
  R := Round((ACol + 1) * FCellWidth * Sc);
  B := Round((ARow + 1) * FCellHeight * Sc);
  CXd := (L + R) div 2;
  CYd := (T + B) div 2;

  minCellDev := Min(R - L, B - T);
  tDev := Max(1, Round(minCellDev * 0.11));
  half := tDev div 2;
  offDev := tDev;

  if (W > 0) and (E > 0) and (W = E) then
    StrokeH(L, R, CYd, W)
  else
  begin
    if W > 0 then StrokeH(L, CXd + half, CYd, W);
    if E > 0 then StrokeH(CXd - half, R, CYd, E);
  end;

  if (N > 0) and (S > 0) and (N = S) then
    StrokeV(T, B, CXd, N)
  else
  begin
    if N > 0 then StrokeV(T, CYd + half, CXd, N);
    if S > 0 then StrokeV(CYd - half, B, CXd, S);
  end;
end;

procedure TTerminalRenderer.RenderGridToBitmap;
var
  T0: Int64;
begin
  if not Assigned(FOnRasterized) then
  begin
    RasterizeGrid;
    Exit;
  end;
  T0 := TStopwatch.GetTimeStamp;
  RasterizeGrid;
  FOnRasterized(TStopwatch.GetTimeStamp - T0);
end;

function TTerminalRenderer.RowDiffersFromPrev(AY: Integer): Boolean;
var
  X, Count: Integer;
  CurRow, PrevRow: TTerminalRow;
begin
  if (AY < 0) or (AY >= Length(FGrid)) or (AY >= Length(FPrevGrid)) then
    Exit(True);
  CurRow := FGrid[AY];
  PrevRow := FPrevGrid[AY];
  if Length(CurRow) <> Length(PrevRow) then
    Exit(True);
  Count := Min(FCols, Length(CurRow));
  if Count <= 0 then
    Exit(False);
  // Byte-equal rows are identical; only mismatching rows fall back to field checks.
  if CompareMem(@CurRow[0], @PrevRow[0], Count * SizeOf(TCharCell)) then
    Exit(False);
  for X := 0 to Count - 1 do
    if not SameCharCell(CurRow[X], PrevRow[X]) then
      Exit(True);
  Result := False;
end;

procedure TTerminalRenderer.SyncPrevRow(AY: Integer);
var
  Len: Integer;
begin
  if (AY < 0) or (AY >= Length(FGrid)) then
    Exit;
  if Length(FPrevGrid) <> Length(FGrid) then
    SetLength(FPrevGrid, Length(FGrid));
  Len := Length(FGrid[AY]);
  if Length(FPrevGrid[AY]) <> Len then
    SetLength(FPrevGrid[AY], Len);
  if Len > 0 then
    Move(FGrid[AY][0], FPrevGrid[AY][0], Len * SizeOf(TCharCell));
end;

procedure TTerminalRenderer.PaintRowBackground(ACanvas: TCanvas; AY: Integer;
  AFillDefault: Boolean);
var
  X, RunX, LastX: Integer;
  Row: TTerminalRow;
  RunBg: TAlphaColor;
begin
  Row := FGrid[AY];
  LastX := Min(FCols, Length(Row)) - 1;
  X := 0;
  while X <= LastX do
  begin
    RunBg := Row[X].BgColor;
    RunX := X + 1;
    while (RunX <= LastX) and (Row[RunX].BgColor = RunBg) do
      Inc(RunX);
    if AFillDefault then
    begin
      if (RunBg and $FF000000) <> 0 then
        ACanvas.Fill.Color := RunBg
      else
        ACanvas.Fill.Color := FDefaultBg;
      ACanvas.FillRect(RectF(FXLeft[X], FYTop[AY], FXLeft[RunX], FYTop[AY + 1]),
        0, 0, [], 1);
    end
    else if (RunBg <> FDefaultBg) and ((RunBg and $FF000000) <> 0) then
    begin
      ACanvas.Fill.Color := RunBg;
      ACanvas.FillRect(RectF(FXLeft[X], FYTop[AY], FXLeft[RunX], FYTop[AY + 1]),
        0, 0, [], 1);
    end;
    X := RunX;
  end;
end;

procedure TTerminalRenderer.PaintWideGlyph(ACanvas: TCanvas;
  X, Y: Integer; const ACell: TCharCell; ALow: Char);
var
  Style: TFontStyles;
  Glyph: TGlyphAtlasSlot;
begin
  // No italic slant: a wide glyph fills its two cells.
  Style := [];
  if ccaBold in ACell.Attributes then
    Include(Style, TFontStyle.fsBold);
  Glyph := FGlyphCache.GetAtlasGlyph(ACell.CharValue, ACell.FgColor, Style,
    True, ALow);
  if Assigned(Glyph.Bitmap) and (Glyph.SrcRect.Width > 0) and (Glyph.SrcRect.Height > 0) then
    ACanvas.DrawBitmap(Glyph.Bitmap, Glyph.SrcRect,
      RectF(FXLeft[X], FYTop[Y], FXLeft[X + 2], FYTop[Y + 1]), 1.0, True);
end;

function TTerminalRenderer.PaintShellIcon(ACanvas: TCanvas;
  const ARow: TTerminalRow; X, Y, ALastX: Integer): Integer;
var
  Cell: TCharCell;
  IconBmp: TBitmap;
  IconSpan: Integer;
  Sz, PadX, PadY, ReservedW, RowH: Single;
begin
  Result := X;
  Cell := ARow[X];
  IconBmp := ShellIconBitmap(Cell.IconId);
  if IconBmp = nil then
    Exit;
  IconSpan := 1;
  while (X + IconSpan <= ALastX) and (IconSpan < cShellIconCells) and
        (ARow[X + IconSpan].IconId = 0) and
        (ARow[X + IconSpan].CharValue = ' ') and
        (ARow[X + IconSpan].BgColor = Cell.BgColor) do
    Inc(IconSpan);

  ReservedW := FXLeft[X + IconSpan] - FXLeft[X];
  RowH := FYTop[Y + 1] - FYTop[Y];

  Sz := Min(ReservedW - 1, RowH - 2);
  if (IconBmp.Width > 0) and (Sz > IconBmp.Width) then
    Sz := Max(IconBmp.Width, RowH - 2);
  if Sz < 4 then
    Sz := RowH;

  PadX := (ReservedW - Sz) * 0.5;
  PadY := (RowH - Sz) * 0.5;
  ACanvas.DrawBitmap(IconBmp, RectF(0, 0, IconBmp.Width, IconBmp.Height),
    RectF(FXLeft[X] + PadX, FYTop[Y] + PadY,
      FXLeft[X] + PadX + Sz, FYTop[Y] + PadY + Sz),
    1.0, False);
  Result := X + IconSpan;
end;

procedure TTerminalRenderer.PaintHalfBlock(ACanvas: TCanvas;
  X, Y: Integer; const ACell: TCharCell);
var
  CellRect: TRectF;
begin
  // Fills the half-cell (button shadows); font glyphs leave gaps.
  ACanvas.Fill.Kind := TBrushKind.Solid;
  ACanvas.Fill.Color := ACell.FgColor;
  if ACell.CharValue = chLowerHalf then
    CellRect := RectF(FXLeft[X], FYTop[Y] + FCellHeight * 0.5,
      FXLeft[X + 1], FYTop[Y + 1])
  else
    CellRect := RectF(FXLeft[X], FYTop[Y],
      FXLeft[X + 1], FYTop[Y] + FCellHeight * 0.5);
  ACanvas.FillRect(CellRect, 0, 0, [], 1);
end;

function TTerminalRenderer.PaintBoxHRun(ACanvas: TCanvas;
  const ARow: TTerminalRow; X, Y, ALastX: Integer): Integer;
var
  Ch: Char;
  Color: TAlphaColor;
  Sc, minCellDev: Single;
  L, T, R, B, CYd, tDev, offDev, half, Weight: Integer;
begin
  Ch := ARow[X].CharValue;
  Color := ARow[X].FgColor;
  if Ch = chBoxH then
    Weight := 1
  else
    Weight := 2;
  Result := X + 1;
  while (Result <= ALastX) and (ARow[Result].IconId = 0) and
        (ARow[Result].CharValue = Ch) and (ARow[Result].FgColor = Color) do
    Inc(Result);

  Sc := FSceneScale;
  if Sc <= 0 then
    Sc := 1.0;
  ACanvas.Fill.Kind := TBrushKind.Solid;
  ACanvas.Fill.Color := Color;

  L := Round(X * FCellWidth * Sc);
  T := Round(Y * FCellHeight * Sc);
  R := Round(Result * FCellWidth * Sc);
  B := Round((Y + 1) * FCellHeight * Sc);
  CYd := (T + B) div 2;
  minCellDev := Min(Round((X + 1) * FCellWidth * Sc) - L, B - T);
  tDev := Max(1, Round(minCellDev * 0.11));
  half := tDev div 2;
  offDev := tDev;

  if Weight = 1 then
    ACanvas.FillRect(RectF(L / Sc, (CYd - half) / Sc, R / Sc, (CYd - half + tDev) / Sc),
      0, 0, [], 1)
  else
  begin
    ACanvas.FillRect(RectF(L / Sc, (CYd - offDev - half) / Sc, R / Sc, (CYd - offDev - half + tDev) / Sc),
      0, 0, [], 1);
    ACanvas.FillRect(RectF(L / Sc, (CYd + offDev - half) / Sc, R / Sc, (CYd + offDev - half + tDev) / Sc),
      0, 0, [], 1);
  end;
end;

function TTerminalRenderer.PaintTextRun(ACanvas: TCanvas;
  const ARow: TTerminalRow; X, Y, ALastX: Integer): Integer;
var
  I, BN, BS, BE, BW, Code: Integer;
  RunFg: TAlphaColor;
  RunAttr: TCharCellAttributes;
  Style: TFontStyles;
  Glyph: TGlyphAtlasSlot;
  DestRect: TRectF;
  PadPx: Single;
  Ch: Char;
  Slot: PGlyphAsciiAtlasSlot;
begin
  // Contiguous characters of the same color and style form a run.
  // ccaInsertCaret is a post-glyph overlay and must not split the run.
  RunFg := ARow[X].FgColor;
  RunAttr := ARow[X].Attributes - [ccaInsertCaret];
  Result := X;
  while Result <= ALastX do
  begin
    Ch := ARow[Result].CharValue;
    if (Result < ALastX) and IsUtf16Pair(Ch, ARow[Result + 1].CharValue) then
      Break;
    if (ARow[Result].IconId > 0) or (ARow[Result].FgColor <> RunFg) or
       ((ARow[Result].Attributes - [ccaInsertCaret]) <> RunAttr) or
       (Ch <= #32) or
       (Ch = chLowerHalf) or (Ch = chUpperHalf) or
       ((Ch >= #$2500) and ClassifyBoxChar(Ch, BN, BS, BE, BW)) then
      Break;
    Inc(Result);
  end;
  if Result = X then
    Exit;

  Style := [];
  if ccaBold in RunAttr then
    Include(Style, TFontStyle.fsBold);
  if ccaItalic in RunAttr then
    Include(Style, TFontStyle.fsItalic);
  PadPx := 0;
  if TFontStyle.fsItalic in Style then
    PadPx := ItalicGlyphPadDev(FCellWidth, FSceneScale) / FSceneScale;

  Slot := FGlyphCache.AcquireAsciiAtlasSlot(RunFg, Style);
  for I := X to Result - 1 do
  begin
    Ch := ARow[I].CharValue;
    Code := Ord(Ch);
    if (Code >= 33) and (Code <= 126) then
    begin
      Glyph := Slot^.Entries[Code];
      if Glyph.Bitmap = nil then
      begin
        Glyph := FGlyphCache.GetAtlasGlyph(Ch, RunFg, Style);
        Slot := FGlyphCache.AcquireAsciiAtlasSlot(RunFg, Style);
        Slot^.Entries[Code] := Glyph;
      end;
    end
    else
      Glyph := FGlyphCache.GetAtlasGlyph(Ch, RunFg, Style);
    if Assigned(Glyph.Bitmap) and (Glyph.SrcRect.Width > 0) and (Glyph.SrcRect.Height > 0) then
    begin
      DestRect := RectF(FXLeft[I] - PadPx, FYTop[Y], FXLeft[I + 1] + PadPx, FYTop[Y + 1]);
      ACanvas.DrawBitmap(Glyph.Bitmap, Glyph.SrcRect, DestRect, 1.0, True);
    end;
  end;
end;

procedure TTerminalRenderer.PaintRowGlyphs(ACanvas: TCanvas; AY: Integer);
var
  X, LastX, Next: Integer;
  BN, BS, BE, BW: Integer;
  Row: TTerminalRow;
  Ch: Char;
begin
  Row := FGrid[AY];
  LastX := Min(FCols, Length(Row)) - 1;
  X := 0;
  while X <= LastX do
  begin
    Ch := Row[X].CharValue;

    if (X < LastX) and (Row[X].IconId = 0) and (Ch > ' ') and
       ((ccaWide in Row[X].Attributes) or IsUtf16Pair(Ch, Row[X + 1].CharValue)) then
    begin
      PaintWideGlyph(ACanvas, X, AY, Row[X], Row[X + 1].CharValue);
      Inc(X, 2);
      Continue;
    end;

    if Row[X].IconId > 0 then
    begin
      Next := PaintShellIcon(ACanvas, Row, X, AY, LastX);
      if Next > X then
      begin
        X := Next;
        Continue;
      end;
    end;

    if Ch <= ' ' then
    begin
      Inc(X);
      Continue;
    end;

    if (Ch = chLowerHalf) or (Ch = chUpperHalf) then
    begin
      PaintHalfBlock(ACanvas, X, AY, Row[X]);
      Inc(X);
      Continue;
    end;

    if (Ch = chBoxH) or (Ch = chDblH) then
    begin
      X := PaintBoxHRun(ACanvas, Row, X, AY, LastX);
      Continue;
    end;

    if (Ch >= #$2500) and ClassifyBoxChar(Ch, BN, BS, BE, BW) then
    begin
      DrawBoxGlyph(ACanvas, X, AY, BN, BS, BE, BW, Row[X].FgColor);
      Inc(X);
      Continue;
    end;

    Next := PaintTextRun(ACanvas, Row, X, AY, LastX);
    if Next > X then
      X := Next
    else
      Inc(X);
  end;
end;

procedure TTerminalRenderer.PaintRowDecorations(ACanvas: TCanvas; AY: Integer;
  ASc: Single; AUlDev, ACaretDev: Integer);
var
  X, RunEnd, LastX, DevL, DevR, DevT, DevB, BoxT, EdgeCount, EIdx: Integer;
  Row: TTerminalRow;
  Attrs: TCharCellAttributes;
  Fg: TAlphaColor;
  EdgeBuf: TCellEdgeRectBuf;
begin
  Row := FGrid[AY];
  LastX := Min(FCols, Length(Row)) - 1;

  // Batched underline runs
  X := 0;
  while X <= LastX do
  begin
    if not (ccaUnderline in Row[X].Attributes) then
    begin
      Inc(X);
      Continue;
    end;
    Fg := Row[X].FgColor;
    RunEnd := X + 1;
    while (RunEnd <= LastX) and (ccaUnderline in Row[RunEnd].Attributes) and
          (Row[RunEnd].FgColor = Fg) do
      Inc(RunEnd);
    DevL := Round(FXLeft[X] * ASc);
    DevR := Round(FXLeft[RunEnd] * ASc);
    DevB := Round(FYTop[AY + 1] * ASc) - Max(1, Round(FCellHeight * ASc * 0.08));
    ACanvas.Fill.Color := Fg;
    ACanvas.FillRect(RectF(DevL / ASc, (DevB - AUlDev) / ASc, DevR / ASc, DevB / ASc),
      0, 0, [], 1);
    X := RunEnd;
  end;

  // Batched strikethrough runs
  X := 0;
  while X <= LastX do
  begin
    if not (ccaStrike in Row[X].Attributes) then
    begin
      Inc(X);
      Continue;
    end;
    Fg := Row[X].FgColor;
    RunEnd := X + 1;
    while (RunEnd <= LastX) and (ccaStrike in Row[RunEnd].Attributes) and
          (Row[RunEnd].FgColor = Fg) do
      Inc(RunEnd);
    DevL := Round(FXLeft[X] * ASc);
    DevR := Round(FXLeft[RunEnd] * ASc);
    DevT := Round((FYTop[AY] + FCellHeight * 0.55) * ASc);
    ACanvas.Fill.Color := Fg;
    ACanvas.FillRect(RectF(DevL / ASc, DevT / ASc, DevR / ASc, (DevT + AUlDev) / ASc),
      0, 0, [], 1);
    X := RunEnd;
  end;

  // Per-cell insert caret and edge borders
  for X := 0 to LastX do
  begin
    Attrs := Row[X].Attributes;
    if not (ccaInsertCaret in Attrs) and (Row[X].Edges = []) then
      Continue;
    DevL := Round(FXLeft[X] * ASc);

    if ccaInsertCaret in Attrs then
    begin
      DevT := Round(FYTop[AY] * ASc);
      DevB := Round(FYTop[AY + 1] * ASc);
      ACanvas.Fill.Color := InsertCaretColor(Row[X].BgColor);
      if GCaretUnderline then
      begin
        DevR := Round(FXLeft[X + 1] * ASc);
        ACanvas.FillRect(RectF(DevL / ASc,
          (DevB - Max(ACaretDev, Round(FCellHeight * ASc * 0.18))) / ASc,
          DevR / ASc, DevB / ASc), 0, 0, [], 1);
      end
      else
        ACanvas.FillRect(RectF(DevL / ASc, DevT / ASc, (DevL + ACaretDev) / ASc, DevB / ASc),
          0, 0, [], 1);
    end;

    if Row[X].Edges <> [] then
    begin
      ACanvas.Fill.Color := Row[X].EdgeColor;
      DevT := Round(AY * FCellHeight * ASc);
      DevB := Round((AY + 1) * FCellHeight * ASc);
      DevR := Round((X + 1) * FCellWidth * ASc);
      BoxT := Max(1, Round(Min(DevR - Round(X * FCellWidth * ASc), DevB - DevT) * 0.11));
      if Row[X].EdgeThick > 0 then
        BoxT := Row[X].EdgeThick * AUlDev;
      EdgeCount := FillCellEdgeRects(Row[X].Edges, DevL, Round(FYTop[AY] * ASc),
        Round(FXLeft[X + 1] * ASc), Round(FYTop[AY + 1] * ASc),
        BoxT, EdgeBuf, Row[X].EdgeSpan, (DevT + DevB) div 2);
      for EIdx := 0 to EdgeCount - 1 do
        ACanvas.FillRect(RectF(EdgeBuf[EIdx].Left / ASc, EdgeBuf[EIdx].Top / ASc,
          EdgeBuf[EIdx].Right / ASc, EdgeBuf[EIdx].Bottom / ASc), 0, 0, [], 1);
    end;
  end;
end;

procedure TTerminalRenderer.RasterizeGrid;
var
  Target: TBitmap;
  Canvas: TCanvas;
  RowCount, Y, DirtyCount, UlDev, CaretDev: Integer;
  DirtyRows: TArray<Boolean>;
  Sc, EffSize: Single;
  FullRedraw: Boolean;
begin
  RowCount := Min(FRows, Length(FGrid));
  FullRedraw := FFullRedrawNeeded or (FDefaultBg <> FPrevDefaultBg) or
    (Length(FPrevGrid) <> Length(FGrid));

  DirtyCount := 0;
  if not FullRedraw then
  begin
    SetLength(DirtyRows, RowCount);
    for Y := 0 to RowCount - 1 do
    begin
      DirtyRows[Y] := RowDiffersFromPrev(Y);
      if DirtyRows[Y] then
        Inc(DirtyCount);
    end;
    if DirtyCount = 0 then
    begin
      FNeedRebuildBuffer := False;
      Exit;
    end;
    // Full frame redraw when every row changed uses BackFrame + flip.
    if DirtyCount >= RowCount then
      FullRedraw := True;
  end;

  if FullRedraw then
    Target := BackFrame
  else
    Target := FrontFrame;

  if (Target.Width < 1) or (Target.Height < 1) then
    Exit;

  Sc := FSceneScale;
  if Sc <= 0 then
    Sc := 1.0;
  EffSize := EffectiveFontSize;
  FGlyphCache.EnsureSettings(FCellWidth, FCellHeight, Sc, FGlyphTop, FFontFamily, EffSize);
  UlDev := Max(1, Round(Sc));
  CaretDev := Max(2, Round(2 * Sc));

  if not Target.Canvas.BeginScene then
    Exit;
  try
    Canvas := Target.Canvas;
    if FullRedraw then
      Canvas.Clear(FDefaultBg);
    Canvas.Font.Family := FFontFamily;
    Canvas.Font.Size := EffSize;
    Canvas.Fill.Kind := TBrushKind.Solid;

    if FullRedraw then
    begin
      for Y := 0 to RowCount - 1 do
      begin
        PaintRowBackground(Canvas, Y, False);
        PaintRowGlyphs(Canvas, Y);
        PaintRowDecorations(Canvas, Y, Sc, UlDev, CaretDev);
        SyncPrevRow(Y);
      end;
    end
    else
    begin
      for Y := 0 to RowCount - 1 do
      begin
        if not DirtyRows[Y] then
          Continue;
        PaintRowBackground(Canvas, Y, True);
        PaintRowGlyphs(Canvas, Y);
        PaintRowDecorations(Canvas, Y, Sc, UlDev, CaretDev);
        SyncPrevRow(Y);
      end;
    end;
  finally
    Target.Canvas.EndScene;
  end;

  FGlyphCache.FlushRetired;
  if FullRedraw then
    FlipFrames;
  FPrevDefaultBg := FDefaultBg;
  FFullRedrawNeeded := False;
  FNeedRebuildBuffer := False;
end;

procedure TTerminalRenderer.Draw(ACanvas: TCanvas; const ADestRect: TRectF);
var
  Frame: TBitmap;
begin
  if FNeedRebuildBuffer then
    RenderGridToBitmap;
  Frame := FrontFrame;
  if (Frame.Width > 0) and (Frame.Height > 0) then
    ACanvas.DrawBitmap(Frame, RectF(0, 0, Frame.Width, Frame.Height),
      ADestRect, 1, True);
end;

end.

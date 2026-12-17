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

  /// <summary>One bitmap per (char, colour, style), rasterized at the scene
  /// scale in device pixels so it is blitted 1:1 onto the frame (a logical-size
  /// bitmap stretched to 125% came out blurry and uneven). The text line's top
  /// sits AGlyphTop below the cell top: the renderer picks it from the font's
  /// measured ink so descenders and accents stay inside the cell.</summary>
  TGlyphCache = class
  private
    FMap: TDictionary<TGlyphKey, TBitmap>;
    FFontName: string;
    FFontSize: Single;
    FCellW: Single;
    FCellH: Single;
    FScale: Single;
    FGlyphTop: Single;
    FContrast: Integer;
    procedure SetContrast(ALevel: Integer);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    /// <summary>0 = off; 1..3 draw the glyph a second time with growing
    /// opacity, which fills in the faint anti-aliased fringe: thin light text
    /// on a dark background reads firmer. Changing it clears the cache.</summary>
    property Contrast: Integer read FContrast write SetContrast;
    /// <summary>AWide: the bitmap spans two cells (a CJK character); ACellW is
    /// still the width of one cell.</summary>
    function GetGlyph(const ACh: Char; AFgColor: TAlphaColor; AStyle: TFontStyles;
      ACellW, ACellH, AScale, AGlyphTop: Single; const AFontName: string;
      AFontSize: Single; AWide: Boolean = False; ALow: Char = #0): TBitmap;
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
    FInkTop, FInkBottom: Single;
    FInkOk: Boolean;
    FSceneScale: Single;
    FNeedRebuildBuffer: Boolean;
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
    procedure RenderGridToBitmap;
    procedure RasterizeGrid;
    procedure PaintBackgrounds(ACanvas: TCanvas);
    procedure PaintWideGlyph(ACanvas: TCanvas; const AMatrix: TMatrix;
      X, Y: Integer; const ACell: TCharCell; ALow: Char);
    function PaintShellIcon(ACanvas: TCanvas; const AMatrix: TMatrix;
      const ARow: TTerminalRow; X, Y, ALastX: Integer): Integer;
    procedure PaintHalfBlock(ACanvas: TCanvas; const AMatrix: TMatrix;
      X, Y: Integer; const ACell: TCharCell);
    function PaintTextRun(ACanvas: TCanvas; const ARow: TTerminalRow;
      X, Y, ALastX: Integer): Integer;
    procedure PaintGlyphs(ACanvas: TCanvas);
    procedure PaintDecorations(ACanvas: TCanvas);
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
  FFontName := '';
  FFontSize := 0;
  FCellW := 0;
  FCellH := 0;
end;

destructor TGlyphCache.Destroy;
begin
  Clear;
  FMap.Free;
  inherited Destroy;
end;

procedure TGlyphCache.SetContrast(ALevel: Integer);
begin
  ALevel := EnsureRange(ALevel, 0, 3);
  if ALevel = FContrast then
    Exit;
  FContrast := ALevel;
  Clear;
end;

procedure TGlyphCache.Clear;
var
  Pair: TPair<TGlyphKey, TBitmap>;
begin
  for Pair in FMap do
    Pair.Value.Free;
  FMap.Clear;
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
var
  Key: TGlyphKey;
  GlyphText: string;
  Bmp: TBitmap;
  W, H, PadDev, Margin: Integer;
  Emoji: Boolean;
  Source: TBitmap;
  R: TRectF;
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

  FillChar(Key, SizeOf(Key), 0);
  Key.Ch := Ord(ACh);
  if IsUtf16Pair(ACh, ALow) then
    Key.Ch := $10000 + ((Ord(ACh) - $D800) shl 10) + Ord(ALow) - $DC00;
  Key.FgColor := AFgColor;
  Key.Style := AStyle;
  Key.Wide := AWide;

  if FMap.TryGetValue(Key, Result) then
    Exit;

  // CJK text brings thousands of distinct glyphs.
  if FMap.Count > 4096 then
    Clear;

  // Device pixels: the cell is snapped to them, so this is exactly the size
  // of the glyph's DestRect on the frame.
  W := Max(Round(ACellW * AScale), 1);
  if AWide then
    W := W * 2;
  H := Max(Round(ACellH * AScale), 1);
  PadDev := 0;
  if TFontStyle.fsItalic in AStyle then
    PadDev := ItalicGlyphPadDev(ACellW, AScale);
  W := W + 2 * PadDev;

  GlyphText := ACh;
  if Key.Ch > $FFFF then
    GlyphText := GlyphText + ALow;
  Emoji := (Key.Ch >= $1F300) and (Key.Ch <= $1FAFF);
  Bmp := TBitmap.Create;
  if Emoji then
  begin
    // Emoji fonts have their own baseline. Leave room on all sides for the ink.
    Margin := Max(1, Ceil(AFontSize * AScale));
    Bmp.SetSize(4 * Margin, 4 * Margin);
    R := RectF(0, Margin / AScale, Bmp.Width / AScale, Bmp.Height / AScale);
  end
  else
  begin
    Bmp.SetSize(W, H);
    // A tall layout rect keeps FillText from dropping a line at the cell edge.
    R := RectF(0, AGlyphTop, W / AScale, AGlyphTop + 3 * ACellH);
  end;
  Bmp.BitmapScale := AScale;
  if Bmp.Canvas.BeginScene then
  begin
    try
      Bmp.Canvas.Clear($00000000);
      if Emoji and FontFamilyInstalled('Segoe UI Emoji') then
        Bmp.Canvas.Font.Family := 'Segoe UI Emoji'
      else
        Bmp.Canvas.Font.Family := AFontName;
      Bmp.Canvas.Font.Size := AFontSize;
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
  Result := Bmp;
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
    end;
    if Frame.BitmapScale <> FSceneScale then
    begin
      Frame.BitmapScale := FSceneScale;
      FNeedRebuildBuffer := True;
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
  InkTop, InkBottom, Extra: Single;
  InkKey: string;
begin
  Layout := TTextLayoutManager.DefaultTextLayout.Create;
  try
    Layout.BeginUpdate;
    try
      Layout.Font.Family := FFontName;
      Layout.Font.Size := EffectiveFontSize;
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
      ACanvas.Font.Size := EffectiveFontSize;
      FCellWidth := Max(ACanvas.TextWidth('M'), FCellWidth);
      FCellHeight := Max(ACanvas.TextHeight('Wyg'), FCellHeight);
    end;
  finally
    Layout.Free;
  end;
  // Natural glyph advance (before snapping). Box-drawing glyphs fill exactly
  // this advance, which is usually fractional (e.g. 7.7 px).
  FGlyphAdvW := Max(FCellWidth, 1);
  FGlyphAdvH := Max(FCellHeight, 1);

  // Snap cell size to whole DEVICE pixels. The height also has to hold the
  // font's real ink: some fonts (Ubuntu Mono) draw descenders below the
  // reported line height, which would cut 1 px off g/j/p/q/y/[/]/_.
  if FSceneScale <= 0 then
    FSceneScale := 1.0;
  FCellWidth := (Max(Round(FCellWidth * FSceneScale), 1) + FCellWidthExtra) / FSceneScale;
  InkKey := Format('%s|%g|%g|%g|%g', [FFontName, EffectiveFontSize, FSceneScale,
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
    Extra := EffectiveFontSize * cLineSpacingEm
  else
    Extra := 0;
  Extra := Extra + FCellHeightExtra / FSceneScale;
  FCellHeight := FitGlyphLine(FGlyphAdvH, InkTop, InkBottom, FSceneScale, FGlyphTop, Extra);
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

procedure TTerminalRenderer.PaintBackgrounds(ACanvas: TCanvas);
var
  X, Y, RunX, LastX: Integer;
  Row: TTerminalRow;
  RunBg: TAlphaColor;
begin
  // Backgrounds are aligned to physical pixels (crisp cell borders).
  for Y := 0 to Min(FRows, Length(FGrid)) - 1 do
  begin
    Row := FGrid[Y];
    LastX := Min(FCols, Length(Row)) - 1;
    X := 0;
    while X <= LastX do
    begin
      RunBg := Row[X].BgColor;
      RunX := X + 1;
      while (RunX <= LastX) and (Row[RunX].BgColor = RunBg) do
        Inc(RunX);
      if (RunBg <> FDefaultBg) and ((RunBg and $FF000000) <> 0) then
      begin
        ACanvas.Fill.Color := RunBg;
        ACanvas.FillRect(RectF(FXLeft[X], FYTop[Y], FXLeft[RunX], FYTop[Y + 1]),
          0, 0, [], 1);
      end;
      X := RunX;
    end;
  end;
end;

procedure TTerminalRenderer.PaintWideGlyph(ACanvas: TCanvas;
  const AMatrix: TMatrix; X, Y: Integer; const ACell: TCharCell; ALow: Char);
var
  Style: TFontStyles;
  GlyphBmp: TBitmap;
begin
  // No italic slant: a wide glyph fills its two cells exactly.
  Style := [];
  if ccaBold in ACell.Attributes then
    Include(Style, TFontStyle.fsBold);
  GlyphBmp := FGlyphCache.GetGlyph(ACell.CharValue, ACell.FgColor, Style,
    FCellWidth, FCellHeight, FSceneScale, FGlyphTop, FFontFamily,
    EffectiveFontSize, True, ALow);
  ACanvas.SetMatrix(AMatrix);
  if Assigned(GlyphBmp) and (GlyphBmp.Width > 0) and (GlyphBmp.Height > 0) then
    ACanvas.DrawBitmap(GlyphBmp, RectF(0, 0, GlyphBmp.Width, GlyphBmp.Height),
      RectF(FXLeft[X], FYTop[Y], FXLeft[X + 2], FYTop[Y + 1]), 1.0, True);
end;

function TTerminalRenderer.PaintShellIcon(ACanvas: TCanvas;
  const AMatrix: TMatrix; const ARow: TTerminalRow; X, Y, ALastX: Integer): Integer;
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
  ACanvas.SetMatrix(AMatrix);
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
  const AMatrix: TMatrix; X, Y: Integer; const ACell: TCharCell);
var
  CellRect: TRectF;
begin
  // Fills the exact half-cell (button shadows); font glyphs leave gaps.
  ACanvas.SetMatrix(AMatrix);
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

function TTerminalRenderer.PaintTextRun(ACanvas: TCanvas;
  const ARow: TTerminalRow; X, Y, ALastX: Integer): Integer;
var
  I, BN, BS, BE, BW: Integer;
  RunFg: TAlphaColor;
  RunAttr: TCharCellAttributes;
  Style: TFontStyles;
  GlyphBmp: TBitmap;
  DestRect: TRectF;
  PadPx: Single;
  Sub: TCharCell;
begin
  // Contiguous characters of the same color and style form a run.
  // ccaInsertCaret is a post-glyph overlay and must not split the run.
  RunFg := ARow[X].FgColor;
  RunAttr := ARow[X].Attributes - [ccaInsertCaret];
  Result := X;
  while Result <= ALastX do
  begin
    Sub := ARow[Result];
    if (Result < ALastX) and IsUtf16Pair(Sub.CharValue, ARow[Result + 1].CharValue) then
      Break;
    if (Sub.IconId > 0) or (Sub.FgColor <> RunFg) or
       ((Sub.Attributes - [ccaInsertCaret]) <> RunAttr) or
       (Sub.CharValue <= #32) or
       (Sub.CharValue = chLowerHalf) or (Sub.CharValue = chUpperHalf) or
       ((Sub.CharValue >= #$2500) and ClassifyBoxChar(Sub.CharValue, BN, BS, BE, BW)) then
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

  for I := X to Result - 1 do
  begin
    GlyphBmp := FGlyphCache.GetGlyph(ARow[I].CharValue, RunFg, Style,
      FCellWidth, FCellHeight, FSceneScale, FGlyphTop, FFontFamily,
      EffectiveFontSize);
    if Assigned(GlyphBmp) and (GlyphBmp.Width > 0) and (GlyphBmp.Height > 0) then
    begin
      DestRect := RectF(FXLeft[I] - PadPx, FYTop[Y], FXLeft[I + 1] + PadPx, FYTop[Y + 1]);
      ACanvas.DrawBitmap(GlyphBmp, RectF(0, 0, GlyphBmp.Width, GlyphBmp.Height),
        DestRect, 1.0, True);
    end;
  end;
end;

procedure TTerminalRenderer.PaintGlyphs(ACanvas: TCanvas);
var
  X, Y, LastX, Next: Integer;
  BN, BS, BE, BW: Integer;
  Row: TTerminalRow;
  Cell: TCharCell;
  SavedMatrix: TMatrix;
begin
  SavedMatrix := ACanvas.Matrix;
  for Y := 0 to Min(FRows, Length(FGrid)) - 1 do
  begin
    Row := FGrid[Y];
    LastX := Min(FCols, Length(Row)) - 1;
    X := 0;
    while X <= LastX do
    begin
      Cell := Row[X];

      if (X < LastX) and (Cell.IconId = 0) and (Cell.CharValue > ' ') and
         ((ccaWide in Cell.Attributes) or IsUtf16Pair(Cell.CharValue, Row[X + 1].CharValue)) then
      begin
        PaintWideGlyph(ACanvas, SavedMatrix, X, Y, Cell, Row[X + 1].CharValue);
        Inc(X, 2);
        Continue;
      end;

      if Cell.IconId > 0 then
      begin
        Next := PaintShellIcon(ACanvas, SavedMatrix, Row, X, Y, LastX);
        if Next > X then
        begin
          X := Next;
          Continue;
        end;
      end;

      if Cell.CharValue <= ' ' then
      begin
        Inc(X);
        Continue;
      end;

      if (Cell.CharValue = chLowerHalf) or (Cell.CharValue = chUpperHalf) then
      begin
        PaintHalfBlock(ACanvas, SavedMatrix, X, Y, Cell);
        Inc(X);
        Continue;
      end;

      if (Cell.CharValue >= #$2500) and ClassifyBoxChar(Cell.CharValue, BN, BS, BE, BW) then
      begin
        ACanvas.SetMatrix(SavedMatrix);
        DrawBoxGlyph(ACanvas, X, Y, BN, BS, BE, BW, Cell.FgColor);
        Inc(X);
        Continue;
      end;

      Next := PaintTextRun(ACanvas, Row, X, Y, LastX);
      if Next > X then
        X := Next
      else
        Inc(X);
    end;
  end;
  ACanvas.SetMatrix(SavedMatrix);
end;

procedure TTerminalRenderer.PaintDecorations(ACanvas: TCanvas);
var
  X, Y, LastX, DevL, DevR, DevT, DevB, UlDev, CaretDev, BoxT: Integer;
  Sc: Single;
  Row: TTerminalRow;
  Attrs: TCharCellAttributes;
  EdgeRect: TRect;
begin
  Sc := FSceneScale;
  if Sc <= 0 then
    Sc := 1.0;
  ACanvas.Fill.Kind := TBrushKind.Solid;
  UlDev := Max(1, Round(Sc));
  CaretDev := Max(2, Round(2 * Sc));

  for Y := 0 to Min(FRows, Length(FGrid)) - 1 do
  begin
    Row := FGrid[Y];
    LastX := Min(FCols, Length(Row)) - 1;
    for X := 0 to LastX do
    begin
      Attrs := Row[X].Attributes;
      if (Attrs * [ccaUnderline, ccaStrike, ccaInsertCaret] = []) and
         (Row[X].Edges = []) then
        Continue;
      DevL := Round(FXLeft[X] * Sc);

      // Underline (Markdown links, ANSI SGR 4): a 1 CSS-px bar in the glyph
      // colour just above the cell's bottom edge, spaces included so a
      // multi-word link reads as one underlined run.
      if ccaUnderline in Attrs then
      begin
        DevR := Round(FXLeft[X + 1] * Sc);
        DevB := Round(FYTop[Y + 1] * Sc) - Max(1, Round(FCellHeight * Sc * 0.08));
        ACanvas.Fill.Color := Row[X].FgColor;
        ACanvas.FillRect(RectF(DevL / Sc, (DevB - UlDev) / Sc, DevR / Sc, DevB / Sc),
          0, 0, [], 1);
      end;

      // Strikethrough (Markdown ~~text~~): a 1 CSS-px bar in the glyph colour
      // through the middle of the cell, spaces included.
      if ccaStrike in Attrs then
      begin
        DevR := Round(FXLeft[X + 1] * Sc);
        DevT := Round((FYTop[Y] + FCellHeight * 0.55) * Sc);
        ACanvas.Fill.Color := Row[X].FgColor;
        ACanvas.FillRect(RectF(DevL / Sc, DevT / Sc, DevR / Sc, (DevT + UlDev) / Sc),
          0, 0, [], 1);
      end;

      // Insert caret (2 CSS-px bar at the left edge of the marked cell), drawn
      // after glyphs so space cells still get a caret.
      if ccaInsertCaret in Attrs then
      begin
        DevT := Round(FYTop[Y] * Sc);
        DevB := Round(FYTop[Y + 1] * Sc);
        ACanvas.Fill.Color := InsertCaretColor(Row[X].BgColor);
        if GCaretUnderline then
        begin
          DevR := Round(FXLeft[X + 1] * Sc);
          ACanvas.FillRect(RectF(DevL / Sc,
            (DevB - Max(CaretDev, Round(FCellHeight * Sc * 0.18))) / Sc,
            DevR / Sc, DevB / Sc), 0, 0, [], 1);
        end
        else
          ACanvas.FillRect(RectF(DevL / Sc, DevT / Sc, (DevL + CaretDev) / Sc, DevB / Sc),
            0, 0, [], 1);
      end;

      // Edge lines along the outer sides of the cell, over its text; the cell's
      // own pixels, so neighbouring cells' lines meet without gaps.
      if Row[X].Edges <> [] then
      begin
        ACanvas.Fill.Color := Row[X].EdgeColor;
        DevT := Round(Y * FCellHeight * Sc);
        DevB := Round((Y + 1) * FCellHeight * Sc);
        DevR := Round((X + 1) * FCellWidth * Sc);
        // The box-drawing line weight and middle line of DrawBoxGlyph.
        BoxT := Max(1, Round(Min(DevR - Round(X * FCellWidth * Sc), DevB - DevT) * 0.11));
        if Row[X].EdgeThick > 0 then
          BoxT := Row[X].EdgeThick * UlDev;
        for EdgeRect in CellEdgeRects(Row[X].Edges, DevL, Round(FYTop[Y] * Sc),
          Round(FXLeft[X + 1] * Sc), Round(FYTop[Y + 1] * Sc),
          BoxT, Row[X].EdgeSpan, (DevT + DevB) div 2) do
          ACanvas.FillRect(RectF(EdgeRect.Left / Sc, EdgeRect.Top / Sc,
            EdgeRect.Right / Sc, EdgeRect.Bottom / Sc), 0, 0, [], 1);
      end;
    end;
  end;
end;

procedure TTerminalRenderer.RasterizeGrid;
var
  Target: TBitmap;
  Canvas: TCanvas;
begin
  Target := BackFrame;
  if (Target.Width < 1) or (Target.Height < 1) then
    Exit;
  if not Target.Canvas.BeginScene then
    Exit;
  try
    Canvas := Target.Canvas;
    Canvas.Clear(FDefaultBg);
    Canvas.Font.Family := FFontFamily;
    Canvas.Font.Size := EffectiveFontSize;
    Canvas.Fill.Kind := TBrushKind.Solid;

    PaintBackgrounds(Canvas);
    PaintGlyphs(Canvas);
    PaintDecorations(Canvas);
  finally
    Target.Canvas.EndScene;
  end;

  FlipFrames;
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

unit TestTerminalRenderer;

{ uTerminalRenderer glyph cache: glyph bitmaps in device pixels (no stretch at
  125% / 150% scaling) and cell metrics that keep descenders inside the cell
  (Ubuntu Mono lost a pixel of g/j/p/q/y/[/]/_). }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestTerminalRenderer = class
  public
    [Test] procedure TestFitKeepsRoundedLineHeight;
    [Test] procedure TestFitGrowsForInk;
    [Test] procedure TestFitSnapsTopToDevicePixel;
    [Test] procedure TestGlyphBitmapIsDeviceSized;
    [Test] procedure TestItalicGlyphHasRoomForTheOverhang;
    [Test] procedure TestDescendersInsideCell;
    [Test] procedure TestLineSpacing;
    [Test] procedure TestSnapFontSize;
    [Test] procedure TestTextContrast;
    [Test] procedure TestCellExtra;
    [Test] procedure TestRecomposeRastersOncePerFrame;
    [Test] procedure TestEmojiFitsBothCellDimensions;
    [Test] procedure TestEmojiCacheUsesBothSurrogates;
    [Test] procedure TestWideGlyphBitmapSpansTwoCells;
    [Test] procedure TestEmojiAfterPlainTextInFrame;
    [Test] procedure TestWideCharacterFillsTwoCellsOfTheFrame;
    [Test] procedure TestFallbackFontJoinsTheFamilyList;
    [Test] procedure TestAtlasPacksDistinctGlyphsOnSharedPage;
  end;

implementation

uses
  System.SysUtils, System.Types, System.UITypes, System.Math,
  FMX.Types, FMX.Graphics,
  uTerminalTypes, uTerminalRenderer, uDisplaySettings;

// Total coverage of the glyph: how much ink there is, faint edge included.
function AlphaSum(ABmp: TBitmap): Int64;
var
  Data: TBitmapData;
  X, Y: Integer;
begin
  Result := 0;
  if ABmp.Map(TMapAccess.Read, Data) then
  try
    for Y := 0 to ABmp.Height - 1 do
      for X := 0 to ABmp.Width - 1 do
        Inc(Result, TAlphaColorRec(Data.GetPixel(X, Y)).A);
  finally
    ABmp.Unmap(Data);
  end;
end;

function SameF(A, B: Single): Boolean;
begin
  Result := Abs(A - B) < 0.001;
end;

function InkRows(ABmp: TBitmap): Integer;
var
  Data: TBitmapData;
  X, Y, T, B: Integer;
begin
  T := MaxInt;
  B := -1;
  if ABmp.Map(TMapAccess.Read, Data) then
  try
    for Y := 0 to ABmp.Height - 1 do
      for X := 0 to ABmp.Width - 1 do
        if TAlphaColorRec(Data.GetPixel(X, Y)).A > 40 then
        begin
          T := Min(T, Y);
          B := Max(B, Y);
        end;
  finally
    ABmp.Unmap(Data);
  end;
  if B < 0 then
    Result := 0
  else
    Result := B - T + 1;
end;

// The same glyph with nothing to clip it: its full ink height.
function FreeInkRows(const AFont: string; ASize, AScale: Single; ACh: Char): Integer;
var
  Bmp: TBitmap;
begin
  Bmp := TBitmap.Create(Round(80 * AScale), Round(160 * AScale));
  try
    Bmp.BitmapScale := AScale;
    if Bmp.Canvas.BeginScene then
    try
      Bmp.Canvas.Clear($00000000);
      Bmp.Canvas.Font.Family := AFont;
      Bmp.Canvas.Font.Size := ASize;
      Bmp.Canvas.Fill.Kind := TBrushKind.Solid;
      Bmp.Canvas.Fill.Color := TAlphaColorRec.White;
      Bmp.Canvas.FillText(RectF(0, 40, 80, 160), string(ACh), False, 1, [],
        TTextAlign.Center, TTextAlign.Leading);
    finally
      Bmp.Canvas.EndScene;
    end;
    Result := InkRows(Bmp);
  finally
    Bmp.Free;
  end;
end;

procedure TTestTerminalRenderer.TestFitKeepsRoundedLineHeight;
var
  H, Top: Single;
begin
  // Consolas 14: line 16.39, ink well inside it -> 16 px as before, centred.
  H := FitGlyphLine(16.39, 2, 15, 1.0, Top);
  Assert.IsTrue(SameF(H, 16), Format('cell height %g, want 16', [H]));
  Assert.IsTrue((Top + 2 >= 0) and (Top + 15 <= H), 'ink inside the cell');
  // Same at 125%: 16.39 * 1.25 = 20.49 -> 20 device px.
  H := FitGlyphLine(16.39, 2, 15, 1.25, Top);
  Assert.IsTrue(SameF(H * 1.25, 20), Format('device height %g, want 20', [H * 1.25]));
  // Float noise on an exact metric must not add a row.
  H := FitGlyphLine(16.0000019, 1, 15, 1.25, Top);
  Assert.IsTrue(SameF(H * 1.25, 20), Format('device height %g, want 20', [H * 1.25]));
end;

procedure TTestTerminalRenderer.TestFitGrowsForInk;
var
  H, Top: Single;
begin
  // Ubuntu Mono 12: line 13.45 rounds to 13, ink spans 1..14 (13.9 px).
  H := FitGlyphLine(13.45, 1, 14.9, 1.0, Top);
  Assert.IsTrue(SameF(H, 14), Format('cell height %g, want 14', [H]));
  Assert.IsTrue(Top + 1 >= -0.001, Format('top ink cut: top %g', [Top]));
  Assert.IsTrue(Top + 14.9 <= H + 0.001, Format('bottom ink cut: top %g', [Top]));
  // Ink above the line top (accent) pulls the line down.
  H := FitGlyphLine(16, -1.5, 15, 1.0, Top);
  Assert.IsTrue(SameF(H, 17), Format('cell height %g, want 17', [H]));
  Assert.IsTrue(Top >= 1.5 - 0.001, Format('accent cut: top %g', [Top]));
end;

procedure TTestTerminalRenderer.TestFitSnapsTopToDevicePixel;
var
  H, Top, Dev: Single;
  Scale: Single;
begin
  for Scale in [1.0, 1.25, 1.5, 1.75, 2.0] do
  begin
    H := FitGlyphLine(16.39, 0.7, 15.3, Scale, Top);
    Dev := Top * Scale;
    Assert.IsTrue(Abs(Dev - Round(Dev)) < 0.01,
      Format('scale %g: top %g is not on a device pixel', [Scale, Top]));
    Dev := H * Scale;
    Assert.IsTrue(Abs(Dev - Round(Dev)) < 0.01,
      Format('scale %g: height %g is not whole device pixels', [Scale, H]));
    Assert.IsTrue((Top + 0.7 >= -0.001) and (Top + 15.3 <= H + 0.001),
      Format('scale %g: ink outside the cell', [Scale]));
  end;
end;

procedure TTestTerminalRenderer.TestGlyphBitmapIsDeviceSized;
var
  R: TTerminalRenderer;
  Cache: TGlyphCache;
  Measure, Glyph: TBitmap;
  Scale: Single;
begin
  for Scale in [1.0, 1.25, 1.5, 2.0] do
  begin
    Measure := TBitmap.Create(16, 16);
    R := TTerminalRenderer.Create;
    Cache := TGlyphCache.Create;
    try
      R.SetSceneScale(Scale, 500, 150, Measure.Canvas);
      R.SetFont('Consolas', 14, 500, 150, Measure.Canvas);
      Glyph := Cache.GetGlyph('g', TAlphaColorRec.White, [], R.CellWidth, R.CellHeight,
        Scale, R.GlyphTop, R.FontName, 14);
      // Exactly the cell's size on the frame: blitted 1:1, never stretched.
      Assert.IsTrue(Round(R.CellWidth * Scale) = Glyph.Width,
        Format('scale %g: glyph width', [Scale]));
      Assert.IsTrue(Round(R.CellHeight * Scale) = Glyph.Height,
        Format('scale %g: glyph height', [Scale]));
      Assert.IsTrue(SameF(Glyph.BitmapScale, Scale), Format('scale %g: bitmap scale', [Scale]));
      Assert.IsTrue(InkRows(Glyph) > 0, Format('scale %g: glyph drawn', [Scale]));
    finally
      Cache.Free;
      R.Free;
      Measure.Free;
    end;
  end;
end;

procedure TTestTerminalRenderer.TestItalicGlyphHasRoomForTheOverhang;
var
  R: TTerminalRenderer;
  Cache: TGlyphCache;
  Measure, Plain, Slanted: TBitmap;
  Scale: Single;
  Pad: Integer;
begin
  for Scale in [1.0, 1.25, 2.0] do
  begin
    Measure := TBitmap.Create(16, 16);
    R := TTerminalRenderer.Create;
    Cache := TGlyphCache.Create;
    try
      R.SetSceneScale(Scale, 500, 150, Measure.Canvas);
      R.SetFont('Consolas', 14, 500, 150, Measure.Canvas);
      Plain := Cache.GetGlyph('f', TAlphaColorRec.White, [], R.CellWidth, R.CellHeight,
        Scale, R.GlyphTop, R.FontName, 14);
      Slanted := Cache.GetGlyph('f', TAlphaColorRec.White, [TFontStyle.fsItalic], R.CellWidth,
        R.CellHeight, Scale, R.GlyphTop, R.FontName, 14);
      Pad := ItalicGlyphPadDev(R.CellWidth, Scale);
      Assert.IsTrue(Pad >= 2, Format('scale %g: some room', [Scale]));
      Assert.IsTrue(Slanted.Width = Plain.Width + 2 * Pad,
        Format('scale %g: the italic bitmap is wider by the pad on both sides', [Scale]));
      Assert.IsTrue(Slanted.Height = Plain.Height, Format('scale %g: same height', [Scale]));
      Assert.IsTrue(InkRows(Slanted) > 0, Format('scale %g: italic glyph drawn', [Scale]));
    finally
      Cache.Free;
      R.Free;
      Measure.Free;
    end;
  end;
end;

procedure TTestTerminalRenderer.TestDescendersInsideCell;
const
  cFont = 'Ubuntu Mono';
  cDescenders = 'gjpqy[]|_';
var
  R: TTerminalRenderer;
  Cache: TGlyphCache;
  Measure, Glyph: TBitmap;
  Size: Single;
  Ch: Char;
  Clipped: string;
begin
  if not FontFamilyInstalled(cFont) then
  begin
    Assert.Pass(cFont + ' not installed');
    Exit;
  end;
  Clipped := '';
  // Sizes where centring the glyph in a line-high box cuts the bottom row.
  for Size in [12.0, 18.0, 20.0] do
  begin
    Measure := TBitmap.Create(16, 16);
    R := TTerminalRenderer.Create;
    Cache := TGlyphCache.Create;
    try
      R.SetFont(cFont, Size, 500, 150, Measure.Canvas);
      for Ch in cDescenders do
      begin
        Glyph := Cache.GetGlyph(Ch, TAlphaColorRec.White, [], R.CellWidth, R.CellHeight,
          1.0, R.GlyphTop, R.FontName, Size);
        if InkRows(Glyph) < FreeInkRows(cFont, Size, 1.0, Ch) then
          Clipped := Clipped + Format(' %s@%g', [Ch, Size]);
      end;
    finally
      Cache.Free;
      R.Free;
      Measure.Free;
    end;
  end;
  Assert.IsTrue(Clipped = '', 'clipped:' + Clipped);
end;

procedure TTestTerminalRenderer.TestLineSpacing;
const
  cFont = 'Cascadia Mono';
var
  R: TTerminalRenderer;
  Measure: TBitmap;
  H, Top, Plain, Spaced, TopPlain, TopSpaced: Single;
begin
  // Extra height is added and split: the line stays centred.
  H := FitGlyphLine(17.04, 1, 17, 1.0, Top, 2.2);
  Assert.IsTrue(SameF(H, 19), Format('17.04 + 2.2 -> 19 rows of pixels, got %g', [H]));
  Assert.IsTrue(Top >= 0.99, Format('gap above the text too, top %g', [Top]));

  if not FontFamilyInstalled(cFont) then
  begin
    Assert.Pass(cFont + ' not installed');
    Exit;
  end;
  Measure := TBitmap.Create(16, 16);
  R := TTerminalRenderer.Create;
  try
    // 11 pt as Windows Terminal (and Far in it) uses by default.
    R.SetFont(cFont, 11 * 96 / 72, 500, 150, Measure.Canvas);
    Plain := R.CellHeight;
    TopPlain := R.GlyphTop;
    R.SetLineSpacing(True, 500, 150, Measure.Canvas);
    Spaced := R.CellHeight;
    TopSpaced := R.GlyphTop;
    Assert.IsTrue(SameF(Plain, 17), Format('off: %g, want 17', [Plain]));
    Assert.IsTrue(SameF(Spaced, 19), Format('on: %g, want 19 (Windows Terminal)', [Spaced]));
    Assert.IsTrue(TopSpaced > TopPlain, 'text moved down into the middle');
    R.SetLineSpacing(False, 500, 150, Measure.Canvas);
    Assert.IsTrue(SameF(R.CellHeight, Plain), 'off again: back to the plain height');
  finally
    R.Free;
    Measure.Free;
  end;
end;

// Input recomposes the grid many times between two frames (a held arrow key);
// only the painted frame rasterizes it, once.
procedure TTestTerminalRenderer.TestSnapFontSize;
const
  cScale = 1.25;
var
  R: TTerminalRenderer;
  Measure: TBitmap;
begin
  Measure := TBitmap.Create(16, 16);
  R := TTerminalRenderer.Create;
  try
    R.SetSceneScale(cScale, 500, 150, Measure.Canvas);
    // 11 pt = 14.67 px: 18.33 device pixels at 125%.
    R.SetFont('Consolas', 11 * 96 / 72, 500, 150, Measure.Canvas);
    Assert.IsTrue(Abs(R.GlyphFontSize * cScale - Round(R.GlyphFontSize * cScale)) > 0.01,
      'without snapping the size is fractional in device pixels');
    R.SetSnapFontSize(True, 500, 150, Measure.Canvas);
    Assert.IsTrue(Abs(R.GlyphFontSize * cScale - Round(R.GlyphFontSize * cScale)) < 0.001,
      'with snapping the size is whole device pixels');
    Assert.IsTrue(Abs(R.GlyphFontSize * cScale - 18) < 0.001, '18.33 rounds to 18');
    R.SetSnapFontSize(False, 500, 150, Measure.Canvas);
    Assert.IsTrue(Abs(R.GlyphFontSize - 11 * 96 / 72) < 0.001, 'snapping off gives the size back');
  finally
    R.Free;
    Measure.Free;
  end;
end;

procedure TTestTerminalRenderer.TestCellExtra;
const
  cScale = 1.25;
var
  R: TTerminalRenderer;
  Measure: TBitmap;
  W0, H0, DevW, DevH: Single;
begin
  Measure := TBitmap.Create(16, 16);
  R := TTerminalRenderer.Create;
  try
    R.SetSceneScale(cScale, 500, 150, Measure.Canvas);
    R.SetFont('Consolas', 14, 500, 150, Measure.Canvas);
    W0 := R.CellWidth;
    H0 := R.CellHeight;
    R.SetCellExtra(3, 2, 500, 150, Measure.Canvas);
    DevW := R.CellWidth * cScale - W0 * cScale;
    DevH := R.CellHeight * cScale - H0 * cScale;
    Assert.IsTrue(Abs(DevW - 3) < 0.01, 'the cell is 3 device pixels wider');
    Assert.IsTrue(Abs(R.CellHeight * cScale - Round(R.CellHeight * cScale)) < 0.01,
      'the row height stays whole device pixels');
    Assert.IsTrue((DevH >= 1) and (DevH <= 3), 'the row is taller by about 2 device pixels');
    Assert.AreEqual(3, R.CellWidthExtra, 'width extra kept');
    R.SetCellExtra(99, -4, 500, 150, Measure.Canvas);
    Assert.AreEqual(cDisplayMaxCellExtra, R.CellWidthExtra, 'width extra is clamped');
    Assert.AreEqual(0, R.CellHeightExtra, 'height extra is clamped');
    R.SetCellExtra(0, 0, 500, 150, Measure.Canvas);
    Assert.IsTrue(SameF(R.CellWidth, W0) and SameF(R.CellHeight, H0), 'zero is the font''s own cell');
  finally
    R.Free;
    Measure.Free;
  end;
end;

procedure TTestTerminalRenderer.TestTextContrast;
var
  R: TTerminalRenderer;
  Cache: TGlyphCache;
  Measure: TBitmap;
  Level: Integer;
  Sum, Prev: Int64;
begin
  Measure := TBitmap.Create(16, 16);
  R := TTerminalRenderer.Create;
  Cache := TGlyphCache.Create;
  try
    R.SetFont('Consolas', 14, 500, 150, Measure.Canvas);
    Prev := -1;
    for Level := 0 to 3 do
    begin
      Cache.Contrast := Level;
      Sum := AlphaSum(Cache.GetGlyph('e', TAlphaColorRec.White, [], R.CellWidth,
        R.CellHeight, 1.0, R.GlyphTop, R.FontName, 14));
      Assert.IsTrue(Sum > Prev, Format('contrast %d adds ink over the level below', [Level]));
      Prev := Sum;
    end;
    // Back to off: the cache was cleared, the glyph is the plain one again.
    Cache.Contrast := 0;
    Assert.IsTrue(AlphaSum(Cache.GetGlyph('e', TAlphaColorRec.White, [], R.CellWidth,
      R.CellHeight, 1.0, R.GlyphTop, R.FontName, 14)) < Prev, 'contrast off is the lightest');
  finally
    Cache.Free;
    R.Free;
    Measure.Free;
  end;
end;

procedure TTestTerminalRenderer.TestRecomposeRastersOncePerFrame;
var
  R: TTerminalRenderer;
  Measure, Target: TBitmap;
  Composed, Rastered, I: Integer;
begin
  Measure := TBitmap.Create(16, 16);
  Target := TBitmap.Create(500, 150);
  R := TTerminalRenderer.Create;
  try
    R.SetFont('Consolas', 14, 500, 150, Measure.Canvas);
    R.Resize(500, 150, Measure.Canvas);
    Composed := 0;
    Rastered := 0;
    R.OnCompose :=
      procedure(const AGrid: TTerminalGrid; ACols, ARows: Integer)
      begin
        Inc(Composed);
      end;
    R.OnRasterized :=
      procedure(AElapsedTicks: Int64)
      begin
        Inc(Rastered);
      end;
    for I := 1 to 10 do
      R.Recompose;
    Assert.AreEqual(10, Composed, 'every input recomposes the grid');
    Assert.AreEqual(0, Rastered, 'recompose alone rasterizes nothing');
    Assert.IsTrue(Target.Canvas.BeginScene, 'target canvas');
    try
      R.Draw(Target.Canvas, RectF(0, 0, 500, 150));
      Assert.AreEqual(1, Rastered, 'the frame rasterizes the grid once');
      R.Draw(Target.Canvas, RectF(0, 0, 500, 150));
      Assert.AreEqual(1, Rastered, 'an unchanged frame is not rasterized again');
    finally
      Target.Canvas.EndScene;
    end;
  finally
    R.Free;
    Target.Free;
    Measure.Free;
  end;
end;

procedure TTestTerminalRenderer.TestEmojiFitsBothCellDimensions;
const
  Faces = #$D83D#$DE00#$D83D#$DE03#$D83D#$DE04#$D83D#$DE01#$D83D#$DE06#$D83D#$DE05#$D83E#$DD23;
var
  Cache: TGlyphCache;
  Glyph: TBitmap;
  Scale: Single;
  I, X, Y, W, H: Integer;
  Data: TBitmapData;
  Ink: TRect;
  FullAlpha: Int64;
  Msg: string;
begin
  Cache := TGlyphCache.Create;
  try
    for Scale in [1.0, 1.25, 1.5, 2.0] do
      for I := 1 to Length(Faces) div 2 do
      begin
        Msg := Format('face %d, scale %g', [I, Scale]);
        Glyph := Cache.GetGlyph(Faces[2 * I - 1], TAlphaColorRec.White, [], 32, 64,
          Scale, 0, 'Consolas', 20, True, Faces[2 * I]);
        FullAlpha := AlphaSum(Glyph);
        Assert.IsTrue(FullAlpha > 0, Msg);
        Glyph := Cache.GetGlyph(Faces[2 * I - 1], TAlphaColorRec.White, [], 16, 28,
          Scale, 8, 'Consolas', 20, True, Faces[2 * I]);
        Assert.AreEqual(FullAlpha, AlphaSum(Glyph), 'full coverage ' + Msg);

        Glyph := Cache.GetGlyph(Faces[2 * I - 1], TAlphaColorRec.White, [], 9, 16,
          Scale, 0, 'Consolas', 20, True, Faces[2 * I]);
        W := Glyph.Width;
        H := Glyph.Height;
        Assert.AreEqual(2 * Round(9 * Scale), Int64(W), Msg);
        Assert.AreEqual(Round(16 * Scale), Int64(H), Msg);
        Ink := Rect(W, H, 0, 0);
        Assert.IsTrue(Glyph.Map(TMapAccess.Read, Data));
        try
          for Y := 0 to H - 1 do
            for X := 0 to W - 1 do
              if TAlphaColorRec(Data.GetPixel(X, Y)).A > 0 then
              begin
                Ink.Left := Min(Ink.Left, X);
                Ink.Top := Min(Ink.Top, Y);
                Ink.Right := Max(Ink.Right, X + 1);
                Ink.Bottom := Max(Ink.Bottom, Y + 1);
              end;
        finally
          Glyph.Unmap(Data);
        end;
        Assert.IsTrue((Ink.Width > 0) and (Ink.Height > 0), Msg);
        Assert.IsTrue(Abs(Ink.Left + Ink.Right - W) <= 1, 'horizontal centering ' + Msg);
        Assert.IsTrue(Abs(Ink.Top + Ink.Bottom - H) <= 1, 'vertical centering ' + Msg);
        if FontFamilyInstalled('Segoe UI Emoji') then
        begin
          Assert.IsTrue(Abs(Ink.Width - Ink.Height) <= 2, 'round face ' + Msg);
          Assert.IsTrue(Ink.Height >= H - 2, 'height limited ' + Msg);
          Glyph := Cache.GetGlyph(Faces[2 * I - 1], TAlphaColorRec.White, [], 7, 28,
            Scale, 0, 'Consolas', 20, True, Faces[2 * I]);
          Assert.IsTrue(Abs(InkRows(Glyph) - Glyph.Width) <= 2, 'width limited ' + Msg);
        end;
      end;
  finally
    Cache.Free;
  end;
end;

procedure TTestTerminalRenderer.TestEmojiCacheUsesBothSurrogates;
var
  Cache: TGlyphCache;
  Face, Tears: TBitmap;
begin
  Cache := TGlyphCache.Create;
  try
    Face := Cache.GetGlyph(#$D83D, TAlphaColorRec.White, [], 16, 36, 1, 0,
      'Consolas', 24, True, #$DE00);
    Tears := Cache.GetGlyph(#$D83D, TAlphaColorRec.White, [], 16, 36, 1, 0,
      'Consolas', 24, True, #$DE02);
    Assert.AreEqual(32, Face.Width);
    Assert.IsTrue(Face <> Tears);
    Assert.IsTrue(AlphaSum(Face) > 0);
    if FontFamilyInstalled('Segoe UI Emoji') then
      Assert.IsTrue(AlphaSum(Face) <> AlphaSum(Tears), 'distinct emoji glyphs');
  finally
    Cache.Free;
  end;
end;

procedure TTestTerminalRenderer.TestWideGlyphBitmapSpansTwoCells;
var
  R: TTerminalRenderer;
  Cache: TGlyphCache;
  Measure, Narrow, Wide: TBitmap;
  Scale: Single;
begin
  for Scale in [1.0, 1.5] do
  begin
    Measure := TBitmap.Create(16, 16);
    R := TTerminalRenderer.Create;
    Cache := TGlyphCache.Create;
    try
      R.SetSceneScale(Scale, 500, 150, Measure.Canvas);
      R.SetFont('Consolas', 14, 500, 150, Measure.Canvas);
      Narrow := Cache.GetGlyph(#$6F22, TAlphaColorRec.White, [], R.CellWidth, R.CellHeight,
        Scale, R.GlyphTop, R.FontName, 14);
      Wide := Cache.GetGlyph(#$6F22, TAlphaColorRec.White, [], R.CellWidth, R.CellHeight,
        Scale, R.GlyphTop, R.FontName, 14, True);
      Assert.AreEqual(2 * Narrow.Width, Wide.Width, Format('scale %g: two cells wide', [Scale]));
      Assert.AreEqual(Narrow.Height, Wide.Height, Format('scale %g: one cell high', [Scale]));
      Assert.IsTrue(InkRows(Wide) > 0, Format('scale %g: glyph drawn', [Scale]));
    finally
      Cache.Free;
      R.Free;
      Measure.Free;
    end;
  end;
end;

// Pixels of the frame inside a column span of one row that differ from the background.
function InkInColumns(AFrame: TBitmap; AX0, AX1, AY0, AY1: Integer): Integer;
var
  Data: TBitmapData;
  X, Y: Integer;
  Back: TAlphaColor;
begin
  Result := 0;
  if AFrame.Map(TMapAccess.Read, Data) then
  try
    Back := Data.GetPixel(0, 0);
    for Y := AY0 to AY1 - 1 do
      for X := AX0 to AX1 - 1 do
        if Data.GetPixel(X, Y) <> Back then
          Inc(Result);
  finally
    AFrame.Unmap(Data);
  end;
end;

procedure TTestTerminalRenderer.TestEmojiAfterPlainTextInFrame;
var
  R: TTerminalRenderer;
  Target: TBitmap;
  Data: TBitmapData;
  X, Y, CW, CH, Differences: Integer;
begin
  Target := TBitmap.Create(500, 150);
  R := TTerminalRenderer.Create;
  try
    R.SetFont('Consolas', 20, 500, 150, Target.Canvas);
    R.Resize(500, 150, Target.Canvas);
    R.OnCompose :=
      procedure(const AGrid: TTerminalGrid; ACols, ARows: Integer)
      begin
        PutGridText(AGrid, 1, 1, 'a'#$D83D#$DE00#$D83D#$DE02'b',
          TAlphaColorRec.White, TAlphaColorRec.Black);
      end;
    R.Recompose;
    Assert.IsTrue(Target.Canvas.BeginScene);
    try
      R.Draw(Target.Canvas, RectF(0, 0, 500, 150));
    finally
      Target.Canvas.EndScene;
    end;
    CW := Round(R.CellWidth);
    CH := Round(R.CellHeight);
    Assert.IsTrue(InkInColumns(Target, 2 * CW, 4 * CW, CH, 2 * CH) > 0);
    Differences := 0;
    Assert.IsTrue(Target.Map(TMapAccess.Read, Data));
    try
      for Y := CH to 2 * CH - 1 do
        for X := 2 * CW to 4 * CW - 1 do
          if Data.GetPixel(X, Y) <> Data.GetPixel(X + 2 * CW, Y) then
            Inc(Differences);
    finally
      Target.Unmap(Data);
    end;
    if FontFamilyInstalled('Segoe UI Emoji') then
      Assert.IsTrue(Differences > 0, 'adjacent emoji must not render as identical replacement pairs');
  finally
    R.Free;
    Target.Free;
  end;
end;

procedure TTestTerminalRenderer.TestWideCharacterFillsTwoCellsOfTheFrame;
var
  R: TTerminalRenderer;
  Measure, Target: TBitmap;
  CW, CH: Integer;
begin
  Measure := TBitmap.Create(16, 16);
  Target := TBitmap.Create(500, 150);
  R := TTerminalRenderer.Create;
  try
    R.SetFont('Consolas', 14, 500, 150, Measure.Canvas);
    R.Resize(500, 150, Measure.Canvas);
    R.OnCompose :=
      procedure(const AGrid: TTerminalGrid; ACols, ARows: Integer)
      begin
        DrawGridChar(AGrid, 2, 1, #$6F22, TAlphaColorRec.White, TAlphaColorRec.Black);
      end;
    R.Recompose;
    Assert.IsTrue(Target.Canvas.BeginScene, 'target canvas');
    try
      R.Draw(Target.Canvas, RectF(0, 0, 500, 150));
    finally
      Target.Canvas.EndScene;
    end;
    CW := Round(R.CellWidth);
    CH := Round(R.CellHeight);
    Assert.IsTrue(InkInColumns(Target, 2 * CW, 3 * CW, CH, 2 * CH) > 0, 'ink in the first cell');
    Assert.IsTrue(InkInColumns(Target, 3 * CW, 4 * CW, CH, 2 * CH) > 0, 'ink in the second cell');
    Assert.AreEqual(0, InkInColumns(Target, 0, 2 * CW, CH, 2 * CH), 'nothing to the left');
    Assert.AreEqual(0, InkInColumns(Target, 4 * CW, 8 * CW, CH, 2 * CH), 'nothing to the right');
  finally
    R.Free;
    Target.Free;
    Measure.Free;
  end;
end;

procedure TTestTerminalRenderer.TestFallbackFontJoinsTheFamilyList;
var
  R: TTerminalRenderer;
  Measure: TBitmap;
begin
  Measure := TBitmap.Create(16, 16);
  R := TTerminalRenderer.Create;
  try
    R.SetFont('Consolas', 14, 500, 150, Measure.Canvas);
    Assert.AreEqual(R.FontName, R.FontFamily, 'no fallback: the main font alone');
    R.SetFont('Consolas', 14, 500, 150, Measure.Canvas, 'Arial');
    Assert.AreEqual('Arial', R.FallbackFont, 'an installed fallback is kept');
    Assert.AreEqual(R.FontName + ',Arial', R.FontFamily, 'the main font first, then the fallback');
    R.SetFont('Consolas', 14, 500, 150, Measure.Canvas, 'No Such Font 4711');
    Assert.AreEqual('', R.FallbackFont, 'a family that is not installed is dropped');
    Assert.AreEqual(R.FontName, R.FontFamily, 'dropped: the main font alone');
    R.SetFont('Consolas', 14, 500, 150, Measure.Canvas, R.FontName);
    Assert.AreEqual('', R.FallbackFont, 'the main font is not its own fallback');
  finally
    R.Free;
    Measure.Free;
  end;
end;

procedure TTestTerminalRenderer.TestAtlasPacksDistinctGlyphsOnSharedPage;
var
  Cache: TGlyphCache;
  A1, A2, B: TGlyphAtlasSlot;
begin
  Cache := TGlyphCache.Create;
  try
    Cache.EnsureSettings(10, 20, 1.0, 0, 'Consolas', 14);
    A1 := Cache.GetAtlasGlyph('A', TAlphaColorRec.White, []);
    A2 := Cache.GetAtlasGlyph('A', TAlphaColorRec.White, []);
    B := Cache.GetAtlasGlyph('B', TAlphaColorRec.White, []);
    Assert.IsNotNull(A1.Bitmap, 'atlas page allocated');
    Assert.IsTrue(A1.Bitmap = A2.Bitmap, 'repeat lookup reuses page');
    Assert.AreEqual(A1.SrcRect.Left, A2.SrcRect.Left, 0.01, 'repeat lookup reuses slot');
    Assert.IsTrue(A1.Bitmap = B.Bitmap, 'distinct glyphs share one atlas page');
    Assert.IsFalse(A1.SrcRect.IntersectsWith(B.SrcRect), 'atlas slots do not overlap');
    Assert.AreEqual(10.0, A1.SrcRect.Width, 0.01, 'slot width matches cell');
    Assert.AreEqual(20.0, A1.SrcRect.Height, 0.01, 'slot height matches cell');
  finally
    Cache.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestTerminalRenderer);

end.

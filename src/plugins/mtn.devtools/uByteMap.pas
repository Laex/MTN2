unit uByteMap;

{ Pure part of the byte map: the Shannon entropy of the blocks of a file, drawn as rows
  of characters, and the regions that look compressed or encrypted. A block of constant
  bytes has an entropy near 0, text 4 to 5, code 5 to 6.5, compressed or encrypted data
  close to 8 bits per byte. No host calls, so it is covered by tests. }

interface

uses
  System.SysUtils;

const
  cMaxBlocks = 1024;
  cMinBlockSize = 4096;
  /// <summary>Most bytes read from the start of a block; a bigger block is sampled.</summary>
  cMaxSampleBytes = 65536;
  cMapColumns = 64;
  cHighEntropy = 7.5;

type
  TByteMap = record
    Size, BlockSize: Int64;
    /// <summary>Bits per byte of every block, 0..8.</summary>
    Entropy: TArray<Double>;
    Overall: Double;
  end;

  TByteMapRegion = record
    First, After: Int64;
  end;

  TByteMapLabels = record
    FileName, SizeText, BlockText, EntropyText, Offset, Legend, HighRegions, NoHighRegions,
    VerdictRandom, VerdictCode, VerdictText, VerdictSparse: string;
  end;

function DefaultByteMapLabels: TByteMapLabels;

/// <summary>The entropy of the first ACount bytes of ABytes, in bits per byte.</summary>
function EntropyOfBytes(const ABytes: TBytes; ACount: Integer): Double;

/// <summary>The character that stands for a block of the given entropy.</summary>
function EntropyGlyph(AEntropy: Double): Char;

/// <summary>The size of a block for a file of ASize bytes: at most cMaxBlocks blocks.</summary>
function ByteMapBlockSize(ASize: Int64): Int64;

/// <summary>Reads AFile in blocks. False with AError when it cannot be read, is empty or the
/// caller cancelled.</summary>
function BuildByteMap(const AFile: string; const ACancelled: TFunc<Boolean>;
  out AMap: TByteMap; out AError: string): Boolean;

/// <summary>The runs of blocks whose entropy is at least AMinEntropy, as byte ranges.</summary>
function ByteMapRegions(const AMap: TByteMap; AMinEntropy: Double): TArray<TByteMapRegion>;

/// <summary>"1.5 MB".</summary>
function ByteMapSizeText(ASize: Int64): string;

function FormatByteMap(const AMap: TByteMap; const AFileName: string;
  const ALabels: TByteMapLabels): string;

implementation

uses
  System.Classes, System.Math;

const
  cMaxListedRegions = 16;

function DefaultByteMapLabels: TByteMapLabels;
begin
  Result.FileName := 'File';
  Result.SizeText := 'Size';
  Result.BlockText := 'Block';
  Result.EntropyText := 'Entropy';
  Result.Offset := 'Offset';
  Result.Legend := 'Legend (bits per byte)';
  Result.HighRegions := 'Regions that look compressed or encrypted';
  Result.NoHighRegions := 'No region looks compressed or encrypted.';
  Result.VerdictRandom := 'compressed or encrypted data';
  Result.VerdictCode := 'executable code or dense binary data';
  Result.VerdictText := 'text or structured data';
  Result.VerdictSparse := 'sparse data, mostly repeated bytes';
end;

function EntropyOfCounts(const ACounts: array of Int64; ATotal: Int64): Double;
var
  I: Integer;
  P: Double;
begin
  Result := 0;
  if ATotal <= 0 then
    Exit;
  for I := Low(ACounts) to High(ACounts) do
    if ACounts[I] > 0 then
    begin
      P := ACounts[I] / ATotal;
      Result := Result - P * (Ln(P) / Ln(2));
    end;
  if Result < 0 then
    Result := 0;
end;

function EntropyOfBytes(const ABytes: TBytes; ACount: Integer): Double;
var
  Counts: array[0..255] of Int64;
  I: Integer;
begin
  FillChar(Counts, SizeOf(Counts), 0);
  if ACount > Length(ABytes) then
    ACount := Length(ABytes);
  for I := 0 to ACount - 1 do
    Inc(Counts[ABytes[I]]);
  Result := EntropyOfCounts(Counts, ACount);
end;

function EntropyGlyph(AEntropy: Double): Char;
begin
  if AEntropy < 0.1 then
    Result := '_'
  else if AEntropy < 2.5 then
    Result := '.'
  else if AEntropy < 4.5 then
    Result := '-'
  else if AEntropy < 6.0 then
    Result := '+'
  else if AEntropy < 7.2 then
    Result := '*'
  else if AEntropy < 7.8 then
    Result := '#'
  else
    Result := '@';
end;

function ByteMapBlockSize(ASize: Int64): Int64;
begin
  if ASize <= Int64(cMaxBlocks) * cMinBlockSize then
    Exit(cMinBlockSize);
  Result := (ASize + cMaxBlocks - 1) div cMaxBlocks;
  // A multiple of the smallest block keeps the offsets round.
  Result := ((Result + cMinBlockSize - 1) div cMinBlockSize) * cMinBlockSize;
end;

function BuildByteMap(const AFile: string; const ACancelled: TFunc<Boolean>;
  out AMap: TByteMap; out AError: string): Boolean;
var
  Stream: TFileStream;
  Buf: TBytes;
  Counts: array[0..255] of Int64;
  Overall: array[0..255] of Int64;
  OverallTotal, Pos, Len: Int64;
  Blocks, I, Got, J: Integer;
begin
  Result := False;
  AMap := Default(TByteMap);
  AError := '';
  try
    Stream := TFileStream.Create(AFile, fmOpenRead or fmShareDenyNone);
  except
    on E: Exception do
    begin
      AError := E.Message;
      Exit;
    end;
  end;
  try
    try
      AMap.Size := Stream.Size;
      if AMap.Size = 0 then
      begin
        AError := 'The file is empty';
        Exit;
      end;
      AMap.BlockSize := ByteMapBlockSize(AMap.Size);
      Blocks := Integer((AMap.Size + AMap.BlockSize - 1) div AMap.BlockSize);
      SetLength(AMap.Entropy, Blocks);
      SetLength(Buf, cMaxSampleBytes);
      FillChar(Overall, SizeOf(Overall), 0);
      OverallTotal := 0;
      for I := 0 to Blocks - 1 do
      begin
        if Assigned(ACancelled) and ACancelled() then
        begin
          AError := 'Cancelled';
          Exit;
        end;
        Pos := Int64(I) * AMap.BlockSize;
        Len := Min(Min(AMap.BlockSize, AMap.Size - Pos), Int64(cMaxSampleBytes));
        Stream.Position := Pos;
        Got := Stream.Read(Buf[0], Integer(Len));
        FillChar(Counts, SizeOf(Counts), 0);
        for J := 0 to Got - 1 do
          Inc(Counts[Buf[J]]);
        for J := 0 to 255 do
          Inc(Overall[J], Counts[J]);
        Inc(OverallTotal, Got);
        AMap.Entropy[I] := EntropyOfCounts(Counts, Got);
      end;
      AMap.Overall := EntropyOfCounts(Overall, OverallTotal);
      Result := True;
    except
      on E: Exception do
      begin
        AError := E.Message;
        Result := False;
      end;
    end;
  finally
    Stream.Free;
  end;
end;

function ByteMapRegions(const AMap: TByteMap; AMinEntropy: Double): TArray<TByteMapRegion>;
var
  I, Start: Integer;

  procedure Close(AAfterBlock: Integer);
  var
    R: TByteMapRegion;
  begin
    R.First := Int64(Start) * AMap.BlockSize;
    R.After := Min(Int64(AAfterBlock) * AMap.BlockSize, AMap.Size);
    Result := Result + [R];
    Start := -1;
  end;

begin
  Result := nil;
  Start := -1;
  for I := 0 to High(AMap.Entropy) do
    if AMap.Entropy[I] >= AMinEntropy then
    begin
      if Start < 0 then
        Start := I;
    end
    else if Start >= 0 then
      Close(I);
  if Start >= 0 then
    Close(Length(AMap.Entropy));
end;

function ByteMapSizeText(ASize: Int64): string;
begin
  if ASize < 1024 then
    Result := Format('%d B', [ASize])
  else if ASize < 1024 * 1024 then
    Result := Format('%.1f KB', [ASize / 1024])
  else if ASize < Int64(1024) * 1024 * 1024 then
    Result := Format('%.1f MB', [ASize / (1024 * 1024)])
  else
    Result := Format('%.2f GB', [ASize / (Int64(1024) * 1024 * 1024)]);
end;

function HexOffset(AOffset: Int64; AWide: Boolean): string;
begin
  if AWide then
    Result := IntToHex(AOffset, 16)
  else
    Result := IntToHex(AOffset, 8);
end;

function VerdictOf(AEntropy: Double; const ALabels: TByteMapLabels): string;
begin
  if AEntropy >= cHighEntropy then
    Result := ALabels.VerdictRandom
  else if AEntropy >= 5.8 then
    Result := ALabels.VerdictCode
  else if AEntropy >= 3.0 then
    Result := ALabels.VerdictText
  else
    Result := ALabels.VerdictSparse;
end;

function FormatByteMap(const AMap: TByteMap; const AFileName: string;
  const ALabels: TByteMapLabels): string;
var
  Lines: TArray<string>;
  Wide: Boolean;
  Row, Col, Index, Blocks, Shown: Integer;
  Text: string;
  Regions: TArray<TByteMapRegion>;
  R: TByteMapRegion;
begin
  Wide := AMap.Size > $FFFFFFFF;
  Blocks := Length(AMap.Entropy);
  Lines := nil;
  Lines := Lines + [ALabels.FileName + ': ' + AFileName];
  Lines := Lines + [Format('%s: %d B (%s)', [ALabels.SizeText, AMap.Size, ByteMapSizeText(AMap.Size)])];
  Lines := Lines + [Format('%s: %d B x %d', [ALabels.BlockText, AMap.BlockSize, Blocks])];
  Lines := Lines + [Format('%s: %.2f / 8.00 - %s', [ALabels.EntropyText, AMap.Overall,
    VerdictOf(AMap.Overall, ALabels)])];
  Lines := Lines + [''];
  Lines := Lines + [Format('%-*s  %s', [IfThen(Wide, 16, 8), ALabels.Offset, 'Map'])];
  Index := 0;
  Row := 0;
  while Index < Blocks do
  begin
    Text := '';
    for Col := 0 to cMapColumns - 1 do
    begin
      if Index + Col >= Blocks then
        Break;
      Text := Text + EntropyGlyph(AMap.Entropy[Index + Col]);
    end;
    Lines := Lines + [HexOffset(Int64(Row) * cMapColumns * AMap.BlockSize, Wide) + '  ' + Text];
    Inc(Index, cMapColumns);
    Inc(Row);
  end;
  Lines := Lines + ['', ALabels.Legend + ':',
    '  _ < 0.1   . < 2.5   - < 4.5   + < 6.0   * < 7.2   # < 7.8   @ >= 7.8', ''];
  Regions := ByteMapRegions(AMap, cHighEntropy);
  if Length(Regions) = 0 then
    Lines := Lines + [ALabels.NoHighRegions]
  else
  begin
    Lines := Lines + [ALabels.HighRegions + ':'];
    Shown := 0;
    for R in Regions do
    begin
      if Shown >= cMaxListedRegions then
      begin
        Lines := Lines + [Format('  ... +%d', [Length(Regions) - Shown])];
        Break;
      end;
      Lines := Lines + [Format('  0x%s - 0x%s  (%s)', [HexOffset(R.First, Wide),
        HexOffset(R.After, Wide), ByteMapSizeText(R.After - R.First)])];
      Inc(Shown);
    end;
  end;
  Result := string.Join(#13#10, Lines) + #13#10;
end;

end.

unit uTextEncoding;

{ Detect / decode / encode text for Viewer/Editor VFS load-save.
  Detect: BOM -> UTF-8/16; else valid UTF-8; else GBK / GB18030 / Big5 when
  the bytes form well-formed double-byte (or GB18030 four-byte) sequences that
  do not look like Cyrillic text; else CP1251 vs CP866 by Cyrillic letter hits
  + scaled score margin (OEM only when clearly ahead).
  F8 cycles encodings; OEM uses the Windows OEM code page. }

interface

uses
  System.SysUtils;

type
  /// <summary>Encoding remembered between Open and Save.</summary>
  TTextFileEncoding = (
    tfeUtf8,      // UTF-8 without BOM
    tfeUtf8Bom,   // UTF-8 with BOM
    tfeUtf16LE,   // UTF-16 LE (BOM on write)
    tfeUtf16BE,   // UTF-16 BE (BOM on write)
    tfeAnsi,      // system ANSI code page (CP1251 on typical RU Windows)
    tfeOem,       // system OEM code page (CP866 on typical RU Windows)
    tfeGbk,       // Simplified Chinese, code page 936
    tfeGb18030,   // Chinese national standard, code page 54936
    tfeBig5,      // Traditional Chinese, code page 950
    tfeUtf7       // UTF-7 (7-bit transfer encoding); never detected, chosen by hand
  );

function TextEncodingName(AEncoding: TTextFileEncoding): string;
function NextTextEncoding(AEncoding: TTextFileEncoding): TTextFileEncoding;
function TextEncodingListItems: TArray<string>;
function TryTextEncodingFromName(const AName: string;
  out AEncoding: TTextFileEncoding): Boolean;
function TryTextEncodingFromListIndex(AIndex: Integer;
  out AEncoding: TTextFileEncoding): Boolean;
/// <summary>Decode bytes. Returns False when content is treated as binary.</summary>
function DetectAndDecodeText(const ABytes: TBytes; out AText: string;
  out AEncoding: TTextFileEncoding; out AIsBinary: Boolean): Boolean;
/// <summary>Force-decode with a chosen encoding (skips BOM for UTF-8/16 when present).</summary>
function DecodeTextWithEncoding(const ABytes: TBytes;
  AEncoding: TTextFileEncoding): string;
/// <summary>Force-decode a slice ABytes[AIndex .. AIndex + ACount - 1] without
/// copying the byte buffer.</summary>
function DecodeTextSpanWithEncoding(const ABytes: TBytes;
  AIndex, ACount: Integer; AEncoding: TTextFileEncoding): string;
function EncodeTextBytes(const AText: string; AEncoding: TTextFileEncoding): TBytes;
/// <summary>Drop a trailing UTF-8 multi-byte sequence left incomplete by an
/// arbitrary byte-count sample cut (not a real encoding error). Callers that
/// sniff encoding from a prefix of a larger file (the streaming Viewer)
/// must trim the sample before IsLikelyUtf8/DetectAndDecodeText, or a cut
/// landing mid-character makes a UTF-8 file look invalid and
/// misdetects it as CP1251/CP866.</summary>
procedure TrimUtf8SampleTail(var ABytes: TBytes);

/// <summary>False when encoding AText would replace or drop characters.</summary>
function TextFitsEncoding(const AText: string; AEncoding: TTextFileEncoding): Boolean;

/// <summary>False when ABytes read as AEncoding and written back differ, apart
/// from the byte order mark: saving the text would change bytes nobody edited.</summary>
function BytesSurviveDecoding(const ABytes: TBytes; AEncoding: TTextFileEncoding): Boolean;

implementation

uses
  System.SyncObjs, uPlatformInfo;

const
  cCpGbk = 936;
  cCpBig5 = 950;
  cCpGb18030 = 54936;

type
  TCachedEncodingSlot = record
    CodePage: Integer;
    Tried: Boolean;
    Encoding: TEncoding;
  end;

var
  GEncLock: TCriticalSection;
  GEncSlots: array[0..3] of TCachedEncodingSlot;

function CachedCodePageEncoding(ACodePage: Integer): TEncoding;
var
  I, FreeIdx: Integer;
  Enc: TEncoding;
begin
  Result := nil;
  if ACodePage <= 0 then
    Exit;
  GEncLock.Enter;
  try
    FreeIdx := -1;
    for I := Low(GEncSlots) to High(GEncSlots) do
    begin
      if GEncSlots[I].Tried and (GEncSlots[I].CodePage = ACodePage) then
        Exit(GEncSlots[I].Encoding);
      if (FreeIdx < 0) and not GEncSlots[I].Tried then
        FreeIdx := I;
    end;
    try
      Enc := TEncoding.GetEncoding(ACodePage);
    except
      on Exception do
        Enc := nil;
    end;
    if FreeIdx >= 0 then
    begin
      GEncSlots[FreeIdx].CodePage := ACodePage;
      GEncSlots[FreeIdx].Tried := True;
      GEncSlots[FreeIdx].Encoding := Enc;
    end;
    Result := Enc;
  finally
    GEncLock.Leave;
  end;
end;

function CachedOemEncoding: TEncoding;
begin
  Result := CachedCodePageEncoding(PlatformOemCodePage);
end;

{ Byte-for-char fallback when TEncoding cannot map the buffer. }
function BytesAsLatin1(const ABytes: TBytes; AIndex, ACount: Integer): string;
var
  I: Integer;
begin
  if AIndex < 0 then
    AIndex := 0;
  if (ACount <= 0) or (AIndex >= Length(ABytes)) then
    Exit('');
  if AIndex + ACount > Length(ABytes) then
    ACount := Length(ABytes) - AIndex;
  SetLength(Result, ACount);
  for I := 0 to ACount - 1 do
    Result[I + 1] := Char(ABytes[AIndex + I]);
end;

{ TEncoding.GetString raises EEncodingError when GetCharCount=0 (message
  "No mapping for the Unicode character..."). Never crash the viewer. }
function SafeGetString(Enc: TEncoding; const ABytes: TBytes;
  AIndex: Integer = 0; ACount: Integer = -1): string;
begin
  if ACount < 0 then
    ACount := Length(ABytes) - AIndex;
  if (ACount <= 0) or (Length(ABytes) = 0) then
    Exit('');
  try
    Result := Enc.GetString(ABytes, AIndex, ACount);
  except
    on E: EEncodingError do
      Result := BytesAsLatin1(ABytes, AIndex, ACount);
  end;
end;

function SafeGetBytes(Enc: TEncoding; const AText: string): TBytes;
var
  I: Integer;
begin
  if AText = '' then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  try
    Result := Enc.GetBytes(AText);
  except
    on E: EEncodingError do
    begin
      SetLength(Result, Length(AText));
      for I := 1 to Length(AText) do
        Result[I - 1] := Byte(Ord(AText[I]) and $FF);
    end;
  end;
end;

function CodePageOf(AEncoding: TTextFileEncoding): Integer;
begin
  case AEncoding of
    tfeGbk:     Result := cCpGbk;
    tfeGb18030: Result := cCpGb18030;
    tfeBig5:    Result := cCpBig5;
  else
    Result := 0;
  end;
end;

// A code page the platform cannot provide leaves the bytes as Latin-1 on
// decoding and as the low bytes of the characters on encoding, like any other
// mapping failure.
function DecodeCodePageSpan(const ABytes: TBytes; AIndex, ACount, ACodePage: Integer): string;
var
  Enc: TEncoding;
begin
  Enc := CachedCodePageEncoding(ACodePage);
  if Enc = nil then
    Exit(BytesAsLatin1(ABytes, AIndex, ACount));
  Result := SafeGetString(Enc, ABytes, AIndex, ACount);
end;

function DecodeCodePage(const ABytes: TBytes; ACodePage: Integer): string;
begin
  Result := DecodeCodePageSpan(ABytes, 0, Length(ABytes), ACodePage);
end;

function EncodeCodePage(const AText: string; ACodePage: Integer): TBytes;
var
  Enc: TEncoding;
  I: Integer;
begin
  Enc := CachedCodePageEncoding(ACodePage);
  if Enc = nil then
  begin
    SetLength(Result, Length(AText));
    for I := 1 to Length(AText) do
      Result[I - 1] := Byte(Ord(AText[I]) and $FF);
    Exit;
  end;
  Result := SafeGetBytes(Enc, AText);
end;

const
  cB64Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

function Base64Value(AByte: Byte): Integer; inline;
begin
  case AByte of
    $41..$5A: Result := AByte - $41;       // 'A'..'Z'
    $61..$7A: Result := AByte - $61 + 26;  // 'a'..'z'
    $30..$39: Result := AByte - $30 + 52;  // '0'..'9'
    $2B: Result := 62;                     // '+'
    $2F: Result := 63;                     // '/'
  else
    Result := -1;
  end;
end;

// UTF-7 is decoded here instead of through TEncoding so that it behaves the
// same on every platform. A stray byte >= $80 is kept as a Latin-1 character.
function DecodeUtf7(const ABytes: TBytes; AIndex: Integer = 0;
  ACount: Integer = -1): string;
var
  I, N, Acc, Bits, V: Integer;
  InB64: Boolean;
  B: Byte;
  Text: TStringBuilder;
begin
  if ACount < 0 then
    N := Length(ABytes)
  else
    N := AIndex + ACount;
  if N > Length(ABytes) then
    N := Length(ABytes);
  // One buffer for the file. Appending each character stalls opening a long
  // UTF-7 text.
  if N > AIndex then
    Text := TStringBuilder.Create(N - AIndex)
  else
    Text := TStringBuilder.Create;
  try
    I := AIndex;
    InB64 := False;
    Acc := 0;
    Bits := 0;
    while I < N do
    begin
      B := ABytes[I];
      if not InB64 then
      begin
        if B <> Ord('+') then
        begin
          Text.Append(Char(B));
          Inc(I);
        end
        else if (I + 1 < N) and (ABytes[I + 1] = Ord('-')) then
        begin
          Text.Append('+');
          Inc(I, 2);
        end
        else
        begin
          InB64 := True;
          Acc := 0;
          Bits := 0;
          Inc(I);
        end;
        Continue;
      end;
      V := Base64Value(B);
      if V >= 0 then
      begin
        Acc := (Acc shl 6) or V;
        Inc(Bits, 6);
        if Bits >= 16 then
        begin
          Dec(Bits, 16);
          Text.Append(Char((Acc shr Bits) and $FFFF));
          Acc := Acc and ((1 shl Bits) - 1);
        end;
        Inc(I);
      end
      else
      begin
        InB64 := False;
        if B = Ord('-') then
          Inc(I);
      end;
    end;
    Result := Text.ToString;
  finally
    Text.Free;
  end;
end;

function IsUtf7Direct(AChar: Char): Boolean;
begin
  Result := CharInSet(AChar, ['A'..'Z', 'a'..'z', '0'..'9', '''', '(', ')', ',',
    '-', '.', '/', ':', '?', ' ', #9, #10, #13]);
end;

function EncodeUtf7(const AText: string): TBytes;
var
  OutText, Run: TStringBuilder;
  I, J, Acc, Bits: Integer;
  Encoded: string;

  procedure FlushRun;
  var
    K: Integer;
  begin
    if Run.Length = 0 then
      Exit;
    OutText.Append('+');
    Acc := 0;
    Bits := 0;
    for K := 0 to Run.Length - 1 do
    begin
      Acc := (Acc shl 16) or Ord(Run.Chars[K]);
      Inc(Bits, 16);
      while Bits >= 6 do
      begin
        Dec(Bits, 6);
        OutText.Append(cB64Alphabet[((Acc shr Bits) and $3F) + 1]);
      end;
      Acc := Acc and ((1 shl Bits) - 1);
    end;
    if Bits > 0 then
      OutText.Append(cB64Alphabet[((Acc shl (6 - Bits)) and $3F) + 1]);
    OutText.Append('-');
    Run.Clear;
  end;

begin
  // One buffer for the file. Appending each character stalls saving a long
  // UTF-7 text.
  OutText := TStringBuilder.Create(Length(AText) * 4 + 2);
  try
    Run := TStringBuilder.Create;
    try
      I := 1;
      while I <= Length(AText) do
      begin
        if IsUtf7Direct(AText[I]) then
        begin
          FlushRun;
          OutText.Append(AText[I]);
        end
        else if AText[I] = '+' then
        begin
          FlushRun;
          OutText.Append('+-');
        end
        else
          Run.Append(AText[I]);
        Inc(I);
      end;
      FlushRun;
      Encoded := OutText.ToString;
    finally
      Run.Free;
    end;
  finally
    OutText.Free;
  end;
  SetLength(Result, Length(Encoded));
  for J := 1 to Length(Encoded) do
    Result[J - 1] := Byte(Ord(Encoded[J]));
end;

function TextEncodingName(AEncoding: TTextFileEncoding): string;
begin
  case AEncoding of
    tfeUtf8:    Result := 'UTF-8';
    tfeUtf8Bom: Result := 'UTF-8 BOM';
    tfeUtf16LE: Result := 'UTF-16 LE';
    tfeUtf16BE: Result := 'UTF-16 BE';
    tfeAnsi:    Result := 'ANSI';
    tfeOem:     Result := 'OEM';
    tfeGbk:     Result := 'GBK';
    tfeGb18030: Result := 'GB18030';
    tfeBig5:    Result := 'Big5';
    tfeUtf7:    Result := 'UTF-7';
  else
    Result := 'UTF-8';
  end;
end;

function NextTextEncoding(AEncoding: TTextFileEncoding): TTextFileEncoding;
begin
  case AEncoding of
    tfeUtf8:    Result := tfeUtf8Bom;
    tfeUtf8Bom: Result := tfeUtf16LE;
    tfeUtf16LE: Result := tfeUtf16BE;
    tfeUtf16BE: Result := tfeAnsi;
    tfeAnsi:    Result := tfeOem;
    tfeOem:     Result := tfeGbk;
    tfeGbk:     Result := tfeGb18030;
    tfeGb18030: Result := tfeBig5;
    tfeBig5:    Result := tfeUtf7;
    tfeUtf7:    Result := tfeUtf8;
  else
    Result := tfeUtf8;
  end;
end;

function TextEncodingListItems: TArray<string>;
begin
  Result := TArray<string>.Create(
    'UTF-8', 'UTF-8 BOM', 'UTF-16 LE', 'UTF-16 BE', 'ANSI', 'OEM',
    'GBK', 'GB18030', 'Big5', 'UTF-7');
end;

function TryTextEncodingFromName(const AName: string;
  out AEncoding: TTextFileEncoding): Boolean;
var
  Items: TArray<string>;
  I: Integer;
begin
  Items := TextEncodingListItems;
  for I := 0 to High(Items) do
    if SameText(Items[I], Trim(AName)) then
      Exit(TryTextEncodingFromListIndex(I, AEncoding));
  Result := False;
  AEncoding := tfeUtf8;
end;

function TryTextEncodingFromListIndex(AIndex: Integer;
  out AEncoding: TTextFileEncoding): Boolean;
begin
  Result := True;
  case AIndex of
    0: AEncoding := tfeUtf8;
    1: AEncoding := tfeUtf8Bom;
    2: AEncoding := tfeUtf16LE;
    3: AEncoding := tfeUtf16BE;
    4: AEncoding := tfeAnsi;
    5: AEncoding := tfeOem;
    6: AEncoding := tfeGbk;
    7: AEncoding := tfeGb18030;
    8: AEncoding := tfeBig5;
    9: AEncoding := tfeUtf7;
  else
    begin
      Result := False;
      AEncoding := tfeUtf8;
    end;
  end;
end;

procedure TrimUtf8SampleTail(var ABytes: TBytes);
var
  N, P, Need, Steps: Integer;
  B: Byte;
begin
  N := Length(ABytes);
  if N = 0 then
    Exit;
  P := N - 1;
  Steps := 0;
  while (P >= 0) and (Steps < 3) do
  begin
    B := ABytes[P];
    if (B and $C0) = $80 then // continuation byte - keep walking back
    begin
      Dec(P);
      Inc(Steps);
      Continue;
    end;
    if B < $80 then
      Exit; // ASCII right before the cut - sample tail is already complete
    if (B and $E0) = $C0 then
      Need := 1
    else if (B and $F0) = $E0 then
      Need := 2
    else if (B and $F8) = $F0 then
      Need := 3
    else
      Exit; // not a valid lead byte either way - let IsLikelyUtf8 judge it
    if (N - 1 - P) < Need then
      SetLength(ABytes, P); // sequence needs more continuation bytes than the sample has
    Exit;
  end;
end;

function IsLikelyUtf8(const ABytes: TBytes): Boolean;
var
  I, N, C, Need: Integer;
begin
  N := Length(ABytes);
  if N = 0 then
    Exit(True);
  I := 0;
  while I < N do
  begin
    C := ABytes[I];
    if C < $80 then
    begin
      Inc(I);
      Continue;
    end;
    if (C and $E0) = $C0 then
      Need := 1
    else if (C and $F0) = $E0 then
      Need := 2
    else if (C and $F8) = $F0 then
      Need := 3
    else
      Exit(False);
    if (C = $C0) or (C = $C1) or (C >= $F5) then
      Exit(False);
    Inc(I);
    while Need > 0 do
    begin
      if (I >= N) or ((ABytes[I] and $C0) <> $80) then
        Exit(False);
      Inc(I);
      Dec(Need);
    end;
  end;
  Result := True;
end;

/// <summary>Number of non-ASCII UTF-8 code points (valid multi-byte sequences).</summary>
function Utf8MultiByteCount(const ABytes: TBytes): Integer;
var
  I, N, C, Need: Integer;
begin
  Result := 0;
  N := Length(ABytes);
  I := 0;
  while I < N do
  begin
    C := ABytes[I];
    if C < $80 then
    begin
      Inc(I);
      Continue;
    end;
    if (C and $E0) = $C0 then
      Need := 1
    else if (C and $F0) = $E0 then
      Need := 2
    else if (C and $F8) = $F0 then
      Need := 3
    else
      Exit;
    Inc(I);
    while Need > 0 do
    begin
      if (I >= N) or ((ABytes[I] and $C0) <> $80) then
        Exit;
      Inc(I);
      Dec(Need);
    end;
    Inc(Result);
  end;
end;

function SampleLen(const ABytes: TBytes): Integer;
const
  cMaxSample = 8192;
begin
  Result := Length(ABytes);
  if Result > cMaxSample then
    Result := cMaxSample;
end;

function IsTextControl(B: Byte): Boolean;
begin
  Result := (B = 9) or (B = 10) or (B = 13);
end;

/// <summary>Score Windows-1251 (CP1251) Cyrillic likelihood from raw bytes.</summary>
function ScoreCp1251(const ABytes: TBytes; out ALetterHits: Integer): Integer;
var
  I, N: Integer;
  B: Byte;
begin
  Result := 0;
  ALetterHits := 0;
  N := SampleLen(ABytes);
  for I := 0 to N - 1 do
  begin
    B := ABytes[I];
    if B < 32 then
    begin
      if not IsTextControl(B) then
        Dec(Result, 3);
      Continue;
    end;
    // Ё ё - distinctive for CP1251
    if (B = $A8) or (B = $B8) then
    begin
      Inc(Result, 4);
      Inc(ALetterHits);
    end
    // А-Я а-я (0xC0-0xFF) - primary CP1251 Cyrillic; rare as letters in CP866
    else if B >= $C0 then
    begin
      Inc(Result, 3);
      Inc(ALetterHits);
    end
    // 0x80-0xBF except Ё/ё: punctuation / rare - weak or slightly negative
    else if B >= $80 then
      Dec(Result);
  end;
end;

/// <summary>Score CP866 (OEM) Cyrillic likelihood from raw bytes.</summary>
function ScoreCp866(const ABytes: TBytes; out ALetterHits: Integer): Integer;
var
  I, N: Integer;
  B: Byte;
begin
  Result := 0;
  ALetterHits := 0;
  N := SampleLen(ABytes);
  for I := 0 to N - 1 do
  begin
    B := ABytes[I];
    if B < 32 then
    begin
      if not IsTextControl(B) then
        Dec(Result, 3);
      Continue;
    end;
    // А-п (0x80-0xAF), р-я/Ё/ё (0xE0-0xF1)
    if ((B >= $80) and (B <= $AF)) or ((B >= $E0) and (B <= $F1)) then
    begin
      Inc(Result, 3);
      Inc(ALetterHits);
    end
    // Box-drawing / fill (0xB0-0xDF) - common in OEM screens, not letters
    else if (B >= $B0) and (B <= $DF) then
      Dec(Result, 2)
    // 0xF2-0xFF in CP866 are rare symbols
    else if B >= $F2 then
      Dec(Result);
  end;
end;

/// <summary>True when the bytes are well-formed GBK / GB18030 / Big5 text with
/// enough double-byte characters, and not Cyrillic text in CP1251 or CP866 (whose
/// letters also form valid lead/trail pairs).</summary>
function DetectChineseMultiByte(const ABytes: TBytes;
  out AEncoding: TTextFileEncoding): Boolean;
var
  I, N, B, B2: Integer;
  Pairs, HighTrail, LowTrail, Four, Errors, HighBytes, MidBytes, LowerLike: Integer;
  Big5Ok: Boolean;

  procedure CountHigh(AByte: Integer);
  begin
    Inc(HighBytes);
    if (AByte >= $A1) and (AByte <= $DF) then
      Inc(MidBytes);
    if ((AByte >= $A0) and (AByte <= $AF)) or (AByte >= $E0) then
      Inc(LowerLike);
  end;

begin
  Result := False;
  AEncoding := tfeGbk;
  N := SampleLen(ABytes);
  Pairs := 0;
  HighTrail := 0;
  LowTrail := 0;
  Four := 0;
  Errors := 0;
  HighBytes := 0;
  MidBytes := 0;
  LowerLike := 0;
  Big5Ok := True;
  I := 0;
  while I < N do
  begin
    B := ABytes[I];
    if B < $80 then
    begin
      Inc(I);
      Continue;
    end;
    if (B = $80) or (B = $FF) then
    begin
      Inc(Errors);
      Inc(I);
      Continue;
    end;
    // The sample may end inside a character.
    if I + 1 >= N then
      Break;
    B2 := ABytes[I + 1];
    if (B2 >= $30) and (B2 <= $39) then
    begin
      if I + 3 >= N then
        Break;
      if (ABytes[I + 2] >= $81) and (ABytes[I + 2] <= $FE) and
         (ABytes[I + 3] >= $30) and (ABytes[I + 3] <= $39) then
      begin
        Inc(Four);
        CountHigh(B);
        CountHigh(ABytes[I + 2]);
        Inc(I, 4);
      end
      else
      begin
        Inc(Errors);
        Inc(I);
      end;
      Continue;
    end;
    if ((B2 >= $40) and (B2 <= $7E)) or ((B2 >= $80) and (B2 <= $FE)) then
    begin
      Inc(Pairs);
      CountHigh(B);
      if B2 >= $80 then
      begin
        Inc(HighTrail);
        CountHigh(B2);
      end
      else
        Inc(LowTrail);
      if (B < $A1) or (B > $F9) or ((B2 >= $7F) and (B2 <= $A0)) then
        Big5Ok := False;
      Inc(I, 2);
    end
    else
    begin
      Inc(Errors);
      Inc(I);
    end;
  end;

  if (Pairs + Four < 2) or (Errors * 50 > Pairs + Four) then
    Exit;
  // At least a third of the double-byte characters carry a high trail byte;
  // a symbol followed by a Latin letter (a degree sign and C) does not count.
  if (HighTrail + Four) * 3 < Pairs + Four then
    Exit;
  // The bulk of hanzi bytes lies in A1..DF.
  if (HighBytes = 0) or (MidBytes * 100 < HighBytes * 40) then
    Exit;
  // Traditional Chinese uses trail bytes 40..7E for a large share of its
  // characters; GB2312-range simplified text uses none.
  if (Four = 0) and Big5Ok and (LowTrail * 5 >= Pairs) then
  begin
    AEncoding := tfeBig5;
    Exit(True);
  end;
  // Cyrillic text is mostly lowercase letters in A0..AF / E0..FF.
  if LowerLike * 100 >= HighBytes * 55 then
    Exit;
  if Four > 0 then
    AEncoding := tfeGb18030
  else
    AEncoding := tfeGbk;
  Result := True;
end;

function HasNul(const ABytes: TBytes): Boolean;
var
  B: Byte;
begin
  for B in ABytes do
    if B = 0 then
      Exit(True);
  Result := False;
end;

function DetectAndDecodeText(const ABytes: TBytes; out AText: string;
  out AEncoding: TTextFileEncoding; out AIsBinary: Boolean): Boolean;
var
  N, ScoreAnsi, ScoreOem, HitsAnsi, HitsOem, Margin: Integer;
  PreferOem: Boolean;
  Enc: TEncoding;
begin
  AText := '';
  AEncoding := tfeUtf8;
  AIsBinary := False;
  N := Length(ABytes);
  if N = 0 then
    Exit(True);

  // BOM first - UTF-16 may contain NUL bytes.
  if (N >= 3) and (ABytes[0] = $EF) and (ABytes[1] = $BB) and (ABytes[2] = $BF) then
  begin
    AEncoding := tfeUtf8Bom;
    AText := SafeGetString(TEncoding.UTF8, ABytes, 3, N - 3);
    Exit(True);
  end;
  if (N >= 2) and (ABytes[0] = $FF) and (ABytes[1] = $FE) then
  begin
    AEncoding := tfeUtf16LE;
    AText := SafeGetString(TEncoding.Unicode, ABytes, 2, N - 2);
    Exit(True);
  end;
  if (N >= 2) and (ABytes[0] = $FE) and (ABytes[1] = $FF) then
  begin
    AEncoding := tfeUtf16BE;
    AText := SafeGetString(TEncoding.BigEndianUnicode, ABytes, 2, N - 2);
    Exit(True);
  end;

  if HasNul(ABytes) then
  begin
    AIsBinary := True;
    Exit(False);
  end;

  // Structurally valid UTF-8 (including pure ASCII).
  if IsLikelyUtf8(ABytes) then
  begin
    AEncoding := tfeUtf8;
    AText := SafeGetString(TEncoding.UTF8, ABytes);
    Exit(True);
  end;

  // Well-formed Chinese double-byte text.
  if DetectChineseMultiByte(ABytes, AEncoding) then
  begin
    AText := DecodeCodePage(ABytes, CodePageOf(AEncoding));
    Exit(True);
  end;

  // Not valid UTF-8 - choose Windows-1251 (ANSI) vs CP866 (OEM) by Cyrillic score.
  ScoreAnsi := ScoreCp1251(ABytes, HitsAnsi);
  ScoreOem := ScoreCp866(ABytes, HitsOem);
  // Base margin scales a little with sample size so short dumps aren't noisy.
  Margin := 8 + SampleLen(ABytes) div 2048;
  // Prefer OEM when clearly ahead, or when OEM letter hits dominate and
  // CP1251-range letters are scarce (typical DOS / console dumps).
  PreferOem := (ScoreOem > ScoreAnsi + Margin) or
    ((ScoreOem > ScoreAnsi) and (HitsOem >= HitsAnsi + 6) and (HitsAnsi < 8));
  if PreferOem then
  begin
    AEncoding := tfeOem;
    Enc := CachedOemEncoding;
    if Enc <> nil then
      AText := SafeGetString(Enc, ABytes)
    else
      AText := BytesAsLatin1(ABytes, 0, N);
  end
  else
  begin
    AEncoding := tfeAnsi;
    AText := SafeGetString(TEncoding.Default, ABytes);
  end;
  Result := True;
end;

function DecodeTextSpanWithEncoding(const ABytes: TBytes;
  AIndex, ACount: Integer; AEncoding: TTextFileEncoding): string;
var
  Enc: TEncoding;
begin
  if AIndex < 0 then
    AIndex := 0;
  if (ACount <= 0) or (AIndex >= Length(ABytes)) then
    Exit('');
  if AIndex + ACount > Length(ABytes) then
    ACount := Length(ABytes) - AIndex;

  case AEncoding of
    tfeUtf8Bom:
      begin
        if (ACount >= 3) and (ABytes[AIndex] = $EF) and
           (ABytes[AIndex + 1] = $BB) and (ABytes[AIndex + 2] = $BF) then
          Result := SafeGetString(TEncoding.UTF8, ABytes, AIndex + 3, ACount - 3)
        else
          Result := SafeGetString(TEncoding.UTF8, ABytes, AIndex, ACount);
      end;
    tfeUtf16LE:
      begin
        if (ACount >= 2) and (ABytes[AIndex] = $FF) and (ABytes[AIndex + 1] = $FE) then
          Result := SafeGetString(TEncoding.Unicode, ABytes, AIndex + 2, ACount - 2)
        else
          Result := SafeGetString(TEncoding.Unicode, ABytes, AIndex, ACount);
      end;
    tfeUtf16BE:
      begin
        if (ACount >= 2) and (ABytes[AIndex] = $FE) and (ABytes[AIndex + 1] = $FF) then
          Result := SafeGetString(TEncoding.BigEndianUnicode, ABytes, AIndex + 2, ACount - 2)
        else
          Result := SafeGetString(TEncoding.BigEndianUnicode, ABytes, AIndex, ACount);
      end;
    tfeAnsi:
      Result := SafeGetString(TEncoding.Default, ABytes, AIndex, ACount);
    tfeOem:
      begin
        Enc := CachedOemEncoding;
        if Enc <> nil then
          Result := SafeGetString(Enc, ABytes, AIndex, ACount)
        else
          Result := BytesAsLatin1(ABytes, AIndex, ACount);
      end;
    tfeGbk, tfeGb18030, tfeBig5:
      Result := DecodeCodePageSpan(ABytes, AIndex, ACount, CodePageOf(AEncoding));
    tfeUtf7:
      Result := DecodeUtf7(ABytes, AIndex, ACount);
  else
    // tfeUtf8
    begin
      if (ACount >= 3) and (ABytes[AIndex] = $EF) and
         (ABytes[AIndex + 1] = $BB) and (ABytes[AIndex + 2] = $BF) then
        Result := SafeGetString(TEncoding.UTF8, ABytes, AIndex + 3, ACount - 3)
      else
        Result := SafeGetString(TEncoding.UTF8, ABytes, AIndex, ACount);
    end;
  end;
end;

function DecodeTextWithEncoding(const ABytes: TBytes;
  AEncoding: TTextFileEncoding): string;
begin
  Result := DecodeTextSpanWithEncoding(ABytes, 0, Length(ABytes), AEncoding);
end;

function EncodeTextBytes(const AText: string; AEncoding: TTextFileEncoding): TBytes;
var
  Body, Bom: TBytes;
  Enc: TEncoding;
begin
  case AEncoding of
    tfeUtf8Bom:
      begin
        Enc := TEncoding.UTF8;
        Bom := Enc.GetPreamble;
        Body := SafeGetBytes(Enc, AText);
      end;
    tfeUtf16LE:
      begin
        Enc := TEncoding.Unicode;
        Bom := Enc.GetPreamble;
        Body := SafeGetBytes(Enc, AText);
      end;
    tfeUtf16BE:
      begin
        Enc := TEncoding.BigEndianUnicode;
        Bom := Enc.GetPreamble;
        Body := SafeGetBytes(Enc, AText);
      end;
    tfeAnsi:
      begin
        SetLength(Bom, 0);
        Body := SafeGetBytes(TEncoding.Default, AText);
      end;
    tfeOem:
      begin
        SetLength(Bom, 0);
        Enc := CachedOemEncoding;
        if Enc <> nil then
          Body := SafeGetBytes(Enc, AText)
        else
          Body := EncodeCodePage(AText, PlatformOemCodePage);
      end;
    tfeGbk, tfeGb18030, tfeBig5:
      begin
        SetLength(Bom, 0);
        Body := EncodeCodePage(AText, CodePageOf(AEncoding));
      end;
    tfeUtf7:
      begin
        SetLength(Bom, 0);
        Body := EncodeUtf7(AText);
      end;
  else
    // tfeUtf8 - no BOM
    begin
      SetLength(Bom, 0);
      Body := SafeGetBytes(TEncoding.UTF8, AText);
    end;
  end;
  if Length(Bom) = 0 then
    Result := Body
  else
  begin
    SetLength(Result, Length(Bom) + Length(Body));
    if Length(Bom) > 0 then
      Move(Bom[0], Result[0], Length(Bom));
    if Length(Body) > 0 then
      Move(Body[0], Result[Length(Bom)], Length(Body));
  end;
end;

function HasLoneSurrogate(const AText: string): Boolean;
var
  I: Integer;
begin
  I := 1;
  while I <= Length(AText) do
  begin
    case Ord(AText[I]) of
      $D800..$DBFF:
        if (I < Length(AText)) and (Ord(AText[I + 1]) >= $DC00) and
          (Ord(AText[I + 1]) <= $DFFF) then
          Inc(I)
        else
          Exit(True);
      $DC00..$DFFF:
        Exit(True);
    end;
    Inc(I);
  end;
  Result := False;
end;

function TextFitsEncoding(const AText: string; AEncoding: TTextFileEncoding): Boolean;
begin
  case AEncoding of
    tfeUtf16LE, tfeUtf16BE:
      Result := True;
    tfeUtf8, tfeUtf8Bom:
      Result := not HasLoneSurrogate(AText);
  else
    Result := DecodeTextWithEncoding(EncodeTextBytes(AText, AEncoding),
      AEncoding) = AText;
  end;
end;

function BomLength(const ABytes: TBytes): Integer;
begin
  if (Length(ABytes) >= 3) and (ABytes[0] = $EF) and (ABytes[1] = $BB) and
    (ABytes[2] = $BF) then
    Result := 3
  else if (Length(ABytes) >= 2) and (((ABytes[0] = $FF) and (ABytes[1] = $FE)) or
    ((ABytes[0] = $FE) and (ABytes[1] = $FF))) then
    Result := 2
  else
    Result := 0;
end;

function BytesSurviveDecoding(const ABytes: TBytes; AEncoding: TTextFileEncoding): Boolean;
var
  Back: TBytes;
  Skip, BackSkip, N: Integer;
begin
  if Length(ABytes) = 0 then
    Exit(True);
  Back := EncodeTextBytes(DecodeTextWithEncoding(ABytes, AEncoding), AEncoding);
  Skip := BomLength(ABytes);
  BackSkip := BomLength(Back);
  N := Length(ABytes) - Skip;
  Result := (Length(Back) - BackSkip = N) and
    ((N = 0) or CompareMem(@ABytes[Skip], @Back[BackSkip], N));
end;

procedure FreeCachedEncodings;
var
  I: Integer;
begin
  for I := Low(GEncSlots) to High(GEncSlots) do
  begin
    if GEncSlots[I].Encoding <> nil then
      GEncSlots[I].Encoding.Free;
    GEncSlots[I].Encoding := nil;
    GEncSlots[I].Tried := False;
  end;
end;

initialization
  GEncLock := TCriticalSection.Create;

finalization
  FreeCachedEncodings;
  FreeAndNil(GEncLock);

end.

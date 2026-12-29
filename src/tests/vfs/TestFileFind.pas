unit TestFileFind;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestFileFind = class
  public
    [Test] procedure Run;
    [Test] procedure FiltersParseAndApply;
    [Test] procedure ContentSearchDecodesEncodings;
    [Test] procedure HexPatternParsing;
    [Test] procedure HexSearchFindsBytesAcrossReads;
    [Test] procedure HexFieldAndTextBothHaveToMatch;
    [Test] procedure TextAndHexFieldsConvert;
    [Test] procedure HexFieldKeepsPairsAndRefusesTheGaps;
    [Test] procedure HitsCarryTheFileInfoTheWalkRead;
    [Test] procedure SessionTouchedOnlyByItsOwnFiles;
    [Test] procedure SessionDropsRemovedHitsOnly;
    [Test] procedure BranchMarkSurvivesHitRemoval;
    [Test] procedure ResultLimitIsReportedOnlyWhenMoreMatchesExist;
    [Test] procedure ChosenEncodingDecidesWhatTextIsSearched;
    [Test] procedure SearchLimitsRootToSelectedFilesAndFolders;
    [Test] procedure SearchScopesRespectDepthMasksAndPreviousHits;
    [Test] procedure InverseSearchRequiresReadableContent;
    [Test] procedure ArchivesAreSearchedOnlyWhenAsked;
    [Test] procedure EncryptedArchiveEntriesAreListedButNotRead;
    [Test] procedure ArchiveHitsNameTheArchiveAndTheEntry;
    [Test] procedure RecursiveWalkDoesNotEnterJunctions;
    [Test] procedure PrepareFindWalkNormalizesAndGuards;
    [Test] procedure PlainTextBufferScanPreservesLineNumbersAndWholeWords;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.DateUtils,
  System.IOUtils,
  System.Math,
  System.SyncObjs,
  Winapi.Windows,
  uVfsTypes,
  System.Zip,
  uFindSession,
  uFindArchive,
  uTextEncoding,
  uFileFind;

var
  Ev: TEvent;
  Paths: TArray<string>;
  Err: TVfsError;
  ProgressHits: Integer;
  LastDir: string;

procedure WaitFind(const ARoot, AMask: string; ASubdirs: Boolean;
  const AText: string = '');
var
  Tick: Cardinal;
  Opts: TFindOptions;
begin
  SetLength(Paths, 0);
  Err := TVfsError.Ok;
  ProgressHits := 0;
  LastDir := '';
  Ev.ResetEvent;
  Writeln('--- Find root=', ARoot, ' mask=', AMask, ' sub=', ASubdirs);
  Opts := DefaultFindOptions(ARoot, AMask, ASubdirs);
  Opts.ContainingText := AText;
  FindFilesAsync(Opts, nil,
    procedure(AFoundCount: Integer; const ACurrentDir: string)
    begin
      Inc(ProgressHits);
      LastDir := ACurrentDir;
    end,
    procedure(const AHits: TArray<TFindHit>; const AError: TVfsError;
      ATruncated: Boolean)
    begin
      SetLength(Paths, Length(AHits));
      for var H := 0 to High(AHits) do
        Paths[H] := AHits[H].Path;
      Err := AError;
      Ev.SetEvent;
    end);
  Tick := GetTickCount;
  while Ev.WaitFor(50) <> wrSignaled do
  begin
    CheckSynchronize;
    if GetTickCount - Tick > 15000 then
      Assert.Fail('find timed out: ' + ARoot);
  end;
  CheckSynchronize;
  Writeln('  Err=', Ord(Err.Code), ' ', Err.Message, ' count=', Length(Paths),
    ' progress=', ProgressHits);
  var I, ShowN: Integer;
  ShowN := Min(Length(Paths), 8);
  for I := 0 to ShowN - 1 do
    Writeln('    ', Paths[I]);
  if Length(Paths) > ShowN then
    Writeln('    ...');
end;

procedure PutEncoded(const ADir, AName, AText: string; AEnc: TEncoding;
  AWithBom: Boolean);
var
  Bytes: TBytes;
begin
  Bytes := AEnc.GetBytes(AText);
  if AWithBom then
    Bytes := AEnc.GetPreamble + Bytes;
  TFile.WriteAllBytes(TPath.Combine(ADir, AName), Bytes);
end;

var
  Root, Nested, Zipish: string;
  UriInsideZip: string;

{ TTestFileFind }

procedure TTestFileFind.FiltersParseAndApply;
var
  Bytes: Int64;
  Opts: TFindOptions;
  Text: TFindFilterText;
  Err: string;
  T0, Day, When, Parsed: TDateTime;
begin
  Assert.IsTrue(TryParseFindSize('', Bytes) and (Bytes = -1), 'empty size is no bound');
  Assert.IsTrue(TryParseFindSize('512', Bytes) and (Bytes = 512), 'plain bytes');
  Assert.IsTrue(TryParseFindSize('10k', Bytes) and (Bytes = 10 * 1024), 'K suffix');
  Assert.IsTrue(TryParseFindSize('2 MB', Bytes) and (Bytes = 2 * 1024 * 1024), 'M suffix with B');
  Assert.IsFalse(TryParseFindSize('abc', Bytes), 'text is not a size');
  Assert.IsFalse(TryParseFindSize('-5', Bytes), 'negative size');
  Assert.IsTrue(TryParseFindSize('1.5M', Bytes) and (Bytes = 1572864),
    'fractional megabytes');
  Assert.IsFalse(TryParseFindSize('1e20', Bytes), 'a size past the file-size range is rejected');
  Assert.IsFalse(TryParseFindSize('999999999T', Bytes), 'a huge suffix is rejected');

  T0 := EncodeDate(2025, 3, 4) + EncodeTime(10, 30, 0, 0);
  Opts := DefaultFindOptions('C:\x', '*.*');
  Opts.MinSize := 100;
  Opts.MaxSize := 200;
  Assert.IsTrue(FindEntryPassesFilters(Opts, False, 150, T0, 0), 'inside the size range');
  Assert.IsFalse(FindEntryPassesFilters(Opts, False, 99, T0, 0), 'below the range');
  Assert.IsFalse(FindEntryPassesFilters(Opts, False, 201, T0, 0), 'above the range');
  Assert.IsFalse(FindEntryPassesFilters(Opts, True, 0, T0, 0), 'folders drop out while a size bound is set');

  Opts := DefaultFindOptions('C:\x', '*.*');
  Opts.ModifiedFrom := T0;
  Opts.ModifiedTo := T0 + 1;
  Assert.IsTrue(FindEntryPassesFilters(Opts, False, 1, T0 + 0.5, 0), 'inside the date range');
  Assert.IsFalse(FindEntryPassesFilters(Opts, False, 1, T0 - 0.5, 0), 'before the range');
  Assert.IsFalse(FindEntryPassesFilters(Opts, True, 0, T0 + 2, 0), 'folder after the range');

  Opts := DefaultFindOptions('C:\x', '*.*');
  Opts.RequireAttr := faHidden or faReadOnly;
  Assert.IsTrue(FindEntryPassesFilters(Opts, False, 1, T0, faHidden or faReadOnly or faArchive),
    'all required attributes present');
  Assert.IsFalse(FindEntryPassesFilters(Opts, False, 1, T0, faHidden), 'one attribute missing');

  Opts := DefaultFindOptions('C:\x', '*.*');
  Text := Default(TFindFilterText);
  Text.SizeMin := '1K';
  Text.AttrHidden := fasSet;
  Text.AttrReadOnly := fasClear;
  Assert.IsTrue(ApplyFindFilterText(Opts, Text, Err), 'valid filters apply');
  Assert.AreEqual(Int64(1024), Opts.MinSize);
  Assert.AreEqual(Int64(-1), Opts.MaxSize);
  Assert.AreEqual(faHidden, Opts.RequireAttr, 'a set attribute is required');
  Assert.AreEqual(faReadOnly, Opts.ForbidAttr, 'a clear attribute is forbidden');
  Assert.IsTrue(FindEntryPassesFilters(Opts, False, 2048, T0, faHidden),
    'hidden and not read-only passes');
  Assert.IsFalse(FindEntryPassesFilters(Opts, False, 2048, T0, faHidden or faReadOnly),
    'a read-only entry is dropped');
  Assert.IsFalse(FindEntryPassesFilters(Opts, False, 2048, T0, 0),
    'a missing required attribute is dropped');
  Text := Default(TFindFilterText);
  Assert.IsTrue(ApplyFindFilterText(Opts, Text, Err), 'default filters apply');
  Assert.AreEqual(0, Opts.RequireAttr, 'ignored attributes require nothing');
  Assert.AreEqual(0, Opts.ForbidAttr, 'ignored attributes forbid nothing');
  Text.SizeMin := '1K';
  Text.SizeMax := 'oops';
  Assert.IsFalse(ApplyFindFilterText(Opts, Text, Err), 'a bad size is rejected');
  Assert.IsTrue(Err <> '', 'the rejection names the field');

  Day := EncodeDate(2021, 3, 4);
  When := Day + EncodeTime(10, 30, 45, 0);
  Assert.IsTrue(TryParseFindDate('', False, Parsed) and (Parsed = 0), 'empty date is no bound');
  Assert.IsTrue(TryParseFindDate('Mon ' + DateToStr(Day), False, Parsed) and SameDateTime(Parsed, Day),
    'a weekday before the date is ignored');
  Assert.IsTrue(TryParseFindDate('Tue. ' + DateToStr(Day), True, Parsed) and
    SameDateTime(Parsed, Day + 1 - 1 / MSecsPerDay),
    'a weekday and no time is the end of that day when asked');
  Assert.IsTrue(TryParseFindDate('Wed ' + DateToStr(Day) + ' ' + FormatDateTime('hh:nn:ss', When),
    True, Parsed) and SameDateTime(Parsed, When), 'a time after a weekday is kept');
  Assert.IsFalse(TryParseFindDate('Mon', False, Parsed), 'a day of week alone is not a date');
  Assert.IsFalse(TryParseFindDate('yesterday', False, Parsed), 'garbage is not a date');
end;

procedure TTestFileFind.HexPatternParsing;
var
  P: TArray<Integer>;
  E: string;
begin
  Assert.IsTrue(TryParseHexPattern('4D 5a,0x90;??', P, E), 'separators, prefix and wildcard');
  Assert.AreEqual(4, Integer(Length(P)));
  Assert.AreEqual(77, P[0]);
  Assert.AreEqual(90, P[1]);
  Assert.AreEqual(144, P[2]);
  Assert.AreEqual(-1, P[3]);
  Assert.IsTrue(TryParseHexPattern('4d5A', P, E) and (Length(P) = 2), 'no separators');
  Assert.IsFalse(TryParseHexPattern('', P, E), 'empty');
  Assert.IsFalse(TryParseHexPattern('4D5', P, E), 'odd digit count');
  Assert.IsFalse(TryParseHexPattern('4G', P, E), 'not a hex digit');
  Assert.IsFalse(TryParseHexPattern('4?', P, E), 'half a wildcard');
end;

procedure TTestFileFind.HexSearchFindsBytesAcrossReads;
const
  cBlock = 1024 * 1024;
var
  Dir, F: string;
  Data: TBytes;
  P: TArray<Integer>;
  E: string;
  Off: Int64;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2_find_hex_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(Dir);
  try
    SetLength(Data, cBlock + 100);
    FillChar(Data[0], Length(Data), 0);
    // The signature straddles the end of the first 1 MiB read.
    Data[cBlock - 2] := $DE;
    Data[cBlock - 1] := $AD;
    Data[cBlock] := $BE;
    Data[cBlock + 1] := $EF;
    F := TPath.Combine(Dir, 'blob.bin');
    TFile.WriteAllBytes(F, Data);
    TryParseHexPattern('de ad be ef', P, E);
    Assert.IsTrue(FileHexMatch(F, P, Off), 'signature found');
    Assert.AreEqual(Int64(cBlock - 2), Off, 'offset of the first byte');
    TryParseHexPattern('DE ?? BE EF', P, E);
    Assert.IsTrue(FileHexMatch(F, P, Off), 'wildcard byte');
    TryParseHexPattern('DE AD BE EE', P, E);
    Assert.IsFalse(FileHexMatch(F, P, Off), 'absent signature');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.HexFieldAndTextBothHaveToMatch;
var
  Dir, F: string;
  Opts: TFindOptions;
  Line: Integer;
  Snippet: string;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2_find_hex2_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(Dir);
  try
    F := TPath.Combine(Dir, 'a.bin');
    TFile.WriteAllBytes(F, TBytes.Create($00, $4D, $5A, $90, $00));
    Opts := DefaultFindOptions(Dir, '*.*', False);
    Opts.HexBytes := '4D 5A';
    Assert.IsTrue(FindContentMatch(F, Opts, Line, Snippet), 'bytes only');
    Assert.AreEqual('@ 0x00000001', Snippet, 'the offset is reported');
    Opts.HexBytes := '4D 5B';
    Assert.IsFalse(FindContentMatch(F, Opts, Line, Snippet), 'absent bytes');
    Opts.HexBytes := '4D 5A';
    Opts.ContainingText := 'nothere';
    Assert.IsFalse(FindContentMatch(F, Opts, Line, Snippet), 'bytes match but the text does not');
    Opts.HexBytes := 'zz';
    Opts.ContainingText := '';
    Assert.IsFalse(FindContentMatch(F, Opts, Line, Snippet), 'malformed bytes match nothing');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.TextAndHexFieldsConvert;
var
  Text: string;
begin
  Assert.AreEqual('48 65 6C 6C 6F', TextToHexString('Hello'));
  Assert.AreEqual('', TextToHexString(''));
  Assert.AreEqual('D0 9F', TextToHexString(#$041F), 'UTF-8 of a Cyrillic letter');
  Assert.IsTrue(TryHexToText('48 65 6c 6C 6f', Text), 'plain bytes');
  Assert.AreEqual('Hello', Text);
  Assert.IsTrue(TryHexToText('D0 9F', Text) and (Text = #$041F), 'multi-byte letter');
  Assert.IsFalse(TryHexToText('48 ??', Text), 'wildcard is not text');
  Assert.IsFalse(TryHexToText('FF FE', Text), 'bytes that are not UTF-8');
  Assert.IsFalse(TryHexToText('4', Text), 'half typed byte');
end;

procedure TTestFileFind.HexFieldKeepsPairsAndRefusesTheGaps;

  procedure Check(const AOld, ANew: string; ACursor: Integer;
    const AText: string; ACursorAfter: Integer; const AWhat: string);
  var
    Text: string;
    Cur: Integer;
  begin
    EditHexField(AOld, ANew, ACursor, Text, Cur);
    Assert.AreEqual(AText, Text, AWhat + ': text');
    Assert.AreEqual(ACursorAfter, Cur, AWhat + ': caret');
  end;

begin
  Check('', '4', 1, '4', 1, 'first digit');
  Check('4D', '4D5', 3, '4D 5', 4, 'third digit starts the next pair');
  Check('4D 5', '4D 5a', 5, '4D 5A', 5, 'lower case is raised');
  Check('4D 5A', '4DX 5A', 3, '4D 5A', 2, 'a non-hex character on the gap is dropped');
  Check('4D 5A', '4DF 5A', 3, '4D F0 5A', 4, 'a digit after a byte inserts a byte');
  Check('4D 5A', '14D 5A', 1, '1D 5A', 1, 'a digit replaces the first digit of the first byte');
  Check('71 77 07', '71 77 107', 7, '71 77 17', 7, 'a digit replaces the first digit of a later byte');
  Check('4D 5A', '4FD 5A', 2, '4F 5A', 2, 'a digit between the two digits replaces the second');
  Check('4D 5A', '4D? 5A', 3, '4D ?? 5A', 4, 'a wildcard on the gap inserts a wildcard byte');
  Check('4D 5A', '4DA 5A', 3, '4D A0 5A', 4, 'insert the first digit of a byte');
  Check('4D', '4DZ', 3, '4D', 2, 'a non-hex character is dropped');
  Check('', '0x4D, 0x5A', 10, '4D 5A', 5, 'pasted bytes are regrouped');
  Check('4D 5A', '4D5A', 2, '4D 5A', 2, 'backspace over the gap changes nothing');
  Check('4D 5A', '4D 5', 4, '4D 50', 4, 'a deleted digit becomes 0');
  Check('4D 5A', 'D 5A', 0, '0D 5A', 0, 'a deleted first digit becomes 0');
  Check('40 5A', '0 5A', 0, '5A', 0, 'a byte that turns 00 is removed');
  Check('4D 50', '4D 0', 3, '4D', 2, 'the last byte that turns 00 is removed');
  Check('4D 5', '4D ', 3, '4D', 2, 'a lone digit at the end is removed');
  Check('00', '0', 0, '', 0, 'the only byte that turns 00 is removed');
end;

procedure TTestFileFind.ContentSearchDecodesEncodings;
const
  Needle = #$041F#$0440#$0438#$0432#$0435#$0442; // Russian "hello"
var
  Dir, Body: string;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2_find_enc_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(Dir);
  try
    Body := 'first line' + #10 + 'second line ' + Needle + ' and more text to read' + #10;
    PutEncoded(Dir, 'utf8.txt', Body, TEncoding.UTF8, False);
    PutEncoded(Dir, 'utf8bom.txt', Body, TEncoding.UTF8, True);
    PutEncoded(Dir, 'utf16le.txt', Body, TEncoding.Unicode, True);
    PutEncoded(Dir, 'utf16be.txt', Body, TEncoding.BigEndianUnicode, True);
    PutEncoded(Dir, 'cp1251.txt', Body, TEncoding.GetEncoding(1251), False);
    PutEncoded(Dir, 'cp866.txt', Body, TEncoding.GetEncoding(866), False);
    PutEncoded(Dir, 'other.txt', 'nothing to see here', TEncoding.UTF8, False);
    Ev := TEvent.Create(nil, True, False, '');
    try
      WaitFind(Dir, '*.txt', False, Needle);
    finally
      Ev.Free;
    end;
    Assert.AreEqual(6, Integer(Length(Paths)));
    for var P in Paths do
      Assert.IsFalse(SameText('other.txt', ExtractFileName(P)));
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.Run;
begin
  Ev := TEvent.Create(nil, True, False, '');
  try
    Root := TPath.Combine(TPath.GetTempPath, 'mtn2-find-smoke');
    if TDirectory.Exists(Root) then
      TDirectory.Delete(Root, True);
    Nested := TPath.Combine(Root, 'sub');
    ForceDirectories(Nested);
    TFile.WriteAllText(TPath.Combine(Root, 'a.pas'), 'x');
    TFile.WriteAllText(TPath.Combine(Root, 'b.txt'), 'y');
    TFile.WriteAllText(TPath.Combine(Nested, 'c.pas'), 'z');
    TFile.WriteAllText(TPath.Combine(Nested, 'readme.md'), 'm');

    WaitFind(Root, '*.pas', True);
    Assert.IsTrue(Length(Paths) = 2, '*.pas with subfolders finds a.pas and sub\c.pas');
    WaitFind(Root, '*.pas', False);
    Assert.IsTrue(Length(Paths) = 1, '*.pas without subfolders finds only a.pas');
    WaitFind(Root, '*.*', True);
    Assert.IsTrue(Length(Paths) = 4, '*.* with subfolders finds every file');
    WaitFind(Root + '_missing', '*.*', True);
    Assert.IsTrue(Length(Paths) = 0, 'missing root finds nothing');

    // Simulate what Dual Panel does for archive URI (bug surface).
    UriInsideZip := PathToFileUri(TPath.Combine(Root, 'fake.zip')) + '!/docs';
    Zipish := FileUriToPath(UriInsideZip);
    System.Writeln('--- Archive URI round-trip');
    System.Writeln('  URI=', UriInsideZip);
    System.Writeln('  FileUriToPath=', Zipish);
    System.Writeln('  ExistsDir=', TDirectory.Exists(Zipish));
    WaitFind(Zipish, '*.*', True);

    // Correct root when inside zip should be archive base dir (parent of zip).
    WaitFind(TPath.GetDirectoryName(ArchiveBasePath(UriInsideZip)), '*.pas', True);
  finally
    Ev.Free;
  end;
end;

procedure TTestFileFind.SessionTouchedOnlyByItsOwnFiles;
var
  Hits: TArray<TFindHit>;
  Id: string;
begin
  SetLength(Hits, 2);
  Hits[0].Path := 'C:\Data\One\a.txt';
  Hits[1].Path := 'C:\Data\Two\b.txt';
  Id := RegisterFindSession('C:\Data', '*.txt', Hits);
  Assert.IsTrue(FindSessionTouchesPath(Id, 'C:\Data\One\a.txt'), 'a hit itself');
  Assert.IsTrue(FindSessionTouchesPath(Id, 'c:\data\one'), 'the folder of a hit, any case');
  Assert.IsTrue(FindSessionTouchesPath(Id, 'C:\Data'), 'a parent folder');
  Assert.IsFalse(FindSessionTouchesPath(Id, 'C:\Data\Three'), 'a sibling folder');
  Assert.IsFalse(FindSessionTouchesPath(Id, 'C:\Data\On'), 'a name prefix is not a parent');
  Assert.IsFalse(FindSessionTouchesPath(Id, ''), 'no path');
end;

procedure TTestFileFind.ResultLimitIsReportedOnlyWhenMoreMatchesExist;
var
  Dir: string;
  Opts: TFindOptions;
  Count: Integer;
  Truncated: Boolean;

  procedure RunFind;
  var
    Done: TEvent;
    Tick: Cardinal;
  begin
    Done := TEvent.Create;
    try
      FindFilesAsync(Opts, nil,
        procedure(AFoundCount: Integer; const ACurrentDir: string) begin end,
        procedure(const AHits: TArray<TFindHit>; const AError: TVfsError;
          ATruncated: Boolean)
        begin
          Count := Length(AHits);
          Truncated := ATruncated;
          Done.SetEvent;
        end);
      Tick := GetTickCount;
      while Done.WaitFor(50) <> wrSignaled do
      begin
        CheckSynchronize;
        if GetTickCount - Tick > 15000 then
          Assert.Fail('find timed out');
      end;
    finally
      Done.Free;
    end;
  end;

begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-find-limit-' + TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  try
    for var I := 1 to 3 do
      TFile.WriteAllText(TPath.Combine(Dir, Format('f%d.txt', [I])), 'x');
    Opts := DefaultFindOptions(Dir, '*.txt', False);
    Opts.MaxResults := 3;
    RunFind;
    Assert.AreEqual<Integer>(3, Count, 'exactly the limit');
    Assert.IsFalse(Truncated, 'no match beyond the limit');
    Opts.MaxResults := 2;
    RunFind;
    Assert.AreEqual<Integer>(2, Count, 'capped at the limit');
    Assert.IsTrue(Truncated, 'a further match exists');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

function RunFind(const AOptions: TFindOptions): TArray<TFindHit>;
var
  Found: TArray<TFindHit>;
  Done: TEvent;
  Tick: Cardinal;
begin
  Done := TEvent.Create;
  try
    FindFilesAsync(AOptions, nil,
      procedure(AFoundCount: Integer; const ACurrentDir: string) begin end,
      procedure(const AHits: TArray<TFindHit>; const AError: TVfsError;
        ATruncated: Boolean)
      begin
        Found := AHits;
        Done.SetEvent;
      end);
    Tick := GetTickCount;
    while Done.WaitFor(50) <> wrSignaled do
    begin
      CheckSynchronize;
      if GetTickCount - Tick > 30000 then
        Assert.Fail('find timed out');
    end;
    CheckSynchronize;
    Result := Found;
  finally
    Done.Free;
  end;
end;

procedure TTestFileFind.ChosenEncodingDecidesWhatTextIsSearched;
const
  cWord = #$041F#$0440#$0438#$0432#$0435#$0442;
var
  Dir: string;
  Opts: TFindOptions;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-find-enc-' + TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  try
    TFile.WriteAllBytes(TPath.Combine(Dir, 'seven.txt'),
      EncodeTextBytes('say ' + cWord + ' now', tfeUtf7));
    Opts := DefaultFindOptions(Dir, '*.txt', False);
    Opts.ContainingText := cWord;
    Assert.AreEqual<Integer>(0, Length(RunFind(Opts)),
      'UTF-7 is plain ASCII to the detector, so the word is not seen');
    Opts.ForceEncoding := True;
    Opts.Encoding := tfeUtf7;
    Assert.AreEqual<Integer>(1, Length(RunFind(Opts)), 'found once the code page is chosen');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure MakeZip(const APath: string);
var
  Zip: TZipFile;
begin
  Zip := TZipFile.Create;
  try
    Zip.Open(APath, zmWrite);
    Zip.Add(TEncoding.UTF8.GetBytes('first line' + #10 + 'the needle is here'), 'inner/note.txt');
    Zip.Add(TEncoding.UTF8.GetBytes('nothing to see'), 'other.txt');
    Zip.Close;
  finally
    Zip.Free;
  end;
end;

procedure TTestFileFind.SearchScopesRespectDepthMasksAndPreviousHits;
var
  Dir, Sub, Deep, Root, Mask, Err: string;
  C: TFindWalkCriteria;
  O: TFindOptions;

  function Count: Integer;
  begin
    Assert.IsTrue(TryPrepareFindWalk(C, Root, Mask, O, Err), Err);
    Result := Length(RunFind(O));
  end;

begin
  Dir := TPath.Combine(TPath.GetTempPath, TPath.GetGUIDFileName(False));
  Sub := TPath.Combine(Dir, 'build-temp');
  Deep := TPath.Combine(Sub, 'nested');
  TDirectory.CreateDirectory(Deep);
  try
    for var Folder in TArray<string>.Create(Dir, Sub, Deep) do
      TFile.WriteAllText(TPath.Combine(Folder, 'one.txt'), 'text');
    C := Default(TFindWalkCriteria);
    C.RootPath := Dir;
    C.Mask := '*.txt';
    C.Subdirs := True;
    Assert.AreEqual<Integer>(3, Count);
    C.Area.Depth := '0';
    Assert.AreEqual<Integer>(1, Count);
    C.Area.Depth := '1';
    Assert.AreEqual<Integer>(2, Count);
    C.Area.Depth := '-2';
    Assert.IsFalse(TryPrepareFindWalk(C, Root, Mask, O, Err));
    C.Area.Depth := '';
    C.Area.ExcludeDirs := '.git;build*';
    Assert.AreEqual<Integer>(1, Count);
    C.Area.ExcludeDirs := '';
    C.Area.Scope := fscCurrentOnly;
    Assert.AreEqual<Integer>(1, Count);
    C.Area.Scope := fscFolders;
    C.Area.Paths := Sub + ';' + Sub + ';' + Deep;
    Assert.AreEqual<Integer>(2, Count, 'overlapping roots');
    C.Area.Scope := fscPanels;
    C.Area.OtherRoot := Deep;
    C.Area.Depth := '0';
    Assert.AreEqual<Integer>(2, Count);
    C.Area.Scope := fscSelection;
    C.SelectedNames := ['build-temp'];
    Assert.AreEqual<Integer>(1, Count);
    Assert.AreEqual(TPath.Combine(Sub, 'one.txt'), RunFind(O)[0].Path);
    C.SelectedNames := nil;
    C.Area.Scope := fscResults;
    Assert.IsFalse(TryPrepareFindWalk(C, Root, Mask, O, Err));
    C.Area.Previous := [TPath.Combine(Deep, 'one.txt'), Sub];
    Assert.AreEqual<Integer>(1, Count);
    C.Area.Scope := fscDrives;
    C.Area.Paths := 'C;D:;C';
    Assert.IsTrue(TryPrepareFindWalk(C, Root, Mask, O, Err));
    Assert.AreEqual<Integer>(2, Length(O.Roots));
    C.Area.Paths := 'bad';
    Assert.IsFalse(TryPrepareFindWalk(C, Root, Mask, O, Err));
    C.Area.Scope := fscPath;
    Assert.IsTrue(TryPrepareFindWalk(C, Root, Mask, O, Err));
    Assert.IsFalse(O.Subdirs);
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.InverseSearchRequiresReadableContent;
var
  Dir, Snippet: string;
  O: TFindOptions;
  Line: Integer;
  Hits: TArray<TFindHit>;
begin
  Dir := TPath.Combine(TPath.GetTempPath, TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  try
    TFile.WriteAllText(TPath.Combine(Dir, 'match.txt'), 'first' + #10 + 'needle');
    TFile.WriteAllText(TPath.Combine(Dir, 'empty.txt'), '');
    TFile.WriteAllText(TPath.Combine(Dir, 'other.txt'), 'other');
    O := DefaultFindOptions(Dir, '*.txt');
    O.Area.Inverse := True;
    O.ContainingText := 'needle';
    Assert.IsFalse(FindContentMatch(TPath.Combine(Dir, 'missing.txt'), O, Line, Snippet));
    Hits := RunFind(O);
    Assert.AreEqual<Integer>(2, Length(Hits));
    for var Hit in Hits do
    begin
      Assert.IsFalse(Hit.Path.EndsWith('match.txt'));
      Assert.AreEqual(0, Hit.Line);
      Assert.AreEqual('', Hit.Snippet);
    end;
    O.UseRegex := True;
    O.ContainingText := '^nee.*';
    Assert.AreEqual<Integer>(2, Length(RunFind(O)));
    O.ContainingText := '';
    O.HexBytes := '6E 65 ?? 64';
    Assert.IsFalse(FindContentMatch(TPath.Combine(Dir, 'missing.txt'), O, Line, Snippet));
    Assert.AreEqual<Integer>(2, Length(RunFind(O)));
    MakeZip(TPath.Combine(Dir, 'pack.zip'));
    O.SearchArchives := True;
    Assert.AreEqual<Integer>(3, Length(RunFind(O)));
    O.Area.Inverse := False;
    Hits := RunFind(O);
    Assert.AreEqual<Integer>(2, Length(Hits));
    O.Area.ExcludeDirs := 'inn*';
    Assert.AreEqual<Integer>(1, Length(RunFind(O)));
    O.Area.ExcludeDirs := '';
    O.MaxDepth := 0;
    Assert.AreEqual<Integer>(1, Length(RunFind(O)));
    O.MaxDepth := 1;
    O.Area.Scope := fscResults;
    O.Area.Previous := [Hits[0].Path, Hits[1].Path];
    O.HexBytes := '';
    Assert.AreEqual<Integer>(2, Length(RunFind(O)), 'only previous archive members');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.SearchLimitsRootToSelectedFilesAndFolders;
var
  Dir, Folder: string;
  Opts: TFindOptions;
begin
  Dir := TPath.Combine(TPath.GetTempPath, TPath.GetGUIDFileName(False));
  Folder := TPath.Combine(Dir, 'picked');
  TDirectory.CreateDirectory(TPath.Combine(Folder, 'deep'));
  try
    TFile.WriteAllText(TPath.Combine(Dir, 'one.txt'), 'a');
    TFile.WriteAllText(TPath.Combine(Dir, 'other.txt'), 'b');
    TFile.WriteAllText(TPath.Combine(Folder, 'two.txt'), 'c');
    TFile.WriteAllText(TPath.Combine(TPath.Combine(Folder, 'deep'), 'three.txt'), 'd');
    MakeZip(TPath.Combine(Dir, 'pack.zip'));
    Opts := DefaultFindOptions(Dir, '*.txt', False);
    Opts.SearchArchives := True;
    Opts.SelectedNames := ['one.txt', 'picked'];
    Assert.AreEqual<Integer>(2, Length(RunFind(Opts)));
    Opts.Subdirs := True;
    Assert.AreEqual<Integer>(3, Length(RunFind(Opts)));
    Opts.SelectedNames := ['pack.zip'];
    Assert.AreEqual<Integer>(2, Length(RunFind(Opts)));
    Opts.SelectedNames := ['missing'];
    Assert.AreEqual<Integer>(0, Length(RunFind(Opts)));
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.ArchivesAreSearchedOnlyWhenAsked;
var
  Dir: string;
  Opts: TFindOptions;
  Hits: TArray<TFindHit>;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-find-zip-' + TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  try
    MakeZip(TPath.Combine(Dir, 'pack.zip'));
    Opts := DefaultFindOptions(Dir, '*.txt', True);
    Opts.ContainingText := 'needle';
    Assert.AreEqual<Integer>(0, Length(RunFind(Opts)), 'archives are left alone by default');
    Opts.SearchArchives := True;
    Hits := RunFind(Opts);
    Assert.AreEqual<Integer>(1, Length(Hits), 'one entry holds the text');
    Assert.AreEqual<Integer>(2, Hits[0].Line, 'line of the match');
    Assert.IsTrue(Hits[0].HasEntry, 'entry data is kept');
    Opts.ContainingText := '';
    Opts.Mask := '*.txt';
    Assert.AreEqual<Integer>(2, Length(RunFind(Opts)), 'name-only search lists both entries');
    Opts.ContainingText := 'absent';
    Assert.AreEqual<Integer>(0, Length(RunFind(Opts)), 'text that is nowhere');
    Opts.ContainingText := 'needle';
    Opts.Subdirs := False;
    Assert.AreEqual<Integer>(0, Length(RunFind(Opts)),
      'a folder inside the archive is skipped without subfolders');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.EncryptedArchiveEntriesAreListedButNotRead;
var
  Dir, ZipPath: string;
  Bytes: TBytes;
  I: Integer;
  Opts: TFindOptions;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-find-zipenc-' + TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  try
    ZipPath := TPath.Combine(Dir, 'pack.zip');
    MakeZip(ZipPath);
    // Set the "encrypted" bit in every central-directory header.
    Bytes := TFile.ReadAllBytes(ZipPath);
    for I := 0 to Length(Bytes) - 47 do
      if (Bytes[I] = $50) and (Bytes[I + 1] = $4B) and (Bytes[I + 2] = 1) and
         (Bytes[I + 3] = 2) then
        Bytes[I + 8] := Bytes[I + 8] or 1;
    TFile.WriteAllBytes(ZipPath, Bytes);
    Opts := DefaultFindOptions(Dir, '*.txt', True);
    Opts.SearchArchives := True;
    Assert.AreEqual<Integer>(2, Length(RunFind(Opts)), 'names are listed from the directory');
    Opts.ContainingText := 'needle';
    Assert.AreEqual<Integer>(0, Length(RunFind(Opts)), 'content cannot be read');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.ArchiveHitsNameTheArchiveAndTheEntry;
var
  Dir, ZipPath, Archive, Inner: string;
  Opts: TFindOptions;
  Hits: TArray<TFindHit>;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-find-zipname-' + TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  try
    ZipPath := TPath.Combine(Dir, 'pack.zip');
    MakeZip(ZipPath);
    Opts := DefaultFindOptions(Dir, '*.txt', True);
    Opts.ContainingText := 'needle';
    Opts.SearchArchives := True;
    Hits := RunFind(Opts);
    Assert.AreEqual<Integer>(1, Length(Hits));
    Assert.IsTrue(SplitArchiveHit(Hits[0].Path, Archive, Inner), 'the hit is an entry URI');
    Assert.IsTrue(SameText(ZipPath, Archive), 'archive path: ' + Archive);
    Assert.AreEqual('inner/note.txt', Inner);
    Assert.AreEqual(Hits[0].Path, FindHitUri(Hits[0].Path), 'opens as the entry itself');
    Assert.AreEqual('pack.zip : inner/note.txt', FindHitDisplayName(Dir, Hits[0].Path));
    Assert.IsFalse(SplitArchiveHit(TPath.Combine(Dir, 'plain.txt'), Archive, Inner),
      'a local path is no archive hit');
  finally
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.SessionDropsRemovedHitsOnly;
var
  Hits: TArray<TFindHit>;
  Id: string;
  Under, Left: TArray<string>;
  Data: TFindSessionData;
begin
  SetLength(Hits, 3);
  Hits[0].Path := 'C:\Data\One\a.txt';
  Hits[1].Path := 'C:\Data\One\b.txt';
  Hits[2].Path := 'C:\Data\Two\c.txt';
  Id := RegisterFindSession('C:\Data', '*.txt', Hits);
  Under := FindSessionHitsUnder(Id, ['c:\data\one']);
  Assert.AreEqual<Integer>(2, Length(Under), 'hits under a folder');
  Assert.AreEqual<Integer>(3, Length(FindSessionHitsUnder(Id, [''])), 'unknown path selects all');
  Assert.AreEqual<Integer>(1, RemoveFindSessionHits(Id, ['C:\DATA\one\A.TXT']), 'removed count');
  Assert.IsTrue(TryGetFindSession(Id, Data));
  Assert.AreEqual<Integer>(2, Length(Data.Hits));
  Left := FindSessionHitsUnder(Id, ['C:\Data']);
  Assert.AreEqual('C:\Data\One\b.txt', Left[0]);
  Assert.AreEqual<Integer>(0, RemoveFindSessionHits(Id, ['C:\Data\Nope.txt']), 'unknown path');
end;

procedure TTestFileFind.BranchMarkSurvivesHitRemoval;
var
  Hits: TArray<TFindHit>;
  Id: string;
  Data: TFindSessionData;
begin
  SetLength(Hits, 1);
  Hits[0].Path := 'C:\Data\a.txt';
  Id := RegisterFindSession('C:\Data', '*.*', Hits);
  Assert.IsTrue(TryGetFindSession(Id, Data));
  Assert.IsFalse(Data.Branch, 'a search session is not a branch');
  SetFindSessionBranch('missing-branch-session', 'readme.txt', 3);
  Assert.IsFalse(TryGetFindSession('missing-branch-session', Data),
    'a missing session is not created');
  SetFindSessionBranch(Id, 'readme.txt', 3);
  Assert.IsTrue(TryGetFindSession(Id, Data));
  Assert.IsTrue(Data.Branch, 'marked as a branch');
  Assert.AreEqual('readme.txt', Data.BranchOriginName, 'origin row');
  Assert.AreEqual(3, Data.BranchOriginViewPos, 'origin view offset');
  Assert.AreEqual<Integer>(1, RemoveFindSessionHits(Id, ['C:\Data\a.txt']), 'removed count');
  Assert.IsTrue(TryGetFindSession(Id, Data));
  Assert.IsTrue(Data.Branch, 'removing a hit keeps the branch');
  Assert.AreEqual('readme.txt', Data.BranchOriginName, 'origin row kept');
  SetLength(Hits, 1);
  Hits[0].Path := 'C:\Data\b.txt';
  Assert.IsTrue(UpdateFindSession(Id, 'C:\Data', '*.*', Hits), 'hits replaced');
  Assert.IsTrue(TryGetFindSession(Id, Data));
  Assert.IsTrue(Data.Branch, 'replacing hits keeps the branch');
  Assert.AreEqual('readme.txt', Data.BranchOriginName, 'origin row still kept');
  Assert.AreEqual(3, Data.BranchOriginViewPos, 'origin view offset still kept');
  Assert.AreEqual('C:\Data\b.txt', Data.Hits[0].Path, 'the new hit is stored');
end;

procedure TTestFileFind.HitsCarryTheFileInfoTheWalkRead;
var
  Dir: string;
  Found: TArray<TFindHit>;
  Done: TEvent;
  Tick: Cardinal;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-find-info-' + TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  Done := TEvent.Create;
  try
    TFile.WriteAllText(TPath.Combine(Dir, 'a.txt'), '12345');
    FindFilesAsync(DefaultFindOptions(Dir, '*.txt', False), nil,
      procedure(AFoundCount: Integer; const ACurrentDir: string) begin end,
      procedure(const AHits: TArray<TFindHit>; const AError: TVfsError;
      ATruncated: Boolean)
      begin
        Found := AHits;
        Done.SetEvent;
      end);
    Tick := GetTickCount;
    while Done.WaitFor(50) <> wrSignaled do
    begin
      CheckSynchronize;
      if GetTickCount - Tick > 15000 then
        Assert.Fail('find timed out');
    end;
    CheckSynchronize;
    Assert.IsTrue(Length(Found) = 1, 'one hit');
    Assert.IsTrue(Found[0].HasEntry, 'the hit keeps what the walk read');
    Assert.IsTrue(Found[0].Entry.Size = 5, 'size of the file');
    Assert.IsFalse(Found[0].Entry.IsDirectory, 'a file');
    Assert.IsTrue(Found[0].Entry.ModificationTime > 0, 'modification time');
  finally
    Done.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

function MakeJunction(const ALink, ATarget: string): Boolean;
var
  SI: TStartupInfo;
  PI: TProcessInformation;
  Cmd: string;
  Code: DWORD;
begin
  Cmd := 'cmd.exe /c mklink /J "' + ALink + '" "' + ATarget + '"';
  UniqueString(Cmd);
  FillChar(SI, SizeOf(SI), 0);
  SI.cb := SizeOf(SI);
  SI.dwFlags := STARTF_USESHOWWINDOW;
  SI.wShowWindow := SW_HIDE;
  if not CreateProcess(nil, PChar(Cmd), nil, nil, False, CREATE_NO_WINDOW, nil,
       nil, SI, PI) then
    Exit(False);
  WaitForSingleObject(PI.hProcess, 15000);
  GetExitCodeProcess(PI.hProcess, Code);
  CloseHandle(PI.hProcess);
  CloseHandle(PI.hThread);
  Result := (Code = 0) and TDirectory.Exists(ALink);
end;

procedure TTestFileFind.RecursiveWalkDoesNotEnterJunctions;
var
  Dir, Sub: string;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-find-loop-' + TPath.GetGUIDFileName(False));
  Sub := TPath.Combine(Dir, 'sub');
  TDirectory.CreateDirectory(Sub);
  try
    TFile.WriteAllText(TPath.Combine(Dir, 'a.txt'), 'x');
    Assert.IsTrue(MakeJunction(TPath.Combine(Sub, 'loop'), Dir),
      'the test junction is created');
    Ev := TEvent.Create(nil, True, False, '');
    try
      WaitFind(Dir, '*.txt', True);
    finally
      Ev.Free;
      Ev := nil;
    end;
    Assert.AreEqual<Integer>(1, Length(Paths),
      'a junction back to an ancestor is not walked');
  finally
    RemoveDirectory(PChar(TPath.Combine(Sub, 'loop')));
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestFileFind.PrepareFindWalkNormalizesAndGuards;
var
  C: TFindWalkCriteria;
  Root, Mask, Err: string;
  Opts: TFindOptions;
begin
  C := Default(TFindWalkCriteria);
  C.Mask := '  ';
  C.RootPath := '';
  Assert.IsFalse(TryPrepareFindWalk(C, Root, Mask, Opts, Err), 'empty root');
  Assert.AreEqual('No search path', Err, 'empty root message');
  Assert.AreEqual('*.*', Mask, 'empty mask becomes *.*');

  C.RootPath := 'C:';
  C.Mask := '*.pas';
  Assert.IsTrue(TryPrepareFindWalk(C, Root, Mask, Opts, Err), 'drive root ok');
  Assert.AreEqual('C:' + PathDelim, Root, 'drive gets path delim');
  Assert.AreEqual('*.pas', Mask, 'mask kept');
  Assert.AreEqual(Root, Opts.RootPath, 'opts root matches');

  C.RootPath := 'C:\Work';
  C.UseRegex := True;
  C.ContainingText := '[';
  Assert.IsFalse(TryPrepareFindWalk(C, Root, Mask, Opts, Err), 'bad regex');
  Assert.IsTrue(Err.StartsWith('Invalid regex:'), 'regex prefix');

  C.UseRegex := False;
  C.ContainingText := '';
  C.HexMode := True;
  C.HexText := '4G';
  Assert.IsFalse(TryPrepareFindWalk(C, Root, Mask, Opts, Err), 'bad hex');
  Assert.IsTrue(Err.StartsWith('Invalid hex:'), 'hex prefix');

  C.HexMode := True;
  C.HexText := '4D 5A';
  C.ContainingText := 'ignored';
  Assert.IsTrue(TryPrepareFindWalk(C, Root, Mask, Opts, Err), 'hex walk ok');
  Assert.AreEqual('', Opts.ContainingText, 'hex clears text');
  Assert.AreEqual('4D 5A', Opts.HexBytes, 'hex bytes kept');

  C.HexMode := False;
  C.HexText := '';
  C.ContainingText := 'needle';
  C.Filters.SizeMin := 'not-a-size';
  Assert.IsFalse(TryPrepareFindWalk(C, Root, Mask, Opts, Err), 'bad size');
  Assert.IsTrue(Pos('size', LowerCase(Err)) > 0, 'size error names the field');
end;

procedure TTestFileFind.PlainTextBufferScanPreservesLineNumbersAndWholeWords;
var
  Opts: TFindOptions;
  Data: TBytes;
  Line: Integer;
  Snippet: string;
begin
  Data := TEncoding.UTF8.GetBytes(
    'prefixed_word' + #13#10 +
    'second line' + #10 +
    '  exact WORD here  ' + #13#10 +
    'line ' + #$041F#$0440#$0438#$0432#$0435#$0442 + ' end');
  Opts := DefaultFindOptions('C:\', '*.*', False);
  Opts.ContainingText := 'word';
  Opts.CaseSensitive := False;
  Opts.WholeWords := True;
  Assert.IsTrue(FindBytesMatch(Data, Opts, Line, Snippet), 'whole-word ASCII match');
  Assert.AreEqual(3, Line, 'CRLF and LF counted before whole-word hit');
  Assert.AreEqual('exact WORD here', Snippet, 'trimmed snippet of matching line');

  Opts.CaseSensitive := True;
  Assert.IsFalse(FindBytesMatch(Data, Opts, Line, Snippet), 'case-sensitive skips uppercase');

  Opts.CaseSensitive := False;
  Opts.WholeWords := False;
  Opts.ContainingText := #$043F#$0440#$0438#$0432#$0435#$0442;
  Assert.IsTrue(FindBytesMatch(Data, Opts, Line, Snippet), 'case-insensitive Cyrillic match');
  Assert.AreEqual(4, Line, 'Cyrillic hit line number');

  Opts.Area.Inverse := True;
  Assert.IsFalse(FindBytesMatch(Data, Opts, Line, Snippet), 'inverse rejects matching file');
  Opts.ContainingText := 'absent-token';
  Assert.IsTrue(FindBytesMatch(Data, Opts, Line, Snippet), 'inverse accepts non-matching file');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestFileFind);

end.

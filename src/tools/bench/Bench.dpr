program Bench;

{ Timings of the file-manager core on generated data, used by
  src\tools\measure.ps1. The units are the ones the program runs on; nothing is
  drawn on screen.

    Bench gen <root>             creates the test data under <root>
    Bench <scenario> <root>      runs one scenario, prints name=value lines

  Scenarios: list10k, list100k, zip, findname, findtext, bigfile. Every
  scenario runs once unmeasured, so the file system cache is warm, and then
  reports the median of cRuns runs. A result that does not match the generated
  data stops the program with exit code 1. }

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Diagnostics,
  System.Zip, System.Math, System.Generics.Collections,
  uVfsTypes, uFileVfs, uZipVfs, uPanelModel, uFileFind, uEditorDoc,
  uEditorSearch;

const
  cRuns = 5;
  cListSmall = 10000;
  cListLarge = 100000;
  cZipEntries = 10000;
  cTreeDirs = 1000;
  cTreeFiles = 100;       // per folder
  cTreeLogEvery = 10;     // every 10th file is a .log
  cTextFiles = 5000;
  cTextFileSize = 64 * 1024;
  cTextHitEvery = 100;
  cBigFileBytes = Int64(1024) * 1024 * 1024;
  cNeedle = 'needle-7f3a';
  cTimeoutMs = 10 * 60 * 1000;

procedure Check(ACondition: Boolean; const AMessage: string);
begin
  if not ACondition then
    raise Exception.Create(AMessage);
end;

procedure Report(const AName: string; AValue: Double);
begin
  Writeln(AName, '=', FormatFloat('0.###', AValue, TFormatSettings.Invariant));
end;

function Median(AValues: TArray<Double>): Double;
begin
  TArray.Sort<Double>(AValues);
  Result := AValues[Length(AValues) div 2];
end;

function ElapsedMs(const AWatch: TStopwatch): Double;
begin
  Result := AWatch.Elapsed.TotalMilliseconds;
end;

// Runs the main-thread queue until ADone, as the window's message loop does.
procedure WaitFor(const ADone: TFunc<Boolean>);
var
  Watch: TStopwatch;
begin
  Watch := TStopwatch.StartNew;
  while not ADone() do
  begin
    CheckSynchronize(1);
    Check(Watch.ElapsedMilliseconds < cTimeoutMs, 'timeout');
  end;
end;

// ---------------------------------------------------------------- data

procedure FillFolder(const ADir: string; ACount: Integer);
var
  I: Integer;
begin
  TDirectory.CreateDirectory(ADir);
  for I := 1 to ACount do
    TFile.Create(TPath.Combine(ADir, Format('file%.6d.dat', [I]))).Free;
end;

function TextBlock(ASize: Integer; AWithNeedle: Boolean): TBytes;
var
  Text: TStringBuilder;
  Line: Integer;
begin
  Text := TStringBuilder.Create;
  try
    Line := 0;
    while Text.Length < ASize do
    begin
      Inc(Line);
      Text.Append('record ').Append(Line)
        .Append(' status ok, nothing of interest in this line of sample text').Append(#13#10);
    end;
    if AWithNeedle then
      Text.Append(cNeedle).Append(#13#10);
    Result := TEncoding.UTF8.GetBytes(Text.ToString);
  finally
    Text.Free;
  end;
end;

procedure Generate(const ARoot: string);
var
  D, F: Integer;
  Dir, Ext, ZipDir: string;
  Plain, Hit, Block: TBytes;
  Zip: TZipFile;
  Big: TFileStream;
  Written: Int64;
begin
  FillFolder(TPath.Combine(ARoot, 'list10k'), cListSmall);
  FillFolder(TPath.Combine(ARoot, 'list100k'), cListLarge);

  for D := 1 to cTreeDirs do
  begin
    Dir := TPath.Combine(ARoot, Format('tree\dir%.4d', [D]));
    TDirectory.CreateDirectory(Dir);
    for F := 1 to cTreeFiles do
    begin
      if F mod cTreeLogEvery = 0 then Ext := '.log' else Ext := '.dat';
      TFile.Create(TPath.Combine(Dir, Format('item%.3d%s', [F, Ext]))).Free;
    end;
  end;

  Plain := TextBlock(cTextFileSize, False);
  Hit := TextBlock(cTextFileSize, True);
  for F := 1 to cTextFiles do
  begin
    Dir := TPath.Combine(ARoot, Format('text\dir%.2d', [F mod 50]));
    TDirectory.CreateDirectory(Dir);
    if F mod cTextHitEvery = 0 then Block := Hit else Block := Plain;
    TFile.WriteAllBytes(TPath.Combine(Dir, Format('note%.5d.txt', [F])), Block);
  end;

  ZipDir := TPath.Combine(ARoot, 'zip');
  TDirectory.CreateDirectory(ZipDir);
  Zip := TZipFile.Create;
  try
    Zip.Open(TPath.Combine(ZipDir, 'flat.zip'), zmWrite);
    for F := 1 to cZipEntries do
      Zip.Add(TBytes.Create(Ord('x')), Format('entry%.6d.txt', [F]));
    Zip.Close;
  finally
    Zip.Free;
  end;

  Block := TextBlock(1024 * 1024, False);
  Big := TFileStream.Create(TPath.Combine(ARoot, 'big.log'), fmCreate);
  try
    Written := 0;
    while Written < cBigFileBytes do
    begin
      Big.WriteBuffer(Block[0], Length(Block));
      Inc(Written, Length(Block));
    end;
    Block := TEncoding.UTF8.GetBytes(cNeedle + #13#10);
    Big.WriteBuffer(Block[0], Length(Block));
  finally
    Big.Free;
  end;
end;

// ---------------------------------------------------------------- scenarios

// From opening a folder in a panel to its sorted rows being ready to draw.
function OpenInPanel(const AVfs: IVirtualFileSystem; const AUri: string;
  ACount: Integer): Double;
var
  Model: IPanelModel;
  Watch: TStopwatch;
begin
  Model := TFilePanelModel.Create(AVfs);
  Watch := TStopwatch.StartNew;
  Model.Open(AUri);
  WaitFor(
    function: Boolean
    begin
      Result := not Model.IsLoading;
    end);
  Result := ElapsedMs(Watch);
  // The '..' row comes on top of the files.
  Check(Model.ItemCount = ACount + 1,
    Format('%s: %d rows instead of %d', [AUri, Model.ItemCount, ACount + 1]));
  Model.Close;
end;

procedure RunList(const AName, AUri: string; const AVfs: IVirtualFileSystem;
  ACount: Integer);
var
  Times: TArray<Double>;
  I: Integer;
  Vfs: IVirtualFileSystem;
begin
  // Holds the provider: a const parameter alone does not count as a reference,
  // and the first model would free it.
  Vfs := AVfs;
  OpenInPanel(Vfs, AUri, ACount);
  SetLength(Times, cRuns);
  for I := 0 to cRuns - 1 do
    Times[I] := OpenInPanel(Vfs, AUri, ACount);
  Report(AName + '_ms', Median(Times));
end;

function FindOnce(const AOptions: TFindOptions; AExpected: Integer): Double;
var
  Watch: TStopwatch;
  Done: Boolean;
  Found: Integer;
begin
  Done := False;
  Found := -1;
  Watch := TStopwatch.StartNew;
  FindFilesAsync(AOptions, nil, nil,
    procedure(const AHits: TArray<TFindHit>; const AError: TVfsError; ATruncated: Boolean)
    begin
      Found := Length(AHits);
      Done := True;
    end);
  WaitFor(
    function: Boolean
    begin
      Result := Done;
    end);
  Result := ElapsedMs(Watch);
  Check(Found = AExpected, Format('%d hits instead of %d', [Found, AExpected]));
end;

procedure RunFind(const AName: string; const AOptions: TFindOptions;
  AExpected: Integer);
var
  Times: TArray<Double>;
  I: Integer;
begin
  FindOnce(AOptions, AExpected);
  SetLength(Times, cRuns);
  for I := 0 to cRuns - 1 do
    Times[I] := FindOnce(AOptions, AExpected);
  Report(AName + '_ms', Median(Times));
end;

procedure RunBigFile(const APath: string);
var
  Doc: TEditorDoc;
  Watch: TStopwatch;
  Walk: TSearchWalk;
  Options: TSearchOptions;
  First, Full, Jump, Search: TArray<Double>;
  Run, I, Lines: Integer;
begin
  SetLength(First, cRuns);
  SetLength(Full, cRuns);
  SetLength(Jump, cRuns);
  SetLength(Search, cRuns);
  RandSeed := 1;
  for Run := -1 to cRuns - 1 do
  begin
    Doc := TEditorDoc.Create(TFileVirtualFileSystem.Create);
    try
      Watch := TStopwatch.StartNew;
      Doc.OpenAsync(PathToFileUri(APath), False);
      WaitFor(
        function: Boolean
        begin
          Result := Doc.Ready and (Doc.LineCount > 100);
        end);
      if Run >= 0 then
        First[Run] := ElapsedMs(Watch);
      WaitFor(
        function: Boolean
        begin
          Result := Doc.Ready and not Doc.Indexing;
        end);
      Check(Doc.Streaming, 'the file is expected to be read as a stream');
      Lines := Doc.LineCount;
      Check(Doc.GetLine(Lines - 1) = cNeedle, 'unexpected last line');
      if Run < 0 then
      begin
        Report('bigfile_lines', Lines);
        Continue;
      end;
      Full[Run] := ElapsedMs(Watch);

      // A screen of 50 lines at a random place in the file.
      Watch := TStopwatch.StartNew;
      for I := 1 to 100 do
      begin
        var Top := Random(Lines - 50);
        for var Row := 0 to 49 do
          Check(Doc.GetLine(Top + Row) <> '', 'empty line');
      end;
      Jump[Run] := ElapsedMs(Watch) / 100;

      Options := DefaultSearchOptions;
      Walk := TSearchWalk.Create(cNeedle, Options, 0, 0, True, False);
      Watch := TStopwatch.StartNew;
      while not Walk.Step(Lines,
        function(AIndex: Integer): string
        begin
          Result := Doc.GetLine(AIndex);
        end) do ;
      Search[Run] := ElapsedMs(Watch);
      Check(Walk.Hit.Found and (Walk.Hit.LineIndex >= Lines - 2048 * 16),
        'the search did not find the line');
    finally
      Doc.Free;
    end;
  end;
  Report('bigfile_first_ms', Median(First));
  Report('bigfile_index_ms', Median(Full));
  Report('bigfile_jump_ms', Median(Jump));
  Report('bigfile_search_ms', Median(Search));
end;

procedure Run(const AScenario, ARoot: string);
var
  Options: TFindOptions;
begin
  if AScenario = 'gen' then
    Generate(ARoot)
  else if AScenario = 'list10k' then
    RunList(AScenario, PathToFileUri(TPath.Combine(ARoot, 'list10k')),
      TFileVirtualFileSystem.Create, cListSmall)
  else if AScenario = 'list100k' then
    RunList(AScenario, PathToFileUri(TPath.Combine(ARoot, 'list100k')),
      TFileVirtualFileSystem.Create, cListLarge)
  else if AScenario = 'zip' then
    RunList(AScenario,
      EnsureArchiveRootUri(PathToFileUri(TPath.Combine(ARoot, 'zip\flat.zip'))),
      TZipVirtualFileSystem.Create, cZipEntries)
  else if AScenario = 'findname' then
  begin
    Options := DefaultFindOptions(TPath.Combine(ARoot, 'tree'), '*.log');
    RunFind(AScenario, Options, cTreeDirs * cTreeFiles div cTreeLogEvery);
  end
  else if AScenario = 'findtext' then
  begin
    Options := DefaultFindOptions(TPath.Combine(ARoot, 'text'), '*.*');
    Options.ContainingText := cNeedle;
    RunFind(AScenario, Options, cTextFiles div cTextHitEvery);
  end
  else if AScenario = 'bigfile' then
    RunBigFile(TPath.Combine(ARoot, 'big.log'))
  else
    raise Exception.Create('unknown scenario ' + AScenario);
end;

begin
  try
    Check(ParamCount = 2, 'usage: Bench <gen|scenario> <root>');
    Run(ParamStr(1), ParamStr(2));
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.

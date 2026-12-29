unit TestHighlightPlugin;

{ The syntax highlighting plugin (syntect in WASM) through the real host: languages by file
  name, colors, and the state that carries a block comment over the lines. Passes as skipped
  when wasmtime.dll or plugin.wasm is missing. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestHighlightPlugin = class
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure TestLanguagesAreFoundByFileName;
    [Test] procedure TestPlainTextColorsNumbersPunctuationAndLinks;
    [Test] procedure TestBlockCommentCarriesOverTheLines;
    [Test] procedure TestEditedLineRecolorsTheLinesBelow;
    [Test] procedure TestWholeFileIsColoredQuickly;
    [Test] procedure TestMarkdownIsColoredQuicklyAndCarriesFenceState;
    [Test] procedure TestManifestListsTheRegisteredExtensions;
    [Test] procedure TestUnloadedPluginColorsNothing;
    [Test] procedure TestFirstFileOfALanguageLoadsThePlugin;
  end;

implementation

uses
  uTestPaths,
  System.SysUtils, System.IOUtils, System.Diagnostics,
  uWasmtimeApi, uPluginManifest, uPluginLoader, uPluginHighlight;

var
  GLoaded: Boolean;
  GSkipReason: string;

procedure LoadPlugin;
var
  Src, Wasm, Dest, Root: string;
  Loaded, Failed: Integer;
begin
  GLoaded := False;
  Src := ExpandFileName(TPath.Combine(ExtractFilePath(ParamStr(0)),
    NativePath('../../plugins/mtn.highlight')));
  Wasm := TPath.Combine(Src, 'plugin.wasm');
  if FindWasmtimeDll = '' then
  begin
    GSkipReason := 'wasmtime.dll not found';
    Exit;
  end;
  if not TFile.Exists(Wasm) then
  begin
    GSkipReason := 'plugin.wasm missing (cargo build --target wasm32-unknown-unknown --release)';
    Exit;
  end;
  Root := TPath.Combine(ExtractFilePath(ParamStr(0)), 'plugins-hl-test');
  if TDirectory.Exists(Root) then
    TDirectory.Delete(Root, True);
  Dest := TPath.Combine(Root, 'mtn.highlight');
  TDirectory.CreateDirectory(Dest);
  TFile.Copy(Wasm, TPath.Combine(Dest, 'plugin.wasm'), True);
  TFile.Copy(TPath.Combine(Src, 'plugin.json'), TPath.Combine(Dest, 'plugin.json'), True);
  Loaded := 0;
  Failed := 0;
  PluginLoader.OnLog :=
    procedure(const AFileName: string; AResult: TPluginLoadResult; const AMessage: string)
    begin
      if AResult = plrLoaded then
        Inc(Loaded)
      else if AResult <> plrSkippedHelperDll then
        Inc(Failed);
    end;
  PluginLoader.LoadPluginsFrom(Root);
  GLoaded := (Loaded >= 1) and (Failed = 0);
  if not GLoaded then
    GSkipReason := '';
end;

procedure RequirePlugin;
begin
  if GSkipReason <> '' then
    Assert.Pass('SKIP: ' + GSkipReason);
  Assert.IsTrue(GLoaded, 'the highlighting plugin loads');
end;

{ TTestHighlightPlugin }

procedure TTestHighlightPlugin.Setup;
begin
  if not GLoaded then
    LoadPlugin;
end;

procedure TTestHighlightPlugin.TearDown;
begin
end;

procedure TTestHighlightPlugin.TestLanguagesAreFoundByFileName;
begin
  RequirePlugin;
  Assert.IsTrue(HighlighterForFile('D:\src\main.rs') <> 0, 'Rust');
  Assert.IsTrue(HighlighterForFile('unit1.pas') <> 0, 'Pascal');
  Assert.IsTrue(HighlighterForFile('C:\w\Makefile') <> 0, 'a whole file name');
  Assert.IsTrue(HighlighterIsStateful(HighlighterForFile('a.py')), 'a language keeps its state');
  Assert.IsTrue(HighlighterForFile('notes.txt') <> 0, 'plain text has its own coloring');
  Assert.IsTrue(HighlighterForFile('app.LOG') <> 0, 'a log');
  Assert.AreEqual<Integer>(0, HighlighterForFile('archive.zip'), 'an unknown extension');
end;

procedure TTestHighlightPlugin.TestPlainTextColorsNumbersPunctuationAndLinks;
const
  cLine = 'Total: 42 items, see https://example.com/a?b=1.';
var
  Id, State: Integer;
  Spans: THighlightSpans;

  function KindAt(APos: Integer): Integer;
  var
    Span: THighlightSpan;
  begin
    Result := cHighlightPlain;
    for Span in Spans do
      if (APos >= Span.Start) and (APos < Span.Start + Span.Len) then
        Exit(Span.Kind);
  end;

begin
  RequirePlugin;
  Id := HighlighterForFile('notes.txt');
  Assert.IsTrue(HighlightLineState(Id, cLine, 0, Spans, State), 'the line is colored');
  Assert.AreEqual<Integer>(0, State, 'plain text carries no state');
  Assert.AreEqual<Integer>(cHighlightPlain, KindAt(0), 'a word');
  Assert.AreEqual<Integer>(cHighlightOperator, KindAt(5), 'the colon');
  Assert.AreEqual<Integer>(cHighlightNumber, KindAt(7), 'the number');
  Assert.AreEqual<Integer>(cHighlightOperator, KindAt(15), 'the comma');
  Assert.AreEqual<Integer>(cHighlightConstant, KindAt(Pos('https', cLine) - 1), 'the link');
  Assert.AreEqual<Integer>(cHighlightConstant, KindAt(Length(cLine) - 3), 'the end of the link');
  Assert.AreEqual<Integer>(cHighlightOperator, KindAt(Length(cLine) - 1), 'the final dot is not in the link');
end;

procedure TTestHighlightPlugin.TestBlockCommentCarriesOverTheLines;
var
  Id, State1, State2, State3, PlainState: Integer;
  Spans: THighlightSpans;
  Span: THighlightSpan;
  HasCode: Boolean;
  PlainSpans: THighlightSpans;
begin
  RequirePlugin;
  Id := HighlighterForFile('x.rs');
  Assert.IsTrue(HighlightLineState(Id, 'let a = 1; /* start', 0, Spans, State1), 'first line');
  Assert.IsTrue(State1 > 0, 'the open comment is a state of its own');
  Assert.IsTrue(HighlightLineState(Id, 'still comment', State1, Spans, State2), 'inside the comment');
  Assert.AreEqual<Integer>(1, Length(Spans), 'one span');
  Assert.AreEqual<Integer>(cHighlightComment, Spans[0].Kind, 'the whole line is a comment');
  Assert.AreEqual<Integer>(0, Spans[0].Start);
  Assert.AreEqual<Integer>(Length('still comment'), Spans[0].Len);
  Assert.AreEqual<Integer>(State1, State2, 'the same state while the comment goes on');
  Assert.IsTrue(HighlightLineState(Id, 'end */ let b = 2;', State2, Spans, State3), 'comment ends');
  HighlightLineState(Id, 'let q = 1;', 0, PlainSpans, PlainState);
  Assert.AreEqual<Integer>(PlainState, State3, 'back at the state of plain code');
  Assert.AreEqual<Integer>(cHighlightComment, Spans[0].Kind, 'the end of the comment');
  Assert.AreEqual<Integer>(0, Spans[0].Start);
  HasCode := False;
  for Span in Spans do
    if (Span.Kind <> cHighlightComment) and (Span.Start >= 6) then
      HasCode := True;
  Assert.IsTrue(HasCode, 'code after the comment is colored again');
end;

procedure TTestHighlightPlugin.TestEditedLineRecolorsTheLinesBelow;
var
  Lines: TArray<string>;
  Tracker: THighlightTracker;
  Spans: THighlightSpans;
  Id, StateOut, PlainState: Integer;
  Get: TFunc<Integer, string>;
begin
  RequirePlugin;
  Id := HighlighterForFile('x.rs');
  Lines := ['/* open', 'inside', 'let x = 1;'];
  Get := function(AIndex: Integer): string
    begin
      Result := Lines[AIndex];
    end;
  Tracker := THighlightTracker.Create(Id);
  try
    Assert.IsTrue(Tracker.Reach(2, Get, 1000), 'states known');
    Assert.IsTrue(Tracker.StateAt(2) > 0, 'the third line is inside the comment');
    HighlightLineState(Id, Lines[2], Tracker.StateAt(2), Spans, StateOut);
    Assert.AreEqual<Integer>(cHighlightComment, Spans[0].Kind, 'colored as comment');

    Lines[0] := 'let y = 0;';
    Lines[1] := 'let z = 1;';
    Tracker.InvalidateFrom(0);
    Assert.IsTrue(Tracker.Reach(2, Get, 1000), 'states known again');
    HighlightLineState(Id, 'let y = 0;', 0, Spans, PlainState);
    Assert.AreEqual<Integer>(PlainState, Tracker.StateAt(2), 'no comment is open any more');
    HighlightLineState(Id, Lines[2], Tracker.StateAt(2), Spans, StateOut);
    Assert.IsTrue((Length(Spans) > 0) and (Spans[0].Kind <> cHighlightComment), 'colored as code');
  finally
    Tracker.Free;
  end;
end;

procedure TTestHighlightPlugin.TestWholeFileIsColoredQuickly;
var
  Lines: TArray<string>;
  Tracker: THighlightTracker;
  Get: TFunc<Integer, string>;
  Watch: TStopwatch;
begin
  RequirePlugin;
  // A real source file of the project: Pascal, thousands of lines.
  Lines := TFile.ReadAllLines(ExpandFileName(TPath.Combine(ExtractFilePath(ParamStr(0)),
    NativePath('../../Core/uDialogHost.pas'))));
  Assert.IsTrue(Length(Lines) > 2000, 'the sample is long enough');
  Get := function(AIndex: Integer): string
    begin
      Result := Lines[AIndex];
    end;
  Tracker := THighlightTracker.Create(HighlighterForFile('uDialogHost.pas'));
  try
    Watch := TStopwatch.StartNew;
    Assert.IsTrue(Tracker.Reach(High(Lines), Get, 60000), 'every line has its state');
    Assert.IsTrue(Watch.ElapsedMilliseconds < 20000,
      Format('%d lines in %d ms', [Length(Lines), Watch.ElapsedMilliseconds]));
  finally
    Tracker.Free;
  end;
end;

procedure TTestHighlightPlugin.TestMarkdownIsColoredQuicklyAndCarriesFenceState;
var
  Id, S1, S2, S3: Integer;
  Spans: THighlightSpans;
  Lines: TArray<string>;
  Tracker: THighlightTracker;
  Get: TFunc<Integer, string>;
  Watch: TStopwatch;
begin
  RequirePlugin;
  Id := HighlighterForFile('notes.md');
  Assert.IsTrue(Id <> 0, 'Markdown registered');
  Assert.IsTrue(HighlightLineState(Id, '# Title', 0, Spans, S1), 'heading colored');
  Assert.AreEqual<Integer>(cHighlightKeyword, Spans[0].Kind, 'heading is keyword');
  Assert.AreEqual<Integer>(0, S1, 'heading leaves normal state');

  Assert.IsTrue(HighlightLineState(Id, '```rust', 0, Spans, S1), 'opening fence');
  Assert.IsTrue(S1 > 0, 'fence opens stateful block');
  Assert.IsTrue(HighlightLineState(Id, 'let x = 1;', S1, Spans, S2), 'line inside fence');
  Assert.AreEqual<Integer>(cHighlightString, Spans[0].Kind, 'fenced code is string/raw');
  Assert.AreEqual<Integer>(S1, S2, 'fence state stays open');
  Assert.IsTrue(HighlightLineState(Id, '```', S2, Spans, S3), 'closing fence');
  Assert.AreEqual<Integer>(0, S3, 'closing fence returns to normal state');

  Lines := TFile.ReadAllLines(ExpandFileName(TPath.Combine(ExtractFilePath(ParamStr(0)),
    NativePath('../../../docs/ARCHITECTURE.md'))));
  Assert.IsTrue(Length(Lines) > 200, 'real Markdown doc');
  Get := function(AIndex: Integer): string
    begin
      Result := Lines[AIndex];
    end;
  Tracker := THighlightTracker.Create(Id);
  try
    Watch := TStopwatch.StartNew;
    Assert.IsTrue(Tracker.Reach(High(Lines), Get, 5000), 'all Markdown lines colored');
    Assert.IsTrue(Watch.ElapsedMilliseconds < 1000,
      Format('Markdown %d lines took %d ms', [Length(Lines), Watch.ElapsedMilliseconds]));
  finally
    Tracker.Free;
  end;
end;

procedure TTestHighlightPlugin.TestManifestListsTheRegisteredExtensions;
var
  M: TPluginManifest;
  Dir: string;
begin
  RequirePlugin;
  Dir := ExpandFileName(TPath.Combine(ExtractFilePath(ParamStr(0)),
    NativePath('../../plugins/mtn.highlight')));
  Assert.IsTrue(TryReadPluginManifest(Dir, M), 'the manifest reads');
  Assert.IsTrue(not M.Startup, 'the plugin loads on demand');
  Assert.AreEqual('', HighlightManifestDiff(M.HighlightExtensions,
    HighlighterExtensions('mtn.highlight'), 20),
    'highlightExtensions matches what the plugin registers');
end;

procedure TTestHighlightPlugin.TestFirstFileOfALanguageLoadsThePlugin;
var
  Root: string;
begin
  RequirePlugin;
  PluginLoader.UnloadAll;
  Root := TPath.Combine(ExtractFilePath(ParamStr(0)), 'plugins-hl-test');
  try
    PluginLoader.CatalogPlugins(Root);
    SetHighlightLazyLoad(
      function(const AFileName: string): Boolean
      begin
        Result := PluginLoader.EnsureHighlightFile(AFileName);
      end);
    Assert.AreEqual<Integer>(0, Length(HighlighterExtensions('mtn.highlight')),
      'nothing is loaded before a file asks for it');
    Assert.AreEqual<Integer>(0, HighlighterForFile('archive.zip'), 'an unlisted file loads nothing');
    Assert.AreEqual<Integer>(0, Length(HighlighterExtensions('mtn.highlight')),
      'an unlisted file leaves the plugin unloaded');
    Assert.IsTrue(HighlighterForFile('main.rs') <> 0, 'a listed file loads the plugin and is colored');
    Assert.IsTrue(HighlighterForFile('C:\w\Makefile') <> 0, 'a whole file name loads it as well');
  finally
    SetHighlightLazyLoad(nil);
  end;
end;

procedure TTestHighlightPlugin.TestUnloadedPluginColorsNothing;
begin
  RequirePlugin;
  PluginLoader.UnloadAll;
  Assert.AreEqual<Integer>(0, HighlighterForFile('x.rs'), 'unloading drops the languages');
  GLoaded := False;
  GSkipReason := '';
end;

end.

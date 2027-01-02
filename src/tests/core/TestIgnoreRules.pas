unit TestIgnoreRules;

interface

uses
  DUnitX.TestFramework, uVfsTypes, uIgnoreRules;

type
  [TestFixture]
  TTestIgnoreRules = class
  private
    FRoot, FDir, FStamp, FJson: string;
    FOptions: TIgnoreOptions;
    FCancel: IJobCancelToken;
    function Scan: Boolean;
    function Marked(const AName: string): Boolean;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure HidingRespectsEntryTypesAndIgnoresDimPercent;
    [Test] procedure DimmingChangesWithoutFolderEdits;
    [Test] procedure ParentRulesAndLocalExceptions;
    [Test] procedure MasksDiscoverParentAndLocalFilesAndTrackRemoval;
    [Test] procedure OverlappingMasksKeepFirstMatchOrder;
    [Test] procedure JobRulesRespectEntryTypeAndSettings;
    [Test] procedure ExplanationUsesLastEffectiveRuleAndPhysicalLine;
    [Test] procedure JobExplanationPreservesQuotedAndAbsoluteMasks;
    [Test] procedure IgnoredParentDimsItsContents;
    [Test] procedure GitKeepsTrackedFilesVisible;
    [Test] procedure EditListsOnlyLocalMatchingFiles;
    [Test] procedure EditPreservesMasksAndEscapesLiteralNames;
    [Test] procedure EditJobKeepsOtherEntries;
    [Test] procedure EditJobDistinguishesQuotedNamesFromMultipleEntries;
    [Test] procedure EditRejectsBinaryAndOversizedRulesWithoutWriting;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, System.JSON, uPlatformProcess, uSyncIgnore;

procedure TTestIgnoreRules.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, TPath.GetRandomFileName);
  FDir := TPath.Combine(FRoot, 'child');
  ForceDirectories(TPath.Combine(FDir, 'build'));
  TFile.WriteAllText(TPath.Combine(FDir, 'keep.log'), '');
  TFile.WriteAllText(TPath.Combine(FDir, 'one two.log'), '');
  FOptions.Names := '.ignore;.custom;exclude.rcj';
  FOptions.Files := True;
  FOptions.Hide := False;
  FOptions.DimPercent := ParseDimPercent('');
  FOptions.Folders := True;
  FOptions.Parents := True;
  FStamp := '';
  FJson := '';
  FCancel := TJobCancelToken.Create;
end;

procedure TTestIgnoreRules.TearDown;
begin
  TDirectory.Delete(FRoot, True);
end;

function TTestIgnoreRules.Scan: Boolean;
begin
  Result := IgnoreMarks(FDir, FOptions, FCancel, FStamp, FJson);
end;

function TTestIgnoreRules.Marked(const AName: string): Boolean;
var
  Obj: TJSONObject;
  Value: TJSONValue;
begin
  Obj := TJSONObject.ParseJSONValue(FJson) as TJSONObject;
  try
    Value := Obj.GetValue(AName);
    Result := Assigned(Value) and (Value.Value = 'dim:' + IntToStr(FOptions.DimPercent));
  finally
    Obj.Free;
  end;
end;

procedure TTestIgnoreRules.EditListsOnlyLocalMatchingFiles;
var
  Paths: TArray<string>;
begin
  TFile.WriteAllText(TPath.Combine(FRoot, '.gitignore'), '');
  TFile.WriteAllText(TPath.Combine(FDir, '.ignore'), '');
  Paths := LocalRuleFiles(FDir, '.*ignore;.ignore', FCancel);
  Assert.AreEqual<Integer>(1, Length(Paths));
  Assert.AreEqual(TPath.Combine(FDir, '.ignore'), Paths[0]);
end;

procedure TTestIgnoreRules.EditPreservesMasksAndEscapesLiteralNames;
var
  Path, S: string;
begin
  Path := TPath.Combine(FDir, '.ignore');
  TFile.WriteAllText(Path, '# keep'#10'*.log', TEncoding.UTF8);
  Assert.IsTrue(EditIgnoreRule(Path, 'one two.log', False, False));
  Assert.IsTrue(EditIgnoreRule(Path, 'build', True, True));
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('keep.log'));
  Assert.IsFalse(Marked('one two.log'));
  Assert.IsTrue(Marked('build'));
  Assert.IsTrue(EditIgnoreRule(Path, 'build', True, False));
  TFile.WriteAllText(TPath.Combine(FDir, '[a]'), '');
  TFile.WriteAllText(TPath.Combine(FDir, 'a'), '');
  Assert.IsTrue(EditIgnoreRule(Path, '[a]', False, True));
  S := TFile.ReadAllText(Path);
  Assert.IsTrue(S.StartsWith('# keep'#10'*.log'#10'!/one two.log'#10));
  Assert.IsTrue(EditIgnoreRule(Path, '[a]', False, True));
  Assert.AreEqual(S, TFile.ReadAllText(Path));
  Assert.IsTrue(Scan);
  Assert.IsFalse(Marked('build'));
  Assert.IsTrue(Marked('[a]'));
  Assert.IsFalse(Marked('a'));
end;

procedure TTestIgnoreRules.EditJobDistinguishesQuotedNamesFromMultipleEntries;
const
  Original = '/XF one two.log'#13#10'/XD first second'#10;
var
  Path: string;
begin
  Path := TPath.Combine(FDir, 'exclude.rcj');
  TFile.WriteAllText(Path, Original, TEncoding.UTF8);
  Assert.IsFalse(EditIgnoreRule(Path, 'one two.log', False, False));
  Assert.IsFalse(EditIgnoreRule(Path, 'first second', True, False));
  Assert.IsTrue(EditIgnoreRule(Path, 'one two.log', False, True));
  Assert.AreEqual(Original + '/XF "one two.log"'#13#10, TFile.ReadAllText(Path));
  Assert.IsTrue(EditIgnoreRule(Path, 'one two.log', False, False));
  Assert.AreEqual(Original, TFile.ReadAllText(Path));
end;

procedure TTestIgnoreRules.EditRejectsBinaryAndOversizedRulesWithoutWriting;
var
  Path: string;
  Bytes, After: TBytes;
begin
  Path := TPath.Combine(FDir, '.ignore');
  Bytes := TBytes.Create(65, 0, 66);
  TFile.WriteAllBytes(Path, Bytes);
  Assert.IsFalse(EditIgnoreRule(Path, 'keep.log', False, True));
  After := TFile.ReadAllBytes(Path);
  Assert.AreEqual(Length(Bytes), Length(After));
  Assert.IsTrue(CompareMem(@Bytes[0], @After[0], Length(Bytes)));
  Bytes := TEncoding.UTF8.GetBytes(StringOfChar('a', 1048577));
  TFile.WriteAllBytes(Path, Bytes);
  Assert.IsFalse(EditIgnoreRule(Path, 'keep.log', False, True));
  After := TFile.ReadAllBytes(Path);
  Assert.AreEqual(Length(Bytes), Length(After));
  Assert.IsTrue(CompareMem(@Bytes[0], @After[0], Length(Bytes)));
end;

procedure TTestIgnoreRules.EditJobKeepsOtherEntries;
var
  Path: string;
begin
  Path := TPath.Combine(FDir, 'exclude.rcj');
  TFile.WriteAllText(Path, '/XF keep.log other.log'#10);
  Assert.IsFalse(EditIgnoreRule(Path, 'keep.log', False, False));
  Assert.IsTrue(EditIgnoreRule(Path, 'one two.log', False, True));
  Assert.IsTrue(EditIgnoreRule(Path, 'build', True, True));
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('build'));
  Assert.IsTrue(Marked('one two.log'));
  Assert.IsTrue(EditIgnoreRule(Path, 'one two.log', False, False));
  Assert.IsTrue(EditIgnoreRule(Path, 'build', True, False));
  Assert.AreEqual('/XF keep.log other.log'#10, TFile.ReadAllText(Path));
end;

procedure TTestIgnoreRules.HidingRespectsEntryTypesAndIgnoresDimPercent;
begin
  TFile.WriteAllText(TPath.Combine(FDir, '.ignore'), '*.log'#10'!keep.log'#10'build/');
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('build'));
  FOptions.Hide := True;
  FOptions.DimPercent := 0;
  Assert.IsTrue(Scan);
  Assert.IsTrue(FJson.Contains('"build":"hide"'));
  Assert.IsTrue(FJson.Contains('"one two.log":"hide"'));
  Assert.IsFalse(FJson.Contains('keep.log'));
  FOptions.Files := False;
  Assert.IsTrue(Scan);
  Assert.AreEqual('{"build":"hide"}', FJson);
  FOptions.Files := True;
  FOptions.Folders := False;
  Assert.IsTrue(Scan);
  Assert.AreEqual('{"one two.log":"hide"}', FJson);
  FOptions.Hide := False;
  FOptions.DimPercent := 65;
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('one two.log'));
end;

procedure TTestIgnoreRules.MasksDiscoverParentAndLocalFilesAndTrackRemoval;
begin
  FOptions.Names := '.*ignore; exclude.rcj';
  TFile.WriteAllText(TPath.Combine(FRoot, '.geminiignore'), '/child/*.log');
  TFile.WriteAllText(TPath.Combine(FDir, '.obsidianignore'), '!keep.log');
  TFile.WriteAllText(TPath.Combine(FDir, '.otherignore.bak'), '!*.log');
  TFile.WriteAllText(TPath.Combine(FDir, 'exclude.rcj'), '/XD build');
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('one two.log'));
  Assert.IsFalse(Marked('keep.log'));
  Assert.IsTrue(Marked('build'));
  Assert.IsFalse(Scan);
  TFile.Delete(TPath.Combine(FRoot, '.geminiignore'));
  Assert.IsTrue(Scan);
  Assert.IsFalse(Marked('one two.log'));
  TFile.WriteAllText(TPath.Combine(FRoot, '.ignore'), '*.log');
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('one two.log'));
end;

procedure TTestIgnoreRules.OverlappingMasksKeepFirstMatchOrder;
begin
  TFile.WriteAllText(TPath.Combine(FDir, '.bignore'), '!keep.log');
  TFile.WriteAllText(TPath.Combine(FDir, '.aignore'), '*.log');
  TFile.WriteAllText(TPath.Combine(FDir, '.ccignore'), '!*.log');
  FOptions.Names := '.?ignore; .aignore';
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('one two.log'));
  Assert.IsFalse(Marked('keep.log'));
end;

procedure TTestIgnoreRules.DimmingChangesWithoutFolderEdits;
begin
  Assert.AreEqual(40, FOptions.DimPercent);
  Assert.AreEqual(40, ParseDimPercent('abc'));
  Assert.AreEqual(100, ParseDimPercent('120'));
  Assert.AreEqual(0, ParseDimPercent('-2'));
  TFile.WriteAllText(TPath.Combine(FDir, '.ignore'), '*.log');
  Assert.IsTrue(Scan);
  FOptions.DimPercent := ParseDimPercent(' 65 ');
  Assert.AreEqual(65, FOptions.DimPercent);
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('keep.log'));
  FOptions.DimPercent := 0;
  Assert.IsTrue(Scan);
  Assert.AreEqual('{}', FJson);
end;

procedure TTestIgnoreRules.ParentRulesAndLocalExceptions;
begin
  TFile.WriteAllText(TPath.Combine(FRoot, '.ignore'), '/child/*.log');
  TFile.WriteAllText(TPath.Combine(FDir, '.custom'), '!keep.log');
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('one two.log'));
  Assert.IsFalse(Marked('keep.log'));
  Assert.IsFalse(Scan);
  TFile.Delete(TPath.Combine(FDir, '.custom'));
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('keep.log'));
  FOptions.Parents := False;
  Assert.IsTrue(Scan);
  Assert.AreEqual('{}', FJson);
end;

procedure TTestIgnoreRules.JobRulesRespectEntryTypeAndSettings;
begin
  TFile.WriteAllText(TPath.Combine(FRoot, 'exclude.rcj'), '/XD build keep.log /XF "one two.log"');
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('build'));
  Assert.IsTrue(Marked('one two.log'));
  Assert.IsFalse(Marked('keep.log'));
  FOptions.Folders := False;
  Assert.IsTrue(Scan);
  Assert.IsFalse(Marked('build'));
  FCancel.Cancel;
  Assert.IsFalse(Scan);
end;

procedure TTestIgnoreRules.ExplanationUsesLastEffectiveRuleAndPhysicalLine;
var
  M: TIgnoreMatch;
  Path: string;
begin
  TFile.WriteAllText(TPath.Combine(FRoot, '.ignore'), '*.log');
  Path := TPath.Combine(FDir, '.custom');
  TFile.WriteAllText(Path, '# logs'#13#10#13#10'!*.log'#13#10'/keep.log');
  Assert.IsTrue(ExplainIgnore(FDir, 'keep.log', False, FOptions, FCancel, M));
  Assert.AreEqual(Path, M.FileName);
  Assert.AreEqual(4, M.Line);
  Assert.AreEqual('/keep.log', M.Mask);
  Assert.IsFalse(ExplainIgnore(FDir, 'one two.log', False, FOptions, FCancel, M));
  Assert.IsTrue(M.FileName = '');
end;

procedure TTestIgnoreRules.JobExplanationPreservesQuotedAndAbsoluteMasks;
var
  M: TIgnoreMatch;
  Path, Mask: string;
begin
  Path := TPath.Combine(FRoot, 'exclude.rcj');
  Mask := TPath.Combine(FDir, 'build');
  TFile.WriteAllText(Path, ':: rules'#10'/XD'#10'"' + Mask + '"'#10#10'/XF *.tmp "one two.log"');
  Assert.IsTrue(ExplainIgnore(FDir, 'build', True, FOptions, FCancel, M));
  Assert.AreEqual(Path, M.FileName);
  Assert.AreEqual(3, M.Line);
  Assert.AreEqual(Mask, M.Mask);
  Assert.IsTrue(ExplainIgnore(FDir, 'one two.log', False, FOptions, FCancel, M));
  Assert.AreEqual(5, M.Line);
  Assert.AreEqual('one two.log', M.Mask);
end;

procedure TTestIgnoreRules.IgnoredParentDimsItsContents;
var
  M: TIgnoreMatch;
begin
  TFile.WriteAllText(TPath.Combine(FRoot, '.ignore'), 'child/');
  Assert.IsTrue(ExplainIgnore(FDir, 'keep.log', False, FOptions, FCancel, M));
  Assert.AreEqual('child/', M.Mask);
  Assert.AreEqual(1, M.Line);
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('build'));
  Assert.IsTrue(Marked('keep.log'));
end;

procedure TTestIgnoreRules.GitKeepsTrackedFilesVisible;
var
  M: TIgnoreMatch;
  Output: string;
  Code: Cardinal;
begin
  if PlatformRunCaptured('git', ['-C', FRoot, 'init', '-q'], '', 5000,
    FCancel, Output, Code) = srSpawnFailed then
    Assert.Pass('Git unavailable');
  Assert.AreEqual<Cardinal>(0, Code, Output);
  Assert.IsTrue(PlatformRunCaptured('git', ['-C', FDir, 'add', '-f', 'keep.log'],
    '', 5000, FCancel, Output, Code) = srOk);
  Assert.AreEqual<Cardinal>(0, Code, Output);
  TFile.WriteAllText(TPath.Combine(FRoot, '.gitignore'), '*.log'#10'build/');
  FOptions.Names := '.gitignore';
  Assert.IsTrue(ExplainIgnore(FDir, 'build', True, FOptions, FCancel, M));
  Assert.AreEqual(TPath.Combine(FRoot, '.gitignore'), M.FileName);
  Assert.AreEqual(2, M.Line);
  Assert.AreEqual('build/', M.Mask);
  Assert.IsFalse(ExplainIgnore(FDir, 'keep.log', False, FOptions, FCancel, M));
  Assert.IsTrue(Scan);
  Assert.IsTrue(Marked('one two.log'), FJson);
  Assert.IsTrue(Marked('build'), FJson);
  Assert.IsFalse(Marked('keep.log'), FJson);
  FOptions.Names := '.*ignore';
  Scan;
  Assert.IsTrue(Marked('one two.log'), FJson);
  Assert.IsFalse(Marked('keep.log'), FJson);
  TFile.WriteAllText(TPath.Combine(FDir, '.gitignore'), '!*.log'#10'# build'#10'/build/');
  Assert.IsFalse(ExplainIgnore(FDir, 'one two.log', False, FOptions, FCancel, M));
  Assert.IsTrue(ExplainIgnore(FDir, 'build', True, FOptions, FCancel, M));
  Assert.AreEqual(TPath.Combine(FDir, '.gitignore'), M.FileName);
  Assert.AreEqual(3, M.Line);
  Assert.AreEqual('/build/', M.Mask);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestIgnoreRules);

end.

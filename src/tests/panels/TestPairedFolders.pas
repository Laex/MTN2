unit TestPairedFolders;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestPairedFolders = class
  private
    FBase: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure StepIntoFolderFollowsToTheFolderOfTheSameName;
    [Test] procedure StepIntoFolderStaysWithoutAFolderOfTheSameName;
    [Test] procedure StepIntoFolderIgnoresAFileOfTheSameName;
    [Test] procedure StepUpFollowsToTheParent;
    [Test] procedure MultiplePairsFollowIdsAndBreakOnClose;
    [Test] procedure LateReplyCannotMoveAnotherTab;
    [Test] procedure FoldersThatAreNotPlainLocalNeverMove;
    [Test] procedure MissingBranchReturnsToMatchingParent;
    [Test] procedure FlagIsNotKeptInTheSession;
  end;

implementation

uses
  System.SysUtils, System.IOUtils,
  uVfsTypes,
  uDualPanelTypes,
  uPanelColumns,
  uSession;

procedure TTestPairedFolders.Setup;
begin
  FBase := TPath.Combine(TPath.GetTempPath, 'mtn2_paired_folders_test');
  if TDirectory.Exists(FBase) then
    TDirectory.Delete(FBase, True);
  TDirectory.CreateDirectory(TPath.Combine(FBase, 'Left' + PathDelim + 'sub' + PathDelim + 'deep'));
  TDirectory.CreateDirectory(TPath.Combine(FBase, 'Left' + PathDelim + 'only'));
  TDirectory.CreateDirectory(TPath.Combine(FBase, 'Left' + PathDelim + 'file'));
  TDirectory.CreateDirectory(TPath.Combine(FBase, 'Right' + PathDelim + 'sub'));
  TFile.WriteAllText(TPath.Combine(FBase, 'Right' + PathDelim + 'file'), 'x');
end;

procedure TTestPairedFolders.TearDown;
begin
  if TDirectory.Exists(FBase) then
    TDirectory.Delete(FBase, True);
end;

procedure TTestPairedFolders.StepIntoFolderFollowsToTheFolderOfTheSameName;
var
  Left, Right, Target: string;
begin
  Left := PathToFileUri(TPath.Combine(FBase, 'Left'));
  Right := PathToFileUri(TPath.Combine(FBase, 'Right'));
  Target := PairDestination(Left, JoinFileUri(Left, 'sub'), Right);
  Assert.IsTrue(PairFolderAvailable(True, True, TVfsError.Ok));
  Assert.IsTrue(SameVfsUri(Target, JoinFileUri(Right, 'sub')),
    'the other panel enters its own "sub"');
end;

procedure TTestPairedFolders.StepIntoFolderStaysWithoutAFolderOfTheSameName;
var
  Left, Right: string;
begin
  Left := PathToFileUri(TPath.Combine(FBase, 'Left'));
  Right := PathToFileUri(TPath.Combine(FBase, 'Right'));
  Assert.AreEqual(JoinFileUri(Right, 'only'), PairDestination(Left, JoinFileUri(Left, 'only'), Right));
  Assert.IsFalse(PairFolderAvailable(False, False, TVfsError.Ok),
    'no "only" in the other panel: it stays');
end;

procedure TTestPairedFolders.StepIntoFolderIgnoresAFileOfTheSameName;
var
  Left, Right: string;
begin
  Left := PathToFileUri(TPath.Combine(FBase, 'Left'));
  Right := PathToFileUri(TPath.Combine(FBase, 'Right'));
  Assert.AreEqual(JoinFileUri(Right, 'file'), PairDestination(Left, JoinFileUri(Left, 'file'), Right));
  Assert.IsFalse(PairFolderAvailable(True, False, TVfsError.Ok),
    'a file named like the folder is not a place to enter');
end;

procedure TTestPairedFolders.StepUpFollowsToTheParent;
var
  Sub, Right, Target: string;
begin
  Sub := PathToFileUri(TPath.Combine(FBase, 'Left' + PathDelim + 'sub'));
  Right := PathToFileUri(TPath.Combine(FBase, 'Right' + PathDelim + 'sub'));
  Target := PairDestination(ParentFileUri(Sub), ParentFileUri(Sub), ParentFileUri(Right));
  Assert.IsTrue(SameVfsUri(Target, PathToFileUri(TPath.Combine(FBase, 'Right'))),
    'the other panel goes up as well');
end;

procedure TTestPairedFolders.MultiplePairsFollowIdsAndBreakOnClose;
var
  State: TDualPanelState;
  CopyTab, Temp: TTab;
  Root: string;
begin
  Root := PathToFileUri(FBase);
  State := Default(TDualPanelState);
  State.LeftPanel.Tabs := [MakeTab(10, 'a', Root), MakeTab(11, 'b', Root)];
  State.RightPanel.Tabs := [MakeTab(12, 'c', Root), MakeTab(13, 'd', Root)];
  Assert.IsTrue(LinkActiveTabs(State));
  PauseActivePair(State, True);
  State.LeftPanel.ActiveTabIndex := 1;
  Assert.IsFalse(ActivePair(State));
  Assert.IsFalse(LinkActiveTabs(State));
  State.RightPanel.ActiveTabIndex := 1;
  Assert.IsTrue(LinkActiveTabs(State));
  Assert.IsFalse(ActiveTab(State.RightPanel).Pair.Paused);
  Assert.AreEqual(2, ActiveTab(State.LeftPanel).Pair.Number);
  Temp := State.LeftPanel.Tabs[0];
  State.LeftPanel.Tabs[0] := State.LeftPanel.Tabs[1];
  State.LeftPanel.Tabs[1] := Temp;
  State.LeftPanel.ActiveTabIndex := 0;
  Assert.IsTrue(ActivePair(State));
  CopyTab := SnapshotTab(ActiveTab(State.LeftPanel));
  Assert.AreEqual(0, CopyTab.Pair.Number);
  UnlinkTab(State, 2);
  Assert.AreEqual(0, State.RightPanel.Tabs[1].Pair.Number);
  State.LeftPanel.ActiveTabIndex := 1;
  State.RightPanel.ActiveTabIndex := 0;
  Assert.IsTrue(ActivePair(State));
  Assert.IsTrue(ActiveTab(State.RightPanel).Pair.Paused);
end;

procedure TTestPairedFolders.LateReplyCannotMoveAnotherTab;
var
  Ws: TDualPanelWorkspaceTab;
begin
  Ws := Default(TDualPanelWorkspaceTab);
  Ws.Id := 10;
  Ws.State.LeftPanel.Tabs := [MakeTab(11, 'left', PathToFileUri(FBase))];
  Ws.State.RightPanel.Tabs := [MakeTab(12, 'right', PathToFileUri(FBase))];
  Assert.IsTrue(LinkActiveTabs(Ws.State));
  Assert.IsTrue(PairReplyCurrent(Ws, 10, 11, 12, 4, 4));
  Assert.IsFalse(PairReplyCurrent(Ws, 10, 11, 12, 3, 4));
  Assert.IsFalse(PairReplyCurrent(Ws, 10, 11, 13, 4, 4));
  Assert.IsFalse(PairReplyCurrent(Ws, 9, 11, 12, 4, 4));
  UnlinkTab(Ws.State, 1);
  Assert.IsFalse(PairReplyCurrent(Ws, 10, 11, 12, 4, 4));
end;

procedure TTestPairedFolders.FoldersThatAreNotPlainLocalNeverMove;
var
  Left, Right, Zip: string;
begin
  Left := PathToFileUri(TPath.Combine(FBase, 'Left'));
  Right := PathToFileUri(TPath.Combine(FBase, 'Right'));
  Zip := PathToFileUri(TPath.Combine(FBase, 'Left' + PathDelim + 'a.zip')) + '!/';
  Assert.AreEqual('', PairDestination(Left, Zip, Right), 'entering an archive');
  Assert.AreEqual('', PairDestination(Zip, Left, Right), 'leaving an archive');
  Assert.AreEqual('', PairDestination(Left, JoinFileUri(Left, 'sub'), 'find://7'),
    'the other panel shows search results');
  Assert.AreEqual('', PairDestination('find://7', Left, Right),
    'the step starts in search results');
end;

procedure TTestPairedFolders.MissingBranchReturnsToMatchingParent;
var
  Left, Right, Src, Other, Missing: string;
begin
  Left := PathToFileUri(TPath.Combine(FBase, 'Left'));
  Right := PathToFileUri(TPath.Combine(FBase, 'Right'));
  Src := JoinFileUri(Left, 'sub');
  Other := JoinFileUri(Right, 'sub');
  Missing := JoinFileUri(Src, 'deep');
  Assert.AreEqual(JoinFileUri(Other, 'deep'), PairDestination(Left, Missing, Right));
  Assert.AreEqual(Other, PairDestination(Left, ParentFileUri(Missing), Right));
  Assert.AreEqual(Src, PairDestination(Right, Other, Left));
  Assert.AreEqual(Right, PairDestination(Left, Left, Right));
  Assert.AreEqual('', PairDestination(Left, ParentFileUri(Left), Right));
  Assert.AreEqual('', PairDestination(Left, Left + 'over', Right));
  Assert.AreEqual('', PairDestination(Left, Src, 'find://7'));
end;

procedure TTestPairedFolders.FlagIsNotKeptInTheSession;
var
  Path: string;
  Saved, Loaded: TMtnSession;
  Tab: TTab;
begin
  Path := TPath.Combine(FBase, 'session.json');
  Tab := MakeTab(1, 'folder', PathToFileUri(FBase));
  Saved := Default(TMtnSession);
  Saved.Version := cSessionVersion;
  Saved.Zoom := 1;
  SetLength(Saved.Panels.WorkspaceTabs, 2);
  for var I := 0 to 1 do
  begin
    Saved.Panels.WorkspaceTabs[I].Id := I + 1;
    Saved.Panels.WorkspaceTabs[I].Title := 'Workspace';
    Saved.Panels.WorkspaceTabs[I].Kind := wkPanels;
    Saved.Panels.WorkspaceTabs[I].State.LeftVisible := True;
    Saved.Panels.WorkspaceTabs[I].State.RightVisible := True;
    SetLength(Saved.Panels.WorkspaceTabs[I].State.LeftPanel.Tabs, 1);
    Saved.Panels.WorkspaceTabs[I].State.LeftPanel.Tabs[0] := Tab;
    SetLength(Saved.Panels.WorkspaceTabs[I].State.RightPanel.Tabs, 1);
    Saved.Panels.WorkspaceTabs[I].State.RightPanel.Tabs[0] := Tab;
  end;
  Saved.Panels.WorkspaceTabs[1].State.LeftPanel.Tabs[0].AliasName := 'Проект';
  Saved.Panels.WorkspaceTabs[1].State.LeftPanel.Tabs[0].ColorIndex := 4;
  Saved.Panels.WorkspaceTabs[1].State.LeftPanel.Tabs[0].TreePath := '/docs';
  Saved.Panels.WorkspaceTabs[1].State.LeftPanel.Tabs[0].TreeBranches := ['/', '/Docs'];
  Assert.IsTrue(LinkActiveTabs(Saved.Panels.WorkspaceTabs[1].State));

  Assert.IsTrue(SaveSession(Path, Saved), 'save session');
  Assert.IsTrue(TryLoadSession(Path, Loaded), 'load session');
  Assert.IsFalse(ActivePair(Loaded.Panels.WorkspaceTabs[0].State),
    'a tab saved with the flag off loads with it off');
  Assert.AreEqual('Проект', Loaded.Panels.WorkspaceTabs[1].State.LeftPanel.Tabs[0].AliasName);
  Assert.AreEqual(4, Loaded.Panels.WorkspaceTabs[1].State.LeftPanel.Tabs[0].ColorIndex);
  Assert.AreEqual('/docs', Loaded.Panels.WorkspaceTabs[1].State.LeftPanel.Tabs[0].TreePath);
  Assert.AreEqual('/Docs', Loaded.Panels.WorkspaceTabs[1].State.LeftPanel.Tabs[0].TreeBranches[1]);
  Assert.AreEqual('', Loaded.Panels.WorkspaceTabs[0].State.LeftPanel.Tabs[0].TreePath);
  Assert.AreEqual(0, Loaded.Panels.WorkspaceTabs[0].State.LeftPanel.Tabs[0].ColorIndex);
  Assert.IsFalse(ActivePair(Loaded.Panels.WorkspaceTabs[1].State),
    'a tab saved with the flag on loads with it off');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPairedFolders);

end.

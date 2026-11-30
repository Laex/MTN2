unit TestSyncSkipped;

{ The sync state and files the sync did not bring over: recorded as in sync,
  they would never be shown as different again. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestSyncSkipped = class
  private
    FRoot, FLeft, FRight, FState: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure UnresolvedPairWithoutEarlierStateIsNotRecorded;
    [Test] procedure CopyThatLeftTheTargetAloneIsReported;
    [Test] procedure CopyThatArrivedIsNotReported;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, uVfsUtils, uDualPanelSync;

procedure TTestSyncSkipped.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, 'mtn2-syncskip-' +
    IntToStr(Random(MaxInt)));
  FLeft := TPath.Combine(FRoot, 'left');
  FRight := TPath.Combine(FRoot, 'right');
  FState := TPath.Combine(FRoot, 'state.json');
  TDirectory.CreateDirectory(FLeft);
  TDirectory.CreateDirectory(FRight);
end;

procedure TTestSyncSkipped.TearDown;
begin
  DeletePathTree(FRoot);
end;

procedure TTestSyncSkipped.UnresolvedPairWithoutEarlierStateIsNotRecorded;
var
  Entries: TArray<TSyncSnapshotEntry>;
begin
  TFile.WriteAllText(TPath.Combine(FLeft, 'a.txt'), 'left');
  TFile.WriteAllText(TPath.Combine(FRight, 'a.txt'), 'right side');
  TFile.WriteAllText(TPath.Combine(FLeft, 'b.txt'), 'same');
  TFile.WriteAllText(TPath.Combine(FRight, 'b.txt'), 'same');

  CommitDirSyncSnapshotToFile(FState, FLeft, FRight, ['a.txt']);

  Entries := LoadDirSyncSnapshotFromFile(FState, FLeft, FRight);
  Assert.AreEqual(1, Integer(Length(Entries)));
  Assert.AreEqual('b.txt', Entries[0].RelPath);
end;

procedure TTestSyncSkipped.CopyThatLeftTheTargetAloneIsReported;
var
  Probes: TArray<TSyncCopyProbe>;
  Missed: TArray<string>;
begin
  TFile.WriteAllText(TPath.Combine(FLeft, 'old.txt'), 'newer text');
  TFile.WriteAllText(TPath.Combine(FRight, 'old.txt'), 'older text');
  TFile.WriteAllText(TPath.Combine(FLeft, 'new.txt'), 'only here');
  Probes := [
    ProbeSyncCopy('old.txt', TPath.Combine(FLeft, 'old.txt'),
      TPath.Combine(FRight, 'old.txt')),
    ProbeSyncCopy('new.txt', TPath.Combine(FLeft, 'new.txt'),
      TPath.Combine(FRight, 'new.txt'))];

  Missed := SyncCopiesNotMade(Probes);

  Assert.AreEqual('old.txt,new.txt', string.Join(',', Missed));
end;

procedure TTestSyncSkipped.CopyThatArrivedIsNotReported;
var
  Probe: TSyncCopyProbe;
  Source, Target: string;
begin
  Source := TPath.Combine(FLeft, 'a.txt');
  Target := TPath.Combine(FRight, 'a.txt');
  TFile.WriteAllText(Source, 'the new, longer text');
  TFile.WriteAllText(Target, 'old');
  Probe := ProbeSyncCopy('a.txt', Source, Target);

  TFile.Copy(Source, Target, True);

  Assert.AreEqual(0, Integer(Length(SyncCopiesNotMade([Probe]))));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSyncSkipped);

end.

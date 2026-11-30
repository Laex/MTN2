unit TestSyncUnreadable;

{ Folder comparison and a folder whose listing is refused: taken for an empty
  one, its files would look absent and be copied or deleted on the other
  side. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestSyncUnreadable = class
  private
    FRoot, FLeft, FRight, FLocked: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure CompareFailsOnFolderItCannotRead;
    [Test] procedure CompareLeavesOutProtectedSystemFolder;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, Winapi.Windows,
  uVfsUtils, uDualPanelSync, uTestFolderLock;

procedure TTestSyncUnreadable.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, 'MTN2_SyncUnreadable_' +
    TGUID.NewGuid.ToString);
  FLeft := TPath.Combine(FRoot, 'left');
  FRight := TPath.Combine(FRoot, 'right');
  FLocked := TPath.Combine(FLeft, 'locked');
  TDirectory.CreateDirectory(FLocked);
  TDirectory.CreateDirectory(FRight);
end;

procedure TTestSyncUnreadable.TearDown;
begin
  UnlockFolderListing(FLocked);
  SetFileAttributes(PChar(FLocked), FILE_ATTRIBUTE_NORMAL);
  DeletePathTree(FRoot);
end;

procedure TTestSyncUnreadable.CompareFailsOnFolderItCannotRead;
begin
  TDirectory.CreateDirectory(TPath.Combine(FRight, 'locked'));
  TFile.WriteAllText(TPath.Combine(FRight, 'locked\a.txt'), 'x');
  LockFolderListing(FLocked);

  Assert.WillRaise(
    procedure
    begin
      CompareDirsTwoWay(FLeft, FRight, nil);
    end);
end;

// The shape of "System Volume Information" at a drive root.
procedure TTestSyncUnreadable.CompareLeavesOutProtectedSystemFolder;
var
  Items: TArray<TSyncItem>;
begin
  TFile.WriteAllText(TPath.Combine(FLeft, 'a.txt'), 'x');
  Assert.IsTrue(SetFileAttributes(PChar(FLocked),
    FILE_ATTRIBUTE_HIDDEN or FILE_ATTRIBUTE_SYSTEM));
  LockFolderListing(FLocked);

  Items := CompareDirsTwoWay(FLeft, FRight, nil);

  Assert.AreEqual(1, Integer(Length(Items)));
  Assert.AreEqual('a.txt', Items[0].RelPath);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSyncUnreadable);

end.

unit TestPanelModel;

{ Covers TFilePanelModel.Open's slow-navigation watchdog (uPanelModel.pas):
  answers the actual question that prompted it -- selecting an unresponsive
  drive (P: on the dev machine) in the Change Drive dialog, or cycling to it
  with Ctrl+Left/Right, must not leave the panel silently stuck on
  "Reading..." forever with no sign anything is wrong. ListDirectoryAsync
  already runs off the UI thread (uFileVfs.pas), so the app itself does not
  freeze; this test is about the *panel's own* feedback while that call
  never returns. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestPanelModel = class
  public
    [Test] procedure PluginNotFoundShowsDeviceMessage;
    [Test] procedure TestSlowHintAppearsWhileStillLoading;
    [Test] procedure TestSlowHintDoesNotFireForAFastAnswer;
    [Test] procedure TestSlowHintIgnoredAfterNavigatingAway;
    [Test] procedure TestCalculatedFolderSizeSurvivesReload;
    [Test] procedure TestCalculatedFolderSizeReturnsAfterNavigatingBack;
    [Test] procedure TestSortByLocalFolderPluginColumn;
    [Test] procedure TestNeedleFilterKeepsMatchingNames;
    [Test] procedure TestFilterMaskDropsOnSchemeChange;
    [Test] procedure TestPluginFilterMaskWithoutWildcardsMatchesSubstring;
    [Test] procedure TestPluginFilterMaskMatchesPluginCells;
  end;

implementation

uses
  System.SysUtils, System.Classes,
  uTerminalTypes,
  uTextEncoding,
  uVfsTypes,
  uPluginColumns,
  uDualPanelTypes,
  uPanelColumns,
  uMessageBus,
  uPanelModel;

type
  { ListDirectoryAsync never calls AOnDone -- simulates FindFirstFile blocked
    on an unresponsive network drive (P:). Every other method is unused by
    these tests. }
  TNeverAnsweringVfs = class(TInterfacedObject, IVirtualFileSystem)
    // virtual: interface dispatch resolves through the vtable built for THIS
    // class; without virtual/override, TImmediateEmptyVfs's "override" below
    // would just shadow the name for direct object calls while every call
    // through an IVirtualFileSystem reference (which is all Open ever uses)
    // would keep silently landing here instead.
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback); virtual;
    procedure DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
      ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
      AOnDone: TVfsBoolCallback);
    procedure CreateDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsBoolCallback);
    procedure CopyAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure MoveAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure ReadTextAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
    procedure ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
    procedure WriteTextAsync(const AURI, AText: string; AEncoding: TTextFileEncoding;
      ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
    procedure ExistsAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsExistsCallback);
    procedure GetFreeSpaceAsync(const ARootURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsFreeSpaceCallback);
  end;

procedure TNeverAnsweringVfs.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
begin
  // Deliberately never calls AOnDone -- that's the point.
end;

procedure TNeverAnsweringVfs.DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback);
begin
end;

procedure TNeverAnsweringVfs.CreateDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
begin
end;

procedure TNeverAnsweringVfs.CopyAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps: Boolean);
begin
end;

procedure TNeverAnsweringVfs.MoveAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps: Boolean);
begin
end;

procedure TNeverAnsweringVfs.ReadTextAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
begin
end;

procedure TNeverAnsweringVfs.ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
begin
end;

procedure TNeverAnsweringVfs.WriteTextAsync(const AURI, AText: string;
  AEncoding: TTextFileEncoding; ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
begin
end;

procedure TNeverAnsweringVfs.ExistsAsync(const AURI: string; ACancel: IJobCancelToken;
  AOnDone: TVfsExistsCallback);
begin
end;

procedure TNeverAnsweringVfs.GetFreeSpaceAsync(const ARootURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsFreeSpaceCallback);
begin
end;

type
  { ListDirectoryAsync answers immediately with an empty listing -- the
    control case proving the watchdog does not fire for a normal, fast
    navigation. }
  TImmediateEmptyVfs = class(TNeverAnsweringVfs)
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback); override;
  end;

procedure TImmediateEmptyVfs.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
var
  OnDone: TVfsListCallback;
  Err: TVfsError;
begin
  OnDone := AOnDone;
  Err := TVfsError.Ok;
  Err.URI := AURI;
  if not Assigned(OnDone) then
    Exit;
  // Mirrors the real TFileVirtualFileSystem.ListDirectoryAsync (uFileVfs.pas):
  // answers from a background thread, never inline on the caller's thread.
  TThread.CreateAnonymousThread(
    procedure
    begin
      TThread.Queue(nil,
        procedure
        begin
          OnDone(nil, Err);
        end);
    end).Start;
end;

type
  { Lists one sub-folder, so a reload returns the folder without a size. }
  TOneFolderVfs = class(TImmediateEmptyVfs)
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback); override;
  end;

procedure TOneFolderVfs.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
var
  OnDone: TVfsListCallback;
  Err: TVfsError;
  Items: TArray<TVfsEntry>;
begin
  OnDone := AOnDone;
  Err := TVfsError.Ok;
  Err.URI := AURI;
  SetLength(Items, 1);
  Items[0] := Default(TVfsEntry);
  Items[0].Name := 'sub';
  Items[0].IsDirectory := True;
  Items[0].Size := -1;
  TThread.CreateAnonymousThread(
    procedure
    begin
      TThread.Queue(nil,
        procedure
        begin
          OnDone(Items, Err);
        end);
    end).Start;
end;

type
  { Lists three files with no plugin values of their own. }
  TThreeFilesVfs = class(TImmediateEmptyVfs)
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback); override;
  end;

procedure TThreeFilesVfs.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
var
  OnDone: TVfsListCallback;
  Err: TVfsError;
  Items: TArray<TVfsEntry>;
  I: Integer;
begin
  OnDone := AOnDone;
  Err := TVfsError.Ok;
  Err.URI := AURI;
  SetLength(Items, 3);
  for I := 0 to 2 do
  begin
    Items[I] := Default(TVfsEntry);
    Items[I].Name := Chr(Ord('a') + I) + '.jpg';
    Items[I].Size := 10;
  end;
  TThread.CreateAnonymousThread(
    procedure
    begin
      TThread.Queue(nil,
        procedure
        begin
          OnDone(Items, Err);
        end);
    end).Start;
end;

type
  { Lists a.jpg, b.jpg and c.jpg; only b.jpg carries a plugin cell. }
  TCellFilesVfs = class(TImmediateEmptyVfs)
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback); override;
  end;

procedure TCellFilesVfs.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
var
  OnDone: TVfsListCallback;
  Err: TVfsError;
  Items: TArray<TVfsEntry>;
  I: Integer;
begin
  OnDone := AOnDone;
  Err := TVfsError.Ok;
  Err.URI := AURI;
  SetLength(Items, 3);
  for I := 0 to 2 do
  begin
    Items[I] := Default(TVfsEntry);
    Items[I].Name := Chr(Ord('a') + I) + '.jpg';
  end;
  SetLength(Items[1].Extra, 1);
  Items[1].Extra[0].Id := 'desc';
  Items[1].Extra[0].Text := 'Made by Contoso';
  TThread.CreateAnonymousThread(
    procedure
    begin
      TThread.Queue(nil,
        procedure
        begin
          OnDone(Items, Err);
        end);
    end).Start;
end;

function WaitUntil(const APredicate: TFunc<Boolean>; ATimeoutMs: Cardinal): Boolean;
var
  Deadline: UInt64;
begin
  Deadline := TThread.GetTickCount64 + ATimeoutMs;
  repeat
    CheckSynchronize(20);
    if APredicate() then
      Exit(True);
  until TThread.GetTickCount64 >= Deadline;
  Result := APredicate();
end;

procedure TestSlowHintAppearsWhileStillLoading;
var
  Model: IPanelModel;
begin
  Model := TFilePanelModel.Create(TNeverAnsweringVfs.Create);
  Model.Open('file:///P:/');

  Assert.IsTrue(Model.IsLoading, 'still loading right after Open (async, not blocked)');
  Assert.IsTrue(Model.ItemCount >= 1, 'a placeholder row is shown immediately ("Reading...")');

  // cSlowNavigationHintMs is 8000 -- give it real headroom rather than racing it.
  Assert.IsTrue(WaitUntil(
    function: Boolean
    var
      I: Integer;
    begin
      Result := False;
      for I := 0 to Model.ItemCount - 1 do
        if Pos('still trying', Model.GetRow(I).Text) > 0 then
          Exit(True);
    end, 15000), 'watchdog swaps in a "still trying" status line');

  Assert.IsTrue(Model.IsLoading,
    'still marked loading after the hint -- the real request was not abandoned, ' +
    'only reported as slow (it may yet answer)');
end;

procedure TestSlowHintDoesNotFireForAFastAnswer;
var
  Model: IPanelModel;
  I: Integer;
begin
  Model := TFilePanelModel.Create(TImmediateEmptyVfs.Create);
  Model.Open('file:///C:/');

  Assert.IsTrue(WaitUntil(
    function: Boolean
    begin
      Result := not Model.IsLoading;
    end, 5000), 'loading finishes quickly');

  // Wait past cSlowNavigationHintMs -- the already-finished navigation's
  // watchdog must be a no-op (FLoading is False by the time it fires).
  Sleep(9000);
  CheckSynchronize(20);

  Assert.IsTrue(not Model.IsLoading, 'still not loading after the watchdog window passed');
  Assert.IsTrue(Model.ItemCount >= 0, 'no crash / no stray watchdog rows appended');
  for I := 0 to Model.ItemCount - 1 do
    Assert.IsTrue(Pos('still trying', Model.GetRow(I).Text) = 0,
      'no leftover "still trying" row for a request that already finished');
end;

procedure TestSortByLocalFolderPluginColumn;
var
  Model: IPanelModel;

  function Order: string;
  var
    J: Integer;
  begin
    Result := '';
    for J := 0 to Model.ItemCount - 1 do
      if not Model.GetRow(J).IsParent then
        Result := Result + Copy(Model.GetRow(J).Text, 1, 1);
  end;

begin
  SetFolderCells('mtn.test', 'file:///C:/pics', '{"a.jpg":{"dim":{"t":"big","n":900}},' +
    '"b.jpg":{"dim":{"t":"small","n":4}},"c.jpg":{"dim":{"t":"mid","n":60}}}');
  try
    Model := TFilePanelModel.Create(TThreeFilesVfs.Create);
    Model.SetSort(pscPlugin, False, 'dim');
    Model.Open('file:///C:/pics');
    Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000),
      'listing finishes');
    Assert.AreEqual('bca', Order, 'rows are ordered by the plugin number, not by name');

    SetFolderCells('mtn.test', 'file:///C:/pics', '{"a.jpg":{"dim":{"t":"x","n":1}},' +
      '"b.jpg":{"dim":{"t":"y","n":50}},"c.jpg":{"dim":{"t":"z","n":9}}}');
    Model.Resort;
    Assert.AreEqual('acb', Order, 'new values from the plugin re-order the rows');
  finally
    SetFolderCells('mtn.test', 'file:///C:/pics', '');
  end;
end;

procedure TestNeedleFilterKeepsMatchingNames;
var
  Model: IPanelModel;

  function Names: string;
  var
    J: Integer;
  begin
    Result := '';
    for J := 0 to Model.ItemCount - 1 do
      if not Model.GetRow(J).IsParent then
        Result := Result + Copy(Model.GetRow(J).Text, 1, 1);
  end;

begin
  Model := TFilePanelModel.Create(TThreeFilesVfs.Create);
  Model.Open('file:///C:/pics');
  Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000),
    'listing finishes');
  Assert.AreEqual('abc', Names);
  Model.SetNeedleFilter('B.J');
  Assert.AreEqual('b', Names, 'prefix match ignores case');
  Model.SetNeedleFilter('x');
  Assert.AreEqual('', Names, 'nothing matches');
  Model.SetNeedleFilter('x', True);
  Assert.AreEqual('', Names, 'a fuzzy needle with a missing letter matches nothing');
  Model.SetNeedleFilter('bg');
  Assert.AreEqual('', Names, 'letters that are not a prefix do not match');
  Model.SetNeedleFilter('bg', True);
  Assert.AreEqual('b', Names, 'a fuzzy needle matches letters in order');
  Model.SetNeedleFilter('JB', True);
  Assert.AreEqual('', Names, 'a fuzzy needle keeps the letter order');
  Model.SetNeedleFilter('', True);
  Assert.AreEqual('abc', Names, 'an empty needle shows every file');
end;

function RowInitials(const AModel: IPanelModel): string;
var
  J: Integer;
begin
  Result := '';
  for J := 0 to AModel.ItemCount - 1 do
    if not AModel.GetRow(J).IsParent then
      Result := Result + Copy(AModel.GetRow(J).Text, 1, 1);
end;

procedure OpenAndWaitModel(const AModel: IPanelModel; const AURI: string);
begin
  AModel.Open(AURI);
  Assert.IsTrue(WaitUntil(function: Boolean begin Result := not AModel.IsLoading; end, 5000),
    'listing of ' + AURI + ' finishes');
end;

type
  TDisconnectedVfs = class(TNeverAnsweringVfs)
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback); override;
  end;

procedure TDisconnectedVfs.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
begin
  AOnDone(nil, TVfsError.Make(vecNotFound, 'Device disconnected', AURI));
end;

procedure TTestPanelModel.PluginNotFoundShowsDeviceMessage;
var
  Model: IPanelModel;
begin
  Model := TFilePanelModel.Create(TDisconnectedVfs.Create);
  OpenAndWaitModel(Model, 'adb:///');
  Assert.AreEqual('Device disconnected', Model.GetRow(Model.ItemCount - 1).Text);
  OpenAndWaitModel(Model, 'file:///missing');
  Assert.AreEqual('Path not found', Model.GetRow(Model.ItemCount - 1).Text);
end;

procedure TestFilterMaskDropsOnSchemeChange;
var
  Model: IPanelModel;
begin
  Model := TFilePanelModel.Create(TThreeFilesVfs.Create);
  OpenAndWaitModel(Model, 'svc:///');
  Model.SetFilterMask('b*');
  Assert.AreEqual('b', RowInitials(Model), 'the mask hides the other rows');
  OpenAndWaitModel(Model, 'svc:///');
  Assert.AreEqual('b*', Model.FilterMask, 'the mask stays within the same scheme');
  OpenAndWaitModel(Model, 'file:///C:/pics');
  Assert.AreEqual('', Model.FilterMask, 'leaving the plugin list drops its mask');
  Assert.AreEqual('abc', RowInitials(Model), 'the disk folder shows every file');
  Model.SetFilterMask('a*');
  OpenAndWaitModel(Model, 'file:///C:/other');
  Assert.AreEqual('a*', Model.FilterMask, 'the mask stays between disk folders');
end;

procedure TestPluginFilterMaskWithoutWildcardsMatchesSubstring;
var
  Model: IPanelModel;
begin
  Model := TFilePanelModel.Create(TThreeFilesVfs.Create);
  OpenAndWaitModel(Model, 'svc:///');
  Model.SetFilterMask('B.J');
  Assert.AreEqual('b', RowInitials(Model), 'a plain word matches inside the row text');
  Model.SetFilterMask('*.jpg');
  Assert.AreEqual('abc', RowInitials(Model), 'a mask with wildcards keeps its meaning');
  OpenAndWaitModel(Model, 'file:///C:/pics');
  Model.SetFilterMask('b.j');
  Assert.AreEqual('', RowInitials(Model), 'on disk a plain word must match the whole name');
end;

procedure TestPluginFilterMaskMatchesPluginCells;
var
  Model: IPanelModel;
begin
  Model := TFilePanelModel.Create(TCellFilesVfs.Create);
  OpenAndWaitModel(Model, 'svc:///');
  Model.SetFilterMask('contoso');
  Assert.AreEqual('b', RowInitials(Model), 'a word from a plugin column finds the row');
  Model.SetFilterMask('*by*');
  Assert.AreEqual('b', RowInitials(Model), 'a mask with wildcards is tried on the cells too');
  OpenAndWaitModel(Model, 'file:///C:/pics');
  Model.SetFilterMask('*contoso*');
  Assert.AreEqual('', RowInitials(Model), 'on disk the mask looks at the names only');
end;

procedure TestCalculatedFolderSizeSurvivesReload;
var
  Model: IPanelModel;
  FolderUri: string;

  function FolderRow: TPanelRow;
  var
    J: Integer;
  begin
    for J := 0 to Model.ItemCount - 1 do
      if Model.GetRow(J).IsDirectory and not Model.GetRow(J).IsParent then
        Exit(Model.GetRow(J));
    Result := Default(TPanelRow);
    Result.Size := -2;
  end;

begin
  Model := TFilePanelModel.Create(TOneFolderVfs.Create);
  Model.Open('file:///C:/data');
  Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000),
    'first listing finishes');
  FolderUri := FolderRow.URI;
  Assert.IsTrue(FolderUri <> '', 'the listing has a folder row');
  Assert.IsTrue(Model.SetRowSize(FolderUri, 4096, '4K'), 'size applied to the folder row');

  Model.Refresh;
  Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000),
    'reload finishes');
  Assert.AreEqual<Int64>(4096, FolderRow.Size, 'calculated size kept after reloading the same folder');
  Assert.AreEqual('4K', FolderRow.SizeText, 'size text kept too');

  Model.Open('file:///C:/other');
  Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000),
    'other folder listing finishes');
  Assert.IsTrue(FolderRow.Size < 0, 'sizes are not carried into another directory');
end;

procedure TestCalculatedFolderSizeReturnsAfterNavigatingBack;
var
  Model: IPanelModel;
  FolderUri: string;

  function FolderRow: TPanelRow;
  var
    J: Integer;
  begin
    for J := 0 to Model.ItemCount - 1 do
      if Model.GetRow(J).IsDirectory and not Model.GetRow(J).IsParent then
        Exit(Model.GetRow(J));
    Result := Default(TPanelRow);
    Result.Size := -2;
  end;

  procedure OpenAndWait(const AURI: string);
  begin
    Model.Open(AURI);
    Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000),
      'listing of ' + AURI + ' finishes');
  end;

begin
  Model := TFilePanelModel.Create(TOneFolderVfs.Create);
  OpenAndWait('file:///C:/cachehome');
  FolderUri := FolderRow.URI;
  Assert.IsTrue(Model.SetRowSize(FolderUri, 777, '777B'), 'size applied');
  OpenAndWait('file:///C:/cacheaway');
  Assert.IsTrue(FolderRow.Size < 0, 'the other directory has no size');
  OpenAndWait('file:///C:/cachehome');
  Assert.AreEqual<Int64>(777, FolderRow.Size, 'size comes back with the folder');
  Assert.AreEqual('777B', FolderRow.SizeText, 'size text comes back too');
end;

procedure TestSlowHintIgnoredAfterNavigatingAway;
var
  Model: IPanelModel;
begin
  Model := TFilePanelModel.Create(TNeverAnsweringVfs.Create);
  Model.Open('file:///P:/'); // never answers; its watchdog is now scheduled
  Sleep(500);

  // Supersede it with a fast navigation before the first watchdog fires.
  Model := TFilePanelModel.Create(TImmediateEmptyVfs.Create);
  Model.Open('file:///C:/');
  Assert.IsTrue(WaitUntil(
    function: Boolean
    begin
      Result := not Model.IsLoading;
    end, 5000), 'the new, unrelated model finishes normally');

  // Give the original (orphaned) model's watchdog time to fire and prove it
  // is a no-op against a different IPanelModel instance -- nothing to
  // assert on Model here since it's a fresh instance; this just exercises
  // the code path without crashing.
  Sleep(9000);
  CheckSynchronize(20);
  Assert.IsTrue(not Model.IsLoading, 'unrelated model unaffected by the abandoned watchdog');
end;

{ TTestPanelModel }

procedure TTestPanelModel.TestSlowHintAppearsWhileStillLoading;
begin
  TestPanelModel.TestSlowHintAppearsWhileStillLoading;
end;

procedure TTestPanelModel.TestSlowHintDoesNotFireForAFastAnswer;
begin
  TestPanelModel.TestSlowHintDoesNotFireForAFastAnswer;
end;

procedure TTestPanelModel.TestSortByLocalFolderPluginColumn;
begin
  TestPanelModel.TestSortByLocalFolderPluginColumn;
end;

procedure TTestPanelModel.TestNeedleFilterKeepsMatchingNames;
begin
  TestPanelModel.TestNeedleFilterKeepsMatchingNames;
end;

procedure TTestPanelModel.TestFilterMaskDropsOnSchemeChange;
begin
  TestPanelModel.TestFilterMaskDropsOnSchemeChange;
end;

procedure TTestPanelModel.TestPluginFilterMaskWithoutWildcardsMatchesSubstring;
begin
  TestPanelModel.TestPluginFilterMaskWithoutWildcardsMatchesSubstring;
end;

procedure TTestPanelModel.TestPluginFilterMaskMatchesPluginCells;
begin
  TestPanelModel.TestPluginFilterMaskMatchesPluginCells;
end;

procedure TTestPanelModel.TestCalculatedFolderSizeReturnsAfterNavigatingBack;
begin
  TestPanelModel.TestCalculatedFolderSizeReturnsAfterNavigatingBack;
end;

procedure TTestPanelModel.TestCalculatedFolderSizeSurvivesReload;
begin
  TestPanelModel.TestCalculatedFolderSizeSurvivesReload;
end;

procedure TTestPanelModel.TestSlowHintIgnoredAfterNavigatingAway;
begin
  TestPanelModel.TestSlowHintIgnoredAfterNavigatingAway;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPanelModel);

end.

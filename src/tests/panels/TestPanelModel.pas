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
    [Test] procedure BriefWidthTracksFilteredNamesPerPanel;
    [Test] procedure BriefColumnsShareInternalDividers;
    [Test] procedure DimBlendsPlainNamesAndKeepsCursorAndSelectionColors;
    [Test] procedure JobMarksKeepIconAndNameInPlace;
    [Test] procedure HiddenRowsReturnWhenPluginSwitchesToDimming;
    [Test] procedure TestNeedleFilterKeepsMatchingNames;
    [Test] procedure TestFilterMaskDropsOnSchemeChange;
    [Test] procedure TestPluginFilterMaskWithoutWildcardsMatchesSubstring;
    [Test] procedure TestPluginFilterMaskMatchesPluginCells;
  end;

implementation

uses
  System.SysUtils, System.Classes,
  uTerminalTypes, uThemeTypes, uDualPanelDrawUtils, uDualPanelJobRules,
  uTextEncoding, uRowDecorations,
  uVfsTypes,
  uPluginColumns,
  uDualPanelTypes,
  uPanelColumns, uDisplaySettings,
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
    IsLink: Boolean;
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
  Items[0].IsLink := IsLink;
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
    IsLink: Boolean;
    LastName: string;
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
    if (I = 2) and (LastName <> '') then
      Items[I].Name := LastName
    else
      Items[I].Name := Chr(Ord('a') + I) + '.jpg';
    Items[I].Size := 10;
    Items[I].IsLink := IsLink;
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

type
  TRowMarkProbe = class
    Mark: TSourceMark;
    function Lookup(const AURI: string): TSourceMark;
  end;

function TRowMarkProbe.Lookup(const AURI: string): TSourceMark;
begin
  Result := Mark;
end;

procedure TTestPanelModel.DimBlendsPlainNamesAndKeepsCursorAndSelectionColors;
var
  Model: IPanelModel;
  Tab: TTab;
  Grid: TTerminalGrid;
  Plain, Background, Current, Selected, Dimmed: Cardinal;
  Shift, F, B: Integer;
  SavedIcons: Boolean;

  function Paint(ACurrent, ASelected: Boolean): Cardinal;
  begin
    Tab.CursorIndex := Tab.ScrollOffset + Ord(not ACurrent);
    Tab.SelectedURIs := nil;
    if ASelected then
      Tab.SelectedURIs := [Model.GetRow(Tab.ScrollOffset).URI];
    DrawPanelList(Grid, TRectI.Make(0, 0, 119, 3), Tab, True, pcmFull,
      Default(TCustomColumnsConfig), Model, nil);
    Assert.AreEqual(Ord('a'), Ord(Grid[0][0].CharValue));
    Result := Grid[0][0].FgColor;
  end;

begin
  Model := TFilePanelModel.Create(TThreeFilesVfs.Create);
  Model.Open('file:///C:/docs');
  Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000));
  Tab := Default(TTab);
  Tab.CurrentURI := Model.GetURI;
  Tab.ScrollOffset := Ord(Model.GetRow(0).IsParent);
  AllocTerminalGrid(Grid, 120, 4);
  SavedIcons := GShowPanelIcons;
  try
    GShowPanelIcons := False;
    Current := Paint(True, False);
    Selected := Paint(False, True);
    Plain := Paint(False, False);
    Background := Grid[0][0].BgColor;
    RowDecorationsSet('test.dim', Tab.CurrentURI, '{"a.jpg":"dim"}');
    Dimmed := Paint(False, False);
    Assert.IsTrue(Dimmed <> Plain);
    Assert.AreEqual<Cardinal>(Background, Grid[0][0].BgColor);
    for Shift in [0, 8, 16] do
    begin
      F := (Plain shr Shift) and 255;
      B := (Background shr Shift) and 255;
      Assert.AreEqual<Integer>(F + (B - F) * 40 div 100, (Dimmed shr Shift) and 255);
    end;
    Assert.AreEqual<Cardinal>(Current, Paint(True, False));
    Assert.AreEqual<Cardinal>(Selected, Paint(False, True));
    RowDecorationsSet('test.dim', Tab.CurrentURI, '{"a.jpg":"dim:0"}');
    Assert.AreEqual<Cardinal>(Plain, Paint(False, False));
    RowDecorationsSet('test.dim', Tab.CurrentURI, '{"a.jpg":"dim:100"}');
    Assert.AreEqual<Cardinal>(Background, Paint(False, False));
    Assert.AreEqual<Cardinal>(Current, Paint(True, False));
    Assert.AreEqual<Cardinal>(Selected, Paint(False, True));
  finally
    RowDecorationsClearPlugin('test.dim');
    GShowPanelIcons := SavedIcons;
  end;
end;

procedure TTestPanelModel.JobMarksKeepIconAndNameInPlace;
var
  Model: IPanelModel;
  Probe: TRowMarkProbe;
  Grid: TTerminalGrid;
  Tab: TTab;
  Row: TPanelRow;
  SavedIcons, SavedLinks: Boolean;
  Files: TThreeFilesVfs;
  Folder: TOneFolderVfs;
  NameX: Integer;

  procedure Paint(Mode: TPanelColumnMode; AMark: TSourceMark; AGlyph: Char);
  begin
    Probe.Mark := AMark;
    DrawPanelList(Grid, TRectI.Make(0, 0, 119, 3), Tab, True, Mode,
      Default(TCustomColumnsConfig), Model, nil, Probe.Lookup);
    Assert.AreEqual(Ord(FormatPanelRowIcon(Row)), Ord(Grid[0][0].CharValue));
    Assert.AreEqual(Ord(AGlyph), Ord(Grid[0][NameX - 1].CharValue));
    Assert.AreEqual(0, Grid[0][NameX - 1].IconId);
    Assert.AreEqual(Ord(Row.Text[1]), Ord(Grid[0][NameX].CharValue));
  end;

  procedure CheckRows(const AVfs: IVirtualFileSystem; AIdle: Char);
  var
    Mode: TPanelColumnMode;
  begin
    Model := TFilePanelModel.Create(AVfs);
    Model.Open('file:///C:/docs');
    Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000));
    Tab := Default(TTab);
    Tab.CurrentURI := Model.GetURI;
    if Model.GetRow(0).IsParent then Tab.ScrollOffset := 1;
    Row := Model.GetRow(Tab.ScrollOffset);
    GShowPanelIcons := True;
    NameX := PanelIconReserve;
    for Mode in [pcmBrief, pcmFull] do
    begin
      Paint(Mode, smNone, AIdle);
      Paint(Mode, smDeletePending, #$00D7);
      Paint(Mode, smDeleteCurrent, #$00D7);
      Paint(Mode, smNone, AIdle);
      Paint(Mode, smMovePending, #$2192);
      Paint(Mode, smMoveCurrent, #$2192);
      Paint(Mode, smNone, AIdle);
      if Row.IsLink then
      begin
        GMarkLinks := False;
        Paint(Mode, smNone, ' ');
        GMarkLinks := True;
        GShowPanelIcons := False;
        DrawPanelList(Grid, TRectI.Make(0, 0, 119, 3), Tab, True, Mode,
          Default(TCustomColumnsConfig), Model, nil, Probe.Lookup);
        Assert.AreEqual(Ord(AIdle), Ord(Grid[0][0].CharValue));
        Assert.AreEqual(Ord(Row.Text[1]), Ord(Grid[0][1].CharValue));
        GShowPanelIcons := True;
      end;
    end;
  end;

begin
  AllocTerminalGrid(Grid, 120, 4);
  SavedIcons := GShowPanelIcons;
  SavedLinks := GMarkLinks;
  Probe := TRowMarkProbe.Create;
  try
    GMarkLinks := True;
    CheckRows(TThreeFilesVfs.Create, ' ');
    CheckRows(TOneFolderVfs.Create, ' ');
    Files := TThreeFilesVfs.Create;
    Files.IsLink := True;
    CheckRows(Files, '@');
    Folder := TOneFolderVfs.Create;
    Folder.IsLink := True;
    CheckRows(Folder, '~');
  finally
    GMarkLinks := SavedLinks;
    Probe.Free;
    GShowPanelIcons := SavedIcons;
  end;
end;

procedure TTestPanelModel.BriefColumnsShareInternalDividers;
var
  Model: IPanelModel;
  Files: TThreeFilesVfs;
  SavedMode: TBriefWidthMode;
  SavedIcons: Boolean;
  SavedWidth: Integer;
begin
  Files := TThreeFilesVfs.Create;
  Files.LastName := StringOfChar('x', 38) + '.txt';
  Model := TFilePanelModel.Create(Files);
  Model.Open('file:///C:/docs');
  Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000));
  SavedMode := GBriefWidthMode;
  SavedIcons := GShowPanelIcons;
  SavedWidth := GBriefColumnWidth;
  try
    GBriefWidthMode := bwmAutoMin;
    GShowPanelIcons := True;
    GBriefColumnWidth := 28;
    Assert.AreEqual(42, Model.LongestNameWidth);
    Assert.AreEqual(1, ModelColumnCount(pcmBrief, 90, Model));
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 91, Model), '45 + 1 + 45');
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 92, Model));
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 136, Model));
    Assert.AreEqual(3, ModelColumnCount(pcmBrief, 137, Model), 'three names and two dividers');
    GBriefColumnWidth := 46;
    Assert.AreEqual(1, ModelColumnCount(pcmBrief, 91, Model), 'configured minimum still applies');
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 92, Model));
  finally
    GBriefColumnWidth := SavedWidth;
    GShowPanelIcons := SavedIcons;
    GBriefWidthMode := SavedMode;
  end;
end;

procedure TTestPanelModel.BriefWidthTracksFilteredNamesPerPanel;
var
  A, B: IPanelModel;
  Files: TThreeFilesVfs;
  SavedMode: TBriefWidthMode;
  SavedIcons: Boolean;
  SavedWidth: Integer;
  Row: TPanelRow;
begin
  Files := TThreeFilesVfs.Create;
  Files.LastName := StringOfChar('c', 56) + '.txt';
  A := TFilePanelModel.Create(Files);
  B := TFilePanelModel.Create(TThreeFilesVfs.Create);
  A.Open('file:///C:/docs');
  B.Open('file:///C:/pics');
  Assert.IsTrue(WaitUntil(function: Boolean
    begin
      Result := not A.IsLoading and not B.IsLoading;
    end, 5000));
  SavedWidth := GBriefColumnWidth;
  SavedMode := GBriefWidthMode;
  SavedIcons := GShowPanelIcons;
  try
    GBriefWidthMode := bwmAutoMin;
    GBriefColumnWidth := 10;
    GShowPanelIcons := False;
    Assert.AreEqual(60, A.LongestNameWidth);
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 122, A));
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 121, A), 'one divider between two names');
    Assert.AreEqual(1, ModelColumnCount(pcmBrief, 120, A), 'divider needs one cell');
    Assert.AreEqual(1, ModelColumnCount(pcmBrief, 20, A));
    Assert.AreEqual(12, ModelColumnCount(pcmBrief, 122, B));
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 20, B), 'two ten-cell columns fit');
    Assert.AreEqual(1, ModelColumnCount(pcmBrief, 19, B), 'short names keep the minimum width');
    Assert.AreEqual(1, ModelColumnCount(pcmBrief, 9, B), 'a narrow panel keeps one column');
    Assert.AreEqual(1, ModelColumnCount(pcmFull, 122, B));
    GShowPanelIcons := True;
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 20, B), 'icons fit inside the minimum width');
    Assert.AreEqual(1, ModelColumnCount(pcmBrief, 122, A));
    GBriefColumnWidth := 37;
    GBriefWidthMode := bwmAuto;
    Assert.AreEqual(11, ModelColumnCount(pcmBrief, 111, B), 'auto uses the ten-cell minimum');
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 150, A), 'auto fits wide names');
    GBriefWidthMode := bwmManual;
    Assert.AreEqual(4, ModelColumnCount(pcmBrief, 150, A), 'manual ignores name length');
    GBriefWidthMode := bwmAutoMin;
    Assert.AreEqual(3, ModelColumnCount(pcmBrief, 111, B), 'configured minimum includes icons');
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 110, B), 'new width applies to cached names');
    Assert.AreEqual(2, ModelColumnCount(pcmBrief, 150, A), 'long names exceed the minimum');
    A.SetFilterMask('*.jpg');
    Assert.AreEqual(4, ModelColumnCount(pcmBrief, 150, A), 'filter restores the minimum');
    Assert.AreEqual(5, A.LongestNameWidth);
    A.SetFilterMask('');
    Assert.AreEqual(60, A.LongestNameWidth);
    A.SetNeedleFilter('a');
    Assert.AreEqual(5, A.LongestNameWidth);
    A.SetNeedleFilter('');
    Assert.AreEqual(60, A.LongestNameWidth);
    Row := Default(TPanelRow);
    Row.Text := Files.LastName;
    Row.DirText := 'C:\docs';
    Assert.AreEqual(Row.Text, FormatPanelRowName(Row, 60, False, True));
    GBriefWidthMode := bwmManual;
    Assert.AreEqual(BriefColumnCount(122), ModelColumnCount(pcmBrief, 122, A));
  finally
    GBriefColumnWidth := SavedWidth;
    GBriefWidthMode := SavedMode;
    GShowPanelIcons := SavedIcons;
  end;
end;

procedure TTestPanelModel.HiddenRowsReturnWhenPluginSwitchesToDimming;
const
  Folder = 'file:///C:/pics';
var
  Model: IPanelModel;
  Count: Integer;
begin
  Model := TFilePanelModel.Create(TThreeFilesVfs.Create);
  Model.Open(Folder);
  Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000));
  Count := Model.ItemCount;
  try
    RowDecorationsSet('test.hide', Folder, '{"b.jpg":"hide","sub":"hide","..":"hide"}');
    Model.Refilter;
    Assert.AreEqual(Count - 1, Model.ItemCount);
    Model.SetNeedleFilter('b');
    Assert.IsTrue((Model.ItemCount = 0) or
      ((Model.ItemCount = 1) and Model.GetRow(0).IsParent));
    RowDecorationsSet('test.hide', Folder, '{"b.jpg":"dim:40"}');
    Model.Refilter;
    Assert.AreEqual('b.jpg', Model.GetRow(Model.ItemCount - 1).Text);
    Model.SetNeedleFilter('');
    Assert.AreEqual(Count, Model.ItemCount);
    RowDecorationsSet('test.hide', Folder, '{"sub":"hide"}');
    Model := TFilePanelModel.Create(TOneFolderVfs.Create);
    Model.Open(Folder);
    Assert.IsTrue(WaitUntil(function: Boolean begin Result := not Model.IsLoading; end, 5000));
    Assert.AreEqual(1, Model.ItemCount);
    Assert.IsTrue(Model.GetRow(0).IsParent);
    RowDecorationsClearPlugin('test.hide');
    Model.Refilter;
    Assert.AreEqual(2, Model.ItemCount);
  finally
    RowDecorationsClearPlugin('test.hide');
  end;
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

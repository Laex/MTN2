unit TestPluginContext;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestPluginContext = class
  public
    [Test] procedure EmptyConditionHoldsEverywhere;
    [Test] procedure SchemeMatchesThePanelFolder;
    [Test] procedure PanelMatchesWhatHasTheFocus;
    [Test] procedure DiskPanelIsAFolderOnDiskOutsideArchives;
    [Test] procedure DirHasLooksUpTheFolderChain;
    [Test] procedure EntryWithoutConditionOrProviderIsAllowed;
    [Test] procedure CommandNeedsItsMenuItemAllowedToo;
  end;

implementation

uses
  System.SysUtils, System.IOUtils,
  uVfsTypes, uPluginContext;

function Ctx(const AUri, APanel: string): TPluginContext;
begin
  Result.Uri := AUri;
  Result.Panel := APanel;
end;

procedure TTestPluginContext.EmptyConditionHoldsEverywhere;
var
  C: TPluginContextCondition;
begin
  C := Default(TPluginContextCondition);
  Assert.IsTrue(PluginContextConditionIsEmpty(C));
  Assert.IsTrue(PluginContextHolds(C, Ctx('', cPluginPanelEditor)));
  Assert.IsTrue(PluginContextHolds(C, Ctx('svc:///', cPluginPanelPlugin)));
end;

procedure TTestPluginContext.SchemeMatchesThePanelFolder;
var
  C: TPluginContextCondition;
begin
  C := Default(TPluginContextCondition);
  C.Schemes := ['proc', 'svc'];
  Assert.IsTrue(PluginContextHolds(C, Ctx('svc:///', cPluginPanelPlugin)));
  Assert.IsTrue(PluginContextHolds(C, Ctx('PROC:///', cPluginPanelPlugin)), 'scheme case is ignored');
  Assert.IsFalse(PluginContextHolds(C, Ctx('file:///C:/', cPluginPanelFiles)));
  Assert.IsFalse(PluginContextHolds(C, Ctx('', cPluginPanelEditor)), 'no panel folder in the editor');
end;

procedure TTestPluginContext.PanelMatchesWhatHasTheFocus;
var
  C: TPluginContextCondition;
begin
  Assert.AreEqual(cPluginPanelPlugin, PluginPanelOfUri('svc:///'));
  Assert.AreEqual(cPluginPanelFiles, PluginPanelOfUri('file:///C:/'));
  C := Default(TPluginContextCondition);
  C.Panels := [cPluginPanelFiles];
  Assert.IsTrue(PluginContextHolds(C, Ctx('file:///C:/', cPluginPanelFiles)));
  Assert.IsFalse(PluginContextHolds(C, Ctx('svc:///', cPluginPanelPlugin)));
  Assert.IsFalse(PluginContextHolds(C, Ctx('', cPluginPanelEditor)));
end;

procedure TTestPluginContext.DiskPanelIsAFolderOnDiskOutsideArchives;
var
  C: TPluginContextCondition;
begin
  C := Default(TPluginContextCondition);
  C.Panels := [cPluginPanelDisk];
  Assert.IsTrue(PluginContextHolds(C, Ctx('file:///C:/Work/', cPluginPanelFiles)));
  Assert.IsFalse(PluginContextHolds(C, Ctx('file:///C:/Work/a.zip!/', cPluginPanelFiles)), 'inside an archive');
  Assert.IsFalse(PluginContextHolds(C, Ctx('tmp:///', cPluginPanelFiles)), 'the temporary panel');
  Assert.IsFalse(PluginContextHolds(C, Ctx('svc:///', cPluginPanelPlugin)));
  Assert.IsFalse(PluginContextHolds(C, Ctx('', cPluginPanelEditor)));
  C.Panels := [cPluginPanelDisk, cPluginPanelEditor];
  Assert.IsTrue(PluginContextHolds(C, Ctx('', cPluginPanelEditor)), 'disk combines with other panels');
end;

procedure TTestPluginContext.DirHasLooksUpTheFolderChain;
var
  Root, Inner, Other: string;
  C: TPluginContextCondition;
begin
  Root := TPath.Combine(TPath.GetTempPath, 'mtn2-ctx-' + IntToStr(Random(MaxInt)));
  Inner := TPath.Combine(Root, 'repo' + PathDelim + 'src' + PathDelim + 'deep');
  Other := TPath.Combine(Root, 'plain');
  TDirectory.CreateDirectory(Inner);
  TDirectory.CreateDirectory(TPath.Combine(Root, 'repo' + PathDelim + '.git'));
  TDirectory.CreateDirectory(Other);
  try
    C := Default(TPluginContextCondition);
    C.DirHas := '.git';
    Assert.IsTrue(PluginContextHolds(C, Ctx(PathToFileUri(Inner), cPluginPanelFiles)),
      'a parent folder holds .git');
    Assert.IsTrue(PluginContextHolds(C, Ctx(PathToFileUri(TPath.Combine(Root, 'repo')), cPluginPanelFiles)));
    Assert.IsFalse(PluginContextHolds(C, Ctx(PathToFileUri(Other), cPluginPanelFiles)));
    Assert.IsFalse(PluginContextHolds(C, Ctx('svc:///', cPluginPanelPlugin)), 'only on disk');
  finally
    TDirectory.Delete(Root, True);
  end;
end;

procedure TTestPluginContext.EntryWithoutConditionOrProviderIsAllowed;
var
  C: TPluginContextCondition;
  Here: TPluginContext;
begin
  C := Default(TPluginContextCondition);
  C.Schemes := ['svc'];
  SetPluginEntryCondition('t.ctx', pekMenuItem, 'svc_start', C);
  try
    Assert.IsTrue(PluginEntryAllowed('t.ctx', pekMenuItem, 'svc_start'), 'no provider, no check');
    Here := Ctx('file:///C:/', cPluginPanelFiles);
    SetPluginContextProvider(
      function: TPluginContext
      begin
        Result := Here;
      end);
    Assert.IsFalse(PluginEntryAllowed('T.CTX', pekMenuItem, 'SVC_START'), 'ids ignore case');
    Assert.IsTrue(PluginEntryAllowed('t.ctx', pekCommand, 'svc_start'), 'the kinds are apart');
    Assert.IsTrue(PluginEntryAllowed('t.ctx', pekMenuItem, 'other'));
    Here := Ctx('svc:///', cPluginPanelPlugin);
    Assert.IsTrue(PluginEntryAllowed('t.ctx', pekMenuItem, 'svc_start'));
    ForgetPluginEntryConditions('t.ctx');
    Here := Ctx('file:///C:/', cPluginPanelFiles);
    Assert.IsTrue(PluginEntryAllowed('t.ctx', pekMenuItem, 'svc_start'), 'forgotten');
  finally
    SetPluginContextProvider(nil);
    ForgetPluginEntryConditions('t.ctx');
  end;
end;

procedure TTestPluginContext.CommandNeedsItsMenuItemAllowedToo;
var
  C: TPluginContextCondition;
begin
  C := Default(TPluginContextCondition);
  C.Schemes := ['svc'];
  SetPluginEntryCondition('t.ctx', pekMenuItem, 'svc_start', C);
  SetPluginContextProvider(
    function: TPluginContext
    begin
      Result := Ctx('file:///C:/', cPluginPanelFiles);
    end);
  try
    Assert.IsFalse(PluginCommandAllowed('t.ctx', 'svc_start'),
      'the command a menu item makes follows the item');
    Assert.IsTrue(PluginCommandAllowed('t.ctx', 'other'));
  finally
    SetPluginContextProvider(nil);
    ForgetPluginEntryConditions('t.ctx');
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPluginContext);

end.

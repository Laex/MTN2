unit TestTmpPanelPlugin;

{ Loads the TmpPanelPlugin library, copies a real file onto tmp:///, lists it. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestTmpPanelPlugin = class
  public
    [Test] procedure Run;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs, System.TypInfo,
  uPlatformInfo,
  uVfsTypes,
  uTextEncoding,
  uVfsRegistry,
  uPanelModel,
  uPanelPluginRegistry,
  uKeymap,
  uKeymapRegistry,
  uTerminalTypes,
  uThemeTypes,
  uDualPanelTypes,
  uDualPanelJobs,
  uDualPanelUiTypes,
  uDualPanelOverlays,
  uTopMenuBar,
  uMenuRegistry,
  uMessageBus,
  uPluginHostAbi,
  uVfsCdeclAdapter,
  uPluginLoader;

procedure WaitList(const AVfs: IVirtualFileSystem; const AURI: string;
  out AItems: TArray<TVfsEntry>; out AErr: TVfsError);
var
  Ev: TEvent;
  Items: TArray<TVfsEntry>;
  Err: TVfsError;
  Tick: Cardinal;
begin
  Ev := TEvent.Create(nil, True, False, '');
  try
    AVfs.ListDirectoryAsync(AURI, nil,
      procedure(const AList: TArray<TVfsEntry>; const AListErr: TVfsError)
      begin
        Items := AList;
        Err := AListErr;
        Ev.SetEvent;
      end);
    Tick := TThread.GetTickCount;
    while Ev.WaitFor(50) <> wrSignaled do
    begin
      CheckSynchronize;
      if TThread.GetTickCount - Tick > 15000 then
        raise Exception.Create('ListDirectoryAsync timed out');
    end;
    CheckSynchronize;
    AItems := Items;
    AErr := Err;
  finally
    Ev.Free;
  end;
end;

procedure WaitCopy(const AVfs: IVirtualFileSystem; const AFrom, ATo: string;
  out AErr: TVfsError);
var
  Ev: TEvent;
  Ok: Boolean;
  Err: TVfsError;
  Tick: Cardinal;
begin
  Ev := TEvent.Create(nil, True, False, '');
  try
    AVfs.CopyAsync(AFrom, ATo, nil, nil,
      procedure(const ASuccess: Boolean; const ACopyErr: TVfsError)
      begin
        Ok := ASuccess;
        Err := ACopyErr;
        Ev.SetEvent;
      end);
    Tick := TThread.GetTickCount;
    while Ev.WaitFor(50) <> wrSignaled do
    begin
      CheckSynchronize;
      if TThread.GetTickCount - Tick > 15000 then
        raise Exception.Create('CopyAsync timed out');
    end;
    CheckSynchronize;
    if not Ok and (Err.Code = vecOk) then
      Err := TVfsError.Make(vecIOError, 'copy failed', AFrom);
    AErr := Err;
  finally
    Ev.Free;
  end;
end;

procedure WaitDelete(const AVfs: IVirtualFileSystem; const AURI: string;
  out AErr: TVfsError);
var
  Ev: TEvent;
  Ok: Boolean;
  Err: TVfsError;
  Tick: Cardinal;
begin
  Ev := TEvent.Create(nil, True, False, '');
  try
    AVfs.DeleteAsync(AURI, vdmPermanent, nil, nil,
      procedure(const ASuccess: Boolean; const ADelErr: TVfsError)
      begin
        Ok := ASuccess;
        Err := ADelErr;
        Ev.SetEvent;
      end);
    Tick := TThread.GetTickCount;
    while Ev.WaitFor(50) <> wrSignaled do
    begin
      CheckSynchronize;
      if TThread.GetTickCount - Tick > 15000 then
        raise Exception.Create('DeleteAsync timed out');
    end;
    CheckSynchronize;
    if not Ok and (Err.Code = vecOk) then
      Err := TVfsError.Make(vecIOError, 'delete failed', AURI);
    AErr := Err;
  finally
    Ev.Free;
  end;
end;

procedure StagePlugin(const APluginsRoot, APluginDll: string);
var
  DestDir: string;
begin
  DestDir := TPath.Combine(APluginsRoot, 'mtn.tmp');
  TDirectory.CreateDirectory(DestDir);
  TFile.Copy(APluginDll, TPath.Combine(DestDir, PlatformSharedLibName('TmpPanelPlugin')), True);
  TFile.WriteAllText(TPath.Combine(DestDir, 'plugin.json'),
    '{"id":"mtn.tmp","name":"Temporary panel","version":"0.1.0","abi":1}', TEncoding.UTF8);
end;

procedure CheckTmpCopy(const ASrcUri: string; AMode: TJobOverwriteMode;
  AAnswer: TJobConflictAction; AExpectedPrompts, AExpectedSkipped: Integer;
  ACancelFirst: Boolean = False);
var
  Jobs: TPanelJobController;
  Done, Ok: Boolean;
  Prompts, Skipped: Integer;
  Question, ErrorText: string;
  Tick: Cardinal;
begin
  Done := False;
  Ok := False;
  Prompts := 0;
  Skipped := 0;
  Jobs := nil;
  Jobs := TPanelJobController.Create(nil, CreateDefaultVfs,
    procedure
    begin
      if Assigned(Jobs) and (Jobs.State.FilesSkipped > Skipped) then
        Skipped := Jobs.State.FilesSkipped;
    end,
    procedure(const ATitle, AMessage: string) begin ErrorText := AMessage; end,
    procedure(const APath, ANewLine, AExistingLine: string)
    begin
      Inc(Prompts);
      Question := APath;
      if Prompts > 1 then
        Jobs.ResolveOverwriteAsk(jcaCancel, False, '')
      else
        Jobs.ResolveOverwriteAsk(AAnswer, False, '');
    end,
    nil,
    procedure(const AHeadline, APath, AErrorLine: string)
    begin
      ErrorText := AErrorLine;
    end,
    procedure(ASucceeded: Boolean)
    begin
      Ok := ASucceeded;
      Done := True;
    end,
    nil, nil, nil);
  try
    if ACancelFirst then
    begin
      Jobs.BeginJob([ASrcUri], 'tmp:///', pjkCopy);
      Jobs.CloseJobUi;
    end;
    Jobs.BeginJob([ASrcUri], 'tmp:///', pjkCopy);
    Jobs.ApplyCopyMoveOptions('tmp:///', AMode, False);
    Jobs.ConfirmJob;
    Tick := TThread.GetTickCount;
    while not Done do
    begin
      CheckSynchronize(20);
      if TThread.GetTickCount - Tick > 15000 then
        Assert.Fail('Temporary panel copy timed out: ' + ErrorText);
    end;
    Assert.IsTrue(Ok = (AAnswer <> jcaCancel), 'copy result: ' + ErrorText);
    Assert.AreEqual(AExpectedPrompts, Prompts, 'duplicate prompts');
    if Prompts > 0 then
      Assert.AreEqual(FileUriToPath(ASrcUri), Question);
    Assert.AreEqual(AExpectedSkipped, Skipped, 'skipped references');
  finally
    Jobs.Free;
  end;
end;

var
  PluginDll, PluginsRoot, WorkDir, SrcTxt, SrcUri: string;
  Loaded, Failed, I: Integer;
  Backend: IVirtualFileSystem;
  Items: TArray<TVfsEntry>;
  VErr: TVfsError;
  Found: Boolean;

{ TTestTmpPanelPlugin }

procedure TTestTmpPanelPlugin.Run;
begin
  PluginDll := TPath.Combine(ExtractFilePath(ParamStr(0)), PlatformSharedLibName('TmpPanelPlugin'));
  if not TFile.Exists(PluginDll) then
    raise Exception.Create('The TmpPanelPlugin library not found: ' + PluginDll);

  WorkDir := TPath.Combine(TPath.GetTempPath, 'mtn2-tmp-plugin');
  TDirectory.CreateDirectory(WorkDir);
  SrcTxt := TPath.Combine(WorkDir, 'hello-tmp.txt');
  TFile.WriteAllText(SrcTxt, 'tmp-panel', TEncoding.UTF8);
  SrcUri := PathToFileUri(SrcTxt);

  Loaded := 0;
  Failed := 0;
  PluginLoader.OnLog :=
    procedure(const AFileName: string; AResult: TPluginLoadResult; const AMessage: string)
    begin
      if AResult = plrLoaded then
        Inc(Loaded)
      else if AResult <> plrSkippedHelperDll then
        Inc(Failed);
      System.Writeln(Format('  [plugin] %s: %s (%s)', [ExtractFileName(AFileName),
        GetEnumName(TypeInfo(TPluginLoadResult), Ord(AResult)), AMessage]));
    end;

  PluginsRoot := TPath.Combine(ExtractFilePath(ParamStr(0)), 'plugins-tmp-test');
  if TDirectory.Exists(PluginsRoot) then
    TDirectory.Delete(PluginsRoot, True);
  StagePlugin(PluginsRoot, PluginDll);
  PluginLoader.LoadPluginsFrom(PluginsRoot);
  Assert.IsTrue(Loaded >= 1, 'TmpPanelPlugin should load');
  Assert.IsTrue(Failed = 0, 'tmp plugin must not fail the loader');
  Assert.IsTrue(IsTmpPanelUri('tmp:///'), 'tmp:/// is tmp panel');
  Assert.IsTrue(not IsTmpPanelUri('file:///C:/'), 'file is not tmp');
  Assert.IsTrue(FileUriToPath('tmp:///') = '', 'tmp URI has no local path');
  Assert.IsTrue(JoinVfsUri('tmp:///', 'x.txt') = 'tmp:///', 'tmp join is flat');
  Assert.IsTrue(VfsUriTitle('tmp:///') = 'Temporary', 'tmp title');
  Assert.IsTrue(SameVfsUri('tmp:///', 'tmp://foo'), 'tmp URIs compare as one root');
  Assert.IsTrue(GlobalVfsRegistry.IsPluginOwned('tmp:///'), 'tmp:// is plugin-owned');
  Assert.IsTrue(GlobalVfsRegistry.TryResolve('tmp:///', Backend), 'resolve tmp URI');

  WaitList(Backend, 'tmp:///', Items, VErr);
  Assert.IsTrue(VErr.Code = vecOk, 'empty list ok: ' + VErr.Message);

  CheckTmpCopy(SrcUri, jomAsk, jcaOverwrite, 0, 0, True);
  WaitCopy(Backend, SrcUri, 'tmp:///', VErr);
  Assert.IsTrue(VErr.Code = vecAlreadyExists, 'duplicate reference without overwrite');
  CheckTmpCopy(SrcUri, jomAsk, jcaSkip, 1, 1);
  CheckTmpCopy(SrcUri, jomAsk, jcaCancel, 1, 0);
  CheckTmpCopy(SrcUri, jomAsk, jcaOverwrite, 1, 0);
  CheckTmpCopy(SrcUri, jomSkip, jcaSkip, 0, 1);
  CheckTmpCopy(SrcUri, jomOverwrite, jcaOverwrite, 0, 0);
  Assert.AreEqual('tmp-panel', TFile.ReadAllText(SrcTxt));

  WaitList(Backend, 'tmp:///', Items, VErr);
  Assert.IsTrue(VErr.Code = vecOk, 'list after copy: ' + VErr.Message);
  Assert.AreEqual<NativeInt>(1, Length(Items), 'one entry per path');
  Found := False;
  for I := 0 to High(Items) do
    if SameText(Items[I].Name, 'hello-tmp.txt') then
    begin
      Found := True;
      Assert.IsTrue(Items[I].TargetURI <> '', 'targetUri points at real file');
    end;
  Assert.IsTrue(Found, 'listing contains hello-tmp.txt');

  TDirectory.CreateDirectory(TPath.Combine(WorkDir, 'other'));
  SrcTxt := TPath.Combine(TPath.Combine(WorkDir, 'other'), 'hello-tmp.txt');
  TFile.WriteAllText(SrcTxt, 'tmp-2', TEncoding.UTF8);
  CheckTmpCopy(PathToFileUri(SrcTxt), jomAsk, jcaSkip, 0, 0);
  WaitList(Backend, 'tmp:///', Items, VErr);
  Assert.AreEqual<NativeInt>(2, Length(Items), 'same name in different folders');
  WaitDelete(Backend, SrcUri, VErr);
  Assert.IsTrue(VErr.Code = vecOk, 'F7-remove one ref: ' + VErr.Message);
  WaitList(Backend, 'tmp:///', Items, VErr);
  Assert.IsTrue(VErr.Code = vecOk, 'list after remove: ' + VErr.Message);
  Assert.IsTrue(Length(Items) = 1, 'one ref remains after remove');
  Assert.IsTrue(SameVfsUri(Items[0].TargetURI, PathToFileUri(SrcTxt)), 'remaining ref is second file');
  Assert.IsTrue(TFile.Exists(TPath.Combine(WorkDir, 'hello-tmp.txt')),
    'F7-remove does not delete the real file');

  WaitDelete(Backend, 'tmp:///', VErr);
  Assert.IsTrue(VErr.Code = vecOk, 'clear tmp list: ' + VErr.Message);
  WaitList(Backend, 'tmp:///', Items, VErr);
  Assert.IsTrue(VErr.Code = vecOk, 'list after clear: ' + VErr.Message);
  Assert.IsTrue(Length(Items) = 0, 'clear leaves an empty tmp panel');

  PluginLoader.UnloadAll;
  Assert.IsTrue(not GlobalVfsRegistry.IsPluginOwned('tmp:///'),
    'tmp:// not plugin-owned after unload');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestTmpPanelPlugin);

end.

library WinSysPlugin;

{ Native MTN2 plugin: the running processes and the services as folders of the
  panels (proc://, svc://), and on Windows the registry (reg://). Adds them to
  the Change Drive list (Alt+F1 / Alt+F2). Services are colored by their state;
  the Plugins menu starts, stops and restarts the service under the cursor, and
  on Windows also pauses and resumes it. Processes and services come from the
  system APIs on Windows and from /proc and systemctl on Linux. }

uses
  System.SysUtils, System.Classes, System.JSON, System.SyncObjs,
{$IFDEF MSWINDOWS}
  Winapi.Windows,
{$ELSE}
  uWinSysCodes,
{$ENDIF}
  uPluginHostAbi in '..\..\Core\uPluginHostAbi.pas',
  uPluginSdk in '..\..\Core\uPluginSdk.pas',
  uWinSysFormat in 'uWinSysFormat.pas',
  uWinSysRegistry,
  uWinSysProcess,
  uWinSysServices,
  uWinSysVfs in 'uWinSysVfs.pas';

const
  cPluginId = 'mtn.winsys';
{$IFDEF MSWINDOWS}
  cSchemes: array[0..2] of UTF8String = ('reg', 'proc', 'svc');
{$ELSE}
  cSchemes: array[0..1] of UTF8String = ('proc', 'svc');
{$ENDIF}
  cRowDecorationsAbi = 6;
  cPanelColumnsAbi = 9;
  // "ownView": the lists open with these columns (size = memory, modified =
  // start time for processes) instead of the file columns.
{$IFDEF MSWINDOWS}
  cProcColumnsJson =
    '{"builtin":["size","modified"],"ownView":true,"columns":[' +
    '{"id":"pid","title":"PID","width":7,"align":"right","default":true,"sortable":true},' +
    '{"id":"prio","title":"Prio","title_key":"ui.col.priority","width":8,"default":true,"sortable":true},' +
    '{"id":"threads","title":"Thr","title_key":"ui.col.threads","width":5,"align":"right","default":true,"sortable":true},' +
    '{"id":"cpu","title":"CPU %","title_key":"ui.col.cpu","width":6,"align":"right","default":true,"sortable":true},' +
    '{"id":"ppid","title":"PPID","width":7,"align":"right","default":false,"sortable":true},' +
    '{"id":"user","title":"Owner","title_key":"ui.col.user","width":20,"default":false,"sortable":true},' +
    '{"id":"path","title":"File","title_key":"ui.col.path","width":40,"default":false,"sortable":true}]}';
  cSvcColumnsJson =
    '{"builtin":[],"ownView":true,"columns":[' +
    '{"id":"state","title":"State","title_key":"ui.col.state","width":11,"default":true,"sortable":true},' +
    '{"id":"start","title":"Start","title_key":"ui.col.start","width":9,"default":true,"sortable":true},' +
    '{"id":"pid","title":"PID","width":7,"align":"right","default":true,"sortable":true},' +
    '{"id":"display","title":"Display name","title_key":"ui.col.display","width":30,"default":false,"sortable":true},' +
    '{"id":"account","title":"Account","title_key":"ui.col.account","width":22,"default":false,"sortable":true},' +
    '{"id":"path","title":"File","title_key":"ui.col.path","width":40,"default":false,"sortable":true},' +
    '{"id":"desc","title":"Description","title_key":"ui.col.desc","width":50,"default":false,"sortable":true}]}';
{$ELSE}
  cProcColumnsJson =
    '{"builtin":["size","modified"],"ownView":true,"columns":[' +
    '{"id":"pid","title":"PID","width":7,"align":"right","default":true,"sortable":true},' +
    '{"id":"threads","title":"Thr","title_key":"ui.col.threads","width":5,"align":"right","default":true,"sortable":true},' +
    '{"id":"ppid","title":"PPID","width":7,"align":"right","default":false,"sortable":true}]}';
  cSvcColumnsJson =
    '{"builtin":[],"ownView":true,"columns":[' +
    '{"id":"state","title":"State","title_key":"ui.col.state","width":11,"default":true,"sortable":true},' +
    '{"id":"pid","title":"PID","width":7,"align":"right","default":true,"sortable":true},' +
    '{"id":"display","title":"Display name","title_key":"ui.col.display","width":30,"default":false,"sortable":true}]}';
{$ENDIF}
  cControlTimeoutMs = 30000;
  cDrivePriority = 110;

type
  /// <summary>The outcome of a service operation, handed from the worker thread to the main thread.</summary>
  TControlResult = class
    Name: string;
    Err: Cardinal;
  end;

var
  GLock: TCriticalSection;
  GColorsUri: string;
  GColorsJson: string;

procedure PostToMain(ACallback: THostMainCallback; AData: Pointer);
var
  Id: UTF8String;
begin
  if not Assigned(GHostApi.PostToMain) then
    Exit;
  Id := UTF8String(cPluginId);
  GHostApi.PostToMain(PAnsiChar(Id), ACallback, AData);
end;

{ row colors of svc:/// }

procedure MainApplyColors(AUserData: Pointer); cdecl;
var
  Uri, Json: string;
  UriU, JsonU, Id: UTF8String;
begin
  if not Assigned(GHostApi.SetRowDecorations) then
    Exit;
  GLock.Enter;
  try
    Uri := GColorsUri;
    Json := GColorsJson;
  finally
    GLock.Leave;
  end;
  if Uri = '' then
    Exit;
  Id := UTF8String(cPluginId);
  UriU := UTF8String(Uri);
  JsonU := UTF8String(Json);
  GHostApi.SetRowDecorations(PAnsiChar(Id), PAnsiChar(UriU), PAnsiChar(JsonU));
end;

procedure OnServiceColors(const AFolderUri, AJson: string);
begin
  GLock.Enter;
  try
    GColorsUri := AFolderUri;
    GColorsJson := AJson;
  finally
    GLock.Leave;
  end;
  PostToMain(MainApplyColors, nil);
end;

{ service commands }

// The address of the row under the cursor in the active panel.
function ActiveCursorUri(const APanelInfo: string): string;
var
  Root, Side: TJSONValue;
  Active: string;
begin
  Result := '';
  if APanelInfo = '' then
    Exit;
  Root := TJSONObject.ParseJSONValue(APanelInfo);
  try
    if not (Root is TJSONObject) or not Root.TryGetValue<string>('active', Active) then
      Exit;
    Side := Root.GetValue<TJSONValue>(Active, nil);
    if Side is TJSONObject then
      Side.TryGetValue<string>('cursor', Result);
  finally
    Root.Free;
  end;
end;

procedure MainControlDone(AUserData: Pointer); cdecl;
var
  R: TControlResult;
begin
  R := TControlResult(AUserData);
  try
    if R.Err = 0 then
      Notice(Format(Tr('ui.msg.done', 'Service %s: done.'), [R.Name]), 0)
    else
      Notice(Format(Tr('ui.msg.failed', 'Service %s: %s'),
        [R.Name, WinSysErrorText(R.Err)]), 1);
    if Assigned(GHostApi.PanelRefresh) then
      GHostApi.PanelRefresh;
  finally
    R.Free;
  end;
end;

procedure RunServiceAction(AAction: TSvcAction);
var
  Kind: TWinSysKind;
  Segs: TArray<string>;
  Name: string;
begin
  if not ParseWinSysUri(ActiveCursorUri(HostText(GHostApi.PanelInfo)), Kind, Segs) or (Kind <> wkSvc) or
     (Length(Segs) <> 1) then
  begin
    Notice(Tr('ui.msg.notService', 'Put the cursor on a service in svc:///.'), 1);
    Exit;
  end;
  Name := Segs[0];
  // Starting and stopping wait for the service, so the work runs off the main thread.
  TThread.CreateAnonymousThread(
    procedure
    var
      R: TControlResult;
    begin
      R := TControlResult.Create;
      R.Name := Name;
      try
        R.Err := ControlServiceByName(Name, AAction, cControlTimeoutMs);
      except
        R.Err := ERROR_INVALID_FUNCTION;
      end;
      PostToMain(MainControlDone, R);
    end).Start;
end;

procedure CmdService(AUserData: Pointer); cdecl;
begin
  try
    RunServiceAction(TSvcAction(NativeInt(AUserData)));
  except
    // A failing command must not reach the host.
  end;
end;

procedure AddMenu(const AId, AKey, ADefault: string; AAction: TSvcAction; APriority: Int64);
var
  Id, Item, Caption: UTF8String;
begin
  Id := UTF8String(cPluginId);
  Item := UTF8String(AId);
  Caption := UTF8String(Tr(AKey, ADefault));
  GHostApi.RegisterMenuItem(PAnsiChar(Id), 'Plugins', PAnsiChar(Item), PAnsiChar(Caption),
    @CmdService, Pointer(NativeInt(Ord(AAction))), APriority);
end;

// The same action as the menu item, as a command a key chord can run.
procedure AddCommand(const ACommandId: string; AAction: TSvcAction);
var
  Id, Command: UTF8String;
begin
  if not Assigned(GHostApi.RegisterCommand) then
    Exit;
  Id := UTF8String(cPluginId);
  Command := UTF8String(ACommandId);
  GHostApi.RegisterCommand(PAnsiChar(Id), PAnsiChar(Command), @CmdService,
    Pointer(NativeInt(Ord(AAction))));
end;
{ item commands }

type
  /// <summary>The commands that work on the row under the cursor of proc:/// or svc:///.</summary>
  TItemAction = (iaSvcAuto, iaSvcManual, iaSvcDisabled,
    iaPrioIdle, iaPrioBelow, iaPrioNormal, iaPrioAbove, iaPrioHigh,
    iaSuspend, iaResume, iaKillTree,
    iaCopyPid, iaCopyName, iaCopyPath, iaReveal, iaGoLinked, iaAutoRefresh);

const
  cAutoRefreshMs = 3000;

var
  GKillPid: Cardinal;
  GKillName: string;
  GAutoRefresh: Boolean;
  GRefreshStop: TEvent;

// The folder shown by the active panel.
function ActiveFolderUri(const APanelInfo: string): string;
var
  Root, Side: TJSONValue;
  Active: string;
begin
  Result := '';
  if APanelInfo = '' then
    Exit;
  Root := TJSONObject.ParseJSONValue(APanelInfo);
  try
    if not (Root is TJSONObject) or not Root.TryGetValue<string>('active', Active) then
      Exit;
    Side := Root.GetValue<TJSONValue>(Active, nil);
    if Side is TJSONObject then
      Side.TryGetValue<string>('uri', Result);
  finally
    Root.Free;
  end;
end;

procedure PanelRefreshNow;
begin
  if Assigned(GHostApi.PanelRefresh) then
    GHostApi.PanelRefresh;
end;

function PanelGotoUri(const AUri: string): Boolean;
var
  U: UTF8String;
begin
  Result := False;
  if not Assigned(GHostApi.PanelGoto) then
    Exit;
  U := UTF8String(AUri);
  Result := GHostApi.PanelGoto(-1, PAnsiChar(U)) = 0;
end;

procedure PutOnClipboard(const AText: string);
var
  U: UTF8String;
begin
  if not Assigned(GHostApi.ClipboardSet) then
    Exit;
  U := UTF8String(AText);
  if GHostApi.ClipboardSet(PAnsiChar(U)) = 0 then
    Notice(Format(Tr('ui.msg.copied', 'Copied: %s'), [AText]), 0);
end;

procedure ReportResult(const AWhat: string; AErr: Cardinal);
begin
  if AErr = 0 then
    Notice(Format(Tr('ui.msg.itemDone', '%s: done.'), [AWhat]), 0)
  else
    Notice(Format(Tr('ui.msg.itemFailed', '%s: %s'), [AWhat, WinSysErrorText(AErr)]), 1);
  PanelRefreshNow;
end;

{$IFDEF MSWINDOWS}
// "name.exe (pid)" of a process, as its row is named.
function ProcessRowName(APid: Cardinal): string;
var
  Rows: TProcRows;
  R: TProcRow;
begin
  Result := '';
  if ListProcesses(Rows) <> 0 then
    Exit;
  for R in Rows do
    if R.Pid = APid then
      Exit(MakeProcessName(R.Exe, R.Pid));
end;

function ServiceProcessId(const AName: string): Cardinal;
var
  Rows: TSvcRows;
  R: TSvcRow;
begin
  Result := 0;
  if ListServices(Rows) <> 0 then
    Exit;
  for R in Rows do
    if SameText(R.Name, AName) then
      Exit(R.Pid);
end;

procedure MainKillDone(AUserData: Pointer); cdecl;
var
  R: TControlResult;
begin
  R := TControlResult(AUserData);
  try
    if R.Err = 0 then
      Notice(Format(Tr('ui.msg.treeDone', 'Process tree %s ended.'), [R.Name]), 0)
    else
      Notice(Format(Tr('ui.msg.treeFailed', 'Process tree %s: %s'), [R.Name, WinSysErrorText(R.Err)]), 1);
    PanelRefreshNow;
  finally
    R.Free;
  end;
end;

procedure OnKillDialog(AUserData: Pointer; AControlId, AValuesJson: PAnsiChar); cdecl;
var
  Pid: Cardinal;
  Name: string;
begin
  try
    if string(AControlId) <> 'kill' then
      Exit;
    Pid := GKillPid;
    Name := GKillName;
    TThread.CreateAnonymousThread(
      procedure
      var
        R: TControlResult;
        Killed, Failed: Integer;
      begin
        R := TControlResult.Create;
        R.Name := Name;
        try
          R.Err := KillProcessTree(Pid, Killed, Failed);
        except
          R.Err := ERROR_INVALID_FUNCTION;
        end;
        PostToMain(MainKillDone, R);
      end).Start;
  except
    // Never let an exception cross into the host.
  end;
end;

procedure AskKillTree(APid: Cardinal; const AName: string);
var
  Decl: TJSONObject;
  Kids: TJSONArray;
begin
  GKillPid := APid;
  GKillName := AName;
  Decl := NewDialog(Tr('ui.kill.title', 'End process tree'), 60, 7, Kids);
  try
    AddControl(Kids, 'label', 'msg', Format(Tr('ui.kill.text', 'End %s and every process it started?'), [AName]), 2, 1, 56, 1);
    AddControl(Kids, 'button', 'kill', Tr('ui.kill.ok', 'End tree'), 14, 4, 14, 1, True, False);
    AddControl(Kids, 'button', 'cancel', Tr('ui.kill.cancel', 'Cancel'), 32, 4, 14, 1, False, True);
    if not ShowDeclaration(Decl, @OnKillDialog) then
      Notice(Tr('ui.msg.busy', 'Another dialog is open.'), 1);
  finally
    Decl.Free;
  end;
end;

procedure RunProcessAction(AAction: TItemAction; APid: Cardinal; const AName: string);
var
  Level: Integer;
  Path, Linked: string;
  Rows: TSvcRows;
  R: TSvcRow;
  Names: string;
begin
  case AAction of
    iaPrioIdle..iaPrioHigh:
      begin
        Level := Ord(AAction) - Ord(iaPrioIdle);
        ReportResult(AName, SetProcessPriority(APid, Level));
      end;
    iaSuspend:
      ReportResult(AName, SuspendProcessById(APid, True));
    iaResume:
      ReportResult(AName, SuspendProcessById(APid, False));
    iaKillTree:
      AskKillTree(APid, AName);
    iaCopyPid:
      PutOnClipboard(UIntToStr(APid));
    iaCopyName:
      PutOnClipboard(AName);
    iaCopyPath, iaReveal:
      begin
        Path := ProcessImagePath(APid);
        if Path = '' then
          Notice(Tr('ui.msg.noPath', 'The program file is not available.'), 1)
        else if AAction = iaCopyPath then
          PutOnClipboard(Path)
        else if not PanelGotoUri(ContainingFolderUri(Path)) then
          Notice(Tr('ui.msg.noPath', 'The program file is not available.'), 1);
      end;
    iaGoLinked:
      begin
        Names := '';
        Linked := '';
        if ListServices(Rows) = 0 then
          for R in Rows do
            if R.Pid = APid then
            begin
              if Linked = '' then
                Linked := R.Name;
              if Names <> '' then
                Names := Names + ', ';
              Names := Names + R.Name;
            end;
        if Linked = '' then
          Notice(Tr('ui.msg.noServices', 'No service runs in this process.'), 0)
        else
        begin
          if Names <> Linked then
            Notice(Format(Tr('ui.msg.services', 'Services in this process: %s'), [Names]), 0);
          PanelGotoUri('svc:///' + EncodeSegment(Linked));
        end;
      end;
  end;
end;

procedure RunServiceItemAction(AAction: TItemAction; const AName: string);
var
  Path, Name: string;
  Pid: Cardinal;
begin
  case AAction of
    iaSvcAuto..iaSvcDisabled:
      ReportResult(AName, SetServiceStartType(AName, Ord(AAction) - Ord(iaSvcAuto)));
    iaCopyName:
      PutOnClipboard(AName);
    iaCopyPid:
      begin
        Pid := ServiceProcessId(AName);
        if Pid = 0 then
          Notice(Tr('ui.msg.notRunning', 'The service is not running.'), 1)
        else
          PutOnClipboard(UIntToStr(Pid));
      end;
    iaCopyPath, iaReveal:
      begin
        Path := ServiceBinaryPath(AName);
        if Path = '' then
          Notice(Tr('ui.msg.noPath', 'The program file is not available.'), 1)
        else if AAction = iaCopyPath then
          PutOnClipboard(Path)
        else if not PanelGotoUri(ContainingFolderUri(Path)) then
          Notice(Tr('ui.msg.noPath', 'The program file is not available.'), 1);
      end;
    iaGoLinked:
      begin
        Pid := ServiceProcessId(AName);
        Name := '';
        if Pid <> 0 then
          Name := ProcessRowName(Pid);
        if Name = '' then
          Notice(Tr('ui.msg.notRunning', 'The service is not running.'), 1)
        else
          PanelGotoUri('proc:///' + EncodeSegment(Name));
      end;
  end;
end;
{$ENDIF}

procedure ToggleAutoRefresh;
begin
  GAutoRefresh := not GAutoRefresh;
  if GAutoRefresh then
    SetSettingText('autoRefresh', '1')
  else
    SetSettingText('autoRefresh', '0');
  if GAutoRefresh then
    Notice(Tr('ui.msg.autoOn', 'Process and service lists refresh every 3 seconds.'), 0)
  else
    Notice(Tr('ui.msg.autoOff', 'Automatic refresh is off.'), 0);
end;

procedure RunItemAction(AAction: TItemAction);
{$IFDEF MSWINDOWS}
var
  Kind: TWinSysKind;
  Segs: TArray<string>;
  Pid: Cardinal;
{$ENDIF}
begin
  if AAction = iaAutoRefresh then
  begin
    ToggleAutoRefresh;
    Exit;
  end;
{$IFDEF MSWINDOWS}
  if not ParseWinSysUri(ActiveCursorUri(HostText(GHostApi.PanelInfo)), Kind, Segs) or
     (Length(Segs) <> 1) or not (Kind in [wkProc, wkSvc]) then
  begin
    Notice(Tr('ui.msg.notItem', 'Put the cursor on a process or a service.'), 1);
    Exit;
  end;
  if Kind = wkProc then
  begin
    if not ParseProcessName(Segs[0], Pid) then
      Exit;
    if AAction in [iaSvcAuto..iaSvcDisabled] then
      Notice(Tr('ui.msg.notService', 'Put the cursor on a service in svc:///.'), 1)
    else
      RunProcessAction(AAction, Pid, Segs[0]);
  end
  else if AAction in [iaPrioIdle..iaKillTree] then
    Notice(Tr('ui.msg.notProcess', 'Put the cursor on a process in proc:///.'), 1)
  else
    RunServiceItemAction(AAction, Segs[0]);
{$ELSE}
  Notice(Tr('ui.msg.windowsOnly', 'This command works on Windows only.'), 1);
{$ENDIF}
end;

procedure CmdItem(AUserData: Pointer); cdecl;
begin
  try
    RunItemAction(TItemAction(NativeInt(AUserData)));
  except
    // A failing command must not reach the host.
  end;
end;

procedure MainAutoRefresh(AUserData: Pointer); cdecl;
var
  Uri: string;
begin
  try
    if not GAutoRefresh then
      Exit;
    Uri := LowerCase(ActiveFolderUri(HostText(GHostApi.PanelInfo)));
    if (Copy(Uri, 1, 7) = 'proc://') or (Copy(Uri, 1, 6) = 'svc://') then
      PanelRefreshNow;
  except
    // Never let an exception cross into the host.
  end;
end;

// Asks the main thread for a refresh every few seconds while the option is on.
procedure StartRefreshTimer;
begin
  GRefreshStop := TEvent.Create(nil, True, False, '');
  TThread.CreateAnonymousThread(
    procedure
    begin
      while GRefreshStop.WaitFor(cAutoRefreshMs) = wrTimeout do
        if GAutoRefresh then
          PostToMain(MainAutoRefresh, nil);
    end).Start;
end;

procedure AddItemMenu(const AId, AKey, ADefault: string; AAction: TItemAction; APriority: Int64);
var
  Id, Item, Caption: UTF8String;
begin
  Id := UTF8String(cPluginId);
  Item := UTF8String(AId);
  Caption := UTF8String(Tr(AKey, ADefault));
  GHostApi.RegisterMenuItem(PAnsiChar(Id), 'Plugins', PAnsiChar(Item), PAnsiChar(Caption),
    @CmdItem, Pointer(NativeInt(Ord(AAction))), APriority);
end;

procedure AddItemCommand(const ACommandId: string; AAction: TItemAction);
var
  Id, Command: UTF8String;
begin
  if not Assigned(GHostApi.RegisterCommand) then
    Exit;
  Id := UTF8String(cPluginId);
  Command := UTF8String(ACommandId);
  GHostApi.RegisterCommand(PAnsiChar(Id), PAnsiChar(Command), @CmdItem,
    Pointer(NativeInt(Ord(AAction))));
end;


procedure AddDrive(const AId, AKey, ADefault, AUri: string; APriority: Int64);
var
  Id, Item, Caption, Uri: UTF8String;
begin
  Id := UTF8String(cPluginId);
  Item := UTF8String(AId);
  Caption := UTF8String(Tr(AKey, ADefault));
  Uri := UTF8String(AUri);
  GHostApi.RegisterDriveItem(PAnsiChar(Id), PAnsiChar(Item), PAnsiChar(Caption), PAnsiChar(Uri), APriority);
end;

var
  GCallbacks: TVfsCallbacksCdeclV2;

function FBarJson(const AScheme: string): string;
var
  Root, Root1, Inside: TJSONObject;
  K: string;
begin
  Root := TJSONObject.Create;
  try
    Root1 := TJSONObject.Create;
    // Processes and services are listed in the scheme's root: F3 shows the
    // item, and F8 ends a process. The registry root only lists the hives.
    if AScheme = 'proc' then
      for K in ['F4', 'F5', 'F6', 'F7'] do
        Root1.AddPair(K, '')
    else if AScheme = 'svc' then
      for K in ['F4', 'F5', 'F6', 'F7', 'F8'] do
        Root1.AddPair(K, '')
    else
      for K in ['F3', 'F4', 'F5', 'F6', 'F7', 'F8'] do
        Root1.AddPair(K, '');
    // Nothing in these lists can be moved to the Recycle Bin.
    if AScheme <> 'reg' then
      Root1.AddPair('Ctrl+Alt+F8', '');
    Root.AddPair('root', Root1);
    if AScheme <> 'reg' then
    begin
      // Processes and services are read-only listings except for F8.
      Inside := TJSONObject.Create;
      for K in ['F4', 'F5', 'F6', 'F7'] do
        Inside.AddPair(K, '');
      Root.AddPair('inside', Inside);
    end
    else
    begin
      Inside := TJSONObject.Create;
      Inside.AddPair('F6', '');
      Root.AddPair('inside', Inside);
    end;
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function mtn_plugin_get_abi_version: Int64; cdecl;
begin
  Result := cPluginAbiVersion;
end;

function mtn_plugin_init(AHostApi: PHostApiTable): Int64; cdecl;
var
  S: UTF8String;
  Id: UTF8String;
begin
  Result := -1;
  try
    if (AHostApi = nil) or (AHostApi.AbiVersion < 4) or
       not Assigned(AHostApi.RegisterVfsSchemeV2) then
      Exit;
    SdkAttach(AHostApi, cPluginId);
    GLock := TCriticalSection.Create;
    Id := UTF8String(cPluginId);
    GCallbacks := WinSysVfsCallbacks;
    for S in cSchemes do
    begin
      AHostApi.RegisterVfsSchemeV2(PAnsiChar(Id), PAnsiChar(S), @GCallbacks, nil, 60);
      if Assigned(AHostApi.RegisterPanelPlugin) then
        AHostApi.RegisterPanelPlugin(PAnsiChar(Id), PAnsiChar(S), 60);
      if Assigned(AHostApi.SetPanelFBar) then
        AHostApi.SetPanelFBar(PAnsiChar(Id), PAnsiChar(S), PAnsiChar(UTF8String(FBarJson(string(S)))));
    end;
    if (AHostApi.AbiVersion >= cPanelColumnsAbi) and Assigned(AHostApi.RegisterPanelColumns) then
    begin
      AHostApi.RegisterPanelColumns(PAnsiChar(Id), 'proc', PAnsiChar(UTF8String(cProcColumnsJson)));
      AHostApi.RegisterPanelColumns(PAnsiChar(Id), 'svc', PAnsiChar(UTF8String(cSvcColumnsJson)));
    end;
    if Assigned(AHostApi.RegisterDriveItem) then
    begin
{$IFDEF MSWINDOWS}
      AddDrive('reg', 'ui.drive.reg', 'Registry', 'reg:///', cDrivePriority);
{$ENDIF}
      AddDrive('proc', 'ui.drive.proc', 'Processes', 'proc:///', cDrivePriority + 1);
      AddDrive('svc', 'ui.drive.svc', 'Services', 'svc:///', cDrivePriority + 2);
    end;
    if (AHostApi.AbiVersion >= cRowDecorationsAbi) and Assigned(AHostApi.SetRowDecorations) and
       Assigned(AHostApi.PostToMain) then
      GOnServiceColors := OnServiceColors;
    if Assigned(AHostApi.RegisterMenuItem) and Assigned(AHostApi.PanelInfo) and
       Assigned(AHostApi.PostToMain) then
    begin
      AddMenu('svc_start', 'ui.menu.start', 'Services: start', saStart, 70);
      AddMenu('svc_stop', 'ui.menu.stop', 'Services: stop', saStop, 71);
      AddMenu('svc_restart', 'ui.menu.restart', 'Services: restart', saRestart, 72);
      AddCommand('svc.start', saStart);
      AddCommand('svc.stop', saStop);
      AddCommand('svc.restart', saRestart);
{$IFDEF MSWINDOWS}
      AddMenu('svc_pause', 'ui.menu.pause', 'Services: pause', saPause, 73);
      AddMenu('svc_resume', 'ui.menu.resume', 'Services: resume', saResume, 74);
      AddItemMenu('svc_startAuto', 'ui.menu.startAuto', 'Services: start automatically', iaSvcAuto, 75);
      AddItemMenu('svc_startManual', 'ui.menu.startManual', 'Services: start manually', iaSvcManual, 76);
      AddItemMenu('svc_startDisabled', 'ui.menu.startDisabled', 'Services: disable', iaSvcDisabled, 77);
      AddItemMenu('proc_prioIdle', 'ui.menu.prioIdle', 'Processes: priority - low', iaPrioIdle, 80);
      AddItemMenu('proc_prioBelow', 'ui.menu.prioBelow', 'Processes: priority - below normal', iaPrioBelow, 81);
      AddItemMenu('proc_prioNormal', 'ui.menu.prioNormal', 'Processes: priority - normal', iaPrioNormal, 82);
      AddItemMenu('proc_prioAbove', 'ui.menu.prioAbove', 'Processes: priority - above normal', iaPrioAbove, 83);
      AddItemMenu('proc_prioHigh', 'ui.menu.prioHigh', 'Processes: priority - high', iaPrioHigh, 84);
      AddItemMenu('proc_suspend', 'ui.menu.suspend', 'Processes: suspend', iaSuspend, 85);
      AddItemMenu('proc_resume', 'ui.menu.resumeProc', 'Processes: resume', iaResume, 86);
      AddItemMenu('proc_killTree', 'ui.menu.killTree', 'Processes: end process tree', iaKillTree, 87);
      AddItemMenu('item_copyPid', 'ui.menu.copyPid', 'Processes and services: copy PID', iaCopyPid, 90);
      AddItemMenu('item_copyName', 'ui.menu.copyName', 'Processes and services: copy name', iaCopyName, 91);
      AddItemMenu('item_copyPath', 'ui.menu.copyPath', 'Processes and services: copy file path', iaCopyPath, 92);
      AddItemMenu('item_reveal', 'ui.menu.reveal', 'Processes and services: show file in folder', iaReveal, 93);
      AddItemMenu('item_goLinked', 'ui.menu.goLinked', 'Processes and services: go to the linked service or process', iaGoLinked, 94);
      AddItemMenu('item_autoRefresh', 'ui.menu.autoRefresh', 'Processes and services: auto-refresh', iaAutoRefresh, 95);
      AddItemCommand('item.reveal', iaReveal);
      AddItemCommand('item.goLinked', iaGoLinked);
      AddItemCommand('item.killTree', iaKillTree);
      GAutoRefresh := GetSettingText('autoRefresh') = '1';
      StartRefreshTimer;
{$ENDIF}
    end;
    Result := 0;
  except
    Result := -1;
  end;
end;

procedure mtn_plugin_shutdown; cdecl;
begin
  GOnServiceColors := nil;
  GAutoRefresh := False;
  if Assigned(GRefreshStop) then
    GRefreshStop.SetEvent;
  SdkDetach;
end;

exports
  mtn_plugin_get_abi_version,
  mtn_plugin_init,
  mtn_plugin_shutdown;

begin
end.

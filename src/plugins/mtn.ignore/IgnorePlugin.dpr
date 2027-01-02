library IgnorePlugin;

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.JSON,
  uPluginHostAbi, uPluginSdk, uVfsTypes, uIgnoreRules, uIgnoreCommand;

const
  cId = 'mtn.ignore';
  cAbi = 6;
  cDefaultNames = '.*ignore;exclude.rcj';

type
  TPanels = array[0..1] of string;
  TIgnoreWorker = class(TThread)
  protected
    procedure Execute; override;
  end;

var
  Worker: TIgnoreWorker;
  Wake: TEvent;
  Lock: TCriticalSection;
  Cancel: IJobCancelToken;
  Folders, Pending, Applied, AppliedJson: TPanels;
  NeedPanelInfo, RefreshQueued: Boolean;
  Options: TIgnoreOptions;

procedure SetMarks(const AUri, AJson: string);
begin
  if AUri <> '' then
    GHostApi.SetRowDecorations(cId, PAnsiChar(UTF8String(AUri)), PAnsiChar(UTF8String(AJson)));
end;

procedure ApplyMarks(AData: Pointer); cdecl;
var
  Uris, Json: TPanels;
  I: Integer;
begin
  Lock.Enter;
  try
    Uris := Folders;
    Json := Pending;
  finally
    Lock.Leave;
  end;
  for I := 0 to 1 do
    if (Applied[I] <> Uris[0]) and (Applied[I] <> Uris[1]) then
      SetMarks(Applied[I], '');
  for I := 0 to 1 do
    if (Applied[I] <> Uris[I]) or (AppliedJson[I] <> Json[I]) then
      SetMarks(Uris[I], Json[I]);
  Applied := Uris;
  AppliedJson := Json;
end;

procedure Refresh(ASettingsChanged: Boolean; const AEvent: string = '');
var
  Info: TJSONValue;
  Uris: TPanels;
  Opt: TIgnoreOptions;
  Side, Uri: string;
  Ready: Boolean;
  I: Integer;
begin
  Uris := Folders;
  Info := TJSONObject.ParseJSONValue(HostText(GHostApi.PanelInfo));
  try
    Ready := Assigned(Info) and Info.TryGetValue<string>('left.uri', Uris[0]) and
      Info.TryGetValue<string>('right.uri', Uris[1]) and (Uris[0] <> '') and (Uris[1] <> '');
  finally
    Info.Free;
  end;
  // Session restore can publish panel.dir before the host connects PanelInfo.
  if not Ready and (AEvent <> '') then
  begin
    Info := TJSONObject.ParseJSONValue(AEvent);
    try
      if Assigned(Info) and Info.TryGetValue<string>('side', Side) and
         Info.TryGetValue<string>('uri', Uri) then
      begin
        if Side = 'left' then
          Uris[0] := Uri
        else if Side = 'right' then
          Uris[1] := Uri;
      end;
    finally
      Info.Free;
    end;
  end;
  if not Uris[0].StartsWith('file:', True) then
    Uris[0] := '';
  if (Uris[1] = Uris[0]) or not Uris[1].StartsWith('file:', True) then
    Uris[1] := '';
  if ASettingsChanged then
  begin
    Opt.Names := GetSettingText('names');
    if Opt.Names = '' then
      Opt.Names := cDefaultNames;
    Opt.Parents := GetSettingText('parents') <> '0';
    Opt.Files := GetSettingText('files') <> '0';
    Opt.Folders := GetSettingText('folders') <> '0';
    Opt.Hide := GetSettingText('hide') = '1';
    Opt.DimPercent := ParseDimPercent(GetSettingText('dimPercent'));
  end;
  Lock.Enter;
  try
    NeedPanelInfo := not Ready;
    if Assigned(Cancel) and not ASettingsChanged and
       (Uris[0] = Folders[0]) and (Uris[1] = Folders[1]) then
      Exit;
    if Assigned(Cancel) then
      Cancel.Cancel;
    Cancel := TJobCancelToken.Create;
    if ASettingsChanged then
      Options := Opt;
    for I := 0 to 1 do
      if Folders[I] <> Uris[I] then
        Pending[I] := '';
    Folders := Uris;
  finally
    Lock.Leave;
  end;
  ApplyMarks(nil);
  Wake.SetEvent;
end;

procedure ReadRestoredPanels(AData: Pointer); cdecl;
begin
  Lock.Enter;
  try
    RefreshQueued := False;
    if not NeedPanelInfo then
      Exit;
  finally
    Lock.Leave;
  end;
  Refresh(False);
end;

procedure TIgnoreWorker.Execute;
var
  Token: IJobCancelToken;
  Opt: TIgnoreOptions;
  Uris, Previous, Stamps, Json: TPanels;
  I: Integer;
  Changed, RequestInfo: Boolean;
begin
  while not Terminated do
  begin
    Wake.WaitFor(2000);
    if Terminated then
      Break;
    Lock.Enter;
    try
      Token := Cancel;
      Uris := Folders;
      Opt := Options;
      RequestInfo := NeedPanelInfo and not RefreshQueued;
      if RequestInfo then
        RefreshQueued := True;
    finally
      Lock.Leave;
    end;
    if RequestInfo and not SdkPostToMain(@ReadRestoredPanels) then
    begin
      Lock.Enter;
      try
        RefreshQueued := False;
      finally
        Lock.Leave;
      end;
    end;
    if not Assigned(Token) then
      Continue;
    for I := 0 to 1 do
    begin
      if Uris[I] <> Previous[I] then
      begin
        Stamps[I] := '';
        Json[I] := '';
        Previous[I] := Uris[I];
      end;
      if (Uris[I] <> '') and not Token.IsCancellationRequested then
      try
        IgnoreMarks(FileUriToPath(Uris[I]), Opt, Token, Stamps[I], Json[I]);
      except
        // A folder or a rule file can disappear during the scan.
        Stamps[I] := '';
        Json[I] := '';
      end;
    end;
    Lock.Enter;
    try
      if Token <> Cancel then
        Continue;
      Changed := (Pending[0] <> Json[0]) or (Pending[1] <> Json[1]);
      if Changed then
        Pending := Json;
    finally
      Lock.Leave;
    end;
    if Changed and not SdkPostToMain(@ApplyMarks) then
    begin
      Lock.Enter;
      try
        if Token = Cancel then
          Pending := Default(TPanels);
      finally
        Lock.Leave;
      end;
    end;
  end;
end;

procedure OnFolder(AData: Pointer; ATopic, APayload: PAnsiChar); cdecl;
begin
  try
    Refresh(False, UTF8ToString(APayload));
  except
  end;
end;

procedure OnAnswer(AData: Pointer; AControlId, AValues: PAnsiChar); cdecl;
var
  Values, V: TJSONValue;
  Key: string;
begin
  try
    if UTF8ToString(AControlId) <> 'ok' then
      Exit;
    Values := TJSONObject.ParseJSONValue(UTF8ToString(AValues));
    try
      if not (Values is TJSONObject) then
        Exit;
      for Key in ['parents', 'files', 'folders', 'hide'] do
      begin
        V := Values.FindValue(Key);
        SetSettingText(Key, IntToStr(Ord(Assigned(V) and
          (SameText(V.Value, 'true') or (V.Value = '1')))));
      end;
      V := Values.FindValue('names');
      if Assigned(V) then
        SetSettingText('names', Trim(V.Value));
      V := Values.FindValue('dimPercent');
      if Assigned(V) then
        SetSettingText('dimPercent', IntToStr(ParseDimPercent(V.Value)));
    finally
      Values.Free;
    end;
    Refresh(True);
  except
  end;
end;

procedure OnConfigure(AData: Pointer); cdecl;
var
  Dlg: TJSONObject;
  Kids: TJSONArray;

  procedure AddSample(const AText, ACheck: string; ARow: Integer; APreview: Boolean);
  var
    Sample: TJSONObject;
    Col: Integer;
  begin
    Col := 1 + Ord(APreview) * 32;
    AddItem(Kids, 'colorsample', ACheck + IntToStr(Col), ' ' + AText, Col, ARow, 30);
    Sample := Kids.Items[Kids.Count - 1] as TJSONObject;
    Sample.AddPair('panelState', 'normal');
    if ACheck = 'folders' then
      Sample.AddPair('directory', TJSONBool.Create(True));
    if APreview then
    begin
      Sample.AddPair('dimFrom', 'dimPercent');
      Sample.AddPair('dimWhen', ACheck);
    end;
  end;

  procedure AddSamples(const AText, ACheck: string; ARow: Integer);
  begin
    AddSample(AText, ACheck, ARow, False);
    AddSample(AText, ACheck, ARow, True);
  end;

begin
  try
    Dlg := NewDialog(Tr('ui.title', 'Ignored files'), 66, 19, Kids);
    try
      AddItem(Kids, 'label', '', Tr('ui.names', 'Rule file names and masks, separated by semicolons'), 1, 1, 62);
      AddField(Kids, 'names', Options.Names, 1, 2, 62);
      AddItem(Kids, 'label', '', cDefaultNames, 1, 3, 63);
      AddCheck(Kids, 'parents', Tr('ui.parents', 'Read parent folders'), Options.Parents, 1, 5, 61);
      AddCheck(Kids, 'files', Tr('ui.files', 'Apply to files'), Options.Files, 1, 6, 61);
      AddCheck(Kids, 'folders', Tr('ui.folders', 'Apply to folders'), Options.Folders, 1, 7, 61);
      AddCheck(Kids, 'hide', Tr('ui.hide', 'Hide ignored items instead of dimming'), Options.Hide, 1, 8, 61);
      AddItem(Kids, 'label', '', Tr('ui.dimPercent', 'Dimming, % (0-100)'), 1, 9, 26);
      AddField(Kids, 'dimPercent', IntToStr(Options.DimPercent), 28, 9, 5);
      AddItem(Kids, 'label', '', Tr('ui.original', 'Original color'), 1, 11, 30);
      AddItem(Kids, 'label', '', Tr('ui.preview', 'Dimming preview'), 33, 11, 30);
      AddSamples(Tr('ui.sampleFile', 'Report.log'), 'files', 12);
      AddSamples(Tr('ui.sampleFolder', 'Archive/'), 'folders', 13);
      AddItem(Kids, 'button', 'ok', 'OK', 19, 15, 12, True);
      AddItem(Kids, 'button', 'cancel', Tr('ui.cancel', 'Cancel'), 33, 15, 12, False, True);
      ShowDeclaration(Dlg, @OnAnswer);
    finally
      Dlg.Free;
    end;
  except
  end;
end;

procedure AskWhy(AData: Pointer); cdecl;
begin
  IgnoreCursor(Options, Cancel, False);
end;

procedure EditList(AData: Pointer); cdecl;
begin
  IgnoreCursor(Options, Cancel, True);
end;

function mtn_plugin_get_abi_version: Int64; cdecl;
begin
  Result := cAbi;
end;

function mtn_plugin_init(AHost: PHostApiTable): Int64; cdecl;
begin
  if (AHost = nil) or (AHost.AbiVersion < cAbi) or not Assigned(AHost.PanelInfo) or
     not Assigned(AHost.SetRowDecorations) or not Assigned(AHost.Subscribe) or
     not Assigned(AHost.PostToMain) then
    Exit(-1);
  SdkAttach(AHost, cId);
  Lock := TCriticalSection.Create;
  Wake := TEvent.Create(nil, False, False, '');
  GHostApi.Subscribe(cId, 'panel.dir', @OnFolder, nil);
  if Assigned(GHostApi.RegisterSettings) then
    GHostApi.RegisterSettings(cId, @OnConfigure, nil);
  Refresh(True);
  RegisterIgnoreCommand(@AskWhy, @EditList);
  Worker := TIgnoreWorker.Create(False);
  Result := 0;
end;

procedure mtn_plugin_shutdown; cdecl;
var
  Uri: string;
begin
  if Assigned(Worker) then
  begin
    Worker.Terminate;
    if Assigned(Cancel) then
      Cancel.Cancel;
    Wake.SetEvent;
    Worker.WaitFor;
    FreeAndNil(Worker);
  end;
  for Uri in Applied do
    SetMarks(Uri, '');
  Folders := Default(TPanels);
  Pending := Default(TPanels);
  Applied := Default(TPanels);
  AppliedJson := Default(TPanels);
  RefreshQueued := False;
  SdkDetach;
  ClearIgnoreCommand;
  Cancel := nil;
  FreeAndNil(Wake);
  FreeAndNil(Lock);
end;

exports
  mtn_plugin_get_abi_version,
  mtn_plugin_init,
  mtn_plugin_shutdown;

begin
end.

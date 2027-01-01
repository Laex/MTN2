unit uIgnoreCommand;

interface

uses
  uIgnoreRules, uVfsTypes, uPluginHostAbi;

procedure RegisterIgnoreCommand(const ACallback: THostCommandCallback);
procedure ExplainCursor(const AOptions: TIgnoreOptions; const ACancel: IJobCancelToken);
procedure ClearIgnoreCommand;

implementation

uses
  System.SysUtils, System.Classes, System.JSON, System.SyncObjs,
  uPluginSdk, uSyncIgnore;

const
  cCommand = 'ignore.why';

var
  Cancel: IJobCancelToken;
  Busy: Integer;
  ItemName, EditorUri: string;
  Reason: TIgnoreMatch;
  Failed: Boolean;
  EditorLine: Integer;
  Deadline: UInt64;

function Caption: string;
begin
  Result := Tr('why.title', 'Why is this file ignored?');
end;

procedure MoveToRule(AData: Pointer); cdecl;
var
  Info: TJSONValue;
  Uri: string;
  ViewOnly: Boolean;
begin
  if (EditorUri = '') or (TThread.GetTickCount64 > Deadline) then
    Exit;
  try
    Info := TJSONObject.ParseJSONValue(HostText(GHostApi.DocInfo));
    try
      if Assigned(Info) and Info.TryGetValue<string>('uri', Uri) and
         SameVfsUri(Uri, EditorUri) and Info.TryGetValue<Boolean>('viewOnly', ViewOnly) and
         not ViewOnly then
      begin
        EditorUri := '';
        if GHostApi.DocSetCursor(EditorLine - 1, 0) <> 0 then
          Notice(Tr('why.jumpFailed', 'Cannot move to the rule line.'), 1);
      end;
    finally
      Info.Free;
    end;
  except
    EditorUri := '';
  end;
end;

procedure DocumentOpened(AData: Pointer; ATopic, APayload: PAnsiChar); cdecl;
begin
  // The host can publish doc.opened before it activates the new tab.
  if (EditorUri <> '') and (TThread.GetTickCount64 <= Deadline) then
    SdkPostToMain(@MoveToRule);
end;

procedure OnAnswer(AData: Pointer; AControlId, AValues: PAnsiChar); cdecl;
begin
  try
    if UTF8ToString(AControlId) <> 'open' then
      Exit;
    EditorUri := PathToFileUri(Reason.FileName);
    EditorLine := Reason.Line;
    Deadline := TThread.GetTickCount64 + 15000;
    if not Assigned(GHostApi.OpenDocument) or not Assigned(GHostApi.DocSetCursor) or
       not Assigned(GHostApi.DocInfo) or
       (GHostApi.OpenDocument(PAnsiChar(UTF8String(EditorUri)), 1) <> 0) then
    begin
      EditorUri := '';
      Notice(Tr('why.openFailed', 'Cannot open the rule file.'), 1);
      Exit;
    end;
    // An existing editor tab is ready without a new doc.opened event.
    MoveToRule(nil);
  finally
    TInterlocked.Exchange(Busy, 0);
  end;
end;

procedure ShowReason(AData: Pointer); cdecl;
var
  Dialog: TJSONObject;
  Kids: TJSONArray;
  Shown: Boolean;

  procedure Field(const AId, ALabel, AText: string; ARow: Integer);
  begin
    AddItem(Kids, 'label', '', ALabel, 1, ARow, 16);
    AddField(Kids, AId, AText, 18, ARow, 51);
    (Kids.Items[Kids.Count - 1] as TJSONObject).AddPair('readonly', TJSONBool.Create(True));
  end;

begin
  Shown := False;
  try
    if not Assigned(Cancel) or Cancel.IsCancellationRequested then
      Exit;
    if Failed then
      Notice(Tr('why.failed', 'Cannot check the ignore rules.'), 1)
    else if Reason.FileName = '' then
      Notice(Tr('why.none', 'No ignore rule matches this item.'))
    else
    begin
      Dialog := NewDialog(Caption, 72, 11, Kids);
      try
        Field('item', Tr('why.item', 'Item'), ItemName, 1);
        Field('source', Tr('why.source', 'Rule file'), Reason.FileName, 3);
        Field('line', Tr('why.line', 'Line'), IntToStr(Reason.Line), 4);
        Field('mask', Tr('why.mask', 'Pattern'), Reason.Mask, 5);
        AddItem(Kids, 'button', 'open', Tr('why.open', 'Open in editor'), 14, 7, 26, True);
        AddItem(Kids, 'button', 'cancel', Tr('why.close', 'Close'), 42, 7, 14, False, True);
        Shown := ShowDeclaration(Dialog, @OnAnswer);
      finally
        Dialog.Free;
      end;
    end;
  finally
    if not Shown then
    begin
      Cancel := nil;
      TInterlocked.Exchange(Busy, 0);
    end;
  end;
end;

procedure ExplainCursor(const AOptions: TIgnoreOptions; const ACancel: IJobCancelToken);
var
  Info: TJSONValue;
  Side, Uri, Path, Dir: string;
  IsDir: Boolean;
  Opt: TIgnoreOptions;
  Token: IJobCancelToken;
begin
  if TInterlocked.CompareExchange(Busy, 1, 0) <> 0 then
    Exit;
  try
    Info := TJSONObject.ParseJSONValue(HostText(GHostApi.PanelInfo));
    try
      if not Assigned(Info) or not Info.TryGetValue<string>('active', Side) or
         not Info.TryGetValue<string>(Side + '.cursor', Uri) or not Uri.StartsWith('file:', True) then
      begin
        TInterlocked.Exchange(Busy, 0);
        Notice(Tr('why.local', 'Place the cursor on a local file or folder.'));
        Exit;
      end;
      IsDir := False;
      Info.TryGetValue<Boolean>(Side + '.cursorIsDirectory', IsDir);
    finally
      Info.Free;
    end;
    Path := ExcludeTrailingPathDelimiter(FileUriToPath(Uri));
    Dir := ExtractFileDir(Path);
    ItemName := ExtractFileName(Path);
    Opt := AOptions;
    Token := ACancel;
    Cancel := Token;
    SdkRunWorker(
      procedure
      begin
        Failed := False;
        try
          ExplainIgnore(Dir, ItemName, IsDir, Opt, Token, Reason);
        except
          Failed := True;
        end;
        if not SdkPostToMain(@ShowReason) then
          TInterlocked.Exchange(Busy, 0);
      end);
  except
    TInterlocked.Exchange(Busy, 0);
    Notice(Tr('why.failed', 'Cannot check the ignore rules.'), 1);
  end;
end;

procedure RegisterIgnoreCommand(const ACallback: THostCommandCallback);
var
  Id: UTF8String;
begin
  Id := UTF8String(GPluginId);
  GHostApi.Subscribe(PAnsiChar(Id), 'doc.opened', @DocumentOpened, nil);
  if Assigned(GHostApi.RegisterCommand) then
    GHostApi.RegisterCommand(PAnsiChar(Id), cCommand, ACallback, nil);
  if Assigned(GHostApi.RegisterMenuItem) then
    GHostApi.RegisterMenuItem(PAnsiChar(Id), 'Plugins', cCommand,
      PAnsiChar(UTF8String(Caption)), ACallback, nil, 78);
end;

procedure ClearIgnoreCommand;
begin
  Cancel := nil;
  EditorUri := '';
  Busy := 0;
end;

end.

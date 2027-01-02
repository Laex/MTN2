unit uIgnoreCommand;

interface

uses
  uIgnoreRules, uVfsTypes, uPluginHostAbi;

procedure RegisterIgnoreCommand(const ACallback, AEdit: THostCommandCallback);
procedure IgnoreCursor(const AOptions: TIgnoreOptions; const ACancel: IJobCancelToken; AEdit: Boolean);
procedure ClearIgnoreCommand;

implementation

uses
  System.SysUtils, System.Classes, System.JSON, System.SyncObjs,
  uPluginSdk, uSyncIgnore;

const
  cCommand = 'ignore.why';
  cEdit = 'ignore.edit';

var
  Cancel: IJobCancelToken;
  Busy: Integer;
  ItemName, EditorUri: string;
  Reason: TIgnoreMatch;
  Failed: Boolean;
  EditorLine: Integer;
  Deadline: UInt64;
  RuleFiles, Choices: TArray<string>;
  ItemIsDir: Boolean;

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

function EditCaption: string;
begin
  Result := Tr('edit.title', 'Edit ignore list');
end;

function ListDescription(const AName: string): string;
begin
  if SameText(AName, '.gitignore') then
    Result := Tr('edit.git', 'Git - untracked files and folders')
  else if SameText(AName, 'exclude.rcj') then
    Result := Tr('edit.job', 'Robocopy - /XF files, /XD folders')
  else if SameText(AName, '.ignore') then
    Result := Tr('edit.common', 'General file and folder patterns')
  else if SameText(AName, '.obsidianignore') then
    Result := Tr('edit.notes', 'Obsidian vault exclusions')
  else
    Result := Tr('edit.other', 'Custom patterns and ! exceptions');
end;

procedure OnEdit(AData: Pointer; AControlId, AValues: PAnsiChar); cdecl;
var
  Values: TJSONValue;
  Action, Choice: string;
  I: Integer;
begin
  try
    try
      Action := UTF8ToString(AControlId);
      if (Action <> 'add') and (Action <> 'remove') then
        Exit;
      Values := TJSONObject.ParseJSONValue(UTF8ToString(AValues));
      try
        if Assigned(Values) and Values.TryGetValue<string>('rules', Choice) then
          for I := 0 to High(Choices) do
            if Choices[I] = Choice then
            begin
              if EditIgnoreRule(RuleFiles[I], ItemName, ItemIsDir, Action = 'add') then
              begin
                Notice(Tr('edit.saved', 'Rule file updated') + ' ' + ExtractFileName(RuleFiles[I]));
                Exit;
              end;
              Break;
            end;
      finally
        Values.Free;
      end;
    except
      on E: Exception do
      begin
        Notice(E.Message, 1);
        Exit;
      end;
    end;
    Notice(Tr('edit.failed', 'Cannot update the rule. Check the file format and size.'), 1);
  finally
    RuleFiles := nil;
    Choices := nil;
    TInterlocked.Exchange(Busy, 0);
  end;
end;

function ShowEdit(const ADir: string; AIsDir: Boolean; const AOptions: TIgnoreOptions;
  const ACancel: IJobCancelToken): Boolean;
var
  Dialog, List: TJSONObject;
  Kids, Items: TJSONArray;
  Name: string;
  I: Integer;
begin
  Result := False;
  ItemIsDir := AIsDir;
  RuleFiles := LocalRuleFiles(ADir, AOptions.Names, ACancel);
  if Length(RuleFiles) = 0 then
  begin
    Notice(Tr('edit.empty', 'No matching rule files in this folder.') + ' ' + AOptions.Names);
    Exit;
  end;
  Dialog := NewDialog(EditCaption, 76, 16, Kids);
  try
    AddItem(Kids, 'label', '', Tr('why.item', 'Item'), 1, 1, 12);
    AddField(Kids, 'item', ItemName, 14, 1, 59);
    (Kids.Items[Kids.Count - 1] as TJSONObject).AddPair('readonly', TJSONBool.Create(True));
    AddItem(Kids, 'label', '', Tr('edit.select', 'Choose a rule file in this folder'), 1, 3, 72);
    AddControl(Kids, 'list', 'rules', '', 1, 4, 72, 6);
    List := Kids.Items[Kids.Count - 1] as TJSONObject;
    Items := TJSONArray.Create;
    List.AddPair('items', Items);
    List.AddPair('selected', TJSONNumber.Create(0));
    SetLength(Choices, Length(RuleFiles));
    for I := 0 to High(RuleFiles) do
    begin
      Name := ExtractFileName(RuleFiles[I]);
      Choices[I] := Name + '  -  ' + ListDescription(Name);
      Items.Add(Choices[I]);
    end;
    AddItem(Kids, 'label', '', Tr('edit.hint', 'Remove adds an exception. Robocopy removes a separate entry.'), 1, 10, 72);
    AddItem(Kids, 'button', 'add', Tr('edit.add', 'Ignore'), 3, 12, 21, True);
    AddItem(Kids, 'button', 'remove', Tr('edit.remove', 'Stop ignoring'), 26, 12, 27);
    AddItem(Kids, 'button', 'cancel', Tr('ui.cancel', 'Cancel'), 55, 12, 16, False, True);
    Result := ShowDeclaration(Dialog, @OnEdit);
  finally
    Dialog.Free;
  end;
end;

procedure IgnoreCursor(const AOptions: TIgnoreOptions; const ACancel: IJobCancelToken; AEdit: Boolean);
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
    if AEdit then
    begin
      if not ShowEdit(Dir, IsDir, AOptions, ACancel) then
        TInterlocked.Exchange(Busy, 0);
      Exit;
    end;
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

procedure RegisterIgnoreCommand(const ACallback, AEdit: THostCommandCallback);
var
  Id: UTF8String;
begin
  Id := UTF8String(GPluginId);
  GHostApi.Subscribe(PAnsiChar(Id), 'doc.opened', @DocumentOpened, nil);
  if Assigned(GHostApi.RegisterCommand) then
  begin
    GHostApi.RegisterCommand(PAnsiChar(Id), cCommand, ACallback, nil);
    GHostApi.RegisterCommand(PAnsiChar(Id), cEdit, AEdit, nil);
  end;
  if Assigned(GHostApi.RegisterMenuItem) then
  begin
    GHostApi.RegisterMenuItem(PAnsiChar(Id), 'Plugins', cCommand,
      PAnsiChar(UTF8String(Caption)), ACallback, nil, 78);
    GHostApi.RegisterMenuItem(PAnsiChar(Id), 'Plugins', cEdit,
      PAnsiChar(UTF8String(EditCaption)), AEdit, nil, 79);
  end;
end;

procedure ClearIgnoreCommand;
begin
  Cancel := nil;
  EditorUri := '';
  Busy := 0;
end;

end.

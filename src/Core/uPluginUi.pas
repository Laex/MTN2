unit uPluginUi;

{ Bridge between plugins and the host's windows: a plugin asks the host to
  show a dialog, described as JSON (the same declaration the built-in dialogs
  use, see DIALOG_PLUGIN.md), and gets the control id and the values of the
  dialog back when the user presses a button. The host window that shows the
  dialog registers itself with SetPluginDialogHost; without one (tests,
  tools) nothing is shown and the call reports failure.

  The dialog is modal and one-shot: any command closes it and is reported
  once. A plugin that wants to keep a dialog going shows the next one from
  its callback. A live dialog also reports every change of a field and gets
  back what to update (see PluginShowDialogLive).

  A callback never reaches a plugin that has been unloaded in the meantime:
  UnregisterPlugin invalidates the pending callbacks of that plugin. Main
  thread only. }

interface

uses
  System.SysUtils, System.Generics.Collections,
  uDialogTypes;

type
  /// <summary>Shows ADecl over the active window and later calls AOnCommand
  /// (control id, values JSON). False when no dialog can be shown now (another
  /// dialog is open, not over the panels).</summary>
  TPluginDialogHost = reference to function(const ADecl: TDialogDeclaration;
    const AOnCommand: TProc<string, string>): Boolean;

  /// <summary>Plugin-side answer: control id and values JSON.</summary>
  TPluginDialogCallback = reference to procedure(const AControlId, AValuesJson: string);

  /// <summary>Plugin-side reaction to a changed field: values JSON in, the
  /// updates to show out ('' for none).</summary>
  TPluginDialogChange = reference to function(const AValuesJson: string): string;

  /// <summary>Like TPluginDialogHost, and AOnChange is called with the values
  /// each time a field changes; what it returns is applied to the dialog.</summary>
  TPluginLiveDialogHost = reference to function(const ADecl: TDialogDeclaration;
    const AOnCommand: TProc<string, string>;
    const AOnChange: TFunc<string, string>): Boolean;

/// <summary>Registers (or, with nil, removes) the window that shows dialogs.</summary>
procedure SetPluginDialogHost(const AHost: TPluginDialogHost);

/// <summary>Registers (or, with nil, removes) the window that shows live
/// dialogs; without one a live dialog is shown by the plain host and its
/// changes are not reported.</summary>
procedure SetPluginLiveDialogHost(const AHost: TPluginLiveDialogHost);

/// <summary>Shows a plugin dialog. ADeclJson is either the declaration itself
/// or a standard-dialog request (both start with an opening brace), or the
/// bare name of a file in the plugin's
/// own folder, plugins\&lt;id&gt;\dialogs\&lt;name&gt;.json. False when the JSON is not
/// a valid dialog declaration, the named file is missing, there is no host
/// window, or the host cannot show a dialog now. AOnCommand runs at most once,
/// on the main thread, and not at all after UnregisterPlugin(APluginId).</summary>
function PluginShowDialog(const APluginId, ADeclJson: string;
  const AOnCommand: TPluginDialogCallback): Boolean;

/// <summary>PluginShowDialog for a dialog that follows its fields: AOnChange
/// gets the values after every change and returns JSON of what to show:
/// {"labels": {"id": "text"}, "lists": {"id": {"items": [...], "selected": 0,
/// "accents": [[item, col, len], ...]}}}. Like AOnCommand it is not called
/// once the plugin is unregistered.</summary>
function PluginShowDialogLive(const APluginId, ADeclJson: string;
  const AOnCommand: TPluginDialogCallback;
  const AOnChange: TPluginDialogChange): Boolean;

/// <summary>Registers how a plugin's own help page is found (plugin id -> full
/// path or ''); F1 in that plugin's dialogs opens it.</summary>
procedure SetPluginHelpResolver(const AResolver: TFunc<string, string>);

/// <summary>Drops the pending dialog callbacks of APluginId.</summary>
procedure PluginUiUnregister(const APluginId: string);

implementation

uses
  System.JSON, System.Math, uDialogJson, uDialogResources, uDialogLocaleLayout, uDialogBuilders, uStrings;

const
  cMaxDeclarationChars = 256 * 1024;

var
  GHost: TPluginDialogHost;
  GLiveHost: TPluginLiveDialogHost;
  GHelpResolver: TFunc<string, string>;
  GGeneration: TDictionary<string, Integer>;

function GenerationOf(const APluginId: string): Integer;
begin
  if not GGeneration.TryGetValue(LowerCase(APluginId), Result) then
    Result := 0;
end;

procedure SetPluginDialogHost(const AHost: TPluginDialogHost);
begin
  GHost := AHost;
end;

procedure SetPluginLiveDialogHost(const AHost: TPluginLiveDialogHost);
begin
  GLiveHost := AHost;
end;

procedure SetPluginHelpResolver(const AResolver: TFunc<string, string>);
begin
  GHelpResolver := AResolver;
end;

function TryBuildCheckboxSettings(ARequest: TJSONObject;
  out ADecl: TDialogDeclaration): Boolean;
const
  cMaxOptions = 15;
var
  LayoutJson, Id, Caption, Description: string;
  Options: TJSONArray;
  Option: TJSONObject;
  Checked: TJSONValue;
  Ids: TDictionary<string, Byte>;
  I, ExtraRows: Integer;
  Template: TArray<TDialogControl>;
  TemplateControl, Control, Checkbox: TDialogControl;
  Controls: TList<TDialogControl>;
begin
  Result := False;
  if not (ARequest.Values['options'] is TJSONArray) then
    Exit;
  Options := TJSONArray(ARequest.Values['options']);
  if (Options.Count < 1) or (Options.Count > cMaxOptions) then
    Exit;
  if not TryLoadDialogResourceJson(cResDialogCheckboxSettings, LayoutJson) or
     not TryParseDialogJson(LayoutJson, ADecl) then
    Exit;

  Template := ADecl.Controls;
  Checkbox := Default(TDialogControl);
  for Control in Template do
    if Control.Kind = dckCheckbox then
    begin
      Checkbox := Control;
      Break;
    end;
  if Checkbox.BoxH < 1 then
    Exit;
  Description := ARequest.GetValue<string>('description', '');
  ExtraRows := (Options.Count - 1) * Checkbox.BoxH - Ord(Description = '');

  Ids := TDictionary<string, Byte>.Create;
  Controls := TList<TDialogControl>.Create;
  try
    Ids.Add(cDlgCmdOk, 0);
    Ids.Add(cDlgCmdCancel, 0);
    ADecl.Title := ARequest.GetValue<string>('title',
      TDialog(cResDialogCheckboxSettings, '', ADecl.Title));
    Inc(ADecl.Height, ExtraRows);
    for TemplateControl in Template do
    begin
      Control := TemplateControl;
      case Control.Kind of
        dckLabel:
          begin
            if Description <> '' then
            begin
              Control.Text := Description;
              Control.Id := '';
              Controls.Add(Control);
            end;
          end;
        dckCheckbox:
          for I := 0 to Options.Count - 1 do
          begin
            if not (Options.Items[I] is TJSONObject) then
              Exit;
            Option := TJSONObject(Options.Items[I]);
            if not (Option.Values['id'] is TJSONString) or
               not (Option.Values['text'] is TJSONString) then
              Exit;
            Id := Option.Values['id'].Value;
            Caption := Option.Values['text'].Value;
            Checked := Option.Values['checked'];
            if (Id = '') or (Id <> Trim(Id)) or (Trim(Caption) = '') or
               not (Checked is TJSONBool) or Ids.ContainsKey(LowerCase(Id)) then
              Exit;
            Ids.Add(LowerCase(Id), 0);
            Checkbox.Id := Id;
            Checkbox.Text := Caption;
            Checkbox.Checked := TJSONBool(Checked).AsBoolean;
            Checkbox.Row := Control.Row + I * Control.BoxH - Ord(Description = '');
            Controls.Add(Checkbox);
          end;
        dckButton:
          begin
            Inc(Control.Row, ExtraRows);
            Control.Text := TDialog(cResDialogCheckboxSettings, Control.Id, Control.Text);
            if Control.Id = cDlgCmdOk then
              Control.Text := ARequest.GetValue<string>('okText', Control.Text)
            else if Control.Id = cDlgCmdCancel then
              Control.Text := ARequest.GetValue<string>('cancelText', Control.Text);
            Controls.Add(Control);
          end;
      else
        Controls.Add(Control);
      end;
    end;
    ADecl.Controls := Controls.ToArray;
    Result := True;
  finally
    Controls.Free;
    Ids.Free;
  end;
end;

function TryReadDialogStrings(AValue: TJSONValue; out Lines: TArray<string>): Boolean; forward;

function TryBuildConfirmation(ARequest: TJSONObject;
  out ADecl: TDialogDeclaration): Boolean;
var
  Title, MessageText, Detail: string;
  Details: TArray<string>;
  Lines: TJSONValue;
  I, OkIndex, CancelIndex: Integer;
  Control: TDialogControl;
begin
  Result := False;
  Title := ARequest.GetValue<string>('title', T('dialogs.DIALOG_CONFIRM.$title', 'Confirm'));
  Lines := ARequest.Values['lines'];
  if Lines <> nil then
  begin
    if not TryReadDialogStrings(Lines, Details) or (Length(Details) > 6) then
      Exit;
    ADecl := BuildCompactConfirmationDialog(Title, Details, '', '');
  end
  else
  begin
    MessageText := ARequest.GetValue<string>('message', '');
    if Trim(MessageText) = '' then
      Exit;
    Detail := ARequest.GetValue<string>('detail', '');
    Lines := ARequest.GetValue('details');
    if Lines <> nil then
    begin
      if not TryReadDialogStrings(Lines, Details) then
        Exit;
    end
    else if Detail <> '' then
      Details := [Detail];
    ADecl := BuildExitDialog(Title, MessageText, Details);
  end;
  if ARequest.GetValue<Boolean>('cancelDefault', False) then
  begin
    OkIndex := -1;
    CancelIndex := -1;
    for I := 0 to High(ADecl.Controls) do
      if ADecl.Controls[I].Kind = dckButton then
      begin
        if ADecl.Controls[I].Id = cDlgCmdOk then
          OkIndex := I
        else if ADecl.Controls[I].Id = cDlgCmdCancel then
          CancelIndex := I;
      end;
    if (OkIndex >= 0) and (CancelIndex >= 0) then
    begin
      ADecl.Controls[OkIndex].IsDefault := False;
      ADecl.Controls[CancelIndex].IsDefault := True;
      // Initial focus follows control order. Keep the buttons in their visual positions.
      if OkIndex < CancelIndex then
      begin
        Control := ADecl.Controls[OkIndex];
        ADecl.Controls[OkIndex] := ADecl.Controls[CancelIndex];
        ADecl.Controls[CancelIndex] := Control;
      end;
    end;
  end;
  ADecl.IsWarning := ARequest.GetValue<Boolean>('warning', False);
  DialogSetButtonText(ADecl, cDlgCmdOk, ARequest.GetValue<string>('okText',
    TDialog(cResDialogConfirm, cDlgCmdOk, 'OK')));
  DialogSetButtonText(ADecl, cDlgCmdCancel, ARequest.GetValue<string>('cancelText',
    TDialog(cResDialogConfirm, cDlgCmdCancel, 'Cancel')));
  Result := True;
end;

function TryBuildTextInput(ARequest: TJSONObject;
  out ADecl: TDialogDeclaration): Boolean;
var
  Options: TInputDialogOptions;
  Lines: TArray<string>;
  Layout: string;
begin
  Result := False;
  Options := Default(TInputDialogOptions);
  Layout := ARequest.GetValue<string>('layout', '');
  if Layout = 'compact' then
    Options.Layout := idlCompact
  else if Layout <> '' then
    Exit;
  Options.MinFieldWidth := ARequest.GetValue<Integer>('minFieldWidth', 0);
  if (Options.MinFieldWidth < 0) or (Options.MinFieldWidth > 96) then
    Exit;
  Options.FieldId := ARequest.GetValue<string>('id', '');
  if (Options.FieldId = '') or (Options.FieldId <> Trim(Options.FieldId)) or
     SameText(Options.FieldId, 'prompt') or SameText(Options.FieldId, cDlgCmdOk) or
     SameText(Options.FieldId, cDlgCmdCancel) then
    Exit;
  Lines := ARequest.GetValue<string>('prompt', '').Replace(#13#10, #10).Split([#10]);
  if Length(Lines) > 6 then
    Exit;
  if Length(Lines) = 0 then
    Lines := [''];
  Options.Detail := ARequest.GetValue<string>('detail', '');
  Options.OverrideButtonCaptions := True;
  Options.OkText := ARequest.GetValue<string>('okText', TDialog(cResDialogInput, cDlgCmdOk, 'OK'));
  Options.CancelText := ARequest.GetValue<string>('cancelText',
    TDialog(cResDialogInput, cDlgCmdCancel, 'Cancel'));
  ADecl := BuildInputDialog(ARequest.GetValue<string>('title',
    T('dialogs.DIALOG_INPUT.$title', 'Input')), ARequest.GetValue<string>('value', ''), Lines, Options);
  Result := True;
end;

function TryReadDialogStrings(AValue: TJSONValue; out Lines: TArray<string>): Boolean;
var
  Items: TJSONArray;
  I: Integer;
begin
  Result := False;
  if not (AValue is TJSONArray) then
    Exit;
  Items := TJSONArray(AValue);
  SetLength(Lines, Items.Count);
  for I := 0 to Items.Count - 1 do
  begin
    if not (Items.Items[I] is TJSONString) then
      Exit;
    Lines[I] := Items.Items[I].Value;
  end;
  Result := True;
end;

function TryBuildResultList(ARequest: TJSONObject;
  out ADecl: TDialogDeclaration): Boolean;
var
  Lines: TArray<string>;
  CopyText, SaveText: string;
  ButtonIndex, ButtonCol: Integer;

  procedure AddButton(const AId, AText: string; AClose: Boolean = False);
  begin
    ADecl.Controls[ButtonIndex] := WithControlBox(MakeButton(AId, AText, AClose, AClose),
      ButtonCol, 18, 14, 1);
    Inc(ButtonIndex);
    Inc(ButtonCol, 16);
  end;

begin
  Result := False;
  if not TryReadDialogStrings(ARequest.Values['items'], Lines) then
    Exit;

  ADecl := Default(TDialogDeclaration);
  ADecl.Version := cDialogProtocolV2;
  ADecl.Title := ARequest.GetValue<string>('title', '');
  ADecl.Width := 78;
  ADecl.Height := 22;
  SetLength(ADecl.Controls, 6);
  ADecl.Controls[0] := WithControlBox(MakeLabel(ARequest.GetValue<string>('status', ''),
    'status'), 1, 0, 74, 1);
  ADecl.Controls[1] := WithControlBox(MakeList('lines', Lines), 1, 2, 74, 14);
  ADecl.Controls[2] := WithControlBox(MakeHRule(76), 0, 16, 76, 1);

  CopyText := ARequest.GetValue<string>('copyText', '');
  SaveText := ARequest.GetValue<string>('saveText', '');
  ButtonIndex := 3;
  ButtonCol := 15;
  if CopyText <> '' then
    AddButton('copy', CopyText);
  if SaveText <> '' then
    AddButton('save', SaveText);
  if ButtonIndex = 3 then
    ButtonCol := 31;
  AddButton('close', ARequest.GetValue<string>('closeText', 'Close'), True);
  SetLength(ADecl.Controls, ButtonIndex);
  Result := True;
end;

function TryBuildListChoice(ARequest: TJSONObject;
  out ADecl: TDialogDeclaration): Boolean;
const
  cMaxRows = 12;
var
  Id, Prompt: string;
  Items: TArray<string>;
  Rows, ListRow, ButtonRow: Integer;
begin
  Result := False;
  Id := ARequest.GetValue<string>('id', '');
  if (Id = '') or (Id <> Trim(Id)) or SameText(Id, cDlgCmdOk) or SameText(Id, cDlgCmdCancel) then
    Exit;
  if not TryReadDialogStrings(ARequest.Values['items'], Items) then
    Exit;
  Rows := ARequest.GetValue<Integer>('rows', 0);
  if (Rows < 0) or (Rows > cMaxRows) then
    Exit;
  if Rows = 0 then
    Rows := EnsureRange(Integer(Length(Items)), 1, cMaxRows);
  Prompt := ARequest.GetValue<string>('prompt', '');
  ListRow := 1;
  if Prompt <> '' then
    ListRow := 3;
  ButtonRow := ListRow + Rows + 1;

  ADecl := Default(TDialogDeclaration);
  ADecl.Version := cDialogProtocolV2;
  ADecl.Title := ARequest.GetValue<string>('title', '');
  ADecl.Width := 72;
  ADecl.Height := ButtonRow + 4;
  ADecl.Controls := [
    WithControlBox(MakeList(Id, Items, ARequest.GetValue<Integer>('selected', 0)),
      2, ListRow, 66, Rows),
    WithControlBox(MakeButton(cDlgCmdOk, ARequest.GetValue<string>('okText',
      TDialog(cResDialogConfirm, cDlgCmdOk, 'OK')), True), 20, ButtonRow, 14, 1),
    WithControlBox(MakeButton(cDlgCmdCancel, ARequest.GetValue<string>('cancelText',
      TDialog(cResDialogConfirm, cDlgCmdCancel, 'Cancel')), False, True), 37, ButtonRow, 12, 1)];
  if Prompt <> '' then
  begin
    SetLength(ADecl.Controls, 4);
    ADecl.Controls[3] := WithControlBox(MakeLabel(Prompt), 2, 1, 66, 1);
  end;
  Result := True;
end;

function TryBuildDropDownChoice(ARequest: TJSONObject;
  out ADecl: TDialogDeclaration): Boolean;
var
  Id: string;
  Items: TArray<string>;
begin
  Result := False;
  Id := ARequest.GetValue<string>('id', '');
  if (Id = '') or (Id <> Trim(Id)) or SameText(Id, cDlgCmdOk) or SameText(Id, cDlgCmdCancel) then
    Exit;
  if not TryReadDialogStrings(ARequest.Values['items'], Items) or (Length(Items) = 0) then
    Exit;
  ADecl := BuildDropDownChoiceDialog(dclInline, ARequest.GetValue<string>('title', ''),
    ARequest.GetValue<string>('prompt', ''), Id, Items, ARequest.GetValue<Integer>('selected', 0),
    ARequest.GetValue<string>('okText', TDialog(cResDialogConfirm, cDlgCmdOk, 'OK')),
    ARequest.GetValue<string>('cancelText', TDialog(cResDialogConfirm, cDlgCmdCancel, 'Cancel')), '');
  Result := True;
end;

function TryBuildPluginMessage(ARequest: TJSONObject; out ADecl: TDialogDeclaration): Boolean;
var
  Title, OkText: string;
  Lines: TArray<string>;
  Width, TextWidth: Integer;
begin
  Title := ARequest.GetValue<string>('title', '');
  OkText := ARequest.GetValue<string>('okText', '');
  if ARequest.Values['lines'] = nil then
  begin
    ADecl := BuildUpdateMessageDialog(ARequest.GetValue<string>('message', ''),
      ARequest.GetValue<string>('detail', ''), OkText, False);
    DialogSetTitle(ADecl, Title);
    Exit(True);
  end;
  Result := False;
  if not TryReadDialogStrings(ARequest.Values['lines'], Lines) or
     (Length(Lines) < 1) or (Length(Lines) > 6) then
    Exit;
  Width := ARequest.GetValue<Integer>('width', 46);
  if (Width < 24) or (Width > 78) then
    Exit;
  TextWidth := ARequest.GetValue<Integer>('textWidth', Width - 6);
  if (TextWidth < 1) or (TextWidth > Width - 5) then
    Exit;
  if OkText = '' then
    OkText := TDialog(cResDialogUpdateMsg, cDlgCmdOk, 'OK');
  ADecl := BuildCompactMessageDialog(Title, Lines, Width, TextWidth, OkText);
  Result := True;
end;

function BuildSecretInput(ARequest: TJSONObject): TDialogDeclaration;
var
  Options: TInputDialogOptions;
begin
  Options := Default(TInputDialogOptions);
  Options.Layout := idlSecret;
  Options.SaveSecretText := ARequest.GetValue<string>('saveText', '');
  Options.OverrideButtonCaptions := True;
  Options.OkText := ARequest.GetValue<string>('okText',
    TDialog(cResDialogInput, cDlgCmdOk, 'OK'));
  Options.CancelText := ARequest.GetValue<string>('cancelText',
    TDialog(cResDialogInput, cDlgCmdCancel, 'Cancel'));
  Result := BuildInputDialog(ARequest.GetValue<string>('title', ''), '',
    [ARequest.GetValue<string>('prompt', '')], Options);
end;

function BuildHotkeyInput(ARequest: TJSONObject): TDialogDeclaration;
var
  Options: TInputDialogOptions;
begin
  Options := Default(TInputDialogOptions);
  Options.Layout := idlHotkey;
  Options.Status := ARequest.GetValue<string>('hint', '');
  Options.OverrideButtonCaptions := True;
  Options.OkText := ARequest.GetValue<string>('okText',
    TDialog(cResDialogInput, cDlgCmdOk, 'OK'));
  Options.CancelText := ARequest.GetValue<string>('cancelText',
    TDialog(cResDialogInput, cDlgCmdCancel, 'Cancel'));
  Result := BuildInputDialog(ARequest.GetValue<string>('title', ''),
    ARequest.GetValue<string>('value', ''), [ARequest.GetValue<string>('prompt', '')], Options);
end;

function TryBuildTrustConfirmation(ARequest: TJSONObject; AWithFingerprint: Boolean;
  out ADecl: TDialogDeclaration): Boolean;
var
  Details: TArray<string>;
  Fingerprint, FingerprintLabel: string;
begin
  Result := False;
  if not TryReadDialogStrings(ARequest.Values['details'], Details) then
    Exit;
  if AWithFingerprint then
  begin
    Fingerprint := ARequest.GetValue<string>('fingerprint', '');
    if (Trim(Fingerprint) = '') or (Length(Details) < 1) or (Length(Details) > 2) then
      Exit;
    FingerprintLabel := ARequest.GetValue<string>('fingerprintLabel', '');
  end
  else if Length(Details) <> 2 then
    Exit;

  ADecl := BuildTrustDialog(ARequest.GetValue<string>('title', ''),
    ARequest.GetValue<string>('message', ''), Details,
    ARequest.GetValue<string>('trustText', 'Trust'),
    ARequest.GetValue<string>('cancelText', TDialog(cResDialogConfirm, cDlgCmdCancel, 'Cancel')),
    FingerprintLabel, Fingerprint);
  Result := True;
end;

function TryBuildInputForm(ARequest: TJSONObject;
  out ADecl: TDialogDeclaration): Boolean;
var
  Fields: TJSONArray;
  Field: TJSONObject;
  Input: TDialogControl;
  Id, PreviousId: string;
  I, ControlIndex, ButtonRow: Integer;
begin
  Result := False;
  if not (ARequest.Values['fields'] is TJSONArray) then
    Exit;
  Fields := TJSONArray(ARequest.Values['fields']);
  if (Fields.Count < 1) or (Fields.Count > 2) then
    Exit;

  ADecl := Default(TDialogDeclaration);
  ADecl.Version := cDialogProtocolV2;
  ADecl.Title := ARequest.GetValue<string>('title', '');
  ADecl.Width := 70;
  ButtonRow := 3 * Fields.Count + 3;
  ADecl.Height := ButtonRow + 4;
  SetLength(ADecl.Controls, 2 * Fields.Count + 4);
  PreviousId := '';
  for I := 0 to Fields.Count - 1 do
  begin
    if not (Fields.Items[I] is TJSONObject) then
      Exit;
    Field := TJSONObject(Fields.Items[I]);
    Id := Field.GetValue<string>('id', '');
    if (Id = '') or (Id <> Trim(Id)) or SameText(Id, PreviousId) or SameText(Id, 'status') or
       SameText(Id, cDlgCmdOk) or SameText(Id, cDlgCmdCancel) then
      Exit;
    PreviousId := Id;
    Input := MakeInput(Id, Field.GetValue<string>('value', ''));
    Input.History := Field.GetValue<string>('history', '');
    ADecl.Controls[2 * I] :=
      WithControlBox(MakeLabel(Field.GetValue<string>('prompt', '')), 1, 3 * I, 66, 1);
    ADecl.Controls[2 * I + 1] := WithControlBox(Input, 1, 3 * I + 1, 66, 1);
  end;
  ControlIndex := 2 * Fields.Count;
  ADecl.Controls[ControlIndex] := WithControlBox(
    MakeLabel(ARequest.GetValue<string>('status', ''), 'status'), 1, ButtonRow - 2, 66, 1);
  ADecl.Controls[ControlIndex + 1] := WithControlBox(MakeHRule(68), 0, ButtonRow - 1, 68, 1);
  ADecl.Controls[ControlIndex + 2] := WithControlBox(MakeButton(cDlgCmdOk,
    ARequest.GetValue<string>('okText', TDialog(cResDialogInput, cDlgCmdOk, 'OK')), True),
    19, ButtonRow, 14, 1);
  ADecl.Controls[ControlIndex + 3] := WithControlBox(MakeButton(cDlgCmdCancel,
    ARequest.GetValue<string>('cancelText', TDialog(cResDialogInput, cDlgCmdCancel, 'Cancel')),
    False, True), 35, ButtonRow, 14, 1);
  Result := True;
end;

function TryBuildPluginDialog(const AJson: string; out ADecl: TDialogDeclaration): Boolean;
var
  Root: TJSONValue;
  Obj: TJSONObject;
begin
  Result := False;
  Root := TJSONObject.ParseJSONValue(AJson);
  try
    if not (Root is TJSONObject) then
      Exit;
    Obj := TJSONObject(Root);
    if Obj.GetValue<string>('type', '') <> 'standard-dialog' then
      Exit(TryParseDialogObject(Obj, ADecl));
    if Obj.GetValue<string>('kind', '') = 'checkbox-settings' then
      Result := TryBuildCheckboxSettings(Obj, ADecl)
    else if Obj.GetValue<string>('kind', '') = 'confirmation' then
      Result := TryBuildConfirmation(Obj, ADecl)
    else if Obj.GetValue<string>('kind', '') = 'text-input' then
      Result := TryBuildTextInput(Obj, ADecl)
    else if Obj.GetValue<string>('kind', '') = 'result-list' then
      Result := TryBuildResultList(Obj, ADecl)
    else if Obj.GetValue<string>('kind', '') = 'list-choice' then
      Result := TryBuildListChoice(Obj, ADecl)
    else if Obj.GetValue<string>('kind', '') = 'dropdown-choice' then
      Result := TryBuildDropDownChoice(Obj, ADecl)
    else if Obj.GetValue<string>('kind', '') = 'message' then
      Result := TryBuildPluginMessage(Obj, ADecl)
    else if Obj.GetValue<string>('kind', '') = 'secret-input' then
    begin
      ADecl := BuildSecretInput(Obj);
      Result := True;
    end
    else if Obj.GetValue<string>('kind', '') = 'hotkey-input' then
    begin
      ADecl := BuildHotkeyInput(Obj);
      Result := True;
    end
    else if Obj.GetValue<string>('kind', '') = 'fingerprint-confirmation' then
      Result := TryBuildTrustConfirmation(Obj, True, ADecl)
    else if Obj.GetValue<string>('kind', '') = 'certificate-confirmation' then
      Result := TryBuildTrustConfirmation(Obj, False, ADecl)
    else if Obj.GetValue<string>('kind', '') = 'input-form' then
      Result := TryBuildInputForm(Obj, ADecl);
  finally
    Root.Free;
  end;
end;

function ShowPluginDialog(const APluginId, ADeclJson: string;
  const AOnCommand: TPluginDialogCallback;
  const AOnChange: TPluginDialogChange): Boolean;
var
  Decl: TDialogDeclaration;
  Gen: Integer;
  Id, Json: string;
  Answered: Boolean;
  OnCommand: TProc<string, string>;
  OnChange: TFunc<string, string>;
begin
  Result := False;
  Id := Trim(APluginId);
  if (Id = '') or not Assigned(AOnCommand) then
    Exit;
  if Assigned(AOnChange) then
  begin
    if not Assigned(GLiveHost) and not Assigned(GHost) then
      Exit;
  end
  else if not Assigned(GHost) then
    Exit;
  if (ADeclJson = '') or (Length(ADeclJson) > cMaxDeclarationChars) then
    Exit;
  Json := ADeclJson;
  if not TrimLeft(Json).StartsWith('{') then
    if not TryLoadPluginDialogJson(Id, Trim(Json), Json) then
      Exit;
  if not TryBuildPluginDialog(Json, Decl) then
    Exit;
  // Widen the dialog and realign columns to the captions the plugin supplied
  // (protocol 2 only; other declarations are shown as authored).
  FitDialogToTranslatedText(Decl);
  if Assigned(GHelpResolver) then
    Decl.HelpTopic := GHelpResolver(Id);
  Gen := GenerationOf(Id);
  Answered := False;
  OnCommand :=
    procedure(AControlId, AValuesJson: string)
    begin
      if Answered or (GenerationOf(Id) <> Gen) then
        Exit;
      Answered := True;
      try
        AOnCommand(AControlId, AValuesJson);
      except
        // A faulty plugin callback must not break the host's dialog flow.
      end;
    end;
  if Assigned(AOnChange) and Assigned(GLiveHost) then
  begin
    OnChange :=
      function(AValuesJson: string): string
      begin
        Result := '';
        if Answered or (GenerationOf(Id) <> Gen) then
          Exit;
        try
          Result := AOnChange(AValuesJson);
        except
          Result := '';
        end;
      end;
    Result := GLiveHost(Decl, OnCommand, OnChange);
  end
  else
    Result := GHost(Decl, OnCommand);
end;

function PluginShowDialog(const APluginId, ADeclJson: string;
  const AOnCommand: TPluginDialogCallback): Boolean;
begin
  Result := ShowPluginDialog(APluginId, ADeclJson, AOnCommand, nil);
end;

function PluginShowDialogLive(const APluginId, ADeclJson: string;
  const AOnCommand: TPluginDialogCallback;
  const AOnChange: TPluginDialogChange): Boolean;
begin
  Result := ShowPluginDialog(APluginId, ADeclJson, AOnCommand, AOnChange);
end;

procedure PluginUiUnregister(const APluginId: string);
var
  Key: string;
begin
  Key := LowerCase(Trim(APluginId));
  if Key = '' then
    Exit;
  GGeneration.AddOrSetValue(Key, GenerationOf(Key) + 1);
end;

initialization
  GGeneration := TDictionary<string, Integer>.Create;

finalization
  GHost := nil;
  GLiveHost := nil;
  GHelpResolver := nil;
  FreeAndNil(GGeneration);

end.

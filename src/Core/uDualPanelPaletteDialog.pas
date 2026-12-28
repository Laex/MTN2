unit uDualPanelPaletteDialog;

{ Command palette (Shift+F9): a pick list of the top menu commands that can
  run now. Typing narrows the list, Enter runs the selected command. }

interface

uses
  System.SysUtils, System.Classes, System.UITypes,
  uDialogHost, uDialogTypes, uDialogBuilders, uDualPanelUiTypes, uTopMenuBar, uCommandPalette, uHelpContext,
  uDualPanelHistoryDialogs, uKeymap, uSettingsPages;

type
  TPaletteMenuGetter = reference to function: TTopMenuController;
  /// <summary>Ctrl+K on a command: opens the key list on the command's action,
  /// or the key editor of a plugin command (APluginCommand, with AAction
  /// kaNone). Called with both empty for a command that has no key to assign;
  /// False when nothing was opened.</summary>
  TPaletteAssignKey = reference to function(AAction: TKeymapAction;
    const APluginCommand: string): Boolean;
  /// <summary>Runs a panel action that has no menu item, as its key would.</summary>
  TPaletteRunAction = reference to procedure(AAction: TKeymapAction);
  /// <summary>The fields of the settings window, listed in the palette.</summary>
  TPaletteSettingFields = reference to function: TArray<TSettingField>;
  /// <summary>Opens the settings window on the field AFieldId.</summary>
  TPaletteOpenSetting = reference to procedure(const AFieldId: string);
  /// <summary>Opens the address of a Change Drive entry in the active panel.</summary>
  TPaletteOpenDrive = reference to procedure(const AUri: string);

  TCommandPaletteDialogController = class
  private
    FDialog: TDialogHost;
    FOnCommand: TDialogCommandEvent;
    FOnSetKind: THistoryDialogKindSetter;
    FOnNotify: TProc;
    FOnCanStart: THistoryDialogCanStart;
    FOnPrepareUi: THistoryDialogPrepareUi;
    FGetMenu: TPaletteMenuGetter;
    FOnAssignKey: TPaletteAssignKey;
    FHasFullscreen: Boolean;
    FOnRunAction: TPaletteRunAction;
    FOnSettingFields: TPaletteSettingFields;
    FOnOpenSetting: TPaletteOpenSetting;
    FOnOpenDrive: TPaletteOpenDrive;
    FAll: TArray<TPaletteEntry>;
    /// <summary>The search text and the command the palette had when it was
    /// left for the key list; Resume restores them.</summary>
    FResumeQuery: string;
    FResumeKey: string;
    FShown: TArray<Integer>; // indexes into FAll, in list order
    FQuery: string;
    procedure RefreshList(const ASelectKey: string = '');
    procedure UpdateContext;
    procedure AssignKeyToSelected;
    procedure Start(const AQuery, ASelectKey: string);
  public
    constructor Create(ADialog: TDialogHost; const AOnCommand: TDialogCommandEvent;
      const AOnSetKind: THistoryDialogKindSetter; const AOnNotify: TProc;
      const AOnCanStart: THistoryDialogCanStart;
      const AOnPrepareUi: THistoryDialogPrepareUi;
      const AGetMenu: TPaletteMenuGetter);
    procedure OpenList;
    /// <summary>Opens the palette again as it was left for the key list: the
    /// same search text, the same command selected, and the shortcut column
    /// read afresh.</summary>
    procedure Resume;
    /// <summary>Typing and Backspace edit the search text; the other keys
    /// are left to the list.</summary>
    function HandleFilterInput(var AKey: Word; AShift: TShiftState;
      var AKeyChar: Char): Boolean;
    function DispatchCommand(const AControlId: string): Boolean;
    /// <summary>The rows that are listed now (for tests).</summary>
    function RowCount: Integer;
    /// <summary>Help topic of the selected command ('' when nothing is selected).</summary>
    function SelectedHelpTopic: string;
    property HasFullscreen: Boolean read FHasFullscreen write FHasFullscreen;
    property OnAssignKey: TPaletteAssignKey read FOnAssignKey write FOnAssignKey;
    /// <summary>Without it the palette lists menu commands only.</summary>
    property OnRunAction: TPaletteRunAction read FOnRunAction write FOnRunAction;
    /// <summary>With both set, the settings are listed and open on their field.</summary>
    property OnSettingFields: TPaletteSettingFields read FOnSettingFields
      write FOnSettingFields;
    property OnOpenSetting: TPaletteOpenSetting read FOnOpenSetting write FOnOpenSetting;
    /// <summary>With it set, the numbered items of the Change Drive list are listed.</summary>
    property OnOpenDrive: TPaletteOpenDrive read FOnOpenDrive write FOnOpenDrive;
  end;

implementation

uses
  System.Math, uStrings, uKeyChord, uDualPanelKeymapDialog, uCommandRegistry;

const
  cRowWidth = 76;

constructor TCommandPaletteDialogController.Create(ADialog: TDialogHost;
  const AOnCommand: TDialogCommandEvent; const AOnSetKind: THistoryDialogKindSetter;
  const AOnNotify: TProc; const AOnCanStart: THistoryDialogCanStart;
  const AOnPrepareUi: THistoryDialogPrepareUi; const AGetMenu: TPaletteMenuGetter);
begin
  inherited Create;
  FDialog := ADialog;
  FOnCommand := AOnCommand;
  FOnSetKind := AOnSetKind;
  FOnNotify := AOnNotify;
  FOnCanStart := AOnCanStart;
  FOnPrepareUi := AOnPrepareUi;
  FGetMenu := AGetMenu;
end;

procedure TCommandPaletteDialogController.OpenList;
begin
  Start('', '');
end;

procedure TCommandPaletteDialogController.Resume;
begin
  Start(FResumeQuery, FResumeKey);
end;

procedure TCommandPaletteDialogController.Start(const AQuery, ASelectKey: string);
var
  Menu: TTopMenuController;
begin
  if Assigned(FOnCanStart) and not FOnCanStart() then
    Exit;
  Menu := nil;
  if Assigned(FGetMenu) then
    Menu := FGetMenu();
  if Menu = nil then
    Exit;
  if Assigned(FOnPrepareUi) then
    FOnPrepareUi();
  FAll := BuildPaletteEntries(Menu);
  if Assigned(FOnRunAction) then
    AppendKeymapOnlyEntries(Menu, KeymapActionCaption, FAll, FHasFullscreen);
  if Assigned(FOnOpenDrive) then
    AppendDriveEntries(FAll);
  if Assigned(FOnSettingFields) and Assigned(FOnOpenSetting) then
    AppendSettingEntries(FOnSettingFields(), FAll);
  FQuery := AQuery;
  // The line under the list follows the selected item, keyboard or mouse.
  FDialog.OnListSelected :=
    procedure(const AControlId: string)
    begin
      if AControlId = 'commands' then
        UpdateContext;
    end;
  if Assigned(FOnSetKind) then
    FOnSetKind(hdkCommandPalette);
  RefreshList(ASelectKey);
end;

procedure TCommandPaletteDialogController.RefreshList(const ASelectKey: string);
var
  Rows: TArray<string>;
  Dimmed: TArray<Boolean>;
  Decl: TDialogDeclaration;
  I, Sel: Integer;
begin
  FShown := PaletteRank(FAll, FQuery);
  Sel := 0;
  for I := 0 to High(FShown) do
    if (ASelectKey <> '') and (FAll[FShown[I]].Key = ASelectKey) then
    begin
      Sel := I;
      Break;
    end;
  SetLength(Rows, Length(FShown));
  SetLength(Dimmed, Length(FShown));
  for I := 0 to High(FShown) do
  begin
    Rows[I] := PaletteRowText(FAll[FShown[I]], cRowWidth);
    Dimmed[I] := FAll[FShown[I]].Unavailable;
  end;
  Decl := BuildCommandPaletteDialog(Rows, Sel, FQuery, Dimmed);
  FDialog.Open(Decl, FOnCommand);
  FDialog.FocusControlById('commands');
  UpdateContext;
  if Assigned(FOnNotify) then
    FOnNotify();
end;

procedure TCommandPaletteDialogController.UpdateContext;
var
  Idx: Integer;
begin
  Idx := FDialog.GetListSelectedIndex('commands');
  if (Idx < 0) or (Idx > High(FShown)) then
    FDialog.SetLabelText('context', '')
  else
    FDialog.SetLabelText('context', PaletteContextText(FAll, FShown[Idx]));
end;

function TCommandPaletteDialogController.HandleFilterInput(var AKey: Word;
  AShift: TShiftState; var AKeyChar: Char): Boolean;
var
  Chord: TKeyChord;
begin
  Result := False;
  Chord := TKeyChord.Make(AKey, AKeyChar, AShift);
  if Chord.MatchesLetter('K', [ssCtrl]) then
  begin
    AKey := 0;
    AKeyChar := #0;
    AssignKeyToSelected;
    Exit(True);
  end;
  if Chord.IsPrintable and Chord.HasMods([], [ssShift]) then
  begin
    FQuery := FQuery + AKeyChar;
    RefreshList;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
  if AKey = vkBack then
  begin
    if FQuery <> '' then
    begin
      Delete(FQuery, Length(FQuery), 1);
      RefreshList;
    end;
    AKey := 0;
    AKeyChar := #0;
    Exit(True);
  end;
end;

// The palette closes first: the key list opens only when no other dialog is up.
procedure TCommandPaletteDialogController.AssignKeyToSelected;
var
  Idx: Integer;
  Action: TKeymapAction;
  PluginCommand: string;
begin
  if not Assigned(FOnAssignKey) then
    Exit;
  Idx := FDialog.GetListSelectedIndex('commands');
  if (Idx < 0) or (Idx > High(FShown)) then
    Exit;
  Action := FAll[FShown[Idx]].Action;
  PluginCommand := '';
  if (Action = kaNone) and not FAll[FShown[Idx]].Item.IsPluginItem then
    Action := TopMenuKeymapAction(FAll[FShown[Idx]].Item.Action)
  else if (Action = kaNone) and
          CommandRegistry.HasCommand(FAll[FShown[Idx]].Item.PluginItemId) then
    PluginCommand := FAll[FShown[Idx]].Item.PluginItemId;
  if (Action = kaNone) and (PluginCommand = '') then
  begin
    FOnAssignKey(kaNone, '');
    Exit;
  end;
  FResumeQuery := FQuery;
  FResumeKey := FAll[FShown[Idx]].Key;
  FDialog.OnListSelected := nil;
  FDialog.Close;
  SetLength(FShown, 0);
  SetLength(FAll, 0);
  FQuery := '';
  FOnAssignKey(Action, PluginCommand);
end;

function TCommandPaletteDialogController.RowCount: Integer;
begin
  Result := Length(FShown);
end;

function TCommandPaletteDialogController.SelectedHelpTopic: string;
var
  Idx: Integer;
begin
  Result := '';
  Idx := FDialog.GetListSelectedIndex('commands');
  if (Idx >= 0) and (Idx <= High(FShown)) then
    Result := HelpTopicForMenuAction(FAll[FShown[Idx]].Key);
end;

function TCommandPaletteDialogController.DispatchCommand(
  const AControlId: string): Boolean;
var
  Idx: Integer;
  Accepted: Boolean;
  Entry: TPaletteEntry;
  Menu: TTopMenuController;
begin
  Result := True;
  Idx := FDialog.GetListSelectedIndex('commands');
  Accepted := DialogCmdIsListAccept(AControlId, 'commands');
  // A grey command stays listed and the palette stays open: the line under
  // the list already says it cannot run now.
  if Accepted and (Idx >= 0) and (Idx <= High(FShown)) and
     FAll[FShown[Idx]].Unavailable then
    Exit;
  FDialog.OnListSelected := nil;
  FDialog.Close;
  Accepted := Accepted and (Idx >= 0) and (Idx <= High(FShown));
  if Accepted then
    Entry := FAll[FShown[Idx]];
  SetLength(FShown, 0);
  SetLength(FAll, 0);
  FQuery := '';
  if not Accepted then
    Exit;
  if Entry.SettingId <> '' then
  begin
    if Assigned(FOnOpenSetting) then
    begin
      PaletteNoteRun(Entry.Key);
      FOnOpenSetting(Entry.SettingId);
    end;
    Exit;
  end;
  if Entry.DriveUri <> '' then
  begin
    if Assigned(FOnOpenDrive) then
    begin
      PaletteNoteRun(Entry.Key);
      FOnOpenDrive(Entry.DriveUri);
    end;
    Exit;
  end;
  if Entry.Action <> kaNone then
  begin
    if Assigned(FOnRunAction) then
    begin
      PaletteNoteRun(Entry.Key);
      FOnRunAction(Entry.Action);
    end;
    Exit;
  end;
  Menu := nil;
  if Assigned(FGetMenu) then
    Menu := FGetMenu();
  if (Menu <> nil) and Menu.RunItem(Entry.Item) then
    PaletteNoteRun(Entry.Key);
end;

end.

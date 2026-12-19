unit uCommandPalette;

{ Search over the commands of the top menu. The entries are the live menu
  (built-in items and plugin items alike) and the plugin commands that have no
  menu item; the search text is matched against
  the caption, the category title and the aliases that the string tables give
  to an item as 'menu.alias.<action name>' (comma separated words in any
  language, so a command is found by the name another program or another
  language gives it). A word of the query may hold ? (one character) and *
  (any run of characters). A menu command that cannot run now is kept, marked
  Unavailable: it is listed grey after the others, and only for a query, so
  the empty palette stays a list of what can run. }

interface

uses
  System.SysUtils, System.Generics.Collections, uTopMenuBar, uKeymap, uSettingsPages;

type
  TPaletteEntry = record
    Title: string;
    Category: string;
    Shortcut: string;
    Aliases: string;
    /// <summary>What the command does, from 'menu.hint.<key>' of the string
    /// table; empty when the table has none.</summary>
    Description: string;
    /// <summary>Stable id of the command, the same in every locale; the list
    /// of recent commands is keyed by it.</summary>
    Key: string;
    Item: TSubmenuItem;
    /// <summary>The panel action of a command that has no menu item (its keys
    /// are the only way to it); kaNone for a menu command.</summary>
    Action: TKeymapAction;
    /// <summary>Id of the field of the settings window a settings entry opens; empty
    /// for a command.</summary>
    SettingId: string;
    /// <summary>The address a Change Drive entry opens; empty for the others.</summary>
    DriveUri: string;
    /// <summary>A menu command that the menu shows grey now; Enter does not
    /// run it.</summary>
    Unavailable: Boolean;
  end;

  /// <summary>The caption of a keymap action in the current language.</summary>
  TPaletteActionCaption = reference to function(AAction: TKeymapAction): string;

const
  cPaletteRecentMax = 8;

/// <summary>Adds the bound panel and global actions that no menu item runs
/// (Ctrl+Enter, Alt+Shift+Enter, previous tab, ...) after the menu commands, so the palette lists the
/// keys the menu never mentions and shows their shortcuts.</summary>
procedure AppendKeymapOnlyEntries(AMenu: TTopMenuController;
  const ACaption: TPaletteActionCaption; var AEntries: TArray<TPaletteEntry>);

/// <summary>Adds one entry per field of the settings window after the commands, so
/// the palette finds a setting by its caption, its section or its description.</summary>
procedure AppendSettingEntries(const AFields: TArray<TSettingField>;
  var AEntries: TArray<TPaletteEntry>);

/// <summary>Adds the numbered items of the Change Drive list (built-in ones and
/// those of plugins), found by caption or by the scheme of their address.</summary>
procedure AppendDriveEntries(var AEntries: TArray<TPaletteEntry>);

/// <summary>The commands of AMenu, in menu order; those that cannot run now are
/// marked Unavailable. Their search
/// words come from menu.json, from the locale file and from the user's
/// aliases.json (AUserAliasesPath, the config folder's file when blank).</summary>
function BuildPaletteEntries(AMenu: TTopMenuController;
  const AUserAliasesPath: string = ''): TArray<TPaletteEntry>;

/// <summary>Quality of the match of AQuery with the entry, lower is better;
/// -1 when it does not match. Every word of the query must match: the start
/// of a word of the caption is best, then the inside of the caption, the
/// initials of the caption's words, an alias, the category.</summary>
/// <summary>One-line explanation of a menu item in the current language: the
/// string table's 'menu.hint.<key>' or the English hint of menu.json.</summary>
function MenuItemHint(const AItem: TSubmenuItem): string;

function PaletteMatchScore(const AQuery: string; const AEntry: TPaletteEntry): Integer;

/// <summary>Indexes into AEntries that match AQuery, best first. Ties go to
/// the commands run recently, then to the menu order. With an empty query:
/// the recent commands, then all the others in menu order. Unavailable
/// entries come after all the others and are left out for an empty query.</summary>
function PaletteRank(const AEntries: TArray<TPaletteEntry>;
  const AQuery: string): TArray<Integer>;

/// <summary>One list row: caption, category and keys in columns that fill
/// AWidth cells.</summary>
function PaletteRowText(const AEntry: TPaletteEntry; AWidth: Integer): string;

/// <summary>The line shown under the list for AEntries[AIndex]: a note that it
/// cannot run now when it is Unavailable, its description when it has one,
/// otherwise its menu with the commands next to it.</summary>
function PaletteContextText(const AEntries: TArray<TPaletteEntry>;
  AIndex: Integer): string;

/// <summary>Remembers that the command was run from the palette.</summary>
procedure PaletteNoteRun(const AKey: string);
procedure PaletteForgetRecent;

implementation

uses
  System.Classes, System.IOUtils, System.JSON, System.Generics.Defaults,
  System.TypInfo, uStrings, uCharWidth, uConfigLocation, uCommandRegistry, uDriveInfo,
  uPluginContext;

var
  GRecent: TArray<string>; // newest first

// aliases.json of the config folder: item key -> comma separated words, or a
// list of words. A missing or malformed file adds nothing.
function LoadUserAliases(const APath: string): TDictionary<string, string>;
var
  Root: TJSONValue;
  Pair: TJSONPair;
  S: string;
  I: Integer;
begin
  Result := TDictionary<string, string>.Create;
  if (APath = '') or not FileExists(APath) then
    Exit;
  try
    Root := TJSONObject.ParseJSONValue(TFile.ReadAllText(APath, TEncoding.UTF8));
  except
    Exit;
  end;
  try
    if not (Root is TJSONObject) then
      Exit;
    for Pair in TJSONObject(Root) do
    begin
      if Pair.JsonString.Value.StartsWith('//') then
        Continue;
      if Pair.JsonValue is TJSONArray then
      begin
        S := '';
        for I := 0 to TJSONArray(Pair.JsonValue).Count - 1 do
          S := S + ', ' + TJSONArray(Pair.JsonValue).Items[I].Value;
      end
      else if Pair.JsonValue is TJSONString then
        S := Pair.JsonValue.Value
      else
        Continue;
      Result.AddOrSetValue(Pair.JsonString.Value, S);
    end;
  finally
    Root.Free;
  end;
end;

// The search words of an item: its aliases in menu.json (English), those the
// locale file adds as menu.alias.<key>, and those of the user's aliases.json.
function AliasesOf(const AEntry: TPaletteEntry; AUser: TDictionary<string, string>): string;
var
  Extra: string;
begin
  Result := AEntry.Item.Aliases;
  Extra := T('menu.alias.' + AEntry.Key, '');
  if Extra <> '' then
    Result := Result + ', ' + Extra;
  if AUser.TryGetValue(AEntry.Key, Extra) then
    Result := Result + ', ' + Extra;
end;

function CleanTitle(const ACaption: string): string;
begin
  Result := StringReplace(ACaption, '&', '', [rfReplaceAll]);
end;

function ItemKey(const AItem: TSubmenuItem): string;
begin
  if AItem.IsPluginItem then
    Result := 'plugin:' + AItem.PluginId + ':' + AItem.Caption
  else
    Result := GetEnumName(TypeInfo(TTopMenuAction), Ord(AItem.Action));
end;

function MenuItemHint(const AItem: TSubmenuItem): string;
begin
  Result := T('menu.hint.' + ItemKey(AItem), AItem.Hint);
end;

// The plugin commands that no plugin menu item runs (a command bound to a key
// only), listed after the menu commands so every command is reachable here.
procedure AddUncoveredPluginCommands(AMenu: TTopMenuController;
  AUser: TDictionary<string, string>; AList: TList<TPaletteEntry>);
var
  Covered: TDictionary<string, Boolean>;
  Info: TPluginCommandInfo;
  E: TPaletteEntry;
  CommandId: string;
begin
  Covered := TDictionary<string, Boolean>.Create;
  try
    AMenu.ListItems(
      procedure(ACategory: string; AItem: TSubmenuItem)
      begin
        if AItem.IsPluginItem then
          Covered.AddOrSetValue(LowerCase(AItem.PluginId + #0 + AItem.PluginItemId), True);
      end);
    for Info in CommandRegistry.ListCommands do
    begin
      if Covered.ContainsKey(LowerCase(Info.PluginId + #0 + Info.CommandId)) or
         not PluginCommandAllowed(Info.PluginId, Info.CommandId) then
        Continue;
      CommandId := Info.CommandId;
      E := Default(TPaletteEntry);
      E.Action := kaNone;
      E.Item.IsPluginItem := True;
      E.Item.PluginId := Info.PluginId;
      E.Item.PluginItemId := CommandId;
      E.Item.Aliases := Info.PluginId + ', ' + CommandId;
      if Info.Caption <> '' then
        E.Item.Caption := Info.Caption
      else
        E.Item.Caption := CommandId;
      E.Item.PluginOnClick :=
        procedure
        begin
          CommandRegistry.TryExecute(CommandId);
        end;
      E.Title := CleanTitle(E.Item.Caption);
      E.Category := T('menu.category.Plugins', 'Plugins');
      E.Shortcut := Info.Chord;
      E.Key := ItemKey(E.Item);
      E.Aliases := AliasesOf(E, AUser);
      E.Description := T('menu.hint.' + E.Key, '');
      AList.Add(E);
    end;
  finally
    Covered.Free;
  end;
end;

function BuildPaletteEntries(AMenu: TTopMenuController;
  const AUserAliasesPath: string): TArray<TPaletteEntry>;
var
  List: TList<TPaletteEntry>;
  User: TDictionary<string, string>;
  Path: string;
begin
  Path := AUserAliasesPath;
  if Path = '' then
    Path := GetConfigFilePath('aliases.json');
  User := LoadUserAliases(Path);
  // The items follow the panels the same way as when the menu opens.
  AMenu.PrepareForOpen;
  List := TList<TPaletteEntry>.Create;
  try
    AMenu.ListItems(
      procedure(ACategory: string; AItem: TSubmenuItem)
      var
        E: TPaletteEntry;
      begin
        if (AItem.Action = tmaNone) and not Assigned(AItem.PluginOnClick) then
          Exit;
        E := Default(TPaletteEntry);
        E.Unavailable := not AMenu.CanRunItem(AItem);
        E.Item := AItem;
        E.Action := kaNone;
        E.Title := CleanTitle(AItem.Caption);
        if ACategory = #$2261 then // the system menu has no name worth showing
          E.Category := ''
        else
          E.Category := ACategory;
        E.Shortcut := TopMenuItemShortcut(AItem);
        E.Key := ItemKey(AItem);
        E.Aliases := AliasesOf(E, User);
        E.Description := T('menu.hint.' + E.Key, AItem.Hint);
        List.Add(E);
      end);
    AddUncoveredPluginCommands(AMenu, User, List);
    Result := List.ToArray;
  finally
    List.Free;
    User.Free;
  end;
end;

// Panel and global actions the dual panel window dispatches. The top menu key
// and full screen are handled before the window sees a palette command, and
// the keymap reload has a menu item of its own.
function PaletteListsKeyAction(AAction: TKeymapAction): Boolean;
begin
  case KeymapActionContext(AAction) of
    kcPanels:
      Result := True;
    kcGlobal:
      Result := not (AAction in [kaTopMenu, kaPluginsMenu, kaToggleFullscreen, kaReloadKeymap]);
  else
    Result := False;
  end;
end;

procedure AppendKeymapOnlyEntries(AMenu: TTopMenuController;
  const ACaption: TPaletteActionCaption; var AEntries: TArray<TPaletteEntry>);
var
  Covered: array[TKeymapAction] of Boolean;
  A: TKeymapAction;
  E: TPaletteEntry;
  List: TList<TPaletteEntry>;
  Shortcut: string;
begin
  FillChar(Covered, SizeOf(Covered), 0);
  AMenu.ListItems(
    procedure(ACategory: string; AItem: TSubmenuItem)
    begin
      if not AItem.IsPluginItem then
        Covered[TopMenuKeymapAction(AItem.Action)] := True;
    end);
  List := TList<TPaletteEntry>.Create;
  try
    List.AddRange(AEntries);
    for A := Succ(Low(TKeymapAction)) to High(TKeymapAction) do
    begin
      if Covered[A] or not PaletteListsKeyAction(A) then
        Continue;
      Shortcut := KeymapShortcutText(ActiveKeymap, A);
      if Shortcut = '' then
        Continue;
      E := Default(TPaletteEntry);
      E.Action := A;
      E.Title := ACaption(A);
      E.Category := T('ui.palette.keysCategory', 'Keys');
      E.Shortcut := Shortcut;
      E.Key := 'key:' + KeymapActionDisplayName(A);
      E.Aliases := T('menu.alias.' + E.Key, '');
      E.Description := T('menu.hint.' + E.Key, '');
      List.Add(E);
    end;
    AEntries := List.ToArray;
  finally
    List.Free;
  end;
end;

procedure AppendSettingEntries(const AFields: TArray<TSettingField>;
  var AEntries: TArray<TPaletteEntry>);
var
  List: TList<TPaletteEntry>;
  E: TPaletteEntry;
  F: TSettingField;
begin
  List := TList<TPaletteEntry>.Create;
  try
    List.AddRange(AEntries);
    for F in AFields do
    begin
      E := Default(TPaletteEntry);
      E.Action := kaNone;
      E.SettingId := F.Id;
      E.Title := F.Caption;
      E.Category := F.Section;
      E.Key := 'setting:' + F.Id;
      E.Aliases := T('ui.palette.settingsAlias', 'settings,options');
      E.Description := F.Hint;
      List.Add(E);
    end;
    AEntries := List.ToArray;
  finally
    List.Free;
  end;
end;

procedure AppendDriveEntries(var AEntries: TArray<TPaletteEntry>);
var
  List: TList<TPaletteEntry>;
  E: TPaletteEntry;
  I, Colon: Integer;
begin
  List := TList<TPaletteEntry>.Create;
  try
    List.AddRange(AEntries);
    for I := 0 to ChangeDriveItemCount - 1 do
    begin
      E := Default(TPaletteEntry);
      E.Action := kaNone;
      E.DriveUri := ChangeDriveItemUri(I);
      E.Title := ChangeDriveSpecialTitle(I);
      E.Category := T('ui.palette.drivesCategory', 'Change Drive');
      E.Key := 'drive:' + E.DriveUri;
      E.Aliases := T('ui.palette.driveAlias', 'drive,disk');
      Colon := Pos(':', E.DriveUri);
      if Colon > 1 then
        E.Aliases := E.Aliases + ',' + Copy(E.DriveUri, 1, Colon - 1);
      E.Description := E.DriveUri;
      List.Add(E);
    end;
    AEntries := List.ToArray;
  finally
    List.Free;
  end;
end;

function Fold(const S: string): string;
begin
  Result := AnsiLowerCase(S);
  Result := StringReplace(Result, #$0451, #$0435, [rfReplaceAll]); // yo -> ye
end;

function SplitWords(const S: string): TArray<string>;
var
  I, Start: Integer;
  List: TList<string>;
begin
  List := TList<string>.Create;
  try
    Start := 0;
    for I := 1 to Length(S) + 1 do
      if (I > Length(S)) or CharInSet(S[I], [' ', ',', ';', '/', '-', '.', #9]) then
      begin
        if Start > 0 then
          List.Add(Copy(S, Start, I - Start));
        Start := 0;
      end
      else if Start = 0 then
        Start := I;
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

// Glob match of the whole text: ? is one character, * is any run of them.
function GlobMatch(const APattern, AText: string): Boolean;
var
  P, S, StarP, StarS: Integer;
begin
  P := 1;
  S := 1;
  StarP := 0;
  StarS := 0;
  while S <= Length(AText) do
  begin
    if (P <= Length(APattern)) and ((APattern[P] = '?') or (APattern[P] = AText[S])) then
    begin
      Inc(P);
      Inc(S);
    end
    else if (P <= Length(APattern)) and (APattern[P] = '*') then
    begin
      StarP := P;
      StarS := S;
      Inc(P);
    end
    else if StarP > 0 then
    begin
      P := StarP + 1;
      Inc(StarS);
      S := StarS;
    end
    else
      Exit(False);
  end;
  while (P <= Length(APattern)) and (APattern[P] = '*') do
    Inc(P);
  Result := P > Length(APattern);
end;

// How well the folded query word AWord fits the shortcut column ("F5", "Ctrl+F5
// / Shift+Ins"): 1 when it is one whole chord, 3 when it is one key of a chord
// ("f9" finds Shift+F9) or, with a "+", a part of a chord ("ctrl+f"); -1 when it
// is none of them. A bare letter never matches inside a longer key name.
function ShortcutScore(const AWord, AShortcut: string): Integer;
var
  Rest, Chord, Part: string;
  P: Integer;
begin
  Result := -1;
  Rest := Fold(AShortcut);
  while Rest <> '' do
  begin
    P := Pos(' / ', Rest);
    if P > 0 then
    begin
      Chord := Copy(Rest, 1, P - 1);
      Rest := Copy(Rest, P + 3, MaxInt);
    end
    else
    begin
      Chord := Rest;
      Rest := '';
    end;
    Chord := Trim(Chord);
    if Chord = AWord then
      Exit(1);
    if (Pos('+', AWord) > 0) and (Pos(AWord, Chord) > 0) then
      Result := 3;
    for Part in Chord.Split(['+']) do
      if Part = AWord then
        Result := 3;
  end;
end;

// A word with ? or * matches where the glob matches some part of the text; the
// beginning of the caption or of one of its words ranks best.
function WildWordScore(const AWord: string; const AEntry: TPaletteEntry): Integer;
var
  TitleF, AliasF, W: string;
begin
  TitleF := Fold(AEntry.Title);
  if GlobMatch(AWord + '*', TitleF) then
    Exit(0);
  for W in SplitWords(TitleF) do
    if GlobMatch(AWord + '*', W) then
      Exit(1);
  if GlobMatch('*' + AWord + '*', TitleF) then
    Exit(2);
  AliasF := Fold(AEntry.Aliases);
  for W in SplitWords(AliasF) do
    if GlobMatch(AWord + '*', W) then
      Exit(3);
  if GlobMatch('*' + AWord + '*', AliasF) then
    Exit(4);
  if GlobMatch('*' + AWord + '*', Fold(AEntry.Shortcut)) then
    Exit(4);
  if GlobMatch('*' + AWord + '*', Fold(AEntry.Category)) then
    Exit(5);
  Result := -1;
end;

function WordScore(const AWord: string; const AEntry: TPaletteEntry): Integer;
var
  TitleF, Initials: string;
  TitleWords, AliasWords: TArray<string>;
  W: string;
  Best: Integer;
begin
  if (Pos('*', AWord) > 0) or (Pos('?', AWord) > 0) then
    Exit(WildWordScore(AWord, AEntry));
  Best := -1;
  TitleF := Fold(AEntry.Title);
  TitleWords := SplitWords(TitleF);
  if Pos(AWord, TitleF) = 1 then
    Exit(0);
  for W in TitleWords do
    if Pos(AWord, W) = 1 then
      Exit(1);
  if Pos(AWord, TitleF) > 0 then
    Best := 2;
  if (Best < 0) and (Length(AWord) >= 2) then
  begin
    Initials := '';
    for W in TitleWords do
      Initials := Initials + W[1];
    if Pos(AWord, Initials) = 1 then
      Best := 2;
  end;
  if Best >= 0 then
    Exit(Best);
  Best := ShortcutScore(AWord, AEntry.Shortcut);
  if Best >= 0 then
    Exit(Best);
  AliasWords := SplitWords(Fold(AEntry.Aliases));
  for W in AliasWords do
    if Pos(AWord, W) = 1 then
      Exit(3);
  if Pos(AWord, Fold(AEntry.Aliases)) > 0 then
    Exit(4);
  if Pos(AWord, Fold(AEntry.Category)) > 0 then
    Exit(5);
  Result := -1;
end;

function PaletteMatchScore(const AQuery: string; const AEntry: TPaletteEntry): Integer;
var
  Words: TArray<string>;
  W: string;
  S: Integer;
begin
  Words := SplitWords(Fold(AQuery));
  if Length(Words) = 0 then
    Exit(0);
  Result := 0;
  for W in Words do
  begin
    S := WordScore(W, AEntry);
    if S < 0 then
      Exit(-1);
    Inc(Result, S);
  end;
end;

function RecentRank(const AKey: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(GRecent) do
    if GRecent[I] = AKey then
      Exit(I);
  Result := MaxInt;
end;

function PaletteRank(const AEntries: TArray<TPaletteEntry>;
  const AQuery: string): TArray<Integer>;
var
  Scores, Recents: TArray<Integer>;
  List: TList<Integer>;
  I, S: Integer;
  Empty: Boolean;
begin
  Empty := Length(SplitWords(AQuery)) = 0;
  SetLength(Scores, Length(AEntries));
  SetLength(Recents, Length(AEntries));
  List := TList<Integer>.Create;
  try
    for I := 0 to High(AEntries) do
    begin
      if Empty and AEntries[I].Unavailable then
        Continue;
      S := PaletteMatchScore(AQuery, AEntries[I]);
      if S < 0 then
        Continue;
      Scores[I] := S;
      Recents[I] := RecentRank(AEntries[I].Key);
      List.Add(I);
    end;
    List.Sort(TComparer<Integer>.Construct(
      function(const A, B: Integer): Integer
      begin
        Result := Ord(AEntries[A].Unavailable) - Ord(AEntries[B].Unavailable);
        if Result <> 0 then
          Exit;
        if Empty then
          Result := Recents[A] - Recents[B]
        else
        begin
          Result := Scores[A] - Scores[B];
          if Result = 0 then
            Result := Recents[A] - Recents[B];
        end;
        if Result = 0 then
          Result := A - B;
      end));
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function FitCells(const S: string; AWidth: Integer): string;
var
  I, W, CW: Integer;
begin
  Result := '';
  W := 0;
  for I := 1 to Length(S) do
  begin
    CW := CharDisplayWidth(S[I]);
    if W + CW > AWidth then
      Break;
    Result := Result + S[I];
    Inc(W, CW);
  end;
  Result := Result + StringOfChar(' ', AWidth - W);
end;

function PaletteRowText(const AEntry: TPaletteEntry; AWidth: Integer): string;
const
  cShortcutW = 14;
  cCategoryW = 12;
var
  TitleW: Integer;
begin
  TitleW := AWidth - cShortcutW - cCategoryW - 2;
  if TitleW < 8 then
    TitleW := 8;
  Result := FitCells(AEntry.Title, TitleW) + ' ' +
    FitCells(AEntry.Category, cCategoryW) + ' ' +
    FitCells(AEntry.Shortcut, cShortcutW);
end;

function PaletteContextText(const AEntries: TArray<TPaletteEntry>;
  AIndex: Integer): string;
var
  E: TPaletteEntry;
  Prev, Next: string;
begin
  Result := '';
  if (AIndex < 0) or (AIndex > High(AEntries)) then
    Exit;
  E := AEntries[AIndex];
  if E.Unavailable then
    Exit(T('ui.palette.unavailable', 'Not available now'));
  if E.Description <> '' then
    Exit(E.Description);
  if (AIndex > 0) and (AEntries[AIndex - 1].Category = E.Category) then
    Prev := AEntries[AIndex - 1].Title;
  if (AIndex < High(AEntries)) and (AEntries[AIndex + 1].Category = E.Category) then
    Next := AEntries[AIndex + 1].Title;
  Result := E.Category;
  if Result <> '' then
    Result := Result + ': ';
  if Prev <> '' then
    Result := Result + Prev + ' | ';
  Result := Result + '[' + E.Title + ']';
  if Next <> '' then
    Result := Result + ' | ' + Next;
end;

procedure PaletteNoteRun(const AKey: string);
var
  List: TList<string>;
  I: Integer;
begin
  if AKey = '' then
    Exit;
  List := TList<string>.Create;
  try
    List.Add(AKey);
    for I := 0 to High(GRecent) do
      if (GRecent[I] <> AKey) and (List.Count < cPaletteRecentMax) then
        List.Add(GRecent[I]);
    GRecent := List.ToArray;
  finally
    List.Free;
  end;
end;

procedure PaletteForgetRecent;
begin
  GRecent := nil;
end;


end.

unit uPluginContext;

{ Context conditions of plugin menu items and commands ("when" keys dirHas,
  scheme and panel in plugin.json). Unlike the other "when" keys, which are
  checked once when the plugin is cataloged, these follow the panels: the menu
  hides an item whose condition does not hold when the menu opens, and its key
  does nothing then. }

interface

uses
  System.SysUtils;

type
  /// <summary>Where the user is: the folder of the active panel and what has the
  /// focus.</summary>
  TPluginContext = record
    /// <summary>Folder of the active panel ('' outside the panels).</summary>
    Uri: string;
    /// <summary>"files" (a panel on disk or in an archive), "plugin" (a panel of a
    /// plugin scheme), "editor" (an open document) or "terminal".</summary>
    Panel: string;
  end;

  /// <summary>The context keys of a "when". DirHas: an entry of that name in the
  /// panel folder or one of its parents (only on disk); Schemes: the scheme of the
  /// panel folder is one of these; Panels: Panel is one of these, or "disk" for a
  /// panel folder on disk outside archives. An empty condition always holds.</summary>
  TPluginContextCondition = record
    DirHas: string;
    Schemes: TArray<string>;
    Panels: TArray<string>;
  end;

  TPluginEntryKind = (pekMenuItem, pekCommand);

const
  cPluginPanelFiles = 'files';
  cPluginPanelPlugin = 'plugin';
  cPluginPanelEditor = 'editor';
  cPluginPanelTerminal = 'terminal';
  /// <summary>Only in a condition: a "files" panel whose folder is on disk, not in an
  /// archive or a temporary, search or other built-in list.</summary>
  cPluginPanelDisk = 'disk';

function PluginContextConditionIsEmpty(const ACondition: TPluginContextCondition): Boolean;

/// <summary>True when every key of ACondition holds in AContext.</summary>
function PluginContextHolds(const ACondition: TPluginContextCondition;
  const AContext: TPluginContext): Boolean;

/// <summary>True when the folder AUri (file://), or one of its parents, holds an
/// entry named AName.</summary>
function FolderChainHas(const AUri, AName: string): Boolean;

/// <summary>"files" or "plugin" for a panel folder.</summary>
function PluginPanelOfUri(const AUri: string): string;

/// <summary>The window tells where the user is; without a provider every entry
/// is allowed.</summary>
procedure SetPluginContextProvider(const AProvider: TFunc<TPluginContext>);

/// <summary>Sets the condition of an entry (an empty one removes it).</summary>
procedure SetPluginEntryCondition(const APluginId: string; AKind: TPluginEntryKind;
  const AEntryId: string; const ACondition: TPluginContextCondition);

/// <summary>Forgets the conditions of APluginId ('' = of every plugin).</summary>
procedure ForgetPluginEntryConditions(const APluginId: string);

/// <summary>True when the entry has no condition or its condition holds in the
/// context the provider gives now.</summary>
function PluginEntryAllowed(const APluginId: string; AKind: TPluginEntryKind;
  const AEntryId: string): Boolean;

/// <summary>A plugin command runs from a key or the command palette only where
/// both the command and the menu item of the same id are allowed (a menu item is
/// also a command).</summary>
function PluginCommandAllowed(const APluginId, ACommandId: string): Boolean;

implementation

uses
  System.IOUtils, System.Generics.Collections,
  uVfsTypes, uVfsUtils;

var
  GProvider: TFunc<TPluginContext>;
  GConditions: TDictionary<string, TPluginContextCondition>;

function EntryKey(const APluginId: string; AKind: TPluginEntryKind;
  const AEntryId: string): string;
begin
  Result := LowerCase(Trim(APluginId)) + '|' + IntToStr(Ord(AKind)) + '|' +
    LowerCase(Trim(AEntryId));
end;

function PluginContextConditionIsEmpty(const ACondition: TPluginContextCondition): Boolean;
begin
  Result := (ACondition.DirHas = '') and (Length(ACondition.Schemes) = 0) and
    (Length(ACondition.Panels) = 0);
end;

function ListHas(const AList: TArray<string>; const AValue: string): Boolean;
var
  S: string;
begin
  for S in AList do
    if SameText(S, AValue) then
      Exit(True);
  Result := False;
end;

function FolderChainHas(const AUri, AName: string): Boolean;
var
  Dir, Parent: string;
begin
  Result := False;
  if (AName = '') or not AUri.StartsWith('file://', True) then
    Exit;
  Dir := ExcludeTrailingPathDelimiter(FileUriToPath(AUri));
  while Dir <> '' do
  begin
    if TDirectory.Exists(TPath.Combine(Dir, AName)) or TFile.Exists(TPath.Combine(Dir, AName)) then
      Exit(True);
    Parent := ExcludeTrailingPathDelimiter(ExtractFilePath(Dir));
    if (Parent = '') or (Parent = Dir) then
      Break;
    Dir := Parent;
  end;
end;

function PluginPanelOfUri(const AUri: string): string;
begin
  if IsGenericVfsUri(AUri) then
    Result := cPluginPanelPlugin
  else
    Result := cPluginPanelFiles;
end;

function IsDiskFolderUri(const AUri: string): Boolean;
begin
  Result := AUri.StartsWith('file://', True) and not HasArchiveChain(AUri);
end;

function PluginContextHolds(const ACondition: TPluginContextCondition;
  const AContext: TPluginContext): Boolean;
begin
  if (Length(ACondition.Panels) > 0) and not ListHas(ACondition.Panels, AContext.Panel) and
     not (ListHas(ACondition.Panels, cPluginPanelDisk) and SameText(AContext.Panel, cPluginPanelFiles) and
          IsDiskFolderUri(AContext.Uri)) then
    Exit(False);
  if (Length(ACondition.Schemes) > 0) and
     ((AContext.Uri = '') or not ListHas(ACondition.Schemes, TVfsUtils.ExtractScheme(AContext.Uri))) then
    Exit(False);
  if (ACondition.DirHas <> '') and not FolderChainHas(AContext.Uri, ACondition.DirHas) then
    Exit(False);
  Result := True;
end;

procedure SetPluginContextProvider(const AProvider: TFunc<TPluginContext>);
begin
  GProvider := AProvider;
end;

procedure SetPluginEntryCondition(const APluginId: string; AKind: TPluginEntryKind;
  const AEntryId: string; const ACondition: TPluginContextCondition);
begin
  if PluginContextConditionIsEmpty(ACondition) then
    GConditions.Remove(EntryKey(APluginId, AKind, AEntryId))
  else
    GConditions.AddOrSetValue(EntryKey(APluginId, AKind, AEntryId), ACondition);
end;

procedure ForgetPluginEntryConditions(const APluginId: string);
var
  Key, Prefix: string;
begin
  if Trim(APluginId) = '' then
  begin
    GConditions.Clear;
    Exit;
  end;
  Prefix := LowerCase(Trim(APluginId)) + '|';
  for Key in GConditions.Keys.ToArray do
    if Key.StartsWith(Prefix) then
      GConditions.Remove(Key);
end;

function PluginEntryAllowed(const APluginId: string; AKind: TPluginEntryKind;
  const AEntryId: string): Boolean;
var
  Condition: TPluginContextCondition;
begin
  if not Assigned(GProvider) or
     not GConditions.TryGetValue(EntryKey(APluginId, AKind, AEntryId), Condition) then
    Exit(True);
  Result := PluginContextHolds(Condition, GProvider());
end;

function PluginCommandAllowed(const APluginId, ACommandId: string): Boolean;
begin
  Result := PluginEntryAllowed(APluginId, pekCommand, ACommandId) and
    PluginEntryAllowed(APluginId, pekMenuItem, ACommandId);
end;

initialization
  GConditions := TDictionary<string, TPluginContextCondition>.Create;

finalization
  GProvider := nil;
  FreeAndNil(GConditions);

end.

unit uDocumentProviders;

{ Open registration API for the code that opens a file in the viewer (F3) or
  the editor (F4), so a plugin can take over files of the types it knows.
  Mirrors uCommandRegistry.pas / uVfsRegistry.pas.

  A provider names the file name extensions it serves (".md", or "*" for every
  file) and the modes (view, edit). When a file is opened, the providers that
  match run in ascending priority order before the built-in viewer / editor.
  A provider answers one of:
    dokPass     - not mine; the next provider, then the built-in window, runs.
    dokHandled  - the plugin opened the file itself (its own window, an
                  external program); nothing more happens.
    dokRedirect - open ARedirectURI in the built-in window instead (the
                  plugin rendered the file to a text/Markdown file). The
                  redirect target is not offered to providers again.

  A provider that raises counts as dokPass. Everything runs on the main
  thread. Windows (viewer/editor tabs) stay the host's: a plugin never gets a
  canvas, only these three answers. }

interface

uses
  System.SysUtils, System.Generics.Collections;

type
  TDocumentOpenKind = (dokPass, dokHandled, dokRedirect);

  TDocumentMode = (dmView, dmEdit, dmQuick);
  TDocumentModes = set of TDocumentMode;

  TDocumentOpenHandler = reference to function(const AURI: string; AViewOnly: Boolean;
    out ARedirectURI: string): TDocumentOpenKind;

  IDocumentProviderRegistry = interface
    ['{2F8C4B71-6D3A-49E5-A1B0-7C5E9D2F4A83}']
    /// <summary>Adds a provider for the extensions in AExtensions (comma or
    /// semicolon separated, ".md,.markdown"; "*" = every file) in the given
    /// modes. A plugin's second registration with the same AProviderId replaces
    /// its first. Empty plugin id, no extensions, no modes or a nil handler are
    /// ignored.</summary>
    procedure RegisterProvider(const APluginId, AProviderId, AExtensions: string;
      AModes: TDocumentModes; AHandler: TDocumentOpenHandler; APriority: Integer = 100);
    /// <summary>Removes the providers of APluginId.</summary>
    /// <summary>One line per thing the plugin registered, for the plugin's information
    /// dialog (already in the user's language).</summary>
    function DescribePlugin(const APluginId: string): TArray<string>;
    procedure UnregisterPlugin(const APluginId: string);
    /// <summary>Puts equal priorities in the order of the plugin list again.</summary>
    procedure ApplyPluginOrder;
    /// <summary>Asks the matching providers in order; the first answer other
    /// than dokPass wins. dokPass when none matches or none takes the file.</summary>
    function TryOpen(const AURI: string; AViewOnly: Boolean;
      out ARedirectURI: string): TDocumentOpenKind;
    /// <summary>Quick View (Ctrl+Q) of AURI: asks only the providers registered
    /// for dmQuick, which are called in the mode "quick". True when one answers
    /// with a redirect; the target is the file Quick View shows instead.
    /// A provider that opens its own window must not answer in this mode.</summary>
    function TryQuickRedirect(const AURI: string; out ARedirectURI: string): Boolean;
    /// <summary>Asks the dmQuick providers to open an interactive view of AURI
    /// in the Quick View panel (a plugin surface). The provider hears the URI
    /// with "#view" appended and answers "handled" once its surface is open.
    /// True when one did.</summary>
    function TryQuickInteractive(const AURI: string): Boolean;
    /// <summary>Quick View of a folder under the cursor: asks the dmQuick providers
    /// registered for cDirectoryExtension to open their surface in the Quick View
    /// panel. The provider hears the folder URI with "#dir" appended and answers
    /// "handled" once its surface is open. True when one did.</summary>
    function TryQuickDirectory(const AURI: string): Boolean;
  end;

const
  /// <summary>The extension a provider names (plugin.json "documentExtensions":
  /// ["mtn-directory"]) to serve folders in Quick View. A file never has it.</summary>
  cDirectoryExtension = '.mtn-directory';

type
  TDocumentLazyLoad = reference to function(const AURI: string): Boolean;

function DocumentProviders: IDocumentProviderRegistry;

/// <summary>Called with the URI of a file before the providers are asked about it,
/// so a plugin that declares the extension in its manifest can be loaded first.</summary>
procedure SetDocumentLazyLoad(ALoad: TDocumentLazyLoad);

/// <summary>True while TryQuickRedirect runs a provider, so a handler that
/// serves both F3 and Quick View can tell them apart.</summary>
function DocumentQuickViewActive: Boolean;

/// <summary>Extension of the file a URI names (".md", lower-case), '' when the
/// last path segment has none. Works for file:// and plugin-scheme URIs,
/// including a path inside an archive (a.zip!/inner/f.txt).</summary>
function DocumentUriExtension(const AURI: string): string;

/// <summary>Opens a local file:// URI with the program the system associates
/// with it. False for any other scheme or a missing file. For plugins that run
/// native code; it is not offered to WASM guests, which would otherwise be
/// able to start programs.</summary>
function OpenUriWithSystem(const AURI: string): Boolean;

implementation

uses
  uStrings,
  System.IOUtils, uShellAssoc,
  uVfsTypes, uPluginOrder;

var
  GLazyLoad: TDocumentLazyLoad;

procedure SetDocumentLazyLoad(ALoad: TDocumentLazyLoad);
begin
  GLazyLoad := ALoad;
end;

type
  TProviderEntry = record
    PluginId: string;
    ProviderId: string;
    Extensions: TArray<string>;
    Modes: TDocumentModes;
    Handler: TDocumentOpenHandler;
    Priority: Integer;
  end;

  TDocumentProviderRegistry = class(TInterfacedObject, IDocumentProviderRegistry)
  private
    FEntries: TList<TProviderEntry>;
    procedure SortEntries;
    class function Matches(const AEntry: TProviderEntry; const AExt: string): Boolean;
    class function NamesDirectories(const AEntry: TProviderEntry): Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure RegisterProvider(const APluginId, AProviderId, AExtensions: string;
      AModes: TDocumentModes; AHandler: TDocumentOpenHandler; APriority: Integer = 100);
    function DescribePlugin(const APluginId: string): TArray<string>;
    procedure UnregisterPlugin(const APluginId: string);
    procedure ApplyPluginOrder;
    function TryOpen(const AURI: string; AViewOnly: Boolean;
      out ARedirectURI: string): TDocumentOpenKind;
    function TryQuickRedirect(const AURI: string; out ARedirectURI: string): Boolean;
    function TryQuickInteractive(const AURI: string): Boolean;
    function TryQuickDirectory(const AURI: string): Boolean;
  end;

var
  GRegistry: IDocumentProviderRegistry;
  GQuickActive: Boolean;

function DocumentQuickViewActive: Boolean;
begin
  Result := GQuickActive;
end;

function DocumentUriExtension(const AURI: string): string;
var
  Seg: string;
  P: Integer;
begin
  Seg := AURI;
  P := Seg.LastDelimiter('/\');
  if P >= 0 then
    Seg := Seg.Substring(P + 1);
  Result := LowerCase(SafeExtension(Seg));
end;

function OpenUriWithSystem(const AURI: string): Boolean;
var
  Path: string;
begin
  Result := False;
  if not AURI.StartsWith('file:', True) then
    Exit;
  Path := FileUriToPath(AURI);
  if (Path = '') or not TFile.Exists(Path) then
    Exit;
  Result := ShellOpenFile(Path);
end;

constructor TDocumentProviderRegistry.Create;
begin
  inherited Create;
  FEntries := TList<TProviderEntry>.Create;
end;

destructor TDocumentProviderRegistry.Destroy;
begin
  FEntries.Free;
  inherited Destroy;
end;

procedure TDocumentProviderRegistry.SortEntries;
var
  I, J: Integer;
  Tmp: TProviderEntry;
begin
  // Lower Priority number = earlier, then the plugin list (stable insertion sort).
  for I := 1 to FEntries.Count - 1 do
  begin
    Tmp := FEntries[I];
    J := I - 1;
    while (J >= 0) and PluginAskedAfter(FEntries[J].Priority, FEntries[J].PluginId,
      Tmp.Priority, Tmp.PluginId) do
    begin
      FEntries[J + 1] := FEntries[J];
      Dec(J);
    end;
    FEntries[J + 1] := Tmp;
  end;
end;

procedure TDocumentProviderRegistry.ApplyPluginOrder;
begin
  SortEntries;
end;

class function TDocumentProviderRegistry.Matches(const AEntry: TProviderEntry;
  const AExt: string): Boolean;
var
  E: string;
begin
  for E in AEntry.Extensions do
    if (E = '*') or ((AExt <> '') and (E = AExt)) then
      Exit(True);
  Result := False;
end;

class function TDocumentProviderRegistry.NamesDirectories(const AEntry: TProviderEntry): Boolean;
var
  E: string;
begin
  for E in AEntry.Extensions do
    if E = cDirectoryExtension then
      Exit(True);
  Result := False;
end;

procedure TDocumentProviderRegistry.RegisterProvider(const APluginId, AProviderId,
  AExtensions: string; AModes: TDocumentModes; AHandler: TDocumentOpenHandler;
  APriority: Integer);
var
  E: TProviderEntry;
  Part, Ext: string;
  I: Integer;
begin
  E.PluginId := Trim(APluginId);
  E.ProviderId := Trim(AProviderId);
  E.Modes := AModes;
  E.Handler := AHandler;
  E.Priority := APriority;
  SetLength(E.Extensions, 0);
  for Part in AExtensions.Split([',', ';']) do
  begin
    Ext := LowerCase(Trim(Part));
    if Ext = '' then
      Continue;
    if (Ext <> '*') and (Ext[1] <> '.') then
      Ext := '.' + Ext;
    SetLength(E.Extensions, Length(E.Extensions) + 1);
    E.Extensions[High(E.Extensions)] := Ext;
  end;
  if (E.PluginId = '') or (Length(E.Extensions) = 0) or (E.Modes = []) or
     not Assigned(AHandler) then
    Exit;
  for I := 0 to FEntries.Count - 1 do
    if SameText(FEntries[I].PluginId, E.PluginId) and
       SameText(FEntries[I].ProviderId, E.ProviderId) then
    begin
      FEntries[I] := E;
      SortEntries;
      Exit;
    end;
  FEntries.Add(E);
  SortEntries;
end;

function TDocumentProviderRegistry.DescribePlugin(const APluginId: string): TArray<string>;
var
  E: TProviderEntry;
  Lines: TList<string>;
  Keys, Exts: string;
  Ext: string;
begin
  Lines := TList<string>.Create;
  try
    for E in FEntries do
      if SameText(E.PluginId, APluginId) then
      begin
        Exts := '';
        for Ext in E.Extensions do
        begin
          if Exts <> '' then
            Exts := Exts + ' ';
          if Ext = '*' then
            Exts := Exts + T('ui.plugininfo.anyFile', 'any file')
          else
            Exts := Exts + Ext;
        end;
        if (dmView in E.Modes) and (dmEdit in E.Modes) then
          Keys := 'F3, F4'
        else if dmView in E.Modes then
          Keys := 'F3'
        else
          Keys := 'F4';
        Lines.Add(T('ui.plugininfo.opens', 'Opens files (%s): %s', [Keys, Exts]));
      end;
    Result := Lines.ToArray;
  finally
    Lines.Free;
  end;
end;

procedure TDocumentProviderRegistry.UnregisterPlugin(const APluginId: string);
var
  I: Integer;
begin
  for I := FEntries.Count - 1 downto 0 do
    if SameText(FEntries[I].PluginId, APluginId) then
      FEntries.Delete(I);
end;

function TDocumentProviderRegistry.TryOpen(const AURI: string; AViewOnly: Boolean;
  out ARedirectURI: string): TDocumentOpenKind;
var
  Snapshot: TArray<TProviderEntry>;
  E: TProviderEntry;
  Ext, Redirect: string;
  Mode: TDocumentMode;
  Kind: TDocumentOpenKind;
begin
  ARedirectURI := '';
  Result := dokPass;
  if Assigned(GLazyLoad) then
    GLazyLoad(AURI);
  if FEntries.Count = 0 then
    Exit;
  Ext := DocumentUriExtension(AURI);
  if AViewOnly then
    Mode := dmView
  else
    Mode := dmEdit;
  // A provider may unregister its plugin while it runs.
  Snapshot := FEntries.ToArray;
  for E in Snapshot do
  begin
    if not (Mode in E.Modes) or not Matches(E, Ext) then
      Continue;
    Redirect := '';
    try
      Kind := E.Handler(AURI, AViewOnly, Redirect);
    except
      Kind := dokPass;
    end;
    if (Kind = dokRedirect) and (Redirect = '') then
      Kind := dokPass;
    if Kind <> dokPass then
    begin
      ARedirectURI := Redirect;
      Exit(Kind);
    end;
  end;
end;

function TDocumentProviderRegistry.TryQuickRedirect(const AURI: string;
  out ARedirectURI: string): Boolean;
var
  Snapshot: TArray<TProviderEntry>;
  E: TProviderEntry;
  Ext, Redirect: string;
  Kind: TDocumentOpenKind;
begin
  ARedirectURI := '';
  Result := False;
  if Assigned(GLazyLoad) then
    GLazyLoad(AURI);
  if FEntries.Count = 0 then
    Exit;
  Ext := DocumentUriExtension(AURI);
  Snapshot := FEntries.ToArray;
  for E in Snapshot do
  begin
    if not (dmQuick in E.Modes) or not Matches(E, Ext) then
      Continue;
    Redirect := '';
    GQuickActive := True;
    try
      try
        Kind := E.Handler(AURI, True, Redirect);
      except
        Kind := dokPass;
      end;
    finally
      GQuickActive := False;
    end;
    if (Kind = dokRedirect) and (Redirect <> '') then
    begin
      ARedirectURI := Redirect;
      Exit(True);
    end;
  end;
end;

function TDocumentProviderRegistry.TryQuickInteractive(const AURI: string): Boolean;
var
  Snapshot: TArray<TProviderEntry>;
  E: TProviderEntry;
  Ext, Redirect, Asked: string;
  Kind: TDocumentOpenKind;
begin
  Result := False;
  if Assigned(GLazyLoad) then
    GLazyLoad(AURI);
  if FEntries.Count = 0 then
    Exit;
  Ext := DocumentUriExtension(AURI);
  Asked := AURI + '#view';
  Snapshot := FEntries.ToArray;
  for E in Snapshot do
  begin
    if not (dmQuick in E.Modes) or not Matches(E, Ext) then
      Continue;
    Redirect := '';
    GQuickActive := True;
    try
      try
        Kind := E.Handler(Asked, True, Redirect);
      except
        Kind := dokPass;
      end;
    finally
      GQuickActive := False;
    end;
    if Kind = dokHandled then
      Exit(True);
  end;
end;

function TDocumentProviderRegistry.TryQuickDirectory(const AURI: string): Boolean;
var
  Snapshot: TArray<TProviderEntry>;
  E: TProviderEntry;
  Redirect, Asked: string;
  Kind: TDocumentOpenKind;
begin
  Result := False;
  if AURI = '' then
    Exit;
  if Assigned(GLazyLoad) then
    GLazyLoad('folder' + cDirectoryExtension);
  if FEntries.Count = 0 then
    Exit;
  Asked := AURI + '#dir';
  Snapshot := FEntries.ToArray;
  for E in Snapshot do
  begin
    // A wildcard provider serves files; only one that names folders is asked.
    if not (dmQuick in E.Modes) or not NamesDirectories(E) then
      Continue;
    Redirect := '';
    GQuickActive := True;
    try
      try
        Kind := E.Handler(Asked, True, Redirect);
      except
        Kind := dokPass;
      end;
    finally
      GQuickActive := False;
    end;
    if Kind = dokHandled then
      Exit(True);
  end;
end;

function DocumentProviders: IDocumentProviderRegistry;
begin
  if GRegistry = nil then
    GRegistry := TDocumentProviderRegistry.Create;
  Result := GRegistry;
end;

initialization

finalization
  GRegistry := nil;

end.

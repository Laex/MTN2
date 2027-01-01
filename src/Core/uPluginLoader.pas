unit uPluginLoader;

{ Plugin loader. Layout: each plugin lives in its own subdirectory of the
  plugins root (<ExeDir>\plugins\<plugin-id>\ - the plugin-id used for
  registration and for uDialogResources.TryLoadPluginDialogJson's
  plugins\<id>\dialogs\ lookup is the subdirectory name). Bare files
  directly under the plugins root are NOT loaded.

  Native DLLs: every *.dll inside a plugin subdirectory (no recursion) is
  probed for mtn_plugin_* exports (uPluginHostAbi.pas). DLLs that do not
  export the plugin ABI (helper libraries such as 7z.dll sitting next to
  the plugin) are skipped without failing the load. Matching DLLs have
  their ABI version checked, and mtn_plugin_init is called with a
  THostApiTable whose Register* functions delegate into the app's existing
  registries (uVfsRegistry.GlobalVfsRegistry,
  uPanelPluginRegistry.PanelPluginRegistry, uKeymapRegistry.KeymapRegistry,
  uMenuRegistry.MenuRegistry).

  WASM: every *.wat / *.wasm in the same subdirectory is loaded
  through uWasmPluginHost (optional wasmtime.dll). Guest code talks JSON /
  UTF-8 copies in linear memory - not THostApiTable pointers. Missing
  wasmtime.dll skips WASM modules without failing the host (same idea as
  a missing 7z.dll). A trap inside the guest is logged and isolated; it
  does not unwind into the Delphi process.

  Stability note: LoadLibrary/GetProcAddress failures and ABI mismatches are
  handled without crashing the host (skip + log). Once mtn_plugin_init is
  called, a misbehaving *native* plugin (e.g. an access violation
  inside its own code) can still crash the process - Win32/Delphi structured
  exception handling cannot fully sandbox a loaded native DLL. WASM guests
  are the in-process sandbox for untrusted native-contract plugins.

  Lazy load: CatalogPlugins only reads plugin.json and remembers module
  paths. The DLL/WASM is loaded the first time its scheme or archive
  extension is needed (EnsureScheme / EnsureArchiveExtension), or when the
  user opens the top menu or the plugin list (EnsureAll). LoadPluginsFrom
  stays eager for tests and tools that want every plugin immediately. }

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Math, System.Generics.Collections, System.JSON,
  uVfsTypes, uPluginHostAbi, uVfsCdeclAdapter, uVfsCdeclAdapterV2, uVfsRegistry, uPanelPluginRegistry, uPluginOrder,
  uKeymap, uKeymapRegistry, uMenuRegistry, uCommandRegistry, uPluginInputChord, uDocumentProviders, uPluginUi,
  uPluginChrome, uRowDecorations, uDriveItems, uPluginSettings, uPluginSurface, uPluginServices, uPluginHighlight,
  uPluginManifest, uPluginPermissions, uPluginVfs, uPluginColumns, uPluginSaver, uScreenSaver,
  uWasmPluginHost, uPlatformInfo, uStrings, uConfigLocation, uPluginServiceHost, uPluginContext;

type
  TPluginLoadKind = (lpkNative, lpkWasm);

  TPluginLoadResult = (
    plrLoaded,
    plrLoadLibraryFailed,
    plrMissingExports,
    plrAbiMismatch,
    plrInitFailed,
    plrSkippedHelperDll,
    plrSkippedNoRuntime
  );

  TPluginLoadLogEvent = reference to procedure(const AFileName: string;
    AResult: TPluginLoadResult; const AMessage: string);

  TPluginLoader = class
  private
    type
      TLoadedPlugin = record
        PluginId: string;
        Kind: TPluginLoadKind;
        ModuleHandle: NativeUInt;
        WasmInst: TWasmPluginInstance;
        Shutdown: TPluginShutdownProc;
        SetSecret: TPluginSetSecretFn;
        /// <summary>Heap copy of the table passed to mtn_plugin_init. The
        /// plugin may stash this pointer until mtn_plugin_shutdown.</summary>
        HostApi: PHostApiTable;
        /// <summary>The manifest says "keepLoaded": FreeLibrary is skipped.</summary>
        KeepLoaded: Boolean;
      end;
    type
      TCatalogedPlugin = record
        PluginId: string;
        Schemes: TArray<string>;
        ArchiveExtensions: TArray<string>;
        HighlightExtensions: TArray<string>;
        DocumentExtensions: TArray<string>;
        Files: TArray<string>;
        Attempted: Boolean;
        /// <summary>Loaded at CatalogPlugins: the manifest asks for "startup",
        /// or asks to override built-ins and the user allowed it.</summary>
        LoadAtStart: Boolean;
        /// <summary>The user switched the plugin off: it is neither loaded nor
        /// offered to the lazy triggers.</summary>
        Disabled: Boolean;
        /// <summary>The manifest's "overrides" (built-ins the plugin asks to replace).</summary>
        Overrides: TArray<string>;
        /// <summary>The manifest says "declarative": the menu items, commands and chords
        /// it lists exist before the plugin is loaded.</summary>
        Declarative: Boolean;
        Manifest: TPluginManifest;
      end;
    var
      FLoaded: TList<TLoadedPlugin>;
      FReloading: Boolean;
      FCatalog: TList<TCatalogedPlugin>;
      FOnLog: TPluginLoadLogEvent;
      FEnsuring: Boolean;
      FAllEnsured: Boolean;
      FOverrideAllow: TArray<string>;
      FDisabled: TArray<string>;
      FOrder: TArray<string>;
    function BuildHostApiTable: THostApiTable;
    function EnsureById(const APluginId: string): Boolean;
    procedure DeclareRegistrations(const AEntry: TCatalogedPlugin);
    procedure RefreshEventTriggers;
    procedure HandleTriggerEvent(const ATopic, APayloadJson: string);
    function IsOverrideAllowed(const APluginId: string): Boolean;
    function IsDisabled(const APluginId: string): Boolean;
    procedure SortCatalogByOrder;
    procedure ApplyCatalogOrder;
    procedure UnloadAt(AIndex: Integer);
    procedure GrantManifestOverrides(const APluginId: string;
      const AManifest: TPluginManifest);
    function TryLoadOne(const AFileName, APluginId: string): Boolean;
    function TryLoadOneWasm(const AFileName, APluginId: string): Boolean;
    function PluginIsLoaded(const APluginId: string): Boolean;
    function EnsureIndex(AIndex: Integer): Boolean;
    procedure Log(const AFileName: string; AResult: TPluginLoadResult; const AMessage: string);
  public
    constructor Create;
    destructor Destroy; override;
    /// <summary>Loads every plugin found under ADir\<plugin-id>\*.dll - one
    /// subdirectory per plugin, plugin-id = subdirectory name (see unit
    /// comment). A bare *.dll/*.wat/*.wasm directly under ADir is ignored.
    /// Missing ADir is not an error (no plugins to load). Failures on
    /// individual modules are logged (see OnLog) and skipped - one bad
    /// plugin never stops the others or the host.</summary>
    procedure LoadPluginsFrom(const ADir: string);
    /// <summary>Plugin ids the user trusts to replace built-in schemes and
    /// archive extensions. Applies to plugins loaded afterwards; a plugin
    /// outside the list keeps its "overrides" manifest entry inert.</summary>
    procedure SetOverrideAllowList(const AIds: TArray<string>);
    /// <summary>Plugin ids the user switched off. Applies to plugins catalogued
    /// or loaded afterwards; SetPluginEnabled changes it on the fly.</summary>
    procedure SetDisabledPlugins(const AIds: TArray<string>);
    function DisabledPlugins: TArray<string>;
    /// <summary>The order the user set: plugin ids, first loaded first.
    /// CatalogPlugins puts the plugins in this order (those not listed follow, in
    /// folder order); with equal priorities the plugin higher in it is asked
    /// first, whenever it was loaded.</summary>
    procedure SetPluginOrder(const AIds: TArray<string>);
    /// <summary>Moves a plugin of the catalog ADelta places up (negative) or down.
    /// Loading and asking follow the new order at once, for loaded plugins too.
    /// False when the id is unknown or the move would leave the list.</summary>
    function MovePlugin(const APluginId: string; ADelta: Integer): Boolean;
    /// <summary>Switches a plugin off (it is unloaded now) or on (it is loaded
    /// now). False when nothing in the catalog has that id.</summary>
    function SetPluginEnabled(const APluginId: string; AEnabled: Boolean): Boolean;
    /// <summary>Unloads every loaded module of APluginId, dropping its
    /// registrations first. The catalog entry stays.</summary>
    procedure UnloadPlugin(const APluginId: string);
    /// <summary>Unloads every loaded plugin and loads it again, so what it
    /// registered with translated text (menu captions, commands, labels) is
    /// registered again in the current program language. Where a native
    /// library cannot be unloaded and loaded again in one process (Posix), it
    /// stays mapped and is initialised again.</summary>
    procedure ReloadLoadedPlugins;
    function IsPluginLoaded(const APluginId: string): Boolean;
    function IsPluginDisabled(const APluginId: string): Boolean;
    /// <summary>Built-ins the catalogued plugin asks to replace (its manifest
    /// "overrides"); empty when it asks for none.</summary>
    function PluginOverrides(const APluginId: string): TArray<string>;
    function IsOverrideGranted(const APluginId: string): Boolean;
    function OverrideAllowList: TArray<string>;
    /// <summary>Lets the plugin replace the built-ins its manifest names (or takes
    /// that back). A loaded plugin is reloaded at once, since the priority of its
    /// registrations is decided when it registers. False when the catalog has no
    /// such plugin or it asks for no replacement.</summary>
    function SetPluginOverrideAllowed(const APluginId: string; AAllowed: Boolean): Boolean;
    /// <summary>Scans ADir the same way as LoadPluginsFrom but does not
    /// call LoadLibrary. Schemes and archive extensions come from
    /// plugin.json so a later Ensure* can load just that plugin. A plugin
    /// whose manifest says "startup": true, or that is allowed to override
    /// built-ins, is loaded right away: the lazy triggers never fire for a
    /// scheme or extension a built-in handler already answers, nor for a
    /// plugin that only hooks commands.</summary>
    procedure CatalogPlugins(const ADir: string);
    /// <summary>Loads the catalogued plugin that declared AScheme, if it
    /// is not loaded yet. False when nothing in the catalog owns it, or
    /// a load was already attempted.</summary>
    function EnsureScheme(const AScheme: string): Boolean;
    /// <summary>Id of the enabled catalogued plugin that declared AScheme
    /// ('' = none), whether it is loaded or not.</summary>
    function PluginIdForScheme(const AScheme: string): string;
    function IsSchemeDisabled(const AScheme: string): Boolean;
    /// <summary>Loads the catalogued plugin whose plugin.json lists this
    /// file's extension in archiveExtensions.</summary>
    function EnsureArchiveExtension(const AFileName: string): Boolean;
    /// <summary>Loads the catalogued plugin whose plugin.json lists this file's
    /// extension or whole name in highlightExtensions.</summary>
    function EnsureHighlightFile(const AFileName: string): Boolean;
    /// <summary>Loads every catalogued plugin whose plugin.json lists the file's
    /// extension in documentExtensions. True when one is loaded.</summary>
    function EnsureDocumentFile(const AFileName: string): Boolean;
    /// <summary>Loads every catalogued plugin whose plugin.json lists the service
    /// name in "services". True when one is loaded.</summary>
    function EnsureService(const AName: string): Boolean;
    /// <summary>Ids and names of the enabled catalogued plugins whose manifest lists
    /// the service AName.</summary>
    procedure ServiceProviderPlugins(const AName: string; out AIds, ANames: TArray<string>);
    /// <summary>The capabilities the manifest of plugin APluginId declares for the service
    /// AName; empty when it declares none.</summary>
    function ServiceDeclaredCapabilities(const AName, APluginId: string): TArray<string>;
    /// <summary>Loads every catalogued plugin that has not been attempted
    /// yet and is not declarative. Used when the UI needs registrations that are
    /// not in plugin.json (menu items, key rebinds); a declarative plugin
    /// needs no load for that.</summary>
    procedure EnsureAll;
    /// <summary>Loads every catalogued plugin, declarative ones included.</summary>
    procedure EnsureEvery;
    function CatalogPluginIds: TArray<string>;
    /// <summary>Calls mtn_plugin_shutdown then FreeLibrary for every loaded
    /// plugin, in reverse load order. Safe to call multiple times.</summary>
    procedure UnloadAll;
    /// <summary>Ids (plugin subdirectory name) of every currently loaded
    /// plugin, in load order.</summary>
    function LoadedPluginIds: TArray<string>;
    /// <summary>Calls optional mtn_plugin_set_secret. Empty AValue is a valid
    /// secret. Returns False if the plugin is not loaded or has no export.</summary>
    function TrySetSecret(const APluginId, AKey, AValue: string): Boolean;
    /// <summary>Clears a secret set earlier (AValueUtf8 = nil).</summary>
    function TryClearSecret(const APluginId, AKey: string): Boolean;
    property OnLog: TPluginLoadLogEvent read FOnLog write FOnLog;
  end;

function PluginLoader: TPluginLoader;

implementation

{ Register* thunks - each becomes a THostApiTable function pointer.
  AUserData for RegisterVfsScheme carries the plugin's own VFS callback
  AUserData through unchanged; the plugin id is passed explicitly per call
  since a single cdecl function pointer is shared by every loaded plugin. }

{ A manifest's archiveExtensions (mtn.7z's plugin.json etc.) become
  akPluginScheme entries in GlobalVfsRegistry that navigate into the plugin's
  first declared scheme ("7z" when the manifest declares none); the built-in
  zip/jar/apk entries are registered once in GlobalVfsRegistry itself, not
  here. Tagging with APluginId means UnloadAll's UnregisterPlugin call
  drops these along with the plugin's VFS scheme. }
procedure RegisterManifestArchiveExtensions(const APluginId: string;
  const AManifest: TPluginManifest);
var
  Ext, Scheme: string;
begin
  if Length(AManifest.Schemes) > 0 then
    Scheme := AManifest.Schemes[0]
  else
    Scheme := '7z';
  for Ext in AManifest.ArchiveExtensions do
    GlobalVfsRegistry.RegisterArchiveExtension(APluginId, Ext, akPluginScheme,
      100, Scheme);
end;

{ A plugin may replace a built-in scheme or extension only when its manifest
  asks for it ("overrides") and the user trusts it (plugins\overrides.json).
  The grant is made before mtn_plugin_init because the registry decides the
  priority of an entry when it is registered (see
  TPluginLoader.GrantManifestOverrides). }

function ThunkRegisterVfsScheme(APluginId, AScheme: PAnsiChar;
  ACallbacks: PVfsCallbacksCdecl; AUserData: Pointer; APriority: Int64): Int64; cdecl;
var
  Backend: IVirtualFileSystem;
begin
  try
    if (APluginId = nil) or (AScheme = nil) or (ACallbacks = nil) then
      Exit(-1);
    if IsReservedVfsScheme(UTF8ToString(AScheme)) then
      Exit(-1);
    Backend := TCdeclVfsBackend.Create(ACallbacks^, AUserData);
    GlobalVfsRegistry.RegisterPluginScheme(UTF8ToString(APluginId),
      UTF8ToString(AScheme), Backend, Integer(APriority));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkRegisterVfsSchemeV2(APluginId, AScheme: PAnsiChar;
  ACallbacks: PVfsCallbacksCdeclV2; AUserData: Pointer; APriority: Int64): Int64; cdecl;
var
  Backend: IVirtualFileSystem;
begin
  try
    if (APluginId = nil) or (AScheme = nil) or (ACallbacks = nil) then
      Exit(-1);
    if IsReservedVfsScheme(UTF8ToString(AScheme)) then
      Exit(-1);
    Backend := TCdeclVfsBackendV2.Create(ACallbacks^, AUserData);
    GlobalVfsRegistry.RegisterPluginScheme(UTF8ToString(APluginId),
      UTF8ToString(AScheme), Backend, Integer(APriority));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkRegisterPanelPlugin(APluginId, AScheme: PAnsiChar; APriority: Int64): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AScheme = nil) then
      Exit(-1);
    PanelPluginRegistry.RegisterPlugin(UTF8ToString(APluginId), UTF8ToString(AScheme), APriority);
    Result := 0;
  except
    Result := -1;
  end;
end;

{ AAction names either a built-in keymap action (rebind) or a command the
  plugin registered with RegisterCommand (a chord that runs it). }
function ThunkRegisterKeyBinding(APluginId, AAction, AKeyCombo: PAnsiChar): Int64; cdecl;
var
  PluginId, Action, Combo: string;
begin
  try
    if (APluginId = nil) or (AAction = nil) or (AKeyCombo = nil) then
      Exit(-1);
    PluginId := UTF8ToString(APluginId);
    Action := UTF8ToString(AAction);
    Combo := UTF8ToString(AKeyCombo);
    if CommandRegistry.HasCommand(Action) then
      CommandRegistry.RegisterCommandBinding(PluginId, Action, Combo)
    else
      KeymapRegistry.RegisterBinding(PluginId, Action, Combo);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkRegisterCommand(APluginId, ACommandId: PAnsiChar;
  AOnRun: THostCommandCallback; AUserData: Pointer): Int64; cdecl;
var
  PluginId, CommandId: string;
  Callback: THostCommandCallback;
  UserData: Pointer;
begin
  try
    if (APluginId = nil) or (ACommandId = nil) or not Assigned(AOnRun) then
      Exit(-1);
    PluginId := UTF8ToString(APluginId);
    CommandId := UTF8ToString(ACommandId);
    Callback := AOnRun;
    UserData := AUserData;
    CommandRegistry.RegisterCommand(PluginId, CommandId,
      procedure
      begin
        Callback(UserData);
      end);
    if CommandRegistry.HasCommand(CommandId) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkRegisterCommandHook(APluginId, ACommand: PAnsiChar;
  AHook: THostCommandHookCallback; AUserData: Pointer; APriority: Int64): Int64; cdecl;
var
  PluginId: string;
  Callback: THostCommandHookCallback;
  UserData: Pointer;
  Act: TKeymapAction;
begin
  try
    if (APluginId = nil) or (ACommand = nil) or not Assigned(AHook) then
      Exit(-1);
    if not TryKeymapActionByName(UTF8ToString(ACommand), Act) then
      Exit(-1);
    PluginId := UTF8ToString(APluginId);
    Callback := AHook;
    UserData := AUserData;
    CommandRegistry.RegisterHook(PluginId, UTF8ToString(ACommand),
      function(const ACommandName, AOrigin: string): Boolean
      var
        CommandU, OriginU: UTF8String;
      begin
        CommandU := UTF8String(ACommandName);
        OriginU := UTF8String(AOrigin);
        Result := Callback(UserData, PAnsiChar(CommandU), PAnsiChar(OriginU)) = 1;
      end, Integer(APriority));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkRegisterDocumentProvider(APluginId, AExtensions: PAnsiChar;
  AModes: Int64; AHandler: THostDocumentProviderCallback; AUserData: Pointer;
  APriority: Int64): Int64; cdecl;
var
  PluginId: string;
  Modes: TDocumentModes;
  Callback: THostDocumentProviderCallback;
  UserData: Pointer;
begin
  try
    if (APluginId = nil) or (AExtensions = nil) or not Assigned(AHandler) then
      Exit(-1);
    Modes := [];
    if (AModes and 1) <> 0 then
      Include(Modes, dmView);
    if (AModes and 2) <> 0 then
      Include(Modes, dmEdit);
    if (AModes and 4) <> 0 then
      Include(Modes, dmQuick);
    if Modes = [] then
      Exit(-1);
    PluginId := UTF8ToString(APluginId);
    Callback := AHandler;
    UserData := AUserData;
    DocumentProviders.RegisterProvider(PluginId, 'native', UTF8ToString(AExtensions), Modes,
      function(const AURI: string; AViewOnly: Boolean; out ARedirectURI: string): TDocumentOpenKind
      var
        UriU, ModeU: UTF8String;
        Buf: array[0..4095] of AnsiChar;
        Answer: Int64;
      begin
        ARedirectURI := '';
        UriU := UTF8String(AURI);
        if DocumentQuickViewActive then
          ModeU := 'quick'
        else if AViewOnly then
          ModeU := 'view'
        else
          ModeU := 'edit';
        Buf[0] := #0;
        Answer := Callback(UserData, PAnsiChar(UriU), PAnsiChar(ModeU), @Buf[0], SizeOf(Buf));
        Buf[High(Buf)] := #0;
        case Answer of
          1: Result := dokHandled;
          2:
            begin
              ARedirectURI := UTF8ToString(PAnsiChar(@Buf[0]));
              Result := dokRedirect;
            end;
        else
          Result := dokPass;
        end;
      end, Integer(APriority));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkShowDialog(APluginId, ADeclJson: PAnsiChar;
  AOnCommand: THostDialogCommandCallback; AUserData: Pointer): Int64; cdecl;
var
  Callback: THostDialogCommandCallback;
  UserData: Pointer;
begin
  try
    if (APluginId = nil) or (ADeclJson = nil) or not Assigned(AOnCommand) then
      Exit(-1);
    Callback := AOnCommand;
    UserData := AUserData;
    if PluginShowDialog(UTF8ToString(APluginId), UTF8ToString(ADeclJson),
      procedure(const AControlId, AValuesJson: string)
      var
        IdU, ValuesU: UTF8String;
      begin
        IdU := UTF8String(AControlId);
        ValuesU := UTF8String(AValuesJson);
        Callback(UserData, PAnsiChar(IdU), PAnsiChar(ValuesU));
      end) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkShowDialogLive(APluginId, ADeclJson: PAnsiChar;
  AOnCommand: THostDialogCommandCallback; AOnChange: THostDialogChangeCallback;
  AUserData: Pointer): Int64; cdecl;
var
  Callback: THostDialogCommandCallback;
  ChangeCb: THostDialogChangeCallback;
  UserData: Pointer;
begin
  try
    if (APluginId = nil) or (ADeclJson = nil) or not Assigned(AOnCommand) or
       not Assigned(AOnChange) then
      Exit(-1);
    Callback := AOnCommand;
    ChangeCb := AOnChange;
    UserData := AUserData;
    if PluginShowDialogLive(UTF8ToString(APluginId), UTF8ToString(ADeclJson),
      procedure(const AControlId, AValuesJson: string)
      var
        IdU, ValuesU: UTF8String;
      begin
        IdU := UTF8String(AControlId);
        ValuesU := UTF8String(AValuesJson);
        Callback(UserData, PAnsiChar(IdU), PAnsiChar(ValuesU));
      end,
      function(const AValuesJson: string): string
      var
        ValuesU: UTF8String;
        Reply: PAnsiChar;
      begin
        ValuesU := UTF8String(AValuesJson);
        Reply := ChangeCb(UserData, PAnsiChar(ValuesU));
        if Reply = nil then
          Result := ''
        else
          Result := UTF8ToString(Reply);
      end) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkRenameBatch(APluginId, ABatchJson: PAnsiChar): Int64; cdecl;
var
  Root, Pairs: TJSONValue;
  Sources, Dests: TArray<string>;
  Pair: TJSONValue;
  From, Dest: string;
begin
  Result := -1;
  try
    if ABatchJson = nil then
      Exit;
    Root := TJSONObject.ParseJSONValue(UTF8ToString(ABatchJson));
    try
      if not (Root is TJSONObject) then
        Exit;
      Pairs := TJSONObject(Root).GetValue('pairs');
      if not (Pairs is TJSONArray) then
        Exit;
      for Pair in TJSONArray(Pairs) do
        if (Pair is TJSONObject) and TJSONObject(Pair).TryGetValue<string>('from', From) and
           TJSONObject(Pair).TryGetValue<string>('to', Dest) then
        begin
          Sources := Sources + [From];
          Dests := Dests + [Dest];
        end;
    finally
      Root.Free;
    end;
    if PluginRenameBatch(Sources, Dests) then
      Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkRenameUndo(APluginId: PAnsiChar): Int64; cdecl;
begin
  try
    if PluginRenameUndo then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkEditText(APluginId, AText: PAnsiChar; AOnDone: THostEditTextCallback;
  AUserData: Pointer): Int64; cdecl;
var
  Callback: THostEditTextCallback;
  UserData: Pointer;
begin
  try
    if (APluginId = nil) or (AText = nil) or not Assigned(AOnDone) then
      Exit(-1);
    Callback := AOnDone;
    UserData := AUserData;
    if PluginEditText(UTF8ToString(APluginId), UTF8ToString(AText),
      procedure(AResult: string)
      var
        U: UTF8String;
      begin
        U := UTF8String(AResult);
        Callback(UserData, PAnsiChar(U));
      end) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkRegisterPanelActivate(APluginId, AScheme: PAnsiChar;
  AHandler: THostPanelActivateCallback; AUserData: Pointer): Int64; cdecl;
var
  Callback: THostPanelActivateCallback;
  UserData: Pointer;
begin
  try
    if (APluginId = nil) or (AScheme = nil) or not Assigned(AHandler) then
      Exit(-1);
    Callback := AHandler;
    UserData := AUserData;
    PanelPluginRegistry.RegisterActivateHandler(UTF8ToString(APluginId),
      UTF8ToString(AScheme),
      function(const APanelURI, ARowURI: string; AIsDirectory: Boolean): Boolean
      var
        PanelU, RowU: UTF8String;
      begin
        PanelU := UTF8String(APanelURI);
        RowU := UTF8String(ARowURI);
        Result := Callback(UserData, PAnsiChar(PanelU), PAnsiChar(RowU),
          Ord(AIsDirectory)) = 1;
      end);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkSetCommandCaption(APluginId, ACommandId, ACaption: PAnsiChar): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (ACommandId = nil) then
      Exit(-1);
    if ACaption = nil then
      CommandRegistry.SetCommandCaption(UTF8ToString(APluginId), UTF8ToString(ACommandId), '')
    else
      CommandRegistry.SetCommandCaption(UTF8ToString(APluginId), UTF8ToString(ACommandId),
        UTF8ToString(ACaption));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkSetStatusSegment(APluginId, ASegmentId, AText: PAnsiChar): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (ASegmentId = nil) then
      Exit(-1);
    if AText = nil then
      PluginChrome.SetStatusSegment(UTF8ToString(APluginId), UTF8ToString(ASegmentId), '')
    else
      PluginChrome.SetStatusSegment(UTF8ToString(APluginId), UTF8ToString(ASegmentId),
        UTF8ToString(AText));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkSetStatusSegmentStyled(APluginId, ASegmentId, AJson: PAnsiChar): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (ASegmentId = nil) then
      Exit(-1);
    if AJson = nil then
      PluginChrome.SetStatusSegmentStyled(UTF8ToString(APluginId), UTF8ToString(ASegmentId), '')
    else
      PluginChrome.SetStatusSegmentStyled(UTF8ToString(APluginId), UTF8ToString(ASegmentId),
        UTF8ToString(AJson));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkSetPanelFBar(APluginId, AScheme, AJson: PAnsiChar): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AScheme = nil) then
      Exit(-1);
    if AJson = nil then
      PluginChrome.SetSchemeFBar(UTF8ToString(APluginId), UTF8ToString(AScheme), '')
    else
      PluginChrome.SetSchemeFBar(UTF8ToString(APluginId), UTF8ToString(AScheme),
        UTF8ToString(AJson));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkRegisterSaver(APluginId, AId, ACaption: PAnsiChar; AModes: Int64;
  ACallbacks: PSaverCallbacks; AUserData: Pointer): Int64; cdecl;
var
  Caption: string;
begin
  try
    if (APluginId = nil) or (AId = nil) then
      Exit(-1);
    if ACaption = nil then
      Caption := ''
    else
      Caption := UTF8ToString(ACaption);
    if PluginRegisterSaver(UTF8ToString(APluginId), UTF8ToString(AId), Caption, AModes,
         ACallbacks, AUserData) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSaverGetSettings(ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
begin
  Result := PluginSaverSettingsJson(ABuf, ABufSize);
end;

function ThunkSaverSetSettings(AId: PAnsiChar; AMinutes, ARandom: Int64): Int64; cdecl;
begin
  Result := PluginSaverApplySettings(AId, AMinutes, ARandom);
end;

function ThunkRegisterPanelColumns(APluginId, AScheme, AJson: PAnsiChar): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AScheme = nil) then
      Exit(-1);
    if AJson = nil then
      SetSchemePluginColumns(UTF8ToString(APluginId), UTF8ToString(AScheme), '')
    else
      SetSchemePluginColumns(UTF8ToString(APluginId), UTF8ToString(AScheme),
        UTF8ToString(AJson));
    NotifyPluginChromeChanged;
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkSetPanelColumnValues(APluginId, AFolderUri, AJson: PAnsiChar): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AFolderUri = nil) then
      Exit(-1);
    if AJson = nil then
      SetFolderCells(UTF8ToString(APluginId), UTF8ToString(AFolderUri), '')
    else
      SetFolderCells(UTF8ToString(APluginId), UTF8ToString(AFolderUri), UTF8ToString(AJson));
    NotifyPluginChromeChanged;
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkRegisterDriveItem(APluginId, AItemId, ACaption, AUri: PAnsiChar;
  APriority: Int64): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AItemId = nil) or (ACaption = nil) or (AUri = nil) then
      Exit(-1);
    if DriveItems.RegisterItem(UTF8ToString(APluginId), UTF8ToString(AItemId),
         UTF8ToString(ACaption), UTF8ToString(AUri), Integer(APriority)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkRegisterSettings(APluginId: PAnsiChar; AOnConfigure: THostCommandCallback;
  AUserData: Pointer): Int64; cdecl;
var
  Callback: THostCommandCallback;
  UserData: Pointer;
begin
  try
    if (APluginId = nil) or not Assigned(AOnConfigure) then
      Exit(-1);
    Callback := AOnConfigure;
    UserData := AUserData;
    PluginSettings.RegisterConfigure(UTF8ToString(APluginId),
      procedure
      begin
        Callback(UserData);
      end);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkGetSetting(APluginId, AKey: PAnsiChar; ABuf: PAnsiChar;
  ABufSize: Int64): Int64; cdecl;
var
  Value: string;
  Bytes: UTF8String;
begin
  try
    if (APluginId = nil) or (AKey = nil) then
      Exit(-1);
    if not PluginSettings.TryGetValue(UTF8ToString(APluginId), UTF8ToString(AKey), Value) then
      Exit(-1);
    Bytes := UTF8String(Value);
    if (ABuf = nil) or (Int64(Length(Bytes)) + 1 > ABufSize) then
      Exit(-2);
    if Length(Bytes) > 0 then
      Move(Bytes[1], ABuf^, Length(Bytes));
    PByte(ABuf)[Length(Bytes)] := 0;
    Result := Length(Bytes);
  except
    Result := -1;
  end;
end;

function ThunkSetSetting(APluginId, AKey, AValue: PAnsiChar): Int64; cdecl;
var
  Value: string;
begin
  try
    if (APluginId = nil) or (AKey = nil) then
      Exit(-1);
    if AValue = nil then
      Value := ''
    else
      Value := UTF8ToString(AValue);
    if PluginSettings.SetValue(UTF8ToString(APluginId), UTF8ToString(AKey), Value) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

// Writes AText (UTF-8 and a NUL) into ABuf when it fits; the result is the length
// in bytes either way (see THostTextOutFn).
function CopyUtf8Out(const AText: string; ABuf: PAnsiChar; ABufSize: Int64): Int64;
var
  U: UTF8String;
begin
  U := UTF8String(AText);
  Result := Length(U);
  if (ABuf <> nil) and (ABufSize > Result) then
    Move(PAnsiChar(U)^, ABuf^, Result + 1);
end;

function ThunkHostInfo(ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
begin
  try
    Result := CopyUtf8Out(PluginHostInfoJson, ABuf, ABufSize);
  except
    Result := -1;
  end;
end;

function ThunkTranslate(APluginId, AKey, ADefault: PAnsiChar;
  ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
var
  Default: string;
begin
  try
    if (APluginId = nil) or (AKey = nil) then
      Exit(-1);
    if ADefault = nil then
      Default := ''
    else
      Default := UTF8ToString(ADefault);
    Result := CopyUtf8Out(PluginTranslate(UTF8ToString(APluginId), UTF8ToString(AKey), Default),
      ABuf, ABufSize);
  except
    Result := -1;
  end;
end;

function ThunkDocInfo(ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
var
  Json: string;
begin
  try
    if PluginDocInfo(Json) then
      Result := CopyUtf8Out(Json, ABuf, ABufSize)
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkDocGetText(AWhat: Int64; ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
var
  Text: string;
begin
  try
    if PluginDocGetText(AWhat, Text) then
      Result := CopyUtf8Out(Text, ABuf, ABufSize)
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkDocReplace(AWhat: Int64; AText: PAnsiChar): Int64; cdecl;
begin
  try
    if (AText <> nil) and PluginDocReplace(AWhat, UTF8ToString(AText)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkDocSetCursor(ARow, ACol: Int64): Int64; cdecl;
begin
  try
    if PluginDocSetCursor(ARow, ACol) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkPanelInfo(ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
var
  Json: string;
begin
  try
    if PluginPanelInfo(Json) then
      Result := CopyUtf8Out(Json, ABuf, ABufSize)
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkPanelGoto(ASide: Int64; AURI: PAnsiChar): Int64; cdecl;
begin
  try
    if (AURI <> nil) and PluginPanelGoto(ASide, UTF8ToString(AURI)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkPanelRefresh: Int64; cdecl;
begin
  try
    if PluginPanelRefresh then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkClipboardGet(ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
var
  Text: string;
begin
  try
    if PluginClipboardGet(Text) then
      Result := CopyUtf8Out(Text, ABuf, ABufSize)
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkClipboardSet(AText: PAnsiChar): Int64; cdecl;
begin
  try
    if (AText <> nil) and PluginClipboardSet(UTF8ToString(AText)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkShowMessage(AText: PAnsiChar; AKind: Int64): Int64; cdecl;
begin
  try
    if AText = nil then
      Exit(-1);
    PluginShowMessage(UTF8ToString(AText), AKind);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkSubscribe(APluginId, ATopic: PAnsiChar; AOnEvent: THostEventCallback;
  AUserData: Pointer): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (ATopic = nil) or not Assigned(AOnEvent) then
      Exit(-1);
    PluginSubscribe(UTF8ToString(APluginId), UTF8ToString(ATopic),
      procedure(const ATopicName, APayloadJson: string)
      var
        TopicU, PayloadU: UTF8String;
      begin
        TopicU := UTF8String(ATopicName);
        PayloadU := UTF8String(APayloadJson);
        AOnEvent(AUserData, PAnsiChar(TopicU), PAnsiChar(PayloadU));
      end);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkPanelList(ASide: Int64; ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
var
  Json: string;
begin
  try
    if PluginPanelList(ASide, Json) then
      Result := CopyUtf8Out(Json, ABuf, ABufSize)
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkPanelSetCursor(ASide: Int64; AURI: PAnsiChar): Int64; cdecl;
begin
  try
    if (AURI <> nil) and PluginPanelSetCursor(ASide, UTF8ToString(AURI)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkPanelSelect(ASide, AMode: Int64; AArg: PAnsiChar): Int64; cdecl;
var
  Arg: string;
begin
  try
    if AArg <> nil then
      Arg := UTF8ToString(AArg)
    else
      Arg := '';
    if PluginPanelSelect(ASide, AMode, Arg) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkDocSetSelection(ARow1, ACol1, ARow2, ACol2: Int64): Int64; cdecl;
begin
  try
    if PluginDocSetSelection(ARow1, ACol1, ARow2, ACol2) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkDocLine(AIndex: Int64; ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
var
  Text: string;
begin
  try
    if PluginDocLine(AIndex, Text) then
      Result := CopyUtf8Out(Text, ABuf, ABufSize)
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkPostToMain(APluginId: PAnsiChar; ACallback: THostMainCallback;
  AUserData: Pointer): Int64; cdecl;
begin
  // May run on any thread: nothing here touches the registries.
  try
    if (APluginId = nil) or not Assigned(ACallback) then
      Exit(-1);
    PluginPostToMain(UTF8ToString(APluginId),
      procedure
      begin
        ACallback(AUserData);
      end);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkProgressSet(APluginId, AId, AText: PAnsiChar; APercent: Int64): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AId = nil) or (AText = nil) then
      Exit(-1);
    PluginProgressSet(UTF8ToString(APluginId), UTF8ToString(AId), UTF8ToString(AText), APercent);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkJobBegin(APluginId, AKey, ATitle: PAnsiChar; AOnCancel: THostMainCallback;
  AUserData: Pointer): Int64; cdecl;
var
  OnCancel: TProc;
begin
  try
    if (APluginId = nil) or (AKey = nil) or (ATitle = nil) then
      Exit(-1);
    OnCancel := nil;
    if Assigned(AOnCancel) then
      OnCancel :=
        procedure
        begin
          AOnCancel(AUserData);
        end;
    PluginJobBegin(UTF8ToString(APluginId), UTF8ToString(AKey), UTF8ToString(ATitle), OnCancel);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkJobUpdate(APluginId, AKey, AText: PAnsiChar; APercent: Int64): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AKey = nil) or (AText = nil) then
      Exit(-1);
    PluginJobUpdate(UTF8ToString(APluginId), UTF8ToString(AKey), UTF8ToString(AText), APercent);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkJobEnd(APluginId, AKey: PAnsiChar): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AKey = nil) then
      Exit(-1);
    PluginJobEnd(UTF8ToString(APluginId), UTF8ToString(AKey));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkProgressEnd(APluginId, AId: PAnsiChar): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AId = nil) then
      Exit(-1);
    PluginProgressEnd(UTF8ToString(APluginId), UTF8ToString(AId));
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkSurfaceOpen(APluginId, ATitle: PAnsiChar; AOnKey: THostSurfaceKeyCallback;
  AOnTick: THostSurfaceTickCallback; AOnClosed: THostSurfaceClosedCallback;
  AUserData: Pointer): Int64; cdecl;
var
  OnKey: TSurfaceKeyCallback;
  OnTick, OnClosed: TProc;
  Handle: Integer;
begin
  try
    if APluginId = nil then
      Exit(-1);
    OnKey := nil;
    OnTick := nil;
    OnClosed := nil;
    if Assigned(AOnKey) then
      OnKey := function(const AKey: string): Boolean
        var
          KeyU: UTF8String;
        begin
          KeyU := UTF8String(AKey);
          Result := AOnKey(AUserData, PAnsiChar(KeyU)) = 1;
        end;
    if Assigned(AOnTick) then
      OnTick := procedure
        begin
          AOnTick(AUserData);
        end;
    if Assigned(AOnClosed) then
      OnClosed := procedure
        begin
          AOnClosed(AUserData);
        end;
    Handle := PluginSurfaceOpen(UTF8ToString(APluginId), UTF8ToString(ATitle), OnKey, OnTick,
      OnClosed);
    if Handle > 0 then
      Result := Handle
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkVfsText(AList: Boolean; APluginId, AUri: PAnsiChar; ACallback: THostVfsTextCallback;
  AUserData: Pointer): Int64;
var
  Done: TPluginVfsTextDone;
begin
  try
    if (APluginId = nil) or (AUri = nil) or not Assigned(ACallback) then
      Exit(-1);
    Done :=
      procedure(AStatus: Integer; const AText: string)
      var
        U: UTF8String;
      begin
        U := UTF8String(AText);
        ACallback(AUserData, AStatus, PAnsiChar(U));
      end;
    if AList then
      Result := PluginVfsList(UTF8ToString(APluginId), UTF8ToString(AUri), Done)
    else
      Result := PluginVfsExists(UTF8ToString(APluginId), UTF8ToString(AUri), Done);
  except
    Result := -1;
  end;
end;

function ThunkVfsList(APluginId, AUri: PAnsiChar; ACallback: THostVfsTextCallback;
  AUserData: Pointer): Int64; cdecl;
begin
  Result := ThunkVfsText(True, APluginId, AUri, ACallback, AUserData);
end;

function ThunkVfsExists(APluginId, AUri: PAnsiChar; ACallback: THostVfsTextCallback;
  AUserData: Pointer): Int64; cdecl;
begin
  Result := ThunkVfsText(False, APluginId, AUri, ACallback, AUserData);
end;

function ThunkVfsRead(APluginId, AUri: PAnsiChar; AMaxBytes: Int64;
  ACallback: THostVfsDataCallback; AUserData: Pointer): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AUri = nil) or not Assigned(ACallback) then
      Exit(-1);
    Result := PluginVfsRead(UTF8ToString(APluginId), UTF8ToString(AUri), AMaxBytes,
      procedure(AStatus: Integer; const AData: TBytes)
      begin
        if Length(AData) > 0 then
          ACallback(AUserData, AStatus, @AData[0], Length(AData))
        else
          ACallback(AUserData, AStatus, nil, 0);
      end);
  except
    Result := -1;
  end;
end;

function ThunkVfsOpen(APluginId, AUri: PAnsiChar; ACallback: THostVfsOpenCallback;
  AUserData: Pointer): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AUri = nil) or not Assigned(ACallback) then
      Exit(-1);
    Result := PluginVfsOpen(UTF8ToString(APluginId), UTF8ToString(AUri),
      procedure(AStatus: Integer; AHandle: Int64)
      begin
        ACallback(AUserData, AStatus, AHandle);
      end);
  except
    Result := -1;
  end;
end;

function ThunkVfsCancel(AJob: Int64): Int64; cdecl;
begin
  try
    Result := PluginVfsCancel('', AJob);
  except
    Result := -1;
  end;
end;

function ThunkVfsSize(AHandle: Int64): Int64; cdecl;
begin
  try
    Result := PluginVfsSize('', AHandle);
  except
    Result := -1;
  end;
end;

function ThunkVfsReadAt(AHandle, AOffset: Int64; ABuf: PByte; ASize: Int64): Int64; cdecl;
begin
  try
    Result := PluginVfsReadAt('', AHandle, AOffset, ABuf, ASize);
  except
    Result := -5;
  end;
end;

function ThunkVfsClose(AHandle: Int64): Int64; cdecl;
begin
  try
    Result := PluginVfsClose('', AHandle);
  except
    Result := -1;
  end;
end;

function ThunkRegisterHighlighter(APluginId, AExtensions: PAnsiChar;
  AHandler: THostHighlightCallback; AUserData: Pointer): Int64; cdecl;
const
  cMaxSpans = 256;
begin
  try
    if (APluginId = nil) or (AExtensions = nil) or not Assigned(AHandler) then
      Exit(-1);
    RegisterHighlighter(UTF8ToString(APluginId), UTF8ToString(AExtensions),
      function(const ALine: string; out ASpans: THighlightSpans): Boolean
      var
        U: UTF8String;
        Buf: array[0..cMaxSpans * 3 - 1] of Integer;
        Map: TArray<Integer>;
        N, I, B, Units, Start, Stop, Filled: Integer;
      begin
        ASpans := nil;
        U := UTF8String(ALine);
        N := Integer(AHandler(AUserData, PAnsiChar(U), @Buf[0], cMaxSpans));
        if N <= 0 then
          Exit(False);
        if N > cMaxSpans then
          N := cMaxSpans;
        // The plugin counts bytes; the program counts UTF-16 characters.
        SetLength(Map, Length(U) + 1);
        Units := 0;
        for B := 0 to Length(U) - 1 do
        begin
          if (Byte(U[B + 1]) and $C0) = $80 then
            Map[B] := Units
          else
          begin
            Map[B] := Units;
            if Byte(U[B + 1]) >= $F0 then
              Inc(Units, 2)
            else
              Inc(Units);
          end;
        end;
        Map[Length(U)] := Units;
        // One allocation for the spans of the line. Growing per span stalls
        // coloring a long line.
        SetLength(ASpans, N);
        Filled := 0;
        for I := 0 to N - 1 do
        begin
          B := Buf[I * 3];
          if (B < 0) or (B >= Length(U)) or (Buf[I * 3 + 1] <= 0) then
            Continue;
          Start := Map[B];
          Stop := Map[Min(B + Buf[I * 3 + 1], Length(U))];
          if Stop <= Start then
            Continue;
          ASpans[Filled].Start := Start;
          ASpans[Filled].Len := Stop - Start;
          ASpans[Filled].Kind := Buf[I * 3 + 2];
          Inc(Filled);
        end;
        SetLength(ASpans, Filled);
        Result := Filled > 0;
      end);
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkSurfaceOpenEx(APluginId, ATitle: PAnsiChar; AMode: Int64;
  AOnKey: THostSurfaceKeyCallback; AOnTick: THostSurfaceTickCallback;
  AOnClosed: THostSurfaceClosedCallback; AOnMouse: THostSurfaceMouseCallback;
  AUserData: Pointer): Int64; cdecl;
var
  OnKey: TSurfaceKeyCallback;
  OnTick, OnClosed: TProc;
  OnMouse: TSurfaceMouseCallback;
  Handle: Integer;
begin
  try
    if APluginId = nil then
      Exit(-1);
    OnKey := nil;
    OnTick := nil;
    OnClosed := nil;
    OnMouse := nil;
    if Assigned(AOnKey) then
      OnKey := function(const AKey: string): Boolean
        var
          KeyU: UTF8String;
        begin
          KeyU := UTF8String(AKey);
          Result := AOnKey(AUserData, PAnsiChar(KeyU)) = 1;
        end;
    if Assigned(AOnTick) then
      OnTick := procedure
        begin
          AOnTick(AUserData);
        end;
    if Assigned(AOnClosed) then
      OnClosed := procedure
        begin
          AOnClosed(AUserData);
        end;
    if Assigned(AOnMouse) then
      OnMouse := function(AKind, AX, AY, AWidth, AHeight, AButton, AExtra, AShift: Integer): Boolean
        begin
          Result := AOnMouse(AUserData, AKind, AX, AY, AWidth, AHeight, AButton, AExtra, AShift) = 1;
        end;
    Handle := PluginSurfaceOpenEx(UTF8ToString(APluginId), UTF8ToString(ATitle), AMode, OnKey,
      OnTick, OnClosed, OnMouse);
    if Handle > 0 then
      Result := Handle
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSurfaceSetFullscreen(AHandle, AOn: Int64): Int64; cdecl;
begin
  try
    if PluginSurfaceSetFullscreen(AHandle, AOn <> 0) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSurfaceGetFullscreen(AHandle: Int64): Int64; cdecl;
begin
  try
    if not SurfaceExists(AHandle) then
      Result := -1
    else if SurfaceFullscreen(AHandle) then
      Result := 1
    else
      Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkSurfaceNativeHandle(AHandle: Int64): Int64; cdecl;
begin
  try
    Result := PluginSurfaceNativeHandle(AHandle);
  except
    Result := 0;
  end;
end;

function ThunkSurfaceSetFrame(AHandle, AWidth, AHeight: Int64; APixels: PByte;
  ALength: Int64): Int64; cdecl;
begin
  try
    if PluginSurfaceSetFrame(AHandle, AWidth, AHeight, APixels, ALength) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSurfaceSetInfo(AHandle: Int64; ATitle, AStatus: PAnsiChar): Int64; cdecl;
begin
  try
    if PluginSurfaceSetInfo(AHandle, UTF8ToString(ATitle), UTF8ToString(AStatus)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSurfaceSetKeyBar(AHandle: Int64; AJson: PAnsiChar): Int64; cdecl;
begin
  try
    if PluginSurfaceSetKeyBar(AHandle, UTF8ToString(AJson)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSurfaceSetTimer(AHandle, AIntervalMs: Int64): Int64; cdecl;
begin
  try
    if PluginSurfaceSetTimer(AHandle, AIntervalMs) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSurfaceClose(AHandle: Int64): Int64; cdecl;
begin
  try
    if PluginSurfaceClose(AHandle) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkOpenExternal(AURI: PAnsiChar): Int64; cdecl;
begin
  try
    if (AURI <> nil) and OpenUriWithSystem(UTF8ToString(AURI)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkOpenDocument(AURI: PAnsiChar; AEdit: Int64): Int64; cdecl;
begin
  try
    if (AURI <> nil) and PluginOpenDocument(UTF8ToString(AURI), AEdit <> 0) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSendKey(AChord: PAnsiChar): Int64; cdecl;
begin
  try
    if (AChord <> nil) and PluginSendKey(UTF8ToString(AChord)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSendText(AText: PAnsiChar): Int64; cdecl;
begin
  try
    if (AText <> nil) and PluginSendText(UTF8ToString(AText)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkRunAction(AAction: PAnsiChar): Int64; cdecl;
begin
  try
    if (AAction <> nil) and PluginRunAction(UTF8ToString(AAction)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkAppState(ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
var
  Json: string;
begin
  try
    if PluginAppState(Json) then
      Result := CopyUtf8Out(Json, ABuf, ABufSize)
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkSetRowDecorations(APluginId, AFolderUri, AJson: PAnsiChar): Int64; cdecl;
var
  Json: string;
begin
  try
    if (APluginId = nil) or (AFolderUri = nil) then
      Exit(-1);
    if AJson <> nil then
      Json := UTF8ToString(AJson)
    else
      Json := '';
    if not RowDecorationsSet(UTF8ToString(APluginId), UTF8ToString(AFolderUri), Json) then
      Exit(-1);
    NotifyPluginChromeChanged;
    Result := 0;
  except
    Result := -1;
  end;
end;

function ThunkExecuteCommand(ACommandId: PAnsiChar): Int64; cdecl;
begin
  try
    if ACommandId = nil then
      Exit(-1);
    if CommandRegistry.TryExecute(UTF8ToString(ACommandId)) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkKeyOwner(AChord, ABuf: PAnsiChar; ABufSize: Int64): Int64; cdecl;
var
  Owner: string;
begin
  try
    if AChord = nil then
      Exit(-1);
    Owner := ChordOwnerName(UTF8ToString(AChord));
    if Owner = '' then
      Exit(0);
    Result := CopyUtf8Out(Owner, ABuf, ABufSize);
  except
    Result := -1;
  end;
end;

function ThunkSetMenuItemEnabled(APluginId, AItemId: PAnsiChar; AEnabled: Int64): Int64; cdecl;
begin
  try
    if (APluginId = nil) or (AItemId = nil) then
      Exit(-1);
    if MenuRegistry.SetMenuItemEnabled(UTF8ToString(APluginId), UTF8ToString(AItemId),
         AEnabled <> 0) then
      Result := 0
    else
      Result := -1;
  except
    Result := -1;
  end;
end;

function ThunkRegisterMenuItem(APluginId, AParentPath, AItemId, ACaption: PAnsiChar;
  AOnClick: THostRegisterMenuItemCallback; AUserData: Pointer; APriority: Int64): Int64; cdecl;
var
  PluginId, ItemId: string;
  Callback: THostRegisterMenuItemCallback;
  UserData: Pointer;
begin
  try
    if (APluginId = nil) or (AParentPath = nil) or (AItemId = nil) or
       (ACaption = nil) or not Assigned(AOnClick) then
      Exit(-1);
    PluginId := UTF8ToString(APluginId);
    ItemId := UTF8ToString(AItemId);
    Callback := AOnClick;
    UserData := AUserData;
    MenuRegistry.RegisterMenuItem(PluginId, UTF8ToString(AParentPath), ItemId,
      UTF8ToString(ACaption),
      procedure
      begin
        // Re-enters the plugin DLL on the main thread, same as a direct
        // menu click would for a built-in TTopMenuAction.
        Callback(UserData);
      end, Integer(APriority));
    Result := 0;
  except
    Result := -1;
  end;
end;

function CollectPluginModules(const APluginDir: string): TArray<string>;
var
  DirFiles: TArray<string>;
  FileName: string;
  Dlls, Wats, Wasms: TList<string>;
  I: Integer;
begin
  Dlls := TList<string>.Create;
  Wats := TList<string>.Create;
  Wasms := TList<string>.Create;
  try
    DirFiles := TDirectory.GetFiles(APluginDir, '*', TSearchOption.soTopDirectoryOnly);
    for FileName in DirFiles do
      if SameText(SafeExtension(FileName), PlatformSharedLibExt) then
        Dlls.Add(FileName)
      else if SameText(SafeExtension(FileName), '.wat') then
        Wats.Add(FileName)
      else if SameText(SafeExtension(FileName), '.wasm') then
        Wasms.Add(FileName);
    SetLength(Result, Dlls.Count + Wats.Count + Wasms.Count);
    I := 0;
    for FileName in Dlls do
    begin
      Result[I] := FileName;
      Inc(I);
    end;
    for FileName in Wats do
    begin
      Result[I] := FileName;
      Inc(I);
    end;
    for FileName in Wasms do
    begin
      Result[I] := FileName;
      Inc(I);
    end;
  finally
    Dlls.Free;
    Wats.Free;
    Wasms.Free;
  end;
end;

function ExtensionKey(const AFileName: string): string;
begin
  Result := LowerCase(SafeExtension(AFileName));
  if (Result <> '') and (Result[1] = '.') then
    Result := Copy(Result, 2, MaxInt);
end;

function ListHasExt(const AExts: TArray<string>; const AKey: string): Boolean;
var
  One, Key: string;
begin
  Result := False;
  if AKey = '' then
    Exit;
  for One in AExts do
  begin
    Key := LowerCase(Trim(One));
    if (Key <> '') and (Key[1] = '.') then
      Key := Copy(Key, 2, MaxInt);
    if Key = AKey then
      Exit(True);
  end;
end;

constructor TPluginLoader.Create;
begin
  inherited Create;
  FLoaded := TList<TLoadedPlugin>.Create;
  FCatalog := TList<TCatalogedPlugin>.Create;
  CommandRegistry.UseUserBindings(GetConfigFilePath('plugin-keys.json'));
end;

destructor TPluginLoader.Destroy;
begin
  UnloadAll;
  PluginSetEventTrigger(nil, nil);
  FCatalog.Free;
  FLoaded.Free;
  inherited Destroy;
end;

procedure TPluginLoader.Log(const AFileName: string; AResult: TPluginLoadResult;
  const AMessage: string);
begin
  if Assigned(FOnLog) then
    FOnLog(AFileName, AResult, AMessage);
end;

function TPluginLoader.IsDisabled(const APluginId: string): Boolean;
var
  Id: string;
begin
  for Id in FDisabled do
    if SameText(Id, APluginId) then
      Exit(True);
  Result := False;
end;

procedure TPluginLoader.SetPluginOrder(const AIds: TArray<string>);
begin
  FOrder := Copy(AIds);
end;

function TPluginLoader.MovePlugin(const APluginId: string; ADelta: Integer): Boolean;
var
  I, J: Integer;
  Ids: TArray<string>;
begin
  Result := False;
  I := -1;
  for J := 0 to FCatalog.Count - 1 do
    if SameText(FCatalog[J].PluginId, APluginId) then
    begin
      I := J;
      Break;
    end;
  if I < 0 then
    Exit;
  J := I + ADelta;
  if (ADelta = 0) or (J < 0) or (J >= FCatalog.Count) then
    Exit;
  FCatalog.Move(I, J);
  SetLength(Ids, FCatalog.Count);
  for J := 0 to FCatalog.Count - 1 do
    Ids[J] := FCatalog[J].PluginId;
  FOrder := Ids;
  ApplyCatalogOrder;
  Result := True;
end;

procedure TPluginLoader.SetDisabledPlugins(const AIds: TArray<string>);
var
  I: Integer;
  E: TCatalogedPlugin;
begin
  FDisabled := Copy(AIds);
  for I := 0 to FCatalog.Count - 1 do
  begin
    E := FCatalog[I];
    E.Disabled := IsDisabled(E.PluginId);
    FCatalog[I] := E;
  end;
end;

function TPluginLoader.DisabledPlugins: TArray<string>;
begin
  Result := Copy(FDisabled);
end;

function TPluginLoader.PluginOverrides(const APluginId: string): TArray<string>;
var
  I: Integer;
begin
  SetLength(Result, 0);
  for I := 0 to FCatalog.Count - 1 do
    if SameText(FCatalog[I].PluginId, APluginId) then
      Exit(Copy(FCatalog[I].Overrides));
end;

function TPluginLoader.IsOverrideGranted(const APluginId: string): Boolean;
begin
  Result := IsOverrideAllowed(APluginId);
end;

function TPluginLoader.OverrideAllowList: TArray<string>;
begin
  Result := Copy(FOverrideAllow);
end;

function TPluginLoader.SetPluginOverrideAllowed(const APluginId: string;
  AAllowed: Boolean): Boolean;
var
  I, J: Integer;
  List: TList<string>;
  E: TCatalogedPlugin;
  WasLoaded: Boolean;
begin
  Result := False;
  for I := 0 to FCatalog.Count - 1 do
    if SameText(FCatalog[I].PluginId, APluginId) then
    begin
      if Length(FCatalog[I].Overrides) = 0 then
        Exit;
      List := TList<string>.Create;
      try
        for J := 0 to High(FOverrideAllow) do
          if not SameText(FOverrideAllow[J], APluginId) then
            List.Add(FOverrideAllow[J]);
        if AAllowed then
          List.Add(FCatalog[I].PluginId);
        FOverrideAllow := List.ToArray;
      finally
        List.Free;
      end;
      WasLoaded := PluginIsLoaded(FCatalog[I].PluginId);
      if WasLoaded then
      begin
        UnloadPlugin(FCatalog[I].PluginId);
        E := FCatalog[I];
        E.Attempted := False;
        FCatalog[I] := E;
        if not FCatalog[I].Disabled then
          EnsureIndex(I);
      end;
      Exit(True);
    end;
end;

function TPluginLoader.IsPluginDisabled(const APluginId: string): Boolean;
begin
  Result := IsDisabled(APluginId);
end;

function TPluginLoader.IsPluginLoaded(const APluginId: string): Boolean;
begin
  Result := PluginIsLoaded(APluginId);
end;

function TPluginLoader.SetPluginEnabled(const APluginId: string; AEnabled: Boolean): Boolean;
var
  I, J: Integer;
  E: TCatalogedPlugin;
  List: TList<string>;
begin
  Result := False;
  for I := 0 to FCatalog.Count - 1 do
    if SameText(FCatalog[I].PluginId, APluginId) then
    begin
      List := TList<string>.Create;
      try
        for J := 0 to High(FDisabled) do
          if not SameText(FDisabled[J], APluginId) then
            List.Add(FDisabled[J]);
        if not AEnabled then
          List.Add(FCatalog[I].PluginId);
        FDisabled := List.ToArray;
      finally
        List.Free;
      end;
      E := FCatalog[I];
      E.Disabled := not AEnabled;
      E.Attempted := False;
      FCatalog[I] := E;
      if AEnabled then
        EnsureIndex(I)
      else
      begin
        UnloadPlugin(E.PluginId);
        if E.Declarative then
        begin
          CommandRegistry.UnregisterPlugin(E.PluginId);
          MenuRegistry.UnregisterPlugin(E.PluginId);
          DriveItems.UnregisterPlugin(E.PluginId);
        end;
      end;
      Exit(True);
    end;
end;

procedure TPluginLoader.SetOverrideAllowList(const AIds: TArray<string>);
begin
  FOverrideAllow := Copy(AIds);
end;

function TPluginLoader.IsOverrideAllowed(const APluginId: string): Boolean;
var
  Id: string;
begin
  for Id in FOverrideAllow do
    if SameText(Id, APluginId) then
      Exit(True);
  Result := False;
end;

procedure TPluginLoader.GrantManifestOverrides(const APluginId: string;
  const AManifest: TPluginManifest);
begin
  if (Length(AManifest.Overrides) > 0) and IsOverrideAllowed(APluginId) then
    GlobalVfsRegistry.GrantOverrides(APluginId, AManifest.Overrides);
end;

function TPluginLoader.BuildHostApiTable: THostApiTable;
begin
  InitHostApiTableCore(Result);
  Result.RegisterVfsScheme := @ThunkRegisterVfsScheme;
  Result.RegisterPanelPlugin := @ThunkRegisterPanelPlugin;
  Result.RegisterKeyBinding := @ThunkRegisterKeyBinding;
  Result.RegisterMenuItem := @ThunkRegisterMenuItem;
  Result.RegisterCommand := @ThunkRegisterCommand;
  Result.RegisterCommandHook := @ThunkRegisterCommandHook;
  Result.ExecuteCommand := @ThunkExecuteCommand;
  Result.RegisterDocumentProvider := @ThunkRegisterDocumentProvider;
  Result.OpenExternal := @ThunkOpenExternal;
  Result.ShowDialog := @ThunkShowDialog;
  Result.RegisterPanelActivate := @ThunkRegisterPanelActivate;
  Result.SetCommandCaption := @ThunkSetCommandCaption;
  Result.SetStatusSegment := @ThunkSetStatusSegment;
  Result.RegisterSettings := @ThunkRegisterSettings;
  Result.GetSetting := @ThunkGetSetting;
  Result.SetSetting := @ThunkSetSetting;
  Result.SurfaceOpen := @ThunkSurfaceOpen;
  Result.SurfaceSetFrame := @ThunkSurfaceSetFrame;
  Result.SurfaceSetInfo := @ThunkSurfaceSetInfo;
  Result.SurfaceSetTimer := @ThunkSurfaceSetTimer;
  Result.SurfaceClose := @ThunkSurfaceClose;
  Result.HostInfo := @ThunkHostInfo;
  Result.DocInfo := @ThunkDocInfo;
  Result.DocGetText := @ThunkDocGetText;
  Result.DocReplace := @ThunkDocReplace;
  Result.DocSetCursor := @ThunkDocSetCursor;
  Result.PanelInfo := @ThunkPanelInfo;
  Result.PanelGoto := @ThunkPanelGoto;
  Result.PanelRefresh := @ThunkPanelRefresh;
  Result.ClipboardGet := @ThunkClipboardGet;
  Result.ClipboardSet := @ThunkClipboardSet;
  Result.ShowMessage := @ThunkShowMessage;
  Result.Subscribe := @ThunkSubscribe;
  Result.PanelList := @ThunkPanelList;
  Result.PanelSetCursor := @ThunkPanelSetCursor;
  Result.PanelSelect := @ThunkPanelSelect;
  Result.DocSetSelection := @ThunkDocSetSelection;
  Result.DocLine := @ThunkDocLine;
  Result.PostToMain := @ThunkPostToMain;
  Result.ProgressSet := @ThunkProgressSet;
  Result.ProgressEnd := @ThunkProgressEnd;
  Result.JobBegin := @ThunkJobBegin;
  Result.JobUpdate := @ThunkJobUpdate;
  Result.JobEnd := @ThunkJobEnd;
  Result.SurfaceOpenEx := @ThunkSurfaceOpenEx;
  Result.SurfaceSetFullscreen := @ThunkSurfaceSetFullscreen;
  Result.SurfaceNativeHandle := @ThunkSurfaceNativeHandle;
  Result.RegisterHighlighter := @ThunkRegisterHighlighter;
  Result.VfsList := @ThunkVfsList;
  Result.VfsExists := @ThunkVfsExists;
  Result.VfsRead := @ThunkVfsRead;
  Result.VfsOpen := @ThunkVfsOpen;
  Result.VfsSize := @ThunkVfsSize;
  Result.VfsReadAt := @ThunkVfsReadAt;
  Result.VfsClose := @ThunkVfsClose;
  Result.VfsCancel := @ThunkVfsCancel;
  Result.SurfaceGetFullscreen := @ThunkSurfaceGetFullscreen;
  Result.Translate := @ThunkTranslate;
  Result.RegisterDriveItem := @ThunkRegisterDriveItem;
  Result.RegisterVfsSchemeV2 := @ThunkRegisterVfsSchemeV2;
  Result.SetPanelFBar := @ThunkSetPanelFBar;
  Result.SetStatusSegmentStyled := @ThunkSetStatusSegmentStyled;
  Result.OpenDocument := @ThunkOpenDocument;
  Result.SetRowDecorations := @ThunkSetRowDecorations;
  Result.SendKey := @ThunkSendKey;
  Result.SendText := @ThunkSendText;
  Result.RunAction := @ThunkRunAction;
  Result.AppState := @ThunkAppState;
  Result.SetMenuItemEnabled := @ThunkSetMenuItemEnabled;
  Result.KeyOwner := @ThunkKeyOwner;
  Result.RegisterPanelColumns := @ThunkRegisterPanelColumns;
  Result.SetPanelColumnValues := @ThunkSetPanelColumnValues;
  Result.RegisterSaver := @ThunkRegisterSaver;
  Result.SaverGetSettings := @ThunkSaverGetSettings;
  Result.SaverSetSettings := @ThunkSaverSetSettings;
  Result.RegisterService := @HostRegisterService;
  Result.ServiceReply := @HostServiceReply;
  Result.ServiceNotify := @HostServiceNotify;
  Result.CallService := @HostCallService;
  Result.CallServiceAsync := @HostCallServiceAsync;
  Result.ServiceStatus := @HostServiceStatus;
  Result.CancelService := @HostCancelService;
  Result.SurfaceSetKeyBar := @ThunkSurfaceSetKeyBar;
  Result.ShowDialogLive := @ThunkShowDialogLive;
  Result.RenameBatch := @ThunkRenameBatch;
  Result.RenameUndo := @ThunkRenameUndo;
  Result.EditText := @ThunkEditText;
end;

function TPluginLoader.TryLoadOne(const AFileName, APluginId: string): Boolean;
var
  Module: NativeUInt;
  GetAbiVersion: TPluginGetAbiVersionFn;
  InitFn: TPluginInitFn;
  ShutdownFn: TPluginShutdownProc;
  AbiVersion: Int64;
  HostApi: PHostApiTable;
  InitResult: Int64;
  Loaded: TLoadedPlugin;
  Manifest: TPluginManifest;
begin
  Result := False;

  if TryReadPluginManifest(ExtractFileDir(AFileName), Manifest) then
  begin
    if Manifest.HasAbi and not IsSupportedPluginAbi(Manifest.AbiVersion) then
    begin
      Log(AFileName, plrAbiMismatch,
        Format('plugin.json abi %d is outside host range %d..%d', [Manifest.AbiVersion, cPluginMinAbiVersion, cPluginAbiVersion]));
      Exit;
    end;
  end;

  Module := PlatformLoadLibrary(AFileName);
  if Module = 0 then
  begin
    Log(AFileName, plrLoadLibraryFailed,
      Format('LoadLibrary failed (%s)', [PlatformLibraryError]));
    Exit;
  end;

  GetAbiVersion := TPluginGetAbiVersionFn(PlatformGetProc(Module, 'mtn_plugin_get_abi_version'));
  InitFn := TPluginInitFn(PlatformGetProc(Module, 'mtn_plugin_init'));
  ShutdownFn := TPluginShutdownProc(PlatformGetProc(Module, 'mtn_plugin_shutdown'));
  if not Assigned(GetAbiVersion) or not Assigned(InitFn) or not Assigned(ShutdownFn) then
  begin
    Log(AFileName, plrSkippedHelperDll,
      'No mtn_plugin_* exports (helper DLL)');
    PlatformFreeLibrary(Module);
    Exit;
  end;

  try
    AbiVersion := GetAbiVersion();
  except
    on E: Exception do
    begin
      Log(AFileName, plrAbiMismatch, 'mtn_plugin_get_abi_version raised: ' + E.Message);
      PlatformFreeLibrary(Module);
      Exit;
    end;
  end;

  if not IsSupportedPluginAbi(AbiVersion) then
  begin
    Log(AFileName, plrAbiMismatch,
      Format('Plugin ABI version %d is outside host range %d..%d', [AbiVersion, cPluginMinAbiVersion, cPluginAbiVersion]));
    PlatformFreeLibrary(Module);
    Exit;
  end;

  GrantManifestOverrides(APluginId, Manifest);
  PluginPermissionsDeclare(APluginId, Manifest.Permissions);
  PluginSetResources(APluginId, ExtractFileDir(AFileName), Manifest.ResourceVersion);
  New(HostApi);
  HostApi^ := BuildHostApiTable;
  try
    InitResult := InitFn(HostApi);
  except
    on E: Exception do
    begin
      Dispose(HostApi);
      Log(AFileName, plrInitFailed, 'mtn_plugin_init raised: ' + E.Message);
      PlatformFreeLibrary(Module);
      Exit;
    end;
  end;

  if InitResult <> 0 then
  begin
    Dispose(HostApi);
    Log(AFileName, plrInitFailed, Format('mtn_plugin_init returned %d', [InitResult]));
    PlatformFreeLibrary(Module);
    Exit;
  end;

  Loaded.PluginId := APluginId;
  Loaded.Kind := lpkNative;
  Loaded.ModuleHandle := Module;
  Loaded.WasmInst := nil;
  Loaded.Shutdown := ShutdownFn;
  Loaded.SetSecret := TPluginSetSecretFn(PlatformGetProc(Module, 'mtn_plugin_set_secret'));
  Loaded.HostApi := HostApi;
  Loaded.KeepLoaded := Manifest.KeepLoaded;
  FLoaded.Add(Loaded);
  RegisterManifestArchiveExtensions(APluginId, Manifest);
  Log(AFileName, plrLoaded, 'OK');
  Result := True;
end;

function TPluginLoader.TryLoadOneWasm(const AFileName, APluginId: string): Boolean;
var
  Inst: TWasmPluginInstance;
  EngineErr, Err: string;
  Loaded: TLoadedPlugin;
  Manifest: TPluginManifest;
begin
  Result := False;

  if TryReadPluginManifest(ExtractFileDir(AFileName), Manifest) then
  begin
    if Manifest.HasAbi and not IsSupportedPluginAbi(Manifest.AbiVersion) then
    begin
      Log(AFileName, plrAbiMismatch,
        Format('plugin.json abi %d is outside host range %d..%d', [Manifest.AbiVersion, cPluginMinAbiVersion, cPluginAbiVersion]));
      Exit;
    end;
  end;

  if not EnsureWasmEngine(EngineErr) then
  begin
    Log(AFileName, plrSkippedNoRuntime, EngineErr);
    Exit;
  end;

  GrantManifestOverrides(APluginId, Manifest);
  PluginPermissionsDeclare(APluginId, Manifest.Permissions);
  PluginSetResources(APluginId, ExtractFileDir(AFileName), Manifest.ResourceVersion);
  Inst := TWasmPluginInstance.Create(APluginId);
  Inst.Wasi := Manifest.Wasi;
  Inst.MemoryMib := Manifest.MemoryMib;
  if not Inst.LoadFromFile(AFileName, Err) then
  begin
    Inst.Free;
    Log(AFileName, plrInitFailed, Err);
    Exit;
  end;
  if not Inst.InitPlugin(Err) then
  begin
    Inst.Free;
    if Pos('export missing', Err) > 0 then
      Log(AFileName, plrMissingExports, Err)
    else if Pos('ABI version', Err) > 0 then
      Log(AFileName, plrAbiMismatch, Err)
    else
      Log(AFileName, plrInitFailed, Err);
    Exit;
  end;

  Loaded.PluginId := APluginId;
  Loaded.Kind := lpkWasm;
  Loaded.ModuleHandle := 0;
  Loaded.WasmInst := Inst;
  Loaded.Shutdown := nil;
  Loaded.SetSecret := nil;
  Loaded.HostApi := nil;
  Loaded.KeepLoaded := False;
  FLoaded.Add(Loaded);
  RegisterManifestArchiveExtensions(APluginId, Manifest);
  Log(AFileName, plrLoaded, 'OK (wasm)');
  Result := True;
end;

function TPluginLoader.LoadedPluginIds: TArray<string>;
var
  I: Integer;
begin
  SetLength(Result, FLoaded.Count);
  for I := 0 to FLoaded.Count - 1 do
    Result[I] := FLoaded[I].PluginId;
end;

function TPluginLoader.TrySetSecret(const APluginId, AKey, AValue: string): Boolean;
var
  I: Integer;
  KeyU, ValU: UTF8String;
  EmptyZ: AnsiChar;
  ValPtr: PAnsiChar;
begin
  Result := False;
  if (APluginId = '') or (AKey = '') then
    Exit;
  EmptyZ := #0;
  KeyU := UTF8String(AKey);
  if AValue = '' then
    ValPtr := @EmptyZ
  else
  begin
    ValU := UTF8String(AValue);
    ValPtr := PAnsiChar(ValU);
  end;
  for I := 0 to FLoaded.Count - 1 do
    if SameText(FLoaded[I].PluginId, APluginId) and Assigned(FLoaded[I].SetSecret) then
      Exit(FLoaded[I].SetSecret(PAnsiChar(KeyU), ValPtr) = 0);
end;

function TPluginLoader.TryClearSecret(const APluginId, AKey: string): Boolean;
var
  I: Integer;
  KeyU: UTF8String;
begin
  Result := False;
  if (APluginId = '') or (AKey = '') then
    Exit;
  KeyU := UTF8String(AKey);
  for I := 0 to FLoaded.Count - 1 do
    if SameText(FLoaded[I].PluginId, APluginId) and Assigned(FLoaded[I].SetSecret) then
      Exit(FLoaded[I].SetSecret(PAnsiChar(KeyU), nil) = 0);
end;

function TPluginLoader.PluginIsLoaded(const APluginId: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to FLoaded.Count - 1 do
    if SameText(FLoaded[I].PluginId, APluginId) then
      Exit(True);
end;

function TPluginLoader.EnsureIndex(AIndex: Integer): Boolean;
var
  E: TCatalogedPlugin;
  FileName: string;
begin
  if (AIndex < 0) or (AIndex >= FCatalog.Count) then
    Exit(False);
  E := FCatalog[AIndex];
  if E.Disabled then
    Exit(False);
  if PluginIsLoaded(E.PluginId) then
    Exit(True);
  // A nested resolve from inside mtn_plugin_init must not start a second load.
  if E.Attempted or FEnsuring then
    Exit(False);
  E.Attempted := True;
  FCatalog[AIndex] := E;
  FEnsuring := True;
  try
    for FileName in E.Files do
      if SameText(SafeExtension(FileName), PlatformSharedLibExt) then
        TryLoadOne(FileName, E.PluginId)
      else
        TryLoadOneWasm(FileName, E.PluginId);
  finally
    FEnsuring := False;
  end;
  Result := PluginIsLoaded(E.PluginId);
  if E.Declarative then
  begin
    CommandRegistry.ReconcilePlugin(E.PluginId);
    MenuRegistry.ReconcilePlugin(E.PluginId);
    DriveItems.ReconcilePlugin(E.PluginId);
  end;
  RefreshEventTriggers;
end;

function TPluginLoader.EnsureById(const APluginId: string): Boolean;
var
  I: Integer;
begin
  for I := 0 to FCatalog.Count - 1 do
    if SameText(FCatalog[I].PluginId, APluginId) then
      Exit(EnsureIndex(I));
  Result := False;
end;

// Builds the menu items, commands and chords a declarative plugin lists in its
// manifest; using one of them loads the plugin.
procedure TPluginLoader.DeclareRegistrations(const AEntry: TCatalogedPlugin);
var
  Cmd: TManifestCommand;
  Item: TManifestMenuItem;
  Drive: TManifestDriveItem;
  Id, Locale: string;
begin
  Id := AEntry.PluginId;
  Locale := CurrentLocale;
  CommandRegistry.DeclarePlugin(Id,
    function: Boolean
    begin
      Result := EnsureById(Id);
    end, AEntry.Manifest.OpenRegistrations);
  MenuRegistry.DeclarePlugin(Id, AEntry.Manifest.OpenRegistrations);
  DriveItems.DeclarePlugin(Id, AEntry.Manifest.OpenRegistrations);
  // An entry whose "when" does not hold is not declared, so the plugin cannot register it either.
  for Cmd in AEntry.Manifest.Commands do
    if ManifestConditionHolds(Cmd.When) then
      CommandRegistry.DeclareCommand(Id, Cmd.Id,
        LocalizedText(Cmd.LabelLocales, Cmd.LabelTexts, Locale), Cmd.Key);
  for Item in AEntry.Manifest.MenuItems do
    if ManifestConditionHolds(Item.When) then
      MenuRegistry.DeclareMenuItem(Id, Item.Parent, Item.Id,
        LocalizedText(Item.CaptionLocales, Item.CaptionTexts, Locale), Item.Priority);
  for Drive in AEntry.Manifest.DriveItems do
    if ManifestConditionHolds(Drive.When) then
      DriveItems.DeclareItem(Id, Drive.Id,
        LocalizedText(Drive.CaptionLocales, Drive.CaptionTexts, Locale), Drive.Uri, Drive.Priority);
end;

// The menu items and commands whose "when" names the panel context are hidden
// and do not run outside it (uPluginContext).
procedure DeclareEntryConditions(const APluginId: string; const AManifest: TPluginManifest);
var
  Cmd: TManifestCommand;
  Item: TManifestMenuItem;
begin
  for Cmd in AManifest.Commands do
    SetPluginEntryCondition(APluginId, pekCommand, Cmd.Id, Cmd.When.Context);
  for Item in AManifest.MenuItems do
    SetPluginEntryCondition(APluginId, pekMenuItem, Item.Id, Item.When.Context);
end;

// Plugins named in FOrder come first, in that order; the others keep their
// folder order after them.
procedure TPluginLoader.SortCatalogByOrder;
var
  Sorted: TList<TCatalogedPlugin>;
  Taken: TArray<Boolean>;
  Id: string;
  I: Integer;
begin
  if Length(FOrder) = 0 then
    Exit;
  Sorted := TList<TCatalogedPlugin>.Create;
  try
    SetLength(Taken, FCatalog.Count);
    for Id in FOrder do
      for I := 0 to FCatalog.Count - 1 do
        if not Taken[I] and SameText(FCatalog[I].PluginId, Id) then
        begin
          Taken[I] := True;
          Sorted.Add(FCatalog[I]);
          Break;
        end;
    for I := 0 to FCatalog.Count - 1 do
      if not Taken[I] then
        Sorted.Add(FCatalog[I]);
    FCatalog.Clear;
    FCatalog.AddRange(Sorted);
  finally
    Sorted.Free;
  end;
end;

// Registries ask plugins of equal priority in the catalog order, also those
// registered before the order changed.
procedure TPluginLoader.ApplyCatalogOrder;
begin
  SetPluginRanks(CatalogPluginIds);
  CommandRegistry.ApplyPluginOrder;
  DocumentProviders.ApplyPluginOrder;
  GlobalVfsRegistry.ApplyPluginOrder;
  PanelPluginRegistry.ApplyPluginOrder;
  ServiceRegistry.ApplyPluginOrder;
end;

procedure TPluginLoader.CatalogPlugins(const ADir: string);
var
  PluginDir, PluginId, Scheme: string;
  I: Integer;
  E: TCatalogedPlugin;
  Manifest: TPluginManifest;
begin
  for I := 0 to FCatalog.Count - 1 do
    if FCatalog[I].Declarative then
    begin
      CommandRegistry.ForgetDeclared(FCatalog[I].PluginId);
      MenuRegistry.ForgetDeclared(FCatalog[I].PluginId);
      DriveItems.ForgetDeclared(FCatalog[I].PluginId);
    end;
  FCatalog.Clear;
  FAllEnsured := False;
  ForgetPluginEntryConditions('');
  if not TDirectory.Exists(ADir) then
    Exit;
  for PluginDir in TDirectory.GetDirectories(ADir, '*', TSearchOption.soTopDirectoryOnly) do
  begin
    PluginId := SafeFileName(PluginDir);
    E.PluginId := PluginId;
    E.Files := CollectPluginModules(PluginDir);
    E.Attempted := PluginIsLoaded(PluginId);
    E.Disabled := IsDisabled(PluginId);
    E.LoadAtStart := False;
    E.Declarative := False;
    E.Manifest := Default(TPluginManifest);
    SetLength(E.Overrides, 0);
    SetLength(E.HighlightExtensions, 0);
    SetLength(E.DocumentExtensions, 0);
    if TryReadPluginManifest(PluginDir, Manifest) then
    begin
      E.DocumentExtensions := Manifest.DocumentExtensions;
      E.Declarative := Manifest.Declarative;
      E.Manifest := Manifest;
      E.Schemes := Manifest.Schemes;
      if not E.Disabled then
        for Scheme in Manifest.QuickViewSchemes do
          RegisterQuickViewScheme(Scheme);
      E.ArchiveExtensions := Manifest.ArchiveExtensions;
      E.HighlightExtensions := Manifest.HighlightExtensions;
      E.Overrides := Manifest.Overrides;
      DeclareEntryConditions(PluginId, Manifest);
      PluginPermissionsDeclare(PluginId, Manifest.Permissions);
      E.LoadAtStart := (Manifest.Startup and
        (not Manifest.HasStartupWhen or ManifestConditionHolds(Manifest.StartupWhen))) or
        ((Length(Manifest.Overrides) > 0) and IsOverrideAllowed(PluginId));
    end
    else
    begin
      SetLength(E.Schemes, 0);
      SetLength(E.ArchiveExtensions, 0);
      PluginPermissionsDeclare(PluginId, nil);
    end;
    FCatalog.Add(E);
  end;
  SortCatalogByOrder;
  ApplyCatalogOrder;
  for I := 0 to FCatalog.Count - 1 do
    if FCatalog[I].Declarative and not FCatalog[I].Disabled then
      DeclareRegistrations(FCatalog[I]);
  for I := 0 to FCatalog.Count - 1 do
    if FCatalog[I].LoadAtStart and not FCatalog[I].Disabled then
      EnsureIndex(I);
  RefreshEventTriggers;
end;

// A plugin that is still unloaded and lists "activateOn" gets loaded by the event it
// names; the hook is dropped once no such plugin is left.
procedure TPluginLoader.RefreshEventTriggers;
var
  Topics: TArray<string>;
  I, J: Integer;
begin
  for I := 0 to FCatalog.Count - 1 do
    if not FCatalog[I].Disabled and not FCatalog[I].Attempted and
       not PluginIsLoaded(FCatalog[I].PluginId) then
      for J := 0 to High(FCatalog[I].Manifest.ActivateOn) do
        if not TArray.Contains<string>(Topics, FCatalog[I].Manifest.ActivateOn[J].Event) then
          Topics := Topics + [FCatalog[I].Manifest.ActivateOn[J].Event];
  if Length(Topics) = 0 then
    PluginSetEventTrigger(nil, nil)
  else
    PluginSetEventTrigger(Topics,
      procedure(const ATopic, APayloadJson: string)
      begin
        HandleTriggerEvent(ATopic, APayloadJson);
      end);
end;

procedure TPluginLoader.HandleTriggerEvent(const ATopic, APayloadJson: string);
var
  I, J: Integer;
  Uri: string;
  Payload: TJSONValue;
  Hit: Boolean;
  Wanted: TArray<Integer>;
begin
  if FEnsuring then
    Exit;
  Uri := '';
  Payload := nil;
  try
    for I := 0 to FCatalog.Count - 1 do
    begin
      if FCatalog[I].Disabled or FCatalog[I].Attempted or PluginIsLoaded(FCatalog[I].PluginId) then
        Continue;
      Hit := False;
      for J := 0 to High(FCatalog[I].Manifest.ActivateOn) do
        if SameText(FCatalog[I].Manifest.ActivateOn[J].Event, ATopic) then
        begin
          if FCatalog[I].Manifest.ActivateOn[J].DirHas = '' then
            Hit := True
          else
          begin
            if Payload = nil then
            begin
              Payload := TJSONObject.ParseJSONValue(APayloadJson);
              if Payload is TJSONObject then
                TJSONObject(Payload).TryGetValue<string>('uri', Uri);
            end;
            Hit := Hit or FolderChainHas(Uri, FCatalog[I].Manifest.ActivateOn[J].DirHas);
          end;
        end;
      if Hit then
        Wanted := Wanted + [I];
    end;
  finally
    Payload.Free;
  end;
  for I in Wanted do
    EnsureIndex(I);
  if Length(Wanted) > 0 then
    RefreshEventTriggers;
end;

function TPluginLoader.EnsureScheme(const AScheme: string): Boolean;
var
  I, J: Integer;
  Scheme: string;
begin
  Result := False;
  if FEnsuring then
    Exit;
  Scheme := LowerCase(Trim(AScheme));
  if Scheme = '' then
    Exit;
  for I := 0 to FCatalog.Count - 1 do
    for J := 0 to High(FCatalog[I].Schemes) do
      if FCatalog[I].Schemes[J] = Scheme then
        Exit(EnsureIndex(I));
end;

function TPluginLoader.IsSchemeDisabled(const AScheme: string): Boolean;
var
  I: Integer;
  Scheme: string;
begin
  Result := False;
  for I := 0 to FCatalog.Count - 1 do
    for Scheme in FCatalog[I].Schemes do
      if SameText(Scheme, AScheme) then
      begin
        if not FCatalog[I].Disabled then
          Exit(False);
        Result := True;
      end;
end;

function TPluginLoader.PluginIdForScheme(const AScheme: string): string;
var
  I, J: Integer;
  Scheme: string;
begin
  Result := '';
  Scheme := LowerCase(Trim(AScheme));
  if Scheme = '' then
    Exit;
  for I := 0 to FCatalog.Count - 1 do
    if not FCatalog[I].Disabled then
      for J := 0 to High(FCatalog[I].Schemes) do
        if FCatalog[I].Schemes[J] = Scheme then
          Exit(FCatalog[I].PluginId);
end;

function TPluginLoader.EnsureArchiveExtension(const AFileName: string): Boolean;
var
  I: Integer;
  Key: string;
begin
  Result := False;
  if FEnsuring then
    Exit;
  Key := ExtensionKey(AFileName);
  if Key = '' then
    Exit;
  for I := 0 to FCatalog.Count - 1 do
    if ListHasExt(FCatalog[I].ArchiveExtensions, Key) then
      Exit(EnsureIndex(I));
end;

function TPluginLoader.EnsureDocumentFile(const AFileName: string): Boolean;
var
  I: Integer;
  Key: string;
begin
  Result := False;
  if FEnsuring or (AFileName = '') then
    Exit;
  Key := ExtensionKey(AFileName);
  if Key = '' then
    Exit;
  for I := 0 to FCatalog.Count - 1 do
    if ListHasExt(FCatalog[I].DocumentExtensions, Key) and EnsureIndex(I) then
      Result := True;
end;

function TPluginLoader.EnsureService(const AName: string): Boolean;
var
  I, J: Integer;
  Name: string;
begin
  Result := False;
  Name := LowerCase(Trim(AName));
  if FEnsuring or (Name = '') then
    Exit;
  for I := 0 to FCatalog.Count - 1 do
    for J := 0 to High(FCatalog[I].Manifest.Services) do
      if FCatalog[I].Manifest.Services[J] = Name then
      begin
        if EnsureIndex(I) then
          Result := True;
        Break;
      end;
end;

procedure TPluginLoader.ServiceProviderPlugins(const AName: string;
  out AIds, ANames: TArray<string>);
var
  I, J: Integer;
  Name: string;
begin
  SetLength(AIds, 0);
  SetLength(ANames, 0);
  Name := LowerCase(Trim(AName));
  for I := 0 to FCatalog.Count - 1 do
  begin
    if FCatalog[I].Disabled then
      Continue;
    for J := 0 to High(FCatalog[I].Manifest.Services) do
      if FCatalog[I].Manifest.Services[J] = Name then
      begin
        SetLength(AIds, Length(AIds) + 1);
        SetLength(ANames, Length(ANames) + 1);
        AIds[High(AIds)] := FCatalog[I].PluginId;
        ANames[High(ANames)] := FCatalog[I].Manifest.Name;
        Break;
      end;
  end;
end;

function TPluginLoader.ServiceDeclaredCapabilities(const AName,
  APluginId: string): TArray<string>;
var
  I, J: Integer;
  Name: string;
begin
  SetLength(Result, 0);
  Name := LowerCase(Trim(AName));
  for I := 0 to FCatalog.Count - 1 do
    if SameText(FCatalog[I].PluginId, APluginId) then
    begin
      for J := 0 to High(FCatalog[I].Manifest.ServiceCapabilities) do
        if FCatalog[I].Manifest.ServiceCapabilities[J].Service = Name then
          Exit(FCatalog[I].Manifest.ServiceCapabilities[J].Capabilities);
      Exit;
    end;
end;

function TPluginLoader.EnsureHighlightFile(const AFileName: string): Boolean;
var
  I: Integer;
  Key, Name: string;
begin
  Result := False;
  if FEnsuring or (AFileName = '') then
    Exit;
  Key := ExtensionKey(AFileName);
  Name := LowerCase(ExtractFileName(AFileName));
  for I := 0 to FCatalog.Count - 1 do
    if ListHasExt(FCatalog[I].HighlightExtensions, Key) or
       ListHasExt(FCatalog[I].HighlightExtensions, Name) then
      Exit(EnsureIndex(I));
end;

procedure TPluginLoader.EnsureAll;
var
  I: Integer;
begin
  if FAllEnsured or FEnsuring then
    Exit;
  for I := 0 to FCatalog.Count - 1 do
    if not FCatalog[I].Declarative then
      EnsureIndex(I);
  FAllEnsured := True;
end;

procedure TPluginLoader.EnsureEvery;
var
  I: Integer;
begin
  if FEnsuring then
    Exit;
  for I := 0 to FCatalog.Count - 1 do
    EnsureIndex(I);
end;

function TPluginLoader.CatalogPluginIds: TArray<string>;
var
  I: Integer;
begin
  SetLength(Result, FCatalog.Count);
  for I := 0 to FCatalog.Count - 1 do
    Result[I] := FCatalog[I].PluginId;
end;

procedure TPluginLoader.LoadPluginsFrom(const ADir: string);
var
  PluginDir, FileName, PluginId: string;
  Modules: TArray<string>;
begin
  if not TDirectory.Exists(ADir) then
    Exit;
  for PluginDir in TDirectory.GetDirectories(ADir, '*', TSearchOption.soTopDirectoryOnly) do
  begin
    PluginId := SafeFileName(PluginDir);
    if IsDisabled(PluginId) then
      Continue;
    // dll, then wat, then wasm - same order as before the single scan.
    Modules := CollectPluginModules(PluginDir);
    for FileName in Modules do
      if SameText(SafeExtension(FileName), PlatformSharedLibExt) then
        TryLoadOne(FileName, PluginId)
      else
        TryLoadOneWasm(FileName, PluginId);
  end;
end;

procedure TPluginLoader.UnloadAt(AIndex: Integer);
begin
  // Drop registry entries before FreeLibrary so new resolves cannot call
  // into a module that is about to disappear.
  UnregisterSavers(FLoaded[AIndex].PluginId);
  PluginServicesUnregister(FLoaded[AIndex].PluginId);
  KeymapRegistry.UnregisterPlugin(FLoaded[AIndex].PluginId);
  CommandRegistry.UnregisterPlugin(FLoaded[AIndex].PluginId);
  DocumentProviders.UnregisterPlugin(FLoaded[AIndex].PluginId);
  PluginUiUnregister(FLoaded[AIndex].PluginId);
  PluginSurfaceUnregister(FLoaded[AIndex].PluginId);
  PluginEventsUnregister(FLoaded[AIndex].PluginId);
  PluginVfsStreamsRelease(FLoaded[AIndex].PluginId);
  UnregisterHighlighter(FLoaded[AIndex].PluginId);
  PluginChrome.UnregisterPlugin(FLoaded[AIndex].PluginId);
  RowDecorationsClearPlugin(FLoaded[AIndex].PluginId);
  RemovePluginColumns(FLoaded[AIndex].PluginId);
  NotifyPluginChromeChanged;
  DriveItems.UnregisterPlugin(FLoaded[AIndex].PluginId);
  PluginSettings.UnregisterPlugin(FLoaded[AIndex].PluginId);
  MenuRegistry.UnregisterPlugin(FLoaded[AIndex].PluginId);
  GlobalVfsRegistry.UnregisterPlugin(FLoaded[AIndex].PluginId);
  PanelPluginRegistry.UnregisterPlugin(FLoaded[AIndex].PluginId);
  try
    if FLoaded[AIndex].Kind = lpkWasm then
    begin
      if FLoaded[AIndex].WasmInst <> nil then
      begin
        FLoaded[AIndex].WasmInst.ShutdownPlugin;
        FLoaded[AIndex].WasmInst.Free;
      end;
    end
    else if Assigned(FLoaded[AIndex].Shutdown) then
      FLoaded[AIndex].Shutdown();
  except
    // A misbehaving plugin's shutdown must not block unloading the rest.
  end;
  if FLoaded[AIndex].HostApi <> nil then
    Dispose(FLoaded[AIndex].HostApi);
  if (FLoaded[AIndex].ModuleHandle <> 0) and not FLoaded[AIndex].KeepLoaded then
{$IFNDEF MSWINDOWS}
    // A Delphi library cannot be closed and opened again in one process (the
    // second dlopen crashes): while reloading, it stays mapped and is
    // initialised again through its entry point.
    if not FReloading then
{$ENDIF}
      PlatformFreeLibrary(FLoaded[AIndex].ModuleHandle);
end;

procedure TPluginLoader.UnloadPlugin(const APluginId: string);
var
  I: Integer;
begin
  for I := FLoaded.Count - 1 downto 0 do
    if SameText(FLoaded[I].PluginId, APluginId) then
    begin
      UnloadAt(I);
      FLoaded.Delete(I);
    end;
end;

procedure TPluginLoader.ReloadLoadedPlugins;
var
  Ids: TArray<string>;
  Id: string;
  I: Integer;
  E: TCatalogedPlugin;
begin
  Ids := nil;
  for I := 0 to FLoaded.Count - 1 do
    Ids := Ids + [FLoaded[I].PluginId];
  FReloading := True;
  try
    for Id in Ids do
      UnloadPlugin(Id);
  finally
    FReloading := False;
  end;
  for I := 0 to FCatalog.Count - 1 do
    if TArray.IndexOf<string>(Ids, FCatalog[I].PluginId) >= 0 then
    begin
      E := FCatalog[I];
      E.Attempted := False;
      FCatalog[I] := E;
      if not FCatalog[I].Disabled then
        EnsureIndex(I);
    end;
  // Plugins that stayed unloaded show the manifest texts of the new language.
  for I := 0 to FCatalog.Count - 1 do
    if FCatalog[I].Declarative and not FCatalog[I].Disabled and
       not PluginIsLoaded(FCatalog[I].PluginId) then
      DeclareRegistrations(FCatalog[I]);
  RefreshEventTriggers;
end;

procedure TPluginLoader.UnloadAll;
var
  I: Integer;
  E: TCatalogedPlugin;
begin
  for I := FLoaded.Count - 1 downto 0 do
    UnloadAt(I);
  FLoaded.Clear;
  for I := 0 to FCatalog.Count - 1 do
  begin
    E := FCatalog[I];
    E.Attempted := False;
    FCatalog[I] := E;
  end;
  FAllEnsured := False;
  RefreshEventTriggers;
end;

var
  GPluginLoader: TPluginLoader;

function PluginLoader: TPluginLoader;
begin
  if GPluginLoader = nil then
    GPluginLoader := TPluginLoader.Create;
  Result := GPluginLoader;
end;

initialization

finalization
  FreeAndNil(GPluginLoader);

end.

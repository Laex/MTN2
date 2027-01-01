unit uPanelColumns;

{ Dual Panel column display modes (FAR-like brief/size/date/full/...).
  Host picks mode per panel; row model already holds full metadata.
  Column-header click sorts via SortPanelRows / HitPanelSortColumn.
  Name/extension keys use numeric (natural) compare so file2 < file10. }

interface

uses
  System.SysUtils, System.Math,
  uDualPanelTypes, uDisplaySettings;

type
  /// <summary>One resolved pcmCustom column: header text, cell width, and
  /// the sort key a header click on it should activate.</summary>
  TCustomColumnDef = record
    Title: string;
    Width: Integer;
    /// <summary>pscNone: a click on the header sorts nothing (a plugin column that
    /// is not sortable). pscPlugin: the plugin column named by PluginId.</summary>
    SortCol: TPanelSortColumn;
    PluginId: string;
    AlignRight: Boolean;
  end;
  TCustomColumnDefs = TArray<TCustomColumnDef>;

const
  /// <summary>Narrowest the Name column may get before trailing columns are dropped.</summary>
  cMinPanelNameWidth = 12;

function DefaultCustomColumnsConfig: TCustomColumnsConfig;
/// <summary>A panel in a file-column mode (anything but Brief and Custom) shows a
/// scheme that declared its own view as pcmCustom with the default column set (the
/// built-in columns the scheme allows, then its own); Brief, Custom and other
/// schemes are left as they are.</summary>
procedure ResolveSchemeColumnMode(var AMode: TPanelColumnMode;
  var ACustom: TCustomColumnsConfig; const AScheme: string);
/// <summary>Ordered list of AConfig's enabled columns (Ext, Size, Modified,
/// Created, Accessed, Type, Attr), then the plugin columns shown for AScheme -
/// the single source of truth for pcmCustom's width/header/format/hit-test, so
/// they can't drift apart. AMaxMetaWidth >= 0 drops trailing columns until the
/// rest (with one space between) fits; -1 keeps them all.</summary>
function BuildCustomColumnDefs(const AConfig: TCustomColumnsConfig;
  const AScheme: string = ''; AMaxMetaWidth: Integer = -1): TCustomColumnDefs;
/// <summary>The most the columns after Name may take in a list AListWidth wide.</summary>
function MaxPanelMetaWidth(AListWidth: Integer): Integer;
/// <summary>The sort-menu / status caption of a sort column; for pscPlugin the
/// title of the plugin column APluginId of AScheme.</summary>
function PanelSortColumnCaption(ACol: TPanelSortColumn; const AScheme,
  APluginId: string): string;

var
  /// <summary>Leading shell-icon column. App-wide, like Theme/Zoom.
  /// False still leaves uShellIcons loaded; draw/hit-test just skip the
  /// reserve and do not enqueue icon work.</summary>
  GShowPanelIcons: Boolean;

function PanelColumnModeName(AMode: TPanelColumnMode): string;
function NextPanelColumnMode(AMode: TPanelColumnMode): TPanelColumnMode;
function TryPanelColumnModeFromName(const AName: string;
  out AMode: TPanelColumnMode): Boolean;

function PanelSortColumnName(ACol: TPanelSortColumn): string;
/// <summary>Column header shown on screen (translated). Unlike
/// PanelSortColumnName, which is a session.json identifier.</summary>
function PanelColumnTitle(ACol: TPanelSortColumn): string;
/// <summary>Column mode shown in the status line (translated). Unlike
/// PanelColumnModeName, which is a session.json identifier.</summary>
function PanelColumnModeTitle(AMode: TPanelColumnMode): string;
function TryPanelSortColumnFromName(const AName: string;
  out ACol: TPanelSortColumn): Boolean;
/// <summary>FAR panel-corner letter: n name, x extension, w write time,
/// s size, u unsorted, c created, a accessed, t attr, y type. Uppercase
/// means descending.</summary>
function PanelSortModeLetter(ACol: TPanelSortColumn; ADescending: Boolean): Char;
/// <summary>Sort arrow on active header: ▲ up / ▼ down / '' unsorted.</summary>
function PanelSortMark(AActive, ADescending: Boolean): string;
/// <summary>Default direction when switching to a new sort column.</summary>
function DefaultSortDescending(ACol: TPanelSortColumn): Boolean;
/// <summary>Header click: new column -> ascending, same column ->
/// descending, third click -> unsorted.</summary>
procedure CycleHeaderSort(var ACol: TPanelSortColumn; var ADescending: Boolean;
  AClicked: TPanelSortColumn); overload;
/// <summary>As above for any column: a plugin column is told apart by its id.</summary>
procedure CycleHeaderSort(var ACol: TPanelSortColumn; var APluginId: string;
  var ADescending: Boolean; AClicked: TPanelSortColumn;
  const AClickedPluginId: string); overload;
/// <summary>Sort menu / keymap: pscNone clears; same column toggles
/// direction; new column uses DefaultSortDescending.</summary>
procedure CycleMenuSort(var ACol: TPanelSortColumn; var ADescending: Boolean;
  ARequested: TPanelSortColumn); overload;
procedure CycleMenuSort(var ACol: TPanelSortColumn; var APluginId: string;
  var ADescending: Boolean; ARequested: TPanelSortColumn;
  const ARequestedPluginId: string); overload;

/// <summary>ACustom is the column set of a panel in pcmCustom; other modes ignore it.</summary>
procedure PanelColumnWidths(AMode: TPanelColumnMode; ACustom: TCustomColumnsConfig;
  AListWidth: Integer; out ANameW, AMetaW: Integer; const AScheme: string = '');

procedure PanelColumnHeaders(AMode: TPanelColumnMode;
  out ASizeTitle, ADateTitle, AAttrTitle, AExtTitle, ATypeTitle: string;
  out AShowSize, AShowDate, AShowAttr, AShowExt, AShowType: Boolean);

/// <summary>Width of the leading icon column (cells).</summary>
function PanelIconColumnWidth: Integer;
/// <summary>Icon column + gap before Name.</summary>
function PanelIconReserve: Integer;
/// <summary>Single-cell type glyph for a row (folder / file kind / ..).</summary>
function FormatPanelRowIcon(const ARow: TPanelRow): Char;

/// <summary>Which sort key the click column maps to (False = miss).</summary>
function HitPanelSortColumn(AMode: TPanelColumnMode; const ACustom: TCustomColumnsConfig;
  AListWidth, ARelCol: Integer; out ACol: TPanelSortColumn): Boolean; overload;
/// <summary>As above for the folder of AScheme: a hit on a plugin column gives
/// pscPlugin and its id; a hit on a column that cannot be sorted gives False.</summary>
function HitPanelSortColumn(AMode: TPanelColumnMode; ACustom: TCustomColumnsConfig;
  AListWidth, ARelCol: Integer; const AScheme: string; out ACol: TPanelSortColumn;
  out APluginId: string): Boolean; overload;

/// <summary>Sorts by ACol (APluginId names the column when ACol is pscPlugin);
/// with AByPriority the rows are ranked by their
/// SortPriority ahead of the column, after the parent row and the folders-first
/// rule (also when ACol is pscNone, which then orders by name).</summary>
procedure SortPanelRows(var ARows: TPanelRows; ACol: TPanelSortColumn;
  ADescending: Boolean; AByPriority: Boolean = False; const APluginId: string = '';
  AGrouped: Boolean = False);

/// <summary>The heading of a group key of PanelRowGroupKey ('' for 0).</summary>
function PanelGroupTitle(AKey: Integer): string;

/// <summary>AScheme selects the plugin columns of pcmCustom; AFolderUri is the
/// folder the row is in, where plugin cells set with SetFolderCells fill the
/// columns the listing gave no value for.</summary>
function FormatPanelRowMeta(AMode: TPanelColumnMode; ACustom: TCustomColumnsConfig;
  const ARow: TPanelRow; AMetaW: Integer; const AScheme: string = '';
  const AFolderUri: string = ''): string;
/// <summary>Same as FormatPanelRowMeta, reusing precomputed custom column defs
/// across visible rows in pcmCustom mode.</summary>
function FormatPanelRowMetaPrepared(AMode: TPanelColumnMode; ACustom: TCustomColumnsConfig;
  const ARow: TPanelRow; AMetaW: Integer; const AScheme, AFolderUri: string;
  const ACustomDefs: TCustomColumnDefs; AHaveCustomDefs: Boolean): string;

function FormatPanelRowName(const ARow: TPanelRow; ANameW: Integer;
  AStripExt: Boolean = False; AKeepName: Boolean = False): string;

/// <summary>FAR Brief multi-column: how many name columns fit in AListWidth.</summary>
var
  /// <summary>Width of one Brief column in characters; the panel holds as many
  /// columns of this width as fit.</summary>
  GBriefColumnWidth: Integer = cBriefColumnWidthDefault;
  GBriefWidthMode: TBriefWidthMode = bwmManual;

/// <summary>Brings a stored or typed width into the accepted range.</summary>
function ClampBriefColumnWidth(AValue: Integer): Integer;
function BriefColumnCount(AListWidth: Integer): Integer;
function BriefColumnOffset(AListWidth, AColCount, ACol: Integer): Integer;
function BriefPageSize(AViewH, AColCount: Integer): Integer;
function BriefIndexAt(AScroll, ACol, ARow, AViewH: Integer): Integer;
/// <summary>Hit-test in Brief grid; -1 if empty cell / OOB.</summary>
function BriefHitIndex(AScroll, ARelCol, ARelRow, AViewH, AListWidth, AColCount,
  ACount: Integer): Integer;
/// <summary>Snap scroll down to a column boundary (multiple of AViewH).</summary>
function AlignBriefScroll(AScroll, AViewH: Integer): Integer;
/// <summary>Columns for mode: Brief uses width; others always 1.</summary>
function PanelListColumnCount(AMode: TPanelColumnMode; AListWidth: Integer): Integer;
procedure ScrollPanelByWheel(var ATab: TTab; ARowCount, APageSize, ADelta: Integer);
procedure SyncPanelViewport(var ATab: TTab; ARowCount, AViewH, AColCount: Integer;
  AAllowWheelScroll: Boolean);
/// <summary>Clamp cursor into the list and scroll so it stays in view.
/// Brief (AColCount>1) snaps a jump to a column boundary and never leaves
/// empty cells after the last item; AStep (a one-item move) scrolls by one item.</summary>
procedure EnsurePanelCursorVisible(var ATab: TTab; ARowCount, AViewH: Integer;
  AColCount: Integer = 1; AStep: Boolean = False);

/// <summary>Left-pads (or truncates) S to AWidth.</summary>
function PadLeft(const S: string; AWidth: Integer): string;
/// <summary>Right-pads (or truncates) S to AWidth.</summary>
function PadRight(const S: string; AWidth: Integer): string;

implementation

uses
  System.Generics.Collections, System.Generics.Defaults, uVfsUtils, uVfsTypes,
  uStrings, uCharWidth, uPlatformPaths, uPluginColumns;

const
  cSizeW = 8;
  cDateW = 14;
  cExtW  = 5;
  cTypeW = 8;
  cIconW = 2;

// R/H/S/A/L flags on Windows, the permission string (rwxr-xr-x) elsewhere.
function AttrColumnWidth: Integer;
begin
  if PlatformPosixPaths then
    Result := 9
  else
    Result := 5;
end;

function PanelIconColumnWidth: Integer;
begin
  if not GShowPanelIcons then
    Exit(0);
  Result := cIconW;
end;

function PanelIconReserve: Integer;
begin
  if not GShowPanelIcons then
    Exit(0);
  // Shell icons span cIconW cells, then one blank gap before Name.
  Result := cIconW + 1;
end;

function FormatPanelRowIcon(const ARow: TPanelRow): Char;
begin
  // Single-width glyphs only (emoji / wide arrows break the cell grid).
  if ARow.IsParent then
    Exit('^');
  if ARow.IsDirectory then
  begin
    if ARow.IsLink then
      Exit('~');
    Exit(#$25A0); // ■
  end;
  if ARow.IsLink then
    Exit('@');
  if SameText(ARow.FileType, 'archive') then
    Exit('#');
  if SameText(ARow.FileType, 'executable') then
    Exit('*');
  if SameText(ARow.FileType, 'media') then
    Exit('~');
  Result := #$00B7; // · document / other
end;

function PanelColumnModeName(AMode: TPanelColumnMode): string;
begin
  case AMode of
    pcmBrief:   Result := 'Brief';
    pcmSize:    Result := 'Size';
    pcmDate:    Result := 'Date';
    pcmFull:    Result := 'Full';
    pcmCreated: Result := 'Created';
    pcmTypes:   Result := 'Types';
    pcmCustom:  Result := 'Custom';
  else
    Result := 'Full';
  end;
end;

function NextPanelColumnMode(AMode: TPanelColumnMode): TPanelColumnMode;
begin
  if AMode >= High(TPanelColumnMode) then
    Result := Low(TPanelColumnMode)
  else
    Result := Succ(AMode);
end;

function TryPanelColumnModeFromName(const AName: string;
  out AMode: TPanelColumnMode): Boolean;
var
  M: TPanelColumnMode;
begin
  for M := Low(TPanelColumnMode) to High(TPanelColumnMode) do
    if SameText(PanelColumnModeName(M), Trim(AName)) then
    begin
      AMode := M;
      Exit(True);
    end;
  Result := False;
  AMode := pcmFull;
end;

function PanelSortColumnName(ACol: TPanelSortColumn): string;
begin
  case ACol of
    pscNone:     Result := 'None';
    pscName:     Result := 'Name';
    pscExt:      Result := 'Ext';
    pscSize:     Result := 'Size';
    pscModified: Result := 'Modified';
    pscCreated:  Result := 'Created';
    pscAccessed: Result := 'Accessed';
    pscAttr:     Result := 'Attr';
    pscType:     Result := 'Type';
    pscPlugin:   Result := 'Plugin';
  else
    Result := 'None';
  end;
end;

function PanelColumnTitle(ACol: TPanelSortColumn): string;
begin
  // Headers are centered in fixed-width columns (Ext/Attr 5, Size/Type 8,
  // dates 14): translations must fit those widths.
  case ACol of
    pscName:     Result := T('col.name', 'Name');
    pscExt:      Result := T('col.ext', 'Ext');
    pscSize:     Result := T('col.size', 'Size');
    pscModified: Result := T('col.modified', 'Modified');
    pscCreated:  Result := T('col.created', 'Created');
    pscAccessed: Result := T('col.accessed', 'Accessed');
    pscAttr:     Result := T('col.attr', 'Attr');
    pscType:     Result := T('col.type', 'Type');
  else
    Result := '';
  end;
end;

function PanelColumnModeTitle(AMode: TPanelColumnMode): string;
begin
  Result := T('colMode.' + PanelColumnModeName(AMode), PanelColumnModeName(AMode));
end;

function TryPanelSortColumnFromName(const AName: string;
  out ACol: TPanelSortColumn): Boolean;
var
  C: TPanelSortColumn;
  N: string;
begin
  N := Trim(AName);
  if N = '' then
  begin
    ACol := pscNone;
    Exit(True);
  end;
  for C := Low(TPanelSortColumn) to High(TPanelSortColumn) do
    if SameText(PanelSortColumnName(C), N) then
    begin
      ACol := C;
      Exit(True);
    end;
  Result := False;
  ACol := pscNone;
end;

function PanelSortModeLetter(ACol: TPanelSortColumn; ADescending: Boolean): Char;
begin
  // Classic FAR file-panel corner glyphs (FarEng: n/x/w/s/u/c/a). Attr/Type
  // are this app's extras and reuse the Sort-by menu mnemonics t/y.
  case ACol of
    pscName:     Result := 'n';
    pscExt:      Result := 'x';
    pscSize:     Result := 's';
    pscModified: Result := 'w';
    pscCreated:  Result := 'c';
    pscAccessed: Result := 'a';
    pscAttr:     Result := 't';
    pscType:     Result := 'y';
    pscPlugin:   Result := 'p';
  else
    Result := 'u';
  end;
  if ADescending then
    Result := UpCase(Result);
end;

function PanelSortMark(AActive, ADescending: Boolean): string;
begin
  // Three states: unsorted (no glyph), ascending ▲, descending ▼.
  // Same codepoints as panel scrollbar arrows (grid font already draws them).
  if not AActive then
    Exit('');
  if ADescending then
    Result := #$25BC  // ▼
  else
    Result := #$25B2; // ▲
end;

function DefaultSortDescending(ACol: TPanelSortColumn): Boolean;
begin
  Result := ACol in [pscSize, pscModified, pscCreated, pscAccessed];
end;

procedure CycleHeaderSort(var ACol: TPanelSortColumn; var ADescending: Boolean;
  AClicked: TPanelSortColumn);
begin
  if ACol <> AClicked then
  begin
    ACol := AClicked;
    ADescending := False;
  end
  else if not ADescending then
    ADescending := True
  else
  begin
    ACol := pscNone;
    ADescending := False;
  end;
end;

procedure CycleHeaderSort(var ACol: TPanelSortColumn; var APluginId: string;
  var ADescending: Boolean; AClicked: TPanelSortColumn;
  const AClickedPluginId: string);
var
  Same: Boolean;
begin
  Same := (ACol = AClicked) and ((AClicked <> pscPlugin) or SameText(APluginId, AClickedPluginId));
  if not Same then
  begin
    ACol := AClicked;
    APluginId := AClickedPluginId;
    ADescending := False;
  end
  else if not ADescending then
    ADescending := True
  else
  begin
    ACol := pscNone;
    APluginId := '';
    ADescending := False;
  end;
end;

procedure CycleMenuSort(var ACol: TPanelSortColumn; var APluginId: string;
  var ADescending: Boolean; ARequested: TPanelSortColumn;
  const ARequestedPluginId: string);
var
  Same: Boolean;
begin
  Same := (ACol = ARequested) and ((ARequested <> pscPlugin) or SameText(APluginId, ARequestedPluginId));
  if ARequested = pscNone then
  begin
    ACol := pscNone;
    APluginId := '';
    ADescending := False;
  end
  else if Same then
    ADescending := not ADescending
  else
  begin
    ACol := ARequested;
    APluginId := ARequestedPluginId;
    ADescending := DefaultSortDescending(ARequested);
  end;
end;

procedure CycleMenuSort(var ACol: TPanelSortColumn; var ADescending: Boolean;
  ARequested: TPanelSortColumn);
begin
  if ARequested = pscNone then
  begin
    ACol := pscNone;
    ADescending := False;
  end
  else if ACol = ARequested then
    ADescending := not ADescending
  else
  begin
    ACol := ARequested;
    ADescending := DefaultSortDescending(ARequested);
  end;
end;

function PadLeft(const S: string; AWidth: Integer): string;
begin
  if Length(S) >= AWidth then
    Result := Copy(S, 1, AWidth)
  else
    Result := StringOfChar(' ', AWidth - Length(S)) + S;
end;

function PadRight(const S: string; AWidth: Integer): string;
var
  Fit, W: Integer;
begin
  Fit := TextFitChars(S, AWidth);
  Result := Copy(S, 1, Fit);
  W := TextDisplayWidth(Result);
  if W < AWidth then
    Result := Result + StringOfChar(' ', AWidth - W);
end;

function DefaultCustomColumnsConfig: TCustomColumnsConfig;
begin
  FillChar(Result, SizeOf(Result), 0);
  // Mirrors pcmFull's default shape (Size | Modified | Attr).
  Result.ShowSize := True;
  Result.ShowModified := True;
  Result.ShowAttr := True;
end;

procedure ResolveSchemeColumnMode(var AMode: TPanelColumnMode;
  var ACustom: TCustomColumnsConfig; const AScheme: string);
begin
  if (AMode in [pcmFull, pcmSize, pcmDate, pcmCreated, pcmTypes]) and (AScheme <> '') and
     SchemeOwnsColumnView(AScheme) then
  begin
    AMode := pcmCustom;
    ACustom := DefaultCustomColumnsConfig;
  end;
end;

function BuildCustomColumnDefs(const AConfig: TCustomColumnsConfig;
  const AScheme: string; AMaxMetaWidth: Integer): TCustomColumnDefs;
var
  Plugin: TPluginColumns;
  I, Used, Keep: Integer;

  procedure Add(const ATitle: string; AWidth: Integer; ASortCol: TPanelSortColumn;
    const APluginId: string = ''; AAlignRight: Boolean = False);
  var
    N: Integer;
  begin
    N := Length(Result);
    SetLength(Result, N + 1);
    Result[N].Title := ATitle;
    Result[N].Width := AWidth;
    Result[N].SortCol := ASortCol;
    Result[N].PluginId := APluginId;
    Result[N].AlignRight := AAlignRight;
  end;

begin
  SetLength(Result, 0);
  if AConfig.ShowExt and BuiltinColumnAvailable(AScheme, 'ext') then
    Add(PanelColumnTitle(pscExt), cExtW, pscExt);
  if AConfig.ShowSize and BuiltinColumnAvailable(AScheme, 'size') then
    Add(PanelColumnTitle(pscSize), cSizeW, pscSize);
  if AConfig.ShowModified and BuiltinColumnAvailable(AScheme, 'modified') then
    Add(PanelColumnTitle(pscModified), cDateW, pscModified);
  if AConfig.ShowCreated and BuiltinColumnAvailable(AScheme, 'created') then
    Add(PanelColumnTitle(pscCreated), cDateW, pscCreated);
  if AConfig.ShowAccessed and BuiltinColumnAvailable(AScheme, 'accessed') then
    Add(PanelColumnTitle(pscAccessed), cDateW, pscAccessed);
  if AConfig.ShowType and BuiltinColumnAvailable(AScheme, 'type') then
    Add(PanelColumnTitle(pscType), cTypeW, pscType);
  if AConfig.ShowAttr and BuiltinColumnAvailable(AScheme, 'attr') then
    Add(PanelColumnTitle(pscAttr), AttrColumnWidth, pscAttr);
  if AScheme <> '' then
  begin
    Plugin := ShownPluginColumns(AScheme);
    for I := 0 to High(Plugin) do
      if Plugin[I].Sortable then
        Add(PluginColumnTitle(Plugin[I]), Plugin[I].Width, pscPlugin, Plugin[I].Id, Plugin[I].AlignRight)
      else
        Add(PluginColumnTitle(Plugin[I]), Plugin[I].Width, pscNone, Plugin[I].Id, Plugin[I].AlignRight);
  end;
  if AMaxMetaWidth >= 0 then
  begin
    Used := 0;
    Keep := 0;
    for I := 0 to High(Result) do
    begin
      if Used + Result[I].Width + Ord(I > 0) > AMaxMetaWidth then
        Break;
      Inc(Used, Result[I].Width + Ord(I > 0));
      Inc(Keep);
    end;
    SetLength(Result, Keep);
  end;
end;

function MaxPanelMetaWidth(AListWidth: Integer): Integer;
begin
  Result := Max(AListWidth - PanelIconReserve - 1 - cMinPanelNameWidth, 0);
end;

function PanelSortColumnCaption(ACol: TPanelSortColumn; const AScheme,
  APluginId: string): string;
var
  Col: TPluginColumn;
begin
  if ACol = pscPlugin then
  begin
    if TryFindPluginColumn(AScheme, APluginId, Col) then
      Result := PluginColumnTitle(Col)
    else
      Result := APluginId;
  end
  else
    Result := PanelColumnTitle(ACol);
end;

// The value of plugin column AId in ARow ('' / non-numeric when the row has none).
function RowExtraCell(const ARow: TPanelRow; const AId: string): TVfsExtraCell;
var
  I: Integer;
begin
  for I := 0 to High(ARow.Extra) do
    if SameText(ARow.Extra[I].Id, AId) then
      Exit(ARow.Extra[I]);
  Result := Default(TVfsExtraCell);
end;

procedure PanelColumnWidths(AMode: TPanelColumnMode; ACustom: TCustomColumnsConfig;
  AListWidth: Integer; out ANameW, AMetaW: Integer; const AScheme: string);
var
  IconRes, I: Integer;
  Defs: TCustomColumnDefs;
begin
  ResolveSchemeColumnMode(AMode, ACustom, AScheme);
  case AMode of
    pcmBrief:
      AMetaW := 0;
    pcmSize:
      AMetaW := cSizeW;
    pcmDate:
      AMetaW := cSizeW + 1 + cDateW;
    pcmFull, pcmCreated:
      AMetaW := cSizeW + 1 + cDateW + 1 + AttrColumnWidth;
    pcmTypes:
      AMetaW := cExtW + 1 + cSizeW + 1 + cTypeW + 1 + AttrColumnWidth;
    pcmCustom:
      begin
        Defs := BuildCustomColumnDefs(ACustom, AScheme,
          MaxPanelMetaWidth(AListWidth));
        AMetaW := 0;
        for I := 0 to High(Defs) do
        begin
          if I > 0 then
            Inc(AMetaW);
          Inc(AMetaW, Defs[I].Width);
        end;
      end;
  else
    AMetaW := cSizeW + 1 + cDateW + 1 + AttrColumnWidth;
  end;
  IconRes := PanelIconReserve;
  if AMetaW > 0 then
    ANameW := Max(AListWidth - AMetaW - 1 - IconRes, 4)
  else
    ANameW := Max(AListWidth - IconRes, 4);
end;

procedure PanelColumnHeaders(AMode: TPanelColumnMode;
  out ASizeTitle, ADateTitle, AAttrTitle, AExtTitle, ATypeTitle: string;
  out AShowSize, AShowDate, AShowAttr, AShowExt, AShowType: Boolean);
begin
  ASizeTitle := PanelColumnTitle(pscSize);
  ADateTitle := T('col.date', 'Date');
  AAttrTitle := PanelColumnTitle(pscAttr);
  AExtTitle := PanelColumnTitle(pscExt);
  ATypeTitle := PanelColumnTitle(pscType);
  AShowSize := False;
  AShowDate := False;
  AShowAttr := False;
  AShowExt := False;
  AShowType := False;
  case AMode of
    pcmBrief: ;
    pcmSize:
      AShowSize := True;
    pcmDate:
      begin
        AShowSize := True;
        AShowDate := True;
        ADateTitle := PanelColumnTitle(pscModified);
      end;
    pcmFull:
      begin
        AShowSize := True;
        AShowDate := True;
        AShowAttr := True;
        ADateTitle := PanelColumnTitle(pscModified);
      end;
    pcmCreated:
      begin
        AShowSize := True;
        AShowDate := True;
        AShowAttr := True;
        ADateTitle := PanelColumnTitle(pscCreated);
      end;
    pcmTypes:
      begin
        AShowExt := True;
        AShowSize := True;
        AShowType := True;
        AShowAttr := True;
      end;
  end;
end;

function HitPanelSortColumn(AMode: TPanelColumnMode; const ACustom: TCustomColumnsConfig;
  AListWidth, ARelCol: Integer; out ACol: TPanelSortColumn): Boolean;
var
  PluginId: string;
begin
  Result := HitPanelSortColumn(AMode, ACustom, AListWidth, ARelCol, '', ACol, PluginId);
end;

function HitPanelSortColumn(AMode: TPanelColumnMode; ACustom: TCustomColumnsConfig;
  AListWidth, ARelCol: Integer; const AScheme: string; out ACol: TPanelSortColumn;
  out APluginId: string): Boolean;
var
  NameW, MetaW, X, ColW, IconRes, I: Integer;
  SizeTitle, DateTitle, AttrTitle, ExtTitle, TypeTitle: string;
  ShowSize, ShowDate, ShowAttr, ShowExt, ShowType: Boolean;
  Defs: TCustomColumnDefs;
begin
  Result := False;
  ACol := pscName;
  APluginId := '';
  if (ARelCol < 0) or (AListWidth <= 0) then
    Exit;
  ResolveSchemeColumnMode(AMode, ACustom, AScheme);
  PanelColumnWidths(AMode, ACustom, AListWidth, NameW, MetaW, AScheme);
  IconRes := PanelIconReserve;
  // Icon + Name share the name sort key.
  if ARelCol < IconRes + NameW then
  begin
    ACol := pscName;
    Exit(True);
  end;
  X := IconRes + NameW + 1;
  if AMode = pcmCustom then
  begin
    // Dynamic column list - can't reuse the fixed Show* walk below.
    Defs := BuildCustomColumnDefs(ACustom, AScheme, MaxPanelMetaWidth(AListWidth));
    for I := 0 to High(Defs) do
    begin
      if (ARelCol >= X) and (ARelCol < X + Defs[I].Width) then
      begin
        ACol := Defs[I].SortCol;
        APluginId := Defs[I].PluginId;
        // A column that cannot be sorted is no hit: the click does nothing.
        Exit(ACol <> pscNone);
      end;
      Inc(X, Defs[I].Width + 1);
    end;
    Exit;
  end;
  PanelColumnHeaders(AMode, SizeTitle, DateTitle, AttrTitle, ExtTitle, TypeTitle,
    ShowSize, ShowDate, ShowAttr, ShowExt, ShowType);
  if ShowExt then
  begin
    ColW := cExtW;
    if (ARelCol >= X) and (ARelCol < X + ColW) then
    begin
      ACol := pscExt;
      Exit(True);
    end;
    Inc(X, ColW + 1);
  end;
  if ShowSize then
  begin
    ColW := cSizeW;
    if (ARelCol >= X) and (ARelCol < X + ColW) then
    begin
      ACol := pscSize;
      Exit(True);
    end;
    Inc(X, ColW + 1);
  end;
  if ShowDate then
  begin
    ColW := cDateW;
    if (ARelCol >= X) and (ARelCol < X + ColW) then
    begin
      if AMode = pcmCreated then
        ACol := pscCreated
      else
        ACol := pscModified;
      Exit(True);
    end;
    Inc(X, ColW + 1);
  end;
  if ShowType then
  begin
    ColW := cTypeW;
    if (ARelCol >= X) and (ARelCol < X + ColW) then
    begin
      ACol := pscType;
      Exit(True);
    end;
    Inc(X, ColW + 1);
  end;
  if ShowAttr then
  begin
    ColW := AttrColumnWidth;
    if (ARelCol >= X) and (ARelCol < X + ColW) then
    begin
      ACol := pscAttr;
      Exit(True);
    end;
  end;
end;

function RowNameKey(const ARow: TPanelRow): string;
begin
  Result := ARow.Text;
  if (Result <> '') and (Result[Length(Result)] = '/') then
    SetLength(Result, Length(Result) - 1);
end;

function ComparePanelRows(const Left, Right: TPanelRow; ACol: TPanelSortColumn;
  ADescending: Boolean; const APluginId: string): Integer;
var
  Primary: Integer;
  CellL, CellR: TVfsExtraCell;

  function CmpInt64(A, B: Int64): Integer;
  begin
    if A < B then
      Result := -1
    else if A > B then
      Result := 1
    else
      Result := 0;
  end;

  function CmpDT(const A, B: TDateTime): Integer;
  begin
    if A < B then
      Result := -1
    else if A > B then
      Result := 1
    else
      Result := 0;
  end;

begin
  if Left.IsParent <> Right.IsParent then
  begin
    if Left.IsParent then
      Exit(-1)
    else
      Exit(1);
  end;
  if Left.IsDirectory <> Right.IsDirectory then
  begin
    if Left.IsDirectory then
      Exit(-1)
    else
      Exit(1);
  end;
  if Left.GroupKey <> Right.GroupKey then
  begin
    if Left.GroupKey < Right.GroupKey then
      Exit(-1)
    else
      Exit(1);
  end;
  if Left.SortPriority <> Right.SortPriority then
  begin
    if Left.SortPriority < Right.SortPriority then
      Exit(-1)
    else
      Exit(1);
  end;

  case ACol of
    pscNone, pscName:
      Primary := CompareNaturalText(RowNameKey(Left), RowNameKey(Right));
    pscExt:
      Primary := CompareNaturalText(Left.Extension, Right.Extension);
    pscSize:
      Primary := CmpInt64(Left.Size, Right.Size);
    pscModified:
      begin
        Primary := CmpDT(Left.ModificationTime, Right.ModificationTime);
        if Primary = 0 then
          Primary := CompareText(Left.DateText, Right.DateText);
      end;
    pscCreated:
      begin
        Primary := CmpDT(Left.CreationTime, Right.CreationTime);
        if Primary = 0 then
          Primary := CompareText(Left.CreatedText, Right.CreatedText);
      end;
    pscAccessed:
      begin
        Primary := CmpDT(Left.AccessTime, Right.AccessTime);
        if Primary = 0 then
          Primary := CompareText(Left.AccessedText, Right.AccessedText);
      end;
    pscAttr:
      Primary := CompareText(Left.AttrText, Right.AttrText);
    pscType:
      Primary := CompareText(Left.FileType, Right.FileType);
    pscPlugin:
      begin
        CellL := RowExtraCell(Left, APluginId);
        CellR := RowExtraCell(Right, APluginId);
        if CellL.Numeric and CellR.Numeric then
          Primary := CompareValue(CellL.Num, CellR.Num)
        else
          Primary := CompareNaturalText(CellL.Text, CellR.Text);
      end;
  else
    Primary := CompareNaturalText(RowNameKey(Left), RowNameKey(Right));
  end;

  if ADescending then
    Primary := -Primary;
  if Primary = 0 then
    Primary := CompareNaturalText(RowNameKey(Left), RowNameKey(Right));
  Result := Primary;
end;

function PanelGroupTitle(AKey: Integer): string;
begin
  case AKey of
    1: Result := T('ui.group.folders', 'Folders');
    2: Result := T('ui.group.images', 'Images');
    3: Result := T('ui.group.audio', 'Audio');
    4: Result := T('ui.group.video', 'Video');
    5: Result := T('ui.group.documents', 'Documents');
    6: Result := T('ui.group.archives', 'Archives');
    7: Result := T('ui.group.programs', 'Programs');
    8: Result := T('ui.group.code', 'Code and data');
    9: Result := T('ui.group.other', 'Other');
    20: Result := T('ui.group.today', 'Today');
    21: Result := T('ui.group.yesterday', 'Yesterday');
    22: Result := T('ui.group.week', 'Last 7 days');
    23: Result := T('ui.group.month', 'Last 30 days');
    24: Result := T('ui.group.year', 'Last year');
    25: Result := T('ui.group.older', 'Older');
    29: Result := T('ui.group.nodate', 'No date');
  else
    Result := '';
  end;
end;

procedure SortPanelRows(var ARows: TPanelRows; ACol: TPanelSortColumn;
  ADescending: Boolean; AByPriority: Boolean; const APluginId: string;
  AGrouped: Boolean);
var
  Count, I: Integer;
  Idx: TArray<Integer>;
  NameKeys: TArray<string>;
  RowsRef, Sorted: TPanelRows;
  Cmp: IComparer<Integer>;
  AlreadySorted: Boolean;
begin
  Count := Length(ARows);
  if ((ACol = pscNone) and not AByPriority and not AGrouped) or (Count < 2) then
    Exit;

  SetLength(NameKeys, Count);
  for I := 0 to Count - 1 do
    NameKeys[I] := RowNameKey(ARows[I]);

  RowsRef := ARows;
  Cmp := TComparer<Integer>.Construct(
      function(const L, R: Integer): Integer
      var
        Primary: Integer;
        CellL, CellR: TVfsExtraCell;
      begin
        if RowsRef[L].IsParent <> RowsRef[R].IsParent then
        begin
          if RowsRef[L].IsParent then Exit(-1) else Exit(1);
        end;
        if RowsRef[L].IsDirectory <> RowsRef[R].IsDirectory then
        begin
          if RowsRef[L].IsDirectory then Exit(-1) else Exit(1);
        end;
        if RowsRef[L].GroupKey <> RowsRef[R].GroupKey then
        begin
          if RowsRef[L].GroupKey < RowsRef[R].GroupKey then Exit(-1) else Exit(1);
        end;
        if RowsRef[L].SortPriority <> RowsRef[R].SortPriority then
        begin
          if RowsRef[L].SortPriority < RowsRef[R].SortPriority then Exit(-1) else Exit(1);
        end;

        case ACol of
          pscNone, pscName:
            Primary := CompareNaturalText(NameKeys[L], NameKeys[R]);
          pscExt:
            Primary := CompareNaturalText(RowsRef[L].Extension, RowsRef[R].Extension);
          pscSize:
            if RowsRef[L].Size < RowsRef[R].Size then Primary := -1
            else if RowsRef[L].Size > RowsRef[R].Size then Primary := 1
            else Primary := 0;
          pscModified:
            begin
              if RowsRef[L].ModificationTime < RowsRef[R].ModificationTime then Primary := -1
              else if RowsRef[L].ModificationTime > RowsRef[R].ModificationTime then Primary := 1
              else Primary := CompareText(RowsRef[L].DateText, RowsRef[R].DateText);
            end;
          pscCreated:
            begin
              if RowsRef[L].CreationTime < RowsRef[R].CreationTime then Primary := -1
              else if RowsRef[L].CreationTime > RowsRef[R].CreationTime then Primary := 1
              else Primary := CompareText(RowsRef[L].CreatedText, RowsRef[R].CreatedText);
            end;
          pscAccessed:
            begin
              if RowsRef[L].AccessTime < RowsRef[R].AccessTime then Primary := -1
              else if RowsRef[L].AccessTime > RowsRef[R].AccessTime then Primary := 1
              else Primary := CompareText(RowsRef[L].AccessedText, RowsRef[R].AccessedText);
            end;
          pscAttr:
            Primary := CompareText(RowsRef[L].AttrText, RowsRef[R].AttrText);
          pscType:
            Primary := CompareText(RowsRef[L].FileType, RowsRef[R].FileType);
          pscPlugin:
            begin
              CellL := RowExtraCell(RowsRef[L], APluginId);
              CellR := RowExtraCell(RowsRef[R], APluginId);
              if CellL.Numeric and CellR.Numeric then
                Primary := CompareValue(CellL.Num, CellR.Num)
              else
                Primary := CompareNaturalText(CellL.Text, CellR.Text);
            end;
        else
          Primary := CompareNaturalText(NameKeys[L], NameKeys[R]);
        end;

        if ADescending then
          Primary := -Primary;
        if Primary = 0 then
          Primary := CompareNaturalText(NameKeys[L], NameKeys[R]);
        Result := Primary;
      end);

  // Fast O(N) check skips sort and full array rebuild when VFS already returned
  // entries in the requested order (the common case for local directories).
  AlreadySorted := True;
  for I := 0 to Count - 2 do
    if Cmp.Compare(I, I + 1) > 0 then
    begin
      AlreadySorted := False;
      Break;
    end;
  if AlreadySorted then
    Exit;

  SetLength(Idx, Count);
  for I := 0 to Count - 1 do
    Idx[I] := I;

  TArray.Sort<Integer>(Idx, Cmp);

  SetLength(Sorted, Count);
  for I := 0 to Count - 1 do
    Sorted[I] := ARows[Idx[I]];
  ARows := Sorted;
end;

// Length of the extension (with its dot) at the end of AName, 0 when there is
// none. A VFS may report the extension with or without the leading dot, so
// the suffix of the name decides.
function PanelRowExtLength(const ARow: TPanelRow; const AName: string): Integer;
var
  Ext: string;
begin
  Result := 0;
  Ext := ARow.Extension;
  if Ext = '' then
    Exit;
  if Ext[1] <> '.' then
    Ext := '.' + Ext;
  if (Length(AName) > Length(Ext)) and
     SameText(Copy(AName, Length(AName) - Length(Ext) + 1, Length(Ext)), Ext) then
    Result := Length(Ext);
end;

// Ext already has its own column - don't repeat it inside Name too. Dirs/
// parent excluded even if Extension were ever wrongly non-empty: Text
// carries a trailing '/' for dirs, so blindly trimming Extension's length
// back out of it would eat into the name, not an extension.
function ShouldStripPanelRowExt(const ARow: TPanelRow; AStripExt: Boolean;
  const AName: string): Boolean;
begin
  Result := AStripExt and not ARow.IsDirectory and not ARow.IsParent and
    (PanelRowExtLength(ARow, AName) > 0);
end;

function FormatPanelRowName(const ARow: TPanelRow; ANameW: Integer;
  AStripExt, AKeepName: Boolean): string;
const
  cPathGap = 2;
  cPathMinW = 8;
  cNameMinW = 12;
var
  Plain: TPanelRow;
  NameShare, PathW: Integer;
  PathText: string;
begin
  // A file of a flat collection shows its folder after the name.
  if (ARow.DirText <> '') and (ANameW >= cNameMinW + cPathGap + cPathMinW) and
     (not AKeepName or (TextDisplayWidth(PanelRowDisplayText(ARow, not GShowPanelIcons)) <= ANameW - cPathGap - cPathMinW)) then
  begin
    Plain := ARow;
    Plain.DirText := '';
    if AKeepName then
      NameShare := Max(TextDisplayWidth(PanelRowDisplayText(Plain, not GShowPanelIcons)), cNameMinW)
    else
      NameShare := Min(Max(TextDisplayWidth(Plain.Text), cNameMinW), ANameW * 6 div 10);
    PathW := ANameW - NameShare - cPathGap;
    PathText := ARow.DirText;
    if TextDisplayWidth(PathText) > PathW then
      PathText := '...' + Copy(PathText, Length(PathText) - (PathW - 3) + 1, PathW - 3);
    Exit(FormatPanelRowName(Plain, NameShare, AStripExt) + StringOfChar(' ', cPathGap) +
      PadRight(PathText, PathW));
  end;
  // ASCII only - Unicode arrows (->) break under Consolas/grid glyph path.
  Result := PanelRowDisplayText(ARow, not GShowPanelIcons);
  // StripExt uses ARow.Text; match against the drawn name only when the
  // extension is a real suffix of what is shown (no-extension trailing-dot
  // items leave ARow.Extension empty so the dot stays visible).
  if ShouldStripPanelRowExt(ARow, AStripExt, Result) then
  begin
    Result := Copy(Result, 1, Length(Result) - PanelRowExtLength(ARow, Result));
    // Extension lives in its own column - end-ellipsis only, do not re-parse
    // dots inside the stem as a fake extension.
    if TextDisplayWidth(Result) > ANameW then
    begin
      if ANameW < 4 then
        Result := Copy(Result, 1, TextFitChars(Result, ANameW))
      else
        Result := Copy(Result, 1, TextFitChars(Result, ANameW - 3)) + '...';
      Result := PadRight(Result, ANameW);
    end
    else
      Result := PadRight(Result, ANameW);
  end
  else if TextDisplayWidth(Result) > ANameW then
    Result := PadRight(EllipsizeKeepingFileName(Result, ANameW), ANameW)
  else
    Result := PadRight(Result, ANameW);
end;

// Fixed-width date column: cDateW blanks when there's no date, else the
// date text truncated/padded to width. Shared by pcmDate/pcmFull/pcmCreated
// below, which otherwise repeated this verbatim.
function FormatMetaDateField(const ADateText: string): string;
begin
  if ADateText = '' then
    Result := StringOfChar(' ', cDateW)
  else
    Result := PadRight(Copy(ADateText, 1, cDateW), cDateW);
end;

function FormatPanelRowMeta(AMode: TPanelColumnMode; ACustom: TCustomColumnsConfig;
  const ARow: TPanelRow; AMetaW: Integer; const AScheme: string;
  const AFolderUri: string): string;
begin
  Result := FormatPanelRowMetaPrepared(AMode, ACustom, ARow, AMetaW, AScheme,
    AFolderUri, nil, False);
end;

function FormatPanelRowMetaPrepared(AMode: TPanelColumnMode; ACustom: TCustomColumnsConfig;
  const ARow: TPanelRow; AMetaW: Integer; const AScheme, AFolderUri: string;
  const ACustomDefs: TCustomColumnDefs; AHaveCustomDefs: Boolean): string;
var
  DateSrc, FieldText: string;
  Defs: TCustomColumnDefs;
  I: Integer;
  Cell: TVfsExtraCell;

  function MakeSizePart: string;
  begin
    Result := PadLeft(ARow.SizeText, cSizeW);
  end;

  function MakeAttrPart: string;
  begin
    Result := ARow.AttrText;
    if Result = '' then
      Result := StringOfChar('-', AttrColumnWidth);
    Result := PadRight(Copy(Result, 1, AttrColumnWidth), AttrColumnWidth);
  end;

  function MakeExtPart: string;
  begin
    Result := ARow.Extension;
    if (Result <> '') and (Result[1] = '.') then
      Result := Copy(Result, 2, MaxInt);
    Result := PadRight(Copy(Result, 1, cExtW), cExtW);
  end;

  function MakeTypePart: string;
  begin
    Result := PadRight(Copy(ARow.FileType, 1, cTypeW), cTypeW);
  end;

begin
  Result := '';
  if AMetaW <= 0 then
    Exit;
  ResolveSchemeColumnMode(AMode, ACustom, AScheme);

  case AMode of
    pcmBrief:
      Result := '';
    pcmSize:
      Result := MakeSizePart;
    pcmDate:
      Result := MakeSizePart + ' ' + FormatMetaDateField(ARow.DateText);
    pcmFull:
      Result := MakeSizePart + ' ' + FormatMetaDateField(ARow.DateText) + ' ' + MakeAttrPart;
    pcmCreated:
      begin
        DateSrc := ARow.CreatedText;
        if DateSrc = '' then
          DateSrc := ARow.DateText;
        Result := MakeSizePart + ' ' + FormatMetaDateField(DateSrc) + ' ' + MakeAttrPart;
      end;
    pcmTypes:
      Result := MakeExtPart + ' ' + MakeSizePart + ' ' + MakeTypePart + ' ' + MakeAttrPart;
    pcmCustom:
      begin
        if AHaveCustomDefs then
          Defs := ACustomDefs
        else
          Defs := BuildCustomColumnDefs(ACustom, AScheme, AMetaW);
        Result := '';
        for I := 0 to High(Defs) do
        begin
          if Defs[I].PluginId <> '' then
          begin
            Cell := RowExtraCell(ARow, Defs[I].PluginId);
            FieldText := Cell.Text;
            if (FieldText = '') and (AFolderUri <> '') then
              FolderCellText(AFolderUri, ARow.Text, Defs[I].PluginId, FieldText);
            if Defs[I].AlignRight then
              FieldText := PadLeft(FieldText, Defs[I].Width)
            else
              FieldText := PadRight(FieldText, Defs[I].Width);
          end
          else
          case Defs[I].SortCol of
            pscExt:      FieldText := MakeExtPart;
            pscSize:     FieldText := MakeSizePart;
            pscModified: FieldText := PadRight(Copy(ARow.DateText, 1, cDateW), cDateW);
            pscCreated:  FieldText := PadRight(Copy(ARow.CreatedText, 1, cDateW), cDateW);
            pscAccessed: FieldText := PadRight(Copy(ARow.AccessedText, 1, cDateW), cDateW);
            pscType:     FieldText := MakeTypePart;
            pscAttr:     FieldText := MakeAttrPart;
          else
            FieldText := '';
          end;
          if I > 0 then
            Result := Result + ' ';
          Result := Result + FieldText;
        end;
      end;
  end;

  if Length(Result) > AMetaW then
    Result := Copy(Result, 1, AMetaW)
  else if Length(Result) < AMetaW then
    Result := Result + StringOfChar(' ', AMetaW - Length(Result));
end;

function ClampBriefColumnWidth(AValue: Integer): Integer;
begin
  Result := EnsureRange(AValue, cBriefColumnWidthMin, cBriefColumnWidthMax);
end;

function BriefColumnCount(AListWidth: Integer): Integer;
begin
  if GBriefWidthMode = bwmAuto then
    Result := Max(AListWidth div cBriefColumnWidthMin, 1)
  else
    Result := Max(AListWidth div GBriefColumnWidth, 1);
end;

function BriefColumnOffset(AListWidth, AColCount, ACol: Integer): Integer;
begin
  if AColCount < 1 then
    AColCount := 1;
  // Divide the list with a virtual trailing separator. The last boundary
  // lies one cell past the list, so every column has room for its name.
  Result := ACol * (AListWidth + 1) div AColCount;
end;

function BriefPageSize(AViewH, AColCount: Integer): Integer;
begin
  if AViewH < 1 then
    AViewH := 1;
  if AColCount < 1 then
    AColCount := 1;
  Result := AViewH * AColCount;
end;

function BriefIndexAt(AScroll, ACol, ARow, AViewH: Integer): Integer;
begin
  if AViewH < 1 then
    AViewH := 1;
  Result := AScroll + ACol * AViewH + ARow;
end;

function BriefHitIndex(AScroll, ARelCol, ARelRow, AViewH, AListWidth, AColCount,
  ACount: Integer): Integer;
var
  Col: Integer;
begin
  Result := -1;
  if (ARelRow < 0) or (ARelCol < 0) or (ACount <= 0) then
    Exit;
  if AViewH < 1 then
    AViewH := 1;
  if AColCount < 1 then
    AColCount := 1;
  if (ARelRow >= AViewH) or (ARelCol >= AListWidth) then
    Exit;
  // Invert the rounded boundaries from BriefColumnOffset.
  Col := ((ARelCol + 1) * AColCount - 1) div (AListWidth + 1);
  Result := BriefIndexAt(AScroll, Col, ARelRow, AViewH);
  if (Result < 0) or (Result >= ACount) then
    Result := -1;
end;

function AlignBriefScroll(AScroll, AViewH: Integer): Integer;
begin
  if AViewH < 1 then
    AViewH := 1;
  if AScroll <= 0 then
    Exit(0);
  Result := (AScroll div AViewH) * AViewH;
end;

function PanelListColumnCount(AMode: TPanelColumnMode; AListWidth: Integer): Integer;
begin
  if AMode = pcmBrief then
    Result := BriefColumnCount(AListWidth)
  else
    Result := 1;
end;

procedure ScrollPanelByWheel(var ATab: TTab; ARowCount, APageSize, ADelta: Integer);
begin
  if ARowCount <= APageSize then
  begin
    ATab.ScrollOffset := 0;
    ATab.CursorIndex := EnsureRange(ATab.CursorIndex + Sign(ADelta), 0, Max(0, ARowCount - 1));
    ATab.WheelScrolled := False;
    Exit;
  end;
  ATab.ScrollOffset := EnsureRange(ATab.ScrollOffset + ADelta, 0, ARowCount - APageSize);
  ATab.WheelScrolled := (ATab.CursorIndex < ATab.ScrollOffset) or
    (ATab.CursorIndex >= ATab.ScrollOffset + APageSize);
end;

procedure SyncPanelViewport(var ATab: TTab; ARowCount, AViewH, AColCount: Integer;
  AAllowWheelScroll: Boolean);
begin
  if AAllowWheelScroll and ATab.WheelScrolled and (ATab.CursorIndex >= 0) and
     (ATab.CursorIndex < ARowCount) then
    ScrollPanelByWheel(ATab, ARowCount, BriefPageSize(AViewH, AColCount), 0)
  else
    EnsurePanelCursorVisible(ATab, ARowCount, AViewH, AColCount);
end;

procedure EnsurePanelCursorVisible(var ATab: TTab; ARowCount, AViewH: Integer;
  AColCount: Integer; AStep: Boolean);
var
  PageSize, MaxScroll, Need: Integer;
begin
  ATab.WheelScrolled := False;
  if ARowCount <= 0 then
  begin
    ATab.CursorIndex := 0;
    ATab.ScrollOffset := 0;
    Exit;
  end;
  ATab.CursorIndex := EnsureRange(ATab.CursorIndex, 0, ARowCount - 1);
  if AViewH < 1 then
    AViewH := 1;
  if AColCount < 1 then
    AColCount := 1;
  PageSize := BriefPageSize(AViewH, AColCount);
  MaxScroll := Max(ARowCount - PageSize, 0);
  if AColCount > 1 then
  begin
    // The last item sits in the last cell of the last column: no empty cells
    // after it, so the final scroll position need not be column-aligned.
    // A single step past the visible window (Up at the top, Down at the
    // bottom) scrolls by one item; larger jumps snap to whole columns.
    if AStep and (ATab.CursorIndex = ATab.ScrollOffset - 1) then
      ATab.ScrollOffset := ATab.CursorIndex
    else if AStep and (ATab.CursorIndex = ATab.ScrollOffset + PageSize) then
      ATab.ScrollOffset := ATab.CursorIndex - PageSize + 1
    else if ATab.CursorIndex < ATab.ScrollOffset then
      ATab.ScrollOffset := AlignBriefScroll(ATab.CursorIndex, AViewH)
    else if ATab.CursorIndex >= ATab.ScrollOffset + PageSize then
    begin
      Need := ATab.CursorIndex - PageSize + 1;
      ATab.ScrollOffset := AlignBriefScroll(Need, AViewH);
      if ATab.CursorIndex >= ATab.ScrollOffset + PageSize then
        Inc(ATab.ScrollOffset, AViewH);
    end;
  end
  else
  begin
    if ATab.CursorIndex < ATab.ScrollOffset then
      ATab.ScrollOffset := ATab.CursorIndex;
    if ATab.CursorIndex >= ATab.ScrollOffset + PageSize then
      ATab.ScrollOffset := ATab.CursorIndex - PageSize + 1;
  end;
  if ATab.ScrollOffset < 0 then
    ATab.ScrollOffset := 0;
  if ATab.ScrollOffset > MaxScroll then
    ATab.ScrollOffset := MaxScroll;
end;

initialization
  GShowPanelIcons := True;
end.

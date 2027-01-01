unit uPanelModel;

{ In-process file panel model (PANEL_PLUGIN Pull). Host owns layout/cursor;
  model owns URI list state and async VFS list.
  Seams for WindowId + OnInvalidate + GetRowJson (PANEL_PLUGIN ABI). }

interface

uses
  System.SysUtils, System.Classes,
  uDualPanelTypes, uVfsTypes, uCoreTimer;

const
  cPanelWindowIdNone  = 0;
  cPanelWindowIdLeft  = 1;
  cPanelWindowIdRight = 2;
  /// <summary>Open's watchdog: how long a navigation stays on "Reading..."
  /// before switching to a "still trying" status line -- see Open.</summary>
  cSlowNavigationHintMs = 8000;

type
  /// <summary>Plugin -> Host: model changed (mtn_host_invalidate).</summary>
  TPanelInvalidateEvent = reference to procedure(AWindowId: Integer);

  IPanelModel = interface
    ['{C3E8A1F2-5B7D-4E9A-8C1F-2D4A6B8E0F12}']
    procedure Open(const AURI: string);
    procedure Close;
    function GetURI: string;
    function GetPluginId: string;
    function GetWindowId: Integer;
    procedure SetWindowId(AId: Integer);
    function ItemCount: Integer;
    function GetRow(AIndex: Integer): TPanelRow;
    /// <summary>PANEL_PLUGIN get_row_json - logical metadata only.</summary>
    function GetRowJson(AIndex: Integer): string;
    function IsLoading: Boolean;
    procedure Refresh;
    /// <summary>Update Size/SizeText for a row by URI (folder-size calc).</summary>
    function SetRowSize(const AURI: string; ASize: Int64;
      const ASizeText: string): Boolean;
    /// <summary>Sort key applied on list results and immediately to current rows.</summary>
    procedure SetSort(AColumn: TPanelSortColumn; ADescending: Boolean;
      const APluginId: string = '');
    procedure GetSort(out AColumn: TPanelSortColumn; out ADescending: Boolean);
    /// <summary>Rank rows by the sort priority of their color-coding group
    /// ahead of the sort column.</summary>
    procedure SetSortByPriority(AValue: Boolean);
    function GetSortByPriority: Boolean;
    /// <summary>Orders the rows by group (see PanelRowGroupKey) ahead of the
    /// priority and the sort column.</summary>
    procedure SetGroupBy(AValue: TPanelGroupBy);
    function GetGroupBy: TPanelGroupBy;
    /// <summary>Orders the rows again, e.g. after the color-coding groups changed.</summary>
    procedure Resort;
    procedure Refilter;
    procedure SetOnInvalidate(AHandler: TPanelInvalidateEvent);
    /// <summary>Legacy alias: maps to OnInvalidate(WindowId).</summary>
    procedure SetOnChanged(AHandler: TNotifyEvent);
    /// <summary>Live filter (Ctrl+F): '' clears it. Narrows the rows exposed
    /// via ItemCount/GetRow to those matching the mask (SplitMasks/
    /// NameMatchesAnyMask semantics) - the '..' parent row always survives.
    /// In a plugin list a mask without * or ? matches anywhere in the row text,
    /// and a row also stays when a mask matches the text of one of its plugin
    /// cells (TPanelRow.Extra), shown or not.
    /// The mask stays while the panel moves between folders of one scheme and
    /// is dropped when Open goes to another scheme.</summary>
    procedure SetFilterMask(const AMask: string);
    /// <summary>Hides the rows whose names do not begin with ANeedle (case is
    /// ignored); '' shows all. With AFuzzy a name also stays when ANeedle's
    /// letters occur in it in the same order (not necessarily adjacent).
    /// Works together with the filter mask.</summary>
    procedure SetNeedleFilter(const ANeedle: string; AFuzzy: Boolean = False);
    function FilterActive: Boolean;
    function FilterMask: string;
    /// <summary>Ctrl+H toggle: when False, rows with IsHidden or IsSystem set
    /// are excluded from ItemCount/GetRow (the '..' parent row always survives).</summary>
    procedure SetShowHidden(AValue: Boolean);
    function ShowHidden: Boolean;
    function GetLastError: TVfsError;
    /// <summary>When listing the current URI, '..' goes here instead of the
    /// disk parent. Empty = normal parent. Only the tab that entered a
    /// workspace dir-link should set this; the other panel at the same path
    /// stays on disk.</summary>
    procedure SetWorkspaceReturnUri(const AURI: string);
    function LongestNameWidth: Integer;
    property URI: string read GetURI;
    property PluginId: string read GetPluginId;
    property WindowId: Integer read GetWindowId write SetWindowId;
  end;

function PanelRowToJson(const ARow: TPanelRow): string;

type
  /// <summary>Liveness flag shared by the model and the closures it hands to
  /// worker threads or queues to the main thread. Those closures can run after
  /// the model is freed, so they test this flag (kept alive by the closure)
  /// before touching any model field.</summary>
  IModelLife = interface
    ['{3A7D5E21-84C6-4F0B-A1D9-6E52B7C90F14}']
    function GetAlive: Boolean;
    procedure SetAlive(AValue: Boolean);
    property Alive: Boolean read GetAlive write SetAlive;
  end;

  TFilePanelModel = class(TInterfacedObject, IPanelModel)
  private
    FVfs: IVirtualFileSystem;
    FURI: string;
    FWindowId: Integer;
    FRawRows: TPanelRows;
    FRows: TPanelRows;
    FNameWidth: Integer;
    FWidthDirSlash, FWidthMarkLinks: Boolean;
    FLoading: Boolean;
    FLife: IModelLife;
    FGen: Cardinal;
    FCancel: IJobCancelToken;
    FSortColumn: TPanelSortColumn;
    FSortDescending: Boolean;
    FSortPluginId: string;
    FSortByPriority: Boolean;
    FGroupBy: TPanelGroupBy;
    FFilterMask: string;
    FNeedle: string;
    FNeedleFuzzy: Boolean;
    // Rows after the sort and the mask filter, before the quick-search needle.
    // Typing in that filter reuses them instead of sorting the folder again.
    FPrepared: TPanelRows;
    FPreparedReady: Boolean;
    FShowHidden: Boolean;
    FOnInvalidate: TPanelInvalidateEvent;
    FOnChanged: TNotifyEvent;
    FLastError: TVfsError;
    FWorkspaceReturnUri: string;
    // Directory the current FRawRows were listed from; a reload of the same
    // directory keeps the folder sizes already calculated.
    FRowsURI: string;
    FSlowNavTimer: TCoreTimer;
    FSlowNavGen: Cardinal;
    FSlowNavUri: string;
    FSlowNavReturnUri: string;
    procedure SlowNavTimerTick(Sender: TObject);
    procedure NotifyChanged;
    procedure CancelPending;
    procedure ApplyRows(const ARows: TPanelRows; AGen: Cardinal);
    /// <summary>Updates the displayed rows to a "still waiting" hint without
    /// finishing the request (FLoading stays True, FGen is untouched) -- the
    /// real ListDirectoryAsync call keeps running and, if it eventually
    /// answers, ApplyRows still replaces this with the real result. See
    /// Open's watchdog thread.</summary>
    procedure ApplySlowHint(const ARows: TPanelRows; AGen: Cardinal);
    procedure RebuildSortedRows;
    procedure ApplyNeedle;
  public
    constructor Create(const AVfs: IVirtualFileSystem; AWindowId: Integer = cPanelWindowIdNone);
    destructor Destroy; override;
    procedure Open(const AURI: string);
    procedure Close;
    function GetURI: string;
    function GetPluginId: string;
    function GetWindowId: Integer;
    procedure SetWindowId(AId: Integer);
    function ItemCount: Integer;
    function GetRow(AIndex: Integer): TPanelRow;
    function GetRowJson(AIndex: Integer): string;
    function IsLoading: Boolean;
    procedure Refresh;
    function SetRowSize(const AURI: string; ASize: Int64;
      const ASizeText: string): Boolean;
    procedure SetSort(AColumn: TPanelSortColumn; ADescending: Boolean;
      const APluginId: string = '');
    procedure GetSort(out AColumn: TPanelSortColumn; out ADescending: Boolean);
    procedure SetSortByPriority(AValue: Boolean);
    function GetSortByPriority: Boolean;
    procedure SetGroupBy(AValue: TPanelGroupBy);
    function GetGroupBy: TPanelGroupBy;
    procedure Resort;
    procedure Refilter;
    procedure SetOnInvalidate(AHandler: TPanelInvalidateEvent);
    procedure SetOnChanged(AHandler: TNotifyEvent);
    procedure SetFilterMask(const AMask: string);
    /// <summary>Hides the rows whose names do not begin with ANeedle (case is
    /// ignored); '' shows all. With AFuzzy a name also stays when ANeedle's
    /// letters occur in it in the same order (not necessarily adjacent).
    /// Works together with the filter mask.</summary>
    procedure SetNeedleFilter(const ANeedle: string; AFuzzy: Boolean = False);
    function FilterActive: Boolean;
    function FilterMask: string;
    procedure SetShowHidden(AValue: Boolean);
    function ShowHidden: Boolean;
    function GetLastError: TVfsError;
    procedure SetWorkspaceReturnUri(const AURI: string);
    function LongestNameWidth: Integer;
  end;

function ModelColumnCount(AMode: TPanelColumnMode; AListWidth: Integer;
  const AModel: IPanelModel): Integer;

implementation

uses
  System.Math, System.Threading, uCharWidth, uDisplaySettings,
  System.JSON, System.Generics.Collections, uPanelColumns, uColorCoding, uMessageBus, uFileFind, uPanelPluginRegistry, uStrings,
  uPluginColumns, uVfsUtils, uRowDecorations;

type
  TKnownFolderSize = record
    Size: Int64;
    SizeText: string;
    Modified: TDateTime;
  end;

var
  // Folder sizes calculated earlier in this run, keyed by folder URI. An entry
  // is used only while the folder's own modification time is unchanged, so a
  // folder edited since is listed without a size again.
  GKnownFolderSizes: TDictionary<string, TKnownFolderSize>;

function KnownSizesMap: TDictionary<string, TKnownFolderSize>;
begin
  if GKnownFolderSizes = nil then
    GKnownFolderSizes := TDictionary<string, TKnownFolderSize>.Create;
  Result := GKnownFolderSizes;
end;

procedure NoteKnownFolderSize(const AURI: string; ASize: Int64;
  const ASizeText: string; AModified: TDateTime);
var
  Known: TKnownFolderSize;
begin
  Known.Size := ASize;
  Known.SizeText := ASizeText;
  Known.Modified := AModified;
  KnownSizesMap.AddOrSetValue(AURI, Known);
end;

procedure RestoreKnownFolderSizes(var ARows: TPanelRows);
var
  I: Integer;
  Known: TKnownFolderSize;
begin
  if (GKnownFolderSizes = nil) or (GKnownFolderSizes.Count = 0) then
    Exit;
  for I := 0 to High(ARows) do
    if ARows[I].IsDirectory and not ARows[I].IsParent and (ARows[I].Size < 0) and
       GKnownFolderSizes.TryGetValue(ARows[I].URI, Known) and
       (Known.Modified = ARows[I].ModificationTime) then
    begin
      ARows[I].Size := Known.Size;
      ARows[I].SizeText := Known.SizeText;
    end;
end;

function PanelRowToJson(const ARow: TPanelRow): string;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    if ARow.Id <> '' then
      O.AddPair('id', ARow.Id);
    O.AddPair('text', ARow.Text);
    O.AddPair('size', TJSONNumber.Create(ARow.Size));
    if ARow.SizeText <> '' then
      O.AddPair('size_text', ARow.SizeText);
    if ARow.DateText <> '' then
      O.AddPair('date_text', ARow.DateText);
    O.AddPair('is_directory', TJSONBool.Create(ARow.IsDirectory));
    O.AddPair('is_parent', TJSONBool.Create(ARow.IsParent));
    O.AddPair('is_hidden', TJSONBool.Create(ARow.IsHidden));
    O.AddPair('is_readonly', TJSONBool.Create(ARow.IsReadOnly));
    O.AddPair('is_system', TJSONBool.Create(ARow.IsSystem));
    O.AddPair('is_archive', TJSONBool.Create(ARow.IsArchive));
    O.AddPair('is_compressed', TJSONBool.Create(ARow.IsCompressed));
    O.AddPair('is_encrypted', TJSONBool.Create(ARow.IsEncrypted));
    O.AddPair('is_temporary', TJSONBool.Create(ARow.IsTemporary));
    O.AddPair('is_offline', TJSONBool.Create(ARow.IsOffline));
    O.AddPair('is_symlink', TJSONBool.Create(ARow.IsLink));
    if ARow.Extension <> '' then
      O.AddPair('extension', ARow.Extension);
    if ARow.AttrText <> '' then
      O.AddPair('attributes', ARow.AttrText);
    if ARow.CreatedText <> '' then
      O.AddPair('created', ARow.CreatedText);
    if ARow.AccessedText <> '' then
      O.AddPair('accessed', ARow.AccessedText);
    if ARow.DateText <> '' then
      O.AddPair('modified', ARow.DateText);
    if ARow.FileType <> '' then
      O.AddPair('file_type', ARow.FileType);
    if ARow.TargetURI <> '' then
      O.AddPair('target_uri', ARow.TargetURI);
    if ARow.URI <> '' then
      O.AddPair('uri', ARow.URI);
    Result := O.ToJSON;
  finally
    O.Free;
  end;
end;

type
  TModelLife = class(TInterfacedObject, IModelLife)
  private
    FAlive: Boolean;
    function GetAlive: Boolean;
    procedure SetAlive(AValue: Boolean);
  end;

function TModelLife.GetAlive: Boolean;
begin
  Result := FAlive;
end;

procedure TModelLife.SetAlive(AValue: Boolean);
begin
  FAlive := AValue;
end;

constructor TFilePanelModel.Create(const AVfs: IVirtualFileSystem; AWindowId: Integer);
begin
  inherited Create;
  FVfs := AVfs;
  FWindowId := AWindowId;
  FLife := TModelLife.Create;
  FLife.Alive := True;
  FLoading := False;
  FURI := '';
  FSortColumn := pscNone;
  FSortDescending := False;
  FShowHidden := True;
  FLastError := TVfsError.Ok;
  SetLength(FRawRows, 0);
  FNameWidth := -1;
  SetLength(FRows, 0);
  FSlowNavTimer := TCoreTimer.Create;
  FSlowNavTimer.Interval := cSlowNavigationHintMs;
  FSlowNavTimer.OnTimer := SlowNavTimerTick;
end;

destructor TFilePanelModel.Destroy;
begin
  FLife.Alive := False;
  FreeAndNil(FSlowNavTimer);
  CancelPending;
  FOnInvalidate := nil;
  FOnChanged := nil;
  FVfs := nil;
  inherited Destroy;
end;

procedure TFilePanelModel.NotifyChanged;
begin
  if Assigned(FOnInvalidate) then
    FOnInvalidate(FWindowId);
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

procedure TFilePanelModel.SetOnInvalidate(AHandler: TPanelInvalidateEvent);
begin
  FOnInvalidate := AHandler;
end;

procedure TFilePanelModel.SetOnChanged(AHandler: TNotifyEvent);
begin
  FOnChanged := AHandler;
end;

procedure TFilePanelModel.CancelPending;
begin
  if Assigned(FSlowNavTimer) then
    FSlowNavTimer.Enabled := False;
  if Assigned(FCancel) then
    FCancel.Cancel;
  FCancel := nil;
end;

procedure TFilePanelModel.ApplyRows(const ARows: TPanelRows; AGen: Cardinal);
var
  Sizes: TDictionary<string, TPair<Int64, string>>;
  I: Integer;
  Known: TPair<Int64, string>;
begin
  if (AGen <> FGen) then
    Exit;
  if SameVfsUri(FRowsURI, FURI) and (Length(FRawRows) > 0) then
  begin
    Sizes := TDictionary<string, TPair<Int64, string>>.Create;
    try
      for I := 0 to High(FRawRows) do
        if FRawRows[I].IsDirectory and not FRawRows[I].IsParent and
           (FRawRows[I].Size >= 0) then
          Sizes.AddOrSetValue(FRawRows[I].URI,
            TPair<Int64, string>.Create(FRawRows[I].Size, FRawRows[I].SizeText));
      FRawRows := ARows;
      for I := 0 to High(FRawRows) do
        if FRawRows[I].IsDirectory and not FRawRows[I].IsParent and
           (FRawRows[I].Size < 0) and Sizes.TryGetValue(FRawRows[I].URI, Known) then
        begin
          FRawRows[I].Size := Known.Key;
          FRawRows[I].SizeText := Known.Value;
        end;
    finally
      Sizes.Free;
    end;
  end
  else
    FRawRows := ARows;
  RestoreKnownFolderSizes(FRawRows);
  FRowsURI := FURI;
  RebuildSortedRows;
  FLoading := False;
  if Assigned(FSlowNavTimer) then
    FSlowNavTimer.Enabled := False;
  NotifyChanged;
  MessageBus.Publish(cTopicPanelNavigated);
end;

function WaitingRows(const AText: string): TPanelRows;
begin
  SetLength(Result, 1);
  Result[0] := MakePanelRow(AText, False, -1, '', '', '', False);
end;

procedure TFilePanelModel.SlowNavTimerTick(Sender: TObject);
begin
  if Assigned(FSlowNavTimer) then
    FSlowNavTimer.Enabled := False;
  if not FLife.Alive then
    Exit;
  if IsSftpUri(FSlowNavUri) or IsGenericVfsUri(FSlowNavUri) then
    ApplySlowHint(WaitingRows(T('ui.panel.waitingServer', 'Waiting for the server...')), FSlowNavGen)
  else
    ApplySlowHint(ErrorRows(FSlowNavUri,
      T('ui.panel.notResponding',
        'Not responding yet -- still trying (this can take a while on a slow/unreachable drive)...'),
      FSlowNavReturnUri), FSlowNavGen);
end;

procedure TFilePanelModel.ApplySlowHint(const ARows: TPanelRows; AGen: Cardinal);
begin
  // Still loading (not FLoading) -- a superseded/finished request must not
  // stomp over whatever ApplyRows already showed for a newer navigation.
  if (AGen <> FGen) or not FLoading then
    Exit;
  FRawRows := ARows;
  RebuildSortedRows;
  NotifyChanged;
end;

function RowExtraCellIndex(const ARow: TPanelRow; const AId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(ARow.Extra) do
    if SameText(ARow.Extra[I].Id, AId) then
      Exit(I);
  Result := -1;
end;

// True when the letters of ANeedle occur in AText in the same order; both
// are already in the same letter case.
function IsSubsequence(const ANeedle, AText: string): Boolean;
var
  I, J: Integer;
begin
  J := 1;
  for I := 1 to Length(AText) do
    if (J <= Length(ANeedle)) and (AText[I] = ANeedle[J]) then
      Inc(J);
  Result := J > Length(ANeedle);
end;

procedure TFilePanelModel.RebuildSortedRows;
var
  Masks: TArray<string>;
  MaskSet: TNameMaskSet;
  Kept: TPanelRows;
  I, J, N: Integer;
  Name, HideKey: string;
  Cell: TVfsExtraCell;
  Moment: TDateTime;
  InPlugin, Hit, NeedSort, MutatesRows: Boolean;
begin
  FNameWidth := -1;
  NeedSort := (FSortColumn <> pscNone) or FSortByPriority or (FGroupBy <> pgbNone);
  MutatesRows := NeedSort or ((FSortColumn = pscPlugin) and (FURI <> ''));
  HideKey := RowHidingKey(FURI);
  if not FShowHidden or (HideKey <> '') then
  begin
    SetLength(Kept, Length(FRawRows));
    N := 0;
    for I := 0 to High(FRawRows) do
      if FRawRows[I].IsParent or
        ((FShowHidden or not (FRawRows[I].IsHidden or FRawRows[I].IsSystem)) and
         not RowHiddenByKey(HideKey, FRawRows[I].Text)) then
      begin
        Kept[N] := FRawRows[I];
        Inc(N);
      end;
    SetLength(Kept, N);
    FRows := Kept;
  end
  else if MutatesRows then
    FRows := Copy(FRawRows)
  else
    FRows := FRawRows;

  if (FGroupBy <> pgbNone) or FSortByPriority then
    Moment := Now
  else
    Moment := 0;
  if FGroupBy <> pgbNone then
    for I := 0 to High(FRows) do
      FRows[I].GroupKey := PanelRowGroupKey(FGroupBy, FRows[I], Moment);
  if FSortByPriority then
    for I := 0 to High(FRows) do
      if not FRows[I].IsParent then
      begin
        Name := FRows[I].Text;
        if (Name <> '') and (Name[Length(Name)] = '/') then
          SetLength(Name, Length(Name) - 1);
        FRows[I].SortPriority := ColorCodingSortPriorityItem(PanelRowColorItem(FRows[I], Name), Moment);
      end;
  if (FSortColumn = pscPlugin) and (FURI <> '') then
    for I := 0 to High(FRows) do
      if (RowExtraCellIndex(FRows[I], FSortPluginId) < 0) and
         FolderCell(FURI, FRows[I].Text, FSortPluginId, Cell) then
      begin
        SetLength(FRows[I].Extra, Length(FRows[I].Extra) + 1);
        FRows[I].Extra[High(FRows[I].Extra)] := Cell;
      end;
  if NeedSort then
    SortPanelRows(FRows, FSortColumn, FSortDescending, FSortByPriority, FSortPluginId,
      FGroupBy <> pgbNone);
  if FFilterMask <> '' then
  begin
    Masks := SplitMasks(FFilterMask);
    // A plugin list (services, processes) shows labels, not file names: a
    // plain word there finds the rows that contain it, also in the plugin's
    // columns (a service description, an account, a path).
    InPlugin := IsGenericVfsUri(FURI);
    if InPlugin then
      for I := 0 to High(Masks) do
        if (Pos('*', Masks[I]) = 0) and (Pos('?', Masks[I]) = 0) then
          Masks[I] := '*' + Masks[I] + '*';
    MaskSet := TNameMaskSet.Create(Masks);
    try
      SetLength(Kept, Length(FRows));
      N := 0;
      for I := 0 to High(FRows) do
      begin
        if FRows[I].IsParent then
        begin
          Kept[N] := FRows[I];
          Inc(N);
          Continue;
        end;
        Name := FRows[I].Text;
        if (Length(Name) > 0) and (Name[Length(Name)] = '/') then
          Name := Copy(Name, 1, Length(Name) - 1);
        Hit := MaskSet.Matches(Name);
        if InPlugin then
          for J := 0 to High(FRows[I].Extra) do
          begin
            if Hit then
              Break;
            Hit := (FRows[I].Extra[J].Text <> '') and MaskSet.Matches(FRows[I].Extra[J].Text);
          end;
        if Hit then
        begin
          Kept[N] := FRows[I];
          Inc(N);
        end;
      end;
      SetLength(Kept, N);
    finally
      MaskSet.Free;
    end;
    FRows := Kept;
  end;
  // Share FPrepared with FRows: ApplyNeedle allocates a fresh array when
  // filtering and never mutates FPrepared in place.
  FPrepared := FRows;
  FPreparedReady := True;
  ApplyNeedle;
end;

procedure TFilePanelModel.ApplyNeedle;
var
  Kept: TPanelRows;
  I, N: Integer;
  Name, LowerName, Needle: string;
begin
  if FNeedle = '' then
    Exit;
  Needle := AnsiLowerCase(FNeedle);
  SetLength(Kept, Length(FRows));
  N := 0;
  for I := 0 to High(FRows) do
  begin
    if FRows[I].IsParent then
    begin
      Kept[N] := FRows[I];
      Inc(N);
      Continue;
    end;
    Name := FRows[I].Text;
    while (Name <> '') and CharInSet(Name[Length(Name)], ['/', '\']) do
      SetLength(Name, Length(Name) - 1);
    LowerName := AnsiLowerCase(Name);
    if LowerName.StartsWith(Needle) or
       (FNeedleFuzzy and IsSubsequence(Needle, LowerName)) then
    begin
      Kept[N] := FRows[I];
      Inc(N);
    end;
  end;
  SetLength(Kept, N);
  FRows := Kept;
end;

procedure TFilePanelModel.SetShowHidden(AValue: Boolean);
begin
  if FShowHidden = AValue then
    Exit;
  FShowHidden := AValue;
  RebuildSortedRows;
  NotifyChanged;
end;

function TFilePanelModel.ShowHidden: Boolean;
begin
  Result := FShowHidden;
end;

function TFilePanelModel.GetLastError: TVfsError;
begin
  Result := FLastError;
end;

procedure TFilePanelModel.SetWorkspaceReturnUri(const AURI: string);
begin
  FWorkspaceReturnUri := AURI;
end;

procedure TFilePanelModel.SetNeedleFilter(const ANeedle: string; AFuzzy: Boolean);
begin
  if (FNeedle = ANeedle) and (FNeedleFuzzy = AFuzzy) then
    Exit;
  FNeedle := ANeedle;
  FNeedleFuzzy := AFuzzy;
  if FPreparedReady then
  begin
    FNameWidth := -1;
    FRows := FPrepared;
    ApplyNeedle;
  end
  else
    RebuildSortedRows;
  NotifyChanged;
end;

procedure TFilePanelModel.SetFilterMask(const AMask: string);
begin
  if FFilterMask = AMask then
    Exit;
  FFilterMask := AMask;
  RebuildSortedRows;
  NotifyChanged;
end;

function TFilePanelModel.FilterActive: Boolean;
begin
  Result := FFilterMask <> '';
end;

function TFilePanelModel.FilterMask: string;
begin
  Result := FFilterMask;
end;

procedure TFilePanelModel.SetSort(AColumn: TPanelSortColumn; ADescending: Boolean;
  const APluginId: string);
begin
  if (FSortColumn = AColumn) and (FSortDescending = ADescending) and
     (FSortPluginId = APluginId) then
    Exit;
  FSortColumn := AColumn;
  FSortDescending := ADescending;
  FSortPluginId := APluginId;
  if Length(FRawRows) > 0 then
  begin
    RebuildSortedRows;
    NotifyChanged;
  end;
end;

procedure TFilePanelModel.SetSortByPriority(AValue: Boolean);
begin
  if FSortByPriority = AValue then
    Exit;
  FSortByPriority := AValue;
  if Length(FRawRows) > 0 then
  begin
    RebuildSortedRows;
    NotifyChanged;
  end;
end;

procedure TFilePanelModel.Refilter;
begin
  if FLoading or not SameVfsUri(FRowsURI, FURI) then
    Exit;
  RebuildSortedRows;
  NotifyChanged;
end;

procedure TFilePanelModel.Resort;
begin
  if (FSortByPriority or (FGroupBy <> pgbNone) or (FSortColumn = pscPlugin)) and (Length(FRawRows) > 0) then
  begin
    RebuildSortedRows;
    NotifyChanged;
  end;
end;

function TFilePanelModel.GetSortByPriority: Boolean;
begin
  Result := FSortByPriority;
end;

procedure TFilePanelModel.SetGroupBy(AValue: TPanelGroupBy);
begin
  if FGroupBy = AValue then
    Exit;
  FGroupBy := AValue;
  if Length(FRawRows) > 0 then
  begin
    RebuildSortedRows;
    NotifyChanged;
  end;
end;

function TFilePanelModel.GetGroupBy: TPanelGroupBy;
begin
  Result := FGroupBy;
end;

procedure TFilePanelModel.GetSort(out AColumn: TPanelSortColumn;
  out ADescending: Boolean);
begin
  AColumn := FSortColumn;
  ADescending := FSortDescending;
end;

function TFilePanelModel.GetURI: string;
begin
  Result := FURI;
end;

function TFilePanelModel.GetPluginId: string;
begin
  Result := PanelPluginRegistry.ResolvePlugin(FURI);
end;

function TFilePanelModel.GetWindowId: Integer;
begin
  Result := FWindowId;
end;

procedure TFilePanelModel.SetWindowId(AId: Integer);
begin
  FWindowId := AId;
end;

function TFilePanelModel.LongestNameWidth: Integer;
var
  I: Integer;
begin
  if (FNameWidth < 0) or (FWidthDirSlash <> GDirSlash) or
     (FWidthMarkLinks <> (GMarkLinks and not GShowPanelIcons)) then
  begin
    FWidthDirSlash := GDirSlash;
    FWidthMarkLinks := GMarkLinks and not GShowPanelIcons;
    FNameWidth := 0;
    for I := 0 to High(FRows) do
      if not FRows[I].IsParent then
        FNameWidth := Max(FNameWidth, TextDisplayWidth(PanelRowDisplayText(FRows[I], FWidthMarkLinks)));
  end;
  Result := FNameWidth;
end;

function ModelColumnCount(AMode: TPanelColumnMode; AListWidth: Integer;
  const AModel: IPanelModel): Integer;
var
  NameWidth: Integer;
begin
  if (AMode = pcmBrief) and (GBriefWidthMode <> bwmManual) and Assigned(AModel) then
  begin
    NameWidth := AModel.LongestNameWidth;
    // N columns need N - 1 dividers. The minimum width limits the count.
    if NameWidth > 0 then
      Exit(Min(BriefColumnCount(AListWidth),
        Max(1, (AListWidth + 1) div (NameWidth + PanelIconReserve + 1))));
  end;
  Result := PanelListColumnCount(AMode, AListWidth);
end;

function TFilePanelModel.ItemCount: Integer;
begin
  Result := Length(FRows);
end;

function TFilePanelModel.GetRow(AIndex: Integer): TPanelRow;
begin
  if (AIndex < 0) or (AIndex > High(FRows)) then
  begin
    Result := MakePanelRow('', False);
    Exit;
  end;
  Result := FRows[AIndex];
end;

function TFilePanelModel.GetRowJson(AIndex: Integer): string;
begin
  if (AIndex < 0) or (AIndex > High(FRows)) then
    Exit('');
  Result := PanelRowToJson(FRows[AIndex]);
end;

function TFilePanelModel.IsLoading: Boolean;
begin
  Result := FLoading;
end;

procedure TFilePanelModel.Close;
begin
  CancelPending;
  Inc(FGen);
  FURI := '';
  FRowsURI := '';
  FLastError := TVfsError.Ok;
  SetLength(FRawRows, 0);
  FNameWidth := -1;
  SetLength(FRows, 0);
  SetLength(FPrepared, 0);
  FPreparedReady := False;
  FLoading := False;
  if Assigned(FSlowNavTimer) then
    FSlowNavTimer.Enabled := False;
  NotifyChanged;
end;

procedure TFilePanelModel.Open(const AURI: string);
var
  URI, ReturnUri: string;
  Gen: Cardinal;
  Token: IJobCancelToken;
  KeepVisual: Boolean;
  Life: IModelLife;
begin
  URI := AURI;
  if URI = '' then
    Exit;
  if not Assigned(FVfs) then
    Exit;

  CancelPending;
  Inc(FGen);
  Gen := FGen;
  ReturnUri := FWorkspaceReturnUri;
  // Soft refresh / dir-watch: keep the previous list on screen until the new
  // list arrives - LoadingRows flash is the main panel blink on redraw.
  KeepVisual := SameVfsUri(FURI, URI) and (Length(FRows) > 0);
  // A mask typed for one kind of list (a plugin's services, a disk folder)
  // means nothing in another: without this a service filter hides every file
  // once the panel goes back to the disk.
  if (FURI <> '') and (FFilterMask <> '') and
     not SameText(TVfsUtils.ExtractScheme(FURI), TVfsUtils.ExtractScheme(URI)) then
    FFilterMask := '';
  FURI := URI;
  FLastError := TVfsError.Ok;
  FLoading := True;
  if not KeepVisual then
  begin
    FNameWidth := -1;
    FRows := LoadingRows;
    NotifyChanged;
  end;

  Token := TJobCancelToken.Create;
  FCancel := Token;
  Life := FLife;

  FVfs.ListDirectoryAsync(URI, Token,
    procedure(const AItems: TArray<TVfsEntry>; const AError: TVfsError)
    var
      Rows: TPanelRows;
      Msg: string;
      SortCol: TPanelSortColumn;
      SortDesc: Boolean;
      GroupBy: TPanelGroupBy;
    begin
      if not Life.Alive or (Gen <> FGen) then
        Exit;
      // The user declined a question of the backend (a login prompt, say):
      // replace the loading or waiting rows with a way back.
      if AError.Code = vecCancelled then
      begin
        ApplyRows(ErrorRows(URI, T('ui.panel.cancelled', 'Cancelled'), ReturnUri), Gen);
        FLastError := AError;
        Exit;
      end;
      FLastError := AError;
      if AError.Code = vecOk then
      begin
        // Build and pre-sort large folders off the UI thread so opening
        // folders with thousands of entries does not pause painting.
        if (Length(AItems) >= 512) and not IsFindUri(URI) and
           (FSortColumn <> pscPlugin) and not FSortByPriority then
        begin
          SortCol := FSortColumn;
          SortDesc := FSortDescending;
          GroupBy := FGroupBy;
          TTask.Run(
            procedure
            var
              Built: TPanelRows;
            begin
              if JobCancelRequested(Token) then
                Exit;
              Built := RowsFromVfsItems(URI, AItems, ReturnUri);
              if JobCancelRequested(Token) then
                Exit;
              if (SortCol <> pscNone) and (SortCol <> pscSize) and
                 (GroupBy = pgbNone) then
                SortPanelRows(Built, SortCol, SortDesc, False, '', False);
              if JobCancelRequested(Token) then
                Exit;
              TThread.Queue(nil,
                procedure
                begin
                  if not Life.Alive or (Gen <> FGen) then
                    Exit;
                  ApplyRows(Built, Gen);
                end);
            end);
          Exit;
        end;
        Rows := RowsFromVfsItems(URI, AItems, ReturnUri);
      end
      else
      begin
        case AError.Code of
          // The SFTP backend explains why (host key, missing key file, ...).
          vecAccessDenied:
            if (IsSftpUri(URI) or IsGenericVfsUri(URI)) and (AError.Message <> '') then
              Msg := AError.Message
            else
              Msg := 'Access denied';
          vecNotFound:
            if IsGenericVfsUri(URI) and (Trim(AError.Message) <> '') and
               not SameText(AError.Message, 'Not found') then
              Msg := AError.Message
            else
              Msg := 'Path not found';
          // The 7z plugin reports a file that no format opens this way.
          vecInvalidURI:
            if IsSevenZipUri(URI) then
              Msg := 'Not a supported archive'
            else
              Msg := 'Invalid path';
          vecNotSupported: Msg := 'Not a directory';
          vecIOError: Msg := AError.Message;
        else
          Msg := AError.Message;
        end;
        if Msg = '' then
          Msg := 'Error';
        Rows := ErrorRows(URI, Msg, ReturnUri);
      end;
      ApplyRows(Rows, Gen);
    end);

  // ListDirectoryAsync already runs off the UI thread, but a truly
  // unresponsive location (an unreachable network drive/share) can leave
  // that background thread blocked for a very long time -- Win32's
  // FindFirstFile-family calls cannot be cancelled mid-flight, so the token
  // above only stops a *not-yet-started* scan, and a query already in
  // progress is simply abandoned (harmless: ApplyRows' Gen check ignores it
  // if it ever does return after the user has moved on). Meanwhile the panel
  // would otherwise sit on a static "Reading..." forever with no sign
  // anything is wrong. This one-shot watchdog swaps in a "still trying"
  // status line instead -- FLoading/FGen are untouched, so if the real
  // listing does eventually answer (for this same navigation), ApplyRows
  // still replaces it with the genuine result or error as normal.
  // A find panel is an in-memory snapshot: it never waits on a server, and
  // each batch of a running search reopens it.
  if IsFindUri(URI) then
    Exit;
  FSlowNavGen := Gen;
  FSlowNavUri := URI;
  FSlowNavReturnUri := ReturnUri;
  if CoreTimerHasHostBackend and Assigned(FSlowNavTimer) then
  begin
    FSlowNavTimer.Enabled := False;
    FSlowNavTimer.Enabled := True;
  end
  else
    TThread.CreateAnonymousThread(
      procedure
      begin
        Sleep(cSlowNavigationHintMs);
        TThread.Queue(nil,
          procedure
          begin
            if not Life.Alive then
              Exit;
            if IsSftpUri(URI) or IsGenericVfsUri(URI) then
              ApplySlowHint(WaitingRows(T('ui.panel.waitingServer', 'Waiting for the server...')), Gen)
            else
              ApplySlowHint(ErrorRows(URI,
                T('ui.panel.notResponding',
                  'Not responding yet -- still trying (this can take a while on a slow/unreachable drive)...'),
                ReturnUri), Gen);
          end);
      end).Start;
end;

procedure TFilePanelModel.Refresh;
begin
  if FURI <> '' then
    Open(FURI);
end;

function TFilePanelModel.SetRowSize(const AURI: string; ASize: Int64;
  const ASizeText: string): Boolean;
var
  I: Integer;
  Changed: Boolean;
begin
  Result := False;
  if AURI = '' then
    Exit;
  Changed := False;
  for I := 0 to High(FRawRows) do
    if SameVfsUri(FRawRows[I].URI, AURI) then
    begin
      FRawRows[I].Size := ASize;
      FRawRows[I].SizeText := ASizeText;
      if FRawRows[I].IsDirectory then
        NoteKnownFolderSize(FRawRows[I].URI, ASize, ASizeText,
          FRawRows[I].ModificationTime);
      Changed := True;
      Break;
    end;
  if not Changed then
    Exit;
  if Pointer(FRows) <> Pointer(FRawRows) then
    for I := 0 to High(FRows) do
      if SameVfsUri(FRows[I].URI, AURI) then
      begin
        FRows[I].Size := ASize;
        FRows[I].SizeText := ASizeText;
        Break;
      end;
  if (Pointer(FPrepared) <> Pointer(FRawRows)) and (Pointer(FPrepared) <> Pointer(FRows)) then
    for I := 0 to High(FPrepared) do
      if SameVfsUri(FPrepared[I].URI, AURI) then
      begin
        FPrepared[I].Size := ASize;
        FPrepared[I].SizeText := ASizeText;
        Break;
      end;
  NotifyChanged;
  Result := True;
end;

initialization

finalization
  GKnownFolderSizes.Free;

end.

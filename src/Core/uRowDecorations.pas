unit uRowDecorations;

{ Name colors that plugins put on the rows of a folder (git status of the files,
  for one). A plugin hands over the colors of one folder as JSON; the panel list
  asks for the color of a row by folder and name while it draws. Main thread
  only. }

interface

uses
  System.UITypes;

const
  cRowDim: TAlphaColor = 0;
  cTopicRowVisibility = 'panel.rowVisibility';

type
  TRowVisibilityChange = class
    Key: string;
  end;

function RowHidingKey(const AFolderUri: string): string;
function RowHiddenByKey(const AKey, AName: string): Boolean;

/// <summary>Replaces the colors a plugin set for AFolderUri. AJson maps a row name
/// to a role ("ok", "warn", "error", "info", "accent", "neutral", "dim", "dim:N", "hide") or to "#RRGGBB";
/// an empty object or '' forgets the folder. Returns False for bad arguments.</summary>
function RowDecorationsSet(const APluginId, AFolderUri, AJson: string): Boolean;

/// <summary>Forgets everything the plugin set.</summary>
procedure RowDecorationsClearPlugin(const APluginId: string);

/// <summary>The name color for the row AName of AFolderUri; False when no plugin
/// colors it.</summary>
function RowDecorationColor(const AFolderUri, AName: string; out AColor: TAlphaColor): Boolean;

/// <summary>Precomputed folder key for RowDecorationColorByKey (avoids
/// re-normalizing AFolderUri for every visible row).</summary>
function RowDecorationFolderKey(const AFolderUri: string): string;
function RowDecorationColorByKey(const AFolderKey, AName: string; out AColor: TAlphaColor;
  out ADimPercent: Integer): Boolean;

/// <summary>True when any folder has colors (a cheap check before per-row lookups).</summary>
function RowDecorationsAny: Boolean;

implementation

uses
  System.SysUtils, System.JSON, System.Generics.Collections, uMessageBus;

type
  TRowMark = record
    Color: TAlphaColor;
    DimPercent: Integer;
  end;

  TFolderMarks = class
    PluginId: string;
    Key: string;
    Hidden: TDictionary<string, Boolean>;
    Names: TDictionary<string, TRowMark>;
    constructor Create;
    destructor Destroy; override;
  end;

const
  cMaxFolders = 8;
  cMaxNames = 20000;

var
  GFolders: TObjectList<TFolderMarks>;

constructor TFolderMarks.Create;
begin
  inherited Create;
  Hidden := TDictionary<string, Boolean>.Create;
  Names := TDictionary<string, TRowMark>.Create;
end;

destructor TFolderMarks.Destroy;
begin
  Hidden.Free;
  Names.Free;
  inherited;
end;

function FolderKey(const AUri: string): string;
begin
  Result := LowerCase(AUri);
  while (Length(Result) > 0) and (Result[Length(Result)] = '/') do
    SetLength(Result, Length(Result) - 1);
end;

function RowHidingKey(const AFolderUri: string): string;
var
  Marks: TFolderMarks;
begin
  Result := '';
  for Marks in GFolders do
    if Marks.Hidden.Count > 0 then
    begin
      if Result = '' then
        Result := FolderKey(AFolderUri);
      if Marks.Key = Result then
        Exit;
    end;
  Result := '';
end;

function RowHiddenByKey(const AKey, AName: string): Boolean;
var
  Name: string;
  Marks: TFolderMarks;
begin
  Result := False;
  if AKey = '' then
    Exit;
  Name := AName.TrimRight(['/']);
  if (Name = '') or (Name = '..') then
    Exit;
  for Marks in GFolders do
    if (Marks.Key = AKey) and Marks.Hidden.ContainsKey(Name) then
      Exit(True);
end;

procedure VisibilityChanged(const AKey: string);
var
  Change: TRowVisibilityChange;
begin
  Change := TRowVisibilityChange.Create;
  try
    Change.Key := AKey;
    MessageBus.Publish(cTopicRowVisibility, Change);
  finally
    Change.Free;
  end;
end;

function RoleColor(const AValue: string; out AColor: TAlphaColor;
  out ADimPercent: Integer): Boolean;
var
  V: Integer;
begin
  Result := True;
  ADimPercent := 40;
  // Explicit colors are opaque. Zero requests a blend with the row background.
  if SameText(AValue, 'dim') then
    AColor := cRowDim
  else if AValue.StartsWith('dim:', True) then
  begin
    AColor := cRowDim;
    Result := TryStrToInt(Copy(AValue, 5, MaxInt), ADimPercent) and
      (ADimPercent >= 0) and (ADimPercent <= 100);
  end
  else if SameText(AValue, 'ok') then
    AColor := $FF43A047
  else if SameText(AValue, 'warn') then
    AColor := $FFE0A000
  else if SameText(AValue, 'error') then
    AColor := $FFE53935
  else if SameText(AValue, 'info') then
    AColor := $FF42A5F5
  else if SameText(AValue, 'accent') then
    AColor := $FFAB47BC
  else if SameText(AValue, 'neutral') then
    AColor := $FF9E9E9E
  else if (Length(AValue) = 7) and (AValue[1] = '#') and TryStrToInt('$' + Copy(AValue, 2, 6), V) then
    AColor := TAlphaColor($FF000000 or Cardinal(V))
  else
  begin
    AColor := 0;
    Result := False;
  end;
end;

function IndexOfFolder(const APluginId, AKey: string): Integer;
var
  I: Integer;
begin
  for I := 0 to GFolders.Count - 1 do
    if (GFolders[I].Key = AKey) and (GFolders[I].PluginId = APluginId) then
      Exit(I);
  Result := -1;
end;

function RowDecorationsSet(const APluginId, AFolderUri, AJson: string): Boolean;
var
  Root: TJSONValue;
  Marks: TFolderMarks;
  Pair: TJSONPair;
  Mark: TRowMark;
  Key, RemovedKey: string;
  I: Integer;
begin
  Result := (APluginId <> '') and (AFolderUri <> '');
  if not Result then
    Exit;
  Key := FolderKey(AFolderUri);
  I := IndexOfFolder(APluginId, Key);
  Root := nil;
  if Trim(AJson) <> '' then
    Root := TJSONObject.ParseJSONValue(AJson);
  try
    if not (Root is TJSONObject) or (TJSONObject(Root).Count = 0) then
    begin
      if I >= 0 then
      begin
        if GFolders[I].Hidden.Count > 0 then
          RemovedKey := Key;
        GFolders.Delete(I);
        if RemovedKey <> '' then
          VisibilityChanged(RemovedKey);
      end;
      Exit;
    end;
    Marks := TFolderMarks.Create;
    try
      Marks.PluginId := APluginId;
      Marks.Key := Key;
      for Pair in TJSONObject(Root) do
      begin
        if not (Pair.JsonValue is TJSONString) then
          Continue;
        if SameText(Pair.JsonValue.Value, 'hide') then
          Marks.Hidden.AddOrSetValue(Pair.JsonString.Value, True)
        else if (Marks.Names.Count < cMaxNames) and
          RoleColor(Pair.JsonValue.Value, Mark.Color, Mark.DimPercent) then
          Marks.Names.AddOrSetValue(LowerCase(Pair.JsonString.Value), Mark);
      end;
    except
      Marks.Free;
      raise;
    end;
    if (I < 0) and (GFolders.Count >= cMaxFolders) then
      I := 0;
    if I >= 0 then
    begin
      if GFolders[I].Hidden.Count > 0 then
        RemovedKey := GFolders[I].Key;
      GFolders.Delete(I);
    end;
    GFolders.Add(Marks);
    if (Marks.Hidden.Count > 0) or (RemovedKey = Key) then
      VisibilityChanged(Key);
    if (RemovedKey <> '') and (RemovedKey <> Key) then
      VisibilityChanged(RemovedKey);
  finally
    Root.Free;
  end;
end;

procedure RowDecorationsClearPlugin(const APluginId: string);
var
  I: Integer;
  Keys: TArray<string>;
  Key: string;
begin
  for I := GFolders.Count - 1 downto 0 do
    if GFolders[I].PluginId = APluginId then
    begin
      if GFolders[I].Hidden.Count > 0 then
        Keys := Keys + [GFolders[I].Key];
      GFolders.Delete(I);
    end;
  for Key in Keys do
    VisibilityChanged(Key);
end;

function RowDecorationsAny: Boolean;
begin
  Result := GFolders.Count > 0;
end;

function RowDecorationFolderKey(const AFolderUri: string): string;
begin
  Result := FolderKey(AFolderUri);
end;

function RowDecorationColorByKey(const AFolderKey, AName: string; out AColor: TAlphaColor;
  out ADimPercent: Integer): Boolean;
var
  Name: string;
  Mark: TRowMark;
  I: Integer;
begin
  AColor := 0;
  ADimPercent := 0;
  Result := False;
  if (GFolders.Count = 0) or (AName = '') or (AFolderKey = '') then
    Exit;
  Name := LowerCase(AName);
  for I := GFolders.Count - 1 downto 0 do
    if (GFolders[I].Key = AFolderKey) and GFolders[I].Names.TryGetValue(Name, Mark) then
    begin
      if Result and (Mark.Color = cRowDim) then
        Continue;
      Result := True;
      AColor := Mark.Color;
      ADimPercent := Mark.DimPercent;
      if AColor <> cRowDim then
        Exit;
    end;
end;

function RowDecorationColor(const AFolderUri, AName: string; out AColor: TAlphaColor): Boolean;
var
  DimPercent: Integer;
begin
  Result := RowDecorationColorByKey(FolderKey(AFolderUri), AName, AColor, DimPercent);
end;

initialization
  GFolders := TObjectList<TFolderMarks>.Create(True);

finalization
  FreeAndNil(GFolders);

end.

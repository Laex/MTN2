unit uFindSession;

{ In-memory find:// sessions for Alt+F7 results as a virtual panel. }

interface

uses
  System.SysUtils, System.Generics.Collections,
  uFileFind;

type
  TFindSessionData = record
    Id: string;
    RootPath: string;
    Mask: string;
    Hits: TArray<TFindHit>;
    /// <summary>True when Ctrl+B opened this list. A second Ctrl+B leaves
    /// it. An Alt+F7 session leaves the flag clear.</summary>
    Branch: Boolean;
    /// <summary>Row that was current in RootPath when the branch opened.
    /// [..] selects it again.</summary>
    BranchOriginName: string;
    /// <summary>Cursor row minus scroll offset in that folder, so [..] can
    /// put the row back where it was. -1 when it was not recorded.</summary>
    BranchOriginViewPos: Integer;
  end;

function RegisterFindSession(const ARootPath, AMask: string;
  const AHits: TArray<TFindHit>): string;
/// <summary>Marks a session opened by Ctrl+B and remembers the row to
/// return to. Does nothing when the session is already gone.</summary>
procedure SetFindSessionBranch(const ASessionId, AOriginName: string;
  AOriginViewPos: Integer);
function UpdateFindSession(const ASessionId, ARootPath, AMask: string;
  const AHits: TArray<TFindHit>): Boolean;
function TryGetFindSession(const ASessionId: string;
  out AData: TFindSessionData): Boolean;
/// <summary>True when APath is a hit of the session or a folder holding one
/// (an operation on it changes the results).</summary>
function FindSessionTouchesPath(const ASessionId, APath: string): Boolean;
/// <summary>Hit paths of the session that are APaths or lie under them
/// (an empty path selects every hit).</summary>
function FindSessionHitsUnder(const ASessionId: string;
  const APaths: array of string): TArray<string>;
/// <summary>Drops the hits with the given paths; returns how many went.</summary>
function RemoveFindSessionHits(const ASessionId: string;
  const APaths: TArray<string>): Integer;
function TryGetFindSessionFromUri(const AURI: string;
  out AData: TFindSessionData): Boolean;
function FindSessionParentFileUri(const AFindUri: string): string;
function FindSessionTitle(const AFindUri: string): string;

function FindSourceSnapshots(const AUri: string; const Sources: TArray<string>): TArray<TFindHit>;
procedure RefreshFindSnapshot(const AUri: string; const Saved, Fresh: TFindHit);

implementation

uses
  uVfsTypes, uFindArchive;

var
  GLock: TObject;
  GNextId: Integer;
  GSessions: TDictionary<string, TFindSessionData>;

procedure EnsureStore;
begin
  if GSessions = nil then
  begin
    GSessions := TDictionary<string, TFindSessionData>.Create;
    GNextId := 1;
  end;
end;

function RegisterFindSession(const ARootPath, AMask: string;
  const AHits: TArray<TFindHit>): string;
var
  Data: TFindSessionData;
begin
  TMonitor.Enter(GLock);
  try
    EnsureStore;
    Result := IntToStr(GNextId);
    Inc(GNextId);
    Data.Id := Result;
    Data.RootPath := ExcludeTrailingPathDelimiter(ARootPath);
    Data.Mask := AMask;
    Data.Hits := AHits;
    Data.Branch := False;
    Data.BranchOriginName := '';
    Data.BranchOriginViewPos := -1;
    GSessions.AddOrSetValue(Result, Data);
  finally
    TMonitor.Exit(GLock);
  end;
end;

function UpdateFindSession(const ASessionId, ARootPath, AMask: string;
  const AHits: TArray<TFindHit>): Boolean;
var
  Id: string;
  Data: TFindSessionData;
begin
  Id := Trim(ASessionId);
  if Id = '' then
    Exit(False);
  TMonitor.Enter(GLock);
  try
    EnsureStore;
    // Keep branch-exit fields: only the listing changes. Rebuilding the
    // record here would drop them and a second Ctrl+B would refuse to leave.
    if not GSessions.TryGetValue(Id, Data) then
      Exit(False);
    Data.RootPath := ExcludeTrailingPathDelimiter(ARootPath);
    Data.Mask := AMask;
    Data.Hits := AHits;
    GSessions.AddOrSetValue(Id, Data);
    Result := True;
  finally
    TMonitor.Exit(GLock);
  end;
end;

procedure SetFindSessionBranch(const ASessionId, AOriginName: string;
  AOriginViewPos: Integer);
var
  Id: string;
  Data: TFindSessionData;
begin
  Id := Trim(ASessionId);
  if Id = '' then
    Exit;
  TMonitor.Enter(GLock);
  try
    EnsureStore;
    if not GSessions.TryGetValue(Id, Data) then
      Exit;
    Data.Branch := True;
    Data.BranchOriginName := AOriginName;
    Data.BranchOriginViewPos := AOriginViewPos;
    GSessions.AddOrSetValue(Id, Data);
  finally
    TMonitor.Exit(GLock);
  end;
end;

function TryGetFindSession(const ASessionId: string;
  out AData: TFindSessionData): Boolean;
begin
  TMonitor.Enter(GLock);
  try
    EnsureStore;
    Result := GSessions.TryGetValue(ASessionId, AData);
  finally
    TMonitor.Exit(GLock);
  end;
end;

function FindSourceSnapshots(const AUri: string; const Sources: TArray<string>): TArray<TFindHit>;
var
  Data: TFindSessionData;
  ByUri: TDictionary<string, Integer>;
  I, Index: Integer;
begin
  Result := nil;
  if not IsFindUri(AUri) then
    Exit;
  SetLength(Result, Length(Sources));
  ByUri := TDictionary<string, Integer>.Create;
  try
    if TryGetFindSessionFromUri(AUri, Data) then
      for I := 0 to High(Data.Hits) do
        ByUri.AddOrSetValue(FindHitUri(Data.Hits[I].Path), I);
    for I := 0 to High(Sources) do
      if ByUri.TryGetValue(Sources[I], Index) then
        Result[I] := Data.Hits[Index]
      else
        Result[I].Path := FileUriToPath(Sources[I]);
  finally
    ByUri.Free;
  end;
end;

procedure RefreshFindSnapshot(const AUri: string; const Saved, Fresh: TFindHit);
var
  Data: TFindSessionData;
  I: Integer;
begin
  if not Fresh.HasEntry or not TryGetFindSessionFromUri(AUri, Data) then
    Exit;
  Data.Hits := Copy(Data.Hits);
  for I := 0 to High(Data.Hits) do
    if SameLocalPath(Data.Hits[I].Path, Saved.Path) and
       (Data.Hits[I].FileIdentity = Saved.FileIdentity) and
       (Data.Hits[I].Entry.ModificationTime = Saved.Entry.ModificationTime) then
      Data.Hits[I] := Fresh;
  UpdateFindSession(Data.Id, Data.RootPath, Data.Mask, Data.Hits);
end;

function FindPathKey(const Path: string): string;
begin
  {$IFDEF MSWINDOWS}
  Result := LowerCase(Path);
  {$ELSE}
  Result := Path;
  {$ENDIF}
end;

function FindSessionTouchesPath(const ASessionId, APath: string): Boolean;
var
  Data: TFindSessionData;
  Dir, Hit: string;
  I: Integer;
begin
  if (APath = '') or not TryGetFindSession(ASessionId, Data) then
    Exit(False);
  Dir := FindPathKey(IncludeTrailingPathDelimiter(APath));
  for I := 0 to High(Data.Hits) do
  begin
    Hit := FindPathKey(Data.Hits[I].Path);
    if (Hit = FindPathKey(APath)) or Hit.StartsWith(Dir) then
      Exit(True);
  end;
  Result := False;
end;

function FindSessionHitsUnder(const ASessionId: string;
  const APaths: array of string): TArray<string>;
var
  Data: TFindSessionData;
  Hit, P, Dir: string;
  I, N: Integer;
  Match: Boolean;
begin
  SetLength(Result, 0);
  if not TryGetFindSession(ASessionId, Data) then
    Exit;
  SetLength(Result, Length(Data.Hits));
  N := 0;
  for I := 0 to High(Data.Hits) do
  begin
    Hit := FindPathKey(Data.Hits[I].Path);
    Match := False;
    for P in APaths do
    begin
      Dir := FindPathKey(IncludeTrailingPathDelimiter(P));
      if (P = '') or (Hit = FindPathKey(P)) or Hit.StartsWith(Dir) then
      begin
        Match := True;
        Break;
      end;
    end;
    if Match then
    begin
      Result[N] := Data.Hits[I].Path;
      Inc(N);
    end;
  end;
  SetLength(Result, N);
end;

function RemoveFindSessionHits(const ASessionId: string;
  const APaths: TArray<string>): Integer;
var
  Data: TFindSessionData;
  Gone: TDictionary<string, Boolean>;
  Kept: TArray<TFindHit>;
  P: string;
  I, N: Integer;
begin
  Result := 0;
  if (Length(APaths) = 0) or not TryGetFindSession(ASessionId, Data) then
    Exit;
  Gone := TDictionary<string, Boolean>.Create;
  try
    for P in APaths do
      Gone.AddOrSetValue(FindPathKey(P), True);
    SetLength(Kept, Length(Data.Hits));
    N := 0;
    for I := 0 to High(Data.Hits) do
      if not Gone.ContainsKey(FindPathKey(Data.Hits[I].Path)) then
      begin
        Kept[N] := Data.Hits[I];
        Inc(N);
      end;
  finally
    Gone.Free;
  end;
  Result := Length(Data.Hits) - N;
  if Result = 0 then
    Exit;
  SetLength(Kept, N);
  UpdateFindSession(ASessionId, Data.RootPath, Data.Mask, Kept);
end;

function TryGetFindSessionFromUri(const AURI: string;
  out AData: TFindSessionData): Boolean;
var
  Id: string;
begin
  Id := FindSessionIdFromUri(AURI);
  if Id = '' then
    Exit(False);
  Result := TryGetFindSession(Id, AData);
end;

function FindSessionParentFileUri(const AFindUri: string): string;
var
  Data: TFindSessionData;
begin
  Result := '';
  if not TryGetFindSessionFromUri(AFindUri, Data) then
    Exit;
  if Data.RootPath = '' then
    Exit;
  Result := PathToFileUri(Data.RootPath);
end;

function FindSessionTitle(const AFindUri: string): string;
var
  Data: TFindSessionData;
begin
  if TryGetFindSessionFromUri(AFindUri, Data) and (Data.Mask <> '') then
    Result := 'Find:' + Data.Mask
  else
    Result := 'Find';
end;

initialization
  GLock := TObject.Create;
  GSessions := nil;
  GNextId := 1;

finalization
  FreeAndNil(GSessions);
  FreeAndNil(GLock);

end.

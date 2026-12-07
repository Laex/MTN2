unit uEverythingService;

{ The search.files service of the Everything plugin (docs/PLUGIN_SERVICES.md): a request is
  answered from the Everything index. The worker runs the query, reads the size, times and
  attributes of each found file (the query returns names only), applies the size and date
  bounds, sends the hits in messages of at most 500 and then the response. Everything that
  is not running ends the call with -32002 before any hit, so the host falls back to its
  own walk. }

interface

uses
  uPluginHostAbi;

/// <summary>Registers the service with the host; False when the host is too old.</summary>
function RegisterEverythingService(AHost: PHostApiTable; const APluginId: string): Boolean;

/// <summary>Waits for the running workers to finish; call before the library is released.</summary>
procedure StopEverythingService;

implementation

uses
  System.SysUtils, uPluginServiceProvider, uSearchHitsJson, uSearchRequest, uEverythingFormat, uEverythingIpc;

const
  cServiceName = 'search.files';
  cHitsPerMessage = 500;
  cDefaultMaxResults = 50000;
  cDescribe =
    '{"protocolVersion":1,"name":"search.files","version":1,"title":"Everything",' +
    '"description":"Finds files and folders by name with the Everything index",' +
    '"inputSchema":{"type":"object","properties":{"root":{"type":"string"},"mask":{"type":"string"},' +
    '"subdirs":{"type":"boolean"},"caseSensitive":{"type":"boolean"}},"required":["root"]},' +
    '"capabilities":["name","mask","path","subdirs","case","words","folders","size","date","list"]}';

var
  GProvider: TServiceProvider;

// One indexed name under the same folder is enough: the mask really matched
// nothing. No name means the folder is not in the index.
function IndexHasAnyName(const AReq: TSearchRequest): Boolean;
var
  Probe: TSearchRequest;
  Found: TEvItems;
  Err: string;
begin
  Probe := AReq;
  Probe.Mask := '';
  Probe.Text := '';
  Probe.IncludeFolders := True;
  Probe.CaseSensitive := False;
  Probe.WholeWords := False;
  SetLength(Probe.Files, 0);
  Result := EverythingSearch(BuildEverythingQuery(Probe), 1, Found, Err) and
    (Length(Found) > 0);
end;

function EmptyAnswerNeedsWalk(const AReq: TSearchRequest): Boolean;
var
  Indexed: Boolean;
begin
  Indexed := True;
  if not EverythingRootIsRemote(AReq.Root) and (Length(AReq.Files) = 0) and
     not ((AReq.Text = '') and EverythingMaskIsEveryName(AReq.Mask)) then
    Indexed := IndexHasAnyName(AReq);
  Result := EverythingEmptyNeedsWalk(EverythingRootIsRemote(AReq.Root),
    Length(AReq.Files) > 0, (AReq.Text = '') and EverythingMaskIsEveryName(AReq.Mask),
    Indexed);
end;

procedure Answer(AJob: TServiceJob; const ARequestJson: string);
var
  Req: TSearchRequest;
  Items: TEvItems;
  Kept: TArray<TSearchHit>;
  Hit: TSearchHit;
  Err: string;
  I, Max, Sent, N: Integer;
  Truncated: Boolean;
begin
  if not ParseSearchRequest(ARequestJson, Req) then
  begin
    AJob.ReplyError(-32602, 'bad parameters');
    Exit;
  end;
  Max := Req.MaxResults;
  if Max <= 0 then
    Max := cDefaultMaxResults;
  if not EverythingSearch(BuildEverythingQuery(Req), cDefaultMaxResults, Items, Err) then
  begin
    AJob.ReplyError(-32002, Err);
    Exit;
  end;
  // An empty answer is the index missing the folder when the folder is a
  // network share, the mask keeps every name, or a follow-up query finds no
  // indexed name at all. A narrower mask that misses while the index still
  // has other names here is a real miss, and the host does not walk.
  if (Length(Items) = 0) and EmptyAnswerNeedsWalk(Req) then
  begin
    AJob.ReplyError(-32002, 'the folder is not indexed by Everything');
    Exit;
  end;
  Truncated := Length(Items) >= cDefaultMaxResults;

  // One allocation for the hits that fit. Growing the list per hit stalls
  // a search that returns tens of thousands of names.
  if Length(Items) < Max then
    SetLength(Kept, Length(Items))
  else
    SetLength(Kept, Max);
  N := 0;
  for I := 0 to High(Items) do
  begin
    if AJob.IsCancelled then
      Exit;
    Hit := NewSearchHit(ItemPath(Items[I]), Items[I].IsDir);
    if not ReadHitFileInfo(Hit) then
      Continue; // gone since Everything indexed it
    if SearchRequestHasBounds(Req) and not SearchRequestBoundsPass(Req, Hit.IsDir, Hit.Size, Hit.Modified) then
      Continue;
    if N >= Max then
    begin
      Truncated := True;
      Break;
    end;
    Kept[N] := Hit;
    Inc(N);
  end;
  SetLength(Kept, N);

  Sent := 0;
  while Sent < Length(Kept) do
  begin
    if AJob.IsCancelled then
      Exit;
    N := Length(Kept) - Sent;
    if N > cHitsPerMessage then
      N := cHitsPerMessage;
    AJob.Notify(BuildSearchHitsMessage(Kept, Sent, N));
    Inc(Sent, N);
  end;
  if AJob.IsCancelled then
    Exit;
  AJob.ReplyResult('{"content":[{"type":"text","text":"' + IntToStr(Length(Kept)) +
    ' found"}],"structuredContent":{"count":' + IntToStr(Length(Kept)) +
    ',"truncated":' + LowerCase(BoolToStr(Truncated, True)) + '}}');
end;

function RegisterEverythingService(AHost: PHostApiTable; const APluginId: string): Boolean;
begin
  FreeAndNil(GProvider);
  GProvider := TServiceProvider.Create(AHost, Answer);
  Result := GProvider.Register(APluginId, cServiceName, cDescribe, 50);
end;

procedure StopEverythingService;
begin
  FreeAndNil(GProvider);
end;

end.

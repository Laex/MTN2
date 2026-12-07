unit uEverythingFormat;

{ Pure helpers of the Everything plugin: the address of a search, and the reader of the
  result list that Everything sends back (EVERYTHING_IPC_LISTW).

    everything:///<query>      the files and folders that match the query

  The query is written as one path segment: "/" is %2F, "%" is %25. }

interface

uses
  uSearchRequest;

type
  TEvItem = record
    /// <summary>The folder that holds the item.</summary>
    Dir: string;
    Name: string;
    IsDir: Boolean;
  end;
  TEvItems = TArray<TEvItem>;

/// <summary>The Everything query that finds the names the request asks for under its root:
/// the folder scope, the mask as an OR group, case and whole-word switches, files only
/// unless folders are wanted. Size and date bounds are not in it (see SearchRequestBoundsPass).</summary>
function BuildEverythingQuery(const ARequest: TSearchRequest): string;
/// <summary>True when AMask keeps every file name: empty, "*", "*.*" or a
/// list of only those.</summary>
function EverythingMaskIsEveryName(const AMask: string): Boolean;
/// <summary>An empty Everything answer should be listed by the host walk.
/// A network folder and a mask of every name (AEveryName, with no text search)
/// are missing from the index. A narrower mask needs the walk only when a
/// follow-up query found no indexed name in the folder.</summary>
function EverythingEmptyNeedsWalk(ARemote, AHasFileList, AEveryName,
  AIndexHasNames: Boolean): Boolean;

function EvEncode(const AText: string): string;
function EvDecode(const AText: string): string;
function EverythingUri(const AQuery: string): string;
/// <summary>The query of an everything:/// address; False when it is another address.</summary>
function ParseEverythingUri(const AUri: string; out AQuery: string): Boolean;

/// <summary>True for a network path (\\server\share\...), which Everything does not index
/// unless the user added it as a folder to index.</summary>
function IsUncPath(const APath: string): Boolean;

/// <summary>The full path of an item.</summary>
function ItemPath(const AItem: TEvItem): string;

/// <summary>Reads the list Everything puts in the data of its WM_COPYDATA answer.
/// False when the block is too short or an offset points outside it.</summary>
function ParseIpcList(AData: Pointer; ASize: Integer; out AItems: TEvItems): Boolean;

/// <summary>The bytes of a query message (EVERYTHING_IPC_QUERYW): the reply window, the
/// message number it is answered with, the flags, the first result, the number of results
/// and the zero-terminated text.</summary>
function BuildIpcQuery(AReplyWnd: Cardinal; AReplyMessage: Cardinal; AMaxResults: Cardinal;
  const AQuery: string): TArray<Byte>;

implementation

uses
  System.SysUtils;

type
  TIpcListHeader = packed record
    TotFolders, TotFiles, TotItems: Cardinal;
    NumFolders, NumFiles, NumItems: Cardinal;
    Offset: Cardinal;
  end;
  PIpcListHeader = ^TIpcListHeader;

  TIpcItem = packed record
    Flags, FilenameOffset, PathOffset: Cardinal;
  end;
  PIpcItem = ^TIpcItem;

  TIpcQueryHeader = packed record
    ReplyWnd, ReplyMessage, SearchFlags, Offset, MaxResults: Cardinal;
  end;

const
  cFolderFlag = 1;

function EvEncode(const AText: string): string;
begin
  Result := AText.Replace('%', '%25').Replace('/', '%2F');
end;

function EvDecode(const AText: string): string;
var
  I: Integer;
  Code: string;
begin
  Result := '';
  I := 1;
  while I <= Length(AText) do
  begin
    Code := Copy(AText, I, 3);
    if (AText[I] = '%') and SameText(Code, '%2F') then
    begin
      Result := Result + '/';
      Inc(I, 3);
    end
    else if (AText[I] = '%') and (Code = '%25') then
    begin
      Result := Result + '%';
      Inc(I, 3);
    end
    else
    begin
      Result := Result + AText[I];
      Inc(I);
    end;
  end;
end;

function EverythingUri(const AQuery: string): string;
begin
  Result := 'everything:///' + EvEncode(AQuery);
end;

function ParseEverythingUri(const AUri: string; out AQuery: string): Boolean;
const
  cPrefix = 'everything:///';
begin
  AQuery := '';
  Result := SameText(Copy(AUri, 1, Length(cPrefix)), cPrefix);
  if Result then
    AQuery := EvDecode(Copy(AUri, Length(cPrefix) + 1, MaxInt));
end;

function IsUncPath(const APath: string): Boolean;
var
  P: string;
begin
  P := Trim(APath);
  Result := (Length(P) > 2) and (P[1] = '\') and (P[2] = '\') and
    not ((P[3] = '?') or (P[3] = '.'));
end;

function ItemPath(const AItem: TEvItem): string;
begin
  if AItem.Dir = '' then
    Exit(AItem.Name);
  if AItem.Dir[Length(AItem.Dir)] = '\' then
    Result := AItem.Dir + AItem.Name
  else
    Result := AItem.Dir + '\' + AItem.Name;
end;

// A zero-terminated UTF-16 string at AOffset of the block; False when it does not end inside.
function ReadWide(AData: Pointer; ASize: Integer; AOffset: Cardinal; out AText: string): Boolean;
var
  P: PWideChar;
  Limit: Integer;
  N: Integer;
begin
  AText := '';
  Result := False;
  if (AOffset >= Cardinal(ASize)) or (AOffset mod 2 <> 0) then
    Exit;
  P := PWideChar(PByte(AData) + AOffset);
  Limit := (ASize - Integer(AOffset)) div 2;
  N := 0;
  while (N < Limit) and (P[N] <> #0) do
    Inc(N);
  if N >= Limit then
    Exit;
  SetString(AText, P, N);
  Result := True;
end;

function ParseIpcList(AData: Pointer; ASize: Integer; out AItems: TEvItems): Boolean;
var
  Head: PIpcListHeader;
  Item: PIpcItem;
  I, N: Integer;
  E: TEvItem;
begin
  SetLength(AItems, 0);
  Result := False;
  if (AData = nil) or (ASize < SizeOf(TIpcListHeader)) then
    Exit;
  Head := PIpcListHeader(AData);
  if Int64(Head.NumItems) * SizeOf(TIpcItem) + SizeOf(TIpcListHeader) > ASize then
    Exit;
  N := Integer(Head.NumItems);
  SetLength(AItems, N);
  for I := 0 to N - 1 do
  begin
    Item := PIpcItem(PByte(AData) + SizeOf(TIpcListHeader) + I * SizeOf(TIpcItem));
    E := Default(TEvItem);
    E.IsDir := (Item.Flags and cFolderFlag) <> 0;
    if not ReadWide(AData, ASize, Item.FilenameOffset, E.Name) or
       not ReadWide(AData, ASize, Item.PathOffset, E.Dir) then
    begin
      SetLength(AItems, 0);
      Exit;
    end;
    AItems[I] := E;
  end;
  Result := True;
end;

function BuildIpcQuery(AReplyWnd: Cardinal; AReplyMessage: Cardinal; AMaxResults: Cardinal;
  const AQuery: string): TArray<Byte>;
var
  Head: TIpcQueryHeader;
begin
  Head := Default(TIpcQueryHeader);
  Head.ReplyWnd := AReplyWnd;
  Head.ReplyMessage := AReplyMessage;
  Head.MaxResults := AMaxResults;
  SetLength(Result, SizeOf(Head) + (Length(AQuery) + 1) * SizeOf(WideChar));
  Move(Head, Result[0], SizeOf(Head));
  if Length(AQuery) > 0 then
    Move(PWideChar(AQuery)^, Result[SizeOf(Head)], Length(AQuery) * SizeOf(WideChar));
  // The terminator is the last character; SetLength does not clear a reused block.
  Result[High(Result)] := 0;
  Result[High(Result) - 1] := 0;
end;

// One mask as an Everything term: a name without wildcards must equal the whole file name.
function MaskTerm(const AMask: string): string;
var
  M: string;
begin
  M := StringReplace(Trim(AMask), '"', '', [rfReplaceAll]);
  if M = '' then
    Exit('');
  if (Pos('*', M) = 0) and (Pos('?', M) = 0) then
    Result := 'wfn:"' + M + '"'
  else if Pos(' ', M) > 0 then
    Result := '"' + M + '"'
  else
    Result := M;
end;

function MaskQuery(const AMask: string): string;
var
  Parts: TArray<string>;
  Terms: TArray<string>;
  Part, Term: string;
begin
  Result := '';
  SetLength(Terms, 0);
  Parts := SplitSearchMasks(AMask);
  for Part in Parts do
  begin
    // *.* and * are every name, as in the built-in walk.
    if (Part = '*.*') or (Part = '*') then
      Exit('');
    Term := MaskTerm(Part);
    if Term <> '' then
    begin
      SetLength(Terms, Length(Terms) + 1);
      Terms[High(Terms)] := Term;
    end;
  end;
  if Length(Terms) = 0 then
    Exit('');
  if Length(Terms) = 1 then
    Result := Terms[0]
  else
    Result := '<' + string.Join('|', Terms) + '>';
end;

function EverythingMaskIsEveryName(const AMask: string): Boolean;
var
  Parts: TArray<string>;
  Part: string;
begin
  Parts := SplitSearchMasks(AMask);
  if Length(Parts) = 0 then
    Exit(True);
  for Part in Parts do
    if (Part <> '*') and (Part <> '*.*') then
      Exit(False);
  Result := True;
end;

function EverythingEmptyNeedsWalk(ARemote, AHasFileList, AEveryName,
  AIndexHasNames: Boolean): Boolean;
begin
  // A share is not in the default index, whatever the mask was.
  if ARemote then
    Exit(True);
  // The names were already chosen; an empty answer is that list, not the folder.
  if AHasFileList then
    Exit(False);
  if AEveryName then
    Exit(True);
  Result := not AIndexHasNames;
end;

function BuildEverythingQuery(const ARequest: TSearchRequest): string;
var
  Root, Mask: string;
begin
  Root := StringReplace(Trim(ARequest.Root), '"', '', [rfReplaceAll]);
  if (Length(Root) > 3) and (Root[Length(Root)] = '\') then
    SetLength(Root, Length(Root) - 1);
  if ARequest.Subdirs then
  begin
    if Root[Length(Root)] <> '\' then
      Root := Root + '\';
    Result := '"' + Root + '"';
  end
  else
    Result := 'parent:"' + Root + '"';
  if not ARequest.IncludeFolders then
    Result := 'file: ' + Result;
  if ARequest.CaseSensitive then
    Result := 'case: ' + Result;
  if ARequest.WholeWords then
    Result := 'ww: ' + Result;
  Mask := MaskQuery(ARequest.Mask);
  if Mask <> '' then
    Result := Result + ' ' + Mask;
end;

end.

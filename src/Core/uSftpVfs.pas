unit uSftpVfs;

{ Built-in backend for sftp://. One protocol,
  end-to-end, per the SDS: SFTP over the system OpenSSH `sftp` client in
  batch mode -- no bundled network/crypto library, no plugin, same
  ssh/sftp binaries the SSH console profile (uShellProfiles.pas) already
  requires. The `sftp -b -` batch-mode syntax is the same on Windows, Linux and
  macOS OpenSSH builds; starting the process is uPlatformProcess.

  URI: sftp://[user@]host[:port]/remote/path -- see uVfsTypes.pas
  (IsSftpUri/SftpAuthorityOf/SftpRemotePathOf/MakeSftpUri).

  Auth: no passwords handled here. -i <identityFile> is passed when a saved
  uSshConnections.pas entry matches the URI's host/port/user; otherwise
  authentication falls back to ssh-agent / ~/.ssh/config. -oBatchMode=yes
  fails fast instead of hanging. ConnectTimeout + ConnectionAttempts keep a
  dead host from blocking the UI; transfer timeouts are long, list/auth
  timeouts stay short. Cancel tokens kill the child process. Transient
  network errors retry once.

  Copy/Move: file:// <-> sftp://, and sftp:// <-> sftp:// via a local temp
  (OpenSSH batch sftp has no remote-to-remote copy). Same-host Move is
  `rename`. F5 is routed here by ClassifyVfsTransfer (vtrSftp).

  Known limitation: `ls -la` output is parsed heuristically (OpenSSH-server
  long-listing format). Non-OpenSSH SFTP servers with a differently-shaped
  `ls` may not parse cleanly. }

interface

uses
  uVfsTypes, uTextEncoding, uSshConnections;

type
  TSftpVirtualFileSystem = class(TInterfacedObject, IVirtualFileSystem)
  public
    procedure ListDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsListCallback);
    procedure DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
      ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
        AOnDone: TVfsBoolCallback);
    procedure CreateDirectoryAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsBoolCallback);
    procedure CopyAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure MoveAsync(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
      AOnProgress: TVfsProgressCallback; AOnDone: TVfsBoolCallback;
      AOverwrite: Boolean = False; APreserveTimestamps: Boolean = False);
    procedure ReadTextAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
    procedure ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
      ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
    procedure WriteTextAsync(const AURI, AText: string; AEncoding: TTextFileEncoding;
      ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
    procedure ExistsAsync(const AURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsExistsCallback);
    procedure GetFreeSpaceAsync(const ARootURI: string; ACancel: IJobCancelToken;
      AOnDone: TVfsFreeSpaceCallback);
  end;

/// <summary>Exposed for tests: parses one `sftp ls -la` output line into a
/// TVfsEntry. Returns False for ".", "..", blank lines, or lines that don't
/// start with a recognizable permissions string.</summary>
function ParseSftpLsLine(const ALine: string; out AEntry: TVfsEntry): Boolean;
function ParseSftpLsDate(const AMonth, ADay, ATimeOrYear: string): TDateTime;
/// <summary>Maps sftp.exe stdout/stderr + spawn outcome to a TVfsError.
/// Exposed for tests - no process is spawned.</summary>
function ClassifySftpFailure(const AOutput: string; AExitCode: Cardinal;
  ATimedOut, ACancelled: Boolean; const AURI: string): TVfsError;
function SftpFailureIsTransient(const AError: TVfsError): Boolean;
type
  TSftpLister = reference to function(const ARemoteDir: string;
    out AEntries: TArray<TVfsEntry>; out AError: TVfsError): Boolean;
/// <summary>Fails when a folder of the tree at ARemoteDir holds names this disk
/// cannot keep apart: `get -r` would write one over another. Exposed for
/// tests.</summary>
function CheckSftpTreeNames(const ARemoteDir: string; const AList: TSftpLister;
  out AError: TVfsError): Boolean;
/// <summary>A remote name as an argument of an sftp batch line, taken
/// literally. A name that cannot be written so becomes an unterminated quote,
/// which sftp rejects before doing anything. Exposed for tests.</summary>
function QuoteRemotePath(const APath: string): string;
/// <summary>The same for a path on this computer. Exposed for tests.</summary>
function QuoteLocalPath(const APath: string): string;
/// <summary>True when a recursive transfer left items out: sftp names them
/// and still reports success. Exposed for tests.</summary>
function SftpOutputSkippedItems(const AOutput: string): Boolean;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  System.DateUtils, System.StrUtils, System.SyncObjs, uPlatformProcess, uShellProfiles, uVfsUtils,
  uCopiedSource, uPlatformFileOps,
  uSourceStream, uPlatformPaths;

const
  cDefaultSftpPort = 22;
  cConnectTimeoutSec = 15;
  cListTimeoutMs = 20000;
  cTransferTimeoutMs = 30 * 60 * 1000;
  cTransientRetries = 1;
  cDefaultReadMaxBytes = 2 * 1024 * 1024;
  cSftpListCacheTtlMs = 5000;
  cSftpListCacheMaxEntries = 32;

type
  TSftpDirCacheItem = record
    Key: string;
    Authority: string;
    RemotePath: string;
    StampMs: UInt64;
    Entries: TArray<TVfsEntry>;
  end;

var
  GSftpCacheLock: TCriticalSection;
  GSftpCache: TArray<TSftpDirCacheItem>;

function NormalizeSftpCachePath(const APath: string): string;
begin
  Result := APath;
  while (Length(Result) > 1) and (Result[Length(Result)] = '/') do
    SetLength(Result, Length(Result) - 1);
  if Result = '' then
    Result := '/';
end;

function SftpParentRemotePath(const APath: string): string;
var
  Norm: string;
  Slash: Integer;
begin
  Norm := NormalizeSftpCachePath(APath);
  if Norm = '/' then
    Exit('/');
  Slash := LastDelimiter('/', Norm);
  if Slash <= 1 then
    Result := '/'
  else
    Result := Copy(Norm, 1, Slash - 1);
end;

function SftpCacheKey(const AAuthority, ARemotePath: string): string;
begin
  Result := LowerCase(AAuthority) + '|' + NormalizeSftpCachePath(ARemotePath);
end;

function SftpCacheTryGet(const AAuthority, ARemotePath: string;
  out AEntries: TArray<TVfsEntry>): Boolean;
var
  Key: string;
  NowMs: UInt64;
  I: Integer;
begin
  Result := False;
  Key := SftpCacheKey(AAuthority, ARemotePath);
  NowMs := TThread.GetTickCount64;
  GSftpCacheLock.Enter;
  try
    for I := 0 to High(GSftpCache) do
      if GSftpCache[I].Key = Key then
      begin
        if NowMs - GSftpCache[I].StampMs <= cSftpListCacheTtlMs then
        begin
          AEntries := Copy(GSftpCache[I].Entries);
          Exit(True);
        end;
        Exit(False);
      end;
  finally
    GSftpCacheLock.Leave;
  end;
end;

procedure SftpCachePut(const AAuthority, ARemotePath: string;
  const AEntries: TArray<TVfsEntry>);
var
  Key, NormAuth, NormPath: string;
  NowMs, OldestMs: UInt64;
  I, Slot: Integer;
begin
  NormAuth := LowerCase(AAuthority);
  NormPath := NormalizeSftpCachePath(ARemotePath);
  Key := NormAuth + '|' + NormPath;
  NowMs := TThread.GetTickCount64;
  GSftpCacheLock.Enter;
  try
    Slot := -1;
    for I := 0 to High(GSftpCache) do
      if GSftpCache[I].Key = Key then
      begin
        Slot := I;
        Break;
      end;
    if Slot < 0 then
    begin
      if Length(GSftpCache) < cSftpListCacheMaxEntries then
      begin
        Slot := Length(GSftpCache);
        SetLength(GSftpCache, Slot + 1);
      end
      else
      begin
        Slot := 0;
        OldestMs := GSftpCache[0].StampMs;
        for I := 1 to High(GSftpCache) do
          if GSftpCache[I].StampMs < OldestMs then
          begin
            OldestMs := GSftpCache[I].StampMs;
            Slot := I;
          end;
      end;
    end;
    GSftpCache[Slot].Key := Key;
    GSftpCache[Slot].Authority := NormAuth;
    GSftpCache[Slot].RemotePath := NormPath;
    GSftpCache[Slot].StampMs := NowMs;
    GSftpCache[Slot].Entries := Copy(AEntries);
  finally
    GSftpCacheLock.Leave;
  end;
end;

procedure SftpCacheInvalidate(const AAuthority, ARemotePath: string);
var
  NormAuth, NormPath, ParentPath, Prefix: string;
  I, WriteIdx: Integer;
  ItemPath: string;
  Drop: Boolean;
begin
  NormAuth := LowerCase(AAuthority);
  NormPath := NormalizeSftpCachePath(ARemotePath);
  ParentPath := SftpParentRemotePath(NormPath);
  if NormPath = '/' then
    Prefix := '/'
  else
    Prefix := NormPath + '/';
  GSftpCacheLock.Enter;
  try
    WriteIdx := 0;
    for I := 0 to High(GSftpCache) do
    begin
      Drop := False;
      if GSftpCache[I].Authority = NormAuth then
      begin
        ItemPath := GSftpCache[I].RemotePath;
        Drop := (ItemPath = NormPath) or (ItemPath = ParentPath) or
          ((Prefix = '/') or ItemPath.StartsWith(Prefix));
      end;
      if not Drop then
      begin
        if WriteIdx <> I then
          GSftpCache[WriteIdx] := GSftpCache[I];
        Inc(WriteIdx);
      end;
    end;
    SetLength(GSftpCache, WriteIdx);
  finally
    GSftpCacheLock.Leave;
  end;
end;

type
  TSftpFailRule = record
    Needle: string;
    Code: TVfsErrorCode;
    Friendly: string;
  end;

{ ---- sftp.exe batch-mode wrapper ------------------------------------------ }

function GetSftpExePath(out AExe: string): Boolean;
begin
  Result := FileExistsInPath(PlatformSftpExeName);
  if Result then
    AExe := PlatformSftpExeName
  else
    AExe := '';
end;

procedure AppendArgPair(var AArgs: TArray<string>; var AN: Integer;
  const ALeft, ARight: string);
begin
  SetLength(AArgs, AN + 2);
  AArgs[AN] := ALeft;
  AArgs[AN + 1] := ARight;
  Inc(AN, 2);
end;

function SftpBaseArgs(const AHost: string; APort: Integer;
  const AUser, AIdentityFile: string): TArray<string>;
var
  N: Integer;
  Target: string;
begin
  SetLength(Result, 0);
  N := 0;
  AppendArgPair(Result, N, '-b', '-');
  AppendArgPair(Result, N, '-o', 'BatchMode=yes');
  AppendArgPair(Result, N, '-o', 'ConnectTimeout=' + IntToStr(cConnectTimeoutSec));
  AppendArgPair(Result, N, '-o', 'ConnectionAttempts=1');
  if (APort <> 0) and (APort <> cDefaultSftpPort) then
    AppendArgPair(Result, N, '-P', IntToStr(APort));
  if AIdentityFile <> '' then
  begin
    AppendArgPair(Result, N, '-i', AIdentityFile);
    AppendArgPair(Result, N, '-o', 'IdentitiesOnly=yes');
  end;
  if AUser <> '' then
    Target := AUser + '@' + AHost
  else
    Target := AHost;
  SetLength(Result, N + 1);
  Result[N] := Target;
end;

/// <summary>Splits "[user@]host[:port]" (uVfsTypes.SftpAuthorityOf) into
/// parts. Port 0 means "use default (22)".</summary>
procedure SplitAuthority(const AAuthority: string; out AUser, AHost: string;
  out APort: Integer);
var
  At, Colon: Integer;
  HostPort: string;
begin
  AUser := '';
  APort := 0;
  At := Pos('@', AAuthority);
  if At > 0 then
  begin
    AUser := Copy(AAuthority, 1, At - 1);
    HostPort := Copy(AAuthority, At + 1, MaxInt);
  end
  else
    HostPort := AAuthority;
  Colon := Pos(':', HostPort);
  if Colon > 0 then
  begin
    AHost := Copy(HostPort, 1, Colon - 1);
    if not TryStrToInt(Copy(HostPort, Colon + 1, MaxInt), APort) then
      APort := 0;
  end
  else
    AHost := HostPort;
end;

function IdentityFileForTarget(const AUser, AHost: string; APort: Integer): string;
var
  Port: Integer;
  Conn: TSshConnection;
begin
  Result := '';
  Port := APort;
  if Port = 0 then
    Port := cDefaultSftpPort;
  if SshConnectionsFindByTarget(AHost, Port, AUser, Conn) then
    Result := Conn.IdentityFile;
end;

function MatchSftpFailRule(const AMsg, AURI: string;
  const ARules: array of TSftpFailRule; out AError: TVfsError): Boolean;
var
  I: Integer;
  Text: string;
begin
  for I := Low(ARules) to High(ARules) do
    if ContainsText(AMsg, ARules[I].Needle) then
    begin
      Text := ARules[I].Friendly;
      if Text = '' then
        Text := AMsg;
      AError := TVfsError.Make(ARules[I].Code, Text, AURI);
      Exit(True);
    end;
  Result := False;
end;

function SftpOutputLooksLikeAuthFailure(const AMsg: string): Boolean;
begin
  Result := ContainsText(AMsg, 'publickey') or
    ContainsText(AMsg, 'authentication failed') or
    (ContainsText(AMsg, 'permission denied') and
      (ContainsText(AMsg, 'password') or ContainsText(AMsg, 'keyboard-interactive')));
end;

function ClassifySftpFailure(const AOutput: string; AExitCode: Cardinal;
  ATimedOut, ACancelled: Boolean; const AURI: string): TVfsError;
const
  cConnectRules: array[0..9] of TSftpFailRule = (
    (Needle: 'host key verification failed'; Code: vecAccessDenied;
      Friendly: 'Host key verification failed. Accept the host once in a Terminal ' +
        'Workspace SSH session (Ctrl+Shift+N).'),
    (Needle: 'could not resolve hostname'; Code: vecNotFound;
      Friendly: 'Unknown SFTP host. Check the address in SSH/SFTP Connections.'),
    (Needle: 'connection refused'; Code: vecIOError;
      Friendly: 'SFTP connection refused. Is the host and port reachable?'),
    (Needle: 'network is unreachable'; Code: vecIOError;
      Friendly: 'SFTP network unreachable. Check the connection and retry.'),
    (Needle: 'no route to host'; Code: vecIOError;
      Friendly: 'SFTP network unreachable. Check the connection and retry.'),
    (Needle: 'connection timed out'; Code: vecIOError;
      Friendly: 'SFTP connection timed out. Check the network and retry.'),
    (Needle: 'connection timedout'; Code: vecIOError;
      Friendly: 'SFTP connection timed out. Check the network and retry.'),
    (Needle: 'connection reset'; Code: vecIOError;
      Friendly: 'SFTP connection dropped. Retry the operation.'),
    (Needle: 'broken pipe'; Code: vecIOError;
      Friendly: 'SFTP connection dropped. Retry the operation.'),
    (Needle: 'connection closed'; Code: vecIOError;
      Friendly: 'SFTP connection dropped. Retry the operation.')
  );
  cPathRules: array[0..1] of TSftpFailRule = (
    (Needle: 'no such file'; Code: vecNotFound; Friendly: ''),
    (Needle: 'permission denied'; Code: vecAccessDenied; Friendly: '')
  );
var
  Msg: string;
begin
  if ACancelled then
    Exit(TVfsError.Make(vecCancelled, 'Cancelled', AURI));
  Msg := Trim(AOutput);
  if MatchSftpFailRule(Msg, AURI, cConnectRules, Result) then
    Exit;
  if SftpOutputLooksLikeAuthFailure(Msg) then
    Exit(TVfsError.Make(vecAccessDenied,
      'SFTP authentication failed. The panel uses a key or ssh-agent ' +
      '(no password). Set Identity file in Commands -> SSH/SFTP Connections...', AURI));
  if MatchSftpFailRule(Msg, AURI, cPathRules, Result) then
    Exit;
  if ATimedOut then
    Exit(TVfsError.Make(vecIOError,
      'SFTP timed out. Check the network and retry.', AURI));
  if Msg = '' then
    Msg := Format('sftp exited with code %d', [AExitCode]);
  Result := TVfsError.Make(vecIOError, Msg, AURI);
end;

function SftpFailureIsTransient(const AError: TVfsError): Boolean;
var
  Msg: string;
begin
  Result := False;
  if AError.Code <> vecIOError then
    Exit;
  Msg := LowerCase(AError.Message);
  Result := ContainsText(Msg, 'timed out') or ContainsText(Msg, 'dropped') or
    ContainsText(Msg, 'unreachable') or ContainsText(Msg, 'refused') or
    ContainsText(Msg, 'did not respond');
end;

function ErrorFromSpawn(ASpawn: TSpawnResult; const AOutput: string;
  AExitCode: Cardinal; const AURI: string; out AError: TVfsError): Boolean;
begin
  Result := False;
  case ASpawn of
    srCancelled:
      AError := TVfsError.Make(vecCancelled, 'Cancelled', AURI);
    srSpawnFailed:
      AError := TVfsError.Make(vecIOError, 'Cannot start the sftp client', AURI);
    srTimeout:
      AError := ClassifySftpFailure(AOutput, AExitCode, True, False, AURI);
    srOk:
      if AExitCode = 0 then
      begin
        AError := TVfsError.Ok;
        Exit(True);
      end
      else
        AError := ClassifySftpFailure(AOutput, AExitCode, False, False, AURI);
  end;
end;

function RunSftpBatch(const AAuthority, ABatchCommands: string;
  ATimeoutMs: Cardinal; ACancel: IJobCancelToken; ARetries: Integer;
  out AOutput: string; out AError: TVfsError): Boolean;
var
  Exe, User, Host, Identity, URI: string;
  Port: Integer;
  Args: TArray<string>;
  ExitCode: Cardinal;
  Attempt: Integer;
begin
  AOutput := '';
  AError := TVfsError.Ok;
  URI := MakeSftpUri(AAuthority, '/');
  if not GetSftpExePath(Exe) then
  begin
    AError := TVfsError.Make(vecIOError,
      'sftp not found in PATH. Install the OpenSSH client.', URI);
    Exit(False);
  end;
  SplitAuthority(AAuthority, User, Host, Port);
  Identity := IdentityFileForTarget(User, Host, Port);
  if (Identity <> '') and (not TFile.Exists(Identity)) then
  begin
    AError := TVfsError.Make(vecAccessDenied,
      'Identity file not found: ' + Identity +
      '. Edit Commands -> SSH/SFTP Connections... or use ssh-agent.', URI);
    Exit(False);
  end;
  Args := SftpBaseArgs(Host, Port, User, Identity);
  Attempt := 0;
  repeat
    if JobCancelRequested(ACancel) then
    begin
      AError := TVfsError.Make(vecCancelled, 'Cancelled', URI);
      Exit(False);
    end;
    if ErrorFromSpawn(PlatformRunCaptured(Exe, Args, ABatchCommands, ATimeoutMs,
      ACancel, AOutput, ExitCode), AOutput, ExitCode, URI, AError) then
      Exit(True);
    if (Attempt >= ARetries) or (not SftpFailureIsTransient(AError)) then
      Exit(False);
    Inc(Attempt);
  until False;
end;

function NewTempFileName(const APrefix: string): string;
var
  G: TGUID;
begin
  CreateGUID(G);
  Result := TPath.Combine(TPath.GetTempPath,
    APrefix + LowerCase(Copy(GUIDToString(G), 2, 36)) + '.tmp');
end;

procedure DeleteLocalTemp(const APath: string);
begin
  if APath = '' then
    Exit;
  if TFile.Exists(APath) then
    TFile.Delete(APath)
  else if TDirectory.Exists(APath) then
    TDirectory.Delete(APath, True);
end;

// Quotes keep '*', '?' and '[' from matching other names. There is no escape
// to lean on: sftp.exe on Windows reads every backslash as a '/', so a name is
// refused when no kind of quote can hold it.
function QuoteRemotePath(const APath: string): string;
const
  cRejected = '"';
begin
  if (Pos('\', APath) > 0) or (Pos(#10, APath) > 0) or (Pos(#13, APath) > 0) then
    Result := cRejected
  else if Pos('"', APath) = 0 then
    Result := '"' + APath + '"'
  else if Pos('''', APath) = 0 then
    Result := '''' + APath + ''''
  else
    Result := cRejected;
end;

function QuoteLocalPath(const APath: string): string;
begin
  // A Windows name holds no '"', and its backslashes are separators.
  if PathDelim = '\' then
    Result := '"' + APath + '"'
  else
    Result := QuoteRemotePath(APath);
end;

function SftpOutputSkippedItems(const AOutput: string): Boolean;
begin
  Result := ContainsText(AOutput, 'not a regular file');
end;

function RunSftpLine(const AAuthority, ALine: string; ATimeoutMs: Cardinal;
  ACancel: IJobCancelToken; ARetries: Integer; out AOutput: string;
  out AError: TVfsError): Boolean;
begin
  Result := RunSftpBatch(AAuthority, ALine + #10, ATimeoutMs, ACancel, ARetries,
    AOutput, AError);
  if Result then
    AError := TVfsError.Ok;
end;

{ ---- `ls -la` parsing ------------------------------------------------------ }

function SplitLsFields(const ALine: string; out AFields: TArray<string>;
  out ANameStart: Integer): Boolean;
var
  Len, I, FieldStart, FieldCount: Integer;
begin
  Result := False;
  SetLength(AFields, 8);
  Len := Length(ALine);
  I := 1;
  FieldCount := 0;
  while (FieldCount < 8) and (I <= Len) do
  begin
    while (I <= Len) and (ALine[I] = ' ') do
      Inc(I);
    if I > Len then
      Break;
    FieldStart := I;
    while (I <= Len) and (ALine[I] <> ' ') do
      Inc(I);
    AFields[FieldCount] := Copy(ALine, FieldStart, I - FieldStart);
    Inc(FieldCount);
  end;
  if FieldCount < 8 then
    Exit;
  while (I <= Len) and (ALine[I] = ' ') do
    Inc(I);
  ANameStart := I;
  Result := ANameStart <= Len;
end;

function ParseSftpLsDate(const AMonth, ADay, ATimeOrYear: string): TDateTime;
const
  cMonths: array[1..12] of string = ('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');
var
  M, D, Y, HH, MM, ColonPos: Integer;
  I: Integer;
begin
  Result := 0;
  M := 0;
  for I := 1 to 12 do
    if SameText(AMonth, cMonths[I]) then
    begin
      M := I;
      Break;
    end;
  if M = 0 then
    Exit;
  if not TryStrToInt(Trim(ADay), D) then
    Exit;
  ColonPos := Pos(':', ATimeOrYear);
  HH := 0;
  MM := 0;
  if ColonPos > 0 then
  begin
    Y := YearOf(Now);
    TryStrToInt(Copy(ATimeOrYear, 1, ColonPos - 1), HH);
    TryStrToInt(Copy(ATimeOrYear, ColonPos + 1, MaxInt), MM);
  end
  else if not TryStrToInt(Trim(ATimeOrYear), Y) then
    Y := YearOf(Now);
  try
    Result := EncodeDate(Y, M, D) + EncodeTime(HH, MM, 0, 0);
  except
    Result := 0;
  end;
end;

function ParseSftpLsLine(const ALine: string; out AEntry: TVfsEntry): Boolean;
var
  Fields: TArray<string>;
  NameStart: Integer;
  Perms, Name: string;
  ArrowPos: Integer;
  SizeVal: Int64;
begin
  Result := False;
  AEntry := Default(TVfsEntry);
  if not SplitLsFields(ALine, Fields, NameStart) then
    Exit;
  Perms := Fields[0];
  if (Perms = '') or not CharInSet(Perms[1], ['d', '-', 'l', 'b', 'c', 'p', 's']) then
    Exit;
  Name := Copy(ALine, NameStart, MaxInt);
  if Perms[1] = 'l' then
  begin
    ArrowPos := Pos(' -> ', Name);
    if ArrowPos > 0 then
      Name := Copy(Name, 1, ArrowPos - 1);
    AEntry.IsLink := True;
  end;
  Name := Name.TrimRight([#13]);
  // Some sftp clients print each entry with its directory ("/boot", "/.."),
  // others only the bare name; a file name never contains '/'.
  Name := Copy(Name, LastDelimiter('/', Name) + 1, MaxInt);
  if (Name = '.') or (Name = '..') or (Name = '') then
    Exit;
  AEntry.Name := Name;
  AEntry.Extension := Copy(SafeExtension(Name), 2, MaxInt);
  AEntry.IsDirectory := (Perms[1] = 'd');
  if not TryStrToInt64(Fields[4], SizeVal) then
    SizeVal := 0;
  AEntry.Size := SizeVal;
  AEntry.ModificationTime := ParseSftpLsDate(Fields[5], Fields[6], Fields[7]);
  Result := True;
end;

function SftpListEntries(const AAuthority, ARemotePath: string;
  ACancel: IJobCancelToken; out AEntries: TArray<TVfsEntry>;
  out AError: TVfsError; AUseCache: Boolean = False): Boolean;
var
  Output: string;
  Lines: TArray<string>;
  Line: string;
  Entry: TVfsEntry;
  Items: TList<TVfsEntry>;
begin
  SetLength(AEntries, 0);
  if AUseCache and SftpCacheTryGet(AAuthority, ARemotePath, AEntries) then
  begin
    AError := TVfsError.Ok;
    Exit(True);
  end;
  if not RunSftpLine(AAuthority, 'ls -la ' + QuoteRemotePath(ARemotePath),
    cListTimeoutMs, ACancel, cTransientRetries, Output, AError) then
    Exit(False);
  Items := TList<TVfsEntry>.Create;
  try
    Lines := Output.Split([#10]);
    for Line in Lines do
      if ParseSftpLsLine(Line, Entry) then
        Items.Add(Entry);
    AEntries := Items.ToArray;
  finally
    Items.Free;
  end;
  SftpCachePut(AAuthority, ARemotePath, AEntries);
  AError := TVfsError.Ok;
  Result := True;
end;

function SftpExists(const AAuthority, ARemotePath: string;
  ACancel: IJobCancelToken; out AExists, AIsDir: Boolean;
  out AError: TVfsError): Boolean;
var
  Parent, Base: string;
  Entries: TArray<TVfsEntry>;
  E: TVfsEntry;
  Slash: Integer;
begin
  AExists := False;
  AIsDir := False;
  if ARemotePath = '/' then
  begin
    AExists := True;
    AIsDir := True;
    AError := TVfsError.Ok;
    Exit(True);
  end;
  Slash := LastDelimiter('/', ARemotePath);
  if Slash <= 1 then
  begin
    Parent := '/';
    Base := Copy(ARemotePath, 2, MaxInt);
  end
  else
  begin
    Parent := Copy(ARemotePath, 1, Slash - 1);
    Base := Copy(ARemotePath, Slash + 1, MaxInt);
  end;
  if not SftpListEntries(AAuthority, Parent, ACancel, Entries, AError, True) then
    Exit(False);
  // A server may tell 'a' from 'A': the exact name wins.
  for E in Entries do
    if SameText(E.Name, Base) and ((not AExists) or (E.Name = Base)) then
    begin
      AExists := True;
      AIsDir := E.IsDirectory;
      if E.Name = Base then
        Break;
    end;
  AError := TVfsError.Ok;
  Result := True;
end;

function SftpMkdir(const AAuthority, ARemotePath: string;
  ACancel: IJobCancelToken; out AError: TVfsError): Boolean;
var
  Output: string;
begin
  if not RunSftpLine(AAuthority, 'mkdir ' + QuoteRemotePath(ARemotePath),
    cListTimeoutMs, ACancel, 0, Output, AError) then
  begin
    if ContainsText(Output, 'Failure') and ContainsText(Output, 'exist') then
      AError := TVfsError.Make(vecAlreadyExists, Trim(Output),
        MakeSftpUri(AAuthority, ARemotePath));
    Exit(False);
  end;
  SftpCacheInvalidate(AAuthority, ARemotePath);
  AError := TVfsError.Ok;
  Result := True;
end;

function SftpDelete(const AAuthority, ARemotePath: string; AIsDir: Boolean;
  ACancel: IJobCancelToken; out AError: TVfsError): Boolean;
var
  Output: string;
begin
  Result := RunSftpLine(AAuthority, IfThen(AIsDir, 'rmdir ', 'rm ') +
    QuoteRemotePath(ARemotePath), cListTimeoutMs, ACancel, cTransientRetries,
    Output, AError);
  if Result then
    SftpCacheInvalidate(AAuthority, ARemotePath);
end;

function FailTransfer(out AError: TVfsError; ACode: TVfsErrorCode;
  const AMsg, AURI: string): Boolean;
begin
  AError := TVfsError.Make(ACode, AMsg, AURI);
  Result := False;
end;

function CheckSftpTreeNames(const ARemoteDir: string; const AList: TSftpLister;
  out AError: TVfsError): Boolean;
var
  Entries: TArray<TVfsEntry>;
  Entry: TVfsEntry;
  Problem: string;
begin
  if not AList(ARemoteDir, Entries, AError) then
    Exit(False);
  Problem := LocalNamesProblem(Entries);
  if Problem <> '' then
  begin
    AError := TVfsError.Make(vecIOError, Problem + ' (in ' + ARemoteDir + ')',
      ARemoteDir);
    Exit(False);
  end;
  for Entry in Entries do
    if Entry.IsDirectory and
       not CheckSftpTreeNames(ARemoteDir.TrimRight(['/']) + '/' + Entry.Name,
         AList, AError) then
      Exit(False);
  AError := TVfsError.Ok;
  Result := True;
end;

// ASkipped is set, never cleared: one report covers a whole transfer.
function SftpGetToLocal(const AAuthority, ARemotePath, ALocalPath: string;
  ARecursive: Boolean; ACancel: IJobCancelToken; var ASkipped: Boolean;
  out AError: TVfsError): Boolean;
var
  Output: string;
begin
  // POSIX disks keep every name an SFTP server has.
  if ARecursive and not PlatformPosixPaths and
     not CheckSftpTreeNames(ARemotePath,
       function(const ADir: string; out AEntries: TArray<TVfsEntry>;
         out AListError: TVfsError): Boolean
       begin
         Result := SftpListEntries(AAuthority, ADir, ACancel, AEntries, AListError);
       end, AError) then
    Exit(False);
  Result := RunSftpLine(AAuthority, IfThen(ARecursive, 'get -r ', 'get ') +
    QuoteRemotePath(ARemotePath) + ' ' + QuoteLocalPath(ALocalPath),
    cTransferTimeoutMs, ACancel, cTransientRetries, Output, AError);
  if Result and ARecursive and SftpOutputSkippedItems(Output) then
    ASkipped := True;
end;

function SkippedItemsError(const AURI: string): TVfsError;
begin
  Result := TVfsError.Make(vecIOError,
    'Some items are not regular files (links, devices) and were not transferred',
    AURI);
end;

function KindClashError(const AAuthority, ARemotePath: string): TVfsError;
begin
  Result := TVfsError.Make(vecAlreadyExists,
    'A file and a folder share the name ' + ARemotePath,
    MakeSftpUri(AAuthority, ARemotePath));
end;

function SftpRename(const AAuthority, AFrom, ATo: string; ACancel: IJobCancelToken;
  out AError: TVfsError): Boolean;
var
  Output: string;
begin
  Result := RunSftpLine(AAuthority, 'rename ' + QuoteRemotePath(AFrom) + ' ' +
    QuoteRemotePath(ATo), cListTimeoutMs, ACancel, 0, Output, AError);
  if Result then
  begin
    SftpCacheInvalidate(AAuthority, AFrom);
    SftpCacheInvalidate(AAuthority, ATo);
  end;
end;

// The bytes land in APart first. ADest is renamed aside and restored if the
// part cannot take its name, so a failed transfer does not leave a partial
// file under the real name or erase the previous one. A folder is never moved
// aside: removing a full one fails, which would leave its content under a
// temporary name.
function CommitRemotePath(const AAuthority, APart, ADest: string; AIsDir: Boolean;
  ACancel: IJobCancelToken; out AError: TVfsError): Boolean;
var
  Exists, DestIsDir: Boolean;
  Hold: string;
  HoldErr: TVfsError;
begin
  Result := False;
  if not SftpExists(AAuthority, ADest, ACancel, Exists, DestIsDir, AError) then
  begin
    SftpDelete(AAuthority, APart, AIsDir, ACancel, HoldErr);
    Exit;
  end;
  if not Exists then
  begin
    Result := SftpRename(AAuthority, APart, ADest, ACancel, AError);
    if not Result then
      SftpDelete(AAuthority, APart, AIsDir, ACancel, HoldErr);
    Exit;
  end;
  if AIsDir or DestIsDir then
  begin
    AError := KindClashError(AAuthority, ADest);
    SftpDelete(AAuthority, APart, AIsDir, ACancel, HoldErr);
    Exit;
  end;
  // A fixed suffix would clash with a real file of that name, and a leftover
  // from an interrupted transfer would block every later replace.
  Hold := ADest + '.mtnhold' + IntToStr(TThread.GetTickCount);
  if not SftpRename(AAuthority, ADest, Hold, ACancel, AError) then
  begin
    SftpDelete(AAuthority, APart, AIsDir, ACancel, HoldErr);
    Exit;
  end;
  if not SftpRename(AAuthority, APart, ADest, ACancel, AError) then
  begin
    SftpRename(AAuthority, Hold, ADest, ACancel, HoldErr);
    SftpDelete(AAuthority, APart, AIsDir, ACancel, HoldErr);
    Exit;
  end;
  SftpDelete(AAuthority, Hold, False, ACancel, HoldErr);
  Result := True;
end;

// Uploads to a name no folder holds, or over a file.
function SftpPutPart(const AAuthority, ALocalPath, ARemotePath: string;
  ARecursive: Boolean; ACancel: IJobCancelToken; var ASkipped: Boolean;
  out AError: TVfsError): Boolean;
var
  Output, Part: string;
  CleanupErr: TVfsError;
begin
  Part := ARemotePath + '.mtnpart' + IntToStr(TThread.GetTickCount);
  Result := RunSftpLine(AAuthority, IfThen(ARecursive, 'put -r ', 'put ') +
    QuoteLocalPath(ALocalPath) + ' ' + QuoteRemotePath(Part),
    cTransferTimeoutMs, ACancel, cTransientRetries, Output, AError);
  if not Result then
  begin
    // The transfer error stays in AError; cleanup must not replace it.
    SftpDelete(AAuthority, Part, ARecursive, ACancel, CleanupErr);
    Exit;
  end;
  if ARecursive and SftpOutputSkippedItems(Output) then
    ASkipped := True;
  Result := CommitRemotePath(AAuthority, Part, ARemotePath, ARecursive, ACancel, AError);
end;

// Uploads into a folder that already exists: what only it holds stays.
function SftpMergeUpload(const AAuthority, ALocalDir, ARemoteDir: string;
  ACancel: IJobCancelToken; var ASkipped: Boolean; out AError: TVfsError): Boolean;
var
  Remote: TArray<TVfsEntry>;
  Local: TArray<TSearchRec>;
  SR: TSearchRec;
  E: TVfsEntry;
  ChildLocal, ChildRemote: string;
  Found, FoundIsDir, ChildIsDir: Boolean;
begin
  if not SftpListEntries(AAuthority, ARemoteDir, ACancel, Remote, AError) then
    Exit(False);
  AError := TVfsError.Ok;
  if not TryListFolder(ALocalDir, Local, AError) then
    Exit(False);
  for SR in Local do
  begin
    ChildLocal := SafeCombinePath(ALocalDir, SR.Name);
    ChildRemote := ARemoteDir.TrimRight(['/']) + '/' + SR.Name;
    if JobCancelRequested(ACancel) then
      Exit(FailTransfer(AError, vecCancelled, 'Cancelled',
        MakeSftpUri(AAuthority, ChildRemote)));
    // 'put -r' leaves a symlink out; on Windows it follows a junction.
    if (PathDelim = '/') and PlatformIsLinkNode(ChildLocal) then
    begin
      ASkipped := True;
      Continue;
    end;
    ChildIsDir := LocalPathIsDirectory(ChildLocal);
    Found := False;
    FoundIsDir := False;
    for E in Remote do
      if E.Name = SR.Name then
      begin
        Found := True;
        FoundIsDir := E.IsDirectory;
        Break;
      end;
    if Found and (FoundIsDir <> ChildIsDir) then
    begin
      AError := KindClashError(AAuthority, ChildRemote);
      Exit(False);
    end;
    if Found and ChildIsDir then
    begin
      if not SftpMergeUpload(AAuthority, ChildLocal, ChildRemote, ACancel,
        ASkipped, AError) then
        Exit(False);
    end
    else if not SftpPutPart(AAuthority, ChildLocal, ChildRemote, ChildIsDir,
      ACancel, ASkipped, AError) then
      Exit(False);
  end;
  Result := True;
end;

function SftpPutFromLocal(const AAuthority, ALocalPath, ARemotePath: string;
  ARecursive: Boolean; ACancel: IJobCancelToken; var ASkipped: Boolean;
  out AError: TVfsError): Boolean;
var
  Exists, DestIsDir: Boolean;
begin
  if not SftpExists(AAuthority, ARemotePath, ACancel, Exists, DestIsDir, AError) then
    Exit(False);
  if Exists and (DestIsDir <> ARecursive) then
  begin
    AError := KindClashError(AAuthority, ARemotePath);
    Exit(False);
  end;
  if Exists and ARecursive then
    Result := SftpMergeUpload(AAuthority, ALocalPath, ARemotePath, ACancel,
      ASkipped, AError)
  else
    Result := SftpPutPart(AAuthority, ALocalPath, ARemotePath, ARecursive,
      ACancel, ASkipped, AError);
end;

{ ---- TSftpVirtualFileSystem ------------------------------------------------ }

procedure QueueBool(AOnDone: TVfsBoolCallback; ASuccess: Boolean;
  const AError: TVfsError);
var
  Ok: Boolean;
  Err: TVfsError;
  Done: TVfsBoolCallback;
begin
  if not Assigned(AOnDone) then
    Exit;
  Ok := ASuccess;
  Err := AError;
  Done := AOnDone;
  TThread.Queue(nil,
    procedure
    begin
      Done(Ok, Err);
    end);
end;

procedure QueueList(AOnDone: TVfsListCallback; const AItems: TArray<TVfsEntry>;
  const AError: TVfsError);
var
  Items: TArray<TVfsEntry>;
  Err: TVfsError;
  Done: TVfsListCallback;
begin
  if not Assigned(AOnDone) then
    Exit;
  Items := AItems;
  Err := AError;
  Done := AOnDone;
  TThread.Queue(nil,
    procedure
    begin
      Done(Items, Err);
    end);
end;

procedure QueueExists(AOnDone: TVfsExistsCallback; AExists, AIsDir: Boolean;
  const AError: TVfsError);
var
  Exists, IsDir: Boolean;
  Err: TVfsError;
  Done: TVfsExistsCallback;
begin
  if not Assigned(AOnDone) then
    Exit;
  Exists := AExists;
  IsDir := AIsDir;
  Err := AError;
  Done := AOnDone;
  TThread.Queue(nil,
    procedure
    begin
      Done(Exists, IsDir, Err);
    end);
end;

procedure StartSftpWork(const AWork: TProc);
begin
  TThread.CreateAnonymousThread(AWork).Start;
end;

procedure QueueSftpProgress(AOnProgress: TVfsProgressCallback;
  ADone, ATotal: Int64; const AName, ASrc, ADst: string);
var
  D, T: Int64;
  N, S, Dest: string;
  Prog: TVfsProgressCallback;
begin
  if not Assigned(AOnProgress) then
    Exit;
  D := ADone;
  T := ATotal;
  N := AName;
  S := ASrc;
  Dest := ADst;
  Prog := AOnProgress;
  TThread.Queue(nil,
    procedure
    begin
      Prog(D, T, N, 0, 0, S, Dest);
    end);
end;

function LocalDestExists(const APath: string): Boolean;
begin
  Result := (APath <> '') and (TFile.Exists(WinApiPath(APath)) or
    TDirectory.Exists(WinApiPath(APath)));
end;

function SftpDestExists(const AAuthority, ARemotePath: string;
  ACancel: IJobCancelToken; out AError: TVfsError): Boolean;
var
  Exists, IsDir: Boolean;
begin
  Result := False;
  if not SftpExists(AAuthority, ARemotePath, ACancel, Exists, IsDir, AError) then
    Exit;
  AError := TVfsError.Ok;
  Result := Exists;
end;

function EnsureRemoteSource(const AAuthority, ARemotePath, AURI: string;
  ACancel: IJobCancelToken; out AIsDir: Boolean; out AError: TVfsError): Boolean;
var
  Exists: Boolean;
begin
  if not SftpExists(AAuthority, ARemotePath, ACancel, Exists, AIsDir, AError) then
    Exit(False);
  if not Exists then
    Exit(FailTransfer(AError, vecNotFound, 'Not found', AURI));
  Result := True;
end;

function AllowRemoteDest(const AAuthority, ARemotePath, AURI: string;
  AOverwrite: Boolean; ACancel: IJobCancelToken; out AError: TVfsError): Boolean;
begin
  AError := TVfsError.Ok;
  if AOverwrite then
    Exit(True);
  if SftpDestExists(AAuthority, ARemotePath, ACancel, AError) then
  begin
    if AError.Code = vecOk then
      AError := TVfsError.Make(vecAlreadyExists, 'Destination exists', AURI);
    Exit(False);
  end;
  Result := AError.Code = vecOk;
end;

function SftpDownloadToLocal(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOverwrite: Boolean; out AError: TVfsError): Boolean;
var
  FromAuth, FromPath, LocalPath, Part, Name, MoveMsg: string;
  IsDir, Skipped: Boolean;
begin
  Result := False;
  AError := TVfsError.Ok;
  Name := VfsUriTitle(AFromURI);
  FromAuth := SftpAuthorityOf(AFromURI);
  FromPath := SftpRemotePathOf(AFromURI);
  LocalPath := FileUriToPath(AToURI);
  if LocalPath = '' then
    Exit(FailTransfer(AError, vecInvalidURI, 'Invalid destination', AToURI));
  if LocalTargetProblem(LocalPath) <> '' then
    Exit(FailTransfer(AError, vecIOError, LocalTargetProblem(LocalPath), AToURI));
  if (not AOverwrite) and LocalDestExists(LocalPath) then
    Exit(FailTransfer(AError, vecAlreadyExists, 'Destination exists', AToURI));
  if not EnsureRemoteSource(FromAuth, FromPath, AFromURI, ACancel, IsDir, AError) then
    Exit;
  MoveMsg := '';
  Part := UnusedSiblingPath(LocalPath, '.mtnpart');
  if Part = '' then
    Exit(FailTransfer(AError, vecIOError, 'Cannot make room for the download', AToURI));
  QueueSftpProgress(AOnProgress, 0, 1, Name, AFromURI, AToURI);
  // Download beside the final name. A cancelled sftp process leaves the
  // partial file there; it is removed unless the whole download is in place.
  Skipped := False;
  Result := SftpGetToLocal(FromAuth, FromPath, Part, IsDir, ACancel, Skipped, AError);
  // Merged, so what only the existing folder holds stays.
  if Result then
    Result := MergeTreeInto(Part, LocalPath, MoveMsg);
  if not Result then
  begin
    if MoveMsg <> '' then
      AError := TVfsError.Make(vecIOError, MoveMsg, AToURI);
    DeletePathTree(Part);
    Exit;
  end;
  if Skipped then
  begin
    AError := SkippedItemsError(AFromURI);
    Exit(False);
  end;
  QueueSftpProgress(AOnProgress, 1, 1, Name, AFromURI, AToURI);
end;

function SftpUploadFromLocal(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOverwrite: Boolean; out AError: TVfsError): Boolean;
var
  ToAuth, ToPath, LocalPath, Name: string;
  Skipped: Boolean;
begin
  Result := False;
  AError := TVfsError.Ok;
  Name := VfsUriTitle(AFromURI);
  ToAuth := SftpAuthorityOf(AToURI);
  ToPath := SftpRemotePathOf(AToURI);
  LocalPath := FileUriToPath(AFromURI);
  if LocalPath = '' then
    Exit(FailTransfer(AError, vecInvalidURI, 'Invalid source', AFromURI));
  if not AllowRemoteDest(ToAuth, ToPath, AToURI, AOverwrite, ACancel, AError) then
    Exit;
  QueueSftpProgress(AOnProgress, 0, 1, Name, AFromURI, AToURI);
  Skipped := False;
  Result := SftpPutFromLocal(ToAuth, LocalPath, ToPath,
    LocalPathIsDirectory(LocalPath), ACancel, Skipped, AError);
  if Result and Skipped then
  begin
    AError := SkippedItemsError(AFromURI);
    Exit(False);
  end;
  if Result then
    QueueSftpProgress(AOnProgress, 1, 1, Name, AFromURI, AToURI);
end;

function SftpCopyViaTemp(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOverwrite: Boolean; out AError: TVfsError): Boolean;
var
  FromAuth, ToAuth, FromPath, ToPath, TempPath, Name: string;
  IsDir, Skipped: Boolean;
begin
  Result := False;
  AError := TVfsError.Ok;
  Name := VfsUriTitle(AFromURI);
  FromAuth := SftpAuthorityOf(AFromURI);
  FromPath := SftpRemotePathOf(AFromURI);
  ToAuth := SftpAuthorityOf(AToURI);
  ToPath := SftpRemotePathOf(AToURI);
  if not AllowRemoteDest(ToAuth, ToPath, AToURI, AOverwrite, ACancel, AError) then
    Exit;
  if not EnsureRemoteSource(FromAuth, FromPath, AFromURI, ACancel, IsDir, AError) then
    Exit;
  TempPath := NewTempFileName('mtn2sftp_');
  Skipped := False;
  try
    QueueSftpProgress(AOnProgress, 0, 2, Name, AFromURI, AToURI);
    if not SftpGetToLocal(FromAuth, FromPath, TempPath, IsDir, ACancel, Skipped,
      AError) then
      Exit;
    QueueSftpProgress(AOnProgress, 1, 2, Name, AFromURI, AToURI);
    if not SftpPutFromLocal(ToAuth, TempPath, ToPath, IsDir, ACancel, Skipped,
      AError) then
      Exit;
    if Skipped then
    begin
      AError := SkippedItemsError(AFromURI);
      Exit;
    end;
    QueueSftpProgress(AOnProgress, 2, 2, Name, AFromURI, AToURI);
    Result := True;
  finally
    DeleteLocalTemp(TempPath);
  end;
end;

function SftpTransfer(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
  AOnProgress: TVfsProgressCallback; AOverwrite: Boolean;
  out AError: TVfsError): Boolean;
begin
  AError := TVfsError.Ok;
  if JobCancelRequested(ACancel) then
    Exit(FailTransfer(AError, vecCancelled, 'Cancelled', AFromURI));
  if IsSftpUri(AFromURI) and not IsSftpUri(AToURI) then
    Exit(SftpDownloadToLocal(AFromURI, AToURI, ACancel, AOnProgress, AOverwrite, AError));
  if (not IsSftpUri(AFromURI)) and IsSftpUri(AToURI) then
    Exit(SftpUploadFromLocal(AFromURI, AToURI, ACancel, AOnProgress, AOverwrite, AError));
  if IsSftpUri(AFromURI) and IsSftpUri(AToURI) then
    Exit(SftpCopyViaTemp(AFromURI, AToURI, ACancel, AOnProgress, AOverwrite, AError));
  Result := FailTransfer(AError, vecNotSupported, 'Unsupported SFTP transfer', AFromURI);
end;

function SftpRenameSameHost(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; out AError: TVfsError): Boolean;
var
  Output: string;
begin
  Result := RunSftpLine(SftpAuthorityOf(AFromURI),
    'rename ' + QuoteRemotePath(SftpRemotePathOf(AFromURI)) + ' ' +
    QuoteRemotePath(SftpRemotePathOf(AToURI)),
    cListTimeoutMs, ACancel, cTransientRetries, Output, AError);
  if Result then
  begin
    SftpCacheInvalidate(SftpAuthorityOf(AFromURI), SftpRemotePathOf(AFromURI));
    SftpCacheInvalidate(SftpAuthorityOf(AToURI), SftpRemotePathOf(AToURI));
  end;
end;

function ReadTempFileCapped(const ATempPath, AURI: string; AMaxBytes: Int64;
  out ABytes: TBytes; out AError: TVfsError): Boolean;
begin
  SetLength(ABytes, 0);
  AError := TVfsError.Ok;
  if not TFile.Exists(ATempPath) then
    Exit(True);
  if TFile.GetSize(ATempPath) > AMaxBytes then
    Exit(FailTransfer(AError, vecNotSupported,
      Format('File too large (max %d KB).', [AMaxBytes div 1024]), AURI));
  ABytes := TFile.ReadAllBytes(ATempPath);
  Result := True;
end;

type
  /// <summary>Tells the token of a read how much of the file has arrived, by
  /// the size of the local file the transfer writes. The size of the remote
  /// file is not known here, so the total stays 0.</summary>
  TReceivedFollower = class(TThread)
  private
    FPath: string;
    FCancel: IJobCancelToken;
  protected
    procedure Execute; override;
  public
    constructor Create(const APath: string; const ACancel: IJobCancelToken);
  end;

constructor TReceivedFollower.Create(const APath: string; const ACancel: IJobCancelToken);
begin
  FPath := APath;
  FCancel := ACancel;
  inherited Create(False);
end;

procedure TReceivedFollower.Execute;
const
  cPollMs = 150;
var
  FS: TFileStream;
  Size, Last: Int64;
begin
  Last := 0;
  while not Terminated do
  begin
    Sleep(cPollMs);
    try
      FS := TSourceStream.Create(FPath, fmOpenRead or fmShareDenyNone);
      try
        Size := FS.Size;
      finally
        FS.Free;
      end;
    except
      // Not created yet, or held without sharing: try again at the next poll.
      Continue;
    end;
    if Size > Last then
    begin
      Last := Size;
      JobNoteReadProgress(FCancel, Size, 0);
    end;
  end;
end;

function SftpReadToBytes(const AAuthority, ARemotePath, AURI: string;
  AMaxBytes: Int64; ACancel: IJobCancelToken; out ABytes: TBytes;
  out AError: TVfsError): Boolean;
var
  TempPath: string;
  Follower: TReceivedFollower;
  Got: Boolean;
  Skipped: Boolean;
begin
  Skipped := False;
  SetLength(ABytes, 0);
  if JobCancelRequested(ACancel) then
    Exit(FailTransfer(AError, vecCancelled, 'Cancelled', AURI));
  TempPath := NewTempFileName('mtn2sftp_');
  try
    Follower := nil;
    if Supports(ACancel, IJobReadProgress) then
      Follower := TReceivedFollower.Create(TempPath, ACancel);
    try
      Got := SftpGetToLocal(AAuthority, ARemotePath, TempPath, False, ACancel, Skipped, AError);
    finally
      if Follower <> nil then
      begin
        Follower.Terminate;
        Follower.WaitFor;
        Follower.Free;
      end;
    end;
    if not Got then
      Exit(False);
    try
      Result := ReadTempFileCapped(TempPath, AURI, AMaxBytes, ABytes, AError);
    except
      on E: Exception do
        Result := FailTransfer(AError, vecIOError, E.Message, AURI);
    end;
  finally
    DeleteLocalTemp(TempPath);
  end;
end;

function SftpWriteText(const AAuthority, ARemotePath, AURI, AText: string;
  AEncoding: TTextFileEncoding; ACancel: IJobCancelToken;
  out AError: TVfsError): Boolean;
var
  TempPath: string;
  Skipped: Boolean;
begin
  Result := False;
  Skipped := False;
  if JobCancelRequested(ACancel) then
    Exit(FailTransfer(AError, vecCancelled, 'Cancelled', AURI));
  TempPath := NewTempFileName('mtn2sftp_');
  try
    TFile.WriteAllBytes(TempPath, EncodeTextBytes(AText, AEncoding));
    Result := SftpPutFromLocal(AAuthority, TempPath, ARemotePath, False, ACancel,
      Skipped, AError);
  except
    on E: Exception do
      FailTransfer(AError, vecIOError, E.Message, AURI);
  end;
  DeleteLocalTemp(TempPath);
end;

// The size and time of a remote file as listed. False for a folder.
function SftpFileState(const AURI: string; ACancel: IJobCancelToken;
  out ASize: Int64; out ATime: TDateTime): Boolean;
var
  Entries: TArray<TVfsEntry>;
  Err: TVfsError;
begin
  ASize := 0;
  ATime := 0;
  Result := SftpListEntries(SftpAuthorityOf(AURI), SftpRemotePathOf(AURI),
    ACancel, Entries, Err) and (Length(Entries) = 1) and
    (not Entries[0].IsDirectory) and (Entries[0].Name = VfsUriTitle(AURI));
  if Result then
  begin
    ASize := Entries[0].Size;
    ATime := Entries[0].ModificationTime;
  end;
end;

function DeleteRemoteSource(const AFromURI: string;
  ACancel: IJobCancelToken; out AError: TVfsError): Boolean;
var
  Authority, FromPath: string;
  Exists, IsDir: Boolean;
begin
  Authority := SftpAuthorityOf(AFromURI);
  FromPath := SftpRemotePathOf(AFromURI);
  if SftpExists(Authority, FromPath, ACancel, Exists, IsDir, AError) and Exists then
    Result := SftpDelete(Authority, FromPath, IsDir, ACancel, AError)
  else
    Result := AError.Code = vecOk;
end;

// A local source loses only what was there before the upload and has not
// changed since.
function MoveFromLocal(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
  AOnProgress: TVfsProgressCallback; AOverwrite: Boolean;
  out AError: TVfsError): Boolean;
var
  LocalPath: string;
  Noted: ICopiedSource;
begin
  LocalPath := FileUriToPath(AFromURI);
  Noted := TCopiedSource.Create;
  try
    if LocalPath <> '' then
      Noted.NoteTree(LocalPath);
    Result := SftpTransfer(AFromURI, AToURI, ACancel, AOnProgress, AOverwrite, AError);
    if Result then
    begin
      Noted.Remove(LocalPath, AError);
      Result := AError.Code = vecOk;
    end;
  except
    on E: Exception do
      Result := FailTransfer(AError, vecIOError, E.Message, AFromURI);
  end;
end;

function FlushDownloadedFile(const AURI: string): Boolean;
var
  Stream: TFileStream;
begin
  Result := False;
  try
    Stream := TFileStream.Create(FileUriToPath(AURI), fmOpenReadWrite or fmShareDenyNone);
    try
      Result := PlatformFlushFile(Stream.Handle);
    finally
      Stream.Free;
    end;
  except
    // Reported by the caller: the server copy stays.
  end;
end;

// A remote file written to during the transfer stays on the server.
function MoveFromRemote(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
  AOnProgress: TVfsProgressCallback; AOverwrite: Boolean;
  out AError: TVfsError): Boolean;
var
  IsFile: Boolean;
  Size, SizeAfter: Int64;
  Time, TimeAfter: TDateTime;
begin
  IsFile := SftpFileState(AFromURI, ACancel, Size, Time);
  if not SftpTransfer(AFromURI, AToURI, ACancel, AOnProgress, AOverwrite, AError) then
    Exit(False);
  if IsFile and not (SftpFileState(AFromURI, ACancel, SizeAfter, TimeAfter) and
    (SizeAfter = Size) and SameDateTime(TimeAfter, Time)) then
    Exit(FailTransfer(AError, vecIOError,
      'The source changed during the move and stays on the server', AFromURI));
  if IsFile and not IsSftpUri(AToURI) and not FlushDownloadedFile(AToURI) then
    Exit(FailTransfer(AError, vecIOError,
      'Cannot confirm the download is on the disk; the source stays on the server',
      AFromURI));
  Result := DeleteRemoteSource(AFromURI, ACancel, AError);
end;

// sftp 'rename' replaces an existing file without a word, so the destination
// is checked first. A change of letter case finds the source itself.
function MoveSameHost(const AFromURI, AToURI: string; ACancel: IJobCancelToken;
  AOverwrite: Boolean; out AError: TVfsError): Boolean;
var
  FromPath, ToPath: string;
begin
  FromPath := SftpRemotePathOf(AFromURI);
  ToPath := SftpRemotePathOf(AToURI);
  AError := TVfsError.Ok;
  if not (SameText(FromPath, ToPath) and (FromPath <> ToPath)) and
     not AllowRemoteDest(SftpAuthorityOf(AToURI), ToPath, AToURI, AOverwrite,
       ACancel, AError) then
    Exit(False);
  Result := SftpRenameSameHost(AFromURI, AToURI, ACancel, AError);
end;

procedure TSftpVirtualFileSystem.ListDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsListCallback);
var
  Authority, RemotePath: string;
  OnDone: TVfsListCallback;
  Cancel: IJobCancelToken;
begin
  Authority := SftpAuthorityOf(AURI);
  RemotePath := SftpRemotePathOf(AURI);
  OnDone := AOnDone;
  Cancel := ACancel;
  StartSftpWork(
    procedure
    var
      Items: TArray<TVfsEntry>;
      Err: TVfsError;
    begin
      SftpListEntries(Authority, RemotePath, Cancel, Items, Err);
      QueueList(OnDone, Items, Err);
    end);
end;

procedure TSftpVirtualFileSystem.ExistsAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsExistsCallback);
var
  Authority, RemotePath: string;
  OnDone: TVfsExistsCallback;
  Cancel: IJobCancelToken;
begin
  Authority := SftpAuthorityOf(AURI);
  RemotePath := SftpRemotePathOf(AURI);
  OnDone := AOnDone;
  Cancel := ACancel;
  StartSftpWork(
    procedure
    var
      Exists, IsDir: Boolean;
      Err: TVfsError;
    begin
      SftpExists(Authority, RemotePath, Cancel, Exists, IsDir, Err);
      QueueExists(OnDone, Exists, IsDir, Err);
    end);
end;

procedure TSftpVirtualFileSystem.CreateDirectoryAsync(const AURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
var
  Authority, RemotePath: string;
  OnDone: TVfsBoolCallback;
  Cancel: IJobCancelToken;
begin
  Authority := SftpAuthorityOf(AURI);
  RemotePath := SftpRemotePathOf(AURI);
  OnDone := AOnDone;
  Cancel := ACancel;
  StartSftpWork(
    procedure
    var
      Ok: Boolean;
      Err: TVfsError;
    begin
      Ok := SftpMkdir(Authority, RemotePath, Cancel, Err);
      QueueBool(OnDone, Ok, Err);
    end);
end;

procedure TSftpVirtualFileSystem.DeleteAsync(const AURI: string; AMode: TVfsDeleteMode;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback);
var
  URI, Authority, RemotePath: string;
  OnDone: TVfsBoolCallback;
  Cancel: IJobCancelToken;
begin
  URI := AURI;
  Authority := SftpAuthorityOf(AURI);
  RemotePath := SftpRemotePathOf(AURI);
  OnDone := AOnDone;
  Cancel := ACancel;
  StartSftpWork(
    procedure
    var
      Exists, IsDir, Ok: Boolean;
      Err: TVfsError;
    begin
      Ok := False;
      if SftpExists(Authority, RemotePath, Cancel, Exists, IsDir, Err) then
      begin
        if not Exists then
          Err := TVfsError.Make(vecNotFound, 'Not found', URI)
        else
          Ok := SftpDelete(Authority, RemotePath, IsDir, Cancel, Err);
      end;
      QueueBool(OnDone, Ok, Err);
    end);
end;

procedure TSftpVirtualFileSystem.ReadBytesAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsBytesCallback);
var
  URI, Authority, RemotePath: string;
  MaxBytes: Int64;
  OnDone: TVfsBytesCallback;
  Cancel: IJobCancelToken;
begin
  URI := AURI;
  Authority := SftpAuthorityOf(AURI);
  RemotePath := SftpRemotePathOf(AURI);
  MaxBytes := AMaxBytes;
  if MaxBytes <= 0 then
    MaxBytes := cDefaultReadMaxBytes;
  OnDone := AOnDone;
  Cancel := ACancel;
  StartSftpWork(
    procedure
    var
      Bytes: TBytes;
      Err: TVfsError;
    begin
      SftpReadToBytes(Authority, RemotePath, URI, MaxBytes, Cancel, Bytes, Err);
      QueueBytes(OnDone, Bytes, Err);
    end);
end;

procedure TSftpVirtualFileSystem.ReadTextAsync(const AURI: string; AMaxBytes: Int64;
  ACancel: IJobCancelToken; AOnDone: TVfsTextCallback);
var
  OnDone: TVfsTextCallback;
begin
  OnDone := AOnDone;
  ReadBytesAsync(AURI, AMaxBytes, ACancel,
    procedure(const ABytes: TBytes; const AError: TVfsError)
    begin
      if Assigned(OnDone) then
        OnDone(TEncoding.UTF8.GetString(ABytes), tfeUtf8, AError);
    end);
end;

procedure TSftpVirtualFileSystem.WriteTextAsync(const AURI, AText: string;
  AEncoding: TTextFileEncoding; ACancel: IJobCancelToken; AOnDone: TVfsBoolCallback);
var
  URI, Authority, RemotePath, Text: string;
  Encoding: TTextFileEncoding;
  OnDone: TVfsBoolCallback;
  Cancel: IJobCancelToken;
begin
  URI := AURI;
  Authority := SftpAuthorityOf(AURI);
  RemotePath := SftpRemotePathOf(AURI);
  Text := AText;
  Encoding := AEncoding;
  OnDone := AOnDone;
  Cancel := ACancel;
  StartSftpWork(
    procedure
    var
      Ok: Boolean;
      Err: TVfsError;
    begin
      Ok := SftpWriteText(Authority, RemotePath, URI, Text, Encoding, Cancel, Err);
      QueueBool(OnDone, Ok, Err);
    end);
end;

procedure TSftpVirtualFileSystem.CopyAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps: Boolean);
var
  FromURI, ToURI: string;
  OnDone: TVfsBoolCallback;
  OnProgress: TVfsProgressCallback;
  Cancel: IJobCancelToken;
  Overwrite: Boolean;
begin
  FromURI := AFromURI;
  ToURI := AToURI;
  OnDone := AOnDone;
  OnProgress := AOnProgress;
  Cancel := ACancel;
  Overwrite := AOverwrite;
  StartSftpWork(
    procedure
    var
      Ok: Boolean;
      Err: TVfsError;
    begin
      Ok := SftpTransfer(FromURI, ToURI, Cancel, OnProgress, Overwrite, Err);
      QueueBool(OnDone, Ok, Err);
    end);
end;

procedure TSftpVirtualFileSystem.MoveAsync(const AFromURI, AToURI: string;
  ACancel: IJobCancelToken; AOnProgress: TVfsProgressCallback;
  AOnDone: TVfsBoolCallback; AOverwrite, APreserveTimestamps: Boolean);
var
  FromURI, ToURI: string;
  OnDone: TVfsBoolCallback;
  OnProgress: TVfsProgressCallback;
  Cancel: IJobCancelToken;
  Overwrite: Boolean;
begin
  FromURI := AFromURI;
  ToURI := AToURI;
  OnDone := AOnDone;
  OnProgress := AOnProgress;
  Cancel := ACancel;
  Overwrite := AOverwrite;
  StartSftpWork(
    procedure
    var
      Ok: Boolean;
      Err: TVfsError;
    begin
      if not IsSftpUri(FromURI) then
        Ok := MoveFromLocal(FromURI, ToURI, Cancel, OnProgress, Overwrite, Err)
      else if IsSftpUri(ToURI) and
         SameText(SftpAuthorityOf(FromURI), SftpAuthorityOf(ToURI)) then
        Ok := MoveSameHost(FromURI, ToURI, Cancel, Overwrite, Err)
      else
        Ok := MoveFromRemote(FromURI, ToURI, Cancel, OnProgress, Overwrite, Err);
      QueueBool(OnDone, Ok, Err);
    end);
end;

procedure TSftpVirtualFileSystem.GetFreeSpaceAsync(const ARootURI: string;
  ACancel: IJobCancelToken; AOnDone: TVfsFreeSpaceCallback);
var
  URI: string;
  OnDone: TVfsFreeSpaceCallback;
begin
  URI := ARootURI;
  OnDone := AOnDone;
  if Assigned(OnDone) then
    TThread.Queue(nil,
      procedure
      begin
        OnDone(-1, -1, TVfsError.Make(vecNotSupported, 'Not supported', URI));
      end);
end;

initialization
  GSftpCacheLock := TCriticalSection.Create;

finalization
  FreeAndNil(GSftpCacheLock);

end.

unit uWinSysProcess;

{ The running processes as files for proc://. Every call returns a Win32 error
  code (0 = done). }

interface

uses
  System.SysUtils;

type
  TProcRow = record
    Pid: Cardinal;
    ParentPid: Cardinal;
    Threads: Cardinal;
    Exe: string;
    WorkingSet: Int64;
    Started: Int64;
    /// <summary>Base priority (Windows); 0 when the system does not give one.</summary>
    Priority: Integer;
    /// <summary>Full path of the program file and the account the process runs
    /// under ('' when the system does not give them).</summary>
    ImagePath: string;
    Owner: string;
    /// <summary>Kernel plus user time used so far, in 100 ns ticks (0 = unknown).</summary>
    CpuTicks: UInt64;
  end;
  TProcRows = TArray<TProcRow>;

function ListProcesses(out ARows: TProcRows): Cardinal;

/// <summary>The details of one process as text: path, parent, threads, memory, times.</summary>
function ProcessInfoText(APid: Cardinal; out AText: string): Cardinal;

/// <summary>Ends the process at once (TerminateProcess).</summary>
function TerminateProcessById(APid: Cardinal): Cardinal;

/// <summary>Ends the process and every process below it in the tree, children
/// first. AKilled and AFailed count the processes ended and not ended.</summary>
function KillProcessTree(APid: Cardinal; out AKilled, AFailed: Integer): Cardinal;

/// <summary>Sets the priority class: 0 Idle, 1 Below normal, 2 Normal, 3 Above
/// normal, 4 High.</summary>
function SetProcessPriority(APid: Cardinal; ALevel: Integer): Cardinal;

/// <summary>Suspends (ASuspend) or resumes every thread of the process.</summary>
function SuspendProcessById(APid: Cardinal; ASuspend: Boolean): Cardinal;

/// <summary>Full path of the program file of the process, '' when it cannot be read.</summary>
function ProcessImagePath(APid: Cardinal): string;

implementation

uses
  System.Generics.Collections, Winapi.Windows, Winapi.TlHelp32, Winapi.PsAPI,
  uWinSysFormat, uWinSysServices;

function QueryImageName(AProcess: THandle; AFlags: DWORD; AName: PWideChar;
  var ASize: DWORD): BOOL; stdcall;
  external kernel32 name 'QueryFullProcessImageNameW';

function EnumModulesEx(AProcess: THandle; AModules: PHMODULE; ASize: DWORD;
  var ANeeded: DWORD; AFilter: DWORD): BOOL; stdcall;
  external 'psapi.dll' name 'EnumProcessModulesEx';

function NtSuspendProcess(AProcess: THandle): Integer; stdcall; external 'ntdll.dll';
function NtResumeProcess(AProcess: THandle): Integer; stdcall; external 'ntdll.dll';

function GetExtendedTcpTable(ATable: Pointer; var ASize: DWORD; AOrder: BOOL;
  AFamily, AClass, AReserved: DWORD): DWORD; stdcall; external 'iphlpapi.dll';
function GetExtendedUdpTable(ATable: Pointer; var ASize: DWORD; AOrder: BOOL;
  AFamily, AClass, AReserved: DWORD): DWORD; stdcall; external 'iphlpapi.dll';

const
  PROCESS_QUERY_LIMITED_INFORMATION = $1000;
  PROCESS_SUSPEND_RESUME = $0800;
  PROCESS_SET_INFORMATION = $0200;
  AF_INET = 2;
  AF_INET6 = 23;
  TCP_TABLE_OWNER_PID_ALL = 5;
  UDP_TABLE_OWNER_PID = 1;
  // Both 32-bit and 64-bit modules of the target process.
  LIST_MODULES_ALL = 3;

function FileTimeTicks(const AFt: TFileTime): UInt64;
begin
  Result := (UInt64(AFt.dwHighDateTime) shl 32) or AFt.dwLowDateTime;
end;

function LocalUnix(const AFt: TFileTime): Int64;
var
  Local: TFileTime;
begin
  if (AFt.dwLowDateTime = 0) and (AFt.dwHighDateTime = 0) then
    Exit(0);
  if not FileTimeToLocalFileTime(AFt, Local) then
    Local := AFt;
  Result := FileTimeToUnixSeconds(FileTimeTicks(Local));
end;

// "DOMAIN\user" of the token of an open process; the lookups are kept in ACache
// by SID, so the many processes of one account cost one lookup.
function TokenOwner(AProcess: THandle; ACache: TDictionary<string, string>): string;
var
  Token: THandle;
  Buf: TBytes;
  Needed, NameLen, DomainLen: DWORD;
  Use: SID_NAME_USE;
  Sid: PSID;
  Key, Name, Domain: string;
  I: Integer;
begin
  Result := '';
  if not OpenProcessToken(AProcess, TOKEN_QUERY, Token) then
    Exit;
  try
    Needed := 0;
    GetTokenInformation(Token, TokenUser, nil, 0, Needed);
    if Needed = 0 then
      Exit;
    SetLength(Buf, Needed);
    if not GetTokenInformation(Token, TokenUser, @Buf[0], Needed, Needed) then
      Exit;
    Sid := PTokenUser(@Buf[0])^.User.Sid;
    Key := '';
    for I := 0 to Integer(GetLengthSid(Sid)) - 1 do
      Key := Key + IntToHex(PByte(NativeUInt(Sid) + NativeUInt(I))^, 2);
    if ACache.TryGetValue(Key, Result) then
      Exit;
    NameLen := 256;
    DomainLen := 256;
    SetLength(Name, NameLen);
    SetLength(Domain, DomainLen);
    if LookupAccountSid(nil, Sid, PChar(Name), NameLen, PChar(Domain), DomainLen, Use) then
    begin
      SetLength(Name, NameLen);
      SetLength(Domain, DomainLen);
      if Domain <> '' then
        Result := Domain + '\' + Name
      else
        Result := Name;
    end;
    ACache.AddOrSetValue(Key, Result);
  finally
    CloseHandle(Token);
  end;
end;

procedure FillDetails(var ARow: TProcRow; ACache: TDictionary<string, string>);
var
  H: THandle;
  Create, Exit_, Kernel, User: TFileTime;
  Mem: TProcessMemoryCountersEx;
  Path: array[0..2047] of WideChar;
  PathLen: DWORD;
begin
  H := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, ARow.Pid);
  if H = 0 then
    Exit;
  try
    if GetProcessTimes(H, Create, Exit_, Kernel, User) then
    begin
      ARow.Started := LocalUnix(Create);
      ARow.CpuTicks := FileTimeTicks(Kernel) + FileTimeTicks(User);
    end;
    FillChar(Mem, SizeOf(Mem), 0);
    Mem.cb := SizeOf(Mem);
    if GetProcessMemoryInfo(H, PPROCESS_MEMORY_COUNTERS(@Mem), SizeOf(Mem)) then
      ARow.WorkingSet := Mem.WorkingSetSize;
    PathLen := Length(Path);
    if QueryImageName(H, 0, @Path[0], PathLen) then
      ARow.ImagePath := PWideChar(@Path[0]);
    ARow.Owner := TokenOwner(H, ACache);
  finally
    CloseHandle(H);
  end;
end;

function ListProcesses(out ARows: TProcRows): Cardinal;
var
  Snap: THandle;
  Entry: TProcessEntry32;
  List: TProcRows;
  Count: Integer;
  Row: TProcRow;
  Owners: TDictionary<string, string>;
begin
  SetLength(ARows, 0);
  Snap := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snap = INVALID_HANDLE_VALUE then
    Exit(GetLastError);
  Owners := TDictionary<string, string>.Create;
  try
    Entry.dwSize := SizeOf(Entry);
    if not Process32First(Snap, Entry) then
      Exit(GetLastError);
    Count := 0;
    SetLength(List, 256);
    repeat
      Row := Default(TProcRow);
      Row.Pid := Entry.th32ProcessID;
      Row.ParentPid := Entry.th32ParentProcessID;
      Row.Threads := Entry.cntThreads;
      Row.Priority := Entry.pcPriClassBase;
      Row.Exe := Entry.szExeFile;
      // Toolhelp reports PID 0 as "[System Process]"; it is the idle thread
      // accounting, and PID 4 is the real System process.
      if Row.Pid = 0 then
        Row.Exe := 'System Idle Process'
      else
        FillDetails(Row, Owners);
      if Row.Exe = '' then
        Row.Exe := '[unknown]';
      if Count = Length(List) then
        SetLength(List, Count * 2);
      List[Count] := Row;
      Inc(Count);
    until not Process32Next(Snap, Entry);
    SetLength(List, Count);
    ARows := List;
    Result := 0;
  finally
    Owners.Free;
    CloseHandle(Snap);
  end;
end;

function Megabytes(ABytes: UInt64): string;
begin
  Result := FormatFloat('#,##0.0', ABytes / (1024 * 1024)) + ' MB';
end;

function ParentName(APid: Cardinal): string;
var
  Rows: TProcRows;
  R: TProcRow;
begin
  Result := '';
  if (ListProcesses(Rows) <> 0) then
    Exit;
  for R in Rows do
    if R.Pid = APid then
      Exit(R.Exe);
end;

function PriorityName(AClass: DWORD): string;
begin
  case AClass of
    IDLE_PRIORITY_CLASS: Result := 'Idle';
    BELOW_NORMAL_PRIORITY_CLASS: Result := 'Below normal';
    NORMAL_PRIORITY_CLASS: Result := 'Normal';
    ABOVE_NORMAL_PRIORITY_CLASS: Result := 'Above normal';
    HIGH_PRIORITY_CLASS: Result := 'High';
    REALTIME_PRIORITY_CLASS: Result := 'Realtime';
  else
    Result := '';
  end;
end;

// Full paths of the modules loaded into the process, one per line; empty when
// the process cannot be opened for reading.
function ModuleListText(APid: Cardinal): string;
var
  H: THandle;
  Mods: array of HMODULE;
  Needed: DWORD;
  I, Count: Integer;
  Name: array[0..MAX_PATH * 4] of WideChar;
  Len: DWORD;
  SB: TStringBuilder;
begin
  Result := '';
  H := OpenProcess(PROCESS_QUERY_INFORMATION or PROCESS_VM_READ, False, APid);
  if H = 0 then
    Exit;
  try
    SetLength(Mods, 1024);
    Needed := 0;
    if not EnumModulesEx(H, @Mods[0], Length(Mods) * SizeOf(HMODULE),
      Needed, LIST_MODULES_ALL) then
      Exit;
    if Needed > DWORD(Length(Mods) * SizeOf(HMODULE)) then
    begin
      SetLength(Mods, Needed div SizeOf(HMODULE));
      if not EnumModulesEx(H, @Mods[0], Length(Mods) * SizeOf(HMODULE),
        Needed, LIST_MODULES_ALL) then
        Exit;
    end;
    Count := Needed div SizeOf(HMODULE);
    SB := TStringBuilder.Create;
    try
      for I := 0 to Count - 1 do
      begin
        Len := GetModuleFileNameEx(H, Mods[I], @Name[0], Length(Name));
        if Len > 0 then
          SB.Append(PWideChar(@Name[0])).Append(#10);
      end;
      Result := SB.ToString;
    finally
      SB.Free;
    end;
  finally
    CloseHandle(H);
  end;
end;

function Ipv4Text(AAddr: DWORD): string;
begin
  Result := Format('%d.%d.%d.%d', [AAddr and $FF, (AAddr shr 8) and $FF,
    (AAddr shr 16) and $FF, (AAddr shr 24) and $FF]);
end;

function Ipv6Text(const AAddr: array of Byte): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to 7 do
  begin
    if I > 0 then
      Result := Result + ':';
    Result := Result + IntToHex(AAddr[I * 2] * 256 + AAddr[I * 2 + 1], 1);
  end;
  Result := '[' + Result + ']';
end;

function PortText(APort: DWORD): string;
begin
  Result := IntToStr(((APort and $FF) shl 8) or ((APort shr 8) and $FF));
end;

function TcpStateName(AState: DWORD): string;
begin
  case AState of
    1: Result := 'CLOSED';
    2: Result := 'LISTEN';
    3: Result := 'SYN_SENT';
    4: Result := 'SYN_RCVD';
    5: Result := 'ESTABLISHED';
    6: Result := 'FIN_WAIT1';
    7: Result := 'FIN_WAIT2';
    8: Result := 'CLOSE_WAIT';
    9: Result := 'CLOSING';
    10: Result := 'LAST_ACK';
    11: Result := 'TIME_WAIT';
  else
    Result := 'STATE ' + UIntToStr(AState);
  end;
end;

type
  TTcp4Row = record
    State, LocalAddr, LocalPort, RemoteAddr, RemotePort, Pid: DWORD;
  end;
  PTcp4Row = ^TTcp4Row;
  TTcp6Row = record
    LocalAddr: array[0..15] of Byte;
    LocalScope, LocalPort: DWORD;
    RemoteAddr: array[0..15] of Byte;
    RemoteScope, RemotePort, State, Pid: DWORD;
  end;
  PTcp6Row = ^TTcp6Row;
  TUdp4Row = record
    LocalAddr, LocalPort, Pid: DWORD;
  end;
  PUdp4Row = ^TUdp4Row;

// The TCP and UDP endpoints that belong to the process, one per line; '' when it
// has none or the tables cannot be read.
function NetworkText(APid: Cardinal): string;
var
  Buf: TBytes;
  Size, I, N: DWORD;
  Lines: TStringBuilder;
  P4: PTcp4Row;
  P6: PTcp6Row;
  U4: PUdp4Row;

  function Fetch(AUdp: Boolean; AFamily: DWORD): Boolean;
  var
    Rc: DWORD;
  begin
    Size := 0;
    if AUdp then
      Rc := GetExtendedUdpTable(nil, Size, False, AFamily, UDP_TABLE_OWNER_PID, 0)
    else
      Rc := GetExtendedTcpTable(nil, Size, False, AFamily, TCP_TABLE_OWNER_PID_ALL, 0);
    if (Rc <> ERROR_INSUFFICIENT_BUFFER) or (Size = 0) then
      Exit(False);
    SetLength(Buf, Size);
    if AUdp then
      Rc := GetExtendedUdpTable(@Buf[0], Size, False, AFamily, UDP_TABLE_OWNER_PID, 0)
    else
      Rc := GetExtendedTcpTable(@Buf[0], Size, False, AFamily, TCP_TABLE_OWNER_PID_ALL, 0);
    Result := Rc = 0;
  end;

begin
  Result := '';
  Lines := TStringBuilder.Create;
  try
    if Fetch(False, AF_INET) then
    begin
      N := PDWORD(@Buf[0])^;
      P4 := PTcp4Row(@Buf[SizeOf(DWORD)]);
      for I := 1 to N do
      begin
        if P4^.Pid = APid then
          Lines.Append('TCP  ').Append(Ipv4Text(P4^.LocalAddr)).Append(':').Append(PortText(P4^.LocalPort))
            .Append(' -> ').Append(Ipv4Text(P4^.RemoteAddr)).Append(':').Append(PortText(P4^.RemotePort))
            .Append('  ').Append(TcpStateName(P4^.State)).Append(#10);
        Inc(P4);
      end;
    end;
    if Fetch(False, AF_INET6) then
    begin
      N := PDWORD(@Buf[0])^;
      P6 := PTcp6Row(@Buf[SizeOf(DWORD)]);
      for I := 1 to N do
      begin
        if P6^.Pid = APid then
          Lines.Append('TCP6 ').Append(Ipv6Text(P6^.LocalAddr)).Append(':').Append(PortText(P6^.LocalPort))
            .Append(' -> ').Append(Ipv6Text(P6^.RemoteAddr)).Append(':').Append(PortText(P6^.RemotePort))
            .Append('  ').Append(TcpStateName(P6^.State)).Append(#10);
        Inc(P6);
      end;
    end;
    if Fetch(True, AF_INET) then
    begin
      N := PDWORD(@Buf[0])^;
      U4 := PUdp4Row(@Buf[SizeOf(DWORD)]);
      for I := 1 to N do
      begin
        if U4^.Pid = APid then
          Lines.Append('UDP  ').Append(Ipv4Text(U4^.LocalAddr)).Append(':').Append(PortText(U4^.LocalPort)).Append(#10);
        Inc(U4);
      end;
    end;
    Result := Lines.ToString;
  finally
    Lines.Free;
  end;
end;

// The services that run in the process, "display [id]" one per line.
function ServicesOfProcessText(APid: Cardinal): string;
var
  Rows: TSvcRows;
  R: TSvcRow;
begin
  Result := '';
  if ListServices(Rows) <> 0 then
    Exit;
  for R in Rows do
    if R.Pid = APid then
      Result := Result + ServiceRowLabel(R.Display, R.Name, False).TrimLeft + #10;
end;

function ProcessInfoText(APid: Cardinal; out AText: string): Cardinal;
var
  Rows: TProcRows;
  Modules: string;
  MinWs, MaxWs: SIZE_T;
  Row, R: TProcRow;
  Found: Boolean;
  H: THandle;
  Path: array[0..32767] of WideChar;
  PathLen: DWORD;
  Mem: TProcessMemoryCountersEx;
  Create, Exit_, Kernel, User: TFileTime;
  Handles, Session: DWORD;
  Wow: BOOL;
  Lines: TStringBuilder;
  Priority, Parent, Services, Network: string;
begin
  AText := '';
  Result := ListProcesses(Rows);
  if Result <> 0 then
    Exit;
  Found := False;
  Row := Default(TProcRow);
  for R in Rows do
    if R.Pid = APid then
    begin
      Row := R;
      Found := True;
      Break;
    end;
  if not Found then
    Exit(cErrorNotFound);
  Lines := TStringBuilder.Create;
  try
    Lines.Append('Name:            ').Append(Row.Exe).Append(#10);
    Lines.Append('PID:             ').Append(UIntToStr(Row.Pid)).Append(#10);
    Lines.Append('Parent PID:      ').Append(UIntToStr(Row.ParentPid));
    Parent := ParentName(Row.ParentPid);
    if Parent <> '' then
      Lines.Append(' (').Append(Parent).Append(')');
    Lines.Append(#10);
    Lines.Append('Threads:         ').Append(UIntToStr(Row.Threads)).Append(#10);
    if Row.Owner <> '' then
      Lines.Append('Owner:           ').Append(Row.Owner).Append(#10);
    H := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, APid);
    if H = 0 then
      Lines.Append('Details:         not available (access denied)').Append(#10)
    else
      try
        PathLen := Length(Path);
        if QueryImageName(H, 0, @Path[0], PathLen) then
          Lines.Append('Path:            ').Append(PWideChar(@Path[0])).Append(#10);
        Priority := PriorityName(GetPriorityClass(H));
        if Priority <> '' then
          Lines.Append('Priority:        ').Append(Priority).Append(#10);
        Wow := False;
        if IsWow64Process(H, Wow) then
          if Wow then
            Lines.Append('Platform:        32-bit on 64-bit Windows').Append(#10);
        if ProcessIdToSessionId(APid, Session) then
          Lines.Append('Session:         ').Append(UIntToStr(Session)).Append(#10);
        if GetProcessHandleCount(H, Handles) then
          Lines.Append('Handles:         ').Append(UIntToStr(Handles)).Append(#10);
        Lines.Append('GDI objects:     ').Append(UIntToStr(GetGuiResources(H, GR_GDIOBJECTS))).Append(#10);
        Lines.Append('USER objects:    ').Append(UIntToStr(GetGuiResources(H, GR_USEROBJECTS))).Append(#10);
        FillChar(Mem, SizeOf(Mem), 0);
        Mem.cb := SizeOf(Mem);
        if GetProcessMemoryInfo(H, PPROCESS_MEMORY_COUNTERS(@Mem), SizeOf(Mem)) then
        begin
          Lines.Append('Working set:     ').Append(Megabytes(Mem.WorkingSetSize)).Append(#10);
          Lines.Append('Peak working set:').Append(' ').Append(Megabytes(Mem.PeakWorkingSetSize)).Append(#10);
          Lines.Append('Private bytes:   ').Append(Megabytes(Mem.PrivateUsage)).Append(#10);
          Lines.Append('Page file usage: ').Append(Megabytes(Mem.PagefileUsage)).Append(#10);
          Lines.Append('Page faults:     ').Append(FormatFloat('#,##0', Mem.PageFaultCount)).Append(#10);
        end;
        if GetProcessWorkingSetSize(H, MinWs, MaxWs) then
          Lines.Append('Working set limits: min ').Append(Megabytes(MinWs))
            .Append(', max ').Append(Megabytes(MaxWs)).Append(#10);
        if GetProcessTimes(H, Create, Exit_, Kernel, User) then
        begin
          Lines.Append('Started:         ').Append(FormatDateTime('yyyy-mm-dd hh:nn:ss',
            EncodeDate(1970, 1, 1) + LocalUnix(Create) / 86400)).Append(#10);
          Lines.Append('CPU time:        ').Append(FormatFloat('0.00',
            (FileTimeTicks(Kernel) + FileTimeTicks(User)) / 10000000)).Append(' s').Append(#10);
        end;
      finally
        CloseHandle(H);
      end;
    Services := ServicesOfProcessText(APid);
    if Services <> '' then
      Lines.Append(#10).Append('Services:').Append(#10).Append(Services);
    Network := NetworkText(APid);
    if Network <> '' then
      Lines.Append(#10).Append('Network:').Append(#10).Append(Network);
    Modules := ModuleListText(APid);
    if Modules <> '' then
      Lines.Append(#10).Append('Loaded modules:').Append(#10).Append(Modules);
    AText := Lines.ToString;
  finally
    Lines.Free;
  end;
end;

function TerminateProcessById(APid: Cardinal): Cardinal;
var
  H: THandle;
begin
  if (APid = 0) or (APid = GetCurrentProcessId) then
    Exit(ERROR_ACCESS_DENIED);
  H := OpenProcess(PROCESS_TERMINATE, False, APid);
  if H = 0 then
    Exit(GetLastError);
  try
    if TerminateProcess(H, 1) then
      Result := 0
    else
      Result := GetLastError;
  finally
    CloseHandle(H);
  end;
end;

function KillProcessTree(APid: Cardinal; out AKilled, AFailed: Integer): Cardinal;
var
  Rows: TProcRows;
  Links: TArray<TPidLink>;
  Pids: TArray<Cardinal>;
  I: Integer;
  P: Cardinal;
begin
  AKilled := 0;
  AFailed := 0;
  if (APid = 0) or (APid = 4) or (APid = GetCurrentProcessId) then
    Exit(ERROR_ACCESS_DENIED);
  Result := ListProcesses(Rows);
  if Result <> 0 then
    Exit;
  SetLength(Links, Length(Rows));
  for I := 0 to High(Rows) do
  begin
    Links[I].Pid := Rows[I].Pid;
    Links[I].Parent := Rows[I].ParentPid;
  end;
  Pids := ProcessTreePids(Links, APid);
  for P in Pids do
    if (P = 0) or (P = 4) or (P = GetCurrentProcessId) then
      Inc(AFailed)
    else if TerminateProcessById(P) = 0 then
      Inc(AKilled)
    else
      Inc(AFailed);
  if AFailed > 0 then
    Result := ERROR_ACCESS_DENIED;
end;

function SetProcessPriority(APid: Cardinal; ALevel: Integer): Cardinal;
var
  H: THandle;
  PriorityClass: DWORD;
begin
  case ALevel of
    0: PriorityClass := IDLE_PRIORITY_CLASS;
    1: PriorityClass := BELOW_NORMAL_PRIORITY_CLASS;
    2: PriorityClass := NORMAL_PRIORITY_CLASS;
    3: PriorityClass := ABOVE_NORMAL_PRIORITY_CLASS;
    4: PriorityClass := HIGH_PRIORITY_CLASS;
  else
    Exit(ERROR_INVALID_PARAMETER);
  end;
  if APid = 0 then
    Exit(ERROR_ACCESS_DENIED);
  H := OpenProcess(PROCESS_SET_INFORMATION, False, APid);
  if H = 0 then
    Exit(GetLastError);
  try
    if SetPriorityClass(H, PriorityClass) then
      Result := 0
    else
      Result := GetLastError;
  finally
    CloseHandle(H);
  end;
end;

function SuspendProcessById(APid: Cardinal; ASuspend: Boolean): Cardinal;
var
  H: THandle;
  Status: Integer;
begin
  if (APid = 0) or (APid = GetCurrentProcessId) then
    Exit(ERROR_ACCESS_DENIED);
  H := OpenProcess(PROCESS_SUSPEND_RESUME, False, APid);
  if H = 0 then
    Exit(GetLastError);
  try
    if ASuspend then
      Status := NtSuspendProcess(H)
    else
      Status := NtResumeProcess(H);
    if Status >= 0 then
      Result := 0
    else
      Result := ERROR_ACCESS_DENIED;
  finally
    CloseHandle(H);
  end;
end;

function ProcessImagePath(APid: Cardinal): string;
var
  H: THandle;
  Path: array[0..32767] of WideChar;
  PathLen: DWORD;
begin
  Result := '';
  H := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, APid);
  if H = 0 then
    Exit;
  try
    PathLen := Length(Path);
    if QueryImageName(H, 0, @Path[0], PathLen) then
      Result := PWideChar(@Path[0]);
  finally
    CloseHandle(H);
  end;
end;

end.

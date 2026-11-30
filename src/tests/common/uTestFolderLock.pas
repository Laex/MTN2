unit uTestFolderLock;

{ Makes a folder whose listing the system refuses, for tests of how an
  unreadable folder is reported. }

interface

/// <summary>Denies everyone the listing of APath.</summary>
procedure LockFolderListing(const APath: string);

/// <summary>Takes the denial back; call before the folder is removed.</summary>
procedure UnlockFolderListing(const APath: string);

implementation

uses
  System.SysUtils{$IFDEF MSWINDOWS}, Winapi.Windows{$ENDIF};

{$IFDEF MSWINDOWS}
const
  cEveryone = '*S-1-1-0';

procedure RunIcacls(const AArguments: string);
var
  Startup: TStartupInfo;
  Info: TProcessInformation;
  Line: string;
  ExitCode: DWORD;
begin
  Line := 'icacls.exe ' + AArguments;
  UniqueString(Line);
  FillChar(Startup, SizeOf(Startup), 0);
  Startup.cb := SizeOf(Startup);
  if not CreateProcess(nil, PChar(Line), nil, nil, False, CREATE_NO_WINDOW,
    nil, nil, Startup, Info) then
    RaiseLastOSError;
  try
    WaitForSingleObject(Info.hProcess, 30000);
    if not GetExitCodeProcess(Info.hProcess, ExitCode) or (ExitCode <> 0) then
      raise Exception.Create('command failed: ' + Line);
  finally
    CloseHandle(Info.hThread);
    CloseHandle(Info.hProcess);
  end;
end;

procedure LockFolderListing(const APath: string);
begin
  RunIcacls('"' + APath + '" /deny ' + cEveryone + ':(RD)');
end;

procedure UnlockFolderListing(const APath: string);
begin
  RunIcacls('"' + APath + '" /remove:d ' + cEveryone);
end;
{$ELSE}
// Tests that need a locked folder belong to the WindowsOnly category.
procedure LockFolderListing(const APath: string);
begin
  raise ENotSupportedException.Create('Folder listing cannot be locked here');
end;

procedure UnlockFolderListing(const APath: string);
begin
end;
{$ENDIF}

end.

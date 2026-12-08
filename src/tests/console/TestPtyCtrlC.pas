unit TestPtyCtrlC;

{ Ctrl+C (ETX written to the pseudo console) stops the running command and
  leaves the shell alive; at an idle prompt it does nothing. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestPtyCtrlC = class
  public
    [Test] procedure CtrlCStopsCommandAndKeepsShell;
  end;

implementation

uses
  System.SysUtils, System.Classes, Winapi.Windows, uConPty;

var
  GOutput: string;
  GExited: Boolean;

procedure Pump(AMs: Integer);
var
  UntilTick: UInt64;
begin
  UntilTick := GetTickCount64 + UInt64(AMs);
  while GetTickCount64 < UntilTick do
  begin
    CheckSynchronize;
    Sleep(5);
  end;
end;

function WaitForFrom(const AMarker: string; AFromLen, ATimeoutMs: Integer): Boolean;
var
  UntilTick: UInt64;
begin
  UntilTick := GetTickCount64 + UInt64(ATimeoutMs);
  repeat
    Pump(50);
    if Pos(AMarker, GOutput, AFromLen + 1) > 0 then
      Exit(True);
  until GetTickCount64 >= UntilTick;
  Result := False;
end;

function WaitFor(const AMarker: string; ATimeoutMs: Integer): Boolean;
begin
  Result := WaitForFrom(AMarker, 0, ATimeoutMs);
end;

function WaitChildGone(APty: TConPtySession; ATimeoutMs: Integer): Boolean;
var
  UntilTick: UInt64;
begin
  UntilTick := GetTickCount64 + UInt64(ATimeoutMs);
  repeat
    if not APty.HasChildProcess then
      Exit(True);
    Pump(50);
  until GetTickCount64 >= UntilTick;
  Result := not APty.HasChildProcess;
end;

procedure TTestPtyCtrlC.CtrlCStopsCommandAndKeepsShell;
var
  Pty: TConPtySession;
  PromptFrom: Integer;
begin
  Pty := TConPtySession.Create;
  try
    GOutput := '';
    GExited := False;
    Pty.OnOutput := procedure(const AText: string)
      begin
        GOutput := GOutput + AText;
      end;
    Pty.OnExit := procedure(ACode: DWORD)
      begin
        GExited := True;
      end;
    // CI runners (and background pwsh jobs) can inherit IGNORE_CTRL_C; clear it
    // before spawning cmd.exe so ConPTY 0x03 stops child commands as expected.
    SetConsoleCtrlHandler(nil, False);
    Assert.IsTrue(Pty.StartShell('cmd', GetCurrentDir, 80, 25), 'StartShell: ' + Pty.LastError);
    Assert.IsTrue(WaitFor('>', 10000), 'the shell prints its first prompt');

    Pty.WriteInput(#3);
    Pump(1000);
    Assert.IsFalse(GExited, 'Ctrl+C at an idle prompt leaves the shell running');

    Pty.WriteInput('ping -n 60 127.0.0.1' + #13);
    // TTL= arrives with the first reply (locale-independent), so ping runs
    // before Ctrl+C; a fixed sleep loses that race under CPU load and the
    // ETX then hits the idle prompt while echo waits for ping to finish.
    Assert.IsTrue(WaitFor('TTL=', 10000), 'ping is running');
    PromptFrom := Length(GOutput);
    Pty.WriteInput(#3);
    // Wait until the child process exits and cmd prints a fresh prompt before
    // sending the next command; conhost can flush pending input on Ctrl+C.
    Assert.IsTrue(WaitChildGone(Pty, 10000),
      'Ctrl+C stops the running child process; tail=' +
      StringReplace(Copy(GOutput, PromptFrom + 1, 200), #13#10, '\n', [rfReplaceAll]));
    Assert.IsTrue(WaitForFrom('>', PromptFrom, 10000), 'cmd prints a new prompt after Ctrl+C');
    Pty.WriteInput('echo CTRLC_ALIVE_' + IntToStr(GetTickCount64) + #13);
    Assert.IsTrue(WaitForFrom('CTRLC_ALIVE_', PromptFrom, 8000), 'the prompt returns after Ctrl+C stopped the command');
    Assert.IsFalse(GExited, 'Ctrl+C on a running command leaves the shell running');
  finally
    Pty.Terminate;
    Pty.Free;
  end;
end;

end.

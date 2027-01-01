unit TestPsBackspaceFlow;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture, Category('Manual')]
  TTestPsBackspaceFlow = class
  public
    [Test] procedure Run;
  end;

implementation

uses
  System.SysUtils, System.Classes, Winapi.Windows,
  uConsoleBuffer,
  uANSIParser,
  uTerminalTypes,
  uConPty;

procedure Pump(AMs: Integer);
var
  UntilTick: UInt64;
  Msg: TMsg;
begin
  UntilTick := GetTickCount64 + UInt64(AMs);
  while GetTickCount64 < UntilTick do
  begin
    while PeekMessage(Msg, 0, 0, 0, PM_REMOVE) do
    begin
      TranslateMessage(Msg);
      DispatchMessage(Msg);
    end;
    CheckSynchronize;
    Sleep(5);
  end;
end;

procedure SimulatePsSession;
var
  Buf: TConsoleBuffer;
  Pty: TConPtySession;
  ExpectedPrompt: string;

  procedure ExpectLine(const AText: string);
  var
    Deadline: UInt64;
    Row, Col: Integer;
    Line: string;
  begin
    Deadline := GetTickCount64 + 10000;
    repeat
      Pump(50);
      if Buf.GetInputCursor(Row, Col) then
      begin
        Line := Buf.GetLine(Row).TrimRight;
        if (Line = AText.TrimRight) and (Col = Length(AText)) then
          Exit;
      end;
    until GetTickCount64 >= Deadline;
    Assert.Fail(Format('Expected "%s", got "%s" at column %d', [AText, Line, Col]));
  end;

begin
  ExpectedPrompt := 'PS ' + ExcludeTrailingPathDelimiter(GetCurrentDir) + '> ';
  Buf := TConsoleBuffer.Create;
  Pty := TConPtySession.Create;
  try
    Pty.OnOutput := procedure(const AText: string)
      begin
        Buf.AppendOutputEx(AText, 120, 25);
      end;
    if not Pty.StartShell('powershell', GetCurrentDir, 120, 25) then
      raise Exception.Create(Pty.LastError);

    ExpectLine(ExpectedPrompt);
    Pty.WriteInput('abc');
    ExpectLine(ExpectedPrompt + 'abc');
    Pty.WriteInput(#8#8#8);
    ExpectLine(ExpectedPrompt);
    Pty.WriteInput(#8#8#8);
    Pump(400);
    ExpectLine(ExpectedPrompt);
    Pty.Terminate;
    Pump(200);
  finally
    Pty.Free;
    Buf.Free;
  end;
end;

{ TTestPsBackspaceFlow }

procedure TTestPsBackspaceFlow.Run;
begin
  SimulatePsSession;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPsBackspaceFlow);

end.

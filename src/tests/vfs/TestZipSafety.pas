unit TestZipSafety;

{ Extracting and updating a zip never destroys a file without being told to,
  never removes an entry that was not named, and never reports success when an
  entry did not arrive intact. }

interface

uses
  System.SysUtils, DUnitX.TestFramework, uVfsTypes;

type
  [TestFixture]
  TTestZipSafety = class
  private
    FRoot, FZip, FOut: string;
    FError: TVfsError;
    FSkipped: Integer;
    procedure MakeZip(const ANames, ATexts: array of string);
    function Run(const AFrom, ATo: string; AOverwrite: Boolean): Boolean;
    function Delete(const AUri: string): Boolean;
    procedure Wait(const ADone: TFunc<Boolean>);
    function Inner(const AName: string): string;
    function Names: string;
    function OutText(const AName: string): string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure ExtractKeepsAnExistingFileUnlessToldToOverwrite;
    [Test] procedure EntriesWithUnsafeNamesAreReported;
    [Test] procedure DamagedEntryIsReportedAndDoesNotReplaceAFile;
    [Test] procedure NamesThatDifferByATrailingDotBothArrive;
    [Test] procedure DeletingOneNameLeavesTheNameInAnotherCase;
    [Test] procedure SecondEntryForOneFileIsSkippedNotWrittenOverTheFirst;
    [Test] procedure EmptyFoldersReachTheArchive;
  end;

implementation

uses
  System.Classes, System.IOUtils, System.Zip,
  uVfsUtils, uVfsRegistry, uZipNames;

procedure TTestZipSafety.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, 'MTN2_TestZipSafety_' +
    TGUID.NewGuid.ToString);
  FZip := TPath.Combine(FRoot, 'a.zip');
  FOut := TPath.Combine(FRoot, 'out');
  TDirectory.CreateDirectory(FOut);
end;

procedure TTestZipSafety.TearDown;
begin
  DeletePathTree(FRoot);
end;

procedure TTestZipSafety.MakeZip(const ANames, ATexts: array of string);
var
  Zip: TZipFile;
  I: Integer;
begin
  Zip := TZipFile.Create;
  try
    Zip.Open(FZip, zmWrite);
    for I := 0 to High(ANames) do
      // Stored, so that a test can find the content in the file and damage it.
      Zip.Add(TEncoding.ASCII.GetBytes(ATexts[I]), ANames[I], zcStored);
  finally
    Zip.Free;
  end;
end;

function TTestZipSafety.Inner(const AName: string): string;
begin
  Result := PathToFileUri(FZip) + '!/' + AName;
end;

procedure TTestZipSafety.Wait(const ADone: TFunc<Boolean>);
var
  Limit: UInt64;
begin
  Limit := TThread.GetTickCount64 + 30000;
  while not ADone() do
  begin
    CheckSynchronize(20);
    Assert.IsTrue(TThread.GetTickCount64 < Limit, 'operation timed out');
  end;
end;

function TTestZipSafety.Run(const AFrom, ATo: string; AOverwrite: Boolean): Boolean;
var
  Token: IJobCancelToken;
  Done, Ok: Boolean;
  Error: TVfsError;
begin
  Token := TJobCancelToken.Create;
  Done := False;
  Ok := False;
  CreateDefaultVfs.CopyAsync(AFrom, ATo, Token, nil,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      Ok := ASuccess;
      Error := AError;
      Done := True;
    end, AOverwrite, False);
  Wait(function: Boolean begin Result := Done end);
  FError := Error;
  FSkipped := JobSkippedCount(Token);
  Result := Ok;
end;

function TTestZipSafety.Delete(const AUri: string): Boolean;
var
  Done, Ok: Boolean;
begin
  Done := False;
  Ok := False;
  CreateDefaultVfs.DeleteAsync(AUri, vdmPermanent, nil, nil,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      Ok := ASuccess;
      Done := True;
    end);
  Wait(function: Boolean begin Result := Done end);
  Result := Ok;
end;

function TTestZipSafety.Names: string;
var
  Zip: TZipFile;
begin
  Zip := TZipFile.Create;
  try
    Zip.Open(FZip, zmRead);
    Result := string.Join('|', Zip.FileNames);
  finally
    Zip.Free;
  end;
end;

function TTestZipSafety.OutText(const AName: string): string;
begin
  Result := TFile.ReadAllText(TPath.Combine(FOut, AName));
end;

procedure TTestZipSafety.ExtractKeepsAnExistingFileUnlessToldToOverwrite;
var
  Dest: string;
begin
  MakeZip(['dir/a.txt', 'dir/b.txt'], ['packed', 'other']);
  Dest := TPath.Combine(FOut, 'a.txt');
  TFile.WriteAllText(Dest, 'mine');

  Run(Inner('dir'), PathToFileUri(FOut), False);
  Assert.AreEqual('mine', OutText('a.txt'));
  Assert.AreEqual('other', OutText('b.txt'));
  Assert.AreEqual(1, FSkipped);

  Assert.IsFalse(Run(Inner('dir/a.txt'), PathToFileUri(Dest), False));
  Assert.IsTrue(FError.Code = vecAlreadyExists, FError.Message);
  Assert.AreEqual('mine', OutText('a.txt'));

  Assert.IsTrue(Run(Inner('dir/a.txt'), PathToFileUri(Dest), True), FError.Message);
  Assert.AreEqual('packed', OutText('a.txt'));
end;

procedure TTestZipSafety.EntriesWithUnsafeNamesAreReported;
begin
  MakeZip(['dir/ok.txt', 'dir/../escaped.txt'], ['fine', 'other']);

  Assert.IsFalse(Run(Inner('dir'), PathToFileUri(FOut), True));
  Assert.AreEqual('fine', OutText('ok.txt'));
  Assert.IsFalse(TFile.Exists(TPath.Combine(FRoot, 'escaped.txt')));
end;

procedure TTestZipSafety.NamesThatDifferByATrailingDotBothArrive;
begin
  MakeZip(['dir/name', 'dir/name.'], ['plain', 'dotted']);

  Assert.IsTrue(Run(Inner('dir'), PathToFileUri(FOut), True), FError.Message);
  Assert.AreEqual('plain', OutText('name'));
  Assert.AreEqual('dotted', TFile.ReadAllText(WinApiPath(TPath.Combine(FOut, 'name') + '.')));
end;

procedure TTestZipSafety.DamagedEntryIsReportedAndDoesNotReplaceAFile;
var
  Bytes: TBytes;
  I: Integer;
begin
  MakeZip(['a.txt'], ['QQQQQQQQ']);
  Bytes := TFile.ReadAllBytes(FZip);
  I := 0;
  // Four in a row: a header byte alone can have the same value.
  while (I + 3 < Length(Bytes)) and not ((Bytes[I] = Ord('Q')) and
    (Bytes[I + 1] = Ord('Q')) and (Bytes[I + 2] = Ord('Q')) and
    (Bytes[I + 3] = Ord('Q'))) do
    Inc(I);
  Assert.IsTrue(I + 3 < Length(Bytes), 'content not found');
  Bytes[I] := Ord('Z');
  TFile.WriteAllBytes(FZip, Bytes);
  TFile.WriteAllText(TPath.Combine(FOut, 'a.txt'), 'mine');

  Assert.IsFalse(Run(Inner('a.txt'), PathToFileUri(TPath.Combine(FOut, 'a.txt')), True));
  Assert.AreEqual('mine', OutText('a.txt'));
  Assert.AreEqual(1, Integer(Length(TDirectory.GetFiles(FOut))), 'no part file is left');
end;

procedure TTestZipSafety.DeletingOneNameLeavesTheNameInAnotherCase;
begin
  MakeZip(['A.txt', 'a.txt'], ['upper', 'lower']);

  Assert.IsTrue(Delete(Inner('a.txt')));
  Assert.AreEqual('A.txt', Names);
  // The rewritten archive still gives the other entry back intact.
  Assert.IsTrue(Run(Inner('A.txt'), PathToFileUri(TPath.Combine(FOut, 'got.txt')),
    True), FError.Message);
  Assert.AreEqual('upper', OutText('got.txt'));
end;

procedure TTestZipSafety.SecondEntryForOneFileIsSkippedNotWrittenOverTheFirst;
begin
  MakeZip(['dir/same.txt', 'dir/same.txt'], ['first', 'second']);

  Run(Inner('dir'), PathToFileUri(FOut), True);
  Assert.AreEqual(1, FSkipped);
  Assert.AreEqual('first', OutText('same.txt'));
end;

procedure TTestZipSafety.EmptyFoldersReachTheArchive;
var
  Src: string;
  Name, All: string;
begin
  Src := TPath.Combine(FRoot, 'tree');
  TDirectory.CreateDirectory(TPath.Combine(Src, 'empty'));
  TFile.WriteAllText(TPath.Combine(Src, 'a.txt'), 'x');

  Assert.IsTrue(Run(PathToFileUri(Src), Inner('tree'), True), FError.Message);
  All := '';
  for Name in Names.Split(['|']) do
    All := All + '|' + NormZipName(Name);
  Assert.Contains(All + '|', '|tree/empty|');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestZipSafety);

end.

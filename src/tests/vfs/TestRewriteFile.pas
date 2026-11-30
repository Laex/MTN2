unit TestRewriteFile;

{ Rewriting a file in place keeps what belongs to it, and a write that fails
  leaves the previous content. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestRewriteFile = class
  private
    FRoot, FPath: string;
    function Content: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure LongerAndShorterContentReplaceTheFile;
    [Test] procedure TextKeepsTheEncodingPreamble;
    {$IFDEF MSWINDOWS}
    [Test] procedure ExtraStreamsStay;
    [Test] procedure FailedWriteLeavesThePreviousContent;
    [Test] procedure FailedTextWriteLeavesThePreviousContent;
    {$ENDIF}
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.SysUtils, System.Classes, System.IOUtils, uVfsUtils;

procedure TTestRewriteFile.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, 'MTN2_TestRewriteFile_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(FRoot);
  FPath := TPath.Combine(FRoot, 'a.txt');
  TFile.WriteAllText(FPath, 'previous');
end;

procedure TTestRewriteFile.TearDown;
begin
  DeletePathTree(FRoot);
end;

function TTestRewriteFile.Content: string;
begin
  Result := TEncoding.ASCII.GetString(TFile.ReadAllBytes(FPath));
end;

procedure TTestRewriteFile.LongerAndShorterContentReplaceTheFile;
begin
  RewriteFileSafely(FPath, TEncoding.ASCII.GetBytes('a longer content'));
  Assert.AreEqual('a longer content', Content);
  RewriteFileSafely(FPath, TEncoding.ASCII.GetBytes('ab'));
  Assert.AreEqual('ab', Content);
  Assert.AreEqual(1, Integer(Length(TDirectory.GetFiles(FRoot))), 'no copy is left');
end;

procedure TTestRewriteFile.TextKeepsTheEncodingPreamble;
var
  Bytes: TBytes;
  Enc: TEncoding;
begin
  WriteTextFileSafely(FPath, 'a longer content', TEncoding.UTF8);
  Bytes := TFile.ReadAllBytes(FPath);
  Assert.IsTrue(Length(Bytes) >= 3, 'the preamble is written');
  Assert.AreEqual($EF, Integer(Bytes[0]));
  Assert.AreEqual($BB, Integer(Bytes[1]));
  Assert.AreEqual($BF, Integer(Bytes[2]));
  Assert.AreEqual('a longer content', TFile.ReadAllText(FPath, TEncoding.UTF8));
  Enc := TUTF8Encoding.Create(False);
  try
    WriteTextFileSafely(FPath, 'ab', Enc);
  finally
    Enc.Free;
  end;
  Bytes := TFile.ReadAllBytes(FPath);
  Assert.IsTrue((Length(Bytes) = 0) or (Bytes[0] <> $EF), 'no preamble');
  Assert.AreEqual('ab', Content);
  Assert.AreEqual(1, Integer(Length(TDirectory.GetFiles(FRoot))), 'no copy is left');
end;

{$IFDEF MSWINDOWS}
procedure TTestRewriteFile.ExtraStreamsStay;
var
  Stream: TFileStream;
begin
  try
    Stream := TFileStream.Create(FPath + ':note', fmCreate);
  except
    on EFCreateError do
      Assert.Pass('the temp folder keeps no extra streams');
  end;
  Stream.Free;
  RewriteFileSafely(FPath, TEncoding.ASCII.GetBytes('new'));
  Assert.IsTrue(TFile.Exists(FPath + ':note'));
end;

procedure TTestRewriteFile.FailedWriteLeavesThePreviousContent;
var
  Holder: TFileStream;
  Bytes: TBytes;
begin
  // A locked range past the end of the file makes a longer write fail.
  Holder := TFileStream.Create(FPath, fmOpenRead or fmShareDenyNone);
  try
    Assert.IsTrue(LockFile(Holder.Handle, 100, 0, 100, 0));
    try
      SetLength(Bytes, 150);
      FillChar(Bytes[0], Length(Bytes), Ord('x'));
      Assert.WillRaiseAny(
        procedure
        begin
          RewriteFileSafely(FPath, Bytes);
        end);
    finally
      UnlockFile(Holder.Handle, 100, 0, 100, 0);
    end;
  finally
    Holder.Free;
  end;
  Assert.AreEqual('previous', Content);
  Assert.AreEqual(1, Integer(Length(TDirectory.GetFiles(FRoot))), 'no copy is left');
end;

procedure TTestRewriteFile.FailedTextWriteLeavesThePreviousContent;
var
  Holder: TFileStream;
begin
  Holder := TFileStream.Create(FPath, fmOpenRead or fmShareDenyNone);
  try
    Assert.IsTrue(LockFile(Holder.Handle, 100, 0, 100, 0));
    try
      Assert.WillRaiseAny(
        procedure
        begin
          WriteTextFileSafely(FPath, StringOfChar('x', 200), TEncoding.UTF8);
        end);
    finally
      UnlockFile(Holder.Handle, 100, 0, 100, 0);
    end;
  finally
    Holder.Free;
  end;
  Assert.AreEqual('previous', Content);
  Assert.AreEqual(1, Integer(Length(TDirectory.GetFiles(FRoot))), 'no copy is left');
end;
{$ENDIF}

initialization
  TDUnitX.RegisterTestFixture(TTestRewriteFile);

end.

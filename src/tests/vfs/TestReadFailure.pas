unit TestReadFailure;

{ A read that fails in the middle of a file is an error, not the end of the
  file: otherwise a part of the file passes for all of it. A locked byte range
  makes such a read on Windows. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestReadFailure = class
  private
    FPath: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure WholeFileReadReportsTheFailure;
  end;

implementation

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.IOUtils,
  uVfsTypes, uVfsUtils, uFileVfs;

const
  cSize = 1024 * 1024;
  cLocked = 600 * 1024;

procedure TTestReadFailure.Setup;
var
  Bytes: TBytes;
begin
  FPath := TPath.Combine(TPath.GetTempPath, 'mtn2-read-' + TPath.GetGUIDFileName(False));
  SetLength(Bytes, cSize);
  FillChar(Bytes[0], cSize, Ord('x'));
  TFile.WriteAllBytes(FPath, Bytes);
end;

procedure TTestReadFailure.TearDown;
begin
  TFile.Delete(FPath);
end;

procedure TTestReadFailure.WholeFileReadReportsTheFailure;
var
  Holder: TFileStream;
  Vfs: IVirtualFileSystem;
  Done: Boolean;
  Got: Integer;
  Code: TVfsErrorCode;
  Limit: UInt64;
begin
  Holder := TFileStream.Create(FPath, fmOpenRead or fmShareDenyNone);
  try
    Assert.IsTrue(LockFile(Holder.Handle, cLocked, 0, 4096, 0));
    try
      Vfs := TFileVirtualFileSystem.Create;
      Done := False;
      Got := 0;
      Code := vecOk;
      Vfs.ReadBytesAsync(PathToFileUri(FPath), cSize, nil,
        procedure(const ABytes: TBytes; const AError: TVfsError)
        begin
          Got := Length(ABytes);
          Code := AError.Code;
          Done := True;
        end);
      Limit := TThread.GetTickCount64 + 10000;
      while not Done do
      begin
        CheckSynchronize(20);
        Assert.IsTrue(TThread.GetTickCount64 < Limit, 'read timed out');
      end;
      Assert.IsTrue(Code <> vecOk,
        Format('%d of %d bytes passed for the whole file', [Got, cSize]));
    finally
      UnlockFile(Holder.Handle, cLocked, 0, 4096, 0);
    end;
  finally
    Holder.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestReadFailure);

end.

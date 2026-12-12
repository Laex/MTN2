unit TestMtp;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestMtp = class
  public
    [Test] procedure PathsKeepUnicodeAndRejectTraversal;
    [Test] procedure ProtectsDevicesAndStorage;
    [Test] procedure CancelledListingStopsBeforeDiscovery;
    [Test] procedure TransfersBinaryFilesInChunks;
    [Test] procedure DetectsTruncatedDownloads;
    [Test] procedure ListsStorageAndNegotiatesReadBuffers;
    [Test] procedure CopyRoundTripHonorsOverwrite;
    [Test] [Category('Manual')] procedure ListsWindowsPortableDevices;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.JSON, System.IOUtils, Winapi.ActiveX,
  uPluginHostAbi, uMtpVfs, uWpd, uVfsTypes;

type
  TMemoryPhone = class(TWpdSession)
    Storage: TMemoryStream;
    procedure Open(const Id: string); override;
    function Children(const Parent: string): TArray<TWpdItem>; override;
    function Reader(const Id: string): IStream; override;
    function Writer(const Parent, Name, Existing: string; Size: Int64): IStream; override;
    destructor Destroy; override;
  end;

destructor TMemoryPhone.Destroy;
begin
  Storage.Free;
  inherited;
end;

procedure TMemoryPhone.Open(const Id: string);
begin
  Assert.AreEqual('pnp', Id);
  if Storage = nil then
    Storage := TMemoryStream.Create;
end;

function TMemoryPhone.Children(const Parent: string): TArray<TWpdItem>;
begin
  SetLength(Result, 1);
  Result[0].Folder := True;
  if Parent = '' then
  begin
    Result[0].Name := 'Phone';
    Result[0].Id := 'pnp';
  end
  else if Parent = 'DEVICE' then
  begin
    Result[0].Name := 'SD';
    Result[0].Id := 'store';
  end
  else
  begin
    Assert.AreEqual('store', Parent);
    if Storage.Size = 0 then
      Exit(nil);
    Result[0].Name := 'data';
    Result[0].Id := 'object';
    Result[0].Folder := False;
    Result[0].Size := Storage.Size;
  end;
end;

function TMemoryPhone.Reader(const Id: string): IStream;
begin
  Assert.AreEqual('object', Id);
  Storage.Position := 0;
  Result := TStreamAdapter.Create(Storage);
end;

function TMemoryPhone.Writer(const Parent, Name, Existing: string; Size: Int64): IStream;
begin
  Assert.AreEqual('store', Parent);
  Assert.AreEqual('data', Name);
  Storage.Clear;
  Result := TStreamAdapter.Create(Storage);
end;

procedure TTestMtp.ListsStorageAndNegotiatesReadBuffers;
var
  Phone: TMemoryPhone;
  C: TVfsCallbacksCdeclV2;
  Size, More: Int64;
  Buf: TBytes;
begin
  Phone := TMemoryPhone.Create(nil);
  try
    C := MtpCallbacks;
    Assert.AreEqual(Int64(Ord(verNeedsBiggerBuffer)),
      C.ListDirectory('mtp:///Phone', Phone, nil, 0, nil, 0, Size, More));
    SetLength(Buf, Size);
    Assert.AreEqual(Int64(0), C.ListDirectory('mtp:///Phone', Phone, nil, 0, PAnsiChar(Buf), Length(Buf), Size, More));
    Assert.IsTrue(TEncoding.UTF8.GetString(Buf, 0, Size).Contains('"SD"'));
    Assert.AreEqual(Int64(0), C.WriteText('mtp:///Phone/SD/data', 'test', Phone, nil));
    Assert.AreEqual(Int64(Ord(verNeedsBiggerBuffer)), C.ReadText('mtp:///Phone/SD/data', 3, Phone, nil, nil, 0, Size));
    Assert.AreEqual(Int64(4), Size);
    Assert.AreEqual(Int64(0), C.ReadText('mtp:///Phone/SD/data', 3, Phone, nil, PAnsiChar(Buf), 4, Size));
    Assert.AreEqual('tes', UTF8ToString(PAnsiChar(Buf)));
  finally
    Phone.Free;
  end;
end;

procedure TTestMtp.CopyRoundTripHonorsOverwrite;
var
  Phone: TMemoryPhone;
  C: TVfsCallbacksCdeclV2;
  Path: string;
  Local: UTF8String;
begin
  Path := TPath.GetTempFileName;
  Phone := TMemoryPhone.Create(nil);
  try
    C := MtpCallbacks;
    Local := UTF8String(PathToFileUri(Path));
    TFile.WriteAllBytes(Path, [0, 255, 17]);
    Assert.AreEqual(Int64(0), C.CopyItem(PAnsiChar(Local), 'mtp:///Phone/SD/data', 0, Phone, nil));
    TFile.WriteAllBytes(Path, [1]);
    Assert.AreEqual(Int64(Ord(verAlreadyExists)), C.CopyItem(PAnsiChar(Local), 'mtp:///Phone/SD/data', 0, Phone, nil));
    Assert.AreEqual(Int64(Ord(verAlreadyExists)), C.CopyItem('mtp:///Phone/SD/data', PAnsiChar(Local), 0, Phone, nil));
    Assert.IsTrue(TFile.ReadAllBytes(Path)[0] = 1);
    Assert.AreEqual(Int64(0), C.CopyItem('mtp:///Phone/SD/data', PAnsiChar(Local), 1, Phone, nil));
    Assert.IsTrue(TFile.ReadAllBytes(Path)[1] = 255);
  finally
    Phone.Free;
    TFile.Delete(Path);
  end;
end;

procedure TTestMtp.PathsKeepUnicodeAndRejectTraversal;
var
  Parts: TArray<string>;
begin
  Assert.IsTrue(MtpPath('mtp:///', Parts));
  Assert.IsTrue(Length(Parts) = 0);
  Assert.IsTrue(MtpPath('mtp:///Phone [123]/SD Card/Фото + 5%/', Parts));
  Assert.AreEqual('Фото + 5%', Parts[2]);
  Assert.IsFalse(MtpPath('adb:///Phone/SD', Parts));
  Assert.IsFalse(MtpPath('mtp:///Phone/SD/../x', Parts));
  Assert.IsFalse(MtpPath('mtp:///Phone/SD/x\y', Parts));
  Assert.IsFalse(MtpPath('mtp:///Phone//x', Parts));
end;

procedure TTestMtp.ProtectsDevicesAndStorage;
var
  C: TVfsCallbacksCdeclV2;
  IsDir: Int64;
begin
  C := MtpCallbacks;
  Assert.AreEqual(Int64(0), C.Exists('mtp:///', nil, nil, IsDir));
  Assert.AreEqual(Int64(1), IsDir);
  Assert.AreEqual(Int64(Ord(verNotSupported)), C.Delete('mtp:///Phone', 0, nil, nil));
  Assert.AreEqual(Int64(Ord(verNotSupported)), C.Delete('mtp:///Phone/SD', 0, nil, nil));
  Assert.AreEqual(Int64(Ord(verNotSupported)), C.CreateDirectory('mtp:///Phone/SD', nil, nil));
  Assert.AreEqual(Int64(Ord(verInvalidURI)), C.Delete('mtp:///Phone/SD/..', 0, nil, nil));
end;

function Cancelled(Ctx: PVfsOpContext): Int64; cdecl;
begin
  Result := 1;
end;

procedure TTestMtp.CancelledListingStopsBeforeDiscovery;
var
  Ctx: TVfsOpContext;
  C: TVfsCallbacksCdeclV2;
  Size, More: Int64;
begin
  Ctx := Default(TVfsOpContext);
  Ctx.IsCancelled := Cancelled;
  C := MtpCallbacks;
  Assert.AreEqual(Int64(Ord(verCancelled)), C.ListDirectory('mtp:///', nil, @Ctx, 0, nil, 0, Size, More));
end;

procedure TTestMtp.TransfersBinaryFilesInChunks;
var
  Session: TWpdSession;
  Source, Dest: TMemoryStream;
  Remote: IStream;
  Bytes: TBytes;
  I: Integer;
  Position: LargeUInt;
begin
  SetLength(Bytes, 600003);
  for I := 0 to High(Bytes) do
    Bytes[I] := I mod 256;
  Session := TWpdSession.Create(nil);
  Source := TBytesStream.Create(Bytes);
  Dest := TMemoryStream.Create;
  try
    Remote := TStreamAdapter.Create(TMemoryStream.Create, soOwned);
    TransferMtp(Session, Remote, Source, True, Source.Size, nil);
    Remote.Seek(0, STREAM_SEEK_SET, Position);
    TransferMtp(Session, Remote, Dest, False, Source.Size, nil);
    Assert.AreEqual(Source.Size, Dest.Size);
    Assert.IsTrue(CompareMem(Source.Memory, Dest.Memory, Source.Size));
  finally
    Remote := nil;
    Dest.Free;
    Source.Free;
    Session.Free;
  end;
end;

procedure TTestMtp.DetectsTruncatedDownloads;
var
  Session: TWpdSession;
  Dest: TMemoryStream;
  Remote: IStream;
begin
  Session := TWpdSession.Create(nil);
  Dest := TMemoryStream.Create;
  try
    Remote := TStreamAdapter.Create(TMemoryStream.Create, soOwned);
    Assert.WillRaise(procedure
      begin
        TransferMtp(Session, Remote, Dest, False, 1, nil);
      end, EReadError);
  finally
    Remote := nil;
    Dest.Free;
    Session.Free;
  end;
end;

procedure TTestMtp.ListsWindowsPortableDevices;
var
  C: TVfsCallbacksCdeclV2;
  Size, More: Int64;
  Buffer: TBytes;
  Json: TJSONValue;
begin
  C := MtpCallbacks;
  SetLength(Buffer, 65536);
  Assert.AreEqual(Int64(0), C.ListDirectory('mtp:///', nil, nil, 0, PAnsiChar(Buffer), Length(Buffer), Size, More));
  Json := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(Buffer, 0, Size));
  try
    Assert.IsTrue(Json is TJSONArray);
    Assert.AreEqual(Int64(0), More);
  finally
    Json.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestMtp);

end.

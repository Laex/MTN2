unit TestDevTools;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDevTools = class
  public
    [Test] procedure TestBase64UrlDecodeWithoutPaddingAndWithUrlAlphabet;
    [Test] procedure TestBase64UrlDecodeRejectsGarbage;
    [Test] procedure TestDecodeJwtReadsHeaderPayloadAndDates;
    [Test] procedure TestDecodeJwtUnsignedHasNoSignatureBytes;
    [Test] procedure TestDecodeJwtRejectsNonJwt;
    [Test] procedure TestFindJwtPicksTokenFromText;
    [Test] procedure TestFindJwtReturnsEmptyWithoutToken;
    [Test] procedure TestDurationText;
    [Test] procedure TestReportSaysExpiredAndValid;
    [Test] procedure TestEntropyOfConstantAndUniformBytes;
    [Test] procedure TestEntropyGlyphScale;
    [Test] procedure TestBlockSizeGrowsWithLargeFiles;
    [Test] procedure TestBuildByteMapTellsTextFromRandom;
    [Test] procedure TestBuildByteMapMissingFileFails;
    [Test] procedure TestBuildByteMapCancelled;
    [Test] procedure TestRegionsMergeNeighbourBlocks;
    [Test] procedure TestSizeText;
    [Test] procedure TestDetectFormat;
    [Test] procedure TestJsonValidAndInvalid;
    [Test] procedure TestJsonErrorPosition;
    [Test] procedure TestXmlValidAndInvalid;
    [Test] procedure TestXmlErrorPosition;
    [Test] procedure TestYamlBasicChecks;
    [Test] procedure TestStructReport;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Math, System.NetEncoding,
  System.DateUtils, uJwt, uByteMap, uStructCheck;

function Enc(const AText: string): string;
begin
  Result := TNetEncoding.Base64.EncodeBytesToString(TEncoding.UTF8.GetBytes(AText));
  Result := Result.Replace(#13, '').Replace(#10, '').Replace('+', '-').Replace('/', '_')
    .Replace('=', '');
end;

function MakeToken(const APayload: string; const ASignature: string = 'c2lnbmF0dXJl'): string;
begin
  Result := Enc('{"alg":"HS256","typ":"JWT"}') + '.' + Enc(APayload) + '.' + ASignature;
end;

function UnixToUtc(AValue: Int64): TDateTime;
begin
  Result := UnixToDateTime(AValue, True);
end;

procedure TTestDevTools.TestBase64UrlDecodeWithoutPaddingAndWithUrlAlphabet;
var
  B: TBytes;
begin
  Assert.IsTrue(Base64UrlDecode('aGk', B));
  Assert.AreEqual('hi', TEncoding.UTF8.GetString(B));
  Assert.IsTrue(Base64UrlDecode('-_8', B));
  Assert.IsTrue(Length(B) = 2);
  Assert.AreEqual(251, Integer(B[0]));
  Assert.AreEqual(255, Integer(B[1]));
end;

procedure TTestDevTools.TestBase64UrlDecodeRejectsGarbage;
var
  B: TBytes;
begin
  Assert.IsFalse(Base64UrlDecode('a$b!', B));
end;

procedure TTestDevTools.TestDecodeJwtReadsHeaderPayloadAndDates;
var
  Info: TJwtInfo;
  Err: string;
begin
  Assert.IsTrue(DecodeJwt(MakeToken('{"sub":"u1","iat":1700000000,"nbf":1700000100,"exp":1700003600}'),
    Info, Err), Err);
  Assert.AreEqual('HS256', Info.Algorithm);
  Assert.AreEqual('JWT', Info.TokenType);
  Assert.IsTrue(Info.HasIssued and Info.HasNotBefore and Info.HasExpires);
  Assert.AreEqual(Double(UnixToUtc(1700000000)), Double(Info.Issued), 1e-6);
  Assert.AreEqual(Double(UnixToUtc(1700003600)), Double(Info.Expires), 1e-6);
  Assert.IsTrue(Info.SignatureBytes > 0);
  Assert.IsTrue(Info.PayloadJson.Contains('u1'));
end;

procedure TTestDevTools.TestDecodeJwtUnsignedHasNoSignatureBytes;
var
  Info: TJwtInfo;
  Err: string;
begin
  Assert.IsTrue(DecodeJwt(Enc('{"alg":"none"}') + '.' + Enc('{"a":1}') + '.', Info, Err), Err);
  Assert.AreEqual(0, Info.SignatureBytes);
  Assert.IsFalse(Info.HasExpires);
end;

procedure TTestDevTools.TestDecodeJwtRejectsNonJwt;
var
  Info: TJwtInfo;
  Err: string;
begin
  Assert.IsFalse(DecodeJwt('not a token', Info, Err));
  Assert.IsNotEmpty(Err);
  Assert.IsFalse(DecodeJwt(Enc('plain') + '.' + Enc('text') + '.x', Info, Err));
end;

procedure TTestDevTools.TestFindJwtPicksTokenFromText;
var
  Tok: string;
begin
  Tok := MakeToken('{"sub":"u1"}');
  Assert.AreEqual(Tok, FindJwt('Authorization: Bearer ' + Tok + ' trailing'));
end;

procedure TTestDevTools.TestFindJwtReturnsEmptyWithoutToken;
begin
  Assert.AreEqual('', FindJwt('nothing here, just words and a.b.c'));
  Assert.AreEqual('', FindJwt(''));
end;

procedure TTestDevTools.TestDurationText;
begin
  Assert.AreEqual('45 s', JwtDurationText(45));
  Assert.AreEqual('5 min', JwtDurationText(300));
  Assert.AreEqual('2 h 5 min', JwtDurationText(2 * 3600 + 5 * 60));
  Assert.AreEqual('3 d 4 h', JwtDurationText(3 * 86400 + 4 * 3600));
end;

procedure TTestDevTools.TestReportSaysExpiredAndValid;
var
  Info: TJwtInfo;
  Err: string;
  L: TJwtLabels;
  Past, Future: string;
begin
  L := DefaultJwtLabels;
  L.ExpiredText := 'EXPIRED %s';
  L.ValidText := 'VALID %s';
  Assert.IsTrue(DecodeJwt(MakeToken('{"exp":1700003600}'), Info, Err), Err);
  Past := JwtReport(Info, UnixToUtc(1700003600 + 7200), L);
  Future := JwtReport(Info, UnixToUtc(1700003600 - 7200), L);
  Assert.IsTrue(Past.Contains('EXPIRED 2 h'), Past);
  Assert.IsTrue(Future.Contains('VALID 2 h'), Future);
  Assert.IsTrue(Past.Contains('HS256'));
end;

procedure TTestDevTools.TestEntropyOfConstantAndUniformBytes;
var
  B: TBytes;
  I: Integer;
begin
  SetLength(B, 1024);
  Assert.AreEqual(0.0, EntropyOfBytes(B, Length(B)), 1e-9);
  for I := 0 to High(B) do
    B[I] := I mod 256;
  Assert.AreEqual(8.0, EntropyOfBytes(B, Length(B)), 1e-9);
  for I := 0 to High(B) do
    B[I] := I mod 2;
  Assert.AreEqual(1.0, EntropyOfBytes(B, Length(B)), 1e-9);
  Assert.AreEqual(0.0, EntropyOfBytes(B, 0), 1e-9);
end;

procedure TTestDevTools.TestEntropyGlyphScale;
begin
  Assert.AreEqual('_', EntropyGlyph(0));
  Assert.AreEqual('.', EntropyGlyph(1));
  Assert.AreEqual('-', EntropyGlyph(3));
  Assert.AreEqual('+', EntropyGlyph(5));
  Assert.AreEqual('*', EntropyGlyph(6.5));
  Assert.AreEqual('#', EntropyGlyph(7.5));
  Assert.AreEqual('@', EntropyGlyph(7.99));
end;

procedure TTestDevTools.TestBlockSizeGrowsWithLargeFiles;
var
  Size: Int64;
begin
  Assert.AreEqual(Int64(cMinBlockSize), ByteMapBlockSize(0));
  Assert.AreEqual(Int64(cMinBlockSize), ByteMapBlockSize(1000000));
  Size := Int64(10) * 1024 * 1024 * 1024;
  Assert.IsTrue(ByteMapBlockSize(Size) mod cMinBlockSize = 0);
  Assert.IsTrue(ByteMapBlockSize(Size) * cMaxBlocks >= Size);
end;

procedure TTestDevTools.TestBuildByteMapTellsTextFromRandom;
var
  F: string;
  B: TBytes;
  I: Integer;
  Map: TByteMap;
  Err: string;
  Regions: TArray<TByteMapRegion>;
begin
  F := TPath.Combine(TPath.GetTempPath, 'mtn2-bytemap-test.bin');
  try
    SetLength(B, cMinBlockSize * 4);
    for I := 0 to cMinBlockSize * 2 - 1 do
      B[I] := Ord('a') + (I mod 3);
    RandSeed := 12345;
    for I := cMinBlockSize * 2 to High(B) do
      B[I] := Random(256);
    TFile.WriteAllBytes(F, B);
    Assert.IsTrue(BuildByteMap(F, function: Boolean begin Result := False end, Map, Err), Err);
    Assert.AreEqual(Int64(Length(B)), Map.Size);
    Assert.IsTrue(Length(Map.Entropy) = 4);
    Assert.IsTrue(Map.Entropy[0] < 2.0);
    Assert.IsTrue(Map.Entropy[3] > cHighEntropy);
    Regions := ByteMapRegions(Map, cHighEntropy);
    Assert.IsTrue(Length(Regions) = 1);
    Assert.AreEqual(Int64(cMinBlockSize * 2), Regions[0].First);
    Assert.AreEqual(Int64(Length(B)), Regions[0].After);
  finally
    if TFile.Exists(F) then
      TFile.Delete(F);
  end;
end;

procedure TTestDevTools.TestBuildByteMapMissingFileFails;
var
  Map: TByteMap;
  Err: string;
begin
  Assert.IsFalse(BuildByteMap(TPath.Combine(TPath.GetTempPath, 'mtn2-no-such-file.bin'),
    function: Boolean begin Result := False end, Map, Err));
  Assert.IsNotEmpty(Err);
end;

procedure TTestDevTools.TestBuildByteMapCancelled;
var
  F: string;
  Map: TByteMap;
  Err: string;
begin
  F := TPath.Combine(TPath.GetTempPath, 'mtn2-bytemap-cancel.bin');
  try
    TFile.WriteAllBytes(F, TBytes.Create(1, 2, 3, 4));
    Assert.IsFalse(BuildByteMap(F, function: Boolean begin Result := True end, Map, Err));
  finally
    if TFile.Exists(F) then
      TFile.Delete(F);
  end;
end;

procedure TTestDevTools.TestRegionsMergeNeighbourBlocks;
var
  Map: TByteMap;
  R: TArray<TByteMapRegion>;
begin
  Map.Size := 20000;
  Map.BlockSize := 4096;
  Map.Entropy := [1.0, 7.9, 7.9, 1.0, 7.9];
  R := ByteMapRegions(Map, 7.5);
  Assert.IsTrue(Length(R) = 2);
  Assert.AreEqual(Int64(4096), R[0].First);
  Assert.AreEqual(Int64(12288), R[0].After);
  Assert.AreEqual(Int64(16384), R[1].First);
  Assert.AreEqual(Int64(20000), R[1].After);
end;

procedure TTestDevTools.TestSizeText;
begin
  Assert.IsTrue(ByteMapSizeText(512).Contains('512'));
  Assert.AreNotEqual(ByteMapSizeText(2048), ByteMapSizeText(5 * 1024 * 1024));
end;

procedure TTestDevTools.TestDetectFormat;
begin
  Assert.AreEqual('json', DetectStructFormat('a.json', ''));
  Assert.AreEqual('xml', DetectStructFormat('a.csproj', ''));
  Assert.AreEqual('yaml', DetectStructFormat('a.YML', ''));
  Assert.AreEqual('json', DetectStructFormat('a.txt', '  {"a":1}'));
  Assert.AreEqual('xml', DetectStructFormat('', '<a/>'));
  Assert.AreEqual('yaml', DetectStructFormat('', 'name: x'));
  Assert.AreEqual('', DetectStructFormat('', ''));
end;

procedure TTestDevTools.TestJsonValidAndInvalid;
begin
  Assert.IsTrue(CheckStructure('{"a":[1,-2.5e3,true,false,null,"x\n\u00e9"],"b":{}}', 'json').Ok);
  Assert.IsTrue(CheckStructure('  [ ]  ', 'json').Ok);
  Assert.IsFalse(CheckStructure('{"a":1,}', 'json').Ok);
  Assert.IsFalse(CheckStructure('{a:1}', 'json').Ok);
  Assert.IsFalse(CheckStructure('[1 2]', 'json').Ok);
  Assert.IsFalse(CheckStructure('{"a":"x', 'json').Ok);
  Assert.IsFalse(CheckStructure('01', 'json').Ok);
  Assert.IsFalse(CheckStructure('{} {}', 'json').Ok);
  Assert.IsFalse(CheckStructure('', 'json').Ok);
  Assert.IsFalse(CheckStructure('"\q"', 'json').Ok);
end;

procedure TTestDevTools.TestJsonErrorPosition;
var
  R: TStructResult;
begin
  R := CheckStructure('{' + #10 + '  "a": 1,' + #10 + '  "b" 2' + #10 + '}', 'json');
  Assert.IsFalse(R.Ok);
  Assert.IsTrue(R.Line = 3);
  Assert.IsTrue(R.Col = 7);
end;

procedure TTestDevTools.TestXmlValidAndInvalid;
begin
  Assert.IsTrue(CheckStructure('<?xml version="1.0"?><!DOCTYPE a [<!ENTITY e "x">]><!-- c --><a x="1" y=''2''><b/><![CDATA[<>&]]>t &amp; &#65; &#x41;</a>', 'xml').Ok);
  Assert.IsFalse(CheckStructure('<a><b></a></b>', 'xml').Ok);
  Assert.IsFalse(CheckStructure('<a>', 'xml').Ok);
  Assert.IsFalse(CheckStructure('<a/><b/>', 'xml').Ok);
  Assert.IsFalse(CheckStructure('<a x=1/>', 'xml').Ok);
  Assert.IsFalse(CheckStructure('<a>&bad</a>', 'xml').Ok);
  Assert.IsFalse(CheckStructure('text', 'xml').Ok);
  Assert.IsFalse(CheckStructure('', 'xml').Ok);
  Assert.IsFalse(CheckStructure('<a><!-- x </a>', 'xml').Ok);
end;

procedure TTestDevTools.TestXmlErrorPosition;
var
  R: TStructResult;
begin
  R := CheckStructure('<a>' + #10 + '  <b></c>' + #10 + '</a>', 'xml');
  Assert.IsFalse(R.Ok);
  Assert.IsTrue(R.Line = 2);
  Assert.IsTrue(R.Msg.Contains('</c>'));
end;

procedure TTestDevTools.TestYamlBasicChecks;
begin
  Assert.IsTrue(CheckStructure('a: 1' + #10 + 'b:' + #10 + '  - x' + #10 + '  - "q: #"' + #10 + 'c: [1,' + #10 + '  2]', 'yaml').Ok);
  Assert.IsTrue(CheckStructure('# only a comment', 'yaml').Ok);
  Assert.IsFalse(CheckStructure('a:' + #10 + #9 + 'b: 1', 'yaml').Ok);
  Assert.IsFalse(CheckStructure('a: "open', 'yaml').Ok);
  Assert.IsFalse(CheckStructure('a: [1, 2', 'yaml').Ok);
  Assert.IsFalse(CheckStructure('a: 1]', 'yaml').Ok);
end;

procedure TTestDevTools.TestStructReport;
var
  S: string;
begin
  S := StructReport(CheckStructure('{"a":1}', 'json'), 'x.json', DefaultStructLabels);
  Assert.IsTrue(S.Contains('x.json') and S.Contains('JSON') and S.Contains('No syntax errors'));
  S := StructReport(CheckStructure('{"a":}', 'json'), 'x.json', DefaultStructLabels);
  Assert.IsTrue(S.Contains('line 1'), S);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDevTools);

end.






unit uJwt;

{ Pure helpers of the JWT inspector: finds a token in a text, decodes its header and
  payload and builds the readable report. The signature is never checked: that needs
  the secret or the public key of the issuer. No host calls, so it is covered by tests. }

interface

uses
  System.SysUtils;

type
  TJwtInfo = record
    HeaderJson, PayloadJson: string;
    Algorithm, TokenType: string;
    SignatureBytes: Integer;
    HasIssued, HasNotBefore, HasExpires: Boolean;
    /// <summary>The claims iat, nbf and exp in UTC.</summary>
    Issued, NotBefore, Expires: TDateTime;
  end;

  /// <summary>The words of the report; the plugin fills them from its language pack.
  /// ExpiredText, ValidText and NotYetText take the duration (%s).</summary>
  TJwtLabels = record
    Algorithm, TokenType, IssuedAt, NotBefore, ExpiresAt, Signature, NotVerified,
    Header, Payload, ExpiredText, ValidText, NotYetText, UnsignedWarning, None: string;
  end;

function DefaultJwtLabels: TJwtLabels;

/// <summary>The first thing in AText that looks like a JWT (base64url parts, the header
/// and the payload decoding to JSON objects); '' when there is none.</summary>
function FindJwt(const AText: string): string;

/// <summary>Decodes base64url (padding optional; "+" and "/" are accepted too).</summary>
function Base64UrlDecode(const AText: string; out ABytes: TBytes): Boolean;

/// <summary>Reads the header and the payload of AToken. False with AError when it is not
/// a JWT; the signature is not checked.</summary>
function DecodeJwt(const AToken: string; out AInfo: TJwtInfo; out AError: string): Boolean;

/// <summary>"45 s", "5 min", "2 h 5 min", "3 d 4 h".</summary>
function JwtDurationText(ASeconds: Int64): string;

/// <summary>The text shown to the user; ANowUtc decides whether the token has expired.</summary>
function JwtReport(const AInfo: TJwtInfo; ANowUtc: TDateTime; const ALabels: TJwtLabels): string;

implementation

uses
  System.JSON, System.DateUtils, System.RegularExpressions;

const
  cJwtPattern = 'eyJ[A-Za-z0-9_\-]{4,}\.[A-Za-z0-9_\-]{4,}(?:\.[A-Za-z0-9_\-]*)?';
  // 9999-12-31: later values do not fit a TDateTime.
  cMaxUnix = 253402300799;

function DefaultJwtLabels: TJwtLabels;
begin
  Result.Algorithm := 'Algorithm';
  Result.TokenType := 'Type';
  Result.IssuedAt := 'Issued at';
  Result.NotBefore := 'Not before';
  Result.ExpiresAt := 'Expires at';
  Result.Signature := 'Signature';
  Result.NotVerified := 'not verified';
  Result.Header := 'Header';
  Result.Payload := 'Payload';
  Result.ExpiredText := 'expired %s ago';
  Result.ValidText := 'valid for %s';
  Result.NotYetText := 'not valid yet, starts in %s';
  Result.UnsignedWarning := 'Warning: the token is not signed (alg none).';
  Result.None := '(none)';
end;

function Base64UrlDecode(const AText: string; out ABytes: TBytes): Boolean;
var
  C: Char;
  V, Acc, Bits, N, Digits: Integer;
begin
  Result := False;
  ABytes := nil;
  SetLength(ABytes, Length(AText) * 3 div 4 + 3);
  N := 0;
  Acc := 0;
  Bits := 0;
  Digits := 0;
  for C in AText do
  begin
    case C of
      'A'..'Z': V := Ord(C) - Ord('A');
      'a'..'z': V := Ord(C) - Ord('a') + 26;
      '0'..'9': V := Ord(C) - Ord('0') + 52;
      '-', '+': V := 62;
      '_', '/': V := 63;
      '=': Break;
    else
      ABytes := nil;
      Exit;
    end;
    Inc(Digits);
    Acc := (Acc shl 6) or V;
    Inc(Bits, 6);
    if Bits >= 8 then
    begin
      Dec(Bits, 8);
      ABytes[N] := Byte((Acc shr Bits) and $FF);
      Inc(N);
      Acc := Acc and ((1 shl Bits) - 1);
    end;
  end;
  // One digit alone carries no whole byte: the text was cut off.
  if Digits mod 4 = 1 then
  begin
    ABytes := nil;
    Exit;
  end;
  SetLength(ABytes, N);
  Result := True;
end;

{ Decodes one part into a JSON object; the caller frees it. }
function DecodeObject(const APart: string; out AObject: TJSONObject): Boolean;
var
  Bytes: TBytes;
  Value: TJSONValue;
begin
  AObject := nil;
  Result := False;
  if not Base64UrlDecode(APart, Bytes) or (Length(Bytes) = 0) then
    Exit;
  Value := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(Bytes));
  if Value is TJSONObject then
  begin
    AObject := TJSONObject(Value);
    Result := True;
  end
  else
    Value.Free;
end;

function ClaimTime(AObject: TJSONObject; const AName: string; out ATime: TDateTime): Boolean;
var
  V: TJSONValue;
  Seconds: Double;
begin
  Result := False;
  ATime := 0;
  V := AObject.GetValue(AName);
  if not (V is TJSONNumber) then
    Exit;
  Seconds := TJSONNumber(V).AsDouble;
  if (Seconds < 0) or (Seconds > cMaxUnix) then
    Exit;
  ATime := UnixToDateTime(Trunc(Seconds), True);
  Result := True;
end;

function TextClaim(AObject: TJSONObject; const AName: string): string;
var
  V: TJSONValue;
begin
  Result := '';
  V := AObject.GetValue(AName);
  if V is TJSONString then
    Result := TJSONString(V).Value;
end;

function DecodeJwt(const AToken: string; out AInfo: TJwtInfo; out AError: string): Boolean;
var
  Parts: TArray<string>;
  Header, Payload: TJSONObject;
  Signature: TBytes;
begin
  AInfo := Default(TJwtInfo);
  AError := '';
  Result := False;
  Parts := Trim(AToken).Split(['.']);
  if (Length(Parts) < 2) or (Length(Parts) > 3) then
  begin
    AError := 'A JWT has three parts separated by dots';
    Exit;
  end;
  Header := nil;
  Payload := nil;
  try
    if not DecodeObject(Parts[0], Header) then
    begin
      AError := 'The header is not base64url-encoded JSON';
      Exit;
    end;
    if not DecodeObject(Parts[1], Payload) then
    begin
      AError := 'The payload is not base64url-encoded JSON';
      Exit;
    end;
    AInfo.HeaderJson := Header.Format(2);
    AInfo.PayloadJson := Payload.Format(2);
    AInfo.Algorithm := TextClaim(Header, 'alg');
    AInfo.TokenType := TextClaim(Header, 'typ');
    if (Length(Parts) = 3) and Base64UrlDecode(Parts[2], Signature) then
      AInfo.SignatureBytes := Length(Signature);
    AInfo.HasIssued := ClaimTime(Payload, 'iat', AInfo.Issued);
    AInfo.HasNotBefore := ClaimTime(Payload, 'nbf', AInfo.NotBefore);
    AInfo.HasExpires := ClaimTime(Payload, 'exp', AInfo.Expires);
    Result := True;
  finally
    Header.Free;
    Payload.Free;
  end;
end;

function FindJwt(const AText: string): string;
var
  M: TMatch;
  Info: TJwtInfo;
  Err: string;
begin
  Result := '';
  M := TRegEx.Match(AText, cJwtPattern);
  while M.Success do
  begin
    if DecodeJwt(M.Value, Info, Err) then
      Exit(M.Value);
    M := M.NextMatch;
  end;
end;

function JwtDurationText(ASeconds: Int64): string;
begin
  if ASeconds < 0 then
    ASeconds := -ASeconds;
  if ASeconds < 60 then
    Result := Format('%d s', [ASeconds])
  else if ASeconds < 3600 then
    Result := Format('%d min', [ASeconds div 60])
  else if ASeconds < 86400 then
    Result := Format('%d h %d min', [ASeconds div 3600, (ASeconds mod 3600) div 60])
  else
    Result := Format('%d d %d h', [ASeconds div 86400, (ASeconds mod 86400) div 3600]);
end;

function UtcText(ATime: TDateTime): string;
begin
  Result := FormatDateTime('yyyy-mm-dd hh:nn:ss', ATime) + ' UTC';
end;

function JwtReport(const AInfo: TJwtInfo; ANowUtc: TDateTime; const ALabels: TJwtLabels): string;
var
  Lines: TArray<string>;

  procedure Add(const AName, AValue: string);
  begin
    Lines := Lines + [Format('%-12s %s', [AName + ':', AValue])];
  end;

begin
  Lines := nil;
  if AInfo.Algorithm <> '' then
    Add(ALabels.Algorithm, AInfo.Algorithm);
  if AInfo.TokenType <> '' then
    Add(ALabels.TokenType, AInfo.TokenType);
  if AInfo.HasIssued then
    Add(ALabels.IssuedAt, UtcText(AInfo.Issued));
  if AInfo.HasNotBefore then
  begin
    if AInfo.NotBefore > ANowUtc then
      Add(ALabels.NotBefore, UtcText(AInfo.NotBefore) + ' (' +
        Format(ALabels.NotYetText, [JwtDurationText(SecondsBetween(AInfo.NotBefore, ANowUtc))]) + ')')
    else
      Add(ALabels.NotBefore, UtcText(AInfo.NotBefore));
  end;
  if AInfo.HasExpires then
  begin
    if AInfo.Expires <= ANowUtc then
      Add(ALabels.ExpiresAt, UtcText(AInfo.Expires) + ' (' +
        Format(ALabels.ExpiredText, [JwtDurationText(SecondsBetween(AInfo.Expires, ANowUtc))]) + ')')
    else
      Add(ALabels.ExpiresAt, UtcText(AInfo.Expires) + ' (' +
        Format(ALabels.ValidText, [JwtDurationText(SecondsBetween(AInfo.Expires, ANowUtc))]) + ')');
  end;
  if AInfo.SignatureBytes > 0 then
    Add(ALabels.Signature, Format('%d B, %s', [AInfo.SignatureBytes, ALabels.NotVerified]))
  else
    Add(ALabels.Signature, ALabels.None);

  Result := string.Join(#13#10, Lines);
  if SameText(AInfo.Algorithm, 'none') then
    Result := Result + #13#10 + #13#10 + ALabels.UnsignedWarning;
  Result := Result + #13#10 + #13#10 + ALabels.Header + #13#10 +
    StringReplace(AInfo.HeaderJson, #10, #13#10, [rfReplaceAll]) + #13#10 + #13#10 +
    ALabels.Payload + #13#10 +
    StringReplace(AInfo.PayloadJson, #10, #13#10, [rfReplaceAll]) + #13#10;
end;

end.

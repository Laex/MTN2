unit uPeReport;

interface

uses System.Classes, System.SysUtils;

function PeReport(Stream: TStream; const Cancel: TFunc<Boolean> = nil): string;

implementation



type
  TSection = record
    RVA, Size, Offset: Int64;
  end;

function PeReport(Stream: TStream; const Cancel: TFunc<Boolean>): string;
var
  Sections: TArray<TSection>;
  OutText: TStringBuilder;
  Limit, PE, Opt, OptEnd, Directories, DirCount, Headers, Pos, Addr, Bytes: Int64;
  I, Count, Width, Budget: Integer;

  procedure Require(Valid: Boolean);
  begin
    if not Valid then raise EReadError.Create('Invalid or truncated PE image');
  end;

  procedure RangeAt(P, N: Int64);
  begin
    Require((P >= 0) and (P <= Limit) and (N >= 0) and (N <= Limit - P));
  end;

  function Num(P: Int64; N: Integer = 4): Int64;
  var
    V: Cardinal;
  begin
    RangeAt(P, N);
    V := 0;
    Stream.Position := P;
    Stream.ReadBuffer(V, N);
    Result := V;
  end;

  function Map(R, N: Int64): Int64;
  var
    S: TSection;
  begin
    if (R < Headers) and (R + N <= Headers) then
      Result := R
    else
    begin
      Result := -1;
      for S in Sections do
        if (R >= S.RVA) and (R - S.RVA + N <= S.Size) then
        begin
          Result := S.Offset + R - S.RVA;
          Break;
        end;
    end;
    RangeAt(Result, N);
  end;

  function NameAt(P: Int64; MaxLen: Integer = 256): string;
  var
    J, B: Integer;
  begin
    Result := '';
    for J := 0 to MaxLen - 1 do
    begin
      B := Num(P + J, 1);
      if B = 0 then Break;
      if (B < 32) or (B > 126) then B := 63;
      Result := Result + Char(B);
    end;
  end;

  procedure Tick;
  begin
    if Assigned(Cancel) and Cancel() then raise EAbort.Create('Cancelled');
    Dec(Budget);
    if Budget < 0 then raise EReadError.Create('PE report limit exceeded');
  end;

  function Directory(Index: Integer): Boolean;
  begin
    if Index >= DirCount then Exit(False);
    Addr := Num(Directories + Index * 8);
    Bytes := Num(Directories + Index * 8 + 4);
    Result := (Addr <> 0) and (Bytes <> 0);
  end;

  procedure Imports;
  var
    D, P, Thunk, V, Flags: Int64;
  begin
    OutText.AppendLine('Imports');
    if not Directory(1) then Exit;
    D := 0;
    while D + 20 <= Bytes do
    begin
      Tick;
      P := Map(Addr + D, 20);
      V := Num(P + 12);
      if V = 0 then Break;
      OutText.AppendLine('  ' + NameAt(Map(V, 1)));
      Thunk := Num(P);
      if Thunk = 0 then Thunk := Num(P + 16);
      while Thunk <> 0 do
      begin
        Tick;
        P := Map(Thunk, Width);
        V := Num(P);
        Flags := Num(P + Width - 4);
        if (V = 0) and (Flags = 0) then Break;
        if Flags >= Int64($80000000) then
          OutText.AppendLine('    #' + IntToStr(V and $FFFF))
        else
          OutText.AppendLine('    ' + NameAt(Map(V, 3) + 2));
        Inc(Thunk, Width);
      end;
      Inc(D, 20);
    end;
  end;

  procedure ReadExports;
  var
    P, Names, Ordinals, J, N, Base, Functions, Total, Ordinal: Int64;
  begin
    OutText.AppendLine('Exports');
    if not Directory(0) then Exit;
    Require(Bytes >= 40);
    P := Map(Addr, 40);
    Base := Num(P + 16);
    Total := Num(P + 20);
    N := Num(P + 24);
    Functions := Num(P + 28);
    Names := Num(P + 32);
    Ordinals := Num(P + 36);
    OutText.AppendLine('  Entries: ' + IntToStr(Total));
    for J := 0 to N - 1 do
    begin
      Tick;
      Ordinal := Num(Map(Ordinals + 2 * J, 2), 2);
      Require(Ordinal < Total);
      OutText.AppendLine('  #' + IntToStr(Base + Ordinal) + '  ' +
        NameAt(Map(Num(Map(Names + 4 * J, 4)), 1)) + '  RVA ' +
        IntToHex(Num(Map(Functions + 4 * Ordinal, 4)), 8));
    end;
    if N = 0 then
      for J := 0 to Total - 1 do
      begin
        Tick;
        OutText.AppendLine('  #' + IntToStr(Base + J) + '  RVA ' +
          IntToHex(Num(Map(Functions + 4 * J, 4)), 8));
      end;
  end;

  function ResourceAt(Offset, N: Int64): Int64;
  begin
    Require(Offset + N <= Bytes);
    Result := Map(Addr + Offset, N);
  end;

  procedure Resources(Offset: Int64; Depth: Integer; const Prefix: string);
  var
    P, Id, Child, J, N, K, L, C: Int64;
    LabelText: string;
  begin
    Require(Depth < 4);
    P := ResourceAt(Offset, 16);
    N := Num(P + 12, 2) + Num(P + 14, 2);
    for J := 0 to N - 1 do
    begin
      Tick;
      P := ResourceAt(Offset + 16 + J * 8, 8);
      Id := Num(P);
      Child := Num(P + 4);
      if Id > $7FFFFFFF then
      begin
        Id := Id and $7FFFFFFF;
        L := Num(ResourceAt(Id, 2), 2);
        if L > 128 then L := 128;
        LabelText := '';
        for K := 1 to L do
        begin
          C := Num(ResourceAt(Id + K * 2, 2), 2);
          if C >= 32 then LabelText := LabelText + Char(C);
        end;
      end
      else LabelText := '#' + IntToStr(Id);
      if Child > $7FFFFFFF then
        Resources(Child and $7FFFFFFF, Depth + 1, Prefix + LabelText + '/')
      else
      begin
        P := ResourceAt(Child, 16);
        OutText.AppendLine('  ' + Prefix + LabelText + '  ' + IntToStr(Num(P + 4)) + ' bytes');
      end;
    end;
  end;

begin
  Limit := Stream.Size;
  Budget := 32768;
  Require(Num(0, 2) = $5A4D);
  PE := Num($3C);
  Require((PE >= 64) and (Num(PE) = $4550));
  Count := Num(PE + 6, 2);
  Require((Count > 0) and (Count <= 96));
  Opt := PE + 24;
  OptEnd := Opt + Num(PE + 20, 2);
  RangeAt(OptEnd, Count * 40);
  case Num(Opt, 2) of
    $10B: Width := 4;
    $20B: Width := 8;
  else
    raise EReadError.Create('Unknown PE format');
  end;
  Directories := Opt + 80 + Width * 4;
  Require(Directories <= OptEnd);
  DirCount := Num(Directories - 4);
  Require(DirCount <= (OptEnd - Directories) div 8);
  Headers := Num(Opt + 60);
  RangeAt(0, Headers);
  OutText := TStringBuilder.Create;
  try
    if Width = 4 then OutText.AppendLine('PE32') else OutText.AppendLine('PE32+');
    OutText.AppendLine('Machine: ' + IntToHex(Num(PE + 4, 2), 4));
    OutText.AppendLine('Subsystem: ' + IntToStr(Num(Opt + 68, 2)));
    OutText.AppendLine('Entry point RVA: ' + IntToHex(Num(Opt + 16), 8));
    if Directory(4) then
    begin
      RangeAt(Addr, Bytes);
      Require((Bytes >= 8) and (Num(Addr) >= 8) and (Num(Addr) <= Bytes));
      OutText.AppendLine('Certificate table present. Signature and trust not verified.');
    end
    else OutText.AppendLine('No embedded certificate table.');
    OutText.AppendLine('Sections    RVA       File offset    Bytes');
    SetLength(Sections, Count);
    for I := 0 to Count - 1 do
    begin
      Pos := OptEnd + I * 40;
      Sections[I].RVA := Num(Pos + 12);
      Sections[I].Size := Num(Pos + 16);
      Sections[I].Offset := Num(Pos + 20);
      RangeAt(Sections[I].Offset, Sections[I].Size);
      OutText.AppendLine(NameAt(Pos, 8) + '  ' + IntToHex(Sections[I].RVA, 8) +
        '  ' + IntToHex(Sections[I].Offset, 8) + '  ' + IntToStr(Sections[I].Size));
    end;
    Imports;
    ReadExports;
    OutText.AppendLine('Resources');
    if Directory(2) then Resources(0, 0, '');
    Result := OutText.ToString;
  finally
    OutText.Free;
  end;
end;

end.

unit uDescriptIon;

{ File descriptions in a Descript.ion file, the format FAR and Total Commander
  share: one line per file, "name description"; a name with spaces is quoted.
  A file is read as UTF-8 when it is valid UTF-8, else in the system ANSI code
  page, and written back the same way; a new file is UTF-8 with a BOM. }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.Generics.Defaults;

const
  cDescriptionFiles = 'descript.ion, files.bbs';
  cFolderMasks = 'file_id.diz, read.me, readme.txt, readme.md, read*.*';

function DescriptionList(const AText: string; AAllowMasks: Boolean): string;
function FolderDescriptionPath(const ADir, AMasks: string): string;
/// <summary>First existing name, or the first configured name for creation.</summary>
function DescriptionsFilePath(const ADir: string; const ANames: string = cDescriptionFiles): string;
function ParseDescriptionLine(const ALine: string; out AName, ADescription: string): Boolean;
function FormatDescriptionLine(const AName, ADescription: string): string;
/// <summary>Descriptions of the files in ADir by name, case-insensitive; empty
/// when the folder has no matching file. The caller frees the result.</summary>
function LoadDescriptions(const ADir: string;
  const ANames: string = cDescriptionFiles): TDictionary<string, string>;
function LoadDescriptionFile(const APath: string): TDictionary<string, string>;
/// <summary>Sets the description of AName in the first matching file; '' removes it,
/// and the file itself when nothing is left. False when it cannot be written.</summary>
function StoreDescription(const ADir, AName, ADescription: string;
  const ANames: string = cDescriptionFiles): Boolean;

implementation

uses
  System.IOUtils, System.Math, uVfsTypes, uVfsUtils;

function DescriptionList(const AText: string; AAllowMasks: Boolean): string;
var
  Part, Name: string;
  Ch: Char;
  Valid: Boolean;
begin
  Result := '';
  for Part in AText.Split([',', ';']) do
  begin
    Name := Trim(Part);
    if (Name = '') or Name.EndsWith('.') then
      Continue;
    Valid := True;
    for Ch in Name do
      if (Ord(Ch) < 32) or CharInSet(Ch, ['/', '\', ':', '"', '<', '>', '|']) or
         (not AAllowMasks and CharInSet(Ch, ['*', '?'])) then
      begin
        Valid := False;
        Break;
      end;
    if Valid then
    begin
      if Result <> '' then
        Result := Result + ', ';
      Result := Result + Name;
    end;
  end;
  if Result = '' then
    if AAllowMasks then
      Result := cFolderMasks
    else
      Result := cDescriptionFiles;
end;

function FindDescription(const ADir, AList: string; AFolder: Boolean): string;
var
  SR: TSearchRec;
  Names: TArray<string>;
  I, Best: Integer;
  Match: string;
begin
  Result := '';
  if ADir = '' then
    Exit;
  Names := DescriptionList(AList, AFolder).Split([',']);
  for I := 0 to High(Names) do
    Names[I] := Trim(Names[I]);
  Best := Length(Names);
  Match := '';
  if not AFolder then
    Result := SafeCombinePath(ADir, Names[0]);
  {$IFDEF MSWINDOWS}
  // Literal names can be looked up without scanning a large folder.
  for I := 0 to High(Names) do
  begin
    if Names[I].Contains('*') or Names[I].Contains('?') then
      Break;
    if FindFirst(SafeCombinePath(ADir, Names[I]), faAnyFile, SR) = 0 then
    try
      if (SR.Attr and faDirectory) = 0 then
        Exit(SafeCombinePath(ADir, SR.Name));
    finally
      FindClose(SR);
    end;
    if I = High(Names) then
      Exit;
  end;
  {$ENDIF}
  // Enumerate once. The configured order takes precedence over directory order.
  if FindFirst(SafeCombinePath(ADir, '*'), faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Attr and faDirectory) <> 0 then
        Continue;
      for I := 0 to Min(Best, High(Names)) do
        if SameText(SR.Name, Names[I]) or
           (AFolder and (Names[I].Contains('*') or Names[I].Contains('?')) and
            TVfsUtils.MatchesMask(LowerCase(SR.Name), LowerCase(Names[I]))) then
        begin
          if (I < Best) or (CompareStr(SR.Name, Match) < 0) then
          begin
            Match := SR.Name;
            Best := I;
          end;
          Break;
        end;
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  if Match <> '' then
    Result := SafeCombinePath(ADir, Match);
end;

function DescriptionsFilePath(const ADir, ANames: string): string;
begin
  Result := FindDescription(ADir, ANames, False);
end;

function FolderDescriptionPath(const ADir, AMasks: string): string;
begin
  Result := FindDescription(ADir, AMasks, True);
end;

function ParseDescriptionLine(const ALine: string; out AName, ADescription: string): Boolean;
var
  Line: string;
  P: Integer;
begin
  AName := '';
  ADescription := '';
  Line := Trim(ALine);
  Result := Line <> '';
  if not Result then
    Exit;
  if Line[1] = '"' then
  begin
    P := Pos('"', Line, 2);
    if P = 0 then
      Exit(False);
    AName := Copy(Line, 2, P - 2);
    ADescription := Trim(Copy(Line, P + 1, MaxInt));
  end
  else
  begin
    P := Pos(' ', Line);
    if P = 0 then
      AName := Line
    else
    begin
      AName := Copy(Line, 1, P - 1);
      ADescription := Trim(Copy(Line, P + 1, MaxInt));
    end;
  end;
  Result := AName <> '';
end;

function FormatDescriptionLine(const AName, ADescription: string): string;
begin
  if (Pos(' ', AName) > 0) or (Pos('"', AName) > 0) then
    Result := '"' + AName + '" ' + ADescription
  else
    Result := AName + ' ' + ADescription;
end;

function IsValidUtf8(const ABytes: TBytes): Boolean;
var
  I, Extra: Integer;
  B: Byte;
begin
  I := 0;
  while I < Length(ABytes) do
  begin
    B := ABytes[I];
    if B < $80 then
      Extra := 0
    else if (B and $E0) = $C0 then
      Extra := 1
    else if (B and $F0) = $E0 then
      Extra := 2
    else if (B and $F8) = $F0 then
      Extra := 3
    else
      Exit(False);
    while Extra > 0 do
    begin
      Inc(I);
      if (I >= Length(ABytes)) or ((ABytes[I] and $C0) <> $80) then
        Exit(False);
      Dec(Extra);
    end;
    Inc(I);
  end;
  Result := True;
end;

function ReadLines(const APath: string; out AEncoding: TEncoding;
  out AHasBom: Boolean): TArray<string>;
var
  Bytes: TBytes;
  Text: string;
  Offset: Integer;
begin
  AEncoding := TEncoding.UTF8;
  AHasBom := False;
  Result := nil;
  if not TFile.Exists(APath) then
    Exit;
  Bytes := TFile.ReadAllBytes(APath);
  Offset := TEncoding.GetBufferEncoding(Bytes, AEncoding, TEncoding.Default);
  AHasBom := Offset > 0;
  if Offset = 0 then
  begin
    // No BOM: UTF-8 when the bytes are valid UTF-8, else the ANSI code page.
    if IsValidUtf8(Bytes) then
      AEncoding := TEncoding.UTF8
    else
      AEncoding := TEncoding.ANSI;
  end;
  Text := AEncoding.GetString(Bytes, Offset, Length(Bytes) - Offset);
  Text := StringReplace(Text, #13#10, #10, [rfReplaceAll]);
  Result := Text.Split([#10]);
end;

function LoadDescriptions(const ADir: string;
  const ANames: string): TDictionary<string, string>;
begin
  Result := LoadDescriptionFile(DescriptionsFilePath(ADir, ANames));
end;

function LoadDescriptionFile(const APath: string): TDictionary<string, string>;
var
  Enc: TEncoding;
  HasBom: Boolean;
  Line, Name, Desc: string;
begin
  Result := TDictionary<string, string>.Create(TIStringComparer.Ordinal);
  try
    for Line in ReadLines(APath, Enc, HasBom) do
      if ParseDescriptionLine(Line, Name, Desc) and (Desc <> '') then
        Result.AddOrSetValue(Name, Desc);
  except
    // An unreadable file has no descriptions.
    Result.Clear;
  end;
end;

function StoreDescription(const ADir, AName, ADescription: string;
  const ANames: string): Boolean;
var
  Path: string;
  Enc: TEncoding;
  Lines: TArray<string>;
  Kept: TList<string>;
  Line, Name, Desc, Text: string;
  Replaced, HasBom: Boolean;
  Bytes: TBytes;
begin
  Path := DescriptionsFilePath(ADir, ANames);
  Kept := TList<string>.Create;
  try
    try
      Lines := ReadLines(Path, Enc, HasBom);
      Replaced := False;
      for Line in Lines do
      begin
        if Line = '' then
          Continue;
        if ParseDescriptionLine(Line, Name, Desc) and SameText(Name, AName) then
        begin
          if (ADescription <> '') and not Replaced then
            Kept.Add(FormatDescriptionLine(AName, ADescription));
          Replaced := True;
        end
        else
          Kept.Add(Line);
      end;
      if (ADescription <> '') and not Replaced then
        Kept.Add(FormatDescriptionLine(AName, ADescription));
      if Kept.Count = 0 then
      begin
        if TFile.Exists(Path) then
          TFile.Delete(Path);
        Exit(True);
      end;
      Text := string.Join(#13#10, Kept.ToArray) + #13#10;
      if not TFile.Exists(Path) then
      begin
        Enc := TEncoding.UTF8;
        HasBom := True;
      end;
      Bytes := Enc.GetBytes(Text);
      if HasBom then
        Bytes := Enc.GetPreamble + Bytes;
      RewriteFileSafely(Path, Bytes);
      Result := True;
    except
      Result := False;
    end;
  finally
    Kept.Free;
  end;
end;

end.

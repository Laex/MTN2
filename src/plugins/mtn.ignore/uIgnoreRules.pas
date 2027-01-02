unit uIgnoreRules;

interface

uses
  uVfsTypes, uSyncIgnore;

type
  TIgnoreOptions = record
    Names: string;
    Parents, Files, Folders, Hide: Boolean;
    DimPercent: Integer;
  end;

function LocalRuleFiles(const ADir, ANames: string; const ACancel: IJobCancelToken): TArray<string>;
function EditIgnoreRule(const APath, AName: string; AIsDir, AIgnore: Boolean): Boolean;
function ExplainIgnore(const ADir, AName: string; AIsDir: Boolean;
  const AOptions: TIgnoreOptions; const ACancel: IJobCancelToken;
  out AMatch: TIgnoreMatch): Boolean;
function ParseDimPercent(const AValue: string): Integer;
function IgnoreMarks(const ADir: string; const AOptions: TIgnoreOptions;
  const ACancel: IJobCancelToken; var AStamp, AJson: string): Boolean;

implementation

uses
  {$IFDEF MSWINDOWS}Winapi.Windows,{$ENDIF}
  System.SysUtils, System.DateUtils, System.IOUtils, System.JSON, System.Classes,
  System.Generics.Collections, uPlatformProcess;

function ParseDimPercent(const AValue: string): Integer;
begin
  Result := StrToIntDef(Trim(AValue), 40);
  if Result < 0 then
    Result := 0
  else if Result > 100 then
    Result := 100;
end;

function LocalFolder(const ADir: string): Boolean;
begin
  Result := ADir <> '';
  {$IFDEF MSWINDOWS}
  Result := Result and not ADir.StartsWith('\\') and
    (GetDriveType(PChar(IncludeTrailingPathDelimiter(ExtractFileDrive(ADir)))) = DRIVE_FIXED);
  {$ENDIF}
end;

function FileStamp(const APath: string): string;
var
  Info: TSearchRec;
begin
  Result := '';
  if FindFirst(APath, faAnyFile, Info) = 0 then
  try
    Result := APath + #0 + IntToStr(Info.Size) + ':' +
      IntToStr(Round(Info.TimeStamp * MSecsPerDay)) + #0;
  finally
    FindClose(Info);
  end;
end;

function RuleNames(const AText: string): TArray<string>;
var
  Part, Name: string;
begin
  Result := nil;
  for Part in AText.Split([';']) do
  begin
    Name := Trim(Part);
    if (Name <> '') and (Name <> '.') and (Name <> '..') and
       (Name.IndexOfAny(['/', '\', ':', #0]) < 0) then
      Result := Result + [Name];
  end;
end;

function MatchesRuleName(const AMask, AName: string): Boolean;
begin
  if AMask.IndexOfAny(['*', '?']) < 0 then
    Exit(SameText(AMask, AName));
  Result := SyncGlobMatch(AMask, AName);
end;

function RulePaths(const ADir: string; const ANames: TArray<string>;
  const ACancel: IJobCancelToken): TArray<string>;
var
  Mask, Name, Prefix: string;
  Matches, Seen: TStringList;
  Info: TSearchRec;
begin
  Result := nil;
  Prefix := IncludeTrailingPathDelimiter(ADir);
  Matches := TStringList.Create;
  Seen := TStringList.Create;
  try
    Seen.Sorted := True;
    Matches.Sorted := True;
    {$IFDEF POSIX}
    Seen.CaseSensitive := True;
    Matches.CaseSensitive := True;
    {$ENDIF}
    // Keep the configured order. Sort each expansion so negations are stable.
    for Mask in ANames do
    begin
      Matches.Clear;
      if FindFirst(Prefix + Mask, faAnyFile, Info) = 0 then
      try
        repeat
          if ACancel.IsCancellationRequested then
            Exit;
          if (Info.Attr and (faDirectory or faSymLink) = 0) and
             MatchesRuleName(Mask, Info.Name) and (Seen.IndexOf(Info.Name) < 0) then
            Matches.Add(Info.Name);
        until FindNext(Info) <> 0;
      finally
        FindClose(Info);
      end;
      for Name in Matches do
      begin
        Seen.Add(Name);
        Result := Result + [Prefix + Name];
      end;
    end;
  finally
    Seen.Free;
    Matches.Free;
  end;
end;

function LocalRuleFiles(const ADir, ANames: string; const ACancel: IJobCancelToken): TArray<string>;
begin
  Result := nil;
  if LocalFolder(ADir) then
    Result := RulePaths(ADir, RuleNames(ANames), ACancel);
end;

function LiteralRule(const AName: string; AIsDir: Boolean): string;
var
  C: Char;
begin
  Result := '/';
  for C in AName do
  begin
    if CharInSet(C, ['\', '*', '?', '[', ']']) then
      Result := Result + '\';
    Result := Result + C;
  end;
  if AIsDir then
    Result := Result + '/';
end;

function EditIgnoreRule(const APath, AName: string; AIsDir, AIgnore: Boolean): Boolean;
const
  Switch: array[Boolean] of string = ('/XF ', '/XD ');
var
  Stream: TFileStream;
  Bytes, Updated: TBytes;
  Encoding: TEncoding;
  S, Rule, Eol, Line, Output: string;
  Job, Found, SingleToken: Boolean;
  I, Start, Last: Integer;
begin
  Result := False;
  if (AName = '') or (AName = '.') or (AName = '..') or
     (AName.IndexOfAny([#0, #10, #13, '/']) >= 0) or (TrimRight(AName) <> AName) or
     not TFile.Exists(APath, False) or ((FileGetAttr(APath, False) and faSymLink) <> 0) then
    Exit;
  Job := SameText(ExtractFileName(APath), 'exclude.rcj');
  // An unquoted Robocopy entry with spaces or tabs names multiple items.
  SingleToken := Job and (AName.IndexOfAny([' ', #9]) < 0);
  if Job then
  begin
    if AName.IndexOfAny(['"', '*', '?', '[', ']', '\', ':']) >= 0 then
      Exit;
    Rule := Switch[AIsDir] + '"' + AName + '"';
  end
  else
    Rule := LiteralRule(AName, AIsDir);

  Stream := TFileStream.Create(APath, fmOpenReadWrite or fmShareDenyWrite);
  try
    if Stream.Size > 1048576 then
      Exit;
    SetLength(Bytes, Stream.Size);
    if Length(Bytes) > 0 then
      Stream.ReadBuffer(Bytes[0], Length(Bytes));
    Encoding := TUTF8Encoding.Create;
    try
      S := Encoding.GetString(Bytes);
      Updated := Encoding.GetBytes(S);
      if (Pos(#0, S) > 0) or (Length(Updated) <> Length(Bytes)) or
         ((Length(Bytes) > 0) and not CompareMem(@Updated[0], @Bytes[0], Length(Bytes))) then
        Exit;
      Eol := sLineBreak;
      if Pos(#13#10, S) > 0 then
        Eol := #13#10
      else if Pos(#10, S) > 0 then
        Eol := #10;

      // Keep other lines byte-for-byte, including comments and mixed line endings.
      I := 1;
      if S.StartsWith(#$FEFF) then
        Inc(I);
      Last := 1;
      Found := False;
      Output := '';
      while I <= Length(S) do
      begin
        Start := I;
        while (I <= Length(S)) and not CharInSet(S[I], [#13, #10]) do
          Inc(I);
        Line := Copy(S, Start, I - Start);
        if (I <= Length(S)) and (S[I] = #13) then
          Inc(I);
        if (I <= Length(S)) and (S[I] = #10) then
          Inc(I);
        if (Line = Rule) or (not Job and (Line = '!' + Rule)) or
           (SingleToken and (Line = Switch[AIsDir] + AName)) then
        begin
          Found := True;
          Output := Output + Copy(S, Last, Start - Last);
          Last := I;
        end;
      end;
      Output := Output + Copy(S, Last, MaxInt);
      if Job and not AIgnore then
      begin
        // Robocopy has no negation. Never remove a shared mask.
        if not Found then
          Exit;
      end
      else
      begin
        if not AIgnore then
          Rule := '!' + Rule;
        if (Output <> '') and (Output <> #$FEFF) and
           not CharInSet(Output[Length(Output)], [#10, #13]) then
          Output := Output + Eol;
        Output := Output + Rule + Eol;
      end;
      if Output = S then
        Exit(True);
      Updated := Encoding.GetBytes(Output);
      if Length(Updated) > 1048576 then
        Exit;
      Stream.Position := 0;
      try
        if Length(Updated) > 0 then
          Stream.WriteBuffer(Updated[0], Length(Updated));
        Stream.Size := Length(Updated);
      except
        Stream.Position := 0;
        if Length(Bytes) > 0 then
          Stream.WriteBuffer(Bytes[0], Length(Bytes));
        Stream.Size := Length(Bytes);
        raise;
      end;
      Result := True;
    finally
      Encoding.Free;
    end;
  finally
    Stream.Free;
  end;
end;

function ReadFilter(const APaths: TArray<string>; const ARoot: string;
  AGit: Boolean): IIgnoreFilter;
var
  Sources: TArray<TIgnoreSource>;
  Source: TIgnoreSource;
  Path: string;
begin
  Sources := nil;
  for Path in APaths do
  begin
    if AGit and SameText(ExtractFileName(Path), '.gitignore') then
      Continue;
    Source.FileName := Path;
    Source.Folder := ExtractFileDir(Path);
    Source.Base := Copy(ExtractFilePath(Path), Length(ARoot) + 1, MaxInt).Replace('\', '/');
    Source.Robocopy := SameText(ExtractFileName(Path), 'exclude.rcj');
    try
      if not TFile.Exists(Path, False) or (TFile.GetSize(Path) > 1048576) then
        Continue;
      Source.Text := TFile.ReadAllText(Path, TEncoding.UTF8);
    except
      // An unreadable rule file must not discard other sources.
      Continue;
    end;
    Sources := Sources + [Source];
  end;
  Result := IgnoreFilterFromSources(Sources);
end;

function DiscoverRules(const ADir: string; const AOptions: TIgnoreOptions;
  const ACancel: IJobCancelToken; out Paths: TArray<string>;
  out Root, Prefix, Stamp: string; out UseGit: Boolean): Boolean;
var
  Dirs, Names: TArray<string>;
  Dir, Parent, Path, Name, S: string;
begin
  Result := False;
  Names := RuleNames(AOptions.Names);
  Dir := ADir;
  Dirs := nil;
  UseGit := False;
  Stamp := FileStamp(ADir);
  repeat
    if ACancel.IsCancellationRequested then
      Exit;
    Dirs := [Dir] + Dirs;
    Path := TPath.Combine(Dir, '.git');
    if TDirectory.Exists(Path) or TFile.Exists(Path) then
    begin
      for Name in Names do
        if MatchesRuleName(Name, '.gitignore') and AOptions.Parents then
          UseGit := True;
      Stamp := Stamp + FileStamp(Path) + FileStamp(TPath.Combine(Path, 'index')) +
        FileStamp(TPath.Combine(Path, 'info/exclude'));
      Break;
    end;
    Parent := ExtractFileDir(ExcludeTrailingPathDelimiter(Dir));
    if (Parent = '') or (Parent = Dir) then
      Break;
    Dir := Parent;
  until not AOptions.Parents;
  Paths := nil;
  for Dir in Dirs do
    for Path in RulePaths(Dir, Names, ACancel) do
    begin
      if ACancel.IsCancellationRequested then
        Exit;
      S := FileStamp(Path);
      if S <> '' then
      begin
        Paths := Paths + [Path];
        Stamp := Stamp + S;
      end;
    end;
  Root := IncludeTrailingPathDelimiter(Dirs[0]);
  Prefix := Copy(IncludeTrailingPathDelimiter(ADir), Length(Root) + 1, MaxInt).Replace('\', '/');
  Result := not ACancel.IsCancellationRequested;
end;

function IgnoredParent(const AFilter: IIgnoreFilter; const APrefix: string;
  out AMatch: TIgnoreMatch): Boolean;
var
  I: Integer;
begin
  for I := 1 to Length(APrefix) do
    if (APrefix[I] = '/') and AFilter.Explain(Copy(APrefix, 1, I - 1), True, AMatch) then
      Exit(True);
  Result := False;
end;

function ExplainIgnore(const ADir, AName: string; AIsDir: Boolean;
  const AOptions: TIgnoreOptions; const ACancel: IJobCancelToken;
  out AMatch: TIgnoreMatch): Boolean;
var
  Paths, Fields: TArray<string>;
  Root, Prefix, Stamp, Output: string;
  UseGit: Boolean;
  Code: Cardinal;
  Filter: IIgnoreFilter;
begin
  AMatch := Default(TIgnoreMatch);
  Result := False;
  if (AName = '') or not LocalFolder(ADir) or
     not DiscoverRules(ADir, AOptions, ACancel, Paths, Root, Prefix, Stamp, UseGit) then
    Exit;
  if UseGit then
  begin
    // Git reports paths relative to the work tree root and absolute global paths.
    UseGit := (PlatformRunCaptured('git',
      ['-C', Root, 'check-ignore', '--verbose', '--stdin', '-z'],
      Prefix + AName + #0, 3000, ACancel, Output, Code) = srOk) and (Code <= 1);
    if UseGit and (Code = 0) then
    begin
      Fields := Output.Split([#0]);
      if (Length(Fields) >= 4) and (Fields[0] <> '') and
         not Fields[2].StartsWith('!') and TryStrToInt(Fields[1], AMatch.Line) and
         (AMatch.Line > 0) then
      begin
        AMatch.FileName := TPath.Combine(Root, Fields[0].Replace('/', PathDelim));
        AMatch.Mask := Fields[2];
        Exit(True);
      end;
    end;
  end;
  if ACancel.IsCancellationRequested then
    Exit;
  Filter := ReadFilter(Paths, Root, UseGit);
  Result := IgnoredParent(Filter, Prefix, AMatch) or
    Filter.Explain(Prefix + AName, AIsDir, AMatch);
end;

function CheckGit(const ADir, AInput: string; const ACancel: IJobCancelToken;
  AHits: TDictionary<string, Boolean>): Boolean;
var
  Output, Name: string;
  Code: Cardinal;
begin
  Result := (PlatformRunCaptured('git', ['-C', ADir, 'check-ignore', '--stdin', '-z'],
    AInput, 3000, ACancel, Output, Code) = srOk) and (Code <= 1);
  if Result and (Code = 0) then
    for Name in Output.Split([#0]) do
      if Name <> '' then
        AHits.AddOrSetValue(Name, True);
end;

function IgnoreMarks(const ADir: string; const AOptions: TIgnoreOptions;
  const ACancel: IJobCancelToken; var AStamp, AJson: string): Boolean;
var
  Paths: TArray<string>;
  Root, Prefix, Name, Stamp, Json, Role: string;
  Info: TSearchRec;
  Filter: IIgnoreFilter;
  ParentMatch: TIgnoreMatch;
  Marks: TJSONObject;
  Entries, GitHits: TDictionary<string, Boolean>;
  IsDir, UseGit, AllIgnored: Boolean;
begin
  Result := False;
  if not LocalFolder(ADir) then
    Exit;
  if not DiscoverRules(ADir, AOptions, ACancel, Paths, Root, Prefix, Stamp, UseGit) then
    Exit;
  if AOptions.Hide then
    Role := 'hide'
  else
    Role := 'dim:' + IntToStr(AOptions.DimPercent);
  Stamp := ADir + #0 + Role + #0 + AOptions.Names + #0 + IntToStr(Ord(AOptions.Files)) +
    IntToStr(Ord(AOptions.Folders)) + IntToStr(Ord(AOptions.Parents)) + Stamp;
  if Stamp = AStamp then
    Exit;
  Entries := TDictionary<string, Boolean>.Create;
  GitHits := TDictionary<string, Boolean>.Create;
  Marks := TJSONObject.Create;
  try
    if (AOptions.Hide or (AOptions.DimPercent > 0)) and (AOptions.Files or AOptions.Folders) and
       (UseGit or (Length(Paths) > 0)) then
    begin
      if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile, Info) = 0 then
      try
        repeat
          if ACancel.IsCancellationRequested then
            Exit;
          IsDir := (Info.Attr and faDirectory) <> 0;
          if (Info.Name = '.') or (Info.Name = '..') or
             (IsDir and not AOptions.Folders) or (not IsDir and not AOptions.Files) then
            Continue;
          Entries.AddOrSetValue(Info.Name, IsDir);
        until FindNext(Info) <> 0;
      finally
        FindClose(Info);
      end;
      if UseGit and (Entries.Count > 0) then
        UseGit := CheckGit(ADir, string.Join(#0, Entries.Keys.ToArray) + #0, ACancel, GitHits);
      if ACancel.IsCancellationRequested then
        Exit;
      Filter := ReadFilter(Paths, Root, UseGit);
      AllIgnored := IgnoredParent(Filter, Prefix, ParentMatch);
      for Name in Entries.Keys do
      begin
        if ACancel.IsCancellationRequested then
          Exit;
        if AllIgnored or (UseGit and GitHits.ContainsKey(Name)) or
           Filter.Skip(Prefix + Name, Entries[Name], False) then
          Marks.AddPair(Name, Role);
      end;
    end;
    Json := Marks.ToJSON;
    Result := Json <> AJson;
    AJson := Json;
    AStamp := Stamp;
  finally
    Marks.Free;
    GitHits.Free;
    Entries.Free;
  end;
end;

end.

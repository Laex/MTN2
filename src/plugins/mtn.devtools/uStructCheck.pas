unit uStructCheck;

{ Syntax check of JSON, XML and YAML text. JSON and XML are checked in full (XML for
  well-formedness only, no DTD or schema); YAML gets a basic check: tabs in the
  indentation, unclosed quotes and unbalanced flow brackets. The first error is
  reported with its line and column. }

interface

type
  TStructResult = record
    Format: string;
    Ok: Boolean;
    Line, Col: Integer;
    Msg: string;
  end;

  TStructLabels = record
    FileName, FormatName, Valid, ErrorAt: string;
  end;

function DefaultStructLabels: TStructLabels;

/// <summary>'json', 'xml' or 'yaml' by the extension of AFileName, else by the first
/// characters of AText; '' when it cannot be told.</summary>
function DetectStructFormat(const AFileName, AText: string): string;

function CheckStructure(const AText, AFormat: string): TStructResult;

/// <summary>ErrorAt takes the line, the column and the message (%d, %d, %s).</summary>
function StructReport(const AResult: TStructResult; const AFileName: string;
  const ALabels: TStructLabels): string;

implementation

uses
  System.SysUtils, System.Classes, System.Character;

function DefaultStructLabels: TStructLabels;
begin
  Result.FileName := 'File';
  Result.FormatName := 'Format';
  Result.Valid := 'No syntax errors found.';
  Result.ErrorAt := 'Error at line %d, column %d: %s';
end;

function DetectStructFormat(const AFileName, AText: string): string;
var
  Ext, S: string;
begin
  Ext := LowerCase(ExtractFileExt(AFileName));
  if (Ext = '.json') or (Ext = '.jsonc') then
    Exit('json');
  if (Ext = '.xml') or (Ext = '.xsd') or (Ext = '.xslt') or (Ext = '.svg') or
     (Ext = '.html') or (Ext = '.xhtml') or (Ext = '.csproj') or (Ext = '.dproj') then
    Exit('xml');
  if (Ext = '.yaml') or (Ext = '.yml') then
    Exit('yaml');
  S := TrimLeft(Copy(AText, 1, 64));
  if S = '' then
    Exit('');
  if (S[1] = '{') or (S[1] = '[') then
    Result := 'json'
  else if S[1] = '<' then
    Result := 'xml'
  else if S.StartsWith('---') or (Pos(': ', S) > 0) then
    Result := 'yaml'
  else
    Result := '';
end;

procedure Fail(var R: TStructResult; ALine, ACol: Integer; const AMsg: string);
begin
  R.Ok := False;
  R.Line := ALine;
  R.Col := ACol;
  R.Msg := AMsg;
end;

{ ---- JSON ---------------------------------------------------------------- }

type
  TJsonScan = record
    Text: string;
    Pos: Integer;
    Line, Col: Integer;
    Failed: Boolean;
    R: TStructResult;
  end;

procedure JError(var S: TJsonScan; const AMsg: string);
begin
  if not S.Failed then
  begin
    S.Failed := True;
    Fail(S.R, S.Line, S.Col, AMsg);
  end;
end;

function JPeek(const S: TJsonScan): Char;
begin
  if S.Pos <= Length(S.Text) then
    Result := S.Text[S.Pos]
  else
    Result := #0;
end;

procedure JNext(var S: TJsonScan);
begin
  if S.Pos > Length(S.Text) then
    Exit;
  if S.Text[S.Pos] = #10 then
  begin
    Inc(S.Line);
    S.Col := 1;
  end
  else
    Inc(S.Col);
  Inc(S.Pos);
end;

procedure JSkip(var S: TJsonScan);
begin
  while (S.Pos <= Length(S.Text)) and CharInSet(S.Text[S.Pos], [#9, #10, #13, ' ', #$FEFF]) do
    JNext(S);
end;

procedure JValue(var S: TJsonScan; ADepth: Integer); forward;

procedure JString(var S: TJsonScan);
var
  C: Char;
  I: Integer;
begin
  JNext(S);
  while not S.Failed do
  begin
    if S.Pos > Length(S.Text) then
    begin
      JError(S, 'unterminated string');
      Exit;
    end;
    C := JPeek(S);
    if C = '"' then
    begin
      JNext(S);
      Exit;
    end;
    if C < ' ' then
    begin
      JError(S, 'control character in a string');
      Exit;
    end;
    if C = '\' then
    begin
      JNext(S);
      C := JPeek(S);
      if C = 'u' then
      begin
        JNext(S);
        for I := 1 to 4 do
        begin
          if not CharInSet(JPeek(S), ['0'..'9', 'a'..'f', 'A'..'F']) then
          begin
            JError(S, 'bad \u escape');
            Exit;
          end;
          JNext(S);
        end;
      end
      else if CharInSet(C, ['"', '\', '/', 'b', 'f', 'n', 'r', 't']) then
        JNext(S)
      else
      begin
        JError(S, 'bad escape in a string');
        Exit;
      end;
    end
    else
      JNext(S);
  end;
end;

procedure JNumber(var S: TJsonScan);
  procedure Digits;
  begin
    if not CharInSet(JPeek(S), ['0'..'9']) then
      JError(S, 'digit expected');
    while CharInSet(JPeek(S), ['0'..'9']) do
      JNext(S);
  end;
begin
  if JPeek(S) = '-' then
    JNext(S);
  if JPeek(S) = '0' then
    JNext(S)
  else
    Digits;
  if S.Failed then
    Exit;
  if JPeek(S) = '.' then
  begin
    JNext(S);
    Digits;
  end;
  if (not S.Failed) and CharInSet(JPeek(S), ['e', 'E']) then
  begin
    JNext(S);
    if CharInSet(JPeek(S), ['+', '-']) then
      JNext(S);
    Digits;
  end;
end;

procedure JWord(var S: TJsonScan; const AWord: string);
var
  I: Integer;
begin
  for I := 1 to Length(AWord) do
  begin
    if JPeek(S) <> AWord[I] then
    begin
      JError(S, 'unknown value, expected ' + AWord);
      Exit;
    end;
    JNext(S);
  end;
end;

procedure JValue(var S: TJsonScan; ADepth: Integer);
begin
  if ADepth > 512 then
  begin
    JError(S, 'nesting is too deep');
    Exit;
  end;
  JSkip(S);
  case JPeek(S) of
    '{':
      begin
        JNext(S);
        JSkip(S);
        if JPeek(S) = '}' then
        begin
          JNext(S);
          Exit;
        end;
        while not S.Failed do
        begin
          JSkip(S);
          if JPeek(S) <> '"' then
          begin
            JError(S, 'a property name in quotes expected');
            Exit;
          end;
          JString(S);
          JSkip(S);
          if S.Failed then
            Exit;
          if JPeek(S) <> ':' then
          begin
            JError(S, '":" expected');
            Exit;
          end;
          JNext(S);
          JValue(S, ADepth + 1);
          JSkip(S);
          if S.Failed then
            Exit;
          if JPeek(S) = ',' then
            JNext(S)
          else if JPeek(S) = '}' then
          begin
            JNext(S);
            Exit;
          end
          else
          begin
            JError(S, '"," or "}" expected');
            Exit;
          end;
        end;
      end;
    '[':
      begin
        JNext(S);
        JSkip(S);
        if JPeek(S) = ']' then
        begin
          JNext(S);
          Exit;
        end;
        while not S.Failed do
        begin
          JValue(S, ADepth + 1);
          JSkip(S);
          if S.Failed then
            Exit;
          if JPeek(S) = ',' then
            JNext(S)
          else if JPeek(S) = ']' then
          begin
            JNext(S);
            Exit;
          end
          else
          begin
            JError(S, '"," or "]" expected');
            Exit;
          end;
        end;
      end;
    '"': JString(S);
    '-', '0'..'9': JNumber(S);
    't': JWord(S, 'true');
    'f': JWord(S, 'false');
    'n': JWord(S, 'null');
  else
    if S.Pos > Length(S.Text) then
      JError(S, 'unexpected end of the text')
    else
      JError(S, 'a value expected');
  end;
end;

function CheckJson(const AText: string): TStructResult;
var
  S: TJsonScan;
begin
  S.Text := AText;
  S.Pos := 1;
  S.Line := 1;
  S.Col := 1;
  S.Failed := False;
  S.R := Default(TStructResult);
  S.R.Format := 'json';
  S.R.Ok := True;
  JValue(S, 0);
  if not S.Failed then
  begin
    JSkip(S);
    if S.Pos <= Length(S.Text) then
      JError(S, 'extra text after the value');
  end;
  Result := S.R;
end;

{ ---- XML ----------------------------------------------------------------- }

function IsNameStart(C: Char): Boolean;
begin
  Result := C.IsLetter or (C = '_') or (C = ':');
end;

function IsNameChar(C: Char): Boolean;
begin
  Result := C.IsLetterOrDigit or CharInSet(C, ['_', ':', '-', '.']);
end;

function CheckXml(const AText: string): TStructResult;
var
  P, Line, Col, Roots: Integer;
  Stack: TArray<string>;
  Bad: Boolean;

  procedure Err(const AMsg: string);
  begin
    if not Bad then
    begin
      Bad := True;
      Fail(Result, Line, Col, AMsg);
    end;
  end;

  function Cur: Char;
  begin
    if P <= Length(AText) then
      Result := AText[P]
    else
      Result := #0;
  end;

  procedure Step;
  begin
    if P > Length(AText) then
      Exit;
    if AText[P] = #10 then
    begin
      Inc(Line);
      Col := 1;
    end
    else
      Inc(Col);
    Inc(P);
  end;

  function Starts(const AWhat: string): Boolean;
  begin
    Result := Copy(AText, P, Length(AWhat)) = AWhat;
  end;

  procedure SkipBlanks;
  begin
    while CharInSet(Cur, [#9, #10, #13, ' ']) and (P <= Length(AText)) do
      Step;
  end;

  procedure SkipTo(const ATerm, AWhat: string);
  var
    I: Integer;
  begin
    while (P <= Length(AText)) and not Starts(ATerm) do
      Step;
    if P > Length(AText) then
    begin
      Err('unterminated ' + AWhat);
      Exit;
    end;
    for I := 1 to Length(ATerm) do
      Step;
  end;

  function ReadName: string;
  begin
    Result := '';
    if not IsNameStart(Cur) then
    begin
      Err('a name expected');
      Exit;
    end;
    while (P <= Length(AText)) and IsNameChar(Cur) do
    begin
      Result := Result + Cur;
      Step;
    end;
  end;

  procedure SkipDoctype;
  var
    Depth: Integer;
  begin
    Depth := 0;
    while (P <= Length(AText)) and not ((Depth = 0) and (Cur = '>')) do
    begin
      if Cur = '[' then
        Inc(Depth)
      else if Cur = ']' then
        Dec(Depth);
      Step;
    end;
    if P > Length(AText) then
      Err('unterminated declaration')
    else
      Step;
  end;

  procedure CheckEntity;
  var
    Name: string;
  begin
    Step;
    if Cur = '#' then
    begin
      Step;
      if CharInSet(Cur, ['x', 'X']) then
        Step;
      if not CharInSet(Cur, ['0'..'9', 'a'..'f', 'A'..'F']) then
        Err('bad character reference');
      while CharInSet(Cur, ['0'..'9', 'a'..'f', 'A'..'F']) and (P <= Length(AText)) do
        Step;
    end
    else
    begin
      Name := ReadName;
      if Bad then
        Exit;
    end;
    if (not Bad) and (Cur <> ';') then
      Err('";" expected after an entity')
    else if not Bad then
      Step;
  end;

  procedure StartTag;
  var
    Quote: Char;
    TagName: string;
    SelfClosing: Boolean;
  begin
    Step;
    TagName := ReadName;
    SelfClosing := False;
    if Bad then
      Exit;
    if Length(Stack) = 0 then
    begin
      Inc(Roots);
      if Roots > 1 then
      begin
        Err('more than one root element');
        Exit;
      end;
    end;
    while not Bad do
    begin
      SkipBlanks;
      if Cur = '>' then
      begin
        Step;
        Break;
      end;
      if Starts('/>') then
      begin
        Step;
        Step;
        SelfClosing := True;
        Break;
      end;
      if P > Length(AText) then
      begin
        Err('unterminated tag <' + TagName + '>');
        Exit;
      end;
      ReadName;
      SkipBlanks;
      if Bad then
        Exit;
      if Cur <> '=' then
      begin
        Err('"=" expected after an attribute name');
        Exit;
      end;
      Step;
      SkipBlanks;
      Quote := Cur;
      if (Quote <> '"') and (Quote <> '''') then
      begin
        Err('an attribute value in quotes expected');
        Exit;
      end;
      Step;
      while (P <= Length(AText)) and (Cur <> Quote) do
      begin
        if Cur = '<' then
        begin
          Err('"<" in an attribute value');
          Exit;
        end;
        if Cur = '&' then
        begin
          CheckEntity;
          if Bad then
            Exit;
        end
        else
          Step;
      end;
      if P > Length(AText) then
      begin
        Err('unterminated attribute value');
        Exit;
      end;
      Step;
      if not (CharInSet(Cur, [#9, #10, #13, ' ', '>', '/'])) then
      begin
        Err('a space or the end of the tag expected');
        Exit;
      end;
    end;
    if (not Bad) and (not SelfClosing) then
      Stack := Stack + [TagName];
  end;

  procedure EndTag;
  var
    TagName: string;
  begin
    Step;
    Step;
    TagName := ReadName;
    if Bad then
      Exit;
    SkipBlanks;
    if Cur <> '>' then
    begin
      Err('">" expected');
      Exit;
    end;
    if Length(Stack) = 0 then
    begin
      Err('closing tag </' + TagName + '> without an opening one');
      Exit;
    end;
    if Stack[High(Stack)] <> TagName then
    begin
      Err('</' + TagName + '> does not match <' + Stack[High(Stack)] + '>');
      Exit;
    end;
    Step;
    SetLength(Stack, Length(Stack) - 1);
  end;

begin
  Result := Default(TStructResult);
  Result.Format := 'xml';
  Result.Ok := True;
  P := 1;
  Line := 1;
  Col := 1;
  Roots := 0;
  Bad := False;
  if Cur = #$FEFF then
    Step;
  while (P <= Length(AText)) and not Bad do
  begin
    if Cur = '<' then
    begin
      if Starts('<!--') then
        SkipTo('-->', 'comment')
      else if Starts('<![CDATA[') then
        SkipTo(']]>', 'CDATA section')
      else if Starts('<?') then
        SkipTo('?>', 'processing instruction')
      else if Starts('<!') then
        SkipDoctype
      else if Starts('</') then
        EndTag
      else
        StartTag;
    end
    else if Cur = '&' then
    begin
      if Length(Stack) = 0 then
        Err('text outside the root element')
      else
        CheckEntity;
    end
    else
    begin
      if (Length(Stack) = 0) and not CharInSet(Cur, [#9, #10, #13, ' ']) then
      begin
        Err('text outside the root element');
        Break;
      end;
      Step;
    end;
  end;
  if not Bad then
  begin
    if Length(Stack) > 0 then
      Err('<' + Stack[High(Stack)] + '> is not closed')
    else if Roots = 0 then
      Err('no root element');
  end;
end;

{ ---- YAML (basic) ---------------------------------------------------------- }

function CheckYaml(const AText: string): TStructResult;
var
  Lines: TStringList;
  I, J, Depth: Integer;
  S, Body: string;
  InSingle, InDouble: Boolean;
  C: Char;

  procedure Err(ALine, ACol: Integer; const AMsg: string);
  begin
    if Result.Ok then
      Fail(Result, ALine, ACol, AMsg);
  end;

begin
  Result := Default(TStructResult);
  Result.Format := 'yaml';
  Result.Ok := True;
  Depth := 0;
  Lines := TStringList.Create;
  try
    Lines.Text := AText;
    for I := 0 to Lines.Count - 1 do
    begin
      S := Lines[I];
      J := 1;
      while (J <= Length(S)) and CharInSet(S[J], [' ', #9]) do
      begin
        if S[J] = #9 then
        begin
          Err(I + 1, J, 'a tab in the indentation');
          Exit;
        end;
        Inc(J);
      end;
      Body := Copy(S, J, MaxInt);
      if (Body = '') or (Body[1] = '#') then
        Continue;
      if Body.StartsWith('---') or Body.StartsWith('...') then
        Continue;
      InSingle := False;
      InDouble := False;
      for J := 1 to Length(Body) do
      begin
        C := Body[J];
        if InDouble then
        begin
          if (C = '"') and (Body[J - 1] <> '\') then
            InDouble := False;
        end
        else if InSingle then
        begin
          if C = '''' then
            InSingle := False;
        end
        else if (C = '#') and ((J = 1) or (Body[J - 1] = ' ')) then
          Break
        else if (C = '"') and ((J = 1) or CharInSet(Body[J - 1], [' ', ':', '[', '{', ','])) then
          InDouble := True
        else if (C = '''') and ((J = 1) or CharInSet(Body[J - 1], [' ', ':', '[', '{', ','])) then
          InSingle := True
        else if CharInSet(C, ['[', '{']) then
          Inc(Depth)
        else if CharInSet(C, [']', '}']) then
          Dec(Depth);
      end;
      if InDouble or InSingle then
      begin
        Err(I + 1, Length(S), 'an unclosed quote');
        Exit;
      end;
      if Depth < 0 then
      begin
        Err(I + 1, Length(S), 'an unbalanced closing bracket');
        Exit;
      end;
    end;
    if Depth > 0 then
      Err(Lines.Count, 1, 'an unclosed bracket');
  finally
    Lines.Free;
  end;
end;
function CheckStructure(const AText, AFormat: string): TStructResult;
begin
  if SameText(AFormat, 'json') then
    Result := CheckJson(AText)
  else if SameText(AFormat, 'xml') then
    Result := CheckXml(AText)
  else if SameText(AFormat, 'yaml') then
    Result := CheckYaml(AText)
  else
  begin
    Result := Default(TStructResult);
    Result.Format := AFormat;
    Fail(Result, 1, 1, 'unknown format');
  end;
end;

function StructReport(const AResult: TStructResult; const AFileName: string;
  const ALabels: TStructLabels): string;
begin
  Result := ALabels.FileName + ': ' + AFileName + #13#10 +
    ALabels.FormatName + ': ' + UpperCase(AResult.Format) + #13#10#13#10;
  if AResult.Ok then
    Result := Result + ALabels.Valid + #13#10
  else
    Result := Result + Format(ALabels.ErrorAt, [AResult.Line, AResult.Col, AResult.Msg]) + #13#10;
end;

end.





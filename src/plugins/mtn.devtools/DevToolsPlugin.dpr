library DevToolsPlugin;

{ Native MTN2 plugin with two inspectors. "JWT inspector" decodes a JSON Web Token found
  in the selection, the cursor line or the text of the viewer / editor, or on the
  clipboard, and shows the header, the payload and the dates of the claims. "Byte map"
  reads the file under the cursor (or the open document) in blocks and shows the entropy
  of each block as rows of characters, to tell text, code and compressed or encrypted data
  apart. Both results open in a new viewer tab. }

uses
  System.SysUtils, System.Classes, System.JSON, System.IOUtils, System.SyncObjs, System.DateUtils,
  uPluginHostAbi in '..\..\Core\uPluginHostAbi.pas',
  uPluginSdk in '..\..\Core\uPluginSdk.pas',
  uVfsTypes in '..\..\Core\uVfsTypes.pas',
  uJwt in 'uJwt.pas',
  uPeReport in 'uPeReport.pas',
  uByteMap in 'uByteMap.pas',
  uStructCheck in 'uStructCheck.pas';

const
  cPluginId = 'mtn.devtools';
  cJwtCommand = 'devtools.jwt';
  cByteMapCommand = 'devtools.bytemap';
  cStructCommand = 'devtools.struct';
  cJobKey = 'devtools.bytemap';
  cNeededAbi = 7;
  cTempFolder = 'mtn2-devtools';
  cKeepDays = 1;

var
  GTempFiles: TArray<string>;
  GBusy: Boolean;
  GCancel: Integer;
  GMapFile: string;
  GMap: TByteMap;
  GPeMode: Boolean;
  GPeText: string;
  GMapOk: Boolean;
  GMapError: string;

function TempFolder: string;
begin
  Result := TPath.Combine(TPath.GetTempPath, cTempFolder);
end;

{ Result files of earlier runs that are still lying around are removed. }
procedure RemoveOldTempFiles;
var
  F: string;
begin
  try
    if not TDirectory.Exists(TempFolder) then
      Exit;
    for F in TDirectory.GetFiles(TempFolder) do
      if Now - TFile.GetLastWriteTime(F) > cKeepDays then
        TFile.Delete(F);
  except
    // A file another program holds open stays for the next time.
  end;
end;

{ Writes AText to a new file named after ABase and opens it in the viewer. }
function ShowText(const ABase, AText: string): Boolean;
var
  Path: string;
  Uri: UTF8String;
begin
  TDirectory.CreateDirectory(TempFolder);
  Path := TPath.Combine(TempFolder,
    Format('%s-%s.txt', [ABase, FormatDateTime('hhnnsszzz', Now)]));
  TFile.WriteAllText(Path, AText, TEncoding.UTF8);
  GTempFiles := GTempFiles + [Path];
  Uri := UTF8String(PathToFileUri(Path));
  Result := GHostApi.OpenDocument(PAnsiChar(Uri), 0) = 0;
  if not Result then
    Notice(Tr('msg.cannotOpen', 'The result cannot be shown now.'), 1);
end;

{ What of the document of the active tab: 0 the selection, 1 all of it, 2 the cursor line. }
function DocText(AWhat: Int64): string;
var
  Buf: UTF8String;
  Len: Int64;
begin
  Result := '';
  if not Assigned(GHostApi.DocGetText) then
    Exit;
  Len := GHostApi.DocGetText(AWhat, nil, 0);
  if Len <= 0 then
    Exit;
  SetLength(Buf, Len + 1);
  Len := GHostApi.DocGetText(AWhat, PAnsiChar(Buf), Length(Buf));
  if (Len > 0) and (Len < Length(Buf)) then
    Result := UTF8ToString(PAnsiChar(Buf));
end;

{ The path and the line count of the document of the active tab; False when no text
  document is open. }
function DocDetails(out APath: string; out ALines: Integer): Boolean;
var
  Info: string;
  Root: TJSONValue;
begin
  APath := '';
  ALines := 0;
  Info := HostText(GHostApi.DocInfo);
  Result := Info <> '';
  if not Result then
    Exit;
  Root := TJSONObject.ParseJSONValue(Info);
  try
    if Root is TJSONObject then
    begin
      Root.TryGetValue<string>('path', APath);
      Root.TryGetValue<Integer>('lines', ALines);
    end;
  finally
    Root.Free;
  end;
end;

{ The file under the cursor of the active panel, when it is a file on disk. }
function PanelCursorFile(out APath: string): Boolean;
var
  Info, Side: TJSONValue;
  Active, Uri: string;
  IsDir: Boolean;
begin
  Result := False;
  APath := '';
  Info := TJSONObject.ParseJSONValue(HostText(GHostApi.PanelInfo));
  try
    if (Info is TJSONObject) and Info.TryGetValue<string>('active', Active) then
    begin
      Side := TJSONObject(Info).GetValue(Active);
      if (Side is TJSONObject) and Side.TryGetValue<string>('cursor', Uri) and
         Uri.StartsWith('file:', True) then
      begin
        IsDir := False;
        Side.TryGetValue<Boolean>('cursorIsDirectory', IsDir);
        if not IsDir then
        begin
          APath := FileUriToPath(Uri);
          Result := APath <> '';
        end;
      end;
    end;
  finally
    Info.Free;
  end;
end;

function JwtLabelsFromPack: TJwtLabels;
begin
  Result := DefaultJwtLabels;
  Result.Algorithm := Tr('jwt.algorithm', Result.Algorithm);
  Result.TokenType := Tr('jwt.type', Result.TokenType);
  Result.IssuedAt := Tr('jwt.issuedAt', Result.IssuedAt);
  Result.NotBefore := Tr('jwt.notBefore', Result.NotBefore);
  Result.ExpiresAt := Tr('jwt.expiresAt', Result.ExpiresAt);
  Result.Signature := Tr('jwt.signature', Result.Signature);
  Result.NotVerified := Tr('jwt.notVerified', Result.NotVerified);
  Result.Header := Tr('jwt.header', Result.Header);
  Result.Payload := Tr('jwt.payload', Result.Payload);
  Result.ExpiredText := Tr('jwt.expired', Result.ExpiredText);
  Result.ValidText := Tr('jwt.valid', Result.ValidText);
  Result.NotYetText := Tr('jwt.notYet', Result.NotYetText);
  Result.UnsignedWarning := Tr('jwt.unsigned', Result.UnsignedWarning);
  Result.None := Tr('jwt.none', Result.None);
end;

function ByteMapLabelsFromPack: TByteMapLabels;
begin
  Result := DefaultByteMapLabels;
  Result.FileName := Tr('bm.file', Result.FileName);
  Result.SizeText := Tr('bm.size', Result.SizeText);
  Result.BlockText := Tr('bm.block', Result.BlockText);
  Result.EntropyText := Tr('bm.entropy', Result.EntropyText);
  Result.Offset := Tr('bm.offset', Result.Offset);
  Result.Legend := Tr('bm.legend', Result.Legend);
  Result.HighRegions := Tr('bm.highRegions', Result.HighRegions);
  Result.NoHighRegions := Tr('bm.noHighRegions', Result.NoHighRegions);
  Result.VerdictRandom := Tr('bm.verdictRandom', Result.VerdictRandom);
  Result.VerdictCode := Tr('bm.verdictCode', Result.VerdictCode);
  Result.VerdictText := Tr('bm.verdictText', Result.VerdictText);
  Result.VerdictSparse := Tr('bm.verdictSparse', Result.VerdictSparse);
end;

{ ---- JWT ---------------------------------------------------------------- }

const
  // A longer document is not searched as a whole for a token.
  cMaxSearchLines = 200000;

{ The token to show: the selection, the cursor line, the whole document, then the
  clipboard. }
function FindToken: string;
var
  Path: string;
  Lines: Integer;
begin
  Result := '';
  if DocDetails(Path, Lines) then
  begin
    Result := FindJwt(DocText(0));
    if Result = '' then
      Result := FindJwt(DocText(2));
    if (Result = '') and (Lines <= cMaxSearchLines) then
      Result := FindJwt(DocText(1));
  end;
  if (Result = '') and Assigned(GHostApi.ClipboardGet) then
    Result := FindJwt(HostText(GHostApi.ClipboardGet));
end;

procedure CmdJwt(AUserData: Pointer); cdecl;
var
  Token, Err: string;
  Info: TJwtInfo;
begin
  try
    Token := FindToken;
    if Token = '' then
    begin
      Notice(Tr('msg.noJwt', 'No JWT found: select one, put the cursor on its line or copy it.'), 0);
      Exit;
    end;
    if not DecodeJwt(Token, Info, Err) then
    begin
      Notice(Format(Tr('msg.badJwt', 'The token cannot be read: %s'), [Err]), 1);
      Exit;
    end;
    ShowText('jwt', JwtReport(Info, TTimeZone.Local.ToUniversalTime(Now),
      JwtLabelsFromPack) + #13#10 + Token + #13#10);
  except
    // Never let an exception cross into the host.
  end;
end;

{ ---- byte map ----------------------------------------------------------- }

procedure OnJobCancel(AUserData: Pointer); cdecl;
begin
  TInterlocked.Exchange(GCancel, 1);
end;

procedure MapDone(AUserData: Pointer); cdecl;
begin
  try
    JobEndNow(cJobKey);
    GBusy := False;
    if TInterlocked.CompareExchange(GCancel, 0, 0) <> 0 then
      Notice(Tr('msg.cancelled', 'Cancelled.'), 0)
    else if GPeMode then
    begin
      if GMapOk then ShowText('pe', GPeText)
      else Notice(GMapError, 1);
      GPeText := '';
    end
    else if GMapOk then
      ShowText('bytemap', FormatByteMap(GMap, GMapFile, ByteMapLabelsFromPack))
    else
      Notice(Format(Tr('msg.mapFailed', 'The byte map cannot be built: %s'), [GMapError]), 1);
    GMap := Default(TByteMap);
  except
  end;
end;

procedure StartMap(const AFile: string; APe: Boolean);
begin
  GPeMode := APe;
  GMapFile := AFile;
  GMapOk := False;
  GMapError := '';
  GBusy := True;
  TInterlocked.Exchange(GCancel, 0);
  if APe then JobBeginNow(cJobKey, Tr('menu.pe', 'PE viewer'), OnJobCancel)
  else JobBeginNow(cJobKey, Tr('msg.mapJob', 'Byte map'), OnJobCancel);
  SdkRunWorker(
    procedure
    begin
      try
        try
          if GPeMode then
          begin
            var Input := TBufferedFileStream.Create(GMapFile, fmOpenRead or fmShareDenyNone);
            try
              GPeText := PeReport(Input,
                function: Boolean
                begin
                  Result := GShutdown or (TInterlocked.CompareExchange(GCancel, 0, 0) <> 0);
                end);
              GMapOk := True;
            finally
              Input.Free;
            end;
          end
          else GMapOk := BuildByteMap(GMapFile,
            function: Boolean
            begin
              Result := GShutdown or (TInterlocked.CompareExchange(GCancel, 0, 0) <> 0);
            end, GMap, GMapError);
        except
          on E: Exception do
          begin
            GMapOk := False;
            GMapError := E.Message;
          end;
        end;
      finally
        SdkPostToMain(MapDone);
      end;
    end);
end;

{ The open document when it is a file on disk, otherwise the file under the cursor
  of the active panel. }
procedure InspectFile(APe: Boolean);
var
  Path: string;
  Lines: Integer;
begin
  try
    if GBusy then
      Exit;
    if not (DocDetails(Path, Lines) and (Path <> '') and TFile.Exists(Path)) then
      if not (PanelCursorFile(Path) and TFile.Exists(Path)) then
      begin
        Notice(Tr('msg.noFile', 'Put the cursor on a file on disk or open one in the viewer.'), 0);
        Exit;
      end;
    StartMap(Path, APe);
  except
  end;
end;

procedure CmdByteMap(AUserData: Pointer); cdecl;
begin
  InspectFile(False);
end;

procedure CmdPe(AUserData: Pointer); cdecl;
begin
  InspectFile(True);
end;

{ ---- syntax check ------------------------------------------------------- }

function StructLabelsFromPack: TStructLabels;
begin
  Result := DefaultStructLabels;
  Result.FileName := Tr('st.file', Result.FileName);
  Result.FormatName := Tr('st.format', Result.FormatName);
  Result.Valid := Tr('st.valid', Result.Valid);
  Result.ErrorAt := Tr('st.errorAt', Result.ErrorAt);
end;

{ The whole text of the open document, checked as JSON, XML or YAML. }
procedure CmdStruct(AUserData: Pointer); cdecl;
var
  Path, Text, Format: string;
  Lines: Integer;
begin
  try
    if not DocDetails(Path, Lines) then
    begin
      Notice(Tr('msg.noText', 'Open a document in the viewer or the editor.'), 0);
      Exit;
    end;
    Text := DocText(1);
    Format := DetectStructFormat(Path, Text);
    if Format = '' then
    begin
      Notice(Tr('msg.noFormat', 'The format of the document is unknown: JSON, XML or YAML expected.'), 0);
      Exit;
    end;
    ShowText('struct', StructReport(CheckStructure(Text, Format), ExtractFileName(Path),
      StructLabelsFromPack));
  except
  end;
end;

{ ---- plugin entry points ------------------------------------------------ }

procedure RegisterCmd(const ACommand, ACaption: string; ACallback: THostCommandCallback;
  APriority: Integer);
var
  Id, Command: UTF8String;
begin
  Id := UTF8String(cPluginId);
  Command := UTF8String(ACommand);
  GHostApi.RegisterCommand(PAnsiChar(Id), PAnsiChar(Command), ACallback, nil);
  if Assigned(GHostApi.RegisterMenuItem) then
    GHostApi.RegisterMenuItem(PAnsiChar(Id), 'Plugins', PAnsiChar(Command),
      PAnsiChar(UTF8String(ACaption)), ACallback, nil, APriority);
end;

function mtn_plugin_get_abi_version: Int64; cdecl;
begin
  Result := cNeededAbi;
end;

function mtn_plugin_init(AHostApi: PHostApiTable): Int64; cdecl;
begin
  if (AHostApi = nil) or (AHostApi.AbiVersion < cNeededAbi) or
     not Assigned(AHostApi.RegisterCommand) or not Assigned(AHostApi.OpenDocument) or
     not Assigned(AHostApi.DocGetText) or not Assigned(AHostApi.PostToMain) then
    Exit(-1);
  SdkAttach(AHostApi, cPluginId);
  RemoveOldTempFiles;
  RegisterCmd(cJwtCommand, Tr('menu.jwt', 'JWT inspector'), CmdJwt, 60);
  RegisterCmd('devtools.pe', Tr('menu.pe', 'PE viewer'), CmdPe, 63);
  RegisterCmd(cByteMapCommand, Tr('menu.bytemap', 'Byte map (entropy)'), CmdByteMap, 61);
  RegisterCmd(cStructCommand, Tr('menu.struct', 'Check JSON/XML/YAML'), CmdStruct, 62);
  Result := 0;
end;

procedure mtn_plugin_shutdown; cdecl;
var
  F: string;
begin
  TInterlocked.Exchange(GCancel, 1);
  // Waits for a running scan, which sees GShutdown and stops.
  SdkDetach;
  for F in GTempFiles do
    try
      TFile.Delete(F);
    except
      // Still open in a tab: removed by the next start.
    end;
  GTempFiles := nil;
end;

exports
  mtn_plugin_get_abi_version,
  mtn_plugin_init,
  mtn_plugin_shutdown;

begin
end.

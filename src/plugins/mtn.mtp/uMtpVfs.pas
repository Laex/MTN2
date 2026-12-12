unit uMtpVfs;

interface

uses
  System.SysUtils, System.Classes, Winapi.ActiveX, uPluginHostAbi, uWpd;

function MtpCallbacks: TVfsCallbacksCdeclV2;
function MtpPath(const Uri: string; out Parts: TArray<string>): Boolean;
procedure TransferMtp(Session: TWpdSession; const Remote: IStream; Local: TStream;
  Upload: Boolean; Count: Int64; Ctx: PVfsOpContext);

var
  UnlockHint: string = 'Unlock the device and select File transfer (MTP) on its USB menu.';

implementation

uses
  Winapi.Windows, System.Win.ComObj, System.IOUtils, System.JSON, System.Math, System.DateUtils, uVfsTypes;

type
  TAction = (maList, maExists, maRead, maWrite, maDownload, maUpload, maFolder, maDelete, maRename);
  TRequest = record
    Action: TAction;
    Ctx: PVfsOpContext;
    Buffer: PByte;
    Capacity, MaxBytes, Negotiated, Flags: Int64;
    Terminate: Boolean;
    Extra: string;
    function Execute(Uri: PAnsiChar; User: Pointer): Int64;
    function Run(Session: TWpdSession; const Parts: TArray<string>): TVfsCdeclResult;
    function Reserve(Size: Int64): Boolean;
  end;

function ValidPart(const S: string): Boolean;
begin
  Result := (S <> '') and (S <> '.') and (S <> '..') and
    not S.Contains('/') and not S.Contains('\') and not S.Contains(':') and not S.Contains(#0);
end;

function MtpPath(const Uri: string; out Parts: TArray<string>): Boolean;
var
  Path, Part: string;
begin
  Parts := nil;
  if not Uri.StartsWith('mtp:///', True) then
    Exit(False);
  Path := Copy(Uri, 8, MaxInt).TrimRight(['/']);
  if Path = '' then
    Exit(True);
  Parts := Path.Split(['/']);
  for Part in Parts do
    if not ValidPart(Part) then
      Exit(False);
  Result := True;
end;

function FindChild(Session: TWpdSession; const Parent, Name: string): TWpdItem;
var
  Item: TWpdItem;
begin
  Result := Default(TWpdItem);
  for Item in Session.Children(Parent) do
    if Item.Name = Name then
    begin
      if Result.Id <> '' then
        raise EInOutError.Create('Ambiguous MTP name: ' + Name);
      Result := Item;
    end;
end;

procedure TransferMtp(Session: TWpdSession; const Remote: IStream; Local: TStream;
  Upload: Boolean; Count: Int64; Ctx: PVfsOpContext);
var
  Bytes: TBytes;
  Done: Int64;
  Chunk, Actual: Longint;
begin
  SetLength(Bytes, 256 * 1024);
  Done := 0;
  try
    while Done < Count do
    begin
      Session.CheckCancel;
      Chunk := Min(Int64(Length(Bytes)), Count - Done);
      Actual := 0;
      if Upload then
      begin
        Local.ReadBuffer(Bytes[0], Chunk);
        OleCheck(Remote.Write(@Bytes[0], Chunk, @Actual));
        if Actual <> Chunk then
          raise EWriteError.Create('Incomplete MTP write');
      end
      else
      begin
        OleCheck(Remote.Read(@Bytes[0], Chunk, @Actual));
        if (Actual <= 0) or (Actual > Chunk) then
          raise EReadError.Create('Incomplete MTP read');
        Local.WriteBuffer(Bytes[0], Actual);
      end;
      Inc(Done, Actual);
      if Assigned(Ctx) and Assigned(Ctx.ReportProgress) and
         (Ctx.ReportProgress(Ctx, Done, Count, Done, Count, nil) <> 0) then
        Abort;
    end;
    Session.CheckCancel;
    if Upload then
      OleCheck(Remote.Commit(STGC_DEFAULT));
  except
    if Upload then
      Remote.Revert;
    raise;
  end;
end;

function TRequest.Reserve(Size: Int64): Boolean;
begin
  Negotiated := Size + Ord(Terminate);
  Result := (Negotiated <= Capacity) and ((Negotiated = 0) or Assigned(Buffer));
  if Result then
  begin
    Negotiated := Size;
    if Terminate then
      Buffer[Size] := 0;
  end;
end;

function Listing(Session: TWpdSession; const Parent: string): TBytes;
var
  Entries: TJSONArray;
  Item: TWpdItem;
  Entry: TJSONObject;
begin
  Entries := TJSONArray.Create;
  try
    for Item in Session.Children(Parent) do
    begin
      if not ValidPart(Item.Name) then
        Continue;
      Entry := TJSONObject.Create;
      Entries.AddElement(Entry);
      Entry.AddPair('name', Item.Name);
      Entry.AddPair('isDir', TJSONBool.Create(Item.Folder));
      Entry.AddPair('size', TJSONNumber.Create(Int64(Item.Size)));
      if Item.Modified > 0 then
        Entry.AddPair('modified', TJSONNumber.Create(DateTimeToUnix(Item.Modified, True)));
    end;
    if (Parent = 'DEVICE') and (Entries.Count = 0) then
      raise EInOutError.Create(UnlockHint);
    Result := TEncoding.UTF8.GetBytes(Entries.ToJSON);
  finally
    Entries.Free;
  end;
end;

function Download(Session: TWpdSession; const Item: TWpdItem; const Path: string;
  Overwrite, KeepTime: Boolean; Ctx: PVfsOpContext): TVfsCdeclResult;
var
  Temp: string;
  Output: TFileStream;
begin
  if Item.Folder then
    Exit(verNotSupported);
  if TDirectory.Exists(Path) or (not Overwrite and TFile.Exists(Path)) then
    Exit(verAlreadyExists);
  Temp := TPath.Combine(ExtractFileDir(Path), TPath.GetRandomFileName);
  Output := TFileStream.Create(Temp, fmCreate or fmShareExclusive);
  try
    try
      TransferMtp(Session, Session.Reader(Item.Id), Output, False, Item.Size, Ctx);
    finally
      Output.Free;
    end;
    if KeepTime and (Item.Modified > 0) then
      TFile.SetLastWriteTime(Temp, Item.Modified);
    if not MoveFileEx(PChar(Temp), PChar(Path), DWORD(Ord(Overwrite)) * MOVEFILE_REPLACE_EXISTING) then
      RaiseLastOSError;
  finally
    if TFile.Exists(Temp) then
      TFile.Delete(Temp);
  end;
  Result := verOk;
end;

function UploadPath(Session: TWpdSession; const Parent, Name, Path: string;
  Item: TWpdItem; Overwrite: Boolean; Ctx: PVfsOpContext): TVfsCdeclResult;
var
  Child, Leaf: string;
  Input: TFileStream;
begin
  Session.CheckCancel;
  if (FileGetAttr(Path) and FILE_ATTRIBUTE_REPARSE_POINT) <> 0 then
    Exit(verNotSupported);
  if TDirectory.Exists(Path) then
  begin
    if Item.Id = '' then
    begin
      Session.MakeFolder(Parent, Name);
      Item := FindChild(Session, Parent, Name);
      if Item.Id = '' then
        Exit(verNotFound);
    end;
    if not Item.Folder then
      Exit(verAlreadyExists);
    for Child in TDirectory.GetFileSystemEntries(Path) do
    begin
      Leaf := ExtractFileName(Child);
      Result := UploadPath(Session, Item.Id, Leaf, Child, FindChild(Session, Item.Id, Leaf), Overwrite, Ctx);
      if Result <> verOk then
        Exit;
    end;
    Exit(verOk);
  end;
  if Item.Folder or ((Item.Id <> '') and not Overwrite) then
    Exit(verAlreadyExists);
  Input := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    TransferMtp(Session, Session.Writer(Parent, Name, Item.Id, Input.Size), Input, True, Input.Size, Ctx);
  finally
    Input.Free;
  end;
  Result := verOk;
end;

function TRequest.Run(Session: TWpdSession; const Parts: TArray<string>): TVfsCdeclResult;
var
  Parent, Name: string;
  I: Integer;
  Item: TWpdItem;
  Bytes: TBytes;
  Data: TMemoryStream;
  Size: Int64;
  Target: TArray<string>;
begin
  Parent := '';
  Item := Default(TWpdItem);
  Item.Folder := True;
  for I := 0 to High(Parts) do
  begin
    if not Item.Folder then
      Exit(verNotFound);
    Parent := Item.Id;
    Name := Parts[I];
    Item := FindChild(Session, Parent, Name);
    if Item.Id = '' then
    begin
      if (I < High(Parts)) or not (Action in [maFolder, maWrite, maUpload]) then
        Exit(verNotFound);
    end
    else if (I = 0) and ((Action <> maExists) or (Length(Parts) > 1)) then
    begin
      Session.Open(Item.Id);
      Item.Id := 'DEVICE';
    end;
  end;
  Session.CheckCancel;
  case Action of
    maExists: Negotiated := Ord(Item.Folder);
    maList:
      begin
        if not Item.Folder then
          Exit(verNotFound);
        Bytes := Listing(Session, Item.Id);
        if not Reserve(Length(Bytes)) then
          Exit(verNeedsBiggerBuffer);
        Move(Bytes[0], Buffer^, Length(Bytes));
      end;
    maFolder:
      begin
        if Item.Id <> '' then
          Exit(verAlreadyExists);
        Session.MakeFolder(Parent, Name);
      end;
    maDelete: Session.Remove(Item.Id);
    maRename:
      begin
        if not MtpPath(Extra, Target) or (Length(Target) <> Length(Parts)) then
          Exit(verNotSupported);
        for I := 0 to High(Parts) - 1 do
          if Target[I] <> Parts[I] then
            Exit(verNotSupported);
        if FindChild(Session, Parent, Target[High(Target)]).Id <> '' then
          Exit(verAlreadyExists);
        Session.Rename(Item.Id, Target[High(Target)]);
      end;
    maDownload: Exit(Download(Session, Item, Extra, (Flags and 1) <> 0, (Flags and 2) <> 0, Ctx));
    maUpload: Exit(UploadPath(Session, Parent, Name, Extra, Item, (Flags and 1) <> 0, Ctx));
    maRead, maWrite:
      begin
        if Item.Folder then
          Exit(verNotSupported);
        Data := TMemoryStream.Create;
        try
          if Action = maRead then
          begin
            Size := Item.Size;
            if MaxBytes > 0 then
              Size := Min(Size, MaxBytes);
            if not Reserve(Size) then
              Exit(verNeedsBiggerBuffer);
            TransferMtp(Session, Session.Reader(Item.Id), Data, False, Size, Ctx);
            if Size > 0 then
              Move(Data.Memory^, Buffer^, Size);
          end
          else
          begin
            Bytes := TEncoding.UTF8.GetBytes(Extra);
            Data.WriteBuffer(Bytes, Length(Bytes));
            Data.Position := 0;
            TransferMtp(Session, Session.Writer(Parent, Name, Item.Id, Data.Size), Data, True, Data.Size, Ctx);
          end;
        finally
          Data.Free;
        end;
      end;
  end;
  Result := verOk;
end;

function TRequest.Execute(Uri: PAnsiChar; User: Pointer): Int64;
var
  Parts: TArray<string>;
  Session: TWpdSession;
  Msg: UTF8String;
begin
  try
    if not MtpPath(string(UTF8String(Uri)), Parts) then
      Exit(Ord(verInvalidURI));
    if (Length(Parts) < 3) and not (Action in [maExists, maList]) then
      Exit(Ord(verNotSupported));
    // A caller can supply a session, otherwise COM lives on the calling thread.
    Session := TWpdSession(User);
    if Session = nil then
      Session := TWpdSession.Create(Ctx);
    try
      Result := Ord(Run(Session, Parts));
    finally
      if User = nil then
        Session.Free;
    end;
  except
    on E: EAbort do
      Result := Ord(verCancelled);
    on E: Exception do
    begin
      Result := Ord(verIOError);
      Msg := UTF8String(E.Message);
      if (E is EOleSysError) and (EOleSysError(E).ErrorCode = E_ACCESSDENIED) then
      begin
        Result := Ord(verAccessDenied);
        Msg := UTF8String(UnlockHint);
      end;
      if Assigned(Ctx) and Assigned(Ctx.SetErrorText) then
        Ctx.SetErrorText(Ctx, PAnsiChar(Msg));
    end;
  end;
end;

function Request(Action: TAction; Ctx: PVfsOpContext): TRequest;
begin
  Result := Default(TRequest);
  Result.Action := Action;
  Result.Ctx := Ctx;
end;

function ListDir(Uri: PAnsiChar; User: Pointer; Ctx: PVfsOpContext; Offset: Int64;
  Buf: PAnsiChar; Capacity: Int64; out Size, More: Int64): Int64; cdecl;
var
  R: TRequest;
begin
  More := 0;
  Size := 0;
  if Offset <> 0 then
    Exit(Ord(verOk));
  R := Request(maList, Ctx);
  R.Terminate := True;
  R.Buffer := PByte(Buf);
  R.Capacity := Capacity;
  Result := R.Execute(Uri, User);
  Size := R.Negotiated;
end;

function Exists(Uri: PAnsiChar; User: Pointer; Ctx: PVfsOpContext; out Folder: Int64): Int64; cdecl;
var
  R: TRequest;
begin
  R := Request(maExists, Ctx);
  Result := R.Execute(Uri, User);
  Folder := R.Negotiated;
end;

function ReadData(Uri: PAnsiChar; Limit: Int64; User: Pointer; Ctx: PVfsOpContext; Buf: PByte;
  Capacity: Int64; Terminate: Boolean; out Size: Int64): Int64;
var
  R: TRequest;
begin
  R := Request(maRead, Ctx);
  R.Buffer := Buf;
  R.MaxBytes := Limit;
  R.Capacity := Capacity;
  R.Terminate := Terminate;
  Result := R.Execute(Uri, User);
  Size := R.Negotiated;
end;

function ReadText(Uri: PAnsiChar; Limit: Int64; User: Pointer; Ctx: PVfsOpContext;
  Buf: PAnsiChar; Capacity: Int64; out Size: Int64): Int64; cdecl;
begin
  Result := ReadData(Uri, Limit, User, Ctx, PByte(Buf), Capacity, True, Size);
end;

function ReadBytes(Uri: PAnsiChar; Limit: Int64; User: Pointer; Ctx: PVfsOpContext;
  Buf: PByte; Capacity: Int64; out Size: Int64): Int64; cdecl;
begin
  Result := ReadData(Uri, Limit, User, Ctx, Buf, Capacity, False, Size);
end;

function WriteText(Uri, Data: PAnsiChar; User: Pointer; Ctx: PVfsOpContext): Int64; cdecl;
var
  R: TRequest;
begin
  R := Request(maWrite, Ctx);
  R.Extra := string(UTF8String(Data));
  Result := R.Execute(Uri, User);
end;

function CopyItem(Source, Dest: PAnsiChar; Flags: Int64; User: Pointer; Ctx: PVfsOpContext): Int64; cdecl;
var
  R: TRequest;
  Uri: PAnsiChar;
begin
  try
    if string(UTF8String(Source)).StartsWith('mtp:///', True) then
    begin
      R := Request(maDownload, Ctx);
      Uri := Source;
      R.Extra := FileUriToPath(string(UTF8String(Dest)));
    end
    else
    begin
      R := Request(maUpload, Ctx);
      Uri := Dest;
      R.Extra := FileUriToPath(string(UTF8String(Source)));
    end;
    if R.Extra = '' then
      Exit(Ord(verNotSupported));
    R.Flags := Flags;
    Result := R.Execute(Uri, User);
  except
    Result := Ord(verInvalidURI);
  end;
end;

function MoveItem(Source, Dest: PAnsiChar; Flags: Int64; User: Pointer; Ctx: PVfsOpContext): Int64; cdecl;
var
  R: TRequest;
begin
  R := Request(maRename, Ctx);
  R.Extra := string(UTF8String(Dest));
  Result := R.Execute(Source, User);
end;

function DeleteItem(Uri: PAnsiChar; Mode: Int64; User: Pointer; Ctx: PVfsOpContext): Int64; cdecl;
begin
  Result := Request(maDelete, Ctx).Execute(Uri, User);
end;

function MakeDir(Uri: PAnsiChar; User: Pointer; Ctx: PVfsOpContext): Int64; cdecl;
begin
  Result := Request(maFolder, Ctx).Execute(Uri, User);
end;

function MtpCallbacks: TVfsCallbacksCdeclV2;
begin
  Result := Default(TVfsCallbacksCdeclV2);
  Result.ListDirectory := ListDir;
  Result.Exists := Exists;
  Result.ReadText := ReadText;
  Result.ReadBytes := ReadBytes;
  Result.WriteText := WriteText;
  Result.CopyItem := CopyItem;
  Result.MoveItem := MoveItem;
  Result.Delete := DeleteItem;
  Result.CreateDirectory := MakeDir;
end;

end.

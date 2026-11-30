unit uCopiedSource;

{ The source side of a move that copies and then deletes. Each node is noted
  when it is copied, and only noted nodes that are still unchanged are removed:
  a file written to or created after its copy exists nowhere else. }

interface

uses
  System.Generics.Collections, uVfsTypes;

type
  /// <summary>A source noted as a whole before another backend copies it.</summary>
  ICopiedSource = interface
    ['{6C1E8F52-3A47-4B9D-8E16-27D5A0C4B9F3}']
    /// <summary>Notes everything under APath. A link is noted as a node and
    /// not walked into; what cannot be listed is not noted, so it stays.</summary>
    procedure NoteTree(const APath: string);
    /// <summary>Removes the noted nodes under APath. Anything else stays and
    /// is reported in AError, as is a node that cannot be removed. A link is
    /// removed as a node, never walked into.</summary>
    procedure Remove(const APath: string; var AError: TVfsError);
  end;

  TCopiedSource = class(TInterfacedObject, ICopiedSource)
  private type
    TStamp = record
      Size, Time: Int64;
    end;
  private
    FNodes: TDictionary<string, TStamp>;
    FKept: Integer;
    FFirstKept: string;
    FKeepBlankEnded: Boolean;
    procedure Note(const APath: string; const AStamp: TStamp);
    procedure Keep(const APath: string);
    function IsUnchanged(const APath: string; const AStamp: TStamp): Boolean;
    procedure RemoveNode(const APath: string; var AError: TVfsError);
    procedure RemoveFolder(const APath: string; AWasNoted: Boolean;
      var AError: TVfsError);
  public
    /// <summary>AKeepBlankEnded: the other backend opens files by names the
    /// system cuts a final dot or space from, so such an item may not be the
    /// one it copied and is never noted.</summary>
    constructor Create(AKeepBlankEnded: Boolean = False);
    destructor Destroy; override;
    /// <summary>Call before the file is read, so a write during the copy
    /// counts as a change.</summary>
    procedure NoteFile(const APath: string);
    procedure NoteFolder(const APath: string);
    procedure NoteTree(const APath: string);
    procedure Remove(const APath: string; var AError: TVfsError);
  end;

implementation

uses
  System.SysUtils, uVfsUtils, uPlatformFileOps, uPlatformPaths;

constructor TCopiedSource.Create(AKeepBlankEnded: Boolean);
begin
  inherited Create;
  FKeepBlankEnded := AKeepBlankEnded and not PlatformPosixPaths;
  FNodes := TDictionary<string, TStamp>.Create;
end;

destructor TCopiedSource.Destroy;
begin
  FNodes.Free;
  inherited;
end;

procedure TCopiedSource.Note(const APath: string; const AStamp: TStamp);
begin
  if not (FKeepBlankEnded and PathHasBlankEndedName(APath)) then
    FNodes.AddOrSetValue(ExcludeTrailingPathDelimiter(APath), AStamp);
end;

procedure TCopiedSource.NoteFile(const APath: string);
var
  Stamp: TStamp;
begin
  // A negative size matches no file: without a stamp the file is kept.
  if not PlatformFileStamp(APath, Stamp.Size, Stamp.Time) then
    Stamp.Size := -1;
  Note(APath, Stamp);
end;

procedure TCopiedSource.NoteFolder(const APath: string);
var
  Stamp: TStamp;
begin
  Stamp := Default(TStamp);
  Note(APath, Stamp);
end;

procedure TCopiedSource.NoteTree(const APath: string);
var
  Items: TArray<TSearchRec>;
  SR: TSearchRec;
  Err: TVfsError;
begin
  if PlatformIsLinkNode(APath) then
    NoteFolder(APath)
  else if LocalPathIsDirectory(APath) then
  begin
    NoteFolder(APath);
    Err := TVfsError.Ok;
    if TryListFolder(APath, Items, Err) then
      for SR in Items do
        NoteTree(SafeCombinePath(APath, SR.Name));
  end
  else
    NoteFile(APath);
end;

procedure TCopiedSource.Keep(const APath: string);
begin
  if FKept = 0 then
    FFirstKept := APath;
  Inc(FKept);
end;

function TCopiedSource.IsUnchanged(const APath: string;
  const AStamp: TStamp): Boolean;
var
  Size, Time: Int64;
begin
  Result := PlatformFileStamp(APath, Size, Time) and (Size = AStamp.Size) and
    (Time = AStamp.Time);
end;

procedure TCopiedSource.RemoveFolder(const APath: string; AWasNoted: Boolean;
  var AError: TVfsError);
var
  Items: TArray<TSearchRec>;
  SR: TSearchRec;
  KeptBefore: Integer;
begin
  if not TryListFolder(APath, Items, AError) then
    Exit;
  KeptBefore := FKept;
  for SR in Items do
  begin
    RemoveNode(SafeCombinePath(APath, SR.Name), AError);
    if AError.Code <> vecOk then
      Exit;
  end;
  // A folder with something kept inside stays, and that item is the report.
  if FKept <> KeptBefore then
    Exit;
  if AWasNoted then
    PlatformDeleteNode(APath, True, AError)
  else
    Keep(APath);
end;

procedure TCopiedSource.RemoveNode(const APath: string; var AError: TVfsError);
var
  Stamp: TStamp;
  Noted, IsLink: Boolean;
begin
  Noted := FNodes.TryGetValue(APath, Stamp);
  IsLink := PlatformIsLinkNode(APath);
  if not IsLink and LocalPathIsDirectory(APath) then
    RemoveFolder(APath, Noted, AError)
  else if Noted and (IsLink or IsUnchanged(APath, Stamp)) then
    PlatformDeleteNode(APath, False, AError)
  else if IsLink or LocalPathIsFile(APath) then
    Keep(APath);
end;

procedure TCopiedSource.Remove(const APath: string; var AError: TVfsError);
begin
  FKept := 0;
  FFirstKept := '';
  RemoveNode(ExcludeTrailingPathDelimiter(APath), AError);
  if (AError.Code = vecOk) and (FKept > 0) then
    AError := TVfsError.Make(vecIOError, Format(
      'Items changed or appeared during the move and stay in the source: %d, ' +
      'first %s', [FKept, FFirstKept]), PathToFileUri(FFirstKept));
end;

end.

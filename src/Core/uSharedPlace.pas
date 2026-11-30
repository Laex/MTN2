unit uSharedPlace;

{ Two addresses can lead to one folder: one server under two names, a share
  also reached over SFTP, a folder mounted into a container. A move between
  them would write an item onto itself and then delete the only copy. Text
  cannot tell, so a marker file is written on the destination side and looked
  for on the source side. }

interface

uses
  uVfsTypes;

/// <summary>False when a move from AFromURI to AToURI cannot land on its own
/// source, going by the addresses alone.</summary>
function MayShareItsPlace(const AFromURI, AToURI: string): Boolean;

/// <summary>Fails when the destination turns out to be the source itself, or
/// inside it, or when that cannot be told. Blocks, so call it off the main
/// thread while the main thread processes queued calls.</summary>
function CheckNotOwnPlace(const AVfs: IVirtualFileSystem;
  const AFromURI, AToURI: string; const ACancel: IJobCancelToken;
  out AError: TVfsError): Boolean;

implementation

uses
  System.SysUtils, System.SyncObjs, System.IOUtils, uTextEncoding;

type
  IAnswer = interface
    ['{6B1B7C0E-6C55-4B8B-9B5D-3C4A9E2F7A11}']
    procedure Give(AOk, AIsDir: Boolean; const AError: TVfsError);
    procedure Wait;
    function Ok: Boolean;
    function Error: TVfsError;
  end;

  // Kept alive by the callback too, whenever it arrives.
  TAnswer = class(TInterfacedObject, IAnswer)
  private
    FEvent: TEvent;
    FOk: Boolean;
    FError: TVfsError;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Give(AOk, AIsDir: Boolean; const AError: TVfsError);
    procedure Wait;
    function Ok: Boolean;
    function Error: TVfsError;
  end;

constructor TAnswer.Create;
begin
  inherited Create;
  FEvent := TEvent.Create(nil, True, False, '');
end;

destructor TAnswer.Destroy;
begin
  FEvent.Free;
  inherited;
end;

procedure TAnswer.Give(AOk, AIsDir: Boolean; const AError: TVfsError);
begin
  FOk := AOk;
  FError := AError;
  FEvent.SetEvent;
end;

procedure TAnswer.Wait;
begin
  FEvent.WaitFor(INFINITE);
end;

function TAnswer.Ok: Boolean;
begin
  Result := FOk;
end;

function TAnswer.Error: TVfsError;
begin
  Result := FError;
end;

function AskExists(const AVfs: IVirtualFileSystem; const AURI: string;
  const ACancel: IJobCancelToken): IAnswer;
var
  Answer: IAnswer;
begin
  Answer := TAnswer.Create;
  AVfs.ExistsAsync(AURI, ACancel,
    procedure(const AExists, AIsDir: Boolean; const AError: TVfsError)
    begin
      Answer.Give(AExists, AIsDir, AError);
    end);
  Answer.Wait;
  Result := Answer;
end;

function WriteMarker(const AVfs: IVirtualFileSystem; const AURI: string;
  const ACancel: IJobCancelToken): Boolean;
var
  Answer: IAnswer;
begin
  Answer := TAnswer.Create;
  AVfs.WriteTextAsync(AURI, '', tfeUtf8, ACancel,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      Answer.Give(ASuccess, False, AError);
    end);
  Answer.Wait;
  Result := Answer.Ok;
end;

procedure RemoveMarker(const AVfs: IVirtualFileSystem; const AURI: string);
var
  Answer: IAnswer;
begin
  Answer := TAnswer.Create;
  // Not cancellable: the marker must not stay behind a cancelled move.
  AVfs.DeleteAsync(AURI, vdmPermanent, nil, nil,
    procedure(const ASuccess: Boolean; const AError: TVfsError)
    begin
      Answer.Give(ASuccess, False, AError);
    end);
  Answer.Wait;
end;

function MayShareItsPlace(const AFromURI, AToURI: string): Boolean;
begin
  Result := not (AFromURI.StartsWith('file://', True) and
      AToURI.StartsWith('file://', True)) and
    not HasArchiveChain(AFromURI) and not HasArchiveChain(AToURI) and
    not IsSevenZipUri(AFromURI) and not IsSevenZipUri(AToURI) and
    // Within one folder only the name changes.
    not SameVfsUri(ParentVfsUri(AFromURI), ParentVfsUri(AToURI));
end;

// The folders on the source side that would be the destination folder if both
// sides were one place.
function SourceSideFolders(const AVfs: IVirtualFileSystem;
  const AFromURI, AToURI: string; const ACancel: IJobCancelToken): TArray<string>;
var
  Name, Folder, Parent, Mirror: string;
  Below: TArray<string>;
  I: Integer;
begin
  Result := nil;
  Name := VfsUriTitle(AFromURI);
  // The item over itself: only possible when the target is already there.
  if SameText(Name, VfsUriTitle(AToURI)) and
     AskExists(AVfs, AToURI, ACancel).Ok then
    Result := [ParentVfsUri(AFromURI)];
  // A folder into itself: its name is then part of the destination path.
  Below := nil;
  Folder := ParentVfsUri(AToURI);
  while Folder <> '' do
  begin
    Parent := ParentVfsUri(Folder);
    if (Parent = '') or SameVfsUri(Parent, Folder) then
      Break;
    if SameText(VfsUriTitle(Folder), Name) then
    begin
      Mirror := AFromURI;
      for I := 0 to High(Below) do
        Mirror := JoinVfsUri(Mirror, Below[I]);
      Result := Result + [Mirror];
    end;
    Below := [VfsUriTitle(Folder)] + Below;
    Folder := Parent;
  end;
end;

function CheckNotOwnPlace(const AVfs: IVirtualFileSystem;
  const AFromURI, AToURI: string; const ACancel: IJobCancelToken;
  out AError: TVfsError): Boolean;
var
  Folders: TArray<string>;
  Folder, Name, Marker: string;
  Answer: IAnswer;
begin
  AError := TVfsError.Ok;
  Folders := SourceSideFolders(AVfs, AFromURI, AToURI, ACancel);
  if Length(Folders) = 0 then
    Exit(True);
  Name := '.mtn-probe-' + TPath.GetGUIDFileName(False);
  Marker := JoinVfsUri(ParentVfsUri(AToURI), Name);
  // A destination that takes no file takes no transfer either, and says why.
  if not WriteMarker(AVfs, Marker, ACancel) then
    Exit(True);
  try
    for Folder in Folders do
    begin
      Answer := AskExists(AVfs, JoinVfsUri(Folder, Name), ACancel);
      if Answer.Ok then
        AError := TVfsError.Make(vecIOError,
          'Both addresses lead to the same place; nothing was moved', AToURI)
      else if not (Answer.Error.Code in [vecOk, vecNotFound]) then
        AError := Answer.Error;
      if AError.Code <> vecOk then
        Break;
    end;
  finally
    RemoveMarker(AVfs, Marker);
  end;
  Result := AError.Code = vecOk;
end;

end.

unit uFileRecycleBin;

{ Deleting a local path into the user's trash (POSIX build), following the
  freedesktop.org Trash specification for the home trash: the item is moved to
  Trash/files and a matching Trash/info/<name>.trashinfo records where it came
  from. A move that cannot be done (another file system, no permission) is
  reported as an error so the caller can offer a permanent delete. The Windows
  build lives in Platform\Windows. }

interface

uses
  uVfsTypes;

var
  /// <summary>Owner window of the Shell's own prompts; unused here.</summary>
  GRecycleOwnerWindow: NativeUInt = 0;

/// <summary>The user's trash directory, which holds the files and info
/// subdirectories.</summary>
function TrashDirectory: string;

procedure DeleteToRecycleBin(const APath: string; var AError: TVfsError;
  AOnProgress: TVfsProgressCallback = nil; const ACancel: IJobCancelToken = nil);

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, Posix.Base, Posix.Errno,
  uPlatformFileOps;

function c_rename(AOld, ANew: MarshaledAString): Integer; cdecl;
  external libc name 'rename';

function TrashDirectory: string;
var
  Base: string;
begin
  Base := GetEnvironmentVariable('XDG_DATA_HOME');
  if Base = '' then
    Base := TPath.Combine(GetEnvironmentVariable('HOME'), '.local/share');
  Result := TPath.Combine(Base, 'Trash');
end;

// Percent-encodes everything but unreserved characters and '/', as the
// trashinfo Path key requires.
function EncodeTrashPath(const APath: string): string;
const
  Hex = '0123456789ABCDEF';
var
  Bytes: TBytes;
  B: Byte;
begin
  Result := '';
  Bytes := TEncoding.UTF8.GetBytes(APath);
  for B in Bytes do
    if (B < 128) and (Char(B) in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~', '/']) then
      Result := Result + Char(B)
    else
      Result := Result + '%' + Hex[(B shr 4) + 1] + Hex[(B and 15) + 1];
end;

// Takes a name nothing in the trash holds by creating its info file, which
// fails when another delete took the name meanwhile. rename() would replace
// whatever is in the way, a link to nowhere included.
function ClaimTrashName(const AFilesDir, AInfoDir, AName: string;
  const AInfo: TBytes): string;
var
  N: Integer;
  Dest, InfoPath: string;
  H: THandle;
  Stream: THandleStream;
begin
  Result := AName;
  for N := 2 to 10000 do
  begin
    Dest := TPath.Combine(AFilesDir, Result);
    InfoPath := TPath.Combine(AInfoDir, Result + '.trashinfo');
    if not (PlatformIsLinkNode(Dest) or TFile.Exists(Dest) or
       TDirectory.Exists(Dest)) then
    begin
      H := FileCreate(InfoPath, fmExclusive, 420 {rw-r--r--});
      if H <> THandle(-1) then
      begin
        Stream := THandleStream.Create(H);
        try
          Stream.WriteBuffer(AInfo[0], Length(AInfo));
        finally
          Stream.Free;
          FileClose(H);
        end;
        Exit;
      end;
      if not TFile.Exists(InfoPath) then
        RaiseLastOSError;
    end;
    Result := AName + '.' + IntToStr(N);
  end;
  raise EInOutError.Create('No free name in the trash for ' + AName);
end;

procedure DeleteToRecycleBin(const APath: string; var AError: TVfsError;
  AOnProgress: TVfsProgressCallback; const ACancel: IJobCancelToken);
var
  Full, Root, FilesDir, InfoDir, Name, InfoPath, Dest: string;
  A, B: UTF8String;
begin
  Full := ExcludeTrailingPathDelimiter(TPath.GetFullPath(APath));
  Root := TrashDirectory;
  FilesDir := TPath.Combine(Root, 'files');
  InfoDir := TPath.Combine(Root, 'info');
  try
    ForceDirectories(FilesDir);
    ForceDirectories(InfoDir);
    Name := ClaimTrashName(FilesDir, InfoDir, ExtractFileName(Full),
      TEncoding.UTF8.GetBytes(
        '[Trash Info]'#10 +
        'Path=' + EncodeTrashPath(Full) + #10 +
        'DeletionDate=' + FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss', Now) + #10));
    InfoPath := TPath.Combine(InfoDir, Name + '.trashinfo');
    Dest := TPath.Combine(FilesDir, Name);
  except
    on E: Exception do
    begin
      AError := TVfsError.Make(vecIOError, E.Message, PathToFileUri(APath));
      Exit;
    end;
  end;
  A := UTF8String(Full);
  B := UTF8String(Dest);
  if c_rename(MarshaledAString(A), MarshaledAString(B)) <> 0 then
  begin
    TFile.Delete(InfoPath);
    AError := TVfsError.Make(vecIOError, SysErrorMessage(GetLastError),
      PathToFileUri(APath));
  end;
end;

end.

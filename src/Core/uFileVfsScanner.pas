unit uFileVfsScanner;

{ File VFS Directory Scanner: Isolates directory listing, wildcard filtering,
  and VFS entry assembly from uFileVfs.pas. }

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  uVfsTypes, uVfsUtils, uPlatformFileOps;

type
  /// <summary>Scanner for local disk filesystem directory structures.</summary>
  TFileVfsScanner = class
  public
    class function ScanDirectory(const APath: string; out AEntries: TArray<TVfsEntry>): Boolean;
  end;

implementation

class function TFileVfsScanner.ScanDirectory(const APath: string; out AEntries: TArray<TVfsEntry>): Boolean;
var
  List: TList<TVfsEntry>;
  Denied, Cancelled: Boolean;
  I: Integer;
  E: TVfsEntry;
  Prefix: string;
begin
  SetLength(AEntries, 0);
  if not TDirectory.Exists(APath) then
    Exit(False);

  List := TList<TVfsEntry>.Create;
  try
    if not PlatformCollectDirectoryEntries(APath, List, nil, Denied, Cancelled) then
      Exit(False);
    Prefix := IncludeTrailingPathDelimiter(APath);
    SetLength(AEntries, List.Count);
    for I := 0 to List.Count - 1 do
    begin
      E := List[I];
      E.TargetURI := PathToFileUri(Prefix + E.Name);
      if E.IsDirectory then
        E.Size := 0;
      AEntries[I] := E;
    end;
    Result := True;
  except
    Result := False;
  end;
  List.Free;
end;

end.

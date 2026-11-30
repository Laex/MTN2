unit uSourceStream;

{ A file read for its content. }

interface

uses
  System.SysUtils, System.Classes;

type
  /// <summary>TFileStream whose failed read raises. The RTL stream returns 0
  /// for it, the same as the end of the file, so a part of a file would pass
  /// for all of it after a bad sector or a lost connection.</summary>
  TSourceStream = class(TFileStream)
  public
    function Read(var Buffer; Count: Longint): Longint; override;
  end;

implementation

function TSourceStream.Read(var Buffer; Count: Longint): Longint;
begin
  Result := FileRead(Handle, Buffer, Count);
  if Result < 0 then
    raise EReadError.Create(SysErrorMessage(GetLastError));
end;

end.

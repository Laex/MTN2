unit uPackEach;

{***************************************************************************}
{ Packs every source item into its own ZIP archive (name.zip next to the    }
{ other results in one folder). An existing archive is never replaced: the  }
{ new one gets a free name (name (2).zip). Each archive is written under a  }
{ temporary name and renamed when complete, so a cancelled run leaves no    }
{ partial archive behind.                                                   }
{***************************************************************************}

interface

uses
  System.SysUtils;

type
  TPackEachCancelled = reference to function: Boolean;

/// <summary>Packs each path of ASources (file or folder) into its own ZIP in
/// ADestDir. ACreated receives the number of finished archives. Returns
/// False when cancelled; raises on I/O errors (archives finished before the
/// error stay).</summary>
function PackEachToZip(const ASources: TArray<string>; const ADestDir: string;
  const ACancelled: TPackEachCancelled; out ACreated: Integer): Boolean;

/// <summary>Free archive path for AItemName in ADestDir.</summary>
function PackEachTargetName(const ADestDir, AItemName: string): string;

implementation

uses
  System.Classes, System.IOUtils, System.Zip, uVfsTypes;

type
  ECancelled = class(Exception);

function PackEachTargetName(const ADestDir, AItemName: string): string;
var
  Base: string;
  N: Integer;
begin
  Base := TPath.Combine(ADestDir, AItemName);
  Result := Base + '.zip';
  N := 2;
  while TFile.Exists(Result) or TDirectory.Exists(Result) do
  begin
    Result := Format('%s (%d).zip', [Base, N]);
    Inc(N);
  end;
end;

procedure CheckCancel(const ACancelled: TPackEachCancelled);
begin
  if Assigned(ACancelled) and ACancelled() then
    raise ECancelled.Create('cancelled');
end;

// Raises on a folder that cannot be read: the archive would be without its
// files and pass for complete. A protected system folder that refuses stays
// empty.
procedure AddTree(AZip: TZipFile; const ALocal, AEntry: string; AProtected: Boolean;
  const ACancelled: TPackEachCancelled);
var
  SR: TSearchRec;
  Code: Integer;
  Full: string;

  procedure Fail;
  begin
    raise EInOutError.Create('Cannot read the folder ' + ALocal + ': ' +
      SysErrorMessage(Code));
  end;

begin
  CheckCancel(ACancelled);
  // The name would be opened without its final dot or space.
  if PathHasBlankEndedName(ALocal) then
    raise EInOutError.Create('A name ending in a dot or space cannot be packed: ' +
      ALocal);
  if not TDirectory.Exists(WinApiPath(ALocal)) then
  begin
    AZip.Add(WinApiPath(ALocal), AEntry);
    Exit;
  end;
  AZip.Add(WinApiPath(ALocal), AEntry + '/');
  Full := IncludeTrailingPathDelimiter(ALocal);
  Code := FindFirst(WinApiPath(Full + '*'), faAnyFile, SR);
  if Code <> 0 then
  begin
{$IFDEF MSWINDOWS}
    // The root of an empty volume has no '.' entry to find.
    if (Code = 2) or (Code = 18) or (AProtected and (Code = 5)) then
      Exit;
{$ENDIF}
    Fail;
  end;
  try
    repeat
      if (SR.Name <> '.') and (SR.Name <> '..') then
{$WARN SYMBOL_PLATFORM OFF}
        AddTree(AZip, Full + SR.Name, AEntry + '/' + SR.Name,
          SR.Attr and (faHidden or faSysFile) = (faHidden or faSysFile),
          ACancelled);
{$WARN SYMBOL_PLATFORM ON}
      Code := FindNext(SR);
    until Code <> 0;
{$IFDEF MSWINDOWS}
    if Code <> 18 then
      Fail;
{$ENDIF}
  finally
    FindClose(SR);
  end;
end;

function PackEachToZip(const ASources: TArray<string>; const ADestDir: string;
  const ACancelled: TPackEachCancelled; out ACreated: Integer): Boolean;
var
  Src, Item, Target, Tmp: string;
  Zip: TZipFile;
begin
  ACreated := 0;
  Result := True;
  for Src in ASources do
  begin
    if Assigned(ACancelled) and ACancelled() then
      Exit(False);
    Item := ExtractFileName(ExcludeTrailingPathDelimiter(Src));
    if TFile.Exists(WinApiPath(Src)) then
      Item := ChangeFileExt(Item, '');
    Target := PackEachTargetName(ADestDir, Item);
    Tmp := FreeSiblingPath(Target, '.tmp');
    try
      Zip := TZipFile.Create;
      try
        Zip.Open(Tmp, zmWrite);
        AddTree(Zip, Src, ExtractFileName(ExcludeTrailingPathDelimiter(Src)),
          False, ACancelled);
        Zip.Close;
      finally
        Zip.Free;
      end;
      TFile.Move(Tmp, Target);
      Inc(ACreated);
    except
      on ECancelled do
      begin
        if TFile.Exists(Tmp) then
          TFile.Delete(Tmp);
        Exit(False);
      end;
      on Exception do
      begin
        if TFile.Exists(Tmp) then
          TFile.Delete(Tmp);
        raise;
      end;
    end;
  end;
end;

end.

unit uVfsUtils;

{ VFS Common Utilities: Encapsulates path parsing, file mask matching,
  size formatting, URI scheme extraction, and numeric (natural) name compare. }

interface

uses
  System.SysUtils, System.Classes, System.Masks, System.IOUtils, uVfsTypes;

/// <summary>Reads the whole listing of the folder APath, '.' and '..' left
/// out. False when it could not be read to the end, with the reason in AError:
/// the items collected so far are not the folder's content. AError is not
/// touched on success.</summary>
function TryListFolder(const APath: string; out AItems: TArray<TSearchRec>;
  var AError: TVfsError): Boolean;

/// <summary>Case-insensitive compare that treats digit runs as numbers
/// (file2 &lt; file10). Text between the digit runs is compared as a whole
/// run in the user's locale, for every alphabet ("абрикос" &lt; "Яблоко",
/// "ёж" &lt; "жа"). Used by panel/VFS name sorting.</summary>
function CompareNaturalText(const Left, Right: string): Integer;

type
  TVfsUtils = class
  public
    class function MatchesMask(const AFileName, AMask: string): Boolean;
    class function FormatFileSize(ASize: Int64): string;
    class function ExtractScheme(const AURI: string): string;
    class function IsFileUri(const AURI: string): Boolean;
    class function CleanPathDelimiter(const APath: string): string;
  end;

/// <summary>A free path next to ADest, named ADest plus ASuffix (and a number
/// when that name is taken). '' when no free name was found.</summary>
function UnusedSiblingPath(const ADest, ASuffix: string): string;

/// <summary>True for the root of a volume: a drive root, a share root or the
/// POSIX root. A delete never runs on such a path.</summary>
function IsVolumeRootPath(const APath: string): Boolean;

/// <summary>Removes a file or a folder with its content; a link inside is
/// removed as a node, never followed. A missing path counts as removed.</summary>
function DeletePathTree(const APath: string): Boolean;

/// <summary>Makes AStaged become ADest. An existing ADest is moved aside
/// first and put back if AStaged cannot take its place, so a failed replace
/// does not leave ADest missing. AStaged is consumed on success.</summary>
function ReplacePathWith(const AStaged, ADest: string; out AError: string): Boolean;

/// <summary>Puts AStaged in the place of ADest. Folders merge, so what only
/// ADest holds stays; a file replaces a file; a file and a folder sharing a
/// name are refused. AStaged is consumed on success.</summary>
function MergeTreeInto(const AStaged, ADest: string; out AError: string): Boolean;

/// <summary>Writes ABytes as the content of APath, in place, so that links,
/// rights and extra streams stay. A copy of the previous content exists until
/// the new one is on the disk. Raises on failure, after putting the previous
/// content back; where that fails too, the message names the kept copy.</summary>
procedure RewriteFileSafely(const APath: string; const ABytes: TBytes);

/// <summary>Writes AText as the whole content of APath, with the encoding's
/// preamble, the same bytes TFile.WriteAllText would write. The previous
/// content stays until the new bytes are on disk; a failed write puts it
/// back and raises.</summary>
procedure WriteTextFileSafely(const APath, AText: string; AEncoding: TEncoding);

/// <summary>Shell program for an elevated write. $1 is a file that already
/// holds the new bytes, $2 is the target. An existing target is copied aside
/// first and put back when the write fails, so its owner and mode stay. A
/// new file is written under another name and renamed into place.</summary>
function ElevatedWriteScript: string;

/// <summary>Shell program for an elevated copy. $1 is the source, $2 the
/// destination, $3 is "p" when the source's mode and times are kept. An
/// existing file is copied aside before it is replaced and put back when
/// that fails. A new file is written under another name. A folder copied
/// into a folder does this for each file, and a file only the destination
/// holds stays.</summary>
function ElevatedCopyScript: string;

/// <summary>Shell program for an elevated move. $1 is the source, $2 the
/// destination. On one mount the name is renamed. Another mount, including
/// a second mount of the same disk, is written beside the destination and
/// renamed into place, and the source is removed only after that. A failed
/// move leaves both as they were.</summary>
function ElevatedMoveScript: string;

/// Asks the job's resolver what to do with a file that already exists at the
/// destination. Without a resolver nothing changes and the caller's overwrite
/// flag decides. Skip is reported as vecAlreadyExists, which CopyTree counts as
/// a skipped item and moves past.
procedure AskFileConflict(const ASrc: string; var ADst: string;
  ACancel: IJobCancelToken; var AOverwrite, AAppend: Boolean;
  var AError: TVfsError);

implementation

uses
  uPlatformInfo, uPlatformUpdate, uPlatformFileOps,
  uSourceStream;

function TryListFolder(const APath: string; out AItems: TArray<TSearchRec>;
  var AError: TVfsError): Boolean;
var
  SR: TSearchRec;
  Code, Failure, Count: Integer;
  Kind: TVfsErrorCode;
begin
  Count := 0;
  AItems := nil;
  Code := FindFirst(WinApiPath(SafeCombinePath(APath, '*')), faAnyFile, SR);
  try
    while Code = 0 do
    begin
      if (SR.Name <> '.') and (SR.Name <> '..') then
      begin
        if Count = Length(AItems) then
          SetLength(AItems, Count * 2 + 16);
        AItems[Count] := SR;
        Inc(Count);
      end;
      Code := FindNext(SR);
    end;
    Failure := PlatformScanFailure(Code);
  finally
    System.SysUtils.FindClose(SR);
  end;
  SetLength(AItems, Count);
  Result := Failure = 0;
  if Result then
    Exit;
  if PlatformSearchDenied(Failure) then
    Kind := vecAccessDenied
  else
    Kind := vecIOError;
  AError := TVfsError.Make(Kind, Format('Cannot read folder %s: %s',
    [APath, SysErrorMessage(Failure)]), PathToFileUri(APath));
end;

// One non-digit run of each name. Whole runs, never single chars mixed with
// an ASCII fast path: per-char "ASCII ordinal, else locale" is not
// transitive ("A" < "_" by code, "_" < U+2014 < "A" by locale) and would
// scramble the sort. SORT_STRINGSORT keeps '-' and '''' significant, so
// "a-b" and "ab" do not compare equal.
function CompareTextRun(const ALeft: string; ALeftStart, ALeftLen: Integer;
  const ARight: string; ARightStart, ARightLen: Integer): Integer;
begin
  if (ALeftLen = 0) or (ARightLen = 0) then
    Exit(Ord(ALeftLen > 0) - Ord(ARightLen > 0));
  Result := PlatformCompareTextRun(ALeft, ALeftStart, ALeftLen, ARight, ARightStart,
    ARightLen);
end;

function CompareNaturalText(const Left, Right: string): Integer;
var
  IL, IR, LenL, LenR: Integer;
  ZerosL, ZerosR, DigitsL, DigitsR, PL, PR: Integer;

  function IsDigit(C: Char): Boolean; inline;
  begin
    Result := (C >= '0') and (C <= '9');
  end;

begin
  if Left = Right then
    Exit(0);
  IL := 1;
  IR := 1;
  LenL := Length(Left);
  LenR := Length(Right);
  while (IL <= LenL) and (IR <= LenR) do
  begin
    if IsDigit(Left[IL]) and IsDigit(Right[IR]) then
    begin
      ZerosL := 0;
      while (IL <= LenL) and (Left[IL] = '0') do
      begin
        Inc(IL);
        Inc(ZerosL);
      end;
      ZerosR := 0;
      while (IR <= LenR) and (Right[IR] = '0') do
      begin
        Inc(IR);
        Inc(ZerosR);
      end;
      PL := IL;
      while (IL <= LenL) and IsDigit(Left[IL]) do
        Inc(IL);
      DigitsL := IL - PL;
      PR := IR;
      while (IR <= LenR) and IsDigit(Right[IR]) do
        Inc(IR);
      DigitsR := IR - PR;
      if DigitsL <> DigitsR then
      begin
        if DigitsL < DigitsR then
          Exit(-1);
        Exit(1);
      end;
      while PL < IL do
      begin
        if Left[PL] <> Right[PR] then
        begin
          if Left[PL] < Right[PR] then
            Exit(-1);
          Exit(1);
        end;
        Inc(PL);
        Inc(PR);
      end;
      if ZerosL <> ZerosR then
      begin
        if ZerosL < ZerosR then
          Exit(-1);
        Exit(1);
      end;
    end
    else
    begin
      // Text up to the next digit on each side (empty on the side that is
      // already at a digit: digits sort before text).
      PL := IL;
      while (IL <= LenL) and not IsDigit(Left[IL]) do
        Inc(IL);
      PR := IR;
      while (IR <= LenR) and not IsDigit(Right[IR]) do
        Inc(IR);
      Result := CompareTextRun(Left, PL, IL - PL, Right, PR, IR - PR);
      if Result <> 0 then
        Exit;
    end;
  end;
  if IL <= LenL then
    Result := 1
  else if IR <= LenR then
    Result := -1
  else
    Result := 0;
end;

class function TVfsUtils.MatchesMask(const AFileName, AMask: string): Boolean;
var
  LMask: string;
begin
  if (AMask = '') or (AMask = '*') or (AMask = '*.*') then
    Exit(True);

  LMask := AMask;
  try
    Result := System.Masks.MatchesMask(AFileName, LMask);
  except
    Result := False;
  end;
end;

class function TVfsUtils.FormatFileSize(ASize: Int64): string;
begin
  if ASize < 1024 then
    Result := Format('%d B', [ASize])
  else if ASize < 1024 * 1024 then
    Result := Format('%.1f KB', [ASize / 1024])
  else if ASize < 1024 * 1024 * 1024 then
    Result := Format('%.1f MB', [ASize / (1024 * 1024)])
  else
    Result := Format('%.2f GB', [ASize / (1024 * 1024 * 1024)]);
end;

class function TVfsUtils.ExtractScheme(const AURI: string): string;
var
  LPos: Integer;
begin
  LPos := Pos('://', AURI);
  if LPos > 0 then
    Result := Copy(AURI, 1, LPos - 1).ToLower
  else
    Result := '';
end;

class function TVfsUtils.IsFileUri(const AURI: string): Boolean;
begin
  Result := AURI.StartsWith('file://', True);
end;

class function TVfsUtils.CleanPathDelimiter(const APath: string): string;
begin
  Result := ExcludeTrailingPathDelimiter(APath);
end;

function PathIsPresent(const APath: string): Boolean;
begin
  Result := (APath <> '') and (TFile.Exists(WinApiPath(APath)) or
    TDirectory.Exists(WinApiPath(APath)));
end;

function UnusedSiblingPath(const ADest, ASuffix: string): string;
var
  N: Integer;
begin
  Result := ADest + ASuffix;
  N := 0;
  while PathIsPresent(Result) do
  begin
    Inc(N);
    if N > 1000 then
      Exit('');
    Result := ADest + ASuffix + IntToStr(N);
  end;
end;

function IsVolumeRootPath(const APath: string): Boolean;
var
  P: string;
begin
  P := ExcludeTrailingPathDelimiter(APath);
  Result := (P = '') or SameText(ExtractFileDrive(P), P);
end;

// Removes APath and everything under it. A link is removed as a single node:
// the folder it points at is never entered.
function RemoveTreeNode(const APath: string): Boolean;
var
  SR: TSearchRec;
  Code: Integer;
  Err: TVfsError;
begin
  if PlatformIsLinkNode(APath) then
    Exit(PlatformDeleteNode(APath, False, Err));
  if not LocalPathIsDirectory(APath) then
    Exit(PlatformDeleteNode(APath, False, Err));
  Result := True;
  Code := FindFirst(WinApiPath(SafeCombinePath(APath, '*')), faAnyFile, SR);
  try
    while Code = 0 do
    begin
      if (SR.Name <> '.') and (SR.Name <> '..') and
         not RemoveTreeNode(SafeCombinePath(APath, SR.Name)) then
        Result := False;
      Code := FindNext(SR);
    end;
  finally
    System.SysUtils.FindClose(SR);
  end;
  if Result then
    Result := PlatformDeleteNode(APath, True, Err);
end;

function DeletePathTree(const APath: string): Boolean;
begin
  Result := True;
  if (APath = '') or not (PathIsPresent(APath) or PlatformIsLinkNode(APath)) then
    Exit;
  try
    Result := RemoveTreeNode(APath);
  except
    Result := False;
  end;
end;

function ReplacePathWith(const AStaged, ADest: string; out AError: string): Boolean;
var
  Hold, MoveError: string;
begin
  AError := '';
  if not PathIsPresent(ADest) then
    Exit(PlatformMoveFile(AStaged, ADest, False, AError));
  // Move the current occupant aside before the staged path takes the name.
  // Deleting it first would lose it when the following rename fails.
  Hold := UnusedSiblingPath(ADest, '.mtnhold');
  if Hold = '' then
  begin
    AError := 'Cannot make room to replace the destination';
    Exit(False);
  end;
  if not PlatformMoveFile(ADest, Hold, False, AError) then
    Exit(False);
  if not PlatformMoveFile(AStaged, ADest, False, MoveError) then
  begin
    AError := MoveError;
    if not PlatformMoveFile(Hold, ADest, False, MoveError) then
      AError := AError + '; restore failed: ' + MoveError;
    Exit(False);
  end;
  DeletePathTree(Hold);
  Result := True;
end;

function MergeTreeInto(const AStaged, ADest: string; out AError: string): Boolean;
var
  Items: TArray<TSearchRec>;
  SR: TSearchRec;
  Err: TVfsError;
  StagedIsDir: Boolean;
begin
  AError := '';
  if not PathIsPresent(ADest) then
    Exit(ReplacePathWith(AStaged, ADest, AError));
  StagedIsDir := LocalPathIsDirectory(AStaged) and not PlatformIsLinkNode(AStaged);
  if StagedIsDir <> LocalPathIsDirectory(ADest) then
  begin
    AError := 'A file and a folder share the name ' + ADest;
    Exit(False);
  end;
  if not StagedIsDir then
    Exit(ReplacePathWith(AStaged, ADest, AError));
  Err := TVfsError.Ok;
  if not TryListFolder(AStaged, Items, Err) then
  begin
    AError := Err.Message;
    Exit(False);
  end;
  for SR in Items do
    if not MergeTreeInto(SafeCombinePath(AStaged, SR.Name),
      SafeCombinePath(ADest, SR.Name), AError) then
      Exit(False);
  Result := PlatformDeleteNode(AStaged, True, Err);
  if not Result then
    AError := Err.Message;
end;

procedure FlushStream(AStream: THandleStream);
begin
  if not PlatformFlushFile(AStream.Handle) then
    RaiseLastOSError;
end;

// Opens an existing file without recreating it. The room a longer content
// needs is taken first, so a full disk fails with the content untouched.
function OpenForRewrite(const APath: string; ANewSize: Int64): TFileStream;
begin
  if not TFile.Exists(WinApiPath(APath)) then
    Exit(TFileStream.Create(WinApiPath(APath), fmCreate));
  Result := TFileStream.Create(WinApiPath(APath), fmOpenReadWrite or fmShareDenyWrite);
  try
    if ANewSize > Result.Size then
      Result.Size := ANewSize;
    Result.Position := 0;
  except
    Result.Free;
    raise;
  end;
end;

procedure CopyContent(const AFrom, ATo: string);
var
  Source, Dest: TFileStream;
begin
  Source := TSourceStream.Create(WinApiPath(AFrom), fmOpenRead or fmShareDenyNone);
  try
    Dest := OpenForRewrite(ATo, Source.Size);
    try
      if Source.Size > 0 then
        Dest.CopyFrom(Source, 0);
      Dest.Size := Source.Size;
      FlushStream(Dest);
    finally
      Dest.Free;
    end;
  finally
    Source.Free;
  end;
end;

// Beside the file, or in the temp folder when the folder takes no new files.
function MakeSafetyCopy(const APath: string): string;
var
  Name: string;
begin
  Name := '.mtn2-backup-' + TPath.GetGUIDFileName(False);
  Result := APath + Name;
  try
    CopyContent(APath, Result);
  except
    System.SysUtils.DeleteFile(WinApiPath(Result));
    Result := TPath.Combine(TPath.GetTempPath, ExtractFileName(APath) + Name);
    try
      CopyContent(APath, Result);
    except
      System.SysUtils.DeleteFile(WinApiPath(Result));
      raise;
    end;
  end;
end;

procedure RewriteFileSafely(const APath: string; const ABytes: TBytes);
var
  Backup: string;
  Stream: TFileStream;
begin
  Backup := '';
  if TFile.Exists(WinApiPath(APath)) and (TFile.GetSize(WinApiPath(APath)) > 0) then
    Backup := MakeSafetyCopy(APath);
  try
    Stream := OpenForRewrite(APath, Length(ABytes));
    try
      if Length(ABytes) > 0 then
        Stream.WriteBuffer(ABytes[0], Length(ABytes));
      Stream.Size := Length(ABytes);
      FlushStream(Stream);
    finally
      Stream.Free;
    end;
  except
    on E: Exception do
    begin
      if Backup <> '' then
      begin
        try
          CopyContent(Backup, APath);
        except
          raise EInOutError.CreateFmt(
            '%s. The file could not be restored; its previous content is in %s',
            [E.Message, Backup]);
        end;
        System.SysUtils.DeleteFile(WinApiPath(Backup));
      end;
      raise;
    end;
  end;
  if Backup <> '' then
    System.SysUtils.DeleteFile(WinApiPath(Backup));
end;

procedure WriteTextFileSafely(const APath, AText: string; AEncoding: TEncoding);
var
  Preamble, Encoded, Bytes: TBytes;
begin
  if AEncoding = nil then
    AEncoding := TEncoding.UTF8;
  Preamble := AEncoding.GetPreamble;
  Encoded := AEncoding.GetBytes(AText);
  SetLength(Bytes, Length(Preamble) + Length(Encoded));
  if Length(Preamble) > 0 then
    Move(Preamble[0], Bytes[0], Length(Preamble));
  if Length(Encoded) > 0 then
    Move(Encoded[0], Bytes[Length(Preamble)], Length(Encoded));
  RewriteFileSafely(APath, Bytes);
end;

function ElevatedWriteScript: string;
begin
  // status is taken from cat itself. The status of "if" would be success
  // when the write failed and its branch was skipped.
  Result :=
    'if [ -f "$2" ] || [ -L "$2" ]; then ' +
    'bak="$2.mtn-bak-$$"; rm -f -- "$bak" || exit $?; ' +
    'cat "$2" > "$bak" || { status=$?; rm -f -- "$bak"; exit "$status"; }; ' +
    'cat "$1" > "$2"; status=$?; ' +
    'if [ "$status" -eq 0 ]; then rm -f -- "$bak"; exit 0; fi; ' +
    'if cat "$bak" > "$2"; then rm -f -- "$bak"; exit "$status"; fi; ' +
    'echo "the previous file is at $bak" >&2; exit "$status"; ' +
    'elif [ -e "$2" ]; then echo "Not a file" >&2; exit 1; ' +
    'else tmp="$2.mtn-new-$$"; rm -f -- "$tmp" || exit $?; ' +
    'cat "$1" > "$tmp" && mv -f -- "$tmp" "$2"; status=$?; ' +
    'rm -f -- "$tmp"; exit "$status"; fi';
end;

function ElevatedCopyScript: string;
begin
  // cp onto an existing file empties it first. The copy aside is what a
  // failed cp puts back. A folder is staged inside the destination so a
  // stopped copy does not leave a fragment under a real name.
  Result :=
    'src="$1"; dest="$2"; pres="$3"; ' +
    'if [ -d "$src" ] && [ -d "$dest" ]; then ' +
    'stage="$dest/.mtn-new-$$"; rm -rf -- "$stage" || exit $?; ' +
    'mkdir -- "$stage" || exit $?; ' +
    'if [ "$pres" = p ]; then cp -r -T -p -f -- "$src" "$stage"; ' +
    'else cp -r -T -f -- "$src" "$stage"; fi; status=$?; ' +
    'if [ "$status" -ne 0 ]; then rm -rf -- "$stage"; exit "$status"; fi; ' +
    'find "$stage" -mindepth 1 -type d -exec sh -c ' +
    '''mkdir -p -- "$2/${1#"$3"/}"'' _ {} "$dest" "$stage" \; && ' +
    'find "$stage" -mindepth 1 ! -type d -exec sh -c ' +
    '''to="$2/${1#"$3"/}"; ' +
    'if [ -d "$to" ] && [ ! -L "$to" ]; then echo "Not the same kind" >&2; exit 1; fi; ' +
    'if [ -e "$to" ] || [ -L "$to" ]; then ' +
    'bak="$to.mtn-bak-$$"; rm -f -- "$bak" || exit $?; link=; ' +
    'if [ -L "$to" ]; then link=1; cat "$to" > "$bak"; else cp -a -- "$to" "$bak"; fi; ' +
    'st=$?; if [ "$st" -ne 0 ]; then rm -f -- "$bak"; exit "$st"; fi; ' +
    'if [ "$4" = p ]; then cp -p -f -- "$1" "$to"; else cp -f -- "$1" "$to"; fi; st=$?; ' +
    'if [ "$st" -eq 0 ]; then rm -f -- "$bak"; exit 0; fi; ' +
    'if [ -n "$link" ]; then cat "$bak" > "$to"; else cp -a -- "$bak" "$to"; fi; ' +
    'if [ $? -eq 0 ]; then rm -f -- "$bak"; exit "$st"; fi; ' +
    'echo "the previous file is at $bak" >&2; exit "$st"; ' +
    'else mv -f -- "$1" "$to"; fi'' _ {} "$dest" "$stage" "$pres" \;; ' +
    'status=$?; rm -rf -- "$stage"; exit "$status"; ' +
    'elif [ -e "$dest" ] && { [ -d "$src" ] || [ -d "$dest" ]; }; then ' +
    'echo "Not the same kind" >&2; exit 1; ' +
    'elif [ -f "$dest" ] || [ -L "$dest" ]; then ' +
    'bak="$dest.mtn-bak-$$"; rm -f -- "$bak" || exit $?; link=; ' +
    'if [ -L "$dest" ]; then link=1; cat "$dest" > "$bak"; else cp -a -- "$dest" "$bak"; fi; ' +
    'status=$?; if [ "$status" -ne 0 ]; then rm -f -- "$bak"; exit "$status"; fi; ' +
    'if [ "$pres" = p ]; then cp -r -T -p -f -- "$src" "$dest"; ' +
    'else cp -r -T -f -- "$src" "$dest"; fi; status=$?; ' +
    'if [ "$status" -eq 0 ]; then rm -f -- "$bak"; exit 0; fi; ' +
    'if [ -n "$link" ]; then cat "$bak" > "$dest"; else cp -a -- "$bak" "$dest"; fi; ' +
    'if [ $? -eq 0 ]; then rm -f -- "$bak"; else echo "the previous file is at $bak" >&2; fi; ' +
    'exit "$status"; ' +
    'elif [ -e "$dest" ]; then echo "Not a file" >&2; exit 1; ' +
    'else tmp="$dest.mtn-new-$$"; rm -rf -- "$tmp" || exit $?; ' +
    'if [ "$pres" = p ]; then cp -r -T -p -f -- "$src" "$tmp"; ' +
    'else cp -r -T -f -- "$src" "$tmp"; fi; status=$?; ' +
    'if [ "$status" -ne 0 ]; then rm -rf -- "$tmp"; exit "$status"; fi; ' +
    'mv -f -T -- "$tmp" "$dest"; status=$?; ' +
    'if [ "$status" -ne 0 ]; then rm -rf -- "$tmp"; fi; exit "$status"; fi';
end;

function ElevatedMoveScript: string;
begin
  // mv copies when rename is refused, and that copy can empty an existing
  // file. Two mounts of one filesystem share a device id, so a hard link
  // between the directories is the check. A cross-device failure writes
  // beside the destination and renames into place. The source is removed
  // only after that rename. A new name takes the device of the directory
  // it will be created in, following a link.
  Result :=
    'src="$1"; dest="$2"; ' +
    'if [ -d "$dest" ] && [ ! -L "$dest" ]; then ' +
    'if [ ! -d "$src" ] || [ -L "$src" ]; then echo "Not the same kind" >&2; exit 1; fi; ' +
    'if [ -n "$(find "$dest" -mindepth 1 -print -quit)" ]; then ' +
    'echo "Directory not empty" >&2; exit 1; fi; fi; ' +
    'srcdev=$(stat -c %d -- "$src") || exit $?; ' +
    'srcmnt=$(stat -c %m -- "$src") || exit $?; ' +
    'if [ -e "$dest" ] || [ -L "$dest" ]; then ' +
    'destdev=$(stat -c %d -- "$dest") || exit $?; ' +
    'destmnt=$(stat -c %m -- "$dest") || exit $?; ' +
    'else parent=$(dirname -- "$dest"); ' +
    'destdev=$(stat -L -c %d -- "$parent") || exit $?; ' +
    'destmnt=$(stat -L -c %m -- "$parent") || exit $?; fi; ' +
    'cross=0; ' +
    'if [ "$srcdev" != "$destdev" ] || [ "$srcmnt" != "$destmnt" ]; then cross=1; ' +
    'else probesrc=$(mktemp -- "$(dirname -- "$src")/.mtn-probe-XXXXXX"); ' +
    'if [ "$probesrc" != "" ]; then ' +
    'probedst=$(mktemp -u -- "$(dirname -- "$dest")/.mtn-probe-XXXXXX"); ' +
    'err=$(LC_ALL=C ln -- "$probesrc" "$probedst" 2>&1); st=$?; ' +
    'rm -f -- "$probesrc"; if [ "$st" -eq 0 ]; then rm -f -- "$probedst"; fi; ' +
    'if [ "$st" -ne 0 ]; then case "$err" in *cross-device*) cross=1 ;; esac; fi; fi; fi; ' +
    'if [ "$cross" -eq 0 ]; then mv -f -T -- "$src" "$dest"; exit $?; fi; ' +
    'tmp="$dest.mtn-new-$$"; rm -rf -- "$tmp" || exit $?; ' +
    'cp -a -- "$src" "$tmp"; status=$?; ' +
    'if [ "$status" -ne 0 ]; then rm -rf -- "$tmp"; exit "$status"; fi; ' +
    'mv -f -T -- "$tmp" "$dest"; status=$?; ' +
    'if [ "$status" -ne 0 ]; then rm -rf -- "$tmp"; exit "$status"; fi; ' +
    'rm -rf -- "$src"; exit $?';
end;

procedure AskFileConflict(const ASrc: string; var ADst: string;
  ACancel: IJobCancelToken; var AOverwrite, AAppend: Boolean;
  var AError: TVfsError);
var
  Resolver: TVfsConflictResolver;
  NewDst: string;
begin
  Resolver := JobConflictResolver(ACancel);
  if not Assigned(Resolver) then
    Exit;
  while TFile.Exists(WinApiPath(ADst)) or TDirectory.Exists(WinApiPath(ADst)) do
  begin
    if JobCancelRequested(ACancel) then
    begin
      AError := TVfsError.Make(vecCancelled, 'Cancelled', PathToFileUri(ASrc));
      Exit;
    end;
    NewDst := '';
    case Resolver(ASrc, ADst, NewDst) of
      vcaOverwrite:
        begin
          AOverwrite := True;
          Exit;
        end;
      vcaAppend:
        begin
          AAppend := TFile.Exists(WinApiPath(ADst));
          AOverwrite := not AAppend;
          Exit;
        end;
      vcaSkip:
        begin
          AError := TVfsError.Make(vecAlreadyExists, 'Destination already exists',
            PathToFileUri(ADst));
          Exit;
        end;
      vcaRename:
        if NewDst <> '' then
          ADst := NewDst
        else
        begin
          AError := TVfsError.Make(vecCancelled, 'Cancelled', PathToFileUri(ASrc));
          Exit;
        end;
    else
      AError := TVfsError.Make(vecCancelled, 'Cancelled', PathToFileUri(ASrc));
      Exit;
    end;
  end;
end;

end.

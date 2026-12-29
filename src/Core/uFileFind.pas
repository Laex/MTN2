unit uFileFind;

{ Async file-name / content search. Walks the local filesystem off
  the UI thread and reports progress / results via TThread.Queue. }

interface

uses
  System.SysUtils, System.Classes, System.Masks, System.Generics.Collections,
  uVfsTypes, uTextEncoding;

const
  cFindMaxResults = 50000;
  cFindMaxContentBytes = 4 * 1024 * 1024;

type
  /// <summary>Turns the files of some extensions (docx, pdf, ...) into text so a
  /// content search can look inside them. Extract runs on the walk thread.</summary>
  ITextExtractor = interface
    function Serves(const AExt: string): Boolean;
    function Extract(const APath: string; out AText: string): Boolean;
  end;

  TFindScope = (fscCurrent, fscCurrentOnly, fscRoot, fscLocal, fscFixed,
    fscPath, fscDrives, fscFolders, fscPanels, fscResults, fscSelection);

  TFindArea = record
    Scope: TFindScope;
    Paths, ExcludeDirs, Depth: string;
    Inverse: Boolean;
    OtherRoot: string;
    Previous: TArray<string>;
  end;

  TFindOptions = record
    Area: TFindArea;
    Roots: TArray<string>;
    MaxDepth: Integer; // -1 permits any depth.
    RootPath: string;
    SelectedNames: TArray<string>; // Empty includes all root entries.
    Mask: string;              // one or several masks: *.pas;*.dfm
    ContainingText: string;    // empty = name/mask only
    Subdirs: Boolean;
    CaseSensitive: Boolean;
    WholeWords: Boolean;
    SearchFolders: Boolean;    // include matching directories in results
    UseRegex: Boolean;         // ContainingText is a regex pattern, not plain text
    ForceEncoding: Boolean;    // False = detect the encoding of each file
    Encoding: TTextFileEncoding; // used when ForceEncoding
    SearchArchives: Boolean;   // also look at the files inside archives
    BuiltInOnly: Boolean;      // do not hand the search to a service provider
    /// <summary>Plugin id of the provider that lists the files by name (the first stage);
    /// '' = the best one. Without a text to look for it is the provider of the whole search.</summary>
    Engine: string;
    /// <summary>Plugin id of the provider that looks for the text (the second stage, or the
    /// whole search when no first stage runs); '' = the best one.</summary>
    ContentEngine: string;
    /// <summary>The names are listed by the built-in walk, not by a provider.</summary>
    NameBuiltIn: Boolean;
    /// <summary>The text is looked for by the built-in code, not by a provider.</summary>
    ContentBuiltIn: Boolean;
    TextExtract: ITextExtractor; // nil = every file is read as it is
    OnlyExtractable: Boolean;  // look only at the files TextExtract serves
    HexBytes: string;          // byte sequence ("4D 5A ?? 90") the file must contain; empty = none
    MinSize: Int64;            // bytes; -1 = no lower bound (files only)
    MaxSize: Int64;            // bytes; -1 = no upper bound (files only)
    ModifiedFrom: TDateTime;   // 0 = no lower bound
    ModifiedTo: TDateTime;     // 0 = no upper bound
    RequireAttr: Integer;      // fa* bits an entry must all have; 0 = any
    ForbidAttr: Integer;       // fa* bits an entry must not have; 0 = any
    MaxResults: Integer;       // 0 = cFindMaxResults
  end;

  // Masks compiled once for a whole folder. Creating a mask per file
  // stalls a search, a filter or a selection on a large folder.
  TNameMaskSet = class
  private
    FMatchAll: Boolean;
    FExts: TDictionary<string, Boolean>;
    FMasks: TArray<string>;
    FItems: TArray<TMask>;
    FBuilt: TArray<Boolean>;
  public
    constructor Create(const AMasks: TArray<string>);
    destructor Destroy; override;
    function Matches(const AName: string): Boolean;
  end;

  /// <summary>One attribute of the Find dialog: ignored, required to be clear,
  /// or required to be set. The ordinals are the dialog's tri-state values.</summary>
  TFindAttrState = (fasAny, fasClear, fasSet);

  /// <summary>The filter fields of the Find dialog as typed: sizes such as
  /// "10", "512K", "1.5M", dates in the locale's short format, optionally with
  /// a time.</summary>
  TFindFilterText = record
    SizeMin, SizeMax, DateFrom, DateTo: string;
    AttrReadOnly, AttrHidden, AttrSystem, AttrArchive: TFindAttrState;
  end;

  /// <summary>Dialog fields that feed a find walk before FindFilesAsync.</summary>
  TFindWalkCriteria = record
    Area: TFindArea;
    Mask, RootPath, ContainingText, HexText: string;
    SelectedNames: TArray<string>;
    Filters: TFindFilterText;
    Subdirs, CaseSensitive, WholeWords, SearchFolders, UseRegex,
      SearchArchives, HexMode, BuiltInOnly: Boolean;
    /// <summary>Plugin id of the provider the user chose for listing the files, and for
    /// looking for the text; '' = the best one. See TFindOptions.</summary>
    Engine, ContentEngine: string;
    NameBuiltIn, ContentBuiltIn: Boolean;
    /// <summary>0 = detect per file; n = TextEncodingListItems[n - 1].</summary>
    EncodingIdx: Integer;
  end;

  /// <summary>One search hit. Line/Snippet are 0/'' unless ContainingText was
  /// set - then they point at the first matching line (1-based).</summary>
  TFindHitState = (fhsSame, fhsChanged, fhsMissing, fhsUnknown);
  TFindHit = record
    FileIdentity: string;
    Path: string;
    Line: Integer;
    Snippet: string;
    /// <summary>Size, times and attribute flags the walk already read, so
    /// listing the results touches no disk (HasEntry; Name and the match
    /// fields are filled by the listing).</summary>
    Entry: TVfsEntry;
    HasEntry: Boolean;
  end;

  TFindProgressCallback = reference to procedure(AFoundCount: Integer;
    const ACurrentDir: string);
  /// <summary>ATruncated: more matches existed than MaxResults allows.</summary>
  TFindDoneCallback = reference to procedure(const AHits: TArray<TFindHit>;
    const AError: TVfsError; ATruncated: Boolean);
  /// <summary>The hits found since the previous call, in discovery order.</summary>
  TFindHitsCallback = reference to procedure(const ANewHits: TArray<TFindHit>);

function DefaultFindOptions(const ARootPath, AMask: string;
  ASubdirs: Boolean = True): TFindOptions;

/// <summary>Normalizes mask/root and builds TFindOptions. False with AError
/// when the path is empty or hex/regex/size/date filters cannot be read.</summary>
function TryPrepareFindWalk(const ACriteria: TFindWalkCriteria;
  out ANormalizedRoot, ANormalizedMask: string; out AOpts: TFindOptions;
  out AError: string): Boolean;

/// <summary>A size with an optional K, M, G or T suffix (powers of 1024, a
/// trailing B allowed); '' gives True with -1 (no bound).</summary>
function TryParseFindSize(const AText: string; out ABytes: Int64): Boolean;
/// <summary>A date (locale short format) with an optional time; '' gives True
/// with 0. A leading weekday, as in a short format that prints one, is
/// ignored. A date without a time is the start of that day, or its last
/// moment when AEndOfDay.</summary>
function TryParseFindDate(const AText: string; AEndOfDay: Boolean;
  out ATime: TDateTime): Boolean;
/// <summary>Copies the typed filters into AOptions; False with AError naming
/// the field that cannot be read.</summary>
function ApplyFindFilterText(var AOptions: TFindOptions;
  const AText: TFindFilterText; out AError: string): Boolean;
/// <summary>True when an entry passes the size, date and attribute filters.
/// Size bounds do not apply to folders, and a folder is dropped while one is
/// set.</summary>
function FindEntryPassesFilters(const AOptions: TFindOptions; AIsDir: Boolean;
  ASize: Int64; AModified: TDateTime; AAttr: Integer): Boolean;

/// <summary>Split `*.pas;*.dfm` / comma-separated masks (empty -> `*.*`). A part
/// written @Name stands for the masks of that mask group (see uMaskGroups); an
/// unknown group stays a literal mask.</summary>
function SplitMasks(const AMask: string): TArray<string>;
/// <summary>True if AName matches any mask from SplitMasks / System.Masks.</summary>
function NameMatchesAnyMask(const AName: string;
  const AMasks: TArray<string>): Boolean;
/// <summary>Compiles APattern as a regex just to check it's well-formed;
/// AError carries the exception message on failure. Call before starting an
/// AUseRegex search so a bad pattern is reported instantly instead of
/// failing file-by-file mid-walk.</summary>
function ValidateRegexPattern(const APattern: string; out AError: string): Boolean;

/// <summary>Reads a byte sequence typed as hex: pairs of digits, optionally
/// separated by spaces or commas and prefixed with 0x; "??" matches any byte.
/// Each APattern item is 0..255, or -1 for "??". AError says what is wrong.</summary>
function TryParseHexPattern(const AText: string; out APattern: TArray<Integer>;
  out AError: string): Boolean;

/// <summary>The UTF-8 bytes of AText as hex pairs ("48 65 6C").</summary>
function TextToHexString(const AText: string): string;

/// <summary>The text AHex spells when it is plain UTF-8 without "??"; False
/// for anything else (odd digits, wildcards, bytes that are not UTF-8).</summary>
function TryHexToText(const AHex: string; out AText: string): Boolean;

/// <summary>Applies an edit of the hex field. AOld is the field as last shown
/// (pairs of digits separated by single spaces), ANew what the edit left and
/// ACursor the caret in it (0-based, as in the input line). The result is
/// again pairs of upper-case digits; the spaces are not editable. A digit
/// typed over an existing digit replaces it. At a space it inserts a new
/// byte (the other nibble is 0, "?" for a wildcard); typed at
/// the end it appends a digit. Deleting one digit of a byte turns it into 0
/// (the bytes after it keep their pairing); a byte that becomes 00 is removed,
/// as is a lone digit at the end. Deleting a space does nothing.</summary>
procedure EditHexField(const AOld, ANew: string; ACursor: Integer;
  out AText: string; out ACursor2: Integer);

/// <summary>Scans the whole file in pieces for APattern; AOffset is the
/// position of the first match.</summary>
function FileHexMatch(const APath: string; const APattern: TArray<Integer>;
  out AOffset: Int64; AInverse: Boolean = False): Boolean;

/// <summary>Whether one file passes the content conditions (text and/or hex
/// bytes); ALine / ASnippet describe the first hit. No condition matches
/// every file.</summary>
function FindContentMatch(const AFilePath: string; const AOptions: TFindOptions;
  out ALine: Integer; out ASnippet: string): Boolean;

/// <summary>The same test on content already in memory (a file inside an
/// archive).</summary>
function FindBytesMatch(const ABytes: TBytes; const AOptions: TFindOptions;
  out ALine: Integer; out ASnippet: string): Boolean;

/// <summary>True when the options ask for a text or byte condition on the
/// content of a file.</summary>
function FindNeedsContent(const AOptions: TFindOptions): Boolean;

/// <summary>AOnHits, when given, receives the hits while the walk runs: the
/// first one at once, later ones in batches. Every hit is delivered before
/// AOnDone, which still carries the complete list.</summary>
procedure FindFilesAsync(const AOptions: TFindOptions; ACancel: IJobCancelToken;
  AOnProgress: TFindProgressCallback; AOnDone: TFindDoneCallback;
  AOnHits: TFindHitsCallback = nil);

function CompareFindHits(const Saved, Current: TFindHit): TFindHitState;
function ReadFindHit(const APath: string; out Hit: TFindHit): TFindHitState;

implementation

uses
  System.IOUtils, System.Math,
  System.RegularExpressions, uPlatformFileOps, uFindArchive, uMaskGroups,
  uSourceStream, uDriveInfo, uStrings;

function DefaultFindOptions(const ARootPath, AMask: string;
  ASubdirs: Boolean): TFindOptions;
begin
  Result.Area := Default(TFindArea);
  Result.Roots := nil;
  Result.MaxDepth := -1;
  Result.RootPath := ARootPath;
  Result.SelectedNames := nil;
  Result.Mask := AMask;
  Result.ContainingText := '';
  Result.Subdirs := ASubdirs;
  Result.CaseSensitive := False;
  Result.WholeWords := False;
  Result.SearchFolders := False;
  Result.UseRegex := False;
  Result.ForceEncoding := False;
  Result.Encoding := tfeUtf8;
  Result.SearchArchives := False;
  Result.BuiltInOnly := False;
  Result.Engine := '';
  Result.ContentEngine := '';
  Result.NameBuiltIn := False;
  Result.ContentBuiltIn := False;
  Result.TextExtract := nil;
  Result.OnlyExtractable := False;
  Result.HexBytes := '';
  Result.MinSize := -1;
  Result.MaxSize := -1;
  Result.ModifiedFrom := 0;
  Result.ModifiedTo := 0;
  Result.MaxResults := 0;
  Result.RequireAttr := 0;
  Result.ForbidAttr := 0;
end;

function PrepareArea(var O: TFindOptions; out AError: string): Boolean;

  procedure AddRoot(const APath: string);
  var
    Path, Existing: string;
  begin
    Path := APath.Trim.DeQuotedString('"');
    if Path = '' then
      Exit;
    try
      Path := IncludeTrailingPathDelimiter(TPath.GetFullPath(Path));
    except
      Exit;
    end;
    for Existing in O.Roots do
      if SameFileName(Path, Existing) then
        Exit;
    O.Roots := O.Roots + [Path];
  end;

var
  P: string;
begin
  Result := False;
  if not (O.Area.Scope in [fscCurrentOnly, fscPath]) and
     (Trim(O.Area.Depth) <> '') and
     (not TryStrToInt(Trim(O.Area.Depth), O.MaxDepth) or (O.MaxDepth < 0)) then
  begin
    AError := T('ui.search.badDepth', 'Depth must be a non-negative integer');
    Exit;
  end;
  if O.Area.Scope in [fscCurrentOnly, fscPath] then
    O.Subdirs := False;
  case O.Area.Scope of
    fscCurrent, fscCurrentOnly: Exit(True);
    fscSelection:
      if Length(O.SelectedNames) > 0 then
        Exit(True);
    fscResults:
      if Length(O.Area.Previous) > 0 then
        Exit(True);
    fscRoot: AddRoot(TPath.GetPathRoot(O.RootPath));
    fscPanels:
      if O.Area.OtherRoot <> '' then
      begin
        AddRoot(O.RootPath);
        AddRoot(O.Area.OtherRoot);
      end;
    fscLocal, fscFixed:
      for var Drive in EnumLogicalDrivesFast do
        if (Drive.KindLabel = 'Hard disk') or (Drive.KindLabel = 'RAM') or
           ((O.Area.Scope = fscFixed) and (Drive.KindLabel = 'Network')) then
          AddRoot(Drive.RootPath);
    fscPath:
      for P in GetEnvironmentVariable('PATH').Split([TPath.PathSeparator]) do
        AddRoot(P);
    fscDrives, fscFolders:
      for var RawPath in O.Area.Paths.Split([';']) do
      begin
        P := RawPath.Trim.DeQuotedString('"');
        if P = '' then
          Continue;
        if O.Area.Scope = fscDrives then
        begin
          if not CharInSet(P[1], ['A'..'Z','a'..'z']) or
             not ((Length(P) = 1) or (Copy(P, 2) = ':') or
               (Copy(P, 2) = ':\')) then
          begin
            AError := T('ui.search.badDrives', 'Enter drive letters separated by semicolons');
            Exit;
          end;
          P := UpCase(P[1]) + ':' + PathDelim;
        end
        else if not TPath.IsPathRooted(P) then
          P := TPath.Combine(O.RootPath, P);
        AddRoot(P);
      end;
  end;
  Result := Length(O.Roots) <> 0;
  if not Result then
    AError := T('ui.search.emptyScope', 'No locations available for this search scope');
end;

function TryPrepareFindWalk(const ACriteria: TFindWalkCriteria;
  out ANormalizedRoot, ANormalizedMask: string; out AOpts: TFindOptions;
  out AError: string): Boolean;
var
  RegexError, FilterError: string;
  HexPattern: TArray<Integer>;
  ByBytes: Boolean;
begin
  Result := False;
  AError := '';
  ANormalizedMask := Trim(ACriteria.Mask);
  if ANormalizedMask = '' then
    ANormalizedMask := '*.*';
  ANormalizedRoot := Trim(ACriteria.RootPath);
  if (ANormalizedRoot <> '') and (Length(ANormalizedRoot) = 2) and
     (ANormalizedRoot[2] = ':') then
    ANormalizedRoot := ANormalizedRoot + PathDelim;
  if ANormalizedRoot = '' then
  begin
    AError := 'No search path';
    Exit;
  end;

  ByBytes := ACriteria.HexMode and (Trim(ACriteria.HexText) <> '');
  if ByBytes and
     not TryParseHexPattern(ACriteria.HexText, HexPattern, RegexError) then
  begin
    AError := 'Invalid hex: ' + RegexError;
    Exit;
  end;
  if not ByBytes and ACriteria.UseRegex and
     (Trim(ACriteria.ContainingText) <> '') and
     not ValidateRegexPattern(ACriteria.ContainingText, RegexError) then
  begin
    AError := 'Invalid regex: ' + RegexError;
    Exit;
  end;

  AOpts := DefaultFindOptions(ANormalizedRoot, ANormalizedMask, ACriteria.Subdirs);
  AOpts.ContainingText := ACriteria.ContainingText;
  AOpts.CaseSensitive := ACriteria.CaseSensitive;
  AOpts.WholeWords := ACriteria.WholeWords;
  AOpts.SearchFolders := ACriteria.SearchFolders;
  AOpts.UseRegex := ACriteria.UseRegex;
  AOpts.SelectedNames := ACriteria.SelectedNames;
  AOpts.Area := ACriteria.Area;
  if not ByBytes and (AOpts.ContainingText = '') then
    AOpts.Area.Inverse := False;
  if not PrepareArea(AOpts, AError) then
    Exit;
  AOpts.SearchArchives := ACriteria.SearchArchives;
  AOpts.BuiltInOnly := ACriteria.BuiltInOnly;
  AOpts.Engine := ACriteria.Engine;
  AOpts.ContentEngine := ACriteria.ContentEngine;
  AOpts.NameBuiltIn := ACriteria.NameBuiltIn;
  AOpts.ContentBuiltIn := ACriteria.ContentBuiltIn;
  AOpts.ForceEncoding := (ACriteria.EncodingIdx > 0) and
    TryTextEncodingFromListIndex(ACriteria.EncodingIdx - 1, AOpts.Encoding);
  if ByBytes then
  begin
    AOpts.ContainingText := '';
    AOpts.HexBytes := ACriteria.HexText;
  end;
  if not ApplyFindFilterText(AOpts, ACriteria.Filters, FilterError) then
  begin
    AError := FilterError;
    Exit;
  end;
  Result := True;
end;

function TryParseFindSize(const AText: string; out ABytes: Int64): Boolean;
var
  S: string;
  Mult: Int64;
  Num, Product: Double;
begin
  ABytes := -1;
  S := Trim(AText);
  if S = '' then
    Exit(True);
  Result := False;
  if (S <> '') and CharInSet(UpCase(S[Length(S)]), ['B']) then
    Delete(S, Length(S), 1);
  Mult := 1;
  if S <> '' then
    case UpCase(S[Length(S)]) of
      'K': Mult := Int64(1) shl 10;
      'M': Mult := Int64(1) shl 20;
      'G': Mult := Int64(1) shl 30;
      'T': Mult := Int64(1) shl 40;
    end;
  if Mult > 1 then
    Delete(S, Length(S), 1);
  S := Trim(S);
  if (S = '') or not TryStrToFloat(S, Num) or (Num < 0) then
    Exit;
  Product := Num * Mult;
  // NaN compares unequal to itself. Past the Int64 range Round wraps to a
  // negative value, and a negative bound is read as "no bound", so the
  // search would ignore the typed size.
  if (Product <> Product) or (Product >= 9223372036854775808.0) then
    Exit;
  ABytes := Round(Product);
  if ABytes < 0 then
    Exit;
  Result := True;
end;

function TryParseFindDate(const AText: string; AEndOfDay: Boolean;
  out ATime: TDateTime): Boolean;
var
  S: string;
  Cut: Integer;
begin
  ATime := 0;
  S := Trim(AText);
  if S = '' then
    Exit(True);
  Result := TryStrToDateTime(S, ATime);
  if (not Result) and not CharInSet(S[1], ['0'..'9']) then
  begin
    // A short date format may lead with the day of week ("Mon 27.10.26").
    // The weekday is derived from the date, so it is dropped.
    Cut := 1;
    while (Cut <= Length(S)) and not CharInSet(S[Cut], ['0'..'9']) do
      Inc(Cut);
    Result := TryStrToDateTime(Copy(S, Cut, MaxInt), ATime);
  end;
  if not Result then
    Exit;
  if AEndOfDay and (Frac(ATime) = 0) then
    ATime := ATime + 1 - 1 / MSecsPerDay;
end;

procedure AddAttr(var AOptions: TFindOptions; AState: TFindAttrState; ABit: Integer);
begin
  case AState of
    fasSet:
      AOptions.RequireAttr := AOptions.RequireAttr or ABit;
    fasClear:
      AOptions.ForbidAttr := AOptions.ForbidAttr or ABit;
  end;
end;

function ApplyFindFilterText(var AOptions: TFindOptions;
  const AText: TFindFilterText; out AError: string): Boolean;
begin
  AError := '';
  Result := False;
  if not TryParseFindSize(AText.SizeMin, AOptions.MinSize) then
    AError := 'Invalid size: ' + AText.SizeMin
  else if not TryParseFindSize(AText.SizeMax, AOptions.MaxSize) then
    AError := 'Invalid size: ' + AText.SizeMax
  else if not TryParseFindDate(AText.DateFrom, False, AOptions.ModifiedFrom) then
    AError := 'Invalid date: ' + AText.DateFrom
  else if not TryParseFindDate(AText.DateTo, True, AOptions.ModifiedTo) then
    AError := 'Invalid date: ' + AText.DateTo;
  if AError <> '' then
    Exit;
  // The fa* constants are the bits TSearchRec.Attr reports.
  {$WARN SYMBOL_PLATFORM OFF}
  AOptions.RequireAttr := 0;
  AOptions.ForbidAttr := 0;
  AddAttr(AOptions, AText.AttrReadOnly, faReadOnly);
  AddAttr(AOptions, AText.AttrHidden, faHidden);
  AddAttr(AOptions, AText.AttrSystem, faSysFile);
  AddAttr(AOptions, AText.AttrArchive, faArchive);
  {$WARN SYMBOL_PLATFORM ON}
  Result := True;
end;

function FindEntryPassesFilters(const AOptions: TFindOptions; AIsDir: Boolean;
  ASize: Int64; AModified: TDateTime; AAttr: Integer): Boolean;
begin
  Result := False;
  if (AOptions.RequireAttr <> 0) and
     ((AAttr and AOptions.RequireAttr) <> AOptions.RequireAttr) then
    Exit;
  if (AAttr and AOptions.ForbidAttr) <> 0 then
    Exit;
  if (AOptions.ModifiedFrom <> 0) and (AModified < AOptions.ModifiedFrom) then
    Exit;
  if (AOptions.ModifiedTo <> 0) and (AModified > AOptions.ModifiedTo) then
    Exit;
  if (AOptions.MinSize >= 0) or (AOptions.MaxSize >= 0) then
  begin
    if AIsDir then
      Exit;
    if (AOptions.MinSize >= 0) and (ASize < AOptions.MinSize) then
      Exit;
    if (AOptions.MaxSize >= 0) and (ASize > AOptions.MaxSize) then
      Exit;
  end;
  Result := True;
end;

procedure SplitMasksInto(const AMask: string; ADepth: Integer;
  var AResult: TArray<string>);
var
  Part, Group: string;
  I, Start: Integer;

  procedure AddPart;
  begin
    Part := Trim(Copy(AMask, Start, I - Start));
    if Part = '' then
      Exit;
    if (Part[1] = '@') and (ADepth < 4) then
    begin
      Group := MaskGroupMasks(Copy(Part, 2, MaxInt));
      if Group <> '' then
      begin
        SplitMasksInto(Group, ADepth + 1, AResult);
        Exit;
      end;
    end;
    SetLength(AResult, Length(AResult) + 1);
    AResult[High(AResult)] := Part;
  end;

begin
  Start := 1;
  for I := 1 to Length(AMask) + 1 do
    if (I > Length(AMask)) or (AMask[I] = ';') or (AMask[I] = ',') then
    begin
      AddPart;
      Start := I + 1;
    end;
end;

function SplitMasks(const AMask: string): TArray<string>;
var
  S: string;
begin
  S := Trim(AMask);
  if S = '' then
    S := '*.*';
  SetLength(Result, 0);
  SplitMasksInto(S, 0, Result);
  if Length(Result) = 0 then
  begin
    SetLength(Result, 1);
    Result[0] := '*.*';
  end;
end;

function TryMaskSimpleExt(const AMask: string; out AExtLower: string): Boolean;
var
  I: Integer;
  C: Char;
begin
  Result := False;
  if (Length(AMask) < 3) or (AMask[1] <> '*') or (AMask[2] <> '.') then
    Exit;
  for I := 3 to Length(AMask) do
  begin
    C := AMask[I];
    if (C = '*') or (C = '?') or (C = '[') or (C = ']') or (C = '.') then
      Exit;
  end;
  AExtLower := LowerCase(Copy(AMask, 3, Length(AMask) - 2));
  Result := True;
end;

function ExtractNameExtLower(const AName: string; out AExtLower: string): Boolean;
var
  I: Integer;
begin
  for I := Length(AName) downto 1 do
    if AName[I] = '.' then
    begin
      if I = Length(AName) then
        Exit(False);
      AExtLower := LowerCase(Copy(AName, I + 1, Length(AName) - I));
      Exit(True);
    end;
  Result := False;
end;

constructor TNameMaskSet.Create(const AMasks: TArray<string>);
var
  I, N: Integer;
  M, ExtLower: string;
begin
  inherited Create;
  FMatchAll := False;
  FExts := nil;
  SetLength(FMasks, Length(AMasks));
  N := 0;
  for I := 0 to High(AMasks) do
  begin
    M := AMasks[I];
    // FAR / Win32: * and *.* match every name, including names without a dot.
    // System.Masks treats '.' as literal, so a bare mask '*.*' would skip
    // extensionless files like hash-{GUID} temp names.
    if SameText(M, '*') or SameText(M, '*.*') then
    begin
      FMatchAll := True;
      FreeAndNil(FExts);
      SetLength(FMasks, 0);
      Exit;
    end;
    if TryMaskSimpleExt(M, ExtLower) then
    begin
      if FExts = nil then
        FExts := TDictionary<string, Boolean>.Create;
      FExts.AddOrSetValue(ExtLower, True);
    end
    else
    begin
      FMasks[N] := M;
      Inc(N);
    end;
  end;
  SetLength(FMasks, N);
  SetLength(FItems, N);
  SetLength(FBuilt, N);
end;

destructor TNameMaskSet.Destroy;
var
  I: Integer;
begin
  FExts.Free;
  for I := 0 to High(FItems) do
    FItems[I].Free;
  inherited;
end;

function TNameMaskSet.Matches(const AName: string): Boolean;
var
  I: Integer;
  ExtLower: string;
begin
  if FMatchAll then
    Exit(True);
  if (FExts <> nil) and ExtractNameExtLower(AName, ExtLower) and
     FExts.ContainsKey(ExtLower) then
    Exit(True);
  for I := 0 to High(FMasks) do
  begin
    if not FBuilt[I] then
    begin
      FItems[I] := TMask.Create(FMasks[I]);
      FBuilt[I] := True;
    end;
    if FItems[I].Matches(AName) then
      Exit(True);
  end;
  Result := False;
end;

function NameMatchesAnyMask(const AName: string;
  const AMasks: TArray<string>): Boolean;
var
  Set_: TNameMaskSet;
begin
  Set_ := TNameMaskSet.Create(AMasks);
  try
    Result := Set_.Matches(AName);
  finally
    Set_.Free;
  end;
end;

function IsWordChar(C: Char): Boolean;
begin
  Result := ((C >= '0') and (C <= '9')) or
    ((C >= 'A') and (C <= 'Z')) or
    ((C >= 'a') and (C <= 'z')) or
    (C = '_') or (Ord(C) > 127);
end;

function TextContainsAbs(const AHaystack, ANeedle: string; ACaseSensitive,
  AWholeWords: Boolean): Boolean;
var
  H, N: string;
  I, L, HLen: Integer;
  BeforeOk, AfterOk: Boolean;
begin
  if ANeedle = '' then
    Exit(True);
  if ACaseSensitive then
  begin
    H := AHaystack;
    N := ANeedle;
  end
  else
  begin
    H := AnsiLowerCase(AHaystack);
    N := AnsiLowerCase(ANeedle);
  end;
  L := Length(N);
  if L = 0 then
    Exit(True);
  if not AWholeWords then
    Exit(Pos(N, H) > 0);
  HLen := Length(H);
  I := Pos(N, H, 1);
  while I > 0 do
  begin
    BeforeOk := (I = 1) or not IsWordChar(H[I - 1]);
    AfterOk := (I + L > HLen) or not IsWordChar(H[I + L]);
    if BeforeOk and AfterOk then
      Exit(True);
    I := Pos(N, H, I + 1);
  end;
  Result := False;
end;

function ValidateRegexPattern(const APattern: string; out AError: string): Boolean;
var
  Re: TRegEx;
begin
  AError := '';
  try
    // TRegEx.Create alone does not compile the pattern - it stays lazy until
    // the first IsMatch/Match call, so a malformed pattern only raises there.
    // Force that now so a bad pattern is caught here, not mid-walk.
    Re := TRegEx.Create(APattern);
    Re.IsMatch('');
    Result := True;
  except
    on E: Exception do
    begin
      AError := E.Message;
      Result := False;
    end;
  end;
end;

function TryParseHexPattern(const AText: string; out APattern: TArray<Integer>;
  out AError: string): Boolean;
var
  Digits, Token: string;
  I: Integer;
  Hi, Lo: Char;

  function HexValue(C: Char): Integer;
  begin
    case C of
      '0'..'9': Result := Ord(C) - Ord('0');
      'a'..'f': Result := Ord(C) - Ord('a') + 10;
      'A'..'F': Result := Ord(C) - Ord('A') + 10;
    else
      Result := -1;
    end;
  end;

begin
  APattern := nil;
  AError := '';
  Digits := '';
  for Token in AText.Split([' ', ',', ';', #9]) do
    if (Length(Token) > 2) and (Token[1] = '0') and ((Token[2] = 'x') or (Token[2] = 'X')) then
      Digits := Digits + Copy(Token, 3, MaxInt)
    else
      Digits := Digits + Token;
  if Digits = '' then
  begin
    AError := 'No bytes';
    Exit(False);
  end;
  if Odd(Length(Digits)) then
  begin
    AError := 'Odd number of hex digits';
    Exit(False);
  end;
  SetLength(APattern, Length(Digits) div 2);
  for I := 0 to High(APattern) do
  begin
    Hi := Digits[I * 2 + 1];
    Lo := Digits[I * 2 + 2];
    if (Hi = '?') and (Lo = '?') then
      APattern[I] := -1
    else if (HexValue(Hi) >= 0) and (HexValue(Lo) >= 0) then
      APattern[I] := HexValue(Hi) * 16 + HexValue(Lo)
    else
    begin
      AError := 'Not a hex byte: ' + Hi + Lo;
      APattern := nil;
      Exit(False);
    end;
  end;
  Result := True;
end;

function TextToHexString(const AText: string): string;
var
  Bytes: TBytes;
  I: Integer;
begin
  Bytes := TEncoding.UTF8.GetBytes(AText);
  Result := '';
  for I := 0 to High(Bytes) do
  begin
    if I > 0 then
      Result := Result + ' ';
    Result := Result + IntToHex(Bytes[I], 2);
  end;
end;

function TryHexToText(const AHex: string; out AText: string): Boolean;
var
  Pattern: TArray<Integer>;
  Error: string;
  Bytes, Back: TBytes;
  I: Integer;
begin
  AText := '';
  if not TryParseHexPattern(AHex, Pattern, Error) then
    Exit(False);
  SetLength(Bytes, Length(Pattern));
  for I := 0 to High(Pattern) do
  begin
    if Pattern[I] < 0 then
      Exit(False);
    Bytes[I] := Pattern[I];
  end;
  try
    AText := TEncoding.UTF8.GetString(Bytes);
  except
    on EEncodingError do
      Exit(False);
  end;
  // Overlong forms decode without an error; the round trip rejects them.
  Back := TEncoding.UTF8.GetBytes(AText);
  if Length(Back) <> Length(Bytes) then
    Exit(False);
  for I := 0 to High(Bytes) do
    if Back[I] <> Bytes[I] then
      Exit(False);
  Result := True;
end;

function IsHexFieldChar(C: Char): Boolean;
begin
  Result := CharInSet(C, ['0'..'9', 'a'..'f', 'A'..'F', '?']);
end;

// Digits and "?" of AText upper-cased; "0x" prefixes of pasted bytes dropped.
function HexFieldDigits(const AText: string): string;
var
  I: Integer;
  S: string;
begin
  S := AText.Replace('0x', '', [rfReplaceAll, rfIgnoreCase]);
  Result := '';
  for I := 1 to Length(S) do
    if IsHexFieldChar(S[I]) then
      Result := Result + UpCase(S[I]);
end;

procedure EditHexField(const AOld, ANew: string; ACursor: Integer;
  out AText: string; out ACursor2: Integer);
var
  Pos, N, I, R, S: Integer;
  Left, Digits, Fill: string;
  Ch: Char;
begin
  // One character typed among the existing bytes.
  if (Length(ANew) = Length(AOld) + 1) and (ACursor >= 1) and
     (ACursor <= Length(ANew)) and (ACursor <= Length(AOld)) and
     (Copy(ANew, 1, ACursor - 1) + Copy(ANew, ACursor + 1, MaxInt) = AOld) then
  begin
    Pos := ACursor;
    Ch := UpCase(ANew[Pos]);
    AText := AOld;
    ACursor2 := ACursor - 1;
    if not IsHexFieldChar(Ch) then
      Exit;
    if AOld[Pos] <> ' ' then
    begin
      AText[Pos] := Ch;
      ACursor2 := Pos;
    end
    else
    begin
      if Ch = '?' then
        Fill := '?'
      else
        Fill := '0';
      AText := Copy(AOld, 1, Pos - 1) + ' ' + Ch + Fill + Copy(AOld, Pos, MaxInt);
      ACursor2 := Pos + 1;
    end;
    Exit;
  end;
  // One character deleted (Backspace or Delete leave the caret at the same place).
  if (Length(ANew) = Length(AOld) - 1) and (ACursor >= 0) and
     (ACursor < Length(AOld)) and
     (Copy(AOld, 1, ACursor) + Copy(AOld, ACursor + 2, MaxInt) = ANew) then
  begin
    R := ACursor + 1;
    AText := AOld;
    ACursor2 := ACursor;
    if AOld[R] = ' ' then
      Exit;
    if (R > 1) and (AOld[R - 1] <> ' ') then
      S := R - 1
    else
      S := R;
    if (S = R) and ((R = Length(AOld)) or (AOld[R + 1] = ' ')) then
    begin
      AText := Copy(AOld, 1, R - 1);
      if (AText <> '') and (AText[Length(AText)] = ' ') then
        SetLength(AText, Length(AText) - 1);
      ACursor2 := Min(ACursor, Length(AText));
      Exit;
    end;
    AText[R] := '0';
    if (AText[S] = '0') and (AText[S + 1] = '0') then
    begin
      if S + 2 <= Length(AText) then
      begin
        Delete(AText, S, 3);
        ACursor2 := S - 1;
      end
      else if S > 1 then
      begin
        Delete(AText, S - 1, 3);
        ACursor2 := Length(AText);
      end
      else
      begin
        AText := '';
        ACursor2 := 0;
      end;
    end;
    Exit;
  end;
  // Typing at the end, paste, selection delete: regroup what is left.
  Left := HexFieldDigits(Copy(ANew, 1, ACursor));
  Digits := Left + HexFieldDigits(Copy(ANew, ACursor + 1, MaxInt));
  AText := '';
  for I := 1 to Length(Digits) do
  begin
    if (I > 1) and Odd(I) then
      AText := AText + ' ';
    AText := AText + Digits[I];
  end;
  N := Length(Left);
  if N > 0 then
    ACursor2 := N + (N - 1) div 2
  else
    ACursor2 := 0;
end;

{ Index of the first place in ABuf[0..AHave-1] where APattern matches, -1 when
  there is none. }
function HexPatternIndex(const ABuf: TBytes; AHave: Integer;
  const APattern: TArray<Integer>): Integer;
var
  M, I, J: Integer;
begin
  M := Length(APattern);
  for I := 0 to AHave - M do
  begin
    J := 0;
    while (J < M) and ((APattern[J] < 0) or (ABuf[I + J] = APattern[J])) do
      Inc(J);
    if J = M then
      Exit(I);
  end;
  Result := -1;
end;

function BytesHexMatch(const ABytes: TBytes; const APattern: TArray<Integer>;
  out AOffset: Int64): Boolean;
var
  At: Integer;
begin
  AOffset := -1;
  if Length(APattern) = 0 then
    Exit(False);
  At := HexPatternIndex(ABytes, Length(ABytes), APattern);
  if At >= 0 then
    AOffset := At;
  Result := At >= 0;
end;

threadvar
  GFindHexChunkBuf: TBytes;

function FileHexMatch(const APath: string; const APattern: TArray<Integer>;
  out AOffset: Int64; AInverse: Boolean = False): Boolean;
const
  cChunk = 1024 * 1024;
var
  FS: TFileStream;
  M, Have, Got, Keep, At: Integer;
  Base: Int64;
begin
  AOffset := -1;
  M := Length(APattern);
  if M = 0 then
    Exit(False);
  try
    FS := TSourceStream.Create(WinApiPath(APath), fmOpenRead or fmShareDenyNone);
    try
      if Length(GFindHexChunkBuf) < cChunk + M then
        SetLength(GFindHexChunkBuf, cChunk + M);
      Have := 0;
      Base := 0;
      repeat
        Got := FS.Read(GFindHexChunkBuf[Have], cChunk);
        if Got <= 0 then
          Break;
        Inc(Have, Got);
        At := HexPatternIndex(GFindHexChunkBuf, Have, APattern);
        if At >= 0 then
        begin
          AOffset := Base + At;
          Exit(not AInverse);
        end;
        // The next window starts where the last complete one ended, so a match
        // that straddles two reads is still seen.
        Keep := Min(M - 1, Have);
        if Keep > 0 then
          Move(GFindHexChunkBuf[Have - Keep], GFindHexChunkBuf[0], Keep);
        Inc(Base, Have - Keep);
        Have := Keep;
      until False;
    finally
      FS.Free;
    end;
  except
    Exit(False);
  end;
  Result := AInverse;
end;

const
  cFindSnippetMaxLen = 200;

function TrimSnippet(const ALine: string): string;
begin
  Result := Trim(ALine);
  if Length(Result) > cFindSnippetMaxLen then
    Result := Copy(Result, 1, cFindSnippetMaxLen) + #$2026;
end;

const
  // How much of a file the encoding detection looks at. The rest is decoded
  // with whatever the start turned out to be.
  cFindDetectSampleBytes = 8 * 1024;

{ The text of ABytes: in the chosen encoding, or in the detected one (BOM,
  UTF-8, UTF-16, ANSI/OEM and CJK code pages, like in the viewer). Binary
  content still gets a single-byte decode so ASCII needles are found in it. }
function DecodeForFind(const ABytes: TBytes; const AOptions: TFindOptions): string;
var
  Sample: TBytes;
  Enc: TTextFileEncoding;
  IsBinary: Boolean;
begin
  if AOptions.ForceEncoding then
    Exit(DecodeTextWithEncoding(ABytes, AOptions.Encoding));
  if Length(ABytes) <= cFindDetectSampleBytes then
  begin
    if not DetectAndDecodeText(ABytes, Result, Enc, IsBinary) or IsBinary then
      Result := TEncoding.ANSI.GetString(ABytes);
    Exit;
  end;
  Sample := Copy(ABytes, 0, cFindDetectSampleBytes);
  TrimUtf8SampleTail(Sample);
  if not DetectAndDecodeText(Sample, Result, Enc, IsBinary) or IsBinary then
    Exit(TEncoding.ANSI.GetString(ABytes));
  Result := DecodeTextWithEncoding(ABytes, Enc);
end;

/// <summary>Scans ABytes line by line for AOptions.ContainingText - plain
/// substring/whole-word, or (UseRegex) a compiled regex. Returns the first
/// matching line (1-based) and a trimmed copy of it. A malformed regex is
/// caught per-file (callers should already have validated the pattern once via
/// ValidateRegexPattern before starting the walk) and just means no match,
/// not a crashed job.</summary>
threadvar
  GFindRxPattern: string;
  GFindRxCase: Boolean;
  GFindRxValid: Boolean;
  GFindRx: TRegEx;
  GFindHexStr: string;
  GFindHexValid: Boolean;
  GFindHexPat: TArray<Integer>;

function GetCompiledFindRegex(const APattern: string; ACaseSensitive: Boolean;
  out ARx: TRegEx): Boolean;
var
  Opts: TRegExOptions;
begin
  if GFindRxValid and (GFindRxPattern = APattern) and (GFindRxCase = ACaseSensitive) then
  begin
    ARx := GFindRx;
    Exit(True);
  end;
  Opts := [roNotEmpty, roCompiled];
  if not ACaseSensitive then
    Include(Opts, roIgnoreCase);
  try
    GFindRx := TRegEx.Create(APattern, Opts);
    GFindRx.IsMatch('');
    GFindRxPattern := APattern;
    GFindRxCase := ACaseSensitive;
    GFindRxValid := True;
    ARx := GFindRx;
    Result := True;
  except
    on Exception do
    begin
      GFindRxValid := False;
      Result := False;
    end;
  end;
end;

function GetParsedHexPattern(const AHex: string; out APattern: TArray<Integer>): Boolean;
var
  Err: string;
begin
  if GFindHexValid and (GFindHexStr = AHex) then
  begin
    APattern := GFindHexPat;
    Exit(True);
  end;
  Result := TryParseHexPattern(AHex, GFindHexPat, Err);
  GFindHexStr := AHex;
  GFindHexValid := Result;
  if Result then
    APattern := GFindHexPat
  else
    APattern := nil;
end;

function IsAsciiOnlyString(const S: string): Boolean;
var
  I: Integer;
begin
  for I := 1 to Length(S) do
    if Ord(S[I]) > 127 then
      Exit(False);
  Result := True;
end;

function AsciiLowerChar(C: Char): Char; inline;
begin
  if (C >= 'A') and (C <= 'Z') then
    Result := Char(Ord(C) + 32)
  else
    Result := C;
end;

function FindAsciiInsensitivePos(const AText, ALowerNeedle: string;
  AStartPos: Integer): Integer;
var
  TextLen, NeedleLen, LastStart, I, J: Integer;
  P, PN: PChar;
  FirstLo, FirstHi, Ch: Char;
begin
  Result := 0;
  NeedleLen := Length(ALowerNeedle);
  TextLen := Length(AText);
  if (NeedleLen = 0) or (AStartPos < 1) or (AStartPos + NeedleLen - 1 > TextLen) then
    Exit;
  P := PChar(AText);
  PN := PChar(ALowerNeedle);
  FirstLo := PN[0];
  FirstHi := FirstLo;
  if (FirstLo >= 'a') and (FirstLo <= 'z') then
    FirstHi := Char(Ord(FirstLo) - 32);
  LastStart := TextLen - NeedleLen;
  I := AStartPos - 1;
  while I <= LastStart do
  begin
    Ch := P[I];
    if (Ch = FirstLo) or (Ch = FirstHi) then
    begin
      J := 1;
      while (J < NeedleLen) and (AsciiLowerChar(P[I + J]) = PN[J]) do
        Inc(J);
      if J = NeedleLen then
        Exit(I + 1);
    end;
    Inc(I);
  end;
end;

procedure ExtractLineAtPos(const AText: string; AHitPos: Integer;
  out ALine: Integer; out ASnippet: string);
var
  I, Len, LineStart, LineEnd: Integer;
  Ch: Char;
begin
  Len := Length(AText);
  ALine := 1;
  LineStart := 1;
  I := 1;
  while I < AHitPos do
  begin
    Ch := AText[I];
    if (Ch = #13) or (Ch = #10) then
    begin
      if (Ch = #13) and (I + 1 < AHitPos) and (AText[I + 1] = #10) then
        Inc(I, 2)
      else
        Inc(I);
      LineStart := I;
      Inc(ALine);
    end
    else
      Inc(I);
  end;
  LineEnd := AHitPos;
  while (LineEnd <= Len) and (AText[LineEnd] <> #13) and (AText[LineEnd] <> #10) do
    Inc(LineEnd);
  ASnippet := TrimSnippet(Copy(AText, LineStart, LineEnd - LineStart));
end;

function FindPlainTextInBuffer(const AText, ANeedle: string;
  ACaseSensitive, AWholeWords, AExtractSnippet: Boolean;
  out AHandled: Boolean; out ALine: Integer; out ASnippet: string): Boolean;
var
  TextLen, NeedleLen, HitPos, SearchPos: Integer;
  LowerNeedle, LowerText: string;
  AsciiNeedle, BeforeOk, AfterOk: Boolean;
begin
  Result := False;
  AHandled := True;
  ALine := 0;
  ASnippet := '';
  NeedleLen := Length(ANeedle);
  TextLen := Length(AText);
  if (NeedleLen = 0) or (TextLen < NeedleLen) then
    Exit;

  AsciiNeedle := not ACaseSensitive and IsAsciiOnlyString(ANeedle);
  if AsciiNeedle then
    LowerNeedle := LowerCase(ANeedle)
  else if not ACaseSensitive then
  begin
    LowerNeedle := AnsiLowerCase(ANeedle);
    LowerText := AnsiLowerCase(AText);
    if Length(LowerText) <> TextLen then
    begin
      AHandled := False;
      Exit(False);
    end;
  end;

  SearchPos := 1;
  repeat
    if ACaseSensitive then
      HitPos := Pos(ANeedle, AText, SearchPos)
    else if AsciiNeedle then
      HitPos := FindAsciiInsensitivePos(AText, LowerNeedle, SearchPos)
    else
      HitPos := Pos(LowerNeedle, LowerText, SearchPos);
    if HitPos = 0 then
      Exit(False);
    if AWholeWords then
    begin
      BeforeOk := (HitPos = 1) or not IsWordChar(AText[HitPos - 1]);
      AfterOk := (HitPos + NeedleLen > TextLen) or not IsWordChar(AText[HitPos + NeedleLen]);
      if not (BeforeOk and AfterOk) then
      begin
        SearchPos := HitPos + 1;
        Continue;
      end;
    end;
    if AExtractSnippet then
      ExtractLineAtPos(AText, HitPos, ALine, ASnippet);
    Exit(True);
  until False;
end;

function BytesContentMatch(const ABytes: TBytes; const AOptions: TFindOptions;
  out ALine: Integer; out ASnippet: string): Boolean;
var
  Text, Line: string;
  Rx: TRegEx;
  I, Len, Start, LineNo: Integer;
  Ch: Char;
  Matched, Handled: Boolean;

  function CheckLine(const ALineStr: string; ALineNum: Integer): Boolean;
  begin
    if AOptions.UseRegex then
      Result := Rx.IsMatch(ALineStr)
    else
      Result := TextContainsAbs(ALineStr, AOptions.ContainingText,
        AOptions.CaseSensitive, AOptions.WholeWords);
    if Result and not AOptions.Area.Inverse then
    begin
      ALine := ALineNum;
      ASnippet := TrimSnippet(ALineStr);
    end;
  end;

begin
  ALine := 0;
  ASnippet := '';
  if AOptions.ContainingText = '' then
    Exit(True);
  if Length(ABytes) = 0 then
    Exit(AOptions.Area.Inverse);
  try
    if AOptions.UseRegex then
      if not GetCompiledFindRegex(AOptions.ContainingText, AOptions.CaseSensitive, Rx) then
        Exit(False);

    Text := DecodeForFind(ABytes, AOptions);
    if not AOptions.UseRegex and (Pos(#10, AOptions.ContainingText) = 0) and
       (Pos(#13, AOptions.ContainingText) = 0) then
    begin
      // Whole-buffer scan avoids splitting every non-matching file into lines.
      Matched := FindPlainTextInBuffer(Text, AOptions.ContainingText,
        AOptions.CaseSensitive, AOptions.WholeWords, not AOptions.Area.Inverse,
        Handled, ALine, ASnippet);
      if Handled then
        Exit(Matched xor AOptions.Area.Inverse);
    end;

    Len := Length(Text);
    Start := 1;
    I := 1;
    LineNo := 1;
    while I <= Len do
    begin
      Ch := Text[I];
      if (Ch = #13) or (Ch = #10) then
      begin
        Line := Copy(Text, Start, I - Start);
        if CheckLine(Line, LineNo) then
          Exit(not AOptions.Area.Inverse);
        if (Ch = #13) and (I < Len) and (Text[I + 1] = #10) then
          Inc(I, 2)
        else
          Inc(I);
        Start := I;
        Inc(LineNo);
      end
      else
        Inc(I);
    end;
    if Start <= Len then
    begin
      Line := Copy(Text, Start, Len - Start + 1);
      if CheckLine(Line, LineNo) then
        Exit(not AOptions.Area.Inverse);
    end;
    Result := AOptions.Area.Inverse;
  except
    Result := False;
  end;
end;

{ Reads APath (size-capped) into ABytes. }
function ReadFileForFind(const APath: string; out ABytes: TBytes): Boolean;
var
  FS: TFileStream;
begin
  SetLength(ABytes, 0);
  try
    FS := TSourceStream.Create(WinApiPath(APath), fmOpenRead or fmShareDenyNone);
    try
      if FS.Size = 0 then
        Exit(True);
      if (FS.Size < 0) or (FS.Size > cFindMaxContentBytes) then
        Exit(False);
      SetLength(ABytes, FS.Size);
      FS.ReadBuffer(ABytes[0], FS.Size);
    finally
      FS.Free;
    end;
    Result := True;
  except
    Result := False;
  end;
end;

procedure QueueFindProgress(const AOnProgress: TFindProgressCallback;
  ACount: Integer; const ADir: string);
begin
  if not Assigned(AOnProgress) then
    Exit;
  TThread.Queue(nil,
    procedure
    begin
      AOnProgress(ACount, ADir);
    end);
end;

const
  cFindHitsBatchMs = 300;

{ Queues the hits of AList not yet delivered. Unless AForce, the first hit goes
  out at once and later ones wait for a batch interval. }
procedure QueueFindHits(const AOnHits: TFindHitsCallback;
  AList: TList<TFindHit>; var ADelivered: Integer; var ALastTick: Cardinal;
  AForce: Boolean);
var
  Batch: TArray<TFindHit>;
  I: Integer;
begin
  if not Assigned(AOnHits) or (AList.Count <= ADelivered) then
    Exit;
  if not AForce and (ADelivered > 0) and
     (TThread.GetTickCount - ALastTick < cFindHitsBatchMs) then
    Exit;
  SetLength(Batch, AList.Count - ADelivered);
  for I := 0 to High(Batch) do
    Batch[I] := AList[ADelivered + I];
  ADelivered := AList.Count;
  ALastTick := TThread.GetTickCount;
  TThread.Queue(nil,
    procedure
    begin
      AOnHits(Batch);
    end);
end;

function FindNeedsContent(const AOptions: TFindOptions): Boolean;
begin
  Result := (AOptions.ContainingText <> '') or (Trim(AOptions.HexBytes) <> '');
end;

{ Name-only searches (empty ContainingText) match every file. }
function FindContentMatch(const AFilePath: string; const AOptions: TFindOptions;
  out ALine: Integer; out ASnippet: string): Boolean;
var
  Pattern: TArray<Integer>;
  Offset: Int64;
  Text: string;
  Bytes: TBytes;
  Options: TFindOptions;
begin
  ALine := 0;
  ASnippet := '';
  if not FindNeedsContent(AOptions) then
    Exit(True);
  // Both fields filled: the file has to satisfy both. The text hit supplies
  // the line; with bytes only, the hit shows the offset.
  if Trim(AOptions.HexBytes) <> '' then
  begin
    if not GetParsedHexPattern(AOptions.HexBytes, Pattern) or
       not FileHexMatch(AFilePath, Pattern, Offset, AOptions.Area.Inverse) then
      Exit(False);
    if not AOptions.Area.Inverse then
      ASnippet := Format('@ 0x%.8X', [Offset]);
  end;
  if AOptions.ContainingText = '' then
    Exit(True);
  if (AOptions.TextExtract <> nil) and AOptions.TextExtract.Serves(ExtractFileExt(AFilePath)) then
  begin
    if not AOptions.TextExtract.Extract(AFilePath, Text) then
      Exit(False);
    Options := AOptions;
    Options.ForceEncoding := True;
    Options.Encoding := tfeUtf8;
    Exit(BytesContentMatch(TEncoding.UTF8.GetBytes(Text), Options, ALine, ASnippet));
  end;
  if not ReadFileForFind(AFilePath, Bytes) then
    Exit(False);
  Result := BytesContentMatch(Bytes, AOptions, ALine, ASnippet);
end;

function FindBytesMatch(const ABytes: TBytes; const AOptions: TFindOptions;
  out ALine: Integer; out ASnippet: string): Boolean;
var
  Pattern: TArray<Integer>;
  Offset: Int64;
begin
  ALine := 0;
  ASnippet := '';
  if not FindNeedsContent(AOptions) then
    Exit(True);
  if Trim(AOptions.HexBytes) <> '' then
  begin
    if not GetParsedHexPattern(AOptions.HexBytes, Pattern) or
       (BytesHexMatch(ABytes, Pattern, Offset) = AOptions.Area.Inverse) then
      Exit(False);
    if not AOptions.Area.Inverse then
      ASnippet := Format('@ 0x%.8X', [Offset]);
  end;
  if AOptions.ContainingText = '' then
    Exit(True);
  Result := BytesContentMatch(ABytes, AOptions, ALine, ASnippet);
end;

{ Looks at the files inside one archive and adds the ones that match to AList.
  AAdded runs after each addition. }
procedure FindInArchive(const AArchivePath: string; const AOptions: TFindOptions;
  const AMasks: TArray<string>; AResolver: TArchiveRootResolver;
  var AVfs: IVirtualFileSystem; ACancel: IJobCancelToken; AList: TList<TFindHit>;
  ALimit: Integer; var ATruncated: Boolean; const AAdded: TProc;
  AExcluded: TNameMaskSet; ADepth: Integer; APrevious: TDictionary<string, Boolean>);
var
  Root: string;
  Truncated: Boolean;
  Options: TFindOptions;
  Vfs: IVirtualFileSystem;
  MaskSet: TNameMaskSet;
begin
  Root := AResolver.RootUriOf(AArchivePath);
  if Root = '' then
    Exit;
  if AVfs = nil then
    AVfs := CreateArchiveSearchVfs;
  Vfs := AVfs;
  Options := AOptions;
  Truncated := False;
  MaskSet := TNameMaskSet.Create(AMasks);
  try
  WalkArchiveEntries(Vfs, Root, Options.Subdirs, ACancel,
    function(const AEntryUri: string; const AEntry: TVfsEntry): Boolean
    var
      Bytes: TBytes;
      Line: Integer;
      Snippet: string;
      Hit: TFindHit;
    begin
      Result := True;
      if Assigned(APrevious) and not APrevious.ContainsKey(AEntryUri) then
        Exit;
      if not MaskSet.Matches(AEntry.Name) or
         not FindEntryPassesFilters(Options, False, AEntry.Size,
           AEntry.ModificationTime, 0) then
        Exit;
      Line := 0;
      Snippet := '';
      if FindNeedsContent(Options) then
      begin
        // Encrypted members cannot be read without a password.
        if AEntry.IsEncrypted or (AEntry.Size > cFindMaxContentBytes) or
           not ReadArchiveEntry(Vfs, AEntryUri, cFindMaxContentBytes, ACancel, Bytes) or
           not FindBytesMatch(Bytes, Options, Line, Snippet) then
          Exit;
      end;
      if AList.Count >= ALimit then
      begin
        Truncated := True;
        Exit(False);
      end;
      Hit.Path := AEntryUri;
      Hit.Line := Line;
      Hit.Snippet := Snippet;
      Hit.Entry := AEntry;
      Hit.Entry.TargetURI := '';
      Hit.HasEntry := True;
      AList.Add(Hit);
      if Assigned(AAdded) then
        AAdded();
    end,
    function(AName: string; ALevel: Integer): Boolean
    begin
      Result := ((Options.MaxDepth < 0) or (ADepth + ALevel <= Options.MaxDepth)) and
        (not Assigned(AExcluded) or not AExcluded.Matches(AName));
    end);
  if Truncated then
    ATruncated := True;
  finally
    MaskSet.Free;
  end;
end;

function MakeFindHit(const APath: string; const SR: TSearchRec; AIsDir: Boolean;
  ALine: Integer; const ASnippet: string): TFindHit;
begin
  Result.Path := APath;
  Result.FileIdentity := PlatformFindIdentity(APath);
  Result.Line := ALine;
  Result.Snippet := ASnippet;
  Result.Entry := Default(TVfsEntry);
  Result.Entry.IsDirectory := AIsDir;
  if AIsDir then
    Result.Entry.Size := -1
  else
    Result.Entry.Size := SR.Size;
  PlatformFillEntry(SR, Result.Entry);
  Result.HasEntry := True;
end;

function CompareFindHits(const Saved, Current: TFindHit): TFindHitState;
begin
  if not Saved.HasEntry or not Current.HasEntry then
    Exit(fhsUnknown);
  if (Saved.Entry.IsDirectory <> Current.Entry.IsDirectory) or
     (Saved.Entry.IsLink <> Current.Entry.IsLink) or
     ((Saved.FileIdentity <> '') and (Current.FileIdentity <> '') and
      (Saved.FileIdentity <> Current.FileIdentity)) or
     ((Saved.Entry.Size >= 0) and (Current.Entry.Size >= 0) and
      (Saved.Entry.Size <> Current.Entry.Size)) or
     ((Saved.Entry.ModificationTime <> 0) and (Current.Entry.ModificationTime <> 0) and
      (Saved.Entry.ModificationTime <> Current.Entry.ModificationTime)) then
    Exit(fhsChanged);
  if (Saved.FileIdentity = '') or (Current.FileIdentity = '') or
     (Saved.Entry.ModificationTime = 0) or (Current.Entry.ModificationTime = 0) or
     (not Saved.Entry.IsDirectory and ((Saved.Entry.Size < 0) or (Current.Entry.Size < 0))) then
    Exit(fhsUnknown);
  Result := fhsSame;
end;

function ReadFindHit(const APath: string; out Hit: TFindHit): TFindHitState;
var
  SR: TSearchRec;
begin
  Hit := Default(TFindHit);
  if (APath = '') or (Pos('://', APath) > 0) or
     (Pos('*', APath) > 0) or (Pos('?', APath) > 0) then
    Exit(fhsUnknown);
  if FindFirst(WinApiPath(APath), faAnyFile, SR) <> 0 then
    Exit(fhsMissing);
  try
    if not SameLocalPath(SR.Name, ExtractFileName(APath)) then
      Exit(fhsUnknown);
    Hit := MakeFindHit(APath, SR, (SR.Attr and faDirectory) <> 0, 0, '');
    Result := fhsSame;
  finally
    FindClose(SR);
  end;
end;

type
  { One search run on its worker thread: walks the tree under the root and
    collects the hits, handing them to the main thread in batches. }
  TFindWalk = class
  private
    FOpts: TFindOptions;
    FMasks: TArray<string>;
    FNameMasks: TNameMaskSet;
    FCancel: IJobCancelToken;
    FOnProgress: TFindProgressCallback;
    FOnHits: TFindHitsCallback;
    FList: TList<TFindHit>;
    FStack: TStack<TPair<string, Integer>>;
    FDepth: Integer;
    FExcluded: TNameMaskSet;
    FPrevious, FContainers: TDictionary<string, Boolean>;
    FSelected: TDictionary<string, Boolean>;
    FArchives: TArchiveRootResolver;
    FArchiveVfs: IVirtualFileSystem;
    FLimit: Integer;
    FDelivered: Integer;
    FLastProgressTick: Cardinal;
    FLastHitsTick: Cardinal;
    FTruncated: Boolean;
    procedure QueueHits(AForce: Boolean);
    procedure ReportProgress(const ADir: string);
    function AddHit(const APath: string; const SR: TSearchRec; AIsDir: Boolean;
      ALine: Integer; const ASnippet: string): Boolean;
    function VisitFolder(const AFull: string; const SR: TSearchRec; ASelected: Boolean): Boolean;
    function VisitFile(const AFull: string; const SR: TSearchRec): Boolean;
    procedure ScanDirectory(const ADir: string);
    procedure Walk;
  public
    constructor Create(const AOptions: TFindOptions; const AMasks, AExcluded: TArray<string>;
      ACancel: IJobCancelToken; AOnProgress: TFindProgressCallback;
      AOnHits: TFindHitsCallback);
    destructor Destroy; override;
    function Run(out AHits: TArray<TFindHit>): TVfsError;
    property Truncated: Boolean read FTruncated;
  end;

constructor TFindWalk.Create(const AOptions: TFindOptions;
  const AMasks, AExcluded: TArray<string>; ACancel: IJobCancelToken;
  AOnProgress: TFindProgressCallback; AOnHits: TFindHitsCallback);
begin
  inherited Create;
  FOpts := AOptions;
  FMasks := AMasks;
  FNameMasks := TNameMaskSet.Create(AMasks);
  FCancel := ACancel;
  FOnProgress := AOnProgress;
  FOnHits := AOnHits;
  FList := TList<TFindHit>.Create;
  FStack := TStack<TPair<string, Integer>>.Create;
  if Length(AExcluded) > 0 then
    FExcluded := TNameMaskSet.Create(AExcluded);
  if Length(FOpts.SelectedNames) > 0 then
  begin
    FSelected := TDictionary<string, Boolean>.Create;
    for var Name in FOpts.SelectedNames do
      FSelected.AddOrSetValue(Name, True);
  end;
  FArchives := TArchiveRootResolver.Create;
  FLimit := FOpts.MaxResults;
  if FLimit <= 0 then
    FLimit := cFindMaxResults;
end;

destructor TFindWalk.Destroy;
begin
  FNameMasks.Free;
  FArchives.Free;
  FPrevious.Free;
  FContainers.Free;
  FExcluded.Free;
  FSelected.Free;
  FStack.Free;
  FList.Free;
  inherited;
end;

procedure TFindWalk.QueueHits(AForce: Boolean);
begin
  QueueFindHits(FOnHits, FList, FDelivered, FLastHitsTick, AForce);
end;

procedure TFindWalk.ReportProgress(const ADir: string);
begin
  if (FLastProgressTick <> 0) and
     (TThread.GetTickCount - FLastProgressTick < 80) then
    Exit;
  FLastProgressTick := TThread.GetTickCount;
  QueueFindProgress(FOnProgress, FList.Count, ADir);
  QueueHits(False);
end;

{ False when the result limit is reached: the hit is dropped and the walk stops. }
function TFindWalk.AddHit(const APath: string; const SR: TSearchRec;
  AIsDir: Boolean; ALine: Integer; const ASnippet: string): Boolean;
begin
  if FList.Count >= FLimit then
  begin
    FTruncated := True;
    Exit(False);
  end;
  FList.Add(MakeFindHit(APath, SR, AIsDir, ALine, ASnippet));
  QueueHits(False);
  Result := True;
end;

function TFindWalk.VisitFolder(const AFull: string; const SR: TSearchRec; ASelected: Boolean): Boolean;
begin
  if Assigned(FExcluded) and FExcluded.Matches(SR.Name) then
    Exit(True);
  if FOpts.SearchFolders and FNameMasks.Matches(SR.Name) and
     not FindNeedsContent(FOpts) and
     FindEntryPassesFilters(FOpts, True, 0, SR.TimeStamp, SR.Attr) and
     not AddHit(AFull, SR, True, 0, '') then
    Exit(False);
  // A link to an ancestor would make the walk endless.
  if not Assigned(FPrevious) and
     (ASelected or (FOpts.Subdirs and ((FOpts.MaxDepth < 0) or (FDepth < FOpts.MaxDepth)))) and
     not PlatformIsDirectoryLink(SR) then
  begin
    for var Root in FOpts.Roots do
      if SameFileName(IncludeTrailingPathDelimiter(AFull), Root) then
        Exit(True);
    FStack.Push(TPair<string, Integer>.Create(AFull, IfThen(ASelected, 0, FDepth + 1)));
  end;
  Result := True;
end;

function TFindWalk.VisitFile(const AFull: string; const SR: TSearchRec): Boolean;
var
  Line: Integer;
  Snippet: string;
begin
  if FOpts.OnlyExtractable and ((FOpts.TextExtract = nil) or
     not FOpts.TextExtract.Serves(ExtractFileExt(SR.Name))) then
    Exit(True);
  if (not Assigned(FPrevious) or FPrevious.ContainsKey(AFull)) and
     FNameMasks.Matches(SR.Name) and
     FindEntryPassesFilters(FOpts, False, SR.Size, SR.TimeStamp, SR.Attr) and
     FindContentMatch(AFull, FOpts, Line, Snippet) and
     not AddHit(AFull, SR, False, Line, Snippet) then
    Exit(False);
  if (FOpts.SearchArchives and not Assigned(FPrevious)) or
     (Assigned(FContainers) and FContainers.ContainsKey(AFull)) then
    FindInArchive(AFull, FOpts, FMasks, FArchives, FArchiveVfs, FCancel, FList,
      FLimit, FTruncated,
      procedure
      begin
        QueueHits(False);
      end, FExcluded, FDepth, FPrevious);
  Result := not FTruncated;
end;

procedure TFindWalk.ScanDirectory(const ADir: string);
var
  SR: TSearchRec;
  Code: Integer;
  Full: string;
  Go, LimitToSelection: Boolean;
begin
  LimitToSelection := Assigned(FSelected) and (ADir = FOpts.RootPath);
  Code := PlatformFindFirstAny(SafeCombinePath(ADir, '*'), SR);
  try
    while (Code = 0) and not JobCancelRequested(FCancel) do
    begin
      if (SR.Name <> '.') and (SR.Name <> '..') and
         (not LimitToSelection or FSelected.ContainsKey(SR.Name)) then
      begin
        Full := SafeCombinePath(ADir, SR.Name);
        if (SR.Attr and faDirectory) <> 0 then
          Go := VisitFolder(Full, SR, LimitToSelection)
        else
          Go := VisitFile(Full, SR);
        if not Go then
          Break;
      end;
      Code := FindNext(SR);
    end;
  finally
    FindClose(SR);
  end;
end;

procedure TFindWalk.Walk;
var
  Dir, Path, Base, Inner: string;
  SR: TSearchRec;
  Local: TDictionary<string, Boolean>;
begin
  if FOpts.Area.Scope = fscResults then
  begin
    FPrevious := TDictionary<string, Boolean>.Create;
    FContainers := TDictionary<string, Boolean>.Create;
    Local := TDictionary<string, Boolean>.Create;
    try
      for Path in FOpts.Area.Previous do
      begin
        FPrevious.AddOrSetValue(Path, True);
        if SplitArchiveHit(Path, Base, Inner) then
        begin
          FContainers.AddOrSetValue(Base, True);
          Local.AddOrSetValue(Base, True);
        end
        else
          Local.AddOrSetValue(Path, True);
      end;
      for Path in Local.Keys do
      begin
        if JobCancelRequested(FCancel) or FTruncated then
          Break;
        ReportProgress(ExtractFileDir(Path));
        if FindFirst(Path, faAnyFile, SR) = 0 then
        try
          if (SR.Attr and faDirectory) <> 0 then
            VisitFolder(Path, SR, False)
          else
            VisitFile(Path, SR);
        finally
          FindClose(SR);
        end;
      end;
    finally
      Local.Free;
    end;
    Exit;
  end;
  if Length(FOpts.Roots) = 0 then
    FStack.Push(TPair<string, Integer>.Create(FOpts.RootPath, 0))
  else
    for var I := High(FOpts.Roots) downto 0 do
      FStack.Push(TPair<string, Integer>.Create(FOpts.Roots[I], 0));
  while (FStack.Count > 0) and not JobCancelRequested(FCancel) and
    not FTruncated do
  begin
    var Current := FStack.Pop;
    Dir := Current.Key;
    FDepth := Current.Value;
    ReportProgress(Dir);
    ScanDirectory(Dir);
  end;
end;

function TFindWalk.Run(out AHits: TArray<TFindHit>): TVfsError;
begin
  Result := TVfsError.Ok;
  try
    // Explicit locations must exist. PATH can contain stale entries.
    if FOpts.Area.Scope in [fscDrives, fscFolders, fscPanels, fscRoot] then
      for var Root in FOpts.Roots do
      begin
        if JobCancelRequested(FCancel) then
          Break;
        if not TDirectory.Exists(Root) then
        begin
          Result := TVfsError.Make(vecNotFound, 'Path not found', Root);
          Break;
        end;
      end;
    if JobCancelRequested(FCancel) then
      Result := TVfsError.Make(vecCancelled, 'Cancelled', FOpts.RootPath)
    else if (Length(FOpts.Roots) = 0) and (FOpts.Area.Scope <> fscResults) and
      not TDirectory.Exists(FOpts.RootPath) then
      Result := TVfsError.Make(vecNotFound, 'Path not found', FOpts.RootPath)
    else if Result.Code = vecOk then
    begin
      Walk;
      if JobCancelRequested(FCancel) then
        Result := TVfsError.Make(vecCancelled, 'Cancelled', FOpts.RootPath);
    end;
  except
    on E: Exception do
      Result := TVfsError.Make(vecIOError, E.Message, FOpts.RootPath);
  end;
  QueueHits(True);
  AHits := FList.ToArray;
end;

procedure FindFilesAsync(const AOptions: TFindOptions; ACancel: IJobCancelToken;
  AOnProgress: TFindProgressCallback; AOnDone: TFindDoneCallback;
  AOnHits: TFindHitsCallback);
var
  Opts: TFindOptions;
  Cancel: IJobCancelToken;
  OnProgress: TFindProgressCallback;
  OnDone: TFindDoneCallback;
  OnHits: TFindHitsCallback;
  Masks, Excluded: TArray<string>;
begin
  Opts := AOptions;
  Opts.RootPath := ExcludeTrailingPathDelimiter(Trim(Opts.RootPath));
  if (Length(Opts.RootPath) = 2) and (Opts.RootPath[2] = ':') then
    Opts.RootPath := Opts.RootPath + PathDelim;
  if Trim(Opts.Mask) = '' then
    Opts.Mask := '*.*';
  Masks := SplitMasks(Opts.Mask);
  // Resolve named groups on the caller thread before starting the walk.
  Excluded := nil;
  SplitMasksInto(Opts.Area.ExcludeDirs, 0, Excluded);
  Cancel := ACancel;
  OnProgress := AOnProgress;
  OnDone := AOnDone;
  OnHits := AOnHits;

  TThread.CreateAnonymousThread(
    procedure
    var
      Search: TFindWalk;
      Hits: TArray<TFindHit>;
      Err: TVfsError;
      Truncated: Boolean;
    begin
      Search := TFindWalk.Create(Opts, Masks, Excluded, Cancel, OnProgress, OnHits);
      try
        Err := Search.Run(Hits);
        Truncated := Search.Truncated;
      finally
        Search.Free;
      end;

      TThread.Queue(nil,
        procedure
        begin
          if Assigned(OnDone) then
            OnDone(Hits, Err, Truncated);
        end);
    end).Start;
end;

end.

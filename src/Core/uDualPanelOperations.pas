unit uDualPanelOperations;

{ Operations Controller: Isolates MkDir, Rename, and path validation logic
  from uDualPanelWindow.pas. }

interface

uses
  System.SysUtils, System.Classes, System.IOUtils,
  uVfsTypes, uDualPanelTypes, uAssociations, uVfsRegistry, uZipVfs, uPluginHost,
  uWorkspaceVfs, uPanelModel;

type
  TDualPanelOperationsController = class
  public
    class function ValidateFolderSegments(const AName: string; out ACleanName, ASelectName, AErrorMsg: string): Boolean;
    class function PrepareRename(const AName, ASourceName: string;
      out ACleanName, AErrorMsg: string): Boolean;
    class function ValidateRenameName(const AName: string; out AErrorMsg: string): Boolean;
  end;

  TActivateCurrentKind = (ackNone, ackFindGoto, ackHistoryBack, ackNavigate,
    ackZipNavigate, ackView, ackEdit, ackShell, ackCommand);
  /// <summary>Plugin Manager dialog control id: plcDismiss closes via OK/Cancel
  /// (or any unknown id); the rest keep the manager open after the action.</summary>
  TPluginListCommandKind = (plcDismiss, plcUp, plcDown, plcInfo, plcAdd,
    plcRemove, plcSettings, plcPermissions, plcToggle, plcNone);
  TDirectoryExistsFn = reference to function(const APath: string): Boolean;
  /// <summary>Pending cursor name / enter-view memory when NavigateSideTo
  /// leaves or enters a folder.</summary>
  TNavigatePendingSelectKind = (npskNone, npskSelect, npskRememberEnterView);
  TNavigatePendingSelect = record
    Kind: TNavigatePendingSelectKind;
    Name: string;
    ApplyViewPos: Boolean;
    ViewPos: Integer;
    RememberDriveDir: Boolean;
    EnterViewKey: string;
    EnterViewValue: Integer;
  end;
  /// <summary>Where a second Ctrl+B leaves a branch list.</summary>
  TBranchExit = record
    URI: string;
    SelectName: string;
    ApplyViewPos: Boolean;
    ViewPos: Integer;
  end;

function TmpRemoveCommand(const ASources: TArray<string>;
  const ARemove: TProc<TArray<string>>): TProc<string, string>;
/// <summary>One typed file or folder name, split into the name and the
/// extension. A quoted span is one part, so a dot inside it does not end the
/// name. The last dot outside quotes separates the extension. The quote
/// marks are not part of either piece.</summary>
function QuotedCreateNameParts(const ASegment: string; out ABase, AExt: string;
  out AError: string): Boolean;
function ClassifyActivateCurrent(AFindHit, ALeaveSynthetic, AIsDirOrParent,
  AIsZip: Boolean; AAssoc: TAssocAction): TActivateCurrentKind;
/// <summary>Maps a Plugin Manager dialog control id to its action.</summary>
function ClassifyPluginListCommand(const AControlId: string): TPluginListCommandKind;
/// <summary>Archive, find, SFTP or generic plugin on either URI: local-disk
/// parent matching and junction back markers do not apply.</summary>
function NavigationEitherSideIsVirtualView(const AFromUri, AToUri: string): Boolean;
/// <summary>What to select after NavigateSideTo changes the folder, and whether
/// to remember the enter view position. AWorkspaceLinkName is
/// WorkspaceLinkNameForTarget(AFromUri); AFindSessionParent is
/// FindSessionParentFileUri(AFromUri) when AFromUri is find://, else ''.</summary>
function DecideNavigatePendingSelect(const AFromUri, AToCanon: string;
  const AWorkspaceBackUri, AWorkspaceBackTarget, AJunctionBackName,
  AWorkspaceLinkName, AFindSessionParent: string; AEitherSideVirtual: Boolean;
  AHasStoredViewPos: Boolean; AStoredViewPos: Integer;
  AFromCursorIndex, AFromScrollOffset: Integer;
  const ASelectName: string = ''): TNavigatePendingSelect;
/// <summary>Where a second Ctrl+B leaves a branch list. The parent row
/// returns to ARootUri and selects AOriginName, the row that was current
/// when the list opened, at AOriginViewPos. A file or folder row opens its
/// own parent and selects its own name. An empty URI means stay.</summary>
function DecideBranchExit(AOnParentRow: Boolean; const AHitUri, ARootUri,
  AOriginName: string; AOriginViewPos: Integer): TBranchExit;
/// <summary>Entering ws:/// from a plain folder remembers that folder as
/// WorkspaceOriginUri, unless `..` already points back into Workspace.</summary>
function ShouldRememberWorkspaceOrigin(const AToCanon, AFromUri,
  AWorkspaceBackUri: string): Boolean;
/// <summary>The place a panel of a plugin scheme, the Temporary panel or
/// Workspace was first opened from, as seen from AFromUri. '' when AFromUri is
/// an ordinary folder or the origin is not known.</summary>
function CarriedPanelOrigin(const ATab: TTab; const AFromUri: string): string;
/// <summary>Updates WorkspaceBackUri / BackTarget / JunctionBackName for the
/// navigate from AFromUri to AToCanon. ARawNavigateUri is the URI before
/// ResolveVfsUri (junction detection compares the raw link path to Canon).</summary>
procedure ApplyNavigateTabBackMarkers(var ATab: TTab;
  const ARawNavigateUri, AToCanon, AFromUri: string;
  AEitherSideVirtual: Boolean);
/// <summary>Truncate forward history and append ACanon when AAddToHistory,
/// skipping a duplicate of the current tip.</summary>
procedure AppendTabHistoryNavigate(var ATab: TTab; const ACanon: string;
  AAddToHistory: Boolean);
/// <summary>Why AName cannot be the name of a file or folder on this system
/// (the rules of Windows or of Linux, whichever runs); empty when it can.</summary>
function FileNameProblem(const AName: string): string;
/// <summary>True when a local file:/// folder that listed fine before is now
/// vecNotFound: LeaveRemovedFolder may walk up to an existing parent. A path
/// that never listed keeps its error line.</summary>
function ShouldLeaveRemovedFolder(AError: TVfsErrorCode; const ACur,
  AListedOkUri: string): Boolean;
/// <summary>Nearest ancestor file:/// URI whose local path exists, walking
/// ParentFileUri from ACur (ACur itself is not tried). Empty when none does.
/// ADirectoryExists is the path probe.</summary>
function FindExistingParentFileUri(const ACur: string;
  const ADirectoryExists: TDirectoryExistsFn): string;
/// <summary>A local file named like a ZIP whose content is another archive
/// format (a RAR saved as .zip): the 7z plugin reads it by content, the
/// built-in ZIP cannot.</summary>
function ZipNamedFileIsOtherArchive(const AFileUri: string): Boolean;
/// <summary>An encrypted file at or under one of AURIs, entries of the local
/// ZIP the panel at ATabUri shows. The built-in ZIP layer cannot decrypt, so
/// the file is addressed through the 7z backend (AProbeUri).</summary>
function ZipEncryptedProbe(const ATabUri: string; const AURIs: TArray<string>;
  out AArchivePath, AProbeUri: string): Boolean;
/// <summary>URI to open in the viewer/editor: an encrypted ZIP entry goes
/// through the 7z backend when the plugin can resolve it.</summary>
function ReadableArchiveRowUri(const ARow: TPanelRow): string;

/// <summary>Panel sides touched by a PANEL_PLUGIN WindowId invalidate
/// (left=1, right=2, else both).</summary>
function PanelSidesForWindowId(AWindowId: Integer): TArray<TPanelSide>;

/// <summary>True when a pending select name can be applied: non-empty and the
/// model for that side has finished loading.</summary>
function ModelInvalidatedShouldApplyPending(const APendingName: string;
  AModelAssigned, AModelLoading: Boolean): Boolean;

/// <summary>True when deferred directory watches may flush (any pending and
/// both models idle).</summary>
function ModelInvalidatedShouldFlushWatch(ALeftWatch, ARightWatch,
  ABothModelsIdle: Boolean): Boolean;

/// <summary>A directory-watch reload may store the name under the cursor as
/// the pending select. A pinned request (the file or folder just created)
/// has to survive that reload, and so does a request for the other panel.</summary>
function DirWatchMayReplacePendingSelect(APinned: Boolean;
  const APendingName: string; APendingSide, AReloadSide: TPanelSide): Boolean;

/// <summary>A listing that does not contain the requested name. An ordinary
/// request is dropped. A pinned one is kept while the editor for that file is
/// still open, while a new folder has not been created yet, and through the
/// first listing after that (it can finish before the item exists).</summary>
function PendingSelectSurvivesMiss(APinned, AKeepWaiting, AHold: Boolean;
  AMissCount: Integer): Boolean;

implementation

uses
  uDialogTypes, uStrings;

function TmpRemoveCommand(const ASources: TArray<string>;
  const ARemove: TProc<TArray<string>>): TProc<string, string>;
begin
  Result :=
    procedure(AControlId, AValues: string)
    begin
      if DialogCmdIsAccept(AControlId) then
        ARemove(ASources);
    end;
end;

function FileNameProblem(const AName: string): string;
const
  cReserved: array[0..21] of string = ('CON', 'PRN', 'AUX', 'NUL', 'COM1', 'COM2',
    'COM3', 'COM4', 'COM5', 'COM6', 'COM7', 'COM8', 'COM9', 'LPT1', 'LPT2',
    'LPT3', 'LPT4', 'LPT5', 'LPT6', 'LPT7', 'LPT8', 'LPT9');
var
  I, Dot: Integer;
  Stem, Reserved: string;
begin
  Result := '';
  if AName = '' then
    Exit(T('ui.fileName.empty', 'the name is empty'));
  if (AName = '.') or (AName = '..') then
    Exit(T('ui.fileName.dots', 'the name is "." or ".."'));
  if Length(AName) > 255 then
    Exit(T('ui.fileName.long', 'the name is longer than 255 characters'));
  for I := 1 to Length(AName) do
    if (AName[I] < ' ') or (AName[I] = '/') then
      Exit(T('ui.fileName.illegal', 'the name has a character that is not allowed'));
{$IFDEF MSWINDOWS}
  for I := 1 to Length(AName) do
    if CharInSet(AName[I], ['\', ':', '*', '?', '"', '<', '>', '|']) then
      Exit(T('ui.fileName.character', 'the name has a character that is not allowed: %s', [AName[I]]));
  if CharInSet(AName[Length(AName)], [' ', '.']) then
    Exit(T('ui.fileName.ending', 'the name must not end with a space or a dot'));
  Dot := Pos('.', AName);
  if Dot > 0 then
    Stem := Copy(AName, 1, Dot - 1)
  else
    Stem := AName;
  for Reserved in cReserved do
    if SameText(TrimRight(Stem), Reserved) then
      Exit(T('ui.fileName.reserved', '"%s" is a reserved name', [Reserved]));
{$ENDIF}
end;

function ContainsInvalidFolderNameChar(const ASeg: string): Boolean;
begin
  Result := (Pos('<', ASeg) > 0) or (Pos('>', ASeg) > 0) or (Pos(':', ASeg) > 0) or
    (Pos('"', ASeg) > 0) or (Pos('|', ASeg) > 0) or (Pos('?', ASeg) > 0) or
    (Pos('*', ASeg) > 0);
end;

function RemoveQuoteMarks(const AText: string): string;
begin
  Result := StringReplace(AText, '"', '', [rfReplaceAll]);
end;

function QuotedCreateNameParts(const ASegment: string; out ABase, AExt: string;
  out AError: string): Boolean;
var
  I, LastDot: Integer;
  InQuote: Boolean;
begin
  ABase := '';
  AExt := '';
  AError := '';
  InQuote := False;
  LastDot := 0;
  for I := 1 to Length(ASegment) do
    if ASegment[I] = '"' then
      InQuote := not InQuote
    else if (ASegment[I] = '.') and not InQuote then
      LastDot := I;
  if InQuote then
  begin
    AError := 'A quote is not closed';
    Exit(False);
  end;
  if LastDot = 0 then
    ABase := RemoveQuoteMarks(ASegment)
  else
  begin
    ABase := RemoveQuoteMarks(Copy(ASegment, 1, LastDot - 1));
    AExt := RemoveQuoteMarks(Copy(ASegment, LastDot + 1, MaxInt));
  end;
  Result := True;
end;

// Name and extension joined for the disk. A name with no extension that still
// contains dots gets a trailing-dot mark on Windows so the panel does not
// treat the last dot as an extension; the mark is not drawn.
function ComposeCreateDiskName(const ABase, AExt: string): string;
begin
  if AExt <> '' then
    Exit(ABase + '.' + AExt);
{$IFDEF MSWINDOWS}
  if Pos('.', ABase) > 0 then
    Exit(ABase + '.');
{$ENDIF}
  Result := ABase;
end;

// Path separators inside quotes stay in that part. An unclosed quote is an
// error: the mark is syntax, not a character of the name.
function SplitQuotedCreateName(const AName: string; out ARaw: TArray<string>;
  out AError: string): Boolean;
var
  I: Integer;
  InQuote: Boolean;
  Cur: string;

  procedure Push;
  begin
    if Cur = '' then
      Exit;
    SetLength(ARaw, Length(ARaw) + 1);
    ARaw[High(ARaw)] := Cur;
    Cur := '';
  end;

begin
  AError := '';
  SetLength(ARaw, 0);
  InQuote := False;
  Cur := '';
  for I := 1 to Length(AName) do
  begin
    if AName[I] = '"' then
    begin
      InQuote := not InQuote;
      Cur := Cur + '"';
    end
    else if (not InQuote) and ((AName[I] = '/') or (AName[I] = '\')) then
      Push
    else
      Cur := Cur + AName[I];
  end;
  if InQuote then
  begin
    AError := 'A quote is not closed';
    Exit(False);
  end;
  Push;
  Result := True;
end;

class function TDualPanelOperationsController.ValidateFolderSegments(const AName: string;
  out ACleanName, ASelectName, AErrorMsg: string): Boolean;
var
  Name, Norm, Seg, Base, Ext: string;
  Raw, Parts: TArray<string>;
  I: Integer;
begin
  ACleanName := '';
  ASelectName := '';
  AErrorMsg := '';
  Name := Trim(AName);
  while (Name <> '') and ((Name[1] = '/') or (Name[1] = '\')) do
    Delete(Name, 1, 1);
  if Name = '' then
  begin
    AErrorMsg := 'Name is empty';
    Exit(False);
  end;
  if not SplitQuotedCreateName(Name, Raw, AErrorMsg) then
    Exit(False);
  // Rooted is decided on the name the folder will have, quote marks aside.
  Norm := StringReplace(RemoveQuoteMarks(Name), '/', PathDelim, [rfReplaceAll]);
  if TPath.IsPathRooted(Norm) then
  begin
    AErrorMsg := 'Name must be relative to the current folder';
    Exit(False);
  end;
  SetLength(Parts, 0);
  for I := 0 to High(Raw) do
  begin
    if not QuotedCreateNameParts(Raw[I], Base, Ext, AErrorMsg) then
      Exit(False);
    Seg := ComposeCreateDiskName(Base, Ext);
    if Seg = '' then
      Continue;
    // A separator that was quoted did not start a new folder. It also cannot
    // be a character of the name.
    if (Pos('/', Seg) > 0) or (Pos('\', Seg) > 0) then
    begin
      AErrorMsg := 'Name contains invalid characters';
      Exit(False);
    end;
    SetLength(Parts, Length(Parts) + 1);
    Parts[High(Parts)] := Seg;
  end;
  if Length(Parts) = 0 then
  begin
    AErrorMsg := 'Name is empty';
    Exit(False);
  end;
  for I := 0 to High(Parts) do
  begin
    Seg := Parts[I];
    if (Seg = '.') or (Seg = '..') then
    begin
      AErrorMsg := 'Invalid folder name';
      Exit(False);
    end;
    if ContainsInvalidFolderNameChar(Seg) then
    begin
      AErrorMsg := 'Name contains invalid characters';
      Exit(False);
    end;
  end;
  ACleanName := string.Join(PathDelim, Parts);
  ASelectName := Parts[0];
  Result := True;
end;

class function TDualPanelOperationsController.PrepareRename(const AName, ASourceName: string;
  out ACleanName, AErrorMsg: string): Boolean;
begin
{$IFDEF MSWINDOWS}
  ACleanName := CleanRenameInput(AName);
  Result := ValidateRenameName(ACleanName, AErrorMsg);
{$ELSE}
  Result := ValidateRenameName(AName, AErrorMsg);
  if Result then
    ACleanName := DiskNameFromDialogName(AName, ASourceName);
{$ENDIF}
end;

class function TDualPanelOperationsController.ValidateRenameName(const AName: string;
  out AErrorMsg: string): Boolean;
var
  Name, Problem: string;
begin
  AErrorMsg := '';
  Name := Trim(AName);
  if Name = '' then
  begin
    AErrorMsg := T('ui.fileName.missing', 'Name is empty');
    Exit(False);
  end;
  if (Pos('\', Name) > 0) or (Pos('/', Name) > 0) or (Pos(':', Name) > 0) then
  begin
    AErrorMsg := T('ui.fileName.separator', 'Name must not contain path separators');
    Exit(False);
  end;
  Problem := FileNameProblem(Name);
  if Problem <> '' then
  begin
    AErrorMsg := T('ui.job.badName', 'Invalid name: %s', [Problem]);
    Exit(False);
  end;
  Result := True;
end;

function ClassifyPluginListCommand(const AControlId: string): TPluginListCommandKind;
begin
  if AControlId = 'up' then
    Exit(plcUp);
  if AControlId = 'down' then
    Exit(plcDown);
  if AControlId = 'info' then
    Exit(plcInfo);
  if AControlId = 'add' then
    Exit(plcAdd);
  // Del in the list does what the Remove button does: asks, then deletes.
  if (AControlId = 'remove') or (AControlId = cDlgCmdDelete) then
    Exit(plcRemove);
  if AControlId = 'settings' then
    Exit(plcSettings);
  if AControlId = 'permissions' then
    Exit(plcPermissions);
  if AControlId = 'toggle' then
    Exit(plcToggle);
  // Shift+Del in the list: the plugin list has nothing to clear.
  if AControlId = cDlgCmdClearList then
    Exit(plcNone);
  Result := plcDismiss;
end;

function ClassifyActivateCurrent(AFindHit, ALeaveSynthetic, AIsDirOrParent,
  AIsZip: Boolean; AAssoc: TAssocAction): TActivateCurrentKind;
begin
  if AFindHit then
    Exit(ackFindGoto);
  if ALeaveSynthetic then
    Exit(ackHistoryBack);
  if AIsDirOrParent then
    Exit(ackNavigate);
  if AIsZip then
    Exit(ackZipNavigate);
  case AAssoc of
    aaView:
      Result := ackView;
    aaEdit:
      Result := ackEdit;
    aaShell:
      Result := ackShell;
    aaCommand:
      Result := ackCommand;
    aaNavigate:
      Result := ackNavigate;
  else
    Result := ackView;
  end;
end;

function NavigationEitherSideIsVirtualView(const AFromUri, AToUri: string): Boolean;
begin
  Result := HasArchiveChain(AFromUri) or HasArchiveChain(AToUri) or
    IsFindUri(AFromUri) or IsFindUri(AToUri) or
    IsSftpUri(AFromUri) or IsSftpUri(AToUri) or
    IsGenericVfsUri(AFromUri) or IsGenericVfsUri(AToUri);
end;

function DecideNavigatePendingSelect(const AFromUri, AToCanon: string;
  const AWorkspaceBackUri, AWorkspaceBackTarget, AJunctionBackName,
  AWorkspaceLinkName, AFindSessionParent: string; AEitherSideVirtual: Boolean;
  AHasStoredViewPos: Boolean; AStoredViewPos: Integer;
  AFromCursorIndex, AFromScrollOffset: Integer;
  const ASelectName: string): TNavigatePendingSelect;
var
  OldPath, NewPath, ParentPath: string;
begin
  Result.Kind := npskNone;
  Result.Name := '';
  Result.ApplyViewPos := False;
  Result.ViewPos := -1;
  Result.RememberDriveDir := False;
  Result.EnterViewKey := '';
  Result.EnterViewValue := 0;

  // A search hit can point into the search root, just like the ".." row.
  if ASelectName <> '' then
  begin
    Result.Kind := npskSelect;
    Result.Name := ASelectName;
    Result.RememberDriveDir := not AEitherSideVirtual;
    Exit;
  end;

  // Leaving a folder via "..": place cursor on that folder in the parent list.
  // Only THIS tab's workspace-enter marker, not a global dir-link lookup -
  // the other panel at the same disk path must `..` to the disk parent.
  if (AWorkspaceBackUri <> '') and
     SameVfsUri(AFromUri, AWorkspaceBackTarget) and
     SameVfsUri(AToCanon, AWorkspaceBackUri) then
  begin
    Result.Kind := npskSelect;
    if AJunctionBackName <> '' then
      Result.Name := AJunctionBackName
    else
      Result.Name := AWorkspaceLinkName;
    Exit;
  end;

  if AEitherSideVirtual then
  begin
    if SameVfsUri(AToCanon, ParentVfsUri(AFromUri)) then
    begin
      // find:// parent is session root file URI - match via FindSessionParentFileUri
      if IsFindUri(AFromUri) then
      begin
        if SameVfsUri(AToCanon, AFindSessionParent) then
        begin
          Result.Kind := npskSelect;
          Result.Name := '';
        end;
      end
      else
      begin
        Result.Kind := npskSelect;
        Result.Name := VfsUriTitle(AFromUri);
      end;
    end
    else if IsFindUri(AFromUri) and
            SameVfsUri(AToCanon, AFindSessionParent) then
    begin
      Result.Kind := npskSelect;
      Result.Name := '';
    end;
    Exit;
  end;

  OldPath := FileUriToPath(AFromUri);
  NewPath := FileUriToPath(AToCanon);
  Result.RememberDriveDir := True;
  ParentPath := FileUriToPath(ResolveFileUri(ParentFileUri(AFromUri)));
  if (OldPath <> '') and SameLocalPath(NewPath, ParentPath) then
  begin
    Result.Kind := npskSelect;
    Result.Name := FileUriTitle(AFromUri);
    Result.ApplyViewPos := True;
    if AHasStoredViewPos then
      Result.ViewPos := AStoredViewPos
    else
      Result.ViewPos := -1;
  end
  else if (OldPath <> '') and (NewPath <> '') and
          SameLocalPath(OldPath,
            FileUriToPath(ResolveFileUri(ParentFileUri(AToCanon)))) then
  begin
    Result.Kind := npskRememberEnterView;
    Result.EnterViewKey := LowerCase(AFromUri);
    Result.EnterViewValue := AFromCursorIndex - AFromScrollOffset;
  end;
end;

function DecideBranchExit(AOnParentRow: Boolean; const AHitUri, ARootUri,
  AOriginName: string; AOriginViewPos: Integer): TBranchExit;
begin
  Result.URI := '';
  Result.SelectName := '';
  Result.ApplyViewPos := False;
  Result.ViewPos := -1;
  if AOnParentRow then
  begin
    if ARootUri = '' then
      Exit;
    Result.URI := ARootUri;
    Result.SelectName := AOriginName;
    // An empty name never gets applied, and a view offset left pending would
    // move the next selection.
    if AOriginName <> '' then
    begin
      Result.ApplyViewPos := True;
      Result.ViewPos := AOriginViewPos;
    end;
    Exit;
  end;
  if AHitUri = '' then
    Exit;
  Result.URI := ParentFileUri(AHitUri);
  Result.SelectName := FileUriTitle(AHitUri);
  // A volume root has no parent folder. Opening it would stay put.
  if (Result.URI = '') or (Result.SelectName = '') or
     SameVfsUri(Result.URI, AHitUri) then
  begin
    Result.URI := '';
    Result.SelectName := '';
  end;
end;

function ShouldRememberWorkspaceOrigin(const AToCanon, AFromUri,
  AWorkspaceBackUri: string): Boolean;
begin
  Result := IsWorkspaceUri(AToCanon) and not IsWorkspaceUri(AFromUri) and
    (AFromUri <> '') and not IsFindUri(AFromUri) and
    not IsWorkspaceUri(AWorkspaceBackUri);
end;

function IsPluginPanelUri(const AURI: string): Boolean;
begin
  Result := IsSftpUri(AURI) or IsGenericVfsUri(AURI) or IsTmpPanelUri(AURI);
end;

function CarriedPanelOrigin(const ATab: TTab; const AFromUri: string): string;
begin
  Result := '';
  if IsWorkspaceUri(AFromUri) then
    Exit(ATab.WorkspaceOriginUri);
  if not IsPluginPanelUri(AFromUri) then
    Exit;
  if (ATab.WorkspaceBackUri <> '') and not IsPluginPanelUri(ATab.WorkspaceBackUri) and
     not IsWorkspaceUri(ATab.WorkspaceBackUri) then
    Result := ATab.WorkspaceBackUri
  else
    Result := ATab.WorkspaceOriginUri;
end;

procedure ApplyNavigateTabBackMarkers(var ATab: TTab;
  const ARawNavigateUri, AToCanon, AFromUri: string;
  AEitherSideVirtual: Boolean);
var
  OldBackUri, LinkUri, LinkParent, Carried: string;
begin
  Carried := CarriedPanelOrigin(ATab, AFromUri);
  OldBackUri := ATab.WorkspaceBackUri;
  UpdateWorkspaceBackMarker(ATab.WorkspaceBackUri, ATab.WorkspaceBackTarget,
    AFromUri, AToCanon);
  if ATab.WorkspaceBackUri <> OldBackUri then
    ATab.JunctionBackName := '';
  // The first folder of a remote host or of a plugin scheme (wherever in its
  // tree it is entered) gets a `..` row that leads back to the folder the panel
  // came from.
  if ((IsSftpUri(AToCanon) and IsVfsUriNavigationRoot(AToCanon)) or
      IsGenericVfsUri(AToCanon)) and
     not IsSftpUri(AFromUri) and not IsGenericVfsUri(AFromUri) and
     (AFromUri <> '') and not IsFindUri(AFromUri) and
     not IsWorkspaceUri(AFromUri) and not IsTmpPanelUri(AFromUri) then
  begin
    ATab.WorkspaceBackUri := AFromUri;
    ATab.WorkspaceBackTarget := AToCanon;
    ATab.JunctionBackName := '';
  end;
  // Entering a junction/symlink shows its resolved target; `..` there must
  // lead back to the folder that holds the link, not to the target's parent.
  if ((ATab.WorkspaceBackUri = '') or (ATab.JunctionBackName <> '')) and
     not AEitherSideVirtual and not IsWorkspaceUri(ARawNavigateUri) and
     not IsWorkspaceUri(AFromUri) then
  begin
    LinkUri := PathToFileUri(FileUriToPath(ARawNavigateUri));
    LinkParent := ParentFileUri(LinkUri);
    // A link next to its own target shares the parent, but the cursor must
    // still return to the link's name, not to the target's.
    if (LinkParent <> '') and not SameVfsUri(LinkUri, AToCanon) and
       (not SameVfsUri(LinkParent, ParentFileUri(AToCanon)) or
        not SameText(FileUriTitle(LinkUri), FileUriTitle(AToCanon))) then
    begin
      ATab.WorkspaceBackUri := LinkParent;
      ATab.WorkspaceBackTarget := AToCanon;
      ATab.JunctionBackName := FileUriTitle(LinkUri);
    end;
  end;
  // The Temporary panel has no parent of its own; `..` there leads back to the
  // place the panel was opened from. Coming from another plugin panel or
  // Workspace that is the folder the chain started in, so `..` never bounces
  // between the panels.
  if IsTmpPanelUri(AToCanon) and not IsTmpPanelUri(AFromUri) and
     (AFromUri <> '') then
  begin
    if Carried <> '' then
      ATab.WorkspaceBackUri := Carried
    else
      ATab.WorkspaceBackUri := AFromUri;
    ATab.WorkspaceBackTarget := AToCanon;
    ATab.JunctionBackName := '';
  end;
  // The root of a plugin scheme entered from another plugin panel (not a
  // folder of the same scheme) also returns to the chain's starting folder.
  if (Carried <> '') and (IsGenericVfsUri(AToCanon) or IsSftpUri(AToCanon)) and
     IsVfsUriNavigationRoot(AToCanon) and IsPluginPanelUri(AFromUri) and
     not IsGenericVfsUri(AFromUri) and not IsSftpUri(AFromUri) then
  begin
    ATab.WorkspaceBackUri := Carried;
    ATab.WorkspaceBackTarget := AToCanon;
    ATab.JunctionBackName := '';
  end;
end;

procedure AppendTabHistoryNavigate(var ATab: TTab; const ACanon: string;
  AAddToHistory: Boolean);
begin
  if not AAddToHistory then
    Exit;
  if (ATab.HistoryIndex >= 0) and (ATab.HistoryIndex < High(ATab.History)) then
    SetLength(ATab.History, ATab.HistoryIndex + 1);
  if (Length(ATab.History) = 0) or
     not SameVfsUri(ATab.History[High(ATab.History)], ACanon) then
  begin
    SetLength(ATab.History, Length(ATab.History) + 1);
    ATab.History[High(ATab.History)] := ACanon;
  end;
  ATab.HistoryIndex := High(ATab.History);
end;

function ShouldLeaveRemovedFolder(AError: TVfsErrorCode; const ACur,
  AListedOkUri: string): Boolean;
begin
  Result := (AError = vecNotFound) and (ACur <> '') and
    SameVfsUri(ACur, AListedOkUri) and
    SameText(Copy(ACur, 1, 8), 'file:///') and
    not HasArchiveChain(ACur) and
    not IsFindUri(ACur) and
    not IsWorkspaceUri(ACur);
end;

function FindExistingParentFileUri(const ACur: string;
  const ADirectoryExists: TDirectoryExistsFn): string;
var
  Probe, Last: string;
begin
  Result := '';
  if not Assigned(ADirectoryExists) then
    Exit;
  Probe := ParentFileUri(ACur);
  while (Probe <> '') and not ADirectoryExists(FileUriToPath(Probe)) do
  begin
    Last := Probe;
    Probe := ParentFileUri(Probe);
    if SameVfsUri(Probe, Last) then
      Probe := '';
  end;
  Result := Probe;
end;

function ZipNamedFileIsOtherArchive(const AFileUri: string): Boolean;
var
  Backend: IVirtualFileSystem;
  Path: string;
begin
  Result := False;
  if not AFileUri.StartsWith('file:', True) or HasArchiveChain(AFileUri) then
    Exit;
  Path := FileUriToPath(AFileUri);
  if not TFile.Exists(Path) or FileHasZipSignature(Path) then
    Exit;
  Result := GlobalVfsRegistry.TryResolve(PathToSevenZipRootUri(Path), Backend);
end;

function ZipEncryptedProbe(const ATabUri: string; const AURIs: TArray<string>;
  out AArchivePath, AProbeUri: string): Boolean;
var
  S, Base, Probe: string;
  Segs: TArray<string>;
  Backend: IVirtualFileSystem;
begin
  Result := False;
  AArchivePath := '';
  AProbeUri := '';
  if not IsZipArchiveUri(ATabUri) or HostSevenZipDllMissing then
    Exit;
  AArchivePath := ArchiveBasePath(ATabUri);
  if (AArchivePath = '') or
     not GlobalVfsRegistry.TryResolve(PathToSevenZipRootUri(AArchivePath), Backend) then
    Exit;
  for S in AURIs do
    if SplitArchiveUri(S, Base, Segs) and (Length(Segs) = 1) and
       ZipFindEncryptedEntry(ArchiveBaseLocalPath(Base), Segs[0], Probe) then
    begin
      AProbeUri := JoinVfsUri(PathToSevenZipRootUri(AArchivePath), Probe);
      Exit(True);
    end;
end;

function ReadableArchiveRowUri(const ARow: TPanelRow): string;
var
  Backend: IVirtualFileSystem;
begin
  Result := ARow.URI;
  if ARow.IsEncrypted and not ARow.IsDirectory and IsZipArchiveUri(ARow.URI) and
     not HostSevenZipDllMissing and
     GlobalVfsRegistry.TryResolve(ZipEntryToSevenZipUri(ARow.URI), Backend) then
    Result := ZipEntryToSevenZipUri(ARow.URI);
end;

function PanelSidesForWindowId(AWindowId: Integer): TArray<TPanelSide>;
begin
  case AWindowId of
    cPanelWindowIdLeft:
      begin
        SetLength(Result, 1);
        Result[0] := psLeft;
      end;
    cPanelWindowIdRight:
      begin
        SetLength(Result, 1);
        Result[0] := psRight;
      end;
  else
    begin
      SetLength(Result, 2);
      Result[0] := psLeft;
      Result[1] := psRight;
    end;
  end;
end;

function ModelInvalidatedShouldApplyPending(const APendingName: string;
  AModelAssigned, AModelLoading: Boolean): Boolean;
begin
  Result := (APendingName <> '') and AModelAssigned and (not AModelLoading);
end;

function ModelInvalidatedShouldFlushWatch(ALeftWatch, ARightWatch,
  ABothModelsIdle: Boolean): Boolean;
begin
  Result := (ALeftWatch or ARightWatch) and ABothModelsIdle;
end;

function DirWatchMayReplacePendingSelect(APinned: Boolean;
  const APendingName: string; APendingSide, AReloadSide: TPanelSide): Boolean;
begin
  if APinned then
    Exit(False);
  Result := (APendingName = '') or (APendingSide = AReloadSide);
end;

function PendingSelectSurvivesMiss(APinned, AKeepWaiting, AHold: Boolean;
  AMissCount: Integer): Boolean;
begin
  if not APinned then
    Exit(False);
  if AKeepWaiting or AHold then
    Exit(True);
  Result := AMissCount = 0;
end;

end.

unit uFileRecycleBin;

{ Deleting a local path into the Windows Recycle Bin, via the modern
  IFileOperation Shell API with a legacy SHFileOperation fallback. Isolated
  from uFileVfs.pas because this is the only code in the local VFS provider
  that needs COM / Shell headers (Winapi.ShellAPI/ShlObj/ActiveX) - permanent
  delete (uFileVfs.DeleteTree) is plain filesystem I/O and doesn't.

  The Shell runs with its own error UI off (FOF_NOERRORUI): an item it cannot
  recycle is left in place and the whole operation reports "aborted". The
  failed item and its error are taken from the progress sink and returned as
  an error, so the caller can offer a permanent delete; "cancelled" is only
  an abort with no failed item (the user said No to a Shell prompt).
  FOF_WANTNUKEWARNING makes the Shell ask before deleting permanently what
  does not fit in the Recycle Bin. }

interface

uses
  uVfsTypes;

var
  /// <summary>Owner of the Shell's own prompts (the too-big-for-the-Recycle-
  /// Bin warning, UAC): the main window, set by the main form.</summary>
  GRecycleOwnerWindow: NativeUInt = 0;

/// <summary>ACancel is honoured between the Shell's preparation and the moving
/// of an item: the Shell cannot be interrupted while it reads a big tree, but
/// it is told to leave the item in place once it gets that far.</summary>
procedure DeleteToRecycleBin(const APath: string; var AError: TVfsError;
  AOnProgress: TVfsProgressCallback = nil; const ACancel: IJobCancelToken = nil);

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils,
  Winapi.Windows, Winapi.ShellAPI, Winapi.ShlObj, Winapi.ActiveX,
  uStrings;

const
  /// <summary>COPYENGINE_E_USER_CANCELLED.</summary>
  cCopyEngineUserCancelled = DWORD($80270000);

type
  /// <summary>Bridges IFileOperation's own progress notifications (the
  /// Recycle Bin delete runs with FOF_SILENT, so nothing else reports
  /// progress) to AOnProgress. Every method but UpdateProgress/PostDeleteItem
  /// is a required no-op - returning anything other than S_OK from a Pre*
  /// hook would tell the shell to abandon that item.</summary>
  TDeleteProgressSink = class(TInterfacedObject, IFileOperationProgressSink)
  private
    FOnProgress: TVfsProgressCallback;
    FCancel: IJobCancelToken;
    FLastPath: string;
    FFailedPath: string;
    FFailedHR: HResult;
  public
    constructor Create(AOnProgress: TVfsProgressCallback;
      const ACancel: IJobCancelToken);
    /// <summary>First item the Shell could not delete, '' when none.</summary>
    property FailedPath: string read FFailedPath;
    property FailedHR: HResult read FFailedHR;
    function StartOperations: HResult; stdcall;
    function FinishOperations(hrResult: HResult): HResult; stdcall;
    function PreRenameItem(dwFlags: DWORD; const psiItem: IShellItem;
      pszNewName: LPCWSTR): HResult; stdcall;
    function PostRenameItem(dwFlags: DWORD; const psiItem: IShellItem;
      pszNewName: LPCWSTR; hrRename: HResult;
      const psiNewlyCreated: IShellItem): HResult; stdcall;
    function PreMoveItem(dwFlags: DWORD; const psiItem: IShellItem;
      const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR): HResult; stdcall;
    function PostMoveItem(dwFlags: DWORD; const psiItem: IShellItem;
      const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR;
      hrMove: HResult; const psiNewlyCreated: IShellItem): HResult; stdcall;
    function PreCopyItem(dwFlags: DWORD; const psiItem: IShellItem;
      const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR): HResult; stdcall;
    function PostCopyItem(dwFlags: DWORD; const psiItem: IShellItem;
      const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR;
      hrCopy: HResult; const psiNewlyCreated: IShellItem): HResult; stdcall;
    function PreDeleteItem(dwFlags: DWORD; const psiItem: IShellItem): HResult; stdcall;
    function PostDeleteItem(dwFlags: DWORD; const psiItem: IShellItem;
      hrDelete: HResult; const psiNewlyCreated: IShellItem): HResult; stdcall;
    function PreNewItem(dwFlags: DWORD; const psiDestinationFolder: IShellItem;
      pszNewName: LPCWSTR): HResult; stdcall;
    function PostNewItem(dwFlags: DWORD; const psiDestinationFolder: IShellItem;
      pszNewName: LPCWSTR; pszTemplateName: LPCWSTR; dwFileAttributes: DWORD;
      hrNew: HResult; const psiNewItem: IShellItem): HResult; stdcall;
    function UpdateProgress(iWorkTotal: UINT; iWorkSoFar: UINT): HResult; stdcall;
    function ResetTimer: HResult; stdcall;
    function PauseTimer: HResult; stdcall;
    function ResumeTimer: HResult; stdcall;
  end;

constructor TDeleteProgressSink.Create(AOnProgress: TVfsProgressCallback;
  const ACancel: IJobCancelToken);
begin
  inherited Create;
  FOnProgress := AOnProgress;
  FCancel := ACancel;
end;

function TDeleteProgressSink.StartOperations: HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.FinishOperations(hrResult: HResult): HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.PreRenameItem(dwFlags: DWORD; const psiItem: IShellItem;
  pszNewName: LPCWSTR): HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.PostRenameItem(dwFlags: DWORD; const psiItem: IShellItem;
  pszNewName: LPCWSTR; hrRename: HResult;
  const psiNewlyCreated: IShellItem): HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.PreMoveItem(dwFlags: DWORD; const psiItem: IShellItem;
  const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR): HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.PostMoveItem(dwFlags: DWORD; const psiItem: IShellItem;
  const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR;
  hrMove: HResult; const psiNewlyCreated: IShellItem): HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.PreCopyItem(dwFlags: DWORD; const psiItem: IShellItem;
  const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR): HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.PostCopyItem(dwFlags: DWORD; const psiItem: IShellItem;
  const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR;
  hrCopy: HResult; const psiNewlyCreated: IShellItem): HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.PreDeleteItem(dwFlags: DWORD;
  const psiItem: IShellItem): HResult;
begin
  // A failure code here makes the Shell leave this item where it is.
  if JobCancelRequested(FCancel) then
    Result := HResult(cCopyEngineUserCancelled)
  else
    Result := S_OK;
end;

function TDeleteProgressSink.PostDeleteItem(dwFlags: DWORD; const psiItem: IShellItem;
  hrDelete: HResult; const psiNewlyCreated: IShellItem): HResult;
var
  PathPtr: LPWSTR;
begin
  Result := S_OK;
  if not Assigned(psiItem) then
    Exit;
  // SIGDN_FILESYSPATH, not SIGDN_NORMALDISPLAY: the job popup shows this as
  // a real path (ellipsized like every other path it displays), not a bare
  // display name.
  if Succeeded(psiItem.GetDisplayName(SIGDN_FILESYSPATH, PathPtr)) then
  begin
    FLastPath := PathPtr;
    CoTaskMemFree(PathPtr);
  end;
  // The user's No to a Shell prompt is a cancel, not a failed item.
  if Failed(hrDelete) and (FFailedPath = '') and
     (DWORD(hrDelete) <> cCopyEngineUserCancelled) and
     ((DWORD(hrDelete) and $FFFF) <> ERROR_CANCELLED) then
  begin
    FFailedPath := FLastPath;
    FFailedHR := hrDelete;
  end;
end;

function TDeleteProgressSink.PreNewItem(dwFlags: DWORD;
  const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR): HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.PostNewItem(dwFlags: DWORD;
  const psiDestinationFolder: IShellItem; pszNewName: LPCWSTR;
  pszTemplateName: LPCWSTR; dwFileAttributes: DWORD; hrNew: HResult;
  const psiNewItem: IShellItem): HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.UpdateProgress(iWorkTotal: UINT; iWorkSoFar: UINT): HResult;
var
  OnProgress: TVfsProgressCallback;
  Path, Name: string;
  Done, Total: Int64;
begin
  Result := S_OK;
  if not Assigned(FOnProgress) or (iWorkTotal = 0) then
    Exit;
  OnProgress := FOnProgress;
  Path := FLastPath;
  Name := TPath.GetFileName(Path);
  Done := iWorkSoFar;
  Total := iWorkTotal;
  TThread.Queue(nil,
    procedure
    begin
      OnProgress(Done, Total, Name, 0, 0, Path, '');
    end);
end;

function TDeleteProgressSink.ResetTimer: HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.PauseTimer: HResult;
begin
  Result := S_OK;
end;

function TDeleteProgressSink.ResumeTimer: HResult;
begin
  Result := S_OK;
end;

function ShellDeleteErrorMessage(ACode: Integer): string;
begin
  // SHFileOperation uses its own pre-Win32 codes (not GetLastError).
  case ACode of
    $75: // DE_OPCANCELLED
      Result := 'Cancelled';
    $78: // DE_ACCESSDENIEDSRC
      Result := 'Access denied - cannot move to Recycle Bin ' +
        '(run as Administrator, or Shift+F8 for permanent delete)';
    $79: // DE_PATHTOODEEP
      Result := 'Path too deep for Recycle Bin';
    $7C: // DE_INVALIDFILES
      Result := 'Invalid path';
    $7D: // DE_DESTSAMETREE
      Result := 'Invalid recycle destination';
  else
    Result := Format('Recycle Bin failed (code %d)', [ACode]);
  end;
end;

const
  // The Shell copy engine reports its own HRESULTs (facility 0x27), not
  // 0x8007xxxx: COPYENGINE_E_ACCESS_DENIED_SRC / _DEST.
  cCopyEngineAccessDeniedSrc = HRESULT($80270021);
  cCopyEngineAccessDeniedDest = HRESULT($80270022);

function HResultIsAccessDenied(AHR: HRESULT): Boolean;
begin
  Result := ((DWORD(AHR) and $FFFF0000) = $80070000) and
      ((DWORD(AHR) and $FFFF) = ERROR_ACCESS_DENIED) or
    (AHR = cCopyEngineAccessDeniedSrc) or (AHR = cCopyEngineAccessDeniedDest);
end;

function HResultDeleteErrorMessage(AHR: HRESULT): string;
var
  Code: DWORD;
begin
  if HResultIsAccessDenied(AHR) then
    Exit('Access denied - cannot move to Recycle Bin ' +
      '(run as Administrator, or Shift+F8 for permanent delete)');
  // HRESULT with FACILITY_WIN32: 0x8007xxxx
  if (DWORD(AHR) and $FFFF0000) = $80070000 then
  begin
    Code := DWORD(AHR) and $FFFF;
    case Code of
      ERROR_ACCESS_DENIED:
        Exit('Access denied - cannot move to Recycle Bin ' +
          '(run as Administrator, or Shift+F8 for permanent delete)');
      ERROR_SHARING_VIOLATION:
        Exit('File is in use by another process');
      ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND:
        Exit('Path not found');
      ERROR_CANCELLED:
        Exit('Cancelled');
    end;
    Result := SysErrorMessage(Code);
    if Result <> '' then
      Exit;
  end;
  Result := Format('Recycle Bin failed (HRESULT 0x%x)', [AHR]);
end;

function DeleteToRecycleBinIFileOp(const APath: string; var AError: TVfsError;
  AOnProgress: TVfsProgressCallback; const ACancel: IJobCancelToken): Boolean;
var
  Op: IFileOperation;
  Item: IShellItem;
  Sink: IFileOperationProgressSink;
  SinkObj: TDeleteProgressSink;
  Cookie: DWORD;
  Advised: Boolean;
  HR: HRESULT;
  Aborted: BOOL;
  Full: string;
begin
  Result := False;
  Cookie := 0;
  Full := TPath.GetFullPath(APath);
  HR := CoCreateInstance(CLSID_FileOperation, nil, CLSCTX_INPROC_SERVER,
    IID_IFileOperation, Op);
  if Failed(HR) then
    Exit;

  // No UAC prompt here: this runs once per selected item, so a protected
  // folder would ask for every file. An access-denied item comes back as an
  // error and the job offers to repeat the rest with administrator rights (uElevatedVfs).
  HR := Op.SetOperationFlags(FOF_ALLOWUNDO or FOF_NOCONFIRMATION or FOF_SILENT or
    FOF_NOERRORUI or FOF_WANTNUKEWARNING);
  if GRecycleOwnerWindow <> 0 then
    Op.SetOwnerWindow(HWND(GRecycleOwnerWindow));
  if Failed(HR) then
  begin
    AError := TVfsError.Make(vecIOError, HResultDeleteErrorMessage(HR),
      PathToFileUri(Full));
    Exit;
  end;

  HR := SHCreateItemFromParsingName(PWideChar(Full), nil, IID_IShellItem, Item);
  if Failed(HR) then
  begin
    AError := TVfsError.Make(vecIOError, HResultDeleteErrorMessage(HR),
      PathToFileUri(Full));
    Exit;
  end;

  HR := Op.DeleteItem(Item, nil);
  if Failed(HR) then
  begin
    AError := TVfsError.Make(vecIOError, HResultDeleteErrorMessage(HR),
      PathToFileUri(Full));
    Exit;
  end;

  // Always advised: the sink also records the item the Shell failed on.
  SinkObj := TDeleteProgressSink.Create(AOnProgress, ACancel);
  Sink := SinkObj;
  Advised := Succeeded(Op.Advise(Sink, Cookie));
  // The Shell walks the whole tree before it reports anything; until its first
  // progress notification the job shows the item as being prepared.
  if Assigned(AOnProgress) then
    TThread.Queue(nil,
      procedure
      begin
        AOnProgress(0, -1, Full, 0, 0, '', '');
      end);
  try
    HR := Op.PerformOperations;
  finally
    if Advised then
      Op.Unadvise(Cookie);
  end;
  if not (LocalPathIsFile(Full) or LocalPathIsDirectory(Full)) then
    Exit(True); // gone despite HRESULT noise
  if JobCancelRequested(ACancel) then
  begin
    AError := TVfsError.Make(vecCancelled, 'Cancelled', PathToFileUri(Full));
    Exit;
  end;
  // An item the Shell could not recycle: an error for the caller to act on,
  // whatever the operation as a whole reports.
  if SinkObj.FailedPath <> '' then
  begin
    if HResultIsAccessDenied(SinkObj.FailedHR) then
      AError := TVfsError.Make(vecAccessDenied, HResultDeleteErrorMessage(SinkObj.FailedHR),
        PathToFileUri(SinkObj.FailedPath))
    else
      AError := TVfsError.Make(vecIOError, HResultDeleteErrorMessage(SinkObj.FailedHR),
        PathToFileUri(SinkObj.FailedPath));
    Exit;
  end;
  if Failed(HR) then
  begin
    if (DWORD(HR) and $FFFF) = ERROR_CANCELLED then
      AError := TVfsError.Make(vecCancelled, 'Cancelled', PathToFileUri(Full))
    else if HResultIsAccessDenied(HR) then
      AError := TVfsError.Make(vecAccessDenied, HResultDeleteErrorMessage(HR),
        PathToFileUri(Full))
    else
      AError := TVfsError.Make(vecIOError, HResultDeleteErrorMessage(HR),
        PathToFileUri(Full));
    Exit;
  end;

  Aborted := False;
  Op.GetAnyOperationsAborted(Aborted);
  if Aborted then
  begin
    AError := TVfsError.Make(vecCancelled, 'Cancelled', PathToFileUri(Full));
    Exit;
  end;
  AError := TVfsError.Make(vecIOError,
    'Delete verification failed: path still exists', PathToFileUri(Full));
end;

procedure DeleteToRecycleBin(const APath: string; var AError: TVfsError;
  AOnProgress: TVfsProgressCallback; const ACancel: IJobCancelToken);
var
  Op: TSHFileOpStructW;
  Buf: PWideChar;
  Len: Integer;
  Path: string;
  Res: Integer;
  HR: HRESULT;
begin
  // The Shell drops a space or dot at the end of a name and would recycle the
  // neighbour without it. The caller offers a permanent delete instead.
  if PathHasBlankEndedName(APath) then
  begin
    AError := TVfsError.Make(vecNotSupported,
      T('ui.deleteError.recycleBlankEnded',
        'The Recycle Bin cannot take a name ending in a space or a dot'),
      PathToFileUri(APath));
    Exit;
  end;
  Path := ExcludeTrailingPathDelimiter(TPath.GetFullPath(APath));
  if Path = '' then
  begin
    AError := TVfsError.Make(vecInvalidURI, 'Invalid path', PathToFileUri(APath));
    Exit;
  end;
  if not (LocalPathIsFile(Path) or LocalPathIsDirectory(Path)) then
  begin
    AError := TVfsError.Make(vecNotFound, 'Path not found', PathToFileUri(Path));
    Exit;
  end;

  // Shell recycle APIs need COM on this thread (anonymous workers have none).
  HR := CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  if Failed(HR) and (HR <> RPC_E_CHANGED_MODE) then
  begin
    AError := TVfsError.Make(vecIOError,
      'Recycle Bin unavailable (COM init failed)', PathToFileUri(Path));
    Exit;
  end;
  Buf := nil;
  try
    // Prefer modern IFileOperation (Explorer path + UAC elevation prompt).
    AError := TVfsError.Ok;
    AError.URI := PathToFileUri(Path);
    if DeleteToRecycleBinIFileOp(Path, AError, AOnProgress, ACancel) then
      Exit;
    if AError.Code <> vecOk then
      Exit; // real failure from IFileOperation - do not hide behind SHFileOp

    // Fallback: legacy SHFileOperation.
    AError := TVfsError.Ok;
    AError.URI := PathToFileUri(Path);
    Len := Length(Path);
    GetMem(Buf, (Len + 2) * SizeOf(WideChar));
    if Len > 0 then
      Move(PWideChar(Path)^, Buf^, Len * SizeOf(WideChar));
    Buf[Len] := #0;
    Buf[Len + 1] := #0;

    FillChar(Op, SizeOf(Op), 0);
    Op.Wnd := HWND(GRecycleOwnerWindow);
    Op.wFunc := FO_DELETE;
    Op.pFrom := Buf;
    Op.pTo := nil;
    Op.fFlags := FOF_ALLOWUNDO or FOF_NOCONFIRMATION or FOF_SILENT or FOF_NOERRORUI or
      FOF_WANTNUKEWARNING;

    Res := SHFileOperationW(Op);
    if not (LocalPathIsFile(Path) or LocalPathIsDirectory(Path)) then
      Exit;
    // Without a per-item report the legacy API cannot tell a user No from a
    // failed item: an abort with an error code is an error, not a cancel.
    if Op.fAnyOperationsAborted and (Res = 0) then
    begin
      AError := TVfsError.Make(vecCancelled, 'Cancelled', PathToFileUri(Path));
      Exit;
    end;
    if Res <> 0 then
    begin
      if Res = $78 then
        AError := TVfsError.Make(vecAccessDenied, ShellDeleteErrorMessage(Res),
          PathToFileUri(Path))
      else
        AError := TVfsError.Make(vecIOError, ShellDeleteErrorMessage(Res),
          PathToFileUri(Path));
      Exit;
    end;
    AError := TVfsError.Make(vecIOError,
      'Delete verification failed: path still exists', PathToFileUri(Path));
  finally
    if Buf <> nil then
      FreeMem(Buf);
    if Succeeded(HR) then
      CoUninitialize;
  end;
end;

end.

unit TestCopyInPlaceName;

{ Shift+F5 and a same-folder paste of one item open the copy-in-place dialog
  with the first free name filled in. A file keeps its extension. A folder
  gets the counter at the end of its name. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestCopyInPlaceName = class
  public
    [Test] procedure FreeNameIsFilledIn;
    [Test] procedure ShiftF5UsesTheSameName;
    [Test] procedure FolderNameStaysWhole;
    [Test] procedure NoExtensionMarkIsHiddenInDialog;
    [Test] procedure RenameHidesNoExtensionMark;
  end;

implementation

uses
  System.SysUtils, System.IOUtils,
  uDialogHost, uDualPanelUiTypes, uPlatformPaths, uVfsTypes, uDualPanelFileDialogs;

function MakeController(ADialog: TDialogHost; const ARemember: TFileOpRememberUri;
  const ATryGet: TFileOpTryGetItem): TFileOpDialogController;
begin
  Result := TFileOpDialogController.Create(ADialog,
    procedure(const AControlId, AValuesJson: string) begin end,
    procedure(AKind: THostDialogKind) begin end,
    procedure begin end,
    nil, nil, nil, nil, nil, nil, nil,
    ATryGet, ARemember,
    nil, nil, nil, nil, nil, nil, nil);
end;

procedure TTestCopyInPlaceName.FreeNameIsFilledIn;
var
  Dir, SourcePath, Uri, Remembered: string;
  Dialog: TDialogHost;
  C: TFileOpDialogController;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-copy-in-place-' +
    TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  SourcePath := TPath.Combine(Dir, 'report.pdf');
  TFile.WriteAllText(SourcePath, 'a');
  TFile.WriteAllText(TPath.Combine(Dir, 'report (2).pdf'), 'b');
  Uri := PathToFileUri(SourcePath);
  Remembered := '';
  Dialog := TDialogHost.Create(nil);
  C := MakeController(Dialog,
    procedure(const AUri: string)
    begin
      Remembered := AUri;
    end, nil);
  try
    C.BeginCopyInPlaceOf('report.pdf', Uri);
    Assert.IsTrue(Dialog.Visible, 'the name dialog opens');
    Assert.AreEqual('report (3).pdf', Dialog.GetInputValue('name'),
      'the first free name is filled in');
    Assert.AreEqual(Uri, Remembered, 'the source is the item being copied');
  finally
    C.Free;
    Dialog.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestCopyInPlaceName.ShiftF5UsesTheSameName;
var
  Dir, SourcePath, Uri: string;
  Dialog: TDialogHost;
  C: TFileOpDialogController;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-copy-in-place-' +
    TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  SourcePath := TPath.Combine(Dir, 'report.pdf');
  TFile.WriteAllText(SourcePath, 'a');
  Uri := PathToFileUri(SourcePath);
  Dialog := TDialogHost.Create(nil);
  C := MakeController(Dialog, nil,
    function(out AName, AUri, ATargetUri: string; out AIsParent: Boolean): Boolean
    begin
      AName := 'report.pdf';
      AUri := Uri;
      ATargetUri := '';
      AIsParent := False;
      Result := True;
    end);
  try
    C.BeginCopyInPlace;
    Assert.IsTrue(Dialog.Visible, 'Shift+F5 opens the name dialog');
    Assert.AreEqual('report (2).pdf', Dialog.GetInputValue('name'),
      'the original name is not offered');
  finally
    C.Free;
    Dialog.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestCopyInPlaceName.FolderNameStaysWhole;
var
  Dir, Folder, Uri: string;
  Dialog: TDialogHost;
  C: TFileOpDialogController;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-copy-in-place-' +
    TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  Folder := TPath.Combine(Dir, 'notes.v1');
  TDirectory.CreateDirectory(Folder);
  Uri := PathToFileUri(Folder);
  Dialog := TDialogHost.Create(nil);
  C := MakeController(Dialog, nil, nil);
  try
    C.BeginCopyInPlaceOf('notes.v1', Uri);
    Assert.IsTrue(Dialog.Visible, 'the name dialog opens for a folder');
    Assert.AreEqual('notes.v1 (2)', Dialog.GetInputValue('name'),
      'a folder is not split at a dot');
  finally
    C.Free;
    Dialog.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestCopyInPlaceName.NoExtensionMarkIsHiddenInDialog;
var
  Dir, SourcePath, Uri: string;
  Dialog: TDialogHost;
  C: TFileOpDialogController;
begin
  if PlatformPosixPaths then
  begin
    Assert.Pass;
    Exit;
  end;
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-copy-in-place-' +
    TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  SourcePath := TPath.Combine(Dir, 'AquaSnap Pro 1.24.1 Portable.');
  TFile.WriteAllText(WinApiPath(SourcePath), 'a');
  Uri := PathToFileUri(SourcePath);
  Dialog := TDialogHost.Create(nil);
  C := MakeController(Dialog, nil, nil);
  try
    C.BeginCopyInPlaceOf('AquaSnap Pro 1.24.1 Portable.', Uri);
    Assert.IsTrue(Dialog.Visible, 'the name dialog opens');
    Assert.AreEqual('AquaSnap Pro 1.24.1 Portable (2)', Dialog.GetInputValue('name'),
      'the no-extension mark is not shown');
  finally
    C.Free;
    Dialog.Free;
    TFile.Delete(WinApiPath(SourcePath));
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestCopyInPlaceName.RenameHidesNoExtensionMark;
var
  Dir, SourcePath, Uri: string;
  Dialog: TDialogHost;
  C: TFileOpDialogController;
begin
  if PlatformPosixPaths then
  begin
    Assert.Pass;
    Exit;
  end;
  Dir := TPath.Combine(TPath.GetTempPath, 'mtn2-copy-in-place-' +
    TPath.GetGUIDFileName(False));
  TDirectory.CreateDirectory(Dir);
  SourcePath := TPath.Combine(Dir, 'AquaSnap Pro 1.24.1 Portable.');
  TFile.WriteAllText(WinApiPath(SourcePath), 'a');
  Uri := PathToFileUri(SourcePath);
  Dialog := TDialogHost.Create(nil);
  C := MakeController(Dialog, nil,
    function(out AName, AUri, ATargetUri: string; out AIsParent: Boolean): Boolean
    begin
      AName := 'AquaSnap Pro 1.24.1 Portable.';
      AUri := Uri;
      ATargetUri := '';
      AIsParent := False;
      Result := True;
    end);
  try
    C.BeginRename;
    Assert.IsTrue(Dialog.Visible, 'the rename dialog opens');
    Assert.AreEqual('AquaSnap Pro 1.24.1 Portable', Dialog.GetInputValue('name'),
      'the no-extension mark is not shown');
  finally
    C.Free;
    Dialog.Free;
    TFile.Delete(WinApiPath(SourcePath));
    TDirectory.Delete(Dir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestCopyInPlaceName);

end.

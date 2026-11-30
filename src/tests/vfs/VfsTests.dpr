program VfsTests;

{ DUnitX runner for the vfs tests; run them with ..\run-tests.ps1. A new
  Test*.pas fixture unit in this folder must be added to the uses clause. }

{$APPTYPE CONSOLE}
{$STRONGLINKTYPES ON}
{$R '..\..\MTN2.dres'}

uses
  uTestRunner in '..\common\uTestRunner.pas',
  uElevatedHelper,
  TestCopyIntoSelf in 'TestCopyIntoSelf.pas',
  TestSameFileTransfer in 'TestSameFileTransfer.pas',
  TestUnreadableFolder in 'TestUnreadableFolder.pas',
  TestMoveSourceChanges in 'TestMoveSourceChanges.pas',
  TestCopyLockedSource in 'TestCopyLockedSource.pas',
  TestCopyStaging in 'TestCopyStaging.pas',
  TestCopyErrorResolver in 'TestCopyErrorResolver.pas',
  TestCopySkipMerge in 'TestCopySkipMerge.pas',
  TestJobBackgroundNotice in 'TestJobBackgroundNotice.pas',
  TestCreateLink in 'TestCreateLink.pas',
  TestDeleteErrorResolver in 'TestDeleteErrorResolver.pas',
  TestDeleteLinks in 'TestDeleteLinks.pas',
  TestDeleteProgress in 'TestDeleteProgress.pas',
  TestVolumeRootGuard in 'TestVolumeRootGuard.pas',
  TestDirWatchSlowDrive in 'TestDirWatchSlowDrive.pas',
  TestDriveInfo in 'TestDriveInfo.pas',
  TestDriveUnc in 'TestDriveUnc.pas',
  TestElevatedHelper in 'TestElevatedHelper.pas',
  TestExternalTools in 'TestExternalTools.pas',
  TestFileCompare in 'TestFileCompare.pas',
  TestCloudFiles in 'TestCloudFiles.pas',
  TestFileFind in 'TestFileFind.pas',
  TestFileVfsScanner in 'TestFileVfsScanner.pas',
  TestLongPaths in 'TestLongPaths.pas',
  TestRecycleBin in 'TestRecycleBin.pas',
  TestRecycleBinFailure in 'TestRecycleBinFailure.pas',
  TestLocalPathLayer in 'TestLocalPathLayer.pas',
  TestResolveLocalDirPath in 'TestResolveLocalDirPath.pas',
  TestSevenZipUri in 'TestSevenZipUri.pas',
  TestZipEncryptedEntries in 'TestZipEncryptedEntries.pas',
  TestSpacedNames in 'TestSpacedNames.pas',
  TestPosixPaths in 'TestPosixPaths.pas',
  TestPosixDrives in 'TestPosixDrives.pas',
  TestElevatedSudo in 'TestElevatedSudo.pas',
  TestPosixTrash in 'TestPosixTrash.pas',
  TestOpenAsArchive in 'TestOpenAsArchive.pas',
  TestPluginTransfers in 'TestPluginTransfers.pas',
  TestSftpVfs in 'TestSftpVfs.pas',
  TestMergeDownload in 'TestMergeDownload.pas',
  TestCopyStreams in 'TestCopyStreams.pas',
  TestRewriteFile in 'TestRewriteFile.pas',
  TestReadFailure in 'TestReadFailure.pas',
  TestSystemFileClipboard in 'TestSystemFileClipboard.pas',
  TestSshConnections in 'TestSshConnections.pas',
  TestUserAssociations in 'TestUserAssociations.pas',
  TestVfsDelete in 'TestVfsDelete.pas',
  TestVfsRegistry in 'TestVfsRegistry.pas',
  TestGenericVfsUri in 'TestGenericVfsUri.pas',
  TestVfsUtils in 'TestVfsUtils.pas',
  TestWinFileAttr in 'TestWinFileAttr.pas',
  TestWinFileClipboard in 'TestWinFileClipboard.pas',
  TestZipNames in 'TestZipNames.pas',
  TestZipSafety in 'TestZipSafety.pas',
  TestZipLargeListing in 'TestZipLargeListing.pas';

begin
  // TestElevatedHelper starts this program again as the helper process.
  if ElevatedHelperRequested then
  begin
    ExitCode := RunElevatedHelper;
    Exit;
  end;
  RunRegisteredTests;
end.

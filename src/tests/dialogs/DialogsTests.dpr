program DialogsTests;

{ DUnitX runner for the dialogs tests; run them with ..\run-tests.ps1. A new
  Test*.pas fixture unit in this folder must be added to the uses clause. }

{$APPTYPE CONSOLE}
{$STRONGLINKTYPES ON}
{$R '..\..\MTN2.dres'}

uses
  uTestRunner in '..\common\uTestRunner.pas',
  TestAskSaveRoundTrip in 'TestAskSaveRoundTrip.pas',
  TestColorPickerControl in 'TestColorPickerControl.pas',
  TestDatePickerControl in 'TestDatePickerControl.pas',
  TestConsoleSettings in 'TestConsoleSettings.pas',
  TestCopyInPlaceName in 'TestCopyInPlaceName.pas',
  TestDialogHistory in 'TestDialogHistory.pas',
  TestDialogScroll in 'TestDialogScroll.pas',
  TestDialogTabs in 'TestDialogTabs.pas',
  TestSettingsPages in 'TestSettingsPages.pas',
  TestDialogScreenFit in 'TestDialogScreenFit.pas',
  TestDialogMnemonics in 'TestDialogMnemonics.pas',
  TestDialogAlignment in 'TestDialogAlignment.pas',
  TestDialogButtonLayout in 'TestDialogButtonLayout.pas',
  TestDialogTranslatedFit in 'TestDialogTranslatedFit.pas',
  TestDialogCaptionFit in 'TestDialogCaptionFit.pas',
  TestDialogTranslation in 'TestDialogTranslation.pas',
  TestDialogJson in 'TestDialogJson.pas',
  TestDialogHostExtracts in 'TestDialogHostExtracts.pas',
  TestDialogInputRouting in 'TestDialogInputRouting.pas',
  TestDialogClickRouting in 'TestDialogClickRouting.pas',
  TestDialogRenderer in 'TestDialogRenderer.pas',
  TestDisplaySettings in 'TestDisplaySettings.pas',
  TestReplaceAskDialog in 'TestReplaceAskDialog.pas',
  TestFolderHotlistDialog in 'TestFolderHotlistDialog.pas',
  TestHistoryDialogs in 'TestHistoryDialogs.pas',
  TestIOErrorAskDialog in 'TestIOErrorAskDialog.pas',
  TestPanelFilterDialog in 'TestPanelFilterDialog.pas',
  TestSetAttrDialog in 'TestSetAttrDialog.pas',
  TestSetAttrExtras in 'TestSetAttrExtras.pas',
  TestDialogReadOnlyInput in 'TestDialogReadOnlyInput.pas',
  TestDialogHotKeyInput in 'TestDialogHotKeyInput.pas',
  TestInputLineControlChars in 'TestInputLineControlChars.pas',
  TestDialogDisabledFields in 'TestDialogDisabledFields.pas',
  TestSetModeDialog in 'TestSetModeDialog.pas',
  TestThemeDialogs in 'TestThemeDialogs.pas',
  TestSshConnectionsDialog in 'TestSshConnectionsDialog.pas',
  TestPluginDialogs in 'TestPluginDialogs.pas',
  TestDialogLiveUpdate in 'TestDialogLiveUpdate.pas';

begin
  RunRegisteredTests;
end.

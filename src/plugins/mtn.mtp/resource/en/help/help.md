# Portable devices (MTP)

On Windows the plugin opens phone storage through Windows Portable Devices. It works without adb, the Android SDK or USB debugging.

1. Connect the phone with a USB data cable and unlock it.
2. Select File transfer (MTP) in the phone's USB notification. Allow access if prompted.
3. Press Alt+F1 or Alt+F2 and choose **Portable devices (MTP)** (`mtp:///`). Open the phone, then its internal storage or memory card. The code in brackets distinguishes devices of the same model.

Open a local folder in the other panel. F5 copies files between the computer and the phone. F3 opens the viewer, F4 opens the editor, F6 renames an item in the same folder, F7 creates a folder and F8 permanently deletes a file or an empty folder.

Write and overwrite support depends on the device. If a file cannot be replaced, save it under a new name. To copy between phones, use a local folder in between.

If the list is empty, check whether Windows File Explorer shows the phone and refresh the panel with Ctrl+R. Charging mode does not expose files. For USB debugging, enable **Android (ADB)** separately in the plugin settings.

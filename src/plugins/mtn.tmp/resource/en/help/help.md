# Temporary panel

**Temporary** in the drive list (**Alt+F1** or **Alt+F2**) opens `tmp:///`. The list can contain files and folders from different locations.

Open the Temporary panel opposite the source panel and press **F5** in the source panel to add files and folders to the list without copying them. In the Temporary panel, **F7** removes entries from the list after confirmation. **F8** deletes the actual files and folders from disk.

- Plugins menu, Panel from command output: runs a command and lists the existing file and folder names it prints.
- Plugins menu, Find duplicate files: scans the folder of the active panel and lists files with identical content.
- Plugins menu, Mark duplicate copies: after that search, marks the spare copies in the temporary panel. One copy per group stays unmarked: the newest, the oldest or the one with the shortest path; or every copy under a chosen folder stays, and groups with no copy there are left alone. Files changed since the search are not marked. Nothing is deleted until F8.
- F5 and F6 copy and move the listed files like in any panel.

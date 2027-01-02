# Ignored files

Choose **Plugins – Edit ignore list** for the file or folder under the cursor. The dialog describes each existing rule file in the current folder that matches the configured masks. To select a hidden item, turn off hiding in the plugin settings first.

Select a list and choose **Ignore** or **Stop ignoring**. For pattern lists, the command puts a rule for this name at the end of the file, such as `/build/` or `!/report.log`. Other files matching `*.log` stay ignored. Other sources or an ignored parent folder can still exclude the item.

In `exclude.rcj`, the command adds a separate `/XF` line for a file or `/XD` for a folder. It can remove a standalone entry for one name. Use the editor for shared masks or lines with multiple names. Editing supports UTF-8 files up to 1 MB.

By default, the plugin dims names in both panels. Entries remain visible and selectable. The cursor, selection and explicit colors from other plugins take priority. On Windows only local fixed drives are scanned.

Enable **Hide ignored items instead of dimming** to remove matching rows from both panels and clear their selection. This option is off by default. **Apply to files** and **Apply to folders** work in either mode. Hiding works even at 0% dimming. Turn it off to see the items again with the saved dimming percentage. Files on disk are unchanged.

In the Plugins menu, **Why is this file ignored?** checks the file or folder under the cursor. The dialog shows the rule file, line number and pattern, including rules that exclude a parent folder. **Open in editor** jumps to that line. When Git and another source both exclude the item, the dialog shows the Git rule.

Enter rule file names or masks separated by semicolons in the plugin settings. `*` matches zero or more characters and `?` matches one character. An empty field restores the default `.*ignore;exclude.rcj`. Parent lookup and dimming for both files and folders are enabled by default.

`.*ignore` matches `.ignore`, `.gitignore`, `.geminiignore` and `.obsidianignore`. Each folder is checked in list order. Matches for each mask are sorted by name and each file is read once.

With parent lookup enabled, rules apply from the repository or drive root down to the current folder. If a name or mask matches `.gitignore`, the plugin uses `git check-ignore` in a working tree. Other sources can still match tracked files.

Other rule files and the fallback when Git is unavailable use Directory Sync patterns. For example, `*.log` matches log files, `!keep.log` makes an exception and `build/` matches a folder and its contents. The plugin reads Robocopy `/XD` and `/XF` lists in `exclude.rcj`.

The preview compares file and folder names in the current theme with their dimmed versions. It updates as the percentage or either file or folder checkbox changes. OK applies the settings to both panels.

Dimming sets the percentage of the row background mixed into the text color. The default is 40%. At 0% names retain their original color. At 100% the text blends into the background until the row is selected or under the cursor.

The plugin checks for changes in the background every two seconds.

## Search and filters

| Key | Action |
| --- | --- |
| Alt+F7 | find files (mask, contents, subfolders, case, whole words, regular expressions) |
| Ctrl+I | panel filter: a dialog with a list of ready-made filters and a line for your own mask; Enter or a double click on the list applies the filter, Clear removes it; Del in the list deletes a recently used mask, Shift+Del all of them; in plugin lists (services, processes) a word without * and ? is found anywhere in the row |
| Ctrl+B | flat view: all files of the subtree in one list; again, the folder of the file under the cursor, and on .. the previous place |
| Alt+letter | quick search by name |

### Find files (Alt+F7)

Separate name masks with semicolons, for example `*.pas;*.dpr`. Leave the content field empty to search by name alone. Use **Filters** to narrow the results by size, modification date and attributes. A background search lets you keep working in the panels.

**Search scope**

- **From current folder** follows the **Search in subfolders** setting. **Current folder only** and **Folders in PATH** always skip subfolders.
- **Selected files and folders** – mark items in the active panel before pressing Alt+F7. **Search only in selection** selects the same scope. Each marked file is checked directly and depth starts at zero in each marked folder.
- **From drive root** starts at the root of the current drive. **All local drives** covers fixed and RAM drives. **All non-removable drives** also includes mapped network drives.
- **Selected drives...** and **Specified folders...** open **Advanced**. Enter drive letters such as `C;D` or paths such as `C:\Docs;D:\Work`. Relative paths such as `src;tests` start in the current folder.
- **Both panels** searches the disk folders open on the left and right. To refine a search, press Alt+F7 in the results panel and choose **In search results**. Only existing hits are checked.

**Limits on the Advanced tab**

- **Skip folders** matches folder names. For example, `.git;build*;node_modules` skips matching folders and their entire contents, including folders inside archives.
- **Max. depth** – leave blank for unlimited depth. Use `0` for files directly in each starting folder or `1` to include its immediate subfolders. Enable **Search in subfolders** to descend into folders.

**Not containing** becomes available after entering text, a regular expression or bytes on the **Hex** tab. For example, use the mask `*.log`, enter `ERROR` and check this option to find logs without `ERROR`. Name masks and filters still apply. Unreadable files and files over the content scan limit are skipped.

The built-in walker handles inverse searches, multiple starting folders, folder exclusions and depth limits.

### Search through plugins

The Everything plugin answers name searches in local folders from its index, the ripgrep plugin (`rg` in the PATH or next to the plugin) searches file text, and the Document viewer plugin lets a text search look inside `.docx`, `.xlsx`, `.pptx`, `.pdf`, `.svg` and SQLite files. Searches inside archives, by hex bytes or by attributes use the built-in search. A text search with a selective mask runs as a pipeline: the first stage lists the files by name (Everything or the built-in walk) and the second looks for the text in them (ripgrep or the built-in check). The **Pipeline** button of the Find dialog opens a dialog with one list per stage: **Auto** picks the best plugin, **Built-in** uses the built-in code, or choose one plugin by name; the built-in code runs when that plugin cannot serve the stage.

### Quick search

Alt+letter opens a search box in the active panel; further letters are added to it and the cursor moves to the first file whose name begins with the typed text. Backspace erases the last character, Esc closes the box and Enter opens the file under the cursor. Up and Down move to the neighbouring files; any other key or a Ctrl chord closes the search and acts as usual.

Options (Settings – Interface):

- **Keep quick search open after Alt is released** – the box stays open until Esc or Enter is pressed;
- **Keep an empty quick search open** – an empty box is not closed by Backspace;
- **Quick search also filters the panel** – besides the cursor, only the matching files remain in the panel; the box then stays open after Alt is released, Esc or Enter brings all files back and the cursor stays on the same file;
- **Keep the quick search filter in other folders** – Enter on a folder or a click carries the filter into the new folder, and then only Esc removes it;
- **Fuzzy quick search filter** – names that contain the typed letters in order, not necessarily next to each other, also match (`mnr` finds `main_readme.txt`); the cursor goes to a file with a matching beginning, or else to the first one in the list.

Search results open as a panel – the usual operations work on them.

Esc while a search runs asks “Stop the search?”: **Stop** ends the search, **Continue** (Esc) lets it keep running.

**Operations on search results.** Before copying, moving or deleting an item from a results panel, MTN2 compares its type, size, modification time and file identity. If it changed, disappeared or cannot be verified, Refresh reads its metadata again and skips it in this job. Skip leaves the result unchanged. Proceed acts on the current item at that path. Cancel stops the job. A file can still change between verification and the operation.

If the full path is already listed, **F5** asks for confirmation, skips the entry or replaces it according to the selected mode. Replacing an entry leaves the file on disk unchanged. Files with the same name in different folders are separate entries.

In the Temporary panel, **F7** removes entries from the list after confirmation. **F8** deletes the actual files and folders from disk. [Drives and special places](drives.md)

---

[Contents](index.md)

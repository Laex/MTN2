# MTN2 Features

**English** | [Русский](FEATURES.ru.md)

A short overview of the features; details are in the help (F1), the other documents in the `docs` folder, and the CHANGELOG.

## Panels and navigation

- **Brief view** – equal-width name columns with details in the status line. Options → Columns... offers manual width (10–50 characters), automatic width with a minimum of 10 or automatic width with a custom minimum (10–50). In both automatic modes each panel measures the longest name in its entire filtered list, so scrolling leaves the width unchanged.
- **Wide view** – size, date, full, created, types or a named set from Custom Columns. Sets can include plugin columns. Each panel remembers its own choice. Column separators, headers and the sort letter can be hidden.
- **Plugin columns** – in custom mode plugins add their own columns (Docker, processes, services, image, MP3 and program metadata); sort by clicking the header or with `Ctrl+F12`.
- **Sort modes** – `Ctrl+F12` menu and `Ctrl+F3`...`F9`: by name, extension, modification, creation or access date, size, or unsorted; choosing the same mode again reverses the direction, the letter in the corner of the panel shows the mode.
- **List grouping** – `Ctrl+Alt+G`: groups by file type or modification date with captions and alternating background; the mode is kept per panel.
- **Paired folders** – `Ctrl+Alt+P` links two local panel tabs. Each numbered pair follows matching subfolders. Navigation pauses above the starting folder or on a missing branch and resumes on a shared path.
- **Flat view** – `Ctrl+B`: all files of the current folder and its subfolders in one list of the panel, to sort, select or copy them together. `Ctrl+B` again opens the folder of the file under the cursor; on `..` it returns to the folder and the row where the list was opened. When a folder is not indexed by Everything, the built-in directory walk lists the files automatically.
- **NDN-style panel footer** – the line for the file under the cursor, totals for the selection, and free disk space with a fill bar.
- **Folder tree** – `Alt+F10` over the panel: branches expand with the arrow keys, the other panel follows the cursor, folders are read in the background. Each tab remembers its current tree folder and expanded branches. F5, F6 and F8 copy, move or delete the selected folder after confirmation.
- **Drive selection** – `Alt+F1` / `Alt+F2`: drives with fill bars, recent network shares, plugin entries (entries sharing a priority keep their order); `F4` shows volume details, `Del` ejects a removable or network drive.
- **Folder hotlist** – `Ctrl+D`: groups, manual order, quick letters via `&` in the name and `Ctrl+1`...`Ctrl+0`; the list is protected against loss on a failed write.
- **Frequent folders** – `Ctrl+Shift+F12`: a list ranked by visits and recency, typing narrows it.
- **Folder and navigation history** – `Alt+F12` with type-to-filter, `Alt+Left` / `Alt+Right` move back and forward; `Del` and `Ctrl+Del` clear entries.
- **File history** – `Alt+F11`: the last 100 files opened with `F3` / `F4`, newest first, marked V (view) or E (edit) by the mode they were last opened in.
- **Far-style navigation** – `Ctrl+PgUp` / `Ctrl+PgDn` go up and into a folder; `Ctrl+PgDn` on a file opens it as an archive by content (`.docx`, `.xlsx`, etc.); `Backspace` with an empty command line goes up a level.
- **Resilience to missing folders** – if a panel's folder is deleted or unavailable at startup, the panel moves to the nearest existing parent.
- **Context-aware ".."** – from a folder opened through a link it returns to where the link is; from the Recycle Bin, system folders and plugin folders it returns to where you came from.
- **Cursor sync** – `Ctrl+Alt+M` puts the passive panel's cursor on the file with the same name, `Alt+Shift+F3` shows the item under the cursor in the other panel.
- **Panel control** – `Ctrl+P` hides the inactive panel, `Ctrl+U` swaps panels, `Ctrl+L` shows the info panel with fill bars.
- **Resizable panels** – the border between panels can be dragged with the mouse to give one panel more width; `Ctrl+Alt+Left` and `Ctrl+Alt+Right` move it one column at a time; `Ctrl+Num5` or Commands > Equal panel widths resets them to equal width. Each workspace tab keeps its own widths across restarts.
- **Trailing dot display** – files and folders whose names end with a dot keep that dot visible in the panel and highlight it with an accent color so they stay distinct from neighboring items without a dot.
- **Vim keys in panels** – optional: `j`/`k`, `h`/`l`, `g`/`G`, `/` for quick search, `:` for the command line.
- **Wide characters** – Chinese, Japanese and Korean characters take two columns in panels, the console and interface lines.
- **Smooth scrolling** – one redraw per frame while keys are held, including at Windows scaling of 125% and above.

## Tabs and workspaces

- **Panel tabs** – `Ctrl+T` / `Ctrl+W`, switching with `Alt+PgDn` / `Alt+PgUp`, a `[+]` button; Total Commander-style keys, remappable in `keymap.json`.
- **Pinned tabs** – `Ctrl+Alt+T`: the tab stays in its folder and navigation opens a new tab; the state is saved.
- **Tab names and colors** – The Commands menu assigns a name and one of six colors to a tab. Both persist across sessions.
- **Duplicate a tab** – The Commands menu copies the tab with its history, cursor position, scroll position and selection.
- **Reopen closed tabs** – `Ctrl+Shift+T` restores the last closed tab on its original side. The Commands menu lists up to 20 tabs closed in this workspace during the session and lets you clear the list.
- **Workspaces** – separate sets of panels, terminals, viewer and editor; `Ctrl+Tab` / `Ctrl+Shift+Tab` and `Ctrl+Alt+PgDn` / `Ctrl+Alt+PgUp`, a new one with `Ctrl+Shift+W`; the cursor is kept when switching.
- **Compact tab bar** – long titles are shortened, room for window buttons and background task chips is reserved.
- **Session restore** – Tabs that used a disabled plugin reopen in their previous folder.

## Selection and masks

- **Far-style selection** – `Ins`, `Space`, Gray `+` / `-` / `*`, `Shift+Gray +`, selection by extension; folders are included with the "Select folders too" option.
- **Shift movement** – arrows, `Home`, `End`, `PgUp`, `PgDn` with `Shift` mark or unmark based on the row where the movement started.
- **Restore selection** – `Ctrl+M` brings back the selection cleared after a copy or delete.
- **Mask groups** – `@Name` in any mask (selection, filter, search, color highlighting); Images, Audio, Video, Documents, Archives, Sources are built in, custom groups are created in the dialogs and with `Ctrl+G` in a mask field. The list that drops down from a mask field shows the groups too and ends with a "Mask groups..." row that opens the groups editor.
- **Fast selection in large lists** – invert and mask selection in folders with tens of thousands of files are instant.

## File operations and background jobs

- **Background jobs** – copy, move and delete jobs can run in the background. A chip in the tab bar shows progress. Clicking it reopens the job window.
- **Source panel markers** – `×` means delete and `→` means move. The marker appears between the icon and the name. Pending names are dimmed and the current marker is highlighted. The panel refreshes in batches as files and folders leave the source folder.
- **Copy and move destinations** – `F5` and `F6` list folders from tabs in the opposite panel and other workspaces before recent destinations.
- **Job list** – `Ctrl+Shift+J`: columns, pause, queue order, copy speed limit; operations on the same disk run one after another; "When the queue ends" puts the computer to sleep, shuts it down or closes the program after the last job (30 seconds to cancel).
- **Windows taskbar progress** – a bar on the program button colored by state; a notification when a job finishes.
- **Safe copying** – data is written to a temporary `name.mtnpart` and renamed after a complete write; copying in 256 KB blocks.
- **Timestamps** – Copies (`F5`) and moves between drives (`F6`) preserve file and folder timestamps by default.
- **Same-folder copy** – copying a file or folder into the folder it is already in (`Ctrl+V`, `Shift+F5`) suggests the first free name (`name (2).ext` or `Folder (2)`).
- **Quoted name creation** – creating a file (`Shift+F4`) or folder (`F7`) treats quoted parts as a single unit without splitting on dots, and strips the quotes; a fully quoted name (`"file.pdf.txt"`) is created without an extension.
- **Cloud placeholders** – the copy, move and pack confirmation warns when the items include files that exist only in the cloud (OneDrive, Dropbox and similar) and would be downloaded first.
- **Error resilience and partial operations** – automatic read retries, per-file "Skip" and "Skip all", confirmation before aborting an operation; after an operation that was cancelled or skipped items, the finished items are deselected while unfinished items stay selected so the remaining work is visible, and `Ctrl+M` brings the full selection back.
- **Administrator helper** – on "Access denied" the "Admin" button repeats the copy, move, delete, folder creation or extraction with a single UAC prompt.
- **Folder sizes** – `F3` on a folder (or the selected folders) calculates the size into the Size column, `F3` on the `..` row does it for all folders of the panel; the sizes are kept while a folder is unchanged.
- **Folder merge** – copying or moving a folder onto an existing one merges the contents; the "File already exists" prompt offers overwrite, skip, rename, append, overwrite if newer, overwrite if the size differs and automatic rename (`name (2).ext`), and a Compare button that opens both files in the comparison view; the same rules can be picked in the copy dialog in advance.
- **Split / combine** – File > Split / combine... cuts a file into numbered parts (`name.001`, ...) of a given size, or joins the parts back when the cursor is on one of them; runs in the background and can be cancelled.
- **Thumbnails** – the Thumbnails plugin shows the pictures of the active panel's folder as a sheet of thumbnails (Plugins menu); Enter or a double click opens one.
- **Archive test** – the Archive tools plugin: File > Test archive checks every file of an archive against its stored checksums without unpacking (ZIP directly, 7z, RAR, TAR and others through the 7-Zip plugin); runs in the background.
- **Pack each item** – the Archive tools plugin: File > Pack each item makes a separate ZIP for every selected file or folder; runs in the background.
- **Verified copy** – the "Verify after copying" option compares every copied file with its source before it is kept; a difference is an error of that file with the usual retry / skip.
- **Far-style delete** – `F8` / `Del` to the Recycle Bin, `Shift+Del` permanently, `Shift+F8` only the item under the cursor; if the Recycle Bin fails, permanent deletion is offered.
- **Multi-rename** (`mtn.multirename` plugin) – `Ctrl+Alt+N`: `[N]`, `[E]`, `[C]` masks, date, parent, size and metadata tags, text replacement and regular expressions, case changes, preview with conflict checks; "In editor" types the new names by hand, "Undo last" takes the previous batch back.
- **Attributes** – `Ctrl+A`: three-state check boxes for a group of files, extended NTFS attributes, owner, dates; on Linux – permissions, owner and `chattr` flags.
- **Link creation** – `Alt+F6`: a symbolic link, junction or hard link depending on rights and source.
- **Relative links** – links can be relative, as in Midnight Commander, resolving correctly across chroot or mounted trees. The Create link dialog has a checkbox for a relative target; `Alt+Shift+F6` (Files > Edit link) changes the target of the link under the cursor, with buttons to convert between relative and absolute; Files > Make links relative and Make links absolute rewrite all marked links at once. Junctions keep absolute targets.
- **Link copying** – symbolic links and junctions are copied as links, their contents only on request.
- **Link markers** – links in the panels carry a marker before the name: `~` for a folder, `@` for a file; the "Mark links" option turns it off.
- **Apply command to selection** – `Ctrl+G` runs a command on the selected files with user menu substitutions (`!.!`, `!&`, `!\`, `!#`).
- **File descriptions** – `Ctrl+Alt+Z`: a description in `Descript.ion` in Far and Total Commander format, shown in the status line.
- **Checksums** – the Checksums plugin, `Ctrl+Alt+H` or File menu: MD5, SHA-1, SHA-256 and SHA-512 of the selected files and folders, calculated in the background; the result is copied or saved to a `.sha256` file, and a `.md5` / `.sha1` / `.sha256` / `.sha512` file is verified with OK, FAILED and MISSING marks.
- **Save list to file** – selected items as text, a Markdown table or CSV with a choice of fields.
- **Copy names and paths** – `Ctrl+Shift+Ins` copies names, `Alt+Shift+Ins` full paths to the clipboard.
- **Long paths** – paths longer than 260 characters work in operations, search, comparison and extraction.
- **Parallel operations** – copying sibling folders runs alongside a background delete; a repeated operation on the same folder brings its window to the front.

## Search and filters

- **File search** – `Alt+F7`: mask, text, hex bytes with `??`, size, date with a calendar, three-state attributes, code page choice with autodetection; the dialog keeps named presets.
- **Text and Hex tabs** – Hex converts text to bytes and shows valid UTF-8 bytes as text. Presets remember the search mode.
- **Search in archives** – the "Search in archives" option: zip and plugin archive entries by mask and text; `Enter` opens the archive at the found file.
- **Background search** – Find in background runs multiple searches at once. Each has a chip with a counter and adds results to the panel as they arrive.
- **Search through plugins** – the Everything plugin answers name searches from its index, the ripgrep plugin searches file text with `rg`, the Document viewer plugin lets the search look inside `.docx`, `.xlsx`, `.pptx`, `.pdf`, `.svg` and SQLite files; a text search with a selective mask runs as a two-stage pipeline (names, then text), and the Pipeline button of `Alt+F7` chooses for each stage between Auto, the built-in code and a particular plugin.
- **Results panel** – found items open as a panel right away; `Ctrl+]` / `Ctrl+[` open the file's folder in the other panel; the function key bar shows only available actions.
- **Result checks** – Before copying, moving or deleting search results, MTN2 asks how to handle items that have changed, disappeared or could not be verified.
- **Results to workspace** – `Ctrl+Alt+F7` saves found files as links in a working set: add, replace or create a new one.
- **Quick search** – `Alt+letter` by name; optionally the field stays open after `Alt` is released, and there is a variant without `Alt`.
- **Panel filtering during quick search** – only matching names remain, with a fuzzy "letters in order" mode and an option to keep the filter across folders.
- **Panel filter** – `Ctrl+I`: ready-made filters, recent masks and a custom mask; `Del` removes the selected mask from history and `Shift+Del` clears all recent masks; each panel keeps its own filter. In plugin lists (services, processes) the filter searches across all columns, hidden ones included, matching any substring without wildcards.

## Comparison and synchronization

- **File compare and merge** – `Ctrl+Alt+C`: a full-screen window, lines aligned by similarity, jumps between differences, copying differences both ways, undo and save.
- **Group comparison** – with several files marked, files with the same names are compared in pairs, and a summary list leads to the differences.
- **Folder comparison** – `Ctrl+Shift+C` by time, size or contents; contents are compared in the background.
- **Folder synchronization** – `Ctrl+Alt+S`: an action per file (`->`, `<-`, `--`), conflict resolution, counts of copies and skips; two-way mode carries deletions over, after a confirmation; the Mirror mode also deletes files that exist only on the target, after a dry run and a confirmation. A dialog before the comparison picks the mode and leaves out junctions, `.gitignore`-style files, a robocopy `exclude.rcj` and Obsidian ignore filters, adds extra patterns to skip and can limit the run to files matching masks (`*.md;*.txt`, groups such as `@Video`); the comparison shows its progress and can run in the background; modes and options can be saved as named presets.

## Archives

- **Archives as folders** – ZIP is built in, 7z, RAR and dozens of formats (zst, vhd, msi, deb, rpm, dmg, squashfs, etc.) via 7-Zip; the format is detected by content, not by extension; a folder is unpacked in one pass, which is fast even from a solid archive.
- **Packing** – `Shift+F1`: zip or 7z, compression level, password and name encryption; adding to an existing archive.
- **Unpack each archive** – Plugins > 7-Zip archives > Unpack each archive runs in the background. With the 7-Zip plugin enabled, `Shift+F2` extracts 7z, RAR, TAR and other supported archives into separate folders named after each archive in the opposite panel.
- **Self-extracting archive** – Plugins > 7-Zip archives > Make self-extracting archive (.exe) (Windows): turns the `.7z` under the cursor into a program that unpacks it without 7-Zip; needs the `7z.sfx` module from 7-Zip or Far ArcLite.
- **Split archives** – `name.7z.001`, `.002`, ... open like a folder from the first volume through the 7-Zip plugin.
- **Archive editing** – copying and moving into an open archive, deleting entries, editing a file inside an archive and saving it back with `F2`.
- **Encrypted archives** – AES ZIP and 7z with encrypted contents or names; the password is asked once per session.
- **Large archives** – fast entry into zip files with tens of thousands of entries, large entries are extracted straight to disk.
- **Launch from archive** – `Enter` on a file inside an archive opens it in the default program through a temporary folder.
- **ZIP names** – name encoding is detected automatically (UTF-8 or OEM), entries with `..` cannot escape the destination folder.

## Network and virtual file systems

- **Network connections** – FTP, FTPS, SFTP (password, key, agent, fingerprint check), SCP, WebDAV, S3 as panel folders; the connection list is on `Ctrl+Shift+B`, passwords are stored encrypted; F5 / Shift+F5 copy a saved connection, F6 renames it; a download cut off by a lost connection continues from the partial file on the next attempt.
- **Network addresses** – `ftp://`, `sftp://`, `dav://`, `s3://` and others can be typed in full; file permissions on the server can be changed over FTP and SFTP.
- **Network shares (Windows)** – `\\server` lists available shares. Going up from `\\server\share` returns to the list.
- **Rclone** – storages configured in rclone (cloud drives, S3, etc.) open as folders with viewing, editing, copying and deleting.
- **Everything** – Everything search results (Windows) open as a panel of real files.
- **JSON and YAML tree** – `Enter` on `.json`, `.yaml`, `.yml` opens the file as a folder tree with values; `F5` copies a branch as text.
- **Docker and Kubernetes** – containers and pods as folders with `info.txt`, `logs.txt` and their file system; start, stop and restart from the Plugins menu.
- **Portable devices (MTP, Windows)** – Choose Portable devices (MTP) in the drive list (`Alt+F1` or `Alt+F2`) to copy files over USB without `adb` or USB debugging.
- **Android devices** – through `adb`: the connected devices and their files as panel folders, with copying, viewing, editing, renaming and deleting.
- **Process list** (Windows) – dedicated columns for CPU %, memory, start time, PID, priority, thread count, owner and executable path; menu commands adjust priority, suspend and resume a process, terminate an entire process tree, jump between a process and its service, and auto-refresh. Quick View (`Ctrl+Q`) shows memory counters, GDI/USER objects, loaded modules and open TCP/UDP endpoints; `F8` terminates the selected process.
- **Service list** (Windows and Linux) – dedicated columns for state, start type, PID, description, account and executable path; keys start (`Ctrl+Alt+F5`), stop (`Ctrl+Alt+F9`), restart (`Ctrl+Alt+F10`) and configure startup type (automatic, manual, disabled). Quick View (`Ctrl+Q`) shows dependent services and, on Linux, recent systemd journal entries.
- **Windows registry** – Windows registry navigation as panel folders with value viewing and editing.
- **Recycle Bin and system folders** – as panel folders, with restore and ".." navigation.

## Terminal, console and command line

- **Console under the panels** – `Ctrl+O`: cmd, PowerShell, WSL, Git Bash and other shells; the panel follows the console folder after commands.
- **Terminal tabs** – `Ctrl+Shift+N`: shell profiles with numbers, a key mode (auto, while running, terminal, host) and their own environment; programs that ask for the mouse (Far, `htop`, `mc`) receive it, `Shift` keeps text selection.
- **Terminal emulation** – full-screen programs (`htop`, `mc`, `vim`, `less`) with application cursor mode, scroll regions, and function keys and shortcuts passed through.
- **Environment profiles** – `environment.json`: named variable sets for new shells with substitution of current values.
- **Command line** – running a file by name, `Ctrl+Enter` / `Ctrl+F` insert the name and path, `Esc` step by step clears the line and shows the console; commands with URL arguments (such as `git clone https://...`) run in the shell instead of opening a virtual file system.
- **Command history** – `Alt+F8` and drop-down suggestions while typing, without duplicates; `Del` removes an entry.
- **Run in a new tab or in the background** – `Ctrl+Alt+Enter` in a new terminal tab, `Alt+Shift+Enter` in the console with a short display and return to the panels.
- **Console programs from the panel** – `.exe`, `.bat`, `.cmd`, `.ps1` on `Enter` run in the built-in console or a terminal tab, and the output stays on screen.
- **Search in output** – `Ctrl+Shift+F` in the console and terminal with highlighted matches, `F3` / `Shift+F3` for next and previous.
- **Output handling** – saving and clearing the console buffer, configurable history size, confirmation before pasting several lines; long wrapped lines in the console prompt and history are read whole without truncation.
- **WSL commands** – `wsl`, `wsl -d ...` open a terminal tab, management commands run in the console.
- **Shell integration** – `--shell-init bash|zsh|fish|powershell` prints an `mtn` function; on exit the shell changes to the active panel's folder.
- **Typing without moving focus** – optionally characters typed on the panel go to the command line while focus stays on the panel.

## Viewer

- **Viewer** – `F3`: text with word wrap, hex mode with byte search, encoding choice; large files open immediately while lines are indexed in the background.
- **Tail mode** – `Ctrl+Shift+F`: the window follows the end of a growing log, file rotation is handled.
- **Quick View** – `Ctrl+Q` in the other panel; `Tab` passes the keyboard to it for scrolling text or an image.
- **Disk usage map** – with the cursor on a folder, Quick View draws a treemap of the space it takes (the `mtn.diskmap` plugin): it fills in while the folder is scanned, `Tab` moves into the map to pick a tile, zoom into a folder and go to it in the panel; drawn in MTN2 and mtn2-sdl.
- **Syntax highlighting** – about 70 languages in the viewer and editor; numbers, punctuation and links highlighted in `.txt` and `.log`.
- **Markdown** – headings, italics, strikethrough, tables, images at their own size, links between files and sections, Obsidian wiki links (`[[note]]`, `[[note|label]]`), LaTeX formulas as written, selection and search over the displayed text.
- **Markdown colors** – custom colors and styles for elements, palette import from an Obsidian theme.
- **PDF** – pages as images with zoom and paging, the document text in Quick View.
- **Documents and data** – text from `.docx`, `.xlsx`, `.pptx`, `.svg`, the schema and rows of SQLite databases, aligned CSV and TSV tables.
- **Images and video** – an image viewer with zoom and rotation, a video player with sound (via plugins).
- **Remote and archived files** – large files from servers and archives open through a temporary copy, `Esc` cancels the download; a plugin's remote file too large to read whole is downloaded only after a confirmation.
- **Load progress** – the viewer and editor show a bar with the percentage, speed and time left while a file loads, and the stage (loading, extracting, indexing).

## Editor

- **Editor** – `F4`: undo, encodings (including GBK, GB18030, Big5), auto-indent, bookmarks on `Ctrl+F2` with a list.
- **Tab stops** – The editor and viewer share a configurable tab width (8 cells by default). The editor can insert spaces up to the next stop on `Tab` without changing existing tabs.
- **Find and replace** – `F7` / `Ctrl+F7`: match case, whole words, regular expressions with `$1`...`$9`, Far-style step-by-step replace.
- **Column blocks** – `Alt+Shift` with the arrows or `Alt` with the mouse; typing, deleting, copying and pasting as a block.
- **Line commands** – sorting, removing duplicates, reflowing paragraphs to width, shifting, alignment, case changes.
- **Line drawing** – `Ctrl+Alt+D`: the arrows draw single or double frames.
- **Incremental search** – `Ctrl+Alt+T`.
- **Hex editing** – bytes edited since the file was opened or saved get a different background in the hex and text columns.
- **Change tracking** – a change to the file on disk is noticed, and the editor's own save does not trigger a reload.

## Menus, keys and command palette

- **Main menu** – `F9` or a single `Alt`, a Plugins menu with the commands of all plugins, scrolling for long menus; while a menu is open, the status line explains the item under the cursor.
- **Go menu** – a dedicated Go menu between Edit and Commands brings together file search, folder and file histories, the hotlist, drive root, Recycle Bin, SSH connections and workspaces; the Commands menu focuses on folder comparison, sync, user menu, panel view and console.
- **Context-aware menus** – the Plugins and Files menus adapt to the active panel: Git commands appear only in Git repositories, process and service commands only in process and service lists, Docker commands only in Docker panels, and unsupported file actions are hidden or greyed out.
- **Command palette** – `Shift+F9`: search over menu items and keys with synonyms in several languages, command descriptions, `Ctrl+K` changes a command's key, a plugin command's too; the fields of the Settings window are listed as well, and Enter opens the window on that field. The numbered items of the Change Drive list (Android, Docker, Recycle bin) are listed too and open in the active panel; commands currently unavailable are also found and shown in grey with a note explaining why.
- **Key bindings** – Settings → Key Bindings and `keymap.json` for panels, viewer, editor, console and global keys; only changes are stored.
- **Ready-made keymaps** – Far, Midnight Commander and Total Commander-style samples in `docs/keymap-presets`.
- **Function key bar** – captions for all modifiers, mouse clicks, only available actions shown.
- **Status line** – clicking a section opens the drive list, history, column mode, go to line or encoding choice.
- **User menu** – `F2`: commands with substitutions and a choice of what happens after the run.
- **File associations** – `Ctrl+Alt+Shift+A`: what `Enter` does for a given extension: view, edit, open with a Windows program or run your own command.
- **Windows context menu** – `Shift+F10` or the Menu key for the selected files or the current folder.
- **Context help** – `F1` in any dialog opens the section about it, including plugin help.
- **Feature guide and recipes** – the "What MTN2 can do" help page lists the features by task (it opens on the first run), and "Recipes" gives short answers to common tasks.
- **Key tips** – short notifications about useful keys in new situations, each shown once.
- **Tips about unused features** – from the third run, one short tip per run about a feature you have not used yet, with its current keys; each appears once, and the "Reset hints" button brings them back.
- **Keyboard-friendly dialogs** – hotkey letters in any keyboard layout, double click and `Del` in lists, mouse text selection in fields.
- **Scrollbars** – In panels, dialog lists and drop-downs, click the arrows to scroll, click the track to move by a page or drag the thumb.
- **Full screen** – `F11`.

## Themes, fonts, appearance

- **Themes** – about twenty themes: Far Classic, NDN, Norton Commander, Midnight Commander, Total Commander, High Contrast, Navigator, Gruvbox, Monokai, Tokyo Night, Solarized, phosphor and others.
- **Custom themes** – a theme editor for colors, frames and symbols, an HSL/RGB/hex color picker, inheritance from several themes and role references; the format is described in `docs/THEMES.md`.
- **File color highlighting** – groups by mask and condition (size, age, attributes) with sort priority; a group can apply to files only, so a folder named `name.7z` keeps the folder color.
- **Font and sharpness** – size in points, a fallback font for missing glyphs, Windows Terminal-style line spacing, contrast and cell size.
- **Cursor** – shape and blinking, a Far-style underline cursor.
- **Shadows and dialog look** – classic, soft or no shadows; buttons press like real ones.
- **Marked files** – shown by text color or row background.
- **Folder names** – an optional slash after the names of folders.
- **Hiding window elements** – the window title bar, menu, function key bar and status line; window buttons move to the menu bar.
- **Screen saver** – after idle time sharks made of letters swim across the screen.

## Language and localization

- **Interface languages** – English, Russian, German, Simplified Chinese: menus, dialogs, key and status lines, F1 help.
- **Language packs** – files in `resource\<language>\`; a new language is added by copying a folder (a pack does not have to be in the repository or the release: unpack it into `resource\` next to `MTN2.exe`, see [LANGUAGE_PACKS.md](LANGUAGE_PACKS.md)), plugins are translated with their own packs.
- **Language on first start** – taken from the Windows language when a translation exists.

## Settings and configuration

- **Settings window** – "Font / Display...", "Interface..." and "Console..." open one window: sections on the left (Font, Text, Display, Window, Panels, Behavior, Keyboard, Editor, Console, Notices), the fields of the chosen section on the right in titled frames; Up and Down switch sections, typing narrows the list to sections whose name, field captions or descriptions contain the text; a short description of the field under the focus or the mouse pointer is shown below the fields. Behavior settings include "Open registered file types in the shell" (Enter opens files in their registered application while F3 and F4 view and edit). On screens below 24 rows, the section list and buttons remain fixed while only the fields scroll. Plugin settings stay in the plugins' own dialogs (Plugins window).
- **Settings export and import** – a single zip with the session, keys, user menu, folder hotlist, connections and themes.
- **Settings location** – moving between the user folder and portable mode next to the program; the `MTN2_CONFIG_DIR` variable sets a custom folder.
- **Named profiles** – `--profile "My project"` creates or opens a profile with separate settings, history and session. Settings profile in the menu and command palette selects the profile for the next launch.
- **Command line arguments** – paths open as tabs, `--view` and `--edit`, paths are passed to an already open window.
- **Information switches** – `--version`, `--paths`, `--list-commands`, `--list-plugins`, `--check-keymap`, `--export-theme`.
- **Exact size in bytes** – optional, with digit grouping in the footer and status line.
- **Notifications** – short messages in the lower right corner, with a set duration (1.5 to 10 s); a notice stays while the mouse is over it and a click closes it; dialogs hidden with "Don't show again" come back with one command.
- **Drag and drop** – files between panels and from other programs.
- **Fast startup** – plugins load on first use, the shell starts with the first command.

## Plugins and extensibility

- **Plugin management** – the Plugins dialog: enabling, load order, permissions, settings, installing from a folder or `.zip` and removal; after installation all plugins are disabled until turned on.
- **Native and WASM plugins** – DLL and WebAssembly (Rust, Go, others), including WASI; templates and samples in `samples/plugins`, the guide is `docs/PLUGIN_DEVELOPMENT.md`.
- **PE viewer** – the `mtn.devtools` plugin displays headers, sections, imports, exports and resources in EXE, DLL and BPL files without executing them.
- **Lua macros** – `Ctrl+.` records keys, macros run with their own key or from a menu, with a macro manager.
- **Macro API** – access to the editor, panels, clipboard, input and events; custom panel columns from Lua.
- **Plugin virtual file systems** – `scheme://host/path` schemes as folders with progress and cancellable transfers.
- **Interface extensions** – own commands and keys, drive list entries, status line text and chips, JSON dialogs, image tabs.
- **Intercepting and replacing built-ins** – command hooks (copy, view, save, etc.), opening files by type on `F3`/`F4`, replacing scheme and archive handlers with the user's permission.
- **File and document access** – reading files through any scheme with the `vfs.read` permission, working with document text and panel rows.
- **Git** – branch and change status in the status line, names colored by state, `Ctrl+Shift+G` for a file diff, file blame; from the Plugins menu, adding to and removing from the index, commit and branch switch. Click `?` in the Git status bar to see what the counters mean.
- **File metadata** – image dimensions and camera, MP3 tags, program version and company in the status line and columns.
- **Temporary panel** – `F5` adds files and folders from the opposite panel to the list without copying them. In the Temporary panel, `F7` removes entries after confirmation and `F8` deletes the files and folders themselves. The list can also come from command output (`rg -l`, `git ls-files`) or a SHA-256 duplicate search. Extra copies can be marked by date, path length or folder.
- **Line filter** – `Ctrl+Alt+J` in the viewer or editor opens the lines matching a text or regular expression.
- **Plugin services** – plugins offer and call each other's JSON-RPC services (file search, text extraction and others), including from WebAssembly plugins; calling another plugin's service needs the `services.call` permission. The Find dialog (`Alt+F7`) lets you choose the provider of each search stage among the available ones.
- **Service bridge** – the Service bridge plugin connects external programs (any language, JSON messages over stdin/stdout) or HTTP addresses as providers of JSON-RPC services; a server is started or contacted only after its full command line or address is approved in the plugin settings.
- **Long plugin operations** – run as background jobs with cancellation.

## Updates, installation, portable mode

- **Built-in updates** – a daily check with "Update / Later / Skip", checksum verification, installation with restart; settings are left untouched.
- **Update channels** – stable and a dev channel with builds after every change.
- **Console update** – `--update [stable|nightly]` in all program variants.
- **Portable mode** – the `win64-portable.zip` archive or a `portable.dat` file next to the program.
- **Linux packages** – `tar.gz` with `install.sh`, `.deb` and `.rpm`; in packages self-update is replaced by a version check.
- **Release integrity** – a `SHA256SUMS` file and a list of third-party components in CycloneDX format.

## Linux (mtn2-tui, mtn2-sdl)

- **mtn2-tui** – the full program in a plain terminal (SSH, `tmux`, container): panels, tabs, viewer, editor, console, terminals; TrueColor with fallback to 256 and 16 colors.
- **mtn2-sdl** – an experimental graphical version on SDL2: system font, file icons, IME, clipboard, images in Quick View.
- **Terminal keyboard** – the kitty keyboard protocol and `modifyOtherKeys`, reaction to modifier release, recognition of function keys from simple terminals.
- **Mouse and clipboard** – terminal mouse toggled with `Ctrl+Shift+M`, clipboard via OSC 52, `tmux`, `wl-copy` or `xclip`; a desktop file clipboard.
- **Images in the terminal** – Quick View with colored blocks through `chafa`.
- **Permissions and file properties** – mode, owner, group, `chattr` flags, creation time; properties through the system file manager.
- **Desktop integration** – "Open with" on `Shift+F10`, a menu entry and icon, dropping files into the window.
- **Retry as administrator** – through `sudo` with the password entered in a dialog.
- **Plugins on Linux** – archives through an installed 7-Zip, processes and systemd services, Docker, Android devices, PDF, documents, Lua, Git.
- **Terminal progress** – background job progress on the tab or title of supporting terminals.
- **Clean drive list** – without system mounts, with the mount point of every volume.

## Miscellaneous

- **Safe writes** – an interrupted transfer, a failed archive write or a failed update does not lose the previous file; links from documents open only for safe schemes.
- **Unusual file names** – names with control and invalid characters can be opened and processed.
- **"[Administrator]" mark** – in the window title when running with administrator rights.

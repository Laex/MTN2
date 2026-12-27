## Settings

The **Options** menu (F9):
<!--theme-->- **Theme...** – pick the appearance; changes at once.

**Customize...** opens the editor of the selected theme: sections (colors of windows, dialogs, buttons, cursor, panels and more, Markdown, text styles, glyphs, frames) with their values.
- **Enter** on a row edits the value: a color is typed as `#RRGGBB` or picked with **F9** / the **[...]** button.
- **Inherit** returns the value of the base theme; rows with an asterisk are set by the theme itself.
- A color is a `#RRGGBB` value, a reference to another role of the theme (`@cursor.bg`) or a name from the palette.
- The **Bases** section lists the themes this one builds on (several separated by `;`, later ones override earlier ones).
- Changes show at once.

**Saving**
- **Save** writes the theme to a file. Built-in themes are read-only: a copy of a built-in theme is saved under a new name (a file in the `themes` folder of the settings folder), your own theme is updated in place by **Save**.
- **Save as...** writes the theme under another name.
- **New...** makes a theme from scratch ("blank") or from any other one.
- **Delete** removes your own theme.

If the theme of the saved session is not found, the program says so and uses the classic Far theme.
<!--display-->- **Font / Display...** – font, size, zoom, cursor shape and blinking, file icons in the panel, **line spacing** (see below), **shadows** and how **marked files** look; everything applies without a restart.

**Shadows and marked files**
- Window and button **shadows**: Classic, Soft or None; the dimming behind a dialog is lightened or dropped with them.
- **Marked files:** “Text color” – only the letters change colour, as in Far; “Row background” – a background band across the whole row as well.
<!--interface-->- **User interface...** – the interface language, notifications, the visibility of the window rows, dragging, the menu on Alt, auto-indent and a few more boxes; everything applies without a restart.

Both items open one **Settings** window. The sections (Font, Text, Display, Window, Panels, Behavior, Keyboard, Editor, Console, Notices, Descriptions) are listed on the left; Up and Down switch them. Typing while the list has focus narrows it to the sections whose name, field captions or field descriptions contain the text, Backspace removes the last letter. Under the fields a short description of the field in focus or under the mouse pointer is shown; both sources can be switched off in the Notices section.

**What it sets**
- **Behavior → Menu letters** highlights letters always, only when the menu is active (default), or never. F9 activates the menu. A letter selects a category or a command in the open list, even without highlighting. Alt+letter in a file panel starts quick search.
- **Descriptions** has two lists for local folders. Separate names with commas. The first matching entry wins. Clearing a field restores its defaults.
  - **Ctrl+Alt+Z** and the status line use `descript.ion, files.bbs`. Only enter names of files in Descript.ion format (one name and description per line). If none exists, saving creates the first file.
  - **Ctrl+L** shows the opposite folder's first match for `file_id.diz, read.me, readme.txt, readme.md, read*.*`. The masks accept `*` and `?`. Scroll with the mouse wheel or focus the information panel with Tab and use the arrow keys, Page Up or Page Down. F3 opens the file for viewing, F4 for editing.
- The **interface language** (English / Русский / Deutsch / 简体中文) and pop-up notifications.
- The **window title bar, menu bar, F-key bar and status line.** A hidden row goes to the panels.
- By default, clicking empty space after the last item moves the cursor to that item. Turning this option off on the **Panels** tab lets a click activate the panel without moving the cursor.
- **Dragging files with the mouse** (can be switched off), the **menu on a single Alt press** (can be switched off), the cursor in the inactive panel, **vertical lines between columns** (Full and custom modes; Brief always has them, off by default) the **editor auto-indent on Enter** (can be switched off) and **filtering the panel while quick searching** (Alt+letter: besides moving the cursor, the files whose names do not begin with the typed text are hidden; the search box stays open after Alt is released and Esc or Enter removes the filter; the option **fuzzy filter** also keeps names that contain the typed letters in order, not necessarily next to each other; the option **keep the filter in other folders** carries it into a folder opened with Enter or a click, and then only Esc removes it; off by default).

**Hidden window rows**
- With the menu bar hidden, F9 shows it over the top row while the menu is open.
- With the window title bar hidden the **[_] [□] [x]** buttons move to the right end of the menu bar, or of the tab bar when that is hidden too.
- The window title is shown in the free space of the tab bar; the window is dragged by the free parts of the menu and tab bars and resized by its edges.
- A right click on a free spot of the tab bar opens the top menu, like F9.

**Selection and size boxes**
- **“Select all also folders”** makes Shift+Gray + / Shift+Gray − and select by extension take folders too (files only by default, as in Far).
- **“Show exact size in bytes”** shows the sizes in the panel footer (the totals of the folder or of the selection, the size of the item under the cursor) and in the status line as the exact number of bytes with the system digit grouping (`1,234,567`) instead of `1.2 M`; when the number does not fit, the short form stays. The Size column of the file list does not change.

**Opening files.** The **“Open registered file types in the shell”** box (off by default) makes Enter open a file in its registered program. F3 and F4 still view and edit. Folders and archives still open as folders, and an association of your own for the extension wins over the box.

**Vim keys on the panel.** The **“Vim keys on the panel”** box (off by default) enables these keys on the panel while the command line is empty:
- **j / k** – cursor down / up;
- **h** – go to the parent folder; **l** – open the item;
- **g / G** – jump to the first / last row;
- **/** – start the quick search; **:** – move to the command line.
<!--columns-->- **Columns...** sets the width of Brief columns and the fields shown in Wide view.

**Brief view** offers three ways to set column width.

- **Manual** uses the width entered below (10–50 characters, default 28).
- **Automatic** fits the longest name with a minimum of 10 characters. The width field is disabled. Switching back restores the saved value.
- **Auto with minimum** fits the longest name and uses the number entered in **Minimum** (10–50) as the lower limit.

Both automatic modes measure the entire filtered list separately for each panel, including files and folders outside the visible area. Columns can exceed 50 characters. Scrolling keeps the width stable. If only one column fits, it uses the full list width.

For example, in Automatic mode, a 42-character name and an icon with its gap take 45 cells. Two such columns fit in 91 cells because they share one separator (45 + 1 + 45).

**Wide view** shows the fields selected in the dialog, including available plugin columns. Enter a set name and press **OK** to reuse the selection from the column modes menu.

<!--console-->- **Console...** – opens the Settings window on its Console section: the scrollback size of the console and terminals, confirmation of a multi-line paste, removal of trailing spaces on copy and paste, return to the panels when a command from the command line ends (more in the command line help).
<!--save-settings-->- **Save settings** – writes the settings, the panels and the tabs to the settings file now, not only when the program closes; a toast confirms it or names the problem. Options changed in dialogs are applied at once; this item makes sure they are on disk, for example before a copy of the settings folder is taken.
<!--settings-file-->- **Export settings... / Import settings...** – the settings as one zip file.

**What is included.** The session and display options, keys, user menu, associations, hotlist, SSH connection list, workspaces, own themes; histories are not included.

**How it works**
- The file name field is an input with a ↓ drop-down of the files used before; by default it is `mtn2-settings.zip` in the folder of the active panel.
- Before an import the replaced files are saved as `settings-backup.zip` in the settings folder.
- The new settings take effect after MTN2 restarts.
<!--location-->- **Settings location...** – chooses where the settings are kept: the user folder (standard mode) or next to the program (portable mode, the `portable.dat` file).

**What the dialog shows.** Both places, how many files move and what stands in the way: no write access to the program folder, a program folder shared by all users, files at the target that are replaced (they stay as `*.before-switch`).

**Moving**
- The session, histories, keys, plugin settings and your own themes move together and the old copies are deleted.
- The change applies at once, without a restart. If anything fails, the old place stays in force.
- The languages and shipped themes in `resource\` always stay with the program.
<!--color-coding-->- **Color coding...** – row colors by name masks and, optionally, by size, age and attributes (the **Condition** field: terms such as `size>10M`, `age<7d`, `+H`, `-R`; the letters are H hidden, R read-only, S system, A archive, C compressed, E encrypted, L link; `age<7d` means modified less than 7 days ago); they are stored in the theme, so an edit made with a built-in theme is saved as a new theme (the program asks for its name). **F9** on a color field, or a click on the **[...]** button at its right end (it shows the field's color), opens the color picker (see below).
  Condition examples (a group applies only when the mask and the condition both match):
  - `size>100M` – files larger than 100 MB, for example to paint big logs red with the mask `*.log`.
  - `size>0 size<4K` – small non-empty files.
  - `age<1d` – changed within the last day; `age<90m` – within 90 minutes.
  - `age>30d` – not touched for a month (grey out stale files); `age>2w` – older than two weeks.
  - `+H` – hidden files only; `+HS` – hidden and system; `-R` – anything that is not read-only.
  - `size>1G age>90d -R` – big, old and writable: all three must hold (candidates for cleanup).
  - A folder has no size, so a group with a size term never matches folders; a condition with only attributes or age works for folders too. Groups are checked top to bottom and the first match wins, so put the narrow group (`*.log` + `size>100M`) above the general one (`*.log`).
- **Keymap...** – view and change keys.
<!--plugins-->- **Plugins → Manage plugins...** – installed plugins. Every plugin is on by default.

**Controls**
- **Space** on a row switches the plugin off or on (`[x]` is on, `[ ]` is off); the choice applies on **OK** and is kept between runs, **Cancel** drops it.
- **Permissions...** opens a dialog: allow the plugin to replace built-in handlers (`[replaces .zip: on]`) and what its manifest asks for, for example reading files through the program (`[needs vfs.read: on]`) or, for a WebAssembly plugin, calling the services of other plugins (`services.call`).
- **Ctrl+Up** and **Ctrl+Down** change the order of the plugins: between plugins of equal priority the higher one is asked first, and the new order applies at once.
- **Info** shows what the plugin is for and what it added (commands, keys, file types, schemes) and opens its help page when it has one.
- **Add...** installs a plugin from a folder or a `.zip` file (it must contain `plugin.json`; the folder is named after its `id`). An installed plugin is switched off: turn it on with Space and press **OK**. A plugin with the same `id` is replaced after a confirmation; a loaded plugin keeps its old version until the next start. An archive with paths outside the plugin folder is refused.
- **Remove** (or Del in the list) deletes the folder of the selected plugin after a confirmation. If its files are in use (the plugin is loaded), switch it off, restart the program and try again.
<!--external-tools-->- **External viewer/editor...** – the Alt+F3 / Alt+F4 commands; `%1` is the file path (without `%1` the path is added at the end), e.g. `"C:\Program Files\Notepad++\notepad++.exe" %1`.
- **Environment profiles...** – variables laid over the environment of new shells; see [Environment profiles](environment.md).
<!--markdown-colors-->- **Markdown colors...** – colors of the Markdown view (F3 on a `.md` file): a foreground and a background (`#RRGGBB`) and a **text style** for every element.

**Elements and styles**
- Elements: headings, bold, italic, strikethrough, code, quote, list markers, rules, links, tables.
- The style comes from a list: Theme, Plain, Bold, Italic, Bold italic, Underline, Strikethrough and combinations.
- An empty field or **Theme** in the style list keeps the theme's own; **Plain** turns off the style the element has (for example the underline of links).
- **F9** on a field or a click on its **[...]** button opens the color picker.
- The **Text / document** row sets the text color and the background of the whole Markdown view (only for Markdown, other files keep the theme colors); elements without a background of their own follow it.
- The sample next to a row is drawn with its colors and style.

**Import from Obsidian...** reads the colors from an Obsidian theme (`theme.css`, for example `<vault>\.obsidian\themes\<theme>\theme.css`).
- The **Dark** or **Light** palette is picked in the import dialog.
- The imported colors and text styles (weight, italic and underline the theme sets for headings, bold, links, quotes and table headers) replace the fields and lists (nothing is saved until OK).

**Reset** empties all fields and sets every style to **Theme**, so the theme's own colors and styles apply.

**Where they are stored.** In the active theme: with a built-in theme the program asks for the name of a new theme, your own theme is updated in place; the fields hold only what the theme sets itself (the rest is inherited).
- **Zoom**: Ctrl+mouse wheel, **Ctrl+0** – reset.

<!--color-picker-->### Color picker

The picker has:
- a grid of swatches (hues across, light to dark down; the bottom row is gray);
- sliders **H, S, L** (hue, saturation, lightness) and **R, G, B**;
- a **Hex** field next to two swatches: the color **was** when the picker opened and the color **now**.

**Keys**
- **Up / Down** switch between the grid, the sliders and the hex field.
- **Left / Right** move along the grid or change a slider by 1 (**Shift** – by 10, **PgUp / PgDn** – by 10, **Home / End** – to the ends).

**Mouse.** A click picks a swatch or sets a slider; a click on the **was** swatch returns to the original color.

The grid uses the current saturation, so the **S** slider makes it paler or more vivid. **Use** takes the color, **Theme color** clears the field so the theme's color applies again.

### Font and line spacing

The **Line spacing (as in a terminal)** checkbox in **Options → Font / Display...** makes rows 15% of the font size taller; the text stays centred in the row, frames and highlights stretch over its whole height. It is off by default: rows are as tall as the font's line, and more of them fit on the screen. For Cascadia Mono 11 pt that is 17 pixels without spacing and 19 with it – the same as in Windows Terminal.

Font size is in typographic points, as in Windows Terminal and the Windows console: 6 to 24 pt, in half-point steps from 8 to 12 pt. At 100% Windows scaling 1 pt = 4/3 pixel: 10.5 pt is 14 pixels (the former default), 11 pt is 14.7 pixels.

Two more options in the same dialog make the text crisper:
- **Snap font size to device pixels** rounds the letter size to whole physical screen pixels. With 125% or 150% Windows scaling and fractional sizes (11 pt) the strokes then have an equal weight. The cell size can change slightly. Off by default.
- **Text contrast** (Off, Low, Medium, High) fills in the faint anti-aliased fringe: thin light text on a dark background reads firmer. Off by default.
- **Cell width** and **Cell height** add 0 to 4 physical pixels to every cell. They help a font whose letters touch or whose rows sit too tight. Letters stay centred in the cell, frames fill it completely. 0 by default.
- **Fallback font** names a second font family for the characters the main font lacks, such as CJK ideographs and symbols. Type the family name; an empty field, or a family that is not installed, leaves the choice to Windows. The fallback does not change the cell size: that comes from the main font.

#### Why text looks different from Far

Far does not draw its text itself: the console window it runs in does – Windows Terminal or the classic Windows console – with its own font and rules. Compared with the same font, size and colours, MTN2 and Far draw the same letters: stroke weight and antialiasing match. The differences come from settings:
- **Font and size.** Windows Terminal defaults to Cascadia Mono 11 pt. MTN2 uses the font and size from Font / Display (Cascadia Mono if installed, otherwise Consolas; 10.5 pt). Narrow, light fonts such as Ubuntu Mono look thinner and paler, especially on blue.
- **Row height.** Windows Terminal adds about 15% of the font size to the font's line. In MTN2 that is the Line spacing checkbox; without it rows are tighter. The classic Windows console takes the row height from the font's Windows metrics, which can be another 1–3 pixels taller (Cascadia Mono 11 pt – 20 pixels).
- **Colours.** MTN2's colours come from its theme; Far's from its own highlighting and the terminal's colour scheme. In the default theme plain files are light grey; in Far they are usually cyan, with twice the contrast on blue, so the text looks bolder.
- **Antialiasing.** MTN2 uses greyscale antialiasing. So does Windows Terminal when the profile's `antialiasingMode` is `grayscale` (the default); with `cleartype` letters get coloured fringes. The classic Windows console uses ClearType when it is on in Windows.
- **Windows scaling.** Both draw text in physical screen pixels, so it is equally sharp at 125% and 150%.

#### When they match

MTN2 matches Far in Windows Terminal in cell size, stroke weight and row height when:
- the font is the same (Windows Terminal's default is Cascadia Mono);
- the size is the same (Windows Terminal's default is 11 pt);
- Line spacing (as in a terminal) is on;
- the Windows Terminal profile uses `grayscale` antialiasing;
- MTN2's theme and Far use similar colours.

With the classic Windows console (Far without Windows Terminal) they will not match exactly: its row height and ClearType are its own.

### Notifications

Commands that change nothing on screen confirm themselves with a short notice in the bottom right corner; it disappears after a few seconds and does not take keys. Notices appear for:
- **Alt+Shift+Ins** / **Ctrl+Shift+Ins** – the path / name copied (or “Nothing to copy”);
- **Ctrl+C** / **Ctrl+X** (**Ctrl+Ins** / **Ctrl+Del**) on the panel – the files placed on the clipboard;
- copying text in the viewer / editor (without a selection – the current line), in the command line and in a terminal;
- **Ctrl+R** – the panel refreshed;
- **Ctrl+Shift+O** – the folder the console went to;
- **Ctrl+Alt+R** – the item restored from the Recycle Bin;
- **Ctrl+Alt+D** – the folder added to the hotlist;
- selection by mask (**Gray +/−**, **Ctrl+Gray +/−**, **Alt+Gray +/−**) that changed nothing – shown in red.

Notices are turned off in **Options → User interface...** (“Show pop-up notifications”), where the **Show for** time is also set. A notice stays while the mouse is over it; a click closes it. The update-check notice is the exception: it has its own checkbox (see [Updates](updates.md)).

### Updates

Checking for and installing new versions, their settings and what goes over the network are on the [Updates](updates.md) page.

---

[Contents](index.md)

## Viewing and editing files

**PE viewer** – the `mtn.devtools` plugin displays headers, sections, imports, exports and resources in EXE, DLL and BPL files without executing them. Choose Plugins > Developer tools > PE viewer for the file under the cursor or the open document. The report opens in a new tab. A certificate table does not establish signature validity or publisher trust. Neither is checked.

**F3** – view, **F4** – edit, **F6** – switch viewer ↔ editor without closing the file.

**Alt+F3** / **Alt+F4** – open the cursor file in the external viewer / editor. The commands are set in **Options → External viewer/editor...**; without them Alt+F3 opens the file with its Windows program and Alt+F4 with the Windows “Edit” command, or Notepad if there is none. Files on disk only.

| Key | Action |
| --- | --- |
| F7, Ctrl+F (in the viewer also `/`) | the search dialog (see below) |
| Shift+F7 / Alt+F7, F3 / Shift+F3 | next / previous match (with **Reverse search** on, the two swap) |
| Ctrl+F7 | find and replace (editor): the same options and buttons, plus **Replace** and **All** |
| Alt+F8 | go to line |
| F8 | next encoding; Shift+F8 – choose an encoding |
| F4 (in the viewer), Ctrl+H | HEX mode (in the editor's HEX mode bytes can be edited) |
| Ctrl+M | Markdown: rendered view ↔ source text |
| Tab / Shift+Tab | Markdown: next / previous link |
| Enter, click on a link | Markdown: open a local link (`other.md`, `other.md#section`, `#section`) in the same window; an external link (`https://…`, `mailto:…`) opens in the default application after a confirmation |
| Backspace / Alt+← | Markdown: return from a followed local link |
| F2 | save (editor) / word wrap (viewer; remembered per file along with the position) |
| Ctrl+Shift+F | viewer: follow the end of a growing file (a log); leave with the same key, a scroll up, Up, PgUp, Home or another mode |
| Ctrl+S | save |
| Ctrl+Z / Ctrl+Shift+Z | undo / redo |
| Ctrl+Y, Ctrl+D | delete the line |
| Ctrl+K | delete to the end of the line |
| Ctrl+N | insert an empty line below |
| Horizontal scrollbar | appears on the bottom border in F3 and F4 when wrapping is off and a line exceeds the window width. Use the arrows, click the track or drag the thumb |
| Alt+Z | toggle soft wrap in the editor without changing the file. The editor remembers the setting per file. Up, Down, Home and End follow screen rows |
| Ctrl+Alt+S / Ctrl+Alt+Shift+S | sort the selected lines (the whole file without a selection) ascending / descending |
| Ctrl+Alt+U | remove repeated lines |
| Ctrl+Alt+F | format the text to a given width (paragraphs are separated by blank lines) |
| Alt+→ / Alt+← | shift the selected lines (the current line without a selection) right / left |
| Alt+Shift+arrows (and Home / End / PgUp / PgDn), Alt+mouse | select a rectangular block – the same columns of several lines; Del, Backspace, typing and Ctrl+X / Ctrl+C / Ctrl+V act on every line of the block, a copied block is pasted as a block |
| Enter (editor) | the new line starts with the indent of the line it continues (the blanks left of the cursor); the mode is switched on and off with **Ctrl+Alt+I**, in the Edit menu and in the settings (User interface) |
| Ctrl+Shift+8 | show or hide spaces (·), tabs (→), non-breaking spaces (°), line breaks (¶) and other control characters (□) in text mode |
| Ctrl+F2 | set / clear the bookmark of the cursor line (the line is marked with ■ in the frame on the left) |
| Ctrl+Shift+F2 / Ctrl+Alt+F2 | go to the next / previous bookmark (wrapping around) |
| Ctrl+Alt+B | list of the bookmarks (line number and text): Enter goes to the chosen one |
| Ctrl+Home / Ctrl+End | to the start / end of the file |
| Ctrl+C / Ctrl+X / Ctrl+V | copy (without a selection – the line) / cut / paste |
| Esc, F10 (in the viewer also 5 on the numeric keypad) | close |

Large files are streamed, not loaded as a whole. If the file changes on disk, the open window is updated. For a read-only file the program offers to open it for writing by clearing the attribute.

<!--bookmarks-->**Bookmarks.** **Ctrl+F2** marks the cursor line, **Ctrl+Shift+F2** / **Ctrl+Alt+F2** go to the next / previous one and **Ctrl+Alt+B** opens the list: Enter goes to the chosen line, Esc closes it.

<!--find-->**Search dialog.** The field keeps earlier searches (**Ctrl+↓** / **Alt+↓**); the options are **Case sensitive**, **Whole words**, **Regular expressions** and **Reverse search**.

**The field and matches**
- **Word** puts the word under the cursor into the field, **Selection** puts in the selection (the current line when nothing is selected; the first line of a multi-line selection). With **Regular expressions** on, the text of those two buttons is escaped.
- A found match is selected and **F3** / **Shift+F3** go on from it. A match never spans a line break.
- With **Regular expressions** the pattern is a PCRE expression and in the replacement `$0` is the whole match, `$1` ... `$9` are the groups and `$$` is a dollar sign; without the option the replacement is taken as it is. A pattern that cannot be compiled is reported and nothing is searched.

<!--replace-->**Replacing**
- **Replace** in the Replace dialog goes through the matches one by one: each is shown selected, with the text, its replacement and the line that holds it, and is answered with **Replace** (replace it and go on to the next), **All** (replace the rest without asking), **Skip** or **Cancel**.
- When the end of the text is reached and the search began in the middle, it offers to continue from the beginning (from the end when searching backwards).
- **All** in the Replace dialog replaces every match of the whole text in one go.
- Both ways show how many replacements were made at the end of **All**, are undone with a single **Ctrl+Z**, and put the cursor back where it was before the replace.

**Long searches.** A search or replace that takes more than a moment opens a progress window with the percentage (and, while replacing, the number of matches); **Esc** or its **Cancel** button stops it, and the text cannot be edited until it ends. A stopped **All** of the Replace dialog changes nothing; after **All** in the question about a match, the replacements already made stay and one **Ctrl+Z** takes them back.

**What is remembered.** Case, whole words and regular expressions are remembered between runs; **Reverse search** only until MTN2 closes.

---

[Contents](index.md)

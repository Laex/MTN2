## Top menu (F9)

**F9** or **Alt** opens the menu.
- In **Plugins**, a single command runs directly. Multiple commands appear under the plugin name. Unavailable commands are dimmed. **Right** or **Enter** opens a submenu, **Left** or **Esc** returns one level. The mouse wheel scrolls the open list.
- Arrows move, **Enter** runs, **Esc** closes.
- The highlighted (accent) letter of an item runs it at once – in any keyboard layout: with a submenu open the letter is looked up among its items, otherwise among the categories.
- Item keys are shown to the right of the items. Items unavailable in the current mode are gray. Items that do not apply to the kind of panel are left out: in a plugin list (processes, services, Docker and so on) the Files menu has no attributes, links, archives, Windows context menu or running programs, and Restore from Recycle Bin is shown only in the Recycle Bin. Where a plugin turned off an F-key, its item (View F3 ... Delete F8) stays in place but is gray.
- A menu that does not fit in the window scrolls: a bar with ▲ ▼ marks shows on its right border, the selected item always stays in view, and the mouse wheel moves the selection.

**Shift+F9** (or "Find command..." in the ≡ menu) opens the command palette, a search over the menu items.

**Searching**
- Typing narrows the list: the words of the caption, of the category and common synonyms are matched ("shell" finds "Background console..."; "bc" finds it by the first letters of its words).
- The query shows in the field above the list; a word of the query may contain `?` (one character) and `*` (any run of characters).
- The search also covers the shortcut column: "F9" finds the commands whose shortcut uses F9, "shift" every shortcut with Shift, "ctrl+f" the shortcuts that contain Ctrl+F.
- The numbered items of the Change Drive list (Android, Docker, Recycle bin and so on) are listed too, found by name or by address scheme ("adb"); Enter opens the item in the active panel.
- Your own search words go into `aliases.json` in the settings folder: `{ "tmaCmdConsoleProfile": "bash, zsh" }` – the item name and the words, comma separated or as a list. The file is read again each time the palette opens.

**Keys**
- Arrows select, **Enter** runs, **Backspace** erases, **Esc** closes.
- **Ctrl+K** opens the key list on the selected command, so its key can be changed; closing the list returns to the palette with the same search and command, and the new key shown (a command without a key of its own says so). On a plugin command it opens a field for a single key instead (an empty field leaves the command without a key; the plugin's own key is brought back by entering it or with **Reset**); the choice is kept in `plugin-keys.json` in the settings folder.
- The palette's own key can be changed in the keymap (command `CommandPalette`).

**What is listed.** With an empty query, only the items available now, the commands run last first. A search also finds the items that cannot run now (as in the menu, they are grey): they come after the others, Enter does nothing on them, and the line under the list says they are not available now. Commands that have no menu item (Ctrl+Enter, Alt+Shift+Enter and the other panel keys) are listed in the "Keys" category together with their shortcuts.

**Key hints.** When the program enters a new state, it shows a short notice with the useful keys once for good.

**When they appear**
- After a search, in an archive, in a temporary panel, in a workspace, in an SFTP or plugin folder, in the Recycle Bin.
- When files are selected, in the quick view and the info panel, with a second panel tab or workspace, with background jobs.
- In the console and a terminal, in the viewer, the hex view, Markdown and the editor, with the menu open, while a command is being typed and after a console program is started with Enter.
- Further hints name rarely used keys: with several files selected, on an archive under the cursor, in a long folder, after many folder changes, with a folder of the same name in both panels and with lines selected in the editor.

**How they work.** The keys come from the current keymap. The hints already shown are remembered between runs. In **Options → User interface** the "Show key hints" check box switches them off and the "Reset hints" button makes them new again; with pop-up notifications off there are no hints either.

---

[Contents](index.md)

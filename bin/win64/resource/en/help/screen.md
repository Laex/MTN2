## Program screen

From top to bottom:
- **Top menu** – the Left / Files / Edit / Go / Commands / Options / Right categories and a clock. Opened with **F9**, **Alt** or a click.
- **Workspace tabs** – sets of panels and terminals (see [Tabs and workspaces](workspaces.md)).
- **Two file panels** – the active one is highlighted by its frame; **Tab** switches sides. Drive letters are shown on the bottom edge of a panel.
- **Command line** – a prompt with the current folder.
- **F-key bar** – hints for the actions of the current mode; you can click them. While Shift / Ctrl / Alt is held, the bar shows the matching actions. In a window 100 columns wide or more, the bar on the panels also names the key of the command palette on its left.
- **Status line** – facts about the panel; clicking a section opens its dialog: the side and the free space open the drive list, the path opens the folder history, the column mode opens the mode menu, the item or the selection opens its properties. In the viewer and editor: the position opens Go to line, the encoding opens the encoding list, the search result opens Find. While a menu is open, the line explains the command under the cursor.

The **console** lives under the panels: **Ctrl+O** (or **Esc** with the focus on the panel) hides the panels and shows the command output.

The window title shows **[Administrator]** when MTN2 itself was started as administrator, and **[Admin helper]** while the administrator helper runs (see [File operations](fileops.md)).

**Dialog buttons** press like real ones: a pressed button moves right and covers its shadow.
- **Mouse.** The command runs when the mouse button is released over the same button; move the pointer away and release there, and nothing happens.
- **Enter and Space.** They hold the button down until the key is released, and the command runs on release; pressing **Esc** meanwhile lifts the button without running the command and leaves the dialog open.
- **The highlighted letter and Y / N.** They push the button down for a moment and then fire it.
- Otherwise **Esc** closes the dialog at once.

**Hotkey letters in dialogs.** Buttons, checkboxes and radio buttons have one letter of their caption highlighted in colour (underlined in some themes).
- Pressing that letter presses the button, toggles the checkbox or selects the radio button; while the focus is in an input field, press it with Alt.
- The letter also works from the other keyboard layout: "Skip" with a highlighted S responds both to S and to the Cyrillic letter on the same key.
- The default button (in angle brackets) and the cancel button need no letter – Enter and Esc do that.

**F1** – help on what is on screen (panels, viewer, the open dialog or menu); **F1** inside the help – the contents. A dialog with a help page also shows a **[?]** mark in its top frame, left of the close mark; a click on it opens the same page. **F10** – quit.

---

[Contents](index.md)

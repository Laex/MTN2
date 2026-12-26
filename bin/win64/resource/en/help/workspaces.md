## Tabs and workspaces

<!--panel-tabs-->**Panel tabs** – each side has its own. The **[+]** button after the last tab, or a double click on an empty spot of the tab row, creates a new one:

| Key | Action |
| --- | --- |
| Ctrl+T | new tab |
| Ctrl+Shift+T | reopen the last closed panel tab |
| Ctrl+W | close the tab |
| Ctrl+Alt+T | lock or unlock the tab (a locked tab has an accent-coloured background: going to another folder opens a new tab, and it cannot be closed) |
| Ctrl+Tab / Ctrl+Shift+Tab | next / previous panel tab (on a document or terminal – workspace) |

The Commands menu duplicates a tab with its history, cursor and selection, reopens a closed tab or clears the list. Each workspace remembers up to 20 closed tabs for the session. In the list, `<` means left and `>` means right. If the folder is unavailable, the entry remains available for retry. In terminals that cannot distinguish Ctrl+T from Ctrl+Shift+T, use F9 or Shift+F9.

The Commands menu sets or resets the panel tab name and selects one of six colors or the theme default. Names and colors survive navigation and restart. With multiple tabs, `*` marks the active tab. `!` marks a locked tab and `#` with a number marks a linked one.

<!--workspaces-->**Workspaces** – the tabs of the top row (**Ctrl+Shift+W** creates one, **Ctrl+Alt+PgDn** / **Ctrl+Alt+PgUp** switch). Each one holds its own pair of panels or a terminal. A double click on a tab renames it; the **[+]** button right after the last tab creates a new one.

<!--saved-->**Saved workspaces** – **Ctrl+Shift+D** (list, jump, delete), **Ctrl+Alt+Shift+D** – save the current one.

<!--findtows-->**Search results to a workspace** – **Ctrl+Alt+F7** (the **Commands** menu) adds links to the marked items of the active panel, or to all of them when none is marked (for example the **Alt+F7** results), to the `ws:///` link panel and opens it in the other panel. Equal names get a number, items already linked are not repeated, and items inside archives or plugin schemes are skipped. When the workspace already has links or saved sets exist, a choice appears: add to the current set, replace it, create a new set, or add to a saved one; a changed set is saved before it is replaced. Save the set with **Ctrl+Alt+Shift+D** to come back to it later.

---

[Contents](index.md)

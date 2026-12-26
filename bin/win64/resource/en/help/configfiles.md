## Settings files

**Named profiles** – `--profile "My project"` creates or opens a profile with separate settings, history and session. Settings profile in the menu and command palette selects the profile for the next launch. Enter an existing or new name in the first field. To clone a profile, enter its name in the second field. Leave both fields blank to clear the selection. Add `--save-profile` to remember the selection or run with `--reset-profile` to clear it. Precedence is `--profile`, then `MTN2_CONFIG_DIR`, then the saved name, then standard or portable settings. Profiles live in the `profiles` subfolder of the base settings folder.

`--profile Copy --clone-from "My project"` creates a new profile with the original keymap, plugin shortcuts and Markdown colors. History, session and connection details stay in the source profile.

The settings folder is `%APPDATA%\MTN2\`. If a `portable.dat` file lies next to `MTN2.exe`, settings are kept next to the program (portable mode).

| File | Contents |
| --- | --- |
| `session.json` | state of the window, panels and tabs, theme, font, language |
| `keymap.json` | redefined keys |
| `environment.json` | environment profiles for shells |
| `aliases.json` | your own search words for the command palette |
| `history.json` | command history |
| `folderhistory.json` | folder history |
| `filehistory.json` | file history (Alt+F11) |
| `externaltools.json` | external viewer and editor (Alt+F3 / Alt+F4) |
| `themes\*.theme.json` | your themes (Settings → Theme...) |
| `dialoghistory.json` | dialog input field history |
| `workspaces.json` | saved workspaces |
| `sshconnections.json` | SSH/SFTP connections |
| `associations.json` | file associations |
| `usermenu.json` | main user menu (F2) |
| `.mtn2menu.json` (in any folder) | menu of that folder and the folders below |

---

[Contents](index.md)

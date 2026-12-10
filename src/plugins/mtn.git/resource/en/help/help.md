# Git status

The status line starts with a clickable `?` badge that opens this page. The remaining badges show the git state of the folder of the active panel: the branch, commits ahead and behind, staged, modified, new and conflicted files, or `clean`.

## Status counters

- **ahead**: commits in the current branch that are not in its upstream branch.
- **behind**: commits in the upstream branch that are not in the current branch.
- **staged**: tracked paths with changes added to the index.
- **modified**: tracked paths changed in the working tree relative to the index.
- **new**: untracked paths.
- **conflicts**: paths with unresolved merge conflicts.

The counters count paths, not changed lines.

The file names in the panels are colored by their git state.

| Key | Action |
|---|---|
| Ctrl+Shift+G | show the git diff of the file under the cursor in the viewer |

## Plugins menu

The git items and Ctrl+Shift+G work only while the active panel is in a folder of a git repository; elsewhere the menu shows just the plugin's name.

- **Git: add to the index** and **Git: remove from the index** work on the marked files and folders, or on the one under the cursor when nothing is marked. Deletions inside a folder are added with it. Removing from the index leaves the files as they are.
- **Git: commit...** shows what is in the index and asks for a one-line message. The message of a commit that failed is kept for the next try.
- **Git: switch branch...** switches to a local branch you pick. git refuses when that would overwrite local changes.

The commands run in the background and can be cancelled in the job list. A long answer of git, a refused hook for one, opens in the viewer. Pull, push and stash are done in the console.

`git` must be in PATH. A folder outside a repository shows nothing.

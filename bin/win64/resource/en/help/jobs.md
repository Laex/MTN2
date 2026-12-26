## Background jobs

<!--job-list-->Choose **Background** in the confirmation or progress window to keep using the panels during a copy, move or delete. **Ctrl+Shift+J** opens the job list.

**Source panel markers.** A background delete marks each name with `×`, a move with `→`. With icons enabled, the marker fits between the icon and the name. Pending names are dimmed. The marker of the file or folder being processed is highlighted. Copy jobs leave names unmarked.

The panel refreshes in batches. Files and folders disappear as they leave the source folder. Skipped items and items left after cancellation lose their markers. Cancelling does not undo completed moves or deletions.

<!--stop-->A job can be stopped from the progress window with the **Cancel** button, **Esc** or a click outside the window; the Cancel and Cancel all buttons in the job list do the same.

A question comes first: “Cancel the current operation?”:
- **Stop** stops the job;
- **Continue** (the default button, also Esc) returns to the previous window.

After **Stop** the progress window closes at once and the job finishes stopping by itself: until it notices the request it stays in the job list, without a chip.

Dialog buttons are pressed with **Enter** and **Space**: the button looks pressed while the key is held and acts when the key is released. Esc before the release lifts the button without acting.

<!--queue-->**Queue, pause and speed.** Copy and move jobs that touch the same drive run one after another; the rest wait in the queue (`..`). In the job list (**Ctrl+Shift+J**), with a job selected:
- **Pause/Resume** holds a running copy at its next chunk (chip `||`, state "paused") or keeps a queued job from starting; a held job keeps its drive busy until it is resumed or cancelled;
- **Up** and **Down** change the start order of queued jobs;
- **Speed** steps the copy speed limit of the job through none, 1, 5, 20 and 100 MB/s (shown in the state column). The limit applies to copying between local folders.

<!--errors-->When a copy, move or delete stops with an error, the error window offers **Retry**, **Skip**, **Skip all**, **Cancel** and, for “Access denied” on a local path, **Admin**: it repeats the item and the rest of the job through the administrator helper (see [File operations](fileops.md)).

Background jobs show at the right of the tab bar: one chip per job and a list button at the end.

**Chips**
- A chip has an icon for the operation and its progress: `»` copy, `►` move, `▼` recycle, `‼` delete, `■` pack, `□` unpack.
- Instead of a percentage it can show `..` (queued), `?` (waiting for an answer) or `!` (failed).
- Clicking a chip brings that job back: its progress window, question or error message.
- The `[≡N]` button opens the job list.
- With no background jobs nothing is shown there, whether or not the status line is visible.

**Finishing.** When a job that ran in the background for a while finishes, a toast says so; if it stopped with an error, the toast is shown even with notifications turned off, and clicking the job's chip opens the error.

---

[Contents](index.md)

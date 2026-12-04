# Registry, processes and services

The plugin adds three folders to the Change Drive list (Alt+F1 / Alt+F2): Registry (`reg:///`), Processes (`proc:///`) and Services (`svc:///`).

## Registry

Keys are folders, values are files; the default value of a key is `(Default)`. A `/` in a name is written `%2F`.

| Key | Action |
|---|---|
| F3 | show a value: its type and data |
| F4 | edit a value (REG_SZ, REG_EXPAND_SZ, REG_DWORD, REG_QWORD, REG_MULTI_SZ) |
| Shift+F4 | make a new value (a string unless the text starts with a `Type:` line) |
| F7 | make a key |
| F8 | delete a key with everything in it, or a value |

The text of a value starts with `Type: REG_X` and an empty line. Changing the type name in the first line changes the type when the value is saved. Binary values are shown as a hex dump and cannot be edited.

## Processes

Every process is a file `name.exe (pid)`; its size is the working set and its date the start time. F3 shows the path, parent, priority, memory, page faults, working set limits, handles, GDI and USER objects, times and the loaded modules. F8 (or Del) ends the process (the program asks first). Alt+F7 filters the list by a mask. Quick View (Ctrl+Q) shows the same details as F3, for services too.

## Services

Every service is a file named "Display name [id]", colored by state: green running, grey stopped, yellow starting or stopping; a running service also has `*` in front of its name. F3 shows the display name, start type, command line, account and description. Alt+F7 filters the list by a mask; a word without * and ? is found anywhere in the row and in the columns, hidden ones included, so it also finds services by their description (Windows).

| Key | Action |
|---|---|
| Ctrl+Alt+F5 | start the service under the cursor |
| Ctrl+Alt+F9 | stop it |
| Ctrl+Alt+F10 | restart it |

The keys are named in the F-key bar while Ctrl and Alt are held. The **Plugins** menu does the same and also pauses and resumes the service.

Starting, stopping and many registry keys need an administrator: start MTN2 elevated when the program answers "access denied".

## More commands (Windows)

The **Plugins** menu has these commands for the item under the cursor. The service items and keys appear only in the service list, the process items only in the process list:

| Command | Action |
|---|---|
| Processes: priority | set the priority class (low ... high) |
| Processes: suspend / resume | freeze or thaw every thread of the process |
| Processes: end process tree | end the process and everything it started (asks first; Ctrl+Shift+F8) |
| Services: start automatically / manually / disable | change the start type |
| Copy PID / name / file path | put it on the clipboard |
| Show file in folder | open the folder of the program file in the panel (Ctrl+Alt+F3) |
| Go to the linked service or process | from a process to the service it hosts, from a service to its process (Ctrl+Alt+F4) |
| Auto-refresh | refresh the process and service lists every 3 seconds |

F3 on a process also shows the owner, the services that run in it and its TCP/UDP endpoints; F3 on a service shows the services that depend on it ("Required by"). On Linux F3 on a service ends with the last lines of its journal.

Columns: in the Custom column mode (**Columns...**) processes show PID, priority, thread count and CPU % (and PPID, owner and file on request); services show State, start type and PID (and display name, account, file and description on request); click a header or press Ctrl+F12 to sort by one. CPU % is the share of all processors since the previous refresh of the list.

# Developer tools

The commands are in the Plugins menu and open their result in a new viewer tab. The original file is not changed.

**PE viewer** – the `mtn.devtools` plugin displays headers, sections, imports, exports and resources in EXE, DLL and BPL files without executing them. Choose Plugins > PE viewer for the file under the cursor or the open document. The report opens in a new tab. A certificate table does not establish signature validity or publisher trust. Neither is checked.

## JWT inspector

Looks for a JSON Web Token (`eyJ...` in three parts separated by dots) in this order: the selection, the line with the cursor, the whole document, the clipboard. It shows the algorithm, the dates of `iat`, `nbf` and `exp` in UTC with the time left or passed, the decoded header and payload, and the token itself.

The signature is **not checked**: that needs the secret or the public key of the issuer. A token with `alg: none` is marked as unsigned.

## Byte map (entropy)

Takes the open document if it is a file on disk, otherwise the file under the cursor of the active panel. The file is read in blocks (at most 1024 of them; a block above 64 KB is sampled by its first 64 KB) and the Shannon entropy of each block is drawn as one character:

| Character | Bits per byte | Usually |
|---|---|---|
| `_` | below 0.1 | zeros or one repeated byte |
| `.` `-` | up to 4.5 | sparse data, text |
| `+` | up to 6.0 | text, code |
| `*` | up to 7.2 | code, dense data |
| `#` `@` | 7.2 and more | compressed or encrypted data |

Below the map the regions at 7.5 bits per byte and above are listed with their offsets. The scan runs in the background and can be cancelled in the job list.

## Check JSON/XML/YAML

Checks the whole open document. The format comes from the extension, otherwise from the first characters. JSON and XML are checked in full (XML for well-formedness only, without DTD or schema). YAML gets a basic check: tabs in the indentation, unclosed quotes and unbalanced brackets. The first error is shown with its line and column.

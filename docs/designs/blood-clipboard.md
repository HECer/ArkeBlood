# Windows clipboard export from the Blood list

Baseline 00edfa53, docs/keyboard.md and crates/platform/src/windows/fileops/clipboard.rs.
Deliver outbound copy first so selected local files can be pasted in Explorer.
Ctrl+C and Ctrl+Insert export CF_HDROP with Preferred DropEffect COPY.
Ctrl+Shift+C exports full paths as CF_UNICODETEXT, one per line with CRLF,
without a trailing newline. Announce success with count and format, and
report busy, invalid and failed cases in the existing transfer status.
Mention the shortcuts in the desktop help. These keys affect the Windows
clipboard only. Existing toolbar Copy, Cut and Paste use a separate in-window
queue. Label that distinction at the point of use. No automatic fallback.
Inbound paste, move effects, delayed rendering, virtual files, mixed parents
and other platforms are separate work. Never publish a move or delete files.

## Boundaries

Only the focused local Windows list may dispatch a nonrepeating command.
Require the already active pane and current revision, ready idle unfiltered
listing with no refresh or dirty flag, selection,
no pending motion, editing, search, archive, preview, dialog or transfer.
Check the selected count before cloning, then require exactly that many
eligible rows in listing order. Reject the
whole request for invalid UTF-8, embedded NUL or line breaks, ambiguous
or nonlocal paths, traversal, reserved components, device or UNC paths,
empty selections, more than 4096 paths or over 4 MiB of UTF-16 payload
including CRLF separators and all terminators, excluding header and effect.
Use drive-absolute normal paths with backslashes. Local means the folder
list, excluding remote providers and explicit UNC syntax. A mapped drive
letter or junction is allowed. Physical locality is not verified.
No filesystem probes or path resolution on the UI thread. This is a snapshot
of path strings, with no promise the files still exist or point to the same
objects when pasted. Shell recipients handle their own access and conflicts.

## Publication

Sample GetClipboardSequenceNumber once on the UI thread when accepting
the export command, before payload construction or worker dispatch. Fail
on zero or a changed sequence under lock. Build the bounded payload in
Blood on the transfer worker. A narrow Windows bridge owns
the DROPFILES header, wide list with extra final NUL, text terminator and
DWORD effect. Preallocate movable zeroed global memory and register formats
before opening the clipboard. Use a message-only owner window. Open once,
fail promptly on contention, check the clipboard sequence against the one
captured for the command before emptying, then publish. Never read or save
other clipboard data. Publish the effect first, then the list. On partial
failure clear only while still holding the same open clipboard. Close,
destroy the owner and release only untransferred handles on every path.
After emptying, previous contents cannot be restored. Report that risk on
failure. Run publication on the transfer worker so a slow previous owner
cannot stall navigation. Reserve the existing busy slot through completion,
ignore a second copy, and leave the in-window queue intact. Navigation does
not revoke the dispatched snapshot. Stop and Stop and close cancel up to
the last worker stop check before entering native publication. Thereafter
finish the single attempt and report its actual result. Join on shutdown.
Do not retry after cancellation or failure.

## Verification

Run Blood reducer and encoding tests including Unicode, nested paths,
exact and over-limit sizes in both formats, mapped drive syntax, rejection,
focus, stale revisions, repeats, delayed dispatch, second copy and close.
Exercise native formats, allocation, ownership, contention, sequence change
before worker startup and partial failure with a fake Win32 clipboard in
a test-only target. Use that fake for any synthetic UI export tests too.
Never access the interactive station clipboard from tests, including private
desktop tests. Check list focus and status using synthetic input or reducer
fixtures, document any remaining real Explorer interoperability gap and run
the isolated full suite and clean Windows CI before reporting success.

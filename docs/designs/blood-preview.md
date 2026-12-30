# Blood desktop file preview

## Scope and rollout

Add read-only text and hex viewing to the Windows Blood browser, reachable
from ordinary files and recursive search hits. Keep folder navigation,
selection and search state intact. This is one migration step. The Rust
reference also supports other encodings, text selection, richer viewers
and keyboard shortcuts. Track those separately in blood/MIGRATION.md.
Ship only in the Blood build after review and isolated tests. A revert
removes the viewer without changing any saved file or settings.

## Behavior and constraints

An explicit Preview button opens a full-window view with a close action,
path, encoding, byte range and paging controls. Use the existing read
workers and generation counter. Reject obsolete row revisions and replies.
Close dismisses pending reads immediately, though an OS read may finish
later. Keep editing and transfer commands unavailable inside the viewer.
Defer folder refresh while open. Show a change notice and allow explicit
reload. Reopen by path and resample encoding on every page, accepting
the current file even after replacement. This is a live path view.
Keep the folder refresh pending on reload but clear the viewer notice
until another change arrives. Tell the user that paging reads current data.

Read only regular files. Check the final component with lstat, open
without following a final link and compare handle metadata with the path
check. This does not secure parent directories against concurrent renames.
Read a 4 KiB page plus at most three bytes on each side and optionally a 4 KiB
encoding sample. Close each descriptor even on error. When a file shrinks
past the offset, return to its first page. Show an error for unavailable
files and an explicit empty-file state for zero bytes.

Support UTF-8 and UTF-16 in both byte orders. Use BOM and zero-byte
heuristics. Keep split Unicode scalars on their starting page. Validate
the adjacent bytes before skipping any continuation byte or surrogate.
Report the actual byte span and omit a final text page consumed entirely by
lookahead. Manual hex paging always uses exact 4 KiB boundaries. Treat
malformed text and embedded NULs as hex where detected. Provide a manual
hex view with offsets and printable ASCII. Never execute file contents.

## Verification

Use the isolated Windows runner for all builds and tests. Cover BOM,
line breaks, Unicode page boundaries, empty and missing files, binary
data, links, cancellation and selection. Exercise preview, hex toggle,
external edits, reload, paging and return to the same folder page in the
release and delayed UI builds. Inspect code and record review findings.
Use disposable fixtures and a private Windows desktop without switching
focus or sending input to the interactive desktop. Do not touch user settings.
Check fixture contents before and after viewing. Include search restoration,
malformed boundaries, terminal split scalars, file shrink, replacement and
changes after reload. Test actual Windows links where the host permits them.

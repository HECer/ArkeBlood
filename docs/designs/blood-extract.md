# Extract ZIP contents on Windows

Extend the approved read-only browser with an explicit **Extract all**
action. The source archive stays unchanged. Rust at `00edfa53` in
`crates/core/src/archive.rs` and `archive/take.rs` preserves completed
items on cancellation and avoids overwrites. This first Blood operation
uses only a new sibling directory, with no merging, archive edits,
passwords, external commands or arbitrary destinations.

## Contract

Offer the action on archive listings only. Show the full destination
(`<archive filename>.extracted` beside the actual ZIP even in search),
file count and declared bytes. Explain that the entire displayed snapshot
will be used, including when its source has changed. Require confirmation.
Bind it to the acknowledged archive version and UI generation. Invalidate
on navigation or refresh. Use the existing archive worker, keep the UI
responsive and serialize extraction with archive work. Disable navigation
and duplicate submissions until the terminal reply. Offer Stop, show
completed file counts and retain deferred watcher refreshes. Stop requests
do not discard the terminal result. On window close request stop and wait
for the worker to release handles without blocking on progress delivery.
Use separate atomic stop and completed-count fields. Reserve the existing
reply channel for completion. Guard queued Close, Back, Cancel and watcher
actions before the normal loading handler. Signal Stop before joining.
Repeated Stop is harmless. Check it during preflight, before every create
and between chunks. Before root creation report cancellation with no
output. After the final item commits report success even if Stop races it.

## Filesystem boundaries

Keep the browser limits and reject extraction before writing if any file
exceeds 8 MiB, total declared bytes exceed 512 MiB or a component fails
Windows validation. Include the output folder in validation. Reject empty,
dot and parent parts, separators, streams, controls, trailing spaces or
dots, reserved devices including superscript digit aliases, CONIN$ and
CONOUT$, invalid UTF-16 lengths and case-insensitive sibling conflicts.
Preserve actual spelling. Process only regular files and directories.

Use Blood bindings to Windows APIs. Limit destinations to local drive
paths. Walk from the drive root by handle, opening each existing parent
component without following reparse points. Refuse remote volumes,
reparse points and ambiguous components. Pin the parent directory identity
at archive load and compare at extraction. Create the output root and
each child exclusively relative to the verified parent handle with
NtCreateFile, no overwrite or reopen by path. Retain the directory
handle chain without delete sharing during depth-first traversal.
Fail closed if these guarantees are unavailable. Existing output, including
links and case aliases, must remain untouched. Never restore attributes,
links, permissions or alternate streams from the archive.

At load, open the ZIP relative to that verified parent handle and store
its parent's volume and file ID with the immutable bytes. If that cannot
be established allow browsing only. Source replacement, edits or deletion
do not change the confirmed bytes. A different destination parent blocks
extraction. Treat both slash styles as delimiters before validating
components. Build adjacency lists once, including implicit folders.
Compare sibling names using Windows ordinal ignore-case comparison.
Reject case-sensitive destination directories. Exclusive creation also
guards against short-name aliases at write time.

Limit output to local NTFS. Treat all archive contents as untrusted,
including local archives. Add a fresh Windows Zone.Identifier stream
with ZoneId 3 to each new file before writing payload bytes, using the
verified newly created file identity and preventing other access until
complete. Preserve the stricter ZoneId 4 if present on the source at load.
Do not copy source URLs or member-provided streams. Disable extraction
if source zone inspection fails or is ambiguous. Fail closed and clean
up the new file if marking fails. Explain this policy before confirmation.

Decode one file at a time and verify length and CRC before creating it.
Bound actual output by the same per-file and total limits. Write in
bounded chunks and check cancellation between files and chunks. Mark
incomplete files for deletion through their owned handle on failure or
stop. Report cleanup failures and the exact affected relative name.
Never recursively delete by path. Keep completed files and created
directories. Distinguish cancellation, partial failure, refusal before
creation and success with the destination and counts. Stop at the first
error. After closing the ZIP refresh the source view even without a watcher.

## Rollout and tests

Enable the button only in the Windows desktop once handle-based writes
pass tests. Continue to support browsing archives that exceed extraction
limits. Test validation, size boundaries, stale actions, malformed data,
CRC, short writes, disk errors, cancellation, progress saturation and
shutdown. On a private desktop verify stored and deflated members, empty
folders, nested Unicode names, exact bytes, unchanged source, collision
refusal, parent replacement and reparse points, stop and return to search.
Use disposable fixtures and verify outside sentinel files are unchanged.
Cover replacement during load, source edits after confirmation, marked
and unmarked ZIPs, unsupported streams, case sensitivity, short aliases,
large directory-only archives, queued Close and repeated or late Stop.
Run native, release, delayed and clean package tests. Document unsupported
destinations and partial output. Keep selected extraction, larger streaming
members and additional formats in the parity inventory.

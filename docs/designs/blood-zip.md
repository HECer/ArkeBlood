# Browsing ZIP files in the Blood desktop

## Scope and rollout

Offer Browse ZIP on regular .zip files in folders and recursive results.
Open a read-only archive view with the outer path, inner folder, item count,
folders first, natural ordering, uncompressed sizes and 100 rows per page.
Show implicit directories and explicit empty directories. Back restores
the previous inner folder and page. Up goes to the parent. At the root
both return to the original listing, retaining page, query and selection.
Close returns there directly. Viewing an entry in the existing text or hex
viewer returns to the same archive location on dismissal.
Up drops the current location and restores the parent's last page. Back
uses the same ancestor stack. Closing consumes any deferred folder change
once, removes vanished selections and clamps the original page to the last
available page. Keep the outer query even when the archive disappears.

This step covers stored and deflated members. Keep the existing raw-file
preview available. Persistent archive URLs, nesting, writes, extraction,
legacy filename codecs, passwords, split volumes, other formats and remote
archives remain in the parity inventory. No Rust runtime or external
extractor. Roll out in the Blood build after review and isolated tests.
Removing the feature requires no migration of settings or files.

## Data and safety

Add zip at the same Blood revision as the UI. Open a regular file without following a
final link, compare file identity and read a bounded snapshot on a worker.
Limit source size to 64 MiB, entries to 20,000, total declared uncompressed
size to 512 MiB and selected entry preview to 8 MiB. Check limits before
allocating and during inflation. Set all five zip.Options limits explicitly,
including 512 MiB per listed entry and 8 MiB per decode. Larger members
remain visible with an explanation when preview is unavailable. Limit the
tree to 40,000 nodes including implied folders, 128 components per path and
8 MiB of retained UTF-8 component names. Store parent indices instead of
duplicating full paths. Compare case-sensitive component names after
separator normalization. An explicit directory can confirm an implied one.
Parse once per open and keep compressed
entries in memory. Inflate only the selected entry and check size and CRC.
Keep decoded bytes only while previewing. Refresh explicitly replaces
the snapshot and returns to the archive root on success. A failed refresh
leaves the old snapshot marked stale. Folder changes defer listing refresh
until close. A folder change notice never silently replaces the snapshot.

Keep inner components and archive entry indices separate from filesystem
paths. Member names must never be opened, extracted, executed or used as
local paths. Treat both slash styles as separators. Reject absolute, UNC,
drive-qualified, parent, dot, empty interior or NUL components. Reject
duplicate normalized names, file/directory conflicts and special file
types. Handle unsupported, corrupt and over-limit archives with a visible
error and a way back to browsing. Disable all filesystem mutations inside
the viewer. Cancel invalidates pending replies immediately. Check generation
between phases and before publishing results. A single library call can
finish after dismissal.

Use one archive worker, one active operation and one replaceable pending
request. Keep the committed snapshot on the worker, keyed by session ID.
Return only the current page or rendered preview rows. Preview, paging and
hex toggles must always use member bytes, never the outer file reader.
Discard stale candidate snapshots and keep the committed one on canceled
refresh. Release it when the session closes. Compare identity at open to
the current path's lstat and recheck identity, length and modification
time after reading. Reject detectable concurrent changes. Explicit refresh
accepts a replacement already present at the start of the operation.

Reject the whole archive on unsafe paths, unsupported formats, encryption,
ambiguous structure or exceeded listing limits. This is stricter than the
Rust browser's omission of unsafe entries and duplicate counting. A failed
member decode or CRC check affects only the member. Keep siblings browsable.

## Tests

Exercise stored and deflated fixtures, Unicode, implicit and empty folders,
ordering, paging, back, up, close, search restoration and entry preview.
Test rejected paths, conflicting names, links, unsupported methods,
CRC failures, limits, stale replies, deletion and refresh after replacement.
Use disposable archives on the private Windows desktop for both release
and delayed runs. Verify original bytes remain unchanged and no members
are written to disk. Record limits and remaining parity gaps.
Include rapid cancellation, stale refreshes, changes while inside a member,
same-named local files, Unicode across page boundaries, excessive implicit
parents, 16,385 entries, more than 128 MiB declared, a 9 MiB member next to
a small one, mixed encrypted members and deletion from the last results page.

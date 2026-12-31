# Create a ZIP in the Blood desktop

## Behavior and rollout

Port the local selection action from Git `00edfa53`, especially
`crates/app/src/explorer/menu/archive.rs` and `crates/core/src/archive.rs`.
Start with Windows fixed local NTFS folders and standard stored ZIP
members. Include regular files, empty files, directories and nested
children. Keep default Rust compression heuristics, Deflate output,
editing existing archives, peer destinations, queued work, remote
sources, other formats and other platforms on the parity list.
Never request elevation, modify a source or launch an external archiver.

Offer **Create ZIP** only for a nonempty ordinary folder selection.
Filtered folder listings are eligible. Disable it for recursive or
indexed hits, archives, pending reads, competing writes or dialogs.
Capture the pane, revision, verified parent and exact selected names
and kinds in displayed order across pages. Require the entire selection
to be visible under the current filter. Reject hidden selections and
offer to clear the filter. Use one background job. Freeze other commands
while planning and confirming. Invalidate the plan on any change to the
captured pane, revision, folder or selection. Before writing, display the proposed
absolute output, source list, file and directory counts, byte total,
limits and that all descendants including hidden files are included.
Explain that this creates an unencrypted archive without compression,
ACLs, alternate streams or original timestamps. Cancel and Escape leave
no output. Give keyboard and accessible names to controls and progress.
While planning or writing, show member and byte progress and Stop.
Check cancellation between entries and enumeration calls, even when
all entries are empty. Keep UI events
responsive. Closing signals Stop and waits for cleanup. Refresh the
origin on success, clear any filter hiding the new archive and select
it. Preserve selection on
cancel or failure where possible. Report cause and a way to retry.

Use the whole name of a single directory or the last-extension stem
of one file, preserving a leading dot. For multiple siblings use their
parent name unless all stems match ignoring ASCII case, then use the
first stem. Fall back to the first stem at a drive root and to
`archive` for unusable stems. Try `trip.zip`, `trip (2).zip` through
`trip (9999).zip`. Stop with a name conflict if exhausted. Confirm
the exact proposed name. If it becomes occupied,
stop and offer to plan again without replacing anything.

## Safety and format

Use Blood for planning and ZIP output, with native Windows handles
for filesystem guarantees. Walk each component from the drive root
without following links, pin the parent identity and use relative
opens for reads and temporary output. Reject redirects, recall files,
devices, encrypted files, inaccessible entries, invalid components,
case collisions and named data streams other than Zone.Identifier.
Reject the whole job if any source fails. Record volume and file IDs,
sizes and change times during planning. Recheck each source after
confirmation and around reads. Use restrictive sharing and monitor
directory membership for changes. Reject detected replacement,
rename, deletion or a changed subtree. Changes that race the final
checks can still escape detection. Never let partial output become input.
Check named streams on each directory and file separately. Use fresh
enumeration handles for a final membership comparison before publication.
Treat a lost watch or overflow as a failed verification.

Write UTF-8 slash-separated relative paths, directories ending in a
slash, explicit sizes and IEEE CRC-32, matching local and central
headers and a valid end record. Enforce the Blood reader and extractor
limits before publishing. Use at most 20,000 members, 128 components,
8 MiB per file, 8 MiB aggregate UTF-8 member names and 64 MiB total
encoded ZIP including headers. Reject a name exceeding the ZIP 16-bit
field. Bound memory by buffering at most one file plus bounded metadata.
Stream with cancellation checks at most 64 KiB apart during file I/O.

Use exclusive creation of a temporary sibling outside selected
subtrees. Before writing file bytes set Zone.Identifier with
[ZoneTransfer] and ZoneId=3, or 4 if any source is in zone 4.
Reject malformed or unreadable markers. Recheck source markers before
publication and verify the output marker. Require exact byte counts on
separate reads and writes, including the final short chunk and EOF.
Flush then rename by handle without replacement only after validating
all entries and checking cancellation. The successful rename commits
the job. Stop after commit reports success. Delete only the held
temporary by handle before commit on any error or cancellation.
Report failed cleanup and the remaining temporary name. A crash may
leave a partial file. Never delete an old partial on retry.

## Acceptance

Port the Rust naming, empty folder, Unicode round trip, existing
partial and final-name race tests. Verify independent Python zipfile
reads and CRCs, Blood browse, preview and extraction. Test each bound
at and over the limit, invalid names, denied access, links, source
and parent swaps, nested additions, hidden children, alternate streams,
short reads and writes, flush, marking and rename failures, cleanup,
Stop and close during work. Assert original bytes and existing files
remain intact and no writes escape the verified parent. Use synthetic
fixtures and isolated release and delayed desktop sessions only.
Include a filter hiding the output, navigation and selection races,
all suffixes taken, Stop while planning, a directory stream, mixed
zones, malformed markers, marker survival after rename, premature EOF,
chunk cancellation and a late addition after enumeration reaches EOF.
Track unsupported cases and measured limits in the migration report.

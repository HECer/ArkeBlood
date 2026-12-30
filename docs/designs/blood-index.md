# Persistent local search for Blood

## Scope and rollout

Restore restartable global filename and path search from Rust `00edfa53`.
Use `crates/core/src/index_service.rs`, `index/persist.rs`, their tests
and `crates/app/src/bench_index.rs` as behavior references. Keep current
filter, recursive search and per-pane index reuse available independently.
First land user-selected Windows roots with restart, then deltas and
compaction, then drive-scale storage and search. Journal-backed indexing,
the optional privileged indexer, other platforms, content, pinyin and
additional ranking remain parity work. Do not install a service or change
machine policy in this rollout.

Apply the safety, storage, disclosure and cancellation rules from the
first release. Allow only explicit subfolders until drive-scale tests
pass. During the first stage use a full rebuild on changes, coalescing
bursts, until checkpointed deltas replace that repair path.

## Interaction and privacy

Add an Indexed locations view with Add current folder, Remove, Rebuild,
Pause, Resume and Clear. Show the absolute path and confirm before the
first scan. Describe local storage of names, paths, flags and optional
sizes, its location, and how to erase it. No default crawl or data upload.
Support up to 16 non-overlapping user-selected roots, including local
drives. Reject network paths, redirects, removable media, aliases and
links. Use fixed local NTFS identities and an explicit per-user root list.
Exclude the application's own caches and build intermediates. Show the
effective exclusions before scanning. Respect hidden and dot visibility
through the full relative path. Do not hydrate cloud files or index file
contents. Avoid logging filenames or queries. Use isolated synthetic
fixtures for tests and benchmarks.

Search all configured roots from a dedicated query field. Show status
for each root, progress, incomplete results, paused state, stale snapshots,
unavailable roots and retry. Preserve the existing query syntax, sort
and 5,000-result cap, deduplicate by root and relative name, and show
root-qualified results. Keep queries on workers with cancellation.
Select a result to open its containing folder in the requesting pane and
select the verified name. Back restores query and page. Opening must
recheck containment, root and entry identity, visibility and access.
Never authorize writes, previews or archive actions from a cache record.

Merge accessible matches across roots before applying the global limit.
Use Blood's folder-first natural order on relative paths, then ordinal
root path and relative bytes for ties. Keep a bounded best-results set
and report truncation only on a further distinct match. Reverse worker
completion order on two roots with over 5,000 matches and assert identical
pages. Verify list permission and traversal on every ancestor from the
root, even for directly accessible children. Suppress stale or unverified
entries before display. Invalidate visible rows immediately on observed
denial or root changes. Expire visible results after five seconds without
successful background revalidation, including while paused. Test access
revocation during query and pause.

## Storage and freshness

Use a separate versioned Blood cache under the user's local app data.
Leave legacy indexes untouched and rebuild from the filesystem. Use
private, user-owned storage with restrictive permissions. Reject links
and unsafe ownership, serialize writers per user, and keep a second
instance read-only. If safe storage is unavailable, show the error and
continue offering live search. Validate root IDs, settings, format version,
lengths, counts, checksums, relative components, parent links and offsets
before using any data. Treat truncated, incompatible and corrupt caches
as misses, including damage confined to the delta log. Publish only
complete, flushed generations through an atomic manifest switch. A
crash must leave the previous or new complete generation readable.

Use a service separate from the two pane workers. Keep bounded command,
watch and result queues. Tag each request by root generation, query,
pane ID and revision. A late reply cannot replace a newer query or
repopulate a removed root. Attach recursive watches before walking,
buffer changes during the scan and replay before publication. Coalesce
events by path, update metadata and subtree renames and deletions,
checkpoint deltas on idle and shutdown, and compact at 1/16 of base size
with the historical idle and duty-cycle rules. Overflow, lost attachment
or missed events invalidate freshness and trigger a full repair with
bounded retry. Cancellation never publishes partial scans. Independent
roots continue after failures. Pause stops scans and watchers, persists
the paused state and forces verification on resume.

Without a journal, load verified snapshots on startup, label them as
possibly stale and reconcile in the background. Suppress unavailable
or changed roots and revalidate access before disclosing cached matches.
Track denied subtrees explicitly. Remove immediately hides the root,
cancels work and purges its files. Clear removes all saved locations and
cached names after confirmation. Persist removal before acknowledging,
handle locked files visibly and retry pending cleanup. Never delete
user content. Do not silently restore removed data from fallback generations.

Publish a durable monotonic configuration revision and removal tombstones
outside snapshot generations. Every instance checks revision before serving
a query or accepting a result, and polls at least once per second while
displaying results. On mismatch or read failure, suppress cached rows,
cancel dependent work, release obsolete file handles and reload settings.
Test Clear during a second instance's query and a restart after a crash.
Readers cannot re-enable a removed location.
On writer exit a reader may acquire the exclusive lock, reread the
revision and resume only the committed configuration. History stores a
distinct global query and page, never cached result names. Back reruns
against the latest roots, rechecks access and clamps the restored page.

Use the existing absolute-parent matcher and live size predicates on
verified entries, including after offline size changes. Do not compare
a capped local scan's traversal subset with the global top 5,000. Use
an exhaustive reference scan under the same exclusions for that case.
Without journals, schedule a full reconciliation on startup, every 24
hours and immediately on resume. Mark overdue roots stale until verified.
Test a silently dropped event with an injected clock. Defer rebuilding
under memory or power pressure. For compaction use the historical floor
of 1,024 changes or base bytes divided by 16 and then by 256, whichever
is larger. Above twice this threshold waive the idle check. Wait at least
100 times the previous merge duration between merges.

Keep the existing per-pane limits of 200,000 rows and 32 MiB of name
and key bytes. The persistent store must use bounded chunks and
streaming or paged reads instead of retaining a full drive per pane.
Budget 128 MiB of index buffers across workers and 2 GiB of cache
per user including in-flight generations. If exhausted, keep the last
complete generation, explain the limit and offer narrower roots or live
search. Never present an incomplete index as complete.

## Acceptance

Port build, search, persistence, delta, merge, changes, cache, checkpoint,
gone and exclusion cases. Compare indexed and live results on identical
fixtures after restart, offline changes, nested renames, same-name
replacement, directory denial, hidden ancestors, watch loss and storms.
Inject invalid counts and paths, incompatible versions, interrupted
publication, full disks, root replacement, link races, cancellation,
concurrent windows, user removal during a rebuild and stale pane replies.
Check no writes outside owned cache paths and no resurfacing after clear.

Exercise setup, search, navigation, pause, recovery and removal on the
private Windows desktop in release and delayed builds. Run clean package
CI without Rust. Compare six interleaved release runs with the Git
baseline for cold build, saved load, first and refined query, update lag,
memory, disk use, startup and UI responsiveness. Use 100k and million-row
fixtures, report medians, tails, caps and skipped cases. Investigate
startup or query regressions over 20% and 10 ms or memory growth above
15% and 8 MiB before rollout.

Measure the maximum as the tail for six runs. Hold releases over these
thresholds pending a fix or explicit approval of the measured tradeoff.
Use Git baseline `00edfa53` for all comparisons, with an isolated harness
calling the same index APIs on matching roots, exclusions, query traces
and mutation sequences. Rust's default `--bench index` selects whole
volumes and is unsuitable for these fixtures. Use existing startup and
dispatch probes for window metrics and disclose unavailable comparisons.

# Arke desktop migration

Rust reference commit `00edfa5389300ec144a1b2aa86dfda242087c554` is the
last revision before the Blood package. Compare release builds against that
revision. Keep the final build and test workflow independent of Cargo and rustc.

| Area | Verified in Blood | Outstanding |
| --- | --- | --- |
| Names and listing | Wildcards, natural comparator, one-directory CLI, hidden and dot filters, visible-page sizes and UTC timestamps, per-pane name, extension, size and modified ordering, live directory updates | Windows locale keys, type, created, attributes and media sorts, multi-key ordering, grouping, saved folder views, protected attributes, link handling, drive eject and watcher recovery |
| Explorer UI | Windows native window, editable local paths, Back and Forward history, tabs, pinning, duplicate, reopen, split folder views, independent reads and live updates, cancellation, refresh, hidden toggle, paging, cursor and range selection | Interrupting active OS reads, full rendering, tab gestures, commands, accessibility and settings |
| File operations | Windows folder creation and single-item rename, background copy, same-volume Windows moves, move undo and redo, Windows Shell recycling and in-session restore, skip or keep both, item counts, completed-file bytes on Paste, per-chunk bytes and cancellation in split copies, focused list file shortcuts, Windows file and path export, checked Windows clipboard paste, cut and same-folder duplication | Real Explorer interoperability, virtual clipboard files, metadata parity, cross-volume moves, batch and non-Windows rename, permanent delete, direct bin browsing, fast recycling, cross-session restore, replace and merge, progress within ordinary Paste files, rates, totals and undo for other operations |
| Search | Filename and parent path filters, Pinyin spellings and initials, common Latin accents, quoted phrases, type groups, byte ranges, localized modified-time periods, ordered-letter fallback, recursive query, relative results, stable recursive sorting by name, location, size and date, Back, bounded in-memory folder index, incremental branch updates and persistent Windows search in confirmed NTFS subfolders and streamed local text queries | Drive roots, persistent deltas, ranking, Pinyin highlighting, full Unicode normalization, fuzzy path matching, document extraction, snippets, deferred content work and tag predicates |
| Content | Read-only paged UTF-8, UTF-16 and hex preview from folders and recursive results, stored and deflated ZIP browsing, member preview, stored ZIP creation and bounded whole-archive extraction to a new local NTFS sibling | Legacy encodings, text selection, preview pane, selected and streaming extraction, other destinations, compression, editing archives, other formats, nested and encrypted archives, thumbnails, image and video previews, notes and remote connections |
| Distribution | Windows x64 desktop and CLI, unsigned development ZIP, clean package CI without Rust on PATH | Localization, other supported platforms, signing, installers, updates, repository-wide Rust removal and release CI |
| Validation | Component comparisons and real directory and Windows UI Automation smoke tests | Port remaining tests, exercise desktop workflows, resolve failures and compare end-to-end performance |

The accent checks compare four shared queries in both release engines
and add four Blood controls. Mixed accent sensitivity across the last
path separator is a Blood extension. A composed accented term and its
decomposed form are still distinct. See the [accented search results](BENCHMARKS.md#windows-recursive-scans-with-accented-names).

The offline Pinyin generator verifies historical source hashes and
20,906 Han readings. `SearchPinyin` compares the Rust reference built
by `SearchBaseline` with Blood's release search host. Both returned
identical path sets and multiplicities for six queries in fresh scans
and reused indexes. Six additional Blood controls check exclusions,
wildcards, metadata and path terms. Negative text vetoes every spelling.
Blood retains its current sort order. The original score penalty,
highlight ranges and fuzzy ranking remain open.

The modified-time tests port the Sunday, leap day, date comparison and
range cases from the historical core query parser. Blood rejects signed
durations, impossible calendar dates and years outside 1970–9999.
The persistent worker reads the current timestamp from the same handle
as the identity check. The stored eight-word proof remains unchanged.

The [historical search comparison](BENCHMARKS.md#windows-recursive-search)
measures fresh scans and repeated queries against Rust. Blood returns
the expected paths for 34 non-ASCII queries missed by the historical
recursive matcher. [Regression checks](BENCHMARKS.md#unicode-path-and-filter-regression-checks)
cover path membership and Unicode filter separators. The release
comparison also checks 17 combinations of path, wildcard, file kind,
extension and size filters against Rust in fresh and reused searches,
plus branch updates in Blood. All 17 agree, including explicit
`folder: size:empty` on a directory containing a file.

For `file: docs\report size:>=3`, both recursive engines now find
`docs\report.txt` and `docs\report-old\inside.bin`. Blood checks
ordinary path terms against the relative parent once per sibling
group and still supports separate folder and filename matches.
The latter can match noncontiguous components, so these checks
do not establish full equivalence for all path syntax. Search ranking,
drive-scale indexing and UI search latency remain open.

The [workspace tests](../docs/designs/blood-workspace.md) now traverse
both panes with Tab and activate toolbar Back with Enter in release and
delayed builds. [Direct tab input](BENCHMARKS.md#direct-tab-input-with-20-tabs)
measures access to distinct listings. Screen reader checks, exact frame
latency and equivalent historical Rust tab timings remain open.

The Windows caption follows the active pane across tab changes, split
focus and history navigation. Recursive results name the searched folder
in the caption, tab and address row. A local filter keeps the folder title.
The desktop tests read the native caption by process and window handle.
Known-folder aliases, mapped drive labels, page titles and translated
search labels remain open.

The [language registry](language.blood) covers the 17 historical languages,
their native names, preference IDs, regional aliases and the original
plural and menu key rules. The first 62 messages have an editable
[catalog](messages.json) and a deterministic [converter](messages.py).
The desktop reads ARKE_LANG for navigation, tab actions, split panes,
sorting, some file commands and unpaged counts. Tab actions use separate rows
to allow longer translations. German and Traditional Chinese automation
checks use translated accessible names, open the tab menu and navigate
a folder with a literal Unicode name. The five date keywords use the
aliases in `crates/core/locales/core.yml` at `00edfa53`, with German
translations added for the English placeholders. The parser also
supports quoted multiword date arguments in the current UI language.
The Windows settings worker uses a separate LocalAppData profile.
The [profile suite](test_profile.py) checks cooperating writers,
same-revision edits, replacement, deletion, hard links and publication
faults. The [native tests](profile_tests.blood) cover parser limits,
unknown fields, preference precedence and defaults across tabs and panes.
The [settings driver](test_settings.ps1) launches on a private desktop
with a disposable profile. It exercises missing-root rejection, Cancel,
language preview, restart, concurrent drafts and reload. The application
compares identity and original bytes before replacing settings. An
uncooperative editor can still race the final rename. The remaining
translations, full keyboard and screen reader checks, language-specific
layout and text shaping, platform coverage and legacy preference migration
remain open.

The [selection tests](selection_tests.blood) cover the click and key
sequences from two Rust list parity cases through a blank click. Rectangle
and touch selection are still open. Recursive selections stay read-only.
The release window test crosses a page boundary with End and Up, then
checks the selected row bounds, returns from preview and clears selection.
The [100,000-file benchmark](BENCHMARKS.md#selection-in-a-100000-file-directory)
measures accessible row changes and peak memory. Screen reader checks remain open.

Folder paging now checks the originating pane and view revision and
retires row actions on every page commit. Native tests reject delayed
actions after a round trip, off-page split clicks, stale preview and ZIP
requests and cancelled replies. Release and delayed desktop runs select
items 1 and 101 together, then verify both pages after deselection.
This covers the existing toggle controls. Keyboard ranges remain open.

The Tabs menu lists up to 15 destinations per direction. A jump reads
the requested folder before moving visits between stacks. Native tests
cover the historical twelve-step cross-tab sequence, pinned navigation,
duplicate leaf names, discarded visits, cancellation and split isolation.
Release and delayed desktop runs exercise Escape and both directions with
a Unicode path. The Rust toolbar context menu, tooltip behavior and
navigation group placement are still outstanding.

Up selects the folder just left and opens its page in the parent listing.
The pinned origin stays in place. Selection uses the listed directory name
and kind, so a file at that name is ignored. A replacement directory with
the same name is indistinguishable. Native tests cover pinned navigation,
page two, cancellation and replacement by a file. Private Windows desktop
tests verify the selected Unicode folder after Backspace and toolbar Up
in both release and delayed builds.

Split views support checked copy and same-volume move between fixed local
NTFS folders. The worker reopens both parents and the selected object
relative to checked handles on each attempt. Conflicts can be skipped or
kept under a new name. Reparse points, hard-linked files, encrypted and
offline objects and case-sensitive directories are unsupported. File copies
preserve the download marker up to 16 KiB and reject other named file
streams. Directory metadata, timestamps and ACL parity remain open. A
stopped folder copy can leave completed children and partial directories.
An output close or discard failure ends the batch and increments the
failure count even after Stop. The status identifies the destination item.
The Checked suite uses a real NTFS byte-range lock to fail a second read.
It also builds a disposable package copy that sets Stop after the first
successful data write and optionally simulates a failed file discard.
Direct and nested cases check bytes, download markers, destination
selection, both pane refresh flags and the resulting status. This covers
cooperative cancellation. Power loss and physical disk exhaustion remain
untested.
The toolbar queue uses its earlier transfer implementation. Windows
clipboard paste uses the checked worker. The Clipboard suite drives a
disposable desktop build with simulated clipboard calls and substitute
keys for file export, path text, cut, paste, cancellation, move and undo.
The same build exercises real NTFS copies and moves from mixed parents,
rejects overlaps in both orders, checks a changed sequence, verifies the
two collision policies and retains the cut list on partial success.
Same-folder clipboard copies allocate numbered siblings, and same-folder
moves leave their sources untouched. The release fixture covers mixed
parents, aliases differing only in case, competing names, replacement
before execution, sharing protection during retries and Stop after a
collision. See [duplicate timings](BENCHMARKS.md#windows-same-folder-duplicate-collisions).
Native tests cover the actual shortcut mapping. The Checked suite tests
malformed blocks and ownership with fake handles, then attempts a native
Shell format round trip in a new noninteractive window station. Station
creation returned access denied locally, so the latter check skipped
before clipboard access. The [Windows CI run](https://github.com/HECer/ArkeBlood/actions/runs/53338131838)
at `09e01228` passed that native check. Direct Explorer integration
remains unverified.

The [global result reducer](index_results.blood) has native tests for
opposite worker completion orders, duplicate paths, invalid components
and the 5,000-result cap. The [maintenance policy](index_policy.blood)
ports the Rust size, idle and time thresholds. The [NTFS probe](index_probe.blood)
checks root and entry identity, directory listing access along the path,
visibility and current size. The private [profile fixture](test_profile.py)
revokes an ancestor's listing permission while its child stays readable,
denies sharing, replaces the root while retaining the child, replaces the
child at the same path and changes its size in place. The fixture runs
the [query checks](index_query.blood) against those mutations. Only a
match with current access and matching identity enters the reducer, and
size filters read current metadata. The probe rejects
paths deeper than 256 components below the chosen root. It does not
authorize opening a result or guarantee continued access after it returns.
The [result lifetime tests](index_window_tests.blood) use injected times,
revisions and replies to exercise denial, removal, retries, one-second
revision checks and five-second expiry from the oldest observation.
The [cache host](index_cache.blood) opens a separate local NTFS directory
named `ArkeBloodIndex-v1` under the profile base. Only enrollment may
create it. It requires the user as owner and a protected, user-only access
list. The fixture checks refusal of an existing inherited directory,
second-process read access and writer takeover after the lock is released.
The [configuration](index_config.blood) stores up to 16 live and retired
enrollments in total. Revision numbers identify new roots. Removal keeps
only the enrollment number pending cache cleanup. Revisions never roll
over. The [writer](index_config_io.blood) checks the expected bytes and
publishes a flushed file by handle-relative rename. A versioned header
includes the byte count and CRC32. The fixture checks that a second
process sees Clear, a replaced folder fails confirmation, and short
writes, flush errors and rename failures leave the prior file readable.
Tests also cover pause, resume, hard links and damaged headers and data.
This tests cooperating processes. Abrupt termination, orphan cleanup,
power loss and hostile same-user edits remain unverified.

The [NTFS walker](index_walk.blood) uses one 16 KiB enumeration buffer
per open level. It holds directory handles for the active branch and
checks the enumerated ID again before descent. Names, file IDs, sizes
and flags come from directory metadata. It skips reparse points, offline
and recall attributes, snapshot directories, the index cache, `.git`,
`.blood`, `node_modules` and `target`. The current test checks 512 files
and two folders, compares each with a fresh probe and exercises replacement
and cancellation. It also tests a directory symlink when permitted.
Enumeration or descent failure prevents reporting a complete walk.

The [snapshot writer](index_snapshot.blood) stores a manifest, ordered
pages up to 256 KiB and a final row count in one file. It checks access
and configuration before publication. The [reader](index_snapshot_read.blood)
checks each checksum, depth, component, length and identity before
returning a complete answer. The private fixture uses 6,512 files and
compares 512 ordered text results after process restart. It changes size,
replaces a file, corrupts pages, repairs a valid abandoned staging file,
refuses an unrelated staging file and exercises Clear with a locked
snapshot and retry. A separate disposable package injects failures.

The fixture attaches a recursive directory watch before staging a new
generation. It changes a nested file after enumeration and verifies the
pending event prevents publication. A normal scan publishes successfully.
The [worker](index_worker.blood) keeps watches open across queries and
repairs one folder at a time. It checks for changes every 100 ms while
idle, coalesces events for 250 ms, retries failures with delays from
500 ms to 30 seconds and schedules a daily full repair. It also repairs
on restart and resume. The [live fixture](index_service_fixture.blood)
checks automatic refresh, pause, a stale revision and resume. Injected
clock tests exercise missed events, bursts, overflow and deferral under
pressure. The worker currently uses a full walk for each repair.

Each of the 16 slots allows 60 MiB published and 60 MiB staged to leave
space under the 2 GiB budget. A full slot keeps its previous generation.
Truncated staging headers require inspection. A denied or replaced
matching entry currently invalidates its root query.

On Windows, open Search and choose **Indexed locations**. Add current
folder checks for overlap and excludes the cache and its ancestors.
Confirm the path to start indexing. Pause keeps snapshots searchable.
Resume triggers repair. Remove or Clear retires the selected locations
before attempting cleanup. Only the writer window can edit the list.

The [panel](index_panel.blood) requests fresh results after 500 ms.
It hides locations and rows when a worker stalls for one second.
[Show in folder](index_reveal.blood) rechecks configuration, identity
and access around a fresh listing. Back saves the query and page and
reruns the search. Indexed results offer no direct write actions.

The isolated desktop tests use synthetic folders. They exercise cancel,
cross-window Clear, paging through 101 matches, Show in folder, Back,
pause, access denial and recovery, resume and removal. Longer repairs
can interrupt display because scanning and queries share one worker.
Independent revision polling, sustained broad queries, per-root
progress, scale measurements and translation of these controls remain
open. [Release measurements](BENCHMARKS.md#saved-windows-folder-index)
cover 100,000 and one million files. Queries exceed the rollout thresholds
and drive roots remain disabled.
Run builds and tests via the isolated Windows runner in `test_background.ps1`.

The [ZIP encoder](pack.blood) covers sibling naming and calculates
stored member headers, sizes, offsets and directory records. The
[round-trip checks](test_extract.py) use Python zipfile and the Blood
extractor on the same Unicode fixture. The [desktop action](pack_view.blood)
shares the archive worker. It [plans and rechecks](pack_scan.blood)
entries, [writes](pack_writer.blood) in bounded chunks and
[publishes](pack_publish.blood) by handle after verification. The
[ZIP creation design](../docs/designs/blood-create-zip.md) describes
the safety checks. Each selected directory uses a recursive watch,
so a job accepts at most 128 top-level directories. A change in the
order of directory enumeration can abort publication even when all
the same names are still present. Rechecking cannot provide a
transactional snapshot of changing source trees.

The private Windows All run passed 139 native tests, 16 ZIP creation
fault and cleanup cases, 12 extraction faults and 11 desktop sessions.
Both release and delayed sessions cancel an initial plan, create and
browse a 101-file tree and reveal an archive after a filtered selection.
The host tests separately exercise directory and file streams, restricted
zone preservation, changed sources, an occupied final name and an existing
partial. Physical power loss, every possible file race, interactive screen
reader use and other platforms remain unverified.

## Baseline checks for cutover

The [historical inventory](RUST_TESTS.md) lists test declarations by source
module, with links for reviewed behavior. Run `./test_background.ps1 -Suite Inventory`
from this directory in a checkout containing the baseline commit. After
reviewing new links in `inventory.py`, use `InventoryUpdate` to regenerate
and check the report. These optional comparisons use Git history and Python.
They require no Rust compiler. A shallow checkout can still build the app.

The twelve application crates contain 6,015 test declarations. The tools
contain another 60 and vendored dependencies contain 821. Execution counts
vary with macros, platform gates and ignored tests. The inventory links
overlapping assertions in four language, two list, 16 tab, one search page, three sort, four wildcard
and five query tests.
The query links cover filename, extension, size, kind and type behavior.
Date and content assertions in those Rust tests still need ports.

| Baseline source at `00edfa53` | Remaining verification |
| --- | --- |
| `crates/app`, `crates/ui` | Compare commands, views, settings, saved workspaces, keyboard and accessibility behavior. Exercise the real application and its background workers. |
| `crates/core`, `crates/formats`, `crates/indexd` | Compare query results and ordering, persistent indexes, change recovery, file formats and optional index service behavior. |
| `crates/platform`, `crates/remote` | Check Windows and Linux integration, MTP and WPD devices, FTP, SFTP and WebDAV, including disconnects and credential handling. |
| `crates/notes`, `crates/video`, `crates/video-host` | Verify document and media workflows, including failure and process isolation. |
| `crates/lang`, eleven locale files under app, core and remote | Check all 17 registered languages, placeholders, plural forms, access keys and fallback. |
| `crates/channel`, `tools/xtask`, `installer/arke.iss`, release workflow | Rebuild Windows x64 and ARM64 portable applications and installers, symbols, licenses, checksums and signed release artifacts. |
| `packaging/linux`, `web/Dockerfile` | Test Debian, RPM and Arch packages and the WebAssembly build independently of Windows. |
| `third_party`, `web/patches`, build scripts and workflows | Account for behavior supplied by patched dependencies and remove Rust-specific application, build and release paths at cutover. |

## Windows release measurements, December 30

See [startup, memory and listing measurements](BENCHMARKS.md). Remaining
comparisons include input latency, scrolling, recursive and indexed search,
transfers and other operating systems.

## Whole ZIP extraction

The [reviewed design](../docs/designs/blood-extract.md) requires explicit
confirmation. The Blood worker owns traversal, validation, decompression,
cancellation and completion. The native adapter in `extract_win.c` provides
NTFS handle operations and Windows ordinal name checks. The integration
suite exercises actual streams, collisions, source removal, directory
replacement, symlink refusal when available, CRC failures, oversized files
and partial results. The native tests also check stale confirmation,
repeated Stop, queued navigation and late replies.

The Extract suite also runs twelve fault cases in a disposable build.
It writes real NTFS files, shortens a write, injects disk-full and other
write errors, interrupts download marking and sets Stop between chunks.
Each case checks both successful and failed cleanup. Two more cases
simulate close failure for a nested folder and the output root. The
fixtures check exact status, completed files, partial bytes, markers
where applicable, unchanged ZIP contents and whether later files were
skipped. Physical disk exhaustion, power loss and all Windows permission
combinations remain unverified.

## Parent path search, December 30

The ZIP commit `49390798` passed a fresh Windows build with Blood 0.0.26,
Clang 20.1.8, no Rust tools on PATH, 48 native tests, one listing test and
both private desktop suites. Path filtering at `d2d712fa` passed 49 native
tests and release UI automation. Reusing the last parent comparison passed
all 49 tests including the new root-only suffix assertion.

Six paired trials on the same Windows machine compared Blood release
builds before and after reusing the last parent match. Each process ran
20 searches over 4,096 files. One warmup preceded each mode. The driver
alternates binary order and checks all output paths in order, including
2,560 results per folder batch. Medians in milliseconds include startup.

| Batch | Before | After |
| --- | ---: | ---: |
| Folder, fresh scans | 199.26 | 206.97 |
| Folder, index | 40.15 | 28.53 |
| Folder, branch repair | 51.66 | 40.95 |
| Filename, fresh scans | 213.11 | 213.15 |
| Filename, index | 28.06 | 28.15 |
| Filename, branch repair | 39.55 | 39.35 |

The optimization affects only indexed path queries. Folder scan medians
rose 3.9% in this run. The PC was in use and timing varies. These numbers
do not measure Rust, UI latency or a cold disk. To reproduce, run the
background SearchBench suite at `d2d712fa`, save its release executable as
`blood/parent_before.exe`, then run the same suite at the optimized revision
with `ARKE_COMPARE_SEARCH=1`. Only use a trusted locally built baseline.

## Earlier checks

The incremental update tests compare repaired results with a full scan,
check that unaffected siblings survive, and cover removal, cancellation,
ambiguous event paths and queue saturation. The first release run observed
the update but timed out during shutdown. The watcher now uses nonblocking
publication and replaces a backlog with a full refresh. The next release
run passed with the original 15-second shutdown limit. The earlier timeout
has no confirmed root cause. The full rerun passed all 36 native tests,
the real-directory listing test and both release and delayed UI scenarios.

The folder index update passed 32 native tests, the real-directory listing
test and both release and delayed UI runs. Automation added a matching file
under a subdirectory, narrowed the query using the rebuilt index and observed
its removal without manual refresh. See the [search benchmark](README.md#recursive-search-in-blood)
for the measured cost of repeated searches.

The December 30 query update passed 29 native tests, one real-directory
listing test and both isolated UI runs with `item101 type:doc size:empty`.
The first release run found no startup controls. The driver now waits for
the application process to expose its automation tree before binding to
the window. The full rerun passed. The original timing issue has no
confirmed root cause.

Use disposable fixture trees for write operations. Measure startup, large folder
navigation, interactive latency, memory, search and file operations on identical
fixtures and hardware. Repeat after optimization and publish the measurements
with build versions, sample counts and failures. Filename timings alone cannot
establish desktop performance.

# Arke desktop migration

Rust reference commit `00edfa5389300ec144a1b2aa86dfda242087c554` is the
last revision before the Blood package. Compare release builds against that
revision. Keep the final build and test workflow independent of Cargo and rustc.

| Area | Verified in Blood | Outstanding |
| --- | --- | --- |
| Names and listing | Wildcards, natural comparator, one-directory CLI, hidden and dot filters, visible-page sizes and UTC timestamps, live directory updates | Windows locale keys, protected attributes, link handling, drive eject and watcher recovery |
| Explorer UI | Windows native window, folder navigation, background reads, cancellation, refresh, hidden toggle, paging and name-based multi-selection | Interrupting active OS reads, full rendering, tabs, panes, keyboard ranges, commands, accessibility and settings |
| File operations | Windows folder creation and single-item rename, background copy, same-volume Windows moves, move undo and redo, Windows Shell recycling and in-session restore, skip or keep both, item counts and cancellation between files | System clipboard, metadata parity, cross-volume moves, batch and non-Windows rename, permanent delete, direct bin browsing, fast recycling, cross-session restore, replace and merge, byte progress and undo for other operations |
| Search | Filename and parent path filters, quoted phrases, type groups, byte ranges, ordered-letter fallback, recursive query, relative results, Back, bounded in-memory folder index and incremental branch updates | Persistent drive index, per-entry deltas, ranking, pinyin, accent normalization, fuzzy path matching, date, content and tag predicates |
| Content | Read-only paged UTF-8, UTF-16 and hex preview from folders and recursive results, stored and deflated ZIP browsing and member preview | Legacy encodings, text selection, preview pane, archive extraction and writes, other formats, nested and encrypted archives, thumbnails, image and video previews, notes and remote connections |
| Distribution | Windows x64 desktop and CLI builds, clean package CI without Rust on PATH | Localization, other supported platforms, installers, updates, repository-wide Rust removal and release CI |
| Validation | Component comparisons and real directory and Windows UI Automation smoke tests | Port remaining tests, exercise desktop workflows, resolve failures and compare end-to-end performance |

Next, extend query support and add persistent indexing.
Run builds and tests via the isolated Windows runner in `test_background.ps1`.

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

# Arke desktop migration in Blood

The window title follows the active folder when switching tabs or panes.
Recursive searches show **Search results in** followed by the folder name.
The title omits the search text. Filtering just the current folder keeps
its regular title.

Use **Settings** or **Ctrl+,** to change the language, default visibility
of hidden and dot-prefixed items, and folder order. Reset changes the
draft. Save applies it and Cancel or Escape discards it. A pane's Show
hidden toggle lasts until the corresponding default changes. **Folders
first** puts folders last when descending. **Always first** keeps them
above files in both directions. **Mixed** sorts files and folders together.

On Windows, Blood saves preferences in `%LOCALAPPDATA%\ArkeBlood\settings.json`
on local NTFS. It leaves the original Rust profile alone. Other windows
check for changes every two seconds while idle. If settings change while
you edit, Reload settings replaces your draft with the saved preferences.
If the file is unreadable or has an unsupported version, repair or move
it aside before retrying. Saving is disabled while the error persists.

**ARKE_LANG** takes precedence over the saved language and the Windows UI
language. For example, `de-AT` uses German and `zh-Hant-CN` uses Traditional
Chinese. Translation coverage is partial. Navigation, tab and split
actions, sorting, some file commands, settings labels and unpaged counts use
the selected language. Other
controls and error messages still use English.

Edit `messages.json` and run `./test_background.ps1 -Suite MessagesUpdate`
to regenerate `messages.blood`. The catalog uses the original message IDs where applicable
from `crates/app/locales` at `00edfa53`. The default sort label reuses the
translation of `settings.font_default`. The converter runs offline with
Python's standard library. It checks every language and generates typed
functions for named arguments. The application uses the checked-in Blood
source directly.

The default entry opens a native desktop browser. Run `./explorer.exe` for the
home folder or pass an absolute directory path. Click a name to select it.
Double-click a folder or choose **Open** to enter it. Hold **Ctrl** to
toggle a row or **Shift** to select a range. The **Select** and **Deselect**
buttons also toggle individual rows.

With the list focused, use **Up**, **Down**, **Home**, **End**, **Page Up**
and **Page Down** to move. Hold **Shift** to extend a range, or use **Ctrl**
with the arrows, Home or End to move just the cursor. **Ctrl+Space** toggles
the cursor row. **Ctrl+A** selects eligible files and folders across pages.
Use **Space** to preview a file and again to return. **Enter** opens a
folder or previews a local file. Recursive results support read-only
selection and **Shift+Enter** to show the result in its folder. File
launching and editing are still pending.

Use **Ctrl+L** or **Alt+D** to edit the path, **Ctrl+F** to focus Search,
**F5** or **Ctrl+R** to refresh and **Alt+Up** to visit the parent.
**Backspace** also goes up when the path and search fields are closed.
**Alt+Left** and **Alt+Right** follow Back and Forward history.

The browser displays up to 100 entries per page. Two workers read and sort
folders outside the UI thread. Workers prepare size and UTC modification
labels for the current page. An entry that disappears during the lookup
shows as unavailable. A separate worker watches the current folder and groups
changes into refreshes. Refresh remains available if a filesystem cannot be
watched. Automatic refresh preserves the page unless that page disappears.

A newer request replaces any queued request.
Cancel keeps the current view and ignores late replies. It cannot interrupt an
OS call or a sort already in progress, so shutdown can still wait for a worker.
See [MIGRATION.md](MIGRATION.md) for the remaining work.

## Sort a folder or search

Choose **Name**, **Extension**, **Size** or **Date modified** above the
list. Choose the active column again to reverse it. Text starts in
ascending order. Size and date start with the largest or newest entry.
Folders count as zero bytes. Size and date sorts use metadata for the
whole listing and may take longer on large folders. Cancel keeps the
previous order. The focused row stays in view after sorting.

Recursive search offers **Location** in place of Extension. Choose the
same column a third time to restore the default order. Sorting applies
to the returned matches within the result limit. Each pane remembers
separate folder and recursive sort choices until the application exits.
Sorting reruns the committed query. Edits in the search box stay pending.

## Tabs and split panes

Press **Ctrl+T** or choose **Tabs → Go to folder**. Press **Enter** in
the empty field to open the current folder in a new tab. Enter an absolute
local path to switch to a matching pane or open a new tab. Use
**Shift+Enter** to open the path in a split. If two tabs show the same
folder, choose a numbered row to return to that particular tab and pane.
Recent folders are matched by path. Back and Forward follow tab switches
by default. Use the history control under **Tabs** to change the scope.
Choose **Tabs → Back history** or **Forward history** to jump directly
to one of the nearest 15 destinations. A pending tab switch appears first,
followed by visits in this pane. Escape closes the list. A failed jump
leaves both directions unchanged. Pinned tabs allow switches to other tabs
and keep their own folder locked.

**Ctrl+Enter** opens up to eight selected folders in listing order and
activates the first one. Files in a mixed selection are skipped. The other
tabs load when selected and do not add visits to Back history.

**Ctrl+Tab** and **Ctrl+Shift+Tab** cycle through tabs. **Ctrl+1** through
**Ctrl+8** select a tab by number and **Ctrl+9** selects the last tab.
Use **Ctrl+W** to close the active side of a split or a whole unsplit tab.
**Ctrl+Shift+T** reopens the most recently closed tab in this window.

Choose **Split** to show two folders. Use **Other pane** beside a folder
to open it across the divider. Select items in one pane, then press
**Alt+C** to copy or **Alt+M** to move. Check the source and destination
in the confirmation view and choose whether to skip conflicts or keep both.
This operation requires two different local NTFS folders. Stop keeps
completed files and any folders already created. Arke attempts to remove
the current incomplete file. If closing or removing output fails, the
batch ends and the status shows which destination to check. For a folder
copy this is the top-level destination folder. **Bytes written** counts
successful data writes, including the last partial file even if Stop
later discards it. It excludes alternate streams and folder metadata.

## Browse ZIP

Choose **Browse ZIP** on a local ZIP file or recursive result. The browser
keeps a read-only snapshot. **Back** and **Up** restore the parent page.
At the root they return to the outer listing. **Close ZIP** returns there
directly. **Refresh ZIP** opens the current file at the same path. If that
fails, the old snapshot remains available. A folder change can trigger a
notice even if another file changed.

**Backspace** or **Alt+Up** goes up one level. **F5** or **Ctrl+R**
reloads the ZIP listing from disk. **Escape** closes the current preview,
dismisses an extraction prompt, cancels a pending read or closes the ZIP
listing. Use **Stop** to interrupt an extraction in progress.

Choose **View** beside a stored or deflated member for paged text or hex.
The worker checks the size and CRC when decoding. It does not extract
members to disk. A failed preview leaves the other entries available.

The browser accepts up to 64 MiB of ZIP data, 20,000 members and 512 MiB
of declared uncompressed data. The tree allows 40,000 nodes including
the root, 128 path components and 8 MiB of component names. Preview is
limited to 8 MiB per file. Unsafe paths, conflicting names, special files,
encryption and unsupported formats cause the entire archive to be rejected.
Editing, nested ZIPs and other archive formats are pending.

### Extract all

On local fixed NTFS drives, choose **Extract all** from any ZIP folder.
Confirm the full destination, file count and byte count with **Extract
snapshot**. This uses the entire displayed archive, even if its file
has since changed or disappeared. Refresh first to use the current file.
For example, extracting `book.zip` creates a new sibling folder named
`book.zip.extracted`. An existing folder or file there blocks extraction.

The worker checks names and size limits before creating the destination.
Every member must fit the 8 MiB limit. It verifies each file's size and
CRC before writing. **Stop** keeps completed files and created folders.
An error stops the operation and reports the affected file or folder.
The result distinguishes a full disk from a short write. If deleting
an incomplete file fails, the result calls that out explicitly. Check
that file before using the output. The count includes completed files only.

Files receive a fresh Windows download warning (Internet zone 3 or the
source's stricter restricted zone 4). Member streams and URLs are never
copied. Unsupported source locations, case-sensitive directories, links
in the parent path and ambiguous download metadata can leave the viewer
in browse-only mode. This version cannot extract selected members, merge
directories or write to another destination.

## Create a ZIP

Select local files or folders in a Windows folder and choose **Create ZIP**.
Check the proposed path and list of selected items. **Create archive**
includes hidden descendants of selected folders. **Cancel ZIP** leaves
the folder untouched. **Stop ZIP** requests cancellation. A successful
rename finishes the operation even if Stop arrives just afterward.

The ZIP is unencrypted and stores the original bytes without compression.
It preserves member names and empty directories. It omits original dates,
permissions and streams. A Windows trust marker on the ZIP uses zone 3,
or zone 4 if a source is restricted. Unreadable or ambiguous inputs,
links, additional data streams and detected changes stop the job.

The destination is a new sibling on fixed local NTFS. For example, a
selection of `trip.jpg` and `trip.raw` produces `trip.zip`, or
`trip (2).zip` if that name is taken. A conflict after confirmation
leaves the existing file alone. Start again for a new name. Cleanup
failure reports the temporary filename. A crash can also leave a
`.zip.partial` file. Review any partial file before deleting it.

The limits are 128 selected folders, 20,000 members, 128 path components,
8 MiB per file, 8 MiB combined UTF-8 paths, and 64 MiB total ZIP size.
Creating the archive clears any listing filter to select the result.
For a dot-prefixed result, this can enable hidden files in that pane.

## File preview

Choose **Preview** beside a file in a folder or search result. **Close
preview** returns to the listing and preserves the page and selection.
Choose **Show hex** for hexadecimal bytes with an ASCII column. **Auto
detect** returns to encoding detection. UTF-8 and UTF-16 in either byte
order are supported. BOM-less UTF-16 detection uses the distribution of
zero bytes. Malformed text and files containing NULs can fall back to hex.

**Previous page** and **Next page** move in 4 KiB steps. A worker reads
the requested page with up to three adjacent bytes on each side and samples
the first 4 KiB for encoding detection. A character or CRLF crossing a page
boundary belongs to its starting page, even if malformed text elsewhere on
the page causes an automatic fallback to hex. **Show hex** always uses exact
4 KiB boundaries. **Escape** closes the preview. Each read
closes the file. Paging or reloading opens the current file at the path,
including any replacement. A page beyond the new end returns to the start.
If the watched folder changes, **Reload**, **F5** or **Ctrl+R** rereads the page and clears the
notice. Closing the preview allows the pending folder refresh to run.
The view is read-only. Legacy code pages, formatted documents, highlighting,
images and video are still pending.

## Search

Choose **Search**, enter a query, then choose **Filter** for this folder or
**Search subfolders** for a recursive scan. Combine terms with spaces.

To find a phrase inside a text file, try `content:"due date" ext:txt`.
Use **Filter** or **Search subfolders** on a local Windows NTFS drive.
Only the last content term applies. A blank value gives no results.
The phrase must occur on one line. Case is ignored and accents matter.
The app reads UTF-8 and BOM-marked UTF-16 again on every search, even
when names were previously indexed. It skips links, offline files,
files open for writing and unsupported binary formats. Close writers
and choose **Refresh** to retry. Large files can take time because
the whole file is validated. Saved locations only search metadata.

To search by name, combine the following conditions.
For example, `^report ext:pdf;txt !draft` finds PDF and text files starting
with report and excludes draft names. Also supported are `folder:`, `file:`,
wildcards, a trailing `$` for suffixes and a leading apostrophe for a literal
substring. Folder filtering tries letters in order if no literal matches exist.

For Chinese filenames, type `baogao` or `bg` to find both `报告` and `報告`.
Try `yinhang` for `银行`. Type `v` for ü. Results retain the original names.
This works offline in folders, recursive searches and indexed locations.
An entry can match up to eight spellings but appears only once. Plain
words must match one spelling together, and negative words exclude any
matching spelling. Wildcards and extensions use the actual filename.
Use original directory names in the parent portion of a path query.

Plain Latin words also match common accented forms. For example,
`resume` finds `résumé.pdf`, while `résumé` requires the accents.
This applies separately to each word, including negative words.
Wildcards and extension filters keep their literal accent distinctions.
Combining marks on Latin letters can be ignored by a plain search.
Searching for a specific composed accent still requires that spelling.

The lookup is compiled into the application. After reviewing changes
to the pinned inputs in `blood/data`, use the private `PinyinUpdate`
suite to regenerate the table. The All suite checks it without writing.

Use `docs\report ext:pdf` to find PDF names containing "report" anywhere
under a folder whose full path contains "docs". The last slash or backslash
separates the folder and name terms. A trailing slash filters by folder
alone. Both fresh scans and cached searches use the full containing path.
**Search subfolders** also checks for the entire plain path term within
the relative parent. For example, `docs\report ext:pdf` can find
`docs\report-old\summary.pdf` as well as `docs\report.pdf`.
Standalone filename patterns and kind filters can appear on either side
of a path. For example, `r*.txt docs/report` and `docs/report r*.txt`
give the same results. The last `file:` or `folder:` wins.

Use double quotes to match a phrase such as `"annual report"`. Combine
`type:document,image` with `size:1.5mb..10mb` for documents or images in
that inclusive byte range. Repeated type or extension terms add alternatives.
`!ext:pdf` and `!type:folder` exclude matching entries. Type groups are
folder, document, image, audio, video, archive, code and app. They use file
extensions, including camera RAW formats and disk images.

Size filters apply to files by default. With an explicit `folder:`, the
listing treats directories as zero bytes, even if they contain files.
Use `=`, `<`, `<=`, `>` or `>=`, or a named
range from empty, tiny, small, medium, large, huge and gigantic. Units run
from bytes to TB in powers of 1024. The worker checks size after matching
the name and type and reports any missing sizes. Decimal values truncate to
whole bytes using integer arithmetic, which can differ from Rust's floating
point conversion for very large numbers.

Use `dm:` or `datemodified:` to filter files and directories by modification
time. For example, `ext:txt dm:2026-01..2026-03` covers the first three
months of 2026. `dm:>2024` starts in January 2025. Combine dates with
size, type and name filters. The last valid date filter wins.

Enter a year from 1970 through 9999, a month or a day. Dash, dot and slash
separators work. English shortcuts include `today`, `yesterday`, `thisweek`
(Monday start), `thismonth` and `thisyear`. Shortcuts in the current UI
language also work. For example, try `dm:heute` or `dm:"diese Woche"`
in German and `dm:這週` in Traditional Chinese.
A duration like `dm:7d`, `dm:24h`
or `dm:2w` includes everything from that moment onwards, including future
timestamps. Resubmit to refresh the clock. Calendar periods use the current
local UTC offset even across daylight saving changes. The details column
continues to show UTC. Unknown timestamps, including Unix zero, never match.

Recursive results show relative paths. Choose a folder to enter it or a file
to visit its containing folder. **Back** restores the query and page. Recursive
results are read-only. The scan stops after detecting more than 5,000 matches
and reports skipped directories. Recursive searches watch the subtree for
changes. Once the watcher is attached, a complete scan can serve later
queries from memory. **Indexed results** indicates reuse. **Index updated**
means the worker reread the root and rescanned only the affected top-level
branches. A rename can affect both the source and destination branches.
Manual Refresh, watcher overflow, ambiguous paths, overlapping batches,
more than 32 affected branches or a failed repair trigger a full scan.
Size filters recheck file metadata.
Use Refresh if the filesystem misses a notification.

The index covers the active folder and its visible descendants. It holds
up to 200,000 entries and 32 MiB of UTF-8 paths and lowercase keys, plus
container overhead. Larger, capped or incomplete scans still return results
without retaining a partial index. Leaving recursive search drops the index.

### Search saved locations on Windows

Open the folder you want to search. Choose **Search**, **Indexed
locations**, then **Add current folder**. Check the path and exclusions
before choosing **Confirm indexing**. Only add folders whose names
and metadata you are comfortable storing on this computer.

Blood saves names, paths, flags and sizes under
`%LOCALAPPDATA%\ArkeBloodIndex-v1`. The index does not store file
contents. Choose up to 16 non-overlapping folders on fixed local NTFS
drives. Drive roots, links, network folders, the cache and its ancestors
are unavailable. Scans skip build and system folders and files marked
for cloud recall. The snapshot limit is 60 MiB per location.

Enter a query and choose **Search index**. The first 5,000 verified
matches across locations appear in pages of 100. **Show in folder**
opens the containing folder and selects the item. **Back** runs the
query again. If a location cannot be verified, results may be incomplete.
Use **Search subfolders** for a live scan of the current folder.

**Pause indexing** keeps saved results searchable while stopping scans
and watches. **Resume indexing** checks the folders again. Only one
window can manage locations at a time. **Remove** forgets one location.
**Clear index** forgets all locations. Confirm removal to delete saved
metadata and leave source files untouched. If cleanup is pending, close
other readers and choose **Retry or rebuild**.

## Create and rename

With focus in the local file list and search closed, press **Ctrl+Shift+N**
for a new folder or **F2** to rename one selected item. **Delete** and
**Ctrl+D** open the Windows Recycle Bin confirmation. **Shift+Delete**
has no action. **Ctrl+Z** undoes a move and **Ctrl+Y** or **Ctrl+Shift+Z**
redoes one. These history keys apply only to moves in this session.

Choose **New folder** or select one item and choose **Rename**. The editor
checks Windows naming rules and the 255 UTF-16 unit limit. Save runs on a
worker. If the destination already exists, the editor stays open so you can
change the name. Rename uses the Windows API with replacement disabled.
Non-Windows rename and undo for name edits are pending.

## Copy files and folders

With focus in a Windows folder list, **Ctrl+C** or **Ctrl+Insert** puts
the selection on the Windows clipboard for copying. **Ctrl+X** requests
a move. The originals stay in place until the receiving app moves them.
**Ctrl+Shift+C** copies the paths as text, one per line. Wait for the
Windows clipboard count before pasting. If another app copies something
during publication, check the status and try again. A failure after Windows
clears the clipboard can lose its old contents.

Close search and finish loading first. Select up to 4,096 items and 4 MiB
of UTF-16 paths. Drive letters can refer to mapped drives. Explicit UNC
and device paths are unsupported. Recipients resolve names at paste time,
so a renamed or replaced file may be missing or different.

To paste into Blood, open a local NTFS folder and press **Ctrl+V**
or **Shift+Insert** in its file list. Wait for the folder to finish loading.
Review the source paths and destination, especially for a move. **Cancel**
or **Escape** leaves the files in place. Choose **Skip conflicts** to keep
the first file at each name or **Keep both** to give later copies numbered
names. Stop keeps completed output. After a partial move, select the
remaining items again. A complete move clears the cut list only if the
clipboard still contains that request.

When you copy into the source folder, Blood creates a sibling such as
`notes - Copy.txt` or `notes - Copy (2).txt` even with **Skip conflicts**.
It shortens long stems to keep the extension and stops after 10,000 names.
When moving, items already in the destination stay in place. If everything
is already there, Blood shows a notice and makes no changes. The clipboard
stays intact when any items are skipped.

Windows paste accepts Unicode file lists from local NTFS folders. It
rejects links, repeated identities, overlapping source trees and moves
across volumes. Plain text, virtual items and
network paths cannot be pasted as files. The toolbar's **Copy**, **Cut**
and **Paste** continue to use an independent list in the current window.

Select individual names or use **Select all** across pages. **Copy** remembers
the selected source paths inside the application. Navigate to another folder
and choose **Paste** to skip existing destinations or **Paste keeping both** to
allocate new names. Pasting beside the source creates a numbered copy when
necessary. Folder copies always start a new tree and never merge into one.

The worker reports totals for top-level items. **Bytes in completed files**
updates when each file finishes, including files inside folders. A single
large file can take time before the counter changes. **Stop copy** takes effect
between files. An active file can finish, and a stopped or failed tree can
leave a partial copy. The last failing path is shown. Links and special files
are unsupported, and the copy does not promise Windows metadata or alternate
stream parity. Copy undo is pending.

## Move files and folders on Windows

Select entries, choose **Cut**, navigate to another folder on the same volume
and choose **Move here**. Existing targets are skipped. **Move keeping both**
tries numbered names instead. Skipped and failed names remain in the app's cut
list for retry. **Stop move** takes effect between top-level entries.

**Undo move** and **Redo move** replay successful paths, including any numbered
names, during the current session. A conflicting target or changed source
identity leaves that entry pending. Identity is checked before the native move.
This check and the move are separate operations, so avoid concurrent external
renames. Each move disables replacement. Cross-volume moves, links, history
across restarts and virtual clipboard items are still pending.

## Windows Recycle Bin

Select files or folders, choose **Recycle**, review the folder and names,
then choose **Send to Recycle Bin**. Cancel leaves the selection in place.
Blood checks the identity of each item before showing the confirmation and
again before calling Windows. The check and the Shell operation are separate,
so avoid concurrent changes during the operation.

**Restore recycled** restores the latest batch from this session. A name
already present is skipped and remains available to retry. The Shell can
choose a new name if a collision occurs after the check. Successful restores
leave the batch. The browser does not persist these receipts across restarts.
Use the Windows Recycle Bin for earlier sessions or missing receipts.

The Blood worker uses a C adapter for the Windows Shell COM interfaces.
The adapter requests recycling and rejects delete callbacks without the
recycle flag. There is no permanent-delete command. Bin availability, capacity
and retention depend on Windows settings. The Rust fast path that writes
bin metadata directly has not been ported.

## Filename utilities
Run `arke.exe --list DIRECTORY [PATTERN]` to list one folder with directories first.
This mode marks directory names with a trailing slash, skips OS-hidden entries,
and uses simple Unicode lowercase keys for natural ordering. Dot names are
visible by default. Windows protected-system flags and locale keys still need
platform support. Only UTF-8 filenames are returned by Blood Fs.list.

Without `--list`, the CLI reads UTF-8 lines from stdin. The first line is a pattern and the
remaining lines are names. It prints matches in input order unless given
`--sort`, which uses natural order on the supplied strings as-is. The Rust
application normally folds names before calling this comparator. Windows
locale-specific sort keys are outside this package.

## Reproduce on Windows x64

Run from this directory in a Visual Studio x64 developer shell with Blood
0.0.26, Clang 20.1.8, the Windows SDK, and Python 3.12 on PATH.
Use PowerShell 7.4+ with permission to create private Windows desktops.
The runner starts the build and tests on a private desktop and fails if
isolation is unavailable. It limits Blood to two jobs. The default suite
checks the frozen package, runs native, listing, startup and extraction
tests, and exercises both release and delayed UI builds. Fetch dependencies
before the first run. See [desktop benchmarks](BENCHMARKS.md) for paired
release results and instructions for rebuilding the historical reference.

The private UI driver sets `BLOOD_UI_FORCE_WARP=1` for software rendering
and captures application diagnostics on failure. This avoids dependence
on the active graphics driver during tests. The release application uses
its normal renderer when launched outside that driver. These UI runs
cannot establish hardware rendering performance or compatibility.

```powershell
blood pkg fetch
./test_background.ps1
# Verify the committed Blood package in a fresh directory without Rust on PATH.
./test_background.ps1 -Suite Clean
# Blood search engine with fresh scans and with index reuse.
./test_background.ps1 -Suite SearchBench
# Exercise exclusive creation, download marking and snapshot replacement
./test_background.ps1 -Suite Extract
# Verify the startup harness without a Rust installation
./test_background.ps1 -Suite StartupSmoke
# Separate checks using disposable files in the real Windows Recycle Bin.
./test_background.ps1 -Suite Bin
# Optional component comparisons use Rust 1.100.0 and full Git history.
./test_background.ps1 -Suite Comparison
```

The Python driver checks byte-for-byte output for 140,400 pattern/name
pairs. It compiles the three standalone comparator functions directly from
the Rust source and checks the order of 19,611 shuffled names, including
long numbers and multibyte characters. Changes to the Rust function layout
may require updating the extraction in `verify_sort`.

For each timing, both executables filter the same 300,000 names. The driver
checks an untimed warmup, alternates execution order over ten trials, and
verifies every output. It reports median wall time in milliseconds, including
process launch, pipes, parsing, matching and output. Sorting is disabled for
timings. No filesystem, UI or indexer performance is measured.

## Windows development ZIP

Run `./blood/test_background.ps1 -Suite Portable` from the repository root
with the verified Windows x64 Blood 0.0.26 SDK on PATH. It builds committed
HEAD with fresh caches and Rust tools removed from PATH. The script tests
the extracted CLI and desktop on a private Windows desktop before saving
the unsigned archive and SHA-256 file in a versioned folder under `dist/`.
Use `Get-FileHash` to compare the ZIP with its checksum. Repeated packaging
of identical inputs produces the same ZIP. Independent compiles can differ.
Inspect any reported conflict in dist and preserve existing files.

Clean CI runs the full suite and checks the same package without publishing
it. The development ZIP is for internal testing. Read PORTABLE.txt for
profile behavior and limitations.

## Windows x64 sample results

### Recursive search in Blood

On December 30, 2026, `SearchBench` ran 20 distinct filename queries over
4,096 empty files in 32 nested folders. Each query matched one file per
folder. The Python driver checked all 640 relative paths in order for each
process. After an untimed warmup per mode it alternated order for six trials.

| Release workload | Median per batch | Six trials in ms |
| --- | ---: | --- |
| 20 fresh scans, indexing off | 259.29 ms | 218.60, 250.49, 294.14, 268.09, 341.78, 242.29 |
| One index build and 19 reuses | 38.31 ms | 32.02, 36.67, 37.82, 44.17, 43.68, 38.80 |

This 6.8× speedup applies to repeated Blood searches on an unchanged
fixture. Timing includes process startup and output. It excludes fixture
creation, the UI, watcher setup, updates and metadata rendering. The machine
was in use. Paired recursive-search measurements remain outstanding.

The incremental update benchmark adds a third mode. Before each query after
the first, it marks one of the 32 top-level folders as changed and rereads
its 128 files. The fixture stays unchanged to keep all 640 expected paths
identical across modes. Six trials rotate through all six execution orders
after a warmup. This measures the cost of processing a change once received.

| Release workload | Median per batch | Six trials in ms |
| --- | ---: | --- |
| 20 fresh scans | 193.58 ms | 191.01, 188.25, 194.75, 232.54, 207.67, 192.40 |
| One build and 19 reuses | 30.47 ms | 28.13, 25.88, 57.38, 34.95, 32.82, 27.02 |
| One build and 19 branch updates | 36.83 ms | 33.65, 36.82, 37.72, 36.83, 40.37, 34.65 |

The branch update batch took about 19% of the fresh scan time. Each update
still examines the in-memory rows. A change under a large top-level folder
can require walking most of the tree.

### Wildcard component

With the versions above, the initial six Blood tests passed on the VM and native
backend. All four original Rust wildcard tests passed. Both differential
checks passed. One local run after compilation gave these medians.

| Pattern | Rust (ms) | Blood (ms) |
| --- | ---: | ---: |
| `*.png` | 86.44 | 83.01 |
| `report_??????_??.txt` | 64.38 | 72.48 |
| `*port*報*missing` | 79.16 | 86.75 |

A later run with the desktop watch dependency present produced Rust/Blood
medians of 157.61/213.27, 94.27/146.30 and 106.71/132.55 ms respectively.
All outputs still matched. Both programs varied considerably between runs.
The comparison includes process and pipe costs and does not isolate a cause. This sample cannot
establish which language would run the complete explorer faster.

On December 30, 2026, the isolated runner passed 26 native tests, the real
directory check and both release and delayed UI scenarios. The four Rust
wildcard tests and both differential checks passed. In the table's order,
Rust/Blood medians were 235.32/289.77, 106.10/174.59 and 162.69/226.43 ms.
This machine was in use and the comparison overlapped the delayed UI test.
Treat these timings as a diagnostic sample only.

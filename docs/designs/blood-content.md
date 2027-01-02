# Streamed text search

Extend Filter and Search subfolders on Windows with the historical
content: syntax (Git 00edfa53 core index_query and content). Scope this
step to ordinary text files on local fixed NTFS volumes. Keep Office,
PDF and archive extraction, other filesystems, snippets, ranked and
deferred work and the content toggle in the remaining migration.
Do not persist file text, send it elsewhere, or add content to the
saved index. Saved-location search should tell users to use Filter or
Search subfolders for content. No schema change. Revert via Git.

An unquoted content: prefix is case insensitive. The last occurrence
wins. Strip all double quotes and trim the value as in Rust. An empty or
whitespace-only final value gives no hits even alongside name terms
or a preceding nonempty clause. This avoids broadening a search.
Saved locations reject any content clause, including a blank one.
Keep a quoted whole token literal. Preserve query punctuation and spaces
inside trimmed phrases. A nonempty predicate requires a file and an exact
case-insensitive substring on one line. Keep accent distinctions.
Do not fuzzy match file contents. Apply all ordinary filename, path,
type, size, date, hidden and traversal rules first. File and path
wildcards never apply to file contents. Keep walking nonmatching
parents. Apply the result cap after testing text, once per entry.
Keep Filter uncapped. Retain read-only recursive results and reveal.
Use Blood scalar lowercase without normalization or context. Composed
and decomposed accents differ, as do ß and ss and final and ordinary
sigma. Test dotted I and sigma against the same scalar mapping at
block boundaries. Keep query text only in volatile UI and history.
Use distinct file and query sentinels in privacy tests.

Only submitted queries on the existing background worker can start
reads. Always rescan for content, bypassing the volatile name cache
for both reads and writes. No
reads for ordinary queries. Open each candidate relative to checked
directory handles. Refuse device and remote paths, alternate streams,
nonregular files, links and reparse components, case-sensitive parents,
cloud placeholders and unavailable data. Use no-recall and open-link
flags, inspect attributes before reading, verify final path, read only
from the checked handle with bounded buffers, verify stability and
close on every exit. Never use a path-only fallback. Exclude known
binary formats including documents requiring extraction. Permit SVG,
source files, logs and unknown text extensions. Do not write, alter
permissions or invoke the shell. Skip inaccessible, changed or invalid
files and show a count and refresh guidance. Metadata-only saved
search must not silently return broader results for a content query.
Reject at the panel, worker and snapshot API. Keep a separate skipped
content count. Retain keyboard focus, expose Stop, Refresh and failure
guidance through accessible controls. Verify keyboard and automation
recovery and record any screen reader gaps.

Use a dedicated traversal with checked no-recall directory handles
from the volume root down. Hold ancestors against rename while in use.
Enumerate with the handle-based index cursor, skip unsafe entries and
use only checked-handle metadata. Never fall back to SDK listing,
lstat or path-based metadata. Check file ID against enumeration.
Exclude writers and deletion while reading. Limit reads to the
opening length and recheck length, change and write times on exit.
Reject early EOF or instability, including growth. Exercise append
and same-length overwrite attempts.

Stream UTF-8 with optional BOM or BOM-marked UTF-16 LE/BE. Sniff the
first 8 KiB for binary NULs in non-UTF-16 input. Use 64 KiB reads and
carry incomplete scalars and enough preceding text for split matches.
Never join lines across LF or CR. Bound memory by query and block
length even on long lines. Validate through EOF even after a hit.
Discard malformed tails in the same or any later block by skipping
the entire file. Accept the extra I/O to keep block boundaries from
changing results. Handle
short reads and EOF without loops. Check generation between blocks and
entries and before publishing results. Stop and superseding requests
must not publish stale matches. A single OS read may block.

Use synthetic private desktop fixtures only. Port parser and text
regressions for blank, quoted and duplicate clauses, hidden entries,
unreadable paths, links, cancellation, overlap, case, combining marks,
long lines, malformed tails, binary files and scalar splits in each
encoding. Check fresh, reused and refreshed searches, cap and preview
navigation, saved-location recovery and UI cancellation. Compare
supported cases with the historical release service where possible.
Test a parent replaced by a link, concurrent writes, placeholder
rejection without recall and absence of file text in logs and indexes.
Cover content:secret content:"" in both folder modes and saved search.
Run full local and clean CI suites and record limits.

# Pinyin filename search

Port the filename spellings from Git 00edfa53 core pinyin and recursive
search to the existing folder filter, recursive scans, reused name index
and saved locations. Keep the current sort and exact/fallback policies.
Scoring, highlights, accented Latin normalization and transliteration
of parent paths remain separate work. The UI displays only original
names. Keep all access, kind, extension, wildcard, size, date, traversal,
cancellation and result cap checks. No change to snapshot or profile
formats. Revert via Git.

Match each actual lowercased leaf first. If positive text clauses fail
on the name, try the same text clauses against one complete spelling,
including plain, quoted, anchored, suffix and exact forms. Retain all
non-Han characters. Negative text excludes matches against the leaf or
any spelling. Wildcards and extensions always use the real leaf. A
plain leaf after a path separator can match pinyin, without changing
inherited parent hits or directory constraints. Avoid mixing matches
from incompatible readings. Constrain the separate recursive leaf_term
and positive name clauses to the same spelling unless parent_hit already
satisfies the plain path. The saved-file prefilter must allow every such
match, including names with multiple readings. Emit one result per entry.

Use the historical CLDR and additional readings from the two
crates/core/data/pinyin*.txt files at 00edfa53. Retain attribution in
the bundled third-party notices. Generate a checked-in, deterministic
lookup in Blood offline. Preserve inputs in blood/data, update the root
notices to explain the copied data, and verify
regeneration and malformed data in CI. No Rust build, runtime files,
network, transliteration service, cache of private names or lookup on
startup. Keep ASCII names on the existing fast path. For U+4E00 to
U+9FFF spell full and initial forms of the likely readings first.
For one ambiguous character try up to its next three readings, for
two try all pairs of their first two readings, for more flip the first
three individually. Skip duplicates and forms over 16,383 UTF-8 bytes.
Preserve unknown Han characters unchanged. Bound work per leaf to four
choices and eight forms. Check the byte limit independently for each form
so shorter initials remain available if a full spelling is too long.

Test Simplified and Traditional, initials, repeated readings, mixed
Latin, numbers, non-Han Unicode, negative and quoted terms, anchored
forms, wildcard and metadata combinations, paths, deduplication and
choice bounds. Verify matching paths on real files in scan, reused and
saved index modes and exercise the desktop query field. Compare shared
positive cases to the historical release driver. Document differences
and test regressions on the private Windows desktop. Include 16,383 and
16,384 byte spellings, negative-only and direct-hit exclusions, and
dir/xing hang against dir/行.txt in all recursive modes.

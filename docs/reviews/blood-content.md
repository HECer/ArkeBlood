# Streamed text search review

Two independent reviewers rechecked the revised design and reported
no remaining blockers. The document review identified unbounded
append, query privacy, keyboard recovery and ambiguous case matching.
Read through the opening length with writers excluded and validate
the entire stream. Keep query history in memory only. Use scalar
lowercase consistently across block boundaries.

The code review found that both the listing fallback and path-based
metadata could access unsafe ancestors before a checked leaf open.
Use separate handle-based traversal and bypass the name cache. This
trades repeated enumeration for current permissions, file identity
checks and predictable treatment of cloud entries. Guard saved search
at the panel, worker and snapshot reader. Count content failures
separately. Filter remains uncapped.

The local suite passed 150 native tests and 11 private desktop
sessions, including rejection and recovery in saved search and a
zero-hit Filter followed by a matching phrase. Release fixtures cover
split scalars in all three encodings, malformed tails, a writer-held
handle, offline attributes, a directory link, hidden files and file
replacement. Both release hosts returned the same paths on two
recursive queries. Real cloud recall, concurrent ancestor replacement,
changes during reads, content-specific Stop timing and screen reader
announcements remain unverified. The directory chain is limited to
256 handles including the volume root.

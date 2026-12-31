# Modified time search on Windows

Extend the existing search field in folder, recursive and persistent
search to accept dm: and datemodified: as in the Rust core at 00edfa53.
No new controls or index format. Use a single clock and current local
UTC offset per submitted search, including all enrolled roots, as in
the baseline. The same offset applies to past dates across daylight
saving changes. Resubmit to refresh relative windows. Keep the UTC
details display unchanged. After the initial English implementation,
accept current-language aliases from the editable message catalog.
Quote multiword arguments after the prefix. Keep English keywords
available in every language. Date-picker UI remains follow-up work.

Parse a calendar year (1970 through 9999), month or day using dash,
slash or dot. Validate leap years and day counts. Also accept today,
yesterday, thisweek (Monday start), thismonth, thisyear and nonnegative
whole hours, days or weeks with h, d, w suffixes. Relative windows run
from now minus duration onwards. Reject overflow. Compare Unix seconds
in half-open intervals. Support =, <, <=, >, >= and inclusive period
ranges separated by two dots. Last valid date wins. Preserve existing
quoted terms and handle invalid expressions like other unknown filters
in the current parser. Unix zero is unknown. A reversed range is empty.
The year 9999 ends at the start of 10000. Both <=2024 and >2024 use
the start of 2025 as their exclusive end and inclusive start respectively.
Relative periods include future times, so 0h starts now, >2d is empty
and 1w..2d starts one week ago with no upper bound. Invalid calendar
dates and signed durations are rejected more strictly than in Rust.

Apply to files and directories after cheap name and kind checks before
result limits. Respect size, hidden and other existing filters. Reuse
the size metadata read on live and cached recursive results. Persistent
search uses the validated live handle for timestamps and retains
existing access and identity checks. No extra path reopen. Count failed
metadata lookups as unavailable and keep cancellation and retry behavior.
No additional metadata reads for searches without these predicates.
Reuse traversal metadata and still visit children of excluded folders.
Keep the eight-word index proof separate from live modification time.
Skip unknown times. A failed persistent identity probe still invalidates
that root. Failure to resolve the time zone must surface a retryable
error for date queries.

Test with a fixed offset clock at boundaries, leap days, Sunday, year
rollover, invalid and oversized inputs, comparisons, ranges, quotes,
aliases and mixed filters. Exercise synthetic timestamped files and
directories via fresh and reused search, live persistent probes after
timestamp changes, and desktop typing and clearing a date predicate.
Run private Windows regression suites. Roll back via Git with no profile
or snapshot migration.

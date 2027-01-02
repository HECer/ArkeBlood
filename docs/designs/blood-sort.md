# Desktop sorting

Port the main folder and recursive search orders from Git 00edfa53
core sort.rs. Add keyboard-accessible buttons above the active file
list for Name, Extension, Size and Modified. In recursive search use
Location instead of Extension. Show the active direction in words.
Selecting the active key reverses it. In recursive search a third
click restores the default incoming order. New text keys start ascending,
sizes and dates descending. Initial folder order is name ascending.
Initial search keeps the current order until the user picks a key.
Keep separate folder and recursive choices in each pane through
refresh, navigation, filters, tab swaps and reopening closed tabs.
A new split inherits the source choices, then changes independently.
An application restart returns to defaults. No profile
migration. Saved-location search, ZIP views and CLI are unchanged.

Use existing natural name order as the folder tie breaker in the
chosen direction. Compare folded extensions lexically, with no
extension for folders or a leading dot alone. Folder size is zero.
First groups directories first ascending and last descending.
Always first leads both ways. Mixed compares everything together.
Recursive search mixes kinds, uses the leaf name or relative parent,
and keeps incoming order on ties via original positions. Use folded
natural ordering for both text keys. Root matches have an empty parent
and come first by ascending location. Sort the existing capped results,
not the full tree beyond the limit. No implicit content search from
drafts. Preserve committed query and draft independently.

Re-read through the existing cancellable background worker. Keep the
default path fast. Prepare keys once, never stat in a comparator.
Use lstat for ordinary size and date keys, keep missing metadata last
in either direction within its group and show an unavailable count.
Use only checked handle metadata already obtained for content matches
to sort them. Avoid extra path probes for content. Check cancellation
between reads and before publication. A sort can wait for an OS call
or a single in-memory sort. On failure or Stop keep the old order,
button labels and reversal state. Retrying starts from committed state.
Reject stale actions by pane and revision. Refresh details only after
sorting the entire list. Preserve selection, cursor and range anchor by
identity as in existing refresh. Show the cursor's new page or the
first page if it disappeared. Leave history and forward navigation
intact. Sorting changes no files or permissions.

Test key defaults and reversal, all three folder modes, zero and tied
sizes, date extremes, extension edge cases, Unicode, missing data,
recursive ties and location, selection across pages, stale replies,
drafts, watcher refresh and independent split/tab orders. Exercise
buttons with private desktop automation, compare default listing cost
and measure opt-in sorts. Run clean CI. Revert via Git. Type labels,
creation time, attributes, media fields, grouping, multiple keys,
persistent per-folder views and locale collation remain in the parity
tracker.

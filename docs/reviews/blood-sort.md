# Desktop sorting review

The document review clarified the lifetime of sort choices, the
root-level location key and retry semantics. The code review identified
the three-state recursive cycle in SearchSort::after_click. Restore
incoming order on the third click and use explicit positions for ties.
Carry the checked size and date for both fallback and exact content
hits. Keep cursor paging separate from the single-target reveal path
to avoid losing a multi-selection. Preserve First versus Always first
in listing defaults and refresh the view on changes.

Both reviewers rechecked the revision without outstanding blockers.
The local suite passed 156 native tests and 11 private desktop
sessions. Automation checked German and Traditional Chinese controls,
independent split orders, recursive reset, content sorting and moving
a selected row between pages. The new toolbar initially coincided with
two selection failures on row nine of the move fixture. Waiting for
Clear alone did not resolve them. Reducing the outer padding and
vertical gaps restored the original click sequence on both builds.
The driver records the row and window bounds for any recurrence.
Small windows, high DPI and screen readers still need verification.

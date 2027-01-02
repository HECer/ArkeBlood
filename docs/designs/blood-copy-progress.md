# Copy byte progress

Bring the byte counter from Git 00edfa53 op_center.rs into both desktop
copy paths. Keep current item counts, selection, Stop, recovery, errors
and destination rules. Use cumulative logical data bytes for this job.
Avoid guessing a total or scanning a tree twice. No percentage, rate
or ETA until reliable totals and sampling are available.

For split copies count the exact successful writes reported by the
checked handle loop, including short final blocks. Exclude Zone.Identifier
and directory metadata. Label these as bytes written, even if Stop later
discards the partial file. For ordinary Paste add the SDK copy result
after each successful file, including nested files. Label this count as
bytes in completed files. Keep SDK metadata handling and its existing
cancellation granularity. Empty files add zero, collisions and failed
calls add nothing. Keep earlier progress on error. Saturate at u64 max.
Moves, inspection, ZIP and recycle operations never show copy bytes.

Use one atomic per window beside the existing Stop flag. The UI resets
it before dispatch. The sole worker updates it, with no new messages or
blocking. Sample it on the UI loop and redraw on changes. Expose a
separate accessible text line during copying and after completion,
failure or Stop beside the existing status. Clear the byte line on new
work, failed dispatch or replacement of that status. Keep Stop reachable
and avoid stealing focus. Do not lose the final count when the report
queue fills. Release after the worker joins.

Test empty and multi-block files, nested copies, conflicts, keep both,
reset, cancellation after a real write, discard failure and terminal
state. Check both desktop routes through private automation and run
the full suite and clean CI. Compare transfer timings on the existing

Show exact decimal counts, including one byte, with no rounding.
Count each successful keep-both output once. Treat a short write as
a failed chunk, preserving the existing discard path. Sample after
receiving the terminal report, before clearing the pane flag. Save
the label independently of that flag. Also show the count on the
close prompt and in recursive search. Test a fast job with a full
report queue, failed dispatch, replacement by ZIP status and another
job after Stop.

# Windows clipboard paste and cut

Match docs/keyboard.md and Windows fileops/clipboard.rs at 00edfa53.
Extend the existing Ctrl+C export with Ctrl+X (Preferred DropEffect MOVE,
no source deletion). Ctrl+V or Shift+Insert in the focused folder list
requests Windows paste. Keep the toolbar queue independent. No automatic
fallback between queues. Show both command families in the help.

## Intake

Use the active pane ID and revision only. Ignore repeats, stale and inactive
events, dialogs, previews, archives, search, editing and pending transfers.
Require a clean watched local NTFS destination like checked pane transfers.
Capture a nonzero sequence on UI dispatch. Inspect on the transfer worker.
Open once, fail busy, require the same sequence under lock and after reads.
Always unlock and close, never free clipboard-owned blocks. Request only
CF_HDROP and optional Preferred DropEffect. No rendering calls from the UI.
A delayed owner may delay Stop or shutdown until Windows returns.

Validate the wide DROPFILES header, aligned offset, GlobalSize bounds,
double NUL, strict UTF-16, 4 MiB payload and 4096 path limits. Ignore
allocator slack after the terminator. Accept absent effect as COPY and
COPY or MOVE possibly with LINK. Reject link-only, ambiguous or unknown
effects and short or unreadable blocks. Reject empty requests, duplicates,
invalid names, misleading bidi overrides, device paths, UNC, ADS, traversal
and reserved components. Require normal drive-absolute paths. Do not query
untrusted network paths. Never interpret text as files.

## Review and apply

Allow mixed source parents. Inspect the entire list before presenting any
write option. Use the existing checked NTFS capture for every pair, with
no links or reparse traversal, distinct parent and destination identities,
no descendant copies and same-volume moves only. Reject the entire plan on
any failed inspection, repeated file identity or ancestor and descendant
selection in either order. Check DOS device mapping before drive type.
Same-folder duplication, virtual files, ANSI drops
and cross-volume moves remain follow-up work.

Treat MOVE as untrusted. Show a separate confirmation with operation,
count, scrollable source paths, target, clear warning that a move removes
the originals and Stop keeps completed output. Cancel first, Escape
dismisses, no automatic approval. Require explicit Copy or Move with skip
or keep both. Process in displayed order, first successful writer wins
under Skip, number later collisions under Keep both. Reject changed
destination pane, stamp or revision, stale
confirmation and changed clipboard sequence before the first write.
Check after reopening handles through initial collisions. After the first
mutation, use the reviewed snapshot regardless of subsequent clipboard
changes. Reopen checked identities for every attempt. Never overwrite.
Use pane progress, cancellation, partial output reporting, selection refresh
and move history. Refresh both visible panes after moves. Only clear a
cut clipboard after every item moved with no skips or failures,
under the same sequence and lock. Leave newer contents untouched. Report
failure to clear. Partial moves leave stale paths so advise reselecting.

## Verification and delivery

Use isolated private desktop fixtures and fake Win32 clipboard functions.
Never read or change the interactive clipboard. Exercise malformed buffers,
limits, mixed parents, stale events, unavailable and changed clipboard,
cancel, collisions, source and destination replacement, partial results,
cut effects, history and shutdown. Test the UI through a disposable build.
Run full regressions and Rust-free Windows package CI. Real cross-application
paste remains a verification gap until a separate window station is available.

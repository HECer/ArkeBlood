# Blood file list selection and keyboard navigation

## Behavior and rollout

Use Rust revision `00edfa53`, especially `docs/keyboard.md` and
`crates/app/src/tests/list_parity.rs`. Port the selection model first,
then keyboard and pointer input in the Windows desktop, then search
results and private desktop regression coverage. Keep the existing
paginated detail view. Other layouts, drag and drop, marquee and touch,
shell launching and type-to-jump remain separate parity work.

1. Give each pane a cursor and a range anchor independent of the selected
   set. Plain Up, Down, Home, End, Page Up and Page Down select just the
   destination and set the anchor. Start Down at the first row and Up
   at the last. Clamp at the ends. Page keys move by one visible viewport
   of rows, at least one, independent of the 100-row data page.
   Ctrl+Up, Down, Home and End move only the cursor. Ctrl+Page keys
   remain tab commands. Ctrl+Space and Ctrl+Alt+Space toggle the cursor
   item and set the anchor. Shift movement replaces selection with the
   inclusive range from the fixed anchor, including when reversing or
   crossing pages. With no anchor use the prior cursor or first row.
   Ctrl+A selects all eligible listed items across pages. Provide Invert
   and Clear controls. All and Invert retain the cursor and set the anchor
   there. Clear and blank clicks retain the cursor and reset the anchor.
   Explicit toggles move both to the toggled item even when deselecting.
   With no cursor, a toggle starts on the first eligible item.
   Escape dismisses the active modal or editor first,
   then clears a filter, then selection.
2. Keep explicit Select and Deselect controls as independent toggles.
   On the item name plain press selects, Ctrl toggles and Shift extends.
   Defer collapsing an existing multi-selection until unmodified release
   over that item. Cancel pending collapse on capture loss, movement beyond
   drag tolerance, revision change or focus loss. Clicking blank list
   space clears selection. Double click or Enter opens a folder. Preserve
   Ctrl+double-click and middle-click tab behavior. On the second Ctrl
   press on the same folder, undo the first toggle and restore the prior
   cursor and anchor before opening one foreground tab. Only roll back
   when no intervening change occurred. Middle click leaves selection
   unchanged. Keep an explicit
   single-click Open folder control for existing users and automation.
   Space or Shift+Space previews the cursor file, including after Ctrl
   movement. With no cursor use the first selected file in listing order.
   Repeating either closes preview and restores list focus and selection.
   Ignore auto-repeat until release. Skip folder preview.
   Enter on a local file uses that preview pending shell support.
   Ctrl+Enter retains the existing selected folder limit and order.
3. Treat each list as a keyboard focus stop. Initially focus the active
   list on ordinary startup. Retain the split traversal and toolbar exit.
   Show cursor, selection, count and active side distinctly. Reveal the
   cursor in the viewport. Expose row name, position, focus and selected
   state to assistive technology. Preserve button activation and editor
   shortcuts, including IME composition. Bind list keys only when the list
   has focus. No global input hooks. Validate focus, scrolling, pointer
   modifiers and accessibility against the locked Blood UI package before
   rollout. Record any toolkit limitations and leave unsupported cases open.

## State and operations

Represent local rows by exact leaf name and kind within a pane and folder.
Keep one authoritative local selection through active/inactive pane
exchange and tab save/restore. Recursive search uses a distinct read-only
selection keyed by exact relative path and kind. Never send recursive
selections into local write, clipboard, recycle or rename actions. Enter
on a result keeps its current navigation behavior. Shift+Enter reveals
the item in its containing folder. Search selection ends with that search.

Reconcile cursor, anchor and selection on reordering, refresh and watcher
repair by key. Drop missing or changed kinds. Never silently select a
replacement by row number. Preserve existing explicit selections from
Up, rename and completed transfers, placing the cursor on the first
selected arrival. Navigation to another folder resets the range.
Selection refers to a name and kind. Same-kind replacements require
independent identity checks at operation time. Keep all existing
confirmation and identity checks. Pending writes and their confirmations
retain their original targets independently of later selection changes.

Only regular files and directories in the committed listing qualify.
Skip unsupported kinds for motion, ranges, Invert, All, pointer and explicit
toggles. Intersect selection with eligible keys on each refresh, filter
or visibility change, including after tab restore. An off-page selection
remains in the count. Items removed by filtering leave the selection.
Check eligibility again when collecting command targets in listing order.
Use the same targets for the count, confirmation and operation. Preserve
the current restrictions on transfers from filtered panes.

Shift+Enter on a recursive result requests its parent, matching the
exact leaf and kind in that listing. Reveal and select the match on its
actual page. If missing, show a notice and select nothing. A parent read
failure keeps the search intact. Back restores the query and page.

Route events by pane, view revision and displayed key. Reject stale events
after navigation, reordering and close. A movement across a data page
requests the target page asynchronously. Commit the cursor, selection,
details and reveal together after a matching reply. Coalesce rapid moves
against the pending cursor. Invalidate row events on every page commit,
including manual paging. Require current page membership for row input.
While a page move is pending, disable activation, toggles, selection
commands and new file operations. Never replay a blocked command.
Escape cancels the move before clearing selection. Existing transfer
Stop and window close remain available. On failure retain the last
committed page, focus and selection. Cancellation, failure or supersession cannot
publish stale selection. Keep the UI thread free of filesystem calls.
Single-step movement must avoid scanning or cloning the full listing.

## Verification

Port the five-row keyboard and click sequences from list_parity for
local folders and search, including Ctrl-only motion followed by
Ctrl+Space and Shift reversal. Test zero and one item, off-page ranges,
100 and 101 rows, duplicate basenames, Unicode, filtered and unsupported
items, changed kinds, missing anchors, stale page completions, tab reopen,
pane switching and arrival selection. Verify clipboard and transfer order
and that only confirmed items are acted on. Filter one of two selected
files out before copying. Replace a selected file by a folder or link
before copy and recycle. Exercise delayed release and activation after
both types of page change, pending key input, preview focus return and
revealing the correct same-named search hit beyond row 100.

On a private Windows desktop exercise release and delayed builds with
targeted window input. Check actual scrolling and focus, editor isolation,
modal Escape priority, pointer gestures, split panes and search read-only
guards. Use isolated fixtures and never send input to the user's desktop.
Measure 100 in-page moves and 20 page crossings on 100,000 rows in each
of six warmed release runs. Record median and p95 input to accessible row
and peak memory. Investigate p95 above 100 ms for in-page moves and any
peak increase above both 15% and 8 MiB over the same listing at
`6bd82fd6`. Report crossing latency separately and compare equivalent
existing paging actions. Run native, integration and desktop suites plus clean
CI and update the historical test inventory and migration tracker.

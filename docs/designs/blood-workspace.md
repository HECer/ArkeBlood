# Blood desktop navigation and workspaces

Port the local folder workspace in Rust revision `00edfa53`, using
`crates/app/src/tests/tabs_and_panes.rs`, `tests/tabs.rs` and
`docs/keyboard.md` as behavior references. Keep the existing Blood
desktop, search, preview, ZIP and file workers usable at each step.
Scope here covers in-session local folders. Remote providers, saved
sessions, cross-window drag, settings tabs and Home remain migration work.

## Navigation

Provide Back, Forward, Up, Refresh and an editable path bar. Ctrl+L
and Alt+D focus it. Enter accepts an absolute local path, Escape restores
the committed location. Show inline errors for unsupported input.
Resolve paths without a shell or command execution. A successful visit
pushes the prior path, filter, recursive query and page onto Back and
clears Forward. Back and Forward move a location between stacks only
after success. Refresh, watcher repair, pagination and failed or
cancelled reads do not add visits. Preserve existing search Back behavior.
On a confirmed vanished folder, recover to the nearest accessible
ancestor and show a notice. On an access error keep the location and
allow retry. Never redirect a pending write to a fallback folder.

Back first leaves the active modal viewer or search. Otherwise keep a
window timeline of committed visits and activations referencing pane-local
history, so Back from the first location in tab B returns to tab A as left
and Forward retraces that boundary. Provide a within-tab scope. History
jumps target stable location IDs. Superseded failures cannot cause recovery.
Automatic recovery replaces the missing current entry without pushing it.

## Tabs and panes

Add a tab strip, New tab here, Duplicate, pin, unpin, close, close
others and reopen. Keep pinned tabs first and exclude them from bulk
close. Allow reordering within each group. Provide overflow scrolling
and accessible names that distinguish duplicate paths. Ctrl+T opens a
folder chooser with typed paths, open tabs and in-session recent folders.
Enter activates a matching tab or opens the chosen folder in a new tab.
Ctrl+Enter opens up to eight selected folders, in list order.
Ctrl+Tab, Ctrl+Shift+Tab, Ctrl+PageDown/Up, Ctrl+1 through Ctrl+9,
Ctrl+W, Ctrl+F4 and Ctrl+Shift+T follow the keyboard reference.
Support Alt+Left/Right. Bind keys only within Arke, respect text editors,
modal commands and IME composition, and provide visible controls.

Allow a tab to show two independently navigable panes with an adjustable
divider. Indicate the active pane visually and in accessible labels.
Tab moves between list focus stops. Provide Open in other pane and
Copy or Move to other pane. Closing a split side keeps the remaining
side. Closing the last tab closes the window through the existing
shutdown path. Remember the last 20 closed locations in memory.
Reopen restores paths and queries, never pending commands or live handles.

Duplicate opens an unpinned copy adjacent to the source with the same
split, active side, histories and paths. Reopen restores those properties,
the original pin and position within its group, remapping timeline IDs.
Navigation away from a pinned path opens a new tab. Prefer an active
matching pane, then the first matching pane in tab order. Open the first
eight selected folders and report any excess. Support Ctrl+double-click,
background middle-click, Shift+Enter in the chooser to open in split,
and Alt+C/M to copy or move to the other pane. Select successful arrivals
only in an unchanged destination view. Tab continues out of the panes to
the toolbar. The divider takes keyboard focus and supports arrow resizing.

## State and work

Use stable, non-reused tab and pane IDs. Route each local action, read,
watch subscription, page and result by pane ID plus generation or revision.
Discard late work after close or navigation, including queued row actions.
Each pane owns its path, both histories, page, search state, selection
and view flags. Each window owns clipboard, undo, redo, recycle receipts
and the transfer worker. Share at most two listing workers, schedule
visible panes fairly, cancel superseded reads and never wait in UI code.
Retain only lightweight location state for inactive tabs, drop watchers
and indexes and reread on activation. Reconcile selection against current
names before enabling commands. Use one watcher per visible pane, route
overflow to a full refresh and refresh both sides after a write.
Preserve existing index caps per visible pane.
Use separate coalescing queues for the two watchers. Tag failures and
overflow with both pane and subscription IDs. Drop superseded events,
retry watch attachment with bounded backoff and refresh on reattachment.

Bind commands to the initiating pane and displayed revision. Capture the
source names and destination path at confirmation. Use existing conflict,
cancellation and undo rules. Disallow stale, identical or descendant
destinations and writes into search results. Keep transfer status and Stop
visible across switches and never silently lose a transfer on close.
Prevent closure of involved panes while writing. Keep rename, recycle
confirmation, preview and archive interactions modal to the workspace
until dismissed. Window close signals cancellation before joining workers.

Capture source and destination file identities before confirmation and
verify at execution and on every conflict retry. Use handle-relative
operations and reject redirection through links, aliases, missing identity
or replaced objects. Fail closed where unavailable. Process a transfer's
terminal message exactly once at window level even after navigation.
Refresh only panes still viewing affected locations. A tab-close command
is blocked on involved panes during writes, including the last tab.
On explicit window close with writes pending, offer Stay or Stop and
close. Stop keeps the event loop responsive until completion and shows
partial results or errors for acknowledgement before final shutdown.

## Rollout and tests

Land navigation history and path input first, then tabs and shortcuts,
then simultaneous panes and cross-pane operations. Keep builds usable
between steps. Port reference cases for successful and failed visits,
wrapping shortcuts, pinned order, close and reopen, multiple selections,
deleted folders, split focus and transfers. Inject out-of-order replies,
duplicate paths, stale row actions, dropped watchers, busy workers and
shutdown. Verify real changes in two folders, conflicts, destination
replacement, cancellation and move history on a private Windows desktop.
Use native tests, delayed UI, release UI, clean CI and paired measurements
of startup, activation latency and memory with multiple tabs.
Test a stalled read in one pane, simultaneous watcher overflow, a late
failure after reattachment and same-name replacements before conflict retry.
Reserve one read slot per visible pane during a split. With the other read
held, the ready pane must dispatch at its next free turn and accept input.
Check keyboard traversal beyond both lists. After cycling 20 tabs, assert
no hidden watchers or indexes and at most two live listings. Compare
median activation latency and peak working set over six paired runs
against the single-pane Blood build on the same fixtures. Investigate
a single-pane regression above 20% and 10 ms or 15% and 8 MiB before
rollout. Report split overhead separately and compare with historical Rust.

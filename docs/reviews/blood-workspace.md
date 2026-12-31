# Local workspace design review

Two independent read-only Goldfish reviews covered the specification
alone and its correspondence to Blood and the Rust reference. Neither
reported prior design context. The document-only reviewer could not
verify code behavior. No runtime tests were part of the reviews.

* Both reviewers identified path replacement between confirmation and
  execution. Require identity checks and handle-relative operations,
  including retries. Window-level completion must survive pane changes.
* The document review requested explicit close behavior, search and
  recovery precedence, restoration rules and measurable acceptance tests.
  The revision specifies them, including keyboard access to the divider.
* The code review identified shared watcher overflow and untagged failure
  hazards. Each visible pane gets its own coalescing queue and subscription.
* Rust's default timeline crosses tabs. Restore that behavior alongside
  pane histories, pin protection, restored positions, split shortcuts,
  background opening and selection of arrivals. Test against the historical
  workspace cases. Keep persistence and additional providers on the parity list.

## Windows validation

The navigation and tabs changes through `f5d6fc86` passed a clean Blood
build without Cargo or rustc on PATH, 57 native tests, NTFS extraction,
CLI and startup checks and both private desktop workflows.

The split view adds three native cases. They exercise independent histories
and selection, duplicate and restore, late replies after closing a side,
one outstanding read per side, coalescing both watcher channels and stale
subscription failures. The stalled read test holds a request outside the
worker and completes the other one first. It does not simulate a blocked
kernel call. The private desktop fixture opens two real folders, creates
a file in each, verifies both live updates and switches focus twice before
closing the active side. The workspace and longer file operation workflows
run in separate private windows with separate disposable directories.

Local validation passed 60 native tests, NTFS extraction, startup, CLI
listing and both workspace and regression workflows in release and delayed
builds. The original combined UI driver exceeded five minutes. After
separating the workflows, the outer 20-minute timer expired during the
last delayed regression. That workflow passed separately with the same
binary. The outer timer now accommodates all four bounded UI runs and
the runner reports the last steps on failure.

## Pane transfers and shutdown

The NTFS integration host pauses between capture and execution. It
checks replacement of a source, a destination and a source between
collision and retry. Additional fixtures cover pre-cancellation, hard
links, a descendant destination, Unicode names, the Zone.Identifier
stream, nested and empty directories, move undo and collisions. Symlink
fixtures depend on host permissions. The release and delayed UI drivers
exercise cancellation before approval, copy, move keeping both, selection
in the destination and undo. The delayed host holds a synthetic write
while the driver sends WM_CLOSE, chooses Stay, sends WM_CLOSE again,
requests cancellation and acknowledges the result. It does not force
an OS write to stall. Native tests cover ZIP and transfer close state,
stale confirmations, changed destinations and clipboard preservation.

The native 20-tab test cycles split views with indexed searches, checking
that each restored view starts with no live index, ready watch or listing.
The [paired workspace benchmark](../../blood/BENCHMARKS.md#window-activation-and-footprint-with-20-tabs)
records activation and memory, including the limits of UI Automation.

The release UI driver exercised Enter in the path editor, a middle click
on a folder, tab activation and Tab from the left pane to the right.
The native input test checks Ctrl+double-click dispatch and stale rows.

Both release and delayed drivers opened Search, sent text without clicking
the field and used Backspace to edit it. After closing Search, Backspace
went up one folder and Back and Forward retraced that visit. The delayed
driver also used F5 to retry a cancelled initial read. These tests send
window messages on the private desktop. They do not simulate physical
Ctrl+F, Alt+Up or Ctrl+R chords.

The private desktop test reproduced a duplicate-path chooser failure on
the December 31 build at `9f62479d`. Choosing the first numbered tab left
the second active. Numbered rows now carry both tab and pane IDs. When
an inactive split is chosen, its saved side and location are selected
before recording the tab switch. Both release and delayed drivers chose
between identical paths and retraced a split-side choice with Back and
Forward. Native tests also checked separate selections and stale pane IDs.

Outstanding verification includes physical modifier chords and IME,
native watcher handle counts, interruption of real long-running
writes, disk exhaustion, metadata preservation and power loss.

# File list selection review

Two fresh read-only Goldfish reviewers checked the initial specification
independently. Neither reported prior design discussion or memory injection.
The standalone review had no code evidence. The code review compared
the checkout with the Rust keyboard guide and list tests. Neither ran
the application or verified the UI toolkit. Runtime checks remain open.

## Decisions after review

- Both reviewers found eligibility unclear. Check name and kind on every
  selection path, tab restore and operation collection. Exclude filtered
  items, retain off-page matches and keep recursive selections read-only.
  Current name-only reconciliation in `blood/transfer.blood` needs changes.
- The standalone review flagged pending input, anchor transitions and
  Ctrl+double-click. Block actions on unresolved movement, preserve Stop,
  define anchor resets and undo the first toggle on a valid double-click.
  Add explicit latency and footprint criteria.
- The code review found that manual page changes in `blood/desktop.blood`
  keep the listing revision. Check page membership and invalidate events
  on every page commit. Test a delayed release over a replaced page.
- Extend Up's directory reveal to exact file or folder matches for
  Shift+Enter from search. Test duplicate leaf names and later pages.
  Space previews the cursor file and repeats to close. Check both split
  and single list focus after dismissal.

The design follows the shared sequence in
[the Rust list tests](https://github.com/HECer/ArkeBlood/blob/00edfa53/crates/app/src/tests/list_parity.rs#L67-L115).
The first rollout keeps explicit folder controls and uses the existing
preview for files. Shell integration, marquee and other layouts remain
outstanding. Verify the pinned toolkit's focus and accessibility support
during implementation. No implementation or parity claims in this review.

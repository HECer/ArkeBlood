# Duplicate beside the source on Windows paste

Complete same-folder clipboard paste from 00edfa53 SettledOp::unchecked
in crates/platform/src/types.rs and Windows fileops tests. Scope is the
Windows clipboard, independent of the toolbar queue and split-pane commands.

Use the existing checked inspection for every item including mixed parents.
A clipboard-only capture mode permits identical parent IDs. Classify using
the full volume and directory IDs from the proof, including aliases. Keep
the existing descendant and overlap checks, fixed NTFS, no links and no
overwrites. A clipboard-only copy mode must recheck the same parent proof
and item identity before creating a sibling. All existing pane and move
operations keep the distinct-folder requirement.

For Copy, duplicate same-parent items even under Skip, using Blood's
existing ' - Copy' suffix and numbered variants. Preserve the final file
extension. Dotted directories use their whole name. Preserve valid Unicode
when trimming long stems to 255 UTF-16 units. If a valid stem and extension
cannot fit, report failure and leave the source alone. A leading dot
alone does not introduce an extension. Recompute the stem for each
number, including the 9 to 10 boundary. Stop after 10,000 candidates
per duplicate. Retry only an explicit exclusive-create name collision,
including a competing creator after confirmation. Check Stop and the
clipboard guard on each attempt. Show duplicate count
and naming policy before confirmation. Other items follow Skip or Keep both
in clipboard order. Select actual arrivals. Stop, clipboard changes before
the first write, partial output reporting and download markers follow the
existing checked transfer contract.

For Cut, never rename items already in the destination. Report how many
will stay in place, skip them without history or mutation, and retain the
clipboard on skips. If all items are already there, report that and offer
no write confirmation. Mixed cut lists still require explicit confirmation.

Test same-parent files and trees, aliases, occupied names, stale proofs,
changed clipboard, mixed parents and cuts, Stop, rejects for descendants
and overlap, and unchanged pane behavior. Exercise the private desktop
fixture with simulated clipboard calls. Measure numbered collisions with
real NTFS files in a release fixture, then compare retaining checked handles
across retries against reopening on each attempt. Keep the improvement only
if measured and safe. Run full regression and clean Windows CI.

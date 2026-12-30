# Persistent local search review

Two independent read-only Goldfish reviews covered the document alone
and its correspondence to Blood and Rust at `00edfa53`. Neither reviewer
reported prior design discussion. Neither ran tests. These are design
decisions awaiting implementation and verification.

* Both flagged stale results after another instance removes a location.
  Add a durable revision, removal tombstones, reader invalidation,
  writer handoff, current-root history replay and a two-process crash test.
* The document review identified revoked ancestor access, drive scope,
  unclear ordering and benchmark thresholds. Require verified list rights,
  expiry of visible rows, bounded subfolder rollout before drive roots,
  global deterministic ordering and explicit regression gates.
* The code review identified silently missed events, differences in
  local traversal limits, live size matching and absolute parents.
  Schedule periodic repairs and compare the global cap against an
  exhaustive oracle using the same exclusions.
* Rust's default index benchmark walks configured drives. The paired
  synthetic comparison needs a fixture-specific historical API harness.
  No whole-machine crawl is required or authorized by this design.

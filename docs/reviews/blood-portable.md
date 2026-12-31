# Portable Windows development build review

Two fresh reviewers independently reviewed the design, one from the
specification alone and one against the repository. Both rechecked
the revision and found no remaining design blockers.

* The specification review identified risks around profile isolation,
  attaching to a different process, trusting mutable SDK inputs, and
  partial output. Require the private desktop and disposable settings
  and index root, match the launched PID, pin compiler, lock and license
  hashes, and stage the checksum and archive in one directory. Test
  concurrent retries, interrupted writes and conflicting files.
* The repository review found the baseline delivered a standalone EXE.
  The ZIP is a new development format. Include root notices from the same
  commit, cover those files in CI triggers, show the original attribution
  and modification date, and smoke test outside the build environment
  with only system directories on PATH.

This review covers the design. Distribution clearance, signing and
installer verification remain separate release work.

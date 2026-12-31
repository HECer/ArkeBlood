# Blood settings and localization review

Two fresh Goldfish reviewers independently checked the design, one from
the document alone and one against the repository and historical Rust
sources. Both reported receiving only the review scope and constraints.
Neither used memory, edited files or ran tests. The findings below are
design decisions awaiting approval and implementation.

- Both reviewers found that an English override would hide preference
  and system-language behavior. Keep English for existing automation
  and test unset, valid and invalid overrides separately. Isolate storage
  independently of the desktop for every test host. Skip a historical
  comparison if its profile cannot be isolated.
- The document review identified an ambiguous commit point. Atomic
  publication commits settings. A failed view refresh reports a separate
  error. Resolve uncertain writes by rereading. Explicitly bound the
  schema and handle invalid data without replacing it.
- Both reviews raised concurrent saves and close handling. Track settings
  writes through completion in the shutdown handler. Defer external updates
  during saves and recheck identity, bytes and revision under lock. Test
  concurrent writers, deletion, conflicts and replacement with the same
  revision.
- The code review identified separate creation paths for splits and new
  tabs. Splits and duplicates inherit overrides. Background and ordinary
  new tabs use defaults. Preserve the Show hidden precedence in listing
  and search. Preserve all three Rust folder-order values in storage.
- The first Windows profile is deliberately separate from the Rust profile.
  Later cutover still requires legacy settings migration, non-Windows
  storage, Unix dot-file defaults, additional panels, layout and keyboard
  behavior, toolkit accessibility and end-to-end testing.

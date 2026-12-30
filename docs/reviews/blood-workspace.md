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

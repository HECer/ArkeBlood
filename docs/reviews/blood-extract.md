# ZIP extraction review

Two independent read-only Goldfish reviewers checked the document alone
and against the code. Neither reported prior design context. The reviews
did not establish runtime support for Windows bindings.

* Document review raised download warnings, immutable input, case-sensitive
  directories and cancellation boundaries. The revision specifies Windows
  zone marking, snapshot bytes, destination restrictions and Stop outcomes.
* Code review identified a parent lookup race and the possibility that
  Close or progress replies could discard completion. The revision ties
  snapshot identity to a handle-relative open, separates Stop and progress
  from terminal replies and guards navigation before normal event handling.
* Both case and path collisions require tests. Normalize separators first,
  compare sibling names with Windows rules, then enforce exclusive creates.
  Build adjacency lists once to avoid scanning the whole tree per directory.

Verify Windows handle and stream behavior with real fixtures before
enabling writes. Rust can skip conflicts. This first operation deliberately
stops on the first failure and never merges.

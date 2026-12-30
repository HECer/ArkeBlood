# ZIP browsing review

Two independent read-only reviews covered the proposal alone and alongside
the Blood browser, SDK signatures and Rust archive implementation. No prior
design discussion was reported. Neither reviewer ran implementation tests.

Both identified the need to bound generated folders and active operations.
The revised design adds tree limits and one worker with a committed snapshot
so canceling an operation never transfers ownership away from the session.
Use a byte-based member renderer to prevent ordinary file preview commands
from opening similarly named local paths.

The design now separates declared sizes from the decode budget, describes
replacement and stale-state behavior, and includes tests for watch changes
and navigation. The initial browser rejects unsafe archives as a whole,
which differs from Rust. Archive writes and extraction are outside this step.
The read-only design was approved on December 30, 2026.

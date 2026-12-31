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

Rust can skip conflicts. This first operation deliberately stops on the
first failure and never merges.

## Verification on December 30, 2026

The implementation at `fe6abedd51090cdd64a5bf54d42b87a9ca8afa80` passed
both local and [hosted clean builds](https://github.com/HECer/ArkeBlood/actions/runs/52819725471)
with Blood 0.0.26 and Clang 20.1.8 on Windows x64. The clean runner checked
for Rust source in the Blood package and removed Rust tools from PATH.
All 51 native tests ran and passed. The release CLI listing test, startup
smoke test and both private desktop UI configurations passed.

The NTFS integration driver checked stored and deflated payloads across
write chunks, empty folders, Unicode, case collisions, reserved devices,
download zones 3 and 4, malformed zone metadata, oversized members, CRC
failure after a successful file, preflight cancellation, existing output,
source deletion, a replaced parent and a symlink with an outside sentinel.
Directory symlinks were available locally. The UI extracted 102 files from
a search result after source deletion, verified a member's exact bytes and
zone and then confirmed that a repeat attempt preserved existing output.
The first release scenario failed a later folder-count check because the
extracted folder remained. The corrected test checks its name and counts.

The [repository checks](https://github.com/HECer/ArkeBlood/actions/runs/52819725492)
passed 5,687 Windows Rust tests (93 skipped), a separate 14-test selection
and 3,492 portable Linux tests (1,270 skipped). These exercise the existing
Rust code. They do not establish feature parity in Blood.

The follow-up suite in `blood/test_extract_faults.py` injects short writes,
disk-full errors, write and marking failures, Stop between chunks, failed
discard and folder close errors into a disposable host. Real disk exhaustion,
case-sensitive NTFS volumes, power loss, every possible Stop timing and
shutdown midway through an OS write remain unverified. The UI runs use
software rendering.

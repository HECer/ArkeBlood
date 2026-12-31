# Portable Windows development build

Use the standalone x64 executable in the historical release workflow
at Git `00edfa53` as precedent. Add a new ZIP format for a clearly marked,
unsigned Windows x64 development build. No install, upload, update,
release, signing, file associations or shell integration. ARM64, Linux,
symbols, signing, installers, third-party inventory review, source
distribution and release CI remain open. No Rust tools or Rust build
inputs in the new path.

## Inputs and outputs

Use a fresh Git archive of a single committed revision. Build the locked
Blood GUI and CLI with the pinned Blood SDK, in release mode without
Cargo or rustc on PATH. The existing Clean CI run already builds and
tests these executables. Reuse them there. Add a private desktop
Portable suite for local use, with the same source, lock and build
rules and independent CLI and window smoke tests. Include only
ArkeBlood.exe, arke-list.exe, a concise start guide, build provenance
(commit, target, Blood version and lock digest), LICENSE, NOTICE,
TRADEMARK.md, existing third-party notices and licenses, the pinned
Blood license and a SHA-256 manifest. Identify the modified build and
show original attribution in Settings. Explain the portable app still
uses local settings and explicitly enrolled indexes. No personal paths,
profiles, credentials, test hosts, compiler cache or Rust executable.
Pin the SHA-256 of blood.exe and the SDK license, third-party notices
and Unicode license from the Windows 0.0.26 SDK installed by the
verified workflow. Pin package.lock against the reviewed Git baseline
`83dd1dfc`. Resolve HEAD once. Archive the Blood package and root notices
at that commit and trigger CI on changes to any packaged input.
Validate before compilation and after tests. Use only a
trusted checkout and SDK. Test mismatched compiler, lock and license.

Use fixed ZIP metadata and sorted relative names. Require identical
archives from identical inputs within a build. Verify the inner manifest,
a separate archive checksum, exact allowlist and bytes against originals.
Do not claim independent compiles are byte-identical. CI keeps temporary
artifacts only for the run. After tests, the local suite may save a
versioned archive and checksum under ignored dist. Create both in a
fresh staging directory in dist. Rename the directory atomically
without replacement on Windows using the commit and archive digest
in the final name. Existing identical pairs succeed. Refuse links,
any orphan or conflict with a diagnostic naming the directory. Test
concurrent attempts and interruption between writes. Remove only
verified scratch files created by the current attempt. A crash may
leave a uniquely named staging directory. Never remove earlier files.
Avoid temporary Git worktrees.

## Acceptance

Reject incorrect architecture, missing or linked inputs, unexpected
members, changed bytes and unverifiable digests. Test retries, conflicts
and locked package drift. Round trip into a fresh Unicode path, run
the extracted CLI against synthetic files, check listing order and launch
the extracted GUI with disposable settings on the isolated desktop.
Both the index and settings must use the existing ArkeTest desktop
profile override. The Blood binary has no resident handoff. Require
the launched PID to own the tested window, keep all inputs scoped
to it and fail on early exit. Never contact an existing session.
Start both executables in a clean working directory with a system-only
PATH. Verify translated controls, folder navigation, the exact notice
"Copyright (C) 2026 Koimsurai" and a dated modification statement. Ensure
that the checkout and actual user settings are untouched. Do not start
the app on the user's desktop. Verify clean Windows CI and report gaps.

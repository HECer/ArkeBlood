# Blood preview review

Two fresh read-only reviewers examined the specification independently.
One saw the document alone and the other compared it with code and tests.
Neither reported inherited design discussion. The implementation and first
test run predated this review. The initial isolated suite passed 40 native
tests, directory listing and both desktop builds.

## Approved decisions

- Accept both reviewers' Unicode concerns. Check the preceding bytes,
  preserve malformed input in hex and avoid empty trailing text pages.
- Accept the code review finding about reload. Separate the viewer's
  notification from pending directory refresh and explicitly invalidate it.
- Retain live path reads, including after replacement. Explain this in
  the UI and test changed lengths and encodings.
- Keep all automation on a private desktop with disposable files. Add
  read-only assertions, recursive search restoration and Windows link
  coverage where supported. No user settings are needed for this viewer.

The revised live preview design was approved on December 30, 2026.
The initial test results predate these changes. The implementation now
checks the adjacent bytes on both sides of each text page, shows the
actual byte range and separates the change notice from deferred refresh.
The viewer reads the current path for each page, with no persistent
file handle or snapshot.

## Verification

On December 30, 2026, the revised viewer passed the frozen package check,
42 native tests, the real-directory listing check and both release and
delayed UI scenarios. Both Windows runs exercised final-link rejection,
recursive search restoration, read-only checks, hex switching, Unicode
paging, reload after replacement and change notification reset.

An earlier hardware-backed run crashed before window creation with
exception 0xc0000006 in NvMemMapStoragex.dll during D3D12 initialization.
The passing runs used WARP on a private Windows desktop. The underlying
hardware startup failure remains unresolved.

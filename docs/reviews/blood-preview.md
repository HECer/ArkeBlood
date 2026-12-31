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

## December 31 boundary regressions

Two new tests failed before the fix. An invalid byte followed by a
four-byte UTF-8 character starting at byte 4096 caused automatic hex
to omit the last three bytes. The next page skipped them because the
character belonged to the preceding page. A split CRLF also created
an extra blank line. The shared renderer now assigns a complete validated
character or CRLF to its starting page before choosing text or automatic
hex. Explicit hex still advances by exactly 4096 bytes.

All 68 native tests passed. Release and delayed private desktop runs
checked the automatic and explicit ranges on a 4099-byte file and verified
the original bytes. They also exercised Escape from a ZIP member, the ZIP
listing and the extraction prompt, Backspace in an empty ZIP folder and
F5 after deleting an open archive. Native tests cover member byte ranges
and UTF-16 line endings. Physical modifier chords remain unverified.

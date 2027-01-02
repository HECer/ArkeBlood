# Windows clipboard export review

Two fresh Goldfish reviewers checked the specification alone and against
the repository. Neither received prior design discussion. Both identified
the lost-update risk when another application copies before the worker
starts. Sample the sequence at UI dispatch, require a nonzero match under
the clipboard lock and never retry automatically. A worker checks Stop up
to native publication. There is one transfer slot and no pending queue.
Navigation leaves the accepted path snapshot intact.

Both reviews questioned physical locality. This export serializes names
from drive-letter folder listings, including mapped drives, without opening
or resolving the files. It excludes explicit UNC and device paths. Count
separators and terminators toward the 4 MiB limit. Reject stale, partial,
dirty and inactive selections. Check the count before cloning names.

The code review raised Insert availability. The pinned Windows UI package
maps VK_INSERT to UI_KEY_INSERT in win/shell_win.c and decodes it as
KeyIn.Insert in window/core.blood. Use native test doubles for publication.
A private desktop alone shares the interactive clipboard. Direct Explorer
consumption still requires separate validation.

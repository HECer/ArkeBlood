# Arke desktop migration

Rust reference commit `00edfa5389300ec144a1b2aa86dfda242087c554` is the
last revision before the Blood package. Compare release builds against that
revision. Keep the final build and test workflow independent of Cargo and rustc.

| Area | Verified in Blood | Outstanding |
| --- | --- | --- |
| Names and listing | Wildcards, natural comparator, one-directory CLI, hidden and dot filters, visible-page sizes and UTC timestamps, live directory updates | Windows locale keys, protected attributes, link handling, drive eject and watcher recovery |
| Explorer UI | Windows native window, folder navigation, background reads, cancellation, refresh, hidden toggle, paging and name-based multi-selection | Interrupting active OS reads, full rendering, tabs, panes, keyboard ranges, commands, accessibility and settings |
| File operations | Windows folder creation and single-item rename, background copy, same-volume Windows moves, move undo and redo, Windows Shell recycling and in-session restore, skip or keep both, item counts and cancellation between files | System clipboard, metadata parity, cross-volume moves, batch and non-Windows rename, permanent delete, direct bin browsing, fast recycling, cross-session restore, replace and merge, byte progress and undo for other operations |
| Search | Filename patterns | Queries, index service, updates, ranking and result views |
| Content | None | Archives, formats, previews, thumbnails, video, notes and remote connections |
| Distribution | Windows x64 desktop and CLI builds | Localization, supported platforms, installers, updates, CI and clean Blood-only builds |
| Validation | Component comparisons and real directory and Windows UI Automation smoke tests | Port remaining tests, exercise desktop workflows, resolve failures and compare end-to-end performance |

Next, implement search and filtering in the desktop view. Keep all tests in the background and use the isolated Windows desktop launcher for GUI automation.
Use disposable fixture trees for write operations. Measure startup, large folder
navigation, interactive latency, memory, search and file operations on identical
fixtures and hardware. Repeat after optimization and publish the measurements
with build versions, sample counts and failures. Filename timings alone cannot
establish desktop performance.

# Blood settings and localization

## Scope and rollout

Restore desktop preferences and translations from Rust `00edfa53`.
Reference `crates/app/src/settings.rs`, `prefs.rs`, `crates/lang/src/lib.rs`,
`crates/platform/src/locale.rs` and the eleven locale catalogs under
app, core and remote. Ship in the Blood desktop only. Keep the listing
CLI and benchmark output stable. No Rust build or runtime dependency.

1. Port the language registry, locale resolution and typed messages in
   Blood. Cover all current windows and dialogs, errors, count labels,
   keyboard hints and accessible names. Include the settings surface.
2. Add durable Windows settings for language and the listing defaults
   below. Enable writes only after fault tests and isolated profile tests.
3. Extend the same message and preference contracts as features land.
   Settings search, key remapping, layout customization, sessions, remote
   profiles, non-Windows storage and complete legacy profile migration
   remain tracked for parity. Do not silently import those values.

## Interaction

Provide Settings from the main toolbar and Ctrl+comma. Use an accessible
full-window form with a language picker, show hidden, hide dot names and
folder order defaults, reset draft, Save and Cancel. Escape cancels and
restores the originating control. Show the effective language and any
environment override. Reset edits only this draft. Preview the chosen
language in the form. Keep the current display language until commit.
Block competing modal actions and entry while a write or confirmation
is pending. Keep background reads and watch processing alive.

A successful save applies the language across the process and updates
listing defaults. Apply only changed default fields to all existing panes,
including saved tabs and reopen records. A toolbar toggle still overrides
that pane until the corresponding default changes. Split and duplicate inherit the
source view and override flags. Other new tabs, including background tabs,
use the defaults. Show hidden reveals dot names even when hide dot names
is enabled. Preserve paths, history, queries
and page where possible. Invalidate affected indexes and stale read
generations, refresh both visible panes and reconcile selections before
enabling writes. Drop obsolete generations. A failed refresh after commit
reports a pane error with Retry and cannot undo the save. Cancelling a
draft leaves reads for unchanged settings valid.

## Language contract

Support system plus zh-TW, zh-CN, en, ja, de, es, pt-BR, ru, fr, ko, th,
vi, it, pl, uk, sk and cs. Preserve the Rust setting identifiers, including
zh_tw and pt_br. Resolve ARKE_LANG first, then explicit preference, then
the OS UI locale, falling back to English. Follow the historical regional
mapping, including script before region for Chinese and pt-PT to pt-BR.
Unsupported override values resolve to English without changing storage.
Use the OS UI language API, independent of the filesystem locale.

Check in generated Blood data from a deterministic, offline catalog
conversion. Keep editable sources and required notices with the project
after Rust removal. Retain the original translations where meanings
match. Supply translated entries for Blood-specific controls. Enforce
unique IDs, complete language coverage, matching named placeholders and
the reference plural and access-key rules. Substitute values once. Never
translate, normalize or interpret paths, filenames, user text and search
syntax as message templates. Store message IDs and arguments across
worker boundaries so pending statuses can render in the active language.
Keep action IDs and test selectors independent of translated labels.
Verify CJK text shaping and fallback, longer labels, keyboard access,
zoom and assistive names. Record any toolkit limitations.

## Storage and concurrency

Windows uses a separate per-user `%LOCALAPPDATA%\ArkeBlood\settings.json`
during coexistence. Use the OS known folder, no current-directory fallback.
Never open, edit or delete the Rust roaming profile, session or credentials.
Rollback to Rust leaves that profile intact. Use a versioned UTF-8 JSON
object. Require integer version 1 and an unsigned 64-bit revision
starting at 1. Increment under lock for each change and refuse overflow.
Reserve revision 0 for absent storage. Optional fields are language
(`system`), show_hidden (false), hide_dotfiles (false) and folders
(`first`, `always_first` or `mixed`, default `first`). The two first
options both put folders first in the current ascending view. Preserve
the distinction for descending sort. Accept a UTF-8 BOM. Limit the file
to 256 KiB and 32 container levels. Missing file means defaults. A missing
optional field uses its default. Refuse malformed data, duplicate keys,
unknown stored languages, invalid enums or types and unsupported versions.
Keep the last valid values or defaults, show an error and disable writing.
Offer Retry after external repair or removal. Preserve unknown fields on a
compatible version. Store no history, paths or secrets.

A dedicated worker loads and saves without blocking UI or folder workers.
Render defaults before load. Disable editing until load completes. Mark
explicit pane overrides so late loads cannot undo user actions. No writes
on startup, Cancel or unchanged Save. Serialize cooperating processes
with a short-lived per-profile lock. Under lock recheck the loaded file's
identity, revision and bytes before writing. On conflict offer reload or
cancel. Use guarded local directory handles, reject links, aliases and
non-regular targets. Write a new exclusive sibling, flush, atomically
publish and clean up only the worker's own temporary file. Report errors,
including lock contention. Do not claim protection against an unrelated
editor racing the final replace. Other windows observe committed revisions
by worker checks every two seconds. Check identity and bytes as well as
revision to catch same-revision replacements and deletion. Treat confirmed
deletion as defaults. Apply the same rules for overrides as on local save.
Refresh clean drafts. Keep dirty drafts and block stale Save until the
user reloads or cancels. Defer applying changes during confirmations,
file operations, viewers and saves. Reread after these states end.

Atomic publication commits the change. Before publication, report errors
with Retry and retain the prior values. If publication status is uncertain,
reread before offering another save. Disable Cancel, Escape and repeated
Save while saving. Include lock acquisition through terminal acknowledgement
in the shutdown state machine in `blood/shutdown.blood`. Keep the UI live
and offer Stay or close after completion. On failure allow retry or explicit
discard. Never send the transfer Stop signal for a settings save.

## Verification

Run Windows builds, tests and benchmarks only on a private desktop.
Verify a fresh disposable profile before launching each executable,
including startup and delayed hosts. Use a test provider rooted at the
fixture and reject missing or unsafe test roots before UI or storage
access. For historical comparisons independently verify profile redirection
for the Rust process or skip that comparison and report why. A private
desktop alone does not isolate storage. Use English for existing automation.
Test language switching, restart and OS fallback with ARKE_LANG unset,
then exercise valid and invalid overrides. Fail unattended on unexpected
dialogs or bounded timeouts. Test failed isolation before any access.
Never use real user data. Include a no-Rust clean build, native tests and release and
delayed UI runs. Exercise all languages and placeholders, invalid locale
tags, repeated switches during reads, both split sides, inactive tabs,
reopen, reset and Cancel, close during save, restart, simultaneous
writers, malformed and future files, unknown fields, link substitution,
read-only storage, short writes and interrupted replacement. Compare
startup and input latency and peak memory with the prior Blood build.
Test startup overrides, new and duplicated panes, background tabs, both
folder-first values, stale replies, failure after commit, save during
external replacement, deletion, two-process conflict, overflow and every
parser limit at and beyond its boundary. Exercise close during lock wait,
publication and failure. Inspect failures and publish measurements.

Keep the remaining Settings panels, legacy migration and shared session
behavior open through final cutover. Verify all languages and supported
preferences on Windows x64 and ARM64, Linux (including hide_dotfiles
defaulting to true) and the historical web surface where applicable.
See the platform and packaging gates in `blood/MIGRATION.md`.

# Windows startup, memory and listing

## Windows recursive scans with accented names

Run `./test_background.ps1 -Suite SearchBaseline` once from this directory,
then `./test_background.ps1 -Suite SearchAccents`. Use the same Blood SDK
for both Blood revisions. The fixture has 32 folders with 128 empty files
each, named `résumé-note-000.txt` through `résumé-note-127.txt`. A process
submits 20 different queries, each returning 32 exact paths. All three
engines agree on membership and multiplicity. Each gets one warm-up and
six measurements, one per permutation. Values are median elapsed ms per
batch including startup, enumeration, matching, sorting and output.

| Query and mode | Rust 00edfa53 | Blood a11dd770 | Blood with accent matching and Windows enumeration |
| --- | ---: | ---: | ---: |
| ASCII suffix, fresh scans | 449.02 | 3623.69 | 339.52 |
| Full accented name, fresh scans | 350.69 | 3091.53 | 209.02 |
| ASCII suffix, build and reuse | 49.79 | 158.67 | 63.68 |
| Full accented name, build and reuse | 53.47 | 161.23 | 45.93 |

Avoiding Unicode lowercasing of already lowercase Latin names had little
effect and was dropped. Reading ordinary Windows entries with the existing
directory cursor reduced repeated scan time substantially. Preserve SDK
ordering before capping results. Discard partial enumeration and use the
SDK for special entries, links, conversion failures and errors. The test
driver checks identical output on hidden files, Unicode names and a
directory link where supported. Pinyin expansion also skips allocations
for names without Han characters.

Rust still led the ASCII suffix case on a reused index. Machine load
varied during the comparison. The new full-name fresh-scan samples
ranged from 151 to 319 ms. These are service measurements on one tree.
They exclude persistent indexes, UI latency and cold starts.

## Windows modification date search

From `blood`, run `./test_background.ps1 -Suite SearchBaseline` once
and then `./test_background.ps1 -Suite SearchDates`. The latter builds
the current Blood driver and its predecessor from Git `112ab4d6`.
The historical Rust service uses `00edfa53`. All three are release
executables. The fixture contains 4,096 empty files in 32 directories
under a Unicode path, with timestamps in July of 2000 through 2003.
Each process answers four queries. Broad filters return 1,024 paths per
year, and adding a filename narrows each result to 32. The driver checks
exact path membership and multiplicity, ignoring rank. Midyear stamps
avoid ambiguity between the reference clock and the machine offset.

Median wall time in milliseconds including process startup and output.
One warm-up per executable precedes six measured runs, one per possible
execution order. The index case builds a new in-memory name index for
the first query and reuses it for the other three.

| Four queries | Rust | Blood before | Blood batched |
| --- | ---: | ---: | ---: |
| Extension and year, fresh scans | 63.63 | 1014.80 | 113.60 |
| Extension and year, index | 67.85 | 1002.68 | 93.79 |
| Filename and year, fresh scans | 65.63 | 64.94 | 69.09 |
| Filename and year, index | 76.74 | 57.31 | 58.96 |

Blood previously called lstat on every matching candidate. After three
file candidates in a directory, Windows now reads up to 8,192 directory
entries for that query and keeps one directory's size and modification
times. Missing names and reparse points fall back to individual checks.
The persistent NTFS index still probes each match by handle. Enumeration
is a point-in-time observation and concurrent writes can change results.

Broad queries improved 8.9× and 10.7×. Rust still led on both. Narrow
queries took 4.15 and 1.65 ms longer than the previous Blood build.
The workstation was in use, and individual runs varied substantially.
These measurements exclude rendering and persistent index queries.

## Saved Windows folder index

Run `./test_background.ps1 -Suite IndexBaseline` once with Rust installed.
It builds the core from Git `00edfa53` with a temporary comparison
entry point, thin LTO and 16 codegen units. `-Suite IndexBench` runs the
release comparison on 100,000 empty files in 100 groups. `-Suite IndexMillion`
uses 1,000 groups. Neither command starts the Rust desktop or enumerates
drives. Each run creates a new index on the same synthetic tree, flushes
it, reopens it and searches for `needle` and then `needle07`. The harness
checks the exact set and multiplicity of returned paths. One in every
10,000 files matches the first query. One file matches the second.

Windows x64, December 31, 2026. Six pairs alternating launch order on a
machine in use. Each cell gives the median and maximum. Times are ms.

| 100,000 files | Rust | Blood initial |
|---|---:|---:|
| Build and flush | 264.383 / 282.181 | 150.225 / 167.410 |
| Open and first query | 5.869 / 8.465 | 219.740 / 243.601 |
| Refined query | 0.124 / 0.185 | 211.753 / 223.156 |
| Peak working set MiB | 13.217 / 13.652 | 11.150 / 11.172 |
| Saved MiB | 3.914 / 3.914 | 4.582 / 4.582 |

Both use one walker and one query thread. Rust uses a mapped index and
narrows the prior matched IDs. Blood streams and validates the snapshot
on each query and checks live access and identity for candidates. Blood's
open time alone excludes reading snapshot pages, so the table combines
open and first query per trial. Peak working set is sampled every 5 ms
across the process, including build. Disk sizes are logical bytes and
include Blood's location configuration. Build starts after enrollment.
These are warm filesystem measurements with fresh processes. They exclude
UI dispatch, watcher update latency, and machine restart. Query times
exceed the rollout threshold. Drive roots remain disabled.

### Reducing repeated validation

The first change skips joining parent paths, rechecking root syntax
and constructing identity records for nonmatching files. The second
also checks simple ASCII names for a mandatory search letter directly
in page memory. It still checks component validity. A damaged nonmatch
with a recomputed checksum must cause a cache miss. The full decoder
handles Unicode, reserved names, punctuation and all possible matches.

Two more batches on G used the same six-pair protocol. Each cell gives
median / maximum. The reference slowed substantially during the final
batch, so the change in absolute times between batches cannot isolate
the effect of the ASCII check.

| 100,000 files | Rust batch 2 | Blood skip joins | Rust batch 3 | Blood skip joins and ASCII check |
|---|---:|---:|---:|---:|
| Build and flush | 257.027 / 316.521 | 129.028 / 150.139 | 509.537 / 657.727 | 184.377 / 194.901 |
| Open and first query | 5.433 / 6.744 | 46.876 / 51.864 | 9.451 / 14.392 | 55.382 / 60.725 |
| Refined query | 0.104 / 0.154 | 40.127 / 43.544 | 0.272 / 0.357 | 37.397 / 38.333 |
| Peak working set MiB | 13.016 / 13.184 | 11.135 / 11.168 | 13.176 / 13.234 | 11.148 / 11.152 |

Saved sizes were unchanged. Both queries still exceed the rollout
threshold. The current reader rereads every block for refinement.

### Snapshot checksums

`-Suite IndexCompare` compares the Rust reference, Blood `507518bd`
and the current checkout with locked dependencies. It runs each of
the six launch orders once. This batch on G overlapped synthetic
file creation on C. The only application change since `507518bd`
was switching the native cache checksum from a bit loop to eight
table lookups per eight bytes. The private profile suite independently
compares each frame checksum with Python zlib.

| 100,000 files, median / maximum | Rust | Blood bit loop | Blood table |
|---|---:|---:|---:|
| Build and flush | 385.571 / 591.215 | 163.351 / 177.875 | 150.243 / 161.903 |
| Open and first query | 7.871 / 9.459 | 42.917 / 45.700 | 27.426 / 28.066 |
| Refined query | 0.190 / 0.242 | 32.784 / 35.453 | 16.069 / 20.714 |
| Peak working set MiB | 13.184 / 13.414 | 11.158 / 11.188 | 11.172 / 11.184 |

Saved sizes were unchanged. Both query medians still miss the rollout
threshold.

### One million files

The six-pair `IndexMillion` batch on C used Blood `507518bd` before
the table change and the same Rust reference. It generated a new
synthetic tree on C because G had limited free space. Compare within
this batch. Storage, load and directory depth affect timings.

| 1,000,000 files, median / maximum | Rust | Blood |
|---|---:|---:|
| Build and flush | 2259.740 / 3339.496 | 1817.194 / 3374.221 |
| Open and first query | 43.985 / 64.462 | 603.180 / 764.335 |
| Refined query | 0.268 / 0.509 | 307.430 / 446.453 |
| Peak working set MiB | 77.531 / 84.969 | 11.215 / 11.219 |
| Saved MiB | 39.133 / 39.133 | 45.818 / 45.818 |

Both programs returned the expected 100 and 1 matches on all runs.
The low Blood working set comes with repeated reads and a larger
snapshot. A single million-file tree with short names fits the current
60 MiB slot. This does not establish support for arbitrary drive sizes,
large match sets, or the interactive polling deadline.

## Settings and first accessible row

On December 31, 2026 the Windows x64 release harness below ran four
batches using the same 100,000-file selection workload. Both applications
received a fresh disposable English profile with default listing options
and ARKE_LANG=en. Blood `6143ec8d` predates the settings worker and
ignores the profile. Blood `d5b2a6d6` reads it after listing. Overlapped
denotes the change accompanying this table. It starts the read alongside
directory enumeration, defers applying the reply until safe and skips
a redraw when the settings have no visible effect.

Run `./test_background.ps1 -Suite SettingsBench` from the Blood package
for the older baseline or `-Suite SettingsOverlap` for the direct
comparison against `d5b2a6d6`. The current checkout supplies the second
executable. To repeat batches 1 and 2, use the same harness with the
application sources from `d5b2a6d6`. The lock files must match.

Each row reports median / nearest-rank p95. Startup runs from process
launch to the first accessible file. Startup and peak working set each
have six observations, so their p95 is the maximum. Each row pools 600
in-page key presses, 120 page crossings and 120 paging clicks after
discarding the warm-up pair. No measured outliers were discarded.

| Batch | Blood | Startup ms | Peak MiB | Down ms | Crossing ms | Click ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 6143ec8d | 245.89 / 396.22 | 135.74 / 136.47 | 17.05 / 35.17 | 37.61 / 71.61 | 57.99 / 104.13 |
| 1 | d5b2a6d6 | 298.37 / 402.90 | 136.85 / 138.21 | 16.82 / 75.14 | 37.63 / 70.98 | 56.73 / 71.72 |
| 2 | 6143ec8d | 274.13 / 478.81 | 134.56 / 135.46 | 17.22 / 50.81 | 38.15 / 66.27 | 63.34 / 124.82 |
| 2 | d5b2a6d6 | 314.38 / 394.16 | 136.67 / 137.73 | 17.39 / 38.14 | 39.73 / 77.06 | 67.74 / 112.90 |
| 3 | 6143ec8d | 292.24 / 571.15 | 135.45 / 136.18 | 16.98 / 48.37 | 43.26 / 113.93 | 66.46 / 131.77 |
| 3 | Overlapped | 368.76 / 511.85 | 134.22 / 135.57 | 16.95 / 127.81 | 37.25 / 176.78 | 59.08 / 145.08 |
| 4 | d5b2a6d6 | 502.06 / 801.70 | 136.92 / 137.48 | 19.78 / 58.00 | 51.93 / 86.22 | 67.71 / 366.18 |
| 4 | Overlapped | 341.90 / 589.75 | 134.45 / 135.03 | 17.91 / 50.73 | 47.92 / 102.69 | 69.04 / 156.59 |

Batch 4 compares the scheduling change directly. Startup was lower in
all six pairs. In order, the times in milliseconds were 469/325, 535/499,
337/311, 414/317, 608/359 and 802/590. The median fell 32% and median
peak memory fell 2.46 MiB. Crossing p95 increased by 16.47 ms and the
median click took 1.33 ms longer.

The PC was in use. Baseline startup varied substantially, and one click
on the earlier build in batch 4 took 6.16 seconds. In batch 3, in-page
p95 exceeded 100 ms. Its first measured process had a p95 of 220.69 ms
and the other five ranged from 18.23 to 25.85 ms. The high pooled tail
did not repeat in batch 4. Lower startup versus the immediately preceding
build does not establish parity with the earlier build without settings.
Repeat on a quiet machine before making a general speed claim. This
comparison measures Blood builds only. The Rust measurements below use
different instrumentation.

## Selection in a 100,000-file directory

On December 31, 2026, `./test_background.ps1 -Suite SelectionBench`
compared Windows x64 Blood 0.0.26 release builds on the same PC described
below. The driver created empty files named 00000.txt through 99999.txt,
used a private desktop and WARP, discarded a warm-up pair and alternated
build order over six more pairs. Each process loaded the folder, waited
500 ms after the first accessible row and exited after the interactions.

| Action | Samples per supported build | Earlier Blood `6bd82fd6`, median / p95 | Blood `a7f024f8`, median / p95 |
| --- | ---: | ---: | ---: |
| Down through the first page | 600 | unavailable | 16.98 / 34.18 ms |
| Alternate Down and Up between rows 100 and 101 | 120 | unavailable | 38.20 / 60.53 ms |
| Alternate Next and Previous clicks | 120 | 61.56 / 107.55 ms | 59.30 / 104.24 ms |
| Process peak working set | 6 | 137.66 / 138.93 MiB | 135.79 / 136.32 MiB |

Timings include window input and polling Windows UI Automation for the
expected accessible row. They exclude finding the click target and do
not measure exact presentation time. The longest in-page sample was
148.92 ms. The pooled p95 stayed under the 100 ms investigation threshold.
The earlier build supports only the paging buttons, so only those clicks
are matched. Peak memory includes the extra keyboard work on the new
build. The PC was in use and small differences can reflect normal variation.
Rust comparisons for other workloads follow separately.

## Startup and listing

December 30, 2026 on an AMD Ryzen 9 5950X, Windows x64 build 26300.
The PC was in use. These are medians from one paired batch of six measured
fresh processes per build after a warmup. The order rotated through all
six permutations. All three builds used the same directory for each size.
The driver checked the reported item count and rejected invalid timestamps.

| Workload | Rust | Blood before | Blood after |
| --- | ---: | ---: | ---: |
| 128 entries, first frame (ms) | 274.31 | 199.26 | 171.60 |
| 128 entries, full listing (ms) | 291.56 | 217.56 | 192.09 |
| 128 entries, peak working set (MiB) | 90.77 | 122.63 | 122.85 |
| 100,000 entries, first frame (ms) | 350.75 | 283.40 | 242.08 |
| 100,000 entries, full listing (ms) | 773.38 | 514.46 | 458.24 |
| 100,000 entries, peak working set (MiB) | 142.16 | 134.12 | 133.41 |
| Headless enumeration (ms) | 70.85 | 144.28 | 170.39 |
| Headless preparation and sort (ms) | 54.10 | 46.95 | 34.46 |
| Headless total (ms) | 124.95 | 189.84 | 205.49 |

The change bypasses wildcard matching for an all-files listing, reserves
space for items and uses ASCII folding only for ASCII names. The measured
preparation and sort phase dropped by 27%. The enumeration code was unchanged
and its median was higher, bringing total headless time up 8%. Rust was
faster at headless enumeration. Profiling filesystem reads is the next
step for that workload. Blood used about 32 MiB more at small-folder
startup and 9 MiB less at large-folder startup.

## Interpretation

* The clock starts immediately before process launch. Rust records its
  timestamps during frame construction. Blood records after the corresponding
  runner iteration with its post-presentation sleep disabled at those
  boundaries. Neither timestamp measures physical display latency.
  Blood also records when the complete listing reaches the UI thread.
* Both run on a private Windows desktop with software rendering requested.
  Each fresh process may benefit from warm OS caches. The driver polls
  the Windows process peak working set every 2 ms until exit, so a last
  peak could be missed. These are process working sets, including shared pages.
* The Blood desktop still has fewer features and presents one page at a time.
  The two Blood binaries also differ in ZIP support. The measurements do
  not isolate a language effect or establish equivalent UI functionality.
  In a separate earlier batch the 100,000-entry listing medians were
  499.89 ms for Rust and 352.60 ms for Blood before optimization. Timing
  variation is substantial. The first attempted Rust launch returned no
  report and was excluded. All measured launches used `--no-resident`.
* The 100,000-item headless measurement uses Rust's first direct listing
  and Blood's direct listing. Rust's subsequent nine service rounds are
  excluded. The stages divide work differently. Rust includes metadata
  in enumeration. Blood reads page details separately in the desktop.
  Blood checks the sorted order outside the timing interval. The paired
  benchmark checks counts, not equivalence of every Windows locale key.
* Input response, scrolling, hardware rendering, full search, transfers
  and other platforms still need paired desktop measurements.

## Reproduction

Use a regular full Git checkout on Windows x64 with the Blood 0.0.26 SDK,
Clang 20.1.8, Visual Studio 2022 C++ tools, Python and the historical
Rust 1.100.0 toolchain. The latter is only for building the reference.
The runner uses `git archive` at `00edfa5389300ec144a1b2aa86dfda242087c554`
and a locked release build of `arke-app` with thin LTO, 16 codegen units
and two build jobs, matching the Rust performance workflow's profile.
It caches the reference in `.git/arke-baseline-00edfa53/target/release/arke.exe`.
The actual measurement used those commands on a private desktop before
they were packaged as the RustBaseline suite.

From `blood`, run `./test_background.ps1 -Suite RustBaseline` once if
the reference is absent. Run `./test_background.ps1 -Suite StartupBench`
for a paired Rust and Blood comparison. The driver creates mixed-case,
numbered empty files and one directory in every ten entries following
the Rust fixture. It removes its disposable fixture after each size.

For the three-way comparison, build the earlier Blood benchmark at
`44694637` with `./test_background.ps1 -Suite StartupSmoke` and preserve
the resulting `startup_bench.exe` as `blood/startup_before.exe` in the
current checkout. Set `$env:ARKE_COMPARE_STARTUP='1'` for StartupBench.
Use only trusted locally built binaries.

## Paired samples

The columns are item count, executable, metric, median and six samples.
`arke.exe` is the Rust reference. `startup_before.exe` and
`startup_bench.exe` are the earlier and updated Blood builds.

```text
128 arke.exe frame_ms 274.31 [237.48, 254.93, 321.21, 325.09, 293.68, 227.09]
128 arke.exe listing_ms 291.56 [258.38, 269.53, 347.11, 340.89, 313.58, 239.29]
128 arke.exe peak_MiB 90.77 [89.79, 90.86, 90.79, 89.54, 91.32, 90.76]
128 startup_before.exe frame_ms 199.26 [171.59, 177.66, 226.27, 248.25, 220.87, 148.25]
128 startup_before.exe listing_ms 217.56 [189.17, 196.4, 243.36, 265.87, 238.72, 166.15]
128 startup_before.exe peak_MiB 122.63 [122.84, 122.52, 122.97, 122.37, 122.74, 121.9]
128 startup_before.exe ready_ms 199.28 [171.6, 177.68, 226.3, 248.27, 220.89, 148.26]
128 startup_bench.exe frame_ms 171.60 [143.95, 186.66, 227.34, 208.01, 153.62, 156.54]
128 startup_bench.exe listing_ms 192.09 [160.46, 206.36, 257.4, 225.68, 171.3, 177.82]
128 startup_bench.exe peak_MiB 122.85 [120.71, 122.76, 122.94, 122.95, 123.02, 122.7]
128 startup_bench.exe ready_ms 171.61 [143.97, 186.66, 227.37, 208.02, 153.63, 156.55]
100000 arke.exe frame_ms 350.75 [350.83, 381.14, 274.2, 415.51, 350.66, 302.5]
100000 arke.exe listing_ms 773.38 [1140.73, 706.94, 536.5, 839.81, 1031.36, 643.4]
100000 arke.exe peak_MiB 142.16 [159.21, 139.43, 142.77, 157.22, 137.43, 141.55]
100000 startup_before.exe frame_ms 283.40 [195.66, 315.51, 230.74, 313.08, 387.58, 253.71]
100000 startup_before.exe listing_ms 514.46 [384.67, 532.97, 498.12, 530.56, 645.74, 498.36]
100000 startup_before.exe peak_MiB 134.12 [134.59, 134.73, 133.96, 133.95, 133.56, 134.29]
100000 startup_before.exe ready_ms 491.66 [345.32, 515.38, 464.09, 501.57, 628.21, 481.76]
100000 startup_bench.exe frame_ms 242.08 [206.55, 374.01, 231.96, 255.31, 243.95, 240.22]
100000 startup_bench.exe listing_ms 458.24 [407.74, 857.93, 428.71, 507.27, 478.22, 438.27]
100000 startup_bench.exe peak_MiB 133.41 [133.54, 134.1, 133.01, 133.49, 133.25, 133.33]
100000 startup_bench.exe ready_ms 439.22 [389.66, 821.8, 396.5, 472.09, 460.5, 417.94]
100000 arke.exe enumerate_ms 70.85 [72.3, 61.4, 63.1, 69.4, 89.1, 99.1]
100000 arke.exe prepare_sort_ms 54.10 [52.0, 48.6, 44.3, 56.2, 80.2, 80.5]
100000 arke.exe total_ms 124.95 [124.3, 110.0, 107.4, 125.6, 169.3, 179.6]
100000 startup_before.exe enumerate_ms 144.28 [256.52, 101.09, 145.99, 129.36, 142.56, 195.68]
100000 startup_before.exe prepare_sort_ms 46.95 [71.76, 34.58, 49.49, 44.42, 41.64, 66.13]
100000 startup_before.exe total_ms 189.84 [328.28, 135.67, 195.48, 173.78, 184.2, 261.81]
100000 startup_bench.exe enumerate_ms 170.39 [180.92, 130.7, 120.43, 159.87, 199.04, 195.89]
100000 startup_bench.exe prepare_sort_ms 34.46 [33.5, 25.62, 35.41, 36.69, 39.72, 32.78]
100000 startup_bench.exe total_ms 205.49 [214.43, 156.32, 155.84, 196.56, 238.76, 228.66]
```

## UI thread responsiveness during loading

A second experiment compared the same historical Rust executable with
Blood at `fe6abedd` and the subsequent event loop change. Both Blood
versions include the listing optimization above. The new loop bounds
the wait for a worker reply to 8 ms during reads and 250 ms when idle.
It no longer sends synthetic redraw messages while waiting for directory
results. Transfer and editor progress still use a timer.

Use `./test_background.ps1 -Suite ResponseBench` in a non-elevated
shell. For the three-way comparison use the earlier Blood binary from
`fe6abedd` as `startup_before.exe` and set `ARKE_COMPARE_STARTUP=1`.
Repeat with `StartupBench` to measure startup without probing. The two
experiments used separate fixtures and six measured processes per build
after a warmup. Compare columns within a run because this PC was in use.

| Median across processes | Rust | Blood before | Blood after |
| --- | ---: | ---: | ---: |
| Median WM_NULL round trip, ms | 1.80 | 7.11 | 0.11 |
| Worst WM_NULL round trip, ms | 23.08 | 12.86 | 0.43 |
| Messages sampled per process | 12.5 | 10 | 9 |
| 128 entries, full listing, ms | 216.69 | 154.72 | 163.45 |
| 128 entries, peak working set, MiB | 90.01 | 122.72 | 123.05 |
| 100,000 entries, full listing, ms | 376.00 | 252.41 | 231.69 |
| 100,000 entries, peak working set, MiB | 138.03 | 133.64 | 130.78 |
| 100,000 entries, headless listing, ms | 115.45 | 163.09 | 163.94 |

The probe targets only a visible top-level window owned by the launched
process on the private desktop. It sends WM_NULL with a one-second timeout
at least 5 ms after the preceding reply. Only calls begun between the first
frame and the first full listing count. A missing or timed-out series
fails the run for a nonempty interval. When the listing appears in the
first frame, the probe reports zero messages and excludes that launch
from latency statistics. The two programs timestamp frames at different points as
described above. Message dispatch is a proxy for UI-thread availability.
Actual input, scrolling and repaint delays remain unmeasured. Sample
counts differ because load intervals and reply times differ. The worst
sample in any updated Blood run was 0.64 ms. Small-folder startup rose
8.73 ms and working set remained higher than Rust.

### Response samples

```text
100000 arke.exe messages 12.50 [12, 22, 11, 13, 14, 10]
100000 arke.exe median_ms 1.80 [1.6, 4.21, 0.6, 1.99, 0.36, 2.32]
100000 arke.exe worst_ms 23.08 [19.93, 48.77, 18.55, 26.66, 26.22, 19.9]
100000 startup_before.exe messages 10.00 [10, 9, 10, 11, 12, 8]
100000 startup_before.exe median_ms 7.11 [6.27, 6.96, 7.26, 9.89, 4.2, 9.19]
100000 startup_before.exe worst_ms 12.86 [12.15, 12.87, 16.37, 14.18, 9.75, 12.85]
100000 startup_bench.exe messages 9.00 [9, 9, 7, 9, 10, 8]
100000 startup_bench.exe median_ms 0.11 [0.12, 0.08, 0.12, 0.14, 0.1, 0.1]
100000 startup_bench.exe worst_ms 0.43 [0.59, 0.36, 0.28, 0.5, 0.64, 0.15]
```

### Separate unprobed samples

```text
128 arke.exe frame_ms 201.89 [204.69, 199.08, 193.93, 294.49, 189.79, 212.93]
128 arke.exe listing_ms 216.69 [219.79, 213.58, 211.23, 310.39, 202.59, 240.23]
128 arke.exe peak_MiB 90.01 [89.7, 90.32, 90.87, 89.12, 88.0, 91.2]
128 startup_before.exe frame_ms 137.99 [154.47, 176.34, 140.98, 134.99, 131.77, 131.22]
128 startup_before.exe listing_ms 154.72 [171.65, 193.76, 157.78, 151.66, 149.09, 148.59]
128 startup_before.exe peak_MiB 122.72 [122.97, 122.39, 121.59, 123.25, 122.47, 123.42]
128 startup_before.exe ready_ms 138.00 [154.48, 176.36, 141.0, 135.0, 131.77, 131.23]
128 startup_bench.exe frame_ms 146.67 [163.25, 162.18, 147.55, 145.8, 131.22, 137.93]
128 startup_bench.exe listing_ms 163.45 [181.69, 179.56, 164.7, 162.2, 147.59, 154.75]
128 startup_bench.exe peak_MiB 123.05 [121.59, 123.32, 122.93, 123.18, 122.56, 123.29]
128 startup_bench.exe ready_ms 146.68 [163.27, 162.19, 147.56, 145.81, 131.23, 137.94]
100000 arke.exe frame_ms 185.82 [192.06, 179.31, 184.52, 187.11, 174.21, 187.28]
100000 arke.exe listing_ms 376.00 [394.86, 360.61, 375.22, 386.81, 361.61, 376.78]
100000 arke.exe peak_MiB 138.03 [137.88, 138.09, 142.19, 138.29, 137.83, 137.96]
100000 startup_before.exe frame_ms 139.42 [146.08, 138.92, 127.41, 166.03, 139.93, 132.29]
100000 startup_before.exe listing_ms 252.41 [246.18, 255.79, 244.43, 299.35, 273.3, 249.04]
100000 startup_before.exe peak_MiB 133.64 [133.57, 133.71, 133.59, 133.69, 133.39, 133.69]
100000 startup_before.exe ready_ms 235.28 [229.24, 238.67, 227.32, 282.12, 256.13, 231.89]
100000 startup_bench.exe frame_ms 138.01 [123.74, 143.64, 140.28, 134.64, 135.74, 143.27]
100000 startup_bench.exe listing_ms 231.69 [228.32, 240.3, 257.16, 223.85, 231.4, 231.97]
100000 startup_bench.exe peak_MiB 130.78 [130.52, 130.86, 130.71, 130.93, 130.83, 130.72]
100000 startup_bench.exe ready_ms 226.54 [223.78, 235.97, 250.51, 219.5, 226.93, 226.14]
100000 arke.exe enumerate_ms 58.10 [56.1, 64.5, 60.1, 53.5, 54.0, 83.8]
100000 arke.exe prepare_sort_ms 57.35 [59.6, 64.9, 55.1, 45.1, 52.5, 90.9]
100000 arke.exe total_ms 115.45 [115.7, 129.4, 115.2, 98.6, 106.5, 174.7]
100000 startup_before.exe enumerate_ms 134.03 [180.83, 133.49, 131.47, 133.74, 134.32, 150.82]
100000 startup_before.exe prepare_sort_ms 28.17 [29.11, 27.23, 22.79, 31.72, 23.83, 35.78]
100000 startup_before.exe total_ms 163.09 [209.95, 160.72, 154.26, 165.46, 158.15, 186.61]
100000 startup_bench.exe enumerate_ms 139.26 [168.52, 155.31, 135.71, 134.02, 138.55, 139.98]
100000 startup_bench.exe prepare_sort_ms 24.67 [31.94, 35.02, 23.05, 21.88, 24.3, 25.05]
100000 startup_bench.exe total_ms 163.94 [200.47, 190.32, 158.75, 155.9, 162.84, 165.03]
```

## Reusing enumerated names in Blood

Run `./test_background.ps1 -Suite ListingBench` at `c13373d3` from blood with the
historical Rust release from RustBaseline, the locked Blood packages
and the Git history for `db2d0c1a`. The two Blood builds use the same
compiler and lockfile. The new path moves names from the owned directory
entries into the listing. Filtering a borrowed slice still copies names.
Enumeration and the natural comparator are unchanged.

Two sessions each used 100,000 entries, one warm-up per build and mode,
then six measured rounds with rotated order. The private desktop runner
used a disposable TEMP and TMP on G: (local NTFS) because of limited
space on C:. The Windows PC was in use. A verification pass compared
every sorted name, kind and hidden flag to the borrowed implementation
before timing. The separate Comparison suite matched 19,611 Rust sort
cases and 140,400 wildcard pairs. It exercises the fallback comparator,
without proving Windows locale ordering.

| Median of 12 | Rust 00edfa53 | Blood db2d0c1a | Blood owned names |
| --- | ---: | ---: | ---: |
| Headless enumeration, ms | 48.20 | 35.49 | 34.75 |
| Preparation and sorting, ms | 70.05 | 31.84 | 29.45 |
| Headless total, ms | 117.45 | 67.39 | 64.69 |
| First frame, ms | — | 276.86 | 274.79 |
| First desktop listing, ms | — | 309.63 | 339.39 |
| Peak desktop working set, MiB | — | 130.04 | 128.46 |

Pooled medians use the reported samples rounded to hundredths.
Preparation fell about 7.5% and total headless time about 4%.
Both sessions saved roughly 1.5 MiB at peak. Desktop results varied.
Session medians moved from 541.13 to 392.09 ms and from 274.94 to
283.54 ms. The pooled listing median rose 9.6%. A desktop speedup
has not been established. Rust ran only in headless list mode here.
Rust includes metadata during enumeration and Blood loads details for
visible rows separately. Earlier runs on a different fixture location
showed faster Rust enumeration. Avoid extrapolating across drives.

A discarded NTFS batch reader matched all 100,000 rows but raised median
enumeration from 35.00 to 47.68 ms over six rounds on G:. The production
path continues to use Blood's filesystem service.

<details>
<summary>Measurements in trial order, six per session</summary>

```text
arke.exe enumerate_ms 52.6, 48.3, 46.1, 92, 45, 53.9 | 46.8, 46.2, 38.6, 53, 51.9, 48.1
arke.exe prepare_sort_ms 84.9, 73.6, 75.9, 118.3, 73.6, 102.1 | 66.5, 51.9, 52.6, 63.3, 64.2, 48.4
arke.exe total_ms 137.5, 121.9, 122, 210.3, 118.6, 156 | 113.3, 98.1, 91.2, 116.3, 116.1, 96.5
before.exe enumerate_ms 40.6, 34.11, 34.48, 40.74, 36.5, 37.92 | 32.16, 24.29, 38.07, 28.92, 36.96, 25.67
before.exe prepare_sort_ms 45.86, 32.48, 46.23, 74.97, 41.4, 30.27 | 27.58, 19.96, 28.25, 23.58, 32.37, 31.31
before.exe total_ms 86.46, 66.59, 80.71, 115.7, 77.89, 68.18 | 59.74, 44.25, 66.33, 52.5, 69.33, 56.97
current.exe enumerate_ms 33.25, 34.93, 37.21, 40.44, 45.75, 54.77 | 34.57, 26.84, 31.3, 36.4, 30.62, 29.52
current.exe prepare_sort_ms 19.35, 29.57, 33.82, 40.65, 80.39, 30.87 | 30.31, 27.14, 27.1, 29.32, 25.27, 27.37
current.exe total_ms 52.6, 64.5, 71.03, 81.09, 126.14, 85.63 | 64.87, 53.98, 58.39, 65.73, 55.89, 56.89
before.exe frame_ms 600.82, 411.36, 565.65, 308.37, 212.43, 545.64 | 247.57, 263.29, 288.4, 265.31, 178.11, 264.82
before.exe listing_ms 721.2, 520.56, 584.59, 322.58, 230.24, 561.7 | 264.04, 271.52, 296.68, 278.35, 187.94, 376.5
before.exe peak_MiB 130.37, 129.52, 130.48, 128.04, 128.15, 130.56 | 129.83, 130.07, 130.14, 130.01, 128.43, 130.36
before.exe ready_ms 600.85, 411.38, 565.71, 308.39, 212.45, 545.67 | 247.58, 263.3, 288.41, 265.33, 178.12, 264.84
current.exe frame_ms 602.76, 383.77, 309.49, 276.73, 265.99, 272.84 | 568.73, 283.44, 251.55, 260.7, 271.03, 174.06
current.exe listing_ms 726.44, 401.57, 429.08, 296.17, 382.61, 285.12 | 589.47, 295.62, 264.23, 271.46, 383.87, 184.7
current.exe peak_MiB 128.7, 128.18, 128.71, 128.21, 128.34, 128.52 | 128.95, 128.62, 128.74, 128.39, 128.35, 126.95
current.exe ready_ms 602.79, 383.8, 309.52, 276.75, 266, 272.86 | 568.74, 283.46, 251.57, 260.71, 271.05, 174.08
```

</details>

## Drawing ready listings in the first frame

In six instrumented launches of the previous startup sequence with 100,000
entries, the worker finished before the first frame every time. The median
read took 72.69 ms. Results waited another 332.60 ms before the UI consumed
them. The desktop now starts the read, creates the native window and checks
for replies before drawing. It never waits for the read. A slower read still
uses the loading view. Check this ordering when upgrading Blood because it
uses the pinned Runner's shell and window reconciliation step directly.

Run `./test_background.ps1 -Suite FirstFrame` with full Git history.
It builds release startup hosts from `d8557a55` and the working tree,
checks entry counts and timestamp order, and alternates launch order on
the private Windows desktop with WARP. Each of two sessions used a new
fixture per size on G:, one warmup pair and 12 measured pairs. These are
pooled medians of 24 samples per cell, rounded from the recorded values.

| Entries | Blood version | First frame ms | First listing ms | Gap ms | Peak working set MiB |
| ---: | --- | ---: | ---: | ---: | ---: |
| 128 | d8557a55 | 283.39 | 317.13 | 20.22 | 123.51 |
| 128 | Updated | 280.67 | 280.67 | 0 | 121.46 |
| 100,000 | d8557a55 | 282.47 | 305.60 | 13.06 | 128.54 |
| 100,000 | Updated | 290.31 | 290.31 | 0 | 126.23 |

The gap is the median of individual differences. All 48 updated launches
displayed the listing in frame one. The larger folder's first frame took
7.84 ms longer at the median. Large-folder listing medians varied widely
across sessions (594.40 to 546.67 ms in the first and 290.52 to 268.53 ms
in the second). Background activity and software rendering limit conclusions
about elapsed time. These results compare two Blood versions only.

<details>
<summary>Individual measurements in launch order, 12 per line per session</summary>

```text
Session 1
128 before.exe frame_ms [293.69, 306.43, 314.27, 277.21, 293.16, 269.73, 287.95, 282.61, 284.17, 194.34, 293.05, 277.42]
128 before.exe listing_ms [304.06, 316.58, 323.33, 285.73, 317.68, 389.85, 298.16, 395.81, 399.31, 215.04, 302.79, 288.45]
128 before.exe peak_MiB [123.51, 123.67, 123.59, 123.5, 123.45, 123.36, 123.58, 123.81, 123.54, 121.75, 123.34, 123.39]
128 before.exe after_frame_ms [10.37, 10.15, 9.06, 8.52, 24.52, 120.12, 10.21, 113.2, 115.14, 20.7, 9.73, 11.03]
128 current.exe frame_ms [286.41, 277.33, 294.27, 284.01, 275.38, 188.66, 239.87, 202.27, 566.54, 273.41, 289.04, 589.03]
128 current.exe listing_ms [286.41, 277.33, 294.27, 284.01, 275.38, 188.66, 239.87, 202.27, 566.54, 273.41, 289.04, 589.03]
128 current.exe peak_MiB [121.46, 121.45, 121.09, 121.86, 121.77, 116.48, 121.62, 118.53, 121.69, 121.12, 121.09, 122.25]
128 current.exe after_frame_ms [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
128 current.exe worker_ms [4.3, 5.71, 5.88, 4.86, 5.56, 7.02, 7.02, 5.38, 4.15, 4.94, 5.55, 5.81]
128 current.exe handoff_ms [84.07, 98.16, 83.55, 94.74, 88.99, 87.03, 80.8, 89.56, 87.78, 84.84, 76.29, 90.05]
100000 before.exe frame_ms [265.64, 152.07, 281.38, 591.8, 605.01, 288.68, 573.59, 607.14, 323.01, 1136.95, 601.1, 600.2]
100000 before.exe listing_ms [383.44, 165.71, 292.28, 605.38, 618.26, 409.78, 583.41, 619.84, 437.87, 1252.11, 621.3, 610.33]
100000 before.exe peak_MiB [128.49, 126.65, 128.44, 129.05, 129.02, 128.75, 129.03, 128.91, 128.21, 127.88, 129.09, 128.92]
100000 before.exe after_frame_ms [117.79, 13.65, 10.91, 13.58, 13.25, 121.09, 9.82, 12.71, 114.85, 115.16, 20.2, 10.12]
100000 current.exe frame_ms [275.85, 589.79, 280.74, 590.39, 606.46, 503.55, 300.82, 615.66, 605.41, 401.61, 307.49, 589.94]
100000 current.exe listing_ms [275.85, 589.79, 280.74, 590.39, 606.46, 503.55, 300.82, 615.66, 605.41, 401.61, 307.49, 589.94]
100000 current.exe peak_MiB [126.16, 126.94, 126.03, 126.83, 126.68, 126.27, 126.45, 126.42, 126.47, 126.09, 126.42, 127.11]
100000 current.exe after_frame_ms [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
100000 current.exe worker_ms [59.24, 66.43, 74.37, 61.63, 69.53, 79.39, 75.8, 69.35, 69.05, 72.8, 55.26, 72.24]
100000 current.exe handoff_ms [23.23, 18.04, 15.71, 37.35, 21.26, 37.13, 25.08, 24.86, 27.06, 22.79, 48.55, 21.86]

Session 2
128 before.exe frame_ms [592.15, 259.27, 306.02, 177.18, 285.35, 172.33, 276.01, 200.18, 275.7, 570.1, 270.21, 315.18]
128 before.exe listing_ms [611.88, 367.66, 420.54, 187.44, 400.09, 195.68, 391.29, 224.19, 298.12, 581.36, 282.58, 323.99]
128 before.exe peak_MiB [123.99, 123.92, 123.75, 120.0, 123.72, 120.78, 123.51, 120.74, 123.51, 123.8, 123.6, 123.43]
128 before.exe after_frame_ms [19.73, 108.39, 114.52, 10.26, 114.73, 23.36, 115.29, 24.01, 22.42, 11.26, 12.36, 8.81]
128 current.exe frame_ms [292.68, 176.23, 578.72, 230.4, 339.72, 227.13, 321.69, 540.27, 264.38, 257.66, 295.89, 273.31]
128 current.exe listing_ms [292.68, 176.23, 578.72, 230.4, 339.72, 227.13, 321.69, 540.27, 264.38, 257.66, 295.89, 273.31]
128 current.exe peak_MiB [121.43, 118.74, 122.5, 121.68, 121.48, 121.55, 121.21, 122.16, 121.2, 121.27, 121.7, 121.34]
128 current.exe after_frame_ms [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
128 current.exe worker_ms [4.11, 6.05, 4.93, 6.28, 7.31, 8.56, 7.96, 7.96, 6.85, 5.28, 6.35, 6.47]
128 current.exe handoff_ms [93.88, 77.37, 80.56, 84.32, 103.26, 78.7, 117.48, 76.76, 80.53, 84.2, 96.98, 82.29]
100000 before.exe frame_ms [262.93, 249.25, 282.47, 280.99, 295.4, 280.17, 282.47, 261.08, 289.93, 262.76, 280.22, 260.82]
100000 before.exe listing_ms [277.96, 261.72, 304.68, 290.17, 306.52, 288.48, 290.86, 275.38, 301.44, 375.21, 293.09, 273.11]
100000 before.exe peak_MiB [128.61, 128.61, 128.52, 128.55, 128.27, 128.59, 128.39, 128.23, 128.48, 128.61, 128.42, 128.43]
100000 before.exe after_frame_ms [15.02, 12.47, 22.21, 9.18, 11.12, 8.31, 8.39, 14.3, 11.51, 112.45, 12.87, 12.29]
100000 current.exe frame_ms [580.47, 278.51, 269.57, 267.49, 246.78, 263.93, 260.69, 299.87, 274.41, 182.24, 230.28, 276.15]
100000 current.exe listing_ms [580.47, 278.51, 269.57, 267.49, 246.78, 263.93, 260.69, 299.87, 274.41, 182.24, 230.28, 276.15]
100000 current.exe peak_MiB [126.77, 125.73, 125.98, 126.1, 125.9, 125.79, 126.39, 126.18, 126.09, 120.95, 126.27, 125.89]
100000 current.exe after_frame_ms [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
100000 current.exe worker_ms [57.23, 88.29, 66.57, 60.3, 66.48, 67.93, 83.73, 66.36, 92.51, 68.01, 76.74, 78.19]
100000 current.exe handoff_ms [29.7, 28.01, 40.93, 25.74, 17.6, 21.83, 13.08, 28.78, 18.43, 20.96, 19.41, 13.07]
```

</details>

## Direct tab input with 20 tabs

Run `./test_background.ps1 -Suite WorkspaceBench` in blood with the
baseline commit available. Three sessions each rotated three release
configurations over six measured rounds after one warm-up per configuration.
Before uses Blood `f5d6fc86`, current uses application code at `7200b562`.
All used WARP on a private Windows desktop while the machine was in use.
Each process opens 20 tabs. Tab 19 has 127 files and a subfolder.
Tab 20 opens that subfolder containing 128 distinct files.

| Median of 18 | Before | Current single | Current split |
| --- | ---: | ---: | ---: |
| Click to target listing accessible, ms | 34.56 | 33.96 | 48.16 |
| Peak working set through activation, MiB | 126.97 | 127.50 | 128.91 |
| Launch to first accessible row, ms | 651.16 | 635.54 | 737.06 |

The driver resolves coordinates before timing, sends mouse messages to
the private window and polls for the active tab and a target-only filename
in every visible pane. The interval includes accessibility queries and
10 ms polling delays. Exact pixel presentation and hardware input latency
remain unknown. The two-second Invoke results below used a different
driver and workload. The timing change cannot establish an app speedup.
Split added 14.20 ms and 1.41 MiB over current single. Single remained
within the design thresholds overall. The worst split sample was 168.22 ms.

Startup precedes all tab or split operations. The first session showed
400.78 vs 561.08 ms to an accessible row. The second showed 581.46 vs
549.52 and the third 667.91 vs 672.98. To check for a startup regression,
`-Suite WorkspaceStartup` uses each revision's instrumented release entry
with 128 items, one warm-up and 12 alternating paired trials. Median
launch to first frame was 304.44 vs 294.66 ms, launch to first listing
320.45 vs 308.54 ms, peak 123.29 vs 123.38 MiB. The initial difference
did not repeat consistently. The two startup methods observe different
events. The Rust tab comparison remains open.

<details>
<summary>Direct input observations including warm-up round zero</summary>

```csv
session,variant,round,launch_ms,activation_ms,peak_MiB
1,before,0,298.69,27.19,127.25
1,single,0,326.67,29.46,127.39
1,split,0,457.81,36.2,129.3
1,single,1,419.79,56.23,127.88
1,split,1,891.68,51.51,128.98
1,before,1,251.22,16.68,127.62
1,split,2,756.21,50.28,128.73
1,before,2,279.89,46.2,126.72
1,single,2,492.41,31.68,127.92
1,before,3,753.29,34.32,126.84
1,single,3,463.55,30,127.32
1,split,3,264.57,35.45,129.98
1,single,4,629.74,34.55,127.12
1,split,4,671.4,41.03,128.93
1,before,4,657.73,43.42,126.93
1,split,5,749.7,43.42,128.52
1,before,5,404.97,31,127.48
1,single,5,641.34,30.01,127.95
1,before,6,396.59,37.47,126.51
1,single,6,742.21,42.61,126.68
1,split,6,380.59,48.08,128.3
2,before,0,327.07,32.77,127.06
2,single,0,370.51,38.03,126.59
2,split,0,813.44,57.34,128.35
2,single,1,734.83,33.37,127.96
2,split,1,771.24,51.64,128.52
2,before,1,432.17,32.33,127.6
2,split,2,428.49,37.91,130.29
2,before,2,701.3,39.2,126.96
2,single,2,751.91,38.75,127.11
2,before,3,764.94,103.16,126.92
2,single,3,375.32,29.67,127.71
2,split,3,421.27,168.22,129.61
2,single,4,231.06,39.71,126.93
2,split,4,483.79,35.4,129.3
2,before,4,204.89,29.99,127.92
2,split,5,383.05,36.89,129.39
2,before,5,692.98,59.92,126.98
2,single,5,723.72,29.07,128.38
2,before,6,469.93,29.72,127.62
2,single,6,369.01,29.62,127.7
2,split,6,773.28,52.92,128.64
3,before,0,384.4,28.89,128.38
3,single,0,690.65,30.47,126.96
3,split,0,733.51,48.97,128.79
3,single,1,342.09,29.85,127.96
3,split,1,449.99,36.9,128.99
3,before,1,651.1,33.52,127.11
3,split,2,732.53,51.26,128.71
3,before,2,651.22,34.8,126.91
3,single,2,670.08,48.83,127.3
3,before,3,684.6,31.11,127.02
3,single,3,675.88,44.87,127.08
3,split,3,793.07,46.86,128.89
3,single,4,811.48,47.6,126.87
3,split,4,789.23,60.06,129.66
3,before,4,832.77,46.03,126.95
3,split,5,741.58,65.71,128.49
3,before,5,270.83,29,127.92
3,single,5,452.99,29.51,127.68
3,before,6,702.58,37.3,126.64
3,single,6,771.59,39.41,126.88
3,split,6,763.25,48.24,128.64
```

</details>

## Window activation and footprint with 20 tabs

These earlier observations used `-Suite WorkspaceBench` at `c182f6bc`
after fetching the locked packages. The runner compares release builds
from the current sources and the single-pane revision `f5d6fc86` using
identical package locks and software rendering on a private Windows
desktop. The measurements below used `b2b4b962` for the current build.
The session warmed up each variant once, then rotated the launch order
over six rounds. Each fresh process opened the same 128 empty files in
20 tabs. The last tab was split only in the split trial.

| Median | Before | Current single | Current split |
| --- | ---: | ---: | ---: |
| Launch to first accessible row, ms | 841.76 | 782.60 | 598.535 |
| Activate tab 20 from tab 19, ms | 2054.27 | 2048.16 | 2054.455 |
| Peak working set through activation, MiB | 126.53 | 126.595 | 128.245 |

Startup is measured before opening additional tabs or splitting. Its
variation across identical launches is substantial. Activation includes
UI Automation invocation and observing the target tab label and first
row in each visible list. All tabs use the same path. The observation
does not identify the exact frame that displayed the new listing.
Times cluster near two seconds even on the earlier release, so the
experiment cannot isolate small differences in input-to-render latency.
The medians did not exceed the design's single-pane regression thresholds.
The split trial added 1.65 MiB to median peak working set compared with
the new single-pane configuration. The user was working on the machine.
The Rust comparison above covers startup and browsing. A comparable
historical Rust tab activation measurement is outstanding.

Raw observations follow. Round zero is warm-up.

```csv
round,variant,launch_ms,activation_ms,peak_MiB
0,before,608.13,2051.46,126.47
0,single,304.47,2062.08,127.05
0,split,251.78,2078.98,127.82
1,single,363.53,2045.65,126.49
1,split,340.74,2061.94,127.75
1,before,939.43,2054.95,126.82
2,split,855.27,2056.46,128.28
2,before,835.42,2049.94,126.49
2,single,870.15,2045.24,126.46
3,before,875.17,2060.19,126.27
3,single,1096.3,2059.91,126.65
3,split,1219,2052.45,128.26
4,single,455.39,2043.89,127.55
4,split,597.33,2047.52,128.64
4,before,324.19,2053.59,126.57
5,split,599.74,2047.29,128.23
5,before,776.94,2058.34,126.36
5,single,856.95,2059.14,126.54
6,before,848.1,2039.81,126.81
6,single,708.25,2050.67,126.8
6,split,329.2,2068.71,127.96
```

## Windows checked pane transfers

Run `./test_background.ps1 -Suite TransferBaseline` once from this directory
in a full Git checkout with the Rust toolchain. This builds a disposable
driver against the locked platform crate at `00edfa53` (release, thin LTO,
16 codegen units, rustc 1.100.0). The retained executable lives under
`.git/arke-baseline-00edfa53/target/release/transfer.exe`. The app and
ordinary tests do not need this driver. Then run
`./test_background.ps1 -Suite TransferBench` at Git `a0fda8ca` with Blood 0.0.26 and Python
3.11 or later. Both suites use the private desktop.

Rust calls `perform_tracked` with fast copy enabled as in the historical
app's default settings. The Blood release hosts call `capture_item` and
`checked_attempt` before and after the buffer and metadata changes.
The updated worker skips unused child ID queries and uses handle attributes
to reject reparse points. It reuses an 8 KiB buffer for small children
and uses 256 KiB for larger children and standalone files. The size hint
never limits the read. The previous buffer was 64 KiB.

Each case uses a fresh local NTFS fixture, one warmup per host, then
nine trials per host with rotating order. Median wall time in ms includes
process launch, pipes, validation in the worker, file operations and exit.
Fixture setup and SHA-256 verification of source and destination trees are
outside the timer. The source was just written and read into cache.

| Workload | Rust | Blood fb5c7fd1 | Updated Blood |
|---|---:|---:|---:|
| Copy 256 × 4 KiB, eight empty files, one empty subfolder | 87.171 | 196.671 | 177.592 |
| Copy 32 MiB | 54.894 | 64.966 | 60.758 |
| Copy folder containing 32 MiB file | 54.207 | 65.329 | 57.512 |
| Move the first tree on the same volume | 39.349 | 41.540 | 36.886 |

Blood copy medians fell 9.7%, 6.5% and 12.0% respectively. The tree
remains 2.04 times the Rust median. Blood copies serially with checked
handles. Rust can parallelize. These trials do not isolate that cost.
The move path does no buffered copying and its spread makes small
differences inconclusive. The workstation was in use. All samples,
including stalls, are below. No UI, conflict resolution, cold disk,
durability flush, cross-volume transfer or metadata parity is measured.

```text
tree Rust median=87.171 109.087,85.261,79.572,1826.704,84.652,82.294,87.171,93.900,111.572
tree Before median=196.671 208.184,200.958,156.014,197.806,193.828,216.529,191.471,189.531,196.671
tree Blood median=177.592 191.852,176.177,179.190,175.148,168.831,177.592,174.404,182.007,192.173
large Rust median=54.894 44.586,71.341,77.858,54.894,54.717,49.233,52.010,56.040,57.552
large Before median=64.966 56.426,60.484,68.761,71.076,64.966,61.330,65.417,59.881,75.942
large Blood median=60.758 51.457,58.720,78.403,65.316,60.758,55.864,68.089,68.579,59.968
nested Rust median=54.207 124.522,54.207,46.967,54.290,50.560,49.477,62.199,53.682,64.473
nested Before median=65.329 76.653,81.834,51.468,70.594,57.203,52.512,63.623,70.589,65.329
nested Blood median=57.512 68.523,192.435,55.419,54.710,55.811,55.091,61.826,57.512,64.544
move Rust median=39.349 39.349,38.262,39.591,31.436,33.483,36.599,45.650,43.609,45.023
move Before median=41.540 38.022,40.375,43.850,37.479,37.148,41.540,41.690,182.581,44.011
move Blood median=36.886 41.795,40.192,36.714,30.591,33.307,32.026,42.796,37.199,36.886
```

## Windows recursive search

Run `./test_background.ps1 -Suite SearchBaseline` once from this directory
in a full checkout with Rust available. It builds a temporary host against
the historical `arke-core` at `00edfa53` (rustc 1.100.0, locked release,
thin LTO, 16 codegen units). Only the resulting `recursive.exe` is kept
in `.git/arke-baseline-00edfa53/target/release/`. The app and ordinary
tests need no Rust tools. Run `./test_background.ps1 -Suite SearchCompare`
with Blood 0.0.26 and Python. Both commands use the private desktop.

The comparison builds the engine at `d2d712fa` before sibling-folder
match reuse and the current engine (measured at `16fc43b8`) with identical
Blood drivers and locked packages. The Rust host uses `RealFs` and
`SearchService` in exact mode and waits for each generation's final result.
Fresh walks call `start_parsed` on every query. Reuse starts with one walk
and then calls `set_parsed`. Blood calls `search_folder` with its in-memory
index disabled or enabled. No persistent drive index is involved.

The fixture has 32 folders under `資料`, each with 128 empty files.
The single query returns 32 paths. Twenty name queries return 640 total
and twenty two-component path queries return 2,560. Each process runs one
batch. Check every query's paths and multiplicity outside the timer.
Rust relevance order and Blood natural order differ. Each workload warms
each host once and times all six permutations of the three hosts.
Medians in ms include process launch, walking, matching, writing paths
to a pipe and exit. They exclude UI, cold disk and time to first partial
result. The workstation was in use.

| Workload | Rust | Blood before | Blood current |
|---|---:|---:|---:|
| One name query with initial walk | 31.94 | 32.34 | 31.48 |
| 20 names with reuse | 43.27 | 34.26 | 34.20 |
| 20 paths with reuse | 51.34 | 54.13 | 39.13 |
| 20 names with fresh walks | 205.10 | 164.16 | 169.74 |
| 20 paths with fresh walks | 215.39 | 187.22 | 186.90 |

Reusing a sibling's parent match reduced the indexed path median by
27.7% relative to earlier Blood. Fresh name scans rose 3.4%. A separate
experiment skipped lowercasing files under excluded parents during
unindexed scans. The path scan median rose from 155.84 to 167.28 ms
and from 176.64 to 177.00 ms on repeat, so that change was removed.

**Compatibility limit.** The original layout with the Unicode folder
below each project failed the Rust result check. The separate probe below
recreates one such folder. For `projects-00\資料\note`, historical Rust
returned zero paths while both Blood engines returned all 128 expected
paths. A second run reproduced this with the two-component query
`資料\note`. With `docs` in place of `資料` both queries returned 128 paths
on all hosts. The cause remains unverified. Only workloads with identical
result membership are timed. The comparison checks the Blood probes
against all expected paths and reports the historical discrepancy separately.

### Unicode path and filter regression checks

The expanded `SearchCompare` checks 36 two- and three-component paths
across six sibling folders (docs, 資料, école, 😀, δοκιμή and папка).
Each contains note.txt, 資料.txt and école.txt. Blood returned exactly
one expected path per query in fresh scans, reused indexes and branch
updates. Historical Rust `00edfa53` returned the two ASCII hits and
missed all 34 non-ASCII paths in both fresh and reused searches. Both
engines found all seven bare `資料` matches and the three files for
`資料\`. That narrows the failure to queries spanning a separator in
this fixture. The precise matcher defect remains unverified. Blood keeps
the valid hits. The Rust recursive service scores relative paths, whereas
Blood splits at the last separator like Rust's index search.

The other two controls separate the filename and extension filter with
U+3000 or U+00A0. Both engines returned six text files and zero PDFs.
The Blood tokenizer now follows the whitespace rule of Rust's
`index_query::tokens` outside quotes. Native tests cover all 25 Unicode
whitespace characters, quoted literals, U+200B and live branch repair.

The release rerun below uses the same three hosts and verified workloads
described above. The extra controls are untimed. Compare within this run
because machine load varies. The earlier Blood host is still `d2d712fa`,
so this comparison does not isolate tokenizer cost.

<details>
<summary>Release rerun, complete process times in milliseconds</summary>

```text
single index Rust median=44.20 47.44,43.51,53.59,42.48,41.96,44.90
single index Before median=46.05 49.23,46.80,47.55,45.29,43.19,40.35
single index Blood median=42.90 41.19,49.47,52.61,41.82,43.98,41.80
names index Rust median=59.60 62.99,49.92,55.52,61.00,69.13,58.21
names index Before median=47.34 49.12,42.65,46.06,42.59,52.55,48.62
names index Blood median=43.08 44.14,42.02,40.84,38.48,44.22,47.38
paths index Rust median=54.85 55.87,53.84,50.69,70.18,53.41,66.25
paths index Before median=62.31 60.86,52.82,51.92,69.34,63.77,72.54
paths index Blood median=43.62 43.09,43.35,43.91,43.88,41.67,59.18
names scan Rust median=223.12 209.53,227.48,207.50,238.90,231.83,218.76
names scan Before median=119.20 117.84,120.56,123.46,115.67,131.25,112.94
names scan Blood median=117.55 121.81,121.29,113.07,113.81,133.68,109.86
paths scan Rust median=217.31 216.20,218.43,209.81,248.49,210.91,255.92
paths scan Before median=134.23 114.24,131.13,133.89,134.58,145.90,136.30
paths scan Blood median=133.91 124.78,134.64,133.78,134.04,128.95,145.66
```

</details>

### Recursive parent matches

The private desktop release rerun checks 17 shared filter queries before
timing. It compares all paths and multiplicities for Rust and Blood in
scan and index modes, plus Blood after a branch update. One case used
to expect different results for the two engines. Both now include a
descendant whose parent contains the entire query. The controls include
case changes, filename patterns, extensions and byte limits.

The original timed workloads still use the same fixtures, six permutations
and historical builds described above. For 20 path queries, medians were
56.41 ms for Rust and 43.17 ms for Blood with reuse, and 210.51 ms and
136.22 ms with fresh walks. The separate descendant checks are untimed.
The Before column refers to `d2d712fa` and cannot isolate this change.

<details>
<summary>Complete process times in milliseconds after the path fix</summary>

```text
single index Rust median=37.68 37.73,37.63,37.24,39.85,31.39,39.04
single index Before median=34.94 34.85,46.16,34.27,36.72,35.03,33.32
single index Blood median=37.13 36.67,42.83,36.60,33.53,37.59,40.44
names index Rust median=51.31 48.45,51.45,50.35,53.18,55.47,51.18
names index Before median=41.24 41.49,41.95,37.35,40.99,52.78,34.48
names index Blood median=41.20 41.21,42.31,41.18,38.01,50.46,37.83
paths index Rust median=56.41 49.83,57.05,55.77,55.26,59.04,57.18
paths index Before median=60.73 59.89,64.19,64.49,59.86,61.56,59.74
paths index Blood median=43.17 41.68,38.41,43.16,43.19,45.17,56.88
names scan Rust median=219.33 220.49,224.86,218.17,233.13,211.44,214.87
names scan Before median=122.18 122.06,121.15,135.95,122.31,113.20,133.54
names scan Blood median=128.12 130.87,120.11,140.89,120.35,125.36,130.90
paths scan Rust median=210.51 229.65,218.98,198.32,215.15,205.87,204.95
paths scan Before median=139.79 141.01,133.97,139.27,144.36,132.34,140.31
paths scan Blood median=136.22 143.19,158.16,139.33,133.11,128.01,102.81
```

</details>

### Original recursive search samples

```text
single index Rust median=31.94 31.52,31.69,31.16,32.19,33.63,33.76
single index Before median=32.34 34.49,31.21,31.92,30.15,32.76,33.86
single index Blood median=31.48 37.71,30.26,31.27,30.15,31.70,34.24
names index Rust median=43.27 42.09,44.45,44.95,44.61,40.63,41.19
names index Before median=34.26 32.02,38.32,36.50,47.06,31.77,31.82
names index Blood median=34.20 32.00,34.53,38.19,49.64,32.24,33.88
paths index Rust median=51.34 44.38,59.20,47.04,54.43,48.25,55.35
paths index Before median=54.13 49.45,56.65,56.17,45.30,52.08,69.84
paths index Blood median=39.13 44.33,39.50,33.56,33.21,40.21,38.75
names scan Rust median=205.10 203.94,216.71,205.99,214.63,202.92,204.21
names scan Before median=164.16 158.87,151.88,158.48,170.50,169.44,171.81
names scan Blood median=169.74 158.55,176.55,165.06,187.71,169.76,169.72
paths scan Rust median=215.39 214.02,216.47,214.31,208.29,224.57,233.50
paths scan Before median=187.22 189.15,182.02,185.29,156.33,189.53,207.89
paths scan Blood median=186.90 188.00,187.30,164.32,165.13,186.50,200.55
Three-component query Rust 0 of 128
Three-component query Before 128 of 128
Three-component query Blood 128 of 128
```

In the repeat with the additional probes, the indexed path median fell
29.3% relative to earlier Blood. Fresh name scans varied in direction
between runs. The following samples include the same five timed cases.

```text
single index Rust median=41.33 40.77,43.97,40.90,41.77,40.13,45.68
single index Before median=42.01 44.55,39.61,42.40,44.07,41.36,41.62
single index Blood median=39.89 52.63,39.69,37.75,40.10,38.36,40.73
names index Rust median=55.19 53.84,53.84,55.58,54.81,55.80,57.92
names index Before median=45.17 45.08,45.26,46.90,44.43,42.57,47.71
names index Blood median=44.98 43.40,41.66,56.61,46.50,47.40,43.46
paths index Rust median=54.71 55.60,51.60,53.86,52.06,59.47,55.57
paths index Before median=64.35 57.42,70.99,66.48,61.10,79.02,62.22
paths index Blood median=45.48 44.61,47.41,45.60,45.99,39.27,45.36
names scan Rust median=238.14 250.86,232.12,232.12,259.73,228.07,244.17
names scan Before median=194.56 205.66,196.84,192.28,175.96,206.63,175.05
names scan Blood median=185.92 168.95,190.57,187.28,155.16,184.57,204.03
paths scan Rust median=240.35 236.79,230.90,243.90,228.60,264.12,258.34
paths scan Before median=200.89 197.78,180.12,175.12,218.00,213.32,204.00
paths scan Blood median=189.08 188.58,194.77,180.98,173.92,189.58,207.32
Unicode 3 components: Rust 0 Before and Blood 128
Unicode 2 components: Rust 0 Before and Blood 128
ASCII 3 components: Rust 128 Before and Blood 128
ASCII 2 components: Rust 128 Before and Blood 128
```

## Windows text content search

Run `SearchBaseline` once for the frozen Rust service at `00edfa53`,
then `SearchPinyin` in the private desktop driver. The latter also
runs `test_content.py` against both release hosts. Each measured
process executes two fresh recursive scans of 128 UTF-8 files across
eight folders. A quoted phrase spans the 64 KiB boundary in 26 files.
The second query restricts the extension and has no matches. Verify
all paths and multiplicities for each query in each run. After one
warm-up per host, alternate first position for six pairs.

| Host | Six elapsed times in ms | Median ms |
| --- | --- | ---: |
| Rust | 62.48, 61.65, 60.03, 66.33, 64.83, 72.17 | 63.65 |
| Blood | 151.48, 142.55, 135.29, 150.98, 163.46, 146.92 | 148.95 |

Blood took 2.34 times as long on this workload. Blood validates to EOF
and holds checked handles open during reads. These timings include
process launch and result output. They do not measure UI latency or
isolate the cost of those checks. Two discarded ASCII folding trials
gave Rust/Blood medians of 80.23/184.45 and 118.01/300.67 ms on the
same actively used machine. Neither showed a consistent gain.

## Checked copy progress

The current `TransferBench` driver compares the same Rust baseline and
NTFS workloads described above against Blood `a0fda8ca` and the checked
worker with byte reporting. Nine rotating trials per host followed
one warm-up. Each run checked source and destination trees. Times are
median milliseconds for the whole release process. The second run
included additional test-host assertions outside the timed operations.

| Case | Rust | Blood before | Blood with counter | Rust repeat | Before repeat | Counter repeat |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Small file tree | 57.438 | 86.909 | 84.275 | 110.557 | 161.819 | 152.844 |
| 32 MiB file | 42.200 | 45.052 | 43.663 | 93.392 | 85.878 | 99.909 |
| Folder with 32 MiB file | 45.846 | 46.776 | 46.485 | 74.234 | 84.787 | 80.932 |
| Same-volume move | 31.037 | 28.675 | 34.142 | 56.976 | 58.033 | 57.003 |

The first move slowdown reversed on the repeat. A single large file
was slower on the repeat, and the many-file workload remained slower
than Rust both times. Machine load varied substantially. These trials
do not establish a consistent counter overhead or measure UI repaint
cost, Stop latency or the separate SDK Paste route.

## Desktop sort controls

`StartupSmoke` runs `test_order.py` on a private Windows desktop.
Each fresh release process runs the actual folder worker, prepares
the first page of details, stops the timer and prints every name.
The driver checks all 4,097 visible entries against independent orders
and excludes a hidden file. It alternates which route goes first,
discards the warm-up and takes six samples per route. A directory
link also exercises the fallback where symlink creation is permitted.

| Median ms | SDK listing and individual metadata reads | Desktop |
| --- | ---: | ---: |
| Name ascending | 6.225 | 6.843 |
| Size descending | 194.161 | 9.731 |
| Date modified descending | 218.359 | 9.737 |
| Extension ascending | 11.442 | 11.937 |

The Windows directory cursor supplies size and date during enumeration.
This reduced elapsed time by about 20× and 22× respectively. Name and
extension use the same path in both runs. These are Blood comparisons
on a single local folder. Filtered searches, visible rendering, cold
caches and mixed cloud or reparse entries may behave differently.

`ListingBench` now uses `c13373d3` as the previous Blood build. Two
independent 100,000-entry fixtures passed the full default-order check.
Each run rotates order after warm-up and uses six samples per build.
Rust `00edfa53` participates in list mode only. Desktop startup uses
the private WARP desktop and disposable Blood profiles.

| Median | Rust | Previous Blood | Sort controls | Rust repeat | Previous repeat | Controls repeat |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Default listing ms | 86.15 | 47.54 | 53.10 | 115.65 | 54.25 | 54.35 |
| First visible listing ms | — | 409.93 | 328.80 | — | 342.64 | 308.97 |
| Peak working set MiB | — | 125.60 | 124.87 | — | 124.74 | 123.15 |

The initial default listing slowdown narrowed to 0.10 ms on repeat.
Both Blood runs had lower median first-listing latency with the controls.
The slowest new startup took 826 ms on the shared machine, so the
medians do not establish an improvement across the latency distribution.

## Windows same-folder duplicate collisions

Run `./blood/test_background.ps1 -Suite DuplicateBench` on local NTFS.
The fixture builds two Blood release hosts with simulated clipboard calls.
The comparison moves the verified handle acquisition and release inside
the candidate loop in a disposable copy. The shipped path holds the same
source and parent handles during each item's exclusive creation attempts.
Both use the same numbering and checks. The harness verifies both outputs
each time. Each case copies two five-byte files with the stated number
of occupied names **per file**. Elapsed time covers the transfer after
inspection, excluding process startup, fixture preparation and UI.

Medians in milliseconds from ten alternating pairs after one warm-up pair
on each of two runs with the machine in use.

| Occupied | Reopen | Held | Reopen again | Held again |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 1.572 | 1.389 | 1.300 | 1.279 |
| 10 | 16.802 | 2.937 | 7.826 | 1.533 |
| 100 | 186.824 | 7.334 | 70.927 | 3.483 |

At 100 conflicts the held-handle approach was 25.5× and 20.4× faster.
The no-conflict ranges overlap. These measurements isolate a Blood
implementation choice. They do not measure Rust or Explorer latency.

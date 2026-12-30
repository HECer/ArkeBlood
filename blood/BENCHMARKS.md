# Windows startup, memory and listing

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

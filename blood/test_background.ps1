param(
    [ValidateSet('Inventory','InventoryUpdate','Messages','MessagesUpdate','PinyinUpdate','SearchPinyin','Profile','Settings','Pack','Check','Native','Release','Delayed','Listing','ListingBench','Comparison','IndexCompare','IndexBench','IndexMillion','IndexBaseline','SearchBaseline','SearchCompare','SearchDates','SearchAccents','SearchBench','StartupSmoke','StartupBench','ResponseBench','FirstFrame','SettingsOverlap','SettingsBench','SelectionBench','WorkspaceBench','WorkspaceStartup','TransferBaseline','TransferBench','RustBaseline','Extract','Checked','Clipboard','DuplicateBench','Bin','Portable','Clean','All')]
    [string]$Suite = 'All',
    [string]$IsolatedDesktop, [string]$Log
)
$ErrorActionPreference = 'Stop'
if (-not ('ArkeTestDesktop' -as [type])) { Add-Type -Path "$PSScriptRoot/TestDesktop.cs" }
if (!$IsolatedDesktop) {
    $output = [IO.Path]::GetTempFileName()
    try {
        $arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -File "' + $PSCommandPath +
            '" -Suite ' + $Suite + ' -Log "' + $output + '"'
        # All includes the profile checks and eleven private navigation sessions.
        $timeout = switch ($Suite) {
            'RustBaseline' { 7200000 }
            'TransferBaseline' { 7200000 }
            'IndexMillion' { 7200000 }
            'IndexBaseline' { 7200000 }
            'SearchBaseline' { 7200000 }
            'Clean' { 3600000 }
            'SettingsOverlap' { 3600000 }
            'SettingsBench' { 3600000 }
            'SelectionBench' { 3600000 }
            'WorkspaceBench' { 3600000 }
            'All' { 3000000 }
            default { 1200000 }
        }
        try {
            $code = [ArkeTestDesktop]::Run((Get-Process -Id $PID).Path, $arguments, $timeout)
        } catch {
            throw "$_ Last $Suite output: $(Get-Content -LiteralPath $output -Tail 10)"
        }
        Get-Content -LiteralPath $output
        if ($code) { throw "Background suite $Suite exited $code" }
    } finally {
        try { [IO.File]::Delete($output) }
        catch { Write-Warning "Retained background log $output. $_" }
    }
    return
}
if (![ArkeTestDesktop]::OnDesktop($IsolatedDesktop)) { throw 'Desktop isolation failed' }
try {
    (Get-Process -Id $PID).PriorityClass = 'BelowNormal'
    $env:BLOOD_JOBS = '2'
    $env:ARKE_LANG = 'en'
    if (!$env:VSCMD_VER -and $Suite -ne 'Check') {
        $vswhere = "${env:ProgramFiles(x86)}/Microsoft Visual Studio/Installer/vswhere.exe"
        $vs = & $vswhere -latest -prerelease -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
        & "$vs/Common7/Tools/Launch-VsDevShell.ps1" -Arch amd64 -HostArch amd64 -SkipAutomaticLocation *>> $Log
    }
    Set-Location $PSScriptRoot
    function Invoke-Checked {
        param([string]$program)
        & $program @args *>> $Log
        if ($LASTEXITCODE) { throw "$program exited $LASTEXITCODE" }
    }
    if ($Suite -in 'All','SearchCompare','SearchDates','SearchAccents' -and $env:ARKE_FETCH_LOCKED -eq '1') {
        $digest = (Get-FileHash package.lock).Hash
        Invoke-Checked blood pkg fetch
        if ((Get-FileHash package.lock).Hash -ne $digest) { throw 'Package lock changed' }
        $env:BLOOD_OFFLINE = '1'
    }
    if ($Suite -in 'PinyinUpdate','All') {
        if ($Suite -eq 'PinyinUpdate') { Invoke-Checked python -B pinyin.py --write }
        Invoke-Checked python -B pinyin.py
        if ($Suite -ne 'All') { return }
    }
    if ($Suite -in 'Messages','MessagesUpdate','All') {
        if ($Suite -eq 'MessagesUpdate') { Invoke-Checked python -B messages.py --write }
        Invoke-Checked python -B messages.py
        Invoke-Checked python -B test_messages.py
        if ($Suite -ne 'All') { return }
    }
    if ($Suite -in 'Inventory','InventoryUpdate') {
        if ($Suite -eq 'InventoryUpdate') { Invoke-Checked python inventory.py --write }
        Invoke-Checked python inventory.py
        return
    }
    if ($Suite -in 'IndexCompare','SettingsOverlap','SettingsBench','SelectionBench','WorkspaceBench','WorkspaceStartup','ListingBench','FirstFrame') {
        $work = [IO.Directory]::CreateTempSubdirectory('ArkeWorkspace-').FullName
        try {
            $zip = Join-Path $work 'source.zip'
            $baseline = if ($Suite -eq 'ListingBench') { 'c13373d3ba63dfae4fc6a3228e4c2636c27a7f31' } else { 'f5d6fc863c5610c88a6df3915943c7ff28eddbd5' }
            if ($Suite -eq 'IndexCompare') { $baseline = '507518bd85af0436cb4c97f158c45e76fb9679ac' }
            if ($Suite -eq 'FirstFrame') { $baseline = 'd8557a558e28de28aec77c4b92cda922afacdf76' }
            if ($Suite -eq 'SettingsOverlap') { $baseline = 'd5b2a6d60218705a758cc396cdccf0cc0b32d675' }
            if ($Suite -eq 'SettingsBench') { $baseline = '6143ec8df11e9757223840b5480d10f724e35f5b' }
            if ($Suite -eq 'SelectionBench') { $baseline = '6bd82fd6fb5ff09e91241fcc0031b155b6594f04' }
            Invoke-Checked git archive --format=zip -o $zip $baseline -- .
            [IO.Compression.ZipFile]::ExtractToDirectory($zip, "$work/source")
            Invoke-Checked blood --frozen check
            $entry = if ($Suite -in 'WorkspaceBench','SelectionBench','SettingsBench','SettingsOverlap') { 'arke.gui.main' } else { 'arke.startup_bench.main' }
            if ($Suite -eq 'IndexCompare') { $entry = 'arke.index_bench.main' }
            Invoke-Checked blood build $entry --release -o "$work/source/current.exe"
            if ((Get-FileHash package.lock).Hash -ne (Get-FileHash "$work/source/package.lock").Hash) {
                throw 'Workspace builds must use the same locked packages'
            }
            $env:BLOOD_OFFLINE = '1'
            Push-Location "$work/source"
            try {
                Invoke-Checked blood --frozen check
                Invoke-Checked blood build $entry --release -o before.exe
            } finally { Pop-Location }
            if ($Suite -eq 'IndexCompare') {
                $env:ARKE_TEST_DESKTOP = $IsolatedDesktop
                Invoke-Checked python -B bench_index.py IndexCompare "$work/source"
            } elseif ($Suite -eq 'ListingBench') {
                $env:ARKE_TEST_DESKTOP = $IsolatedDesktop
                Invoke-Checked python bench_startup.py --listing "$work/source"
            } elseif ($Suite -eq 'FirstFrame') {
                $env:ARKE_TEST_DESKTOP = $IsolatedDesktop
                Invoke-Checked python bench_startup.py --first-frame "$work/source"
            } elseif ($Suite -eq 'WorkspaceStartup') {
                $env:ARKE_TEST_DESKTOP = $IsolatedDesktop
                Invoke-Checked python bench_startup.py --workspace "$work/source"
            } else {
                & "$PSScriptRoot/bench_workspace.ps1" -Selection:($Suite -in 'SelectionBench','SettingsBench','SettingsOverlap') -SettingsBench:($Suite -in 'SettingsOverlap','SettingsBench') -Work $work -IsolatedDesktop $IsolatedDesktop -Log $Log
            }
        } finally {
            $dir = Get-Item -LiteralPath $work
            if ($dir.FullName -ne $work -or $dir.LinkType -or
                (Get-ChildItem -LiteralPath $work -Recurse -Force -Attributes ReparsePoint)) {
                throw "Inspect retained workspace fixture at $work"
            }
            Remove-Item -LiteralPath $work -Recurse -Force
        }
        return
    }
    if ($Suite -eq 'TransferBench') {
        $reference = Join-Path $PSScriptRoot '../.git/arke-baseline-00edfa53/target/release/transfer.exe'
        if (!(Test-Path -LiteralPath $reference)) { throw 'Run TransferBaseline first' }
        $work = [IO.Directory]::CreateTempSubdirectory('ArkeTransferBuild-').FullName
        $hostPath = Join-Path $work 'current.exe'
        try {
            Invoke-Checked git archive --format=zip -o "$work/source.zip" a0fda8ca86af41d7ecb50652b848670ecefcd23b -- .
            [IO.Compression.ZipFile]::ExtractToDirectory("$work/source.zip", "$work/source")
            if ((Get-FileHash package.lock).Hash -ne (Get-FileHash "$work/source/package.lock").Hash) {
                throw 'Transfer builds must use the same locked packages'
            }
            Invoke-Checked blood --frozen check
            Invoke-Checked blood build arke.checked_test.main --release -o $hostPath
            $env:BLOOD_OFFLINE = '1'
            Push-Location "$work/source"
            try {
                Invoke-Checked blood --frozen check
                Invoke-Checked blood build arke.checked_test.main --release -o "$work/before.exe"
            } finally { Pop-Location }
            Invoke-Checked python test_checked.py $hostPath
            Invoke-Checked python bench_transfer.py $reference "$work/before.exe" $hostPath
        } finally {
            $dir = Get-Item -LiteralPath $work
            if ($dir.FullName -ne $work -or $dir.LinkType -or
                (Get-ChildItem -LiteralPath $work -Recurse -Force -Attributes ReparsePoint)) {
                throw "Inspect retained transfer fixture at $work"
            }
            Remove-Item -LiteralPath $work -Recurse -Force
        }
        return
    }
    if ($Suite -in 'RustBaseline','TransferBaseline','SearchBaseline','IndexBaseline') {
        # Optional historical comparison only. Never rebuild or replace
        # an existing reference executable behind the user's back.
        $binary = Join-Path $PSScriptRoot '../.git/arke-baseline-00edfa53/target/release/arke.exe'
        if ($Suite -eq 'TransferBaseline') {
            $binary = Join-Path (Split-Path $binary) 'transfer.exe'
        }
        if ($Suite -eq 'SearchBaseline') {
            $binary = Join-Path (Split-Path $binary) 'recursive.exe'
        }
        if ($Suite -eq 'IndexBaseline') {
            $binary = Join-Path (Split-Path $binary) 'saved_index.exe'
            if ([IO.DriveInfo]::new([IO.Path]::GetTempPath().Substring(0,3)).AvailableFreeSpace -lt 6GB) {
                throw 'Insufficient space for temporary reference build'
            }
        }
        if (Test-Path -LiteralPath $binary) { throw 'Baseline already exists' }
        $work = [IO.Directory]::CreateTempSubdirectory('ArkeReference-').FullName
        try {
            Invoke-Checked git -C .. archive --format=zip -o "$work/reference.zip" 00edfa5389300ec144a1b2aa86dfda242087c554
            [IO.Compression.ZipFile]::ExtractToDirectory("$work/reference.zip", "$work/source")
            Push-Location "$work/source"
            try {
                $env:CARGO_TARGET_DIR = "$work/target"
                $env:CARGO_PROFILE_RELEASE_LTO = 'thin'
                $env:CARGO_PROFILE_RELEASE_CODEGEN_UNITS = '16'
                $env:CARGO_BUILD_JOBS = '2'
                Invoke-Checked rustc -Vv
                if ($Suite -eq 'IndexBaseline') {
                    $bin = [IO.Directory]::CreateDirectory("$work/source/crates/core/src/bin")
                    @'
// Benchmark host compiled only inside the archived reference checkout.
use arke_core::{fs::RealFs, index::{Index, BuildProgress, Search}, index_query::{Clock, NameMatch, Query}};
use std::{fs::File, io::{BufWriter, Write}, path::PathBuf, sync::atomic::AtomicBool, time::Instant};

fn main() {
    let dir = PathBuf::from(std::env::args_os().nth(1).unwrap());
    assert!(dir.file_name().unwrap().to_string_lossy().starts_with("ArkeIndexBench-"));
    let root = dir.join("files");
    assert_eq!(root.canonicalize().unwrap().parent().unwrap(), dir.canonicalize().unwrap());
    let saved = dir.join("reference.idx");
    let start = Instant::now();
    let progress = BuildProgress::default();
    let index = Index::build(&RealFs, std::slice::from_ref(&root), 1,
        &AtomicBool::new(false), &progress, &|| {}, true);
    assert!(progress.failed_roots.lock().is_empty());
    let mut out = BufWriter::new(File::create_new(&saved).unwrap());
    index.write_to(&mut out).unwrap();
    out.flush().unwrap();
    out.get_ref().sync_all().unwrap();
    drop(out);
    drop(index);
    println!("build {}", start.elapsed().as_nanos());
    let start = Instant::now();
    let index = Index::open(&saved).unwrap();
    println!("open {}", start.elapsed().as_nanos());
    let mut matched = None;
    for text in ["needle", "needle07"] {
        let start = Instant::now();
        let mut query = Query::parse(text, Clock::default());
        query.names = NameMatch::Exact;
        let result = index.search(&Search { query: &query, limit: 5000, show_hidden: false,
            threads: 1, within: matched.as_deref(), collect_matched: true, cancel: None });
        println!("{} {}", text, start.elapsed().as_nanos());
        assert!(!result.cancelled);
        matched = result.matched;
        for hit in result.hits {
            println!("{} {}", text, hit.path.strip_prefix(&root).unwrap().to_str().unwrap().replace('\\', "/"));
        }
    }
}
'@ | Set-Content -LiteralPath (Join-Path $bin.FullName 'saved_index.rs') -Encoding utf8NoBOM
                    Invoke-Checked cargo build --locked --release --package arke-core --bin saved_index
                } elseif ($Suite -eq 'SearchBaseline') {
                    $bin = [IO.Directory]::CreateDirectory("$work/source/crates/core/src/bin")
                    @'
//! Temporary comparison host for the historical recursive search service.
use arke_core::{fs::RealFs, index_query::{Clock, NameMatch, Query}, search::SearchService};
use std::{fmt::Write, path::PathBuf, sync::{Arc, mpsc}, time::{Duration, Instant}};

fn main() {
    let mut args = std::env::args().skip(1);
    let root = PathBuf::from(args.next().unwrap());
    assert!(root.file_name().unwrap().to_string_lossy().starts_with("Arke search "));
    let mode = args.next().unwrap();
    assert!(mode == "index" || mode == "scan");
    let (send, recv) = mpsc::channel();
    let service = SearchService::new(Arc::new(RealFs), Arc::new(move |r| {
        let _ = send.send(r);
    }));
    let mut output = String::new();
    for (i, text) in args.enumerate() {
        let mut query = Query::parse(&text, Clock::default());
        query.names = NameMatch::Exact;
        let generation = if i == 0 || mode == "scan" {
            service.start_parsed(root.clone(), false, query)
        } else {
            service.set_parsed(query)
        };
        let deadline = Instant::now() + Duration::from_secs(30);
        loop {
            let r = recv.recv_timeout(deadline.saturating_duration_since(Instant::now())).unwrap();
            if r.generation != generation || r.searching { continue; }
            assert!(!r.truncated && r.errors == 0 && r.matched as usize == r.hits.len());
            for hit in r.hits.iter() {
                writeln!(output, "{}", hit.rel).unwrap();
            }
            output.push('\n');
            break;
        }
    }
    print!("{output}");
}
'@ | Set-Content -LiteralPath (Join-Path $bin.FullName 'recursive.rs') -Encoding utf8NoBOM
                    Invoke-Checked cargo build --locked --release --package arke-core --bin recursive
                } elseif ($Suite -eq 'TransferBaseline') {
                    $bin = [IO.Directory]::CreateDirectory("$work/source/crates/platform/src/bin")
                    # Disposable driver for the historical desktop backend.
                    @'
use arke_platform::{types::{FileOp, OpOutcome}, windows::fileops::perform_tracked};
use std::{io::Read, path::PathBuf};

fn main() {
    // The historical app applies this default in prefs.rs at startup.
    arke_platform::windows::fast_copy::set_enabled(true);
    let mut args = std::env::args_os().skip(1);
    let src = PathBuf::from(args.next().unwrap());
    let target = PathBuf::from(args.next().unwrap());
    assert_eq!(src.file_name(), target.file_name());
    assert!(!target.try_exists().unwrap());
    let sources = vec![src];
    let dest = target.parent().unwrap().to_owned();
    let op = match args.next().unwrap().to_str().unwrap() {
        "move" => FileOp::Move { sources, dest },
        "copy" => FileOp::Copy { sources, dest },
        _ => panic!(),
    };
    println!("Ready");
    let mut signal = [0];
    std::io::stdin().read_exact(&mut signal).unwrap();
    assert_eq!(signal, [1]);
    let (result, _) = perform_tracked(&op, None, &Default::default());
    assert!(matches!(result.unwrap(), OpOutcome::Done));
    println!("1");
}
'@ | Set-Content -LiteralPath (Join-Path $bin.FullName 'transfer.rs') -Encoding utf8NoBOM
                    Invoke-Checked cargo build --locked --release --package arke-platform --bin transfer
                } else {
                    Invoke-Checked cargo build --locked --release --package arke-app --bin arke
                }
                $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($binary))
                [IO.File]::Copy("$work/target/release/$([IO.Path]::GetFileName($binary))", $binary, $false)
            } finally { Pop-Location }
        } finally {
            $dir = Get-Item -LiteralPath $work
            if ($dir.FullName -ne $work -or $dir.LinkType -or
                (Get-ChildItem -LiteralPath $work -Recurse -Force -Attributes ReparsePoint)) {
                throw "Inspect retained reference build at $work"
            }
            Remove-Item -LiteralPath $work -Recurse -Force
        }
        return
    }
    if ($Suite -in 'Clean','Portable') {
        # Test committed sources with isolated package and compiler caches.
        $work = [IO.Directory]::CreateTempSubdirectory('ArkeClean-').FullName
        try {
            $zip = Join-Path $work 'source.zip'
            $revision = git rev-parse --verify HEAD
            if ($LASTEXITCODE -or $revision -notmatch '^[0-9a-f]{40}$') { throw 'Invalid revision' }
            $dist = Join-Path (Split-Path -Parent $PSScriptRoot) 'dist'
            Invoke-Checked git -C .. archive --format=zip -o $zip $revision -- blood LICENSE NOTICE TRADEMARK.md THIRD_PARTY_LICENSES.md THIRD_PARTY_NOTICES.md
            [IO.Compression.ZipFile]::ExtractToDirectory($zip, "$work/source")
            if (Get-ChildItem -LiteralPath "$work/source" -Recurse -Filter '*.rs') { throw 'Rust source in Blood package' }
            $env:PATH = ($env:PATH -split ';' | Where-Object {
                $_ -and !(Test-Path -LiteralPath (Join-Path $_ 'cargo.exe')) -and
                !(Test-Path -LiteralPath (Join-Path $_ 'rustc.exe'))
            }) -join ';'
            if (Get-Command cargo,rustc -ErrorAction SilentlyContinue) { throw 'Rust still on PATH' }
            $env:BLOOD_CACHE_DIR = "$work/cache"
            $env:BLOOD_PKG_CACHE = "$work/packages"
            $env:BLOOD_NO_VERDICT_CACHE = '1'
            $env:GIT_TERMINAL_PROMPT = '0'
            Push-Location "$work/source/blood"
            try {
                $env:ARKE_TEST_DESKTOP = $IsolatedDesktop
                Invoke-Checked python -B portable.py preflight
                $lock = (Get-FileHash package.lock).Hash
                Invoke-Checked blood --version
                Invoke-Checked clang --version
                Invoke-Checked blood pkg fetch
                $env:BLOOD_OFFLINE = '1'
                if ($Suite -eq 'Clean') {
                    & ./test_background.ps1 -Suite All *>> $Log
                } else {
                    Invoke-Checked blood --frozen check
                    Invoke-Checked blood build arke.main --release -o arke.exe
                    Invoke-Checked blood build --release -o explorer.exe
                }
                if ((Get-FileHash package.lock).Hash -ne $lock) { throw 'Package lock changed' }
                Invoke-Checked python -B test_portable.py
                Invoke-Checked python -B portable.py build $revision $work
                $env:ARKE_PORTABLE_TEST_DIR = "$work/Arke 資料"
                & ./test_desktop.ps1 -Portable -Locale de-AT *>> $Log
                if ($Suite -eq 'Portable') {
                    Invoke-Checked python -B portable.py publish $revision $work $dist
                } else {
                    Invoke-Checked python -B portable.py verify $revision $work
                }
            } finally { Pop-Location }
        } finally {
            $dir = Get-Item -LiteralPath $work
            if ($dir.FullName -ne $work -or $dir.LinkType -or
                (Get-ChildItem -LiteralPath $work -Recurse -Force -Attributes ReparsePoint)) {
                throw "Inspect retained clean build at $work"
            }
            Remove-Item -LiteralPath $work -Recurse -Force
        }
        return
    }
    Invoke-Checked blood --frozen check
    if ($Suite -in 'Native','All') { Invoke-Checked blood test }
    if ($Suite -in 'Profile','All') {
        Invoke-Checked blood build arke.profile_test.main --release -o profile_test.exe
        Invoke-Checked python -B test_profile.py
    }
    if ($Suite -eq 'DuplicateBench') {
        Invoke-Checked python -B bench_duplicate.py
    }
    if ($Suite -in 'Clipboard','All') {
        Invoke-Checked python -B test_clipboard.py
    }
    if ($Suite -in 'Checked','All') {
        $clip = Join-Path $env:TEMP ("arke-clipboard-" + [guid]::NewGuid().ToString("N") + ".exe")
        try {
            Invoke-Checked clang tests/clipboard_test.c -o $clip
            Invoke-Checked $clip
            Invoke-Checked clang tests/clipboard_station.c -luser32 -lshell32 -o $clip
            Invoke-Checked $clip
        } finally {
            if (Test-Path -LiteralPath $clip -PathType Leaf) { Remove-Item -LiteralPath $clip }
        }
        Invoke-Checked blood build arke.checked_test.main --release -o checked_test.exe
        Invoke-Checked python test_checked.py
        Invoke-Checked python test_interrupted.py
    }
    if ($Suite -in 'Extract','All') {
        Invoke-Checked blood build arke.extract_test.main --release -o extract_test.exe
        Invoke-Checked python test_extract.py
        Invoke-Checked python -B test_extract_faults.py
    }
    if ($Suite -in 'IndexBench','IndexMillion') {
        $env:ARKE_TEST_DESKTOP = $IsolatedDesktop
        Invoke-Checked blood build arke.index_bench.main --release -o index_bench.exe
        Invoke-Checked python -B bench_index.py $Suite
        return
    }
    if ($Suite -in 'SearchCompare','SearchDates','SearchAccents') {
        $reference = Join-Path $PSScriptRoot '../.git/arke-baseline-00edfa53/target/release/recursive.exe'
        if (!(Test-Path -LiteralPath $reference)) { throw 'Run SearchBaseline first' }
        $work = [IO.Directory]::CreateTempSubdirectory('ArkeSearchBuild-').FullName
        try {
            $baseline = if ($Suite -eq 'SearchDates') { '112ab4d68a79977a381fff08dbbd15799c414bc3' }
                        elseif ($Suite -eq 'SearchAccents') { 'a11dd77002e85d1643b4e4fc4febfc5e153a2388' }
                        else { 'd2d712fa66b774586eb80a7e9bf49616b2939e55' }
            Invoke-Checked git archive --format=zip -o "$work/source.zip" $baseline -- .
            [IO.Compression.ZipFile]::ExtractToDirectory("$work/source.zip", "$work/source")
            if ((Get-FileHash package.lock).Hash -ne (Get-FileHash "$work/source/package.lock").Hash) {
                throw 'Search builds must use the same locked packages'
            }
            # Use identical per-query output framing for both Blood engines.
            # The older engine predates the explicit search clock argument.
            if ($Suite -eq 'SearchCompare') {
                git show 3337051136a6260f0c6de379b2354dd571b08641:blood/search_bench.blood |
                    Set-Content -LiteralPath "$work/source/search_bench.blood" -Encoding utf8NoBOM
                if ($LASTEXITCODE) { throw 'Cannot load historical search driver' }
            }
            Invoke-Checked blood build arke.search_bench.main --release -o "$work/current.exe"
            $env:BLOOD_OFFLINE = '1'
            Push-Location "$work/source"
            try {
                Invoke-Checked blood --frozen check
                Invoke-Checked blood build arke.search_bench.main --release -o "$work/before.exe"
            } finally { Pop-Location }
            if ($Suite -eq 'SearchDates') {
                Invoke-Checked python -B compare_search.py --dates $reference "$work/before.exe" "$work/current.exe"
            } elseif ($Suite -eq 'SearchAccents') {
                Invoke-Checked python -B compare_search.py --accents $reference "$work/before.exe" "$work/current.exe"
            } else {
                Invoke-Checked python -B compare_search.py $reference "$work/before.exe" "$work/current.exe"
            }
        } finally {
            $dir = Get-Item -LiteralPath $work
            if ($dir.FullName -ne $work -or $dir.LinkType -or
                (Get-ChildItem -LiteralPath $work -Recurse -Force -Attributes ReparsePoint)) {
                throw "Inspect retained search fixture at $work"
            }
            Remove-Item -LiteralPath $work -Recurse -Force
        }
    }
    if ($Suite -in 'SearchBench','SearchPinyin','All') {
        Invoke-Checked blood build arke.search_bench.main --release -o search_bench.exe
        Invoke-Checked python -B test_dates.py
        Invoke-Checked python -B test_content.py
        if ($Suite -eq 'SearchPinyin') {
            $reference = Join-Path $PSScriptRoot '../.git/arke-baseline-00edfa53/target/release/recursive.exe'
            if (!(Test-Path -LiteralPath $reference)) { throw 'Run SearchBaseline first' }
            Invoke-Checked python -B compare_search.py --pinyin ./search_bench.exe $reference
            Invoke-Checked python -B test_content.py $reference
        } else {
            Invoke-Checked python -B compare_search.py --pinyin ./search_bench.exe
        }
        if ($Suite -eq 'SearchBench') { Invoke-Checked python bench_search.py }
    }
    if ($Suite -in 'StartupSmoke','StartupBench','ResponseBench','All') {
        Invoke-Checked blood build arke.startup_bench.main --release -o startup_bench.exe
        $env:ARKE_TEST_DESKTOP = $IsolatedDesktop
        Invoke-Checked python -B test_order.py
        if ($Suite -eq 'StartupBench') { Invoke-Checked python bench_startup.py }
        elseif ($Suite -eq 'ResponseBench') { Invoke-Checked python bench_startup.py --response }
        else { Invoke-Checked python bench_startup.py --smoke }
    }
    if ($Suite -in 'Listing','Comparison','All') {
        Invoke-Checked blood build arke.main --release -o arke.exe
        Invoke-Checked python test_listing.py
    }
    if ($Suite -eq 'Comparison') {
        # The application and normal suites need no Rust checkout. Recover
        # both the baseline and its tiny differential driver from history.
        $work = [IO.Directory]::CreateTempSubdirectory('ArkeCompare-').FullName
        try {
            Invoke-Checked git -C .. archive --format=zip -o "$work/core.zip" 00edfa5389300ec144a1b2aa86dfda242087c554 -- crates/core/src/wildcard.rs crates/core/src/sort.rs
            Invoke-Checked git -C .. archive --format=zip -o "$work/driver.zip" 0097fb949dca9da8431ededacaf1dda2b9a4c52d -- blood/reference.rs
            [IO.Compression.ZipFile]::ExtractToDirectory("$work/core.zip", $work)
            [IO.Compression.ZipFile]::ExtractToDirectory("$work/driver.zip", $work)
            Invoke-Checked rustc --test "$work/crates/core/src/wildcard.rs" -o "$work/tests.exe"
            Invoke-Checked "$work/tests.exe"
            Invoke-Checked rustc --edition 2024 -O "$work/blood/reference.rs" -o "$work/reference.exe"
            Invoke-Checked python compare.py $work
        } finally {
            $dir = Get-Item -LiteralPath $work
            if ($dir.FullName -ne $work -or $dir.LinkType -or
                (Get-ChildItem -LiteralPath $work -Recurse -Force -Attributes ReparsePoint)) {
                throw "Inspect retained comparison at $work"
            }
            Remove-Item -LiteralPath $work -Recurse -Force
        }
    }
    if ($Suite -eq 'Bin') {
        Invoke-Checked blood build --release -o explorer.exe
        & "$PSScriptRoot/test_desktop.ps1" -BinOnly *>> $Log
    }
    if ($Suite -in 'Settings','Release','All') {
        Invoke-Checked blood build --release -o explorer.exe
        & "$PSScriptRoot/test_settings.ps1" -IsolatedDesktop $IsolatedDesktop -Log $Log
        & "$PSScriptRoot/test_desktop.ps1" -IndexOnly *>> $Log
    }
    if ($Suite -in 'Pack','Release','All') {
        if ($Suite -eq 'Pack') { Invoke-Checked blood build --release -o explorer.exe }
        & "$PSScriptRoot/test_desktop.ps1" -PackOnly *>> $Log
    }
    if ($Suite -in 'Release','All') {
        & "$PSScriptRoot/test_desktop.ps1" -Locale de-AT *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" -Locale zh-Hant-CN *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" -WorkspaceOnly *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" *>> $Log
    }
    if ($Suite -in 'Delayed','All') {
        Invoke-Checked blood build arke.delayed.main -o delayed.exe
        & "$PSScriptRoot/test_desktop.ps1" -ShutdownOnly *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" -IndexOnly -Delayed *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" -PackOnly -Delayed *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" -WorkspaceOnly -Delayed *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" -Delayed *>> $Log
    }
} catch {
    $_ | Out-String | Add-Content -LiteralPath $Log
    exit 1
}

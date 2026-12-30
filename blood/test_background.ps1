param(
    [ValidateSet('Check','Native','Release','Delayed','Listing','Comparison','SearchBench','StartupSmoke','StartupBench','ResponseBench','WorkspaceBench','RustBaseline','Extract','Checked','Bin','Clean','All')]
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
        # All includes five separately bounded private desktop sessions.
        $timeout = switch ($Suite) {
            'RustBaseline' { 7200000 }
            'Clean' { 3600000 }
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
    if ($Suite -eq 'WorkspaceBench') {
        $work = [IO.Directory]::CreateTempSubdirectory('ArkeWorkspace-').FullName
        try {
            $zip = Join-Path $work 'source.zip'
            Invoke-Checked git archive --format=zip -o $zip f5d6fc863c5610c88a6df3915943c7ff28eddbd5 -- .
            [IO.Compression.ZipFile]::ExtractToDirectory($zip, "$work/source")
            Invoke-Checked blood --frozen check
            Invoke-Checked blood build --release -o "$work/source/current.exe"
            if ((Get-FileHash package.lock).Hash -ne (Get-FileHash "$work/source/package.lock").Hash) {
                throw 'Workspace builds must use the same locked packages'
            }
            $env:BLOOD_OFFLINE = '1'
            Push-Location "$work/source"
            try {
                Invoke-Checked blood --frozen check
                Invoke-Checked blood build --release -o before.exe
            } finally { Pop-Location }
            & "$PSScriptRoot/bench_workspace.ps1" -Work $work -IsolatedDesktop $IsolatedDesktop -Log $Log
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
    if ($Suite -eq 'RustBaseline') {
        # Optional historical comparison only. Never rebuild or replace
        # an existing reference executable behind the user's back.
        $binary = Join-Path $PSScriptRoot '../.git/arke-baseline-00edfa53/target/release/arke.exe'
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
                Invoke-Checked cargo build --locked --release -p arke-app --bin arke
                $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($binary))
                [IO.File]::Copy("$work/target/release/arke.exe", $binary, $false)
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
    if ($Suite -eq 'Clean') {
        # Test committed sources with isolated package and compiler caches.
        $work = [IO.Directory]::CreateTempSubdirectory('ArkeClean-').FullName
        try {
            $zip = Join-Path $work 'source.zip'
            Invoke-Checked git archive --format=zip -o $zip HEAD -- .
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
            Push-Location "$work/source"
            try {
                $lock = (Get-FileHash package.lock).Hash
                Invoke-Checked blood --version
                Invoke-Checked clang --version
                Invoke-Checked blood pkg fetch
                $env:BLOOD_OFFLINE = '1'
                & ./test_background.ps1 -Suite All *>> $Log
                if ((Get-FileHash package.lock).Hash -ne $lock) { throw 'Package lock changed' }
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
    if ($Suite -in 'Checked','All') {
        Invoke-Checked blood build arke.checked_test.main --release -o checked_test.exe
        Invoke-Checked python test_checked.py
    }
    if ($Suite -in 'Extract','All') {
        Invoke-Checked blood build arke.extract_test.main --release -o extract_test.exe
        Invoke-Checked python test_extract.py
    }
    if ($Suite -eq 'SearchBench') {
        Invoke-Checked blood build arke.search_bench.main --release -o search_bench.exe
        Invoke-Checked python bench_search.py
    }
    if ($Suite -in 'StartupSmoke','StartupBench','ResponseBench','All') {
        Invoke-Checked blood build arke.startup_bench.main --release -o startup_bench.exe
        $env:ARKE_TEST_DESKTOP = $IsolatedDesktop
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
    if ($Suite -in 'Release','All') {
        Invoke-Checked blood build --release -o explorer.exe
        & "$PSScriptRoot/test_desktop.ps1" -WorkspaceOnly *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" *>> $Log
    }
    if ($Suite -in 'Delayed','All') {
        Invoke-Checked blood build arke.delayed.main -o delayed.exe
        & "$PSScriptRoot/test_desktop.ps1" -ShutdownOnly *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" -WorkspaceOnly -Delayed *>> $Log
        & "$PSScriptRoot/test_desktop.ps1" -Delayed *>> $Log
    }
} catch {
    $_ | Out-String | Add-Content -LiteralPath $Log
    exit 1
}

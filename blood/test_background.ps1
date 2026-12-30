param(
    [ValidateSet('Check','Native','Release','Delayed','Listing','Comparison','SearchBench','StartupSmoke','StartupBench','Bin','Clean','All')]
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
        $code = [ArkeTestDesktop]::Run((Get-Process -Id $PID).Path, $arguments, 1200000)
        Get-Content -LiteralPath $output
        if ($code) { throw "Background suite $Suite exited $code" }
    } finally { [IO.File]::Delete($output) }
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
    if ($Suite -eq 'Clean') {
        # Test committed sources with isolated package and compiler caches.
        $work = [IO.Directory]::CreateTempSubdirectory('ArkeClean-').FullName
        try {
            $zip = Join-Path $work 'source.zip'
            Invoke-Checked git archive --format=zip -o $zip HEAD -- . ':(exclude)*.rs'
            [IO.Compression.ZipFile]::ExtractToDirectory($zip, "$work/source")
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
    if ($Suite -eq 'SearchBench') {
        Invoke-Checked blood build arke.search_bench.main --release -o search_bench.exe
        Invoke-Checked python bench_search.py
    }
    if ($Suite -in 'StartupSmoke','StartupBench','All') {
        Invoke-Checked blood build arke.startup_bench.main --release -o startup_bench.exe
        $env:ARKE_TEST_DESKTOP = $IsolatedDesktop
        if ($Suite -eq 'StartupBench') { Invoke-Checked python bench_startup.py }
        else { Invoke-Checked python bench_startup.py --smoke }
    }
    if ($Suite -in 'Listing','Comparison','All') {
        Invoke-Checked blood build arke.main --release -o arke.exe
        Invoke-Checked python test_listing.py
    }
    if ($Suite -eq 'Comparison') {
        Invoke-Checked rustc --test ../crates/core/src/wildcard.rs -o tests.exe
        Invoke-Checked ./tests.exe
        Invoke-Checked rustc --edition 2024 -O reference.rs -o reference.exe
        Invoke-Checked python compare.py
    }
    if ($Suite -eq 'Bin') {
        Invoke-Checked blood build --release -o explorer.exe
        & "$PSScriptRoot/test_desktop.ps1" -BinOnly *>> $Log
    }
    if ($Suite -in 'Release','All') {
        Invoke-Checked blood build --release -o explorer.exe
        & "$PSScriptRoot/test_desktop.ps1" *>> $Log
    }
    if ($Suite -in 'Delayed','All') {
        Invoke-Checked blood build arke.delayed.main -o delayed.exe
        & "$PSScriptRoot/test_desktop.ps1" -Delayed *>> $Log
    }
} catch {
    $_ | Out-String | Add-Content -LiteralPath $Log
    exit 1
}

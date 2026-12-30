param(
    [ValidateSet('Check','Native','Release','Delayed','Listing','Comparison','SearchBench','Bin','All')]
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
    Invoke-Checked blood --frozen check
    if ($Suite -in 'Native','All') { Invoke-Checked blood test }
    if ($Suite -eq 'SearchBench') {
        Invoke-Checked blood build arke.search_bench.main --release -o search_bench.exe
        Invoke-Checked python bench_search.py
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

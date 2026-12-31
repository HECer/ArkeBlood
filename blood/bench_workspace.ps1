# Invoked by test_background.ps1 on the private desktop.
param([string]$IsolatedDesktop, [string]$Log, [string]$Work, [switch]$Selection, [switch]$SettingsBench)
$ErrorActionPreference = 'Stop'
if (![ArkeTestDesktop]::OnDesktop($IsolatedDesktop)) { throw 'Expected private desktop' }
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WorkspaceMouse {
    [StructLayout(LayoutKind.Sequential)] struct Point { public int x, y; }
    [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr w, ref Point p);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern IntPtr SendMessage(IntPtr w, uint msg, IntPtr buttons, IntPtr point);
    public static void Key(IntPtr w, int vk) {
        SendMessage(w,0x100,(IntPtr)vk,(IntPtr)1);
        SendMessage(w,0x101,(IntPtr)vk,new IntPtr(unchecked((int)0xC0000001)));
    }
    public static void Click(IntPtr w, int x, int y) {
        var p = new Point { x=x, y=y };
        if (!ScreenToClient(w, ref p)) throw new Exception("Test window disappeared");
        var pos = (IntPtr)((p.y << 16) | (p.x & 65535));
        SendMessage(w,0x200,IntPtr.Zero,pos);
        SendMessage(w,0x201,(IntPtr)1,pos);
        SendMessage(w,0x202,IntPtr.Zero,pos);
    }
}
'@
$env:BLOOD_UI_FORCE_WARP = '1'
$element = [System.Windows.Automation.AutomationElement]
$scope = [System.Windows.Automation.TreeScope]::Descendants

function Wait-WorkspaceControl([string]$name) {
    $condition = [System.Windows.Automation.PropertyCondition]::new($element::NameProperty, $name)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($app.HasExited) { throw "Workspace exited with $($app.ExitCode)" }
        $node = $tree.FindFirst($scope, $condition)
        if ($node) { return $node }
        Start-Sleep -Milliseconds 10
    } while ($clock.ElapsedMilliseconds -lt 20000)
    throw "Missing $name in $variant"
}

function Invoke-WorkspaceControl([string]$name) {
    $node = Wait-WorkspaceControl $name
    $target = Get-WorkspacePoint $node
    [WorkspaceMouse]::Click($window, $target.X, $target.Y)
}

function Get-WorkspacePoint($node) {
    if ($window -ne [ArkeTestDesktop]::BrowserWindow($app.Id)) { throw 'Test window changed' }
    $rect = $node.Current.BoundingRectangle
    if ($rect.IsEmpty -or $rect.Width -lt 2 -or $rect.Height -lt 2) { throw 'Empty click target' }
    return [pscustomobject]@{ X=$rect.Left + $rect.Width / 2; Y=$rect.Top + $rect.Height / 2 }
}

function Measure-ListInput([string]$variant, [int]$round) {
    $inPage = @()
    $crossing = @()
    $paging = @()
    # Resolve input and expected output before starting each timer.
    if ($SettingsBench -or $variant -eq 'current') {
        foreach ($i in 0..119) {
            $down = $i -lt 100 -or $i % 2 -eq 0
            $key = if ($down) { 40 } else { 38 }
            $index = if ($i -lt 100) { $i } elseif ($down) { 100 } else { 99 }
            $expected = 'Deselect {0:00000}.txt' -f $index
            if ($window -ne [ArkeTestDesktop]::BrowserWindow($app.Id)) { throw 'Test window changed' }
            $timer = [Diagnostics.Stopwatch]::StartNew()
            [WorkspaceMouse]::Key($window, $key)
            $null = Wait-WorkspaceControl $expected
            $elapsed = $timer.Elapsed.TotalMilliseconds
            if ($i -lt 100) { $inPage += $elapsed } else { $crossing += $elapsed }
        }
    }
    foreach ($i in 0..19) {
        $name = if ($i % 2) { 'Previous' } else { 'Next' }
        $expected = if ($i % 2) { 'Select 00000.txt' } else { 'Select 00100.txt' }
        $point = Get-WorkspacePoint (Wait-WorkspaceControl $name)
        $timer = [Diagnostics.Stopwatch]::StartNew()
        [WorkspaceMouse]::Click($window, $point.X, $point.Y)
        $null = Wait-WorkspaceControl $expected
        $paging += $timer.Elapsed.TotalMilliseconds
    }
    $app.Refresh()
    $peak = $app.PeakWorkingSet64 / 1MB
    if (![ArkeTestDesktop]::CloseBrowser($app.Id, $window) -or !$app.WaitForExit(15000) -or $app.ExitCode) {
        throw 'Listing did not exit cleanly'
    }
    $sortedInput = @($inPage | Sort-Object)
    $tail = if ($sortedInput.Count) { $sortedInput[94] } else { 'n/a' }
    Add-Content -LiteralPath $Log -Value "$variant round $round startup_ms $startup key_p95_ms $tail peak_MiB $peak"
    return [pscustomobject]@{ variant=$variant; startup=$startup; peak=$peak; inPage=$inPage; crossing=$crossing; paging=$paging }
}

function Write-ListSummary($rows) {
    foreach ($variant in 'before','current') {
        $group = @($rows | Where-Object variant -eq $variant)
        if ($group.Count -ne 6) { throw 'Incomplete benchmark' }
        foreach ($metric in 'startup','peak','inPage','crossing','paging') {
            $data = @($group | ForEach-Object { $_.$metric } | Sort-Object)
            $count = $data.Count
            if (!$SettingsBench -and !$count -and $variant -eq 'before' -and $metric -in 'inPage','crossing') { continue }
            $expected = switch ($metric) { startup {6} peak {6} inPage {600} default {120} }
            if ($count -ne $expected) { throw "Incomplete $variant $metric sample" }
            $mid = $count / 2
            $median = ($data[$mid-1] + $data[$mid]) / 2
            $p95 = $data[[Math]::Ceiling($count * 0.95)-1]
            Add-Content -LiteralPath $Log -Value "$variant $metric n=$count median=$median p95=$p95 max=$($data[-1])"
        }
    }
}

function Measure-Workspace([string]$variant, [int]$round) {
    $split = $variant -eq 'split'
    $exe = if ($variant -eq 'before') { $previous } else { $current }
    $base = Join-Path $Work ("ArkePreferences-" + [guid]::NewGuid().ToString("N"))
    $created = New-Item -ItemType Directory -Path $base -ErrorAction Stop
    if ($created.LinkType -or (Get-ChildItem -LiteralPath $base -Force)) { throw 'Invalid benchmark profile' }
    $env:ARKE_BLOOD_TEST_ROOT = [ArkeTestDesktop]::ProfilePath($base)
    if ($SettingsBench) {
        $profileDir = New-Item -ItemType Directory -Path (Join-Path $base 'ArkeBlood') -ErrorAction Stop
        $data = '{"version":1,"revision":1,"language":"en","show_hidden":false,"hide_dotfiles":false,"folders":"first"}'
        [IO.File]::WriteAllText((Join-Path $profileDir.FullName 'settings.json'), $data)
    }
    $start = [Diagnostics.Stopwatch]::StartNew()
    $app = [ArkeTestDesktop]::Launch($IsolatedDesktop, $exe, ('"' + $folder + '"'), $Log)
    try {
        do {
            if ($app.HasExited -or $start.ElapsedMilliseconds -gt 30000) { throw 'Startup failed' }
            $window = [ArkeTestDesktop]::BrowserWindow($app.Id)
            if ($window -ne [IntPtr]::Zero) {
                $tree = $element::FromHandle($window)
                if ($tree.Current.ProcessId -eq $app.Id -and
                    $tree.FindFirst([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) { break }
            }
            Start-Sleep -Milliseconds 10
        } while ($true)
        if ($Selection) {
            $null = Wait-WorkspaceControl 'Select 00000.txt'
            $startup = $start.Elapsed.TotalMilliseconds
            Start-Sleep -Milliseconds 500
            return Measure-ListInput $variant $round
        }
        $null = Wait-WorkspaceControl 'Select 000.txt'
        $startup = $start.Elapsed.TotalMilliseconds
        for ($i = 2; $i -le 20; $i++) {
            Invoke-WorkspaceControl 'New tab here'
            $null = Wait-WorkspaceControl "● $i books"
        }
        $null = Wait-WorkspaceControl 'Select 000.txt'
        if ($variant -eq 'before') { Invoke-WorkspaceControl 'target  /' }
        else { Invoke-WorkspaceControl 'Open target' }
        $null = Wait-WorkspaceControl '● 20 target'
        $null = Wait-WorkspaceControl 'Select result000.txt'
        if ($split) {
            Invoke-WorkspaceControl Split
            $null = Wait-WorkspaceControl 'Right result000.txt'
        }
        Invoke-WorkspaceControl '19 books'
        $null = Wait-WorkspaceControl '● 19 books'
        $null = Wait-WorkspaceControl 'Select 000.txt'
        # Resolve the click target before timing. Send messages only to the
        # fixture window and include the wait for the new accessibility tree.
        Start-Sleep -Milliseconds 500
        $node = Wait-WorkspaceControl '20 target'
        $target = Get-WorkspacePoint $node
        $timer = [Diagnostics.Stopwatch]::StartNew()
        [WorkspaceMouse]::Click($window, $target.X, $target.Y)
        $null = Wait-WorkspaceControl '● 20 target'
        if ($split) {
            $null = Wait-WorkspaceControl 'Left result000.txt'
            $null = Wait-WorkspaceControl 'Right result000.txt'
        } else {
            $null = Wait-WorkspaceControl 'Select result000.txt'
        }
        $latency = $timer.Elapsed.TotalMilliseconds
        $app.Refresh()
        $peak = $app.PeakWorkingSet64 / 1MB
        if (![ArkeTestDesktop]::CloseBrowser($app.Id, $window) -or !$app.WaitForExit(15000) -or $app.ExitCode) {
            throw 'Workspace did not exit cleanly'
        }
        $row = [pscustomobject]@{ variant=$variant; round=$round; startup=[Math]::Round($startup,2)
            activation=[Math]::Round($latency,2); peak=[Math]::Round($peak,2) }
        Add-Content -LiteralPath $Log -Value ($row | ConvertTo-Json -Compress)
        return $row
    } finally {
        if (!$app.HasExited) { $app.Kill(); $app.WaitForExit() }
        $app.Dispose()
    }
}

$previous = Join-Path $Work 'source/before.exe'
$current = Join-Path $Work 'source/current.exe'
$folder = Join-Path $Work 'books'
if ($Selection) {
    [void][IO.Directory]::CreateDirectory($folder)
    for ($n = 0; $n -lt 100000; $n++) {
        [IO.File]::WriteAllText((Join-Path $folder ('{0:00000}.txt' -f $n)), '')
    }
    $variants = @('before','current')
    $rows = foreach ($round in 0..6) {
        foreach ($index in 0..1) {
            $row = Measure-Workspace $variants[($round + $index) % 2] $round
            if ($round -gt 0) { $row }
        }
    }
    Write-ListSummary $rows
    return
}
[void][IO.Directory]::CreateDirectory($folder)
$destination = Join-Path $folder 'target'
[void][IO.Directory]::CreateDirectory($destination)
foreach ($n in 0..126) { [IO.File]::WriteAllText((Join-Path $folder ('{0:000}.txt' -f $n)), '') }
foreach ($n in 0..127) { [IO.File]::WriteAllText((Join-Path $destination ('result{0:000}.txt' -f $n)), '') }
$variants = @('before','single','split')
$rows = foreach ($round in 0..6) {
    foreach ($index in 0..2) {
        $row = Measure-Workspace $variants[($round + $index) % 3] $round
        if ($round -gt 0) { $row }
    }
}
foreach ($variant in $variants) {
    $values = $rows | Where-Object variant -eq $variant
    if ($values.Count -ne 6) { throw 'Incomplete benchmark' }
    foreach ($metric in 'startup','activation','peak') {
        $sorted = $values.$metric | Sort-Object
        $median = ($sorted[2] + $sorted[3]) / 2
        Add-Content -LiteralPath $Log -Value "$variant $metric $median"
    }
}

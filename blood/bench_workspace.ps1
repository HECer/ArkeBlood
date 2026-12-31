# Invoked by test_background.ps1 on the private desktop.
param([string]$IsolatedDesktop, [string]$Log, [string]$Work)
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

function Measure-Workspace([string]$variant, [int]$round) {
    $split = $variant -eq 'split'
    $exe = if ($variant -eq 'before') { $previous } else { $current }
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
        $null = Wait-WorkspaceControl 'Select 000.txt'
        $startup = $start.Elapsed.TotalMilliseconds
        for ($i = 2; $i -le 20; $i++) {
            Invoke-WorkspaceControl 'New tab here'
            $null = Wait-WorkspaceControl "● $i books"
        }
        $null = Wait-WorkspaceControl 'Select 000.txt'
        Invoke-WorkspaceControl 'target  /'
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

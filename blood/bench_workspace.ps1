# Invoked by test_background.ps1 on the private desktop.
param([string]$IsolatedDesktop, [string]$Log, [string]$Work)
$ErrorActionPreference = 'Stop'
if (![ArkeTestDesktop]::OnDesktop($IsolatedDesktop)) { throw 'Expected private desktop' }
Add-Type -AssemblyName UIAutomationClient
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
    $node.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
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
        if ($split) {
            Invoke-WorkspaceControl Split
            $null = Wait-WorkspaceControl 'Right 000.txt'
        }
        Invoke-WorkspaceControl '19 books'
        $null = Wait-WorkspaceControl '● 19 books'
        $null = Wait-WorkspaceControl 'Select 000.txt'
        # Start from a settled, unsplit tab in every variant. Resolve the
        # invocation pattern before timing, then wait for the activated view.
        Start-Sleep -Milliseconds 500
        $node = Wait-WorkspaceControl '20 books'
        $pattern = $node.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $pattern.Invoke()
        $null = Wait-WorkspaceControl '● 20 books'
        if ($split) {
            $null = Wait-WorkspaceControl 'Left 000.txt'
            $null = Wait-WorkspaceControl 'Right 000.txt'
        } else {
            $null = Wait-WorkspaceControl 'Select 000.txt'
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
foreach ($n in 0..127) { [IO.File]::WriteAllText((Join-Path $folder ('{0:000}.txt' -f $n)), '') }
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

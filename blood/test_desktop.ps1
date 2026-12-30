# Run in a Windows desktop session after building explorer.exe.
param([switch]$Delayed)
$binary = if ($Delayed) { "delayed.exe" } else { "explorer.exe" }
$ErrorActionPreference = 'Stop'
$root = [System.IO.Directory]::CreateTempSubdirectory('Arke UI ').FullName
$p = $null
try {
    $child = Join-Path $root '資料'
    [void][System.IO.Directory]::CreateDirectory($child)
    foreach ($number in 1..101) {
        [System.IO.File]::WriteAllText((Join-Path $child "item$number.txt"), '')
    }
    $p = Start-Process -FilePath "$PSScriptRoot/$binary" -ArgumentList ('"' + $root + '"') -PassThru
    for ($i = 0; $i -lt 100 -and $p.MainWindowHandle -eq [IntPtr]::Zero; $i++) {
        if ($p.HasExited) { throw "Window exited with $($p.ExitCode)" }
        Start-Sleep -Milliseconds 100
        $p.Refresh()
    }
    Add-Type -AssemblyName UIAutomationClient
    $element=[System.Windows.Automation.AutomationElement]
    $w=$element::FromHandle($p.MainWindowHandle)
    function Find-Control([string]$name) {
        $condition=[System.Windows.Automation.PropertyCondition]::new($element::NameProperty,$name)
        $w.FindFirst([System.Windows.Automation.TreeScope]::Descendants,$condition)
    }
    function Invoke-Control([string]$name) {
        $control=Find-Control $name
        $control.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    }
    function Wait-Control([string]$name) {
        for ($i = 0; $i -lt 60; $i++) {
            if (Find-Control $name) { return }
            Start-Sleep -Milliseconds 100
        }
        throw "Missing UI element $name"
    }
    if ($Delayed) {
        Wait-Control Cancel
        Invoke-Control Cancel
        for ($i = 0; $i -lt 60 -and (Find-Control Cancel); $i++) {
            Start-Sleep -Milliseconds 100
        }
        if (Find-Control Cancel) { throw "Cancel did not dismiss the pending read" }
        Invoke-Control Refresh
        Wait-Control '資料  /'
        if (Find-Control "Cannot read $root") { throw "Stale failure displayed" }
    }
    Wait-Control $root
    Wait-Control '資料  /'
    Invoke-Control '資料  /'
    Wait-Control $child
    Wait-Control '1–100 of 101 items'
    Invoke-Control Next
    Wait-Control 'item101.txt'
    # Changes must refresh the visible page without resetting it.
    $last = Join-Path $child 'item101.txt'
    [System.IO.File]::WriteAllText($last, '1234567')
    [System.IO.File]::SetLastWriteTimeUtc($last, [datetime]'2025-03-04T05:06:07Z')
    Wait-Control '7 bytes    2025-03-04 05:06:07 UTC'
    Wait-Control '101–101 of 101 items'
    [System.IO.File]::WriteAllText((Join-Path $child 'item102.txt'), 'x')
    Wait-Control 'item102.txt'
    Wait-Control '101–102 of 102 items'
    Invoke-Control Previous
    Wait-Control 'item1.txt'
    Invoke-Control Next
    Wait-Control 'item102.txt'
    [System.IO.File]::Delete($last)
    [System.IO.File]::Delete((Join-Path $child 'item102.txt'))
    Wait-Control '100 items'
    Wait-Control 'item1.txt'
    Invoke-Control Back
    Wait-Control $root
    Wait-Control '資料  /'
    Invoke-Control '資料  /'
    Wait-Control $child
    Invoke-Control Up
    Wait-Control $root
    # Leaving a folder releases its watcher. Windows can then rename it.
    $moved = Join-Path $root 'renamed'
    for ($i = 0; $i -lt 50; $i++) {
        try {
            [System.IO.Directory]::Move($child, $moved)
            break
        } catch [System.IO.IOException] {
            Start-Sleep -Milliseconds 100
        }
    }
    Wait-Control 'renamed  /'
    $file = Join-Path $root 'updated.txt'
    [System.IO.File]::WriteAllText($file, '')
    Wait-Control 'updated.txt'
    [System.IO.File]::Move($file, (Join-Path $root 'moved.txt'))
    Wait-Control 'moved.txt'
    [System.IO.File]::Delete((Join-Path $root 'moved.txt'))
    Wait-Control '1 item'
    [System.IO.File]::WriteAllText($file, '')
    Invoke-Control Refresh
    Wait-Control 'updated.txt'
    [System.IO.File]::SetAttributes($file, [System.IO.FileAttributes]::Hidden)
    Invoke-Control Refresh
    Wait-Control '1 item'
    Invoke-Control 'Show hidden'
    Wait-Control 'Hide hidden'
    Wait-Control '2 items'
    if (!$p.CloseMainWindow() -or !$p.WaitForExit(5000) -or $p.ExitCode -ne 0) {
        throw 'Explorer did not exit cleanly'
    }
    Write-Output 'Desktop navigation passed'
} finally {
    if ($p -and !$p.HasExited) { $p.Kill(); $p.WaitForExit() }
    $dir = Get-Item -LiteralPath $root
    if ($dir.FullName -eq $root -and !$dir.LinkType -and
        !(Get-ChildItem -LiteralPath $root -Recurse -Force -Attributes ReparsePoint)) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

# Launch the driver and application on an isolated, noninteractive desktop.
param([switch]$ShutdownOnly, [switch]$WorkspaceOnly, [switch]$BinOnly, [switch]$MovesOnly, [switch]$IndexOnly, [switch]$PackOnly, [switch]$Delayed, [string]$IsolatedDesktop, [string]$Log,
      [ValidateSet('de-AT','zh-Hant-CN')][string]$Locale, [switch]$Portable)
$ErrorActionPreference = 'Stop'
if (-not ('ArkeTestDesktop' -as [type])) { Add-Type -Path "$PSScriptRoot/TestDesktop.cs" }
if (!$IsolatedDesktop) {
    $logPath = [System.IO.Path]::GetTempFileName()
    try {
        $arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -File "' + $PSCommandPath + '" -Log "' + $logPath + '"'
        if ($WorkspaceOnly) { $arguments += ' -WorkspaceOnly' }
        if ($IndexOnly) { $arguments += ' -IndexOnly' }
        if ($PackOnly) { $arguments += ' -PackOnly' }
        if ($Portable) { $arguments += ' -Portable' }
        if ($ShutdownOnly) { $arguments += ' -ShutdownOnly' }
        if ($BinOnly) { $arguments += ' -BinOnly' }
        if ($MovesOnly) { $arguments += ' -MovesOnly' }
        if ($Delayed) { $arguments += ' -Delayed' }
        if ($Locale) { $arguments += " -Locale $Locale" }
        try {
            $code = [ArkeTestDesktop]::Run((Get-Process -Id $PID).Path, $arguments, 480000)
        } catch {
            throw "$_ Last desktop steps: $(Get-Content -LiteralPath $logPath -Tail 6)"
        }
        if ($code -ne 0) { throw "Isolated desktop test exited $code. $(Get-Content -Raw -LiteralPath $logPath)" }
        Get-Content -LiteralPath $logPath | Where-Object { $_ -like 'Preview link fixture*' }
        Write-Output 'Isolated desktop navigation passed'
    } finally {
        [System.IO.File]::Delete($logPath)
    }
    return
}
if (![ArkeTestDesktop]::OnDesktop($IsolatedDesktop)) { throw 'Desktop isolation failed' }
# Keep UI automation independent of the interactive session's graphics driver.
$env:BLOOD_UI_FORCE_WARP = '1'
$env:ARKE_LANG = if ($Locale) { $Locale } else { 'en' }
$binary = if ($Delayed -or $ShutdownOnly) { "delayed.exe" } else { "explorer.exe" }
$ErrorActionPreference = 'Stop'
$root = [System.IO.Directory]::CreateTempSubdirectory('Arke UI ').FullName
$profileRoot = $null
$p = $null
try {
    $profileRoot = [IO.Directory]::CreateTempSubdirectory('ArkePreferences-').FullName
    $profileDir = Get-Item -LiteralPath $profileRoot
    if ($profileDir.LinkType -or (Get-ChildItem -LiteralPath $profileRoot -Force)) { throw 'Invalid test profile' }
    $env:ARKE_BLOOD_TEST_ROOT = [ArkeTestDesktop]::ProfilePath($profileRoot)
    if ($IndexOnly -or $PackOnly) { $root = [ArkeTestDesktop]::ProfilePath($root) }
    Add-Content -LiteralPath $Log -Value "Fixture $root"
    $child = Join-Path $root '資料'
    [void][System.IO.Directory]::CreateDirectory($child)
    foreach ($number in 1..101) {
        [System.IO.File]::WriteAllText((Join-Path $child "item$number.txt"), '')
    }
    $launchArgs = if ($ShutdownOnly) { '--held-write' } else { '"' + $root + '"' }
    $exe = Join-Path $PSScriptRoot $binary
    $oldPath = $env:PATH
    $oldCwd = [Environment]::CurrentDirectory
    try {
        if ($Portable) {
            $exe = Join-Path $env:ARKE_PORTABLE_TEST_DIR 'ArkeBlood.exe'
            if ($Locale -ne 'de-AT' -or !(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Invalid portable smoke test' }
            $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
            [Environment]::CurrentDirectory = [IO.Directory]::CreateDirectory("$profileRoot/cwd").FullName
        }
        $p = [ArkeTestDesktop]::Launch($IsolatedDesktop, $exe, $launchArgs, $Log)
    } finally {
        [Environment]::CurrentDirectory = $oldCwd
        $env:PATH = $oldPath
    }
    Add-Type -AssemblyName UIAutomationClient
    $element=[System.Windows.Automation.AutomationElement]
    # A UIA handle obtained before the provider starts may have no descendants.
    # Reconnect until the first control is available, always on this process.
    $w = $null
    for ($i = 0; $i -lt 200; $i++) {
        $p.Refresh()
        if ($p.HasExited) { throw "Application exited during startup with $($p.ExitCode)" }
        $window = [ArkeTestDesktop]::BrowserWindow($p.Id)
        if ($window -ne [IntPtr]::Zero) {
            $candidate = $element::FromHandle($window)
            if ($candidate.Current.ProcessId -eq $p.Id -and
                $candidate.FindFirst([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
                $w = $candidate
                break
            }
        }
        Start-Sleep -Milliseconds 100
    }
    if (!$w) { throw "No automation children for $binary (Arke handle $window, main title $($p.MainWindowTitle))" }
    function Find-Control([string]$name) {
        $condition=[System.Windows.Automation.PropertyCondition]::new($element::NameProperty,$name)
        $w.FindFirst([System.Windows.Automation.TreeScope]::Descendants,$condition)
    }
    function Invoke-Control([string]$name) {
        Add-Content -LiteralPath $Log -Value "Invoke $name"
        $control=Find-Control $name
        $control.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    }
    function Wait-Control([string]$name) {
        for ($i = 0; $i -lt 60; $i++) {
            if ($p.HasExited) { throw "Application exited with $($p.ExitCode) while waiting for $name" }
            if (Find-Control $name) { return }
            Start-Sleep -Milliseconds 100
        }
        $labels = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) |
            ForEach-Object { $_.Current.Name } | Select-Object -Last 8
        throw "Missing UI element $name. Last controls $labels"
    }
    # Blood 0.0.26 exposes text fields through a read-only UIA value.
    # Route input to our window only, independently of desktop focus.
    if (-not ('ArkeInput' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class ArkeInput {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern bool PostMessage(IntPtr w, uint m, IntPtr a, IntPtr b);
    [StructLayout(LayoutKind.Sequential)] public struct Point { public int x, y; }
    [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr w, ref Point p);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr w, uint m, IntPtr a, IntPtr b);
    public static void Middle(IntPtr w, int x, int y) {
        var p = new Point{x=x,y=y};
        if (!ScreenToClient(w, ref p)) throw new Exception("No test window");
        IntPtr pos = (IntPtr)((p.y << 16) | (p.x & 65535));
        SendMessage(w,0x200,IntPtr.Zero,pos);
        SendMessage(w,0x207,(IntPtr)16,pos);
        SendMessage(w,0x208,IntPtr.Zero,pos);
    }
    public static void Click(IntPtr w, int x, int y, int count) {
        var p = new Point{x=x,y=y};
        if (!ScreenToClient(w, ref p)) throw new Exception("No test window");
        IntPtr pos = (IntPtr)((p.y << 16) | (p.x & 65535));
        SendMessage(w,0x200,IntPtr.Zero,pos);
        for (int i=0; i<count; i++) {
            if (!PostMessage(w,0x201,(IntPtr)1,pos) || !PostMessage(w,0x202,IntPtr.Zero,pos))
                throw new Exception("Test window rejected click");
        }
    }
    public static void Character(IntPtr w, char c) {
        SendMessage(w,0x102,(IntPtr)c,(IntPtr)1);
    }
    public static void Key(IntPtr w, int vk) {
        SendMessage(w,0x100,(IntPtr)vk,(IntPtr)1);
        SendMessage(w,0x101,(IntPtr)vk,(IntPtr)1);
    }
    public static void Type(IntPtr w, int x, int y, int count, string text) {
        var p = new Point{x=x,y=y};
        if (!ScreenToClient(w, ref p)) throw new Exception("No test window");
        IntPtr pos = (IntPtr)((p.y << 16) | (p.x & 65535));
        SendMessage(w,0x200,IntPtr.Zero,pos);
        SendMessage(w,0x201,(IntPtr)1,pos);
        SendMessage(w,0x202,IntPtr.Zero,pos);
        SendMessage(w,0x100,(IntPtr)0x23,(IntPtr)1);
        SendMessage(w,0x101,(IntPtr)0x23,(IntPtr)1);
        for(int i=0;i<count;i++) {
            SendMessage(w,0x100,(IntPtr)8,(IntPtr)1);
            SendMessage(w,0x101,(IntPtr)8,(IntPtr)1);
        }
        foreach(char c in text) SendMessage(w,0x102,(IntPtr)c,(IntPtr)1);
    }
}
'@
    }
    if ($ShutdownOnly) {
        Wait-Control 'Stop copy'
        if (![ArkeTestDesktop]::CloseBrowser($p.Id, $window)) { throw 'Close never posted' }
        Wait-Control Stay
        Invoke-Control Stay
        Wait-Control 'Stop copy'
        if (![ArkeTestDesktop]::CloseBrowser($p.Id, $window)) { throw 'Second close never posted' }
        Wait-Control 'Stop and close'
        Invoke-Control 'Stop and close'
        Wait-Control 'Stopped after one file'
        Invoke-Control 'Close window'
        if (!$p.WaitForExit(15000) -or $p.ExitCode -ne 0) { throw 'Acknowledgement did not finish shutdown' }
        return
    }
    if ($Delayed) {
        Wait-Control Cancel
        Invoke-Control Cancel
        for ($i = 0; $i -lt 60 -and (Find-Control Cancel); $i++) {
            Start-Sleep -Milliseconds 100
        }
        if (Find-Control Cancel) { throw "Cancel did not dismiss the pending read" }
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Key($window, 0x74) # F5 retries the cancelled initial read.
        Wait-Control '資料  /'
        if (Find-Control "Cannot read $root") { throw "Stale failure displayed" }
    }
    Wait-Control $root
    Wait-Control '資料  /'
    . "$PSScriptRoot/move_checks.ps1"
    function Close-TestWindow {
        if (![ArkeTestDesktop]::CloseBrowser($p.Id, $window)) { throw "No Arke window for $($p.Id)" }
        if (!$p.WaitForExit(15000)) { throw "Shutdown timed out for $($p.Id)" }
        if ($p.ExitCode -ne 0) { throw "Explorer exit code $($p.ExitCode)" }
    }
    function Set-NameField([string]$text, [string]$label="Name") {
        Wait-Control $label
        $field = Find-Control $label
        $value = $field.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
        $bounds = $field.Current.BoundingRectangle
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Type($window, $bounds.Left + 8, $bounds.Top + 12, $value.Current.Value.Length, $text)
        for ($i = 0; $i -lt 50; $i++) {
            if ($value.Current.Value -ceq $text) { return }
            Start-Sleep -Milliseconds 50
        }
        throw "Editor did not accept $text, got $($value.Current.Value)"
    }
    if ($Locale) {
        if ($Locale -eq 'de-AT') { Wait-Control 'Name · Aufsteigend'; Wait-Control 'Größe' }
        else { Wait-Control '名稱 · 遞增'; Wait-Control '大小' }
        $labels = if ($Locale -eq 'de-AT') {
            'Zurück','Nach oben','Öffnen 資料','Suche','1 Element','Registerkarten','Registerkarte duplizieren','Auswahl umkehren','Neue Registerkarte hier'
        } else {
            '返回','上一層','開啟 資料','搜尋','1 個項目','分頁','複製分頁','反向選取','在目前的資料夾開新分頁'
        }
        foreach ($i in 0,1,2,3,4,5,7,8) { Wait-Control $labels[$i] }
        Invoke-Control $labels[5]
        Wait-Control $labels[6]
        Invoke-Control $labels[5]
        Invoke-Control $labels[2]
        Wait-Control $child
        Invoke-Control $labels[1]
        Wait-Control $labels[4]
        Invoke-Control $labels[3]
        Set-NameField 'dm:1990' 'Search names'
        Invoke-Control Filter
        $empty = if ($Locale -eq 'de-AT') { "0 Elemente" } else { '0 個項目' }
        Wait-Control $empty
        $range = if ($Locale -eq 'de-AT') { 'dm:gestern..heute' } else { 'dm:昨天..今天' }
        Set-NameField $range 'Search names'
        Invoke-Control Filter
        Wait-Control '資料  /'
        Invoke-Control 'Close search'
        Wait-Control $labels[4]
        if ($Portable) {
            Invoke-Control 'Einstellungen'
            Wait-Control 'Copyright (C) 2026 Koimsurai'
            Wait-Control 'Modified version of Arke · 2026-12-31'
            Invoke-Control 'Abbrechen'
            Wait-Control $labels[4]
        }
        Close-TestWindow
        return
    }
    if ($BinOnly) {
        . "$PSScriptRoot/recycle_checks.ps1"
        Test-RecycleHistory $root
        Close-TestWindow
        return
    }
    if ($MovesOnly) {
        Test-MoveHistory $root
        Close-TestWindow
        return
    }
    function Send-BrowserKey([int]$key) {
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Key($window, $key)
    }
    function Wait-BrowserTitle([string]$expected) {
        for ($attempt = 0; $attempt -lt 60; $attempt++) {
            $actual = [ArkeTestDesktop]::Caption($p.Id, $window)
            if ($actual -ceq $expected) { return }
            Start-Sleep -Milliseconds 100
        }
        throw "Expected window title '$expected', got '$actual'"
    }
    $rootName = [IO.Path]::GetFileName($root)
    Wait-BrowserTitle "$rootName - Arke"
    if ($PackOnly) {
        Wait-Control 'Select 資料'
        Invoke-Control 'Select 資料'
        Wait-Control 'Create ZIP'
        Invoke-Control 'Create ZIP'
        Wait-Control 'Cancel ZIP'
        Invoke-Control 'Cancel ZIP'
        Wait-Control 'Deselect 資料'
        $created = Join-Path $root '資料.zip'
        if (Test-Path -LiteralPath $created) { throw 'Cancel created a ZIP' }
        Invoke-Control 'Create ZIP'
        Wait-Control 'Create archive'
        Invoke-Control 'Create archive'
        Wait-Control 'Deselect 資料.zip'
        $archive = [IO.Compression.ZipFile]::OpenRead($created)
        try {
            if ($archive.Entries.Count -ne 102 -or !$archive.GetEntry('資料/item101.txt')) {
                throw 'Missing nested ZIP members'
            }
        } finally { $archive.Dispose() }
        Invoke-Control 'Browse ZIP 資料.zip'
        Wait-Control '資料  /'
        Invoke-Control '資料  /'
        Wait-Control 'View item1.txt'
        Invoke-Control 'Close ZIP'
        Wait-Control 'Open 資料'
        Invoke-Control 'Open 資料'
        Wait-Control 'Select item1.txt'
        Invoke-Control Search
        Set-NameField 'ext:txt' 'Search names'
        Invoke-Control Filter
        Wait-Control 'Select item1.txt'
        Invoke-Control 'Select item1.txt'
        Wait-Control 'Create ZIP'
        Invoke-Control 'Create ZIP'
        Wait-Control 'Create archive'
        Invoke-Control 'Create archive'
        Wait-Control 'Deselect item1.zip'
        Close-TestWindow
        return
    }
    if ($IndexOnly) {
        Wait-Control Search
        Invoke-Control Search
        Wait-Control 'Indexed locations'
        Invoke-Control 'Indexed locations'
        Wait-Control 'Add current folder'
        Invoke-Control 'Add current folder'
        Wait-Control 'Confirm indexing'
        # A provider may lose the button as the confirmation view closes.
        # Never submit twice. Require the enrolled state in this fresh profile.
        try { Invoke-Control 'Confirm indexing' }
        catch [System.Management.Automation.MethodInvocationException] {
            Add-Content -LiteralPath $Log -Value "Confirm indexing Invoke failed. Checking enrollment. $_"
        }
        Wait-Control 'Search indexed locations'
        if (Find-Control 'Confirm indexing') { throw 'Confirmation remained open after enrolling' }
        Set-NameField 'content:secret' 'Search indexed locations'
        Invoke-Control 'Search index'
        Wait-Control 'Use Filter or Search subfolders to search file contents.'
        Set-NameField 'ext:txt' 'Search indexed locations'
        Invoke-Control 'Search index'
        Wait-Control 'Next'
        Invoke-Control 'Next'
        $prefix = $root.Replace('\', '/')
        $hit = "Show in folder $prefix/資料/item101.txt"
        Wait-Control $hit
        Invoke-Control $hit
        Wait-Control 'Deselect item101.txt'
        Invoke-Control Back
        Wait-Control $hit
        Invoke-Control 'Pause indexing'
        Wait-Control 'Resume indexing'
        Invoke-Control 'Search index'
        Wait-Control 'Next'
        Invoke-Control 'Next'
        Wait-Control $hit
        $aclTool = Join-Path $env:SystemRoot 'System32/icacls.exe'
        try {
            & $aclTool $child /deny '*S-1-1-0:(RD)' /L | Out-Null
            if ($LASTEXITCODE) { throw 'Fixture access denial failed' }
            Wait-Control 'Incomplete results · some locations need verification'
            if (Find-Control $hit) { throw 'Access-denied indexed item still visible' }
        } finally {
            & $aclTool $child /remove:d '*S-1-1-0' /L | Out-Null
            if ($LASTEXITCODE) { throw 'Fixture access restore failed' }
        }
        Wait-Control 'Next'
        Invoke-Control 'Resume indexing'
        Wait-Control 'Pause indexing'
        Invoke-Control 'Clear index'
        Wait-Control 'Confirm removal'
        Invoke-Control 'Confirm removal'
        Wait-Control 'No indexed locations. Add a local NTFS folder to start.'
        if (!(Test-Path -LiteralPath (Join-Path $child 'item101.txt'))) { throw 'Clear removed source data' }
        Invoke-Control 'Close indexed locations'
        Wait-Control 'Close search'
        Close-TestWindow
        return
    }
    if ($WorkspaceOnly) {
        Send-BrowserKey 40
        Wait-Control 'Deselect 資料'
        Send-BrowserKey 13
        Wait-Control 'Select item1.txt'
        Send-BrowserKey 35
        Wait-Control 'Deselect item101.txt'
        Send-BrowserKey 38
        Wait-Control 'Deselect item100.txt'
        $row = (Find-Control 'Deselect item100.txt').Current.BoundingRectangle
        $frame = $w.Current.BoundingRectangle
        if ($row.IsEmpty -or $row.Height -lt 1 -or $row.Top -lt $frame.Top -or $row.Bottom -gt $frame.Bottom) {
            throw "Cursor did not scroll into view. Row $row in $frame"
        }
        Send-BrowserKey 36
        Wait-Control 'Deselect item1.txt'
        Send-BrowserKey 32
        Wait-Control 'Close preview'
        Send-BrowserKey 32
        Wait-Control 'Deselect item1.txt'
        Send-BrowserKey 27
        Wait-Control 'Select item1.txt'
        Send-BrowserKey 36
        Wait-Control 'Deselect item1.txt'
        Send-BrowserKey 0x71 # F2 opens the editor for the selected row.
        Wait-Control 'Rename item1.txt'
        Invoke-Control Cancel
        Wait-Control 'Deselect item1.txt'
        Invoke-Control Clear
        Wait-Control 'Select item1.txt'
        Invoke-Control Up
        Wait-Control 'Deselect 資料'
        Invoke-Control Clear
        Wait-Control 'Select 資料'
        $bounds = (Find-Control '資料  /').Current.BoundingRectangle
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Click($window, $bounds.Left + $bounds.Width / 2, $bounds.Top + $bounds.Height / 2, 2)
        Wait-Control $child
        Invoke-Control Up
        Wait-Control 'Deselect 資料'
        Invoke-Control Clear
        Wait-Control 'Select 資料'
        Invoke-Control 'Edit path'
        Set-NameField 'relative' 'Folder path'
        Invoke-Control Go
        Wait-Control 'Enter an absolute local folder path'
        Wait-BrowserTitle "$rootName - Arke"
        Invoke-Control 'Cancel edit'
        Wait-Control $root
        Invoke-Control 'Edit path'
        Set-NameField $child 'Folder path'
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Key($window, 13)
        Wait-Control $child
        Invoke-Control Tabs
        Wait-Control 'Back history'
        Invoke-Control 'Back history'
        Wait-Control "1  $root"
        Send-BrowserKey 27
        Wait-Control $child
        Invoke-Control Tabs
        Wait-Control 'Back history'
        Invoke-Control 'Back history'
        Wait-Control "1  $root"
        Invoke-Control "1  $root"
        Wait-Control $root
        Invoke-Control Tabs
        Wait-Control 'Forward history'
        Invoke-Control 'Forward history'
        Wait-Control "1  $child"
        Invoke-Control "1  $child"
        Wait-Control $child
        Invoke-Control Search
        Wait-Control 'Search names'
        $query = (Find-Control 'Search names').GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Character($window, 'a')
        [ArkeInput]::Character($window, 'b')
        [ArkeInput]::Key($window, 8)
        for ($i = 0; $i -lt 50 -and $query.Current.Value -cne 'a'; $i++) {
            Start-Sleep -Milliseconds 50
        }
        if ($query.Current.Value -cne 'a') { throw 'Search did not focus or Backspace left the editor' }
        Wait-Control $child
        Invoke-Control 'Close search'
        Wait-Control Search
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Key($window, 8)
        Wait-Control '資料  /'
        Wait-Control 'Deselect 資料'
        Invoke-Control Back
        Wait-Control $child
        Invoke-Control Forward
        Wait-Control '資料  /'
        Invoke-Control Tabs
        Wait-Control 'Go to folder'
        Invoke-Control 'Go to folder'
        Wait-Control "Tab 1  $root"
        Send-BrowserKey 13 # Empty chooser opens a new tab here.
        Wait-Control "● 2 $([System.IO.Path]::GetFileName($root))"
        Wait-Control '資料  /'
        Invoke-Control Tabs
        Wait-Control 'Go to folder'
        Invoke-Control 'Go to folder'
        Wait-Control "Tab 2  $root"
        Set-NameField $child 'Go to folder'
        Invoke-Control 'Open in split'
        Wait-Control 'Right pane active'
        Wait-Control 'Right item1.txt'
        Invoke-Control 'Close pane'
        Wait-Control '資料  /'
        # The two tabs have the same path. The numbered choice must still
        # activate the first tab, then Back must retrace that activation.
        Invoke-Control Tabs
        Wait-Control 'Go to folder'
        Invoke-Control 'Go to folder'
        Wait-Control "Tab 1  $root"
        Invoke-Control "Tab 1  $root"
        Wait-Control "● 1 $([System.IO.Path]::GetFileName($root))"
        Wait-Control '資料  /'
        Invoke-Control Back
        Wait-Control "● 2 $([System.IO.Path]::GetFileName($root))"
        Wait-Control '資料  /'
        Invoke-Control Back
        Wait-Control "● 1 $([System.IO.Path]::GetFileName($root))"
        Invoke-Control Forward
        Wait-Control "● 2 $([System.IO.Path]::GetFileName($root))"
        Invoke-Control 'Open 資料'
        Wait-Control $child
        Invoke-Control Tabs
        Wait-Control Pin
        Invoke-Control Pin
        Wait-Control '● ★ 1 資料'
        Invoke-Control 'Close tab'
        Wait-Control '資料  /'
        Invoke-Control Tabs
        Wait-Control Reopen
        Invoke-Control Reopen
        Wait-Control '● ★ 1 資料'
        Wait-Control 'Select item1.txt'
        Wait-BrowserTitle '資料 - Arke'
        Invoke-Control 'Close tab'
        Wait-Control '資料  /'
        Wait-BrowserTitle "$rootName - Arke"
        $bounds = (Find-Control '資料  /').Current.BoundingRectangle
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Middle($window, $bounds.Left + 8, $bounds.Top + 12)
        Wait-Control '2 資料'
        Wait-Control '資料  /'
        Invoke-Control '2 資料'
        Wait-Control 'Select item1.txt'
        Invoke-Control 'Close tab'
        Wait-Control '資料  /'
        Invoke-Control Split
        Wait-Control 'Left pane active'
        Wait-Control 'Right 資料  /'
        Invoke-Control 'Other pane'
        Wait-Control 'Right item1.txt'
        Wait-Control 'Left 資料  /'
        Invoke-Control 'New tab here'
        Wait-Control '資料  /'
        Invoke-Control Tabs
        Wait-Control 'Go to folder'
        Invoke-Control 'Go to folder'
        Wait-Control "Tab 1 other pane  $child"
        Invoke-Control "Tab 1 other pane  $child"
        Wait-Control 'Right pane active'
        Wait-Control 'Right item1.txt'
        Wait-BrowserTitle '資料 - Arke'
        # Traverse both panes, then leave the list stops and activate Back.
        Invoke-Control 'Focus Left pane'
        Wait-Control 'Left pane active'
        Wait-BrowserTitle "$rootName - Arke"
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Key($window, 9)
        Wait-Control 'Right pane active'
        Wait-BrowserTitle '資料 - Arke'
        [ArkeInput]::Key($window, 9)
        [ArkeInput]::Key($window, 13)
        Wait-Control "● 2 $([System.IO.Path]::GetFileName($root))"
        Wait-Control '資料  /'
        Invoke-Control Forward
        Wait-Control 'Right pane active'
        Wait-Control 'Right item1.txt'
        Invoke-Control 'Date modified'
        Wait-Control 'Date modified · Descending'
        Invoke-Control Name
        Wait-Control 'Name · Ascending'
        Invoke-Control Extension
        Wait-Control 'Extension · Ascending'
        Invoke-Control 'Focus Left pane'
        Wait-Control 'Left pane active'
        Wait-Control 'Name · Ascending'
        $leftFile = Join-Path $root 'added-left.txt'
        $rightFile = Join-Path $child 'added-right.txt'
        [IO.File]::WriteAllText($leftFile, 'left')
        [IO.File]::WriteAllText($rightFile, 'right')
        Wait-Control 'Left added-left.txt'
        Wait-Control 'Right added-right.txt'
        Invoke-Control 'Select Right added-right.txt'
        Wait-Control 'Right pane active'
        Wait-Control 'Extension · Ascending'
        Wait-Control 'Deselect Right added-right.txt'
        Invoke-Control 'Focus Left pane'
        Wait-Control 'Left pane active'
        if (Find-Control 'Copy (1)') { throw 'Selection leaked between panes' }
        if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
        [ArkeInput]::Key($window, 9)
        Wait-Control 'Right pane active'
        Wait-Control 'Copy (1)'
        $arrival = Join-Path $root 'added-right.txt'
        $duplicate = Join-Path $root 'added-right - Copy.txt'
        Invoke-Control 'Copy to other pane'
        Wait-Control 'Copy and skip conflicts'
        Invoke-Control Cancel
        Wait-Control 'Copy to other pane'
        if (Test-Path -LiteralPath $arrival) { throw 'Copy before confirmation' }
        Invoke-Control 'Copy to other pane'
        Wait-Control 'Copy and skip conflicts'
        Invoke-Control 'Copy and skip conflicts'
        Wait-Control 'Deselect Left added-right.txt'
        Wait-Control 'Bytes written · 5'
        if ([IO.File]::ReadAllText($arrival) -ne 'right') { throw 'Incorrect pane copy' }
        Invoke-Control 'Move to other pane'
        Wait-Control 'Move and keep both'
        Invoke-Control 'Move and keep both'
        Wait-Control 'Deselect Left added-right - Copy.txt'
        if (Find-Control 'Bytes written · 5') { throw 'Copy byte count leaked into move' }
        Wait-Control 'Undo move'
        if ((Test-Path -LiteralPath $rightFile) -or [IO.File]::ReadAllText($duplicate) -ne 'right') {
            throw 'Incorrect pane move'
        }
        Invoke-Control 'Undo move'
        Wait-Control 'Right added-right.txt'
        Wait-Control 'Redo move'
        if ((Test-Path -LiteralPath $duplicate) -or [IO.File]::ReadAllText($rightFile) -ne 'right') {
            throw 'Incorrect pane undo'
        }
        [IO.File]::Delete($arrival)
        Invoke-Control 'Close pane'
        Wait-Control '資料  /'
        Wait-Control 'Select added-left.txt'
        [IO.File]::Delete($leftFile)
        [IO.File]::Delete($rightFile)
        Wait-Control '1 item'
        Close-TestWindow
        return
    }
    . "$PSScriptRoot/archive_checks.ps1"
    Test-ArchiveViewer $root
    Invoke-Control Search
    Set-NameField 'folder: ziliao' 'Search names'
    Invoke-Control Filter
    Wait-Control '1 item'
    Wait-Control '資料  /'
    Set-NameField 'folder: dm:>=2000' 'Search names'
    Invoke-Control Filter
    Wait-Control '資料  /'
    Set-NameField 'folder: dm:1990' 'Search names'
    Invoke-Control Filter
    Wait-Control '0 items'
    Set-NameField 'item101 type:doc size:empty dm:7d' 'Search names'
    Invoke-Control Filter
    Wait-Control '0 items'
    Wait-BrowserTitle "$rootName - Arke"
    Invoke-Control 'Search subfolders'
    Wait-Control '資料\item101.txt'
    Wait-BrowserTitle "Search results in $rootName - Arke"
    Invoke-Control Location
    Wait-Control 'Location · Ascending'
    Invoke-Control 'Location · Ascending'
    Wait-Control 'Location · Descending'
    Invoke-Control 'Location · Descending'
    Wait-Control 'Default'
    Wait-Control "● 1 Search results in $rootName"
    Wait-Control "Search results in $rootName"
    # A nested change must invalidate the index. The next narrower query
    # should reuse the replacement index and see the newly added name.
    $added = Join-Path $child 'item101 copy.txt'
    [System.IO.File]::WriteAllText($added, '')
    Wait-Control '資料\item101 copy.txt'
    Set-NameField 'absent-folder\copy' 'Search names'
    Invoke-Control 'Search subfolders'
    Wait-Control 'Indexed results'
    Wait-Control '0 items'
    # The complete path term matches the parent of the extracted file.
    # Only the Unicode file in docs is nonempty.
    Set-NameField 'file: extracted\docs ext:txt size:>0' 'Search names'
    Invoke-Control 'Search subfolders'
    Wait-Control 'Indexed results'
    Wait-Control 'book.zip.extracted\docs\資料.txt'
    Wait-Control '1 item'
    Set-NameField '資料\copy' 'Search names'
    Invoke-Control 'Search subfolders'
    Wait-Control 'Indexed results'
    Wait-Control '資料\item101 copy.txt'
    Wait-Control '1 item'
    [System.IO.File]::Delete($added)
    Wait-Control '0 items'
    Wait-Control 'Index updated'
    Set-NameField 'item101 type:doc size:empty' 'Search names'
    Invoke-Control 'Search subfolders'
    Wait-Control '資料\item101.txt'
    Invoke-Control 'Preview 資料\item101.txt'
    Wait-Control 'Empty file'
    Invoke-Control 'Close preview'
    Wait-Control '資料\item101.txt'
    Wait-Control '1 item'
    Invoke-Control 'Select 資料\item101.txt'
    Wait-Control '1 selected · Read only'
    if ((Find-Control 'Copy (1)') -or (Find-Control 'Rename') -or (Find-Control 'Recycle')) {
        throw 'Search selection exposed a local operation'
    }
    Invoke-Control 'Show in folder 資料\item101.txt'
    Wait-Control 'Deselect item101.txt'
    Wait-Control '101–101 of 101 items'
    Wait-Control $child
    Invoke-Control Back
    Wait-Control '資料\item101.txt'
    Invoke-Control 'Close search'
    Wait-Control '資料  /'
    Wait-BrowserTitle "$rootName - Arke"
    $bounds = (Find-Control '資料  /').Current.BoundingRectangle
    if ($window -ne [ArkeTestDesktop]::BrowserWindow($p.Id)) { throw 'Test window changed' }
    [ArkeInput]::Click($window, $bounds.Left + $bounds.Width / 2, $bounds.Top + $bounds.Height / 2, 1)
    Wait-Control 'Deselect 資料'
    Wait-Control $root
    Start-Sleep -Milliseconds 450
    $bounds = (Find-Control '資料  /').Current.BoundingRectangle
    [ArkeInput]::Click($window, $bounds.Left + $bounds.Width / 2, $bounds.Top + $bounds.Height / 2, 2)
    Wait-Control $child
    Wait-Control '1–100 of 101 items'
    Invoke-Control 'Select item1.txt'
    Wait-Control 'Deselect item1.txt'
    Invoke-Control 'Name · Ascending'
    Wait-Control 'Name · Descending'
    Wait-Control '101–101 of 101 items'
    Wait-Control 'Deselect item1.txt'
    Invoke-Control 'Name · Descending'
    Wait-Control 'Name · Ascending'
    Wait-Control '1–100 of 101 items'
    Wait-Control 'Deselect item1.txt'
    Invoke-Control Next
    Wait-Control 'item101.txt'
    Invoke-Control 'Select item101.txt'
    Wait-Control 'Copy (2)'
    Invoke-Control Previous
    Wait-Control 'Deselect item1.txt'
    Invoke-Control 'Deselect item1.txt'
    Wait-Control 'Copy (1)'
    Invoke-Control Next
    Wait-Control 'Deselect item101.txt'
    Invoke-Control Clear
    Wait-Control 'Select item101.txt'
    # Changes must refresh the visible page without resetting it.
    $last = Join-Path $child 'item101.txt'
    [System.IO.File]::WriteAllText($last, '1234567')
    [System.IO.File]::SetLastWriteTimeUtc($last, [datetime]'2025-03-04T05:06:07Z')
    Wait-Control '7 bytes    2025-03-04 05:06:07 UTC'
    Wait-Control '101–101 of 101 items'
    Invoke-Control 'Preview item101.txt'
    Wait-Control 'UTF-8'
    Wait-Control '1234567'
    Invoke-Control 'Show hex'
    Wait-Control 'Hex'
    Invoke-Control 'Auto detect'
    Wait-Control '1234567'
    if ([IO.File]::ReadAllText($last) -cne '1234567') { throw 'Preview changed the original file' }
    [System.IO.File]::WriteAllText($last, ('a' * 4095 + '📁end'))
    Wait-Control 'Folder changed. Reload to check this file.'
    Invoke-Control Reload
    Wait-Control 'Next page'
    Wait-Control 'Bytes 1–4099 of 4102'
    if (Find-Control 'Folder changed. Reload to check this file.') { throw 'Stale preview notice' }
    Invoke-Control 'Next page'
    Wait-Control 'end'
    Wait-Control 'Bytes 4100–4102 of 4102'
    Invoke-Control 'Previous page'
    Wait-Control 'Next page'
    if ([IO.File]::ReadAllText($last) -cne ('a' * 4095 + '📁end')) { throw 'Paging changed the original file' }
    $malformed = [Text.Encoding]::UTF8.GetBytes('a' * 4095 + '📁')
    $malformed[8] = 255
    [IO.File]::WriteAllBytes($last, $malformed)
    Wait-Control 'Folder changed. Reload to check this file.'
    Send-BrowserKey 0x74 # F5
    Wait-Control 'Bytes 1–4099 of 4099'
    Wait-Control 'Hex'
    if (Find-Control 'Next page') { throw 'Automatic hex left an unreachable tail' }
    Invoke-Control 'Show hex'
    Wait-Control 'Bytes 1–4096 of 4099'
    Invoke-Control 'Next page'
    Wait-Control 'Bytes 4097–4099 of 4099'
    Invoke-Control 'Auto detect'
    Wait-Control 'Bytes 1–4099 of 4099'
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($last)) -cne [Convert]::ToBase64String($malformed)) {
        throw 'Automatic hex changed file bytes'
    }
    $replacement = Join-Path $root 'replacement.txt'
    [IO.File]::WriteAllText($replacement, 'Replaced', [Text.Encoding]::Unicode)
    [IO.File]::Move($replacement, $last, $true)
    Wait-Control 'Folder changed. Reload to check this file.'
    Invoke-Control Reload
    Wait-Control 'UTF-16 LE'
    Wait-Control 'Replaced'
    # When permitted by Windows, substitute a link while the viewer is open.
    $link = Join-Path $root 'preview-link.txt'
    try {
        $null = [IO.File]::CreateSymbolicLink($link, (Join-Path $child 'item1.txt'))
    } catch {
        if ($_.Exception.GetBaseException().HResult -ne -2147023582) { throw }
        Add-Content -LiteralPath $Log -Value 'Preview link fixture skipped because the host lacks symlink privileges'
    }
    if ([IO.File]::Exists($link)) {
        try {
            [IO.File]::Move($link, $last, $true)
            Invoke-Control Reload
            Wait-Control 'Not a regular file'
            Add-Content -LiteralPath $Log -Value 'Preview link fixture passed'
        } finally {
            foreach ($candidate in $link, $last) {
                if ([IO.FileInfo]::new($candidate).LinkTarget) { [IO.File]::Delete($candidate) }
            }
        }
        [IO.File]::WriteAllText($last, 'Restored')
    }
    Invoke-Control 'Close preview'
    Wait-Control '101–101 of 101 items'
    Wait-Control 'item101.txt'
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
    Invoke-Control 'Open 資料'
    Wait-Control $child
    Invoke-Control Up
    Wait-Control $root
    Wait-Control 'Deselect 資料'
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
    # The ZIP test leaves its extracted tree beside the renamed folder.
    Wait-Control 'book.zip.extracted  /'
    Wait-Control '2 items'
    [System.IO.File]::WriteAllText($file, '')
    Invoke-Control Refresh
    Wait-Control 'updated.txt'
    [System.IO.File]::SetAttributes($file, [System.IO.FileAttributes]::Hidden)
    Invoke-Control Refresh
    Wait-Control '2 items'
    Invoke-Control 'Show hidden'
    Wait-Control 'Hide hidden'
    Wait-Control '3 items'
    # Select by name, then force a re-sort before capturing the sources.
    $deep = Join-Path $moved 'nested/資料'
    [void][System.IO.Directory]::CreateDirectory($deep)
    [System.IO.File]::WriteAllBytes((Join-Path $deep 'data.bin'), [byte[]](0..255))
    $source = Join-Path $root 'résumé.txt'
    [System.IO.File]::WriteAllText($source, 'source bytes')
    Wait-Control 'Select résumé.txt'
    Invoke-Control Search
    Set-NameField 'resume ext:txt' 'Search names'
    Invoke-Control Filter
    Wait-Control '1 item'
    Wait-Control 'Select résumé.txt'
    Set-NameField 'content:absent ext:txt' 'Search names'
    Invoke-Control Filter
    Wait-Control '0 items'
    Set-NameField 'content:"source bytes" ext:txt' 'Search names'
    Invoke-Control Filter
    Wait-Control 'Select résumé.txt'
    Invoke-Control Size
    Wait-Control 'Size · Descending'
    Wait-Control 'Select résumé.txt'
    Invoke-Control Name
    Wait-Control 'Name · Ascending'
    Invoke-Control 'Close search'
    Wait-Control 'Select renamed'
    Invoke-Control 'Select résumé.txt'
    Wait-Control 'Deselect résumé.txt'
    Invoke-Control 'Select renamed'
    Wait-Control 'Copy (2)'
    $destination = Join-Path $root 'destination'
    [void][System.IO.Directory]::CreateDirectory($destination)
    $existing = Join-Path $destination 'résumé.txt'
    [System.IO.File]::WriteAllText($existing, 'keep me')
    Wait-Control 'destination  /'
    Wait-Control 'Deselect renamed'
    Invoke-Control 'Copy (2)'
    Wait-Control 'Paste (2)'
    Invoke-Control 'Open destination'
    Wait-Control $destination
    Wait-Control 'Paste keeping both'
    Invoke-Control 'Paste (2)'
    Wait-Control 'Finished · 1 copied · 1 skipped · 0 failed'
    $treeBytes = (Get-ChildItem -LiteralPath $moved -Recurse -File -Force | Measure-Object Length -Sum).Sum
    Wait-Control "Bytes in completed files · $treeBytes"
    if ([System.IO.File]::ReadAllText($existing) -ne 'keep me') { throw 'Existing file was replaced' }
    if (!(Test-Path -LiteralPath (Join-Path $destination 'renamed/item100.txt'))) { throw 'Tree missing' }
    $copied = Join-Path $destination 'renamed/nested/資料/data.bin'
    if ((Get-FileHash -LiteralPath $copied).Hash -ne (Get-FileHash -LiteralPath (Join-Path $deep 'data.bin')).Hash) {
        throw 'Nested binary differs'
    }
    Invoke-Control 'Paste keeping both'
    Wait-Control 'Finished · 2 copied · 0 skipped · 0 failed'
    Wait-Control "Bytes in completed files · $($treeBytes + (Get-Item -LiteralPath $source).Length)"
    Wait-Control 'renamed - Copy  /'
    $duplicate = Join-Path $destination 'résumé - Copy.txt'
    if ([System.IO.File]::ReadAllText($duplicate) -ne 'source bytes') { throw 'Duplicate contents differ' }
    if ([System.IO.File]::ReadAllText($source) -ne 'source bytes') { throw 'Source changed' }
    Invoke-Control 'Select résumé.txt'
    Wait-Control 'Copy (1)'
    Invoke-Control 'Copy (1)'
    Wait-Control 'Paste (1)'
    Invoke-Control 'Paste (1)'
    Wait-Control 'résumé - Copy (2).txt'
    Wait-Control 'Bytes in completed files · 7'
    if ([System.IO.File]::ReadAllText((Join-Path $destination 'résumé - Copy (2).txt')) -ne 'keep me') {
        throw 'Same-directory copy failed'
    }
    # Do not let a paste descend into the directory it is copying.
    Invoke-Control 'Select renamed'
    Wait-Control 'Copy (2)'
    Invoke-Control Clear
    Wait-Control 'Select renamed'
    Invoke-Control 'Select renamed'
    Wait-Control 'Copy (1)'
    Invoke-Control 'Copy (1)'
    Invoke-Control 'Open renamed'
    $inside = Join-Path $destination 'renamed'
    Wait-Control $inside
    Wait-Control 'Paste keeping both'
    Invoke-Control 'Paste (1)'
    Wait-Control "Finished · 0 copied · 0 skipped · 1 failed · $inside"
    Wait-Control 'Bytes in completed files · 0'
    if (Test-Path -LiteralPath (Join-Path $inside 'renamed')) { throw 'Recursive paste was allowed' }
    # Removing a source after Copy must not make Paste act on another row.
    $gone = Join-Path $inside 'gone.txt'
    [System.IO.File]::WriteAllText($gone, 'gone')
    Wait-Control 'Select gone.txt'
    Invoke-Control 'Select gone.txt'
    Wait-Control 'Copy (1)'
    Invoke-Control 'Copy (1)'
    [System.IO.File]::Delete($gone)
    Invoke-Control Back
    Wait-Control $destination
    Wait-Control 'Paste keeping both'
    Invoke-Control 'Paste (1)'
    Wait-Control "Finished · 0 copied · 0 skipped · 1 failed · $gone"
    if (Test-Path -LiteralPath (Join-Path $destination 'gone.txt')) { throw 'Missing source was copied' }
    Invoke-Control 'New folder'
    Set-NameField 'NUL.txt'
    Invoke-Control Save
    Wait-Control 'Reserved device name'
    Set-NameField 'renamed'
    Invoke-Control Save
    Wait-Control 'Name already exists'
    Set-NameField '資料 folder'
    Invoke-Control Save
    Wait-Control '資料 folder  /'
    Wait-Control 'Deselect 資料 folder'
    Invoke-Control Rename
    Set-NameField 'new folder name'
    Invoke-Control Save
    Wait-Control 'new folder name  /'
    if (Test-Path -LiteralPath (Join-Path $destination '資料 folder')) { throw 'Old folder remains' }
    Invoke-Control Clear
    Wait-Control 'Select résumé.txt'
    Invoke-Control 'Select résumé.txt'
    Wait-Control Rename
    Invoke-Control Rename
    Set-NameField 'résumé - Copy.txt'
    Invoke-Control Save
    Wait-Control 'Name already exists'
    if ([System.IO.File]::ReadAllText($existing) -ne 'keep me' -or
        [System.IO.File]::ReadAllText($duplicate) -ne 'source bytes') { throw 'Conflict modified files' }
    Set-NameField '名前.txt'
    Invoke-Control Save
    Wait-Control '名前.txt'
    if ([System.IO.File]::ReadAllText((Join-Path $destination '名前.txt')) -ne 'keep me') {
        throw 'Rename changed file contents'
    }
    Test-MoveHistory $destination
    Close-TestWindow
    Write-Output 'Desktop navigation passed'
} catch {
    $_ | Out-String | Add-Content -LiteralPath $Log
    throw
} finally {
    if ($p -and !$p.HasExited) { $p.Kill(); $p.WaitForExit() }
    if ($profileRoot) {
        $profileDir = Get-Item -LiteralPath $profileRoot
        if ($profileDir.FullName -ne $profileRoot -or $profileDir.LinkType -or
            (Get-ChildItem -LiteralPath $profileRoot -Force -Recurse -Attributes ReparsePoint)) {
            throw "Inspect test profile $profileRoot"
        }
        Remove-Item -LiteralPath $profileRoot -Force -Recurse
    }
    $dir = Get-Item -LiteralPath $root
    if ($dir.FullName -eq $root -and !$dir.LinkType -and
        !(Get-ChildItem -LiteralPath $root -Recurse -Force -Attributes ReparsePoint)) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

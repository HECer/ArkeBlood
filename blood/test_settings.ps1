# Run only under the verified background driver. Two windows deliberately
# share one fresh profile for the reload and stale draft checks.
param([string]$IsolatedDesktop, [string]$Log)
$ErrorActionPreference = 'Stop'
if (![ArkeTestDesktop]::OnDesktop($IsolatedDesktop)) { throw 'Expected private desktop' }
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$element = [System.Windows.Automation.AutomationElement]
$exe = Join-Path $PSScriptRoot 'explorer.exe'
$env:BLOOD_UI_FORCE_WARP = '1'
$children = [Collections.Generic.List[Diagnostics.Process]]::new()

function Start-SettingsWindow {
    $child = [ArkeTestDesktop]::Launch($IsolatedDesktop,$exe,('"' + $folder + '"'),$Log)
    $children.Add($child)
    return $child
}

function Wait-SettingsLabel($app, [string]$label, [switch]$Click) {
    Add-Content -LiteralPath $Log -Value "Await $label"
    $condition = [System.Windows.Automation.PropertyCondition]::new($element::NameProperty,$label)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($app.HasExited) { throw "Early exit $($app.ExitCode) waiting for $label" }
        $window = [ArkeTestDesktop]::BrowserWindow($app.Id)
        if ($window -ne [IntPtr]::Zero) {
            $root = $element::FromHandle($window)
            if ($root.Current.ProcessId -ne $app.Id) { throw 'Unexpected window owner' }
            $control = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
            if ($control) {
                if ($Click) {
                    $control.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
                }
                return
            }
        }
        Start-Sleep -Milliseconds 80
    } while ($timer.ElapsedMilliseconds -lt 20000)
    $names = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) |
        ForEach-Object { $_.Current.Name } | Select-Object -First 12
    throw "Missing $label for window $($app.Id). Controls $names"
}

function Close-SettingsWindow($app) {
    $window = [ArkeTestDesktop]::BrowserWindow($app.Id)
    if (![ArkeTestDesktop]::CloseBrowser($app.Id,$window) -or !$app.WaitForExit(15000) -or $app.ExitCode) {
        throw 'Settings window did not close cleanly'
    }
}

$fixture = [IO.Directory]::CreateTempSubdirectory('ArkePreferences-').FullName
try {
    if ((Get-Item -LiteralPath $fixture).LinkType -or (Get-ChildItem -LiteralPath $fixture -Force)) { throw 'Unsafe profile' }
    $folder = [IO.Directory]::CreateDirectory((Join-Path $fixture 'books')).FullName
    [IO.File]::WriteAllText((Join-Path $folder '.note'), '')
    $path = Join-Path $fixture 'ArkeBlood/settings.json'
    $env:ARKE_BLOOD_TEST_ROOT = $null
    $missing = Start-SettingsWindow
    if (!$missing.WaitForExit(15000) -or $missing.ExitCode -ne 9) { throw 'Accepted missing test profile' }
    $env:ARKE_BLOOD_TEST_ROOT = [ArkeTestDesktop]::ProfilePath($fixture)
    $env:ARKE_LANG = 'en'
    $first = Start-SettingsWindow
    Wait-SettingsLabel $first 'Settings' -Click
    Wait-SettingsLabel $first 'Show hidden items' -Click
    Wait-SettingsLabel $first 'Cancel' -Click
    Wait-SettingsLabel $first 'Settings'
    if (Test-Path -LiteralPath $path) { throw 'Cancel wrote profile' }
    Wait-SettingsLabel $first 'Settings' -Click
    Wait-SettingsLabel $first 'Deutsch' -Click
    Wait-SettingsLabel $first 'Speichern' -Click
    Wait-SettingsLabel $first 'Settings'
    $profileData = Get-Content -Raw -LiteralPath $path | ConvertFrom-Json
    if ($profileData.language -ne 'de' -or $profileData.revision -ne 1) { throw 'Wrong language revision' }
    Close-SettingsWindow $first
    $env:ARKE_LANG = $null
    $second = Start-SettingsWindow
    Wait-SettingsLabel $second 'Einstellungen' -Click
    Wait-SettingsLabel $second 'Ausgeblendete Elemente anzeigen' -Click
    $peer = Start-SettingsWindow
    Wait-SettingsLabel $peer 'Einstellungen' -Click
    Wait-SettingsLabel $peer 'English' -Click
    Wait-SettingsLabel $peer 'Save' -Click
    Wait-SettingsLabel $peer 'Settings'
    Wait-SettingsLabel $second 'Reload settings' -Click
    Wait-SettingsLabel $second 'Show hidden items'
    Wait-SettingsLabel $second 'Cancel' -Click
    Wait-SettingsLabel $second 'Settings'
    Close-SettingsWindow $peer
    Close-SettingsWindow $second
    if ((Get-Content -Raw -LiteralPath $path | ConvertFrom-Json).revision -ne 2) { throw 'Stale draft replaced settings' }
    [IO.File]::WriteAllText($path, '{"version":2,"revision":3}')
    $env:ARKE_LANG = 'invalid'
    $repair = Start-SettingsWindow
    Wait-SettingsLabel $repair 'Settings' -Click
    Wait-SettingsLabel $repair 'Cannot read settings. Repair or remove the file and retry.'
    if ([IO.File]::ReadAllText($path) -ne '{"version":2,"revision":3}') { throw 'Bad profile changed' }
    [IO.File]::Delete($path)
    Wait-SettingsLabel $repair 'Save' -Click
    Wait-SettingsLabel $repair 'Settings'
    if (Test-Path -LiteralPath $path) { throw 'Unchanged Save wrote profile' }
    Close-SettingsWindow $repair
    $env:ARKE_LANG = 'en'
    $manager = Start-SettingsWindow
    Wait-SettingsLabel $manager 'Search' -Click
    Wait-SettingsLabel $manager 'Indexed locations' -Click
    Wait-SettingsLabel $manager 'Add current folder' -Click
    Wait-SettingsLabel $manager 'Cancel' -Click
    $cache = Join-Path $fixture 'ArkeBloodIndex-v1'
    if (Test-Path -LiteralPath $cache) { throw 'Cancel created a cache' }
    Wait-SettingsLabel $manager 'Add current folder' -Click
    Wait-SettingsLabel $manager 'Confirm indexing' -Click
    Wait-SettingsLabel $manager 'Pause indexing' -Click
    Wait-SettingsLabel $manager 'Resume indexing' -Click
    Wait-SettingsLabel $manager 'Pause indexing'
    $reader = Start-SettingsWindow
    Wait-SettingsLabel $reader 'Search' -Click
    Wait-SettingsLabel $reader 'Indexed locations' -Click
    Wait-SettingsLabel $reader 'Search index'
    Wait-SettingsLabel $manager 'Clear index' -Click
    Wait-SettingsLabel $manager 'Confirm removal' -Click
    Wait-SettingsLabel $reader 'No indexed locations. Add a local NTFS folder to start.'
    Wait-SettingsLabel $manager 'No indexed locations. Add a local NTFS folder to start.'
    if (!(Test-Path -LiteralPath (Join-Path $folder '.note'))) { throw 'Clear deleted source data' }
    Close-SettingsWindow $reader
    Close-SettingsWindow $manager
    Add-Content -LiteralPath $Log -Value 'Isolated indexed locations and cross-window Clear passed'
    Add-Content -LiteralPath $Log -Value 'Isolated settings restart and stale draft passed'
} finally {
    foreach ($child in $children) {
        if (!$child.HasExited) { $child.Kill(); $child.WaitForExit() }
        $child.Dispose()
    }
    $env:ARKE_BLOOD_TEST_ROOT = $null
    $env:ARKE_LANG = 'en'
    $dir = Get-Item -LiteralPath $fixture
    if ($dir.FullName -ne $fixture -or $dir.LinkType -or
        (Get-ChildItem -LiteralPath $fixture -Recurse -Force -Attributes ReparsePoint)) {
        throw "Inspect retained settings fixture $fixture"
    }
    Remove-Item -LiteralPath $fixture -Force -Recurse
}

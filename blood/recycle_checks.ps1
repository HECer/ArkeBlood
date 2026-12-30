# Called only from test_desktop.ps1 inside the isolated test driver's fixture.
function Test-RecycleHistory([string]$base) {
    $file = Join-Path $base '復元.txt'
    [System.IO.File]::WriteAllText($file, 'recycle fixture')
    Wait-Control 'Select 復元.txt'
    Invoke-Control 'Select 復元.txt'
    Wait-Control Recycle
    Invoke-Control Recycle
    Wait-Control 'Send to Recycle Bin'
    Invoke-Control Cancel
    Wait-Control 'Deselect 復元.txt'
    if (![System.IO.File]::Exists($file)) { throw 'Cancel lost file' }
    Invoke-Control Recycle
    Wait-Control 'Send to Recycle Bin'
    Invoke-Control 'Send to Recycle Bin'
    Wait-Control 'Finished · 1 recycled · 0 skipped · 0 failed'
    if ([System.IO.File]::Exists($file)) { throw 'Recycle left the original in place' }
    [System.IO.File]::WriteAllText($file, 'new occupant')
    Invoke-Control 'Restore recycled'
    Wait-Control 'Finished · 0 restored · 1 skipped · 0 failed'
    if ([System.IO.File]::ReadAllText($file) -ne 'new occupant') { throw 'Restore replaced existing name' }
    [System.IO.File]::Move($file, (Join-Path $base 'occupant.txt'))
    Invoke-Control 'Restore recycled'
    Wait-Control 'Finished · 1 restored · 0 skipped · 0 failed'
    if ([System.IO.File]::ReadAllText($file) -ne 'recycle fixture') { throw 'Restored content differs' }
    $folder = Join-Path $base 'tree'
    $leaf = Join-Path $folder 'nested/data.bin'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $folder 'nested'))
    [System.IO.File]::WriteAllBytes($leaf, [byte[]](0..255))
    $expected = (Get-FileHash -LiteralPath $leaf).Hash
    Wait-Control 'Select tree'
    Wait-Control 'Select 復元.txt'
    Invoke-Control 'Select tree'
    Wait-Control 'Deselect tree'
    Invoke-Control 'Select 復元.txt'
    Wait-Control 'Copy (2)'
    Invoke-Control Recycle
    Wait-Control 'Send to Recycle Bin'
    Invoke-Control 'Send to Recycle Bin'
    Wait-Control 'Finished · 2 recycled · 0 skipped · 0 failed'
    if ([System.IO.Directory]::Exists($folder) -or [System.IO.File]::Exists($file)) {
        throw 'Batch recycle left an original in place'
    }
    Invoke-Control 'Restore recycled'
    Wait-Control 'Finished · 2 restored · 0 skipped · 0 failed'
    if ((Get-FileHash -LiteralPath $leaf).Hash -ne $expected -or
        [System.IO.File]::ReadAllText($file) -ne 'recycle fixture') { throw 'Batch restore lost content' }
    # Keep the original alive while replacing its name during confirmation.
    $swap = Join-Path $base 'swap.txt'
    [System.IO.File]::WriteAllText($swap, 'original')
    Wait-Control 'Select swap.txt'
    if (Find-Control Clear) { Invoke-Control Clear }
    Invoke-Control 'Select swap.txt'
    Wait-Control Recycle
    Invoke-Control Recycle
    Wait-Control 'Send to Recycle Bin'
    [System.IO.File]::Move($swap, (Join-Path $base 'original.txt'))
    [System.IO.File]::WriteAllText($swap, 'replacement')
    Invoke-Control 'Send to Recycle Bin'
    Wait-Control "Finished · 0 recycled · 0 skipped · 1 failed · $swap"
    if ([System.IO.File]::ReadAllText($swap) -ne 'replacement') { throw 'Replacement was recycled' }
}

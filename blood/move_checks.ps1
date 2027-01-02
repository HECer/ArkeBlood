# Called by the isolated desktop driver with a disposable current folder.
function Test-MoveHistory([string]$base) {
    # Finish clearing the rename selection before the watcher can replace
    # the listing and invalidate the next row's revision.
    if (Find-Control Clear) {
        Invoke-Control Clear
        for ($i = 0; $i -lt 60 -and (Find-Control Clear); $i++) {
            Start-Sleep -Milliseconds 100
        }
        if (Find-Control Clear) { throw 'Rename selection remained active' }
    }
    $target = Join-Path $base 'Move target'
    $folder = Join-Path $base 'Move source'
    $source = Join-Path $base '移動.txt'
    $occupied = Join-Path $target '移動.txt'
    $moved = Join-Path $target '移動 - Copy.txt'
    $nested = Join-Path $target 'Move source/nested.txt'
    [void][System.IO.Directory]::CreateDirectory($target)
    [void][System.IO.Directory]::CreateDirectory($folder)
    [System.IO.File]::WriteAllText((Join-Path $folder 'nested.txt'), 'inside')
    [System.IO.File]::WriteAllText($source, 'move me')
    [System.IO.File]::WriteAllText($occupied, 'leave me')
    Wait-Control 'Select 移動.txt'
    $row = (Find-Control 'Select 移動.txt').Current.BoundingRectangle
    $frame = $w.Current.BoundingRectangle
    Add-Content -LiteralPath $Log -Value "Move selection row $row in $frame"
    Invoke-Control 'Select 移動.txt'
    Wait-Control 'Cut (1)'
    Invoke-Control 'Select Move source'
    Wait-Control 'Cut (2)'
    Invoke-Control 'Cut (2)'
    Invoke-Control 'Open Move target'
    Wait-Control $target
    Wait-Control 'Move here (2)'
    Invoke-Control 'Move here (2)'
    Wait-Control 'Finished · 1 moved · 1 skipped · 0 failed'
    if ([System.IO.File]::ReadAllText($nested) -ne 'inside' -or
        [System.IO.Directory]::Exists($folder) -or ![System.IO.File]::Exists($source)) {
        throw 'Partial move did not retain the skipped source'
    }
    Wait-Control 'Move here (1)'
    Invoke-Control 'Move keeping both'
    Wait-Control 'Finished · 1 moved · 0 skipped · 0 failed'
    if ([System.IO.File]::ReadAllText($moved) -ne 'move me' -or
        [System.IO.File]::ReadAllText($occupied) -ne 'leave me' -or [System.IO.File]::Exists($source)) {
        throw 'Move with collision damaged an original'
    }
    # Undo must never overwrite a file that has appeared at the old location.
    [System.IO.File]::WriteAllText($source, 'new occupant')
    Invoke-Control 'Undo move'
    Wait-Control 'Finished · 0 restored · 1 skipped · 0 failed'
    if ([System.IO.File]::ReadAllText($source) -ne 'new occupant') { throw 'Undo replaced a file' }
    [System.IO.File]::Move($source, (Join-Path $base 'occupant.txt'))
    Invoke-Control 'Undo move'
    Wait-Control 'Finished · 1 restored · 0 skipped · 0 failed'
    if ([System.IO.File]::ReadAllText($source) -ne 'move me') { throw 'Undo lost the original' }
    Invoke-Control 'Redo move'
    Wait-Control 'Finished · 1 redone · 0 skipped · 0 failed'
    if ([System.IO.File]::ReadAllText($moved) -ne 'move me') { throw 'Redo lost collision name' }
    # Keep the original file alive so the filesystem cannot reuse its identity.
    $parked = Join-Path $target 'parked.txt'
    [System.IO.File]::Move($moved, $parked)
    [System.IO.File]::WriteAllText($moved, 'replacement')
    Invoke-Control 'Undo move'
    Wait-Control "Finished · 0 restored · 0 skipped · 1 failed · $moved"
    if ([System.IO.File]::ReadAllText($moved) -ne 'replacement' -or [System.IO.File]::Exists($source)) {
        throw 'Undo moved a replacement file'
    }
    [System.IO.File]::Move($moved, (Join-Path $target 'replacement.txt'))
    [System.IO.File]::Move($parked, $moved)
    Invoke-Control 'Undo move'
    Wait-Control 'Finished · 1 restored · 0 skipped · 0 failed'
    Invoke-Control 'Undo move'
    for ($i = 0; $i -lt 100 -and ![System.IO.Directory]::Exists($folder); $i++) {
        Start-Sleep -Milliseconds 100
    }
    if ([System.IO.File]::ReadAllText((Join-Path $folder 'nested.txt')) -ne 'inside' -or
        [System.IO.File]::Exists($nested)) { throw 'Directory undo failed' }
    # The filesystem changes before the UI consumes the worker report. Both
    # successful undos have the same status, so check the final history too.
    for ($i = 0; $i -lt 100; $i++) {
        if (!(Find-Control 'Undo move') -and (Find-Control 'Redo move')) {
            Wait-Control 'Finished · 1 restored · 0 skipped · 0 failed'
            return
        }
        Start-Sleep -Milliseconds 100
    }
    throw 'Directory undo never completed in the history controls'
}

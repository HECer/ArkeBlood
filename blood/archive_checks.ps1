function Test-ArchiveViewer([string]$root) {
    $path = Join-Path $root 'book.zip'
    $zip = [IO.Compression.ZipFile]::Open($path, [IO.Compression.ZipArchiveMode]::Create)
    try {
        [void]$zip.CreateEntry('empty/')
        $entry = $zip.CreateEntry('docs/資料.txt', [IO.Compression.CompressionLevel]::Optimal)
        $stream = $entry.Open()
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes('a' * 4095 + '📁inside')
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
        foreach ($number in 1..101) { [void]$zip.CreateEntry("docs/z$number.txt") }
    } finally { $zip.Dispose() }
    $original = (Get-FileHash -LiteralPath $path).Hash
    Wait-Control 'Browse ZIP book.zip'
    Invoke-Control 'Browse ZIP book.zip'
    Wait-Control '2 ZIP items'
    Invoke-Control 'empty  /'
    Wait-Control '0 ZIP items'
    Send-BrowserKey 8 # Backspace leaves the empty directory.
    Wait-Control 'docs  /'
    Invoke-Control 'docs  /'
    Wait-Control '102 ZIP items'
    Invoke-Control Next
    Wait-Control 'View 資料.txt'
    Invoke-Control 'View 資料.txt'
    Wait-Control 'Read-only ZIP snapshot'
    Invoke-Control 'Next page'
    Wait-Control 'inside'
    Invoke-Control 'Show hex'
    Wait-Control Hex
    Send-BrowserKey 27 # Escape closes only the member.
    Wait-Control 'View 資料.txt'
    Invoke-Control Previous
    Wait-Control 'View z1.txt'
    Invoke-Control Back
    Wait-Control '2 ZIP items'
    Send-BrowserKey 27 # Escape now closes the archive.
    Wait-Control 'Browse ZIP book.zip'
    if ((Get-FileHash -LiteralPath $path).Hash -ne $original -or
        (Test-Path -LiteralPath (Join-Path $root 'docs'))) { throw 'Archive preview modified the fixture' }
    Invoke-Control Search
    Set-NameField 'file: book.zip' 'Search names'
    Invoke-Control 'Search subfolders'
    Wait-Control '1 item'
    Invoke-Control 'Browse ZIP book.zip'
    Wait-Control '2 ZIP items'
    Wait-Control 'Extract all'
    Invoke-Control 'Extract all'
    Wait-Control 'Extract snapshot'
    Send-BrowserKey 27 # Dismiss extraction without closing the archive.
    Wait-Control 'Extract all'
    $out = "$path.extracted"
    if (Test-Path -LiteralPath $out) { throw 'Cancel created output' }
    [IO.File]::Delete($path)
    Wait-Control 'Snapshot may be outdated. Refresh ZIP to reload.'
    Send-BrowserKey 0x74 # F5 attempts to reload the missing archive.
    Wait-Control 'Cannot open ZIP. Check format, paths and size limits.'
    Wait-Control 'docs  /'
    Invoke-Control 'Extract all'
    Wait-Control $out
    Invoke-Control 'Extract snapshot'
    Wait-Control "Extracted 102 files to $out"
    $saved = Join-Path $out 'docs/資料.txt'
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($saved)) -ne [Convert]::ToBase64String($bytes)) { throw 'Extraction changed member bytes' }
    if (![IO.File]::ReadAllText("${saved}:Zone.Identifier").Contains('ZoneId=3')) { throw 'Missing download zone' }
    if (!(Test-Path -LiteralPath "$out/empty" -PathType Container)) { throw 'Missing empty directory' }
    Invoke-Control 'Extract all'
    Wait-Control 'Extract snapshot'
    Invoke-Control 'Extract snapshot'
    Wait-Control 'Cannot create output folder. Existing items were kept.'
    Invoke-Control Back
    Wait-Control '0 items'
    Invoke-Control 'Close search'
    Wait-Control '資料  /'
}

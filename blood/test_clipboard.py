"""Exercise the UI and worker in a disposable build without a Windows clipboard."""
from pathlib import Path
import shutil
import subprocess
import tempfile

from test_interrupted import inject


def check_transfers(work, base):
    shutil.copyfile(base / "tests/paste_host.txt", work / "paste_host.blood")
    exe = work / "paste-test.exe"
    subprocess.run(["blood", "build", "arke.paste_test.main", "--release", "-o", str(exe)],
                   cwd=work, check=True, timeout=360, creationflags=subprocess.CREATE_NO_WINDOW)
    root = work.resolve()
    a = root / "alpha" / "same.txt"
    b = root / "β" / "same.txt"
    for path in (a, b):
        path.parent.mkdir()
        path.write_bytes(path.parent.name.encode())

    def apply(first, second, target, mode):
        target.mkdir(exist_ok=True)
        p = subprocess.run([exe, first, second, target, mode], cwd=work, check=True,
                           timeout=40, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
        return p.stdout.decode().strip()

    dst = root / "dest"
    for first, second in ((a, a.parent), (a.parent, a), (a, a)):
        result = apply(first, second, dst, "move")
        assert result.startswith("rejected "), result
        assert a.exists() and not list(dst.iterdir())
    assert apply(a, b, dst, "changed").startswith("0 0 1 true Clipboard changed")
    assert not list(dst.iterdir())
    assert apply(a, b, dst, "keep") == "2 0 0 true"
    assert (dst / a.name).read_bytes() == a.read_bytes()
    assert (dst / "same - Copy.txt").read_bytes() == b.read_bytes()
    assert apply(a, b, dst, "move") == "0 2 0 true"
    partial = root / "partial"
    result = apply(a, b, partial, "move")
    assert result.startswith("1 1 0 true") and "Select remaining" in result, result
    assert not a.exists() and b.exists() and (partial / a.name).read_bytes() == b"alpha"
    other = root / "alpha" / "folder"
    other.mkdir()
    (other / "nested").write_bytes(b"nested")
    done = root / "complete"
    assert apply(other, b, done, "move") == "2 0 0 false"
    assert (done / "folder/nested").read_bytes() == b"nested" and not other.exists() and not b.exists()


def run(work):
    base = Path(__file__).resolve().parent
    for pattern in ("*.blood", "*.c", "package.lock", "test_desktop.ps1",
                    "TestDesktop.cs", "move_checks.ps1"):
        for source in base.glob(pattern):
            if source.is_symlink() or not source.is_file():
                raise RuntimeError(source)
            shutil.copyfile(source, work / source.name)

    # Reuse the standalone format fixture. Stub every window and clipboard
    # call at compile time. No command-line switch can enable this in release.
    bridge = work / "clipboard_win.c"
    fake = (base / "tests/clipboard_test.c").read_text(encoding="utf-8")
    prefix, _ = fake.split('#include "../clipboard_win.c"')
    if "#define OpenClipboard" not in prefix or "#define SetClipboardData" not in prefix:
        raise RuntimeError("Missing clipboard test doubles")
    for api in ("GetClipboardData", "IsClipboardFormatAvailable", "EmptyClipboard"):
        if "#define " + api not in prefix:
            raise RuntimeError("Missing clipboard test double for " + api)
    prefix = prefix.replace("#define CloseClipboard() (++closes)",
                            "#define CloseClipboard() (TRUE)")
    prefix = prefix.replace("++empties;", "++empties; sets = 0;")
    bridge.write_text(prefix + bridge.read_text(encoding="utf-8"), encoding="utf-8")

    # Send unmodified keys only to the fixture window. Native Blood tests
    # separately cover Ctrl+C, Ctrl+Insert and Ctrl+Shift+C mapping.
    anchor = "fn export_key(key: ui.KeyIn, mods: ui.Mods) -> bool {"
    inject(work / "clipboard.blood", anchor,
           anchor + "\n    if key is .F { n: 7 } || key is .F { n: 8 } || key is .F { n: 6 } { return true }")
    paste = "fn paste_key(key: ui.KeyIn, mods: ui.Mods) -> bool {"
    inject(work / "paste.blood", paste, paste + "\n    if key is .F { n: 9 } { return true }")
    inject(work / "list_keys.blood", "cut: key is .Char { ch: 120 }", "cut: key is .F { n: 6 }")
    inject(work / "list_keys.blood", "paths: event.mods.shift",
           "paths: key is .F { n: 8 }")
    driver = work / "test_desktop.ps1"
    inject(driver, "if ($IndexOnly -or $PackOnly) { $root =", "if ($WorkspaceOnly) { $root =")
    inject(driver, "    $launchArgs = if", """    $src = Join-Path $root 'a.txt'
    $dst = Join-Path $child 'a.txt'
    [IO.File]::WriteAllText($src, 'clipboard fixture')
    $launchArgs = if""")
    inject(driver, "    if ($WorkspaceOnly) {\n        Send-BrowserKey 40",
           """    if ($WorkspaceOnly) {
        Send-BrowserKey 40
        Wait-Control 'Deselect 資料'
        Send-BrowserKey 0x76
        Wait-Control 'Windows clipboard · Items (1)'
        Send-BrowserKey 0x77
        Wait-Control 'Windows clipboard · Paths (1)'
        Send-BrowserKey 35
        Wait-Control 'Deselect a.txt'
        Send-BrowserKey 0x75
        Wait-Control 'Windows clipboard · Cut (1)'
        Send-BrowserKey 36
        Wait-Control 'Deselect 資料'
        Send-BrowserKey 13
        Wait-Control 'Ctrl+V · Paste from Windows'
        Send-BrowserKey 0x78
        Wait-Control 'Move Windows clipboard items (1) here?'
        Invoke-Control Cancel
        Wait-Control 'Select item1.txt'
        if ((Test-Path $dst) -or !(Test-Path $src)) { throw 'Cancel moved a file' }
        Send-BrowserKey 0x78
        Wait-Control 'Move Windows clipboard items (1) here?'
        Invoke-Control 'Move and skip conflicts'
        Wait-Control 'Undo move'
        if ((Test-Path $src) -or [IO.File]::ReadAllText($dst) -ne 'clipboard fixture') {
            throw 'Unexpected paste result'
        }
        Invoke-Control 'Undo move'
        Wait-Control 'Redo move'
        if ((Test-Path $dst) -or [IO.File]::ReadAllText($src) -ne 'clipboard fixture') {
            throw 'Unexpected undo result'
        }
        Close-TestWindow
        return""")
    for args in (["blood", "build", "--release", "-o", "explorer.exe"],
                 ["pwsh", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden",
                  "-File", str(driver), "-WorkspaceOnly"]):
        result = subprocess.run(args, cwd=work, timeout=360, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW)
        if result.returncode:
            raise RuntimeError(result.stdout.decode("utf-8", "replace")[-3000:])
    check_transfers(work, base)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="ArkeClipboard-") as directory:
        run(Path(directory))
    print("Clipboard UI and worker passed with private test doubles")

"""Exercise the UI and worker in a disposable build without a Windows clipboard."""
from pathlib import Path
import shutil
import subprocess
import tempfile

from test_interrupted import inject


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
    prefix = prefix.replace("#define CloseClipboard() (++closes)",
                            "#define CloseClipboard() (clear(), sets = 0, TRUE)")
    bridge.write_text(prefix + bridge.read_text(encoding="utf-8"), encoding="utf-8")

    # Send unmodified keys only to the fixture window. Native Blood tests
    # separately cover Ctrl+C, Ctrl+Insert and Ctrl+Shift+C mapping.
    anchor = "fn export_key(key: ui.KeyIn, mods: ui.Mods) -> bool {"
    inject(work / "clipboard.blood", anchor,
           anchor + "\n    if key is .F { n: 7 } || key is .F { n: 8 } { return true }")
    inject(work / "list_keys.blood", "paths: event.mods.shift",
           "paths: key is .F { n: 8 }")
    driver = work / "test_desktop.ps1"
    inject(driver, "    if ($WorkspaceOnly) {\n        Send-BrowserKey 40",
           """    if ($WorkspaceOnly) {
        Send-BrowserKey 40
        Wait-Control 'Deselect 資料'
        Send-BrowserKey 0x76
        Wait-Control 'Windows clipboard · Items (1)'
        Send-BrowserKey 0x77
        Wait-Control 'Windows clipboard · Paths (1)'
        Close-TestWindow
        return""")
    for args in (["blood", "build", "--release", "-o", "explorer.exe"],
                 ["pwsh", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden",
                  "-File", str(driver), "-WorkspaceOnly"]):
        subprocess.run(args, cwd=work, check=True, timeout=360,
                       creationflags=subprocess.CREATE_NO_WINDOW)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="ArkeClipboard-") as directory:
        run(Path(directory))
    print("Clipboard UI and worker passed with private test doubles")

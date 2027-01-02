"""Interrupt real pane transfers deterministically in a private package copy."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def inject(path, anchor, replacement):
    text = path.read_text(encoding="utf-8")
    if text.count(anchor) != 1:
        raise RuntimeError(f"Check fault injection point in {path.name}")
    path.write_text(text.replace(anchor, replacement), encoding="utf-8")


def copy_package(work):
    package = Path(__file__).resolve().parent
    for pattern in ("*.blood", "*.c", "package.lock"):
        for source in package.glob(pattern):
            if source.is_symlink() or not source.is_file():
                raise RuntimeError(source)
            shutil.copyfile(source, work / source.name)
    anchor = "int ok = !discard || SetFileInformationByHandle"
    inject(work / "extract_win.c", anchor,
           'if (discard && GetEnvironmentVariableW(L"ARKE_TEST_DISCARD_FAILURE", NULL, 0)) '
           '{ CloseHandle(h); return 0; }\n    ' + anchor)


def build_host(work, entry):
    exe = work / "interrupt.exe"
    subprocess.run(["blood", "build", entry, "--release", "-o", str(exe)],
                   cwd=work, check=True, timeout=300, creationflags=subprocess.CREATE_NO_WINDOW,
                   env=dict(os.environ, BLOOD_OFFLINE="1"))
    return exe


def check(work, exe, nested, fail):
    root = work / f"case-{nested}-{fail}"
    src, dst = root / "source", root / "destination"
    src.mkdir(parents=True)
    dst.mkdir()
    (src / "complete").touch()
    (src / "later").write_bytes(b"untouched")
    name = Path("途中/inner/data") if nested else Path("途中")
    original, output = src / name, dst / name
    original.parent.mkdir(parents=True, exist_ok=True)
    data = bytes(range(256)) * 2049
    original.write_bytes(data)
    marker = b"[ZoneTransfer]\r\nZoneId=3\r\n"
    Path(str(original) + ":Zone.Identifier").write_bytes(marker)
    env = os.environ.copy()
    env.pop("ARKE_TEST_DISCARD_FAILURE", None)
    if fail:
        env["ARKE_TEST_DISCARD_FAILURE"] = "1"
    result = subprocess.run([exe, src, dst, "batch"], check=True, timeout=30, env=env,
                            capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
    report, progress = result.stdout.decode().splitlines()
    assert progress == "Bytes written · 262144", progress
    assert original.read_bytes() == data
    assert Path(str(original) + ":Zone.Identifier").read_bytes() == marker
    assert (dst / "complete").read_bytes() == b"" and not (dst / "later").exists()
    assert output.parent.is_dir()
    if fail:
        assert output.read_bytes() == data[:262144]
        assert Path(str(output) + ":Zone.Identifier").read_bytes() == marker
        assert report.startswith("Stopped · 1 copied · 0 skipped · 1 failed · Output cleanup failed."), report
        assert str(dst / "途中") in report, report
    else:
        assert not output.exists()
        assert report == "Stopped · 1 copied · 0 skipped · 0 failed", report


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="ArkeInterrupted-") as directory:
        work = Path(directory)
        copy_package(work)
        # The first item is empty. Stop after the next file's first actual write.
        anchor = "count_written(bytes, result.to_u64())"
        inject(work / "checked.blood", anchor,
               anchor + "\n        stop.store(true, .Release)")
        executable = build_host(work, "arke.checked_test.main")
        for nested in (False, True):
            for fail in (False, True):
                check(work, executable, nested, fail)
    print("Interrupted NTFS copy and discard failure fixtures passed")

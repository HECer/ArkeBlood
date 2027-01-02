"""Exercise the same checked NTFS operations as the pane worker."""
import msvcrt
import subprocess
import sys
import tempfile
from pathlib import Path


def attempt(src, dst, expected="1", mode="copy", change=None, stop=False, retry=None):
    host = sys.argv[1] if len(sys.argv) > 1 else "checked_test.exe"
    args = [str(Path(host).resolve()), src, dst, mode]
    if retry is not None:
        args.append(retry)
    with subprocess.Popen(args,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, creationflags=subprocess.CREATE_NO_WINDOW) as proc:
        try:
            state = proc.stdout.readline().strip()
            if state == b"Rejected":
                assert expected == "Rejected", (src, dst, expected)
                return
            assert state == b"Ready", state
            if change:
                change()
            out, err = proc.communicate(bytes([0 if stop else 1]), timeout=30)
            assert proc.returncode == 0 and out.decode().strip() == expected, (src, dst, out, err)
        finally:
            if proc.poll() is None:
                proc.kill()


def check(root):
    a, b = root / "資料", root / "target"
    a.mkdir()
    b.mkdir()
    src = a / "a.txt"
    dst = b / "résumé.txt"
    data = bytes(range(256)) * 1025
    src.write_bytes(data)
    attempt(src, a / "other", "Rejected")
    attempt(src, dst, "0", stop=True)
    assert not dst.exists()
    # Allow the first chunk through, then fail the next ReadFile on NTFS.
    with src.open("rb") as held:
        held.seek(262144)
        msvcrt.locking(held.fileno(), msvcrt.LK_NBLCK, 1)
        try:
            attempt(src, dst, "0\n262144", "count")
            assert not dst.exists()
        finally:
            msvcrt.locking(held.fileno(), msvcrt.LK_UNLCK, 1)
    assert src.read_bytes() == data
    attempt(src, dst, f"1\n{len(data)}", "count")
    assert dst.read_bytes() == data
    attempt(src, dst, "2\n0", "count")
    attempt(src, dst, "2", "move")
    retry = b / "retry.txt"
    first = a / "before.txt"

    def replace_before_retry():
        src.rename(first)
        src.write_text("changed")

    attempt(src, dst, "0", "move", replace_before_retry, retry=retry)
    assert not retry.exists() and src.read_text() == "changed"
    src.unlink()
    first.rename(src)
    assert src.read_bytes() == data and dst.read_bytes() == data
    dst.unlink()
    attempt(src, dst, "1\n1", "undo")
    assert src.read_bytes() == data and not dst.exists()
    tag = b"[ZoneTransfer]\r\nZoneId=4\r\n"
    Path(str(src) + ":Zone.Identifier").write_bytes(tag)
    attempt(src, dst, f"1\n{len(data)}", "count")
    assert Path(str(dst) + ":Zone.Identifier").read_bytes() == tag
    dst.unlink()
    extra = Path(str(src) + ":extra")
    extra.write_bytes(b"retain this stream")
    attempt(src, dst, "0")
    assert not dst.exists() and extra.read_bytes() == b"retain this stream"
    extra.unlink()
    zone = Path(str(src) + ":Zone.Identifier")
    zone.write_bytes(b"x" * 16385)
    attempt(src, dst, "0")
    assert not dst.exists() and zone.stat().st_size == 16385
    zone.write_bytes(tag)

    def replace_source():
        src.rename(a / "original")
        src.write_text("replacement")

    attempt(src, dst, "0", "move", replace_source)
    assert src.read_text() == "replacement" and not dst.exists()

    def replace_destination():
        b.rename(root / "old")
        b.mkdir()

    attempt(src, dst, "0", "copy", replace_destination)
    assert not dst.exists() and not (root / "old" / dst.name).exists()
    tree = a / "tree"
    nested = tree / "folder"
    nested.mkdir(parents=True)
    (nested / "📁.txt").write_bytes(data)
    (tree / "empty").mkdir()
    sizes = (0, 8191, 8192, 8193, 65535, 65536, 65537, 131072, 262143, 262144, 262145)
    for size in sizes:
        (nested / str(size)).write_bytes(data[:size])
    Path(str(nested / "65536") + ":Zone.Identifier").write_bytes(tag)
    attempt(tree, nested / "loop", "Rejected")
    attempt(tree, b / "out")
    attempt(tree, b / "out", "2")
    assert (b / "out/folder/📁.txt").read_bytes() == data
    assert (b / "out/empty").is_dir()
    for size in sizes:
        assert (b / "out/folder" / str(size)).read_bytes() == data[:size]
    assert Path(str(b / "out/folder/65536") + ":Zone.Identifier").read_bytes() == tag
    attempt(tree, b / "moved", "1\n1", "undo")
    assert (nested / "📁.txt").read_bytes() == data
    alias = a / "alias"
    alias.hardlink_to(src)
    attempt(alias, dst, "Rejected")
    alias.unlink()
    try:
        alias.symlink_to(src)
    except OSError as exc:
        if exc.winerror != 1314:
            raise
        print("Symlink fixture skipped without Windows symlink permission")
    else:
        attempt(alias, dst, "Rejected")
        (tree / "child-link").symlink_to(src)
        attempt(tree, b / "limited", "0")
        assert not (b / "limited/child-link").exists()
    assert not dst.exists()


with tempfile.TemporaryDirectory(prefix="ArkeChecked-") as folder:
    check(Path(folder))
print("NTFS pane fixtures passed")

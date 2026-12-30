"""Exercise the same checked NTFS operations as the pane worker."""
import subprocess
import tempfile
from pathlib import Path


def attempt(src, dst, expected="1", mode="copy", change=None, stop=False, retry=None):
    args = [str(Path("checked_test.exe").resolve()), src, dst, mode]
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
    attempt(src, dst)
    assert dst.read_bytes() == data
    attempt(src, dst, "2")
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
    attempt(src, dst)
    assert Path(str(dst) + ":Zone.Identifier").read_bytes() == tag
    dst.unlink()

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
    attempt(tree, nested / "loop", "Rejected")
    attempt(tree, b / "out")
    attempt(tree, b / "out", "2")
    assert (b / "out/folder/📁.txt").read_bytes() == data
    assert (b / "out/empty").is_dir()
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

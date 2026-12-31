"""Exercise the actual NTFS handles used by the archive worker."""
from pathlib import Path
from subprocess import Popen, PIPE, CREATE_NO_WINDOW, check_output
import tempfile
import zipfile

DRIVER = Path(__file__).with_name("extract_test.exe")


def run(path, expect, change=None, stop=False):
    with Popen([DRIVER, path], stdin=PIPE, stdout=PIPE, stderr=PIPE,
               creationflags=CREATE_NO_WINDOW) as child:
        try:
            first = child.stdout.readline().strip()
            if first == b"Ready":
                if change:
                    change()
                out, err = child.communicate(bytes([0 if stop else 1]), timeout=30)
            else:
                out, err = child.communicate(timeout=10)
                out = first + out
            if child.returncode or not out.decode().startswith(expect):
                raise AssertionError((path, child.returncode, expect, out, err))
        finally:
            if child.poll() is None:
                child.kill()


def archive(path, names):
    with zipfile.ZipFile(path, "x") as z:
        for i, name in enumerate(names):
            z.writestr(name, b"" if name.endswith("/") else bytes(range(256)) * 1025,
                       zipfile.ZIP_DEFLATED if i % 2 else zipfile.ZIP_STORED)


def create_case(root, scenario):
    base = root / ("ArkePack-" + scenario)
    folder = base / "資料"
    (folder / "empty").mkdir(parents=True)
    note = base / "note.txt"
    note.write_bytes(b"abc")
    item = folder / "story.txt"
    data = bytes(range(256)) * 256 + b"x"
    item.write_bytes(data)
    old = base / "Arke-1.zip.partial"
    old.write_bytes(b"untouched")
    first = base / (base.name + ".zip")
    first.write_bytes(b"existing")
    output = base / (base.name + " (2).zip")
    zone = ":Zone.Identifier"
    marker = b"[ZoneTransfer]\r\nZoneId=4\r\n"
    Path(str(item) + zone).write_bytes(marker)
    if scenario == "invalid":
        Path(str(note) + zone).write_bytes(b"invalid")
    if scenario in ("ads", "dir-ads"):
        Path(str(folder if scenario == "dir-ads" else item) + ":extra").write_bytes(b"private")
    with Popen([DRIVER, "--pack", base], stdin=PIPE, stdout=PIPE, stderr=PIPE,
               creationflags=CREATE_NO_WINDOW) as child:
        try:
            line = child.stdout.readline().decode().strip()
            if scenario in ("ads", "dir-ads", "invalid"):
                assert line.startswith("Rejected "), (scenario, line)
            else:
                assert line == "Ready " + output.name, (scenario, line)
                if scenario == "race":
                    output.write_bytes(b"someone else")
                if scenario == "change":
                    item.rename(folder / "old.txt")
                    item.write_bytes(data)
                if scenario == "add":
                    (folder / "new").touch()
            out, err = child.communicate(bytes([int(scenario != "stop")]), timeout=30)
            assert child.returncode == 0, (scenario, child.returncode, err)
        finally:
            if child.poll() is None:
                child.kill()
    assert old.read_bytes() == b"untouched" and first.read_bytes() == b"existing"
    assert list(base.glob("*.partial")) == [old]
    assert item.read_bytes() == data and note.read_bytes() == b"abc"
    if scenario == "success":
        assert out.strip() == b"Created 4 65540", out
        assert Path(str(output) + zone).read_bytes() == marker
        with zipfile.ZipFile(output) as reader:
            assert reader.testzip() is None
            assert sorted(reader.namelist()) == ["note.txt", "資料/", "資料/empty/", "資料/story.txt"]
            assert reader.read("資料/story.txt") == data
            assert reader.read("note.txt") == b"abc"
        run(output, "Extracted 2 files")
    elif scenario == "race":
        assert output.read_bytes() == b"someone else" and out.startswith(b"Failed ")
    else:
        assert not output.exists()


def main(root):
    for case in ("success", "stop", "invalid", "ads", "dir-ads", "race", "change", "add"):
        create_case(root, case)
    print("Checked ZIP creation, ZoneId, cancellation and source races passed")
    stored = root / "created.zip"
    stored.write_bytes(check_output([DRIVER, "--stored-fixture"], timeout=30,
                                    creationflags=CREATE_NO_WINDOW))
    payload = bytes(range(256)) * 256 + b"\0"
    with zipfile.ZipFile(stored) as reader:
        assert reader.testzip() is None
        assert reader.namelist() == ["empty/", "資料/", "資料/📁.txt", ".hidden"]
        assert all(item.compress_type == zipfile.ZIP_STORED for item in reader.infolist())
        assert reader.read("資料/📁.txt") == payload
        assert reader.read(".hidden") == b""
    run(stored, "Extracted 2 files")
    extracted = root / "created.zip.extracted"
    assert (extracted / "empty").is_dir()
    assert (extracted / "資料/📁.txt").read_bytes() == payload
    assert (extracted / ".hidden").read_bytes() == b""
    print("Stored ZIP cross-reader round trip passed")

    source = root / "資料"
    source.mkdir()
    path = source / "book.zip"
    output = source / "book.zip.extracted"
    archive(path, ["empty/", "inner/📁.txt", "raw.bin"])
    original = path.read_bytes()
    run(path, "Stopped before", stop=True)
    assert not output.exists()
    run(path, "Extracted 2 files")
    assert path.read_bytes() == original
    assert (output / "empty").is_dir()
    for name in ["inner/📁.txt", "raw.bin"]:
        target = output / name
        assert target.read_bytes() == bytes(range(256)) * 1025
        assert Path(str(target) + ":Zone.Identifier").read_bytes() == b"[ZoneTransfer]\r\nZoneId=3\r\n"
    run(path, "Cannot create output")
    assert (output / "raw.bin").read_bytes() == bytes(range(256)) * 1025

    marked = source / "marked.zip"
    archive(marked, ["raw"])
    zone = Path(str(marked) + ":Zone.Identifier")
    zone.write_bytes(b"[ZoneTransfer]\r\nZoneId=4\r\nHostUrl=https://example.test/a\r\n")
    run(marked, "Extracted 1 file to ", change=marked.unlink)
    assert (source / "marked.zip.extracted/raw:Zone.Identifier").read_bytes() == b"[ZoneTransfer]\r\nZoneId=4\r\n"

    for i, (names, error) in enumerate([
        (["good", "com¹.log"], "Invalid Windows name"),
        (["A/foo", "a/bar"], "Conflicting Windows names"),
        (["a/A", "a/a"], "Conflicting Windows names"),
    ]):
        bad = source / f"bad{i}.zip"
        archive(bad, names)
        run(bad, error)
        assert not Path(str(bad) + ".extracted").exists()

    broken = source / "broken.zip"
    archive(broken, ["file"])
    data = bytearray(broken.read_bytes())
    data[50] ^= 1
    broken.write_bytes(data)
    run(broken, "Decode or checksum failed at file")
    assert not (source / "broken.zip.extracted/file").exists()

    unsafe = source / "unsafe.zip"
    archive(unsafe, ["x"])
    Path(str(unsafe) + ":Zone.Identifier").write_bytes(b"malformed")
    run(unsafe, "Browse only")

    large = source / "large.zip"
    with zipfile.ZipFile(large, "x", zipfile.ZIP_DEFLATED) as z:
        z.writestr("first", b"never written")
        z.writestr("big", bytes(8388609))
    run(large, "Extraction limit is 8 MiB")
    assert not (source / "large.zip.extracted").exists()

    partial = source / "partial.zip"
    archive(partial, ["complete", "broken"])
    with zipfile.ZipFile(partial) as z:
        offset = z.getinfo("broken").header_offset + 36
    data = bytearray(partial.read_bytes())
    data[offset + 10] ^= 1
    partial.write_bytes(data)
    run(partial, "Decode or checksum failed at broken. Kept 1 file in ")
    assert (source / "partial.zip.extracted/complete").read_bytes() == bytes(range(256)) * 1025
    assert not (source / "partial.zip.extracted/broken").exists()

    sentinel = root / "sentinel"
    sentinel.mkdir()
    (sentinel / "raw.bin").write_bytes(b"untouched")
    link = source / "link.zip"
    archive(link, ["raw.bin"])
    alias = source / "link.zip.extracted"
    try:
        alias.symlink_to(sentinel, target_is_directory=True)
    except OSError as exc:
        if exc.winerror != 1314:
            raise
        print("Directory symlink fixture skipped, privilege unavailable")
    else:
        try:
            run(link, "Cannot create output")
            assert (sentinel / "raw.bin").read_bytes() == b"untouched"
            archive(sentinel / "inside.zip", ["raw.bin"])
            run(alias / "inside.zip", "Browse only")
            assert not (sentinel / "inside.zip.extracted").exists()
        finally:
            if alias.is_symlink() and alias.resolve() == sentinel:
                alias.unlink()

    def replace_parent():
        source.rename(root / "old")
        source.mkdir()

    run(path, "Source folder changed", change=replace_parent)
    assert not output.exists()
    print("NTFS extraction fixtures passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="Arke extraction ") as work:
        # Windows runners may expose TEMP through an 8.3 alias. Watch
        # registration checks the exact normalized path of its handle.
        main(Path(work).resolve())

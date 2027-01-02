"""Exercise the Blood profile host only against fresh private test directories."""
from pathlib import Path
import json
import os
import struct
import subprocess
import tempfile
import zlib
from threading import Timer

from test_interrupted import build_host, copy_package, inject


def run(exe, base, mode, expected, fault=""):
    result = subprocess.run([exe, base, mode], timeout=30, env=dict(os.environ, PROFILE_FAULT=fault),
                            capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
    if result.returncode != expected:
        raise AssertionError((mode, result.returncode, expected, result.stdout[-256:], result.stderr[-256:]))


def race(exe, root, change, mode="wait", expected=3):
    with subprocess.Popen([exe, root, mode], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          creationflags=subprocess.CREATE_NO_WINDOW) as first:
        deadline = Timer(30, first.kill)
        deadline.start()
        try:
            if first.stdout.readline().strip() != b"ready":
                raise AssertionError("first window did not finish loading")
            change()
            first.communicate(b"go\n", timeout=15)
            assert first.returncode == expected, first.returncode
        finally:
            deadline.cancel()
            deadline.join()
            if first.poll() is None:
                first.kill()


def check_walk(root, books, exe):
    chapter = books / "部" / "chapter 1"
    chapter.mkdir(parents=True)
    expected = {"1 部", "2 部/chapter 1"}
    for i in range(512):
        relative = f"部/chapter 1/story-{i}.txt"
        (books / relative).write_bytes(bytes(i))
        expected.add("3 " + relative)
    for excluded in (".private", "target", "ArkeBloodIndex-v1", "node_modules"):
        folder = books / excluded
        folder.mkdir()
        (folder / "omitted.txt").write_bytes(b"fixture")
    run(exe, root, "cache-doc-stop", 2)
    other = root / "other-books"
    books.rename(other)
    books.mkdir()
    run(exe, root, "cache-doc-walk", 0)
    books.rmdir()
    other.rename(books)
    target = root / "outside-books"
    target.mkdir()
    (target / "unrelated.txt").write_bytes(b"fixture")
    link = books / "shortcut"
    try:
        link.symlink_to(target, target_is_directory=True)
    except OSError as error:
        if error.winerror != 1314:
            raise
        print("Index symlink fixture skipped without symlink permission")
    try:
        result = subprocess.run([exe, root, "cache-doc-walk"], timeout=45, stdout=subprocess.PIPE,
                                creationflags=subprocess.CREATE_NO_WINDOW)
    finally:
        if link.is_symlink() and link.resolve() == target:
            link.unlink()
    assert (target / "unrelated.txt").read_bytes() == b"fixture"
    assert result.returncode == 1, result.returncode
    names = result.stdout.decode("utf-8").splitlines()
    assert len(names) == len(expected) and set(names) == expected
    print("NTFS enumeration, directory replacement, exclusions and cancellation passed")


def check_snapshot(root, books, folder, exe):
    # Force multiple pages and retain the independent walk's 512 text hits.
    (books / "dir").mkdir()
    for leaf in ("报告.pdf", "報告.pdf", "行.bin", "résumé.pdf", "resume.pdf"):
        (books / "dir" / leaf).touch()
    walk = subprocess.run([exe, root, "cache-doc-walk"], capture_output=True, timeout=30,
                          creationflags=subprocess.CREATE_NO_WINDOW)
    assert walk.returncode == 1, (walk.returncode, walk.stdout[-128:])
    for i in range(6000):
        (books / f"batch-{i:05d}.bin").touch()
    run(exe, root, "cache-doc-build", 1)
    snapshot = folder / "index-0000000000000003.bin"
    original = snapshot.read_bytes()
    assert len(original) > 262144
    offset = 0
    while offset < len(original):
        length, checksum = struct.unpack_from("<II", original, offset)
        offset += 8
        assert checksum == zlib.crc32(original[offset:offset + length])
        offset += length
    assert offset == len(original)

    def query(mode="cache-doc-query", success=True):
        result = subprocess.run([exe, root, mode], timeout=60, stdout=subprocess.PIPE,
                                creationflags=subprocess.CREATE_NO_WINDOW)
        assert result.returncode == int(success), (mode, result.returncode)
        if not success:
            assert not result.stdout
        return result.stdout.decode("utf-8").splitlines()

    names = [f"部/chapter 1/story-{i}.txt" for i in range(512)]
    assert query() == names
    assert sorted(query("cache-doc-query-han")) == sorted(["dir/报告.pdf", "dir/報告.pdf"])
    assert query("cache-doc-query-mixed") == []
    assert query("cache-doc-query-alt") == ["dir/行.bin"]
    assert sorted(query("cache-doc-query-plain")) == ["dir/resume.pdf", "dir/résumé.pdf"]
    assert query("cache-doc-query-accent") == ["dir/résumé.pdf"]
    leaf = books / names[12]
    race(exe, root, lambda: leaf.write_bytes(bytes(700)), "cache-doc-build-race", 0)
    assert snapshot.read_bytes() == original and not snapshot.with_suffix(".part").exists()
    assert query("cache-doc-query-size") == [names[12]]
    replacement = books / "replacement"
    replacement.write_bytes(bytes(700))
    os.replace(replacement, leaf)
    query(success=False)
    run(exe, root, "cache-doc-build", 1)
    assert query() == names
    original = snapshot.read_bytes()
    damaged = bytearray(original)
    damaged[-12] ^= 1

    def alter_record(offset, value):
        edited = bytearray(original)
        frame = 8 + struct.unpack_from("<I", edited)[0]
        size = struct.unpack_from("<I", edited, frame)[0]
        struct.pack_into("<H", edited, frame + 16 + offset, value)
        crc = zlib.crc32(edited[frame + 8:frame + 8 + size])
        struct.pack_into("<I", edited, frame + 4, crc)
        return edited

    # Even a nonmatching leaf must be validated before skipping its row.
    # Replace the first character with a path separator and repair the CRC.
    bad_miss = bytearray(original)
    frame = 8 + struct.unpack_from("<I", original)[0]
    while True:
        size = struct.unpack_from("<I", original, frame)[0]
        start = frame + 8
        end = start + size
        pos = original.find(b"batch-00000.bin", start, end)
        if pos >= 0:
            bad_miss[pos] = ord("/")
            struct.pack_into("<I", bad_miss, frame + 4, zlib.crc32(bad_miss[start:end]))
            break
        frame = end

    for data in (b"", original[:11], original[:-1], original + b"x", damaged, bad_miss,
                 alter_record(0, 2), alter_record(2, 65535)):
        snapshot.write_bytes(data)
        query(success=False)
    snapshot.write_bytes(original)
    assert query() == names
    stage = snapshot.with_suffix(".part")
    snapshot.rename(stage)
    run(exe, root, "cache-doc-build", 1)
    assert not stage.exists() and query() == names
    stage.write_bytes(b"unmanaged")
    try:
        run(exe, root, "cache-doc-build", 0)
        assert stage.read_bytes() == b"unmanaged" and query() == names
    finally:
        stage.unlink()
    print("Paged index restart, live size, identity and damaged snapshot checks passed")


def check_index_service(root, exe):
    profile = root / "ArkePreferences-worker"
    nested = profile / "Books" / "nested"
    nested.mkdir(parents=True)
    (nested / "a.txt").write_bytes(b"a")
    run(exe, profile, "cache-create", 1)
    run(exe, profile, "cache-doc-add", 1)
    race(exe, profile, lambda: (nested / "b.txt").write_bytes(b"b"), "service-watch", 1)
    race(exe, profile, lambda: (nested / "c.txt").write_bytes(b"c"), "service-pause", 1)
    assert sorted(p.name for p in nested.iterdir()) == ["a.txt", "b.txt", "c.txt"]
    print("Index worker automatic repair, pause, stale revision and resume passed")


def check_index_store(root, exe):
    folder = root / "ArkeBloodIndex-v1"
    run(exe, root, "cache-read", 3)
    run(exe, root, "cache-take", 3)
    assert not folder.exists()
    folder.mkdir()
    sentinel = folder / "unmanaged"
    sentinel.write_bytes(b"fixture")
    run(exe, root, "cache-create", 0)
    run(exe, root, "cache-read", 0)
    assert list(folder.iterdir()) == [sentinel] and sentinel.read_bytes() == b"fixture"
    folder.rename(root / "unmanaged-folder")
    run(exe, root, "cache-create", 1)
    assert not list(folder.iterdir())
    run(exe, root, "cache-read", 2)

    def second_window():
        run(exe, root, "cache-take", 2)
        run(exe, root, "cache-read", 2)
        run(exe, root, "cache-doc-init", 0)

    race(exe, root, second_window, "cache-wait", 1)
    run(exe, root, "cache-take", 1)
    assert not list(folder.iterdir())
    print("Private NTFS index directory and writer handoff passed")
    path = folder / "locations.v1"
    run(exe, root, "cache-doc-read", 2)
    run(exe, root, "cache-doc-init", 1)
    run(exe, root, "cache-doc-init", 3)
    run(exe, root, "cache-doc-read", 1)
    original = path.read_bytes()
    payload = original[12:]
    assert struct.unpack("<III", original[:12]) == (0x31494241, len(payload), zlib.crc32(payload))
    assert json.loads(payload)["roots"][0]["path"] == "C:/資料"
    for data in (b"", original[:11], original[:-1], original + b"!", original[:-1] + b"!",
                 original[:4] + b"\xff" * 4 + original[8:]):
        path.write_bytes(data)
        run(exe, root, "cache-doc-read", 0)
        run(exe, root, "cache-doc-init", 0)
        assert path.read_bytes() == data
    path.write_bytes(original)
    alias = folder / "alias"
    os.link(path, alias)
    try:
        run(exe, root, "cache-doc-read", 0)
    finally:
        alias.unlink()
    run(exe, root, "cache-doc-remove", 1)
    run(exe, root, "cache-doc-read", 1)
    run(exe, root, "cache-doc-init", 3)
    after = json.loads(path.read_bytes()[12:])
    assert after["revision"] == 2 and after["roots"] == [] and after["retired"] == [1]
    books = root / "Books"
    books.mkdir()

    def replace_before_confirmation():
        books.rename(root / "former-books")
        books.mkdir()

    race(exe, root, replace_before_confirmation, "cache-doc-confirm", 0)
    assert json.loads(path.read_bytes()[12:]) == after
    run(exe, root, "cache-doc-add", 1)
    run(exe, root, "cache-doc-add", 0)
    check_walk(root, books, exe)
    check_snapshot(root, books, folder, exe)
    run(exe, root, "cache-doc-pause", 1)
    paused = json.loads(path.read_bytes()[12:])
    assert paused["paused"] and paused["revision"] == 4 and paused["roots"][0]["id"] == 3
    assert paused["roots"][0]["path"] == books.as_posix()
    run(exe, root, "cache-doc-build", 0)
    run(exe, root, "cache-doc-resume", 1)
    race(exe, root, lambda: run(exe, root, "cache-doc-clear", 1), "cache-doc-monitor")
    run(exe, root, "cache-doc-read", 1)
    cleared = json.loads(path.read_bytes()[12:])
    assert not cleared["paused"] and cleared["revision"] == 6 and cleared["retired"] == [1, 3]
    assert cleared["roots"] == [] and books.is_dir()
    assert {file.name for file in folder.iterdir()} == {"locations.v1", "index-0000000000000003.bin"}
    snapshot = folder / "index-0000000000000003.bin"
    with snapshot.open("rb"):
        run(exe, root, "cache-doc-purge", 4)
        assert json.loads(path.read_bytes()[12:]) == cleared
    run(exe, root, "cache-doc-purge", 1)
    purged = json.loads(path.read_bytes()[12:])
    assert purged["revision"] == 7 and not purged["retired"] and not purged["roots"]
    assert list(folder.iterdir()) == [path] and (books / "batch-00000.bin").exists()
    print("Index revision, corruption, stale write and removal checks passed")


def check_index_probe(fixture, exe):
    import ctypes
    from ctypes import wintypes

    root = fixture / "ArkePreferences-index"
    root.mkdir()
    parent = root / ".nested"
    parent.mkdir()
    leaf = parent / "資料.txt"
    leaf.write_bytes(b"abc")
    run(exe, root, "index-hide", 0)
    run(exe, root, "index-show", 1)
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    open_dir = kernel.CreateFileW
    open_dir.restype = wintypes.HANDLE
    open_dir.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p,
                         wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    handles = []

    def deny_listing():
        # Deny sharing of directory reads while the child remains readable.
        handle = open_dir(str(parent), 1, 0, None, 3, 0x02000000, None)
        if handle == ctypes.c_void_p(-1).value:
            raise ctypes.WinError(ctypes.get_last_error())
        handles.append(handle)
        assert leaf.read_bytes() == b"abc"

    try:
        race(exe, root, deny_listing, "index-wait")
    finally:
        for handle in handles:
            assert kernel.CloseHandle(handle)
    # Only the disposable parent gets an explicit non-inheriting deny.
    # A direct read of the child must still succeed on this fixture.
    def permissions(action, rights):
        tool = Path(os.environ["SystemRoot"]) / "System32" / "icacls.exe"
        subprocess.run([tool, parent, action, rights, "/L"], check=True, timeout=15,
                       stdout=subprocess.PIPE, creationflags=subprocess.CREATE_NO_WINDOW)

    def revoke():
        permissions("/deny", "*S-1-1-0:(RD)")
        assert leaf.read_bytes() == b"abc"

    try:
        race(exe, root, revoke, "index-wait")
    finally:
        permissions("/remove:d", "*S-1-1-0")
    run(exe, root, "index-show", 1)

    def replace_root():
        previous = fixture / "previous"
        root.rename(previous)
        root.mkdir()
        (previous / ".nested").rename(parent)

    race(exe, root, replace_root, "index-wait")
    alternate = parent / "replacement"
    alternate.write_bytes(b"abc")
    race(exe, root, lambda: os.replace(alternate, leaf), "index-wait")
    def update_metadata():
        leaf.write_bytes(b"abcdef")
        os.utime(leaf, (946728000, 946728000))

    race(exe, root, update_metadata, "index-wait", 1)
    print("NTFS index identity, ancestor access, visibility and live size and time checks passed")


def faults(root, path):
    with tempfile.TemporaryDirectory(prefix="ArkeProfileFaults-") as tmp:
        work = Path(tmp)
        copy_package(work)
        native = work / "extract_win.c"
        # Inject only in a private host. No fault switches in shipped code.
        anchor = "int32_t arke_cache_document("
        inject(native, anchor, r"""
static int fault(WCHAR mode) {
    WCHAR value[2];
    return GetEnvironmentVariableW(L"PROFILE_FAULT", value, 2)==1 && value[0]==mode;
}
""" + anchor)
        inject(native, "WriteFile(tmp,replacement,(DWORD)size,", "WriteFile(tmp,replacement,(DWORD)size-fault(L'W'),")
        inject(native, "!FlushFileBuffers(tmp)", "fault(L'F') || !FlushFileBuffers(tmp)")
        inject(native, "status=NtSetInformationFile(tmp,", "status=fault(L'P') ? (NTSTATUS)-1 : NtSetInformationFile(tmp,")
        inject(native, "result=CloseHandle(tmp) ? 1 : 5;", "result=CloseHandle(tmp) && !fault(L'A') ? 1 : 5;")
        inject(native, "WriteFile(stage,next,(DWORD)length,", "WriteFile(stage,next,(DWORD)length-fault(L'W'),")
        inject(native, "!FlushFileBuffers(stage)", "fault(L'F') || !FlushFileBuffers(stage)")
        inject(native, "status=NtSetInformationFile(stage,", "status=fault(L'P') ? (NTSTATUS)-1 : NtSetInformationFile(stage,")
        inject(native, "WriteFile(file,bytes,(DWORD)size,&sent", "WriteFile(file,bytes,(DWORD)size-fault(L'W'),&sent")
        inject(native, "FlushFileBuffers(stage)==FALSE", "fault(L'F') || FlushFileBuffers(stage)==FALSE")
        inject(native, "status = NtSetInformationFile(stage,", "status = fault(L'P') ? (NTSTATUS)-1 : NtSetInformationFile(stage,")
        exe = build_host(work, "arke.profile_test.main")
        scan = root / "ArkePreferences-scan"
        scan.mkdir()
        books = scan / "Books"
        books.mkdir()
        (books / "report.txt").write_bytes(b"first")
        run(exe, scan, "cache-create", 1)
        run(exe, scan, "cache-doc-add", 1)
        run(exe, scan, "cache-doc-build", 1)
        saved = scan / "ArkeBloodIndex-v1" / "index-0000000000000001.bin"
        pristine = saved.read_bytes()
        (books / "report.txt").write_bytes(b"second")
        for mode in ("W", "F", "P"):
            run(exe, scan, "cache-doc-build", 0, mode)
            assert pristine == saved.read_bytes() and not saved.with_suffix(".part").exists()
        # A canceled rebuild is distinct from a failed write. Inject the
        # stop only into this disposable test package after one record.
        inject(work / "index_snapshot.blood", "        count += 1",
               "        count += 1\n        stop.store(true, .Release)")
        exe = build_host(work, "arke.profile_test.main")
        run(exe, scan, "cache-doc-build", 0)
        assert pristine == saved.read_bytes() and not saved.with_suffix(".part").exists()
        print("Snapshot short write, flush, publication and cancellation checks passed")
        cache = root / "ArkePreferences-faults"
        cache.mkdir()
        run(exe, cache, "cache-create", 1)
        run(exe, cache, "cache-doc-init", 1)
        document = cache / "ArkeBloodIndex-v1" / "locations.v1"
        initial = document.read_bytes()
        for mode in ("W", "F", "P"):
            run(exe, cache, "cache-doc-remove", 0, mode)
            assert document.read_bytes() == initial and list(document.parent.iterdir()) == [document]
            run(exe, cache, "cache-doc-read", 1)
        original = path.read_bytes()
        for mode in ("W", "F", "P"):
            run(exe, root, "save", 0, mode)
            assert path.read_bytes() == original and list(path.parent.iterdir()) == [path]
        run(exe, root, "save", 5, "A")
        assert json.loads(path.read_bytes())["revision"] == 3
        assert list(path.parent.iterdir()) == [path]


def check(root, exe):
    folder = root / "ArkeBlood"
    path = folder / "settings.json"
    run(exe, root, "load", 2)
    assert not folder.exists()
    run(exe, root, "create", 1)
    original = path.read_bytes()
    assert json.loads(original)["revision"] == 1
    run(exe, root, "create", 3)
    lock = folder / "settings.lock"
    lock.write_bytes(b"occupied")
    run(exe, root, "save", 4)
    assert lock.read_bytes() == b"occupied" and path.read_bytes() == original
    lock.unlink()
    alias = folder / "other.json"
    os.link(path, alias)
    try:
        run(exe, root, "load", 0)
        run(exe, root, "save", 0)
        assert alias.read_bytes() == original
    finally:
        alias.unlink()
    for data in (b"", b"\xff", b" " * 262145, b'{"revision":-1}', b'{"version":1,"revision":0}'):
        path.write_bytes(data)
        run(exe, root, "save", 0)
        assert path.read_bytes() == data
    path.write_bytes(original)
    # A same-revision replacement must still conflict, even byte for byte.
    alias.write_bytes(original)
    race(exe, root, lambda: os.replace(alias, path))
    assert path.read_bytes() == original
    modified = original.replace(b'"system"', b'"zh_tw" ')
    assert len(modified) == len(original) and modified != original
    race(exe, root, lambda: path.write_bytes(modified))
    assert path.read_bytes() == modified
    race(exe, root, path.unlink)
    assert not path.exists()
    path.write_bytes(original)
    race(exe, root, lambda: run(exe, root, "save", 1))
    assert json.loads(path.read_bytes())["revision"] == 2
    assert list(folder.iterdir()) == [path]
    faults(root, path)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="ArkePreferences-") as tmp:
        raw = Path(tmp)
        if raw.is_symlink() or any(raw.iterdir()):
            raise RuntimeError("Invalid NTFS test directory")
        # Windows runners may expose the short spelling of TEMP.
        check(raw.resolve(strict=True), Path(__file__).with_name("profile_test.exe"))
        check_index_probe(raw.resolve(strict=True), Path(__file__).with_name("profile_test.exe"))
        check_index_store(raw.resolve(strict=True), Path(__file__).with_name("profile_test.exe"))
        check_index_service(raw.resolve(strict=True), Path(__file__).with_name("profile_test.exe"))
    print("Isolated NTFS profile checks passed")

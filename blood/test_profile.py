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
                            stderr=subprocess.PIPE, creationflags=subprocess.CREATE_NO_WINDOW)
    if result.returncode != expected:
        raise AssertionError((mode, result.returncode, expected, result.stderr))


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
    run(exe, root, "cache-doc-pause", 1)
    paused = json.loads(path.read_bytes()[12:])
    assert paused["paused"] and paused["revision"] == 4 and paused["roots"][0]["id"] == 3
    assert paused["roots"][0]["path"] == books.as_posix()
    run(exe, root, "cache-doc-resume", 1)
    race(exe, root, lambda: run(exe, root, "cache-doc-clear", 1), "cache-doc-monitor")
    run(exe, root, "cache-doc-read", 1)
    cleared = json.loads(path.read_bytes()[12:])
    assert not cleared["paused"] and cleared["revision"] == 6 and cleared["retired"] == [1, 3]
    assert cleared["roots"] == [] and books.is_dir()
    assert list(folder.iterdir()) == [path]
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
    race(exe, root, lambda: leaf.write_bytes(b"abcdef"), "index-wait", 1)
    print("NTFS index identity, ancestor access, visibility and live size checks passed")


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
        exe = build_host(work, "arke.profile_test.main")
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
    print("Isolated NTFS profile checks passed")

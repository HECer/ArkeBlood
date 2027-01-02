"""Verify whole-list desktop order with and without native Windows enumeration."""
import ctypes
import os
from pathlib import Path
from statistics import median
import subprocess
import tempfile

from bench_startup import private_desktop


def read(root, column, native):
    flag = "--order" if native else "--sdk-order"
    cmd = [Path(__file__).with_name("startup_bench.exe"), root, flag, column]
    result = subprocess.run(cmd, check=True, timeout=90, capture_output=True,
                            creationflags=subprocess.CREATE_NO_WINDOW)
    timing, *names = result.stdout.decode("utf-8").splitlines()
    return int(timing) / 1e6, names


def check(root):
    count = 4096
    folder = root / "folder.zip"
    folder.mkdir()
    stamp = 1700000000000000000
    size = lambda i: (i * 13) % 97
    names = [f"資料{i}.{'txt' if i % 2 else 'JPG'}" for i in range(count)]
    for i, name in enumerate(names):
        path = root / name
        path.write_bytes(b"x" * size(i))
        tick = stamp + (count - i) * 1000000000
        os.utime(path, ns=(tick, tick))
    hidden = root / "hidden"
    hidden.touch()
    if not ctypes.windll.kernel32.SetFileAttributesW(str(hidden), 2):
        raise ctypes.WinError()
    expected = {
        "name": [folder.name, *names],
        "size": [*(names[i] for i in sorted(range(count), key=lambda i: (size(i), i), reverse=True)), folder.name],
        "modified": [*names, folder.name],
        "extension": [folder.name, *names[::2], *names[1::2]],
    }
    for column, order in expected.items():
        samples = {True: [], False: []}
        for trial in range(7):
            for native in (trial % 2 == 0, trial % 2 != 0):
                elapsed, actual = read(root, column, native)
                if actual != order:
                    raise AssertionError((column, native, len(actual), actual[:5], actual[-5:]))
                if trial:
                    samples[native].append(elapsed)
        print(f"Sort {column} 4097 rows SDK {median(samples[False]):.3f} ms "
              f"desktop {median(samples[True]):.3f} ms", flush=True)

    # A reparse entry must discard any partial fast enumeration.
    link = root / "test-link"
    try:
        link.symlink_to(folder, target_is_directory=True)
    except OSError as error:
        if error.winerror != 1314:
            raise
        print("Sort link case skipped without symlink privilege")
    else:
        try:
            for column in ("size", "modified"):
                assert read(root, column, True)[1] == read(root, column, False)[1]
        finally:
            link.unlink()


if __name__ == "__main__":
    private_desktop()
    with tempfile.TemporaryDirectory(prefix="Arke order ") as temp:
        check(Path(temp).resolve())

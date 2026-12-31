"""Interleaved release comparison on synthetic folders on a private desktop."""
import ctypes as win
from ctypes import wintypes
from pathlib import Path
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

from bench_startup import Counters, HERE, RUST, private_desktop

REFERENCE = RUST.with_name("saved_index.exe")
BLOOD = HERE / "index_bench.exe"


def name(i):
    return f"needle{i // 10000:02}.txt" if i % 10000 == 0 else f"record{i:06}.txt"


def remove_saved(work):
    cache = work / "ArkeBloodIndex-v1"
    if cache.exists():
        if cache.resolve() != cache or cache.is_symlink():
            raise RuntimeError("Unexpected cache path")
        for path in cache.iterdir():
            if path.name not in {"locations.v1", "index-0000000000000001.bin",
                                 "index-0000000000000001.part"} or path.resolve() != path:
                raise RuntimeError("Unexpected cache file")
            path.unlink()
        cache.rmdir()
    (work / "reference.idx").unlink(missing_ok=True)


def measure(program, work, expected):
    counters = Counters()
    counters.size = win.sizeof(counters)
    with tempfile.TemporaryFile() as output:
        with subprocess.Popen([program, work], stdout=output,
                              creationflags=subprocess.CREATE_NO_WINDOW) as child:
            deadline = time.monotonic() + 300
            peak = 0
            while child.poll() is None:
                if time.monotonic() > deadline:
                    child.kill()
                    raise TimeoutError(program)
                if win.windll.psapi.GetProcessMemoryInfo(
                    wintypes.HANDLE(int(child._handle)), win.byref(counters), counters.size
                ):
                    peak = max(peak, counters.peak)
                time.sleep(0.005)
            if child.returncode or not peak:
                raise RuntimeError((program.name, child.returncode, peak))
        output.seek(0)
        times = {}
        hits = {"needle": [], "needle07": []}
        for line in output.read().decode().splitlines():
            key, value = line.split(" ", 1)
            if value.isdecimal():
                times[key] = int(value) / 1e6
            else:
                hits[key].append(value)
    for term, actual in hits.items():
        wanted = sorted(item for item in expected if term in item)
        if sorted(actual) != wanted:
            raise AssertionError((program.name, term, actual[:3], len(actual), len(wanted)))
    cache = work / "ArkeBloodIndex-v1"
    size = ((work / "reference.idx").stat().st_size if program == REFERENCE
            else sum(path.stat().st_size for path in cache.iterdir()))
    times["open+first"] = times["open"] + times["needle"]
    times.update(peak_MiB=peak / 2**20, disk_MiB=size / 2**20)
    remove_saved(work)
    return times


def compare(count, programs):
    work = Path(tempfile.mkdtemp(prefix="ArkeIndexBench-")).resolve()
    root = work / "files"
    root.mkdir()
    created = 0
    folders = []
    expected = []
    try:
        for i in range(count):
            if i % 1000 == 0:
                if shutil.disk_usage(work).free < 2 * 2**30:
                    raise RuntimeError("Insufficient free space")
                folder = root / f"group{i // 1000:04}"
                folder.mkdir()
                folders.append(folder)
            (folder / name(i)).touch(exist_ok=False)
            created += 1
            if i % 10000 == 0:
                expected.append(f"{folder.name}/{name(i)}")
        print(count, "fixture ready", flush=True)
        results = {program: [] for program in programs}
        for trial in range(6):
            shift = trial % len(programs)
            order = programs[shift:] + programs[:shift]
            if len(programs) == 3 and trial >= 3:
                order.reverse()
            for program in order:
                times = measure(program, work, expected)
                results[program].append(times)
                print(trial, program.name, times, flush=True)
        for program, runs in results.items():
            for key in runs[0]:
                values = [run[key] for run in runs]
                print(count, program.name, key, "median", round(statistics.median(values), 3),
                      "max", round(max(values), 3), flush=True)
    finally:
        if work.resolve() != work or root.resolve() != root:
            raise RuntimeError("Fixture path changed")
        remove_saved(work)
        for group, folder in enumerate(folders):
            if folder.resolve() != folder:
                raise RuntimeError("Fixture folder changed")
            for i in range(group * 1000, min(created, (group + 1) * 1000)):
                (folder / name(i)).unlink()
            folder.rmdir()
        root.rmdir()
        work.rmdir()


if __name__ == "__main__":
    private_desktop()
    if not REFERENCE.is_file():
        raise RuntimeError("Run IndexBaseline first")
    if sys.argv[1] == "IndexCompare":
        source = Path(sys.argv[2])
        compare(100000, [REFERENCE, source / "before.exe", source / "current.exe"])
    else:
        compare({"IndexBench": 100000, "IndexMillion": 1000000}[sys.argv[1]], [REFERENCE, BLOOD])

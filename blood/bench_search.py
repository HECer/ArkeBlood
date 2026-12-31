"""Time complete release processes for the same batch of recursive searches."""
from os import environ
from pathlib import Path
from statistics import median
from subprocess import run
from tempfile import TemporaryDirectory
from time import perf_counter

PROGRAM = Path(__file__).with_name("search_bench.exe")
QUERIES = [f"note-{i:03}.txt" for i in range(20)]


def measure(program, root, mode, queries, expected):
    start = perf_counter()
    result = run([program, root, mode, *queries], check=True, capture_output=True)
    elapsed = (perf_counter() - start) * 1000
    actual = [line for line in result.stdout.decode("utf-8").splitlines() if line]
    if actual != expected:
        raise AssertionError(f"{mode} returned {len(actual)} rows, expected {len(expected)} in order")
    return elapsed


def compare(root, queries, expected):
    programs = [PROGRAM]
    if environ.get("ARKE_COMPARE_SEARCH") == "1":
        programs.insert(0, PROGRAM.with_name("parent_before.exe"))
    modes = ["scan", "index", "update"]
    samples = {(p, m): [] for m in modes for p in programs}
    for program, mode in samples:
        measure(program, root, mode, queries, expected)
    for trial in range(6):
        order = modes.copy()
        shift = trial % len(order)
        order = order[shift:] + order[:shift]
        for mode in (order if trial < 3 else reversed(order)):
            for program in (programs if trial % 2 == 0 else reversed(programs)):
                samples[program, mode].append(measure(program, root, mode, queries, expected))
    for (program, mode), times in samples.items():
        print(f"{program.stem} {mode} median {median(times):.2f} ms, samples {[round(t, 2) for t in times]}")


def main():
    with TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        folders = [Path(f"projects-{i:02}") / "資料" for i in range(32)]
        for folder in folders:
            (root / folder).mkdir(parents=True)
            for i in range(128):
                (root / folder / f"note-{i:03}.txt").touch()
        expected = [str(folder / name) for name in QUERIES for folder in folders]
        print("Name queries")
        compare(root, QUERIES, expected)
        print("Folder queries")
        queries = [f"{folder}/note" for folder in folders[:20]]
        expected = [str(folder / f"note-{i:03}.txt") for folder in folders[:20] for i in range(128)]
        compare(root, queries, expected)


if __name__ == "__main__":
    main()

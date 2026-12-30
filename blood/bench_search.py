"""Time complete release processes for the same batch of recursive searches."""
from pathlib import Path
from statistics import median
from subprocess import run
from tempfile import TemporaryDirectory
from time import perf_counter

PROGRAM = Path(__file__).with_name("search_bench.exe")
QUERIES = [f"note-{i:03}.txt" for i in range(20)]


def measure(root, mode, expected):
    start = perf_counter()
    result = run([PROGRAM, root, mode, *QUERIES], check=True, capture_output=True)
    elapsed = (perf_counter() - start) * 1000
    actual = result.stdout.decode("utf-8").splitlines()
    if actual != expected:
        raise AssertionError(f"{mode} returned {len(actual)} rows, expected {len(expected)} in order")
    return elapsed


def main():
    with TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        folders = [Path(f"projects-{i:02}") / "資料" for i in range(32)]
        for folder in folders:
            (root / folder).mkdir(parents=True)
            for i in range(128):
                (root / folder / f"note-{i:03}.txt").touch()
        expected = [str(folder / name) for name in QUERIES for folder in folders]
        samples = {"scan": [], "index": [], "update": []}
        for mode in samples:
            measure(root, mode, expected)
        for trial in range(6):
            order = list(samples)
            shift = trial % len(order)
            order = order[shift:] + order[:shift]
            for mode in (order if trial < 3 else reversed(order)):
                samples[mode].append(measure(root, mode, expected))
        for mode, times in samples.items():
            print(f"{mode} median {median(times):.2f} ms, samples {[round(t, 2) for t in times]}")


if __name__ == "__main__":
    main()

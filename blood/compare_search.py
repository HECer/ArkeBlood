"""Compare exact recursive searches against the frozen Rust desktop backend."""
from pathlib import Path
from itertools import permutations
import os
from statistics import median
import subprocess
import sys
import tempfile
from time import perf_counter_ns

from bench_search import QUERIES


def measure(host, root, mode, cases):
    args = [host, root, mode, *cases]
    start = perf_counter_ns()
    run = subprocess.run(args, capture_output=True, timeout=120,
                         creationflags=subprocess.CREATE_NO_WINDOW)
    elapsed = (perf_counter_ns() - start) / 1e6
    if run.returncode:
        raise RuntimeError((host, mode, run.returncode, run.stderr[-512:]))
    lines = iter(run.stdout.decode("utf-8").splitlines())
    for query, expected in cases.items():
        paths = []
        for line in lines:
            if not line:
                break
            paths.append(line)
        else:
            raise AssertionError(f"Missing terminator for {host} {mode} {query}")
        # Ranking differs. Require identical membership and multiplicity.
        if sorted(paths) != sorted(expected):
            raise AssertionError((host, mode, query, len(paths), len(expected),
                                  paths[:2], expected[:2]))
    if next(lines, None) is not None:
        raise AssertionError("Unexpected trailing output")
    return elapsed


def compare(hosts, root, label, cases, mode):
    samples = {name: [] for name, _ in hosts}
    for _, exe in hosts:
        measure(exe, root, mode, cases)
    for order in permutations(hosts):
        for name, exe in order:
            samples[name].append(measure(exe, root, mode, cases))
    for name, values in samples.items():
        print(label, mode, name, f"median={median(values):.2f}",
              ",".join(f"{n:.2f}" for n in values), flush=True)


def unicode_paths(rust, blood):
    with tempfile.TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        cases = {}
        folders = [Path("projects-00") / leaf
                   for leaf in ("docs", "資料", "école", "😀", "δοκιμή", "папка")]
        names = ("note.txt", "資料.txt", "école.txt")
        for folder in folders:
            (root / folder).mkdir(parents=True)
            for name in names:
                item = folder / name
                (root / item).touch()
                for query in (str(Path(folder.name) / item.stem), str(item)):
                    cases[query] = [str(item)]

        # The historical recursive matcher misses non-ASCII terms spanning
        # a separator. Check that behavior separately from the required hits.
        historical = {q: hits if q.isascii() else [] for q, hits in cases.items()}
        controls = {
            "資料": [str(folders[1]), *(str(f / "資料.txt") for f in folders)],
            "資料\\": [str(folders[1] / name) for name in names],
            "note\u3000ext:txt": [str(f / "note.txt") for f in folders],
            "note\u00a0ext:pdf": [],
        }
        for mode in ("scan", "index"):
            measure(rust, root, mode, historical | controls)
        for mode in ("scan", "index", "update"):
            measure(blood, root, mode, cases | controls)
        print("Unicode search passed: 36 paths and 4 controls per mode", flush=True)


def filter_order(rust, blood):
    with tempfile.TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        docs = Path("projects-00") / "docs"
        folder = docs / "report-old"
        (root / folder).mkdir(parents=True)
        (root / folder / "inside.bin").write_bytes(b"not empty")
        (root / "other").mkdir()
        (root / "other" / "report.txt").touch()
        text = docs / "report.txt"
        (root / text).write_bytes(b"abc")
        (root / docs / "report.pdf").touch()
        cases = {
            r"file: docs\report ext:txt": [str(text)],
            r"docs\report file: ext:txt": [str(text)],
            r"r*.txt docs\report": [str(text)],
            r"docs\report r*.txt": [str(text)],
            r"folder: file: docs\report *.txt": [str(text)],
            r"file: folder: docs\report": [str(folder)],
            r"file: docs\report size:>=3 ext:txt": [str(text)],
            r"folder: docs\report size:empty": [str(folder)],
            r"docs\report size:empty": [str(docs / "report.pdf")],
            r"folder: docs\report size:tiny": [],
            r"size:0 folder: docs\report": [str(folder)],
            r"type:folder size:empty docs\report": [],
            r"file: docs\report size:>=3": [str(text), str(folder / "inside.bin")],
            r"i*.bin docs\report": [str(folder / "inside.bin")],
            r"DOCS\REPORT ext:bin": [str(folder / "inside.bin")],
            r"file: docs\report size:>10": [],
            r"docs\report-old ext:pdf": [],
        }
        for mode in ("scan", "index"):
            measure(rust, root, mode, cases)
        for mode in ("scan", "index", "update"):
            measure(blood, root, mode, cases)
        print("Filter order passed:", len(cases), "shared queries per mode", flush=True)


def compare_dates(rust, before, blood):
    hosts = [("Rust", rust), ("Before", before), ("Blood", blood)]
    with tempfile.TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        years = {year: [] for year in range(2000, 2004)}
        for i in range(32):
            folder = root / "資料" / f"projects-{i:02}"
            folder.mkdir(parents=True)
            for j in range(128):
                path = folder / f"note-{j:03}.txt"
                path.touch()
                # July dates stay in the same year at every local offset.
                stamp = 962409600 + (j % 4) * 365 * 86400
                os.utime(path, (stamp, stamp))
                years[2000 + j % 4].append(str(path.relative_to(root)))
        dates = {f"ext:txt dm:{y}": paths for y, paths in years.items()}
        narrowed = {f"note-{y-2000:03}.txt dm:{y}": paths[::32] for y, paths in years.items()}
        for mode in ("scan", "index"):
            compare(hosts, root, "dates", dates, mode)
            compare(hosts, root, "name+date", narrowed, mode)


def time_accents(rust, before, blood):
    hosts = [("Rust", rust), ("Before", before), ("Blood", blood)]
    with tempfile.TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        folders = [Path(f"projects-{i:02}") for i in range(32)]
        for folder in folders:
            (root / folder).mkdir()
            for i in range(128):
                (root / folder / f"résumé-note-{i:03}.txt").touch()
        names = {q: [str(folder / ("résumé-" + q)) for folder in folders] for q in QUERIES}
        # All three engines support literal searches for an accented name.
        strict = {"résumé-" + q: values for q, values in names.items()}
        for mode in ("scan", "index"):
            compare(hosts, root, "suffix", names, mode)
            compare(hosts, root, "literal", strict, mode)


def compare_accents(blood, rust=None):
    with tempfile.TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        accented = "Mon Résumé.pdf"
        plain = "Mon Resume.pdf"
        path = str(Path("café") / "résumé" / "data.bin")
        for name in (accented, plain, "cafe\u0301s.doc", path):
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            (root / name).touch()
        shared = {"resume ext:pdf": [plain, accented], "résumé ext:pdf": [accented],
                  "mon !résumé": [plain], "cafes ext:doc": ["cafe\u0301s.doc"]}
        controls = {"cafe/résumé ext:bin": [path], "café/resume ext:bin": [path],
                    "ext:bin café/missing": [], "resume !resume": []}
        for mode in ("scan", "index"):
            measure(blood, root, mode, shared | controls)
            if rust:
                measure(rust, root, mode, shared)
        print("Accent scan and reused index passed", len(shared), "shared queries and",
              len(controls), "controls, Rust comparison", bool(rust), flush=True)


def compare_pinyin(blood, rust=None):
    with tempfile.TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        reports = [str(Path("文档") / leaf) for leaf in ("报告.docx", "報告.pdf")]
        bank = "银行流水.xlsx"
        alternate = str(Path("dir") / "行.bin")
        for name in [*reports, "bg.png", bank, alternate]:
            (root / name).parent.mkdir(exist_ok=True)
            (root / name).touch()
        shared = {"bg": [*reports, "bg.png"], "baogao": reports, "yinhang": [bank],
                  "wendang": ["文档"], "报告": reports[:1], "ext:pdf": reports[1:]}
        controls = {"dir/xing hang": [], "dir/hang": [alternate],
                    "baogao !bg": [], "baogao size:empty ext:docx": reports[:1],
                    "bg*.pdf": [], "bg ext:pdf": reports[1:]}
        for mode in ("scan", "index"):
            measure(blood, root, mode, shared | controls)
            if rust:
                measure(rust, root, mode, shared)
        print("Pinyin scan and reused index passed", len(shared), "shared queries and",
              len(controls), "controls, Rust comparison", bool(rust), flush=True)


def main():
    if sys.argv[1] == "--accents":
        time_accents(*sys.argv[2:])
        return
    if sys.argv[1] == "--pinyin":
        compare_pinyin(*sys.argv[2:])
        compare_accents(*sys.argv[2:])
        return
    if sys.argv[1] == "--dates":
        compare_dates(*sys.argv[2:])
        return
    rust, before, blood = sys.argv[1:]
    hosts = [("Rust", rust), ("Before", before), ("Blood", blood)]
    unicode_paths(rust, blood)
    filter_order(rust, blood)
    with tempfile.TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        folders = [Path("資料") / f"projects-{i:02}" for i in range(32)]
        for folder in folders:
            (root / folder).mkdir(parents=True)
            for i in range(128):
                (root / folder / f"note-{i:03}.txt").touch()
        names = {q: [str(f / q) for f in folders] for q in QUERIES}
        paths = {str(Path(f.name) / "note"): [str(f / f"note-{i:03}.txt") for i in range(128)]
                 for f in folders[:20]}
        compare(hosts, root, "single", {QUERIES[0]: names[QUERIES[0]]}, "index")
        for mode in ("index", "scan"):
            compare(hosts, root, "names", names, mode)
            compare(hosts, root, "paths", paths, mode)

    # Keep the original three-component query as a separate compatibility
    # check. Only time workloads where all implementations agree.
    with tempfile.TemporaryDirectory(prefix="Arke search ") as work:
        root = Path(work)
        for label, leaf in (("Unicode", "資料"), ("ASCII", "docs")):
            folder = Path("projects-00") / leaf
            (root / folder).mkdir(parents=True)
            expected = [str(folder / f"note-{i:03}.txt") for i in range(128)]
            for path in expected:
                (root / path).touch()
            for query in (str(folder / "note"), str(Path(leaf) / "note")):
                parts = len(Path(query).parts)
                result = subprocess.run([rust, root, "index", query], check=True, timeout=30,
                                        capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
                lines = result.stdout.decode("utf-8").splitlines()
                if not lines or lines[-1] or (lines != [""] and sorted(lines[:-1]) != expected):
                    raise AssertionError((label, query, lines[:3]))
                for exe in (before, blood):
                    measure(exe, root, "index", {query: expected})
                print(label, parts, "components: Rust", len(lines) - 1,
                      "Before and Blood", len(expected))


if __name__ == "__main__":
    main()

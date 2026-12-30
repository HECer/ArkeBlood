"""Compare the release CLI with the original Rust functions on Windows."""
import random
import re
import sys
from itertools import product
from pathlib import Path
from statistics import median
from subprocess import run
from tempfile import TemporaryDirectory
from time import perf_counter

ROOT = Path(__file__).resolve().parent
BASELINE = Path(sys.argv[1])
PROGRAMS = [BASELINE / "reference.exe", ROOT / "arke.exe"]


def execute(program, data, *args):
    return run([program, *args], input=data, capture_output=True, check=True).stdout


def compare(data):
    expected, actual = [execute(program, data) for program in PROGRAMS]
    if expected != actual:
        raise ValueError((data[:60], expected[:100], actual[:100]))
    return expected


def words(chars, limit):
    for size in range(limit + 1):
        for letters in product(chars, repeat=size):
            yield "".join(letters)


def verify():
    compare(b"")
    names = list(words("aAb.報😀", 4)) + ["İ", "Ä", "Σ", "README", "報告.txt"]
    patterns = list(words("a*?.", 3)) + ["ä", "i", "σ", "*報?", "??.txt"]
    for pattern in patterns:
        compare(("\n".join([pattern, *names]) + "\n").encode())
    print(f"{len(patterns) * len(names)} pattern/name pairs agree")


def verify_sort():
    # Compile the actual standalone Rust comparator without linking the UI.
    source = (BASELINE / "crates/core/src/sort.rs").read_text(encoding="utf-8")
    parts = ["use std::cmp::Ordering;"]
    for name in ("natural_cmp", "char_rank", "trim_zeros"):
        match = re.search(rf"^(?:pub |const )?fn {name}\(.*?^}}", source, re.M | re.S)
        if not match:
            raise ValueError(f"Cannot locate Rust {name}")
        parts.append(match.group())
    parts.append("""
fn main() {
    let mut names: Vec<_> = std::io::stdin().lines().map(Result::unwrap).collect();
    names.sort_by(|a, b| natural_cmp(a, b));
    for name in names { println!("{name}"); }
}
""")
    names = list(words("01a_報2😀", 5)) + ["0" * 100, "9" * 80, "1" + "0" * 80]
    random.Random(42).shuffle(names)
    data = ("\n".join(names) + "\n").encode()
    with TemporaryDirectory() as tmp:
        binary = Path(tmp) / "sort.exe"
        run(["rustc", "--edition", "2024", "-", "-o", binary],
            input="\n".join(parts).encode(), check=True)
        expected = execute(binary, data)
    actual = execute(PROGRAMS[1], b"*\n" + data, "--sort")
    if actual != expected:
        raise ValueError("Natural ordering differs from Rust")
    print(f"{len(names)} sorted names agree")


def benchmark():
    names = "".join(f"report_{i:06}_報告.{ext}\n" for i in range(100000)
                    for ext in ("PNG", "txt", "pdf"))
    for pattern in ("*.png", "report_??????_??.txt", "*port*報*missing"):
        data = (pattern + "\n" + names).encode()
        expected = compare(data)
        samples = {program: [] for program in PROGRAMS}
        for trial in range(10):
            for program in PROGRAMS[::1 if trial % 2 == 0 else -1]:
                start = perf_counter()
                result = execute(program, data)
                samples[program].append((perf_counter() - start) * 1000)
                if result != expected:
                    raise ValueError((program, pattern))
        print(ascii(pattern), {p.stem: round(median(s), 2) for p, s in samples.items()})


if __name__ == "__main__":
    verify()
    verify_sort()
    benchmark()

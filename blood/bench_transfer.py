"""Private desktop only. Compare complete release host lifetimes on fresh NTFS trees."""
import hashlib
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time


def populate(source, case):
    block = bytes(range(256)) * 16
    if case == "large":
        with source.open("xb") as stream:
            for i in range(512):
                stream.write(bytes([i % 251]) + block[1:] + block * 15)
        return
    source.mkdir()
    if case == "nested":
        populate(source / "big.bin", "large")
        return
    (source / "empty").mkdir()
    for i in range(8):
        folder = source / f"Étage-{i}"
        folder.mkdir()
        for j in range(32):
            (folder / f"文件 {j}.bin").write_bytes(bytes([i, j]) + block[2:])
        (folder / "zero").touch()


def snapshot(root):
    def entry(item):
        if item.is_dir():
            return None
        with item.open("rb") as stream:
            return hashlib.file_digest(stream, "sha256").hexdigest()
    return {p.relative_to(root): entry(p) for p in root.rglob("*")}


def trial(host, case):
    mode = "move" if case == "move" else "copy"
    with tempfile.TemporaryDirectory(prefix="ArkeTransfer-") as tmp:
        src, dst = Path(tmp) / "from", Path(tmp) / "into"
        src.mkdir()
        dst.mkdir()
        name = "payload.bin" if case == "large" else "tree"
        populate(src / name, case)
        expected = snapshot(src)
        args = [host, src / name, dst / name, mode]
        begin = time.perf_counter_ns()
        result = subprocess.run(args, input=b"\x01", capture_output=True, timeout=90,
                                creationflags=subprocess.CREATE_NO_WINDOW, check=True)
        elapsed = (time.perf_counter_ns() - begin) / 1e6
        if result.stdout.splitlines() != [b"Ready", b"1"]:
            raise RuntimeError((args, result.stdout, result.stderr))
        if snapshot(dst) != expected or snapshot(src) != ({} if mode == "move" else expected):
            raise RuntimeError(f"Incorrect {case} result from {host}")
        return elapsed


def main():
    rust, before, blood = sys.argv[1:]
    hosts = [("Rust", rust), ("Before", before), ("Blood", blood)]
    for case in ("tree", "large", "nested", "move"):
        for _, host in hosts:
            trial(host, case)
        samples = {label: [] for label, _ in hosts}
        for i in range(9):
            offset = i % len(hosts)
            for label, host in hosts[offset:] + hosts[:offset]:
                samples[label].append(trial(host, case))
        for label, values in samples.items():
            print(case, label, f"median={statistics.median(values):.3f}",
                  ",".join(f"{v:.3f}" for v in values), flush=True)


if __name__ == "__main__":
    main()

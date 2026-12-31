"""Run date predicates over real directory timestamps and a reused name index."""
import os
from pathlib import Path
import subprocess
import tempfile


def main():
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        folder = root / "archive"
        folder.mkdir()
        child = folder / "letter.txt"
        child.write_bytes(b"hello")
        # Mid-year UTC instants avoid date boundaries in every local zone.
        os.utime(child, (962409600, 962409600))
        os.utime(folder, (993945600, 993945600))
        queries = ["dm:2000", "folder: datemodified:2001", "dm:2000 ext:txt size:5",
                   "dm:>2001", "dm:2000..2001", "file: dm:today"]
        leaf = str(child.relative_to(root))
        expected = [[leaf], ["archive"], [leaf], [], ["archive", leaf], []]
        for mode in ("scan", "index"):
            result = subprocess.run([Path(__file__).with_name("search_bench.exe"), root, mode, *queries],
                                    capture_output=True, encoding="utf-8", check=True, timeout=30,
                                    creationflags=subprocess.CREATE_NO_WINDOW)
            output = "".join("".join(name + "\n" for name in rows) + "\n" for rows in expected)
            if result.stdout != output:
                raise AssertionError((mode, result.stdout, output))
        # A fourth matching sibling activates the bounded metadata batch.
        # Sibling folders share names but have different sizes and dates.
        by_year = []
        for year, stamp, size in ((2000, 962409600, 5), (2001, 993945600, 7)):
            parent = root / f"資料-{year}"
            parent.mkdir()
            rows = []
            for i in range(32):
                entry = parent / f"file-{i:02}.bin"
                entry.write_bytes(b"x" * size)
                os.utime(entry, (stamp, stamp))
                rows.append(str(entry.relative_to(root)))
            by_year.append(rows)
        queries = ["ext:bin dm:2000 size:5", "ext:bin dm:2001 size:7", "ext:bin dm:2000 size:7"]
        expected = "".join("\n".join(rows) + "\n\n" for rows in by_year) + "\n"
        for mode in ("scan", "index"):
            result = subprocess.run([Path(__file__).with_name("search_bench.exe"), root, mode, *queries],
                                    capture_output=True, encoding="utf-8", check=True, timeout=30,
                                    creationflags=subprocess.CREATE_NO_WINDOW)
            if result.stdout != expected:
                raise AssertionError((mode, result.stdout, expected))
    print("Modified time filters passed for fresh and cached recursive search")


if __name__ == "__main__":
    main()

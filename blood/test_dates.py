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
    print("Modified time filters passed for fresh and cached recursive search")


if __name__ == "__main__":
    main()

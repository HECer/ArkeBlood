"""Synthetic Windows content queries using the release search engine."""
import ctypes
from pathlib import Path
import subprocess
import sys
import tempfile


def expect(root, query, *names):
    result = subprocess.run(
        [Path(__file__).with_name("search_bench.exe"), root, "scan", query],
        capture_output=True, encoding="utf-8", check=True, timeout=30,
        creationflags=subprocess.CREATE_NO_WINDOW,
    )
    actual = sorted(result.stdout.strip().splitlines())
    if actual != sorted(names) or "private-file-sentinel" in result.stderr:
        raise AssertionError((query, names, actual, result.stderr))


def run():
    with tempfile.TemporaryDirectory() as temp:
        # CI may supply an 8.3 TEMP alias. The reader checks the full path.
        root = Path(temp).resolve() / "école"
        root.mkdir()
        sub = root / "nested"
        sub.mkdir()
        for codec, bom in (("utf-8", b""), ("utf-16-le", b"\xff\xfe"),
                           ("utf-16-be", b"\xfe\xff")):
            width = len("a".encode(codec))
            for offset in range(1, 4):
                prefix = "a" * ((65536 - len(bom)) // width - offset)
                text = prefix + "🌷Due Date" + "x" * 70000
                name = f"{codec}-{offset}.txt"
                path = sub / name
                path.write_bytes(bom + text.encode(codec))
                expect(root, 'content:"🌷due date"', "nested\\" + name)
                expect(root, 'ext:txt content:"a🌷due date"', "nested\\" + name)
                path.write_bytes(path.read_bytes() + b"\xff")
                expect(root, 'content:"🌷due date"')
                path.unlink()

        record = root / "note.log"
        record.write_text("private-file-sentinel\nRésumé\nDue Date", encoding="utf-8")
        (root / "image.svg").write_bytes(b"\xef\xbb\xbfDue Date")
        (root / "image.png").write_bytes(b"Due Date")
        (root / "nul.dat").write_bytes(b"Due Date\0")
        (root / "bad.dat").write_bytes(b"Due Date\xff")
        (root / "lines.dat").write_bytes(b"Due\r\nDate")
        hidden = root / "hidden.log"
        hidden.write_bytes(b"Due Date")
        if not ctypes.windll.kernel32.SetFileAttributesW(str(hidden), 2):
            raise ctypes.WinError()
        phrase = 'CONTENT:"due date"'
        expect(root, phrase, "image.svg", "note.log")
        expect(root, "content:résumé", "note.log")
        expect(root, "content:resume")
        expect(root, "content:re\u0301sume\u0301")
        expect(root, "content:missing " + phrase + " ext:log", "note.log")
        expect(root, phrase + ' content:""')
        expect(root, "folder: " + phrase)
        offline = root / "offline.txt"
        offline.write_bytes(b"Due Date")
        if not ctypes.windll.kernel32.SetFileAttributesW(str(offline), 4096):
            raise ctypes.WinError()
        try:
            expect(root, phrase, "image.svg", "note.log")
        finally:
            if not ctypes.windll.kernel32.SetFileAttributesW(str(offline), 128):
                raise ctypes.WinError()
            offline.unlink()
        with record.open("r+b"):
            expect(root, phrase, "image.svg")
        record.write_bytes(b"replaced")
        expect(root, phrase, "image.svg")
        outside = root.parent / "outside"
        outside.mkdir()
        (outside / "escape.txt").write_bytes(b"private-file-sentinel")
        link = root / "linked"
        try:
            link.symlink_to(outside, target_is_directory=True)
        except OSError as error:
            if error.winerror != 1314:
                raise
            print("Content link case skipped without symlink privilege")
        else:
            try:
                expect(root, "content:private-file-sentinel")
            finally:
                link.unlink()
    print("Streamed content fixtures passed")


def benchmark(reference):
    from compare_search import measure
    from statistics import median
    with tempfile.TemporaryDirectory(prefix="Arke search ") as temp:
        root = Path(temp).resolve()
        expected = []
        for i in range(128):
            folder = root / f"group-{i % 8}"
            folder.mkdir(exist_ok=True)
            path = folder / f"report-{i}.txt"
            tail = "Due Date" if i % 5 == 0 else "no deadline"
            path.write_bytes(b"a" * 65534 + tail.encode())
            if i % 5 == 0:
                expected.append(str(path.relative_to(root)))
        cases = {'content:"due date"': expected, 'ext:txt content:missing': []}
        hosts = [reference, Path(__file__).with_name("search_bench.exe")]
        for host in hosts:
            measure(host, root, "scan", cases)
        samples = {host: [] for host in hosts}
        for i in range(6):
            for host in hosts[::1 if i % 2 == 0 else -1]:
                samples[host].append(measure(host, root, "scan", cases))
        for host, values in samples.items():
            print(Path(host).name, f"content median={median(values):.2f} ms",
                  ",".join(f"{n:.2f}" for n in values))


if __name__ == "__main__":
    if len(sys.argv) == 2:
        benchmark(sys.argv[1])
    else:
        run()

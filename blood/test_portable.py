"""Exercise packaging with synthetic inputs on the private Windows desktop."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import portable as p


class PortableTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.dist = self.root / "dist"
        self.files = {"A": b"a", "Blood/B": b"b"}
        self.files["SHA256SUMS"] = p.sums(self.files)
        self.pair = p.bundle(self.files)

    def publish(self):
        return p.publish(self.dist, "a" * 40, self.pair)

    def test_round_trip(self):
        self.assertEqual(self.pair, p.bundle(dict(reversed(list(self.files.items())))))
        p.verify(self.pair, self.files)
        for key in self.pair:
            with self.assertRaises(ValueError):
                p.verify({**self.pair, key: b"bad"}, self.files)
        for change in ({"A": b"wrong"}, {"extra": b"x"}, {"SHA256SUMS": b"wrong"}):
            with self.assertRaises(ValueError):
                p.verify(p.bundle({**self.files, **change}), self.files)
        with self.assertRaises(ValueError):
            p.verify(p.bundle({"A": b"a"}), self.files)
        invalid = {**self.files, "SHA256SUMS": b"wrong"}
        with self.assertRaises(ValueError):
            p.verify(p.bundle(invalid), invalid)

    def test_windows_machine(self):
        for data in (b"", b"MZ", b"MZ" + bytes(58) + b"\xff" * 4,
                     b"MZ" + bytes(58) + (64).to_bytes(4, "little") +
                     b"PE\0\0\x64\xaa" + bytes(18) + b"\x0b\x02"):
            with self.assertRaises(ValueError):
                p.executable(data)

    def test_pins(self):
        compiler = self.root / "bin/blood.exe"
        compiler.parent.mkdir()
        sources = {name: compiler if name == "blood.exe" else self.root / name for name in p.PINS}
        for path in sources.values():
            path.write_bytes(b"fixture")
        with patch.dict(p.PINS, {name: p.sha(b"fixture").upper() for name in sources}):
            for path in sources.values():
                path.write_bytes(b"changed")
                with self.assertRaises(ValueError):
                    p.pinned(self.root, compiler)
                path.unlink()
                with self.assertRaises(FileNotFoundError):
                    p.pinned(self.root, compiler)
                path.write_bytes(b"fixture")

    def test_link(self):
        target = self.root / "target"
        target.write_bytes(b"fixture")
        link = self.root / "link"
        try:
            link.symlink_to(target)
        except OSError as error:
            if error.winerror == 1314:
                self.skipTest("No symbolic link privilege")
            raise
        with self.assertRaises(ValueError):
            p.read(link)

    def test_race_and_conflict(self):
        with ThreadPoolExecutor(max_workers=4) as pool:
            paths = list(pool.map(lambda _: self.publish(), range(8)))
        self.assertEqual(len(set(paths)), 1)
        path = paths[0]
        self.assertEqual(list(self.dist.iterdir()), [path.parent])
        self.assertEqual(p.read_pair(path.parent), self.pair)
        path.write_bytes(b"preserve")
        with self.assertRaises(ValueError):
            self.publish()
        self.assertEqual(path.read_bytes(), b"preserve")
        path.unlink()
        with self.assertRaises(ValueError):
            self.publish()
        self.assertFalse(path.exists())

    def test_interruption(self):
        write = p.write

        def interrupt(path, data):
            if path.name.endswith(".sha256"):
                raise InterruptedError()
            write(path, data)

        with patch.object(p, "write", interrupt), self.assertRaises(InterruptedError):
            self.publish()
        self.assertEqual(list(self.dist.iterdir()), [])
        self.assertTrue(self.publish().is_file())


if __name__ == "__main__":
    from bench_startup import private_desktop
    private_desktop()
    unittest.main(verbosity=2)

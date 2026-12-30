"""Exercise the release executable against a real temporary directory."""
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory
import unittest

EXE = Path(__file__).with_name("arke.exe")


class ListingTest(unittest.TestCase):
    def test_listing(self):
        with TemporaryDirectory() as root:
            directory = Path(root) / "資料 folder"
            directory.mkdir()
            (directory / "Zebra").mkdir()
            (directory / "Zebra" / "nested.txt").touch()
            for name in ("File10.txt", "file2.TXT", "報告.txt", ".config", "README"):
                (directory / name).touch()

            def listing(*args):
                result = run([EXE, "--list", directory, *args], capture_output=True,
                             encoding="utf-8", check=True)
                return result.stdout.splitlines()

            self.assertEqual(listing(), ["Zebra/", ".config", "file2.TXT", "File10.txt",
                                         "README", "報告.txt"])
            self.assertEqual(listing("*.*"), listing())
            self.assertEqual(listing("***"), listing())
            self.assertEqual(listing("*.txt"), ["file2.TXT", "File10.txt", "報告.txt"])
            self.assertEqual(listing("??.txt"), ["報告.txt"])
            self.assertEqual(listing("*.png"), [])
            missing = run([EXE, "--list", directory / "missing"], capture_output=True)
            self.assertNotEqual(missing.returncode, 0)
            self.assertEqual(missing.stdout, b"")


if __name__ == "__main__":
    unittest.main()

import json
import unittest

from messages import registry, render, unique


class MessageTests(unittest.TestCase):
    def setUp(self):
        self.ids = registry()
        self.row = dict.fromkeys(self.ids.values(), "Back to %{folder}")

    def test_duplicates(self):
        with self.assertRaises(ValueError):
            json.loads('{"nav.back":{}, "nav.back":{}}', object_pairs_hook=unique)
        with self.assertRaises(ValueError):
            json.loads('{"nav.back":{"en":"Back","en":"Up"}}', object_pairs_hook=unique)

    def test_invalid_source(self):
        for invalid in ("", "Missing", "Wrong %{name}", "Bad %{folder", "Injected ${folder}"):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                render({"nav.back_to": {**self.row, "de": invalid}}, self.ids)
        del self.row["ja"]
        with self.assertRaises(ValueError):
            render({"nav.back_to": self.row}, self.ids)


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Check the database used by the AZERTY keyboard, without UIKit."""

import pathlib
import sqlite3
import tempfile
import unittest

from build_lexicon import build

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCES = [(lang, ROOT / "Dictionaries" / f"{name}.tsv")
           for lang, name in (("fr", "fr"), ("en", "en"), ("kab", "kab"), ("kab", "kab-corpus"))]


class BundledLexicon(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        path = pathlib.Path(cls.temp.name) / "lexicon.sqlite"
        build(path, SOURCES)
        cls.db = sqlite3.connect(path)
        cls.size = path.stat().st_size

    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        cls.temp.cleanup()

    def candidates(self, prefix):
        return set(self.db.execute(
            "SELECT w.lang, w.word FROM prefixes p JOIN words w USING (lang, key) WHERE p.prefix=?",
            (prefix,)))

    def test_one_database_three_languages(self):
        for prefix, example in (("bon", ("fr", "bonjour")),
                                ("hel", ("en", "hello")),
                                ("azu", ("kab", "azul")),
                                ("ɛed", ("kab", "ɛeddi"))):
            with self.subTest(prefix=prefix):
                self.assertIn(example, self.candidates(prefix))

    def test_kabyle_corpus_and_bounded_prefix_results(self):
        count, = self.db.execute("SELECT COUNT(*) FROM words WHERE lang='kab'").fetchone()
        self.assertGreaterEqual(count, 15_000)
        highest, = self.db.execute("SELECT MAX(n) FROM (SELECT COUNT(*) AS n FROM prefixes GROUP BY prefix, lang)").fetchone()
        self.assertLessEqual(highest, 8)
        self.assertLess(self.size, 16 * 1024 * 1024)
        self.assertEqual(self.db.execute("PRAGMA integrity_check").fetchone(), ("ok",))


if __name__ == "__main__":
    unittest.main()

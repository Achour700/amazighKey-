#!/usr/bin/env python3
"""Build a read-only AmazighKey lexicon from UTF-8 TSV or JSON files."""

import argparse
import csv
import json
import sqlite3
import tempfile
import unicodedata
from pathlib import Path

LANGUAGES = ("fr", "en", "kab")
MAX_PREFIX = 12
MAX_WORD = 48


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        if path.suffix.lower() == ".json":
            entries = json.load(stream)
            if not isinstance(entries, list):
                raise ValueError(f"{path}: expected a JSON array")
            for item in entries:
                if isinstance(item, str):
                    yield item, 1
                else:
                    yield item["word"], item.get("frequency", 1)
        elif path.suffix.lower() == ".tsv":
            for row in csv.reader(stream, delimiter="\t"):
                if not row or row[0].startswith("#") or row == ["word", "frequency"]:
                    continue
                if len(row) > 2:
                    raise ValueError(f"{path}: expected word and optional frequency")
                yield row[0], row[1] if len(row) == 2 and row[1] else 1
        else:
            raise ValueError(f"{path}: expected .tsv or .json")


def canonical(word):
    return unicodedata.normalize("NFC", word.strip().replace("’", "'"))


def key(word):
    return unicodedata.normalize("NFC", word.lower())


def valid_word(word):
    return (0 < len(word) <= MAX_WORD and word[0].isalpha() and word[-1].isalpha()
            and all(c.isalpha() or unicodedata.category(c).startswith("M") or c == "'"
                    for c in word))


def signatures(value):
    return {value, *(value[:i] + value[i + 1:] for i in range(len(value)))}


def build(output, sources):
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        result = Path(tmp) / "lexicon.sqlite"
        db = sqlite3.connect(result)
        try:
            db.executescript("""
                PRAGMA page_size = 4096;
                PRAGMA user_version = 1;
                CREATE TABLE words(
                    key TEXT NOT NULL, lang TEXT NOT NULL, word TEXT NOT NULL,
                    frequency INTEGER NOT NULL, PRIMARY KEY(key, lang)
                ) WITHOUT ROWID;
                CREATE TABLE prefixes(
                    prefix TEXT NOT NULL, lang TEXT NOT NULL, rank INTEGER NOT NULL,
                    key TEXT NOT NULL, PRIMARY KEY(prefix, lang, rank)
                ) WITHOUT ROWID;
                CREATE TABLE edits(
                    signature TEXT NOT NULL, lang TEXT NOT NULL, key TEXT NOT NULL,
                    frequency INTEGER NOT NULL,
                    PRIMARY KEY(signature, lang, frequency DESC, key)
                ) WITHOUT ROWID;
            """)
            for lang, path in sources:
                for raw, freq in rows(path):
                    word = canonical(raw)
                    if not valid_word(word):
                        continue
                    freq = max(1, min(int(freq), 1_000_000))
                    db.execute("""
                        INSERT INTO words VALUES (?, ?, ?, ?)
                        ON CONFLICT(key, lang) DO UPDATE SET
                            word = excluded.word, frequency = excluded.frequency
                        WHERE excluded.frequency > words.frequency
                    """, (key(word), lang, word, freq))
            if not db.execute("SELECT 1 FROM words LIMIT 1").fetchone():
                raise ValueError("No valid dictionary words")
            # Global frequency order makes each per-language prefix rank deterministic.
            counts = {}
            for value, lang, freq in db.execute(
                    "SELECT key, lang, frequency FROM words ORDER BY frequency DESC, key, lang"):
                for length in range(1, min(len(value), MAX_PREFIX) + 1):
                    prefix = value[:length]
                    pair = (prefix, lang)
                    rank = counts.get(pair, 0)
                    if rank < 8:
                        db.execute("INSERT INTO prefixes VALUES (?, ?, ?, ?)", (*pair, rank, value))
                        counts[pair] = rank + 1
                if 2 <= len(value) <= 24:
                    db.executemany("INSERT INTO edits VALUES (?, ?, ?, ?)",
                                   ((sig, lang, value, freq) for sig in sorted(signatures(value))))
            db.commit()
            db.execute("VACUUM")
        finally:
            db.close()
        result.replace(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--source", action="append", required=True, metavar="LANG=FILE")
    args = parser.parse_args()
    sources = []
    for source in args.source:
        lang, sep, path = source.partition("=")
        if not sep or lang not in LANGUAGES or not path:
            parser.error("--source requires fr=FILE, en=FILE or kab=FILE")
        sources.append((lang, Path(path)))
    try:
        build(args.output, sources)
    except (OSError, sqlite3.Error, ValueError, TypeError, KeyError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()

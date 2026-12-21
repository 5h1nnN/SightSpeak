"""Import versioned CET vocabulary and retrieve traceable matching entries."""
from dataclasses import dataclass
import argparse
import json
from pathlib import Path
import re
import sqlite3

from app.schemas import Level

ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = ROOT / "vocab" / "source"
DATABASE = ROOT / "vocab" / "cet.sqlite3"
SOURCE = "grhliu/wordtyper-vocabularies@b5790cafcad1795873410e984c834ef1ddac20ac"
VERSION = "ecdict-wordtyper-2.0.0-b5790ca"
# Manually reviewed contextual aliases and inflections for M1 sample terms.
FORMS = {
    "pedestrian": ["pedestrians"], "path": ["paths"], "meadow": ["meadows"],
    "landscape": ["landscapes"], "pavement": ["pavements"], "slope": ["slopes"],
}
ALIASES = {
    "pedestrian": ["person walking", "people walking", "walker"],
    "path": ["walkway", "footpath"], "pavement": ["sidewalk"],
    "meadow": ["grassy field", "grassland"], "landscape": ["outdoor scenery"],
}


def normalize(value: str) -> str:
    return " ".join(value.casefold().strip().split())


@dataclass(frozen=True)
class WordEntry:
    id: str
    lemma: str
    partOfSpeech: str
    meaningZh: str
    levels: tuple[str, ...]
    forms: tuple[str, ...]
    aliases: tuple[str, ...]
    source: str = SOURCE
    version: str = VERSION


def load_entries(directory: Path = SOURCE_DIR) -> list[WordEntry]:
    words: dict[str, dict] = {}
    for level in (Level.CET4, Level.CET6):
        data = json.loads((directory / f"{level.value.lower()}.json").read_text(encoding="utf-8"))
        if data["version"] != "2.0.0":
            raise ValueError("Unexpected word-list version")
        for item in data["words"]:
            lemma = normalize(item["word"])
            entry = words.setdefault(lemma, {"levels": [], "translations": []})
            entry["levels"].append(level.value)
            for translation in item["translations"]:
                if translation not in entry["translations"]:
                    entry["translations"].append(translation)
    result = []
    for lemma, entry in sorted(words.items()):
        meanings = entry["translations"]
        # Preserve the source's word-class prefixes and all dictionary senses.
        pos = sorted({match.group().rstrip(".") for line in meanings if (match := re.match(r"[a-z]+\.", line))})
        result.append(WordEntry(
            id="cet:" + lemma, lemma=lemma, partOfSpeech="/".join(pos),
            meaningZh="\n".join(meanings), levels=tuple(dict.fromkeys(entry["levels"])),
            forms=tuple(FORMS.get(lemma, [])), aliases=tuple(ALIASES.get(lemma, [])),
        ))
    return result


def build_database(path: Path = DATABASE) -> int:
    entries = load_entries()
    path.parent.mkdir(parents=True, exist_ok=True)
    # Rebuild in a separate file, so failed imports leave the previous database usable.
    temporary = path.with_suffix(".building")
    temporary.unlink(missing_ok=True)
    try:
        with sqlite3.connect(temporary) as db:
            db.executescript("""
                CREATE TABLE words (id TEXT PRIMARY KEY, lemma TEXT NOT NULL, pos TEXT NOT NULL, meaning TEXT NOT NULL,
                                    levels TEXT NOT NULL, forms TEXT NOT NULL, aliases TEXT NOT NULL,
                                    source TEXT NOT NULL, version TEXT NOT NULL);
                CREATE TABLE terms (word_id TEXT NOT NULL REFERENCES words(id), term TEXT NOT NULL, rank INTEGER NOT NULL,
                                    PRIMARY KEY (word_id, term));
                CREATE INDEX terms_by_term ON terms(term);
                CREATE TABLE metadata (version TEXT NOT NULL);
            """)
            db.execute("INSERT INTO metadata VALUES (?)", (VERSION,))
            for word in entries:
                db.execute("INSERT INTO words VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", (
                    word.id, word.lemma, word.partOfSpeech, word.meaningZh,
                    json.dumps(word.levels), json.dumps(word.forms), json.dumps(word.aliases), word.source, word.version,
                ))
                terms = [(word.lemma, 0), *[(form, 1) for form in word.forms], *[(alias, 2) for alias in word.aliases]]
                db.executemany("INSERT OR IGNORE INTO terms VALUES (?, ?, ?)", ((word.id, normalize(term), rank) for term, rank in terms))
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)
    return len(entries)


def search_vocabulary(query_terms: list[str], level: Level, limit: int = 30, path: Path = DATABASE) -> list[WordEntry]:
    terms = sorted({normalize(term) for term in query_terms if normalize(term)})
    if not terms or limit <= 0:
        return []
    if not path.is_file():
        raise FileNotFoundError("Vocabulary database is unavailable; run the import command")
    with sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro", uri=True) as db:
        db.row_factory = sqlite3.Row
        placeholders = ",".join("?" for _ in terms)
        rows = db.execute(f"""
            SELECT w.*, MIN(t.rank) AS match_rank FROM words AS w JOIN terms AS t ON w.id=t.word_id
            WHERE t.term IN ({placeholders}) AND (? = 'CET6' OR EXISTS (
                SELECT 1 FROM json_each(w.levels) WHERE value = 'CET4'
            )) GROUP BY w.id ORDER BY match_rank,
            CASE WHEN ? = 'CET6' AND NOT EXISTS (SELECT 1 FROM json_each(w.levels) WHERE value = 'CET4') THEN 0 ELSE 1 END,
            w.lemma LIMIT ?
        """, (*terms, level.value, level.value, min(limit, 30)))
        return [WordEntry(row["id"], row["lemma"], row["pos"], row["meaning"], tuple(json.loads(row["levels"])),
                          tuple(json.loads(row["forms"])), tuple(json.loads(row["aliases"])), row["source"], row["version"]) for row in rows]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Import the pinned CET word lists into SQLite")
    parser.add_argument("--output", type=Path, default=DATABASE)
    args = parser.parse_args()
    count = build_database(args.output)
    print(f"Imported {count} unique words ({VERSION}) into {args.output}")

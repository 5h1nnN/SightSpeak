"""Import versioned CET vocabulary and retrieve traceable matching entries."""
from contextlib import closing, contextmanager
from dataclasses import dataclass
import argparse
import json
from pathlib import Path
import re
import sqlite3
import unicodedata

from app.inflections import inflect
from app.schemas import Level

ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = ROOT / "vocab" / "source"
DATABASE = ROOT / "vocab" / "cet.sqlite3"
SOURCE = "grhliu/wordtyper-vocabularies@b5790cafcad1795873410e984c834ef1ddac20ac"
VERSION = "ecdict-wordtyper-2.0.0-b5790ca"
INDEX_VERSION = 2
# Reviewed aliases describe searchable scene associations, not accepted inflections.
ALIASES = {
    "pedestrian": ["person walking", "people walking", "walker"],
    "path": ["walkway", "footpath", "walking path"], "pavement": ["sidewalk", "paved path"],
    "meadow": ["grassy field", "grassland", "grass field"], "landscape": ["outdoor scenery", "natural scenery"],
    "slope": ["sloping ground", "hillside"], "distance": ["far away", "distant view"],
    "volume": ["book", "books", "book volume"], "stack": ["pile of books", "book stack", "pile"],
    "lamp": ["desk light", "desk lamp"], "document": ["paper documents", "papers", "printed pages"],
    "device": ["electronic device", "laptop", "computer"], "screen": ["computer screen", "display screen"],
    "stationery": ["writing supplies", "pens and pencils"], "shelf": ["bookshelf", "bookcase"],
    "grain": ["rice grain", "rice", "cereal grain"], "portion": ["serving", "serving of food"],
    "mixture": ["mixed food", "mix of vegetables"], "ingredient": ["food ingredient", "food components"],
    "utensil": ["cutlery", "cooking utensil"], "bowl": ["rice bowl"], "tray": ["meal tray", "serving tray"],
    "sauce": ["gravy", "dressing"], "slice": ["sliced food", "piece of food"],
}
TAGS = {
    "path": ["walking", "park"], "pedestrian": ["walking"], "meadow": ["grass", "park"],
    "landscape": ["scenery", "outdoors"], "slope": ["hill"], "horizon": ["scenery"],
    "stack": ["books", "study"], "volume": ["books", "reading"], "lamp": ["desk", "lighting"],
    "keyboard": ["computer", "desk"], "screen": ["computer", "laptop"], "document": ["study", "papers"],
    "grain": ["rice", "food"], "ingredient": ["food", "cooking"], "portion": ["meal", "food"],
    "mixture": ["mixed vegetables", "food"], "utensil": ["tableware", "food"], "bowl": ["meal", "tableware"],
}
STOP_WORDS = set("the and with from over into this that there some has have are was were near next behind above below around along of in on to a an is at for photo image scene picture visible".split())


class VocabularyUnavailable(Exception):
    pass


class VocabularyVersionMismatch(Exception):
    pass


def normalize(value: str) -> str:
    return " ".join(unicodedata.normalize("NFKC", value).casefold().strip().split())


def sense_pos(sense: str) -> str:
    match = re.match(r"([a-z]+)\.", sense)
    return match.group(1) if match else ""


@dataclass(frozen=True)
class WordEntry:
    id: str
    lemma: str
    partOfSpeech: str
    meaningZh: str
    levels: tuple[str, ...]
    forms: tuple[str, ...]
    aliases: tuple[str, ...]
    tags: tuple[str, ...] = ()
    source: str = SOURCE
    version: str = VERSION

    @property
    def senses(self) -> list[str]:
        return self.meaningZh.splitlines()

    @property
    def accepted_forms(self) -> tuple[str, ...]:
        return (self.lemma, *self.forms)


def load_entries(directory: Path = SOURCE_DIR) -> list[WordEntry]:
    words: dict[str, dict] = {}
    for level in (Level.CET4, Level.CET6):
        data = json.loads((directory / f"{level.value.lower()}.json").read_text(encoding="utf-8"))
        if data["version"] != "2.0.0":
            raise ValueError("Unexpected word-list version")
        for item in data["words"]:
            lemma = normalize(item["word"])
            if not lemma:
                continue
            entry = words.setdefault(lemma, {"levels": [], "translations": []})
            entry["levels"].append(level.value)
            for translation in item["translations"]:
                translation = translation.strip()
                if translation and translation not in entry["translations"]:
                    entry["translations"].append(translation)
    result = []
    for lemma, entry in sorted(words.items()):
        meanings = entry["translations"]
        pos = "/".join(sorted({sense_pos(line) for line in meanings if sense_pos(line)}))
        result.append(WordEntry(
            id="cet:" + lemma, lemma=lemma, partOfSpeech=pos,
            meaningZh="\n".join(meanings), levels=tuple(dict.fromkeys(entry["levels"])),
            forms=inflect(lemma, pos), aliases=tuple(ALIASES.get(lemma, [])), tags=tuple(TAGS.get(lemma, [])),
        ))
    return result


def build_database(path: Path = DATABASE) -> int:
    entries = load_entries()
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".building")
    temporary.unlink(missing_ok=True)
    try:
        with closing(sqlite3.connect(temporary)) as db, db:
            db.executescript("""
                CREATE TABLE words (id TEXT PRIMARY KEY, lemma TEXT NOT NULL, pos TEXT NOT NULL, meaning TEXT NOT NULL,
                                    levels TEXT NOT NULL, forms TEXT NOT NULL, aliases TEXT NOT NULL, tags TEXT NOT NULL,
                                    source TEXT NOT NULL, version TEXT NOT NULL);
                CREATE TABLE terms (word_id TEXT NOT NULL REFERENCES words(id), term TEXT NOT NULL, rank INTEGER NOT NULL,
                                    PRIMARY KEY (word_id, term));
                CREATE INDEX terms_by_term ON terms(term);
                CREATE TABLE word_levels (word_id TEXT NOT NULL REFERENCES words(id), level TEXT NOT NULL,
                                          PRIMARY KEY (level, word_id));
                CREATE VIRTUAL TABLE word_search USING fts5(word_id UNINDEXED, lemma, forms, aliases, tags, meaning);
                CREATE TABLE metadata (version TEXT NOT NULL, index_version INTEGER NOT NULL);
            """)
            db.execute("INSERT INTO metadata VALUES (?, ?)", (VERSION, INDEX_VERSION))
            for word in entries:
                db.execute("INSERT INTO words VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", (
                    word.id, word.lemma, word.partOfSpeech, word.meaningZh, json.dumps(word.levels),
                    json.dumps(word.forms), json.dumps(word.aliases), json.dumps(word.tags), word.source, word.version,
                ))
                db.executemany("INSERT INTO word_levels VALUES (?, ?)", ((word.id, level) for level in word.levels))
                terms = [(word.lemma, 0), *[(form, 1) for form in word.forms], *[(alias, 2) for alias in word.aliases], *[(tag, 3) for tag in word.tags]]
                db.executemany("INSERT OR IGNORE INTO terms VALUES (?, ?, ?)", ((word.id, normalize(term), rank) for term, rank in terms))
                db.execute("INSERT INTO word_search VALUES (?, ?, ?, ?, ?, ?)", (
                    word.id, word.lemma, " ".join(word.forms), " ".join(word.aliases), " ".join(word.tags), word.meaningZh,
                ))
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)
    return len(entries)


@contextmanager
def open_index(path: Path = DATABASE, version: str = VERSION):
    if not path.is_file():
        raise VocabularyUnavailable("Vocabulary index is missing; run the import command")
    try:
        with closing(sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro", uri=True)) as db:
            db.row_factory = sqlite3.Row
            meta = db.execute("SELECT version, index_version FROM metadata").fetchone()
            if meta is None or meta["index_version"] != INDEX_VERSION:
                raise VocabularyUnavailable("Vocabulary index must be rebuilt")
            if meta["version"] != VERSION:
                raise VocabularyUnavailable("Vocabulary index source version must be rebuilt")
            if version != meta["version"]:
                raise VocabularyVersionMismatch("Task vocabulary version differs from the current source")
            yield db
    except (sqlite3.Error, OSError) as exc:
        raise VocabularyUnavailable("Vocabulary index is unreadable; rebuild it") from exc


def from_row(row: sqlite3.Row) -> WordEntry:
    try:
        return WordEntry(row["id"], row["lemma"], row["pos"], row["meaning"], tuple(json.loads(row["levels"])),
                         tuple(json.loads(row["forms"])), tuple(json.loads(row["aliases"])), tuple(json.loads(row["tags"])),
                         row["source"], row["version"])
    except (ValueError, TypeError, IndexError) as exc:
        raise VocabularyUnavailable("Vocabulary entry is unreadable; rebuild the index") from exc


def search_vocabulary(query_terms: list[str], level: Level, limit: int = 30, path: Path = DATABASE) -> list[WordEntry]:
    terms = sorted({normalize(term) for term in query_terms if normalize(term)})[:64]
    limit = min(max(limit, 0), 30)
    with open_index(path) as db:
        if not terms or not limit:
            return []
        placeholders = ",".join("?" for _ in terms)
        rows = db.execute(f"""
            SELECT w.*, MIN(t.rank) AS match_rank FROM words AS w JOIN terms AS t ON w.id=t.word_id
            WHERE t.term IN ({placeholders}) AND (? = 'CET6' OR EXISTS (
                SELECT 1 FROM word_levels WHERE word_id=w.id AND level='CET4'
            )) GROUP BY w.id ORDER BY match_rank,
            CASE WHEN ? = 'CET6' AND NOT EXISTS (SELECT 1 FROM word_levels WHERE word_id=w.id AND level='CET4') THEN 0 ELSE 1 END,
            w.lemma LIMIT ?
        """, (*terms, level.value, level.value, limit))
        result = {row["id"]: from_row(row) for row in rows}
        if len(result) >= limit:
            return list(result.values())
        # Full-text fallback handles scene phrases and token-level tag/meaning matches;
        # exact lemma/inflection/alias hits stay ahead of broader candidates.
        tokens = sorted({token for term in terms for token in re.findall(r"[a-z]{3,}|[\u4e00-\u9fff]+", term) if token not in STOP_WORDS})[:80]
        if tokens:
            query = " OR ".join(f'"{token}"' for token in tokens)
            rows = db.execute("""
                SELECT w.*, bm25(word_search, 0, 8, 6, 4, 2, 1) AS relevance FROM word_search
                JOIN words AS w ON word_search.word_id=w.id
                WHERE word_search MATCH ? AND (? = 'CET6' OR EXISTS (
                    SELECT 1 FROM word_levels WHERE word_id=w.id AND level='CET4'
                )) ORDER BY relevance,
                CASE WHEN ? = 'CET6' AND NOT EXISTS (SELECT 1 FROM word_levels WHERE word_id=w.id AND level='CET4') THEN 0 ELSE 1 END,
                w.lemma LIMIT 60
            """, (query, level.value, level.value))
            for row in rows:
                if row["id"] not in result:
                    result[row["id"]] = from_row(row)
                    if len(result) >= limit:
                        break
    return list(result.values())


def lookup_words(ids: list[str], level: Level, version: str, path: Path = DATABASE) -> dict[str, WordEntry]:
    with open_index(path, version) as db:
        if not ids:
            return {}
        placeholders = ",".join("?" for _ in ids)
        rows = db.execute(f"""SELECT * FROM words AS w WHERE w.id IN ({placeholders}) AND (? = 'CET6' OR EXISTS (
            SELECT 1 FROM word_levels WHERE word_id=w.id AND level='CET4'
        ))""", (*ids, level.value))
        return {row["id"]: from_row(row) for row in rows}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Import the pinned CET word lists into SQLite")
    parser.add_argument("--output", type=Path, default=DATABASE)
    args = parser.parse_args()
    count = build_database(args.output)
    print(f"Imported {count} unique words ({VERSION}, index v{INDEX_VERSION}) into {args.output}")

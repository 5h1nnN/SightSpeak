from pathlib import Path


def prompt(name: str) -> str:
    return (Path(__file__).resolve().parent / (name + ".txt")).read_text(encoding="utf-8").strip()

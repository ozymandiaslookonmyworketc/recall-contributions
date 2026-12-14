"""The "What's new" notes in whats-new/: shown to every user once after an update, so each one
must parse, stay short and plain, and name no one (the repo is public). See whats-new/README.md."""
import datetime
import pathlib
import re

import pytest

DIR = pathlib.Path(__file__).resolve().parent.parent / "whats-new"
NOTES = sorted(p for p in DIR.glob("*.md") if p.name != "README.md")
NAME = re.compile(r"^(\d{4}-\d{2}-\d{2})-[a-z0-9][a-z0-9-]*\.md$")


def test_there_are_notes():
    assert NOTES


@pytest.mark.parametrize("path", NOTES, ids=lambda p: p.name)
def test_note(path):
    m = NAME.match(path.name)
    assert m, "name it YYYY-MM-DD-short-name.md (lowercase, dashes)"
    datetime.date.fromisoformat(m.group(1))
    lines = [line.strip() for line in path.read_text(encoding="utf-8").strip().splitlines()]
    assert lines and lines[0].startswith("# "), "first line: '# ' and a title"
    title = lines[0][2:].strip()
    body = " ".join(line for line in lines[1:] if line)
    assert 0 < len(title) <= 80
    assert len(body) <= 400, "one or two sentences"
    assert not any(line.startswith("#") for line in lines[1:]), "one title per note"
    # Only **bold** and `code`: links, images and HTML don't show in the app.
    assert not re.search(r"\]\(|<[a-zA-Z/]|!\[", body + title)
    assert path.stat().st_size <= 4096

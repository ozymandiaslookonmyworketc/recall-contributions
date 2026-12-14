#!/usr/bin/env python3
"""The owner's LinkedIn connections (their own Connections.csv data export), matched to one call.

No session reads the export: it holds every connection's email. When the analysis session reads
`linkedin-matches.json` (session_wait.py, its Read hook, writes it first), the rows whose full name
or email matches someone the app knows was on the call (meta.json's invitees and Contacts card:
people.py, never call.json, which the filing session writes) are written there, without email
addresses. The session reads only that.
"""
import csv
import io
import os
import sys
import unicodedata

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import util  # noqa: E402

KEEP = ("First Name", "Last Name", "URL", "Company", "Position", "Connected On")
MAX_ROWS = 20


def norm(s):
    s = unicodedata.normalize("NFKD", s or "")
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    return " ".join(s.casefold().split())


def rows(path):
    """The export's rows (dicts). LinkedIn puts a few lines of notes before the header."""
    with open(path, encoding="utf-8-sig", errors="replace") as f:
        text = f.read()
    lines = text.splitlines(keepends=True)
    start = next((i for i, l in enumerate(lines) if l.lstrip('"').startswith("First Name")), None)
    if start is None:
        return []
    return list(csv.DictReader(io.StringIO("".join(lines[start:]))))


def matches(path, attendees):
    """Rows for these attendees ([{name, email}]): the same full name, or the same email."""
    att = [a for a in attendees if isinstance(a, dict)]
    names = {norm(a["name"]) for a in att if isinstance(a.get("name"), str) and norm(a["name"]).count(" ") >= 1}
    emails = {norm(a["email"]) for a in att if isinstance(a.get("email"), str) and "@" in a["email"]}
    out = []
    for r in rows(path):
        full = norm(f"{r.get('First Name', '')} {r.get('Last Name', '')}")
        if full in names or norm(r.get("Email Address")) in emails:
            out.append({k: (r.get(k) or "").strip() for k in KEEP})
            if len(out) >= MAX_ROWS:
                break
    return out


def on_call(d):
    """[{name, email}] of the people the app knows were on the call (people.py)."""
    import people
    m = people.meta(d)
    out = [{"name": a.get("name"), "email": a.get("email")} for a in people.invitees(d, m, older=False)]
    card = people.card(m)
    if card:
        out.append({"name": card.get("name")})
        out += [{"email": e} for e in people.rows_of(card.get("emails"))]
    return out


def write_for_call(d, path):
    """Writes linkedin-matches.json in call folder d for the people on the call. Never raises."""
    try:
        found = matches(path, on_call(d))
        util.atomic_write_json(os.path.join(d, "linkedin-matches.json"),
                               {"source": "the owner's LinkedIn connections export", "matches": found},
                               ensure_ascii=False, indent=1)
    except Exception:
        pass

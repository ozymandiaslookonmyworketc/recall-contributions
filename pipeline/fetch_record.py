#!/usr/bin/env python3
"""PostToolUse hook for the setup check's database-fetch session (doctor.py): writes down what
Notion itself returned for each fetch, so the check takes a database's data source id and its
columns from Notion's answer, not from the model's summary of it.

Appends one JSON line per notion-fetch to CALLREC_FETCH_RECORD:
  {"ids": [ids in the fetch request], "sources": [first data source id at the top], "people": bool}
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import notion_ids  # noqa: E402
from notion_guard import text_of  # noqa: E402

PEOPLE = re.compile(r"""["'](?:Participants|People|Guests)["']\s*:|name=["'](?:Participants|People|Guests)["']""", re.I)


def record(ev, path):
    if ev.get("hook_event_name") != "PostToolUse" or not str(ev.get("tool_name", "")).replace("_", "-").endswith("notion-fetch"):
        return
    text = text_of(ev.get("tool_response", ""))
    m = notion_ids.DATA_SOURCE.search(text[:2000])
    row = {"ids": sorted(notion_ids.ids(str((ev.get("tool_input") or {}).get("id", "")))),
           "sources": [notion_ids.norm(m.group(1))] if m else [],
           "people": bool(PEOPLE.search(text))}
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    with os.fdopen(fd, "a") as f:
        f.write(json.dumps(row) + "\n")


def read(path):
    rows = []
    try:
        with open(path) as f:
            for line in f:
                try:
                    r = json.loads(line)
                except ValueError:
                    continue
                if isinstance(r, dict):
                    rows.append(r)
    except OSError:
        pass
    return rows


if __name__ == "__main__":
    try:
        path = os.environ.get("CALLREC_FETCH_RECORD", "")
        if path:
            record(json.load(sys.stdin), path)
    except Exception as e:
        print(f"fetch record failed: {e}", file=sys.stderr)
        sys.exit(1)

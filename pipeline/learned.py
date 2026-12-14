#!/usr/bin/env python3
"""What Call Recorder has learned on this Mac, in one place, for Settings → AI and updates →
What it has learned, with a way to forget each part. It is all kept on this Mac; one thing also
leaves it: the owner's own voice print, once confirmed, goes on the pages this Mac files in the
team database, so teammates' Macs know the owner's voice (speakers.my_lines; `shareVoicePrint:
false` keeps it here). `show` says whether that is so now ("ownerVoiceShared").

  learned.py show                 one JSON line: what is kept (counts and names, never prints)
  learned.py forget-voice NAME    forget one person's voice, a candidate's too (speakers.py forget: never
                                  learned from calls again)
  learned.py forget-owner-voice   delete your own automatic voice print and its candidates from this Mac
                                  (speakers.py forget-owner: no copy kept, not learned from calls again)
  learned.py forget-type-hints    forget which call types you picked for which people (type-hints.json)

Your email style is shown and forgotten with email_style.py (show, reset).
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cfg  # noqa: E402
import util  # noqa: E402

MAX_NAMES = 200      # learned-voices.json keeps at most 20, peer-voices.json 30: all of them fit
MAX_NAME = 200


def _voices():
    """(owner, people): what is kept about the owner's own voice, and the other voices this Mac
    keeps a print of, each by name with where it came from: "calls" (learned from your calls on
    this Mac), "teammate" (a teammate's own print, from your team's filed pages; also when the
    name was learned from calls too, as the teammate's comes back while they share it) or "heard"
    (named on one call so far: a candidate, kept until a second day agrees or 180 days pass).

    owner: {"print": "auto" | "enrolled" | "", "heard": days of candidates for an automatic print,
    "shared": whether the print goes on the pages this Mac files in the team database}."""
    import notion_ids
    import speakers
    c = cfg.load()
    me = speakers._mine(speakers._voices(), c.get("ownerName") or "")
    mine = speakers._learned()
    cands = mine.get("owner") if isinstance(mine.get("owner"), list) else []
    try:
        shared = bool(me) and bool(speakers.my_lines(c)) and any(notion_ids.shared_target(c))
    except Exception:
        shared = bool(me)   # can't tell: never say it stays here when it may not
    owner = {"print": "" if not me else ("auto" if me.get("auto") else "enrolled"),
             "heard": len([x for x in cands if isinstance(x, dict)]), "shared": shared}
    heard = mine.get("candidates") if isinstance(mine.get("candidates"), dict) else {}
    heard = {k: v[-1] for k, v in heard.items() if isinstance(v, list) and v and isinstance(v[-1], dict)}
    people, seen = [], set()
    for src, store in (("teammate", speakers._peer_store()), ("calls", mine.get("people") or {}), ("heard", heard)):
        if not isinstance(store, dict):
            continue
        for v in store.values():
            name = v.get("name") if isinstance(v, dict) else None
            if not isinstance(name, str) or not name.strip() or len(name.strip()) > MAX_NAME:
                continue
            key = speakers.norm_name(name)
            if key in seen:
                continue
            seen.add(key)
            people.append({"name": name.strip(), "from": src})   # whole: Forget passes it back
    people.sort(key=lambda p: p["name"].casefold())
    return owner, people[:MAX_NAMES]


def _type_hints():
    """How many people and companies (email domains) have a call type remembered, and over how
    many calls (type_hints.py)."""
    import type_hints
    h = util.read_json(type_hints.path(), {})
    if not isinstance(h, dict):
        return {"people": 0, "companies": 0, "calls": 0}
    calls = set()
    for e in h.values():
        if isinstance(e, dict):
            for v in e.values():
                if isinstance(v, dict) and isinstance(v.get("calls"), list):
                    calls.update(x for x in v["calls"] if isinstance(x, str))
    companies = sum(1 for k in h if isinstance(k, str) and k.startswith("@"))
    return {"people": len(h) - companies, "companies": companies, "calls": len(calls)}


def _email_style():
    import email_style
    s = email_style.load()
    card = email_style.clean_card(s.get("card")) if isinstance(s, dict) else ""
    people = email_style.clean_people(s.get("people")) if isinstance(s, dict) else {}
    return {"learned": bool(card), "people": len(people)}


def show():
    owner, people = _voices()
    return {"ownerVoice": owner["print"], "ownerVoiceHeard": owner["heard"], "ownerVoiceShared": owner["shared"],
            "voices": people, "typeHints": _type_hints(), "emailStyle": _email_style()}


def forget_type_hints():
    import type_hints
    with type_hints.lock():   # not while a type change writes it (refile.py)
        try:
            os.remove(type_hints.path())
        except FileNotFoundError:
            pass


def main(argv):
    what = argv[1] if len(argv) > 1 else ""
    if what == "show" and len(argv) == 2:
        print(json.dumps(show(), ensure_ascii=False))
    elif what == "forget-voice" and len(argv) == 3:
        import speakers
        name = argv[2].strip()
        if not name or len(name) > MAX_NAME or not speakers.norm_name(name):
            sys.exit("not a name")
        speakers.forget(name)
    elif what == "forget-owner-voice" and len(argv) == 2:
        import speakers
        speakers.forget_owner()
    elif what == "forget-type-hints" and len(argv) == 2:
        forget_type_hints()
        print("forgot the call types picked for people")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)

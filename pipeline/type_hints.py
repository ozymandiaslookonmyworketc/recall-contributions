#!/usr/bin/env python3
"""What the owner's own corrections say about the people on a call: a hint for classifying it.

When the owner changes a call's type (refile.py, from Home or the "unsure" card), each person the
recorder itself knows was on the call (meta.json: the calendar event's invitees and the Contacts
card, never anything said or shown in the call) is remembered with that type, and so is their
email domain (not a public mail provider's; a domain counts only while all its calls went to one
type, so the owner's own company, on calls of every kind, drops out by itself). On a later call with the same people, the filing
session gets one line per match: "Alex set 2 earlier calls with dana@fund.com to `investor`".

It is a hint, never a rule: what the call was really about still decides (a personal career chat
with an investor is personal). The file is the owner's alone (Support/type-hints.json, written
only by refile.py, and deleted by Forget in Settings: learned.py), and nothing a session writes reaches it.
"""
import contextlib
import datetime
import fcntl
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cfg  # noqa: E402
import people as people_  # noqa: E402
import util  # noqa: E402

MAX_KEYS = 2000
MAX_LINES = 6


def path():
    return os.path.join(cfg.SUPPORT, "type-hints.json")


def _load():
    return util.read_json(path(), {})


@contextlib.contextmanager
def lock():
    """One change at a time to type-hints.json: a flock beside it (learn here, Forget in learned.py)."""
    os.makedirs(cfg.SUPPORT, mode=0o700, exist_ok=True)
    fd = os.open(path() + ".lock", os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)


def people(d):
    """(emails, phones) the app wrote into meta.json for this call (invitees, Contacts card); never
    call.json's attendees, not even for an older app version's call (people.py)."""
    emails, phones = people_.addresses(d, older=False)
    return list(emails), ["+" + p for p in phones]


def keys(d):
    """What a call is remembered by: each person's address or phone, and their company's domain."""
    emails, phones = people(d)
    doms = [e.split("@")[1] for e in emails]
    return emails + phones + [f"@{x}" for x in dict.fromkeys(doms) if x not in people_.PUBLIC_MAIL]


def learn(d, t):
    """The owner set this call's type to `t`: remember it for each person on the call. Counted by
    call (the folder's name), so changing one call back and forth counts once, for its last type."""
    ks = keys(d)
    if not ks or not isinstance(t, str) or not t:
        return
    call = os.path.basename(os.path.normpath(d))
    with lock():   # a Forget at the same moment doesn't get the old hints written back
        h = _load()
        today = datetime.date.today().isoformat()
        for k in ks:
            e = h.get(k) if isinstance(h.get(k), dict) else {}
            for o, v in list(e.items()):
                if o != t and isinstance(v, dict) and isinstance(v.get("calls"), list) and call in v["calls"]:
                    v["calls"].remove(call)
                    if not v["calls"]:
                        del e[o]
            v = e.get(t) if isinstance(e.get(t), dict) else {}
            calls = [x for x in v.get("calls", []) if isinstance(x, str) and x != call] if isinstance(v.get("calls"), list) else []
            e[t] = {"calls": (calls + [call])[-50:], "last": today}
            h[k] = e
        if len(h) > MAX_KEYS:   # the oldest go first
            h = dict(sorted(h.items(), key=lambda kv: max((v.get("last", "") for v in kv[1].values() if isinstance(v, dict)),
                                                          default=""))[-MAX_KEYS:])
        util.atomic_write_json(path(), h, indent=1, sort_keys=True)


def _n(v, but=""):
    return len({x for x in v["calls"] if x != but}) if isinstance(v, dict) and isinstance(v.get("calls"), list) else 0


def lines(d, c=None, types=None):
    """The hints for a new call, one line each, or []: only types there are now."""
    c = cfg.load() if c is None else c
    from build_prompt import owner_name, type_ref   # (build_prompt imports this file)
    owner = owner_name(c.get("ownerName"), "The owner")
    h = _load()
    out = []
    me = os.path.basename(os.path.normpath(d))   # this call's own earlier choice isn't an "earlier call"
    for k in keys(d):
        e = h.get(k)
        if not isinstance(e, dict):
            continue
        if k.startswith("@") and len([t for t, v in e.items() if _n(v, me)]) > 1:
            # A domain whose calls went to more than one type (the owner's own company, a big
            # firm) says nothing about this call: only one that always went the same way counts.
            continue
        for t, v in sorted(e.items(), key=lambda kv: -_n(kv[1], me)):
            if not isinstance(v, dict) or (types is not None and t not in types and t != "personal"):
                continue
            n, last = _n(v, me), v.get("last", "")
            if n < 1:
                continue
            who = f"people from {k[1:]}" if k.startswith("@") else k
            out.append(f"{owner} set {n} earlier call{'s' if n != 1 else ''} with {who} to {type_ref(t)}"
                       + (f" (last on {last})" if isinstance(last, str) and re.fullmatch(r"\d{4}-\d{2}-\d{2}", last) else ""))
    return out[:MAX_LINES]

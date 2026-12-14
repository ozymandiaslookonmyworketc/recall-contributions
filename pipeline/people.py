#!/usr/bin/env python3
"""Who is on a call, as far as the recorder itself knows: the one rule every script uses
(followup.py, search_guard.py, type_hints.py, connections.py, util.py; linkedin_guard.py and
brief.py read their lists through here too).

The app writes meta.json: "invitees", the calendar event's own list (on every call, an empty list
when it knows of none), and "contact", the Contacts card. That is the recorder's own word.
call.json is written by the filing session, which read the call (a guest controls what is said
and shown) and ran lookups, so its attendees count only when meta.json has no "invitees" key at
all (a call recorded by an older app version), and only where a caller allows that (`older`).
"""
import json
import os
import re

# An email address as a draft or a hint may use it.
EMAIL = re.compile(r"[A-Za-z0-9._%+'-]{1,64}@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,24}")
# Mail providers many unrelated people share: the same domain there says nothing about being the
# same company, and a type learned for one of them says nothing about another.
PUBLIC_MAIL = frozenset({
    "gmail.com", "googlemail.com", "outlook.com", "hotmail.com", "live.com", "msn.com", "yahoo.com", "icloud.com",
    "me.com", "mac.com", "aol.com", "proton.me", "protonmail.com", "gmx.com", "gmx.net", "web.de", "yandex.com",
    "mail.com", "zoho.com", "fastmail.com", "hey.com", "walla.co.il", "walla.com"})


def _json(path):
    try:
        with open(path, encoding="utf-8") as f:
            v = json.load(f)
    except Exception:
        return {}
    return v if isinstance(v, dict) else {}


def rows(v):
    """A list of objects from a file: only its objects, [] for anything else."""
    return [x for x in v if isinstance(x, dict)] if isinstance(v, list) else []


def meta(d):
    """The call's meta.json (the app wrote it), {} when it can't be read."""
    return _json(os.path.join(d, "meta.json"))


def card(m):
    """The Contacts card in a meta.json, {} when there is none."""
    return m.get("contact") if isinstance(m.get("contact"), dict) else {}


def attendees(d):
    """call.json's attendees (whoever wrote that call.json), as objects."""
    return rows(_json(os.path.join(d, "call.json")).get("attendees"))


def from_app(m):
    """Whether the app wrote who was invited (meta.json has "invitees", maybe empty)."""
    return "invitees" in m


def invitees(d, m=None, older=True):
    """Who was invited: meta.json's "invitees". A meta.json without the key (an older app version)
    falls back to call.json's attendees when `older`, else to none."""
    m = meta(d) if m is None else m
    if from_app(m):
        return rows(m["invitees"])
    return attendees(d) if older else []


def email(v):
    """`v` as an address (stripped), or ""."""
    return v.strip() if isinstance(v, str) and EMAIL.fullmatch(v.strip()) else ""


def addresses(d, older=True):
    """(emails, phones) the recorder knows for this call: {lower case: as written} of the invitees'
    and the Contacts card's addresses, and the card's phone numbers as digits. Nothing said or
    shown in the call."""
    m = meta(d)
    emails, phones = {}, []
    for a in invitees(d, m, older):
        e = email(a.get("email"))
        if e:
            emails.setdefault(e.lower(), e)
    c = card(m)
    for e in rows_of(c.get("emails")):
        e = email(e)
        if e:
            emails.setdefault(e.lower(), e)
    for p in rows_of(c.get("phones")):
        digits = re.sub(r"\D", "", p)
        if 7 <= len(digits) <= 15 and digits not in phones:
            phones.append(digits)
    return emails, phones


def rows_of(v):
    """The strings in a list ([] for anything else)."""
    return [x for x in v if isinstance(x, str)] if isinstance(v, list) else []


def domain(e):
    """An address's domain, "" for a public mail provider's (it says nothing about a company)."""
    d = e.rsplit("@", 1)[-1].strip().lower() if isinstance(e, str) and "@" in e else ""
    return "" if d in PUBLIC_MAIL else d

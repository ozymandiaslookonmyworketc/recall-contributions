#!/usr/bin/env python3
"""Words Whisper should spell right on this call: the names of the people on it, their companies,
and the owner's own word list.

Whisper hears a name it doesn't know as the nearest common words ("Bohdan" → "Bowden"), and a
wrong name in the transcript also costs the analysis its best clue for who said what. Whisper
takes a short "prompt" of text it should treat as already said; names in it come out spelled as
written. transcribe.py gives it this list on every 30-second window.

What goes in is what the owner set or the recorder read itself, in this order (what doesn't fit
the prompt's length is left out from the end):
  - meta.json: the invite's people (`invitees`) and the Contacts card (`contact`: name, company);
  - `vocabulary` in settings: the owner's own words (product names, jargon);
  - the owner's name;
  - `teammates` in settings.
One thing comes from an earlier call's notes: when the invite gives only an address (or a first
name), the full name the owner's notes keep for that same address. It is only ever a spelling: two
to four words of letters, nothing else. Nothing said on this call goes in.

Whoever sent the invite wrote its names, so a name or company is taken only as a few words of
letters in any script (a company may have digits, "&" and dots too), never a sentence; "Cohen,
Dana", "Dana Cohen (Acme)" and "Acme, Inc." are read as the name they hold. The meeting's title is
left out: it is a sentence of common words, which Whisper would say back on silence and which
would make real lines look like an echo of the prompt.

`transcriptionHints: false` in settings turns it off.
"""
import os
import re
import sys
import unicodedata

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cfg  # noqa: E402
import util  # noqa: E402

MOST_CHARS = 220      # about 60 tokens of Latin letters (Whisper takes up to 223): a long prompt gets
                      # said back. Other scripts take about twice the tokens, so they count double.
MOST_FOLDERS = 200    # earlier call folders looked at for an invitee's spelled-out name
EMAIL = re.compile(r"^[^@\s]{1,64}@[A-Za-z0-9.-]{1,253}$")
WORD = re.compile(r"[^\W_]+(?:['’׳־-][^\W_]+)*")


def _clean(s, n=60):
    """One term: printable text on one line, at most n characters, "" for anything else (an
    address, a link, or Whisper's own token markup, which would stop it)."""
    if not isinstance(s, str):
        return ""
    s = unicodedata.normalize("NFC", re.sub("[\u200e\u200f]", "", s))   # calendars mark Hebrew text with these
    s = re.sub(r"\s+", " ", s).strip(" ,;.")
    ok = s and len(s) <= n and s.isprintable() and not EMAIL.match(s) and "://" not in s and "<|" not in s
    return s if ok else ""


NAME_MARKS = "'’׳.־-"        # inside a name: O'Brien, Jean-Luc, J.D., Hebrew geresh and maqaf
COMPANY_MARKS = NAME_MARKS + "&״\""
SUFFIX = re.compile(r"\s*(?:\(.*\)|\[.*\]|\s[|·•–—]\s.*)$")   # "Dana Cohen (Acme)", "Dana Cohen | Acme"
TITLE = re.compile(r"^(?:phd|md|mba|cpa|esq|jr|sr|ii|iii|iv|dr|prof)\.?$", re.I)
LEGAL = re.compile(r",?\s+(?:inc|ltd|llc|gmbh|plc|corp|co|s\.?a|b\.?v|ag|pty)\.?$", re.I)


def _letters(w, marks, digits=False):
    """A word of letters in any script (with their combining marks: Hindi, Thai…), and `marks`."""
    ok = any(ch.isalpha() for ch in w)
    for ch in w:
        cat = unicodedata.category(ch)
        if not (cat[0] in "LM" or ch in marks or (digits and cat == "Nd")):
            return False
    return ok


def _name(s):
    """A person's name from the invite or a card: up to four words of letters, else "". "Cohen,
    Dana" (a directory's order) becomes "Dana Cohen"; a company in brackets or after "|" goes."""
    s = SUFFIX.sub("", _clean(s))
    if s.count(",") == 1:
        last, first = (x.strip() for x in s.split(","))
        if LEGAL.match(", " + first) or TITLE.match(first):
            s = last   # "Acme, Inc.", "Dana Cohen, PhD": what is before the comma
        else:
            s = f"{first} {last}" if first and last else s.replace(",", "")
    words = s.split()
    if not words or len(words) > 5 or not all(_letters(w, NAME_MARKS) for w in words):
        return ""   # a sentence, not a name
    if len(words) == 5 and any(len(w) > 3 and w[0].islower() for w in words):
        return ""   # five words read as a name only when capitalised ("Maria da Silva Santos Oliveira")
    return " ".join(words[:4])


def _company(s):
    """A company's name: up to four words of letters and digits (with "&", "." or "-"), without
    a bracketed part or a legal suffix ("Acme, Inc." → "Acme"), else ""."""
    s = LEGAL.sub("", re.sub(r"\s*\(.*?\)", "", _clean(s))).strip(" ,")
    words = s.split()
    if not words or len(words) > 5 or not all(w == "&" or _letters(w, COMPANY_MARKS, digits=True) for w in words):
        return ""
    return " ".join(words[:4])


def _read(path):
    return util.read_json(path, {})


def earlier(c, emails, here=""):
    """{email: name} for invitees the owner's earlier calls on this Mac name with that same address
    (notes.json participants): the spelling the owner kept, when the invite gave only an address."""
    want = {e for e in emails if e}
    if not want:
        return {}
    root = os.path.expanduser(c.get("recordingsDir") or "~/CallRecordings")
    try:
        folders = sorted((n for n in os.listdir(root) if not n.startswith(".")), reverse=True)[:MOST_FOLDERS]
    except OSError:
        return {}
    out = {}
    for n in folders:
        d = os.path.join(root, n)
        if here and os.path.realpath(d) == os.path.realpath(here):
            continue
        ps = _read(os.path.join(d, "notes.json")).get("participants")
        for p in ps if isinstance(ps, list) else []:
            if not isinstance(p, dict):
                continue
            e = str(p.get("email") or "").strip().lower()
            name = _name(p.get("name"))
            if e in want and e not in out and 2 <= len(name.split()) <= 4:
                out[e] = name
        if len(out) == len(want):
            break
    return out


def terms(d, c=None):
    """The words for this call, most important first, without repeats."""
    c = cfg.load() if c is None else c
    if c.get("transcriptionHints") is False:
        return []
    meta = _read(os.path.join(d, "meta.json"))
    out = []
    inv = [a for a in meta.get("invitees") if isinstance(a, dict)] if isinstance(meta.get("invitees"), list) else []
    emails = [str(a.get("email") or "").strip().lower() for a in inv]
    known = earlier(c, [e for a, e in zip(inv, emails) if len(_name(a.get("name")).split()) < 2], d)
    for a, e in zip(inv, emails):
        name = _name(a.get("name"))
        out.append(name if len(name.split()) >= 2 else known.get(e) or name)
    card = meta.get("contact") if isinstance(meta.get("contact"), dict) else {}
    out += [_name(card.get("name")), _company(card.get("company"))]
    # The owner's own words after the call's people, so a long list can't crowd them out.
    own = c.get("vocabulary")
    out += [_clean(x) for x in (own if isinstance(own, list) else [])]
    out.append(_name(meta.get("ownerName") or c.get("ownerName")))
    tm = c.get("teammates")
    out += [_name(x) for x in (tm if isinstance(tm, list) else [])]
    seen, kept = set(), []
    for t in out:
        if t and t.lower() not in seen:
            seen.add(t.lower())
            kept.append(t)
    return kept


def prompt(words):
    """The prompt Whisper gets: the terms as one comma-separated line, cut to fit ("" for none)."""
    line = ""
    for w in words:
        nxt = f"{line}, {w}" if line else w
        if sum(1 if ord(ch) < 128 else 2 for ch in nxt) > MOST_CHARS:
            continue   # a shorter one after it may still fit
        line = nxt
    return f"{line}." if line else ""


def _words(s):
    return [w.lower() for w in WORD.findall(s or "")]


def echo(text, hint):
    """Whether a line is Whisper repeating its prompt (it does that on silence): four words or
    more that run, in order, exactly as a stretch of the prompt does ("Dana Cohen and Tom Levi"
    is a line someone said, not an echo of "Dana Cohen, Tom Levi")."""
    words, said = _words(text), _words(hint)
    n = len(words)
    said = said * (n // max(len(said), 1) + 2)   # on silence it also loops: "…, Northwind. Kubernetes, Dana…"
    return bool(said) and n >= 4 and any(said[i:i + n] == words for i in range(len(said) - n + 1))


if __name__ == "__main__":
    print(prompt(terms(sys.argv[1])))

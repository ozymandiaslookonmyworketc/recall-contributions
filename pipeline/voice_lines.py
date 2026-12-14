"""Voice print lines as text: how they look on a page, and how names in them are checked.

Kept free of numpy and cryptography so the guard hook (notion_guard.py), which runs before
every Notion write, stays fast. speakers.py does the signing and the voice maths.

    Voice print: <name> #<mac> v2 <print, base64> <public key> <signature>
"""
import html
import re
import unicodedata

NAME = re.compile(r"[^\W\d_][^\W_]*(?:[ .'\-][^\W_]+)*\.?")
LINE = re.compile(r"(?:Voice print:\s*)?(.{1,40}?) #(\d{6}) v2 ([A-Za-z0-9+/]{256}) ([A-Za-z0-9_-]{43}) ([A-Za-z0-9_-]{86})")
RESERVED = ("speaker ", "in the room ", "other side", "unknown")
# Labels the transcript gives voices it couldn't name: "Speaker N" (call audio), "Speaker in the
# room" / "Speaker in the room N" (the owner's mic), and "In the room N" (transcripts made before
# that). A person's name never matches (RESERVED keeps names that start like these out).
ROOM = "Speaker in the room"
UNNAMED = re.compile(r"(?:Speaker \d+|Speaker in the room(?: \d+)?|In the room \d+)")


def unnamed(label):
    """True for a label the transcript gives a voice it couldn't name ("Other side" is not one:
    it can be several people)."""
    return isinstance(label, str) and bool(UNNAMED.fullmatch(label))
# Any way of writing "Voice print:" that could read back as one once Notion renders it: letters
# with anything (or nothing) between them, then a colon. Matched on normalise()d text.
MENTION = re.compile(r"v[\W_]*o[\W_]*i[\W_]*c[\W_]*e[\W_]*p[\W_]*r[\W_]*i[\W_]*n[\W_]*t[\W_]*:", re.I)
# The print itself (256 base64 characters): a page can be built up over several edits, so a print
# written without its "Voice print:" (to be joined to one later) counts as a mention too.
PRINT_RUN = re.compile(r"[A-Za-z0-9+/]{200,}")
# A full, canonical line holds one of each: what mentions() counts for it.
PER_LINE = 2


def plain_name(name):
    n = " ".join(str(name).split())
    return n if 0 < len(n) <= 40 and NAME.fullmatch(n) and not n.lower().startswith(RESERVED) else ""


def find_lines(text):
    """Every voice print line in a text, written the one canonical way."""
    pat = r"Voice print:\s*" + LINE.pattern[len(r"(?:Voice print:\s*)?"):]
    return [f"Voice print: {m.group(1).strip()} #{m.group(2)} v2 {m.group(3)} {m.group(4)} {m.group(5)}"
            for m in re.finditer(pat, str(text))]


def normalise(text):
    """Text as a reader might end up seeing it: markdown escapes (backslashes) and HTML entities
    undone, invisible format characters (zero-width spaces, direction marks) dropped, and NFKC
    (full-width colons, ligatures and the like folded to plain characters)."""
    t = str(text)
    for _ in range(3):
        u = unicodedata.normalize("NFKC", "".join(
            ch for ch in html.unescape(t).replace("\\", "") if unicodedata.category(ch) != "Cf"))
        if u == t:
            break
        t = u
    return t


def mentions(text):
    """How many pieces of a "Voice print:" line `text` holds: each way of writing the label, and
    each run of print-like base64. A whole canonical line counts PER_LINE."""
    t = normalise(text)
    return len(MENTION.findall(t)) + len(PRINT_RUN.findall(t))


def scripts(name):
    """The writing systems of a name's letters (LATIN, HEBREW, CYRILLIC, ...)."""
    out = set()
    for ch in str(name):
        if ch.isalpha():
            try:
                out.add(unicodedata.name(ch).split()[0])
            except ValueError:
                out.add("?")
    return out


def mixed_script(name):
    return len(scripts(name)) > 1


# Letters that look like Latin ones (Cyrillic, Greek, a few Latin variants) and digits that pass
# for letters. Enough to catch a lookalike of a name; not a full Unicode confusables table.
_CONFUSABLE = str.maketrans({
    "а": "a", "в": "b", "е": "e", "ё": "e", "к": "k", "м": "m", "н": "h", "о": "o", "р": "p", "с": "c",
    "т": "t", "у": "y", "х": "x", "і": "i", "ї": "i", "ј": "j", "ѕ": "s", "ԁ": "d", "һ": "h", "ӏ": "l",
    "ԛ": "q", "ԝ": "w", "ь": "b", "г": "r",
    "α": "a", "β": "b", "ε": "e", "η": "n", "ι": "i", "κ": "k", "μ": "u", "ν": "v", "ο": "o", "ρ": "p",
    "τ": "t", "υ": "u", "χ": "x", "γ": "y", "ω": "w",
    "ı": "i", "ł": "l", "ɡ": "g", "ɑ": "a",
    "0": "o", "1": "l", "3": "e", "5": "s", "|": "l",
})


def skeleton(name):
    """A name reduced to how it looks: accents dropped, lookalike letters folded, I/l/1 one
    letter, "rn" as "m". Two names with the same skeleton can pass for each other."""
    s = unicodedata.normalize("NFKD", unicodedata.normalize("NFKC", str(name)).casefold())
    s = "".join(ch for ch in s if not unicodedata.combining(ch)).translate(_CONFUSABLE)
    s = "".join(ch for ch in s if ch.isalnum()).replace("i", "l").replace("rn", "m")
    return s

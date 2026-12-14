"""The follow-up draft: whom it may go to, where it opens, and that it is only ever opened."""
import json
import os
import plistlib
from urllib.parse import parse_qs, unquote, urlsplit

import pytest

import build_prompt
import cfg
import followup


@pytest.fixture
def call(tmp_path):
    d = tmp_path / "call"
    d.mkdir()
    (d / "meta.json").write_text(json.dumps({"ownerName": "Dana", "startedAt": "2026-01-02T10:30:00+02:00"}))
    (d / "call.json").write_text(json.dumps({"call_type": "sales", "attendees": [
        {"name": "Guest One", "email": "guest@example.com"},
        {"name": "Teammate", "email": "Mate@Example.org"},
        {"name": "Dana", "email": "dana@gmail.com"},
        {"name": "No Email", "email": ""}]}))
    return d


def write(d, **draft):
    base = {"to": ["guest@example.com"], "cc": [], "subject": "Thanks", "body": "Hi\n- one\n- two"}
    base.update(draft)
    (d / "followup.json").write_text(json.dumps(base))


def test_only_known_addresses(call):
    write(call, to=["GUEST@example.com", "attacker@evil.example", "guest@example.com"], cc=["mate@example.org", "dana@gmail.com"])
    f = followup.load(str(call), {"followUpAccount": "dana@gmail.com"})
    assert f["to"] == ["guest@example.com"]
    assert f["cc"] == ["Mate@Example.org"]
    assert f["dropped"] == ["attacker@evil.example"]   # said in the call, not on the invite


def test_contact_card_gives_email_and_phone(call):
    (call / "call.json").unlink()
    (call / "meta.json").write_text(json.dumps({"contact": {"name": "Guest", "emails": ["g@example.net"], "phones": ["+972 (50) 123-4567"]}}))
    write(call, to=["g@example.net"])
    f = followup.load(str(call), {})
    assert f["to"] == ["g@example.net"] and f["phone"] == "972501234567"


def test_no_body_no_draft(call):
    write(call, body="  ")
    assert followup.load(str(call), {}) is None
    (call / "followup.json").write_text("not json")
    assert followup.load(str(call), {}) is None


def test_text_is_cleaned(call):
    write(call, subject="Line\none‮", body="ok\r\nnext\x07")
    f = followup.load(str(call), {})
    assert f["subject"] == "Line one" and f["body"] == "ok\nnext"


def test_whatsapp_only_for_a_phone_without_email(call):
    (call / "call.json").unlink()
    (call / "meta.json").write_text(json.dumps({"contact": {"name": "Guest", "phones": ["+44 7700 900123"]}}))
    write(call, to=["someone@example.com"], message="Thanks for today")
    f = followup.load(str(call), {})
    assert f["to"] == [] and f["phone"] == "447700900123"
    assert followup.resolve({}, f) == "whatsapp"
    assert followup.resolve({"followUpOpenIn": "gmail"}, f) == "whatsapp"
    assert followup.resolve({"followUpOpenIn": "copy"}, f) == "copy"
    u = followup.whatsapp(f, app=False)
    assert u.startswith("https://wa.me/447700900123?") and parse_qs(urlsplit(u).query)["text"] == ["Thanks for today"]
    assert followup.whatsapp(f, app=True).startswith("whatsapp://send?phone=447700900123&")


def _handler(app):
    os.makedirs(os.path.dirname(followup.LS_PLIST), exist_ok=True)
    with open(followup.LS_PLIST, "wb") as fh:
        plistlib.dump({"LSHandlers": [{"LSHandlerURLScheme": "https", "LSHandlerRoleAll": "com.google.chrome"},
                                      {"LSHandlerURLScheme": "mailto", "LSHandlerRoleAll": app}]}, fh)


@pytest.mark.parametrize("handler,acct,want", [
    (None, "", "default"),
    ("com.microsoft.outlook", "me@gmail.com", "default"),   # the owner chose an email app: it wins
    ("com.apple.mail", "me@gmail.com", "gmail"),
    (None, "me@hotmail.com", "outlookWeb"),
    (None, "me@company.example", "default"),
])
def test_auto(call, monkeypatch, tmp_path, handler, acct, want):
    monkeypatch.setattr(followup, "LS_PLIST", str(tmp_path / "ls.plist"))
    if handler:
        _handler(handler)
    write(call)
    c = {"followUpAccount": acct}
    assert followup.resolve(c, followup.load(str(call), c)) == want


def test_explicit_choice_kept(call):
    write(call)
    f = followup.load(str(call), {})
    for w in ("mail", "outlook", "gmail", "outlookWeb", "copy", "off", "default"):
        assert followup.resolve({"followUpOpenIn": w}, f) == w


def test_links(call):
    write(call, cc=["mate@example.org"], subject="Next steps & pricing", body="Hi Guest,\nThanks!")
    f = followup.load(str(call), {})
    m = followup.mailto(f)
    assert m.startswith("mailto:guest%40example.com?")
    q = parse_qs(urlsplit(m).query)
    assert q["subject"] == ["Next steps & pricing"] and q["body"] == ["Hi Guest,\r\nThanks!"] and q["cc"] == ["Mate@Example.org"]
    g, clip = followup.link("gmail", f, "me@gmail.com")
    assert clip is None and g.startswith("https://mail.google.com/mail/?authuser=me%40gmail.com&view=cm&fs=1&to=guest%40example.com")
    assert parse_qs(urlsplit(g).query)["su"] == ["Next steps & pricing"]
    o, _ = followup.link("outlookWeb", f, "me@outlook.com")
    assert o.startswith("https://outlook.live.com/mail/deeplink/compose?")
    assert followup.link("outlookWeb", f, "")[0].startswith("https://outlook.office.com/")
    url, text = followup.link("copy", f)
    assert url is None and text.startswith("To: guest@example.com\nCc: Mate@Example.org\nSubject: Next steps & pricing\n\nHi Guest,")


def test_long_web_draft_goes_on_the_clipboard(call):
    write(call, body="word " * 1150)
    f = followup.load(str(call), {})
    url, clip = followup.link("gmail", f)
    assert len(url) < followup.WEB_LIMIT and clip == f["body"]
    assert unquote(parse_qs(urlsplit(url).query)["body"][0]) == followup.PASTE


def test_open_only_opens(call, monkeypatch):
    write(call)
    calls, copied = [], []
    monkeypatch.setattr(followup, "_open", lambda url, bundle=None: calls.append((url, bundle)) or True)
    monkeypatch.setattr(followup, "_copy", copied.append)
    said = followup.open_draft(str(call), "mail", {})
    assert calls == [(followup.mailto(followup.load(str(call), {})), "com.apple.mail")] and not copied
    assert "Apple Mail" in said and (call / followup.MARKER).read_text() == "mail"
    calls.clear()
    followup.open_draft(str(call), "copy", {})
    assert not calls and copied[-1].startswith("To: guest@example.com")


def test_open_falls_back_to_clipboard(call, monkeypatch):
    write(call)
    copied = []
    monkeypatch.setattr(followup, "_open", lambda url, bundle=None: False)
    monkeypatch.setattr(followup, "_copy", copied.append)
    assert "clipboard" in followup.open_draft(str(call), "outlook", {})
    assert copied and copied[0].startswith("To: ")


def test_off(call):
    write(call)
    with pytest.raises(SystemExit):
        followup.open_draft(str(call), None, {"followUpOpenIn": "off"})
    assert followup.links(str(call), {"followUpOpenIn": "off"}) is None


def test_review_links(call):
    write(call)
    out = followup.links(str(call), {})
    assert set(out["links"]) == {"Email app", "Gmail", "Outlook on the web"}
    assert all(u.startswith(("mailto:", "https://mail.google.com/", "https://outlook.office.com/")) for u in out["links"].values())


@pytest.mark.parametrize("c,bad", [
    ({"followUpOpenIn": "gmail", "followUpAccount": "me@gmail.com", "followUpCallTypes": ["sales"], "followUpStyle": "short"}, []),
    ({"followUpOpenIn": "pigeon"}, ["followUpOpenIn"]),
    ({"followUpAccount": "not an email"}, ["followUpAccount"]),
    ({"followUpCallTypes": ["nope"]}, ["followUpCallTypes"]),
])
def test_check(c, bad):
    probs = cfg.check(c)
    assert [k for k in bad if not any(p.startswith(k) for p in probs)] == [] and (probs == []) == (bad == [])


def test_set(tmp_path, monkeypatch):
    p = tmp_path / "config.json"
    p.write_text(json.dumps({"ownerName": "Dana"}))
    monkeypatch.setenv("CALLREC_CONFIG", str(p))
    assert followup.set_open_in("gmail") == "saved"
    assert json.loads(p.read_text()) == {"ownerName": "Dana", "followUpOpenIn": "gmail"}
    with pytest.raises(SystemExit):
        followup.set_open_in("javascript:")


DB = {"notionCallsURL": "https://www.notion.so/team/" + "1a" * 16}


def test_prompt_step(call, monkeypatch, tmp_path):
    p = tmp_path / "config.json"
    monkeypatch.setenv("CALLREC_CONFIG", str(p))
    tpl = open(os.path.join(os.path.dirname(build_prompt.__file__), "prompt.md")).read()
    p.write_text(json.dumps({**DB, "followUpStyle": "keep it to five lines"}))
    out = build_prompt.build(tpl, str(call))
    assert "`followup.json`" in out and "every call type except `personal`" in out and "keep it to five lines" in out
    assert "{{FOLLOWUP}}" not in out
    a = build_prompt.build(tpl, str(call), "analysis")
    assert "`analysis/followup.json`" in a
    p.write_text(json.dumps({**DB, "followUpCallTypes": ["sales"]}))
    assert "only for `sales` calls" in build_prompt.build(tpl, str(call))
    p.write_text(json.dumps({**DB, "followUpOpenIn": "off"}))
    assert "followup.json" not in build_prompt.build(tpl, str(call)).split("## Two sessions")[0]


def test_review_page_shows_the_draft(call, monkeypatch):
    import sys
    import review
    (call / "transcript.json").write_text(json.dumps({"turns": []}))
    write(call, subject="</script><b>x</b>", body="Hi\n<img src=x onerror=alert(1)>")
    monkeypatch.setattr(sys, "argv", ["review.py", str(call)])
    review.main()
    page = (call / "review.html").read_text()
    assert '"followup": {' in page and "mailto:guest%40example.com" in page
    assert "<img src=x" not in page and "</script><b>" not in page


# ---------------------------------------------------------------- whose word the addresses are

def test_invitees_from_the_app_replace_call_json(call):
    """call.json is written by a session that read the call: with the app's own invitee list in
    meta.json, an address only call.json names is dropped."""
    (call / "meta.json").write_text(json.dumps({"ownerName": "Dana", "invitees": [{"name": "Guest One", "email": "Guest@Example.com"},
                                                                                 {"name": "No Email"}, "junk", {"email": 5}],
                                                "contact": {"emails": ["card@example.net", 7], "phones": ["+972 50 123 4567"]}}))
    write(call, to=["guest@example.com", "mate@example.org", "card@example.net"])
    f = followup.load(str(call), {})
    assert f["to"] == ["Guest@Example.com", "card@example.net"] and f["dropped"] == ["mate@example.org"]
    assert f["phone"] == "972501234567"
    # An event with nobody invited is still the app's word: nothing comes from call.json.
    (call / "meta.json").write_text(json.dumps({"ownerName": "Dana", "invitees": []}))
    f = followup.load(str(call), {})
    assert f["to"] == [] and len(f["dropped"]) == 3


def test_without_invitees_call_json_counts_as_before(call):
    """Only a meta.json with no "invitees" key at all (an older app version) lets call.json count."""
    write(call, to=["guest@example.com", "attacker@evil.example"])
    assert followup.load(str(call), {})["to"] == ["guest@example.com"]
    # The key is there (the app writes it on every call): call.json never counts, whatever it holds.
    for v in ("not a list", None, []):
        (call / "meta.json").write_text(json.dumps({"ownerName": "Dana", "invitees": v}))
        assert followup.load(str(call), {})["to"] == [], v


@pytest.mark.parametrize("attendees", [5, {"a": 1}, "text", [5, None, "x"]])
def test_malformed_files_give_no_addresses(call, attendees):
    (call / "call.json").write_text(json.dumps({"attendees": attendees}))
    (call / "meta.json").write_text(json.dumps({"contact": {"emails": 5, "phones": {"a": 1}}}))
    write(call)
    f = followup.load(str(call), {})
    assert f["to"] == [] and f["phone"] == ""


def test_wrong_typed_settings_fall_back():
    assert followup.open_in({"followUpOpenIn": ["gmail"]}) == "auto" and followup.enabled({"followUpOpenIn": {"a": 1}})
    assert followup.open_in({"followUpOpenIn": "gmail"}) == "gmail" and not followup.enabled({"followUpOpenIn": "off"})
    assert followup.call_types({"followUpCallTypes": [["sales"], "sales", 3]}, ["sales", "internal"]) == ["sales"]


def test_follow_up_style_is_a_hard_rule_before_the_default_shape(call, monkeypatch, tmp_path):
    """Seen live: "a few short lines, no filler" got 4 bullets and 3 next steps, because the style
    was one last sentence after a default that asks for bullets and lists."""
    p = tmp_path / "config.json"
    monkeypatch.setenv("CALLREC_CONFIG", str(p))
    tpl = open(os.path.join(os.path.dirname(build_prompt.__file__), "prompt.md")).read()
    p.write_text(json.dumps({**DB, "followUpStyle": "a few short lines,\n no filler {{OWNER}}"}))
    for role in (None, "analysis"):
        out = build_prompt.build(tpl, str(call), role)
        rule = out.index("is a hard rule: «a few short lines, no filler {{OWNER}}».")   # one line, never expanded again
        assert rule < out.index("- `body`: written as") and "the style wins" in out
        assert "no bullet list, no list of action items" in out
        assert "style above; where the style leaves it open: a line of thanks" in out
    p.write_text(json.dumps(DB))
    out = build_prompt.build(tpl, str(call))
    assert "hard rule" not in out and "they spoke with them. A line of thanks" not in out and ". A line of thanks;" in out


def test_a_hebrew_draft_is_marked_right_to_left_line_by_line(call):
    write(call, body="היי דנה,\n\nתודה רבה על הזמן היום. API זה הכיוון.\nהקישור: https://example.com/x\nhttps://example.com/y\nBest,\nסם",
          message="API שווה בדיקה\u202b")
    f = followup.load(str(call), {})
    lines = f["body"].split("\n")
    assert lines[0] == "\u202b\u200fהיי דנה,\u202c" and lines[1] == ""            # empty lines stay empty
    assert lines[2].startswith("\u202b\u200f") and lines[2].endswith("\u202c")
    assert lines[3] == "\u202b\u200fהקישור: https://example.com/x \u202c"       # the link ends at a space
    assert lines[4:6] == ["https://example.com/y", "Best,"]                       # no Hebrew: left as it is
    assert f["message"] == "\u202b\u200fAPI שווה בדיקה\u202c"                   # the model's stray mark is gone
    u = urlsplit(followup.gmail(f))
    assert parse_qs(u.query)["body"][0] == f["body"]                              # the marks reach Gmail as written


def test_a_link_does_not_make_a_short_hebrew_draft_english(call):
    write(call, body="היי דנה, תודה! sam.cohen@some-company-name.example.com https://calendar.example.com/very/long/link",
          message="Thanks Dana, talk soon")
    f = followup.load(str(call), {})
    assert f["body"].startswith("\u202b\u200f") and f["message"] == "Thanks Dana, talk soon"


def test_an_english_draft_is_left_alone(call):
    write(call, body="Hi Dana,\nThanks for the call about the שקל pricing.\nSam")
    f = followup.load(str(call), {})
    assert f["body"] == "Hi Dana,\nThanks for the call about the שקל pricing.\nSam"


@pytest.mark.parametrize("filed,offered", [(None, True), ("sales", True), ("personal", False), ("empty", False),
                                           ("investor", False)])
def test_no_draft_for_a_type_that_gets_none(call, filed, offered):
    """Round 8: the analysis session decides the type itself (it can't read call.json), so the
    filed type decides whether its draft is offered."""
    write(call)
    if filed:
        (call / "result.json").write_text(json.dumps({"filed": True, "call_type": filed}))
    c = {"followUpCallTypes": ["sales"], "callTypes": {"sales": "x", "investor": "y"}}
    assert (followup.load(str(call), c) is not None) is offered


def test_direction_is_decided_by_words_for_any_script():
    assert followup.right_to_left("שלום דנה,\nה-API וה-SDK מוכנים ל-OAuth ו-Kubernetes deployment\nתודה")
    assert not followup.right_to_left("你好，Dana\n谢谢 حسن 的帮助\n再见")
    assert followup.right_to_left("سلام علیکم\nممنون")
    assert followup.right_to_left("היי דנה,\nתודה רבה על הפגישה היום, נדבר בשבוע הבא על ההמשך.\nBest,\nSam")
    assert followup.right_to_left("תודה רבה על הפגישה היום, נדבר בשבוע הבא.\nBest,\nSam")
    assert followup.right_to_left("היי דנה,\nתודה על השיחה היום.\nסיכמנו: Kubernetes deployment, OAuth integration, single sign on, audit logs.\nנדבר בשבוע הבא.\nסם")
    assert not followup.right_to_left("Hi Dana,\nThanks for the call about the שקל pricing.\nSam")

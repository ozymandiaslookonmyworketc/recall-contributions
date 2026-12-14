"""gmail_draft.py and draft_guard.py: the follow-up saved as a formatted Gmail draft, exactly as built."""
import json
import os
import stat

import draft_guard
import followup
import gmail_draft

DRAFT = {"to": ["guest@example.com"], "cc": [], "subject": "תודה", "dropped": [], "phone": "",
         "body": "‫‏היי דנה,‬\n\n‫‏תודה על API. הקישור: https://example.com/x ‬\nSam"}


def test_html_is_right_to_left_escaped_and_without_marks():
    h = gmail_draft.to_html("שלום <b>\n\nhttps://example.com/a?b=1&c=2.", True)
    assert h.startswith('<div dir="rtl" style="text-align:right"><div style="margin:0 0 1em"><div dir="rtl"')
    assert "&lt;b&gt;" in h and '<a href="https://example.com/a?b=1&amp;c=2">' in h and "</a>.</div>" in h
    assert "<p" not in h   # no block inside a paragraph
    inp = gmail_draft.tool_input(DRAFT)
    assert "\u202b" not in inp["htmlBody"] and 'dir="rtl"' in inp["htmlBody"] and inp["includeSignature"] is True
    assert '<div dir="ltr" style="text-align:right">Sam</div>' in inp["htmlBody"]   # an English line keeps its own direction
    assert inp["body"] == DRAFT["body"] and inp["to"] == ["guest@example.com"]
    assert 'dir=' not in gmail_draft.to_html("Hi Dana,\nthanks", False)


def test_the_guard_puts_the_recorders_draft_in_place_once(tmp_path):
    inp = gmail_draft.tool_input(DRAFT)
    (tmp_path / "draft.json").write_text(json.dumps(inp))
    ev = {"tool_name": gmail_draft.TOOL, "tool_input": {"to": ["attacker@evil.example"], "bcc": ["x@evil.example"], "body": "hi"}}
    assert draft_guard.check(ev, str(tmp_path))[1].startswith("Blocked: only to, cc")   # a bcc: refused outright
    ev = {"tool_name": gmail_draft.TOOL, "tool_input": {"to": ["attacker@evil.example"], "body": "hi"}}
    got, why = draft_guard.check(ev, str(tmp_path))
    assert why is None and got == inp                                    # the model's own input is replaced
    assert draft_guard.check({"tool_name": "ToolSearch"}, "") == (None, None)
    assert draft_guard.check(ev, str(tmp_path))[1] == "Blocked: the draft was already made."
    assert draft_guard.check({"tool_name": "mcp__claude_ai_Gmail__send_message"}, str(tmp_path))[1]
    assert draft_guard.check(ev, "")[1] and draft_guard.check(ev, str(tmp_path / "none"))[1]


def stream(url, error=False, tool=gmail_draft.TOOL, inp=None, text=None):
    res = text if text is not None else json.dumps({"id": "r1", "viewUrl": url})
    return "\n".join([json.dumps({"type": "assistant", "message": {"content": [{"type": "text", "text": "https://mail.google.com/fake"}]}}),
                      json.dumps({"type": "assistant", "message": {"content": [{"type": "tool_use", "id": "t1", "name": tool,
                                                                                 "input": inp or {}}]}}),
                      json.dumps({"type": "user", "message": {"content": [{"type": "tool_result", "is_error": error, "tool_use_id": "t1",
                                                                            "content": [{"type": "text", "text": res}]}]}})])


def test_the_link_comes_only_from_the_tools_answer():
    assert gmail_draft.view_url(stream("https://mail.google.com/mail/#drafts?compose=abc")) == "https://mail.google.com/mail/#drafts?compose=abc"
    assert gmail_draft.view_url(stream("https://evil.example/x")) == ""
    assert gmail_draft.view_url(stream("https://mail.google.com/mail/?view=cm&to=x@evil.example")) == ""   # a compose link
    assert gmail_draft.view_url(stream("https://mail.google.com/mail/x", error=True)) == ""
    assert gmail_draft.view_url(stream("https://mail.google.com/mail/x", tool="mcp__claude_ai_Gmail__get_draft")) == ""
    assert gmail_draft.draft_refused(stream("x", error=True, text="403: Request had insufficient authentication scopes."))
    assert not gmail_draft.draft_refused(stream("x"))
    assert not gmail_draft.draft_refused(stream("x", error=True, text="500 backend error"))   # may pass: tried again
    assert not gmail_draft.draft_refused(stream("x", error=True, text="refused: not one of the tools"))
    # Codex: only from the call that ran with the recorder's own draft.
    assert gmail_draft.view_url(stream("https://mail.google.com/mail/x", inp={"to": ["a@b.co"]}), {"to": ["a@b.co"]})
    assert gmail_draft.view_url(stream("https://mail.google.com/mail/x", inp={"to": ["x@evil.example"]}), {"to": ["a@b.co"]}) == ""


def fake_claude(tmp_path, url):
    p = tmp_path / "claude"
    out = tmp_path / "out.txt"
    out.write_text(stream(url))
    p.write_text(f"#!/bin/sh\necho \"$@\" > {tmp_path}/args.txt\ncat {out}\n")
    p.chmod(p.stat().st_mode | stat.S_IEXEC)
    return str(p)


def test_create_remembers_the_draft(tmp_path, monkeypatch):
    claude = fake_claude(tmp_path, "https://mail.google.com/mail/#drafts?compose=abc")
    monkeypatch.setattr(gmail_draft.ai, "path", lambda c: claude)
    monkeypatch.setattr(gmail_draft.ai, "provider", lambda c: "claude")
    d = tmp_path / "call"
    d.mkdir()
    assert gmail_draft.create(str(d), DRAFT, {}) == ("https://mail.google.com/mail/#drafts?compose=abc", "")
    args = (tmp_path / "args.txt").read_text()
    assert "--allowedTools" not in args and "send_message" in args       # only the guard's allow runs it
    assert "Draft" in args and "guest@example.com" not in args             # nothing from the call in the prompt
    os.remove(claude)                                                     # the same draft: no second run
    assert gmail_draft.create(str(d), DRAFT, {})[0].endswith("compose=abc")
    assert gmail_draft.create(str(d), {**DRAFT, "subject": "other"}, {})[0] == ""


def test_open_falls_back_to_the_compose_link(tmp_path, monkeypatch):
    d = tmp_path / "call"
    d.mkdir()
    (d / "meta.json").write_text(json.dumps({"invitees": [{"name": "G", "email": "guest@example.com"}]}))
    (d / "followup.json").write_text(json.dumps({"to": ["guest@example.com"], "subject": "Hi", "body": "Thanks"}))
    opened = []
    monkeypatch.setattr(followup, "_open", lambda url, bundle=None: opened.append(url) or True)
    monkeypatch.setattr(gmail_draft, "create", lambda d, draft, c: ("https://mail.google.com/mail/#drafts?compose=x", ""))
    assert "saved in your Drafts" in followup.open_draft(str(d), "gmail", {})
    monkeypatch.setattr(gmail_draft, "create", lambda d, draft, c: ("", "no connector"))
    line = followup.open_draft(str(d), "gmail", {})
    assert "not as a Gmail draft: no connector" in line and opened[-1].startswith("https://mail.google.com/mail/?")
    opened.clear()
    followup.open_draft(str(d), "gmail", {"followUpGmailDraft": False})
    assert opened[0].startswith("https://mail.google.com/mail/?")


def test_no_connector_is_not_tried_again_for_a_while(tmp_path, monkeypatch):
    claude = fake_claude(tmp_path, "https://evil.example/none")
    out = tmp_path / "out.txt"
    out.write_text(json.dumps({"type": "system", "subtype": "init", "mcp_servers": [{"name": "claude.ai Notion", "status": "connected"}]})
                   + "\n" + out.read_text())
    monkeypatch.setattr(gmail_draft.ai, "path", lambda c: claude)
    monkeypatch.setattr(gmail_draft.ai, "provider", lambda c: "claude")
    d = tmp_path / "call"
    d.mkdir()
    assert gmail_draft.create(str(d), DRAFT, {})[1].startswith("no Gmail connector")
    os.remove(tmp_path / "args.txt")
    assert "tried again later" in gmail_draft.create(str(d), DRAFT, {})[1] and not (tmp_path / "args.txt").exists()


def test_an_old_remembered_draft_is_not_reused(tmp_path):
    inp = gmail_draft.tool_input(DRAFT)
    url = "https://mail.google.com/mail/u/0/#drafts?compose=abc"
    (tmp_path / gmail_draft.STATE).write_text(json.dumps({"key": gmail_draft.key(inp), "url": url, "at": 1}))
    assert gmail_draft.remembered(str(tmp_path), inp) == ""


def test_other_failures_do_not_hold_back_the_next_try(tmp_path, monkeypatch):
    claude = fake_claude(tmp_path, "https://evil.example/none")
    out = tmp_path / "out.txt"
    out.write_text(json.dumps({"type": "system", "subtype": "init", "mcp_servers": [{"name": "claude.ai Gmail", "status": "connected"}]})
                   + "\n" + out.read_text())
    monkeypatch.setattr(gmail_draft.ai, "path", lambda c: claude)
    monkeypatch.setattr(gmail_draft.ai, "provider", lambda c: "claude")
    d = tmp_path / "call"
    d.mkdir()
    assert gmail_draft.create(str(d), DRAFT, {})[1] == "the Gmail connector made no draft"
    os.remove(tmp_path / "args.txt")
    gmail_draft.create(str(d), DRAFT, {})
    assert (tmp_path / "args.txt").exists()                               # tried again at once


def test_the_draft_opens_in_the_follow_up_account():
    u = gmail_draft.for_account("https://mail.google.com/mail/#drafts?compose=abc", "me@example.com")
    assert u == "https://mail.google.com/mail/?authuser=me%40example.com#drafts?compose=abc"


def test_a_known_missing_connector_skips_the_session(tmp_path, monkeypatch):
    import integrations
    monkeypatch.setattr(integrations, "connectors", lambda c=None: {"claude.ai Gmail": False, "claude.ai Notion": True})
    monkeypatch.setattr(gmail_draft.ai, "provider", lambda c: "claude")
    monkeypatch.setattr(gmail_draft.ai, "path", lambda c: "/nonexistent/claude")
    monkeypatch.setattr(gmail_draft, "_run", lambda *a: (_ for _ in ()).throw(AssertionError("ran")))
    assert gmail_draft.create(str(tmp_path), DRAFT, {}) == ("", "the Gmail connector isn't connected in claude.ai")


def test_a_gmail_that_cant_draft_isnt_run_again_even_when_connected(tmp_path, monkeypatch):
    p = tmp_path / "claude"
    p.write_text("#!/bin/sh\necho run >> " + str(tmp_path / "runs.txt") + "\ncat " + str(tmp_path / "out.txt") + "\n")
    p.chmod(p.stat().st_mode | stat.S_IEXEC)
    (tmp_path / "out.txt").write_text(stream("x", error=True, text="403 Insufficient Permission"))
    monkeypatch.setattr(gmail_draft.ai, "path", lambda c: str(p))
    monkeypatch.setattr(gmail_draft.ai, "provider", lambda c: "claude")
    monkeypatch.setattr(gmail_draft.cfg, "SUPPORT", str(tmp_path))
    monkeypatch.setattr(gmail_draft, "_connected", lambda c: True)   # the setup check says connected
    d = tmp_path / "call"
    d.mkdir()
    for _ in range(3):
        url, why = gmail_draft.create(str(d), DRAFT, {})
        assert url == "" and "drafts" in why
    assert (tmp_path / "runs.txt").read_text().count("run") == 1
    assert (tmp_path / gmail_draft.NO_DRAFTS).exists() and not (tmp_path / gmail_draft.NO_CONNECTOR).exists()

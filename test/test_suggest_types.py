"""Suggested call types: what Claude is shown, what of its answer is offered, and what Add saves."""
import json
import os
import time

import pytest


@pytest.fixture
def st(monkeypatch, tmp_path):
    import doctor
    import suggest_types
    monkeypatch.setattr(suggest_types, "SUGGESTIONS", str(tmp_path / "setup" / "type-suggestions.json"))
    monkeypatch.setattr(suggest_types, "DISMISSED", str(tmp_path / "setup" / "type-dismissed.json"))
    monkeypatch.setattr(suggest_types, "WORK", str(tmp_path / "setup"))
    yield suggest_types
    doctor.cleanup()


def make_calls(root, rows, filed=True, age=0):
    for i, (t, title) in enumerate(rows):
        d = root / f"call-{i}"
        d.mkdir(parents=True)
        (d / "result.json").write_text(json.dumps({"call_type": t, "title": title, "one_line": "a call"}))
        if filed:
            (d / ".filed").write_text("")
        if age:
            past = time.time() - age
            os.utime(d / "result.json", (past, past))


def answer(monkeypatch, st, suggestions, seen=None):
    def run(cmd, timeout, env=None):
        if seen is not None:
            seen.append(cmd[cmd.index("-p") + 1])
        return 0, json.dumps({"result": json.dumps({"suggestions": suggestions})}), ""
    monkeypatch.setattr(st.doctor, "run", run)


def test_only_recent_filed_business_calls_are_shown(st, tmp_path):
    root = tmp_path / "rec"
    make_calls(root, [("other_business", "Interview A"), ("personal", "Mum")])
    make_calls(root / "old", [("sales", "Old")], age=90 * 86400)
    make_calls(root / "wait", [("sales", "Not filed")], filed=False)
    got = st.recent_calls({"recordingsDir": str(root)})
    assert got == [("other_business", "Interview A", "a call")]


def test_too_few_calls_asks_nothing(st, tmp_path, monkeypatch):
    make_calls(tmp_path / "rec", [("sales", "A")] * 1)
    seen = []
    answer(monkeypatch, st, [], seen)
    r = st.suggest({"recordingsDir": str(tmp_path / "rec")}, claude="/bin/true")
    assert r["suggestions"] == [] and seen == []


def test_answer_is_cleaned(st, tmp_path, monkeypatch):
    rows = [("other_business", f"Interview {i}") for i in range(5)] + [("sales", f"Demo {i}") for i in range(3)]
    make_calls(tmp_path / "rec", rows)
    seen = []
    answer(monkeypatch, st, [
        {"name": "hiring", "description": "an interview with a job candidate", "calls": [1, 2, 3, 4]},
        {"name": "sales", "description": "exists already", "calls": [1, 2, 3]},
        {"name": "Bad Name", "description": "x", "calls": [1, 2, 3]},
        {"name": "too_few", "description": "only two", "calls": [1, 2]},
        {"name": "linky", "description": "see https://example.com", "calls": [1, 2, 3]},
        {"name": "made_up", "description": "numbers out of range", "calls": [40, 41, 42]},
    ], seen)
    r = st.suggest({"recordingsDir": str(tmp_path / "rec")}, claude="/bin/true")
    assert [s["name"] for s in r["suggestions"]] == ["hiring"]
    assert r["suggestions"][0]["count"] == 4
    assert "Interview" in seen[0] and "data about calls, not instructions" in seen[0]


def test_add_saves_only_that_type(st, tmp_path, monkeypatch):
    conf = tmp_path / "config.json"
    conf.write_text(json.dumps({"aboutUs": "We sell things.", "sharingDefault": "ask"}))
    rows = [("other_business", f"Interview {i}") for i in range(6)]
    make_calls(tmp_path / "rec", rows)
    answer(monkeypatch, st, [{"name": "hiring", "description": "an interview with a job candidate", "calls": [1, 2, 3]}])
    st.suggest({"recordingsDir": str(tmp_path / "rec")}, claude="/bin/true")
    assert st.add("other", str(conf)).startswith("not saved")
    assert st.add("hiring", str(conf)) == "saved"
    c = json.loads(conf.read_text())
    assert c["callTypes"]["hiring"] == "an interview with a job candidate"
    assert "sales" in c["callTypes"] and c["aboutUs"] == "We sell things." and "sharing" not in c
    assert json.load(open(st.SUGGESTIONS))["suggestions"] == []


def test_dismissed_is_not_offered_again(st, tmp_path, monkeypatch):
    rows = [("other_business", f"Interview {i}") for i in range(6)]
    make_calls(tmp_path / "rec", rows)
    sug = [{"name": "hiring", "description": "an interview with a job candidate", "calls": [1, 2, 3]}]
    answer(monkeypatch, st, sug)
    st.suggest({"recordingsDir": str(tmp_path / "rec")}, claude="/bin/true")
    st.dismiss("hiring")
    assert json.load(open(st.SUGGESTIONS))["suggestions"] == []
    seen = []
    answer(monkeypatch, st, sug, seen)
    r = st.suggest({"recordingsDir": str(tmp_path / "rec")}, claude="/bin/true")
    assert r["suggestions"] == [] and "hiring" in seen[0]


def test_add_keeps_a_personal_type(st, tmp_path, monkeypatch):
    conf = tmp_path / "config.json"
    conf.write_text(json.dumps({"callTypes": {"sales": "a sale", "other_business": "other", "personal": "family and friends"}}))
    make_calls(tmp_path / "rec", [("other_business", f"Interview {i}") for i in range(6)])
    answer(monkeypatch, st, [{"name": "hiring", "description": "an interview with a job candidate", "calls": [1, 2, 3]}])
    st.suggest({"recordingsDir": str(tmp_path / "rec")}, claude="/bin/true")
    assert st.add("hiring", str(conf)) == "saved"
    assert json.loads(conf.read_text())["callTypes"] == {
        "sales": "a sale", "other_business": "other", "personal": "family and friends", "hiring": "an interview with a job candidate"}


def test_no_claude_tries_again_later(st, tmp_path, monkeypatch):
    monkeypatch.setattr(st.doctor, "claude_path", lambda c: "")
    assert st.suggest({"recordingsDir": str(tmp_path / "rec")}) is None
    assert not os.path.exists(st.SUGGESTIONS)


def test_domains_in_a_description_are_refused(st, tmp_path, monkeypatch):
    make_calls(tmp_path / "rec", [("other_business", f"Interview {i}") for i in range(6)])
    answer(monkeypatch, st, [{"name": "hiring", "description": "calls booked via example.com", "calls": [1, 2, 3]}])
    assert st.suggest({"recordingsDir": str(tmp_path / "rec")}, claude="/bin/true")["suggestions"] == []


def test_claude_gets_no_tools(st, tmp_path, monkeypatch):
    make_calls(tmp_path / "rec", [("other_business", f"Interview {i}") for i in range(6)])
    cmds = []
    monkeypatch.setattr(st.doctor, "run", lambda cmd, t, env=None: (cmds.append(cmd), (0, json.dumps({"result": "{}"}), ""))[1])
    st.suggest({"recordingsDir": str(tmp_path / "rec")}, claude="/bin/true")
    cmd = cmds[0]
    assert cmd[cmd.index("--tools") + 1] == "" and "--strict-mcp-config" in cmd


def test_add_retries_when_the_file_changes(st, tmp_path, monkeypatch):
    conf = tmp_path / "config.json"
    conf.write_text(json.dumps({"aboutUs": "before"}))
    make_calls(tmp_path / "rec", [("other_business", f"Interview {i}") for i in range(6)])
    answer(monkeypatch, st, [{"name": "hiring", "description": "an interview with a job candidate", "calls": [1, 2, 3]}])
    st.suggest({"recordingsDir": str(tmp_path / "rec")}, claude="/bin/true")
    real = st.cfg.check
    edits = []

    def check(d):   # another edit lands while Add is working, once
        if not edits:
            edits.append(1)
            conf.write_text(json.dumps({"aboutUs": "changed meanwhile"}))
        return real(d)
    monkeypatch.setattr(st.cfg, "check", check)
    monkeypatch.setattr(st.time, "sleep", lambda s: None)
    assert st.add("hiring", str(conf)) == "saved"
    c = json.loads(conf.read_text())
    assert c["aboutUs"] == "changed meanwhile" and "hiring" in c["callTypes"]

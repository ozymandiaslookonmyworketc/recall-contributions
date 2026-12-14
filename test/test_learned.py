"""learned.py: what the app has learned on this Mac, shown in one place, and forgotten part by part."""
import json
import os

import pytest

from conftest import SUPPORT, run_py


@pytest.fixture
def ln(clean_support, write_config, tmp_path, monkeypatch):
    import learned
    import speakers
    monkeypatch.setattr(speakers, "PEER_VOICES", str(tmp_path / "peer-voices.json"))
    monkeypatch.setattr(speakers, "VOICES", str(tmp_path / "voices.json"))
    monkeypatch.setattr(speakers, "LEARNED", str(tmp_path / "learned-voices.json"))
    write_config({"ownerName": "Alex Stone"})
    return learned


def test_nothing_learned_yet(ln):
    s = ln.show()
    assert s == {"ownerVoice": "", "ownerVoiceHeard": 0, "ownerVoiceShared": False, "voices": [], "typeHints": {"people": 0, "companies": 0, "calls": 0},
                 "emailStyle": {"learned": False, "people": 0}}


def test_voices_by_name_with_where_they_came_from_never_the_prints(ln, tmp_path):
    (tmp_path / "voices.json").write_text(json.dumps({"__owner__": {"print": [0.1, 0.2], "auto": True}}))
    (tmp_path / "learned-voices.json").write_text(json.dumps(
        {"people": {"danalevi": {"name": "Dana Levi", "prints": [[0.3]]}, "bad": {"name": ""}, "x": "junk"}}))
    (tmp_path / "peer-voices.json").write_text(json.dumps(
        {"samcohen": {"name": "Sam Cohen", "prints": [[0.5]]}, "danalevi": {"name": "DANA LEVI", "prints": [[0.6]]}}))
    s = ln.show()
    assert s["ownerVoice"] == "auto"
    # Known from a teammate's page too: listed as the teammate's (it comes back while they share it).
    assert s["voices"] == [{"name": "DANA LEVI", "from": "teammate"}, {"name": "Sam Cohen", "from": "teammate"}]
    (tmp_path / "peer-voices.json").write_text(json.dumps({"samcohen": {"name": "Sam Cohen", "prints": [[0.5]]}}))
    assert ln.show()["voices"] == [{"name": "Dana Levi", "from": "calls"}, {"name": "Sam Cohen", "from": "teammate"}]
    assert "print" not in json.dumps(s["voices"])


def test_voices_heard_once_are_listed_and_can_be_forgotten(ln, tmp_path):
    import speakers
    (tmp_path / "learned-voices.json").write_text(json.dumps(
        {"people": {}, "candidates": {"sampark": [{"name": "Sam Park", "print": [0.4], "day": "2026-12-01", "at": 1}], "junk": "x"},
         "owner": [{"print": [0.2], "day": "2026-12-01"}]}))
    s = ln.show()
    assert s["voices"] == [{"name": "Sam Park", "from": "heard"}] and s["ownerVoice"] == "" and s["ownerVoiceHeard"] == 1
    assert "print" not in json.dumps(s)
    ln.main(["learned.py", "forget-voice", "Sam Park"])
    ln.main(["learned.py", "forget-owner-voice"])
    s = ln.show()
    assert s["voices"] == [] and s["ownerVoiceHeard"] == 0
    assert "print" not in json.dumps(speakers._learned())


def test_says_when_the_owners_print_goes_to_the_team(ln, tmp_path, write_config, monkeypatch):
    import speakers
    monkeypatch.setattr(speakers, "my_lines", lambda c=None: [] if c.get("shareVoicePrint") is False else ["a line"])
    (tmp_path / "voices.json").write_text(json.dumps({"__owner__": {"print": [0.1], "made": "2026-12-01"}}))
    assert ln.show()["ownerVoiceShared"] is False                      # no team database: nowhere to go
    write_config({"ownerName": "Alex Stone", "notionCallsURL": "https://www.notion.so/team/" + "a" * 32})
    assert ln.show()["ownerVoiceShared"] is True
    write_config({"ownerName": "Alex Stone", "notionCallsURL": "https://www.notion.so/team/" + "a" * 32, "shareVoicePrint": False})
    assert ln.show()["ownerVoiceShared"] is False


def test_an_enrolled_owner_print_is_said_so(ln, tmp_path):
    (tmp_path / "voices.json").write_text(json.dumps({"__owner__": {"print": [0.1], "made": "2026-12-01"}}))
    assert ln.show()["ownerVoice"] == "enrolled"


def test_type_hints_counted_by_people_companies_and_calls(ln):
    import type_hints
    with open(type_hints.path(), "w") as f:
        json.dump({"dana@fund.com": {"investor": {"calls": ["a", "b"], "last": "2026-12-01"}},
                   "@fund.com": {"investor": {"calls": ["a", "b"], "last": "2026-12-01"}},
                   "+972525551234": {"partner": {"calls": ["c"], "last": "2026-12-02"}}}, f)
    assert ln.show()["typeHints"] == {"people": 2, "companies": 1, "calls": 3}
    ln.forget_type_hints()
    assert not os.path.exists(type_hints.path())
    ln.forget_type_hints()   # nothing there: fine
    assert ln.show()["typeHints"]["people"] == 0


def test_email_style_counted_not_shown(ln):
    with open(os.path.join(SUPPORT, "email-style.json"), "w") as f:
        json.dump({"card": "Short and warm. Signs off with Best.", "people": {"dana@fund.com": "Hebrew, casual"}}, f)
    assert ln.show()["emailStyle"]["learned"] is True


def test_forget_a_voice_is_never_learned_again(ln, tmp_path):
    import speakers
    (tmp_path / "learned-voices.json").write_text(json.dumps({"people": {"danalevi": {"name": "Dana Levi", "prints": [[0.3]]}}}))
    ln.main(["learned.py", "forget-voice", "Dana Levi"])
    store = speakers._learned()
    assert "danalevi" not in (store.get("people") or {})
    assert "danalevi" in store["refused"]
    assert ln.show()["voices"] == []


def test_forget_the_owners_automatic_print(ln, tmp_path):
    (tmp_path / "voices.json").write_text(json.dumps({"__owner__": {"print": [0.1, 0.2], "auto": True}}))
    (tmp_path / "learned-voices.json").write_text(json.dumps({"owner_refused": [{"print": [0.1, 0.2], "at": 1}]}))
    ln.main(["learned.py", "forget-owner-voice"])
    assert ln.show()["ownerVoice"] == ""
    # Really gone: no print of the owner's is left in either file, only the mark not to learn it again.
    left = (tmp_path / "voices.json").read_text() + (tmp_path / "learned-voices.json").read_text()
    assert "print" not in left and "0.1" not in left and "owner_off" in left


def test_command_line(clean_support, write_config):
    write_config({"ownerName": "Alex Stone"})
    code, out, _ = run_py("learned.py", "show")
    assert code == 0 and json.loads(out)["voices"] == []
    for bad in ("  ", "!!!", "x" * 201):
        code, _, _ = run_py("learned.py", "forget-voice", bad)
        assert code != 0
    code, _, _ = run_py("learned.py", "nonsense")
    assert code != 0

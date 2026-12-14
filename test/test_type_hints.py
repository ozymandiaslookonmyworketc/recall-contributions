"""The owner's corrections are remembered as a hint for later calls with the same people, never a rule."""
import json
import os

import pytest

from conftest import PIPELINE

TEAM = "https://www.notion.so/team/Calls-" + "1a" * 16
PRIV = "https://www.notion.so/me/Private-" + "3c" * 16


def mk(tmp_path, name, invitees=(), contact=None):
    d = tmp_path / name
    d.mkdir()
    m = {"ownerName": "Alex", "startedAt": "2026-12-07T13:00:00+02:00", "title": "Call",
         "invitees": [{"name": n, "email": e} for n, e in invitees]}
    if contact:
        m["contact"] = contact
    (d / "meta.json").write_text(json.dumps(m))
    (d / ".recorded").touch()
    return str(d)


@pytest.fixture
def th():
    import type_hints
    return type_hints


@pytest.fixture
def conf(write_config):
    return write_config({"ownerName": "Alex", "notionCallsURL": TEAM, "privateNotionURL": PRIV})


def test_keys_are_people_and_company_domains_not_public_mail(th, tmp_path):
    d = mk(tmp_path, "a", [("Dana", "Dana@Fund.com"), ("Bo", "bo@gmail.com"), ("x", "not an email")],
           {"emails": ["dana@fund.com"], "phones": ["+972 (52) 555-1234", "12"]})
    assert th.keys(d) == ["dana@fund.com", "bo@gmail.com", "+972525551234", "@fund.com"]


def test_learn_and_lines(th, conf, tmp_path):
    th.learn(mk(tmp_path, "a", [("Dana", "dana@fund.com")]), "investor")
    th.learn(mk(tmp_path, "a2", [("Dana", "dana@fund.com")]), "investor")
    b = mk(tmp_path, "b", [("Dana", "dana@fund.com"), ("Eli", "eli@fund.com")])
    ls = th.lines(b, conf, {"investor", "sales"})
    assert len(ls) == 2
    assert ls[0].startswith("Alex set 2 earlier calls with dana@fund.com to `investor` (last on ")
    assert "people from fund.com" in ls[1]
    # A type that no longer exists is left out.
    assert th.lines(b, conf, {"sales"}) == []


def test_a_domain_with_mixed_types_says_nothing(th, conf, tmp_path):
    # The owner's own company is on calls of every kind: its domain drops out by itself.
    th.learn(mk(tmp_path, "a", [("Kim", "kim@us.com")]), "investor")
    th.learn(mk(tmp_path, "b", [("Lee", "lee@us.com")]), "sales")
    c = mk(tmp_path, "c", [("Max", "max@us.com")])
    assert th.lines(c, conf, {"investor", "sales"}) == []


def test_a_broken_file_is_no_hint(th, conf, tmp_path):
    with open(th.path(), "w") as f:
        f.write("[not a dict")
    d = mk(tmp_path, "a", [("Dana", "dana@fund.com")])
    assert th.lines(d, conf, None) == []
    th.learn(d, "sales")
    assert th.lines(mk(tmp_path, "b", [("Dana", "dana@fund.com")]), conf, None)[0].startswith("Alex set 1 earlier call with")


def test_prompt_carries_the_hint_as_one_input_only(th, conf, tmp_path):
    import build_prompt
    th.learn(mk(tmp_path, "a", [("Dana", "dana@fund.com")]), "investor")
    d = mk(tmp_path, "b", [("Dana", "dana@fund.com")])
    out = build_prompt.build(open(os.path.join(PIPELINE, "prompt.md")).read(), d)
    assert "Past corrections by Alex" in out and "with dana@fund.com to `investor`" in out
    assert "a personal career chat with an investor is `personal`" in out
    # The owner's own type for this call wins outright: no hint then.
    (tmp_path / "b" / ".call-type").write_text("sales\n")
    assert "Past corrections" not in build_prompt.build(open(os.path.join(PIPELINE, "prompt.md")).read(), d)


def test_changing_a_type_teaches_it(th, conf, tmp_path):
    import refile
    d = mk(tmp_path, "a", [("Dana", "dana@fund.com")])
    with open(os.path.join(d, "result.json"), "w") as f:
        json.dump({"filed": False, "local": True, "call_type": "sales"}, f)
    open(os.path.join(d, ".filed"), "w").close()
    assert refile.run(conf, d, "investor") == refile.EXIT_FILE_AGAIN
    h = json.load(open(th.path()))
    assert h["dana@fund.com"]["investor"]["calls"] == ["a"] and "@fund.com" in h


def test_changing_one_call_back_and_forth_counts_once_for_its_last_type(th, conf, tmp_path):
    a = mk(tmp_path, "a", [("Dana", "dana@fund.com")])
    for t in ("investor", "sales", "investor"):
        th.learn(a, t)
    other = mk(tmp_path, "b", [("Dana", "dana@fund.com")])
    assert th.lines(other, conf, None) == [l for l in th.lines(other, conf, None) if "`investor`" in l]
    assert th.lines(other, conf, None)[0].startswith("Alex set 1 earlier call with dana@fund.com to `investor`")
    assert th.lines(a, conf, None) == []   # its own choice isn't an earlier call


def test_a_team_or_private_change_alone_teaches_nothing(th, conf, tmp_path):
    import refile
    d = mk(tmp_path, "a", [("Dana", "dana@fund.com")])
    with open(os.path.join(d, "result.json"), "w") as f:
        json.dump({"filed": False, "local": True, "call_type": "sales"}, f)
    open(os.path.join(d, ".filed"), "w").close()
    assert refile.run(conf, d, "sales", "private") == refile.EXIT_FILE_AGAIN
    assert not os.path.exists(th.path())


def test_odd_addresses_are_not_kept(th, tmp_path):
    d = mk(tmp_path, "a", [("x", "a`b@fund.com"), ("y", "ok@fund.com")])
    assert th.keys(d) == ["ok@fund.com", "@fund.com"]

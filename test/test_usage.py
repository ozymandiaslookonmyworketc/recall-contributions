"""usage.py: each AI run's tokens kept in the call's usage.jsonl, and added up for Home and the review page."""
import json
import os
import subprocess
import sys

from conftest import PIPELINE

import codex_shim
import usage


CLAUDE_RESULT = {"type": "result", "result": "done", "total_cost_usd": 0.42,
                 "usage": {"input_tokens": 5, "output_tokens": 7},
                 # modelUsage has every model the run used (a Haiku helper too): it wins over usage.
                 "modelUsage": {"claude-sonnet": {"inputTokens": 100, "outputTokens": 50, "cacheReadInputTokens": 1000,
                                                  "cacheCreationInputTokens": 200, "costUSD": 0.4},
                                "claude-haiku": {"inputTokens": 10, "outputTokens": 5, "costUSD": 0.02}}}


def test_a_claude_code_result_counts_every_model():
    e = usage.from_result(CLAUDE_RESULT, "/usr/local/bin/claude")
    assert e == {"input": 110, "output": 55, "cache_read": 1000, "cache_write": 200, "cost": 0.42, "ai": "claude"}


def test_usage_alone_and_no_cost():
    e = usage.from_result({"type": "result", "usage": {"input_tokens": 3, "output_tokens": 4}}, "/x/codex-claude")
    assert e["input"] == 3 and e["output"] == 4 and e["cost"] is None and e["ai"] == "openai"


def test_nothing_said_is_nothing_counted():
    assert usage.from_result({"type": "result", "result": "x"}) is None
    assert usage.from_result({"type": "result", "usage": {"input_tokens": True, "output_tokens": -4}}) is None
    assert usage.from_output("plain text answer") is None
    # A model's answer that is JSON itself is not a run's result.
    assert usage.from_output('{"usage": {"input_tokens": 9}}') is None


def test_stream_json_reads_the_result_line():
    out = "\n".join([json.dumps({"type": "system", "subtype": "init"}), json.dumps(CLAUDE_RESULT)])
    assert usage.from_output(out)["output"] == 55


def test_result_text():
    assert usage.result_text(json.dumps(CLAUDE_RESULT)) == ("done", False)
    assert usage.result_text(json.dumps({"type": "result", "is_error": True, "result": "API Error"})) == ("API Error", True)
    assert usage.result_text("  hello \n") == ("hello", False)
    assert usage.result_text('{"people": []}') == ('{"people": []}', False)
    # A warning line before it: still the result's answer, never the raw JSON.
    assert usage.result_text("warning: x\n" + json.dumps(CLAUDE_RESULT)) == ("done", False)
    # No answer at all (it ran out of turns): failed, and said in words.
    out = json.dumps({"type": "result", "subtype": "error_max_turns"})
    assert usage.result_text(out) == ("", True) and usage.run_error(out) == "error_max_turns"


def test_numbers_that_are_no_real_run_are_not_counted():
    e = usage.from_output('{"type": "result", "total_cost_usd": 1e400, "usage": {"input_tokens": 1e400, "output_tokens": 5, "cache_read_input_tokens": 1e13}}')
    assert e["cost"] is None and e["input"] == 0 and e["cache_read"] == usage.CAP and e["output"] == 5


def test_record_and_summary(tmp_path):
    d = str(tmp_path)
    assert usage.record_output(d, "explain", json.dumps(CLAUDE_RESULT))
    assert usage.record(d, "follow-up", {"input": 10, "output": 1, "cost": None, "ai": "openai"})
    assert not usage.record(d, "made-up step", {"input": 1})
    assert not usage.record(d, "brief", None)
    s = usage.summary(d)
    assert s["tokens"] == 1365 + 11 and s["runs"] == 2
    assert s["cost"] == 0.42 and s["cost_unknown"]
    assert [x["step"] for x in s["steps"]] == ["explain", "follow-up"]
    assert usage.label(s) == "1.4k tokens"   # no dollars: the owner's own sign-in, not an API bill
    assert "Explain that: 1.4k" in usage.help_text(s) and "$" not in usage.help_text(s)
    assert oct(os.stat(tmp_path / "usage.jsonl").st_mode & 0o777) == "0o600"


def test_never_through_a_link(tmp_path):
    other = tmp_path / "elsewhere"
    other.write_text("")
    (tmp_path / "usage.jsonl").symlink_to(other)
    assert not usage.record_output(str(tmp_path), "brief", json.dumps(CLAUDE_RESULT))
    assert other.read_text() == "" and usage.summary(str(tmp_path))["tokens"] == 0


def test_a_call_filed_before_still_shows_its_sessions(tmp_path):
    (tmp_path / "claude_output.json").write_text(json.dumps(CLAUDE_RESULT))
    (tmp_path / "analysis_output.json").write_text(json.dumps({"type": "result", "total_cost_usd": 1.0,
                                                               "usage": {"input_tokens": 1, "output_tokens": 1}}))
    usage.record_output(str(tmp_path), "explain", json.dumps(CLAUDE_RESULT))
    s = usage.summary(str(tmp_path))
    assert [x["step"] for x in s["steps"]] == ["explain", "analysis", "filing"] and round(s["cost"], 2) == 1.84
    # Once usage.jsonl has a session, its output file is not counted again (each step on its own).
    usage.record_output(str(tmp_path), "filing", json.dumps(CLAUDE_RESULT))
    assert usage.summary(str(tmp_path))["runs"] == 3


def test_a_call_in_parts_adds_up_its_parts(tmp_path):
    head, part = tmp_path / "2026-01-02_1030_meet", tmp_path / "2026-01-02_1050_meet"
    head.mkdir()
    part.mkdir()
    (head / "meta.json").write_text(json.dumps({"parts": [part.name, part.name, head.name, "../x", "/etc"]}))
    usage.record_output(str(head), "filing", json.dumps(CLAUDE_RESULT))
    usage.record_output(str(part), "summarize", json.dumps(CLAUDE_RESULT))
    assert usage.summary(str(head))["runs"] == 2


def test_short():
    assert [usage.short(n) for n in (999, 1234, 12345, 1_234_567)] == ["999", "1.2k", "12k", "1.2M"]


def test_cli(tmp_path):
    out = tmp_path / "o.json"
    out.write_text(json.dumps(CLAUDE_RESULT))
    r = subprocess.run([sys.executable, os.path.join(PIPELINE, "usage.py"), "add", str(tmp_path), "filing", str(out)])
    assert r.returncode == 0
    r = subprocess.run([sys.executable, os.path.join(PIPELINE, "usage.py"), "summary", str(tmp_path)],
                       capture_output=True, text=True)
    assert json.loads(r.stdout)["tokens"] == 1365


def test_codex_turns_are_added_up_in_claude_codes_words():
    out = "\n".join(json.dumps(x) for x in [
        {"type": "thread.started", "thread_id": "t"},
        {"type": "turn.completed", "usage": {"input_tokens": 1000, "cached_input_tokens": 800, "output_tokens": 50}},
        {"type": "turn.completed", "usage": {"input_tokens": 500, "cached_input_tokens": 0, "output_tokens": 10}},
    ])
    u = codex_shim.run_usage(out)
    assert u == {"input_tokens": 700, "cache_read_input_tokens": 800, "output_tokens": 60}
    r = codex_shim.stream_result("ok", False, [], "t", u)
    e = usage.from_result(r)
    assert e["ai"] == "openai" and e["cost"] is None and e["input"] + e["cache_read"] + e["output"] == 1560
    assert codex_shim.run_usage("not json") is None
    assert "usage" not in codex_shim.stream_result("ok", False, [], "t")


def test_review_page_shows_the_count(tmp_path):
    d = tmp_path / "2026-01-02_1030_meet"
    d.mkdir()
    (d / "meta.json").write_text(json.dumps({"title": "Meet", "startedAt": "2026-01-02T10:30:00"}))
    (d / "transcript.md").write_text("Alex: hi\n")
    usage.record_output(str(d), "filing", json.dumps(CLAUDE_RESULT))
    subprocess.run([sys.executable, os.path.join(PIPELINE, "review.py"), str(d)], check=True, capture_output=True)
    page = (d / "review.html").read_text()
    assert 'id="tokens"' in page and "1.4k tokens" in page and "$0.42" not in page and "Filing: 1.4k" in page

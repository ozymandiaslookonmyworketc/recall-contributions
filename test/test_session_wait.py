"""session_wait.py: the Read hook that holds a read of a file the other session hasn't written yet."""
import json
import os
import subprocess
import sys
import threading
import time

import pytest

from conftest import PIPELINE


@pytest.fixture
def call(tmp_path, monkeypatch):
    d = tmp_path / "call"
    (d / "analysis").mkdir(parents=True)
    a = tmp_path / "analysis.state"
    monkeypatch.setenv("CALLREC_CALL_DIR", str(d))
    monkeypatch.setenv("CALLREC_ANALYSIS_STATE", str(a))
    monkeypatch.setenv("CALLREC_FAST_POLL", "1")   # looks every 0.1s, so a 0.8s wait is seen as one
    return d, a


def run(path, timeout=30):
    """(seconds, stdout) of one hook run, the way Claude Code runs it."""
    t = time.time()
    p = subprocess.run([sys.executable, os.path.join(PIPELINE, "session_wait.py")], capture_output=True, text=True, timeout=timeout,
                       input=json.dumps({"hook_event_name": "PreToolUse", "tool_name": "Read", "tool_input": {"file_path": str(path)}}))
    assert p.returncode == 0
    return time.time() - t, p.stdout


def later(seconds, fn):
    threading.Timer(seconds, fn).start()


def test_holds_until_written(call):
    d, a = call
    a.write_text(f"running {time.time()}")
    later(0.8, lambda: (d / "analysis" / "done.json").write_text("{}"))
    took, out = run(d / "analysis" / "done.json")
    assert 0.6 < took < 10 and out == ""


def test_returns_when_writer_ends(call):
    d, a = call
    a.write_text(f"running {time.time()}")
    later(0.8, lambda: a.write_text("ended 1"))
    took, out = run(d / "analysis" / "speakers.json")
    assert 0.6 < took < 10 and out == ""


def test_call_json_is_never_held(call, monkeypatch):
    """The analysis session may not read call.json (the filing session writes it), so a read of it
    is not held either: the settings refuse it at once."""
    d, a = call
    a.write_text(f"running {time.time()}")
    monkeypatch.setenv("CALLREC_ROLE", "analysis")
    took, out = run(d / "call.json")
    assert took < 1.5 and out == ""


def test_refuses_after_one_hold_then_gives_up_at_the_limit(call, monkeypatch):
    d, a = call
    monkeypatch.setenv("CALLREC_WAIT_SECONDS", "1")
    a.write_text(f"running {time.time()}")
    took, out = run(d / "analysis" / "done.json")
    r = json.loads(out)["hookSpecificOutput"]
    assert r["permissionDecision"] == "deny" and "again" in r["permissionDecisionReason"] and took < 5
    a.write_text(f"running {time.time() - 2000}")   # past the whole limit: let the read fail
    took, out = run(d / "analysis" / "done.json")
    assert out == "" and took < 1.5


@pytest.mark.parametrize("path", ["transcript.md", "summary.md", "frames/00-10.jpg", "analysis/sub/x.md", "/etc/hosts"])
def test_other_reads_pass(call, path):
    d, a = call
    a.write_text(f"running {time.time()}")
    took, out = run(path if path.startswith("/") else d / path)
    assert took < 1.5 and out == ""


def test_relative_and_dotted_paths_are_the_same_file(call):
    d, a = call
    a.write_text(f"running {time.time()}")
    later(0.8, lambda: a.write_text("ended 0"))
    took, _ = run(d / "frames" / ".." / "analysis" / "done.json")
    assert took > 0.6


def test_nothing_held_without_state(call, monkeypatch):
    d, _ = call
    monkeypatch.delenv("CALLREC_ANALYSIS_STATE")
    took, _ = run(d / "analysis" / "done.json")
    assert took < 1.5


def test_bad_input_passes():
    p = subprocess.run([sys.executable, os.path.join(PIPELINE, "session_wait.py")], input="not json", capture_output=True, text=True, timeout=10)
    assert p.returncode == 0 and p.stdout == ""


def test_any_analysis_file_is_held(call):
    d, a = call
    a.write_text(f"running {time.time()}")
    later(0.8, lambda: (d / "analysis" / "summary.md").write_text("x"))
    took, _ = run(d / "analysis" / "summary.md")
    assert took > 0.6
    took, _ = run(d / "analysis" / "summary.md")   # there now: no wait
    assert took < 1.5


def test_a_session_is_never_held_on_its_own_files(call, monkeypatch):
    """The analysis session reading an analysis/ file it hasn't written yet (or the filing session
    reading call.json before writing it) must not wait on itself."""
    d, a = call
    a.write_text(f"running {time.time()}")
    monkeypatch.setenv("CALLREC_ROLE", "analysis")
    took, _ = run(d / "analysis" / "feedback.md")
    assert took < 1.5
    monkeypatch.setenv("CALLREC_ROLE", "filing")
    took, _ = run(d / "call.json")
    assert took < 1.5
    monkeypatch.setenv("CALLREC_WAIT_SECONDS", "1")
    _, out = run(d / "analysis" / "speakers.json")   # the other session's file is still held
    assert "deny" in out

"""Shared test setup. Every test runs with HOME in a fresh temporary folder, so nothing here can
read or change the real ~/Library/Application Support/CallRecorder, and nothing talks to Notion,
Claude or the network.

Run:  "$HOME/Library/Application Support/CallRecorder/venv/bin/python" -m pytest test -q
(pytest itself need not be in that venv: put it on PYTHONPATH from a scratch install.)
Add `-n auto` (pytest-xdist) to run them in parallel, as CI does: every test is safe to.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

import pytest

HERE = os.path.dirname(os.path.abspath(__file__))
PIPELINE = os.path.join(os.path.dirname(HERE), "pipeline")

# Before any pipeline module is imported: they work out the support folder from HOME at import.
FAKE_HOME = tempfile.mkdtemp(prefix="callrec-test-home-")
os.environ["HOME"] = FAKE_HOME
for k in list(os.environ):
    if k.startswith("CALLREC_"):
        del os.environ[k]
os.environ["CALLREC_HW_UUID"] = "00000000-0000-4000-8000-000000000001"
sys.path.insert(0, PIPELINE)
SUPPORT = os.path.join(FAKE_HOME, "Library", "Application Support", "CallRecorder")


@pytest.fixture(autouse=True)
def clean_support(monkeypatch):
    """A fresh, empty support folder for every test."""
    shutil.rmtree(SUPPORT, ignore_errors=True)
    os.makedirs(SUPPORT, mode=0o700)
    import cfg
    monkeypatch.setattr(cfg, "_hw", None)
    monkeypatch.setenv("HOME", FAKE_HOME)
    for k in list(os.environ):
        if k.startswith("CALLREC_") and k != "CALLREC_HW_UUID":
            monkeypatch.delenv(k)
    monkeypatch.setenv("CALLREC_HW_UUID", "00000000-0000-4000-8000-000000000001")
    # The voice-activity detector is off unless a test turns it on: the synthetic tones most tests
    # use are not voices, and CI has no torch.
    import vad
    monkeypatch.setattr(vad, "speech_regions", lambda audio: None)
    yield SUPPORT


@pytest.fixture
def write_config():
    """Write config.json in the support folder (what cfg.load() reads)."""
    def w(c):
        with open(os.path.join(SUPPORT, "config.json"), "w") as f:
            json.dump(c, f)
        return c
    return w


def run_py(script, *args, stdin="", env=None):
    """Run a pipeline script with this Python; (exit code, stdout, stderr)."""
    e = dict(os.environ)
    e.update(env or {})
    p = subprocess.run([sys.executable, os.path.join(PIPELINE, script), *args], input=stdin,
                       capture_output=True, text=True, env=e, timeout=60)
    return p.returncode, p.stdout, p.stderr


def pytest_sessionfinish(session, exitstatus):
    shutil.rmtree(FAKE_HOME, ignore_errors=True)

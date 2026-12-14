"""ai.py's one way to run "claude" headless: signed-out words, the no-tools flags, the deny list."""
import json
import os
import re

import pytest

from conftest import PIPELINE, run_py

import ai
import session_settings


@pytest.mark.parametrize("text", [
    "Not logged in · Please run /login",
    "Invalid API key · Please run /login",
    'API Error: 401 {"type":"error","error":{"type":"authentication_error","message":"OAuth token has expired."}}',
    "OAuth token has expired. Please obtain a new token or refresh your existing token.",
    "Your credentials could not be refreshed. Sign in again.",
    "Error: run claude auth login",
    "Authentication failed: please sign in",
    "HTTP 401 Unauthorized",
    '"status": 401',
])
def test_signed_out(text):
    assert ai.signed_out(text)


@pytest.mark.parametrize("text", [
    "request_id req_401abc failed",
    "listening on port 4010",
    "the call lasted 401 seconds",
    "Notion returned an error: rate limited",
    "We talked about SSO authentication and the https://example.com/login page",
    "claude.ai Gmail: https://gmail.mcp.claude.com/mcp - ! Needs authentication",
    # Round 3 L8: what a call can be about.
    "users must sign in again after the session expired",
    "they got error 401 from the API",
    "the token expired issue",
    "run codex auth login",
    "We saw Authentication failed in the logs",
    "",
])
def test_not_signed_out(text):
    """A 401 counts only as an HTTP status: never any three digits in a request id, a port or a count."""
    assert not ai.signed_out(text)


def test_signed_out_command_reads_stderr_and_only_a_json_result(tmp_path):
    err, out = tmp_path / "stderr", tmp_path / "out.json"
    err.write_text("")
    out.write_text(json.dumps({"session_id": "a401b", "result": "done", "tools": ["/login"]}))
    assert run_py("ai.py", "signed-out", str(err), str(out))[0] == 1
    out.write_text(json.dumps({"result": "API Error: 401 unauthorized"}))
    assert run_py("ai.py", "signed-out", str(err), str(out))[0] == 0
    err.write_text("OAuth token has expired")
    assert run_py("ai.py", "signed-out", str(err), str(tmp_path / "missing"))[0] == 0
    # A session's report that quotes a call about signing in is not the CLI signed out.
    err.write_text("")
    out.write_text(json.dumps({"is_error": False, "result": "Filed. They hit Not logged in errors after the OAuth token has expired."}))
    assert run_py("ai.py", "signed-out", str(err), str(out))[0] == 1
    out.write_text(json.dumps({"is_error": True, "result": "Not logged in · Please run /login"}))
    assert run_py("ai.py", "signed-out", str(err), str(out))[0] == 0


def test_words():
    assert ai.words("/usr/local/bin/claude") == ("Claude", "Claude Code")
    assert ai.words(os.path.join(PIPELINE, "codex-claude")) == ("Codex", "Codex")
    assert ai.signed_out_message("/x/codex-claude").startswith("Codex is signed out")


def test_no_tools_is_what_process_sh_gives_the_analysis_session():
    sh = open(os.path.join(PIPELINE, "process.sh")).read()
    m = re.search(r"CALLREC_ROLE=analysis (\w+)=(\w+) .*?--tools \"\$ATOOLS\" (.*?) \\", sh, re.S)
    assert m and {m.group(1): m.group(2)} == ai.NO_MCP_ENV
    assert m.group(3) == " ".join(ai.NO_MCP).replace('{"mcpServers":{}}', "'{\"mcpServers\":{}}'")
    assert ai.no_tools() == ["--tools", "", *ai.NO_MCP]


def test_analysis_files_are_the_ones_process_sh_copies():
    sh = open(os.path.join(PIPELINE, "process.sh")).read()
    m = re.search(r"for f in ([\w. ]+); do\n\s+s=\"\$DIR/analysis/\$f\"", sh)
    assert m and tuple(m.group(1).split()) == session_settings.ANALYSIS_FILES


def test_lookup_only_denies_every_builtin():
    s = session_settings.lookup_only(["mcp__crm__search_people"], deny=["mcp__x__delete"], keep=("WebSearch",))
    assert s["permissions"]["allow"] == ["mcp__crm__search_people"]
    deny = s["permissions"]["deny"]
    assert "WebSearch" not in deny and "mcp__x__delete" in deny and "hooks" not in s
    for t in ("Bash", "Read", "Edit", "Write", "MultiEdit", "Glob", "Grep", "LS", "WebFetch", "Task", "Agent",
              "NotebookEdit", "TodoWrite", "Skill", "SlashCommand", "KillShell", "BashOutput"):
        assert t in deny
    # The filing and analysis sessions keep their file tools.
    assert not {"Read", "Edit", "Write", "Glob", "Grep"} & set(session_settings.DENY_TOOLS)


def test_the_app_and_the_pipeline_look_for_the_ai_in_the_same_places():
    """Which AI is used is decided in the app (AI.swift) and here (ai.py, codex_shim.py): the fixed
    places each looks for Claude Code and Codex are the same, in the same order (the pipeline also
    looks on PATH first, which the app, started by launchd with a short PATH, can't)."""
    root = os.path.dirname(PIPELINE)
    swift = open(os.path.join(root, "Sources", "CallRecorder", "AI.swift"), encoding="utf-8").read()
    python = "".join(open(os.path.join(PIPELINE, f), encoding="utf-8").read() for f in ("ai.py", "codex_shim.py"))
    for cli in ("claude", "codex"):
        app = [m.replace("\\(home)", "~") for m in re.findall(r'"((?:\\\(home\)|/)[\w./-]*/%s)"' % cli, swift)]
        pipe = re.findall(r'"(~?/[\w./-]*/%s)"' % cli, python)
        assert len(app) >= 4 and app == pipe, (cli, app, pipe)

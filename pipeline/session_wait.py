#!/usr/bin/env python3
"""PreToolUse hook on Read for the two sessions that file one call (process.sh starts both).

The filing session (Notion, calendar) and the analysis session (transcript, frames, coaching)
run at the same time and hand each other a few files. A headless session can't sleep, so when it
reads one of those files before the other session has written it, this hook holds the read:

  analysis/<any file>                          written by the analysis session (CALLREC_ANALYSIS_STATE)

(The analysis session never waits on the filing session: it may read only what the recorder
wrote, never call.json or any other file the filing session writes.)

It returns as soon as the file is there, or the session that writes it has ended (the state file
process.sh keeps says "ended"), or this session's claude is gone. A read is held for at most
WAIT_SECONDS; if the writer is still running then, the read is refused with "read it again", up
to a total limit (LIMITS, or CALLREC_WAIT_LIMIT_ANALYSIS) in seconds from when the writer started. After that the read goes
ahead, fails if the file still isn't there, and the session does that part itself.

Any other read passes straight through, and so does a session's read of a file it writes itself. With no state file named (a session resumed by hand, or
only one session), nothing is held.
"""
import json
import os
import sys
import time

WAIT_SECONDS = 240          # one held read; under the hook's timeout (session_settings.WAIT_TIMEOUT)
POLL = 0.1 if os.environ.get("CALLREC_FAST_POLL") == "1" else 1.0   # fast only in the tests
LIMITS = {"analysis": 1500}   # whole wait, from when the writer started


def writer(d, want):
    """("analysis", its state file) for a file the analysis session writes, else None.
    A session's read of a file it writes itself is never held (CALLREC_ROLE names the session)."""
    me = os.environ.get("CALLREC_ROLE", "")
    if os.path.dirname(want) == os.path.join(d, "analysis"):
        kind = "analysis"
    else:
        return None
    if kind == me:
        return None
    return kind, os.environ.get(f"CALLREC_{kind.upper()}_STATE", "")


def state(path):
    """(running, started epoch) from a state file: "running <epoch>" or "ended <rc>"."""
    try:
        with open(path) as fh:
            parts = fh.read().split()
    except OSError:
        return False, 0.0
    if len(parts) == 2 and parts[0] == "running":
        try:
            return True, float(parts[1])
        except ValueError:
            return True, time.time()
    return False, 0.0


def deny(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                             "permissionDecisionReason": reason}}))
    sys.exit(0)


def main(ev, now=time.time, sleep=time.sleep):
    d = os.environ.get("CALLREC_CALL_DIR", "")
    inp = ev.get("tool_input") if isinstance(ev.get("tool_input"), dict) else {}
    path = inp.get("file_path")
    if not d or not isinstance(path, str) or not path:
        return
    d = os.path.realpath(d)
    want = os.path.realpath(path if os.path.isabs(path) else os.path.join(d, path))
    who = writer(d, want)
    if not who or not who[1]:
        return
    kind, st = who
    limit = float(os.environ.get(f"CALLREC_WAIT_LIMIT_{kind.upper()}") or LIMITS[kind])
    hold = float(os.environ.get("CALLREC_WAIT_SECONDS") or WAIT_SECONDS)
    start = now()
    parent = os.getppid()
    while True:
        if os.path.exists(want):
            return
        running, since = state(st)
        if not running or os.getppid() != parent:
            return
        if now() - since >= limit:
            return
        if now() - start >= hold:
            deny(f"The {kind} session is still writing {os.path.basename(want)}. Read the same file again now.")
        sleep(POLL)


def matches_after(ev):
    """The analysis session reads linkedin-matches.json: write it first, with the LinkedIn
    connections that match the people on the call (connections.py), so the session never reads
    the export itself."""
    d, csv = os.environ.get("CALLREC_CALL_DIR", ""), os.environ.get("CALLREC_CONNECTIONS", "")
    inp = ev.get("tool_input") if isinstance(ev.get("tool_input"), dict) else {}
    path = inp.get("file_path")
    if not d or not csv or os.environ.get("CALLREC_ROLE") != "analysis" or not isinstance(path, str):
        return
    d = os.path.realpath(d)
    if os.path.realpath(path if os.path.isabs(path) else os.path.join(d, path)) == os.path.join(d, "linkedin-matches.json"):
        import connections
        connections.write_for_call(d, csv)


if __name__ == "__main__":
    try:
        ev = json.load(sys.stdin)
    except Exception:
        sys.exit(0)
    if isinstance(ev, dict):
        main(ev)
        matches_after(ev)

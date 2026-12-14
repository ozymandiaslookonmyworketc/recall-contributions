#!/usr/bin/env python3
"""PreToolUse hook on the Gmail connector's create_draft for gmail_draft.py's session.

The session exists only to carry the follow-up draft over to Gmail. Whatever input the model gives,
this hook puts the draft the recorder built (draft.json in CALLREC_DRAFT_DIR: the checked
addresses, the subject, the text and its HTML) in its place, and lets the tool run once. A second
call, or a missing draft.json, is refused. Exit 2 refuses, with the reason on stderr.
"""
import json
import os
import sys

FIELDS = ("to", "cc", "subject", "body", "htmlBody", "includeSignature")
LOAD = "ToolSearch"   # loading the tool itself


def check(ev, work):
    """(the input to run with, None), (None, None) to let ToolSearch load the tool, or (None, why not)."""
    ev = ev if isinstance(ev, dict) else {}
    if ev.get("tool_name") == LOAD:
        return None, None
    if not work:
        return None, "Blocked: no draft to make."
    if ev.get("tool_name") != "mcp__claude_ai_Gmail__create_draft":
        return None, "Blocked: only create_draft is allowed."
    given = ev.get("tool_input") if isinstance(ev.get("tool_input"), dict) else {}
    if set(given) - set(FIELDS):   # nothing but what the draft has: no bcc, attachment or reply-to
        return None, "Blocked: only to, cc, subject and the body may be given."
    try:
        with open(os.path.join(work, "draft.json"), encoding="utf-8") as f:
            inp = json.load(f)
    except Exception:
        return None, "Blocked: no draft to make."
    if not isinstance(inp, dict) or set(inp) != set(FIELDS):
        return None, "Blocked: the draft is not as the recorder wrote it."
    try:
        fd = os.open(os.path.join(work, "made"), os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)   # once only
        os.close(fd)
    except FileExistsError:
        return None, "Blocked: the draft was already made."
    return {k: inp[k] for k in FIELDS}, None


if __name__ == "__main__":
    try:
        inp, why = check(json.loads(sys.stdin.read()), os.environ.get("CALLREC_DRAFT_DIR", ""))
    except Exception as e:
        inp, why = None, f"Blocked: the recorder's draft guard failed ({type(e).__name__})."
    if why:
        print(why, file=sys.stderr)
        sys.exit(2)
    out = {"hookEventName": "PreToolUse", "permissionDecision": "allow"}
    if inp is not None:
        # The model's own input is never used, not even its to and cc (it was told a placeholder).
        out.update(permissionDecisionReason="the draft as the recorder built it", updatedInput=inp)
    print(json.dumps({"hookSpecificOutput": out}, ensure_ascii=False))
    sys.exit(0)

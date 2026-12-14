"""Run a PreToolUse guard for Codex so that it fails closed.

    hook_gate.py [--names FILE] [--must-allow] SECONDS COMMAND
    hook_gate.py --only REGEX

Codex lets a tool call through when its hook crashes or times out. This passes the hook's input to
COMMAND (run by sh) and its output back, and exits 2 (refuse) when COMMAND exits with anything but
0, or takes longer than SECONDS.

What COMMAND prints goes to Codex only as Codex reads it: a PreToolUse output with a field Codex
doesn't take ("ask", suppressOutput, a non-object updatedInput...) makes Codex drop the whole hook and
run the call with the model's own input. So it is read here and passed on rebuilt from the fields
Codex takes (permissionDecision allow with its reason and updatedInput, or deny); anything else that
says something refuses. Output that isn't JSON refuses too.

--must-allow: only the guard's explicit "allow" lets the call run (Claude Code's rule for a tool that
isn't in `allow`, which codex_shim.py gives Codex only so that it can call it at all): no output refuses.

--names FILE: a JSON object {Codex's spelling of a tool name: the Claude-style name}
(codex_shim.codex_spelling). The guards were written for Claude Code's names
(mcp__claude_ai_Gmail__create_draft); Codex passes its own (mcp__my_gmail__create_draft): COMMAND
gets the hook's input with the Claude-style name in tool_name. A name not in the file is passed on
as Codex gave it. A file that doesn't read refuses.

--only: exits 0 when the hook's tool_name is wholly REGEX, else 2 (refuse). codex_shim.py runs it
on every MCP tool, so a tool whose name its guard's matcher missed is refused, never let through.
"""
import json
import re
import subprocess
import sys


def only(rx):
    try:
        name = json.loads(sys.stdin.read()).get("tool_name")
        if isinstance(name, str) and re.fullmatch(rx, name):
            return 0
    except Exception:
        pass
    print("refused: not one of the tools this session was given", file=sys.stderr)
    return 2


def spelling(name):
    return re.sub(r"[^A-Za-z0-9_]", "_", name).lower()


def renamed(data, names_file):
    """The hook's input with tool_name as the guard knows it (see --names)."""
    with open(names_file, encoding="utf-8") as f:
        names = json.load(f)
    ev = json.loads(data)
    if not isinstance(names, dict) or not isinstance(ev, dict):
        raise ValueError("not an object")
    name = ev.get("tool_name")
    if isinstance(name, str) and isinstance(names.get(spelling(name)), str):
        ev["tool_name"] = names[spelling(name)]
        return json.dumps(ev).encode()
    return data


def main(argv):
    if len(argv) == 2 and argv[0] == "--only":
        return only(argv[1])
    names_file, must_allow = None, False
    while argv and argv[0] in ("--names", "--must-allow"):
        if argv[0] == "--must-allow":
            must_allow, argv = True, argv[1:]
        elif len(argv) > 1:
            names_file, argv = argv[1], argv[2:]
        else:
            break
    if len(argv) != 2:
        print("hook_gate: usage: hook_gate.py SECONDS COMMAND", file=sys.stderr)
        return 2
    try:
        secs = float(argv[0])
    except ValueError:
        return 2
    data = sys.stdin.buffer.read()
    if names_file:
        try:
            data = renamed(data, names_file)
        except Exception as e:
            print(f"refused: the tool's name didn't read ({type(e).__name__})", file=sys.stderr)
            return 2
    try:
        r = subprocess.run(["/bin/sh", "-c", argv[1]], input=data, capture_output=True, timeout=secs)
    except subprocess.TimeoutExpired:
        print("refused: the guard took too long", file=sys.stderr)
        return 2
    except OSError as e:
        print(f"refused: the guard didn't run ({e})", file=sys.stderr)
        return 2
    sys.stderr.buffer.write(r.stderr)
    if r.returncode != 0:
        if not r.stderr.strip():
            print("refused: the guard said no" if r.returncode == 2 else "refused: the guard failed", file=sys.stderr)
        return 2
    out, why = passed_on(r.stdout, must_allow)
    if why:
        print(why, file=sys.stderr)
        return 2
    if out is not None:
        sys.stdout.write(json.dumps(out))   # ASCII: nothing in it can fail to encode
        sys.stdout.flush()   # here, so a failed write refuses (run) instead of failing at exit
    return 0


def depth(v, n=0):
    if n > 40:
        return n
    if isinstance(v, dict):
        return max([depth(x, n + 1) for x in v.values()] or [n + 1])
    if isinstance(v, list):
        return max([depth(x, n + 1) for x in v] or [n + 1])
    return n


def passed_on(stdout, must_allow):
    """(what to give Codex or None for nothing, "" ) or (None, why the call is refused)."""
    text = stdout.decode("utf-8", "replace").strip()
    if not text:
        return (None, "refused: the guard didn't allow it") if must_allow else (None, "")
    try:
        got = json.loads(text)
    except ValueError:
        return None, "refused: the guard's answer didn't read"
    if not isinstance(got, dict) or got.get("decision") == "block" or got.get("continue") is False:
        return None, str(got.get("reason") or "refused: the guard said no")[:2000] if isinstance(got, dict) else "refused"
    hso = got.get("hookSpecificOutput")
    if hso is None:
        return (None, "refused: the guard didn't allow it") if must_allow else (None, "")
    if not isinstance(hso, dict):
        return None, "refused: the guard's answer didn't read"
    decision = hso.get("permissionDecision")
    reason = hso.get("permissionDecisionReason")
    reason = reason[:2000] if isinstance(reason, str) else ""
    if decision == "deny":
        return None, reason or "refused: the guard said no"
    if decision != "allow":   # "ask" (nobody to ask here), or no decision
        if decision is None and not must_allow and "updatedInput" not in hso:
            return None, ""
        return None, "refused: the guard didn't allow it"
    out = {"hookEventName": "PreToolUse", "permissionDecision": "allow"}
    if reason:
        out["permissionDecisionReason"] = reason
    if "updatedInput" in hso:
        if not isinstance(hso["updatedInput"], dict):
            return None, "refused: the guard's new input didn't read"
        out["updatedInput"] = hso["updatedInput"]
    # Anything Codex couldn't read (a lone surrogate, NaN, very deep nesting) would make it drop the
    # answer and run the call as the model wrote it.
    try:
        json.dumps(out, ensure_ascii=False, allow_nan=False).encode("utf-8")
    except (UnicodeError, ValueError, TypeError):
        return None, "refused: the guard's answer didn't read"
    if depth(out) > 40:
        return None, "refused: the guard's answer didn't read"
    return {"hookSpecificOutput": out}, ""


def run(argv):
    """main, but anything that goes wrong refuses the call: Codex runs a call whose hook exits with
    anything but 2 (and 0 with a refusal)."""
    try:
        return main(argv)
    except SystemExit as e:
        if e.code in (0, None):
            return 0
        if e.code == 2:
            return 2
    except BaseException as e:   # noqa: BLE001 (a bug here must never let the call through)
        try:
            print(f"refused: the guard gate failed ({type(e).__name__})", file=sys.stderr)
        except Exception:
            pass
        return 2
    try:
        print("refused: the guard gate failed", file=sys.stderr)
    except Exception:
        pass
    return 2


if __name__ == "__main__":
    sys.exit(run(sys.argv[1:]))

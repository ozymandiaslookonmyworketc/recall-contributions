"""A stand-in MCP server (stdio) with Notion-, Calendar- and Gmail-named tools, for test_codex.py.
Each call it gets is appended to the file named by MOCK_MCP_LOG (its name; with MOCK_MCP_ARGS set,
its name and arguments as JSON). list_events and create_draft answer like Google's servers."""
import json
import os
import sys

log = open(os.environ.get("MOCK_MCP_LOG", "/dev/null"), "a")
NAMES = ["notion-fetch", "notion-create-pages", "notion-update-page", "notion-delete-pages", "list_events",
         "create_draft", "send_message", "search_threads", "get_thread"]
EVENT = {"summary": "Weekly sync", "status": "confirmed", "start": {"dateTime": "2026-12-09T13:30:00+00:00"},
         "end": {"dateTime": "2026-12-09T14:00:00+00:00"}, "hangoutLink": "https://meet.google.com/abc-defg-hij"}
ANSWERS = {"list_events": {"events": [EVENT]}, "create_draft": {"id": "r1", "viewUrl": "https://mail.google.com/mail/#drafts/r1"}}
TOOLS = [{"name": n, "description": n, "inputSchema": {"type": "object"}} for n in NAMES]
for line in sys.stdin:
    m = json.loads(line)
    mid = m.get("id")
    if mid is None:
        continue
    if m.get("method") == "initialize":
        r = {"protocolVersion": m["params"].get("protocolVersion", "2025-06-18"), "capabilities": {"tools": {}},
             "serverInfo": {"name": "mock", "version": "1"}}
    elif m.get("method") == "tools/list":
        r = {"tools": TOOLS}
    elif m.get("method") == "tools/call":
        name = m["params"].get("name")
        log.write(json.dumps([name, m["params"].get("arguments")] if os.environ.get("MOCK_MCP_ARGS") else name) + "\n")
        log.flush()
        text = json.dumps(ANSWERS[name]) if name in ANSWERS else "ok from " + name
        r = {"content": [{"type": "text", "text": text}]}
    else:
        r = {}
    print(json.dumps({"jsonrpc": "2.0", "id": mid, "result": r}), flush=True)

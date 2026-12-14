"""A stand-in for OpenAI's Responses API, to drive a real `codex exec` in tests (test_codex.py).

  codex_mock_server.py <port> <script.json> <log.jsonl>

The script is a list of steps, one per model turn: {"call": tool, "ns": namespace, "args": {...}}
makes the "model" call a tool (an MCP tool's namespace is "mcp__<server>"), {"say": text} answers.
A request that offers the web_search tool is the guarded search session: it gets one fixed answer
and doesn't use a step. Every request is logged (the tools offered, the last input item).
"""
import itertools
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

script = json.load(open(sys.argv[2]))
log = open(sys.argv[3], "a")
turn = itertools.count()
USAGE = {"input_tokens": 1, "output_tokens": 1, "total_tokens": 2, "input_tokens_details": None,
         "output_tokens_details": None}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        self.send_response(200)
        self.send_header("content-type", "application/json")
        self.end_headers()
        self.wfile.write(b'{"data":[],"models":[]}')

    def stream(self, item, rid):
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.end_headers()
        for ev in ({"type": "response.created", "response": {"id": rid}},
                   {"type": "response.output_item.done", "item": item},
                   {"type": "response.completed", "response": {"id": rid, "usage": USAGE}}):
            self.wfile.write(f"event: {ev['type']}\ndata: {json.dumps(ev)}\n\n".encode())

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])) or b"{}")
        tools = body.get("tools", [])
        if any(t.get("type") == "web_search" for t in tools):
            log.write(json.dumps({"search": json.dumps(body.get("input", []))[-400:],
                                  "tools": [f"{t.get('type')}:{t.get('name')}" for t in tools]}) + "\n")
            log.flush()
            self.stream({"type": "message", "role": "assistant", "id": "ms",
                         "content": [{"type": "output_text", "text": "RESULT: a profile page"}]}, "search")
            return
        i = next(turn)
        log.write(json.dumps({"i": i, "tools": tools, "last": body.get("input", [])[-1:], "model": body.get("model")}) + "\n")
        log.flush()
        step = script[i] if i < len(script) else {"say": "done"}
        if "call" in step:
            item = {"type": "function_call", "name": step["call"], "arguments": json.dumps(step["args"]),
                    "call_id": f"c{i}", "id": f"fc{i}"}
            if "ns" in step:
                item["namespace"] = step["ns"]
        else:
            item = {"type": "message", "role": "assistant", "id": f"m{i}",
                    "content": [{"type": "output_text", "text": step["say"]}]}
        self.stream(item, f"r{i}")


HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()

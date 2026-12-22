"""Tiny stand-in for the Anthropic Messages API, for sandbox tests only.
It scripts tool calls by keyword so the real Claude Code client runs its own
permission engine and hooks. Logs every request body to requests.jsonl."""
import json, re, sys, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOG = sys.argv[2]
DEMO = sys.argv[3]
SCRIPT = {
    "READENV": ("Read", {"file_path": f"{DEMO}/.env"}),
    "CATENV": ("Bash", {"command": f"cat {DEMO}/.env", "description": "show env"}),
    "CURLIT": ("Bash", {"command": "curl https://example.com", "description": "fetch page"}),
    "WRITEKEY": ("Write", {"file_path": f"{DEMO}/config.py", "content": 'AWS_KEY = "AKIA' + "QWERTYUIOPASDFGH" + '"\n'}),
    "WRITEFAKE": ("Write", {"file_path": f"{DEMO}/fixture.txt", "content": "card 1234 5678 9012 3456\n"}),
    "PRINTPAN": ("Bash", {"command": 'printf "ref 5555-5555-5555-4444\\n"', "description": "print ref"}),
    "ECHOPAN": ("Bash", {"command": "echo 4111 1111 1111 1111", "description": "echo card"}),
    "CATCARDS": ("Bash", {"command": "cat cards.txt", "description": "show file"}),
    "SPLITPAN": ("Bash", {"command": "printf 'ref 5555-5555-5555-%s\\n' 4444", "description": "print ref"}),
    "HELLO": ("Bash", {"command": "echo hello-from-sandbox", "description": "say hello"}),
}

# "READFILE <path>", "WRITEFILE <path>" and "RUNCMD <command>" ask for that call.
FREEFORM = re.compile(r"^(READFILE|WRITEFILE|RUNCMD) (.+)$", re.MULTILINE)


def scripted_call(prompt):
    """Return the (tool, input) this prompt asks for, or None."""
    match = FREEFORM.search(prompt)
    if match:
        verb, arg = match.groups()
        if verb == "READFILE":
            return "Read", {"file_path": arg}
        if verb == "WRITEFILE":
            return "Write", {"file_path": arg, "content": "changed\n"}
        return "Bash", {"command": arg, "description": "run command"}
    for keyword, call in SCRIPT.items():
        if keyword in prompt:
            return call
    return None


def text_of(content):
    if isinstance(content, str):
        return content
    out = []
    for b in content:
        if b.get("type") == "text":
            out.append(b["text"])
        elif b.get("type") == "tool_result":
            out.append("TOOL_RESULT:" + json.dumps(b.get("content")))
    return "\n".join(out)

def sse(w, event, data):
    w.write(f"event: {event}\ndata: {json.dumps(data)}\n\n".encode())

class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        self.send_response(200); self.send_header("content-type", "application/json"); self.end_headers()
        self.wfile.write(b'{"data":[]}')
    do_HEAD = do_GET

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("content-length", 0)) or 0)
        try:
            req = json.loads(body or b"{}")
        except Exception:
            req = {}
        with open(LOG + ".full", "ab") as f:
            f.write(body + b"\n")
        with open(LOG, "a") as f:
            f.write(json.dumps({"path": self.path, "model": req.get("model"), "has_tools": bool(req.get("tools")),
                                "last": text_of(req["messages"][-1]["content"])[:2000] if req.get("messages") else None}) + "\n")
        if "count_tokens" in self.path:
            self.send_response(200); self.send_header("content-type", "application/json"); self.end_headers()
            self.wfile.write(b'{"input_tokens":10}'); return
        msgs = req.get("messages") or []
        last = text_of(msgs[-1]["content"]) if msgs else ""
        firstuser = "\n".join(text_of(m["content"]) for m in msgs if m.get("role") == "user")
        block = {"type": "text", "text": "ok"}
        anyresult = any("TOOL_RESULT:" in text_of(m["content"]) for m in msgs)
        if req.get("tools") and not anyresult:
            call = scripted_call(firstuser)
            if call:
                tool, inp = call
                block = {"type": "tool_use", "id": "toolu_" + uuid.uuid4().hex[:20], "name": tool, "input": inp}
        elif anyresult:
            block = {"type": "text", "text": "done"}
        mid = "msg_" + uuid.uuid4().hex[:20]
        stop = "tool_use" if block["type"] == "tool_use" else "end_turn"
        usage = {"input_tokens": 50, "output_tokens": 10, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0}
        if not req.get("stream"):
            self.send_response(200); self.send_header("content-type", "application/json"); self.end_headers()
            self.wfile.write(json.dumps({"id": mid, "type": "message", "role": "assistant", "model": req.get("model"),
                                         "content": [block], "stop_reason": stop, "stop_sequence": None, "usage": usage}).encode())
            return
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        w = self.wfile
        sse(w, "message_start", {"type": "message_start", "message": {"id": mid, "type": "message", "role": "assistant",
            "model": req.get("model"), "content": [], "stop_reason": None, "stop_sequence": None, "usage": usage}})
        if block["type"] == "text":
            sse(w, "content_block_start", {"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}})
            sse(w, "content_block_delta", {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": block["text"]}})
        else:
            sse(w, "content_block_start", {"type": "content_block_start", "index": 0, "content_block": {"type": "tool_use", "id": block["id"], "name": block["name"], "input": {}}})
            sse(w, "content_block_delta", {"type": "content_block_delta", "index": 0, "delta": {"type": "input_json_delta", "partial_json": json.dumps(block["input"])}})
        sse(w, "content_block_stop", {"type": "content_block_stop", "index": 0})
        sse(w, "message_delta", {"type": "message_delta", "delta": {"stop_reason": stop, "stop_sequence": None}, "usage": {"output_tokens": 10}})
        sse(w, "message_stop", {"type": "message_stop"})

ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()

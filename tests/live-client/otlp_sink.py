"""Logs OTLP/HTTP posts (path and size) so a test can see that telemetry was sent."""
import sys, json, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        n = int(self.headers.get("content-length", 0)); body = self.rfile.read(n)
        with open(sys.argv[2], "ab") as f:
            f.write(json.dumps({"t": time.time(), "path": self.path, "bytes": n, "ctype": self.headers.get("content-type")}).encode() + b"\n")
        with open(sys.argv[2] + ".bodies", "ab") as f:
            f.write(body + b"\n----\n")
        self.send_response(200); self.send_header("content-type", "application/json"); self.end_headers(); self.wfile.write(b"{}")
ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()

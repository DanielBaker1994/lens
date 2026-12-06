# Stand-in for webexapis.com/v1: rooms, messages (GET + multipart POST), file contents. Bearer test-token only.
import json, os, sys, http.server
HERE = os.path.dirname(os.path.abspath(__file__))
ROOMS = [{"id": "R1", "title": "Sam Lee", "type": "direct"}, {"id": "R2", "title": "Payments squad", "type": "group"}]
FILES = {"F1": "whiteboard.png", "F2": "Q3-report.txt"}
MSGS = {"R1": [{"id": "M1", "personEmail": "sam@example.com", "created": "2026-12-05T10:00:00Z", "files": ["http://127.0.0.1:8732/v1/contents/F1"]}],
        "R2": [{"id": "M2", "personEmail": "kim@example.com", "created": "2026-12-04T09:00:00Z", "files": ["http://127.0.0.1:8732/v1/contents/F2"]}]}
SENT = os.path.join(HERE, "sent.log")
class H(http.server.BaseHTTPRequestHandler):
    def ok(self):
        if self.headers.get("Authorization") != "Bearer test-token":
            self.send_response(401); self.end_headers(); self.wfile.write(b'{"message":"bad token"}'); return False
        return True
    def js(self, obj):
        b = json.dumps(obj).encode(); self.send_response(200); self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def file(self, head):
        fid = self.path.rsplit("/", 1)[-1]; name = FILES.get(fid)
        if not name: self.send_response(404); self.end_headers(); return
        data = open(os.path.join(HERE, name), "rb").read()
        self.send_response(200); self.send_header("Content-Disposition", f'attachment; filename="{name}"')
        self.send_header("Content-Length", str(len(data))); self.end_headers()
        if not head: self.wfile.write(data)
    def do_HEAD(self):
        if self.ok() and "/contents/" in self.path: self.file(True)
    def do_GET(self):
        if not self.ok(): return
        if self.path.startswith("/v1/rooms"): self.js({"items": ROOMS})
        elif self.path.startswith("/v1/messages"):
            room = self.path.split("roomId=")[1].split("&")[0]; self.js({"items": MSGS.get(room, [])})
        elif "/contents/" in self.path: self.file(False)
        else: self.send_response(404); self.end_headers()
    def do_POST(self):
        if not self.ok(): return
        body = self.rfile.read(int(self.headers["Content-Length"]))
        room = body.split(b'name="roomId"\r\n\r\n')[1].split(b"\r\n")[0].decode()
        fname = body.split(b'filename="')[1].split(b'"')[0].decode()
        open(SENT, "a").write(f"{room} {fname} {len(body)}\n"); self.js({"id": "M9", "roomId": room})
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(("127.0.0.1", 8732), H).serve_forever()

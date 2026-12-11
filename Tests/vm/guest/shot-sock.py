#!/usr/bin/env python3
# shot-sock.py: one request line to lens-shot's socket, print the reply. Usage: shot-sock.py 'screenshot\t--recents' [seconds]
import os, socket, sys
path = os.environ.get("LENS_SHOT_SOCK") or (os.environ.get("TMPDIR", "/tmp").rstrip("/") + "/lens-shot.sock")
line = sys.argv[1].encode().decode("unicode_escape") + "\n"
s = socket.socket(socket.AF_UNIX); s.settimeout(float(sys.argv[2]) if len(sys.argv) > 2 else 20)
try:
    s.connect(path); s.sendall(line.encode())
    out = b""
    while True:
        d = s.recv(65536)
        if not d: break
        out += d
        if out.endswith(b"\n"): break
    sys.stdout.write(out.decode(errors="replace"))
except Exception as e:
    print("ERR", e); sys.exit(1)

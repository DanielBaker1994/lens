#!/usr/bin/env python3
"""Stand-in for Bansho's quick agent: listens on $TMPDIR/ks-quick.sock (or argv[1]), appends every request line to
argv[2] (TAB shown as <TAB>), answers `pong` to ping and `ok` to everything else. Stops on SIGTERM (socket removed).
Usage: ks-quick-stub.py [SOCKET] [LOGFILE] &"""
import os, signal, socket, sys

sock_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.environ.get("TMPDIR", "/tmp"), "ks-quick.sock")
log_path = sys.argv[2] if len(sys.argv) > 2 else "/tmp/ks-quick-stub.log"

def bye(*_):
    try: os.unlink(sock_path)
    except OSError: pass
    sys.exit(0)

signal.signal(signal.SIGTERM, bye)
try: os.unlink(sock_path)
except OSError: pass
srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(sock_path)
srv.listen(8)
while True:
    conn, _ = srv.accept()
    try:
        conn.settimeout(2)
        data = b""
        while not data.endswith(b"\n"):
            chunk = conn.recv(256)
            if not chunk: break
            data += chunk
        line = data.decode(errors="replace").rstrip("\n")
        with open(log_path, "a") as f: f.write(line.replace("\t", "<TAB>") + "\n")
        conn.sendall(b"pong\n" if line == "ping" else b"ok\n")
    except Exception:
        pass
    finally:
        conn.close()

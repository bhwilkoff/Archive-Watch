#!/usr/bin/env python3
"""archive.org for the TV lab (docs/TV-LAB.md): the same addresses, a film we made, and a line we control.

    archive_stand_in.py CERT KEY FILMS_DIR [--port 443] [--control 8099]

archive.org/download/<item>/<file> answers with a redirect to a storage node, late, as the real one
does. The node sends bytes at the speed of the moment, resets a connection now and then, and goes
silent on one that nobody reads (Decision 021). The film is `map[item]`, or `map["*"]`.

Control, plain HTTP on localhost: POST /set {json} changes `Line`; GET /log gives and clears what was asked.
"""
import argparse, json, os, select, socket, socketserver, ssl, struct, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote


class Line:
    """The state of the line. `profile`: [[seconds since the first film byte, Mbps], ...]."""
    profile = [[0, 60]]
    cut_every = 0          # seconds a connection lives before it is reset; 0 = for ever
    idle_after = 0         # seconds unread before a connection goes silent; 0 = never
    redirect_ms = 700
    first_byte_ms = 250
    map = {}
    down = False
    t0 = None
    lock = threading.Lock()
    room = 0.0
    last = time.monotonic()
    log = []

    @classmethod
    def mbps(cls):
        t = time.monotonic() - cls.t0 if cls.t0 else 0
        now = cls.profile[0][1]
        for at, speed in cls.profile:
            if t >= at:
                now = speed
        return now

    @classmethod
    def take(cls, want):
        """Bytes the line has room for now, shared by every connection."""
        with cls.lock:
            now = time.monotonic()
            rate = cls.mbps() * 1e6 / 8
            cls.room = min(cls.room + (now - cls.last) * rate, rate * 0.1 + 16384)
            cls.last = now
            n = int(min(want, cls.room))
            if n < min(want, 4096):
                return 0
            cls.room -= n
            return n

    @classmethod
    def note(cls, **k):
        with cls.lock:
            cls.log.append({"t": round(time.time(), 3), **k})


class Archive(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    films = Path(".")

    def log_message(self, *a):
        pass

    def plain(self, code, body=b"", kind="text/plain", **extra):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for k, v in extra.items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        host = (self.headers.get("Host") or "").split(":")[0]
        path = unquote(self.path.split("?")[0])
        parts = path.strip("/").split("/")
        if Line.down:
            self.connection.close()
            return
        if host == "archive.org" and parts[0] == "download" and len(parts) >= 3:
            Line.note(ask="redirect", path=path, range=self.headers.get("Range"))
            time.sleep(Line.redirect_ms / 1000)
            return self.plain(302, Location=f"https://ia800000.us.archive.org/1/items/{'/'.join(self.path.split('/')[2:])}")
        if host == "archive.org" and parts[0] == "metadata":
            return self.metadata(parts[1])
        if host.endswith(".us.archive.org") and len(parts) >= 4 and path.endswith(".mp4"):
            return self.film(parts[2], parts[3])
        self.plain(404)

    def file_for(self, item, name):
        return self.films / (Line.map.get(f"{item}/{name}") or Line.map.get(item) or Line.map.get("*", "small.mp4"))

    def metadata(self, item):
        files = []
        for name, height, source in ((f"{item}.mp4", 360, "original"), (f"{item}_other.mp4", 720, "original")):
            f = self.file_for(item, name)
            if f.exists():
                files.append({"name": name, "source": source, "format": "h.264", "height": str(height),
                              "size": str(f.stat().st_size), "length": "1500.00"})
        self.plain(200, json.dumps({"files": files, "metadata": {"identifier": item}}).encode(), "application/json")

    def film(self, item, name):
        f = self.file_for(item, name)
        size = f.stat().st_size
        start, end = 0, size - 1
        asked = self.headers.get("Range")
        if asked:
            a, _, b = asked.split("=")[1].partition("-")
            start = int(a)
            end = int(b) if b else end
        if start >= size:
            return self.plain(416, **{"Content-Range": f"bytes */{size}"})
        time.sleep(Line.first_byte_ms / 1000)
        self.send_response(206 if asked else 200)
        self.send_header("Content-Type", "video/mp4")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        if asked:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.end_headers()
        if self.command == "HEAD":
            return
        if Line.t0 is None:
            Line.t0 = time.monotonic()
        how, sent = self.send(f, start, end + 1 - start)
        Line.note(ask="film", item=item, name=name, start=start, sent=sent, how=how)
        self.close_connection = True

    def send(self, f, start, left):
        self.wfile.flush()
        sock = self.connection
        born = moved = time.monotonic()
        sent = 0
        sock.settimeout(0)
        with open(f, "rb") as src:
            src.seek(start)
            waiting = b""
            while left or waiting:
                now = time.monotonic()
                if Line.down or (Line.cut_every and now - born > Line.cut_every):
                    sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
                    socket.socket.close(sock)            # a reset, not a goodbye
                    return "reset", sent
                if Line.idle_after and now - moved > Line.idle_after:
                    time.sleep(100)                      # the line is open and nothing comes
                    return "silent", sent
                if not waiting:
                    n = Line.take(min(65536, left))
                    if not n:
                        moved = max(moved, now)          # the line is slow, the reader is not
                        time.sleep(0.004)
                        continue
                    waiting = src.read(n)
                    left -= len(waiting)
                try:
                    n = sock.send(waiting)
                    waiting = waiting[n:]
                    sent += n
                    moved = time.monotonic()
                except (ssl.SSLWantWriteError, BlockingIOError):
                    select.select([], [sock], [], 0.2)
                except OSError:
                    return "closed by the app", sent
        return "whole", sent


class Control(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def answer(self, body):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(body).encode())

    def do_GET(self):
        with Line.lock:
            log, Line.log = Line.log, []
        self.answer({"log": log, "mbps": Line.mbps(), "clock": time.monotonic() - Line.t0 if Line.t0 else None})

    def do_POST(self):
        new = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        for k, v in new.items():
            assert hasattr(Line, k), k
            setattr(Line, k, v)
        if "profile" in new:
            Line.t0 = None
        self.answer({"ok": True})


class Server(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = True
    daemon_threads = True

    def __init__(self, where, handler, tls):
        self.tls = tls
        super().__init__(where, handler)

    def get_request(self):
        sock, where = super().get_request()
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 128 * 1024)
        return sock, where

    def finish_request(self, request, where):          # the handshake, off the accepting thread
        try:
            request.settimeout(20)
            request = self.tls.wrap_socket(request, server_side=True)
            self.RequestHandlerClass(request, where, self)
        except (OSError, ValueError):
            pass


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("cert"); p.add_argument("key"); p.add_argument("films")
    p.add_argument("--port", type=int, default=443); p.add_argument("--control", type=int, default=8099)
    a = p.parse_args()
    Archive.films = Path(a.films)
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain(a.cert, a.key)
    control = ThreadingHTTPServer(("127.0.0.1", a.control), Control)
    threading.Thread(target=control.serve_forever, daemon=True).start()
    for left in range(60, -1, -1):       # a runner now and then holds the port for its first minute
        try:
            line = Server(("0.0.0.0", a.port), Archive, tls)
            break
        except OSError:
            if not left:
                raise
            time.sleep(1)
    print("up", flush=True)
    line.serve_forever()

#!/usr/bin/env python3
"""Takes the uploads of a mock build running on an iPhone (#3107).

    Scripts/upload-sink.py [--port 8787] [--kbps 400]

Then launch the app with `-mock-upload-sink http://<this Mac>.local:8787`. The
bytes are counted and dropped, at `--kbps` kilobytes a second so there is time
to leave the app, turn on Airplane Mode or kill it. Each line says which upload
began, ended or broke. Standard library only; listens on the local network
until Ctrl-C.
"""
import argparse
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

arguments = argparse.ArgumentParser()
arguments.add_argument("--port", type=int, default=8787)
arguments.add_argument("--kbps", type=int, default=400)
options = arguments.parse_args()


def say(text):
    print(time.strftime("%H:%M:%S"), text, flush=True)


class Sink(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_PUT(self):
        size = int(self.headers.get("Content-Length", 0))
        name, left = self.path.rsplit("/", 1)[-1], size
        say(f"{name}: {size / 1e6:.1f} MB begins")
        while left > 0:
            piece = self.rfile.read(min(left, options.kbps * 100))
            if not piece:
                say(f"{name}: broke with {left / 1e6:.1f} MB to go")
                self.close_connection = True
                return
            left -= len(piece)
            time.sleep(len(piece) / (options.kbps * 1000))
        self.send_response(200)
        self.send_header("ETag", f'"{name}"')
        self.send_header("Content-Length", "0")
        self.end_headers()
        say(f"{name}: in")

    def log_message(self, *_):
        pass


say(f"listening on port {options.port}, {options.kbps} KB/s")
try:
    ThreadingHTTPServer(("", options.port), Sink).serve_forever()
except KeyboardInterrupt:
    pass

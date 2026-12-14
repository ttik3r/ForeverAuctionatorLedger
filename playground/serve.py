#!/usr/bin/env python3
"""Serves a folder to the browser playground on 127.0.0.1 (local only: it shows the whole folder).

    python3 playground/serve.py [port] [folder]     port 8000 by default (0: a free one), folder the current one

python3 -m http.server listens with a queue of 5, and the playground fetches every add-on file at once, so some
connections were refused at random ("missing file listed in ForeverAuctionatorLedger", "Startup failed"). This one
answers on threads with a queue of 256. Every reply is no-store, so Reload Lua and a reused browser profile never get
an old file. The first line it prints is http.server's ("Serving HTTP on 127.0.0.1 port N ..."); scripts read the port
from it.
"""
import functools
import http.server
import sys


class Server(http.server.ThreadingHTTPServer):
    request_queue_size = 256
    daemon_threads = True


class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8000
    folder = sys.argv[2] if len(sys.argv) > 2 else "."
    with Server(("127.0.0.1", port), functools.partial(Handler, directory=folder)) as server:
        host, port = server.server_address[:2]
        print(f"Serving HTTP on {host} port {port} (http://{host}:{port}/) ...", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()

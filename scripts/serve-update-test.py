#!/usr/bin/env python3
"""Serves the update test to this Mac only and prints every request with all
its headers, to see exactly what the updater sends. Stop it with Ctrl-C.
Usage: scripts/serve-update-test.py [folder]"""
import functools
import http.server
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
folder = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build/sparkle-test/www"


class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        print(self.log_date_time_string(), format % args, flush=True)
        if hasattr(self, "headers"):
            print("".join(f"    {k}: {v}\n" for k, v in self.headers.items()), flush=True)


handler = functools.partial(Handler, directory=str(folder))
with http.server.ThreadingHTTPServer(("127.0.0.1", 8017), handler) as server:
    print(f"Serving {folder} at http://localhost:8017", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass

"""Serves a store on loopback at a port while one command runs: the flutter tool's storage mirror."""

import functools
import http.server
import subprocess
import sys
import threading


class _Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format: str, *args: object) -> None:
        return


def main(argv: list[str]) -> int:
    port, store = int(argv[0]), argv[1]
    cmd = argv[argv.index("--") + 1 :]
    handler = functools.partial(_Quiet, directory=store)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        return subprocess.call(cmd)
    finally:
        server.shutdown()
        server.server_close()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

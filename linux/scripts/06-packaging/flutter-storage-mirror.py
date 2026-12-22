"""<store> -- <command...>: runs the command with the flutter tool's downloads served from that store; an empty store leaves Google's host in place."""

import functools
import http.server
import os
import subprocess
import sys
import threading


class _Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format: str, *args: object) -> None:
        return


def main(argv: list[str]) -> int:
    store, command = argv[0], argv[argv.index("--") + 1 :]
    if not os.listdir(store):
        return subprocess.call(command)
    handler = functools.partial(_Quiet, directory=store)
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        url = f"http://127.0.0.1:{server.server_port}"
        try:
            return subprocess.call(command, env={**os.environ, "FLUTTER_STORAGE_BASE_URL": url})
        finally:
            server.shutdown()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

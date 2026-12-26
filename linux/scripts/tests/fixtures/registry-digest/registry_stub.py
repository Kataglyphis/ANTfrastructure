#!/usr/bin/env python3
"""A loopback registry with one manifest and one blob behind a Bearer token challenge, for test-registry-digest.sh."""
import argparse
import hashlib
import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

TOKEN = "stub-token-0123456789"


def handler(args: argparse.Namespace, body: bytes) -> type[BaseHTTPRequestHandler]:
    class Registry(BaseHTTPRequestHandler):
        def log_message(self, format: str, *values: Any) -> None:
            del format, values

        def record(self, line: str) -> None:
            with open(args.log, "a", encoding="utf-8") as log:
                log.write(line + "\n")

        def reply(self, status: int, payload: bytes, headers: dict[str, str]) -> None:
            self.send_response(status)
            for key, value in headers.items():
                self.send_header(key, value)
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def do_GET(self) -> None:
            auth = self.headers.get("Authorization", "")
            if self.path.startswith("/token"):
                self.record(f"token {auth.split(' ', 1)[0] or 'anonymous'} {auth.split(' ', 1)[-1] if auth else ''}")
                self.reply(200, json.dumps({"token": TOKEN}).encode(), {"Content-Type": "application/json"})
                return
            if self.path == "/storage":
                self.record(f"storage auth={auth or 'none'}")
                self.reply(200, Path(args.blob).read_bytes(), {"Content-Type": "application/octet-stream"})
                return
            self.record(f"manifest {self.path} accept={self.headers.get('Accept', '')}")
            if auth != f"Bearer {TOKEN}":
                realm = f"http://{self.headers.get('Host', '')}/token"
                self.reply(401, b"", {"WWW-Authenticate": f'Bearer realm="{realm}",service="stub"'})
                return
            if "/blobs/" in self.path:
                # As the real ones do: the bytes come from a storage host.
                port = self.headers.get("Host", "").rpartition(":")[2]
                self.reply(307, b"", {"Location": f"http://localhost:{port}/storage"})
                return
            digest = "sha256:" + hashlib.sha256(body).hexdigest()
            if args.mode == "lie":
                digest = "sha256:" + "0" * 64
            headers = {"Content-Type": json.loads(body).get("mediaType", "application/json")}
            if args.mode != "no-header":
                headers["Docker-Content-Digest"] = digest
            self.reply(200, body, headers)

    return Registry


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", required=True)
    parser.add_argument("--blob", default="")
    parser.add_argument("--port-file", required=True)
    parser.add_argument("--log", required=True)
    parser.add_argument("--lifetime", type=float, default=300)
    parser.add_argument("--mode", choices=("normal", "lie", "no-header"), default="normal")
    args = parser.parse_args()
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler(args, Path(args.manifest).read_bytes()))
    Path(args.port_file).write_text(str(server.server_address[1]), encoding="utf-8")
    # The suite stops it; the timer bounds a stub whose suite died first.
    threading.Timer(args.lifetime, server.shutdown).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        sys.exit(0)


if __name__ == "__main__":
    main()

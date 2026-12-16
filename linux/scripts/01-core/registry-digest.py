#!/usr/bin/env python3
"""Print the digest the registry serves for a tag, given `nerdctl manifest inspect --verbose <tag>` on stdin and the tag as argv[1]."""
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from email.message import Message
from pathlib import Path
from typing import Any, NoReturn

ACCEPT = (
    "application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, "
    "application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json"
)
TIMEOUT = 60


class DigestError(Exception):
    pass


def fail(message: str) -> NoReturn:
    print(f"ERROR: registry-digest.py: {message}", file=sys.stderr)
    sys.exit(1)


def split_ref(ref: str) -> tuple[str, str, str]:
    name, at, reference = ref.partition("@")
    if not at:
        head, colon, tag = name.rpartition(":")
        name, reference = (head, tag) if colon and "/" not in tag else (name, "latest")
    first, slash, rest = name.partition("/")
    if slash and ("." in first or ":" in first or first == "localhost"):
        return first, rest, reference
    return "registry-1.docker.io", name if slash else f"library/{name}", reference


def scheme_for(host: str) -> str:
    # Docker's own rule: only a loopback registry may speak plain HTTP.
    bare = re.sub(r":\d+$", "", host)
    return "http" if bare in ("localhost", "127.0.0.1", "[::1]") else "https"


def credentials(host: str) -> str | None:
    path = Path(os.environ.get("DOCKER_CONFIG") or Path.home() / ".docker") / "config.json"
    try:
        config: dict[str, Any] = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    for key in (host, f"https://{host}", f"http://{host}"):
        auth = (config.get("auths") or {}).get(key, {}).get("auth")
        if auth:
            return str(auth)
    helper = (config.get("credHelpers") or {}).get(host) or config.get("credsStore")
    if not helper or not re.fullmatch(r"[A-Za-z0-9_.-]+", str(helper)):
        return None
    try:
        result = subprocess.run([f"docker-credential-{helper}", "get"], input=host, text=True,
                                capture_output=True, check=True, timeout=30)
        secret = json.loads(result.stdout)
        return base64.b64encode(f"{secret['Username']}:{secret['Secret']}".encode()).decode()
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
        return None


def request(url: str, headers: dict[str, str]) -> tuple[int, Message, bytes]:
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=TIMEOUT) as response:
            return int(response.status), response.headers, response.read()
    except urllib.error.HTTPError as exc:
        return exc.code, exc.headers, b""
    except (urllib.error.URLError, OSError) as exc:
        raise DigestError(f"cannot reach {url}: {exc}") from exc


def authorization(challenge: str, host: str, repo: str) -> str:
    scheme, _, params = challenge.partition(" ")
    basic = credentials(host)
    if scheme.lower() == "basic":
        if not basic:
            raise DigestError(f"{host} wants Basic auth and no credentials are configured")
        return f"Basic {basic}"
    fields = dict(re.findall(r'(\w+)="([^"]*)"', params))
    realm = fields.pop("realm", "")
    if scheme.lower() != "bearer" or not realm:
        raise DigestError(f"{host} sent an unsupported auth challenge: {scheme or 'none'}")
    fields.setdefault("scope", f"repository:{repo}:pull")
    status, _, body = request(f"{realm}?{urllib.parse.urlencode(fields)}",
                              {"Authorization": f"Basic {basic}"} if basic else {})
    try:
        answer = json.loads(body)
        return f"Bearer {answer.get('token') or answer['access_token']}"
    except (ValueError, KeyError, AttributeError) as exc:
        raise DigestError(f"the token endpoint of {host} answered {status} without a token") from exc


def served_manifest(ref: str) -> tuple[str, Any]:
    host, repo, reference = split_ref(ref)
    url = f"{scheme_for(host)}://{host}/v2/{repo}/manifests/{reference}"
    headers = {"Accept": ACCEPT}
    status, reply, body = request(url, headers)
    if status == 401:
        headers["Authorization"] = authorization(reply.get("WWW-Authenticate", ""), host, repo)
        status, reply, body = request(url, headers)
    if status != 200:
        raise DigestError(f"{url} answered {status}")
    digest = "sha256:" + hashlib.sha256(body).hexdigest()
    announced = reply.get("Docker-Content-Digest")
    if announced and announced != digest:
        raise DigestError(f"{url} announced {announced} but its bytes hash to {digest}")
    try:
        return digest, json.loads(body)
    except ValueError as exc:
        raise DigestError(f"{url} served no JSON manifest") from exc


def index_digest(ref: str, children: list[str]) -> str:
    digest, manifest = served_manifest(ref)
    listed = {m.get("digest") for m in manifest.get("manifests") or []} if isinstance(manifest, dict) else set()
    if listed:
        missing = [c for c in children if c not in listed]
        if missing:
            raise DigestError(f"{ref} moved between reads: index {digest} lacks {', '.join(missing)}")
    elif children != [digest]:
        raise DigestError(f"{ref} moved between reads: the registry serves {digest}, nerdctl saw {', '.join(children)}")
    return digest


def main() -> None:
    try:
        data = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError) as exc:
        fail(f"invalid JSON input: {exc}")

    entries = data if isinstance(data, list) else [data]
    if not entries:
        fail("empty JSON array")
    try:
        descriptors = [entry["Descriptor"] for entry in entries]
        children = [str(d["digest"] or "") for d in descriptors]
    except (KeyError, TypeError) as exc:
        fail(f"cannot resolve Descriptor.digest: {exc}")
    if not all(children):
        fail("empty digest")

    # A platform on the descriptor means nerdctl descended into an index, whose own digest it never prints.
    if len(entries) == 1 and not descriptors[0].get("platform"):
        print(children[0])
        return
    if len(sys.argv) < 2 or not sys.argv[1]:
        fail("an index needs its image reference as argv[1] to read its digest from the registry")
    try:
        print(index_digest(sys.argv[1], children))
    except DigestError as exc:
        fail(str(exc))


if __name__ == "__main__":
    main()

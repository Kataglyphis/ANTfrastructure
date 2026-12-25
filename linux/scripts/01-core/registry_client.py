"""Reads manifests and config blobs from a container registry; every answer's bytes must hash to the digest that names them."""
import base64
import hashlib
import http.client
import json
import os
import re
import subprocess
import urllib.error
import urllib.parse
import urllib.request
from email.message import Message
from pathlib import Path
from typing import Any

DOCKER_HUB = "registry-1.docker.io"
ACCEPT = (
    "application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, "
    "application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json"
)
TIMEOUT = 60


class RegistryError(OSError):
    """An OSError like urllib's own, so a caller that expects a network fault expects this one."""


def split_ref(ref: str) -> tuple[str, str, str]:
    """(registry, repository, digest or tag) of an image reference, by Docker's rules for the parts it leaves out."""
    name, _, digest = ref.partition("@")
    head, colon, tag = name.rpartition(":")
    if colon and "/" not in tag:
        name = head
    else:
        tag = "latest"
    first, slash, rest = name.partition("/")
    if slash and ("." in first or ":" in first or first == "localhost"):
        return first, rest, digest or tag
    return DOCKER_HUB, name if slash else f"library/{name}", digest or tag


def scheme_for(host: str) -> str:
    # Docker's own rule: only a loopback registry may speak plain HTTP.
    bare = re.sub(r":\d+$", "", host)
    return "http" if bare in ("localhost", "127.0.0.1", "[::1]") else "https"


def basic(user: str, secret: str) -> str:
    return base64.b64encode(f"{user}:{secret}".encode()).decode()


def credentials(host: str) -> str | None:
    """The stored `docker login` of exactly this registry, encoded for Basic auth."""
    path = Path(os.environ.get("DOCKER_CONFIG") or Path.home() / ".docker") / "config.json"
    try:
        config: dict[str, Any] = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    logins: dict[str, Any] = config.get("auths") or {}
    for key in sorted(logins, key=lambda key: key != host):
        # A key is a host or an address; one that only contains this host belongs to another registry.
        if re.sub(r"^https?://", "", key).split("/", 1)[0] != host:
            continue
        login = logins[key] or {}
        if login.get("auth"):
            return str(login["auth"])
        if login.get("username") and login.get("password"):
            return basic(login["username"], login["password"])
    helper = (config.get("credHelpers") or {}).get(host) or config.get("credsStore")
    if not helper or not re.fullmatch(r"[A-Za-z0-9_.-]+", str(helper)):
        return None
    try:
        result = subprocess.run([f"docker-credential-{helper}", "get"], input=host, text=True,
                                capture_output=True, check=True, timeout=30)
        stored = json.loads(result.stdout)
        return basic(stored["Username"], stored["Secret"])
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
        return None


def request(url: str, headers: dict[str, str], login: str | None = None) -> tuple[int, Message, bytes]:
    call = urllib.request.Request(url, headers=headers)
    if login:
        # A blob is a redirect to another host, which must not see the login.
        call.add_unredirected_header("Authorization", login)
    try:
        with urllib.request.urlopen(call, timeout=TIMEOUT) as response:
            return int(response.status), response.headers, response.read()
    except urllib.error.HTTPError as exc:
        with exc:
            return exc.code, exc.headers, b""
    except (OSError, http.client.HTTPException) as exc:
        raise RegistryError(f"cannot reach {url}: {exc}") from exc


def authorization(challenge: str, host: str, repo: str) -> str:
    """The Authorization header that answers a registry's WWW-Authenticate for a pull."""
    scheme, _, params = challenge.partition(" ")
    login = credentials(host)
    if scheme.lower() == "basic":
        if not login:
            raise RegistryError(f"{host} wants Basic auth and no credentials are configured")
        return f"Basic {login}"
    fields = dict(re.findall(r'(\w+)="([^"]*)"', params))
    realm = fields.pop("realm", "")
    if scheme.lower() != "bearer" or not realm:
        raise RegistryError(f"{host} sent an unsupported auth challenge: {scheme or 'none'}")
    fields.setdefault("scope", f"repository:{repo}:pull")
    status, _, body = request(f"{realm}?{urllib.parse.urlencode(fields)}", {}, f"Basic {login}" if login else None)
    try:
        answer = json.loads(body)
        return f"Bearer {answer.get('token') or answer['access_token']}"
    except (ValueError, KeyError, AttributeError) as exc:
        raise RegistryError(f"the token endpoint of {host} answered {status} without a token") from exc


def _read(ref: str, kind: str, name: str) -> tuple[str, dict[str, Any]]:
    host, repo, _ = split_ref(ref)
    url = f"{scheme_for(host)}://{host}/v2/{repo}/{kind}/{name}"
    headers = {"Accept": ACCEPT}
    status, reply, body = request(url, headers)
    if status == 401:
        status, reply, body = request(url, headers, authorization(reply.get("WWW-Authenticate", ""), host, repo))
    if status != 200:
        raise RegistryError(f"{url} answered {status}")
    digest = "sha256:" + hashlib.sha256(body).hexdigest()
    for announced in (reply.get("Docker-Content-Digest"), name if name.startswith("sha256:") else None):
        if announced and announced != digest:
            raise RegistryError(f"{url} announced {announced} but its bytes hash to {digest}")
    try:
        content = json.loads(body)
    except ValueError as exc:
        raise RegistryError(f"{url} served no JSON") from exc
    if not isinstance(content, dict):
        raise RegistryError(f"{url} served no JSON object")
    return digest, content


def manifest(ref: str) -> tuple[str, dict[str, Any]]:
    """The digest and the content of what the registry serves for a reference: an image's manifest or an index."""
    return _read(ref, "manifests", split_ref(ref)[2])


def image_config(ref: str, digest: str) -> dict[str, Any]:
    """The config blob that an image's manifest names."""
    return _read(ref, "blobs", digest)[1]

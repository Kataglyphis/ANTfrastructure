"""Select the newest stable RustDesk installer from GitHub release JSON."""

from __future__ import annotations

import argparse
import json
import re
import sys
from typing import Any
from urllib.parse import urlparse

_ARCHITECTURES = {
    "linux": {
        "amd64": "x86_64",
        "x64": "x86_64",
        "x86_64": "x86_64",
        "aarch64": "aarch64",
        "arm64": "aarch64",
        "riscv64": "riscv64",
    },
    "windows": {
        "amd64": "x86_64",
        "x64": "x86_64",
        "x86_64": "x86_64",
        "aarch64": "aarch64",
        "arm64": "aarch64",
    },
}
_RELEASE_VERSION = re.compile(r"^[vV]?(\d+(?:\.\d+)*)$")
_INSTALLED_VERSION = re.compile(r"^(?:(\d+):)?[vV]?(\d+(?:\.\d+)*)([-+].+)?$")
# A Debian revision, or the build number the Windows executable reports (1.5.3+71).
_PACKAGING_REVISION = re.compile(r"^(?:-\d[A-Za-z0-9.+~]*|\+\d+)$")
_SHA256_DIGEST = re.compile(r"^sha256:([0-9a-f]{64})$")


def _trim_zeroes(parts: tuple[int, ...]) -> tuple[int, ...]:
    while len(parts) > 1 and parts[-1] == 0:
        parts = parts[:-1]
    return parts


def _release_parts(value: str) -> tuple[int, ...]:
    match = _RELEASE_VERSION.fullmatch(value.strip())
    if match is None:
        raise ValueError(f"invalid RustDesk release version {value!r}")
    return _trim_zeroes(tuple(int(part) for part in match.group(1).split(".")))


def _installed_parts(value: str) -> tuple[int, tuple[int, ...], str]:
    match = _INSTALLED_VERSION.fullmatch(value.strip())
    if match is None:
        raise ValueError(f"invalid RustDesk installed version {value!r}")
    parts = _trim_zeroes(tuple(int(part) for part in match.group(2).split(".")))
    return int(match.group(1) or 0), parts, match.group(3) or ""


def _parts(value: str, *, installed: bool = False) -> tuple[int, ...]:
    return _installed_parts(value)[1] if installed else _release_parts(value)


def _compare_numeric(left: tuple[int, ...], right: tuple[int, ...]) -> int:
    width = max(len(left), len(right))
    left += (0,) * (width - len(left))
    right += (0,) * (width - len(right))
    return (left > right) - (left < right)


def compare_versions(installed: str, target: str) -> int:
    """Compare installed packaging metadata with a stable upstream numeric release."""
    epoch, left, suffix = _installed_parts(installed)
    right = _release_parts(target)
    comparison = _compare_numeric(left, right)
    if comparison == 0:
        return 0 if not suffix or _PACKAGING_REVISION.fullmatch(suffix) else 1
    if epoch:
        return 1
    return comparison


def _architecture(platform: str, architecture: str) -> str:
    try:
        return _ARCHITECTURES[platform][architecture.strip().lower()]
    except KeyError:
        supported = ", ".join(sorted(_ARCHITECTURES.get(platform, {})))
        raise ValueError(f"unsupported {platform} architecture {architecture!r}; expected one of {supported}") from None


def _asset_name(version: str, platform: str, architecture: str, variant: str) -> str:
    if platform == "windows":
        if variant != "plain":
            raise ValueError("Windows RustDesk updates support only the plain MSI variant")
        return f"rustdesk-{version}-{architecture}.msi"
    if variant == "unattended-wayland":
        return f"rustdesk-unattended-wayland-{version}-{architecture}.deb"
    if variant == "plain":
        return f"rustdesk-{version}-{architecture}.deb"
    raise ValueError(f"unsupported Linux RustDesk variant {variant!r}")


def _release_version(release: dict[str, Any]) -> tuple[str, str] | None:
    tag = release.get("tag_name")
    if not isinstance(tag, str):
        return None
    match = _RELEASE_VERSION.fullmatch(tag.strip())
    if match is None:
        return None
    return tag.strip(), match.group(1)


def _validated_asset(asset: dict[str, Any], name: str, tag: str) -> tuple[str, str]:
    digest = asset.get("digest")
    match = _SHA256_DIGEST.fullmatch(digest if isinstance(digest, str) else "")
    if match is None:
        raise ValueError(f"{name} has no valid GitHub sha256 digest; refusing to download it")
    url = asset.get("browser_download_url")
    if not isinstance(url, str):
        raise TypeError(f"{name} has no download URL; refusing to download it")
    parsed = urlparse(url)
    expected_path = f"/rustdesk/rustdesk/releases/download/{tag}/{name}"
    if (
        parsed.scheme != "https"
        or parsed.netloc != "github.com"
        or parsed.path != expected_path
        or parsed.params
        or parsed.query
        or parsed.fragment
    ):
        raise ValueError(f"{name} has an unexpected download URL; refusing to download it")
    return url, match.group(1)


def select_release(
    payload: Any,
    platform: str,
    architecture: str,
    variant: str,
    installed_version: str,
) -> dict[str, Any]:
    """Return the newest stable release with the exact installer and its version gate."""
    platform = platform.strip().lower()
    if platform not in _ARCHITECTURES:
        raise ValueError(f"unsupported platform {platform!r}")
    variant = variant.strip().lower()
    asset_architecture = _architecture(platform, architecture)
    _parts(installed_version, installed=True)
    releases = [payload] if isinstance(payload, dict) else payload
    if not isinstance(releases, list) or any(not isinstance(release, dict) for release in releases):
        raise TypeError("GitHub release JSON must be an object or a list of objects")

    candidates: list[tuple[tuple[int, ...], str, str, dict[str, Any]]] = []
    for release in releases:
        if release.get("draft", False) or release.get("prerelease", False):
            continue
        identified = _release_version(release)
        if identified is None:
            continue
        tag, version = identified
        name = _asset_name(version, platform, asset_architecture, variant)
        assets = release.get("assets", [])
        if not isinstance(assets, list):
            raise TypeError(f"RustDesk release {tag} has an invalid assets list")
        matches = [asset for asset in assets if isinstance(asset, dict) and asset.get("name") == name]
        if len(matches) > 1:
            raise ValueError(f"RustDesk release {tag} contains duplicate {name} assets")
        if matches:
            candidates.append((_parts(version), tag, version, matches[0]))

    if not candidates:
        example = _asset_name("X.Y.Z", platform, asset_architecture, variant)
        raise ValueError(
            f"no stable RustDesk release contains the {platform} {asset_architecture} {variant} asset; "
            f"expected a name like {example}"
        )
    candidates.sort(key=lambda candidate: candidate[0], reverse=True)
    _, tag, version, asset = candidates[0]
    name = _asset_name(version, platform, asset_architecture, variant)
    url, sha256 = _validated_asset(asset, name, tag)
    comparison = compare_versions(installed_version, version)
    return {
        "version": version,
        "tag": tag,
        "asset": name,
        "url": url,
        "sha256": sha256,
        "architecture": asset_architecture,
        "variant": variant,
        "installed_version": installed_version.strip(),
        "installed_matches": comparison == 0,
        "update_needed": comparison < 0,
        "downgrade_blocked": comparison > 0,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=sorted(_ARCHITECTURES), required=True)
    parser.add_argument("--arch", required=True)
    parser.add_argument("--variant", choices=("plain", "unattended-wayland"), default="plain")
    parser.add_argument("--installed-version", required=True)
    args = parser.parse_args()
    try:
        payload = json.load(sys.stdin)
        result = select_release(payload, args.platform, args.arch, args.variant, args.installed_version)
    except (json.JSONDecodeError, TypeError, ValueError) as error:
        print(f"rustdesk-release: {error}", file=sys.stderr)
        return 2
    print(json.dumps(result, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())

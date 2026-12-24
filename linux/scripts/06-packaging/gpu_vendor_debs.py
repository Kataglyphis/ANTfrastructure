"""Record the SHA-256 of every vendor .deb a GPU stage installed, as apt's signed index or the staged file names it.

See docs/third-party-licenses.md#gpu-runtime-provenance
"""
from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
from collections.abc import Callable
from pathlib import Path, PurePosixPath

RECORD = PurePosixPath("/usr/share/doc/kataglyphis-gpu-debs")
HEADER = "package\tversion\tarchitecture\tsha256\tevidence"
# Maintainer domain or package name; either marks a package as the vendor's.
VENDORS = {
    "nvidia": (re.compile(r"@nvidia\.com"), re.compile(r"^(cuda-|libcudnn|libnccl|libnvinfer|libnvonnxparsers|tensorrt)")),
    "amd": (re.compile(r"@amd\.com"), re.compile(r"^amdrocm")),
}
FIELDS = "${db:Status-Status}\t${Package}\t${Version}\t${Architecture}\t${source:Package}\t${source:Version}\t${Maintainer}\n"
SHA256 = re.compile(r"[0-9a-f]{64}")
Key = tuple[str, str, str]


class DebError(Exception):
    """A vendor package's .deb cannot be named by its hash."""


def vendor_packages(vendor: str, listing: str) -> list[dict[str, str]]:
    """Installed packages of `dpkg-query -W -f FIELDS` output whose maintainer or name marks them as the vendor's."""
    by_maintainer, by_name = VENDORS[vendor]
    rows = []
    for line in listing.splitlines():
        status, package, version, arch, source, source_version, maintainer = (line.split("\t") + [""] * 7)[:7]
        if status == "installed" and (by_maintainer.search(maintainer) or by_name.search(package)):
            rows.append({"package": package, "version": version, "architecture": arch,
                         "source": source or package, "source_version": source_version or version, "maintainer": maintainer})
    return sorted(rows, key=lambda row: row["package"])


def index_paragraphs(text: str) -> list[dict[str, str]]:
    """The fields of each paragraph `apt-cache show` printed."""
    return [dict(line.split(": ", 1) for line in paragraph.splitlines() if ": " in line and not line.startswith(" "))
            for paragraph in text.split("\n\n")]


def index_sha256(key: Key, paragraphs: list[dict[str, str]]) -> str:
    """The SHA256 field of the index paragraph for exactly this version; repositories that disagree fail."""
    found = {fields["SHA256"].strip() for fields in paragraphs
             if (fields.get("Package"), fields.get("Version"), fields.get("Architecture")) == key and "SHA256" in fields}
    if len(found) > 1:
        raise DebError(f"{key[0]} {key[1]}: the apt indexes list {len(found)} different .deb hashes")
    return found.pop() if found else ""


def file_sha256(deb: Path) -> tuple[Key, str]:
    fields = [subprocess.run(["dpkg-deb", "-f", str(deb), name], check=True, capture_output=True, text=True).stdout.strip()
              for name in ("Package", "Version", "Architecture")]
    with deb.open("rb") as stream:
        return (fields[0], fields[1], fields[2]), hashlib.file_digest(stream, "sha256").hexdigest()


def rows(vendor: str, listing: str, show: Callable[[list[str]], str], debs: list[Path]) -> list[str]:
    """One record row per installed vendor package; one the index and the staged files both miss fails."""
    staged = dict(file_sha256(deb) for deb in debs)
    keys: list[Key] = [(row["package"], row["version"], row["architecture"]) for row in vendor_packages(vendor, listing)]
    if not keys:
        raise DebError(f"no installed {vendor} package: nothing to record")
    # One call for all: apt loads its whole index on every start.
    paragraphs = index_paragraphs(show([f"{package}:{arch}={version}" for package, version, arch in keys]))
    out, missing = [], []
    for key in keys:
        sha, evidence = index_sha256(key, paragraphs), "apt-index"
        if not sha and key in staged:
            sha, evidence = staged[key], "staged-file"
        if not SHA256.fullmatch(sha):
            missing.append(f"{key[0]} {key[1]}")
            continue
        out.append("\t".join((*key, sha, evidence)))
    if missing:
        raise DebError(f"no .deb hash for {len(missing)} {vendor} package(s): {', '.join(missing)}")
    return out


def read(root: Path, vendor: str) -> dict[Key, str]:
    """{(package, version, architecture): sha256} from the record a GPU stage left under root."""
    path = root / str(RECORD).lstrip("/") / f"{vendor}.tsv"
    if not path.is_file():
        raise DebError(f"{path} is missing: the GPU stage recorded no {vendor} .deb hashes")
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0] != HEADER:
        raise DebError(f"{path} does not start with its header")
    record = {}
    for line in lines[1:]:
        package, version, arch, sha, _ = (line.split("\t") + [""] * 5)[:5]
        if not SHA256.fullmatch(sha):
            raise DebError(f"{path}: {package} {version} has no SHA-256")
        record[(package, version, arch)] = sha
    return record


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("vendor", choices=sorted(VENDORS))
    parser.add_argument("--deb", type=Path, action="append", default=[], help="a staged .deb that dpkg installed with no index behind it")
    parser.add_argument("--dest", type=Path, default=Path("/"))
    args = parser.parse_args(argv)
    try:
        listing = subprocess.run(["dpkg-query", "-W", "-f", FIELDS], check=True, capture_output=True, text=True).stdout
        def show(specs: list[str]) -> str:
            return subprocess.run(["apt-cache", "show", *specs], check=True, capture_output=True, text=True).stdout
        lines = rows(args.vendor, listing, show, [deb for deb in args.deb if deb.is_file()])
        out = args.dest / str(RECORD).lstrip("/") / f"{args.vendor}.tsv"
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(HEADER + "\n" + "".join(line + "\n" for line in sorted(lines)), encoding="utf-8")
    except (DebError, OSError, subprocess.CalledProcessError) as error:
        print(f"GPU-DEBS FAIL: {error}", file=sys.stderr)
        return 1
    print(f"GPU-DEBS {args.vendor}: {len(lines)} .deb hashes -> {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

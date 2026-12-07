"""Record what a GPU stack's vendor packages put in the image: identity, shipped shared objects and notice texts.

See docs/third-party-licenses.md#gpu-runtime-provenance
"""
from __future__ import annotations

import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path, PurePosixPath

RECORD = PurePosixPath("/usr/share/doc/kataglyphis-gpu-runtime")
# Maintainer domain or package name; either marks a package as the vendor's.
VENDORS = {
    "nvidia": (re.compile(r"@nvidia\.com"), re.compile(r"^(cuda-|libcudnn|libnccl|libnvinfer|libnvonnxparsers|tensorrt)")),
    "amd": (re.compile(r"@amd\.com"), re.compile(r"^amdrocm")),
}
SHARED = re.compile(r"\.so(\.\d+)*$")
NOTICE = re.compile(r"^(licen[cs]e|eula|notices?|copying|copyright|third[-_]?party[-_]?notices?)([-_.].*)?$", re.IGNORECASE)
NOT_NOTICE = re.compile(r"\.(h|hpp|c|cc|cpp|py|cmake|json|sh)$", re.IGNORECASE)
FIELDS = "${db:Status-Status}\t${Package}\t${Version}\t${Architecture}\t${source:Package}\t${source:Version}\t${Maintainer}\n"


class ProvenanceError(Exception):
    """The vendor packages cannot be recorded."""


def digest(path: Path, name: str) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, name).hexdigest()


def query(args: argparse.Namespace, *rest: str) -> str:
    command = [args.dpkg_query, f"--admindir={args.root / 'var/lib/dpkg'}", *rest]
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


def inside(root: Path, listed: str) -> tuple[PurePosixPath, bool]:
    """The image path `listed` names with every link read under root, and whether its last part is a link."""
    real, hops = PurePosixPath("/"), 0
    parts = list(PurePosixPath(listed).parts[1:])
    last = False
    while parts:
        part = parts.pop(0)
        here = real.parent if part == ".." else real / part
        host = root / str(here).lstrip("/")
        last = not parts and host.is_symlink()
        if host.is_symlink() and parts:
            hops += 1
            if hops > 40:
                raise ProvenanceError(f"{listed}: a link loop under {root}")
            target = PurePosixPath(os.readlink(host))
            parts = list((target if target.is_absolute() else real / target).parts[1:]) + parts
            real = PurePosixPath("/")
        else:
            real = here
    return real, last


def vendor_packages(args: argparse.Namespace) -> list[dict[str, str]]:
    """Installed packages whose maintainer or name marks them as the vendor's."""
    by_maintainer, by_name = VENDORS[args.vendor]
    rows = []
    for line in query(args, "-W", "-f", FIELDS).splitlines():
        status, package, version, arch, source, source_version, maintainer = (line.split("\t") + [""] * 7)[:7]
        if status == "installed" and (by_maintainer.search(maintainer) or by_name.search(package)):
            rows.append({"package": package, "version": version, "architecture": arch,
                         "source": source or package, "source_version": source_version or version, "maintainer": maintainer})
    if not rows:
        raise ProvenanceError(f"no installed {args.vendor} package: nothing to record")
    return sorted(rows, key=lambda row: row["package"])


def package_md5sums(root: Path, row: dict[str, str]) -> dict[str, str]:
    info = root / "var/lib/dpkg/info"
    for name in (f"{row['package']}:{row['architecture']}.md5sums", f"{row['package']}.md5sums"):
        if (info / name).is_file():
            pairs = (line.split(None, 1) for line in (info / name).read_text().splitlines() if line.strip())
            return {"/" + rel.strip(): md5 for md5, rel in pairs}
    return {}


def record_package(args: argparse.Namespace, row: dict[str, str], out: Path) -> tuple[list[str], list[str]]:
    """Rows for the package's shared objects the image ships and its notice texts, which are copied below out/notices/."""
    sums = package_md5sums(args.root, row)
    libraries, notices = [], []
    for listed in query(args, "-L", row["package"]).splitlines():
        if not listed.startswith("/"):
            continue
        real, link = inside(args.root, listed)
        path = args.root / str(real).lstrip("/")
        if link or not path.is_file():
            continue
        if SHARED.search(path.name):
            shipped = args.dest / str(real).lstrip("/")
            if not shipped.is_file():
                continue
            sha = digest(path, "sha256")
            pristine = "-" if listed not in sums else ("yes" if sums[listed] == digest(path, "md5") else "no")
            state = "yes" if digest(shipped, "sha256") == sha else "replaced"
            libraries.append(f"{sha}\t{pristine}\t{state}\t{row['package']}\t{real}")
        elif NOTICE.match(path.name) and not NOT_NOTICE.search(path.name):
            stored = PurePosixPath("notices") / row["package"] / listed.lstrip("/").replace("/", "__")
            (out / stored).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, out / stored)
            notices.append(f"{digest(out / stored, 'sha256')}\t{row['package']}\t{listed}\t{stored}")
    return libraries, notices


def write(args: argparse.Namespace) -> None:
    out = args.dest / str(RECORD).lstrip("/") / args.vendor
    if out.exists():
        raise ProvenanceError(f"{out} exists: the record is written once")
    out.mkdir(parents=True)
    packages, libraries, notices = [], [], []
    for row in vendor_packages(args):
        packages.append("\t".join(row[k] for k in ("package", "version", "architecture", "source", "source_version", "maintainer")))
        found = record_package(args, row, out)
        libraries += found[0]
        notices += found[1]
    if not any(line.split("\t")[2] == "yes" for line in libraries):
        raise ProvenanceError(f"the image ships none of the {args.vendor} packages' shared objects as packaged")
    if not notices:
        raise ProvenanceError(f"the {args.vendor} packages own no license or notice text")
    for name, header, lines in (
            ("packages.tsv", "package\tversion\tarchitecture\tsource\tsource_version\tmaintainer", packages),
            ("libraries.tsv", "sha256\tpristine\tshipped\tpackage\tpath", libraries),
            ("notices.tsv", "sha256\tpackage\tpath\tstored", notices)):
        (out / name).write_text(header + "\n" + "".join(line + "\n" for line in sorted(lines)), encoding="utf-8")
    print(f"GPU-PROVENANCE {args.vendor}: {len(packages)} packages, {len(libraries)} shipped shared objects "
          f"({sum(line.split(chr(9))[2] != 'yes' for line in libraries)} replaced), {len(notices)} notice texts -> {out}")


def arguments(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("vendor", choices=sorted(VENDORS))
    parser.add_argument("--root", type=Path, default=Path("/"), help="the tree whose dpkg database installed the stack")
    parser.add_argument("--dest", type=Path, default=Path("/"), help="the image the stack was copied into")
    parser.add_argument("--dpkg-query", default="dpkg-query")
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = arguments(argv)
    try:
        write(args)
    except (ProvenanceError, OSError, subprocess.CalledProcessError, ValueError) as error:
        print(f"GPU-PROVENANCE FAIL: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

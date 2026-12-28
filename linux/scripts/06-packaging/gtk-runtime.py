#!/usr/bin/env python3
"""Stage the licence texts of the GTK closure and compile the GSettings schemas it reads."""

import argparse
import functools
import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

LIB_DIR = "runtime/lib"
SCHEMA_DIR = "runtime/share/glib-2.0/schemas"
LICENCE_DIR = "licenses/gtk-runtime"
NOTICES = "notices.tsv"
HEADER = "sha256\tpackage\tpath\tstored"
# The image's own GCC, which no package owns, keeps this under its prefix; the text names GPL 3 as well.
GCC_TEXT = "share/licenses/gcc-runtime/COPYING.RUNTIME"
SCHEMA_GLOB = "org.gtk.Settings.*.gschema.xml"
EXCEPTION = "GCC-RLE-3.1"
# Each package's own copyright file, by its name: MIT and BSD ask for the notice itself.
COPYRIGHTS = "copyright/"
EXCEPTION_NAME = re.compile(r"GCC Runtime Library Exception")
# The exception's heading and the last sentence of its section 2, as the copyright files print them.
EXCEPTION_START = "GCC RUNTIME LIBRARY EXCEPTION"
EXCEPTION_END = "requirements of the license of GCC."
# The lookahead keeps "version 2.1." at a sentence end and rejects a longer number.
VERSION = r"(2\.1|2\.0|2|3\.0|3)(?!\d|\.\d)"
TEXT_VERSION = re.compile(rf"(?:LGPL[-(), ]*(?:version )?|Lesser General Public License[^.]*?version ){VERSION}")
MENTION = re.compile(r"LGPL|Lesser General Public")
# GPL-2+, GPL-3.0, GPLv3 and "GPL version 3"; LGPL-2.1 is not a GPL mention.
GPL_PREFIX = r"(?<![A-Za-z])GPL(?:-|v| version |-version )?|(?<!Lesser )(?<!Library )General Public License,? version "
GPL_VERSION = re.compile(rf"(?:{GPL_PREFIX})(2|3)(?:\.0)?(?!\d|\.\d)")
GPL_MENTION = re.compile(r"(?<![A-Za-z])GPL(?![A-Za-z])|(?<!Lesser )(?<!Library )General Public License")
Row = tuple[str, str, str]


class Refused(Exception):
    """A closure file whose licence cannot be staged; the message names it."""


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def normalise(version: str) -> str:
    return {"2.0": "2", "3.0": "3"}.get(version, version)


def kind(stored: str) -> str:
    names = {EXCEPTION: "the GCC runtime exception"}
    return "under its own terms" if stored.startswith(COPYRIGHTS) else names.get(stored, stored.split("-", 1)[0])


def owner_of(path: str, dpkg_query: str) -> str | None:
    """The package that owns a file, or the prefix of the image's own GCC."""
    prefix = Path(path).parent.parent
    if (prefix / GCC_TEXT).is_file():
        return str(prefix)
    try:
        listed = subprocess.run([dpkg_query, "-S", path], capture_output=True, text=True, check=False).stdout
    except OSError as err:
        raise Refused(f"cannot run {dpkg_query}: {err}") from err
    first = listed.splitlines()[0] if listed.strip() else ""
    return first.split(":", 1)[0].strip() or None


def copyright_path(package: str, doc_root: str) -> Path:
    return Path(package) / GCC_TEXT if package.startswith("/") else Path(doc_root) / package / "copyright"


@functools.cache
def copyright_text(package: str, doc_root: str) -> str:
    copyright_file = copyright_path(package, doc_root)
    if not copyright_file.is_file():
        raise Refused(f"no copyright file for {package} at {copyright_file}")
    return copyright_file.read_text(encoding="utf-8", errors="replace")


@functools.cache
def lgpl_versions(package: str, doc_root: str) -> tuple[str, ...]:
    """The LGPL versions a package's copyright names; a bare LGPL mention with no version is refused."""
    text = " ".join(copyright_text(package, doc_root).split())
    found = {normalise(version) for version in TEXT_VERSION.findall(text)}
    if not found and MENTION.search(text):
        raise Refused(f"{package} names the LGPL without a version in {copyright_path(package, doc_root)}")
    return tuple(sorted(found))


@functools.cache
def gpl_versions(package: str, doc_root: str) -> tuple[str, ...]:
    """The GPL versions a package's copyright names; a bare GPL mention with no version is refused."""
    text = " ".join(copyright_text(package, doc_root).split())
    found = set(GPL_VERSION.findall(text))
    if not found and GPL_MENTION.search(text):
        raise Refused(f"{package} names the GPL without a version in {copyright_path(package, doc_root)}")
    return tuple(sorted(found))


@functools.cache
def exception_text(package: str, doc_root: str) -> str:
    """The GCC Runtime Library Exception section, cut from the package's copyright file by its markers."""
    lines = copyright_text(package, doc_root).splitlines()
    missing = f"{package} names the GCC Runtime Library Exception without its text in {copyright_path(package, doc_root)}"
    starts = [i for i, line in enumerate(lines) if line.strip() == EXCEPTION_START]
    if len(starts) != 1:
        raise Refused(missing)
    ends = [i for i in range(starts[0], len(lines)) if EXCEPTION_END in lines[i]]
    if not ends:
        raise Refused(missing)
    return "\n".join(lines[starts[0]:ends[0] + 1]) + "\n"


@functools.cache
def licence_texts(package: str, doc_root: str) -> tuple[str, ...]:
    """Every licence text a package's copyright names, by the file name its notice row carries."""
    names = {f"LGPL-{version}" for version in lgpl_versions(package, doc_root)}
    names |= {f"GPL-{version}" for version in gpl_versions(package, doc_root)}
    if EXCEPTION_NAME.search(copyright_text(package, doc_root)):
        exception_text(package, doc_root)
        names.add(EXCEPTION)
    if not package.startswith("/"):
        names.add(COPYRIGHTS + package)
    return tuple(sorted(names))


def needed(path: Path, readelf: str) -> set[str]:
    """The sonames an ELF file asks for; any other file asks for none."""
    with path.open("rb") as stream:
        if stream.read(4) != b"\x7fELF":
            return set()
    try:
        listed = subprocess.run([readelf, "-d", str(path)], capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError) as err:
        raise Refused(f"cannot read what {path} needs: {err}") from err
    return set(re.findall(r"\(NEEDED\).*\[(.+)\]", listed))


def reached(bundle: Path, roots: list[str], copies: list[tuple[str, str]], readelf: str) -> list[tuple[str, str]]:
    """The copies that the roots need, directly or through each other; the app's own notices cover the rest."""
    todo = [path for root in roots for path in [bundle / root, *(bundle / root).rglob("*")] if path.is_file()]
    copied, seen = {soname for soname, _ in copies}, {path.name for path in todo}
    while todo:
        for soname in needed(todo.pop(), readelf) - seen:
            seen.add(soname)
            if soname in copied:
                todo.append(bundle / LIB_DIR / soname)
    found = [row for row in copies if row[0] in seen]
    if not found:
        raise Refused(f"{', '.join(roots)} in the bundle need none of the copied libraries")
    return found


def library_rows(copies: list[tuple[str, str]], doc_root: str, dpkg_query: str) -> list[Row]:
    rows: list[Row] = []
    for soname, source in copies:
        package = owner_of(source, dpkg_query)
        if package is None:
            raise Refused(f"{soname} ({source}) belongs to no package, so its licence cannot be read")
        try:
            texts = licence_texts(package, doc_root)
        except Refused as err:
            raise Refused(f"{soname}: {err}") from err
        rows += [(package, f"{LIB_DIR}/{soname}", text) for text in texts]
    return rows


def schema_sources(source: str) -> list[Path]:
    xmls = sorted(Path(source).glob(SCHEMA_GLOB))
    if not xmls:
        raise Refused(f"no GTK schema matching {SCHEMA_GLOB} in {source}")
    return xmls


def schema_rows(xmls: list[Path], doc_root: str, dpkg_query: str) -> list[Row]:
    rows: set[Row] = set()
    for xml in xmls:
        package = owner_of(str(xml), dpkg_query)
        if package is None:
            raise Refused(f"{xml} belongs to no package, so its licence cannot be read")
        rows |= {(package, f"{SCHEMA_DIR}/gschemas.compiled", text) for text in licence_texts(package, doc_root)}
    return sorted(rows)


def compile_schemas(xmls: list[Path], target: Path) -> None:
    target.mkdir(parents=True, exist_ok=True)
    # glib-compile-schemas compiles a whole directory; the copy keeps the other GLib schemas out.
    with tempfile.TemporaryDirectory() as only_gtk:
        for xml in xmls:
            shutil.copy(xml, only_gtk)
        try:
            subprocess.run(["glib-compile-schemas", "--targetdir", str(target), only_gtk], check=True)
        except (OSError, subprocess.CalledProcessError) as err:
            raise Refused(f"glib-compile-schemas did not compile the GTK schemas: {err}") from err


def stage(rows: list[Row], out: Path, common_root: str, doc_root: str) -> None:
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    for stored in sorted({text for _, _, text in rows}):
        if stored == EXCEPTION:
            package = next(package for package, _, text in rows if text == EXCEPTION)
            (out / stored).write_text(exception_text(package, doc_root), encoding="utf-8")
            continue
        if stored.startswith(COPYRIGHTS):
            (out / COPYRIGHTS).mkdir(exist_ok=True)
            shutil.copyfile(copyright_path(stored.removeprefix(COPYRIGHTS), doc_root), out / stored)
            continue
        source = Path(common_root) / stored
        if not source.is_file():
            needed = ", ".join(sorted({path for _, path, text in rows if text == stored}))
            raise Refused(f"no {stored} text at {source}, needed by {needed}")
        shutil.copyfile(source, out / stored)
    lines = [HEADER]
    for package, path, stored in rows:
        lines.append(f"{digest(out / stored)}\t{package}\t{path}\t{stored}")
    (out / NOTICES).write_text("\n".join(lines) + "\n", encoding="utf-8")


def read_notices(notices: Path) -> list[tuple[str, ...]]:
    rows = []
    for line in notices.read_text(encoding="utf-8").splitlines()[1:]:
        fields = line.split("\t")
        if len(fields) != 4:
            raise Refused(f"malformed row in {notices}: {line!r}")
        rows.append(tuple(fields))
    return rows


def verify(bundle: Path, rows: list[Row], out: Path) -> None:
    notices = out / NOTICES
    if not notices.is_file():
        raise Refused(f"no GTK runtime notices at {notices}")
    recorded = read_notices(notices)
    for want, _, path, stored in recorded:
        if not (out / stored).is_file() or digest(out / stored) != want:
            raise Refused(f"{stored} does not match its notices.tsv row for {path}")
        if not (bundle / path).is_file():
            raise Refused(f"the notice for {path} names a file the bundle does not ship")
    have = {(package, path, stored) for _, package, path, stored in recorded}
    for package, path, stored in rows:
        if (package, path, stored) not in have:
            raise Refused(f"{path} is {kind(stored)} ({package}) and has no staged text {stored}")


def read_copies(copies: str) -> list[tuple[str, str]]:
    pairs = []
    for line in Path(copies).read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        fields = line.split("\t")
        if len(fields) != 2:
            raise Refused(f"malformed copies row: {line!r}")
        pairs.append((fields[0], fields[1]))
    return pairs


def run(args: argparse.Namespace) -> int:
    bundle = Path(args.bundle)
    out = bundle / LICENCE_DIR
    xmls = schema_sources(args.schema_source)
    copies = read_copies(args.copies)
    if args.root:
        copies = reached(bundle, args.root, copies, args.readelf)
    rows = library_rows(copies, args.doc_root, args.dpkg_query)
    rows += schema_rows(xmls, args.doc_root, args.dpkg_query)
    if args.command == "stage":
        compile_schemas(xmls, bundle / SCHEMA_DIR)
        stage(rows, out, args.common_root, args.doc_root)
    verify(bundle, rows, out)
    texts = sorted({text for _, _, text in rows})
    shared = [text for text in texts if not text.startswith(COPYRIGHTS)]
    print(f"GTK runtime licences: {len(rows)} notice rows, texts {' '.join(shared)}, {len(texts) - len(shared)} copyright files")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Stage or verify the GTK runtime's licence texts and schemas.")
    parser.add_argument("command", choices=("stage", "verify"))
    parser.add_argument("--bundle", required=True)
    parser.add_argument("--copies", required=True, help="soname<TAB>source rows from elf-closure.sh --copies")
    parser.add_argument("--doc-root", default="/usr/share/doc")
    parser.add_argument("--common-root", default="/usr/share/common-licenses")
    parser.add_argument("--schema-source", default="/usr/share/glib-2.0/schemas")
    parser.add_argument("--dpkg-query", default="dpkg-query")
    parser.add_argument("--root", action="append", help="bundle path; only copies that these need count, all without one")
    parser.add_argument("--readelf", default="readelf")
    args = parser.parse_args(argv)
    try:
        return run(args)
    except Refused as err:
        print(f"ERROR: {err}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Stage the LGPL texts of the GTK closure and compile the GSettings schemas it reads."""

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
SCHEMA_GLOB = "org.gtk.Settings.*.gschema.xml"
# The lookahead keeps "version 2.1." at a sentence end and rejects a longer number.
VERSION = r"(2\.1|2\.0|2|3\.0|3)(?!\d|\.\d)"
TEXT_VERSION = re.compile(rf"(?:LGPL[-(), ]*(?:version )?|Lesser General Public License[^.]*?version ){VERSION}")
MENTION = re.compile(r"LGPL|Lesser General Public")


class Refused(Exception):
    """A closure file whose licence cannot be staged; the message names it."""


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def normalise(version):
    return {"2.0": "2", "3.0": "3"}.get(version, version)


def owner_of(path, dpkg_query):
    try:
        listed = subprocess.run([dpkg_query, "-S", path], capture_output=True, text=True, check=False).stdout
    except OSError as err:
        raise Refused(f"cannot run {dpkg_query}: {err}") from err
    first = listed.splitlines()[0] if listed.strip() else ""
    return first.split(":", 1)[0].strip() or None


@functools.lru_cache(maxsize=None)
def lgpl_versions(package, doc_root):
    """The LGPL versions a package's copyright names; a bare LGPL mention with no version is refused."""
    copyright_file = Path(doc_root) / package / "copyright"
    if not copyright_file.is_file():
        raise Refused(f"no copyright file for {package} at {copyright_file}")
    text = " ".join(copyright_file.read_text(encoding="utf-8", errors="replace").split())
    found = {normalise(version) for version in TEXT_VERSION.findall(text)}
    if not found and MENTION.search(text):
        raise Refused(f"{package} names the LGPL without a version in {copyright_file}")
    return tuple(sorted(found))


def library_rows(copies, doc_root, dpkg_query):
    rows = []
    for soname, source in copies:
        package = owner_of(source, dpkg_query)
        if package is None:
            raise Refused(f"{soname} ({source}) belongs to no package, so its licence cannot be read")
        try:
            versions = lgpl_versions(package, doc_root)
        except Refused as err:
            raise Refused(f"{soname}: {err}") from err
        rows += [(package, f"{LIB_DIR}/{soname}", version) for version in versions]
    return rows


def schema_sources(source):
    xmls = sorted(Path(source).glob(SCHEMA_GLOB))
    if not xmls:
        raise Refused(f"no GTK schema matching {SCHEMA_GLOB} in {source}")
    return xmls


def schema_rows(xmls, doc_root, dpkg_query):
    rows = set()
    for xml in xmls:
        package = owner_of(str(xml), dpkg_query)
        if package is None:
            raise Refused(f"{xml} belongs to no package, so its licence cannot be read")
        rows |= {(package, f"{SCHEMA_DIR}/gschemas.compiled", version) for version in lgpl_versions(package, doc_root)}
    return sorted(rows)


def compile_schemas(xmls, target):
    target.mkdir(parents=True, exist_ok=True)
    # glib-compile-schemas compiles a whole directory; the copy keeps the other GLib schemas out.
    with tempfile.TemporaryDirectory() as only_gtk:
        for xml in xmls:
            shutil.copy(xml, only_gtk)
        try:
            subprocess.run(["glib-compile-schemas", "--targetdir", str(target), only_gtk], check=True)
        except (OSError, subprocess.CalledProcessError) as err:
            raise Refused(f"glib-compile-schemas did not compile the GTK schemas: {err}") from err


def stage(rows, out, common_root):
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    for version in sorted({version for _, _, version in rows}):
        source = Path(common_root) / f"LGPL-{version}"
        if not source.is_file():
            needed = ", ".join(sorted({path for _, path, wanted in rows if wanted == version}))
            raise Refused(f"no LGPL-{version} text at {source}, needed by {needed}")
        shutil.copyfile(source, out / f"LGPL-{version}")
    lines = [HEADER]
    for package, path, version in rows:
        lines.append(f"{digest(out / f'LGPL-{version}')}\t{package}\t{path}\tLGPL-{version}")
    (out / NOTICES).write_text("\n".join(lines) + "\n", encoding="utf-8")


def read_notices(notices):
    rows = []
    for line in notices.read_text(encoding="utf-8").splitlines()[1:]:
        fields = line.split("\t")
        if len(fields) != 4:
            raise Refused(f"malformed row in {notices}: {line!r}")
        rows.append(tuple(fields))
    return rows


def verify(bundle, rows, out):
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
    for package, path, version in rows:
        if (package, path, f"LGPL-{version}") not in have:
            raise Refused(f"{path} is LGPL ({package}) and has no staged text LGPL-{version}")


def read_copies(copies):
    pairs = []
    for line in Path(copies).read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        fields = line.split("\t")
        if len(fields) != 2:
            raise Refused(f"malformed copies row: {line!r}")
        pairs.append((fields[0], fields[1]))
    return pairs


def run(args):
    bundle = Path(args.bundle)
    out = bundle / LICENCE_DIR
    xmls = schema_sources(args.schema_source)
    rows = library_rows(read_copies(args.copies), args.doc_root, args.dpkg_query)
    rows += schema_rows(xmls, args.doc_root, args.dpkg_query)
    if args.command == "stage":
        compile_schemas(xmls, bundle / SCHEMA_DIR)
        stage(rows, out, args.common_root)
    verify(bundle, rows, out)
    texts = " ".join(f"LGPL-{version}" for version in sorted({version for _, _, version in rows}))
    print(f"GTK runtime licences: {len(rows)} notice rows, texts {texts}")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description="Stage or verify the GTK runtime's LGPL texts and schemas.")
    parser.add_argument("command", choices=("stage", "verify"))
    parser.add_argument("--bundle", required=True)
    parser.add_argument("--copies", required=True, help="soname<TAB>source rows from elf-closure.sh --copies")
    parser.add_argument("--doc-root", default="/usr/share/doc")
    parser.add_argument("--common-root", default="/usr/share/common-licenses")
    parser.add_argument("--schema-source", default="/usr/share/glib-2.0/schemas")
    parser.add_argument("--dpkg-query", default="dpkg-query")
    args = parser.parse_args(argv)
    try:
        return run(args)
    except Refused as err:
        print(f"ERROR: {err}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())

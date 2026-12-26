#!/usr/bin/env python3
"""CMAKE_CXX_COMPILER_LAUNCHER that imports listed headers as prebuilt GCC header units; see docs/gcc-header-units.md#what-it-is."""

import argparse
import contextlib
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from collections.abc import Generator, Iterable, Mapping

COMPILER = re.compile(r"^(g\+\+|gcc|c\+\+|cc)(-[0-9.]+)?$")
KINDS = ("c++-system-header", "c++-user-header")
TWO_TOKEN_FLAGS = frozenset({"-o", "-MF", "-MT", "-MQ", "-x"})
ONE_TOKEN_FLAGS = frozenset({"-c", "-MD", "-MMD", "-M", "-MP"})
INCLUDE_FLAGS = frozenset({"-I", "-isystem", "-iquote", "-idirafter"})
SOURCE_SUFFIXES = (".cpp", ".cc", ".cxx", ".c++", ".cppm", ".ixx", ".mxx", ".C")
# A waiter gives up instead of hanging behind a build that never ends.
LOCK_DEADLINE_S = 4 * 3600
LOCK_POLL_S = 0.5


class LauncherError(Exception):
    """A bad map, root or header unit; main prints it and exits 1."""


def split_command(command: list[str]) -> tuple[list[str], str, list[str]] | None:
    """Return (launcher prefix, compiler, compiler args), or None when no token is a GCC driver."""
    for index, token in enumerate(command):
        if COMPILER.match(os.path.basename(token)):
            return command[:index], token, command[index + 1 :]
    return None


def is_module_compile(args: list[str]) -> bool:
    """True for a module compile: -fmodules-ts, a file mapper and -c."""
    # No -fdeps test: CMake's module compile carries -fdeps-format as well.
    has_mapper = any(arg.startswith("-fmodule-mapper=") for arg in args)
    return "-fmodules-ts" in args and "-c" in args and has_mapper


def header_unit_flags(
    args: list[str],
    drop_define_prefixes: Iterable[str] = (),
    drop_flag_prefixes: Iterable[str] = (),
    drop_include_prefixes: Iterable[str] = (),
    canonical_flags: Mapping[str, str] | None = None,
) -> list[str]:
    """Flags for a header unit: no outputs, mapper, deps, sources, dropped macros, flags or include dirs."""
    # Only the header units take the canonical flags: the module compile keeps its own.
    canonical = canonical_flags or {}
    include_prefixes = tuple(drop_include_prefixes)
    flags, index = [], 0
    while index < len(args):
        arg = args[index]
        if arg in TWO_TOKEN_FLAGS:
            index += 2
            continue
        if arg in INCLUDE_FLAGS and index + 1 < len(args) and args[index + 1].startswith(include_prefixes):
            index += 2
            continue
        index += 1
        if arg in ONE_TOKEN_FLAGS or arg.startswith(("-fmodule-mapper", "-fdeps-")):
            continue
        if not arg.startswith("-") and arg.endswith(SOURCE_SUFFIXES):
            continue
        if arg.startswith("-D") and arg[2:].startswith(tuple(drop_define_prefixes)):
            continue
        if arg.startswith(tuple(drop_flag_prefixes)):
            continue
        if arg.startswith(tuple(flag + prefix for flag in INCLUDE_FLAGS for prefix in include_prefixes)):
            continue
        flags.append(canonical.get(arg, arg))
    return flags


def flags_key(flags: list[str]) -> str:
    """Sixteen hex digits naming one header-unit set."""
    return hashlib.sha256("\0".join(flags).encode("utf-8", "surrogateescape")).hexdigest()[:16]


def check_entry(entry: object) -> tuple[str, str, str]:
    """Validate one header map entry and return its (name, path, kind)."""
    if not isinstance(entry, dict) or set(entry) != {"name", "path", "kind"}:
        raise LauncherError(f"header map entry needs exactly name, path and kind: {entry!r}")
    name, header, kind = entry["name"], entry["path"], entry["kind"]
    if not isinstance(name, str) or not name:
        raise LauncherError(f"header map name must be a non-empty string: {name!r}")
    if kind not in KINDS:
        raise LauncherError(f"header map kind for {name} must be one of {KINDS}: {kind!r}")
    if not isinstance(header, str) or not os.path.isabs(header):
        raise LauncherError(f"header map path for {name} must be absolute: {header!r}")
    if not os.path.isfile(header):
        raise LauncherError(f"header map path for {name} does not exist: {header}")
    if any(char.isspace() for char in header):
        raise LauncherError(f"header map path for {name} has whitespace: {header}")
    return name, header, kind


def load_header_map(path: str) -> list[tuple[str, str, str]]:
    """Check the header map and return (name, path, kind) tuples in build order."""
    try:
        with open(path, encoding="utf-8") as handle:
            entries = json.load(handle)
    except (OSError, ValueError) as err:
        raise LauncherError(f"cannot read header map {path}: {err}") from err
    if not isinstance(entries, list) or not entries:
        raise LauncherError(f"header map {path} must be a non-empty JSON list")
    headers, seen = [], set()
    for entry in entries:
        name, header, kind = check_entry(entry)
        if header in seen:
            raise LauncherError(f"header map lists {header} twice")
        seen.add(header)
        headers.append((name, header, kind))
    return headers


def unit_lines(units: Mapping[str, str]) -> str:
    """One `<header> <gcm>` line per unit, the format of a module mapper."""
    return "".join(f"{header} {gcm}\n" for header, gcm in units.items())


def patched_mapper_text(original: str, units: Mapping[str, str]) -> str:
    """The module mapper with the units appended."""
    # A mapper without a final newline would join its last line to the first unit.
    if original and not original.endswith("\n"):
        original += "\n"
    return original + unit_lines(units)


def header_unit_command(
    prefix: list[str], compiler: str, flags: list[str], mapper: str, obj: str, kind: str, name: str
) -> list[str]:
    """One header-unit compile. -w: the project's -Werror must not fail on SDK headers."""
    return [
        *prefix,
        compiler,
        *flags,
        "-fmodules-ts",
        f"-fmodule-mapper={mapper}",
        "-w",
        "-c",
        "-o",
        obj,
        "-x",
        kind,
        name,
    ]


def read_listing(path: str) -> dict[str, str]:
    with open(path, encoding="utf-8") as handle:
        return dict(line.split(" ", 1) for line in handle.read().splitlines() if line)


def header_state(headers: list[tuple[str, str, str]]) -> str:
    """The map's entries and each header's own bytes; units are reused only while this text is the same."""
    lines = []
    for name, header, kind in headers:
        with open(header, "rb") as handle:
            lines.append(f"{hashlib.file_digest(handle, 'sha256').hexdigest()} {kind} {name} {header}\n")
    return "".join(lines)


def read_text_or_empty(path: str) -> str:
    try:
        with open(path, encoding="utf-8") as handle:
            return handle.read()
    except FileNotFoundError:
        return ""


def write_text(path: str, text: str) -> None:
    # Written under a temporary name, so a cut-short write never reads as a finished set.
    temp = f"{path}.tmp"
    with open(temp, "w", encoding="utf-8") as handle:
        handle.write(text)
    os.replace(temp, path)


@contextlib.contextmanager
def locked(path: str) -> Generator[None]:
    """Hold an exclusive flock on path; give up after LOCK_DEADLINE_S."""
    with open(path, "a", encoding="utf-8") as handle:
        deadline = time.monotonic() + LOCK_DEADLINE_S
        while True:
            try:
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise LauncherError(f"no lock on {path} after {LOCK_DEADLINE_S} s") from None
                time.sleep(LOCK_POLL_S)
        yield


def header_units(
    root: str, prefix: list[str], compiler: str, flags: list[str], headers: list[tuple[str, str, str]]
) -> dict[str, str]:
    """Build this flag set's header units, again when a header or the map changes; return {header path: gcm path}."""
    unit_dir = os.path.join(root, flags_key(flags))
    os.makedirs(unit_dir, exist_ok=True)
    listing, state_file = os.path.join(unit_dir, "built.txt"), os.path.join(unit_dir, "headers.txt")
    with locked(os.path.join(unit_dir, ".lock")):
        state = header_state(headers)
        if os.path.exists(listing) and read_text_or_empty(state_file) == state:
            return read_listing(listing)
        if os.path.exists(state_file):
            os.unlink(state_file)
        built: dict[str, str] = {}
        for index, (name, header, kind) in enumerate(headers):
            gcm = os.path.join(unit_dir, "gcm.cache", header.lstrip("/") + ".gcm")
            os.makedirs(os.path.dirname(gcm), exist_ok=True)
            mapper = os.path.join(unit_dir, f"hu{index}.modmap")
            with open(mapper, "w", encoding="utf-8") as handle:
                handle.write(unit_lines({**built, header: gcm}))
            obj = os.path.join(unit_dir, f"hu{index}.o")
            command = header_unit_command(prefix, compiler, flags, mapper, obj, kind, name)
            rc = subprocess.call(command, cwd=unit_dir)
            if rc != 0:
                raise LauncherError(f"header unit {name} failed (rc {rc})")
            if not os.path.exists(gcm):
                raise LauncherError(f"header unit {name} wrote no module file at {gcm}")
            built[header] = gcm
        write_text(listing, unit_lines(built))
        # Last: a set whose build stopped halfway has no state and is built again.
        write_text(state_file, state)
        return built


def exit_code(code: int) -> int:
    """The compiler's status; a death by signal counts as 1."""
    return code if code >= 0 else 1


def run_measured(command: list[str]) -> tuple[int, int]:
    """Run the command; return (exit code, peak resident set in KB from wait4)."""
    proc = subprocess.Popen(command)
    _, status, usage = os.wait4(proc.pid, 0)
    # Popen would otherwise wait on a pid that wait4 has already reaped.
    proc.returncode = exit_code(os.waitstatus_to_exitcode(status))
    return proc.returncode, usage.ru_maxrss


def log_peak(root: str, args: list[str], peak_kb: int, code: int) -> None:
    source = next((arg for arg in args if arg.endswith(SOURCE_SUFFIXES)), "?")
    with open(os.path.join(root, "rss.log"), "a", encoding="utf-8") as log:
        log.write(f"{peak_kb / 1024:.0f} MB rc={code} {os.path.basename(source)}\n")


def compile_module(opts: argparse.Namespace, prefix: list[str], compiler: str, args: list[str]) -> int:
    root = os.path.abspath(opts.root)
    if any(char.isspace() for char in root):
        raise LauncherError(f"--root must not contain whitespace: {root}")
    headers = load_header_map(opts.map_path)
    index = next(i for i, arg in enumerate(args) if arg.startswith("-fmodule-mapper="))
    mapper = args[index].split("=", 1)[1]
    if not os.path.isfile(mapper):
        raise LauncherError(f"module mapper not found: {mapper}")
    os.makedirs(root, exist_ok=True)
    flags = header_unit_flags(
        args, opts.drop_define_prefixes, opts.drop_flag_prefixes, opts.drop_include_prefixes, opts.canonical_flags
    )
    units = header_units(root, prefix, compiler, flags, headers)
    patched = os.path.join(root, f"map-{os.getpid()}.modmap")
    with open(mapper, encoding="utf-8") as source:
        text = patched_mapper_text(source.read(), units)
    with open(patched, "w", encoding="utf-8") as handle:
        handle.write(text)
    mapped = f"-fmodule-mapper={patched}"
    command = [*prefix, compiler, *args[:index], mapped, *args[index + 1 :]]
    try:
        code, peak_kb = run_measured(command)
    finally:
        os.unlink(patched)
    log_peak(root, args, peak_kb, code)
    return code


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="gcc_header_unit_launcher.py")
    parser.add_argument("--root", required=True, help="directory for header units and rss.log")
    parser.add_argument("--map", required=True, dest="map_path", help="header map JSON")
    parser.add_argument(
        "--drop-define-prefix",
        action="append",
        default=[],
        dest="drop_define_prefixes",
        help="leave out -D macros whose name starts with this prefix",
    )
    parser.add_argument(
        "--drop-flag-prefix",
        action="append",
        default=[],
        dest="drop_flag_prefixes",
        help="leave out flags that start with this prefix, such as -flto",
    )
    parser.add_argument(
        "--drop-include-prefix",
        action="append",
        default=[],
        dest="drop_include_prefixes",
        help="leave out -I, -isystem, -iquote and -idirafter directories that start with this prefix",
    )
    parser.add_argument(
        "--canonical-flag",
        action="append",
        default=[],
        dest="canonical_flags",
        metavar="FROM=TO",
        help="build the header units with TO where a compile has FROM, such as -fPIE=-fPIC",
    )
    if "--" not in argv:
        parser.error("the compile command must follow --")
    split = argv.index("--")
    opts = parser.parse_args(argv[:split])
    command = argv[split + 1 :]
    if not command:
        parser.error("the compile command after -- is empty")
    if any(not p or p.startswith("-") for p in opts.drop_define_prefixes):
        parser.error("--drop-define-prefix takes a macro name prefix, without -D")
    if any(not p.startswith("-") for p in opts.drop_flag_prefixes):
        parser.error("--drop-flag-prefix takes a flag prefix that starts with -")
    if any(not p.startswith("/") for p in opts.drop_include_prefixes):
        parser.error("--drop-include-prefix takes an absolute directory prefix")
    canonical = {}
    for pair in opts.canonical_flags:
        source, _, target = pair.partition("=")
        if not (source.startswith("-") and target.startswith("-")):
            parser.error(f"--canonical-flag takes FROM=TO, two flags that start with -: {pair}")
        canonical[source] = target
    opts.canonical_flags = canonical
    found = split_command(command)
    if found is None or not is_module_compile(found[2]):
        return exit_code(subprocess.call(command))
    try:
        return compile_module(opts, *found)
    except LauncherError as err:
        print(f"gcc_header_unit_launcher: {err}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

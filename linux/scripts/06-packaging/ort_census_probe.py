#!/usr/bin/env python3
"""ORT census probe (G1/G6): facts about every ONNX Runtime binary and consumer under a root."""
import argparse
import fnmatch
import hashlib
import json
import mmap
import os
import posixpath
import re
import stat
import struct
import zipfile
from collections.abc import Callable, Iterator
from typing import Literal, TypeAlias

ABI = (b"OrtGetApiBase", b"CreateEpFactories", b"RegisterCustomOps")
# An ORT source path plus NUL, as __FILE__ embeds it; a bare chain dir is not ORT. See docs/onnxruntime-single-source.md
MARK = re.compile(rb"onnxruntime[\\/](?:core|contrib_ops)[\\/][\w.+\\/-]*?\.(?:cc|cpp|cxx|c|h|hpp|inc|cu|cuh)(?:\x00|\Z)")
# A provider named *_plugin is an out-of-tree plugin EP, an ORT consumer the contract grades, not ORT itself.
INSTANCE = re.compile(r"^(?:lib)?onnxruntime(?:_providers_[a-z0-9_]+(?<!_plugin))?\.(?:dll|so(?:\.[0-9]+)*)$"
                      r"|^onnxruntime_pybind11_state[^/]*\.(?:pyd|so)$", re.IGNORECASE)
ARCHIVE_EXT = (".whl", ".aar", ".jar", ".zip", ".nupkg", ".apk")
MEMBER = re.compile(r"(?:\.so(?:\.[0-9]+)*|\.dll|\.pyd|\.wasm|\.node)$", re.IGNORECASE)
MAGIC = (b"\x7fELF", b"\0asm")
SKIP_TOP = ("/proc", "/sys", "/dev", "/run")
CHUNK = 16 << 20
OVERLAP = 512
BinaryBuffer: TypeAlias = bytes | mmap.mmap
LoadSegment: TypeAlias = tuple[int, int, int]
DynamicEntry: TypeAlias = tuple[int, int]
DynamicInfo: TypeAlias = dict[str, list[str]]
ArchiveMember: TypeAlias = tuple[str, str, str, list[str], list[str]]
WalkEntry: TypeAlias = tuple[str, str, os.stat_result]
UserFacts: TypeAlias = tuple[Literal["def", "use"], str, list[str], list[str], DynamicInfo | None]
FileFacts: TypeAlias = tuple[Literal["bin", "def", "use"] | None, str | None,
                             list[str] | None, list[str] | None, DynamicInfo | None]
ElfImage: TypeAlias = tuple[bool, str, list[LoadSegment], list[DynamicEntry]]
EMPTY_FACTS: FileFacts = (None, None, None, None, None)


def elf_target(header: bytes) -> tuple[int, int, int]:
    """Validate the ELF identity before invoking a target-specific strip tool."""
    if len(header) < 20 or header[:4] != b"\x7fELF" or header[4] not in (1, 2) or header[5] not in (1, 2):
        raise ValueError("invalid ELF identity")
    order = "little" if header[5] == 1 else "big"
    machine = int.from_bytes(header[18:20], order)
    if machine == 0:
        raise ValueError("invalid ELF machine")
    return header[4], header[5], machine



def emit(*fields: object) -> None:
    print("\t".join("-" if f in (None, "") else str(f) for f in fields))


# A wheel names its core by the full version; the amd bundle's plugin core .so.1 beside it is no second one.
VERSIONED_CORE = re.compile(r"libonnxruntime\.so\.\d+\.\d+\.\d+")


def expand_origin(dirs: list[str], importer: str) -> list[str]:
    """RUNPATH entries with $ORIGIN as the importer's own directory, as ld.so reads them."""
    origin = posixpath.dirname(importer)
    return [d.replace("${ORIGIN}", origin).replace("$ORIGIN", origin) for d in dirs]


def host(root: str, path: str) -> str:
    return path if root == "/" else os.path.join(root, *[p for p in path.split("/") if p])


def source_root(run: str) -> str | None:
    """The build root a printable run before a path marker names: '' = relative, None = a URL."""
    if re.search(r"[A-Za-z][A-Za-z0-9+.-]*://", run):
        return None
    drives = list(re.finditer(r"[A-Za-z]:[\\/]", run))
    if drives:
        return run[drives[-1].start():].replace("/", "\\").rstrip("\\")
    return run.rstrip("/") if run.startswith("/") else ""


def roots_in(buf: BinaryBuffer, min_end: int = 0) -> list[str]:
    out = []
    for m in MARK.finditer(buf):
        if m.end() <= min_end:
            continue
        start, floor = m.start(), max(0, m.start() - 400)
        while start > floor and 0x20 <= buf[start - 1] <= 0x7E:
            start -= 1
        root = source_root(bytes(buf[start:m.start()]).decode("latin-1"))
        if root is not None and root not in out:
            out.append(root)
    return out


def scan_stream(read: Callable[[int], bytes]) -> tuple[str, list[str], list[str]]:
    """sha256, ABI markers and ORT source roots over chunked reads (archive members)."""
    sha, abi, roots, carry = hashlib.sha256(), set(), [], b""
    while True:
        chunk = read(CHUNK)
        if not chunk:
            break
        sha.update(chunk)
        buf = carry + chunk
        abi.update(a.decode() for a in ABI if a in buf)
        if b"onnxruntime" in buf:
            roots.extend(r for r in roots_in(buf, len(carry)) if r not in roots)
        carry = buf[-OVERLAP:]
    return sha.hexdigest(), sorted(abi), roots


def _elf_image(mm: BinaryBuffer) -> ElfImage | None:
    """(is64, byte order, PT_LOAD spans, dynamic entries) from an ELF's program headers; None without PT_DYNAMIC."""
    if mm[:4] != MAGIC[0]:
        return None
    is64, end = mm[4] == 2, "<" if mm[5] == 1 else ">"
    phoff = struct.unpack_from(end + ("Q" if is64 else "I"), mm, 32 if is64 else 28)[0]
    phentsize, phnum = struct.unpack_from(end + "HH", mm, 54 if is64 else 42)
    loads, dyn = [], None
    for i in range(phnum):
        if is64:
            p_type, _f, p_off, p_vaddr, _p, p_filesz = struct.unpack_from(end + "IIQQQQ", mm, phoff + i * phentsize)
        else:
            p_type, p_off, p_vaddr, _p, p_filesz = struct.unpack_from(end + "IIIII", mm, phoff + i * phentsize)
        if p_type == 1:
            loads.append((p_vaddr, p_off, p_filesz))
        elif p_type == 2:
            dyn = (p_off, p_filesz)
    if not dyn:
        return None
    step, fmt = (16, end + "qQ") if is64 else (8, end + "iI")
    entries = []
    for off in range(dyn[0], dyn[0] + dyn[1], step):
        tag, val = struct.unpack_from(fmt, mm, off)
        if tag == 0:
            break
        entries.append((tag, val))
    return is64, end, loads, entries


def _file_offset(loads: list[LoadSegment], vaddr: int) -> int | None:
    return next((o + vaddr - v for v, o, n in loads if v <= vaddr < v + n), None)


def elf_dynamic(mm: BinaryBuffer) -> DynamicInfo:
    """DT_NEEDED / DT_RPATH / DT_RUNPATH of an ELF, read from its program headers; {} if none."""
    try:
        image = _elf_image(mm)
        return _dynamic_entries(mm, image[2], image[3]) if image else {}
    except (struct.error, ValueError, IndexError):
        return {}


def _dynamic_entries(
    mm: BinaryBuffer,
    loads: list[LoadSegment],
    entries: list[DynamicEntry],
) -> DynamicInfo:
    base = _file_offset(loads, dict(entries).get(5, -1))
    if base is None:
        return {}
    out = {"needed": [], "rpath": [], "runpath": []}
    for tag, val in entries:
        key = {1: "needed", 15: "rpath", 29: "runpath"}.get(tag)
        if key:
            text = bytes(mm[base + val:mm.find(b"\0", base + val)]).decode("utf-8", "replace")
            out[key].extend([text] if key == "needed" else [d for d in text.split(":") if d])
    return out


def elf_defines(mm: BinaryBuffer, name: bytes) -> bool:
    """True when ld.so's hash lookup finds `name` DEFINED in the ELF's dynamic symbols: ORT under any name."""
    try:
        image = _elf_image(mm)
        if image is None:
            return False
        is64, end, loads, entries = image
        tags = dict(entries)
        sym, strtab = _file_offset(loads, tags.get(6, -1)), _file_offset(loads, tags.get(5, -1))
        if sym is None or strtab is None:
            return False
        size, shndx = (24, 6) if is64 else (16, 14)
        for i in _hash_chain(mm, end, 8 if is64 else 4, loads, tags, name):
            at = sym + i * size
            st_name = strtab + struct.unpack_from(end + "I", mm, at)[0]
            if struct.unpack_from(end + "H", mm, at + shndx)[0] and mm[st_name:st_name + len(name) + 1] == name + b"\0":
                return True
        return False
    except (struct.error, ValueError, IndexError, ZeroDivisionError):
        return False


def user_facts(mm: BinaryBuffer, abi: list[str], roots: list[str]) -> UserFacts:
    """(kind, sha, abi, roots, dyn) of an unnamed, unfingerprinted file that mentions ORT: 'use', or 'def'."""
    sha = hashlib.sha256(mm).hexdigest()
    # An ORT under another name with its fingerprints stripped still defines its entry point.
    if "OrtGetApiBase" in abi and elf_defines(mm, b"OrtGetApiBase"):
        return "def", sha, abi, roots, {}
    return "use", sha, abi, roots, elf_dynamic(mm) if mm[:4] == MAGIC[0] else None


def _hash_chain(
    mm: BinaryBuffer,
    end: str,
    word: int,
    loads: list[LoadSegment],
    tags: dict[int, int],
    name: bytes,
) -> Iterator[int]:
    """The symbol indices ld.so compares for `name`: DT_GNU_HASH's chain, else DT_HASH's."""
    def u32(off: int) -> int:
        return struct.unpack_from(end + "I", mm, off)[0]
    gnu, sysv = _file_offset(loads, tags.get(0x6FFFFEF5, -1)), _file_offset(loads, tags.get(4, -1))
    if gnu is not None:
        h = 5381
        for c in name:
            h = (h * 33 + c) & 0xFFFFFFFF
        nbuckets, symoffset, bloom = u32(gnu), u32(gnu + 4), u32(gnu + 8)
        buckets = gnu + 16 + bloom * word
        i = u32(buckets + 4 * (h % nbuckets))
        while i and i >= symoffset:
            link = u32(buckets + 4 * nbuckets + 4 * (i - symoffset))
            if (link | 1) == (h | 1):
                yield i
            if link & 1:
                return
            i += 1
    elif sysv is not None:
        h = 0
        for c in name:
            h = ((h << 4) + c) & 0xFFFFFFFF
            h = (h ^ ((h & 0xF0000000) >> 24)) & ~(h & 0xF0000000) & 0xFFFFFFFF
        nbucket, nchain = u32(sysv), u32(sysv + 4)
        i = u32(sysv + 8 + 4 * (h % nbucket))
        for _ in range(nchain):
            if not i:
                return
            yield i
            i = u32(sysv + 8 + 4 * nbucket + 4 * i)


def resolve(root: str, path: str) -> str | None:
    """Follow symlinks component by component INSIDE root: an absolute target is root-relative."""
    parts, cur, i, hops = [p for p in path.split("/") if p], "/", 0, 0
    while i < len(parts):
        nxt = posixpath.join(cur, parts[i])
        if os.path.islink(host(root, nxt)):
            hops += 1
            if hops > 40:
                return None
            target = os.readlink(host(root, nxt))
            base = target if target.startswith("/") else posixpath.normpath(posixpath.join(cur, target))
            parts, cur, i = [p for p in base.split("/") if p] + parts[i + 1:], "/", 0
            continue
        cur, i = nxt, i + 1
    return cur if os.path.isfile(host(root, cur)) else None


def ld_conf_dirs(
    root: str,
    conf: str = "/etc/ld.so.conf",
    seen: set[str] | None = None,
) -> list[str]:
    """ld.so.conf directories in the order ldconfig reads them (includes expanded, sorted)."""
    seen = set() if seen is None else seen
    if conf in seen:
        return []
    seen.add(conf)
    try:
        with open(host(root, conf), encoding="utf-8", errors="replace") as fh:
            lines = [ln.split("#", 1)[0].strip() for ln in fh]
    except OSError:
        return []
    out = []
    for line in lines:
        if line.startswith("include "):
            pattern = line.split(None, 1)[1]
            pattern = pattern if pattern.startswith("/") else posixpath.join("/etc", pattern)
            folder = posixpath.dirname(pattern)
            try:
                names = sorted(os.listdir(host(root, folder)))
            except OSError:
                names = []
            for n in (n for n in names if fnmatch.fnmatch(n, posixpath.basename(pattern))):
                out.extend(ld_conf_dirs(root, posixpath.join(folder, n), seen))
        elif line.startswith("/"):
            out.append(line.rstrip("/"))
    return out


def dist_owners(root: str, site: str) -> list[str]:
    """Distributions whose RECORD installs the `onnxruntime` import package into one site dir."""
    owners = []
    for d in sorted(os.listdir(host(root, site))):
        record = host(root, posixpath.join(site, d, "RECORD"))
        if not d.endswith(".dist-info") or not os.path.isfile(record):
            continue
        with open(record, encoding="utf-8", errors="replace") as fh:
            if any(line.startswith("onnxruntime/") for line in fh):
                owners.append(re.sub(r"[-_.]+", "-", d[: -len(".dist-info")].rsplit("-", 1)[0]).lower())
    return owners


def stamp_fields(root: str, path: str) -> tuple[str, list[str]] | None:
    """(consumer, sha-like values) of a G2 stamp, or None when it is missing or unreadable."""
    try:
        with open(host(root, path), encoding="utf-8") as fh:
            data = json.load(fh)
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict):
        return None
    shas = [str(v).lower() for v in data.values() if re.fullmatch(r"[0-9a-fA-F]{64}", str(v))]
    return str(data.get("consumer", "")), shas


def file_sha(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(CHUNK), b""):
            h.update(chunk)
    return h.hexdigest()


def reference_manifest(root: str, manifest: str) -> None:
    """REF lines from a sha256sum list of the chain wheel's members (built beside the wheel)."""
    try:
        with open(host(root, manifest), encoding="utf-8") as fh:
            for sha, label in (ln.split(None, 1) for ln in fh if ln.strip()):
                emit("REF", sha.lower(), label.strip(), "?")
    except FileNotFoundError:
        emit("NOMANIFEST", manifest)
    except (OSError, ValueError) as exc:
        emit("UNREAD", manifest, f"manifest: {exc}")


class Census:
    def __init__(self, args: argparse.Namespace) -> None:
        self.root: str = args.root
        self.contract: list[list[str]] = [c.split("|") for c in args.contract]
        self.sha_cache: dict[str, str] = {}
        self.sites: list[str] = []
        self.files = 0
        self.skipped = 0
        self.uses: list[tuple[str, list[str], list[str], DynamicInfo]] = []
        self.ldpath: list[str] = [d for d in (args.ld_library_path or "").split(":") if d]
        self.stated: bool = not args.image and bool(self.ldpath)
        self.search: list[str] = []
        if args.image:
            multi = [posixpath.join(d, n) for d in ("/lib", "/usr/lib") for n in self._list(d)
                     if n.endswith("-linux-gnu")]
            self.search = ld_conf_dirs(self.root) + multi + ["/lib", "/usr/lib", "/lib64", "/usr/lib64"]

    def _list(self, image_dir: str) -> list[str]:
        try:
            return sorted(os.listdir(host(self.root, image_dir)))
        except OSError:
            return []

    def sha(self, image_path: str) -> str:
        if image_path not in self.sha_cache:
            self.sha_cache[image_path] = file_sha(host(self.root, image_path))
        return self.sha_cache[image_path]

    def entry(self, name: str) -> str:
        if not self.contract:
            return "*"
        return next((c[0] for c in self.contract if any(fnmatch.fnmatch(name, g) for g in c[1].split(","))), "")

    def walk(self, top: str, root: str) -> Iterator[WalkEntry]:
        """(image path, host path, lstat) of every regular file under `top`, one filesystem only."""
        htop = host(root, top)
        try:
            dev = os.lstat(htop).st_dev
        except OSError:
            return
        for dirpath, dirnames, filenames in os.walk(htop, onerror=self._skip):
            rel = os.path.relpath(dirpath, host(root, "/")).replace(os.sep, "/")
            ipath = "/" if rel == "." else "/" + rel
            keep = []
            for d in sorted(dirnames):
                child = posixpath.join(ipath, d)
                try:
                    same = os.lstat(os.path.join(dirpath, d)).st_dev == dev
                except OSError:
                    same = False
                if same and not (root == "/" and child in SKIP_TOP):
                    keep.append(d)
                    if d in ("site-packages", "dist-packages") and root == self.root:
                        self.sites.append(child)
            dirnames[:] = keep
            for n in sorted(filenames):
                try:
                    st = os.lstat(os.path.join(dirpath, n))
                except OSError:
                    continue
                if stat.S_ISREG(st.st_mode):
                    yield posixpath.join(ipath, n), os.path.join(dirpath, n), st

    def _skip(self, _err: OSError) -> None:
        self.skipped += 1

    def members(self, ipath: str, hpath: str) -> Iterator[ArchiveMember]:
        """(label, name, sha, abi, roots) per native member of an archive; raises on a bad one."""
        with zipfile.ZipFile(hpath) as zf:
            for info in zf.infolist():
                base = posixpath.basename(info.filename)
                if info.is_dir() or not (MEMBER.search(base) or INSTANCE.match(base)):
                    continue
                with zf.open(info) as fh:
                    sha, abi, roots = scan_stream(fh.read)
                yield ipath + "!" + info.filename, base, sha, abi, roots

    def facts(self, ipath: str, hpath: str, st: os.stat_result) -> FileFacts:
        """(kind, sha, abi, roots, dyn) of one on-disk file; kind None = not ORT-related."""
        named = bool(INSTANCE.match(posixpath.basename(ipath)))
        if st.st_size == 0:
            return ("bin", hashlib.sha256(b"").hexdigest(), [], [], {}) if named else EMPTY_FACTS
        with open(hpath, "rb") as fh:
            if fh.read(4) not in MAGIC and not named:
                return EMPTY_FACTS
            with mmap.mmap(fh.fileno(), 0, access=mmap.ACCESS_READ) as mm:
                has_ort = mm.find(b"onnxruntime") != -1
                abi = sorted(a.decode() for a in ABI if mm.find(a) != -1)
                roots = roots_in(mm) if has_ort else []
                if named or roots:
                    return "bin", hashlib.sha256(mm).hexdigest(), abi, roots, {}
                if not (abi or has_ort):
                    return EMPTY_FACTS
                return user_facts(mm, abi, roots)

    def one(self, ipath: str, hpath: str, st: os.stat_result, kind_ref: bool) -> None:
        """Emit the REF/BIN/USE/UNREAD facts of one file (archive members included)."""
        name = posixpath.basename(ipath)
        if name.lower().endswith(ARCHIVE_EXT):
            try:
                for label, base, sha, abi, roots in self.members(ipath, hpath):
                    self._record(kind_ref, label, base, sha, abi, roots, None)
            except (OSError, ValueError, zipfile.BadZipFile) as exc:
                if "onnxruntime" in name.lower():
                    emit("UNREAD", ipath, f"archive: {exc}")
            return
        if st.st_size < 1024 and not INSTANCE.match(name):
            return
        try:
            kind, sha, abi, roots, dyn = self.facts(ipath, hpath, st)
        except (OSError, ValueError) as exc:
            if INSTANCE.match(name):
                emit("UNREAD", ipath, exc)
            return
        if kind is not None and sha is not None and abi is not None and roots is not None:
            self._record(kind_ref, ipath, name, sha, abi, roots, dyn, kind == "def")

    def _record(
        self,
        kind_ref: bool,
        label: str,
        name: str,
        sha: str,
        abi: list[str],
        roots: list[str],
        dyn: DynamicInfo | None,
        defines: bool = False,
    ) -> None:
        instance = bool(INSTANCE.match(name) or roots) or defines
        # A relative root prints as '.': emit() turns '' into '-', which means "no fingerprint at all".
        joined = "|".join(r or "." for r in roots)
        if kind_ref:
            emit("REF", sha, label, joined)
        elif instance:
            emit("BIN", sha, label, joined, "name" if INSTANCE.match(name) else "fp" if roots else "def")
        elif abi or dyn is not None:
            needed = [n for n in (dyn or {}).get("needed", []) if INSTANCE.match(n)]
            if abi or needed:
                emit("USE", label, self.entry(name), ",".join(abi), ",".join(needed), sha)
                if dyn is not None:
                    self.uses.append((label, abi, needed, dyn))

    def ld_lookup(self, importer: str, dyn: DynamicInfo, name: str) -> str | None:
        """ld.so's order: DT_RPATH (only without DT_RUNPATH), LD_LIBRARY_PATH, DT_RUNPATH, cache, defaults."""
        runpath = expand_origin(dyn.get("runpath", []), importer)
        rpath = [] if runpath else expand_origin(dyn.get("rpath", []), importer)
        for d in rpath + self.ldpath + runpath + self.search:
            hit = resolve(self.root, posixpath.join(d, name)) if d.startswith("/") else None
            if hit:
                return hit
            # ld.so opens what the tree only names: a link out of it, a loop or a directory ends the search, unproven.
            if self.stated and d in self.ldpath and os.path.lexists(host(self.root, posixpath.join(d, name))):
                return posixpath.join(d, name)
        return None

    def versioned_on_runpath(self, importer: str, dyn: DynamicInfo) -> str | None:
        """A dlopen user's one versioned core library (libonnxruntime.so.1.31.1) in its own RUNPATH, which it loads by path."""
        for d in expand_origin(dyn.get("runpath", []) or dyn.get("rpath", []), importer):
            if not d.startswith("/") or not os.path.isdir(host(self.root, d)):
                continue
            found = sorted(n for n in os.listdir(host(self.root, d)) if VERSIONED_CORE.fullmatch(n))
            if len(found) == 1:
                return resolve(self.root, posixpath.join(posixpath.normpath(d), found[0]))
        return None

    def resolutions(self) -> None:
        for importer, abi, needed, dyn in self.uses:
            for name in needed or (["libonnxruntime.so"] if "OrtGetApiBase" in abi else []):
                hit = self.ld_lookup(importer, dyn, name)
                # No DT_NEEDED: ld.so never names the file, so the RUNPATH's one versioned core is what it opens.
                if hit is None and not needed:
                    hit = self.versioned_on_runpath(importer, dyn)
                emit("RES", importer, name, hit, self.sha(hit) if hit and resolve(self.root, hit) else None)


def emit_reference(census: Census, args: argparse.Namespace) -> None:
    """REF lines for the chain ORT (directories and wheel manifests), CORE lines for its core lib."""
    for ref in args.ref:
        for ipath, hpath, st in census.walk(ref, args.ref_root):
            census.one(ipath, hpath, st, True)
    for manifest in args.ref_manifest:
        reference_manifest(args.ref_root, manifest)
    for core in args.core:
        hit = resolve(args.ref_root, core)
        if hit:
            emit("CORE", file_sha(host(args.ref_root, hit)), hit)


def foreign_manifest(root: str, name: str, manifest: str) -> None:
    """FMETA/FPIN lines from a foreign-ORT manifest: '# <meta>' and sha256sum rows; none when it is absent."""
    try:
        with open(host(root, manifest), encoding="utf-8") as fh:
            for ln in (ln.strip() for ln in fh):
                if ln.startswith("#"):
                    emit("FMETA", name, ln.lstrip("# "))
                elif ln:
                    sha, path = ln.split(None, 1)
                    emit("FPIN", name, sha.lower(), path.strip())
    except FileNotFoundError:
        return
    except (OSError, ValueError) as exc:
        emit("UNREAD", manifest, f"foreign manifest: {exc}")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", default="/")
    ap.add_argument("--scan", action="append", default=[], help="image path to scan (default /)")
    ap.add_argument("--image", action="store_true", help="model ld.so.conf and the default dirs")
    ap.add_argument("--ref", action="append", default=[], help="chain ORT directory (image path)")
    ap.add_argument("--ref-manifest", action="append", default=[], help="sha256sum list of chain wheel members")
    ap.add_argument("--chain-root", action="append", default=[])
    ap.add_argument("--core", action="append", default=[], help="the chain core lib(s) a stamp must name")
    ap.add_argument("--allow", action="append", default=[], help="allowed home of a chain copy (image mode)")
    ap.add_argument("--contract", action="append", default=[], help="name|glob,glob|stamp path")
    ap.add_argument("--ld-library-path", default=None)
    ap.add_argument("--ref-root", default=None, help="where --ref/--ref-manifest/--core live (default --root)")
    args = ap.parse_args()
    args.ref_root = args.ref_root or args.root
    if args.image and args.ld_library_path is None:
        args.ld_library_path = os.environ.get("LD_LIBRARY_PATH", "")
    census = Census(args)
    for kind, values in (("CHAIN", args.chain_root), ("ALLOW", args.allow)):
        for v in values:
            emit(kind, v)
    emit_reference(census, args)
    for top in args.scan or ["/"]:
        for ipath, hpath, st in census.walk(top, census.root):
            census.files += 1
            census.one(ipath, hpath, st, False)
    census.resolutions()
    for site in dict.fromkeys(census.sites):
        emit("DIST", site, ",".join(dist_owners(census.root, site)))
    for name, _globs, path in census.contract:
        if path.startswith("foreign:"):
            foreign_manifest(census.root, name, path[len("foreign:"):])
            continue
        fields = stamp_fields(census.root, path)
        emit("STAMP", name, path, *(fields[0], ",".join(fields[1])) if fields else ("MISSING", None))
    emit("SCAN", census.files, census.skipped)
    emit("PROBE_DONE")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Mutation tests for the actual ELF and linker cache dependency evidence."""
import importlib.util
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SUBJECT = Path(__file__).resolve().parents[1] / "06-packaging/python-app-deb-depends.py"
spec = importlib.util.spec_from_file_location("deb_depends", SUBJECT)
assert spec is not None and spec.loader is not None
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
# The image's ld.so.conf lists /opt/gcc-16.2.0 first, so ldconfig's first match for these sonames is not dpkg-owned.
# The tests pin the Debian copies, which dpkg owns; the scanner keeps failing closed on an unowned first match.
DEBIAN_RUNTIME = ("libstdc++.so.6", "libgcc_s.so.1")


def debian_runtime(cache: dict[str, str]) -> dict[str, str]:
    """The ldconfig cache with the Debian copies of DEBIAN_RUNTIME as their first match, where they exist."""
    pinned = dict(cache)
    for soname in DEBIAN_RUNTIME:
        path = f"/usr/lib/x86_64-linux-gnu/{soname}"
        if Path(path).is_file():
            pinned[soname] = path
    return pinned


class DebianDependencies(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix="deb-depends-")
        self.root = Path(self.temp.name)
        self.bundle = self.root / "bundle"
        self.bundle.mkdir()
        self.app = self.bundle / "app"
        source = self.root / "app.c"
        source.write_text('#include <stdio.h>\nint main(void) { puts("test"); return 0; }\n')
        subprocess.run(["cc", str(source), "-o", str(self.app)], check=True)
        (self.bundle / "bundle.json").write_text(json.dumps({"glibc": False}))
        self.fake = self.root / "fake"
        self.fake.mkdir()
        original = module.ldconfig_cache
        patcher = patch.object(module, "ldconfig_cache", lambda: debian_runtime(original()))
        patcher.start()
        self.addCleanup(patcher.stop)

    def pin_debian_runtime_for_subprocesses(self) -> None:
        """A fake ldconfig for the scanner subprocess, which lists the Debian runtime first as the in-process pin does."""
        real = shutil.which("ldconfig")
        assert real is not None
        script = self.fake / "ldconfig"
        script.write_text(
            f"#!{sys.executable}\n"
            "import subprocess, sys\n"
            f"REAL = {real!r}\n"
            f"DEBIAN = {DEBIAN_RUNTIME!r}\n"
            "if sys.argv[1:] != ['-p']:\n"
            "    sys.exit(subprocess.call([REAL, *sys.argv[1:]]))\n"
            "lines = subprocess.run([REAL, '-p'], capture_output=True, text=True, check=True).stdout.splitlines()\n"
            "first = [line for line in lines[1:] if any(f'=> /usr/lib/x86_64-linux-gnu/{name}' in line for name in DEBIAN)]\n"
            "print('\\n'.join([lines[0], *first, *[line for line in lines[1:] if line not in first]]))\n"
        )
        script.chmod(0o755)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def run_subject(self) -> subprocess.CompletedProcess[str]:
        env = dict(os.environ, PATH=str(self.fake) + os.pathsep + os.environ["PATH"])
        return subprocess.run(["python3", str(SUBJECT), str(self.bundle)], env=env, text=True, capture_output=True, check=False)

    def assert_depends_on(self, owner: str, expected: bool, message: str | None = None) -> None:
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        (self.assertIn if expected else self.assertNotIn)(owner, result.stdout, message)

    def fake_tool(self, name: str, script: str) -> None:
        path = self.fake / name
        path.write_text("#!/bin/sh\n" + script + "\n")
        path.chmod(0o755)

    def make_gpu_wrapper(self, directory: Path) -> Path:
        runtime_app = self.bundle / "runtime/bin/python3"
        runtime_app.parent.mkdir(parents=True)
        self.app.rename(runtime_app)
        loader_script = SUBJECT.with_name("bundle-loader.sh")
        subprocess.run(["bash", str(loader_script), "--beside", "--external-library-path", str(self.bundle),
                        str(directory), "runtime/bin/python3"], check=True, stdout=subprocess.DEVNULL)
        return runtime_app

    def test_real_dynamic_elf_and_bundled_glibc(self) -> None:
        output = subprocess.run(["readelf", "-VW", str(self.app)], text=True, capture_output=True, check=True).stdout
        expected = {(int(major), int(minor)) for major, minor in re.findall(r"Name: GLIBC_(\d+)\.(\d+)", output)}
        self.assertEqual(set(module.glibc_versions(self.app)), expected)
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertRegex(result.stdout, r"libc6 \(>= 2\.\d+\)")
        (self.bundle / "bundle.json").write_text(json.dumps({"glibc": True}))
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "libc6")

    def test_gl_dispatch_libraries_stay_host_dependencies(self) -> None:
        cache = subprocess.run(["ldconfig", "-p"], text=True, capture_output=True, check=True).stdout
        names = {"libEGL.so.1": "libegl1", "libGL.so.1": "libgl1", "libGLX.so.0": "libglx0", "libOpenGL.so.0": "libopengl0"}
        paths = [m.group(1) for name in names if (m := re.search(rf"^\s*{re.escape(name)} \(libc6,x86-64\) => (\S+)$", cache, re.MULTILINE))]
        if len(paths) != len(names):
            self.fail("prerequisite missing: the amd64 GL dispatch libraries in the ld.so cache")
        source = self.root / "gl.c"
        source.write_text("int main(void) { return 0; }\n")
        subprocess.run(["cc", str(source), "-o", str(self.app), "-Wl,--no-as-needed", *paths], check=True)
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        for package in names.values():
            self.assertRegex(result.stdout, rf"(^|, ){package}( \(|,|$)", f"the .deb must declare {package}")

    def test_ambiguous_dpkg_owners_fail_closed(self) -> None:
        source = self.root / "zlib.c"
        source.write_text('#include <zlib.h>\nint main(void) { return zlibVersion() == 0; }\n')
        subprocess.run(["cc", str(source), "-lz", "-o", str(self.app)], check=True)
        self.fake_tool("dpkg", '''case "$2" in
  *libz.so*) printf 'libz-first:amd64, libz-second:amd64: %s\\n' "$2" ;;
  *) printf 'libc6:amd64: %s\\n' "$2" ;;
esac''')
        result = self.run_subject()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("ambiguous package owners", result.stderr)
        self.assertIn("libz-first:amd64", result.stderr)
        self.assertIn("libz-second:amd64", result.stderr)

        path = "/lib/fixture.so"
        for line in (f"first:amd64, second:amd64: {path}\n",
                     f"first:amd64: {path}\nsecond:amd64: {path}\n",
                     f"first:amd64, first:arm64: {path}\n"):
            with self.subTest(line=line), patch.object(module.subprocess, "run") as run:
                run.return_value = subprocess.CompletedProcess([], 0, stdout=line, stderr="")
                with self.assertRaisesRegex(ValueError, "ambiguous package owners"):
                    module.package_owner(path)

    def test_relr_requires_glibc_236_and_unknown_abi_fails_closed(self) -> None:
        source = self.root / "relr.c"
        source.write_text('#include <unistd.h>\nstatic const char s[]="ok\\n"; '
                          'static const char *p=s; void _start(void) { write(1,p,3); _exit(0); }\n')
        result = subprocess.run(["cc", "-nostartfiles", "-fPIE", "-pie", "-Wl,-z,pack-relative-relocs",
                                 str(source), "-o", str(self.app)], check=False, capture_output=True, text=True)
        if "pack-relative-relocs ignored" in result.stderr or (result.returncode and "unrecognized option" in result.stderr):
            self.skipTest("linker lacks packed relative relocations: " + result.stderr.strip())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(subprocess.run([str(self.app)], check=True, capture_output=True, text=True).stdout, "ok\n")
        self.assertIn((2, 36), module.glibc_versions(self.app))
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("libc6 (>= 2.36)", result.stdout)
        original = self.app.read_bytes()
        self.assertIn(b"GLIBC_ABI_DT_RELR\0", original)
        elf = module.ElfSections(self.app)
        section = next(item for item in elf.sections if item[0] == module.SECTION_DYNAMIC)
        fmt = elf.endian + ("qQ" if elf.bits == 2 else "iI")
        size = struct.calcsize(fmt)
        data = bytearray(original)
        changed = []
        for offset in range(section[1], section[1] + section[2], size):
            tag, _ = struct.unpack_from(fmt, data, offset)
            if tag in (35, 36, 37):
                struct.pack_into(elf.endian + ("q" if elf.bits == 2 else "i"), data, offset, 0x70000000 + tag)
                changed.append(tag)
        self.assertEqual(sorted(changed), [35, 36, 37])
        elf.stream.close()
        self.app.write_bytes(data)
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("libc6 (>= 2.36)", result.stdout)
        self.app.write_bytes(original.replace(b"GLIBC_ABI_DT_RELR\0", b"GLIBC_ABI_XX_RELR\0"))
        result = self.run_subject()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("unknown glibc ABI version GLIBC_ABI_XX_RELR", result.stderr)
        self.assertIn((2, 36), module.glibc_versions(self.app, require_host=False))
        self.app.write_bytes(original.replace(b"GLIBC_ABI_DT_RELR\0", b"GLIBC_2.2.5\0" + b"\0" * 6))
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("libc6 (>= 2.36)", result.stdout)
        elf = module.ElfSections(self.app)
        section = next(item for item in elf.sections if item[0] == module.SECTION_DYNAMIC)
        fmt = elf.endian + ("qQ" if elf.bits == 2 else "iI")
        size = struct.calcsize(fmt)
        data = bytearray(original)
        for offset in range(section[1], section[1] + section[2], size):
            tag, _ = struct.unpack_from(fmt, data, offset)
            if tag == 35:
                struct.pack_into(elf.endian + ("q" if elf.bits == 2 else "i"), data, offset, 0x70000000)
                break
        else:
            self.fail("fixture has no DT_RELRSZ")
        elf.stream.close()
        self.app.write_bytes(data)
        result = self.run_subject()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invalid ELF DT_RELR entries", result.stderr)

    def test_readelf_failure_and_silent_truncation_rejected(self) -> None:
        real = shutil.which("readelf")
        for script in ("exit 1", "exit 0", f'"{real}" "$@" | head -n 5'):
            with self.subTest(script=script):
                self.fake_tool("readelf", script)
                self.assertNotEqual(self.run_subject().returncode, 0)

    def test_ldconfig_empty_and_truncated_rejected(self) -> None:
        real = shutil.which("ldconfig")
        for script in ("exit 1", "exit 0", f'"{real}" "$@" | head -n 3'):
            with self.subTest(script=script):
                self.fake_tool("ldconfig", script)
                self.assertNotEqual(self.run_subject().returncode, 0)

    def test_missing_owner_and_dependency_are_rejected(self) -> None:
        self.fake_tool("dpkg", "exit 0")
        self.assertNotEqual(self.run_subject().returncode, 0)
        (self.fake / "dpkg").unlink()
        subprocess.run(["patchelf", "--add-needed", "libmissing-example.so.1", str(self.app)], check=True)
        result = self.run_subject()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("libmissing-example.so.1", result.stderr)

    def test_dynamic_strings_must_match_the_load_segments(self) -> None:
        elf = module.ElfSections(self.app)
        section = next(item for item in elf.sections if item[0] == module.SECTION_DYNAMIC)
        strings = elf.sections[section[3]]
        data = elf.data(strings)
        entries, _ = module.dynamic_entries(elf)
        address = next(value for tag, value in entries if tag == 5)
        elf.load_segments.append((address + 2, address + 4, strings[1] + 2))
        with self.assertRaisesRegex(ValueError, "ambiguous ELF loader mapping"):
            elf.loader_bytes(address, len(data))
        section_header = elf.section_table + section[3] * elf.section_size
        offset_field = section_header + (24 if elf.bits == 2 else 16)
        offset_format = elf.endian + ("Q" if elf.bits == 2 else "I")
        elf.stream.close()
        original = self.app.read_bytes()
        duplicate_offset = len(original)
        altered = bytearray(original + data)
        struct.pack_into(offset_format, altered, offset_field, duplicate_offset)
        self.app.write_bytes(altered)
        valid = self.run_subject()
        self.assertEqual(valid.returncode, 0, valid.stderr)
        index = data.find(b"libc.so.6\0")
        self.assertGreaterEqual(index, 0)
        altered[duplicate_offset + index:duplicate_offset + index + 10] = b"libz.so.1\0"
        self.app.write_bytes(altered)
        runtime = subprocess.run([str(self.app)], capture_output=True, text=True, check=True)
        self.assertEqual(runtime.stdout.strip(), "test")
        self.assertIn("libz.so.1", module.needed(self.app))
        result = self.run_subject()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("dynamic strings differ from loader mapping", result.stderr)

    def test_dynamic_entries_must_match_the_load_segments(self) -> None:
        elf = module.ElfSections(self.app)
        section = next(item for item in elf.sections if item[0] == module.SECTION_DYNAMIC)
        address = elf.section_address(elf.sections.index(section))
        field = elf.section_table + elf.sections.index(section) * elf.section_size + (16 if elf.bits == 2 else 12)
        encoding = elf.endian + ("Q" if elf.bits == 2 else "I")
        elf.stream.close()
        with self.app.open("r+b") as stream:
            stream.seek(field)
            stream.write(struct.pack(encoding, address + 1))
        result = self.run_subject()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("dynamic entries differ from loader mapping", result.stderr)

    def test_version_needs_must_match_the_load_segments(self) -> None:
        elf = module.ElfSections(self.app)
        section = next(item for item in elf.sections if item[0] == module.SECTION_NEED)
        data = elf.data(section)
        strings = elf.data(elf.sections[section[3]])
        _, count, _, auxiliary, _ = elf.unpack("HHIII", data)
        names = []
        for _ in range(count):
            _, _, _, name, following = elf.unpack("IHHII", data, auxiliary)
            names.append((auxiliary, name, module.version_name(elf, strings, name)))
            auxiliary += following
        self.assertGreaterEqual(len(names), 2)
        newest = max(names, key=lambda item: tuple(int(value) for value in item[2].removeprefix("GLIBC_").split(".")))
        oldest = min(names, key=lambda item: tuple(int(value) for value in item[2].removeprefix("GLIBC_").split(".")))
        field = elf.section_table + elf.sections.index(section) * elf.section_size + (24 if elf.bits == 2 else 16)
        encoding = elf.endian + ("Q" if elf.bits == 2 else "I")
        elf.stream.close()
        original = self.app.read_bytes()
        altered = bytearray(original + data)
        struct.pack_into(encoding, altered, field, len(original))
        self.app.write_bytes(altered)
        valid = self.run_subject()
        self.assertEqual(valid.returncode, 0, valid.stderr)
        struct.pack_into(elf.endian + "I", altered, len(original) + newest[0] + 8, oldest[1])
        self.app.write_bytes(altered)
        self.assertEqual(subprocess.run([str(self.app)], capture_output=True, text=True, check=True).stdout.strip(), "test")
        version_output = subprocess.run(["readelf", "-VW", str(self.app)], capture_output=True, text=True, check=True).stdout
        self.assertNotIn("Name: " + newest[2], version_output)
        result = self.run_subject()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("version needs differ from loader mapping", result.stderr)

    def test_unreachable_and_origin_reachable_library(self) -> None:
        source = module.ldconfig_cache()["libz.so.1"]
        owner = module.package_owner(source)
        self.assertTrue(owner)
        subprocess.run(["patchelf", "--add-needed", "libz.so.1", str(self.app)], check=True)
        directory = self.bundle / "unrelated"
        directory.mkdir()
        shutil.copyfile(source, directory / "libz.so.1")
        self.assert_depends_on(owner, True)
        subprocess.run(["patchelf", "--set-rpath", "$ORIGIN/unrelated", str(self.app)], check=True)
        self.assert_depends_on(owner, False)

    def test_plugin_zlib_after_a_host_load_keeps_host_zlib(self) -> None:
        """The program maps host zlib through a host library at startup; a plugin with a purely bundled RUNPATH then binds to that copy."""
        real = module.ldconfig_cache()
        zlib = real["libz.so.1"]
        host = self.root / "host"
        host.mkdir()
        fixhost = host / "libfixhost.so.1"
        source = self.root / "fixhost.c"
        source.write_text('#include <zlib.h>\nint fixhost(void) { return zlibVersion() == 0; }\n')
        subprocess.run(["cc", "-shared", "-fPIC", "-Wl,-soname,libfixhost.so.1", str(source), zlib, "-o", str(fixhost)], check=True)
        plugin_source = self.root / "plugin.c"
        plugin_source.write_text("int plugin(void) { return 1; }\n")
        plugins = self.bundle / "plugins"
        plugins.mkdir()
        subprocess.run(["cc", "-shared", "-fPIC", str(plugin_source), zlib, "-Wl,-rpath,$ORIGIN/../lib",
                        "-o", str(plugins / "libplugin.so")], check=True)
        (self.bundle / "lib").mkdir()
        shutil.copyfile(zlib, self.bundle / "lib/libz.so.1")
        self.assertEqual(module.elf_search_paths(plugins / "libplugin.so", module.needed(plugins / "libplugin.so"))[0],
                         ["$ORIGIN/../lib"], "the plugin's RUNPATH is purely bundled")
        self.fake_tool("dpkg", f'[ "$1 $2" = "-S {fixhost}" ] && {{ echo "libfixhost1:amd64: {fixhost}"; exit 0; }}\n'
                       f'exec "{shutil.which("dpkg")}" "$@"')
        loaded_by_program = self.root / "loaded.c"
        loaded_by_program.write_text("int fixhost(void); int main(void) { return fixhost(); }\n")
        scanned = {"libfixhost.so.1": str(fixhost)}
        info = self.root / "info"
        info.mkdir()
        (info / "libfixhost1.symbols").write_text("libfixhost.so.1 libfixhost1 #MINVER#\n fixhost@Base 1.0\n")

        def depends() -> str:
            module.deb_dynsym.exports.cache_clear()
            with patch.object(module, "ldconfig_cache", return_value={**real, **scanned}), \
                    patch.object(module.deb_symbols, "INFO_DIR", info), \
                    patch.dict(os.environ, {"PATH": str(self.fake) + os.pathsep + os.environ["PATH"]}):
                return module.dependencies(self.bundle)

        subprocess.run(["cc", str(loaded_by_program), str(fixhost), "-o", str(self.app)], check=True)
        self.assertIn("zlib1g", depends(), "the program maps host zlib before the bundled copy can be bound")
        subprocess.run(["cc", str(self.root / "app.c"), "-o", str(self.app)], check=True)
        self.assertNotIn("zlib1g", depends(), "without that load the bundled zlib is the only one a plugin binds")

    def test_loader_binds_a_plugin_to_the_copy_already_mapped(self) -> None:
        """The premise of the startup rule, with the real loader: a plugin's libz.so.1 binds to the mapped host copy, not its RUNPATH's."""
        zlib = module.ldconfig_cache()["libz.so.1"]
        host = self.root / "host"
        host.mkdir()
        fixhost = host / "libfixhost.so.1"
        source = self.root / "fixhost.c"
        source.write_text('#include <zlib.h>\nint fixhost(void) { return zlibVersion() == 0; }\n')
        subprocess.run(["cc", "-shared", "-fPIC", "-Wl,-soname,libfixhost.so.1", str(source), zlib, "-o", str(fixhost)], check=True)
        plugin_source = self.root / "plugin.c"
        plugin_source.write_text("int plugin(void) { return 1; }\n")
        plugin = self.root / "lib" / "libplugin.so"
        plugin.parent.mkdir(parents=True)
        bundled = self.bundle / "lib/libz.so.1"
        bundled.parent.mkdir(parents=True)
        shutil.copyfile(zlib, bundled)
        subprocess.run(["cc", "-shared", "-fPIC", str(plugin_source), zlib, "-Wl,-rpath,$ORIGIN/../bundle/lib",
                        "-o", str(plugin)], check=True)
        driver = self.root / "driver.c"
        driver.write_text('#include <dlfcn.h>\n#include <stdio.h>\n#include <string.h>\nint fixhost(void);\n'
                          'int main(int argc, char **argv) { char line[4096]; if (fixhost() != 0 || argc != 2) return 1; '
                          'if (!dlopen(argv[1], RTLD_NOW)) { fputs(dlerror(), stderr); return 1; } '
                          'FILE *f = fopen("/proc/self/maps", "r"); if (!f) return 1; '
                          'while (fgets(line, sizeof(line), f)) if (strstr(line, "libz.so")) fputs(line, stdout); return fclose(f); }\n')
        program = self.root / "driver"
        subprocess.run(["cc", str(driver), str(fixhost), "-ldl", f"-Wl,-rpath,{host}", "-o", str(program)], check=True)
        environment = dict(os.environ)
        environment.pop("LD_LIBRARY_PATH", None)
        environment.pop("LD_PRELOAD", None)
        mapped = subprocess.run([str(program), str(plugin)], env=environment, check=True, capture_output=True, text=True).stdout
        self.assertIn(os.path.realpath(zlib), mapped)
        self.assertNotIn(str(bundled), mapped, "the RUNPATH copy is never mapped: the loader matched the host SONAME")

    def test_untrusted_search_path_before_bundled_library_fails_closed(self) -> None:
        source = module.ldconfig_cache()["libz.so.1"]
        outside = self.root / "outside"
        outside.mkdir()
        inside = self.bundle / "private"
        inside.mkdir()
        for directory in (outside, inside):
            shutil.copyfile(source, directory / "libz.so.1")
        app_source = self.root / "search-order.c"
        app_source.write_text('#include <stdio.h>\n#include <string.h>\n#include <zlib.h>\n'
                              'int main(void) { char line[4096]; FILE *f=fopen("/proc/self/maps", "r"); '
                              'if (!f || !zlibVersion()) return 1; '
                              'while (fgets(line, sizeof(line), f)) if (strstr(line, "libz.so")) fputs(line, stdout); '
                              'return fclose(f); }\n')
        environment = dict(os.environ)
        environment.pop("LD_LIBRARY_PATH", None)
        environment.pop("LD_PRELOAD", None)
        for legacy in (False, True):
            for first_outside in (True, False):
                with self.subTest(legacy=legacy, first_outside=first_outside):
                    paths = ["$ORIGIN/../outside", "$ORIGIN/private"]
                    if not first_outside:
                        paths.reverse()
                    options = ["-Wl,--disable-new-dtags"] if legacy else []
                    subprocess.run(["cc", str(app_source), "-lz", *options,
                                    "-Wl,-rpath," + ":".join(paths), "-o", str(self.app)], check=True)
                    actual = subprocess.run([str(self.app)], env=environment, check=True, capture_output=True, text=True)
                    selected = outside if first_outside else inside
                    self.assertIn(str(selected / "libz.so.1"), actual.stdout)
                    result = self.run_subject()
                    if first_outside:
                        self.assertNotEqual(result.returncode, 0)
                        self.assertIn("unproven earlier ELF search path for libz.so.1", result.stderr)
                    else:
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertNotIn(module.package_owner(source), result.stdout)

    def test_gpu_path_precedes_runpath_but_not_legacy_rpath(self) -> None:
        source = module.ldconfig_cache()["libz.so.1"]
        outside = self.root / "outside"
        outside.mkdir()
        runtime = self.bundle / "runtime"
        library = runtime / "lib"
        library.mkdir(parents=True)
        binary = runtime / "bin/python3.bin"
        binary.parent.mkdir()
        for directory in (outside, library):
            shutil.copyfile(source, directory / "libz.so.1")
        app_source = self.root / "environment-order.c"
        app_source.write_text('#include <stdio.h>\n#include <string.h>\n#include <zlib.h>\n'
                              'int main(void) { char line[4096]; FILE *f=fopen("/proc/self/maps", "r"); '
                              'if (!f || !zlibVersion()) return 1; '
                              'while (fgets(line, sizeof(line), f)) if (strstr(line, "libz.so")) fputs(line, stdout); '
                              'return fclose(f); }\n')
        environment = dict(os.environ, LD_LIBRARY_PATH=str(library))
        environment.pop("LD_PRELOAD", None)
        for legacy in (False, True):
            with self.subTest(legacy=legacy):
                options = ["-Wl,--disable-new-dtags"] if legacy else []
                subprocess.run(["cc", str(app_source), "-lz", *options, "-Wl,-rpath," + str(outside),
                                "-o", str(binary)], check=True)
                actual = subprocess.run([str(binary)], env=environment, check=True, capture_output=True, text=True)
                self.assertIn(str((outside if legacy else library) / "libz.so.1"), actual.stdout)
                search, rpath_before_environment = module.elf_search_paths(binary, module.needed(binary))
                self.assertEqual(rpath_before_environment, legacy)
                if legacy:
                    with self.assertRaisesRegex(ValueError, "unproven earlier ELF search path"):
                        module.bundled_import(self.bundle, binary, "libz.so.1", search, True, set(), True)
                else:
                    self.assertTrue(module.bundled_import(self.bundle, binary, "libz.so.1", search, True, set()))

    def test_incompatible_local_library_keeps_host_dependency(self) -> None:
        source = module.ldconfig_cache()["libz.so.1"]
        owner = module.package_owner(source)
        self.assertTrue(owner)
        directory = self.bundle / "private"
        directory.mkdir()
        local = directory / "libz.so.1"
        shutil.copyfile(source, local)
        original = local.read_bytes()
        app_source = self.root / "maps.c"
        app_source.write_text('#include <stdio.h>\n#include <string.h>\n#include <zlib.h>\n'
                              'int main(void) { char line[4096]; FILE *f=fopen("/proc/self/maps", "r"); '
                              'if (!f || !zlibVersion()) return 1; '
                              'while (fgets(line, sizeof(line), f)) if (strstr(line, "libz.so")) fputs(line, stdout); '
                              'return fclose(f); }\n')
        subprocess.run(["cc", str(app_source), "-lz", "-Wl,-rpath,$ORIGIN/private", "-o", str(self.app)], check=True)
        env = dict(os.environ)
        env.pop("LD_LIBRARY_PATH", None)
        env.pop("LD_PRELOAD", None)
        output = subprocess.run([str(self.app)], env=env, check=True, capture_output=True, text=True).stdout
        self.assertIn(str(local), output)
        self.assert_depends_on(owner, False)
        data = bytearray(original)
        data[18] ^= 1
        local.write_bytes(data)
        output = subprocess.run([str(self.app)], env=env, check=True, capture_output=True, text=True).stdout
        self.assertIn(os.path.realpath(source), output)
        self.assertNotIn(str(local), output)
        self.assert_depends_on(owner, True)
        for index in (4, 5):
            data = bytearray(original)
            data[index] = 3 - data[index]
            local.write_bytes(data)
            self.assertFalse(module.compatible_bundled_elf(local, self.bundle, self.app))
        local.write_bytes(b"not an ELF")
        self.assertFalse(module.compatible_bundled_elf(local, self.bundle, self.app))

    def test_executables_cannot_satisfy_bundled_shared_libraries(self) -> None:
        source = self.root / "zlib.c"
        source.write_text('#include <zlib.h>\nint main(void) { return zlibVersion() == 0; }\n')
        subprocess.run(["cc", str(source), "-Wl,-rpath,$ORIGIN", "-lz", "-o", str(self.app)], check=True)
        candidate = self.bundle / "libz.so.1"
        shutil.copyfile(module.ldconfig_cache()["libz.so.1"], candidate)
        env = dict(os.environ)
        env.pop("LD_LIBRARY_PATH", None)
        env.pop("LD_PRELOAD", None)
        self.assertEqual(subprocess.run([str(self.app)], env=env, check=False).returncode, 0)
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        for flags, message in ((["-no-pie"], "cannot dynamically load executable"),
                               (["-fPIE", "-pie"], "cannot dynamically load position-independent executable")):
            with self.subTest(flags=flags):
                empty = self.root / "empty.c"
                empty.write_text("int main(void) { return 0; }\n")
                subprocess.run(["cc", *flags, str(empty), "-o", str(candidate)], check=True)
                failure = subprocess.run([str(self.app)], env=env, text=True, capture_output=True, check=False)
                self.assertNotEqual(failure.returncode, 0)
                self.assertIn(message, failure.stderr)
                result = self.run_subject()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("bundled dependency is not a loadable shared object", result.stderr)

    def test_incompatible_candidates_do_not_satisfy_wrapper_or_preload(self) -> None:
        source = module.ldconfig_cache()["libz.so.1"]
        runtime = self.bundle / "runtime"
        directory = runtime / "lib"
        directory.mkdir(parents=True)
        importer = directory / "python3.14/site-packages/extension.so"
        importer.parent.mkdir(parents=True)
        shutil.copyfile(self.app, importer)
        local = directory / "libz.so.1"
        shutil.copyfile(source, local)
        original = local.read_bytes()
        with patch.object(module, "python_preloads_active", return_value=True):
            for identity_matches in (True, False):
                data = bytearray(original)
                if not identity_matches:
                    data[18] ^= 1
                local.write_bytes(data)
                for name, search, gpu, preloads in ((str(local), [], False, set()),
                                                    ("libz.so.1", [str(directory)], False, set()),
                                                    ("libz.so.1", [], True, set()),
                                                    ("libz.so.1", [], False, {"libz.so.1"})):
                    with self.subTest(identity_matches=identity_matches, name=name, gpu=gpu, preloads=preloads):
                        self.assertEqual(module.bundled_import(self.bundle, importer, name, search, gpu, preloads),
                                         identity_matches)

    def test_gpu_launcher_library_path_and_waived_provider(self) -> None:
        source = module.ldconfig_cache()["libz.so.1"]
        owner = module.package_owner(source)
        self.assertTrue(owner)
        subprocess.run(["patchelf", "--add-needed", "libz.so.1", str(self.app)], check=True)
        directory = self.bundle / "runtime/lib"
        directory.mkdir(parents=True)
        shutil.copyfile(source, directory / "libz.so.1")
        self.assert_depends_on(owner, True)
        (self.bundle / "bundle.json").write_text(json.dumps({"glibc": False, "host_gpu_sonames": ["libcuda.so.1"]}))
        self.assert_depends_on(owner, True)
        runtime_app = self.bundle / "runtime/bin/python3"
        runtime_app.parent.mkdir(parents=True)
        self.app.rename(runtime_app)
        self.assert_depends_on(owner, True)
        loader_script = SUBJECT.with_name("bundle-loader.sh")
        subprocess.run(["bash", str(loader_script), "--beside", "--external-library-path", str(self.bundle),
                        str(directory), "runtime/bin/python3"], check=True, stdout=subprocess.DEVNULL)
        shutil.rmtree(directory / "glibc")
        for bundled in ("", "1"):
            env = {"PATH": "/usr/bin:/bin", "KATAGLYPHIS_BUNDLED_GLIBC": bundled, "LD_DEBUG": "libs"}
            execution = subprocess.run([str(runtime_app)], env=env, check=True, text=True, capture_output=True)
            self.assertIn("/lib/libz.so.1", execution.stderr)
        self.assert_depends_on(owner, False)

    def assert_stated_library_path(self, flags: list[str]) -> None:
        source = module.ldconfig_cache()["libz.so.1"]
        owner = module.package_owner(source)
        self.assertTrue(owner)
        capi = self.bundle / "runtime/lib/python3.15/site-packages/onnxruntime/capi"
        capi.mkdir(parents=True)
        shutil.copyfile(source, capi / "libz.so.1")
        plugin_source = self.root / "plugin.c"
        plugin_source.write_text("int plugin(void) { return 1; }\n")
        subprocess.run(["cc", "-shared", "-fPIC", str(plugin_source), "-o", str(capi / "libplugin.so")], check=True)
        subprocess.run(["patchelf", "--add-needed", "libz.so.1", str(capi / "libplugin.so")], check=True)
        runtime_app = self.bundle / "runtime/bin/python3"
        runtime_app.parent.mkdir(parents=True)
        self.app.rename(runtime_app)
        self.assert_depends_on(owner, True, "an unwrapped interpreter states no library path")
        subprocess.run(["bash", str(SUBJECT.with_name("bundle-loader.sh")), "--beside", *flags,
                        "--library-path", str(capi.relative_to(self.bundle)), str(self.bundle),
                        str(self.bundle / "runtime/lib"), "runtime/bin/python3"], check=True, stdout=subprocess.DEVNULL)
        shutil.rmtree(self.bundle / "runtime/lib/glibc")
        self.assertTrue(module.isolated_interpreter_ready(self.bundle))
        self.assert_depends_on(owner, False, "the launcher hands the loader capi on both glibc paths")
        launcher = runtime_app.read_text()
        runtime_app.write_text(launcher.replace("/python3.15/", "/python3.14/", 1))
        self.assertFalse(module.isolated_interpreter_ready(self.bundle), "one glibc path without the directory")
        self.assert_depends_on(owner, True)

    def test_stated_library_path_satisfies_an_unpatched_module(self) -> None:
        self.assert_stated_library_path([])

    def test_stated_library_path_with_external_paths(self) -> None:
        self.assert_stated_library_path(["--external-library-path"])

    def test_gpu_unwrapped_executable_keeps_host_library_dependency(self) -> None:
        source = module.ldconfig_cache()["libz.so.1"]
        owner = module.package_owner(source)
        directory = self.bundle / "runtime/lib"
        directory.mkdir(parents=True)
        shutil.copyfile(source, directory / "libz.so.1")
        (self.bundle / "bundle.json").write_text(json.dumps({"glibc": False, "host_gpu_sonames": ["libcuda.so.1"]}))
        self.make_gpu_wrapper(directory)
        shutil.rmtree(directory / "glibc")
        self.assertTrue(module.gpu_launcher_ready(self.bundle))
        library_source = self.root / "consumer.c"
        library_source.write_text('extern const char *zlibVersion(void); const char *fixture(void) { return zlibVersion(); }\n')
        library = directory / "libfixture.so"
        subprocess.run(["cc", "-shared", "-fPIC", str(library_source), "-Wl,-soname,libfixture.so", "-l:libz.so.1",
                        "-o", str(library)], check=True)
        executable_source = self.root / "standalone.c"
        executable_source.write_text('#include <stdio.h>\n#include <string.h>\nextern const char *fixture(void);\n'
                                     'int main(void) { char line[4096]; FILE *f = fopen("/proc/self/maps", "r"); '
                                     'if (!f || !fixture()) return 1; while (fgets(line, sizeof(line), f)) '
                                     'if (strstr(line, "libz.so")) fputs(line, stdout); return 0; }\n')
        executable = self.bundle / "bin/direct"
        executable.parent.mkdir()
        subprocess.run(["cc", str(executable_source), "-L" + str(directory), "-l:libfixture.so",
                        "-Wl,-rpath,$ORIGIN/../runtime/lib", "-o", str(executable)], check=True)
        environment = dict(os.environ)
        environment.pop("LD_LIBRARY_PATH", None)
        environment.pop("LD_PRELOAD", None)
        actual = subprocess.run([str(executable)], env=environment, check=True, capture_output=True, text=True)
        self.assertIn(os.path.realpath(source), actual.stdout)
        self.assertNotIn(str(directory / "libz.so.1"), actual.stdout)
        self.assertFalse(module.gpu_launcher_ready(self.bundle))
        self.assert_depends_on(owner, True)

    def test_python_preload_requires_sitecustomize_and_bundle_library(self) -> None:
        source = module.ldconfig_cache()["libz.so.1"]
        owner = module.package_owner(source)
        directory = self.bundle / "runtime/lib"
        site = directory / "python3.14/site-packages"
        site.mkdir(parents=True)
        shutil.copyfile(source, directory / "libz.so.1")
        (directory / "preload.list").write_text("libz.so.1\n")
        module_file = site / "extension.so"
        source_file = self.root / "extension.c"
        source_file.write_text("int fixture(void) { return 1; }\n")
        subprocess.run(["cc", "-shared", "-fPIC", str(source_file), "-o", str(module_file)], check=True)
        subprocess.run(["patchelf", "--add-needed", "libz.so.1", str(module_file)], check=True)
        self.assert_depends_on(owner, True)
        (site / "sitecustomize.py").write_text(module.SITE_CUSTOMIZE)
        self.app.unlink()
        runtime = self.bundle / "runtime/bin/python3.14"
        runtime.parent.mkdir(parents=True)
        probe_source = self.root / "probe.c"
        proof = json.dumps([str(self.bundle / "runtime"), str(site / "sitecustomize.py"), 1, 0, 1, [str(site)],
                            [str(directory / "libz.so.1")]])
        probe_source.write_text(f'#include <stdio.h>\nint main(void) {{ puts({json.dumps(proof)}); }}\n')
        subprocess.run(["cc", str(probe_source), "-o", str(runtime)], check=True)
        runtime.with_name("python3").symlink_to("python3.14")
        loader_script = SUBJECT.with_name("bundle-loader.sh")
        subprocess.run(["bash", str(loader_script), "--beside", str(self.bundle), str(directory),
                        "runtime/bin/python3.14"], check=True, stdout=subprocess.DEVNULL)
        shutil.rmtree(directory / "glibc")
        launcher = self.bundle / "bin/fixture"
        launcher.parent.mkdir()
        launcher.write_text('''#!/bin/sh
# fixture launcher
here=$(dirname "$(readlink -f "$0")")
root=$(dirname "$here")
export DATA_DIR="$root/share/fixture"

exec "$root/runtime/bin/python3" -I -B -c 'import sys; sys.argv[0] = "fixture"; from fixture import main as _entry; sys.exit(_entry())' "$@"
''')
        (self.bundle / "bundle.json").write_text(json.dumps({"glibc": False, "scripts": ["fixture"]}))
        self.assertTrue(module.isolated_entry_ready(self.bundle, "fixture"))
        self.assertTrue(module.isolated_interpreter_ready(self.bundle))
        command = 'import sys,ctypes; sys.prefix=sys.argv[1]; exec(open(sys.argv[2]).read()); ctypes.CDLL(sys.argv[3])'
        subprocess.run(["python3", "-I", "-S", "-c", command, str(self.bundle / "runtime"),
                        str(site / "sitecustomize.py"), str(module_file)], check=True)
        self.assert_depends_on(owner, False)
        self.assert_preload_pth_scope(site, module_file, source, directory, owner)
        self.assert_probe_mutations(site, source, directory, owner, runtime, probe_source)
        original = launcher.read_text()
        launcher.write_text(original.replace(" -I -B ", " -B "))
        self.assert_depends_on(owner, True)
        launcher.write_text(original)
        interpreter = runtime.read_text()
        runtime.write_text(interpreter.replace('"$@"', '"$@"; true', 1))
        self.assert_depends_on(owner, True)
        (directory / "libz.so.1").unlink()
        (self.bundle / "bundle.json").write_text(json.dumps({"glibc": False, "unresolved_allowed": ["libz.so.1"]}))
        self.assert_depends_on(owner, False)

    def assert_probe_mutations(self, site: Path, source: str, directory: Path, owner: str,
                               runtime: Path, probe_source: Path) -> None:
        binary = runtime.with_name("python3.14.bin")
        original_binary = binary.read_bytes()
        wrong_proof = json.dumps([str(self.bundle / "runtime"), str(site / "sitecustomize.py"), 0, 0, 1, [str(site)],
                                  [str(directory / "libz.so.1")]])
        probe_source.write_text(f'#include <stdio.h>\nint main(void) {{ puts({json.dumps(wrong_proof)}); }}\n')
        subprocess.run(["cc", str(probe_source), "-o", str(binary)], check=True)
        self.assert_depends_on(owner, True)
        conflicting = json.dumps([str(self.bundle / "runtime"), str(site / "sitecustomize.py"), 1, 0, 1,
                                  [str(site)], [str(directory / "libz.so.1"), source]])
        probe_source.write_text(f'#include <stdio.h>\nint main(void) {{ puts({json.dumps(conflicting)}); }}\n')
        subprocess.run(["cc", str(probe_source), "-o", str(binary)], check=True)
        self.assert_depends_on(owner, True)
        binary.write_bytes(original_binary)
        preload = directory / "libz.so.1"
        original_preload = preload.read_bytes()
        subprocess.run(["patchelf", "--set-soname", "libz-wrong.so.1", str(preload)], check=True)
        self.assert_depends_on(owner, True)
        preload.write_bytes(original_preload)

    def assert_preload_pth_scope(self, site: Path, module_file: Path, source: str,
                                 directory: Path, owner: str) -> None:
        other_site = directory / "python3.13/site-packages"
        other_site.mkdir(parents=True)
        (other_site / "sitecustomize.py").write_text(module.SITE_CUSTOMIZE)
        self.assertFalse(module.python_preloads_active(self.bundle, other_site / "extension.so"))
        standalone = self.bundle / "bin/standalone"
        source_file = self.root / "standalone-preload.c"
        source_file.write_text('#include <dlfcn.h>\n#include <stdio.h>\n#include <string.h>\n'
                               'int main(int argc, char **argv) { char line[4096]; '
                               'if (argc != 2 || !dlopen(argv[1], RTLD_NOW)) return 1; '
                               'FILE *f = fopen("/proc/self/maps", "r"); if (!f) return 1; '
                               'while (fgets(line, sizeof(line), f)) if (strstr(line, "libz.so")) fputs(line, stdout); '
                               'return 0; }\n')
        subprocess.run(["cc", str(source_file), "-ldl", "-o", str(standalone)], check=True)
        self.assert_depends_on(owner, True)
        standalone.unlink()
        linked = directory / "linked-site"
        linked.symlink_to(other_site, target_is_directory=True)
        self.assert_depends_on(owner, True)
        linked.unlink()
        (site / "early.pth").write_text("# passive path\noptional-directory\n")
        self.assert_depends_on(owner, False)
        (site / "early_loader.py").write_text(f"import ctypes\nhandle = ctypes.CDLL({str(module_file)!r})\n")
        for payload in (b"import early_loader\n", b"import\tearly_loader\n", b"\xef\xbb\xbfimport early_loader\n", b"\xff\n"):
            with self.subTest(payload=payload):
                (site / "early.pth").write_bytes(payload)
                self.assert_depends_on(owner, True)
        (site / "early.pth").write_text("import early_loader\n")
        early = ('import os,site,sys; sys.prefix=sys.argv[1]; site.addsitedir(sys.argv[2]); '
                 'exec(open(sys.argv[5]).read()); paths=open("/proc/self/maps").read(); '
                 'assert os.path.realpath(sys.argv[3]) in paths and os.path.realpath(sys.argv[4]) in paths, '
                 '[(os.path.realpath(p), os.path.realpath(p) in paths) for p in sys.argv[3:]]')
        subprocess.run(["python3", "-I", "-S", "-c", early, str(self.bundle / "runtime"), str(site),
                        source, str(directory / "libz.so.1"), str(site / "sitecustomize.py")], check=True)
        (site / "early.pth").unlink()

    def test_elf_version_table_mismatch_and_truncation_rejected(self) -> None:
        elf = module.ElfSections(self.app)
        section = next(item for item in elf.sections if item[0] == module.SECTION_NEED)
        elf.stream.close()
        original = self.app.read_bytes()
        with self.app.open("r+b") as stream:
            stream.seek(section[1] + 2)
            stream.write(struct.pack(elf.endian + "H", 65535))
        self.assertNotEqual(self.run_subject().returncode, 0)
        self.app.write_bytes(original)
        with self.app.open("r+b") as stream:
            # Zero the version-needs section type while DT_VERNEEDNUM still requires it.
            header = original[:64]
            section_offset = struct.unpack_from(elf.endian + ("Q" if elf.bits == 2 else "I"), header, 40 if elf.bits == 2 else 32)[0]
            section_size = struct.unpack_from(elf.endian + "H", header, 58 if elf.bits == 2 else 46)[0]
            section_index = elf.sections.index(section)
            stream.seek(section_offset + section_index * section_size + 4)
            stream.write(bytes(4))
        for bundled in (False, True):
            with self.subTest(bundled_glibc=bundled):
                (self.bundle / "bundle.json").write_text(json.dumps({"glibc": bundled}))
                result = self.run_subject()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("version sections do not match", result.stderr)

    def test_static_elf_is_valid(self) -> None:
        source = self.root / "static.c"
        source.write_text("void _start(void) { for (;;) {} }\n")
        subprocess.run(["cc", "-nostdlib", "-static", str(source), "-o", str(self.app)], check=True)
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "libc6 (>= 2.17)")

    def cxx_app(self) -> dict[str, set[str]]:
        source = self.root / "app.cc"
        source.write_text('#include <iostream>\nint main() { std::cout << "ok"; return 0; }\n')
        subprocess.run(["c++", str(source), "-o", str(self.app)], check=True)
        return module.version_needs(self.app)

    def symbols_bound(self, table: str) -> str:
        """Depends with the host's symbols files replaced by `libstdc++6.symbols` holding `table`."""
        info = self.root / "info"
        info.mkdir(exist_ok=True)
        (info / "libstdc++6.symbols").write_text(table)
        with patch.object(module.deb_symbols, "INFO_DIR", info):
            return module.dependencies(self.bundle)

    def node_lines(self, version: str) -> str:
        nodes = sorted(self.cxx_app()["libstdc++.so.6"])
        return "libstdc++.so.6 libstdc++6 #MINVER#\n" + "".join(f" {node}@{node} {version}\n" for node in nodes)

    def test_version_node_sets_the_package_minimum(self) -> None:
        table = self.node_lines("3.4")
        first = table.splitlines()[1].split()[0]
        self.assertIn("libstdc++6 (>= 3.4)", self.symbols_bound(table))
        self.assertIn("libstdc++6 (>= 15)", self.symbols_bound(table.replace(f"{first} 3.4", f"{first} 15")))

    def test_comparison_is_dpkgs_not_the_strings(self) -> None:
        table = self.node_lines("9")
        first = table.splitlines()[1].split()[0]
        self.assertIn("libstdc++6 (>= 13.1)", self.symbols_bound(table.replace(f"{first} 9", f"{first} 13.1")))
        self.assertIn("libstdc++6 (>= 1:2)", self.symbols_bound(table.replace(f"{first} 9", f"{first} 1:2")))

    def test_a_node_takes_its_first_version_from_real_symbols(self) -> None:
        table = self.node_lines("1.0")
        first = table.splitlines()[1].split()[0].partition("@")[0]
        extra = f' (c++)"foo(int)@{first}" 2.0 1\n later@{first} 99\n'
        self.assertIn("libstdc++6 (>= 2.0)", self.symbols_bound(table.replace(f" {first}@{first} 1.0\n", extra)))

    def test_version_zero_sets_no_minimum(self) -> None:
        depends = self.symbols_bound(self.node_lines("0"))
        self.assertIn("libstdc++6", depends)
        self.assertNotIn("libstdc++6 (", depends)

    def test_metadata_gaps_fail_or_stay_unversioned_visibly(self) -> None:
        table = self.node_lines("3.4")
        node = table.splitlines()[1]
        with self.assertRaisesRegex(ValueError, "lists no version node"):
            self.symbols_bound(table.replace(node + "\n", ""))
        with self.assertRaisesRegex(ValueError, "malformed symbols line"):
            self.symbols_bound(table + " broken\n")
        with self.assertRaisesRegex(ValueError, "malformed symbols header"):
            self.symbols_bound(table + "header-alone\n")
        for changed in (table.replace("#MINVER#", "(>= 1)"), table.replace("libstdc++.so.6 ", "libother.so.1 ")):
            with self.subTest(changed=changed.splitlines()[0]), patch("sys.stderr") as stderr:
                self.assertNotIn("libstdc++6 (", self.symbols_bound(changed))
                self.assertIn("stays unversioned", "".join(str(c.args[0]) for c in stderr.write.call_args_list))

    def test_no_symbols_file_stays_unversioned_visibly(self) -> None:
        self.cxx_app()
        with patch.object(module.deb_symbols, "INFO_DIR", self.root / "nothing"), patch("sys.stderr") as stderr:
            self.assertNotIn("libstdc++6 (", module.dependencies(self.bundle))
            self.assertIn("installs no symbols file", "".join(str(c.args[0]) for c in stderr.write.call_args_list))

    def test_a_bundled_import_sets_no_host_minimum(self) -> None:
        source = self.root / "app.cc"
        source.write_text('#include <iostream>\nint main() { std::cout << "ok"; return 0; }\n')
        library = subprocess.run(["c++", "-print-file-name=libstdc++.so.6"], capture_output=True, text=True, check=True).stdout.strip()
        lib_dir = self.bundle / "lib"
        lib_dir.mkdir()
        shutil.copy(library, lib_dir / "libstdc++.so.6")
        subprocess.run(["c++", str(source), "-Wl,--disable-new-dtags,-rpath,$ORIGIN/lib", "-o", str(self.app)], check=True)
        needs = module.version_needs(self.app)
        self.assertIn("libstdc++.so.6", needs)
        self.assertNotIn("libstdc++6", module.dependencies(self.bundle))

    def test_only_host_bound_importers_raise_the_minimum(self) -> None:
        table = self.node_lines("1.0")
        source = self.root / "newer.cc"
        source.write_text('#include <print>\nint main() { std::println("ok"); return 0; }\n')
        library = subprocess.run(["c++", "-print-file-name=libstdc++.so.6"], capture_output=True, text=True, check=True).stdout.strip()
        lib_dir = self.bundle / "lib"
        lib_dir.mkdir()
        shutil.copy(library, lib_dir / "libstdc++.so.6")
        built = subprocess.run(["c++", "-std=c++23", str(source), "-Wl,--disable-new-dtags,-rpath,$ORIGIN/lib",
                                "-o", str(self.bundle / "newer")], check=False, capture_output=True, text=True)
        if built.returncode:
            self.skipTest("this compiler has no std::println: " + built.stderr[:200])
        extra = module.version_needs(self.bundle / "newer")["libstdc++.so.6"] - module.version_needs(self.app)["libstdc++.so.6"]
        self.assertTrue(extra, "the bundled importer must need a node the host-bound one does not")
        self.assertIn("libstdc++6 (>= 1.0)", self.symbols_bound(table))

    def test_a_failed_comparison_fails_the_scan(self) -> None:
        with patch.object(module.deb_symbols.subprocess, "run") as run:
            run.return_value = subprocess.CompletedProcess([], 2, stdout=b"", stderr=b"")
            with self.assertRaisesRegex(ValueError, "cannot compare"):
                module.deb_symbols.newest({"1", "2"})

    def test_an_unowned_libstdcxx_copy_fails_the_scan(self) -> None:
        """An ld.so cache's first match that no package owns (the image's /opt GCC) fails the scan; it never gets a Debian owner."""
        self.cxx_app()
        copy_dir = self.root / "unowned"
        copy_dir.mkdir()
        copy = copy_dir / "libstdc++.so.6"
        shutil.copyfile(module.ldconfig_cache()["libstdc++.so.6"], copy)
        pinned = {**module.ldconfig_cache(), "libstdc++.so.6": str(copy)}
        with patch.object(module, "ldconfig_cache", return_value=pinned):
            with self.assertRaisesRegex(ValueError, r"no installed package provides libstdc\+\+\.so\.6"):
                module.dependencies(self.bundle)

    def test_host_metadata_end_to_end(self) -> None:
        self.cxx_app()
        real = module.deb_symbols.symbols_file("libstdc++6")
        if real is None:
            self.skipTest("this host has no libstdc++6 symbols file")
        self.pin_debian_runtime_for_subprocesses()
        result = self.run_subject()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertRegex(result.stdout, r"libstdc\+\+6 \(>= [0-9]")

    def test_parse_accepts_debian_forms(self) -> None:
        table = module.deb_symbols.parse_symbols(
            'libx.so.1 libx1 #MINVER#\n| libx1-alt\n* Build-Depends-Package: libx-dev\n# note\n'
            ' (c++)"f(int)@V1" 1.0\n (arch=amd64)g@V2 2.0 3\n h@Base 1\n', "fixture")
        self.assertEqual({"V1": {"1.0"}, "V2": {"2.0"}}, table["libx.so.1"].nodes)
        self.assertEqual({("g", "V2"): "2.0", ("h", "Base"): "1"}, table["libx.so.1"].symbols)
        self.assertTrue(table["libx.so.1"].patterns, "a c++ name is a pattern, not a literal")


if __name__ == "__main__":
    unittest.main()

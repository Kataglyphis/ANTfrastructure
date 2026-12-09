#!/usr/bin/env python3
"""Per-symbol Debian minimums on compiled fixtures: unversioned exports (GLib's shape), symbols inside a node, and the real host GLib."""
import importlib.util
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SUBJECT = Path(__file__).resolve().parents[1] / "06-packaging/python-app-deb-depends.py"
spec = importlib.util.spec_from_file_location("deb_depends_symbols", SUBJECT)
assert spec is not None and spec.loader is not None
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
SOURCE = "int fix_old(void) { return 1; }\nint fix_new(void) { return 2; }\nint fix_unused(void) { return 3; }\nint fix_weak(void) { return 4; }\n"
APP = ("int fix_old(void); int fix_new(void); extern int fix_weak(void) __attribute__((weak));\n"
       "int main(void) { return fix_old() + fix_new() + (fix_weak ? fix_weak() : 0); }\n")
VERSIONED = "LIBFIX_1.0 { global: fix_old; fix_new; fix_unused; fix_weak; local: *; };\n"


class DebianSymbolMinimums(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix="deb-symbols-")
        self.root = Path(self.temp.name)
        self.bundle, self.host, self.info, self.fake = (self.root / n for n in ("bundle", "host", "info", "fake"))
        for directory in (self.bundle, self.host, self.info, self.fake):
            directory.mkdir()
        (self.bundle / "bundle.json").write_text(json.dumps({"glibc": True}))
        (self.root / "fix.c").write_text(SOURCE)
        (self.root / "app.c").write_text(APP)
        (self.root / "fix.map").write_text(VERSIONED)
        self.library = self.host / "libfix.so.1"
        self.tool("ldconfig", f'"{shutil.which("ldconfig")}" -p | awk -v extra="libfix.so.1 (libc6,x86-64) => {self.library}" '
                  "'NR == 1 { $1 = $1 + 1; print; print \"\\t\" extra; next } { print }'")
        self.tool("dpkg", f'[ "$1 $2" = "-S {self.library}" ] && {{ echo "libfix1:amd64: {self.library}"; exit 0; }}\n'
                  f'exec "{shutil.which("dpkg")}" "$@"')

    def tearDown(self) -> None:
        self.temp.cleanup()

    def tool(self, name: str, script: str) -> None:
        (self.fake / name).write_text("#!/bin/sh\n" + script + "\n")
        (self.fake / name).chmod(0o755)

    def build(self, *, link_versioned: bool, host_versioned: bool) -> None:
        """The app links one build of libfix and the host carries the same or the other."""
        def library(versioned: bool, out: Path) -> None:
            script = [f"-Wl,--version-script,{self.root / 'fix.map'}"] if versioned else []
            subprocess.run(["cc", "-shared", "-fPIC", "-Wl,-soname,libfix.so.1", *script, str(self.root / "fix.c"), "-o", str(out)], check=True)
        library(link_versioned, self.library)
        subprocess.run(["cc", str(self.root / "app.c"), "-o", str(self.bundle / "app"), "-L", str(self.host), "-l:libfix.so.1"], check=True)
        library(host_versioned, self.library)

    def depends(self, table: str | None, header: str = "libfix.so.1 libfix1 #MINVER#\n") -> str:
        (self.info / "libfix1.symbols").unlink(missing_ok=True)
        if table is not None:
            (self.info / "libfix1.symbols").write_text(header + "* Build-Depends-Package: libfix-dev\n" + table)
        path = str(self.fake) + os.pathsep + os.environ["PATH"]
        with patch.object(module.deb_symbols, "INFO_DIR", self.info), patch.dict(os.environ, {"PATH": path}):
            module.deb_dynsym.exports.cache_clear()
            return module.dependencies(self.bundle)

    def test_unversioned_exports_take_each_used_symbols_minimum(self) -> None:
        self.build(link_versioned=False, host_versioned=False)
        table = " fix_new@Base 2.81.1\n fix_old@Base 2.12.0\n fix_unused@Base 9.0\n fix_weak@Base 8.0\n"
        self.assertIn("libfix1 (>= 2.81.1)", self.depends(table), "an unused or weak symbol never raises the bound")
        self.assertIn("libfix1 (>= 2.12.0)", self.depends(table.replace("2.81.1", "0")))
        with self.assertRaisesRegex(ValueError, "lists no symbol fix_new for libfix.so.1, by name or pattern"):
            self.depends(table.replace(" fix_new@Base 2.81.1\n", ""))
        self.assertIn("libfix1 (>= 3.0)", self.depends(table.replace(" fix_new@Base 2.81.1\n", ' (regex)"^fix_n.*@Base$" 3.0\n')))
        for pattern in (' (regex)"^other" 3.0\n', ' (c++)"fix_new@Base" 3.0\n', ' (symver)"Base" 3.0\n'):
            with self.subTest(pattern=pattern), self.assertRaisesRegex(ValueError, "lists no symbol fix_new"):
                self.depends(table.replace(" fix_new@Base 2.81.1\n", pattern))

    def test_an_unversioned_symbol_without_any_line_fails(self) -> None:
        self.build(link_versioned=False, host_versioned=False)
        with self.assertRaisesRegex(ValueError, "no line for libfix.so.1's unversioned symbol fix_new"):
            self.depends(" fix_new@Base 2.81.1\n", header="libother.so.1 libfix1 #MINVER#\n")
        with patch("sys.stderr"), self.assertRaisesRegex(ValueError, "lists no symbol fix_new"):
            self.depends(" fix_old@Base 2.12.0\n", header="libfix.so.1 libfix1 #MINVER# | libfix-alt\n")
        with self.assertRaisesRegex(ValueError, "libfix1, which installs no symbols file, has no line for libfix.so.1"):
            self.depends(None)

    def test_a_symbol_inside_a_node_raises_the_nodes_minimum(self) -> None:
        self.build(link_versioned=True, host_versioned=True)
        nodes = " LIBFIX_1.0@LIBFIX_1.0 1.0\n fix_old@LIBFIX_1.0 1.0\n"
        self.assertIn("libfix1 (>= 1.5)", self.depends(nodes + " fix_new@LIBFIX_1.0 1.5\n"))
        self.assertIn("libfix1 (>= 1.0)", self.depends(nodes), "a versioned symbol the file lacks keeps its node's minimum")

    def test_an_unversioned_reference_binds_to_the_default_version(self) -> None:
        self.build(link_versioned=False, host_versioned=True)
        self.assertNotIn("LIBFIX_1.0", subprocess.run(["readelf", "-VW", str(self.bundle / "app")], capture_output=True, text=True, check=True).stdout)
        nodes = " LIBFIX_1.0@LIBFIX_1.0 1.0\n fix_old@LIBFIX_1.0 1.0\n fix_new@LIBFIX_1.0 1.7\n"
        self.assertIn("libfix1 (>= 1.7)", self.depends(nodes))
        with self.assertRaisesRegex(ValueError, "lists no version node LIBFIX_1.0"):
            self.depends(" fix_new@Base 1.7\n")

    def test_a_bundled_exporter_sets_no_host_minimum(self) -> None:
        self.build(link_versioned=False, host_versioned=False)
        shutil.copy(self.library, self.bundle / "libfix.so.1")
        subprocess.run(["patchelf", "--set-rpath", "$ORIGIN", str(self.bundle / "app")], check=True)
        self.assertNotIn("libfix1", self.depends(" fix_new@Base 2.81.1\n fix_old@Base 2.12.0\n"))

    def test_real_host_glib(self) -> None:
        owner = "libglib2.0-0t64"
        real = module.deb_symbols.symbols_file(owner)
        built = subprocess.run(["cc", "-x", "c", "-", "-o", str(self.bundle / "app"), "-lglib-2.0"], check=False, capture_output=True, text=True,
                               input="int g_closefrom(int); char *g_strdup(const char *);\n"
                                     "int main(int c, char **v) { return g_closefrom(c + 2) + (g_strdup(v[0]) == 0); }\n")
        if real is None or built.returncode:
            self.skipTest(f"this host has no {owner} symbols file or no libglib-2.0 to link")
        found = re.search(r"^ g_closefrom@Base (\S+)", real.read_text(encoding="utf-8"), re.MULTILINE)
        assert found is not None
        module.deb_dynsym.exports.cache_clear()
        self.assertIn(f"{owner} (>= {found.group(1)})", module.dependencies(self.bundle))


if __name__ == "__main__":
    unittest.main()

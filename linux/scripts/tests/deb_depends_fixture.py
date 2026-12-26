"""Shared setup for the bundle-dependency suites: loads the scanner, builds a host app, pins the Debian runtime copies."""
import importlib.util
import json
import os
import platform
import shutil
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
# ld.so.conf lists /opt/gcc-16.2.0 first, so these tests pin the dpkg-owned Debian copies (the scanner fails closed otherwise).
DEBIAN_RUNTIME = ("libstdc++.so.6", "libgcc_s.so.1")
DEBIAN_LIBRARIES = f"/usr/lib/{platform.machine()}-linux-gnu"


def debian_runtime(cache: dict[str, str]) -> dict[str, str]:
    """The ldconfig cache with the Debian copies of DEBIAN_RUNTIME as their first match, where they exist."""
    pinned = dict(cache)
    for soname in DEBIAN_RUNTIME:
        path = f"{DEBIAN_LIBRARIES}/{soname}"
        if Path(path).is_file():
            pinned[soname] = path
    return pinned


class DebianFixture(unittest.TestCase):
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
            f"DEBIAN = {[f'=> {DEBIAN_LIBRARIES}/{name}' for name in DEBIAN_RUNTIME]!r}\n"
            "if sys.argv[1:] != ['-p']:\n"
            "    sys.exit(subprocess.call([REAL, *sys.argv[1:]]))\n"
            "lines = subprocess.run([REAL, '-p'], capture_output=True, text=True, check=True).stdout.splitlines()\n"
            "first = [line for line in lines[1:] if any(name in line for name in DEBIAN)]\n"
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


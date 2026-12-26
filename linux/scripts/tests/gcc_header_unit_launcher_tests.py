#!/usr/bin/env python3
"""Exercise the GCC header-unit launcher: flags, keys, mapper patching, options and a real build."""

import importlib.util
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
LAUNCHER = ROOT / "linux/scripts/gcc_header_unit_launcher.py"
SPEC = importlib.util.spec_from_file_location("gcc_header_unit_launcher", LAUNCHER)
if SPEC is None or SPEC.loader is None:
    raise ImportError(f"cannot load {LAUNCHER}")
LOADER = SPEC.loader
launcher = importlib.util.module_from_spec(SPEC)
LOADER.exec_module(launcher)

MAPPER = "-fmodule-mapper=/build/modules.map"
COMPILE_ARGS = [
    "-std=c++23",
    "-fmodules-ts",
    "-I/opt/vulkan/include",
    "-DNDEBUG",
    '-DRELATIVE_INCLUDE_PATH="/build/resources"',
    "-DKEEP=1",
    MAPPER,
    "-fdeps-format=p1689r5",
    "-fdeps-file=/build/a.ddi",
    "-o",
    "a.o",
    "-MD",
    "-MF",
    "a.d",
    "-MT",
    "a.o",
    "-MQ",
    "a.o",
    "-MMD",
    "-MP",
    "-M",
    "-x",
    "c++",
    "-c",
    "a.ixx",
]


class SplitCommandTest(unittest.TestCase):
    def test_first_gcc_driver_name_after_any_launcher_is_the_compiler(self) -> None:
        cases = (
            (["g++", "-c"], ([], "g++", ["-c"])),
            (["/usr/bin/g++-16", "-c"], ([], "/usr/bin/g++-16", ["-c"])),
            (["sccache", "/usr/bin/c++-14", "-c"], (["sccache"], "/usr/bin/c++-14", ["-c"])),
        )
        for command, expected in cases:
            with self.subTest(command=command):
                self.assertEqual(launcher.split_command(command), expected)

    def test_commands_without_a_gcc_driver_have_no_compiler(self) -> None:
        for command in (["clang++", "-c"], ["gcc-ar", "rcs"], ["x86_64-linux-gnu-g++", "-c"]):
            with self.subTest(command=command):
                self.assertIsNone(launcher.split_command(command))


class ModuleDetectionTest(unittest.TestCase):
    def test_only_a_compile_with_module_flags_and_c_is_a_module_compile(self) -> None:
        deps = ["-fdeps-format=p1689r5"]
        self.assertTrue(launcher.is_module_compile(["-fmodules-ts", MAPPER, *deps, "-c", "a.ixx"]))
        self.assertFalse(launcher.is_module_compile(["-fmodules-ts", MAPPER, *deps, "-E", "a.ixx"]))
        self.assertFalse(launcher.is_module_compile(["-fmodules-ts", "-c", "a.ixx"]))
        self.assertFalse(launcher.is_module_compile([MAPPER, "-c", "a.cpp"]))


class FlagFilterTest(unittest.TestCase):
    def test_each_class_is_dropped_or_kept(self) -> None:
        self.assertEqual(
            launcher.header_unit_flags(COMPILE_ARGS, ["RELATIVE_"]),
            ["-std=c++23", "-fmodules-ts", "-I/opt/vulkan/include", "-DNDEBUG", "-DKEEP=1"],
        )

    def test_define_prefix_is_compared_with_the_macro_name(self) -> None:
        args = ['-DRELATIVE_X="/a"', "-DRELATIVE_Y", "-DNOT_RELATIVE=1"]
        self.assertEqual(launcher.header_unit_flags(args, ["RELATIVE_"]), ["-DNOT_RELATIVE=1"])

    def test_flag_prefix_drops_every_flag_it_starts(self) -> None:
        args = [
            "-std=c++23",
            "-flto=auto",
            "-flto",
            "-fno-lto",
            "-flto-partition=none",
            "-fmodules-ts",
            "-c",
            "a.cc",
        ]
        flags = launcher.header_unit_flags(args, drop_flag_prefixes=("-flto", "-fno-lto"))
        self.assertEqual(flags, ["-std=c++23", "-fmodules-ts"])

    def test_include_prefix_drops_separate_and_joined_directories(self) -> None:
        gtest = "/build/hu-cmake/_deps/googletest-src"
        args = [
            f"-I{gtest}/googletest/include",
            "-isystem",
            f"{gtest}/googlemock/include",
            "-iquote",
            "/src/own",
            "-isystem",
            "/opt/vulkan/include",
            "-I",
            "/src/own",
        ]
        flags = launcher.header_unit_flags(args, drop_include_prefixes=(gtest,))
        self.assertEqual(flags, ["-iquote", "/src/own", "-isystem", "/opt/vulkan/include", "-I", "/src/own"])


class KeyTest(unittest.TestCase):
    def test_googletest_includes_and_pie_do_not_split_the_key(self) -> None:
        gtest = "/build/hu-cmake/_deps/googletest-src"
        library = ["-std=c++23", "-fmodules-ts", "-fPIC", "-DNDEBUG"]
        test = ["-std=c++23", "-fmodules-ts", "-fPIE", f"-isystem{gtest}/include", "-DNDEBUG"]
        options = {"drop_include_prefixes": (gtest,), "canonical_flags": {"-fPIE": "-fPIC"}}
        self.assertNotEqual(launcher.flags_key(library), launcher.flags_key(test))
        self.assertEqual(
            launcher.flags_key(launcher.header_unit_flags(library, **options)),
            launcher.flags_key(launcher.header_unit_flags(test, **options)),
        )

    def test_per_target_path_macros_do_not_split_the_key(self) -> None:
        plain = ["-std=c++23", "-fmodules-ts", "-DNDEBUG"]
        target = [*plain, '-DRELATIVE_INCLUDE_PATH="/target"']
        self.assertNotEqual(launcher.flags_key(target), launcher.flags_key(plain))
        dropped = launcher.header_unit_flags(target, ["RELATIVE_"])
        self.assertEqual(launcher.flags_key(dropped), launcher.flags_key(plain))

    def test_lto_and_plain_compiles_share_one_key(self) -> None:
        core = ["-std=c++23", "-fmodules-ts", "-fno-lto", "-DNDEBUG"]
        app = ["-std=c++23", "-fmodules-ts", "-flto", "-DNDEBUG"]
        plain = ["-std=c++23", "-fmodules-ts", "-DNDEBUG"]
        drops = ("-flto", "-fno-lto")
        dropped = {
            launcher.flags_key(launcher.header_unit_flags(args, drop_flag_prefixes=drops))
            for args in (core, app, plain)
        }
        self.assertEqual(len(dropped), 1)
        undropped = {launcher.flags_key(args) for args in (core, app, plain)}
        self.assertEqual(len(undropped), 3)

    def test_key_is_sixteen_hex_digits_and_separates_flags(self) -> None:
        self.assertRegex(launcher.flags_key(["-std=c++23"]), r"^[0-9a-f]{16}$")
        self.assertNotEqual(launcher.flags_key(["-a", "-b"]), launcher.flags_key(["-a -b"]))


class HeaderUnitCommandTest(unittest.TestCase):
    def test_prefix_stays_before_the_compiler_and_w_precedes_the_source(self) -> None:
        command = launcher.header_unit_command(
            ["sccache"],
            "g++",
            ["-std=c++23"],
            "/root/k/hu0.modmap",
            "/root/k/hu0.o",
            "c++-system-header",
            "vulkan/vulkan.hpp",
        )
        self.assertEqual(
            command,
            [
                "sccache",
                "g++",
                "-std=c++23",
                "-fmodules-ts",
                "-fmodule-mapper=/root/k/hu0.modmap",
                "-w",
                "-c",
                "-o",
                "/root/k/hu0.o",
                "-x",
                "c++-system-header",
                "vulkan/vulkan.hpp",
            ],
        )


class MapperPatchTest(unittest.TestCase):
    def test_units_follow_the_original_lines(self) -> None:
        units = {"/s/vulkan.h": "/g/vulkan.h.gcm"}
        text = launcher.patched_mapper_text("mod.a /b/mod.gcm\n", units)
        self.assertEqual(text, "mod.a /b/mod.gcm\n/s/vulkan.h /g/vulkan.h.gcm\n")

    def test_a_missing_final_newline_does_not_join_the_first_unit(self) -> None:
        text = launcher.patched_mapper_text("mod.a /b/mod.gcm", {"/s/h.hpp": "/g/h.gcm"})
        self.assertEqual(text, "mod.a /b/mod.gcm\n/s/h.hpp /g/h.gcm\n")


class HeaderMapTest(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = Path(temp.name)
        self.header = self.dir / "vulkan.hpp"
        self.header.write_text("inline int answer() { return 42; }\n", encoding="utf-8")

    def entry(self, **changes: object) -> dict:
        entry = {"name": str(self.header), "path": str(self.header), "kind": "c++-user-header"}
        entry.update(changes)
        return entry

    def load(self, entries: list) -> list:
        path = self.dir / "map.json"
        path.write_text(json.dumps(entries), encoding="utf-8")
        return launcher.load_header_map(str(path))

    def test_valid_map_keeps_its_order(self) -> None:
        self.assertEqual(
            self.load([self.entry()]),
            [(str(self.header), str(self.header), "c++-user-header")],
        )

    def test_bad_kind_is_refused(self) -> None:
        with self.assertRaisesRegex(launcher.LauncherError, "must be one of"):
            self.load([self.entry(kind="c++-module")])

    def test_missing_path_is_refused_before_any_build(self) -> None:
        with self.assertRaisesRegex(launcher.LauncherError, "does not exist"):
            self.load([self.entry(path=str(self.dir / "missing.hpp"))])

    def test_relative_path_is_refused(self) -> None:
        with self.assertRaisesRegex(launcher.LauncherError, "must be absolute"):
            self.load([self.entry(path="vulkan.hpp")])

    def test_extra_or_missing_keys_are_refused(self) -> None:
        with self.assertRaisesRegex(launcher.LauncherError, "exactly name, path and kind"):
            self.load([{**self.entry(), "note": "x"}])
        with self.assertRaisesRegex(launcher.LauncherError, "exactly name, path and kind"):
            self.load([{"name": "vulkan.hpp", "path": str(self.header)}])

    def test_empty_map_is_refused(self) -> None:
        with self.assertRaisesRegex(launcher.LauncherError, "non-empty"):
            self.load([])


class OptionValidationTest(unittest.TestCase):
    def test_bad_drop_options_fail_before_any_compile(self) -> None:
        options = (
            "--drop-flag-prefix=flto",
            "--drop-flag-prefix=",
            "--drop-define-prefix=-DX",
            "--drop-include-prefix=relative",
            "--canonical-flag=fPIE=-fPIC",
            "--canonical-flag=-fPIE",
        )
        for option in options:
            with self.subTest(option=option):
                with self.assertRaises(SystemExit) as caught:
                    launcher.main(
                        ["--root", "/unused", "--map", "/unused.json", option, "--", "g++", "-c"]
                    )
                self.assertEqual(caught.exception.code, 2)


class PassThroughTest(unittest.TestCase):
    def run_launcher(self, *command: str) -> int:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        return launcher.main(["--root", temp.name, "--map", "/unused.json", "--", *command])

    def test_commands_without_a_gcc_driver_keep_their_exit_status(self) -> None:
        self.assertEqual(self.run_launcher(sys.executable, "-c", "import sys; sys.exit(3)"), 3)

    def test_flag_values_that_start_with_a_dash_parse_after_an_equals_sign(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        code = launcher.main(
            [
                "--root",
                temp.name,
                "--map",
                "/unused.json",
                "--drop-flag-prefix=-flto",
                "--canonical-flag=-fPIE=-fPIC",
                "--",
                sys.executable,
                "-c",
                "import sys; sys.exit(3)",
            ]
        )
        self.assertEqual(code, 3)

    def test_a_signal_death_counts_as_one(self) -> None:
        code = "import os, signal; os.kill(os.getpid(), signal.SIGKILL)"
        self.assertEqual(self.run_launcher(sys.executable, "-c", code), 1)


class RssLogTest(unittest.TestCase):
    def test_each_module_compile_adds_peak_megabytes_exit_and_source(self) -> None:
        with tempfile.TemporaryDirectory() as root:
            launcher.log_peak(root, ["-c", "/src/a.ixx", "-o", "a.o"], 2307 * 1024, 0)
            text = (Path(root) / "rss.log").read_text(encoding="utf-8")
        self.assertEqual(text, "2307 MB rc=0 a.ixx\n")


class HeaderUnitBuildTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        compiler = shutil.which("g++")
        if compiler is None:
            raise unittest.SkipTest("g++ is not on PATH")
        with tempfile.TemporaryDirectory() as probe_dir:
            probe = Path(probe_dir) / "probe.cc"
            probe.write_text("int main() { return 0; }\n", encoding="utf-8")
            result = subprocess.run(
                [compiler, "-std=c++23", "-fmodules-ts", "-c", str(probe), "-o", f"{probe}.o"],
                capture_output=True,
                text=True,
                timeout=300,
                check=False,
            )
        if result.returncode != 0:
            raise unittest.SkipTest("g++ does not accept -fmodules-ts")

    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.work = Path(temp.name)
        self.header = self.work / "h.hpp"
        self.header.write_text("inline int answer() { return 42; }\n", encoding="utf-8")
        self.module = self.work / "mod.cc"
        self.module.write_text(
            'module;\n#include "h.hpp"\n'
            "export module mod;\n"
            "export int value() { return answer(); }\n",
            encoding="utf-8",
        )
        self.main = self.work / "main.cc"
        self.main.write_text(
            "import mod;\nint main() { return value() == 42 ? 0 : 1; }\n", encoding="utf-8"
        )
        self.gcm = self.work / "mod.gcm"
        self.mapper = self.work / "modules.map"
        self.mapper.write_text(f"mod {self.gcm}\n", encoding="utf-8")
        self.map_file = self.work / "headers.json"
        entry = {"name": str(self.header), "path": str(self.header), "kind": "c++-user-header"}
        self.map_file.write_text(json.dumps([entry]), encoding="utf-8")
        self.cache = self.work / "cache"

    def launch(self, *compile_args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                sys.executable,
                "-I",
                str(LAUNCHER),
                "--root",
                str(self.cache),
                "--map",
                str(self.map_file),
                "--",
                "g++",
                *compile_args,
            ],
            cwd=self.work,
            capture_output=True,
            text=True,
            timeout=900,
            check=False,
        )

    def test_module_and_main_compile_import_one_prebuilt_header_unit(self) -> None:
        common = ["-std=c++23", "-fmodules-ts", f"-fmodule-mapper={self.mapper}"]
        module = self.launch(*common, "-c", str(self.module), "-o", str(self.work / "mod.o"))
        self.assertEqual(module.returncode, 0, module.stderr)
        main = self.launch(*common, "-c", str(self.main), "-o", str(self.work / "main.o"))
        self.assertEqual(main.returncode, 0, main.stderr)
        rss = (self.cache / "rss.log").read_text(encoding="utf-8").splitlines()
        self.assertEqual(len(rss), 2)
        self.assertTrue(all(" rc=0 " in line for line in rss), rss)
        [listing] = self.cache.glob("*/built.txt")
        text = listing.read_text(encoding="utf-8")
        units = dict(line.split(" ", 1) for line in text.splitlines())
        self.assertEqual(list(units), [str(self.header)])
        self.assertTrue(Path(units[str(self.header)]).is_file())

    def test_a_changed_header_is_built_again_and_an_unchanged_one_is_not(self) -> None:
        compile_args = ["-std=c++23", "-fmodules-ts", f"-fmodule-mapper={self.mapper}", "-c", str(self.module)]
        compile_args += ["-o", str(self.work / "mod.o")]
        first = self.launch(*compile_args)
        self.assertEqual(first.returncode, 0, first.stderr)
        [unit] = self.cache.rglob("h.hpp.gcm")
        built = unit.stat().st_mtime_ns
        same = self.launch(*compile_args)
        self.assertEqual((same.returncode, unit.stat().st_mtime_ns), (0, built), same.stderr)
        self.header.write_text("inline int answer() { return 42; }\ninline int added() { return 1; }\n", encoding="utf-8")
        text = self.module.read_text(encoding="utf-8")
        self.module.write_text(text.replace("answer()", "answer() * added()"), encoding="utf-8")
        changed = self.launch(*compile_args)
        self.assertEqual(changed.returncode, 0, changed.stderr)


class CMakeCallOrderTest(unittest.TestCase):
    """The CMake function must refuse to run before a language is enabled, and run after one."""

    def setUp(self) -> None:
        if shutil.which("cmake") is None:
            self.skipTest("cmake is not on PATH")
        self.tmp = Path(tempfile.mkdtemp(prefix="gcc-header-units-cmake-"))
        (self.tmp / "map.json").write_text("[]\n", encoding="utf-8")

    def tearDown(self) -> None:
        shutil.rmtree(self.tmp, ignore_errors=True)

    def configure(self, enable: str) -> subprocess.CompletedProcess[str]:
        module = ROOT / "cmake/GccHeaderUnits.cmake"
        (self.tmp / "CMakeLists.txt").write_text(
            "cmake_minimum_required(VERSION 3.20)\n"
            "project(probe LANGUAGES NONE)\n"
            f"{enable}"
            f'include("{module}")\n'
            'kataglyphis_enable_gcc_header_units(HEADER_MAP "map.json")\n',
            encoding="utf-8",
        )
        return subprocess.run(
            ["cmake", "-S", str(self.tmp), "-B", str(self.tmp / "build")],
            capture_output=True,
            text=True,
            timeout=300,
            check=False,
        )

    def test_call_before_enable_language_fails_loudly(self) -> None:
        result = self.configure("")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("call it after enable_language(CXX)", result.stdout + result.stderr)

    @unittest.skipUnless(shutil.which("c++") or shutil.which("g++"), "no C++ compiler on PATH")
    def test_call_after_enable_language_configures(self) -> None:
        result = self.configure("enable_language(CXX)\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()

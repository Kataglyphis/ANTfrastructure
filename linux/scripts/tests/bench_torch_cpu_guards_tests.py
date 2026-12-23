"""Guard refusals, the best-of-seven timing and the run flow, on stand-in runners; numpy and torch are not needed."""

import contextlib
import importlib.util
import io
import json
import re
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[3]
_SPEC = importlib.util.spec_from_file_location("bench_torch_cpu", ROOT / "linux/scripts/local-proof/bench-torch-cpu.py")
assert _SPEC and _SPEC.loader
bench: Any = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(bench)
ALL_CORES = frozenset(range(16))


def _noop() -> None:
    return None


def _digest_stub(_out: Any) -> dict[str, Any]:
    return {"out_sha256": "0" * 64, "out_sum": 1.0, "out_mean_abs": 1.0}


class FakeEnv:
    """Stand-in runners that record each effect, so a test can show nothing ran before a refusal."""

    def __init__(self, *, load: tuple[float, float, float] = (0.1, 0.2, 0.3), allowed: frozenset[int] = ALL_CORES,
                 applied: set[int] | None = None, numpy_threads: int = 8, torch_threads: int = 8,
                 torch: str = "2.15.0+cpu", load_error: Exception | None = None) -> None:
        self.load_values = load
        self.allowed = allowed
        self.applied = applied
        self.numpy_count = numpy_threads
        self.torch_count = torch_threads
        self.torch_ver = torch
        self.load_error = load_error
        self.effects: list[str] = []

    def loadavg(self) -> tuple[float, float, float]:
        return self.load_values

    def allowed_cpus(self) -> frozenset[int]:
        return self.allowed

    def pin(self, cores: frozenset[int]) -> set[int]:
        self.effects.append("pin")
        return set(cores) if self.applied is None else set(self.applied)

    def configure_threads(self, count: int) -> None:
        self.effects.append(f"threads={count}")

    def load(self) -> None:
        self.effects.append("load")
        if self.load_error is not None:
            raise self.load_error

    def set_torch_threads(self, count: int) -> None:
        self.effects.append(f"set_torch={count}")

    def torch_threads(self) -> int:
        return self.torch_count

    def numpy_threads(self) -> int:
        return self.numpy_count

    def torch_version(self) -> str:
        return self.torch_ver

    def torch_info(self) -> dict[str, Any]:
        return {"version": self.torch_ver, "mkl_available": True, "library_lines": []}

    def numpy_info(self) -> dict[str, Any]:
        return {"version": "2.5.5", "blas": {"name": "fake"}}

    def matmul(self, backend: str, dtype: str, size: int) -> Any:
        self.effects.append(f"matmul {backend} {dtype} {size}")
        return _noop

    def conv(self, batch: int, kernel: int) -> tuple[Any, Any]:
        self.effects.append(f"conv {batch} {kernel}")
        return (lambda: "out"), _digest_stub


class IdleGuardTests(unittest.TestCase):
    def test_accepts_a_quiet_host(self) -> None:
        self.assertTrue(bench.check_idle(0.2, 0.5, False).startswith("idle"))

    def test_accepts_exactly_the_limit(self) -> None:
        self.assertTrue(bench.check_idle(0.5, 0.5, False).startswith("idle"))

    def test_refuses_just_above_the_limit(self) -> None:
        with self.assertRaisesRegex(bench.Refusal, r"refused.*0\.51"):
            bench.check_idle(0.51, 0.5, False)

    def test_override_is_printed_as_an_override(self) -> None:
        self.assertTrue(bench.check_idle(1.3, 0.5, True).startswith("OVERRIDE"))

    def test_default_limit_stays_at_most_one_core(self) -> None:
        self.assertLessEqual(bench.IDLE_LOAD_LIMIT, 1.0)


class CoreListTests(unittest.TestCase):
    def test_ranges_and_singles_are_expanded(self) -> None:
        self.assertEqual(bench.parse_cores("0-3", ALL_CORES), frozenset({0, 1, 2, 3}))
        self.assertEqual(bench.parse_cores("0,2,4-5", ALL_CORES), frozenset({0, 2, 4, 5}))

    def test_missing_list_is_refused_with_the_flag_named(self) -> None:
        for text in (None, ""):
            with self.assertRaisesRegex(bench.Refusal, "--cores"):
                bench.parse_cores(text, ALL_CORES)

    def test_malformed_entries_are_refused(self) -> None:
        for text in ("a-b", "3-1", "0,,1", "0-", "-2", " "):
            with self.assertRaises(bench.Refusal, msg=text):
                bench.parse_cores(text, ALL_CORES)

    def test_cores_outside_the_affinity_are_refused(self) -> None:
        with self.assertRaisesRegex(bench.Refusal, "not available"):
            bench.parse_cores("14-17", ALL_CORES)

    def test_applied_affinity_must_match(self) -> None:
        bench.check_pinned({0, 1}, frozenset({0, 1}))
        with self.assertRaisesRegex(bench.Refusal, "affinity"):
            bench.check_pinned({0}, frozenset({0, 1}))


class ThreadGuardTests(unittest.TestCase):
    def test_one_thread_per_core_is_accepted(self) -> None:
        bench.check_threads(8, 8, 8)

    def test_numpy_mismatch_is_refused(self) -> None:
        with self.assertRaisesRegex(bench.Refusal, "numpy runs 16"):
            bench.check_threads(16, 8, 8)

    def test_torch_mismatch_is_refused(self) -> None:
        with self.assertRaisesRegex(bench.Refusal, "torch runs 4"):
            bench.check_threads(8, 4, 8)

    def test_unreadable_count_is_refused(self) -> None:
        with self.assertRaisesRegex(bench.Refusal, "unreadable"):
            bench.check_threads(None, 8, 8)


class PinAndLabelTests(unittest.TestCase):
    def test_local_build_tag_does_not_count(self) -> None:
        bench.check_torch_version("2.15.0+cpu", "2.15.0")

    def test_another_torch_version_is_refused(self) -> None:
        with self.assertRaisesRegex(bench.Refusal, "2.14.1"):
            bench.check_torch_version("2.14.1+cpu", "2.15.0")

    def test_pin_loses_its_v_and_its_quotes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "versions.env"
            path.write_text('OTHER=1\nPYTORCH_VERSION="v2.15.0"\n', encoding="utf-8")
            self.assertEqual(bench.read_pin(path), "2.15.0")

    def test_missing_pin_and_missing_file_are_refused(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "versions.env"
            path.write_text("OTHER=1\n", encoding="utf-8")
            with self.assertRaisesRegex(bench.Refusal, "not pinned"):
                bench.read_pin(path)
            with self.assertRaisesRegex(bench.Refusal, "cannot read"):
                bench.read_pin(Path(tmp) / "absent.env")

    def test_repository_pin_is_a_dotted_version(self) -> None:
        pin = bench.read_pin(ROOT / "linux/scripts/01-core/versions.env")
        self.assertRegex(pin, r"^\d+\.\d+\.\d+$")

    def test_label_must_be_a_plain_name(self) -> None:
        self.assertEqual(bench.check_label("pypi-2.15.0"), "pypi-2.15.0")
        for label in ("", "a/b", "../x", " x"):
            with self.assertRaises(bench.Refusal, msg=label):
                bench.check_label(label)


class TimingTests(unittest.TestCase):
    def test_seven_timed_runs_after_one_untimed_warm_up(self) -> None:
        calls: list[int] = []

        def op() -> int:
            calls.append(len(calls))
            return len(calls)

        durations = [5.0, 3.0, 9.0, 4.0, 8.0, 7.0, 6.0]
        ticks: list[float] = []
        for index, duration in enumerate(durations):
            ticks += [10.0 * index, 10.0 * index + duration]
        clock = iter(ticks)
        best, samples, first = bench.best_of(op, clock=lambda: next(clock))
        self.assertEqual(len(calls), 8)
        self.assertEqual(first, 1)
        self.assertEqual(samples, durations)
        self.assertEqual(best, 3.0)
        self.assertEqual(list(clock), [])

    def test_the_repeat_count_is_seven(self) -> None:
        self.assertEqual(bench.REPEATS, 7)


class FlopsTests(unittest.TestCase):
    def test_matmul_counts_two_operations_per_multiply_add(self) -> None:
        self.assertEqual(bench.matmul_flops(4096), 2 * 4096**3)

    def test_conv_cost_for_batch_8_kernel_3(self) -> None:
        self.assertEqual(bench.conv_flops(8, 3), 7398752256.0)

    def test_gflops_scales_seconds_to_billions(self) -> None:
        self.assertAlmostEqual(bench.gflops(2e9, 1.0), 2.0)


class HostFactsTests(unittest.TestCase):
    def test_first_model_name_is_read(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "cpuinfo"
            path.write_text("processor\t: 0\nmodel name\t: Example CPU 9000\nmodel name\t: other\n", encoding="utf-8")
            self.assertEqual(bench.cpu_model(path), "Example CPU 9000")
            self.assertEqual(bench.cpu_model(Path(tmp) / "absent"), "unknown")

    def test_importing_the_script_needs_no_numpy_or_torch(self) -> None:
        self.assertNotIn("numpy", sys.modules)
        self.assertNotIn("torch", sys.modules)

    def test_header_names_the_fixed_shapes(self) -> None:
        self.assertIn(f"{bench.CONV_CHANNELS} channels", bench.__doc__ or "")
        self.assertIn(f"{bench.CONV_SIZE}x{bench.CONV_SIZE}", bench.__doc__ or "")
        self.assertIn(f"{bench.MATMUL_SIZE}^2", bench.__doc__ or "")


class RunFlowTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self._tmp.name)
        self.versions = self.dir / "versions.env"
        self.versions.write_text("PYTORCH_VERSION=v2.15.0\n", encoding="utf-8")

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def argv(self, *extra: str) -> list[str]:
        out = str(self.dir / "out")
        return ["--label", "pypi-2.15.0", "--versions", str(self.versions), "--out-dir", out, *extra]

    @staticmethod
    def _clock() -> Any:
        # A deterministic clock: an instant fake op must not measure 0 s on a fast host.
        ticks = 0.0

        def tick() -> float:
            nonlocal ticks
            ticks += 0.001
            return ticks

        return tick

    def run_with(self, env: FakeEnv, *extra: str, say: Any = None) -> dict[str, Any]:
        args = bench.parse_args(self.argv(*extra))
        return bench.run(args, env, say=say or (lambda _note: None), clock=self._clock())

    def assert_nothing_timed(self, env: FakeEnv) -> None:
        self.assertFalse([e for e in env.effects if e.startswith(("matmul", "conv"))], env.effects)

    def test_missing_core_list_refuses_before_any_effect(self) -> None:
        env = FakeEnv()
        with self.assertRaisesRegex(bench.Refusal, "--cores"):
            self.run_with(env)
        self.assertEqual(env.effects, [])

    def test_invalid_label_refuses_before_any_effect(self) -> None:
        env = FakeEnv()
        args = bench.parse_args(["--label", "a/b", "--cores", "0-7", "--versions", str(self.versions)])
        with self.assertRaises(bench.Refusal):
            bench.run(args, env)
        self.assertEqual(env.effects, [])

    def test_busy_host_refuses_before_pinning(self) -> None:
        env = FakeEnv(load=(1.3, 1.0, 0.8))
        with self.assertRaisesRegex(bench.Refusal, "refused"):
            self.run_with(env, "--cores", "0-7")
        self.assertEqual(env.effects, [])

    def test_override_runs_and_prints_that_it_overrides(self) -> None:
        notes: list[str] = []
        record = self.run_with(FakeEnv(load=(1.3, 1.0, 0.8)), "--cores", "0-7", "--allow-busy-host", say=notes.append)
        self.assertTrue(notes[0].startswith("OVERRIDE"))
        self.assertTrue(record["load"]["overridden"])

    def test_override_flag_on_a_quiet_host_is_not_recorded_as_an_override(self) -> None:
        record = self.run_with(FakeEnv(), "--cores", "0-7", "--allow-busy-host")
        self.assertFalse(record["load"]["overridden"])

    def test_unpinned_affinity_refuses_before_timing(self) -> None:
        env = FakeEnv(applied={0, 1, 2})
        with self.assertRaisesRegex(bench.Refusal, "affinity"):
            self.run_with(env, "--cores", "0-7")
        self.assert_nothing_timed(env)

    def test_thread_mismatch_refuses_before_timing(self) -> None:
        env = FakeEnv(numpy_threads=16)
        with self.assertRaisesRegex(bench.Refusal, "numpy runs 16"):
            self.run_with(env, "--cores", "0-7")
        self.assert_nothing_timed(env)

    def test_other_torch_version_refuses_before_timing(self) -> None:
        env = FakeEnv(torch="2.14.1+cpu")
        with self.assertRaisesRegex(bench.Refusal, "2.14.1"):
            self.run_with(env, "--cores", "0-7")
        self.assert_nothing_timed(env)

    def test_guards_apply_in_order_before_the_measurement(self) -> None:
        env = FakeEnv()
        self.run_with(env, "--cores", "0-7")
        self.assertEqual(env.effects[:4], ["pin", "threads=8", "load", "set_torch=8"])

    def test_record_holds_every_case_with_seven_samples(self) -> None:
        record = self.run_with(FakeEnv(), "--cores", "0-7")
        self.assertEqual([(r["backend"], r["dtype"]) for r in record["matmul"]],
                         [("numpy", "float32"), ("torch", "float32"), ("numpy", "float64"), ("torch", "float64")])
        self.assertEqual([(r["batch"], r["kernel"]) for r in record["conv2d"]], [(1, 3), (1, 1), (8, 3), (8, 1)])
        for row in record["matmul"] + record["conv2d"]:
            self.assertEqual(len(row["samples_s"]), 7)
            self.assertEqual(row["best_s"], min(row["samples_s"]))
        self.assertEqual(record["threads"], {"numpy": 8, "torch": 8})
        self.assertEqual(record["load"]["before"], [0.1, 0.2, 0.3])
        self.assertIn("after", record["load"])
        self.assertEqual(len(bench.summarize(record)), 8)

    def test_main_writes_one_new_record_and_exits_zero(self) -> None:
        with contextlib.redirect_stdout(io.StringIO()):
            code = bench.main(self.argv("--cores", "0-7"), env=FakeEnv(), clock=self._clock())
        self.assertEqual(code, 0)
        files = list((self.dir / "out").glob("pypi-2.15.0-*.json"))
        self.assertEqual(len(files), 1)
        self.assertEqual(json.loads(files[0].read_text(encoding="utf-8"))["label"], "pypi-2.15.0")

    def test_main_exits_two_and_says_why_on_refusal(self) -> None:
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            code = bench.main(self.argv(), env=FakeEnv())
        self.assertEqual(code, 2)
        self.assertIn("--cores", err.getvalue())

    def test_missing_numpy_or_torch_exits_two(self) -> None:
        err = io.StringIO()
        with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
            code = bench.main(self.argv("--cores", "0-7"), env=FakeEnv(load_error=ImportError("no torch")))
        self.assertEqual(code, 2)
        self.assertIn("must import", err.getvalue())

    def test_a_record_is_never_overwritten(self) -> None:
        record = self.run_with(FakeEnv(), "--cores", "0-7")
        out = self.dir / "out"
        path = bench.write_record(record, out)
        self.assertTrue(re.fullmatch(r"pypi-2\.15\.0-\d{8}T\d{6}Z\.json", path.name), path.name)
        with self.assertRaises(FileExistsError):
            bench.write_record(record, out)


if __name__ == "__main__":
    unittest.main(verbosity=2)

"""Recorded and synthetic facts cover parsing and the verdict; no Intel device, driver or EP ran here."""

import contextlib
import importlib.util
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[3]
FIXTURES = ROOT / "linux/scripts/tests/fixtures/intel-probe"
_SPEC = importlib.util.spec_from_file_location("intel_accel_probe", ROOT / "linux/scripts/intel_accel_probe.py")
assert _SPEC and _SPEC.loader
probe = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(probe)


def facts(name: str) -> dict[str, Any]:
    return json.loads((FIXTURES / name).read_text())


def cli(*argv: str) -> tuple[int, str]:
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        code = probe.main(list(argv), gather=lambda _python, _plugin: facts("intel-synthetic.json"))
    return code, out.getvalue()


class Parsing(unittest.TestCase):
    def test_vulkan_summary_lists_each_gpu_block(self) -> None:
        devices = probe.parse_vulkan_summary((FIXTURES / "vulkaninfo-summary.txt").read_text())
        self.assertEqual([d["vendor"] for d in devices], ["0x8086", "0x10005"])
        self.assertEqual(devices[0]["driver"], "Intel open-source Mesa driver")

    def test_vainfo_counts_encode_profiles_not_entrypoints(self) -> None:
        info = probe.parse_vainfo((FIXTURES / "vainfo-iHD.txt").read_text())
        self.assertEqual(info["encode_profiles"], 3)
        self.assertTrue(info["driver"].startswith("Intel iHD driver"))

    def test_gst_element_count(self) -> None:
        text = (FIXTURES / "gst-inspect-va.txt").read_text()
        self.assertEqual(probe.parse_gst_elements(0, text), 3)
        self.assertEqual(probe.parse_gst_elements(1, "No such element or plugin 'qsv'"), 0)
        self.assertIsNone(probe.parse_gst_elements(127, "gst-inspect-1.0 not found"))

    def test_missing_tool_is_a_fact_not_a_crash(self) -> None:
        self.assertEqual(probe.run(["intel-probe-no-such-tool"])[0], 127)
        self.assertEqual(probe.run(["sleep", "5"], timeout=1)[0], 124)

    def test_encode_targets_the_named_node(self) -> None:
        argv = probe.encode_argv("/dev/dri/renderD129")
        self.assertIn("vaapi=va:/dev/dri/renderD129", argv)
        self.assertIn("h264_vaapi", argv)


class Model(unittest.TestCase):
    def test_hand_encoded_model_is_stable_and_names_its_parts(self) -> None:
        model = probe.tiny_model()
        self.assertEqual(model, probe.tiny_model())
        self.assertEqual(model[:2], b"\x08\x08")
        for part in (b"Add", b"probe", b"X", b"Y"):
            self.assertIn(part, model)

    def test_varint_crosses_the_byte_boundary(self) -> None:
        self.assertEqual(probe._varint(300), b"\xac\x02")

    def test_the_model_runs_where_onnxruntime_is_installed(self) -> None:
        try:
            np = importlib.import_module("numpy")
            ort = importlib.import_module("onnxruntime")
        except ImportError:
            self.skipTest("onnxruntime is not installed on this interpreter")
        sess = ort.InferenceSession(probe.tiny_model(), providers=["CPUExecutionProvider"])
        self.assertEqual(sess.run(None, {"X": np.ones((1, 4), dtype=np.float32)})[0].tolist(), [[2.0] * 4])


class Verdict(unittest.TestCase):
    def test_amd_host_reports_and_fails_the_intel_expectation(self) -> None:
        amd = facts("amd-host-20261110.json")
        self.assertEqual(probe.verdict(amd, None), (0, ["VERDICT\tREPORT"]))
        code, lines = probe.verdict(amd, "intel")
        self.assertEqual(code, 1)
        self.assertEqual(len([ln for ln in lines if ln.startswith("PROBLEM")]), 3)

    def test_real_image_without_an_intel_gpu_fails_it(self) -> None:
        self.assertEqual(probe.verdict(facts("latest-abb3030d-rtx2080.json"), "intel")[0], 1)

    def test_intel_baseline_passes(self) -> None:
        self.assertEqual(probe.verdict(facts("intel-synthetic.json"), "intel"), (0, ["VERDICT\tPASS\tintel"]))

    def test_each_missing_piece_fails_on_its_own(self) -> None:
        cases = {"vaapi": lambda f: f["vaapi"][0].update(encode="FAIL"), "qsv": lambda f: f["gst"].update(qsv=0),
                 "vulkan": lambda f: f.update(vulkan=None), "vendor": lambda f: f["vaapi"][0].update(vendor="0x1002")}
        for name, break_it in cases.items():
            with self.subTest(name):
                broken = facts("intel-synthetic.json")
                break_it(broken)
                self.assertEqual(probe.verdict(broken, "intel")[0], 1)

    def test_cpu_standing_in_is_a_fallback(self) -> None:
        lines = probe.fact_lines(facts("amd-host-20261110.json"))
        self.assertIn("ORT_EP\tWebGpuExecutionProvider\tFALLBACK\tused=CPUExecutionProvider", lines)
        self.assertIn("ORT_EP\tCPUExecutionProvider\tPASS\tused=CPUExecutionProvider", lines)
        self.assertEqual(probe.ep_verdict({"ep": "X", "error": "boom"}), "ERROR")

    def test_npu_device_and_ep_are_reported(self) -> None:
        lines = probe.fact_lines(facts("intel-synthetic.json"))
        self.assertIn("ORT_DEVICE\tOpenVINOExecutionProvider\tNPU\t0x8086", lines)
        self.assertIn("ORT_EP\tOpenVINOExecutionProvider:NPU\tPASS\tused=OpenVINOExecutionProvider", lines)


class Cli(unittest.TestCase):
    def test_expect_and_record(self) -> None:
        with tempfile.TemporaryDirectory() as work:
            record = Path(work, "facts.json")
            code, out = cli("--expect", "intel", "--record", str(record))
            self.assertEqual(code, 0)
            self.assertTrue(out.rstrip().endswith("VERDICT\tPASS\tintel"))
            self.assertEqual(json.loads(record.read_text()), facts("intel-synthetic.json"))

    def test_facts_replay_grades_without_probing(self) -> None:
        code, out = cli("--expect", "intel", "--facts", str(FIXTURES / "amd-host-20261110.json"))
        self.assertEqual(code, 1)
        self.assertIn("PROBLEM\tGStreamer's qsv plugin registers no elements", out)


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]], verbosity=1)

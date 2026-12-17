#!/usr/bin/env bash
# Grades uv exclusion semantics, the CUDA extra name and uv.lock torch rows; it does not resolve or install anything.
set -euo pipefail
# test-deps: docs/scripts/consumer_pins.py
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
PYTHONPATH="${root}/docs/scripts${PYTHONPATH:+:${PYTHONPATH}}" python3 - <<'PY'
import contextlib
import io
import tempfile
import unittest
from pathlib import Path

import consumer_pins

VERSIONS = {
    "RUFF_VERSION": "1.0.0",
    "PYTORCH_VERSION": "v2.14.1",
    "TORCHVISION_VERSION": "v0.29.1",
    "ONNXRUNTIME_GENAI_VERSION": "v0.17.0",
    "FLET_VERSION": "1.0.5",
    "UV_VERSION": "0.13.7",
    "PYTORCH_CUDA_INDEX": "cu134",
}


def lock(*rows: tuple[str, str]) -> str:
    return "".join(f'[[package]]\nname = "{name}"\nversion = "{version}"\n\n' for name, version in rows)


def grade(manifest: str, uv_lock: str | None = None) -> tuple[int, str]:
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        (root / "pyproject.toml").write_text(manifest, encoding="utf-8")
        if uv_lock is not None:
            (root / "uv.lock").write_text(uv_lock, encoding="utf-8")
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            status = consumer_pins.check_consumer_pins(VERSIONS, [directory], Path("/unrelated"))
        return status, out.getvalue()


class ConsumerPinsTomlTest(unittest.TestCase):
    def grade_cases(self, cases: tuple[tuple[str, str, str | None, int, str], ...]) -> None:
        for name, manifest, uv_lock, expected, message in cases:
            with self.subTest(name=name):
                status, out = grade(manifest, uv_lock)
                self.assertEqual(status, expected)
                self.assertIn(message, out)

    def test_declarations_and_exclusions(self) -> None:
        exclusion = '[tool.uv]\nexclude-dependencies = ["torch", "torchvision"]\n'
        cases = (
            ("exclusion only", exclusion, 0, "0 pins compared"),
            ("unpinned", '[project]\ndependencies = ["torch"]\n' + exclusion, 1, "no readable version"),
            ("wrong pin", '[project]\ndependencies = ["torch==0.0.0"]\n' + exclusion, 1, "is 0.0.0"),
            ("correct pin", '[project]\ndependencies = ["torch==2.14.1"]\n' + exclusion, 0, "1 compared"),
            ("override", '[tool.uv]\noverride-dependencies = ["torch"]\nexclude-dependencies = ["torch"]\n', 1, "no readable version"),
            ("invalid", '[project\ndependencies = []\n', 1, "invalid TOML"),
            ("flet pins", '[project.optional-dependencies]\nui = ["flet[desktop]==1.0.5", "flet-web==1.0.5"]\n', 0, "2 compared"),
            ("flet-web behind", '[project.optional-dependencies]\nui = ["flet[desktop]==1.0.5", "flet-web==1.0.4"]\n', 1, "is 1.0.4"),
            ("uv floor below the pin", '[tool.uv]\nrequired-version = ">=0.11.3"\n', 0, "1 compared"),
            ("uv floor at the pin", '[tool.uv]\nrequired-version = ">= 0.13.7"\n', 0, "1 compared"),
            ("uv floor above the pin", '[tool.uv]\nrequired-version = ">=0.14.0"\n', 1, "above versions.env UV_VERSION=0.13.7"),
            ("uv exact pin", '[tool.uv]\nrequired-version = "==0.13.7"\n', 1, "write it as a lower bound"),
        )
        self.grade_cases(tuple((name, manifest, None, expected, message) for name, manifest, expected, message in cases))

    def test_cuda_extra_and_lock(self) -> None:
        extra = '[project.optional-dependencies]\n"{}" = ["numpy"]\npytorch-cpu = ["numpy"]\n'
        at_pin = lock(("torch", "2.14.1+cpu"), ("torch", "2.14.1+cu134"), ("torchvision", "0.29.1"), ("numpy", "9.9"))
        cases = (
            ("extra at the pin", extra.format("pytorch-cu134"), None, 0, "1 compared"),
            ("stale extra", extra.format("pytorch-cu130"), None, 1, "the CUDA torch extra is pytorch-cu130"),
            ("lock at the pins", "", at_pin, 0, "3 compared"),
            ("a git source build of the pin's tag", "", lock(("torch", "2.14.1a0+git31a77fc")), 0, "1 compared"),
            ("a prerelease of another release", "", lock(("torch", "2.15.0a0+git1234567")), 1, "torch 2.15.0a0+git1234567 is locked"),
            ("one lagging torch row", "", at_pin + lock(("torch", "2.13.0+cu134")), 1, "torch 2.13.0+cu134 is locked"),
            ("lagging torchvision", "", lock(("torchvision", "0.28.0")), 1, "TORCHVISION_VERSION=v0.29.1"),
        )
        self.grade_cases(cases)


if __name__ == "__main__":
    unittest.main()
PY

#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""The one HIP copy, against a fake runtime; not covered: a real card."""

import contextlib
import ctypes
import importlib
import io
import sys
import unittest
from collections.abc import Callable
from pathlib import Path
from typing import Any
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
hip_copy = importlib.import_module("hip_copy")
CALLS = ["hipInit", "hipSetDevice", "hipDeviceGetName", "hipMalloc", "hipMemcpy", "hipFree"]


class Runtime:
    """A HIP that notes each call, what was said by then, and fails where a test wants it."""

    def __init__(self, said: io.StringIO, broken: str = "") -> None:
        self.said, self.broken = said, broken
        self.calls: list[str] = []
        self.copied: tuple[object, ...] = ()

    def __getattr__(self, name: str) -> Callable[..., int]:
        def function(*given: Any) -> int:
            self.calls.append(name)
            if name == "hipDeviceGetName":
                ctypes.memmove(given[0], b"A card\0", 7)
            if name == "hipMemcpy":
                self.copied = (given[2].value, given[3], self.said.getvalue())
            return 100 if name == self.broken else 0

        return function


class HipCopyTest(unittest.TestCase):
    """Each test is one card."""

    def copy(self, broken: str = "") -> tuple[Runtime, str]:
        """Make the copy with a fake runtime."""
        said = io.StringIO()
        runtime = Runtime(said, broken)
        with mock.patch.object(ctypes, "CDLL", return_value=runtime) as load, contextlib.redirect_stdout(said):
            try:
                answer = hip_copy.copy()
            except OSError as error:
                answer = str(error)
        load.assert_called_once_with("libamdhip64.so.7")
        return runtime, answer

    def test_four_bytes_go_to_the_card_that_is_named_before(self) -> None:
        runtime, answer = self.copy()
        self.assertEqual((runtime.calls, answer), (CALLS, "A card"))
        self.assertEqual(runtime.copied, (4, 1, "Copying to A card\n"))

    def test_each_failed_call_is_an_error(self) -> None:
        for number, name in enumerate(CALLS, 1):
            with self.subTest(name):
                runtime, answer = self.copy(name)
                self.assertEqual((runtime.calls, answer), (CALLS[:number], f"{name} failed with HIP error 100"))


if __name__ == "__main__":
    unittest.main()

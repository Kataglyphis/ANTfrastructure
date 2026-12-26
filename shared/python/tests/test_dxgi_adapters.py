#!/usr/bin/env python3
"""dxgi_adapters.py with a fake DXGI, so the choice is tested on every host; Windows also reads its real cards."""

from __future__ import annotations

import ctypes
import sys
import unittest
from collections.abc import Callable
from pathlib import Path
from typing import Any
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import dxgi_adapters as dxgi

FACTORY = 99
FIRST_ADAPTER = 1000
FAILED = -2147467259
CARDS = [
    ("AMD integrated", 0x1002, 0, 512),
    ("NVIDIA software", 0x10DE, 2, 65536),
    ("NVIDIA discrete", 0x10DE, 0, 8192),
    ("AMD discrete", 0x1002, 0, 16384),
    ("AMD with the same memory", 0x1002, 0, 16384),
    ("Intel integrated", 0x8086, 0, 128),
]


def _store(target: Any, value: int) -> None:
    ctypes.cast(target, ctypes.POINTER(ctypes.c_void_p)).contents.value = value


class FakeDxgi:
    """The four COM calls over a list of cards, with one failure at a time."""

    def __init__(self) -> None:
        self.cards = list(CARDS)
        self.fail: tuple[str, int] | None = None
        self.taken: list[int] = []
        self.released: list[int] = []
        self.loads: list[tuple[str, int]] = []

    def load(self, name: str, *, winmode: int) -> mock.Mock:
        self.loads.append((name, winmode))
        return mock.Mock(CreateDXGIFactory1=mock.Mock(side_effect=self.create))

    def create(self, _iid: object, target: Any) -> int:
        if self.fail == ("create", 0):
            return FAILED
        _store(target, FACTORY)
        self.taken.append(FACTORY)
        return 0

    def method(self, obj: ctypes.c_void_p, slot: int, _restype: object, *_types: object) -> Callable[..., int]:
        if slot == dxgi.RELEASE:
            return lambda _obj: self.released.append(obj.value or 0) or 0
        if slot == dxgi.GET_DESC1:
            return lambda _adapter, target: self.describe((obj.value or 0) - FIRST_ADAPTER, target)
        assert (obj.value, slot) == (FACTORY, dxgi.ENUM_ADAPTERS1)
        return lambda _factory, index, target: self.enumerate(index, target)

    def enumerate(self, index: int, target: Any) -> int:
        if self.fail == ("enumerate", index):
            return FAILED
        if self.fail == ("null", index):
            return 0
        if index >= len(self.cards):
            return ctypes.c_long(dxgi.NOT_FOUND).value
        _store(target, FIRST_ADAPTER + index)
        self.taken.append(FIRST_ADAPTER + index)
        return 0

    def describe(self, index: int, target: Any) -> int:
        if self.fail == ("describe", index):
            return FAILED
        desc = ctypes.cast(target, ctypes.POINTER(dxgi.AdapterDescription)).contents
        desc.description, desc.vendor, desc.flags, desc.vram = self.cards[index]
        return 0


class FakeCards(unittest.TestCase):
    def setUp(self) -> None:
        self.dxgi = FakeDxgi()
        for patch in (mock.patch.object(sys, "platform", "win32"),
                      mock.patch.object(ctypes, "WinDLL", self.dxgi.load, create=True),
                      mock.patch.object(dxgi, "_method", self.dxgi.method)):
            patch.start()
            self.addCleanup(patch.stop)

    def test_the_vendor_and_the_most_memory_decide(self) -> None:
        for vendors, chosen in ((("nvidia",), (2, "NVIDIA discrete")), (("intel",), (5, "Intel integrated")),
                                (("amd",), (3, "AMD discrete")), (("nvidia", "intel"), (2, "NVIDIA discrete")),
                                (("amd", "nvidia"), (3, "AMD discrete"))):
            with self.subTest(vendors=vendors):
                self.assertEqual(dxgi.physical_adapter(vendors), chosen)

    def test_a_vendor_that_is_not_allowed_is_never_chosen(self) -> None:
        self.dxgi.cards = [CARDS[1], CARDS[5]]
        with self.assertRaisesRegex(RuntimeError, "No physical DXGI adapter of amd or nvidia"):
            dxgi.physical_adapter(("amd", "nvidia"))

    def test_an_incomplete_list_chooses_nothing(self) -> None:
        for fail, error, text in ((("create", 0), OSError, "CreateDXGIFactory1 failed: 0x80004005"),
                                  (("enumerate", 4), OSError, "EnumAdapters1 failed: 0x80004005"),
                                  (("null", 4), RuntimeError, "EnumAdapters1 returned nothing"),
                                  (("describe", 4), OSError, "GetDesc1 failed: 0x80004005")):
            self.dxgi.fail = fail
            with self.subTest(fail=fail), self.assertRaisesRegex(error, text):
                dxgi.physical_adapter(("amd",))

    def test_32_adapters_are_read_and_a_33rd_is_refused(self) -> None:
        self.dxgi.cards = CARDS[:1] * dxgi.MAX_ADAPTERS
        self.assertEqual(len(dxgi.adapters()), dxgi.MAX_ADAPTERS)
        self.dxgi.cards *= 2
        with self.assertRaisesRegex(RuntimeError, "more than 32 adapters"):
            dxgi.adapters()

    def test_every_object_is_released_also_after_a_failure(self) -> None:
        for fail in (None, ("enumerate", 2), ("describe", 2)):
            self.dxgi.fail, self.dxgi.taken, self.dxgi.released = fail, [], []
            with self.subTest(fail=fail):
                try:
                    dxgi.adapters()
                except OSError:
                    self.assertIsNotNone(fail)
                self.assertEqual(sorted(self.dxgi.released), sorted(self.dxgi.taken))
                self.assertGreater(len(self.dxgi.taken), 1)

    def test_one_index_is_described_and_a_missing_one_refused(self) -> None:
        self.assertEqual(dxgi.describe_adapter(5).description, "Intel integrated")
        with self.assertRaisesRegex(OSError, "there is no DXGI adapter 6"):
            dxgi.describe_adapter(6)

    def test_only_the_system_folder_provides_dxgi(self) -> None:
        dxgi.adapters()
        self.assertEqual(self.dxgi.loads, [("dxgi.dll", 0x800)])


class RealHost(unittest.TestCase):
    @unittest.skipUnless(sys.platform == "win32", "only Windows has DXGI")
    def test_windows_lists_its_adapters(self) -> None:
        # Names still read well through a shifted structure, but the choice then goes by a wrong memory size.
        layout = ctypes.sizeof(dxgi.AdapterDescription), dxgi.AdapterDescription.vram.offset
        self.assertEqual(layout, (312, 272), "DXGI_ADAPTER_DESC1 of a 64-bit process")
        found = dxgi.adapters()
        self.assertTrue(found, "Windows brings a software adapter of its own")
        self.assertTrue(all(desc.description for desc in found))

    @unittest.skipIf(sys.platform == "win32", "Windows has DXGI")
    def test_other_systems_refuse(self) -> None:
        with self.assertRaisesRegex(RuntimeError, "need Windows"):
            dxgi.adapters()


if __name__ == "__main__":
    unittest.main()

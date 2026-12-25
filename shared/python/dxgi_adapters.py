# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Windows graphics cards by EnumAdapters1 index, which is ORT's explicit DirectML device ID: describe one or choose one."""

from __future__ import annotations

import contextlib
import ctypes
import sys
from ctypes import wintypes
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Callable, Collection, Generator

VENDORS = {"amd": 0x1002, "nvidia": 0x10DE, "intel": 0x8086}
MAX_ADAPTERS = 32
SOFTWARE_FLAG = 2
NOT_FOUND = 0x887A0002
LOAD_LIBRARY_SEARCH_SYSTEM32 = 0x00000800
# The vtable slots of IUnknown::Release, IDXGIAdapter1::GetDesc1 and IDXGIFactory1::EnumAdapters1.
RELEASE, GET_DESC1, ENUM_ADAPTERS1 = 2, 10, 12


class Guid(ctypes.Structure):
    """A Windows GUID."""

    _fields_ = [
        ("data1", wintypes.DWORD),
        ("data2", wintypes.WORD),
        ("data3", wintypes.WORD),
        ("data4", ctypes.c_ubyte * 8),
    ]


class Luid(ctypes.Structure):
    """The adapter identifier Windows gives out at each start."""

    _fields_ = [("low", wintypes.DWORD), ("high", wintypes.LONG)]


class AdapterDescription(ctypes.Structure):
    """DXGI_ADAPTER_DESC1: name, PCI vendor, memory and the software flag."""

    _fields_ = [
        ("description", wintypes.WCHAR * 128),
        ("vendor", wintypes.UINT),
        ("device", wintypes.UINT),
        ("subsystem", wintypes.UINT),
        ("revision", wintypes.UINT),
        ("vram", ctypes.c_size_t),
        ("system_memory", ctypes.c_size_t),
        ("shared_memory", ctypes.c_size_t),
        ("luid", Luid),
        ("flags", wintypes.UINT),
    ]


IDXGI_FACTORY1 = Guid(0x770AAE78, 0xF26F, 0x4DBA, (ctypes.c_ubyte * 8)(0xA8, 0x29, 0x25, 0x3C, 0x83, 0xD1, 0xB3, 0x87))


def _method(obj: ctypes.c_void_p, slot: int, restype: object, *types: object) -> Callable[..., int]:
    """The COM method in one vtable slot of obj."""
    if sys.platform != "win32":
        raise RuntimeError("DXGI adapters need Windows")
    table = ctypes.cast(obj, ctypes.POINTER(ctypes.POINTER(ctypes.c_void_p))).contents
    return ctypes.WINFUNCTYPE(restype, ctypes.c_void_p, *types)(table[slot])


def _check(call: str, status: int) -> None:
    if status:
        raise OSError(f"{call} failed: {status & 0xFFFFFFFF:#010x}")


@contextlib.contextmanager
def _released(obj: ctypes.c_void_p, call: str) -> Generator[ctypes.c_void_p]:
    """The object a call returned, released at the end."""
    if not obj.value:
        raise RuntimeError(f"{call} returned nothing")
    try:
        yield obj
    finally:
        _method(obj, RELEASE, wintypes.ULONG)(obj)


def _new_factory() -> ctypes.c_void_p:
    if sys.platform != "win32":
        raise RuntimeError("DXGI adapters need Windows")
    # System32 only: a dxgi.dll beside the program is somebody else's.
    create = ctypes.WinDLL("dxgi.dll", winmode=LOAD_LIBRARY_SEARCH_SYSTEM32).CreateDXGIFactory1
    create.argtypes = [ctypes.POINTER(Guid), ctypes.POINTER(ctypes.c_void_p)]
    create.restype = ctypes.c_long
    factory = ctypes.c_void_p()
    _check("CreateDXGIFactory1", create(ctypes.byref(IDXGI_FACTORY1), ctypes.byref(factory)))
    return factory


def _describe(factory: ctypes.c_void_p, index: int) -> AdapterDescription | None:
    """The card at an index, or None behind the last one."""
    adapter = ctypes.c_void_p()
    enum = _method(factory, ENUM_ADAPTERS1, ctypes.c_long, wintypes.UINT, ctypes.POINTER(ctypes.c_void_p))
    status = enum(factory, index, ctypes.byref(adapter))
    if status & 0xFFFFFFFF == NOT_FOUND:
        return None
    _check("EnumAdapters1", status)
    with _released(adapter, "EnumAdapters1"):
        desc = AdapterDescription()
        get = _method(adapter, GET_DESC1, ctypes.c_long, ctypes.POINTER(AdapterDescription))
        _check("GetDesc1", get(adapter, ctypes.byref(desc)))
        return desc


def describe_adapter(index: int) -> AdapterDescription:
    """The card at one index."""
    with _released(_new_factory(), "CreateDXGIFactory1") as factory:
        desc = _describe(factory, index)
    if desc is None:
        raise OSError(f"there is no DXGI adapter {index}")
    return desc


def adapters() -> list[AdapterDescription]:
    """Every card by index; it raises instead of returning a part, since a choice from a part can be the wrong card."""
    found: list[AdapterDescription] = []
    with _released(_new_factory(), "CreateDXGIFactory1") as factory:
        while (desc := _describe(factory, len(found))) is not None:
            if len(found) == MAX_ADAPTERS:
                raise RuntimeError(f"DXGI reported more than {MAX_ADAPTERS} adapters")
            found.append(desc)
    return found


def is_physical(desc: AdapterDescription, vendors: Collection[str]) -> bool:
    """Whether this is a card of one of the vendors; a software adapter never is."""
    return not desc.flags & SOFTWARE_FLAG and desc.vendor in {VENDORS[name] for name in vendors}


def physical_adapter(vendors: Collection[str]) -> tuple[int, str]:
    """Index and name of these vendors' card with the most dedicated memory; the lowest index wins a tie."""
    cards = [(index, desc) for index, desc in enumerate(adapters()) if is_physical(desc, vendors)]
    if not cards:
        raise RuntimeError(f"No physical DXGI adapter of {' or '.join(vendors)} was found")
    index, desc = max(cards, key=lambda card: card[1].vram)
    return index, desc.description

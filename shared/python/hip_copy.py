#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Copy four bytes to the first AMD card that HIP sees; the caller sets the time limit, because a card may never answer.

Not covered: MIGraphX, a kernel on the card and the way back. It needs only libamdhip64, so gpu_hand_run.py hands this
text to an image's Python.
"""

import ctypes
import sys

LIBRARY = "libamdhip64.so.7"
HOST_TO_DEVICE = 1


def copy() -> str:
    """Make the copy, and return the card's name; the first call that fails is an error with its name."""
    hip = ctypes.CDLL(LIBRARY)

    def call(name: str, *given: object) -> None:
        if status := getattr(hip, name)(*given):
            raise OSError(f"{name} failed with HIP error {status}")

    name, there = ctypes.create_string_buffer(256), ctypes.c_void_p()
    value = ctypes.c_uint32(0)
    size = ctypes.c_size_t(ctypes.sizeof(value))
    call("hipInit", 0)
    call("hipSetDevice", 0)
    call("hipDeviceGetName", name, len(name), 0)
    # Before the copy, so a hang shows which card it was.
    print(f"Copying to {name.value.decode(errors='replace')}", flush=True)
    call("hipMalloc", ctypes.byref(there), size)
    call("hipMemcpy", there, ctypes.byref(value), size, HOST_TO_DEVICE)
    call("hipFree", there)
    return name.value.decode(errors="replace")


if __name__ == "__main__":
    try:
        print(f"{copy()} answers")
    except (OSError, AttributeError) as error:
        sys.exit(f"HIP copy: {error}")

<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# riscv64 uv cache seed: the free-threaded Meson loader path

This page records the loader requirement for the riscv64 uv cache seed. The general cache contract
stays in [consumer-image-contract.md](consumer-image-contract.md#the-riscv64-uv-cache-seed).

## Symptom

The free-threaded seed pass fails while building NumPy. Meson reports
`Could not run sizeof test binary` for `Py_intptr_t`. The GIL pass and the plain-C probes pass.

## Cause

Meson links that probe against the free-threaded `libpython`. The new executable has no RUNPATH.
The interpreter's private RUNPATH does not transfer to it. The image loader path names the GIL
prefix, but not `/opt/python-freethreaded/lib`. The probe therefore exits before Meson reads its
result.

## Fix

`seed_sync()` reads `LIBDIR` from the selected venv interpreter. It prepends that directory to
`LD_LIBRARY_PATH` for the uv subprocess only. Existing entries stay in place, and duplicates are
not added. Both build and proof syncs use this path. The shipped image ENV, sysconfig and wheel
RUNPATHs stay unchanged.

## Proof

A minimal `sizeof(Py_intptr_t)` probe fails in the original riscv64 image without the free-threaded
library path. It succeeds with that path. Real GIL and free-threaded venvs report their expected
base `LIBDIR`. `test-uv-cache-seed.sh` covers path derivation, preservation and both sync phases.
Removing the fix makes its loader assertion fail.

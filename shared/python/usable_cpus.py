# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The CPUs a thread rule may count: the affinity mask, capped by every cgroup v2 quota up to the root. See docs/onnxruntime-single-source.md#the-ort-thread-rule"""

from __future__ import annotations

import math
import os
import re
from fractions import Fraction
from pathlib import Path

CGROUP_ROOT = Path("/sys/fs/cgroup")
PROC_CGROUP = Path("/proc/self/cgroup")
QUOTA = re.compile(r"([0-9]+)\s+([0-9]+)")


def quota_cpus(cpu_max: str) -> Fraction | None:
    """The CPUs a `<quota> <period>` text grants; `max`, a broken text and a period of 0 set no limit."""
    match = QUOTA.fullmatch(cpu_max.strip())
    if match is None or int(match[2]) == 0:
        return None
    return Fraction(int(match[1]), int(match[2]))


def usable_of(affinity: int, cpu_max: list[str | None]) -> int:
    """max(1, floor(min(affinity, the smallest quota of cpu_max))); None is a level without the file."""
    limit = Fraction(affinity)
    for text in cpu_max:
        quota = None if text is None else quota_cpus(text)
        if quota is not None:
            limit = min(limit, quota)
    return max(1, math.floor(limit))


def cgroup_cpu_max(root: Path = CGROUP_ROOT, proc_cgroup: Path = PROC_CGROUP) -> list[str | None]:
    """Each cpu.max from the process's cgroup v2 up to the root, own first, None where it is missing."""
    try:
        # A cgroup's name is any bytes, so an odd one must not raise.
        lines = proc_cgroup.read_text(encoding="utf-8", errors="surrogateescape").splitlines()
    except OSError:
        return []
    path = next((line[3:] for line in lines if line.startswith("0::")), None)
    if path is None:
        return []
    parts = [part for part in path.split("/") if part]
    # A cgroup outside this namespace shows as ../..; only the namespace's root is visible then.
    if ".." in parts:
        parts = []
    found: list[str | None] = []
    for depth in range(len(parts), -1, -1):
        try:
            text = root.joinpath(*parts[:depth], "cpu.max").read_text(encoding="utf-8", errors="replace")
            found.append(text.strip())
        except OSError:
            found.append(None)
    return found


def affinity_count() -> int:
    """The CPUs of the affinity mask, or the machine's where the platform has no mask."""
    return len(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else os.cpu_count() or 1


def usable_cpus() -> int:
    """The usable CPUs of this process, at least 1."""
    return usable_of(affinity_count(), cgroup_cpu_max())

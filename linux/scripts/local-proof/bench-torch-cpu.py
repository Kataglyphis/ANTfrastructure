#!/usr/bin/env python3
# Does not cover thermal state, memory bandwidth, Windows or arm64 hosts, or how the torch under test was built.
"""Time matmul (numpy and torch, 4096^2 float32 and float64) and conv2d (torch; 128 channels, 56x56, batch 1 and 8, kernels 3 and 1) on pinned cores."""

from __future__ import annotations

import argparse
import ctypes
import hashlib
import importlib
import json
import os
import platform
import re
import sys
import time
from collections.abc import Callable
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[3]
MATMUL_SIZE = 4096  # one fixed edge, so records from different hosts compare
MATMUL_DTYPES = ("float32", "float64")
MATMUL_BACKENDS = ("numpy", "torch")
CONV_CHANNELS = 128  # input and output channels; the 3x3 and 1x1 kernels share this shape
CONV_SIZE = 56  # square input; the 3x3 kernel uses padding 1, so the output keeps its size
CONV_BATCHES = (1, 8)
CONV_KERNELS = (3, 1)
REPEATS = 7  # timed runs after one untimed warm-up; the figure is their minimum
IDLE_LOAD_LIMIT = 1.0  # 1-minute load average; above it another job shares the cores
SEED = 1  # numpy's RandomState stream is frozen, so the inputs match across numpy versions
THREAD_VARS = ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS")
LIBRARY_LINE = re.compile(r"Math Kernel|MKL|oneDNN|BLAS")
LABEL = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,62}")
OPENBLAS_GETTERS = (
    "scipy_openblas_get_num_threads64_",
    "scipy_openblas_get_num_threads",
    "openblas_get_num_threads64_",
    "openblas_get_num_threads",
)


class Refusal(Exception):
    """A guard refused the run; str(exc) says why."""


def _core_span(part: str) -> range:
    low, dash, high = part.strip().partition("-")
    if not low.isdecimal() or (dash and not high.isdecimal()) or (dash and int(high) < int(low)):
        raise Refusal(f"refused: cannot read core list entry '{part}'")
    return range(int(low), int(high or low) + 1)


def parse_cores(text: str | None, allowed: frozenset[int]) -> frozenset[int]:
    """Parse a core list such as 0-7 or 0,2,4-5; refuse when it is missing, malformed or unavailable."""
    if not text:
        raise Refusal("refused: no core list; pass --cores (for example 0-7), the run must be pinned")
    cores: set[int] = set()
    for part in text.split(","):
        cores.update(_core_span(part))
    unavailable = sorted(cores - allowed)
    if unavailable:
        raise Refusal(f"refused: cores {unavailable} are not available to this process")
    return frozenset(cores)


def check_pinned(applied: set[int], cores: frozenset[int]) -> None:
    """Refuse unless the kernel reports exactly the requested affinity."""
    if applied != set(cores):
        raise Refusal(f"refused: affinity is {sorted(applied)}, not the requested {sorted(cores)}")


def check_idle(load1: float, limit: float, override: bool) -> str:
    """Return the idle note, or refuse above the limit; an override is printed, never silent."""
    if load1 <= limit:
        return f"idle: 1-minute load {load1:.2f} <= {limit:.2f}"
    if override:
        return f"OVERRIDE: 1-minute load {load1:.2f} > {limit:.2f}; this run is not a reference measurement"
    raise Refusal(
        f"refused: 1-minute load {load1:.2f} > {limit:.2f}; wait for an idle host, "
        "or pass --allow-busy-host (the record is then marked overridden)"
    )


def check_threads(numpy_threads: int | None, torch_threads: int | None, cores: int) -> None:
    """Refuse unless numpy and torch each run exactly one thread per pinned core."""
    for name, count in (("numpy", numpy_threads), ("torch", torch_threads)):
        if count != cores:
            shown = "unreadable" if count is None else str(count)
            raise Refusal(f"refused: {name} runs {shown} threads, the pinned cores are {cores}; both must match")


def check_torch_version(installed: str, pinned: str) -> None:
    """Refuse any torch but the versions.env pin; a local build tag such as +cpu does not count."""
    if installed.split("+", 1)[0] != pinned:
        raise Refusal(f"refused: torch {installed} is not the pinned {pinned} (PYTORCH_VERSION)")


def check_label(label: str) -> str:
    """Return the label when it is a plain name, since it becomes the file name."""
    if not LABEL.fullmatch(label):
        raise Refusal(f"refused: label '{label}' must be a plain name such as pypi-2.15.0")
    return label


def read_pin(path: Path, key: str = "PYTORCH_VERSION") -> str:
    """Return a versions.env pin without its leading v."""
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        raise Refusal(f"refused: cannot read {path}: {exc}") from exc
    for line in lines:
        name, sep, value = line.partition("=")
        if sep and name.strip() == key:
            return value.strip().strip("\"'").removeprefix("v")
    raise Refusal(f"refused: {key} is not pinned in {path}")


def best_of(op: Callable[[], Any], clock: Callable[[], float] = time.perf_counter) -> tuple[float, list[float], Any]:
    """Run op once untimed, then REPEATS timed runs; return the minimum, the samples and the warm-up result."""
    first = op()
    samples = []
    for _ in range(REPEATS):
        start = clock()
        op()
        samples.append(clock() - start)
    return min(samples), samples, first


def gflops(flops: float, seconds: float) -> float:
    """Billions of floating-point operations per second."""
    return flops / seconds / 1e9


def matmul_flops(size: int) -> float:
    """Multiply-adds count as two operations each."""
    return 2.0 * size**3


def conv_flops(batch: int, kernel: int) -> float:
    """Direct convolution cost with the fixed channel, spatial and kernel shape."""
    return 2.0 * batch * CONV_CHANNELS * CONV_CHANNELS * kernel * kernel * CONV_SIZE * CONV_SIZE


def measure(env: Any, clock: Callable[[], float] = time.perf_counter) -> dict[str, Any]:
    """Time every matmul and conv2d case on env, each as the best of REPEATS."""
    matmul = []
    for dtype in MATMUL_DTYPES:
        for backend in MATMUL_BACKENDS:
            best, samples, _ = best_of(env.matmul(backend, dtype, MATMUL_SIZE), clock)
            matmul.append({
                "backend": backend,
                "dtype": dtype,
                "size": MATMUL_SIZE,
                "best_s": best,
                "gflops": gflops(matmul_flops(MATMUL_SIZE), best),
                "samples_s": samples,
            })
    conv2d = []
    for batch in CONV_BATCHES:
        for kernel in CONV_KERNELS:
            op, digest = env.conv(batch, kernel)
            best, samples, first = best_of(op, clock)
            conv2d.append({
                "batch": batch,
                "kernel": kernel,
                "channels": CONV_CHANNELS,
                "size": CONV_SIZE,
                "best_s": best,
                "gflops": gflops(conv_flops(batch, kernel), best),
                "samples_s": samples,
                **digest(first),
            })
    return {"matmul": matmul, "conv2d": conv2d}


def cpu_model(cpuinfo: Path = Path("/proc/cpuinfo")) -> str:
    """The first model name in cpuinfo; 'unknown' where the file does not exist."""
    try:
        text = cpuinfo.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return "unknown"
    for line in text.splitlines():
        if line.startswith("model name"):
            return line.partition(":")[2].strip()
    return "unknown"


def openblas_threads(numpy_mod: Any) -> int | None:
    """The thread count of numpy's bundled OpenBLAS, read from the loaded library; None when not found."""
    libdir = Path(numpy_mod.__file__).resolve().parent.parent / "numpy.libs"
    for lib_path in sorted(libdir.glob("*openblas*")):
        lib = ctypes.CDLL(str(lib_path))
        for symbol in OPENBLAS_GETTERS:
            getter = getattr(lib, symbol, None)
            if getter is not None:
                getter.restype = ctypes.c_int
                return int(getter())
    return None


def host_info(cores: frozenset[int]) -> dict[str, Any]:
    """Host facts for the record: CPU model, machine type and the pinned cores."""
    return {
        "cpu_model": cpu_model(),
        "machine": platform.machine(),
        "system": platform.system(),
        "cpu_count": os.cpu_count(),
        "pinned_cores": sorted(cores),
    }


class HostEnv:
    """The real host: Linux affinity, the thread environment, numpy and torch."""

    def __init__(self) -> None:
        self._np: Any = None
        self._torch: Any = None

    def loadavg(self) -> tuple[float, float, float]:
        return os.getloadavg()

    def allowed_cpus(self) -> frozenset[int]:
        if not hasattr(os, "sched_getaffinity"):
            raise Refusal("refused: core pinning needs Linux (os.sched_getaffinity)")
        return frozenset(os.sched_getaffinity(0))

    def pin(self, cores: frozenset[int]) -> set[int]:
        os.sched_setaffinity(0, cores)
        return set(os.sched_getaffinity(0))

    def configure_threads(self, count: int) -> None:
        for name in THREAD_VARS:
            os.environ[name] = str(count)

    def load(self) -> None:
        self._np = importlib.import_module("numpy")
        self._torch = importlib.import_module("torch")

    def set_torch_threads(self, count: int) -> None:
        self._torch.set_num_threads(count)

    def torch_threads(self) -> int:
        return int(self._torch.get_num_threads())

    def numpy_threads(self) -> int | None:
        return openblas_threads(self._np)

    def torch_version(self) -> str:
        return str(self._torch.__version__)

    def torch_info(self) -> dict[str, Any]:
        text = self._torch.__config__.show()
        lines = [line.strip() for line in text.splitlines() if LIBRARY_LINE.search(line)]
        return {
            "version": self.torch_version(),
            "mkl_available": bool(self._torch.backends.mkl.is_available()),
            "library_lines": lines,
        }

    def numpy_info(self) -> dict[str, Any]:
        deps = self._np.show_config(mode="dicts").get("Build Dependencies", {})
        return {"version": str(self._np.__version__), "blas": {k: str(v) for k, v in deps.get("blas", {}).items()}}

    def matmul(self, backend: str, dtype: str, size: int) -> Callable[[], Any]:
        rng = self._np.random.RandomState(SEED)
        a = rng.standard_normal((size, size)).astype(dtype)
        b = rng.standard_normal((size, size)).astype(dtype)
        if backend == "numpy":
            out = self._np.empty_like(a)
            return lambda: self._np.matmul(a, b, out=out)
        if backend == "torch":
            ta, tb = self._torch.from_numpy(a), self._torch.from_numpy(b)
            tout = self._torch.empty_like(ta)
            return lambda: self._torch.matmul(ta, tb, out=tout)
        raise ValueError(f"unknown matmul backend {backend}")

    def conv(self, batch: int, kernel: int) -> tuple[Callable[[], Any], Callable[[Any], dict[str, Any]]]:
        rng = self._np.random.RandomState(SEED)
        x = self._torch.from_numpy(rng.standard_normal((batch, CONV_CHANNELS, CONV_SIZE, CONV_SIZE)).astype("float32"))
        shape = (CONV_CHANNELS, CONV_CHANNELS, kernel, kernel)
        w = self._torch.from_numpy(rng.standard_normal(shape).astype("float32"))
        pad = kernel // 2

        def op() -> Any:
            with self._torch.no_grad():
                return self._torch.nn.functional.conv2d(x, w, padding=pad)

        return op, self._digest

    def _digest(self, out: Any) -> dict[str, Any]:
        flat = out.detach().contiguous()
        return {
            "out_sha256": hashlib.sha256(flat.numpy().tobytes()).hexdigest(),
            "out_sum": float(flat.double().sum()),
            "out_mean_abs": float(flat.double().abs().mean()),
        }


def run(args: argparse.Namespace, env: Any, say: Callable[[str], None] = print,
        clock: Callable[[], float] = time.perf_counter) -> dict[str, Any]:
    """Apply every guard in order, then measure; a refusal is raised before any timing starts."""
    label = check_label(args.label)
    cores = parse_cores(args.cores, env.allowed_cpus())
    load_before = tuple(env.loadavg())
    note = check_idle(load_before[0], IDLE_LOAD_LIMIT, args.allow_busy_host)
    say(note)
    pinned = read_pin(args.versions)
    check_pinned(env.pin(cores), cores)
    env.configure_threads(len(cores))
    env.load()
    env.set_torch_threads(len(cores))
    numpy_count, torch_count = env.numpy_threads(), env.torch_threads()
    check_threads(numpy_count, torch_count, len(cores))
    check_torch_version(env.torch_version(), pinned)
    record: dict[str, Any] = {
        "label": label,
        "created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "torch": env.torch_info() | {"pinned": pinned},
        "numpy": env.numpy_info(),
        "host": host_info(cores),
        "threads": {"numpy": numpy_count, "torch": torch_count},
        "load": {
            "limit": IDLE_LOAD_LIMIT,
            "before": list(load_before),
            "overridden": load_before[0] > IDLE_LOAD_LIMIT and args.allow_busy_host,
            "note": note,
        },
        "repeats": REPEATS,
        "warmup": 1,
        "seed": SEED,
    }
    record.update(measure(env, clock))
    # The after-run load includes this run's own threads, so it is recorded, not gated.
    record["load"]["after"] = list(env.loadavg())
    return record


def write_record(record: dict[str, Any], out_dir: Path) -> Path:
    """Write the record as one new JSON file; an existing file is never overwritten."""
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = re.sub(r"[-:]", "", record["created_utc"])
    path = out_dir / f"{record['label']}-{stamp}.json"
    with path.open("x", encoding="utf-8") as fh:
        fh.write(json.dumps(record, indent=2, sort_keys=True) + "\n")
    return path


def summarize(record: dict[str, Any]) -> list[str]:
    """One line per case: the best seconds and GFLOPS."""
    rows = [
        f"matmul {r['backend']:<5} {r['dtype']}: {r['best_s']:.4f} s  {r['gflops']:.0f} GFLOPS"
        for r in record["matmul"]
    ]
    rows += [
        f"conv2d batch {r['batch']} kernel {r['kernel']}: {r['best_s']:.5f} s  {r['gflops']:.0f} GFLOPS"
        for r in record["conv2d"]
    ]
    return rows


def parse_args(argv: list[str] | None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--label", required=True, help="name of the torch install; becomes the file name")
    ap.add_argument("--cores", help="pinned core list such as 0-7 or 0,2,4-5 (required)")
    ap.add_argument("--allow-busy-host", action="store_true",
                    help="run above the load limit; the record is marked overridden")
    ap.add_argument("--out-dir", type=Path, default=ROOT / "logs" / "torch-cpu-bench")
    ap.add_argument("--versions", type=Path, default=ROOT / "linux/scripts/01-core/versions.env",
                    help="versions.env that holds PYTORCH_VERSION")
    return ap.parse_args(argv)


def main(argv: list[str] | None = None, env: Any = None,
         clock: Callable[[], float] = time.perf_counter) -> int:
    """Run the benchmark; a refused guard prints its reason and exits 2."""
    args = parse_args(argv)
    try:
        record = run(args, env if env is not None else HostEnv(), clock=clock)
    except Refusal as exc:
        print(exc, file=sys.stderr)
        return 2
    except ImportError as exc:
        print(f"refused: numpy and torch must import in this interpreter: {exc}", file=sys.stderr)
        return 2
    path = write_record(record, args.out_dir)
    print(f"wrote {path}")
    for row in summarize(record):
        print(row)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

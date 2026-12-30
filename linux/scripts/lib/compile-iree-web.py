#!/usr/bin/env python3
"""Compile a model into the .vmfb files IREE runs in a browser, one per target. See docs/web-ai-runtimes.md#iree"""

from __future__ import annotations

import argparse
import importlib
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

CPU = ("--iree-opt-level=O3", "--iree-opt-data-tiling", "--iree-hal-target-device=local", "--iree-hal-local-target-device-backends=llvm-cpu",
       "--iree-llvmcpu-target-triple=wasm32-unknown-emscripten", "--iree-llvmcpu-link-embedded=false", "--iree-llvmcpu-stack-allocation-limit=524288")
FEATURES = "+simd128,+bulk-memory,+nontrapping-fptoint,+sign-ext"
# A browser runs nothing inside a wait, has no 64-bit integers in a shader and grants 16 KiB of shared memory.
WEBGPU = ("--iree-opt-level=O1", "--iree-hal-target-device=webgpu", "--iree-scheduling-initialization-mode=async", "--iree-input-demote-i64-to-i32",
          "--iree-torch-allow-non-finites=false", "--iree-stream-resource-alias-mutable-bindings=true", "--iree-global-opt-propagate-transposes=false")
TARGETS = ("simd", "threads", "webgpu")


class CompileError(Exception):
    """A tool is missing, or it refused the model."""


def tool(name: str) -> str:
    found = shutil.which(name)
    if not found:
        raise CompileError(f"{name} is not on PATH: run this in the family image, on amd64 for webgpu")
    return found


def run(*command: str) -> None:
    done = subprocess.run(command, capture_output=True, text=True, check=False)
    if done.returncode:
        reasons = [line for line in done.stderr.splitlines() if "error" in line.lower()] or done.stderr.splitlines()[-5:]
        raise CompileError(f"{Path(command[0]).name} exited {done.returncode}: " + "\n".join(reasons[:5]))


def linker(target: str, runtime: Path, work: Path) -> Path:
    """Emscripten's wasm-ld as iree-compile calls it: what the runtime exports stays an import."""
    wasm_ld = Path(tool("emcc")).resolve().parents[1] / "bin/wasm-ld"
    extra = f'"{runtime / "kernel-tls.o"}" --export=_emscripten_tls_init --shared-memory' if target == "threads" else ""
    script = work / f"wasm-ld-{target}"
    script.write_text(f'#!/bin/sh\nexec "{wasm_ld}" "$@" --unresolved-symbols=import-dynamic {extra}\n', encoding="utf-8")
    script.chmod(0o755)
    return script


def flags(target: str, runtime: Path, work: Path) -> list[str]:
    if target == "webgpu":
        return list(WEBGPU)
    features = FEATURES + (",+atomics" if target == "threads" else "")
    return [*CPU, f"--iree-llvmcpu-target-cpu-features={features}", f"--iree-llvmcpu-wasm-linker-path={linker(target, runtime, work)}"]


def folded(model: Path, work: Path) -> Path:
    """The model after ONNX Runtime's constant folding: a shape it computes at run time compiles for no GPU."""
    try:
        onnxruntime = importlib.import_module("onnxruntime")
    except ImportError as error:
        raise CompileError("onnxruntime is not importable, and an ONNX model's shapes are folded with it") from error
    options = onnxruntime.SessionOptions()
    options.graph_optimization_level = onnxruntime.GraphOptimizationLevel.ORT_ENABLE_BASIC
    options.optimized_model_filepath = str(work / "folded.onnx")
    onnxruntime.InferenceSession(str(model), options, providers=["CPUExecutionProvider"])
    return work / "folded.onnx"


def imported(model: Path, work: Path) -> Path:
    if model.suffix == ".mlir":
        return model
    if model.suffix != ".onnx":
        raise CompileError(f"{model} is neither .onnx nor .mlir")
    out = work / "model.mlir"
    # The iree-import-onnx script names the image's own Python, which lacks the caller's onnx.
    run(sys.executable, "-m", "iree.compiler.tools.import_onnx", str(folded(model, work)), "--opset-version", "17", "-o", str(out))
    return out


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", type=Path, help="an .onnx file with fixed dimensions, or .mlir")
    parser.add_argument("--out", type=Path, required=True, help="the folder that gets <target>.vmfb")
    parser.add_argument("--target", choices=TARGETS, action="append", help="a browser build or device; repeat it, default all")
    parser.add_argument("--runtime", type=Path, default=Path("/usr/local/lib/iree-web"), help="the image's browser runtime (default: %(default)s)")
    args = parser.parse_args(argv)
    args.out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        try:
            source = imported(args.model, work)
            for target in args.target or TARGETS:
                out = args.out / f"{target}.vmfb"
                run(tool("iree-compile"), str(source), "--iree-execution-model=async-external", *flags(target, args.runtime, work), "-o", str(out))
                print(f"IREE-WEB OK: {out} ({out.stat().st_size} bytes)")
        except (CompileError, OSError) as error:
            print(f"IREE-WEB FAIL: {error}", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

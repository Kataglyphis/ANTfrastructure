#!/usr/bin/env python3
"""Compile an ONNX model, or a TVM module saved as JSON, into the .wasm files a browser runs, one per target. See docs/web-ai-runtimes.md#tvm"""

from __future__ import annotations

import argparse
import importlib
import os
import shutil
import sys
from pathlib import Path
from typing import Any

WASM = {"kind": "llvm", "mtriple": "wasm32-unknown-unknown-wasm", "mattr": ["+simd128", "+bulk-memory", "+nontrapping-fptoint", "+sign-ext"]}
TARGETS = ("cpu", "webgpu")


class CompileError(Exception):
    """A tool is missing, or TVM refused the model."""


def imported(model: Path) -> tuple[Any, list[str]]:
    """The model in TVM's own form with its weights bound, and its outputs' names where the file has them."""
    if model.suffix == ".json":
        return importlib.import_module("tvm").ir.load_json(model.read_text(encoding="utf-8")), []
    onnx = importlib.import_module("onnx")
    from_onnx = importlib.import_module("tvm.relax.frontend.onnx").from_onnx
    graph = onnx.load(str(model)).graph
    weights = {tensor.name for tensor in graph.initializer}
    shapes = {}
    for value in graph.input:
        if value.name in weights:
            continue
        shapes[value.name] = [dim.dim_value for dim in value.type.tensor_type.shape.dim]
        if not all(shapes[value.name]):
            raise CompileError(f"{model}: input {value.name} has a dimension that is not fixed")
    return from_onnx(onnx.load(str(model)), shape_dict=shapes, keep_params_in_input=False), [value.name for value in graph.output]


def compiled(module: Any, target: str, out: Path) -> None:
    relax = importlib.import_module("tvm.relax")
    device = importlib.import_module("tvm").target.Target({"kind": "webgpu"} if target == "webgpu" else WASM, host=WASM if target == "webgpu" else None)
    with device:
        module = relax.get_pipeline()(module)
    executable = relax.build(module, device)
    link = importlib.import_module("tvm.contrib.tvmjs").create_tvmjs_wasm
    # TVM would hand over bitcode, and Emscripten's clang cannot read that of a newer LLVM.
    link.object_format = "o"
    executable.export_library(str(out), fcompile=link)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", type=Path, help="an .onnx file with fixed dimensions, which needs the onnx package, or what tvm.ir.save_json wrote")
    parser.add_argument("--out", type=Path, required=True, help="the folder that gets <target>.wasm")
    parser.add_argument("--target", choices=TARGETS, action="append", help="the device to compile for; repeat it, default all")
    parser.add_argument("--runtime", type=Path, default=Path("/usr/local/lib/tvm-web"), help="the image's browser runtime (default: %(default)s)")
    args = parser.parse_args(argv)
    # TVM's linker helper reads the runtime's parts from here.
    os.environ["TVM_HOME"] = str(args.runtime.resolve())
    try:
        if not shutil.which("emcc"):
            raise CompileError("emcc is not on PATH: run this in the family image")
        module, outputs = imported(args.model)
        args.out.mkdir(parents=True, exist_ok=True)
        for target in args.target or TARGETS:
            out = args.out / f"{target}.wasm"
            compiled(module, target, out)
            print(f"TVM-WEB OK: {out} ({out.stat().st_size} bytes){', outputs ' + ', '.join(outputs) if outputs else ''}")
    except (CompileError, ImportError, OSError, RuntimeError, ValueError) as error:
        print(f"TVM-WEB FAIL: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

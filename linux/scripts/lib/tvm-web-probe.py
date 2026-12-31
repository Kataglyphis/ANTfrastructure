#!/usr/bin/env python3
"""Write the browser gate's model as TVM's JSON: r + 2g + 3b per pixel over [1, 3, 4, 4], as web-engines-check.js expects."""

import importlib
import sys
from pathlib import Path


def main(out: Path) -> None:
    np, tvm, relax = (importlib.import_module(name) for name in ("numpy", "tvm", "tvm.relax"))
    x = relax.Var("x", relax.TensorType((1, 3, 4, 4), "float32"))
    weights = relax.const(np.array([1, 2, 3], dtype="float32").reshape(1, 3, 1, 1))
    builder = relax.BlockBuilder()
    with builder.function("main", [x]):
        with builder.dataflow():
            y = builder.emit_output(relax.op.nn.conv2d(x, weights))
        builder.emit_func_output(y)
    out.write_text(tvm.ir.save_json(builder.get()), encoding="utf-8")


if __name__ == "__main__":
    main(Path(sys.argv[1]))

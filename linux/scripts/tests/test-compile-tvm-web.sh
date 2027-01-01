#!/usr/bin/env bash
# compile-tvm-web.py and tvm-web-probe.py over a stand-in TVM: one module per target, the wasm CPU as host, the runtime it links, and refusals. See docs/web-ai-runtimes.md#tvm
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/lib/tvm-web-probe.py
SUBJECT="${TESTS_DIR}/../lib/compile-tvm-web.py"
PY="$(command -v "${PREFLIGHT_PYTHON:-python3}")"
t_private_tmpdir
w="$(t_mktemp -d)"
t_skip_unless "scripts that a Python process can start" "${PY}" -c 'import os, sys; sys.exit(os.name != "posix")'

mkdir -p "${w}/bin" "${w}/empty" "${w}"/modules/{onnx,tvm/contrib,tvm/relax/frontend}
printf '#!/bin/sh\n' > "${w}/bin/emcc"; chmod +x "${w}/bin/emcc"
# TVM as the tool meets it: each call notes itself, and the module is a dictionary.
cat > "${w}/modules/tvm/__init__.py" <<'PY'
import json, os
def note(*parts):
    with open(os.environ["CALLS"], "a", encoding="utf-8") as calls:
        print(*parts, file=calls)
class target:
    class Target:
        def __init__(self, config, host=None):
            self.name = f"{config['kind']} on {host['mtriple'] if host else config['mtriple']}"
        def __enter__(self): note("enter", self.name)
        def __exit__(self, *_): note("leave")
class ir:
    load_json = staticmethod(json.loads)
from . import relax, contrib
PY
cat > "${w}/modules/tvm/relax/__init__.py" <<'PY'
import os, pathlib
from .. import note
def get_pipeline(): return lambda module: {**module, "lowered": True}
class build:
    def __init__(self, module, device):
        note("build", module["name"], module["lowered"], device.name)
        if os.environ.get("BROKEN") == "build": raise RuntimeError("no kernel for Foo")
    def export_library(self, path, fcompile):
        note("link", fcompile.__name__, fcompile.object_format, os.environ["TVM_HOME"])
        pathlib.Path(path).write_text("wasm")
PY
printf 'def create_tvmjs_wasm(output, objects, options=None): pass\ncreate_tvmjs_wasm.object_format = "bc"\n' > "${w}/modules/tvm/contrib/tvmjs.py"
touch "${w}"/modules/tvm/{contrib,relax/frontend}/__init__.py
printf 'from ... import note\ndef from_onnx(model, shape_dict, keep_params_in_input):\n    note("import", shape_dict, keep_params_in_input)\n    return {"name": "onnx"}\n' > "${w}/modules/tvm/relax/frontend/onnx.py"
cat > "${w}/modules/onnx/__init__.py" <<'PY'
import pathlib
from types import SimpleNamespace as N
def load(path):
    dims = [int(d) for d in pathlib.Path(path).read_text().split()]
    value = lambda name, shape: N(name=name, type=N(tensor_type=N(shape=N(dim=[N(dim_value=d) for d in shape]))))
    return N(graph=N(initializer=[N(name="w")], input=[value("x", dims), value("w", [0])], output=[N(name="scores"), N(name="boxes")]))
PY
printf '1 3 4 4' > "${w}/model.onnx"
printf '1 3 0 4' > "${w}/open.onnx"
printf '{"name": "saved"}' > "${w}/model.json"
export CALLS="${w}/calls"

# <args>...: the tool with the stand-ins first; its report in ${w}/log.
compile() { : > "${CALLS}"; PATH="${EMCC_DIR-${w}/bin}:/usr/bin:/bin" PYTHONPATH="${w}/modules" "${PY}" "${SUBJECT}" "$@" --runtime "${w}" > "${w}/log" 2>&1; }

t_case "both targets get their file by default, and the outputs are named in the order a page asks for them"
compile "${w}/model.onnx" --out "${w}/all"
t_assert_eq "0 cpu.wasm webgpu.wasm" "$? $(cd "${w}/all" && echo *)" "$(cat "${w}/log")"
t_assert_contains "$(cat "${w}/log")" "cpu.wasm (4 bytes), outputs scores, boxes"

t_case "the GPU's kernels are driven from wasm32 as the CPU's are, and the model is lowered for its target"
t_assert_grep "${CALLS}" '^build onnx True llvm on wasm32-unknown-unknown-wasm$'
t_assert_grep "${CALLS}" '^build onnx True webgpu on wasm32-unknown-unknown-wasm$'
t_assert_eq 2 "$(grep -c -e "^link create_tvmjs_wasm o ${w}$" "${CALLS}")" "the image's runtime is linked in, and no bitcode goes to Emscripten's older clang"

t_case "the weights go into the module, and only the real input keeps a shape"
t_assert_grep "${CALLS}" "^import {'x': \\[1, 3, 4, 4\\]} False$"

t_case "a module that TVM saved needs no onnx package, and --target asks for one file"
mv "${w}/modules/onnx" "${w}/onnx-away"
compile "${w}/model.json" --out "${w}/one" --target webgpu
t_assert_eq "0 webgpu.wasm" "$? $(cd "${w}/one" && echo *)" "$(cat "${w}/log")"
compile "${w}/model.onnx" --out "${w}/none"
t_assert_eq 1 "$?"
t_assert_contains "$(cat "${w}/log")" "TVM-WEB FAIL: No module named 'onnx'"
mv "${w}/onnx-away" "${w}/modules/onnx"

t_case "an open dimension, a model TVM refuses and a missing emcc are each named"
compile "${w}/open.onnx" --out "${w}/none"; t_assert_eq 1 "$?"
t_assert_contains "$(cat "${w}/log")" "input x has a dimension that is not fixed"
BROKEN=build compile "${w}/model.onnx" --out "${w}/none"; t_assert_eq 1 "$?"
t_assert_contains "$(cat "${w}/log")" "TVM-WEB FAIL: no kernel for Foo"
EMCC_DIR="${w}/empty" compile "${w}/model.onnx" --out "${w}/none"; t_assert_eq 1 "$?"
t_assert_contains "$(cat "${w}/log")" "emcc is not on PATH"

t_summary

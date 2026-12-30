#!/usr/bin/env bash
# compile-iree-web.py over stand-in tools: one module per target, the flags a browser needs, the linker it hands over, and refusals. See docs/web-ai-runtimes.md#iree
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/lib/iree-web-probe.mlir
SUBJECT="${TESTS_DIR}/../lib/compile-iree-web.py"
# By its path, since one case takes everything but the system folders off PATH.
PY="$(command -v "${PREFLIGHT_PYTHON:-python3}")"
t_private_tmpdir
w="$(t_mktemp -d)"
export CALLS="${w}/calls"

t_skip_unless "scripts that a Python process can start" "${PY}" -c 'import os, sys; sys.exit(os.name != "posix")'

# A tool that records its call, writes what -o names, and refuses what BROKEN names.
importer="${w}/modules/iree/compiler/tools/import_onnx"
mkdir -p "${w}/bin" "${w}/sdk/emscripten" "${w}/sdk/bin" "${w}/modules/onnxruntime" "${importer}"
cat > "${w}/bin/iree-compile" <<'SH'
#!/bin/sh
printf '%s %s\n' "${0##*/}" "$*" >> "${CALLS}"
case "$*" in *"${BROKEN:-no such flag}"*) printf 'note: here\nmodel.mlir:1: error: cannot\n' >&2; exit 1 ;; esac
for linker in "$@"; do case "${linker}" in --iree-llvmcpu-wasm-linker-path=*) sh "${linker#*=}" kernel.o ;; esac; done
while [ "$1" != -o ]; do shift; done
printf 'module' > "$2"
SH
# Regular packages, or the image's own IREE comes first.
touch "${w}"/modules/iree/{,compiler/,compiler/tools/,compiler/tools/import_onnx/}__init__.py
cat > "${importer}/__main__.py" <<'PY'
import os, pathlib, sys
with open(os.environ["CALLS"], "a", encoding="utf-8") as calls:
    print("import_onnx", *sys.argv[1:], file=calls)
pathlib.Path(sys.argv[sys.argv.index("-o") + 1]).write_text("module")
PY
printf '#!/bin/sh\n' > "${w}/sdk/emscripten/emcc"
printf '#!/bin/sh\nprintf "wasm-ld %%s\\n" "$*" >> "${CALLS}"\n' > "${w}/sdk/bin/wasm-ld"
chmod +x "${w}"/bin/* "${w}"/sdk/*/*
ln -s "${w}/sdk/emscripten/emcc" "${w}/bin/emcc"
cat > "${w}/modules/onnxruntime/__init__.py" <<'PY'
import pathlib
class GraphOptimizationLevel: ORT_ENABLE_BASIC = "basic"
class SessionOptions: pass
def InferenceSession(model, options, providers):
    pathlib.Path(options.optimized_model_filepath).write_text(f"{options.graph_optimization_level} {pathlib.Path(model).name}")
PY

# <args>...: the tool with the stand-ins first on PATH; its report in ${w}/log.
compile() { : > "${CALLS}"; PATH="${w}/bin:${PATH}" PYTHONPATH="${w}/modules" "${PY}" "${SUBJECT}" "$@" --runtime /runtime > "${w}/log" 2>&1; }
flags() { sed -n "s/^iree-compile .*-o [^ ]*$1.vmfb$/&/p" "${CALLS}"; }

t_case "every target gets its module by default, and --target asks for one"
compile "${TESTS_DIR}/../lib/iree-web-probe.mlir" --out "${w}/all"
t_assert_eq "0 simd.vmfb threads.vmfb webgpu.vmfb" "$? $(find "${w}/all" -type f -printf '%f\n' | LC_ALL=C sort | xargs)" "$(cat "${w}/log")"
compile "${TESTS_DIR}/../lib/iree-web-probe.mlir" --out "${w}/one" --target webgpu
t_assert_eq "webgpu.vmfb" "$(ls "${w}/one")"

t_case "nothing may wait in a browser, and only the threaded build has atomics and shared memory"
compile model.mlir --out "${w}/all"
t_assert_eq 3 "$(grep -c -e '^iree-compile model.mlir --iree-execution-model=async-external ' "${CALLS}")"
t_assert_contains "$(flags simd)" "+sign-ext --iree-llvmcpu-wasm-linker-path"
t_assert_contains "$(flags threads)" "+sign-ext,+atomics --iree-llvmcpu-wasm-linker-path"
t_assert_eq "wasm-ld kernel.o --unresolved-symbols=import-dynamic,wasm-ld kernel.o --unresolved-symbols=import-dynamic /runtime/kernel-tls.o --export=_emscripten_tls_init --shared-memory," \
  "$(sed -n 's/ *$//; /^wasm-ld/p' "${CALLS}" | tr '\n' ',')" "Emscripten's own linker, found beside emcc"

t_case "a GPU module leaves the softmax alone that IREE merges with its transpose and then miscomputes"
t_assert_contains "$(flags webgpu)" "--iree-global-opt-propagate-transposes=false"
t_assert_contains "$(flags webgpu)" "--iree-input-demote-i64-to-i32"

t_case "an ONNX model is folded by ONNX Runtime, then imported once, both in the Python that runs the tool"
printf 'graph' > "${w}/model.onnx"
compile "${w}/model.onnx" --out "${w}/onnx" --target simd --target webgpu
t_assert_eq "0" "$?" "$(cat "${w}/log")"
t_assert_eq 1 "$(grep -c -e '^import_onnx .*/folded.onnx --opset-version 17 ' "${CALLS}")"
t_assert_eq 2 "$(grep -c -e '^iree-compile .*/model.mlir ' "${CALLS}")"

# <text> <args>...: exits 1, says the text.
refuses() { compile "${@:2}"; t_assert_eq 1 "$?" "$(cat "${w}/log")"; t_assert_contains "$(cat "${w}/log")" "$1"; }
t_case "another kind of file, a model the compiler refuses and a missing tool are each named"
refuses "neither .onnx nor .mlir" model.tflite --out "${w}/no"
BROKEN=webgpu refuses $'iree-compile exited 1: model.mlir:1: error: cannot' model.mlir --out "${w}/no"
mv "${w}/bin/iree-compile" "${w}/elsewhere"
PATH=/usr/bin:/bin refuses "iree-compile is not on PATH" model.mlir --out "${w}/no"
mv "${w}/elsewhere" "${w}/bin/iree-compile"
mv "${importer}" "${w}/elsewhere"
refuses "No module named iree.compiler.tools.import_onnx" "${w}/model.onnx" --out "${w}/no"
mv "${w}/modules/onnxruntime/__init__.py" "${w}/gone"
printf 'raise ImportError("no such module")\n' > "${w}/modules/onnxruntime/__init__.py"
refuses "onnxruntime is not importable" "${w}/model.onnx" --out "${w}/no"

t_summary

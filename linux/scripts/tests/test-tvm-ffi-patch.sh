#!/usr/bin/env bash
# The tvm-ffi patch lands in a source like the pinned one, and tells a NumPy scalar from a tensor; no wheel is built. See docs/upstream-patches-ml-evidence.md § 179
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
TVM_SH="${TESTS_DIR}/../05-frameworks/tvm.sh"
PATCH="${TESTS_DIR}/../../../shared/upstream/tvm-ffi/patches/0001-numpy-2.6-scalars-are-no-tensors.patch"
PYTHON="$(command -v python3)"
t_private_tmpdir
WORK="$(t_mktemp -d)"
die() { printf 'DIE:%s\n' "$*" >&2; exit 97; }
export SCRIPT_DIR="${TESTS_DIR}/../05-frameworks"
_src="$(t_fn_src "${TVM_SH}" patch_tvm_ffi)" || exit 1
eval "${_src}"

# <dir>: a tvm checkout whose tvm-ffi holds what the patch expects to find, line for line.
_checkout() {
  tvm_dir="$1"
  "${PYTHON}" -I "${TESTS_DIR}/patch-preimage.py" "${tvm_dir}/3rdparty/tvm-ffi" "${PATCH}"
  git -C "${tvm_dir}/3rdparty/tvm-ffi" init -q
  git -C "${tvm_dir}/3rdparty/tvm-ffi" config core.autocrlf false
  git -C "${tvm_dir}/3rdparty/tvm-ffi" add -A
  git -C "${tvm_dir}/3rdparty/tvm-ffi" -c user.name=t -c user.email=t@example.invalid commit -q -m pinned
}
_guards() { grep -rhoF -e '_uses_numpy_scalar_dlpack(' "$1/3rdparty/tvm-ffi/python" | wc -l | tr -d ' '; }

_checkout "${WORK}/tvm"
t_case "every place that asks for __dlpack__ gets the guard"
t_assert_eq 0 "$(_guards "${WORK}/tvm")"
out="$(patch_tvm_ffi 2>&1)"
t_assert_contains "${out}" "APPLIED"
t_assert_eq 6 "$(_guards "${WORK}/tvm")"
t_case "the changed tree still counts as clean, so setuptools-scm adds no date"
t_assert_eq "" "$(git -C "${WORK}/tvm/3rdparty/tvm-ffi" status --porcelain --untracked-files=no)"
t_case "a kept checkout is patched once"
out="$(patch_tvm_ffi 2>&1)"
t_assert_contains "${out}" "already applied"
t_assert_eq 6 "$(_guards "${WORK}/tvm")"

t_case "a source that moved on stops the build"
_checkout "${WORK}/moved"
printf 'other\n' > "${WORK}/moved/3rdparty/tvm-ffi/python/tvm_ffi/cython/function.pxi"
out="$( (patch_tvm_ffi) 2>&1 )"
t_assert_contains "${out}" "DIE:TVM: 0001-numpy-2.6-scalars-are-no-tensors.patch does not fit"
t_case "an empty submodule folder stops it too, where git would skip the patch"
mkdir -p "${WORK}/empty/3rdparty/tvm-ffi"
git -C "${WORK}/empty" init -q
tvm_dir="${WORK}/empty"
out="$( (patch_tvm_ffi) 2>&1 )"
t_assert_contains "${out}" "is no git checkout"

t_case "a NumPy scalar is a value, and a class with its own export a tensor"
answer="$("${PYTHON}" - "${WORK}/tvm/3rdparty/tvm-ffi/python/tvm_ffi/cython/function.pxi" "${WORK}/guard.py" <<'PY'
import re
import runpy
import sys
import types
from pathlib import Path

source, guard = Path(sys.argv[1]).read_text(encoding="utf-8"), Path(sys.argv[2])
guard.write_text("import numpy\n" + re.search(r"_NUMPY_SCALAR_DLPACK = .*?\n    \)\n", source, re.DOTALL)[0], encoding="utf-8")


def ask(has_dlpack):
    generic = type("generic", (), {"__dlpack__": lambda self: None} if has_dlpack else {})
    sys.modules["numpy"] = types.SimpleNamespace(generic=generic)
    uses_scalar_dlpack = runpy.run_path(str(guard))["_uses_numpy_scalar_dlpack"]
    own = type("own", (generic,), {"__dlpack__": lambda self: None})
    exchange = type("exchange", (generic,), {"__dlpack_c_exchange_api__": None})
    return [uses_scalar_dlpack(cls) for cls in (type("int64", (generic,), {}), own, exchange, int)]


print(ask(True), ask(False))
PY
)"
t_assert_eq "[True, False, False, False] [False, False, False, False]" "${answer}"

t_case "the build patches the source it fetched, before anything compiles"
t_assert_eq "fetch_tvm_source patch_tvm_ffi configure_tvm_cmake" "$(grep -oE -e '^  (fetch_tvm_source|patch_tvm_ffi|configure_tvm_cmake)$' "${TVM_SH}" | xargs)"
t_case "the image build mounts the patches where the script looks"
t_assert_contains "$(cat "${TESTS_DIR}/../../Dockerfile.media")" "source=shared/upstream/tvm-ffi/patches/0001-numpy-2.6-scalars-are-no-tensors.patch,target=/opt/scripts/patches/tvm-ffi/0001-numpy-2.6-scalars-are-no-tensors.patch,readonly"
t_summary

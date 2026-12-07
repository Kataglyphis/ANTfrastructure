#!/usr/bin/env bash
# The pinned matmul_nbits.cc takes the scale-guard patch through both backends; no riscv64 build or inference is proved here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/git-fixture-env.sh"
PINNED="${TESTS_DIR}/fixtures/onnxruntime-matmul_nbits.cc.txt"
REL=onnxruntime/contrib_ops/cpu/quantization/matmul_nbits.cc
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
eval "$(t_fn_src "${SCRIPTS}/03-media/build/onnxruntime/build/lib/common.sh" _apply_ort_source_patches)"
eval "$(t_fn_src "${SCRIPTS}/03-media/build/onnxruntime/build/lib/common.sh" apply_ort_cpu_source_patches)"

# ort_mlas_tree <dir> <plain|git>: the pinned file at its source path, committed for the git backend.
ort_mlas_tree() {
  mkdir -p "$1/$(dirname "${REL}")" && cp "${PINNED}" "$1/${REL}" || return 1
  [ "$2" = git ] || return 0
  git -C "$1" init -q && git -C "$1" config core.autocrlf false && t_git_commit "$1"
}
ort_mlas_apply() {
  (
    err() { printf 'ERR %s\n' "$*" >&2; exit 1; }
    ORT_SRC_DIR="$1" apply_ort_cpu_source_patches "${SCRIPTS}/patches/onnxruntime" "${SCRIPTS}/01-core/apply-patch.sh"
  )
}
# Prints the #if guarding each 4-bit scale fold, one per line.
scale_fold_guards() {
  python3 - "$1" <<'PYTHON'
import sys

guard = None
with open(sys.argv[1], encoding="utf-8") as source:
    for line in source:
        if line.startswith("#if"):
            guard = line.strip()
        elif "nbits_ == 8 || MlasQNBitGemmScalesPacked(" in line:
            print(guard)
PYTHON
}

t_case 'the pinned source folds shared 4-bit scales on riscv64 that PrePack never folded'
t_assert_contains "$(scale_fold_guards "${PINNED}")" '#if defined(MLAS_TARGET_ARM64)' 'the fixture must carry the bug'

for backend in plain git; do
  t_case "${backend}: all three scale folds share PrePack's guard, and a repeat is byte-stable"
  ort_mlas_tree "${WORK}/${backend}" "${backend}" || exit 1
  out="$(ort_mlas_apply "${WORK}/${backend}" 2>&1)"; rc=$?
  t_assert_eq 0 "${rc}" "${out}"
  t_assert_eq "$(printf '#if !defined(MLAS_TARGET_AMD64_IX86)\n%.0s' 1 2 3)" "$(scale_fold_guards "${WORK}/${backend}/${REL}")"
  t_assert_eq 2 "$(diff "${PINNED}" "${WORK}/${backend}/${REL}" | grep -c '^>')" 'only the guard and its comment change'
  before="$(sha256sum < "${WORK}/${backend}/${REL}")"
  t_assert_eq 0 "$(t_rc ort_mlas_apply "${WORK}/${backend}")"
  t_assert_eq "${before}" "$(sha256sum < "${WORK}/${backend}/${REL}")"
done

t_case 'a source that drifted under the hunk fails the build'
ort_mlas_tree "${WORK}/drift" plain || exit 1
sed -i 's/4-bit scales are folded into B only/4-bit scales fold into B only/' "${WORK}/drift/${REL}"
out="$(ort_mlas_apply "${WORK}/drift" 2>&1)"; rc=$?
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" 'does not apply'

t_case 'the CPU build applies the patch, and its RUN mounts exactly that file'
t_assert_contains "$(cat "${SCRIPTS}/03-media/build/onnxruntime/build/30-build-native.sh")" $'\napply_ort_cpu_source_patches\n'
run="$(awk '/kataglyphis.step=onnxruntime-cpu$/{on=1} on&&/^$/{exit} on' "${SCRIPTS}/../Dockerfile.media")"
t_assert_contains "${run}" 'source=linux/scripts/patches/onnxruntime/004-mlas-shared-prepack-scales-guard.patch,target=/opt/scripts/patches/onnxruntime/004-mlas-shared-prepack-scales-guard.patch,readonly'

t_summary

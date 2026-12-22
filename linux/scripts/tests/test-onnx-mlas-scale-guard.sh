#!/usr/bin/env bash
# The pinned matmul_nbits.cc takes the scale-guard patch through both backends; no riscv64 build or inference is proved here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/ort-cpu-patch-fixture.sh"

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
t_assert_contains "$(scale_fold_guards "${ORT_MLAS_PINNED}")" '#if defined(MLAS_TARGET_ARM64)' 'the fixture must carry the bug'

for backend in plain git; do
  t_case "${backend}: all three scale folds share PrePack's guard, and a repeat is byte-stable"
  ort_cpu_tree "${WORK}/${backend}" "${backend}" || exit 1
  out="$(ort_cpu_apply "${WORK}/${backend}" 2>&1)"; rc=$?
  t_assert_eq 0 "${rc}" "${out}"
  t_assert_eq "$(printf '#if !defined(MLAS_TARGET_AMD64_IX86)\n%.0s' 1 2 3)" "$(scale_fold_guards "${WORK}/${backend}/${ORT_MLAS_REL}")"
  t_assert_eq 2 "$(diff "${ORT_MLAS_PINNED}" "${WORK}/${backend}/${ORT_MLAS_REL}" | grep -c '^>')" 'only the guard and its comment change'
  before="$(sha256sum < "${WORK}/${backend}/${ORT_MLAS_REL}")"
  t_assert_eq 0 "$(t_rc ort_cpu_apply "${WORK}/${backend}")"
  t_assert_eq "${before}" "$(sha256sum < "${WORK}/${backend}/${ORT_MLAS_REL}")"
done

t_case 'a source that drifted under the hunk fails the build'
ort_cpu_drift "${WORK}/drift" "${ORT_MLAS_REL}" 's/4-bit scales are folded into B only/4-bit scales fold into B only/' 004-mlas-shared-prepack-scales-guard.patch

t_case 'the CPU build applies the patch, and its RUN mounts exactly that file'
t_assert_contains "$(sed '/^BUILD_ARGS=()$/,$d' "${SCRIPTS}/03-media/build/onnxruntime/build/30-build-native.sh")" $'\napply_ort_cpu_source_patches\n'
t_assert_ok ort_cpu_mount 004-mlas-shared-prepack-scales-guard.patch

t_summary

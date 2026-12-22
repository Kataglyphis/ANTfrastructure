#!/usr/bin/env bash
# The pinned files that ONNX Runtime's CPU patches change, and the build's own functions that apply them; sets SCRIPTS and WORK.
source "${TESTS_DIR}/git-fixture-env.sh"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
WORK="$(t_mktemp -d)"
export WORK
ORT_MLAS_REL=onnxruntime/contrib_ops/cpu/quantization/matmul_nbits.cc
ORT_DEPS_REL=cmake/external/onnxruntime_external_deps.cmake
ORT_MLAS_PINNED="${TESTS_DIR}/fixtures/onnxruntime-matmul_nbits.cc.txt"
ORT_DEPS_PINNED="${TESTS_DIR}/fixtures/onnxruntime-cpuinfo-deps.cmake.txt"
eval "$(t_fn_src "${SCRIPTS}/03-media/build/onnxruntime/build/lib/common.sh" _apply_ort_source_patches)"
eval "$(t_fn_src "${SCRIPTS}/03-media/build/onnxruntime/build/lib/common.sh" apply_ort_cpu_source_patches)"

# ort_cpu_tree <dir> <plain|git>: the pinned files at their source paths, committed for the git backend.
ort_cpu_tree() {
  mkdir -p "$1/${ORT_MLAS_REL%/*}" "$1/${ORT_DEPS_REL%/*}" || return 1
  cp "${ORT_MLAS_PINNED}" "$1/${ORT_MLAS_REL}" && cp "${ORT_DEPS_PINNED}" "$1/${ORT_DEPS_REL}" || return 1
  [ "$2" = git ] || return 0
  git -C "$1" init -q
  git -C "$1" config core.autocrlf false
  t_git_commit "$1"
}
ort_cpu_apply() {
  (
    err() { printf 'ERR %s\n' "$*" >&2; exit 1; }
    ORT_SRC_DIR="$1" apply_ort_cpu_source_patches "${SCRIPTS}/patches/onnxruntime" "${SCRIPTS}/01-core/apply-patch.sh"
  )
}
# ort_cpu_drift <dir> <file> <sed script> <patch>: with the file changed under its hunk, the build must stop and name the patch.
ort_cpu_drift() {
  local out rc
  ort_cpu_tree "$1" plain || exit 1
  sed -i "$3" "$1/$2"
  out="$(ort_cpu_apply "$1" 2>&1)"; rc=$?
  t_assert_eq 1 "${rc}"
  t_assert_contains "${out}" "ORT patch $4 does not apply"
}
# ort_cpu_mount <patch>: succeeds when the media image's CPU step mounts that patch file.
ort_cpu_mount() {
  awk '/kataglyphis.step=onnxruntime-cpu$/{on=1} on&&/^$/{exit} on' "${SCRIPTS}/../Dockerfile.media" \
    | grep -qF "source=linux/scripts/patches/onnxruntime/$1,target=/opt/scripts/patches/onnxruntime/$1,readonly"
}

#!/usr/bin/env bash
# The Intel GPU user-space gate on probe lines and the package list; no package is installed and no Intel device runs. docs/linux-accelerator-images.md#intel-gpu-user-space
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
PKG="${TESTS_DIR}/../06-packaging"
SMOKE="${PKG}/smoke-runtime-image.sh"
GATE="${PKG}/check-intel-gpu-userspace.sh"

eval "$(t_fn_src "${SMOKE}" _smoke_probe_values)"
eval "$(t_fn_src "${PKG}/smoke-common.sh" _shipped_verdict_line)"
eval "$(t_fn_src "${PKG}/smoke-common.sh" _shipped_arch_gate)"
for _fn in _probe_intel_gpu_userspace _intel_gpu_userspace_verdicts _intel_gpu_userspace_verdict_line check_intel_gpu_userspace; do
  eval "$(t_fn_src "${GATE}" "${_fn}")"
done
fail() { echo "FAIL $*"; }
_shipped_truth_verdict_gate() { echo "RAN $1"; }
_verdicts() { _intel_gpu_userspace_verdicts "$(printf '%s\n' "$@")"; }

t_case "four parts present are four passes"
_o="$(_verdicts 'INTELGPU va present' 'INTELGPU qsv present' 'INTELGPU opencl present' 'INTELGPU ffmpeg-qsv present')"
t_assert_eq "4" "$(printf '%s\n' "${_o}" | grep -c -e '^OK ')"
t_assert_eq "0" "$(printf '%s\n' "${_o}" | grep -c -e '^BAD ')"

t_case "a missing file is BAD and names the part"
_o="$(_verdicts 'INTELGPU va present' 'INTELGPU qsv absent' 'INTELGPU opencl present')"
t_assert_contains "${_o}" "BAD qsv absent" "a package the index did not have is skipped silently at install time"
t_assert_contains "$(_verdicts 'INTELGPU va')" "BAD va unread" "a line without a state is not a pass"

t_case "a probe without INTELGPU lines is NONE, not a vacuous green"
t_assert_contains "$(_intel_gpu_userspace_verdicts "")" "NONE"
t_assert_contains "$(_verdicts 'X86CC x86-64-v3')" "NONE"

t_case "BAD and NONE fail with the cause, OK is silent"
t_assert_contains "$(_intel_gpu_userspace_verdict_line 'BAD qsv absent')" \
  "FAIL Intel GPU user space: qsv is absent in this amd64 image"
t_assert_contains "$(_intel_gpu_userspace_verdict_line 'NONE - -')" "FAIL Intel GPU user space: the probe printed no INTELGPU line"
t_assert_eq "" "$(_intel_gpu_userspace_verdict_line 'OK va present')"

t_case "the gate runs on amd64 only"
t_assert_contains "$(check_intel_gpu_userspace img amd64)" "RAN Intel GPU user-space gate could not run"
t_assert_eq "" "$(check_intel_gpu_userspace img arm64)" "the packages do not exist on arm64"
t_assert_eq "" "$(check_intel_gpu_userspace img riscv64)"

t_case "the probe looks for the files the three packages ship"
_p="$(_probe_intel_gpu_userspace)"
t_assert_contains "${_p}" "va:/usr/lib/x86_64-linux-gnu/dri/iHD_drv_video.so" "intel-media-va-driver"
t_assert_contains "${_p}" "qsv:/usr/lib/x86_64-linux-gnu/libmfx-gen.so.1.2" "libmfx-gen1.2"
t_assert_contains "${_p}" "opencl:/etc/OpenCL/vendors/intel.icd" "intel-opencl-icd"
t_assert_contains "${_p}" "/opt/ffmpeg/bin/ffmpeg -hide_banner -encoders" "a probe that failed at configure time ships FFmpeg without Quick Sync"
t_assert_contains "${_p}" "grep -c -e h264_qsv" "counted, never grep -q: ffmpeg dies of SIGPIPE under pipefail"
t_assert_ok bash -n <(printf '%s\n' "${_p}")

t_case "the smoke run sources the gate, emits its probe and calls it"
_smoke_src="$(cat "${SMOKE}")"
t_assert_contains "${_smoke_src}" 'source "${_SCRIPT_DIR}/check-intel-gpu-userspace.sh"'
t_assert_contains "${_smoke_src}" "  _probe_intel_gpu_userspace" "a gate without its probe lines reads NONE"
t_assert_contains "$(cat "${PKG}/check-arch-isa.sh")" 'check_intel_gpu_userspace "${image_tag}" "${target_arch}"' "an unwired gate is not a gate"

t_case "the package stage asks for the free builds, never the multiverse driver"
_pkg_src="$(cat "${PKG}/setup-package-image.sh")"
t_assert_contains "${_pkg_src}" "append_available_packages _sdp_out intel-media-va-driver libmfx-gen1.2 intel-opencl-icd"
t_assert_eq "0" "$(printf '%s\n' "${_pkg_src}" | grep -c -e 'intel-media-va-driver-non-free')" "owner decision 2026-11-12"

# ── FFmpeg: Quick Sync through libvpl, amd64 only ────────────────────────────
FFMPEG="${TESTS_DIR}/../03-media/build/ffmpeg"
_hw_fn="$(t_fn_src "${FFMPEG}/build-ffmpeg.sh" _ffmpeg_hwaccel_args)" || exit 1
_hw_args() {  # <arch> <probes that pass, space-separated>: the options, one per line
  CUDA_HOME=/nonexistent ENABLE_NVIDIA=false bash -c 'set -euo pipefail; _arch="$2"; _pass=" $3 "
    cross_target_arch() { printf "%s" "${_arch}"; }
    die() { echo "DIE $*"; exit 1; }
    ffmpeg_probe_vdpau() { return 1; }
    ffmpeg_probe_pkg_config_feature() { echo "PROBE $*" >&2; case "${_pass}" in *" $1 "*) return 0 ;; esac; return 1; }
    eval "$1"; opts=(); _ffmpeg_hwaccel_args opts; printf "%s\n" "${opts[@]}"' _ "${_hw_fn}" "$1" "$2"
}

t_case "amd64 enables libvpl when FFmpeg's own check would pass, and asks with its arguments"
t_assert_contains "$(_hw_args amd64 'vaapi libvpl' 2>/dev/null)" "--enable-libvpl"
t_assert_contains "$(_hw_args amd64 'vaapi libvpl' 2>&1)" "PROBE libvpl vpl >= 2.6 mfxvideo.h mfxdispatcher.h MFXLoad" \
  "FFmpeg n9.1 configure: check_pkg_config libmfx \"vpl >= 2.6\" \"mfxvideo.h mfxdispatcher.h\" MFXLoad"

t_case "a failed probe fails amd64's configure; another arch never asks"
t_assert_contains "$(_hw_args amd64 'vaapi' 2>/dev/null)" "DIE amd64 ships Quick Sync" "the pinned dispatcher is staged, so a miss is a build fault"
t_assert_eq "0" "$(_hw_args arm64 'vaapi libvpl' 2>&1 | grep -c -e 'libvpl')"
t_assert_eq "0" "$(_hw_args riscv64 'vaapi libvpl' 2>&1 | grep -c -e 'libvpl')"

# ── libvpl: the pinned dispatcher, built static, never Ubuntu's ─────────────
VPL="${FFMPEG}/build-libvpl.sh"
_VPL_SHA="$(printf 'a%.0s' {1..64})"
_vpl() {  # <arch> <cmake fault: none|install|nolib|nocxx> <code>: build-libvpl.sh with download and cmake stubbed
  bash -c 'set -euo pipefail; _arch="$1"; _fail="$2"; source "$6"; source "$3"; LIBVPL_VERSION=2.17.0; LIBVPL_SHA256="$5"
    cross_target_arch() { printf "%s" "${_arch}"; }
    cross_build_is_active() { return 1; }
    die() { echo "DIE $*"; exit 1; }
    append_cmake_cache_linker_args() { :; }
    run_cmake_build_with_fallback() { cmake --build "$1" -j"$2"; }
    download_verified_file() { echo "GET $1 $2"; mkdir -p x/d; tar -czf "$3" -C x d; }
    cmake() {
      echo "CMAKE $*"
      [ "$1" = --install ] || return 0
      [ "${_fail}" != install ] || return 1
      [ "${_fail}" = nolib ] || { mkdir -p "${PFX}/lib/pkgconfig"; : > "${PFX}/lib/libvpl.a"; printf "Libs: -lvpl -ldl %s\\n" "$([ "${_fail}" = nocxx ] || echo -lstdc++)" > "${PFX}/lib/pkgconfig/vpl.pc"; }
    }
    eval "$4"' _ "$1" "$2" "${VPL}" "$3" "${_VPL_SHA}" "${TESTS_DIR}/../01-core/downloads.sh"
}
_VT="$(t_mktemp -d)"
_vpl_out="$(cd "${_VT}" && PFX="${_VT}/p" FFMPEG_LIBVPL_PREFIX="${_VT}/p" _vpl amd64 none 'ffmpeg_stage_libvpl; echo "PCP ${PKG_CONFIG_PATH}"' 2>&1)"

t_case "amd64 fetches the pinned tag with its sha256 and builds it static and PIC"
t_assert_contains "${_vpl_out}" "GET https://github.com/intel/libvpl/archive/refs/tags/v2.17.0.tar.gz ${_VPL_SHA}"
t_assert_contains "${_vpl_out}" "-DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON" "a shared dispatcher adds a soname no package may provide"
t_assert_contains "${_vpl_out}" "-DCXX_LIB=-lstdc++" "upstream's static vpl.pc otherwise leaves the C++ runtime out"
t_assert_contains "${_vpl_out}" "PCP ${_VT}/p/lib/pkgconfig" "ours ahead of every other vpl.pc"

t_case "a malformed pin, a failed install or a missing libvpl.a fails amd64 loudly"
t_assert_contains "$(cd "${_VT}" && PFX="${_VT}/q" FFMPEG_LIBVPL_PREFIX="${_VT}/q" _vpl amd64 none 'LIBVPL_SHA256=abc; ffmpeg_stage_libvpl' 2>&1)" "LIBVPL_SHA256='abc' is not a 64-hex sha256"
t_assert_contains "$(cd "${_VT}" && PFX="${_VT}/q" FFMPEG_LIBVPL_PREFIX="${_VT}/q" _vpl amd64 install 'ffmpeg_stage_libvpl' 2>&1)" "DIE amd64 ships Quick Sync, but the pinned libvpl did not build"
t_assert_contains "$(cd "${_VT}" && PFX="${_VT}/q" FFMPEG_LIBVPL_PREFIX="${_VT}/q" _vpl amd64 nolib 'ffmpeg_stage_libvpl' 2>&1)" "installed no lib/libvpl.a"
t_assert_contains "$(cd "${_VT}" && PFX="${_VT}/q" FFMPEG_LIBVPL_PREFIX="${_VT}/q" _vpl amd64 nocxx 'ffmpeg_stage_libvpl' 2>&1)" "does not link libstdc++"

t_case "arm64 and riscv64 build no dispatcher"
t_assert_eq "" "$(cd "${_VT}" && _vpl arm64 none 'ffmpeg_stage_libvpl' 2>&1)"
t_assert_eq "" "$(cd "${_VT}" && _vpl riscv64 none 'ffmpeg_stage_libvpl' 2>&1)"

t_case "the build stages it before configure, and Ubuntu's dispatcher is neither installed nor mapped"
t_assert_contains "$(cat "${FFMPEG}/build-ffmpeg.sh")" $'    fetch_ffmpeg\n    ffmpeg_stage_libvpl\n    configure_ffmpeg'
t_assert_eq "0" "$(grep -c -e 'libvpl-dev' "${FFMPEG}/install-deps.sh")"
t_assert_eq "1" "$(grep -c -e "^libvpl\.so\.\*$(printf '\t')source-built$" "${TESTS_DIR}/../03-media/runtime/so-package-map.txt")" \
  "a NEEDED libvpl.so.2 is a build fault, never repaired from apt"

t_case "the grouped runtime platform contract keeps all checks, arguments and shared failure accounting"
_platform_contract_fixture() (
  local failed="$1" calls='' expected_failures=0 FAILS=0
  eval "$(t_fn_src "${PKG}/check-arch-isa.sh" check_runtime_platform_baselines)" || return
  _platform_record() {
    calls+="$1:$2:$3;"
    if [ "$1" = "${failed}" ]; then FAILS=$((FAILS + 1)); fi
    return 0
  }
  check_riscv64_isa() { _platform_record riscv "$@"; }
  check_amd64_isa() { _platform_record amd64 "$@"; }
  check_intel_gpu_userspace() { _platform_record intel "$@"; }
  check_runtime_platform_baselines 'image with spaces' amd64
  [ -z "${failed}" ] || expected_failures=1
  [ "${FAILS}" -eq "${expected_failures}" ] || return 1
  [ "${calls}" = 'riscv:image with spaces:amd64;amd64:image with spaces:amd64;intel:image with spaces:amd64;' ]
)
for _platform_failure in '' riscv amd64 intel; do
  t_assert_ok _platform_contract_fixture "${_platform_failure}"
done
t_assert_contains "$(t_fn_src "${SMOKE}" main)" '    check_runtime_platform_baselines "${image_tag}" "${target_arch}"' "the main must execute the grouped contract"

t_summary

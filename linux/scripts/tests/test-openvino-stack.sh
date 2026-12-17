#!/usr/bin/env bash
# The amd64 Intel stack around OpenVINO: its prefix contract, the NPU driver install, FFmpeg's mandatory backend, the loader and the runtime verdict; no download, no compiler, no Intel device.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/03-media/core/arch-flags-amd64.env
S="${TESTS_DIR}/.."
OV="${S}/03-media/build/openvino"
_T="$(t_mktemp -d)"
# shellcheck source=linux/scripts/01-core/downloads.sh
source "${S}/01-core/downloads.sh"
# shellcheck source=linux/scripts/03-media/build/openvino/openvino-common.sh
source "${OV}/openvino-common.sh"
OPENVINO_VERSION=2026.5.0 OPENVINO_COMMIT=f36b4c17f38cabca6d928606a1a0c996698fa5eb

t_case "the CMake arguments turn every network fetch off and every Intel device on"
args=(); openvino_cmake_args /src /build /opt/openvino args; _a=" ${args[*]} "
for f in -DENABLE_SYSTEM_TBB=ON -DENABLE_INTEL_NPU_COMPILER=OFF -DFETCHCONTENT_FULLY_DISCONNECTED=ON -DENABLE_SYSTEM_OPENCL=ON \
    -DENABLE_INTEL_CPU=ON -DENABLE_INTEL_GPU=ON -DENABLE_INTEL_NPU=ON -DENABLE_PKGCONFIG_GEN=ON -DCMAKE_INSTALL_PREFIX=/opt/openvino; do
  t_assert_contains "${_a}" " ${f} "
done

t_case "both pins are refused when odd, and a checkout at another commit is refused"
t_assert_ok openvino_pins_ok
t_assert_contains "$(OPENVINO_COMMIT=f36b4c17 openvino_pins_ok 2>&1)" "is not a full commit"
t_assert_contains "$(OPENVINO_VERSION=latest openvino_pins_ok 2>&1)" "is not a release tag"
git -c init.defaultBranch=x init -q "${_T}/repo"; : > "${_T}/repo/f"; t_git_commit "${_T}/repo"
t_assert_contains "$(openvino_assert_head "${_T}/repo" "${OPENVINO_COMMIT}" 2>&1)" "not the pinned ${OPENVINO_COMMIT}"
t_assert_ok openvino_assert_head "${_T}/repo" "$(git -C "${_T}/repo" rev-parse HEAD)"

t_case "the install check names each missing file, an openvino.pc at another version and a library it links but nobody installed"
_fill() {  # <prefix> [file to leave out] [extra -l]: every required file, openvino.pc at 2026.5.0 as 2026.5.0 installs it
  local f
  while IFS= read -r f; do [ "${f}" = "${2:-}" ] || { mkdir -p "$(dirname "$1/${f}")"; : > "$1/${f}"; }; done < <(openvino_required_files)
  printf 'Version: 2026.5.0\nLibs: -L${libdir} -lopenvino_onnx_frontend %s-lopenvino_c -lopenvino -ltbb\n' "${3:+$3 }" > "$1/${OPENVINO_LIBDIR_REL}/pkgconfig/openvino.pc"
}
_fill "${_T}/prefix"; _fill "${_T}/no-npu" "${OPENVINO_LIBDIR_REL}/libopenvino_intel_npu_plugin.so"
_fill "${_T}/jax" "" -lopenvino_jax_frontend
t_assert_ok openvino_verify_install "${_T}/prefix"
t_assert_contains "$(openvino_verify_install "${_T}/no-npu" 2>&1)" "libopenvino_intel_npu_plugin.so is missing"
t_assert_contains "$(OPENVINO_VERSION=2026.4.1 openvino_verify_install "${_T}/prefix" 2>&1)" "does not report 2026.4.1"
t_assert_contains "$(openvino_verify_install "${_T}/jax" 2>&1)" "openvino.pc links -lopenvino_jax_frontend, which" \
  "2026.5.0 builds the JAX frontend, names it in openvino.pc and installs it only with Python"
t_assert_contains "$(args=(); openvino_cmake_args /s /b /p args; printf '%s ' "${args[@]}")" "-DENABLE_OV_JAX_FRONTEND=OFF"

t_case "off amd64 the stage leaves an empty /opt/openvino and fetches nothing"
_o="$(bash -c 'source "$1"; set +e; cross_target_arch() { echo arm64; }; openvino_fetch() { echo FETCHED; }; OPENVINO_PREFIX="$2" main' _ "${OV}/build-openvino.sh" "${_T}/empty" 2>&1)"
t_assert_contains "${_o}" "Skipping OpenVINO (amd64 only, target arm64)"
t_assert_eq "" "$(ls -A "${_T}/empty")"
t_assert_contains "$(t_fn_src "${OV}/build-openvino.sh" main)" 'openvino_verify_install "${OPENVINO_PREFIX}" || die'

# shellcheck source=linux/scripts/06-packaging/intel-npu-driver.sh
source "${S}/06-packaging/intel-npu-driver.sh"
INTEL_NPU_DRIVER_VERSION=1.39.1 INTEL_NPU_DRIVER_BUILD=20261119-44517102376 INTEL_NPU_DRIVER_SHA256="$(printf '%064d' 0)" UBUNTU_VERSION=26.04
_npu_tar() {  # <dir> <deb names...>: the release tarball layout with those debs
  local d="$1" n; shift; mkdir -p "${d}/t"
  for n in "$@"; do : > "${d}/t/${n}_1.39.1.20261119-44517102376~ubuntu26.04_amd64.deb"; done
  tar -czf "${d}/npu.tgz" -C "${d}/t" .
}
download_verified_file() { echo "GET $1 $2" >> "${_T}/calls"; cp "${NPU_TGZ}" "$3"; }
apt-get() { echo "APT $*" >> "${_T}/calls"; }

t_case "the NPU driver: the Ubuntu 26.04 asset at the pinned build, its two container debs through apt, never the firmware"
t_assert_eq "https://github.com/intel/linux-npu-driver/releases/download/v1.39.1/linux-npu-driver-v1.39.1.20261119-44517102376-ubuntu2604.tar.gz" \
  "$(intel_npu_driver_url 1.39.1 20261119-44517102376 26.04)"
_npu_tar "${_T}/full" intel-level-zero-npu intel-driver-compiler-npu intel-fw-npu
: > "${_T}/calls"
_o="$(NPU_TGZ="${_T}/full/npu.tgz" INTEL_NPU_DRIVER_FILES="${_T}/full/npu.tgz" install_intel_npu_driver x86_64 2>&1)"
t_assert_contains "${_o}" "OK: Intel NPU driver 1.39.1"
t_assert_contains "$(cat "${_T}/calls")" "GET https://github.com/intel/linux-npu-driver/releases/download/v1.39.1/"
t_assert_contains "$(grep '^APT' "${_T}/calls")" "intel-level-zero-npu_1.39.1."
t_assert_contains "$(grep '^APT' "${_T}/calls")" "intel-driver-compiler-npu_1.39.1."
t_assert_eq 0 "$(grep '^APT' "${_T}/calls" | grep -c -e 'intel-fw-npu')" "the host kernel's firmware stays out of the container"
_npu_tar "${_T}/umd" intel-level-zero-npu
t_assert_contains "$(NPU_TGZ="${_T}/umd/npu.tgz" install_intel_npu_driver x86_64 2>&1)" "has no intel-driver-compiler-npu_1.39.1.*_amd64.deb"
t_assert_contains "$(NPU_TGZ="${_T}/full/npu.tgz" INTEL_NPU_DRIVER_FILES="${_T}/absent/libze_intel_npu.so.1" install_intel_npu_driver x86_64 2>&1)" "installed no ${_T}/absent/libze_intel_npu.so.1"
t_assert_contains "$(INTEL_NPU_DRIVER_BUILD=latest install_intel_npu_driver x86_64 2>&1)" "is not a <date>-<run> build id"
: > "${_T}/calls"
t_assert_contains "$(install_intel_npu_driver aarch64 2>&1)" "x86-64 only"
t_assert_eq "" "$(cat "${_T}/calls")" "no fetch off x86-64"
t_assert_contains "$(t_fn_src "${S}/06-packaging/setup-package-image.sh" main)" "install_intel_npu_driver"

t_case "FFmpeg's OpenVINO backend: the chain prefix only, FFmpeg's own check, and fatal on amd64"
FF="${S}/03-media/build/ffmpeg"
eval "$(t_fn_src "${FF}/ffmpeg-dnn-backends.sh" ffmpeg_probe_libopenvino)"
ffmpeg_probe_pkg_config_feature() { echo "PROBE $* PKG=${PKG_CONFIG_PATH%%:*}"; }
t_assert_contains "$(FFMPEG_OPENVINO_PREFIX="${_T}/none" ffmpeg_probe_libopenvino 2>&1; echo "rc=$?")" "rc=1"
mkdir -p "${_T}/ov/runtime/lib/intel64/pkgconfig"; : > "${_T}/ov/runtime/lib/intel64/pkgconfig/openvino.pc"
t_assert_eq "PROBE libopenvino openvino openvino/c/openvino.h ov_core_create PKG=${_T}/ov/runtime/lib/intel64/pkgconfig" "$(FFMPEG_OPENVINO_PREFIX="${_T}/ov" ffmpeg_probe_libopenvino)"
t_assert_contains "$(t_fn_src "${FF}/build-ffmpeg.sh" _ffmpeg_probe_dnn_backends)" 'ffmpeg_probe_libopenvino || die "amd64 ships OpenVINO'
t_assert_contains "$(cat "${FF}/install-deps.sh")" "install_target_packages libtbb-dev"

t_case "the loader, the runtime map and the package image all name the chain's /opt/openvino"
t_assert_contains "$(cat "${S}/03-media/runtime/configure-runtime.sh")" 'write_conf /etc/ld.so.conf.d/000-openvino.conf "/opt/openvino/runtime/lib/intel64"'
t_assert_contains "$(cat "${S}/03-media/runtime/so-package-map.txt")" $'libopenvino.so.*\tsource-built'
t_assert_contains "$(cat "${S}/03-media/runtime/so-package-map.txt")" $'libze_loader.so.*\tsource-built'
t_assert_contains "$(cat "${S}/../Dockerfile.package")" "COPY --link --from=artifact-source /opt/openvino /opt/openvino"

t_case "the runtime verdict: amd64 ships the plugin resolving /opt/openvino; other arches neither ship nor advertise it"
# shellcheck source=linux/scripts/06-packaging/check-gpu-runtime.sh
source "${S}/06-packaging/check-gpu-runtime.sh"
_good="GPUR ARCH x86_64
GPUR OVEP_ROOT /usr/local/lib/onnxruntime-ep-openvino
GPUR OVEP_SO /usr/local/lib/onnxruntime-ep-openvino/lib/libonnxruntime_providers_openvino_plugin.so
GPUR OVEP_EXPORTS 2
GPUR OVEP_UNRESOLVED
GPUR OVEP_RUNTIME /opt/openvino/runtime/lib/intel64/libopenvino.so.2026.5.0"
_v="$(accel_openvino_plugin_verdict "${_good}")"
t_assert_eq 0 "$(printf '%s\n' "${_v}" | grep -c -e '^BAD')" "${_v}"
_ovv() { accel_openvino_plugin_verdict "$(printf '%s\n' "${_good}" | sed "$1")"; }
t_assert_contains "$(_ovv 's#^GPUR OVEP_RUNTIME .*#GPUR OVEP_RUNTIME /usr/lib/x86_64-linux-gnu/libopenvino.so.2600#')" "BAD the plugin OpenVINO EP loads libopenvino.so from '/usr/lib/x86_64-linux-gnu/libopenvino.so.2600'"
t_assert_contains "$(_ovv 's#^GPUR OVEP_SO .*#GPUR OVEP_SO <absent>#')" "BAD the plugin OpenVINO EP libonnxruntime_providers_openvino_plugin.so is missing"
t_assert_contains "$(_ovv 's#^GPUR ARCH .*#GPUR ARCH aarch64#')" "BAD a non-amd64 image advertises ORT_OPENVINO_EP_ROOT"
t_assert_contains "$(t_fn_src "${S}/06-packaging/check-gpu-runtime.sh" gpu_runtime_verdict)" 'accel_openvino_plugin_verdict "$1"'

t_case "a provider named *_plugin is an ORT consumer to both guards, a plain provider stays ORT"
_inst() { python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import ort_census_probe as p; print(bool(p.INSTANCE.match(sys.argv[2])))' "${S}/06-packaging" "$1"; }
t_assert_eq False "$(_inst libonnxruntime_providers_openvino_plugin.so)"
t_assert_eq True "$(_inst libonnxruntime_providers_openvino.so)"
# shellcheck source=linux/scripts/03-media/ort-provenance.sh
source "${S}/03-media/ort-provenance.sh"
t_assert_ok _ortg_component_name libonnxruntime_providers_openvino_plugin.so.1.8.1
t_assert_fails _ortg_component_name libonnxruntime_providers_openvino.so

t_summary

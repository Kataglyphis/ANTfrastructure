#!/usr/bin/env bash
# 39-build-spacemit-plugin-ep.sh's pinned archives, ORT shim, library verdict, skip, verify stage, runtime verdict and the image wiring; no download, no compiler, no K3. Not covered: the compile, which the riscv64 media stage runs.
set -u
# test-deps: linux/scripts/03-media/build/onnxruntime/build/spacemit-ep-deps.txt
EP_SCRIPT=39-build-spacemit-plugin-ep.sh
# shellcheck source=linux/scripts/tests/plugin-ep-fixture.sh
source "$(dirname "${BASH_SOURCE[0]}")/plugin-ep-fixture.sh"
IFS=$'\n\t'

# The verified downloader's stand-in: writes the address, so a test sees what would be fetched.
download_verified_file() { printf '%s %s\n' "$1" "$2" > "$3"; }
SHA_A="$(printf 'a%.0s' {1..64})"

t_case "the build sees local archives for the table's names and no address for anything else"
mkdir -p "${_T}/src/cmake"
printf '%s\n' '# Format: name;urls;sha1' 'fmt;https://nexus.bianbu.xyz/fmt-1.tar.gz|https://github.com/x/fmt-1.tar.gz;1111' 'extra;https://github.com/x/extra.zip;2222' > "${_T}/src/cmake/deps.txt"
cp "${_T}/src/cmake/deps.txt" "${_T}/deps.orig"
printf '# a comment\nfmt|%s\n' "${SHA_A}" > "${_T}/table.txt"
SMTEP_DEPS_TABLE="${_T}/table.txt" smtep_seed_deps "${_T}/src" "${_T}/dl" || t_fail "the table's archive was refused"
t_assert_eq "fmt;${_T}/dl/fmt-fmt-1.tar.gz;1111" "$(cat "${_T}/src/cmake/deps.txt")"
t_assert_eq "https://github.com/x/fmt-1.tar.gz ${SHA_A}" "$(cat "${_T}/dl/fmt-fmt-1.tar.gz")" "the public address, not the vendor's mirror"

t_case "an odd checksum, a name the source dropped and an empty table stop the build"
_seed() { cp "${_T}/deps.orig" "${_T}/src/cmake/deps.txt"; printf '%s\n' "$1" > "${_T}/table.txt"; SMTEP_DEPS_TABLE="${_T}/table.txt" smtep_seed_deps "${_T}/src" "${_T}/dl" 2>&1; echo "rc=$?"; }
t_assert_contains "$(_seed 'fmt|short')" "fmt has no 64-hex sha256"
t_assert_contains "$(_seed "gone|${SHA_A}")" "the plugin source no longer names gone"
t_assert_contains "$(_seed '# nothing')" "names no dependency"

t_case "every pin is set, and the table names each archive once"
for k in ORT_SPACEMIT_EP_SOURCE_SHA256 ORT_SPACEMIT_EP_KERNEL_SHA256 SPACEMIT_TOOLCHAIN_SHA256 SPERT_MIMALLOC_LICENSE_SHA256; do t_assert_ok plugin_ep_sha_pin "${k}"; done
_table="${EP%/*}/spacemit-ep-deps.txt"
t_assert_eq "$(grep -vc '^#' "${_table}")" "$(grep -E '^[a-z0-9_]+\|[0-9a-f]{64}$' "${_table}" | cut -d'|' -f1 | sort -u | wc -l)"
t_assert_eq "https://github.com/spacemit-com/toolchain/releases/download/v1.2.4/spacemit-toolchain-linux-glibc-x86_64-v1.2.4.tar.xz" "$(smtep_toolchain_url 1.2.4)"

t_case "the ORT shim puts the C API header directly under include/"
_ort="${_T}/ort-cpu"; mkdir -p "${_ort}/lib" "${_ort}/include/onnxruntime/core/session"
: > "${_ort}/lib/libonnxruntime.so.1.31.1"; ln -s libonnxruntime.so.1.31.1 "${_ort}/lib/libonnxruntime.so.1"; : > "${_ort}/include/onnxruntime/core/session/onnxruntime_c_api.h"
_shim="$(smtep_ort_prefix "${_ort}" "${_T}/shim")"
t_assert_ok test -f "${_shim}/include/onnxruntime_c_api.h"
t_assert_ok test -e "${_shim}/lib/libonnxruntime.so"

t_case "the library verdict wants SpacemiT's core and runtime beside the plugin, a run path of its own folder and nothing foreign"
mkdir -p "${_T}/m"; : > "${_T}/m/ep.so"; : > "${_T}/m/libspacemit_core.so.2"
# <run path> <needed>...: the verdict over a module whose dynamic section says that.
_lib() ( _rp="$1"; shift; _need=("$@"); export SMTEP_ORT_DIR="${_ort}"
  plugin_ep_exports_ok() { :; }
  readelf() { printf ' 0x1d (RUNPATH) Library runpath: [%s]\n' "${_rp}"; printf ' 0x01 (NEEDED) Shared library: [%s]\n' "${_need[@]}"; }
  smtep_verify_library "${_T}/m/ep.so" 2>&1; echo "rc=$?" )
_out="$(_lib '$ORIGIN' libspert.so.1 libc.so.6)"
t_assert_contains "${_out}" "needs libspert.so.1, not staged beside it"; t_assert_contains "${_out}" "libspert.so.1 is missing beside"
: > "${_T}/m/libspert.so.1"
t_assert_eq "rc=0" "$(_lib '$ORIGIN' libspacemit_core.so.2 libspert.so.1 libonnxruntime.so.1 libstdc++.so.6 libc.so.6)"
t_assert_contains "$(_lib /var/tmp/build/lib libspert.so.1)" 'has a run path that is not $ORIGIN alone'
_out="$(_lib '$ORIGIN' libspert.so.1 libfoo.so.3)"
t_assert_contains "${_out}" "needs libfoo.so.3, which is neither the chain, SpacemiT nor the C/C++ runtime"; t_assert_contains "${_out}" "rc=1"

t_case "off riscv64 the build leaves only the empty tree the media merge COPYs"
t_assert_contains "$(SMTEP_OUTPUT_DIR="${_T}/placeholder" TARGET_ARCH=arm64 smtep_build 2>&1)" "Skipping the SpacemiT plugin EP (riscv64 only, target arm64)"
t_assert_eq "" "$(ls -A "${_T}/placeholder")"
t_assert_contains "$(t_fn_src "${EP}" smtep_stage)" 'ort_assert_chain_only spacemit-ep' "G2 runs over the plugin's build inputs"
t_assert_contains "$(t_fn_src "${EP}" smtep_stage)" '[ "${name}" != mp11 ] || cp' "mp11's archive holds no licence text"
t_assert_contains "$(t_fn_src "${EP}" smtep_stage)" 'brings no licence text' "a linked dependency without a licence text stops the stage"

t_case "the verify stage: skipped off riscv64, fatal on riscv64 without the plugin or its runtime"
TARGET_ARCH=amd64 _verify onnxruntime-ep-spacemit "${_T}/placeholder"
t_assert_eq 0 "${_rc}"; t_assert_contains "${_out}" "SKIP [onnxruntime-ep-spacemit]"
TARGET_ARCH=riscv64 _verify onnxruntime-ep-spacemit "${_T}/placeholder"
t_assert_eq 1 "${_rc}"; t_assert_contains "${_out}" "libonnxruntime_ep_spacemit.so"
mkdir -p "${_T}/bin" "${_T}/tree/lib" "${_T}/tree/licenses/mimalloc"
printf '#!/bin/sh\nprintf "   1: 0000 0 FUNC GLOBAL DEFAULT 1 CreateEpFactories@@VERS_1\\n   2: 0000 0 FUNC GLOBAL DEFAULT 1 ReleaseEpFactory@@VERS_1\\n"\n' > "${_T}/bin/readelf"; chmod +x "${_T}/bin/readelf"
for f in lib/libonnxruntime_ep_spacemit.so lib/libspacemit_core.so.2 lib/libspert.so.1 provenance.txt licenses/mimalloc/LICENSE; do printf 'x' > "${_T}/tree/${f}"; done
PATH="${_T}/bin:${PATH}" TARGET_ARCH=riscv64 _verify onnxruntime-ep-spacemit "${_T}/tree"
t_assert_eq 0 "${_rc}" "${_out}"
rm "${_T}/tree/lib/libspert.so.1"
PATH="${_T}/bin:${PATH}" TARGET_ARCH=riscv64 _verify onnxruntime-ep-spacemit "${_T}/tree"
t_assert_eq 1 "${_rc}"; t_assert_contains "${_out}" "SpacemiT's runtime beside the plugin"

t_case "the runtime verdict: riscv64 ships the plugin with its needs met; other arches neither ship nor advertise it"
# shellcheck source=linux/scripts/06-packaging/check-gpu-runtime.sh
source "${TESTS_DIR}/../06-packaging/check-gpu-runtime.sh"
_good="GPUR ARCH riscv64
GPUR SMTEP_ROOT /usr/local/lib/onnxruntime-ep-spacemit
GPUR SMTEP_SO /usr/local/lib/onnxruntime-ep-spacemit/lib/libonnxruntime_ep_spacemit.so
GPUR SMTEP_EXPORTS 2
GPUR SMTEP_UNRESOLVED"
_smtv() { accel_spacemit_plugin_verdict "$(printf '%s\n' "${_good}" | sed "$1")"; }
t_assert_eq 0 "$(_smtv '' | grep -c -e '^BAD')" "$(_smtv '')"
t_assert_contains "$(_smtv 's#^GPUR SMTEP_UNRESOLVED#GPUR SMTEP_UNRESOLVED libspert.so.1#')" "BAD libonnxruntime_ep_spacemit.so cannot resolve: libspert.so.1"
t_assert_contains "$(_smtv 's#^GPUR ARCH .*#GPUR ARCH aarch64#')" "BAD a non-riscv64 image advertises ORT_SPACEMIT_EP_ROOT"
t_assert_contains "$(t_fn_src "${TESTS_DIR}/../06-packaging/check-gpu-runtime.sh" gpu_runtime_verdict)" 'accel_spacemit_plugin_verdict "$1"'

t_case "the image wiring: its own stage, the media merge, the package ENV, the payloads and the census contract"
_image_wiring base spacemit libonnxruntime_ep_spacemit.so ORT_SPACEMIT_EP_ROOT SMT_ON

t_summary

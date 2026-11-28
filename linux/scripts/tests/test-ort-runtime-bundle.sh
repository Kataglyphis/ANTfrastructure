#!/usr/bin/env bash
# Provider staging checks filenames and bytes, not wheel provenance, licenses or GPU execution.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS_DIR}/test-harness.sh"
# shellcheck source=linux/scripts/06-packaging/ort-runtime-bundle.sh
source "${TESTS_DIR}/../06-packaging/ort-runtime-bundle.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
mkdir -p "${work}/ort with spaces" "${work}/ep root/lib"
for file in libonnxruntime.so.1 libonnxruntime_providers_shared.so libonnxruntime_providers_cuda.so; do
  printf '%s\n' "${file}" > "${work}/ort with spaces/${file}"
done
ln -s libonnxruntime.so.1 "${work}/ort with spaces/libonnxruntime.so"
printf 'plugin\n' > "${work}/ep root/lib/libmigraphx-ep.so"
export ORT_AMDGPU_EP_ROOT="${work}/ep root"

t_case "each variant stages only its engine and preserves the source bytes"
for variant in cpu nvidia amd; do
  t_assert_ok stage_ort_runtime "${work}/${variant} output" "${work}/ort with spaces" "${variant}"
  t_assert_ok cmp "${work}/ort with spaces/libonnxruntime.so.1" "${work}/${variant} output/libonnxruntime.so"
  t_assert_fails test -L "${work}/${variant} output/libonnxruntime.so"
done
t_assert_fails test -e "${work}/cpu output/libonnxruntime_providers_shared.so"
t_assert_ok cmp "${work}/ort with spaces/libonnxruntime_providers_cuda.so" "${work}/nvidia output/libonnxruntime_providers_cuda.so"
t_assert_fails test -e "${work}/nvidia output/libmigraphx-ep.so"
t_assert_ok cmp "${work}/ep root/lib/libmigraphx-ep.so" "${work}/amd output/libmigraphx-ep.so"
t_assert_fails test -e "${work}/amd output/libonnxruntime_providers_cuda.so"
t_assert_fails compgen -G "${work}/amd output/libonnxruntime_providers_*"

t_case "the AMD module comes from ORT_AMDGPU_EP_ROOT, the image's plugin prefix by default"
t_assert_eq "${work}/ep root/lib" "$(ort_amdgpu_ep_dir)"
t_assert_eq "/usr/local/lib/onnxruntime-ep-amdgpu/lib" "$(ORT_AMDGPU_EP_ROOT='' ort_amdgpu_ep_dir)"
t_assert_eq "/x/capi/libmigraphx-ep.so" "$(ort_python_provider_file /x/capi migraphx)"
t_assert_eq "/x/capi/libonnxruntime_providers_cuda.so" "$(ort_python_provider_file /x/capi cuda)"
t_assert_fails ort_python_provider_file /x/capi tensorrt

t_case "missing engines and invalid variants fail before modifying the destination"
mkdir "${work}/existing"
printf 'keep\n' > "${work}/existing/libonnxruntime.so"
rm "${work}/ort with spaces/libonnxruntime_providers_cuda.so"
t_assert_fails stage_ort_runtime "${work}/existing" "${work}/ort with spaces" nvidia
t_assert_eq "keep" "$(cat "${work}/existing/libonnxruntime.so")" "preflight does not overwrite existing output"
t_assert_fails stage_ort_runtime "${work}/unknown" "${work}/ort with spaces" invalid
t_assert_fails test -e "${work}/unknown"
t_assert_contains "$(ORT_AMDGPU_EP_ROOT="${work}/nowhere" stage_ort_runtime "${work}/no plugin" "${work}/ort with spaces" amd 2>&1)" "ORT amd variant requires ${work}/nowhere/lib/libmigraphx-ep.so"
t_assert_fails test -e "${work}/no plugin"

t_case "the plugin's core is the chain core byte for byte, and never replaces a file the wheel ships"
mkdir -p "${work}/chain/lib" "${work}/capi"
printf 'chain core\n' > "${work}/chain/lib/libonnxruntime.so.1"
export ONNXRUNTIME_OUTPUT_DIR="${work}/chain"
t_assert_eq "${work}/chain/lib/libonnxruntime.so.1" "$(ort_chain_core_file)"
t_assert_eq "/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1" "$(ONNXRUNTIME_OUTPUT_DIR='' ort_chain_core_file)" "the image's CPU prefix by default"
t_assert_ok ort_stage_plugin_core "${work}/capi"
t_assert_eq "$(sha256sum < "${work}/chain/lib/libonnxruntime.so.1")" "$(sha256sum < "${work}/capi/libonnxruntime.so.1")" "the copy's sha256 is the chain's"
t_assert_contains "$(ort_stage_plugin_core "${work}/capi" 2>&1)" "refusing to replace ${work}/capi/libonnxruntime.so.1"
printf 'wheel core\n' > "${work}/capi/libonnxruntime.so.1"
t_assert_fails ort_stage_plugin_core "${work}/capi"
t_assert_eq "wheel core" "$(cat "${work}/capi/libonnxruntime.so.1")" "a file already there keeps its bytes"
t_assert_contains "$(ort_assert_plugin_core "${work}/capi/libonnxruntime.so.1" 2>&1)" "is not the chain's ${work}/chain/lib/libonnxruntime.so.1: sha256"
rm "${work}/capi/libonnxruntime.so.1"
if t_posix_symlinks; then
  ln -s "${work}/chain/lib/libonnxruntime.so.1" "${work}/capi/libonnxruntime.so.1"
  t_assert_contains "$(ort_assert_plugin_core "${work}/capi/libonnxruntime.so.1" 2>&1)" "missing or linked plugin MIGraphX EP core"
  rm "${work}/capi/libonnxruntime.so.1"
fi
t_assert_contains "$(ONNXRUNTIME_OUTPUT_DIR="${work}/nowhere" ort_stage_plugin_core "${work}/capi" 2>&1)" "nowhere/lib/libonnxruntime.so.1"
t_assert_fails test -e "${work}/capi/libonnxruntime.so.1"

t_case "the wheel proof takes the wheel's core alone; the plugin's core beside it is the chain's"
mkdir -p "${work}/site" "${work}/proof"
printf 'wheel core\n' > "${work}/site/libonnxruntime.so.1.31.1"
cp "${work}/chain/lib/libonnxruntime.so.1" "${work}/site/libonnxruntime.so.1"
python3() { printf '%s\n' "$@" > "${work}/wheel-proof-args"; }
t_assert_ok _ort_validate_python_provider_wheel "${work}/site" migraphx "${work}/wheels" "${work}/proof"
t_assert_ok grep -qx -e "${work}/site/libonnxruntime.so.1.31.1" "${work}/wheel-proof-args"
t_assert_fails grep -qx -e "${work}/site/libonnxruntime.so.1" "${work}/wheel-proof-args"
t_assert_contains "$(_ort_validate_python_provider_wheel "${work}/site" cuda "${work}/wheels" "${work}/proof" 2>&1)" "expected one Python ORT core, found 2"
unset -f python3

plugin_root="${work}/plugin root"
notices="${work}/bundle/licenses/onnxruntime-ep-qnn"
plugin_fixture() {
  rm -rf "${plugin_root}" "${work}/bundle"
  mkdir -p "${plugin_root}/lib" "${plugin_root}/licenses/onnxruntime-qnn/LICENSES" "${plugin_root}/licenses/qairt"
  printf 'module\n' > "${plugin_root}/lib/libonnxruntime_providers_qnn.so"
  printf 'plugin licence\n' > "${plugin_root}/licenses/onnxruntime-qnn/LICENSE"
  printf 'transitive text\n' > "${plugin_root}/licenses/onnxruntime-qnn/LICENSES/MIT.txt"
  printf 'backend licence\n' > "${plugin_root}/licenses/qairt/LICENSE.txt"
  printf 'onnxruntime-ep-qnn fixture\n' > "${plugin_root}/provenance.txt"
}
staged_fixture() {
  plugin_fixture || return
  stage_plugin_ep_notices "${plugin_root}" "${notices}"
}
verify_notices() { verify_plugin_ep_notices "${plugin_root}" "${notices}"; }
# <expected text> <prepare...>: the change refuses the staged tree with that reason.
refuses_staged() {
  local want="$1"
  shift
  t_assert_ok staged_fixture
  "$@"
  t_assert_contains "$(verify_notices 2>&1)" "${want}"
  t_assert_fails verify_notices
}

t_case "a plugin root's licence texts and provenance stage in the root's own layout, byte for byte"
plugin_fixture
t_assert_ok stage_plugin_ep_notices "${plugin_root}" "${notices}"
t_assert_ok cmp "${plugin_root}/provenance.txt" "${notices}/provenance.txt"
t_assert_ok cmp "${plugin_root}/licenses/onnxruntime-qnn/LICENSES/MIT.txt" "${notices}/licenses/onnxruntime-qnn/LICENSES/MIT.txt"
t_assert_ok cmp "${plugin_root}/licenses/qairt/LICENSE.txt" "${notices}/licenses/qairt/LICENSE.txt"
t_assert_fails test -e "${notices}/lib"
t_assert_ok verify_notices
t_assert_eq "${work}/ep root" "$(ort_amdgpu_ep_root)"
t_assert_eq "/usr/local/lib/onnxruntime-ep-amdgpu" "$(ORT_AMDGPU_EP_ROOT='' ort_amdgpu_ep_root)" "an empty root is the image's prefix"

# <fault> <expected text>: the root refuses with that reason, and no notice directory appears.
refuses_root() {
  plugin_fixture
  case "$1" in
    no-texts) rm -r "${plugin_root}/licenses" ;;
    empty-texts) find "${plugin_root}/licenses" -type f -delete ;;
    linked-texts) mv "${plugin_root}/licenses" "${work}/texts elsewhere"; ln -s "${work}/texts elsewhere" "${plugin_root}/licenses" ;;
    link-inside) ln -s LICENSE "${plugin_root}/licenses/onnxruntime-qnn/COPYING" ;;
    no-provenance) rm "${plugin_root}/provenance.txt" ;;
    empty-provenance) : > "${plugin_root}/provenance.txt" ;;
    linked-provenance) mv "${plugin_root}/provenance.txt" "${plugin_root}/provenance.real"; ln -s provenance.real "${plugin_root}/provenance.txt" ;;
    dir-provenance) rm "${plugin_root}/provenance.txt"; mkdir -p "${plugin_root}/provenance.txt/x" ;;
  esac
  t_assert_contains "$(stage_plugin_ep_notices "${plugin_root}" "${notices}" 2>&1)" "$2"
  t_assert_fails stage_plugin_ep_notices "${plugin_root}" "${notices}"
  t_assert_fails test -e "${notices}"
  rm -rf "${work}/texts elsewhere"
}

t_case "a root without real licence texts or provenance refuses before anything is written"
refuses_root no-texts "no plugin licence texts directory: ${plugin_root}/licenses"
refuses_root empty-texts "no plugin licence text in ${plugin_root}/licenses"
for fault in no-provenance empty-provenance dir-provenance; do
  refuses_root "${fault}" "missing, empty or linked plugin provenance: ${plugin_root}/provenance.txt"
done
if t_posix_symlinks; then
  refuses_root linked-texts "a plugin licence text is a link or special file: ${plugin_root}/licenses"
  refuses_root link-inside "a plugin licence text is a link or special file: ${plugin_root}/licenses/onnxruntime-qnn/COPYING"
  refuses_root linked-provenance "missing, empty or linked plugin provenance: ${plugin_root}/provenance.txt"
fi

t_case "an existing notice directory or link is never reused"
plugin_fixture
mkdir -p "${notices}"
printf 'keep\n' > "${notices}/README"
t_assert_contains "$(stage_plugin_ep_notices "${plugin_root}" "${notices}" 2>&1)" "refusing to replace ${notices}"
t_assert_fails test -e "${notices}/licenses"
t_assert_eq "keep" "$(cat "${notices}/README")"
rm -r "${notices}"
if t_posix_symlinks; then
  ln -s "${work}/absent notices" "${notices}"
  t_assert_contains "$(stage_plugin_ep_notices "${plugin_root}" "${notices}" 2>&1)" "refusing to replace ${notices}"
  t_assert_fails test -e "${work}/absent notices"
fi

t_case "a changed, missing, extra or linked packaged text refuses"
refuses_staged "${notices}/licenses is not the plugin root's" eval 'printf changed > "${notices}/licenses/qairt/LICENSE.txt"'
refuses_staged "${notices}/licenses is not the plugin root's" rm "${notices}/licenses/onnxruntime-qnn/LICENSES/MIT.txt"
refuses_staged "${notices}/licenses is not the plugin root's" eval 'printf extra > "${notices}/licenses/qairt/NOTICE"'
if t_posix_symlinks; then
  refuses_staged "${notices}/licenses is not the plugin root's" eval 'mv "${notices}/licenses/qairt/LICENSE.txt" "${work}/same text"; ln -s "${work}/same text" "${notices}/licenses/qairt/LICENSE.txt"'
fi

t_case "a changed, linked or missing packaged provenance, an extra entry and a linked directory refuse"
refuses_staged "${notices}/provenance.txt is not the plugin root's" eval 'printf changed > "${notices}/provenance.txt"'
refuses_staged "missing or linked plugin provenance: ${notices}/provenance.txt" rm "${notices}/provenance.txt"
refuses_staged "unexpected entry beside the plugin notices: ${notices}/lib" mkdir "${notices}/lib"
if t_posix_symlinks; then
  refuses_staged "missing or linked plugin provenance: ${notices}/provenance.txt" eval 'rm "${notices}/provenance.txt"; ln -s "${plugin_root}/provenance.txt" "${notices}/provenance.txt"'
  refuses_staged "missing or linked plugin notice directory: ${notices}" eval 'rm -r "${notices}/licenses"; ln -s "${plugin_root}/licenses" "${notices}/licenses"'
  refuses_staged "missing or linked plugin notice directory: ${notices}" eval 'mv "${notices}" "${work}/real notices"; ln -s "${work}/real notices" "${notices}"'
fi
rm -rf "${work}/real notices" "${work}/same text"
plugin_fixture
t_assert_contains "$(verify_notices 2>&1)" "missing or linked plugin notice directory: ${notices}"
t_assert_ok staged_fixture
rm "${plugin_root}/provenance.txt"
t_assert_contains "$(verify_notices 2>&1)" "missing, empty or linked plugin provenance: ${plugin_root}/provenance.txt"

t_case "a find that cannot read the notice directory proves nothing"
t_assert_ok staged_fixture
find() { case " $* " in *" -mindepth "*) return 2 ;; *) command find "$@" ;; esac; }
t_assert_fails verify_notices
unset -f find

# <fault>: one stage under that injected failure, in a subshell so the stub ends with it.
stage_with_fault() (
  plugin_fixture
  case "$1" in
    mkdir) mkdir() { return 43; } ;;
    texts) cp() { case "$3" in */licenses) return 44 ;; *) command cp "$@" ;; esac; } ;;
    provenance) cp() { case "$3" in */provenance.txt) return 45 ;; *) command cp "$@" ;; esac; } ;;
    unproved) cp() { :; } ;;
  esac
  stage_plugin_ep_notices "${plugin_root}" "${notices}"
)
t_case "a failed or silent copy fails the stage with its own status, under a conditional caller too"
t_assert_rc 43 stage_with_fault mkdir
t_assert_rc 44 stage_with_fault texts
t_assert_rc 45 stage_with_fault provenance
t_assert_rc 1 stage_with_fault unproved

t_case "the helper is also callable as a script"
t_assert_ok bash "${TESTS_DIR}/../06-packaging/ort-runtime-bundle.sh" "${work}/script" "${work}/ort with spaces" amd
t_assert_ok cmp "${work}/ep root/lib/libmigraphx-ep.so" "${work}/script/libmigraphx-ep.so"
t_summary

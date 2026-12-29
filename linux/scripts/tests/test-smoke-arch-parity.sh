#!/usr/bin/env bash
# smoke-common.sh's fallback arch maps must agree with 01-core's, or in-image smokes silently return 1.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/06-packaging/*.sh

SMOKE_COMMON="${TESTS_DIR}/../06-packaging/smoke-common.sh"
CORE="${TESTS_DIR}/../01-core"

# A clean bash has no 01-core functions, which forces smoke-common's fallback branch.
_fallback() {
  bash -c "source '${SMOKE_COMMON}' 2>/dev/null; $1" 2>/dev/null
}

# Canonical values from the real modules in THIS shell.
source "${CORE}/platform.sh"
source "${CORE}/arch-mapping.sh"

for _arch in amd64 arm64 riscv64; do
  t_case "uname-name parity for ${_arch}"
  t_assert_eq "$(arch_uname_name_for "${_arch}")" \
              "$(_fallback "smoke_uname_name ${_arch}")" \
              "smoke-common fallback diverged from platform.sh"

  t_case "ELF-machine parity for ${_arch}"
  # smoke_elf_machine_grep is a grep pattern, so parity means it matches the full readelf string.
  t_assert_contains "$(arch_to_elf_machine "${_arch}")" \
              "$(_fallback "smoke_elf_machine_grep ${_arch}")" \
              "smoke-common grep pattern no longer matches the canonical ELF machine string"
done

t_case "host-arch normalization parity"
for _m in x86_64 aarch64 riscv64; do
  t_assert_eq "$(arch_normalize "${_m}")" "$(_fallback "smoke_host_arch ${_m}")"
done

t_case "smoke_arch_words splits under strict IFS (the historical bug class)"
_count="$(_fallback "IFS=\$'\n\t'; set -- \$(smoke_arch_words 'amd64,arm64,riscv64'); echo \$#")"
t_assert_eq "3" "${_count}" "comma list must yield 3 words under IFS=\$'\\n\\t'"

t_case "arch_list_to_words splits under strict IFS too"
_count="$(bash -c "source '${CORE}/platform.sh'; source '${CORE}/build-helpers.sh'; IFS=\$'\n\t'; set -- \$(arch_list_to_words 'amd64,arm64,riscv64'); echo \$#" 2>/dev/null)"
t_assert_eq "3" "${_count}" "the 16 latent for-loop sites are safe only if this splits"


# ARCH-PARITY table lint; its scope: docs/cross-build-verification.md § In-image smoke tests (need a built image, not part of preflight)

RT_SMOKE="${TESTS_DIR}/../06-packaging/smoke-runtime-image.sh"

# The script minus its last line (`main "$@"`), beside every sibling it sources, loads without running.
_RT_SANDBOX="$(mktemp -d)"
trap 'rm -rf "${_RT_SANDBOX}"' EXIT
sed '$d' "${RT_SMOKE}" > "${_RT_SANDBOX}/rt.sh"
_rt_siblings() { sed -n 's/^source "${\(_SCRIPT_DIR\|BASH_SOURCE\[0\]%\/\*\)}\/\([^"]*\)"$/\2/p' "$1"; }
# A sibling may source one of its own.
_rt_copy() {
  local dep
  for dep in $(_rt_siblings "$1"); do
    [ ! -e "${_RT_SANDBOX}/${dep}" ] || continue
    cp "${TESTS_DIR}/../06-packaging/${dep}" "${_RT_SANDBOX}/"
    _rt_copy "${_RT_SANDBOX}/${dep}"
  done
}
_RT_DEPS="$(_rt_siblings "${RT_SMOKE}")"
_rt_copy "${RT_SMOKE}"
_rt_table() {
  bash -c "source '${_RT_SANDBOX}/rt.sh' >/dev/null 2>&1; $1"
}

t_case "the sandbox loads: rt.sh and every sibling it sources"
# rt.sh runs under set -e, so one missing sibling empties every case below.
t_assert_contains "${_RT_DEPS}" "smoke-common.sh" "the source-line scan found the siblings"
t_assert_eq "loaded" "$(_rt_table 'echo loaded')" "the sandboxed script must source cleanly"
t_assert_rc 0 test -s "${_RT_SANDBOX}/check-ort-selection.sh"

t_case "the sandbox trick still holds: main() is invoked on the LAST line"
# With a trailer after it, `sed '$d'` would leave main() to run in every case.
t_assert_eq 'main "$@"' "$(tail -1 "${RT_SMOKE}")"

t_case "parity table lists both prefixes and wheels"
t_assert_contains "$(_rt_table 'printf "%s" "${_PARITY_PREFIXES}"')" "cmake"
t_assert_contains "$(_rt_table 'printf "%s" "${_PARITY_WHEELS}"')" "onnxruntime_genai"

t_case "an amd64 :latest without the Android stack holds ARCH-PARITY"
# The prefixes that image shipped; android and android-sdk are in :latest-android since CON342.
_0bdd_pfx="OrchestrANT cmake ffmpeg flet-client flutter gcc gstreamer libcamera opencv5 python scripts venv vulkan"
_0bdd_whl="$(_rt_table 'printf "%s\n" ${_PARITY_WHEELS}')"
_0bdd_out="$(_rt_table "FAILURES=0; _parity_presence_verdicts amd64 \"\$(printf '%s\n' ${_0bdd_pfx})\" \"${_0bdd_whl}\" 2>&1; echo FAILURES=\${FAILURES}")"
t_assert_contains "${_0bdd_out}" "FAILURES=0" "no Android prefix is asserted on :latest"

t_case "an image without Flutter or Flet's client fails ARCH-PARITY on every arch"
for _arch in amd64 arm64 riscv64; do
  _0bdd_out="$(_rt_table "FAILURES=0; _parity_presence_verdicts ${_arch} \"\$(printf '%s\n' ${_0bdd_pfx/flet-client flutter /})\" \"${_0bdd_whl}\" 2>&1")"
  t_assert_contains "${_0bdd_out}" "ARCH-PARITY: flutter missing on ${_arch}"
  t_assert_contains "${_0bdd_out}" "ARCH-PARITY: flet-client missing on ${_arch}"
done

t_case "every prefix :latest stopped asserting is asserted by the Android add-on's smoke"
_addon_pfx="$(sed -n 's/^_ANDROID_ADDON_PREFIXES="\(.*\)"$/\1/p' "${TESTS_DIR}/../06-packaging/smoke-android-image.sh")"
t_assert_eq "android android-sdk" "${_addon_pfx}" "the add-on owns both Android prefixes"
for _p in ${_addon_pfx}; do
  t_assert_fails grep -qw -e "${_p}" <<< "$(_rt_table 'printf "%s" "${_PARITY_PREFIXES}"')"
done

t_case "every documented exemption names a component the table actually tracks"
# Scoped to _parity_exempt: other <arch>:<name>) tables in the file track other things.
_tracked="$(_rt_table 'printf "%s %s" "${_PARITY_PREFIXES}" "${_PARITY_WHEELS}"')"
_orphans=""
while IFS= read -r _arm; do
  _comp="${_arm#*:}"
  case " ${_tracked} " in
    *" ${_comp} "*) ;;
    *) _orphans="${_orphans} ${_arm}" ;;
  esac
done < <(t_fn_src "${RT_SMOKE}" _parity_exempt \
         | sed -n 's/^[[:space:]]*\(amd64\|arm64\|riscv64\):\([A-Za-z0-9_.+-]*\)).*/\1:\2/p' \
         | grep -v ':libgst')
t_assert_eq "" "${_orphans}" "exemption(s) for components the parity table does not track (dead entries)"

t_case "_parity_exempt only exempts what it documents"
t_assert_ok   _rt_table '_parity_exempt riscv64 cmake'
t_assert_ok   _rt_table '_parity_exempt riscv64 iree_base_compiler'
# GEN1: the exemption is gone and must STAY gone. docs/gen1-riscv64-genai.md
t_assert_fails _rt_table '_parity_exempt riscv64 onnxruntime_genai'
t_assert_fails _rt_table '_parity_exempt amd64 cmake'
t_assert_fails _rt_table '_parity_exempt riscv64 ffmpeg'

t_case "every shipped arch has a declared onnxruntime flavour"
for _arch in amd64 arm64 riscv64; do
  t_assert_contains "$(_rt_table "_parity_ort_flavor ${_arch}")" "onnxruntime_"
done

t_case "a GPU image expects the CUDA onnxruntime on every arch"
# The flavour depends on the GPU switch, not only the arch.
for _arch in amd64 arm64; do
  t_assert_eq onnxruntime_gpu "$(_rt_table "_parity_ort_flavor ${_arch} true")" "GPU ${_arch}"
done
t_assert_eq onnxruntime_webgpu "$(_rt_table "_parity_ort_flavor arm64 false")" "a CPU arm64 image is unchanged"
t_assert_eq onnxruntime_dnnl "$(_rt_table "_parity_ort_flavor amd64")" "and so is an image that says nothing"
t_assert_eq onnxruntime_dnnl "$(_rt_table "_parity_ort_flavor amd64 false")" \
  "the rocm image ships the CPU build; its MIGraphX EP is the plugin, not an ORT flavour"
t_assert_contains "$(t_fn_src "${RT_SMOKE}" check_arch_parity)" 'printf "AMD %s\n" "${ENABLE_AMD:-false}"' \
  "the probe reports ENABLE_AMD, which the table needs"
t_assert_contains "$(t_fn_src "${RT_SMOKE}" check_arch_parity)" 'printf "NVIDIA %s\n" "${ENABLE_NVIDIA:-false}"' \
  "the in-image probe reports the image's own ENABLE_NVIDIA"

t_case "the gtk4 arm64 load failure is documented, and only for arm64"
t_assert_fails _rt_table '_parity_gst_plugin_known arm64 libgstgtk4.so'
t_assert_fails _rt_table '_parity_gst_plugin_known amd64 libgstgtk4.so'
t_assert_fails _rt_table '_parity_gst_plugin_known arm64 libgstcoreelements.so'

t_case "NVIDIA's gst plugins are documented per arch: they need the driver's libcuda.so.1, injected on a GPU host"
for _p in libgstnvunixfd.so libgstnvvideo4linux2.so libgstnvvideoconvert.so libgstnvvideosinks.so; do
  t_assert_eq 0 "$(_rt_table "_parity_gst_plugin_known amd64 ${_p}; echo \$?")" "amd64 ${_p}"
done
t_assert_eq 0 "$(_rt_table '_parity_gst_plugin_known arm64 libgstnvvideoconvert.so; echo $?')" "arm64 ships nvvideoconvert only (no NVDEC, no sinks, no unixfd on the SBSA route)"
t_assert_fails _rt_table '_parity_gst_plugin_known arm64 libgstnvvideo4linux2.so'

# Generated ONNX fixture: all three exit paths, against stub numpy/onnxruntime

# Sourced in a subshell: smoke-common.sh's `set -e` would abort the suite on the first failing assertion.
_ONNX_PY="${_RT_SANDBOX}/onnx_fixture.py"
bash -c "source '${TESTS_DIR}/../06-packaging/smoke-common.sh'; smoke_minimal_onnx_py" \
  > "${_ONNX_PY}"

_STUB="${_RT_SANDBOX}/stubs"
mkdir -p "${_STUB}"
cat > "${_STUB}/numpy.py" <<'PY'
float32 = "float32"
class _Arr:
    def __init__(self, v): self.v = v
    def tolist(self): return self.v
def array(v, dtype=None): return _Arr(v)
PY
cat > "${_STUB}/onnxruntime.py" <<'PY'
import os
__version__ = "stub"
def get_available_providers(): return ["StubEP"]
class InferenceSession:
    def __init__(self, model, providers=None):
        assert model and len(model) > 50, "empty/short model reached the session"
        p = os.environ.get("ONNX_STUB_MODEL")
        if p:
            with open(p, "wb") as f:
                f.write(model)
    def get_providers(self): return ["StubEP"]
    def run(self, outputs, feeds):
        import numpy
        if os.environ.get("ONNX_STUB_ANSWER") == "wrong":
            return [numpy.array([[0.0, 0.0, 0.0, 0.0]])]
        return [numpy.array([[11.0, 22.0, 33.0, 44.0]])]
PY

t_case "smoke_minimal_onnx_py emits a program that RUNS a session (not a skip)"
t_assert_ok python3 -m py_compile "${_ONNX_PY}"
_model="${_STUB}/model.onnx"
_out="$(ONNX_STUB_MODEL="${_model}" PYTHONPATH="${_STUB}" python3 "${_ONNX_PY}" 2>&1)"; _rc=$?
t_assert_eq "0" "${_rc}" "the fixture must reach InferenceSession.run: ${_out}"
t_assert_contains "${_out}" "ONNX-EP OK"
t_assert_contains "${_out}" "StubEP"

t_case "the emitted model is a real ONNX graph, not a placeholder"
t_assert_ok test -s "${_model}"
t_assert_ok grep -aq "Add" "${_model}"        # the op type reached the session
for _tensor in X Y Z; do
  t_assert_ok grep -aq "${_tensor}" "${_model}"
done

t_case "a wrong inference result FAILS (the assert has teeth)"
_out="$(ONNX_STUB_MODEL="${_model}" ONNX_STUB_ANSWER=wrong PYTHONPATH="${_STUB}" \
        python3 "${_ONNX_PY}" 2>&1)"; _rc=$?
t_assert_eq "1" "${_rc}" "a bad result must exit 1, not pass"
t_assert_contains "${_out}" "ONNX-EP FAIL"

t_case "no onnxruntime -> exit 3 (skip), never a crash or a false pass"
# -S: no site-packages, so a python that HAS onnxruntime (the image's venv) cannot find it either.
_out="$(PYTHONPATH="/nonexistent" python3 -S "${_ONNX_PY}" 2>&1)"; _rc=$?
t_assert_eq "3" "${_rc}" "the skip path must be a clean 3: ${_out}"
t_assert_contains "${_out}" "ONNX-EP SKIP"

# ONNX-EP sentinel: an env var that never arrives makes `python -` run an empty program and exit 0
_EP="${_RT_SANDBOX}/ep"
mkdir -p "${_EP}/venv/bin"
cat > "${_EP}/venv/bin/python" <<EOF
#!/bin/sh
exec env PYTHONPATH="${_STUB}" python3 "\$@"
EOF
chmod +x "${_EP}/venv/bin/python"
# The stub refuses a truncated model, so a few stray bytes cannot fake a run.


# $1 = mutation: none | blank-emitter | drop-env | no-guard-drop-env
_ep_drive() {
  bash -c '
S="$1"; EP="$2"; STUB="$3"; MUT="$4"
source "${S}/rt.sh" >/dev/null 2>&1
_rt_run() {
  local -a envs=()
  while [ "${1:-}" = "-e" ]; do
    case "${MUT}" in *drop-env*) ;; *) envs+=("$2") ;; esac
    shift 2
  done
  local prog="$*"; prog="${prog#bash -lc }"
  prog="${prog//\/opt\/venv\/bin\/python/${EP}/venv/bin/python}"
  case "${MUT}" in
    no-guard*) prog="$(printf "%s" "${prog}" | sed "/^if \[ -z /,/^fi$/d")" ;;
  esac
  env "${envs[@]+"${envs[@]}"}" bash -lc "${prog}"
}
if [ "${MUT}" = "blank-emitter" ]; then smoke_minimal_onnx_py() { :; }; fi
FAILURES=0
check_onnx_execution_provider "sandbox-image" "amd64" 2>&1
echo "FAILURES=${FAILURES}"
' _ "${_RT_SANDBOX}" "${_EP}" "${_STUB}" "$1"
}

t_case "ONNX-EP check passes only on a real run (baseline: the program arrives)"
_ep_out="$(_ep_drive none)"
t_assert_contains "${_ep_out}" "FAILURES=0"
t_assert_contains "${_ep_out}" "ONNX-EP OK:"
t_assert_contains "${_ep_out}" "StubEP"

t_case "a silent emitter turns the check RED (mutation: smoke_minimal_onnx_py prints nothing)"
_ep_out="$(_ep_drive blank-emitter)"
t_assert_contains "${_ep_out}" "FAILURES=1"

t_case "an env var that never crosses the boundary turns the check RED"
_ep_out="$(_ep_drive drop-env)"
t_assert_contains "${_ep_out}" "FAILURES=1"

t_case "with the in-image guard ALSO removed, the OUTPUT sentinel is what fails it"
# `printf "" | python -` exits 0, so only the missing ONNX-EP token can catch it.
_ep_out="$(_ep_drive no-guard-drop-env)"
t_assert_contains "${_ep_out}" "FAILURES=1"
t_assert_contains "${_ep_out}" "NO ONNX-EP sentinel"

t_case "and the emitter is intact — the mutations live only in the harness"
t_assert_contains "$(bash -c "source '${TESTS_DIR}/../06-packaging/smoke-common.sh'; smoke_minimal_onnx_py")" \
  "ONNX-EP OK:"

# check_default_entrypoint_boot must not self-disable: inspect_image_config turns every error into ""
_boot_drive() {
  bash -c '
S="$1"; CMDJSON="$2"
source "${S}/rt.sh" >/dev/null 2>&1
inspect_image_config() { printf "%s" "${CMDJSON}"; }
NERDCTL_BIN="${S}/fake-nerdctl"
FAILURES=0
check_default_entrypoint_boot "sandbox-image" "amd64" 2>&1
echo "FAILURES=${FAILURES}"
' _ "${_RT_SANDBOX}" "$1"
}
cat > "${_RT_SANDBOX}/fake-nerdctl" <<'SH'
#!/usr/bin/env bash
# Only the boot probe's `run --rm -i <image>` shape is used: execute the piped
# script with the env the entrypoint is supposed to have exported.
# The shapes matter, not just set-ness: the multiarch plugin dir and VK_ADD_LAYER_PATH
# are what only the entrypoint's sourcing adds, and the gate checks for them; /fake/gst
# would answer "set" with the sourcing gone (Backlog XQ). Every Vulkan variable stays on
# /opt/vulkan/active (CON48).
exec env GST_PLUGIN_PATH=/opt/gstreamer/lib/x86_64-linux-gnu/gstreamer-1.0 \
         VULKAN_SDK=/opt/vulkan/active \
         VK_ADD_LAYER_PATH=/opt/vulkan/active/share/vulkan/explicit_layer.d bash -s
SH
chmod +x "${_RT_SANDBOX}/fake-nerdctl"

t_case "an inspect failure FAILS the boot check instead of skipping it"
_boot_out="$(_boot_drive "")"
t_assert_contains "${_boot_out}" "FAILURES=1"
t_assert_contains "${_boot_out}" "could not read Config.Cmd"

t_case 'CMD ["bash","-l"] still runs the probe (only the FIRST word is matched)'
_boot_out="$(_boot_drive "CMDOK bash -l")"
t_assert_contains "${_boot_out}" "FAILURES=0"
t_assert_contains "${_boot_out}" "exit status propagated"

t_case "the shipped CMD [/bin/bash] runs the probe"
_boot_out="$(_boot_drive "CMDOK /bin/bash")"
t_assert_contains "${_boot_out}" "FAILURES=0"

t_case "a non-shell CMD FAILS loudly rather than disabling the probe"
_boot_out="$(_boot_drive "CMDOK /opt/venv/bin/python app.py")"
t_assert_contains "${_boot_out}" "FAILURES=1"

# GStreamer: the headline is the raw failure-line count, never the smaller unique-basename count
_gst_drive() {
  bash -c '
S="$1"; SCAN="$2"
source "${S}/rt.sh" >/dev/null 2>&1
# The shipped list is empty (CON41); a fixture entry keeps the exception machinery under test.
_PARITY_GST_KNOWN_BROKEN="arm64:libgstgtk4.so"
if [ "${SCAN}" = LARGE_DONE ]; then printf -v SCAN "GST_SCAN_DONE\nWAYLAND yes\n%2097152s" ""; fi
if [ "${SCAN}" = LARGE_ABSENT ]; then printf -v SCAN "GST_SCAN_ABSENT\n%2097152s" ""; fi
# The blacklist probe reads the same stub; an empty blacklist keeps these cases about the scanner.
_rt_run() { printf "%s\nGST_BLACKLIST_DONE\n" "${SCAN}"; }
FAILURES=0
check_gstreamer_plugin_health "sandbox-image" "arm64" 2>&1
echo "FAILURES=${FAILURES}"
' _ "${_RT_SANDBOX}" "$1"
}
# One basename from two plugin dirs, plus a line naming no libgst*.so at all.
_GST_SCAN='(gst-plugin-scanner:9): GStreamer-WARNING **: Failed to load plugin '"'"'/opt/gstreamer/lib/gstreamer-1.0/libgstgtk4.so'"'"': libgtk-4.so.1: undefined symbol: vkCreateWaylandSurfaceKHR
(gst-plugin-scanner:9): GStreamer-WARNING **: Failed to load plugin '"'"'/usr/lib/aarch64-linux-gnu/gstreamer-1.0/libgstgtk4.so'"'"': libgtk-4.so.1: undefined symbol: vkCreateWaylandSurfaceKHR
(gst-plugin-scanner:9): GStreamer-WARNING **: Failed to load plugin '"'"'/opt/gstreamer/lib/gstreamer-1.0/oddly-named-plugin'"'"': cannot open shared object file
GST_SCAN_DONE'

t_case "the headline count stays the RAW failure-line count, not the unique-basename count"
_gst_out="$(_gst_drive "${_GST_SCAN}")"
t_assert_contains "${_gst_out}" "cannot load: 3 (non-fatal)"

t_case "the classification detail is reported on its own, clearly labelled, denominator"
t_assert_contains "${_gst_out}" "1 documented, 0 undocumented"
t_assert_contains "${_gst_out}" "1 failure line(s) name no libgst*.so"

t_case "plugin health is WARN-only: a documented failure never fails the smoke"
t_assert_contains "${_gst_out}" "FAILURES=0"

t_case "a scan that never completed reports UNKNOWN, not a healthy 0"
# A healthy image's scan is empty too, so only the completion stamp distinguishes them.
_gst_out="$(_gst_drive "")"
t_assert_contains "${_gst_out}" "UNKNOWN, not 0"
t_assert_ok test -z "$(printf '%s\n' "${_gst_out}" | grep -F 'cannot load: 0' || true)"

t_case "a completion stamp survives a long scanner transcript after it"
# A grep -q pipe can close before printf finishes, turning a completed scan into UNKNOWN.
_gst_out="$(_gst_drive LARGE_DONE)"
t_assert_contains "${_gst_out}" "cannot load: 0 (non-fatal)"
t_assert_contains "${_gst_out}" "FAILURES=0"
t_assert_fails grep -Fq 'UNKNOWN, not 0' <<< "${_gst_out}"

t_case "an absent-tool stamp survives a long scanner transcript after it"
_gst_out="$(_gst_drive LARGE_ABSENT)"
t_assert_contains "${_gst_out}" "gst-inspect-1.0 is not on PATH"
t_assert_contains "${_gst_out}" "FAILURES=0"

# gtk4: the arm64 exception follows whether the loader exports vkCreateWaylandSurfaceKHR (WAYLAND rides in the stub text)
_GST_CLEAN='GST_SCAN_DONE'
_GST_GTK4_FAILS="$(printf '%s\n' "${_GST_SCAN}" | head -1)"$'\nGST_SCAN_DONE'

t_case "a gtk4 that loads because its loader exports the symbol is OK, not a stale entry"
_gst_out="$(_gst_drive "${_GST_CLEAN}"$'\nWAYLAND yes')"
t_assert_contains "${_gst_out}" "libgstgtk4.so loads: this image's libvulkan exports vkCreateWaylandSurfaceKHR"
t_assert_contains "${_gst_out}" "FAILURES=0"

t_case "a gtk4 that loads WITHOUT the symbol still falsifies the entry"
_gst_out="$(_gst_drive "${_GST_CLEAN}"$'\nWAYLAND no')"
t_assert_contains "${_gst_out}" "NO LONGER APPLIES"
t_assert_contains "${_gst_out}" "FAILURES=1"

t_case "a gtk4 failure is documented only while the loader lacks the symbol"
_gst_out="$(_gst_drive "${_GST_GTK4_FAILS}"$'\nWAYLAND no')"
t_assert_contains "${_gst_out}" "1 documented, 0 undocumented"
_gst_out="$(_gst_drive "${_GST_GTK4_FAILS}"$'\nWAYLAND yes')"
t_assert_contains "${_gst_out}" "the documented cause is gone, so this is new drift"
t_assert_contains "${_gst_out}" "0 documented, 1 undocumented"

# GENAI-DRIFT: a versions.env build pin overrules the app lock, and no drift becomes a blanket exemption
_STV="${_RT_SANDBOX}/stv"
mkdir -p "${_STV}/stubs/PIL" "${_STV}/stubs/ai_edge_litert" "${_STV}/venv/bin"
sed '$d' "${TESTS_DIR}/../06-packaging/smoke-torch-venv.sh" > "${_STV}/stv.sh"
cp "${TESTS_DIR}/../06-packaging/smoke-common.sh" "${_STV}/"
cp "${TESTS_DIR}/../06-packaging/venv-version-probe.py" "${_STV}/"
for _m in torch torchvision onnxruntime numpy contourpy onnxruntime_genai; do
  printf 'import os\n__version__ = os.environ["STUB_%s"]\n' "$(printf '%s' "${_m}" | tr '[:lower:]' '[:upper:]')" \
    > "${_STV}/stubs/${_m}.py"
done
printf 'import os\n__version__ = os.environ["STUB_PIL"]\n' > "${_STV}/stubs/PIL/__init__.py"
printf 'import os\n__version__ = os.environ["STUB_AI_EDGE_LITERT"]\n' > "${_STV}/stubs/ai_edge_litert/__init__.py"
# -S: only the stubs, never a real site-packages whose start-up imports collide with them (the image's venv).
cat > "${_STV}/venv/bin/python" <<EOF
#!/bin/sh
exec env PYTHONPATH="${_STV}/stubs" python3 -S "\$@"
EOF
chmod +x "${_STV}/venv/bin/python"
cat > "${_STV}/versions.env" <<'ENVEOF'
PYTORCH_VERSION=v2.13.0
TORCHVISION_VERSION=v0.28.0
ONNXRUNTIME_VERSION=v1.29.0
LITERT_VERSION=v1.5.0
ONNXRUNTIME_GENAI_VERSION=v0.15.2
OPENCV_VERSION=5.0.0
ENVEOF

# _stv_drive <arch> <genai version> [uv.lock] [one VAR=VALUE, since `env -i` drops the rest]
_stv_drive() {
  local _extra="${4:-STV_DRIVE_UNUSED=1}"
  env -i PATH="${PATH}" HOME="${HOME}" "${_extra}" \
    VENV="${_STV}/venv" VERSIONS_ENV="${_STV}/versions.env" \
    APP_UV_LOCK="${3:-${_STV}/no-such.lock}" STV_ARCH="$1" STV_CV2_REQUIRED=0 \
    STUB_TORCH=2.13.0+cpu STUB_TORCHVISION=0.28.0+cpu STUB_ONNXRUNTIME=1.29.0 \
    STUB_NUMPY=2.5.1 STUB_PIL=11.0.0 STUB_CONTOURPY=1.3.0 \
    STUB_AI_EDGE_LITERT=1.5.0 STUB_ONNXRUNTIME_GENAI="$2" \
    bash -c "source '${_STV}/stv.sh' >/dev/null 2>&1; FAILURES=0; assert_pinned_versions 2>&1; echo \"FAILURES=\${FAILURES}\""
}

t_case "the arm64 genai drift is a FAILURE again -- the tolerance was earned away"
# A silent regression to the old genai is exactly what a tolerance would hide.
_stv_out="$(_stv_drive arm64 0.14.0)"
t_assert_contains "${_stv_out}" "FAILURES=1"
t_assert_ok test -z "$(printf '%s\n' "${_stv_out}" | grep -F 'TOLERATED' || true)"

# Without a real lock, "pin is authoritative" and "lock union pin" behave the same.
t_case "a uv.lock version does NOT satisfy a versions.env BUILD pin (authority, not union)"
cat >"${_STV}/uv.lock" <<'LOCKEOF'
version = 1
requires-python = ">=3.14"

[[package]]
name = "onnxruntime-genai"
version = "0.13.0"
source = { registry = "https://pypi.org/simple" }
LOCKEOF
# Installed == the lock's version, which the pin does not allow.
_stv_out="$(_stv_drive amd64 0.13.0 "${_STV}/uv.lock")"
t_assert_contains "${_stv_out}" "NOT in expected"
# The union rule would read FAILURES=0 here.
t_assert_eq "1" "$(printf '%s' "${_stv_out}" | grep -c 'FAILURES=[1-9]')"

t_case "the SAME drift on another arch still FAILS (not a blanket genai exemption)"
_stv_out="$(_stv_drive amd64 0.14.0)"
t_assert_contains "${_stv_out}" "FAILURES=1"
t_assert_contains "${_stv_out}" "NOT in expected"

t_case "a DIFFERENT installed version on arm64 still FAILS (new deviation, unknown)"
_stv_out="$(_stv_drive arm64 0.13.0)"
t_assert_contains "${_stv_out}" "FAILURES=1"

t_case "once the producer ships the pinned version, the arm64 case is a plain OK"
_stv_out="$(_stv_drive arm64 0.15.2)"
t_assert_contains "${_stv_out}" "FAILURES=0"
t_assert_ok test -z "$(printf '%s\n' "${_stv_out}" | grep -F 'TOLERATED' || true)"

# GEN1: the riscv64 genai policy, both directions; see docs/gen1-riscv64-genai.md
t_case "GEN1: a riscv64 image WITHOUT genai is now a FAILURE, not a documented skip"
_stv_out="$(_stv_drive riscv64 "")"
t_assert_contains "${_stv_out}" "onnxruntime-genai NOT INSTALLED"
t_assert_eq "1" "$(printf '%s' "${_stv_out}" | grep -c 'FAILURES=[1-9]')"

t_case "GEN1: a riscv64 image WITH the pinned genai passes clean"
_stv_out="$(_stv_drive riscv64 0.15.2)"
t_assert_contains "${_stv_out}" "FAILURES=0"

t_case "GEN1: the escape hatch, and ONLY the escape hatch, restores the tolerance"
# With the lane off the producer emits nothing, so absence is policy again.
_stv_out="$(_stv_drive riscv64 "" "" GENAI_ALLOW_RISCV64=false)"
t_assert_contains "${_stv_out}" "FAILURES=0"
t_assert_contains "${_stv_out}" "GENAI_ALLOW_RISCV64"
# ...and the hatch is riscv64-scoped: it must not silence amd64.
_stv_out="$(_stv_drive amd64 "" "" GENAI_ALLOW_RISCV64=false)"
t_assert_eq "1" "$(printf '%s' "${_stv_out}" | grep -c 'FAILURES=[1-9]')"

t_case "KNOWN_DRIFT: every entry is reviewed, dated and backlog-linked"
# Asserts the shape, not a count: an empty KNOWN_DRIFT is the desired steady state.
_kd_counts="$("${PREFLIGHT_PYTHON:-python3}" - "${TESTS_DIR}/../06-packaging/venv-version-probe.py" <<'PY'
import ast
import re
import sys

with open(sys.argv[1], encoding="utf-8") as source:
    tree = ast.parse(source.read())
table = next(
    node.value
    for node in tree.body
    if (
        isinstance(node, ast.AnnAssign)
        and isinstance(node.target, ast.Name)
        and node.target.id == "KNOWN_DRIFT"
    )
    or (
        isinstance(node, ast.Assign)
        and any(isinstance(target, ast.Name) and target.id == "KNOWN_DRIFT" for target in node.targets)
    )
)
rows = ast.literal_eval(table)
date = re.compile(r"20[0-9][0-9]-[01][0-9]-[0-3][0-9]")
print(len(rows), sum(not any(date.search(str(value)) for value in row) for row in rows))
PY
)"
read -r _kd _kd_bad <<< "${_kd_counts}"
t_assert_ok test "${_kd}" -le 2
t_assert_eq "0" "${_kd_bad}" "a KNOWN_DRIFT arm without a review date"

# [NAME=VALUE...]: the codegen smoke in a clean environment, then the failure count it recorded.
_tvm_codegen() {
  env -i PATH="${PATH}" HOME="${HOME}" VENV="${_STV}/venv" "$@" \
    bash -c "source '${_STV}/stv.sh' >/dev/null 2>&1; assert_tvm_codegen 2>&1; echo FAILURES=\${FAILURES}"
}

t_case "TVM import absence is a skip, while unexpected import bugs fail"
cat > "${_STV}/stubs/tvm.py" <<'PY'
raise ImportError("TVM is absent")
PY
_tvm_out="$(_tvm_codegen)"
t_assert_contains "${_tvm_out}" "SKIP tvm codegen: tvm not importable"
t_assert_contains "${_tvm_out}" "FAILURES=0"
cat > "${_STV}/stubs/tvm.py" <<'PY'
raise AssertionError("unexpected TVM initialization bug")
PY
_tvm_out="$(_tvm_codegen)"
t_assert_contains "${_tvm_out}" "AssertionError: unexpected TVM initialization bug"
t_assert_contains "${_tvm_out}" "FAILURES=1"
# shellcheck source=linux/scripts/tests/llvm-elf-fixture.sh
source "${TESTS_DIR}/llvm-elf-fixture.sh"
t_case "a libtvm_compiler that needs a shared libLLVM fails the codegen smoke; another mapped LLVM does not"
rm -f "${_STV}/stubs/tvm.py"
mkdir -p "${_STV}/stubs/tvm/lib"
t_llvm_elf_fixture "${_STV}" || t_assert_eq 0 1 "the host compiler could not build the ELF fixture"
cat > "${_STV}/stubs/tvm/__init__.py" <<'PY'
import ctypes
import os
import types

base = types.SimpleNamespace(_RUNTIME_ONLY=False)
support = types.SimpleNamespace(libinfo=lambda: {"USE_LLVM": os.environ.get("STUB_USE_LLVM", "ON")})
if os.environ.get("STUB_FOREIGN_LLVM"):
    ctypes.CDLL(os.environ["STUB_FOREIGN_LLVM"])


def compile(func, target):
    return func
PY
printf '%s\n' 'def placeholder(shape, name): return name' 'def compute(shape, fn, name): return name' \
  'def create_prim_func(args): return args' > "${_STV}/stubs/tvm/te.py"
cp "${_STV}/private.so" "${_STV}/stubs/tvm/lib/libtvm_compiler.so"
_tvm_out="$(_tvm_codegen STUB_FOREIGN_LLVM="${_STV}/libLLVM.so.99")"
t_assert_contains "${_tvm_out}" "tvm codegen: one PrimFunc compiled for llvm"
t_assert_contains "${_tvm_out}" "FAILURES=0"
cp "${_STV}/shared.so" "${_STV}/stubs/tvm/lib/libtvm_compiler.so"
_tvm_out="$(_tvm_codegen)"
t_assert_contains "${_tvm_out}" "TVM-CODEGEN FAIL: libtvm_compiler.so needs a shared libLLVM, which another LLVM can interpose"
t_assert_contains "${_tvm_out}" "FAILURES=1"
t_case "TVM built without LLVM fails the codegen smoke; it does not skip green"
_tvm_out="$(_tvm_codegen STUB_USE_LLVM=OFF)"
t_assert_contains "${_tvm_out}" "tvm codegen (rc=1): TVM-CODEGEN FAIL: built without LLVM"
t_assert_contains "${_tvm_out}" "FAILURES=1"
rm -rf "${_STV}/stubs/tvm" "${_STV}/libLLVM.so.99" "${_STV}/private.so" "${_STV}/shared.so"

t_case "the runtime-image assert-only smoke runs the TVM codegen check on the shipped venv"
t_assert_contains "$(sed -n '/^  if \[ "${STV_ASSERT_ONLY:-0}" = "1" \]; then/,/^  fi/p' "${TESTS_DIR}/../06-packaging/smoke-torch-venv.sh")" "    assert_tvm_codegen"

# setuptools and wheel: a venv whose only site-packages is BB_SITE, as the image's setuptools lays them out.
_BB="${_STV}/backends"
mkdir -p "${_BB}/venv/bin" "${_BB}/vendored/setuptools/_vendor/wheel" "${_BB}/nowheel/setuptools" "${_BB}/bare/wheel"
cat > "${_BB}/venv/bin/python" <<'EOF'
#!/bin/sh
exec env PYTHONPATH="${BB_SITE}" python3 -S "$@"
EOF
chmod +x "${_BB}/venv/bin/python"
# setuptools appends its _vendor to sys.path, so the image's `import wheel` works only after `import setuptools`.
printf '%s\n' 'import os, sys' '__version__ = "84.2.1"' \
  'sys.path.append(os.path.join(os.path.dirname(__file__), "_vendor"))' > "${_BB}/vendored/setuptools/__init__.py"
printf '__version__ = "0.46.3"\n' > "${_BB}/vendored/setuptools/_vendor/wheel/__init__.py"
printf '__version__ = "84.2.1"\n' > "${_BB}/nowheel/setuptools/__init__.py"
printf '__version__ = "0.46.3"\n' > "${_BB}/bare/wheel/__init__.py"
_backends() {
  env -i PATH="${PATH}" HOME="${HOME}" VENV="${_BB}/venv" BB_SITE="${_BB}/$1" \
    bash -c "source '${_STV}/stv.sh' >/dev/null 2>&1; assert_build_backends 2>&1; echo FAILURES=\${FAILURES}"
}

t_case "the build-backend assert passes the image's layout, where wheel is setuptools' vendored copy"
_bb_out="$(_backends vendored)"
t_assert_contains "${_bb_out}" "PASS setuptools and wheel import OK (84.2.1 0.46.3)"
t_assert_contains "${_bb_out}" "FAILURES=0"

t_case "a venv without setuptools, or a setuptools without wheel, fails the build-backend assert"
_bb_out="$(_backends bare)"
t_assert_contains "${_bb_out}" "FAIL setuptools and wheel import FAILED: ModuleNotFoundError: No module named 'setuptools'"
t_assert_contains "${_bb_out}" "FAILURES=1"
_bb_out="$(_backends nowheel)"
t_assert_contains "${_bb_out}" "FAIL setuptools and wheel import FAILED: ModuleNotFoundError: No module named 'wheel'"
t_assert_contains "${_bb_out}" "FAILURES=1"

t_case "the runtime image's assert-only smoke and the full smoke both run the build-backend assert"
for _bb_mode in STV_ASSERT_ONLY=1 STV_ASSERT_ONLY=0; do
  _bb_out="$(env -i PATH="${PATH}" HOME="${HOME}" VENV="${_BB}/venv" BB_SITE="${_BB}/bare" STV_COMPUTE=0 \
    VERSIONS_ENV="${_STV}/versions.env" APP_UV_LOCK="${_STV}/no-such.lock" "${_bb_mode}" \
    bash "${TESTS_DIR}/../06-packaging/smoke-torch-venv.sh" 2>&1)"
  t_assert_contains "${_bb_out}" "FAIL setuptools and wheel import FAILED" "${_bb_mode}"
done

# D3: smoke-common's gate helpers must (A) fail when they should and (B) stay the only copy

_SMOKE_DIR="${TESTS_DIR}/../06-packaging"

# A clean bash tests the fallback cross_build_is_active; _scf also prints FAILURES to show a recorded failure.
_sc()  { bash -c "source '${SMOKE_COMMON}' >/dev/null 2>&1; $1" 2>&1; }
_scf() { bash -c "source '${SMOKE_COMMON}' >/dev/null 2>&1; $1; echo \"FAILURES=\${FAILURES}\"" 2>&1; }

# A. Behaviour

t_case "smoke_resolve_bin prefers PATH and otherwise returns the fallback verbatim"
t_assert_eq "$(command -v sh)" "$(_sc 'smoke_resolve_bin sh /nowhere/sh')"
t_assert_eq "/opt/ffmpeg/bin/ffmpeg" \
            "$(_sc 'smoke_resolve_bin antfrastructure-no-such-tool /opt/ffmpeg/bin/ffmpeg')"

t_case "smoke_resolve_bin never trips errexit on the miss path"
# Call sites run under `set -euo pipefail`, where a non-zero rc would kill the smoke.
t_assert_eq "reached" \
  "$(_sc 'x="$(smoke_resolve_bin antfrastructure-no-such-tool /opt/x)"; [ "$x" = /opt/x ] && echo reached')"

# ELF fixtures: a real magic header, a text file, an empty file.
printf '\177ELF\002\001\001\000' > "${_RT_SANDBOX}/fake.elf"
printf 'this is not an ELF binary' > "${_RT_SANDBOX}/fake.txt"
: > "${_RT_SANDBOX}/empty.bin"

t_case "smoke_is_elf accepts the magic and rejects text/empty/missing"
t_assert_ok    bash -c "source '${SMOKE_COMMON}'; smoke_is_elf '${_RT_SANDBOX}/fake.elf'"
t_assert_fails bash -c "source '${SMOKE_COMMON}'; smoke_is_elf '${_RT_SANDBOX}/fake.txt'"
t_assert_fails bash -c "source '${SMOKE_COMMON}'; smoke_is_elf '${_RT_SANDBOX}/empty.bin'"
t_assert_fails bash -c "source '${SMOKE_COMMON}'; smoke_is_elf '${_RT_SANDBOX}/no-such-file'"

t_case "a missing file is a clean 'not ELF', not an errexit abort"
# A failing `head` under pipefail must be absorbed, or the deferral paths kill the smoke.
t_assert_eq "reached" \
  "$(_sc "smoke_is_elf '${_RT_SANDBOX}/no-such-file' || true; echo reached")"

t_case "smoke_deferred_if_elf: a real ELF is INFO — deferred, never a PASS"
_d_out="$(_scf "smoke_deferred_if_elf ffmpeg '${_RT_SANDBOX}/fake.elf' 'not executable in build sandbox'")"
t_assert_contains "${_d_out}" "INFO: not executable in build sandbox"
t_assert_contains "${_d_out}" "FAILURES=0"
t_assert_eq "" "$(printf '%s' "${_d_out}" | grep -F 'PASS' || true)" \
  "a deferral must not be reported as a pass"

t_case "smoke_deferred_if_elf: a corrupt/non-ELF file FAILS (the gate has teeth)"
_d_out="$(_scf "smoke_deferred_if_elf ffmpeg '${_RT_SANDBOX}/fake.txt' 'not executable in build sandbox'")"
t_assert_contains "${_d_out}" "ffmpeg at ${_RT_SANDBOX}/fake.txt is not an ELF binary"
t_assert_contains "${_d_out}" "FAILURES=1"

t_case "smoke_cross_presence_gate fires only under a real cross build"
_g_out="$(_scf 'BUILD_MODE=cross TARGET_ARCH=riscv64 BUILDARCH=x86_64 smoke_cross_presence_gate ffmpeg /opt/ffmpeg/bin/ffmpeg')"
t_assert_contains "${_g_out}" "PASS ffmpeg binary present at /opt/ffmpeg/bin/ffmpeg (cross build — execution skipped)"
t_assert_contains "${_g_out}" "FAILURES=0"

t_case "the noun/action pair carries the library and Python-bindings wordings"
t_assert_contains \
  "$(_sc 'BUILD_MODE=cross TARGET_ARCH=arm64 BUILDARCH=x86_64 smoke_cross_presence_gate opencv /opt/opencv5/lib "Python bindings" import')" \
  "opencv Python bindings present at /opt/opencv5/lib (cross build — import skipped)"
t_assert_contains \
  "$(_sc 'BUILD_MODE=cross TARGET_ARCH=arm64 BUILDARCH=x86_64 smoke_cross_presence_gate onnxruntime /usr/local/lib/onnxruntime-cpu library import')" \
  "onnxruntime library present at /usr/local/lib/onnxruntime-cpu (cross build — import skipped)"

t_case "on a NATIVE build the gate declines (rc 1) and prints NOTHING"
# Used as an `if` head: rc 0 here would skip the functional checks on a native build.
t_assert_eq "DECLINED" \
  "$(_sc 'BUILD_MODE=native smoke_cross_presence_gate ffmpeg /opt/ffmpeg/bin/ffmpeg || echo DECLINED')"

t_case "a cross build whose target EQUALS the build arch is not cross either"
t_assert_eq "DECLINED" \
  "$(_sc 'BUILD_MODE=cross TARGET_ARCH=amd64 BUILDARCH=x86_64 smoke_cross_presence_gate ffmpeg /opt/ffmpeg/bin/ffmpeg || echo DECLINED')"

t_case "smoke_elf_machine_of agrees with the canonical arch map on a real binary"
t_needs "an ELF bash for readelf to read (Git Bash's is a PE)" t_is_elf "$(command -v bash)"
if command -v readelf >/dev/null 2>&1; then
  _self_bin="$(command -v bash)"
  t_assert_contains "$(_sc "smoke_elf_machine_of '${_self_bin}'")" \
    "$(arch_elf_machine_grep_for "$(arch_normalize "$(uname -m)")")" \
    "the extracted readelf pipeline no longer matches platform.sh's map"
  t_assert_eq "" "$(_sc "smoke_elf_machine_of '${_RT_SANDBOX}/fake.txt' || true")" \
    "a non-ELF file must yield an empty machine string, not garbage"
else
  # Still assert something, so run-tests.sh's aggregated coverage count cannot collapse.
  t_assert_eq "" "$(_sc "smoke_elf_machine_of '${_RT_SANDBOX}/fake.elf' || true")"
fi

t_case "a copied smoke-common refuses an absent canonical ELF parser"
_empty_elf_owner="${_RT_SANDBOX}/empty-elf-owner"
mkdir -p "${_empty_elf_owner}"
sed "s|/opt/scripts/core|${_empty_elf_owner}/installed|g" "${SMOKE_COMMON}" > "${_empty_elf_owner}/smoke-common.sh"
_elf_output=''; _elf_status=0
t_capture_command _elf_output _elf_status bash -c 'source "$1"; readelf() { printf "Machine: fake\n"; }; smoke_elf_machine_of "$1"' _ "${_empty_elf_owner}/smoke-common.sh"
t_assert_eq 1 "${_elf_status}"
t_assert_eq '' "${_elf_output}"

# B. Drift guard; smoke-runtime-image.sh is excluded because its payloads run where smoke-common.sh is not sourced
_EXCLUDED_FROM_DEDUP="smoke-common.sh smoke-runtime-image.sh"

_dedup_targets() {
  local f
  for f in "${_SMOKE_DIR}"/smoke-*.sh; do
    case " ${_EXCLUDED_FROM_DEDUP} " in
      *" $(basename "${f}") "*) continue ;;
    esac
    printf '%s\n' "${f}"
  done
}

# Full-line comments are blanked: the lints ban executing an idiom, not describing it.
_dedup_scan() {   # <extended-regex> -> "file:line: text" per hit
  local re="$1" f
  for f in $(_dedup_targets); do
    sed 's/^[[:space:]]*#.*$//' "${f}" | grep -nE "${re}" \
      | sed "s|^|$(basename "${f}"):|" || true
  done
}

t_case "the drift scan actually reaches the smoke scripts (positive control)"
# "Found nothing" is what success looks like, so prove the scan reaches real files.
t_assert_ok test "$(_dedup_targets | wc -l)" -ge 4
t_assert_contains "$(_dedup_targets)" "smoke-media.sh"
t_assert_contains "$(_dedup_scan 'smoke_cross_presence_gate')" "smoke-media.sh:"
t_assert_contains "$(_dedup_scan 'smoke_native_dispatch')" "smoke-media.sh:"

t_case "no re-inlined smoke_resolve_bin (command -v … || echo <fallback>)"
t_assert_eq "" "$(_dedup_scan 'command -v [^|]*\|\|[[:space:]]*echo')" \
  "use smoke_resolve_bin from smoke-common.sh"

t_case "no re-inlined ELF-magic test (head -c4 … | tail -c3)"
t_assert_eq "" "$(_dedup_scan 'head -c ?4.*tail -c ?3')" \
  "use smoke_is_elf / smoke_deferred_if_elf from smoke-common.sh"

t_case "no re-inlined cross-presence PASS message"
# smoke-media.sh's pathless genai and opencv foreign-arch messages differ on purpose and do not match.
t_assert_eq "" "$(_dedup_scan 'present at .*\(cross build — .* skipped\)')" \
  "use smoke_cross_presence_gate from smoke-common.sh"

t_case "no re-inlined readelf Machine: pipeline"
t_assert_eq "" "$(_dedup_scan 'readelf -h')" \
  "use smoke_elf_machine_of from smoke-common.sh"
# The canonical parser stays in platform.sh while smoke-common delegates without a private copy.
_smoke_code="$(sed 's/^[[:space:]]*#.*$//' "${SMOKE_COMMON}")"
t_assert_eq 1 "$(t_rc grep -q 'readelf -h' <<< "${_smoke_code}")" "smoke-common must delegate ELF parsing"
t_assert_eq 1 "$(sed 's/^[[:space:]]*#.*$//' "${CORE}/platform.sh" | grep -c 'readelf -h')" "platform owns the readelf parser"
t_case "no private copy of the arch -> ELF-machine map"
t_assert_eq "" "$(_dedup_scan '\*(AArch64|X86-64|RISC-V)\*')" \
  "use smoke_elf_machine_grep from smoke-common.sh"

t_case "each banned pattern would still catch a re-inlined site (negative control)"
# A regex that stopped matching looks like a clean tree.
_dedup_probe() { printf '%s\n' "$2" | grep -qE "$1" && echo HIT || echo MISS; }
t_assert_eq "HIT" "$(_dedup_probe 'command -v [^|]*\|\|[[:space:]]*echo' \
  '_cam_bin="$(command -v cam 2>/dev/null || echo "${_lc_prefix}/bin/cam")"')"
t_assert_eq "HIT" "$(_dedup_probe 'head -c ?4.*tail -c ?3' \
  'if [ "$(head -c4 "${_ffmpeg_bin}" 2>/dev/null | tail -c3 || true)" = "ELF" ]; then')"
t_assert_eq "HIT" "$(_dedup_probe 'present at .*\(cross build — .* skipped\)' \
  'pass "cam binary present at ${_cam_bin} (cross build — execution skipped)"')"
t_assert_eq "HIT" "$(_dedup_probe 'readelf -h' \
  'm="$(LC_ALL=C readelf -h "${o}" | sed -n "s/Machine://p" | head -1)"')"
t_assert_eq "HIT" "$(_dedup_probe '\*(AArch64|X86-64|RISC-V)\*' \
  '              aarch64:*AArch64*|x86_64:*X86-64*|riscv64:*RISC-V*)')"
# …and must NOT flag the lines that legitimately survive.
t_assert_eq "MISS" "$(_dedup_probe 'head -c ?4.*tail -c ?3' \
  'magic="$(head -c4 "${wasm}" 2>/dev/null | od -An -tx1 2>/dev/null | tr -d " \n")"')"
t_assert_eq "MISS" "$(_dedup_probe 'present at .*\(cross build — .* skipped\)' \
  'pass "onnxruntime_genai library present (cross build — import skipped)"')"
t_assert_eq "MISS" "$(_dedup_probe 'present at .*\(cross build — .* skipped\)' \
  'pass "opencv Python bindings present at ${p} (import skipped: foreign-arch extension under cross build — validated on-target by the runtime smoke)"')"

t_case "every smoke script that uses a helper also sources smoke-common.sh"
# Without the source line a call dies with "command not found" inside a container RUN.
for _f in $(_dedup_scan 'smoke_(resolve_bin|is_elf|deferred_if_elf|cross_presence_gate|elf_machine_of)' \
            | cut -d: -f1 | sort -u); do
  t_assert_ok grep -q 'source "${_SCRIPT_DIR}/smoke-common.sh"' "${_SMOKE_DIR}/${_f}"
done

t_summary

#!/usr/bin/env bash
# The app self-test both bundle scripts trust; see docs/python-app-bundles.md#the-consumers-side-packagingappjson
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SELFTEST="${TESTS_DIR}/../06-packaging/python-app-selftest.py"

_work="$(mktemp -d)"; trap 'rm -rf "${_work}"' EXIT
# Paths the interpreter can open: Git Bash's python3 is a Windows program that cannot read /tmp/...
_n() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
W="$(_n "${_work}")"
printf 'import sys\nsys.stdout.write(open(sys.argv[1], encoding="utf-8").read())\nsys.exit(int(sys.argv[2]))\n' > "${_work}/app.py"
# _run [--root R] <case> <exit code>: the checker over a fake launcher printing <case>.out and exiting with that code.
_run() {
  local root=()
  if [ "$1" = --root ]; then root=(--root "$2"); shift 2; fi
  python3 "${SELFTEST}" "${root[@]}" -- python3 "${W}/app.py" "${W}/$1.out" "$2"
}
_report() { printf '{\n  "ok": %s,\n  "onnxruntime_module": "%s"\n}\n' "$1" "$2"; }

_report true "${W}/runtime/onnxruntime/__init__.py" > "${_work}/good.out"
{ echo 'EP Error {dml} fell back to CPU'; cat "${_work}/good.out"; } > "${_work}/notice.out"
_report false "" > "${_work}/notok.out"
echo 'started, but said nothing structured' > "${_work}/nojson.out"
_report true "/usr/lib/python3/dist-packages/onnxruntime/__init__.py" > "${_work}/foreign.out"

t_case "an ok report passes and comes back on stdout, as bundle.json records it"
t_assert_contains "$(_run --root "${W}" good 0 2>/dev/null)" '"ok": true'

t_case "a notice with braces before the report (ORT's DirectML fallback) is not mistaken for it"
t_assert_ok _run --root "${W}" notice 0

t_case "not ok, no JSON and a failing exit are each refused, and the reason is named"
t_assert_contains "$(t_out _run notok 0)" "did not report ok"
t_assert_contains "$(t_out _run nojson 0)" "printed no JSON report"
t_assert_contains "$(t_out _run good 3)" "exited 3"

t_case "an ONNX Runtime loaded from outside --root fails: a package must not run on the host's copy"
t_assert_contains "$(t_out _run --root "${W}" foreign 0)" "outside ${W}"
t_assert_ok _run foreign 0

t_case "a required GPU provider must be active, not just offered before CPU fallback"
printf '{\n  "ok": true,\n  "available_providers": ["MIGraphXExecutionProvider"],\n  "providers": ["MIGraphXExecutionProvider", "CPUExecutionProvider"]\n}\n' > "${_work}/gpu.out"
printf '{\n  "ok": true,\n  "available_providers": ["MIGraphXExecutionProvider"],\n  "providers": ["CPUExecutionProvider"]\n}\n' > "${_work}/fallback.out"
t_assert_ok python3 "${SELFTEST}" --require-available-provider MIGraphXExecutionProvider -- python3 "${W}/app.py" "${W}/fallback.out" 0
t_assert_contains "$(t_out python3 "${SELFTEST}" --require-available-provider MIGraphXExecutionProvider -- python3 "${W}/app.py" "${W}/good.out" 0)" 'did not list MIGraphXExecutionProvider as available'
t_assert_ok python3 "${SELFTEST}" --require-provider MIGraphXExecutionProvider -- python3 "${W}/app.py" "${W}/gpu.out" 0
t_assert_contains "$(t_out python3 "${SELFTEST}" --require-provider MIGraphXExecutionProvider -- python3 "${W}/app.py" "${W}/fallback.out" 0)" 'did not activate MIGraphXExecutionProvider'
t_assert_contains "$(t_out python3 "${SELFTEST}" --require-provider MIGraphXExecutionProvider -- python3 "${W}/app.py" "${W}/good.out" 0)" 'did not activate MIGraphXExecutionProvider'

t_case "a plugin EP is required as registered, since onnxruntime's available list never names it"
printf '{\n  "ok": true,\n  "available_providers": ["CPUExecutionProvider"],\n  "registered_plugin_eps": ["MIGraphX"],\n  "providers": ["MIGraphX", "CPUExecutionProvider"]\n}\n' > "${_work}/plugin.out"
t_assert_ok python3 "${SELFTEST}" --require-registered-plugin MIGraphX -- python3 "${W}/app.py" "${W}/plugin.out" 0
t_assert_ok python3 "${SELFTEST}" --require-registered-plugin MIGraphX --require-provider MIGraphX -- python3 "${W}/app.py" "${W}/plugin.out" 0
t_assert_contains "$(t_out python3 "${SELFTEST}" --require-registered-plugin MIGraphX -- python3 "${W}/app.py" "${W}/gpu.out" 0)" 'did not register the plugin EP MIGraphX'
t_assert_contains "$(t_out python3 "${SELFTEST}" --require-available-provider MIGraphX -- python3 "${W}/app.py" "${W}/plugin.out" 0)" 'did not list MIGraphX as available' "the old flag cannot stand in for registration"

t_case "without the device, only the bundle's own module failing at AMD's device query stands in for a registration"
NODEV='HIP failure 100: no ROCm-capable device is detected'
# _plugin_error <module> <reason>: a report whose MIGraphX registration failed, worded as OrchestrANT's self-test words it.
_plugin_error() { printf '{\n  "ok": true,\n  "registered_plugin_eps": [],\n  "plugin_ep_errors": {"MIGraphX": "MIGraphX failed to register %s: [ONNXRuntimeError] : 1 : FAIL : %s"}\n}\n' "$1" "$2"; }
_plugin_error "${W}/capi/libmigraphx-ep.so" "${NODEV}; GPU=30208" > "${_work}/nodev.out"
_plugin_error /usr/local/lib/onnxruntime-ep-amdgpu/lib/libmigraphx-ep.so "${NODEV}" > "${_work}/nodev-image.out"
_plugin_error "${W}/capi/libmigraphx-ep.so" 'undefined symbol: hipGetDeviceCount' > "${_work}/nodev-symbol.out"
# _nodev <case> [checker args...]: the MIGraphX requirement over that report.
_nodev() { local out="$1"; shift; python3 "${SELFTEST}" --require-registered-plugin MIGraphX "$@" -- python3 "${W}/app.py" "${W}/${out}.out" 0; }
t_assert_ok _nodev nodev --root "${W}" --deviceless-plugin-error "${NODEV}"
t_assert_contains "$(t_out _nodev nodev --root "${W}" --deviceless-plugin-error "${NODEV}")" 'did not register on this host without the device, as accepted'
t_assert_contains "$(t_out _nodev nodev --root "${W}")" "did not register the plugin EP MIGraphX: []; its error: MIGraphX failed to register" "a host with the device still requires the registration"
t_assert_fails _nodev nodev-image --root "${W}" --deviceless-plugin-error "${NODEV}"
t_assert_fails _nodev nodev-symbol --root "${W}" --deviceless-plugin-error "${NODEV}"
t_assert_fails _nodev nodev --deviceless-plugin-error "${NODEV}"

t_case "the app starts with ORT_AMDGPU_EP_ROOT empty, so in the rocm image it registers the packaged module"
printf 'import json, os\nprint(json.dumps({"ok": True, "plugin_root": os.environ.get("ORT_AMDGPU_EP_ROOT", "unset")}, indent=2))\n' > "${_work}/env.py"
t_assert_contains "$(ORT_AMDGPU_EP_ROOT=/usr/local/lib/onnxruntime-ep-amdgpu python3 "${SELFTEST}" -- python3 "${W}/env.py" 2>/dev/null)" '"plugin_root": ""'

t_summary

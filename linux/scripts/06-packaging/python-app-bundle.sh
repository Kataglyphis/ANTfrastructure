#!/usr/bin/env bash
# PYTHON_APP_HOST_GPU_RUNTIME_API=1

# PYTHON_APP_PLUGIN_EP_API=1

# Builds a consumer's Python app into a relocatable folder and proves it runs; see docs/python-app-bundles.md § What the builders do
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../01-core/logging.sh
source "${SCRIPT_DIR}/../01-core/logging.sh"
# shellcheck source=../lib/app-packaging-license.sh
source "${SCRIPT_DIR}/../lib/app-packaging-license.sh"

source "${SCRIPT_DIR}/python-app-cli.sh"

REPO_ROOT="${PWD}"
CONFIG="packaging/app.json"
WHEEL_DIR="dist"
OUT_DIR=""
# The image's interpreter built the wheels, so its X.Y.Z decides; the pin runs ahead of a published image (CON90).
runtime_python_version() {
  local v
  v="$(python3 -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])' 2>/dev/null)" || v=""
  [ -n "${v}" ] || v="$(sed -n 's/^PYTHON_VERSION=//p' "${SCRIPT_DIR}/../01-core/versions.env" 2>/dev/null | head -n 1)"
  printf '%s' "${v}"
}
PYTHON_VERSION="$(runtime_python_version)"
ORT_WHEEL_DIR="${ORT_CHAIN_WHEEL_DIR:-/opt/onnxruntime-wheels}"
WORK_DIR=""
# image: the image's own CPython, staged relocatable; standalone: python-build-standalone, for a host without the image.
PYTHON_RUNTIME="image"

usage() {
  printf 'usage: %s [--repo-root DIR] [--config FILE] [--wheel-dir DIR] [--out-dir DIR] [--python-version X.Y.Z] [--ort-wheel-dir DIR] [--work-dir DIR] [--python-runtime image|standalone]\n' "$0"
}

parse_python_app_args bundle "$@"

cd "${REPO_ROOT}"
case "$(uname -m)" in
  x86_64) ARCH=x86_64; MULTIARCH=x86_64-linux-gnu ;;
  aarch64) ARCH=aarch64; MULTIARCH=aarch64-linux-gnu ;;
  *) err "unsupported machine $(uname -m)" ;;
esac
[ -n "${OUT_DIR}" ] || OUT_DIR="dist/linux-${ARCH}/bundle"
[ -n "${WORK_DIR}" ] || WORK_DIR="$(mktemp -d)"
[ -f "${CONFIG}" ] || err "no app config at ${CONFIG}"
[ -n "${PYTHON_VERSION}" ] || err "no PYTHON_VERSION: pass --python-version, or keep versions.env beside the scripts"

: "${PYTHON_APP_REQUIRE_PROVIDER:=}"
required_provider="${PYTHON_APP_REQUIRE_PROVIDER}"
case "${ENABLE_NVIDIA:-false}:${ENABLE_AMD:-false}" in
  true:false) image_provider=CUDAExecutionProvider ;;
  # AMD's plugin EP registers under this name; the in-tree MIGraphXExecutionProvider is gone (CON231).
  false:true) image_provider=MIGraphX ;;
  false:false) image_provider="" ;;
  *) err "a Python app bundle needs at most one GPU image variant" ;;
esac
if [ -n "${image_provider}" ]; then
  [ -z "${required_provider}" ] || [ "${required_provider}" = "${image_provider}" ] || err "GPU image requires ${image_provider}, not ${required_provider}"
  required_provider="${image_provider}"
fi
: "${PYTHON_APP_HOST_GPU_RUNTIME:=false}"
host_gpu_runtime="${PYTHON_APP_HOST_GPU_RUNTIME}"
case "${host_gpu_runtime}" in
  false) ;;
  true)
    case "${required_provider}" in CUDAExecutionProvider|MIGraphX) ;; *) err 'host GPU runtime requires CUDA or MIGraphX' ;; esac
    [ "${image_provider}" = "${required_provider}" ] || err 'host GPU runtime requires a matching GPU image variant'
    ;;
  *) err 'PYTHON_APP_HOST_GPU_RUNTIME must be true or false' ;;
esac

# One JSON read per key, with the image's python; the bundle's interpreter does not exist yet.
cfg() { python3 -c 'import json, sys; v = json.load(open(sys.argv[1]))[sys.argv[2]]; print("\n".join(v) if isinstance(v, list) else v)' "${CONFIG}" "$1"; }
APP_ID="$(cfg id)"
DISTRIBUTION="$(cfg distribution)"
DATA_ENV="$(cfg data_env)"
DATA_DIR="$(cfg data_dir)"
LICENSE_FILE="$(cfg license_file)"
app_packaging_validate_project_license "${LICENSE_FILE}" || err "the Python app license is required"
# platform_key <key>: app.json's optional boolean or list of the platforms that carry a part, as New-PythonAppBundle.ps1 reads it (docs/python-app-bundles.md).
platform_key() {
  local value
  value="$(python3 -c 'import json, sys
v = json.load(open(sys.argv[1])).get(sys.argv[2], False)
if isinstance(v, list) and v and all(p in ("linux", "windows-x64") for p in v): v = "linux" in v
print("true" if v is True else "false" if v is False else "invalid")' "${CONFIG}" "$1")"
  case "${value}" in
    true|false) printf '%s' "${value}" ;;
    *) return 1 ;;
  esac
}
FLET_CLIENT="$(platform_key flet_client)" || err "app.json flet_client must be true, false or a list of linux, windows-x64"
CHAIN_GENAI="$(platform_key chain_genai)" || err "app.json chain_genai must be true, false or a list of linux, windows-x64"
# <dir>: the Flet client's texts, each matching its notices.tsv row, and the two the bundle must carry.
flet_verify_licenses() {
  local dir="$1" h s want
  [ -f "${dir}/notices.tsv" ] || { echo "no Flet client notices at ${dir}/notices.tsv" >&2; return 1; }
  [ -n "$(tail -n +2 "${dir}/notices.tsv")" ] || { echo "Flet client notices list no texts" >&2; return 1; }
  while IFS=$'\t' read -r h _ _ s; do
    if [ ! -s "${dir}/${s}" ] || [ "$(sha256sum < "${dir}/${s}" | cut -d' ' -f1)" != "${h}" ]; then
      echo "Flet client notice ${s} does not match notices.tsv" >&2
      return 1
    fi
  done < <(tail -n +2 "${dir}/notices.tsv")
  for want in flet-LICENSE flutter-NOTICES.Z; do
    if ! awk -F'\t' -v w="${want}" 'NR > 1 && $4 == w { found = 1 } END { exit !found }' "${dir}/notices.tsv"; then
      echo "Flet client notices lack ${want}" >&2
      return 1
    fi
  done
}
# app.json's optional flet_anthology: an ANThology checkout in the repo, whose widgets this build's own client gets instead of the image's client.
FLET_ANTHOLOGY="$(python3 -c 'import json, sys; v = json.load(open(sys.argv[1])).get("flet_anthology", ""); print(v if isinstance(v, str) else "invalid")' "${CONFIG}")"
if [ "${FLET_CLIENT}" = true ] && [ -n "${FLET_ANTHOLOGY}" ]; then
  [ -f "${FLET_ANTHOLOGY}/packages/anthology_flet/pubspec.yaml" ] || err "app.json flet_anthology names no ANThology checkout: ${FLET_ANTHOLOGY}"
  bash "${SCRIPT_DIR}/install-flet-client.sh" app "${WORK_DIR}/flet-client" "${FLET_ANTHOLOGY}" "${CONFIG}" || err "could not build the Flet client with ${FLET_ANTHOLOGY}"
  FLET_VIEW_PATH="${WORK_DIR}/flet-client/linux"
fi
if [ "${FLET_CLIENT}" = true ]; then
  [ -n "${FLET_VIEW_PATH:-}" ] || err "flet_client needs FLET_VIEW_PATH, the image's Flet client (install-flet-client.sh)"
  [ -x "${FLET_VIEW_PATH}/flet" ] || err "no Flet client at ${FLET_VIEW_PATH}/flet"
  flet_verify_licenses "${FLET_VIEW_PATH}/licenses" || err "the Flet client's licence texts do not verify"
fi
# One path for the bundled client: the copy, the launchers and the loader all name it.
FLET_BUNDLE_DIR="flet-client/linux"
# The launchers override a caller's FLET_VIEW_PATH with the bundle's client, as data_env does for data.
flet_launcher_env() {
  if [ "$1" = true ]; then
    printf '%s\n' "export FLET_VIEW_PATH=\"\$root/${FLET_BUNDLE_DIR}\""
    printf '%s\n' "export GSETTINGS_SCHEMA_DIR=\"\$root/runtime/share/glib-2.0/schemas\""
  fi
}
# The Flutter client is the one executable the loader wraps in place.
flet_loader_exes() {
  if [ "$1" = true ]; then printf '%s\n' "${FLET_BUNDLE_DIR}/flet"; fi
}
# <app id> <true|false>: the variables every launcher sets when the bundle ships plugins (docs/python-app-bundles.md § GStreamer).
gst_launcher_env() {
  if [ "$2" = true ]; then
    bash "${SCRIPT_DIR}/gstreamer-bundle.sh" env --root root --plugins runtime/lib/gstreamer-1.0 --app "$1" || return 1
    printf '%s\n' "export PATH=\"\$root/runtime/libexec/gstreamer:\$PATH\""
  fi
}
# <script> <module:function> <data env> <data dir> <gst exports> <flet exports>: isolated_entry_ready in python-app-deb-depends.py accepts exactly this shape.
entry_launcher() {
  local script="$1" target="$2" data_env="$3" data_dir="$4" gst_env="$5" flet_env="$6"
  cat <<EOF
#!/bin/sh
# ${script}: runs ${target} on the bundle's own CPython; -I keeps PYTHON* variables and the user site out, -B leaves the install dir unwritten.
here=\$(dirname "\$(readlink -f "\$0")")
root=\$(dirname "\$here")
export ${data_env}="\$root/${data_dir}"
${gst_env}
${flet_env}
exec "\$root/runtime/bin/python3" -I -B -c 'import sys; sys.argv[0] = "${script}"; from ${target%%:*} import ${target##*:} as _entry; sys.exit(_entry())' "\$@"
EOF
}
# <lib dir>: Flutter leaves its build host's path in the plugins, so ld.so would not look beside them for the engine they need.
flet_plugin_run_paths() {
  local plugin
  for plugin in "$1"/lib*_plugin.so; do
    [ ! -f "${plugin}" ] || patchelf --set-rpath '$ORIGIN' "${plugin}" || err "could not set the run path of ${plugin}"
  done
}
# <client dir>: leaves out package:jni's bridge to Java, which Flutter ships with every client and which needs a JVM; a client that names it stops the build.
flet_drop_java_bridge() {
  local bridge="$1/lib/libdartjni.so"
  [ -f "${bridge}" ] || return 0
  ! grep -qaE 'dartjni|package:jni/' "$1/lib/libapp.so" "$1/flet" || err "the Flet client uses ${bridge}, which needs Java's libjvm.so"
  rm -f "${bridge}"
}
# <lib dir> <system lib dir>: copies the image's libsecret-1.so.0 beside the GTK libraries (CON104). No bundled ELF NEEDs it, so the ELF closure never copies it; the closure then adds the libraries it needs (libgcrypt, libgpg-error).
flet_secret_stage() {
  local lib="$1" system="$2"
  [ -f "${system}/libsecret-1.so.0" ] || err "no libsecret-1.so.0 in ${system}: the image ships none (CON105)"
  mkdir -p "${lib}" || err "could not create ${lib}"
  cp -L "${system}/libsecret-1.so.0" "${lib}/libsecret-1.so.0" || err "could not copy libsecret-1.so.0 from ${system}"
}
mapfile -t EXTRAS < <(cfg extras)
mapfile -t SCRIPTS < <(cfg scripts)
mapfile -t SELF_TEST < <(cfg self_test)
# The optional "gstreamer" block: the image's own GStreamer travels, never the host's (docs/python-app-bundles.md § GStreamer).
gst_cfg() { python3 -c 'import json, sys; v = json.load(open(sys.argv[1])).get("gstreamer", {}).get(sys.argv[2], []); sys.stdout.write("".join(x + "\n" for x in v))' "${CONFIG}" "$1"; }
mapfile -t GST_TOOLS < <(gst_cfg tools)
mapfile -t GST_PLUGINS < <(gst_cfg plugins)
mapfile -t GST_OPTIONAL < <(gst_cfg optional)
mapfile -t GST_ELEMENTS < <(gst_cfg elements)

BUNDLE="$(realpath -m "${OUT_DIR}")"
RUNTIME="${BUNDLE}/runtime"
rm -rf "${BUNDLE}"
mkdir -p "${BUNDLE}/bin"
app_packaging_stage_project_license "${LICENSE_FILE}" "${BUNDLE}" || err "could not stage the Python app license"
if [ "${FLET_CLIENT}" = true ]; then
  info "== Flet client: the image's desktop client, under ${FLET_BUNDLE_DIR}"
  mkdir -p "${BUNDLE}/${FLET_BUNDLE_DIR}"
  cp -a "${FLET_VIEW_PATH}/." "${BUNDLE}/${FLET_BUNDLE_DIR}/" || err "could not copy the Flet client from ${FLET_VIEW_PATH}"
  flet_drop_java_bridge "${BUNDLE}/${FLET_BUNDLE_DIR}"
  flet_plugin_run_paths "${BUNDLE}/${FLET_BUNDLE_DIR}/lib"
  flet_verify_licenses "${BUNDLE}/${FLET_BUNDLE_DIR}/licenses" || err "the copied Flet client's licence texts do not verify"
  mkdir -p "${BUNDLE}/licenses" && mv "${BUNDLE}/${FLET_BUNDLE_DIR}/licenses" "${BUNDLE}/licenses/flet-client" || err "could not move the Flet client's licence texts to licenses/"
fi

# select_app_wheel <dir> <dist key> <arch> <abi>: the binary wheel for the runtime's ABI (or abi3), else the pure one; another ABI's binaries alone are an error.
select_app_wheel() {
  local dir="$1" key="$2" arch="$3" abi="$4" wheel name tag others=""
  for wheel in "${dir}"/*-manylinux*_"${arch}".whl "${dir}"/*-linux_"${arch}".whl "${dir}"/*-none-any.whl; do
    [ -f "${wheel}" ] || continue
    name="${wheel##*/}"
    [ "$(printf '%s' "${name%%-*}" | tr '[:upper:]-.' '[:lower:]__')" = "${key}" ] || continue
    tag="${name%-*}"
    tag="${tag##*-}"
    case "${tag}" in
      "${abi}"|abi3) printf '%s\n' "${wheel}"; return 0 ;;
      none) [ -n "${others}" ] || { printf '%s\n' "${wheel}"; return 0; } ;;
      *) others+=" ${name}" ;;
    esac
  done
  if [ -n "${others}" ]; then
    printf 'no %s wheel in %s, only%s; build one with the runtime interpreter (ci_packaging.sh)\n' "${abi}" "${dir}" "${others}"
  else
    printf 'no %s wheel in %s; build it first (ci_packaging.sh)\n' "${key}" "${dir}"
  fi
  return 1
}

# select_genai_wheel <wanted> <dir>: the image's one ONNX Runtime GenAI wheel for app.json's chain_genai, which brings its own licence texts; nothing without the key.
select_genai_wheel() {
  local wanted="$1" dir="$2" wheel found=()
  [ "${wanted}" = true ] || return 0
  for wheel in "${dir}"/onnxruntime_genai*.whl; do
    [ ! -f "${wheel}" ] || found+=("${wheel}")
  done
  if [ "${#found[@]}" -ne 1 ]; then
    printf 'chain_genai: expected one chain onnxruntime_genai*.whl in %s, found %s\n' "${dir}" "${#found[@]}"
    return 1
  fi
  printf '%s\n' "${found[0]}"
}

# install_genai_wheel <python> [wheel]: its dependencies, numpy and ORT, are in the runtime already.
install_genai_wheel() {
  [ -n "$2" ] || return 0
  info "chain GenAI wheel: $(basename "$2")"
  uv pip install --python "$1" --break-system-packages --compile-bytecode --no-index --no-deps "$2"
}

# genai_run_path <site-packages>: the wheel's run path names the image's ONNX Runtime; in the bundle the chain ORT is the package beside it.
genai_run_path() {
  local lib
  for lib in "$1"/onnxruntime_genai/libonnxruntime-genai*.so; do
    # shellcheck disable=SC2016
    patchelf --set-rpath '$ORIGIN/../onnxruntime/capi' "${lib}" || return 1
  done
}

# Resolve against chain ORT immediately: the PyPI provider may lack this Python ABI.
install_python_app_packages() {
  local python="$1" app="$2" ort="$3" work="$4" provider_names provider extra
  shift 4
  local -a export_args=(--locked --no-dev --no-emit-project --format requirements.txt)
  provider_names="$(python3 - "${SCRIPT_DIR}/../03-media/runtime/ort-venv-census.py" <<'PY'
import runpy
import sys
import tomllib

census = runpy.run_path(sys.argv[1])
with open("uv.lock", "rb") as stream:
    lock = tomllib.load(stream)
for name in sorted({census["norm"](package["name"]) for package in lock["package"]}):
    if census["ORT_RUNTIME"].fullmatch(name):
        print(name)
PY
  )" || return 1
  while IFS= read -r provider; do
    [ -z "${provider}" ] || export_args+=(--no-emit-package "${provider}")
  done <<< "${provider_names}"
  for extra in "$@"; do export_args+=(--extra "${extra}"); done
  # Keep provider dependencies and all other locked packages (also GenAI/Extensions) and hashes.
  uv export "${export_args[@]}" --output-file "${work}/requirements.lock.txt" || return 1
  uv pip install --python "${python}" --break-system-packages --compile-bytecode \
    --requirement "${work}/requirements.lock.txt" "${ort}" || return 1
  uv pip install --python "${python}" --break-system-packages --compile-bytecode --no-deps "${app}"
}

dist_key="$(printf '%s' "${DISTRIBUTION}" | tr '[:upper:]-.' '[:lower:]__')"

ort_wheel=""
for wheel in "${ORT_WHEEL_DIR}"/onnxruntime*.whl; do
  case "$(basename "${wheel}")" in onnxruntime_genai*) continue ;; esac
  [ -f "${wheel}" ] || continue
  [ -z "${ort_wheel}" ] || err "more than one chain ONNX Runtime wheel in ${ORT_WHEEL_DIR}"
  ort_wheel="${wheel}"
done
[ -n "${ort_wheel}" ] || err "no chain ONNX Runtime wheel in ${ORT_WHEEL_DIR}: the family ships only the chain ORT"
info "chain ORT wheel: $(basename "${ort_wheel}")"
genai_wheel="$(select_genai_wheel "${CHAIN_GENAI}" "${ORT_WHEEL_DIR}")" || err "${genai_wheel}"

case "${PYTHON_RUNTIME}" in
  image)
    image_python_version="$(python3 -I -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])')"
    [ "${image_python_version}" = "${PYTHON_VERSION}" ] ||
      err "the image's python3 is ${image_python_version}, not ${PYTHON_VERSION}; pass --python-runtime standalone for another version"
    info "== runtime: the image's own CPython ${PYTHON_VERSION}, staged relocatable"
    python3 -I "${SCRIPT_DIR}/python-relocate.py" stage --python "$(command -v python3)" --dest "${RUNTIME}" ||
      err "could not stage the image's CPython; pass --python-runtime standalone on a host without the image"
    python3 -I "${SCRIPT_DIR}/python-relocate.py" check --tree "${RUNTIME}" || err "the staged CPython does not run once moved"
    ;;
  standalone)
    info "== runtime: python-build-standalone ${PYTHON_VERSION}"
    uv python install "${PYTHON_VERSION}" --install-dir "${WORK_DIR}/python" --no-bin
    python_home="$(find "${WORK_DIR}/python" -mindepth 1 -maxdepth 1 -type d -name "cpython-${PYTHON_VERSION}-linux-*" | head -n 1)"
    [ -n "${python_home}" ] || err "uv installed no cpython-${PYTHON_VERSION} into ${WORK_DIR}/python"
    cp -a "${python_home}" "${RUNTIME}"
    # Its TCL/Tk keep the build host's /tools/deps/lib as DT_RPATH, which ld.so reads before the launcher's path: docs/python-app-bundles.md#build-host-run-paths
    python3 -I "${SCRIPT_DIR}/python-relocate.py" scrub --tree "${RUNTIME}" || err "could not drop python-build-standalone's build-host run paths"
    ;;
  *) err "--python-runtime is image or standalone, not '${PYTHON_RUNTIME}'" ;;
esac
# Only now: both runtime branches want a directory that does not exist yet.
[ "${FLET_CLIENT}" != true ] || flet_secret_stage "${RUNTIME}/lib" "/usr/lib/${MULTIARCH}"
PY="${RUNTIME}/bin/python3"
"${PY}" -c 'import sys; print(sys.version)'
# The runtime decides: ci_packaging.sh ships a free-threaded twin beside the GIL wheel, and only one of them installs here.
abi="$("${PY}" -I -c 'import sys, sysconfig; print("cp%d%d%s" % (*sys.version_info[:2], "t" if sysconfig.get_config_var("Py_GIL_DISABLED") else ""))')"
app_wheel="$(select_app_wheel "${WHEEL_DIR}" "${dist_key}" "${ARCH}" "${abi}")" || err "${app_wheel}"
info "app wheel for the ${abi} runtime: $(basename "${app_wheel}")"

info "== locked packages (${EXTRAS[*]}) with the chain ORT, then the app wheel"
install_python_app_packages "${PY}" "${app_wheel}" "${ort_wheel}" "${WORK_DIR}" "${EXTRAS[@]}"
install_genai_wheel "${PY}" "${genai_wheel}"
# python-build-standalone ships its stdlib without bytecode, which the launchers' -B would recompile on every start; the image's has it.
"${PY}" -m compileall -q -j 0 -x '/(site-packages|test|tests|idlelib)/' "$("${PY}" -I -c 'import sysconfig; print(sysconfig.get_path("stdlib"))')"

info "== launchers"
gst_bundled=false
if [ "${#GST_PLUGINS[@]}" -gt 0 ]; then gst_bundled=true; fi
gst_env="$(gst_launcher_env "${APP_ID}" "${gst_bundled}")"
flet_env="$(flet_launcher_env "${FLET_CLIENT}")"
entry_points="$("${PY}" -I -c 'import sys
from importlib.metadata import distribution
for ep in distribution(sys.argv[1]).entry_points.select(group="console_scripts"):
    print(ep.name, ep.value)' "${DISTRIBUTION}")"
for script in "${SCRIPTS[@]}"; do
  target="$(printf '%s\n' "${entry_points}" | awk -v n="${script}" '$1 == n { print $2 }')"
  [[ "${target}" =~ ^[A-Za-z0-9_.]+:[A-Za-z0-9_]+$ ]] || err "${DISTRIBUTION} declares no console script '${script}' as module:function"
  entry_launcher "${script}" "${target}" "${DATA_ENV}" "${DATA_DIR}" "${gst_env}" "${flet_env}" > "${BUNDLE}/bin/${script}"
  chmod 0755 "${BUNDLE}/bin/${script}"
  info "  ${script} -> ${target}"
done

info "== data"
python3 "${SCRIPT_DIR}/python-app-data.py" "${CONFIG}" "${BUNDLE}"

gst_search=()
if [ "${#GST_PLUGINS[@]}" -gt 0 ]; then
  info "== GStreamer: the image's own build, its plugins and tools"
  gst_args=()
  for plugin in "${GST_PLUGINS[@]}"; do gst_args+=(--plugin "${plugin}"); done
  for plugin in "${GST_OPTIONAL[@]}"; do gst_args+=(--optional "${plugin}"); done
  bash "${SCRIPT_DIR}/gstreamer-bundle.sh" copy --dest "${RUNTIME}/lib/gstreamer-1.0" "${gst_args[@]}"
  mkdir -p "${RUNTIME}/libexec/gstreamer"
  for tool in "${GST_TOOLS[@]}"; do cp -L "$(pkg-config --variable=prefix gstreamer-1.0)/bin/${tool}" "${RUNTIME}/libexec/gstreamer/${tool}"; done
  # Ahead of the multiarch dirs, which hold the distro's GStreamer too; the image reaches these only through ld.so.conf.
  for dir in "$(pkg-config --variable=libdir gstreamer-1.0)" "${LIBCAMERA_PREFIX:-/opt/libcamera}/lib"; do
    [ -d "${dir}" ] && gst_search+=(--search "${dir}")
  done
fi

info "== ELF closure"
# G6 needs the chain ORT byte-identical, so it is protected and preloaded; the DNNL wheel carries its libdnnl.so.3 (CON191).
ALLOWED_UNRESOLVED=()
HOST_GPU_SONAMES=()
closure_args=(--copies "${WORK_DIR}/closure-copies.tsv")
site_packages="$("${PY}" -I -c 'import sysconfig; print(sysconfig.get_path("purelib"))')"
[ -z "${genai_wheel}" ] || genai_run_path "${site_packages}" || err "could not point the GenAI library at the bundle's ONNX Runtime"
# An image built before CON191 has a DNNL EP without libdnnl.so.3; it stays unloaded unless asked for.
if [ -e "${site_packages}/onnxruntime/capi/libonnxruntime_providers_dnnl.so" ] && [ ! -e "${site_packages}/onnxruntime/capi/libdnnl.so.3" ]; then
  ALLOWED_UNRESOLVED+=(libdnnl.so.3)
fi
source "${SCRIPT_DIR}/ort-runtime-bundle.sh"
# The plugin MIGraphX EP travels beside the chain ORT's capi; the app registers it from there when ORT_AMDGPU_EP_ROOT is empty, as the self-test sets it: docs/consumer-image-contract.md#which-module-a-package-loads
ort_library_path=""
if [ "${image_provider}" = MIGraphX ]; then
  plugin_module="$(ort_amdgpu_ep_dir)/${ORT_AMDGPU_EP_MODULE}"
  [ -f "${plugin_module}" ] || err "the rocm image carries no plugin MIGraphX EP at ${plugin_module}"
  cp -L "${plugin_module}" "$(ort_python_provider_file "${site_packages}/onnxruntime/capi" migraphx)"
  ort_stage_plugin_core "${site_packages}/onnxruntime/capi" || err "could not stage the chain ORT core the plugin MIGraphX EP links"
  # No wheel carries the plugin, so its texts come from the image's root, beside those that an app takes from the license catalogue.
  stage_plugin_ep_notices "$(ort_amdgpu_ep_root)" "${BUNDLE}/licenses/onnxruntime-ep-amdgpu/image" || err "could not stage the plugin MIGraphX EP's licence texts and provenance"
  # The module is never patched, so its core resolves through the launchers' library path, which the closure and G6 take too.
  ort_library_path="${site_packages#"${BUNDLE}"/}/onnxruntime/capi"
  closure_args+=(--library-path "${ort_library_path}")
fi
if [ "${host_gpu_runtime}" = true ]; then
  case "${required_provider}" in
    CUDAExecutionProvider) host_kind=cuda; host_sdk_root=/usr/local/cuda ;;
    MIGraphX) host_kind=migraphx; host_sdk_root=/opt/rocm ;;
  esac
  [ -d "${host_sdk_root}" ] || err "host GPU runtime build requires ${host_sdk_root} in the image"
  host_provider="$(ort_python_provider_file "${site_packages}/onnxruntime/capi" "${host_kind}")"
  [ -f "${host_provider}" ] || err "host GPU runtime requires ${host_provider}"
  # GenAI's own CUDA library takes more of CUDA from the host than the provider does.
  genai_libraries=()
  [ -z "${genai_wheel}" ] || genai_libraries=("${site_packages}"/onnxruntime_genai/libonnxruntime-genai*.so)
  host_imports="$(ort_python_host_runtime_needed "${site_packages}/onnxruntime/capi" "${host_kind}" "${ORT_WHEEL_DIR}" "${WORK_DIR}/ort-wheel-proof" "${genai_libraries[@]}")" ||
    err "cannot verify ${host_kind} provider wheel and host runtime dependencies"
  while IFS=$'\t' read -r scope soname; do
    [ -n "${soname}" ] || continue
    case "${scope}" in
      required) HOST_GPU_SONAMES+=("${soname}") ;;
      *) err "unexpected GPU host dependency scope: ${scope}" ;;
    esac
    ALLOWED_UNRESOLVED+=("${soname}")
    closure_args+=(--system "${soname}")
  done <<< "${host_imports}"
  closure_args+=(--direct-only "${host_provider#"${BUNDLE}"/}" --reject-source-root "${host_sdk_root}")
fi
for soname in "${ALLOWED_UNRESOLVED[@]}"; do closure_args+=(--allow-unresolved "${soname}"); done
if [ -n "${required_provider}" ]; then
  closure_args+=(--ldd --relocatable)
fi
bash "${SCRIPT_DIR}/python-app-closure.sh" --bundle "${BUNDLE}" --lib-dir "${RUNTIME}/lib" \
  --search /opt/gcc-*/lib64 "${gst_search[@]}" --search "/usr/lib/${MULTIARCH}" --search "/lib/${MULTIARCH}" \
  --protect '*/site-packages/onnxruntime/*' "${closure_args[@]}"
if [ "${host_gpu_runtime}" = true ]; then
  ort_assert_no_bundled_host_runtime "${BUNDLE}" "${host_kind}" || err 'GPU SDK libraries belong to the host runtime'
  {
    printf 'This package requires a compatible %s GPU driver and host runtime.\n' "${host_kind}"
    printf 'Install the matching vendor SDK runtime and make its libraries available to the dynamic loader.\n'
    printf 'Required direct host libraries: %s\n' "${HOST_GPU_SONAMES[*]}"
  } > "${BUNDLE}/REQUIRES-GPU-RUNTIME.txt"
fi
if [ "${FLET_CLIENT}" = true ]; then
  # The client, and the library it loads by name; GStreamer's and the camera's texts are the app's own notices.
  flet_roots=(--root "${FLET_BUNDLE_DIR}" --root runtime/lib/libsecret-1.so.0)
  # The closure truncates its copies list and never copied libsecret, which was staged before it: its row joins the list here.
  printf 'libsecret-1.so.0\t%s\n' "/usr/lib/${MULTIARCH}/libsecret-1.so.0" >> "${WORK_DIR}/closure-copies.tsv"
  info "== GTK runtime: LGPL texts for its closure, and the compiled GSettings schemas"
  python3 -I "${SCRIPT_DIR}/gtk-runtime.py" stage --bundle "${BUNDLE}" --copies "${WORK_DIR}/closure-copies.tsv" "${flet_roots[@]}" || err "the GTK runtime's licence texts do not stage"
fi
cat > "${site_packages}/sitecustomize.py" <<'PY'
# Written by python-app-bundle.sh: loads what the protected chain ORT needs from runtime/lib, so its sonames resolve.
import ctypes
import os
import sys

_lib = os.path.join(sys.prefix, "lib")
_list = os.path.join(_lib, "preload.list")
if os.path.exists(_list):
    with open(_list) as _f:
        for _name in _f.read().split():
            ctypes.CDLL(os.path.join(_lib, _name), mode=ctypes.RTLD_GLOBAL)
PY

info "== loader: the image's glibc travels, for hosts with an older one"
# On the interpreter itself: a child that runs sys.executable starts through the same launcher, which --argv0 keeps as its path.
gst_tools=()
for tool in "${GST_TOOLS[@]}"; do gst_tools+=("runtime/libexec/gstreamer/${tool}"); done
loader_args=(--beside)
if [ "${host_gpu_runtime}" = true ]; then loader_args+=(--external-library-path); fi
if [ -n "${ort_library_path}" ]; then loader_args+=(--library-path "${ort_library_path}"); fi
# A Flutter client finds its data/ beside the executable: the loader wraps it in place.
mapfile -t FLET_LOADER < <(flet_loader_exes "${FLET_CLIENT}")
bash "${SCRIPT_DIR}/bundle-loader.sh" "${loader_args[@]}" "${BUNDLE}" "${RUNTIME}/lib" "runtime/bin/$(basename "$(readlink -f "${PY}")")" "${gst_tools[@]}" "${FLET_LOADER[@]}"
GLIBC_VERSION="$(getconf GNU_LIBC_VERSION | awk '{ print $2 }')"

if [ "${#GST_ELEMENTS[@]}" -gt 0 ]; then
  info "== GStreamer: every element from the bundled plugins alone"
  bash "${SCRIPT_DIR}/gstreamer-bundle.sh" check --plugins "${RUNTIME}/lib/gstreamer-1.0" --lib-dir "${RUNTIME}/lib" "${GST_ELEMENTS[@]}"
fi
for tool in "${GST_TOOLS[@]}"; do
  for bundled in "" 1; do
    KATAGLYPHIS_BUNDLED_GLIBC="${bundled}" GST_PLUGIN_PATH="${RUNTIME}/lib/gstreamer-1.0" GST_PLUGIN_SYSTEM_PATH='' \
      GST_PLUGIN_SYSTEM_PATH_1_0='' GST_REGISTRY_FORK=no GST_REGISTRY="${WORK_DIR}/gst-registry.bin" \
      "${RUNTIME}/libexec/gstreamer/${tool}" --version >/dev/null || err "the bundled ${tool} does not start${bundled:+ through the bundled loader}"
  done
  info "  ${tool} starts on both glibc paths"
done

info "== G6: ONNX Runtime is the chain build"
census_args=()
if [ -n "${ort_library_path}" ]; then census_args+=(--library-path "${ort_library_path}"); fi
bash "${SCRIPT_DIR}/check-ort-provenance.sh" "${census_args[@]}" "${BUNDLE}"

info "== self-test: ${SELF_TEST[*]}"
report="$(python_app_selftest "${SCRIPT_DIR}/python-app-selftest.py" "${BUNDLE}" "${required_provider}" "${BUNDLE}/bin/${SELF_TEST[0]}" "${SELF_TEST[@]:1}")" ||
  err "self-test '${SELF_TEST[*]}' failed"
info "== self-test through the bundled loader, as on a host with an older glibc"
KATAGLYPHIS_BUNDLED_GLIBC=1 python_app_selftest "${SCRIPT_DIR}/python-app-selftest.py" "${BUNDLE}" "${required_provider}" "${BUNDLE}/bin/${SELF_TEST[0]}" "${SELF_TEST[@]:1}" >/dev/null ||
  err "self-test '${SELF_TEST[*]}' failed through the bundled loader"
# The packagers read the waived sonames back: a deb must not depend on a library nothing loads.
python3 - "${BUNDLE}" "${report}" "$(basename "${app_wheel}")" "$(basename "${ort_wheel}")" "${PYTHON_VERSION}" "${GLIBC_VERSION}" "${ALLOWED_UNRESOLVED[*]}" "${required_provider}" "${HOST_GPU_SONAMES[*]}" "${SCRIPTS[@]}" <<'PY'
import json
import sys

bundle, report, wheel, ort, python, glibc, allowed, provider, host_gpu, *scripts = sys.argv[1:]
manifest = {"wheel": wheel, "ort_wheel": ort, "python": python, "glibc": glibc, "scripts": scripts,
            "unresolved_allowed": allowed.split(), "required_provider": provider,
            "host_gpu_sonames": host_gpu.split(),
            "self_test": json.loads(report)}
with open(f"{bundle}/bundle.json", "w", encoding="utf-8") as manifest_file:
    json.dump(manifest, manifest_file, indent=2)
    manifest_file.write("\n")
PY
info "bundle ready: ${BUNDLE} (${APP_ID})"

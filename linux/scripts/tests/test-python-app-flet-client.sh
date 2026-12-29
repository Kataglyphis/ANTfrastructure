#!/usr/bin/env bash
# python-app-bundle.sh's flet_client key: the copy, the licence texts and their refusals at the early gates, and the launcher and loader wiring; not covered: the ELF closure, bundle-loader's rewrite, a launcher's run, and the copy's licence check beyond its wiring.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../06-packaging/python-app-bundle.sh"
# The builder's own path constant, so the functions below compose the one the copy writes.
eval "$(grep '^FLET_BUNDLE_DIR=' "${SUBJECT}")"
work="$(t_mktemp -d)"
mkdir -p "${work}/wheels"
: > "${work}/wheels/onnxruntime-1.0-cp315-cp315-manylinux_2_27_x86_64.whl"

# _client: the image's desktop client's layout, a flet executable beside lib/ and data/, and the licence texts its manifest names.
_client() {
  mkdir -p "${work}/view/lib" "${work}/view/data" "${work}/view/licenses"
  printf '#!/bin/sh\n' > "${work}/view/flet"
  chmod 0755 "${work}/view/flet"
  printf 'engine\n' > "${work}/view/lib/libflutter_linux_gtk.so"
  printf 'icu\n' > "${work}/view/data/icudtl.dat"
  printf 'Apache fixture\n' > "${work}/view/licenses/flet-LICENSE"
  printf 'notices fixture\n' > "${work}/view/licenses/flutter-NOTICES.Z"
  {
    printf 'sha256\tpackage\tpath\tstored\n'
    printf '%s\tflet\tLICENSE\tflet-LICENSE\n' "$(sha256sum < "${work}/view/licenses/flet-LICENSE" | cut -d' ' -f1)"
    printf '%s\tflutter\tdata/flutter_assets/NOTICES.Z\tflutter-NOTICES.Z\n' "$(sha256sum < "${work}/view/licenses/flutter-NOTICES.Z" | cut -d' ' -f1)"
  } > "${work}/view/licenses/notices.tsv"
}

# _project <extra app.json members>: a consumer project, and a bundle holding a sentinel that a refusal must leave alone.
_project() {
  rm -rf "${work:?}/project" "${work}/bundle"
  mkdir -p "${work}/project/packaging" "${work}/bundle"
  printf 'Original project terms\n' > "${work}/project/LICENSE"
  printf '{"id":"demo","name":"Demo","description":"Fixture","distribution":"demo","data_env":"DATA_DIR","data_dir":"data","license_file":"LICENSE","extras":[],"scripts":["demo"],"self_test":["demo"]%s}\n' "${1:-}" \
    > "${work}/project/packaging/app.json"
  printf 'keep existing bundle\n' > "${work}/bundle/sentinel"
}

# _build [VAR=value...]: the real builder on the fixture; it stops at the version gate, after every early stage.
_build() {
  env -u FLET_VIEW_PATH -u ENABLE_NVIDIA -u ENABLE_AMD -u PYTHON_APP_REQUIRE_PROVIDER -u PYTHON_APP_HOST_GPU_RUNTIME \
    "$@" bash "${BUILDER:-${SUBJECT}}" --repo-root "${work}/project" --out-dir "${work}/bundle" --work-dir "${work}/work" \
    --ort-wheel-dir "${work}/wheels" --python-version 0.0.0 2>&1
}

# _reaches_runtime <label> [VAR=value...]: the build passes every early stage and stops at the version gate.
_reaches_runtime() {
  local label="$1" out rc
  shift
  out="$(_build "$@")"; rc=$?
  t_assert_eq 1 "${rc}" "${label}: the fixture stops at the version gate"
  t_assert_contains "${out}" "the image's python3 is" "${label}: the run reaches the runtime stage"
}

# _refused <message> <label> [VAR=value...]: the build stops with that message, and the existing bundle survives.
_refused() {
  local message="$1" label="$2" out rc
  shift 2
  out="$(_build "$@")"; rc=$?
  t_assert_eq 1 "${rc}" "${label}: refused"
  t_assert_contains "${out}" "${message}" "${label}: the reason is named"
  t_assert_eq "keep existing bundle" "$(cat "${work}/bundle/sentinel" 2>/dev/null)" "${label}: the existing bundle survives"
}

t_case "flet_client copies the image's client into the bundle before the runtime stage"
_project ',"flet_client":true'
_client
_reaches_runtime "copy" FLET_VIEW_PATH="${work}/view"
t_assert_ok test -x "${work}/bundle/flet-client/linux/flet"
t_assert_eq engine "$(cat "${work}/bundle/flet-client/linux/lib/libflutter_linux_gtk.so" 2>/dev/null)" "the engine library carries the same bytes"
t_assert_eq icu "$(cat "${work}/bundle/flet-client/linux/data/icudtl.dat" 2>/dev/null)" "the client's data travels with it"
t_assert_fails test -e "${work}/bundle/runtime"

t_case "a platform list that names linux carries the client, as true does"
_project ',"flet_client":["linux","windows-x64"]'
_client
_reaches_runtime "a list with linux" FLET_VIEW_PATH="${work}/view"
t_assert_ok test -x "${work}/bundle/flet-client/linux/flet"

# The builder beside an installer that only records its call and leaves the client _client laid out.
mkdir -p "${work}/scripts/06-packaging"
for dir in 01-core lib; do ln -s "$(cd "${TESTS_DIR}/../${dir}" && pwd)" "${work}/scripts/${dir}"; done
for file in "${TESTS_DIR}"/../06-packaging/*; do
  [ "${file##*/}" = install-flet-client.sh ] || ln -s "$(realpath "${file}")" "${work}/scripts/06-packaging/"
done
cat > "${work}/scripts/06-packaging/install-flet-client.sh" <<'EOF'
printf '%s\n' "$*" >> "${INSTALLER_LOG}"
[ -z "${INSTALLER_FAILS:-}" ] || exit 1
mkdir -p "$2" && cp -a "${INSTALLER_CLIENT}" "$2/linux" && printf 'own engine\n' > "$2/linux/lib/libflutter_linux_gtk.so"
EOF
export INSTALLER_LOG="${work}/installer.log" INSTALLER_CLIENT="${work}/view"
OWN="${work}/scripts/06-packaging/python-app-bundle.sh"
_checkout() { mkdir -p "${work}/project/ANThology/packages/anthology_flet"; printf 'name: anthology_flet\n' > "${work}/project/ANThology/packages/anthology_flet/pubspec.yaml"; }

t_case "flet_anthology builds the app's own client from that checkout, and the image's client stays out"
_project ',"flet_client":true,"flet_anthology":"ANThology"'
_client
_checkout
: > "${INSTALLER_LOG}"
BUILDER="${OWN}" _reaches_runtime "own client" FLET_VIEW_PATH="${work}/none"
t_assert_eq "app ${work}/work/flet-client ANThology packaging/app.json" "$(cat "${INSTALLER_LOG}")" "one build, from the checkout app.json names"
t_assert_eq "own engine" "$(cat "${work}/bundle/flet-client/linux/lib/libflutter_linux_gtk.so" 2>/dev/null)" "the bundle carries the client of this build"

t_case "a client that does not build, or a checkout that is not there, is refused before the bundle is reset"
_project ',"flet_client":true,"flet_anthology":"ANThology"'
_client
BUILDER="${OWN}" _refused "app.json flet_anthology names no ANThology checkout: ANThology" "no checkout" FLET_VIEW_PATH="${work}/view"
_checkout
BUILDER="${OWN}" _refused "could not build the Flet client with ANThology" "a failed build" FLET_VIEW_PATH="${work}/view" INSTALLER_FAILS=1
_project ',"flet_client":true,"flet_anthology":["ANThology"]'
BUILDER="${OWN}" _refused "app.json flet_anthology names no ANThology checkout: invalid" "not a path" FLET_VIEW_PATH="${work}/view"

t_case "an app without a window builds no client, whatever flet_anthology says"
_project ',"flet_client":["windows-x64"],"flet_anthology":"ANThology"'
: > "${INSTALLER_LOG}"
BUILDER="${OWN}" _reaches_runtime "no window"
t_assert_eq "" "$(cat "${INSTALLER_LOG}")" "no build"

t_case "flet_client without FLET_VIEW_PATH is refused before the bundle is reset"
_project ',"flet_client":true'
_refused "flet_client needs FLET_VIEW_PATH" "no FLET_VIEW_PATH"

t_case "flet_client naming a directory with no flet executable is refused before the bundle is reset"
_project ',"flet_client":true'
mkdir -p "${work}/empty"
_refused "no Flet client at ${work}/empty/flet" "an empty directory" FLET_VIEW_PATH="${work}/empty"

t_case "flet_client is a boolean or a list of known platforms: anything else is refused, never read as false"
for value in '"yes"' '"linux"' 1 null '[]' '["linux","macos"]' '["linux",1]'; do
  _project ",\"flet_client\":${value}"
  _client
  _refused "flet_client must be true, false or a list of linux, windows-x64" "flet_client ${value}" FLET_VIEW_PATH="${work}/view"
done

t_case "without the key, or with it false, no client is copied and no FLET_VIEW_PATH is needed"
for members in '' ',"flet_client":false' ',"flet_client":["windows-x64"]'; do
  _project "${members}"
  _client
  _reaches_runtime "${members:-no key}" FLET_VIEW_PATH="${work}/view"
  t_assert_ok test ! -e "${work}/bundle/flet-client"
  _reaches_runtime "${members:-no key}, no FLET_VIEW_PATH"
done

t_case "the launchers export FLET_VIEW_PATH and GSETTINGS_SCHEMA_DIR under the launcher's root, and nothing without the key"
eval "$(t_fn_src "${SUBJECT}" flet_launcher_env)"
exports="$(flet_launcher_env true)"
t_assert_eq 'export FLET_VIEW_PATH="$root/flet-client/linux"' "$(printf '%s\n' "${exports}" | sed -n 1p)" "the client export names the client under the launcher's root"
t_assert_eq 'export GSETTINGS_SCHEMA_DIR="$root/runtime/share/glib-2.0/schemas"' "$(printf '%s\n' "${exports}" | sed -n 2p)" "the schema export names the GTK schemas under the launcher's root"
t_assert_eq "" "$(flet_launcher_env false)" "no export without the key"

t_case "the GTK runtime stage runs after the ELF closure that writes its copies list"
closure_line="$(grep -n 'python-app-closure.sh" --bundle' "${SUBJECT}" | cut -d: -f1)"
stage_line="$(grep -n 'gtk-runtime.py" stage' "${SUBJECT}" | cut -d: -f1)"
t_assert_ok test -n "${closure_line}"
t_assert_ok test "${closure_line:-0}" -lt "${stage_line:-0}"
t_assert_grep "${SUBJECT}" 'closure_args=\(--copies "\$\{WORK_DIR\}/closure-copies.tsv"\)'

t_case "the client is started through the bundle loader, beside its data, and only with the key"
eval "$(t_fn_src "${SUBJECT}" flet_loader_exes)"
t_assert_eq "flet-client/linux/flet" "$(flet_loader_exes true)" "the desktop executable is the one the loader wraps"
t_assert_eq "" "$(flet_loader_exes false)" "no wrapper without the key"

t_case "the builder wires the export and the loader list into its launchers and loader call"
t_assert_grep "${SUBJECT}" '^\$\{flet_env\}$' "the launcher heredoc expands the export"
t_assert_grep "${SUBJECT}" '^flet_env="\$\(flet_launcher_env "\$\{FLET_CLIENT\}"\)"$' "the export follows the key"
t_assert_grep "${SUBJECT}" '"\$\{FLET_LOADER\[@\]\}"$' "bundle-loader wraps the client with the other executables"

t_case "flet_client moves the client's licence texts to licenses/flet-client, once, with their manifest"
_project ',"flet_client":true'
_client
_reaches_runtime "licences" FLET_VIEW_PATH="${work}/view"
t_assert_eq "Apache fixture" "$(cat "${work}/bundle/licenses/flet-client/flet-LICENSE" 2>/dev/null)" "Flet's licence text is staged"
t_assert_eq "notices fixture" "$(cat "${work}/bundle/licenses/flet-client/flutter-NOTICES.Z" 2>/dev/null)" "Flutter's notices are staged"
t_assert_ok test -f "${work}/bundle/licenses/flet-client/notices.tsv"
t_assert_ok test ! -e "${work}/bundle/flet-client/linux/licenses"

t_case "a licence text that no longer matches notices.tsv is refused before the bundle is reset"
_project ',"flet_client":true'
_client
printf 'tampered\n' >> "${work}/view/licenses/flet-LICENSE"
_refused "Flet client notice flet-LICENSE does not match notices.tsv" "an altered licence text" FLET_VIEW_PATH="${work}/view"

t_case "a client whose notices are missing, empty, or without a required text is refused before the bundle is reset"
_project ',"flet_client":true'
_client
rm "${work}/view/licenses/notices.tsv"
_refused "no Flet client notices at" "no manifest" FLET_VIEW_PATH="${work}/view"
_client
printf 'sha256\tpackage\tpath\tstored\n' > "${work}/view/licenses/notices.tsv"
_refused "Flet client notices list no texts" "a manifest with no texts" FLET_VIEW_PATH="${work}/view"
_client
printf 'sha256\tpackage\tpath\tstored\n%s\tflet\tLICENSE\tflet-LICENSE\n' "$(sha256sum < "${work}/view/licenses/flet-LICENSE" | cut -d' ' -f1)" > "${work}/view/licenses/notices.tsv"
_refused "Flet client notices lack flutter-NOTICES.Z" "a manifest without the notices" FLET_VIEW_PATH="${work}/view"

t_case "the builder checks the licence texts twice: the source in the early gate, before the reset, and the copy after it"
t_assert_grep "${SUBJECT}" '^  flet_verify_licenses "\$\{FLET_VIEW_PATH\}/licenses" \|\| err ' "the source is checked before the bundle is reset"
t_assert_grep "${SUBJECT}" '^  flet_verify_licenses "\$\{BUNDLE\}/\$\{FLET_BUNDLE_DIR\}/licenses" \|\| err ' "the copy is checked after the copy"

t_case "libsecret-1.so.0 is staged after the runtime and before the ELF closure, and its copies row joins the list after the closure and before the GTK runtime stage"
secret_line="$(grep -n 'flet_secret_stage "${RUNTIME}/lib"' "${SUBJECT}" | head -n 1 | cut -d: -f1)"
row_line="$(grep -n "printf 'libsecret-1.so.0" "${SUBJECT}" | head -n 1 | cut -d: -f1)"
t_assert_ok test -n "${secret_line}"
t_assert_ok test -n "${row_line}"
t_assert_ok test "$(grep -n 'python-relocate.py" stage' "${SUBJECT}" | cut -d: -f1)" -lt "${secret_line:-0}"
t_assert_ok test "${secret_line:-0}" -lt "${closure_line:-0}"
t_assert_ok test "${closure_line:-0}" -lt "${row_line:-0}"
t_assert_ok test "${row_line:-0}" -lt "${stage_line:-0}"

t_case "the client's plugins find the engine beside them, and the engine and the app keep their bytes"
mkdir -p "${work}/tools" "${work}/plugins" && : > "${work}/plugins/liba_plugin.so" && : > "${work}/plugins/libb_plugin.so" && : > "${work}/plugins/libapp.so"
printf '#!/bin/sh\n[ "${3##*/}" != "${REFUSE:-}" ] || exit 1\nprintf "%%s %%s %%s\\n" "$1" "$2" "${3##*/}"\n' > "${work}/tools/patchelf" && chmod 0755 "${work}/tools/patchelf"
FN_SRC="$(t_fn_src "${SUBJECT}" flet_plugin_run_paths)"
err() { printf '%s\n' "$*" >&2; exit 1; }
out="$(PATH="${work}/tools:${PATH}"; eval "${FN_SRC}"; flet_plugin_run_paths "${work}/plugins")"
t_assert_eq '--set-rpath $ORIGIN liba_plugin.so
--set-rpath $ORIGIN libb_plugin.so' "${out}" "every plugin and nothing else"
out="$(export REFUSE=liba_plugin.so; PATH="${work}/tools:${PATH}"; eval "${FN_SRC}"; flet_plugin_run_paths "${work}/plugins" 2>&1)"; rc=$?
t_assert_eq 1 "${rc}" "a plugin that cannot be patched stops the build"
t_assert_contains "${out}" "could not set the run path of" "the reason is named"
t_assert_ok test -z "$(eval "${FN_SRC}"; flet_plugin_run_paths "${work}/none" 2>&1)"
t_assert_grep "${SUBJECT}" '^  flet_plugin_run_paths "\$\{BUNDLE\}/\$\{FLET_BUNDLE_DIR\}/lib"$' "the copy's plugins, never the image's"

t_case "Flutter's bridge to Java stays out of the bundle, and a client that uses it stops the build"
FN_SRC="$(t_fn_src "${SUBJECT}" flet_drop_java_bridge)"
_jni_client() { mkdir -p "${work}/$1/lib"; printf '%s' "$2" > "${work}/$1/lib/libapp.so"; printf '%s' "$3" > "${work}/$1/flet"; : > "${work}/$1/lib/libdartjni.so"; }
_jni_client jni-unused "no such name" "nor here"
out="$(eval "${FN_SRC}"; flet_drop_java_bridge "${work}/jni-unused" 2>&1)"; rc=$?
t_assert_eq "0:" "${rc}:${out}" "an unused bridge goes without a word"
t_assert_eq "libapp.so" "$(ls "${work}/jni-unused/lib")" "the bridge is gone and the app stays"
out="$(eval "${FN_SRC}"; flet_drop_java_bridge "${work}/jni-unused" 2>&1)"; rc=$?
t_assert_eq "0:" "${rc}:${out}" "a client without the bridge is left alone"
_jni_client jni-app "open libdartjni.so" ""
_jni_client jni-asset "asset package:jni/jni.dart" ""
_jni_client jni-runner "" "links dartjni"
for used in jni-app jni-asset jni-runner; do
  out="$(eval "${FN_SRC}"; flet_drop_java_bridge "${work}/${used}" 2>&1)"; rc=$?
  t_assert_eq 1 "${rc}" "${used}: a client that uses the bridge is refused"
  t_assert_contains "${out}" "libjvm.so" "${used}: the message names what is missing"
  t_assert_ok test -f "${work}/${used}/lib/libdartjni.so"
done
t_assert_grep "${SUBJECT}" '^  flet_drop_java_bridge "\$\{BUNDLE\}/\$\{FLET_BUNDLE_DIR\}"$' "the copy's bridge, never the image's"

t_case "flet_secret_stage copies the system's libsecret-1.so.0 byte for byte beside the GTK libraries, and refuses a system directory without it"
SYSTEM_LIB="${work}/system-lib"; mkdir -p "${SYSTEM_LIB}"; printf 'libsecret fixture\n' > "${SYSTEM_LIB}/libsecret-1.so.0"
FN_SRC="$(t_fn_src "${SUBJECT}" flet_secret_stage)"
err() { printf '%s\n' "$*" >&2; exit 1; }
out="$(eval "${FN_SRC}"; flet_secret_stage "${work}/stage/runtime/lib" "${SYSTEM_LIB}" 2>&1)"; rc=$?
t_assert_eq "0" "${rc}" "the staging succeeds: ${out}"
t_assert_ok cmp -s "${SYSTEM_LIB}/libsecret-1.so.0" "${work}/stage/runtime/lib/libsecret-1.so.0"
EMPTY_LIB="${work}/empty-lib"; mkdir -p "${EMPTY_LIB}"
out="$(eval "${FN_SRC}"; flet_secret_stage "${work}/refused/runtime/lib" "${EMPTY_LIB}" 2>&1)"; rc=$?
t_assert_eq "1" "${rc}" "a system directory without libsecret is refused"
t_assert_contains "${out}" "ships none" "the refusal says the image ships none"
t_assert_fails test -e "${work}/refused/runtime/lib/libsecret-1.so.0"

t_summary
